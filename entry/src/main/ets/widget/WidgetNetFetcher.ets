import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  normalizeWidgetCoverUrl,
  parseBiliHotSearchForWidget,
  parseBiliPopularForWidget,
  WIDGET_MAX_HOT_ITEMS,
  WIDGET_MAX_POOL_VIDEOS,
  WidgetHotItem,
  WidgetVideoItem
} from './WidgetProtocol';
import { WidgetDataStore } from './WidgetDataStore';

const TAG: string = 'BalaWidgetNet';
const DOMAIN: number = 0x0000;

const WIDGET_WEB_UA: string =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
const WIDGET_APP_UA: string =
  'Mozilla/5.0 BiliDroid/8.43.0 (bbcallen@gmail.com) os/android model/android mobi_app/android build/8430300 channel/master';
const WIDGET_REFERER: string = 'https://www.bilibili.com/';

const CONNECT_TIMEOUT_MS: number = 4000;
const READ_TIMEOUT_MS: number = 4500;
const MIN_IMG_BYTES: number = 256;
const MAX_IMG_BYTES: number = 800 * 1024;

function isValidImageBuffer(buf: ArrayBuffer): boolean {
  if (buf.byteLength < MIN_IMG_BYTES || buf.byteLength > MAX_IMG_BYTES) {
    return false;
  }
  const b: Uint8Array = new Uint8Array(buf);
  if (b[0] === 0xFF && b[1] === 0xD8 && b[2] === 0xFF) {
    return true;
  }
  if (b.length >= 8 && b[0] === 0x89 && b[1] === 0x50 && b[2] === 0x4E && b[3] === 0x47) {
    return true;
  }
  if (b.length >= 12 &&
    b[0] === 0x52 && b[1] === 0x49 && b[2] === 0x46 && b[3] === 0x46 &&
    b[8] === 0x57 && b[9] === 0x45 && b[10] === 0x42 && b[11] === 0x50) {
    return true;
  }
  return false;
}

/**
 * 卡片进程安全网络拉取器（仅依赖 @kit.NetworkKit 与 @kit.CoreFileKit，零违规模块引用）：
 * - 严格遵守 FormExtensionAbility 10 秒存活红线，所有请求均配置紧超时；
 * - 仅拉取无风控/免登录公共接口（全站热门与实时热搜）及轻量 `@480w_300h_1c.jpg` 封面缩略图，
 *   确保即便主应用长期未打开，桌面卡片依然可独立完成「换一换」与周期刷新。
 */
export class WidgetNetFetcher {
  private static async getText(url: string, ua: string = WIDGET_WEB_UA): Promise<string> {
    const req: http.HttpRequest = http.createHttp();
    try {
      const res: http.HttpResponse = await req.request(url, {
        method: http.RequestMethod.GET,
        connectTimeout: CONNECT_TIMEOUT_MS,
        readTimeout: READ_TIMEOUT_MS,
        expectDataType: http.HttpDataType.STRING,
        header: {
          'User-Agent': ua,
          'Referer': WIDGET_REFERER,
          'Accept': 'application/json'
        }
      });
      if (res.responseCode === http.ResponseCode.OK && typeof res.result === 'string') {
        return res.result;
      }
      return '';
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'getText failed code=%{public}d url=%{public}s', err.code ?? -1, url);
      return '';
    } finally {
      try {
        req.destroy();
      } catch (_de) {
      }
    }
  }

  static async fetchPopularVideos(limit: number = WIDGET_MAX_POOL_VIDEOS): Promise<WidgetVideoItem[]> {
    const url: string = 'https://api.bilibili.com/x/web-interface/popular?pn=1&ps=' + String(Math.max(6, limit));
    const txt: string = await WidgetNetFetcher.getText(url, WIDGET_WEB_UA);
    if (txt === '') {
      return [];
    }
    return parseBiliPopularForWidget(txt, limit);
  }

  static async fetchHotSearch(limit: number = WIDGET_MAX_HOT_ITEMS): Promise<WidgetHotItem[]> {
    const cap: number = Math.max(4, Math.min(WIDGET_MAX_HOT_ITEMS, Math.floor(limit)));
    const appTxt: string = await WidgetNetFetcher.getText(
      'https://app.bilibili.com/x/v2/search/trending/ranking?limit=' + String(cap),
      WIDGET_APP_UA
    );
    const appItems: WidgetHotItem[] = parseBiliHotSearchForWidget(appTxt, cap);
    if (appItems.length > 0) {
      return appItems;
    }
    const fallbackTxt: string = await WidgetNetFetcher.getText(
      'https://s.search.bilibili.com/main/hotword?limit=' + String(cap),
      WIDGET_WEB_UA
    );
    return parseBiliHotSearchForWidget(fallbackTxt, cap);
  }

  static async downloadSingleCover(ctx: common.Context, video: WidgetVideoItem): Promise<boolean> {
    if (video.bvid === '' || video.coverUrl === '') {
      return false;
    }
    if (WidgetDataStore.hasCachedCover(ctx, video.bvid)) {
      return true;
    }
    const dir: string = WidgetDataStore.coverDir(ctx);
    if (!WidgetDataStore.ensureDir(dir)) {
      return false;
    }
    const targetUrl: string = normalizeWidgetCoverUrl(video.coverUrl);
    if (targetUrl === '') {
      return false;
    }
    const finalPath: string = WidgetDataStore.coverFilePath(ctx, video.bvid);
    const tmpPath: string = finalPath + '.' + String(Date.now()) + '.tmp';
    const req: http.HttpRequest = http.createHttp();
    let f: fileIo.File | null = null;
    try {
      const res: http.HttpResponse = await req.request(targetUrl, {
        method: http.RequestMethod.GET,
        connectTimeout: CONNECT_TIMEOUT_MS,
        readTimeout: READ_TIMEOUT_MS,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        header: {
          'User-Agent': WIDGET_WEB_UA,
          'Referer': WIDGET_REFERER
        }
      });
      if (res.responseCode !== http.ResponseCode.OK || !(res.result instanceof ArrayBuffer)) {
        return false;
      }
      const buf: ArrayBuffer = res.result as ArrayBuffer;
      if (!isValidImageBuffer(buf)) {
        return false;
      }
      f = fileIo.openSync(tmpPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(f.fd, buf);
      fileIo.closeSync(f);
      f = null;
      fileIo.renameSync(tmpPath, finalPath);
      return true;
    } catch (e) {
      const err: BusinessError = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'cover download failed bvid=%{public}s code=%{public}d', video.bvid, err.code ?? -1);
      if (f !== null) {
        try {
          fileIo.closeSync(f);
        } catch (_ce) {
        }
      }
      try {
        fileIo.unlinkSync(tmpPath);
      } catch (_ue) {
      }
      return false;
    } finally {
      try {
        req.destroy();
      } catch (_de) {
      }
    }
  }

  static async downloadCoversForVideos(
    ctx: common.Context,
    videos: WidgetVideoItem[],
    maxCount: number = 3
  ): Promise<number> {
    const cap: number = Math.min(videos.length, Math.max(1, maxCount));
    const tasks: Array<Promise<boolean>> = [];
    for (let i = 0; i < cap; i++) {
      tasks.push(WidgetNetFetcher.downloadSingleCover(ctx, videos[i]));
    }
    const results: boolean[] = await Promise.all(tasks);
    let okCount: number = 0;
    for (let i = 0; i < results.length; i++) {
      if (results[i]) {
        okCount += 1;
      }
    }
    return okCount;
  }
}
