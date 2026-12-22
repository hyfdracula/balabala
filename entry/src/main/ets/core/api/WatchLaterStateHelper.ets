/**
 * 「稍后再看」纯逻辑状态管理、错误码映射与按钮文案辅助（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 按当前登录账号标签（authTag）严格隔离，切换账号或退出登录时自动清空，杜绝跨账号状态串号；
 * - 汇总播放页 / 工具箱 / Story 抽屉 / 详情预览 / 首页卡片 / 稍后再看页的增删操作与服务端列表回包，
 *   提供 20 秒本地写后防回弹保护，避免 B 站读副本延迟把刚点亮/刚取消的图标冲回旧态；
 * - 同时索引 bvid 与 aid，保证仅传 aid 的移除入口（如 WatchLaterPage）与仅传 bvid 的添加入口完全互通。
 */

export const WATCH_LATER_LOCAL_GUARD_MS: number = 20000;
export const WATCH_LATER_SYNC_TTL_MS: number = 60000;
export const WATCH_LATER_MAX_OVERRIDES: number = 512;

export const API_PATH_WATCH_LATER_ADD: string = '/x/v2/history/toview/add';
export const API_PATH_WATCH_LATER_DELS: string = '/x/v2/history/toview/v2/dels';
export const API_PATH_WATCH_LATER_DEL_LEGACY: string = '/x/v2/history/toview/del';

export interface WatchLaterActionResult {
  ok: boolean;
  code: number;
  added: boolean;
  alreadySynced: boolean;
  message: string;
}

export interface WatchLaterItemRef {
  bvid: string;
  aid: number;
}

export interface WatchLaterListPruneResult<T> {
  items: T[];
  totalCount: number;
  removedCount: number;
}

export const WATCH_LATER_REMOVE_MENU_LABEL: string = '从稍后再看删除';

interface LocalWatchLaterEntry {
  bvid: string;
  aid: number;
  added: boolean;
  updatedAt: number;
}

export function normalizeWatchLaterBvid(bvid: string): string {
  return bvid.trim();
}

export function normalizeWatchLaterAid(aid: number): number {
  if (!Number.isFinite(aid) || aid <= 0) {
    return 0;
  }
  return Math.floor(aid);
}

/** 稍后再看条目的纯媒体稳定标识（屏蔽数组下标漂移，供列表键、测试锚点与并发去重共用） */
export function watchLaterItemKey(bvid: string, aid: number, fallbackId: string = ''): string {
  const cleanBv: string = normalizeWatchLaterBvid(bvid);
  if (cleanBv !== '') {
    return cleanBv;
  }
  const cleanAid: number = normalizeWatchLaterAid(aid);
  if (cleanAid > 0) {
    return 'av_' + String(cleanAid);
  }
  return fallbackId.trim();
}

/** 判断两条稍后再看视频是否指向同一稿件（同时兼容仅传 bvid 或仅传 aid 的入口） */
export function watchLaterItemMatches(
  aBvid: string,
  aAid: number,
  bBvid: string,
  bAid: number
): boolean {
  const bvA: string = normalizeWatchLaterBvid(aBvid);
  const bvB: string = normalizeWatchLaterBvid(bBvid);
  if (bvA !== '' && bvB !== '') {
    return bvA === bvB;
  }
  const aidA: number = normalizeWatchLaterAid(aAid);
  const aidB: number = normalizeWatchLaterAid(bAid);
  if (aidA > 0 && aidB > 0) {
    return aidA === aidB;
  }
  return false;
}

/** 判定视频卡片菜单是否可显示「从稍后再看删除」选项（直播间禁显，有 bvid 或有效 aid 即支持移除） */
export function canRemoveWatchLaterItem(isLive: boolean, bvid: string, aid: number): boolean {
  if (isLive) {
    return false;
  }
  return normalizeWatchLaterBvid(bvid) !== '' || normalizeWatchLaterAid(aid) > 0;
}

/** 在当前稍后再看列表中动态解析目标视频的实时下标（避免删除前面条目后 ForEach 闭包 idx 过期错位） */
export function findWatchLaterItemIndex<T extends WatchLaterItemRef>(
  items: T[],
  targetBvid: string,
  targetAid: number
): number {
  for (let i = 0; i < items.length; i++) {
    if (watchLaterItemMatches(items[i].bvid, items[i].aid, targetBvid, targetAid)) {
      return i;
    }
  }
  return -1;
}

/** 从稍后再看列表与总数中原子剔除目标稿件（保证总数不小于剩余长度且不为负） */
export function applyWatchLaterRemovalToList<T extends WatchLaterItemRef>(
  items: T[],
  totalCount: number,
  targetBvid: string,
  targetAid: number
): WatchLaterListPruneResult<T> {
  const safeTotal: number = Number.isFinite(totalCount) && totalCount > 0 ? Math.floor(totalCount) : 0;
  const kept: T[] = [];
  let removedCount: number = 0;
  for (let i = 0; i < items.length; i++) {
    const it: T = items[i];
    if (watchLaterItemMatches(it.bvid, it.aid, targetBvid, targetAid)) {
      removedCount += 1;
    } else {
      kept.push(it);
    }
  }
  const nextTotal: number = removedCount > 0
    ? Math.max(kept.length, safeTotal - removedCount)
    : Math.max(kept.length, safeTotal);
  return {
    items: kept,
    totalCount: nextTotal,
    removedCount: removedCount
  };
}

/** 播放页三连互动栏 / Story 抽屉 / 预览卡「稍后再看」按钮文案（已加入时统一 3 字，兼容紧凑分栏零截断） */
export function formatWatchLaterActionLabel(added: boolean, useShortLabels: boolean): string {
  if (added) {
    return '已加入';
  }
  return useShortLabels ? '稍后' : '稍后再看';
}

/** 播放页三连互动栏「稍后再看」无障碍朗读文案 */
export function formatWatchLaterAccessibility(added: boolean): string {
  return added ? '已加入稍后再看，点击移出' : '稍后再看';
}

/** 判定稍后再看接口返回码或文案是否属于幂等成功态 */
export function isWatchLaterIdempotentSuccess(
  add: boolean,
  code: number,
  serverMessage: string = ''
): boolean {
  if (code === 0) {
    return true;
  }
  const msgTrim: string = serverMessage.trim();
  if (msgTrim === '') {
    return false;
  }
  if (add) {
    return msgTrim.indexOf('已加入') >= 0 || msgTrim.indexOf('已添加') >= 0 || msgTrim.indexOf('已在') >= 0;
  }
  return msgTrim.indexOf('已移除') >= 0 || msgTrim.indexOf('已删除') >= 0 || msgTrim.indexOf('不存在') >= 0;
}

/** 将稍后再看增删接口异常码映射为面向用户的可读提示 */
export function mapWatchLaterErrorMessage(
  code: number,
  statusCode: number,
  serverMessage: string,
  add: boolean
): string {
  const actionLabel: string = add ? '加入稍后再看' : '移出稍后再看';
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
  if (add && code === 90001) {
    return '稍后再看列表已满，请先清理后再添加';
  }
  if (add && code === 90003) {
    return '该稿件已失效或不存在，无法加入稍后再看';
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

function normalizeAuthTag(authTag: string): string {
  const clean: string = authTag.trim();
  if (clean === '' || clean === 'guest') {
    return '';
  }
  return clean;
}

function bvidKey(bvid: string): string {
  return bvid !== '' ? ('bv:' + bvid) : '';
}

function aidKey(aid: number): string {
  return aid > 0 ? ('av:' + String(aid)) : '';
}

/**
 * 跨页共享的「稍后再看」状态仓库（按登录账号隔离 + 20 秒本地写后防回弹 + bvid/aid 双键索引）。
 */
export class WatchLaterStateStore {
  private activeAccountTag: string = '';
  private serverBvids: Set<string> = new Set<string>();
  private serverAids: Set<number> = new Set<number>();
  private serverListComplete: boolean = false;
  private lastServerSyncAt: number = 0;
  private localOverrides: Map<string, LocalWatchLaterEntry> = new Map<string, LocalWatchLaterEntry>();
  private readonly maxOverrides: number;
  private readonly guardMs: number;

  constructor(
    maxOverrides: number = WATCH_LATER_MAX_OVERRIDES,
    guardMs: number = WATCH_LATER_LOCAL_GUARD_MS
  ) {
    this.maxOverrides = Math.max(32, Math.floor(maxOverrides));
    this.guardMs = Math.max(0, Math.floor(guardMs));
  }

  private resetAll(): void {
    this.serverBvids.clear();
    this.serverAids.clear();
    this.serverListComplete = false;
    this.lastServerSyncAt = 0;
    this.localOverrides.clear();
  }

  /** 同步当前登录账号身份；退出登录或切换账号时立刻清空旧账号缓存 */
  syncAccountTag(authTag: string): boolean {
    const clean: string = normalizeAuthTag(authTag);
    if (clean === '') {
      const hadData: boolean = this.activeAccountTag !== '' ||
        this.serverBvids.size > 0 ||
        this.serverAids.size > 0 ||
        this.localOverrides.size > 0 ||
        this.lastServerSyncAt > 0;
      this.activeAccountTag = '';
      this.resetAll();
      return hadData;
    }
    if (this.activeAccountTag !== '' && this.activeAccountTag !== clean) {
      this.activeAccountTag = clean;
      this.resetAll();
      return true;
    }
    this.activeAccountTag = clean;
    return false;
  }

  private pruneOverridesIfNeeded(): void {
    while (this.localOverrides.size >= this.maxOverrides) {
      const first = this.localOverrides.keys().next();
      if (first.done) {
        break;
      }
      this.localOverrides.delete(first.value);
    }
  }

  private putOverride(key: string, entry: LocalWatchLaterEntry): void {
    if (key === '') {
      return;
    }
    this.localOverrides.delete(key);
    this.pruneOverridesIfNeeded();
    this.localOverrides.set(key, entry);
  }

  private pickLatestOverride(bvid: string, aid: number): LocalWatchLaterEntry | undefined {
    const bk: string = bvidKey(bvid);
    const ak: string = aidKey(aid);
    const eBv: LocalWatchLaterEntry | undefined = bk !== '' ? this.localOverrides.get(bk) : undefined;
    const eAv: LocalWatchLaterEntry | undefined = ak !== '' ? this.localOverrides.get(ak) : undefined;
    if (eBv !== undefined && eAv !== undefined) {
      return eAv.updatedAt > eBv.updatedAt ? eAv : eBv;
    }
    return eBv !== undefined ? eBv : eAv;
  }

  private isGuardActive(entry: LocalWatchLaterEntry | undefined, nowMs: number): boolean {
    if (entry === undefined) {
      return false;
    }
    return nowMs >= entry.updatedAt && (nowMs - entry.updatedAt) < this.guardMs;
  }

  /** 记录用户主动加入/移出稍后再看的权威操作结果，同步更新内存集合与 20 秒防回弹保护 */
  rememberUserAction(
    authTag: string,
    bvid: string,
    aid: number,
    added: boolean,
    nowMs: number = Date.now()
  ): boolean {
    const cleanTag: string = normalizeAuthTag(authTag);
    if (cleanTag === '') {
      this.syncAccountTag('');
      return false;
    }
    this.syncAccountTag(cleanTag);
    const cleanBv: string = normalizeWatchLaterBvid(bvid);
    const cleanAid: number = normalizeWatchLaterAid(aid);
    if (cleanBv === '' && cleanAid <= 0) {
      return false;
    }

    const prev: boolean | undefined = this.resolveState(cleanTag, cleanBv, cleanAid, nowMs);
    if (added) {
      if (cleanBv !== '') {
        this.serverBvids.add(cleanBv);
      }
      if (cleanAid > 0) {
        this.serverAids.add(cleanAid);
      }
    } else {
      if (cleanBv !== '') {
        this.serverBvids.delete(cleanBv);
      }
      if (cleanAid > 0) {
        this.serverAids.delete(cleanAid);
      }
    }

    const entry: LocalWatchLaterEntry = {
      bvid: cleanBv,
      aid: cleanAid,
      added: added,
      updatedAt: nowMs
    };
    this.putOverride(bvidKey(cleanBv), entry);
    this.putOverride(aidKey(cleanAid), entry);
    return prev !== added;
  }

  /**
   * 吸收服务端 /x/v2/history/toview/web 返回的一页稍后再看数据：
   * - 第 1 页刷新时以服务端最新快照重建集合，同时保护仍在 20 秒窗口内的本地增删操作防回弹；
   * - 当第 1 页完整覆盖 totalCount 时标记 serverListComplete=true，未命中项可确定为 false；
   * - 第 2 页及以后执行增量并集吸收（同样尊重 20 秒内的本地移除保护）。
   */
  ingestServerPage(
    authTag: string,
    page: number,
    items: WatchLaterItemRef[],
    totalCount: number,
    nowMs: number = Date.now()
  ): boolean {
    const cleanTag: string = normalizeAuthTag(authTag);
    if (cleanTag === '') {
      this.syncAccountTag('');
      return false;
    }
    this.syncAccountTag(cleanTag);

    const safePage: number = Number.isFinite(page) && page > 0 ? Math.floor(page) : 1;
    const safeTotal: number = Number.isFinite(totalCount) && totalCount >= 0 ? Math.floor(totalCount) : items.length;

    if (safePage <= 1) {
      const nextBvids: Set<string> = new Set<string>();
      const nextAids: Set<number> = new Set<number>();
      for (let i = 0; i < items.length; i++) {
        const cleanBv: string = normalizeWatchLaterBvid(items[i].bvid);
        const cleanAid: number = normalizeWatchLaterAid(items[i].aid);
        if (cleanBv === '' && cleanAid <= 0) {
          continue;
        }
        const ov: LocalWatchLaterEntry | undefined = this.pickLatestOverride(cleanBv, cleanAid);
        if (ov !== undefined && !ov.added && this.isGuardActive(ov, nowMs)) {
          continue;
        }
        if (cleanBv !== '') {
          nextBvids.add(cleanBv);
        }
        if (cleanAid > 0) {
          nextAids.add(cleanAid);
        }
      }

      const complete: boolean = items.length >= safeTotal;
      const expiredKeys: string[] = [];
      this.localOverrides.forEach((ov: LocalWatchLaterEntry, key: string) => {
        if (this.isGuardActive(ov, nowMs)) {
          if (ov.added) {
            if (ov.bvid !== '') {
              nextBvids.add(ov.bvid);
            }
            if (ov.aid > 0) {
              nextAids.add(ov.aid);
            }
          } else {
            if (ov.bvid !== '') {
              nextBvids.delete(ov.bvid);
            }
            if (ov.aid > 0) {
              nextAids.delete(ov.aid);
            }
          }
        } else if (complete) {
          expiredKeys.push(key);
        } else {
          // 列表超单页未完整拉取时，服务端页内已同步或已移除的旧覆盖即可清理
          const inPage: boolean = (ov.bvid !== '' && nextBvids.has(ov.bvid)) ||
            (ov.aid > 0 && nextAids.has(ov.aid));
          if ((ov.added && inPage) || (!ov.added && !inPage)) {
            expiredKeys.push(key);
          }
        }
      });
      for (let i = 0; i < expiredKeys.length; i++) {
        this.localOverrides.delete(expiredKeys[i]);
      }

      let changed: boolean = this.serverBvids.size !== nextBvids.size ||
        this.serverAids.size !== nextAids.size ||
        this.serverListComplete !== complete;
      if (!changed) {
        nextBvids.forEach((bv: string) => {
          if (!this.serverBvids.has(bv)) {
            changed = true;
          }
        });
      }
      if (!changed) {
        nextAids.forEach((id: number) => {
          if (!this.serverAids.has(id)) {
            changed = true;
          }
        });
      }
      this.serverBvids = nextBvids;
      this.serverAids = nextAids;
      this.serverListComplete = complete;
      this.lastServerSyncAt = nowMs;
      return changed;
    }

    let pageChanged: boolean = false;
    for (let i = 0; i < items.length; i++) {
      const cleanBv: string = normalizeWatchLaterBvid(items[i].bvid);
      const cleanAid: number = normalizeWatchLaterAid(items[i].aid);
      if (cleanBv === '' && cleanAid <= 0) {
        continue;
      }
      const ov: LocalWatchLaterEntry | undefined = this.pickLatestOverride(cleanBv, cleanAid);
      if (ov !== undefined && !ov.added && this.isGuardActive(ov, nowMs)) {
        continue;
      }
      if (cleanBv !== '' && !this.serverBvids.has(cleanBv)) {
        this.serverBvids.add(cleanBv);
        pageChanged = true;
      }
      if (cleanAid > 0 && !this.serverAids.has(cleanAid)) {
        this.serverAids.add(cleanAid);
        pageChanged = true;
      }
    }
    return pageChanged;
  }

  /** 解析指定视频当前稍后再看态；未知时返回 undefined */
  resolveState(
    authTag: string,
    bvid: string,
    aid: number = 0,
    nowMs: number = Date.now()
  ): boolean | undefined {
    const cleanTag: string = normalizeAuthTag(authTag);
    if (cleanTag === '') {
      return false;
    }
    if (this.activeAccountTag !== cleanTag) {
      return undefined;
    }
    const cleanBv: string = normalizeWatchLaterBvid(bvid);
    const cleanAid: number = normalizeWatchLaterAid(aid);
    if (cleanBv === '' && cleanAid <= 0) {
      return false;
    }

    const ov: LocalWatchLaterEntry | undefined = this.pickLatestOverride(cleanBv, cleanAid);
    if (ov !== undefined && this.isGuardActive(ov, nowMs)) {
      return ov.added;
    }

    const inServer: boolean = (cleanBv !== '' && this.serverBvids.has(cleanBv)) ||
      (cleanAid > 0 && this.serverAids.has(cleanAid));
    if (inServer) {
      if (ov !== undefined && !ov.added && ov.updatedAt > this.lastServerSyncAt) {
        return false;
      }
      return true;
    }

    if (ov !== undefined) {
      if (ov.added && (!this.serverListComplete || ov.updatedAt >= this.lastServerSyncAt)) {
        return true;
      }
      if (!ov.added) {
        return false;
      }
    }

    if (this.serverListComplete && this.lastServerSyncAt > 0) {
      return false;
    }
    return undefined;
  }

  hasKnownState(
    authTag: string,
    bvid: string,
    aid: number = 0,
    nowMs: number = Date.now()
  ): boolean {
    return this.resolveState(authTag, bvid, aid, nowMs) !== undefined;
  }

  isInWatchLater(
    authTag: string,
    bvid: string,
    aid: number = 0,
    nowMs: number = Date.now()
  ): boolean {
    return this.resolveState(authTag, bvid, aid, nowMs) === true;
  }

  /** 判断指定视频是否正处于 20 秒本地「已移出稍后再看」防回弹保护期内 */
  isLocallyRemovedUnderGuard(
    authTag: string,
    bvid: string,
    aid: number = 0,
    nowMs: number = Date.now()
  ): boolean {
    const cleanTag: string = normalizeAuthTag(authTag);
    if (cleanTag === '' || this.activeAccountTag !== cleanTag) {
      return false;
    }
    const cleanBv: string = normalizeWatchLaterBvid(bvid);
    const cleanAid: number = normalizeWatchLaterAid(aid);
    if (cleanBv === '' && cleanAid <= 0) {
      return false;
    }
    const ov: LocalWatchLaterEntry | undefined = this.pickLatestOverride(cleanBv, cleanAid);
    return ov !== undefined && !ov.added && this.isGuardActive(ov, nowMs);
  }

  needsServerSync(
    authTag: string,
    nowMs: number = Date.now(),
    ttlMs: number = WATCH_LATER_SYNC_TTL_MS
  ): boolean {
    const cleanTag: string = normalizeAuthTag(authTag);
    if (cleanTag === '') {
      return false;
    }
    if (this.activeAccountTag !== cleanTag || this.lastServerSyncAt <= 0) {
      return true;
    }
    return nowMs < this.lastServerSyncAt || (nowMs - this.lastServerSyncAt) >= Math.max(0, ttlMs);
  }

  clear(): void {
    this.activeAccountTag = '';
    this.resetAll();
  }
}

/** 过滤掉服务端读副本延迟尚未同步删除、但仍处于 20 秒本地移除保护期内的稍后再看条目并校准总数 */
export function filterGuardedRemovedWatchLater<T extends WatchLaterItemRef>(
  store: WatchLaterStateStore,
  authTag: string,
  items: T[],
  totalCount: number,
  nowMs: number = Date.now()
): WatchLaterListPruneResult<T> {
  const safeTotal: number = Number.isFinite(totalCount) && totalCount > 0 ? Math.floor(totalCount) : items.length;
  const kept: T[] = [];
  let removedCount: number = 0;
  for (let i = 0; i < items.length; i++) {
    const it: T = items[i];
    if (store.isLocallyRemovedUnderGuard(authTag, it.bvid, it.aid, nowMs)) {
      removedCount += 1;
    } else {
      kept.push(it);
    }
  }
  const nextTotal: number = removedCount > 0
    ? Math.max(kept.length, safeTotal - removedCount)
    : Math.max(kept.length, safeTotal);
  return {
    items: kept,
    totalCount: nextTotal,
    removedCount: removedCount
  };
}

export const sharedWatchLaterStore: WatchLaterStateStore = new WatchLaterStateStore();
