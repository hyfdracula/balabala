import { PlayerPlaylistKind, VideoCardItem } from '../../common/Types';

/**
 * 播放页外部播放列表（稍后再看 / 收藏夹 / UP 合集 / 离线缓存 / 听单续看）纯逻辑规则模块（零 SDK 依赖，可单测）：
 * - 统一管理播放列表标题与分类徽标解析、当前播放项索引对齐（兼容跨相关推荐跳转与返回恢复）、
 *   倒序展示映射、安全移出队列索引修正、循环模式轮切、底部悬浮条显隐与底部列表/悬浮球避让几何。
 */

export const PLAYER_PLAYLIST_BAR_HEIGHT_VP: number = 48;
export const PLAYER_PLAYLIST_BAR_BOTTOM_GAP_VP: number = 10;
export const PLAYER_PLAYLIST_BAR_CLEARANCE_VP: number = PLAYER_PLAYLIST_BAR_HEIGHT_VP + PLAYER_PLAYLIST_BAR_BOTTOM_GAP_VP + 12;
export const PLAYER_PLAYLIST_BAR_FAB_LIFT_VP: number = PLAYER_PLAYLIST_BAR_HEIGHT_VP + PLAYER_PLAYLIST_BAR_BOTTOM_GAP_VP + 8;

const PLAYLIST_LOOP_CYCLE: string[] = ['list', 'reverse', 'random', 'single', 'pause'];

export interface PlayerPlaylistEntry {
  item: VideoCardItem;
  origIdx: number;
  active: boolean;
  stableId: string;
  key: string;
}

export interface PlayerPlaylistBarVisibilityInput {
  isLive: boolean;
  isFullscreen: boolean;
  playlistCount: number;
}

export interface PlayerPlaylistRemovalResult {
  removed: boolean;
  removedIndex: number;
  removedCurrent: boolean;
  nextItems: VideoCardItem[];
  nextIdx: number;
}

export function normalizePlayerPlaylistKind(raw?: string): PlayerPlaylistKind {
  if (raw === 'watch_later' || raw === 'favorite' || raw === 'collection' || raw === 'offline' || raw === 'custom') {
    return raw;
  }
  return 'custom';
}

export function resolvePlaylistDisplayTitle(rawTitle?: string, kind?: PlayerPlaylistKind): string {
  const clean: string = rawTitle !== undefined ? rawTitle.trim() : '';
  if (clean !== '') {
    return clean;
  }
  if (kind === 'watch_later') {
    return '稍后再看';
  }
  if (kind === 'favorite') {
    return '我的收藏';
  }
  if (kind === 'collection') {
    return '合集列表';
  }
  if (kind === 'offline') {
    return '离线缓存';
  }
  return '播放列表';
}

export function resolvePlaylistKindBadge(kind?: PlayerPlaylistKind): string {
  if (kind === 'watch_later') {
    return '稍后再看';
  }
  if (kind === 'favorite') {
    return '收藏夹';
  }
  if (kind === 'collection') {
    return '合集';
  }
  if (kind === 'offline') {
    return '离线';
  }
  return '列表';
}

export function shouldShowPlaylistKindBadge(rawTitle?: string, kind?: PlayerPlaylistKind): boolean {
  const title: string = resolvePlaylistDisplayTitle(rawTitle, kind);
  const badge: string = resolvePlaylistKindBadge(kind);
  return badge !== '' && badge !== title;
}

export function playlistItemIdentityKey(item: VideoCardItem): string {
  const bv: string = item.bvid !== undefined ? item.bvid.trim() : '';
  const cid: number = item.cid > 0 ? Math.floor(item.cid) : 0;
  if (bv !== '') {
    return cid > 0 ? ('bv:' + bv + ':' + String(cid)) : ('bv:' + bv);
  }
  if (item.aid > 0) {
    return cid > 0 ? ('av:' + String(Math.floor(item.aid)) + ':' + String(cid)) : ('av:' + String(Math.floor(item.aid)));
  }
  const id: string = item.id !== undefined ? item.id.trim() : '';
  return id !== '' ? ('id:' + id) : '';
}

function playlistItemMatchesVideo(
  item: VideoCardItem,
  bvid: string,
  aid: number,
  cid: number,
  requireCid: boolean
): boolean {
  const itemBv: string = item.bvid !== undefined ? item.bvid.trim() : '';
  const cleanBv: string = bvid.trim();
  const bvMatched: boolean = cleanBv !== '' && itemBv !== '' && itemBv === cleanBv;
  const aidMatched: boolean = aid > 0 && item.aid > 0 && Math.floor(item.aid) === Math.floor(aid);
  if (!bvMatched && !aidMatched) {
    return false;
  }
  if (requireCid && cid > 0 && item.cid > 0) {
    return Math.floor(item.cid) === Math.floor(cid);
  }
  return true;
}

/**
 * 解析当前播放视频在外部播放列表中的真实索引：
 * 1. 优先校验 hintIdx（保证同一视频多 P 离线条目或重复项仍精确定位在原槽位）；
 * 2. 其次全量精确匹配 bvid/aid + cid；
 * 3. 再回退按 bvid/aid 匹配（兼容仅传 bvid 未填 cid 的列表项）；
 * 4. 若当前视频已跳离外部列表（如点击了列表外相关推荐），返回 -1 避免错误高亮与误切回旧列表。
 */
export function resolveActivePlaylistIndex(
  items: VideoCardItem[],
  currentBvid: string,
  currentAid: number,
  currentCid: number,
  hintIdx: number
): number {
  const len: number = items.length;
  if (len === 0) {
    return -1;
  }
  const cleanBv: string = currentBvid.trim();
  const cleanAid: number = currentAid > 0 ? Math.floor(currentAid) : 0;
  const cleanCid: number = currentCid > 0 ? Math.floor(currentCid) : 0;
  if (cleanBv === '' && cleanAid <= 0) {
    return hintIdx >= 0 && hintIdx < len ? Math.floor(hintIdx) : 0;
  }
  const safeHint: number = Number.isFinite(hintIdx) ? Math.floor(hintIdx) : -1;
  if (safeHint >= 0 && safeHint < len &&
    playlistItemMatchesVideo(items[safeHint], cleanBv, cleanAid, cleanCid, true)) {
    return safeHint;
  }
  if (cleanCid > 0) {
    for (let i = 0; i < len; i++) {
      if (playlistItemMatchesVideo(items[i], cleanBv, cleanAid, cleanCid, true)) {
        return i;
      }
    }
  }
  if (safeHint >= 0 && safeHint < len &&
    playlistItemMatchesVideo(items[safeHint], cleanBv, cleanAid, 0, false)) {
    return safeHint;
  }
  for (let i = 0; i < len; i++) {
    if (playlistItemMatchesVideo(items[i], cleanBv, cleanAid, 0, false)) {
      return i;
    }
  }
  return -1;
}

export function formatPlaylistProgressText(activeIdx: number, total: number): string {
  if (total <= 0) {
    return '';
  }
  if (activeIdx >= 0 && activeIdx < total) {
    return String(activeIdx + 1) + '/' + String(total);
  }
  return '共 ' + String(total) + ' 个';
}

export function formatPlaylistFsBadgeText(activeIdx: number, total: number, compact: boolean): string {
  if (compact || total <= 0) {
    return '列表';
  }
  if (activeIdx >= 0 && activeIdx < total) {
    return '列表 ' + String(activeIdx + 1) + '/' + String(total);
  }
  return '列表 ' + String(total);
}

export function shouldShowPlayerPlaylistBar(input: PlayerPlaylistBarVisibilityInput): boolean {
  return !input.isLive && !input.isFullscreen && input.playlistCount > 0;
}

export function resolvePlayerPlaylistBottomClearanceVp(barVisible: boolean): number {
  return barVisible ? PLAYER_PLAYLIST_BAR_CLEARANCE_VP : 0;
}

export function resolvePlayerFabLiftForPlaylistBar(fabKind: string, introBarVisible: boolean): number {
  return fabKind === 'quick' && introBarVisible ? PLAYER_PLAYLIST_BAR_FAB_LIFT_VP : 0;
}

export function cyclePlaylistLoopMode(currentMode: string): string {
  const idx: number = PLAYLIST_LOOP_CYCLE.indexOf(currentMode);
  if (idx < 0) {
    return PLAYLIST_LOOP_CYCLE[0];
  }
  return PLAYLIST_LOOP_CYCLE[(idx + 1) % PLAYLIST_LOOP_CYCLE.length];
}

export function resolvePlaylistStepTarget(
  total: number,
  activeIdx: number,
  direction: number,
  loopMode: string
): number {
  if (total <= 1 || direction === 0) {
    return -1;
  }
  const step: number = direction > 0 ? 1 : -1;
  if (activeIdx < 0 || activeIdx >= total) {
    return step > 0 ? 0 : (total - 1);
  }
  const candidate: number = activeIdx + step;
  if (candidate >= 0 && candidate < total) {
    return candidate;
  }
  if (loopMode === 'list' || loopMode === 'reverse') {
    return step > 0 ? 0 : (total - 1);
  }
  return -1;
}

export function buildStablePlaylistEntries(
  prev: PlayerPlaylistEntry[],
  items: VideoCardItem[],
  activeIdx: number,
  reverseOrder: boolean
): PlayerPlaylistEntry[] {
  const total: number = items.length;
  const prefix: string = reverseOrder ? 'd_' : 'a_';
  const out: PlayerPlaylistEntry[] = new Array<PlayerPlaylistEntry>(total);
  const canReuse: boolean = prev.length === total;
  for (let pos = 0; pos < total; pos++) {
    const origIdx: number = reverseOrder ? (total - 1 - pos) : pos;
    const it: VideoCardItem = items[origIdx];
    const active: boolean = origIdx === activeIdx;
    const stableId: string = 'pl_' + prefix + String(origIdx) + '_' + (it.bvid !== '' ? it.bvid : String(it.aid)) + '_' + String(it.cid);
    const key: string = stableId + '_' + (active ? '1' : '0');
    if (canReuse) {
      const old: PlayerPlaylistEntry = prev[pos];
      if (old.key === key && old.stableId === stableId && old.origIdx === origIdx && old.active === active &&
        old.item.bvid === it.bvid && old.item.aid === it.aid && old.item.cid === it.cid &&
        old.item.title === it.title && old.item.cover === it.cover &&
        old.item.ownerName === it.ownerName && old.item.duration === it.duration &&
        old.item.viewCount === it.viewCount) {
        out[pos] = old;
        continue;
      }
    }
    out[pos] = {
      item: it,
      origIdx: origIdx,
      active: active,
      stableId: stableId,
      key: key
    };
  }
  return out;
}

/**
 * 从当前外部播放列表安全移除指定视频（按实时标识查找而非过时下标，防并发删除错位）：
 * - 移除当前项之前的项：当前索引前移 1 位，保持高亮不变；
 * - 移除当前项之后的项：当前索引保持不变；
 * - 移除当前正在播放的项：不打断当前视频播放，将列表高亮置为 -1 交由用户继续观看或另选条目。
 */
export function removePlaylistItemByKey(
  items: VideoCardItem[],
  currentIdx: number,
  targetBvid: string,
  targetAid: number,
  targetCid: number = 0
): PlayerPlaylistRemovalResult {
  const len: number = items.length;
  if (len === 0) {
    return { removed: false, removedIndex: -1, removedCurrent: false, nextItems: items, nextIdx: currentIdx };
  }
  let removeIdx: number = -1;
  const cleanBv: string = targetBvid.trim();
  const cleanAid: number = targetAid > 0 ? Math.floor(targetAid) : 0;
  const cleanCid: number = targetCid > 0 ? Math.floor(targetCid) : 0;
  if (cleanCid > 0) {
    for (let i = 0; i < len; i++) {
      if (playlistItemMatchesVideo(items[i], cleanBv, cleanAid, cleanCid, true)) {
        removeIdx = i;
        break;
      }
    }
  }
  if (removeIdx < 0) {
    for (let i = 0; i < len; i++) {
      if (playlistItemMatchesVideo(items[i], cleanBv, cleanAid, 0, false)) {
        removeIdx = i;
        break;
      }
    }
  }
  if (removeIdx < 0) {
    return { removed: false, removedIndex: -1, removedCurrent: false, nextItems: items, nextIdx: currentIdx };
  }
  const nextItems: VideoCardItem[] = [];
  for (let i = 0; i < len; i++) {
    if (i !== removeIdx) {
      nextItems.push(items[i]);
    }
  }
  let nextIdx: number = currentIdx;
  const removedCurrent: boolean = removeIdx === currentIdx;
  if (removedCurrent) {
    nextIdx = -1;
  } else if (currentIdx > removeIdx) {
    nextIdx = currentIdx - 1;
  }
  if (nextIdx >= nextItems.length) {
    nextIdx = nextItems.length - 1;
  }
  return {
    removed: true,
    removedIndex: removeIdx,
    removedCurrent: removedCurrent,
    nextItems: nextItems,
    nextIdx: nextIdx
  };
}
export function isSamePlaylistItemTarget(
  item: VideoCardItem,
  origIdx: number,
  activeIdx: number,
  currentBvid: string,
  currentAid: number,
  currentCid: number
): boolean {
  if (origIdx !== activeIdx) {
    return false;
  }
  const matched: boolean = (item.bvid !== '' && item.bvid === currentBvid) || (item.aid > 0 && item.aid === currentAid);
  return matched && (item.cid <= 0 || item.cid === currentCid);
}
