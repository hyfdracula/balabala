import {
  BREAKPOINT_SM_END,
  WIDE_SPLIT_DEFAULT_RATIO,
  WIDE_SPLIT_MAX_RATIO,
  WIDE_SPLIT_MIN_RATIO,
  isCompactHeight,
  isCompactWidth,
  isSquareOrWideScreen,
  normalizeWideSplitRatio,
  resolveListColumns
} from '../../common/Adaptive';
import {
  FS_TOP_PAD_MAX,
  FS_TOP_PAD_MIN,
  PORTRAIT_FS_TOP_OFFSET_MAX,
  PORTRAIT_FS_TOP_OFFSET_MIN
} from './PlayerControlLayout';

export {
  WIDE_SPLIT_DEFAULT_RATIO,
  WIDE_SPLIT_MAX_RATIO,
  WIDE_SPLIT_MIN_RATIO,
  normalizeWideSplitRatio
};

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

export function geoBottomDualLeftWidth(panelWinW: number): number {
  const w: number = panelWinW > 100 ? panelWinW : 664;
  return Math.round(w * 0.48);
}

export function geoBottomDualRightWidth(panelWinW: number): number {
  const w: number = panelWinW > 100 ? panelWinW : 664;
  return Math.max(260, w - geoBottomDualLeftWidth(panelWinW));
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

export function geoSafeWindowHeight(vp: PlayerViewport, fallback: number): number {
  return safeWinH(vp, fallback);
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
