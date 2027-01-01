import preferences from '@ohos.data.preferences';
import { ConfigurationConstant } from '@kit.AbilityKit';
import { ColorMetrics, window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppCtx } from './AppCtx';
import { Mat } from './Mat';
import { SafeArea } from './SafeArea';
import { StorageKeys } from './StorageKeys';
import { isThemePaletteSynced, normalizeAppearanceThemeMode, publishThemeAppearancePatch } from './ThemeAppearance';
import { ThemePalette, Tokens } from './Tokens';

export const THEME_AUTO: string = 'auto';
export const THEME_DARK: string = 'dark';
export const THEME_LIGHT: string = 'light';

const START_WIN_MODULE: string = 'entry';
const START_WIN_ABILITY: string = 'EntryAbility';
const START_WIN_PREF_STORE: string = 'balabala_cfg';
const START_WIN_OVERRIDE_KEY: string = 'startWinBgOverride';
const START_WIN_BG_LIGHT: string = '#F4F6F9';
const START_WIN_BG_DARK: string = '#0B0D12';
const START_WIN_BG_PURE_BLACK: string = '#000000';
const TAG: string = 'BalaTheme';

let applyingColorMode: boolean = false;
let hasAppliedTheme: boolean = false;
let lastAppliedMode: string = '';
let lastAppliedDark: boolean = false;
let lastAppliedColorMode: ConfigurationConstant.ColorMode = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
let hasAppliedColorMode: boolean = false;
let lastStartWindowColorArgb: number = -1;
let startWinOverrideLoaded: boolean = false;
let startWinOverrideActive: boolean = false;

function hasStartWindowBgOverride(): boolean {
  if (startWinOverrideLoaded) {
    return startWinOverrideActive;
  }
  const ctx = AppCtx.abilityOrNull();
  if (ctx === null) {
    return false;
  }
  try {
    const p: preferences.Preferences = preferences.getPreferencesSync(ctx, { name: START_WIN_PREF_STORE });
    startWinOverrideActive = (p.getSync(START_WIN_OVERRIDE_KEY, '0') as string) === '1';
    startWinOverrideLoaded = true;
  } catch (_e) {
    startWinOverrideActive = false;
  }
  return startWinOverrideActive;
}

function markStartWindowBgOverrideActive(): void {
  startWinOverrideLoaded = true;
  if (startWinOverrideActive) {
    return;
  }
  startWinOverrideActive = true;
  const ctx = AppCtx.abilityOrNull();
  if (ctx === null) {
    return;
  }
  try {
    const p: preferences.Preferences = preferences.getPreferencesSync(ctx, { name: START_WIN_PREF_STORE });
    p.putSync(START_WIN_OVERRIDE_KEY, '1');
    void p.flush();
  } catch (_e) {
  }
}

function parseHexToOpaqueArgb(hex: string): number {
  const clean: string = hex.trim().replace('#', '');
  if (clean.length === 6) {
    const rgb: number = parseInt(clean, 16);
    if (Number.isFinite(rgb)) {
      return ((0xFF000000 | rgb) >>> 0);
    }
  } else if (clean.length === 8) {
    const rgb: number = parseInt(clean.substring(2), 16);
    if (Number.isFinite(rgb)) {
      return ((0xFF000000 | rgb) >>> 0);
    }
  }
  return 0xFF0B0D12;
}

/**
 * 同步鸿蒙冷启动窗口背景色：
 * - 默认「跟随系统」且未启用纯黑深色、且从未写入系统运行时覆写时，完全交由系统原生 resources/base 与 resources/dark 限定词自动匹配；
 * - 手动指定深色/浅色或启用纯黑深色（AMOLED）时，通过 API 20+ window.setStartWindowBackgroundColor 持久化匹配冷启动底色；
 * - 一旦写入过运行时覆写，系统无清除接口，因此在后续切回「跟随系统」或系统深浅色变更时持续同步目标不透明底色，避免底色残留错配。
 */
export function syncStartWindowBackgroundForTheme(modeIn: string, dark: boolean, pureBlackDark: boolean): void {
  const mode: string = normalizeThemeMode(modeIn);
  const needsOverride: boolean = (mode !== THEME_AUTO) || (dark && pureBlackDark);
  if (!needsOverride && !hasStartWindowBgOverride()) {
    return;
  }
  try {
    if (!canIUse('SystemCapability.Window.SessionManager')) {
      return;
    }
  } catch (_ce) {
    return;
  }
  const targetHex: string = dark
    ? (pureBlackDark ? START_WIN_BG_PURE_BLACK : START_WIN_BG_DARK)
    : START_WIN_BG_LIGHT;
  const argb: number = parseHexToOpaqueArgb(targetHex);
  if (argb === lastStartWindowColorArgb) {
    return;
  }
  lastStartWindowColorArgb = argb;
  try {
    const color: ColorMetrics = ColorMetrics.numeric(argb);
    window.setStartWindowBackgroundColor(START_WIN_MODULE, START_WIN_ABILITY, color).then(() => {
      markStartWindowBgOverrideActive();
      hilog.info(0x0000, TAG, 'setStartWindowBackgroundColor ok mode=%{public}s hex=%{public}s', mode, targetHex);
    }).catch((err: BusinessError) => {
      if (lastStartWindowColorArgb === argb) {
        lastStartWindowColorArgb = -1;
      }
      hilog.warn(0x0000, TAG, 'setStartWindowBackgroundColor reject code=%{public}d msg=%{public}s',
        err.code ?? -1, err.message ?? '');
    });
  } catch (e) {
    if (lastStartWindowColorArgb === argb) {
      lastStartWindowColorArgb = -1;
    }
    const err = e as BusinessError;
    hilog.warn(0x0000, TAG, 'setStartWindowBackgroundColor throw code=%{public}d msg=%{public}s',
      err.code ?? -1, err.message ?? '');
  }
}

export function markThemeTransition(durationMs: number = 1100): void {
  AppStorage.setOrCreate('themeSuppressUntil', Date.now() + durationMs);
}

export function bumpThemeRevNow(): void {
  const rev: number = AppStorage.get<number>('themeRev') ?? 0;
  AppStorage.setOrCreate('themeRev', rev + 1);
}

export function isApplyingColorMode(): boolean {
  return applyingColorMode;
}

export function normalizeThemeMode(raw: string): string {
  return normalizeAppearanceThemeMode(raw);
}

/** 主题选项、纯黑开关与配置导入均交给 Index 执行同一套窗口与调色板过渡。 */
export function requestThemeSwitch(mode: string): void {
  AppStorage.setOrCreate('themeReq', mode + '|' + Date.now());
}

export function resolveDark(mode: string, systemDark: boolean): boolean {
  if (mode === THEME_DARK) {
    return true;
  }
  if (mode === THEME_LIGHT) {
    return false;
  }
  return systemDark;
}

export function applyAccentColor(accentId: string): void {
  Tokens.applyAccent(accentId);
  AppStorage.setOrCreate('accentId', Tokens.accentId);
  AppStorage.setOrCreate(StorageKeys.ACCENT_COLOR, Tokens.accent);
  publishThemeAppearancePatch({
    accentId: Tokens.accentId,
    accentHex: Tokens.accent
  });
  const rev: number = AppStorage.get<number>('accentRev') ?? 0;
  AppStorage.setOrCreate('accentRev', rev + 1);
}

export function applyPureBlackDark(enable: boolean): void {
  Tokens.pureBlackDark = enable;
  AppStorage.setOrCreate('pureBlackDark', enable);
  if (Tokens.isDark) {
    Tokens.applyDark(true);
    Mat.invalidate();
    SafeArea.syncSystemBar(true, Tokens.bg, true);
    AppStorage.setOrCreate('themeBg', Tokens.bg);
    publishThemeAppearancePatch({
      themeDark: true,
      pureBlackDark: enable,
      themeBg: Tokens.bg
    });
    SafeArea.syncWindowBackground(Tokens.bg, true);
    if (SafeArea.isFullscreenActive() || SafeArea.shouldHideSystemBars() || SafeArea.isInDarkSurface()) {
      SafeArea.syncWindowBackground('#000000', false);
    }
    const curMode: string = AppStorage.get<string>('themeMode') ?? THEME_AUTO;
    syncStartWindowBackgroundForTheme(curMode, true, enable);
    bumpThemeRevNow();
  } else {
    publishThemeAppearancePatch({ pureBlackDark: enable });
  }
}

export function applyTheme(
  modeIn: string,
  systemDarkIn: boolean,
  trustSystemDark: boolean = false,
  deferRevBump: boolean = false
): boolean {
  const mode: string = normalizeThemeMode(modeIn);
  AppStorage.setOrCreate('themeMode', mode);
  let effectiveSysDark: boolean = systemDarkIn;
  let colorModeChanged: boolean = false;

  try {
    const ctx = AppCtx.abilityOrNull();
    if (ctx !== null) {
      const targetMode: ConfigurationConstant.ColorMode = mode === THEME_AUTO
        ? ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET
        : (mode === THEME_DARK
          ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
          : ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
      if (!hasAppliedColorMode || targetMode !== lastAppliedColorMode) {
        applyingColorMode = true;
        try {
          ctx.getApplicationContext().setColorMode(targetMode);
          hasAppliedColorMode = true;
          lastAppliedColorMode = targetMode;
          colorModeChanged = true;
        } finally {
          applyingColorMode = false;
        }
      }
      if (mode === THEME_AUTO && !trustSystemDark && !colorModeChanged &&
        ctx.config !== undefined && ctx.config.colorMode !== undefined) {
        if (ctx.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK ||
          ctx.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) {
          effectiveSysDark = ctx.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
          AppStorage.setOrCreate('sysDark', effectiveSysDark);
        }
      }
    }
  } catch (_e) {
    applyingColorMode = false;
  }

  const prevDark: boolean | undefined = AppStorage.get<boolean>('themeDark');
  const dark: boolean = resolveDark(mode, effectiveSysDark);
  const pureCfg: boolean | undefined = AppStorage.get<boolean>('pureBlackDark');
  const effectivePureBlack: boolean = pureCfg !== undefined ? pureCfg : Tokens.pureBlackDark;
  const storedPalette: ThemePalette | undefined = AppStorage.get<ThemePalette>(StorageKeys.THEME_PALETTE);
  if (
    hasAppliedTheme &&
    mode === lastAppliedMode &&
    dark === lastAppliedDark &&
    prevDark === dark &&
    isThemePaletteSynced(storedPalette, dark, effectivePureBlack, Tokens.accentId)
  ) {
    return false;
  }
  const darkChanged: boolean = prevDark !== undefined && prevDark !== dark;
  hasAppliedTheme = true;
  lastAppliedMode = mode;
  lastAppliedDark = dark;

  if (pureCfg !== undefined) {
    Tokens.pureBlackDark = pureCfg;
  }
  Tokens.applyDark(dark);
  Mat.invalidate();
  SafeArea.syncSystemBar(dark, Tokens.bg, true);
  // 先发布 THEME_PALETTE 与 APPEARANCE_SNAP，确保任何 @Watch('themeDark') 回调读到的是同步后的新调色板
  publishThemeAppearancePatch({
    themeMode: mode,
    themeDark: dark,
    pureBlackDark: Tokens.pureBlackDark,
    accentId: Tokens.accentId,
    accentHex: Tokens.accent,
    themeBg: Tokens.bg
  });
  AppStorage.setOrCreate('themeBg', Tokens.bg);
  AppStorage.setOrCreate('themeDark', dark);
  AppStorage.setOrCreate(StorageKeys.ACCENT_COLOR, Tokens.accent);
  SafeArea.syncWindowBackground(Tokens.bg, true);
  if (SafeArea.isFullscreenActive() || SafeArea.shouldHideSystemBars() || SafeArea.isInDarkSurface()) {
    SafeArea.syncWindowBackground('#000000', false);
  }
  syncStartWindowBackgroundForTheme(mode, dark, Tokens.pureBlackDark);
  if (darkChanged && !deferRevBump) {
    bumpThemeRevNow();
  }
  return darkChanged;
}
