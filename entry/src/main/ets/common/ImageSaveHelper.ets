import { common } from '@kit.AbilityKit';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { BiliHttp, HttpBytesResult } from '../core/net/BiliHttp';
import { PrefsStore } from '../core/storage/PrefsStore';
import { DiagLog } from './DiagLog';
import { Format } from './Format';
import {
  buildBatchImageSaveSummary,
  buildBatchImageSaveSummaryForTarget,
  buildImageSaveFileName,
  buildImageSuffixChoices,
  buildSingleImageSaveSuccessMessage,
  chunkImageBatch,
  extractParentDirUri,
  extractReadableFolderName,
  IMAGE_BATCH_DOWNLOAD_CONCURRENCY,
  IMAGE_BATCH_MAX_PER_DIALOG,
  IMAGE_PICKER_BATCH_MAX,
  isImagePickerCancelError,
  isImageSavePermissionDeniedCode,
  isValidPhotoAssetUri,
  joinDirUri,
  normalizeBatchImageUrls,
  normalizeImageFileExt
} from './ImageSaveRules';
import { StorageKeys } from './StorageKeys';

export interface ImageSaveResult {
  ok: boolean;
  canceled?: boolean;
  authFailed?: boolean;
  message: string;
}

export interface ImageBatchSaveProgress {
  phase: 'download' | 'save';
  completed: number;
  total: number;
}

export interface ImageBatchSaveResult {
  ok: boolean;
  canceled: boolean;
  savedCount: number;
  failedCount: number;
  totalCount: number;
  message: string;
}

export interface DownloadedImage {
  data: ArrayBuffer;
  ext: string;
}

interface StagedTempImage {
  index: number;
  tempPath: string;
  ext: string;
}

interface BatchStageOutcome {
  staged: StagedTempImage[];
  tempPaths: string[];
  failedCount: number;
}

interface PickerSaveAttemptResult {
  uris: string[];
  canceled: boolean;
  errorMsg: string;
}

interface DownloadDirResolveResult {
  dirUri: string;
  canceled: boolean;
  errorMsg: string;
}

function extractImageSaveErrCode(err: Object): number {
  const rec: Record<string, Object> = err as Record<string, Object>;
  const raw: Object | undefined = rec['code'];
  if (typeof raw === 'number' && Number.isFinite(raw)) {
    return raw;
  }
  return 0;
}

function extractImageSaveErrMsg(err: Object): string {
  const rec: Record<string, Object> = err as Record<string, Object>;
  const raw: Object | undefined = rec['message'];
  if (typeof raw === 'string' && raw.trim() !== '') {
    return raw.trim();
  }
  return String(err);
}

/**
 * 远程图片原图下载与免受限权限写入系统相册工具：
 * - 优先去除 B 站 @720w.webp 等缩略图后缀拉取原图（保留高清原画与动态 GIF），失败自动回退展示链接；
 * - 通过文件头魔数 + Content-Type 校验真实图片格式，杜绝将 HTML/JSON 错误页误写入相册；
 * - 主路径配合鸿蒙原生安全控件 SaveButton 调用 photoAccessHelper.createAsset 直接落盘；
 * - 若安全控件异常鉴权失败，自动兜底 photoAccessHelper.showAssetsCreationDialog 弹窗授权保存。
 */
export class ImageSaveHelper {
  private static sniffMagicExt(buf: ArrayBuffer): string {
    const bytes: Uint8Array = new Uint8Array(buf);
    if (bytes.length < 4) {
      return '';
    }
    // JPEG: FF D8 FF
    if (bytes[0] === 0xFF && bytes[1] === 0xD8 && bytes[2] === 0xFF) {
      return 'jpg';
    }
    // PNG: 89 50 4E 47 0D 0A 1A 0A
    if (bytes.length >= 8 &&
      bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4E && bytes[3] === 0x47 &&
      bytes[4] === 0x0D && bytes[5] === 0x0A && bytes[6] === 0x1A && bytes[7] === 0x0A) {
      return 'png';
    }
    // GIF: GIF87a / GIF89a
    if (bytes.length >= 6 &&
      bytes[0] === 0x47 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x38 &&
      (bytes[4] === 0x37 || bytes[4] === 0x39) && bytes[5] === 0x61) {
      return 'gif';
    }
    // WebP: RIFF....WEBP
    if (bytes.length >= 12 &&
      bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x46 &&
      bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50) {
      return 'webp';
    }
    // BMP: BM
    if (bytes[0] === 0x42 && bytes[1] === 0x4D) {
      return 'bmp';
    }
    // ISOBMFF: ....ftyp<brand>
    if (bytes.length >= 12 &&
      bytes[4] === 0x66 && bytes[5] === 0x74 && bytes[6] === 0x79 && bytes[7] === 0x70) {
      const brand: string = String.fromCharCode(bytes[8], bytes[9], bytes[10], bytes[11]).toLowerCase();
      if (brand === 'avif' || brand === 'avis') {
        return 'avif';
      }
      if (brand === 'heic' || brand === 'heix' || brand === 'hevc' || brand === 'mif1' || brand === 'msf1') {
        return 'heic';
      }
    }
    return '';
  }

  private static extFromContentType(ctRaw: string): string {
    const ct: string = ctRaw.toLowerCase();
    if (ct.indexOf('image/jpeg') >= 0 || ct.indexOf('image/jpg') >= 0) {
      return 'jpg';
    }
    if (ct.indexOf('image/png') >= 0) {
      return 'png';
    }
    if (ct.indexOf('image/gif') >= 0) {
      return 'gif';
    }
    if (ct.indexOf('image/webp') >= 0) {
      return 'webp';
    }
    if (ct.indexOf('image/heic') >= 0 || ct.indexOf('image/heif') >= 0) {
      return 'heic';
    }
    if (ct.indexOf('image/avif') >= 0) {
      return 'avif';
    }
    if (ct.indexOf('image/bmp') >= 0) {
      return 'bmp';
    }
    return '';
  }

  private static async fetchOne(url: string): Promise<DownloadedImage | null> {
    if (url === '') {
      return null;
    }
    const headers: Record<string, string> = {
      '__guest__': '1',
      'accept': 'image/webp,image/png,image/jpeg,image/gif,image/*,*/*;q=0.8'
    };
    const res: HttpBytesResult = await BiliHttp.getBytes(url, headers);
    if (!res.ok || res.data === null || res.data.byteLength <= 0) {
      DiagLog.record('NET', 'IMG_SAVE fetch fail ' + DiagLog.cleanUrl(url) + ' http=' + String(res.statusCode));
      return null;
    }
    const ct: string = res.headers['content-type'] ?? '';
    const ctLower: string = ct.toLowerCase();
    if (ctLower.indexOf('text/') >= 0 || ctLower.indexOf('application/json') >= 0) {
      return null;
    }
    let ext: string = ImageSaveHelper.sniffMagicExt(res.data);
    if (ext === '') {
      ext = ImageSaveHelper.extFromContentType(ct);
    }
    if (ext === '') {
      return null;
    }
    return { data: res.data, ext: ext };
  }

  static detectMagicExt(buf: ArrayBuffer): string {
    return ImageSaveHelper.sniffMagicExt(buf);
  }

  static async downloadOriginalImage(rawUrl: string): Promise<DownloadedImage | null> {
    return await ImageSaveHelper.downloadImage(rawUrl);
  }

  static async transcodeImageToJpeg(srcBuf: ArrayBuffer): Promise<ArrayBuffer | null> {
    return await ImageSaveHelper.transcodeToJpeg(srcBuf);
  }

  private static async downloadImage(rawUrl: string): Promise<DownloadedImage | null> {
    const origUrl: string = Format.origImgUrl(rawUrl);
    const displayUrl: string = Format.imgUrl(rawUrl, 0);
    if (origUrl !== '') {
      const origRes: DownloadedImage | null = await ImageSaveHelper.fetchOne(origUrl);
      if (origRes !== null) {
        return origRes;
      }
    }
    if (displayUrl !== '' && displayUrl !== origUrl) {
      return await ImageSaveHelper.fetchOne(displayUrl);
    }
    return null;
  }

  private static async transcodeToJpeg(srcBuf: ArrayBuffer): Promise<ArrayBuffer | null> {
    let imgSrc: image.ImageSource | null = null;
    let packer: image.ImagePacker | null = null;
    try {
      imgSrc = image.createImageSource(srcBuf);
      packer = image.createImagePacker();
      const opts: image.PackingOption = {
        format: 'image/jpeg',
        quality: 96
      };
      const packed: ArrayBuffer = await packer.packToData(imgSrc, opts);
      return packed.byteLength > 0 ? packed : null;
    } catch (_e) {
      return null;
    } finally {
      if (packer !== null) {
        try {
          await packer.release();
        } catch (_e) {
        }
      }
      if (imgSrc !== null) {
        try {
          await imgSrc.release();
        } catch (_e) {
        }
      }
    }
  }

  private static async preparePayload(
    dl: DownloadedImage,
    ensureStandardExt: boolean = false
  ): Promise<DownloadedImage> {
    const needTranscode: boolean = dl.ext === 'avif' ||
      (ensureStandardExt &&
        dl.ext !== 'jpg' && dl.ext !== 'png' && dl.ext !== 'gif' && dl.ext !== 'webp');
    if (needTranscode) {
      const jpgBuf: ArrayBuffer | null = await ImageSaveHelper.transcodeToJpeg(dl.data);
      if (jpgBuf !== null) {
        return { data: jpgBuf, ext: 'jpg' };
      }
    }
    return dl;
  }

  private static async writeBufferToTempPath(tempPath: string, data: ArrayBuffer): Promise<boolean> {
    let tmpFile: fileIo.File | null = null;
    try {
      tmpFile = await fileIo.open(
        tempPath,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC
      );
      await fileIo.write(tmpFile.fd, data);
      return true;
    } catch (writeErr) {
      DiagLog.record('APP', 'IMG_SAVE temp write err=' + String(writeErr));
      return false;
    } finally {
      if (tmpFile !== null) {
        try {
          await fileIo.close(tmpFile.fd);
        } catch (_ce) {
        }
      }
    }
  }

  private static async copyLocalFileToUri(localPath: string, targetUri: string): Promise<boolean> {
    let srcFile: fileIo.File | null = null;
    let destFile: fileIo.File | null = null;
    try {
      srcFile = await fileIo.open(localPath, fileIo.OpenMode.READ_ONLY);
      destFile = await fileIo.open(targetUri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE);
      await fileIo.copyFile(srcFile.fd, destFile.fd);
      return true;
    } catch (copyErr) {
      DiagLog.record('APP', 'IMG_SAVE copy err=' + String(copyErr));
      return false;
    } finally {
      if (srcFile !== null) {
        try {
          await fileIo.close(srcFile.fd);
        } catch (_ce) {
        }
      }
      if (destFile !== null) {
        try {
          await fileIo.close(destFile.fd);
        } catch (_ce) {
        }
      }
    }
  }

  private static cleanupTempPaths(paths: string[]): void {
    for (let i = 0; i < paths.length; i++) {
      const p: string = paths[i];
      if (p === '') {
        continue;
      }
      try {
        fileIo.unlinkSync(p);
      } catch (_e) {
      }
    }
  }

  private static async transcodeTempFileToJpeg(
    context: common.UIAbilityContext,
    srcPath: string,
    batchId: string,
    idx: number
  ): Promise<string> {
    let imgSrc: image.ImageSource | null = null;
    let packer: image.ImagePacker | null = null;
    try {
      imgSrc = image.createImageSource(srcPath);
      packer = image.createImagePacker();
      const packed: ArrayBuffer = await packer.packToData(imgSrc, {
        format: 'image/jpeg',
        quality: 96
      });
      if (packed.byteLength <= 0) {
        return '';
      }
      const jpgPath: string = context.cacheDir + '/bili_batch_' + batchId + '_' + String(idx) + '_fb.jpg';
      const ok: boolean = await ImageSaveHelper.writeBufferToTempPath(jpgPath, packed);
      return ok ? jpgPath : '';
    } catch (_e) {
      return '';
    } finally {
      if (packer !== null) {
        try {
          await packer.release();
        } catch (_re) {
        }
      }
      if (imgSrc !== null) {
        try {
          await imgSrc.release();
        } catch (_re) {
        }
      }
    }
  }

  /**
   * 限流并发拉取全部原图并立即落盘至沙箱临时文件（峰值仅保留少量缓冲，按原动态顺序排列）。
   */
  private static async stageBatchImagesToTemp(
    context: common.UIAbilityContext,
    urls: string[],
    batchId: string,
    onProgress?: (p: ImageBatchSaveProgress) => void
  ): Promise<BatchStageOutcome> {
    const total: number = urls.length;
    const slots: Array<StagedTempImage | null> = [];
    for (let i = 0; i < total; i++) {
      slots.push(null);
    }
    const tempPaths: string[] = [];
    let nextIdx: number = 0;
    let doneCount: number = 0;
    let failedCount: number = 0;

    if (onProgress !== undefined) {
      onProgress({ phase: 'download', completed: 0, total: total });
    }

    const worker = async (): Promise<void> => {
      while (true) {
        const curIdx: number = nextIdx;
        if (curIdx >= total) {
          return;
        }
        nextIdx += 1;
        let ok: boolean = false;
        try {
          const dl: DownloadedImage | null = await ImageSaveHelper.downloadImage(urls[curIdx]);
          if (dl !== null) {
            const payload: DownloadedImage = await ImageSaveHelper.preparePayload(dl, true);
            const tempPath: string =
              context.cacheDir + '/bili_batch_' + batchId + '_' + String(curIdx) + '.' + payload.ext;
            const wrote: boolean = await ImageSaveHelper.writeBufferToTempPath(tempPath, payload.data);
            if (wrote) {
              tempPaths.push(tempPath);
              slots[curIdx] = { index: curIdx, tempPath: tempPath, ext: payload.ext };
              ok = true;
            }
          }
        } catch (err) {
          DiagLog.record('APP', 'IMG_SAVE batch dl err idx=' + String(curIdx) + ' err=' + String(err));
        }
        if (!ok) {
          failedCount += 1;
        }
        doneCount += 1;
        if (onProgress !== undefined) {
          onProgress({ phase: 'download', completed: doneCount, total: total });
        }
      }
    };

    const workerCount: number = Math.min(IMAGE_BATCH_DOWNLOAD_CONCURRENCY, total);
    const workers: Array<Promise<void>> = [];
    for (let w = 0; w < workerCount; w++) {
      workers.push(worker());
    }
    await Promise.all(workers);

    const staged: StagedTempImage[] = [];
    for (let i = 0; i < slots.length; i++) {
      const slot: StagedTempImage | null = slots[i];
      if (slot !== null) {
        staged.push(slot);
      }
    }
    return {
      staged: staged,
      tempPaths: tempPaths,
      failedCount: failedCount
    };
  }

  private static async commitStagedWithCreationDialog(
    context: common.UIAbilityContext,
    staged: StagedTempImage[],
    totalCount: number,
    initialSavedCount: number,
    initialFailedCount: number,
    onProgress?: (p: ImageBatchSaveProgress) => void
  ): Promise<ImageBatchSaveResult> {
    let savedCount: number = initialSavedCount;
    let failedCount: number = initialFailedCount;
    let canceled: boolean = false;

    if (AppStorage.get<boolean>(StorageKeys.APP_IN_BACKGROUND) === true) {
      return {
        ok: savedCount > 0,
        canceled: false,
        savedCount: savedCount,
        failedCount: failedCount + staged.length,
        totalCount: totalCount,
        message: savedCount > 0
          ? buildBatchImageSaveSummary(savedCount, failedCount + staged.length, totalCount, false)
          : '应用已切至后台，请返回前台重试'
      };
    }

    if (onProgress !== undefined) {
      onProgress({ phase: 'save', completed: savedCount, total: totalCount });
    }

    const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(context);
    const chunks: StagedTempImage[][] = chunkImageBatch(staged, IMAGE_BATCH_MAX_PER_DIALOG);

    for (let cIdx = 0; cIdx < chunks.length; cIdx++) {
      const chunk: StagedTempImage[] = chunks[cIdx];
      const srcUris: Array<string> = [];
      const configs: Array<photoAccessHelper.PhotoCreationConfig> = [];
      for (let i = 0; i < chunk.length; i++) {
        srcUris.push(fileUri.getUriFromPath(chunk[i].tempPath));
        configs.push({
          fileNameExtension: chunk[i].ext,
          photoType: photoAccessHelper.PhotoType.IMAGE,
          subtype: photoAccessHelper.PhotoSubtype.DEFAULT
        });
      }

      let desUris: Array<string> = [];
      try {
        desUris = await helper.showAssetsCreationDialog(srcUris, configs);
      } catch (dialogErr) {
        DiagLog.record('APP', 'IMG_SAVE batch dialog err=' + String(dialogErr));
        failedCount += chunk.length;
        continue;
      }

      if (!Array.isArray(desUris) || desUris.length === 0) {
        canceled = true;
        break;
      }

      for (let i = 0; i < chunk.length; i++) {
        const destUri: string = i < desUris.length ? desUris[i] : '';
        if (!isValidPhotoAssetUri(destUri)) {
          failedCount += 1;
          DiagLog.record('APP', 'IMG_SAVE batch invalid destUri=' + destUri);
          continue;
        }
        const copied: boolean = await ImageSaveHelper.copyLocalFileToUri(chunk[i].tempPath, destUri);
        if (copied) {
          savedCount += 1;
        } else {
          failedCount += 1;
        }
        if (onProgress !== undefined) {
          onProgress({ phase: 'save', completed: savedCount, total: totalCount });
        }
      }
    }

    const ok: boolean = savedCount > 0;
    return {
      ok: ok,
      canceled: !ok && canceled,
      savedCount: savedCount,
      failedCount: failedCount,
      totalCount: totalCount,
      message: buildBatchImageSaveSummary(savedCount, failedCount, totalCount, !ok && canceled)
    };
  }

  private static async writeBufferToUri(targetUri: string, data: ArrayBuffer): Promise<boolean> {
    let file: fileIo.File | null = null;
    try {
      file = await fileIo.open(targetUri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE);
      await fileIo.write(file.fd, data);
      return true;
    } catch (writeErr) {
      DiagLog.record('APP', 'IMG_SAVE write err=' + String(writeErr));
      return false;
    } finally {
      if (file !== null) {
        try {
          await fileIo.close(file.fd);
        } catch (_ce) {
        }
      }
    }
  }

  /**
   * 配合 SaveButton 临时授权直接保存远程图片至系统相册（无需 WRITE_IMAGEVIDEO 受限权限）。
   */
  static async saveAfterSecurityClick(
    context: common.UIAbilityContext,
    rawUrl: string
  ): Promise<ImageSaveResult> {
    if (rawUrl.trim() === '') {
      return { ok: false, message: '图片地址无效' };
    }
    const dl: DownloadedImage | null = await ImageSaveHelper.downloadImage(rawUrl);
    if (dl === null) {
      return { ok: false, message: '图片下载失败，请检查网络后重试' };
    }
    let payload: DownloadedImage = await ImageSaveHelper.preparePayload(dl);
    const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(context);
    let assetUri: string = '';
    try {
      assetUri = await helper.createAsset(photoAccessHelper.PhotoType.IMAGE, payload.ext);
    } catch (firstErr) {
      const firstCode: number = extractImageSaveErrCode(firstErr as Object);
      if (isImageSavePermissionDeniedCode(firstCode)) {
        DiagLog.record('APP', 'IMG_SAVE createAsset perm denied code=' + String(firstCode));
        return { ok: false, authFailed: true, message: '相册临时授权已过期' };
      }
      if (payload.ext !== 'jpg') {
        const jpgBuf: ArrayBuffer | null = await ImageSaveHelper.transcodeToJpeg(payload.data);
        if (jpgBuf !== null) {
          payload = { data: jpgBuf, ext: 'jpg' };
          try {
            assetUri = await helper.createAsset(photoAccessHelper.PhotoType.IMAGE, 'jpg');
          } catch (secondErr) {
            const secondCode: number = extractImageSaveErrCode(secondErr as Object);
            DiagLog.record('APP', 'IMG_SAVE createAsset jpg err=' + String(secondErr));
            return {
              ok: false,
              authFailed: isImageSavePermissionDeniedCode(secondCode),
              message: '写入相册失败，请稍后重试'
            };
          }
        } else {
          DiagLog.record('APP', 'IMG_SAVE createAsset err=' + String(firstErr));
          return { ok: false, message: '图片格式不支持保存' };
        }
      } else {
        DiagLog.record('APP', 'IMG_SAVE createAsset err=' + String(firstErr));
        return { ok: false, message: '写入相册失败，请稍后重试' };
      }
    }

    if (assetUri === '') {
      return { ok: false, message: '创建相册文件失败' };
    }
    const wrote: boolean = await ImageSaveHelper.writeBufferToUri(assetUri, payload.data);
    if (wrote) {
      return { ok: true, message: '已保存至系统相册' };
    }
    return { ok: false, message: '保存图片失败，请重试' };
  }

  /**
   * 兜底方案：通过系统相册授权弹窗（showAssetsCreationDialog）保存图片至相册（同样无需受限权限）。
   */
  static async saveWithCreationDialog(
    context: common.UIAbilityContext,
    rawUrl: string
  ): Promise<ImageSaveResult> {
    if (rawUrl.trim() === '') {
      return { ok: false, message: '图片地址无效' };
    }
    const dl: DownloadedImage | null = await ImageSaveHelper.downloadImage(rawUrl);
    if (dl === null) {
      return { ok: false, message: '图片下载失败，请检查网络后重试' };
    }
    let payload: DownloadedImage = await ImageSaveHelper.preparePayload(dl);
    if (payload.ext !== 'jpg' && payload.ext !== 'png' && payload.ext !== 'gif' && payload.ext !== 'webp') {
      const jpgBuf: ArrayBuffer | null = await ImageSaveHelper.transcodeToJpeg(payload.data);
      if (jpgBuf !== null) {
        payload = { data: jpgBuf, ext: 'jpg' };
      }
    }

    const tempPath: string = context.cacheDir + '/bili_save_' + String(Date.now()) + '.' + payload.ext;
    let srcFile: fileIo.File | null = null;
    let destFile: fileIo.File | null = null;
    try {
      const tmpFile: fileIo.File = await fileIo.open(
        tempPath,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC
      );
      try {
        await fileIo.write(tmpFile.fd, payload.data);
      } finally {
        try {
          await fileIo.close(tmpFile.fd);
        } catch (_ce) {
        }
      }

      const srcUri: string = fileUri.getUriFromPath(tempPath);
      const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(context);
      const configs: Array<photoAccessHelper.PhotoCreationConfig> = [
        {
          fileNameExtension: payload.ext,
          photoType: photoAccessHelper.PhotoType.IMAGE,
          subtype: photoAccessHelper.PhotoSubtype.DEFAULT
        }
      ];
      const desUris: Array<string> = await helper.showAssetsCreationDialog([srcUri], configs);
      if (desUris.length === 0 || desUris[0] === '') {
        return { ok: false, canceled: true, message: '已取消保存' };
      }
      srcFile = await fileIo.open(tempPath, fileIo.OpenMode.READ_ONLY);
      destFile = await fileIo.open(desUris[0], fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE);
      await fileIo.copyFile(srcFile.fd, destFile.fd);
      return { ok: true, message: '已保存至系统相册' };
    } catch (e) {
      DiagLog.record('APP', 'IMG_SAVE dialog err=' + String(e));
      return { ok: false, message: '保存图片失败，请重试' };
    } finally {
      if (srcFile !== null) {
        try {
          await fileIo.close(srcFile.fd);
        } catch (_e) {
        }
      }
      if (destFile !== null) {
        try {
          await fileIo.close(destFile.fd);
        } catch (_e) {
        }
      }
      try {
        fileIo.unlinkSync(tempPath);
      } catch (_e) {
      }
    }
  }

  /**
   * 批量保存多张原图至系统相册（通过一次 showAssetsCreationDialog 系统弹窗授权，无需受限权限）：
   * - 适用于长按「保存图片」按钮等无安全控件点击授权的直达场景，单次弹窗最多授权 100 张并按原序落盘。
   */
  static async saveBatchWithCreationDialog(
    context: common.UIAbilityContext,
    rawUrls: string[],
    onProgress?: (p: ImageBatchSaveProgress) => void
  ): Promise<ImageBatchSaveResult> {
    const urls: string[] = normalizeBatchImageUrls(rawUrls);
    if (urls.length === 0) {
      return {
        ok: false,
        canceled: false,
        savedCount: 0,
        failedCount: 0,
        totalCount: 0,
        message: '图片地址无效'
      };
    }
    const batchId: string = String(Date.now());
    let tempPaths: string[] = [];
    try {
      const outcome: BatchStageOutcome = await ImageSaveHelper.stageBatchImagesToTemp(
        context,
        urls,
        batchId,
        onProgress
      );
      tempPaths = outcome.tempPaths;
      if (outcome.staged.length === 0) {
        return {
          ok: false,
          canceled: false,
          savedCount: 0,
          failedCount: urls.length,
          totalCount: urls.length,
          message: '图片下载失败，请检查网络后重试'
        };
      }
      return await ImageSaveHelper.commitStagedWithCreationDialog(
        context,
        outcome.staged,
        urls.length,
        0,
        outcome.failedCount,
        onProgress
      );
    } catch (e) {
      DiagLog.record('APP', 'IMG_SAVE batch dialog unexpected err=' + String(e));
      return {
        ok: false,
        canceled: false,
        savedCount: 0,
        failedCount: urls.length,
        totalCount: urls.length,
        message: '保存原图失败，请稍后重试'
      };
    } finally {
      ImageSaveHelper.cleanupTempPaths(tempPaths);
    }
  }

  /**
   * 配合 SaveButton（SAVE_ALL）1 分钟临时授权批量保存全部原图（首次授权后免弹窗）：
   * - 先限流并发拉取全部原图至沙箱临时文件，再按原顺序逐张 createAsset 写入相册；
   * - 若因弱网下载耗时超出 60s 导致后续 createAsset 返回 201/13900012，无缝将剩余图片交给一次 showAssetsCreationDialog 兜底完成。
   */
  static async saveBatchAfterSecurityClick(
    context: common.UIAbilityContext,
    rawUrls: string[],
    onProgress?: (p: ImageBatchSaveProgress) => void
  ): Promise<ImageBatchSaveResult> {
    const urls: string[] = normalizeBatchImageUrls(rawUrls);
    if (urls.length === 0) {
      return {
        ok: false,
        canceled: false,
        savedCount: 0,
        failedCount: 0,
        totalCount: 0,
        message: '图片地址无效'
      };
    }
    const batchId: string = String(Date.now());
    let tempPaths: string[] = [];
    try {
      const outcome: BatchStageOutcome = await ImageSaveHelper.stageBatchImagesToTemp(
        context,
        urls,
        batchId,
        onProgress
      );
      tempPaths = outcome.tempPaths;
      if (outcome.staged.length === 0) {
        return {
          ok: false,
          canceled: false,
          savedCount: 0,
          failedCount: urls.length,
          totalCount: urls.length,
          message: '图片下载失败，请检查网络后重试'
        };
      }

      const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(context);
      let savedCount: number = 0;
      let failedCount: number = outcome.failedCount;
      if (onProgress !== undefined) {
        onProgress({ phase: 'save', completed: 0, total: urls.length });
      }

      for (let i = 0; i < outcome.staged.length; i++) {
        const item: StagedTempImage = outcome.staged[i];
        let srcPath: string = item.tempPath;
        let assetUri: string = '';
        let authExpired: boolean = false;
        try {
          assetUri = await helper.createAsset(photoAccessHelper.PhotoType.IMAGE, item.ext);
        } catch (firstErr) {
          const firstCode: number = extractImageSaveErrCode(firstErr as Object);
          if (isImageSavePermissionDeniedCode(firstCode)) {
            authExpired = true;
          } else if (item.ext !== 'jpg') {
            const jpgPath: string = await ImageSaveHelper.transcodeTempFileToJpeg(
              context,
              item.tempPath,
              batchId,
              item.index
            );
            if (jpgPath !== '') {
              tempPaths.push(jpgPath);
              srcPath = jpgPath;
              try {
                assetUri = await helper.createAsset(photoAccessHelper.PhotoType.IMAGE, 'jpg');
              } catch (secondErr) {
                const secondCode: number = extractImageSaveErrCode(secondErr as Object);
                if (isImageSavePermissionDeniedCode(secondCode)) {
                  authExpired = true;
                } else {
                  DiagLog.record('APP', 'IMG_SAVE batch createAsset jpg err=' + String(secondErr));
                }
              }
            }
          } else {
            DiagLog.record('APP', 'IMG_SAVE batch createAsset err=' + String(firstErr));
          }
        }

        if (authExpired) {
          DiagLog.record('APP', 'IMG_SAVE batch createAsset auth fallback at idx=' + String(i));
          return await ImageSaveHelper.commitStagedWithCreationDialog(
            context,
            outcome.staged.slice(i),
            urls.length,
            savedCount,
            failedCount,
            onProgress
          );
        }

        if (!isValidPhotoAssetUri(assetUri)) {
          failedCount += 1;
          continue;
        }
        const copied: boolean = await ImageSaveHelper.copyLocalFileToUri(srcPath, assetUri);
        if (copied) {
          savedCount += 1;
        } else {
          failedCount += 1;
        }
        if (onProgress !== undefined) {
          onProgress({ phase: 'save', completed: savedCount, total: urls.length });
        }
      }

      const ok: boolean = savedCount > 0;
      return {
        ok: ok,
        canceled: false,
        savedCount: savedCount,
        failedCount: failedCount,
        totalCount: urls.length,
        message: buildBatchImageSaveSummary(savedCount, failedCount, urls.length, false)
      };
    } catch (e) {
      DiagLog.record('APP', 'IMG_SAVE batch sec unexpected err=' + String(e));
      return {
        ok: false,
        canceled: false,
        savedCount: 0,
        failedCount: urls.length,
        totalCount: urls.length,
        message: '保存原图失败，请稍后重试'
      };
    } finally {
      ImageSaveHelper.cleanupTempPaths(tempPaths);
    }
  }

  private static async writeBufferToDocUri(targetUri: string, data: ArrayBuffer): Promise<boolean> {
    let file: fileIo.File | null = null;
    try {
      try {
        file = await fileIo.open(targetUri, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      } catch (_openFirstErr) {
        file = await fileIo.open(targetUri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      }
      await fileIo.write(file.fd, data);
      return true;
    } catch (writeErr) {
      DiagLog.record('APP', 'IMG_SAVE doc write err=' + String(writeErr));
      return false;
    } finally {
      if (file !== null) {
        try {
          await fileIo.close(file.fd);
        } catch (_ce) {
        }
      }
    }
  }

  private static async copyLocalFileToDocUri(localPath: string, targetUri: string): Promise<boolean> {
    let srcFile: fileIo.File | null = null;
    let destFile: fileIo.File | null = null;
    try {
      srcFile = await fileIo.open(localPath, fileIo.OpenMode.READ_ONLY);
      try {
        destFile = await fileIo.open(targetUri, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      } catch (_openFirstErr) {
        destFile = await fileIo.open(targetUri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
      }
      await fileIo.copyFile(srcFile.fd, destFile.fd);
      return true;
    } catch (copyErr) {
      DiagLog.record('APP', 'IMG_SAVE doc copy err=' + String(copyErr));
      return false;
    } finally {
      if (srcFile !== null) {
        try {
          await fileIo.close(srcFile.fd);
        } catch (_ce1) {
        }
      }
      if (destFile !== null) {
        try {
          await fileIo.close(destFile.fd);
        } catch (_ce2) {
        }
      }
    }
  }

  /**
   * 拉起系统 DocumentViewPicker 让用户自选保存目录与文件名（零受限权限）：
   * - 若已记住上次目录（defaultFilePathUri）但该目录已被删除导致异常，自动清空记忆目录并重试一次；
   * - 成功返回后记住本次父目录 URI 供下次自动定位。
   */
  private static async pickSaveUris(
    context: common.UIAbilityContext,
    fileNames: string[],
    singleExt: string
  ): Promise<PickerSaveAttemptResult> {
    if (AppStorage.get<boolean>(StorageKeys.APP_IN_BACKGROUND) === true) {
      return { uris: [], canceled: true, errorMsg: '应用已切至后台，请返回前台重试' };
    }
    const lastDirUri: string = PrefsStore.loadLastImageSaveDirUri();
    const invokeOnce = async (useDefaultDir: boolean): Promise<Array<string>> => {
      const saveOpts: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      saveOpts.newFileNames = fileNames;
      if (fileNames.length === 1 && singleExt !== '') {
        saveOpts.fileSuffixChoices = buildImageSuffixChoices(singleExt);
      }
      if (useDefaultDir && lastDirUri !== '') {
        saveOpts.defaultFilePathUri = lastDirUri;
      }
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      return await docPicker.save(saveOpts);
    };

    let uris: Array<string> = [];
    try {
      uris = await invokeOnce(lastDirUri !== '');
    } catch (firstErr) {
      const firstMsg: string = extractImageSaveErrMsg(firstErr as Object);
      if (isImagePickerCancelError(firstMsg)) {
        return { uris: [], canceled: true, errorMsg: '' };
      }
      if (lastDirUri !== '') {
        DiagLog.record('APP', 'IMG_SAVE picker retry without defaultDir err=' + firstMsg);
        PrefsStore.saveLastImageSaveDirUri('');
        try {
          uris = await invokeOnce(false);
        } catch (secondErr) {
          const secondMsg: string = extractImageSaveErrMsg(secondErr as Object);
          if (isImagePickerCancelError(secondMsg)) {
            return { uris: [], canceled: true, errorMsg: '' };
          }
          DiagLog.record('APP', 'IMG_SAVE picker fail err=' + secondMsg);
          return { uris: [], canceled: false, errorMsg: '打开系统文件选择器失败，请重试' };
        }
      } else {
        DiagLog.record('APP', 'IMG_SAVE picker fail err=' + firstMsg);
        return { uris: [], canceled: false, errorMsg: '打开系统文件选择器失败，请重试' };
      }
    }

    const cleanUris: string[] = [];
    if (Array.isArray(uris)) {
      for (let i = 0; i < uris.length; i++) {
        const u: string = typeof uris[i] === 'string' ? uris[i].trim() : '';
        if (u !== '') {
          cleanUris.push(u);
        }
      }
    }
    if (cleanUris.length === 0) {
      return { uris: [], canceled: true, errorMsg: '' };
    }
    const nextParent: string = extractParentDirUri(cleanUris[0]);
    if (nextParent !== '') {
      PrefsStore.saveLastImageSaveDirUri(nextParent);
    }
    return { uris: cleanUris, canceled: false, errorMsg: '' };
  }

  /**
   * 获取或授权鸿蒙零权限持久化下载目录（Download/<实际包名>/）：
   * - 首次调用经 DocumentPickerMode.DOWNLOAD 授权并持久化记录目录 URI；
   * - 后续调用直接复用该持久化目录免弹窗写入，仅在权限丢失或目录被删除时自动重新授权一次。
   */
  private static async resolveDownloadDirUri(
    context: common.UIAbilityContext,
    forceReauth: boolean
  ): Promise<DownloadDirResolveResult> {
    if (!forceReauth) {
      const cached: string = PrefsStore.loadImageDownloadDirUri();
      if (cached !== '') {
        return { dirUri: cached, canceled: false, errorMsg: '' };
      }
    }
    if (AppStorage.get<boolean>(StorageKeys.APP_IN_BACKGROUND) === true) {
      return { dirUri: '', canceled: true, errorMsg: '应用已切至后台，请返回前台重试' };
    }
    try {
      const saveOpts: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      saveOpts.pickerMode = picker.DocumentPickerMode.DOWNLOAD;
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      const uris: Array<string> = await docPicker.save(saveOpts);
      if (!Array.isArray(uris) || uris.length === 0 || uris[0].trim() === '') {
        return { dirUri: '', canceled: true, errorMsg: '' };
      }
      const dirUri: string = uris[0].trim();
      PrefsStore.saveImageDownloadDirUri(dirUri);
      return { dirUri: dirUri, canceled: false, errorMsg: '' };
    } catch (err) {
      const msg: string = extractImageSaveErrMsg(err as Object);
      if (isImagePickerCancelError(msg)) {
        return { dirUri: '', canceled: true, errorMsg: '' };
      }
      DiagLog.record('APP', 'IMG_SAVE download dir auth fail err=' + msg);
      return { dirUri: '', canceled: false, errorMsg: '授权下载目录失败，请重试' };
    }
  }

  private static resolveUniqueDownloadFilePath(dirUri: string, fileName: string): string {
    const dotIdx: number = fileName.lastIndexOf('.');
    const base: string = dotIdx > 0 ? fileName.substring(0, dotIdx) : fileName;
    const suffix: string = dotIdx > 0 ? fileName.substring(dotIdx) : '';
    for (let attempt = 0; attempt < 100; attempt++) {
      const candidateName: string = attempt === 0 ? fileName : (base + '_' + String(attempt) + suffix);
      const fullUri: string = joinDirUri(dirUri, candidateName);
      if (fullUri === '') {
        return '';
      }
      let targetPath: string = '';
      try {
        targetPath = new fileUri.FileUri(fullUri).path;
      } catch (_ue) {
        return '';
      }
      let exists: boolean = false;
      try {
        exists = fileIo.accessSync(targetPath);
      } catch (_ae) {
        exists = false;
      }
      if (!exists) {
        return targetPath;
      }
    }
    const fallbackUri: string = joinDirUri(dirUri, base + '_' + String(Date.now()) + suffix);
    if (fallbackUri === '') {
      return '';
    }
    try {
      return new fileUri.FileUri(fallbackUri).path;
    } catch (_fe) {
      return '';
    }
  }

  private static async writeBufferToLocalPath(targetPath: string, data: ArrayBuffer): Promise<boolean> {
    if (targetPath === '') {
      return false;
    }
    let file: fileIo.File | null = null;
    try {
      file = await fileIo.open(
        targetPath,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC
      );
      await fileIo.write(file.fd, data);
      return true;
    } catch (err) {
      DiagLog.record('APP', 'IMG_SAVE download dir write err=' + String(err));
      return false;
    } finally {
      if (file !== null) {
        try {
          await fileIo.close(file.fd);
        } catch (_ce) {
        }
      }
    }
  }

  private static async copyLocalFileToLocalPath(srcPath: string, dstPath: string): Promise<boolean> {
    if (srcPath === '' || dstPath === '') {
      return false;
    }
    let srcFile: fileIo.File | null = null;
    let dstFile: fileIo.File | null = null;
    try {
      srcFile = await fileIo.open(srcPath, fileIo.OpenMode.READ_ONLY);
      dstFile = await fileIo.open(
        dstPath,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC
      );
      await fileIo.copyFile(srcFile.fd, dstFile.fd);
      return true;
    } catch (err) {
      DiagLog.record('APP', 'IMG_SAVE download dir copy err=' + String(err));
      return false;
    } finally {
      if (srcFile !== null) {
        try {
          await fileIo.close(srcFile.fd);
        } catch (_ce1) {
        }
      }
      if (dstFile !== null) {
        try {
          await fileIo.close(dstFile.fd);
        } catch (_ce2) {
        }
      }
    }
  }

  /**
   * 将内存图片字节通过系统 DocumentViewPicker 保存至用户自选目录（供大图与无弹幕视频截图共用）。
   */
  static async saveBufferToDocumentPicker(
    context: common.UIAbilityContext,
    data: ArrayBuffer,
    rawExt: string,
    suggestedFileName?: string
  ): Promise<ImageSaveResult> {
    if (data.byteLength <= 0) {
      return { ok: false, message: '图片数据为空，请重试' };
    }
    const ext: string = normalizeImageFileExt(rawExt);
    const fileName: string = (suggestedFileName !== undefined && suggestedFileName.trim() !== '')
      ? suggestedFileName.trim()
      : buildImageSaveFileName(ext, Date.now());
    const pickRes: PickerSaveAttemptResult = await ImageSaveHelper.pickSaveUris(context, [fileName], ext);
    if (pickRes.canceled) {
      return {
        ok: false,
        canceled: true,
        message: pickRes.errorMsg !== '' ? pickRes.errorMsg : '已取消保存'
      };
    }
    if (pickRes.uris.length === 0) {
      return {
        ok: false,
        message: pickRes.errorMsg !== '' ? pickRes.errorMsg : '打开系统文件选择器失败，请重试'
      };
    }
    const targetUri: string = pickRes.uris[0];
    const wrote: boolean = await ImageSaveHelper.writeBufferToDocUri(targetUri, data);
    if (wrote) {
      const folderName: string = extractReadableFolderName(targetUri, true);
      return {
        ok: true,
        message: buildSingleImageSaveSuccessMessage('所选文件夹', folderName)
      };
    }
    return { ok: false, message: '写入所选文件夹失败，请重试' };
  }

  /**
   * 将内存图片字节直接写入鸿蒙零权限持久化下载目录 Download/<包名>/（首次授权后免重复弹窗）。
   */
  static async saveBufferToDownloadDir(
    context: common.UIAbilityContext,
    data: ArrayBuffer,
    rawExt: string,
    suggestedFileName?: string
  ): Promise<ImageSaveResult> {
    if (data.byteLength <= 0) {
      return { ok: false, message: '图片数据为空，请重试' };
    }
    const ext: string = normalizeImageFileExt(rawExt);
    const fileName: string = (suggestedFileName !== undefined && suggestedFileName.trim() !== '')
      ? suggestedFileName.trim()
      : buildImageSaveFileName(ext, Date.now());

    const hadCachedDir: boolean = PrefsStore.loadImageDownloadDirUri() !== '';
    let resolved: DownloadDirResolveResult = await ImageSaveHelper.resolveDownloadDirUri(context, false);
    if (resolved.canceled) {
      return {
        ok: false,
        canceled: true,
        message: resolved.errorMsg !== '' ? resolved.errorMsg : '已取消保存'
      };
    }
    if (resolved.dirUri === '') {
      return { ok: false, message: resolved.errorMsg !== '' ? resolved.errorMsg : '授权下载目录失败，请重试' };
    }

    let dstPath: string = ImageSaveHelper.resolveUniqueDownloadFilePath(resolved.dirUri, fileName);
    let wrote: boolean = await ImageSaveHelper.writeBufferToLocalPath(dstPath, data);
    if (!wrote && hadCachedDir) {
      PrefsStore.saveImageDownloadDirUri('');
      resolved = await ImageSaveHelper.resolveDownloadDirUri(context, true);
      if (resolved.canceled) {
        return {
          ok: false,
          canceled: true,
          message: resolved.errorMsg !== '' ? resolved.errorMsg : '已取消保存'
        };
      }
      if (resolved.dirUri !== '') {
        dstPath = ImageSaveHelper.resolveUniqueDownloadFilePath(resolved.dirUri, fileName);
        wrote = await ImageSaveHelper.writeBufferToLocalPath(dstPath, data);
      }
    }
    if (wrote) {
      return {
        ok: true,
        message: buildSingleImageSaveSuccessMessage('下载目录（文件管理 → 下载）')
      };
    }
    return { ok: false, message: '保存至下载目录失败，请重试' };
  }

  /**
   * 下载远程原图并调用系统 DocumentViewPicker 让用户自选保存目录与文件名。
   */
  static async saveToDocumentPicker(
    context: common.UIAbilityContext,
    rawUrl: string
  ): Promise<ImageSaveResult> {
    if (rawUrl.trim() === '') {
      return { ok: false, message: '图片地址无效' };
    }
    const dl: DownloadedImage | null = await ImageSaveHelper.downloadImage(rawUrl);
    if (dl === null) {
      return { ok: false, message: '图片下载失败，请检查网络后重试' };
    }
    const payload: DownloadedImage = await ImageSaveHelper.preparePayload(dl);
    return await ImageSaveHelper.saveBufferToDocumentPicker(context, payload.data, payload.ext);
  }

  /**
   * 下载远程原图并直接保存至鸿蒙零权限下载目录 Download/<包名>/。
   */
  static async saveToDownloadDir(
    context: common.UIAbilityContext,
    rawUrl: string
  ): Promise<ImageSaveResult> {
    if (rawUrl.trim() === '') {
      return { ok: false, message: '图片地址无效' };
    }
    const dl: DownloadedImage | null = await ImageSaveHelper.downloadImage(rawUrl);
    if (dl === null) {
      return { ok: false, message: '图片下载失败，请检查网络后重试' };
    }
    const payload: DownloadedImage = await ImageSaveHelper.preparePayload(dl);
    return await ImageSaveHelper.saveBufferToDownloadDir(context, payload.data, payload.ext);
  }

  /**
   * 批量下载全部原图并通过系统 DocumentViewPicker 一次性自选目标文件夹落盘。
   */
  static async saveBatchToDocumentPicker(
    context: common.UIAbilityContext,
    rawUrls: string[],
    onProgress?: (p: ImageBatchSaveProgress) => void
  ): Promise<ImageBatchSaveResult> {
    const urls: string[] = normalizeBatchImageUrls(rawUrls);
    if (urls.length === 0) {
      return {
        ok: false,
        canceled: false,
        savedCount: 0,
        failedCount: 0,
        totalCount: 0,
        message: '图片地址无效'
      };
    }
    const batchTs: number = Date.now();
    const batchId: string = String(batchTs);
    let tempPaths: string[] = [];
    try {
      const outcome: BatchStageOutcome = await ImageSaveHelper.stageBatchImagesToTemp(
        context,
        urls,
        batchId,
        onProgress
      );
      tempPaths = outcome.tempPaths;
      if (outcome.staged.length === 0) {
        return {
          ok: false,
          canceled: false,
          savedCount: 0,
          failedCount: urls.length,
          totalCount: urls.length,
          message: '图片下载失败，请检查网络后重试'
        };
      }

      if (onProgress !== undefined) {
        onProgress({ phase: 'save', completed: 0, total: urls.length });
      }

      let savedCount: number = 0;
      let failedCount: number = outcome.failedCount;
      let canceled: boolean = false;
      let targetLabel: string = '所选文件夹';
      const chunks: StagedTempImage[][] = chunkImageBatch(outcome.staged, IMAGE_PICKER_BATCH_MAX);
      let globalIdx: number = 0;

      for (let cIdx = 0; cIdx < chunks.length; cIdx++) {
        const chunk: StagedTempImage[] = chunks[cIdx];
        const fileNames: string[] = [];
        for (let i = 0; i < chunk.length; i++) {
          fileNames.push(buildImageSaveFileName(chunk[i].ext, batchTs, globalIdx, outcome.staged.length));
          globalIdx += 1;
        }
        const singleExt: string = chunk.length === 1 ? chunk[0].ext : '';
        const pickRes: PickerSaveAttemptResult = await ImageSaveHelper.pickSaveUris(context, fileNames, singleExt);
        if (pickRes.canceled) {
          canceled = true;
          break;
        }
        if (pickRes.uris.length === 0) {
          failedCount += chunk.length;
          continue;
        }
        const folderName: string = extractReadableFolderName(pickRes.uris[0], true);
        if (folderName !== '') {
          targetLabel = '「' + folderName + '」文件夹';
        }
        for (let i = 0; i < chunk.length; i++) {
          const dstUri: string = i < pickRes.uris.length ? pickRes.uris[i] : '';
          if (dstUri === '') {
            failedCount += 1;
            continue;
          }
          const copied: boolean = await ImageSaveHelper.copyLocalFileToDocUri(chunk[i].tempPath, dstUri);
          if (copied) {
            savedCount += 1;
          } else {
            failedCount += 1;
          }
          if (onProgress !== undefined) {
            onProgress({ phase: 'save', completed: savedCount, total: urls.length });
          }
        }
      }

      const ok: boolean = savedCount > 0;
      return {
        ok: ok,
        canceled: !ok && canceled,
        savedCount: savedCount,
        failedCount: failedCount,
        totalCount: urls.length,
        message: buildBatchImageSaveSummaryForTarget(savedCount, failedCount, urls.length, !ok && canceled, targetLabel)
      };
    } catch (e) {
      DiagLog.record('APP', 'IMG_SAVE batch picker unexpected err=' + String(e));
      return {
        ok: false,
        canceled: false,
        savedCount: 0,
        failedCount: urls.length,
        totalCount: urls.length,
        message: '保存原图失败，请稍后重试'
      };
    } finally {
      ImageSaveHelper.cleanupTempPaths(tempPaths);
    }
  }

  /**
   * 批量下载全部原图并直接写入鸿蒙零权限持久化下载目录 Download/<包名>/。
   */
  static async saveBatchToDownloadDir(
    context: common.UIAbilityContext,
    rawUrls: string[],
    onProgress?: (p: ImageBatchSaveProgress) => void
  ): Promise<ImageBatchSaveResult> {
    const urls: string[] = normalizeBatchImageUrls(rawUrls);
    if (urls.length === 0) {
      return {
        ok: false,
        canceled: false,
        savedCount: 0,
        failedCount: 0,
        totalCount: 0,
        message: '图片地址无效'
      };
    }
    const batchTs: number = Date.now();
    const batchId: string = String(batchTs);
    let tempPaths: string[] = [];
    try {
      const outcome: BatchStageOutcome = await ImageSaveHelper.stageBatchImagesToTemp(
        context,
        urls,
        batchId,
        onProgress
      );
      tempPaths = outcome.tempPaths;
      if (outcome.staged.length === 0) {
        return {
          ok: false,
          canceled: false,
          savedCount: 0,
          failedCount: urls.length,
          totalCount: urls.length,
          message: '图片下载失败，请检查网络后重试'
        };
      }

      const hadCachedDir: boolean = PrefsStore.loadImageDownloadDirUri() !== '';
      let resolved: DownloadDirResolveResult = await ImageSaveHelper.resolveDownloadDirUri(context, false);
      if (resolved.canceled) {
        return {
          ok: false,
          canceled: true,
          savedCount: 0,
          failedCount: outcome.failedCount,
          totalCount: urls.length,
          message: resolved.errorMsg !== '' ? resolved.errorMsg : '已取消保存'
        };
      }
      if (resolved.dirUri === '') {
        return {
          ok: false,
          canceled: false,
          savedCount: 0,
          failedCount: urls.length,
          totalCount: urls.length,
          message: resolved.errorMsg !== '' ? resolved.errorMsg : '授权下载目录失败，请重试'
        };
      }

      let dirUri: string = resolved.dirUri;
      let savedCount: number = 0;
      let failedCount: number = outcome.failedCount;
      let reauthed: boolean = false;
      if (onProgress !== undefined) {
        onProgress({ phase: 'save', completed: 0, total: urls.length });
      }

      for (let i = 0; i < outcome.staged.length; i++) {
        const item: StagedTempImage = outcome.staged[i];
        const fileName: string = buildImageSaveFileName(item.ext, batchTs, i, outcome.staged.length);
        let dstPath: string = ImageSaveHelper.resolveUniqueDownloadFilePath(dirUri, fileName);
        let copied: boolean = await ImageSaveHelper.copyLocalFileToLocalPath(item.tempPath, dstPath);
        if (!copied && hadCachedDir && !reauthed) {
          reauthed = true;
          PrefsStore.saveImageDownloadDirUri('');
          const retryDir: DownloadDirResolveResult = await ImageSaveHelper.resolveDownloadDirUri(context, true);
          if (retryDir.canceled) {
            return {
              ok: savedCount > 0,
              canceled: savedCount === 0,
              savedCount: savedCount,
              failedCount: failedCount,
              totalCount: urls.length,
              message: buildBatchImageSaveSummaryForTarget(savedCount, failedCount, urls.length, savedCount === 0, '下载目录')
            };
          }
          if (retryDir.dirUri !== '') {
            dirUri = retryDir.dirUri;
            dstPath = ImageSaveHelper.resolveUniqueDownloadFilePath(dirUri, fileName);
            copied = await ImageSaveHelper.copyLocalFileToLocalPath(item.tempPath, dstPath);
          }
        }
        if (copied) {
          savedCount += 1;
        } else {
          failedCount += 1;
        }
        if (onProgress !== undefined) {
          onProgress({ phase: 'save', completed: savedCount, total: urls.length });
        }
      }

      const ok: boolean = savedCount > 0;
      return {
        ok: ok,
        canceled: false,
        savedCount: savedCount,
        failedCount: failedCount,
        totalCount: urls.length,
        message: buildBatchImageSaveSummaryForTarget(savedCount, failedCount, urls.length, false, '下载目录')
      };
    } catch (e) {
      DiagLog.record('APP', 'IMG_SAVE batch download dir unexpected err=' + String(e));
      return {
        ok: false,
        canceled: false,
        savedCount: 0,
        failedCount: urls.length,
        totalCount: urls.length,
        message: '保存原图失败，请稍后重试'
      };
    } finally {
      ImageSaveHelper.cleanupTempPaths(tempPaths);
    }
  }
}
