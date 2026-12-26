import { common } from '@kit.AbilityKit';
import { uniformTypeDescriptor as utd } from '@kit.ArkData';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { systemShare } from '@kit.ShareKit';
import { DiagLog } from './DiagLog';
import { DownloadedImage, ImageSaveHelper } from './ImageSaveHelper';
import {
  IMAGE_SHARE_CACHE_EXT_CANDIDATES,
  IMAGE_SHARE_CACHE_MAX_FILES,
  IMAGE_SHARE_CACHE_SUBDIR,
  IMAGE_SHARE_DOWNLOAD_CONCURRENCY,
  IMAGE_SHARE_LOCAL_MAX_BYTES,
  ShareBatchUrlPlan,
  ShareImageFormatPlan,
  buildShareImageCacheStem,
  buildShareImageFilename,
  buildShareImageRecordTitle,
  buildShareImageResultMessage,
  isLocalImageSourceUrl,
  normalizeShareBatchImageUrls,
  resolveShareImageDotExt,
  resolveShareImageFormatPlan
} from './ImageShareRules';
import { resolveShareStorageBaseDir } from './ShareCardRules';
import { StorageKeys } from './StorageKeys';

const LOG_TAG: string = 'ImageShareHelper';
const MIN_VALID_CACHE_BYTES: number = 64;

export interface ImageShareProgress {
  phase: 'download' | 'open';
  completed: number;
  total: number;
}

export interface ImageShareResult {
  ok: boolean;
  canceled?: boolean;
  sharedCount: number;
  failedCount: number;
  totalCount: number;
  truncatedCount: number;
  message: string;
}

interface StagedShareImage {
  index: number;
  filePath: string;
  uri: string;
  ext: string;
}

interface CacheFileStat {
  path: string;
  mtime: number;
}

function formatShareErr(err: Object): string {
  try {
    const rec: Record<string, Object> = err as Record<string, Object>;
    const code: string = rec['code'] !== undefined ? String(rec['code']) : '';
    const msg: string = rec['message'] !== undefined ? String(rec['message']) : '';
    if (code !== '' || msg !== '') {
      return (code !== '' ? ('code=' + code + ' ') : '') + msg;
    }
  } catch (_e) {
  }
  return String(err);
}

function resolveImageShareUtd(ext: string): string {
  const dotExt: string = resolveShareImageDotExt(ext);
  if (dotExt !== '') {
    try {
      const exact: string = utd.getUniformDataTypeByFilenameExtension(dotExt, utd.UniformDataType.IMAGE);
      if (exact !== '') {
        return exact;
      }
    } catch (_e) {
    }
  }
  return utd.UniformDataType.IMAGE;
}

/**
 * 远程/本地图片原图拉取与鸿蒙原生 Share Kit 系统分享封装（支持单图与多图批量分享）：
 * - 复用 ImageSaveHelper 原图拉取与魔数嗅探能力（剥离 B 站 @720w.webp 缩略后缀，保留高清原图与动图 GIF）；
 * - WebP / AVIF / HEIC / BMP 自动转为高兼容 JPEG，确保微信 / QQ / 华为分享等目标应用稳定识别与预览；
 * - 落盘至持久化 filesDir/share_images 目录并按 LRU 上限清理，避免 ShareController.show 返回后目标应用异步读取报 ENOENT；
 * - 单图走 SelectionMode.SINGLE + SharePreviewMode.DETAIL，多图走 SelectionMode.BATCH + SharePreviewMode.DETAIL。
 */
export class ImageShareHelper {
  private static activeShareBusy: boolean = false;

  private static ensureShareImageDir(ctx: common.UIAbilityContext): string {
    const baseDir: string = resolveShareStorageBaseDir(
      ctx.filesDir !== undefined ? ctx.filesDir : '',
      ctx.cacheDir !== undefined ? ctx.cacheDir : ''
    );
    const dir: string = baseDir + '/' + IMAGE_SHARE_CACHE_SUBDIR;
    try {
      fileIo.mkdirSync(dir, true);
    } catch (_e) {
    }
    return dir;
  }

  private static readLocalImageBytes(localUri: string): ArrayBuffer | null {
    let file: fileIo.File | null = null;
    try {
      try {
        file = fileIo.openSync(localUri, fileIo.OpenMode.READ_ONLY);
      } catch (_openErr) {
        if (localUri.startsWith('file://')) {
          const resolvedPath: string = new fileUri.FileUri(localUri).path;
          if (resolvedPath !== '') {
            file = fileIo.openSync(resolvedPath, fileIo.OpenMode.READ_ONLY);
          }
        }
      }
      if (file === null) {
        return null;
      }
      const st: fileIo.Stat = fileIo.statSync(file.fd);
      if (st.size <= 0 || st.size > IMAGE_SHARE_LOCAL_MAX_BYTES) {
        return null;
      }
      const buf: ArrayBuffer = new ArrayBuffer(st.size);
      const readLen: number = fileIo.readSync(file.fd, buf);
      if (readLen <= 0) {
        return null;
      }
      return readLen === st.size ? buf : buf.slice(0, readLen);
    } catch (_e) {
      return null;
    } finally {
      if (file !== null) {
        try {
          fileIo.closeSync(file.fd);
        } catch (_ce) {
        }
      }
    }
  }

  private static tryFindCachedShareFile(
    dir: string,
    rawUrl: string,
    index: number
  ): StagedShareImage | null {
    const stem: string = buildShareImageCacheStem(rawUrl);
    for (let i = 0; i < IMAGE_SHARE_CACHE_EXT_CANDIDATES.length; i++) {
      const ext: string = IMAGE_SHARE_CACHE_EXT_CANDIDATES[i];
      const fullPath: string = dir + '/' + stem + '.' + ext;
      try {
        const st: fileIo.Stat = fileIo.statSync(fullPath);
        if (st.size >= MIN_VALID_CACHE_BYTES) {
          return {
            index: index,
            filePath: fullPath,
            uri: fileUri.getUriFromPath(fullPath),
            ext: ext
          };
        }
      } catch (_e) {
      }
    }
    return null;
  }

  private static async writeAtomicShareFile(
    targetPath: string,
    data: ArrayBuffer,
    runId: string,
    idx: number
  ): Promise<boolean> {
    if (targetPath === '' || data.byteLength <= 0) {
      return false;
    }
    const tmpPath: string = targetPath + '.tmp_' + runId + '_' + String(idx);
    let tmpFile: fileIo.File | null = null;
    try {
      tmpFile = await fileIo.open(
        tmpPath,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC
      );
      await fileIo.write(tmpFile.fd, data);
      await fileIo.close(tmpFile.fd);
      tmpFile = null;
      try {
        fileIo.renameSync(tmpPath, targetPath);
        return true;
      } catch (_renErr) {
        try {
          fileIo.unlinkSync(tmpPath);
        } catch (_ue) {
        }
      }
    } catch (_tmpErr) {
      if (tmpFile !== null) {
        try {
          await fileIo.close(tmpFile.fd);
        } catch (_ce) {
        }
        tmpFile = null;
      }
      try {
        fileIo.unlinkSync(tmpPath);
      } catch (_ue) {
      }
    }

    let directFile: fileIo.File | null = null;
    try {
      directFile = await fileIo.open(
        targetPath,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC
      );
      await fileIo.write(directFile.fd, data);
      return true;
    } catch (writeErr) {
      DiagLog.record('SHARE', 'img write fail err=' + formatShareErr(writeErr as Object));
      return false;
    } finally {
      if (directFile !== null) {
        try {
          await fileIo.close(directFile.fd);
        } catch (_ce) {
        }
      }
    }
  }

  private static pruneShareImageCache(dir: string, keepPaths: Set<string>): void {
    try {
      const names: string[] = fileIo.listFileSync(dir);
      const maxKeep: number = Math.max(IMAGE_SHARE_CACHE_MAX_FILES, keepPaths.size);
      if (names.length <= maxKeep) {
        return;
      }
      const candidates: CacheFileStat[] = [];
      for (let i = 0; i < names.length; i++) {
        const name: string = names[i];
        if (name.indexOf('.tmp_') >= 0) {
          continue;
        }
        const full: string = dir + '/' + name;
        if (keepPaths.has(full)) {
          continue;
        }
        try {
          const st: fileIo.Stat = fileIo.statSync(full);
          candidates.push({ path: full, mtime: st.mtime });
        } catch (_se) {
        }
      }
      candidates.sort((a: CacheFileStat, b: CacheFileStat) => a.mtime - b.mtime);
      const removeCount: number = Math.max(0, names.length - maxKeep);
      for (let i = 0; i < removeCount && i < candidates.length; i++) {
        try {
          fileIo.unlinkSync(candidates[i].path);
        } catch (_ue) {
        }
      }
    } catch (_le) {
    }
  }

  private static async stageOneImage(
    dir: string,
    rawUrl: string,
    runId: string,
    index: number
  ): Promise<StagedShareImage | null> {
    const trimmed: string = rawUrl.trim();
    if (trimmed === '') {
      return null;
    }

    let dl: DownloadedImage | null = null;
    if (isLocalImageSourceUrl(trimmed)) {
      const localBytes: ArrayBuffer | null = ImageShareHelper.readLocalImageBytes(trimmed);
      if (localBytes === null || localBytes.byteLength <= 0) {
        return null;
      }
      const ext: string = ImageSaveHelper.detectMagicExt(localBytes);
      if (ext === '') {
        return null;
      }
      dl = { data: localBytes, ext: ext };
    } else {
      const cached: StagedShareImage | null = ImageShareHelper.tryFindCachedShareFile(dir, trimmed, index);
      if (cached !== null) {
        return cached;
      }
      dl = await ImageSaveHelper.downloadOriginalImage(trimmed);
    }

    if (dl === null || dl.data.byteLength <= 0) {
      return null;
    }

    const plan: ShareImageFormatPlan = resolveShareImageFormatPlan(dl.ext);
    let finalData: ArrayBuffer = dl.data;
    let finalExt: string = plan.ext;
    if (plan.needTranscodeToJpeg) {
      const jpgBuf: ArrayBuffer | null = await ImageSaveHelper.transcodeImageToJpeg(dl.data);
      if (jpgBuf !== null && jpgBuf.byteLength > 0) {
        finalData = jpgBuf;
        finalExt = 'jpg';
      } else {
        finalExt = dl.ext !== '' ? dl.ext : 'jpg';
      }
    }

    const filename: string = buildShareImageFilename(trimmed, finalExt);
    const targetPath: string = dir + '/' + filename;
    const wrote: boolean = await ImageShareHelper.writeAtomicShareFile(targetPath, finalData, runId, index);
    if (!wrote) {
      return null;
    }
    return {
      index: index,
      filePath: targetPath,
      uri: fileUri.getUriFromPath(targetPath),
      ext: finalExt
    };
  }

  private static async showSharePanel(
    ctx: common.UIAbilityContext,
    staged: StagedShareImage[]
  ): Promise<boolean> {
    if (staged.length === 0) {
      return false;
    }
    const total: number = staged.length;
    const first: StagedShareImage = staged[0];
    const firstRecord: systemShare.SharedRecord = {
      utd: resolveImageShareUtd(first.ext),
      uri: first.uri,
      title: buildShareImageRecordTitle(0, total)
    };
    const shareData: systemShare.SharedData = new systemShare.SharedData(firstRecord);
    let addedCount: number = 1;
    for (let i = 1; i < staged.length; i++) {
      const item: StagedShareImage = staged[i];
      try {
        shareData.addRecord({
          utd: resolveImageShareUtd(item.ext),
          uri: item.uri,
          title: buildShareImageRecordTitle(i, total)
        });
        addedCount += 1;
      } catch (addErr) {
        DiagLog.record('SHARE', 'img addRecord fail idx=' + String(i) + ' err=' + formatShareErr(addErr as Object));
      }
    }

    const mode: systemShare.SelectionMode = addedCount > 1
      ? systemShare.SelectionMode.BATCH
      : systemShare.SelectionMode.SINGLE;
    try {
      const controller: systemShare.ShareController = new systemShare.ShareController(shareData);
      await controller.show(ctx, {
        previewMode: systemShare.SharePreviewMode.DETAIL,
        selectionMode: mode
      });
      DiagLog.record('SHARE', 'img ok count=' + String(addedCount) + ' mode=' + (addedCount > 1 ? 'BATCH' : 'SINGLE'));
      hilog.info(0x0000, LOG_TAG, 'shareImages ok count=%{public}d batch=%{public}d', addedCount, addedCount > 1 ? 1 : 0);
      return true;
    } catch (detailErr) {
      const detailMsg: string = formatShareErr(detailErr as Object);
      DiagLog.record('SHARE', 'img DETAIL fallback DEFAULT err=' + detailMsg);
      hilog.warn(0x0000, LOG_TAG, 'DETAIL preview failed, fallback DEFAULT: %{public}s', detailMsg);
      try {
        const fallbackCtrl: systemShare.ShareController = new systemShare.ShareController(shareData);
        await fallbackCtrl.show(ctx, {
          previewMode: systemShare.SharePreviewMode.DEFAULT,
          selectionMode: mode
        });
        return true;
      } catch (fallbackErr) {
        const fbMsg: string = formatShareErr(fallbackErr as Object);
        DiagLog.record('SHARE', 'img show fail=' + fbMsg);
        hilog.warn(0x0000, LOG_TAG, 'shareImages show fail: %{public}s', fbMsg);
        return false;
      }
    }
  }

  /**
   * 下载单张原图并拉起鸿蒙系统分享面板（SharePreviewMode.DETAIL + SelectionMode.SINGLE）。
   */
  static async shareSingleImage(
    context: common.UIAbilityContext,
    rawUrl: string,
    isCanceled?: () => boolean
  ): Promise<ImageShareResult> {
    const trimmed: string = rawUrl.trim();
    if (trimmed === '') {
      return {
        ok: false,
        sharedCount: 0,
        failedCount: 0,
        totalCount: 0,
        truncatedCount: 0,
        message: '图片地址无效'
      };
    }
    return await ImageShareHelper.shareBatchImages(context, [trimmed], undefined, isCanceled);
  }

  /**
   * 限流并发拉取单张或多张原图并拉起鸿蒙系统分享面板（支持多图 SelectionMode.BATCH 批量分享）。
   */
  static async shareBatchImages(
    context: common.UIAbilityContext,
    rawUrls: string[],
    onProgress?: (p: ImageShareProgress) => void,
    isCanceled?: () => boolean
  ): Promise<ImageShareResult> {
    if (ImageShareHelper.activeShareBusy) {
      return {
        ok: false,
        canceled: true,
        sharedCount: 0,
        failedCount: 0,
        totalCount: 0,
        truncatedCount: 0,
        message: ''
      };
    }
    const plan: ShareBatchUrlPlan = normalizeShareBatchImageUrls(rawUrls);
    const urls: string[] = plan.urls;
    if (urls.length === 0) {
      return {
        ok: false,
        sharedCount: 0,
        failedCount: 0,
        totalCount: 0,
        truncatedCount: 0,
        message: '图片地址无效'
      };
    }

    ImageShareHelper.activeShareBusy = true;
    const runId: string = String(Date.now());
    try {
      const dir: string = ImageShareHelper.ensureShareImageDir(context);
      const total: number = urls.length;
      const slots: Array<StagedShareImage | null> = [];
      for (let i = 0; i < total; i++) {
        slots.push(null);
      }
      let nextIdx: number = 0;
      let doneCount: number = 0;
      let failedCount: number = 0;

      if (onProgress !== undefined) {
        onProgress({ phase: 'download', completed: 0, total: total });
      }

      const worker = async (): Promise<void> => {
        while (true) {
          if (isCanceled !== undefined && isCanceled()) {
            return;
          }
          const curIdx: number = nextIdx;
          if (curIdx >= total) {
            return;
          }
          nextIdx += 1;
          let stagedItem: StagedShareImage | null = null;
          try {
            stagedItem = await ImageShareHelper.stageOneImage(dir, urls[curIdx], runId, curIdx);
          } catch (stageErr) {
            DiagLog.record('SHARE', 'img stage err idx=' + String(curIdx) + ' err=' + formatShareErr(stageErr as Object));
          }
          if (stagedItem !== null) {
            slots[curIdx] = stagedItem;
          } else {
            failedCount += 1;
          }
          doneCount += 1;
          if (onProgress !== undefined) {
            onProgress({ phase: 'download', completed: doneCount, total: total });
          }
        }
      };

      const workerCount: number = Math.min(IMAGE_SHARE_DOWNLOAD_CONCURRENCY, total);
      const workers: Array<Promise<void>> = [];
      for (let w = 0; w < workerCount; w++) {
        workers.push(worker());
      }
      await Promise.all(workers);

      if (isCanceled !== undefined && isCanceled()) {
        return {
          ok: false,
          canceled: true,
          sharedCount: 0,
          failedCount: failedCount,
          totalCount: total,
          truncatedCount: plan.truncatedCount,
          message: ''
        };
      }

      const staged: StagedShareImage[] = [];
      const keepPaths: Set<string> = new Set<string>();
      for (let i = 0; i < slots.length; i++) {
        const s: StagedShareImage | null = slots[i];
        if (s !== null) {
          staged.push(s);
          keepPaths.add(s.filePath);
        }
      }

      ImageShareHelper.pruneShareImageCache(dir, keepPaths);

      if (staged.length === 0) {
        return {
          ok: false,
          sharedCount: 0,
          failedCount: total,
          totalCount: total,
          truncatedCount: plan.truncatedCount,
          message: buildShareImageResultMessage(0, total, total, false, plan.truncatedCount)
        };
      }

      if (AppStorage.get<boolean>(StorageKeys.APP_IN_BACKGROUND) === true) {
        return {
          ok: false,
          canceled: true,
          sharedCount: 0,
          failedCount: failedCount,
          totalCount: total,
          truncatedCount: plan.truncatedCount,
          message: '应用已切至后台，请返回前台重试'
        };
      }

      if (onProgress !== undefined) {
        onProgress({ phase: 'open', completed: staged.length, total: total });
      }

      const shown: boolean = await ImageShareHelper.showSharePanel(context, staged);
      if (!shown) {
        return {
          ok: false,
          sharedCount: 0,
          failedCount: failedCount,
          totalCount: total,
          truncatedCount: plan.truncatedCount,
          message: buildShareImageResultMessage(0, failedCount, total, true, plan.truncatedCount)
        };
      }

      return {
        ok: true,
        sharedCount: staged.length,
        failedCount: failedCount,
        totalCount: total,
        truncatedCount: plan.truncatedCount,
        message: buildShareImageResultMessage(staged.length, failedCount, total, false, plan.truncatedCount)
      };
    } catch (unexpectedErr) {
      DiagLog.record('SHARE', 'img batch unexpected err=' + formatShareErr(unexpectedErr as Object));
      return {
        ok: false,
        sharedCount: 0,
        failedCount: urls.length,
        totalCount: urls.length,
        truncatedCount: plan.truncatedCount,
        message: '拉起系统分享失败，请稍后重试'
      };
    } finally {
      ImageShareHelper.activeShareBusy = false;
    }
  }
}
