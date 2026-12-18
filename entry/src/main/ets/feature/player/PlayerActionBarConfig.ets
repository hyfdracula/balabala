/**
 * 视频详情页「三连互动横栏」自定义配置模型与多端自适应布局求解器（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * 1) 维护全部 6 项互动按钮单一事实源（点赞 / 投币 / 收藏 / 一键三连 / 转发 / 稍后再看），默认保持既有全量 6 项顺序（新旧体验并存）；
 * 2) 支持自由增减显示项（允许空数组完全隐藏）、调整先后顺序、4 档间距/双行大热区排版、独立「三连」键改长按防误触，以及 4 套场景预设；
 * 3) 根据容器实时宽度、可见按钮数量与紧凑分栏状态精确求解列间隔、外边距、单键最大宽、双行平衡回退与缩写阈值，
 *    确保关闭任意项后其余按钮依然居中均衡且拥有清晰的防误触不可点击间隔，兼容手机竖屏、系统小窗、折叠屏双栏、平板分栏与全屏工具箱。
 */

export type PlayerActionBarItemId = 'like' | 'coin' | 'fav' | 'triple' | 'share' | 'watch_later';
export type PlayerActionBarSpacingMode = 'compact' | 'standard' | 'relaxed' | 'grid';
export type PlayerActionBarPresetId = 'default' | 'anti_misclick' | 'classic_triple' | 'grid_large' | 'custom';

export const ACTION_BAR_LIKE: PlayerActionBarItemId = 'like';
export const ACTION_BAR_COIN: PlayerActionBarItemId = 'coin';
export const ACTION_BAR_FAV: PlayerActionBarItemId = 'fav';
export const ACTION_BAR_TRIPLE: PlayerActionBarItemId = 'triple';
export const ACTION_BAR_SHARE: PlayerActionBarItemId = 'share';
export const ACTION_BAR_WATCH_LATER: PlayerActionBarItemId = 'watch_later';

export const DEFAULT_PLAYER_ACTION_BAR_ITEMS: PlayerActionBarItemId[] = [
  ACTION_BAR_LIKE,
  ACTION_BAR_COIN,
  ACTION_BAR_FAV,
  ACTION_BAR_TRIPLE,
  ACTION_BAR_SHARE,
  ACTION_BAR_WATCH_LATER
];

export const ALL_PLAYER_ACTION_BAR_ITEMS: PlayerActionBarItemId[] = [
  ACTION_BAR_LIKE,
  ACTION_BAR_COIN,
  ACTION_BAR_FAV,
  ACTION_BAR_TRIPLE,
  ACTION_BAR_SHARE,
  ACTION_BAR_WATCH_LATER
];

export interface PlayerActionBarItemMeta {
  id: PlayerActionBarItemId;
  title: string;
  shortTitle: string;
  desc: string;
}

export const PLAYER_ACTION_BAR_CATALOG: PlayerActionBarItemMeta[] = [
  {
    id: ACTION_BAR_LIKE,
    title: '点赞',
    shortTitle: '点赞',
    desc: '轻点点赞，长按可一键三连（关闭独立三连键后仍可长按触发）'
  },
  {
    id: ACTION_BAR_COIN,
    title: '投币',
    shortTitle: '投币',
    desc: '轻点弹出 1/2 币选择面板，长按快捷投 1 币'
  },
  {
    id: ACTION_BAR_FAV,
    title: '收藏',
    shortTitle: '收藏',
    desc: '轻点快速收藏，长按自选收藏夹'
  },
  {
    id: ACTION_BAR_TRIPLE,
    title: '一键三连',
    shortTitle: '三连',
    desc: '独立三连按钮（易误触时可关闭，或在上方开启长按防误触）'
  },
  {
    id: ACTION_BAR_SHARE,
    title: '转发',
    shortTitle: '转发',
    desc: '转发与分享视频链接（隐藏后仍可在播放工具箱中分享）'
  },
  {
    id: ACTION_BAR_WATCH_LATER,
    title: '稍后再看',
    shortTitle: '稍后',
    desc: '将当前视频加入稍后再看待播队列'
  }
];

export interface PlayerActionBarConfig {
  /** 启用的互动按钮及顺序；允许空数组表示隐藏互动横栏 */
  items: PlayerActionBarItemId[];
  /** 布局间距与排版模式：compact（紧凑）| standard（标准）| relaxed（宽松）| grid（双行大热区） */
  spacing: PlayerActionBarSpacingMode;
  /** 独立「三连」按钮是否改为长按触发（默认 false 保持轻点即三连） */
  tripleLongPressOnly: boolean;
}

export interface PlayerActionBarPresetSpec {
  id: PlayerActionBarPresetId;
  title: string;
  desc: string;
  config: PlayerActionBarConfig;
}

export interface PlayerActionBarRow {
  rowIndex: number;
  ids: PlayerActionBarItemId[];
}

export interface PlayerActionBarLayoutPlan {
  rows: PlayerActionBarRow[];
  colGapVp: number;
  rowGapVp: number;
  outerPadHVp: number;
  outerPadVVp: number;
  itemPadHVp: number;
  itemPadVVp: number;
  iconSizeVp: number;
  labelFontVp: number;
  distinctTileBg: boolean;
  /** 少项（1~3 项）时的单键最大宽度（0 表示直接均分铺满） */
  itemMaxWidthVp: number;
  /** 明确单键宽（当容器很宽且触发 itemMaxWidthVp 限宽时 > 0，否则 0 表示使用 layoutWeight(1)） */
  fixedItemWidthVp: number;
  useShortLabels: boolean;
  estimatedItemWidthVp: number;
  autoWrapped: boolean;
}

export function defaultPlayerActionBarConfig(): PlayerActionBarConfig {
  return {
    items: DEFAULT_PLAYER_ACTION_BAR_ITEMS.slice(),
    spacing: 'standard',
    tripleLongPressOnly: false
  };
}

export function clonePlayerActionBarConfig(src: PlayerActionBarConfig): PlayerActionBarConfig {
  return {
    items: src.items.slice(),
    spacing: src.spacing,
    tripleLongPressOnly: src.tripleLongPressOnly
  };
}

export function isPlayerActionBarItemValid(raw: string): boolean {
  return raw === ACTION_BAR_LIKE ||
    raw === ACTION_BAR_COIN ||
    raw === ACTION_BAR_FAV ||
    raw === ACTION_BAR_TRIPLE ||
    raw === ACTION_BAR_SHARE ||
    raw === ACTION_BAR_WATCH_LATER;
}

function normalizeSpacingMode(raw: string | undefined): PlayerActionBarSpacingMode {
  if (raw === 'compact' || raw === 'relaxed' || raw === 'grid') {
    return raw;
  }
  return 'standard';
}

export function normalizePlayerActionBarItems(raw: Object | null | undefined): PlayerActionBarItemId[] {
  if (!Array.isArray(raw)) {
    return DEFAULT_PLAYER_ACTION_BAR_ITEMS.slice();
  }
  const out: PlayerActionBarItemId[] = [];
  for (let i = 0; i < raw.length; i++) {
    const id: string = String(raw[i] ?? '').trim();
    if (isPlayerActionBarItemValid(id)) {
      const typed: PlayerActionBarItemId = id as PlayerActionBarItemId;
      if (out.indexOf(typed) < 0) {
        out.push(typed);
      }
    }
  }
  return out;
}

export function normalizePlayerActionBarConfig(raw: Object | null | undefined): PlayerActionBarConfig {
  const def: PlayerActionBarConfig = defaultPlayerActionBarConfig();
  if (raw === undefined || raw === null || typeof raw !== 'object') {
    return def;
  }
  const obj: Record<string, Object> = raw as Record<string, Object>;
  const rawItems: Object | undefined = obj['items'];
  const rawSpacing: Object | undefined = obj['spacing'];
  const rawTripleLp: Object | undefined = obj['tripleLongPressOnly'];
  return {
    items: rawItems === undefined ? def.items : normalizePlayerActionBarItems(rawItems),
    spacing: normalizeSpacingMode(typeof rawSpacing === 'string' ? rawSpacing : undefined),
    tripleLongPressOnly: typeof rawTripleLp === 'boolean' ? rawTripleLp : def.tripleLongPressOnly
  };
}

export function playerActionBarConfigsEqual(a: PlayerActionBarConfig, b: PlayerActionBarConfig): boolean {
  if (a.spacing !== b.spacing || a.tripleLongPressOnly !== b.tripleLongPressOnly || a.items.length !== b.items.length) {
    return false;
  }
  for (let i = 0; i < a.items.length; i++) {
    if (a.items[i] !== b.items[i]) {
      return false;
    }
  }
  return true;
}

export function playerActionBarConfigSignature(cfg: PlayerActionBarConfig): string {
  const norm: PlayerActionBarConfig = normalizePlayerActionBarConfig(cfg);
  return norm.items.join(',') + '|' + norm.spacing + '|' + (norm.tripleLongPressOnly ? '1' : '0');
}

export function getPlayerActionBarItemMeta(id: PlayerActionBarItemId): PlayerActionBarItemMeta {
  for (let i = 0; i < PLAYER_ACTION_BAR_CATALOG.length; i++) {
    if (PLAYER_ACTION_BAR_CATALOG[i].id === id) {
      return PLAYER_ACTION_BAR_CATALOG[i];
    }
  }
  return PLAYER_ACTION_BAR_CATALOG[0];
}

export function playerActionBarItemTitle(id: PlayerActionBarItemId): string {
  return getPlayerActionBarItemMeta(id).title;
}

export function playerActionBarItemDesc(id: PlayerActionBarItemId): string {
  return getPlayerActionBarItemMeta(id).desc;
}

export function playerActionBarSpacingLabel(mode: PlayerActionBarSpacingMode): string {
  if (mode === 'compact') {
    return '紧凑';
  }
  if (mode === 'relaxed') {
    return '宽松';
  }
  if (mode === 'grid') {
    return '双行大热区';
  }
  return '标准';
}

export function playerActionBarSpacingDesc(mode: PlayerActionBarSpacingMode): string {
  if (mode === 'compact') {
    return '保留贴近原版的紧凑单行排布，适合习惯高密度浏览的小屏场景';
  }
  if (mode === 'relaxed') {
    return '拉大按钮间距并增加独立柔和底框，相邻按键间保留清晰防误触留白';
  }
  if (mode === 'grid') {
    return '5~6 项自动 3+2 / 3+3 分两行大热区排布，1~4 项保持宽松大按钮，大幅减少误触';
  }
  return '默认均衡留白，兼顾完整功能入口与舒适点击范围';
}

/** 已启用项按自定义顺序置顶，未启用项按默认目录顺序跟在下方 */
export function orderedPlayerActionBarItemIds(enabledIds: PlayerActionBarItemId[]): PlayerActionBarItemId[] {
  const clean: PlayerActionBarItemId[] = normalizePlayerActionBarItems(enabledIds);
  const out: PlayerActionBarItemId[] = [];
  for (let i = 0; i < clean.length; i++) {
    out.push(clean[i]);
  }
  for (let i = 0; i < ALL_PLAYER_ACTION_BAR_ITEMS.length; i++) {
    const id: PlayerActionBarItemId = ALL_PLAYER_ACTION_BAR_ITEMS[i];
    if (out.indexOf(id) < 0) {
      out.push(id);
    }
  }
  return out;
}

export function togglePlayerActionBarItem(
  current: PlayerActionBarItemId[],
  id: PlayerActionBarItemId,
  enable: boolean
): PlayerActionBarItemId[] {
  const clean: PlayerActionBarItemId[] = normalizePlayerActionBarItems(current);
  const next: PlayerActionBarItemId[] = clean.filter((x: PlayerActionBarItemId) => x !== id);
  if (enable && isPlayerActionBarItemValid(id)) {
    next.push(id);
  }
  return next;
}

export function isPlayerActionBarTripleHidden(cfg: PlayerActionBarConfig): boolean {
  const norm: PlayerActionBarConfig = normalizePlayerActionBarConfig(cfg);
  return norm.items.indexOf(ACTION_BAR_TRIPLE) < 0;
}

/**
 * 专门切换独立「一键三连」按钮的隐藏/显示状态：
 * - hide=true 时仅移除独立三连按钮，完整保留其余按钮（如点赞/投币/收藏/转发/稍后再看）与原顺序；
 * - hide=false 时智能插回原版语义槽位（紧跟「收藏」之后，依次回退至「投币」后、「点赞」后、「转发」前或末尾），
 *   避免反复开关把三连错位甩到列表末尾。
 */
export function setPlayerActionBarTripleHidden(
  current: PlayerActionBarItemId[],
  hide: boolean
): PlayerActionBarItemId[] {
  const clean: PlayerActionBarItemId[] = normalizePlayerActionBarItems(current);
  if (hide) {
    return clean.filter((x: PlayerActionBarItemId) => x !== ACTION_BAR_TRIPLE);
  }
  if (clean.indexOf(ACTION_BAR_TRIPLE) >= 0) {
    return clean;
  }
  const next: PlayerActionBarItemId[] = clean.slice();
  const favIdx: number = next.indexOf(ACTION_BAR_FAV);
  if (favIdx >= 0) {
    next.splice(favIdx + 1, 0, ACTION_BAR_TRIPLE);
    return next;
  }
  const coinIdx: number = next.indexOf(ACTION_BAR_COIN);
  if (coinIdx >= 0) {
    next.splice(coinIdx + 1, 0, ACTION_BAR_TRIPLE);
    return next;
  }
  const likeIdx: number = next.indexOf(ACTION_BAR_LIKE);
  if (likeIdx >= 0) {
    next.splice(likeIdx + 1, 0, ACTION_BAR_TRIPLE);
    return next;
  }
  const shareIdx: number = next.indexOf(ACTION_BAR_SHARE);
  if (shareIdx >= 0) {
    next.splice(shareIdx, 0, ACTION_BAR_TRIPLE);
    return next;
  }
  next.push(ACTION_BAR_TRIPLE);
  return next;
}

export function movePlayerActionBarItem(
  current: PlayerActionBarItemId[],
  id: PlayerActionBarItemId,
  delta: number
): PlayerActionBarItemId[] {
  const next: PlayerActionBarItemId[] = normalizePlayerActionBarItems(current);
  const idx: number = next.indexOf(id);
  const target: number = idx + delta;
  if (idx < 0 || target < 0 || target >= next.length) {
    return next;
  }
  const tmp: PlayerActionBarItemId = next[idx];
  next[idx] = next[target];
  next[target] = tmp;
  return next;
}

export function buildPlayerActionBarPreset(id: PlayerActionBarPresetId): PlayerActionBarPresetSpec {
  if (id === 'anti_misclick') {
    return {
      id: 'anti_misclick',
      title: '防误触精简',
      desc: '点赞/投币/收藏/转发 4 项宽松排布，收起独立三连',
      config: {
        items: [ACTION_BAR_LIKE, ACTION_BAR_COIN, ACTION_BAR_FAV, ACTION_BAR_SHARE],
        spacing: 'relaxed',
        tripleLongPressOnly: true
      }
    };
  }
  if (id === 'classic_triple') {
    return {
      id: 'classic_triple',
      title: '纯三连经典',
      desc: '仅保留点赞、投币、收藏核心三键，超宽热区与宽裕留白',
      config: {
        items: [ACTION_BAR_LIKE, ACTION_BAR_COIN, ACTION_BAR_FAV],
        spacing: 'relaxed',
        tripleLongPressOnly: true
      }
    };
  }
  if (id === 'grid_large') {
    return {
      id: 'grid_large',
      title: '双行大热区',
      desc: '6 项自动 3+3 双行大热区排布，三连键改长按防误触',
      config: {
        items: DEFAULT_PLAYER_ACTION_BAR_ITEMS.slice(),
        spacing: 'grid',
        tripleLongPressOnly: true
      }
    };
  }
  return {
    id: 'default',
    title: '默认全部',
    desc: '保留原版全部 6 项按钮顺序与轻点交互，使用标准均衡间距',
    config: defaultPlayerActionBarConfig()
  };
}

export function detectPlayerActionBarPreset(cfg: PlayerActionBarConfig): PlayerActionBarPresetId {
  const norm: PlayerActionBarConfig = normalizePlayerActionBarConfig(cfg);
  const ids: PlayerActionBarPresetId[] = ['default', 'anti_misclick', 'classic_triple', 'grid_large'];
  for (let i = 0; i < ids.length; i++) {
    const spec: PlayerActionBarPresetSpec = buildPlayerActionBarPreset(ids[i]);
    if (playerActionBarConfigsEqual(norm, spec.config)) {
      return ids[i];
    }
  }
  return 'custom';
}

export function playerActionBarSummaryText(cfg: PlayerActionBarConfig): string {
  const norm: PlayerActionBarConfig = normalizePlayerActionBarConfig(cfg);
  if (norm.items.length === 0) {
    return '已隐藏全部';
  }
  const preset: PlayerActionBarPresetId = detectPlayerActionBarPreset(norm);
  if (preset === 'default') {
    return '默认 6 项 · 标准';
  }
  if (preset === 'anti_misclick') {
    return '防误触精简 · 4 项';
  }
  if (preset === 'classic_triple') {
    return '纯三连 · 3 项宽松';
  }
  if (preset === 'grid_large') {
    return '双行大热区 · 6 项';
  }
  const tripleHidden: boolean = norm.items.indexOf(ACTION_BAR_TRIPLE) < 0;
  if (tripleHidden) {
    if (norm.spacing === 'standard') {
      return norm.items.length + ' 项 · 已隐藏三连';
    }
    return norm.items.length + ' 项 · ' + playerActionBarSpacingLabel(norm.spacing) + ' · 无三连';
  }
  const suffix: string = norm.tripleLongPressOnly ? ' · 三连长按' : '';
  return norm.items.length + ' 项 · ' + playerActionBarSpacingLabel(norm.spacing) + suffix;
}

/**
 * 计算互动栏在当前容器宽度与设备形态下的布局方案：
 * - 关闭部分按钮剩 1~3 项时自动限制单键最大宽度并居中匀布，避免单键拉成超宽长条；
 * - 宽松 / 双行模式启用独立按键底卡描边与清晰不可点击缝隙；
 * - 系统小窗、折叠屏双栏、窄分栏等窄容器下，若单行单键宽跌破安全热区阈值自动平衡折行（3+2 / 3+3），杜绝挤压误触。
 */
export function resolvePlayerActionBarLayout(
  cfg: PlayerActionBarConfig,
  availableWidthVp: number,
  isCompactSplit: boolean
): PlayerActionBarLayoutPlan {
  const norm: PlayerActionBarConfig = normalizePlayerActionBarConfig(cfg);
  const items: PlayerActionBarItemId[] = norm.items;
  const count: number = items.length;
  if (count === 0) {
    return {
      rows: [],
      colGapVp: 0,
      rowGapVp: 0,
      outerPadHVp: 0,
      outerPadVVp: 0,
      itemPadHVp: 0,
      itemPadVVp: 0,
      iconSizeVp: 21,
      labelFontVp: 11,
      distinctTileBg: false,
      itemMaxWidthVp: 0,
      fixedItemWidthVp: 0,
      useShortLabels: false,
      estimatedItemWidthVp: 0,
      autoWrapped: false
    };
  }

  const safeW: number = Number.isFinite(availableWidthVp) && availableWidthVp > 120
    ? availableWidthVp
    : (isCompactSplit ? 316 : 358);
  const spacing: PlayerActionBarSpacingMode = norm.spacing;
  const narrowContainer: boolean = isCompactSplit || safeW < 330;

  let useTwoRows: boolean = false;
  let autoWrapped: boolean = false;
  if (count >= 5) {
    if (spacing === 'grid') {
      useTwoRows = true;
    } else if (spacing === 'relaxed') {
      const probeGap: number = narrowContainer ? 6 : 8;
      const probeSingleW: number = (safeW - 16 - probeGap * (count - 1)) / count;
      if (probeSingleW < 48) {
        useTwoRows = true;
        autoWrapped = true;
      }
    } else if (spacing === 'standard' && count === 6 && safeW < 280) {
      useTwoRows = true;
      autoWrapped = true;
    }
  }

  const rows: PlayerActionBarRow[] = [];
  if (useTwoRows) {
    const firstRowCount: number = Math.ceil(count / 2); // 5 -> 3+2, 6 -> 3+3
    rows.push({ rowIndex: 0, ids: items.slice(0, firstRowCount) });
    rows.push({ rowIndex: 1, ids: items.slice(firstRowCount) });
  } else {
    rows.push({ rowIndex: 0, ids: items.slice() });
  }

  const maxRowCols: number = rows[0].ids.length;
  let colGapVp: number;
  let rowGapVp: number = useTwoRows ? 8 : 0;
  let outerPadHVp: number;
  let outerPadVVp: number;
  let itemPadHVp: number;
  let itemPadVVp: number;
  let distinctTileBg: boolean;

  if (spacing === 'compact') {
    colGapVp = (narrowContainer && maxRowCols >= 5) ? 0 : 2;
    outerPadHVp = 2;
    outerPadVVp = 4;
    itemPadHVp = 2;
    itemPadVVp = 7;
    distinctTileBg = false;
  } else if (spacing === 'grid') {
    colGapVp = maxRowCols <= 2 ? 16 : 10;
    rowGapVp = useTwoRows ? 8 : 0;
    outerPadHVp = 10;
    outerPadVVp = 8;
    itemPadHVp = 4;
    itemPadVVp = 10;
    distinctTileBg = true;
  } else if (spacing === 'relaxed') {
    if (maxRowCols <= 2) {
      colGapVp = 18;
    } else if (maxRowCols === 3) {
      colGapVp = 12;
    } else if (maxRowCols === 4) {
      colGapVp = 10;
    } else {
      colGapVp = narrowContainer ? 6 : 8;
    }
    outerPadHVp = maxRowCols <= 3 ? 12 : 8;
    outerPadVVp = 6;
    itemPadHVp = 3;
    itemPadVVp = 9;
    distinctTileBg = true;
  } else {
    // standard
    if (maxRowCols <= 3) {
      colGapVp = 10;
    } else if (maxRowCols === 4) {
      colGapVp = 8;
    } else {
      colGapVp = narrowContainer ? 2 : 4;
    }
    outerPadHVp = maxRowCols <= 3 ? 10 : (narrowContainer ? 4 : 6);
    outerPadVVp = 4;
    itemPadHVp = 2;
    itemPadVVp = 8;
    distinctTileBg = false;
  }

  const innerW: number = Math.max(120, safeW - outerPadHVp * 2);
  const rawSlotW: number = (innerW - colGapVp * Math.max(0, maxRowCols - 1)) / Math.max(1, maxRowCols);

  let itemMaxWidthVp: number = 0;
  if (!useTwoRows) {
    if (maxRowCols === 1) {
      itemMaxWidthVp = 152;
    } else if (maxRowCols === 2) {
      itemMaxWidthVp = 144;
    } else if (maxRowCols === 3) {
      itemMaxWidthVp = 128;
    }
  }

  const fixedItemWidthVp: number = (itemMaxWidthVp > 0 && rawSlotW > itemMaxWidthVp)
    ? itemMaxWidthVp
    : 0;
  const estimatedItemWidthVp: number = Math.round(
    (fixedItemWidthVp > 0 ? fixedItemWidthVp : rawSlotW) * 10
  ) / 10;

  const tightSlot: boolean = estimatedItemWidthVp < 56;
  const iconSizeVp: number = (isCompactSplit && tightSlot) || estimatedItemWidthVp < 52
    ? 19
    : ((spacing === 'grid' || spacing === 'relaxed') && estimatedItemWidthVp >= 66 ? 22 : 21);
  const labelFontVp: number = (isCompactSplit && tightSlot) || estimatedItemWidthVp < 52 ? 10 : 11;
  const useShortLabels: boolean = isCompactSplit
    ? estimatedItemWidthVp < 58
    : estimatedItemWidthVp < 53;

  return {
    rows: rows,
    colGapVp: colGapVp,
    rowGapVp: rowGapVp,
    outerPadHVp: outerPadHVp,
    outerPadVVp: outerPadVVp,
    itemPadHVp: itemPadHVp,
    itemPadVVp: itemPadVVp,
    iconSizeVp: iconSizeVp,
    labelFontVp: labelFontVp,
    distinctTileBg: distinctTileBg,
    itemMaxWidthVp: itemMaxWidthVp,
    fixedItemWidthVp: fixedItemWidthVp,
    useShortLabels: useShortLabels,
    estimatedItemWidthVp: estimatedItemWidthVp,
    autoWrapped: autoWrapped
  };
}
