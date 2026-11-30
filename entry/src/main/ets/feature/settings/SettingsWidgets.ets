import { GlassSymbolButton } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Tokens } from '../../common/Tokens';

export interface PickOption {
  id: string;
  label: string;
  desc?: string;
}

@Component
export struct SettingsHeader {
  @Prop title: string = '';
  @Prop topInset: number = 40;
  @Prop showSearch: boolean = false;
  onBack: () => void = () => {};
  onSearchTap: () => void = () => {};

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

      Text(this.title)
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .layoutWeight(1)

      if (this.showSearch) {
        GlassSymbolButton({
          symbol: $r('sys.symbol.magnifyingglass'),
          label: '搜索设置',
          btnSize: 38,
          iconSize: 19,
          onTap: () => {
            this.onSearchTap();
          }
        })
      }
    }
    .width('100%')
    .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: this.topInset + 8, bottom: 10 })
    .alignItems(VerticalAlign.Center)
  }
}

@Component
export struct SettingsGroupTitle {
  @Prop label: string = '';

  build() {
    Text(this.label)
      .fontSize(Tokens.fsCaption)
      .fontWeight(FontWeight.Medium)
      .fontColor(Tokens.dim2)
      .width('100%')
      .padding({ left: 6, top: 6, bottom: 2 })
  }
}

@Component
export struct SettingsDivider {
  build() {
    Row()
      .width('100%')
      .height(0.5)
      .backgroundColor(Tokens.lineSoft)
  }
}

/** 带可选柔和圆底图标的跳转/选择行 */
@Component
export struct SettingsLinkRow {
  @Prop icon?: Resource = undefined;
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop valueText: string = '';
  @Prop showArrow: boolean = true;
  @Prop disabled: boolean = false;
  @Prop danger: boolean = false;
  onTap: () => void = () => {};

  build() {
    Row({ space: 12 }) {
      if (this.icon !== undefined) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(this.icon)
            .fontSize(15)
            .fontColor([this.danger ? Tokens.err : Tokens.accent])
        }
        .width(28)
        .height(28)
        .borderRadius(9)
        .backgroundColor(this.danger ? '#1AEF4444' : Tokens.accentSoft)
      }

      Column({ space: 3 }) {
        Text(this.title)
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.danger ? Tokens.err : Tokens.fg)
        if (this.subtitle !== '') {
          Text(this.subtitle)
            .fontSize(11.5)
            .fontColor(Tokens.dim2)
            .lineHeight(16)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Row({ space: 4 }) {
        if (this.valueText !== '') {
          Text(this.valueText)
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.dim2)
            .maxLines(2)
            .textAlign(TextAlign.End)
            .constraintSize({ maxWidth: 132 })
        }
        if (this.showArrow) {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(13)
            .fontColor([Tokens.dim2])
        }
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 13, bottom: 13 })
    .opacity(this.disabled ? 0.42 : 1.0)
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.99 })
    .onClick(() => {
      if (this.disabled) {
        return;
      }
      Haptics.tap();
      this.onTap();
    })
  }
}

/** 带可选图标的开关行 */
@Component
export struct SettingsToggleRow {
  @Prop icon?: Resource = undefined;
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop isOn: boolean = false;
  @Prop disabled: boolean = false;
  onChanged: (on: boolean) => void = () => {};

  build() {
    Row({ space: 12 }) {
      if (this.icon !== undefined) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(this.icon)
            .fontSize(15)
            .fontColor([Tokens.accent])
        }
        .width(28)
        .height(28)
        .borderRadius(9)
        .backgroundColor(Tokens.accentSoft)
      }

      Column({ space: 3 }) {
        Text(this.title)
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.fg)
        if (this.subtitle !== '') {
          Text(this.subtitle)
            .fontSize(11.5)
            .fontColor(Tokens.dim2)
            .lineHeight(16)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Toggle({ type: ToggleType.Switch, isOn: this.isOn })
        .selectedColor(Tokens.accent)
        .enabled(!this.disabled)
        .onChange((val: boolean) => {
          if (this.disabled) {
            return;
          }
          Haptics.toggle(val);
          this.onChanged(val);
        })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 11, bottom: 11 })
    .opacity(this.disabled ? 0.42 : 1.0)
    .alignItems(VerticalAlign.Center)
  }
}

/** 通用底部单选列表半模态内容 */
@Component
export struct OptionSheetContent {
  @Prop title: string = '';
  @Prop options: PickOption[] = [];
  @Prop selectedId: string = '';
  onPick: (id: string) => void = () => {};

  build() {
    Column({ space: 8 }) {
      Text(this.title)
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')
        .padding({ left: 4, bottom: 6 })

      ForEach(this.options, (opt: PickOption) => {
        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text(opt.label)
              .fontSize(Tokens.fsBody)
              .fontWeight(this.selectedId === opt.id ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.selectedId === opt.id ? Tokens.accent : Tokens.fg)
            if (opt.desc !== undefined && opt.desc !== '') {
              Text(opt.desc)
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          if (this.selectedId === opt.id) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(17)
              .fontColor([Tokens.accent])
          }
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 12, bottom: 12 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.selectedId === opt.id ? Tokens.accentSoft : Tokens.surface2)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .onClick(() => {
          Haptics.tick();
          this.onPick(opt.id);
        })
      }, (opt: PickOption) => opt.id)
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 26 })
  }
}

export function qualityShortName(qn: number): string {
  if (qn === 120) {
    return '4K';
  }
  if (qn === 116) {
    return '1080P60';
  }
  if (qn === 112) {
    return '1080P+';
  }
  if (qn === 80) {
    return '1080P';
  }
  if (qn === 64) {
    return '720P';
  }
  if (qn === 32) {
    return '480P';
  }
  if (qn === 16) {
    return '360P';
  }
  return '不指定';
}

export function cardContainerBg(hdsOn: boolean): string {
  return Mat.cardBg(hdsOn);
}
