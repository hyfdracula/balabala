import {
  OfflineCacheFolder,
  OfflineCacheItem,
  VideoCardItem
} from '../../common/Types';
import {
  buildVideoCardFromOfflineCache,
  normalizeLocalFilePath
} from '../../core/player/OfflinePlaybackRules';

/**
 * 离线缓存播放页下方展开全部离线视频列表纯逻辑策略（零 HarmonyOS SDK 依赖，支持 Node 秒级单测）：
 * - 默认 `OFFLINE_PLAY_EXPAND_LIST_DEFAULT = false` 严格遵守新旧体验并存原则（保留原视频详情页 + 底部折叠列表条）；
 * - 开启后播放任意离线缓存视频时，播放器下方直接展开全部本机离线视频列表，可在当前页自由切换；
 *   视频详情页（简介 / 评论 / AI 总结 / 相关推荐）改由三点菜单手动进入，按返回键可先回到离线列表再退出；
 * - 统一仲裁多端列数、当前播放项索引对齐（兼容多 P / 番剧 epId / 沙箱路径）、缓存列表差分构造与交互文案。
 */

export const OFFLINE_PLAY_EXPAND_LIST_DEFAULT: boolean = false;

export type OfflinePanelOverride = 'auto' | 'detail' | 'list';

export type OfflineMenuViewAction = 'open_detail' | 'open_list' | 'none';

export interface OfflineListPanelStateInput {
  isLive: boolean;
  isOfflineSession: boolean;
  expandListSetting: boolean;
  panelOverride: OfflinePanelOverride;
  offlineCacheCount: number;
}

export interface OfflinePanelBackStepResult {
  consumed: boolean;
  nextOverride: OfflinePanelOverride;
  returningToList: boolean;
  toastText: string;
}

export interface OfflineExpandedListEntry {
  cache: OfflineCacheItem;
  card: VideoCardItem;
  origIdx: number;
  active: boolean;
  stableId: string;
  key: string;
  displayTitle: string;
  folderName: string;
}

export interface OfflinePlaylistSyncOutcome {
  shouldReplacePlaylist: boolean;
  cards: VideoCardItem[];
  activeIdx: number;
}

export function normalizeOfflinePlayExpandList(raw: boolean | undefined | null): boolean {
  return raw === true;
}

export function normalizeOfflinePanelOverride(raw: string | undefined | null): OfflinePanelOverride {
  if (raw === 'detail' || raw === 'list') {
    return raw;
  }
  return 'auto';
}

/**
 * 仲裁播放页下方信息区当前是否应直接渲染「全部离线视频列表」：
 * - 直播间、在线视频会话或本机离线缓存数为 0 时一律返回 false，安全回退常规视频详情页；
 * - 用户从三点菜单手动切入视频详情页（`panelOverride === 'detail'`）时返回 false；
 * - 用户从三点菜单手动展开离线列表（`panelOverride === 'list'`）时返回 true；
 * - 其余情况跟随持久化开关 `expandListSetting`。
 */
export function shouldShowOfflineListPanel(input: OfflineListPanelStateInput): boolean {
  if (input.isLive || !input.isOfflineSession) {
    return false;
  }
  if (!Number.isFinite(input.offlineCacheCount) || input.offlineCacheCount <= 0) {
    return false;
  }
  if (input.panelOverride === 'detail') {
    return false;
  }
  if (input.panelOverride === 'list') {
    return true;
  }
  return input.expandListSetting === true;
}

/**
 * 仲裁三点菜单顶部「离线缓存视图切换」动作类型：
 * - 仅在非直播且处于离线缓存播放会话时展示；
 * - 当前处于展开列表态 -> 提供「进入视频详情页」；
 * - 当前处于视频详情态且存在离线缓存 -> 提供「展开全部离线视频」。
 */
export function resolveOfflineMenuViewAction(
  isLive: boolean,
  isOfflineSession: boolean,
  offlineListPanelActive: boolean,
  offlineCacheCount: number
): OfflineMenuViewAction {
  if (isLive || !isOfflineSession) {
    return 'none';
  }
  if (offlineListPanelActive) {
    return 'open_detail';
  }
  return (Number.isFinite(offlineCacheCount) && offlineCacheCount > 0) ? 'open_list' : 'none';
}

/**
 * 仲裁离线播放会话按返回键（左上角返回或系统侧滑）时是否应先退回另一视图而非直接离页：
 * - 开启默认展开离线列表且用户手动从三点菜单进入了视频详情页：按返回先回到离线视频列表；
 * - 关闭默认展开离线列表但用户手动从三点菜单展开了离线列表：按返回先回到视频详情页；
 * - 其余情况不拦截，按原链路退出播放页。
 */
export function resolveOfflinePanelBackStep(
  isLive: boolean,
  isFullscreen: boolean,
  isOfflineSession: boolean,
  expandListSetting: boolean,
  panelOverride: OfflinePanelOverride,
  offlineCacheCount: number
): OfflinePanelBackStepResult {
  if (isLive || isFullscreen || !isOfflineSession) {
    return {
      consumed: false,
      nextOverride: panelOverride,
      returningToList: false,
      toastText: ''
    };
  }
  if (expandListSetting && panelOverride === 'detail' && offlineCacheCount > 0) {
    return {
      consumed: true,
      nextOverride: 'auto',
      returningToList: true,
      toastText: '已返回离线视频列表'
    };
  }
  if (!expandListSetting && panelOverride === 'list') {
    return {
      consumed: true,
      nextOverride: 'auto',
      returningToList: false,
      toastText: '已返回视频详情页'
    };
  }
  return {
    consumed: false,
    nextOverride: panelOverride,
    returningToList: false,
    toastText: ''
  };
}

/** 将全量离线缓存元数据批量转为播放列表 VideoCardItem[]（供切集、连播、全屏列表与小窗共享）。 */
export function buildOfflineExpandedCards(caches: OfflineCacheItem[]): VideoCardItem[] {
  const out: VideoCardItem[] = [];
  for (let i = 0; i < caches.length; i++) {
    out.push(buildVideoCardFromOfflineCache(caches[i]));
  }
  return out;
}

/**
 * 精准匹配当前播放的离线视频在全量离线列表中的索引：
 * 1. 本地沙箱文件路径完全一致优先（最可靠，区分同视频不同清晰度或分 P）；
 * 2. 其次按 (bvid 或 epId) + cid 精确匹配；
 * 3. 再次按 bvid 或 epId 回退匹配；
 * 4. 未命中返回 -1。
 */
export function resolveActiveOfflineCacheIndex(
  caches: OfflineCacheItem[],
  currentBvid: string,
  currentCid: number,
  currentEpId: number,
  activeLocalFilePath: string
): number {
  const len: number = caches.length;
  if (len === 0) {
    return -1;
  }
  const cleanPath: string = normalizeLocalFilePath(activeLocalFilePath);
  if (cleanPath !== '') {
    for (let i = 0; i < len; i++) {
      const itemPath: string = normalizeLocalFilePath(caches[i].filePath);
      if (itemPath !== '' && itemPath === cleanPath) {
        return i;
      }
    }
  }
  const cleanBvid: string = currentBvid.trim();
  const cleanCid: number = Number.isFinite(currentCid) && currentCid > 0 ? Math.floor(currentCid) : 0;
  const cleanEpId: number = Number.isFinite(currentEpId) && currentEpId > 0 ? Math.floor(currentEpId) : 0;

  if (cleanCid > 0 && (cleanBvid !== '' || cleanEpId > 0)) {
    for (let i = 0; i < len; i++) {
      const it: OfflineCacheItem = caches[i];
      if (it.cid !== cleanCid) {
        continue;
      }
      if ((cleanBvid !== '' && it.bvid === cleanBvid) ||
        (cleanEpId > 0 && ((it.epId ?? 0) === cleanEpId || it.bvid === ('ep' + String(cleanEpId))))) {
        return i;
      }
    }
  }

  if (cleanBvid !== '' || cleanEpId > 0) {
    for (let i = 0; i < len; i++) {
      const it: OfflineCacheItem = caches[i];
      if ((cleanBvid !== '' && it.bvid === cleanBvid) ||
        (cleanEpId > 0 && ((it.epId ?? 0) === cleanEpId || it.bvid === ('ep' + String(cleanEpId))))) {
        return i;
      }
    }
  }

  if (cleanCid > 0) {
    for (let i = 0; i < len; i++) {
      if (caches[i].cid === cleanCid) {
        return i;
      }
    }
  }
  return -1;
}

/**
 * 离线缓存同步后按需构建完整离线播放队列（供 PlayerPage 薄委托，防止巨石页膨胀）：
 * - 仅在非直播、要求展开队列、存在离线缓存且当前无非离线外部队列时替换为 `'offline'` 全量离线列表。
 */
export function resolveOfflineExpandedPlaylistSync(
  syncPlaylistWhenExpanded: boolean,
  isLive: boolean,
  caches: OfflineCacheItem[],
  existingPlaylistCount: number,
  existingPlaylistKind: string,
  currentBvid: string,
  currentCid: number,
  currentEpId: number,
  activeLocalFilePath: string,
  fallbackIdx: number
): OfflinePlaylistSyncOutcome {
  if (!syncPlaylistWhenExpanded || isLive || caches.length === 0 ||
    (existingPlaylistCount > 0 && existingPlaylistKind !== 'offline')) {
    return { shouldReplacePlaylist: false, cards: [], activeIdx: fallbackIdx };
  }
  const cards: VideoCardItem[] = buildOfflineExpandedCards(caches);
  const matchedIdx: number = resolveActiveOfflineCacheIndex(
    caches,
    currentBvid,
    currentCid,
    currentEpId,
    activeLocalFilePath
  );
  const activeIdx: number = matchedIdx >= 0
    ? matchedIdx
    : (fallbackIdx >= 0 && fallbackIdx < cards.length ? fallbackIdx : 0);
  return {
    shouldReplacePlaylist: true,
    cards: cards,
    activeIdx: activeIdx
  };
}

function buildFolderNameLookup(folders: OfflineCacheFolder[]): Map<string, string> {
  const map: Map<string, string> = new Map<string, string>();
  for (let i = 0; i < folders.length; i++) {
    const f: OfflineCacheFolder = folders[i];
    if (f.id !== '' && f.name !== '') {
      map.set(f.id, f.name);
    }
  }
  return map;
}

/** 离线列表单条展示标题：若同视频多 P 存在分 P 标题，拼接完整辨识信息避免多 P 撞名。 */
export function resolveOfflineListItemTitle(item: OfflineCacheItem): string {
  const base: string = item.title.trim();
  const partTitle: string = (item.partTitle ?? '').trim();
  const partIdx: number = (item.partIndex ?? 0) > 0 ? Math.floor(item.partIndex ?? 0) : 0;
  if (partTitle !== '' && partTitle !== base && base.indexOf(partTitle) < 0) {
    return partIdx > 0 ? ('P' + String(partIdx) + ' ' + partTitle + ' · ' + base) : (partTitle + ' · ' + base);
  }
  return base !== '' ? base : item.bvid;
}

/**
 * 增量构建离线视频列表展示项（保留引用复用，避免每次进度刷新引发 LazyForEach 整表重建）。
 */
export function buildStableOfflineExpandedEntries(
  prev: OfflineExpandedListEntry[],
  caches: OfflineCacheItem[],
  folders: OfflineCacheFolder[],
  activeIdx: number,
  reverseOrder: boolean
): OfflineExpandedListEntry[] {
  const total: number = caches.length;
  const folderMap: Map<string, string> = buildFolderNameLookup(folders);
  const prefix: string = reverseOrder ? 'd_' : 'a_';
  const out: OfflineExpandedListEntry[] = new Array<OfflineExpandedListEntry>(total);
  const canReuse: boolean = prev.length === total;

  for (let pos = 0; pos < total; pos++) {
    const origIdx: number = reverseOrder ? (total - 1 - pos) : pos;
    const c: OfflineCacheItem = caches[origIdx];
    const active: boolean = origIdx === activeIdx;
    const stableId: string = 'offl_' + prefix + c.bvid + '_' + String(c.cid);
    const key: string = stableId + '_' + (active ? '1' : '0');
    const displayTitle: string = resolveOfflineListItemTitle(c);
    const fid: string = c.folderId ?? '';
    const folderName: string = fid !== '' ? (folderMap.get(fid) ?? '') : '';
    if (canReuse) {
      const old: OfflineExpandedListEntry = prev[pos];
      if (old.key === key &&
        old.stableId === stableId &&
        old.origIdx === origIdx &&
        old.active === active &&
        old.displayTitle === displayTitle &&
        old.folderName === folderName &&
        old.cache.bvid === c.bvid &&
        old.cache.cid === c.cid &&
        old.cache.cover === c.cover &&
        old.cache.ownerName === c.ownerName &&
        old.cache.qualityLabel === c.qualityLabel &&
        old.cache.sizeBytes === c.sizeBytes &&
        old.cache.durationSec === c.durationSec &&
        old.cache.filePath === c.filePath) {
        out[pos] = old;
        continue;
      }
    }
    out[pos] = {
      cache: c,
      card: buildVideoCardFromOfflineCache(c),
      origIdx: origIdx,
      active: active,
      stableId: stableId,
      key: key,
      displayTitle: displayTitle,
      folderName: folderName
    };
  }
  return out;
}

/** 汇总离线缓存列表总大小（字节）。 */
export function computeOfflineCachesTotalBytes(caches: OfflineCacheItem[]): number {
  let total: number = 0;
  for (let i = 0; i < caches.length; i++) {
    const sz: number = caches[i].sizeBytes;
    if (Number.isFinite(sz) && sz > 0) {
      total += sz;
    }
  }
  return total;
}

/** 多端响应式列数：手机与宽屏左右分栏右栏保持单列；折叠屏展开态/平板竖屏下方宽区自动 2 列提升信息密度。 */
export function resolveOfflineListColumns(panelWinW: number, wideSplit: boolean): number {
  if (wideSplit) {
    return 1;
  }
  const safeW: number = Number.isFinite(panelWinW) && panelWinW > 0 ? panelWinW : 390;
  return safeW >= 640 ? 2 : 1;
}

/** 计算离线列表顶栏（沉浸 Tabs 宿主）高度（vp），与内容顶部留白严格对齐零遮挡。 */
export function resolveOfflineListHeaderHeightVp(headerTopPadVp: number): number {
  const safeTop: number = Number.isFinite(headerTopPadVp) && headerTopPadVp > 0 ? headerTopPadVp : 0;
  return safeTop + 46;
}

export function resolveOfflineListContentTopPadVp(immersive: boolean, headerTopPadVp: number): number {
  if (!immersive) {
    return 10;
  }
  const safeTop: number = Number.isFinite(headerTopPadVp) && headerTopPadVp > 0 ? headerTopPadVp : 0;
  return safeTop + 52;
}

/** 格式化离线列表顶栏计数标签（如 2/8 或 共 8 个）。 */
export function formatOfflineListCountBadge(activeIdx: number, total: number): string {
  if (!Number.isFinite(total) || total <= 0) {
    return '';
  }
  const safeTotal: number = Math.floor(total);
  if (Number.isFinite(activeIdx) && activeIdx >= 0 && activeIdx < safeTotal) {
    return String(Math.floor(activeIdx) + 1) + '/' + String(safeTotal);
  }
  return '共 ' + String(safeTotal) + ' 个';
}

export function formatOfflinePlayExpandListSubtitle(compact: boolean): string {
  if (compact) {
    return '开启后播放离线缓存时下方直接展开全部离线视频，视频详情页从三点菜单进入（默认关闭，保留原详情页）';
  }
  return '开启后播放离线缓存视频时对齐官方 / PiliPlus，下方直接展开全部离线视频列表自由切换，视频详情页由三点菜单手动进入；关闭则保持原版视频详情页与底部折叠列表条';
}

export function formatOfflinePlayExpandListToast(enabled: boolean): string {
  return enabled
    ? '已开启：离线播放下方默认展开全部离线视频'
    : '已关闭：离线播放恢复默认显示视频详情页';
}

export function formatOfflinePanelSwitchToast(
  targetMode: 'detail' | 'list',
  expandListSetting: boolean
): string {
  if (targetMode === 'detail') {
    return expandListSetting
      ? '已进入视频详情页，按返回键可回到离线列表'
      : '已返回视频详情页';
  }
  return '已展开全部离线视频';
}
