import {
  chargedCommentBadgeBg,
  chargedCommentBadgeBorder,
  chargedCommentBadgeInk,
  DEFAULT_CHARGED_COMMENT_LABEL
} from '../core/comment/ChargedCommentRules';
import { Haptics } from './Haptics';
import { StorageKeys } from './StorageKeys';
import { Toast } from './Toast';

/**
 * 评论区「充电评论」统一辨识图标与标签胶囊组件：
 * - 复用于播放页（含竖屏/平板折叠分栏/横屏侧边评论栏）、Story 评论与楼中楼/对话、动态详情与快捷评论、
 *   专栏评论、消息定位楼层以及楼中楼摘要预览卡片；
 * - 独立置于作者行与评论正文之间（紧凑预览模式行内与 UP 徽章并排），彻底避免窄屏/分栏下挤压用户名与 IP 属地；
 * - 使用系统矢量图标 `$r('sys.symbol.bolt_fill')` + 高对比暖电橙系调色，与主题色 UP/置顶/UP赞过 和黄琥珀疑似AI 标签明确区分，
 *   自动适配浅色、深色、纯黑 OLED 与 Story HDS 玻璃态。
 */
@Component
export struct ChargedCommentBadge {
  @Prop label: string = DEFAULT_CHARGED_COMMENT_LABEL;
  @Prop toastHint: string = '';
  @Prop compact: boolean = false;
  @Prop forceGlass: boolean = false;
  @Prop interactive: boolean = true;
  @Prop badgeId: string = '';

  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;

  private resolvedLabel(): string {
    const clean: string = this.label.trim();
    if (clean !== '') {
      return clean;
    }
    return this.compact ? '充电' : DEFAULT_CHARGED_COMMENT_LABEL;
  }

  private resolvedToast(): string {
    const clean: string = this.toastHint.trim();
    return clean !== '' ? clean : '该评论由观众通过充电评论发布';
  }

  build() {
    Row({ space: this.compact ? 1.5 : 3 }) {
      SymbolGlyph($r('sys.symbol.bolt_fill'))
        .fontSize(this.compact ? 8.5 : 10)
        .maxFontScale(1.15)
        .fontColor([chargedCommentBadgeInk(this.themeDark, this.forceGlass)])
      Text(this.resolvedLabel())
        .fontSize(this.compact ? 8.5 : 10)
        .maxFontScale(1.15)
        .fontWeight(FontWeight.Medium)
        .fontColor(chargedCommentBadgeInk(this.themeDark, this.forceGlass))
        .maxLines(1)
    }
    .id(this.badgeId !== '' ? this.badgeId : undefined)
    .accessibilityText(this.resolvedLabel())
    .padding({
      left: this.compact ? 4 : 6,
      right: this.compact ? 4 : 6.5,
      top: this.compact ? 1 : 2,
      bottom: this.compact ? 1 : 2
    })
    .borderRadius(this.compact ? 3 : 5)
    .backgroundColor(chargedCommentBadgeBg(this.themeDark, this.forceGlass))
    .border({
      width: 0.5,
      color: chargedCommentBadgeBorder(this.themeDark, this.forceGlass)
    })
    .alignItems(VerticalAlign.Center)
    .flexShrink(0)
    .hitTestBehavior(this.interactive ? HitTestMode.Default : HitTestMode.None)
    .clickEffect(this.interactive ? { level: ClickEffectLevel.LIGHT, scale: 0.94 } : null)
    .onClick(() => {
      if (!this.interactive) {
        return;
      }
      Haptics.tick();
      Toast.info(this.resolvedToast());
    })
  }
}
