import {
  COMMENT_EXPAND_TOGGLE_CLICK_SCALE,
  COMMENT_EXPAND_TOGGLE_FONT_SIZE_VP,
  COMMENT_EXPAND_TOGGLE_RADIUS_VP,
  CommentExpandToggleMetrics,
  resolveCommentExpandToggleA11y,
  resolveCommentExpandToggleLabel,
  resolveCommentExpandToggleMetrics
} from '../core/comment/CommentExpandTogglePolicy';
import { PrefsStore } from '../core/storage/PrefsStore';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { ThemePalette } from './Tokens';

/**
 * 评论区与评论详情（楼中楼 / 查看对话）统一整行可点击「展开全文 / 收起」操作行：
 * - 视觉保持原有左侧主题色文字样式（零多余底色与视觉噪音），热区扩展至正文列 100% 整行宽度；
 * - 放在外层可点击评论卡片内时由本组件消费整行单击事件，彻底消除点击文字右侧空白处误进楼中楼（主评）
 *   或点击无响应（楼中楼/对话链）的问题，尤其优化平板右侧分栏与单手右手拇指操作体验；
 * - 接入 `FoldableCommentText` 统一服务全站 8 端评论列表，自动跟随浅/深色、AMOLED 纯黑、主题强调色、
 *   Story 液态玻璃与四档评论间距配置。
 */
@Component
export struct CommentExpandToggleBar {
  @Prop expanded: boolean = false;
  @Prop toggleId: string = '';
  @Prop compact: boolean = false;
  onToggle: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.ACCENT_REV) accentRev: number = 0;
  @StorageLink(StorageKeys.COMMENT_CARD_SPACING) commentCardSpacing: string = PrefsStore.settings().commentCardSpacing;

  private metrics(): CommentExpandToggleMetrics {
    return resolveCommentExpandToggleMetrics(this.commentCardSpacing, this.compact);
  }

  private accentColor(): string {
    return this.accentRev >= 0 ? this.pal.accent : this.pal.accent;
  }

  build() {
    Row() {
      Text(resolveCommentExpandToggleLabel(this.expanded))
        .fontSize(COMMENT_EXPAND_TOGGLE_FONT_SIZE_VP)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.accentColor())
        .maxLines(1)
    }
    .id(this.toggleId !== '' ? this.toggleId : undefined)
    .accessibilityText(resolveCommentExpandToggleA11y(this.expanded))
    .width('100%')
    .constraintSize({ minHeight: this.metrics().minHeight })
    .padding({ top: this.metrics().padV, bottom: this.metrics().padV })
    .borderRadius(COMMENT_EXPAND_TOGGLE_RADIUS_VP)
    .backgroundColor(Color.Transparent)
    .alignItems(VerticalAlign.Center)
    .justifyContent(FlexAlign.Start)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: COMMENT_EXPAND_TOGGLE_CLICK_SCALE })
    .onClick(() => {
      this.onToggle();
    })
  }
}
