import { applyOpaqueVideoSurfaceConfig, VideoColorController } from './VideoColorController';

class ColorNativeXController extends XComponentController {
  private onCreatedFn: (sid: string) => void;
  private onChangedFn: (sid: string, wPx: number, hPx: number) => void;
  private onDestroyedFn: (sid: string) => void;

  constructor(
    onCreatedFn: (sid: string) => void,
    onChangedFn: (sid: string, wPx: number, hPx: number) => void,
    onDestroyedFn: (sid: string) => void
  ) {
    super();
    this.onCreatedFn = onCreatedFn;
    this.onChangedFn = onChangedFn;
    this.onDestroyedFn = onDestroyedFn;
  }

  onSurfaceCreated(surfaceId: string): void {
    this.onCreatedFn(surfaceId);
  }

  onSurfaceChanged(surfaceId: string, rect: SurfaceRect): void {
    this.onChangedFn(surfaceId, rect.surfaceWidth, rect.surfaceHeight);
  }

  onSurfaceDestroyed(surfaceId: string): void {
    this.onDestroyedFn(surfaceId);
  }
}

/**
 * 独立 SDR 全彩增强渲染舞台组件（VPE 硬件 BT.2020 HLG）：
 * - 独立持有 XComponent displaySurface，与直连播放 Surface 及 VR Surface 完全隔离，杜绝生产者争用；
 * - 自动感知 px 尺寸变化适配横竖屏、平板与折叠屏展开，异常或初始化失败时回调上层无缝回退。
 */
@Component
export struct ColorSurfaceView {
  surfaceKey: string = 'color_stage';
  colorCtrl: VideoColorController = new VideoColorController();
  surfaceKind: 'vpe' = 'vpe';
  @Prop hdrBrightnessVal: number = 0.0;
  @Prop hdrTypeVal: HdrType = HdrType.DEFAULT;
  onVideoSurfaceReady: (videoSurfaceId: string, displaySurfaceId: string, kind: 'vpe') => void = () => {};
  onVideoSurfaceDestroyed: (videoSurfaceId: string) => void = () => {};
  onColorInitFailed: (kind: 'vpe') => void = () => {};

  private latestWidthPx: number = 1080;
  private latestHeightPx: number = 608;
  private destroyedNotified: boolean = false;
  private xCtrl: ColorNativeXController = new ColorNativeXController(
    (sid: string) => {
      this.handleSurfaceCreated(sid);
    },
    (sid: string, wPx: number, hPx: number) => {
      this.handleSurfaceChanged(sid, wPx, hPx);
    },
    (sid: string) => {
      this.handleSurfaceDestroyed(sid);
    }
  );

  private handleSurfaceCreated(displaySid: string): void {
    if (displaySid === '') {
      return;
    }
    applyOpaqueVideoSurfaceConfig(this.xCtrl);
    this.destroyedNotified = false;
    let initW: number = this.latestWidthPx;
    let initH: number = this.latestHeightPx;
    try {
      const rect: SurfaceRect = this.xCtrl.getXComponentSurfaceRect();
      if (rect.surfaceWidth > 0 && rect.surfaceHeight > 0) {
        initW = rect.surfaceWidth;
        initH = rect.surfaceHeight;
        this.latestWidthPx = initW;
        this.latestHeightPx = initH;
      }
    } catch (_e) {
    }
    const videoSid: string = this.colorCtrl.attachDisplaySurface(displaySid, initW, initH, this.surfaceKind);
    if (videoSid !== '') {
      this.onVideoSurfaceReady(videoSid, displaySid, this.surfaceKind);
    } else {
      this.onColorInitFailed(this.surfaceKind);
    }
  }

  private handleSurfaceChanged(displaySid: string, wPx: number, hPx: number): void {
    if (wPx > 0 && hPx > 0) {
      this.latestWidthPx = wPx;
      this.latestHeightPx = hPx;
    }
    if (!this.colorCtrl.isAttached() && displaySid !== '') {
      this.handleSurfaceCreated(displaySid);
      return;
    }
    this.colorCtrl.resize(this.latestWidthPx, this.latestHeightPx);
  }

  private handleSurfaceDestroyed(_displaySid: string): void {
    if (this.destroyedNotified) {
      return;
    }
    this.destroyedNotified = true;
    const oldVideoSid: string = this.colorCtrl.getVideoSurfaceId();
    this.colorCtrl.detach();
    if (oldVideoSid !== '') {
      this.onVideoSurfaceDestroyed(oldVideoSid);
    }
  }

  aboutToDisappear(): void {
    this.handleSurfaceDestroyed(this.colorCtrl.getDisplaySurfaceId());
  }

  build() {
    XComponent({
      id: this.surfaceKey,
      type: XComponentType.SURFACE,
      controller: this.xCtrl
    })
      .width('100%')
      .height('100%')
      .backgroundColor('#000000')
      .hdrBrightness(this.hdrBrightnessVal, this.hdrTypeVal)
      .onAreaChange((_o: Area, n: Area) => {
        const wVp: number = Number(n.width);
        const hVp: number = Number(n.height);
        if (Number.isFinite(wVp) && wVp > 10 && Number.isFinite(hVp) && hVp > 10) {
          const uiCtx = this.getUIContext();
          const wPx: number = Math.round(uiCtx.vp2px(wVp));
          const hPx: number = Math.round(uiCtx.vp2px(hVp));
          if (wPx > 0 && hPx > 0) {
            this.latestWidthPx = wPx;
            this.latestHeightPx = hPx;
            if (this.colorCtrl.isAttached()) {
              this.colorCtrl.resize(wPx, hPx);
            }
          }
        }
      })
  }
}
