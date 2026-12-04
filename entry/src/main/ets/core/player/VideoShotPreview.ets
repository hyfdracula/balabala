import { common2D, drawing } from '@kit.ArkGraphics2D';
import { LengthMetricsUnit } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { DiagLog } from '../../common/DiagLog';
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

export interface DecodedShotSheet {
  url: string;
  pixelMap: image.PixelMap;
  width: number;
  height: number;
  cols: number;
  rows: number;
}

interface DeferredReleaseJob {
  timerId: number;
  sheets: image.PixelMap[];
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
 * 进度条拖拽预览雪碧图解码缓存：
 * - 通过 BiliHttp 按需下载雪碧图（自动携带合法 Referer/UA），以鸿蒙默认原生格式做安全限宽解码；
 * - 完全不依赖 readPixelsSync / BGRA 手动拷像素 / editable 位图，避免 DMA 步幅与通道反转问题；
 * - 维护有界 LRU（最多 3 张整图），并在淘汰、切集与离页时安全延迟/立即释放原生 PixelMap 内存。
 */
export class VideoShotCache {
  private static readonly MAX_SHEETS: number = 3;
  private static readonly MAX_DECODE_W: number = 1920;
  private static readonly MAX_DECODE_H: number = 1440;
  private static readonly FAIL_COOLDOWN_MS: number = 5000;

  private sheets: Map<string, DecodedShotSheet> = new Map<string, DecodedShotSheet>();
  private inFlight: Map<string, Promise<DecodedShotSheet | null>> = new Map<string, Promise<DecodedShotSheet | null>>();
  private failedUntil: Map<string, number> = new Map<string, number>();
  private deferredJobs: DeferredReleaseJob[] = [];
  private activeSheetUrl: string = '';
  private gen: number = 0;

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

  /** 同步获取已解码整图并刷新 LRU；若尚未就绪则返回 null。 */
  getSheetSync(sheetUrl: string): DecodedShotSheet | null {
    if (sheetUrl === '') {
      return null;
    }
    const sheet: DecodedShotSheet | undefined = this.sheets.get(sheetUrl);
    if (sheet === undefined) {
      return null;
    }
    this.sheets.delete(sheetUrl);
    this.sheets.set(sheetUrl, sheet);
    this.activeSheetUrl = sheetUrl;
    return sheet;
  }

  /** 异步下载并解码指定雪碧图分片（同 URL 并发去重，受代际号保护防止切集串图与泄漏）。 */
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
   * 页面仍在展示时传 deferRelease=true，延迟 200ms 释放避免 GPU 渲染管线正在采样旧整图；
   * 离页销毁时传 false 立即回收全部资源。
   */
  clear(deferRelease: boolean): void {
    this.gen += 1;
    this.inFlight.clear();
    this.failedUntil.clear();
    this.activeSheetUrl = '';

    const staleSheets: image.PixelMap[] = [];
    this.sheets.forEach((sheet: DecodedShotSheet) => {
      staleSheets.push(sheet.pixelMap);
    });
    this.sheets.clear();

    if (!deferRelease) {
      for (let i = 0; i < this.deferredJobs.length; i++) {
        const job: DeferredReleaseJob = this.deferredJobs[i];
        clearTimeout(job.timerId);
        for (let j = 0; j < job.sheets.length; j++) {
          safeReleasePixelMap(job.sheets[j]);
        }
      }
      this.deferredJobs = [];
      for (let i = 0; i < staleSheets.length; i++) {
        safeReleasePixelMap(staleSheets[i]);
      }
      return;
    }

    this.scheduleDeferredRelease(staleSheets);
  }

  private scheduleDeferredRelease(list: image.PixelMap[]): void {
    if (list.length === 0) {
      return;
    }
    const job: DeferredReleaseJob = { timerId: -1, sheets: list };
    job.timerId = setTimeout(() => {
      for (let i = 0; i < job.sheets.length; i++) {
        safeReleasePixelMap(job.sheets[i]);
      }
      const idx: number = this.deferredJobs.indexOf(job);
      if (idx >= 0) {
        this.deferredJobs.splice(idx, 1);
      }
    }, 200);
    this.deferredJobs.push(job);
  }

  private putSheet(sheet: DecodedShotSheet): void {
    const old: DecodedShotSheet | undefined = this.sheets.get(sheet.url);
    if (old !== undefined) {
      this.sheets.delete(sheet.url);
      this.scheduleDeferredRelease([old.pixelMap]);
    }
    this.sheets.set(sheet.url, sheet);
    if (this.sheets.size <= VideoShotCache.MAX_SHEETS) {
      return;
    }
    const keys: string[] = Array.from(this.sheets.keys());
    const evicted: image.PixelMap[] = [];
    for (let i = 0; i < keys.length && this.sheets.size > VideoShotCache.MAX_SHEETS; i++) {
      const k: string = keys[i];
      if (k === this.activeSheetUrl || k === sheet.url) {
        continue;
      }
      const item: DecodedShotSheet | undefined = this.sheets.get(k);
      this.sheets.delete(k);
      if (item !== undefined) {
        evicted.push(item.pixelMap);
      }
    }
    this.scheduleDeferredRelease(evicted);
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
    if (reqGen !== this.gen) {
      return null;
    }
    if (!res.ok || res.data === null || res.data.byteLength <= 0) {
      DiagLog.record('SHOT', 'fetch fail ' + DiagLog.cleanUrl(sheetUrl) + ' http=' + String(res.statusCode));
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
      let pm: image.PixelMap | null = null;
      if (scale < 1) {
        const origCellW: number = origW / cols;
        const origCellH: number = origH / rows;
        const targetCellW: number = Math.max(16, Math.floor(origCellW * scale));
        const targetCellH: number = Math.max(16, Math.round(targetCellW * (origCellH / origCellW)));
        const decodeOpts: image.DecodingOptions = {
          desiredSize: {
            width: targetCellW * cols,
            height: targetCellH * rows
          }
        };
        try {
          pm = await imgSrc.createPixelMap(decodeOpts);
        } catch (_eDown) {
          pm = await imgSrc.createPixelMap();
        }
      } else {
        pm = await imgSrc.createPixelMap();
      }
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
    } catch (e) {
      DiagLog.record('SHOT', 'decode fail ' + DiagLog.cleanUrl(sheetUrl) + ' err=' + String(e));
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

/**
 * 硬件加速单帧雪碧图预览画布：
 * - 基于 DrawingRenderingContext(LengthMetricsUnit.PX) + drawing.Canvas.drawImageRectWithSrc(STRICT)，
 *   源矩形与目标矩形均为精确物理像素坐标，无 API 18 vp/px 单位歧义、无 readPixels 步幅/偏色风险、无相邻格渗色；
 * - 每次挂载持有独立渲染上下文，彻底杜绝条件渲染切换导致的 Canvas 上下文冲突。
 */
@Component
export struct VideoShotPreviewCanvas {
  cache: VideoShotCache = new VideoShotCache();
  @Prop @Watch('redraw') sheetUrl: string = '';
  @Prop @Watch('redraw') col: number = 0;
  @Prop @Watch('redraw') row: number = 0;
  @Prop @Watch('redraw') renderRev: number = 0;
  @Prop boxW: number = 128;
  @Prop boxH: number = 72;

  private drawCtx: DrawingRenderingContext = new DrawingRenderingContext(LengthMetricsUnit.PX);
  private ready: boolean = false;

  private redraw(): void {
    if (!this.ready || this.sheetUrl === '') {
      return;
    }
    const sheet: DecodedShotSheet | null = this.cache.getSheetSync(this.sheetUrl);
    if (sheet === null || sheet.width <= 0 || sheet.height <= 0 || sheet.cols <= 0 || sheet.rows <= 0) {
      return;
    }
    let dstW: number = this.drawCtx.size.width;
    let dstH: number = this.drawCtx.size.height;
    if (!Number.isFinite(dstW) || dstW <= 0 || !Number.isFinite(dstH) || dstH <= 0) {
      dstW = this.getUIContext().vp2px(this.boxW);
      dstH = this.getUIContext().vp2px(this.boxH);
    }
    if (dstW <= 0 || dstH <= 0) {
      return;
    }
    const safeCol: number = Math.max(0, Math.min(sheet.cols - 1, this.col));
    const safeRow: number = Math.max(0, Math.min(sheet.rows - 1, this.row));
    const sx: number = Math.floor((safeCol * sheet.width) / sheet.cols);
    const sy: number = Math.floor((safeRow * sheet.height) / sheet.rows);
    const nextX: number = Math.floor(((safeCol + 1) * sheet.width) / sheet.cols);
    const nextY: number = Math.floor(((safeRow + 1) * sheet.height) / sheet.rows);
    const sw: number = Math.max(1, Math.min(sheet.width - sx, nextX - sx));
    const sh: number = Math.max(1, Math.min(sheet.height - sy, nextY - sy));
    const srcRect: common2D.Rect = {
      left: sx,
      top: sy,
      right: sx + sw,
      bottom: sy + sh
    };
    const dstRect: common2D.Rect = {
      left: 0,
      top: 0,
      right: dstW,
      bottom: dstH
    };
    try {
      const bgColor: common2D.Color = { alpha: 255, red: 17, green: 17, blue: 17 };
      const sampling: drawing.SamplingOptions = new drawing.SamplingOptions(drawing.FilterMode.FILTER_MODE_LINEAR);
      this.drawCtx.canvas.clear(bgColor);
      this.drawCtx.canvas.drawImageRectWithSrc(
        sheet.pixelMap,
        srcRect,
        dstRect,
        sampling,
        drawing.SrcRectConstraint.STRICT
      );
      this.drawCtx.invalidate();
    } catch (e) {
      DiagLog.record('SHOT', 'draw fail: ' + String(e));
    }
  }

  build() {
    Stack() {
      Canvas(this.drawCtx)
        .width('100%')
        .height('100%')
        .onReady(() => {
          this.ready = true;
          this.redraw();
        })
        .onAreaChange(() => {
          if (this.ready) {
            this.redraw();
          }
        })
    }
    .width(this.boxW)
    .height(this.boxH)
    .borderRadius(8)
    .clip(true)
    .backgroundColor('#FF111111')
    .border({ width: 1, color: '#66FFFFFF' })
  }
}
