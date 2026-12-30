import { fileIo, fileUri } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { AppCtx } from '../../common/AppCtx';
import { VideoCardItem } from '../../common/Types';
import { BiliFeedApi, FeedResult } from '../../core/api/BiliFeedApi';
import { BiliHttp, HttpBytesResult } from '../../core/net/BiliHttp';
import {
  collectHomeBgUrls,
  detectHomeBgImageExt,
  normalizeHomeBgImageUrl,
  normalizeHomeBgRelativePath,
  pickRandomHomeBgUrl,
  shouldSwapHomeBgExifAxes
} from './HomeBackgroundRules';

const HOME_BG_SUBDIR: string = 'home_bg';
const LOCAL_PREFIX: string = 'local_';
const RANDOM_PREFIX: string = 'random_';
const MAX_LOCAL_IMAGE_BYTES: number = 24 * 1024 * 1024;
const MAX_RANDOM_IMAGE_BYTES: number = 16 * 1024 * 1024;
const MIN_IMAGE_BYTES: number = 256;
const MAGIC_READ_BYTES: number = 16;

export interface HomeBgPickResult {
  ok: boolean;
  cancelled: boolean;
  relativePath: string;
  errorMsg: string;
}

export interface HomeBgRandomResult {
  ok: boolean;
  relativePath: string;
  sourceUrl: string;
  errorMsg: string;
}

export interface HomeBgImageSize {
  width: number;
  height: number;
}

/**
 * 首页自定义背景媒体管理：
 * - 本地图片：系统 PhotoViewPicker 选图后复制到应用私有 filesDir/home_bg 持久保存，避免临时授权失效；
 * - 随机网络图：从 B 站热门/排行榜公开接口提取封面 URL，随机挑一张下载并缓存到私有目录；
 * - 仅保存 filesDir 相对路径到偏好，渲染时再解析为 file:// URI，兼容重装路径变化并静默降级。
 */
export class HomeBackgroundManager {
  private static lastRandomUrl: string = '';
  private static writeSeq: number = 0;
  private static sizeCache: Map<string, HomeBgImageSize> = new Map<string, HomeBgImageSize>();

  private static filesRoot(): string {
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      return '';
    }
    const base: string = ctx.filesDir !== undefined ? ctx.filesDir : '';
    return base.trim();
  }

  private static imageDir(ensureExists: boolean): string {
    const root: string = HomeBackgroundManager.filesRoot();
    if (root === '') {
      return '';
    }
    const dir: string = root + '/' + HOME_BG_SUBDIR;
    if (ensureExists) {
      try {
        if (!fileIo.accessSync(dir)) {
          fileIo.mkdirSync(dir, true);
        }
      } catch (_e) {
        return '';
      }
    }
    return dir;
  }

  static resolveImageUri(relativePath: string): string {
    const rel: string = normalizeHomeBgRelativePath(relativePath);
    if (rel === '') {
      return '';
    }
    const root: string = HomeBackgroundManager.filesRoot();
    if (root === '') {
      return '';
    }
    const fullPath: string = root + '/' + rel;
    try {
      if (!fileIo.accessSync(fullPath)) {
        return '';
      }
      return fileUri.getUriFromPath(fullPath);
    } catch (_e) {
      return '';
    }
  }

  /**
   * 仅读取私有目录中背景图片头信息并校正 EXIF 旋转后的显示宽高（不解码整图像素，结果按相对路径内存缓存）：
   * 用于首帧精确计算 Cover 溢出尺寸与左右/上下位置偏移，避免等待异步回调引发画面跳变。
   */
  static resolveImageSize(relativePath: string): HomeBgImageSize {
    const rel: string = normalizeHomeBgRelativePath(relativePath);
    if (rel === '') {
      return { width: 0, height: 0 };
    }
    const cached: HomeBgImageSize | undefined = HomeBackgroundManager.sizeCache.get(rel);
    if (cached !== undefined && cached.width > 0 && cached.height > 0) {
      return { width: cached.width, height: cached.height };
    }
    const root: string = HomeBackgroundManager.filesRoot();
    if (root === '') {
      return { width: 0, height: 0 };
    }
    const fullPath: string = root + '/' + rel;
    let imgSrc: image.ImageSource | null = null;
    try {
      if (!fileIo.accessSync(fullPath)) {
        return { width: 0, height: 0 };
      }
      imgSrc = image.createImageSource(fullPath);
      const info: image.ImageInfo = imgSrc.getImageInfoSync(0);
      let w: number = info.size !== undefined ? info.size.width : 0;
      let h: number = info.size !== undefined ? info.size.height : 0;
      if (w > 0 && h > 0 && !rel.toLowerCase().endsWith('.gif')) {
        try {
          const orientRaw: string = imgSrc.getImagePropertySync(image.PropertyKey.ORIENTATION);
          if (shouldSwapHomeBgExifAxes(orientRaw)) {
            const tmp: number = w;
            w = h;
            h = tmp;
          }
        } catch (_oe) {
          // PNG / WebP / BMP 等不含 EXIF Orientation 标签时属正常情况，保持原宽高
        }
      }
      if (Number.isFinite(w) && Number.isFinite(h) && w > 0 && h > 0) {
        if (HomeBackgroundManager.sizeCache.size >= 16) {
          HomeBackgroundManager.sizeCache.clear();
        }
        HomeBackgroundManager.sizeCache.set(rel, { width: w, height: h });
        return { width: w, height: h };
      }
      return { width: 0, height: 0 };
    } catch (_e) {
      return { width: 0, height: 0 };
    } finally {
      if (imgSrc !== null) {
        try {
          void imgSrc.release();
        } catch (_re) {
        }
      }
    }
  }

  private static sniffExtFromPath(path: string): string {
    let file: fileIo.File | null = null;
    try {
      file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      const buf: ArrayBuffer = new ArrayBuffer(MAGIC_READ_BYTES);
      const readLen: number = fileIo.readSync(file.fd, buf);
      if (readLen <= 0) {
        return '';
      }
      const bytes: Uint8Array = new Uint8Array(buf, 0, Math.min(readLen, MAGIC_READ_BYTES));
      return detectHomeBgImageExt(bytes, '');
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

  private static pruneOldFiles(prefix: string, keepFileName: string): void {
    const dir: string = HomeBackgroundManager.imageDir(false);
    if (dir === '') {
      return;
    }
    try {
      const entries: string[] = fileIo.listFileSync(dir);
      for (let i = 0; i < entries.length; i++) {
        const name: string = entries[i];
        if (name !== keepFileName && name.startsWith(prefix)) {
          try {
            fileIo.unlinkSync(dir + '/' + name);
          } catch (_ue) {
          }
        }
      }
    } catch (_e) {
    }
  }

  private static nextStamp(): string {
    HomeBackgroundManager.writeSeq += 1;
    return String(Date.now()) + '_' + String(HomeBackgroundManager.writeSeq);
  }

  private static async writeBytesAtomic(targetPath: string, data: ArrayBuffer): Promise<boolean> {
    const tmpPath: string = targetPath + '.tmp';
    let file: fileIo.File | null = null;
    try {
      file = await fileIo.open(
        tmpPath,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC
      );
      await fileIo.write(file.fd, data);
      await fileIo.close(file.fd);
      file = null;
      await fileIo.rename(tmpPath, targetPath);
      return true;
    } catch (_e) {
      if (file !== null) {
        try {
          await fileIo.close(file.fd);
        } catch (_ce) {
        }
      }
      try {
        fileIo.unlinkSync(tmpPath);
      } catch (_ue) {
      }
      return false;
    }
  }

  static async pickLocalImage(): Promise<HomeBgPickResult> {
    if (HomeBackgroundManager.filesRoot() === '') {
      return { ok: false, cancelled: false, relativePath: '', errorMsg: '应用存储目录尚未就绪，请稍后重试' };
    }
    try {
      const opts: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
      opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      opts.maxSelectNumber = 1;
      const picker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
      const res: photoAccessHelper.PhotoSelectResult = await picker.select(opts);
      if (res.photoUris === undefined || res.photoUris.length === 0) {
        return { ok: true, cancelled: true, relativePath: '', errorMsg: '' };
      }
      const pickedUri: string = res.photoUris[0].trim();
      if (pickedUri === '') {
        return { ok: true, cancelled: true, relativePath: '', errorMsg: '' };
      }
      const dir: string = HomeBackgroundManager.imageDir(true);
      if (dir === '') {
        return { ok: false, cancelled: false, relativePath: '', errorMsg: '无法访问本地存储目录' };
      }
      const tmpPath: string = dir + '/' + LOCAL_PREFIX + HomeBackgroundManager.nextStamp() + '.tmp';
      let srcFile: fileIo.File | null = null;
      let dstFile: fileIo.File | null = null;
      try {
        srcFile = fileIo.openSync(pickedUri, fileIo.OpenMode.READ_ONLY);
        const st: fileIo.Stat = fileIo.statSync(srcFile.fd);
        if (st.size <= MIN_IMAGE_BYTES) {
          fileIo.closeSync(srcFile.fd);
          srcFile = null;
          return { ok: false, cancelled: false, relativePath: '', errorMsg: '所选图片文件为空，请重新选择' };
        }
        if (st.size > MAX_LOCAL_IMAGE_BYTES) {
          fileIo.closeSync(srcFile.fd);
          srcFile = null;
          return { ok: false, cancelled: false, relativePath: '', errorMsg: '所选图片超过 24MB 限制，请换一张较小的图片' };
        }
        dstFile = fileIo.openSync(
          tmpPath,
          fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC
        );
        fileIo.copyFileSync(srcFile.fd, dstFile.fd);
        fileIo.closeSync(srcFile.fd);
        srcFile = null;
        fileIo.closeSync(dstFile.fd);
        dstFile = null;
      } catch (_copyErr) {
        if (srcFile !== null) {
          try {
            fileIo.closeSync(srcFile.fd);
          } catch (_ce) {
          }
        }
        if (dstFile !== null) {
          try {
            fileIo.closeSync(dstFile.fd);
          } catch (_ce2) {
          }
        }
        try {
          fileIo.unlinkSync(tmpPath);
        } catch (_ue) {
        }
        return { ok: false, cancelled: false, relativePath: '', errorMsg: '读取图片失败，请重新选择' };
      }
      const ext: string = HomeBackgroundManager.sniffExtFromPath(tmpPath);
      if (ext === '') {
        try {
          fileIo.unlinkSync(tmpPath);
        } catch (_ue) {
        }
        return {
          ok: false,
          cancelled: false,
          relativePath: '',
          errorMsg: '暂不支持该图片格式，请选择 JPG / PNG / WebP / GIF / BMP / HEIC 图片'
        };
      }
      const fileName: string = LOCAL_PREFIX + HomeBackgroundManager.nextStamp() + ext;
      const finalPath: string = dir + '/' + fileName;
      try {
        fileIo.renameSync(tmpPath, finalPath);
      } catch (_renErr) {
        try {
          fileIo.unlinkSync(tmpPath);
        } catch (_ue) {
        }
        return { ok: false, cancelled: false, relativePath: '', errorMsg: '保存图片失败，请检查存储空间' };
      }
      HomeBackgroundManager.pruneOldFiles(LOCAL_PREFIX, fileName);
      return {
        ok: true,
        cancelled: false,
        relativePath: HOME_BG_SUBDIR + '/' + fileName,
        errorMsg: ''
      };
    } catch (_e) {
      return { ok: false, cancelled: false, relativePath: '', errorMsg: '选择图片失败，请重试' };
    }
  }

  static async refreshRandomWallpaper(): Promise<HomeBgRandomResult> {
    if (HomeBackgroundManager.filesRoot() === '') {
      return { ok: false, relativePath: '', sourceUrl: '', errorMsg: '应用存储目录尚未就绪，请稍后重试' };
    }
    let candidates: string[] = [];
    try {
      const ranking: FeedResult = await BiliFeedApi.fetchRanking(0);
      candidates = collectHomeBgUrls(ranking.items.map((item: VideoCardItem) => item.cover));
      if (candidates.length === 0) {
        const hot: FeedResult = await BiliFeedApi.fetchHot(1, 20);
        candidates = collectHomeBgUrls(hot.items.map((item: VideoCardItem) => item.cover));
      }
    } catch (_e) {
      candidates = [];
    }
    if (candidates.length === 0) {
      return { ok: false, relativePath: '', sourceUrl: '', errorMsg: '暂时无法获取随机网络图片，请检查网络后重试' };
    }
    const sourceUrl: string = normalizeHomeBgImageUrl(
      pickRandomHomeBgUrl(candidates, HomeBackgroundManager.lastRandomUrl)
    );
    if (sourceUrl === '') {
      return { ok: false, relativePath: '', sourceUrl: '', errorMsg: '随机图片地址无效，请稍后重试' };
    }
    let bytesRes: HttpBytesResult;
    try {
      bytesRes = await BiliHttp.getBytes(sourceUrl, {
        '__guest__': '1',
        'accept': 'image/webp,image/png,image/jpeg,image/*,*/*;q=0.8',
        'referer': 'https://www.bilibili.com/'
      });
    } catch (_e) {
      return { ok: false, relativePath: '', sourceUrl: sourceUrl, errorMsg: '随机图片下载失败，请检查网络' };
    }
    if (!bytesRes.ok || bytesRes.data === null) {
      return { ok: false, relativePath: '', sourceUrl: sourceUrl, errorMsg: '随机图片下载失败，请检查网络' };
    }
    const data: ArrayBuffer = bytesRes.data;
    if (data.byteLength <= MIN_IMAGE_BYTES || data.byteLength > MAX_RANDOM_IMAGE_BYTES) {
      return { ok: false, relativePath: '', sourceUrl: sourceUrl, errorMsg: '随机图片体积异常，请重试' };
    }
    const contentType: string = bytesRes.headers['content-type'] !== undefined
      ? bytesRes.headers['content-type']
      : '';
    const bytes: Uint8Array = new Uint8Array(data);
    const ext: string = detectHomeBgImageExt(bytes, contentType);
    if (ext === '') {
      return { ok: false, relativePath: '', sourceUrl: sourceUrl, errorMsg: '随机图片格式不受支持，请重试' };
    }
    const dir: string = HomeBackgroundManager.imageDir(true);
    if (dir === '') {
      return { ok: false, relativePath: '', sourceUrl: sourceUrl, errorMsg: '无法访问本地存储目录' };
    }
    const fileName: string = RANDOM_PREFIX + HomeBackgroundManager.nextStamp() + ext;
    const finalPath: string = dir + '/' + fileName;
    const written: boolean = await HomeBackgroundManager.writeBytesAtomic(finalPath, data);
    if (!written) {
      return { ok: false, relativePath: '', sourceUrl: sourceUrl, errorMsg: '保存随机图片失败，请检查存储空间' };
    }
    HomeBackgroundManager.lastRandomUrl = sourceUrl;
    HomeBackgroundManager.pruneOldFiles(RANDOM_PREFIX, fileName);
    return {
      ok: true,
      relativePath: HOME_BG_SUBDIR + '/' + fileName,
      sourceUrl: sourceUrl,
      errorMsg: ''
    };
  }
}
