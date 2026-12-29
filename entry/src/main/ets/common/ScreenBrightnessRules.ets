/**
 * 窗口亮度与系统屏幕亮度解析纯规则（零 HarmonyOS SDK 依赖，支持 Node 回归单测）：
 * - 鸿蒙 `WindowProperties.brightness` 仅在调用过 `setWindowBrightness([0, 1])` 时返回有效值，
 *   默认跟随系统或恢复系统亮度（`-1`）时固定返回 `-1.0`；
 * - 因此在未设置窗口独立亮度时，必须回退读取真实系统屏幕亮度（优先 API 26+ `display.BrightnessInfo.brightnessPosition`，
 *   次选 `settings.display.SCREEN_BRIGHTNESS_STATUS` 0~255 归一化值），仅全部不可用时才使用 `fallback`（0.5），
 *   彻底根治首滑亮度从 50% 跳变的问题；
 * - 同时通过 `WindowBrightnessTracker` 隔离异步 `setWindowBrightness` 在途与 `-1` 恢复竞态。
 */

export const SCREEN_BRIGHTNESS_MIN: number = 0.0;
export const SCREEN_BRIGHTNESS_MAX: number = 1.0;
export const SCREEN_BRIGHTNESS_MIN_PCT: number = 0;
export const SCREEN_BRIGHTNESS_MAX_PCT: number = 100;
export const VIRTUAL_DISPLAY_DEFAULT_SDR_NITS: number = 500.0;
const VIRTUAL_NITS_EPS: number = 0.01;
const NEAR_ZERO_SETTINGS_THRESHOLD: number = 0.08;

export type ScreenBrightnessSource =
  'pending_custom' | 'window' | 'display_position' | 'settings' | 'fallback';

export interface ScreenBrightnessProbeInput {
  /** `WindowProperties.brightness`：`[0, 1]` 表示窗口自定义亮度，`-1` 表示跟随系统，`NaN` 表示不可读。 */
  windowBrightness: number;
  /** 正在执行中的 `setScreenBrightness(level >= 0)` 目标值（无在途请求时为 `null`）。 */
  pendingCustomBrightness: number | null;
  /** 是否有 `setScreenBrightness(-1)` 恢复跟随系统亮度的在途请求。 */
  pendingResetToSystem: boolean;
  /** `display.getBrightnessInfo(displayId).brightnessPosition`（API 26+，`[0, 1]` 亮度条位置）。 */
  displayBrightnessPosition?: number;
  /** `display.getBrightnessInfo(displayId).sdrNits`（虚拟屏/不支持硬件默认返回 `500.0`）。 */
  displaySdrNits?: number;
  /** `settings.getValueSync(..., SCREEN_BRIGHTNESS_STATUS, '')` 返回的原始字符串。 */
  settingsBrightnessRaw: string;
  /** 所有真实亮度来源均不可用时的安全兜底值（通常为 `0.5`）。 */
  fallback: number;
}

export interface ScreenBrightnessResolveResult {
  brightness: number;
  source: ScreenBrightnessSource;
}

/** 将写入 `setWindowBrightness` 的目标亮度规范到 `-1`（跟随系统）或 `[0.0, 1.0]`（`0.0` 为系统最低可见亮度，非熄屏）。 */
export function clampWindowBrightnessLevel(level: number): number {
  if (!Number.isFinite(level) || level < 0) {
    return -1;
  }
  const clamped: number = Math.min(SCREEN_BRIGHTNESS_MAX, Math.max(SCREEN_BRIGHTNESS_MIN, level));
  return clamped === 0 ? 0 : clamped;
}

/**
 * 解析系统设置 `SCREEN_BRIGHTNESS_STATUS` 原始字符串为 `[0.0, 1.0]` 比例（无效返回 `-1`）：
 * - 标准鸿蒙/OpenHarmony 取值 `0..255`（含整数 `"0"`、`"1"`、`"128"`、`"255"`）按 `/ 255` 归一化；
 * - 若返回 `(0, 1)` 之间的小数字符串（如 `"0.35"`）直接视为已归一化比例；
 * - 若设备返回高精度背光标度 `(255, 10000]` 按 `/ 10000` 归一化，避免误钳位为 `100%`。
 */
export function parseSystemBrightnessSettingRaw(raw: string): number {
  const trimmed: string = raw.trim();
  if (trimmed === '') {
    return -1;
  }
  const val: number = Number(trimmed);
  if (!Number.isFinite(val) || val < 0) {
    return -1;
  }
  if (val > 0 && val < 1) {
    return val;
  }
  if (val <= 255) {
    return Math.max(0, Math.min(1, val / 255));
  }
  if (val <= 10000) {
    return Math.max(0, Math.min(1, val / 10000));
  }
  return -1;
}

/**
 * 判断 `display.getBrightnessInfo` 上报的 `sdrNits` 是否属于虚拟屏/未适配硬件默认值（500.0 nit 或缺失）。
 */
function isDefaultOrMissingSdrNits(sdrNits: number | undefined): boolean {
  if (sdrNits === undefined || !Number.isFinite(sdrNits) || sdrNits <= 0) {
    return true;
  }
  return Math.abs(sdrNits - VIRTUAL_DISPLAY_DEFAULT_SDR_NITS) < VIRTUAL_NITS_EPS;
}

/**
 * 按优先级解析当前真实屏幕亮度：
 * 1. 非复位态下的在途窗口亮度写入目标（消除连续手势/异步 IPC 间隙回读旧值）；
 * 2. 非复位态下的已生效窗口独立亮度 `WindowProperties.brightness ∈ [0, 1]`；
 * 3. 系统物理屏亮度条位置 `display.BrightnessInfo.brightnessPosition ∈ [0, 1]`（支持自动亮度与折叠屏多屏）；
 *    若 `brightnessPosition === 0` 且 `sdrNits` 为虚拟屏默认值 `500.0`，则交叉核验 `settings` 防虚拟屏默认值误判 0%；
 * 4. 系统设置数据库 `settings.display.SCREEN_BRIGHTNESS_STATUS` 归一化值；
 * 5. 兜底 `fallback`。
 */
export function resolveScreenBrightnessDetail(input: ScreenBrightnessProbeInput): ScreenBrightnessResolveResult {
  const safeFallback: number = Number.isFinite(input.fallback)
    ? Math.max(0, Math.min(1, input.fallback))
    : 0.5;

  if (!input.pendingResetToSystem) {
    const pending: number | null = input.pendingCustomBrightness;
    if (pending !== null && Number.isFinite(pending) && pending >= 0 && pending <= 1) {
      return { brightness: pending, source: 'pending_custom' };
    }
    const winB: number = input.windowBrightness;
    if (Number.isFinite(winB) && winB >= 0 && winB <= 1) {
      return { brightness: winB, source: 'window' };
    }
  }

  const settingsNorm: number = parseSystemBrightnessSettingRaw(input.settingsBrightnessRaw);
  const dispPos: number | undefined = input.displayBrightnessPosition;
  if (dispPos !== undefined && Number.isFinite(dispPos) && dispPos > 0 && dispPos <= 1) {
    return { brightness: dispPos, source: 'display_position' };
  }
  if (dispPos !== undefined && Number.isFinite(dispPos) && dispPos === 0) {
    if (!isDefaultOrMissingSdrNits(input.displaySdrNits)) {
      return { brightness: 0, source: 'display_position' };
    }
    if (settingsNorm >= 0 && settingsNorm <= NEAR_ZERO_SETTINGS_THRESHOLD) {
      return { brightness: settingsNorm, source: 'settings' };
    }
    if (settingsNorm > NEAR_ZERO_SETTINGS_THRESHOLD) {
      return { brightness: settingsNorm, source: 'settings' };
    }
    return { brightness: safeFallback, source: 'fallback' };
  }

  if (settingsNorm >= 0 && settingsNorm <= 1) {
    return { brightness: settingsNorm, source: 'settings' };
  }
  return { brightness: safeFallback, source: 'fallback' };
}

export function resolveScreenBrightness(input: ScreenBrightnessProbeInput): number {
  return resolveScreenBrightnessDetail(input).brightness;
}

/**
 * 窗口亮度异步写入在途跟踪器（带单调序号防乱序回写）：
 * - `setScreenBrightness(level >= 0)` 在途期间保留最新目标值，避免高频抬指重拖读到旧窗口属性；
 * - `setScreenBrightness(-1)` 发起瞬间立即标记 `pendingResetToSystem = true`，
 *   避免 Story「恢复自动亮度」同步紧接着回读亮度时读到尚未清空的旧窗口自定义亮度。
 */
export class WindowBrightnessTracker {
  private seq: number = 0;
  private pendingCustom: number | null = null;
  private pendingResetToSystem: boolean = false;

  beginSet(level: number): number {
    this.seq += 1;
    const clamped: number = clampWindowBrightnessLevel(level);
    if (clamped < 0) {
      this.pendingCustom = null;
      this.pendingResetToSystem = true;
    } else {
      this.pendingResetToSystem = false;
      this.pendingCustom = clamped;
    }
    return this.seq;
  }

  finishSet(tokenSeq: number): void {
    if (tokenSeq !== this.seq) {
      return;
    }
    this.pendingCustom = null;
    this.pendingResetToSystem = false;
  }

  reset(): void {
    this.seq += 1;
    this.pendingCustom = null;
    this.pendingResetToSystem = false;
  }

  getPendingCustom(): number | null {
    return this.pendingCustom;
  }

  isPendingResetToSystem(): boolean {
    return this.pendingResetToSystem;
  }
}
