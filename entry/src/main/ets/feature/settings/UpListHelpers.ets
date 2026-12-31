/**
 * 屏蔽列表与黑名单列表统一视图模型与纯逻辑辅助引擎（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 统一规范「屏蔽 UP / 本地黑名单」「共享 UP 白名单」「仅看 UP」「UP 备注」与「标题/动态/评论/弹幕/大肥鱼/分区规则」的
 *   去重合并、两行展示文案（昵称 + UID/匹配类型）、正则识别与稳定无下标 `stableKey`；
 * - 统一提供长列表内联搜索过滤、底部半模态滚动限高计算与计数摘要格式化，
 *   确保「全站屏蔽与首页筛选」「黑白名单与 UP 备注」及兄弟屏蔽规则页保持单一视觉规范与一致数据口径。
 */

import { BlockedUpEntry } from '../../core/storage/PrefsStore';

export type UnifiedUpKind = 'blocked' | 'whitelist' | 'only' | 'remark';

export type UnifiedRuleKind =
  | 'blocked_kw'
  | 'only_kw'
  | 'blocked_tag'
  | 'only_tag'
  | 'blocked_zone'
  | 'only_zone'
  | 'dyn_kw'
  | 'reply_kw'
  | 'danmaku_kw'
  | 'dafeiyu_word'
  | 'dafeiyu_name';

export type UpEntryLike = BlockedUpEntry;

export interface UnifiedUpRowItem {
  /** 稳定纯 ID（严禁拼接数组下标），供 ForEach key 与语义锚点使用 */
  stableKey: string;
  mid: number;
  name: string;
  /** 原始字符串值（供「仅看 UP」精准移除） */
  rawValue: string;
  /** 第一行主文案：优先展示 UP 昵称，无有效昵称时展示 'UID ' + mid */
  primaryText: string;
  /** 第二行副文案：展示 'UID xxx' 或匹配方式说明，彻底避免单行括号拼接被按钮截断 */
  secondaryText: string;
  /** 是否支持点击跳转 UP 主空间 */
  canOpenSpace: boolean;
  /** 是否仅来源于历史遗留 blockedMids 存储 */
  fromLegacyMid: boolean;
}

export interface UnifiedRuleRowItem {
  /** 稳定纯 ID（严禁拼接数组下标） */
  stableKey: string;
  text: string;
  isRegex: boolean;
  kindLabel: string;
}

const VALID_REGEX_FLAGS_RE: RegExp = /^[gimsuvy]*$/;
const UP_UID_INPUT_RE: RegExp = /^(?:uid[\s:：\uFF1A]*)?(\d+)$/i;

/**
 * 解析 UP 输入文本（支持纯数字 UID、`UID:123`、`UID 123`、`uid：123` 或昵称）。
 * 与 `HomeFilterEngine.parseBlockedUpInput` 保持一致口径，同时服务屏蔽 UP 与共享 UP 白名单。
 */
export function parseUpRuleInput(raw: string): UpEntryLike | null {
  const val: string = raw.trim();
  if (val === '') {
    return null;
  }
  const uidMatch: RegExpMatchArray | null = val.match(UP_UID_INPUT_RE);
  if (uidMatch !== null && uidMatch[1] !== '') {
    const parsedMid: number = Number(uidMatch[1]);
    if (Number.isSafeInteger(parsedMid) && parsedMid > 0) {
      return { mid: Math.floor(parsedMid), name: '' };
    }
  }
  return { mid: 0, name: val };
}

/** 判断候选项是否已存在于 UP 名单（按有效 mid 或忽略大小写昵称去重） */
export function hasDuplicateUpEntry(list: UpEntryLike[], candidate: UpEntryLike): boolean {
  const candMid: number = Number.isFinite(candidate.mid) && candidate.mid > 0 ? Math.floor(candidate.mid) : 0;
  const candNameLower: string = (candidate.name ?? '').trim().toLowerCase();
  for (let i = 0; i < list.length; i++) {
    const cur: UpEntryLike = list[i];
    const curMid: number = Number.isFinite(cur.mid) && cur.mid > 0 ? Math.floor(cur.mid) : 0;
    const curNameLower: string = (cur.name ?? '').trim().toLowerCase();
    if (candMid > 0 && curMid === candMid) {
      return true;
    }
    if (candMid <= 0 && curMid <= 0 && candNameLower !== '' && curNameLower === candNameLower) {
      return true;
    }
  }
  return false;
}

function normalizeDisplayNameForMid(mid: number, rawName: string): string {
  const cleanName: string = (rawName ?? '').trim();
  if (cleanName === '') {
    return '';
  }
  if (mid > 0) {
    const asUid: RegExpMatchArray | null = cleanName.match(UP_UID_INPUT_RE);
    if (asUid !== null && Number(asUid[1]) === mid) {
      return '';
    }
  }
  return cleanName;
}

/**
 * 合并 `homeFilter.blockedUps` 与遗留 `blockedMids`，生成统一、去重、无下标 key 的两行展示条目。
 * 供「全站屏蔽与首页筛选 -> 屏蔽 UP」与「黑白名单与 UP 备注 -> 本地无限屏蔽 UP 黑名单」共同消费。
 */
export function buildUnifiedBlockedUpRows(
  blockedUps: UpEntryLike[],
  blockedMids: number[]
): UnifiedUpRowItem[] {
  const rows: UnifiedUpRowItem[] = [];
  const seenMids: Set<number> = new Set<number>();
  const seenNames: Set<string> = new Set<string>();

  for (let i = 0; i < blockedUps.length; i++) {
    const raw: UpEntryLike = blockedUps[i];
    const mid: number = Number.isFinite(raw.mid) && raw.mid > 0 ? Math.floor(raw.mid) : 0;
    const rawName: string = (raw.name ?? '').trim();
    if (mid > 0) {
      if (seenMids.has(mid)) {
        continue;
      }
      seenMids.add(mid);
      const displayName: string = normalizeDisplayNameForMid(mid, rawName);
      rows.push({
        stableKey: 'bl_m_' + String(mid),
        mid: mid,
        name: displayName,
        rawValue: displayName !== '' ? displayName : String(mid),
        primaryText: displayName !== '' ? displayName : ('UID ' + String(mid)),
        secondaryText: displayName !== '' ? ('UID ' + String(mid)) : '按 UID 屏蔽 · 点击查看空间',
        canOpenSpace: true,
        fromLegacyMid: false
      });
    } else if (rawName !== '') {
      const lower: string = rawName.toLowerCase();
      if (seenNames.has(lower)) {
        continue;
      }
      seenNames.add(lower);
      rows.push({
        stableKey: 'bl_n_' + lower,
        mid: 0,
        name: rawName,
        rawValue: rawName,
        primaryText: rawName,
        secondaryText: '按昵称匹配屏蔽',
        canOpenSpace: false,
        fromLegacyMid: false
      });
    }
  }

  for (let i = 0; i < blockedMids.length; i++) {
    const rawMid: number = Number(blockedMids[i]);
    if (!Number.isFinite(rawMid) || rawMid <= 0) {
      continue;
    }
    const mid: number = Math.floor(rawMid);
    if (seenMids.has(mid)) {
      continue;
    }
    seenMids.add(mid);
    rows.push({
      stableKey: 'bl_m_' + String(mid),
      mid: mid,
      name: '',
      rawValue: String(mid),
      primaryText: 'UID ' + String(mid),
      secondaryText: '按 UID 屏蔽 · 点击查看空间',
      canOpenSpace: true,
      fromLegacyMid: true
    });
  }

  return rows;
}

/** 生成统一去重、无下标 key 的「共享 UP 白名单」展示条目 */
export function buildUnifiedWhitelistUpRows(whitelistUps: UpEntryLike[]): UnifiedUpRowItem[] {
  const rows: UnifiedUpRowItem[] = [];
  const seenMids: Set<number> = new Set<number>();
  const seenNames: Set<string> = new Set<string>();

  for (let i = 0; i < whitelistUps.length; i++) {
    const raw: UpEntryLike = whitelistUps[i];
    const mid: number = Number.isFinite(raw.mid) && raw.mid > 0 ? Math.floor(raw.mid) : 0;
    const rawName: string = (raw.name ?? '').trim();
    if (mid > 0) {
      if (seenMids.has(mid)) {
        continue;
      }
      seenMids.add(mid);
      const displayName: string = normalizeDisplayNameForMid(mid, rawName);
      rows.push({
        stableKey: 'wl_m_' + String(mid),
        mid: mid,
        name: rawName,
        rawValue: rawName !== '' ? rawName : String(mid),
        primaryText: displayName !== '' ? displayName : ('UID ' + String(mid)),
        secondaryText: displayName !== '' ? ('UID ' + String(mid)) : '按 UID 豁免 · 点击查看空间',
        canOpenSpace: true,
        fromLegacyMid: false
      });
    } else if (rawName !== '') {
      const lower: string = rawName.toLowerCase();
      if (seenNames.has(lower)) {
        continue;
      }
      seenNames.add(lower);
      rows.push({
        stableKey: 'wl_n_' + lower,
        mid: 0,
        name: rawName,
        rawValue: rawName,
        primaryText: rawName,
        secondaryText: '按昵称匹配豁免',
        canOpenSpace: false,
        fromLegacyMid: false
      });
    }
  }

  return rows;
}

/** 生成统一去重、无下标 key 的「仅看 UP」展示条目 */
export function buildUnifiedOnlyUpRows(onlyUps: string[]): UnifiedUpRowItem[] {
  const rows: UnifiedUpRowItem[] = [];
  const seenMids: Set<number> = new Set<number>();
  const seenNames: Set<string> = new Set<string>();

  for (let i = 0; i < onlyUps.length; i++) {
    const rawVal: string = (onlyUps[i] ?? '').trim();
    if (rawVal === '') {
      continue;
    }
    const parsed: UpEntryLike | null = parseUpRuleInput(rawVal);
    if (parsed !== null && parsed.mid > 0) {
      if (seenMids.has(parsed.mid)) {
        continue;
      }
      seenMids.add(parsed.mid);
      rows.push({
        stableKey: 'only_m_' + String(parsed.mid),
        mid: parsed.mid,
        name: '',
        rawValue: onlyUps[i],
        primaryText: 'UID ' + String(parsed.mid),
        secondaryText: '按 UID 仅看 · 点击查看空间',
        canOpenSpace: true,
        fromLegacyMid: false
      });
    } else {
      const lower: string = rawVal.toLowerCase();
      if (seenNames.has(lower)) {
        continue;
      }
      seenNames.add(lower);
      rows.push({
        stableKey: 'only_n_' + lower,
        mid: 0,
        name: rawVal,
        rawValue: onlyUps[i],
        primaryText: rawVal,
        secondaryText: '按 UP 昵称仅看',
        canOpenSpace: false,
        fromLegacyMid: false
      });
    }
  }

  return rows;
}

/** 按昵称或 UID 过滤统一 UP 列表（不区分大小写） */
export function filterUnifiedUpRows(rows: UnifiedUpRowItem[], query: string): UnifiedUpRowItem[] {
  const q: string = query.trim().toLowerCase();
  if (q === '') {
    return rows;
  }
  const out: UnifiedUpRowItem[] = [];
  for (let i = 0; i < rows.length; i++) {
    const r: UnifiedUpRowItem = rows[i];
    const midStr: string = r.mid > 0 ? String(r.mid) : '';
    if (
      r.primaryText.toLowerCase().indexOf(q) >= 0 ||
      r.secondaryText.toLowerCase().indexOf(q) >= 0 ||
      r.name.toLowerCase().indexOf(q) >= 0 ||
      (midStr !== '' && midStr.indexOf(q) >= 0)
    ) {
      out.push(r);
    }
  }
  return out;
}

/** 判断规则条目是否为 `/pattern/flags` 正则表达式 */
export function isRegexFilterRule(raw: string): boolean {
  const pat: string = raw.trim();
  if (!pat.startsWith('/') || pat.length < 3) {
    return false;
  }
  const lastSlash: number = pat.lastIndexOf('/');
  if (lastSlash <= 1) {
    return false;
  }
  const flags: string = pat.substring(lastSlash + 1);
  return VALID_REGEX_FLAGS_RE.test(flags);
}

/** 生成统一去重、无下标 key 的关键词 / 正则 / 分区 / 用户名规则展示条目 */
export function buildUnifiedRuleRows(
  items: string[],
  kind: UnifiedRuleKind,
  legacyExtras?: string[]
): UnifiedRuleRowItem[] {
  const rows: UnifiedRuleRowItem[] = [];
  const seen: Set<string> = new Set<string>();
  const isZone: boolean = kind === 'blocked_zone' || kind === 'only_zone';
  const isName: boolean = kind === 'dafeiyu_name';
  const isTag: boolean = kind === 'blocked_tag' || kind === 'only_tag';
  const supportsRegex: boolean =
    kind === 'blocked_kw' ||
    kind === 'only_kw' ||
    kind === 'blocked_tag' ||
    kind === 'only_tag' ||
    kind === 'dyn_kw' ||
    kind === 'reply_kw' ||
    kind === 'danmaku_kw';

  const appendList = (src: string[]): void => {
    for (let i = 0; i < src.length; i++) {
      const text: string = (src[i] ?? '').trim();
      const seenKey: string = isTag ? text.toLowerCase() : text;
      if (text === '' || seen.has(seenKey)) {
        continue;
      }
      seen.add(seenKey);
      const regex: boolean = supportsRegex && isRegexFilterRule(text);
      const label: string = isTag ? '标签' : (isZone ? '分区' : (isName ? '用户名' : (regex ? '正则' : '关键词')));
      rows.push({
        stableKey: kind + ':' + text,
        text: text,
        isRegex: regex,
        kindLabel: label
      });
    }
  };

  if (legacyExtras !== undefined && legacyExtras.length > 0) {
    appendList(legacyExtras);
  }
  appendList(items);
  return rows;
}

/** 过滤关键词 / 分区 / 用户名规则列表 */
export function filterUnifiedRuleRows(rows: UnifiedRuleRowItem[], query: string): UnifiedRuleRowItem[] {
  const q: string = query.trim().toLowerCase();
  if (q === '') {
    return rows;
  }
  const out: UnifiedRuleRowItem[] = [];
  for (let i = 0; i < rows.length; i++) {
    if (rows[i].text.toLowerCase().indexOf(q) >= 0) {
      out.push(rows[i]);
    }
  }
  return out;
}

/** 是否显示列表内联搜索按钮（条目 >= 6 或已展开搜索框时显示，避免短列表视觉冗余） */
export function shouldShowListSearchToggle(totalCount: number, searchOpen: boolean): boolean {
  return searchOpen || totalCount >= 6;
}

/**
 * 计算半模态列表滚动区最大高度（vp），兼顾直板竖屏、横屏、Pura X 1:1 阔屏外屏与平板大屏：
 * 保证顶部标题、输入栏、快捷选区与底部安全区始终完整可见不溢出。
 */
export function resolveListSheetMaxHeightVp(
  winHeightVp: number,
  hasQuickPicker: boolean,
  searchOpen: boolean
): number {
  const h: number = Number.isFinite(winHeightVp) && winHeightVp > 0 ? winHeightVp : 800;
  const ratio: number = hasQuickPicker ? 0.28 : (searchOpen ? 0.34 : 0.46);
  const raw: number = Math.round(h * ratio);
  const minH: number = h <= 360 ? 110 : 140;
  const maxH: number = hasQuickPicker ? 240 : (searchOpen ? 300 : 420);
  return Math.max(minH, Math.min(maxH, raw));
}

/** 格式化列表计数摘要（检索中展示匹配数与总数） */
export function formatListCountLabel(
  filteredCount: number,
  totalCount: number,
  unit: string,
  query: string
): string {
  if (query.trim() !== '') {
    return '匹配 ' + String(filteredCount) + ' / ' + String(totalCount) + ' ' + unit;
  }
  return String(totalCount) + ' ' + unit;
}
