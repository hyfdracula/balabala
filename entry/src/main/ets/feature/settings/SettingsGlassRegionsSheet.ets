import { Haptics } from '../../common/Haptics';
import {
  GLASS_COMMENT_ON_DEFAULT,
  GLASS_DOCK_ON_DEFAULT,
  GLASS_REGION_COMMENT,
  GLASS_REGION_COUNT,
  GLASS_REGION_DOCK,
  GLASS_REGION_OPTIONS,
  GLASS_REGION_SHEET,
  GLASS_REGION_STORY_RAIL,
  GLASS_REGION_TOP_BAR,
  GLASS_SHEET_ON_DEFAULT,
  GLASS_STORY_RAIL_ON_DEFAULT,
  GLASS_TOP_BAR_ON_DEFAULT,
  GlassRegion,
  GlassRegionFlags,
  GlassRegionMeta,
  countEnabledGlassRegions,
  isGlassRegionEnabledInFlags
} from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { SettingsSwitch } from './SettingsWidgets';

/**
 * 沉浸光感分区域独立开关半模态面板：
 * - 允许在保留全局「沉浸光感」皮肤的前提下，对底栏、顶栏、评论楼中楼、弹窗轻提示、竖屏连刷圆钮 5 大核心区域分别开关；
 * - 独立 @Component 直读 @StorageLink 状态，杜绝 @Builder 按值拷贝不刷新坑，并支持一键全部开启/全部关闭与实色皮肤快捷引导。
 */
@Component
export struct SettingsGlassRegionsSheet {
  onToggleRegion: (region: GlassRegion, nextOn: boolean) => void = () => {};
  onSetAllRegions: (nextOn: boolean) => void = () => {};
  onEnableGlobalGlass: () => void = () => {};

  @StorageLink(StorageKeys.HDS_ON) hdsOn: boolean = true;
  @StorageLink(StorageKeys.MATERIAL_QUALITY) materialQuality: string = 'exquisite';
  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.ACCENT_REV) accentRev: number = 0;
  @StorageLink(StorageKeys.GLASS_DOCK_ON) glassDockOn: boolean = GLASS_DOCK_ON_DEFAULT;
  @StorageLink(StorageKeys.GLASS_TOP_BAR_ON) glassTopBarOn: boolean = GLASS_TOP_BAR_ON_DEFAULT;
  @StorageLink(StorageKeys.GLASS_COMMENT_ON) glassCommentOn: boolean = GLASS_COMMENT_ON_DEFAULT;
  @StorageLink(StorageKeys.GLASS_SHEET_ON) glassSheetOn: boolean = GLASS_SHEET_ON_DEFAULT;
  @StorageLink(StorageKeys.GLASS_STORY_RAIL_ON) glassStoryRailOn: boolean = GLASS_STORY_RAIL_ON_DEFAULT;

  private globalGlassActive(): boolean {
    return this.hdsOn && this.materialQuality !== 'smooth';
  }

  private currentFlags(): GlassRegionFlags {
    return {
      glassDockOn: this.glassDockOn,
      glassTopBarOn: this.glassTopBarOn,
      glassCommentOn: this.glassCommentOn,
      glassSheetOn: this.glassSheetOn,
      glassStoryRailOn: this.glassStoryRailOn
    };
  }

  private isRegionOn(region: GlassRegion): boolean {
    return isGlassRegionEnabledInFlags(this.currentFlags(), region);
  }

  private enabledCount(): number {
    return countEnabledGlassRegions(this.currentFlags());
  }

  private regionIcon(region: GlassRegion): Resource {
    if (region === GLASS_REGION_DOCK) {
      return $r('sys.symbol.square_grid_2x2');
    }
    if (region === GLASS_REGION_TOP_BAR) {
      return $r('sys.symbol.rectangle_stack');
    }
    if (region === GLASS_REGION_COMMENT) {
      return $r('sys.symbol.message_fill');
    }
    if (region === GLASS_REGION_SHEET) {
      return $r('sys.symbol.slider_horizontal_2');
    }
    if (region === GLASS_REGION_STORY_RAIL) {
      return $r('sys.symbol.play_circle_fill');
    }
    return $r('sys.symbol.sun_max');
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Row({ space: 8 }) {
          Column({ space: 3 }) {
            Text('沉浸光感分区域控制')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
              .maxFontScale(1.15)
            Text('按区域单独开关液态玻璃与按压光感 · 当前已开 ' +
              String(this.enabledCount()) + ' / ' + String(GLASS_REGION_COUNT) + ' 项')
              .id('glass_regions_sheet_summary')
              .fontSize(11.5)
              .lineHeight(16)
              .fontColor(this.pal.dim2)
              .maxFontScale(1.15)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          if (this.enabledCount() < GLASS_REGION_COUNT) {
            Text('全部开启')
              .id('glass_regions_enable_all_btn')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
              .maxFontScale(1.15)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accentSoft)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.tick();
                this.onSetAllRegions(true);
              })
          } else {
            Text('全部关闭')
              .id('glass_regions_disable_all_btn')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.dim)
              .maxFontScale(1.15)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface2)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.tick();
                this.onSetAllRegions(false);
              })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (!this.globalGlassActive()) {
          Row({ space: 10 }) {
            Text('当前为经典实色 / 流畅档，切回「沉浸光感」皮肤后各区域开关即时生效。')
              .fontSize(11.5)
              .lineHeight(16)
              .fontColor(this.pal.warn)
              .maxFontScale(1.15)
              .layoutWeight(1)
            Text('立即启用')
              .id('glass_regions_enable_global_btn')
              .fontSize(11.5)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.accentInk)
              .maxFontScale(1.15)
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accent)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.tick();
                this.onEnableGlobalGlass();
              })
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.pal.surface2)
          .alignItems(VerticalAlign.Center)
        }

        Column({ space: 8 }) {
          ForEach(GLASS_REGION_OPTIONS, (opt: GlassRegionMeta) => {
            Row({ space: 10 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph(this.regionIcon(opt.id))
                  .fontSize(17)
                  .maxFontScale(1.15)
                  .fontColor([this.isRegionOn(opt.id) && this.globalGlassActive() ? this.pal.accent : this.pal.dim2])
              }
              .width(34)
              .height(34)
              .borderRadius(Tokens.rMd)
              .backgroundColor(this.isRegionOn(opt.id) && this.globalGlassActive() ? this.pal.accentSoft : this.pal.surface)
              .flexShrink(0)

              Column({ space: 3 }) {
                Text(opt.title)
                  .fontSize(Tokens.fsBody)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.fg)
                  .maxFontScale(1.15)
                Text(opt.desc)
                  .fontSize(11.5)
                  .lineHeight(16)
                  .fontColor(this.pal.dim2)
                  .maxFontScale(1.15)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              SettingsSwitch({
                isOn: this.isRegionOn(opt.id),
                onChanged: (val: boolean) => {
                  this.onToggleRegion(opt.id, val);
                }
              })
                .id(opt.toggleId)
            }
            .id('glass_region_row_' + opt.id)
            .width('100%')
            .padding({ left: 12, right: 12, top: 11, bottom: 11 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.pal.surface2)
            .opacity(this.globalGlassActive() ? 1 : 0.72)
            .alignItems(VerticalAlign.Center)
          }, (opt: GlassRegionMeta) => opt.id)
        }
        .width('100%')

        Text('提示：关闭任一区域后该区域即时回退为高对比实色样式，无需重启；播放画面控制按钮、播放页信息区、发弹幕与主页等进阶光感仍可在下方独立开关。')
          .fontSize(11)
          .lineHeight(16)
          .fontColor(this.pal.dim2)
          .maxFontScale(1.15)
          .width('100%')
      }
      .id('glass_regions_sheet')
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    }
    .width('100%')
    .constraintSize({ maxHeight: 580 })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }
}
