/**
 * 长按倍速播放浮层（PlayerPage / StoryPage 共用）尺寸、内容与自动隐藏纯逻辑策略引擎：
 * - 零 HarmonyOS SDK 依赖，支持 Node 单元测试与双端（普通播放页 / Story 竖屏连刷）单一真相源；
 * - 将「视觉呈现」（控件缩放、档位刻度栏、操作引导文案）与「手势能力」（左右滑调速、上滑锁定）解耦，
 *   用户可缩减控件体积或切至单行极简胶囊而不损失左右调速 / 上滑锁定交互；
 * - 统一计算原生液态玻璃 `Tabs` 容器宽高与窄屏防溢出收敛缩放，杜绝裁切或偏低错位；
 * - 默认配置（100% / 显示档位栏 / 显示操作提示 / 常驻显示）与旧版 100% 一致，严格遵守新旧体验并存原则。
 */

export type LongPressHudAutoHideMode = 'off' | 'non_fullscreen' | 'always';
export type LongPressHudContentPresetId = 'full' | 'speeds_only' | 'hint_only' | 'minimal';

export interface LongPressHudConfig {
  scalePct: number;
  showSpeeds: boolean;
  showHint: boolean;
  autoHideMode: LongPressHudAutoHideMode;
  autoHideMs: number;
}

export interface LongPressHudMetrics {
  effectiveScale: number;
  showSpeeds: boolean;
  showHint: boolean;
  isMinimalPill: boolean;
  rowCount: number;
  mainIconSize: number;
  mainFontSize: number;
  mainRowSpace: number;
  speedFontSize: number;
  speedRowSpace: number;
  hintIconSize: number;
  hintFontSize: number;
  hintRowSpace: number;
  columnSpace: number;
  padH: number;
  padV: number;
  borderRadius: number;
  hostWidth: number;
  hostHeight: number;
}

export const LONG_PRESS_HUD_SCALE_DEFAULT: number = 100;
export const LONG_PRESS_HUD_SCALE_MIN: number = 60;
export const LONG_PRESS_HUD_SCALE_MAX: number = 130;
export const LONG_PRESS_HUD_SCALE_QUICK_STEPS: number[] = [70, 85, 100, 115];

export const LONG_PRESS_HUD_AUTO_HIDE_OFF: LongPressHudAutoHideMode = 'off';
export const LONG_PRESS_HUD_AUTO_HIDE_NON_FS: LongPressHudAutoHideMode = 'non_fullscreen';
export const LONG_PRESS_HUD_AUTO_HIDE_ALWAYS: LongPressHudAutoHideMode = 'always';
export const LONG_PRESS_HUD_AUTO_HIDE_MODES: LongPressHudAutoHideMode[] = [
  LONG_PRESS_HUD_AUTO_HIDE_OFF,
  LONG_PRESS_HUD_AUTO_HIDE_NON_FS,
  LONG_PRESS_HUD_AUTO_HIDE_ALWAYS
];

export const LONG_PRESS_HUD_AUTO_HIDE_MS_DEFAULT: number = 1500;
export const LONG_PRESS_HUD_AUTO_HIDE_MS_MIN: number = 800;
export const LONG_PRESS_HUD_AUTO_HIDE_MS_MAX: number = 5000;
export const LONG_PRESS_HUD_AUTO_HIDE_MS_OPTIONS: number[] = [1000, 1500, 2000, 3000];

/** 自动隐藏态下手指纵向拉动位移（经过 0.2 阻尼后的 vp）达到此值即提前唤醒浮层提示锁速方向。 */
export const LONG_PRESS_HUD_WAKE_DRAG_OFFSET_VP: number = 4;

/**
 * 长按高倍速快进（>1.05x）期间绕开视频区域上方的实时 GPU 模糊/液态玻璃采样，保持 RenderService HWC 硬件直通：
 * - 高倍速下视频送显帧率翻倍或三倍（60~180fps），若顶部长按浮层与 XComponent 交叠且挂有 backgroundEffect 或 ImmersiveMaterial，
 *   RenderService 会禁用 HWC 硬件叠加并回退全帧 GPU 纹理回读与模糊合成，显著加重掉帧与功耗；
 * - 降级为高对比半透明暗色胶囊（零模糊、零阴影、保留细边框）可维持清晰辨识度并保持 HWC 硬件直通。
 */
export function shouldBypassLongPressHudBlurForPerf(
  longPressBoosting: boolean,
  playbackSpeed: number
): boolean {
  if (!longPressBoosting) {
    return false;
  }
  return Number.isFinite(playbackSpeed) && playbackSpeed > 1.05;
}

const HUD_RADIUS_CARD: number = 16;
const HUD_RADIUS_PILL: number = 999;

function roundHalf(v: number): number {
  return Math.round(v * 2) / 2;
}

function clampRange(v: number, minV: number, maxV: number): number {
  if (v < minV) {
    return minV;
  }
  if (v > maxV) {
    return maxV;
  }
  return v;
}

export function normalizeLongPressHudScalePct(raw: number | undefined): number {
  if (raw === undefined || !Number.isFinite(raw)) {
    return LONG_PRESS_HUD_SCALE_DEFAULT;
  }
  const rounded: number = Math.round(raw);
  return clampRange(rounded, LONG_PRESS_HUD_SCALE_MIN, LONG_PRESS_HUD_SCALE_MAX);
}

export function normalizeLongPressHudAutoHideMode(raw: string | undefined): LongPressHudAutoHideMode {
  if (raw === LONG_PRESS_HUD_AUTO_HIDE_NON_FS) {
    return LONG_PRESS_HUD_AUTO_HIDE_NON_FS;
  }
  if (raw === LONG_PRESS_HUD_AUTO_HIDE_ALWAYS) {
    return LONG_PRESS_HUD_AUTO_HIDE_ALWAYS;
  }
  return LONG_PRESS_HUD_AUTO_HIDE_OFF;
}

export function normalizeLongPressHudAutoHideMs(raw: number | undefined): number {
  if (raw === undefined || !Number.isFinite(raw)) {
    return LONG_PRESS_HUD_AUTO_HIDE_MS_DEFAULT;
  }
  const rounded: number = Math.round(raw / 100) * 100;
  return clampRange(rounded, LONG_PRESS_HUD_AUTO_HIDE_MS_MIN, LONG_PRESS_HUD_AUTO_HIDE_MS_MAX);
}

export function defaultLongPressHudConfig(): LongPressHudConfig {
  return {
    scalePct: LONG_PRESS_HUD_SCALE_DEFAULT,
    showSpeeds: true,
    showHint: true,
    autoHideMode: LONG_PRESS_HUD_AUTO_HIDE_OFF,
    autoHideMs: LONG_PRESS_HUD_AUTO_HIDE_MS_DEFAULT
  };
}

export function isLongPressHudDefaultConfig(
  scalePct: number,
  showSpeeds: boolean,
  showHint: boolean,
  autoHideMode: string,
  autoHideMs: number
): boolean {
  return normalizeLongPressHudScalePct(scalePct) === LONG_PRESS_HUD_SCALE_DEFAULT &&
    showSpeeds === true &&
    showHint === true &&
    normalizeLongPressHudAutoHideMode(autoHideMode) === LONG_PRESS_HUD_AUTO_HIDE_OFF &&
    normalizeLongPressHudAutoHideMs(autoHideMs) === LONG_PRESS_HUD_AUTO_HIDE_MS_DEFAULT;
}

/**
 * 解析当前播放形态下的长按倍速浮层自动隐藏延迟（毫秒）：
 * - 返回 0 表示长按期间保持常驻显示；
 * - 'non_fullscreen' 仅在非全屏（竖屏半屏 / 平板或折叠分栏非全屏）返回延迟，全屏与 Story 返回 0；
 * - 'always' 在所有形态（非全屏 / 全屏 / Story）均返回延迟。
 */
export function resolveLongPressHudAutoHideDelayMs(
  mode: string | undefined,
  delayMs: number | undefined,
  isFullscreen: boolean
): number {
  const normMode: LongPressHudAutoHideMode = normalizeLongPressHudAutoHideMode(mode);
  if (normMode === LONG_PRESS_HUD_AUTO_HIDE_OFF) {
    return 0;
  }
  if (normMode === LONG_PRESS_HUD_AUTO_HIDE_NON_FS && isFullscreen) {
    return 0;
  }
  return normalizeLongPressHudAutoHideMs(delayMs);
}

export function detectLongPressHudContentPreset(
  showSpeeds: boolean,
  showHint: boolean
): LongPressHudContentPresetId {
  if (showSpeeds && showHint) {
    return 'full';
  }
  if (showSpeeds && !showHint) {
    return 'speeds_only';
  }
  if (!showSpeeds && showHint) {
    return 'hint_only';
  }
  return 'minimal';
}

/**
 * 计算长按倍速浮层的全套视觉排版指标与原生玻璃 `Tabs` 容器尺寸：
 * - `scalePct = 100` 且 `showSpeeds = true, showHint = true` 时与旧版像素级对齐；
 * - 极窄视窗（如阔折叠外屏 / 分屏窄窗）在高缩放比下按可用宽度自适应封顶，防止文字换行或溢出；
 * - 仅显示单行倍速时自动切为紧凑胶囊圆角并同步收束 `Tabs` 高度，大幅减少非全屏画面遮挡。
 */
export function resolveLongPressHudMetrics(
  scalePct: number,
  showSpeeds: boolean,
  showHint: boolean,
  stageW: number,
  isStory: boolean = false
): LongPressHudMetrics {
  const normPct: number = normalizeLongPressHudScalePct(scalePct);
  const rawScale: number = normPct / 100;
  const safeStageW: number = Number.isFinite(stageW) && stageW > 0 ? stageW : 360;
  const widthBudget: number = Math.max(120, safeStageW - 16);

  const estBaseContentW: number = showSpeeds
    ? (isStory ? 210 : 244)
    : (showHint ? 196 : 148);
  const maxScaleByWidth: number = widthBudget / estBaseContentW;
  const s: number = clampRange(Math.min(rawScale, maxScaleByWidth), 0.55, 1.3);

  const isMinimalPill: boolean = !showSpeeds && !showHint;
  const rowCount: number = 1 + (showSpeeds ? 1 : 0) + (showHint ? 1 : 0);

  const mainIconSize: number = clampRange(roundHalf(14 * s), 9.5, 19);
  const mainFontSize: number = clampRange(roundHalf(12 * s), 9, 16);
  const mainRowSpace: number = clampRange(roundHalf(6 * s), 3.5, 8);
  const speedFontSize: number = clampRange(roundHalf((isStory ? 11 : 10.5) * s), 8, 14.5);
  const speedRowSpace: number = clampRange(roundHalf((isStory ? 8 : 6) * s), 3.5, 10.5);
  const hintIconSize: number = clampRange(roundHalf(11 * s), 8, 14.5);
  const hintFontSize: number = clampRange(roundHalf(10.5 * s), 8, 13.5);
  const hintRowSpace: number = clampRange(roundHalf(4 * s), 2.5, 5.5);
  const columnSpace: number = clampRange(roundHalf(5 * s), 2.5, 7);

  const basePadH: number = isMinimalPill ? 11 : (isStory ? 16 : 14);
  const basePadV: number = isMinimalPill ? 5.5 : (isStory ? 8 : 7);
  const padH: number = clampRange(roundHalf(basePadH * s), isMinimalPill ? 7 : 8.5, 21);
  const padV: number = clampRange(roundHalf(basePadV * s), isMinimalPill ? 3.5 : 4, 11);
  const borderRadius: number = isMinimalPill
    ? HUD_RADIUS_PILL
    : clampRange(Math.round(HUD_RADIUS_CARD * s), 10, 20);

  const mainRowH: number = Math.ceil(mainFontSize * 1.45);
  const speedRowH: number = showSpeeds ? (columnSpace + Math.ceil(speedFontSize * 1.45)) : 0;
  const hintRowH: number = showHint ? (columnSpace + Math.ceil(hintFontSize * 1.45)) : 0;
  const estCardH: number = padV * 2 + mainRowH + speedRowH + hintRowH;
  const hostHeight: number = Math.max(36, Math.ceil(estCardH + 20));
  const rawHostW: number = Math.ceil(estBaseContentW * s + 24);
  const hostWidth: number = Math.min(Math.max(120, safeStageW - 12), Math.max(116, rawHostW));

  return {
    effectiveScale: s,
    showSpeeds,
    showHint,
    isMinimalPill,
    rowCount,
    mainIconSize,
    mainFontSize,
    mainRowSpace,
    speedFontSize,
    speedRowSpace,
    hintIconSize,
    hintFontSize,
    hintRowSpace,
    columnSpace,
    padH,
    padV,
    borderRadius,
    hostWidth,
    hostHeight
  };
}

export function longPressHudScaleQuickLabel(pct: number): string {
  const norm: number = normalizeLongPressHudScalePct(pct);
  if (norm === 70) {
    return '超小 70%';
  }
  if (norm === 85) {
    return '紧凑 85%';
  }
  if (norm === 100) {
    return '标准 100%';
  }
  if (norm === 115) {
    return '放大 115%';
  }
  return norm + '%';
}

export function longPressHudAutoHideModeLabel(mode: string): string {
  const norm: LongPressHudAutoHideMode = normalizeLongPressHudAutoHideMode(mode);
  if (norm === LONG_PRESS_HUD_AUTO_HIDE_NON_FS) {
    return '仅非全屏自动隐藏';
  }
  if (norm === LONG_PRESS_HUD_AUTO_HIDE_ALWAYS) {
    return '全部自动隐藏';
  }
  return '常驻显示（默认）';
}

export function longPressHudAutoHideModeShortLabel(mode: string): string {
  const norm: LongPressHudAutoHideMode = normalizeLongPressHudAutoHideMode(mode);
  if (norm === LONG_PRESS_HUD_AUTO_HIDE_NON_FS) {
    return '非全屏隐藏';
  }
  if (norm === LONG_PRESS_HUD_AUTO_HIDE_ALWAYS) {
    return '自动隐藏';
  }
  return '常驻';
}

export function formatLongPressHudAutoHideMs(ms: number): string {
  const norm: number = normalizeLongPressHudAutoHideMs(ms);
  const sec: number = norm / 1000;
  const text: string = Number.isInteger(sec) ? String(sec) : sec.toFixed(1);
  return text + ' 秒';
}

export function formatLongPressHudAutoHideShortMs(ms: number): string {
  const norm: number = normalizeLongPressHudAutoHideMs(ms);
  const sec: number = norm / 1000;
  const text: string = Number.isInteger(sec) ? String(sec) : sec.toFixed(1);
  return text + 's';
}

export function formatLongPressHudContentLabel(showSpeeds: boolean, showHint: boolean): string {
  if (showSpeeds && showHint) {
    return '完整';
  }
  if (showSpeeds && !showHint) {
    return '倍速+档位';
  }
  if (!showSpeeds && showHint) {
    return '倍速+提示';
  }
  return '极简仅倍速';
}

export function formatLongPressHudSummary(
  scalePct: number,
  showSpeeds: boolean,
  showHint: boolean,
  autoHideMode: string,
  autoHideMs: number
): string {
  const normScale: number = normalizeLongPressHudScalePct(scalePct);
  const contentPart: string = formatLongPressHudContentLabel(showSpeeds, showHint);
  const normMode: LongPressHudAutoHideMode = normalizeLongPressHudAutoHideMode(autoHideMode);
  const hidePart: string = normMode === LONG_PRESS_HUD_AUTO_HIDE_OFF
    ? '常驻'
    : ((normMode === LONG_PRESS_HUD_AUTO_HIDE_NON_FS ? '非全屏 ' : '全场景 ')
      + formatLongPressHudAutoHideShortMs(autoHideMs) + ' 隐藏');
  return normScale + '% · ' + contentPart + ' · ' + hidePart;
}
