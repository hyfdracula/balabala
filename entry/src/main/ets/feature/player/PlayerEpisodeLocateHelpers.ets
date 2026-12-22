import { VideoPagePart } from '../../common/Types';

/**
 * 播放页与音频台选集/队列列表（分 P / 合集 / 番剧正片 / 章节 / 离线缓存选集 / 听单播放队列）自动定位纯逻辑辅助（零 HarmonyOS SDK 依赖，可单测）：
 * - 统一收敛当前播放分 P 下标解析、正/倒序展示下标映射、`List({ initialIndex })` 安全前导下标与去重签名；
 * - 严格防护负数、NaN 与越界下标，避免 ArkUI `List({ initialIndex })` 因非法值静默回退到第 0 项。
 */

/** 解析当前正在播放的分 P 原始下标（优先精确匹配 currentCid，其次钳制回退下标；无数据时返回 -1） */
export function resolveActivePartIndex(
  pages: VideoPagePart[],
  currentCid: number,
  fallbackPartIdx: number
): number {
  const total: number = pages.length;
  if (total <= 0) {
    return -1;
  }
  if (Number.isFinite(currentCid) && currentCid > 0) {
    for (let i = 0; i < total; i++) {
      if (pages[i].cid === currentCid) {
        return i;
      }
    }
  }
  if (Number.isFinite(fallbackPartIdx) && fallbackPartIdx >= 0) {
    return Math.min(total - 1, Math.floor(fallbackPartIdx));
  }
  return 0;
}

/** 将原始活动下标映射为当前展示顺序下的列表下标（未命中或空列表返回 -1） */
export function resolveEpisodeDisplayIndex(
  activeOrigIdx: number,
  totalCount: number,
  sortDesc: boolean = false
): number {
  const safeTotal: number = Number.isFinite(totalCount) && totalCount > 0 ? Math.floor(totalCount) : 0;
  if (safeTotal <= 0 || !Number.isFinite(activeOrigIdx) || activeOrigIdx < 0) {
    return -1;
  }
  const clampedOrig: number = Math.min(safeTotal - 1, Math.floor(activeOrigIdx));
  return sortDesc ? (safeTotal - 1 - clampedOrig) : clampedOrig;
}

/** 计算 ArkUI `List({ initialIndex })` 的安全起始下标（保留前导上下文项且严格落在 `[0, total - 1]`） */
export function resolveEpisodeInitialIndex(
  activeOrigIdx: number,
  totalCount: number,
  sortDesc: boolean = false,
  leadContextItems: number = 1
): number {
  const displayIdx: number = resolveEpisodeDisplayIndex(activeOrigIdx, totalCount, sortDesc);
  if (displayIdx <= 0) {
    return 0;
  }
  const safeLead: number = Number.isFinite(leadContextItems) && leadContextItems > 0
    ? Math.floor(leadContextItems)
    : 0;
  return Math.max(0, displayIdx - safeLead);
}

/** 默认平滑滚动最大跨度（超出 `cachedCount(6)` 的远距跨集改用无动画直达，规避 ArkUI LazyForEach 估宽短停） */
export const EPISODE_SMOOTH_SCROLL_MAX_DISTANCE: number = 6;

/**
 * 生成自动定位去重签名（相同签名不重复滚动，避免干扰用户手动浏览或被无关进度刷新打断）：
 * - 可选 `locateNonce` 仅在用户显式点选选集/切集时递增，用于手动滑走合集卡片后再从选集菜单重选同集或任意集时强制回正。
 */
export function buildEpisodeLocateSig(
  bvid: string,
  cid: number,
  dataRev: number,
  displayIdx: number,
  totalCount: number,
  locateNonce: number = 0
): string {
  const safeRev: number = Number.isFinite(dataRev) ? Math.floor(dataRev) : 0;
  const safeTotal: number = Number.isFinite(totalCount) && totalCount > 0 ? Math.floor(totalCount) : 0;
  const safeIdx: number = Number.isFinite(displayIdx) ? Math.floor(displayIdx) : -1;
  const safeNonce: number = Number.isFinite(locateNonce) && locateNonce > 0 ? Math.floor(locateNonce) : 0;
  const base: string = bvid + '|' + String(cid) + '|' + String(safeRev) + '|' + String(safeIdx) + '|' + String(safeTotal);
  return safeNonce > 0 ? (base + '|' + String(safeNonce)) : base;
}

/**
 * 判定当前是否应执行自动滚动定位：
 * - 首次加载且 `displayIdx === 0`（非显式选集强制回正）已由 `initialIndex` 处于起点时免冗余滚动；
 * - 显式选集（`forceLocate = true`）或已有历史定位签名（如从后集切回第 1 集）绝不跳过 `displayIdx === 0`。
 */
export function shouldScrollToEpisodeLocate(
  nextSig: string,
  lastSig: string,
  displayIdx: number,
  totalCount: number,
  forceLocate: boolean = false
): boolean {
  const safeTotal: number = Number.isFinite(totalCount) && totalCount > 0 ? Math.floor(totalCount) : 0;
  if (safeTotal <= 1 || !Number.isFinite(displayIdx) || displayIdx < 0 || displayIdx >= safeTotal) {
    return false;
  }
  if (nextSig === '' || nextSig === lastSig) {
    return false;
  }
  if (!forceLocate && lastSig === '' && displayIdx === 0) {
    return false;
  }
  return true;
}

/** 判定目标展示下标是否已落入列表当前可视区间 `[visibleStart, visibleEnd]` */
export function isEpisodeIndexVisible(
  displayIdx: number,
  visibleStart: number,
  visibleEnd: number
): boolean {
  if (!Number.isFinite(displayIdx) || displayIdx < 0) {
    return false;
  }
  if (!Number.isFinite(visibleStart) || !Number.isFinite(visibleEnd) || visibleStart < 0 || visibleEnd < visibleStart) {
    return false;
  }
  const idx: number = Math.floor(displayIdx);
  return idx >= Math.floor(visibleStart) && idx <= Math.floor(visibleEnd);
}

/**
 * 判定本次 `scrollToIndex` 是否适合开启平滑滚动：
 * - 仅在允许平滑、列表已上报可视区间且目标距当前视窗 `<= maxDistance`（落入已测量邻域）时启用平滑；
 * - 远距跨集、全屏/页签切回或尚未上报可视区间时一律走无动画精确直达，规避 ArkUI `List + LazyForEach` 估宽中途短停。
 */
export function shouldUseSmoothEpisodeScroll(
  displayIdx: number,
  visibleStart: number,
  visibleEnd: number,
  allowSmooth: boolean,
  maxDistance: number = EPISODE_SMOOTH_SCROLL_MAX_DISTANCE
): boolean {
  if (!allowSmooth || !Number.isFinite(displayIdx) || displayIdx < 0) {
    return false;
  }
  if (!Number.isFinite(visibleStart) || !Number.isFinite(visibleEnd) || visibleStart < 0 || visibleEnd < visibleStart) {
    return false;
  }
  const safeMax: number = Number.isFinite(maxDistance) && maxDistance >= 0
    ? Math.floor(maxDistance)
    : EPISODE_SMOOTH_SCROLL_MAX_DISTANCE;
  const idx: number = Math.floor(displayIdx);
  const start: number = Math.floor(visibleStart);
  const end: number = Math.floor(visibleEnd);
  if (idx >= start && idx <= end) {
    return true;
  }
  const dist: number = idx < start ? (start - idx) : (idx - end);
  return dist <= safeMax;
}

/** 判定落位校验期是否需要补发一次无动画精准直达（仅当目标下标仍未进入当前可视区间时触发，零多余抖动） */
export function shouldRetryEpisodeLocateAfterSettle(
  displayIdx: number,
  totalCount: number,
  visibleStart: number,
  visibleEnd: number
): boolean {
  const safeTotal: number = Number.isFinite(totalCount) && totalCount > 0 ? Math.floor(totalCount) : 0;
  if (safeTotal <= 1 || !Number.isFinite(displayIdx) || displayIdx < 0 || displayIdx >= safeTotal) {
    return false;
  }
  return !isEpisodeIndexVisible(displayIdx, visibleStart, visibleEnd);
}

/** 判定横向选集容器宽度显著变化（退全屏旋转、折叠屏开合、平板分栏拖拽、自由多窗缩放）时是否需按新视窗重定位 */
export function shouldRelocateEpisodeOnWidthChange(
  prevWidthVp: number,
  nextWidthVp: number,
  totalCount: number,
  minDeltaVp: number = 24
): boolean {
  const safeTotal: number = Number.isFinite(totalCount) && totalCount > 0 ? Math.floor(totalCount) : 0;
  if (safeTotal <= 1) {
    return false;
  }
  if (!Number.isFinite(prevWidthVp) || !Number.isFinite(nextWidthVp) || prevWidthVp <= 0 || nextWidthVp <= 0) {
    return false;
  }
  const safeMin: number = Number.isFinite(minDeltaVp) && minDeltaVp > 0 ? minDeltaVp : 24;
  return Math.abs(nextWidthVp - prevWidthVp) >= safeMin;
}
