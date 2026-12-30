import {
  resolveFeedColumns,
  resolveHomeLargeMaxWidth,
  resolveListColumns,
  resolvePagePad
} from '../../common/Adaptive';
import {
  HomeFeedCardBoxLayout,
  PLAYER_INFO_BOX_STYLE_DEFAULT,
  resolveHomeFeedCardBoxLayout
} from '../player/PlayerInfoBoxStylePolicy';
import {
  computeAnchorIndexWithDivider,
  computeDividerY,
  computeGridSlotWithDivider,
  GridSlotWithDivider
} from '../../common/HomeRefreshPolicy';
import { VideoCardItem } from '../../common/Types';
import {
  matchesNotInterestedFilter,
  resolveNotInterestedReasonId,
  resolveNotInterestedZone,
  VideoNotInterestedReason
} from '../../common/VideoNotInterestedPolicy';
import { BiliFeedApi } from '../../core/api/BiliFeedApi';
import { HomeRcmdCache } from '../../core/storage/HomeRcmdCache';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { HOME_COVER_ASPECT_DEFAULT, resolveHomeCoverHeight } from './HomeCoverAspectPolicy';

export { VideoNotInterestedReason, resolveNotInterestedZone } from '../../common/VideoNotInterestedPolicy';

/** 统一持久化「标记不感兴趣后立即切下一个」偏好，供点播页、直播间与 Story 共享 */
export function setNotInterestedAutoNextPref(enabled: boolean): void {
  const next: AppSettings = PrefsStore.settings();
  next.notInterestedAutoNext = enabled;
  PrefsStore.saveSettings(next);
}

/** 统一执行「不感兴趣」负反馈持久化、缓存剔除与云端静默上报，返回轻提示文案 */
export function applyVideoNotInterested(item: VideoCardItem, reason: VideoNotInterestedReason): string {
  PrefsStore.addDislikedVideo(item);
  const key: string = PrefsStore.videoFeedbackKey(item);
  if (reason === 'up' && item.ownerMid > 0) {
    PrefsStore.addLocalBlockedUp(item.ownerMid, item.ownerName);
    HomeRcmdCache.removeByOwnerMid(item.ownerMid);
    void BiliFeedApi.submitFeedDislike(item, resolveNotInterestedReasonId('up'));
    return item.isLive
      ? ('已屏蔽主播「' + item.ownerName + '」，不再推荐其直播')
      : ('已屏蔽 UP 主「' + item.ownerName + '」，不再推荐其内容');
  }
  const zone: string = resolveNotInterestedZone(item.tname, item.isLive);
  if (reason === 'zone' && zone !== '') {
    PrefsStore.addBlockedZone(zone);
    HomeRcmdCache.removeByZone(zone);
    HomeRcmdCache.removeByVideoKey(key);
    void BiliFeedApi.submitFeedDislike(item, resolveNotInterestedReasonId('zone'));
    return '已减少「' + zone + '」类推荐（可在首页筛选管理）';
  }
  HomeRcmdCache.removeByVideoKey(key);
  if (reason === 'watched') {
    void BiliFeedApi.submitFeedDislike(item, resolveNotInterestedReasonId('watched'));
    return '已隐藏，将减少重复推荐';
  }
  void BiliFeedApi.submitFeedDislike(item, resolveNotInterestedReasonId('content'));
  return item.isLive ? '已隐藏该直播，将减少此类推荐' : '已标记不感兴趣，将减少此类推荐';
}

/** 负反馈操作后同步过滤当前页面内存列表（精准移除当前项，按需联动移除同分区或同 UP 主内容） */
export function filterListAfterNotInterested(
  list: VideoCardItem[],
  target: VideoCardItem,
  reason: VideoNotInterestedReason
): VideoCardItem[] {
  return list.filter((v: VideoCardItem) => !matchesNotInterestedFilter(v, target, reason));
}

/** 统一判断视频卡片是否为原生竖屏视频（供全站视频卡片竖屏/Story角标提示与直进Story共用） */
export function isPortraitVideoCard(item: VideoCardItem): boolean {
  if (item.isLive) {
    return false;
  }
  if (item.width !== undefined && item.height !== undefined && item.width > 0 && item.height > item.width * 1.05) {
    return true;
  }
  return item.badgeText === '竖屏';
}

export const COVER_MEMORY_READY: Set<string> = new Set<string>();
const MAX_COVER_MEMORY_READY: number = 420;

export function markCoverDecodedReady(src: string): void {
  if (src === '') {
    return;
  }
  if (COVER_MEMORY_READY.size >= MAX_COVER_MEMORY_READY && !COVER_MEMORY_READY.has(src)) {
    const first: IteratorResult<string> = COVER_MEMORY_READY.values().next();
    if (!first.done && first.value !== undefined) {
      COVER_MEMORY_READY.delete(first.value);
    }
  }
  COVER_MEMORY_READY.add(src);
}

/** 主页一镜到底布局切换使用的确定性卡片几何矩形 */
export interface CardRect {
  x: number;
  y: number;
  w: number;
  h: number;
  coverH: number;
  infoH: number;
  cols: number;
  gapY: number;
}

/**
 * 主页四态布局（长条 / 双列卡 / 三列卡 / 大封面）统一几何计算器：
 * 确保所有卡片在任意布局间切换时拥有精确可插值的目标坐标与尺寸，
 * 配合单树常驻组件实现零重建、零闪烁、全卡片 120Hz 一镜到底平滑飞行。
 */
export class HomeLayoutCalc {
  static colsFor(layout: string, winWidthVp: number): number {
    if (layout === 'large') {
      return 1;
    }
    if (layout === 'list') {
      return resolveListColumns(winWidthVp);
    }
    const pref: number = layout === 'grid3' ? 3 : 2;
    return resolveFeedColumns(winWidthVp, pref);
  }

  static rectOf(
    index: number,
    layout: string,
    feedWidthVp: number,
    winWidthVp: number,
    fontScale: number = 1.0,
    dividerAfterCount: number = 0,
    infoBoxStyle: string = PLAYER_INFO_BOX_STYLE_DEFAULT,
    coverAspectRatio: string = HOME_COVER_ASPECT_DEFAULT
  ): CardRect {
    const safeIdx: number = index < 0 ? 0 : index;
    const width: number = feedWidthVp > 160 ? feedWidthVp : 340;
    const fsMul: number = Number.isFinite(fontScale) && fontScale > 1.0 ? Math.min(1.75, fontScale) : 1.0;
    const basePad: number = resolvePagePad(winWidthVp);

    if (layout === 'list') {
      const cols: number = resolveListColumns(winWidthVp);
      const box: HomeFeedCardBoxLayout = resolveHomeFeedCardBoxLayout(infoBoxStyle, layout, winWidthVp, basePad, cols);
      const gapX: number = box.gapX;
      const gapY: number = box.gapY;
      const cardW: number = cols > 1 ? (width - gapX * (cols - 1)) / cols : width;
      const coverH: number = resolveHomeCoverHeight(cardW, 'list', coverAspectRatio);
      const baseInfoH: number = Math.round(92 * (1 + (fsMul - 1) * 0.82));
      const infoH: number = Math.max(coverH, baseInfoH);
      const cardH: number = infoH + 20;
      const slot: GridSlotWithDivider = computeGridSlotWithDivider(safeIdx, cols, cardH, gapY, dividerAfterCount);
      return {
        x: slot.col * (cardW + gapX),
        y: slot.y,
        w: cardW,
        h: cardH,
        coverH: coverH,
        infoH: infoH,
        cols: cols,
        gapY: gapY
      };
    }

    if (layout === 'large') {
      const box: HomeFeedCardBoxLayout = resolveHomeFeedCardBoxLayout(infoBoxStyle, layout, winWidthVp, basePad, 1);
      const cap: number = resolveHomeLargeMaxWidth(winWidthVp);
      const cardW: number = cap > 0 ? Math.min(width, cap) : width;
      const x: number = Math.max(0, Math.round((width - cardW) / 2));
      const coverH: number = resolveHomeCoverHeight(cardW, 'large', coverAspectRatio);
      const infoH: number = Math.round(84 * (1 + (fsMul - 1) * 0.85));
      const cardH: number = coverH + infoH;
      const gapY: number = box.gapY;
      const slot: GridSlotWithDivider = computeGridSlotWithDivider(safeIdx, 1, cardH, gapY, dividerAfterCount);
      return {
        x: x,
        y: slot.y,
        w: cardW,
        h: cardH,
        coverH: coverH,
        infoH: infoH,
        cols: 1,
        gapY: gapY
      };
    }

    const isGrid3: boolean = layout === 'grid3';
    const cols: number = HomeLayoutCalc.colsFor(layout, winWidthVp);
    const box: HomeFeedCardBoxLayout = resolveHomeFeedCardBoxLayout(infoBoxStyle, layout, winWidthVp, basePad, cols);
    const gapX: number = box.gapX;
    const gapY: number = box.gapY;
    const cardW: number = (width - gapX * (cols - 1)) / cols;
    const coverH: number = resolveHomeCoverHeight(cardW, isGrid3 ? 'grid3' : 'grid2', coverAspectRatio);
    const baseInfoH: number = isGrid3 ? 62 : 78;
    const infoH: number = Math.round(baseInfoH * (1 + (fsMul - 1) * 0.94));
    const cardH: number = coverH + infoH;
    const slot: GridSlotWithDivider = computeGridSlotWithDivider(safeIdx, cols, cardH, gapY, dividerAfterCount);
    return {
      x: slot.col * (cardW + gapX),
      y: slot.y,
      w: cardW,
      h: cardH,
      coverH: coverH,
      infoH: infoH,
      cols: cols,
      gapY: gapY
    };
  }

  static dividerY(
    dividerAfterCount: number,
    layout: string,
    feedWidthVp: number,
    winWidthVp: number,
    fontScale: number = 1.0,
    infoBoxStyle: string = PLAYER_INFO_BOX_STYLE_DEFAULT,
    coverAspectRatio: string = HOME_COVER_ASPECT_DEFAULT
  ): number {
    if (dividerAfterCount <= 0) {
      return -1;
    }
    const probe: CardRect = HomeLayoutCalc.rectOf(
      0,
      layout,
      feedWidthVp,
      winWidthVp,
      fontScale,
      0,
      infoBoxStyle,
      coverAspectRatio
    );
    return computeDividerY(dividerAfterCount, probe.cols, probe.h, probe.gapY);
  }

  static totalHeight(
    count: number,
    layout: string,
    feedWidthVp: number,
    winWidthVp: number,
    fontScale: number = 1.0,
    dividerAfterCount: number = 0,
    infoBoxStyle: string = PLAYER_INFO_BOX_STYLE_DEFAULT,
    coverAspectRatio: string = HOME_COVER_ASPECT_DEFAULT
  ): number {
    if (count <= 0) {
      return 0;
    }
    const effDivider: number = (dividerAfterCount > 0 && dividerAfterCount < count) ? dividerAfterCount : 0;
    const last: CardRect = HomeLayoutCalc.rectOf(
      count - 1,
      layout,
      feedWidthVp,
      winWidthVp,
      fontScale,
      effDivider,
      infoBoxStyle,
      coverAspectRatio
    );
    return last.y + last.h;
  }

  /** 根据当前滚动位置反推可视区首张锚点卡片下标，保证切列时视线不丢失 */
  static anchorIndexAt(
    scrollY: number,
    count: number,
    layout: string,
    feedWidthVp: number,
    winWidthVp: number,
    fontScale: number = 1.0,
    dividerAfterCount: number = 0,
    infoBoxStyle: string = PLAYER_INFO_BOX_STYLE_DEFAULT,
    coverAspectRatio: string = HOME_COVER_ASPECT_DEFAULT
  ): number {
    if (count <= 1 || scrollY <= 24) {
      return 0;
    }
    const probe: CardRect = HomeLayoutCalc.rectOf(
      0,
      layout,
      feedWidthVp,
      winWidthVp,
      fontScale,
      0,
      infoBoxStyle,
      coverAspectRatio
    );
    return computeAnchorIndexWithDivider(scrollY, count, probe.cols, probe.h, probe.gapY, dividerAfterCount);
  }
}
