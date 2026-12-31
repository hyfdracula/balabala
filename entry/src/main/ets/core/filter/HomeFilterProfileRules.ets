/**
 * 首页筛选方案（HomeFilterProfile）纯逻辑规则引擎（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 统一规范化单条与批量筛选方案（缺字段补空数组、trim、去空、去重、合法档位与非负数值校验），
 *   彻底杜绝旧版本/导入备份中缺失字段导致的计数异常或 `applyProfile` 崩溃；
 * - 提供深拷贝、激活方案原地同步、分项统计（仅看词 / 屏蔽词 / 仅看UP / 分区）、规则摘要预览、阈值摘要、
 *   多行/单行规则输入解析与增删去重，供 `PrefsStore`、`PrefsBackupHelper`、`PrefsResetHelper`、`HomeFilterEngine`
 *   及 `HomeFilterProfileSheet` 统一消费。
 */

export interface HomeFilterProfile {
  id: string;
  name: string;
  strictMode: boolean;
  presetTier: string;
  minViews: number;
  minLikeRatePct: number;
  minDurationSec: number;
  maxDurationSec: number;
  maxPubAgeDays: number;
  onlyUps: string[];
  blockedKeywords: string[];
  onlyKeywords: string[];
  blockedTags: string[];
  onlyTags: string[];
  blockedZones: string[];
  onlyZones: string[];
}

export interface HomeFilterActiveSnapshotLike {
  activeProfileId: string;
  savedProfiles: HomeFilterProfile[];
  strictMode: boolean;
  presetTier: string;
  minViews: number;
  minLikeRatePct: number;
  minDurationSec: number;
  maxDurationSec: number;
  maxPubAgeDays: number;
  onlyUps: string[];
  blockedKeywords: string[];
  onlyKeywords: string[];
  blockedTags: string[];
  onlyTags: string[];
  blockedZones: string[];
  onlyZones: string[];
}

export interface SyncedHomeFilterProfilesResult {
  activeProfileId: string;
  savedProfiles: HomeFilterProfile[];
}

export interface HomeFilterProfileTierOption {
  id: string;
  label: string;
  desc: string;
}

export interface HomeFilterProfileStats {
  tierLabel: string;
  strictMode: boolean;
  onlyKwCount: number;
  blockedKwCount: number;
  totalKwCount: number;
  onlyTagCount: number;
  blockedTagCount: number;
  totalTagCount: number;
  onlyUpCount: number;
  blockedZoneCount: number;
  onlyZoneCount: number;
  totalZoneCount: number;
  totalRuleCount: number;
}

export interface ProfileRuleMutationResult {
  next: string[];
  addedCount: number;
  duplicateCount: number;
}

export type ProfileRuleReplaceStatus = 'updated' | 'unchanged' | 'duplicate' | 'empty' | 'not_found';

export interface ProfileRuleReplaceResult {
  next: string[];
  status: ProfileRuleReplaceStatus;
}

export interface HomeFilterThresholdOption {
  value: number;
  label: string;
}

export type HomeFilterThresholdField =
  | 'minViews'
  | 'minLikeRatePct'
  | 'minDurationSec'
  | 'maxDurationSec'
  | 'maxPubAgeDays';

export const HOME_FILTER_PROFILE_NAME_MAX_LEN: number = 120;

export const HOME_FILTER_PROFILE_TIERS: HomeFilterProfileTierOption[] = [
  { id: 'off', label: '不限', desc: '不设播放量与赞率下限' },
  { id: 'light', label: '轻度', desc: '\u2265 500 播放 · \u2265 1% 赞率' },
  { id: 'sift', label: '淘沙', desc: '\u2265 1000 播放 · \u2265 2% 赞率' },
  { id: 'strict', label: '严选', desc: '\u2265 1 万播放 · \u2265 4% 赞率' }
];

export const HOME_FILTER_MIN_VIEW_OPTIONS: HomeFilterThresholdOption[] = [
  { value: 0, label: '不限' },
  { value: 500, label: '\u2265 500' },
  { value: 1000, label: '\u2265 1000' },
  { value: 5000, label: '\u2265 5000' },
  { value: 10000, label: '\u2265 1 万' },
  { value: 50000, label: '\u2265 5 万' }
];

export const HOME_FILTER_LIKE_RATE_OPTIONS: HomeFilterThresholdOption[] = [
  { value: 0, label: '不限' },
  { value: 1, label: '\u2265 1%' },
  { value: 2, label: '\u2265 2%' },
  { value: 3, label: '\u2265 3%' },
  { value: 5, label: '\u2265 5%' },
  { value: 8, label: '\u2265 8%' }
];

export const HOME_FILTER_MIN_DUR_OPTIONS: HomeFilterThresholdOption[] = [
  { value: 0, label: '不限' },
  { value: 30, label: '\u2265 30 秒' },
  { value: 60, label: '\u2265 1 分钟' },
  { value: 180, label: '\u2265 3 分钟' },
  { value: 300, label: '\u2265 5 分钟' },
  { value: 600, label: '\u2265 10 分钟' }
];

export const HOME_FILTER_MAX_DUR_OPTIONS: HomeFilterThresholdOption[] = [
  { value: 0, label: '不限' },
  { value: 300, label: '\u2264 5 分钟' },
  { value: 900, label: '\u2264 15 分钟' },
  { value: 1800, label: '\u2264 30 分钟' },
  { value: 3600, label: '\u2264 1 小时' }
];

export const HOME_FILTER_PUB_AGE_OPTIONS: HomeFilterThresholdOption[] = [
  { value: 0, label: '不限' },
  { value: 1, label: '24 小时内' },
  { value: 7, label: '7 天内' },
  { value: 30, label: '30 天内' },
  { value: 365, label: '1 年内' }
];

export function homeFilterTierLabel(tier: string): string {
  if (tier === 'light') {
    return '轻度';
  }
  if (tier === 'sift') {
    return '淘沙';
  }
  if (tier === 'strict') {
    return '严选';
  }
  if (tier === 'custom') {
    return '自定义';
  }
  return '不限';
}

export function normalizeHomeFilterTier(raw: Object | undefined): string {
  if (typeof raw !== 'string') {
    return 'off';
  }
  const t: string = (raw as string).trim();
  if (t === 'off' || t === 'light' || t === 'sift' || t === 'strict' || t === 'custom') {
    return t;
  }
  return 'off';
}

function readNonNegNum(raw: Object | undefined): number {
  if (typeof raw !== 'number') {
    return 0;
  }
  const n: number = raw as number;
  if (!Number.isFinite(n) || n <= 0) {
    return 0;
  }
  return n;
}

/** 规范化方案内的字符串规则列表：安全兜底非数组/非字符串，执行 trim、去空、保序去重 */
export function normalizeProfileStringList(
  raw: Object | undefined,
  caseInsensitiveDedup: boolean = false
): string[] {
  if (!Array.isArray(raw)) {
    return [];
  }
  const arr: Object[] = raw as Object[];
  const out: string[] = [];
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < arr.length; i++) {
    const item: Object = arr[i];
    if (typeof item !== 'string') {
      continue;
    }
    const clean: string = (item as string).trim();
    if (clean === '') {
      continue;
    }
    const key: string = caseInsensitiveDedup ? clean.toLowerCase() : clean;
    if (seen.has(key)) {
      continue;
    }
    seen.add(key);
    out.push(clean);
  }
  return out;
}

/**
 * 规范化单条筛选方案：
 * - 缺失或损坏的数组字段统一补 `[]`，绝不从方案名反推猜测关键词；
 * - 缺失有效 `id`（且无 `fallbackId`）时返回 `null`。
 */
export function normalizeHomeFilterProfile(
  raw: Object | undefined,
  fallbackId: string = ''
): HomeFilterProfile | null {
  if (raw === undefined || raw === null || typeof raw !== 'object' || Array.isArray(raw)) {
    return null;
  }
  const rec: Record<string, Object> = raw as Record<string, Object>;
  const rawId: string = typeof rec['id'] === 'string' ? (rec['id'] as string).trim() : '';
  const id: string = rawId !== '' ? rawId : fallbackId.trim();
  if (id === '') {
    return null;
  }
  const rawName: string = typeof rec['name'] === 'string' ? (rec['name'] as string).trim() : '';
  const name: string = rawName !== '' ? rawName.substring(0, HOME_FILTER_PROFILE_NAME_MAX_LEN) : '未命名方案';
  return {
    id: id,
    name: name,
    strictMode: typeof rec['strictMode'] === 'boolean' ? (rec['strictMode'] as boolean) : false,
    presetTier: normalizeHomeFilterTier(rec['presetTier']),
    minViews: readNonNegNum(rec['minViews']),
    minLikeRatePct: readNonNegNum(rec['minLikeRatePct']),
    minDurationSec: readNonNegNum(rec['minDurationSec']),
    maxDurationSec: readNonNegNum(rec['maxDurationSec']),
    maxPubAgeDays: readNonNegNum(rec['maxPubAgeDays']),
    onlyUps: normalizeProfileStringList(rec['onlyUps'], true),
    blockedKeywords: normalizeProfileStringList(rec['blockedKeywords'], false),
    onlyKeywords: normalizeProfileStringList(rec['onlyKeywords'], false),
    blockedTags: normalizeProfileStringList(rec['blockedTags'], true),
    onlyTags: normalizeProfileStringList(rec['onlyTags'], true),
    blockedZones: normalizeProfileStringList(rec['blockedZones'], false),
    onlyZones: normalizeProfileStringList(rec['onlyZones'], false)
  };
}

/** 批量规范化筛选方案列表，按 `id` 保序去重（同 id 后项覆盖前项） */
export function normalizeHomeFilterProfiles(rawList: Object | undefined): HomeFilterProfile[] {
  if (!Array.isArray(rawList)) {
    return [];
  }
  const arr: Object[] = rawList as Object[];
  const byId: Map<string, HomeFilterProfile> = new Map<string, HomeFilterProfile>();
  const order: string[] = [];
  for (let i = 0; i < arr.length; i++) {
    const norm: HomeFilterProfile | null = normalizeHomeFilterProfile(arr[i]);
    if (norm === null) {
      continue;
    }
    if (!byId.has(norm.id)) {
      order.push(norm.id);
    }
    byId.set(norm.id, norm);
  }
  const out: HomeFilterProfile[] = [];
  for (let i = 0; i < order.length; i++) {
    const item: HomeFilterProfile | undefined = byId.get(order[i]);
    if (item !== undefined) {
      out.push(item);
    }
  }
  return out;
}

/** 校验 `activeProfileId` 是否指向有效的已保存方案；若已不存在则归空 */
export function resolveValidActiveProfileId(
  rawActiveId: Object | undefined,
  profiles: HomeFilterProfile[]
): string {
  if (typeof rawActiveId !== 'string') {
    return '';
  }
  const id: string = (rawActiveId as string).trim();
  if (id === '') {
    return '';
  }
  for (let i = 0; i < profiles.length; i++) {
    if (profiles[i].id === id) {
      return id;
    }
  }
  return '';
}

/** 深拷贝单条筛选方案（阻断数组引用串扰） */
export function cloneHomeFilterProfile(src: HomeFilterProfile): HomeFilterProfile {
  const norm: HomeFilterProfile | null = normalizeHomeFilterProfile(src as Object, src.id);
  if (norm !== null) {
    return norm;
  }
  return {
    id: src.id,
    name: src.name,
    strictMode: src.strictMode,
    presetTier: normalizeHomeFilterTier(src.presetTier as Object),
    minViews: readNonNegNum(src.minViews as Object),
    minLikeRatePct: readNonNegNum(src.minLikeRatePct as Object),
    minDurationSec: readNonNegNum(src.minDurationSec as Object),
    maxDurationSec: readNonNegNum(src.maxDurationSec as Object),
    maxPubAgeDays: readNonNegNum(src.maxPubAgeDays as Object),
    onlyUps: [],
    blockedKeywords: [],
    onlyKeywords: [],
    blockedTags: [],
    onlyTags: [],
    blockedZones: [],
    onlyZones: []
  };
}

/** 深拷贝整组筛选方案 */
export function cloneHomeFilterProfiles(list: HomeFilterProfile[]): HomeFilterProfile[] {
  if (!Array.isArray(list)) {
    return [];
  }
  const out: HomeFilterProfile[] = [];
  for (let i = 0; i < list.length; i++) {
    const norm: HomeFilterProfile | null = normalizeHomeFilterProfile(list[i] as Object);
    if (norm !== null) {
      out.push(norm);
    }
  }
  return out;
}

/**
 * 将当前激活配置快照回写到 `savedProfiles` 中匹配 `activeProfileId` 的方案（零循环依赖纯函数）：
 * - 统一供 `HomeFilterEngine.syncActiveProfile`、`SettingsHomeFilterPage`、`SettingsBlacklistPage` 与
 *   首页卡片长按「屏蔽分区」（`PrefsStore.addBlockedZone`）共享复用，杜绝任何兄弟入口改完规则后与激活方案脱节。
 */
export function syncActiveHomeFilterProfileInList(
  snap: HomeFilterActiveSnapshotLike
): SyncedHomeFilterProfilesResult {
  const cleanProfiles: HomeFilterProfile[] = cloneHomeFilterProfiles(snap.savedProfiles);
  const validId: string = resolveValidActiveProfileId(snap.activeProfileId as Object, cleanProfiles);
  if (validId === '') {
    return {
      activeProfileId: '',
      savedProfiles: cleanProfiles
    };
  }
  for (let i = 0; i < cleanProfiles.length; i++) {
    if (cleanProfiles[i].id === validId) {
      const cur: HomeFilterProfile = cleanProfiles[i];
      cleanProfiles[i] = cloneHomeFilterProfile({
        id: cur.id,
        name: cur.name,
        strictMode: snap.strictMode,
        presetTier: normalizeHomeFilterTier(snap.presetTier as Object),
        minViews: readNonNegNum(snap.minViews as Object),
        minLikeRatePct: readNonNegNum(snap.minLikeRatePct as Object),
        minDurationSec: readNonNegNum(snap.minDurationSec as Object),
        maxDurationSec: readNonNegNum(snap.maxDurationSec as Object),
        maxPubAgeDays: readNonNegNum(snap.maxPubAgeDays as Object),
        onlyUps: normalizeProfileStringList(snap.onlyUps as Object, true),
        blockedKeywords: normalizeProfileStringList(snap.blockedKeywords as Object, false),
        onlyKeywords: normalizeProfileStringList(snap.onlyKeywords as Object, false),
        blockedTags: normalizeProfileStringList(snap.blockedTags as Object, true),
        onlyTags: normalizeProfileStringList(snap.onlyTags as Object, true),
        blockedZones: normalizeProfileStringList(snap.blockedZones as Object, false),
        onlyZones: normalizeProfileStringList(snap.onlyZones as Object, false)
      });
      break;
    }
  }
  return {
    activeProfileId: validId,
    savedProfiles: cleanProfiles
  };
}

/** 根据播放量与赞率阈值反推对应质量档位（命中预设自动回显预设，否则为 custom） */
export function resolveTierForThresholds(minViews: number, minLikeRatePct: number): string {
  const v: number = readNonNegNum(minViews as Object);
  const r: number = readNonNegNum(minLikeRatePct as Object);
  if (v === 0 && r === 0) {
    return 'off';
  }
  if (v === 500 && r === 1) {
    return 'light';
  }
  if (v === 1000 && r === 2) {
    return 'sift';
  }
  if (v === 10000 && r === 4) {
    return 'strict';
  }
  return 'custom';
}

/** 更新方案单一项数值阈值；修改播放量/赞率时自动同步质量档位，修改时长/发布时间窗保留档位 */
export function updateProfileThreshold(
  src: HomeFilterProfile,
  field: HomeFilterThresholdField,
  rawValue: number
): HomeFilterProfile {
  const next: HomeFilterProfile = cloneHomeFilterProfile(src);
  const val: number = readNonNegNum(rawValue as Object);
  if (field === 'minViews') {
    next.minViews = val;
    next.presetTier = resolveTierForThresholds(next.minViews, next.minLikeRatePct);
  } else if (field === 'minLikeRatePct') {
    next.minLikeRatePct = val;
    next.presetTier = resolveTierForThresholds(next.minViews, next.minLikeRatePct);
  } else if (field === 'minDurationSec') {
    next.minDurationSec = val;
  } else if (field === 'maxDurationSec') {
    next.maxDurationSec = val;
  } else if (field === 'maxPubAgeDays') {
    next.maxPubAgeDays = val;
  }
  return next;
}

/** 将数值阈值格式化为可读标签（支持匹配预设选项及兼容自定义数值兜底） */
export function formatThresholdOptionLabel(
  options: HomeFilterThresholdOption[],
  value: number,
  fallbackPrefix: string = '',
  fallbackSuffix: string = ''
): string {
  const clean: number = readNonNegNum(value as Object);
  for (let i = 0; i < options.length; i++) {
    if (options[i].value === clean) {
      return options[i].label;
    }
  }
  if (clean <= 0) {
    return '不限';
  }
  return fallbackPrefix + String(clean) + fallbackSuffix;
}

/** 在方案编辑草稿上应用质量档位预设 */
export function applyTierPresetToProfile(src: HomeFilterProfile, tier: string): HomeFilterProfile {
  const next: HomeFilterProfile = cloneHomeFilterProfile(src);
  const normTier: string = normalizeHomeFilterTier(tier as Object);
  next.presetTier = normTier;
  if (normTier === 'off') {
    next.minViews = 0;
    next.minLikeRatePct = 0;
  } else if (normTier === 'light') {
    next.minViews = 500;
    next.minLikeRatePct = 1;
  } else if (normTier === 'sift') {
    next.minViews = 1000;
    next.minLikeRatePct = 2;
  } else if (normTier === 'strict') {
    next.minViews = 10000;
    next.minLikeRatePct = 4;
  }
  return next;
}

const REGEX_LITERAL_FLAGS_RE: RegExp = /^[gimsuvy]*$/;

function isSlashRegexLiteral(token: string): boolean {
  if (!token.startsWith('/') || token.length < 3) {
    return false;
  }
  const lastSlash: number = token.lastIndexOf('/');
  if (lastSlash <= 1) {
    return false;
  }
  return REGEX_LITERAL_FLAGS_RE.test(token.substring(lastSlash + 1));
}

/**
 * 解析方案编辑器输入框的规则输入：
 * - 单行输入保持原样 trim（完整保护 `/regex/i` 正则与含 `/` 的普通词，绝不按 `/` 误拆）；
 * - 粘贴多行文本时按换行符逐行拆分为多条规则。
 */
export function parseProfileQuickRuleInputs(raw: string): string[] {
  const lines: string[] = raw.split(/\r?\n/);
  const out: string[] = [];
  for (let i = 0; i < lines.length; i++) {
    const clean: string = lines[i].trim();
    if (clean !== '') {
      out.push(clean);
    }
  }
  return out;
}

/**
 * 解析批量输入（TextArea 多行模式）的规则输入：
 * - 支持按换行符以及中文顿号/分号（`、` / `；`）批量拆分多条规则；
 * - 整行为 `/pattern/flags` 正则表达式时完整保留，绝不破坏正则内部字符。
 */
export function parseProfileBatchRuleInputs(raw: string): string[] {
  const lines: string[] = raw.split(/\r?\n/);
  const out: string[] = [];
  for (let i = 0; i < lines.length; i++) {
    const line: string = lines[i].trim();
    if (line === '') {
      continue;
    }
    if (isSlashRegexLiteral(line)) {
      out.push(line);
      continue;
    }
    const segs: string[] = line.split(/[、；]/);
    for (let j = 0; j < segs.length; j++) {
      const part: string = segs[j].trim();
      if (part !== '') {
        out.push(part);
      }
    }
  }
  return out;
}

/**
 * 检测存量方案是否存在「方案名里填入多个 `/` 分隔词但关键词列表为空」的场景（供编辑页提供用户显式一键拆入，绝不在加载期自动猜测改写）：
 * - 仅当 `existingOnlyKwCount === 0 && existingBlockedKwCount === 0` 且按 `/` 拆出 `>= 3` 个不重复非空词段时返回词列表，
 *   正常双词标题（如 `影视/游戏`、`AI/ML`）或 `/regex/flags` 正则不会误触发。
 */
export function extractSlashPackedKeywordsFromName(
  profileName: string,
  existingOnlyKwCount: number,
  existingBlockedKwCount: number
): string[] {
  if (existingOnlyKwCount > 0 || existingBlockedKwCount > 0) {
    return [];
  }
  const clean: string = profileName.trim();
  if (clean === '' || isSlashRegexLiteral(clean) || clean.indexOf('/') < 0) {
    return [];
  }
  const rawParts: string[] = clean.split('/');
  const out: string[] = [];
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < rawParts.length; i++) {
    const seg: string = rawParts[i].trim();
    if (seg === '' || seen.has(seg)) {
      continue;
    }
    seen.add(seg);
    out.push(seg);
  }
  return out.length >= 3 ? out : [];
}

/**
 * 原位修改方案或主页规则列表中的单一条目：
 * - 严格保持条目原有顺序；
 * - 拒绝空值与同列表内其他条目冲突重复（大小写敏感度按列表口径一致，允许仅调整自身大小写）。
 */
export function replaceRuleItemInProfileList(
  list: string[],
  oldTarget: string,
  rawNextValue: string,
  caseInsensitive: boolean = false
): ProfileRuleReplaceResult {
  const base: string[] = normalizeProfileStringList(list as Object, caseInsensitive);
  const cleanOld: string = oldTarget.trim();
  const cleanNext: string = rawNextValue.trim();
  if (cleanNext === '') {
    return { next: base, status: 'empty' };
  }
  const oldKey: string = caseInsensitive ? cleanOld.toLowerCase() : cleanOld;
  const nextKey: string = caseInsensitive ? cleanNext.toLowerCase() : cleanNext;
  let targetIdx: number = -1;
  for (let i = 0; i < base.length; i++) {
    const curKey: string = caseInsensitive ? base[i].toLowerCase() : base[i];
    if (curKey === oldKey) {
      targetIdx = i;
      break;
    }
  }
  if (targetIdx < 0) {
    return { next: base, status: 'not_found' };
  }
  if (base[targetIdx] === cleanNext) {
    return { next: base, status: 'unchanged' };
  }
  for (let i = 0; i < base.length; i++) {
    if (i === targetIdx) {
      continue;
    }
    const curKey: string = caseInsensitive ? base[i].toLowerCase() : base[i];
    if (curKey === nextKey) {
      return { next: base, status: 'duplicate' };
    }
  }
  base[targetIdx] = cleanNext;
  return { next: base, status: 'updated' };
}

/** 生成不与已有方案重名的副本名称（长度受 HOME_FILTER_PROFILE_NAME_MAX_LEN 约束） */
export function buildDuplicatedProfileName(baseName: string, existing: HomeFilterProfile[]): string {
  const used: Set<string> = new Set<string>();
  for (let i = 0; i < existing.length; i++) {
    used.add(existing[i].name.trim());
  }
  const rawBase: string = baseName.trim() !== '' ? baseName.trim() : '未命名方案';
  const makeCandidate = (suffix: string): string => {
    const maxBaseLen: number = Math.max(1, HOME_FILTER_PROFILE_NAME_MAX_LEN - suffix.length);
    const trimmedBase: string = rawBase.length > maxBaseLen ? rawBase.substring(0, maxBaseLen) : rawBase;
    return trimmedBase + suffix;
  };
  let candidate: string = makeCandidate(' 副本');
  let seq: number = 2;
  while (used.has(candidate)) {
    candidate = makeCandidate(' 副本 ' + String(seq));
    seq += 1;
  }
  return candidate;
}

/** 向方案规则列表追加条目（保序去重并返回新增/重复计数） */
export function addRuleItemsToProfileList(
  list: string[],
  inputs: string[],
  caseInsensitive: boolean = false
): ProfileRuleMutationResult {
  const base: string[] = normalizeProfileStringList(list as Object, caseInsensitive);
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < base.length; i++) {
    seen.add(caseInsensitive ? base[i].toLowerCase() : base[i]);
  }
  let addedCount: number = 0;
  let duplicateCount: number = 0;
  for (let i = 0; i < inputs.length; i++) {
    const clean: string = inputs[i].trim();
    if (clean === '') {
      continue;
    }
    const key: string = caseInsensitive ? clean.toLowerCase() : clean;
    if (seen.has(key)) {
      duplicateCount += 1;
      continue;
    }
    seen.add(key);
    base.push(clean);
    addedCount += 1;
  }
  return {
    next: base,
    addedCount: addedCount,
    duplicateCount: duplicateCount
  };
}

/** 从方案规则列表移除指定条目 */
export function removeRuleItemFromProfileList(
  list: string[],
  target: string,
  caseInsensitive: boolean = false
): string[] {
  const cleanTarget: string = target.trim();
  const targetKey: string = caseInsensitive ? cleanTarget.toLowerCase() : cleanTarget;
  const out: string[] = [];
  for (let i = 0; i < list.length; i++) {
    const cur: string = (list[i] ?? '').trim();
    if (cur === '') {
      continue;
    }
    const curKey: string = caseInsensitive ? cur.toLowerCase() : cur;
    if (curKey !== targetKey) {
      out.push(cur);
    }
  }
  return out;
}

/** 计算方案准确分项统计（基于归一化后数据，杜绝旧数据缺数组报错） */
export function summarizeHomeFilterProfile(prof: HomeFilterProfile): HomeFilterProfileStats {
  const norm: HomeFilterProfile = cloneHomeFilterProfile(prof);
  const onlyKwCount: number = norm.onlyKeywords.length;
  const blockedKwCount: number = norm.blockedKeywords.length;
  const onlyTagCount: number = norm.onlyTags.length;
  const blockedTagCount: number = norm.blockedTags.length;
  const onlyUpCount: number = norm.onlyUps.length;
  const blockedZoneCount: number = norm.blockedZones.length;
  const onlyZoneCount: number = norm.onlyZones.length;
  const totalZoneCount: number = blockedZoneCount + onlyZoneCount;
  return {
    tierLabel: homeFilterTierLabel(norm.presetTier),
    strictMode: norm.strictMode,
    onlyKwCount: onlyKwCount,
    blockedKwCount: blockedKwCount,
    totalKwCount: onlyKwCount + blockedKwCount,
    onlyTagCount: onlyTagCount,
    blockedTagCount: blockedTagCount,
    totalTagCount: onlyTagCount + blockedTagCount,
    onlyUpCount: onlyUpCount,
    blockedZoneCount: blockedZoneCount,
    onlyZoneCount: onlyZoneCount,
    totalZoneCount: totalZoneCount,
    totalRuleCount: onlyKwCount + blockedKwCount + onlyTagCount + blockedTagCount + onlyUpCount + totalZoneCount
  };
}

/** 生成方案卡片分项统计摘要（区分仅看词、屏蔽词、仅看UP 与分区） */
export function formatHomeFilterProfileStatsLine(prof: HomeFilterProfile): string {
  const st: HomeFilterProfileStats = summarizeHomeFilterProfile(prof);
  const parts: string[] = ['档位：' + st.tierLabel];
  if (st.strictMode) {
    parts.push('严格');
  }
  if (st.onlyKwCount > 0 && st.blockedKwCount > 0) {
    parts.push('仅看词 ' + String(st.onlyKwCount));
    parts.push('屏蔽词 ' + String(st.blockedKwCount));
  } else if (st.onlyKwCount > 0) {
    parts.push('仅看词 ' + String(st.onlyKwCount) + ' 条');
  } else if (st.blockedKwCount > 0) {
    parts.push('屏蔽词 ' + String(st.blockedKwCount) + ' 条');
  } else {
    parts.push('关键词 0 条');
  }
  if (st.onlyTagCount > 0 && st.blockedTagCount > 0) {
    parts.push('仅看标签 ' + String(st.onlyTagCount) + ' 个');
    parts.push('屏蔽标签 ' + String(st.blockedTagCount) + ' 个');
  } else if (st.onlyTagCount > 0) {
    parts.push('仅看标签 ' + String(st.onlyTagCount) + ' 个');
  } else if (st.blockedTagCount > 0) {
    parts.push('屏蔽标签 ' + String(st.blockedTagCount) + ' 个');
  }
  if (st.onlyUpCount > 0) {
    parts.push('仅看UP ' + String(st.onlyUpCount) + ' 人');
  }
  if (st.totalZoneCount > 0) {
    parts.push('分区 ' + String(st.totalZoneCount) + ' 项');
  }
  return parts.join(' · ');
}

function formatGroupPreviewSegment(label: string, items: string[], unit: string, maxItems: number): string {
  if (items.length === 0) {
    return '';
  }
  const lim: number = Math.max(1, maxItems);
  const shown: string[] = items.slice(0, lim);
  if (items.length > lim) {
    return label + '：' + shown.join('、') + ' 等 ' + String(items.length) + ' ' + unit;
  }
  return label + '：' + shown.join('、');
}

/** 生成方案内实际规则内容预览（无规则时返回空串） */
export function formatHomeFilterProfilePreview(
  prof: HomeFilterProfile,
  maxPerGroup: number = 4
): string {
  const norm: HomeFilterProfile = cloneHomeFilterProfile(prof);
  const segs: string[] = [];
  const onlyKwSeg: string = formatGroupPreviewSegment('仅看词', norm.onlyKeywords, '条', maxPerGroup);
  if (onlyKwSeg !== '') {
    segs.push(onlyKwSeg);
  }
  const blkKwSeg: string = formatGroupPreviewSegment('屏蔽词', norm.blockedKeywords, '条', maxPerGroup);
  if (blkKwSeg !== '') {
    segs.push(blkKwSeg);
  }
  const onlyTagSeg: string = formatGroupPreviewSegment('仅看标签', norm.onlyTags, '个', maxPerGroup);
  if (onlyTagSeg !== '') {
    segs.push(onlyTagSeg);
  }
  const blkTagSeg: string = formatGroupPreviewSegment('屏蔽标签', norm.blockedTags, '个', maxPerGroup);
  if (blkTagSeg !== '') {
    segs.push(blkTagSeg);
  }
  const onlyUpSeg: string = formatGroupPreviewSegment('仅看UP', norm.onlyUps, '人', maxPerGroup);
  if (onlyUpSeg !== '') {
    segs.push(onlyUpSeg);
  }
  const blkZoneSeg: string = formatGroupPreviewSegment('屏蔽分区', norm.blockedZones, '项', maxPerGroup);
  if (blkZoneSeg !== '') {
    segs.push(blkZoneSeg);
  }
  const onlyZoneSeg: string = formatGroupPreviewSegment('仅看分区', norm.onlyZones, '项', maxPerGroup);
  if (onlyZoneSeg !== '') {
    segs.push(onlyZoneSeg);
  }
  return segs.join(' · ');
}

function formatDurationBrief(sec: number): string {
  if (sec >= 3600 && sec % 3600 === 0) {
    return String(Math.floor(sec / 3600)) + ' 小时';
  }
  if (sec >= 60 && sec % 60 === 0) {
    return String(Math.floor(sec / 60)) + ' 分钟';
  }
  return String(sec) + ' 秒';
}

function formatViewsBrief(views: number): string {
  if (views >= 10000 && views % 10000 === 0) {
    return String(Math.floor(views / 10000)) + ' 万';
  }
  return String(views);
}

/** 生成方案内数值阈值摘要（用于编辑页顶部展示） */
export function formatHomeFilterProfileThresholdLine(prof: HomeFilterProfile): string {
  const norm: HomeFilterProfile = cloneHomeFilterProfile(prof);
  const parts: string[] = [];
  if (norm.minViews > 0) {
    parts.push('播放 \u2265 ' + formatViewsBrief(norm.minViews));
  }
  if (norm.minLikeRatePct > 0) {
    parts.push('赞率 \u2265 ' + String(norm.minLikeRatePct) + '%');
  }
  if (norm.minDurationSec > 0) {
    parts.push('时长 \u2265 ' + formatDurationBrief(norm.minDurationSec));
  }
  if (norm.maxDurationSec > 0) {
    parts.push('时长 \u2264 ' + formatDurationBrief(norm.maxDurationSec));
  }
  if (norm.maxPubAgeDays > 0) {
    if (norm.maxPubAgeDays === 1) {
      parts.push('24 小时内');
    } else if (norm.maxPubAgeDays === 365) {
      parts.push('1 年内');
    } else {
      parts.push(String(norm.maxPubAgeDays) + ' 天内');
    }
  }
  if (parts.length === 0) {
    return '未设播放量、赞率或时长阈值';
  }
  return parts.join(' · ');
}

/** 计算方案半模态滚动区最大高度（兼顾直板竖屏、横屏、Pura X 1:1 外屏与平板大屏） */
export function resolveProfileSheetScrollMaxHeightVp(
  winHeightVp: number,
  mode: string,
  keyboardFocused: boolean = false
): number {
  const h: number = Number.isFinite(winHeightVp) && winHeightVp > 0 ? winHeightVp : 800;
  if (mode === 'edit') {
    if (keyboardFocused) {
      const rawIme: number = Math.round(h * 0.34);
      const minIme: number = h <= 380 ? 100 : 220;
      return Math.max(minIme, Math.min(340, rawIme));
    }
    const rawEdit: number = Math.round(h * 0.44);
    const minEdit: number = h <= 380 ? 120 : 220;
    return Math.max(minEdit, Math.min(440, rawEdit));
  }
  const rawPick: number = Math.round(h * 0.54);
  const minPick: number = h <= 380 ? 140 : 190;
  return Math.max(minPick, Math.min(480, rawPick));
}
