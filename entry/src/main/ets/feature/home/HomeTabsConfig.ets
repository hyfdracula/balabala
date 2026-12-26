/**
 * 首页顶部频道标签（推荐 / 热门 / 番剧 / 排行 / 直播）自定义单一事实源与纯逻辑规则（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * 1. 「推荐（rcmd）」常驻必留，不可隐藏/移除，确保首页始终至少保留 1 个有效标签（数量范围严格限制在 1..5）；
 * 2. 其余 4 个频道（热门 / 番剧 / 排行 / 直播）支持自由开关增删；
 * 3. 全部已启用标签（含「推荐」）均支持自由调整左右顺序，与首页 Swiper 滑动切页和顶栏胶囊 1:1 进度联动保持唯一契约；
 * 4. 内置多端顶栏胶囊宽度与滚动/字号档位求解器，5 标签严格对齐既有几何像素，1..4 标签按比例收束并防单标签异常拉宽。
 */

export type HomeTabId = 'rcmd' | 'hot' | 'bangumi' | 'rank' | 'live';

export const HOME_TAB_RCMD: HomeTabId = 'rcmd';
export const HOME_TAB_HOT: HomeTabId = 'hot';
export const HOME_TAB_BANGUMI: HomeTabId = 'bangumi';
export const HOME_TAB_RANK: HomeTabId = 'rank';
export const HOME_TAB_LIVE: HomeTabId = 'live';

export const HOME_TABS_MIN_COUNT: number = 1;
export const HOME_TABS_MAX_COUNT: number = 5;

export const DEFAULT_HOME_TABS: HomeTabId[] = [
  HOME_TAB_RCMD,
  HOME_TAB_HOT,
  HOME_TAB_BANGUMI,
  HOME_TAB_RANK,
  HOME_TAB_LIVE
];

export const ALL_HOME_TABS: HomeTabId[] = [
  HOME_TAB_RCMD,
  HOME_TAB_HOT,
  HOME_TAB_BANGUMI,
  HOME_TAB_RANK,
  HOME_TAB_LIVE
];

export const DEFAULT_HOME_TABS_KEY: string = 'rcmd,hot,bangumi,rank,live';

export interface HomeTabMeta {
  id: HomeTabId;
  label: string;
  desc: string;
  pinned: boolean;
  hasSubBar: boolean;
}

export const HOME_TAB_CATALOG: HomeTabMeta[] = [
  {
    id: HOME_TAB_RCMD,
    label: '推荐',
    desc: '个性化推荐视频流（常驻必留，支持左右调序）',
    pinned: true,
    hasSubBar: false
  },
  {
    id: HOME_TAB_HOT,
    label: '热门',
    desc: '综合热门、每周必看与入站必刷',
    pinned: false,
    hasSubBar: true
  },
  {
    id: HOME_TAB_BANGUMI,
    label: '番剧',
    desc: '番剧、国创、纪录片、电影与电视剧',
    pinned: false,
    hasSubBar: true
  },
  {
    id: HOME_TAB_RANK,
    label: '排行',
    desc: '全站与各分区排行榜单',
    pinned: false,
    hasSubBar: true
  },
  {
    id: HOME_TAB_LIVE,
    label: '直播',
    desc: '推荐、关注与各分区直播间',
    pinned: false,
    hasSubBar: true
  }
];

function asHomeTabId(raw: string): HomeTabId | null {
  if (raw === HOME_TAB_RCMD) {
    return HOME_TAB_RCMD;
  }
  if (raw === HOME_TAB_HOT) {
    return HOME_TAB_HOT;
  }
  if (raw === HOME_TAB_BANGUMI) {
    return HOME_TAB_BANGUMI;
  }
  if (raw === HOME_TAB_RANK) {
    return HOME_TAB_RANK;
  }
  if (raw === HOME_TAB_LIVE) {
    return HOME_TAB_LIVE;
  }
  return null;
}

export function isHomeTabValid(raw: string): boolean {
  return asHomeTabId(raw.trim()) !== null;
}

export function isHomeTabPinned(id: string): boolean {
  return id.trim() === HOME_TAB_RCMD;
}

export function getHomeTabMeta(id: string): HomeTabMeta {
  const clean: string = id.trim();
  for (let i = 0; i < HOME_TAB_CATALOG.length; i++) {
    if (HOME_TAB_CATALOG[i].id === clean) {
      return HOME_TAB_CATALOG[i];
    }
  }
  return HOME_TAB_CATALOG[0];
}

export function homeTabLabel(id: string): string {
  return getHomeTabMeta(id).label;
}

export function homeTabDesc(id: string): string {
  return getHomeTabMeta(id).desc;
}

export function homeTabHasSubBar(id: string): boolean {
  const clean: string = id.trim();
  if (clean === '' || clean === HOME_TAB_RCMD) {
    return false;
  }
  return asHomeTabId(clean) !== null;
}

/**
 * 归一化首页顶部频道标签数组：
 * - 非数组（旧版升级尚未存此键或损坏值）回落默认 5 项顺序；
 * - 合法数组保留用户自定义先后顺序、自动去重并剔除非合法 ID；
 * - 强制保底「推荐（rcmd）」常驻存在，缺失时自动前置补回，严格满足 1 <= length <= 5。
 */
export function normalizeHomeTabs(raw: Object | null | undefined): HomeTabId[] {
  if (!Array.isArray(raw)) {
    return DEFAULT_HOME_TABS.slice();
  }
  const out: HomeTabId[] = [];
  for (let i = 0; i < raw.length; i++) {
    const cleaned: string = String(raw[i] ?? '').trim();
    const id: HomeTabId | null = asHomeTabId(cleaned);
    if (id !== null && out.indexOf(id) < 0 && out.length < HOME_TABS_MAX_COUNT) {
      out.push(id);
    }
  }
  if (out.indexOf(HOME_TAB_RCMD) < 0) {
    if (out.length >= HOME_TABS_MAX_COUNT) {
      out.pop();
    }
    out.unshift(HOME_TAB_RCMD);
  }
  return out;
}

export function serializeHomeTabs(raw: Object | null | undefined): string {
  return normalizeHomeTabs(raw).join(',');
}

export function parseHomeTabsKey(rawKey: string | null | undefined): HomeTabId[] {
  if (typeof rawKey !== 'string' || rawKey.trim() === '') {
    return DEFAULT_HOME_TABS.slice();
  }
  return normalizeHomeTabs(rawKey.split(','));
}

export function isDefaultHomeTabs(raw: Object | null | undefined): boolean {
  const norm: HomeTabId[] = normalizeHomeTabs(raw);
  if (norm.length !== DEFAULT_HOME_TABS.length) {
    return false;
  }
  for (let i = 0; i < DEFAULT_HOME_TABS.length; i++) {
    if (norm[i] !== DEFAULT_HOME_TABS[i]) {
      return false;
    }
  }
  return true;
}

export function isHomeTabEnabled(tabs: Object | null | undefined, id: string): boolean {
  const typed: HomeTabId | null = asHomeTabId(id.trim());
  if (typed === null) {
    return false;
  }
  return normalizeHomeTabs(tabs).indexOf(typed) >= 0;
}

/**
 * 开关单个首页频道标签：
 * - 「推荐（rcmd）」受常驻保护，禁止关闭；
 * - 关闭其余频道时从列表移除并保持剩余频道相对顺序；
 * - 开启已隐藏频道时追加至已启用末尾（去重且不超过 5 项）。
 */
export function toggleHomeTab(
  current: Object | null | undefined,
  id: string,
  enable: boolean
): HomeTabId[] {
  const norm: HomeTabId[] = normalizeHomeTabs(current);
  const typed: HomeTabId | null = asHomeTabId(id.trim());
  if (typed === null) {
    return norm;
  }
  if (typed === HOME_TAB_RCMD && !enable) {
    return norm;
  }
  const existingIdx: number = norm.indexOf(typed);
  if (enable) {
    if (existingIdx >= 0 || norm.length >= HOME_TABS_MAX_COUNT) {
      return norm;
    }
    return norm.concat([typed]);
  }
  if (existingIdx < 0 || norm.length <= HOME_TABS_MIN_COUNT) {
    return norm;
  }
  return norm.filter((x: HomeTabId) => x !== typed);
}

/**
 * 调整已启用频道标签的左右顺序：
 * - delta < 0 向左（列表上移一位），delta > 0 向右（列表下移一位）；
 * - 包括「推荐」在内的所有已启用标签均可自由调序；越界、未启用或未知 ID 时原样返回归一化副本。
 */
export function moveHomeTab(
  current: Object | null | undefined,
  id: string,
  delta: number
): HomeTabId[] {
  const next: HomeTabId[] = normalizeHomeTabs(current);
  const typed: HomeTabId | null = asHomeTabId(id.trim());
  if (typed === null || delta === 0 || !Number.isFinite(delta)) {
    return next;
  }
  const idx: number = next.indexOf(typed);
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

/** 将已启用标签按用户左右顺序排在上方，已隐藏标签按默认目录顺序排在下方，供自定义面板展示 */
export function orderedHomeTabIdsForEditor(enabledTabs: Object | null | undefined): HomeTabId[] {
  const norm: HomeTabId[] = normalizeHomeTabs(enabledTabs);
  const out: HomeTabId[] = norm.slice();
  for (let i = 0; i < ALL_HOME_TABS.length; i++) {
    const id: HomeTabId = ALL_HOME_TABS[i];
    if (out.indexOf(id) < 0) {
      out.push(id);
    }
  }
  return out;
}

/**
 * 解析当前生效频道（用于默认首页频道、运行态选中同步与外部跳页防漂移）：
 * - 若目标频道处于已启用集合内则保留；
 * - 若目标频道已隐藏或非法，则自动回落至「推荐（rcmd）」（常驻必留）。
 */
export function resolveEffectiveHomeTab(
  desiredTab: string | null | undefined,
  enabledTabs: Object | null | undefined
): HomeTabId {
  const norm: HomeTabId[] = normalizeHomeTabs(enabledTabs);
  const typed: HomeTabId | null = typeof desiredTab === 'string' ? asHomeTabId(desiredTab.trim()) : null;
  if (typed !== null && norm.indexOf(typed) >= 0) {
    return typed;
  }
  if (norm.indexOf(HOME_TAB_RCMD) >= 0) {
    return HOME_TAB_RCMD;
  }
  return norm[0];
}

export function summarizeHomeTabs(raw: Object | null | undefined): string {
  const norm: HomeTabId[] = normalizeHomeTabs(raw);
  if (isDefaultHomeTabs(norm)) {
    return '默认 5 项';
  }
  const labels: string[] = [];
  for (let i = 0; i < norm.length; i++) {
    labels.push(homeTabLabel(norm[i]));
  }
  return labels.join(' / ');
}

export function summarizeHomeTabsCompact(raw: Object | null | undefined): string {
  const norm: HomeTabId[] = normalizeHomeTabs(raw);
  if (isDefaultHomeTabs(norm)) {
    return '';
  }
  return '顶部 ' + String(norm.length) + ' 标签';
}

export interface HomeTopCapsuleLayoutInput {
  winWidthVp: number;
  pagePadVp: number;
  topBarWidth: string;
  btnSizeVp: number;
  btnGapVp: number;
  extraBtnCount: number;
  tabCount: number;
  mdBreakpointVp: number;
}

export interface HomeTopCapsuleLayout {
  capsuleWidthVp: number;
  scrollable: boolean;
  equalWidth: boolean;
  sizePreset: string;
}

function normalizeTopBarWidthMode(raw: string): string {
  if (raw === 'fill' || raw === 'compact' || raw === 'mini') {
    return raw;
  }
  return 'standard';
}

function desiredCapsuleWidthForCount(mode: string, tabCount: number): number {
  if (mode === 'compact') {
    if (tabCount <= 1) { return 60; }
    if (tabCount === 2) { return 98; }
    if (tabCount === 3) { return 136; }
    if (tabCount === 4) { return 174; }
    return 212;
  }
  if (mode === 'mini') {
    if (tabCount <= 1) { return 54; }
    if (tabCount === 2) { return 86; }
    if (tabCount === 3) { return 118; }
    if (tabCount === 4) { return 150; }
    return 182;
  }
  // standard
  if (tabCount <= 1) { return 64; }
  if (tabCount === 2) { return 110; }
  if (tabCount === 3) { return 156; }
  if (tabCount === 4) { return 202; }
  return 248;
}

/**
 * 求解首页顶栏左侧频道胶囊几何规格（ShellTopBar 与单测单一真相源）：
 * - 5 标签时与原版像素阈值完全一致（248 / 212 / 182 / fill<=680，scrollable < 182，降档 194 / 226）；
 * - 1..4 标签按标签数量等比收束宽度与滚动/降档阈值，防止精简为 1~2 项后胶囊被异常拉宽或误判为滚动/迷你态；
 * - 单标签（仅「推荐」）即使在「铺满」档位下也保持精致标题胶囊宽度（72vp），避免出现通栏超宽粉色长条。
 */
export function resolveHomeTopCapsuleLayout(input: HomeTopCapsuleLayoutInput): HomeTopCapsuleLayout {
  const safeWinW: number = Number.isFinite(input.winWidthVp) && input.winWidthVp > 100 ? input.winWidthVp : 390;
  const safePad: number = Number.isFinite(input.pagePadVp) && input.pagePadVp >= 0 ? input.pagePadVp : 14;
  const safeBtn: number = Number.isFinite(input.btnSizeVp) && input.btnSizeVp > 0 ? input.btnSizeVp : 40;
  const safeGap: number = Number.isFinite(input.btnGapVp) && input.btnGapVp >= 0 ? input.btnGapVp : 10;
  const extraBtns: number = Number.isFinite(input.extraBtnCount) && input.extraBtnCount > 0 ? Math.floor(input.extraBtnCount) : 0;
  const count: number = Math.max(
    HOME_TABS_MIN_COUNT,
    Math.min(HOME_TABS_MAX_COUNT, Number.isFinite(input.tabCount) ? Math.floor(input.tabCount) : HOME_TABS_MAX_COUNT)
  );
  const mode: string = normalizeTopBarWidthMode(input.topBarWidth);
  const mdBp: number = Number.isFinite(input.mdBreakpointVp) && input.mdBreakpointVp > 0 ? input.mdBreakpointVp : 840;

  const totalBtns: number = 1 + extraBtns;
  const rightReserve: number = totalBtns * safeBtn + totalBtns * safeGap;
  const minAvailFloor: number = count <= 1 ? 54 : (count === 2 ? 86 : (count === 3 ? 112 : 138));
  const avail: number = Math.max(minAvailFloor, Math.floor(safeWinW - safePad * 2 - rightReserve));

  let capsuleWidthVp: number;
  if (mode === 'fill') {
    if (count <= 1) {
      capsuleWidthVp = Math.min(avail, 72);
    } else if (safeWinW >= mdBp) {
      const wideCap: number = count === HOME_TABS_MAX_COUNT ? 680 : Math.min(680, count * 136);
      capsuleWidthVp = Math.min(avail, wideCap);
    } else {
      capsuleWidthVp = avail;
    }
  } else {
    const desired: number = desiredCapsuleWidthForCount(mode, count);
    capsuleWidthVp = Math.min(avail, desired);
  }

  const minNonScrollW: number = count <= 1 ? 0 : (count * 35 + 7);
  const scrollable: boolean = count > 1 && capsuleWidthVp < minNonScrollW;
  const equalWidth: boolean = !scrollable;

  let sizePreset: string = mode;
  if (extraBtns > 0) {
    const miniThreshold: number = count === HOME_TABS_MAX_COUNT ? 194 : Math.round(count * 38.8);
    const compactThreshold: number = count === HOME_TABS_MAX_COUNT ? 226 : Math.round(count * 45.2);
    if (capsuleWidthVp < miniThreshold) {
      sizePreset = 'mini';
    } else if (capsuleWidthVp < compactThreshold && mode !== 'mini') {
      sizePreset = 'compact';
    }
  }

  return {
    capsuleWidthVp: capsuleWidthVp,
    scrollable: scrollable,
    equalWidth: equalWidth,
    sizePreset: sizePreset
  };
}
