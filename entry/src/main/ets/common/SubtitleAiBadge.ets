import { AiContentLabel } from './AiContentLabel';
import { Tokens } from './Tokens';

/**
 * AI 生成字幕轨「AI」标识图标徽章：
 * - 统一用于播放页字幕抽屉、Story 字幕抽屉、全屏磨砂悬浮字幕面板与播放工具箱的主/副字幕轨选项；
 * - 自适应浅色 / 深色 / AMOLED 纯黑及全部主题强调色高亮胶囊背景（`onAccentBg` 自动切换高对比半透白底），
 *   并通过 `maxFontScale` 与 `flexShrink(0)` 防止关怀大字体或窄屏下被裁切、挤压。
 */
@Component
export struct SubtitleAiBadge {
  @Prop onAccentBg: boolean = false;
  @Prop compact: boolean = false;
  @Prop badgeId: string = '';

  @StorageLink('themeDark') themeDark: boolean = false;

  private badgeBg(): ResourceColor {
    if (this.onAccentBg) {
      return '#33FFFFFF';
    }
    return AiContentLabel.softPillBg('ai_declared', this.themeDark);
  }

  private badgeBorderColor(): ResourceColor {
    if (this.onAccentBg) {
      return '#66FFFFFF';
    }
    return AiContentLabel.surfaceBorder('ai_declared', this.themeDark);
  }

  private badgeInk(): ResourceColor {
    if (this.onAccentBg) {
      return Tokens.accentInk;
    }
    return AiContentLabel.softPillInk('ai_declared', this.themeDark);
  }

  build() {
    Row({ space: 2 }) {
      if (!this.compact) {
        SymbolGlyph($r('sys.symbol.wand_and_stars'))
          .fontSize(9)
          .maxFontScale(1)
          .fontColor([this.badgeInk()])
      }
      Text('AI')
        .fontSize(this.compact ? 9 : 9.5)
        .maxFontScale(1.1)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.badgeInk())
        .maxLines(1)
    }
    .id(this.badgeId)
    .accessibilityText('AI 生成')
    .padding(this.compact
      ? { left: 4, right: 4, top: 1, bottom: 1 }
      : { left: 4.5, right: 5, top: 1, bottom: 1 })
    .borderRadius(4)
    .backgroundColor(this.badgeBg())
    .border({ width: 0.6, color: this.badgeBorderColor() })
    .alignItems(VerticalAlign.Center)
    .flexShrink(0)
  }
}
