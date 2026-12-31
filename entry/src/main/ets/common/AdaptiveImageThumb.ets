import { Format } from './Format';
import { Tokens } from './Tokens';
import {
  AdaptiveThumbBox,
  buildMasonryColumnIndices,
  lookupAdaptiveImageRatio,
  rememberAdaptiveImageRatio,
  resolveAdaptiveThumbBox,
  ADAPTIVE_IMAGE_RATIO_MAX,
  ADAPTIVE_IMAGE_RATIO_MIN
} from './AdaptiveImageRules';

/**
 * 自适应原图比例缩略图：
 * - 非 fillWidth 模式（评论区配图横滑条）：在 maxWidthVp x maxHeightVp 盒内按原图比例等比收敛，不再固定 1:1 裁切；
 * - fillWidth 模式（动态/专栏多图九宫格与单图）：宽度跟随父容器，高度按原图宽高比自适应（可用 maxHeightVp 封顶），
 *   使用 ImageFit.Cover 仅在比例一致的前提下填满，彻底移除会强制拉伸的固定 sourceSize；
 * - 图片 onComplete 回写全站共享比例缓存并通知父级，首帧若 API 已下发尺寸则直接以真实比例渲染，无跳变。
 */
@Component
export struct AdaptiveAspectImage {
  @Prop @Watch('onSrcChanged') src: string = '';
  @Prop fillWidth: boolean = false;
  @Prop maxWidthVp: number = 152;
  @Prop maxHeightVp: number = 76;
  @Prop fallbackRatio: number = 1;
  @Prop cornerRadius: number = 8;
  @Prop bgColor: string = '#F1F3F7';
  @Prop nodeId: string = '';
  @Prop applyOrientation: boolean = true;
  @Prop dragEnabled: boolean = false;
  @Prop overlayText: string = '';
  @Prop overlayTextSize: number = 14;
  @Prop overlayBgColor: string = '#80000000';
  @Prop badgeText: string = '';
  @Prop enableLongPress: boolean = false;
  onImageClick: () => void = () => {};
  onLongPress: () => void = () => {};
  onNaturalSize: (url: string, width: number, height: number) => void = () => {};
  onBadgeClick: () => void = () => {};
  @State private naturalRatio: number = 0;

  aboutToAppear(): void {
    this.naturalRatio = lookupAdaptiveImageRatio(this.src);
  }

  private onSrcChanged(): void {
    this.naturalRatio = lookupAdaptiveImageRatio(this.src);
  }

  private effectiveRatio(): number {
    let ratio: number = this.naturalRatio;
    if (!Number.isFinite(ratio) || ratio <= 0) {
      ratio = lookupAdaptiveImageRatio(this.src);
    }
    if (!Number.isFinite(ratio) || ratio <= 0) {
      ratio = this.fallbackRatio;
    }
    if (!Number.isFinite(ratio) || ratio <= 0) {
      ratio = 1;
    }
    return Math.max(ADAPTIVE_IMAGE_RATIO_MIN, Math.min(ADAPTIVE_IMAGE_RATIO_MAX, ratio));
  }

  private fitBox(): AdaptiveThumbBox {
    return resolveAdaptiveThumbBox(this.effectiveRatio(), this.maxWidthVp, this.maxHeightVp, this.fallbackRatio);
  }

  private noteNaturalSize(width: number, height: number): void {
    if (!Number.isFinite(width) || !Number.isFinite(height) || width <= 0 || height <= 0) {
      return;
    }
    const nextRatio: number = rememberAdaptiveImageRatio(this.src, width, height);
    if (nextRatio > 0 && Math.abs(nextRatio - this.naturalRatio) > 0.0001) {
      this.naturalRatio = nextRatio;
    }
    this.onNaturalSize(this.src, width, height);
  }

  private resolvedOrientation(): ImageRotateOrientation {
    return this.applyOrientation ? Format.imageOrientation(this.src) : ImageRotateOrientation.AUTO;
  }

  build() {
    if (this.fillWidth) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        Image(this.src)
          .id(this.nodeId)
          .width('100%')
          .aspectRatio(this.effectiveRatio())
          .constraintSize(this.maxHeightVp > 0 ? { maxHeight: this.maxHeightVp } : {})
          .objectFit(ImageFit.Cover)
          .autoResize(true)
          .orientation(this.resolvedOrientation())
          .backgroundColor(this.bgColor)
          .draggable(this.dragEnabled)
          .onComplete((ev) => {
            if (ev !== undefined) {
              this.noteNaturalSize(ev.width, ev.height);
            }
          })
          .onClick(() => {
            this.onImageClick();
          })
          .gesture(
            LongPressGesture({ repeat: false, duration: 400 })
              .onAction(() => {
                if (this.enableLongPress) {
                  this.onLongPress();
                }
              })
          )

        if (this.overlayText !== '') {
          Stack({ alignContent: Alignment.Center }) {
            Text(this.overlayText)
              .fontSize(this.overlayTextSize)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
          }
          .width('100%')
          .aspectRatio(this.effectiveRatio())
          .backgroundColor(this.overlayBgColor)
          .borderRadius(this.cornerRadius)
          .hitTestBehavior(HitTestMode.None)
        }

        if (this.badgeText !== '') {
          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.arrow_up_left_and_arrow_down_right'))
              .fontSize(10)
              .fontColor(['#FFFFFF'])
            Text(this.badgeText)
              .fontSize(9.5)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
          }
          .padding({ left: 7, right: 7, top: 3.5, bottom: 3.5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor('#99000000')
          .margin({ right: 6, bottom: 6 })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.onBadgeClick();
          })
        }
      }
      .width('100%')
      .borderRadius(this.cornerRadius)
      .clip(true)
      .backgroundColor(this.bgColor)
    } else {
      Stack({ alignContent: Alignment.BottomEnd }) {
        Image(this.src)
          .id(this.nodeId)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .autoResize(true)
          .orientation(this.resolvedOrientation())
          .backgroundColor(this.bgColor)
          .draggable(this.dragEnabled)
          .onComplete((ev) => {
            if (ev !== undefined) {
              this.noteNaturalSize(ev.width, ev.height);
            }
          })
          .onClick(() => {
            this.onImageClick();
          })
          .gesture(
            LongPressGesture({ repeat: false, duration: 400 })
              .onAction(() => {
                if (this.enableLongPress) {
                  this.onLongPress();
                }
              })
          )

        if (this.overlayText !== '') {
          Stack({ alignContent: Alignment.Center }) {
            Text(this.overlayText)
              .fontSize(this.overlayTextSize)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
          }
          .width('100%')
          .height('100%')
          .backgroundColor(this.overlayBgColor)
          .borderRadius(this.cornerRadius)
          .hitTestBehavior(HitTestMode.None)
        }
      }
      .width(this.fitBox().width)
      .height(this.fitBox().height)
      .borderRadius(this.cornerRadius)
      .clip(true)
      .backgroundColor(this.bgColor)
    }
  }
}

/**
 * 多图自适应瀑布流（按原图比例逐张计算高度，完整展示不压缩为 1:1）：
 * - 支持 2/3 列（2、4 张时 2 列，其余 3 列由调用方传入 `columns`）；
 * - `maxShown > 0` 时仅渲染前 N 张并在最后一张叠加 +N 遮罩；
 * - `showLargeBadge` 在最后一张右下角渲染「大图」胶囊并回调 `onLargeBadgeClick`；
 * - 每张图片节点 id 为 `idPrefix + 扁平索引`，与原 HeroTransition 大图节点映射契约保持一致。
 */
@Component
export struct AdaptiveImageMasonry {
  @Prop images: string[] = [];
  @Prop columns: number = 3;
  @Prop maxShown: number = 0;
  @Prop gap: number = 6;
  @Prop cornerRadius: number = 8;
  @Prop bgColor: string = '#F1F3F7';
  @Prop idPrefix: string = '';
  @Prop showLargeBadge: boolean = false;
  @Prop enableLongPress: boolean = false;
  onImageClick: (idx: number) => void = () => {};
  onImageLongPress: (idx: number) => void = () => {};
  onLargeBadgeClick: () => void = () => {};

  private columnsData(): number[][] {
    return buildMasonryColumnIndices(this.images.length, this.columns, this.maxShown);
  }

  private visibleCount(): number {
    const count: number = this.images.length;
    return this.maxShown > 0 ? Math.min(count, this.maxShown) : count;
  }

  private hasOverflow(): boolean {
    return this.maxShown > 0 && this.images.length > this.maxShown;
  }

  private cellOverlay(idx: number): string {
    if (this.hasOverflow() && idx === this.visibleCount() - 1) {
      return '+' + String(this.images.length - this.maxShown);
    }
    return '';
  }

  private isLastVisible(idx: number): boolean {
    return idx === this.visibleCount() - 1;
  }

  build() {
    if (this.images.length > 0) {
      Row({ space: this.gap }) {
        ForEach(this.columnsData(), (col: number[], cIdx: number) => {
          Column({ space: this.gap }) {
            ForEach(col, (idx: number) => {
              AdaptiveAspectImage({
                src: this.images[idx],
                fillWidth: true,
                maxWidthVp: 0,
                maxHeightVp: 0,
                fallbackRatio: 1,
                cornerRadius: this.cornerRadius,
                bgColor: this.bgColor,
                nodeId: this.idPrefix + String(idx),
                overlayText: this.cellOverlay(idx),
                overlayTextSize: 14,
                overlayBgColor: '#80000000',
                badgeText: (this.showLargeBadge && this.isLastVisible(idx)) ? '大图' : '',
                enableLongPress: this.enableLongPress,
                onImageClick: () => {
                  this.onImageClick(idx);
                },
                onLongPress: () => {
                  this.onImageLongPress(idx);
                },
                onBadgeClick: () => {
                  this.onLargeBadgeClick();
                }
              })
            }, (idx: number) => this.idPrefix + String(idx))
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }, (col: number[], cIdx: number) => this.idPrefix + 'col_' + String(cIdx))
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
    }
  }
}
