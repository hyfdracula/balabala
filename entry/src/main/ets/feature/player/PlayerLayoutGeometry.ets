import {
  BREAKPOINT_SM_END,
  isCompactHeight,
  isCompactWidth,
  isSquareOrWideScreen,
  resolveListColumns
} from '../../common/Adaptive';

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

/** 左右分栏时左侧视频舞台宽度（竖屏视频按真实比例满高铺满，最高约 62%，右栏保底可读宽度）。 */
export function geoSplitStageWidth(vp: PlayerViewport): number {
  const w: number = vp.winW > 100 ? vp.winW : 840;
  if (geoIsPortraitSplitLayout(vp)) {
    const availH: number = vp.winH > 240 ? vp.winH : 760;
    const vRatio: number = (vp.videoW > 0 && vp.videoH > 0) ? (vp.videoW / vp.videoH) : (9 / 16);
    const idealW: number = Math.round(availH * vRatio);
    const minRightW: number = w >= 720 ? 292 : 262;
    const maxLeftW: number = Math.max(240, Math.min(Math.round(w * 0.62), w - minRightW));
    const minLeftW: number = Math.min(maxLeftW, Math.max(260, Math.round(w * 0.38)));
    return Math.max(minLeftW, Math.min(maxLeftW, idealW));
  }
  return Math.max(440, Math.min(Math.round(w * 0.58), w - 360));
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

export function geoTopControlsBarPadTop(vp: PlayerViewport, sysStatusBarVp: number, multiWindow: boolean): number {
  if (geoIsLandscapeFullscreen(vp)) {
    const statusPad: number = geoLandscapeFsTopBarSafePad(vp, sysStatusBarVp, multiWindow);
    return statusPad > 0 ? statusPad : 10;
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
    largeScreen: input.largeScreen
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
