import { curves } from '@kit.ArkUI';
import { Format } from './Format';
import { Haptics } from './Haptics';
import { HeroRectVp, HeroTransition } from './HeroTransition';
import { Motion } from './Motion';

const ZOOM_MIN: number = 1.0;
const ZOOM_MAX: number = 5.0;
const ZOOM_ACTIVE_EPS: number = 1.02;
const ZOOM_SNAP_RESET_EPS: number = 1.05;
const ZOOM_RUBBER_MIN: number = 0.75;
const ZOOM_RUBBER_MAX: number = 5.5;
const PAN_RUBBER_MAX_VP: number = 48;
const FLING_CURVE: ICurve = curves.cubicBezierCurve(0.16, 0.84, 0.32, 1.0);

interface PanBounds {
  maxX: number;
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
  @Prop @Watch('onResetSeqChange') resetSeq: number = 0;
  @Prop disabled: boolean = false;

  onDecodedSize: (idx: number, natW: number, natH: number) => void = () => {};
  onZoomChange: (idx: number, zoomed: boolean, scale: number) => void = () => {};
  onPinchStateChange: (idx: number, pinching: boolean) => void = () => {};
  onLoadingStateChange: (idx: number, loading: boolean, degraded: boolean) => void = () => {};
  onSingleTap: () => void = () => {};

  @State private zoomScale: number = 1;
  @State private panX: number = 0;
  @State private panY: number = 0;
  @State private resolvedUrl: string = '';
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

  private resolveTargetUrl(): string {
    if (this.thumbUrl === '') {
      return '';
    }
    if (this.fallbackLevel >= 2) {
      return this.thumbUrl;
    }
    if (this.fallbackLevel === 1) {
      const hd: string = Format.bigImgUrl(this.thumbUrl, 'hd');
      return hd !== '' ? hd : this.thumbUrl;
    }
    const target: string = Format.bigImgUrl(this.thumbUrl, this.quality);
    return target !== '' ? target : this.thumbUrl;
  }

  private shouldShowThumbUnderlay(): boolean {
    return this.thumbUrl !== '' &&
      this.resolvedUrl !== '' &&
      this.resolvedUrl !== this.thumbUrl &&
      !this.hdLoaded;
  }

  private notifyLoadingState(loading: boolean): void {
    this.loadingHintActive = loading;
    this.onLoadingStateChange(this.slideIndex, loading, this.fallbackLevel > 0);
  }

  private syncTargetUrl(): void {
    this.loadSeq += 1;
    const seq: number = this.loadSeq;
    this.clearLoadingHintTimer();
    const nextUrl: string = this.resolveTargetUrl();
    this.resolvedUrl = nextUrl;

    if (nextUrl === '' || nextUrl === this.thumbUrl) {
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
    this.fallbackLevel = 0;
    this.syncTargetUrl();
  }

  private onActiveChange(): void {
    if (this.activeIndex === this.slideIndex) {
      this.onLoadingStateChange(this.slideIndex, this.loadingHintActive, this.fallbackLevel > 0);
      return;
    }
    if (this.isPinching) {
      this.isPinching = false;
      this.onPinchStateChange(this.slideIndex, false);
    }
    this.isPanning = false;
    if (this.zoomScale !== ZOOM_MIN || this.panX !== 0 || this.panY !== 0) {
      this.zoomScale = ZOOM_MIN;
      this.panX = 0;
      this.panY = 0;
      this.lastReportedZoomed = false;
      this.lastReportedScaleTenths = 10;
    }
  }

  private onViewportResize(): void {
    if (this.zoomScale <= ZOOM_ACTIVE_EPS) {
      this.panX = 0;
      this.panY = 0;
      return;
    }
    const bounds: PanBounds = this.panBoundsFor(this.zoomScale);
    this.panX = Math.max(-bounds.maxX, Math.min(bounds.maxX, this.panX));
    this.panY = Math.max(-bounds.maxY, Math.min(bounds.maxY, this.panY));
  }

  private onResetSeqChange(): void {
    if (this.activeIndex !== this.slideIndex) {
      return;
    }
    if (this.zoomScale > ZOOM_ACTIVE_EPS || this.panX !== 0 || this.panY !== 0) {
      this.animateZoomTo(ZOOM_MIN, 0, 0);
    }
  }

  private panBoundsFor(scale: number): PanBounds {
    const w: number = this.safeViewW();
    const h: number = this.safeViewH();
    const base: HeroRectVp = (this.natW > 0 && this.natH > 0)
      ? HeroTransition.computeImageTargetRect(this.natW, this.natH, w, h)
      : { left: 0, top: 0, width: w, height: h };
    const scaledW: number = base.width * scale;
    const scaledH: number = base.height * scale;
    return {
      maxX: Math.max(0, (scaledW - w) * 0.5),
      maxY: Math.max(0, (scaledH - h) * 0.5)
    };
  }

  private softClamp(val: number, maxAbs: number): number {
    if (val > maxAbs) {
      const over: number = val - maxAbs;
      return maxAbs + Math.min(PAN_RUBBER_MAX_VP, over * 0.32);
    }
    if (val < -maxAbs) {
      const over: number = -maxAbs - val;
      return -maxAbs - Math.min(PAN_RUBBER_MAX_VP, over * 0.32);
    }
    return val;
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
    const clampedS: number = Math.max(ZOOM_MIN, Math.min(ZOOM_MAX, targetScale));
    const bounds: PanBounds = this.panBoundsFor(clampedS);
    const finalX: number = clampedS <= ZOOM_ACTIVE_EPS ? 0 : Math.max(-bounds.maxX, Math.min(bounds.maxX, targetPanX));
    const finalY: number = clampedS <= ZOOM_ACTIVE_EPS ? 0 : Math.max(-bounds.maxY, Math.min(bounds.maxY, targetPanY));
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
  }

  private handleMainComplete(w: number, h: number, status: number | undefined, urlSnapshot: string): void {
    this.deferRun(() => {
      if (urlSnapshot !== this.resolvedUrl) {
        return;
      }
      if (Number.isFinite(w) && Number.isFinite(h) && w > 0 && h > 0) {
        const sizeChanged: boolean = this.natW !== w || this.natH !== h;
        this.natW = w;
        this.natH = h;
        this.onDecodedSize(this.slideIndex, w, h);
        if (sizeChanged && this.zoomScale > ZOOM_ACTIVE_EPS) {
          this.onViewportResize();
        }
      }
      if (status === undefined || status === 1) {
        if (urlSnapshot !== '') {
          this.loadedUrls.add(urlSnapshot);
        }
        this.clearLoadingHintTimer();
        this.hdLoaded = true;
        this.notifyLoadingState(false);
      }
    });
  }

  private handleThumbComplete(w: number, h: number): void {
    if (!Number.isFinite(w) || !Number.isFinite(h) || w <= 0 || h <= 0) {
      return;
    }
    this.deferRun(() => {
      if (this.natW <= 0 || this.natH <= 0) {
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
      if (this.fallbackLevel === 0 && this.quality === 'orig') {
        const hdUrl: string = Format.bigImgUrl(this.thumbUrl, 'hd');
        if (hdUrl !== '' && hdUrl !== failedUrl && hdUrl !== this.thumbUrl) {
          this.fallbackLevel = 1;
          this.syncTargetUrl();
          return;
        }
      }
      if (this.fallbackLevel < 2 && failedUrl !== this.thumbUrl && this.thumbUrl !== '') {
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
    this.isPanning = false;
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
    const rawS: number = this.pinchStartScale * ev.scale;
    let nextS: number = rawS;
    if (rawS < ZOOM_MIN) {
      nextS = Math.max(ZOOM_RUBBER_MIN, ZOOM_MIN - (ZOOM_MIN - rawS) * 0.45);
    } else if (rawS > ZOOM_MAX) {
      nextS = Math.min(ZOOM_RUBBER_MAX, ZOOM_MAX + (rawS - ZOOM_MAX) * 0.30);
    }
    const atEdge: boolean = rawS <= ZOOM_MIN || rawS >= ZOOM_MAX;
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
      this.panX = Math.max(-PAN_RUBBER_MAX_VP, Math.min(PAN_RUBBER_MAX_VP, targetPanX * 0.32));
      this.panY = Math.max(-PAN_RUBBER_MAX_VP, Math.min(PAN_RUBBER_MAX_VP, targetPanY * 0.32));
    } else {
      const bounds: PanBounds = this.panBoundsFor(nextS);
      this.panX = this.softClamp(targetPanX, bounds.maxX);
      this.panY = this.softClamp(targetPanY, bounds.maxY);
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
    const clampedS: number = Math.min(ZOOM_MAX, this.zoomScale);
    const bounds: PanBounds = this.panBoundsFor(clampedS);
    const clampedX: number = Math.max(-bounds.maxX, Math.min(bounds.maxX, this.panX));
    const clampedY: number = Math.max(-bounds.maxY, Math.min(bounds.maxY, this.panY));
    if (clampedS !== this.zoomScale || clampedX !== this.panX || clampedY !== this.panY) {
      this.animateZoomTo(clampedS, clampedX, clampedY);
    } else {
      this.reportZoomState(clampedS, true);
    }
  }

  private handlePanStart(ev: GestureEvent): void {
    if (this.disabled || this.isPinching || this.zoomScale <= ZOOM_ACTIVE_EPS || ev.fingerList.length >= 2) {
      this.isPanning = false;
      return;
    }
    this.isPanning = true;
    this.panStartX = this.panX;
    this.panStartY = this.panY;
  }

  private handlePanUpdate(ev: GestureEvent): void {
    if (!this.isPanning || this.disabled || this.isPinching || this.zoomScale <= ZOOM_ACTIVE_EPS || ev.fingerList.length >= 2) {
      if (this.isPinching || ev.fingerList.length >= 2) {
        this.isPanning = false;
      }
      return;
    }
    const bounds: PanBounds = this.panBoundsFor(this.zoomScale);
    this.panX = this.softClamp(this.panStartX + ev.offsetX, bounds.maxX);
    this.panY = this.softClamp(this.panStartY + ev.offsetY, bounds.maxY);
  }

  private handlePanEnd(ev: GestureEvent | null): void {
    if (!this.isPanning) {
      return;
    }
    this.isPanning = false;
    this.lastPanEndAt = Date.now();
    if (this.zoomScale <= ZOOM_ACTIVE_EPS) {
      this.animateZoomTo(ZOOM_MIN, 0, 0);
      return;
    }
    const bounds: PanBounds = this.panBoundsFor(this.zoomScale);
    let carryX: number = 0;
    let carryY: number = 0;
    if (ev !== null) {
      const vx: number = Number.isFinite(ev.velocityX) ? ev.velocityX : 0;
      const vy: number = Number.isFinite(ev.velocityY) ? ev.velocityY : 0;
      if (Math.abs(vx) > 120) {
        carryX = Math.max(-260, Math.min(260, vx * 0.14));
      }
      if (Math.abs(vy) > 120) {
        carryY = Math.max(-260, Math.min(260, vy * 0.14));
      }
    }
    const targetX: number = Math.max(-bounds.maxX, Math.min(bounds.maxX, this.panX + carryX));
    const targetY: number = Math.max(-bounds.maxY, Math.min(bounds.maxY, this.panY + carryY));
    if (Math.abs(targetX - this.panX) > 0.5 || Math.abs(targetY - this.panY) > 0.5) {
      const overEdge: boolean = Math.abs(this.panX) > bounds.maxX || Math.abs(this.panY) > bounds.maxY;
      const animOpts: AnimateParam = overEdge
        ? Motion.flagshipFollow()
        : { duration: 240, curve: FLING_CURVE };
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
    if (base.width > 0 && base.width < w * 0.65) {
      targetScale = Math.min(4.0, Math.max(2.5, (w / base.width) * 1.02));
    } else if (base.height > 0 && base.height < h * 0.45) {
      targetScale = Math.min(3.5, Math.max(2.5, (h / base.height) * 0.72));
    }

    const fx: number = tapX - w * 0.5;
    const fy: number = tapY - h * 0.5;
    const targetPanX: number = fx - targetScale * fx;
    const targetPanY: number = fy - targetScale * fy;
    this.animateZoomTo(targetScale, targetPanX, targetPanY, true);
  }

  private handleSingleTap(): void {
    if (this.disabled || this.isPinching || this.isPanning) {
      return;
    }
    const now: number = Date.now();
    if ((now - this.lastPinchEndAt) < 160 || (now - this.lastPanEndAt) < 140) {
      return;
    }
    this.onSingleTap();
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Stack({ alignContent: Alignment.Center }) {
        Stack({ alignContent: Alignment.Center }) {
          if (this.shouldShowThumbUnderlay()) {
            Image(this.thumbUrl)
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Contain)
              .interpolation(ImageInterpolation.High)
              .draggable(false)
              .onComplete((ev) => {
                if (ev !== undefined && ev.width > 0 && ev.height > 0) {
                  this.handleThumbComplete(ev.width, ev.height);
                }
              })
          }

          if (this.resolvedUrl !== '') {
            ForEach([this.resolvedUrl], (imgSrc: string) => {
              Image(imgSrc)
                .width('100%')
                .height('100%')
                .objectFit(ImageFit.Contain)
                .autoResize(false)
                .interpolation(ImageInterpolation.High)
                .draggable(false)
                .onComplete((ev) => {
                  if (ev !== undefined) {
                    this.handleMainComplete(ev.width, ev.height, ev.loadingStatus, imgSrc);
                  }
                })
                .onError(() => {
                  this.handleMainError(imgSrc);
                })
            }, (imgSrc: string) => imgSrc)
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
    .onGestureRecognizerJudgeBegin((event: BaseGestureEvent, current: GestureRecognizer) => {
      if (current.getType() === GestureControl.GestureType.PAN_GESTURE && !current.isBuiltIn()) {
        if (this.zoomScale <= ZOOM_ACTIVE_EPS || this.isPinching || this.disabled || event.fingerList.length >= 2) {
          return GestureJudgeResult.REJECT;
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
