import { VideoCardItem } from '../../common/Types';
import { avToBv, bvToAv } from '../../core/net/Md5';

/**
 * 视频转发/分享目标纯逻辑规则（无 ArkUI 运行时依赖，供 Story / Player 分享宿主与单测复用）：
 * - 统一解析当前视频的分享链接、BV/AV 标识、番剧集号与时长/封面兜底；
 * - 严禁把普通 UGC 合集（存在 seasonId 但 isBangumi !== true）误判成番剧分享链接。
 */
export interface VideoShareTarget {
  bvid: string;
  aid: number;
  cid: number;
  title: string;
  cover: string;
  ownerName: string;
  ownerMid: number;
  durationSec: number;
  isBangumi: boolean;
  isLive: boolean;
  epId: number;
  seasonId: number;
  shareCount: number;
  url: string;
}

export const EMPTY_VIDEO_SHARE_TARGET: VideoShareTarget = {
  bvid: '',
  aid: 0,
  cid: 0,
  title: '',
  cover: '',
  ownerName: '',
  ownerMid: 0,
  durationSec: 0,
  isBangumi: false,
  isLive: false,
  epId: 0,
  seasonId: 0,
  shareCount: 0,
  url: ''
};

/** 构造分享落地链接：番剧集优先 bangumi/play/ep，其次常规视频链接，缺失 bvid 时由 aid 反推。 */
export function buildVideoShareUrl(bvid: string, aid: number, isBangumi: boolean, epId: number): string {
  if (isBangumi && Number.isFinite(epId) && epId > 0) {
    return 'https://www.bilibili.com/bangumi/play/ep' + String(Math.floor(epId));
  }
  const cleanBv: string = bvid.trim();
  if (cleanBv !== '') {
    return 'https://www.bilibili.com/video/' + cleanBv;
  }
  if (Number.isFinite(aid) && aid > 0) {
    const derivedBv: string = avToBv(Math.floor(aid));
    if (derivedBv !== '') {
      return 'https://www.bilibili.com/video/' + derivedBv;
    }
  }
  return '';
}

/** 解析分享所需 aid：优先显式正数 aid，否则由 bvid 反推。 */
export function resolveVideoShareAid(bvid: string, aid: number): number {
  if (Number.isFinite(aid) && aid > 0) {
    return Math.floor(aid);
  }
  const cleanBv: string = bvid.trim();
  if (cleanBv === '') {
    return 0;
  }
  const derived: number = bvToAv(cleanBv);
  return derived > 0 ? derived : 0;
}

/** 由 Story 卡片与已解析的展示态元数据构造分享快照（隔离掉后续滑动/详情回填造成的目标漂移）。 */
export function buildVideoShareTarget(
  item: VideoCardItem,
  resolvedBvid: string,
  resolvedCover: string,
  resolvedOwnerName: string,
  durationSec: number,
  shareCount: number = 0
): VideoShareTarget {
  const cleanResolvedBv: string = resolvedBvid.trim();
  const cleanItemBv: string = item.bvid.trim();
  let bvid: string = cleanResolvedBv !== '' ? cleanResolvedBv : cleanItemBv;
  if (bvid === '' && Number.isFinite(item.aid) && item.aid > 0) {
    bvid = avToBv(Math.floor(item.aid));
  }
  const aid: number = resolveVideoShareAid(bvid, item.aid);
  const epId: number = item.epId !== undefined && Number.isFinite(item.epId) && item.epId > 0
    ? Math.floor(item.epId)
    : 0;
  const seasonId: number = item.seasonId !== undefined && Number.isFinite(item.seasonId) && item.seasonId > 0
    ? Math.floor(item.seasonId)
    : 0;
  const isBangumi: boolean = item.isBangumi === true;
  const rawDuration: number = Number.isFinite(durationSec) && durationSec > 0
    ? durationSec
    : item.duration;
  const safeDuration: number = Number.isFinite(rawDuration) && rawDuration > 0 ? Math.round(rawDuration) : 0;
  const safeShareCount: number = Number.isFinite(shareCount) && shareCount > 0 ? Math.floor(shareCount) : 0;
  const cleanCover: string = resolvedCover.trim() !== '' ? resolvedCover.trim() : item.cover.trim();
  const cleanOwnerName: string = resolvedOwnerName.trim() !== '' ? resolvedOwnerName.trim() : item.ownerName.trim();
  return {
    bvid: bvid,
    aid: aid,
    cid: item.cid > 0 ? Math.floor(item.cid) : 0,
    title: item.title,
    cover: cleanCover,
    ownerName: cleanOwnerName,
    ownerMid: item.ownerMid > 0 ? Math.floor(item.ownerMid) : 0,
    durationSec: safeDuration,
    isBangumi: isBangumi,
    isLive: item.isLive === true,
    epId: epId,
    seasonId: seasonId,
    shareCount: safeShareCount,
    url: buildVideoShareUrl(bvid, aid, isBangumi, epId)
  };
}

/** 计算分享弹窗内展示的分享次数（基础值 + 本次会话内已成功分享次数，下限夹紧为 0）。 */
export function resolveVideoShareDisplayCount(baseCount: number, localDelta: number): number {
  const base: number = Number.isFinite(baseCount) && baseCount > 0 ? Math.floor(baseCount) : 0;
  const delta: number = Number.isFinite(localDelta) ? Math.trunc(localDelta) : 0;
  return Math.max(0, base + delta);
}

/**
 * 系统分享在收起抽屉后才返回。同一视频再次打开、切换播放会话或账号后，
 * 旧结果均不得更新计数或触发跳转。抽屉内请求另由宿主在关闭时立即失效。
 */
export class VideoShareSession {
  private generation: number = 0;
  private playback: number = -1;
  private account: string = '';

  begin(playback: number, account: string): void {
    this.generation += 1;
    this.playback = playback;
    this.account = account;
  }

  token(): number {
    return this.generation;
  }

  accepts(token: number, playback: number, account: string): boolean {
    return token > 0 && token === this.generation && playback === this.playback && account === this.account;
  }
}
