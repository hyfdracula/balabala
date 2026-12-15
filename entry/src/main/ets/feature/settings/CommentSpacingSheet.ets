import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import {
  COMMENT_SPACING_OPTIONS,
  COMMENT_SPACING_STANDARD,
  CommentCardSpacingMode,
  CommentSpacingOptionSpec,
  PlayerCommentSpacingMetrics,
  SubReplyPreviewSpacingMetrics,
  commentCardSpacingLabel,
  normalizeCommentCardSpacing,
  resolvePlayerCommentSpacing,
  resolveSubReplyPreviewSpacing
} from '../../core/comment/CommentSpacingPolicy';

/**
 * 评论信息框间距实时预览与档位选择半模态内容：
 * - 上方提供双卡片仿真评论列表预览，直接按当前选中档位实时演算外边距、四向内边距、条目间隔与楼中楼框留白；
 * - 下方提供「极紧凑 / 紧凑 / 标准（默认）/ 宽松」四档一键切换与「恢复标准」快捷复位；
 * - 完整适配浅色、深色、AMOLED 纯黑、HDS 材质与短外屏/窄屏滚动安全高度。
 */
@Component
export struct CommentSpacingSheet {
  @Prop selectedMode: CommentCardSpacingMode = COMMENT_SPACING_STANDARD;
  onSelect: (mode: CommentCardSpacingMode) => void = () => {};

  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;
  @StorageLink(StorageKeys.PURE_BLACK_DARK) pureBlackDark: boolean = false;
  @StorageLink(StorageKeys.HDS_ON) hdsOn: boolean = true;
  @StorageLink(StorageKeys.ACCENT_REV) accentRev: number = 0;
  @StorageLink(StorageKeys.WIN_WIDTH_VP) winWidthVp: number = 390;
  @StorageLink(StorageKeys.WIN_HEIGHT_VP) winHeightVp: number = 844;
  @StorageLink(StorageKeys.BOTTOM_INSET) bottomInset: number = 20;

  private activeMode(): CommentCardSpacingMode {
    return normalizeCommentCardSpacing(this.selectedMode);
  }

  private previewMetrics(): PlayerCommentSpacingMetrics {
    return resolvePlayerCommentSpacing(this.activeMode(), false, false, Tokens.pagePad);
  }

  private previewSubMetrics(): SubReplyPreviewSpacingMetrics {
    return resolveSubReplyPreviewSpacing(this.activeMode(), false);
  }

  private previewCardBg(): string {
    const _d: boolean = this.themeDark;
    const _p: boolean = this.pureBlackDark;
    const _a: number = this.accentRev;
    if (_a < 0 && _d && _p) {
      return Tokens.surface;
    }
    return Mat.cardBg(this.hdsOn);
  }

  private previewShellBg(): string {
    const _d: boolean = this.themeDark;
    const _p: boolean = this.pureBlackDark;
    if (_d && _p) {
      return '#000000';
    }
    return Tokens.bg;
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        // 顶部标题、恢复标准按钮与当前档位胶囊
        Row({ space: 6 }) {
          Text('评论信息框间距')
            .fontSize(Tokens.fsSection)
            .minFontSize(13)
            .maxFontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
            .maxFontScale(1.12)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ minWidth: 0 })
            .layoutWeight(1)

          if (this.activeMode() !== COMMENT_SPACING_STANDARD) {
            Text('恢复标准')
              .id('settings_comment_spacing_reset_btn')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .maxFontScale(1.1)
              .maxLines(1)
              .padding({ left: this.winWidthVp < 350 ? 8 : 10, right: this.winWidthVp < 350 ? 8 : 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.tick();
                this.onSelect(COMMENT_SPACING_STANDARD);
              })
          }

          Text(commentCardSpacingLabel(this.activeMode()))
            .id('settings_comment_spacing_badge')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.accent)
            .maxFontScale(1.1)
            .maxLines(1)
            .padding({ left: this.winWidthVp < 350 ? 8 : 10, right: this.winWidthVp < 350 ? 8 : 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.surface2)
            .flexShrink(0)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 实时评论信息框留白预览（直观呈现左右外边距、四向内边距、卡片间距与楼中楼预览框变化）
        Column({ space: 6 }) {
          Row() {
            Text('实时排版预览')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.dim2)
            Blank()
            Text('边距 ' + this.previewMetrics().listPadH + '+' + this.previewMetrics().cardPadH + 'vp · 间隔 ' + this.previewMetrics().listSpace + 'vp')
              .fontSize(10.5)
              .fontColor(Tokens.dim2)
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 8 })

          Column({ space: this.previewMetrics().listSpace }) {
            // 示例评论卡片 1（含楼中楼摘要框）
            Row({ space: this.previewMetrics().rowGap }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.person_fill'))
                  .fontSize(Math.round(this.previewMetrics().avatarSize * 0.48))
                  .fontColor([Tokens.accent])
              }
              .width(this.previewMetrics().avatarSize)
              .height(this.previewMetrics().avatarSize)
              .borderRadius(this.previewMetrics().avatarSize / 2)
              .backgroundColor(Tokens.accentSoft)
              .flexShrink(0)

              Column({ space: this.previewMetrics().contentGap }) {
                Row({ space: 5 }) {
                  Text('BalaBala 观众')
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.dim)
                    .maxLines(1)
                  Text('UP')
                    .fontSize(8.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#FFFFFF')
                    .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                    .borderRadius(3)
                    .backgroundColor(Tokens.accent)
                  Blank()
                  Text('2分钟前')
                    .fontSize(10)
                    .fontColor(Tokens.dim2)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Text('收窄信息框上下左右留白后，一屏能多看不少热评，长楼讨论也更顺畅。')
                  .fontSize(12.5)
                  .lineHeight(18)
                  .fontColor(Tokens.fg)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')

                Row({ space: 12 }) {
                  Row({ space: 3 }) {
                    SymbolGlyph($r('sys.symbol.hand_thumbsup'))
                      .fontSize(12.5)
                      .fontColor([Tokens.dim2])
                    Text('128')
                      .fontSize(11)
                      .fontColor(Tokens.dim2)
                  }
                  .alignItems(VerticalAlign.Center)

                  Row({ space: 3 }) {
                    SymbolGlyph($r('sys.symbol.message'))
                      .fontSize(12)
                      .fontColor([Tokens.dim2])
                    Text('回复')
                      .fontSize(11)
                      .fontColor(Tokens.dim2)
                  }
                  .alignItems(VerticalAlign.Center)
                }
                .padding({ top: Math.max(1, this.previewMetrics().actionPadV - 3), bottom: Math.max(1, this.previewMetrics().actionPadV - 3) })

                Column({ space: this.previewSubMetrics().itemGap }) {
                  Text('热心网友：实测紧凑档看着刚好，不挤也不空')
                    .fontSize(11)
                    .fontColor(Tokens.dim)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  Text('共 12 条回复')
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accent)
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .padding({
                  left: this.previewSubMetrics().boxPadH,
                  right: this.previewSubMetrics().boxPadH,
                  top: this.previewSubMetrics().boxPadV,
                  bottom: this.previewSubMetrics().boxPadV
                })
                .margin({ top: this.previewSubMetrics().topMargin })
                .borderRadius(8)
                .backgroundColor(Tokens.surface2)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
            .padding({
              left: this.previewMetrics().cardPadH,
              right: this.previewMetrics().cardPadH,
              top: this.previewMetrics().cardPadTop,
              bottom: this.previewMetrics().cardPadBottom
            })
            .borderRadius(this.previewMetrics().cardRadius)
            .backgroundColor(this.previewCardBg())
            .border(Mat.cardBorder(this.hdsOn))

            // 示例评论卡片 2（展示卡片间纵向间隔）
            Row({ space: this.previewMetrics().rowGap }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.person_fill'))
                  .fontSize(Math.round(this.previewMetrics().avatarSize * 0.48))
                  .fontColor([Tokens.dim2])
              }
              .width(this.previewMetrics().avatarSize)
              .height(this.previewMetrics().avatarSize)
              .borderRadius(this.previewMetrics().avatarSize / 2)
              .backgroundColor(Tokens.surface2)
              .flexShrink(0)

              Column({ space: this.previewMetrics().contentGap }) {
                Row({ space: 5 }) {
                  Text('路过的弹幕君')
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.dim)
                    .maxLines(1)
                  Blank()
                  Text('刚刚')
                    .fontSize(10)
                    .fontColor(Tokens.dim2)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Text('视频、竖屏连刷、动态与专栏评论及楼中楼均会同步生效。')
                  .fontSize(12.5)
                  .lineHeight(18)
                  .fontColor(Tokens.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
            .padding({
              left: this.previewMetrics().cardPadH,
              right: this.previewMetrics().cardPadH,
              top: this.previewMetrics().cardPadTop,
              bottom: this.previewMetrics().cardPadBottom
            })
            .borderRadius(this.previewMetrics().cardRadius)
            .backgroundColor(this.previewCardBg())
            .border(Mat.cardBorder(this.hdsOn))
          }
          .width('100%')
          .padding({
            left: this.previewMetrics().listPadH,
            right: this.previewMetrics().listPadH,
            top: this.previewMetrics().listPadTop,
            bottom: 10
          })
          .animation(Motion.flagshipSnappy())
        }
        .width('100%')
        .borderRadius(Tokens.rCard)
        .backgroundColor(this.previewShellBg())
        .border({ width: 0.5, color: Tokens.line })
        .clip(true)

        // 四档预设选项列表
        Column({ space: 8 }) {
          ForEach(COMMENT_SPACING_OPTIONS, (opt: CommentSpacingOptionSpec) => {
            Row({ space: 12 }) {
              Column({ space: 2 }) {
                Text(opt.label)
                  .fontSize(Tokens.fsBody)
                  .fontWeight(this.activeMode() === opt.id ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.activeMode() === opt.id ? Tokens.accent : Tokens.fg)
                Text(opt.desc)
                  .fontSize(11.5)
                  .lineHeight(16)
                  .fontColor(Tokens.dim2)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (this.activeMode() === opt.id) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(17)
                  .fontColor([Tokens.accent])
                  .flexShrink(0)
              }
            }
            .id('settings_comment_spacing_opt_' + opt.id)
            .accessibilityText(opt.label + (this.activeMode() === opt.id ? '，已选中' : ''))
            .width('100%')
            .padding({ left: 14, right: 14, top: 11, bottom: 11 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.activeMode() === opt.id ? Tokens.accentSoft : Tokens.surface2)
            .border({
              width: this.activeMode() === opt.id ? 1 : 0.5,
              color: this.activeMode() === opt.id ? Tokens.accent : Tokens.lineSoft
            })
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .onClick(() => {
              Haptics.tick();
              this.onSelect(opt.id);
            })
          }, (opt: CommentSpacingOptionSpec) => 'cmt_sp_' + opt.id)
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: Math.max(26, this.bottomInset + 20) })
    }
    .id('settings_comment_card_spacing_sheet')
    .width('100%')
    .constraintSize({ maxHeight: Math.max(280, Math.min(620, Math.round(this.winHeightVp * 0.78))) })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }
}
