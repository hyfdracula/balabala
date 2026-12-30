import { BREAKPOINT_SM_END, isCompactHeight } from '../../common/Adaptive';
import { resolveEffectiveVideoAspectMode } from '../../core/player/PlaybackTransport';

/**
 * 非全屏填充模式自适应视窗与全屏横屏填充保原比例纯逻辑规则（零 HarmonyOS SDK / ArkUI 依赖，可直接在 Node 回归单测）：
 * - 当画面比例为「填充（fill）」且处于非全屏竖向堆叠布局时：
 *   1. 仅对严格横屏内容（videoW > videoH * 1.05，如 4:3 / 16:10 / 3:2 / 16:9 / 18:9 / 21:9）按片源真实宽高比
 *      自适应调整非全屏视窗高度（参照官方样式，在安全上下界内消除黑边与无谓裁切）；
 *   2. 对竖屏及方形内容（9:16 / 3:4 / 4:5 / 1:1 等，videoW <= videoH * 1.05）不触发非全屏视窗拉伸，
 *      同时在非全屏阶段将「填充」自动收敛为「适应（fit）」，避免竖屏画面在半屏视窗被大幅裁切；
 *      进入全屏或 Story 竖屏连刷后，用户配置的竖屏画面比例仍照常生效。
 */

/** 设置开关「非全屏填充自适应视窗（仅横屏生效）」默认值（默认开启，仅 fill 模式介入，对默认 fit 零影响） */
export const PLAYER_NON_FS_FILL_ADAPTIVE_DEFAULT: boolean = true;

/** 设置开关「横屏填充全屏保持原比例」默认值（默认开启：横屏/方形视频设为 fill 时进全屏保持原比例不裁切，仍可在全屏工具箱手动切换） */
export const PLAYER_LANDSCAPE_FS_FILL_KEEP_FIT_DEFAULT: boolean = true;

/** 严格横屏内容判定阈值（与 PlayerFsOrientSwitchRules.playerIsLandscapeVideo 严格对称，与竖屏下拉放大 0.98 互斥） */
export const LANDSCAPE_CONTENT_ASPECT_THRESHOLD: number = 1.05;

/** 非全屏横屏自适应视窗的常规屏幕最小安全高度（vp），保障顶栏、居中播控与底栏进度条无挤压重叠 */
export const NON_FS_FILL_ADAPTIVE_MIN_HEIGHT_VP: number = 160;

/** 非全屏横屏自适应视窗的极矮短屏（compactHeight）最小安全高度（vp） */
export const NON_FS_FILL_ADAPTIVE_COMPACT_MIN_HEIGHT_VP: number = 120;

/** 非全屏横屏自适应视窗底部信息区最低保底高度（vp），确保页签栏与简介/评论区始终可读 */
export const NON_FS_FILL_ADAPTIVE_MIN_PANEL_HEIGHT_VP: number = 232;

export interface NonFsEffectiveAspectInput {
  aspectMode: string;
  isFullscreen: boolean;
  videoW: number;
  videoH: number;
  adaptiveFillEnabled?: boolean;
}

export interface NonFsFillAdaptiveStageInput {
  winW: number;
  winH: number;
  topInset: number;
  default16x9H: number;
  isFullscreen: boolean;
  isWideSplit: boolean;
  audioOnlyMode?: boolean;
  videoW: number;
  videoH: number;
  aspectMode: string;
  adaptiveFillEnabled?: boolean;
  /** 手动播放首帧前是否锁定标准 16:9 封面舞台，待出帧后再按 4:3/21:9 真实比例自适应（#778） */
  holdDefaultStageForManualCover?: boolean;
}

export interface NonFsFillAdaptiveStageResult {
  active: boolean;
  stageH: number;
  clampedMin: boolean;
  clampedMax: boolean;
}

/**
 * 判断片源是否为严格横屏内容（videoW > videoH * 1.05）：
 * - 涵盖 5:4 / 4:3 / 3:2 / 16:10 / 16:9 / 18:9 / 19.5:9 / 21:9 等所有常见横屏画幅；
 * - 严格排除 1:1 方形、4:5 / 3:4 / 9:16 等竖屏内容及无效分辨率。
 */
export function isStrictLandscapeContent(videoW: number, videoH: number): boolean {
  if (!Number.isFinite(videoW) || !Number.isFinite(videoH) || videoW <= 0 || videoH <= 0) {
    return false;
  }
  return videoW > videoH * LANDSCAPE_CONTENT_ASPECT_THRESHOLD;
}

/**
 * 解析当前播放态实际用于视频渲染框（`computeVideoRenderBox`）的有效画面比例模式：
 * - 全屏态或关闭「非全屏填充自适应」开关时，原样保留用户配置/选择的 `aspectMode`；
 * - 非全屏态且开关开启时，若当前为 `'fill'` 且片源非严格横屏（竖屏 / 1:1 方形 / 未就绪无效尺寸），
 *   自动安全收敛为 `'fit'` 完整显示原始画幅，避免非全屏竖屏内容被上下裁切。
 */
export function resolveNonFullscreenEffectiveAspectMode(input: NonFsEffectiveAspectInput): string {
  const mode: string = input.aspectMode !== '' ? input.aspectMode : 'fit';
  if (input.adaptiveFillEnabled === false || input.isFullscreen) {
    return mode;
  }
  if (mode === 'fill' && !isStrictLandscapeContent(input.videoW, input.videoH)) {
    return 'fit';
  }
  return mode;
}

/**
 * 判断当前是否处于「非全屏竖屏/方形内容填充防裁切生效」状态（供工具箱提示与切换 Toast 复用）。
 */
export function isNonFullscreenPortraitFillGuarded(
  aspectMode: string,
  isFullscreen: boolean,
  videoW: number,
  videoH: number,
  adaptiveFillEnabled: boolean = true
): boolean {
  return adaptiveFillEnabled &&
    !isFullscreen &&
    aspectMode === 'fill' &&
    !isStrictLandscapeContent(videoW, videoH);
}

/**
 * 计算非全屏竖向堆叠布局下「填充」模式的横屏自适应视窗高度（vp）：
 * - 仅在开关开启、非全屏、非大屏左右分栏、非纯音频、`aspectMode === 'fill'` 且片源为严格横屏内容时激活；
 * - 竖屏与方形内容一律不激活（避免 9:16 视窗拉伸至近乎全屏），仍由既有 16:9 / 竖屏半屏展开机制管理；
 * - 横屏内容按 `round(winW * videoH / videoW)` 贴合片源真实比例，同时受 `[minH, maxH]` 与底部信息区最低 232vp 安全保护。
 */
export function resolveNonFullscreenFillAdaptiveStageHeight(
  input: NonFsFillAdaptiveStageInput
): NonFsFillAdaptiveStageResult {
  const safeDefaultH: number = Number.isFinite(input.default16x9H) && input.default16x9H > 80
    ? Math.round(input.default16x9H)
    : 219;
  if (input.adaptiveFillEnabled === false ||
    input.holdDefaultStageForManualCover === true ||
    input.isFullscreen ||
    input.isWideSplit ||
    input.audioOnlyMode === true ||
    input.aspectMode !== 'fill' ||
    !isStrictLandscapeContent(input.videoW, input.videoH)) {
    return {
      active: false,
      stageH: safeDefaultH,
      clampedMin: false,
      clampedMax: false
    };
  }
  const w: number = Number.isFinite(input.winW) && input.winW > 100 ? input.winW : 390;
  const h: number = Number.isFinite(input.winH) && input.winH > 100 ? input.winH : 844;
  const top: number = Number.isFinite(input.topInset) && input.topInset >= 0 ? input.topInset : 0;
  const availH: number = Math.max(200, h - top);
  const naturalH: number = Math.round(w * (input.videoH / input.videoW));

  let minH: number;
  let maxH: number;
  if (isCompactHeight(h)) {
    minH = NON_FS_FILL_ADAPTIVE_COMPACT_MIN_HEIGHT_VP;
    maxH = Math.max(126, Math.round(availH * 0.48));
  } else {
    const maxRatio: number = (w >= BREAKPOINT_SM_END && h >= BREAKPOINT_SM_END) ? 0.50 : 0.44;
    const ratioMaxH: number = Math.max(200, Math.round(h * maxRatio));
    const panelGuardH: number = Math.max(180, Math.floor(availH - NON_FS_FILL_ADAPTIVE_MIN_PANEL_HEIGHT_VP));
    maxH = Math.max(NON_FS_FILL_ADAPTIVE_MIN_HEIGHT_VP, Math.min(ratioMaxH, panelGuardH));
    minH = Math.min(maxH, NON_FS_FILL_ADAPTIVE_MIN_HEIGHT_VP);
  }

  const stageH: number = Math.max(minH, Math.min(maxH, naturalH));
  return {
    active: true,
    stageH: stageH,
    clampedMin: naturalH < minH,
    clampedMax: naturalH > maxH
  };
}

export interface FullscreenFillEffectiveAspectInput {
  aspectMode: string;
  stageW: number;
  stageH: number;
  videoW: number;
  videoH: number;
  isFullscreen: boolean;
  fullStage?: boolean;
  landscapeFsFillKeepFit?: boolean;
  manualFullscreenFill?: boolean;
}

/**
 * 解析全屏舞台下「填充（fill）」模式的实际渲染比例（#727）：
 * - 仅在 `isFullscreen && aspectMode === 'fill'` 时介入，非全屏与其他模式原样透传；
 * - 全屏评论分栏（`fullStage === false`）舞台被挤压时一律收敛为 `'fit'` 防大幅裁切；
 * - 用户在当前全屏内主动点击「裁剪填充」（`manualFullscreenFill === true`）时尊重手动意图，立即生效 `'fill'`；
 * - 对非竖屏内容（横屏 16:9/4:3/21:9、方形 1:1 及首帧前未知分辨率）：
 *   - 开启「横屏填充全屏保持原比例」（默认开启）时自动收敛为 `'fit'` 完整保留画面零裁切；
 *   - 关闭开关时恢复经典横屏全屏裁切满屏（`stageW > stageH`），跨朝向竖屏全屏/方屏仍防 74% 极端裁切；
 * - 对竖屏内容（9:16 / 3:4）：同朝向竖屏全屏/Story 照常 `'fill'`，跨朝向横屏全屏防 80% 上下裁切。
 */
export function resolveFullscreenFillEffectiveAspectMode(input: FullscreenFillEffectiveAspectInput): string {
  const mode: string = input.aspectMode !== '' ? input.aspectMode : 'fit';
  if (!input.isFullscreen || mode !== 'fill') {
    return mode;
  }
  const fullStage: boolean = input.fullStage !== undefined ? input.fullStage : input.isFullscreen;
  if (!fullStage) {
    return 'fit';
  }
  if (input.manualFullscreenFill === true) {
    return 'fill';
  }
  const sw: number = Number.isFinite(input.stageW) && input.stageW > 1 ? input.stageW : 390;
  const sh: number = Number.isFinite(input.stageH) && input.stageH > 1 ? input.stageH : 220;
  const hasDim: boolean = Number.isFinite(input.videoW) && input.videoW > 0 &&
    Number.isFinite(input.videoH) && input.videoH > 0;
  const isPortraitVideo: boolean = hasDim && input.videoH > input.videoW * LANDSCAPE_CONTENT_ASPECT_THRESHOLD;
  if (!isPortraitVideo) {
    if (input.landscapeFsFillKeepFit !== false) {
      return 'fit';
    }
    return sw > sh ? 'fill' : 'fit';
  }
  return sh > sw ? 'fill' : 'fit';
}

/**
 * 判断当前是否处于「全屏填充模式自动保持原比例防裁切」生效状态（供工具箱提示与芯片选中态复用）。
 */
export function isFullscreenFillKeepFitGuarded(
  aspectMode: string,
  effectiveAspectMode: string | undefined,
  isFullscreen: boolean
): boolean {
  return isFullscreen && aspectMode === 'fill' && effectiveAspectMode === 'fit';
}

/**
 * 解析播放工具箱与全屏顶/底栏「画面比例」控件应当展示的高亮/当前档位：
 * - 当全屏下因防裁切守卫把默认 `'fill'` 收敛为 `'fit'` 时，对外展示 `'fit'`（默认适应），
 *   使「所见即所选」，且用户点击未选中的「裁剪填充」或循环切档即可立即触发本次全屏裁切满屏；
 * - 其他场景原样展示 `aspectMode`。
 */
export function resolveAspectToolboxSelectedMode(
  aspectMode: string,
  effectiveAspectMode: string | undefined,
  isFullscreen: boolean
): string {
  const mode: string = aspectMode !== '' ? aspectMode : 'fit';
  if (isFullscreenFillKeepFitGuarded(mode, effectiveAspectMode, isFullscreen)) {
    return 'fit';
  }
  return mode;
}

/**
 * 格式化播放工具箱「画面比例」行右侧状态文案（保持简洁，无字面量 Emoji）。
 */
export function formatAspectToolboxStatusHint(
  videoW: number,
  videoH: number,
  aspectMode: string,
  isFullscreen: boolean,
  isWideSplit: boolean,
  adaptiveFillEnabled: boolean,
  audioOnlyMode: boolean,
  effectiveMode?: string
): string {
  const base: string = videoW + ' \u00D7 ' + videoH;
  if (audioOnlyMode) {
    return base;
  }
  if (isFullscreenFillKeepFitGuarded(aspectMode, effectiveMode, isFullscreen)) {
    return base + ' \u00B7 全屏保持原比例';
  }
  if (isFullscreen || !adaptiveFillEnabled || aspectMode !== 'fill') {
    return base;
  }
  if (!isStrictLandscapeContent(videoW, videoH)) {
    return base + ' \u00B7 非全屏防裁切';
  }
  if (!isWideSplit && videoW > 0 && videoH > 0 && Math.abs((videoW / videoH) - (16 / 9)) > 0.03) {
    return base + ' \u00B7 视窗自适应';
  }
  return base;
}

export interface PlayerStageRenderAspectInput {
  aspectMode: string;
  stageW: number;
  stageH: number;
  videoW: number;
  videoH: number;
  isFullscreen: boolean;
  fullStage?: boolean;
  adaptiveFillEnabled?: boolean;
  landscapeFsFillKeepFit?: boolean;
  manualFullscreenFill?: boolean;
}

/**
 * 统一解算播放页/直播间/Story 舞台实际用于渲染与定位的有效画面比例
 * （融合 #663 非全屏填充防裁切 + #727 全屏横屏填充保持原比例与跨朝向防裁切 + #687 同朝向全屏拉伸门控）：
 * - 先执行非全屏竖屏/方形 `'fill'` 防裁切收敛；
 * - 再执行全屏 `'fill'` 横屏保持原比例及跨朝向/评论分栏防裁切收敛；
 * - 最后执行 `'stretch'` 同朝向全屏门控（点播全屏评论分栏下通过 `fullStage: false` 阻止拉伸变形）。
 */
export function resolvePlayerStageRenderAspectMode(input: PlayerStageRenderAspectInput): string {
  const afterNonFsGuard: string = resolveNonFullscreenEffectiveAspectMode({
    aspectMode: input.aspectMode,
    isFullscreen: input.isFullscreen,
    videoW: input.videoW,
    videoH: input.videoH,
    adaptiveFillEnabled: input.adaptiveFillEnabled
  });
  const fullStage: boolean = input.fullStage !== undefined ? input.fullStage : input.isFullscreen;
  const afterFsFillGuard: string = resolveFullscreenFillEffectiveAspectMode({
    aspectMode: afterNonFsGuard,
    stageW: input.stageW,
    stageH: input.stageH,
    videoW: input.videoW,
    videoH: input.videoH,
    isFullscreen: input.isFullscreen,
    fullStage: fullStage,
    landscapeFsFillKeepFit: input.landscapeFsFillKeepFit,
    manualFullscreenFill: input.manualFullscreenFill
  });
  return resolveEffectiveVideoAspectMode(
    afterFsFillGuard,
    input.stageW,
    input.stageH,
    input.videoW,
    input.videoH,
    fullStage
  );
}

/**
 * 格式化在播放页手动切换画面比例时的轻提示文案，向用户透明反馈非全屏竖屏防裁切、横屏视窗自适应、全屏手动裁切或同朝向全屏拉伸生效时机。
 */
export function formatAspectModeAppliedToast(
  aspectMode: string,
  aspectLabel: string,
  isFullscreen: boolean,
  isWideSplit: boolean,
  videoW: number,
  videoH: number,
  adaptiveFillEnabled: boolean,
  effectiveMode?: string,
  landscapeFsFillKeepFit?: boolean
): string {
  const isPort: boolean = Number.isFinite(videoW) && videoW > 0 && Number.isFinite(videoH) && videoH > 0 && videoH > videoW * LANDSCAPE_CONTENT_ASPECT_THRESHOLD;
  if (aspectMode === 'stretch' && effectiveMode !== undefined && effectiveMode !== 'stretch') {
    return '画面比例：' + aspectLabel + (isPort ? '（竖屏全屏时生效）' : '（横屏全屏时生效）');
  }
  if (isFullscreen && aspectMode === 'fill') {
    if (effectiveMode !== undefined && effectiveMode !== 'fill') {
      return '画面比例：' + aspectLabel + '（分栏下保持原比例防裁切）';
    }
    if (landscapeFsFillKeepFit === true && !isPort) {
      return '画面比例：' + aspectLabel + '（本次全屏生效）';
    }
  }
  if (adaptiveFillEnabled && !isFullscreen && aspectMode === 'fill') {
    if (!isStrictLandscapeContent(videoW, videoH)) {
      return '画面比例：' + aspectLabel + '（非全屏竖屏保持完整画面，全屏后生效）';
    }
    if (!isWideSplit && videoW > 0 && videoH > 0 && Math.abs((videoW / videoH) - (16 / 9)) > 0.03) {
      return '画面比例：' + aspectLabel + '（已自适应视窗比例）';
    }
  }
  return '画面比例：' + aspectLabel;
}

/** 格式化设置页「非全屏填充自适应视窗」副标题（精简模式与完整模式共用）。 */
export function formatNonFsFillAdaptiveSubtitle(enabled: boolean, compact: boolean = false): string {
  if (compact) {
    return enabled
      ? '画面比例设为「填充」时，非全屏横屏视频自动按片源比例调整视窗，竖屏/方形内容非全屏防裁切（全屏照常生效）'
      : '已关闭：非全屏保持固定 16:9 视窗，所有内容按所选画面比例直接裁切显示';
  }
  return enabled
    ? '画面比例为「填充」时，非全屏仅对横屏内容自适应调整视窗比例（对齐官方，零黑边不裁切）；竖屏/方形内容在非全屏保持完整显示不裁切、不拉伸视窗，进入全屏后照常生效（默认开启）'
    : '关闭后恢复经典固定 16:9 非全屏视窗，横屏与竖屏内容均按所选画面比例直接裁切显示';
}

/** 格式化设置页「横屏填充全屏保持原比例」副标题（精简模式与完整模式共用）。 */
export function formatLandscapeFsFillKeepFitSubtitle(enabled: boolean, compact: boolean = false): string {
  if (compact) {
    return enabled
      ? '横屏视频默认比例设为「填充」时，进入全屏自动保持原比例不做裁切（仍可在全屏工具箱手动开启填充）'
      : '已关闭：横屏视频设为「填充」时，横屏全屏将按等比放大裁切铺满屏幕';
  }
  return enabled
    ? '横屏及方形视频默认画面比例为「填充」时，进入全屏自动保持默认适应比例不做裁切（兼顾非全屏视窗自适应与全屏完整画幅）；如需单次铺满，可在全屏工具箱手动点击「裁剪填充」（默认开启）'
    : '关闭后恢复经典横屏全屏裁切铺满模式（跨朝向竖屏全屏与评论分栏仍防过度裁切）';
}
