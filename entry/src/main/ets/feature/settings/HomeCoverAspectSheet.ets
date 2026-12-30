import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  HOME_COVER_ASPECT_DEFAULT,
  HOME_COVER_ASPECT_OPTIONS,
  HomeCoverAspectOption,
  HomeCoverAspectRatio,
  homeCoverAspectPreviewHint,
  homeCoverAspectShortLabel,
  normalizeHomeCoverAspectRatio,
  resolveHomeCoverAspectNumber
} from '../home/HomeCoverAspectPolicy';
import {
  HomeFeedCardBoxLayout,
  resolveHomeFeedCardBoxLayout
} from '../player/PlayerInfoBoxStylePolicy';

/**
 * 首页封面比例实时预览与选择半模态：
 * - 顶部提供双列首页卡片实时对照预览，点选默认 / 16:9 / 16:10 / 4:3 时封面高度丝滑形变；
 * - 联动当前「卡片与信息区样式」（圆角卡片式 / 官方接续式）与浅色 / 深色 / AMOLED 纯黑主题；
 * - 支持「恢复默认」一键复位与短外屏/窄屏安全滚动高度。
 */
@Component
export struct HomeCoverAspectSheet {
  @Prop selectedRatio: HomeCoverAspectRatio = HOME_COVER_ASPECT_DEFAULT;
  onSelect: (ratio: HomeCoverAspectRatio) => void = () => {};

  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.PURE_BLACK_DARK) pureBlackDark: boolean = false;
  @StorageLink(StorageKeys.HDS_ON) hdsOn: boolean = true;
  @StorageLink(StorageKeys.ACCENT_REV) accentRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.WIN_WIDTH_VP) winWidthVp: number = 390;
  @StorageLink(StorageKeys.WIN_HEIGHT_VP) winHeightVp: number = 844;
  @StorageLink(StorageKeys.BOTTOM_INSET) bottomInset: number = 20;

  private activeRatio(): HomeCoverAspectRatio {
    return normalizeHomeCoverAspectRatio(this.selectedRatio);
  }

  private previewGrid2Aspect(): number {
    return resolveHomeCoverAspectNumber(this.activeRatio(), 'grid2');
  }

  private previewHomeBox(): HomeFeedCardBoxLayout {
    return resolveHomeFeedCardBoxLayout(this.playerInfoBoxStyle, 'grid2', this.winWidthVp, Tokens.pagePad, 1);
  }

  private previewShellBg(): string {
    const _a: number = this.accentRev;
    if (_a < 0) {
      return this.pal.bg;
    }
    if (this.themeDark && this.pureBlackDark) {
      return '#000000';
    }
    return this.pal.bg;
  }

  private previewCardBg(): ResourceColor {
    if (this.previewHomeBox().continuous) {
      return this.pal.surface;
    }
    return Mat.cardBg(this.hdsOn, this.pal);
  }

  private previewCardBorder(): BorderOptions {
    if (this.previewHomeBox().continuous) {
      return (this.themeDark && this.pureBlackDark)
        ? { width: 0.5, color: this.pal.lineSoft }
        : { width: 0, color: Color.Transparent };
    }
    return Mat.cardBorder(this.hdsOn, this.pal);
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        // 顶部标题、恢复默认按钮与当前比例胶囊
        Row({ space: 6 }) {
          Text('首页封面比例')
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

          if (this.activeRatio() !== HOME_COVER_ASPECT_DEFAULT) {
            Text('恢复默认')
              .id('settings_home_cover_aspect_reset_btn')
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
                this.onSelect(HOME_COVER_ASPECT_DEFAULT);
              })
          }

          Text(homeCoverAspectShortLabel(this.activeRatio()))
            .id('settings_home_cover_aspect_badge')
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

        // 实时双列首页卡片比例预览区
        Column({ space: 0 }) {
          Row() {
            Text('首页双列预览')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.dim2)
            Blank()
            Text(homeCoverAspectPreviewHint(this.activeRatio()))
              .fontSize(10.5)
              .fontColor(this.pal.dim2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 8, bottom: 6 })

          Row({ space: this.previewHomeBox().gapX }) {
            ForEach(['16:9 宽屏推荐视频', '4:3 高画幅精选视频'], (cardTitle: string, idx: number) => {
              Column() {
                Stack({ alignContent: Alignment.BottomStart }) {
                  Row()
                    .width('100%')
                    .height('100%')
                    .linearGradient({
                      angle: 135,
                      colors: idx === 0
                        ? (this.themeDark
                          ? [['#3D2430', 0.0], ['#241C2A', 1.0]]
                          : [['#FFE0EA', 0.0], ['#EDE5FF', 1.0]])
                        : (this.themeDark
                          ? [['#1D2E3B', 0.0], ['#1B2230', 1.0]]
                          : [['#DCEEFF', 0.0], ['#E6F5EC', 1.0]])
                    })

                  Text(homeCoverAspectShortLabel(this.activeRatio()))
                    .fontSize(10)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.themeDark ? '#CCFFFFFF' : '#B3181A20')
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .borderRadius(5)
                    .backgroundColor(this.themeDark ? '#4D000000' : '#99FFFFFF')
                    .position({ x: 6, y: 6 })

                  Row()
                    .width('100%')
                    .height(24)
                    .linearGradient({
                      angle: 180,
                      colors: [['#00000000', 0.0], ['#80000000', 1.0]]
                    })

                  Row() {
                    Text(idx === 0 ? '18.6万' : '42.3万')
                      .fontSize(9.5)
                      .fontColor('#F2FFFFFF')
                    Blank()
                    Text(idx === 0 ? '08:24' : '12:05')
                      .fontSize(9)
                      .fontColor('#FFFFFF')
                      .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                      .borderRadius(4)
                      .backgroundColor('#73000000')
                  }
                  .width('100%')
                  .padding({ left: 6, right: 6, bottom: 4 })
                  .alignItems(VerticalAlign.Center)
                }
                .width('100%')
                .aspectRatio(this.previewGrid2Aspect())
                .borderRadius({
                  topLeft: this.previewHomeBox().coverTopRadius,
                  topRight: this.previewHomeBox().coverTopRadius,
                  bottomLeft: this.previewHomeBox().coverBottomRadius,
                  bottomRight: this.previewHomeBox().coverBottomRadius
                })
                .clip(true)
                .animation(Motion.flagshipSnappy())

                Column({ space: 2 }) {
                  Text(cardTitle)
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.fg)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                  Text(idx === 0 ? '横屏内容 · 首页卡片' : '官方封面 · 首页卡片')
                    .fontSize(9.5)
                    .fontColor(this.pal.dim2)
                    .maxLines(1)
                    .width('100%')
                }
                .width('100%')
                .padding({
                  left: this.previewHomeBox().gridInfoPadH,
                  right: this.previewHomeBox().gridInfoPadRight,
                  top: 6,
                  bottom: 6
                })
                .alignItems(HorizontalAlign.Start)
              }
              .layoutWeight(1)
              .borderRadius(this.previewHomeBox().cardRadius)
              .backgroundColor(this.previewCardBg())
              .border(this.previewCardBorder())
              .clip(true)
            }, (cardTitle: string) => 'hca_p_' + cardTitle)
          }
          .width('100%')
          .padding({
            left: this.previewHomeBox().continuous ? 6 : 12,
            right: this.previewHomeBox().continuous ? 6 : 12,
            top: 2,
            bottom: 10
          })
          .animation(Motion.flagshipSnappy())
        }
        .width('100%')
        .borderRadius(Tokens.rCard)
        .backgroundColor(this.previewShellBg())
        .border({ width: 0.5, color: this.pal.line })
        .clip(true)

        // 比例档位选项列表
        Column({ space: 8 }) {
          ForEach(HOME_COVER_ASPECT_OPTIONS, (opt: HomeCoverAspectOption) => {
            Row({ space: 12 }) {
              Column({ space: 2 }) {
                Text(opt.label)
                  .fontSize(Tokens.fsBody)
                  .fontWeight(this.activeRatio() === opt.id ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.activeRatio() === opt.id ? this.pal.accent : this.pal.fg)
                Text(opt.desc)
                  .fontSize(11.5)
                  .lineHeight(16)
                  .fontColor(this.pal.dim2)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (this.activeRatio() === opt.id) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(17)
                  .fontColor([this.pal.accent])
                  .flexShrink(0)
              }
            }
            .id('settings_home_cover_aspect_opt_' + opt.domId)
            .accessibilityText(opt.label + (this.activeRatio() === opt.id ? '，已选中' : ''))
            .width('100%')
            .padding({ left: 14, right: 14, top: 11, bottom: 11 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.activeRatio() === opt.id ? this.pal.accentSoft : this.pal.surface2)
            .border({
              width: this.activeRatio() === opt.id ? 1 : 0.5,
              color: this.activeRatio() === opt.id ? this.pal.accent : this.pal.lineSoft
            })
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .onClick(() => {
              Haptics.tick();
              this.onSelect(opt.id);
            })
          }, (opt: HomeCoverAspectOption) => 'hca_opt_' + opt.domId)
        }
        .width('100%')

        Text('仅作用于首页推荐、热门、排行、直播与官方分区视频卡片（番剧影视竖版海报不受影响）。')
          .fontSize(11)
          .lineHeight(16)
          .fontColor(this.pal.dim2)
          .width('100%')
          .padding({ left: 2, right: 2 })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: Math.max(26, this.bottomInset + 20) })
    }
    .id('settings_home_cover_aspect_sheet')
    .width('100%')
    .constraintSize({ maxHeight: Math.max(280, Math.min(620, Math.round(this.winHeightVp * 0.78))) })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }
}
