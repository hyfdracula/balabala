import { fileIo } from '@kit.CoreFileKit';
import { AppCtx } from '../../common/AppCtx';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { OfflineCacheItem, VideoDetailModel } from '../../common/Types';
import {
  VideoGalleryHelper,
  VideoGallerySaveResult,
  VideoGalleryTarget
} from '../../common/VideoGalleryHelper';
import {
  dedupeGalleryItems,
  isGalleryAuthWindowValid
} from '../../common/VideoGalleryRules';
import { BiliVideoApi, CastStreamMeta, qualityLabelOf } from '../api/BiliVideoApi';
import { BiliHttp, StreamDownloadResult } from '../net/BiliHttp';
import { DownloadSpeedEstimator } from '../net/MediaDownloadRules';
import { NetUtil } from '../net/NetUtil';
import { PlayPreloadCache } from '../player/PlayPreloadCache';
import {
  resolveAuthoritativeVideoCid,
  shouldRetryStreamWithAuthoritativeCid,
  VideoCidResolution
} from '../player/VideoCidRules';
import { AppSettings, PrefsStore } from './PrefsStore';

export interface OfflineDownloadRequest {
  bvid: string;
  cid: number;
  epId?: number;
  qn: number;
  title: string;
  partTitle: string;
  partIndex: number;
  groupKey: string;
  groupTitle: string;
  cover: string;
  ownerName: string;
  durationSec: number;
  folderId: string;
  folderName: string;
  fallbackDurlUrl?: string;
  subtitleCuesJson?: string;
  saveToGallery?: boolean;
  galleryGrantAtMs?: number;
}

export interface OfflineQueueTaskSnapshot {
  key: string;
  bvid: string;
  cid: number;
  title: string;
  partTitle: string;
  partIndex: number;
  groupKey: string;
  groupTitle: string;
  cover: string;
  qualityLabel: string;
  folderName: string;
  status: string; // 'queued' | 'downloading'
  progress: number; // 0..100
  writtenBytes: number;
  totalBytes: number;
  speedBytesPerSec: number;
}

class QueuedDownloadEntry {
  key: string;
  req: OfflineDownloadRequest;
  status: string = 'queued';
  progress: number = 0;
  writtenBytes: number = 0;
  totalBytes: number = 0;
  speedBytesPerSec: number = 0;
  cancelled: boolean = false;
  cancelActiveDownload: (() => void) | null = null;

  constructor(req: OfflineDownloadRequest) {
    this.req = req;
    this.key = OfflineCacheManager.keyOf(req.bvid, req.cid);
  }

  triggerActiveCancel(): void {
    const fn: (() => void) | null = this.cancelActiveDownload;
    this.cancelActiveDownload = null;
    if (fn !== null) {
      try {
        fn();
      } catch (_ce) {
      }
    }
  }

  toSnapshot(): OfflineQueueTaskSnapshot {
    return {
      key: this.key,
      bvid: this.req.bvid,
      cid: this.req.cid,
      title: this.req.title,
      partTitle: this.req.partTitle,
      partIndex: this.req.partIndex,
      groupKey: this.req.groupKey,
      groupTitle: this.req.groupTitle,
      cover: this.req.cover,
      qualityLabel: qualityLabelOf(this.req.qn).split(' ')[0],
      folderName: this.req.folderName,
      status: this.status,
      progress: this.progress,
      writtenBytes: this.writtenBytes,
      totalBytes: this.totalBytes,
      speedBytesPerSec: this.speedBytesPerSec
    };
  }
}

/**
 * 全局离线缓存队列管理器：
 * - 独立于 PlayerPage 生命周期，支持多 P / 合集任意选集入队、一键「缓存全部」、页面跳转「查看缓存」后继续后台顺序下载；
 * - 支持按分片立即取消单个进行中/排队中任务，并在完成后自动写入完整分 P/合集元数据供缓存页分组管理和清理无用 P。
 */
export class OfflineCacheManager {
  private static activeTask: QueuedDownloadEntry | null = null;
  private static pendingQueue: QueuedDownloadEntry[] = [];
  private static running: boolean = false;
  private static batchDoneCount: number = 0;
  private static batchFailCount: number = 0;
  private static batchTotalSubmitted: number = 0;
  private static lastTickAt: number = 0;
  private static pendingGalleryItems: OfflineCacheItem[] = [];
  private static flushingGallery: boolean = false;
  private static fgFlushTimer: number = -1;

  static keyOf(bvid: string, cid: number): string {
    return bvid + '_' + String(cid);
  }

  static isBusy(): boolean {
    return OfflineCacheManager.activeTask !== null || OfflineCacheManager.pendingQueue.length > 0;
  }

  static activeCount(): number {
    return (OfflineCacheManager.activeTask !== null ? 1 : 0) + OfflineCacheManager.pendingQueue.length;
  }

  static tasksSnapshot(): OfflineQueueTaskSnapshot[] {
    const out: OfflineQueueTaskSnapshot[] = [];
    if (OfflineCacheManager.activeTask !== null && !OfflineCacheManager.activeTask.cancelled) {
      out.push(OfflineCacheManager.activeTask.toSnapshot());
    }
    for (let i = 0; i < OfflineCacheManager.pendingQueue.length; i++) {
      if (!OfflineCacheManager.pendingQueue[i].cancelled) {
        out.push(OfflineCacheManager.pendingQueue[i].toSnapshot());
      }
    }
    return out;
  }

  static taskOf(bvid: string, cid: number): OfflineQueueTaskSnapshot | null {
    const k: string = OfflineCacheManager.keyOf(bvid, cid);
    if (OfflineCacheManager.activeTask !== null &&
      !OfflineCacheManager.activeTask.cancelled &&
      (OfflineCacheManager.activeTask.key === k ||
        (OfflineCacheManager.activeTask.req.bvid === bvid && OfflineCacheManager.activeTask.req.cid === cid))) {
      return OfflineCacheManager.activeTask.toSnapshot();
    }
    for (let i = 0; i < OfflineCacheManager.pendingQueue.length; i++) {
      const it: QueuedDownloadEntry = OfflineCacheManager.pendingQueue[i];
      if (!it.cancelled && (it.key === k || (it.req.bvid === bvid && it.req.cid === cid))) {
        return it.toSnapshot();
      }
    }
    return null;
  }

  static hasTask(bvid: string, cid: number): boolean {
    return OfflineCacheManager.taskOf(bvid, cid) !== null;
  }

  static pendingGalleryCount(): number {
    return OfflineCacheManager.pendingGalleryItems.length;
  }

  private static syncPendingGalleryCount(): void {
    AppStorage.setOrCreate(
      StorageKeys.OFFLINE_PENDING_GALLERY_COUNT,
      OfflineCacheManager.pendingGalleryItems.length
    );
  }

  private static enqueuePendingGalleryItem(item: OfflineCacheItem): void {
    const key: string = OfflineCacheManager.keyOf(item.bvid, item.cid);
    const next: OfflineCacheItem[] = [];
    for (let i = 0; i < OfflineCacheManager.pendingGalleryItems.length; i++) {
      const it: OfflineCacheItem = OfflineCacheManager.pendingGalleryItems[i];
      if (OfflineCacheManager.keyOf(it.bvid, it.cid) !== key) {
        next.push(it);
      }
    }
    next.push(item);
    OfflineCacheManager.pendingGalleryItems = next;
    OfflineCacheManager.syncPendingGalleryCount();
  }

  static markTaskSaveToGallery(bvid: string, cid: number, grantAtMs: number = 0): boolean {
    const k: string = OfflineCacheManager.keyOf(bvid, cid);
    if (OfflineCacheManager.activeTask !== null &&
      !OfflineCacheManager.activeTask.cancelled &&
      (OfflineCacheManager.activeTask.key === k ||
        (OfflineCacheManager.activeTask.req.bvid === bvid && OfflineCacheManager.activeTask.req.cid === cid))) {
      OfflineCacheManager.activeTask.req.saveToGallery = true;
      if (grantAtMs > 0) {
        OfflineCacheManager.activeTask.req.galleryGrantAtMs = grantAtMs;
      }
      return true;
    }
    for (let i = 0; i < OfflineCacheManager.pendingQueue.length; i++) {
      const it: QueuedDownloadEntry = OfflineCacheManager.pendingQueue[i];
      if (!it.cancelled && (it.key === k || (it.req.bvid === bvid && it.req.cid === cid))) {
        it.req.saveToGallery = true;
        if (grantAtMs > 0) {
          it.req.galleryGrantAtMs = grantAtMs;
        }
        return true;
      }
    }
    return false;
  }

  static scheduleForegroundGalleryFlush(): void {
    if (OfflineCacheManager.fgFlushTimer >= 0) {
      clearTimeout(OfflineCacheManager.fgFlushTimer);
      OfflineCacheManager.fgFlushTimer = -1;
    }
    if (OfflineCacheManager.pendingGalleryItems.length === 0) {
      return;
    }
    OfflineCacheManager.fgFlushTimer = setTimeout(() => {
      OfflineCacheManager.fgFlushTimer = -1;
      void OfflineCacheManager.flushPendingGalleryExports();
    }, 450);
  }

  static async flushPendingGalleryExports(): Promise<void> {
    if (OfflineCacheManager.flushingGallery || OfflineCacheManager.pendingGalleryItems.length === 0) {
      return;
    }
    if (AppStorage.get<boolean>(StorageKeys.APP_IN_BACKGROUND) === true) {
      OfflineCacheManager.syncPendingGalleryCount();
      return;
    }
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      return;
    }
    OfflineCacheManager.flushingGallery = true;
    const rawBatch: OfflineCacheItem[] = OfflineCacheManager.pendingGalleryItems.slice();
    OfflineCacheManager.pendingGalleryItems = [];
    OfflineCacheManager.syncPendingGalleryCount();
    try {
      const batch: OfflineCacheItem[] = dedupeGalleryItems(rawBatch, false);
      if (batch.length === 0) {
        return;
      }
      const targets: VideoGalleryTarget[] = [];
      for (let i = 0; i < batch.length; i++) {
        targets.push(VideoGalleryHelper.targetFromCacheItem(batch[i]));
      }
      const res: VideoGallerySaveResult = await VideoGalleryHelper.saveLocalVideosWithDialog(ctx, targets);
      if (res.deferredBackground) {
        for (let i = 0; i < batch.length; i++) {
          OfflineCacheManager.enqueuePendingGalleryItem(batch[i]);
        }
        return;
      }
      if (res.savedKeys.length > 0) {
        PrefsStore.markOfflineCachesSavedToGallery(res.savedKeys);
        Haptics.success();
        Toast.ok(res.message);
      } else if (res.canceled) {
        Toast.info('已保留在应用内缓存，可在「离线缓存」随时保存至图库');
      } else if (res.message !== '') {
        Toast.err(res.message);
      }
    } finally {
      OfflineCacheManager.flushingGallery = false;
      OfflineCacheManager.syncPendingGalleryCount();
      if (OfflineCacheManager.pendingGalleryItems.length > 0 &&
        AppStorage.get<boolean>(StorageKeys.APP_IN_BACKGROUND) !== true) {
        OfflineCacheManager.scheduleForegroundGalleryFlush();
      }
    }
  }

  private static notifyQueueChanged(force: boolean = true): void {
    const now: number = Date.now();
    if (!force && (now - OfflineCacheManager.lastTickAt) < 300) {
      return;
    }
    OfflineCacheManager.lastTickAt = now;
    AppStorage.setOrCreate('offlineCacheBusy', OfflineCacheManager.isBusy());
    AppStorage.setOrCreate('offlineQueueTick', now);
  }

  static enqueue(req: OfflineDownloadRequest, silentToast: boolean = false): boolean {
    if (req.bvid === '' && (req.epId ?? 0) <= 0) {
      return false;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.wifiOnlyDownload && NetUtil.isCellular()) {
      if (!silentToast) {
        Haptics.warn();
        Toast.err('当前已开启「仅 Wi-Fi 下载」，请连接 Wi-Fi 后缓存');
      }
      return false;
    }
    if (OfflineCacheManager.hasTask(req.bvid, req.cid)) {
      if (!silentToast) {
        Toast.info('该分 P 已在缓存队列中');
      }
      return false;
    }
    const entry: QueuedDownloadEntry = new QueuedDownloadEntry(req);
    OfflineCacheManager.pendingQueue.push(entry);
    OfflineCacheManager.batchTotalSubmitted += 1;
    OfflineCacheManager.notifyQueueChanged(true);
    if (!silentToast) {
      Haptics.tap();
      const label: string = req.partTitle !== '' ? req.partTitle : req.title;
      const qShort: string = qualityLabelOf(req.qn).split(' ')[0];
      if (OfflineCacheManager.activeTask !== null) {
        Toast.info('已加入缓存队列：' + label);
      } else {
        Toast.info('开始缓存 ' + qShort + '：' + label);
      }
    }
    OfflineCacheManager.kickWorker();
    return true;
  }

  static enqueueBatch(reqs: OfflineDownloadRequest[], skipCached: boolean = true): number {
    if (reqs.length === 0) {
      return 0;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.wifiOnlyDownload && NetUtil.isCellular()) {
      Haptics.warn();
      Toast.err('当前已开启「仅 Wi-Fi 下载」，请连接 Wi-Fi 后缓存');
      return 0;
    }
    const cachedSet: Set<string> = new Set<string>();
    if (skipCached) {
      const existing: OfflineCacheItem[] = PrefsStore.loadOfflineCaches();
      for (let i = 0; i < existing.length; i++) {
        cachedSet.add(OfflineCacheManager.keyOf(existing[i].bvid, existing[i].cid));
      }
    }
    let added: number = 0;
    for (let i = 0; i < reqs.length; i++) {
      const r: OfflineDownloadRequest = reqs[i];
      if (r.bvid === '' && (r.epId ?? 0) <= 0) {
        continue;
      }
      const k: string = OfflineCacheManager.keyOf(r.bvid, r.cid);
      if (skipCached && r.cid > 0 && cachedSet.has(k)) {
        continue;
      }
      if (OfflineCacheManager.hasTask(r.bvid, r.cid)) {
        continue;
      }
      OfflineCacheManager.pendingQueue.push(new QueuedDownloadEntry(r));
      OfflineCacheManager.batchTotalSubmitted += 1;
      added += 1;
    }
    if (added > 0) {
      Haptics.confirm();
      OfflineCacheManager.notifyQueueChanged(true);
      Toast.ok('已加入缓存队列（共 ' + String(added) + ' 个分 P）');
      OfflineCacheManager.kickWorker();
    } else {
      Toast.info('所有分 P 均已缓存或正在队列中');
    }
    return added;
  }

  static cancelTask(bvid: string, cid: number): boolean {
    const k: string = OfflineCacheManager.keyOf(bvid, cid);
    if (OfflineCacheManager.activeTask !== null &&
      (OfflineCacheManager.activeTask.key === k ||
        (OfflineCacheManager.activeTask.req.bvid === bvid && OfflineCacheManager.activeTask.req.cid === cid))) {
      OfflineCacheManager.activeTask.cancelled = true;
      OfflineCacheManager.activeTask.triggerActiveCancel();
      Haptics.soft();
      OfflineCacheManager.notifyQueueChanged(true);
      Toast.info('已取消当前缓存任务');
      return true;
    }
    const next: QueuedDownloadEntry[] = [];
    let removed: boolean = false;
    for (let i = 0; i < OfflineCacheManager.pendingQueue.length; i++) {
      const it: QueuedDownloadEntry = OfflineCacheManager.pendingQueue[i];
      if (!removed && (it.key === k || (it.req.bvid === bvid && it.req.cid === cid))) {
        it.cancelled = true;
        removed = true;
      } else {
        next.push(it);
      }
    }
    if (removed) {
      OfflineCacheManager.pendingQueue = next;
      Haptics.soft();
      OfflineCacheManager.notifyQueueChanged(true);
      Toast.info('已从缓存队列移除');
    }
    return removed;
  }

  static cancelAll(): void {
    const hadAny: boolean = OfflineCacheManager.isBusy();
    if (OfflineCacheManager.activeTask !== null) {
      OfflineCacheManager.activeTask.cancelled = true;
      OfflineCacheManager.activeTask.triggerActiveCancel();
    }
    for (let i = 0; i < OfflineCacheManager.pendingQueue.length; i++) {
      OfflineCacheManager.pendingQueue[i].cancelled = true;
    }
    OfflineCacheManager.pendingQueue = [];
    OfflineCacheManager.batchDoneCount = 0;
    OfflineCacheManager.batchFailCount = 0;
    OfflineCacheManager.batchTotalSubmitted = 0;
    OfflineCacheManager.notifyQueueChanged(true);
    if (hadAny) {
      Haptics.soft();
      Toast.info('已取消全部缓存任务');
    }
  }

  static async downloadStreamToFd(
    bvid: string,
    cid: number,
    qn: number,
    epId: number,
    fd: number,
    fallbackDurlUrl: string = '',
    onProgress?: (written: number, total: number) => void,
    shouldCancel?: () => boolean,
    onRegisterCancel?: (cancelFn: (() => void) | null) => void
  ): Promise<StreamDownloadResult> {
    if (shouldCancel !== undefined && shouldCancel()) {
      return {
        ok: false,
        bytesWritten: 0,
        totalBytes: 0,
        statusCode: -2,
        errorMsg: '已取消下载',
        usedUrl: ''
      };
    }
    const primaryMeta: CastStreamMeta = await BiliVideoApi.fetchCastPlayStream(bvid, cid, qn, epId);
    if (shouldCancel !== undefined && shouldCancel()) {
      return {
        ok: false,
        bytesWritten: 0,
        totalBytes: 0,
        statusCode: -2,
        errorMsg: '已取消下载',
        usedUrl: ''
      };
    }
    const urls: string[] = primaryMeta.urls.slice();
    if (fallbackDurlUrl !== '' && urls.indexOf(fallbackDurlUrl) < 0) {
      urls.push(fallbackDurlUrl);
    }
    if (urls.length > 0) {
      const firstRes: StreamDownloadResult = await BiliHttp.downloadMediaToFd(
        urls,
        fd,
        primaryMeta.sizeBytes,
        onProgress,
        shouldCancel,
        onRegisterCancel
      );
      if (firstRes.ok || firstRes.statusCode === -2) {
        return firstRes;
      }
      if (epId <= 0) {
        const stdMeta: CastStreamMeta = await BiliVideoApi.fetchStandardDurlStream(bvid, cid, Math.min(qn, 64));
        const extraUrls: string[] = [];
        for (let i = 0; i < stdMeta.urls.length; i++) {
          if (urls.indexOf(stdMeta.urls[i]) < 0) {
            extraUrls.push(stdMeta.urls[i]);
          }
        }
        if (extraUrls.length > 0) {
          try {
            fileIo.truncateSync(fd, 0);
          } catch (_te) {
          }
          return await BiliHttp.downloadMediaToFd(
            extraUrls,
            fd,
            stdMeta.sizeBytes,
            onProgress,
            shouldCancel,
            onRegisterCancel
          );
        }
      }
      return firstRes;
    }

    if (epId <= 0) {
      const stdMeta: CastStreamMeta = await BiliVideoApi.fetchStandardDurlStream(bvid, cid, Math.min(qn, 64));
      if (stdMeta.urls.length > 0) {
        return await BiliHttp.downloadMediaToFd(
          stdMeta.urls,
          fd,
          stdMeta.sizeBytes,
          onProgress,
          shouldCancel,
          onRegisterCancel
        );
      }
    }
    return {
      ok: false,
      bytesWritten: 0,
      totalBytes: 0,
      statusCode: -1,
      errorMsg: '未能获取可下载的视频流',
      usedUrl: ''
    };
  }

  private static kickWorker(): void {
    if (OfflineCacheManager.running) {
      return;
    }
    OfflineCacheManager.running = true;
    void OfflineCacheManager.runLoop();
  }

  private static async runLoop(): Promise<void> {
    try {
      while (OfflineCacheManager.pendingQueue.length > 0) {
        const nextEntry: QueuedDownloadEntry | undefined = OfflineCacheManager.pendingQueue.shift();
        if (nextEntry === undefined || nextEntry.cancelled) {
          continue;
        }
        const cfg: AppSettings = PrefsStore.settings();
        if (cfg.wifiOnlyDownload && NetUtil.isCellular()) {
          OfflineCacheManager.pendingQueue = [];
          OfflineCacheManager.activeTask = null;
          OfflineCacheManager.notifyQueueChanged(true);
          Haptics.warn();
          Toast.err('已切换至蜂窝网络，暂停剩余离线缓存');
          break;
        }
        OfflineCacheManager.activeTask = nextEntry;
        nextEntry.status = 'downloading';
        nextEntry.progress = 0;
        OfflineCacheManager.notifyQueueChanged(true);

        const singleMode: boolean = OfflineCacheManager.batchTotalSubmitted <= 1 &&
          OfflineCacheManager.pendingQueue.length === 0;
        const ok: boolean = await OfflineCacheManager.executeEntry(nextEntry, singleMode);
        if (!nextEntry.cancelled) {
          if (ok) {
            OfflineCacheManager.batchDoneCount += 1;
          } else {
            OfflineCacheManager.batchFailCount += 1;
          }
        }
        OfflineCacheManager.activeTask = null;
        OfflineCacheManager.notifyQueueChanged(true);
      }

      if (OfflineCacheManager.batchTotalSubmitted > 1) {
        const okCnt: number = OfflineCacheManager.batchDoneCount;
        const failCnt: number = OfflineCacheManager.batchFailCount;
        if (okCnt > 0 && failCnt === 0) {
          Haptics.success();
          Toast.ok('批量缓存完成（共 ' + String(okCnt) + ' 个分 P）');
        } else if (okCnt > 0 && failCnt > 0) {
          Toast.info('缓存结束：成功 ' + String(okCnt) + ' 项，失败 ' + String(failCnt) + ' 项');
        } else if (failCnt > 0) {
          Toast.err('离线缓存失败（' + String(failCnt) + ' 项）');
        }
      }
    } finally {
      OfflineCacheManager.activeTask = null;
      OfflineCacheManager.running = false;
      OfflineCacheManager.batchDoneCount = 0;
      OfflineCacheManager.batchFailCount = 0;
      OfflineCacheManager.batchTotalSubmitted = 0;
      OfflineCacheManager.notifyQueueChanged(true);
      if (OfflineCacheManager.pendingGalleryItems.length > 0) {
        void OfflineCacheManager.flushPendingGalleryExports();
      }
    }
  }

  private static async executeEntry(entry: QueuedDownloadEntry, notifyIndividually: boolean): Promise<boolean> {
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      return false;
    }
    const req: OfflineDownloadRequest = entry.req;
    let bvid: string = req.bvid;
    let cid: number = req.cid;
    const epId: number = req.epId ?? 0;
    let durationSec: number = req.durationSec;
    let cover: string = req.cover;

    if (epId <= 0 && bvid !== '' && cid > 0) {
      const knownCid: number = PlayPreloadCache.resolveKnownCid(bvid, cid);
      if (knownCid > 0 && knownCid !== cid) {
        cid = knownCid;
        req.cid = cid;
        entry.key = OfflineCacheManager.keyOf(bvid, cid);
      }
    }

    if (cid <= 0 && bvid !== '') {
      const resolved: VideoDetailModel | null = await BiliVideoApi.fetchDetail(bvid);
      if (entry.cancelled) {
        return false;
      }
      if (resolved !== null && resolved.cid > 0) {
        cid = resolved.cid;
        req.cid = cid;
        entry.key = OfflineCacheManager.keyOf(bvid, cid);
        if (durationSec <= 0 && resolved.duration > 0) {
          durationSec = resolved.duration;
        }
        if (cover === '' && resolved.cover !== '') {
          cover = resolved.cover;
        }
      }
    }

    if ((bvid === '' && epId <= 0) || cid <= 0) {
      if (notifyIndividually) {
        Toast.err('未能解析该分 P 视频信息');
      }
      return false;
    }

    const qn: number = req.qn > 0 ? req.qn : 80;
    const folderId: string = req.folderId;
    const folderName: string = req.folderName !== '' ? req.folderName : '默认未归档';
    const rootDir: string = ctx.filesDir + '/offline';
    const targetDir: string = folderId !== '' ? (rootDir + '/' + folderId) : rootDir;
    const safeBvid: string = bvid !== '' ? bvid : ('ep' + String(epId));
    let outPath: string = targetDir + '/' + safeBvid + '_' + String(cid) + '.mp4';
    let partPath: string = outPath + '.part';
    let openedFd: fileIo.File | null = null;
    try {
      try {
        fileIo.mkdirSync(rootDir);
      } catch (_e) {
      }
      if (folderId !== '') {
        try {
          fileIo.mkdirSync(targetDir);
        } catch (_e) {
        }
      }
      openedFd = fileIo.openSync(partPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      let lastPct: number = -1;
      let lastEmitAt: number = 0;
      const speedEst: DownloadSpeedEstimator = new DownloadSpeedEstimator(2200);
      const registerCancel = (fn: (() => void) | null): void => {
        entry.cancelActiveDownload = fn;
        if (fn !== null && entry.cancelled) {
          entry.triggerActiveCancel();
        }
      };
      const reportProgress = (written: number, total: number): void => {
        const now: number = Date.now();
        entry.writtenBytes = written;
        entry.totalBytes = total;
        entry.speedBytesPerSec = speedEst.sample(now, written);
        const pct: number = total > 0 ? Math.max(0, Math.min(99, Math.floor((written * 100) / total))) : 0;
        const changedEnough: boolean = Math.abs(pct - lastPct) >= 1 || lastPct < 0 || (now - lastEmitAt) >= 400;
        entry.progress = pct;
        if (changedEnough) {
          lastPct = pct;
          lastEmitAt = now;
          OfflineCacheManager.notifyQueueChanged(false);
        }
      };
      let dlRes: StreamDownloadResult = await OfflineCacheManager.downloadStreamToFd(
        bvid,
        cid,
        qn,
        epId,
        openedFd.fd,
        req.fallbackDurlUrl ?? '',
        reportProgress,
        (): boolean => entry.cancelled,
        registerCancel
      );
      fileIo.closeSync(openedFd.fd);
      openedFd = null;

      // 若推荐流/合集卡片携带的旧 cid 已失效导致拉流失败，先通过权威详情纠偏 cid 后重试下载
      if (!entry.cancelled && !dlRes.ok && dlRes.statusCode === -1 && epId <= 0 && bvid !== '' && cid > 0) {
        const authDetail: VideoDetailModel | null = await BiliVideoApi.fetchDetail(bvid);
        if (!entry.cancelled) {
          const authCidRes: VideoCidResolution = resolveAuthoritativeVideoCid(authDetail, cid);
          if (shouldRetryStreamWithAuthoritativeCid(cid, authCidRes)) {
            PlayPreloadCache.recordStaleCidRedirect(bvid, cid, authCidRes.cid);
            try {
              fileIo.unlinkSync(partPath);
            } catch (_re) {
            }
            cid = authCidRes.cid;
            req.cid = cid;
            entry.key = OfflineCacheManager.keyOf(bvid, cid);
            outPath = targetDir + '/' + safeBvid + '_' + String(cid) + '.mp4';
            partPath = outPath + '.part';
            lastPct = -1;
            lastEmitAt = 0;
            speedEst.reset();
            entry.speedBytesPerSec = 0;
            openedFd = fileIo.openSync(partPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
            dlRes = await OfflineCacheManager.downloadStreamToFd(
              bvid,
              cid,
              qn,
              epId,
              openedFd.fd,
              '',
              reportProgress,
              (): boolean => entry.cancelled,
              registerCancel
            );
            fileIo.closeSync(openedFd.fd);
            openedFd = null;
          }
        }
      }

      if (entry.cancelled || dlRes.statusCode === -2) {
        try {
          fileIo.unlinkSync(partPath);
        } catch (_ue) {
        }
        return false;
      }

      if (!dlRes.ok || dlRes.bytesWritten <= 0) {
        try {
          fileIo.unlinkSync(partPath);
        } catch (_ue) {
        }
        if (notifyIndividually) {
          Toast.err(dlRes.statusCode === -1
            ? '未能获取可离线缓存的视频流'
            : (dlRes.statusCode > 0 ? ('视频流下载失败（HTTP ' + String(dlRes.statusCode) + '）') : '视频流下载失败，请检查网络后重试'));
        }
        return false;
      }

      try {
        fileIo.unlinkSync(outPath);
      } catch (_oe) {
      }
      fileIo.renameSync(partPath, outPath);

      const savedItem: OfflineCacheItem = {
        bvid: safeBvid,
        cid: cid,
        title: req.title,
        cover: cover,
        ownerName: req.ownerName,
        qualityLabel: qualityLabelOf(qn).split(' ')[0],
        filePath: outPath,
        sizeBytes: dlRes.bytesWritten,
        durationSec: durationSec,
        createdAt: Date.now(),
        folderId: folderId,
        subtitleCuesJson: req.subtitleCuesJson ?? '',
        partTitle: req.partTitle,
        partIndex: req.partIndex,
        groupKey: req.groupKey,
        groupTitle: req.groupTitle,
        epId: epId > 0 ? epId : undefined
      };
      PrefsStore.saveOfflineCache(savedItem);
      entry.progress = 100;
      const wantGallery: boolean = req.saveToGallery === true || PrefsStore.settings().autoSaveCacheToGallery;
      if (wantGallery) {
        const grantAt: number = req.galleryGrantAtMs ?? 0;
        if (grantAt > 0 && isGalleryAuthWindowValid(grantAt, Date.now())) {
          const gRes: VideoGallerySaveResult = await VideoGalleryHelper.saveLocalVideoAfterSecurityClick(
            ctx,
            VideoGalleryHelper.targetFromCacheItem(savedItem)
          );
          if (gRes.ok) {
            PrefsStore.markOfflineCachesSavedToGallery(gRes.savedKeys);
            if (notifyIndividually) {
              Haptics.success();
              Toast.ok('已缓存并保存至系统图库（' + Format.bytes(dlRes.bytesWritten) + '）');
            }
            return true;
          }
        }
        OfflineCacheManager.enqueuePendingGalleryItem(savedItem);
        if (notifyIndividually) {
          Haptics.success();
          const inBg: boolean = AppStorage.get<boolean>(StorageKeys.APP_IN_BACKGROUND) === true;
          Toast.ok(inBg
            ? ('已缓存至「' + folderName + '」，返回应用后将保存至图库')
            : ('已缓存至「' + folderName + '」（' + Format.bytes(dlRes.bytesWritten) + '），正在保存至图库...'));
        }
        return true;
      }
      if (notifyIndividually) {
        Haptics.success();
        Toast.ok('已缓存至「' + folderName + '」（' + Format.bytes(dlRes.bytesWritten) + '）');
      }
      return true;
    } catch (_e) {
      if (openedFd !== null) {
        try {
          fileIo.closeSync(openedFd.fd);
        } catch (_ce) {
        }
      }
      try {
        fileIo.unlinkSync(partPath);
      } catch (_ue) {
      }
      if (notifyIndividually && !entry.cancelled) {
        Toast.err('写入本机缓存失败');
      }
      return false;
    }
  }
}
