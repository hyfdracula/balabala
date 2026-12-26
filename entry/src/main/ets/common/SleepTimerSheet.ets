/**
 * 全站统一「定时停止播放」半模态面板、独立 bindSheet 宿主与顶栏倒计时徽标：
 * - 单层 Column 交由 bindSheet 内置 SheetScroll 垂直滚动，兼容浅深色主题与直板/折叠/平板各屏幕形态；
 * - 直接订阅全局 SleepTimerManager 状态，提供实时倒计时、+10 分钟续时、一键关闭、预设档位与 1~1440 分钟自定义时长；
 * - 独立封装 SleepTimerSheetHost，确保 PlayerPage / StoryPage / LivePlayerPage 零新增 @Builder 膨胀。
 */

import { Haptics } from './Haptics';
import { GLASS_STRENGTH_DEFAULT, Mat, PLAYER_GLASS_TIER_DEFAULT, PlayerGlassTier } from './Mat';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { Toast } from './Toast';
import { ThemePalette, Tokens } from './Tokens';
import { SleepTimerManager } from '../core/player/SleepTimerManager';
import {
  SLEEP_TIMER_AFTER_CURRENT,
  SLEEP_TIMER_EXTEND_MINUTES,
  SLEEP_TIMER_OFF,
  adjustSleepDraftMinutes,
  formatSleepBadgeText,
  formatSleepCountdown,
  formatSleepStatusSummary,
  isCustomSleepMinutes,
  parseSleepCustomMinutes,
  resolveSleepPresets,
  sleepPresetLabel
} from '../core/player/SleepTimerRules';

/** 定时停止半模态主体（可直接嵌入播放页、Story、直播、听音乐页与播放设置） */
@Component
export struct SleepTimerSheetView {
  @Prop isLive: boolean = false;
  @Prop isAudioContext: boolean = false;
  @Prop bottomInset: number = 20;
  @Prop showHeader: boolean = true;
  @Prop embedded: boolean = false;
  @Prop idPrefix: string = 'sleep_sheet';

  onDismiss: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.SLEEP_TIMER_MODE) sleepModeMin: number = 0;
  @StorageLink(StorageKeys.SLEEP_TIMER_REMAIN_SEC) sleepRemainSec: number = 0;

  @State private customInput: string = '45';

  aboutToAppear(): void {
    SleepTimerManager.shared().reconcileNow();
    if (isCustomSleepMinutes(this.sleepModeMin, this.isLive)) {
      this.customInput = String(this.sleepModeMin);
    }
  }

  private presets(): number[] {
    return resolveSleepPresets(this.isLive);
  }

  private isCountdownRunning(): boolean {
    return this.sleepModeMin > 0 && this.sleepRemainSec > 0;
  }

  private isAfterCurrentActive(): boolean {
    return this.sleepModeMin === SLEEP_TIMER_AFTER_CURRENT;
  }

  private applyCustom(): void {
    const mins: number = parseSleepCustomMinutes(this.customInput);
    if (mins < 0) {
      Toast.info('请输入 1 ~ 1440 分钟的整数');
      return;
    }
    SleepTimerManager.shared().setTimer(mins, this.isLive, this.isAudioContext, false);
    this.customInput = String(mins);
  }

  build() {
    Column({ space: 14 }) {
      if (this.showHeader) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.timer'))
            .fontSize(20)
            .fontColor([this.sleepModeMin !== SLEEP_TIMER_OFF ? this.pal.accent : this.pal.fg])
          Text('定时停止播放')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
          Blank()
          if (this.sleepModeMin !== SLEEP_TIMER_OFF) {
            Text('关闭定时')
              .id(this.idPrefix + '_header_off_btn')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accentSoft)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                SleepTimerManager.shared().cancel(false);
              })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }

      // 1. 实时状态与一键续时卡
      Column({ space: 10 }) {
        Row({ space: 10 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph(this.sleepModeMin !== SLEEP_TIMER_OFF ? $r('sys.symbol.moon_fill') : $r('sys.symbol.timer'))
              .fontSize(20)
              .fontColor([this.sleepModeMin !== SLEEP_TIMER_OFF ? this.pal.accentInk : this.pal.accent])
          }
          .width(40)
          .height(40)
          .borderRadius(20)
          .backgroundColor(this.sleepModeMin !== SLEEP_TIMER_OFF ? this.pal.accent : this.pal.accentSoft)
          .flexShrink(0)

          Column({ space: 2 }) {
            Text(this.isCountdownRunning()
              ? formatSleepCountdown(this.sleepRemainSec)
              : (this.isAfterCurrentActive()
                ? (this.isAudioContext ? '播完当前曲目后停止' : '播完当前视频后停止')
                : '定时停止未开启'))
              .id(this.idPrefix + '_status_title')
              .fontSize(this.isCountdownRunning() ? 22 : Tokens.fsSub)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.sleepModeMin !== SLEEP_TIMER_OFF ? this.pal.accent : this.pal.fg)
              .maxLines(1)
            Text(this.isCountdownRunning()
              ? '倒计时结束后自动暂停播放（切小窗/后台不断开）'
              : (this.isAfterCurrentActive()
                ? '当前内容播放结束后自动暂停，不再自动连播'
                : '设定时长后将自动暂停视频、竖屏连刷、直播与音频'))
              .fontSize(11.5)
              .fontColor(this.pal.dim2)
              .maxLines(2)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.isCountdownRunning()) {
          Row({ space: 8 }) {
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.plus'))
                .fontSize(12)
                .fontColor([this.pal.accent])
              Text('延长 ' + String(SLEEP_TIMER_EXTEND_MINUTES) + ' 分钟')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
            }
            .id(this.idPrefix + '_extend_btn')
            .padding({ left: 12, right: 12, top: 6.5, bottom: 6.5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accentSoft)
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              SleepTimerManager.shared().extendByMinutes(SLEEP_TIMER_EXTEND_MINUTES, false);
            })

            Text('立即关闭')
              .id(this.idPrefix + '_cancel_btn')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
              .padding({ left: 12, right: 12, top: 6.5, bottom: 6.5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface)
              .border({ width: 0.5, color: this.pal.lineSoft })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                SleepTimerManager.shared().cancel(false);
              })
          }
          .width('100%')
        }
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 12, bottom: 12 })
      .borderRadius(Tokens.rCard)
      .backgroundColor(this.pal.surface2)
      .border({ width: 0.5, color: this.sleepModeMin !== SLEEP_TIMER_OFF ? this.pal.accentSoft : this.pal.lineSoft })

      // 2. 快捷时长预设
      Column({ space: 8 }) {
        Row() {
          Text('选择定时时长')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.fg)
          Blank()
          Text(formatSleepStatusSummary(this.sleepModeMin, this.sleepRemainSec, this.isAudioContext))
            .fontSize(11)
            .fontColor(this.sleepModeMin !== SLEEP_TIMER_OFF ? this.pal.accent : this.pal.dim)
        }
        .width('100%')

        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.presets(), (sm: number) => {
            Text(sleepPresetLabel(sm, this.isAudioContext))
              .id(this.idPrefix + '_preset_' + String(sm))
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.sleepModeMin === sm ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.sleepModeMin === sm ? this.pal.accentInk : this.pal.fg)
              .padding({ left: 13, right: 13, top: 8, bottom: 8 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.sleepModeMin === sm ? this.pal.accent : this.pal.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                SleepTimerManager.shared().setTimer(sm, this.isLive, this.isAudioContext, false);
              })
          }, (sm: number) => 'slp_pre_' + String(sm))
        }
        .width('100%')
      }
      .width('100%')

      // 3. 自定义时长（1~1440 分钟）
      Column({ space: 8 }) {
        Row() {
          Text('自定义时长（分钟）')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.fg)
          Blank()
          Text(isCustomSleepMinutes(this.sleepModeMin, this.isLive)
            ? ('当前自定义 · ' + String(this.sleepModeMin) + ' 分钟')
            : '支持 1 ~ 1440 分钟')
            .fontSize(11)
            .fontColor(isCustomSleepMinutes(this.sleepModeMin, this.isLive) ? this.pal.accent : this.pal.dim2)
        }
        .width('100%')

        Row({ space: 8 }) {
          Text('-15')
            .id(this.idPrefix + '_custom_minus')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.fg)
            .padding({ left: 11, right: 11, top: 9, bottom: 9 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.pal.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.customInput = String(adjustSleepDraftMinutes(this.customInput, -15, 45));
              Haptics.tick();
            })

          TextInput({ text: this.customInput, placeholder: '1~1440 分钟' })
            .id(this.idPrefix + '_custom_input')
            .type(InputType.Number)
            .maxLength(4)
            .enterKeyType(EnterKeyType.Done)
            .layoutWeight(1)
            .height(38)
            .fontSize(Tokens.fsBody)
            .fontColor(this.pal.fg)
            .placeholderColor(this.pal.dim2)
            .backgroundColor(this.pal.surface2)
            .borderRadius(Tokens.rMd)
            .padding({ left: 12, right: 12 })
            .onChange((v: string) => {
              this.customInput = v.replace(/[^\d]/g, '');
            })
            .onSubmit(() => {
              this.applyCustom();
            })

          Text('+15')
            .id(this.idPrefix + '_custom_plus')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.fg)
            .padding({ left: 11, right: 11, top: 9, bottom: 9 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.pal.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.customInput = String(adjustSleepDraftMinutes(this.customInput, 15, 45));
              Haptics.tick();
            })

          Text('设定')
            .id(this.idPrefix + '_custom_apply')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accentInk)
            .padding({ left: 15, right: 15, top: 9, bottom: 9 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accent)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.applyCustom();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')

      Text('全站统一生效：支持前台播放、后台听视频、应用内小窗、竖屏连刷、直播、听音乐与电视投屏；按系统时间实时校准，息屏后台不漂移。')
        .fontSize(11)
        .lineHeight(16)
        .fontColor(this.pal.dim2)
        .width('100%')
    }
    .id(this.idPrefix + '_root')
    .width('100%')
    .height('auto')
    .padding(this.embedded
      ? { left: 0, right: 0, top: 0, bottom: 0 }
      : { left: 18, right: 18, top: this.showHeader ? 16 : 6, bottom: Math.max(24, this.bottomInset + 14) })
  }
}

/** 独立 0x0 定时停止半模态宿主（供 PlayerPage / StoryPage / LivePlayerPage 零膨胀挂载） */
@Component
export struct SleepTimerSheetHost {
  @Link open: boolean;
  @Prop isLive: boolean = false;
  @Prop isAudioContext: boolean = false;
  @Prop bottomInset: number = 20;
  @Prop idPrefix: string = 'sleep_sheet';

  buildSheetOpts: () => SheetOptions = () => ({});

  @Builder
  private sheetBody() {
    SleepTimerSheetView({
      isLive: this.isLive,
      isAudioContext: this.isAudioContext,
      bottomInset: this.bottomInset,
      showHeader: false,
      idPrefix: this.idPrefix,
      onDismiss: () => {
        this.open = false;
      }
    })
  }

  build() {
    Row()
      .width(0)
      .height(0)
      .bindSheet($$this.open, this.sheetBody(), this.buildSheetOpts())
  }
}

/**
 * 播放页 / Story / 直播顶栏倒计时微胶囊（仅在定时开启时显示，默认零占位；点击直达定时停止抽屉）。
 */
@Component
export struct SleepTimerTopPill {
  @Prop pillId: string = 'player_top_sleep_pill';
  @Prop fontSize: number = 11.5;
  @Prop padH: number = 8;
  @Prop padV: number = 4;
  @Prop pillHeight: number = 0;
  @Prop inScope: boolean = false;
  @Prop immersiveActive: boolean = false;
  @Prop themeDark: boolean = true;
  @Prop materialQuality: string = '';
  @Prop minimalChrome: boolean = false;
  onTap: () => void = () => {};

  @StorageLink(StorageKeys.SLEEP_TIMER_MODE) sleepModeMin: number = 0;
  @StorageLink(StorageKeys.SLEEP_TIMER_REMAIN_SEC) sleepRemainSec: number = 0;
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;
  @StorageLink('accentRev') accentRev: number = 0;

  private badgeText(): string {
    return formatSleepBadgeText(this.sleepModeMin, this.sleepRemainSec, false);
  }

  build() {
    if (this.badgeText() !== '') {
      Row({ space: 3.5 }) {
        SymbolGlyph($r('sys.symbol.timer'))
          .fontSize(Math.max(10.5, this.fontSize))
          .maxFontScale(1.15)
          .fontColor([Tokens.accent])
          .symbolShadow(this.minimalChrome ? Mat.videoMinimalSymbolShadow() : Mat.videoNoShadow())
          .flexShrink(0)
        Text(this.badgeText())
          .fontSize(this.fontSize)
          .maxFontScale(1.15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.minimalChrome
            ? '#FFFFFF'
            : Mat.videoCtrlFg(this.immersiveActive, this.inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
          .textShadow(this.minimalChrome ? Mat.videoMinimalTextShadow() : Mat.videoNoShadow())
          .maxLines(1)
      }
      .id(this.pillId)
      .accessibilityText('定时停止 ' + this.badgeText() + '，点击调整')
      .height(this.pillHeight > 0 ? this.pillHeight : undefined)
      .padding({ left: this.padH, right: this.padH, top: this.pillHeight > 0 ? 0 : this.padV, bottom: this.pillHeight > 0 ? 0 : this.padV })
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.minimalChrome ? Color.Transparent : Mat.videoCtrlBg(this.immersiveActive, this.inScope, this.materialQuality, '#66000000'))
      .backgroundEffect(this.minimalChrome ? undefined : Mat.videoCtrlEffect(this.immersiveActive, this.inScope, this.materialQuality, this.glassStrength, true, this.playerGlassTier))
      .border(this.minimalChrome ? { width: 0, color: Color.Transparent } : Mat.videoCtrlBorder(this.immersiveActive, this.inScope, this.materialQuality, { width: 0.5, color: '#66FB7299' }, this.glassStrength))
      .shadow(this.minimalChrome ? undefined : Mat.videoCtrlShadow(this.immersiveActive, this.inScope, this.materialQuality))
      .systemMaterial(this.minimalChrome ? Mat.empty() : Mat.videoCtrl(this.immersiveActive, false, this.inScope, this.themeDark, this.materialQuality, this.glassStrength, this.playerGlassTier))
      .alignItems(VerticalAlign.Center)
      .flexShrink(0)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.93 })
      .onClick(() => {
        Haptics.tap();
        this.onTap();
      })
    }
  }
}
