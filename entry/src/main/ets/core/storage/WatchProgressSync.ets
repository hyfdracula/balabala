import { VideoCardItem, VideoPagePart, VideoSeasonEpisode } from '../../common/Types';
import { BiliFavoriteApi, HistoryPageResult } from '../api/BiliFavoriteApi';
import { BiliHttp } from '../net/BiliHttp';
import { AppSettings, PrefsStore } from './PrefsStore';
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
const DEDUP_CLOUD_HISTORY_TTL_MS: number = 10 * 60 * 1000;

/**
 * 全站观看进度同步与解析协调器：
 * - 统一整合「实时播控快照 + 本地 PrefsStore 断点 + B 站账号云端观看历史」，供播放页合集列表、
 *   简介合集横滑卡、UP 主空间合集/系列、订阅合集详情页与稍后再看零重复消费；
 * - 负责登录态下的单飞去重后台云端历史同步（最多 4 页约 120 条，命中全集即提前止步）与删史/清史联动。
 */
export class WatchProgressSync {
  private static inFlightSync: Promise<boolean> | null = null;
  private static inFlightIdentity: string = '';
  private static lastDedupSyncAtMs: number = 0;
  private static lastDedupSyncId: string = '';
  private static onWatchedKeysHook: ((keys: Set<string>) => void) | null = null;

  static setOnWatchedKeysHook(fn: ((keys: Set<string>) => void) | null): void {
    WatchProgressSync.onWatchedKeysHook = fn;
  }

  static notifyWatchedKey(rawKey: string): void {
    const clean: string = normalizeWatchBvid(rawKey);
    if (clean === '' || WatchProgressSync.onWatchedKeysHook === null) {
      return;
    }
    const one: Set<string> = new Set<string>();
    one.add(clean);
    WatchProgressSync.onWatchedKeysHook(one);
  }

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
      const syncedBvids: string[] = [];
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
        for (let i = 0; i < res.items.length; i++) {
          const itemBv: string = normalizeWatchBvid(res.items[i].bvid);
          if (itemBv !== '') {
            syncedBvids.push(itemBv);
          }
        }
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
        if (!PrefsStore.settings().incognitoMode && !PrefsStore.settings().guestRcmdMode) {
          const knownFromIdx: string[] = sharedWatchProgressIndex.getKnownBvids(startIdentity);
          const mergedKeys: string[] = syncedBvids.concat(knownFromIdx);
          if (mergedKeys.length > 0) {
            PrefsStore.ingestCloudWatchedKeys(startIdentity, mergedKeys, true);
            if (WatchProgressSync.onWatchedKeysHook !== null) {
              const watchedSet: Set<string> = new Set<string>();
              for (let i = 0; i < mergedKeys.length; i++) {
                const k: string = normalizeWatchBvid(mergedKeys[i]);
                if (k !== '') {
                  watchedSet.add(k);
                }
              }
              if (watchedSet.size > 0) {
                WatchProgressSync.onWatchedKeysHook(watchedSet);
              }
            }
          }
        }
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

  /**
   * 信息流 / Story 静默触发云端观看历史同步（单飞 + 10 分钟节流，非阻塞），
   * 确保在官方客户端或其他设备上已看过的视频也自动进入本地 30 天已看去重表。
   */
  static syncCloudHistoryForDedup(): void {
    if (!BiliHttp.hasLoginCookie()) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.guestRcmdMode || cfg.incognitoMode) {
      return;
    }
    const id: string = BiliHttp.authIdentityTag();
    if (id === '' || id === 'guest') {
      return;
    }
    const now: number = Date.now();
    if (WatchProgressSync.lastDedupSyncId === id &&
      WatchProgressSync.lastDedupSyncAtMs > 0 &&
      (now - WatchProgressSync.lastDedupSyncAtMs) < DEDUP_CLOUD_HISTORY_TTL_MS) {
      return;
    }
    WatchProgressSync.lastDedupSyncId = id;
    WatchProgressSync.lastDedupSyncAtMs = now;
    void WatchProgressSync.ensureCloudSyncedForBvids([], 'archive', false).catch(() => {
    });
  }

  /**
   * 有界等待云端观看历史同步（冷启动或 10 分钟 TTL 到期时最多等待 `maxWaitMs`，其余时刻 0ms 直通），
   * 让首页首轮推荐过滤即刻感知用户在官方客户端/Web 端已看过的视频，不再慢半拍漏出。
   */
  static async syncCloudHistoryForDedupBounded(maxWaitMs: number = 450): Promise<boolean> {
    if (!BiliHttp.hasLoginCookie()) {
      return false;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.guestRcmdMode || cfg.incognitoMode) {
      return false;
    }
    const id: string = BiliHttp.authIdentityTag();
    if (id === '' || id === 'guest') {
      return false;
    }
    const now: number = Date.now();
    if (WatchProgressSync.lastDedupSyncId === id &&
      WatchProgressSync.lastDedupSyncAtMs > 0 &&
      (now - WatchProgressSync.lastDedupSyncAtMs) < DEDUP_CLOUD_HISTORY_TTL_MS) {
      return false;
    }
    WatchProgressSync.lastDedupSyncId = id;
    WatchProgressSync.lastDedupSyncAtMs = now;
    const syncTask: Promise<boolean> = WatchProgressSync.ensureCloudSyncedForBvids([], 'archive', false)
      .catch(() => false);
    let timerId: number = -1;
    const timeoutTask: Promise<boolean> = new Promise<boolean>((resolve: (v: boolean) => void) => {
      timerId = setTimeout(() => {
        timerId = -1;
        resolve(false);
      }, Math.max(120, maxWaitMs));
    });
    const ok: boolean = await Promise.race([syncTask, timeoutTask]);
    if (timerId >= 0) {
      clearTimeout(timerId);
    }
    return ok;
  }

  static onHistoryCleared(): void {
    sharedWatchProgressIndex.clearAll();
    PrefsStore.clearProgressMap();
    WatchProgressSync.lastDedupSyncAtMs = 0;
    WatchProgressSync.lastDedupSyncId = '';
  }
}
