import { curves } from '@kit.ArkUI';
import {
  BigImageCompleteSizeResult,
  resolveBigImageMainCompleteSize,
  resolveBigImageThumbCompleteSize,
  shouldApplyBigImageThumbSize
} from './BigImageSizeRules';
import {
  isNonEmptyBigImageUrl,
  normalizeBigImageUrl,
  resolveBigImagePaneTargetUrl
} from './BigImageViewerRules';
import { Format } from './Format';
import { Haptics } from './Haptics';
import { HeroRectVp, HeroTransition } from './HeroTransition';
import { ImageExifOrientation } from './ImageExifOrientation';
import {
  canTriggerBigImageCanvasLongPress,
  IMAGE_CANVAS_LONG_PRESS_DURATION_MS
} from './ImageSaveRules';
import { Motion } from './Motion';

const ZOOM_MIN: number = 1.0;
const ZOOM_MAX: number = 5.0;
const ZOOM_LONG_MAX: number = 14.0;
const ZOOM_ACTIVE_EPS: number = 1.02;
const ZOOM_SNAP_RESET_EPS: number = 1.05;
const ZOOM_RUBBER_MIN: number = 0.75;
const PAN_RUBBER_MAX_VP: number = 48;
const FLING_CURVE: ICurve = curves.cubicBezierCurve(0.16, 0.84, 0.32, 1.0);

interface PanBounds {
  maxX: number;
  minY: number;
  maxY: number;
}

/**
 * 全屏大图可缩放画布组件：
 * - 渐进式高清/原图加载：先零闪烁呈现已缓存缩略图底图，同时叠加加载目标清晰度（原图 / 高清 / 省流），
 *   加载失败时按 原图 -> 高清 -> 缩略图 自动逐级回退，解码完成后卸载底图以避免透明 PNG / 动图 GIF 透底；
 * - 全手势无冲突交互：双指以指心为锚点捏合缩放（1x~5x 含边界阻尼回弹）、双击定向放大/还原（长图自动贴宽）、
 *   放大态单指全方向平移与惯性滑行；未放大时主动拒绝自定义 Pan，完整释放左右滑切图与下拉关闭手势。
 */
@Component
export struct BigImageZoomPane {
  @Prop @Watch('onSourceOrQualityChange') thumbUrl: string = '';
  @Prop @Watch('onSourceOrQualityChange') quality: string = 'orig';
  @Prop slideIndex: number = 0;
  @Prop @Watch('onActiveChange') activeIndex: number = 0;
  @Prop @Watch('onViewportResize') viewW: number = 390;
  @Prop @Watch('onViewportResize') viewH: number = 844;
  @Prop @Watch('onViewportResize') topChromeInset: number = 0;
  @Prop @Watch('onViewportResize') bottomChromeInset: number = 0;
  @Prop @Watch('onResetSeqChange') resetSeq: number = 0;
  @Prop disabled: boolean = false;

  onDecodedSize: (idx: number, natW: number, natH: number) => void = () => {};
  onZoomChange: (idx: number, zoomed: boolean, scale: number) => void = () => {};
  onPinchStateChange: (idx: number, pinching: boolean) => void = () => {};
  onPanStateChange: (idx: number, panning: boolean, panY: number, vertPanned: boolean) => void = () => {};
  onLoadingStateChange: (idx: number, loading: boolean, degraded: boolean) => void = () => {};
  onSingleTap: () => void = () => {};
  onLongPress: () => void = () => {};

  @State private zoomScale: number = 1;
  @State private panX: number = 0;
  @State private panY: number = 0;
  @State private resolvedUrl: string = '';
  @State private resolvedOrient: ImageRotateOrientation = ImageRotateOrientation.UP;
  @State private orientReady: boolean = true;
  @State private hdLoaded: boolean = false;
  @State private fallbackLevel: number = 0;

  private natW: number = 0;
  private natH: number = 0;
  private isPinching: boolean = false;
  private isPanning: boolean = false;
  private pinchStartScale: number = 1;
  private pinchImgLocalX: number = 0;
  private pinchImgLocalY: number = 0;
  private pinchHitEdge: boolean = false;
  private panStartX: number = 0;
  private panStartY: number = 0;
  private lastPinchEndAt: number = 0;
  private lastPanEndAt: number = 0;
  private lastReportedZoomed: boolean = false;
  private lastReportedScaleTenths: number = 10;
  private lastReportedPanning: boolean = false;
  private lastReportedVertPanned: boolean = false;
  private lastReportedPanYInt: number = 0;
  private touchDownX: number = 0;
  private touchDownY: number = 0;
  private touchMovedTooFar: boolean = false;
  private panOrPinchInTouch: boolean = false;
  private longPressInTouch: boolean = false;
  private lastLongPressAt: number = 0;
  private loadedUrls: Set<string> = new Set<string>();
  private loadSeq: number = 0;
  private loadingHintActive: boolean = false;
  private loadingHintTimer: number = -1;
  private pendingTimers: number[] = [];
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.fallbackLevel = 0;
    this.syncTargetUrl();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.clearAllTimers();
    if (this.isPinching) {
      this.isPinching = false;
      this.onPinchStateChange(this.slideIndex, false);
    }
    if (this.isPanning) {
      this.isPanning = false;
      this.reportPanState(true);
    }
  }

  private clearLoadingHintTimer(): void {
    if (this.loadingHintTimer >= 0) {
      clearTimeout(this.loadingHintTimer);
      this.loadingHintTimer = -1;
    }
  }

  private clearAllTimers(): void {
    this.clearLoadingHintTimer();
    for (let i = 0; i < this.pendingTimers.length; i++) {
      clearTimeout(this.pendingTimers[i]);
    }
    this.pendingTimers = [];
  }

  private deferRun(fn: () => void): void {
    const id: number = setTimeout(() => {
      const idx: number = this.pendingTimers.indexOf(id);
      if (idx >= 0) {
        this.pendingTimers.splice(idx, 1);
      }
      if (!this.disposed) {
        fn();
      }
    }, 0);
    this.pendingTimers.push(id);
  }

  private safeViewW(): number {
    return Number.isFinite(this.viewW) && this.viewW > 100 ? this.viewW : HeroTransition.currentWinW();
  }

  private safeViewH(): number {
    return Number.isFinite(this.viewH) && this.viewH > 100 ? this.viewH : HeroTransition.currentWinH();
  }

  private safeThumbUrl(): string {
    return normalizeBigImageUrl(this.thumbUrl);
  }

  private resolveTargetUrl(): string {
    return resolveBigImagePaneTargetUrl(
      this.thumbUrl,
      this.quality,
      this.fallbackLevel,
      (raw: string, q: string): string => Format.bigImgUrl(raw, q)
    );
  }

  private shouldShowThumbUnderlay(): boolean {
    const thumb: string = this.safeThumbUrl();
    const resolved: string = normalizeBigImageUrl(this.resolvedUrl);
    return thumb !== '' &&
      resolved !== '' &&
      resolved !== thumb &&
      !this.hdLoaded;
  }

  private notifyLoadingState(loading: boolean): void {
    this.loadingHintActive = loading;
    this.onLoadingStateChange(this.slideIndex, loading, this.fallbackLevel > 0);
  }

  private syncTargetUrl(): void {
    if (this.disposed) {
      return;
    }
    this.loadSeq += 1;
    const seq: number = this.loadSeq;
    this.clearLoadingHintTimer();
    const thumb: string = this.safeThumbUrl();
    const nextUrl: string = this.resolveTargetUrl();
    this.resolvedUrl = nextUrl;

    if (!isNonEmptyBigImageUrl(nextUrl)) {
      this.resolvedOrient = ImageRotateOrientation.UP;
      this.orientReady = true;
      this.hdLoaded = true;
      this.notifyLoadingState(false);
      return;
    }

    const needsExif: boolean = ImageExifOrientation.needsProbe(nextUrl);
    const cachedOrient: ImageRotateOrientation | undefined = needsExif
      ? ImageExifOrientation.getCached(nextUrl)
      : ImageRotateOrientation.UP;

    if (cachedOrient !== undefined) {
      this.resolvedOrient = cachedOrient;
      this.orientReady = true;
    } else {
      this.resolvedOrient = ImageRotateOrientation.UP;
      this.orientReady = false;
      void ImageExifOrientation.resolve(nextUrl).then((orient: ImageRotateOrientation) => {
        if (this.disposed || seq !== this.loadSeq || this.resolvedUrl !== nextUrl) {
          return;
        }
        this.resolvedOrient = orient;
        this.orientReady = true;
      });
    }

    if (nextUrl === thumb) {
      this.hdLoaded = true;
      this.notifyLoadingState(false);
      return;
    }

    this.hdLoaded = false;
    this.notifyLoadingState(false);
    if (!this.loadedUrls.has(nextUrl)) {
      this.loadingHintTimer = setTimeout(() => {
        this.loadingHintTimer = -1;
        if (this.disposed || seq !== this.loadSeq || this.hdLoaded) {
          return;
        }
        this.notifyLoadingState(true);
      }, 280);
    }
  }

  private onSourceOrQualityChange(): void {
    if (this.disposed) {
      return;
    }
    this.fallbackLevel = 0;
    this.syncTargetUrl();
  }

  private onActiveChange(): void {
    if (this.disposed) {
      return;
    }
    if (this.activeIndex === this.slideIndex) {
      this.onLoadingStateChange(this.slideIndex, this.loadingHintActive, this.fallbackLevel > 0);
      this.reportPanState(true);
      return;
    }
    if (this.isPinching) {
      this.isPinching = false;
      this.onPinchStateChange(this.slideIndex, false);
    }
    this.isPanning = false;
    this.lastReportedPanning = false;
    this.lastReportedVertPanned = false;
    this.lastReportedPanYInt = 0;
    if (this.zoomScale !== ZOOM_MIN || this.panX !== 0 || this.panY !== 0) {
      this.zoomScale = ZOOM_MIN;
      this.panX = 0;
      this.panY = 0;
      this.lastReportedZoomed = false;
      this.lastReportedScaleTenths = 10;
    }
  }

  private onViewportResize(): void {
    if (this.disposed) {
      return;
    }
    const bounds: PanBounds = this.panBoundsFor(this.zoomScale);
    this.panX = bounds.maxX <= 0.5 ? 0 : this.clampRange(this.panX, -bounds.maxX, bounds.maxX);
    this.panY = (bounds.maxY - bounds.minY) <= 0.5 ? 0 : this.clampRange(this.panY, bounds.minY, bounds.maxY);
    this.reportPanState(false);
  }

  private onResetSeqChange(): void {
    if (this.disposed || this.activeIndex !== this.slideIndex) {
      return;
    }
    if (this.zoomScale > ZOOM_ACTIVE_EPS || this.panX !== 0 || this.panY !== 0) {
      this.animateZoomTo(ZOOM_MIN, 0, 0);
    }
  }

  private fitWidthScale(): number {
    const w: number = this.safeViewW();
    const h: number = this.safeViewH();
    if (this.natW <= 0 || this.natH <= 0) {
      return 1;
    }
    const base: HeroRectVp = HeroTransition.computeImageTargetRect(this.natW, this.natH, w, h);
    if (base.width <= 1) {
      return 1;
    }
    return Math.max(1, w / base.width);
  }

  private effectiveZoomMax(): number {
    return Math.min(ZOOM_LONG_MAX, Math.max(ZOOM_MAX, this.fitWidthScale() * 2.2));
  }

  private panBoundsFor(scale: number): PanBounds {
    const w: number = this.safeViewW();
    const h: number = this.safeViewH();
    const base: HeroRectVp = (this.natW > 0 && this.natH > 0)
      ? HeroTransition.computeImageTargetRect(this.natW, this.natH, w, h)
      : { left: 0, top: 0, width: w, height: h };
    const scaledW: number = base.width * scale;
    const scaledH: number = base.height * scale;
    const maxX: number = Math.max(0, (scaledW - w) * 0.5);
    const bottomPad: number = Math.min(Math.max(0, this.bottomChromeInset), h * 0.38);
    const topPad: number = Math.min(Math.max(0, this.topChromeInset), h * 0.30);
    // 底部按钮避让：长图或满屏竖图在 1.0x 与放大态均允许向上拖动，使底边完整露出在「原图 / 保存图片」按钮上方
    const minY: number = Math.min(0, (h - scaledH) * 0.5 - bottomPad);
    // 顶部避让：放大态允许向下拖动避让状态栏与关闭钮；1.0x 原比例顶边维持 0，完整保留下拉关闭手势
    const maxY: number = scale > ZOOM_ACTIVE_EPS
      ? Math.max(0, topPad - (h - scaledH) * 0.5)
      : 0;
    return {
      maxX: maxX,
      minY: minY,
      maxY: maxY
    };
  }

  private canPanAtCurrentScale(): boolean {
    const bounds: PanBounds = this.panBoundsFor(this.zoomScale);
    return this.zoomScale > ZOOM_ACTIVE_EPS || bounds.maxX > 1 || (bounds.maxY - bounds.minY) > 1;
  }

  private isVerticallyPanned(): boolean {
    const bounds: PanBounds = this.panBoundsFor(this.zoomScale);
    return this.panY < (bounds.maxY - 2) && (bounds.maxY - bounds.minY) > 1;
  }

  private clampRange(val: number, minVal: number, maxVal: number): number {
    return Math.max(minVal, Math.min(maxVal, val));
  }

  private softClampRange(val: number, minVal: number, maxVal: number): number {
    if (val > maxVal) {
      const over: number = val - maxVal;
      return maxVal + Math.min(PAN_RUBBER_MAX_VP, over * 0.32);
    }
    if (val < minVal) {
      const over: number = minVal - val;
      return minVal - Math.min(PAN_RUBBER_MAX_VP, over * 0.32);
    }
    return val;
  }

  private reportPanState(force: boolean = false): void {
    const vertPanned: boolean = this.isVerticallyPanned();
    const panYInt: number = Math.round(this.panY);
    if (
      force ||
      this.isPanning !== this.lastReportedPanning ||
      vertPanned !== this.lastReportedVertPanned ||
      panYInt !== this.lastReportedPanYInt
    ) {
      this.lastReportedPanning = this.isPanning;
      this.lastReportedVertPanned = vertPanned;
      this.lastReportedPanYInt = panYInt;
      this.onPanStateChange(this.slideIndex, this.isPanning, this.panY, vertPanned);
    }
  }

  private reportZoomState(scale: number, force: boolean = false): void {
    const zoomed: boolean = scale > ZOOM_ACTIVE_EPS;
    const tenths: number = Math.max(10, Math.round(scale * 10));
    if (force || zoomed !== this.lastReportedZoomed || tenths !== this.lastReportedScaleTenths) {
      this.lastReportedZoomed = zoomed;
      this.lastReportedScaleTenths = tenths;
      this.onZoomChange(this.slideIndex, zoomed, scale);
    }
  }

  private animateZoomTo(targetScale: number, targetPanX: number, targetPanY: number, useOpenSpring: boolean = false): void {
    const clampedS: number = Math.max(ZOOM_MIN, Math.min(this.effectiveZoomMax(), targetScale));
    const bounds: PanBounds = this.panBoundsFor(clampedS);
    const finalX: number = bounds.maxX <= 0.5 ? 0 : this.clampRange(targetPanX, -bounds.maxX, bounds.maxX);
    const finalY: number = (bounds.maxY - bounds.minY) <= 0.5 ? 0 : this.clampRange(targetPanY, bounds.minY, bounds.maxY);
    const animOpts: AnimateParam = useOpenSpring
      ? { curve: HeroTransition.imageOpenSpring }
      : Motion.flagshipFollow();
    try {
      this.getUIContext().animateTo(animOpts, () => {
        this.zoomScale = clampedS;
        this.panX = finalX;
        this.panY = finalY;
      });
    } catch (_e) {
      this.zoomScale = clampedS;
      this.panX = finalX;
      this.panY = finalY;
    }
    this.reportZoomState(clampedS, true);
    this.reportPanState(true);
  }

  private handleMainComplete(
    w: number,
    h: number,
    contentW: number,
    contentH: number,
    status: number | undefined,
    urlSnapshot: string
  ): void {
    this.deferRun(() => {
      if (urlSnapshot !== this.resolvedUrl) {
        return;
      }
      const hasExistingNat: boolean = this.natW > 0 && this.natH > 0;
      const swapped: boolean = ImageExifOrientation.swapsAxes(this.resolvedOrient);
      const resolved: BigImageCompleteSizeResult = resolveBigImageMainCompleteSize(
        w,
        h,
        contentW,
        contentH,
        status,
        swapped,
        hasExistingNat
      );
      if (resolved.width > 0 && resolved.height > 0) {
        const sizeChanged: boolean = this.natW !== resolved.width || this.natH !== resolved.height;
        this.natW = resolved.width;
        this.natH = resolved.height;
        this.onDecodedSize(this.slideIndex, resolved.width, resolved.height);
        if (sizeChanged && (this.zoomScale > ZOOM_ACTIVE_EPS || this.panX !== 0 || this.panY !== 0)) {
          this.onViewportResize();
        }
      }
      if (resolved.isDecoded) {
        if (urlSnapshot !== '') {
          this.loadedUrls.add(urlSnapshot);
        }
        this.clearLoadingHintTimer();
        this.hdLoaded = true;
        this.notifyLoadingState(false);
      }
    });
  }

  private handleThumbComplete(w: number, h: number, isDecoded: boolean): void {
    if (!Number.isFinite(w) || !Number.isFinite(h) || w <= 0 || h <= 0) {
      return;
    }
    this.deferRun(() => {
      if (shouldApplyBigImageThumbSize(this.natW, this.natH, w, h, isDecoded, this.hdLoaded)) {
        this.natW = w;
        this.natH = h;
        this.onDecodedSize(this.slideIndex, w, h);
      }
    });
  }

  private handleMainError(failedUrl: string): void {
    this.deferRun(() => {
      if (failedUrl !== this.resolvedUrl) {
        return;
      }
      const thumb: string = this.safeThumbUrl();
      if (this.fallbackLevel === 0 && this.quality === 'orig' && thumb !== '') {
        const hdUrl: string = Format.bigImgUrl(thumb, 'hd');
        if (hdUrl !== '' && hdUrl !== failedUrl && hdUrl !== thumb) {
          this.fallbackLevel = 1;
          this.syncTargetUrl();
          return;
        }
      }
      if (this.fallbackLevel < 2 && failedUrl !== thumb && thumb !== '') {
        this.fallbackLevel = 2;
        this.syncTargetUrl();
        return;
      }
      this.clearLoadingHintTimer();
      this.hdLoaded = true;
      this.notifyLoadingState(false);
    });
  }

  private handlePinchStart(ev: GestureEvent): void {
    if (this.disabled) {
      return;
    }
    if (this.isPanning) {
      this.isPanning = false;
      this.reportPanState(true);
    }
    this.touchMovedTooFar = true;
    this.panOrPinchInTouch = true;
    this.isPinching = true;
    this.pinchHitEdge = false;
    this.onPinchStateChange(this.slideIndex, true);
    const w: number = this.safeViewW();
    const h: number = this.safeViewH();
    const cx: number = Number.isFinite(ev.pinchCenterX) ? ev.pinchCenterX : (w * 0.5);
    const cy: number = Number.isFinite(ev.pinchCenterY) ? ev.pinchCenterY : (h * 0.5);
    this.pinchStartScale = this.zoomScale;
    const fx0: number = cx - w * 0.5;
    const fy0: number = cy - h * 0.5;
    const safeScale: number = Math.max(0.2, this.zoomScale);
    this.pinchImgLocalX = (fx0 - this.panX) / safeScale;
    this.pinchImgLocalY = (fy0 - this.panY) / safeScale;
  }

  private handlePinchUpdate(ev: GestureEvent): void {
    if (!this.isPinching || this.disabled) {
      return;
    }
    if (!Number.isFinite(ev.scale) || ev.scale <= 0) {
      return;
    }
    const maxZoom: number = this.effectiveZoomMax();
    const rubberMax: number = maxZoom * 1.12;
    const rawS: number = this.pinchStartScale * ev.scale;
    let nextS: number = rawS;
    if (rawS < ZOOM_MIN) {
      nextS = Math.max(ZOOM_RUBBER_MIN, ZOOM_MIN - (ZOOM_MIN - rawS) * 0.45);
    } else if (rawS > maxZoom) {
      nextS = Math.min(rubberMax, maxZoom + (rawS - maxZoom) * 0.30);
    }
    const atEdge: boolean = rawS <= ZOOM_MIN || rawS >= maxZoom;
    if (atEdge && !this.pinchHitEdge) {
      this.pinchHitEdge = true;
      Haptics.tick();
    } else if (!atEdge) {
      this.pinchHitEdge = false;
    }

    const w: number = this.safeViewW();
    const h: number = this.safeViewH();
    const cx: number = Number.isFinite(ev.pinchCenterX) ? ev.pinchCenterX : (w * 0.5);
    const cy: number = Number.isFinite(ev.pinchCenterY) ? ev.pinchCenterY : (h * 0.5);
    const fx: number = cx - w * 0.5;
    const fy: number = cy - h * 0.5;
    const targetPanX: number = fx - nextS * this.pinchImgLocalX;
    const targetPanY: number = fy - nextS * this.pinchImgLocalY;

    this.zoomScale = nextS;
    if (nextS <= ZOOM_MIN) {
      const baseBounds: PanBounds = this.panBoundsFor(ZOOM_MIN);
      this.panX = Math.max(-PAN_RUBBER_MAX_VP, Math.min(PAN_RUBBER_MAX_VP, targetPanX * 0.32));
      this.panY = this.softClampRange(targetPanY, baseBounds.minY, baseBounds.maxY);
    } else {
      const bounds: PanBounds = this.panBoundsFor(nextS);
      this.panX = this.softClampRange(targetPanX, -bounds.maxX, bounds.maxX);
      this.panY = this.softClampRange(targetPanY, bounds.minY, bounds.maxY);
    }
    this.reportZoomState(nextS, false);
  }

  private handlePinchEnd(): void {
    if (!this.isPinching) {
      return;
    }
    this.isPinching = false;
    this.lastPinchEndAt = Date.now();
    this.onPinchStateChange(this.slideIndex, false);
    if (this.zoomScale < ZOOM_SNAP_RESET_EPS) {
      this.animateZoomTo(ZOOM_MIN, 0, 0);
      return;
    }
    const clampedS: number = Math.min(this.effectiveZoomMax(), this.zoomScale);
    const bounds: PanBounds = this.panBoundsFor(clampedS);
    const clampedX: number = this.clampRange(this.panX, -bounds.maxX, bounds.maxX);
    const clampedY: number = this.clampRange(this.panY, bounds.minY, bounds.maxY);
    if (clampedS !== this.zoomScale || clampedX !== this.panX || clampedY !== this.panY) {
      this.animateZoomTo(clampedS, clampedX, clampedY);
    } else {
      this.reportZoomState(clampedS, true);
      this.reportPanState(true);
    }
  }

  private handlePanStart(ev: GestureEvent): void {
    if (this.disabled || this.isPinching || !this.canPanAtCurrentScale() || ev.fingerList.length >= 2) {
      if (this.isPanning) {
        this.isPanning = false;
        this.reportPanState(true);
      }
      return;
    }
    this.touchMovedTooFar = true;
    this.panOrPinchInTouch = true;
    this.isPanning = true;
    this.panStartX = this.panX;
    this.panStartY = this.panY;
    this.reportPanState(true);
  }

  private handlePanUpdate(ev: GestureEvent): void {
    if (!this.isPanning || this.disabled || this.isPinching || !this.canPanAtCurrentScale() || ev.fingerList.length >= 2) {
      if (this.isPanning && (this.isPinching || this.disabled || !this.canPanAtCurrentScale() || ev.fingerList.length >= 2)) {
        this.isPanning = false;
        this.reportPanState(true);
      }
      return;
    }
    const bounds: PanBounds = this.panBoundsFor(this.zoomScale);
    this.panX = bounds.maxX > 0.5
      ? this.softClampRange(this.panStartX + ev.offsetX, -bounds.maxX, bounds.maxX)
      : 0;
    this.panY = (bounds.maxY - bounds.minY) > 0.5
      ? this.softClampRange(this.panStartY + ev.offsetY, bounds.minY, bounds.maxY)
      : 0;
    this.reportPanState(false);
  }

  private handlePanEnd(ev: GestureEvent | null): void {
    if (!this.isPanning) {
      return;
    }
    this.isPanning = false;
    this.lastPanEndAt = Date.now();
    const bounds: PanBounds = this.panBoundsFor(this.zoomScale);
    if (bounds.maxX <= 0.5 && (bounds.maxY - bounds.minY) <= 0.5) {
      this.animateZoomTo(ZOOM_MIN, 0, 0);
      return;
    }
    let carryX: number = 0;
    let carryY: number = 0;
    const maxCarryY: number = (bounds.maxY - bounds.minY) > this.safeViewH() ? 460 : 260;
    if (ev !== null) {
      const vx: number = Number.isFinite(ev.velocityX) ? ev.velocityX : 0;
      const vy: number = Number.isFinite(ev.velocityY) ? ev.velocityY : 0;
      if (bounds.maxX > 0.5 && Math.abs(vx) > 120) {
        carryX = Math.max(-260, Math.min(260, vx * 0.14));
      }
      if ((bounds.maxY - bounds.minY) > 0.5 && Math.abs(vy) > 120) {
        carryY = Math.max(-maxCarryY, Math.min(maxCarryY, vy * 0.16));
      }
    }
    const targetX: number = bounds.maxX > 0.5
      ? this.clampRange(this.panX + carryX, -bounds.maxX, bounds.maxX)
      : 0;
    const targetY: number = (bounds.maxY - bounds.minY) > 0.5
      ? this.clampRange(this.panY + carryY, bounds.minY, bounds.maxY)
      : 0;
    if (Math.abs(targetX - this.panX) > 0.5 || Math.abs(targetY - this.panY) > 0.5) {
      const overEdge: boolean = Math.abs(this.panX) > bounds.maxX ||
        this.panY < bounds.minY ||
        this.panY > bounds.maxY;
      const animOpts: AnimateParam = overEdge
        ? Motion.flagshipFollow()
        : { duration: Motion.scaleDuration(240, undefined, 95), curve: FLING_CURVE };
      try {
        this.getUIContext().animateTo(animOpts, () => {
          this.panX = targetX;
          this.panY = targetY;
        });
      } catch (_e) {
        this.panX = targetX;
        this.panY = targetY;
      }
    }
    this.reportPanState(true);
  }

  private handleDoubleTap(ev: GestureEvent): void {
    if (this.disabled || this.isPinching) {
      return;
    }
    Haptics.tick();
    if (this.zoomScale > ZOOM_ACTIVE_EPS) {
      this.animateZoomTo(ZOOM_MIN, 0, 0, true);
      return;
    }
    const w: number = this.safeViewW();
    const h: number = this.safeViewH();
    let tapX: number = w * 0.5;
    let tapY: number = h * 0.5;
    if (ev.tapLocation !== undefined && Number.isFinite(ev.tapLocation.x) && Number.isFinite(ev.tapLocation.y)) {
      tapX = ev.tapLocation.x;
      tapY = ev.tapLocation.y;
    } else if (ev.fingerList.length > 0 && Number.isFinite(ev.fingerList[0].localX) && Number.isFinite(ev.fingerList[0].localY)) {
      tapX = ev.fingerList[0].localX;
      tapY = ev.fingerList[0].localY;
    }

    const base: HeroRectVp = (this.natW > 0 && this.natH > 0)
      ? HeroTransition.computeImageTargetRect(this.natW, this.natH, w, h)
      : { left: 0, top: 0, width: w, height: h };
    let targetScale: number = 2.5;
    const fitW: number = this.fitWidthScale();
    if (fitW > 1.22) {
      // 长竖图双击精准贴满屏宽，避免过度裁切两侧内容或超长图倍率不足
      targetScale = Math.min(this.effectiveZoomMax(), Math.max(1.8, fitW));
    } else if (base.height > 0 && base.height < h * 0.45) {
      targetScale = Math.min(3.5, Math.max(2.5, (h / base.height) * 0.72));
    }

    const fx: number = tapX - w * 0.5;
    const fy: number = tapY - h * 0.5;
    const safeCurScale: number = Math.max(0.2, this.zoomScale);
    const localX: number = (fx - this.panX) / safeCurScale;
    const localY: number = (fy - this.panY) / safeCurScale;
    const targetPanX: number = fx - targetScale * localX;
    const targetPanY: number = fy - targetScale * localY;
    this.animateZoomTo(targetScale, targetPanX, targetPanY, true);
  }

  private handleSingleTap(): void {
    if (this.disabled || this.isPinching || this.isPanning || this.touchMovedTooFar ||
      this.panOrPinchInTouch || this.longPressInTouch) {
      return;
    }
    const now: number = Date.now();
    if ((now - this.lastPinchEndAt) < 520 || (now - this.lastPanEndAt) < 520 || (now - this.lastLongPressAt) < 600) {
      return;
    }
    this.onSingleTap();
  }

  private handleLongPress(): void {
    const now: number = Date.now();
    if (!canTriggerBigImageCanvasLongPress(
      this.disabled,
      this.isPinching,
      this.isPanning,
      this.touchMovedTooFar,
      this.panOrPinchInTouch,
      now,
      this.lastPinchEndAt,
      this.lastPanEndAt
    )) {
      return;
    }
    this.longPressInTouch = true;
    this.lastLongPressAt = now;
    this.onLongPress();
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Stack({ alignContent: Alignment.Center }) {
        Stack({ alignContent: Alignment.Center }) {
          if (this.shouldShowThumbUnderlay()) {
            Image(this.safeThumbUrl())
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Contain)
              .orientation(Format.imageOrientation(this.safeThumbUrl()))
              .interpolation(ImageInterpolation.High)
              .draggable(false)
              .onComplete((ev) => {
                if (ev !== undefined) {
                  const res: BigImageCompleteSizeResult = resolveBigImageThumbCompleteSize(
                    ev.width,
                    ev.height,
                    ev.contentWidth,
                    ev.contentHeight,
                    ev.loadingStatus
                  );
                  if (res.width > 0 && res.height > 0) {
                    this.handleThumbComplete(res.width, res.height, res.isDecoded);
                  }
                }
              })
          }

          if (this.resolvedUrl !== '' && this.orientReady) {
            ForEach([this.resolvedUrl], (imgSrc: string) => {
              Image(imgSrc)
                .width('100%')
                .height('100%')
                .objectFit(ImageFit.Contain)
                .orientation(this.resolvedOrient)
                .autoResize(false)
                .interpolation(ImageInterpolation.High)
                .draggable(false)
                .onComplete((ev) => {
                  if (ev !== undefined) {
                    this.handleMainComplete(ev.width, ev.height, ev.contentWidth, ev.contentHeight, ev.loadingStatus, imgSrc);
                  }
                })
                .onError(() => {
                  this.handleMainError(imgSrc);
                })
            }, (imgSrc: string) => imgSrc + '|' + String(this.resolvedOrient))
          }
        }
        .width('100%')
        .height('100%')
        .scale({ x: this.zoomScale, y: this.zoomScale, centerX: '50%', centerY: '50%' })
      }
      .width('100%')
      .height('100%')
      .translate({ x: this.panX, y: this.panY })
    }
    .width('100%')
    .height('100%')
    .clip(true)
    .onTouch((ev: TouchEvent) => {
      if (ev.type === TouchType.Down) {
        if (ev.touches.length === 1) {
          this.touchDownX = ev.touches[0].windowX;
          this.touchDownY = ev.touches[0].windowY;
          this.touchMovedTooFar = false;
          this.panOrPinchInTouch = false;
          this.longPressInTouch = false;
        } else if (ev.touches.length >= 2) {
          this.touchMovedTooFar = true;
          this.panOrPinchInTouch = true;
        }
      } else if (ev.type === TouchType.Move) {
        if (ev.touches.length >= 2) {
          this.touchMovedTooFar = true;
          this.panOrPinchInTouch = true;
        } else if (ev.touches.length > 0 && !this.touchMovedTooFar) {
          const mdx: number = ev.touches[0].windowX - this.touchDownX;
          const mdy: number = ev.touches[0].windowY - this.touchDownY;
          if ((mdx * mdx + mdy * mdy) > 144) {
            this.touchMovedTooFar = true;
          }
        }
      }
    })
    .onGestureRecognizerJudgeBegin((event: BaseGestureEvent, current: GestureRecognizer) => {
      if (current.getType() === GestureControl.GestureType.TAP_GESTURE && !current.isBuiltIn()) {
        if (this.isPinching || this.isPanning || this.touchMovedTooFar ||
          this.panOrPinchInTouch || this.longPressInTouch) {
          return GestureJudgeResult.REJECT;
        }
      }
      if (current.getType() === GestureControl.GestureType.LONG_PRESS_GESTURE && !current.isBuiltIn()) {
        if (event.fingerList.length >= 2 || !canTriggerBigImageCanvasLongPress(
          this.disabled,
          this.isPinching,
          this.isPanning,
          this.touchMovedTooFar,
          this.panOrPinchInTouch,
          Date.now(),
          this.lastPinchEndAt,
          this.lastPanEndAt
        )) {
          return GestureJudgeResult.REJECT;
        }
      }
      if (current.getType() === GestureControl.GestureType.PAN_GESTURE && !current.isBuiltIn()) {
        if (this.isPinching || this.disabled || event.fingerList.length >= 2) {
          return GestureJudgeResult.REJECT;
        }
        const bounds: PanBounds = this.panBoundsFor(this.zoomScale);
        const canPanX: boolean = bounds.maxX > 1;
        const canPanY: boolean = (bounds.maxY - bounds.minY) > 1;
        const isZoomed: boolean = this.zoomScale > ZOOM_ACTIVE_EPS;
        if (!isZoomed && !canPanX && !canPanY) {
          return GestureJudgeResult.REJECT;
        }
        if (!isZoomed && !canPanX) {
          // 1.0x 满屏竖图/长图仅拦截纵向拖动：横向主导完整放行给 Swiper 切图，顶边下拉完整放行给外层下拉关闭
          const panEvt: PanGestureEvent = event as PanGestureEvent;
          const dx: number = Number.isFinite(panEvt.offsetX) ? panEvt.offsetX : 0;
          const dy: number = Number.isFinite(panEvt.offsetY) ? panEvt.offsetY : 0;
          const absX: number = Math.abs(dx);
          const absY: number = Math.abs(dy);
          if (absX > 0 && absX > absY * 1.15) {
            return GestureJudgeResult.REJECT;
          }
          if (dy > 0 && absY >= absX && this.panY >= (bounds.maxY - 2)) {
            return GestureJudgeResult.REJECT;
          }
        }
      }
      return GestureJudgeResult.CONTINUE;
    })
    .gesture(
      GestureGroup(
        GestureMode.Parallel,
        PinchGesture({ fingers: 2, distance: 3 })
          .onActionStart((ev: GestureEvent) => {
            this.handlePinchStart(ev);
          })
          .onActionUpdate((ev: GestureEvent) => {
            this.handlePinchUpdate(ev);
          })
          .onActionEnd(() => {
            this.handlePinchEnd();
          })
          .onActionCancel(() => {
            this.handlePinchEnd();
          }),
        PanGesture({ fingers: 1, direction: PanDirection.All, distance: 4 })
          .onActionStart((ev: GestureEvent) => {
            this.handlePanStart(ev);
          })
          .onActionUpdate((ev: GestureEvent) => {
            this.handlePanUpdate(ev);
          })
          .onActionEnd((ev: GestureEvent) => {
            this.handlePanEnd(ev);
          })
          .onActionCancel(() => {
            this.handlePanEnd(null);
          }),
        LongPressGesture({ fingers: 1, repeat: false, duration: IMAGE_CANVAS_LONG_PRESS_DURATION_MS })
          .onAction(() => {
            this.handleLongPress();
          }),
        GestureGroup(
          GestureMode.Exclusive,
          TapGesture({ count: 2, fingers: 1 })
            .onAction((ev: GestureEvent) => {
              this.handleDoubleTap(ev);
            }),
          TapGesture({ count: 1, fingers: 1 })
            .onAction(() => {
              this.handleSingleTap();
            })
        )
      )
    )
  }
}
