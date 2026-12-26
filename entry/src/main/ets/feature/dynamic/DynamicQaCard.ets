import { ChargeContentLabel } from '../../common/ChargeContentLabel';
import { Haptics } from '../../common/Haptics';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import { DynamicQaJumpInfo } from '../../common/Types';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { isContinuousPlayerInfoBox } from '../player/PlayerInfoBoxStylePolicy';

const EMPTY_QA: DynamicQaJumpInfo = {
  url: '',
  title: '充电专属问答',
  subtitle: ''
};

/**
 * 动态内联「充电专属问答」快捷跳转卡片：
 * - 自适应大卡片、紧凑长条、双列/三列瀑布流、动态详情页、UP 主空间与转发内嵌容器；
 * - 深浅色/纯黑主题下沿用 ChargeContentLabel 语义玫红色板，提供明确可点击的专属问答直达入口。
 */
@Component
export struct DynamicUpowerQaCard {
  @Prop qa: DynamicQaJumpInfo = EMPTY_QA;
  @Prop compact: boolean = false;
  @Prop dense: boolean = false;
  @Prop isDetail: boolean = false;
  @Prop inRepost: boolean = false;
  @Prop authorName: string = '';
  onOpen: (qa: DynamicQaJumpInfo) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private isContinuous(): boolean {
    return isContinuousPlayerInfoBox(this.playerInfoBoxStyle);
  }

  private cardBg(): string {
    if (this.themeDark === undefined) {
      return Tokens.surface2;
    }
    return this.inRepost ? Tokens.surface : Tokens.surface2;
  }

  private inkColor(): string {
    return ChargeContentLabel.inlineInk(this.themeDark);
  }

  private badgeBg(): string {
    return ChargeContentLabel.inlineBg(this.themeDark);
  }

  private cardBorderColor(): string {
    if (this.accentRev < 0 && this.themeDark) {
      return Tokens.lineSoft;
    }
    return this.inRepost ? Tokens.line : Tokens.accentTintBorder;
  }

  private resolvedTitle(): string {
    const t: string = this.qa.title.trim();
    return t !== '' ? t : '充电专属问答';
  }

  private resolvedSubtitle(): string {
    const sub: string = (this.qa.subtitle ?? '').trim();
    if (sub !== '') {
      return sub;
    }
    const up: string = this.authorName.trim();
    if (up !== '') {
      return '前往 @' + up + ' 的充电专属问答';
    }
    return '点击前往查看充电专属问答内容';
  }

  private actionText(): string {
    if (this.qa.qaId !== undefined && this.qa.qaId !== '') {
      return '看详情';
    }
    return '去围观';
  }

  build() {
    Row({ space: this.dense ? 5 : (this.compact ? 8 : 10) }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.bolt_fill'))
          .fontSize(this.dense ? 12 : (this.compact ? 14 : 16))
          .fontColor([this.inkColor()])
      }
      .width(this.dense ? 22 : (this.compact ? 28 : 34))
      .height(this.dense ? 22 : (this.compact ? 28 : 34))
      .borderRadius(this.isContinuous() ? 4 : (this.dense ? 7 : (this.compact ? 9 : 11)))
      .backgroundColor(this.badgeBg())
      .flexShrink(0)

      Column({ space: this.dense ? 0 : 2 }) {
        Text(this.resolvedTitle())
          .fontSize(this.dense ? 11 : (this.compact ? 12.5 : (this.isDetail ? Tokens.fsBody : 13.5)))
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        if (!this.dense && !this.compact) {
          Text(this.resolvedSubtitle())
            .fontSize(this.isDetail ? 12 : 11.5)
            .fontColor(Tokens.dim2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Row({ space: 2 }) {
        if (!this.dense) {
          Text(this.actionText())
            .fontSize(this.compact ? 11 : Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.inkColor())
            .maxLines(1)
        }
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(this.dense ? 10.5 : 11.5)
          .fontColor([this.inkColor()])
      }
      .padding({
        left: this.dense ? 5 : (this.compact ? 8 : 10),
        right: this.dense ? 4 : (this.compact ? 6 : 8),
        top: this.dense ? 3 : 5,
        bottom: this.dense ? 3 : 5
      })
      .borderRadius(this.isContinuous() ? 4 : Tokens.rPill)
      .backgroundColor(this.badgeBg())
      .alignItems(VerticalAlign.Center)
      .flexShrink(0)
    }
    .width('100%')
    .padding({
      left: this.dense ? 7 : (this.compact ? 9 : 11),
      right: this.dense ? 7 : (this.compact ? 9 : 11),
      top: this.dense ? 6 : (this.compact ? 7 : 9),
      bottom: this.dense ? 6 : (this.compact ? 7 : 9)
    })
    .borderRadius(this.isContinuous() ? 4 : (this.dense ? Tokens.rSm : Tokens.rMd))
    .backgroundColor(this.cardBg())
    .border({ width: 0.5, color: this.cardBorderColor() })
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .onClick(() => {
      if (this.qa.url !== '') {
        Haptics.tap();
        this.onOpen(this.qa);
      }
    })
  }
}
