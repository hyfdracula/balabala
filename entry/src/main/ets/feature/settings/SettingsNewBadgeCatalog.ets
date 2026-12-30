/**
 * 设置页新功能「新」字微标单一真相源（SSOT · 零 HarmonyOS SDK 依赖，可直接由 Node 单测验证）：
 * - 统一声明各版本新增功能对应的设置项、归属一级设置父入口、二级路由与搜索索引 ID；
 * - 具备基于语义化版本号的自动过期窗口（默认覆盖引入版本及下一版本，超窗自动隐退，永不堆积过时角标）；
 * - 具备父级透传与已读消标规则：
 *   1. 一级设置页父入口在存在「窗口期内且尚未访问过」的新功能时显示微型「新」字；
 *   2. 用户进入对应二级设置页后自动标记该页当前版本新功能已浏览，返回一级设置页即刻消去父级提示；
 *   3. 二级设置页内的新增设置项及搜索命中结果在整个版本窗口期内保持稳定温和展示，防止误点退出后漏看，版本迭代超窗自动隐藏；
 * - 后续任意版本新增设置项时，仅需在 `SETTINGS_NEW_BADGE_CATALOG` 追加 1 条并在目标设置行传 `showNewBadge` 即可全站联动。
 */

export const SETTINGS_NEW_BADGE_TEXT: string = '新';
export const SETTINGS_NEW_BADGE_DEFAULT_WINDOW: number = 2;

export interface SemverTriplet {
  major: number;
  minor: number;
  patch: number;
}

export interface SettingsNewBadgeEntry {
  /** 唯一功能标识（供二级页设置行查询与已读状态持久化） */
  id: string;
  /** 归属一级设置页入口 ID 列表（与 SettingsPage / SIMPLE_SETTINGS_GROUPS 一一对应，支持同一设置挂载于多入口） */
  parentIds: string[];
  /** 归属二级设置页路由名列表（进入任一路由后即自动为对应父入口消标） */
  routes: string[];
  /** 关联搜索索引 ID（与 SettingsRegistry.SETTINGS_SEARCH_INDEX[].id 一致，命中时同步展示「新」标） */
  searchId?: string;
  /** 引入该设置项的应用语义化版本号（如 '1.8.16'） */
  sinceVersion: string;
  /** 有效展示跨度（版本步数，默认 SETTINGS_NEW_BADGE_DEFAULT_WINDOW = 2） */
  windowVersions?: number;
}

/**
 * 新功能设置项「新」字微标注册表（按版本倒序维护，超窗条目可随时清理或保留自动失效）。
 */
export const SETTINGS_NEW_BADGE_CATALOG: SettingsNewBadgeEntry[] = [
  // ===== v1.8.17 新增设置项 =====
  {
    id: 'sponsor_skip_fade',
    parentIds: ['sponsor'],
    routes: ['settings_sponsor'],
    searchId: 'sr_sponsor_skip_fade',
    sinceVersion: '1.8.17'
  },
  // ===== v1.8.16 新增设置项 =====
  {
    id: 'player_panel_top_rounded',
    parentIds: ['play_settings'],
    routes: ['settings_player'],
    searchId: 'sr_player_panel_top_rounded',
    sinceVersion: '1.8.16'
  },
  {
    id: 'comment_swipe_free_dock',
    parentIds: ['play_settings', 'gesture'],
    routes: ['settings_player', 'settings_gesture'],
    searchId: 'sr_player_comment_swipe_free_dock',
    sinceVersion: '1.8.16'
  },
  {
    id: 'live_playback_behavior',
    parentIds: ['play_settings'],
    routes: ['settings_player'],
    searchId: 'sr_live_playback_behavior',
    sinceVersion: '1.8.16'
  },
  {
    id: 'home_filter_profiles',
    parentIds: ['home_filter'],
    routes: ['settings_home_filter'],
    sinceVersion: '1.8.16'
  },
  {
    id: 'bg_offline_download',
    parentIds: ['bg_offline_download'],
    routes: ['settings'],
    searchId: 'sr_bg_offline_download',
    sinceVersion: '1.8.16'
  },
  {
    id: 'home_background',
    parentIds: ['home_feed'],
    routes: ['settings_home_feed', 'settings_home_background'],
    searchId: 'sr_home_background',
    sinceVersion: '1.8.16'
  },
  {
    id: 'tap_current_tab_refresh',
    parentIds: ['home_feed'],
    routes: ['settings_home_feed'],
    searchId: 'sr_tap_current_tab_refresh',
    sinceVersion: '1.8.16'
  },
  {
    id: 'home_zone_pinned',
    parentIds: ['home_feed'],
    routes: ['settings_home_feed'],
    searchId: 'sr_home_zone_pinned',
    sinceVersion: '1.8.16'
  },
  {
    id: 'listen_playlist_order',
    parentIds: ['home_feed'],
    routes: ['settings_home_feed'],
    searchId: 'sr_listen_playlist_order',
    sinceVersion: '1.8.16'
  },
  {
    id: 'long_press_hide_controls',
    parentIds: ['gesture'],
    routes: ['settings_gesture'],
    searchId: 'sr_long_press_hide_controls',
    sinceVersion: '1.8.16'
  },
  // ===== v1.8.15 新增设置项（在 1.8.16 仍处 2 版窗口期内，1.8.17 起自动隐退） =====
  {
    id: 'player_hide_status_bar',
    parentIds: ['play_settings'],
    routes: ['settings_player'],
    searchId: 'sr_player_hide_status_bar',
    sinceVersion: '1.8.15'
  },
  {
    id: 'player_sub_route_play',
    parentIds: ['play_settings'],
    routes: ['settings_player'],
    searchId: 'sr_player_sub_route_play',
    sinceVersion: '1.8.15'
  },
  {
    id: 'danmaku_top_avoid',
    parentIds: ['danmaku'],
    routes: ['settings_danmaku'],
    searchId: 'sr_danmaku_top_avoid',
    sinceVersion: '1.8.15'
  },
  {
    id: 'comment_send_immersive',
    parentIds: ['advanced_visual', 'dyn_comment'],
    routes: ['settings_advanced_visual', 'settings_dyn_comment'],
    searchId: 'sr_comment_send_immersive',
    sinceVersion: '1.8.15'
  }
];

/** 解析语义化版本三元组（容错前导 v 与预发布后缀，如 'v1.8.16-beta.1' -> {1, 8, 16}） */
export function parseSemverTriplet(raw: string): SemverTriplet | null {
  if (typeof raw !== 'string') {
    return null;
  }
  const cleaned: string = raw.trim().replace(/^[vV]/, '').split('-')[0].split('+')[0].trim();
  if (cleaned === '') {
    return null;
  }
  const parts: string[] = cleaned.split('.');
  if (parts.length < 2 || parts.length > 4) {
    return null;
  }
  const nums: number[] = [];
  for (let i = 0; i < 3; i++) {
    const seg: string = i < parts.length ? parts[i].trim() : '0';
    if (!/^\d+$/.test(seg)) {
      return null;
    }
    const n: number = Number(seg);
    if (!Number.isFinite(n) || n < 0) {
      return null;
    }
    nums.push(Math.floor(n));
  }
  return {
    major: nums[0],
    minor: nums[1],
    patch: nums[2]
  };
}

export function compareSemver(a: SemverTriplet, b: SemverTriplet): number {
  if (a.major !== b.major) {
    return a.major > b.major ? 1 : -1;
  }
  if (a.minor !== b.minor) {
    return a.minor > b.minor ? 1 : -1;
  }
  if (a.patch !== b.patch) {
    return a.patch > b.patch ? 1 : -1;
  }
  return 0;
}

export function normalizeNewBadgeWindow(windowVersions?: number): number {
  if (windowVersions === undefined || !Number.isFinite(windowVersions)) {
    return SETTINGS_NEW_BADGE_DEFAULT_WINDOW;
  }
  return Math.max(1, Math.min(10, Math.floor(windowVersions)));
}

/**
 * 解析当前生效的应用版本字符串：
 * 若运行期版本读取正常则直接使用；异常空串时兜底回退至注册表最高 sinceVersion，避免全量徽标误失效。
 */
export function resolveEffectiveCatalogVersion(
  rawAppVersion: string,
  catalog: SettingsNewBadgeEntry[] = SETTINGS_NEW_BADGE_CATALOG
): string {
  if (parseSemverTriplet(rawAppVersion) !== null) {
    return rawAppVersion.trim();
  }
  let bestStr: string = '1.8.16';
  let bestTriplet: SemverTriplet | null = null;
  for (let i = 0; i < catalog.length; i++) {
    const parsed: SemverTriplet | null = parseSemverTriplet(catalog[i].sinceVersion);
    if (parsed !== null && (bestTriplet === null || compareSemver(parsed, bestTriplet) > 0)) {
      bestTriplet = parsed;
      bestStr = catalog[i].sinceVersion.trim();
    }
  }
  return bestStr;
}

/**
 * 判定某条新功能记录在当前应用版本下是否处于有效展示窗口内：
 * - 若当前处于开发分支预标（current < since）：直接展示，方便开发/内测提前验收；
 * - 同主次版本（如 1.8.16 -> 1.8.17）：补丁差 `< windowVersions` 时展示，超窗自动隐退；
 * - 次版本跨 1 阶（如 1.8.16 -> 1.9.0）：将 `.0` 计作 1 步，允许 `1 + current.patch < windowVersions`；
 * - 跨主版本或跨 2 个及以上次版本：自动隐退。
 */
export function isVersionWithinNewBadgeWindow(
  currentVersion: string,
  sinceVersion: string,
  windowVersions?: number
): boolean {
  const cur: SemverTriplet | null = parseSemverTriplet(currentVersion);
  const since: SemverTriplet | null = parseSemverTriplet(sinceVersion);
  if (cur === null || since === null) {
    return false;
  }
  const win: number = normalizeNewBadgeWindow(windowVersions);
  if (compareSemver(cur, since) < 0) {
    return true;
  }
  if (cur.major > since.major) {
    return false;
  }
  if (cur.minor === since.minor) {
    const patchDiff: number = cur.patch - since.patch;
    return patchDiff >= 0 && patchDiff < win;
  }
  if (cur.minor === since.minor + 1) {
    const step: number = 1 + cur.patch;
    return step < win;
  }
  return false;
}

/** 判定单个设置项（二级页内或直铺叶节点）当前是否应显示微型「新」字标记 */
export function isSettingNewBadgeActive(
  entryId: string,
  rawAppVersion: string,
  catalog: SettingsNewBadgeEntry[] = SETTINGS_NEW_BADGE_CATALOG
): boolean {
  const cleanId: string = entryId.trim();
  if (cleanId === '') {
    return false;
  }
  const effectiveVer: string = resolveEffectiveCatalogVersion(rawAppVersion, catalog);
  for (let i = 0; i < catalog.length; i++) {
    const item: SettingsNewBadgeEntry = catalog[i];
    if (item.id === cleanId) {
      return isVersionWithinNewBadgeWindow(effectiveVer, item.sinceVersion, item.windowVersions);
    }
  }
  return false;
}

/** 判定设置搜索结果条目是否应显示微型「新」字标记 */
export function isSearchItemNewBadgeActive(
  searchId: string,
  rawAppVersion: string,
  catalog: SettingsNewBadgeEntry[] = SETTINGS_NEW_BADGE_CATALOG
): boolean {
  const cleanSearchId: string = searchId.trim();
  if (cleanSearchId === '') {
    return false;
  }
  const effectiveVer: string = resolveEffectiveCatalogVersion(rawAppVersion, catalog);
  for (let i = 0; i < catalog.length; i++) {
    const item: SettingsNewBadgeEntry = catalog[i];
    if (item.searchId === cleanSearchId &&
      isVersionWithinNewBadgeWindow(effectiveVer, item.sinceVersion, item.windowVersions)) {
      return true;
    }
  }
  return false;
}

/** 统计一级设置页某父入口下仍处于有效窗口且尚未访问过的新功能数量 */
export function countUnseenNewBadgesForParent(
  parentId: string,
  rawAppVersion: string,
  seenIds: string[],
  catalog: SettingsNewBadgeEntry[] = SETTINGS_NEW_BADGE_CATALOG
): number {
  const cleanParent: string = parentId.trim();
  if (cleanParent === '') {
    return 0;
  }
  const effectiveVer: string = resolveEffectiveCatalogVersion(rawAppVersion, catalog);
  let count: number = 0;
  for (let i = 0; i < catalog.length; i++) {
    const item: SettingsNewBadgeEntry = catalog[i];
    if (item.parentIds.indexOf(cleanParent) < 0) {
      continue;
    }
    if (!isVersionWithinNewBadgeWindow(effectiveVer, item.sinceVersion, item.windowVersions)) {
      continue;
    }
    if (seenIds.indexOf(item.id) < 0) {
      count += 1;
    }
  }
  return count;
}

/** 判定一级设置页某父入口是否应透传显示微型「新」字标记 */
export function hasUnseenNewBadgeForParent(
  parentId: string,
  rawAppVersion: string,
  seenIds: string[],
  catalog: SettingsNewBadgeEntry[] = SETTINGS_NEW_BADGE_CATALOG
): boolean {
  return countUnseenNewBadgesForParent(parentId, rawAppVersion, seenIds, catalog) > 0;
}

/** 收集某二级设置路由下当前窗口期内全部有效的新功能 ID（进入路由时用于自动标记已读） */
export function collectActiveBadgeIdsForRoute(
  route: string,
  rawAppVersion: string,
  catalog: SettingsNewBadgeEntry[] = SETTINGS_NEW_BADGE_CATALOG
): string[] {
  const cleanRoute: string = route.trim();
  if (cleanRoute === '') {
    return [];
  }
  const effectiveVer: string = resolveEffectiveCatalogVersion(rawAppVersion, catalog);
  const out: string[] = [];
  for (let i = 0; i < catalog.length; i++) {
    const item: SettingsNewBadgeEntry = catalog[i];
    if (item.routes.indexOf(cleanRoute) < 0) {
      continue;
    }
    if (!isVersionWithinNewBadgeWindow(effectiveVer, item.sinceVersion, item.windowVersions)) {
      continue;
    }
    if (out.indexOf(item.id) < 0) {
      out.push(item.id);
    }
  }
  return out;
}

/** 合并并去重已读新功能 ID，同时自动修剪超窗过期条目，防止持久化列表无限增长 */
export function mergeSeenSettingNewBadgeIds(
  existingSeenIds: string[],
  newlySeenIds: string[],
  rawAppVersion: string,
  catalog: SettingsNewBadgeEntry[] = SETTINGS_NEW_BADGE_CATALOG
): string[] {
  const effectiveVer: string = resolveEffectiveCatalogVersion(rawAppVersion, catalog);
  const activeSet: Set<string> = new Set<string>();
  for (let i = 0; i < catalog.length; i++) {
    const item: SettingsNewBadgeEntry = catalog[i];
    if (isVersionWithinNewBadgeWindow(effectiveVer, item.sinceVersion, item.windowVersions)) {
      activeSet.add(item.id);
    }
  }
  const merged: string[] = [];
  const appendSafe = (list: string[]): void => {
    for (let i = 0; i < list.length; i++) {
      const id: string = typeof list[i] === 'string' ? list[i].trim() : '';
      if (id !== '' && activeSet.has(id) && merged.indexOf(id) < 0) {
        merged.push(id);
      }
    }
  };
  appendSafe(existingSeenIds);
  appendSafe(newlySeenIds);
  return merged;
}

/** 容错解析本地持久化的已读新功能 ID 列表 JSON */
export function parseSeenSettingNewBadgeIdsJson(raw: string): string[] {
  if (typeof raw !== 'string' || raw.trim() === '') {
    return [];
  }
  try {
    const parsed: Object = JSON.parse(raw) as Object;
    if (!Array.isArray(parsed)) {
      return [];
    }
    const out: string[] = [];
    for (let i = 0; i < parsed.length; i++) {
      const s: string = typeof parsed[i] === 'string' ? (parsed[i] as string).trim() : '';
      if (s !== '' && out.indexOf(s) < 0) {
        out.push(s);
      }
    }
    return out;
  } catch (_e) {
    return [];
  }
}
