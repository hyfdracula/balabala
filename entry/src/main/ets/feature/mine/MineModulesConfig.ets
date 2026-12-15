import { VideoCardItem } from '../../common/Types';

/**
 * 「我的」页底部内容模块单一事实源、升级迁移规则与历史记录卡片纯逻辑（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * 1) 维护全部可选底部模块目录（默认启用「历史记录 / 稍后再看 / 我的收藏」，历史记录置于首位方便首屏快速续播）；
 * 2) 提供一次性无损升级迁移：仅对未曾自定义的老版本默认配置 ['watch_later', 'favorites'] 注入 'history'，
 *    绝不覆盖任何已自定义排序/精简/清空的用户配置，用户关闭后永久尊重不再回弹；
 * 3) 统一简洁模式叠加门控（mine_history_module / mine_watch_later / mine_favorites）与双向放行映射；
 * 4) 提供历史记录横向卡片的纯媒体稳定键、进度占比、直播状态徽标与断点/已看完时长格式化。
 */

export const MINE_MODULE_HISTORY: string = 'history';
export const MINE_MODULE_WATCH_LATER: string = 'watch_later';
export const MINE_MODULE_FAVORITES: string = 'favorites';
export const MINE_MODULE_BANGUMI: string = 'bangumi';
export const MINE_MODULE_OFFLINE: string = 'offline';
export const MINE_MODULE_AI_SUMMARY: string = 'ai_summary';
export const MINE_MODULE_NOTES: string = 'notes';

export const MINE_HISTORY_PREVIEW_LIMIT: number = 10;

export const LEGACY_DEFAULT_MINE_MODULES: string[] = [
  MINE_MODULE_WATCH_LATER,
  MINE_MODULE_FAVORITES
];

export const DEFAULT_MINE_MODULES: string[] = [
  MINE_MODULE_HISTORY,
  MINE_MODULE_WATCH_LATER,
  MINE_MODULE_FAVORITES
];

export const ALL_MINE_MODULES: string[] = [
  MINE_MODULE_HISTORY,
  MINE_MODULE_WATCH_LATER,
  MINE_MODULE_FAVORITES,
  MINE_MODULE_BANGUMI,
  MINE_MODULE_OFFLINE,
  MINE_MODULE_AI_SUMMARY,
  MINE_MODULE_NOTES
];

export interface MineModuleMeta {
  id: string;
  title: string;
  desc: string;
  simpleGateId: string;
}

export const MINE_MODULE_CATALOG: MineModuleMeta[] = [
  {
    id: MINE_MODULE_HISTORY,
    title: '历史记录',
    desc: '横向展示最近观看记录与进度，点击快速续播',
    simpleGateId: 'mine_history_module'
  },
  {
    id: MINE_MODULE_WATCH_LATER,
    title: '稍后再看',
    desc: '横向预览稍后再看队列与播放进度',
    simpleGateId: 'mine_watch_later'
  },
  {
    id: MINE_MODULE_FAVORITES,
    title: '我的收藏',
    desc: '收藏夹封面卡片与追番 · 影视入口',
    simpleGateId: 'mine_favorites'
  },
  {
    id: MINE_MODULE_BANGUMI,
    title: '追番 · 影视',
    desc: '我的追番、国创与追剧海报横向预览',
    simpleGateId: ''
  },
  {
    id: MINE_MODULE_OFFLINE,
    title: '离线缓存',
    desc: '本机已缓存视频快速续播入口',
    simpleGateId: ''
  },
  {
    id: MINE_MODULE_AI_SUMMARY,
    title: 'AI 总结',
    desc: '已保存的视频 AI 总结卡片预览',
    simpleGateId: ''
  },
  {
    id: MINE_MODULE_NOTES,
    title: '视频笔记',
    desc: '本地视频时间戳笔记卡片预览',
    simpleGateId: ''
  }
];

export interface MineModulesMigrationResult {
  modules: string[];
  migrated: boolean;
}

export interface SimpleMineIdsMigrationResult {
  ids: string[];
  migrated: boolean;
}

export function isMineModuleValid(id: string): boolean {
  return ALL_MINE_MODULES.indexOf(id) >= 0;
}

/**
 * 归一化用户保存的底部模块列表：
 * - 非数组（老版本未存此键）回落默认列表 ['history', 'watch_later', 'favorites']；
 * - 合法数组保留顺序、去重并剔除非法项，允许空数组（用户主动关闭全部底部模块）。
 */
export function normalizeMineModules(raw: Object | null | undefined): string[] {
  if (!Array.isArray(raw)) {
    return DEFAULT_MINE_MODULES.slice();
  }
  const out: string[] = [];
  for (let i = 0; i < raw.length; i++) {
    const id: string = String(raw[i] ?? '').trim();
    if (id !== '' && isMineModuleValid(id) && out.indexOf(id) < 0) {
      out.push(id);
    }
  }
  return out;
}

/** 判断模块列表是否为历史版本未曾自定义的默认组合 ['watch_later', 'favorites'] */
export function isLegacyDefaultMineModules(modules: string[]): boolean {
  return modules.length === LEGACY_DEFAULT_MINE_MODULES.length &&
    modules[0] === LEGACY_DEFAULT_MINE_MODULES[0] &&
    modules[1] === LEGACY_DEFAULT_MINE_MODULES[1];
}

/**
 * 一次性无损升级迁移：
 * - 若尚未执行迁移且保存值严格等于旧默认 ['watch_later', 'favorites']，自动升级为 ['history', 'watch_later', 'favorites']；
 * - 若用户已自定义（任意增删/重排/清空或已包含 history），原样保留并仅标记迁移完成，绝不干扰用户既有布局。
 */
export function migrateMineModulesForHistoryDefault(
  current: string[],
  alreadyMigrated: boolean
): MineModulesMigrationResult {
  const clean: string[] = normalizeMineModules(current);
  if (alreadyMigrated) {
    return { modules: clean, migrated: false };
  }
  if (isLegacyDefaultMineModules(clean)) {
    return { modules: DEFAULT_MINE_MODULES.slice(), migrated: true };
  }
  return { modules: clean, migrated: true };
}

/**
 * 同步迁移简洁模式「我的页项目」勾选列表：
 * - 仅在一次性升级窗口内，若用户原本保留了「历史记录」（mine_history）且尚未包含 mine_history_module，则自动补入；
 * - 若用户此前主动取消了 mine_history，则尊重其隐藏历史记录的意图不强行追加。
 */
export function migrateSimpleMineIdsForHistoryModule(
  current: string[],
  alreadyMigrated: boolean
): SimpleMineIdsMigrationResult {
  const out: string[] = current.slice();
  if (alreadyMigrated) {
    return { ids: out, migrated: false };
  }
  if (out.indexOf('mine_history_module') < 0 && out.indexOf('mine_history') >= 0) {
    const wlIdx: number = out.indexOf('mine_watch_later');
    if (wlIdx >= 0) {
      out.splice(wlIdx, 0, 'mine_history_module');
    } else {
      out.push('mine_history_module');
    }
    return { ids: out, migrated: true };
  }
  return { ids: out, migrated: false };
}

export function getMineModuleMeta(id: string): MineModuleMeta {
  for (let i = 0; i < MINE_MODULE_CATALOG.length; i++) {
    if (MINE_MODULE_CATALOG[i].id === id) {
      return MINE_MODULE_CATALOG[i];
    }
  }
  return MINE_MODULE_CATALOG[0];
}

export function mineModuleTitle(id: string): string {
  for (let i = 0; i < MINE_MODULE_CATALOG.length; i++) {
    if (MINE_MODULE_CATALOG[i].id === id) {
      return MINE_MODULE_CATALOG[i].title;
    }
  }
  return id;
}

export function mineModuleDesc(id: string): string {
  for (let i = 0; i < MINE_MODULE_CATALOG.length; i++) {
    if (MINE_MODULE_CATALOG[i].id === id) {
      return MINE_MODULE_CATALOG[i].desc;
    }
  }
  return '';
}

export function mineModuleSimpleGateId(id: string): string {
  for (let i = 0; i < MINE_MODULE_CATALOG.length; i++) {
    if (MINE_MODULE_CATALOG[i].id === id) {
      return MINE_MODULE_CATALOG[i].simpleGateId;
    }
  }
  return '';
}

export function simpleMineIdToModuleId(simpleId: string): string {
  if (simpleId === 'mine_history_module') {
    return MINE_MODULE_HISTORY;
  }
  if (simpleId === 'mine_watch_later') {
    return MINE_MODULE_WATCH_LATER;
  }
  if (simpleId === 'mine_favorites') {
    return MINE_MODULE_FAVORITES;
  }
  return '';
}

/** 将已启用模块按当前排序置顶，未启用模块按目录默认顺序排列在下方 */
export function orderedMineModuleIds(enabledIds: string[]): string[] {
  const out: string[] = [];
  for (let i = 0; i < enabledIds.length; i++) {
    const id: string = enabledIds[i];
    if (isMineModuleValid(id) && out.indexOf(id) < 0) {
      out.push(id);
    }
  }
  for (let i = 0; i < ALL_MINE_MODULES.length; i++) {
    const id: string = ALL_MINE_MODULES[i];
    if (out.indexOf(id) < 0) {
      out.push(id);
    }
  }
  return out;
}

export function toggleMineModule(current: string[], id: string, enable: boolean): string[] {
  const clean: string[] = normalizeMineModules(current);
  const next: string[] = clean.filter((x: string) => x !== id);
  if (enable && isMineModuleValid(id)) {
    next.push(id);
  }
  return next;
}

export function moveMineModule(current: string[], id: string, delta: number): string[] {
  const next: string[] = normalizeMineModules(current);
  const idx: number = next.indexOf(id);
  const target: number = idx + delta;
  if (idx < 0 || target < 0 || target >= next.length) {
    return next;
  }
  const tmp: string = next[idx];
  next[idx] = next[target];
  next[target] = tmp;
  return next;
}

/** 解析「我的」页当前真实展示的底部内容模块列表（叠加简洁模式门控） */
export function resolveVisibleMineModules(
  configured: string[],
  simpleMode: boolean,
  simpleMineVisibleIds: string[]
): string[] {
  const clean: string[] = normalizeMineModules(configured);
  if (!simpleMode) {
    return clean;
  }
  const out: string[] = [];
  for (let i = 0; i < clean.length; i++) {
    const id: string = clean[i];
    const gate: string = mineModuleSimpleGateId(id);
    if (gate !== '' && simpleMineVisibleIds.indexOf(gate) < 0) {
      continue;
    }
    out.push(id);
  }
  return out;
}

/**
 * 为历史记录卡片构造跨刷新稳定的纯媒体身份键：
 * - 不含数组下标、viewAtSec、封面 URL 或 progressSec，杜绝新看一个视频后其余 9 张卡片集体销毁重载闪烁；
 * - 同时作为 Hero 转场源节点 ID 后缀，确保进入播放页触发历史刷新后退场动画仍能精准命中原卡片。
 */
export function mineHistoryCardStableKey(item: VideoCardItem): string {
  if (item.isLive) {
    const rid: number = item.roomId > 0 ? Math.floor(item.roomId) : Math.floor(item.aid);
    return rid > 0 ? ('live_' + String(rid)) : ('live_' + item.id);
  }
  if (item.isBangumi === true) {
    const sid: number = item.seasonId !== undefined && item.seasonId > 0 ? Math.floor(item.seasonId) : 0;
    if (sid > 0) {
      return 'pgc_ss_' + String(sid);
    }
    const ep: number = item.epId !== undefined && item.epId > 0 ? Math.floor(item.epId) : 0;
    if (ep > 0) {
      return 'pgc_ep_' + String(ep);
    }
  }
  if (item.bvid !== '') {
    return 'v_' + item.bvid;
  }
  if (item.aid > 0) {
    return 'av_' + String(Math.floor(item.aid));
  }
  return item.id !== '' ? ('raw_' + item.id) : '';
}

export function mineHistoryProgressRatio(progressSec: number, duration: number): number {
  if (!Number.isFinite(duration) || duration <= 0 || !Number.isFinite(progressSec) || progressSec <= 0) {
    return 0;
  }
  return Math.min(1, Math.max(0.04, progressSec / duration));
}

export function mineHistoryLiveBadgeText(liveStatus: number | undefined, badgeText: string): string {
  if (liveStatus === 1) {
    return '直播中';
  }
  if (liveStatus === 2) {
    return '轮播中';
  }
  const trimmed: string = badgeText.trim();
  if (trimmed === '直播中' || trimmed === '轮播中' || trimmed === '未开播') {
    return trimmed;
  }
  return '未开播';
}

export function formatMineHistoryDurationBadge(
  progressSec: number,
  duration: number,
  badgeText: string,
  formatDuration: (sec: number) => string
): string {
  const safeDur: number = Number.isFinite(duration) && duration > 0 ? Math.floor(duration) : 0;
  const safeProg: number = Number.isFinite(progressSec) && progressSec > 0 ? Math.floor(progressSec) : 0;
  if (badgeText === '已看完' || (safeDur > 0 && safeProg >= Math.max(1, safeDur - 3))) {
    return '已看完';
  }
  if (safeDur > 0 && safeProg > 0) {
    return formatDuration(safeProg) + ' / ' + formatDuration(safeDur);
  }
  if (safeDur > 0) {
    return formatDuration(safeDur);
  }
  return '';
}

export function mineHistoryBangumiTag(isBangumi: boolean, badgeText: string, tname: string): string {
  if (!isBangumi) {
    return '';
  }
  const b: string = badgeText.trim();
  if (b !== '' && b !== '已看完') {
    return b;
  }
  const t: string = tname.trim();
  return t !== '' ? t : '番剧';
}

/** 仅当视频具备有效操作项（可稍后再看/连刷/复制或有 UP 主空间）时渲染「更多」按钮，避免纯 PGC 无作者条目弹出空菜单 */
export function mineHistoryCardHasMoreActions(isLive: boolean, bvid: string, ownerMid: number): boolean {
  return (!isLive && bvid !== '') || ownerMid > 0;
}
