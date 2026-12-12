import { Format } from './Format';
import { Haptics } from './Haptics';
import {
  BALABALA_PRIVACY_URL,
  legalBodyOf,
  LegalDocKind,
  legalTitleOf
} from './LegalDocs';
import { Toast } from './Toast';
import { Tokens } from './Tokens';

/**
 * 合规文档阅读半屏内容（隐私政策 / 用户协议 / 开源组件许可声明），
 * 挂载于原生 bindSheet + Mat.sheetOpts 中，适配深浅色与沉浸光感。
 */
@Component
export struct LegalSheet {
  @Prop kind: LegalDocKind = 'privacy';
  onClose: () => void = () => {};

  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;

  build() {
    Column() {
      Row({ space: 10 }) {
        Text(legalTitleOf(this.kind))
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .layoutWeight(1)

        if (this.kind === 'privacy') {
          Text('复制网址')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .onClick(() => {
              if (Format.copyText(BALABALA_PRIVACY_URL)) {
                Haptics.success();
                Toast.ok('已复制隐私政策在线网址');
              }
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Text(legalBodyOf(this.kind))
          .fontSize(Tokens.fsFoot)
          .fontColor(Tokens.fg)
          .lineHeight(22)
          .width('100%')
          .copyOption(CopyOptions.LocalDevice)
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring)
      .margin({ top: 12 })

      Row() {
        Text('我知道了')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: 12, bottom: 12 })
          .backgroundColor(Tokens.accent)
          .borderRadius(Tokens.rCard)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            Haptics.tap();
            this.onClose();
          })
      }
      .width('100%')
      .margin({ top: 14 })
    }
    .width('100%')
    .height('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: this.bottomInset + 16 })
  }
}
