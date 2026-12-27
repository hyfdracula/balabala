import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { GLASS_STRENGTH_DEFAULT, Mat, PLAYER_GLASS_TIER_DEFAULT, PlayerGlassTier } from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion } from '../../common/Motion';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import { VR_FOV_DEFAULT } from '../../core/player/VrController';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  playerFormatLongPressHudHint,
  PlayerGestureHudModel,
  playerIsSwipeUnlockActive
} from '../player/PlayerGestureEngine';
import {
  LongPressHudMetrics,
  resolveLongPressHudMetrics,
  shouldBypassLongPressHudBlurForPerf
} from '../player/PlayerLongPressHudPolicy';
import { STORY_SPEEDS, storySpeedUnlockModeNow } from './StorySlideAndHelpers';

const STORY_HUD_TEXT_SHADOW: Array<ShadowOptions> = [
  { radius: 2.5, color: '#CC000000', offsetX: 0, offsetY: 1 },
  { radius: 6, color: '#66000000', offsetX: 0, offsetY: 0 }
];

/**
 * 竖屏连刷 Story 顶部长按倍速与上滑锁定胶囊浮层：
 * - 复用 `PlayerGestureHudModel`，经 `@ObjectLink hud` 局部刷新，长按调速与上滑拖动不再触发 `StoryPage` 整树重排；
 * - 统一暗底视频光学作用域 `WithTheme(DARK)`，保证深浅色与沉浸光感模式下字迹清晰零色偏。
 */
@Component
export struct StorySpeedHudOverlay {
  @ObjectLink hud: PlayerGestureHudModel;
  @Prop playbackSpeed: number = 1.0;
  @Prop speedBeforeBoost: number = 1.0;
  @Prop stageW: number = 390;
  @Prop topPad: number = 44;
  @Prop suppressLockedPill: boolean = false;
  @Prop useNativeGlass: boolean = false;
  @Prop immersiveActive: boolean = false;
  @Prop themeDark: boolean = true;
  @Prop materialQuality: string = '';
  @Prop glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;
  @Prop settingsRev: number = 0;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  onRestoreLockedSpeed: () => void = () => {};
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

  private unlockModeNow(): string {
    return this.settingsRev >= 0 ? storySpeedUnlockModeNow() : 'long_press';
  }

  private isSlideSpeedEnabled(): boolean {
    return this.settingsRev >= 0 ? PrefsStore.settings().longPressSlideSpeed : true;
  }

  private isSlideUpLockEnabled(): boolean {
    return this.settingsRev >= 0 ? PrefsStore.settings().longPressSlideUpLock : true;
  }

  private isSwipeUnlockActive(): boolean {
    return playerIsSwipeUnlockActive(
      this.hud.longPressEnteredFromLocked,
      this.isSlideUpLockEnabled(),
      this.unlockModeNow()
    );
  }

  private isLockedPillShowing(): boolean {
    if (this.suppressLockedPill) {
      return false;
    }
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
      true
    );
    this.cachedLpMetricsKey = key;
    this.cachedLpMetrics = computed;
    return computed;
  }

  @Builder
  private lockedSpeedPillInner(inScope: boolean) {
    Row({ space: 6 }) {
      SymbolGlyph($r('sys.symbol.lock_fill'))
        .fontSize(12)
        .fontColor([Tokens.accent])
      Text('锁定 ' + this.playbackSpeed + 'x · 恢复')
        .fontSize(11.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(Mat.videoCtrlFg(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier))
        .textShadow(STORY_HUD_TEXT_SHADOW)
    }
    .padding({ left: 13, right: 13, top: 7, bottom: 7 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.videoCtrlBg(this.immersiveActive, inScope, this.materialQuality, '#BF000000'))
    .backgroundEffect(Mat.videoCtrlEffect(this.immersiveActive, inScope, this.materialQuality, this.glassStrength, false, this.playerGlassTier))
    .border(Mat.videoCtrlBorder(this.immersiveActive, inScope, this.materialQuality, { width: 0.5, color: '#38FFFFFF' }, this.glassStrength))
    .shadow(Mat.videoCtrlShadow(this.immersiveActive, inScope, this.materialQuality))
    .systemMaterial(Mat.videoCtrl(this.immersiveActive, true, inScope, this.themeDark, this.materialQuality, this.glassStrength, this.playerGlassTier))
    .id('story_speed_locked_pill')
    .onClick(() => {
      Haptics.soft();
      this.onRestoreLockedSpeed();
    })
  }

  @Builder
  private lockedSpeedPillTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.lockedSpeedPillInner(true)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  @Builder
  private longPressSpeedInner(inScope: boolean) {
    Column({ space: this.longPressHudMetricsNow().columnSpace }) {
      Row({ space: this.longPressHudMetricsNow().mainRowSpace }) {
        SymbolGlyph(this.isSwipeUnlockActive()
          ? (this.hud.longPressUnlockArmed ? $r('sys.symbol.lock_open') : $r('sys.symbol.lock_fill'))
          : $r('sys.symbol.forward_end_fill'))
          .fontSize(this.longPressHudMetricsNow().mainIconSize)
          .fontColor([(this.hud.longPressLockArmed || this.hud.longPressUnlockArmed)
            ? Tokens.accent
            : Mat.videoCtrlIcon(this.longPressImmersiveNow(), inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true)])
        Text(this.isSwipeUnlockActive()
          ? (this.hud.longPressUnlockArmed
            ? ('松手恢复 ' + this.speedBeforeBoost + 'x')
            : ('已锁定 ' + this.playbackSpeed + 'x'))
          : (this.hud.longPressLockArmed
            ? ('松手锁定 ' + this.playbackSpeed + 'x')
            : (this.playbackSpeed + 'x')))
          .fontSize(this.longPressHudMetricsNow().mainFontSize)
          .maxLines(1)
          .fontWeight(FontWeight.Bold)
          .fontColor(Mat.videoCtrlFg(this.longPressImmersiveNow(), inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
          .textShadow(STORY_HUD_TEXT_SHADOW)
      }
      if (this.longPressHudMetricsNow().showSpeeds) {
        Row({ space: this.longPressHudMetricsNow().speedRowSpace }) {
          ForEach(STORY_SPEEDS, (sp: number) => {
            Text(sp + 'x')
              .fontSize(this.longPressHudMetricsNow().speedFontSize)
              .maxLines(1)
              .fontWeight(this.playbackSpeed === sp ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.playbackSpeed === sp
                ? Tokens.accent
                : Mat.videoCtrlSubFg(this.longPressImmersiveNow(), inScope, this.materialQuality, '#CCFFFFFF', this.glassStrength, this.playerGlassTier, true))
          }, (sp: number) => 'ssp_' + sp)
        }
      }
      if (this.longPressHudMetricsNow().showHint) {
        Row({ space: this.longPressHudMetricsNow().hintRowSpace }) {
          SymbolGlyph((this.isSwipeUnlockActive() && this.unlockModeNow() === 'slide_down')
            ? $r('sys.symbol.chevron_down')
            : $r('sys.symbol.chevron_up'))
            .fontSize(this.longPressHudMetricsNow().hintIconSize)
            .fontColor([(this.hud.longPressLockArmed || this.hud.longPressUnlockArmed)
              ? Tokens.accent
              : Mat.videoCtrlSubIcon(this.longPressImmersiveNow(), inScope, this.materialQuality, '#CCFFFFFF', this.glassStrength, this.playerGlassTier, true)])
          Text(playerFormatLongPressHudHint(
            this.isSwipeUnlockActive(),
            this.unlockModeNow(),
            this.isSwipeUnlockActive() ? this.hud.longPressUnlockArmed : this.hud.longPressLockArmed,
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
      (this.hud.longPressLockArmed || this.hud.longPressUnlockArmed) ? '#CC111827' : '#BF000000'
    ))
    .backgroundEffect(Mat.videoCtrlEffect(this.longPressImmersiveNow(), inScope, this.materialQuality, this.glassStrength, true, this.playerGlassTier))
    .border((this.hud.longPressLockArmed || this.hud.longPressUnlockArmed)
      ? { width: 1, color: Tokens.accent }
      : Mat.videoCtrlBorder(this.longPressImmersiveNow(), inScope, this.materialQuality, { width: 0.5, color: '#38FFFFFF' }, this.glassStrength))
    .shadow(Mat.videoCtrlShadow(this.longPressImmersiveNow(), inScope, this.materialQuality))
    .systemMaterial(Mat.videoCtrl(this.longPressImmersiveNow(), false, inScope, this.themeDark, this.materialQuality, this.glassStrength, this.playerGlassTier))
    .scale({
      x: (this.hud.longPressLockArmed || this.hud.longPressUnlockArmed) ? 1.03 : 1.0,
      y: (this.hud.longPressLockArmed || this.hud.longPressUnlockArmed) ? 1.03 : 1.0
    })
    .animation({ duration: Motion.scaleDuration(150, this.animationSpeed, 55), curve: Curve.EaseOut })
    .translate({ y: this.hud.longPressDragOffsetY })
    .alignItems(HorizontalAlign.Center)
    .id('story_long_press_speed_hud')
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

  build() {
    if (this.hud.longPressBoosting && this.hud.longPressHudVisible) {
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
      .padding({ top: this.topPad })
      .alignItems(HorizontalAlign.Center)
      .position({ x: 0, y: 0 })
      .transition(Motion.pillFloatTransition(this.animationSpeed))
      .hitTestBehavior(HitTestMode.None)
    } else if (!this.hud.longPressBoosting && this.isLockedPillShowing()) {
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
              .tabBar(this.lockedSpeedPillTabBar())
            }
            .vertical(false)
            .scrollable(false)
            .barOverlap(true)
            .barBackgroundColor(Color.Transparent)
            .barBackgroundBlurStyle(BlurStyle.NONE)
            .barWidth('100%')
            .barHeight('100%')
            .divider(null)
            .width(152)
            .height(42)
            .clip(false)
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.Transparent)
          }
        } else {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            this.lockedSpeedPillInner(false)
          }
        }
      }
      .width('100%')
      .padding({ top: this.topPad })
      .alignItems(HorizontalAlign.Center)
      .position({ x: 0, y: 0 })
      .transition(Motion.pillFloatTransition(this.animationSpeed))
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }
}

/**
 * 竖屏连刷 Story 居中手势反馈浮层（亮度/音量胶囊 + 横滑进度/上滑取消预览 + 360° 全景视场角 HUD）：
 * - 通过 `@ObjectLink hud` 与 `StoryPage` 隔离高频手势态更新，全程 `HitTestMode.None` 不抢占触控；
 * - 统一暗底视频光学作用域 `WithTheme(DARK)`，保证浅色与深色模式下文字图标零色偏。
 */
@Component
export struct StoryCenterGestureHudOverlay {
  @ObjectLink hud: PlayerGestureHudModel;
  @Prop seekingVisible: boolean = false;
  @Prop isPanSeeking: boolean = false;
  @Prop seekPreviewMs: number = 0;
  @Prop durationMs: number = 0;
  @Prop shiftUpVp: number = 0;
  @Prop activeSlideVrOn: boolean = false;
  @Prop vrFovDeg: number = VR_FOV_DEFAULT;
  @Prop sponsorBadgeText: string = '';
  @Prop sponsorBadgeColor: string = '';
  @Prop useNativeGlass: boolean = false;
  @Prop immersiveActive: boolean = false;
  @Prop themeDark: boolean = true;
  @Prop materialQuality: string = '';
  @Prop glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;

  @Builder
  private brightVolHudInner(inScope: boolean) {
    Row({ space: 10 }) {
      SymbolGlyph(this.hud.gestureHudKind === 'brightness'
        ? $r('sys.symbol.sun_max')
        : (this.hud.gestureHudPct <= 0 ? $r('sys.symbol.speaker_slash') : $r('sys.symbol.speaker_wave_2')))
        .fontSize(19)
        .fontColor([Mat.videoCtrlIcon(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true)])

      Stack({ alignContent: Alignment.Start }) {
        Row()
          .width(116)
          .height(4.5)
          .borderRadius(2.25)
          .backgroundColor('#6BFFFFFF')
          .border({ width: 0.5, color: '#33000000' })
        Row()
          .width(Math.max(0, Math.min(116, Math.round(116 * this.hud.gestureHudRatio))))
          .height(4.5)
          .borderRadius(2.25)
          .backgroundColor(Tokens.accent)
      }
      .width(116)
      .height(4.5)

      Text(this.hud.gestureHudPct + '%')
        .id('story_gesture_hud_pct')
        .fontSize(14)
        .maxFontScale(1.15)
        .maxLines(1)
        .fontWeight(FontWeight.Bold)
        .fontColor(Mat.videoCtrlFg(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
        .textShadow(STORY_HUD_TEXT_SHADOW)
        .width(48)
        .textAlign(TextAlign.End)
    }
    .id('story_gesture_hud')
    .padding({ left: 16, right: 16, top: 11, bottom: 11 })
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
  private brightVolHudTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.brightVolHudInner(true)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.None)
    }
  }

  @Builder
  private panSeekHudInner(inScope: boolean) {
    Column({ space: 4 }) {
      if (this.hud.seekCancelArmed) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(14)
            .fontColor(['#F87171'])
          Text('松手取消')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FCA5A5')
        }
      } else {
        Text(Format.durationMs(this.seekPreviewMs) + ' / ' + Format.durationMs(this.durationMs))
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(Mat.videoCtrlFg(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
          .textShadow(STORY_HUD_TEXT_SHADOW)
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
              .constraintSize({ maxWidth: 196 })
          }
          .id('story_seek_sponsor_badge')
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(Tokens.rPill)
          .backgroundColor('#33FFFFFF')
          .alignItems(VerticalAlign.Center)
        }
        if (this.isPanSeeking) {
          Text('上滑取消')
            .fontSize(11)
            .fontColor(Mat.videoCtrlSubFg(this.immersiveActive, inScope, this.materialQuality, '#B3FFFFFF', this.glassStrength, this.playerGlassTier, true))
        }
      }
    }
    .padding({ left: 18, right: 18, top: 10, bottom: 10 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(this.hud.seekCancelArmed
      ? '#D92B0F14'
      : Mat.videoCtrlBg(this.immersiveActive, inScope, this.materialQuality, '#C4000000'))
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
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  private panSeekHudTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.panSeekHudInner(true)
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
        .fontWeight(FontWeight.Medium)
        .fontColor(Mat.videoCtrlFg(this.immersiveActive, inScope, this.materialQuality, '#FFFFFF', this.glassStrength, this.playerGlassTier, true))
        .textShadow(STORY_HUD_TEXT_SHADOW)
    }
    .padding({ left: 14, right: 14, top: 7, bottom: 7 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.videoCtrlBg(this.immersiveActive, inScope, this.materialQuality, '#C4000000'))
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

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // 亮度 / 音量中心胶囊 HUD（与横屏/普通播放页一致的高对比暗底样式，不与进度预览双弹）
      if (this.hud.gestureHudText !== '' && !this.seekingVisible) {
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
                .tabBar(this.brightVolHudTabBar())
              }
              .vertical(false)
              .scrollable(false)
              .barOverlap(true)
              .barBackgroundColor(Color.Transparent)
              .barBackgroundBlurStyle(BlurStyle.NONE)
              .barWidth('100%')
              .barHeight('100%')
              .divider(null)
              .width(248)
              .height(52)
              .clip(false)
              .backgroundColor(Color.Transparent)
              .hitTestBehavior(HitTestMode.None)
            }
          } else {
            WithTheme({ colorMode: ThemeColorMode.DARK }) {
              this.brightVolHudInner(false)
            }
          }
        }
        .translate({ y: -this.shiftUpVp })
        .hitTestBehavior(HitTestMode.None)
      }

      if (this.seekingVisible) {
        Column() {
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
                .tabBar(this.panSeekHudTabBar())
              }
              .vertical(false)
              .scrollable(false)
              .barOverlap(true)
              .barBackgroundColor(Color.Transparent)
              .barBackgroundBlurStyle(BlurStyle.NONE)
              .barWidth('100%')
              .barHeight('100%')
              .divider(null)
              .width(this.sponsorBadgeText !== '' ? 236 : 214)
              .height(this.sponsorBadgeText !== '' ? 104 : 78)
              .clip(false)
              .backgroundColor(Color.Transparent)
              .hitTestBehavior(HitTestMode.None)
            }
          } else {
            WithTheme({ colorMode: ThemeColorMode.DARK }) {
              this.panSeekHudInner(false)
            }
          }
        }
        .translate({ y: -this.shiftUpVp })
        .hitTestBehavior(HitTestMode.None)
      }

      if (this.activeSlideVrOn && this.hud.vrFovHudVisible && !this.seekingVisible && this.hud.gestureHudText === '') {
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
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.None)
  }
}
