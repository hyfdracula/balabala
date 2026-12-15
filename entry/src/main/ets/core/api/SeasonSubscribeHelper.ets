import { VideoCardItem } from '../../common/Types';

/**
 * UGC 视频合集订阅（关注合集）纯逻辑辅助与跨页会话缓存（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 严格隔离 UGC 合集（season）与番剧（PGC）/ 视频系列（series），杜绝误把 series_id 或 pgcSeasonId 提交到 /x/v3/fav/season/*；
 * - 维护按账号 mid 隔离的 20 秒本地抑制窗口，彻底防止同合集切集或刚订阅/取消后被 B 站服务端缓存回弹覆盖；
 * - 提供统一的错误码文案映射、幂等成功判定与跨页 AppStorage 同步事件编解码。
 */

export interface SeasonSubscribeResult {
  ok: boolean;
  code: number;
  subscribed: boolean;
  alreadySynced: boolean;
  message: string;
}

export interface CollectedFolderItem {
  id: number;
  fid: number;
  mid: number;
  title: string;
  cover: string;
  intro: string;
  mediaCount: number;
  upperName: string;
  upperFace: string;
  type: number;
  isSeason: boolean;
  isInvalid: boolean;
  viewCount: number;
  ctime: number;
  mtime: number;
}

export interface CollectedFoldersPageResult {
  items: CollectedFolderItem[];
  total: number;
  page: number;
  pageSize: number;
  hasMore: boolean;
  ok: boolean;
  message: string;
}

export interface SeasonFavChangeEvent {
  seasonId: number;
  subscribed: boolean;
}

export interface CollectedFavChangeEvent {
  itemType: number;
  id: number;
  subscribed: boolean;
}

export interface SeasonFavParseResult {
  known: boolean;
  subscribed: boolean;
}

interface SeasonSubCacheEntry {
  subscribed: boolean;
  updatedAt: number;
  userTouched: boolean;
}

/** 订阅/取消订阅后 20 秒内忽略服务端旧缓存回弹（与私信/通知消红抑制窗口一致） */
export const SEASON_SUB_LOCAL_GUARD_MS: number = 20000;

/** B 站 /x/v3/fav/folder/collected/list 中普通收藏夹与 UGC 视频合集的资源类型值 */
export const COLLECTED_FOLDER_TYPE: number = 11;
export const COLLECTED_UGC_SEASON_TYPE: number = 21;

export const API_PATH_SEASON_FAV: string = '/x/v3/fav/season/fav';
export const API_PATH_SEASON_UNFAV: string = '/x/v3/fav/season/unfav';
export const API_PATH_COLLECTED_LIST: string = '/x/v3/fav/folder/collected/list';
export const API_PATH_FAV_SEASON_LIST: string = '/x/space/fav/season/list';
export const API_PATH_FOLDER_FAV: string = '/x/v3/fav/folder/fav';
export const API_PATH_FOLDER_UNFAV: string = '/x/v3/fav/folder/unfav';

export function isCollectedUgcSeasonType(type: number): boolean {
  return Math.floor(type) === COLLECTED_UGC_SEASON_TYPE;
}

/**
 * 从 /x/web-interface/archive/relation 的 data 对象解析当前视频所属 UGC 合集订阅态 (`data.season_fav`)。
 * 区分「明确已知」与「字段缺失/未返回」，兼容布尔、数字与字符串表示。
 */
export function parseSeasonFavFromRelation(data: Record<string, Object> | null): SeasonFavParseResult {
  if (data === null) {
    return { known: false, subscribed: false };
  }
  const raw: Object | undefined = data['season_fav'];
  if (raw === undefined || raw === null) {
    return { known: false, subscribed: false };
  }
  if (typeof raw === 'boolean') {
    return { known: true, subscribed: raw };
  }
  if (typeof raw === 'number') {
    return { known: true, subscribed: raw === 1 };
  }
  if (typeof raw === 'string') {
    const lower: string = raw.trim().toLowerCase();
    if (lower === 'true' || lower === '1') {
      return { known: true, subscribed: true };
    }
    if (lower === 'false' || lower === '0') {
      return { known: true, subscribed: false };
    }
  }
  return { known: false, subscribed: false };
}

/** 仅允许非直播、非番剧且具备合法正整数 seasonId 的 UGC 视频合集展示订阅按钮 */
export function canSubscribeUgcSeason(isLive: boolean, isBangumi: boolean, seasonId: number): boolean {
  if (isLive || isBangumi) {
    return false;
  }
  return Number.isFinite(seasonId) && Math.floor(seasonId) > 0;
}

/** UP 主空间中仅「投稿合集（season）」支持 B 站官方订阅接口，旧版「视频系列（series）」不支持 */
export function canSubscribeUpCollection(kind: string, id: number): boolean {
  return kind === 'season' && Number.isFinite(id) && Math.floor(id) > 0;
}

/** 播放页简介合集卡片展示条件：多集必展，单集 UGC 合集同样展示以便用户订阅追更 */
export function shouldShowPlayerSeasonCard(
  hasDetail: boolean,
  episodeCount: number,
  canSubscribe: boolean
): boolean {
  if (!hasDetail) {
    return false;
  }
  if (episodeCount > 1) {
    return true;
  }
  return canSubscribe && episodeCount >= 1;
}

/** 计算合集订阅展示人数（保证非负） */
export function computeSeasonFavDisplayCount(baseCount: number, delta: number): number {
  const safeBase: number = Number.isFinite(baseCount) && baseCount > 0 ? Math.floor(baseCount) : 0;
  const safeDelta: number = Number.isFinite(delta) ? Math.trunc(delta) : 0;
  if (safeBase <= 0) {
    return safeDelta > 0 ? safeDelta : 0;
  }
  return Math.max(0, safeBase + safeDelta);
}

/** 合集订阅按钮统一文案 */
export function formatSeasonSubscribeLabel(subscribed: boolean, compact: boolean = false): string {
  if (subscribed) {
    return '已订阅';
  }
  return compact ? '订阅' : '订阅合集';
}

/** B 站 /x/v3/fav/season/(fav|unfav) 与 /folder/(fav|unfav) 幂等状态码及文案兜底判定 */
export function isSeasonSubscribeIdempotentSuccess(
  subscribe: boolean,
  code: number,
  serverMessage: string = ''
): boolean {
  const msgTrim: string = serverMessage.trim();
  if (subscribe) {
    return code === 11201 ||
      code === 11011 ||
      code === 11012 ||
      msgTrim.indexOf('已订阅') >= 0 ||
      msgTrim.indexOf('已收藏') >= 0 ||
      msgTrim.indexOf('已经收藏') >= 0;
  }
  return code === 11202 ||
    msgTrim.indexOf('未订阅') >= 0 ||
    msgTrim.indexOf('未收藏') >= 0;
}

/** 将合集订阅接口异常码映射为面向用户的可读提示 */
export function mapSeasonSubscribeErrorMessage(
  code: number,
  statusCode: number,
  serverMessage: string,
  subscribe: boolean
): string {
  const actionLabel: string = subscribe ? '订阅合集' : '取消订阅';
  if (code === -101) {
    return '登录状态已过期，请重新登录';
  }
  if (code === -111) {
    return '登录校验失效，请重新登录';
  }
  if (code === -352 || code === -412 || statusCode === 412) {
    return actionLabel + '触发风控校验，请稍后重试';
  }
  if (code === -509) {
    return '操作太频繁，请稍后再试';
  }
  if (code === 11010) {
    return subscribe ? '该合集暂不可订阅' : '该合集已失效或暂不可操作';
  }
  if (statusCode === 0) {
    return '网络异常，请检查网络后重试';
  }
  const cleanMsg: string = serverMessage.trim();
  if (cleanMsg !== '' && cleanMsg !== '0') {
    return cleanMsg;
  }
  return actionLabel + '失败，请稍后重试';
}

export function encodeSeasonFavChange(seasonId: number, subscribed: boolean): string {
  const cleanSid: number = Math.floor(seasonId);
  if (!Number.isFinite(cleanSid) || cleanSid <= 0) {
    return '';
  }
  return String(cleanSid) + ':' + (subscribed ? '1' : '0');
}

export function decodeSeasonFavChange(raw: string): SeasonFavChangeEvent | null {
  if (raw === '') {
    return null;
  }
  const parts: string[] = raw.trim().split(':');
  if (parts.length === 2) {
    const sid: number = Number(parts[0]);
    const flag: string = parts[1];
    if (!Number.isFinite(sid) || sid <= 0 || Math.floor(sid) !== sid) {
      return null;
    }
    if (flag !== '0' && flag !== '1') {
      return null;
    }
    return {
      seasonId: sid,
      subscribed: flag === '1'
    };
  }
  if (parts.length === 3) {
    const itemType: number = Number(parts[0]);
    const sid: number = Number(parts[1]);
    const flag: string = parts[2];
    if (!Number.isFinite(itemType) || Math.floor(itemType) !== COLLECTED_UGC_SEASON_TYPE) {
      return null;
    }
    if (!Number.isFinite(sid) || sid <= 0 || Math.floor(sid) !== sid) {
      return null;
    }
    if (flag !== '0' && flag !== '1') {
      return null;
    }
    return {
      seasonId: sid,
      subscribed: flag === '1'
    };
  }
  return null;
}

/** 编码带资源类型的订阅变更广播（"<type>:<id>:<1|0>"，兼容 UGC 合集 type=21 与他人收藏夹 type=11） */
export function encodeCollectedFavChange(
  id: number,
  subscribed: boolean,
  itemType: number = COLLECTED_UGC_SEASON_TYPE
): string {
  const cleanId: number = Math.floor(id);
  const cleanType: number = Math.floor(itemType) > 0 ? Math.floor(itemType) : COLLECTED_UGC_SEASON_TYPE;
  if (!Number.isFinite(cleanId) || cleanId <= 0) {
    return '';
  }
  return String(cleanType) + ':' + String(cleanId) + ':' + (subscribed ? '1' : '0');
}

/** 解码带资源类型的订阅变更广播（同时向下兼容旧两段格式 "<seasonId>:<1|0>"） */
export function decodeCollectedFavChange(raw: string): CollectedFavChangeEvent | null {
  const trimmed: string = raw.trim();
  if (trimmed === '') {
    return null;
  }
  const parts: string[] = trimmed.split(':');
  if (parts.length === 2) {
    const legacy: SeasonFavChangeEvent | null = decodeSeasonFavChange(trimmed);
    return legacy !== null
      ? { itemType: COLLECTED_UGC_SEASON_TYPE, id: legacy.seasonId, subscribed: legacy.subscribed }
      : null;
  }
  if (parts.length !== 3) {
    return null;
  }
  const itemType: number = Number(parts[0]);
  const id: number = Number(parts[1]);
  const flag: string = parts[2];
  if (!Number.isFinite(itemType) || itemType <= 0 || Math.floor(itemType) !== itemType) {
    return null;
  }
  if (!Number.isFinite(id) || id <= 0 || Math.floor(id) !== id) {
    return null;
  }
  if (flag !== '0' && flag !== '1') {
    return null;
  }
  return {
    itemType: itemType,
    id: id,
    subscribed: flag === '1'
  };
}

/** 计算 /x/v3/fav/folder/collected/list 是否还有下一页 */
export function computeCollectedListHasMore(
  page: number,
  pageSize: number,
  pageRawCount: number,
  accumulatedCount: number,
  totalCount: number,
  hasMoreFlag: boolean
): boolean {
  if (pageRawCount <= 0) {
    return false;
  }
  if (totalCount > 0 && accumulatedCount >= totalCount) {
    return false;
  }
  if (hasMoreFlag) {
    return true;
  }
  if (totalCount > 0) {
    return page * pageSize < totalCount && accumulatedCount < totalCount;
  }
  return pageRawCount >= pageSize;
}

/**
 * 计算 /x/space/fav/season/list 是否还有下一页：
 * B 站该接口第 1 页常一次性返回整个合集的全部视频，需结合 totalCount 与去重增量及时终止分页防死循环。
 */
export function computeSeasonVideosHasMore(
  accumulatedCount: number,
  pageRawCount: number,
  addedCount: number,
  pageSize: number,
  totalCount: number,
  hasMoreFlag?: boolean
): boolean {
  if (pageRawCount <= 0 || addedCount <= 0) {
    return false;
  }
  if (totalCount > 0 && accumulatedCount >= totalCount) {
    return false;
  }
  if (hasMoreFlag === true) {
    return true;
  }
  if (totalCount > 0) {
    return accumulatedCount < totalCount;
  }
  return pageRawCount >= pageSize;
}

/** 对已订阅合集视频列表进行本地关键词筛选与正序/倒序排列（不修改输入数组） */
export function filterAndOrderSeasonVideos(
  items: VideoCardItem[],
  keyword: string,
  reverseOrder: boolean
): VideoCardItem[] {
  const kw: string = keyword.trim().toLowerCase();
  const base: VideoCardItem[] = [];
  for (let i = 0; i < items.length; i++) {
    const it: VideoCardItem = items[i];
    if (kw === '' ||
      it.title.toLowerCase().indexOf(kw) >= 0 ||
      it.ownerName.toLowerCase().indexOf(kw) >= 0 ||
      it.bvid.toLowerCase().indexOf(kw) >= 0) {
      base.push(it);
    }
  }
  if (reverseOrder) {
    base.reverse();
  }
  return base;
}

/**
 * 跨页共享的 UGC 合集订阅状态缓存（按账号 mid 隔离，内置 20 秒本地写后防回弹保护）。
 */
export class SeasonSubscribeCache {
  private readonly entries: Map<string, SeasonSubCacheEntry> = new Map<string, SeasonSubCacheEntry>();
  private readonly maxEntries: number;
  private readonly guardMs: number;

  constructor(maxEntries: number = 256, guardMs: number = SEASON_SUB_LOCAL_GUARD_MS) {
    this.maxEntries = Math.max(16, Math.floor(maxEntries));
    this.guardMs = Math.max(0, Math.floor(guardMs));
  }

  private buildKey(mid: number, seasonId: number): string {
    const cleanMid: number = Number.isFinite(mid) && mid > 0 ? Math.floor(mid) : 0;
    const cleanSid: number = Number.isFinite(seasonId) && seasonId > 0 ? Math.floor(seasonId) : 0;
    if (cleanMid <= 0 || cleanSid <= 0) {
      return '';
    }
    return String(cleanMid) + ':' + String(cleanSid);
  }

  private pruneIfNeeded(): void {
    while (this.entries.size >= this.maxEntries) {
      const first = this.entries.keys().next();
      if (first.done) {
        break;
      }
      this.entries.delete(first.value);
    }
  }

  /** 记录用户主动点击订阅/取消订阅后的权威状态，开启 20 秒服务端回弹抑制 */
  rememberUserAction(mid: number, seasonId: number, subscribed: boolean, nowMs: number = Date.now()): void {
    const key: string = this.buildKey(mid, seasonId);
    if (key === '') {
      return;
    }
    this.entries.delete(key);
    this.pruneIfNeeded();
    this.entries.set(key, {
      subscribed: subscribed,
      updatedAt: nowMs,
      userTouched: true
    });
  }

  /** 是否正处于本地主动操作后的防回弹窗口内 */
  hasRecentUserOverride(mid: number, seasonId: number, nowMs: number = Date.now()): boolean {
    const key: string = this.buildKey(mid, seasonId);
    if (key === '') {
      return false;
    }
    const existing: SeasonSubCacheEntry | undefined = this.entries.get(key);
    if (existing === undefined || !existing.userTouched) {
      return false;
    }
    return nowMs >= existing.updatedAt && (nowMs - existing.updatedAt) < this.guardMs;
  }

  /** 记录服务端查询返回的订阅态（若仍在本地 20 秒抑制窗口内则不覆盖本地值） */
  rememberServerState(mid: number, seasonId: number, subscribed: boolean, nowMs: number = Date.now()): boolean {
    const key: string = this.buildKey(mid, seasonId);
    if (key === '') {
      return subscribed;
    }
    const existing: SeasonSubCacheEntry | undefined = this.entries.get(key);
    if (existing !== undefined && existing.userTouched && nowMs >= existing.updatedAt && (nowMs - existing.updatedAt) < this.guardMs) {
      return existing.subscribed;
    }
    this.entries.delete(key);
    this.pruneIfNeeded();
    this.entries.set(key, {
      subscribed: subscribed,
      updatedAt: nowMs,
      userTouched: false
    });
    return subscribed;
  }

  /** 读取当前缓存态（无记录返回 undefined） */
  getCachedState(mid: number, seasonId: number): boolean | undefined {
    const key: string = this.buildKey(mid, seasonId);
    if (key === '') {
      return undefined;
    }
    const existing: SeasonSubCacheEntry | undefined = this.entries.get(key);
    return existing !== undefined ? existing.subscribed : undefined;
  }

  /** 综合本地 20 秒抑制态、服务端态与缓存态计算最终生效订阅值 */
  resolveEffectiveState(
    mid: number,
    seasonId: number,
    serverState?: boolean,
    nowMs: number = Date.now()
  ): boolean | undefined {
    const key: string = this.buildKey(mid, seasonId);
    if (key === '') {
      return serverState;
    }
    const existing: SeasonSubCacheEntry | undefined = this.entries.get(key);
    if (existing !== undefined && existing.userTouched && nowMs >= existing.updatedAt && (nowMs - existing.updatedAt) < this.guardMs) {
      return existing.subscribed;
    }
    if (serverState !== undefined) {
      return this.rememberServerState(mid, seasonId, serverState, nowMs);
    }
    return existing !== undefined ? existing.subscribed : undefined;
  }

  clear(): void {
    this.entries.clear();
  }
}

export const sharedSeasonSubscribeCache: SeasonSubscribeCache = new SeasonSubscribeCache();
