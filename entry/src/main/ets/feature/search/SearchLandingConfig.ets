/**
 * 搜索主页（历史 / 搜索发现 / B 站热搜）板块上下排序单一事实源与纯逻辑规则（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * 1) 始终维护 3 个合法板块的完整排列（默认 ['history', 'discover', 'hot']，严格保留既有默认体验）；
 * 2) 与 hideSearchDiscover / hideSearchHot 正交解耦：隐藏或暂无数据时不丢失用户自定义槽位，重新开启或产生搜索历史后自动回到原位；
 * 3) 提供归一化、序列化/反序列化、边界安全上移/下移、可见板块裁剪、默认态判断与摘要格式化。
 */

export type SearchLandingSectionId = 'history' | 'discover' | 'hot';

export const SEARCH_SECTION_HISTORY: SearchLandingSectionId = 'history';
export const SEARCH_SECTION_DISCOVER: SearchLandingSectionId = 'discover';
export const SEARCH_SECTION_HOT: SearchLandingSectionId = 'hot';

export const DEFAULT_SEARCH_LANDING_ORDER: SearchLandingSectionId[] = [
  SEARCH_SECTION_HISTORY,
  SEARCH_SECTION_DISCOVER,
  SEARCH_SECTION_HOT
];

export const DEFAULT_SEARCH_LANDING_ORDER_KEY: string = 'history,discover,hot';

export interface SearchLandingSectionMeta {
  id: SearchLandingSectionId;
  title: string;
  shortTitle: string;
  desc: string;
}

export const SEARCH_LANDING_SECTION_CATALOG: SearchLandingSectionMeta[] = [
  {
    id: SEARCH_SECTION_HISTORY,
    title: '搜索历史',
    shortTitle: '历史',
    desc: '有本机搜索记录时自动展示'
  },
  {
    id: SEARCH_SECTION_DISCOVER,
    title: '搜索发现',
    shortTitle: '发现',
    desc: '推荐探索词与换一换'
  },
  {
    id: SEARCH_SECTION_HOT,
    title: 'B 站热搜',
    shortTitle: '热搜',
    desc: 'B 站实时热搜榜单'
  }
];

export function isSearchLandingSectionId(raw: string): boolean {
  return raw === SEARCH_SECTION_HISTORY ||
    raw === SEARCH_SECTION_DISCOVER ||
    raw === SEARCH_SECTION_HOT;
}

function asSearchLandingSectionId(raw: string): SearchLandingSectionId | null {
  if (raw === SEARCH_SECTION_HISTORY) {
    return SEARCH_SECTION_HISTORY;
  }
  if (raw === SEARCH_SECTION_DISCOVER) {
    return SEARCH_SECTION_DISCOVER;
  }
  if (raw === SEARCH_SECTION_HOT) {
    return SEARCH_SECTION_HOT;
  }
  return null;
}

/**
 * 归一化搜索主页板块顺序：
 * - 非数组 / 损坏 / 缺失字段时回落默认顺序 ['history', 'discover', 'hot']；
 * - 保留已保存合法项的相对顺序并去重，缺失项按默认顺序自动补全，确保始终为完整 3 项排列。
 */
export function normalizeSearchLandingOrder(raw: Object | null | undefined): SearchLandingSectionId[] {
  const out: SearchLandingSectionId[] = [];
  if (Array.isArray(raw)) {
    for (let i = 0; i < raw.length; i++) {
      const cleaned: string = String(raw[i] ?? '').trim();
      const id: SearchLandingSectionId | null = asSearchLandingSectionId(cleaned);
      if (id !== null && out.indexOf(id) < 0) {
        out.push(id);
      }
    }
  }
  for (let i = 0; i < DEFAULT_SEARCH_LANDING_ORDER.length; i++) {
    const fallbackId: SearchLandingSectionId = DEFAULT_SEARCH_LANDING_ORDER[i];
    if (out.indexOf(fallbackId) < 0) {
      out.push(fallbackId);
    }
  }
  return out;
}

export function serializeSearchLandingOrder(raw: Object | null | undefined): string {
  return normalizeSearchLandingOrder(raw).join(',');
}

export function parseSearchLandingOrderKey(rawKey: string | null | undefined): SearchLandingSectionId[] {
  if (typeof rawKey !== 'string' || rawKey.trim() === '') {
    return DEFAULT_SEARCH_LANDING_ORDER.slice();
  }
  return normalizeSearchLandingOrder(rawKey.split(','));
}

export function isDefaultSearchLandingOrder(raw: Object | null | undefined): boolean {
  const norm: SearchLandingSectionId[] = normalizeSearchLandingOrder(raw);
  for (let i = 0; i < DEFAULT_SEARCH_LANDING_ORDER.length; i++) {
    if (norm[i] !== DEFAULT_SEARCH_LANDING_ORDER[i]) {
      return false;
    }
  }
  return true;
}

/**
 * 上下移动指定板块：
 * - delta < 0 上移一位，delta > 0 下移一位；
 * - 越界、未知 ID 或 delta === 0 时原样返回归一化副本。
 */
export function moveSearchLandingSection(
  current: Object | null | undefined,
  id: string,
  delta: number
): SearchLandingSectionId[] {
  const next: SearchLandingSectionId[] = normalizeSearchLandingOrder(current);
  const typedId: SearchLandingSectionId | null = asSearchLandingSectionId(id.trim());
  if (typedId === null || delta === 0 || !Number.isFinite(delta)) {
    return next;
  }
  const idx: number = next.indexOf(typedId);
  const step: number = delta < 0 ? -1 : 1;
  const target: number = idx + step;
  if (idx < 0 || target < 0 || target >= next.length) {
    return next;
  }
  const tmp: SearchLandingSectionId = next[idx];
  next[idx] = next[target];
  next[target] = tmp;
  return next;
}

/**
 * 结合实时数据与隐藏开关，按自定义顺序解析当前搜索主页应渲染的板块列表：
 * - history：有本地搜索记录时展示；
 * - discover：未开启 hideDiscover 且已拉取到搜索发现词时展示；
 * - hot：未开启 hideHot 且已拉取到热搜词时展示。
 */
export function resolveVisibleSearchLandingSections(
  order: Object | null | undefined,
  hasHistory: boolean,
  hideDiscover: boolean,
  hasDiscover: boolean,
  hideHot: boolean,
  hasHot: boolean
): SearchLandingSectionId[] {
  const norm: SearchLandingSectionId[] = normalizeSearchLandingOrder(order);
  const visible: SearchLandingSectionId[] = [];
  for (let i = 0; i < norm.length; i++) {
    const secId: SearchLandingSectionId = norm[i];
    if (secId === SEARCH_SECTION_HISTORY) {
      if (hasHistory) {
        visible.push(secId);
      }
    } else if (secId === SEARCH_SECTION_DISCOVER) {
      if (!hideDiscover && hasDiscover) {
        visible.push(secId);
      }
    } else if (secId === SEARCH_SECTION_HOT) {
      if (!hideHot && hasHot) {
        visible.push(secId);
      }
    }
  }
  return visible;
}

export function searchLandingSectionTitle(id: string): string {
  for (let i = 0; i < SEARCH_LANDING_SECTION_CATALOG.length; i++) {
    if (SEARCH_LANDING_SECTION_CATALOG[i].id === id) {
      return SEARCH_LANDING_SECTION_CATALOG[i].title;
    }
  }
  return id;
}

export function searchLandingSectionShortTitle(id: string): string {
  for (let i = 0; i < SEARCH_LANDING_SECTION_CATALOG.length; i++) {
    if (SEARCH_LANDING_SECTION_CATALOG[i].id === id) {
      return SEARCH_LANDING_SECTION_CATALOG[i].shortTitle;
    }
  }
  return id;
}

export function searchLandingSectionDesc(id: string): string {
  for (let i = 0; i < SEARCH_LANDING_SECTION_CATALOG.length; i++) {
    if (SEARCH_LANDING_SECTION_CATALOG[i].id === id) {
      return SEARCH_LANDING_SECTION_CATALOG[i].desc;
    }
  }
  return '';
}

export function summarizeSearchLandingOrder(order: Object | null | undefined): string {
  const norm: SearchLandingSectionId[] = normalizeSearchLandingOrder(order);
  const parts: string[] = [];
  for (let i = 0; i < norm.length; i++) {
    parts.push(searchLandingSectionShortTitle(norm[i]));
  }
  return parts.join(' / ');
}
