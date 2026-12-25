import { pushFreshPlayerRoute } from '../../common/NavRouteHelper';
import { PlayerPlaylistKind, PlayerRouteParam, VideoCardItem } from '../../common/Types';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  isWatchProgressCompleted,
  resolveCardResumeStartMs,
  sharedWatchProgressIndex,
  WatchProgressRecord
} from '../../core/storage/WatchProgressHelper';

/** 统一解析视频/番剧/稍后再看/历史卡片点击进播放页时的自动续播起点（已看完或贴近片尾一律返回 undefined 从头播放） */
export function resolveVideoCardAutoResumeMs(item: VideoCardItem): number | undefined {
  if (item.isLive) {
    return undefined;
  }
  const localRec: WatchProgressRecord | null = item.bvid !== ''
    ? PrefsStore.loadProgressRecord(item.bvid, item.cid)
    : null;
  const cloudRec: WatchProgressRecord | null = BiliHttp.hasLoginCookie()
    ? sharedWatchProgressIndex.lookupCloud(BiliHttp.authIdentityTag(), item.bvid, item.cid, item.epId ?? 0, false)
    : null;
  return resolveCardResumeStartMs({
    isLive: item.isLive,
    badgeText: item.badgeText,
    embeddedProgressSec: item.progressSec,
    durationSec: item.duration,
    local: localRec,
    cloud: cloudRec
  });
}

/** 统一将本地观看进度与完播状态覆写到历史卡片列表（含陈旧「已看完」角标清理）；无变化返回 null */
export function mergeLocalWatchProgressCards(list: VideoCardItem[]): VideoCardItem[] | null {
  if (list.length === 0) {
    return null;
  }
  let changed: boolean = false;
  const next: VideoCardItem[] = [];
  for (let i = 0; i < list.length; i++) {
    const cur: VideoCardItem = list[i];
    if (!cur.isLive && cur.bvid !== '') {
      const rec: WatchProgressRecord | null = PrefsStore.loadProgressRecord(cur.bvid, cur.cid);
      const savedSec: number = rec !== null ? rec.progressSec : 0;
      const localDone: boolean = rec !== null && isWatchProgressCompleted(savedSec, cur.duration, rec.completed);
      const nextBadge: string = localDone
        ? '已看完'
        : (cur.badgeText === '已看完' && rec !== null ? '' : cur.badgeText);
      if (rec !== null && (Math.abs(savedSec - cur.progressSec) >= 1 || nextBadge !== cur.badgeText)) {
        next.push({
          id: cur.id, bvid: cur.bvid, aid: cur.aid, cid: cur.cid,
          title: cur.title, cover: cur.cover, ownerName: cur.ownerName,
          ownerMid: cur.ownerMid, ownerFace: cur.ownerFace,
          viewCount: cur.viewCount, danmakuCount: cur.danmakuCount,
          likeCount: cur.likeCount, duration: cur.duration,
          pubdate: cur.pubdate, tname: cur.tname,
          badgeText: nextBadge,
          isLive: cur.isLive, roomId: cur.roomId,
          progressSec: localDone && cur.duration > 0 ? cur.duration : savedSec,
          width: cur.width, height: cur.height,
          isChargeOnly: cur.isChargeOnly,
          historyBusiness: cur.historyBusiness,
          liveStatus: cur.liveStatus,
          isBangumi: cur.isBangumi,
          seasonId: cur.seasonId,
          epId: cur.epId,
          argueMsg: cur.argueMsg,
          argueLink: cur.argueLink,
          isAigc: cur.isAigc,
          localWatchedAtSec: cur.localWatchedAtSec,
          localFilePath: cur.localFilePath,
          preferOffline: cur.preferOffline,
          offlineQualityLabel: cur.offlineQualityLabel
        });
        changed = true;
        continue;
      }
    }
    next.push(cur);
  }
  return changed ? next : null;
}

export function pushVideoFromCard(
  stack: NavPathStack,
  item: VideoCardItem,
  playlist?: VideoCardItem[],
  index?: number,
  playlistTitle?: string,
  playlistKind?: PlayerPlaylistKind
): void {
  const isOfflineCard: boolean = item.preferOffline === true || (item.localFilePath !== undefined && item.localFilePath.trim() !== '');
  const isBangumiCard: boolean = !isOfflineCard && item.isBangumi === true && ((item.seasonId ?? 0) > 0 || (item.epId ?? 0) > 0);
  if (!isOfflineCard) {
    if (isBangumiCard) {
      PlayPreloadCache.warmBangumi(item.seasonId ?? 0, item.epId ?? 0, false);
    } else if (!item.isLive && item.bvid !== '') {
      PlayPreloadCache.warmVideo(item.bvid, item.cid);
    }
  }
  const resumeStartMs: number | undefined = resolveVideoCardAutoResumeMs(item);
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
    startMsIsAutoResume: resumeStartMs !== undefined ? true : undefined,
    isLive: item.isLive,
    roomId: item.roomId,
    isBangumi: isBangumiCard ? true : undefined,
    seasonId: isBangumiCard && (item.seasonId ?? 0) > 0 ? item.seasonId : undefined,
    epId: (isBangumiCard || isOfflineCard) && (item.epId ?? 0) > 0 ? item.epId : undefined,
    playlist: isBangumiCard ? undefined : playlist,
    playlistIndex: isBangumiCard ? undefined : index,
    playlistTitle: isBangumiCard ? undefined : playlistTitle,
    playlistKind: isBangumiCard ? undefined : playlistKind,
    videoWidth: item.width,
    videoHeight: item.height,
    argueMsg: item.argueMsg,
    argueLink: item.argueLink,
    tname: item.tname !== '' ? item.tname : undefined,
    tid: item.tid !== undefined && item.tid > 0 ? item.tid : undefined,
    trackId: item.trackId !== undefined && item.trackId !== '' ? item.trackId : undefined,
    forcePlayerPage: isOfflineCard ? true : undefined,
    localFilePath: isOfflineCard ? item.localFilePath : undefined,
    preferOffline: isOfflineCard ? true : undefined,
    offlineQualityLabel: isOfflineCard ? item.offlineQualityLabel : undefined
  };
  pushFreshPlayerRoute(stack, p);
}
