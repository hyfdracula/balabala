import { hilog } from '@kit.PerformanceAnalysisKit';
import { CommonModifier, window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppCtx } from './AppCtx';
import { DOCK_BOTTOM_OFFSET_DEFAULT, normalizeDockBottomOffset } from './DockConfig';
import {
  GLASS_TOAST_CONTAINER_HEIGHT_VP,
  GLASS_TOAST_POST_SETTLE_YIELD_MS,
  GLASS_TOAST_SUBWINDOW_ZLEVEL,
  GLASS_TOAST_TRANSITION_DEFER_MAX_MS,
  GlassToastOverlayAction,
  GlassToastOverlayState,
  createGlassToastOverlayState,
  normalizeGlassToastDurationMs,
  onGlassToastCloseFinished,
  onGlassToastExitAnimFinished,
  onGlassToastHideTimeout,
  onGlassToastOpenFailed,
  onGlassToastOpenResolved,
  onGlassToastRequest,
  resetGlassToastOverlayState,
  resolveGlassToastBottomOffsetVp,
  resolveGlassToastExitSettleMs,
  shouldDeferGlassToastSubWindowForTransition
} from './GlassToastPolicy';
import { HeroTransition } from './HeroTransition';
import {
  FLOATING_GLASS_INVERT_DEFAULT,
  FloatingGlassInvertMode,
  GLASS_SHEET_ON_DEFAULT,
  GLASS_STRENGTH_DEFAULT,
  Mat,
  resolveRegionGlassActive
} from './Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from './Motion';
import { StorageKeys } from './StorageKeys';
import { TABLET_NAV_MODE_BOTTOM, isShellSideRailActive } from './TabletNavPolicy';
import { Tokens } from './Tokens';

const GLASS_TOAST_OVERLAY_VISIBLE_KEY: string = 'glassToastOverlayVisible';
const GLASS_TOAST_ICON_TICK_KEY: string = 'glassToastIconTick';
const GLASS_TOAST_KEYBOARD_HEIGHT_KEY: string = 'glassToastKeyboardHeightVp';
const GLASS_TOAST_INLINE_FALLBACK_KEY: string = 'glassToastInlineFallback';
const GLASS_TOAST_SUBWINDOW_PAGE: string = 'pages/GlassToastOverlayPage';
const TOAST_LOG_TAG: string = 'BalaBala';

/**
 * 顶层 Toast 子窗全局清理注册表（供 EntryAbility.onWindowStageDestroy / onDestroy 主动回收在途子窗）。
 */
export class GlassToastWindowRegistry {
  private static cleanupFn: (() => void) | null = null;

  static register(fn: () => void): void {
    GlassToastWindowRegistry.cleanupFn = fn;
  }

  static unregister(fn: () => void): void {
    if (GlassToastWindowRegistry.cleanupFn === fn) {
      GlassToastWindowRegistry.cleanupFn = null;
    }
  }

  static dispose(): void {
    const fn: (() => void) | null = GlassToastWindowRegistry.cleanupFn;
    if (fn !== null) {
      try {
        fn();
      } catch (_e) {
      }
    }
  }
}

/**
 * 液态玻璃弹簧 Toast 胶囊视图：
 * - 正常形态运行在非聚焦、非触控的独立顶层子窗（pages/GlassToastOverlayPage）内，层级高于全站所有
 *   bindSheet（楼中楼/评论抽屉/分享等）、bindContentCover 与主窗弹窗，且对触控、软键盘焦点与返回键 100% 透传；
 * - 异常降级形态由 GlassToastHost 直接内联渲染，保持完全一致的视觉、区域玻璃开关与弹簧动效。
 */
@Component
export struct GlassToastPillView {
  @Prop inTopSubWindow: boolean = true;
  @Prop inlineShown: boolean = false;
  @Prop inlineIconTick: number = 0;

  @StorageLink(GLASS_TOAST_OVERLAY_VISIBLE_KEY) @Watch('onOverlayVisibleChange') overlayVisible: boolean = false;
  @StorageLink(GLASS_TOAST_ICON_TICK_KEY) overlayIconTick: number = 0;
  @StorageLink(GLASS_TOAST_KEYBOARD_HEIGHT_KEY) keyboardHeightVp: number = 0;
  @StorageLink('glassToastText') toastText: string = '';
  @StorageLink('glassToastKind') toastKind: string = 'info';
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink(StorageKeys.DOCK_BOTTOM_OFFSET_VP) dockBottomOffsetVp: number = DOCK_BOTTOM_OFFSET_DEFAULT;
  @StorageLink(StorageKeys.TABLET_NAV_MODE) tabletNavMode: string = TABLET_NAV_MODE_BOTTOM;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.FLOATING_GLASS_INVERT_MODE) floatingGlassInvertMode: FloatingGlassInvertMode = FLOATING_GLASS_INVERT_DEFAULT;
  @StorageLink(StorageKeys.GLASS_SHEET_ON) glassSheetOn: boolean = GLASS_SHEET_ON_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;

  @State private subWinMountedVisible: boolean = false;
  private enterTimer: number = -1;
  private readonly toastBarModifier: CommonModifier = new CommonModifier().clip(false).hitTestBehavior(HitTestMode.None);

  aboutToAppear(): void {
    if (this.inTopSubWindow && this.overlayVisible) {
      this.clearEnterTimer();
      this.enterTimer = setTimeout(() => {
        this.enterTimer = -1;
        if (this.overlayVisible) {
          this.subWinMountedVisible = true;
        }
      }, 16);
    }
  }

  aboutToDisappear(): void {
    this.clearEnterTimer();
  }

  private clearEnterTimer(): void {
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
  }

  private onOverlayVisibleChange(): void {
    if (!this.inTopSubWindow) {
      return;
    }
    this.clearEnterTimer();
    this.subWinMountedVisible = this.overlayVisible;
  }

  private isPillShown(): boolean {
    return this.inTopSubWindow ? this.subWinMountedVisible : this.inlineShown;
  }

  private effectiveIconTick(): number {
    return this.inTopSubWindow ? this.overlayIconTick : this.inlineIconTick;
  }

  private isToastGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassSheetOn);
  }

  private resolvedBottomMarginVp(): number {
    const sideRailActive: boolean = isShellSideRailActive(this.tabletNavMode, this.winWidthVp);
    const normalizedDockOffset: number = normalizeDockBottomOffset(this.dockBottomOffsetVp);
    return resolveGlassToastBottomOffsetVp(
      this.bottomInset,
      normalizedDockOffset,
      sideRailActive,
      this.keyboardHeightVp
    );
  }

  private glyphRes(): Resource {
    if (this.toastKind === 'ok') {
      return $r('sys.symbol.checkmark_circle_fill');
    }
    if (this.toastKind === 'err') {
      return $r('sys.symbol.exclamationmark_circle_fill');
    }
    return $r('sys.symbol.info_circle_fill');
  }

  private glyphColor(): string {
    if (this.toastKind === 'ok') {
      return Tokens.ok;
    }
    if (this.toastKind === 'err') {
      return Tokens.err;
    }
    return this.accentRev >= 0 ? Tokens.accent : Tokens.accent;
  }

  @Builder
  toastPillTabBar() {
    Stack({ alignContent: Alignment.Bottom }) {
      Row({ space: 8 }) {
        SymbolGlyph(this.glyphRes())
          .fontSize(17)
          .maxFontScale(1.15)
          .fontColor([this.glyphColor()])
          .flexShrink(0)
          .symbolEffect(Motion.bounceEffect(EffectDirection.UP), this.effectiveIconTick())

        Text(this.toastText)
          .id('glass_toast_text')
          .fontSize(Tokens.fsBody)
          .maxFontScale(1.22)
          .fontWeight(FontWeight.Medium)
          .fontColor(Mat.floatingFg(this.isToastGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ minWidth: 0 })
          .flexShrink(1)
      }
      .id('glass_toast_pill')
      .constraintSize({ maxWidth: Math.max(220, Math.min(340, this.winWidthVp - 32)) })
      .padding({ left: 15, right: 17, top: 10, bottom: 10 })
      .borderRadius(Tokens.rPill)
      .backgroundColor(Mat.floatingBg(this.isToastGlassOn(), true, this.themeDark, this.materialQuality))
      .backgroundEffect(Mat.floatingEffect(this.isToastGlassOn(), true, true, this.themeDark, this.materialQuality, this.glassStrength))
      .border(Mat.floatingBorder(this.isToastGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .shadow(Mat.floatingShadow(this.isToastGlassOn(), true, this.themeDark, this.materialQuality))
      .systemMaterial(Mat.capsule(this.isToastGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode))
      .alignItems(VerticalAlign.Center)
      .hitTestBehavior(HitTestMode.None)
    }
    .width('100%')
    .height('100%')
    .clip(false)
    .backgroundColor(Color.Transparent)
    .hitTestBehavior(HitTestMode.None)
  }

  build() {
    Column() {
      Blank()
      if (this.isPillShown() && this.toastText !== '') {
        Tabs({ barPosition: BarPosition.End, barModifier: this.toastBarModifier }) {
          TabContent() {
            Column()
              .width('100%')
              .height('100%')
              .backgroundColor(Color.Transparent)
              .hitTestBehavior(HitTestMode.None)
          }
          .tabBar(this.toastPillTabBar())
        }
        .vertical(false)
        .scrollable(false)
        .barOverlap(true)
        .barBackgroundColor(Color.Transparent)
        .barBackgroundBlurStyle(BlurStyle.NONE)
        .barWidth('100%')
        .barHeight('100%')
        .divider(null)
        .width('100%')
        .height(GLASS_TOAST_CONTAINER_HEIGHT_VP)
        .clip(false)
        .expandSafeArea([], [])
        .backgroundColor(Color.Transparent)
        .hitTestBehavior(HitTestMode.None)
        .margin({ bottom: this.resolvedBottomMarginVp() })
        .transition(
          TransitionEffect.asymmetric(
            TransitionEffect.OPACITY.animation(Motion.fadeOpts(160, this.animationSpeed))
              .combine(TransitionEffect.scale({ x: 0.86, y: 0.86 }).animation(Motion.flagshipSnappy(0, this.animationSpeed)))
              .combine(TransitionEffect.translate({ y: 20 }).animation(Motion.flagshipSnappy(0, this.animationSpeed))),
            TransitionEffect.OPACITY.animation(Motion.fadeOpts(150, this.animationSpeed))
              .combine(TransitionEffect.scale({ x: 0.92, y: 0.92 }).animation(Motion.fadeOpts(150, this.animationSpeed)))
              .combine(TransitionEffect.translate({ y: 12 }).animation(Motion.fadeOpts(150, this.animationSpeed)))
          )
        )
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(Color.Transparent)
    .clip(false)
    .hitTestBehavior(HitTestMode.None)
  }
}

/**
 * 旗舰液态玻璃悬浮弹簧 Toast 宿主：
 * - 主宿主（inlineFallbackOnly = false，唯一挂载于 Index 顶层）全权管理非聚焦、非触控顶层子窗；
 *   空闲态保持 0x0 且销毁子窗，严格满足鸿蒙 AceSecurityComponent（PasteButton）零透明覆盖合规校验；
 * - 从属兜底宿主（inlineFallbackOnly = true，供 bindContentCover 模态预览等容器按需挂载）不创建子窗、
 *   不争抢 GlassToastWindowRegistry，仅在主宿主子窗异常降级为内联渲染时同步镜像展示，杜绝重复子窗竞态。
 */
@Component
export struct GlassToastHost {
  @Prop inlineFallbackOnly: boolean = false;

  @StorageLink('glassToastSeq') @Watch('onToastSeq') toastSeq: number = 0;
  @StorageLink('glassToastText') toastText: string = '';
  @StorageLink('glassToastDur') toastDur: number = 1800;
  @StorageLink(GLASS_TOAST_INLINE_FALLBACK_KEY) globalInlineFallback: boolean = false;
  @StorageLink(GLASS_TOAST_ICON_TICK_KEY) globalInlineIconTick: number = 0;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;

  @State private fallbackShown: boolean = false;
  @State private fallbackIconTick: number = 0;

  private readonly overlayState: GlassToastOverlayState = createGlassToastOverlayState();
  private activeSubWin: window.Window | null = null;
  private hideTimer: number = -1;
  private exitTimer: number = -1;
  private deferOpenTimer: number = -1;
  private overlayIconTick: number = 0;
  private readonly cleanupHook: () => void = () => {
    this.teardownActiveSubWindow();
  };

  aboutToAppear(): void {
    if (!this.inlineFallbackOnly) {
      AppStorage.setOrCreate(GLASS_TOAST_INLINE_FALLBACK_KEY, false);
      GlassToastWindowRegistry.register(this.cleanupHook);
    }
  }

  aboutToDisappear(): void {
    if (!this.inlineFallbackOnly) {
      GlassToastWindowRegistry.unregister(this.cleanupHook);
      this.teardownActiveSubWindow();
    }
  }

  private teardownActiveSubWindow(): void {
    this.clearTimers();
    const subWin: window.Window | null = this.activeSubWin;
    this.activeSubWin = null;
    resetGlassToastOverlayState(this.overlayState);
    AppStorage.setOrCreate(GLASS_TOAST_OVERLAY_VISIBLE_KEY, false);
    AppStorage.setOrCreate(GLASS_TOAST_INLINE_FALLBACK_KEY, false);
    this.fallbackShown = false;
    if (subWin !== null) {
      this.destroyWindowSafely(subWin);
    }
  }

  private clearHideTimer(): void {
    if (this.hideTimer >= 0) {
      clearTimeout(this.hideTimer);
      this.hideTimer = -1;
    }
  }

  private clearExitTimer(): void {
    if (this.exitTimer >= 0) {
      clearTimeout(this.exitTimer);
      this.exitTimer = -1;
    }
  }

  private clearTimers(): void {
    this.clearHideTimer();
    this.clearExitTimer();
    if (this.deferOpenTimer >= 0) {
      clearTimeout(this.deferOpenTimer);
      this.deferOpenTimer = -1;
    }
  }

  private syncKeyboardHeightSnapshot(): void {
    let kbVp: number = 0;
    const mainWin: window.Window | null = AppCtx.windowOrNull();
    if (mainWin !== null) {
      try {
        const kbArea: window.AvoidArea = mainWin.getWindowAvoidArea(window.AvoidAreaType.TYPE_KEYBOARD);
        if (kbArea !== undefined && kbArea.bottomRect !== undefined && kbArea.bottomRect.height > 0) {
          kbVp = AppCtx.px2vp(kbArea.bottomRect.height);
        }
      } catch (_ekb) {
      }
    }
    AppStorage.setOrCreate(GLASS_TOAST_KEYBOARD_HEIGHT_KEY, kbVp);
  }

  private bumpIconTick(): void {
    this.overlayIconTick += 1;
    AppStorage.setOrCreate(GLASS_TOAST_ICON_TICK_KEY, this.overlayIconTick);
  }

  private armHideTimer(seq: number): void {
    this.clearHideTimer();
    const dur: number = normalizeGlassToastDurationMs(this.toastDur);
    this.hideTimer = setTimeout(() => {
      this.hideTimer = -1;
      if (this.overlayState.fallbackInline) {
        if (seq === this.overlayState.activeSeq) {
          this.overlayState.activeSeq = 0;
          this.overlayState.fallbackInline = false;
          this.fallbackShown = false;
          AppStorage.setOrCreate(GLASS_TOAST_INLINE_FALLBACK_KEY, false);
        }
        return;
      }
      const action: GlassToastOverlayAction = onGlassToastHideTimeout(this.overlayState, seq);
      if (action === 'begin_exit_anim') {
        this.beginOverlayExit(this.overlayState.sessionGen);
      }
    }, dur);
  }

  private beginOverlayExit(gen: number): void {
    this.clearExitTimer();
    AppStorage.setOrCreate(GLASS_TOAST_OVERLAY_VISIBLE_KEY, false);
    const settleMs: number = resolveGlassToastExitSettleMs(this.animationSpeed);
    this.exitTimer = setTimeout(() => {
      this.exitTimer = -1;
      const action: GlassToastOverlayAction = onGlassToastExitAnimFinished(this.overlayState, gen);
      if (action === 'close_native') {
        this.closeActiveSubWindow(gen);
      }
    }, settleMs);
  }

  private destroyWindowSafely(subWin: window.Window): void {
    try {
      void subWin.destroyWindow().catch((_err: BusinessError) => {
      });
    } catch (_e) {
    }
  }

  private closeActiveSubWindow(gen: number): void {
    const subWin: window.Window | null = this.activeSubWin;
    this.activeSubWin = null;
    if (subWin === null) {
      this.finishCloseSession(gen);
      return;
    }
    try {
      subWin.destroyWindow().then(() => {
        this.finishCloseSession(gen);
      }).catch((_err: BusinessError) => {
        this.finishCloseSession(gen);
      });
    } catch (_e) {
      this.finishCloseSession(gen);
    }
  }

  private finishCloseSession(gen: number): void {
    const nextAction: GlassToastOverlayAction = onGlassToastCloseFinished(this.overlayState, gen);
    if (nextAction === 'open_new' && this.toastText !== '' && this.toastSeq > 0) {
      this.openTopSubWindow(this.overlayState.sessionGen, this.toastSeq);
    }
  }

  private activateInlineFallback(seq: number): void {
    this.fallbackIconTick += 1;
    this.fallbackShown = true;
    AppStorage.setOrCreate(GLASS_TOAST_ICON_TICK_KEY, this.fallbackIconTick);
    AppStorage.setOrCreate(GLASS_TOAST_INLINE_FALLBACK_KEY, true);
    this.armHideTimer(seq);
  }

  private async createAndShowSubWindow(gen: number): Promise<window.Window | null> {
    const stage: window.WindowStage | null = AppCtx.windowStageOrNull();
    if (stage === null) {
      hilog.warn(0x0000, TOAST_LOG_TAG, 'GlassToast subWin skipped: windowStage is null');
      return null;
    }
    const winName: string = 'balabala_glass_toast_' + String(gen);
    let subWin: window.Window | null = null;
    try {
      const subOpts: window.SubWindowOptions = {
        title: 'toast',
        decorEnabled: false,
        isModal: false,
        zLevel: GLASS_TOAST_SUBWINDOW_ZLEVEL
      };
      subWin = await stage.createSubWindowWithOptions(winName, subOpts);
    } catch (eOpt) {
      const beOpt: BusinessError = eOpt as BusinessError;
      hilog.warn(0x0000, TOAST_LOG_TAG, 'GlassToast createSubWindowWithOptions fallback code=%{public}d msg=%{public}s',
        beOpt.code ?? -1, String(beOpt.message ?? eOpt));
      try {
        subWin = await stage.createSubWindow(winName);
      } catch (eBase) {
        const beBase: BusinessError = eBase as BusinessError;
        hilog.warn(0x0000, TOAST_LOG_TAG, 'GlassToast createSubWindow failed code=%{public}d msg=%{public}s',
          beBase.code ?? -1, String(beBase.message ?? eBase));
        return null;
      }
    }
    if (subWin === null) {
      hilog.warn(0x0000, TOAST_LOG_TAG, 'GlassToast subWin is null after create');
      return null;
    }

    // 必须在 showWindow 前设置不可获焦 + 不可触控，从 WindowManager 底层 100% 透传返回键、输入法焦点与一切手势
    try {
      await subWin.setWindowFocusable(false);
    } catch (ef) {
      const bef: BusinessError = ef as BusinessError;
      hilog.warn(0x0000, TOAST_LOG_TAG, 'GlassToast setWindowFocusable failed code=%{public}d', bef.code ?? -1);
    }
    try {
      await subWin.setWindowTouchable(false);
    } catch (et) {
      const bet: BusinessError = et as BusinessError;
      hilog.warn(0x0000, TOAST_LOG_TAG, 'GlassToast setWindowTouchable failed code=%{public}d', bet.code ?? -1);
    }
    try {
      await subWin.setWindowLayoutFullScreen(true);
    } catch (_efull) {
    }

    let followed: boolean = false;
    try {
      await subWin.setFollowParentWindowLayoutEnabled(true);
      followed = true;
    } catch (_efollow) {
      followed = false;
    }
    if (!followed) {
      const mainWin: window.Window | null = AppCtx.windowOrNull();
      if (mainWin !== null) {
        try {
          const rect: window.Rect = mainWin.getWindowProperties().windowRect;
          if (rect.width > 0 && rect.height > 0) {
            await subWin.moveWindowTo(rect.left, rect.top);
            await subWin.resize(rect.width, rect.height);
          }
        } catch (_erect) {
        }
      }
    }

    try {
      await subWin.setUIContent(GLASS_TOAST_SUBWINDOW_PAGE);
    } catch (eui) {
      const beui: BusinessError = eui as BusinessError;
      hilog.warn(0x0000, TOAST_LOG_TAG, 'GlassToast setUIContent failed code=%{public}d msg=%{public}s',
        beui.code ?? -1, String(beui.message ?? eui));
      this.destroyWindowSafely(subWin);
      return null;
    }
    try {
      subWin.setWindowBackgroundColor('#00000000');
    } catch (_ebg) {
    }

    if (gen !== this.overlayState.sessionGen || this.overlayState.activeSeq <= 0) {
      this.destroyWindowSafely(subWin);
      return null;
    }

    try {
      await subWin.showWindow({ focusOnShow: false });
    } catch (_eshow) {
      try {
        await subWin.showWindow();
      } catch (eshow2) {
        const bes: BusinessError = eshow2 as BusinessError;
        hilog.warn(0x0000, TOAST_LOG_TAG, 'GlassToast showWindow failed code=%{public}d msg=%{public}s',
          bes.code ?? -1, String(bes.message ?? eshow2));
        this.destroyWindowSafely(subWin);
        return null;
      }
    }
    hilog.info(0x0000, TOAST_LOG_TAG, 'GlassToast subWin shown gen=%{public}d followed=%{public}d',
      gen, followed ? 1 : 0);
    return subWin;
  }

  private launchTopSubWindowNow(gen: number, seq: number): void {
    if (gen !== this.overlayState.sessionGen || this.overlayState.activeSeq <= 0 || this.toastText === '') {
      return;
    }
    const effectiveSeq: number = this.overlayState.activeSeq > 0 ? this.overlayState.activeSeq : seq;
    this.fallbackShown = false;
    AppStorage.setOrCreate(GLASS_TOAST_INLINE_FALLBACK_KEY, false);
    this.syncKeyboardHeightSnapshot();
    this.bumpIconTick();
    AppStorage.setOrCreate(GLASS_TOAST_OVERLAY_VISIBLE_KEY, true);
    this.armHideTimer(effectiveSeq);

    void this.createAndShowSubWindow(gen).then((subWin: window.Window | null) => {
      if (subWin === null) {
        AppStorage.setOrCreate(GLASS_TOAST_OVERLAY_VISIBLE_KEY, false);
        const failAction: GlassToastOverlayAction = onGlassToastOpenFailed(this.overlayState, gen);
        if (failAction === 'fallback_inline') {
          this.activateInlineFallback(this.toastSeq);
        }
        return;
      }
      const resAction: GlassToastOverlayAction = onGlassToastOpenResolved(this.overlayState, gen);
      if (resAction === 'close_native') {
        try {
          subWin.destroyWindow().then(() => {
            if (gen === this.overlayState.sessionGen) {
              this.finishCloseSession(gen);
            }
          }).catch((_err: BusinessError) => {
            if (gen === this.overlayState.sessionGen) {
              this.finishCloseSession(gen);
            }
          });
        } catch (_ed) {
          if (gen === this.overlayState.sessionGen) {
            this.finishCloseSession(gen);
          }
        }
        return;
      }
      this.activeSubWin = subWin;
    }).catch((_err: BusinessError) => {
      AppStorage.setOrCreate(GLASS_TOAST_OVERLAY_VISIBLE_KEY, false);
      const failAction: GlassToastOverlayAction = onGlassToastOpenFailed(this.overlayState, gen);
      if (failAction === 'fallback_inline') {
        this.activateInlineFallback(this.toastSeq);
      }
    });
  }

  private openTopSubWindow(gen: number, seq: number): void {
    // 导航/一镜到底动画进行中时避让冷创建顶层子窗（createSubWindow + setUIContent），消除退场首帧 180ms 阻塞
    if (shouldDeferGlassToastSubWindowForTransition(
      Motion.isTransitionPriorityActive(),
      HeroTransition.isNavTransitionInFlight(),
      this.activeSubWin !== null
    )) {
      this.fallbackShown = false;
      AppStorage.setOrCreate(GLASS_TOAST_INLINE_FALLBACK_KEY, false);
      void Motion.awaitTransitionSettle(GLASS_TOAST_TRANSITION_DEFER_MAX_MS).then(() => {
        if (gen !== this.overlayState.sessionGen || this.overlayState.activeSeq <= 0) {
          return;
        }
        if (this.deferOpenTimer >= 0) {
          clearTimeout(this.deferOpenTimer);
        }
        this.deferOpenTimer = setTimeout(() => {
          this.deferOpenTimer = -1;
          if (gen !== this.overlayState.sessionGen || this.overlayState.activeSeq <= 0) {
            return;
          }
          this.launchTopSubWindowNow(gen, this.overlayState.activeSeq);
        }, GLASS_TOAST_POST_SETTLE_YIELD_MS);
      });
      return;
    }
    this.launchTopSubWindowNow(gen, seq);
  }

  private onToastSeq(): void {
    if (this.inlineFallbackOnly) {
      return;
    }
    const seq: number = this.toastSeq;
    const text: string = this.toastText;
    const action: GlassToastOverlayAction = onGlassToastRequest(this.overlayState, seq, text);

    if (seq <= 0 || text === '') {
      this.clearHideTimer();
      this.fallbackShown = false;
      AppStorage.setOrCreate(GLASS_TOAST_INLINE_FALLBACK_KEY, false);
      if (action === 'begin_exit_anim') {
        this.beginOverlayExit(this.overlayState.sessionGen);
      } else {
        AppStorage.setOrCreate(GLASS_TOAST_OVERLAY_VISIBLE_KEY, false);
      }
      return;
    }

    if (action === 'open_new') {
      this.clearExitTimer();
      this.openTopSubWindow(this.overlayState.sessionGen, seq);
      return;
    }

    if (action === 'refresh_open' || action === 'cancel_exit_and_refresh') {
      this.clearExitTimer();
      this.fallbackShown = false;
      AppStorage.setOrCreate(GLASS_TOAST_INLINE_FALLBACK_KEY, false);
      this.syncKeyboardHeightSnapshot();
      this.bumpIconTick();
      AppStorage.setOrCreate(GLASS_TOAST_OVERLAY_VISIBLE_KEY, true);
      this.armHideTimer(seq);
      return;
    }

    if (action === 'queue_reopen') {
      this.clearTimers();
      this.fallbackShown = false;
      AppStorage.setOrCreate(GLASS_TOAST_INLINE_FALLBACK_KEY, false);
    }
  }

  build() {
    if (this.inlineFallbackOnly) {
      if (this.globalInlineFallback && this.toastText !== '') {
        GlassToastPillView({
          inTopSubWindow: false,
          inlineShown: true,
          inlineIconTick: this.globalInlineIconTick
        })
      } else {
        Column()
          .width(0)
          .height(0)
          .hitTestBehavior(HitTestMode.None)
      }
    } else if (this.fallbackShown && this.toastText !== '') {
      GlassToastPillView({
        inTopSubWindow: false,
        inlineShown: this.fallbackShown,
        inlineIconTick: this.fallbackIconTick
      })
    } else {
      Column()
        .width(0)
        .height(0)
        .hitTestBehavior(HitTestMode.None)
    }
  }
}
