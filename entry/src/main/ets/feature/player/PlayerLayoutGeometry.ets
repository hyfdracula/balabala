import {
  BREAKPOINT_SM_END,
  DUAL_SPLIT_DEFAULT_RATIO,
  DUAL_SPLIT_MAX_RATIO,
  DUAL_SPLIT_MIN_RATIO,
  WIDE_SPLIT_DEFAULT_RATIO,
  WIDE_SPLIT_MAX_RATIO,
  WIDE_SPLIT_MIN_RATIO,
  isCompactHeight,
  isCompactWidth,
  isSquareOrWideScreen,
  normalizeDualSplitRatio,
  normalizeWideSplitRatio,
  resolveListColumns
} from '../../common/Adaptive';
import {
  FS_TOP_PAD_MAX,
  FS_TOP_PAD_MIN,
  FsClockFloatCorner,
  PORTRAIT_FS_TOP_OFFSET_MAX,
  PORTRAIT_FS_TOP_OFFSET_MIN
} from './PlayerControlLayout';
import { CutoutRectVp, WindowCutoutSnapshot } from '../../common/SafeArea';

export {
  DUAL_SPLIT_DEFAULT_RATIO,
  DUAL_SPLIT_MAX_RATIO,
  DUAL_SPLIT_MIN_RATIO,
  WIDE_SPLIT_DEFAULT_RATIO,
  WIDE_SPLIT_MAX_RATIO,
  WIDE_SPLIT_MIN_RATIO,
  normalizeDualSplitRatio,
  normalizeWideSplitRatio
};

/** 折叠屏/大屏下方双栏拖动时左简介/右评论两栏硬保护下限 */
export const DUAL_SPLIT_DRAG_MIN_LEFT_VP: number = 240;
export const DUAL_SPLIT_DRAG_MIN_RIGHT_VP: number = 260;

/** 横屏左右分栏默认态右栏可读下限（防止 820~880vp 较窄宽屏被挤窄） */
export const WIDE_SPLIT_DEFAULT_MIN_RIGHT_VP: number = 300;
/** 横屏左右分栏默认态右栏上限（防止 2in1 超宽屏评论区过度拉伸） */
export const WIDE_SPLIT_DEFAULT_MAX_RIGHT_VP: number = 460;
/** 横屏左右分栏拖动时左/右两栏硬保护下限 */
export const WIDE_SPLIT_DRAG_MIN_LEFT_VP: number = 400;
export const WIDE_SPLIT_DRAG_MIN_RIGHT_VP: number = 276;
/** 拖动靠近默认比例时的磁吸吸附阈值（vp） */
export const WIDE_SPLIT_SNAP_THRESHOLD_VP: number = 8;
/** 从默认位置起手需拖离该距离后才重新激活磁吸，避免微调起步粘滞 */
export const WIDE_SPLIT_SNAP_LEAVE_VP: number = 14;

export interface SplitStageBounds {
  minLeftW: number;
  maxLeftW: number;
  defaultLeftW: number;
  isPortraitSplit: boolean;
}

export interface SplitDragStepResult {
  stageW: number;
  ratio: number;
  snappedToDefault: boolean;
  hitMinBound: boolean;
  hitMaxBound: boolean;
  hasLeftDefaultDetent: boolean;
  leftPct: number;
  rightPct: number;
}

/**
 * 播放页多端布局几何快照（直板 / 折叠屏内外屏 / 阔折叠 / 平板 / 2in1）。
 * 由 `PlayerPage` 每次布局计算时组装，所有几何判断均为纯函数，便于单元测试锁死多端尺寸不回归。
 */
export interface PlayerViewport {
  winW: number;
  winH: number;
  stageW: number;
  stageH: number;
  panelWinW: number;
  panelWinH: number;
  topInset: number;
  isFullscreen: boolean;
  isLive: boolean;
  videoW: number;
  videoH: number;
  /** 折叠屏展开态 / 平板等大屏形态（来自 `SafeArea.isLargeScreenFormFactor()`） */
  largeScreen: boolean;
  /** 横屏左右分栏用户持久化视频区占比（0 或未传表示自动对齐官方默认 67.5%） */
  wideSplitRatio?: number;
  /** 竖屏视频左右分栏时的会话级临时视频区占比（0 或未传表示按真实比例自动铺满） */
  portraitSplitRatio?: number;
  /** 正在拖动分栏分隔条时的实时目标舞台宽度（vp，>0 时优先生效并按安全边界裁剪） */
  dragStageWidthVp?: number;
}

export const COLLAPSED_STAGE_HEIGHT_VP: number = 48;

function safeWinW(vp: PlayerViewport, fallback: number): number {
  return vp.winW > 100 ? vp.winW : fallback;
}

function safeWinH(vp: PlayerViewport, fallback: number): number {
  return vp.winH > 100 ? vp.winH : fallback;
}

export function geoIsPortraitVideo(videoW: number, videoH: number): boolean {
  return videoH > videoW * 1.05;
}

export function geoIsPortraitFullscreen(vp: PlayerViewport): boolean {
  return vp.isFullscreen && vp.winH >= vp.winW;
}

export function geoIsLandscapeFullscreen(vp: PlayerViewport): boolean {
  return vp.isFullscreen && vp.winW > vp.winH;
}

/**
 * 仅折叠屏展开态（Mate X / Pura X 等 600vp+ 近方/宽内屏）与平板支持竖屏视频左右分栏；
 * 避免旗舰直板机横屏（如 823x374vp）在全屏旋转临界帧误判为左右分栏导致 Flex 方向翻转。
 */
export function geoIsWideSplitViewportForPortrait(vp: PlayerViewport): boolean {
  return vp.largeScreen && vp.winW >= BREAKPOINT_SM_END;
}

export function geoIsPortraitSplitLayout(vp: PlayerViewport): boolean {
  return !vp.isFullscreen &&
    !vp.isLive &&
    geoIsPortraitVideo(vp.videoW, vp.videoH) &&
    geoIsWideSplitViewportForPortrait(vp);
}

/** 大屏横向左右分栏（左视频舞台 + 右信息栏），直板机横屏永不进入。 */
export function geoIsWideSplitLayout(vp: PlayerViewport): boolean {
  return (!vp.isFullscreen && vp.largeScreen && vp.winW >= 820 && vp.winW > vp.winH) ||
    geoIsPortraitSplitLayout(vp);
}

/**
 * 计算左右分栏时左侧视频舞台的安全边界与默认宽度：
 * - 竖屏视频分栏：默认按视频真实宽高比满高铺满（上限 62%，右栏保底 262/292vp），拖动最高可扩至 72%；
 * - 横屏宽屏分栏（三折叠展开态 / 平板 / 2in1）：默认对齐 B 站官方 67.5% : 32.5%（实测官方 1296/1920），
 *   右栏默认约束在 [300vp, 460vp] 舒适区间；拖动范围受 [48%, 78%] 且左 >= 400vp、右 >= 276vp 双重保护。
 */
export function geoSplitStageBounds(vp: PlayerViewport): SplitStageBounds {
  const w: number = vp.winW > 100 ? vp.winW : 840;
  if (geoIsPortraitSplitLayout(vp)) {
    const availH: number = vp.winH > 240 ? vp.winH : 760;
    const vRatio: number = (vp.videoW > 0 && vp.videoH > 0) ? (vp.videoW / vp.videoH) : (9 / 16);
    const idealW: number = Math.round(availH * vRatio);
    const minRightW: number = w >= 720 ? 292 : 262;
    const defaultMaxLeftW: number = Math.max(240, Math.min(Math.round(w * 0.62), w - minRightW));
    const dragMaxLeftW: number = Math.max(defaultMaxLeftW, Math.min(Math.round(w * 0.72), w - minRightW));
    const minLeftW: number = Math.min(defaultMaxLeftW, Math.max(260, Math.round(w * 0.38)));
    const defaultLeftW: number = Math.max(minLeftW, Math.min(defaultMaxLeftW, idealW));
    return {
      minLeftW: minLeftW,
      maxLeftW: dragMaxLeftW,
      defaultLeftW: defaultLeftW,
      isPortraitSplit: true
    };
  }
  const maxLeftW: number = Math.max(
    WIDE_SPLIT_DRAG_MIN_LEFT_VP,
    Math.min(Math.round(w * WIDE_SPLIT_MAX_RATIO), w - WIDE_SPLIT_DRAG_MIN_RIGHT_VP)
  );
  const minLeftW: number = Math.min(
    maxLeftW,
    Math.max(WIDE_SPLIT_DRAG_MIN_LEFT_VP, Math.round(w * WIDE_SPLIT_MIN_RATIO))
  );
  const rawDefaultW: number = Math.round(w * WIDE_SPLIT_DEFAULT_RATIO);
  const comfortMinLeftW: number = w - WIDE_SPLIT_DEFAULT_MAX_RIGHT_VP;
  const comfortMaxLeftW: number = w - WIDE_SPLIT_DEFAULT_MIN_RIGHT_VP;
  const comfortDefaultW: number = Math.max(comfortMinLeftW, Math.min(comfortMaxLeftW, rawDefaultW));
  const defaultLeftW: number = Math.max(minLeftW, Math.min(maxLeftW, comfortDefaultW));
  return {
    minLeftW: minLeftW,
    maxLeftW: maxLeftW,
    defaultLeftW: defaultLeftW,
    isPortraitSplit: false
  };
}

/** 左右分栏时左侧视频舞台宽度（支持官方默认、持久化自定义比例与实时拖动宽度）。 */
export function geoSplitStageWidth(vp: PlayerViewport): number {
  const w: number = vp.winW > 100 ? vp.winW : 840;
  const bounds: SplitStageBounds = geoSplitStageBounds(vp);
  const dragW: number = vp.dragStageWidthVp !== undefined ? vp.dragStageWidthVp : -1;
  if (Number.isFinite(dragW) && dragW > 0) {
    return Math.max(bounds.minLeftW, Math.min(bounds.maxLeftW, Math.round(dragW)));
  }
  if (bounds.isPortraitSplit) {
    const pRatio: number = vp.portraitSplitRatio !== undefined ? vp.portraitSplitRatio : 0;
    if (Number.isFinite(pRatio) && pRatio > 0) {
      return Math.max(bounds.minLeftW, Math.min(bounds.maxLeftW, Math.round(w * pRatio)));
    }
    return bounds.defaultLeftW;
  }
  const customRatio: number = normalizeWideSplitRatio(vp.wideSplitRatio !== undefined ? vp.wideSplitRatio : 0);
  if (customRatio > 0) {
    return Math.max(bounds.minLeftW, Math.min(bounds.maxLeftW, Math.round(w * customRatio)));
  }
  return bounds.defaultLeftW;
}

/**
 * 纯函数解算分隔条单帧拖动结果（边界裁剪 + 回拖默认点磁吸吸附 + 百分比展示文案值）。
 */
export function geoResolveSplitDragStep(
  vp: PlayerViewport,
  startStageW: number,
  deltaX: number,
  hasLeftDefaultDetent: boolean
): SplitDragStepResult {
  const w: number = vp.winW > 100 ? vp.winW : 840;
  const bounds: SplitStageBounds = geoSplitStageBounds(vp);
  const safeStart: number = Number.isFinite(startStageW) && startStageW > 0 ? startStageW : bounds.defaultLeftW;
  const safeDx: number = Number.isFinite(deltaX) ? deltaX : 0;
  const rawTargetW: number = Math.round(safeStart + safeDx);
  const clampedW: number = Math.max(bounds.minLeftW, Math.min(bounds.maxLeftW, rawTargetW));
  const hitMinBound: boolean = rawTargetW <= bounds.minLeftW;
  const hitMaxBound: boolean = rawTargetW >= bounds.maxLeftW;
  const nextLeftDetent: boolean = hasLeftDefaultDetent || Math.abs(clampedW - bounds.defaultLeftW) > WIDE_SPLIT_SNAP_LEAVE_VP;
  let finalW: number = clampedW;
  let snappedToDefault: boolean = false;
  if (nextLeftDetent && Math.abs(clampedW - bounds.defaultLeftW) <= WIDE_SPLIT_SNAP_THRESHOLD_VP) {
    finalW = bounds.defaultLeftW;
    snappedToDefault = true;
  }
  let ratio: number = 0;
  if (!snappedToDefault) {
    const rawRatio: number = finalW / w;
    if (bounds.isPortraitSplit) {
      ratio = Math.round(Math.max(0.30, Math.min(0.72, rawRatio)) * 1000) / 1000;
    } else {
      ratio = normalizeWideSplitRatio(rawRatio);
    }
  }
  const leftPct: number = Math.max(1, Math.min(99, Math.round((finalW / w) * 100)));
  return {
    stageW: finalW,
    ratio: ratio,
    snappedToDefault: snappedToDefault,
    hitMinBound: hitMinBound,
    hitMaxBound: hitMaxBound,
    hasLeftDefaultDetent: nextLeftDetent,
    leftPct: leftPct,
    rightPct: 100 - leftPct
  };
}

/** 格式化分栏比例 HUD 文本，例如 `68% : 32%`。 */
export function geoFormatSplitRatioText(stageW: number, winW: number): string {
  const w: number = winW > 100 ? winW : 840;
  const leftPct: number = Math.max(1, Math.min(99, Math.round((stageW / w) * 100)));
  return leftPct + '% : ' + (100 - leftPct) + '%';
}

/** 左右分栏时楼中楼侧边抽屉宽度，与右栏实时宽度对齐并保留可读上下限。 */
export function geoSplitSubReplySheetWidth(winW: number, stageW: number): number {
  const w: number = winW > 100 ? winW : 840;
  return Math.max(280, Math.min(560, Math.floor(w - stageW)));
}

/** 竖屏非全屏视频舞台高度（16:9 按宽推高，短屏/大屏按可用高度比例封顶）。 */
export function geoPortraitStageHeight(winW: number, winH: number, topInset: number): number {
  const w: number = winW > 100 ? winW : 390;
  const h: number = winH > 100 ? winH : 844;
  const byRatio: number = Math.round(w / 1.777);
  if (isCompactHeight(h)) {
    const availH: number = Math.max(200, h - topInset);
    const shortMaxH: number = Math.max(126, Math.round(availH * 0.48));
    return Math.max(120, Math.min(byRatio, shortMaxH));
  }
  const maxRatio: number = (w >= BREAKPOINT_SM_END && h >= BREAKPOINT_SM_END) ? 0.50 : 0.44;
  const maxH: number = Math.max(200, Math.round(h * maxRatio));
  return Math.max(180, Math.min(byRatio, maxH));
}

/** 同步计算舞台逻辑宽度（直接锚定实时窗口尺寸，避免旋转首帧沿用滞后的 onAreaChange 旧值）。 */
export function geoEffectiveStageW(vp: PlayerViewport): number {
  const winW: number = vp.winW > 100 ? vp.winW : (vp.stageW > 100 ? vp.stageW : 390);
  if (vp.isFullscreen) {
    return winW;
  }
  if (geoIsWideSplitLayout(vp)) {
    return geoSplitStageWidth(vp);
  }
  return winW;
}

/**
 * 同步计算舞台逻辑高度（与 Flex 舞台尺寸表达式严格对齐）：
 * 竖屏收起视频时舞台容器仅剩 48vp，但 XComponent 渲染尺寸仍按完整竖屏舞台高度计算，避免展开瞬间画面跳缩裁切。
 */
export function geoEffectiveStageH(vp: PlayerViewport): number {
  const winH: number = vp.winH > 100 ? vp.winH : (vp.stageH > 100 ? vp.stageH : 844);
  if (vp.isFullscreen || geoIsWideSplitLayout(vp)) {
    return winH;
  }
  return geoPortraitStageHeight(vp.winW, vp.winH, vp.topInset);
}

export function geoIsVideoCollapsedActive(vp: PlayerViewport, videoCollapsed: boolean): boolean {
  return videoCollapsed && !vp.isFullscreen && !geoIsWideSplitLayout(vp) && !vp.isLive;
}

export function geoActivePortraitStageHeight(vp: PlayerViewport, videoCollapsed: boolean): number {
  return geoIsVideoCollapsedActive(vp, videoCollapsed)
    ? COLLAPSED_STAGE_HEIGHT_VP
    : geoPortraitStageHeight(vp.winW, vp.winH, vp.topInset);
}

/** 折叠屏/大屏展开态视频下方双栏（左简介推荐 / 右评论）是否满足开启条件（不含全屏期间的状态保持）。 */
export function geoIsBottomDualColumnEligible(
  vp: PlayerViewport,
  dualSettingOn: boolean,
  hasCommentsTab: boolean
): boolean {
  const hasHeightRoom: boolean = !isCompactHeight(vp.panelWinH) ||
    (vp.panelWinH >= 420 && isSquareOrWideScreen(vp.panelWinW, vp.panelWinH));
  return dualSettingOn &&
    !geoIsWideSplitLayout(vp) &&
    !vp.isLive &&
    hasCommentsTab &&
    vp.panelWinW >= BREAKPOINT_SM_END &&
    hasHeightRoom;
}

/**
 * 计算折叠屏/大屏下方双栏（左简介/右评论）左侧简介栏的安全边界与默认宽度：
 * - 默认沿用 48% : 52%；
 * - 拖动范围受 `[34%, 64%]`（右评论 `36%~66%`）且左 >= 240vp、右 >= 260vp 双重保护，窄屏下永不倒挂。
 */
export function geoBottomDualBounds(panelWinW: number): SplitStageBounds {
  const w: number = panelWinW > 100 ? panelWinW : 664;
  const defaultLeftW: number = Math.round(w * DUAL_SPLIT_DEFAULT_RATIO);
  const rawMaxLeft: number = Math.min(Math.round(w * DUAL_SPLIT_MAX_RATIO), w - DUAL_SPLIT_DRAG_MIN_RIGHT_VP);
  const rawMinLeft: number = Math.max(DUAL_SPLIT_DRAG_MIN_LEFT_VP, Math.round(w * DUAL_SPLIT_MIN_RATIO));
  const maxLeftW: number = Math.max(defaultLeftW, rawMaxLeft);
  const minLeftW: number = Math.min(defaultLeftW, Math.min(maxLeftW, rawMinLeft));
  return {
    minLeftW: minLeftW,
    maxLeftW: maxLeftW,
    defaultLeftW: defaultLeftW,
    isPortraitSplit: false
  };
}

export function geoBottomDualLeftWidth(
  panelWinW: number,
  dualSplitRatio: number = 0,
  dragLeftWidthVp: number = -1
): number {
  const w: number = panelWinW > 100 ? panelWinW : 664;
  const bounds: SplitStageBounds = geoBottomDualBounds(w);
  if (Number.isFinite(dragLeftWidthVp) && dragLeftWidthVp > 0) {
    return Math.max(bounds.minLeftW, Math.min(bounds.maxLeftW, Math.round(dragLeftWidthVp)));
  }
  const customRatio: number = normalizeDualSplitRatio(dualSplitRatio);
  if (customRatio > 0) {
    return Math.max(bounds.minLeftW, Math.min(bounds.maxLeftW, Math.round(w * customRatio)));
  }
  return bounds.defaultLeftW;
}

export function geoBottomDualRightWidth(
  panelWinW: number,
  dualSplitRatio: number = 0,
  dragLeftWidthVp: number = -1
): number {
  const w: number = panelWinW > 100 ? panelWinW : 664;
  return Math.max(DUAL_SPLIT_DRAG_MIN_RIGHT_VP, w - geoBottomDualLeftWidth(panelWinW, dualSplitRatio, dragLeftWidthVp));
}

/**
 * 纯函数解算下方双栏分隔条单帧拖动结果（边界裁剪 + 回拖 48%:52% 默认点磁吸吸附 + 百分比展示文案值）。
 */
export function geoResolveBottomDualDragStep(
  panelWinW: number,
  startLeftW: number,
  deltaX: number,
  hasLeftDefaultDetent: boolean
): SplitDragStepResult {
  const w: number = panelWinW > 100 ? panelWinW : 664;
  const bounds: SplitStageBounds = geoBottomDualBounds(w);
  const safeStart: number = Number.isFinite(startLeftW) && startLeftW > 0 ? startLeftW : bounds.defaultLeftW;
  const safeDx: number = Number.isFinite(deltaX) ? deltaX : 0;
  const rawTargetW: number = Math.round(safeStart + safeDx);
  const clampedW: number = Math.max(bounds.minLeftW, Math.min(bounds.maxLeftW, rawTargetW));
  const hitMinBound: boolean = rawTargetW <= bounds.minLeftW;
  const hitMaxBound: boolean = rawTargetW >= bounds.maxLeftW;
  const nextLeftDetent: boolean = hasLeftDefaultDetent || Math.abs(clampedW - bounds.defaultLeftW) > WIDE_SPLIT_SNAP_LEAVE_VP;
  let finalW: number = clampedW;
  let snappedToDefault: boolean = false;
  if (nextLeftDetent && Math.abs(clampedW - bounds.defaultLeftW) <= WIDE_SPLIT_SNAP_THRESHOLD_VP) {
    finalW = bounds.defaultLeftW;
    snappedToDefault = true;
  }
  const ratio: number = snappedToDefault ? 0 : normalizeDualSplitRatio(finalW / w);
  const leftPct: number = Math.max(1, Math.min(99, Math.round((finalW / w) * 100)));
  return {
    stageW: finalW,
    ratio: ratio,
    snappedToDefault: snappedToDefault,
    hitMinBound: hitMinBound,
    hitMaxBound: hitMaxBound,
    hasLeftDefaultDetent: nextLeftDetent,
    leftPct: leftPct,
    rightPct: 100 - leftPct
  };
}

/** 下方双栏信息区顶部 Y 坐标（位于状态栏占位与视频舞台下方，随收起视频联动）。 */
export function geoBottomDualAreaTop(vp: PlayerViewport, videoCollapsed: boolean): number {
  const safeTop: number = Number.isFinite(vp.topInset) && vp.topInset >= 0 ? vp.topInset : 0;
  return safeTop + geoActivePortraitStageHeight(vp, videoCollapsed);
}

/** 下方双栏信息区可用高度（严格裁剪在视频舞台以下，防分隔参考线侵入画面）。 */
export function geoBottomDualAreaHeight(vp: PlayerViewport, videoCollapsed: boolean): number {
  const totalH: number = safeWinH(vp, 780);
  return Math.max(120, Math.round(totalH - geoBottomDualAreaTop(vp, videoCollapsed)));
}

export function geoSinglePanelAvailWidth(vp: PlayerViewport): number {
  const w: number = vp.panelWinW > 100 ? vp.panelWinW : safeWinW(vp, 390);
  if (geoIsWideSplitLayout(vp)) {
    return Math.max(220, w - geoSplitStageWidth(vp));
  }
  return w;
}

/** 信息面板是否处于窄宽度紧凑态（不含全屏期间的状态保持）。 */
export function geoIsCompactSplitPanelRaw(vp: PlayerViewport): boolean {
  return geoIsWideSplitLayout(vp)
    ? (vp.panelWinW - geoSplitStageWidth(vp)) < 360
    : isCompactWidth(vp.panelWinW);
}

export function geoEstimatedPortraitPanelHeight(vp: PlayerViewport): number {
  if (geoIsWideSplitLayout(vp)) {
    return vp.panelWinH > 100 ? vp.panelWinH : 760;
  }
  const w: number = vp.panelWinW > 100 ? vp.panelWinW : safeWinW(vp, 390);
  const h: number = vp.panelWinH > 100 ? vp.panelWinH : 844;
  return Math.max(0, h - vp.topInset - geoPortraitStageHeight(w, h, vp.topInset));
}

/** 下半区信息面板高度局促（小折叠 1:1 外屏 / 半高分屏等）。 */
export function geoIsCompactPanelHeight(vp: PlayerViewport): boolean {
  return !vp.isFullscreen && !geoIsWideSplitLayout(vp) && geoEstimatedPortraitPanelHeight(vp) < 240;
}

/** 竖屏下半区评论可视高度偏紧张（Pura X 外屏 / Mate X 近方内屏 / 半高分屏）。 */
export function geoIsShortCommentViewport(vp: PlayerViewport): boolean {
  if (vp.isFullscreen || geoIsWideSplitLayout(vp)) {
    return false;
  }
  return geoEstimatedPortraitPanelHeight(vp) < 430;
}

/**
 * 评论排序/快捷操作栏是否随评论列表滚动：
 * - 折叠屏下方双栏右栏只要非极矮视口必须吸顶（#221）；
 * - 单栏竖屏直板机、短外屏与左右分栏随正文自然滚出（#237）。
 */
export function geoShouldUseScrollableCommentSortBar(compactPanelHeight: boolean, bottomDualColumn: boolean): boolean {
  if (compactPanelHeight) {
    return true;
  }
  return !bottomDualColumn;
}

export function geoShouldUseCompactPanelTabs(compactSplitPanel: boolean, tabCount: number, availW: number): boolean {
  return compactSplitPanel ||
    (tabCount >= 4 && availW < 460) ||
    (tabCount >= 3 && availW < 380);
}

export function geoShouldCollapseSinglePanelDanmakuLabel(compactSplitPanel: boolean, tabCount: number, availW: number): boolean {
  return compactSplitPanel || (tabCount >= 4 && availW < 460);
}

export function geoShowDualRightDanmakuLabel(tabCount: number, rightW: number): boolean {
  return tabCount <= 1 || (tabCount === 2 && rightW >= 380) || rightW >= 440;
}

export function geoShouldUseCompactDualRightTabs(tabCount: number, rightW: number): boolean {
  return rightW < 360 || (tabCount >= 3 && rightW < 430);
}

export function geoTopOverlaySafePad(vp: PlayerViewport): number {
  return (geoIsPortraitFullscreen(vp) || geoIsWideSplitLayout(vp)) ? vp.topInset : 0;
}

/** 横屏全屏顶部控制栏避让系统下拉状态栏（SCBStatusBar 不触发 avoidAreaChange，需预留状态栏高度）。 */
export function geoLandscapeFsTopBarSafePad(vp: PlayerViewport, sysStatusBarVp: number, multiWindow: boolean): number {
  if (!geoIsLandscapeFullscreen(vp) || multiWindow) {
    return 0;
  }
  const rawStatus: number = sysStatusBarVp > 0 ? sysStatusBarVp : vp.topInset;
  const clampedStatus: number = Math.max(34, Math.min(54, Math.ceil(rawStatus)));
  return clampedStatus + 4;
}

export function geoTopControlsBarPadTop(
  vp: PlayerViewport,
  sysStatusBarVp: number,
  multiWindow: boolean,
  customLandscapeTopPadVp: number = -1,
  portraitFsTopOffsetVp: number = 0
): number {
  if (geoIsLandscapeFullscreen(vp)) {
    if (Number.isFinite(customLandscapeTopPadVp) && customLandscapeTopPadVp >= 0) {
      return Math.max(FS_TOP_PAD_MIN, Math.min(FS_TOP_PAD_MAX, Math.round(customLandscapeTopPadVp)));
    }
    const statusPad: number = geoLandscapeFsTopBarSafePad(vp, sysStatusBarVp, multiWindow);
    return statusPad > 0 ? statusPad : 10;
  }
  if (geoIsPortraitFullscreen(vp) && Number.isFinite(portraitFsTopOffsetVp) && portraitFsTopOffsetVp !== 0) {
    const clampedOff: number = Math.max(
      PORTRAIT_FS_TOP_OFFSET_MIN,
      Math.min(PORTRAIT_FS_TOP_OFFSET_MAX, Math.round(portraitFsTopOffsetVp))
    );
    return Math.max(4, geoTopOverlaySafePad(vp) + 4 + clampedOff);
  }
  return geoTopOverlaySafePad(vp) + 4;
}

/**
 * 顶部长按倍速 / 锁定倍速胶囊的垂直安全偏移（vp）：
 * - 当控制栏可见且顶栏展示视频标题（全屏 / 宽屏分栏）时，自动退让到顶栏行下方，防止与顶栏标题重叠；
 * - 手机竖屏半屏控制栏居中无标题，保持顶栏居中对齐；
 * - 控制栏隐藏时，横屏全屏锁定胶囊贴合 `topControlsBarPadTop` 避让系统下拉状态栏，其余走 `topOverlaySafePad + 8`。
 */
export function geoSpeedHudTopPad(
  controlsVisible: boolean,
  showTopBarTitle: boolean,
  isFullscreen: boolean,
  isLandscapeFullscreen: boolean,
  topControlsBarPadTop: number,
  topOverlaySafePad: number,
  isLockedPill: boolean
): number {
  if (controlsVisible) {
    if (showTopBarTitle) {
      return topControlsBarPadTop + (isFullscreen ? 48 : 42);
    }
    return topControlsBarPadTop + 4;
  }
  if (isLockedPill && isLandscapeFullscreen) {
    return topControlsBarPadTop;
  }
  return topOverlaySafePad + 8;
}

/**
 * 双指缩放一键复位胶囊垂直坐标（vp）：
 * 同时避让顶栏与位于顶栏下方的倍速锁定胶囊，杜绝全屏/竖屏叠加冲突。
 */
export function geoZoomResetPillTopY(
  controlsVisible: boolean,
  speedLockedPillShowing: boolean,
  showTopBarTitle: boolean,
  isFullscreen: boolean,
  topControlsBarPadTop: number,
  topOverlaySafePad: number
): number {
  const baseTop: number = controlsVisible ? topControlsBarPadTop : topOverlaySafePad;
  if (controlsVisible && speedLockedPillShowing && showTopBarTitle) {
    return baseTop + (isFullscreen ? 92 : 84);
  }
  if (controlsVisible || speedLockedPillShowing) {
    return baseTop + (isFullscreen ? 52 : 46);
  }
  return baseTop + 8;
}

export function geoSafeWindowHeight(vp: PlayerViewport, fallback: number): number {
  return safeWinH(vp, fallback);
}

/** 全屏常驻状态胶囊（时间 / 网络 / 电量）避让计算入参。 */
export interface FsClockFloatingInsetsInput {
  vp: PlayerViewport;
  /** 是否为折叠屏设备（`SafeArea.isFoldableDevice()`）；非折叠屏保持既有布局不变 */
  foldable: boolean;
  /** 当前窗口坐标系下的物理挖孔快照（来自 `SafeArea` 订阅 `TYPE_CUTOUT`） */
  cutout: WindowCutoutSnapshot | null;
  /** 胶囊显示项数量（1~3），用于估算胶囊宽度判断是否与顶边挖孔相交 */
  itemCount: number;
  /** 是否启用宽屏胶囊样式（对应 `PlayerFsClockFloatingBadge.wideBar`） */
  wideBar: boolean;
  /** 可选自定义基础 top 偏移（供 #400 自定义距边距离或直播间控制栏显露态复用） */
  baseTopOverride?: number;
  /** 可选自定义基础水平距边偏移（供 #400 自定义全屏顶栏左右边距复用） */
  baseRightOverride?: number;
}

/** 全屏常驻右上角状态胶囊最终避让偏移（vp）。 */
export interface FsClockFloatingInsets {
  top: number;
  right: number;
}

/** 支持 #400 四角停靠（top_right / top_left / bottom_right / bottom_left）与 #411 折叠屏挖孔避让的统一入参。 */
export interface FsClockFloatingCornerInput {
  vp: PlayerViewport;
  foldable: boolean;
  cutout: WindowCutoutSnapshot | null;
  itemCount: number;
  wideBar: boolean;
  corner: FsClockFloatCorner;
  baseTopOverride?: number;
  baseSideOverride?: number;
}

/** 四角停靠态最终水平与顶部避让内边距（vp）。 */
export interface FsClockFloatingCornerInsets {
  top: number;
  left: number;
  right: number;
}

function estimateFsClockFloatingWidth(itemCount: number, wideBar: boolean): number {
  const count: number = Math.max(1, Math.min(3, Math.round(itemCount)));
  if (count === 1) {
    return wideBar ? 96 : 88;
  }
  if (count === 2) {
    return wideBar ? 170 : 154;
  }
  return wideBar ? 240 : 216;
}

function isCutoutSnapshotFreshForVp(snap: WindowCutoutSnapshot, vp: PlayerViewport): boolean {
  if (!Number.isFinite(snap.winW) || !Number.isFinite(snap.winH) || snap.winW <= 100 || snap.winH <= 100) {
    return false;
  }
  // 折叠/旋转瞬间若挖孔快照仍停留在上一个屏幕形态尺寸，跳过本次以避免把旧外屏坐标错套到内屏
  if (vp.winW > 100 && vp.winH > 100 &&
    (Math.abs(snap.winW - vp.winW) > 80 || Math.abs(snap.winH - vp.winH) > 80)) {
    return false;
  }
  return true;
}

/**
 * 计算全屏常驻右上角状态胶囊的顶部与右侧安全偏移（vp）：
 * - 非折叠屏（直板机 / 平板 / 2in1）严格维持原有位置，不做额外偏移；
 * - 折叠屏（如 Pura X Max / Mate X 系列展开态）基于 `TYPE_CUTOUT` 实际窗口坐标做 2D 相交判定：
 *   1. 若挖孔位于右上角且紧邻右侧边缘，优先向左让出挖孔宽度 + 8vp 间距，使胶囊稳居顶部边带且不压入视频正文；
 *   2. 若挖孔距离右侧较远、为整行顶边避让带或屏幕剩余宽度不足，则向下退让至挖孔下方 + 8vp；
 *   3. 若当前朝向/窗口形态下挖孔不与右上角胶囊相交（如外屏中置挖孔、旋转 180° 后摄像头转至左下角、悬浮窗未触及挖孔），保持默认位置零冗余偏移。
 */
export function geoFsClockFloatingInsets(input: FsClockFloatingInsetsInput): FsClockFloatingInsets {
  const landscape: boolean = geoIsLandscapeFullscreen(input.vp);
  const baseTop: number = input.baseTopOverride !== undefined
    ? input.baseTopOverride
    : (geoTopOverlaySafePad(input.vp) + (landscape ? 10 : 6));
  const baseRight: number = input.baseRightOverride !== undefined
    ? input.baseRightOverride
    : (landscape ? 22 : 12);

  if (!input.foldable || !input.vp.isFullscreen || input.cutout === null) {
    return { top: baseTop, right: baseRight };
  }

  const snap: WindowCutoutSnapshot = input.cutout;
  if (!isCutoutSnapshotFreshForVp(snap, input.vp)) {
    return { top: baseTop, right: baseRight };
  }

  const winW: number = snap.winW;
  const winH: number = snap.winH;
  const badgeW: number = estimateFsClockFloatingWidth(input.itemCount, input.wideBar);
  const badgeH: number = input.wideBar ? 28 : 24;
  const clearGap: number = 8;
  const maxRightShift: number = Math.min(136, Math.round(winW * 0.24));

  let curTop: number = baseTop;
  let curRight: number = baseRight;
  const rects: CutoutRectVp[] = [snap.top, snap.right, snap.left, snap.bottom];

  for (let i = 0; i < rects.length; i++) {
    const r: CutoutRectVp = rects[i];
    if (!Number.isFinite(r.width) || !Number.isFinite(r.height) || r.width <= 0 || r.height <= 0) {
      continue;
    }
    const rLeft: number = Math.max(0, Number.isFinite(r.left) ? r.left : 0);
    const rTop: number = Math.max(0, Number.isFinite(r.top) ? r.top : 0);
    const rRight: number = Math.min(winW, rLeft + r.width);
    const rBottom: number = Math.min(winH, rTop + r.height);
    if (rRight <= rLeft || rBottom <= rTop) {
      continue;
    }

    const badgeRight: number = winW - curRight;
    const badgeLeft: number = badgeRight - badgeW;
    const badgeTop: number = curTop;
    const badgeBottom: number = curTop + badgeH;

    const overlapsX: boolean = (badgeRight + clearGap) > rLeft && (badgeLeft - clearGap) < rRight;
    const overlapsY: boolean = (badgeBottom + clearGap) > rTop && (badgeTop - clearGap) < rBottom;
    if (!overlapsX || !overlapsY) {
      continue;
    }

    const shiftLeftRight: number = Math.ceil(winW - rLeft) + clearGap;
    const canShiftLeft: boolean = shiftLeftRight <= maxRightShift && (winW - shiftLeftRight - badgeW) >= 48;
    if (canShiftLeft) {
      curRight = Math.max(curRight, shiftLeftRight);
    } else {
      const shiftDownTop: number = Math.min(Math.max(baseTop, 96), Math.ceil(rBottom) + clearGap);
      curTop = Math.max(curTop, shiftDownTop);
    }
  }

  return { top: curTop, right: curRight };
}

/**
 * 统一融合 #400 四角停靠自定义与 #411 折叠屏摄像头挖孔避让：
 * - `top_right`：复用 `geoFsClockFloatingInsets` 优先向左让出右上角开孔；
 * - `top_left`：对称检测左上角物理开孔，优先向右让出开孔宽度 + 8vp，超限时下移；
 * - `bottom_right` / `bottom_left`：顶部内边距归零，避免受顶边挖孔干扰底角定位。
 */
export function geoFsClockFloatingCornerInsets(input: FsClockFloatingCornerInput): FsClockFloatingCornerInsets {
  const landscape: boolean = geoIsLandscapeFullscreen(input.vp);
  const baseSide: number = input.baseSideOverride !== undefined
    ? input.baseSideOverride
    : (landscape ? 22 : 12);

  if (input.corner === 'bottom_right' || input.corner === 'bottom_left') {
    return { top: 0, left: baseSide, right: baseSide };
  }

  if (input.corner === 'top_right') {
    const tr: FsClockFloatingInsets = geoFsClockFloatingInsets({
      vp: input.vp,
      foldable: input.foldable,
      cutout: input.cutout,
      itemCount: input.itemCount,
      wideBar: input.wideBar,
      baseTopOverride: input.baseTopOverride,
      baseRightOverride: baseSide
    });
    return { top: tr.top, left: baseSide, right: tr.right };
  }

  // top_left: 对称执行左上角折叠屏摄像头开孔避让
  const baseTop: number = input.baseTopOverride !== undefined
    ? input.baseTopOverride
    : (geoTopOverlaySafePad(input.vp) + (landscape ? 10 : 6));
  if (!input.foldable || !input.vp.isFullscreen || input.cutout === null) {
    return { top: baseTop, left: baseSide, right: baseSide };
  }
  const snap: WindowCutoutSnapshot = input.cutout;
  if (!isCutoutSnapshotFreshForVp(snap, input.vp)) {
    return { top: baseTop, left: baseSide, right: baseSide };
  }

  const winW: number = snap.winW;
  const winH: number = snap.winH;
  const badgeW: number = estimateFsClockFloatingWidth(input.itemCount, input.wideBar);
  const badgeH: number = input.wideBar ? 28 : 24;
  const clearGap: number = 8;
  const maxLeftShift: number = Math.min(136, Math.round(winW * 0.24));

  let curTop: number = baseTop;
  let curLeft: number = baseSide;
  const rects: CutoutRectVp[] = [snap.top, snap.left, snap.right, snap.bottom];

  for (let i = 0; i < rects.length; i++) {
    const r: CutoutRectVp = rects[i];
    if (!Number.isFinite(r.width) || !Number.isFinite(r.height) || r.width <= 0 || r.height <= 0) {
      continue;
    }
    const rLeft: number = Math.max(0, Number.isFinite(r.left) ? r.left : 0);
    const rTop: number = Math.max(0, Number.isFinite(r.top) ? r.top : 0);
    const rRight: number = Math.min(winW, rLeft + r.width);
    const rBottom: number = Math.min(winH, rTop + r.height);
    if (rRight <= rLeft || rBottom <= rTop) {
      continue;
    }

    const badgeLeft: number = curLeft;
    const badgeRight: number = curLeft + badgeW;
    const badgeTop: number = curTop;
    const badgeBottom: number = curTop + badgeH;

    const overlapsX: boolean = (badgeRight + clearGap) > rLeft && (badgeLeft - clearGap) < rRight;
    const overlapsY: boolean = (badgeBottom + clearGap) > rTop && (badgeTop - clearGap) < rBottom;
    if (!overlapsX || !overlapsY) {
      continue;
    }

    const shiftRightLeft: number = Math.ceil(rRight) + clearGap;
    const canShiftRight: boolean = shiftRightLeft <= maxLeftShift && (winW - shiftRightLeft - badgeW) >= 48;
    if (canShiftRight) {
      curLeft = Math.max(curLeft, shiftRightLeft);
    } else {
      const shiftDownTop: number = Math.min(Math.max(baseTop, 96), Math.ceil(rBottom) + clearGap);
      curTop = Math.max(curTop, shiftDownTop);
    }
  }

  return { top: curTop, left: curLeft, right: baseSide };
}

/**
 * 播放页 / 直播页信息面板冻结布局快照：
 * - 非全屏可见态统一计算一次并写入单一快照对象；
 * - 进入全屏或横竖屏旋转过渡期保持上一次可见态快照原样冻结，杜绝隐藏保活的简介/评论/AI/直播互动子树在旋转首帧
 *   被 `winWidthVp`/`winHeightVp`/`topInset`/`bottomInset` 变动唤醒重测、重排或重建。
 */
export interface PlayerPanelMetrics {
  winW: number;
  winH: number;
  topInset: number;
  bottomInset: number;
  wideSplit: boolean;
  bottomDual: boolean;
  compactSplit: boolean;
  compactHeight: boolean;
  shortPanel: boolean;
  scrollableSortBar: boolean;
  relatedCols: number;
  singleAvailW: number;
}

export interface PlayerPanelMetricsInput {
  winW: number;
  winH: number;
  topInset: number;
  bottomInset: number;
  isLive: boolean;
  videoW: number;
  videoH: number;
  largeScreen: boolean;
  dualSettingOn: boolean;
  hasCommentsTab: boolean;
  wideSplitRatio?: number;
  portraitSplitRatio?: number;
  dragStageWidthVp?: number;
}

export function computePlayerPanelMetrics(input: PlayerPanelMetricsInput): PlayerPanelMetrics {
  const safeW: number = input.winW > 100 ? input.winW : 390;
  const safeH: number = input.winH > 100 ? input.winH : 844;
  const safeTop: number = Number.isFinite(input.topInset) && input.topInset >= 0 ? input.topInset : 0;
  const safeBottom: number = Number.isFinite(input.bottomInset) && input.bottomInset >= 0 ? input.bottomInset : 0;
  const vp: PlayerViewport = {
    winW: safeW,
    winH: safeH,
    stageW: safeW,
    stageH: safeH,
    panelWinW: safeW,
    panelWinH: safeH,
    topInset: safeTop,
    isFullscreen: false,
    isLive: input.isLive,
    videoW: input.videoW,
    videoH: input.videoH,
    largeScreen: input.largeScreen,
    wideSplitRatio: input.wideSplitRatio,
    portraitSplitRatio: input.portraitSplitRatio,
    dragStageWidthVp: input.dragStageWidthVp
  };
  const wideSplit: boolean = geoIsWideSplitLayout(vp);
  const bottomDual: boolean = geoIsBottomDualColumnEligible(vp, input.dualSettingOn, input.hasCommentsTab);
  const compactSplit: boolean = geoIsCompactSplitPanelRaw(vp);
  const compactHeight: boolean = geoIsCompactPanelHeight(vp);
  const shortPanel: boolean = geoIsShortCommentViewport(vp);
  const scrollableSortBar: boolean = geoShouldUseScrollableCommentSortBar(compactHeight, bottomDual);
  const relatedCols: number = (wideSplit || bottomDual) ? 1 : resolveListColumns(safeW);
  const singleAvailW: number = geoSinglePanelAvailWidth(vp);
  return {
    winW: safeW,
    winH: safeH,
    topInset: safeTop,
    bottomInset: safeBottom,
    wideSplit: wideSplit,
    bottomDual: bottomDual,
    compactSplit: compactSplit,
    compactHeight: compactHeight,
    shortPanel: shortPanel,
    scrollableSortBar: scrollableSortBar,
    relatedCols: relatedCols,
    singleAvailW: singleAvailW
  };
}

export function playerPanelMetricsEqual(a: PlayerPanelMetrics, b: PlayerPanelMetrics): boolean {
  return a.winW === b.winW &&
    a.winH === b.winH &&
    a.topInset === b.topInset &&
    a.bottomInset === b.bottomInset &&
    a.wideSplit === b.wideSplit &&
    a.bottomDual === b.bottomDual &&
    a.compactSplit === b.compactSplit &&
    a.compactHeight === b.compactHeight &&
    a.shortPanel === b.shortPanel &&
    a.scrollableSortBar === b.scrollableSortBar &&
    a.relatedCols === b.relatedCols &&
    a.singleAvailW === b.singleAvailW;
}
