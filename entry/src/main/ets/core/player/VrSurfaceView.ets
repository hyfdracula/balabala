import { applyOpaqueVideoSurfaceConfig } from './VideoColorController';
import { VrController } from './VrController';

class VrNativeXController extends XComponentController {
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
 * 独立 360° 全景 / VR OpenGL ES 渲染舞台组件：
 * - 独立持有 XComponent displaySurface，与普通平面播放 Surface 完全隔离，杜绝生产者争用；
 * - 通过 XComponentController 精确感知 px 尺寸变化，适配横竖屏切换、平板与折叠屏展开。
 */
@Component
export struct VrSurfaceView {
  surfaceKey: string = 'vr_stage';
  vrCtrl: VrController = new VrController();
  @Prop hdrActive: boolean = false;
  onVideoSurfaceReady: (videoSurfaceId: string, displaySurfaceId: string) => void = () => {};
  onVideoSurfaceDestroyed: (videoSurfaceId: string) => void = () => {};
  onVrInitFailed: () => void = () => {};

  private latestWidthPx: number = 1080;
  private latestHeightPx: number = 608;
  private destroyedNotified: boolean = false;
  private xCtrl: VrNativeXController = new VrNativeXController(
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
    const videoSid: string = this.vrCtrl.attachDisplaySurface(displaySid, initW, initH);
    if (videoSid !== '') {
      this.onVideoSurfaceReady(videoSid, displaySid);
    } else {
      this.onVrInitFailed();
    }
  }

  private handleSurfaceChanged(displaySid: string, wPx: number, hPx: number): void {
    if (wPx > 0 && hPx > 0) {
      this.latestWidthPx = wPx;
      this.latestHeightPx = hPx;
    }
    if (!this.vrCtrl.isAttached() && displaySid !== '') {
      this.handleSurfaceCreated(displaySid);
      return;
    }
    this.vrCtrl.resize(this.latestWidthPx, this.latestHeightPx);
  }

  private handleSurfaceDestroyed(_displaySid: string): void {
    if (this.destroyedNotified) {
      return;
    }
    this.destroyedNotified = true;
    const oldVideoSid: string = this.vrCtrl.getVideoSurfaceId();
    this.vrCtrl.detach();
    if (oldVideoSid !== '') {
      this.onVideoSurfaceDestroyed(oldVideoSid);
    }
  }

  aboutToDisappear(): void {
    this.handleSurfaceDestroyed(this.vrCtrl.getDisplaySurfaceId());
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
      .hdrBrightness(this.hdrActive ? 1.0 : 0.0)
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
            if (this.vrCtrl.isAttached()) {
              this.vrCtrl.resize(wPx, hPx);
            }
          }
        }
      })
  }
}
