import { Haptics } from './Haptics';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { ThemePalette, Tokens } from './Tokens';
import { PrefsStore } from '../core/storage/PrefsStore';
import {
  isContinuousPlayerInfoBox,
  resolveCommentChipRadius
} from '../feature/player/PlayerInfoBoxStylePolicy';

/**
 * 疑似 AI / 大肥鱼评论单行低干扰折叠灰条：
 * - 展示 `已折叠疑似 AI 评论（${reason} · ${score}%）`；
 * - 右侧提供「展开」（仅本次展开原文）与「拉黑」（拉黑该 mid 并立即移除）快捷按钮；
 * - 严格复用 Tokens 语义色，自动适配浅色 / 深色 / AMOLED 纯黑 / 手机 / 平板 / 折叠屏。
 */
@Component
export struct AiCommentFoldBar {
  @Prop reason: string = '';
  @Prop score: number = 0;
  @Prop isRuleHit: boolean = false;
  @Prop canBlock: boolean = true;
  @Prop compact: boolean = false;
  onExpand: () => void = () => {};
  onBlock: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private isContinuous(): boolean {
    return isContinuousPlayerInfoBox(this.playerInfoBoxStyle);
  }

  private actionChipRadius(): number {
    return resolveCommentChipRadius(this.playerInfoBoxStyle);
  }

  private labelText(): string {
    const r: string = this.reason !== '' ? this.reason : (this.isRuleHit ? '命中大肥鱼规则' : '疑似AI特征');
    if (this.isRuleHit) {
      return '已折叠大肥鱼评论（' + r + '）';
    }
    const pct: number = Math.max(0, Math.min(100, Math.round(this.score)));
    return '已折叠疑似 AI 评论（' + r + ' · ' + pct + '%）';
  }

  build() {
    Row({ space: 8 }) {
      Text(this.labelText())
        .fontSize(this.compact ? 11.5 : 12)
        .fontColor(this.pal.dim2)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      Text('展开')
        .fontSize(11.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.pal.accent)
        .padding({ left: 8, right: 8, top: 4, bottom: 4 })
        .borderRadius(this.actionChipRadius())
        .backgroundColor(this.pal.accentSoft)
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .onClick(() => {
          Haptics.tick();
          this.onExpand();
        })

      if (this.canBlock) {
        Text('拉黑')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.err)
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .borderRadius(this.actionChipRadius())
          .backgroundColor(this.pal.surface3)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.warn();
            this.onBlock();
          })
      }
    }
    .width('100%')
    .padding({
      left: this.compact ? 10 : 12,
      right: this.compact ? 8 : 10,
      top: this.compact ? 7 : 9,
      bottom: this.compact ? 7 : 9
    })
    .borderRadius(this.isContinuous() ? 4 : (this.compact ? Tokens.rMd : Tokens.rCard))
    .backgroundColor(this.pal.surface2)
    .border(this.isContinuous()
      ? { width: 0, color: Color.Transparent }
      : { width: 0.5, color: this.pal.lineSoft })
    .alignItems(VerticalAlign.Center)
  }
}
