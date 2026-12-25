import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  HomeFeedCardBoxLayout,
  PLAYER_INFO_BOX_CARD,
  PLAYER_INFO_BOX_STYLE_DEFAULT,
  PLAYER_INFO_BOX_STYLE_OPTIONS,
  PlayerCommentBoxLayout,
  PlayerInfoBoxStyle,
  PlayerInfoBoxStyleOption,
  isContinuousPlayerInfoBox,
  normalizePlayerInfoBoxStyle,
  playerInfoBoxStyleShortLabel,
  resolveHomeFeedCardBoxLayout,
  resolvePlayerCommentBoxLayout,
  resolvePlayerPanelUsesSurfaceBg,
  resolveSubReplyPreviewRadius
} from '../player/PlayerInfoBoxStylePolicy';
import { PrefsStore } from '../../core/storage/PrefsStore';

/**
 * 播放页信息区（评论 / 相关推荐 / 直播弹幕流 / 兄弟评论区）展示样式实时预览与选择半模态：
 * - 上方提供双态实时仿真预览（直观对照「圆角卡片式」独立卡片留白 vs「官方接续式」通栏 0.5vp 分隔线）；
 * - 下方提供一键切换与「恢复默认」快捷复位；
 * - 完整绑定响应式 `StorageKeys.THEME_PALETTE`，适配浅色、深色、AMOLED 纯黑、HDS 材质与短外屏/窄屏滚动安全高度。
 */
@Component
export struct PlayerInfoBoxStyleSheet {
  @Prop selectedStyle: PlayerInfoBoxStyle = PLAYER_INFO_BOX_STYLE_DEFAULT;
  onSelect: (style: PlayerInfoBoxStyle) => void = () => {};

  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.PURE_BLACK_DARK) pureBlackDark: boolean = false;
  @StorageLink(StorageKeys.HDS_ON) hdsOn: boolean = true;
  @StorageLink(StorageKeys.ACCENT_REV) accentRev: number = 0;
  @StorageLink(StorageKeys.COMMENT_CARD_SPACING) commentCardSpacing: string = PrefsStore.settings().commentCardSpacing;
  @StorageLink(StorageKeys.WIN_WIDTH_VP) winWidthVp: number = 390;
  @StorageLink(StorageKeys.WIN_HEIGHT_VP) winHeightVp: number = 844;
  @StorageLink(StorageKeys.BOTTOM_INSET) bottomInset: number = 20;

  private activeStyle(): PlayerInfoBoxStyle {
    return normalizePlayerInfoBoxStyle(this.selectedStyle);
  }

  private isContinuous(): boolean {
    return isContinuousPlayerInfoBox(this.activeStyle());
  }

  private previewBox(): PlayerCommentBoxLayout {
    return resolvePlayerCommentBoxLayout(this.activeStyle(), this.commentCardSpacing, false, false, Tokens.pagePad);
  }

  private previewHomeBox(): HomeFeedCardBoxLayout {
    return resolveHomeFeedCardBoxLayout(this.activeStyle(), 'grid2', this.winWidthVp, Tokens.pagePad, 1);
  }

  private previewHomeCardBg(): ResourceColor {
    if (this.previewHomeBox().continuous) {
      return this.pal.surface;
    }
    return Mat.cardBg(this.hdsOn, this.pal);
  }

  private previewHomeCardBorder(): BorderOptions {
    if (this.previewHomeBox().continuous) {
      return (this.themeDark && this.pureBlackDark)
        ? { width: 0.5, color: this.pal.lineSoft }
        : { width: 0, color: Color.Transparent };
    }
    return Mat.cardBorder(this.hdsOn, this.pal);
  }

  private previewShellBg(): string {
    const _a: number = this.accentRev;
    if (_a < 0) {
      return this.pal.bg;
    }
    if (resolvePlayerPanelUsesSurfaceBg(this.activeStyle(), this.themeDark)) {
      return this.pal.surface;
    }
    if (this.themeDark && this.pureBlackDark) {
      return '#000000';
    }
    return this.pal.bg;
  }

  private previewItemBg(): ResourceColor {
    if (!this.previewBox().showCardChrome) {
      return Color.Transparent;
    }
    if (this.themeDark && this.pureBlackDark && !this.hdsOn) {
      return this.pal.surface;
    }
    return Mat.cardBg(this.hdsOn, this.pal);
  }

  private previewItemBorder(): BorderOptions {
    if (!this.previewBox().showCardChrome) {
      return { width: { bottom: 0.5 }, color: this.pal.lineSoft };
    }
    return Mat.cardBorder(this.hdsOn, this.pal);
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        // 顶部标题、恢复默认按钮与当前样式胶囊
        Row({ space: 6 }) {
          Text('卡片与信息区样式')
            .fontSize(Tokens.fsSection)
            .minFontSize(13)
            .maxFontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxFontScale(1.12)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ minWidth: 0 })
            .layoutWeight(1)

          if (this.activeStyle() !== PLAYER_INFO_BOX_CARD) {
            Text('恢复默认')
              .id('settings_info_box_style_reset_btn')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
              .maxFontScale(1.1)
              .maxLines(1)
              .padding({ left: this.winWidthVp < 350 ? 8 : 10, right: this.winWidthVp < 350 ? 8 : 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accentSoft)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.tick();
                this.onSelect(PLAYER_INFO_BOX_CARD);
              })
          }

          Text(playerInfoBoxStyleShortLabel(this.activeStyle()))
            .id('settings_info_box_style_badge')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.accent)
            .maxFontScale(1.1)
            .maxLines(1)
            .padding({ left: this.winWidthVp < 350 ? 8 : 10, right: this.winWidthVp < 350 ? 8 : 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.surface2)
            .flexShrink(0)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 实时视觉对照预览（首页双列推荐 + 评论与相关推荐同步呈现圆角卡片 vs 官方方形接续）
        Column({ space: 0 }) {
          Row() {
            Text('首页推荐预览')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.dim2)
            Blank()
            Text(this.isContinuous() ? '方形微圆角 · 直边封面 · 紧贴网格' : '大圆角独立卡片 · 宽留白')
              .fontSize(10.5)
              .fontColor(this.pal.dim2)
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 8, bottom: 5 })

          Row({ space: this.previewHomeBox().gapX }) {
            ForEach(['首页双列推荐 · 官方方形直边', '热门精选 · 封面底沿直边接续'], (cardTitle: string, idx: number) => {
              Column() {
                Row()
                  .width('100%')
                  .height(34)
                  .backgroundColor(idx === 0 ? this.pal.accentSoft : this.pal.surface3)
                  .borderRadius({
                    topLeft: this.previewHomeBox().coverTopRadius,
                    topRight: this.previewHomeBox().coverTopRadius,
                    bottomLeft: this.previewHomeBox().coverBottomRadius,
                    bottomRight: this.previewHomeBox().coverBottomRadius
                  })
                Column({ space: 2 }) {
                  Text(cardTitle)
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.fg)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  Text(idx === 0 ? 'BalaBala 精选' : 'UP 主投稿')
                    .fontSize(9.5)
                    .fontColor(this.pal.dim2)
                    .maxLines(1)
                    .width('100%')
                }
                .width('100%')
                .padding({ left: this.previewHomeBox().gridInfoPadH, right: this.previewHomeBox().gridInfoPadRight, top: 5, bottom: 5 })
                .alignItems(HorizontalAlign.Start)
              }
              .layoutWeight(1)
              .borderRadius(this.previewHomeBox().cardRadius)
              .backgroundColor(this.previewHomeCardBg())
              .border(this.previewHomeCardBorder())
              .clip(true)
            }, (cardTitle: string) => 'hp_' + cardTitle)
          }
          .width('100%')
          .padding({
            left: this.isContinuous() ? 6 : 12,
            right: this.isContinuous() ? 6 : 12,
            top: 2,
            bottom: 8
          })
          .backgroundColor(this.themeDark && this.pureBlackDark ? '#000000' : this.pal.bg)
          .animation(Motion.flagshipSnappy())

          Row()
            .width('100%')
            .height(0.5)
            .backgroundColor(this.pal.line)

          Row() {
            Text('评论与推荐预览')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.dim2)
            Blank()
            Text(this.isContinuous() ? '通栏无卡片 · 0.5vp 细分隔线' : '独立圆角卡片 · 留白分隔')
              .fontSize(10.5)
              .fontColor(this.pal.dim2)
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 8, bottom: 6 })
          .border(this.isContinuous()
            ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
            : { width: 0, color: Color.Transparent })

          Column({ space: this.previewBox().listSpace }) {
            // 示例评论 1（含楼中楼摘要预览块）
            Row({ space: 9 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.person_fill'))
                  .fontSize(14)
                  .fontColor([this.pal.accent])
              }
              .width(30)
              .height(30)
              .borderRadius(15)
              .backgroundColor(this.pal.accentSoft)
              .flexShrink(0)

              Column({ space: 4 }) {
                Row({ space: 5 }) {
                  Text('BalaBala 观众')
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.dim)
                    .maxLines(1)
                  Text('UP')
                    .fontSize(8.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.pal.accentInk)
                    .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                    .borderRadius(3)
                    .backgroundColor(this.pal.accent)
                  Blank()
                  Text('刚刚')
                    .fontSize(10)
                    .fontColor(this.pal.dim2)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Text('官方接续式去掉卡片外框与留白间隙，每条评论与推荐视频以细线自然衔接。')
                  .fontSize(12.5)
                  .lineHeight(18)
                  .fontColor(this.pal.fg)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')

                Column({ space: 2 }) {
                  Text('热心网友：两种样式都能自由切换，新旧习惯都照顾到了')
                    .fontSize(11)
                    .fontColor(this.pal.dim)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  Text('共 18 条回复')
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.accent)
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
                .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                .borderRadius(resolveSubReplyPreviewRadius(this.activeStyle(), false))
                .backgroundColor(this.pal.surface2)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
            .padding({
              left: this.previewBox().itemPadH,
              right: this.previewBox().itemPadH,
              top: 10,
              bottom: 10
            })
            .borderRadius(this.previewBox().itemRadius)
            .backgroundColor(this.previewItemBg())
            .border(this.previewItemBorder())

            // 示例评论 2（展示相邻条目衔接样式）
            Row({ space: 9 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.person_fill'))
                  .fontSize(14)
                  .fontColor([this.pal.dim2])
              }
              .width(30)
              .height(30)
              .borderRadius(15)
              .backgroundColor(this.pal.surface2)
              .flexShrink(0)

              Column({ space: 3 }) {
                Row({ space: 5 }) {
                  Text('路过的弹幕君')
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.dim)
                    .maxLines(1)
                  Blank()
                  Text('3分钟前')
                    .fontSize(10)
                    .fontColor(this.pal.dim2)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Text('首页、动态、我的、设置、播放页简介（三连/选集/分段/章节/合集）、评论与推荐同步生效。')
                  .fontSize(12.5)
                  .lineHeight(18)
                  .fontColor(this.pal.fg)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .alignItems(VerticalAlign.Top)
            .padding({
              left: this.previewBox().itemPadH,
              right: this.previewBox().itemPadH,
              top: 10,
              bottom: 10
            })
            .borderRadius(this.previewBox().itemRadius)
            .backgroundColor(this.previewItemBg())
            .border(this.previewItemBorder())
          }
          .width('100%')
          .padding({
            left: this.previewBox().listPadH,
            right: this.previewBox().listPadH,
            top: this.isContinuous() ? 0 : 4,
            bottom: this.isContinuous() ? 4 : 10
          })
          .animation(Motion.flagshipSnappy())
        }
        .width('100%')
        .borderRadius(Tokens.rCard)
        .backgroundColor(this.previewShellBg())
        .border({ width: 0.5, color: this.pal.line })
        .clip(true)

        // 样式选项列表
        Column({ space: 8 }) {
          ForEach(PLAYER_INFO_BOX_STYLE_OPTIONS, (opt: PlayerInfoBoxStyleOption) => {
            Row({ space: 12 }) {
              Column({ space: 2 }) {
                Text(opt.label)
                  .fontSize(Tokens.fsBody)
                  .fontWeight(this.activeStyle() === opt.id ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.activeStyle() === opt.id ? this.pal.accent : this.pal.fg)
                Text(opt.desc)
                  .fontSize(11.5)
                  .lineHeight(16)
                  .fontColor(this.pal.dim2)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (this.activeStyle() === opt.id) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(17)
                  .fontColor([this.pal.accent])
                  .flexShrink(0)
              }
            }
            .id('settings_info_box_style_opt_' + opt.id)
            .accessibilityText(opt.label + (this.activeStyle() === opt.id ? '，已选中' : ''))
            .width('100%')
            .padding({ left: 14, right: 14, top: 11, bottom: 11 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.activeStyle() === opt.id ? this.pal.accentSoft : this.pal.surface2)
            .border({
              width: this.activeStyle() === opt.id ? 1 : 0.5,
              color: this.activeStyle() === opt.id ? this.pal.accent : this.pal.lineSoft
            })
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .onClick(() => {
              Haptics.tick();
              this.onSelect(opt.id);
            })
          }, (opt: PlayerInfoBoxStyleOption) => 'ibs_' + opt.id)
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: Math.max(26, this.bottomInset + 20) })
    }
    .id('settings_info_box_style_sheet')
    .width('100%')
    .constraintSize({ maxHeight: Math.max(280, Math.min(620, Math.round(this.winHeightVp * 0.78))) })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }
}
