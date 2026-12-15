/**
 * 视频/合集/系列观看进度纯逻辑核心（零 HarmonyOS SDK 依赖，可直接单测）：
 * - 统一规范 BV 号与分 P/番剧键，融合本地续播进度、账号云端历史进度与当前播放实时位置；
 * - 统一判定「已看完」阈值、进度条视觉比例与文案（已看完 / 已看 XX%），对齐「我的」页历史记录风格；
 * - 提供按账号身份隔离的内存级云端/实时进度索引，支持登出/切号自动隔离、删史/清史同步清除与提早终止翻页。
 */

export interface WatchProgressRecord {
  progressSec: number;
  durationSec: number;
  completed: boolean;
  updatedAtMs: number;
  source: 'local' | 'cloud' | 'live';
}

export interface WatchProgressIngestItem {
  bvid: string;
  cid?: number;
  epId?: number;
  progressSec: number;
  durationSec: number;
  completed?: boolean;
  viewAtSec?: number;
}

export interface WatchProgressDisplay {
  hasProgress: boolean;
  completed: boolean;
  progressSec: number;
  durationSec: number;
  /** 0..1 进度条填充比例（未看为 0，部分观看保底 >= minVisibleRatio，已看完为 1） */
  barRatio: number;
  /** 0..100 整型百分比 */
  percent: number;
  /** 简洁状态文案：'' | '已看完' | '已看 XX%' */
  label: string;
}

export interface WatchProgressMergeInput {
  durationSec: number;
  live?: WatchProgressRecord | null;
  local?: WatchProgressRecord | null;
  cloud?: WatchProgressRecord | null;
  embeddedProgressSec?: number;
  embeddedCompleted?: boolean;
  minVisibleRatio?: number;
}

export interface WatchProgressSummary {
  totalCount: number;
  watchedCount: number;
  completedCount: number;
}

export const EMPTY_WATCH_PROGRESS_DISPLAY: WatchProgressDisplay = {
  hasProgress: false,
  completed: false,
  progressSec: 0,
  durationSec: 0,
  barRatio: 0,
  percent: 0,
  label: ''
};

export const WATCH_PROGRESS_CLOUD_TTL_MS: number = 120000;
const WATCH_PROGRESS_DEFAULT_MIN_BAR: number = 0.06;

/**
 * 归一化视频 BV 号：仅统一前缀 `BV1` 大小写，严格保留 Base58 负载区分大小写。
 */
export function normalizeWatchBvid(raw: string): string {
  const trimmed: string = (raw ?? '').trim();
  if (trimmed === '') {
    return '';
  }
  if (/^bv1/i.test(trimmed)) {
    return 'BV1' + trimmed.substring(3);
  }
  return trimmed;
}

/**
 * 统一判定视频是否已看完：
 * - 显式 completed 标志或 B 站云端 progress === -1 均视为已看完；
 * - 常规视频（>= 30s）：进度 >= 98% 或距片尾 <= 5s 且 >= 92%；
 * - 短视频（< 30s）：进度 >= 98% 或距片尾 <= 1s 且 >= 95%（防止 10s 短视频刚看 5s 就误判已看完）。
 */
export function isWatchProgressCompleted(
  progressSec: number,
  durationSec: number,
  explicitCompleted: boolean = false
): boolean {
  if (explicitCompleted) {
    return true;
  }
  if (Number.isFinite(progressSec) && progressSec < 0) {
    return true;
  }
  if (!Number.isFinite(progressSec) || !Number.isFinite(durationSec) || progressSec <= 0 || durationSec <= 0) {
    return false;
  }
  const ratio: number = progressSec / durationSec;
  if (ratio >= 0.98) {
    return true;
  }
  const remaining: number = durationSec - progressSec;
  if (durationSec >= 30) {
    return remaining <= 5 && ratio >= 0.92;
  }
  return remaining <= 1 && ratio >= 0.95;
}

/**
 * 将单条进度数据转换为标准展示模型（进度条比例 + 百分比 + 文本标签）。
 */
export function resolveWatchProgressDisplay(
  progressSec: number,
  durationSec: number,
  explicitCompleted: boolean = false,
  minVisibleRatio: number = WATCH_PROGRESS_DEFAULT_MIN_BAR
): WatchProgressDisplay {
  const safeDur: number = Number.isFinite(durationSec) && durationSec > 0 ? Math.floor(durationSec) : 0;
  const safeMinRatio: number = Number.isFinite(minVisibleRatio)
    ? Math.max(0.02, Math.min(0.15, minVisibleRatio))
    : WATCH_PROGRESS_DEFAULT_MIN_BAR;

  if (isWatchProgressCompleted(progressSec, safeDur, explicitCompleted)) {
    const cleanDoneSec: number = safeDur > 0
      ? safeDur
      : (Number.isFinite(progressSec) && progressSec > 0 ? Math.floor(progressSec) : 0);
    return {
      hasProgress: true,
      completed: true,
      progressSec: cleanDoneSec,
      durationSec: safeDur,
      barRatio: 1,
      percent: 100,
      label: '已看完'
    };
  }

  if (!Number.isFinite(progressSec) || progressSec < 1 || safeDur <= 0) {
    return EMPTY_WATCH_PROGRESS_DISPLAY;
  }

  const cleanSec: number = Math.min(safeDur, Math.floor(progressSec));
  const rawRatio: number = Math.max(0, Math.min(1, cleanSec / safeDur));
  const barRatio: number = Math.max(safeMinRatio, Math.min(0.99, rawRatio));
  const percent: number = Math.max(1, Math.min(99, Math.round(rawRatio * 100)));
  return {
    hasProgress: true,
    completed: false,
    progressSec: cleanSec,
    durationSec: safeDur,
    barRatio: barRatio,
    percent: percent,
    label: '已看 ' + String(percent) + '%'
  };
}

function hasRecordSignal(rec: WatchProgressRecord | null | undefined): boolean {
  if (rec === null || rec === undefined) {
    return false;
  }
  return rec.completed || rec.progressSec < 0 || rec.progressSec >= 1;
}

function effectiveDurationForMerge(
  baseDur: number,
  a: WatchProgressRecord | null | undefined,
  b: WatchProgressRecord | null | undefined
): number {
  if (Number.isFinite(baseDur) && baseDur > 0) {
    return Math.floor(baseDur);
  }
  if (a !== null && a !== undefined && Number.isFinite(a.durationSec) && a.durationSec > 0) {
    return Math.floor(a.durationSec);
  }
  if (b !== null && b !== undefined && Number.isFinite(b.durationSec) && b.durationSec > 0) {
    return Math.floor(b.durationSec);
  }
  return 0;
}

/**
 * 合并多源观看进度（实时播控 > 本地最新 vs 云端历史按时间戳仲裁 > 卡片内嵌进度）：
 * - 若实时播控存在有效进度（>= 1s 或已完成），优先展示实时进度；缓冲初始 0s 不覆盖已有进度防闪烁；
 * - 本地与云端并存时：双方均有有效时间戳则较新者胜出（15s 内优先本地，60s 内同会话防时钟偏差回卷）；
 *   缺少本地时间戳的旧版记录则优先已完成态或较大秒数，确保多端已看记录不被陈旧本地零值覆盖。
 */
export function mergeWatchProgressRecords(input: WatchProgressMergeInput): WatchProgressDisplay {
  const minRatio: number = input.minVisibleRatio ?? WATCH_PROGRESS_DEFAULT_MIN_BAR;
  const live: WatchProgressRecord | null = input.live ?? null;
  const local: WatchProgressRecord | null = input.local ?? null;
  const cloud: WatchProgressRecord | null = input.cloud ?? null;

  if (hasRecordSignal(live) && live !== null) {
    const newestOtherTs: number = Math.max(
      local !== null ? local.updatedAtMs : 0,
      cloud !== null ? cloud.updatedAtMs : 0
    );
    if (live.updatedAtMs <= 0 || newestOtherTs <= 0 || live.updatedAtMs + 2000 >= newestOtherTs) {
      const dur: number = effectiveDurationForMerge(input.durationSec, live, local ?? cloud);
      return resolveWatchProgressDisplay(live.progressSec, dur, live.completed, minRatio);
    }
  }

  let winner: WatchProgressRecord | null = null;
  const hasLocal: boolean = hasRecordSignal(local);
  const hasCloud: boolean = hasRecordSignal(cloud);
  if (hasLocal && hasCloud && local !== null && cloud !== null) {
    if (local.updatedAtMs > 0 && cloud.updatedAtMs > 0) {
      const cloudLeadMs: number = cloud.updatedAtMs - local.updatedAtMs;
      if (cloudLeadMs <= 15000) {
        // 本地最新或 15s 服务端缓存/时钟偏差窗口内：优先本地
        winner = local;
      } else if (cloudLeadMs <= 60000) {
        // 同一次观看会话（60s 内）遇轻微端云时钟偏差时，防止低进度云端缓存回卷本地已完成/更高进度
        if (local.completed && !cloud.completed) {
          winner = local;
        } else if (cloud.completed && !local.completed) {
          winner = cloud;
        } else {
          winner = cloud.progressSec >= local.progressSec ? cloud : local;
        }
      } else {
        winner = cloud;
      }
    } else if (local.updatedAtMs > 0) {
      winner = local;
    } else if (cloud.completed && !local.completed) {
      winner = cloud;
    } else if (local.completed && !cloud.completed) {
      winner = local;
    } else {
      winner = cloud.progressSec > local.progressSec ? cloud : local;
    }
  } else if (hasLocal && local !== null) {
    winner = local;
  } else if (hasCloud && cloud !== null) {
    winner = cloud;
  }

  if (winner !== null) {
    const dur: number = effectiveDurationForMerge(input.durationSec, winner, local ?? cloud);
    return resolveWatchProgressDisplay(winner.progressSec, dur, winner.completed, minRatio);
  }

  const embSec: number = input.embeddedProgressSec ?? 0;
  const embDone: boolean = input.embeddedCompleted === true;
  if (embDone || embSec < 0 || embSec >= 1) {
    return resolveWatchProgressDisplay(embSec, input.durationSec, embDone, minRatio);
  }
  return EMPTY_WATCH_PROGRESS_DISPLAY;
}

/** 将 0..1 进度比例格式化为 ArkUI 百分比宽度字符串（保留 1 位小数，避免浮点长尾）。 */
export function formatWatchProgressPercentWidth(barRatio: number): string {
  if (!Number.isFinite(barRatio) || barRatio <= 0) {
    return '0%';
  }
  const clamped: number = Math.max(0, Math.min(1, barRatio));
  const pct: number = Math.round(clamped * 1000) / 10;
  return String(pct) + '%';
}

/** 汇总合集已看/已看完集数。 */
export function countWatchedDisplays(displays: WatchProgressDisplay[]): WatchProgressSummary {
  let watched: number = 0;
  let completed: number = 0;
  for (let i = 0; i < displays.length; i++) {
    const d: WatchProgressDisplay = displays[i];
    if (d.hasProgress) {
      watched += 1;
      if (d.completed) {
        completed += 1;
      }
    }
  }
  return {
    totalCount: displays.length,
    watchedCount: watched,
    completedCount: completed
  };
}

/** 生成选集弹窗副标题文案（未看任何集时保持原文案不变；有观看记录时附加已看进度摘要）。 */
export function formatSeasonWatchedHeader(
  currentIdx: number,
  totalCount: number,
  watchedCount: number,
  completedCount: number = 0
): string {
  const safeTotal: number = Math.max(0, Math.floor(totalCount));
  const safeCur: number = safeTotal > 0 ? Math.max(1, Math.min(safeTotal, Math.floor(currentIdx) + 1)) : 0;
  const base: string = '当前播放第 ' + String(safeCur) + ' / ' + String(safeTotal) + ' 集';
  const safeWatched: number = Math.max(0, Math.min(safeTotal, Math.floor(watchedCount)));
  const safeDone: number = Math.max(0, Math.min(safeWatched, Math.floor(completedCount)));
  if (safeWatched <= 0) {
    return base;
  }
  if (safeDone >= safeTotal && safeTotal > 0) {
    return base + ' · 全部已看完';
  }
  return base + ' · 已看 ' + String(safeWatched) + ' 集';
}

function recordEquals(a: WatchProgressRecord | undefined, b: WatchProgressRecord): boolean {
  if (a === undefined) {
    return false;
  }
  return a.completed === b.completed &&
    Math.abs(a.progressSec - b.progressSec) < 1 &&
    a.durationSec === b.durationSec &&
    a.source === b.source &&
    Math.abs(a.updatedAtMs - b.updatedAtMs) < 1500;
}

/**
 * 按账号身份隔离的内存级云端/实时观看进度索引（零 SDK 依赖，支持 LRU 封顶与单测）：
 * - `cloudByKey` 存储来自 B 站历史记录/稍后再看/player-v2 的云端进度；
 * - `liveByKey` 存储当前播放会话的实时播控快照（开合集面板即时可见，不等待 12s 心跳周期）；
 * - 登出或切换账号时按 identity 自动隔离并清空旧账号云端记录，防止跨账号串台。
 */
export class WatchProgressMemoryIndex {
  private readonly maxEntries: number;
  private boundIdentity: string = '';
  private cloudByKey: Map<string, WatchProgressRecord> = new Map<string, WatchProgressRecord>();
  private liveByKey: Map<string, WatchProgressRecord> = new Map<string, WatchProgressRecord>();
  private lastCloudSyncAtMs: number = 0;

  constructor(maxEntries: number = 1200) {
    this.maxEntries = Math.max(100, Math.floor(maxEntries));
  }

  private ensureIdentity(identity: string): void {
    const cleanId: string = (identity ?? '').trim();
    if (this.boundIdentity !== cleanId) {
      this.boundIdentity = cleanId;
      this.cloudByKey.clear();
      this.liveByKey.clear();
      this.lastCloudSyncAtMs = 0;
    }
  }

  private putCapped(map: Map<string, WatchProgressRecord>, key: string, rec: WatchProgressRecord): boolean {
    const prev: WatchProgressRecord | undefined = map.get(key);
    if (recordEquals(prev, rec)) {
      return false;
    }
    if (prev !== undefined) {
      map.delete(key);
    }
    map.set(key, rec);
    while (map.size > this.maxEntries) {
      const first: IteratorResult<string> = map.keys().next();
      if (first.done) {
        break;
      }
      map.delete(first.value);
    }
    return true;
  }

  private buildKeys(bvid: string, cid: number = 0, epId: number = 0): string[] {
    const keys: string[] = [];
    const normBv: string = normalizeWatchBvid(bvid);
    const cleanCid: number = Number.isFinite(cid) && cid > 0 ? Math.floor(cid) : 0;
    const cleanEp: number = Number.isFinite(epId) && epId > 0 ? Math.floor(epId) : 0;
    if (normBv !== '' && cleanCid > 0) {
      keys.push(normBv + ':' + String(cleanCid));
    }
    if (normBv !== '') {
      keys.push(normBv);
    }
    if (cleanEp > 0) {
      keys.push('ep:' + String(cleanEp));
    }
    return keys;
  }

  clearAll(): void {
    this.boundIdentity = '';
    this.cloudByKey.clear();
    this.liveByKey.clear();
    this.lastCloudSyncAtMs = 0;
  }

  clearLiveOnly(): void {
    this.liveByKey.clear();
  }

  ingestCloudItems(identity: string, items: WatchProgressIngestItem[], nowMs: number = Date.now()): boolean {
    this.ensureIdentity(identity);
    let changed: boolean = false;
    for (let i = 0; i < items.length; i++) {
      const it: WatchProgressIngestItem = items[i];
      const keys: string[] = this.buildKeys(it.bvid, it.cid ?? 0, it.epId ?? 0);
      if (keys.length === 0) {
        continue;
      }
      const dur: number = Number.isFinite(it.durationSec) && it.durationSec > 0 ? Math.floor(it.durationSec) : 0;
      const done: boolean = isWatchProgressCompleted(it.progressSec, dur, it.completed === true);
      const sec: number = done
        ? (dur > 0 ? dur : Math.max(0, Math.floor(it.progressSec)))
        : (Number.isFinite(it.progressSec) && it.progressSec > 0 ? Math.floor(it.progressSec) : 0);
      if (!done && sec < 1) {
        continue;
      }
      const tsMs: number = (it.viewAtSec !== undefined && Number.isFinite(it.viewAtSec) && it.viewAtSec > 0)
        ? Math.floor(it.viewAtSec * 1000)
        : Math.floor(nowMs);
      const rec: WatchProgressRecord = {
        progressSec: sec,
        durationSec: dur,
        completed: done,
        updatedAtMs: tsMs,
        source: 'cloud'
      };
      for (let k = 0; k < keys.length; k++) {
        const key: string = keys[k];
        const prev: WatchProgressRecord | undefined = this.cloudByKey.get(key);
        // 云端历史按新旧分页拉取：避免旧页的历史覆盖新页刚写入的同一视频记录
        if (prev !== undefined && prev.updatedAtMs > 0 && tsMs > 0 && tsMs < prev.updatedAtMs) {
          continue;
        }
        if (this.putCapped(this.cloudByKey, key, rec)) {
          changed = true;
        }
      }
    }
    return changed;
  }

  updateLive(
    identity: string,
    bvid: string,
    cid: number,
    progressSec: number,
    durationSec: number,
    completed: boolean,
    nowMs: number = Date.now(),
    epId: number = 0
  ): boolean {
    this.ensureIdentity(identity);
    const keys: string[] = this.buildKeys(bvid, cid, epId);
    if (keys.length === 0) {
      return false;
    }
    const dur: number = Number.isFinite(durationSec) && durationSec > 0 ? Math.floor(durationSec) : 0;
    const done: boolean = isWatchProgressCompleted(progressSec, dur, completed);
    const sec: number = done
      ? (dur > 0 ? dur : Math.max(1, Math.floor(progressSec)))
      : (Number.isFinite(progressSec) && progressSec >= 1 ? Math.floor(progressSec) : 0);
    if (!done && sec < 1) {
      return false;
    }
    const rec: WatchProgressRecord = {
      progressSec: sec,
      durationSec: dur,
      completed: done,
      updatedAtMs: Math.floor(nowMs),
      source: 'live'
    };
    // 实时槽仅承载当前活跃播放会话，切视频时替换旧槽防陈旧 live 记录掩盖更新后的云端历史
    this.liveByKey.clear();
    let changed: boolean = false;
    for (let k = 0; k < keys.length; k++) {
      if (this.putCapped(this.liveByKey, keys[k], rec)) {
        changed = true;
      }
    }
    return changed;
  }

  removeEntry(identity: string, bvid: string, epId: number = 0): boolean {
    this.ensureIdentity(identity);
    const normBv: string = normalizeWatchBvid(bvid);
    const cleanEp: number = Number.isFinite(epId) && epId > 0 ? Math.floor(epId) : 0;
    let removed: boolean = false;
    const prefix: string = normBv !== '' ? (normBv + ':') : '';
    const epKey: string = cleanEp > 0 ? ('ep:' + String(cleanEp)) : '';

    const pruneMap = (map: Map<string, WatchProgressRecord>): void => {
      const toDel: string[] = [];
      map.forEach((_val: WatchProgressRecord, key: string) => {
        if ((normBv !== '' && (key === normBv || key.startsWith(prefix))) || (epKey !== '' && key === epKey)) {
          toDel.push(key);
        }
      });
      for (let i = 0; i < toDel.length; i++) {
        map.delete(toDel[i]);
        removed = true;
      }
    };
    pruneMap(this.cloudByKey);
    pruneMap(this.liveByKey);
    return removed;
  }

  lookupCloud(
    identity: string,
    bvid: string,
    cid: number = 0,
    epId: number = 0,
    strictCid: boolean = false
  ): WatchProgressRecord | null {
    this.ensureIdentity(identity);
    return this.lookupInMap(this.cloudByKey, bvid, cid, epId, strictCid);
  }

  lookupLive(
    identity: string,
    bvid: string,
    cid: number = 0,
    epId: number = 0,
    strictCid: boolean = false
  ): WatchProgressRecord | null {
    this.ensureIdentity(identity);
    return this.lookupInMap(this.liveByKey, bvid, cid, epId, strictCid);
  }

  private lookupInMap(
    map: Map<string, WatchProgressRecord>,
    bvid: string,
    cid: number,
    epId: number,
    strictCid: boolean
  ): WatchProgressRecord | null {
    const normBv: string = normalizeWatchBvid(bvid);
    const cleanCid: number = Number.isFinite(cid) && cid > 0 ? Math.floor(cid) : 0;
    const cleanEp: number = Number.isFinite(epId) && epId > 0 ? Math.floor(epId) : 0;
    if (normBv !== '' && cleanCid > 0) {
      const byPart: WatchProgressRecord | undefined = map.get(normBv + ':' + String(cleanCid));
      if (byPart !== undefined) {
        return byPart;
      }
      if (strictCid) {
        return null;
      }
    }
    if (cleanEp > 0) {
      const byEp: WatchProgressRecord | undefined = map.get('ep:' + String(cleanEp));
      if (byEp !== undefined) {
        return byEp;
      }
    }
    if (normBv !== '') {
      const byBv: WatchProgressRecord | undefined = map.get(normBv);
      if (byBv !== undefined) {
        return byBv;
      }
    }
    return null;
  }

  hasAllTargets(identity: string, bvids: string[]): boolean {
    this.ensureIdentity(identity);
    if (bvids.length === 0) {
      return true;
    }
    let validCount: number = 0;
    for (let i = 0; i < bvids.length; i++) {
      const k: string = normalizeWatchBvid(bvids[i]);
      if (k === '') {
        continue;
      }
      validCount += 1;
      if (!this.cloudByKey.has(k)) {
        return false;
      }
    }
    return validCount > 0;
  }

  shouldSyncCloud(
    identity: string,
    targetBvids: string[],
    nowMs: number = Date.now(),
    ttlMs: number = WATCH_PROGRESS_CLOUD_TTL_MS
  ): boolean {
    this.ensureIdentity(identity);
    if (this.lastCloudSyncAtMs <= 0) {
      return true;
    }
    if ((nowMs - this.lastCloudSyncAtMs) >= ttlMs) {
      return !this.hasAllTargets(identity, targetBvids);
    }
    return false;
  }

  markCloudSyncDone(identity: string, nowMs: number = Date.now()): void {
    this.ensureIdentity(identity);
    this.lastCloudSyncAtMs = Math.floor(nowMs);
  }

  size(): number {
    return this.cloudByKey.size;
  }
}

export const sharedWatchProgressIndex: WatchProgressMemoryIndex = new WatchProgressMemoryIndex();
