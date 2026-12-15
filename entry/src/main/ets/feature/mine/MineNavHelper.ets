import { pushFreshPlayerRoute } from '../../common/NavRouteHelper';
import { PlayerRouteParam, VideoCardItem } from '../../common/Types';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { PrefsStore } from '../../core/storage/PrefsStore';

export function pushVideoFromCard(stack: NavPathStack, item: VideoCardItem, playlist?: VideoCardItem[], index?: number): void {
  const isBangumiCard: boolean = item.isBangumi === true && ((item.seasonId ?? 0) > 0 || (item.epId ?? 0) > 0);
  if (isBangumiCard) {
    PlayPreloadCache.warmBangumi(item.seasonId ?? 0, item.epId ?? 0, false);
  } else if (!item.isLive && item.bvid !== '') {
    PlayPreloadCache.warmVideo(item.bvid, item.cid);
  }
  let resumeStartMs: number | undefined = undefined;
  if (!item.isLive && item.badgeText !== '已看完') {
    const localSec: number = item.bvid !== '' ? PrefsStore.loadProgressSec(item.bvid, item.cid) : 0;
    const bestSec: number = item.progressSec > 0 ? item.progressSec : localSec;
    if (bestSec > 0) {
      const nearEnd: boolean = item.duration > 0 && bestSec >= (item.duration - 5);
      if (!nearEnd) {
        resumeStartMs = Math.round(bestSec * 1000);
      }
    }
  }
  const p: PlayerRouteParam = {
    bvid: item.bvid,
    aid: item.aid,
    cid: item.cid,
    title: item.title,
    cover: item.cover,
    ownerName: item.ownerName,
    ownerMid: item.ownerMid,
    ownerFace: item.ownerFace,
    duration: item.duration,
    startMs: resumeStartMs,
    isLive: item.isLive,
    roomId: item.roomId,
    isBangumi: isBangumiCard ? true : undefined,
    seasonId: isBangumiCard && (item.seasonId ?? 0) > 0 ? item.seasonId : undefined,
    epId: isBangumiCard && (item.epId ?? 0) > 0 ? item.epId : undefined,
    playlist: isBangumiCard ? undefined : playlist,
    playlistIndex: isBangumiCard ? undefined : index,
    videoWidth: item.width,
    videoHeight: item.height,
    argueMsg: item.argueMsg,
    argueLink: item.argueLink,
    tname: item.tname !== '' ? item.tname : undefined,
    tid: item.tid !== undefined && item.tid > 0 ? item.tid : undefined,
    trackId: item.trackId !== undefined && item.trackId !== '' ? item.trackId : undefined
  };
  pushFreshPlayerRoute(stack, p);
}
