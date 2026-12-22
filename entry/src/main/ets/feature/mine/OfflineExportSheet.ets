import { BusinessError } from '@kit.BasicServicesKit';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Tokens } from '../../common/Tokens';
import { OfflineCacheItem } from '../../common/Types';

/**
 * 离线缓存视频「保存至系统图库 / 系统分享 / 导出至文件夹」底部半模态操作面板：
 * - 独立抽离自 PersonalHubPage.ets，放置于固定非滚动半模态中，避免 SaveButton 在 List 滚动裁剪边沿触发安全控件校验失败；
 * - 主操作采用鸿蒙原生安全控件 SaveButton（SAVE_TO_GALLERY），高对比纯色底保证全主题与深浅色均通过系统样式校验；
 * - 同屏提供 Share Kit 本地 MP4 直享与传统 DocumentViewPicker 导出系统文件夹入口，兼顾发送分享与归档习惯。
 */
@Component
export struct OfflineExportSheetView {
  @Prop item: OfflineCacheItem | null = null;
  @Prop savingGallery: boolean = false;
  @Prop sharingVideo: boolean = false;
  @Prop bottomInset: number = 20;

  onClose: () => void = () => {};
  onSaveToGallery: (result: SaveButtonOnClickResult, error?: BusinessError<void>) => void = () => {};
  onShareVideoFile: () => void = () => {};
  onExportSystemFolder: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  private saveBtnBg(): string {
    return this.themeDark ? '#FFF2F4F8' : '#FF18191C';
  }

  private saveBtnFg(): string {
    return this.themeDark ? '#FF111318' : '#FFFFFFFF';
  }

  private displayItemTitle(): string {
    if (this.item === null) {
      return '离线缓存视频';
    }
    const pt: string = (this.item.partTitle ?? '').trim();
    if (pt !== '' && pt !== this.item.title) {
      return this.item.title + ' · ' + pt;
    }
    return this.item.title !== '' ? this.item.title : this.item.bvid;
  }

  build() {
    Column({ space: 14 }) {
      Row({ space: 10 }) {
        Column({ space: 3 }) {
          Row({ space: 6 }) {
            Text('保存与分享视频')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
            if (this.item !== null && this.item.savedToGallery === true) {
              Text('已存图库')
                .fontSize(10.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.ok)
                .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.surface2)
            }
          }
          .alignItems(VerticalAlign.Center)

          if (this.item !== null) {
            Text(this.displayItemTitle())
              .fontSize(12)
              .fontColor(Tokens.dim)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(
              (this.item.qualityLabel !== '' ? (this.item.qualityLabel + ' · ') : '') +
              Format.bytes(this.item.sizeBytes) +
              (this.item.durationSec > 0 ? (' · ' + Format.duration(this.item.durationSec)) : '')
            )
              .fontSize(11)
              .fontColor(Tokens.dim2)
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([Tokens.dim])
        }
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor(Tokens.surface2)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .onClick(() => {
          this.onClose();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      // 1. 主推荐动作：原生安全控件 SaveButton 一键保存到系统图库
      Column({ space: 6 }) {
        Row() {
          SaveButton({
            icon: SaveIconStyle.FULL_FILLED,
            text: SaveDescription.SAVE_TO_GALLERY,
            buttonType: ButtonType.Capsule
          })
            .id('offline_export_save_gallery_btn')
            .height(42)
            .iconSize(16)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.saveBtnFg())
            .iconColor(this.saveBtnFg())
            .backgroundColor(this.saveBtnBg())
            .textIconSpace(6)
            .padding({ left: 26, right: 26, top: 10, bottom: 10 })
            .userCancelEvent(true)
            .enabled(!this.savingGallery)
            .onClick((_event: ClickEvent, result: SaveButtonOnClickResult, error?: BusinessError<void>) => {
              this.onSaveToGallery(result, error);
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)

        Text(this.savingGallery
          ? '正在写入系统图库，请稍候...'
          : '保存后可在系统图库、微信、QQ 中直接发送（无需额外权限）')
          .fontSize(11)
          .fontColor(Tokens.dim2)
          .textAlign(TextAlign.Center)
          .width('100%')
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 14, bottom: 12 })
      .borderRadius(Tokens.rCard)
      .backgroundColor(Tokens.surface2)

      // 2. 次级直享与文件导出动作
      Column({ space: 8 }) {
        Row({ space: 12 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.arrowshape_turn_up_right'))
              .fontSize(18)
              .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
          }
          .width(38)
          .height(38)
          .borderRadius(12)
          .backgroundColor(Tokens.accentSoft)
          .flexShrink(0)

          Column({ space: 2 }) {
            Text(this.sharingVideo ? '正在拉起系统分享...' : '直接系统分享视频 (.mp4)')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
            Text('调用系统分享面板直接发送给微信 / QQ / 华为分享等应用')
              .fontSize(11)
              .fontColor(Tokens.dim2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(13)
            .fontColor([Tokens.dim2])
        }
        .id('offline_export_share_video_btn')
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(Tokens.surface2)
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .onClick(() => {
          if (this.sharingVideo) {
            return;
          }
          Haptics.tap();
          this.onShareVideoFile();
        })

        Row({ space: 12 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.folder_fill'))
              .fontSize(18)
              .fontColor([Tokens.dim])
          }
          .width(38)
          .height(38)
          .borderRadius(12)
          .backgroundColor(Tokens.surface)
          .flexShrink(0)

          Column({ space: 2 }) {
            Text('导出到系统文件夹 (.mp4)')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
            Text('通过文件管理器自选保存目录（该目录不显示在系统图库）')
              .fontSize(11)
              .fontColor(Tokens.dim2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(13)
            .fontColor([Tokens.dim2])
        }
        .id('offline_export_folder_btn')
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(Tokens.surface2)
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .onClick(() => {
          Haptics.tap();
          this.onExportSystemFolder();
        })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 12, bottom: Math.max(24, this.bottomInset + 14) })
  }
}
