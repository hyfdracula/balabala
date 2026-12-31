import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { Haptics } from './Haptics';
import { HeroTransition } from './HeroTransition';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { Toast } from './Toast';
import { ThemePalette } from './Tokens';
import { UploadedDynPic } from './Types';
import { BiliUserApi } from '../core/api/BiliUserApi';
import { BiliHttp } from '../core/net/BiliHttp';
import { PrefsStore } from '../core/storage/PrefsStore';
import { AdaptiveAspectImage } from './AdaptiveImageThumb';
import { lookupAdaptiveImageRatio, resolveAdaptiveThumbBox } from './AdaptiveImageRules';
import { resolveCommentThumbRadius } from '../feature/player/PlayerInfoBoxStylePolicy';

/**
 * 评论区选图并上传至 B 站 BFS 图床的通用助手：
 * 统一供视频评论、楼中楼回复、动态评论、Story 评论与专栏评论复用，最多支持 9 张图片。
 */
export async function pickAndUploadCommentPics(
  existing: UploadedDynPic[],
  maxTotal: number = 9,
  onUploadingChange?: (uploading: boolean) => void
): Promise<UploadedDynPic[] | null> {
  if (!BiliHttp.hasLoginCookie()) {
    Toast.info('请先登录 B 站账号后再发送图片评论');
    return null;
  }
  const remain: number = Math.max(0, maxTotal - existing.length);
  if (remain <= 0) {
    Toast.info('最多可添加 ' + maxTotal + ' 张图片');
    return null;
  }
  try {
    const opts: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
    opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
    opts.maxSelectNumber = remain;
    const picker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
    const res: photoAccessHelper.PhotoSelectResult = await picker.select(opts);
    if (res.photoUris === undefined || res.photoUris.length === 0) {
      return null;
    }
    if (onUploadingChange !== undefined) {
      onUploadingChange(true);
    }
    const next: UploadedDynPic[] = existing.slice();
    let uploadedNow: number = 0;
    for (let i = 0; i < res.photoUris.length; i++) {
      const up: UploadedDynPic | null = await BiliUserApi.uploadDynamicImage(res.photoUris[i]);
      if (up !== null) {
        next.push(up);
        uploadedNow += 1;
      }
    }
    if (onUploadingChange !== undefined) {
      onUploadingChange(false);
    }
    if (uploadedNow > 0) {
      Haptics.success();
      Toast.ok('已添加图片（' + next.length + '/' + maxTotal + '）');
      return next;
    }
    Toast.err('图片上传失败，请检查登录状态或网络');
    return null;
  } catch (_e) {
    if (onUploadingChange !== undefined) {
      onUploadingChange(false);
    }
    return null;
  }
}

/**
 * 评论区已选图片缩略图预览条（支持单张删除与上传中状态展示）。
 */
@Component
export struct CommentPicStrip {
  @Prop pics: UploadedDynPic[] = [];
  @Prop uploading: boolean = false;
  @Prop maxTotal: number = 9;
  onRemove: (idx: number) => void = () => {};
  onAddMore: () => void = () => {};
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  private readonly previewPrefix: string = HeroTransition.allocId('cpic');

  private thumbRadius(): number {
    return resolveCommentThumbRadius(this.playerInfoBoxStyle);
  }

  build() {
    if (this.pics.length > 0 || this.uploading) {
      Scroll() {
        Row({ space: 8 }) {
          ForEach(this.pics, (pic: UploadedDynPic, idx: number) => {
            Stack({ alignContent: Alignment.TopEnd }) {
              AdaptiveAspectImage({
                src: pic.imgSrc,
                fillWidth: false,
                maxWidthVp: 120,
                maxHeightVp: 60,
                fallbackRatio: 1,
                cornerRadius: this.thumbRadius(),
                bgColor: this.pal.surface2,
                nodeId: this.previewPrefix + '_' + String(idx),
                applyOrientation: true,
                dragEnabled: false
              })
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(10)
                  .fontColor(['#FFFFFF'])
              }
              .width(18)
              .height(18)
              .borderRadius(9)
              .backgroundColor('#A6000000')
              .margin({ top: 3, right: 3 })
              .onClick(() => {
                Haptics.soft();
                this.onRemove(idx);
              })
            }
          }, (pic: UploadedDynPic, idx: number) => pic.imgSrc + '_' + idx)

          if (this.uploading) {
            Column({ space: 3 }) {
              LoadingProgress().width(18).height(18).color(this.pal.accent)
              Text('上传中').fontSize(9.5).fontColor(this.pal.dim2)
            }
            .width(60)
            .height(60)
            .borderRadius(this.thumbRadius())
            .backgroundColor(this.pal.surface2)
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          } else if (this.pics.length < this.maxTotal) {
            Column({ space: 2 }) {
              SymbolGlyph($r('sys.symbol.plus'))
                .fontSize(16)
                .fontColor([this.pal.dim])
              Text(this.pics.length + '/' + this.maxTotal)
                .fontSize(9.5)
                .fontColor(this.pal.dim2)
            }
            .width(60)
            .height(60)
            .borderRadius(this.thumbRadius())
            .backgroundColor(this.pal.surface2)
            .border({ width: 0.5, color: this.pal.line })
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            .onClick(() => {
              Haptics.tap();
              this.onAddMore();
            })
          }
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .align(Alignment.Start)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.None)
      .nestedScroll({
        scrollForward: NestedScrollMode.SELF_FIRST,
        scrollBackward: NestedScrollMode.SELF_FIRST
      })
      .width('100%')
    }
  }
}

/**
 * 评论区已发布图片缩略图条（横向可滚支持全部多图，点击打开全屏大图查看与保存）。
 */
@Component
export struct CommentImageStrip {
  @Prop images: string[] = [];
  @Prop thumbSize: number = 76;
  @Prop keyPrefix: string = 'cimg';
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private readonly heroPrefix: string = HeroTransition.allocId('cimg');
  private readonly stripScroller: Scroller = new Scroller();
  @State private stripWidthVp: number = 0;
  @State private ratioRev: number = 0;

  private thumbRadius(): number {
    return resolveCommentThumbRadius(this.playerInfoBoxStyle);
  }

  private maxThumbWidth(): number {
    return Math.max(this.thumbSize, Math.round(this.thumbSize * 2));
  }

  private thumbBoxWidth(imgUrl: string): number {
    if (this.ratioRev < 0) {
      return this.thumbSize;
    }
    const box = resolveAdaptiveThumbBox(
      lookupAdaptiveImageRatio(imgUrl),
      this.maxThumbWidth(),
      this.thumbSize,
      1
    );
    return box.width;
  }

  private contentWidthVp(): number {
    const count: number = this.images.length;
    if (count <= 0) {
      return 0;
    }
    let total: number = 0;
    for (let i = 0; i < count; i++) {
      total += this.thumbBoxWidth(this.images[i]);
    }
    return total + (count - 1) * 6;
  }

  private canScrollHoriz(): boolean {
    if (this.images.length <= 1) {
      return false;
    }
    if (this.stripWidthVp > 1) {
      return this.contentWidthVp() > (this.stripWidthVp + 2);
    }
    return this.images.length > 3;
  }

  private judgeStripPan(event: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult {
    if (!current.isBuiltIn() || current.getType() !== GestureControl.GestureType.PAN_GESTURE) {
      return GestureJudgeResult.CONTINUE;
    }
    if (!this.canScrollHoriz()) {
      return GestureJudgeResult.REJECT;
    }
    const panEvt: PanGestureEvent = event as PanGestureEvent;
    const dx: number = Number.isFinite(panEvt.offsetX) ? panEvt.offsetX : 0;
    const dy: number = Number.isFinite(panEvt.offsetY) ? panEvt.offsetY : 0;
    const vx: number = Number.isFinite(panEvt.velocityX) ? panEvt.velocityX : 0;
    const vy: number = Number.isFinite(panEvt.velocityY) ? panEvt.velocityY : 0;
    const absX: number = Math.abs(dx);
    const absY: number = Math.abs(dy);
    if (absY > 0 && absX < absY * 1.15) {
      return GestureJudgeResult.REJECT;
    }
    if (absX === 0 && absY === 0 && Math.abs(vy) > 0 && Math.abs(vx) < Math.abs(vy) * 1.15) {
      return GestureJudgeResult.REJECT;
    }
    let atStart: boolean = false;
    let atEnd: boolean = false;
    const targetInfo: EventTargetInfo = current.getEventTargetInfo();
    if (targetInfo instanceof ScrollableTargetInfo) {
      atStart = targetInfo.isBegin();
      atEnd = targetInfo.isEnd();
    } else {
      try {
        const curX: number = this.stripScroller.currentOffset().xOffset;
        atStart = !Number.isFinite(curX) || curX <= 1;
        atEnd = this.stripScroller.isAtEnd();
      } catch (_e) {
        atStart = true;
      }
    }
    if (atStart && atEnd) {
      return GestureJudgeResult.REJECT;
    }
    const dirX: number = absX > 0.5 ? dx : vx;
    if (atStart && dirX > 0) {
      return GestureJudgeResult.REJECT;
    }
    if (atEnd && dirX < 0) {
      return GestureJudgeResult.REJECT;
    }
    return GestureJudgeResult.CONTINUE;
  }

  build() {
    if (this.images.length > 0) {
      Scroll(this.stripScroller) {
        Row({ space: 6 }) {
          ForEach(this.images, (imgUrl: string, imgIdx: number) => {
            AdaptiveAspectImage({
              src: imgUrl,
              fillWidth: false,
              maxWidthVp: this.maxThumbWidth(),
              maxHeightVp: this.thumbSize,
              fallbackRatio: 1,
              cornerRadius: this.thumbRadius(),
              bgColor: this.pal.surface2,
              nodeId: this.heroPrefix + '_' + String(imgIdx),
              applyOrientation: true,
              dragEnabled: false,
              onNaturalSize: (url: string, natW: number, natH: number) => {
                if (natW > 0 && natH > 0) {
                  HeroTransition.recordImageNaturalSize(url, natW, natH);
                  this.ratioRev += 1;
                }
              },
              onImageClick: () => {
                Haptics.tap();
                const ids: string[] = [];
                for (let i = 0; i < this.images.length; i++) {
                  ids.push(this.heroPrefix + '_' + String(i));
                }
                HeroTransition.openBigImageGallery(
                  this.getUIContext(),
                  this.images,
                  imgIdx,
                  ids,
                  this.thumbRadius(),
                  this.heroPrefix + '_strip'
                );
              }
            })
          }, (imgUrl: string, imgIdx: number) => this.keyPrefix + '_' + imgIdx + '_' + imgUrl)
        }
      }
      .id(this.heroPrefix + '_strip')
      .scrollable(this.canScrollHoriz() ? ScrollDirection.Horizontal : ScrollDirection.None)
      .enableScrollInteraction(this.canScrollHoriz())
      .align(Alignment.Start)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.None)
      .nestedScroll({
        scrollForward: NestedScrollMode.SELF_FIRST,
        scrollBackward: NestedScrollMode.SELF_FIRST
      })
      .onSizeChange((_oldVal: SizeOptions, newVal: SizeOptions) => {
        const w: number = Number(newVal.width);
        if (Number.isFinite(w) && w > 20 && Math.abs(w - this.stripWidthVp) > 0.5) {
          this.stripWidthVp = w;
        }
      })
      .onGestureRecognizerJudgeBegin((event: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult => {
        return this.judgeStripPan(event, current);
      })
      .width('100%')
      .padding({ top: 4 })
    }
  }
}
