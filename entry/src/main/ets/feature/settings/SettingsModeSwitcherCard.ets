import { Haptics } from '../../common/Haptics';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { formatSettingsModeCardSubtitle } from '../../core/storage/PrefsTelemetryRules';
import {
  settingsFootnotePadH,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow
} from './SettingsWidgets';

/**
 * 一级设置页底部「显示模式」分区的「简洁模式 | 完整模式」显眼双态分段切换卡：
 * - 让用户一眼看清并一键切换「简洁模式」与「完整模式」；
 * - 附带「自定义显示项」快捷按钮直达简洁模式条目勾选页。
 */
@Component
export struct SettingsModeSwitcherCard {
  @Prop simpleMode: boolean = false;
  @Prop visibleSettingsCount: number = 16;
  @Prop totalSettingsCount: number = 34;
  @Prop hdsOn: boolean = true;
  @Prop themeDark: boolean = false;
  @Prop pureBlackDark: boolean = false;
  @Prop playerInfoBoxStyle: string = 'card';
  @Prop winWidthVp: number = 390;
  @Prop pal: ThemePalette = currentThemePalette();
  onSelectMode: (simple: boolean) => void = () => {};
  onOpenCustomize: () => void = () => {};

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
            .fontSize(16)
            .fontColor([this.pal.accent])
          Text('设置显示模式')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxLines(1)
        }
        .alignItems(VerticalAlign.Center)
        .layoutWeight(1)

        Row({ space: 3 }) {
          Text('自定义显示项')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(12)
            .fontColor([this.pal.accent])
        }
        .padding({ left: 10, right: 7, top: 5, bottom: 5 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.pal.accentSoft)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .id('settings_mode_customize_btn')
        .onClick(() => {
          Haptics.tap();
          this.onOpenCustomize();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // 醒目双态分段胶囊：[ 简洁模式 | 完整模式 ]
      Row({ space: 4 }) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.wand_and_stars'))
            .fontSize(14)
            .fontColor([this.simpleMode ? this.pal.accentInk : this.pal.dim])
          Text('简洁模式')
            .fontSize(Tokens.fsFoot)
            .fontWeight(this.simpleMode ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.simpleMode ? this.pal.accentInk : this.pal.fg)
            .maxLines(1)
        }
        .layoutWeight(1)
        .height(36)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.simpleMode ? this.pal.accent : Color.Transparent)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .id('settings_mode_seg_simple')
        .onClick(() => {
          if (!this.simpleMode) {
            Haptics.tap();
            this.onSelectMode(true);
          }
        })

        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.square_grid_2x2'))
            .fontSize(14)
            .fontColor([!this.simpleMode ? this.pal.accentInk : this.pal.dim])
          Text('完整模式')
            .fontSize(Tokens.fsFoot)
            .fontWeight(!this.simpleMode ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(!this.simpleMode ? this.pal.accentInk : this.pal.fg)
            .maxLines(1)
        }
        .layoutWeight(1)
        .height(36)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(Tokens.rPill)
        .backgroundColor(!this.simpleMode ? this.pal.accent : Color.Transparent)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .id('settings_mode_seg_full')
        .onClick(() => {
          if (this.simpleMode) {
            Haptics.tap();
            this.onSelectMode(false);
          }
        })
      }
      .width('100%')
      .padding(3)
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.themeDark ? 'rgba(255,255,255,0.07)' : 'rgba(0,0,0,0.05)')

      Text(formatSettingsModeCardSubtitle(this.simpleMode, this.visibleSettingsCount, this.totalSettingsCount))
        .fontSize(11.5)
        .fontColor(this.pal.dim)
        .lineHeight(16.5)
        .width('100%')
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 12, bottom: 12 })
    .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
    .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
    .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
    .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
  }
}

/**
 * 二级设置页在简洁模式下的页尾一键切换完整模式提示条。
 */
@Component
export struct SettingsSimpleModeExpandBar {
  @Prop hintText: string = '';
  @Prop playerInfoBoxStyle: string = 'card';
  @Prop winWidthVp: number = 390;
  @Prop pal: ThemePalette = currentThemePalette();
  onSwitchFullMode: () => void = () => {};

  build() {
    Row({ space: 8 }) {
      Text(this.hintText)
        .fontSize(11.5)
        .fontColor(this.pal.dim2)
        .lineHeight(17)
        .layoutWeight(1)

      Text('切换至完整模式')
        .fontSize(11.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.pal.accent)
        .padding({ left: 10, right: 10, top: 5, bottom: 5 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.pal.accentSoft)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .onClick(() => {
          Haptics.tap();
          this.onSwitchFullMode();
        })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({
      left: settingsFootnotePadH(this.playerInfoBoxStyle, this.winWidthVp),
      right: settingsFootnotePadH(this.playerInfoBoxStyle, this.winWidthVp),
      top: 4
    })
  }
}
