import { LiveDanmakuEmote, LiveEmoteItem, LiveEmotePackage } from '../../common/Types';
import { isLiveEmoteLocked, isLiveInlineEmotePkg } from './LiveEmoteProtocol';

export const LIVE_RECENT_PKG_ID: number = -1001;
export const LIVE_RECENT_PKG_TYPE: number = -1;
export const LIVE_RECENT_PKG_NAME: string = '常用';
export const LIVE_EMOTE_USAGE_MAX_ENTRIES: number = 160;
export const LIVE_EMOTE_RECENT_MAX_ITEMS: number = 24;
export const LIVE_EMOTE_HALF_LIFE_MS: number = 14 * 24 * 60 * 60 * 1000;
export const LIVE_EMOTE_SCORE_EPSILON: number = 0.0001;

export interface LiveEmoteUsageEntry {
  key: string;
  score: number;
  count: number;
  lastUsedAtMs: number;
}

export interface LiveRecentEmoteSections {
  inlineItems: LiveEmoteItem[];
  stickerItems: LiveEmoteItem[];
  stickerFirst: boolean;
}

export interface LiveEmoteDisplayResult {
  packages: LiveEmotePackage[];
  hasRecentPackage: boolean;
  recentCount: number;
}

interface RankedLiveEmoteCandidate {
  item: LiveEmoteItem;
  effectiveScore: number;
  lastUsedAtMs: number;
  count: number;
  orderIdx: number;
}

function asObj(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== null && v !== undefined && typeof v === 'object' && !Array.isArray(v)) {
    return v as Record<string, Object>;
  }
  return null;
}

function asNum(v: Object | undefined | null, fallback: number = 0): number {
  if (typeof v === 'number' && Number.isFinite(v)) {
    return v;
  }
  if (typeof v === 'string' && v.trim() !== '') {
    const n: number = Number(v);
    if (Number.isFinite(n)) {
      return n;
    }
  }
  return fallback;
}

/** 构造行内小表情（pkg_type === 3）的稳定使用记忆键，确保点选插入与弹幕文本发送命中同一身份 */
export function makeLiveInlineUsageKey(emojiToken: string): string {
  const clean: string = emojiToken.trim();
  if (clean === '') {
    return '';
  }
  return 'inline:' + clean;
}

/**
 * 为任意直播表情构造跨房间安全、防重名冲突的稳定记忆键：
 * - 行内小表情（pkg_type === 3）以 `inline:<emoji>` 为主键，跨直播间共享并与文本发送保持同键；
 * - 贴纸/大表情/房间专属/收藏集表情以 `u:<emoticonUnique>` 为主键，防止不同房间同名贴纸串味。
 */
export function resolveLiveEmoteUsageKey(item: LiveEmoteItem): string {
  const emoji: string = item.emoji.trim();
  const unique: string = item.emoticonUnique.trim();
  if (isLiveInlineEmotePkg(item.pkgType)) {
    if (emoji !== '') {
      return 'inline:' + emoji;
    }
    return unique !== '' ? ('u:' + unique) : '';
  }
  if (unique !== '') {
    return 'u:' + unique;
  }
  if (emoji !== '') {
    return 'p:' + String(item.pkgType) + ':' + String(item.pkgId) + ':' + emoji;
  }
  return '';
}

export function isLiveRecentEmotePkg(pkg: LiveEmotePackage | null | undefined): boolean {
  if (pkg === null || pkg === undefined) {
    return false;
  }
  return pkg.pkgType === LIVE_RECENT_PKG_TYPE && pkg.pkgId === LIVE_RECENT_PKG_ID;
}

export function liveEmotePkgTabKey(pkg: LiveEmotePackage): string {
  if (isLiveRecentEmotePkg(pkg)) {
    return 'recent';
  }
  return String(pkg.pkgType) + '_' + String(pkg.pkgId);
}

/** 基于 14 天指数半衰期计算当前有效 Frecency 分值（兼顾高频常用与近期使用习惯） */
export function computeEffectiveLiveEmoteScore(entry: LiveEmoteUsageEntry, nowMs: number): number {
  const baseScore: number = Number.isFinite(entry.score) && entry.score > 0
    ? entry.score
    : (Number.isFinite(entry.count) && entry.count > 0 ? entry.count : 0);
  if (baseScore <= 0) {
    return 0;
  }
  const refNow: number = Number.isFinite(nowMs) && nowMs > 0 ? nowMs : entry.lastUsedAtMs;
  const elapsedMs: number = Math.max(0, refNow - entry.lastUsedAtMs);
  if (elapsedMs <= 0) {
    return baseScore;
  }
  const decay: number = Math.pow(0.5, elapsedMs / LIVE_EMOTE_HALF_LIFE_MS);
  return baseScore * decay;
}

function roundScore(val: number): number {
  if (!Number.isFinite(val) || val <= 0) {
    return 0;
  }
  return Math.round(val * 1000) / 1000;
}

function compareUsageEntries(a: LiveEmoteUsageEntry, b: LiveEmoteUsageEntry, nowMs: number): number {
  const sa: number = computeEffectiveLiveEmoteScore(a, nowMs);
  const sb: number = computeEffectiveLiveEmoteScore(b, nowMs);
  if (Math.abs(sb - sa) > LIVE_EMOTE_SCORE_EPSILON) {
    return sb - sa;
  }
  if (b.lastUsedAtMs !== a.lastUsedAtMs) {
    return b.lastUsedAtMs - a.lastUsedAtMs;
  }
  if (b.count !== a.count) {
    return b.count - a.count;
  }
  return a.key < b.key ? -1 : (a.key > b.key ? 1 : 0);
}

export function normalizeLiveEmoteUsageEntries(
  rawEntries: LiveEmoteUsageEntry[],
  nowMs: number = Date.now(),
  maxEntries: number = LIVE_EMOTE_USAGE_MAX_ENTRIES
): LiveEmoteUsageEntry[] {
  const limit: number = Math.max(1, Math.min(500, Math.floor(maxEntries)));
  const merged: Map<string, LiveEmoteUsageEntry> = new Map<string, LiveEmoteUsageEntry>();
  for (let i = 0; i < rawEntries.length; i++) {
    const cur: LiveEmoteUsageEntry = rawEntries[i];
    const key: string = typeof cur.key === 'string' ? cur.key.trim() : '';
    if (key === '' || key.length > 160) {
      continue;
    }
    const count: number = Math.max(1, Math.floor(Number.isFinite(cur.count) ? cur.count : 1));
    const score: number = roundScore(
      Number.isFinite(cur.score) && cur.score > 0 ? cur.score : count
    );
    const ts: number = Number.isFinite(cur.lastUsedAtMs) && cur.lastUsedAtMs > 0
      ? Math.floor(cur.lastUsedAtMs)
      : 0;
    const prev: LiveEmoteUsageEntry | undefined = merged.get(key);
    if (prev === undefined) {
      merged.set(key, {
        key: key,
        score: score > 0 ? score : 1,
        count: count,
        lastUsedAtMs: ts
      });
    } else {
      const latestTs: number = Math.max(prev.lastUsedAtMs, ts);
      const prevEff: number = computeEffectiveLiveEmoteScore(prev, latestTs);
      const curEff: number = computeEffectiveLiveEmoteScore({
        key: key,
        score: score,
        count: count,
        lastUsedAtMs: ts
      }, latestTs);
      merged.set(key, {
        key: key,
        score: roundScore(Math.max(1, prevEff + curEff)),
        count: prev.count + count,
        lastUsedAtMs: latestTs
      });
    }
  }
  const out: LiveEmoteUsageEntry[] = Array.from(merged.values());
  out.sort((a: LiveEmoteUsageEntry, b: LiveEmoteUsageEntry) => compareUsageEntries(a, b, nowMs));
  return out.length > limit ? out.slice(0, limit) : out;
}

export function parseLiveEmoteUsageJson(
  raw: string,
  nowMs: number = Date.now(),
  maxEntries: number = LIVE_EMOTE_USAGE_MAX_ENTRIES
): LiveEmoteUsageEntry[] {
  const trimmed: string = raw.trim();
  if (trimmed === '') {
    return [];
  }
  try {
    const parsed: Object = JSON.parse(trimmed) as Object;
    if (!Array.isArray(parsed) || parsed.length === 0) {
      return [];
    }
    const list: LiveEmoteUsageEntry[] = [];
    for (let i = 0; i < parsed.length; i++) {
      const obj: Record<string, Object> | null = asObj(parsed[i] as Object);
      if (obj === null) {
        continue;
      }
      const rawKey: Object | undefined = obj['k'] !== undefined ? obj['k'] : obj['key'];
      const key: string = typeof rawKey === 'string' ? rawKey.trim() : '';
      if (key === '') {
        continue;
      }
      const count: number = Math.max(1, Math.floor(asNum(obj['c'] !== undefined ? obj['c'] : obj['count'], 1)));
      const score: number = asNum(obj['s'] !== undefined ? obj['s'] : obj['score'], count);
      const ts: number = Math.floor(asNum(obj['t'] !== undefined ? obj['t'] : obj['lastUsedAtMs'], 0));
      list.push({
        key: key,
        score: score > 0 ? score : count,
        count: count,
        lastUsedAtMs: ts > 0 ? ts : 0
      });
    }
    return normalizeLiveEmoteUsageEntries(list, nowMs, maxEntries);
  } catch (_e) {
    return [];
  }
}

export function serializeLiveEmoteUsage(entries: LiveEmoteUsageEntry[]): string {
  if (entries.length === 0) {
    return '[]';
  }
  const compact: Record<string, Object>[] = [];
  for (let i = 0; i < entries.length; i++) {
    const e: LiveEmoteUsageEntry = entries[i];
    if (e.key.trim() === '') {
      continue;
    }
    const row: Record<string, Object> = {};
    row['k'] = e.key.trim();
    row['s'] = roundScore(e.score > 0 ? e.score : Math.max(1, e.count));
    row['c'] = Math.max(1, Math.floor(e.count));
    row['t'] = Math.max(0, Math.floor(e.lastUsedAtMs));
    compact.push(row);
  }
  return JSON.stringify(compact);
}

/**
 * 记录一次直播表情使用事件（单次调用内对重复 key 去重，防止一条弹幕连发 5 个相同小表情刷爆权重）：
 * - 对既有记录按经过时间做半衰期衰减后 +1.0；
 * - 更新 `count` 与 `lastUsedAtMs`，并按最新有效分裁剪至容量上限。
 */
export function recordLiveEmoteUsageEntries(
  existing: LiveEmoteUsageEntry[],
  keys: string[],
  nowMs: number,
  maxEntries: number = LIVE_EMOTE_USAGE_MAX_ENTRIES
): LiveEmoteUsageEntry[] {
  const uniqueKeys: string[] = [];
  const seenKeys: Set<string> = new Set<string>();
  for (let i = 0; i < keys.length; i++) {
    const k: string = keys[i].trim();
    if (k !== '' && k.length <= 160 && !seenKeys.has(k)) {
      seenKeys.add(k);
      uniqueKeys.push(k);
    }
  }
  if (uniqueKeys.length === 0) {
    return existing.slice();
  }
  const refNow: number = Number.isFinite(nowMs) && nowMs > 0 ? Math.floor(nowMs) : Date.now();
  const byKey: Map<string, LiveEmoteUsageEntry> = new Map<string, LiveEmoteUsageEntry>();
  for (let i = 0; i < existing.length; i++) {
    const e: LiveEmoteUsageEntry = existing[i];
    byKey.set(e.key, {
      key: e.key,
      score: e.score,
      count: e.count,
      lastUsedAtMs: e.lastUsedAtMs
    });
  }
  for (let i = 0; i < uniqueKeys.length; i++) {
    const k: string = uniqueKeys[i];
    const prev: LiveEmoteUsageEntry | undefined = byKey.get(k);
    if (prev === undefined) {
      byKey.set(k, {
        key: k,
        score: 1,
        count: 1,
        lastUsedAtMs: refNow
      });
    } else {
      const decayed: number = computeEffectiveLiveEmoteScore(prev, refNow);
      byKey.set(k, {
        key: k,
        score: roundScore(decayed + 1),
        count: prev.count + 1,
        lastUsedAtMs: Math.max(prev.lastUsedAtMs, refNow)
      });
    }
  }
  return normalizeLiveEmoteUsageEntries(Array.from(byKey.values()), refNow, maxEntries);
}

/** 从已发送成功的直播弹幕文本与服务端回包 `emots` 中提取合法行内小表情使用键（去重保序） */
export function extractLiveInlineUsageKeysFromMessage(
  message: string,
  roomInlineUrls?: Record<string, string>,
  responseInlineEmotes?: Record<string, LiveDanmakuEmote>
): string[] {
  const out: string[] = [];
  const seen: Set<string> = new Set<string>();
  const pushToken = (tok: string): void => {
    const key: string = makeLiveInlineUsageKey(tok);
    if (key !== '' && !seen.has(key)) {
      seen.add(key);
      out.push(key);
    }
  };

  if (responseInlineEmotes !== undefined) {
    const respKeys: string[] = Object.keys(responseInlineEmotes);
    for (let i = 0; i < respKeys.length; i++) {
      const k: string = respKeys[i].trim();
      const em: LiveDanmakuEmote = responseInlineEmotes[respKeys[i]];
      const tok: string = em.emoji.trim() !== '' ? em.emoji.trim() : k;
      if (tok !== '') {
        pushToken(tok);
      }
    }
  }

  if (message !== '' && message.indexOf('[') >= 0 && roomInlineUrls !== undefined) {
    const re: RegExp = /\[[^\[\]\r\n]{1,64}\]/g;
    let m: RegExpExecArray | null = re.exec(message);
    while (m !== null) {
      const token: string = m[0];
      const url: string | undefined = roomInlineUrls[token];
      if (url !== undefined && url !== '') {
        pushToken(token);
      }
      m = re.exec(message);
    }
  }

  return out;
}

function compareRankedCandidates(a: RankedLiveEmoteCandidate, b: RankedLiveEmoteCandidate): number {
  if (Math.abs(b.effectiveScore - a.effectiveScore) > LIVE_EMOTE_SCORE_EPSILON) {
    return b.effectiveScore - a.effectiveScore;
  }
  if (b.lastUsedAtMs !== a.lastUsedAtMs) {
    return b.lastUsedAtMs - a.lastUsedAtMs;
  }
  if (b.count !== a.count) {
    return b.count - a.count;
  }
  return a.orderIdx - b.orderIdx;
}

/**
 * 基于当前直播间真实可用的表情包与本地使用记忆，构建最终展示的表情包列表：
 * 1. 仅匹配当前直播间实际返回且未锁定的表情，跨直播间自动隔离房间专属表情与失效/降级权限表情；
 * 2. 若至少命中 1 个可用常用表情，在最左侧（索引 0）插入虚拟「常用」分组（按 Frecency 降序）；
 * 3. 每个原生表情包内部同样将已用过且未锁定的常用表情提前到包内最前，未用过及锁定表情保持服务端原序。
 */
export function buildLiveEmoteDisplayPackages(
  rawPackages: LiveEmotePackage[],
  usageEntries: LiveEmoteUsageEntry[],
  nowMs: number = Date.now(),
  maxRecentItems: number = LIVE_EMOTE_RECENT_MAX_ITEMS
): LiveEmoteDisplayResult {
  if (rawPackages.length === 0) {
    return { packages: [], hasRecentPackage: false, recentCount: 0 };
  }
  if (usageEntries.length === 0) {
    return { packages: rawPackages.slice(), hasRecentPackage: false, recentCount: 0 };
  }

  const usageMap: Map<string, LiveEmoteUsageEntry> = new Map<string, LiveEmoteUsageEntry>();
  for (let i = 0; i < usageEntries.length; i++) {
    const e: LiveEmoteUsageEntry = usageEntries[i];
    if (e.key !== '') {
      usageMap.set(e.key, e);
    }
  }
  if (usageMap.size === 0) {
    return { packages: rawPackages.slice(), hasRecentPackage: false, recentCount: 0 };
  }

  const recentLimit: number = Math.max(1, Math.min(60, Math.floor(maxRecentItems)));
  const globalCandidates: RankedLiveEmoteCandidate[] = [];
  const seenRecentKeys: Set<string> = new Set<string>();
  const reorderedPkgs: LiveEmotePackage[] = [];
  let globalOrder: number = 0;

  for (let i = 0; i < rawPackages.length; i++) {
    const pkg: LiveEmotePackage = rawPackages[i];
    const pkgUsed: RankedLiveEmoteCandidate[] = [];
    const pkgRest: LiveEmoteItem[] = [];

    for (let j = 0; j < pkg.emoticons.length; j++) {
      const em: LiveEmoteItem = pkg.emoticons[j];
      const locked: boolean = isLiveEmoteLocked(em, pkg);
      const key: string = !locked ? resolveLiveEmoteUsageKey(em) : '';
      const hit: LiveEmoteUsageEntry | undefined = key !== '' ? usageMap.get(key) : undefined;
      if (hit !== undefined) {
        const eff: number = computeEffectiveLiveEmoteScore(hit, nowMs);
        if (eff > 0) {
          const cand: RankedLiveEmoteCandidate = {
            item: em,
            effectiveScore: eff,
            lastUsedAtMs: hit.lastUsedAtMs,
            count: hit.count,
            orderIdx: globalOrder++
          };
          pkgUsed.push(cand);
          if (!seenRecentKeys.has(key)) {
            seenRecentKeys.add(key);
            globalCandidates.push(cand);
          }
          continue;
        }
      }
      pkgRest.push(em);
    }

    if (pkgUsed.length > 0) {
      pkgUsed.sort(compareRankedCandidates);
      const nextItems: LiveEmoteItem[] = [];
      for (let k = 0; k < pkgUsed.length; k++) {
        nextItems.push(pkgUsed[k].item);
      }
      for (let k = 0; k < pkgRest.length; k++) {
        nextItems.push(pkgRest[k]);
      }
      reorderedPkgs.push({
        pkgId: pkg.pkgId,
        pkgName: pkg.pkgName,
        pkgDescript: pkg.pkgDescript,
        pkgType: pkg.pkgType,
        pkgPerm: pkg.pkgPerm,
        currentCover: pkg.currentCover,
        unlockShowText: pkg.unlockShowText,
        emoticons: nextItems
      });
    } else {
      reorderedPkgs.push(pkg);
    }
  }

  if (globalCandidates.length === 0) {
    return { packages: reorderedPkgs, hasRecentPackage: false, recentCount: 0 };
  }

  globalCandidates.sort(compareRankedCandidates);
  const recentItems: LiveEmoteItem[] = [];
  const cap: number = Math.min(recentLimit, globalCandidates.length);
  for (let i = 0; i < cap; i++) {
    recentItems.push(globalCandidates[i].item);
  }

  const recentPkg: LiveEmotePackage = {
    pkgId: LIVE_RECENT_PKG_ID,
    pkgName: LIVE_RECENT_PKG_NAME,
    pkgDescript: '最近与高频使用的直播表情',
    pkgType: LIVE_RECENT_PKG_TYPE,
    pkgPerm: 1,
    currentCover: '',
    unlockShowText: '',
    emoticons: recentItems
  };

  const finalPkgs: LiveEmotePackage[] = [recentPkg];
  for (let i = 0; i < reorderedPkgs.length; i++) {
    finalPkgs.push(reorderedPkgs[i]);
  }
  return {
    packages: finalPkgs,
    hasRecentPackage: true,
    recentCount: recentItems.length
  };
}

/** 将虚拟「常用」分组内的表情按行内小表情与贴纸/大表情分拆，并依据排名第一的表情类型决定谁置顶展示 */
export function partitionLiveRecentEmotes(items: LiveEmoteItem[]): LiveRecentEmoteSections {
  const inlineItems: LiveEmoteItem[] = [];
  const stickerItems: LiveEmoteItem[] = [];
  for (let i = 0; i < items.length; i++) {
    const em: LiveEmoteItem = items[i];
    if (isLiveInlineEmotePkg(em.pkgType)) {
      inlineItems.push(em);
    } else {
      stickerItems.push(em);
    }
  }
  const stickerFirst: boolean = items.length > 0 && !isLiveInlineEmotePkg(items[0].pkgType);
  return {
    inlineItems: inlineItems,
    stickerItems: stickerItems,
    stickerFirst: stickerFirst
  };
}

/** 从原生表情包列表中找回某个表情（含来自「常用」虚拟包的表情）真实归属的原生 `LiveEmotePackage` */
export function findOriginLiveEmotePackage(
  rawPackages: LiveEmotePackage[],
  item: LiveEmoteItem
): LiveEmotePackage | null {
  for (let i = 0; i < rawPackages.length; i++) {
    const pkg: LiveEmotePackage = rawPackages[i];
    if (pkg.pkgType === item.pkgType && pkg.pkgId === item.pkgId) {
      return pkg;
    }
  }
  return null;
}

/** 根据目标 Tab 键计算展示包列表中的安全选中索引（用户未手动切换过时始终自动落在索引 0） */
export function resolveLiveEmoteActivePkgIndex(
  displayPackages: LiveEmotePackage[],
  preferredTabKey: string,
  userPickedTab: boolean
): number {
  if (displayPackages.length === 0) {
    return 0;
  }
  if (!userPickedTab || preferredTabKey === '') {
    return 0;
  }
  for (let i = 0; i < displayPackages.length; i++) {
    if (liveEmotePkgTabKey(displayPackages[i]) === preferredTabKey) {
      return i;
    }
  }
  return 0;
}
