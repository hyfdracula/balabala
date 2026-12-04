import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { Haptics } from './Haptics';
import { HeroTransition } from './HeroTransition';
import { Toast } from './Toast';
import { Tokens } from './Tokens';
import { UploadedDynPic } from './Types';
import { BiliUserApi } from '../core/api/BiliUserApi';
import { BiliHttp } from '../core/net/BiliHttp';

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

  build() {
    if (this.pics.length > 0 || this.uploading) {
      Scroll() {
        Row({ space: 8 }) {
          ForEach(this.pics, (pic: UploadedDynPic, idx: number) => {
            Stack({ alignContent: Alignment.TopEnd }) {
              Image(pic.imgSrc)
                .width(60)
                .height(60)
                .borderRadius(8)
                .objectFit(ImageFit.Cover)
                .backgroundColor(Tokens.surface2)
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
            .width(60)
            .height(60)
          }, (pic: UploadedDynPic, idx: number) => pic.imgSrc + '_' + idx)

          if (this.uploading) {
            Column({ space: 3 }) {
              LoadingProgress().width(18).height(18).color(Tokens.accent)
              Text('上传中').fontSize(9.5).fontColor(Tokens.dim2)
            }
            .width(60)
            .height(60)
            .borderRadius(8)
            .backgroundColor(Tokens.surface2)
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
          } else if (this.pics.length < this.maxTotal) {
            Column({ space: 2 }) {
              SymbolGlyph($r('sys.symbol.plus'))
                .fontSize(16)
                .fontColor([Tokens.dim])
              Text(this.pics.length + '/' + this.maxTotal)
                .fontSize(9.5)
                .fontColor(Tokens.dim2)
            }
            .width(60)
            .height(60)
            .borderRadius(8)
            .backgroundColor(Tokens.surface2)
            .border({ width: 0.5, color: Tokens.line })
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

  private readonly heroPrefix: string = HeroTransition.allocId('cimg');

  build() {
    if (this.images.length > 0) {
      Scroll() {
        Row({ space: 6 }) {
          ForEach(this.images, (imgUrl: string, imgIdx: number) => {
            Image(imgUrl)
              .id(this.heroPrefix + '_' + imgIdx)
              .width(this.thumbSize)
              .height(this.thumbSize)
              .borderRadius(8)
              .objectFit(ImageFit.Cover)
              .backgroundColor(Tokens.surface2)
              .onClick(() => {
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
                  8,
                  this.heroPrefix + '_strip'
                );
              })
          }, (imgUrl: string, imgIdx: number) => this.keyPrefix + '_' + imgIdx + '_' + imgUrl)
        }
      }
      .id(this.heroPrefix + '_strip')
      .scrollable(ScrollDirection.Horizontal)
      .align(Alignment.Start)
      .scrollBar(BarState.Off)
      .width('100%')
      .padding({ top: 4 })
    }
  }
}
