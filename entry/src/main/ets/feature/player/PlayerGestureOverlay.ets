import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { GLASS_STRENGTH_DEFAULT, Mat, PLAYER_GLASS_TIER_DEFAULT, PlayerGlassTier } from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion } from '../../common/Motion';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import { VideoShotCache, VideoShotPreviewCanvas } from '../../core/player/VideoShotPreview';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  playerFormatLongPressHudHint,
  playerFormatZoomHudCopy,
  PlayerGestureHudModel,
  playerComputeZoomHudMetrics,
  playerIsSwipeUnlockActive,
  ZoomHudCopy,
  ZoomHudMetrics
} from './PlayerGestureEngine';
import {
  LongPressHudMetrics,
  resolveLongPressHudMetrics,
  shouldBypassLongPressHudBlurForPerf
} from './PlayerLongPressHudPolicy';
import { LONG_SLIDE_SPEEDS, VIDEO_SCALE_SNAP_EPS } from './PlayerModels';

const HUD_TEXT_SHADOW: Array<ShadowOptions> = [
  { radius: 2.5, color: '#CC000000', offsetX: 0, offsetY: 1 },
  { radius: 6, color: '#66000000', offsetX: 0, offsetY: 0 }
];

/**
 * 独立顶部长按倍速 & 上滑锁定胶囊浮层组件：
 * - 通过 `@ObjectLink hud` 仅监听手势 HUD 状态变化，长按调速/上滑拖动时不再触发 2.3 万行 `PlayerPage` 整树重排；
 * - 统一暗底视频光学作用域 `WithTheme(DARK)`，保证浅色与深色模式下文字图标零色偏。
 */
@Component
export struct PlayerSpeedHudOverlay {
  @ObjectLink hud: PlayerGestureHudModel;
  @Prop playbackSpeed: number = 1.0;
  @Prop speedBeforeBoost: number = 1.0;
  @Prop stageW: number = 360;
  @Prop topPadLongPress: number = 16;
  @Prop topPadLockedPill: number = 16;
  @Prop topPadKeyboardBoost: number = 16;
  @Prop useNativeGlass: boolean = false;
  @Prop immersiveActive: boolean = false;
  @Prop themeDark: boolean = true;
  @Prop materialQuality: string = '';
  @Prop glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @Prop settingsRev: number = 0;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;
  onRestoreLockedSpeed: () => void = () => {};
  onLockKeyboardSpeed: () => void = () => {};
  private cachedLpMetricsKey: string = '';
  private cachedLpMetrics: LongPressHudMetrics | null = null;

  private isLongPressBlurBypassed(): boolean {
    return shouldBypassLongPressHudBlurForPerf(this.hud.longPressBoosting, this.playbackSpeed);
  }

  private longPressImmersiveNow(): boolean {
    return this.immersiveActive && !this.isLongPressBlurBypassed();
  }

  private useNativeLongPressGlassNow(): boolean {
    return this.useNativeGlass && !this.isLongPressBlurBypassed();
  }

  private speedLockUnlockModeNow(): string {
    const mode: string = this.settingsRev >= 0 ? PrefsStore.settings().speedLockUnlockMode : 'long_press';
    return (mode === 'slide_up' || mode === 'slide_down') ? mode : 'long_press';
  }

  private isSlideSpeedEnabled(): boolean {
    return this.settingsRev >= 0 ? PrefsStore.settings().longPressSlideSpeed : true;
  }

  private isSlideUpLockEnabled(): boolean {
    return this.settingsRev >= 0 ? PrefsStore.settings().longPressSlideUpLock : true;
  }

  private isSwipeUnlockActiveInLongPress(): boolean {
    return playerIsSwipeUnlockActive(
      this.hud.longPressEnteredFromLocked,
      this.isSlideUpLockEnabled(),
      this.speedLockUnlockModeNow()
    );
  }

  private isLockedPillVisibleNow(): boolean {
    const autoHide: boolean = this.settingsRev >= 0 ? PrefsStore.settings().speedLockPillAutoHide : false;
    const hintMode: string = this.settingsRev >= 0 ? PrefsStore.settings().speedLockHintMode : '';
    return this.hud.isSpeedLockedPillShowing(autoHide, hintMode);
  }

  private longPressHudMetricsNow(): LongPressHudMetrics {
    const cfg: AppSettings = this.settingsRev >= 0 ? PrefsStore.settings() : PrefsStore.settings();
    const showSpeeds: boolean = this.isSlideSpeedEnabled() && cfg.longPressHudShowSpeeds;
    const showHint: boolean = this.isSlideUpLockEnabled() && cfg.longPressHudShowHint;
    const key: string = String(cfg.longPressHudScalePct) + '|' + (showSpeeds ? '1' : '0') + '|' +
      (showHint ? '1' : '0') + '|' + String(Math.round(this.stageW));
    if (this.cachedLpMetrics !== null && this.cachedLpMetricsKey === key) {
      return this.cachedLpMetrics;
    }
    const computed: LongPressHudMetrics = resolveLongPressHudMetrics(
      cfg.longPressHudScalePct,
      showSpeeds,
      showHint,
      this.stageW,
      false
    );
    this.cachedLpMetricsKey = key;
    this.cachedLpMetrics = computed;
    return computed;
  }

  @Builder
  private longPressSpeedInner(inScope: boolean) {
    Column({ space: this.longPressHudMetricsNow().columnSpace }) {
      Row({ space: this.longPressHudMetricsNow().mainRowSpace }) {
        SymbolGlyph(this.isSwipeUnlockActiveInLongPress()
          ? (this.hud.longPressUnlockArmed ? $r('sys.symbol.lock_open') : $r('sys.symbol.lock_fill'))
          : $r('sys.symbol.forward_end_fill'))
          .fontSize(this.longPressHudMetricsNow().mainIconSize)
          .maxFontScale(1.15)
          .fontColor([this.hud.longPressUnlockArmed || this.hud.longPressLockArmed
            ? Tokens.accent
            : Mat.videoCtrlIcon(this.longPressImmersiveNow(), inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true)])
        Text(this.isSwipeUnlockActiveInLongPress()
          ? (this.hud.longPressUnlockArmed
            ? ('松手恢复 ' + this.speedBeforeBoost + 'x')
            : ('已锁定 ' + this.playbackSpeed + 'x'))
          : (this.hud.longPressLockArmed
            ? ('松手锁定 ' + this.playbackSpeed + 'x')
            : (this.playbackSpeed + 'x')))
          .fontSize(this.longPressHudMetricsNow().mainFontSize)
          .maxFontScale(1.15)
          .maxLines(1)
          .fontWeight(FontWeight.Medium)
          .fontColor(Mat.videoCtrlFg(this.longPressImmersiveNow(), inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
          .textShadow(HUD_TEXT_SHADOW)
      }
      if (this.longPressHudMetricsNow().showSpeeds) {
        Row({ space: this.longPressHudMetricsNow().speedRowSpace }) {
          ForEach(LONG_SLIDE_SPEEDS, (sp: number) => {
            Text(sp + 'x')
              .fontSize(this.longPressHudMetricsNow().speedFontSize)
              .maxFontScale(1.15)
              .maxLines(1)
              .fontWeight(this.playbackSpeed === sp ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.playbackSpeed === sp
                ? Tokens.accent
                : Mat.videoCtrlSubFg(this.longPressImmersiveNow(), inScope, this.materialQuality, '#CCFFFFFF', this.glassStrength, this.playerGlassTier, true))
          }, (sp: number) => 'lps_' + sp)
        }
      }
      if (this.longPressHudMetricsNow().showHint) {
        Row({ space: this.longPressHudMetricsNow().hintRowSpace }) {
          SymbolGlyph((this.isSwipeUnlockActiveInLongPress() && this.speedLockUnlockModeNow() === 'slide_down')
            ? $r('sys.symbol.chevron_down')
            : $r('sys.symbol.chevron_up'))
            .fontSize(this.longPressHudMetricsNow().hintIconSize)
            .fontColor([(this.hud.longPressLockArmed || this.hud.longPressUnlockArmed)
              ? Tokens.accent
              : Mat.videoCtrlSubIcon(this.longPressImmersiveNow(), inScope, this.materialQuality, '#CCFFFFFF', this.glassStrength, this.playerGlassTier, true)])
          Text(playerFormatLongPressHudHint(
            this.isSwipeUnlockActiveInLongPress(),
            this.speedLockUnlockModeNow(),
            this.isSwipeUnlockActiveInLongPress() ? this.hud.longPressUnlockArmed : this.hud.longPressLockArmed,
            this.isSlideSpeedEnabled()
          ))
            .fontSize(this.longPressHudMetricsNow().hintFontSize)
            .maxLines(1)
            .fontColor((this.hud.longPressLockArmed || this.hud.longPressUnlockArmed)
              ? Tokens.accent
              : Mat.videoCtrlSubFg(this.longPressImmersiveNow(), inScope, this.materialQuality, '#CCFFFFFF', this.glassStrength, this.playerGlassTier, true))
        }
      }
    }
    .padding({
      left: this.longPressHudMetricsNow().padH,
      right: this.longPressHudMetricsNow().padH,
      top: this.longPressHudMetricsNow().padV,
      bottom: this.longPressHudMetricsNow().padV
    })
    .borderRadius(this.longPressHudMetricsNow().borderRadius)
    .backgroundColor(Mat.videoCtrlBg(
      this.longPressImmersiveNow(),
      inScope,
      this.materialQuality,
      (this.hud.longPressLockArmed || this.hud.longPressUnlockArmed) ? '#CC111827' : '#B8000000'
    ))
    .backgroundEffect(Mat.videoCtrlEffect(this.longPressImmersiveNow(), inScope, this.materialQuality, this.glassStrength, true, this.playerGlassTier))
    .border((this.hud.longPressLockArmed || this.hud.longPressUnlockArmed)
      ? { width: 1, color: Tokens.accent }
      : Mat.videoCtrlBorder(this.longPressImmersiveNow(), inScope, this.materialQuality, { width: 0.5, color: '#33FFFFFF' }, this.glassStrength))
    .shadow(Mat.videoCtrlShadow(this.longPressImmersiveNow(), inScope, this.materialQuality))
    .systemMaterial(Mat.videoCtrl(this.longPressImmersiveNow(), false, inScope, this.themeDark, this.materialQuality, this.glassStrength, this.playerGlassTier))
    .scale({
      x: (this.hud.longPressLockArmed || this.hud.longPressUnlockArmed) ? 1.03 : 1.0,
      y: (this.hud.longPressLockArmed || this.hud.longPressUnlockArmed) ? 1.03 : 1.0
    })
    .animation({ duration: Motion.scaleDuration(150, this.animationSpeed, 55), curve: Curve.EaseOut })
    .translate({ y: this.hud.longPressDragOffsetY })
    .alignItems(HorizontalAlign.Center)
    .id('player_long_press_speed_hud')
  }

  @Builder
  private longPressSpeedTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.longPressSpeedInner(true)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.None)
    }
  }

  @Builder
  private keyboardSpeedBoostInner(inScope: boolean) {
    Row({ space: 8 }) {
      Row({ space: 5 }) {
        SymbolGlyph($r('sys.symbol.forward_end_fill'))
          .fontSize(13)
          .maxFontScale(1.15)
          .fontColor([Mat.videoCtrlIcon(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true)])
        Text(this.playbackSpeed + 'x 倍速中')
          .fontSize(11.5)
          .maxFontScale(1.15)
          .maxLines(1)
          .fontWeight(FontWeight.Medium)
          .fontColor(Mat.videoCtrlFg(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
          .textShadow(HUD_TEXT_SHADOW)
      }
      Row()
        .width(0.8)
        .height(12)
        .backgroundColor('#4DFFFFFF')
      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.lock_fill'))
          .fontSize(11.5)
          .maxFontScale(1.15)
          .fontColor([Tokens.accent])
        Text(this.hud.longPressEnteredFromLocked ? '保持锁定' : '点击锁定')
          .fontSize(11.5)
          .maxFontScale(1.15)
          .maxLines(1)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.accent)
          .textShadow(HUD_TEXT_SHADOW)
      }
    }
    .padding({ left: 12, right: 12, top: 6.5, bottom: 6.5 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.videoCtrlBg(this.immersiveActive, inScope, this.materialQuality, '#B8000000'))
    .backgroundEffect(Mat.videoCtrlEffect(this.immersiveActive, inScope, this.materialQuality, this.glassStrength, true, this.playerGlassTier))
    .border(Mat.videoCtrlBorder(this.immersiveActive, inScope, this.materialQuality, { width: 0.5, color: '#33FFFFFF' }, this.glassStrength))
    .shadow(Mat.videoCtrlShadow(this.immersiveActive, inScope, this.materialQuality))
    .systemMaterial(Mat.videoCtrl(this.immersiveActive, true, inScope, this.themeDark, this.materialQuality, this.glassStrength, this.playerGlassTier))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
    .id('player_kbd_speed_lock_btn')
    .accessibilityText('点击锁定当前倍速')
    .onClick(() => {
      Haptics.success();
      this.onLockKeyboardSpeed();
    })
  }

  @Builder
  private keyboardSpeedBoostTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.keyboardSpeedBoostInner(true)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  @Builder
  private speedLockedPillInner(inScope: boolean) {
    Row({ space: 6 }) {
      SymbolGlyph($r('sys.symbol.lock_fill'))
        .fontSize(12)
        .fontColor([Tokens.accent])
      Text('锁定 ' + this.playbackSpeed + 'x · 恢复')
        .fontSize(11)
        .maxFontScale(1.15)
        .fontWeight(FontWeight.Medium)
        .fontColor(Mat.videoCtrlFg(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier))
        .textShadow(HUD_TEXT_SHADOW)
    }
    .padding({ left: 12, right: 12, top: 6, bottom: 6 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.videoCtrlBg(this.immersiveActive, inScope, this.materialQuality, '#B8000000'))
    .backgroundEffect(Mat.videoCtrlEffect(this.immersiveActive, inScope, this.materialQuality, this.glassStrength, false, this.playerGlassTier))
    .border(Mat.videoCtrlBorder(this.immersiveActive, inScope, this.materialQuality, { width: 0.5, color: '#33FFFFFF' }, this.glassStrength))
    .shadow(Mat.videoCtrlShadow(this.immersiveActive, inScope, this.materialQuality))
    .systemMaterial(Mat.videoCtrl(this.immersiveActive, true, inScope, this.themeDark, this.materialQuality, this.glassStrength, this.playerGlassTier))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
    .id('player_speed_locked_pill')
    .onClick(() => {
      Haptics.soft();
      this.onRestoreLockedSpeed();
    })
  }

  @Builder
  private speedLockedPillTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.speedLockedPillInner(true)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  build() {
    if (this.hud.longPressBoosting && this.hud.keyboardSpeedBoosting) {
      Column() {
        if (this.useNativeGlass) {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            Tabs({ barPosition: BarPosition.End }) {
              TabContent() {
                Column()
                  .width('100%')
                  .height('100%')
                  .backgroundColor(Color.Transparent)
                  .hitTestBehavior(HitTestMode.None)
              }
              .tabBar(this.keyboardSpeedBoostTabBar())
            }
            .vertical(false)
            .scrollable(false)
            .barOverlap(true)
            .barBackgroundColor(Color.Transparent)
            .barBackgroundBlurStyle(BlurStyle.NONE)
            .barWidth('100%')
            .barHeight('100%')
            .divider(null)
            .width(Math.min(236, Math.max(196, this.stageW - 24)))
            .height(44)
            .clip(false)
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.Transparent)
          }
        } else {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            this.keyboardSpeedBoostInner(false)
          }
        }
      }
      .width('100%')
      .padding({ top: this.topPadKeyboardBoost })
      .alignItems(HorizontalAlign.Center)
      .position({ x: 0, y: 0 })
      .transition(Motion.pillFloatTransition(this.animationSpeed))
      .hitTestBehavior(HitTestMode.Transparent)
    } else if (this.hud.longPressBoosting && this.hud.longPressHudVisible) {
      Column() {
        if (this.useNativeLongPressGlassNow()) {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            Tabs({ barPosition: BarPosition.End }) {
              TabContent() {
                Column()
                  .width('100%')
                  .height('100%')
                  .backgroundColor(Color.Transparent)
                  .hitTestBehavior(HitTestMode.None)
              }
              .tabBar(this.longPressSpeedTabBar())
            }
            .vertical(false)
            .scrollable(false)
            .barOverlap(true)
            .barBackgroundColor(Color.Transparent)
            .barBackgroundBlurStyle(BlurStyle.NONE)
            .barWidth('100%')
            .barHeight('100%')
            .divider(null)
            .width(this.longPressHudMetricsNow().hostWidth)
            .height(this.longPressHudMetricsNow().hostHeight)
            .clip(false)
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.None)
          }
        } else {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            this.longPressSpeedInner(false)
          }
        }
      }
      .width('100%')
      .padding({ top: this.topPadLongPress })
      .alignItems(HorizontalAlign.Center)
      .position({ x: 0, y: 0 })
      .transition(Motion.pillFloatTransition(this.animationSpeed))
      .hitTestBehavior(HitTestMode.None)
    } else if (!this.hud.longPressBoosting && this.isLockedPillVisibleNow()) {
      Column() {
        if (this.useNativeGlass) {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            Tabs({ barPosition: BarPosition.End }) {
              TabContent() {
                Column()
                  .width('100%')
                  .height('100%')
                  .backgroundColor(Color.Transparent)
                  .hitTestBehavior(HitTestMode.None)
              }
              .tabBar(this.speedLockedPillTabBar())
            }
            .vertical(false)
            .scrollable(false)
            .barOverlap(true)
            .barBackgroundColor(Color.Transparent)
            .barBackgroundBlurStyle(BlurStyle.NONE)
            .barWidth('100%')
            .barHeight('100%')
            .divider(null)
            .width(172)
            .height(42)
            .clip(false)
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.Transparent)
          }
        } else {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            this.speedLockedPillInner(false)
          }
        }
      }
      .width('100%')
      .padding({ top: this.topPadLockedPill })
      .alignItems(HorizontalAlign.Center)
      .position({ x: 0, y: 0 })
      .transition(Motion.pillFloatTransition(this.animationSpeed))
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }
}

/**
 * 独立居中手势反馈浮层组件（亮度/音量、全景 FOV、双指缩放条、双击快进退、中区全屏手势、横滑进度预览）：
 * - 物理隔离在独立 `@Component` 内，高频滑动更新仅局部刷新本层；
 * - 亮度/音量数值统一加暗底光学作用域 + 文字阴影与足够宽度（44vp），避免亮背景及横屏下数字发虚或被截断。
 */
@Component
export struct PlayerCenterGestureHudOverlay {
  @ObjectLink hud: PlayerGestureHudModel;
  @Prop vrModeActive: boolean = false;
  @Prop vrFovDeg: number = 90;
  @Prop videoScale: number = 1.0;
  @Prop pinchZoomMode: string = 'free';
  @Prop isDraggingSlider: boolean = false;
  @Prop dragPreviewMs: number = 0;
  @Prop durationMs: number = 0;
  @Prop dragPreviewSheetUrl: string = '';
  @Prop dragPreviewCol: number = 0;
  @Prop dragPreviewRow: number = 0;
  @Prop dragPreviewRev: number = 0;
  @Prop previewShotBoxW: number = 160;
  @Prop previewShotBoxH: number = 90;
  @Prop viewPointBadgeText: string = '';
  @Prop sponsorBadgeText: string = '';
  @Prop sponsorBadgeColor: string = '';
  @Prop showSlideSeekCancelHint: boolean = false;
  @Prop useNativeGlass: boolean = false;
  @Prop immersiveActive: boolean = false;
  @Prop themeDark: boolean = true;
  @Prop materialQuality: string = '';
  @Prop glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @Prop isFullscreen: boolean = false;
  @Prop translateY: number = 0;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;
  videoShotCache: VideoShotCache = new VideoShotCache();

  private isVideoZoomedNow(): boolean {
    return Math.abs(this.videoScale - 1.0) > VIDEO_SCALE_SNAP_EPS;
  }

  private zoomMetrics(): ZoomHudMetrics {
    return playerComputeZoomHudMetrics(this.videoScale);
  }

  private zoomCopy(): ZoomHudCopy {
    return playerFormatZoomHudCopy(this.videoScale, this.pinchZoomMode);
  }

  private gestureHudTrackWidth(): number {
    return this.isFullscreen ? 116 : 104;
  }

  @Builder
  private gestureHudInner(inScope: boolean) {
    Row({ space: 10 }) {
      SymbolGlyph(this.hud.gestureHudKind === 'brightness'
        ? $r('sys.symbol.sun_max')
        : (this.hud.gestureHudPct <= 0 ? $r('sys.symbol.speaker_slash') : $r('sys.symbol.speaker_wave_2')))
        .fontSize(this.isFullscreen ? 19 : 17)
        .fontColor([Mat.videoCtrlIcon(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true)])

      Stack({ alignContent: Alignment.Start }) {
        Row()
          .width(this.gestureHudTrackWidth())
          .height(4.5)
          .borderRadius(2.25)
          .backgroundColor('#6BFFFFFF')
          .border({ width: 0.5, color: '#33000000' })
        Row()
          .width(Math.max(0, Math.min(this.gestureHudTrackWidth(), Math.round(this.gestureHudTrackWidth() * this.hud.gestureHudRatio))))
          .height(4.5)
          .borderRadius(2.25)
          .backgroundColor(Tokens.accent)
      }
      .width(this.gestureHudTrackWidth())
      .height(4.5)

      Text(this.hud.gestureHudPct + '%')
        .id('player_gesture_hud_pct')
        .fontSize(this.isFullscreen ? 14 : 13)
        .maxFontScale(1.15)
        .maxLines(1)
        .fontWeight(FontWeight.Bold)
        .fontColor(Mat.videoCtrlFg(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
        .textShadow(HUD_TEXT_SHADOW)
        .width(this.isFullscreen ? 48 : 44)
        .textAlign(TextAlign.End)
    }
    .id('player_gesture_hud')
    .padding({
      left: this.isFullscreen ? 16 : 14,
      right: this.isFullscreen ? 16 : 14,
      top: this.isFullscreen ? 11 : 10,
      bottom: this.isFullscreen ? 11 : 10
    })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.videoCtrlBg(this.immersiveActive, inScope, this.materialQuality, '#D4000000'))
    .backgroundEffect(Mat.videoCtrlEffect(this.immersiveActive, inScope, this.materialQuality, this.glassStrength, true, this.playerGlassTier))
    .border(Mat.videoCtrlBorder(this.immersiveActive, inScope, this.materialQuality, { width: 0.5, color: '#38FFFFFF' }, this.glassStrength))
    .shadow(Mat.videoCtrlShadow(this.immersiveActive, inScope, this.materialQuality))
    .systemMaterial(Mat.videoCtrl(this.immersiveActive, false, inScope, this.themeDark, this.materialQuality, this.glassStrength, this.playerGlassTier))
    .alignItems(VerticalAlign.Center)
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  private gestureHudTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.gestureHudInner(true)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.None)
    }
  }

  @Builder
  private vrFovHudInner(inScope: boolean) {
    Row({ space: 6 }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(14)
        .fontColor([Mat.videoCtrlIcon(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true)])
      Text('全景视场角 ' + Math.round(this.vrFovDeg) + '\u00B0')
        .fontSize(12.5)
        .maxFontScale(1.15)
        .fontWeight(FontWeight.Medium)
        .fontColor(Mat.videoCtrlFg(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
        .textShadow(HUD_TEXT_SHADOW)
    }
    .padding({ left: 14, right: 14, top: 7, bottom: 7 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.videoCtrlBg(this.immersiveActive, inScope, this.materialQuality, '#CC000000'))
    .backgroundEffect(Mat.videoCtrlEffect(this.immersiveActive, inScope, this.materialQuality, this.glassStrength, true, this.playerGlassTier))
    .border(Mat.videoCtrlBorder(this.immersiveActive, inScope, this.materialQuality, { width: 0.5, color: '#38FFFFFF' }, this.glassStrength))
    .shadow(Mat.videoCtrlShadow(this.immersiveActive, inScope, this.materialQuality))
    .systemMaterial(Mat.videoCtrl(this.immersiveActive, false, inScope, this.themeDark, this.materialQuality, this.glassStrength, this.playerGlassTier))
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  private vrFovHudTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.vrFovHudInner(true)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.None)
    }
  }

  @Builder
  private zoomHudInner(inScope: boolean) {
    Column({ space: 5 }) {
      Row({ space: 10 }) {
        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize(16)
          .fontColor([Mat.videoCtrlIcon(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true)])

        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width(104)
            .height(4)
            .borderRadius(2)
            .backgroundColor('#6BFFFFFF')
            .border({ width: 0.5, color: '#33000000' })
          Row()
            .width(1.5)
            .height(8)
            .borderRadius(1)
            .backgroundColor('#C4FFFFFF')
          if (this.zoomMetrics().barWidth > 0) {
            Row()
              .width(this.zoomMetrics().barWidth)
              .height(4)
              .borderRadius(2)
              .backgroundColor(Tokens.accent)
              .position({ x: this.zoomMetrics().barStartX, y: 2 })
          }
        }
        .width(104)
        .height(8)

        Text(this.zoomCopy().scaleText)
          .fontSize(this.isFullscreen ? 14 : 13)
          .maxFontScale(1.15)
          .maxLines(1)
          .fontWeight(FontWeight.Bold)
          .fontColor(!this.isVideoZoomedNow()
            ? Tokens.accent
            : Mat.videoCtrlFg(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
          .textShadow(HUD_TEXT_SHADOW)
          .width(46)
          .textAlign(TextAlign.End)
      }
      .alignItems(VerticalAlign.Center)

      Text(this.zoomCopy().captionText)
        .id('player_zoom_hud_caption')
        .fontSize(10.5)
        .maxFontScale(1.15)
        .maxLines(1)
        .fontWeight(FontWeight.Medium)
        .fontColor(!this.isVideoZoomedNow()
          ? Tokens.accent
          : Mat.videoCtrlSubFg(this.immersiveActive, inScope, this.materialQuality, '#D9FFFFFF', this.glassStrength, this.playerGlassTier, true))
        .textShadow(HUD_TEXT_SHADOW)
    }
    .id('player_zoom_hud')
    .accessibilityText(this.zoomCopy().a11yText)
    .padding({ left: 15, right: 15, top: 9, bottom: 8 })
    .borderRadius(18)
    .backgroundColor(Mat.videoCtrlBg(this.immersiveActive, inScope, this.materialQuality, '#DB000000'))
    .backgroundEffect(Mat.videoCtrlEffect(this.immersiveActive, inScope, this.materialQuality, this.glassStrength, true, this.playerGlassTier))
    .border(Mat.videoCtrlBorder(this.immersiveActive, inScope, this.materialQuality, { width: 0.5, color: '#38FFFFFF' }, this.glassStrength))
    .shadow(Mat.videoCtrlShadow(this.immersiveActive, inScope, this.materialQuality))
    .systemMaterial(Mat.videoCtrl(this.immersiveActive, false, inScope, this.themeDark, this.materialQuality, this.glassStrength, this.playerGlassTier))
    .alignItems(HorizontalAlign.Center)
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  private zoomHudTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.zoomHudInner(true)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.None)
    }
  }

  @Builder
  private dblSeekHudInner(inScope: boolean) {
    Row({ space: 6 }) {
      if (this.hud.dblSeekSide === 'left') {
        SymbolGlyph($r('sys.symbol.backward_end_fill'))
          .fontSize(15)
          .fontColor([Mat.videoCtrlIcon(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true)])
        Text('-' + this.hud.dblSeekAccumSec + 's')
          .fontSize(Tokens.fsSub)
          .maxFontScale(1.15)
          .fontWeight(FontWeight.Bold)
          .fontColor(Mat.videoCtrlFg(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
          .textShadow(HUD_TEXT_SHADOW)
      } else {
        Text('+' + this.hud.dblSeekAccumSec + 's')
          .fontSize(Tokens.fsSub)
          .maxFontScale(1.15)
          .fontWeight(FontWeight.Bold)
          .fontColor(Mat.videoCtrlFg(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
          .textShadow(HUD_TEXT_SHADOW)
        SymbolGlyph($r('sys.symbol.forward_end_fill'))
          .fontSize(15)
          .fontColor([Mat.videoCtrlIcon(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true)])
      }
    }
    .padding({ left: 14, right: 14, top: 8, bottom: 8 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.videoCtrlBg(this.immersiveActive, inScope, this.materialQuality, '#CC000000'))
    .backgroundEffect(Mat.videoCtrlEffect(this.immersiveActive, inScope, this.materialQuality, this.glassStrength, true, this.playerGlassTier))
    .border(Mat.videoCtrlBorder(this.immersiveActive, inScope, this.materialQuality, { width: 0.5, color: '#38FFFFFF' }, this.glassStrength))
    .shadow(Mat.videoCtrlShadow(this.immersiveActive, inScope, this.materialQuality))
    .systemMaterial(Mat.videoCtrl(this.immersiveActive, false, inScope, this.themeDark, this.materialQuality, this.glassStrength, this.playerGlassTier))
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  private dblSeekHudTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.dblSeekHudInner(true)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.None)
    }
  }

  @Builder
  private fsSwipeHudInner(inScope: boolean) {
    Row({ space: 7 }) {
      SymbolGlyph(this.hud.fsSwipeHudIconKind === 'pinch_enter'
        ? $r('sys.symbol.arrow_up_left_and_arrow_down_right')
        : (this.hud.fsSwipeHudIconKind === 'pinch_exit'
          ? $r('sys.symbol.arrow_down_right_and_arrow_up_left')
          : (this.hud.fsSwipeHudIsDown ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_up'))))
        .fontSize(14)
        .fontColor([this.hud.fsSwipeArmed
          ? Tokens.accent
          : Mat.videoCtrlIcon(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true)])
      Text(this.hud.fsSwipeHudText)
        .fontSize(Tokens.fsCaption)
        .maxFontScale(1.15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.hud.fsSwipeArmed
          ? Tokens.accent
          : Mat.videoCtrlFg(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
        .textShadow(HUD_TEXT_SHADOW)
    }
    .id('player_fs_swipe_hud')
    .padding({ left: 14, right: 14, top: 9, bottom: 9 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.videoCtrlBg(this.immersiveActive, inScope, this.materialQuality, '#CC000000'))
    .backgroundEffect(Mat.videoCtrlEffect(this.immersiveActive, inScope, this.materialQuality, this.glassStrength, true, this.playerGlassTier))
    .border(this.hud.fsSwipeArmed
      ? { width: 1, color: Tokens.accent }
      : Mat.videoCtrlBorder(this.immersiveActive, inScope, this.materialQuality, { width: 0.5, color: '#33FFFFFF' }, this.glassStrength))
    .shadow(Mat.videoCtrlShadow(this.immersiveActive, inScope, this.materialQuality))
    .systemMaterial(Mat.videoCtrl(this.immersiveActive, false, inScope, this.themeDark, this.materialQuality, this.glassStrength, this.playerGlassTier))
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  private fsSwipeHudTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.fsSwipeHudInner(true)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.None)
    }
  }

  @Builder
  private seekPreviewInner(inScope: boolean) {
    Column({ space: 5 }) {
      if (this.hud.seekCancelArmed) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(14)
            .fontColor(['#F87171'])
          Text('松手取消跳转 · 保持原进度')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FCA5A5')
        }
      } else {
        if (this.dragPreviewSheetUrl !== '') {
          VideoShotPreviewCanvas({
            cache: this.videoShotCache,
            sheetUrl: this.dragPreviewSheetUrl,
            col: this.dragPreviewCol,
            row: this.dragPreviewRow,
            renderRev: this.dragPreviewRev,
            boxW: this.previewShotBoxW,
            boxH: this.previewShotBoxH
          })
        }
        Text(Format.durationMs(this.dragPreviewMs) + ' / ' + Format.durationMs(this.durationMs))
          .fontSize(Tokens.fsSub)
          .maxFontScale(1.15)
          .fontWeight(FontWeight.Bold)
          .fontColor(Mat.videoCtrlFg(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
          .textShadow(HUD_TEXT_SHADOW)
        if (this.viewPointBadgeText !== '') {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.list_bullet'))
              .fontSize(11)
              .fontColor([Tokens.accent])
            Text(this.viewPointBadgeText)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(Mat.videoCtrlFg(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 200 })
          }
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(Tokens.rPill)
          .backgroundColor('#33FFFFFF')
          .alignItems(VerticalAlign.Center)
        }
        if (this.sponsorBadgeText !== '') {
          Row({ space: 5 }) {
            Row()
              .width(7)
              .height(7)
              .borderRadius(3.5)
              .backgroundColor(this.sponsorBadgeColor !== '' ? this.sponsorBadgeColor : '#10B981')
              .flexShrink(0)
            Text(this.sponsorBadgeText)
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(Mat.videoCtrlFg(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 200 })
          }
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(Tokens.rPill)
          .backgroundColor('#33FFFFFF')
          .alignItems(VerticalAlign.Center)
        }
        if (this.showSlideSeekCancelHint) {
          Text('上滑取消跳转')
            .fontSize(10.5)
            .fontColor(Mat.videoCtrlSubFg(this.immersiveActive, inScope, this.materialQuality, '#B3FFFFFF', this.glassStrength, this.playerGlassTier, true))
        }
      }
    }
    .padding({ left: 14, right: 14, top: 8, bottom: 8 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(this.hud.seekCancelArmed
      ? '#D92B0F14'
      : Mat.videoCtrlBg(this.immersiveActive, inScope, this.materialQuality, '#CC000000'))
    .backgroundEffect(this.hud.seekCancelArmed
      ? undefined
      : Mat.videoCtrlEffect(this.immersiveActive, inScope, this.materialQuality, this.glassStrength, true, this.playerGlassTier))
    .border(this.hud.seekCancelArmed
      ? { width: 1, color: '#EF4444' }
      : Mat.videoCtrlBorder(this.immersiveActive, inScope, this.materialQuality, { width: 0.5, color: '#33FFFFFF' }, this.glassStrength))
    .shadow(this.hud.seekCancelArmed
      ? undefined
      : Mat.videoCtrlShadow(this.immersiveActive, inScope, this.materialQuality))
    .systemMaterial(this.hud.seekCancelArmed
      ? Mat.empty()
      : Mat.videoCtrl(this.immersiveActive, false, inScope, this.themeDark, this.materialQuality, this.glassStrength, this.playerGlassTier))
    .alignItems(HorizontalAlign.Center)
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  private seekPreviewTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.seekPreviewInner(true)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.None)
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // 亮度 / 音量中心胶囊 HUD
      if (this.hud.gestureHudText !== '') {
        if (this.useNativeGlass) {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            Tabs({ barPosition: BarPosition.End }) {
              TabContent() {
                Column()
                  .width('100%')
                  .height('100%')
                  .backgroundColor(Color.Transparent)
                  .hitTestBehavior(HitTestMode.None)
              }
              .tabBar(this.gestureHudTabBar())
            }
            .vertical(false)
            .scrollable(false)
            .barOverlap(true)
            .barBackgroundColor(Color.Transparent)
            .barBackgroundBlurStyle(BlurStyle.NONE)
            .barWidth('100%')
            .barHeight('100%')
            .divider(null)
            .width(this.isFullscreen ? 248 : 228)
            .height(this.isFullscreen ? 52 : 48)
            .clip(false)
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.None)
          }
        } else {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            this.gestureHudInner(false)
          }
        }
      }

      // 360 全景双指缩放 FOV 提示 HUD
      if (this.vrModeActive && this.hud.vrFovHudVisible && this.hud.gestureHudText === '' && !this.isDraggingSlider) {
        if (this.useNativeGlass) {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            Tabs({ barPosition: BarPosition.End }) {
              TabContent() {
                Column()
                  .width('100%')
                  .height('100%')
                  .backgroundColor(Color.Transparent)
                  .hitTestBehavior(HitTestMode.None)
              }
              .tabBar(this.vrFovHudTabBar())
            }
            .vertical(false)
            .scrollable(false)
            .barOverlap(true)
            .barBackgroundColor(Color.Transparent)
            .barBackgroundBlurStyle(BlurStyle.NONE)
            .barWidth('100%')
            .barHeight('100%')
            .divider(null)
            .width(168)
            .height(42)
            .clip(false)
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.None)
          }
        } else {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            this.vrFovHudInner(false)
          }
        }
      }

      // 双指缩放倍率 HUD（0.25x <-> 1.0x <-> 4.0x 对数刻度）
      if (this.hud.zoomHudVisible && this.hud.gestureHudText === '' && !this.isDraggingSlider && this.hud.fsSwipeHudText === '') {
        if (this.useNativeGlass) {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            Tabs({ barPosition: BarPosition.End }) {
              TabContent() {
                Column()
                  .width('100%')
                  .height('100%')
                  .backgroundColor(Color.Transparent)
                  .hitTestBehavior(HitTestMode.None)
              }
              .tabBar(this.zoomHudTabBar())
            }
            .vertical(false)
            .scrollable(false)
            .barOverlap(true)
            .barBackgroundColor(Color.Transparent)
            .barBackgroundBlurStyle(BlurStyle.NONE)
            .barWidth('100%')
            .barHeight('100%')
            .divider(null)
            .width(this.isFullscreen ? 256 : 236)
            .height(this.isFullscreen ? 72 : 68)
            .clip(false)
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.None)
          }
        } else {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            this.zoomHudInner(false)
          }
        }
      }

      // 三区双击连续累加跳转侧边 HUD（-20s / +30s）
      if (this.hud.dblSeekSide !== '' && this.hud.dblSeekAccumSec > 0) {
        if (this.useNativeGlass) {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            Tabs({ barPosition: BarPosition.End }) {
              TabContent() {
                Column()
                  .width('100%')
                  .height('100%')
                  .backgroundColor(Color.Transparent)
                  .hitTestBehavior(HitTestMode.None)
              }
              .tabBar(this.dblSeekHudTabBar())
            }
            .vertical(false)
            .scrollable(false)
            .barOverlap(true)
            .barBackgroundColor(Color.Transparent)
            .barBackgroundBlurStyle(BlurStyle.NONE)
            .barWidth('100%')
            .barHeight('100%')
            .divider(null)
            .width(114)
            .height(44)
            .clip(false)
            .backgroundColor(Color.Transparent)
            .position({ x: this.hud.dblSeekSide === 'left' ? '12%' : '68%', y: '42%' })
            .hitTestBehavior(HitTestMode.None)
          }
        } else {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            Column() {
              this.dblSeekHudInner(false)
            }
            .position({ x: this.hud.dblSeekSide === 'left' ? '12%' : '68%', y: '42%' })
            .hitTestBehavior(HitTestMode.None)
          }
        }
      }

      // 中区竖滑进退全屏松手确认 HUD
      if (this.hud.fsSwipeHudText !== '') {
        if (this.useNativeGlass) {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            Tabs({ barPosition: BarPosition.End }) {
              TabContent() {
                Column()
                  .width('100%')
                  .height('100%')
                  .backgroundColor(Color.Transparent)
                  .hitTestBehavior(HitTestMode.None)
              }
              .tabBar(this.fsSwipeHudTabBar())
            }
            .vertical(false)
            .scrollable(false)
            .barOverlap(true)
            .barBackgroundColor(Color.Transparent)
            .barBackgroundBlurStyle(BlurStyle.NONE)
            .barWidth('100%')
            .barHeight('100%')
            .divider(null)
            .width(214)
            .height(46)
            .clip(false)
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.None)
          }
        } else {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            this.fsSwipeHudInner(false)
          }
        }
      }

      // 横滑 / 进度条拖拽预览与上滑取消卡片
      if (this.isDraggingSlider) {
        if (this.useNativeGlass && !this.hud.seekCancelArmed) {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            Tabs({ barPosition: BarPosition.End }) {
              TabContent() {
                Column()
                  .width('100%')
                  .height('100%')
                  .backgroundColor(Color.Transparent)
                  .hitTestBehavior(HitTestMode.None)
              }
              .tabBar(this.seekPreviewTabBar())
            }
            .vertical(false)
            .scrollable(false)
            .barOverlap(true)
            .barBackgroundColor(Color.Transparent)
            .barBackgroundBlurStyle(BlurStyle.NONE)
            .barWidth('100%')
            .barHeight('100%')
            .divider(null)
            .width(Math.max(228, this.previewShotBoxW + 40))
            .height(this.dragPreviewSheetUrl !== '' ? (this.previewShotBoxH + 88) : 78)
            .clip(false)
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.None)
          }
        } else {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            this.seekPreviewInner(false)
          }
        }
      }
    }
    .width('100%')
    .height('100%')
    .translate({ y: this.translateY })
    .hitTestBehavior(HitTestMode.None)
  }
}
