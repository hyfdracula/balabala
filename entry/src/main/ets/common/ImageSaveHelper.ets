import { common } from '@kit.AbilityKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { BiliHttp, HttpBytesResult } from '../core/net/BiliHttp';
import { DiagLog } from './DiagLog';
import { Format } from './Format';

export interface ImageSaveResult {
  ok: boolean;
  canceled?: boolean;
  message: string;
}

interface DownloadedImage {
  data: ArrayBuffer;
  ext: string;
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

  private static async preparePayload(dl: DownloadedImage): Promise<DownloadedImage> {
    if (dl.ext === 'avif') {
      const jpgBuf: ArrayBuffer | null = await ImageSaveHelper.transcodeToJpeg(dl.data);
      if (jpgBuf !== null) {
        return { data: jpgBuf, ext: 'jpg' };
      }
    }
    return dl;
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
      if (payload.ext !== 'jpg') {
        const jpgBuf: ArrayBuffer | null = await ImageSaveHelper.transcodeToJpeg(payload.data);
        if (jpgBuf !== null) {
          payload = { data: jpgBuf, ext: 'jpg' };
          try {
            assetUri = await helper.createAsset(photoAccessHelper.PhotoType.IMAGE, 'jpg');
          } catch (secondErr) {
            DiagLog.record('APP', 'IMG_SAVE createAsset jpg err=' + String(secondErr));
            return { ok: false, message: '写入相册失败，请稍后重试' };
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
}
