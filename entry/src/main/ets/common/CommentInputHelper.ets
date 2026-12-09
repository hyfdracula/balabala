import { PrefsStore } from '../core/storage/PrefsStore';
import { Haptics } from './Haptics';
import { Toast } from './Toast';
import { Tokens } from './Tokens';

/**
 * 评论输入框「回车换行 / 回车发送」快捷切换胶囊：
 * - 默认回车插入换行（EnterKeyType.NEW_LINE），适配手机端多行编辑；
 * - 一键切换为回车直接发送（EnterKeyType.Send），并与设置页持久化项实时双向同步。
 */
@Component
export struct CommentEnterModeChip {
  @Prop compact: boolean = false;
  @Prop customBg: ResourceColor = '';
  @Prop customFg: ResourceColor = '';
  @Prop customBorderColor: ResourceColor = '';

  @StorageLink('commentEnterToSend') commentEnterToSend: boolean = PrefsStore.settings().commentEnterToSend;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  private resolvedBg(): ResourceColor {
    const _d: boolean = this.themeDark;
    const _a: number = this.accentRev;
    if (_a < 0 && _d) {
      return Tokens.surface2;
    }
    if (this.commentEnterToSend) {
      return Tokens.accentSoft;
    }
    return this.customBg !== '' ? this.customBg : Tokens.surface2;
  }

  private resolvedFg(): ResourceColor {
    const _d: boolean = this.themeDark;
    const _a: number = this.accentRev;
    if (_a < 0 && _d) {
      return Tokens.dim;
    }
    if (this.commentEnterToSend) {
      return Tokens.accent;
    }
    return this.customFg !== '' ? this.customFg : Tokens.dim;
  }

  build() {
    Row({ space: 3 }) {
      if (this.commentEnterToSend) {
        SymbolGlyph($r('sys.symbol.paperplane_fill'))
          .fontSize(this.compact ? 10 : 11)
          .fontColor([this.resolvedFg()])
      } else {
        Text('↵')
          .fontSize(this.compact ? 11 : 12)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.resolvedFg())
      }
      Text(this.commentEnterToSend ? '回车发送' : '回车换行')
        .fontSize(this.compact ? 10.5 : 11)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.resolvedFg())
        .maxLines(1)
    }
    .id('comment_enter_mode_chip')
    .accessibilityText(this.commentEnterToSend ? '当前回车键直接发送，点击切换为回车换行' : '当前回车键换行，点击切换为回车发送')
    .padding(this.compact
      ? { left: 7, right: 8, top: 3, bottom: 3 }
      : { left: 9, right: 10, top: 4.5, bottom: 4.5 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(this.resolvedBg())
    .border(this.customBorderColor !== '' && !this.commentEnterToSend
      ? { width: 0.6, color: this.customBorderColor }
      : { width: 0, color: Color.Transparent })
    .alignItems(VerticalAlign.Center)
    .flexShrink(0)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      const next: boolean = !this.commentEnterToSend;
      PrefsStore.setCommentEnterToSend(next);
      Haptics.tick();
      Toast.info(next ? '已切换：回车键直接发送' : '已切换：回车键换行');
    })
  }
}
