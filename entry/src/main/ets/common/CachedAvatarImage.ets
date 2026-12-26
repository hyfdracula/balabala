import { AvatarCache } from '../core/storage/AvatarCache';
import { OfficialVerifyBadge } from './OfficialVerifyBadge';
import { normalizeOfficialVerifyType } from './OfficialVerifyRules';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { ThemePalette, Tokens } from './Tokens';

/**
 * 带本地预取缓存加速的圆形头像组件：
 * - 命中 AvatarCache 时直接同步解码本地 file:// URI（零灰圈等待）；
 * - 未命中时自动复用 AvatarCache 在途 RCP 长连接下载，超时或异常时无缝回退原始网络链接，避免重复拉取与破图。
 */
@Component
export struct CachedAvatarImage {
  @Prop @Watch('onSrcUrlChange') srcUrl: string = '';
  @Prop avatarSize: number = 34;
  @Prop officialVerify: number = -1;
  onTap?: () => void = undefined;

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @State private displaySrc: string = '';
  private isLocalUri: boolean = false;
  private lastResolvedUrl: string = '';
  private reqSeq: number = 0;
  private disposed: boolean = false;
  private fallbackTimer: number = -1;
  private localFailed: boolean = false;

  aboutToAppear(): void {
    this.disposed = false;
    this.resolveAvatar();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.clearFallbackTimer();
  }

  private clearFallbackTimer(): void {
    if (this.fallbackTimer >= 0) {
      clearTimeout(this.fallbackTimer);
      this.fallbackTimer = -1;
    }
  }

  private onSrcUrlChange(): void {
    const nextUrl: string = this.srcUrl.trim();
    if (nextUrl === this.lastResolvedUrl) {
      return;
    }
    const seq: number = ++this.reqSeq;
    // 宿主 @Reusable 组件在 aboutToReuse 重建阶段同步更新 @Prop srcUrl 时，通过微任务提交 @State 更新，
    // 规避 ArkUI `call markNeedUpdate in rebuild` 重入告警且在首帧合成前零延迟生效
    Promise.resolve().then(() => {
      if (!this.disposed && seq === this.reqSeq) {
        this.resolveAvatar();
      }
    });
  }

  private resolveAvatar(): void {
    this.clearFallbackTimer();
    const seq: number = ++this.reqSeq;
    this.localFailed = false;
    const url: string = this.srcUrl.trim();
    this.lastResolvedUrl = url;
    if (url === '') {
      if (this.displaySrc !== '') {
        this.displaySrc = '';
      }
      this.isLocalUri = false;
      return;
    }
    const localUri: string = AvatarCache.resolveLocal(url);
    if (localUri !== '') {
      if (this.displaySrc !== localUri) {
        this.displaySrc = localUri;
      }
      this.isLocalUri = true;
      return;
    }
    // 未命中磁盘缓存：先挂接 RCP 预取池（复用在途下载，不重复请求），弱网 900ms 未回落则兜底直连
    if (this.displaySrc !== '') {
      this.displaySrc = '';
    }
    this.isLocalUri = false;
    this.fallbackTimer = setTimeout(() => {
      this.fallbackTimer = -1;
      if (!this.disposed && seq === this.reqSeq && this.displaySrc === '') {
        this.displaySrc = url;
        this.isLocalUri = false;
      }
    }, 900);
    void AvatarCache.ensure(url).then((uri: string) => {
      this.clearFallbackTimer();
      if (this.disposed || seq !== this.reqSeq) {
        return;
      }
      if (uri !== '') {
        if (this.displaySrc === '') {
          this.displaySrc = uri;
          this.isLocalUri = true;
        }
      } else if (this.displaySrc === '') {
        this.displaySrc = url;
        this.isLocalUri = false;
      }
    });
  }

  private normalizedVerify(): number {
    return normalizeOfficialVerifyType(this.officialVerify);
  }

  build() {
    if (this.normalizedVerify() >= 0) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        if (this.displaySrc !== '') {
          Image(this.displaySrc)
            .width(this.avatarSize)
            .height(this.avatarSize)
            .borderRadius(this.avatarSize / 2)
            .objectFit(ImageFit.Cover)
            .backgroundColor(this.pal.surface2)
            .syncLoad(false)
            .sourceSize({ width: 96, height: 96 })
            .onError(() => {
              if (this.isLocalUri && !this.localFailed && this.srcUrl !== '') {
                this.localFailed = true;
                AvatarCache.invalidate(this.srcUrl);
                this.isLocalUri = false;
                this.displaySrc = this.srcUrl;
              }
            })
        } else {
          Row()
            .width(this.avatarSize)
            .height(this.avatarSize)
            .borderRadius(this.avatarSize / 2)
            .backgroundColor(this.pal.surface2)
        }
        OfficialVerifyBadge({
          verifyType: this.normalizedVerify(),
          avatarSize: this.avatarSize
        })
      }
      .width(this.avatarSize)
      .height(this.avatarSize)
      .clip(false)
      .flexShrink(0)
      .onClick(() => {
        if (this.onTap !== undefined) {
          this.onTap();
        }
      })
    } else if (this.displaySrc !== '') {
      Image(this.displaySrc)
        .width(this.avatarSize)
        .height(this.avatarSize)
        .borderRadius(this.avatarSize / 2)
        .objectFit(ImageFit.Cover)
        .backgroundColor(this.pal.surface2)
        .syncLoad(false)
        .sourceSize({ width: 96, height: 96 })
        .flexShrink(0)
        .onError(() => {
          if (this.isLocalUri && !this.localFailed && this.srcUrl !== '') {
            this.localFailed = true;
            AvatarCache.invalidate(this.srcUrl);
            this.isLocalUri = false;
            this.displaySrc = this.srcUrl;
          }
        })
        .onClick(() => {
          if (this.onTap !== undefined) {
            this.onTap();
          }
        })
    } else {
      Row()
        .width(this.avatarSize)
        .height(this.avatarSize)
        .borderRadius(this.avatarSize / 2)
        .backgroundColor(this.pal.surface2)
        .flexShrink(0)
        .onClick(() => {
          if (this.onTap !== undefined) {
            this.onTap();
          }
        })
    }
  }
}
