import { image } from '@kit.ImageKit';
import { VideoShotInfo } from '../../common/Types';
import { BiliHttp, HttpBytesResult } from '../net/BiliHttp';

export interface VideoShotFrameLoc {
  frameIdx: number;
  sheetIdx: number;
  sheetUrl: string;
  col: number;
  row: number;
  cols: number;
  rows: number;
  nextSheetUrl: string;
}

interface DecodedShotSheet {
  url: string;
  pixelMap: image.PixelMap;
  width: number;
  height: number;
  cols: number;
  rows: number;
}

interface DeferredReleaseJob {
  timerId: number;
  frames: image.PixelMap[];
}

/**
 * 根据目标时间（毫秒）计算 B 站视频雪碧图中的目标分片与精确行列坐标。
 */
export function resolveVideoShotFrame(shot: VideoShotInfo | null, ms: number): VideoShotFrameLoc | null {
  if (shot === null || shot.images.length === 0 || shot.indexSec.length === 0) {
    return null;
  }
  const cols: number = Math.max(1, Math.floor(shot.imgXLen));
  const rows: number = Math.max(1, Math.floor(shot.imgYLen));
  const perSheet: number = cols * rows;
  const maxFrames: number = Math.min(shot.indexSec.length, shot.images.length * perSheet);
  if (maxFrames <= 0) {
    return null;
  }
  const sec: number = Number.isFinite(ms) && ms > 0 ? (ms / 1000) : 0;
  let frameIdx: number = 0;
  for (let i = 0; i < maxFrames; i++) {
    if (shot.indexSec[i] <= sec) {
      frameIdx = i;
    } else {
      break;
    }
  }
  const sheetIdx: number = Math.min(shot.images.length - 1, Math.floor(frameIdx / perSheet));
  const localIdx: number = frameIdx - sheetIdx * perSheet;
  const col: number = localIdx % cols;
  const row: number = Math.min(rows - 1, Math.floor(localIdx / cols));
  const sheetUrl: string = shot.images[sheetIdx];
  if (sheetUrl === '') {
    return null;
  }
  const nextSheetUrl: string = (localIdx >= Math.max(0, perSheet - 10) && sheetIdx + 1 < shot.images.length)
    ? shot.images[sheetIdx + 1]
    : '';
  return {
    frameIdx: frameIdx,
    sheetIdx: sheetIdx,
    sheetUrl: sheetUrl,
    col: col,
    row: row,
    cols: cols,
    rows: rows,
    nextSheetUrl: nextSheetUrl
  };
}

function safeReleasePixelMap(pm: image.PixelMap | null | undefined): void {
  if (pm === null || pm === undefined) {
    return;
  }
  try {
    void pm.release();
  } catch (_e) {
  }
}

/**
 * 进度条拖拽预览雪碧图解码与单帧裁剪缓存：
 * - 按需通过 BiliHttp 下载雪碧图（自动携带合法 Referer/UA），将 4800x2700 超大雪碧图安全降采样解码，避免显存/内存峰值；
 * - 从已解码的雪碧图 PixelMap 同步切出当前时间对应的单格小图 PixelMap，供 Image 组件零闪烁、零越界精准展示；
 * - 维护双层有界 LRU 缓存（最多 2 张整图 + 12 帧单格），并在切集/离页时安全释放全部原生 PixelMap 内存。
 */
export class VideoShotCache {
  private static readonly MAX_SHEETS: number = 2;
  private static readonly MAX_FRAMES: number = 12;
  private static readonly MAX_DECODE_W: number = 1920;
  private static readonly MAX_DECODE_H: number = 1440;
  private static readonly FAIL_COOLDOWN_MS: number = 5000;

  private sheets: Map<string, DecodedShotSheet> = new Map<string, DecodedShotSheet>();
  private frames: Map<string, image.PixelMap> = new Map<string, image.PixelMap>();
  private inFlight: Map<string, Promise<DecodedShotSheet | null>> = new Map<string, Promise<DecodedShotSheet | null>>();
  private failedUntil: Map<string, number> = new Map<string, number>();
  private deferredJobs: DeferredReleaseJob[] = [];
  private activeFrameKey: string = '';
  private gen: number = 0;

  private frameCacheKey(loc: VideoShotFrameLoc): string {
    return loc.sheetUrl + '#' + String(loc.col) + 'x' + String(loc.row);
  }

  hasSheet(sheetUrl: string): boolean {
    return sheetUrl !== '' && this.sheets.has(sheetUrl);
  }

  isFailed(sheetUrl: string): boolean {
    if (sheetUrl === '') {
      return true;
    }
    const until: number | undefined = this.failedUntil.get(sheetUrl);
    if (until === undefined) {
      return false;
    }
    if (Date.now() >= until) {
      this.failedUntil.delete(sheetUrl);
      return false;
    }
    return true;
  }

  /**
   * 同步获取目标单帧 PixelMap（命中帧缓存或由已缓存雪碧图立即切帧）；若整图尚未下载解码则返回 null。
   */
  getFrameSync(loc: VideoShotFrameLoc): image.PixelMap | null {
    const key: string = this.frameCacheKey(loc);
    const cachedFrame: image.PixelMap | undefined = this.frames.get(key);
    if (cachedFrame !== undefined) {
      this.frames.delete(key);
      this.frames.set(key, cachedFrame);
      this.activeFrameKey = key;
      return cachedFrame;
    }
    const sheet: DecodedShotSheet | undefined = this.sheets.get(loc.sheetUrl);
    if (sheet === undefined) {
      return null;
    }
    // 刷新整图 LRU 位置
    this.sheets.delete(loc.sheetUrl);
    this.sheets.set(loc.sheetUrl, sheet);

    const sliced: image.PixelMap | null = this.sliceCellSync(sheet, loc.col, loc.row);
    if (sliced === null) {
      return null;
    }
    this.frames.set(key, sliced);
    this.activeFrameKey = key;
    this.evictOldFrames();
    return sliced;
  }

  /**
   * 异步下载并解码指定雪碧图分片（同 URL 并发去重，受代际号保护防止切集串图与泄漏）。
   */
  ensureSheet(sheetUrl: string, shot: VideoShotInfo): Promise<boolean> {
    if (sheetUrl === '' || this.isFailed(sheetUrl)) {
      return Promise.resolve(false);
    }
    if (this.sheets.has(sheetUrl)) {
      return Promise.resolve(true);
    }
    const existing: Promise<DecodedShotSheet | null> | undefined = this.inFlight.get(sheetUrl);
    if (existing !== undefined) {
      return existing.then((s: DecodedShotSheet | null) => s !== null);
    }
    const reqGen: number = this.gen;
    const task: Promise<DecodedShotSheet | null> = this.downloadAndDecodeSheet(sheetUrl, shot, reqGen)
      .then((decoded: DecodedShotSheet | null) => {
        if (this.inFlight.get(sheetUrl) === task) {
          this.inFlight.delete(sheetUrl);
        }
        if (decoded === null) {
          if (reqGen === this.gen) {
            this.failedUntil.set(sheetUrl, Date.now() + VideoShotCache.FAIL_COOLDOWN_MS);
          }
          return null;
        }
        if (reqGen !== this.gen) {
          safeReleasePixelMap(decoded.pixelMap);
          return null;
        }
        this.failedUntil.delete(sheetUrl);
        this.putSheet(decoded);
        return decoded;
      });
    this.inFlight.set(sheetUrl, task);
    return task.then((s: DecodedShotSheet | null) => s !== null);
  }

  /**
   * 清空缓存并释放原生 PixelMap。
   * 页面仍在展示时传 deferFrameRelease=true，延迟 120ms 释放旧单帧避免 ArkUI 渲染管线读到已释放位图；
   * 离页销毁时传 false 立即回收全部资源。
   */
  clear(deferFrameRelease: boolean): void {
    this.gen += 1;
    this.inFlight.clear();
    this.failedUntil.clear();
    this.activeFrameKey = '';

    this.sheets.forEach((sheet: DecodedShotSheet) => {
      safeReleasePixelMap(sheet.pixelMap);
    });
    this.sheets.clear();

    const staleFrames: image.PixelMap[] = [];
    this.frames.forEach((pm: image.PixelMap) => {
      staleFrames.push(pm);
    });
    this.frames.clear();

    if (!deferFrameRelease) {
      for (let i = 0; i < this.deferredJobs.length; i++) {
        const job: DeferredReleaseJob = this.deferredJobs[i];
        clearTimeout(job.timerId);
        for (let j = 0; j < job.frames.length; j++) {
          safeReleasePixelMap(job.frames[j]);
        }
      }
      this.deferredJobs = [];
      for (let i = 0; i < staleFrames.length; i++) {
        safeReleasePixelMap(staleFrames[i]);
      }
      return;
    }

    this.scheduleDeferredRelease(staleFrames);
  }

  private scheduleDeferredRelease(frames: image.PixelMap[]): void {
    if (frames.length === 0) {
      return;
    }
    const job: DeferredReleaseJob = { timerId: -1, frames: frames };
    job.timerId = setTimeout(() => {
      for (let i = 0; i < job.frames.length; i++) {
        safeReleasePixelMap(job.frames[i]);
      }
      const idx: number = this.deferredJobs.indexOf(job);
      if (idx >= 0) {
        this.deferredJobs.splice(idx, 1);
      }
    }, 120);
    this.deferredJobs.push(job);
  }

  private putSheet(sheet: DecodedShotSheet): void {
    const old: DecodedShotSheet | undefined = this.sheets.get(sheet.url);
    if (old !== undefined) {
      safeReleasePixelMap(old.pixelMap);
      this.sheets.delete(sheet.url);
    }
    this.sheets.set(sheet.url, sheet);
    while (this.sheets.size > VideoShotCache.MAX_SHEETS) {
      const firstIter = this.sheets.keys().next();
      if (firstIter.done) {
        break;
      }
      const oldestKey: string = firstIter.value;
      const evicted: DecodedShotSheet | undefined = this.sheets.get(oldestKey);
      this.sheets.delete(oldestKey);
      if (evicted !== undefined) {
        safeReleasePixelMap(evicted.pixelMap);
      }
    }
  }

  private evictOldFrames(): void {
    if (this.frames.size <= VideoShotCache.MAX_FRAMES) {
      return;
    }
    const keys: string[] = Array.from(this.frames.keys());
    const evicted: image.PixelMap[] = [];
    for (let i = 0; i < keys.length && this.frames.size > VideoShotCache.MAX_FRAMES; i++) {
      const k: string = keys[i];
      if (k === this.activeFrameKey) {
        continue;
      }
      const pm: image.PixelMap | undefined = this.frames.get(k);
      this.frames.delete(k);
      if (pm !== undefined) {
        evicted.push(pm);
      }
    }
    this.scheduleDeferredRelease(evicted);
  }

  private sliceCellSync(sheet: DecodedShotSheet, col: number, row: number): image.PixelMap | null {
    if (sheet.width <= 0 || sheet.height <= 0 || sheet.cols <= 0 || sheet.rows <= 0) {
      return null;
    }
    const safeCol: number = Math.max(0, Math.min(sheet.cols - 1, col));
    const safeRow: number = Math.max(0, Math.min(sheet.rows - 1, row));
    const x: number = Math.floor((safeCol * sheet.width) / sheet.cols);
    const y: number = Math.floor((safeRow * sheet.height) / sheet.rows);
    const nextX: number = Math.floor(((safeCol + 1) * sheet.width) / sheet.cols);
    const nextY: number = Math.floor(((safeRow + 1) * sheet.height) / sheet.rows);
    const w: number = Math.max(1, Math.min(sheet.width - x, nextX - x));
    const h: number = Math.max(1, Math.min(sheet.height - y, nextY - y));
    if (x < 0 || y < 0 || x + w > sheet.width || y + h > sheet.height) {
      return null;
    }
    try {
      const buf: ArrayBuffer = new ArrayBuffer(w * h * 4);
      const area: image.PositionArea = {
        pixels: buf,
        offset: 0,
        stride: w * 4,
        region: {
          x: x,
          y: y,
          size: { width: w, height: h }
        }
      };
      sheet.pixelMap.readPixelsSync(area);
      const initOpts: image.InitializationOptions = {
        size: { width: w, height: h },
        srcPixelFormat: image.PixelMapFormat.BGRA_8888,
        pixelFormat: image.PixelMapFormat.BGRA_8888,
        alphaType: image.AlphaType.OPAQUE,
        editable: false
      };
      return image.createPixelMapSync(buf, initOpts);
    } catch (_e) {
      return null;
    }
  }

  private async downloadAndDecodeSheet(
    sheetUrl: string,
    shot: VideoShotInfo,
    reqGen: number
  ): Promise<DecodedShotSheet | null> {
    const headers: Record<string, string> = {
      '__guest__': '1',
      'accept': 'image/jpeg,image/webp,image/png,image/*,*/*;q=0.8'
    };
    const res: HttpBytesResult = await BiliHttp.getBytes(sheetUrl, headers);
    if (reqGen !== this.gen || !res.ok || res.data === null || res.data.byteLength <= 0) {
      return null;
    }
    let imgSrc: image.ImageSource | null = null;
    try {
      imgSrc = image.createImageSource(res.data);
      const info: image.ImageInfo = await imgSrc.getImageInfo();
      if (reqGen !== this.gen) {
        return null;
      }
      const origW: number = info.size.width;
      const origH: number = info.size.height;
      if (origW <= 0 || origH <= 0) {
        return null;
      }
      const cols: number = Math.max(1, Math.floor(shot.imgXLen));
      const nominalRows: number = Math.max(1, Math.floor(shot.imgYLen));
      let rows: number = nominalRows;
      // 若偶发末张雪碧图被裁剪掉底部空行，依据单格宽高比自动反推真实行数，避免纵向拉伸错位
      if (shot.imgXSize > 0 && shot.imgYSize > 0) {
        const estCellH: number = (origW / cols) * (shot.imgYSize / shot.imgXSize);
        if (estCellH > 0) {
          const derivedRows: number = Math.round(origH / estCellH);
          if (derivedRows >= 1 && derivedRows <= nominalRows &&
            Math.abs(origH - derivedRows * estCellH) <= estCellH * 0.15) {
            rows = derivedRows;
          }
        }
      }

      const scaleW: number = origW > VideoShotCache.MAX_DECODE_W ? (VideoShotCache.MAX_DECODE_W / origW) : 1;
      const scaleH: number = origH > VideoShotCache.MAX_DECODE_H ? (VideoShotCache.MAX_DECODE_H / origH) : 1;
      const scale: number = Math.min(1, scaleW, scaleH);
      const decodeOpts: image.DecodingOptions = {
        editable: true,
        desiredPixelFormat: image.PixelMapFormat.BGRA_8888
      };
      if (scale < 1) {
        const origCellW: number = origW / cols;
        const origCellH: number = origH / rows;
        const targetCellW: number = Math.max(16, Math.floor(origCellW * scale));
        const targetCellH: number = Math.max(16, Math.round(targetCellW * (origCellH / origCellW)));
        decodeOpts.desiredSize = {
          width: targetCellW * cols,
          height: targetCellH * rows
        };
      }
      const pm: image.PixelMap = await imgSrc.createPixelMap(decodeOpts);
      if (reqGen !== this.gen) {
        safeReleasePixelMap(pm);
        return null;
      }
      const pmInfo: image.ImageInfo = pm.getImageInfoSync();
      if (pmInfo.size.width <= 0 || pmInfo.size.height <= 0) {
        safeReleasePixelMap(pm);
        return null;
      }
      return {
        url: sheetUrl,
        pixelMap: pm,
        width: pmInfo.size.width,
        height: pmInfo.size.height,
        cols: cols,
        rows: rows
      };
    } catch (_e) {
      return null;
    } finally {
      if (imgSrc !== null) {
        try {
          await imgSrc.release();
        } catch (_e) {
        }
      }
    }
  }
}
