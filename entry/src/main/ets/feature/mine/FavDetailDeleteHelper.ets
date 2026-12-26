import { VideoCardItem } from '../../common/Types';

/**
 * 收藏夹详情页单条/批量移出保护纯逻辑（零 HarmonyOS SDK 依赖，供 FavDetailPage 与 Node 回归单测共用）：
 * 1. 仅自建收藏夹且非批量管理模式下允许左滑展示删除按钮；
 * 2. 显式将 swipeAction 长距自动触发阈值设为 0，禁止一滑到底无确认误删；
 * 3. 统一生成单条/批量二次确认弹窗文案与移除后的列表/总数同步计算。
 */

export const FAV_ITEM_SWIPE_ACTION_WIDTH_CARD_VP: number = 72;
export const FAV_ITEM_SWIPE_ACTION_WIDTH_FLAT_VP: number = 76;
export const FAV_ITEM_SWIPE_AREA_DISTANCE_VP: number = 0;
export const FAV_REMOVE_CONFIRM_TITLE_MAX_LEN: number = 36;

/** 判断单条收藏视频是否允许左滑展开删除按钮 */
export function canSwipeDeleteFavItem(batchMode: boolean, readOnly: boolean, aid: number): boolean {
  if (batchMode || readOnly) {
    return false;
  }
  return Number.isFinite(aid) && Math.floor(aid) > 0;
}

/** 截断超长视频标题，防止二次确认弹窗正文撑破小屏 */
export function truncateFavConfirmTitle(rawTitle: string, maxLen: number = FAV_REMOVE_CONFIRM_TITLE_MAX_LEN): string {
  const clean: string = rawTitle.trim();
  if (clean === '') {
    return '';
  }
  const safeMax: number = (Number.isFinite(maxLen) && maxLen >= 8) ? Math.floor(maxLen) : FAV_REMOVE_CONFIRM_TITLE_MAX_LEN;
  if (clean.length <= safeMax) {
    return clean;
  }
  return clean.substring(0, safeMax - 1) + '...';
}

/** 生成单条移出收藏夹的二次确认弹窗正文 */
export function buildRemoveFavItemConfirmMessage(videoTitle: string, folderTitle: string): string {
  const clippedVideo: string = truncateFavConfirmTitle(videoTitle);
  const cleanFolder: string = folderTitle.trim() !== '' ? folderTitle.trim() : '该收藏夹';
  if (clippedVideo !== '') {
    return '确定将「' + clippedVideo + '」移出「' + cleanFolder + '」吗？';
  }
  return '确定将该视频移出「' + cleanFolder + '」吗？';
}

/** 生成批量移出收藏夹的二次确认弹窗正文 */
export function buildBatchRemoveFavItemsConfirmMessage(count: number, folderTitle: string): string {
  const safeCount: number = (Number.isFinite(count) && count > 0) ? Math.floor(count) : 0;
  const cleanFolder: string = folderTitle.trim() !== '' ? folderTitle.trim() : '该收藏夹';
  if (safeCount > 0) {
    return '确定将已选的 ' + String(safeCount) + ' 个视频移出「' + cleanFolder + '」吗？';
  }
  return '确定将已选视频移出「' + cleanFolder + '」吗？';
}

/** 从收藏视频列表中按 aid 移除单条记录 */
export function removeFavVideoByAid(items: VideoCardItem[], aid: number): VideoCardItem[] {
  const target: number = Number.isFinite(aid) ? Math.floor(aid) : 0;
  if (target <= 0 || items.length === 0) {
    return items.slice();
  }
  const out: VideoCardItem[] = [];
  for (let i = 0; i < items.length; i++) {
    if (items[i].aid !== target) {
      out.push(items[i]);
    }
  }
  return out;
}

/** 从收藏视频列表中批量按 aid 移除多条记录 */
export function removeFavVideosByAids(items: VideoCardItem[], aids: number[]): VideoCardItem[] {
  if (items.length === 0 || aids.length === 0) {
    return items.slice();
  }
  const removeSet: Set<number> = new Set<number>();
  for (let i = 0; i < aids.length; i++) {
    const id: number = Number.isFinite(aids[i]) ? Math.floor(aids[i]) : 0;
    if (id > 0) {
      removeSet.add(id);
    }
  }
  if (removeSet.size === 0) {
    return items.slice();
  }
  const out: VideoCardItem[] = [];
  for (let i = 0; i < items.length; i++) {
    if (!removeSet.has(items[i].aid)) {
      out.push(items[i]);
    }
  }
  return out;
}

/** 同步清理已选 aid 集合中被移除的条目 */
export function pruneSelectedAids(selectedAids: number[], removedAids: number[]): number[] {
  if (selectedAids.length === 0 || removedAids.length === 0) {
    return selectedAids.slice();
  }
  const removeSet: Set<number> = new Set<number>();
  for (let i = 0; i < removedAids.length; i++) {
    removeSet.add(removedAids[i]);
  }
  const out: number[] = [];
  for (let i = 0; i < selectedAids.length; i++) {
    if (!removeSet.has(selectedAids[i])) {
      out.push(selectedAids[i]);
    }
  }
  return out;
}

/** 计算移除视频后收藏夹顶部显示的剩余总数（不低于当前已载条数且非负） */
export function computeTotalCountAfterFavRemoval(
  prevTotal: number,
  remainingItemsLen: number,
  removedCount: number
): number {
  const safeRemain: number = (Number.isFinite(remainingItemsLen) && remainingItemsLen > 0)
    ? Math.floor(remainingItemsLen)
    : 0;
  const safeRemoved: number = (Number.isFinite(removedCount) && removedCount > 0)
    ? Math.floor(removedCount)
    : 0;
  const safePrev: number = (Number.isFinite(prevTotal) && prevTotal > 0)
    ? Math.floor(prevTotal)
    : 0;
  if (safePrev <= 0) {
    return safeRemain;
  }
  return Math.max(safeRemain, safePrev - safeRemoved);
}
