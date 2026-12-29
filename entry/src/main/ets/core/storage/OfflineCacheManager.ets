import { fileIo } from '@kit.CoreFileKit';
import vrRender, { Mp4RemuxResult } from 'libvr_render.so';
import { AppCtx } from '../../common/AppCtx';
import { DiagLog } from '../../common/DiagLog';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { SafeArea } from '../../common/SafeArea';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { OfflineCacheItem, PlayStreamBundle, VideoDetailModel, VideoStreamTrack } from '../../common/Types';
import {
  VideoGalleryHelper,
  VideoGallerySaveResult,
  VideoGalleryTarget
} from '../../common/VideoGalleryHelper';
import {
  dedupeGalleryItems,
  isGalleryAuthWindowValid
} from '../../common/VideoGalleryRules';
import { BiliVideoApi, CastStreamMeta, qualityBadgeText } from '../api/BiliVideoApi';
import { BiliHttp, StreamDownloadResult } from '../net/BiliHttp';
import { DownloadSpeedEstimator } from '../net/MediaDownloadRules';
import { NetUtil } from '../net/NetUtil';
import { PlayPreloadCache } from '../player/PlayPreloadCache';
import {
  resolveAuthoritativeVideoCid,
  shouldRetryStreamWithAuthoritativeCid,
  VideoCidResolution
} from '../player/VideoCidRules';
import {
  computeCombinedDashDownloadPercent,
  computeDashDownloadPercent,
  OfflineDashTrackSelection,
  selectOfflineDashTracks
} from './OfflineCacheQualityRules';
import { OfflineDownloadBgController } from './OfflineDownloadBgController';
import {
  OfflineDownloadNotificationInput,
  OfflineTransferStage,
  shouldSuppressOfflineUiTick
} from './OfflineDownloadBgRules';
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
  preloadedBundle?: PlayStreamBundle;
  subtitleCuesJson?: string;
  saveToGallery?: boolean;
  galleryGrantAtMs?: number;
}

export interface OfflineMediaDownloadResult extends StreamDownloadResult {
  actualQn: number;
  usedDashRemux: boolean;
  durationSec: number;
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
  status: string; // 'queued' | 'downloading' | 'muxing'
  progress: number; // 0..100
  writtenBytes: number;
  totalBytes: number;
  speedBytesPerSec: number;
}

class QueuedDownloadEntry {
  key: string;
  req: OfflineDownloadRequest;
  actualQn: number = 80;
  status: string = 'queued';
  progress: number = 0;
  writtenBytes: number = 0;
  totalBytes: number = 0;
  speedBytesPerSec: number = 0;
  cancelled: boolean = false;
  cancelActiveDownload: (() => void) | null = null;

  constructor(req: OfflineDownloadRequest) {
    this.req = req;
    this.actualQn = req.qn > 0 ? req.qn : 80;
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
      qualityLabel: qualityBadgeText(this.actualQn),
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
    const inBg: boolean = AppStorage.get<boolean>(StorageKeys.APP_IN_BACKGROUND) === true;
    if (shouldSuppressOfflineUiTick(inBg, force, now, OfflineCacheManager.lastTickAt)) {
      return;
    }
    OfflineCacheManager.lastTickAt = now;
    AppStorage.setOrCreate('offlineCacheBusy', OfflineCacheManager.isBusy());
    AppStorage.setOrCreate('offlineQueueTick', now);
  }

  private static buildQueueBgNotificationInput(
    entry: QueuedDownloadEntry,
    stageOverride?: OfflineTransferStage
  ): OfflineDownloadNotificationInput {
    const label: string = entry.req.partTitle !== '' ? entry.req.partTitle : entry.req.title;
    const stage: OfflineTransferStage = stageOverride !== undefined
      ? stageOverride
      : (entry.status === 'muxing'
        ? 'muxing'
        : (entry.status === 'downloading' ? 'downloading' : 'queued'));
    return {
      itemTitle: label !== '' ? label : entry.req.bvid,
      qualityLabel: qualityBadgeText(entry.actualQn),
      currentProgress: entry.progress,
      completedCount: OfflineCacheManager.batchDoneCount + OfflineCacheManager.batchFailCount,
      remainingCount: OfflineCacheManager.pendingQueue.length,
      speedBytesPerSec: entry.speedBytesPerSec,
      stage: stage
    };
  }

  /** 应用切后台或息屏瞬间提前确保 DATA_TRANSFER 后台长时任务就绪 */
  static onAppBackgroundTransition(): void {
    OfflineDownloadBgController.onBackgroundTransition();
  }

  /** 应用返回前台时同步后台保活状态、刷新离线队列 UI 进度并触发待保存图库导出 */
  static onAppForeground(): void {
    OfflineDownloadBgController.onForegroundReturn();
    if (OfflineCacheManager.isBusy()) {
      OfflineCacheManager.notifyQueueChanged(true);
    }
  }

  /** 设置页或下载面板实时切换「后台离线缓存」开关时立即生效 */
  static syncBackgroundDownloadSetting(enabled: boolean): void {
    OfflineDownloadBgController.syncSettingChanged(enabled);
  }

  /** Ability 销毁时释放后台下载长时任务控制器状态 */
  static teardownBackgroundTasks(): void {
    OfflineDownloadBgController.teardown();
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
      const qShort: string = qualityBadgeText(req.qn > 0 ? req.qn : 80);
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

  private static unlinkSafe(filePath: string): void {
    if (filePath === '') {
      return;
    }
    try {
      fileIo.unlinkSync(filePath);
    } catch (_e) {
    }
  }

  private static closeFdSafe(fd: number): void {
    if (fd < 0) {
      return;
    }
    try {
      fileIo.closeSync(fd);
    } catch (_e) {
    }
  }

  private static buildTrackDownloadUrls(track: VideoStreamTrack, cfg: AppSettings, isAudio: boolean): string[] {
    const enforceDirectCell: boolean = cfg.biliDirectTraffic && NetUtil.isCellular();
    const ordered: string[] = (isAudio && cfg.audioIgnoreCdn && !enforceDirectCell)
      ? [track.baseUrl].concat(track.backupUrls)
      : NetUtil.buildOrderedCdnUrls(
          track.baseUrl,
          track.backupUrls,
          cfg.cdnNode,
          cfg.biliDirectTraffic,
          cfg.customCdnHost
        );
    const out: string[] = [];
    for (let i = 0; i < ordered.length; i++) {
      const u: string = ordered[i];
      if (u !== '' && out.indexOf(u) < 0) {
        out.push(u);
      }
    }
    if (track.baseUrl !== '' && out.indexOf(track.baseUrl) < 0) {
      out.push(track.baseUrl);
    }
    for (let i = 0; i < track.backupUrls.length; i++) {
      const bu: string = track.backupUrls[i];
      if (bu !== '' && out.indexOf(bu) < 0) {
        out.push(bu);
      }
    }
    return out;
  }

  private static async downloadSingleTrackToPath(
    urls: string[],
    dstPath: string,
    expectedSizeBytes: number,
    onProgress?: (written: number, total: number) => void,
    shouldCancel?: () => boolean,
    onRegisterCancel?: (cancelFn: (() => void) | null) => void,
    maxWorkersOverride?: number
  ): Promise<StreamDownloadResult> {
    let opened: fileIo.File | null = null;
    try {
      opened = fileIo.openSync(dstPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      const res: StreamDownloadResult = await BiliHttp.downloadMediaToFd(
        urls,
        opened.fd,
        expectedSizeBytes,
        onProgress,
        shouldCancel,
        onRegisterCancel,
        true,
        maxWorkersOverride
      );
      OfflineCacheManager.closeFdSafe(opened.fd);
      opened = null;
      return res;
    } catch (e) {
      if (opened !== null) {
        OfflineCacheManager.closeFdSafe(opened.fd);
      }
      return {
        ok: false,
        bytesWritten: 0,
        totalBytes: 0,
        statusCode: -1,
        errorMsg: String(e),
        usedUrl: ''
      };
    }
  }

  private static async copyFileToFdAsync(srcPath: string, dstFd: number): Promise<number> {
    let srcFile: fileIo.File | null = null;
    let totalWritten: number = 0;
    try {
      srcFile = fileIo.openSync(srcPath, fileIo.OpenMode.READ_ONLY);
      const buf: ArrayBuffer = new ArrayBuffer(512 * 1024);
      while (true) {
        const readLen: number = await fileIo.read(srcFile.fd, buf);
        if (readLen <= 0) {
          break;
        }
        const chunk: ArrayBuffer = readLen === buf.byteLength ? buf : buf.slice(0, readLen);
        let pos: number = 0;
        while (pos < chunk.byteLength) {
          const sliceBuf: ArrayBuffer = pos === 0 ? chunk : chunk.slice(pos);
          const w: number = await fileIo.write(dstFd, sliceBuf);
          if (w <= 0) {
            throw new Error('写入目标文件字节数为 0');
          }
          pos += w;
          totalWritten += w;
        }
      }
      return totalWritten;
    } finally {
      if (srcFile !== null) {
        OfflineCacheManager.closeFdSafe(srcFile.fd);
      }
    }
  }

  /**
   * 优先通过 B 站 DASH 高清双轨（支持 1080P+ / 1080P60 / 4K / HDR 真彩 / 杜比视界 / 8K）下载并调用原生 OH_AVMuxer 无损封装为标准 MP4；
   * 若目标视频无 DASH 可封装轨道或封装异常，自动降级回退单流 MP4 兜底，确保所有清晰度稳定落盘且不虚标清晰度标签。
   */
  static async downloadBestMediaToFile(
    bvid: string,
    cid: number,
    qn: number,
    epId: number,
    outPartPath: string,
    fallbackDurlUrl: string = '',
    preloadedBundle?: PlayStreamBundle,
    onProgress?: (written: number, total: number, pctOverride?: number) => void,
    shouldCancel?: () => boolean,
    onRegisterCancel?: (cancelFn: (() => void) | null) => void,
    onStageChange?: (stage: 'downloading' | 'muxing') => void,
    onResolvedQuality?: (actualQn: number) => void
  ): Promise<OfflineMediaDownloadResult> {
    const cancelledRes: OfflineMediaDownloadResult = {
      ok: false,
      bytesWritten: 0,
      totalBytes: 0,
      statusCode: -2,
      errorMsg: '已取消下载',
      usedUrl: '',
      actualQn: qn,
      usedDashRemux: false,
      durationSec: 0
    };
    if (shouldCancel !== undefined && shouldCancel()) {
      return cancelledRes;
    }

    const cfg: AppSettings = PrefsStore.settings();
    const isCell: boolean = NetUtil.isCellular();
    const preferAudioQn: number = isCell ? cfg.cellularAudioQuality : cfg.wifiAudioQuality;
    const dvSupported: boolean = SafeArea.isDisplayDolbyVisionSupported();
    const hdrSupported: boolean = SafeArea.isDisplayHdrSupported();

    let bundle: PlayStreamBundle | null = null;
    try {
      bundle = epId > 0
        ? await BiliVideoApi.fetchBangumiPlayUrl(epId, cid, qn)
        : await BiliVideoApi.fetchPlayUrl(bvid, cid, qn);
    } catch (_be) {
      bundle = null;
    }
    if ((bundle === null || bundle.dashVideos.length === 0) &&
      preloadedBundle !== undefined && preloadedBundle.dashVideos.length > 0) {
      bundle = preloadedBundle;
    }
    if (shouldCancel !== undefined && shouldCancel()) {
      return cancelledRes;
    }

    const videoTmpPath: string = outPartPath + '.v.m4s';
    const audioTmpPath: string = outPartPath + '.a.m4s';

    if (bundle !== null && bundle.dashVideos.length > 0) {
      for (let dvAttempt = 0; dvAttempt < 2; dvAttempt++) {
        const excludeDv: boolean = dvAttempt > 0;
        const selection: OfflineDashTrackSelection | null = selectOfflineDashTracks(bundle, qn, {
          preferVideoCodec: cfg.preferVideoCodec,
          preferAudioQuality: preferAudioQn,
          hdrPlayEnabled: cfg.hdrPlayEnabled,
          dvSupported: dvSupported,
          hdrSupported: hdrSupported,
          dolbyVisionMode: cfg.dolbyVisionMode,
          excludeDolbyVision: excludeDv
        });
        if (selection === null) {
          break;
        }
        if (onResolvedQuality !== undefined) {
          onResolvedQuality(selection.actualQn);
        }
        const videoUrls: string[] = OfflineCacheManager.buildTrackDownloadUrls(selection.video, cfg, false);
        const audioUrls: string[] = selection.audio !== null
          ? OfflineCacheManager.buildTrackDownloadUrls(selection.audio, cfg, true)
          : [];
        const hasAudio: boolean = audioUrls.length > 0;
        if (videoUrls.length === 0) {
          break;
        }

        OfflineCacheManager.unlinkSafe(videoTmpPath);
        OfflineCacheManager.unlinkSafe(audioTmpPath);
        OfflineCacheManager.unlinkSafe(outPartPath);

        let videoBytesFinal: number = 0;
        let audioBytesFinal: number = 0;
        const estAudio: number = hasAudio ? selection.estimatedAudioBytes : 0;

        try {
          if (onStageChange !== undefined) {
            onStageChange('downloading');
          }
          let videoWrittenLive: number = 0;
          let videoTotalLive: number = selection.estimatedVideoBytes;
          let audioWrittenLive: number = 0;
          let audioTotalLive: number = estAudio;
          let peerAborted: boolean = false;
          let cancelVideoFn: (() => void) | null = null;
          let cancelAudioFn: (() => void) | null = null;

          const triggerCancelBoth = (): void => {
            const fv: (() => void) | null = cancelVideoFn;
            const fa: (() => void) | null = cancelAudioFn;
            if (fv !== null) {
              try {
                fv();
              } catch (_cv) {
              }
            }
            if (fa !== null) {
              try {
                fa();
              } catch (_ca) {
              }
            }
          };

          const shouldStopTrack = (): boolean => {
            if (peerAborted) {
              return true;
            }
            return shouldCancel !== undefined && shouldCancel();
          };

          const emitCombinedProgress = (): void => {
            if (onProgress === undefined) {
              return;
            }
            const effVT: number = Math.max(videoTotalLive, videoWrittenLive);
            const effAT: number = hasAudio ? Math.max(audioTotalLive, audioWrittenLive) : 0;
            const pct: number = computeCombinedDashDownloadPercent(
              videoWrittenLive,
              effVT,
              audioWrittenLive,
              effAT,
              hasAudio
            );
            onProgress(videoWrittenLive + audioWrittenLive, effVT + effAT, pct);
          };

          if (onRegisterCancel !== undefined) {
            onRegisterCancel(triggerCancelBoth);
          }

          // 并行拉取 DASH 视频轨与音频轨（音频限 2 路轻量并发），彻底消除视频收尾后再冷启音频的 84% 断崖降速
          const videoTask: Promise<StreamDownloadResult> = OfflineCacheManager.downloadSingleTrackToPath(
            videoUrls,
            videoTmpPath,
            selection.estimatedVideoBytes,
            (written: number, total: number) => {
              videoWrittenLive = written;
              if (total > 0) {
                videoTotalLive = total;
              }
              emitCombinedProgress();
            },
            shouldStopTrack,
            (fn: (() => void) | null) => {
              cancelVideoFn = fn;
            }
          ).then((res: StreamDownloadResult) => {
            if (!res.ok || res.bytesWritten <= 0) {
              peerAborted = true;
              triggerCancelBoth();
            } else {
              videoWrittenLive = res.bytesWritten;
              videoTotalLive = res.bytesWritten;
              emitCombinedProgress();
            }
            return res;
          });

          const emptyAudioRes: StreamDownloadResult = {
            ok: true,
            bytesWritten: 0,
            totalBytes: 0,
            statusCode: 200,
            errorMsg: '',
            usedUrl: ''
          };
          const audioTask: Promise<StreamDownloadResult> = hasAudio
            ? OfflineCacheManager.downloadSingleTrackToPath(
                audioUrls,
                audioTmpPath,
                selection.estimatedAudioBytes,
                (written: number, total: number) => {
                  audioWrittenLive = written;
                  if (total > 0) {
                    audioTotalLive = total;
                  }
                  emitCombinedProgress();
                },
                shouldStopTrack,
                (fn: (() => void) | null) => {
                  cancelAudioFn = fn;
                },
                2
              ).then((res: StreamDownloadResult) => {
                if (!res.ok || res.bytesWritten <= 0) {
                  peerAborted = true;
                  triggerCancelBoth();
                } else {
                  audioWrittenLive = res.bytesWritten;
                  audioTotalLive = res.bytesWritten;
                  emitCombinedProgress();
                }
                return res;
              })
            : Promise.resolve<StreamDownloadResult>(emptyAudioRes);

          const pair: StreamDownloadResult[] = await Promise.all([videoTask, audioTask]);
          const vRes: StreamDownloadResult = pair[0];
          const aRes: StreamDownloadResult = pair[1];
          cancelVideoFn = null;
          cancelAudioFn = null;
          if (onRegisterCancel !== undefined) {
            onRegisterCancel(null);
          }

          const userCancelled: boolean = shouldCancel !== undefined && shouldCancel();
          if (userCancelled || (!peerAborted && (vRes.statusCode === -2 || (hasAudio && aRes.statusCode === -2)))) {
            return cancelledRes;
          }
          if (!vRes.ok || vRes.bytesWritten <= 0) {
            DiagLog.record(
              'CACHE',
              'dash_video_dl_fail qn=' + String(selection.actualQn) + ' code=' + String(vRes.statusCode)
            );
            break;
          }
          videoBytesFinal = vRes.bytesWritten;

          if (hasAudio) {
            if (!aRes.ok || aRes.bytesWritten <= 0) {
              DiagLog.record(
                'CACHE',
                'dash_audio_dl_fail qn=' + String(selection.actualQn) + ' code=' + String(aRes.statusCode)
              );
              break;
            }
            audioBytesFinal = aRes.bytesWritten;
          }

          if (onRegisterCancel !== undefined) {
            onRegisterCancel(null);
          }
          if (onStageChange !== undefined) {
            onStageChange('muxing');
          }
          const combinedBytes: number = videoBytesFinal + audioBytesFinal;
          if (onProgress !== undefined) {
            onProgress(combinedBytes, combinedBytes, computeDashDownloadPercent('mux', combinedBytes, combinedBytes, hasAudio));
          }

          const remuxStartMs: number = Date.now();
          const muxRes: Mp4RemuxResult = await vrRender.muxDashToMp4(
            videoTmpPath,
            hasAudio ? audioTmpPath : '',
            outPartPath
          );
          if (shouldCancel !== undefined && shouldCancel()) {
            OfflineCacheManager.unlinkSafe(outPartPath);
            return cancelledRes;
          }
          if (muxRes.ok && muxRes.outputBytes > 0) {
            DiagLog.record(
              'CACHE',
              'dash_remux ok qn=' + String(selection.actualQn) +
              ' vCodec=' + selection.video.codecs +
              ' aCodec=' + (selection.audio !== null ? selection.audio.codecs : 'none') +
              ' bytes=' + String(muxRes.outputBytes) +
              ' vF=' + String(muxRes.videoFrames) +
              ' aF=' + String(muxRes.audioFrames) +
              ' muxMs=' + String(Date.now() - remuxStartMs)
            );
            const resolvedDurSec: number = muxRes.durationMs > 0
              ? Math.floor(muxRes.durationMs / 1000)
              : (bundle.durationMs > 0 ? Math.floor(bundle.durationMs / 1000) : 0);
            return {
              ok: true,
              bytesWritten: muxRes.outputBytes,
              totalBytes: muxRes.outputBytes,
              statusCode: 200,
              errorMsg: '',
              usedUrl: videoUrls[0],
              actualQn: selection.actualQn,
              usedDashRemux: true,
              durationSec: resolvedDurSec
            };
          }

          DiagLog.record(
            'CACHE',
            'dash_remux fail qn=' + String(selection.actualQn) +
            ' vCodec=' + selection.video.codecs +
            ' err=' + muxRes.error
          );
          OfflineCacheManager.unlinkSafe(outPartPath);
          if (!excludeDv && selection.actualQn === 126) {
            // 杜比视界 (126) 封装不被系统支持时，严格沿 126 -> 125 (HDR 真彩) -> 120 (4K SDR) 自动降级重试
            continue;
          }
          break;
        } finally {
          OfflineCacheManager.unlinkSafe(videoTmpPath);
          OfflineCacheManager.unlinkSafe(audioTmpPath);
        }
      }
    }

    if (shouldCancel !== undefined && shouldCancel()) {
      return cancelledRes;
    }

    // DASH 不可用或封装失败时的兼容兜底：回退单流 MP4 (durl)
    const fallbackQn: number = Math.min(Math.max(16, qn), 80);
    if (onStageChange !== undefined) {
      onStageChange('downloading');
    }
    if (onResolvedQuality !== undefined) {
      onResolvedQuality(fallbackQn);
    }
    let openedFd: fileIo.File | null = null;
    try {
      openedFd = fileIo.openSync(outPartPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      const durlRes: StreamDownloadResult = await OfflineCacheManager.downloadStreamToFd(
        bvid,
        cid,
        fallbackQn,
        epId,
        openedFd.fd,
        fallbackDurlUrl !== '' ? fallbackDurlUrl : (bundle !== null ? bundle.durlFallbackUrl : ''),
        (written: number, total: number) => {
          if (onProgress !== undefined) {
            onProgress(written, total);
          }
        },
        shouldCancel,
        onRegisterCancel,
        true
      );
      OfflineCacheManager.closeFdSafe(openedFd.fd);
      openedFd = null;
      return {
        ok: durlRes.ok,
        bytesWritten: durlRes.bytesWritten,
        totalBytes: durlRes.totalBytes,
        statusCode: durlRes.statusCode,
        errorMsg: durlRes.errorMsg,
        usedUrl: durlRes.usedUrl,
        actualQn: fallbackQn,
        usedDashRemux: false,
        durationSec: bundle !== null && bundle.durationMs > 0 ? Math.floor(bundle.durationMs / 1000) : 0
      };
    } catch (e) {
      if (openedFd !== null) {
        OfflineCacheManager.closeFdSafe(openedFd.fd);
      }
      return {
        ok: false,
        bytesWritten: 0,
        totalBytes: 0,
        statusCode: -1,
        errorMsg: String(e),
        usedUrl: '',
        actualQn: fallbackQn,
        usedDashRemux: false,
        durationSec: 0
      };
    }
  }

  /**
   * 导出至系统文件夹专用高画质下载管线：在沙箱临时目录完成 DASH 下载与无损 MP4 合流后流式写入目标 fd，并自动清理临时文件。
   */
  static async downloadBestMediaToTargetFd(
    bvid: string,
    cid: number,
    qn: number,
    epId: number,
    targetFd: number,
    fallbackDurlUrl: string = '',
    preloadedBundle?: PlayStreamBundle,
    displayTitle: string = ''
  ): Promise<OfflineMediaDownloadResult> {
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      const fbRes: StreamDownloadResult = await OfflineCacheManager.downloadStreamToFd(
        bvid, cid, qn, epId, targetFd, fallbackDurlUrl
      );
      return {
        ok: fbRes.ok,
        bytesWritten: fbRes.bytesWritten,
        totalBytes: fbRes.totalBytes,
        statusCode: fbRes.statusCode,
        errorMsg: fbRes.errorMsg,
        usedUrl: fbRes.usedUrl,
        actualQn: Math.min(Math.max(16, qn), 80),
        usedDashRemux: false,
        durationSec: 0
      };
    }
    const tmpDir: string = ctx.cacheDir + '/offline_export_tmp';
    try {
      fileIo.mkdirSync(tmpDir);
    } catch (_e) {
    }
    const safeTag: string = (bvid !== '' ? bvid : ('ep' + String(epId))) + '_' + String(cid) + '_' + String(Date.now());
    const tmpMp4Path: string = tmpDir + '/' + safeTag + '.mp4';
    const leaseId: string = 'export_fd_' + safeTag;
    const itemTitle: string = displayTitle !== '' ? displayTitle : (bvid !== '' ? bvid : ('ep' + String(epId)));
    let resolvedExportQn: number = qn > 0 ? qn : 80;
    const speedEst: DownloadSpeedEstimator = new DownloadSpeedEstimator(2200);
    await OfflineDownloadBgController.beginTransferLease(leaseId, {
      itemTitle: itemTitle,
      qualityLabel: qualityBadgeText(resolvedExportQn),
      currentProgress: 0,
      completedCount: 0,
      remainingCount: 0,
      speedBytesPerSec: 0,
      stage: 'exporting'
    });
    try {
      const dlRes: OfflineMediaDownloadResult = await OfflineCacheManager.downloadBestMediaToFile(
        bvid,
        cid,
        qn,
        epId,
        tmpMp4Path,
        fallbackDurlUrl,
        preloadedBundle,
        (written: number, total: number, pctOverride?: number) => {
          const pct: number = pctOverride !== undefined
            ? Math.max(0, Math.min(99, pctOverride))
            : (total > 0 ? Math.max(0, Math.min(99, Math.floor((written * 100) / total))) : 0);
          OfflineDownloadBgController.reportProgress(leaseId, {
            itemTitle: itemTitle,
            qualityLabel: qualityBadgeText(resolvedExportQn),
            currentProgress: pct,
            completedCount: 0,
            remainingCount: 0,
            speedBytesPerSec: speedEst.sample(Date.now(), written),
            stage: 'exporting'
          });
        },
        undefined,
        undefined,
        (stage: 'downloading' | 'muxing') => {
          OfflineDownloadBgController.reportProgress(leaseId, {
            itemTitle: itemTitle,
            qualityLabel: qualityBadgeText(resolvedExportQn),
            currentProgress: stage === 'muxing' ? 97 : 0,
            completedCount: 0,
            remainingCount: 0,
            speedBytesPerSec: 0,
            stage: stage === 'muxing' ? 'muxing' : 'exporting'
          }, true);
        },
        (actualQn: number) => {
          if (actualQn > 0) {
            resolvedExportQn = actualQn;
          }
        }
      );
      if (!dlRes.ok || dlRes.bytesWritten <= 0) {
        return dlRes;
      }
      OfflineDownloadBgController.reportProgress(leaseId, {
        itemTitle: itemTitle,
        qualityLabel: qualityBadgeText(dlRes.actualQn > 0 ? dlRes.actualQn : resolvedExportQn),
        currentProgress: 99,
        completedCount: 0,
        remainingCount: 0,
        speedBytesPerSec: 0,
        stage: 'exporting'
      }, true);
      const copiedBytes: number = await OfflineCacheManager.copyFileToFdAsync(tmpMp4Path, targetFd);
      return {
        ok: copiedBytes > 0,
        bytesWritten: copiedBytes,
        totalBytes: copiedBytes,
        statusCode: copiedBytes > 0 ? 200 : -1,
        errorMsg: copiedBytes > 0 ? '' : '写入目标文件失败',
        usedUrl: dlRes.usedUrl,
        actualQn: dlRes.actualQn,
        usedDashRemux: dlRes.usedDashRemux,
        durationSec: dlRes.durationSec
      };
    } finally {
      OfflineDownloadBgController.endTransferLease(leaseId);
      OfflineCacheManager.unlinkSafe(tmpMp4Path);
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
    onRegisterCancel?: (cancelFn: (() => void) | null) => void,
    allowOutOfOrderWrite: boolean = false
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
        onRegisterCancel,
        allowOutOfOrderWrite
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
            onRegisterCancel,
            allowOutOfOrderWrite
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
          onRegisterCancel,
          allowOutOfOrderWrite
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
    const firstEntry: QueuedDownloadEntry | undefined = OfflineCacheManager.pendingQueue.length > 0
      ? OfflineCacheManager.pendingQueue[0]
      : undefined;
    const initialTitle: string = firstEntry !== undefined
      ? (firstEntry.req.partTitle !== '' ? firstEntry.req.partTitle : firstEntry.req.title)
      : '离线缓存视频';
    const initialQn: number = firstEntry !== undefined ? firstEntry.actualQn : 80;
    await OfflineDownloadBgController.beginTransferLease('offline_queue', {
      itemTitle: initialTitle,
      qualityLabel: qualityBadgeText(initialQn),
      currentProgress: 0,
      completedCount: 0,
      remainingCount: Math.max(0, OfflineCacheManager.pendingQueue.length - 1),
      speedBytesPerSec: 0,
      stage: 'queued'
    });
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
        OfflineDownloadBgController.reportProgress(
          'offline_queue',
          OfflineCacheManager.buildQueueBgNotificationInput(nextEntry, 'downloading'),
          true
        );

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
      OfflineDownloadBgController.endTransferLease('offline_queue');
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
      let lastPct: number = -1;
      let lastEmitAt: number = 0;
      const speedEst: DownloadSpeedEstimator = new DownloadSpeedEstimator(2200);
      const registerCancel = (fn: (() => void) | null): void => {
        entry.cancelActiveDownload = fn;
        if (fn !== null && entry.cancelled) {
          entry.triggerActiveCancel();
        }
      };
      const reportProgress = (written: number, total: number, pctOverride?: number): void => {
        const now: number = Date.now();
        entry.writtenBytes = written;
        entry.totalBytes = total;
        entry.speedBytesPerSec = entry.status === 'muxing' ? 0 : speedEst.sample(now, written);
        const computedPct: number = total > 0 ? Math.max(0, Math.min(99, Math.floor((written * 100) / total))) : 0;
        const pct: number = pctOverride !== undefined ? Math.max(0, Math.min(99, pctOverride)) : computedPct;
        const changedEnough: boolean = Math.abs(pct - lastPct) >= 1 || lastPct < 0 || (now - lastEmitAt) >= 400;
        entry.progress = pct;
        OfflineDownloadBgController.reportProgress(
          'offline_queue',
          OfflineCacheManager.buildQueueBgNotificationInput(entry)
        );
        if (changedEnough) {
          lastPct = pct;
          lastEmitAt = now;
          OfflineCacheManager.notifyQueueChanged(false);
        }
      };
      const handleStageChange = (stage: 'downloading' | 'muxing'): void => {
        if (entry.status !== stage) {
          entry.status = stage;
          if (stage === 'muxing') {
            entry.speedBytesPerSec = 0;
            entry.progress = Math.max(entry.progress, 96);
          }
          OfflineDownloadBgController.reportProgress(
            'offline_queue',
            OfflineCacheManager.buildQueueBgNotificationInput(entry, stage),
            true
          );
          OfflineCacheManager.notifyQueueChanged(true);
        }
      };
      const handleResolvedQuality = (resolvedQn: number): void => {
        if (resolvedQn > 0 && entry.actualQn !== resolvedQn) {
          entry.actualQn = resolvedQn;
          OfflineDownloadBgController.reportProgress(
            'offline_queue',
            OfflineCacheManager.buildQueueBgNotificationInput(entry)
          );
          OfflineCacheManager.notifyQueueChanged(true);
        }
      };
      let dlRes: OfflineMediaDownloadResult = await OfflineCacheManager.downloadBestMediaToFile(
        bvid,
        cid,
        qn,
        epId,
        partPath,
        req.fallbackDurlUrl ?? '',
        req.preloadedBundle,
        reportProgress,
        (): boolean => entry.cancelled,
        registerCancel,
        handleStageChange,
        handleResolvedQuality
      );

      // 若推荐流/合集卡片携带的旧 cid 已失效导致拉流失败，先通过权威详情纠偏 cid 后重试下载
      if (!entry.cancelled && !dlRes.ok && dlRes.statusCode === -1 && epId <= 0 && bvid !== '' && cid > 0) {
        const authDetail: VideoDetailModel | null = await BiliVideoApi.fetchDetail(bvid);
        if (!entry.cancelled) {
          const authCidRes: VideoCidResolution = resolveAuthoritativeVideoCid(authDetail, cid);
          if (shouldRetryStreamWithAuthoritativeCid(cid, authCidRes)) {
            PlayPreloadCache.recordStaleCidRedirect(bvid, cid, authCidRes.cid);
            OfflineCacheManager.unlinkSafe(partPath);
            cid = authCidRes.cid;
            req.cid = cid;
            entry.key = OfflineCacheManager.keyOf(bvid, cid);
            outPath = targetDir + '/' + safeBvid + '_' + String(cid) + '.mp4';
            partPath = outPath + '.part';
            lastPct = -1;
            lastEmitAt = 0;
            speedEst.reset();
            entry.speedBytesPerSec = 0;
            entry.status = 'downloading';
            dlRes = await OfflineCacheManager.downloadBestMediaToFile(
              bvid,
              cid,
              qn,
              epId,
              partPath,
              '',
              undefined,
              reportProgress,
              (): boolean => entry.cancelled,
              registerCancel,
              handleStageChange,
              handleResolvedQuality
            );
          }
        }
      }

      if (entry.cancelled || dlRes.statusCode === -2) {
        OfflineCacheManager.unlinkSafe(partPath);
        return false;
      }

      if (!dlRes.ok || dlRes.bytesWritten <= 0) {
        OfflineCacheManager.unlinkSafe(partPath);
        if (notifyIndividually) {
          Toast.err(dlRes.statusCode === -1
            ? '未能获取可离线缓存的视频流'
            : (dlRes.statusCode > 0 ? ('视频流下载失败（HTTP ' + String(dlRes.statusCode) + '）') : '视频流下载失败，请检查网络后重试'));
        }
        return false;
      }

      OfflineCacheManager.unlinkSafe(outPath);
      fileIo.renameSync(partPath, outPath);

      const finalQn: number = dlRes.actualQn > 0 ? dlRes.actualQn : qn;
      const finalQualityBadge: string = qualityBadgeText(finalQn);
      const finalDurationSec: number = durationSec > 0 ? durationSec : dlRes.durationSec;

      const savedItem: OfflineCacheItem = {
        bvid: safeBvid,
        cid: cid,
        title: req.title,
        cover: cover,
        ownerName: req.ownerName,
        qualityLabel: finalQualityBadge,
        filePath: outPath,
        sizeBytes: dlRes.bytesWritten,
        durationSec: finalDurationSec,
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
              Toast.ok('已缓存 ' + finalQualityBadge + ' 并保存至系统图库（' + Format.bytes(dlRes.bytesWritten) + '）');
            }
            return true;
          }
        }
        OfflineCacheManager.enqueuePendingGalleryItem(savedItem);
        if (notifyIndividually) {
          Haptics.success();
          const inBg: boolean = AppStorage.get<boolean>(StorageKeys.APP_IN_BACKGROUND) === true;
          Toast.ok(inBg
            ? ('已缓存 ' + finalQualityBadge + ' 至「' + folderName + '」，返回应用后将保存至图库')
            : ('已缓存 ' + finalQualityBadge + ' 至「' + folderName + '」（' + Format.bytes(dlRes.bytesWritten) + '），正在保存至图库...'));
        }
        return true;
      }
      if (notifyIndividually) {
        Haptics.success();
        Toast.ok('已缓存 ' + finalQualityBadge + ' 至「' + folderName + '」（' + Format.bytes(dlRes.bytesWritten) + '）');
      }
      return true;
    } catch (_e) {
      OfflineCacheManager.unlinkSafe(partPath);
      if (notifyIndividually && !entry.cancelled) {
        Toast.err('写入本机缓存失败');
      }
      return false;
    }
  }
}
