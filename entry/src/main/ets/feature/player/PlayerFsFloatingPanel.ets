import { Haptics } from '../../common/Haptics';
import { Motion } from '../../common/Motion';
import { SafeArea } from '../../common/SafeArea';
import { Tokens } from '../../common/Tokens';
import { LiveQualityOption, SubtitleTrackMeta } from '../../common/Types';
import { isHdrQuality, liveQualityLabelOf, qualityLabelOf } from '../../core/api/BiliVideoApi';
import { SPEED_LIST } from './PlayerModels';

export function formatSpeedBadgeText(sp: number): string {
  if (!Number.isFinite(sp) || sp <= 0) {
    return '1.0x';
  }
  if (Math.abs(sp - Math.round(sp)) < 0.005) {
    return sp.toFixed(1) + 'x';
  }
  return sp + 'x';
}

/**
 * 全屏播放页悬浮磨砂玻璃控制面板（倍速 / 分辨率 / 字幕）：
 * - 锚定在对应底栏按钮正上方，点击外部或返回键即刻收起；
 * - 深浅色主题与沉浸光感/实色双皮肤自适应，滚动条清晰可见。
 */
@Component
export struct PlayerFsFloatingPanel {
  @Prop panelKind: string = ''; // 'speed' | 'quality' | 'subtitle'
  @Prop stageW: number = 800;
  @Prop stageH: number = 390;
  @Prop topSafePad: number = 12;
  @Prop bottomOffset: number = 64;
  @Prop anchorCenterX: number = 0;

  @Prop isLive: boolean = false;
  @Prop liveOptions: LiveQualityOption[] = [];
  @Prop currentLiveQn: number = 150;
  @Prop acceptQuality: number[] = [80, 64, 32, 16];
  @Prop currentQuality: number = 80;
  @Prop hasDashVideos: boolean = false;
  @Prop playbackSpeed: number = 1.0;

  @Prop subtitleTracks: SubtitleTrackMeta[] = [];
  @Prop subtitleOn: boolean = false;
  @Prop activeSubIdx: number = -1;
  @Prop secondarySubIdx: number = -1;

  hasTrackForQnFn: (qn: number) => boolean = () => true;
  onSelectSpeed: (sp: number) => void = () => {};
  onSelectLiveQn: (qn: number) => void = () => {};
  onSelectVodQn: (qn: number) => void = () => {};
  onSelectSubtitleTrack: (idx: number) => void = () => {};
  onSelectSecondarySubtitleTrack: (idx: number) => void = () => {};
  onOpenSubtitleSettings: () => void = () => {};
  onDismiss: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('accentRev') accentRev: number = 0;

  private panelWidth(): number {
    const raw: number = this.panelKind === 'speed' ? 172 : 216;
    return Math.min(raw, Math.max(148, this.stageW - 32));
  }

  private panelMaxHeight(): number {
    const topReserve: number = Math.max(12, this.topSafePad + 8);
    const botReserve: number = Math.max(54, this.bottomOffset + 8);
    return Math.max(144, Math.min(332, this.stageH - topReserve - botReserve));
  }

  private resolvedLeftX(): number {
    const w: number = this.panelWidth();
    const minX: number = 14;
    const maxX: number = Math.max(minX, this.stageW - w - 16);
    let desired: number;
    if (this.anchorCenterX > 0) {
      desired = this.anchorCenterX - w / 2;
    } else if (this.panelKind === 'quality') {
      desired = this.stageW - w - 116;
    } else if (this.panelKind === 'speed') {
      desired = this.stageW - w - 58;
    } else {
      desired = this.stageW - w - 20;
    }
    return Math.max(minX, Math.min(maxX, Math.round(desired)));
  }

  private panelBgColor(): ResourceColor {
    if (!this.hdsOn) {
      return this.themeDark ? '#F2171C28' : '#F5FFFFFF';
    }
    return Color.Transparent;
  }

  private panelBlurEffect(): BackgroundEffectOptions | undefined {
    if (!this.hdsOn) {
      return undefined;
    }
    const opts: BackgroundEffectOptions = {
      radius: 30,
      saturation: this.themeDark ? 1.25 : 1.38,
      brightness: this.themeDark ? 0.94 : 1.06,
      color: this.themeDark ? '#CC161B26' : '#C2F7F8FA',
      adaptiveColor: AdaptiveColor.DEFAULT,
      policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    };
    return opts;
  }

  private panelBorder(): BorderOptions {
    if (!this.hdsOn) {
      return { width: 1, color: this.themeDark ? '#2BFFFFFF' : '#1F000000' };
    }
    return { width: 1, color: this.themeDark ? '#38FFFFFF' : '#D9FFFFFF' };
  }

  private panelShadow(): ShadowOptions {
    return {
      radius: 26,
      color: this.themeDark ? '#66000000' : '#3A000000',
      offsetX: 0,
      offsetY: 8
    };
  }

  private itemFg(active: boolean): ResourceColor {
    if (active) {
      return this.themeDark ? '#FFFFFF' : '#111318';
    }
    return this.themeDark ? '#E6FFFFFF' : '#262A33';
  }

  private itemSubFg(): ResourceColor {
    return this.themeDark ? '#99FFFFFF' : '#6B7280';
  }

  private dividerColor(): ResourceColor {
    return this.themeDark ? '#24FFFFFF' : '#18000000';
  }

  @Builder
  rowDivider() {
    Row()
      .width('100%')
      .height(0.5)
      .backgroundColor(this.dividerColor())
      .padding({ left: 16, right: 16 })
  }

  @Builder
  speedRows() {
    Column() {
      ForEach(SPEED_LIST, (sp: number, idx: number) => {
        Column() {
          if (idx > 0) {
            Row()
              .width('100%')
              .height(0.5)
              .backgroundColor(this.dividerColor())
              .margin({ left: 16, right: 16 })
          }
          Row({ space: 8 }) {
            Text(formatSpeedBadgeText(sp))
              .fontSize(15.5)
              .fontWeight(Math.abs(this.playbackSpeed - sp) < 0.01 ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.itemFg(Math.abs(this.playbackSpeed - sp) < 0.01))
              .maxLines(1)
            if (Math.abs(this.playbackSpeed - sp) < 0.01) {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(15)
                .fontColor([this.themeDark ? Tokens.accent : '#18191C'])
            }
            Blank()
          }
          .width('100%')
          .height(45)
          .padding({ left: 18, right: 16 })
          .alignItems(VerticalAlign.Center)
          .backgroundColor(Math.abs(this.playbackSpeed - sp) < 0.01
            ? (this.themeDark ? '#1AFFFFFF' : '#14000000')
            : Color.Transparent)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => {
            Haptics.tick();
            this.onSelectSpeed(sp);
            this.onDismiss();
          })
        }
        .width('100%')
      }, (sp: number) => 'fsp_sp_' + sp + '_' + (Math.abs(this.playbackSpeed - sp) < 0.01 ? '1' : '0'))
    }
    .width('100%')
    .padding({ top: 4, bottom: 4 })
  }

  @Builder
  qualityRows() {
    Column() {
      if (this.isLive) {
        ForEach(this.liveOptions, (opt: LiveQualityOption, idx: number) => {
          Column() {
            if (idx > 0) {
              Row()
                .width('100%')
                .height(0.5)
                .backgroundColor(this.dividerColor())
                .margin({ left: 16, right: 16 })
            }
            Row({ space: 6 }) {
              Text(opt.desc !== '' ? opt.desc : liveQualityLabelOf(opt.qn))
                .fontSize(15)
                .fontWeight(this.currentLiveQn === opt.qn ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.itemFg(this.currentLiveQn === opt.qn))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .flexShrink(1)
              if (this.currentLiveQn === opt.qn) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(15)
                  .fontColor([this.themeDark ? Tokens.accent : '#18191C'])
                  .flexShrink(0)
              }
              Blank()
            }
            .width('100%')
            .height(46)
            .padding({ left: 18, right: 16 })
            .alignItems(VerticalAlign.Center)
            .backgroundColor(this.currentLiveQn === opt.qn
              ? (this.themeDark ? '#1AFFFFFF' : '#14000000')
              : Color.Transparent)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              Haptics.tick();
              this.onSelectLiveQn(opt.qn);
              this.onDismiss();
            })
          }
          .width('100%')
        }, (opt: LiveQualityOption) => 'fsp_lqn_' + opt.qn + '_' + (this.currentLiveQn === opt.qn ? '1' : '0'))
      } else {
        ForEach(
          this.acceptQuality.length > 0 ? this.acceptQuality : [80, 64, 32, 16],
          (qn: number, idx: number) => {
            Column() {
              if (idx > 0) {
                Row()
                  .width('100%')
                  .height(0.5)
                  .backgroundColor(this.dividerColor())
                  .margin({ left: 16, right: 16 })
              }
              Row({ space: 6 }) {
                Text(qualityLabelOf(qn))
                  .fontSize(15)
                  .fontWeight(this.currentQuality === qn ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.itemFg(this.currentQuality === qn))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .flexShrink(1)
                if (this.currentQuality === qn) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(15)
                    .fontColor([this.themeDark ? Tokens.accent : '#18191C'])
                    .flexShrink(0)
                }
                if (isHdrQuality(qn)) {
                  Text(qn === 126 ? 'Dolby' : 'HDR')
                    .fontSize(9.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#D97706')
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor('#29F59E0B')
                    .flexShrink(0)
                }
                if (qn === 126 && !SafeArea.isDisplayDolbyVisionSupported()) {
                  Text('降级')
                    .fontSize(9.5)
                    .fontColor(this.itemSubFg())
                    .padding({ left: 4, right: 4, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.themeDark ? '#1FFFFFFF' : '#14000000')
                    .flexShrink(0)
                } else if (qn === 125 && !SafeArea.isDisplayHdrSupported()) {
                  Text('SDR')
                    .fontSize(9.5)
                    .fontColor(this.itemSubFg())
                    .padding({ left: 4, right: 4, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.themeDark ? '#1FFFFFFF' : '#14000000')
                    .flexShrink(0)
                }
                if (qn >= 112 && this.hasDashVideos && !this.hasTrackForQnFn(qn)) {
                  Text('大会员')
                    .fontSize(9.5)
                    .fontColor(Tokens.accent)
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accentSoft)
                    .flexShrink(0)
                }
                Blank()
              }
              .width('100%')
              .height(46)
              .padding({ left: 18, right: 14 })
              .alignItems(VerticalAlign.Center)
              .backgroundColor(this.currentQuality === qn
                ? (this.themeDark ? '#1AFFFFFF' : '#14000000')
                : Color.Transparent)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => {
                Haptics.tick();
                this.onSelectVodQn(qn);
                this.onDismiss();
              })
            }
            .width('100%')
          },
          (qn: number) => 'fsp_qn_' + qn + '_' + (this.currentQuality === qn ? '1' : '0')
        )
      }
    }
    .width('100%')
    .padding({ top: 4, bottom: 4 })
  }

  @Builder
  subtitleRows() {
    Column() {
      if (this.subtitleTracks.length === 0) {
        Row({ space: 6 }) {
          Text('当前视频暂无外挂字幕')
            .fontSize(13.5)
            .fontColor(this.itemSubFg())
            .maxLines(1)
        }
        .width('100%')
        .height(46)
        .padding({ left: 18, right: 16 })
        .alignItems(VerticalAlign.Center)

        Row()
          .width('100%')
          .height(0.5)
          .backgroundColor(this.dividerColor())
          .margin({ left: 16, right: 16 })

        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.gearshape'))
            .fontSize(14)
            .fontColor([Tokens.accent])
          Text('弹幕与字幕设置')
            .fontSize(14.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
          Blank()
        }
        .width('100%')
        .height(45)
        .padding({ left: 18, right: 16 })
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => {
          Haptics.tap();
          this.onDismiss();
          this.onOpenSubtitleSettings();
        })
      } else {
        Row({ space: 6 }) {
          Text('关闭字幕')
            .fontSize(15)
            .fontWeight(!this.subtitleOn ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.itemFg(!this.subtitleOn))
          if (!this.subtitleOn) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(15)
              .fontColor([this.themeDark ? Tokens.accent : '#18191C'])
          }
          Blank()
        }
        .width('100%')
        .height(45)
        .padding({ left: 18, right: 16 })
        .alignItems(VerticalAlign.Center)
        .backgroundColor(!this.subtitleOn
          ? (this.themeDark ? '#1AFFFFFF' : '#14000000')
          : Color.Transparent)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => {
          Haptics.tick();
          this.onSelectSubtitleTrack(-1);
          this.onDismiss();
        })

        ForEach(this.subtitleTracks, (tr: SubtitleTrackMeta, idx: number) => {
          Column() {
            Row()
              .width('100%')
              .height(0.5)
              .backgroundColor(this.dividerColor())
              .margin({ left: 16, right: 16 })
            Row({ space: 6 }) {
              Text(tr.lanDoc)
                .fontSize(15)
                .fontWeight(this.subtitleOn && this.activeSubIdx === idx ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.itemFg(this.subtitleOn && this.activeSubIdx === idx))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .flexShrink(1)
              if (this.subtitleOn && this.activeSubIdx === idx) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(15)
                  .fontColor([this.themeDark ? Tokens.accent : '#18191C'])
                  .flexShrink(0)
              }
              Blank()
            }
            .width('100%')
            .height(45)
            .padding({ left: 18, right: 16 })
            .alignItems(VerticalAlign.Center)
            .backgroundColor(this.subtitleOn && this.activeSubIdx === idx
              ? (this.themeDark ? '#1AFFFFFF' : '#14000000')
              : Color.Transparent)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              Haptics.tick();
              this.onSelectSubtitleTrack(idx);
              this.onDismiss();
            })
          }
          .width('100%')
        }, (tr: SubtitleTrackMeta, idx: number) => 'fsp_sub1_' + tr.id + '_' + idx + '_' + (this.subtitleOn && this.activeSubIdx === idx ? '1' : '0'))

        if (this.subtitleTracks.length > 1 && this.subtitleOn) {
          Row() {
            Text('双语副字幕')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.itemSubFg())
          }
          .width('100%')
          .padding({ left: 18, right: 16, top: 8, bottom: 4 })

          Row({ space: 6 }) {
            Text('关闭副字幕')
              .fontSize(14)
              .fontWeight(this.secondarySubIdx < 0 ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.itemFg(this.secondarySubIdx < 0))
            if (this.secondarySubIdx < 0) {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(14)
                .fontColor([this.themeDark ? Tokens.accent : '#18191C'])
            }
            Blank()
          }
          .width('100%')
          .height(42)
          .padding({ left: 18, right: 16 })
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            Haptics.tick();
            this.onSelectSecondarySubtitleTrack(-1);
            this.onDismiss();
          })

          ForEach(this.subtitleTracks, (tr: SubtitleTrackMeta, idx: number) => {
            if (idx !== this.activeSubIdx) {
              Column() {
                Row()
                  .width('100%')
                  .height(0.5)
                  .backgroundColor(this.dividerColor())
                  .margin({ left: 16, right: 16 })
                Row({ space: 6 }) {
                  Text(tr.lanDoc)
                    .fontSize(14)
                    .fontWeight(this.secondarySubIdx === idx ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.itemFg(this.secondarySubIdx === idx))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .flexShrink(1)
                  if (this.secondarySubIdx === idx) {
                    SymbolGlyph($r('sys.symbol.checkmark'))
                      .fontSize(14)
                      .fontColor([this.themeDark ? Tokens.accent : '#18191C'])
                      .flexShrink(0)
                  }
                  Blank()
                }
                .width('100%')
                .height(42)
                .padding({ left: 18, right: 16 })
                .alignItems(VerticalAlign.Center)
                .onClick(() => {
                  Haptics.tick();
                  this.onSelectSecondarySubtitleTrack(idx);
                  this.onDismiss();
                })
              }
              .width('100%')
            }
          }, (tr: SubtitleTrackMeta, idx: number) => 'fsp_sub2_' + tr.id + '_' + idx + '_' + this.activeSubIdx + '_' + (this.secondarySubIdx === idx ? '1' : '0'))
        }
      }
    }
    .width('100%')
    .padding({ top: 4, bottom: 4 })
  }

  build() {
    Stack({ alignContent: Alignment.BottomStart }) {
      // 点击空白区域即刻收起面板
      Row()
        .width('100%')
        .height('100%')
        .backgroundColor(Color.Transparent)
        .onClick(() => {
          this.onDismiss();
        })

      Scroll() {
        Column() {
          if (this.panelKind === 'speed') {
            this.speedRows()
          } else if (this.panelKind === 'quality') {
            this.qualityRows()
          } else if (this.panelKind === 'subtitle') {
            this.subtitleRows()
          }
        }
        .width('100%')
      }
      .width(this.panelWidth())
      .constraintSize({ maxHeight: this.panelMaxHeight() })
      .scrollBar(BarState.Auto)
      .edgeEffect(EdgeEffect.Spring)
      .borderRadius(22)
      .clip(true)
      .backgroundColor(this.panelBgColor())
      .backgroundEffect(this.panelBlurEffect())
      .border(this.panelBorder())
      .shadow(this.panelShadow())
      .margin({
        left: this.resolvedLeftX(),
        bottom: Math.max(54, this.bottomOffset)
      })
      .transition(
        TransitionEffect.OPACITY
          .combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }))
          .combine(TransitionEffect.translate({ y: 10 }))
          .animation({ curve: Motion.springSnappy })
      )
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Default)
  }
}
