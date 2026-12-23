import { image } from '@kit.ImageKit';
import { BiliHttp, HttpBytesResult } from '../core/net/BiliHttp';
import { isNonEmptyBigImageUrl } from './BigImageViewerRules';
import { Format } from './Format';

const MAX_CACHE_ENTRIES: number = 256;
const RANGE_HEAD_BYTES: number = 65536;
const RANGE_EXTENDED_BYTES: number = 262144;

interface ExifParseOutcome {
  orientation: number; // 0=未找到, 1..8=EXIF Orientation
  truncatedBeforeScan: boolean;
}

/**
 * 远程原图 EXIF 方向探测与缓存工具：
 * - 鸿蒙 ArkUI Image 组件加载网络 URL 时，ImageRotateOrientation.AUTO 可能不生效，
 *   导致 B 站评论/动态中手机竖拍带 EXIF Orientation=6/8 的原图在全屏预览时旋转 90°；
 * - 对 B 站 BFS 已转码缩略图（含 @720w.webp / @1920w.webp 等）与 GIF/SVG 零网络请求直接返回 UP；
 * - 对原图链接通过轻量 Range 请求拉取文件头（64KB）解析 JPEG APP1 / WebP EXIF / PNG eXIf 的 0x0112 标签，
 *   必要时回退 ImageKit ImageSource.getImageProperty，映射为显式 ImageRotateOrientation 枚举并缓存。
 */
export class ImageExifOrientation {
  private static readonly cache: Map<string, ImageRotateOrientation> = new Map<string, ImageRotateOrientation>();
  private static readonly inFlight: Map<string, Promise<ImageRotateOrientation>> =
    new Map<string, Promise<ImageRotateOrientation>>();

  static needsProbe(rawUrl: string): boolean {
    if (!isNonEmptyBigImageUrl(rawUrl)) {
      return false;
    }
    const lower: string = rawUrl.toLowerCase();
    if (!lower.startsWith('http://') && !lower.startsWith('https://')) {
      return false;
    }
    if (Format.isGifImg(rawUrl)) {
      return false;
    }
    const orig: string = Format.origImgUrl(rawUrl);
    if (orig !== '') {
      const qIdx: number = orig.indexOf('?');
      const hIdx: number = orig.indexOf('#');
      let endIdx: number = orig.length;
      if (qIdx >= 0 && qIdx < endIdx) {
        endIdx = qIdx;
      }
      if (hIdx >= 0 && hIdx < endIdx) {
        endIdx = hIdx;
      }
      if (orig.substring(0, endIdx).toLowerCase().endsWith('.svg')) {
        return false;
      }
    }
    // B 站 BFS 带 @w.webp 等处理后缀的图片已由服务端按 EXIF 旋正并重编码，无需探测
    if (Format.isBiliBfsImg(rawUrl) && orig !== '' && rawUrl !== orig) {
      return false;
    }
    return true;
  }

  static getCached(url: string): ImageRotateOrientation | undefined {
    if (!isNonEmptyBigImageUrl(url)) {
      return undefined;
    }
    return ImageExifOrientation.cache.get(url);
  }

  static swapsAxes(orient: ImageRotateOrientation): boolean {
    return orient === ImageRotateOrientation.RIGHT ||
      orient === ImageRotateOrientation.LEFT ||
      orient === ImageRotateOrientation.RIGHT_MIRRORED ||
      orient === ImageRotateOrientation.LEFT_MIRRORED;
  }

  private static putCache(url: string, orient: ImageRotateOrientation): void {
    if (ImageExifOrientation.cache.size >= MAX_CACHE_ENTRIES && !ImageExifOrientation.cache.has(url)) {
      const first: IteratorResult<string> = ImageExifOrientation.cache.keys().next();
      if (!first.done && first.value !== undefined) {
        ImageExifOrientation.cache.delete(first.value);
      }
    }
    ImageExifOrientation.cache.set(url, orient);
  }

  static async resolve(url: string): Promise<ImageRotateOrientation> {
    if (!isNonEmptyBigImageUrl(url) || !ImageExifOrientation.needsProbe(url)) {
      return ImageRotateOrientation.UP;
    }
    const cached: ImageRotateOrientation | undefined = ImageExifOrientation.cache.get(url);
    if (cached !== undefined) {
      return cached;
    }
    const existing: Promise<ImageRotateOrientation> | undefined = ImageExifOrientation.inFlight.get(url);
    if (existing !== undefined) {
      return existing;
    }
    const task: Promise<ImageRotateOrientation> = ImageExifOrientation.probeInternal(url)
      .then((orient: ImageRotateOrientation) => {
        ImageExifOrientation.putCache(url, orient);
        ImageExifOrientation.inFlight.delete(url);
        return orient;
      })
      .catch(() => {
        ImageExifOrientation.inFlight.delete(url);
        return ImageRotateOrientation.UP;
      });
    ImageExifOrientation.inFlight.set(url, task);
    return task;
  }

  private static async probeInternal(url: string): Promise<ImageRotateOrientation> {
    let res: HttpBytesResult = await ImageExifOrientation.fetchHeadRange(url, RANGE_HEAD_BYTES);
    if (!res.ok || res.data === null || res.data.byteLength < 12) {
      return ImageRotateOrientation.UP;
    }
    let buf: ArrayBuffer = res.data;
    let bytes: Uint8Array = new Uint8Array(buf);
    let parsed: ExifParseOutcome = ImageExifOrientation.parseExifOrientation(bytes);
    if (parsed.orientation >= 1 && parsed.orientation <= 8) {
      return ImageExifOrientation.mapExifCode(parsed.orientation);
    }
    // 少数相机照片前置 XMP / ICC 超过 64KB，追加拉取至 256KB 再解析一次
    if (parsed.truncatedBeforeScan && res.statusCode === 206) {
      const extRes: HttpBytesResult = await ImageExifOrientation.fetchHeadRange(url, RANGE_EXTENDED_BYTES);
      if (extRes.ok && extRes.data !== null && extRes.data.byteLength > bytes.length) {
        res = extRes;
        buf = extRes.data;
        bytes = new Uint8Array(buf);
        parsed = ImageExifOrientation.parseExifOrientation(bytes);
        if (parsed.orientation >= 1 && parsed.orientation <= 8) {
          return ImageExifOrientation.mapExifCode(parsed.orientation);
        }
      }
    }
    // HEIC / AVIF 等容器若完整落入缓冲区，回退 ImageKit ImageSource 读取 EXIF Orientation
    if (ImageExifOrientation.isIsoBmff(bytes) || res.statusCode === 200) {
      const viaKit: ImageRotateOrientation | null = await ImageExifOrientation.probeViaImageSource(buf);
      if (viaKit !== null) {
        return viaKit;
      }
    }
    return ImageRotateOrientation.UP;
  }

  private static async fetchHeadRange(url: string, maxBytes: number): Promise<HttpBytesResult> {
    const endByte: number = Math.max(1023, maxBytes - 1);
    return await BiliHttp.getBytes(url, {
      '__guest__': '1',
      'range': 'bytes=0-' + String(endByte),
      'accept': 'image/*,*/*;q=0.8'
    });
  }

  private static isIsoBmff(bytes: Uint8Array): boolean {
    return bytes.length >= 12 &&
      bytes[4] === 0x66 && bytes[5] === 0x74 && bytes[6] === 0x79 && bytes[7] === 0x70;
  }

  private static async probeViaImageSource(buf: ArrayBuffer): Promise<ImageRotateOrientation | null> {
    let imgSrc: image.ImageSource | null = null;
    try {
      imgSrc = image.createImageSource(buf);
      const raw: string = await imgSrc.getImageProperty(image.PropertyKey.ORIENTATION, {
        index: 0,
        defaultValue: ''
      });
      if (raw === '') {
        return null;
      }
      return ImageExifOrientation.mapOrientationLabel(raw);
    } catch (_e) {
      return null;
    } finally {
      if (imgSrc !== null) {
        try {
          await imgSrc.release();
        } catch (_re) {
        }
      }
    }
  }

  static mapExifCode(code: number): ImageRotateOrientation {
    if (code === 2) {
      return ImageRotateOrientation.UP_MIRRORED;
    }
    if (code === 3) {
      return ImageRotateOrientation.DOWN;
    }
    if (code === 4) {
      return ImageRotateOrientation.DOWN_MIRRORED;
    }
    if (code === 5) {
      return ImageRotateOrientation.LEFT_MIRRORED;
    }
    if (code === 6) {
      return ImageRotateOrientation.RIGHT;
    }
    if (code === 7) {
      return ImageRotateOrientation.RIGHT_MIRRORED;
    }
    if (code === 8) {
      return ImageRotateOrientation.LEFT;
    }
    return ImageRotateOrientation.UP;
  }

  private static mapOrientationLabel(raw: string): ImageRotateOrientation {
    const norm: string = raw.trim().toLowerCase();
    if (norm === 'top-right' || norm === '2') {
      return ImageRotateOrientation.UP_MIRRORED;
    }
    if (norm === 'bottom-right' || norm === '3') {
      return ImageRotateOrientation.DOWN;
    }
    if (norm === 'bottom-left' || norm === '4') {
      return ImageRotateOrientation.DOWN_MIRRORED;
    }
    if (norm === 'left-top' || norm === '5') {
      return ImageRotateOrientation.LEFT_MIRRORED;
    }
    if (norm === 'right-top' || norm === '6') {
      return ImageRotateOrientation.RIGHT;
    }
    if (norm === 'right-bottom' || norm === '7') {
      return ImageRotateOrientation.RIGHT_MIRRORED;
    }
    if (norm === 'left-bottom' || norm === '8') {
      return ImageRotateOrientation.LEFT;
    }
    return ImageRotateOrientation.UP;
  }

  private static parseExifOrientation(bytes: Uint8Array): ExifParseOutcome {
    if (bytes.length >= 4 && bytes[0] === 0xFF && bytes[1] === 0xD8) {
      return ImageExifOrientation.parseJpegExif(bytes);
    }
    if (bytes.length >= 12 &&
      bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x46 &&
      bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50) {
      return ImageExifOrientation.parseWebpExif(bytes);
    }
    if (bytes.length >= 8 &&
      bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4E && bytes[3] === 0x47 &&
      bytes[4] === 0x0D && bytes[5] === 0x0A && bytes[6] === 0x1A && bytes[7] === 0x0A) {
      return ImageExifOrientation.parsePngExif(bytes);
    }
    return { orientation: 0, truncatedBeforeScan: false };
  }

  private static parseJpegExif(bytes: Uint8Array): ExifParseOutcome {
    let pos: number = 2;
    const len: number = bytes.length;
    while (pos + 1 < len) {
      while (pos < len && bytes[pos] !== 0xFF) {
        pos += 1;
      }
      while (pos < len && bytes[pos] === 0xFF) {
        pos += 1;
      }
      if (pos >= len) {
        return { orientation: 0, truncatedBeforeScan: true };
      }
      const marker: number = bytes[pos];
      pos += 1;
      if (marker === 0xDA || marker === 0xD9) {
        // 已到达图像扫描数据或结束标记，未发现 EXIF
        return { orientation: 0, truncatedBeforeScan: false };
      }
      if ((marker >= 0xD0 && marker <= 0xD8) || marker === 0x01) {
        continue;
      }
      if (pos + 2 > len) {
        return { orientation: 0, truncatedBeforeScan: true };
      }
      const segLen: number = (bytes[pos] << 8) | bytes[pos + 1];
      if (segLen < 2) {
        return { orientation: 0, truncatedBeforeScan: false };
      }
      const segEnd: number = pos + segLen;
      if (marker === 0xE1 && segLen >= 16) {
        // APP1: 检查 Exif\0\0 头部（跳过 XMP 等其他 APP1 扩展段）
        if (pos + 8 <= len &&
          bytes[pos + 2] === 0x45 && bytes[pos + 3] === 0x78 &&
          bytes[pos + 4] === 0x69 && bytes[pos + 5] === 0x66 &&
          bytes[pos + 6] === 0x00 && bytes[pos + 7] === 0x00) {
          const availEnd: number = Math.min(segEnd, len);
          const orient: number = ImageExifOrientation.parseTiffOrientation(bytes, pos + 8, availEnd);
          if (orient >= 1 && orient <= 8) {
            return { orientation: orient, truncatedBeforeScan: false };
          }
          if (segEnd > len) {
            return { orientation: 0, truncatedBeforeScan: true };
          }
        }
      }
      if (segEnd > len) {
        return { orientation: 0, truncatedBeforeScan: true };
      }
      pos = segEnd;
    }
    return { orientation: 0, truncatedBeforeScan: true };
  }

  private static parseWebpExif(bytes: Uint8Array): ExifParseOutcome {
    let pos: number = 12;
    const len: number = bytes.length;
    while (pos + 8 <= len) {
      const c0: number = bytes[pos];
      const c1: number = bytes[pos + 1];
      const c2: number = bytes[pos + 2];
      const c3: number = bytes[pos + 3];
      const chunkSize: number =
        (bytes[pos + 4]) |
        (bytes[pos + 5] << 8) |
        (bytes[pos + 6] << 16) |
        ((bytes[pos + 7] << 24) >>> 0);
      const dataStart: number = pos + 8;
      const dataEnd: number = dataStart + chunkSize;
      // FourCC === 'EXIF'
      if (c0 === 0x45 && c1 === 0x58 && c2 === 0x49 && c3 === 0x46 && chunkSize >= 8) {
        let tiffStart: number = dataStart;
        if (dataStart + 6 <= len &&
          bytes[dataStart] === 0x45 && bytes[dataStart + 1] === 0x78 &&
          bytes[dataStart + 2] === 0x69 && bytes[dataStart + 3] === 0x66 &&
          bytes[dataStart + 4] === 0x00 && bytes[dataStart + 5] === 0x00) {
          tiffStart = dataStart + 6;
        }
        const availEnd: number = Math.min(dataEnd, len);
        const orient: number = ImageExifOrientation.parseTiffOrientation(bytes, tiffStart, availEnd);
        if (orient >= 1 && orient <= 8) {
          return { orientation: orient, truncatedBeforeScan: false };
        }
        if (dataEnd > len) {
          return { orientation: 0, truncatedBeforeScan: true };
        }
      }
      const nextPos: number = dataEnd + (chunkSize & 1);
      if (nextPos <= pos || nextPos > len) {
        // WebP EXIF chunk 通常位于文件尾部；前部已遇图像帧数据时不再无限重拉
        return { orientation: 0, truncatedBeforeScan: false };
      }
      pos = nextPos;
    }
    return { orientation: 0, truncatedBeforeScan: false };
  }

  private static parsePngExif(bytes: Uint8Array): ExifParseOutcome {
    let pos: number = 8;
    const len: number = bytes.length;
    while (pos + 8 <= len) {
      const chunkLen: number =
        (((bytes[pos] << 24) >>> 0) | (bytes[pos + 1] << 16) | (bytes[pos + 2] << 8) | bytes[pos + 3]);
      const c0: number = bytes[pos + 4];
      const c1: number = bytes[pos + 5];
      const c2: number = bytes[pos + 6];
      const c3: number = bytes[pos + 7];
      // IDAT 或 IEND 后不再扫描
      if ((c0 === 0x49 && c1 === 0x44 && c2 === 0x41 && c3 === 0x54) ||
        (c0 === 0x49 && c1 === 0x45 && c2 === 0x4E && c3 === 0x44)) {
        return { orientation: 0, truncatedBeforeScan: false };
      }
      const dataStart: number = pos + 8;
      const dataEnd: number = dataStart + chunkLen;
      // FourCC === 'eXIf'
      if (c0 === 0x65 && c1 === 0x58 && c2 === 0x49 && c3 === 0x66 && chunkLen >= 8) {
        const availEnd: number = Math.min(dataEnd, len);
        const orient: number = ImageExifOrientation.parseTiffOrientation(bytes, dataStart, availEnd);
        if (orient >= 1 && orient <= 8) {
          return { orientation: orient, truncatedBeforeScan: false };
        }
        if (dataEnd > len) {
          return { orientation: 0, truncatedBeforeScan: true };
        }
      }
      const nextPos: number = dataEnd + 4;
      if (nextPos <= pos || nextPos > len) {
        return { orientation: 0, truncatedBeforeScan: true };
      }
      pos = nextPos;
    }
    return { orientation: 0, truncatedBeforeScan: true };
  }

  private static readU16(bytes: Uint8Array, offset: number, littleEndian: boolean): number {
    if (littleEndian) {
      return bytes[offset] | (bytes[offset + 1] << 8);
    }
    return (bytes[offset] << 8) | bytes[offset + 1];
  }

  private static readU32(bytes: Uint8Array, offset: number, littleEndian: boolean): number {
    if (littleEndian) {
      return (bytes[offset] | (bytes[offset + 1] << 8) | (bytes[offset + 2] << 16) | ((bytes[offset + 3] << 24) >>> 0)) >>> 0;
    }
    return ((((bytes[offset] << 24) >>> 0) | (bytes[offset + 1] << 16) | (bytes[offset + 2] << 8) | bytes[offset + 3])) >>> 0;
  }

  private static parseTiffOrientation(bytes: Uint8Array, tiffStart: number, limitEnd: number): number {
    if (tiffStart + 8 > limitEnd) {
      return 0;
    }
    const b0: number = bytes[tiffStart];
    const b1: number = bytes[tiffStart + 1];
    let littleEndian: boolean = false;
    if (b0 === 0x49 && b1 === 0x49) {
      littleEndian = true; // 'II'
    } else if (b0 === 0x4D && b1 === 0x4D) {
      littleEndian = false; // 'MM'
    } else {
      return 0;
    }
    const magic: number = ImageExifOrientation.readU16(bytes, tiffStart + 2, littleEndian);
    if (magic !== 42) {
      return 0;
    }
    const ifd0Rel: number = ImageExifOrientation.readU32(bytes, tiffStart + 4, littleEndian);
    const ifd0Offset: number = tiffStart + ifd0Rel;
    if (ifd0Offset < tiffStart || ifd0Offset + 2 > limitEnd) {
      return 0;
    }
    const entryCount: number = ImageExifOrientation.readU16(bytes, ifd0Offset, littleEndian);
    const safeCount: number = Math.min(entryCount, 128);
    let entryPos: number = ifd0Offset + 2;
    for (let i = 0; i < safeCount; i++) {
      if (entryPos + 12 > limitEnd) {
        break;
      }
      const tag: number = ImageExifOrientation.readU16(bytes, entryPos, littleEndian);
      if (tag === 0x0112) {
        const type: number = ImageExifOrientation.readU16(bytes, entryPos + 2, littleEndian);
        let val: number = 0;
        if (type === 3) {
          // SHORT (uint16, 2 bytes in value field)
          val = ImageExifOrientation.readU16(bytes, entryPos + 8, littleEndian);
        } else if (type === 4) {
          // LONG (uint32)
          val = ImageExifOrientation.readU32(bytes, entryPos + 8, littleEndian);
        } else if (type === 1) {
          // BYTE
          val = bytes[entryPos + 8];
        }
        if (val >= 1 && val <= 8) {
          return val;
        }
        return 0;
      }
      entryPos += 12;
    }
    return 0;
  }
}
