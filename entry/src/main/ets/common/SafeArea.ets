import preferences from '@ohos.data.preferences';
import { common } from '@kit.AbilityKit';
import { KeyboardAvoidMode, UIContext, window } from '@kit.ArkUI';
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
    const topVp: number = rawTop <= 0 ? 40 : Math.min(72, Math.max(28, Math.ceil(rawTop)));

    const sysBot: number = SafeArea.bottomPxOf(win, window.AvoidAreaType.TYPE_SYSTEM);
    const navBot: number = SafeArea.bottomPxOf(win, window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
    const rawBot: number = SafeArea.toVp(win, Math.max(sysBot, navBot));
    const botVp: number = rawBot <= 0 ? 20 : Math.min(44, Math.max(12, Math.ceil(rawBot)));

    AppStorage.setOrCreate('topInset', topVp);
    AppStorage.setOrCreate('bottomInset', botVp);
    SafeArea.persistInsets(topVp, botVp);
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
    const contentColor: string = effectiveDark ? '#FFFFFF' : '#18191C';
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

  /** 播放页全屏/竖屏切换：隐藏/恢复状态栏，支持横屏全屏与竖屏视频原向全屏 */
  static async setFullscreenPlayer(fullscreen: boolean, portraitVideo: boolean = false): Promise<void> {
    if (SafeArea.mainWin === null) {
      return;
    }
    try {
      const targetOrient: window.Orientation = fullscreen
        ? (portraitVideo ? window.Orientation.USER_ROTATION_PORTRAIT : window.Orientation.USER_ROTATION_LANDSCAPE)
        : window.Orientation.USER_ROTATION_PORTRAIT;
      await SafeArea.mainWin.setPreferredOrientation(targetOrient);
      await SafeArea.mainWin.setWindowSystemBarEnable(fullscreen ? [] : ['status']);
      await SafeArea.mainWin.setWindowKeepScreenOn(fullscreen);
      if (!fullscreen) {
        await SafeArea.syncSystemBarAsync(SafeArea.lastDark, SafeArea.lastBg, true);
      }
    } catch (_e) {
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
