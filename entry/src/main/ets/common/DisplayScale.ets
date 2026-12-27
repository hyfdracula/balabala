import { common, Configuration, systemConfiguration } from '@kit.AbilityKit';
import { display, window } from '@kit.ArkUI';
import { settings } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const TAG: string = 'BalaBala';

export const FONT_SCALE_SYSTEM: number = 0;
export const FONT_SCALE_MIN: number = 0.80;
export const FONT_SCALE_MAX: number = 1.50;
export const FONT_SCALE_DEFAULT: number = 1.00;
const SYS_FONT_SCALE_CAP: number = 1.75;

export const UI_SCALE_SYSTEM: number = 0;
export const UI_SCALE_MIN: number = 0.75;
export const UI_SCALE_MAX: number = 1.25;
export const UI_SCALE_DEFAULT: number = 0;

const DENSITY_MIN: number = 0.5;
const DENSITY_MAX: number = 4.0;

export interface ScalePreset {
  scale: number;
  label: string;
  shortLabel: string;
  desc: string;
}

export const FONT_SCALE_PRESETS: ScalePreset[] = [
  { scale: 0.85, label: '小', shortLabel: '85%', desc: '紧凑精致，一屏容纳更多文字' },
  { scale: 0.92, label: '较小', shortLabel: '92%', desc: '略微收紧字号，阅读更清爽' },
  { scale: 1.00, label: '标准', shortLabel: '100%', desc: '默认推荐字号，信息与舒适度均衡' },
  { scale: 1.10, label: '偏大', shortLabel: '110%', desc: '适度放大正文与标题，久看不累' },
  { scale: 1.20, label: '大', shortLabel: '120%', desc: '明显加大字号，评论与动态更清晰' },
  { scale: 1.30, label: '超大', shortLabel: '130%', desc: '高可读性大字，轻松辨认细节' },
  { scale: 1.45, label: '特大', shortLabel: '145%', desc: '大字关怀视图，保护视力' }
];

export const UI_SCALE_PRESETS: ScalePreset[] = [
  { scale: 0.80, label: '极紧凑', shortLabel: '80%', desc: '缩小界面密度，同屏展示更多卡片与评论' },
  { scale: 0.90, label: '紧凑', shortLabel: '90%', desc: '适度缩小控件与间距，信息更充实' },
  { scale: 1.00, label: '标准', shortLabel: '100%', desc: '设备出厂标准显示比例' },
  { scale: 1.10, label: '舒适', shortLabel: '110%', desc: '适度放大界面与图标，触控更轻松' },
  { scale: 1.20, label: '放大', shortLabel: '120%', desc: '大比例界面布局，清晰易点' }
];

export function normalizeFontScale(raw: number): number {
  if (!Number.isFinite(raw) || raw <= 0.01) {
    return FONT_SCALE_SYSTEM;
  }
  const clamped: number = Math.max(FONT_SCALE_MIN, Math.min(FONT_SCALE_MAX, raw));
  return Math.round(clamped * 100) / 100;
}

export function normalizeUiScale(raw: number): number {
  if (!Number.isFinite(raw) || raw <= 0.01) {
    return UI_SCALE_SYSTEM;
  }
  const clamped: number = Math.max(UI_SCALE_MIN, Math.min(UI_SCALE_MAX, raw));
  return Math.round(clamped * 100) / 100;
}

export function fontScaleSummary(scale: number): string {
  const n: number = normalizeFontScale(scale);
  if (n === FONT_SCALE_SYSTEM) {
    return '跟随系统';
  }
  const pct: string = Math.round(n * 100) + '%';
  for (let i = 0; i < FONT_SCALE_PRESETS.length; i++) {
    if (Math.abs(FONT_SCALE_PRESETS[i].scale - n) < 0.005) {
      return FONT_SCALE_PRESETS[i].label + ' · ' + pct;
    }
  }
  return pct;
}

export function uiScaleSummary(scale: number): string {
  const n: number = normalizeUiScale(scale);
  if (n === UI_SCALE_SYSTEM) {
    return '跟随系统';
  }
  const pct: string = Math.round(n * 100) + '%';
  for (let i = 0; i < UI_SCALE_PRESETS.length; i++) {
    if (Math.abs(UI_SCALE_PRESETS[i].scale - n) < 0.005) {
      return UI_SCALE_PRESETS[i].label + ' · ' + pct;
    }
  }
  return pct;
}

/**
 * 全局字体大小与界面显示缩放管理器（HarmonyOS API 26）：
 * - 字体大小：基于 ApplicationContext.setFontSizeScale + configuration.json(followSystem) + API 24+ onSystemConfigurationUpdated，
 *   全站 100% 原生 fp 渲染零重启秒生效，并支持在单次会话内自由切换「跟随系统」与「80%~150% 独立字号」；
 * - 界面缩放：基于 WindowStage.setCustomDensity(density, true) + WindowDensityInfo 相对倍率计算，
 *   自动兼容直板屏、平板与折叠屏内外屏密度切换，实时联动安全区与响应式断点重算。
 */
export class DisplayScale {
  private static abilityCtx: common.UIAbilityContext | null = null;
  private static windowStageRef: window.WindowStage | null = null;
  private static mainWinRef: window.Window | null = null;

  private static desiredFontScale: number = FONT_SCALE_DEFAULT;
  private static desiredUiScale: number = UI_SCALE_DEFAULT;
  private static sysFontScale: number = 1.0;
  private static hasFontOverride: boolean = false;
  private static lastAppliedFontScale: number = -1;

  private static hasCustomDensity: boolean = false;
  private static lastAppliedDensity: number = -1;
  private static lastBaseDefaultDensity: number = 0;
  private static lastPublishedSystemDensity: number = -1;
  private static uiScaleSupported: boolean = true;

  private static sysCfgListening: boolean = false;
  private static densityListening: boolean = false;
  private static refreshCb: (() => void) | null = null;
  private static refreshTimer1: number = -1;
  private static refreshTimer2: number = -1;
  private static rev: number = 0;

  private static readonly sysCfgCb: systemConfiguration.UpdatedCallback = {
    onFontSizeScaleUpdated: (scale: number): void => {
      if (Number.isFinite(scale) && scale > 0.4) {
        DisplayScale.sysFontScale = DisplayScale.clampSysFontScale(scale);
        AppStorage.setOrCreate('sysFontScale', DisplayScale.sysFontScale);
        if (DisplayScale.desiredFontScale === FONT_SCALE_SYSTEM) {
          DisplayScale.applyFontScaleInternal(FONT_SCALE_SYSTEM, true);
        }
      }
    }
  };

  private static readonly onSystemDensityChange: (newDensity: number) => void = (newDensity: number): void => {
    if (!Number.isFinite(newDensity) || newDensity <= 0) {
      return;
    }
    if (DisplayScale.mainWinRef !== null) {
      const pair: [number, number] = DisplayScale.readBaseDensities(DisplayScale.mainWinRef);
      DisplayScale.lastBaseDefaultDensity = pair[0];
    }
    if (DisplayScale.desiredUiScale === UI_SCALE_SYSTEM) {
      DisplayScale.lastPublishedSystemDensity = newDensity;
      DisplayScale.publishUiScaleMeta(UI_SCALE_SYSTEM, newDensity);
      DisplayScale.bumpRev();
      DisplayScale.scheduleLayoutRefresh();
    } else {
      DisplayScale.applyUiScaleInternal(DisplayScale.desiredUiScale, true);
    }
  };

  private static clampSysFontScale(raw: number): number {
    if (!Number.isFinite(raw) || raw <= 0.4) {
      return 1.0;
    }
    const clamped: number = Math.max(FONT_SCALE_MIN, Math.min(SYS_FONT_SCALE_CAP, raw));
    return Math.round(clamped * 100) / 100;
  }

  private static readSystemFontScaleFromDevice(ctx: common.UIAbilityContext | null): number {
    if (ctx !== null) {
      try {
        const rawStr: string = settings.getValueSync(ctx, settings.display.FONT_SCALE, '');
        if (rawStr !== '') {
          const parsed: number = Number(rawStr);
          if (Number.isFinite(parsed) && parsed > 0.4) {
            return DisplayScale.clampSysFontScale(parsed);
          }
        }
      } catch (_se) {
      }
      if (!DisplayScale.hasFontOverride && ctx.config !== undefined && ctx.config.fontSizeScale !== undefined) {
        const cfgScale: number = ctx.config.fontSizeScale;
        if (Number.isFinite(cfgScale) && cfgScale > 0.4) {
          return DisplayScale.clampSysFontScale(cfgScale);
        }
      }
    }
    return DisplayScale.sysFontScale;
  }

  private static readBaseDensities(win: window.Window): [number, number] {
    let defaultD: number = 0;
    let systemD: number = 0;
    try {
      const info: window.WindowDensityInfo = win.getWindowDensityInfo();
      if (info !== undefined && info !== null) {
        if (Number.isFinite(info.defaultDensity) && info.defaultDensity >= DENSITY_MIN && info.defaultDensity <= DENSITY_MAX) {
          defaultD = info.defaultDensity;
        }
        if (Number.isFinite(info.systemDensity) && info.systemDensity >= DENSITY_MIN && info.systemDensity <= DENSITY_MAX) {
          systemD = info.systemDensity;
        }
      }
    } catch (_e) {
    }
    if (defaultD <= 0 || systemD <= 0) {
      try {
        let d: display.Display | null = null;
        try {
          const props: window.WindowProperties = win.getWindowProperties();
          if (typeof props.displayId === 'number' && props.displayId >= 0) {
            d = display.getDisplayByIdSync(props.displayId);
          }
        } catch (_wd) {
        }
        if (d === null) {
          d = display.getDefaultDisplaySync();
        }
        if (d !== undefined && d !== null && Number.isFinite(d.densityPixels) && d.densityPixels >= DENSITY_MIN && d.densityPixels <= DENSITY_MAX) {
          if (systemD <= 0) {
            systemD = d.densityPixels;
          }
          if (defaultD <= 0) {
            defaultD = d.densityPixels;
          }
        }
      } catch (_de) {
      }
    }
    if (defaultD <= 0) {
      defaultD = systemD > 0 ? systemD : 3.0;
    }
    if (systemD <= 0) {
      systemD = defaultD;
    }
    return [defaultD, systemD];
  }

  private static clearRefreshTimers(): void {
    if (DisplayScale.refreshTimer1 >= 0) {
      clearTimeout(DisplayScale.refreshTimer1);
      DisplayScale.refreshTimer1 = -1;
    }
    if (DisplayScale.refreshTimer2 >= 0) {
      clearTimeout(DisplayScale.refreshTimer2);
      DisplayScale.refreshTimer2 = -1;
    }
  }

  private static scheduleLayoutRefresh(): void {
    DisplayScale.clearRefreshTimers();
    if (DisplayScale.refreshCb !== null) {
      try {
        DisplayScale.refreshCb();
      } catch (_e) {
      }
    }
    DisplayScale.refreshTimer1 = setTimeout(() => {
      DisplayScale.refreshTimer1 = -1;
      if (DisplayScale.refreshCb !== null) {
        try {
          DisplayScale.refreshCb();
        } catch (_e) {
        }
      }
    }, 64);
    DisplayScale.refreshTimer2 = setTimeout(() => {
      DisplayScale.refreshTimer2 = -1;
      if (DisplayScale.refreshCb !== null) {
        try {
          DisplayScale.refreshCb();
        } catch (_e) {
        }
      }
    }, 180);
  }

  static setDensityRefreshCallback(cb: (() => void) | null): void {
    DisplayScale.refreshCb = cb;
  }

  static isUiScaleSupported(): boolean {
    return DisplayScale.uiScaleSupported;
  }

  static activeCustomDensity(): number {
    return DisplayScale.hasCustomDensity && DisplayScale.lastAppliedDensity > 0 ? DisplayScale.lastAppliedDensity : 0;
  }

  static initAbility(ctx: common.UIAbilityContext, initialFontScale: number, initialUiScale: number): void {
    DisplayScale.abilityCtx = ctx;
    DisplayScale.desiredFontScale = normalizeFontScale(initialFontScale);
    DisplayScale.desiredUiScale = normalizeUiScale(initialUiScale);
    DisplayScale.sysFontScale = DisplayScale.readSystemFontScaleFromDevice(ctx);
    AppStorage.setOrCreate('sysFontScale', DisplayScale.sysFontScale);

    if (!DisplayScale.sysCfgListening) {
      try {
        ctx.getApplicationContext().onSystemConfigurationUpdated(DisplayScale.sysCfgCb);
        DisplayScale.sysCfgListening = true;
      } catch (_e) {
      }
    }

    DisplayScale.applyFontScaleInternal(DisplayScale.desiredFontScale, true);
    AppStorage.setOrCreate('uiScale', DisplayScale.desiredUiScale);
    if (AppStorage.get<number>('effectiveUiScale') === undefined) {
      AppStorage.setOrCreate('effectiveUiScale', DisplayScale.desiredUiScale > 0 ? DisplayScale.desiredUiScale : 1.0);
    }
  }

  static attachWindowStage(stage: window.WindowStage, win: window.Window): void {
    if (DisplayScale.mainWinRef !== null && DisplayScale.mainWinRef !== win && DisplayScale.densityListening) {
      try {
        DisplayScale.mainWinRef.off('systemDensityChange', DisplayScale.onSystemDensityChange);
      } catch (_e) {
      }
      DisplayScale.densityListening = false;
    }
    DisplayScale.windowStageRef = stage;
    DisplayScale.mainWinRef = win;

    if (!DisplayScale.densityListening) {
      try {
        win.on('systemDensityChange', DisplayScale.onSystemDensityChange);
        DisplayScale.densityListening = true;
      } catch (_e) {
      }
    }

    // 首次 loadContent 完成后再按当前偏好应用自定义窗口密度与字号兜底
    DisplayScale.applyFontScaleInternal(DisplayScale.desiredFontScale, false);
    DisplayScale.applyUiScaleInternal(DisplayScale.desiredUiScale, false);
  }

  /** 从主窗口实时同步最新系统显示密度与默认密度，覆盖后台修改系统界面缩放后回到前台的场景 */
  static syncSystemDensityFromWindow(scheduleRefresh: boolean = false): void {
    const win: window.Window | null = DisplayScale.mainWinRef;
    if (win === null) {
      return;
    }
    const pair: [number, number] = DisplayScale.readBaseDensities(win);
    const defaultD: number = pair[0];
    const systemD: number = pair[1];
    const defaultChanged: boolean = DisplayScale.lastBaseDefaultDensity > 0 &&
      Math.abs(defaultD - DisplayScale.lastBaseDefaultDensity) > 0.02;
    const sysChanged: boolean = DisplayScale.lastPublishedSystemDensity > 0 &&
      Math.abs(systemD - DisplayScale.lastPublishedSystemDensity) > 0.01;
    DisplayScale.lastBaseDefaultDensity = defaultD;
    DisplayScale.lastPublishedSystemDensity = systemD;
    if (DisplayScale.desiredUiScale === UI_SCALE_SYSTEM) {
      DisplayScale.publishUiScaleMeta(UI_SCALE_SYSTEM, systemD);
      if (scheduleRefresh && (sysChanged || defaultChanged)) {
        DisplayScale.bumpRev();
        DisplayScale.scheduleLayoutRefresh();
      }
    } else if (defaultChanged) {
      DisplayScale.applyUiScaleInternal(DisplayScale.desiredUiScale, true);
    }
  }

  static onForeground(): void {
    if (DisplayScale.abilityCtx !== null) {
      const latestSys: number = DisplayScale.readSystemFontScaleFromDevice(DisplayScale.abilityCtx);
      if (Math.abs(latestSys - DisplayScale.sysFontScale) > 0.005) {
        DisplayScale.sysFontScale = latestSys;
        AppStorage.setOrCreate('sysFontScale', latestSys);
        if (DisplayScale.desiredFontScale === FONT_SCALE_SYSTEM) {
          DisplayScale.applyFontScaleInternal(FONT_SCALE_SYSTEM, true);
        }
      }
    }
    DisplayScale.syncSystemDensityFromWindow(true);
  }

  static onConfigurationUpdate(newConfig: Configuration): void {
    if (!DisplayScale.hasFontOverride && newConfig.fontSizeScale !== undefined) {
      const cfgScale: number = newConfig.fontSizeScale;
      if (Number.isFinite(cfgScale) && cfgScale > 0.4) {
        DisplayScale.sysFontScale = DisplayScale.clampSysFontScale(cfgScale);
        AppStorage.setOrCreate('sysFontScale', DisplayScale.sysFontScale);
        if (DisplayScale.desiredFontScale === FONT_SCALE_SYSTEM) {
          AppStorage.setOrCreate('effectiveFontScale', DisplayScale.sysFontScale);
        }
      }
    }
    DisplayScale.syncSystemDensityFromWindow(true);
  }

  /** 折叠屏内外屏切换或外接屏变更时，按新屏幕的基准密度自动重算相对界面缩放 */
  static onDisplayOrFoldChanged(): void {
    if (DisplayScale.mainWinRef === null || DisplayScale.windowStageRef === null) {
      return;
    }
    const pair: [number, number] = DisplayScale.readBaseDensities(DisplayScale.mainWinRef);
    const defaultD: number = pair[0];
    const systemD: number = pair[1];
    if (DisplayScale.desiredUiScale === UI_SCALE_SYSTEM) {
      DisplayScale.lastBaseDefaultDensity = defaultD;
      DisplayScale.lastPublishedSystemDensity = systemD;
      DisplayScale.publishUiScaleMeta(UI_SCALE_SYSTEM, systemD);
      return;
    }
    if (Math.abs(defaultD - DisplayScale.lastBaseDefaultDensity) > 0.02) {
      DisplayScale.applyUiScaleInternal(DisplayScale.desiredUiScale, true);
    }
  }

  static syncFromSettings(fontScale: number, uiScale: number): void {
    const nextFont: number = normalizeFontScale(fontScale);
    const nextUi: number = normalizeUiScale(uiScale);
    const fontChanged: boolean = Math.abs(nextFont - DisplayScale.desiredFontScale) > 0.004 ||
      DisplayScale.lastAppliedFontScale < 0;
    const uiChanged: boolean = Math.abs(nextUi - DisplayScale.desiredUiScale) > 0.004;
    if (fontChanged) {
      DisplayScale.applyFontScaleInternal(nextFont, false);
    }
    if (uiChanged) {
      DisplayScale.applyUiScaleInternal(nextUi, false);
    }
  }

  static applyFontScale(scale: number): void {
    DisplayScale.applyFontScaleInternal(normalizeFontScale(scale), false);
  }

  static applyUiScale(scale: number): void {
    DisplayScale.applyUiScaleInternal(normalizeUiScale(scale), false);
  }

  private static applyFontScaleInternal(normalized: number, force: boolean): void {
    DisplayScale.desiredFontScale = normalized;
    AppStorage.setOrCreate('fontScale', normalized);

    const ctx: common.UIAbilityContext | null = DisplayScale.abilityCtx;
    if (normalized === FONT_SCALE_SYSTEM) {
      const liveSys: number = DisplayScale.readSystemFontScaleFromDevice(ctx);
      DisplayScale.sysFontScale = liveSys;
      AppStorage.setOrCreate('sysFontScale', liveSys);
      AppStorage.setOrCreate('effectiveFontScale', liveSys);

      if (ctx !== null && (DisplayScale.hasFontOverride || force)) {
        // 若进程生命周期内曾显式调用过 setFontSizeScale，需主动同步回当前系统倍率
        if (DisplayScale.hasFontOverride && Math.abs(DisplayScale.lastAppliedFontScale - liveSys) > 0.004) {
          try {
            ctx.getApplicationContext().setFontSizeScale(liveSys);
            DisplayScale.lastAppliedFontScale = liveSys;
            DisplayScale.bumpRev();
            hilog.info(0x0000, TAG, 'DisplayScale fontScale -> followSystem (%{public}s)', liveSys.toFixed(2));
          } catch (e) {
            hilog.warn(0x0000, TAG, 'setFontSizeScale followSystem failed: %{public}s', String(e));
          }
        }
      }
      return;
    }

    AppStorage.setOrCreate('effectiveFontScale', normalized);
    if (ctx === null) {
      return;
    }
    if (!force && DisplayScale.hasFontOverride && Math.abs(DisplayScale.lastAppliedFontScale - normalized) < 0.004) {
      return;
    }
    try {
      ctx.getApplicationContext().setFontSizeScale(normalized);
      DisplayScale.hasFontOverride = true;
      DisplayScale.lastAppliedFontScale = normalized;
      DisplayScale.bumpRev();
      hilog.info(0x0000, TAG, 'DisplayScale fontScale applied: %{public}s', normalized.toFixed(2));
    } catch (e) {
      hilog.warn(0x0000, TAG, 'setFontSizeScale failed: %{public}s', String(e));
    }
  }

  private static publishUiScaleMeta(normalizedUiScale: number, effectiveDensity: number): void {
    const base: number = DisplayScale.lastBaseDefaultDensity > 0 ? DisplayScale.lastBaseDefaultDensity : effectiveDensity;
    const effScale: number = base > 0 ? Math.round((effectiveDensity / base) * 100) / 100 : 1.0;
    const clamped: boolean = normalizedUiScale > 0 && Math.abs(effScale - normalizedUiScale) > 0.02;
    AppStorage.setOrCreate('uiScale', normalizedUiScale);
    AppStorage.setOrCreate('effectiveUiScale', effScale);
    AppStorage.setOrCreate('uiScaleClamped', clamped);
    AppStorage.setOrCreate('uiScaleSupported', DisplayScale.uiScaleSupported);
  }

  private static applyUiScaleInternal(normalized: number, force: boolean): void {
    DisplayScale.desiredUiScale = normalized;
    AppStorage.setOrCreate('uiScale', normalized);

    const stage: window.WindowStage | null = DisplayScale.windowStageRef;
    const win: window.Window | null = DisplayScale.mainWinRef;
    if (stage === null || win === null) {
      return;
    }

    const pair: [number, number] = DisplayScale.readBaseDensities(win);
    const defaultD: number = pair[0];
    const systemD: number = pair[1];
    DisplayScale.lastBaseDefaultDensity = defaultD;
    DisplayScale.lastPublishedSystemDensity = systemD;

    if (normalized === UI_SCALE_SYSTEM) {
      if (DisplayScale.hasCustomDensity || force) {
        try {
          stage.setCustomDensity(-1.0, true);
          DisplayScale.hasCustomDensity = false;
          DisplayScale.lastAppliedDensity = -1;
          DisplayScale.uiScaleSupported = true;
          DisplayScale.publishUiScaleMeta(UI_SCALE_SYSTEM, systemD);
          DisplayScale.bumpRev();
          DisplayScale.scheduleLayoutRefresh();
          hilog.info(0x0000, TAG, 'DisplayScale uiScale -> followSystem (sysD=%{public}s, defD=%{public}s)', systemD.toFixed(2), defaultD.toFixed(2));
        } catch (e) {
          hilog.warn(0x0000, TAG, 'setCustomDensity(-1) failed: %{public}s', String(e));
        }
      } else {
        DisplayScale.publishUiScaleMeta(UI_SCALE_SYSTEM, systemD);
      }
      return;
    }

    const rawTarget: number = defaultD * normalized;
    const clampedTarget: number = Math.max(DENSITY_MIN, Math.min(DENSITY_MAX, Math.round(rawTarget * 1000) / 1000));
    if (!force && DisplayScale.hasCustomDensity && Math.abs(DisplayScale.lastAppliedDensity - clampedTarget) < 0.004) {
      DisplayScale.publishUiScaleMeta(normalized, clampedTarget);
      return;
    }

    try {
      stage.setCustomDensity(clampedTarget, true);
      DisplayScale.hasCustomDensity = true;
      DisplayScale.lastAppliedDensity = clampedTarget;
      DisplayScale.uiScaleSupported = true;
      DisplayScale.publishUiScaleMeta(normalized, clampedTarget);
      DisplayScale.bumpRev();
      DisplayScale.scheduleLayoutRefresh();
      hilog.info(
        0x0000,
        TAG,
        'DisplayScale uiScale=%{public}s -> density=%{public}s (defD=%{public}s, sysD=%{public}s)',
        normalized.toFixed(2),
        clampedTarget.toFixed(3),
        defaultD.toFixed(2),
        systemD.toFixed(2)
      );
    } catch (e) {
      DisplayScale.uiScaleSupported = false;
      AppStorage.setOrCreate('uiScaleSupported', false);
      hilog.warn(0x0000, TAG, 'setCustomDensity(%{public}s) failed: %{public}s', clampedTarget.toFixed(3), String(e));
    }
  }

  private static bumpRev(): void {
    DisplayScale.rev += 1;
    AppStorage.setOrCreate('displayScaleRev', DisplayScale.rev);
  }

  static detach(): void {
    DisplayScale.clearRefreshTimers();
    if (DisplayScale.mainWinRef !== null && DisplayScale.densityListening) {
      try {
        DisplayScale.mainWinRef.off('systemDensityChange', DisplayScale.onSystemDensityChange);
      } catch (_e) {
      }
      DisplayScale.densityListening = false;
    }
    if (DisplayScale.abilityCtx !== null && DisplayScale.sysCfgListening) {
      try {
        DisplayScale.abilityCtx.getApplicationContext().offSystemConfigurationUpdated(DisplayScale.sysCfgCb);
      } catch (_e) {
      }
      DisplayScale.sysCfgListening = false;
    }
    DisplayScale.windowStageRef = null;
    DisplayScale.mainWinRef = null;
    DisplayScale.abilityCtx = null;
    DisplayScale.refreshCb = null;
  }
}
