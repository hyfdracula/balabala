/**
 * 首页「分区」页「热门 / 排行」内嵌入口与「常用」置顶栏目纯逻辑配置（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * 1. 定义分区频道内嵌「热门（-101）」「排行（-102）」的专属哨兵 tid 协议，与官方视频分区（> 0）和 PGC 正片（-1..-7）严格正交；
 * 2. 提供「常用」置顶列表（0..12 项）的归一化、序列化、增删、调序、摘要格式化与合法性白名单（仅允许热门 / 排行 / 番剧与影视 / 31 个官方视频分区）；
 * 3. 提供分区入口路由裁决（顶栏已启用热门/排行/番剧时直接切换顶栏频道，未启用时自动在分区内无缝承接展示）与分区二级条动态置顶重排。
 */

import {
  HOME_TAB_BANGUMI,
  HOME_TAB_HOT,
  HOME_TAB_RANK,
  HomeTabId,
  OFFICIAL_ZONE_CATALOG,
  homeTabLabel,
  isHomeTabEnabled,
  isPgcFeedTab,
  isZoneFeedTab,
  makePgcTabId,
  makeZoneTabId,
  officialZoneByTid,
  parsePgcSeasonType,
  parseZoneTabTid,
  pgcSeasonLabel
} from './HomeTabsConfig';

export const ZONE_SPECIAL_TID_HOT: number = -101;
export const ZONE_SPECIAL_TID_RANK: number = -102;

export const HOME_ZONE_PINNED_MAX_COUNT: number = 12;
export const DEFAULT_HOME_ZONE_PINNED: HomeTabId[] = [];
export const DEFAULT_HOME_ZONE_PINNED_KEY: string = '';

export interface ZoneFeaturedTileSpec {
  id: HomeTabId;
  label: string;
  subtitle: string;
}

export interface ZonePgcTileSpec {
  seasonType: number;
  tabId: HomeTabId;
  label: string;
}

export interface ZoneSubBarOption {
  id: string;
  label: string;
}

export interface ZoneEntryAction {
  kind: 'switch_home_tab' | 'open_zone_tid';
  homeTabId: HomeTabId;
  bangumiType: number;
  zoneTid: number;
}

export const ZONE_FEATURED_TILES: ZoneFeaturedTileSpec[] = [
  { id: HOME_TAB_HOT, label: '热门', subtitle: '热门精选' },
  { id: HOME_TAB_RANK, label: '排行', subtitle: '全站榜单' }
];

export const ZONE_PGC_TILES: ZonePgcTileSpec[] = [
  { seasonType: 1, tabId: HOME_TAB_BANGUMI, label: '番剧' },
  { seasonType: 4, tabId: makePgcTabId(4), label: '国创' },
  { seasonType: 3, tabId: makePgcTabId(3), label: '纪录片' },
  { seasonType: 2, tabId: makePgcTabId(2), label: '电影' },
  { seasonType: 5, tabId: makePgcTabId(5), label: '电视剧' },
  { seasonType: 7, tabId: makePgcTabId(7), label: '综艺' }
];

export function isZoneHotTid(tid: number): boolean {
  return Number.isFinite(tid) && Math.floor(tid) === ZONE_SPECIAL_TID_HOT;
}

export function isZoneRankTid(tid: number): boolean {
  return Number.isFinite(tid) && Math.floor(tid) === ZONE_SPECIAL_TID_RANK;
}

export function isZonePgcTid(tid: number): boolean {
  if (!Number.isFinite(tid)) {
    return false;
  }
  const clean: number = Math.floor(tid);
  return clean < 0 && clean > -100;
}

/**
 * 分区页当前子视图是否支持右上角视频流列数切换：
 * - 0（分区总览目录）与 PGC 影视海报网格（-1..-7）隐藏切列钮；
 * - 官方视频分区（> 0）以及内嵌「热门（-101）」「排行（-102）」均展示视频流，支持切列。
 */
export function zoneTidSupportsLayoutSwitch(tid: number): boolean {
  if (!Number.isFinite(tid)) {
    return false;
  }
  const clean: number = Math.floor(tid);
  return clean > 0 || clean === ZONE_SPECIAL_TID_HOT || clean === ZONE_SPECIAL_TID_RANK;
}

export function resolveZoneFeedTabId(tid: number): HomeTabId {
  const clean: number = Number.isFinite(tid) ? Math.floor(tid) : 0;
  if (clean === ZONE_SPECIAL_TID_HOT) {
    return HOME_TAB_HOT;
  }
  if (clean === ZONE_SPECIAL_TID_RANK) {
    return HOME_TAB_RANK;
  }
  if (clean > 0) {
    return makeZoneTabId(clean);
  }
  if (clean === -1) {
    return HOME_TAB_BANGUMI;
  }
  if (isZonePgcTid(clean)) {
    return makePgcTabId(-clean);
  }
  return HOME_TAB_HOT;
}

export function isZonePinnableId(raw: string): boolean {
  const clean: string = raw.trim();
  if (clean === '') {
    return false;
  }
  if (clean === HOME_TAB_HOT || clean === HOME_TAB_RANK || clean === HOME_TAB_BANGUMI) {
    return true;
  }
  return isPgcFeedTab(clean) || isZoneFeedTab(clean);
}

export function zoneIdToZoneTid(id: string): number {
  const clean: string = id.trim();
  if (clean === HOME_TAB_HOT) {
    return ZONE_SPECIAL_TID_HOT;
  }
  if (clean === HOME_TAB_RANK) {
    return ZONE_SPECIAL_TID_RANK;
  }
  if (clean === HOME_TAB_BANGUMI) {
    return -1;
  }
  if (isPgcFeedTab(clean)) {
    const st: number = parsePgcSeasonType(clean);
    return st > 0 ? -st : 0;
  }
  if (isZoneFeedTab(clean)) {
    return parseZoneTabTid(clean);
  }
  return 0;
}

export function normalizeHomeZonePinned(raw: Object | null | undefined): HomeTabId[] {
  if (!Array.isArray(raw)) {
    return DEFAULT_HOME_ZONE_PINNED.slice();
  }
  const out: HomeTabId[] = [];
  for (let i = 0; i < raw.length; i++) {
    const clean: string = String(raw[i] ?? '').trim();
    if (isZonePinnableId(clean) && out.indexOf(clean) < 0 && out.length < HOME_ZONE_PINNED_MAX_COUNT) {
      out.push(clean);
    }
  }
  return out;
}

export function serializeHomeZonePinned(raw: Object | null | undefined): string {
  return normalizeHomeZonePinned(raw).join(',');
}

export function parseHomeZonePinnedKey(rawKey: string | null | undefined): HomeTabId[] {
  if (typeof rawKey !== 'string' || rawKey.trim() === '') {
    return DEFAULT_HOME_ZONE_PINNED.slice();
  }
  return normalizeHomeZonePinned(rawKey.split(','));
}

export function isHomeZonePinned(list: Object | null | undefined, id: string): boolean {
  const clean: string = id.trim();
  if (!isZonePinnableId(clean)) {
    return false;
  }
  return normalizeHomeZonePinned(list).indexOf(clean) >= 0;
}

export function toggleHomeZonePinned(
  current: Object | null | undefined,
  id: string,
  pin?: boolean
): HomeTabId[] {
  const norm: HomeTabId[] = normalizeHomeZonePinned(current);
  const clean: string = id.trim();
  if (!isZonePinnableId(clean)) {
    return norm;
  }
  const idx: number = norm.indexOf(clean);
  const wantPin: boolean = pin !== undefined ? pin : (idx < 0);
  if (wantPin) {
    if (idx >= 0 || norm.length >= HOME_ZONE_PINNED_MAX_COUNT) {
      return norm;
    }
    return norm.concat([clean]);
  }
  if (idx < 0) {
    return norm;
  }
  return norm.filter((x: HomeTabId) => x !== clean);
}

export function moveHomeZonePinned(
  current: Object | null | undefined,
  id: string,
  delta: number
): HomeTabId[] {
  const next: HomeTabId[] = normalizeHomeZonePinned(current);
  const clean: string = id.trim();
  if (!isZonePinnableId(clean) || delta === 0 || !Number.isFinite(delta)) {
    return next;
  }
  const idx: number = next.indexOf(clean);
  const step: number = delta < 0 ? -1 : 1;
  const target: number = idx + step;
  if (idx < 0 || target < 0 || target >= next.length) {
    return next;
  }
  const tmp: HomeTabId = next[idx];
  next[idx] = next[target];
  next[target] = tmp;
  return next;
}

export function summarizeHomeZonePinned(raw: Object | null | undefined): string {
  const norm: HomeTabId[] = normalizeHomeZonePinned(raw);
  if (norm.length === 0) {
    return '未置顶';
  }
  const preview: string[] = [];
  const limit: number = Math.min(2, norm.length);
  for (let i = 0; i < limit; i++) {
    preview.push(homeTabLabel(norm[i]));
  }
  if (norm.length <= 2) {
    return preview.join(' / ');
  }
  return preview.join(' / ') + ' 等 ' + String(norm.length) + ' 项';
}

/**
 * 裁决用户在分区目录广场点按任意入口后的导航去向：
 * - 「热门 / 排行」：若首页顶栏已启用该频道则直接切过去，享受完整顶栏二级条；若顶栏已隐藏则在分区频道内以 -101/-102 直接承接；
 * - 「番剧与影视」：严格沿用既有优先级（顶栏已启用对应直达或番剧频道则切过去，否则以 -seasonType 在分区内承接）；
 * - 官方 31 视频分区：直接在分区内切至对应 tid，支持顶部二级条一键回「全部分区」。
 */
export function resolveZoneEntryAction(
  id: string,
  enabledHomeTabs: Object | null | undefined
): ZoneEntryAction {
  const clean: string = id.trim();
  if (clean === HOME_TAB_HOT) {
    if (isHomeTabEnabled(enabledHomeTabs, HOME_TAB_HOT)) {
      return { kind: 'switch_home_tab', homeTabId: HOME_TAB_HOT, bangumiType: 0, zoneTid: 0 };
    }
    return { kind: 'open_zone_tid', homeTabId: '', bangumiType: 0, zoneTid: ZONE_SPECIAL_TID_HOT };
  }
  if (clean === HOME_TAB_RANK) {
    if (isHomeTabEnabled(enabledHomeTabs, HOME_TAB_RANK)) {
      return { kind: 'switch_home_tab', homeTabId: HOME_TAB_RANK, bangumiType: 0, zoneTid: 0 };
    }
    return { kind: 'open_zone_tid', homeTabId: '', bangumiType: 0, zoneTid: ZONE_SPECIAL_TID_RANK };
  }
  if (clean === HOME_TAB_BANGUMI || isPgcFeedTab(clean)) {
    const seasonType: number = parsePgcSeasonType(clean);
    if (seasonType === 1 && isHomeTabEnabled(enabledHomeTabs, HOME_TAB_BANGUMI)) {
      return { kind: 'switch_home_tab', homeTabId: HOME_TAB_BANGUMI, bangumiType: 1, zoneTid: 0 };
    }
    const pgcId: string = makePgcTabId(seasonType);
    if (seasonType > 1 && isHomeTabEnabled(enabledHomeTabs, pgcId)) {
      return { kind: 'switch_home_tab', homeTabId: pgcId, bangumiType: 0, zoneTid: 0 };
    }
    if (seasonType !== 7 && isHomeTabEnabled(enabledHomeTabs, HOME_TAB_BANGUMI)) {
      return { kind: 'switch_home_tab', homeTabId: HOME_TAB_BANGUMI, bangumiType: seasonType, zoneTid: 0 };
    }
    return { kind: 'open_zone_tid', homeTabId: '', bangumiType: 0, zoneTid: -Math.abs(seasonType) };
  }
  if (isZoneFeedTab(clean)) {
    return { kind: 'open_zone_tid', homeTabId: '', bangumiType: 0, zoneTid: parseZoneTabTid(clean) };
  }
  return { kind: 'open_zone_tid', homeTabId: '', bangumiType: 0, zoneTid: 0 };
}

/**
 * 构建分区频道顶部二级条选项：
 * - 首项始终固定「全部分区（0）」便于一键返回分区广场；
 * - 紧随其后优先排布用户置顶的「常用」项，方便在常用分区与榜单间秒速横切；
 * - 若当前选中项是不在常用内的 PGC 影视正片，自动插入到「全部分区」之后保证高亮可见；
 * - 随后补全尚未出现的「热门」「排行」及 31 个官方视频分区（全局严格去重）。
 */
export function buildZoneSubBarOptions(
  pinnedIds: Object | null | undefined,
  activeZoneTid: number
): ZoneSubBarOption[] {
  const out: ZoneSubBarOption[] = [{ id: '0', label: '全部分区' }];
  const seen: Set<string> = new Set<string>(['0']);
  const pinned: HomeTabId[] = normalizeHomeZonePinned(pinnedIds);

  const activeClean: number = Number.isFinite(activeZoneTid) ? Math.floor(activeZoneTid) : 0;
  const activeKey: string = String(activeClean);
  let activePgcPinned: boolean = false;
  if (isZonePgcTid(activeClean)) {
    for (let i = 0; i < pinned.length; i++) {
      if (zoneIdToZoneTid(pinned[i]) === activeClean) {
        activePgcPinned = true;
        break;
      }
    }
    if (!activePgcPinned) {
      out.push({ id: activeKey, label: pgcSeasonLabel(-activeClean) });
      seen.add(activeKey);
    }
  }

  for (let i = 0; i < pinned.length; i++) {
    const pid: HomeTabId = pinned[i];
    const ztid: number = zoneIdToZoneTid(pid);
    const key: string = String(ztid);
    if (ztid !== 0 && !seen.has(key)) {
      out.push({ id: key, label: homeTabLabel(pid) });
      seen.add(key);
    }
  }

  const hotKey: string = String(ZONE_SPECIAL_TID_HOT);
  if (!seen.has(hotKey)) {
    out.push({ id: hotKey, label: '热门' });
    seen.add(hotKey);
  }
  const rankKey: string = String(ZONE_SPECIAL_TID_RANK);
  if (!seen.has(rankKey)) {
    out.push({ id: rankKey, label: '排行' });
    seen.add(rankKey);
  }

  for (let i = 0; i < OFFICIAL_ZONE_CATALOG.length; i++) {
    const z = OFFICIAL_ZONE_CATALOG[i];
    const key: string = String(z.tid);
    if (!seen.has(key)) {
      out.push({ id: key, label: z.label });
      seen.add(key);
    }
  }

  if (activeClean > 0 && !seen.has(activeKey)) {
    const zInfo = officialZoneByTid(activeClean);
    if (zInfo !== null) {
      out.push({ id: activeKey, label: zInfo.label });
      seen.add(activeKey);
    }
  }

  return out;
}

/**
 * 分区总览页编辑态生命周期收口规则：
 * 仅当用户仍停留在分区总览可见态且首页 Tab 位于前台时保留编辑态；
 * 一旦切离顶栏频道、切到底部其它 Tab 或组件失活，立即回落浏览态，
 * 保证每次从顶栏「分区」入口进入「全部分区」默认以浏览态展示，编辑由显式按钮触发。
 */
export function resolveZoneDirEditMode(
  editing: boolean,
  isActive: boolean,
  shellTab: number
): boolean {
  return editing && isActive && Number.isFinite(shellTab) && shellTab === 0;
}
