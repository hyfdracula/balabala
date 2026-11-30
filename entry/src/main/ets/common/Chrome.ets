import { Haptics } from './Haptics';
import { Mat } from './Mat';
import { Motion, MOTION_VIVID } from './Motion';
import { Tokens } from './Tokens';

/**
 * 玻璃圆形矢量图标按钮（统一使用系统 SymbolGlyph，零位图模糊，自动适配深浅色与沉浸光感）。
 */
@Component
export struct GlassSymbolButton {
  symbol: Resource = $r('sys.symbol.chevron_left');
  label: string = '';
  btnSize: number = 40;
  iconSize: number = 20;
  @Prop badgeCount: number = 0;
  @Prop accentTint: boolean = false;
  onTap: () => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  private badgeText(): string {
    if (this.badgeCount <= 0) {
      return '';
    }
    return this.badgeCount > 99 ? '99+' : String(this.badgeCount);
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(this.symbol)
          .fontSize(this.iconSize)
          .fontColor([this.accentTint ? Tokens.accent : Tokens.fg])
      }
      .width(this.btnSize)
      .height(this.btnSize)
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.hdsOn ? Color.Transparent : Tokens.surface)
      .backgroundEffect(Mat.glassEffect(this.hdsOn, false))
      .border(Mat.glassRimBorder(this.hdsOn))
      .shadow(this.hdsOn ? { radius: 10, color: Tokens.isDark ? '#33000000' : '#121C2C4D', offsetY: 2 } : { radius: 0, color: Color.Transparent })

      if (this.badgeCount > 0) {
        Text(this.badgeText())
          .fontSize(9.5)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
          .borderRadius(Tokens.rPill)
          .backgroundColor('#EF4444')
          .offset({ x: 4, y: -3 })
      }
    }
    .width(this.btnSize)
    .height(this.btnSize)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.88 })
    .accessibilityText(this.label)
    .onClick(() => {
      if (this.label === '返回') {
        Haptics.soft();
      } else {
        Haptics.tap();
      }
      this.onTap();
    })
  }
}

/**
 * 二级页防穿帮吸顶标题栏：
 * 当列表上滑（scrolled=true）时自动启用高密度磨砂背景，彻底杜绝内容与顶栏图标重叠穿帮。
 */
@Component
export struct SubPageHeader {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop scrolled: boolean = false;
  @Prop rightSymbol: Resource | undefined = undefined;
  @Prop rightLabel: string = '';
  onBack: () => void = () => {};
  onRight: () => void = () => {};

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

  build() {
    Row({ space: 10 }) {
      GlassSymbolButton({
        symbol: $r('sys.symbol.chevron_left'),
        label: '返回',
        btnSize: 38,
        iconSize: 20,
        onTap: () => {
          this.onBack();
        }
      })

      Column() {
        Text(this.title)
          .fontSize(Tokens.fsTitle)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.subtitle !== '') {
          Text(this.subtitle)
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 1 })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.rightLabel !== '') {
        Text(this.rightLabel)
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accent)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accentSoft)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            Haptics.tap();
            this.onRight();
          })
      } else if (this.rightSymbol !== undefined) {
        GlassSymbolButton({
          symbol: this.rightSymbol,
          label: '更多',
          btnSize: 38,
          iconSize: 19,
          onTap: () => {
            this.onRight();
          }
        })
      }
    }
    .width('100%')
    .padding({
      left: Tokens.pagePad,
      right: Tokens.pagePad,
      top: this.topInset + 8,
      bottom: 10
    })
    .backgroundColor(this.scrolled ? (this.hdsOn ? Color.Transparent : Tokens.bg) : Color.Transparent)
    .backgroundEffect(this.scrolled ? Mat.headerScrollGlass(this.hdsOn) : { radius: 0, color: Color.Transparent })
    .border({
      width: { bottom: this.scrolled ? 0.5 : 0 },
      color: this.scrolled ? Tokens.lineSoft : Color.Transparent
    })
    .animation(Motion.fadeOpts())
    .alignItems(VerticalAlign.Center)
  }
}

/**
 * 统一空状态 / 加载失败重试占位组件。
 */
@Component
export struct EmptyStateView {
  symbol: Resource = $r('sys.symbol.play_video');
  @Prop title: string = '暂无内容';
  @Prop desc: string = '';
  @Prop actionLabel: string = '';
  onAction: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Column({ space: 10 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(this.symbol)
          .fontSize(30)
          .fontColor([Tokens.accent])
      }
      .width(64)
      .height(64)
      .borderRadius(Tokens.rPill)
      .backgroundColor(Tokens.accentSoft)

      Text(this.title)
        .fontSize(Tokens.fsSub)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.fg)

      if (this.desc !== '') {
        Text(this.desc)
          .fontSize(Tokens.fsFoot)
          .fontColor(Tokens.dim2)
          .textAlign(TextAlign.Center)
          .constraintSize({ maxWidth: 260 })
      }

      if (this.actionLabel !== '') {
        Text(this.actionLabel)
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 20, right: 20, top: 9, bottom: 9 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .margin({ top: 4 })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tap();
            this.onAction();
          })
      }
    }
    .width('100%')
    .padding({ top: 64, bottom: 64, left: 24, right: 24 })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }
}
