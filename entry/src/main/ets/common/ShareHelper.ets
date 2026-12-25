import { common } from '@kit.AbilityKit';
import { uniformTypeDescriptor as utd } from '@kit.ArkData';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { systemShare } from '@kit.ShareKit';
import { AppCtx } from './AppCtx';
import { DiagLog } from './DiagLog';
import { Format } from './Format';
import { ShareCardRenderer } from './ShareCardRenderer';
import {
  SHARE_CACHE_MAX_FILES,
  SHARE_POSTER_COVER_MAX_EDGE,
  SHARE_SQUARE_THUMB_FALLBACK_EDGE,
  SHARE_SQUARE_THUMB_FALLBACK_QUALITIES,
  SHARE_SQUARE_THUMB_PRIMARY_EDGE,
  SHARE_SQUARE_THUMB_QUALITIES,
  SHARE_SQUARE_THUMB_URI_MAX_EDGE,
  SHARE_THUMB_FALLBACK_MAX_EDGE,
  SHARE_THUMB_FALLBACK_QUALITIES,
  SHARE_THUMB_MAX_BYTES,
  SHARE_THUMB_PRIMARY_MAX_EDGE,
  SHARE_THUMB_QUALITIES,
  ShareCardCopyModel,
  ShareCoverSource,
  SharePixelSize,
  ShareVideoPayload,
  buildShareCardCopy,
  buildSharePosterFilename,
  buildShareThumbFilename,
  computeBoundedImageSize,
  resolveShareCoverSource,
  resolveShareStorageBaseDir
} from './ShareCardRules';
import { Toast } from './Toast';

const LOG_TAG: string = 'ShareHelper';
const SHARE_CACHE_SUBDIR: string = 'share_cards';
const MAX_LOCAL_COVER_READ_BYTES: number = 8 * 1024 * 1024;
const DIRECT_JPEG_SAVE_LIMIT: number = 512 * 1024;

interface PreparedShareAssets {
  thumbBytes: Uint8Array | undefined;
  thumbUri: string;
  posterUri: string;
  squareThumbOk: boolean;
}

interface SquareThumbPackResult {
  bytes: Uint8Array | undefined;
  squareThumbOk: boolean;
}

interface CacheFileEntry {
  path: string;
  mtime: number;
}

function resolveJpegShareUtd(): string {
  try {
    const exact: string = utd.getUniformDataTypeByFilenameExtension('.jpg', utd.UniformDataType.IMAGE);
    if (exact !== '') {
      return exact;
    }
  } catch (_e) {
  }
  return utd.UniformDataType.IMAGE;
}

function isJpegMagic(buf: ArrayBuffer): boolean {
  if (buf.byteLength < 3) {
    return false;
  }
  const bytes: Uint8Array = new Uint8Array(buf, 0, 3);
  return bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff;
}

function formatErr(err: Object): string {
  try {
    const rec = err as Record<string, Object>;
    const code: string = rec['code'] !== undefined ? String(rec['code']) : '';
    const msg: string = rec['message'] !== undefined ? String(rec['message']) : '';
    if (code !== '' || msg !== '') {
      return (code !== '' ? ('code=' + code + ' ') : '') + msg;
    }
  } catch (_e) {
  }
  return String(err);
}

/**
 * 鸿蒙原生系统富媒体分享封装（Share Kit）：
 * - 修复原 B 站 @960w.webp 封面未剥离与未降采样导致 32KB 缩略图频繁丢弃的问题，并同步提供本地沙箱 thumbnailUri；
 * - 离屏生成带高清封面、标题、UP主、BV号与可扫码直达二维码的视频封面图卡；
 * - 「系统分享」在单选模式下同时提供链接卡片 / 封面图卡 / 标题文案三种格式（兼顾微信快捷链接、QQ 带标题文案与双端封面图卡）；
 * - 「封面图卡」一键以 DETAIL 大图模式直出带封面二维码卡片，稳定覆盖微信与 QQ 封面展示诉求。
 */
export class ShareHelper {
  private static activeShareBusy: boolean = false;

  private static ensureShareCacheDir(ctx: common.UIAbilityContext): string {
    const baseDir: string = resolveShareStorageBaseDir(
      ctx.filesDir !== undefined ? ctx.filesDir : '',
      ctx.cacheDir !== undefined ? ctx.cacheDir : ''
    );
    const dir: string = baseDir + '/' + SHARE_CACHE_SUBDIR;
    try {
      fileIo.mkdirSync(dir, true);
    } catch (_e) {
    }
    return dir;
  }

  private static pruneShareCache(dir: string, keepPathA: string, keepPathB: string): void {
    try {
      const names: string[] = fileIo.listFileSync(dir);
      if (names.length <= SHARE_CACHE_MAX_FILES) {
        return;
      }
      const entries: CacheFileEntry[] = [];
      for (let i = 0; i < names.length; i++) {
        const full: string = dir + '/' + names[i];
        if (full === keepPathA || full === keepPathB) {
          continue;
        }
        try {
          const st: fileIo.Stat = fileIo.statSync(full);
          entries.push({ path: full, mtime: st.mtime });
        } catch (_se) {
        }
      }
      entries.sort((a: CacheFileEntry, b: CacheFileEntry) => a.mtime - b.mtime);
      const removeCount: number = Math.max(0, names.length - SHARE_CACHE_MAX_FILES);
      for (let i = 0; i < removeCount && i < entries.length; i++) {
        try {
          fileIo.unlinkSync(entries[i].path);
        } catch (_ue) {
        }
      }
    } catch (_le) {
    }
  }

  private static writeSandboxFile(filePath: string, data: ArrayBuffer): string {
    if (filePath === '' || data.byteLength <= 0) {
      return '';
    }
    let file: fileIo.File | null = null;
    try {
      file = fileIo.openSync(
        filePath,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
      );
      fileIo.writeSync(file.fd, data);
      return fileUri.getUriFromPath(filePath);
    } catch (_e) {
      return '';
    } finally {
      if (file !== null) {
        try {
          fileIo.closeSync(file.fd);
        } catch (_ce) {
        }
      }
    }
  }

  private static readLocalCoverBytes(localUri: string): ArrayBuffer | undefined {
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
        return undefined;
      }
      const st: fileIo.Stat = fileIo.statSync(file.fd);
      if (st.size <= 0 || st.size > MAX_LOCAL_COVER_READ_BYTES) {
        return undefined;
      }
      const buf: ArrayBuffer = new ArrayBuffer(st.size);
      const readLen: number = fileIo.readSync(file.fd, buf);
      if (readLen <= 0) {
        return undefined;
      }
      return readLen === st.size ? buf : buf.slice(0, readLen);
    } catch (_e) {
      return undefined;
    } finally {
      if (file !== null) {
        try {
          fileIo.closeSync(file.fd);
        } catch (_ce) {
        }
      }
    }
  }

  private static async downloadCandidateUrl(url: string): Promise<ArrayBuffer | undefined> {
    const req: http.HttpRequest = http.createHttp();
    try {
      const resp: http.HttpResponse = await req.request(url, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 3500,
        readTimeout: 4500,
        header: {
          'Referer': 'https://www.bilibili.com/',
          'User-Agent': 'Mozilla/5.0 (HarmonyOS) AppleWebKit/537.36'
        }
      });
      if (resp.responseCode === 200 && resp.result instanceof ArrayBuffer && resp.result.byteLength > 0) {
        return resp.result;
      }
      return undefined;
    } catch (_e) {
      return undefined;
    } finally {
      try {
        req.destroy();
      } catch (_de) {
      }
    }
  }

  private static async fetchRawCoverBytes(rawCoverUrl: string): Promise<ArrayBuffer | undefined> {
    const source: ShareCoverSource = resolveShareCoverSource(rawCoverUrl);
    if (source.kind === 'none') {
      return undefined;
    }
    if (source.kind === 'file') {
      return ShareHelper.readLocalCoverBytes(source.localUri);
    }
    for (let i = 0; i < source.candidates.length; i++) {
      const buf: ArrayBuffer | undefined = await ShareHelper.downloadCandidateUrl(source.candidates[i]);
      if (buf !== undefined && buf.byteLength > 0) {
        return buf;
      }
    }
    return undefined;
  }

  private static async packBoundedThumbnail(
    imgSrc: image.ImageSource,
    srcW: number,
    srcH: number
  ): Promise<Uint8Array | undefined> {
    const tryTier = async (maxEdge: number, qualities: number[]): Promise<Uint8Array | undefined> => {
      let pm: image.PixelMap | null = null;
      let packer: image.ImagePacker | null = null;
      try {
        const target: SharePixelSize = computeBoundedImageSize(srcW, srcH, maxEdge);
        pm = await imgSrc.createPixelMap({
          desiredSize: { width: target.width, height: target.height }
        });
        packer = image.createImagePacker();
        for (let i = 0; i < qualities.length; i++) {
          const packed: ArrayBuffer = await packer.packToData(pm, {
            format: 'image/jpeg',
            quality: qualities[i]
          });
          if (packed.byteLength > 0 && packed.byteLength <= SHARE_THUMB_MAX_BYTES) {
            return new Uint8Array(packed);
          }
        }
        return undefined;
      } catch (_e) {
        return undefined;
      } finally {
        if (packer !== null) {
          try {
            await packer.release();
          } catch (_pe) {
          }
        }
        if (pm !== null) {
          try {
            await pm.release();
          } catch (_me) {
          }
        }
      }
    };

    const primary: Uint8Array | undefined = await tryTier(SHARE_THUMB_PRIMARY_MAX_EDGE, SHARE_THUMB_QUALITIES);
    if (primary !== undefined) {
      return primary;
    }
    return await tryTier(SHARE_THUMB_FALLBACK_MAX_EDGE, SHARE_THUMB_FALLBACK_QUALITIES);
  }

  /**
   * 统一 1:1 方形视频缩略图压缩阶梯（由 prepareShareAssets 与 prepareVideoThumbnailBytes 共用，零重复实现）：
   * - 优先 240x240 阶梯压缩 -> 160x160 保底压缩 -> 非方形降采样兜底 -> 原图直出兜底。
   */
  private static async packSquareThumbnailWithStatus(
    coverPm: image.PixelMap | null,
    imgSrc: image.ImageSource | null,
    srcW: number,
    srcH: number,
    rawBuf: ArrayBuffer | undefined
  ): Promise<SquareThumbPackResult> {
    if (coverPm !== null) {
      const primarySq: ArrayBuffer | undefined = await ShareCardRenderer.renderSquareThumbJpeg(
        coverPm,
        SHARE_SQUARE_THUMB_PRIMARY_EDGE,
        SHARE_SQUARE_THUMB_QUALITIES,
        SHARE_THUMB_MAX_BYTES
      );
      if (primarySq !== undefined && primarySq.byteLength > 0) {
        return { bytes: new Uint8Array(primarySq), squareThumbOk: true };
      }
      const fallbackSq: ArrayBuffer | undefined = await ShareCardRenderer.renderSquareThumbJpeg(
        coverPm,
        SHARE_SQUARE_THUMB_FALLBACK_EDGE,
        SHARE_SQUARE_THUMB_FALLBACK_QUALITIES,
        SHARE_THUMB_MAX_BYTES
      );
      if (fallbackSq !== undefined && fallbackSq.byteLength > 0) {
        return { bytes: new Uint8Array(fallbackSq), squareThumbOk: true };
      }
    }
    if (imgSrc !== null) {
      const bounded: Uint8Array | undefined = await ShareHelper.packBoundedThumbnail(imgSrc, srcW, srcH);
      if (bounded !== undefined && bounded.byteLength > 0) {
        return { bytes: bounded, squareThumbOk: false };
      }
    }
    if (rawBuf !== undefined && rawBuf.byteLength > 0 && rawBuf.byteLength <= SHARE_THUMB_MAX_BYTES) {
      return { bytes: new Uint8Array(rawBuf), squareThumbOk: false };
    }
    return { bytes: undefined, squareThumbOk: false };
  }

  /**
   * 独立生成 <= 28KB 的 1:1 方形视频封面缩略图字节（供系统分享 thumbnail 及后续微信 OpenSDK thumbData 复用）
   */
  static async prepareVideoThumbnailBytes(rawCoverUrl: string): Promise<Uint8Array | undefined> {
    const rawBuf: ArrayBuffer | undefined = await ShareHelper.fetchRawCoverBytes(rawCoverUrl);
    if (rawBuf === undefined || rawBuf.byteLength <= 0) {
      return undefined;
    }
    let imgSrc: image.ImageSource | null = null;
    let coverPm: image.PixelMap | null = null;
    try {
      let srcW: number = 0;
      let srcH: number = 0;
      try {
        imgSrc = image.createImageSource(rawBuf);
        const info: image.ImageInfo = await imgSrc.getImageInfo();
        srcW = info.size.width;
        srcH = info.size.height;
      } catch (_ie) {
        imgSrc = null;
      }
      if (imgSrc !== null) {
        try {
          const hdSize: SharePixelSize = computeBoundedImageSize(srcW, srcH, SHARE_POSTER_COVER_MAX_EDGE);
          coverPm = await imgSrc.createPixelMap({
            desiredSize: { width: hdSize.width, height: hdSize.height }
          });
        } catch (_pe) {
          coverPm = null;
        }
      }
      const packed: SquareThumbPackResult = await ShareHelper.packSquareThumbnailWithStatus(
        coverPm,
        imgSrc,
        srcW,
        srcH,
        rawBuf
      );
      return packed.bytes;
    } finally {
      if (coverPm !== null) {
        try {
          await coverPm.release();
        } catch (_pme) {
        }
      }
      if (imgSrc !== null) {
        try {
          await imgSrc.release();
        } catch (_ise) {
        }
      }
    }
  }

  private static async prepareShareAssets(
    ctx: common.UIAbilityContext,
    copy: ShareCardCopyModel,
    rawCoverUrl: string,
    includeThumb: boolean,
    includePoster: boolean
  ): Promise<PreparedShareAssets> {
    const cacheDir: string = ShareHelper.ensureShareCacheDir(ctx);
    const thumbFilePath: string = cacheDir + '/' + buildShareThumbFilename(copy.cacheKey);
    const posterFilePath: string = cacheDir + '/' + buildSharePosterFilename(copy.cacheKey);

    let thumbBytes: Uint8Array | undefined = undefined;
    let thumbUri: string = '';
    let posterUri: string = '';
    let squareThumbOk: boolean = false;

    const rawBuf: ArrayBuffer | undefined = await ShareHelper.fetchRawCoverBytes(rawCoverUrl);
    let imgSrc: image.ImageSource | null = null;
    let posterCoverPm: image.PixelMap | null = null;
    let hdPacker: image.ImagePacker | null = null;

    try {
      let srcW: number = 0;
      let srcH: number = 0;
      if (rawBuf !== undefined && rawBuf.byteLength > 0) {
        try {
          imgSrc = image.createImageSource(rawBuf);
          const info: image.ImageInfo = await imgSrc.getImageInfo();
          srcW = info.size.width;
          srcH = info.size.height;
        } catch (_ie) {
          imgSrc = null;
        }
      }

      if ((includePoster || includeThumb) && imgSrc !== null) {
        try {
          const hdSize: SharePixelSize = computeBoundedImageSize(srcW, srcH, SHARE_POSTER_COVER_MAX_EDGE);
          posterCoverPm = await imgSrc.createPixelMap({
            desiredSize: { width: hdSize.width, height: hdSize.height }
          });
        } catch (_pe) {
          posterCoverPm = null;
        }
      }

      if (includeThumb) {
        const packed: SquareThumbPackResult = await ShareHelper.packSquareThumbnailWithStatus(
          posterCoverPm,
          imgSrc,
          srcW,
          srcH,
          rawBuf
        );
        thumbBytes = packed.bytes;
        if (packed.squareThumbOk) {
          squareThumbOk = true;
        }

        if (posterCoverPm !== null) {
          const hdSqJpg: ArrayBuffer | undefined = await ShareCardRenderer.renderSquareThumbJpeg(
            posterCoverPm,
            SHARE_SQUARE_THUMB_URI_MAX_EDGE,
            [86],
            0
          );
          if (hdSqJpg !== undefined && hdSqJpg.byteLength > 0) {
            thumbUri = ShareHelper.writeSandboxFile(thumbFilePath, hdSqJpg);
            squareThumbOk = true;
          }
        }
        if (thumbUri === '' && thumbBytes !== undefined && thumbBytes.byteLength > 0) {
          const copyBuf: ArrayBuffer = thumbBytes.buffer.slice(
            thumbBytes.byteOffset,
            thumbBytes.byteOffset + thumbBytes.byteLength
          );
          thumbUri = ShareHelper.writeSandboxFile(thumbFilePath, copyBuf);
        } else if (thumbUri === '' && rawBuf !== undefined && isJpegMagic(rawBuf) &&
          rawBuf.byteLength <= DIRECT_JPEG_SAVE_LIMIT) {
          thumbUri = ShareHelper.writeSandboxFile(thumbFilePath, rawBuf);
        } else if (thumbUri === '' && posterCoverPm !== null) {
          try {
            hdPacker = image.createImagePacker();
            const hdJpg: ArrayBuffer = await hdPacker.packToData(posterCoverPm, {
              format: 'image/jpeg',
              quality: 84
            });
            if (hdJpg.byteLength > 0) {
              thumbUri = ShareHelper.writeSandboxFile(thumbFilePath, hdJpg);
            }
          } catch (_he) {
          }
        }
      }

      if (includePoster) {
        const posterBuf: ArrayBuffer | undefined = await ShareCardRenderer.renderVideoCardJpeg(copy, posterCoverPm);
        if (posterBuf !== undefined && posterBuf.byteLength > 0) {
          posterUri = ShareHelper.writeSandboxFile(posterFilePath, posterBuf);
        }
      }
    } finally {
      if (hdPacker !== null) {
        try {
          await hdPacker.release();
        } catch (_hpe) {
        }
      }
      if (posterCoverPm !== null) {
        try {
          await posterCoverPm.release();
        } catch (_pme) {
        }
      }
      if (imgSrc !== null) {
        try {
          await imgSrc.release();
        } catch (_ise) {
        }
      }
    }

    ShareHelper.pruneShareCache(cacheDir, thumbFilePath, posterFilePath);
    return {
      thumbBytes: thumbBytes,
      thumbUri: thumbUri,
      posterUri: posterUri,
      squareThumbOk: squareThumbOk
    };
  }

  private static buildHyperlinkRecord(
    copy: ShareCardCopyModel,
    assets: PreparedShareAssets
  ): systemShare.SharedRecord {
    const record: systemShare.SharedRecord = {
      utd: utd.UniformDataType.HYPERLINK,
      content: copy.cleanUrl,
      title: copy.cleanTitle,
      description: copy.description,
      label: copy.hyperlinkLabel
    };
    if (assets.thumbBytes !== undefined && assets.thumbBytes.byteLength > 0) {
      record.thumbnail = assets.thumbBytes;
    }
    if (assets.thumbUri !== '') {
      record.thumbnailUri = assets.thumbUri;
    }
    return record;
  }

  /**
   * 唤起系统分享面板（多格式单选模式）：
   * - 默认项为已修复封面缩略图（thumbnail + thumbnailUri 双通道）的 HYPERLINK 链接卡片；
   * - 同时提供「封面图卡」（带封面与可扫码二维码 JPEG）与「标题文案」（QQ 附带标题与 UP 主的可点击文本链接），
   *   在系统面板顶部可一键切换；若低版本或受限环境拒收多类型记录，自动降级为单条链接卡片。
   */
  static async shareVideoPayload(payload: ShareVideoPayload): Promise<boolean> {
    const copy: ShareCardCopyModel = buildShareCardCopy(payload);
    if (copy.cleanUrl === '') {
      return false;
    }
    if (ShareHelper.activeShareBusy) {
      return false;
    }
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      if (Format.copyText(copy.richTextShareContent)) {
        Toast.ok('已复制视频分享卡片文案');
      }
      return false;
    }
    ShareHelper.activeShareBusy = true;
    try {
      const assets: PreparedShareAssets = await ShareHelper.prepareShareAssets(
        ctx,
        copy,
        payload.coverUrl,
        true,
        true
      );
      const linkRecord: systemShare.SharedRecord = ShareHelper.buildHyperlinkRecord(copy, assets);
      const multiData: systemShare.SharedData = new systemShare.SharedData(linkRecord);
      let recordCount: number = 1;
      if (assets.posterUri !== '') {
        try {
          multiData.addRecord({
            utd: resolveJpegShareUtd(),
            uri: assets.posterUri,
            title: copy.cleanTitle,
            description: copy.description,
            label: copy.posterLabel
          });
          recordCount++;
        } catch (_ae) {
        }
      }
      try {
        const textRecord: systemShare.SharedRecord = {
          utd: utd.UniformDataType.PLAIN_TEXT,
          content: copy.richTextShareContent,
          title: copy.cleanTitle,
          description: copy.description,
          label: copy.textLabel
        };
        if (assets.thumbBytes !== undefined && assets.thumbBytes.byteLength > 0) {
          textRecord.thumbnail = assets.thumbBytes;
        }
        if (assets.thumbUri !== '') {
          textRecord.thumbnailUri = assets.thumbUri;
        }
        multiData.addRecord(textRecord);
        recordCount++;
      } catch (_te) {
      }

      const thumbLen: number = assets.thumbBytes !== undefined ? assets.thumbBytes.byteLength : 0;
      try {
        const controller: systemShare.ShareController = new systemShare.ShareController(multiData);
        await controller.show(ctx, {
          previewMode: systemShare.SharePreviewMode.DEFAULT,
          selectionMode: systemShare.SelectionMode.SINGLE
        });
        DiagLog.record(
          'SHARE',
          'multi ok records=' + String(recordCount) +
          ' thumbBytes=' + String(thumbLen) +
          ' thumbUri=' + (assets.thumbUri !== '' ? '1' : '0') +
          ' square=' + (assets.squareThumbOk ? '1' : '0') +
          ' poster=' + (assets.posterUri !== '' ? '1' : '0')
        );
        hilog.info(
          0x0000,
          LOG_TAG,
          'shareVideoPayload ok records=%{public}d thumbBytes=%{public}d square=%{public}d poster=%{public}d',
          recordCount,
          thumbLen,
          assets.squareThumbOk ? 1 : 0,
          assets.posterUri !== '' ? 1 : 0
        );
        return true;
      } catch (multiErr) {
        const errMsg: string = formatErr(multiErr as Object);
        DiagLog.record('SHARE', 'multi fallback single err=' + errMsg);
        hilog.warn(0x0000, LOG_TAG, 'multi record share failed, fallback single: %{public}s', errMsg);
        const singleData: systemShare.SharedData = new systemShare.SharedData(linkRecord);
        const fallbackCtrl: systemShare.ShareController = new systemShare.ShareController(singleData);
        await fallbackCtrl.show(ctx, {
          previewMode: systemShare.SharePreviewMode.DEFAULT,
          selectionMode: systemShare.SelectionMode.SINGLE
        });
        return true;
      }
    } catch (err) {
      const errMsg: string = formatErr(err as Object);
      DiagLog.record('SHARE', 'shareVideoPayload fail=' + errMsg);
      hilog.warn(0x0000, LOG_TAG, 'shareVideoPayload fail: %{public}s', errMsg);
      if (Format.copyText(copy.richTextShareContent)) {
        Toast.ok('系统分享暂不可用，已复制标题与链接');
      }
      return false;
    } finally {
      ShareHelper.activeShareBusy = false;
    }
  }

  /** 为外部应用分享通道复用离屏 760x740 高清封面二维码海报渲染并返回临时可读 fileUri */
  static async preparePosterCardUri(
    ctx: common.UIAbilityContext,
    payload: ShareVideoPayload
  ): Promise<string> {
    const copy: ShareCardCopyModel = buildShareCardCopy(payload);
    if (copy.cleanUrl === '') {
      return '';
    }
    try {
      const assets: PreparedShareAssets = await ShareHelper.prepareShareAssets(
        ctx,
        copy,
        payload.coverUrl,
        false,
        true
      );
      return assets.posterUri;
    } catch (_e) {
      return '';
    }
  }

  /**
   * 直接以系统分享大图模式分享「视频封面图卡」（16:9 封面 + 标题 + UP主 + BV号 + 扫码二维码）：
   * - 针对微信系统分享不显示超链接封面、QQ 系统分享超链接仅保留网址的第三方限制，
   *   转发至微信或 QQ 均可直接展示完整封面卡片并长按扫码直达视频。
   */
  static async shareVideoPosterCard(payload: ShareVideoPayload): Promise<boolean> {
    const copy: ShareCardCopyModel = buildShareCardCopy(payload);
    if (copy.cleanUrl === '') {
      return false;
    }
    if (ShareHelper.activeShareBusy) {
      return false;
    }
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      if (Format.copyText(copy.richTextShareContent)) {
        Toast.ok('已复制标题与链接');
      }
      return false;
    }
    ShareHelper.activeShareBusy = true;
    let shouldFallbackLink: boolean = false;
    try {
      const assets: PreparedShareAssets = await ShareHelper.prepareShareAssets(
        ctx,
        copy,
        payload.coverUrl,
        false,
        true
      );
      if (assets.posterUri === '') {
        shouldFallbackLink = true;
      } else {
        const posterRecord: systemShare.SharedRecord = {
          utd: resolveJpegShareUtd(),
          uri: assets.posterUri,
          title: copy.cleanTitle,
          description: copy.description,
          label: copy.posterLabel
        };
        const shareData: systemShare.SharedData = new systemShare.SharedData(posterRecord);
        const controller: systemShare.ShareController = new systemShare.ShareController(shareData);
        await controller.show(ctx, {
          previewMode: systemShare.SharePreviewMode.DETAIL,
          selectionMode: systemShare.SelectionMode.SINGLE
        });
        DiagLog.record('SHARE', 'poster ok uri=1 key=' + copy.cacheKey);
        hilog.info(0x0000, LOG_TAG, 'shareVideoPosterCard ok key=%{public}s', copy.cacheKey);
        return true;
      }
    } catch (err) {
      const errMsg: string = formatErr(err as Object);
      DiagLog.record('SHARE', 'poster fail=' + errMsg);
      hilog.warn(0x0000, LOG_TAG, 'shareVideoPosterCard fail: %{public}s', errMsg);
      shouldFallbackLink = true;
    } finally {
      ShareHelper.activeShareBusy = false;
    }

    if (shouldFallbackLink) {
      return await ShareHelper.shareVideoPayload(payload);
    }
    return false;
  }

  /** 向后兼容的旧签名入口：透传至升级后的多格式系统分享 */
  static async shareVideoCard(
    title: string,
    ownerName: string,
    url: string,
    coverUrl: string,
    durationSec: number = 0,
    bvid: string = '',
    isBangumi: boolean = false,
    isLive: boolean = false
  ): Promise<boolean> {
    return await ShareHelper.shareVideoPayload({
      title: title,
      ownerName: ownerName,
      url: url,
      coverUrl: coverUrl,
      durationSec: durationSec,
      bvid: bvid,
      isBangumi: isBangumi,
      isLive: isLive
    });
  }
}
