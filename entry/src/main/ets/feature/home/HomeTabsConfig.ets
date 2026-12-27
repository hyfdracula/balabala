/**
 * 首页顶部频道标签自定义单一事实源与纯逻辑规则（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * 1. 「推荐（rcmd）」常驻必留，不可隐藏/移除，确保首页始终至少保留 1 个有效标签（数量范围支持 1..12 项）；
 * 2. 内置基础频道涵盖 6 项（推荐 / 热门 / 番剧 / 排行 / 直播 / 分区），默认保留原有 5 项顺序（推荐 / 热门 / 番剧 / 排行 / 直播）以 100% 兼容老用户习惯；
 * 3. 支持按 B 站官方新版分区目录自由增删 31 个官方内容分区（zone_<tid>）与 5 个官方影视番剧频道（pgc_<seasonType>），全部已启用标签均支持自由调整左右顺序；
 * 4. 内置多端顶栏胶囊宽度与滚动/字号档位求解器：1..5 个双字基础标签与原版像素阈值严格一致，超过 5 项或含长标签（如「科技数码」「人工智能」）时自动切换为可横滑自然宽胶囊，避免挤压截断。
 */

export type HomeTabId = string;
export type HomeTabCategory = 'core' | 'zone_feed' | 'pgc_feed';

export const HOME_TAB_RCMD: HomeTabId = 'rcmd';
export const HOME_TAB_HOT: HomeTabId = 'hot';
export const HOME_TAB_BANGUMI: HomeTabId = 'bangumi';
export const HOME_TAB_RANK: HomeTabId = 'rank';
export const HOME_TAB_LIVE: HomeTabId = 'live';
export const HOME_TAB_ZONE: HomeTabId = 'zone';

export const HOME_TABS_MIN_COUNT: number = 1;
export const HOME_TABS_MAX_COUNT: number = 12;

export const DEFAULT_HOME_TABS: HomeTabId[] = [
  HOME_TAB_RCMD,
  HOME_TAB_HOT,
  HOME_TAB_BANGUMI,
  HOME_TAB_RANK,
  HOME_TAB_LIVE
];

export const CORE_HOME_TABS: HomeTabId[] = [
  HOME_TAB_RCMD,
  HOME_TAB_HOT,
  HOME_TAB_BANGUMI,
  HOME_TAB_RANK,
  HOME_TAB_LIVE,
  HOME_TAB_ZONE
];

export const DEFAULT_HOME_TABS_KEY: string = 'rcmd,hot,bangumi,rank,live';

export interface HomeTabMeta {
  id: HomeTabId;
  label: string;
  desc: string;
  pinned: boolean;
  hasSubBar: boolean;
  category: HomeTabCategory;
  regionTid: number;
  seasonType: number;
}

export interface OfficialZoneEntry {
  tid: number;
  id: HomeTabId;
  label: string;
  desc: string;
}

export interface OfficialPgcEntry {
  seasonType: number;
  id: HomeTabId;
  label: string;
  desc: string;
}

export function makeZoneTabId(tid: number): HomeTabId {
  return 'zone_' + String(Math.floor(tid));
}

export function makePgcTabId(seasonType: number): HomeTabId {
  return 'pgc_' + String(Math.floor(seasonType));
}

/**
 * B 站官方新版主分区目录（31 个 v2 from_region 官方分区，对应 `/x/web-interface/region/feed/rcmd`）：
 * 排列顺序兼顾高频常用分区与官方分区页结构。
 */
export const OFFICIAL_ZONE_CATALOG: OfficialZoneEntry[] = [
  { tid: 1005, id: 'zone_1005', label: '动画', desc: '同人动画、模玩周边、特摄与动漫杂谈' },
  { tid: 1008, id: 'zone_1008', label: '游戏', desc: '单机、网游、手游、电竞与独立游戏' },
  { tid: 1012, id: 'zone_1012', label: '科技数码', desc: '数码评测、电脑装机、软件与极客 DIY' },
  { tid: 1010, id: 'zone_1010', label: '知识', desc: '科学科普、人文历史、社科财经与学习' },
  { tid: 1011, id: 'zone_1011', label: '人工智能', desc: 'AI 工具教程、大模型动态与前沿杂谈' },
  { tid: 1003, id: 'zone_1003', label: '音乐', desc: '原创音乐、翻唱演奏、现场与 MV' },
  { tid: 1004, id: 'zone_1004', label: '舞蹈', desc: '宅舞、街舞、国风舞蹈与舞蹈教学' },
  { tid: 1001, id: 'zone_1001', label: '影视', desc: '影视解读、剪辑、短剧与电影资讯' },
  { tid: 1002, id: 'zone_1002', label: '娱乐', desc: '综艺看点、娱乐评论与现场资讯' },
  { tid: 1007, id: 'zone_1007', label: '鬼畜', desc: '鬼畜调教、音 MAD 与人力剪辑' },
  { tid: 1020, id: 'zone_1020', label: '美食', desc: '美食制作、探店测评与田园厨房' },
  { tid: 1013, id: 'zone_1013', label: '汽车', desc: '汽车测评、新能源、机车与出行文化' },
  { tid: 1014, id: 'zone_1014', label: '时尚美妆', desc: '穿搭造型、美妆护肤与潮流趋势' },
  { tid: 1018, id: 'zone_1018', label: '体育运动', desc: '球类赛事、田径格斗与运动文化' },
  { tid: 1024, id: 'zone_1024', label: '动物', desc: '猫咪狗狗、小宠异宠与野生动物科普' },
  { tid: 1009, id: 'zone_1009', label: '资讯', desc: '热点速递、社会见闻与环球观察' },
  { tid: 1006, id: 'zone_1006', label: '绘画', desc: '插画手绘、板绘教程与创作记录' },
  { tid: 1021, id: 'zone_1021', label: '小剧场', desc: '原创短剧、情景喜剧与剧情演绎' },
  { tid: 1016, id: 'zone_1016', label: '户外潮流', desc: '露营徒步、垂钓探索与户外装备' },
  { tid: 1017, id: 'zone_1017', label: '健身', desc: '力量训练、燃脂塑形与体态科普' },
  { tid: 1019, id: 'zone_1019', label: '手工', desc: '模型手作、木工铁艺与创意制作' },
  { tid: 1015, id: 'zone_1015', label: '家装房产', desc: '装修设计、好物改造与居住指南' },
  { tid: 1022, id: 'zone_1022', label: '旅游出行', desc: '旅行攻略、城市漫游与风光记录' },
  { tid: 1023, id: 'zone_1023', label: '三农', desc: '乡村日常、农耕种植与赶海体验' },
  { tid: 1025, id: 'zone_1025', label: '亲子', desc: '萌娃日常、育儿经验与亲子互动' },
  { tid: 1026, id: 'zone_1026', label: '健康', desc: '医学科普、营养饮食与日常保健' },
  { tid: 1027, id: 'zone_1027', label: '情感', desc: '人际沟通、心理成长与情感故事' },
  { tid: 1029, id: 'zone_1029', label: 'vlog', desc: '日常生活记录、校园与城市随拍' },
  { tid: 1030, id: 'zone_1030', label: '生活兴趣', desc: '兴趣爱好、收藏开箱与生活趣味' },
  { tid: 1031, id: 'zone_1031', label: '生活经验', desc: '实用技巧、避坑指南与效率生活' },
  { tid: 1028, id: 'zone_1028', label: '神秘学', desc: '民俗奇谈、悬疑档案与文化探索' }
];

/** B 站官方追番影视独立直达频道（对应 `/pgc/season/index/result`） */
export const OFFICIAL_PGC_CATALOG: OfficialPgcEntry[] = [
  { seasonType: 4, id: 'pgc_4', label: '国创', desc: '国产原创动画正片与热播新番' },
  { seasonType: 3, id: 'pgc_3', label: '纪录片', desc: '人文历史、自然探索与社会纪实' },
  { seasonType: 2, id: 'pgc_2', label: '电影', desc: '院线热映、经典高分与精选影单' },
  { seasonType: 5, id: 'pgc_5', label: '电视剧', desc: '热门剧集、口碑好剧与经典重温' },
  { seasonType: 7, id: 'pgc_7', label: '综艺', desc: '自制综艺、音乐舞台与精选真人秀' }
];

const CORE_TAB_METAS: HomeTabMeta[] = [
  {
    id: HOME_TAB_RCMD,
    label: '推荐',
    desc: '个性化推荐视频流（常驻必留，支持左右调序）',
    pinned: true,
    hasSubBar: false,
    category: 'core',
    regionTid: 0,
    seasonType: 0
  },
  {
    id: HOME_TAB_HOT,
    label: '热门',
    desc: '综合热门、每周必看与入站必刷',
    pinned: false,
    hasSubBar: true,
    category: 'core',
    regionTid: 0,
    seasonType: 0
  },
  {
    id: HOME_TAB_BANGUMI,
    label: '番剧',
    desc: '番剧、国创、纪录片、电影与电视剧',
    pinned: false,
    hasSubBar: true,
    category: 'core',
    regionTid: 0,
    seasonType: 1
  },
  {
    id: HOME_TAB_RANK,
    label: '排行',
    desc: '全站与各分区排行榜单',
    pinned: false,
    hasSubBar: true,
    category: 'core',
    regionTid: 0,
    seasonType: 0
  },
  {
    id: HOME_TAB_LIVE,
    label: '直播',
    desc: '推荐、关注与各分区直播间',
    pinned: false,
    hasSubBar: true,
    category: 'core',
    regionTid: 0,
    seasonType: 0
  },
  {
    id: HOME_TAB_ZONE,
    label: '分区',
    desc: '官方全部分区广场与 31 个视频分区直达',
    pinned: false,
    hasSubBar: true,
    category: 'core',
    regionTid: 0,
    seasonType: 0
  }
];

function buildHomeTabCatalog(): HomeTabMeta[] {
  const out: HomeTabMeta[] = [];
  for (let i = 0; i < CORE_TAB_METAS.length; i++) {
    out.push(CORE_TAB_METAS[i]);
  }
  for (let i = 0; i < OFFICIAL_ZONE_CATALOG.length; i++) {
    const z: OfficialZoneEntry = OFFICIAL_ZONE_CATALOG[i];
    out.push({
      id: z.id,
      label: z.label,
      desc: '官方分区 · ' + z.desc,
      pinned: false,
      hasSubBar: false,
      category: 'zone_feed',
      regionTid: z.tid,
      seasonType: 0
    });
  }
  for (let i = 0; i < OFFICIAL_PGC_CATALOG.length; i++) {
    const p: OfficialPgcEntry = OFFICIAL_PGC_CATALOG[i];
    out.push({
      id: p.id,
      label: p.label,
      desc: '官方影视 · ' + p.desc,
      pinned: false,
      hasSubBar: false,
      category: 'pgc_feed',
      regionTid: 0,
      seasonType: p.seasonType
    });
  }
  return out;
}

export const HOME_TAB_CATALOG: HomeTabMeta[] = buildHomeTabCatalog();

function buildAllHomeTabIds(): HomeTabId[] {
  const out: HomeTabId[] = [];
  for (let i = 0; i < HOME_TAB_CATALOG.length; i++) {
    out.push(HOME_TAB_CATALOG[i].id);
  }
  return out;
}

export const ALL_HOME_TABS: HomeTabId[] = buildAllHomeTabIds();

function buildMetaLookup(): Map<string, HomeTabMeta> {
  const map: Map<string, HomeTabMeta> = new Map<string, HomeTabMeta>();
  for (let i = 0; i < HOME_TAB_CATALOG.length; i++) {
    map.set(HOME_TAB_CATALOG[i].id, HOME_TAB_CATALOG[i]);
  }
  return map;
}

const HOME_TAB_META_MAP: Map<string, HomeTabMeta> = buildMetaLookup();

function asHomeTabId(raw: string): HomeTabId | null {
  const clean: string = raw.trim();
  if (clean === '') {
    return null;
  }
  const meta: HomeTabMeta | undefined = HOME_TAB_META_MAP.get(clean);
  return meta !== undefined ? meta.id : null;
}

export function isHomeTabValid(raw: string): boolean {
  return asHomeTabId(raw) !== null;
}

export function isHomeTabPinned(id: string): boolean {
  return id.trim() === HOME_TAB_RCMD;
}

export function isCoreHomeTab(id: string): boolean {
  const meta: HomeTabMeta | undefined = HOME_TAB_META_MAP.get(id.trim());
  return meta !== undefined && meta.category === 'core';
}

export function isZoneFeedTab(id: string): boolean {
  const meta: HomeTabMeta | undefined = HOME_TAB_META_MAP.get(id.trim());
  return meta !== undefined && meta.category === 'zone_feed' && meta.regionTid > 0;
}

export function isPgcFeedTab(id: string): boolean {
  const meta: HomeTabMeta | undefined = HOME_TAB_META_MAP.get(id.trim());
  return meta !== undefined && meta.category === 'pgc_feed' && meta.seasonType > 0;
}

export function isBangumiStyleHomeTab(id: string): boolean {
  const clean: string = id.trim();
  return clean === HOME_TAB_BANGUMI || isPgcFeedTab(clean);
}

export function parseZoneTabTid(id: string): number {
  const meta: HomeTabMeta | undefined = HOME_TAB_META_MAP.get(id.trim());
  return (meta !== undefined && meta.category === 'zone_feed') ? meta.regionTid : 0;
}

export function parsePgcSeasonType(id: string): number {
  const clean: string = id.trim();
  if (clean === HOME_TAB_BANGUMI) {
    return 1;
  }
  const meta: HomeTabMeta | undefined = HOME_TAB_META_MAP.get(clean);
  return (meta !== undefined && meta.category === 'pgc_feed') ? meta.seasonType : 0;
}

export function officialZoneByTid(tid: number): OfficialZoneEntry | null {
  if (!Number.isFinite(tid) || tid <= 0) {
    return null;
  }
  const target: number = Math.floor(tid);
  for (let i = 0; i < OFFICIAL_ZONE_CATALOG.length; i++) {
    if (OFFICIAL_ZONE_CATALOG[i].tid === target) {
      return OFFICIAL_ZONE_CATALOG[i];
    }
  }
  return null;
}

export function pgcSeasonLabel(seasonType: number): string {
  const st: number = Math.floor(seasonType);
  if (st === 1) { return '番剧'; }
  if (st === 4) { return '国创'; }
  if (st === 3) { return '纪录片'; }
  if (st === 2) { return '电影'; }
  if (st === 5) { return '电视剧'; }
  if (st === 7) { return '综艺'; }
  return '番剧';
}

export function getHomeTabMeta(id: string): HomeTabMeta {
  const clean: string = id.trim();
  const meta: HomeTabMeta | undefined = HOME_TAB_META_MAP.get(clean);
  if (meta !== undefined) {
    return meta;
  }
  return CORE_TAB_METAS[0];
}

export function homeTabLabel(id: string): string {
  return getHomeTabMeta(id).label;
}

export function homeTabDesc(id: string): string {
  return getHomeTabMeta(id).desc;
}

export function homeTabCategory(id: string): HomeTabCategory {
  return getHomeTabMeta(id).category;
}

export function homeTabHasSubBar(id: string): boolean {
  const meta: HomeTabMeta | undefined = HOME_TAB_META_MAP.get(id.trim());
  return meta !== undefined ? meta.hasSubBar : false;
}

/**
 * 归一化首页顶部频道标签数组：
 * - 非数组（旧版升级尚未存此键或损坏值）回落默认 5 项顺序；
 * - 合法数组保留用户自定义先后顺序、自动去重并剔除非合法 ID；
 * - 强制保底「推荐（rcmd）」常驻存在，缺失时自动前置补回，严格满足 1 <= length <= HOME_TABS_MAX_COUNT。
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
  const typed: HomeTabId | null = asHomeTabId(id);
  if (typed === null) {
    return false;
  }
  return normalizeHomeTabs(tabs).indexOf(typed) >= 0;
}

/**
 * 开关单个首页频道标签：
 * - 「推荐（rcmd）」受常驻保护，禁止关闭；
 * - 关闭其余频道时从列表移除并保持剩余频道相对顺序；
 * - 开启已隐藏频道或官方分区标签时追加至已启用末尾（去重且不超过 HOME_TABS_MAX_COUNT）。
 */
export function toggleHomeTab(
  current: Object | null | undefined,
  id: string,
  enable: boolean
): HomeTabId[] {
  const norm: HomeTabId[] = normalizeHomeTabs(current);
  const typed: HomeTabId | null = asHomeTabId(id);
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
 * - 包括「推荐」与自定义官方分区在内的所有已启用标签均可自由调序；越界、未启用或未知 ID 时原样返回归一化副本。
 */
export function moveHomeTab(
  current: Object | null | undefined,
  id: string,
  delta: number
): HomeTabId[] {
  const next: HomeTabId[] = normalizeHomeTabs(current);
  const typed: HomeTabId | null = asHomeTabId(id);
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

/**
 * 供主编辑区列表展示的顺序：
 * - 上方按用户左右顺序排列全部已启用标签（含已添加的官方分区/影视直达标签）；
 * - 下方按默认目录顺序列出尚未启用的基础核心频道（热门 / 番剧 / 排行 / 直播 / 分区），
 *   避免把 36 个未添加官方分区全部展开为冗长列表行，官方分区由下方网格标签墙点按增删。
 */
export function orderedHomeTabIdsForEditor(enabledTabs: Object | null | undefined): HomeTabId[] {
  const norm: HomeTabId[] = normalizeHomeTabs(enabledTabs);
  const out: HomeTabId[] = norm.slice();
  for (let i = 0; i < CORE_HOME_TABS.length; i++) {
    const id: HomeTabId = CORE_HOME_TABS[i];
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
  const typed: HomeTabId | null = typeof desiredTab === 'string' ? asHomeTabId(desiredTab) : null;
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
  if (labels.length <= 4) {
    return labels.join(' / ');
  }
  return labels.slice(0, 3).join(' / ') + ' 等 ' + String(labels.length) + ' 项';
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
  tabLabels?: string[];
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

function visualLabelCharWeight(label: string): number {
  const trimmed: string = label.trim();
  if (trimmed === '') {
    return 2;
  }
  let units: number = 0;
  for (let i = 0; i < trimmed.length; i++) {
    const code: number = trimmed.charCodeAt(i);
    units += code <= 0x7F ? 0.6 : 1.0;
  }
  return Math.max(2, units);
}

function hasAnyLongLabel(labels: string[] | undefined): boolean {
  if (labels === undefined || labels.length === 0) {
    return false;
  }
  for (let i = 0; i < labels.length; i++) {
    if (visualLabelCharWeight(labels[i]) > 2.2) {
      return true;
    }
  }
  return false;
}

const LEGACY_FIXED_TAB_COUNT: number = 5;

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
 * - 1..5 个双字基础标签与原版像素阈值严格一致（248 / 212 / 182 / fill<=680，scrollable < 182，降档 194 / 226）；
 * - 超过 5 个标签或包含 3~4 字官方分区名称（如「科技数码」「人工智能」「纪录片」）时，自动启用自然宽可横滑胶囊，
 *   并在不遮挡右侧操作钮的前提下最大利用可用宽度，防止长标签被压扁或误截断；
 * - 单标签（仅「推荐」）即使在「铺满」档位下也保持精致标题胶囊宽度（72vp），避免出现通栏超宽粉色长条。
 */
export function resolveHomeTopCapsuleLayout(input: HomeTopCapsuleLayoutInput): HomeTopCapsuleLayout {
  const safeWinW: number = Number.isFinite(input.winWidthVp) && input.winWidthVp > 100 ? input.winWidthVp : 390;
  const safePad: number = Number.isFinite(input.pagePadVp) && input.pagePadVp >= 0 ? input.pagePadVp : 14;
  const safeBtn: number = Number.isFinite(input.btnSizeVp) && input.btnSizeVp > 0 ? input.btnSizeVp : 40;
  const safeGap: number = Number.isFinite(input.btnGapVp) && input.btnGapVp >= 0 ? input.btnGapVp : 10;
  const extraBtns: number = Number.isFinite(input.extraBtnCount) && input.extraBtnCount > 0 ? Math.floor(input.extraBtnCount) : 0;
  const rawCount: number = Number.isFinite(input.tabCount) ? Math.floor(input.tabCount) : LEGACY_FIXED_TAB_COUNT;
  const count: number = Math.max(HOME_TABS_MIN_COUNT, Math.min(HOME_TABS_MAX_COUNT, rawCount));
  const mode: string = normalizeTopBarWidthMode(input.topBarWidth);
  const mdBp: number = Number.isFinite(input.mdBreakpointVp) && input.mdBreakpointVp > 0 ? input.mdBreakpointVp : 840;

  const totalBtns: number = 1 + extraBtns;
  const rightReserve: number = totalBtns * safeBtn + totalBtns * safeGap;
  const minAvailFloor: number = count <= 1 ? 54 : (count === 2 ? 86 : (count === 3 ? 112 : 138));
  const avail: number = Math.max(minAvailFloor, Math.floor(safeWinW - safePad * 2 - rightReserve));

  const longLabels: boolean = count > 1 && hasAnyLongLabel(input.tabLabels);
  const extendedScrollMode: boolean = count > LEGACY_FIXED_TAB_COUNT || longLabels;

  if (extendedScrollMode) {
    const wideCap: number = mode === 'fill'
      ? 680
      : (mode === 'compact' ? 560 : (mode === 'mini' ? 480 : 620));
    const capsuleWidthVp: number = safeWinW >= mdBp ? Math.min(avail, wideCap) : avail;
    let sizePreset: string = mode;
    if (extraBtns > 0) {
      if (capsuleWidthVp < 194) {
        sizePreset = 'mini';
      } else if (capsuleWidthVp < 226 && mode !== 'mini') {
        sizePreset = 'compact';
      }
    }
    return {
      capsuleWidthVp: capsuleWidthVp,
      scrollable: true,
      equalWidth: false,
      sizePreset: sizePreset
    };
  }

  let capsuleWidthVp: number;
  if (mode === 'fill') {
    if (count <= 1) {
      capsuleWidthVp = Math.min(avail, 72);
    } else if (safeWinW >= mdBp) {
      const wideCap: number = count === LEGACY_FIXED_TAB_COUNT ? 680 : Math.min(680, count * 136);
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
    const miniThreshold: number = count === LEGACY_FIXED_TAB_COUNT ? 194 : Math.round(count * 38.8);
    const compactThreshold: number = count === LEGACY_FIXED_TAB_COUNT ? 226 : Math.round(count * 45.2);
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
