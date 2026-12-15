import { PlayerRouteParam, VideoCardItem, VideoDetailModel } from './Types';
import { bvToAv } from '../core/net/Md5';

export type VideoNotInterestedReason = 'content' | 'watched' | 'zone' | 'up';

/** 返回可用于屏蔽与推荐反馈的真实分区名；直播与 Story 占位标签「竖屏」返回空串防止误屏蔽整个竖屏流 */
export function resolveNotInterestedZone(tname: string, isLive: boolean): string {
  if (isLive) {
    return '';
  }
  const clean: string = tname.trim();
  if (clean === '' || clean === '竖屏') {
    return '';
  }
  return clean;
}

/** 将语义原因映射为 B 站 /x/web-interface/feedback/dislike 的 reason_id */
export function resolveNotInterestedReasonId(reason: VideoNotInterestedReason): number {
  if (reason === 'up') {
    return 4;
  }
  if (reason === 'zone') {
    return 3;
  }
  if (reason === 'watched') {
    return 13;
  }
  return 1;
}

/** 与 PrefsStore.videoFeedbackKey 保持完全一致的纯函数视频标识键（零 SDK 依赖） */
export function videoFeedbackKeyOf(item: VideoCardItem): string {
  if (item.isLive) {
    return item.roomId > 0 ? ('live_' + String(item.roomId)) : '';
  }
  if (item.bvid !== '') {
    return item.bvid;
  }
  if (item.aid > 0) {
    return 'aid_' + String(item.aid);
  }
  return '';
}

/** 判断候选视频是否应随本次「不感兴趣」负反馈一并移除（同视频 / 同 UP / 同真实分区） */
export function matchesNotInterestedFilter(
  candidate: VideoCardItem,
  target: VideoCardItem,
  reason: VideoNotInterestedReason
): boolean {
  if (candidate.id !== '' && target.id !== '' && candidate.id === target.id) {
    return true;
  }
  const targetKey: string = videoFeedbackKeyOf(target);
  if (targetKey !== '' && videoFeedbackKeyOf(candidate) === targetKey) {
    return true;
  }
  if (reason === 'up' && target.ownerMid > 0 && candidate.ownerMid === target.ownerMid) {
    return true;
  }
  const targetZone: string = resolveNotInterestedZone(target.tname, target.isLive).toLowerCase();
  if (reason === 'zone' && !candidate.isLive && targetZone !== '') {
    const candZone: string = resolveNotInterestedZone(candidate.tname, candidate.isLive).toLowerCase();
    if (candZone !== '' && candZone.indexOf(targetZone) >= 0) {
      return true;
    }
  }
  return false;
}

export interface PlayerFeedbackCardInput {
  currentBvid: string;
  currentAid: number;
  currentCid: number;
  detail: VideoDetailModel | null;
  param: PlayerRouteParam;
  videoW: number;
  videoH: number;
  durationMs: number;
  currentMs: number;
  likeCount: number;
  currentTrackId: string;
}

export interface PlayerMoreFeedbackMeta {
  videoKey: string;
  title: string;
  ownerName: string;
  ownerMid: number;
  zoneName: string;
}

/** 供播放页更多工具箱直接展示当前视频的负反馈元信息（优先匹配当前 bvid 的 detail，缺失且同视频时回落路由 param） */
export function resolvePlayerMoreFeedbackMeta(
  currentBvid: string,
  currentAid: number,
  detail: VideoDetailModel | null,
  param: PlayerRouteParam
): PlayerMoreFeedbackMeta {
  const bvid: string = currentBvid.trim();
  const matched: boolean = detail !== null && (bvid === '' || detail.bvid === bvid);
  const useParamFallback: boolean = bvid === '' || param.bvid === bvid;
  return {
    videoKey: bvid !== '' ? bvid : String(currentAid),
    title: matched && detail !== null && detail.title !== '' ? detail.title : (useParamFallback ? param.title : ''),
    ownerName: matched && detail !== null && detail.ownerName !== '' ? detail.ownerName : (useParamFallback ? param.ownerName : ''),
    ownerMid: matched && detail !== null && detail.ownerMid > 0 ? detail.ownerMid : (useParamFallback ? param.ownerMid : 0),
    zoneName: matched && detail !== null && detail.tname !== '' ? detail.tname : (useParamFallback ? (param.tname ?? '') : '')
  };
}

/** 将普通播放页当前正在观看的视频状态归整为与首页共享的 VideoCardItem 反馈载体 */
export function buildPlayerFeedbackCard(input: PlayerFeedbackCardInput): VideoCardItem | null {
  const bvid: string = input.currentBvid.trim();
  const matched: boolean = input.detail !== null && (bvid === '' || input.detail.bvid === bvid);
  const d: VideoDetailModel | null = matched ? input.detail : null;
  let aid: number = d !== null && d.aid > 0 ? d.aid : input.currentAid;
  if (aid <= 0 && input.param.aid > 0 && (bvid === '' || input.param.bvid === bvid)) {
    aid = input.param.aid;
  }
  if (aid <= 0 && bvid !== '') {
    aid = bvToAv(bvid);
  }
  if (bvid === '' && aid <= 0) {
    return null;
  }
  const useParamFallback: boolean = bvid === '' || input.param.bvid === bvid;
  const rawTname: string = d !== null && d.tname.trim() !== ''
    ? d.tname.trim()
    : (useParamFallback && input.param.tname !== undefined ? input.param.tname.trim() : '');
  const resolvedTid: number | undefined = d !== null && d.tid !== undefined && d.tid > 0
    ? d.tid
    : (useParamFallback && input.param.tid !== undefined && input.param.tid > 0 ? input.param.tid : undefined);
  const resolvedTrackId: string | undefined = input.currentTrackId.trim() !== ''
    ? input.currentTrackId.trim()
    : (useParamFallback && input.param.trackId !== undefined && input.param.trackId.trim() !== ''
      ? input.param.trackId.trim()
      : undefined);
  const ownerMid: number = d !== null && d.ownerMid > 0
    ? d.ownerMid
    : (useParamFallback ? input.param.ownerMid : 0);
  const ownerName: string = d !== null && d.ownerName !== ''
    ? d.ownerName
    : (useParamFallback ? input.param.ownerName : '');
  const ownerFace: string = d !== null && d.ownerFace !== ''
    ? d.ownerFace
    : (useParamFallback ? input.param.ownerFace : '');
  const title: string = d !== null && d.title !== ''
    ? d.title
    : (useParamFallback ? input.param.title : '');
  const cover: string = d !== null && d.cover !== ''
    ? d.cover
    : (useParamFallback ? input.param.cover : '');
  const resolvedW: number | undefined = input.videoW > 0
    ? input.videoW
    : (d !== null && d.width !== undefined && d.width > 0
      ? d.width
      : (useParamFallback ? input.param.videoWidth : undefined));
  const resolvedH: number | undefined = input.videoH > 0
    ? input.videoH
    : (d !== null && d.height !== undefined && d.height > 0
      ? d.height
      : (useParamFallback ? input.param.videoHeight : undefined));

  return {
    id: 'player_fb_' + (bvid !== '' ? bvid : String(aid)),
    bvid: bvid,
    aid: aid,
    cid: input.currentCid > 0 ? input.currentCid : (d !== null ? d.cid : 0),
    title: title,
    cover: cover,
    ownerName: ownerName,
    ownerMid: ownerMid,
    ownerFace: ownerFace,
    viewCount: d !== null ? d.viewCount : (useParamFallback ? (input.param.viewCount ?? 0) : 0),
    danmakuCount: d !== null ? d.danmakuCount : 0,
    likeCount: input.likeCount > 0 ? input.likeCount : (d !== null ? d.likeCount : 0),
    duration: d !== null && d.duration > 0
      ? d.duration
      : (input.durationMs > 0 ? Math.floor(input.durationMs / 1000) : (useParamFallback ? input.param.duration : 0)),
    pubdate: d !== null ? d.pubdate : 0,
    tname: rawTname,
    badgeText: '',
    isLive: false,
    roomId: 0,
    progressSec: Math.max(0, Math.floor(input.currentMs / 1000)),
    width: resolvedW,
    height: resolvedH,
    tid: resolvedTid,
    trackId: resolvedTrackId
  };
}

/** 将直播间当前观看状态归整为与首页直播卡片共享的 VideoCardItem 反馈载体 */
export function buildLiveFeedbackCard(
  roomId: number,
  title: string,
  cover: string,
  anchorMid: number,
  anchorName: string,
  anchorFace: string = ''
): VideoCardItem | null {
  const safeRoom: number = Math.floor(roomId);
  if (safeRoom <= 0) {
    return null;
  }
  return {
    id: 'live_fb_' + String(safeRoom),
    bvid: '',
    aid: 0,
    cid: 0,
    title: title,
    cover: cover,
    ownerName: anchorName,
    ownerMid: Math.max(0, Math.floor(anchorMid)),
    ownerFace: anchorFace,
    viewCount: 0,
    danmakuCount: 0,
    likeCount: 0,
    duration: 0,
    pubdate: 0,
    tname: '',
    badgeText: '直播',
    isLive: true,
    roomId: safeRoom,
    progressSec: 0
  };
}

export interface PlayerNotInterestedNextPlan {
  source: 'playlist' | 'related' | 'none';
  item: VideoCardItem | null;
  nextPlaylistIdx: number;
  filteredRelated: VideoCardItem[];
}

/**
 * 播放页标记当前视频「不感兴趣」后的过滤与切下一集决策（纯函数）：
 * - 先按负反馈规则过滤相关推荐（避免切入刚屏蔽 UP 或同分区的下一个视频）；
 * - 若处于外部播放队列，跳过后续命中过滤的项，选出下一条有效队列视频；
 * - 否则从过滤后的相关推荐中挑选第一条不同视频（绝不切到当前被厌恶视频的 P2 / 下一集）；
 * - 均无可用候选时返回 source='none'，交由宿主决定返回上一页或暂停。
 */
export function pickNextPlayerVideoAfterNotInterested(
  target: VideoCardItem,
  reason: VideoNotInterestedReason,
  playlistItems: VideoCardItem[],
  playlistIdx: number,
  related: VideoCardItem[]
): PlayerNotInterestedNextPlan {
  const filteredRelated: VideoCardItem[] = related.filter(
    (v: VideoCardItem) => !matchesNotInterestedFilter(v, target, reason)
  );
  const targetKey: string = videoFeedbackKeyOf(target);

  if (playlistItems.length > 1 && playlistIdx >= 0) {
    for (let i = playlistIdx + 1; i < playlistItems.length; i++) {
      const cand: VideoCardItem = playlistItems[i];
      const candKey: string = videoFeedbackKeyOf(cand);
      if (candKey !== '' && candKey !== targetKey && !matchesNotInterestedFilter(cand, target, reason)) {
        return {
          source: 'playlist',
          item: cand,
          nextPlaylistIdx: i,
          filteredRelated: filteredRelated
        };
      }
    }
  }

  for (let i = 0; i < filteredRelated.length; i++) {
    const cand: VideoCardItem = filteredRelated[i];
    const candKey: string = videoFeedbackKeyOf(cand);
    if (candKey !== '' && candKey !== targetKey) {
      return {
        source: 'related',
        item: cand,
        nextPlaylistIdx: playlistIdx,
        filteredRelated: filteredRelated
      };
    }
  }

  return {
    source: 'none',
    item: null,
    nextPlaylistIdx: playlistIdx,
    filteredRelated: filteredRelated
  };
}

export interface StoryNotInterestedPlan {
  /** 需从列表尾部/后续缓冲区删除的下标（严格 > currentIndex 且降序排列，保证不偏移当前滑块索引） */
  removeFutureIndicesDesc: number[];
  /** autoNext 时应立即滑往的目标下标，无可用后续条时为 -1 */
  nextIndex: number;
  shouldAdvanceNow: boolean;
  shouldAwaitLoadMore: boolean;
  shouldClearEntrySeed: boolean;
  /** 删除后续命中项后，当前滑块之后还剩余的可用条数 */
  remainingAfterCurrent: number;
}

/**
 * Story 竖屏连刷标记「不感兴趣」的纯状态机计划：
 * - 仅剔除 currentIndex 之后命中负反馈的待看缓冲条（降序删避免 Swiper 当前索引漂移或 Surface 闪烁）；
 * - 若当前视频是入口锚点种子（或屏蔽了 UP / 分区），立即释放入口种子防止后续翻页继续拉回同类内容；
 * - 开启自动切下一个时：后续有条则直接平滑滑至 currentIndex + 1，位于队尾则触发补拉并在到达后自动前滑。
 */
export function planStoryNotInterested(
  items: VideoCardItem[],
  currentIndex: number,
  reason: VideoNotInterestedReason,
  autoNext: boolean,
  entrySeedAid: number,
  entrySeedBvid: string
): StoryNotInterestedPlan {
  if (currentIndex < 0 || currentIndex >= items.length) {
    return {
      removeFutureIndicesDesc: [],
      nextIndex: -1,
      shouldAdvanceNow: false,
      shouldAwaitLoadMore: false,
      shouldClearEntrySeed: false,
      remainingAfterCurrent: 0
    };
  }
  const target: VideoCardItem = items[currentIndex];
  const removeFutureIndicesDesc: number[] = [];
  for (let i = items.length - 1; i > currentIndex; i--) {
    if (matchesNotInterestedFilter(items[i], target, reason)) {
      removeFutureIndicesDesc.push(i);
    }
  }
  const remainingTotal: number = items.length - removeFutureIndicesDesc.length;
  const remainingAfterCurrent: number = Math.max(0, remainingTotal - 1 - currentIndex);
  const seedMatched: boolean = (entrySeedAid > 0 && target.aid === entrySeedAid) ||
    (entrySeedBvid !== '' && target.bvid === entrySeedBvid);
  const shouldClearEntrySeed: boolean = seedMatched || reason === 'up' || reason === 'zone' || currentIndex === 0;

  if (!autoNext) {
    return {
      removeFutureIndicesDesc: removeFutureIndicesDesc,
      nextIndex: -1,
      shouldAdvanceNow: false,
      shouldAwaitLoadMore: false,
      shouldClearEntrySeed: shouldClearEntrySeed,
      remainingAfterCurrent: remainingAfterCurrent
    };
  }
  if (remainingAfterCurrent > 0) {
    return {
      removeFutureIndicesDesc: removeFutureIndicesDesc,
      nextIndex: currentIndex + 1,
      shouldAdvanceNow: true,
      shouldAwaitLoadMore: false,
      shouldClearEntrySeed: shouldClearEntrySeed,
      remainingAfterCurrent: remainingAfterCurrent
    };
  }
  return {
    removeFutureIndicesDesc: removeFutureIndicesDesc,
    nextIndex: -1,
    shouldAdvanceNow: false,
    shouldAwaitLoadMore: true,
    shouldClearEntrySeed: shouldClearEntrySeed,
    remainingAfterCurrent: 0
  };
}
