import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette } from '../../common/Tokens';
import { SETTINGS_NEW_BADGE_TEXT } from './SettingsNewBadgeCatalog';

/**
 * 设置项微型「新」字角标组件：
 * - 统一用于一级设置分类透传、二级设置新增条目与设置搜索结果，保持克制清透的视觉体量；
 * - 通过 `@StorageLink(StorageKeys.THEME_PALETTE)` 原子响应式适配浅色、深色、AMOLED 纯黑与全套 8 色强调主题；
 * - 显式限制 `maxFontScale(1.1)` 与 `flexShrink(0)`，杜绝关怀大字体或折叠屏外屏窄宽度下撑破排版或被截断；
 * - 显式声明 `HitTestMode.None`，不拦截宿主设置行点击与开关手势。
 */
@Component
export struct SettingsNewBadge {
  @Prop badgeId: string = '';

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  build() {
    Text(SETTINGS_NEW_BADGE_TEXT)
      .id(this.badgeId !== '' ? this.badgeId : undefined)
      .accessibilityText('新增功能')
      .fontSize(9.5)
      .maxFontScale(1.1)
      .fontWeight(FontWeight.Bold)
      .fontColor(this.pal.accent)
      .lineHeight(12)
      .maxLines(1)
      .padding({ left: 4.5, right: 4.5, top: 1.5, bottom: 1.5 })
      .borderRadius(4.5)
      .backgroundColor(this.pal.accentSoft)
      .border({ width: 0.5, color: this.pal.accentTintBorder })
      .flexShrink(0)
      .hitTestBehavior(HitTestMode.None)
  }
}
