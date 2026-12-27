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

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @State private asyncDisplaySrc: string = '';
  @State private failedLocalUrl: string = '';
  private asyncDisplayForUrl: string = '';
  private lastResolvedUrl: string = '';
  private reqSeq: number = 0;
  private disposed: boolean = false;
  private fallbackTimer: number = -1;

  aboutToAppear(): void {
    this.disposed = false;
    this.resolveAvatarIfNeeded(false);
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
    this.clearFallbackTimer();
    const seq: number = ++this.reqSeq;
    // 本地内存/磁盘索引已命中时零微任务、零 @State 二次刷新，直接由 currentDisplaySrc() 在当前帧同步出图
    if (nextUrl === '' || (this.failedLocalUrl !== nextUrl && AvatarCache.resolveLocal(nextUrl) !== '')) {
      this.lastResolvedUrl = nextUrl;
      return;
    }
    // 宿主 @Reusable 组件在 aboutToReuse 重建阶段同步更新 @Prop srcUrl 且未命中缓存时，通过微任务触发异步拉取，
    // 规避 ArkUI `call markNeedUpdate in rebuild` 重入告警
    Promise.resolve().then(() => {
      if (!this.disposed && seq === this.reqSeq) {
        this.resolveAvatarIfNeeded(true);
      }
    });
  }

  private resolveAvatarIfNeeded(fromWatch: boolean): void {
    this.clearFallbackTimer();
    const seq: number = ++this.reqSeq;
    const url: string = this.srcUrl.trim();
    this.lastResolvedUrl = url;
    if (url === '') {
      this.asyncDisplayForUrl = '';
      if (this.asyncDisplaySrc !== '') {
        this.asyncDisplaySrc = '';
      }
      return;
    }
    if (this.failedLocalUrl !== url) {
      const localUri: string = AvatarCache.resolveLocal(url);
      if (localUri !== '') {
        if (fromWatch && this.asyncDisplayForUrl !== '') {
          this.asyncDisplayForUrl = '';
        }
        return;
      }
    } else {
      return;
    }
    // 未命中磁盘缓存：挂接 RCP 预取池（复用在途下载，不重复请求），弱网 900ms 未回落则兜底直连
    this.asyncDisplayForUrl = url;
    if (this.asyncDisplaySrc !== '') {
      this.asyncDisplaySrc = '';
    }
    this.fallbackTimer = setTimeout(() => {
      this.fallbackTimer = -1;
      if (!this.disposed && seq === this.reqSeq && this.srcUrl.trim() === url && this.currentDisplaySrc() === '') {
        this.asyncDisplayForUrl = url;
        this.asyncDisplaySrc = url;
      }
    }, 900);
    void AvatarCache.ensure(url).then((uri: string) => {
      this.clearFallbackTimer();
      if (this.disposed || seq !== this.reqSeq || this.srcUrl.trim() !== url) {
        return;
      }
      const nextSrc: string = uri !== '' ? uri : url;
      if (this.asyncDisplayForUrl !== url || this.asyncDisplaySrc !== nextSrc) {
        this.asyncDisplayForUrl = url;
        this.asyncDisplaySrc = nextSrc;
      }
    });
  }

  private currentDisplaySrc(): string {
    const url: string = this.srcUrl.trim();
    if (url === '') {
      return '';
    }
    if (this.failedLocalUrl === url) {
      return url;
    }
    const localUri: string = AvatarCache.resolveLocal(url);
    if (localUri !== '') {
      return localUri;
    }
    return this.asyncDisplayForUrl === url ? this.asyncDisplaySrc : '';
  }

  private handleLocalAvatarError(): void {
    const url: string = this.srcUrl.trim();
    if (url === '' || this.failedLocalUrl === url) {
      return;
    }
    const cur: string = this.currentDisplaySrc();
    if (cur.startsWith('file://')) {
      AvatarCache.invalidate(url);
      this.failedLocalUrl = url;
    }
  }

  private normalizedVerify(): number {
    return normalizeOfficialVerifyType(this.officialVerify);
  }

  build() {
    if (this.normalizedVerify() >= 0) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        if (this.currentDisplaySrc() !== '') {
          Image(this.currentDisplaySrc())
            .width(this.avatarSize)
            .height(this.avatarSize)
            .borderRadius(this.avatarSize / 2)
            .objectFit(ImageFit.Cover)
            .backgroundColor(this.pal.surface2)
            .syncLoad(false)
            .sourceSize({ width: 96, height: 96 })
            .onError(() => {
              this.handleLocalAvatarError();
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
    } else if (this.currentDisplaySrc() !== '') {
      Image(this.currentDisplaySrc())
        .width(this.avatarSize)
        .height(this.avatarSize)
        .borderRadius(this.avatarSize / 2)
        .objectFit(ImageFit.Cover)
        .backgroundColor(this.pal.surface2)
        .syncLoad(false)
        .sourceSize({ width: 96, height: 96 })
        .flexShrink(0)
        .onError(() => {
          this.handleLocalAvatarError();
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
