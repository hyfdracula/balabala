import { Haptics } from '../../common/Haptics';
import { Motion } from '../../common/Motion';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  HOME_COVER_MARGIN_DEFAULT_VP,
  HOME_COVER_MARGIN_MAX_VP,
  HOME_COVER_MARGIN_MIN_VP,
  HOME_COVER_MARGIN_STEP_VP,
  homeCoverMarginPreviewHint,
  normalizeHomeCoverMarginVp,
  resolveHomeCoverMarginOverride
} from '../home/HomeCoverMarginPolicy';
import {
  HomeFeedCardBoxLayout,
  resolveHomeFeedCardBoxLayout
} from '../player/PlayerInfoBoxStylePolicy';

/**
 * 首页封面左右边距半模态：
 * - 顶部提供独立开关（默认关闭，100% 保留既有留白行为）；
 * - 开启后通过 0~32vp 无级滑块实时预览并调节首页信息流封面左右外边距；
 * - 联动当前「卡片与信息区样式」与浅色 / 深色 / AMOLED 纯黑主题，支持一键恢复默认。
 */
@Component
export struct HomeCoverMarginSheet {
  @Prop customOn: boolean = false;
  @Prop @Watch('onMarginPropChange') marginVp: number = HOME_COVER_MARGIN_DEFAULT_VP;
  onEnabledChange: (enabled: boolean) => void = () => {};
  onMarginChange: (vp: number) => void = () => {};
  onReset: () => void = () => {};

  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.PURE_BLACK_DARK) pureBlackDark: boolean = false;
  @StorageLink(StorageKeys.HDS_ON) hdsOn: boolean = true;
  @StorageLink(StorageKeys.ACCENT_REV) accentRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.WIN_WIDTH_VP) winWidthVp: number = 390;
  @StorageLink(StorageKeys.WIN_HEIGHT_VP) winHeightVp: number = 844;
  @StorageLink(StorageKeys.BOTTOM_INSET) bottomInset: number = 20;

  @State private sliderVp: number = HOME_COVER_MARGIN_DEFAULT_VP;
  private sliding: boolean = false;

  aboutToAppear(): void {
    this.sliderVp = normalizeHomeCoverMarginVp(this.marginVp);
  }

  private onMarginPropChange(): void {
    if (!this.sliding) {
      const normalized: number = normalizeHomeCoverMarginVp(this.marginVp);
      if (this.sliderVp !== normalized) {
        this.sliderVp = normalized;
      }
    }
  }

  private previewMarginOverride(): number {
    return resolveHomeCoverMarginOverride(this.customOn, this.sliderVp);
  }

  private previewHomeBox(): HomeFeedCardBoxLayout {
    return resolveHomeFeedCardBoxLayout(
      this.playerInfoBoxStyle,
      'grid2',
      this.winWidthVp,
      Tokens.pagePad,
      1,
      this.previewMarginOverride()
    );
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
    return this.pal.surface2;
  }

  private previewCardBorder(): BorderOptions {
    if (this.previewHomeBox().continuous) {
      return (this.themeDark && this.pureBlackDark)
        ? { width: 0.5, color: this.pal.lineSoft }
        : { width: 0, color: Color.Transparent };
    }
    return { width: 0.5, color: this.pal.lineSoft };
  }

  private currentDisplayMarginVp(): number {
    return this.customOn ? normalizeHomeCoverMarginVp(this.sliderVp) : this.previewHomeBox().outerPadH;
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Row({ space: 6 }) {
          Text('首页封面左右边距')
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

          if (this.customOn || normalizeHomeCoverMarginVp(this.marginVp) !== HOME_COVER_MARGIN_DEFAULT_VP) {
            Text('恢复默认')
              .id('settings_home_cover_margin_reset_btn')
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
                this.sliderVp = HOME_COVER_MARGIN_DEFAULT_VP;
                this.onReset();
              })
          }

          Text(this.customOn ? (String(normalizeHomeCoverMarginVp(this.sliderVp)) + 'vp') : '默认')
            .id('settings_home_cover_margin_badge')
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

        Row({ space: 12 }) {
          Column({ space: 3 }) {
            Text('自定义左右边距')
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
              .maxFontScale(1.12)
            Text('关闭时保持现有默认留白；开启后可通过下方滑块无级调节首页封面左右外边距')
              .fontSize(11.5)
              .lineHeight(16)
              .fontColor(this.pal.dim2)
              .maxFontScale(1.12)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Toggle({ type: ToggleType.Switch, isOn: this.customOn })
            .id('settings_home_cover_margin_toggle')
            .selectedColor(this.pal.accent)
            .flexShrink(0)
            .onChange((isOn: boolean) => {
              if (isOn === this.customOn) {
                return;
              }
              Haptics.toggle(isOn);
              this.onEnabledChange(isOn);
            })
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.pal.surface2)
        .alignItems(VerticalAlign.Center)

        Column({ space: 0 }) {
          Row() {
            Text('首页双列实时预览')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.dim2)
            Blank()
            Text(homeCoverMarginPreviewHint(this.customOn, this.sliderVp))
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

                  Text(this.customOn ? (String(normalizeHomeCoverMarginVp(this.sliderVp)) + 'vp') : '默认')
                    .fontSize(10)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.themeDark ? '#CCFFFFFF' : '#B3181A20')
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .borderRadius(5)
                    .backgroundColor(this.themeDark ? '#4D000000' : '#99FFFFFF')
                    .position({ x: 6, y: 6 })
                }
                .width('100%')
                .aspectRatio(1.72)
                .borderRadius({
                  topLeft: this.previewHomeBox().coverTopRadius,
                  topRight: this.previewHomeBox().coverTopRadius,
                  bottomLeft: this.previewHomeBox().coverBottomRadius,
                  bottomRight: this.previewHomeBox().coverBottomRadius
                })
                .clip(true)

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
            }, (cardTitle: string) => 'hcm_p_' + cardTitle)
          }
          .width('100%')
          .padding({
            left: this.previewHomeBox().outerPadH,
            right: this.previewHomeBox().outerPadH,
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

        Column({ space: 6 }) {
          Row() {
            Text('左右留白宽度')
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
              .maxFontScale(1.12)
            Blank()
            Text(this.customOn
              ? (String(normalizeHomeCoverMarginVp(this.sliderVp)) + 'vp')
              : ('默认 ' + String(this.currentDisplayMarginVp()) + 'vp'))
              .id('settings_home_cover_margin_value')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.customOn ? this.pal.accent : this.pal.dim2)
          }
          .width('100%')

          Slider({
            value: this.sliderVp,
            min: HOME_COVER_MARGIN_MIN_VP,
            max: HOME_COVER_MARGIN_MAX_VP,
            step: HOME_COVER_MARGIN_STEP_VP,
            style: SliderStyle.OutSet
          })
            .id('settings_home_cover_margin_slider')
            .width('100%')
            .enabled(this.customOn)
            .opacity(this.customOn ? 1 : 0.55)
            .selectedColor(this.pal.accent)
            .blockColor('#FFFFFF')
            .trackColor(this.pal.surface3)
            .onChange((v: number, mode: SliderChangeMode) => {
              if (!this.customOn) {
                return;
              }
              const snapped: number = normalizeHomeCoverMarginVp(v);
              this.sliderVp = snapped;
              if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                this.sliding = true;
              } else {
                this.sliding = false;
                Haptics.tick();
                this.onMarginChange(snapped);
              }
            })

          Row() {
            Text('0vp 贴边')
              .fontSize(10.5)
              .fontColor(this.pal.dim2)
            Blank()
            Text('16vp')
              .fontSize(10.5)
              .fontColor(this.pal.dim2)
            Blank()
            Text('32vp 更宽留白')
              .fontSize(10.5)
              .fontColor(this.pal.dim2)
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 11, bottom: 11 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.customOn ? this.pal.accentSoft : this.pal.surface2)
        .border({ width: 0.5, color: this.customOn ? this.pal.accent : this.pal.lineSoft })

        Text('仅调节首页推荐、热门、排行、直播与官方分区信息流视频封面的左右外边距；关闭时完全保持现有布局与交互不变，卡片内部排版与番剧竖版海报不受影响。')
          .fontSize(11)
          .lineHeight(16)
          .fontColor(this.pal.dim2)
          .width('100%')
          .padding({ left: 2, right: 2 })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: Math.max(26, this.bottomInset + 20) })
    }
    .id('settings_home_cover_margin_sheet')
    .width('100%')
    .constraintSize({ maxHeight: Math.max(280, Math.min(620, Math.round(this.winHeightVp * 0.78))) })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }
}
