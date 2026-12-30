/**
 * 首页多子分区频道（热门 / 番剧 / 排行 / 直播）纯逻辑状态同步与防错位裁决（零 HarmonyOS SDK 依赖，可直接单测）：
 * 1. 统一维护各频道子分区表与目标下标解析，保证 ShellTopBar / HomeTabPage / HomeChannelPane 契约唯一；
 * 2. 解决外层 Swiper(.cachedCount(1)) 懒挂载导致未挂载频道丢弃命令式 switchSub* 且沿用冷启动过期 initialSub* 的错位问题
 *    （典型场景：冷启动经「动态 -> 全部关注直播 >」跳转，或在「首页」快点「直播 -> 关注」时顶栏高亮「关注」却展示「推荐」直播间）；
 * 3. 解决内层 Swiper 在隐藏态（Visibility.None / 非激活频道 / onAppear 前）丢弃 changeIndex 后的自愈对齐，
 *    同时避免前台正常切页时被二次同步打断 280ms 平滑横滑动画。
 */


export interface HomeSubSpec {
  key: string;
  strId: string;
  numId: number;
  label: string;
  /** 直播自定义子分区所属父分区 id（默认一级分区为 0） */
  liveParentId?: number;
  /** 直播自定义子分区 id（默认一级分区为 0） */
  liveAreaId?: number;
}

export const HOT_SUB_SPECS: HomeSubSpec[] = [
  { key: 'popular', strId: 'popular', numId: 0, label: '综合热门' },
  { key: 'weekly', strId: 'weekly', numId: 0, label: '每周必看' },
  { key: 'precious', strId: 'precious', numId: 0, label: '入站必刷' }
];

export const BANGUMI_SUB_SPECS: HomeSubSpec[] = [
  { key: '1', strId: '', numId: 1, label: '番剧' },
  { key: '4', strId: '', numId: 4, label: '国创' },
  { key: '3', strId: '', numId: 3, label: '纪录片' },
  { key: '2', strId: '', numId: 2, label: '电影' },
  { key: '5', strId: '', numId: 5, label: '电视剧' }
];

export const RANK_SUB_SPECS: HomeSubSpec[] = [
  { key: '0', strId: '', numId: 0, label: '全站' },
  { key: '1', strId: '', numId: 1, label: '动画' },
  { key: '3', strId: '', numId: 3, label: '音乐' },
  { key: '4', strId: '', numId: 4, label: '游戏' },
  { key: '36', strId: '', numId: 36, label: '知识' },
  { key: '188', strId: '', numId: 188, label: '科技' },
  { key: '234', strId: '', numId: 234, label: '运动' },
  { key: '223', strId: '', numId: 223, label: '汽车' },
  { key: '160', strId: '', numId: 160, label: '生活' },
  { key: '211', strId: '', numId: 211, label: '美食' },
  { key: '119', strId: '', numId: 119, label: '鬼畜' },
  { key: '181', strId: '', numId: 181, label: '影视' }
];

/**
 * 按用户自定义直播分区顺序与自定义子分区生成直播二级分区规格：
 * - 缺省（undefined）与旧版保持一致：8 个官方一级分区按原顺序呈现；
 * - 自定义游戏子分区带父分区 id 与子分区 id，拉流时分别映射到 parent_area_id / area_id。
 */
export function liveSubSpecsFor(liveAreaOrder?: Object | null): HomeSubSpec[] {
  const entries = buildLiveAreaEntries(liveAreaOrder);
  const out: HomeSubSpec[] = [];
  for (let i = 0; i < entries.length; i++) {
    const entry = entries[i];
    out.push({
      key: entry.key,
      strId: '',
      numId: entry.numId,
      label: entry.label,
      liveParentId: entry.isBase ? 0 : entry.parentId,
      liveAreaId: entry.isBase ? 0 : entry.areaId
    });
  }
  return out;
}

export const LIVE_SUB_SPECS: HomeSubSpec[] = [
  { key: '0', strId: '', numId: 0, label: '推荐', liveParentId: 0, liveAreaId: 0 },
  { key: '-1', strId: '', numId: -1, label: '关注', liveParentId: 0, liveAreaId: 0 },
  { key: '2', strId: '', numId: 2, label: '网游', liveParentId: 0, liveAreaId: 0 },
  { key: '3', strId: '', numId: 3, label: '手游', liveParentId: 0, liveAreaId: 0 },
  { key: '6', strId: '', numId: 6, label: '单机', liveParentId: 0, liveAreaId: 0 },
  { key: '1', strId: '', numId: 1, label: '娱乐', liveParentId: 0, liveAreaId: 0 },
  { key: '9', strId: '', numId: 9, label: '虚拟', liveParentId: 0, liveAreaId: 0 },
  { key: '5', strId: '', numId: 5, label: '电台', liveParentId: 0, liveAreaId: 0 }
];

export function subSpecsForTab(tabId: string, liveAreaOrder?: Object | null): HomeSubSpec[] {
  if (tabId === 'hot') {
    return HOT_SUB_SPECS;
  }
  if (tabId === 'bangumi') {
    return BANGUMI_SUB_SPECS;
  }
  if (tabId === 'rank') {
    return RANK_SUB_SPECS;
  }
  if (tabId === 'live') {
    return liveSubSpecsFor(liveAreaOrder);
  }
  return [];
}

export function resolveHomeSubIndex(
  tabId: string,
  subStr: string,
  subNum: number,
  liveAreaOrder?: Object | null
): number {
  const specs: HomeSubSpec[] = subSpecsForTab(tabId, liveAreaOrder);
  if (specs.length === 0) {
    return 0;
  }
  if (tabId === 'hot') {
    for (let i = 0; i < specs.length; i++) {
      if (specs[i].strId === subStr) {
        return i;
      }
    }
    return 0;
  }
  if (!Number.isFinite(subNum)) {
    return 0;
  }
  for (let i = 0; i < specs.length; i++) {
    if (specs[i].numId === subNum) {
      return i;
    }
  }
  return 0;
}

export interface InitialHomeSubResolution {
  subStr: string;
  subNum: number;
  index: number;
}

/**
 * 解析频道容器首次挂载（aboutToAppear）时应落位的权威子分区：
 * - 优先采纳挂载前通过 HomePaneBridge 缓冲的 pendingSubStr/pendingSubNum（覆盖外层 Swiper 懒挂载期外部切换），
 * - 无缓冲时使用响应式 @Prop selectedSubStr/selectedSubNum，杜绝继续沿用冷启动旧初值。
 */
export function resolveInitialHomeSubSelection(
  tabId: string,
  propSubStr: string,
  propSubNum: number,
  pendingSubStr: string | undefined,
  pendingSubNum: number | undefined,
  liveAreaOrder?: Object | null
): InitialHomeSubResolution {
  const effStr: string = (pendingSubStr !== undefined && pendingSubStr !== '') ? pendingSubStr : propSubStr;
  const effNum: number = (pendingSubNum !== undefined && Number.isFinite(pendingSubNum)) ? pendingSubNum : propSubNum;
  return {
    subStr: effStr,
    subNum: effNum,
    index: resolveHomeSubIndex(tabId, effStr, effNum, liveAreaOrder)
  };
}

export type HomeSubAnimMode = 'none' | 'default' | 'fast';

export interface HomeSubSyncInput {
  tabId: string;
  selectedSubStr: string;
  selectedSubNum: number;
  currentActiveSubIdx: number;
  dispatchedSwiperIdx: number;
  actualSwiperIdx: number;
  swiperReady: boolean;
  paneActive: boolean;
  shellVisible: boolean;
  allowAnimate: boolean;
  liveAreaOrder?: Object | null;
}

export interface HomeSubSyncPlan {
  targetIdx: number;
  targetKey: string;
  subChanged: boolean;
  needsSwiperSync: boolean;
  animMode: HomeSubAnimMode;
  markDispatched: boolean;
  shouldEnsureLoaded: boolean;
  shouldResetBars: boolean;
}

/**
 * 计算二级子分区 Swiper 同步动作：
 * - 当前可见且目标下标已下发（dispatchedSwiperIdx === targetIdx）时不重复触发 changeIndex，保护 280ms 丝滑横滑动画；
 * - 隐藏态（!paneActive || !shellVisible || !swiperReady）禁止标记 markDispatched，待恢复可见或 onAppear 时以 NO_ANIMATION 自愈对齐；
 * - 目标下标相对当前或已渲染下标存在漂移时，始终触发对应子画布的 ensureLoaded 幂等加载。
 */
export function resolveHomeSubChannelSyncPlan(input: HomeSubSyncInput): HomeSubSyncPlan {
  const specs: HomeSubSpec[] = subSpecsForTab(input.tabId, input.liveAreaOrder);
  if (specs.length === 0) {
    return {
      targetIdx: -1,
      targetKey: '',
      subChanged: false,
      needsSwiperSync: false,
      animMode: 'none',
      markDispatched: false,
      shouldEnsureLoaded: false,
      shouldResetBars: false
    };
  }
  const targetIdx: number = resolveHomeSubIndex(
    input.tabId,
    input.selectedSubStr,
    input.selectedSubNum,
    input.liveAreaOrder
  );
  const targetKey: string = specs[targetIdx].key;
  const subChanged: boolean = targetIdx !== input.currentActiveSubIdx;
  const visibleNow: boolean = input.swiperReady && input.paneActive && input.shellVisible;
  const swiperNeedsAlign: boolean = input.swiperReady && (
    subChanged ||
    input.dispatchedSwiperIdx !== targetIdx ||
    (input.dispatchedSwiperIdx < 0 && input.actualSwiperIdx !== targetIdx)
  );
  let animMode: HomeSubAnimMode = 'none';
  if (visibleNow && input.allowAnimate && subChanged) {
    animMode = Math.abs(targetIdx - input.currentActiveSubIdx) > 1 ? 'fast' : 'default';
  }
  const shouldEnsureLoaded: boolean = input.paneActive && (subChanged || swiperNeedsAlign);
  const shouldResetBars: boolean = subChanged && input.paneActive && input.shellVisible;
  return {
    targetIdx: targetIdx,
    targetKey: targetKey,
    subChanged: subChanged,
    needsSwiperSync: swiperNeedsAlign,
    animMode: animMode,
    markDispatched: visibleNow,
    shouldEnsureLoaded: shouldEnsureLoaded,
    shouldResetBars: shouldResetBars
  };
}

/**
 * 首页频道一级懒挂载判定：
 * - 外层 Swiper + ForEach 在冷启动时会同步实例化全部频道（含 28 个多子频道画布与 31 分区目录），
 *   容易在 ArkUIRunPageUrl 阶段触发主线程 3s/6s 阻塞（THREAD_BLOCK_3S）；
 * - 仅当前激活频道或已触发过挂载的频道才构建真实子树，切出后保持已挂载状态不丢滚动与缓存。
 */
export function shouldMountHomeChannelPane(isActive: boolean, alreadyMounted: boolean): boolean {
  return isActive || alreadyMounted;
}

/**
 * 判定相邻一级频道是否已到邻页预热时机：
 * - 冷启动首帧结束后（`neighborPrewarmReady=true`）仅预热当前激活频道左右相邻一页；
 * - 其余频道继续懒挂载，避免首帧一次性构建全部频道子树。
 */
export function shouldPrewarmHomeChannelPane(
  neighborPrewarmReady: boolean,
  tabIdx: number,
  activeTabIdx: number
): boolean {
  if (!neighborPrewarmReady) {
    return false;
  }
  if (!Number.isFinite(tabIdx) || !Number.isFinite(activeTabIdx)) {
    return false;
  }
  return Math.abs(Math.floor(tabIdx) - Math.floor(activeTabIdx)) === 1;
}

/**
 * 记录多子分区频道已访问过的子频道位掩码（支持最多 30 个子分区）：
 * - 配合二级懒挂载，首次进入「热门/番剧/排行/直播」仅构建当前激活子画布，切到其他子分区时按需挂载并保活。
 */
export function markHomeSubMountedMask(mask: number, idx: number): number {
  const safeMask: number = Number.isFinite(mask) && mask > 0 ? Math.floor(mask) : 0;
  if (!Number.isFinite(idx)) {
    return safeMask;
  }
  const cleanIdx: number = Math.floor(idx);
  if (cleanIdx < 0 || cleanIdx >= 30) {
    return safeMask;
  }
  return safeMask | (1 << cleanIdx);
}

export function isHomeSubIndexMounted(mask: number, idx: number, activeIdx: number): boolean {
  if (!Number.isFinite(idx)) {
    return false;
  }
  const cleanIdx: number = Math.floor(idx);
  if (cleanIdx < 0) {
    return false;
  }
  if (Number.isFinite(activeIdx) && Math.floor(activeIdx) === cleanIdx) {
    return true;
  }
  if (cleanIdx >= 30) {
    return true;
  }
  const safeMask: number = Number.isFinite(mask) && mask > 0 ? Math.floor(mask) : 0;
  return (safeMask & (1 << cleanIdx)) !== 0;
}

/**
 * 首页「直播」频道分区顺序与自定义游戏分区纯逻辑配置（零 HarmonyOS SDK 依赖，可直接单测）：
 * 1. 默认保留原有 8 个一级直播分区（推荐 / 关注 / 网游 / 手游 / 单机 / 娱乐 / 虚拟 / 电台）与顺序；
 * 2. 支持从 B 站官方直播分区目录（/room/v1/Area/getList?need_web_subset=1）自由添加特定游戏等子分区（最多 12 个），
 *    子分区以「父分区 + 子分区 id + 名称」持久化，离线可还原名称，拉流时按父/子分区精确筛选；
 * 3. 全部直播分区（一级分类 + 自定义子分区）支持上下调序；默认一级分区始终保留，避免破坏既有「推荐 / 关注」入口。
 */

export const LIVE_AREA_MAX_CUSTOM: number = 12;
export const LIVE_AREA_MAX_TOTAL: number = 20;

export const DEFAULT_LIVE_AREA_ORDER: string[] = [
  'b:0',
  'b:-1',
  'b:2',
  'b:3',
  'b:6',
  'b:1',
  'b:9',
  'b:5'
];

export const DEFAULT_LIVE_AREA_ORDER_KEY: string = '';

export interface LiveAreaChild {
  id: number;
  name: string;
}

export interface LiveAreaGroup {
  id: number;
  name: string;
  children: LiveAreaChild[];
}

export interface LiveAreaEntry {
  token: string;
  key: string;
  numId: number;
  label: string;
  parentId: number;
  areaId: number;
  isBase: boolean;
}

export interface LiveAreaSearchHit {
  parentId: number;
  parentName: string;
  areaId: number;
  label: string;
}

export interface LiveAreaGroupsResult {
  groups: LiveAreaGroup[];
  error: string;
}

interface BaseLiveAreaDef {
  numId: number;
  label: string;
}

const BASE_LIVE_AREAS: BaseLiveAreaDef[] = [
  { numId: 0, label: '推荐' },
  { numId: -1, label: '关注' },
  { numId: 2, label: '网游' },
  { numId: 3, label: '手游' },
  { numId: 6, label: '单机' },
  { numId: 1, label: '娱乐' },
  { numId: 9, label: '虚拟' },
  { numId: 5, label: '电台' }
];

function safeIntOf(v: Object | undefined): number {
  if (typeof v === 'number' && Number.isFinite(v)) {
    return Math.floor(v);
  }
  if (typeof v === 'string') {
    const n: number = Number(v.trim());
    return Number.isFinite(n) ? Math.floor(n) : 0;
  }
  return 0;
}

function safeStrOf(v: Object | undefined): string {
  if (typeof v === 'string') {
    return v.trim();
  }
  if (typeof v === 'number' && Number.isFinite(v)) {
    return String(v);
  }
  return '';
}

function recordOf(v: Object | undefined | null): Record<string, Object> | null {
  if (v === undefined || v === null || typeof v !== 'object' || Array.isArray(v)) {
    return null;
  }
  return v as Record<string, Object>;
}

export function baseLiveAreaLabel(numId: number): string {
  for (let i = 0; i < BASE_LIVE_AREAS.length; i++) {
    if (BASE_LIVE_AREAS[i].numId === numId) {
      return BASE_LIVE_AREAS[i].label;
    }
  }
  return '';
}

export function isBaseLiveAreaId(numId: number): boolean {
  if (!Number.isFinite(numId)) {
    return false;
  }
  const clean: number = Math.floor(numId);
  return baseLiveAreaLabel(clean) !== '';
}

function canonicalBaseToken(numId: number): string {
  return 'b:' + String(numId);
}

export function parseLiveAreaToken(rawToken: string): LiveAreaEntry | null {
  if (typeof rawToken !== 'string') {
    return null;
  }
  const token: string = rawToken.trim();
  if (token.indexOf('b:') === 0) {
    const numId: number = safeIntOf(token.substring(2));
    const label: string = baseLiveAreaLabel(numId);
    if (label === '') {
      return null;
    }
    return {
      token: canonicalBaseToken(numId),
      key: String(numId),
      numId: numId,
      label: label,
      parentId: 0,
      areaId: 0,
      isBase: true
    };
  }
  if (token.indexOf('g:') === 0) {
    const sep1: number = token.indexOf(':', 2);
    if (sep1 <= 2) {
      return null;
    }
    const sep2: number = token.indexOf(':', sep1 + 1);
    if (sep2 <= sep1 + 1) {
      return null;
    }
    const parentId: number = safeIntOf(token.substring(2, sep1));
    const areaId: number = safeIntOf(token.substring(sep1 + 1, sep2));
    let label: string = token.substring(sep2 + 1).trim();
    if (parentId <= 0 || areaId <= 0) {
      return null;
    }
    if (isBaseLiveAreaId(areaId) || areaId === parentId) {
      return null;
    }
    if (label === '') {
      return null;
    }
    if (label.length > 40) {
      label = label.substring(0, 40);
    }
    return {
      token: 'g:' + String(parentId) + ':' + String(areaId) + ':' + label,
      key: 'g_' + String(areaId),
      numId: areaId,
      label: label,
      parentId: parentId,
      areaId: areaId,
      isBase: false
    };
  }
  return null;
}

/**
 * 归一化直播分区顺序 token 列表：
 * - 保留合法基础分区与自定义子分区、去重、限制自定义数量，并自动补齐缺失的 8 个默认一级分区；
 * - 非数组 / 脏数据 / 旧版空值一律回退为默认顺序，保证老用户升级后看到与原版完全一致的直播分区。
 */
export function normalizeLiveAreaOrder(raw: Object | null | undefined): string[] {
  const out: string[] = [];
  const seenBase: Set<number> = new Set<number>();
  const seenCustom: Set<number> = new Set<number>();
  let customCount: number = 0;
  if (Array.isArray(raw)) {
    const arr: Object[] = raw as Object[];
    for (let i = 0; i < arr.length; i++) {
      const item: Object = arr[i];
      if (typeof item !== 'string') {
        continue;
      }
      const entry: LiveAreaEntry | null = parseLiveAreaToken(String(item));
      if (entry === null) {
        continue;
      }
      if (entry.isBase) {
        if (!seenBase.has(entry.numId)) {
          seenBase.add(entry.numId);
          out.push(entry.token);
        }
        continue;
      }
      if (customCount >= LIVE_AREA_MAX_CUSTOM || seenCustom.has(entry.areaId)) {
        continue;
      }
      seenCustom.add(entry.areaId);
      customCount += 1;
      out.push(entry.token);
    }
  }
  for (let i = 0; i < BASE_LIVE_AREAS.length; i++) {
    const def: BaseLiveAreaDef = BASE_LIVE_AREAS[i];
    if (!seenBase.has(def.numId)) {
      seenBase.add(def.numId);
      out.push(canonicalBaseToken(def.numId));
    }
  }
  return out;
}

export function serializeLiveAreaOrder(raw: Object | null | undefined): string {
  return JSON.stringify(normalizeLiveAreaOrder(raw));
}

export function parseLiveAreaOrderKey(rawKey: string | null | undefined): string[] {
  if (typeof rawKey !== 'string' || rawKey.trim() === '') {
    return DEFAULT_LIVE_AREA_ORDER.slice();
  }
  try {
    const parsed: Object | null = JSON.parse(rawKey) as Object | null;
    if (Array.isArray(parsed)) {
      return normalizeLiveAreaOrder(parsed);
    }
  } catch (_e) {
  }
  if (rawKey.indexOf(',') >= 0) {
    return normalizeLiveAreaOrder(rawKey.split(','));
  }
  return DEFAULT_LIVE_AREA_ORDER.slice();
}

export function buildLiveAreaEntries(raw: Object | null | undefined): LiveAreaEntry[] {
  const tokens: string[] = normalizeLiveAreaOrder(raw);
  const out: LiveAreaEntry[] = [];
  for (let i = 0; i < tokens.length; i++) {
    const entry: LiveAreaEntry | null = parseLiveAreaToken(tokens[i]);
    if (entry !== null) {
      out.push(entry);
    }
  }
  return out;
}

export function findLiveAreaEntryByNum(raw: Object | null | undefined, numId: number): LiveAreaEntry | null {
  if (!Number.isFinite(numId)) {
    return null;
  }
  const clean: number = Math.floor(numId);
  const entries: LiveAreaEntry[] = buildLiveAreaEntries(raw);
  for (let i = 0; i < entries.length; i++) {
    if (entries[i].numId === clean) {
      return entries[i];
    }
  }
  return null;
}

export function isLiveAreaNumAvailable(raw: Object | null | undefined, numId: number): boolean {
  return findLiveAreaEntryByNum(raw, numId) !== null;
}

export function resolveLiveAreaIndex(raw: Object | null | undefined, numId: number): number {
  if (!Number.isFinite(numId)) {
    return 0;
  }
  const clean: number = Math.floor(numId);
  const entries: LiveAreaEntry[] = buildLiveAreaEntries(raw);
  for (let i = 0; i < entries.length; i++) {
    if (entries[i].numId === clean) {
      return i;
    }
  }
  return 0;
}

export function countLiveCustomAreas(raw: Object | null | undefined): number {
  const entries: LiveAreaEntry[] = buildLiveAreaEntries(raw);
  let count: number = 0;
  for (let i = 0; i < entries.length; i++) {
    if (!entries[i].isBase) {
      count += 1;
    }
  }
  return count;
}

export function isLiveCustomAreaSelected(raw: Object | null | undefined, areaId: number): boolean {
  if (!Number.isFinite(areaId)) {
    return false;
  }
  const clean: number = Math.floor(areaId);
  const entries: LiveAreaEntry[] = buildLiveAreaEntries(raw);
  for (let i = 0; i < entries.length; i++) {
    if (!entries[i].isBase && entries[i].areaId === clean) {
      return true;
    }
  }
  return false;
}

export function moveLiveArea(raw: Object | null | undefined, numId: number, delta: number): string[] {
  const tokens: string[] = normalizeLiveAreaOrder(raw);
  if (!Number.isFinite(numId) || !Number.isFinite(delta) || delta === 0) {
    return tokens;
  }
  const cleanNum: number = Math.floor(numId);
  const step: number = delta < 0 ? -1 : 1;
  let idx: number = -1;
  for (let i = 0; i < tokens.length; i++) {
    const entry: LiveAreaEntry | null = parseLiveAreaToken(tokens[i]);
    if (entry !== null && entry.numId === cleanNum) {
      idx = i;
      break;
    }
  }
  const target: number = idx + step;
  if (idx < 0 || target < 0 || target >= tokens.length) {
    return tokens;
  }
  const tmp: string = tokens[idx];
  tokens[idx] = tokens[target];
  tokens[target] = tmp;
  return tokens;
}

export function toggleLiveCustomArea(
  raw: Object | null | undefined,
  parentId: number,
  areaId: number,
  label: string
): string[] {
  const tokens: string[] = normalizeLiveAreaOrder(raw);
  if (!Number.isFinite(parentId) || !Number.isFinite(areaId)) {
    return tokens;
  }
  const cleanParent: number = Math.floor(parentId);
  const cleanArea: number = Math.floor(areaId);
  if (cleanParent <= 0 || cleanArea <= 0 || isBaseLiveAreaId(cleanArea) || cleanParent === cleanArea) {
    return tokens;
  }
  let existingIdx: number = -1;
  for (let i = 0; i < tokens.length; i++) {
    const entry: LiveAreaEntry | null = parseLiveAreaToken(tokens[i]);
    if (entry !== null && !entry.isBase && entry.areaId === cleanArea) {
      existingIdx = i;
      break;
    }
  }
  if (existingIdx >= 0) {
    tokens.splice(existingIdx, 1);
    return normalizeLiveAreaOrder(tokens);
  }
  const cleanLabel: string = typeof label === 'string' ? label.trim() : '';
  if (cleanLabel === '' || tokens.length >= LIVE_AREA_MAX_TOTAL) {
    return tokens;
  }
  let customCount: number = 0;
  for (let i = 0; i < tokens.length; i++) {
    const entry: LiveAreaEntry | null = parseLiveAreaToken(tokens[i]);
    if (entry !== null && !entry.isBase) {
      customCount += 1;
    }
  }
  if (customCount >= LIVE_AREA_MAX_CUSTOM) {
    return tokens;
  }
  tokens.push('g:' + String(cleanParent) + ':' + String(cleanArea) + ':' + cleanLabel);
  return normalizeLiveAreaOrder(tokens);
}

export function isDefaultLiveAreaOrder(raw: Object | null | undefined): boolean {
  const tokens: string[] = normalizeLiveAreaOrder(raw);
  if (tokens.length !== DEFAULT_LIVE_AREA_ORDER.length) {
    return false;
  }
  for (let i = 0; i < DEFAULT_LIVE_AREA_ORDER.length; i++) {
    if (tokens[i] !== DEFAULT_LIVE_AREA_ORDER[i]) {
      return false;
    }
  }
  return true;
}

export function summarizeLiveAreaOrder(raw: Object | null | undefined): string {
  const entries: LiveAreaEntry[] = buildLiveAreaEntries(raw);
  let customCount: number = 0;
  for (let i = 0; i < entries.length; i++) {
    if (!entries[i].isBase) {
      customCount += 1;
    }
  }
  if (customCount > 0) {
    return '自定义 ' + String(customCount) + ' 项';
  }
  if (isDefaultLiveAreaOrder(raw)) {
    return '默认';
  }
  return '已调整顺序';
}

/**
 * 解析 B 站官方直播分区目录（/room/v1/Area/getList?need_web_subset=1 的 data 字段）：
 * - 仅保留合法父分区与带子分区的目录组；子分区按父分区归属、全局去重并保持官方原始顺序。
 */
export function parseLiveAreaGroups(dataRaw: Object | undefined): LiveAreaGroup[] {
  if (!Array.isArray(dataRaw)) {
    return [];
  }
  const rawArr: Object[] = dataRaw as Object[];
  const out: LiveAreaGroup[] = [];
  const seenParents: Set<number> = new Set<number>();
  const seenChildren: Set<number> = new Set<number>();
  for (let i = 0; i < rawArr.length; i++) {
    const parentRec: Record<string, Object> | null = recordOf(rawArr[i]);
    if (parentRec === null) {
      continue;
    }
    const parentId: number = safeIntOf(parentRec['id']);
    const parentName: string = safeStrOf(parentRec['name']);
    if (parentId <= 0 || parentName === '' || seenParents.has(parentId)) {
      continue;
    }
    const rawChildren: Object | undefined = parentRec['list'];
    if (!Array.isArray(rawChildren)) {
      continue;
    }
    const childArr: Object[] = rawChildren as Object[];
    const children: LiveAreaChild[] = [];
    for (let j = 0; j < childArr.length; j++) {
      const childRec: Record<string, Object> | null = recordOf(childArr[j]);
      if (childRec === null) {
        continue;
      }
      const childId: number = safeIntOf(childRec['id']);
      const childName: string = safeStrOf(childRec['name']);
      if (childId <= 0 || childName === '' || childId === parentId || isBaseLiveAreaId(childId)) {
        continue;
      }
      if (seenChildren.has(childId)) {
        continue;
      }
      seenChildren.add(childId);
      children.push({ id: childId, name: childName });
    }
    if (children.length === 0) {
      continue;
    }
    seenParents.add(parentId);
    out.push({ id: parentId, name: parentName, children: children });
  }
  return out;
}

export function findLiveAreaGroup(groups: LiveAreaGroup[], parentId: number): LiveAreaGroup | null {
  if (!Array.isArray(groups) || !Number.isFinite(parentId)) {
    return null;
  }
  const clean: number = Math.floor(parentId);
  for (let i = 0; i < groups.length; i++) {
    if (groups[i].id === clean) {
      return groups[i];
    }
  }
  return null;
}

export function searchLiveAreaGroups(groups: LiveAreaGroup[], queryRaw: string): LiveAreaSearchHit[] {
  const q: string = typeof queryRaw === 'string' ? queryRaw.trim().toLowerCase() : '';
  if (q === '' || !Array.isArray(groups)) {
    return [];
  }
  const out: LiveAreaSearchHit[] = [];
  for (let i = 0; i < groups.length; i++) {
    const group: LiveAreaGroup = groups[i];
    const parentMatched: boolean = group.name.toLowerCase().indexOf(q) >= 0;
    for (let j = 0; j < group.children.length; j++) {
      const child: LiveAreaChild = group.children[j];
      if (parentMatched || child.name.toLowerCase().indexOf(q) >= 0) {
        out.push({
          parentId: group.id,
          parentName: group.name,
          areaId: child.id,
          label: child.name
        });
      }
    }
  }
  return out;
}
