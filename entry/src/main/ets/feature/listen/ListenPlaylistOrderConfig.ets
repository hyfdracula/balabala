/**
 * 「听」歌单页（B 站收藏夹歌单 / 本地自建歌单 / 本地离线音频）板块上下排序单一事实源与纯逻辑规则（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * 1) 始终维护 3 个合法板块的完整排列（默认 ['fav', 'local', 'offline']，严格遵守新旧体验并存原则保留既有默认顺序）；
 * 2) 支持一键将「本地自建歌单」置顶（['local', 'fav', 'offline']）并将「B 站收藏夹歌单」整体排在下方，且绝不改变 B 站收藏夹内部的原始顺序；
 * 3) 当「本地离线音频」暂无数据时仅隐藏渲染、绝不丢失自定义槽位，有缓存后自动按用户指定位置呈现；
 * 4) 提供归一化、序列化/反序列化、边界安全上移/下移、一键自建置顶切换、可见板块裁剪、默认态判断与摘要格式化。
 */

export type ListenPlaylistSectionId = 'fav' | 'local' | 'offline';

export const LISTEN_PLAYLIST_SECTION_FAV: ListenPlaylistSectionId = 'fav';
export const LISTEN_PLAYLIST_SECTION_LOCAL: ListenPlaylistSectionId = 'local';
export const LISTEN_PLAYLIST_SECTION_OFFLINE: ListenPlaylistSectionId = 'offline';

export const DEFAULT_LISTEN_PLAYLIST_ORDER: ListenPlaylistSectionId[] = [
  LISTEN_PLAYLIST_SECTION_FAV,
  LISTEN_PLAYLIST_SECTION_LOCAL,
  LISTEN_PLAYLIST_SECTION_OFFLINE
];

export const LOCAL_FIRST_LISTEN_PLAYLIST_ORDER: ListenPlaylistSectionId[] = [
  LISTEN_PLAYLIST_SECTION_LOCAL,
  LISTEN_PLAYLIST_SECTION_FAV,
  LISTEN_PLAYLIST_SECTION_OFFLINE
];

export const DEFAULT_LISTEN_PLAYLIST_ORDER_KEY: string = 'fav,local,offline';

export interface ListenPlaylistSectionMeta {
  id: ListenPlaylistSectionId;
  title: string;
  shortTitle: string;
  desc: string;
}

export const LISTEN_PLAYLIST_SECTION_CATALOG: ListenPlaylistSectionMeta[] = [
  {
    id: LISTEN_PLAYLIST_SECTION_LOCAL,
    title: '本地自建歌单',
    shortTitle: '自建歌单',
    desc: '本机创建的专属音乐与播客歌单'
  },
  {
    id: LISTEN_PLAYLIST_SECTION_FAV,
    title: 'B 站收藏夹歌单',
    shortTitle: '收藏夹',
    desc: '整体移动，保持 B 站原顺序'
  },
  {
    id: LISTEN_PLAYLIST_SECTION_OFFLINE,
    title: '本地离线音频',
    shortTitle: '离线音频',
    desc: '有本机离线缓存音频时自动展示'
  }
];

export function isListenPlaylistSectionId(raw: string): boolean {
  return raw === LISTEN_PLAYLIST_SECTION_FAV ||
    raw === LISTEN_PLAYLIST_SECTION_LOCAL ||
    raw === LISTEN_PLAYLIST_SECTION_OFFLINE;
}

function asListenPlaylistSectionId(raw: string): ListenPlaylistSectionId | null {
  if (raw === LISTEN_PLAYLIST_SECTION_FAV) {
    return LISTEN_PLAYLIST_SECTION_FAV;
  }
  if (raw === LISTEN_PLAYLIST_SECTION_LOCAL) {
    return LISTEN_PLAYLIST_SECTION_LOCAL;
  }
  if (raw === LISTEN_PLAYLIST_SECTION_OFFLINE) {
    return LISTEN_PLAYLIST_SECTION_OFFLINE;
  }
  return null;
}

/**
 * 归一化「听」歌单页板块顺序：
 * - 非数组 / 损坏 / 缺失字段时回落默认顺序 ['fav', 'local', 'offline']；
 * - 保留已保存合法项的相对顺序并去重，缺失项按默认顺序自动补全，确保始终为完整 3 项排列。
 */
export function normalizeListenPlaylistOrder(raw: Object | null | undefined): ListenPlaylistSectionId[] {
  const out: ListenPlaylistSectionId[] = [];
  if (Array.isArray(raw)) {
    for (let i = 0; i < raw.length; i++) {
      const cleaned: string = String(raw[i] ?? '').trim();
      const id: ListenPlaylistSectionId | null = asListenPlaylistSectionId(cleaned);
      if (id !== null && out.indexOf(id) < 0) {
        out.push(id);
      }
    }
  }
  for (let i = 0; i < DEFAULT_LISTEN_PLAYLIST_ORDER.length; i++) {
    const fallbackId: ListenPlaylistSectionId = DEFAULT_LISTEN_PLAYLIST_ORDER[i];
    if (out.indexOf(fallbackId) < 0) {
      out.push(fallbackId);
    }
  }
  return out;
}

export function serializeListenPlaylistOrder(raw: Object | null | undefined): string {
  return normalizeListenPlaylistOrder(raw).join(',');
}

export function parseListenPlaylistOrderKey(rawKey: string | null | undefined): ListenPlaylistSectionId[] {
  if (typeof rawKey !== 'string' || rawKey.trim() === '') {
    return DEFAULT_LISTEN_PLAYLIST_ORDER.slice();
  }
  return normalizeListenPlaylistOrder(rawKey.split(','));
}

export function isDefaultListenPlaylistOrder(raw: Object | null | undefined): boolean {
  const norm: ListenPlaylistSectionId[] = normalizeListenPlaylistOrder(raw);
  for (let i = 0; i < DEFAULT_LISTEN_PLAYLIST_ORDER.length; i++) {
    if (norm[i] !== DEFAULT_LISTEN_PLAYLIST_ORDER[i]) {
      return false;
    }
  }
  return true;
}

/** 判断「本地自建歌单」是否处于置顶首位（B 站收藏夹整体排在下方） */
export function isLocalPlaylistPinnedTop(raw: Object | null | undefined): boolean {
  const norm: ListenPlaylistSectionId[] = normalizeListenPlaylistOrder(raw);
  return norm.length > 0 && norm[0] === LISTEN_PLAYLIST_SECTION_LOCAL;
}

/**
 * 一键切换「本地自建歌单置顶」：
 * - pinnedTop = true：将 local 置顶到第 1 位，其余板块（fav / offline）保持原有相对顺序排在下方；
 * - pinnedTop = false：将 fav 恢复至第 1 位，其余板块（local / offline）保持原有相对顺序。
 */
export function applyLocalPlaylistTopPin(
  current: Object | null | undefined,
  pinnedTop: boolean
): ListenPlaylistSectionId[] {
  const norm: ListenPlaylistSectionId[] = normalizeListenPlaylistOrder(current);
  const head: ListenPlaylistSectionId = pinnedTop
    ? LISTEN_PLAYLIST_SECTION_LOCAL
    : LISTEN_PLAYLIST_SECTION_FAV;
  const out: ListenPlaylistSectionId[] = [head];
  for (let i = 0; i < norm.length; i++) {
    if (norm[i] !== head) {
      out.push(norm[i]);
    }
  }
  return out;
}

/**
 * 上下移动指定板块：
 * - delta < 0 上移一位，delta > 0 下移一位；
 * - 越界、未知 ID 或 delta === 0 时原样返回归一化副本。
 */
export function moveListenPlaylistSection(
  current: Object | null | undefined,
  id: string,
  delta: number
): ListenPlaylistSectionId[] {
  const next: ListenPlaylistSectionId[] = normalizeListenPlaylistOrder(current);
  const typedId: ListenPlaylistSectionId | null = asListenPlaylistSectionId(id.trim());
  if (typedId === null || delta === 0 || !Number.isFinite(delta)) {
    return next;
  }
  const idx: number = next.indexOf(typedId);
  const step: number = delta < 0 ? -1 : 1;
  const target: number = idx + step;
  if (idx < 0 || target < 0 || target >= next.length) {
    return next;
  }
  const tmp: ListenPlaylistSectionId = next[idx];
  next[idx] = next[target];
  next[target] = tmp;
  return next;
}

/**
 * 结合离线缓存实时数据，按用户自定义顺序解析「听」歌单页总览应渲染的板块列表：
 * - fav / local 始终展示；
 * - offline 仅在存在离线缓存音频时展示，无数据时跳过渲染但不破坏已保存排序。
 */
export function resolveVisibleListenPlaylistSections(
  order: Object | null | undefined,
  hasOfflineCaches: boolean
): ListenPlaylistSectionId[] {
  const norm: ListenPlaylistSectionId[] = normalizeListenPlaylistOrder(order);
  const visible: ListenPlaylistSectionId[] = [];
  for (let i = 0; i < norm.length; i++) {
    const secId: ListenPlaylistSectionId = norm[i];
    if (secId === LISTEN_PLAYLIST_SECTION_OFFLINE && !hasOfflineCaches) {
      continue;
    }
    visible.push(secId);
  }
  return visible;
}

export function listenPlaylistSectionTitle(id: string): string {
  for (let i = 0; i < LISTEN_PLAYLIST_SECTION_CATALOG.length; i++) {
    if (LISTEN_PLAYLIST_SECTION_CATALOG[i].id === id) {
      return LISTEN_PLAYLIST_SECTION_CATALOG[i].title;
    }
  }
  return id;
}

export function listenPlaylistSectionShortTitle(id: string): string {
  for (let i = 0; i < LISTEN_PLAYLIST_SECTION_CATALOG.length; i++) {
    if (LISTEN_PLAYLIST_SECTION_CATALOG[i].id === id) {
      return LISTEN_PLAYLIST_SECTION_CATALOG[i].shortTitle;
    }
  }
  return id;
}

export function listenPlaylistSectionDesc(id: string): string {
  for (let i = 0; i < LISTEN_PLAYLIST_SECTION_CATALOG.length; i++) {
    if (LISTEN_PLAYLIST_SECTION_CATALOG[i].id === id) {
      return LISTEN_PLAYLIST_SECTION_CATALOG[i].desc;
    }
  }
  return '';
}

export function summarizeListenPlaylistOrder(raw: Object | null | undefined): string {
  const norm: ListenPlaylistSectionId[] = normalizeListenPlaylistOrder(raw);
  if (isDefaultListenPlaylistOrder(norm)) {
    return '收藏夹在前';
  }
  if (norm[0] === LISTEN_PLAYLIST_SECTION_LOCAL &&
    norm[1] === LISTEN_PLAYLIST_SECTION_FAV &&
    norm[2] === LISTEN_PLAYLIST_SECTION_OFFLINE) {
    return '自建歌单置顶';
  }
  const labels: string[] = [];
  for (let i = 0; i < norm.length; i++) {
    labels.push(listenPlaylistSectionShortTitle(norm[i]));
  }
  return labels.join(' > ');
}
