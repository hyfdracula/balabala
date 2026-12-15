import { VideoCardItem, VideoPagePart, VideoSeasonEpisode } from '../../common/Types';
import { BiliFavoriteApi, HistoryPageResult } from '../api/BiliFavoriteApi';
import { BiliHttp } from '../net/BiliHttp';
import { PrefsStore } from './PrefsStore';
import {
  EMPTY_WATCH_PROGRESS_DISPLAY,
  WATCH_PROGRESS_CLOUD_TTL_MS,
  WatchProgressDisplay,
  WatchProgressIngestItem,
  WatchProgressRecord,
  WatchProgressSummary,
  countWatchedDisplays,
  isWatchProgressCompleted,
  mergeWatchProgressRecords,
  normalizeWatchBvid,
  sharedWatchProgressIndex
} from './WatchProgressHelper';

const MAX_CLOUD_HISTORY_SYNC_PAGES: number = 4;
const CLOUD_HISTORY_SYNC_PAGE_SIZE: number = 30;

/**
 * 全站观看进度同步与解析协调器：
 * - 统一整合「实时播控快照 + 本地 PrefsStore 断点 + B 站账号云端观看历史」，供播放页合集列表、
 *   简介合集横滑卡、UP 主空间合集/系列、订阅合集详情页与稍后再看零重复消费；
 * - 负责登录态下的单飞去重后台云端历史同步（最多 4 页约 120 条，命中全集即提前止步）与删史/清史联动。
 */
export class WatchProgressSync {
  private static inFlightSync: Promise<boolean> | null = null;
  private static inFlightIdentity: string = '';

  static resolveForVideo(
    bvid: string,
    cid: number,
    durationSec: number,
    epId: number = 0,
    embeddedProgressSec: number = 0,
    embeddedCompleted: boolean = false,
    allowStoreLookup: boolean = true,
    strictCid: boolean = false
  ): WatchProgressDisplay {
    const cleanBv: string = normalizeWatchBvid(bvid);
    const cleanCid: number = Number.isFinite(cid) && cid > 0 ? Math.floor(cid) : 0;
    const cleanEp: number = Number.isFinite(epId) && epId > 0 ? Math.floor(epId) : 0;
    const cleanDur: number = Number.isFinite(durationSec) && durationSec > 0 ? Math.floor(durationSec) : 0;
    if (cleanBv === '' && cleanEp <= 0) {
      if (embeddedCompleted || embeddedProgressSec >= 1 || embeddedProgressSec < 0) {
        return mergeWatchProgressRecords({
          durationSec: cleanDur,
          embeddedProgressSec: embeddedProgressSec,
          embeddedCompleted: embeddedCompleted
        });
      }
      return EMPTY_WATCH_PROGRESS_DISPLAY;
    }

    let liveRec: WatchProgressRecord | null = null;
    let localRec: WatchProgressRecord | null = null;
    let cloudRec: WatchProgressRecord | null = null;
    if (allowStoreLookup) {
      const identity: string = BiliHttp.authIdentityTag();
      liveRec = sharedWatchProgressIndex.lookupLive(identity, cleanBv, cleanCid, cleanEp, strictCid);
      localRec = cleanBv !== '' ? PrefsStore.loadProgressRecord(cleanBv, cleanCid, strictCid) : null;
      if (BiliHttp.hasLoginCookie()) {
        cloudRec = sharedWatchProgressIndex.lookupCloud(identity, cleanBv, cleanCid, cleanEp, strictCid);
      }
    }

    return mergeWatchProgressRecords({
      durationSec: cleanDur,
      live: liveRec,
      local: localRec,
      cloud: cloudRec,
      embeddedProgressSec: embeddedProgressSec,
      embeddedCompleted: embeddedCompleted
    });
  }

  static resolveForEpisode(ep: VideoSeasonEpisode): WatchProgressDisplay {
    return WatchProgressSync.resolveForVideo(
      ep.bvid,
      ep.cid,
      ep.duration,
      ep.epId ?? 0,
      0,
      false,
      true,
      false
    );
  }

  static resolveForPart(bvid: string, pt: VideoPagePart): WatchProgressDisplay {
    return WatchProgressSync.resolveForVideo(
      bvid,
      pt.cid,
      pt.duration,
      0,
      0,
      false,
      true,
      true
    );
  }

  static resolveForCard(item: VideoCardItem, allowStoreLookup: boolean = true): WatchProgressDisplay {
    if (item.isLive) {
      return EMPTY_WATCH_PROGRESS_DISPLAY;
    }
    const embDone: boolean = item.badgeText === '已看完' || item.progressSec < 0;
    return WatchProgressSync.resolveForVideo(
      item.bvid,
      item.cid,
      item.duration,
      item.epId ?? 0,
      item.progressSec,
      embDone,
      allowStoreLookup,
      false
    );
  }

  static countWatchedForEpisodes(episodes: VideoSeasonEpisode[]): WatchProgressSummary {
    const displays: WatchProgressDisplay[] = [];
    for (let i = 0; i < episodes.length; i++) {
      displays.push(WatchProgressSync.resolveForEpisode(episodes[i]));
    }
    return countWatchedDisplays(displays);
  }

  static recordLocalProgress(
    bvid: string,
    cid: number,
    sec: number,
    durationSec: number = 0,
    completed: boolean = false,
    epId: number = 0
  ): void {
    if (PrefsStore.settings().incognitoMode) {
      return;
    }
    const cleanBv: string = normalizeWatchBvid(bvid);
    if (cleanBv === '') {
      return;
    }
    const cleanDur: number = Number.isFinite(durationSec) && durationSec > 0 ? Math.floor(durationSec) : 0;
    const done: boolean = isWatchProgressCompleted(sec, cleanDur, completed);
    const effectiveSec: number = done && cleanDur > 0
      ? cleanDur
      : (Number.isFinite(sec) && sec > 0 ? Math.floor(sec) : 0);
    if (!done && effectiveSec < 1) {
      return;
    }
    const nowMs: number = Date.now();
    PrefsStore.saveProgressSec(cleanBv, effectiveSec, cid, done);
    sharedWatchProgressIndex.updateLive(
      BiliHttp.authIdentityTag(),
      cleanBv,
      cid,
      effectiveSec,
      cleanDur,
      done,
      nowMs,
      epId
    );
  }

  static updateLiveProgress(
    bvid: string,
    cid: number,
    sec: number,
    durationSec: number = 0,
    completed: boolean = false,
    epId: number = 0
  ): void {
    if (PrefsStore.settings().incognitoMode) {
      return;
    }
    const cleanBv: string = normalizeWatchBvid(bvid);
    const cleanEp: number = Number.isFinite(epId) && epId > 0 ? Math.floor(epId) : 0;
    if (cleanBv === '' && cleanEp <= 0) {
      return;
    }
    const changed: boolean = sharedWatchProgressIndex.updateLive(
      BiliHttp.authIdentityTag(),
      cleanBv,
      cid,
      sec,
      durationSec,
      completed,
      Date.now(),
      cleanEp
    );
    if (changed) {
      PrefsStore.bumpWatchProgressRev();
    }
  }

  static clearLiveProgress(): void {
    sharedWatchProgressIndex.clearLiveOnly();
  }

  static ingestSingleCloudProgress(
    bvid: string,
    cid: number,
    progressSec: number,
    durationSec: number = 0,
    completed: boolean = false,
    epId: number = 0,
    viewAtSec: number = 0
  ): void {
    if (!BiliHttp.hasLoginCookie()) {
      return;
    }
    const item: WatchProgressIngestItem = {
      bvid: bvid,
      cid: cid,
      epId: epId,
      progressSec: progressSec,
      durationSec: durationSec,
      completed: completed,
      viewAtSec: viewAtSec > 0 ? viewAtSec : undefined
    };
    const changed: boolean = sharedWatchProgressIndex.ingestCloudItems(BiliHttp.authIdentityTag(), [item]);
    if (changed) {
      PrefsStore.bumpWatchProgressRev();
    }
  }

  static async ensureCloudSyncedForBvids(
    bvids: string[],
    historyType: string = 'archive',
    force: boolean = false
  ): Promise<boolean> {
    if (!BiliHttp.hasLoginCookie()) {
      return false;
    }
    const startIdentity: string = BiliHttp.authIdentityTag();
    if (!force && !sharedWatchProgressIndex.shouldSyncCloud(startIdentity, bvids, Date.now(), WATCH_PROGRESS_CLOUD_TTL_MS)) {
      return false;
    }
    if (WatchProgressSync.inFlightSync !== null && WatchProgressSync.inFlightIdentity === startIdentity) {
      return await WatchProgressSync.inFlightSync;
    }

    const targets: string[] = [];
    for (let i = 0; i < bvids.length; i++) {
      const norm: string = normalizeWatchBvid(bvids[i]);
      if (norm !== '') {
        targets.push(norm);
      }
    }

    const task: Promise<boolean> = (async (): Promise<boolean> => {
      let maxCursor: number = 0;
      let viewAtCursor: number = 0;
      let bizCursor: string = '';
      let syncedAnyPage: boolean = false;
      const reqType: string = historyType !== '' ? historyType : 'archive';

      for (let page = 0; page < MAX_CLOUD_HISTORY_SYNC_PAGES; page++) {
        if (!BiliHttp.hasLoginCookie() || BiliHttp.authIdentityTag() !== startIdentity) {
          return false;
        }
        const res: HistoryPageResult = await BiliFavoriteApi.fetchHistory(
          maxCursor,
          viewAtCursor,
          CLOUD_HISTORY_SYNC_PAGE_SIZE,
          reqType,
          bizCursor
        );
        if (!BiliHttp.hasLoginCookie() || BiliHttp.authIdentityTag() !== startIdentity) {
          return false;
        }
        if (res.ok === false) {
          break;
        }
        syncedAnyPage = true;
        if (targets.length > 0 && sharedWatchProgressIndex.hasAllTargets(startIdentity, targets)) {
          break;
        }
        if (!res.hasMore) {
          break;
        }
        maxCursor = res.nextMax;
        viewAtCursor = res.nextViewAt;
        bizCursor = res.nextBusiness;
      }

      if (syncedAnyPage && BiliHttp.hasLoginCookie() && BiliHttp.authIdentityTag() === startIdentity) {
        sharedWatchProgressIndex.markCloudSyncDone(startIdentity, Date.now());
      }
      return syncedAnyPage;
    })();

    WatchProgressSync.inFlightSync = task;
    WatchProgressSync.inFlightIdentity = startIdentity;
    try {
      return await task;
    } finally {
      if (WatchProgressSync.inFlightSync === task) {
        WatchProgressSync.inFlightSync = null;
        WatchProgressSync.inFlightIdentity = '';
      }
    }
  }

  static ensureCloudSyncedForEpisodes(
    episodes: VideoSeasonEpisode[],
    isBangumi: boolean = false,
    force: boolean = false
  ): Promise<boolean> {
    if (episodes.length === 0 || !BiliHttp.hasLoginCookie()) {
      return Promise.resolve(false);
    }
    const bvids: string[] = [];
    for (let i = 0; i < episodes.length; i++) {
      if (episodes[i].bvid !== '') {
        bvids.push(episodes[i].bvid);
      }
    }
    return WatchProgressSync.ensureCloudSyncedForBvids(bvids, isBangumi ? 'all' : 'archive', force);
  }

  static ensureCloudSyncedForCards(items: VideoCardItem[], force: boolean = false): Promise<boolean> {
    if (items.length === 0 || !BiliHttp.hasLoginCookie()) {
      return Promise.resolve(false);
    }
    const bvids: string[] = [];
    for (let i = 0; i < items.length; i++) {
      if (!items[i].isLive && items[i].bvid !== '') {
        bvids.push(items[i].bvid);
      }
    }
    return WatchProgressSync.ensureCloudSyncedForBvids(bvids, 'archive', force);
  }

  static onHistoryItemDeleted(bvid: string, epId: number = 0): void {
    const cleanBv: string = normalizeWatchBvid(bvid);
    const removedMem: boolean = sharedWatchProgressIndex.removeEntry(BiliHttp.authIdentityTag(), cleanBv, epId);
    if (cleanBv !== '') {
      PrefsStore.deleteProgressEntry(cleanBv);
    } else if (removedMem) {
      PrefsStore.bumpWatchProgressRev();
    }
  }

  static onHistoryCleared(): void {
    sharedWatchProgressIndex.clearAll();
    PrefsStore.clearProgressMap();
  }
}
