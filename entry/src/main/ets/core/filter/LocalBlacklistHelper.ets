/**
 * 本地无限 UP 黑名单纯逻辑引擎（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 统一规范排序模式（最近拉黑 / 最早拉黑 / 按名称），显式收敛历史无时间戳条目的确定性排序规则；
 * - 统一清洗拉黑时间戳与拉黑备注（120 字上限、单行规范化、兼容历史仅 mid/name 条目）；
 * - 合并 `homeFilter.blockedUps` 与历史遗留 `blocked_mids` 孤儿 UID，提供单一稳定展示列表与稳定纯 ID key；
 * - 提供备份导入元数据无损合并、账号黑名单 `mtime` 继承与快捷拉黑原因标签拼接。
 */

export type LocalBlacklistSortMode = 'added_desc' | 'added_asc' | 'name_asc';

export const DEFAULT_LOCAL_BLACKLIST_SORT: LocalBlacklistSortMode = 'added_desc';
export const LOCAL_BLACKLIST_NOTE_MAX_LEN: number = 120;
export const LOCAL_BLACKLIST_COLLAPSE_LIMIT: number = 15;

export const LOCAL_BLACKLIST_QUICK_NOTES: string[] = [
  '营销号',
  '引战/攻击',
  '搬运/洗稿',
  '刷屏/广告',
  '内容不适'
];

export interface LocalBlacklistSortOption {
  id: LocalBlacklistSortMode;
  label: string;
  desc: string;
}

export const LOCAL_BLACKLIST_SORT_OPTIONS: LocalBlacklistSortOption[] = [
  {
    id: 'added_desc',
    label: '最近拉黑',
    desc: '按拉黑时间从新到旧排列（早期未记录时间条目按原加入顺序倒序）'
  },
  {
    id: 'added_asc',
    label: '最早拉黑',
    desc: '按加入黑名单先后顺序排列（最早拉黑在前）'
  },
  {
    id: 'name_asc',
    label: '按名称',
    desc: '按 UP 昵称 / UID 字母顺序排列'
  }
];

export interface LocalBlacklistRecordLike {
  mid: number;
  name: string;
  blockedAt?: number;
  note?: string;
}

export interface LocalBlacklistDisplayItem {
  key: string;
  mid: number;
  name: string;
  blockedAt: number;
  note: string;
  isLegacyMidOnly: boolean;
  origIndex: number;
}

export interface AccountBlacklistMtimeLike {
  mid: number;
  mtime: number;
}

function pad2(n: number): string {
  return n < 10 ? ('0' + String(n)) : String(n);
}

/** 归一化本地黑名单排序偏好，非法或空值回落默认最近拉黑优先 */
export function normalizeLocalBlacklistSort(raw: string | undefined | null): LocalBlacklistSortMode {
  if (raw === 'added_asc' || raw === 'name_asc' || raw === 'added_desc') {
    return raw;
  }
  return DEFAULT_LOCAL_BLACKLIST_SORT;
}

export function localBlacklistSortLabel(mode: LocalBlacklistSortMode): string {
  const norm: LocalBlacklistSortMode = normalizeLocalBlacklistSort(mode);
  for (let i = 0; i < LOCAL_BLACKLIST_SORT_OPTIONS.length; i++) {
    if (LOCAL_BLACKLIST_SORT_OPTIONS[i].id === norm) {
      return LOCAL_BLACKLIST_SORT_OPTIONS[i].label;
    }
  }
  return '最近拉黑';
}

export function localBlacklistSortSummary(mode: LocalBlacklistSortMode): string {
  const norm: LocalBlacklistSortMode = normalizeLocalBlacklistSort(mode);
  for (let i = 0; i < LOCAL_BLACKLIST_SORT_OPTIONS.length; i++) {
    if (LOCAL_BLACKLIST_SORT_OPTIONS[i].id === norm) {
      return LOCAL_BLACKLIST_SORT_OPTIONS[i].desc;
    }
  }
  return LOCAL_BLACKLIST_SORT_OPTIONS[0].desc;
}

/**
 * 归一化拉黑时间戳（毫秒）：
 * - 非法/非正值返回 0（代表历史早期加入、未记录时间）；
 * - 若传入 10 位秒级 UNIX 时间戳（1e9 ~ 1e10-1），自动换算为毫秒。
 */
export function normalizeBlockedAtMs(raw: number | undefined | null): number {
  if (raw === undefined || raw === null || !Number.isFinite(raw) || raw <= 0) {
    return 0;
  }
  const floored: number = Math.floor(raw);
  if (floored >= 1000000000 && floored < 10000000000) {
    return floored * 1000;
  }
  return floored;
}

/** 清洗本地拉黑备注：压平换行、合并多余空白并限制 120 字 */
export function sanitizeBlockedUpNote(raw: string | undefined | null): string {
  if (raw === undefined || raw === null || typeof raw !== 'string') {
    return '';
  }
  const compact: string = raw.replace(/[\r\n\t]+/g, ' ').replace(/\s{2,}/g, ' ').trim();
  if (compact.length > LOCAL_BLACKLIST_NOTE_MAX_LEN) {
    return compact.substring(0, LOCAL_BLACKLIST_NOTE_MAX_LEN).trim();
  }
  return compact;
}

/** 生成不含数组下标的稳定纯 ID key，彻底规避 ForEach 排序/删除时的复用闪烁 */
export function buildLocalBlacklistItemKey(mid: number, name: string): string {
  const cleanMid: number = Number.isFinite(mid) && mid > 0 ? Math.floor(mid) : 0;
  if (cleanMid > 0) {
    return 'm_' + String(cleanMid);
  }
  return 'n_' + name.trim().toLowerCase();
}

function formatDateTimeYmdHm(tsMs: number): string {
  const d: Date = new Date(tsMs);
  if (Number.isNaN(d.getTime())) {
    return '';
  }
  return String(d.getFullYear()) + '-' +
    pad2(d.getMonth() + 1) + '-' +
    pad2(d.getDate()) + ' ' +
    pad2(d.getHours()) + ':' +
    pad2(d.getMinutes());
}

/** 详情/弹窗用完整拉黑时间文案 */
export function formatLocalBlacklistTime(blockedAtMs: number): string {
  const norm: number = normalizeBlockedAtMs(blockedAtMs);
  if (norm <= 0) {
    return '早期加入（未记录时间）';
  }
  const formatted: string = formatDateTimeYmdHm(norm);
  return formatted !== '' ? formatted : '早期加入（未记录时间）';
}

/** 列表次级元信息用紧凑拉黑时间文案 */
export function formatLocalBlacklistTimeCompact(blockedAtMs: number): string {
  const norm: number = normalizeBlockedAtMs(blockedAtMs);
  if (norm <= 0) {
    return '早期加入';
  }
  const formatted: string = formatDateTimeYmdHm(norm);
  return formatted !== '' ? ('拉黑于 ' + formatted) : '早期加入';
}

/** B 站账号黑名单秒级 mtime 格式化 */
export function formatAccountBlacklistMtime(mtimeSec: number): string {
  if (!Number.isFinite(mtimeSec) || mtimeSec <= 0) {
    return '';
  }
  const formatted: string = formatDateTimeYmdHm(normalizeBlockedAtMs(mtimeSec));
  return formatted !== '' ? ('拉黑于 ' + formatted) : '';
}

export function resolveBlockedUpDisplayTitle(mid: number, name: string): string {
  const cleanName: string = name.trim();
  if (cleanName !== '') {
    return cleanName;
  }
  const cleanMid: number = Number.isFinite(mid) && mid > 0 ? Math.floor(mid) : 0;
  return cleanMid > 0 ? ('UID ' + String(cleanMid)) : '未知 UP';
}

export function resolveBlockedUpPrimaryMeta(mid: number, name: string): string {
  const cleanMid: number = Number.isFinite(mid) && mid > 0 ? Math.floor(mid) : 0;
  const cleanName: string = name.trim();
  if (cleanMid > 0 && cleanName !== '') {
    return 'UID ' + String(cleanMid);
  }
  if (cleanMid > 0) {
    return '';
  }
  return '按昵称屏蔽';
}

export function resolveBlockedUpMetaLine(mid: number, name: string, blockedAtMs: number): string {
  const primary: string = resolveBlockedUpPrimaryMeta(mid, name);
  const timeText: string = formatLocalBlacklistTimeCompact(blockedAtMs);
  return primary !== '' ? (primary + ' · ' + timeText) : timeText;
}

/** 统一去重统计本地黑名单总人数（同时覆盖 homeFilter.blockedUps 与遗留 blocked_mids） */
export function countUniqueLocalBlockedUps(
  blockedUps: LocalBlacklistRecordLike[],
  legacyBlockedMids: number[]
): number {
  const seenKeys: Set<string> = new Set<string>();
  for (let i = 0; i < blockedUps.length; i++) {
    const raw: LocalBlacklistRecordLike = blockedUps[i];
    if (raw === undefined || raw === null) {
      continue;
    }
    const cleanMid: number = Number.isFinite(raw.mid) && raw.mid > 0 ? Math.floor(raw.mid) : 0;
    const cleanName: string = typeof raw.name === 'string' ? raw.name.trim() : '';
    if (cleanMid <= 0 && cleanName === '') {
      continue;
    }
    seenKeys.add(buildLocalBlacklistItemKey(cleanMid, cleanName));
  }
  for (let i = 0; i < legacyBlockedMids.length; i++) {
    const m: number = Number(legacyBlockedMids[i]);
    if (Number.isFinite(m) && m > 0) {
      seenKeys.add(buildLocalBlacklistItemKey(Math.floor(m), ''));
    }
  }
  return seenKeys.size;
}

/**
 * 构建统一去重、可搜索、确定性排序的本地黑名单展示列表：
 * - 同时融合 `homeFilter.blockedUps` 与遗留孤儿 `blocked_mids`；
 * - 排序策略：
 *   - `added_desc`：有时间戳的按 `blockedAt` 降序排最前；无时间戳老条目排在后面并按原加入索引倒序；
 *   - `added_asc`：无时间戳老条目排最前并按原加入索引正序；有时间戳的按 `blockedAt` 升序排在后面；
 *   - `name_asc`：按展示名称不区分大小写本地化字典序排列，同名称按 `mid` 与原索引稳定决胜；
 * - 搜索关键字同时匹配 UP 昵称、UID 与拉黑备注。
 */
export function buildLocalBlacklistDisplayItems(
  blockedUps: LocalBlacklistRecordLike[],
  legacyBlockedMids: number[],
  sortMode: LocalBlacklistSortMode,
  searchQuery: string = ''
): LocalBlacklistDisplayItem[] {
  const merged: LocalBlacklistDisplayItem[] = [];
  const seenKeys: Set<string> = new Set<string>();
  let orderSeq: number = 0;

  for (let i = 0; i < blockedUps.length; i++) {
    const raw: LocalBlacklistRecordLike = blockedUps[i];
    if (raw === undefined || raw === null) {
      continue;
    }
    const cleanMid: number = Number.isFinite(raw.mid) && raw.mid > 0 ? Math.floor(raw.mid) : 0;
    const cleanName: string = typeof raw.name === 'string' ? raw.name.trim() : '';
    if (cleanMid <= 0 && cleanName === '') {
      continue;
    }
    const key: string = buildLocalBlacklistItemKey(cleanMid, cleanName);
    if (seenKeys.has(key)) {
      continue;
    }
    seenKeys.add(key);
    merged.push({
      key: key,
      mid: cleanMid,
      name: cleanName,
      blockedAt: normalizeBlockedAtMs(raw.blockedAt),
      note: sanitizeBlockedUpNote(raw.note),
      isLegacyMidOnly: false,
      origIndex: orderSeq
    });
    orderSeq += 1;
  }

  for (let i = 0; i < legacyBlockedMids.length; i++) {
    const m: number = Number(legacyBlockedMids[i]);
    if (!Number.isFinite(m) || m <= 0) {
      continue;
    }
    const cleanMid: number = Math.floor(m);
    const key: string = buildLocalBlacklistItemKey(cleanMid, '');
    if (seenKeys.has(key)) {
      continue;
    }
    seenKeys.add(key);
    merged.push({
      key: key,
      mid: cleanMid,
      name: '',
      blockedAt: 0,
      note: '',
      isLegacyMidOnly: true,
      origIndex: orderSeq
    });
    orderSeq += 1;
  }

  const q: string = searchQuery.trim().toLowerCase();
  const filtered: LocalBlacklistDisplayItem[] = [];
  if (q === '') {
    for (let i = 0; i < merged.length; i++) {
      filtered.push(merged[i]);
    }
  } else {
    for (let i = 0; i < merged.length; i++) {
      const it: LocalBlacklistDisplayItem = merged[i];
      const nameLow: string = it.name.toLowerCase();
      const midStr: string = it.mid > 0 ? String(it.mid) : '';
      const uidLabel: string = it.mid > 0 ? ('uid ' + midStr) : '';
      const noteLow: string = it.note.toLowerCase();
      if (nameLow.indexOf(q) >= 0 ||
        (midStr !== '' && (midStr.indexOf(q) >= 0 || uidLabel.indexOf(q) >= 0)) ||
        noteLow.indexOf(q) >= 0) {
        filtered.push(it);
      }
    }
  }

  const normSort: LocalBlacklistSortMode = normalizeLocalBlacklistSort(sortMode);
  filtered.sort((a: LocalBlacklistDisplayItem, b: LocalBlacklistDisplayItem): number => {
    if (normSort === 'added_asc') {
      const aHasTime: boolean = a.blockedAt > 0;
      const bHasTime: boolean = b.blockedAt > 0;
      if (aHasTime !== bHasTime) {
        return aHasTime ? 1 : -1;
      }
      if (aHasTime && bHasTime && a.blockedAt !== b.blockedAt) {
        return a.blockedAt - b.blockedAt;
      }
      return a.origIndex - b.origIndex;
    }
    if (normSort === 'name_asc') {
      const aTitle: string = resolveBlockedUpDisplayTitle(a.mid, a.name).toLowerCase();
      const bTitle: string = resolveBlockedUpDisplayTitle(b.mid, b.name).toLowerCase();
      if (aTitle !== bTitle) {
        try {
          const cmp: number = aTitle.localeCompare(bTitle, 'zh-CN');
          if (cmp !== 0) {
            return cmp;
          }
        } catch (_e) {
          return aTitle < bTitle ? -1 : 1;
        }
        return aTitle < bTitle ? -1 : 1;
      }
      if (a.mid !== b.mid) {
        return a.mid - b.mid;
      }
      return a.origIndex - b.origIndex;
    }
    // added_desc（默认：最新拉黑优先）
    const aHasTime: boolean = a.blockedAt > 0;
    const bHasTime: boolean = b.blockedAt > 0;
    if (aHasTime !== bHasTime) {
      return aHasTime ? -1 : 1;
    }
    if (aHasTime && bHasTime && a.blockedAt !== b.blockedAt) {
      return b.blockedAt - a.blockedAt;
    }
    return b.origIndex - a.origIndex;
  });

  return filtered;
}

/** 快捷拉黑原因标签拼接（防重复拼接并受 120 字上限约束） */
export function appendQuickNoteTag(currentNote: string, tag: string): string {
  const cleanTag: string = sanitizeBlockedUpNote(tag);
  if (cleanTag === '') {
    return sanitizeBlockedUpNote(currentNote);
  }
  const cur: string = sanitizeBlockedUpNote(currentNote);
  if (cur === '') {
    return cleanTag;
  }
  if (cur.indexOf(cleanTag) >= 0) {
    return cur;
  }
  return sanitizeBlockedUpNote(cur + '、' + cleanTag);
}

/** 合并同条目的本地黑名单元数据（保留更早的首次拉黑时间、补齐空昵称、按导入优先保留有效备注） */
export function mergeBlockedEntryMetadata(
  existing: LocalBlacklistRecordLike,
  incoming: LocalBlacklistRecordLike
): LocalBlacklistRecordLike {
  const cleanMid: number = Number.isFinite(existing.mid) && existing.mid > 0
    ? Math.floor(existing.mid)
    : (Number.isFinite(incoming.mid) && incoming.mid > 0 ? Math.floor(incoming.mid) : 0);
  const existingName: string = typeof existing.name === 'string' ? existing.name.trim() : '';
  const incomingName: string = typeof incoming.name === 'string' ? incoming.name.trim() : '';
  const finalName: string = existingName !== '' ? existingName : incomingName;

  const t1: number = normalizeBlockedAtMs(existing.blockedAt);
  const t2: number = normalizeBlockedAtMs(incoming.blockedAt);
  let finalTime: number = 0;
  if (t1 > 0 && t2 > 0) {
    finalTime = Math.min(t1, t2);
  } else {
    finalTime = t1 > 0 ? t1 : t2;
  }

  const n1: string = sanitizeBlockedUpNote(existing.note);
  const n2: string = sanitizeBlockedUpNote(incoming.note);
  const finalNote: string = n2 !== '' ? n2 : n1;

  const out: LocalBlacklistRecordLike = {
    mid: cleanMid,
    name: finalName
  };
  if (finalTime > 0) {
    out.blockedAt = finalTime;
  }
  if (finalNote !== '') {
    out.note = finalNote;
  }
  return out;
}

/** 从已拉取的 B 站账号黑名单中解析该 mid 的官方拉黑时间（无有效 mtime 时回落当前时间） */
export function resolveAccountImportBlockedAtMs(
  mid: number,
  remoteUsers: AccountBlacklistMtimeLike[],
  fallbackNowMs: number
): number {
  const cleanMid: number = Number.isFinite(mid) && mid > 0 ? Math.floor(mid) : 0;
  if (cleanMid > 0) {
    for (let i = 0; i < remoteUsers.length; i++) {
      if (Math.floor(remoteUsers[i].mid) === cleanMid) {
        const ts: number = normalizeBlockedAtMs(remoteUsers[i].mtime);
        if (ts > 0) {
          return ts;
        }
        break;
      }
    }
  }
  return normalizeBlockedAtMs(fallbackNowMs);
}
