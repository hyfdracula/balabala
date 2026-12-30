import { StorageKeys } from '../../common/StorageKeys';
import { DynamicFeedItem } from '../../common/Types';
import { normalizeDynamicBodyText } from './DynamicDetailLayoutRules';

export const DYN_STAT_MUTATION_GUARD_MS: number = 15000;
export const DYN_STAT_MAX_ENTRIES: number = 400;

export interface DynamicStatPatch {
  likeCount: number;
  commentCount: number;
  forwardCount: number;
  isLiked: boolean;
  pubTime?: string;
  videoPlayText?: string;
  videoDanmakuText?: string;
  liveStatus?: number;
  origLiveStatus?: number;
}

export interface DynamicStatEntry {
  dynId: string;
  videoBvid: string;
  videoAid: number;
  likeCount: number;
  commentCount: number;
  forwardCount: number;
  isLiked: boolean;
  pubTime: string;
  videoPlayText: string;
  videoDanmakuText: string;
  hasLiveStatus: boolean;
  liveStatus: number;
  hasOrigLiveStatus: boolean;
  origLiveStatus: number;
  updatedAt: number;
  likeMutatedAt: number;
  commentMutatedAt: number;
  commentMutDir: number; // 1 = post, -1 = delete, 0 = none
  forwardMutatedAt: number;
  hasFullStat: boolean;
}

export function computeResolvedLikeCount(
  prevLiked: boolean,
  prevCount: number,
  nextLiked: boolean,
  alreadySynced: boolean
): number {
  const safePrev: number = Math.max(0, Number.isFinite(prevCount) ? Math.floor(prevCount) : 0);
  if (alreadySynced || prevLiked === nextLiked) {
    return safePrev;
  }
  return Math.max(0, safePrev + (nextLiked ? 1 : -1));
}

function isArchiveBackedDynamicItem(item?: DynamicFeedItem): boolean {
  if (item === undefined) {
    return false;
  }
  if (item.type === 'DYNAMIC_TYPE_FORWARD' || item.type === 'DYNAMIC_TYPE_UGC_SEASON' || item.origItem !== undefined) {
    return false;
  }
  return item.videoBvid.trim() !== '' || (Number.isFinite(item.videoAid) && item.videoAid > 0);
}

function resolveEntryVideoBvid(prev: DynamicStatEntry | undefined, item?: DynamicFeedItem): string {
  if (isArchiveBackedDynamicItem(item) && item !== undefined && item.videoBvid.trim() !== '') {
    return item.videoBvid.trim();
  }
  return prev !== undefined ? prev.videoBvid : '';
}

function resolveEntryVideoAid(prev: DynamicStatEntry | undefined, item?: DynamicFeedItem): number {
  if (isArchiveBackedDynamicItem(item) && item !== undefined && Number.isFinite(item.videoAid) && item.videoAid > 0) {
    return Math.floor(item.videoAid);
  }
  return prev !== undefined ? prev.videoAid : 0;
}

export function isPartialOpusDynamic(item: DynamicFeedItem): boolean {
  return item.type === 'DYNAMIC_TYPE_OPUS' &&
    item.commentOid === '' &&
    item.commentCount === 0 &&
    item.forwardCount === 0;
}

/** 判定发布时间文案是否为动态流常用的相对时间格式（避免详情页绝对时间戳覆盖导致列表卡片时间格式跳变） */
export function isRelativeDynamicPubTime(pubTime: string): boolean {
  const s: string = pubTime.trim();
  if (s === '') {
    return false;
  }
  return s === '刚刚' || s.endsWith('前') || s.startsWith('昨天') || s.startsWith('前天');
}

/**
 * 解析详情页合并后的发布时间文案：
 * - 列表已展示的相对时间（如「13小时前」）与详情接口返回的绝对时间（如「2026年12月28日 00:40」）格式不一致时，
 *   统一保留进入详情前的原时间文案，避免异步回包后时间在相对/绝对格式之间来回跳变；
 * - 同时保证动态流/UP空间共享注册表与动态详情页展示同一份时间文案，评论加载后回写计数也不会二次翻转。
 */
export function resolveDetailPubTime(previewPubTime: string, detailPubTime: string): string {
  const preview: string = previewPubTime.trim();
  const detail: string = detailPubTime.trim();
  if (preview !== '' && detail !== '' &&
    isRelativeDynamicPubTime(preview) !== isRelativeDynamicPubTime(detail)) {
    return previewPubTime;
  }
  if (detail !== '') {
    return detailPubTime;
  }
  return preview !== '' ? previewPubTime : '';
}

export function cloneDynamicItemWithStat(item: DynamicFeedItem, patch: DynamicStatPatch): DynamicFeedItem {
  let nextOrigItem: DynamicFeedItem | undefined = item.origItem;
  if (
    item.origItem !== undefined &&
    patch.origLiveStatus !== undefined &&
    item.origItem.liveStatus !== patch.origLiveStatus
  ) {
    nextOrigItem = cloneDynamicItemWithStat(item.origItem, {
      likeCount: item.origItem.likeCount,
      commentCount: item.origItem.commentCount,
      forwardCount: item.origItem.forwardCount,
      isLiked: item.origItem.isLiked,
      liveStatus: patch.origLiveStatus
    });
  }
  const nextPubTime: string = (patch.pubTime !== undefined && patch.pubTime !== '') ? patch.pubTime : item.pubTime;
  const nextPlayText: string = (patch.videoPlayText !== undefined && patch.videoPlayText !== '')
    ? patch.videoPlayText
    : item.videoPlayText;
  const nextDanmakuText: string | undefined = (patch.videoDanmakuText !== undefined && patch.videoDanmakuText !== '')
    ? patch.videoDanmakuText
    : item.videoDanmakuText;
  const nextLiveStatus: number | undefined = patch.liveStatus !== undefined ? patch.liveStatus : item.liveStatus;

  return {
    id: item.id,
    type: item.type,
    authorMid: item.authorMid,
    authorName: item.authorName,
    authorFace: item.authorFace,
    authorOfficialVerify: item.authorOfficialVerify,
    pubTime: nextPubTime,
    pubAction: item.pubAction,
    text: item.text,
    images: item.images,
    videoBvid: item.videoBvid,
    videoAid: item.videoAid,
    videoTitle: item.videoTitle,
    videoCover: item.videoCover,
    videoDurationText: item.videoDurationText,
    videoPlayText: nextPlayText,
    videoDanmakuText: nextDanmakuText,
    likeCount: Math.max(0, patch.likeCount),
    commentCount: Math.max(0, patch.commentCount),
    forwardCount: Math.max(0, patch.forwardCount),
    isLiked: patch.isLiked,
    commentOid: item.commentOid,
    commentType: item.commentType,
    origAuthorName: item.origAuthorName,
    origText: item.origText,
    origVideoBvid: item.origVideoBvid,
    origVideoTitle: item.origVideoTitle,
    origVideoCover: item.origVideoCover,
    isGoods: item.isGoods,
    isChargeOnly: item.isChargeOnly,
    isLottery: item.isLottery,
    liveRoomId: item.liveRoomId,
    liveTitle: item.liveTitle,
    liveCover: item.liveCover,
    liveArea: item.liveArea,
    liveStatus: nextLiveStatus,
    reserve: item.reserve,
    origReserve: item.origReserve,
    origItem: nextOrigItem,
    contentNotice: item.contentNotice,
    contentNoticeLink: item.contentNoticeLink,
    isAigc: item.isAigc,
    jumpLinks: item.jumpLinks,
    upowerQa: item.upowerQa,
    pgcSeasonId: item.pgcSeasonId,
    pgcEpId: item.pgcEpId,
    pgcTitle: item.pgcTitle,
    pgcCover: item.pgcCover,
    pgcBadge: item.pgcBadge,
    pgcJumpUrl: item.pgcJumpUrl,
    isPgcAuthor: item.isPgcAuthor
  };
}

/**
 * 纯逻辑动态计数与实时状态同步注册表（零鸿蒙 SDK 依赖，可直接 Node 单测）：
 * - 汇总动态流、动态详情页与 UP 主空间的点赞/评论/转发计数、点赞态、发布时间与开播状态；
 * - 服务端刷新回包始终以最新数据覆盖旧值（支持增减双向更新），同时对 15s 内本地点赞/发评/删评/转发提供读库延迟保护防回弹；
 * - 按当前登录账号 mid 隔离并在切换账号时清空，杜绝跨账号点赞态串号。
 */
export class DynamicStatRegistry {
  private entries: Map<string, DynamicStatEntry> = new Map<string, DynamicStatEntry>();
  private accountMid: number = -1;

  size(): number {
    return this.entries.size;
  }

  getEntry(dynId: string): DynamicStatEntry | undefined {
    if (dynId === '') {
      return undefined;
    }
    return this.entries.get(dynId);
  }

  /** 返回单条动态的全部状态渲染指纹，供卡片级按需精准差量刷新，杜绝全屏卡片无差别重绘。 */
  statSignature(dynId: string): string {
    if (dynId === '') {
      return '';
    }
    const e: DynamicStatEntry | undefined = this.entries.get(dynId);
    if (e === undefined) {
      return '';
    }
    return String(e.likeCount) + '|' +
      String(e.commentCount) + '|' +
      String(e.forwardCount) + '|' +
      (e.isLiked ? '1' : '0') + '|' +
      e.pubTime + '|' +
      e.videoPlayText + '|' +
      e.videoDanmakuText + '|' +
      (e.hasLiveStatus ? String(e.liveStatus) : '') + '|' +
      (e.hasOrigLiveStatus ? String(e.origLiveStatus) : '');
  }

  clear(): boolean {
    if (this.entries.size === 0) {
      return false;
    }
    this.entries.clear();
    return true;
  }

  syncAccountMid(mid: number): boolean {
    const safeMid: number = Number.isFinite(mid) && mid > 0 ? Math.floor(mid) : 0;
    if (this.accountMid === -1) {
      this.accountMid = safeMid;
      return false;
    }
    if (this.accountMid !== safeMid) {
      this.accountMid = safeMid;
      this.entries.clear();
      return true;
    }
    return false;
  }

  private evictIfNeeded(): void {
    if (this.entries.size < DYN_STAT_MAX_ENTRIES) {
      return;
    }
    let oldestKey: string = '';
    let oldestAt: number = Number.MAX_SAFE_INTEGER;
    this.entries.forEach((v: DynamicStatEntry, k: string) => {
      if (v.updatedAt < oldestAt) {
        oldestAt = v.updatedAt;
        oldestKey = k;
      }
    });
    if (oldestKey !== '') {
      this.entries.delete(oldestKey);
    }
  }

  private hasEntryChanged(prev: DynamicStatEntry | undefined, next: DynamicStatEntry): boolean {
    if (prev === undefined) {
      return true;
    }
    return prev.likeCount !== next.likeCount ||
      prev.commentCount !== next.commentCount ||
      prev.forwardCount !== next.forwardCount ||
      prev.isLiked !== next.isLiked ||
      prev.pubTime !== next.pubTime ||
      prev.videoPlayText !== next.videoPlayText ||
      prev.videoDanmakuText !== next.videoDanmakuText ||
      prev.hasLiveStatus !== next.hasLiveStatus ||
      prev.liveStatus !== next.liveStatus ||
      prev.hasOrigLiveStatus !== next.hasOrigLiveStatus ||
      prev.origLiveStatus !== next.origLiveStatus;
  }

  recordServerItem(item: DynamicFeedItem, nowMs: number = Date.now(), partialOpus?: boolean): boolean {
    const id: string = item.id;
    if (id === '') {
      return false;
    }
    const isPartial: boolean = partialOpus !== undefined ? partialOpus : isPartialOpusDynamic(item);
    const prev: DynamicStatEntry | undefined = this.entries.get(id);

    const likeGuardActive: boolean = prev !== undefined &&
      prev.likeMutatedAt > 0 &&
      (nowMs - prev.likeMutatedAt) >= 0 &&
      (nowMs - prev.likeMutatedAt) < DYN_STAT_MUTATION_GUARD_MS;
    const commentGuardActive: boolean = prev !== undefined &&
      prev.commentMutatedAt > 0 &&
      (nowMs - prev.commentMutatedAt) >= 0 &&
      (nowMs - prev.commentMutatedAt) < DYN_STAT_MUTATION_GUARD_MS;
    const forwardGuardActive: boolean = prev !== undefined &&
      prev.forwardMutatedAt > 0 &&
      (nowMs - prev.forwardMutatedAt) >= 0 &&
      (nowMs - prev.forwardMutatedAt) < DYN_STAT_MUTATION_GUARD_MS;

    let nextLiked: boolean = item.isLiked;
    let nextLikeCount: number = Math.max(0, item.likeCount);
    let nextLikeMutAt: number = 0;

    if (isPartial && prev !== undefined && prev.hasFullStat) {
      nextLiked = prev.isLiked;
      nextLikeCount = item.likeCount > 0 ? Math.max(0, item.likeCount) : prev.likeCount;
      nextLikeMutAt = likeGuardActive ? prev.likeMutatedAt : 0;
    } else if (likeGuardActive && prev !== undefined) {
      if (item.isLiked !== prev.isLiked) {
        // 服务端读副本尚未同步刚发生的点赞/取消赞，保护本地状态避免回弹
        nextLiked = prev.isLiked;
        nextLikeCount = prev.likeCount;
        nextLikeMutAt = prev.likeMutatedAt;
      } else {
        // 服务端点赞态已追平，采用服务端最新点赞数（若刚点赞但服务端计数仍偶发为 0 则兜底）
        nextLiked = item.isLiked;
        nextLikeCount = (item.isLiked && item.likeCount === 0 && prev.likeCount > 0)
          ? prev.likeCount
          : Math.max(0, item.likeCount);
        nextLikeMutAt = 0;
      }
    }

    let nextCommentCount: number = Math.max(0, item.commentCount);
    let nextCommentMutAt: number = 0;
    let nextCommentMutDir: number = 0;
    if (isPartial && prev !== undefined && prev.hasFullStat) {
      nextCommentCount = prev.commentCount;
      nextCommentMutAt = commentGuardActive ? prev.commentMutatedAt : 0;
      nextCommentMutDir = commentGuardActive ? prev.commentMutDir : 0;
    } else if (commentGuardActive && prev !== undefined) {
      if (prev.commentMutDir > 0 && nextCommentCount < prev.commentCount) {
        nextCommentCount = prev.commentCount;
        nextCommentMutAt = prev.commentMutatedAt;
        nextCommentMutDir = prev.commentMutDir;
      } else if (prev.commentMutDir < 0 && nextCommentCount > prev.commentCount) {
        nextCommentCount = prev.commentCount;
        nextCommentMutAt = prev.commentMutatedAt;
        nextCommentMutDir = prev.commentMutDir;
      }
    }

    let nextForwardCount: number = Math.max(0, item.forwardCount);
    let nextForwardMutAt: number = 0;
    if (isPartial && prev !== undefined && prev.hasFullStat) {
      nextForwardCount = prev.forwardCount;
      nextForwardMutAt = forwardGuardActive ? prev.forwardMutatedAt : 0;
    } else if (forwardGuardActive && prev !== undefined && nextForwardCount < prev.forwardCount) {
      nextForwardCount = prev.forwardCount;
      nextForwardMutAt = prev.forwardMutatedAt;
    }

    const nextPubTime: string = item.pubTime !== '' ? item.pubTime : (prev !== undefined ? prev.pubTime : '');
    const nextPlayText: string = item.videoPlayText !== ''
      ? item.videoPlayText
      : (prev !== undefined ? prev.videoPlayText : '');
    const rawDanmaku: string = item.videoDanmakuText ?? '';
    const nextDanmakuText: string = rawDanmaku !== ''
      ? rawDanmaku
      : (prev !== undefined ? prev.videoDanmakuText : '');
    const hasLive: boolean = item.liveStatus !== undefined || (prev !== undefined && prev.hasLiveStatus);
    const nextLiveStatus: number = item.liveStatus !== undefined
      ? item.liveStatus
      : (prev !== undefined ? prev.liveStatus : 0);
    const hasOrigLive: boolean = (item.origItem !== undefined && item.origItem.liveStatus !== undefined) ||
      (prev !== undefined && prev.hasOrigLiveStatus);
    const nextOrigLiveStatus: number = (item.origItem !== undefined && item.origItem.liveStatus !== undefined)
      ? item.origItem.liveStatus
      : (prev !== undefined ? prev.origLiveStatus : 0);

    const nextEntry: DynamicStatEntry = {
      dynId: id,
      videoBvid: resolveEntryVideoBvid(prev, item),
      videoAid: resolveEntryVideoAid(prev, item),
      likeCount: nextLikeCount,
      commentCount: nextCommentCount,
      forwardCount: nextForwardCount,
      isLiked: nextLiked,
      pubTime: nextPubTime,
      videoPlayText: nextPlayText,
      videoDanmakuText: nextDanmakuText,
      hasLiveStatus: hasLive,
      liveStatus: nextLiveStatus,
      hasOrigLiveStatus: hasOrigLive,
      origLiveStatus: nextOrigLiveStatus,
      updatedAt: nowMs,
      likeMutatedAt: nextLikeMutAt,
      commentMutatedAt: nextCommentMutAt,
      commentMutDir: nextCommentMutDir,
      forwardMutatedAt: nextForwardMutAt,
      hasFullStat: !isPartial || (prev !== undefined && prev.hasFullStat)
    };

    const changed: boolean = this.hasEntryChanged(prev, nextEntry);
    if (prev === undefined) {
      this.evictIfNeeded();
    }
    this.entries.set(id, nextEntry);
    return changed;
  }

  recordServerItems(items: DynamicFeedItem[], nowMs: number = Date.now()): boolean {
    let anyChanged: boolean = false;
    for (let i = 0; i < items.length; i++) {
      if (this.recordServerItem(items[i], nowMs)) {
        anyChanged = true;
      }
    }
    return anyChanged;
  }

  recordLikeMutation(
    dynId: string,
    nextLiked: boolean,
    nextLikeCount: number,
    fallbackCommentCount: number,
    fallbackForwardCount: number,
    baseItem?: DynamicFeedItem,
    nowMs: number = Date.now()
  ): boolean {
    if (dynId === '') {
      return false;
    }
    const prev: DynamicStatEntry | undefined = this.entries.get(dynId);
    const nextEntry: DynamicStatEntry = {
      dynId: dynId,
      videoBvid: resolveEntryVideoBvid(prev, baseItem),
      videoAid: resolveEntryVideoAid(prev, baseItem),
      likeCount: Math.max(0, nextLikeCount),
      commentCount: prev !== undefined ? prev.commentCount : Math.max(0, fallbackCommentCount),
      forwardCount: prev !== undefined ? prev.forwardCount : Math.max(0, fallbackForwardCount),
      isLiked: nextLiked,
      pubTime: prev !== undefined ? prev.pubTime : (baseItem !== undefined ? baseItem.pubTime : ''),
      videoPlayText: prev !== undefined ? prev.videoPlayText : (baseItem !== undefined ? baseItem.videoPlayText : ''),
      videoDanmakuText: prev !== undefined
        ? prev.videoDanmakuText
        : (baseItem !== undefined ? (baseItem.videoDanmakuText ?? '') : ''),
      hasLiveStatus: prev !== undefined
        ? prev.hasLiveStatus
        : (baseItem !== undefined && baseItem.liveStatus !== undefined),
      liveStatus: prev !== undefined
        ? prev.liveStatus
        : (baseItem !== undefined && baseItem.liveStatus !== undefined ? baseItem.liveStatus : 0),
      hasOrigLiveStatus: prev !== undefined
        ? prev.hasOrigLiveStatus
        : (baseItem !== undefined && baseItem.origItem !== undefined && baseItem.origItem.liveStatus !== undefined),
      origLiveStatus: prev !== undefined
        ? prev.origLiveStatus
        : (baseItem !== undefined && baseItem.origItem !== undefined && baseItem.origItem.liveStatus !== undefined
          ? baseItem.origItem.liveStatus
          : 0),
      updatedAt: nowMs,
      likeMutatedAt: nowMs,
      commentMutatedAt: prev !== undefined ? prev.commentMutatedAt : 0,
      commentMutDir: prev !== undefined ? prev.commentMutDir : 0,
      forwardMutatedAt: prev !== undefined ? prev.forwardMutatedAt : 0,
      hasFullStat: true
    };
    const changed: boolean = this.hasEntryChanged(prev, nextEntry);
    if (prev === undefined) {
      this.evictIfNeeded();
    }
    this.entries.set(dynId, nextEntry);
    return changed;
  }

  recordCommentDelta(
    dynId: string,
    delta: number,
    baseItem?: DynamicFeedItem,
    nowMs: number = Date.now()
  ): number {
    if (dynId === '' || delta === 0) {
      return baseItem !== undefined ? baseItem.commentCount : 0;
    }
    const prev: DynamicStatEntry | undefined = this.entries.get(dynId);
    const curBase: number = prev !== undefined
      ? prev.commentCount
      : (baseItem !== undefined ? baseItem.commentCount : 0);
    const nextCommentCount: number = Math.max(0, curBase + delta);
    const nextEntry: DynamicStatEntry = {
      dynId: dynId,
      videoBvid: resolveEntryVideoBvid(prev, baseItem),
      videoAid: resolveEntryVideoAid(prev, baseItem),
      likeCount: prev !== undefined ? prev.likeCount : (baseItem !== undefined ? Math.max(0, baseItem.likeCount) : 0),
      commentCount: nextCommentCount,
      forwardCount: prev !== undefined
        ? prev.forwardCount
        : (baseItem !== undefined ? Math.max(0, baseItem.forwardCount) : 0),
      isLiked: prev !== undefined ? prev.isLiked : (baseItem !== undefined ? baseItem.isLiked : false),
      pubTime: prev !== undefined ? prev.pubTime : (baseItem !== undefined ? baseItem.pubTime : ''),
      videoPlayText: prev !== undefined ? prev.videoPlayText : (baseItem !== undefined ? baseItem.videoPlayText : ''),
      videoDanmakuText: prev !== undefined
        ? prev.videoDanmakuText
        : (baseItem !== undefined ? (baseItem.videoDanmakuText ?? '') : ''),
      hasLiveStatus: prev !== undefined
        ? prev.hasLiveStatus
        : (baseItem !== undefined && baseItem.liveStatus !== undefined),
      liveStatus: prev !== undefined
        ? prev.liveStatus
        : (baseItem !== undefined && baseItem.liveStatus !== undefined ? baseItem.liveStatus : 0),
      hasOrigLiveStatus: prev !== undefined
        ? prev.hasOrigLiveStatus
        : (baseItem !== undefined && baseItem.origItem !== undefined && baseItem.origItem.liveStatus !== undefined),
      origLiveStatus: prev !== undefined
        ? prev.origLiveStatus
        : (baseItem !== undefined && baseItem.origItem !== undefined && baseItem.origItem.liveStatus !== undefined
          ? baseItem.origItem.liveStatus
          : 0),
      updatedAt: nowMs,
      likeMutatedAt: prev !== undefined ? prev.likeMutatedAt : 0,
      commentMutatedAt: nowMs,
      commentMutDir: delta > 0 ? 1 : -1,
      forwardMutatedAt: prev !== undefined ? prev.forwardMutatedAt : 0,
      hasFullStat: true
    };
    if (prev === undefined) {
      this.evictIfNeeded();
    }
    this.entries.set(dynId, nextEntry);
    return nextCommentCount;
  }

  recordCommentServerTotal(
    dynId: string,
    serverTotal: number,
    baseItem?: DynamicFeedItem,
    nowMs: number = Date.now()
  ): boolean {
    if (dynId === '' || !Number.isFinite(serverTotal) || serverTotal < 0) {
      return false;
    }
    const cleanTotal: number = Math.floor(serverTotal);
    const prev: DynamicStatEntry | undefined = this.entries.get(dynId);
    const commentGuardActive: boolean = prev !== undefined &&
      prev.commentMutatedAt > 0 &&
      (nowMs - prev.commentMutatedAt) >= 0 &&
      (nowMs - prev.commentMutatedAt) < DYN_STAT_MUTATION_GUARD_MS;

    let resolvedCount: number = cleanTotal;
    let nextCommentMutAt: number = 0;
    let nextCommentMutDir: number = 0;
    if (commentGuardActive && prev !== undefined) {
      if (prev.commentMutDir > 0 && cleanTotal < prev.commentCount) {
        resolvedCount = prev.commentCount;
        nextCommentMutAt = prev.commentMutatedAt;
        nextCommentMutDir = prev.commentMutDir;
      } else if (prev.commentMutDir < 0 && cleanTotal > prev.commentCount) {
        resolvedCount = prev.commentCount;
        nextCommentMutAt = prev.commentMutatedAt;
        nextCommentMutDir = prev.commentMutDir;
      }
    }

    if (prev !== undefined && prev.commentCount === resolvedCount && prev.commentMutatedAt === nextCommentMutAt) {
      return false;
    }

    const nextEntry: DynamicStatEntry = {
      dynId: dynId,
      videoBvid: resolveEntryVideoBvid(prev, baseItem),
      videoAid: resolveEntryVideoAid(prev, baseItem),
      likeCount: prev !== undefined ? prev.likeCount : (baseItem !== undefined ? Math.max(0, baseItem.likeCount) : 0),
      commentCount: resolvedCount,
      forwardCount: prev !== undefined
        ? prev.forwardCount
        : (baseItem !== undefined ? Math.max(0, baseItem.forwardCount) : 0),
      isLiked: prev !== undefined ? prev.isLiked : (baseItem !== undefined ? baseItem.isLiked : false),
      pubTime: prev !== undefined ? prev.pubTime : (baseItem !== undefined ? baseItem.pubTime : ''),
      videoPlayText: prev !== undefined ? prev.videoPlayText : (baseItem !== undefined ? baseItem.videoPlayText : ''),
      videoDanmakuText: prev !== undefined
        ? prev.videoDanmakuText
        : (baseItem !== undefined ? (baseItem.videoDanmakuText ?? '') : ''),
      hasLiveStatus: prev !== undefined
        ? prev.hasLiveStatus
        : (baseItem !== undefined && baseItem.liveStatus !== undefined),
      liveStatus: prev !== undefined
        ? prev.liveStatus
        : (baseItem !== undefined && baseItem.liveStatus !== undefined ? baseItem.liveStatus : 0),
      hasOrigLiveStatus: prev !== undefined
        ? prev.hasOrigLiveStatus
        : (baseItem !== undefined && baseItem.origItem !== undefined && baseItem.origItem.liveStatus !== undefined),
      origLiveStatus: prev !== undefined
        ? prev.origLiveStatus
        : (baseItem !== undefined && baseItem.origItem !== undefined && baseItem.origItem.liveStatus !== undefined
          ? baseItem.origItem.liveStatus
          : 0),
      updatedAt: nowMs,
      likeMutatedAt: prev !== undefined ? prev.likeMutatedAt : 0,
      commentMutatedAt: nextCommentMutAt,
      commentMutDir: nextCommentMutDir,
      forwardMutatedAt: prev !== undefined ? prev.forwardMutatedAt : 0,
      hasFullStat: true
    };
    const changed: boolean = this.hasEntryChanged(prev, nextEntry);
    if (prev === undefined) {
      this.evictIfNeeded();
    }
    this.entries.set(dynId, nextEntry);
    return changed;
  }

  recordForwardDelta(
    dynId: string,
    delta: number,
    baseItem?: DynamicFeedItem,
    nowMs: number = Date.now()
  ): number {
    if (dynId === '' || delta === 0) {
      return baseItem !== undefined ? baseItem.forwardCount : 0;
    }
    const prev: DynamicStatEntry | undefined = this.entries.get(dynId);
    const curBase: number = prev !== undefined
      ? prev.forwardCount
      : (baseItem !== undefined ? baseItem.forwardCount : 0);
    const nextForwardCount: number = Math.max(0, curBase + delta);
    const nextEntry: DynamicStatEntry = {
      dynId: dynId,
      videoBvid: resolveEntryVideoBvid(prev, baseItem),
      videoAid: resolveEntryVideoAid(prev, baseItem),
      likeCount: prev !== undefined ? prev.likeCount : (baseItem !== undefined ? Math.max(0, baseItem.likeCount) : 0),
      commentCount: prev !== undefined
        ? prev.commentCount
        : (baseItem !== undefined ? Math.max(0, baseItem.commentCount) : 0),
      forwardCount: nextForwardCount,
      isLiked: prev !== undefined ? prev.isLiked : (baseItem !== undefined ? baseItem.isLiked : false),
      pubTime: prev !== undefined ? prev.pubTime : (baseItem !== undefined ? baseItem.pubTime : ''),
      videoPlayText: prev !== undefined ? prev.videoPlayText : (baseItem !== undefined ? baseItem.videoPlayText : ''),
      videoDanmakuText: prev !== undefined
        ? prev.videoDanmakuText
        : (baseItem !== undefined ? (baseItem.videoDanmakuText ?? '') : ''),
      hasLiveStatus: prev !== undefined
        ? prev.hasLiveStatus
        : (baseItem !== undefined && baseItem.liveStatus !== undefined),
      liveStatus: prev !== undefined
        ? prev.liveStatus
        : (baseItem !== undefined && baseItem.liveStatus !== undefined ? baseItem.liveStatus : 0),
      hasOrigLiveStatus: prev !== undefined
        ? prev.hasOrigLiveStatus
        : (baseItem !== undefined && baseItem.origItem !== undefined && baseItem.origItem.liveStatus !== undefined),
      origLiveStatus: prev !== undefined
        ? prev.origLiveStatus
        : (baseItem !== undefined && baseItem.origItem !== undefined && baseItem.origItem.liveStatus !== undefined
          ? baseItem.origItem.liveStatus
          : 0),
      updatedAt: nowMs,
      likeMutatedAt: prev !== undefined ? prev.likeMutatedAt : 0,
      commentMutatedAt: prev !== undefined ? prev.commentMutatedAt : 0,
      commentMutDir: prev !== undefined ? prev.commentMutDir : 0,
      forwardMutatedAt: nowMs,
      hasFullStat: true
    };
    if (prev === undefined) {
      this.evictIfNeeded();
    }
    this.entries.set(dynId, nextEntry);
    return nextForwardCount;
  }

  getLikeMutatedAt(dynId: string): number {
    const entry: DynamicStatEntry | undefined = dynId !== '' ? this.entries.get(dynId) : undefined;
    return entry !== undefined ? entry.likeMutatedAt : 0;
  }

  /** 乐观点赞请求失败时精准回滚本地状态与 15s 写保护时间戳，避免残留假状态或假锁 */
  revertLikeMutation(
    dynId: string,
    prevLiked: boolean,
    prevLikeCount: number,
    prevLikeMutatedAt: number,
    nowMs: number = Date.now()
  ): boolean {
    if (dynId === '') {
      return false;
    }
    const prev: DynamicStatEntry | undefined = this.entries.get(dynId);
    if (prev === undefined) {
      return false;
    }
    const nextCount: number = Math.max(0, Number.isFinite(prevLikeCount) ? Math.floor(prevLikeCount) : 0);
    const nextMutAt: number = Math.max(0, Number.isFinite(prevLikeMutatedAt) ? Math.floor(prevLikeMutatedAt) : 0);
    const changed: boolean = prev.isLiked !== prevLiked ||
      prev.likeCount !== nextCount ||
      prev.likeMutatedAt !== nextMutAt;
    if (!changed) {
      return false;
    }
    const nextEntry: DynamicStatEntry = {
      dynId: prev.dynId,
      videoBvid: prev.videoBvid,
      videoAid: prev.videoAid,
      likeCount: nextCount,
      commentCount: prev.commentCount,
      forwardCount: prev.forwardCount,
      isLiked: prevLiked,
      pubTime: prev.pubTime,
      videoPlayText: prev.videoPlayText,
      videoDanmakuText: prev.videoDanmakuText,
      hasLiveStatus: prev.hasLiveStatus,
      liveStatus: prev.liveStatus,
      hasOrigLiveStatus: prev.hasOrigLiveStatus,
      origLiveStatus: prev.origLiveStatus,
      updatedAt: nowMs,
      likeMutatedAt: nextMutAt,
      commentMutatedAt: prev.commentMutatedAt,
      commentMutDir: prev.commentMutDir,
      forwardMutatedAt: prev.forwardMutatedAt,
      hasFullStat: prev.hasFullStat
    };
    this.entries.set(dynId, nextEntry);
    return true;
  }

  /**
   * 播放页 / Story 页 / 听视频页视频点赞或关系态回同步到对应的视频动态条目（仅匹配非转发的稿件动态）：
   * - isLocalMutation=true：用户主动点赞/投币带赞/三连，立即覆盖并开启 15s 读库延迟保护；
   * - isLocalMutation=false：被动 fetchVideoRelation 拉取，若 15s 本地写保护仍在生效则不反向回弹。
   */
  syncVideoLikeState(
    bvid: string,
    aid: number,
    liked: boolean,
    exactLikeCount?: number,
    isLocalMutation: boolean = true,
    nowMs: number = Date.now()
  ): boolean {
    const cleanBv: string = bvid.trim();
    const cleanAid: number = (Number.isFinite(aid) && aid > 0) ? Math.floor(aid) : 0;
    if (cleanBv === '' && cleanAid <= 0) {
      return false;
    }
    const hasExact: boolean = exactLikeCount !== undefined && Number.isFinite(exactLikeCount) && exactLikeCount >= 0;
    const safeExact: number = hasExact ? Math.floor(exactLikeCount as number) : 0;
    let anyChanged: boolean = false;
    const updates: DynamicStatEntry[] = [];
    this.entries.forEach((prev: DynamicStatEntry) => {
      const bvMatch: boolean = cleanBv !== '' && prev.videoBvid !== '' && prev.videoBvid === cleanBv;
      const aidMatch: boolean = cleanAid > 0 && prev.videoAid > 0 && prev.videoAid === cleanAid;
      if (!bvMatch && !aidMatch) {
        return;
      }
      const likeGuardActive: boolean = prev.likeMutatedAt > 0 &&
        (nowMs - prev.likeMutatedAt) >= 0 &&
        (nowMs - prev.likeMutatedAt) < DYN_STAT_MUTATION_GUARD_MS;
      if (!isLocalMutation && likeGuardActive && prev.isLiked !== liked) {
        return;
      }
      const nextCount: number = hasExact
        ? safeExact
        : (prev.isLiked !== liked ? Math.max(0, prev.likeCount + (liked ? 1 : -1)) : prev.likeCount);
      const nextMutAt: number = isLocalMutation ? nowMs : 0;
      if (prev.isLiked === liked && prev.likeCount === nextCount && prev.likeMutatedAt === nextMutAt) {
        return;
      }
      updates.push({
        dynId: prev.dynId,
        videoBvid: prev.videoBvid !== '' ? prev.videoBvid : cleanBv,
        videoAid: prev.videoAid > 0 ? prev.videoAid : cleanAid,
        likeCount: nextCount,
        commentCount: prev.commentCount,
        forwardCount: prev.forwardCount,
        isLiked: liked,
        pubTime: prev.pubTime,
        videoPlayText: prev.videoPlayText,
        videoDanmakuText: prev.videoDanmakuText,
        hasLiveStatus: prev.hasLiveStatus,
        liveStatus: prev.liveStatus,
        hasOrigLiveStatus: prev.hasOrigLiveStatus,
        origLiveStatus: prev.origLiveStatus,
        updatedAt: nowMs,
        likeMutatedAt: nextMutAt,
        commentMutatedAt: prev.commentMutatedAt,
        commentMutDir: prev.commentMutDir,
        forwardMutatedAt: prev.forwardMutatedAt,
        hasFullStat: prev.hasFullStat
      });
    });
    for (let i = 0; i < updates.length; i++) {
      this.entries.set(updates[i].dynId, updates[i]);
      anyChanged = true;
    }
    return anyChanged;
  }

  applyToDetailItem(item: DynamicFeedItem): DynamicFeedItem {
    if (item.id === '') {
      return item;
    }
    const snap: DynamicStatEntry | undefined = this.entries.get(item.id);
    if (snap === undefined) {
      return item;
    }
    const nextPubTime: string = item.pubTime !== '' ? item.pubTime : snap.pubTime;
    const nextPlayText: string = snap.videoPlayText !== '' ? snap.videoPlayText : item.videoPlayText;
    const nextDanmakuText: string | undefined = snap.videoDanmakuText !== ''
      ? snap.videoDanmakuText
      : item.videoDanmakuText;
    const nextLiveStatus: number | undefined = snap.hasLiveStatus ? snap.liveStatus : item.liveStatus;
    const origLiveChanged: boolean = item.origItem !== undefined &&
      snap.hasOrigLiveStatus &&
      item.origItem.liveStatus !== snap.origLiveStatus;

    if (
      item.likeCount === snap.likeCount &&
      item.commentCount === snap.commentCount &&
      item.forwardCount === snap.forwardCount &&
      item.isLiked === snap.isLiked &&
      item.pubTime === nextPubTime &&
      item.videoPlayText === nextPlayText &&
      item.videoDanmakuText === nextDanmakuText &&
      item.liveStatus === nextLiveStatus &&
      !origLiveChanged
    ) {
      return item;
    }

    return cloneDynamicItemWithStat(item, {
      likeCount: snap.likeCount,
      commentCount: snap.commentCount,
      forwardCount: snap.forwardCount,
      isLiked: snap.isLiked,
      pubTime: nextPubTime,
      videoPlayText: nextPlayText,
      videoDanmakuText: nextDanmakuText,
      liveStatus: nextLiveStatus,
      origLiveStatus: snap.hasOrigLiveStatus ? snap.origLiveStatus : undefined
    });
  }

  applyToItem(item: DynamicFeedItem): DynamicFeedItem {
    if (item.id === '') {
      return item;
    }
    const snap: DynamicStatEntry | undefined = this.entries.get(item.id);
    if (snap === undefined) {
      return item;
    }
    const nextPubTime: string = snap.pubTime !== '' ? snap.pubTime : item.pubTime;
    const nextPlayText: string = snap.videoPlayText !== '' ? snap.videoPlayText : item.videoPlayText;
    const nextDanmakuText: string | undefined = snap.videoDanmakuText !== ''
      ? snap.videoDanmakuText
      : item.videoDanmakuText;
    const nextLiveStatus: number | undefined = snap.hasLiveStatus ? snap.liveStatus : item.liveStatus;
    const origLiveChanged: boolean = item.origItem !== undefined &&
      snap.hasOrigLiveStatus &&
      item.origItem.liveStatus !== snap.origLiveStatus;

    if (
      item.likeCount === snap.likeCount &&
      item.commentCount === snap.commentCount &&
      item.forwardCount === snap.forwardCount &&
      item.isLiked === snap.isLiked &&
      item.pubTime === nextPubTime &&
      item.videoPlayText === nextPlayText &&
      item.videoDanmakuText === nextDanmakuText &&
      item.liveStatus === nextLiveStatus &&
      !origLiveChanged
    ) {
      return item;
    }

    return cloneDynamicItemWithStat(item, {
      likeCount: snap.likeCount,
      commentCount: snap.commentCount,
      forwardCount: snap.forwardCount,
      isLiked: snap.isLiked,
      pubTime: nextPubTime,
      videoPlayText: nextPlayText,
      videoDanmakuText: nextDanmakuText,
      liveStatus: nextLiveStatus,
      origLiveStatus: snap.hasOrigLiveStatus ? snap.origLiveStatus : undefined
    });
  }

  mergeDetailItemWithChanged(
    prev: DynamicFeedItem,
    full: DynamicFeedItem,
    nowMs: number = Date.now()
  ): DynamicDetailMergeOutcome {
    const targetId: string = full.id !== '' ? full.id : prev.id;
    const existingSnap: DynamicStatEntry | undefined = targetId !== '' ? this.entries.get(targetId) : undefined;
    const existingFeedPubTime: string = (existingSnap !== undefined && existingSnap.pubTime !== '')
      ? existingSnap.pubTime
      : prev.pubTime;
    // 列表已展示的时间格式与详情接口返回不一致时保留列表原文案，列表/详情/共享注册表统一展示，杜绝进页后二次翻转
    const registryPubTime: string = resolveDetailPubTime(existingFeedPubTime, full.pubTime);
    const normalizedFull: DynamicFeedItem = (targetId === full.id && registryPubTime === full.pubTime)
      ? full
      : {
          id: targetId,
          type: full.type,
          authorMid: full.authorMid,
          authorName: full.authorName,
          authorFace: full.authorFace,
          authorOfficialVerify: full.authorOfficialVerify,
          pubTime: registryPubTime,
          pubAction: full.pubAction,
          text: full.text,
          images: full.images,
          videoBvid: full.videoBvid,
          videoAid: full.videoAid,
          videoTitle: full.videoTitle,
          videoCover: full.videoCover,
          videoDurationText: full.videoDurationText,
          videoPlayText: full.videoPlayText,
          videoDanmakuText: full.videoDanmakuText,
          likeCount: full.likeCount,
          commentCount: full.commentCount,
          forwardCount: full.forwardCount,
          isLiked: full.isLiked,
          commentOid: full.commentOid,
          commentType: full.commentType,
          origAuthorName: full.origAuthorName,
          origText: full.origText,
          origVideoBvid: full.origVideoBvid,
          origVideoTitle: full.origVideoTitle,
          origVideoCover: full.origVideoCover,
          isGoods: full.isGoods,
          isChargeOnly: full.isChargeOnly,
          isLottery: full.isLottery,
          liveRoomId: full.liveRoomId,
          liveTitle: full.liveTitle,
          liveCover: full.liveCover,
          liveArea: full.liveArea,
          liveStatus: full.liveStatus,
          reserve: full.reserve,
          origReserve: full.origReserve,
          origItem: full.origItem,
          contentNotice: full.contentNotice,
          contentNoticeLink: full.contentNoticeLink,
          isAigc: full.isAigc,
          jumpLinks: full.jumpLinks,
          upowerQa: full.upowerQa,
          pgcSeasonId: full.pgcSeasonId,
          pgcEpId: full.pgcEpId,
          pgcTitle: full.pgcTitle,
          pgcCover: full.pgcCover,
          pgcBadge: full.pgcBadge,
          pgcJumpUrl: full.pgcJumpUrl,
          isPgcAuthor: full.isPgcAuthor
        };

    const changed: boolean = this.recordServerItem(normalizedFull, nowMs, false);
    const snap: DynamicStatEntry | undefined = targetId !== '' ? this.entries.get(targetId) : undefined;
    const detailPubTime: string = (snap !== undefined && snap.pubTime !== '')
      ? snap.pubTime
      : registryPubTime;

    const cleanFullText: string = normalizeDynamicBodyText(full.text);
    const cleanPrevText: string = normalizeDynamicBodyText(prev.text);
    const cleanFullOrigText: string = normalizeDynamicBodyText(full.origText);
    const cleanPrevOrigText: string = normalizeDynamicBodyText(prev.origText);

    const merged: DynamicFeedItem = {
      id: targetId,
      type: full.type !== '' ? full.type : prev.type,
      authorMid: full.isPgcAuthor === true ? 0 : (full.authorMid > 0 ? full.authorMid : prev.authorMid),
      authorName: full.authorName !== '' ? full.authorName : prev.authorName,
      authorFace: full.authorFace !== '' ? full.authorFace : prev.authorFace,
      authorOfficialVerify: full.authorOfficialVerify !== undefined ? full.authorOfficialVerify : prev.authorOfficialVerify,
      pubTime: detailPubTime,
      pubAction: full.pubAction !== '' ? full.pubAction : prev.pubAction,
      text: cleanFullText !== '' ? cleanFullText : cleanPrevText,
      images: full.images.length > 0 ? full.images : prev.images,
      videoBvid: full.videoBvid !== '' ? full.videoBvid : prev.videoBvid,
      videoAid: full.videoAid > 0 ? full.videoAid : prev.videoAid,
      videoTitle: full.videoTitle !== '' ? full.videoTitle : prev.videoTitle,
      videoCover: full.videoCover !== '' ? full.videoCover : prev.videoCover,
      videoDurationText: full.videoDurationText !== '' ? full.videoDurationText : prev.videoDurationText,
      videoPlayText: (snap !== undefined && snap.videoPlayText !== '')
        ? snap.videoPlayText
        : (full.videoPlayText !== '' ? full.videoPlayText : prev.videoPlayText),
      videoDanmakuText: (snap !== undefined && snap.videoDanmakuText !== '')
        ? snap.videoDanmakuText
        : ((full.videoDanmakuText !== undefined && full.videoDanmakuText !== '')
          ? full.videoDanmakuText
          : prev.videoDanmakuText),
      likeCount: snap !== undefined ? snap.likeCount : Math.max(0, full.likeCount),
      commentCount: snap !== undefined ? snap.commentCount : Math.max(0, full.commentCount),
      forwardCount: snap !== undefined ? snap.forwardCount : Math.max(0, full.forwardCount),
      isLiked: snap !== undefined ? snap.isLiked : full.isLiked,
      commentOid: full.commentOid !== '' ? full.commentOid : prev.commentOid,
      commentType: full.commentType > 0 ? full.commentType : prev.commentType,
      origAuthorName: full.origAuthorName !== '' ? full.origAuthorName : prev.origAuthorName,
      origText: cleanFullOrigText !== '' ? cleanFullOrigText : cleanPrevOrigText,
      origVideoBvid: full.origVideoBvid !== '' ? full.origVideoBvid : prev.origVideoBvid,
      origVideoTitle: full.origVideoTitle !== '' ? full.origVideoTitle : prev.origVideoTitle,
      origVideoCover: full.origVideoCover !== '' ? full.origVideoCover : prev.origVideoCover,
      isGoods: full.isGoods ?? prev.isGoods,
      isChargeOnly: full.isChargeOnly ?? prev.isChargeOnly,
      isLottery: (full.isLottery === true || prev.isLottery === true) ? true : undefined,
      liveRoomId: (full.liveRoomId ?? 0) > 0 ? full.liveRoomId : prev.liveRoomId,
      liveTitle: (full.liveTitle !== undefined && full.liveTitle !== '') ? full.liveTitle : prev.liveTitle,
      liveCover: (full.liveCover !== undefined && full.liveCover !== '') ? full.liveCover : prev.liveCover,
      liveArea: (full.liveArea !== undefined && full.liveArea !== '') ? full.liveArea : prev.liveArea,
      liveStatus: (snap !== undefined && snap.hasLiveStatus) ? snap.liveStatus : (full.liveStatus ?? prev.liveStatus),
      reserve: full.reserve !== undefined ? full.reserve : prev.reserve,
      origReserve: full.origReserve !== undefined ? full.origReserve : prev.origReserve,
      origItem: full.origItem !== undefined ? full.origItem : prev.origItem,
      contentNotice: (full.contentNotice !== undefined && full.contentNotice !== '')
        ? full.contentNotice
        : prev.contentNotice,
      contentNoticeLink: (full.contentNoticeLink !== undefined && full.contentNoticeLink !== '')
        ? full.contentNoticeLink
        : prev.contentNoticeLink,
      isAigc: (full.isAigc === true || prev.isAigc === true) ? true : undefined,
      jumpLinks: (full.jumpLinks !== undefined && full.jumpLinks.length > 0) ? full.jumpLinks : prev.jumpLinks,
      upowerQa: full.upowerQa !== undefined ? full.upowerQa : prev.upowerQa,
      pgcSeasonId: (full.pgcSeasonId ?? 0) > 0 ? full.pgcSeasonId : prev.pgcSeasonId,
      pgcEpId: (full.pgcEpId ?? 0) > 0 ? full.pgcEpId : prev.pgcEpId,
      pgcTitle: (full.pgcTitle !== undefined && full.pgcTitle !== '') ? full.pgcTitle : prev.pgcTitle,
      pgcCover: (full.pgcCover !== undefined && full.pgcCover !== '') ? full.pgcCover : prev.pgcCover,
      pgcBadge: (full.pgcBadge !== undefined && full.pgcBadge !== '') ? full.pgcBadge : prev.pgcBadge,
      pgcJumpUrl: (full.pgcJumpUrl !== undefined && full.pgcJumpUrl !== '') ? full.pgcJumpUrl : prev.pgcJumpUrl,
      isPgcAuthor: (full.isPgcAuthor === true || prev.isPgcAuthor === true) ? true : undefined
    };
    return { item: merged, changed: changed };
  }

  mergeDetailItem(prev: DynamicFeedItem, full: DynamicFeedItem, nowMs: number = Date.now()): DynamicFeedItem {
    return this.mergeDetailItemWithChanged(prev, full, nowMs).item;
  }
}

export interface DynamicDetailMergeOutcome {
  item: DynamicFeedItem;
  changed: boolean;
}

export class DynamicStatStore {
  private static readonly registry: DynamicStatRegistry = new DynamicStatRegistry();

  private static bumpRev(): void {
    const cur: number = AppStorage.get<number>(StorageKeys.DYN_STAT_REV) ?? 0;
    AppStorage.setOrCreate(StorageKeys.DYN_STAT_REV, cur + 1);
  }

  static syncAccountMid(mid: number): void {
    if (DynamicStatStore.registry.syncAccountMid(mid)) {
      DynamicStatStore.bumpRev();
    }
  }

  static clear(): void {
    if (DynamicStatStore.registry.clear()) {
      DynamicStatStore.bumpRev();
    }
  }

  static recordServerItem(item: DynamicFeedItem, partialOpus?: boolean): void {
    if (DynamicStatStore.registry.recordServerItem(item, Date.now(), partialOpus)) {
      DynamicStatStore.bumpRev();
    }
  }

  static recordServerItems(items: DynamicFeedItem[]): void {
    if (DynamicStatStore.registry.recordServerItems(items, Date.now())) {
      DynamicStatStore.bumpRev();
    }
  }

  static recordLikeMutation(
    dynId: string,
    nextLiked: boolean,
    nextLikeCount: number,
    fallbackCommentCount: number,
    fallbackForwardCount: number,
    baseItem?: DynamicFeedItem
  ): void {
    DynamicStatStore.registry.recordLikeMutation(
      dynId,
      nextLiked,
      nextLikeCount,
      fallbackCommentCount,
      fallbackForwardCount,
      baseItem,
      Date.now()
    );
    DynamicStatStore.bumpRev();
  }

  static recordCommentDelta(dynId: string, delta: number, baseItem?: DynamicFeedItem): number {
    const next: number = DynamicStatStore.registry.recordCommentDelta(dynId, delta, baseItem, Date.now());
    DynamicStatStore.bumpRev();
    return next;
  }

  static recordCommentServerTotal(dynId: string, serverTotal: number, baseItem?: DynamicFeedItem): void {
    if (DynamicStatStore.registry.recordCommentServerTotal(dynId, serverTotal, baseItem, Date.now())) {
      DynamicStatStore.bumpRev();
    }
  }

  static recordForwardDelta(dynId: string, delta: number, baseItem?: DynamicFeedItem): number {
    const next: number = DynamicStatStore.registry.recordForwardDelta(dynId, delta, baseItem, Date.now());
    DynamicStatStore.bumpRev();
    return next;
  }

  static getLikeMutatedAt(dynId: string): number {
    return DynamicStatStore.registry.getLikeMutatedAt(dynId);
  }

  static revertLikeMutation(
    dynId: string,
    prevLiked: boolean,
    prevLikeCount: number,
    prevLikeMutatedAt: number
  ): void {
    if (DynamicStatStore.registry.revertLikeMutation(dynId, prevLiked, prevLikeCount, prevLikeMutatedAt, Date.now())) {
      DynamicStatStore.bumpRev();
    }
  }

  static syncVideoLikeState(
    bvid: string,
    aid: number,
    liked: boolean,
    exactLikeCount?: number,
    isLocalMutation: boolean = true
  ): void {
    if (DynamicStatStore.registry.syncVideoLikeState(bvid, aid, liked, exactLikeCount, isLocalMutation, Date.now())) {
      DynamicStatStore.bumpRev();
    }
  }

  static applyToItem(item: DynamicFeedItem): DynamicFeedItem {
    return DynamicStatStore.registry.applyToItem(item);
  }

  static applyToDetailItem(item: DynamicFeedItem): DynamicFeedItem {
    return DynamicStatStore.registry.applyToDetailItem(item);
  }

  static statSignature(dynId: string): string {
    return DynamicStatStore.registry.statSignature(dynId);
  }

  static mergeDetailItem(prev: DynamicFeedItem, full: DynamicFeedItem): DynamicFeedItem {
    const outcome: DynamicDetailMergeOutcome = DynamicStatStore.registry.mergeDetailItemWithChanged(prev, full, Date.now());
    if (outcome.changed) {
      DynamicStatStore.bumpRev();
    }
    return outcome.item;
  }
}
