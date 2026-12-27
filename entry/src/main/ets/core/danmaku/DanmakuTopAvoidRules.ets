/**
 * 弹幕顶部控制栏动态避让与垂直轨道排布纯逻辑规则（零 HarmonyOS SDK 依赖，可直接在 Node 回归单测验证）：
 * - 解决点播播放页（`PlayerPage`）与直播播放页（`LivePlayerPage`）在唤出顶部控制栏期间，
 *   密集弹幕从舞台顶边（`topMargin = 2vp`）起排直接与顶部「在线人数 / 竖屏刷 / 弹幕 / 清晰度 / 倍速 / 字幕」等控件文字重叠遮挡的问题（#714）；
 * - 隐藏控制栏、锁屏或收起视频时避让量严格归零，100% 保留既有贴顶观影体验与「顶部起始边距 = 0」贴边约定（不回归 #671 / #672）；
 * - 在画布内部直接动态平移轨道起点而非改变 Canvas 尺寸，彻底规避点击显隐控条时的 Canvas 重建闪烁、自适应字号跳变与点选弹幕坐标错位；
 * - 控条显现下推轨道起点时，优先保留用户配置的弹幕显示区域厚度（受底部安全下界保护），避免轻触屏幕唤出控条瞬间误删已有轨道弹幕。
 */

export const DANMAKU_AVOID_TOP_CONTROLS_DEFAULT: boolean = false;

export interface PlayerDanmakuTopAvoidInput {
  /** 是否启用「唤出顶部控制栏时弹幕下移避让」（未传默认 true 保持底层几何直调兼容；业务侧默认传 false 遵守新旧体验并存） */
  enabled?: boolean;
  /** 顶栏控件当前是否处于可见态（`controlsVisible && !screenLocked && !videoCollapsed`） */
  controlsVisible: boolean;
  /** 视频舞台逻辑高度（vp） */
  stageH: number;
  /** 弹幕画布外层已叠加的静态顶部安全内边距（`danmakuTopSafePad`，含状态栏/宽居中物理刘海，vp） */
  danmakuTopSafePadVp: number;
  /** 顶栏宿主容器总高度（`PlayerControlVerticalMetrics.topHostHeight`，vp） */
  topHostHeightVp: number;
  /** 顶栏容器底部透明渐隐留白（`PlayerControlVerticalMetrics.topPadBottom`，vp） */
  topPadBottomVp: number;
  /** 是否处于矮舞台紧凑排版（`PlayerControlVerticalMetrics.tightStage`） */
  tightStage: boolean;
}

export interface LiveDanmakuTopAvoidInput {
  /** 是否启用「唤出顶部控制栏时弹幕下移避让」（未传默认 true；业务侧默认传 false） */
  enabled?: boolean;
  /** 直播顶栏控件当前是否处于可见态（`controlsVisible && !screenLocked`） */
  controlsVisible: boolean;
  /** 直播舞台逻辑高度（vp） */
  stageH: number;
  /** 弹幕画布外层已叠加的静态顶部安全内边距（`danmakuTopSafePad`，vp） */
  danmakuTopSafePadVp: number;
  /** 直播顶栏距舞台顶部的内边距（`resolveLiveFsTopPad(...)`，vp） */
  topBarPadTopVp: number;
  /** 直播顶栏主按钮行高（`LiveControlMetrics.btnSize`，vp） */
  topBarBtnSizeVp: number;
}

/** 统一判定当前帧是否应触发弹幕顶部控制栏避让（默认关闭以保持稳定贴顶显示，避免随控条显隐上下跳动）。 */
export function shouldAvoidTopControlsOnDanmaku(
  enabled: boolean | undefined,
  controlsVisible: boolean
): boolean {
  return enabled !== false && controlsVisible;
}

/** 弹幕显示区域占比简短文案（零 SDK 依赖，与设置面板及工具箱共用单一口径）。 */
export function formatDanmakuAreaLabel(ratio: number): string {
  if (!Number.isFinite(ratio) || ratio <= 0) {
    return '跟随全局';
  }
  if (ratio <= 0.2) {
    return '1/6 屏';
  }
  if (ratio <= 0.29) {
    return '1/4 屏';
  }
  if (ratio <= 0.42) {
    return '1/3 屏';
  }
  if (ratio <= 0.62) {
    return '半屏';
  }
  if (ratio <= 0.88) {
    return '3/4 屏';
  }
  return '满屏';
}

/** 生成弹幕快捷入口与设置摘要文案（兼顾点播与直播独立区域，并体现避让顶栏开关状态）。 */
export function formatDanmakuPositionSummary(
  danmakuOn: boolean,
  areaRatio: number,
  avoidTopControls: boolean,
  isLive: boolean = false,
  liveAreaRatio: number = 0
): string {
  if (!danmakuOn) {
    return '已关闭';
  }
  const effectiveArea: number = (isLive && Number.isFinite(liveAreaRatio) && liveAreaRatio > 0)
    ? liveAreaRatio
    : areaRatio;
  const areaLabel: string = formatDanmakuAreaLabel(effectiveArea);
  return avoidTopControls ? (areaLabel + ' · 避顶栏') : areaLabel;
}

export interface DanmakuVerticalBand {
  /** 最终生效的画布内顶部起排边距（vp） */
  topPadVp: number;
  /** 最终生效的最大弹幕轨道数（>= 1） */
  maxLanes: number;
}

export const DANMAKU_TOP_CONTROLS_AVOID_MAX_VP: number = 180;
export const DANMAKU_TOP_CONTROLS_AVOID_STAGE_RATIO: number = 0.48;

function clampTopControlsAvoidToCanvas(
  rawCanvasAvoid: number,
  stageH: number,
  danmakuTopSafePadVp: number
): number {
  const safeRaw: number = Number.isFinite(rawCanvasAvoid) && rawCanvasAvoid > 0 ? Math.round(rawCanvasAvoid) : 0;
  if (safeRaw <= 0) {
    return 0;
  }
  const safeStageH: number = Number.isFinite(stageH) && stageH > 0 ? stageH : 0;
  const safeTopPad: number = Number.isFinite(danmakuTopSafePadVp) && danmakuTopSafePadVp > 0 ? danmakuTopSafePadVp : 0;
  if (safeStageH <= 0) {
    return Math.min(DANMAKU_TOP_CONTROLS_AVOID_MAX_VP, safeRaw);
  }
  const availCanvasH: number = Math.max(0, safeStageH - safeTopPad);
  const maxAvoid: number = Math.min(
    DANMAKU_TOP_CONTROLS_AVOID_MAX_VP,
    Math.floor(availCanvasH * DANMAKU_TOP_CONTROLS_AVOID_STAGE_RATIO)
  );
  return Math.max(0, Math.min(maxAvoid, safeRaw));
}

/**
 * 计算点播播放页（`PlayerPage`）在顶部控件可见时，弹幕画布内部需要追加的顶部避让高度（画布局部坐标，vp）：
 * - 基于 `geoPlayerControlVerticalMetrics` 的精确内容底边（自动涵盖顶栏行一 + 第二行在线/状态胶囊 + 360 全景栏 + 按键缩放/极简模式）；
 * - 自动扣除画布外层已应用的 `danmakuTopSafePadVp`（状态栏 / 宽居中刘海），避免宽屏分栏与竖屏全屏重复叠加顶距。
 */
export function resolvePlayerDanmakuTopControlsAvoid(input: PlayerDanmakuTopAvoidInput): number {
  if (!shouldAvoidTopControlsOnDanmaku(input.enabled, input.controlsVisible)) {
    return 0;
  }
  const safeStageH: number = Number.isFinite(input.stageH) && input.stageH > 0 ? input.stageH : 0;
  const safeTopPad: number = Number.isFinite(input.danmakuTopSafePadVp) && input.danmakuTopSafePadVp > 0
    ? input.danmakuTopSafePadVp
    : 0;
  const safeHostH: number = Number.isFinite(input.topHostHeightVp) && input.topHostHeightVp > 0
    ? input.topHostHeightVp
    : 0;
  const safePadBot: number = Number.isFinite(input.topPadBottomVp) && input.topPadBottomVp >= 0
    ? input.topPadBottomVp
    : 0;
  const topHaloExtra: number = input.tightStage ? 2 : 4;
  const contentBottomStageY: number = Math.max(0, safeHostH - safePadBot - topHaloExtra);
  if (contentBottomStageY <= 0) {
    return 0;
  }
  const clearanceGapVp: number = input.tightStage ? 4 : (safeStageH >= 300 ? 8 : 6);
  const desiredStageStartY: number = contentBottomStageY + clearanceGapVp;
  const rawCanvasAvoid: number = Math.max(0, Math.round(desiredStageStartY - safeTopPad));
  return clampTopControlsAvoidToCanvas(rawCanvasAvoid, safeStageH, safeTopPad);
}

/**
 * 计算直播播放页（`LivePlayerPage`）在顶部工具栏可见时，弹幕画布内部需要追加的顶部避让高度（画布局部坐标，vp）：
 * - 精准覆盖直播半屏（手机/平板）、宽屏分栏、横屏全屏与竖屏全屏的全部顶栏偏移与按键缩放档位；
 * - 隐藏控条或锁屏态严格返回 0。
 */
export function resolveLiveDanmakuTopControlsAvoid(input: LiveDanmakuTopAvoidInput): number {
  if (!shouldAvoidTopControlsOnDanmaku(input.enabled, input.controlsVisible)) {
    return 0;
  }
  const safeStageH: number = Number.isFinite(input.stageH) && input.stageH > 0 ? input.stageH : 0;
  const safeTopPad: number = Number.isFinite(input.danmakuTopSafePadVp) && input.danmakuTopSafePadVp > 0
    ? input.danmakuTopSafePadVp
    : 0;
  const safeBarTop: number = Number.isFinite(input.topBarPadTopVp) && input.topBarPadTopVp >= 0
    ? input.topBarPadTopVp
    : 6;
  const safeBtnSize: number = Number.isFinite(input.topBarBtnSizeVp) && input.topBarBtnSizeVp > 0
    ? input.topBarBtnSizeVp
    : 34;
  const tightStage: boolean = safeStageH > 0 && safeStageH < 200;
  const clearanceGapVp: number = tightStage ? 4 : (safeStageH >= 300 ? 8 : 6);
  const desiredStageStartY: number = safeBarTop + safeBtnSize + clearanceGapVp;
  const rawCanvasAvoid: number = Math.max(0, Math.round(desiredStageStartY - safeTopPad));
  return clampTopControlsAvoidToCanvas(rawCanvasAvoid, safeStageH, safeTopPad);
}

/**
 * 计算直播播放页在底栏控件可见时的弹幕底部安全避让高度（vp）：
 * - 控条隐藏或锁屏时返回 0 保持既有满屏底边行为；
 * - 控条可见时保护底部播放/人气/发弹幕/全屏行不被大区域或全屏直播弹幕覆盖。
 */
export function resolveLiveDanmakuBottomAvoid(
  controlsVisible: boolean,
  isFullscreenOrWideSplit: boolean,
  isLandscapeFs: boolean,
  bottomInsetVp: number,
  btnSizeVp: number
): number {
  if (!controlsVisible) {
    return 0;
  }
  const safeBtn: number = Number.isFinite(btnSizeVp) && btnSizeVp > 0 ? btnSizeVp : 34;
  const safeBotInset: number = (!isLandscapeFs && isFullscreenOrWideSplit && Number.isFinite(bottomInsetVp) && bottomInsetVp > 0)
    ? bottomInsetVp
    : 0;
  const barBottomPad: number = isFullscreenOrWideSplit ? (isLandscapeFs ? 14 : 10) : 10;
  return Math.max(44, Math.min(128, Math.round(safeBtn + barBottomPad + safeBotInset + 8)));
}

/**
 * 在 `DanmakuOverlay` 内部统一解算当前生效的顶部起排边距与最大轨道数：
 * - 当 `controlsTopAvoidVp <= userTopPadVp`（含控条隐藏时 `0`），计算结果与历史公式逐像素一致；
 * - 当顶部控条临时下推起排点时，优先保持用户设定的显示区域带高（以底边 `bottomPadVp` 为硬上限），
 *   避免唤出控条瞬间无谓裁杀已在屏幕中滚动的下半区轨道弹幕。
 */
export function resolveDanmakuVerticalBand(
  canvasH: number,
  displayArea: number,
  lineHeight: number,
  userTopPadVp: number,
  controlsTopAvoidVp: number,
  bottomPadVp: number
): DanmakuVerticalBand {
  const safeH: number = Number.isFinite(canvasH) && canvasH > 0 ? canvasH : 0;
  const safeLineH: number = Math.max(10, Number.isFinite(lineHeight) ? lineHeight : 20);
  const areaRatio: number = Math.max(0.15, Math.min(1.0, Number.isFinite(displayArea) ? displayArea : 0.35));
  const safeUserTop: number = Math.max(0, Math.min(48, Math.round(Number.isFinite(userTopPadVp) ? userTopPadVp : 2)));
  const rawCtrlAvoid: number = Number.isFinite(controlsTopAvoidVp) && controlsTopAvoidVp > 0
    ? controlsTopAvoidVp
    : 0;
  const safeBottom: number = Math.max(0, Number.isFinite(bottomPadVp) ? bottomPadVp : 10);

  const maxAllowedTop: number = safeH > 0
    ? Math.max(
      safeUserTop,
      Math.min(
        DANMAKU_TOP_CONTROLS_AVOID_MAX_VP,
        Math.floor(safeH * DANMAKU_TOP_CONTROLS_AVOID_STAGE_RATIO),
        Math.max(safeUserTop, safeH - safeBottom - safeLineH)
      )
    )
    : Math.min(DANMAKU_TOP_CONTROLS_AVOID_MAX_VP, rawCtrlAvoid);
  const effectiveTop: number = Math.max(safeUserTop, Math.min(rawCtrlAvoid, maxAllowedTop));

  if (safeH <= 0) {
    return {
      topPadVp: effectiveTop,
      maxLanes: 1
    };
  }

  const baseUsableH: number = Math.max(safeLineH, safeH * areaRatio - safeUserTop);
  const availBelowTop: number = Math.max(safeLineH, safeH - effectiveTop - safeBottom);
  const usableH: number = effectiveTop > safeUserTop
    ? Math.min(baseUsableH, availBelowTop)
    : baseUsableH;
  return {
    topPadVp: effectiveTop,
    maxLanes: Math.max(1, Math.floor(usableH / safeLineH))
  };
}

/**
 * 播放期间顶部控件避让高度平滑步进（指数缓出，约 160ms 收敛，与播控淡入淡出动效节奏对齐）：
 * - 暂停、空画布或转场期传入 `instant = true` 立即落位，确保暂停态与首帧零延迟精准避让；
 * - 帧率无关（兼容 60 / 90 / 120Hz LTPO），收敛后零额外开销。
 */
export function stepSmoothTopControlsAvoid(
  currentVp: number,
  targetVp: number,
  dtSec: number,
  instant: boolean
): number {
  const safeTarget: number = Number.isFinite(targetVp) && targetVp > 0 ? targetVp : 0;
  if (instant || !Number.isFinite(currentVp)) {
    return safeTarget;
  }
  const diff: number = safeTarget - currentVp;
  if (Math.abs(diff) <= 0.5) {
    return safeTarget;
  }
  const safeDt: number = Number.isFinite(dtSec) && dtSec > 0 ? Math.min(0.05, dtSec) : 0.016;
  const alpha: number = 1 - Math.exp(-safeDt * 24);
  const next: number = currentVp + diff * alpha;
  return Math.abs(safeTarget - next) <= 0.5 ? safeTarget : next;
}
