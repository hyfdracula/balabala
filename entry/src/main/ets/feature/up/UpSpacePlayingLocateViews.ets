import { Haptics } from '../../common/Haptics';
import { GLASS_STRENGTH_DEFAULT, Mat } from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';

/**
 * UP 主空间游标定位顶部「加载更新投稿 / 回到最新」条：
 * - 仅当自动定位落入首屏之外的较早投稿且服务端游标 `hasPrev === true` 时展示；
 * - 适配标准卡片态、无框连续态及主页光感玻璃态，浅色/深色/纯黑 OLED 均保持清晰对比度。
 */
@Component
export struct UpSpaceCursorLoadPrevBar {
  @Prop loading: boolean = false;
  @Prop immersiveActive: boolean = false;
  @Prop continuous: boolean = false;
  @Prop headerPadH: number = Tokens.pagePad;
  onLoadPrev: () => void = () => {};
  onBackLatest: () => void = () => {};

  @StorageLink(StorageKeys.HDS_ON) hdsOn: boolean = true;
  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;
  @StorageLink(StorageKeys.MATERIAL_QUALITY) materialQuality: string = 'exquisite';
  @StorageLink(StorageKeys.DOCK_GLASS_STRENGTH) glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  private pillBg(legacyBg: ResourceColor): ResourceColor {
    if (this.immersiveActive) {
      return Mat.floatingBg(this.hdsOn, false, this.themeDark, this.materialQuality);
    }
    return legacyBg;
  }

  private pillEffect(): BackgroundEffectOptions | undefined {
    if (this.immersiveActive) {
      return Mat.floatingEffect(this.hdsOn, false, false, this.themeDark, this.materialQuality, this.glassStrength);
    }
    return undefined;
  }

  private pillBorder(legacyBorder: BorderOptions): BorderOptions {
    if (this.immersiveActive) {
      return Mat.floatingBorder(this.hdsOn, false, this.themeDark, this.materialQuality, this.glassStrength);
    }
    return legacyBorder;
  }

  private subFg(): ResourceColor {
    if (this.immersiveActive) {
      return Mat.floatingFg(this.hdsOn, false, this.themeDark, this.materialQuality, this.glassStrength);
    }
    return this.pal.dim;
  }

  build() {
    Row({ space: 8 }) {
      Row({ space: 5 }) {
        if (this.loading) {
          LoadingProgress()
            .width(13)
            .height(13)
            .color(this.pal.accent)
        } else {
          SymbolGlyph($r('sys.symbol.chevron_up'))
            .fontSize(12)
            .maxFontScale(1.12)
            .fontColor([this.pal.accent])
        }
        Text(this.loading ? '正在加载更新投稿...' : '加载更新投稿')
          .fontSize(12)
          .maxFontScale(1.15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accent)
          .maxLines(1)
      }
      .id('up_space_load_prev_btn')
      .accessibilityText(this.loading ? '正在加载更新投稿' : '加载更新投稿')
      .layoutWeight(1)
      .height(34)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.pillBg(this.pal.accentSoft))
      .backgroundEffect(this.pillEffect())
      .border(this.pillBorder({ width: 0.5, color: this.pal.accentTintBorder }))
      .opacity(this.loading ? 0.72 : 1)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      .onClick(() => {
        if (!this.loading) {
          Haptics.tap();
          this.onLoadPrev();
        }
      })

      Row() {
        Text('回到最新')
          .fontSize(12)
          .maxFontScale(1.15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.subFg())
          .maxLines(1)
      }
      .id('up_space_back_latest_btn')
      .accessibilityText('回到最新投稿')
      .height(34)
      .padding({ left: 13, right: 13 })
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.pillBg(this.pal.surface2))
      .backgroundEffect(this.pillEffect())
      .border(this.pillBorder({ width: 0, color: Color.Transparent }))
      .flexShrink(0)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
      .onClick(() => {
        Haptics.tap();
        this.onBackLatest();
      })
    }
    .width('100%')
    .padding(this.continuous
      ? { left: this.headerPadH, right: this.headerPadH, top: 2, bottom: 4 }
      : { top: 2, bottom: 2 })
    .alignItems(VerticalAlign.Center)
  }
}

/**
 * UP 主空间右下角悬浮「定位当前播放」回正胶囊：
 * - 仅当当前正在播放的视频滚出当前可视区（或处于最新列表顶部尚未展开深层游标）时显示；
 * - 点击后一键回正高亮视频，避让底部安全区与听视频悬浮条。
 */
@Component
export struct UpSpaceLocatePlayingPill {
  @Prop locating: boolean = false;
  onLocate: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  build() {
    Row({ space: 5 }) {
      if (this.locating) {
        LoadingProgress()
          .width(13)
          .height(13)
          .color(this.pal.accentInk)
      } else {
        SymbolGlyph($r('sys.symbol.play_fill'))
          .fontSize(11)
          .maxFontScale(1.12)
          .fontColor([this.pal.accentInk])
      }
      Text(this.locating ? '定位中...' : '定位当前播放')
        .fontSize(12)
        .maxFontScale(1.15)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.pal.accentInk)
        .maxLines(1)
    }
    .id('up_space_locate_playing_btn')
    .accessibilityText('定位当前正在播放的视频')
    .height(36)
    .padding({ left: 13, right: 14 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(this.pal.accent)
    .shadow({ radius: 14, color: this.pal.accentGlow, offsetX: 0, offsetY: 4 })
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      if (!this.locating) {
        Haptics.tap();
        this.onLocate();
      }
    })
  }
}
