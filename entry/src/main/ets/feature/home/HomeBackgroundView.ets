import { StorageKeys } from '../../common/StorageKeys';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { HomeBackgroundManager } from './HomeBackgroundManager';
import {
  HOME_BG_COLOR_DEFAULT,
  HOME_BG_DIM_DEFAULT,
  HOME_BG_MODE_COLOR,
  HOME_BG_MODE_DEFAULT,
  HOME_BG_MODE_LOCAL,
  HOME_BG_MODE_OFF,
  HOME_BG_MODE_RANDOM,
  HOME_BG_OPACITY_DEFAULT,
  normalizeHomeBgColor,
  normalizeHomeBgDim,
  normalizeHomeBgMode,
  normalizeHomeBgOpacity,
  resolveHomeBgEffectiveDim
} from './HomeBackgroundRules';

/**
 * 首页自定义背景渲染层：
 * - 位于首页内容与卡片之下、根背景之上，纯展示层统一 HitTestMode.None 零触控拦截；
 * - 关闭态完全不渲染，保持原有首页视觉与性能零变化；
 * - 支持本地图片、纯色与随机网络图片，透明度与遮罩暗化实时生效，深色模式自动追加基础暗化。
 */
@Component
export struct HomeBackgroundView {
  @StorageLink(StorageKeys.HOME_BG_MODE) @Watch('onModeChanged') homeBgMode: string = HOME_BG_MODE_DEFAULT;
  @StorageLink(StorageKeys.HOME_BG_LOCAL_PATH) @Watch('onLocalPathChanged') homeBgLocalPath: string = '';
  @StorageLink(StorageKeys.HOME_BG_RANDOM_PATH) @Watch('onRandomPathChanged') homeBgRandomPath: string = '';
  @StorageLink(StorageKeys.HOME_BG_COLOR) homeBgColor: string = HOME_BG_COLOR_DEFAULT;
  @StorageLink(StorageKeys.HOME_BG_OPACITY) homeBgOpacity: number = HOME_BG_OPACITY_DEFAULT;
  @StorageLink(StorageKeys.HOME_BG_DIM) homeBgDim: number = HOME_BG_DIM_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;

  @State private localUri: string = '';
  @State private randomUri: string = '';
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
    this.randomUri = HomeBackgroundManager.resolveImageUri(this.homeBgRandomPath);
  }

  private onModeChanged(): void {
    this.refreshUris();
    this.ensureRandomIfNeeded();
  }

  private onLocalPathChanged(): void {
    this.localUri = HomeBackgroundManager.resolveImageUri(this.homeBgLocalPath);
    this.failedUri = '';
  }

  private onRandomPathChanged(): void {
    this.randomUri = HomeBackgroundManager.resolveImageUri(this.homeBgRandomPath);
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

  private showImage(): boolean {
    const uri: string = this.activeImageUri();
    return uri !== '' && this.failedUri !== uri;
  }

  build() {
    Stack() {
      if (normalizeHomeBgMode(this.homeBgMode) === HOME_BG_MODE_COLOR) {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(normalizeHomeBgColor(this.homeBgColor))
          .opacity(normalizeHomeBgOpacity(this.homeBgOpacity) / 100)
      } else if (normalizeHomeBgMode(this.homeBgMode) === HOME_BG_MODE_LOCAL ||
        normalizeHomeBgMode(this.homeBgMode) === HOME_BG_MODE_RANDOM) {
        if (this.showImage()) {
          Image(this.activeImageUri())
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
            .opacity(normalizeHomeBgOpacity(this.homeBgOpacity) / 100)
            .draggable(false)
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
      }
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.None)
  }
}
