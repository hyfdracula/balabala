import { VideoCardItem } from '../../common/Types';
import { avToBv, bvToAv } from '../../core/net/Md5';

/**
 * UP 主空间「当前播放视频高亮与自动定位」纯逻辑规则（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 统一归一化当前播放目标（BV/AV 双向补全，兼容点播 / Story 竖屏连刷 / 听视频 / 应用内小窗）；
 * - 精确计算多列（1/2/3 列）与头部槽位（合集筛选胶囊、排序栏、上方加载更新条）下的 ListItem 目标下标；
 * - 协调外层 Scroll 吸顶与内层 List 落位、游标定位窗口无缝拼接（命中首屏重叠时自动合拢回顶）、
 *   以及视口外「定位当前播放」悬浮胶囊显隐判定。
 */

export interface UpSpacePlayingTarget {
  bvid: string;
  aid: number;
}

export interface UpSpaceLocateRowTarget {
  flatIdx: number;
  rowIdx: number;
  listIdx: number;
}

export interface UpSpaceMergedVideoWindow {
  items: VideoCardItem[];
  hasPrev: boolean;
  hasMore: boolean;
  firstAid: number;
  lastAid: number;
  bridgedToTop: boolean;
}

export interface UpSpacePrependResult {
  items: VideoCardItem[];
  addedCount: number;
  hasPrev: boolean;
  firstAid: number;
  bridgedToTop: boolean;
}

export interface UpSpaceAppendResult {
  items: VideoCardItem[];
  addedCount: number;
  lastAid: number;
}

export interface UpSpaceLocatePillInput {
  activeTab: string;
  hasTarget: boolean;
  targetNotInArchive: boolean;
  hasCollectionFilter: boolean;
  hasActiveCollection: boolean;
  searchKeyword: string;
  loadedItems: VideoCardItem[];
  targetBvid: string;
  targetAid: number;
  cols: number;
  leadingCount: number;
  visibleStart: number;
  visibleEnd: number;
  outerDocked: boolean;
  loading: boolean;
}

export const UP_SPACE_COLLECTION_LOCATE_MAX_EXTRA_PAGES: number = 2;

export function normalizeUpSpacePlayingTarget(
  rawBvid?: string,
  rawAid?: number
): UpSpacePlayingTarget {
  let bvid: string = rawBvid !== undefined ? rawBvid.trim() : '';
  let aid: number = (rawAid !== undefined && Number.isFinite(rawAid) && rawAid > 0)
    ? Math.floor(rawAid)
    : 0;
  if (bvid !== '' && !bvid.startsWith('BV1')) {
    bvid = '';
  }
  if (aid <= 0 && bvid !== '') {
    const derivedAid: number = bvToAv(bvid);
    if (Number.isFinite(derivedAid) && derivedAid > 0) {
      aid = Math.floor(derivedAid);
    }
  }
  if (bvid === '' && aid > 0) {
    const derivedBv: string = avToBv(aid);
    if (derivedBv.startsWith('BV1')) {
      bvid = derivedBv;
    }
  }
  return { bvid: bvid, aid: aid };
}

export function hasUpSpacePlayingTarget(target: UpSpacePlayingTarget): boolean {
  return target.bvid !== '' || target.aid > 0;
}

export function isUpSpacePlayingTargetEqual(a: UpSpacePlayingTarget, b: UpSpacePlayingTarget): boolean {
  return a.bvid === b.bvid && a.aid === b.aid;
}

export function isUpSpacePlayingAuthorMatch(
  targetMid: number,
  ownerMid: number,
  staffMids: readonly number[]
): boolean {
  if (!Number.isFinite(targetMid) || targetMid <= 0) {
    return false;
  }
  const cleanTarget: number = Math.floor(targetMid);
  if (!Number.isFinite(ownerMid) || ownerMid <= 0) {
    return true;
  }
  if (cleanTarget === Math.floor(ownerMid)) {
    return true;
  }
  for (let i = 0; i < staffMids.length; i++) {
    if (Number.isFinite(staffMids[i]) && Math.floor(staffMids[i]) === cleanTarget) {
      return true;
    }
  }
  return false;
}

export function resolveUpSpaceEffectivePlayingTarget(
  routeBvid: string | undefined,
  routeAid: number | undefined,
  spaceMid: number,
  pipBvid: string | undefined,
  pipAid: number | undefined,
  pipOwnerMid: number,
  pipIsLive: boolean,
  audioActive: boolean,
  audioBvid: string | undefined,
  audioAid: number | undefined,
  audioArtistMid: number
): UpSpacePlayingTarget {
  const fromRoute: UpSpacePlayingTarget = normalizeUpSpacePlayingTarget(routeBvid, routeAid);
  if (hasUpSpacePlayingTarget(fromRoute)) {
    return fromRoute;
  }
  const cleanSpaceMid: number = Number.isFinite(spaceMid) && spaceMid > 0 ? Math.floor(spaceMid) : 0;
  if (!pipIsLive && cleanSpaceMid > 0 && Number.isFinite(pipOwnerMid) && Math.floor(pipOwnerMid) === cleanSpaceMid) {
    const fromPip: UpSpacePlayingTarget = normalizeUpSpacePlayingTarget(pipBvid, pipAid);
    if (hasUpSpacePlayingTarget(fromPip)) {
      return fromPip;
    }
  }
  if (audioActive && cleanSpaceMid > 0 && Number.isFinite(audioArtistMid) && Math.floor(audioArtistMid) === cleanSpaceMid) {
    const fromAudio: UpSpacePlayingTarget = normalizeUpSpacePlayingTarget(audioBvid, audioAid);
    if (hasUpSpacePlayingTarget(fromAudio)) {
      return fromAudio;
    }
  }
  return { bvid: '', aid: 0 };
}

export function resolveUpSpaceLiveSyncTarget(
  current: UpSpacePlayingTarget,
  spaceMid: number,
  pipBvid: string | undefined,
  pipAid: number | undefined,
  pipOwnerMid: number,
  pipIsLive: boolean,
  audioActive: boolean,
  audioBvid: string | undefined,
  audioAid: number | undefined,
  audioArtistMid: number
): UpSpacePlayingTarget {
  const cleanSpaceMid: number = Number.isFinite(spaceMid) && spaceMid > 0 ? Math.floor(spaceMid) : 0;
  if (!pipIsLive && cleanSpaceMid > 0 && Number.isFinite(pipOwnerMid) && Math.floor(pipOwnerMid) === cleanSpaceMid) {
    const fromPip: UpSpacePlayingTarget = normalizeUpSpacePlayingTarget(pipBvid, pipAid);
    if (hasUpSpacePlayingTarget(fromPip)) {
      return fromPip;
    }
  }
  if (audioActive && cleanSpaceMid > 0 && Number.isFinite(audioArtistMid) && Math.floor(audioArtistMid) === cleanSpaceMid) {
    const fromAudio: UpSpacePlayingTarget = normalizeUpSpacePlayingTarget(audioBvid, audioAid);
    if (hasUpSpacePlayingTarget(fromAudio)) {
      return fromAudio;
    }
  }
  return current;
}

export function isMatchingUpSpacePlayingVideo(
  item: VideoCardItem | null | undefined,
  targetBvid: string,
  targetAid: number
): boolean {
  if (item === null || item === undefined || item.isLive) {
    return false;
  }
  if (targetBvid !== '' && item.bvid !== '' && item.bvid === targetBvid) {
    return true;
  }
  if (targetAid > 0 && Number.isFinite(item.aid) && item.aid > 0 && Math.floor(item.aid) === Math.floor(targetAid)) {
    return true;
  }
  return false;
}

export function findUpSpacePlayingVideoIndex(
  items: VideoCardItem[],
  targetBvid: string,
  targetAid: number
): number {
  if (targetBvid === '' && targetAid <= 0) {
    return -1;
  }
  for (let i = 0; i < items.length; i++) {
    if (isMatchingUpSpacePlayingVideo(items[i], targetBvid, targetAid)) {
      return i;
    }
  }
  return -1;
}

export function resolveUpSpaceVideoLeadingCount(
  hasCollectionChips: boolean,
  hasLoadPrevBanner: boolean
): number {
  return (hasCollectionChips ? 1 : 0) + 1 + (hasLoadPrevBanner ? 1 : 0);
}

export function resolveUpSpacePlayingRowTarget(
  flatIdx: number,
  cols: number,
  leadingListItems: number
): UpSpaceLocateRowTarget {
  if (!Number.isFinite(flatIdx) || flatIdx < 0) {
    return { flatIdx: -1, rowIdx: -1, listIdx: -1 };
  }
  const safeFlat: number = Math.floor(flatIdx);
  const safeCols: number = Number.isFinite(cols) && cols > 0 ? Math.floor(cols) : 1;
  const safeLeading: number = Number.isFinite(leadingListItems) && leadingListItems > 0
    ? Math.floor(leadingListItems)
    : 0;
  const rowIdx: number = Math.floor(safeFlat / safeCols);
  return {
    flatIdx: safeFlat,
    rowIdx: rowIdx,
    listIdx: safeLeading + rowIdx
  };
}

/**
 * 判定自动定位时是否需要先将外层 Scroll 吸顶：
 * - 第 0 行且无上方「加载更新投稿」横幅时保留 UP 主资料卡可见，不做多余上推；
 * - 第 1 行及以上（或游标定位存在上方更新投稿横幅）一律吸顶外层 Scroll，避免内层 List 底部被屏幕裁切。
 */
export function shouldDockOuterForUpSpaceLocate(
  rowIdx: number,
  hasLoadPrevBanner: boolean
): boolean {
  if (!Number.isFinite(rowIdx) || rowIdx < 0) {
    return false;
  }
  if (hasLoadPrevBanner) {
    return true;
  }
  return Math.floor(rowIdx) >= 1;
}

export function shouldAttemptUpSpaceCursorLocate(
  target: UpSpacePlayingTarget,
  page1Items: VideoCardItem[],
  page1HasMore: boolean,
  sortBy: string,
  searchKeyword: string,
  hasCollectionFilter: boolean,
  alreadyNotFound: boolean
): boolean {
  if (!hasUpSpacePlayingTarget(target) || target.aid <= 0 || alreadyNotFound) {
    return false;
  }
  if (hasCollectionFilter || searchKeyword.trim() !== '') {
    return false;
  }
  if (sortBy !== 'pubdate' && sortBy !== 'click') {
    return false;
  }
  if (!page1HasMore) {
    return false;
  }
  return findUpSpacePlayingVideoIndex(page1Items, target.bvid, target.aid) < 0;
}

function videoDedupKey(v: VideoCardItem): string {
  if (v.bvid !== '') {
    return 'b:' + v.bvid;
  }
  if (Number.isFinite(v.aid) && v.aid > 0) {
    return 'a:' + String(Math.floor(v.aid));
  }
  return 'i:' + v.id;
}

function findFirstPositiveAid(items: VideoCardItem[]): number {
  for (let i = 0; i < items.length; i++) {
    if (Number.isFinite(items[i].aid) && items[i].aid > 0) {
      return Math.floor(items[i].aid);
    }
  }
  return 0;
}

function findLastPositiveAid(items: VideoCardItem[]): number {
  for (let i = items.length - 1; i >= 0; i--) {
    if (Number.isFinite(items[i].aid) && items[i].aid > 0) {
      return Math.floor(items[i].aid);
    }
  }
  return 0;
}

function findPage1BridgePrefixLen(
  page1Items: VideoCardItem[],
  windowItems: VideoCardItem[]
): number {
  if (page1Items.length === 0 || windowItems.length === 0) {
    return -1;
  }
  const page1Pos: Map<string, number> = new Map<string, number>();
  for (let i = 0; i < page1Items.length; i++) {
    const k: string = videoDedupKey(page1Items[i]);
    if (!page1Pos.has(k)) {
      page1Pos.set(k, i);
    }
  }
  for (let j = 0; j < windowItems.length; j++) {
    const idx: number | undefined = page1Pos.get(videoDedupKey(windowItems[j]));
    if (idx !== undefined) {
      return idx;
    }
  }
  return -1;
}

/**
 * 合并游标定位结果（前序一页 `prevItems` + 定位页 `locItems`），并在与首屏 `page1Items` 存在重叠时
 * 自动无缝拼接至第 0 条并清除 `hasPrev`，消除断层与冗余「加载更新投稿」按钮。
 */
export function mergeUpSpaceCursorLocatedWindow(
  page1Items: VideoCardItem[],
  prevItems: VideoCardItem[],
  prevHasPrev: boolean,
  locItems: VideoCardItem[],
  locHasNext: boolean,
  allowBridgePage1: boolean
): UpSpaceMergedVideoWindow {
  const combined: VideoCardItem[] = [];
  const seen: Set<string> = new Set<string>();
  const rawWindow: VideoCardItem[] = [];
  for (let i = 0; i < prevItems.length; i++) {
    rawWindow.push(prevItems[i]);
  }
  for (let i = 0; i < locItems.length; i++) {
    rawWindow.push(locItems[i]);
  }

  let bridgedToTop: boolean = false;
  if (allowBridgePage1 && page1Items.length > 0 && rawWindow.length > 0) {
    const overlapIdx: number = findPage1BridgePrefixLen(page1Items, rawWindow);
    if (overlapIdx >= 0) {
      bridgedToTop = true;
      for (let i = 0; i < overlapIdx; i++) {
        const it: VideoCardItem = page1Items[i];
        const k: string = videoDedupKey(it);
        if (!seen.has(k)) {
          seen.add(k);
          combined.push(it);
        }
      }
    }
  }
  for (let i = 0; i < rawWindow.length; i++) {
    const it: VideoCardItem = rawWindow[i];
    const k: string = videoDedupKey(it);
    if (!seen.has(k)) {
      seen.add(k);
      combined.push(it);
    }
  }

  return {
    items: combined,
    hasPrev: bridgedToTop ? false : prevHasPrev,
    hasMore: locHasNext,
    firstAid: findFirstPositiveAid(combined),
    lastAid: findLastPositiveAid(combined),
    bridgedToTop: bridgedToTop
  };
}

export function prependUpSpaceCursorPrevPage(
  existingItems: VideoCardItem[],
  prevItems: VideoCardItem[],
  prevHasPrev: boolean,
  page1Snapshot: VideoCardItem[],
  allowBridgePage1: boolean
): UpSpacePrependResult {
  const existingKeys: Set<string> = new Set<string>();
  for (let i = 0; i < existingItems.length; i++) {
    existingKeys.add(videoDedupKey(existingItems[i]));
  }

  const prefix: VideoCardItem[] = [];
  const prefixSeen: Set<string> = new Set<string>();
  let bridgedToTop: boolean = false;

  if (allowBridgePage1 && page1Snapshot.length > 0 && prevItems.length > 0) {
    const overlapIdx: number = findPage1BridgePrefixLen(page1Snapshot, prevItems);
    if (overlapIdx >= 0) {
      bridgedToTop = true;
      for (let i = 0; i < overlapIdx; i++) {
        const it: VideoCardItem = page1Snapshot[i];
        const k: string = videoDedupKey(it);
        if (!existingKeys.has(k) && !prefixSeen.has(k)) {
          prefixSeen.add(k);
          prefix.push(it);
        }
      }
    }
  }

  for (let i = 0; i < prevItems.length; i++) {
    const it: VideoCardItem = prevItems[i];
    const k: string = videoDedupKey(it);
    if (!existingKeys.has(k) && !prefixSeen.has(k)) {
      prefixSeen.add(k);
      prefix.push(it);
    }
  }

  const merged: VideoCardItem[] = [];
  for (let i = 0; i < prefix.length; i++) {
    merged.push(prefix[i]);
  }
  for (let i = 0; i < existingItems.length; i++) {
    merged.push(existingItems[i]);
  }

  const nextHasPrev: boolean = bridgedToTop ? false : (prevHasPrev && prefix.length > 0);
  return {
    items: merged,
    addedCount: prefix.length,
    hasPrev: nextHasPrev,
    firstAid: findFirstPositiveAid(merged),
    bridgedToTop: bridgedToTop
  };
}

export function appendUpSpaceUniqueVideos(
  existingItems: VideoCardItem[],
  incomingItems: VideoCardItem[]
): UpSpaceAppendResult {
  const seen: Set<string> = new Set<string>();
  const merged: VideoCardItem[] = [];
  for (let i = 0; i < existingItems.length; i++) {
    seen.add(videoDedupKey(existingItems[i]));
    merged.push(existingItems[i]);
  }
  let added: number = 0;
  for (let i = 0; i < incomingItems.length; i++) {
    const it: VideoCardItem = incomingItems[i];
    const k: string = videoDedupKey(it);
    if (!seen.has(k)) {
      seen.add(k);
      merged.push(it);
      added += 1;
    }
  }
  return {
    items: merged,
    addedCount: added,
    lastAid: findLastPositiveAid(merged)
  };
}

export function shouldShowUpSpaceLocatePill(input: UpSpaceLocatePillInput): boolean {
  if (!input.hasTarget || input.targetNotInArchive || input.loading || input.searchKeyword.trim() !== '') {
    return false;
  }
  if (input.activeTab !== 'video' && input.activeTab !== 'collection') {
    return false;
  }
  if (input.activeTab === 'collection' && !input.hasActiveCollection) {
    return false;
  }
  const flatIdx: number = findUpSpacePlayingVideoIndex(input.loadedItems, input.targetBvid, input.targetAid);
  if (flatIdx < 0) {
    // 处于主视频流（无合集筛选、无关键词）且未判定不属于该 UP 时，允许通过胶囊重新游标定位
    return input.activeTab === 'video' && !input.hasCollectionFilter && input.loadedItems.length > 0;
  }
  if (input.visibleStart < 0 || input.visibleEnd < input.visibleStart) {
    return false;
  }
  const target: UpSpaceLocateRowTarget = resolveUpSpacePlayingRowTarget(flatIdx, input.cols, input.leadingCount);
  const inListRange: boolean = target.listIdx >= input.visibleStart && target.listIdx <= input.visibleEnd;
  if (!inListRange) {
    return true;
  }
  // 未吸顶时 List 底部可能有一段位于屏幕视口下方，第 3 行及以上即便落入 List 渲染范围仍可能处于屏下
  if (!input.outerDocked && target.rowIdx >= 3) {
    return true;
  }
  return false;
}
