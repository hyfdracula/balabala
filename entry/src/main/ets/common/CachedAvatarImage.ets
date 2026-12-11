import { AvatarCache } from '../core/storage/AvatarCache';
import { Tokens } from './Tokens';

/**
 * 带本地预取缓存加速的圆形头像组件：
 * - 命中 AvatarCache 时直接同步解码本地 file:// URI（零灰圈等待）；
 * - 未命中时自动复用 AvatarCache 在途 RCP 长连接下载，超时或异常时无缝回退原始网络链接，避免重复拉取与破图。
 */
@Component
export struct CachedAvatarImage {
  @Prop @Watch('onSrcUrlChange') srcUrl: string = '';
  @Prop avatarSize: number = 34;
  onTap?: () => void = undefined;

  @StorageLink('themeDark') themeDark: boolean = false;
  @State private displaySrc: string = '';
  @State private isLocalUri: boolean = false;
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
    this.resolveAvatar();
  }

  private resolveAvatar(): void {
    this.clearFallbackTimer();
    const seq: number = ++this.reqSeq;
    this.localFailed = false;
    const url: string = this.srcUrl.trim();
    if (url === '') {
      this.displaySrc = '';
      this.isLocalUri = false;
      return;
    }
    const localUri: string = AvatarCache.resolveLocal(url);
    if (localUri !== '') {
      this.displaySrc = localUri;
      this.isLocalUri = true;
      return;
    }
    // 未命中磁盘缓存：先挂接 RCP 预取池（复用在途下载，不重复请求），弱网 900ms 未回落则兜底直连
    this.displaySrc = '';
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

  build() {
    if (this.displaySrc !== '') {
      Image(this.displaySrc)
        .width(this.avatarSize)
        .height(this.avatarSize)
        .borderRadius(this.avatarSize / 2)
        .objectFit(ImageFit.Cover)
        .backgroundColor(Tokens.surface2)
        .syncLoad(this.isLocalUri)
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
        .backgroundColor(Tokens.surface2)
        .flexShrink(0)
        .onClick(() => {
          if (this.onTap !== undefined) {
            this.onTap();
          }
        })
    }
  }
}
