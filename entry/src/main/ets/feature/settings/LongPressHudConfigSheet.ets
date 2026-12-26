import { Haptics } from '../../common/Haptics';
import { ANIM_SPEED_BALANCED, Motion } from '../../common/Motion';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { LONG_SLIDE_SPEEDS } from '../player/PlayerModels';
import {
  LONG_PRESS_HUD_AUTO_HIDE_ALWAYS,
  LONG_PRESS_HUD_AUTO_HIDE_MODES,
  LONG_PRESS_HUD_AUTO_HIDE_MS_DEFAULT,
  LONG_PRESS_HUD_AUTO_HIDE_MS_OPTIONS,
  LONG_PRESS_HUD_AUTO_HIDE_NON_FS,
  LONG_PRESS_HUD_AUTO_HIDE_OFF,
  LONG_PRESS_HUD_SCALE_DEFAULT,
  LONG_PRESS_HUD_SCALE_MAX,
  LONG_PRESS_HUD_SCALE_MIN,
  LONG_PRESS_HUD_SCALE_QUICK_STEPS,
  LongPressHudAutoHideMode,
  LongPressHudMetrics,
  detectLongPressHudContentPreset,
  formatLongPressHudAutoHideMs,
  isLongPressHudDefaultConfig,
  longPressHudAutoHideModeLabel,
  longPressHudScaleQuickLabel,
  normalizeLongPressHudAutoHideMode,
  normalizeLongPressHudAutoHideMs,
  normalizeLongPressHudScalePct,
  resolveLongPressHudMetrics
} from '../player/PlayerLongPressHudPolicy';
import {
  SettingsSwitch,
  settingsReactiveChipBg,
  settingsReactiveChipFg,
  settingsReactiveToken
} from './SettingsWidgets';

const PREVIEW_TEXT_SHADOW: Array<ShadowOptions> = [
  { radius: 2.5, color: '#CC000000', offsetX: 0, offsetY: 1 },
  { radius: 6, color: '#66000000', offsetX: 0, offsetY: 0 }
];

/**
 * 长按倍速浮层样式与自动隐藏配置半模态组件：
 * - 顶部内嵌 16:9 非全屏暗底视频实时预览窗，拖动缩放滑块或切换显示内容即时反映遮挡占比；
 * - 独立调节控件缩放（60%~130%）、显示内容（档位栏 / 操作提示，与手势能力解耦）与长按期间自动隐藏（常驻 / 仅非全屏 / 全部 + 延迟时长）；
 * - 采用独立 `@Component` + 细粒度深浅色与强调色订阅，规避 `@Builder` 按值拷贝不刷新坑。
 */
@Component
export struct LongPressHudConfigSheet {
  @Prop slideSpeedEnabled: boolean = true;
  @Prop slideUpLockEnabled: boolean = true;
  onChanged: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.WIN_HEIGHT_VP) winHeightVp: number = 840;
  @StorageLink(StorageKeys.PLAYBACK_REV) @Watch('onPlaybackRev') playbackRev: number = 0;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;

  @State private scalePct: number = PrefsStore.settings().longPressHudScalePct;
  @State private showSpeeds: boolean = PrefsStore.settings().longPressHudShowSpeeds;
  @State private showHint: boolean = PrefsStore.settings().longPressHudShowHint;
  @State private autoHideMode: LongPressHudAutoHideMode =
    normalizeLongPressHudAutoHideMode(PrefsStore.settings().longPressHudAutoHideMode);
  @State private autoHideMs: number = normalizeLongPressHudAutoHideMs(PrefsStore.settings().longPressHudAutoHideMs);
  @State private previewW: number = 340;

  private lastRev: number = -1;

  aboutToAppear(): void {
    this.syncFromStore();
  }

  private syncFromStore(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.scalePct = normalizeLongPressHudScalePct(cfg.longPressHudScalePct);
    this.showSpeeds = cfg.longPressHudShowSpeeds;
    this.showHint = cfg.longPressHudShowHint;
    this.autoHideMode = normalizeLongPressHudAutoHideMode(cfg.longPressHudAutoHideMode);
    this.autoHideMs = normalizeLongPressHudAutoHideMs(cfg.longPressHudAutoHideMs);
    this.lastRev = this.playbackRev;
  }

  private onPlaybackRev(): void {
    if (this.playbackRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
  }

  private persist(mutator: (c: AppSettings) => void): void {
    const next: AppSettings = PrefsStore.settings();
    mutator(next);
    PrefsStore.saveSettings(next);
    this.lastRev = AppStorage.get<number>(StorageKeys.PLAYBACK_REV) ?? this.playbackRev;
    this.syncFromStore();
    this.onChanged();
  }

  private isDefaultNow(): boolean {
    return isLongPressHudDefaultConfig(
      this.scalePct,
      this.showSpeeds,
      this.showHint,
      this.autoHideMode,
      this.autoHideMs
    );
  }

  private previewMetrics(): LongPressHudMetrics {
    const effSpeeds: boolean = this.slideSpeedEnabled && this.showSpeeds;
    const effHint: boolean = this.slideUpLockEnabled && this.showHint;
    return resolveLongPressHudMetrics(this.scalePct, effSpeeds, effHint, this.previewW, false);
  }

  private fgColor(): string {
    return settingsReactiveToken(Tokens.fg, this.themeDark, this.pureBlackDark, this.accentRev);
  }

  private dimColor(): string {
    return settingsReactiveToken(Tokens.dim, this.themeDark, this.pureBlackDark, this.accentRev);
  }

  private dim2Color(): string {
    return settingsReactiveToken(Tokens.dim2, this.themeDark, this.pureBlackDark, this.accentRev);
  }

  private surface2Color(): string {
    return settingsReactiveToken(Tokens.surface2, this.themeDark, this.pureBlackDark, this.accentRev);
  }

  private accentColor(): string {
    return settingsReactiveToken(Tokens.accent, this.themeDark, this.pureBlackDark, this.accentRev);
  }

  private accentSoftColor(): string {
    return settingsReactiveToken(Tokens.accentSoft, this.themeDark, this.pureBlackDark, this.accentRev);
  }

  private chipBg(selected: boolean): string {
    return settingsReactiveChipBg(selected, this.themeDark, this.pureBlackDark, this.accentRev);
  }

  private chipFg(selected: boolean): string {
    return settingsReactiveChipFg(selected, this.themeDark, this.pureBlackDark, this.accentRev, false);
  }

  private previewAutoHideBadge(): string {
    if (this.autoHideMode === LONG_PRESS_HUD_AUTO_HIDE_NON_FS) {
      return '非全屏 ' + formatLongPressHudAutoHideMs(this.autoHideMs) + ' 后自动隐藏';
    }
    if (this.autoHideMode === LONG_PRESS_HUD_AUTO_HIDE_ALWAYS) {
      return '全场景 ' + formatLongPressHudAutoHideMs(this.autoHideMs) + ' 后自动隐藏';
    }
    return '长按期间常驻显示';
  }

  build() {
    Column({ space: 12 }) {
      // 标题栏 + 一键恢复默认
      Row({ space: 8 }) {
        Text('长按倍速浮层样式与自动隐藏')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.fgColor())
          .layoutWeight(1)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (!this.isDefaultNow()) {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.arrow_counterclockwise'))
              .fontSize(12)
              .fontColor([this.accentColor()])
            Text('恢复默认')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.accentColor())
          }
          .id('lp_hud_reset_btn')
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.accentSoftColor())
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.soft();
            this.persist((c: AppSettings) => {
              c.longPressHudScalePct = LONG_PRESS_HUD_SCALE_DEFAULT;
              c.longPressHudShowSpeeds = true;
              c.longPressHudShowHint = true;
              c.longPressHudAutoHideMode = LONG_PRESS_HUD_AUTO_HIDE_OFF;
              c.longPressHudAutoHideMs = LONG_PRESS_HUD_AUTO_HIDE_MS_DEFAULT;
            });
            Toast.ok('已恢复长按倍速浮层默认样式');
          })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Column({ space: 14 }) {
          // 实时 16:9 非全屏暗底视频效果预览
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            Stack({ alignContent: Alignment.Top }) {
              Column()
                .width('100%')
                .height('100%')
                .linearGradient({
                  angle: 135,
                  colors: [['#1E293B', 0.0], ['#0F172A', 0.52], ['#1B1726', 1.0]]
                })

              Row()
                .width('42%')
                .height('46%')
                .borderRadius(Tokens.rMd)
                .border({ width: 0.8, color: '#26FFFFFF' })
                .backgroundColor('#12FFFFFF')
                .position({ x: '29%', y: '34%' })
                .hitTestBehavior(HitTestMode.None)

              Column({ space: this.previewMetrics().columnSpace }) {
                Row({ space: this.previewMetrics().mainRowSpace }) {
                  SymbolGlyph($r('sys.symbol.forward_end_fill'))
                    .fontSize(this.previewMetrics().mainIconSize)
                    .fontColor(['#FFFFFF'])
                  Text('3x')
                    .fontSize(this.previewMetrics().mainFontSize)
                    .maxLines(1)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFF')
                    .textShadow(PREVIEW_TEXT_SHADOW)
                }
                if (this.previewMetrics().showSpeeds) {
                  Row({ space: this.previewMetrics().speedRowSpace }) {
                    ForEach(LONG_SLIDE_SPEEDS, (sp: number) => {
                      Text(sp + 'x')
                        .fontSize(this.previewMetrics().speedFontSize)
                        .maxLines(1)
                        .fontWeight(sp === 3.0 ? FontWeight.Bold : FontWeight.Normal)
                        .fontColor(sp === 3.0 ? Tokens.accent : '#CCFFFFFF')
                    }, (sp: number) => 'lpprev_' + sp)
                  }
                }
                if (this.previewMetrics().showHint) {
                  Row({ space: this.previewMetrics().hintRowSpace }) {
                    SymbolGlyph($r('sys.symbol.chevron_up'))
                      .fontSize(this.previewMetrics().hintIconSize)
                      .fontColor(['#CCFFFFFF'])
                    Text(this.slideSpeedEnabled ? '左右调速 · 上滑锁定' : '上滑锁定')
                      .fontSize(this.previewMetrics().hintFontSize)
                      .maxLines(1)
                      .fontColor('#CCFFFFFF')
                  }
                }
              }
              .id('lp_hud_preview_card')
              .padding({
                left: this.previewMetrics().padH,
                right: this.previewMetrics().padH,
                top: this.previewMetrics().padV,
                bottom: this.previewMetrics().padV
              })
              .margin({ top: 10 })
              .borderRadius(this.previewMetrics().borderRadius)
              .backgroundColor('#B8000000')
              .border({ width: 0.5, color: '#38FFFFFF' })
              .alignItems(HorizontalAlign.Center)
              .animation(Motion.flagshipSnappy(0, this.animationSpeed))

              Column({ space: 6 }) {
                Row() {
                  Text('非全屏画面比例示意（16:9）')
                    .fontSize(10)
                    .fontColor('#99FFFFFF')
                  Blank()
                  Text(this.previewAutoHideBadge())
                    .fontSize(10)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.autoHideMode !== LONG_PRESS_HUD_AUTO_HIDE_OFF ? Tokens.accent : '#B3FFFFFF')
                }
                .width('100%')
                .padding({ left: 10, right: 10 })

                Stack({ alignContent: Alignment.Start }) {
                  Row()
                    .width('100%')
                    .height(2)
                    .backgroundColor('#33FFFFFF')
                  Row()
                    .width('56%')
                    .height(2)
                    .backgroundColor(Tokens.accent)
                }
                .width('100%')
                .height(2)
              }
              .width('100%')
              .position({ x: 0, y: '100%' })
              .translate({ y: -24 })
            }
            .id('lp_hud_preview_canvas')
            .width('100%')
            .aspectRatio(16 / 9)
            .constraintSize({ maxHeight: 196 })
            .borderRadius(Tokens.rCard)
            .clip(true)
            .border({ width: 0.5, color: '#2EFFFFFF' })
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => {
              const w: number = Number(n.width);
              if (Number.isFinite(w) && w >= 180) {
                this.previewW = w;
              }
            })
          }

          // 1. 控件大小缩放
          Column({ space: 8 }) {
            Row() {
              Text('控件大小')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.fgColor())
              Blank()
              Text(this.scalePct + '%')
                .fontSize(12)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.scalePct === LONG_PRESS_HUD_SCALE_DEFAULT ? this.dimColor() : this.accentColor())
            }
            .width('100%')

            Slider({
              value: this.scalePct,
              min: LONG_PRESS_HUD_SCALE_MIN,
              max: LONG_PRESS_HUD_SCALE_MAX,
              step: 5
            })
              .id('lp_hud_scale_slider')
              .selectedColor(this.accentColor())
              .onChange((v: number) => {
                const nextPct: number = normalizeLongPressHudScalePct(v);
                if (nextPct !== this.scalePct) {
                  this.persist((c: AppSettings) => {
                    c.longPressHudScalePct = nextPct;
                  });
                }
              })

            Row({ space: 6 }) {
              ForEach(LONG_PRESS_HUD_SCALE_QUICK_STEPS, (pct: number) => {
                Text(longPressHudScaleQuickLabel(pct))
                  .id('lp_hud_scale_chip_' + pct)
                  .fontSize(11)
                  .fontWeight(this.scalePct === pct ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.chipFg(this.scalePct === pct))
                  .textAlign(TextAlign.Center)
                  .maxLines(1)
                  .layoutWeight(1)
                  .padding({ top: 6.5, bottom: 6.5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.chipBg(this.scalePct === pct))
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    Haptics.tick();
                    this.persist((c: AppSettings) => {
                      c.longPressHudScalePct = pct;
                    });
                  })
              }, (pct: number) => 'lphsc_' + pct)
            }
            .width('100%')
          }
          .width('100%')
          .padding(12)
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.surface2Color())

          // 2. 控件内显示内容
          Column({ space: 10 }) {
            Row() {
              Text('控件内显示内容')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.fgColor())
              Blank()
              Text('仅精简画面显示，不关闭手势')
                .fontSize(11)
                .fontColor(this.dim2Color())
            }
            .width('100%')

            Row({ space: 6 }) {
              Text('完整显示')
                .id('lp_hud_content_full')
                .fontSize(11.5)
                .fontWeight(detectLongPressHudContentPreset(this.showSpeeds, this.showHint) === 'full' ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.chipFg(detectLongPressHudContentPreset(this.showSpeeds, this.showHint) === 'full'))
                .textAlign(TextAlign.Center)
                .maxLines(1)
                .layoutWeight(1)
                .padding({ top: 7, bottom: 7 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.chipBg(detectLongPressHudContentPreset(this.showSpeeds, this.showHint) === 'full'))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  Haptics.tick();
                  this.persist((c: AppSettings) => {
                    c.longPressHudShowSpeeds = true;
                    c.longPressHudShowHint = true;
                  });
                })

              Text('倍速+档位')
                .id('lp_hud_content_speeds')
                .fontSize(11.5)
                .fontWeight(detectLongPressHudContentPreset(this.showSpeeds, this.showHint) === 'speeds_only' ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.chipFg(detectLongPressHudContentPreset(this.showSpeeds, this.showHint) === 'speeds_only'))
                .textAlign(TextAlign.Center)
                .maxLines(1)
                .layoutWeight(1)
                .padding({ top: 7, bottom: 7 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.chipBg(detectLongPressHudContentPreset(this.showSpeeds, this.showHint) === 'speeds_only'))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  Haptics.tick();
                  this.persist((c: AppSettings) => {
                    c.longPressHudShowSpeeds = true;
                    c.longPressHudShowHint = false;
                  });
                })

              Text('极简仅倍速')
                .id('lp_hud_content_minimal')
                .fontSize(11.5)
                .fontWeight(detectLongPressHudContentPreset(this.showSpeeds, this.showHint) === 'minimal' ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.chipFg(detectLongPressHudContentPreset(this.showSpeeds, this.showHint) === 'minimal'))
                .textAlign(TextAlign.Center)
                .maxLines(1)
                .layoutWeight(1)
                .padding({ top: 7, bottom: 7 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.chipBg(detectLongPressHudContentPreset(this.showSpeeds, this.showHint) === 'minimal'))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  Haptics.tick();
                  this.persist((c: AppSettings) => {
                    c.longPressHudShowSpeeds = false;
                    c.longPressHudShowHint = false;
                  });
                })
            }
            .width('100%')

            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text('显示倍速档位栏（0.5x~3x）')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.fgColor())
                Text(this.slideSpeedEnabled
                  ? '关闭后隐藏倍速刻度行，左右滑动仍可实时切换倍速'
                  : '当前已关闭「长按左右滑动实时调速」，该行已自动隐藏')
                  .fontSize(11)
                  .fontColor(this.dim2Color())
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              SettingsSwitch({
                isOn: this.showSpeeds,
                onChanged: (v: boolean) => {
                  this.persist((c: AppSettings) => {
                    c.longPressHudShowSpeeds = v;
                  });
                }
              })
                .id('lp_hud_toggle_speeds')
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text('显示操作引导文案')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.fgColor())
                Text(this.slideUpLockEnabled
                  ? '关闭后隐藏「左右调速 · 上滑锁定」提示，触发锁定时顶行仍会即时高亮提醒'
                  : '当前已关闭「长按上滑锁定倍速」，该行已自动隐藏')
                  .fontSize(11)
                  .fontColor(this.dim2Color())
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              SettingsSwitch({
                isOn: this.showHint,
                onChanged: (v: boolean) => {
                  this.persist((c: AppSettings) => {
                    c.longPressHudShowHint = v;
                  });
                }
              })
                .id('lp_hud_toggle_hint')
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .padding(12)
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.surface2Color())

          // 3. 长按期间自动隐藏
          Column({ space: 10 }) {
            Row() {
              Text('长按期间自动隐藏')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.fgColor())
              Blank()
              Text(longPressHudAutoHideModeLabel(this.autoHideMode))
                .fontSize(11)
                .fontColor(this.autoHideMode !== LONG_PRESS_HUD_AUTO_HIDE_OFF ? this.accentColor() : this.dim2Color())
            }
            .width('100%')

            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(LONG_PRESS_HUD_AUTO_HIDE_MODES, (mode: LongPressHudAutoHideMode) => {
                Text(longPressHudAutoHideModeLabel(mode))
                  .id('lp_hud_autohide_' + mode)
                  .fontSize(11.5)
                  .fontWeight(this.autoHideMode === mode ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.chipFg(this.autoHideMode === mode))
                  .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                  .margin({ right: 8, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.chipBg(this.autoHideMode === mode))
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                  .onClick(() => {
                    Haptics.tick();
                    this.persist((c: AppSettings) => {
                      c.longPressHudAutoHideMode = mode;
                    });
                  })
              }, (mode: LongPressHudAutoHideMode) => 'lphm_' + mode)
            }
            .width('100%')

            if (this.autoHideMode !== LONG_PRESS_HUD_AUTO_HIDE_OFF) {
              Column({ space: 6 }) {
                Row() {
                  Text('隐藏前停留时长')
                    .fontSize(11.5)
                    .fontColor(this.dimColor())
                  Blank()
                  Text(formatLongPressHudAutoHideMs(this.autoHideMs))
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.accentColor())
                }
                .width('100%')

                Row({ space: 6 }) {
                  ForEach(LONG_PRESS_HUD_AUTO_HIDE_MS_OPTIONS, (ms: number) => {
                    Text(formatLongPressHudAutoHideMs(ms))
                      .id('lp_hud_autohide_ms_' + ms)
                      .fontSize(11.5)
                      .fontWeight(this.autoHideMs === ms ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(this.chipFg(this.autoHideMs === ms))
                      .textAlign(TextAlign.Center)
                      .maxLines(1)
                      .layoutWeight(1)
                      .padding({ top: 6.5, bottom: 6.5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.chipBg(this.autoHideMs === ms))
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .onClick(() => {
                        Haptics.tick();
                        this.persist((c: AppSettings) => {
                          c.longPressHudAutoHideMs = ms;
                        });
                      })
                  }, (ms: number) => 'lphms_' + ms)
                }
                .width('100%')
              }
              .width('100%')
            }

            Text('长按持续加速期间，到时自动淡出浮层避免遮挡画面；继续左右滑调速或上滑锁定时会即时重新唤醒显示，松手仍按原规则恢复或锁定倍速。')
              .fontSize(11)
              .lineHeight(16)
              .fontColor(this.dim2Color())
              .width('100%')
          }
          .width('100%')
          .padding(12)
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.surface2Color())
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: Math.min(520, Math.max(220, this.winHeightVp - 220)) })
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .id('settings_gesture_long_press_hud_sheet')
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 24 })
  }
}
