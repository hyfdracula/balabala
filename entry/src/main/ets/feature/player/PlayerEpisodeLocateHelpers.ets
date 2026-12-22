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

/** 生成自动定位去重签名（相同签名不重复滚动，避免干扰用户手动浏览或被无关进度刷新打断） */
export function buildEpisodeLocateSig(
  bvid: string,
  cid: number,
  dataRev: number,
  displayIdx: number,
  totalCount: number
): string {
  const safeRev: number = Number.isFinite(dataRev) ? Math.floor(dataRev) : 0;
  const safeTotal: number = Number.isFinite(totalCount) && totalCount > 0 ? Math.floor(totalCount) : 0;
  const safeIdx: number = Number.isFinite(displayIdx) ? Math.floor(displayIdx) : -1;
  return bvid + '|' + String(cid) + '|' + String(safeRev) + '|' + String(safeIdx) + '|' + String(safeTotal);
}

/** 判定当前是否应执行自动滚动定位（首次定位下标 0 已由 initialIndex 处于起点时免冗余滚动） */
export function shouldScrollToEpisodeLocate(
  nextSig: string,
  lastSig: string,
  displayIdx: number,
  totalCount: number
): boolean {
  const safeTotal: number = Number.isFinite(totalCount) && totalCount > 0 ? Math.floor(totalCount) : 0;
  if (safeTotal <= 1 || !Number.isFinite(displayIdx) || displayIdx < 0 || displayIdx >= safeTotal) {
    return false;
  }
  if (nextSig === '' || nextSig === lastSig) {
    return false;
  }
  if (lastSig === '' && displayIdx === 0) {
    return false;
  }
  return true;
}
