/**
 * 「我的」页顶部快捷入口（Bento 按钮区）单一事实源与纯逻辑规则（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * 1) 维护全部可选快捷功能目录（默认保持 4 项：历史记录 / 离线缓存 / AI 总结 / 视频笔记，严格遵循新旧体验并存）；
 * 2) 支持用户自由增删（如添加「我的收藏」「稍后再看」「追番影视」「消息中心」「我的关注」）与调整先后顺序；
 * 3) 提供多端自适应平衡分行算法（手机 2 列；平板/折叠屏展开态 1..4 项单行、5..6 项 3 列、7..8 项 4 列、9 项 3x3，杜绝挤压或孤立超宽卡片）；
 * 4) 统一简洁模式叠加门控与双向放行规则，以及快捷卡片角标计数与「+」后缀格式化纯逻辑。
 */

export const MINE_SHORTCUT_HISTORY: string = 'history';
export const MINE_SHORTCUT_OFFLINE: string = 'offline';
export const MINE_SHORTCUT_AI: string = 'ai_summary';
export const MINE_SHORTCUT_NOTES: string = 'notes';
export const MINE_SHORTCUT_FAVORITES: string = 'favorites';
export const MINE_SHORTCUT_WATCH_LATER: string = 'watch_later';
export const MINE_SHORTCUT_BANGUMI: string = 'bangumi';
export const MINE_SHORTCUT_MESSAGES: string = 'messages';
export const MINE_SHORTCUT_FOLLOWING: string = 'following';

export const DEFAULT_MINE_SHORTCUTS: string[] = [
  MINE_SHORTCUT_HISTORY,
  MINE_SHORTCUT_OFFLINE,
  MINE_SHORTCUT_AI,
  MINE_SHORTCUT_NOTES
];

export const ALL_MINE_SHORTCUTS: string[] = [
  MINE_SHORTCUT_HISTORY,
  MINE_SHORTCUT_OFFLINE,
  MINE_SHORTCUT_AI,
  MINE_SHORTCUT_NOTES,
  MINE_SHORTCUT_FAVORITES,
  MINE_SHORTCUT_WATCH_LATER,
  MINE_SHORTCUT_BANGUMI,
  MINE_SHORTCUT_MESSAGES,
  MINE_SHORTCUT_FOLLOWING
];

export interface MineShortcutMeta {
  id: string;
  title: string;
  desc: string;
  simpleGateId: string;
  unit: string;
  showCount: boolean;
}

export const MINE_SHORTCUT_CATALOG: MineShortcutMeta[] = [
  {
    id: MINE_SHORTCUT_HISTORY,
    title: '历史记录',
    desc: '观看视频与直播历史，支持断点续播',
    simpleGateId: 'mine_history',
    unit: '',
    showCount: false
  },
  {
    id: MINE_SHORTCUT_OFFLINE,
    title: '离线缓存',
    desc: '本机已缓存视频与离线播放管理',
    simpleGateId: 'mine_offline',
    unit: '个',
    showCount: true
  },
  {
    id: MINE_SHORTCUT_AI,
    title: 'AI 总结',
    desc: '已保存的视频 AI 总结库',
    simpleGateId: 'mine_ai',
    unit: '篇',
    showCount: true
  },
  {
    id: MINE_SHORTCUT_NOTES,
    title: '视频笔记',
    desc: '本地视频时间戳笔记库',
    simpleGateId: 'mine_notes',
    unit: '条',
    showCount: true
  },
  {
    id: MINE_SHORTCUT_FAVORITES,
    title: '我的收藏',
    desc: '直达全部收藏夹与已收藏视频',
    simpleGateId: '',
    unit: '个',
    showCount: true
  },
  {
    id: MINE_SHORTCUT_WATCH_LATER,
    title: '稍后再看',
    desc: '直达稍后再看待播队列与全部连播',
    simpleGateId: '',
    unit: '个',
    showCount: true
  },
  {
    id: MINE_SHORTCUT_BANGUMI,
    title: '追番影视',
    desc: '直达我的追番、国创与追剧列表',
    simpleGateId: '',
    unit: '部',
    showCount: true
  },
  {
    id: MINE_SHORTCUT_MESSAGES,
    title: '消息中心',
    desc: '回复、私信、@ 与获赞通知',
    simpleGateId: '',
    unit: '条',
    showCount: true
  },
  {
    id: MINE_SHORTCUT_FOLLOWING,
    title: '我的关注',
    desc: '查看已关注 UP 主与分组列表',
    simpleGateId: '',
    unit: '人',
    showCount: true
  }
];

export interface MineShortcutRowSpec {
  rowIndex: number;
  ids: string[];
}

export interface MineShortcutCountDisplay {
  showCount: boolean;
  count: number;
  plusSign: boolean;
  unitText: string;
}

export function normalizeMineShortcutId(raw: string): string {
  const clean: string = raw.trim();
  if (clean === 'mine_history') {
    return MINE_SHORTCUT_HISTORY;
  }
  if (clean === 'mine_offline') {
    return MINE_SHORTCUT_OFFLINE;
  }
  if (clean === 'mine_ai') {
    return MINE_SHORTCUT_AI;
  }
  if (clean === 'mine_notes') {
    return MINE_SHORTCUT_NOTES;
  }
  if (clean === 'mine_favorites' || clean === 'fav') {
    return MINE_SHORTCUT_FAVORITES;
  }
  if (clean === 'mine_watch_later') {
    return MINE_SHORTCUT_WATCH_LATER;
  }
  if (clean === 'mine_bangumi') {
    return MINE_SHORTCUT_BANGUMI;
  }
  if (clean === 'mine_message' || clean === 'mine_messages' || clean === 'message') {
    return MINE_SHORTCUT_MESSAGES;
  }
  if (clean === 'mine_following') {
    return MINE_SHORTCUT_FOLLOWING;
  }
  return clean;
}

export function isMineShortcutValid(id: string): boolean {
  return ALL_MINE_SHORTCUTS.indexOf(id) >= 0;
}

/**
 * 归一化用户保存的快捷入口列表：
 * - 非数组（如老版本升级尚未存此键）回落默认 4 项；
 * - 合法数组保留用户自定义顺序、自动去重并剔除非法项，允许空数组（用户手动关闭全部快捷按钮）。
 */
export function normalizeMineShortcuts(raw: Object | null | undefined): string[] {
  if (!Array.isArray(raw)) {
    return DEFAULT_MINE_SHORTCUTS.slice();
  }
  const out: string[] = [];
  for (let i = 0; i < raw.length; i++) {
    const id: string = normalizeMineShortcutId(String(raw[i] ?? ''));
    if (id !== '' && isMineShortcutValid(id) && out.indexOf(id) < 0) {
      out.push(id);
    }
  }
  return out;
}

export function getMineShortcutMeta(id: string): MineShortcutMeta {
  for (let i = 0; i < MINE_SHORTCUT_CATALOG.length; i++) {
    if (MINE_SHORTCUT_CATALOG[i].id === id) {
      return MINE_SHORTCUT_CATALOG[i];
    }
  }
  return MINE_SHORTCUT_CATALOG[0];
}

export function mineShortcutTitle(id: string): string {
  return getMineShortcutMeta(id).title;
}

export function mineShortcutDesc(id: string): string {
  return getMineShortcutMeta(id).desc;
}

export function mineShortcutSimpleGateId(id: string): string {
  return getMineShortcutMeta(id).simpleGateId;
}

export function mineShortcutShowCount(id: string): boolean {
  return getMineShortcutMeta(id).showCount;
}

export function simpleMineIdToShortcutId(simpleId: string): string {
  if (simpleId === 'mine_history') {
    return MINE_SHORTCUT_HISTORY;
  }
  if (simpleId === 'mine_offline') {
    return MINE_SHORTCUT_OFFLINE;
  }
  if (simpleId === 'mine_ai') {
    return MINE_SHORTCUT_AI;
  }
  if (simpleId === 'mine_notes') {
    return MINE_SHORTCUT_NOTES;
  }
  return '';
}

/** 将已启用项按当前排序置顶，未启用项按目录默认顺序跟在下方，供设置页与自定义抽屉使用 */
export function orderedMineShortcutIds(enabledIds: string[]): string[] {
  const out: string[] = [];
  for (let i = 0; i < enabledIds.length; i++) {
    const id: string = enabledIds[i];
    if (isMineShortcutValid(id) && out.indexOf(id) < 0) {
      out.push(id);
    }
  }
  for (let i = 0; i < ALL_MINE_SHORTCUTS.length; i++) {
    const id: string = ALL_MINE_SHORTCUTS[i];
    if (out.indexOf(id) < 0) {
      out.push(id);
    }
  }
  return out;
}

export function toggleMineShortcut(current: string[], id: string, enable: boolean): string[] {
  const clean: string[] = normalizeMineShortcuts(current);
  const next: string[] = clean.filter((x: string) => x !== id);
  if (enable && isMineShortcutValid(id)) {
    next.push(id);
  }
  return next;
}

export function moveMineShortcut(current: string[], id: string, delta: number): string[] {
  const next: string[] = normalizeMineShortcuts(current);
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

/** 解析当前在「我的」页真实展示的快捷入口顺序（叠加简洁模式门控） */
export function resolveVisibleMineShortcuts(
  configured: string[],
  simpleMode: boolean,
  simpleMineVisibleIds: string[]
): string[] {
  const clean: string[] = normalizeMineShortcuts(configured);
  if (!simpleMode) {
    return clean;
  }
  const out: string[] = [];
  for (let i = 0; i < clean.length; i++) {
    const id: string = clean[i];
    const gate: string = mineShortcutSimpleGateId(id);
    if (gate !== '' && simpleMineVisibleIds.indexOf(gate) < 0) {
      continue;
    }
    out.push(id);
  }
  return out;
}

/**
 * 多端平衡分行算法：
 * - 窄屏（< 600vp）：每行 2 个；
 * - 宽屏（>= 600vp，折叠屏展开态 / 平板 / 2in1）：
 *   1..4 项单行展示；5..6 项与 9 项采用 3 列平衡排布（3+2 / 3+3 / 3+3+3）；7..8 项采用 4 列（4+3 / 4+4）。
 */
export function resolveMineShortcutColumns(totalCount: number, isWide: boolean): number {
  if (!isWide) {
    return 2;
  }
  if (totalCount <= 4) {
    return Math.max(1, totalCount);
  }
  if (totalCount <= 6 || totalCount === 9) {
    return 3;
  }
  return 4;
}

export function chunkMineShortcutRows(ids: string[], isWide: boolean): MineShortcutRowSpec[] {
  if (ids.length === 0) {
    return [];
  }
  const cols: number = resolveMineShortcutColumns(ids.length, isWide);
  const rows: MineShortcutRowSpec[] = [];
  let rowIndex: number = 0;
  for (let i = 0; i < ids.length; i += cols) {
    rows.push({
      rowIndex: rowIndex,
      ids: ids.slice(i, i + cols)
    });
    rowIndex++;
  }
  return rows;
}

/** 计算收藏夹总条目数（安全过滤负数或非有限值） */
export function sumFavoriteMediaCounts(mediaCounts: number[]): number {
  let total: number = 0;
  for (let i = 0; i < mediaCounts.length; i++) {
    const n: number = mediaCounts[i];
    if (Number.isFinite(n) && n > 0) {
      total += Math.floor(n);
    }
  }
  return total;
}

/**
 * 构造快捷按钮计数展示规格：
 * - 历史记录（游标分页接口无真实总数）按元数据 showCount = false 显式隐藏条数，杜绝泄露首屏分页上限（如 12+ 条）；
 * - 其余具备真实总数的入口保持独立纯整数 Text，满足 NumericTextTransition 规范。
 */
export function formatMineShortcutCountDisplay(
  id: string,
  rawCount: number,
  hasMore: boolean = false
): MineShortcutCountDisplay {
  const meta: MineShortcutMeta = getMineShortcutMeta(id);
  if (!meta.showCount) {
    return {
      showCount: false,
      count: 0,
      plusSign: false,
      unitText: ''
    };
  }
  const safe: number = Number.isFinite(rawCount) && rawCount > 0 ? Math.floor(rawCount) : 0;
  if (id === MINE_SHORTCUT_MESSAGES) {
    return {
      showCount: true,
      count: safe,
      plusSign: false,
      unitText: safe > 0 ? '未读' : '条'
    };
  }
  return {
    showCount: true,
    count: safe,
    plusSign: hasMore && safe > 0,
    unitText: meta.unit
  };
}
