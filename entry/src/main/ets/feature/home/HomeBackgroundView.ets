import { Format } from '../../common/Format';
import { StorageKeys } from '../../common/StorageKeys';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { HomeBackgroundManager, HomeBgImageSize } from './HomeBackgroundManager';
import {
  computeHomeBgCoverLayout,
  HOME_BG_COLOR_DEFAULT,
  HOME_BG_DIM_DEFAULT,
  HOME_BG_MODE_COLOR,
  HOME_BG_MODE_DEFAULT,
  HOME_BG_MODE_LOCAL,
  HOME_BG_MODE_OFF,
  HOME_BG_MODE_RANDOM,
  HOME_BG_OPACITY_DEFAULT,
  HOME_BG_POS_X_DEFAULT,
  HOME_BG_POS_Y_DEFAULT,
  HomeBgCoverLayout,
  isHomeBgImageMode,
  normalizeHomeBgColor,
  normalizeHomeBgDim,
  normalizeHomeBgMode,
  normalizeHomeBgOpacity,
  resolveHomeBgEffectiveDim
} from './HomeBackgroundRules';

/**
 * 首页自定义背景渲染层：
 * - 位于首页内容与卡片之下、根背景之上，纯展示层统一 HitTestMode.None 零触控拦截并裁剪边界；
 * - 关闭态完全不渲染，保持原有首页视觉与性能零变化；
 * - 支持本地图片、纯色与随机网络图片，实时消费水平/垂直显示位置（宽图左右移、长图上下移）、透明度与遮罩暗化，深色模式自动追加基础暗化。
 */
@Component
export struct HomeBackgroundView {
  @StorageLink(StorageKeys.HOME_BG_MODE) @Watch('onModeChanged') homeBgMode: string = HOME_BG_MODE_DEFAULT;
  @StorageLink(StorageKeys.HOME_BG_LOCAL_PATH) @Watch('onLocalPathChanged') homeBgLocalPath: string = '';
  @StorageLink(StorageKeys.HOME_BG_RANDOM_PATH) @Watch('onRandomPathChanged') homeBgRandomPath: string = '';
  @StorageLink(StorageKeys.HOME_BG_COLOR) homeBgColor: string = HOME_BG_COLOR_DEFAULT;
  @StorageLink(StorageKeys.HOME_BG_OPACITY) homeBgOpacity: number = HOME_BG_OPACITY_DEFAULT;
  @StorageLink(StorageKeys.HOME_BG_DIM) homeBgDim: number = HOME_BG_DIM_DEFAULT;
  @StorageLink(StorageKeys.HOME_BG_POS_X) homeBgPosX: number = HOME_BG_POS_X_DEFAULT;
  @StorageLink(StorageKeys.HOME_BG_POS_Y) homeBgPosY: number = HOME_BG_POS_Y_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;

  @State private localUri: string = '';
  @State private randomUri: string = '';
  @State private localImgW: number = 0;
  @State private localImgH: number = 0;
  @State private randomImgW: number = 0;
  @State private randomImgH: number = 0;
  @State private boxW: number = 0;
  @State private boxH: number = 0;
  @State private failedUri: string = '';

  private fetchingRandom: boolean = false;
  private disposed: boolean = false;

  aboutToAppear(): void {
    this.refreshUris();
    this.ensureRandomIfNeeded();
  }

  aboutToDisappear(): void {
    this.disposed = true;
  }

  private refreshUris(): void {
    this.localUri = HomeBackgroundManager.resolveImageUri(this.homeBgLocalPath);
    const localSz: HomeBgImageSize = HomeBackgroundManager.resolveImageSize(this.homeBgLocalPath);
    this.localImgW = localSz.width;
    this.localImgH = localSz.height;

    this.randomUri = HomeBackgroundManager.resolveImageUri(this.homeBgRandomPath);
    const randomSz: HomeBgImageSize = HomeBackgroundManager.resolveImageSize(this.homeBgRandomPath);
    this.randomImgW = randomSz.width;
    this.randomImgH = randomSz.height;
  }

  private onModeChanged(): void {
    this.refreshUris();
    this.ensureRandomIfNeeded();
  }

  private onLocalPathChanged(): void {
    this.localUri = HomeBackgroundManager.resolveImageUri(this.homeBgLocalPath);
    const localSz: HomeBgImageSize = HomeBackgroundManager.resolveImageSize(this.homeBgLocalPath);
    this.localImgW = localSz.width;
    this.localImgH = localSz.height;
    this.failedUri = '';
  }

  private onRandomPathChanged(): void {
    this.randomUri = HomeBackgroundManager.resolveImageUri(this.homeBgRandomPath);
    const randomSz: HomeBgImageSize = HomeBackgroundManager.resolveImageSize(this.homeBgRandomPath);
    this.randomImgW = randomSz.width;
    this.randomImgH = randomSz.height;
    this.failedUri = '';
  }

  private ensureRandomIfNeeded(): void {
    if (this.disposed || this.fetchingRandom) {
      return;
    }
    if (normalizeHomeBgMode(this.homeBgMode) !== HOME_BG_MODE_RANDOM) {
      return;
    }
    if (this.randomUri !== '') {
      return;
    }
    this.fetchingRandom = true;
    HomeBackgroundManager.refreshRandomWallpaper().then((res) => {
      this.fetchingRandom = false;
      if (this.disposed || !res.ok || res.relativePath === '') {
        return;
      }
      const s: AppSettings = PrefsStore.settings();
      if (normalizeHomeBgMode(s.homeBgMode) === HOME_BG_MODE_RANDOM && s.homeBgRandomPath === '') {
        s.homeBgRandomPath = res.relativePath;
        s.homeBgPosX = HOME_BG_POS_X_DEFAULT;
        s.homeBgPosY = HOME_BG_POS_Y_DEFAULT;
        PrefsStore.saveSettings(s);
      }
    }).catch(() => {
      this.fetchingRandom = false;
    });
  }

  private activeImageUri(): string {
    const mode: string = normalizeHomeBgMode(this.homeBgMode);
    if (mode === HOME_BG_MODE_LOCAL) {
      return this.localUri;
    }
    if (mode === HOME_BG_MODE_RANDOM) {
      return this.randomUri;
    }
    return '';
  }

  private activeImageW(): number {
    const mode: string = normalizeHomeBgMode(this.homeBgMode);
    if (mode === HOME_BG_MODE_LOCAL) {
      return this.localImgW;
    }
    if (mode === HOME_BG_MODE_RANDOM) {
      return this.randomImgW;
    }
    return 0;
  }

  private activeImageH(): number {
    const mode: string = normalizeHomeBgMode(this.homeBgMode);
    if (mode === HOME_BG_MODE_LOCAL) {
      return this.localImgH;
    }
    if (mode === HOME_BG_MODE_RANDOM) {
      return this.randomImgH;
    }
    return 0;
  }

  private recordFallbackImageSize(uri: string, w: number, h: number): void {
    if (!Number.isFinite(w) || !Number.isFinite(h) || w <= 1 || h <= 1) {
      return;
    }
    if (uri === this.localUri && (this.localImgW <= 0 || this.localImgH <= 0)) {
      this.localImgW = w;
      this.localImgH = h;
    } else if (uri === this.randomUri && (this.randomImgW <= 0 || this.randomImgH <= 0)) {
      this.randomImgW = w;
      this.randomImgH = h;
    }
  }

  private showImage(): boolean {
    const uri: string = this.activeImageUri();
    return uri !== '' && this.failedUri !== uri;
  }

  private coverLayout(): HomeBgCoverLayout {
    const effBoxW: number = this.boxW > 1 ? this.boxW : this.winWidthVp;
    const effBoxH: number = this.boxH > 1 ? this.boxH : this.winHeightVp;
    return computeHomeBgCoverLayout(
      effBoxW,
      effBoxH,
      this.activeImageW(),
      this.activeImageH(),
      this.homeBgPosX,
      this.homeBgPosY
    );
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (normalizeHomeBgMode(this.homeBgMode) === HOME_BG_MODE_COLOR) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(normalizeHomeBgColor(this.homeBgColor))
          .opacity(normalizeHomeBgOpacity(this.homeBgOpacity) / 100)
          .hitTestBehavior(HitTestMode.None)
      } else if (isHomeBgImageMode(this.homeBgMode)) {
        if (this.showImage()) {
          Image(this.activeImageUri())
            .width(this.coverLayout().ready ? this.coverLayout().renderW : '100%')
            .height(this.coverLayout().ready ? this.coverLayout().renderH : '100%')
            .objectFit(ImageFit.Cover)
            .orientation(Format.imageOrientation(this.activeImageUri()))
            .translate({
              x: this.coverLayout().translateX,
              y: this.coverLayout().translateY
            })
            .opacity(normalizeHomeBgOpacity(this.homeBgOpacity) / 100)
            .draggable(false)
            .hitTestBehavior(HitTestMode.None)
            .onComplete((ev) => {
              if (ev !== undefined && ev.width > 0 && ev.height > 0) {
                this.recordFallbackImageSize(this.activeImageUri(), ev.width, ev.height);
              }
            })
            .onError(() => {
              this.failedUri = this.activeImageUri();
            })
        }
      }
      if (normalizeHomeBgMode(this.homeBgMode) !== HOME_BG_MODE_OFF) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#000000')
          .opacity(resolveHomeBgEffectiveDim(normalizeHomeBgDim(this.homeBgDim), this.themeDark) / 100)
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
    .clip(true)
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = Number(newArea.width);
      const h: number = Number(newArea.height);
      if (Number.isFinite(w) && w > 1 && Math.abs(w - this.boxW) > 0.5) {
        this.boxW = w;
      }
      if (Number.isFinite(h) && h > 1 && Math.abs(h - this.boxH) > 0.5) {
        this.boxH = h;
      }
    })
    .hitTestBehavior(HitTestMode.None)
  }
}
