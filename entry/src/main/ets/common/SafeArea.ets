import preferences from '@ohos.data.preferences';
import { common } from '@kit.AbilityKit';
import { deviceInfo, settings } from '@kit.BasicServicesKit';
import { display, KeyboardAvoidMode, UIContext, window } from '@kit.ArkUI';
import { hdrCapability } from '@kit.ArkGraphics2D';
import { AppCtx } from './AppCtx';

const INSET_PREF_STORE: string = 'balabala_cfg';

/**
 * 窗口安全区、系统栏前景色、全屏横屏播放控制与软键盘避让管理。
 */
export class SafeArea {
  private static mainWin: window.Window | null = null;
  private static avoidBound: boolean = false;
  private static hasPendingBar: boolean = false;
  private static lastDark: boolean = false;
  private static lastBg: string = '#F4F6F9';
  private static barApplied: boolean = false;
  private static appliedBarDark: boolean = false;
  private static appliedBarBg: string = '';
  private static darkTokenSeq: number = 0;
  private static activeDarkTokens: Set<string> = new Set<string>();
  private static wideGamutActive: boolean = false;
  private static wideGamutTokens: Set<string> = new Set<string>();
  private static fullscreenReqSeq: number = 0;
  private static forcedLandscapeFromLargePortrait: boolean = false;
  private static playerPortraitLocked: boolean = false;

  /** 检测当前屏幕是否支持视频 HDR（HLG / HDR10 / HDR Vivid），异常或虚拟屏安全回退 false */
  static isDisplayHdrSupported(): boolean {
    try {
      const disp: display.Display = display.getDefaultDisplaySync();
      const formats: Array<hdrCapability.HDRFormat> = disp.hdrFormats;
      if (Array.isArray(formats)) {
        for (let i = 0; i < formats.length; i++) {
          const fmt: hdrCapability.HDRFormat = formats[i];
          if (fmt === hdrCapability.HDRFormat.VIDEO_HLG ||
            fmt === hdrCapability.HDRFormat.VIDEO_HDR10 ||
            fmt === hdrCapability.HDRFormat.VIDEO_HDR_VIVID) {
            return true;
          }
        }
      }
    } catch (_e) {
    }
    return false;
  }

  static enterWideGamut(token: string): void {
    if (token !== '') {
      SafeArea.wideGamutTokens.add(token);
    }
    void SafeArea.syncWideGamutAsync();
  }

  static leaveWideGamut(token: string): void {
    if (token !== '') {
      SafeArea.wideGamutTokens.delete(token);
    }
    void SafeArea.syncWideGamutAsync();
  }

  private static async syncWideGamutAsync(): Promise<void> {
    if (SafeArea.mainWin === null) {
      return;
    }
    const wantWide: boolean = SafeArea.wideGamutTokens.size > 0;
    if (wantWide === SafeArea.wideGamutActive) {
      return;
    }
    try {
      if (wantWide) {
        const supported: boolean = await SafeArea.mainWin.isWindowSupportWideGamut();
        if (!supported) {
          return;
        }
        await SafeArea.mainWin.setWindowColorSpace(window.ColorSpace.WIDE_GAMUT);
        SafeArea.wideGamutActive = true;
      } else {
        await SafeArea.mainWin.setWindowColorSpace(window.ColorSpace.DEFAULT);
        SafeArea.wideGamutActive = false;
      }
    } catch (_e) {
    }
  }

  static newDarkToken(prefix: string): string {
    SafeArea.darkTokenSeq += 1;
    return prefix + '_' + SafeArea.darkTokenSeq;
  }

  static isInDarkSurface(): boolean {
    return SafeArea.activeDarkTokens.size > 0;
  }

  static enterDarkSurface(token: string): void {
    if (token !== '') {
      SafeArea.activeDarkTokens.add(token);
    }
    SafeArea.syncSystemBar(true, '#000000', true);
  }

  static leaveDarkSurface(token: string, fallbackDark: boolean, fallbackBg: string): void {
    if (token !== '') {
      SafeArea.activeDarkTokens.delete(token);
    }
    if (SafeArea.activeDarkTokens.size > 0) {
      SafeArea.syncSystemBar(true, '#000000', true);
    } else {
      SafeArea.syncSystemBar(fallbackDark, fallbackBg, true);
    }
  }

  static preloadSavedInsets(ctx: common.UIAbilityContext): void {
    try {
      const p: preferences.Preferences = preferences.getPreferencesSync(ctx, { name: INSET_PREF_STORE });
      const topRaw: number = Number(p.getSync('lastTopInset', '0') as string);
      const botRaw: number = Number(p.getSync('lastBottomInset', '0') as string);
      if (Number.isFinite(topRaw) && topRaw >= 28 && topRaw <= 72) {
        AppStorage.setOrCreate('topInset', Math.ceil(topRaw));
      }
      if (Number.isFinite(botRaw) && botRaw >= 12 && botRaw <= 44) {
        AppStorage.setOrCreate('bottomInset', Math.ceil(botRaw));
      }
    } catch (_e) {
    }
  }

  private static persistInsets(topVp: number, bottomVp: number): void {
    try {
      const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
      if (ctx === null) {
        return;
      }
      const p: preferences.Preferences = preferences.getPreferencesSync(ctx, { name: INSET_PREF_STORE });
      const prevTop: string = p.getSync('lastTopInset', '') as string;
      const prevBot: string = p.getSync('lastBottomInset', '') as string;
      const nextTop: string = String(topVp);
      const nextBot: string = String(bottomVp);
      if (prevTop !== nextTop || prevBot !== nextBot) {
        p.putSync('lastTopInset', nextTop);
        p.putSync('lastBottomInset', nextBot);
        void p.flush();
      }
    } catch (_e) {
    }
  }

  private static readonly onAvoidChange: (opts: window.AvoidAreaOptions) => void =
    (opts: window.AvoidAreaOptions): void => {
      if (SafeArea.mainWin === null) {
        return;
      }
      if (opts.type === window.AvoidAreaType.TYPE_SYSTEM ||
        opts.type === window.AvoidAreaType.TYPE_CUTOUT ||
        opts.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
        SafeArea.refreshInsets(SafeArea.mainWin);
      }
    };

  private static toVp(win: window.Window, px: number): number {
    if (px <= 0) {
      return 0;
    }
    try {
      const uiCtx: UIContext = win.getUIContext();
      if (uiCtx !== undefined && uiCtx !== null) {
        const v: number = uiCtx.px2vp(px);
        if (Number.isFinite(v) && v > 0) {
          return Math.ceil(v);
        }
      }
    } catch (_e) {
    }
    const fallback: number = AppCtx.px2vp(px);
    return fallback > 0 ? Math.ceil(fallback) : Math.ceil(px / 3.25);
  }

  private static topPxOf(win: window.Window, kind: window.AvoidAreaType): number {
    try {
      const area: window.AvoidArea = win.getWindowAvoidArea(kind);
      if (area === undefined || area.topRect === undefined || area.topRect.height <= 0) {
        return 0;
      }
      return area.topRect.top + area.topRect.height;
    } catch (_e) {
      return 0;
    }
  }

  private static bottomPxOf(win: window.Window, kind: window.AvoidAreaType): number {
    try {
      const area: window.AvoidArea = win.getWindowAvoidArea(kind);
      if (area === undefined || area.bottomRect === undefined || area.bottomRect.height <= 0) {
        return 0;
      }
      return area.bottomRect.height;
    } catch (_e) {
      return 0;
    }
  }

  static refreshInsets(win: window.Window): void {
    const sysTop: number = SafeArea.topPxOf(win, window.AvoidAreaType.TYPE_SYSTEM);
    const cutTop: number = SafeArea.topPxOf(win, window.AvoidAreaType.TYPE_CUTOUT);
    const rawTop: number = SafeArea.toVp(win, Math.max(sysTop, cutTop));
    const prevTop: number | undefined = AppStorage.get<number>('topInset');
    const safePrevTop: number = prevTop !== undefined && Number.isFinite(prevTop) && prevTop >= 28 && prevTop <= 72
      ? Math.ceil(prevTop)
      : 40;
    const topVp: number = rawTop <= 0 ? safePrevTop : Math.min(72, Math.max(28, Math.ceil(rawTop)));

    const sysBot: number = SafeArea.bottomPxOf(win, window.AvoidAreaType.TYPE_SYSTEM);
    const navBot: number = SafeArea.bottomPxOf(win, window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
    const rawBot: number = SafeArea.toVp(win, Math.max(sysBot, navBot));
    const prevBot: number | undefined = AppStorage.get<number>('bottomInset');
    const safePrevBot: number = prevBot !== undefined && Number.isFinite(prevBot) && prevBot >= 12 && prevBot <= 44
      ? Math.ceil(prevBot)
      : 20;
    const botVp: number = rawBot <= 0 ? safePrevBot : Math.min(44, Math.max(12, Math.ceil(rawBot)));

    AppStorage.setOrCreate('topInset', topVp);
    AppStorage.setOrCreate('bottomInset', botVp);
    if (rawTop > 0 || rawBot > 0) {
      SafeArea.persistInsets(topVp, botVp);
    }
  }

  static refreshCurrentInsets(): void {
    if (SafeArea.mainWin !== null) {
      SafeArea.refreshInsets(SafeArea.mainWin);
    }
  }

  static attach(win: window.Window): void {
    if (SafeArea.mainWin !== null && SafeArea.mainWin !== win && SafeArea.avoidBound) {
      try {
        SafeArea.mainWin.off('avoidAreaChange', SafeArea.onAvoidChange);
      } catch (_e) {
      }
      SafeArea.avoidBound = false;
    }
    SafeArea.mainWin = win;
    SafeArea.refreshInsets(win);
    if (!SafeArea.avoidBound) {
      try {
        win.on('avoidAreaChange', SafeArea.onAvoidChange);
        SafeArea.avoidBound = true;
      } catch (_e) {
      }
    }
    if (SafeArea.hasPendingBar) {
      SafeArea.syncSystemBar(SafeArea.lastDark, SafeArea.lastBg);
    }
    if (SafeArea.wideGamutTokens.size > 0) {
      void SafeArea.syncWideGamutAsync();
    }
  }

  static detach(): void {
    if (SafeArea.mainWin !== null && SafeArea.avoidBound) {
      try {
        SafeArea.mainWin.off('avoidAreaChange', SafeArea.onAvoidChange);
      } catch (_e) {
      }
      SafeArea.avoidBound = false;
    }
    SafeArea.barApplied = false;
    SafeArea.wideGamutActive = false;
    SafeArea.forcedLandscapeFromLargePortrait = false;
    SafeArea.playerPortraitLocked = false;
    SafeArea.fullscreenReqSeq += 1;
    SafeArea.mainWin = null;
  }

  static syncSystemBar(dark: boolean, bg: string = '', force: boolean = false): void {
    void SafeArea.syncSystemBarAsync(dark, bg, force);
  }

  static async syncSystemBarAsync(dark: boolean, bg: string = '', force: boolean = false): Promise<void> {
    const effectiveDark: boolean = SafeArea.activeDarkTokens.size > 0 ? true : dark;
    const effectiveBg: string = SafeArea.activeDarkTokens.size > 0 ? '#000000' : bg;
    SafeArea.lastDark = effectiveDark;
    if (effectiveBg !== '') {
      SafeArea.lastBg = effectiveBg;
    }
    SafeArea.hasPendingBar = true;
    if (SafeArea.mainWin === null) {
      return;
    }
    if (!force && SafeArea.barApplied && SafeArea.appliedBarDark === effectiveDark && SafeArea.appliedBarBg === SafeArea.lastBg) {
      return;
    }
    SafeArea.barApplied = true;
    SafeArea.appliedBarDark = effectiveDark;
    SafeArea.appliedBarBg = SafeArea.lastBg;
    const contentColor: string = effectiveDark ? '#FFFFFF' : '#000000';
    const props: window.SystemBarProperties = {
      statusBarColor: '#00000000',
      statusBarContentColor: contentColor,
      isStatusBarLightIcon: effectiveDark,
      navigationBarColor: '#00000000',
      navigationBarContentColor: contentColor,
      isNavigationBarLightIcon: effectiveDark
    };
    try {
      await SafeArea.mainWin.setWindowSystemBarProperties(props);
    } catch (_e) {
      SafeArea.barApplied = false;
    }
  }

  /** 判定当前是否为平板 / 2in1 / 展开态大屏折叠机等自由横竖屏形态 */
  static isLargeScreenFormFactor(): boolean {
    let devType: string = '';
    try {
      devType = deviceInfo.deviceType;
      if (devType === 'tablet' || devType === '2in1') {
        return true;
      }
    } catch (_e) {
    }
    try {
      if (devType === 'phone' && !display.isFoldable()) {
        return false;
      }
      const disp: display.Display = display.getDefaultDisplaySync();
      const density: number = disp.densityPixels;
      if (density > 0 && disp.width > 0 && disp.height > 0) {
        const shortEdgeVp: number = Math.min(disp.width, disp.height) / density;
        if (shortEdgeVp >= 600) {
          return true;
        }
      }
    } catch (_e) {
    }
    return false;
  }

  /** 判定当前主窗口是否处于自由多窗 / 分屏 / 桌面最大化模式（系统接管窗口方向） */
  private static isMultiWindowMode(win: window.Window): boolean {
    try {
      if (!canIUse('SystemCapability.Window.SessionManager')) {
        return false;
      }
      const status: window.WindowStatusType = win.getWindowStatus();
      return status === window.WindowStatusType.FLOATING ||
        status === window.WindowStatusType.SPLIT_SCREEN ||
        status === window.WindowStatusType.MAXIMIZE;
    } catch (_e) {
      return false;
    }
  }

  static isCurrentMultiWindow(): boolean {
    if (SafeArea.mainWin === null) {
      return false;
    }
    return SafeArea.isMultiWindowMode(SafeArea.mainWin);
  }

  private static isWindowLandscape(win: window.Window): boolean {
    try {
      const rect: window.Rect = win.getWindowProperties().windowRect;
      if (rect !== undefined && rect.width > 0 && rect.height > 0) {
        return rect.width > rect.height;
      }
    } catch (_e) {
    }
    const w: number = AppStorage.get<number>('winWidthVp') ?? 0;
    const h: number = AppStorage.get<number>('winHeightVp') ?? 0;
    return w > h && w > 0;
  }

  static isSystemRotationLocked(): boolean {
    try {
      const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
      if (ctx === null) {
        return false;
      }
      const val: string = settings.getValueSync(ctx, settings.general.ACCELEROMETER_ROTATION_STATUS, '1');
      return val === '0';
    } catch (_e) {
      return false;
    }
  }

  private static async applyOrientationIfNeeded(win: window.Window, target: window.Orientation): Promise<void> {
    if (target === window.Orientation.AUTO_ROTATION_RESTRICTED) {
      try {
        if (win.getPreferredOrientation() === window.Orientation.AUTO_ROTATION_RESTRICTED) {
          return;
        }
      } catch (_e) {
      }
    }
    try {
      await win.setPreferredOrientation(target);
    } catch (_e) {
    }
  }

  /** 手机端播放页根据「播放页自动旋转」开关同步窗口旋转策略（仅影响直板机/折叠外屏非多窗态） */
  static async syncPlayerAutoRotatePolicy(enabled: boolean, isFullscreen: boolean): Promise<void> {
    if (SafeArea.mainWin === null) {
      return;
    }
    const win: window.Window = SafeArea.mainWin;
    if (SafeArea.isLargeScreenFormFactor() || SafeArea.isMultiWindowMode(win)) {
      SafeArea.playerPortraitLocked = false;
      return;
    }
    if (isFullscreen) {
      return;
    }
    if (!enabled) {
      SafeArea.playerPortraitLocked = true;
      await SafeArea.applyOrientationIfNeeded(win, window.Orientation.PORTRAIT);
    } else if (SafeArea.playerPortraitLocked) {
      SafeArea.playerPortraitLocked = false;
      await SafeArea.applyOrientationIfNeeded(win, window.Orientation.AUTO_ROTATION_RESTRICTED);
    }
  }

  /** 离开播放页时释放手机端竖屏锁，恢复与 module.json5 一致的受控自动旋转 */
  static async releasePlayerPortraitLock(): Promise<void> {
    if (!SafeArea.playerPortraitLocked) {
      return;
    }
    SafeArea.playerPortraitLocked = false;
    if (SafeArea.mainWin === null) {
      return;
    }
    await SafeArea.applyOrientationIfNeeded(SafeArea.mainWin, window.Orientation.AUTO_ROTATION_RESTRICTED);
  }

  /** 全屏播放防误触锁屏：手机端锁屏时锁定当前屏幕方向，解锁后恢复受控自动旋转 */
  static async setPlayerScreenLockOrientation(locked: boolean, autoRotateEnabled: boolean = true, portraitFullscreen: boolean = false): Promise<void> {
    if (SafeArea.mainWin === null) {
      return;
    }
    const win: window.Window = SafeArea.mainWin;
    if (SafeArea.isLargeScreenFormFactor() || SafeArea.isMultiWindowMode(win)) {
      return;
    }
    if (locked) {
      await SafeArea.applyOrientationIfNeeded(win, window.Orientation.LOCKED);
      return;
    }
    if (autoRotateEnabled) {
      await SafeArea.applyOrientationIfNeeded(win, window.Orientation.AUTO_ROTATION_RESTRICTED);
    } else {
      await SafeArea.applyOrientationIfNeeded(
        win,
        portraitFullscreen ? window.Orientation.PORTRAIT : window.Orientation.AUTO_ROTATION_LANDSCAPE_RESTRICTED
      );
    }
  }

  /** 播放页全屏/窗口切换：隐藏/恢复状态栏，支持物理横竖屏无缝跟随与平板大屏自由旋转 */
  static async setFullscreenPlayer(
    fullscreen: boolean,
    portraitVideo: boolean = false,
    preserveOrientation: boolean = false,
    autoRotateEnabled: boolean = true
  ): Promise<void> {
    if (SafeArea.mainWin === null) {
      return;
    }
    const win: window.Window = SafeArea.mainWin;
    const reqSeq: number = ++SafeArea.fullscreenReqSeq;
    const isLargeScreen: boolean = SafeArea.isLargeScreenFormFactor();
    const isMultiWin: boolean = SafeArea.isMultiWindowMode(win);
    const isCurrentlyLandscape: boolean = SafeArea.isWindowLandscape(win);

    let targetOrient: window.Orientation | null = null;
    if (!preserveOrientation) {
      if (fullscreen) {
        SafeArea.playerPortraitLocked = false;
        if (isMultiWin) {
          SafeArea.forcedLandscapeFromLargePortrait = false;
        } else if (isLargeScreen) {
          if (isCurrentlyLandscape) {
            // 平板 / 展开大屏当前已是横屏：保持自由旋转策略，避免竖屏视频把横放平板强转竖屏
            SafeArea.forcedLandscapeFromLargePortrait = false;
            targetOrient = window.Orientation.AUTO_ROTATION_RESTRICTED;
          } else if (!portraitVideo) {
            // 平板 / 展开大屏当前竖屏播放横屏视频点击全屏：临时横置，记录以便旋转锁定时回正
            SafeArea.forcedLandscapeFromLargePortrait = true;
            targetOrient = window.Orientation.USER_ROTATION_LANDSCAPE;
          } else {
            SafeArea.forcedLandscapeFromLargePortrait = false;
            targetOrient = window.Orientation.AUTO_ROTATION_RESTRICTED;
          }
        } else {
          SafeArea.forcedLandscapeFromLargePortrait = false;
          if (autoRotateEnabled) {
            targetOrient = portraitVideo
              ? window.Orientation.USER_ROTATION_PORTRAIT
              : window.Orientation.USER_ROTATION_LANDSCAPE;
          } else {
            targetOrient = portraitVideo
              ? window.Orientation.PORTRAIT
              : window.Orientation.AUTO_ROTATION_LANDSCAPE_RESTRICTED;
          }
        }
      } else {
        const shouldRestorePortraitOnLarge: boolean = SafeArea.forcedLandscapeFromLargePortrait;
        SafeArea.forcedLandscapeFromLargePortrait = false;
        if (isMultiWin) {
          SafeArea.playerPortraitLocked = false;
          // 多窗模式仅恢复受控自动旋转，避免写入 USER_ROTATION_PORTRAIT 影响退出多窗后的方向
          targetOrient = window.Orientation.AUTO_ROTATION_RESTRICTED;
        } else if (isLargeScreen) {
          SafeArea.playerPortraitLocked = false;
          if (shouldRestorePortraitOnLarge && SafeArea.isSystemRotationLocked()) {
            // 仅当进入全屏前平板原本竖屏、系统开启旋转锁定且进入全屏时被主动横置，才回正竖屏
            targetOrient = window.Orientation.USER_ROTATION_PORTRAIT;
          } else {
            // 恢复与 module.json5 一致的受控自由旋转策略，横屏平板切回窗口模式保持横屏
            targetOrient = window.Orientation.AUTO_ROTATION_RESTRICTED;
          }
        } else if (!autoRotateEnabled) {
          SafeArea.playerPortraitLocked = true;
          targetOrient = window.Orientation.PORTRAIT;
        } else {
          SafeArea.playerPortraitLocked = false;
          targetOrient = window.Orientation.USER_ROTATION_PORTRAIT;
        }
      }
    } else if (fullscreen) {
      SafeArea.playerPortraitLocked = false;
    }

    if (targetOrient !== null) {
      try {
        await SafeArea.applyOrientationIfNeeded(win, targetOrient);
      } catch (_e) {
      }
    }
    if (reqSeq !== SafeArea.fullscreenReqSeq || SafeArea.mainWin !== win) {
      return;
    }
    try {
      await win.setWindowSystemBarEnable(fullscreen ? [] : ['status']);
    } catch (_e) {
    }
    if (reqSeq !== SafeArea.fullscreenReqSeq || SafeArea.mainWin !== win) {
      return;
    }
    try {
      await win.setWindowKeepScreenOn(fullscreen);
    } catch (_e) {
    }
    if (!fullscreen && reqSeq === SafeArea.fullscreenReqSeq && SafeArea.mainWin === win) {
      SafeArea.refreshInsets(win);
      await SafeArea.syncSystemBarAsync(SafeArea.lastDark, SafeArea.lastBg, true);
    }
  }

  static async setKeepScreenOn(on: boolean): Promise<void> {
    if (SafeArea.mainWin === null) {
      return;
    }
    try {
      await SafeArea.mainWin.setWindowKeepScreenOn(on);
    } catch (_e) {
    }
  }

  static getScreenBrightness(fallback: number = 0.5): number {
    if (SafeArea.mainWin === null) {
      return fallback;
    }
    try {
      const b: number = SafeArea.mainWin.getWindowProperties().brightness;
      if (Number.isFinite(b) && b >= 0 && b <= 1) {
        return b;
      }
    } catch (_e) {
    }
    return fallback;
  }

  static async setScreenBrightness(level: number): Promise<void> {
    if (SafeArea.mainWin === null) {
      return;
    }
    try {
      const clamped: number = level < 0 ? -1 : Math.min(1, Math.max(0.02, level));
      await SafeArea.mainWin.setWindowBrightness(clamped);
    } catch (_e) {
    }
  }

  static setKeyboardResize(win: window.Window): void {
    try {
      win.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
    } catch (_e) {
    }
  }
}
