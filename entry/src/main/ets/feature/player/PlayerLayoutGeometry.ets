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
import { isCarWideSplitViewportEligible } from '../../common/CarDisplayPolicy';
import {
  FS_TOP_PAD_MAX,
  FS_TOP_PAD_MIN,
  FsClockFloatCorner,
  PORTRAIT_FS_TOP_OFFSET_MAX,
  PORTRAIT_FS_TOP_OFFSET_MIN,
  normalizeControlScalePct,
  scaleControlDim
} from './PlayerControlLayout';
import { CutoutRectVp, WindowCutoutSnapshot } from '../../common/SafeArea';
import {
  NonFsFillAdaptiveStageResult,
  resolveNonFullscreenFillAdaptiveStageHeight
} from './PlayerAspectFillRules';
import {
  PortraitExpandLevel,
  PortraitStageExpandBounds,
  resolvePortraitStageEffectiveHeightForLevel,
  resolvePortraitStageExpandBounds
} from './PlayerPortraitExpandRules';
import {
  VIDEO_COLLAPSE_STAGE_HEIGHT_VP,
  VideoCollapseBounds,
  clampVideoCollapseProgress,
  resolveVideoCollapseBounds,
  resolveVideoCollapseStageHeight
} from './PlayerVideoCollapseRules';
import {
  PLAYER_PANEL_LAYOUT_BOTTOM_DUAL,
  PLAYER_PANEL_LAYOUT_SINGLE,
  PlayerPanelLayoutMode,
  WIDE_SPLIT_MIN_ASPECT_RATIO,
  WIDE_SPLIT_MIN_WIDTH_VP,
  resolveViewportPanelLayoutMode
} from './PlayerPanelLayoutPolicy';
import { PLAYER_HIDDEN_BAR_TOP_CTRL_PAD_VP } from './PlayerStatusBarPolicy';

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
  /** 折叠屏展开态 / 平板 / 车机等大屏形态（来自 `SafeArea.isLargeScreenFormFactor()`） */
  largeScreen: boolean;
  /** 是否处于手机流转到车机（或原生车机）大屏模式（来自 `SafeArea.isCarLargeScreenActive()`） */
  carDisplayActive?: boolean;
  /** 大屏 / 折叠屏三态布局模式（'auto' 按窗口宽度自适应 | 'bottom_dual' 宽屏优先下方双栏 | 'single' 仅宽屏分栏） */
  panelLayoutMode?: PlayerPanelLayoutMode;
  /** 兼容旧版布尔参数「大屏 / 折叠屏下方双栏布局」（未传 `panelLayoutMode` 时作为回退，默认 false） */
  dualSettingOn?: boolean;
  /** 当前信息面板是否包含评论页签（缺省按 true 处理；隐藏评论页签时不拆下方双栏） */
  hasCommentsTab?: boolean;
  /** 横屏左右分栏用户持久化视频区占比（0 或未传表示自动对齐官方默认 67.5%） */
  wideSplitRatio?: number;
  /** 竖屏视频左右分栏时的会话级临时视频区占比（0 或未传表示按真实比例自动铺满） */
  portraitSplitRatio?: number;
  /** 正在拖动分栏分隔条时的实时目标舞台宽度（vp，>0 时优先生效并按安全边界裁剪） */
  dragStageWidthVp?: number;
  /** 竖屏视频下拉放大当前是否处于放大态（仅非全屏、非分栏、非收起态生效） */
  portraitStageExpanded?: boolean;
  /** 竖屏视频下拉放大三档级别（0 = 16:9 紧凑态 | 1 = 半屏展开态 | 2 = 左右顶边最大画幅态；未传时按 portraitStageExpanded 回落） */
  portraitStageExpandLevel?: PortraitExpandLevel;
  /** 底部安全区高度（vp，供左右顶边最大展开态保护底部拉手与页签不被系统导航条遮挡） */
  bottomInset?: number;
  /** 竖屏视频下拉放大实时拖拽中的目标舞台高度（vp，>0 时优先生效并按安全边界裁剪） */
  portraitStageDragHeightVp?: number;
  /** 是否启用竖屏视频下拉放大舞台（默认 true） */
  portraitStageExpandEnabled?: boolean;
  /** 是否允许评论区上下滑动跟手收起/展开视频（默认 true） */
  commentSwipeCollapseEnabled?: boolean;
  /** 是否处于纯音频听视频模式（纯音频态自动关闭竖屏下拉放大） */
  audioOnlyMode?: boolean;
  /** 是否处于下方双栏信息面板模式（双栏模式自动关闭单栏下拉放大） */
  bottomDualPanel?: boolean;
  /** 暂停态评论区上滑收起视频的连续过渡进度 [0, 1]（0 = 完整展开，1 = 48vp 紧凑顶栏；未传时按 videoCollapsed 布尔回落） */
  videoCollapseProgress?: number;
  /** 当前视频画面比例模式（'fit' | 'fill' | 'stretch' | '16:9' | '4:3' | '1:1'），仅 'fill' 在非全屏横屏自适应时生效 */
  aspectMode?: string;
  /** 是否开启「非全屏填充自适应视窗（仅横屏生效）」（默认 true，仅 aspectMode === 'fill' 时介入） */
  nonFsFillAdaptiveEnabled?: boolean;
  /** 手动播放首帧前是否锁定标准 16:9 封面舞台（#778） */
  holdDefaultStageForManualCover?: boolean;
  /** 是否开启「播放页隐藏顶部状态栏」（非全屏时清除顶部黑衬并将视频画面顶格上移，默认 false） */
  hideStatusBar?: boolean;
  /** 隐藏顶部状态栏时收起态紧凑顶栏为避让顶边居中挖孔叠加的顶部内边距（vp，无居中挖孔时为 0） */
  collapsedBarTopPadVp?: number;
}

export const COLLAPSED_STAGE_HEIGHT_VP: number = VIDEO_COLLAPSE_STAGE_HEIGHT_VP;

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

/**
 * 判定当前大屏横屏视口（PC / 2in1、平板横屏、三折叠展开态等）是否应将原本的左右分栏让位给「视频下方双栏」：
 * - 仅在生效模式为 `'bottom_dual'`（含兼容旧调用方 `dualSettingOn === true`）、非全屏、非直播、存在评论页签、
 *   非竖屏视频分栏且窗口高度充裕（>= 520vp，避免极矮窗压扁舞台与双栏）时让位；
 * - `'auto'`（默认按窗口宽度自适应）与 `'single'` 模式下恒返回 `false`，确保平板/PC/三折叠宽横屏默认保持左右分栏（#718）。
 */
export function geoShouldYieldWideSplitToBottomDual(vp: PlayerViewport): boolean {
  const mode: PlayerPanelLayoutMode = resolveViewportPanelLayoutMode(vp.panelLayoutMode, vp.dualSettingOn);
  if (mode !== PLAYER_PANEL_LAYOUT_BOTTOM_DUAL || vp.isFullscreen || vp.isLive || vp.hasCommentsTab === false) {
    return false;
  }
  if (geoIsPortraitSplitLayout(vp)) {
    return false;
  }
  return vp.winW >= BREAKPOINT_SM_END && !isCompactHeight(vp.winH);
}

/**
 * 大屏横向左右分栏（左视频舞台 + 右信息栏），直板机横屏永不进入：
 * - 竖屏 9:16 视频在大屏宽视口（>= 600vp）优先满高左右分栏；
 * - 横屏视频要求 `largeScreen && winW >= 820 && winW / winH >= 1.12`，使平板 2/3 近方分屏与竖屏大屏自然进入中宽态（自动适配下切换为下方双栏），
 *   而宽横屏（平板全屏/全景宽窗、三折叠全展、阔折叠横屏、PC 宽窗）默认稳定保持左右分栏；
 * - 若用户显式选择 `'bottom_dual'`（优先下方双栏）且高度充裕，则让位于下方双栏（#669）。
 */
export function geoIsWideSplitLayout(vp: PlayerViewport): boolean {
  if (geoIsPortraitSplitLayout(vp)) {
    return true;
  }
  const standardWideSplit: boolean = !vp.isFullscreen && vp.largeScreen && vp.winW >= WIDE_SPLIT_MIN_WIDTH_VP &&
    vp.winH > 0 && vp.winW >= vp.winH * WIDE_SPLIT_MIN_ASPECT_RATIO;
  const carWideSplit: boolean = isCarWideSplitViewportEligible(
    vp.winW,
    vp.winH,
    vp.isFullscreen,
    vp.largeScreen,
    vp.carDisplayActive === true
  );
  if (standardWideSplit || carWideSplit) {
    return !geoShouldYieldWideSplitToBottomDual(vp);
  }
  return false;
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
 * 非全屏竖向堆叠布局下视频舞台上方黑色状态栏顶衬高度（vp）：
 * - 全屏、宽屏左右分栏或用户开启「播放页隐藏顶部状态栏」时归零（视频顶格贴边，将状态栏高度还给评论区）；
 * - 其余场景维持真实 `vp.topInset`。
 */
export function geoPlayerStageTopSpacerHeight(vp: PlayerViewport): number {
  if (vp.isFullscreen || geoIsWideSplitLayout(vp) || vp.hideStatusBar === true) {
    return 0;
  }
  return Number.isFinite(vp.topInset) && vp.topInset > 0 ? vp.topInset : 0;
}

/**
 * 竖屏暂停态收起视频后的紧凑顶栏总高度（vp）：
 * - 默认严格为 `COLLAPSED_STAGE_HEIGHT_VP`（48vp）；
 * - 开启「播放页隐藏顶部状态栏」且设备存在顶边居中/宽刘海挖孔时，在紧凑顶栏内叠加挖孔避让顶距，防止按钮与标题被摄像头遮挡。
 */
export function geoCollapsedStageHeight(vp: PlayerViewport): number {
  if (!vp.isFullscreen && !geoIsWideSplitLayout(vp) && !vp.isLive && vp.hideStatusBar === true) {
    const rawPad: number = vp.collapsedBarTopPadVp !== undefined && Number.isFinite(vp.collapsedBarTopPadVp)
      ? Math.round(vp.collapsedBarTopPadVp)
      : 0;
    if (rawPad > 0) {
      return COLLAPSED_STAGE_HEIGHT_VP + Math.min(48, rawPad);
    }
  }
  return COLLAPSED_STAGE_HEIGHT_VP;
}

/**
 * 非全屏竖向堆叠布局下的基础视频舞台高度（不含竖屏下拉放大与暂停收起）：
 * - 默认沿用 16:9 `geoPortraitStageHeight`；
 * - 当 `aspectMode === 'fill'` 且开启「非全屏填充自适应视窗」时，仅对严格横屏内容按真实片源比例自适应视窗高度；
 * - 竖屏/方形内容与非 fill 模式严格维持原 16:9 基础高度。
 */
export function geoBasePortraitStageHeight(vp: PlayerViewport): number {
  const topSpacer: number = geoPlayerStageTopSpacerHeight(vp);
  const defaultH: number = geoPortraitStageHeight(vp.winW, vp.winH, topSpacer);
  const adapted: NonFsFillAdaptiveStageResult = resolveNonFullscreenFillAdaptiveStageHeight({
    winW: vp.winW,
    winH: vp.winH,
    topInset: topSpacer,
    default16x9H: defaultH,
    isFullscreen: vp.isFullscreen,
    isWideSplit: geoIsWideSplitLayout(vp),
    audioOnlyMode: vp.audioOnlyMode === true,
    videoW: vp.videoW,
    videoH: vp.videoH,
    aspectMode: vp.aspectMode !== undefined ? vp.aspectMode : 'fit',
    adaptiveFillEnabled: vp.nonFsFillAdaptiveEnabled !== false,
    holdDefaultStageForManualCover: vp.holdDefaultStageForManualCover === true
  });
  return adapted.stageH;
}

/** 计算当前视口下竖屏视频下拉放大舞台的安全上下界（纯函数，复用于几何与手势解算）。 */
export function geoPortraitStageExpandBounds(vp: PlayerViewport): PortraitStageExpandBounds {
  const normalH: number = geoBasePortraitStageHeight(vp);
  const topSpacer: number = geoPlayerStageTopSpacerHeight(vp);
  return resolvePortraitStageExpandBounds({
    winW: vp.winW,
    winH: vp.winH,
    topInset: topSpacer,
    bottomInset: vp.bottomInset,
    normalH: normalH,
    isFullscreen: vp.isFullscreen,
    isWideSplit: geoIsWideSplitLayout(vp),
    isBottomDual: vp.bottomDualPanel === true,
    isLive: vp.isLive,
    videoW: vp.videoW,
    videoH: vp.videoH,
    enabled: vp.portraitStageExpandEnabled !== false,
    audioOnlyMode: vp.audioOnlyMode === true
  });
}

/** 竖屏非收起态当前生效的舞台高度（融合默认 16:9、半屏展开、左右顶边最大态与实时拖拽高度）。 */
export function geoResolvedPortraitStageHeight(vp: PlayerViewport): number {
  const bounds: PortraitStageExpandBounds = geoPortraitStageExpandBounds(vp);
  const level: PortraitExpandLevel = vp.portraitStageExpandLevel !== undefined
    ? vp.portraitStageExpandLevel
    : (vp.portraitStageExpanded === true ? 1 : 0);
  return resolvePortraitStageEffectiveHeightForLevel(
    bounds,
    level,
    vp.portraitStageDragHeightVp !== undefined ? vp.portraitStageDragHeightVp : -1
  );
}

/**
 * 同步计算舞台逻辑高度（与 Flex 舞台尺寸表达式严格对齐）：
 * 竖屏收起视频时舞台容器仅剩 48vp，但 XComponent 渲染尺寸仍按完整竖屏舞台高度计算，避免展开瞬间画面跳缩裁切；
 * 竖屏视频下拉放大或实时拖拽时同步更新 XComponent 逻辑舞台高度，确保画面实时等比放大与弹幕/字幕对齐。
 */
export function geoEffectiveStageH(vp: PlayerViewport): number {
  const winH: number = vp.winH > 100 ? vp.winH : (vp.stageH > 100 ? vp.stageH : 844);
  if (vp.isFullscreen || geoIsWideSplitLayout(vp)) {
    return winH;
  }
  return geoResolvedPortraitStageHeight(vp);
}

export function geoIsVideoCollapsedActive(vp: PlayerViewport, videoCollapsed: boolean): boolean {
  return videoCollapsed && !vp.isFullscreen && !geoIsWideSplitLayout(vp) && !vp.isLive;
}

/** 计算当前视口下评论区暂停态收起视频的安全高度边界（纯函数，复用于几何与手势解算）。 */
export function geoVideoCollapseBounds(vp: PlayerViewport): VideoCollapseBounds {
  return resolveVideoCollapseBounds({
    normalH: geoBasePortraitStageHeight(vp),
    isFullscreen: vp.isFullscreen,
    isWideSplit: geoIsWideSplitLayout(vp),
    isLive: vp.isLive,
    enabled: vp.commentSwipeCollapseEnabled !== false,
    collapsedH: geoCollapsedStageHeight(vp)
  });
}

/**
 * 计算手动「收起/展开视频」按钮使用的舞台折叠边界（无视评论区手势开关，保证关闭滑动缩放后手动按钮仍享受零重排 GPU 动效，#698 x #708）。
 */
export function geoManualVideoCollapseBounds(vp: PlayerViewport): VideoCollapseBounds {
  return resolveVideoCollapseBounds({
    normalH: geoBasePortraitStageHeight(vp),
    isFullscreen: vp.isFullscreen,
    isWideSplit: geoIsWideSplitLayout(vp),
    isLive: vp.isLive,
    enabled: true,
    collapsedH: geoCollapsedStageHeight(vp)
  });
}

export function geoActivePortraitStageHeight(vp: PlayerViewport, videoCollapsed: boolean): number {
  const normalH: number = geoResolvedPortraitStageHeight(vp);
  if (vp.isFullscreen || geoIsWideSplitLayout(vp) || vp.isLive) {
    return normalH;
  }
  const collapsedH: number = geoCollapsedStageHeight(vp);
  if (vp.videoCollapseProgress !== undefined && Number.isFinite(vp.videoCollapseProgress)) {
    const p: number = clampVideoCollapseProgress(vp.videoCollapseProgress);
    if (p > 0) {
      return resolveVideoCollapseStageHeight(normalH, p, collapsedH);
    }
    return normalH;
  }
  return geoIsVideoCollapsedActive(vp, videoCollapsed)
    ? collapsedH
    : normalH;
}

/**
 * 折叠屏/大屏展开态视频下方双栏（左简介推荐 / 右评论）是否满足开启条件（不含全屏期间的状态保持）：
 * - `'auto'`：宽横屏走左右分栏，中宽/近方/竖屏大屏（`>= 600vp` 且高度充裕）自动开启下方双栏，窄视口（`< 600vp`）回落下方单栏；
 * - `'bottom_dual'`：大屏宽横屏亦让位于下方双栏（#669）；
 * - `'single'`：关闭下方双栏，始终返回 `false`。
 */
export function geoIsBottomDualColumnEligible(
  vp: PlayerViewport,
  dualSettingOn: boolean,
  hasCommentsTab: boolean,
  panelLayoutMode?: PlayerPanelLayoutMode
): boolean {
  const mode: PlayerPanelLayoutMode = resolveViewportPanelLayoutMode(
    panelLayoutMode !== undefined ? panelLayoutMode : vp.panelLayoutMode,
    dualSettingOn
  );
  if (mode === PLAYER_PANEL_LAYOUT_SINGLE || vp.isLive || !hasCommentsTab) {
    return false;
  }
  const hasHeightRoom: boolean = !isCompactHeight(vp.panelWinH) ||
    (vp.panelWinH >= 420 && isSquareOrWideScreen(vp.panelWinW, vp.panelWinH));
  if (vp.panelWinW < BREAKPOINT_SM_END || !hasHeightRoom) {
    return false;
  }
  // 统一以归一化后的 mode / hasCommentsTab 判定左右分栏是否让位，避免调用方未在 vp 上冗余填充模式字段时误判
  const effectiveVp: PlayerViewport = {
    winW: vp.winW,
    winH: vp.winH,
    stageW: vp.stageW,
    stageH: vp.stageH,
    panelWinW: vp.panelWinW,
    panelWinH: vp.panelWinH,
    topInset: vp.topInset,
    isFullscreen: vp.isFullscreen,
    isLive: vp.isLive,
    videoW: vp.videoW,
    videoH: vp.videoH,
    largeScreen: vp.largeScreen,
    carDisplayActive: vp.carDisplayActive,
    panelLayoutMode: mode,
    dualSettingOn: mode === PLAYER_PANEL_LAYOUT_BOTTOM_DUAL,
    hasCommentsTab: hasCommentsTab,
    aspectMode: vp.aspectMode,
    nonFsFillAdaptiveEnabled: vp.nonFsFillAdaptiveEnabled,
    holdDefaultStageForManualCover: vp.holdDefaultStageForManualCover,
    commentSwipeCollapseEnabled: vp.commentSwipeCollapseEnabled,
    hideStatusBar: vp.hideStatusBar,
    collapsedBarTopPadVp: vp.collapsedBarTopPadVp
  };
  return !geoIsWideSplitLayout(effectiveVp);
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

/** 下方双栏信息区顶部 Y 坐标（位于状态栏占位与视频舞台下方，随收起视频及隐藏状态栏联动）。 */
export function geoBottomDualAreaTop(vp: PlayerViewport, videoCollapsed: boolean): number {
  return geoPlayerStageTopSpacerHeight(vp) + geoActivePortraitStageHeight(vp, videoCollapsed);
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
  const topSpacer: number = geoPlayerStageTopSpacerHeight(vp);
  const defaultH: number = geoPortraitStageHeight(w, h, topSpacer);
  const adapted: NonFsFillAdaptiveStageResult = resolveNonFullscreenFillAdaptiveStageHeight({
    winW: w,
    winH: h,
    topInset: topSpacer,
    default16x9H: defaultH,
    isFullscreen: false,
    isWideSplit: false,
    audioOnlyMode: vp.audioOnlyMode === true,
    videoW: vp.videoW,
    videoH: vp.videoH,
    aspectMode: vp.aspectMode !== undefined ? vp.aspectMode : 'fit',
    adaptiveFillEnabled: vp.nonFsFillAdaptiveEnabled !== false,
    holdDefaultStageForManualCover: vp.holdDefaultStageForManualCover === true
  });
  return Math.max(0, h - topSpacer - adapted.stageH);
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
  if (geoIsPortraitFullscreen(vp)) {
    return vp.topInset;
  }
  if (geoIsWideSplitLayout(vp)) {
    return vp.hideStatusBar === true ? 0 : vp.topInset;
  }
  return 0;
}

/** 横屏全屏顶部控制栏避让系统下拉状态栏（SCBStatusBar 不触发 avoidAreaChange，需预留状态栏高度；高界面缩放下随真实逻辑状态栏等比收敛，避免顶栏整体下移）。 */
export function geoLandscapeFsTopBarSafePad(vp: PlayerViewport, sysStatusBarVp: number, multiWindow: boolean): number {
  if (!geoIsLandscapeFullscreen(vp) || multiWindow) {
    return 0;
  }
  const rawStatus: number = sysStatusBarVp > 0 ? sysStatusBarVp : vp.topInset;
  if (!Number.isFinite(rawStatus) || rawStatus <= 0) {
    return 38;
  }
  const clampedStatus: number = Math.max(24, Math.min(54, Math.ceil(rawStatus)));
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
  if (!vp.isFullscreen && vp.hideStatusBar === true) {
    return PLAYER_HIDDEN_BAR_TOP_CTRL_PAD_VP;
  }
  return geoTopOverlaySafePad(vp) + 4;
}

/**
 * 顶部长按倍速 / 锁定倍速胶囊的垂直安全偏移（vp）：
 * - 当控制栏可见且顶栏展示视频标题（全屏 / 宽屏分栏）时，自动退让到顶栏行下方，防止与顶栏标题重叠；
 * - 手机竖屏半屏控制栏居中无标题，保持顶栏居中对齐并避让隐藏状态栏下的居中摄像头挖孔；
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
    return Math.max(topControlsBarPadTop + 4, topOverlaySafePad + 4);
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

/** 直播间全屏状态胶囊四角停靠最终定位边（对齐 ArkUI Edges 语义，零 SDK 依赖可直接单测）。 */
export interface FsClockCornerEdges {
  top?: number;
  bottom?: number;
  left?: number;
  right?: number;
}

export interface LiveFsClockFloatingEdgesInput {
  vp: PlayerViewport;
  foldable: boolean;
  cutout: WindowCutoutSnapshot | null;
  itemCount: number;
  wideBar: boolean;
  corner: FsClockFloatCorner;
  controlsVisible: boolean;
  liveTopPadVp: number;
  edgePadVp: number;
  baseSideVp: number;
  bottomInsetVp: number;
  /** 可选：直播全屏顶栏主按钮行高（vp），用于在 115%~125% 大号按键缩放下动态让位防重叠 */
  topBarHeightVp?: number;
}

/**
 * 计算直播间全屏状态胶囊四角坐标（复用于 `LivePlayerPage`）：
 * - 统一消费 `playerLayout.fsClockFloatPos`（默认 `top_right`，支持 `top_left` / `bottom_left` / `bottom_right`）；
 * - 顶部四角复用 `geoFsClockFloatingCornerInsets` 完成折叠屏挖孔避让；控条显露时按顶栏实际高度动态下移防重叠；
 * - 底部四角在控条显露时上移避让底栏，在竖屏全屏下同步避让底部导航条 `bottomInsetVp`。
 */
export function geoLiveFsClockFloatingEdges(input: LiveFsClockFloatingEdgesInput): FsClockCornerEdges {
  const landscape: boolean = geoIsLandscapeFullscreen(input.vp);
  const safeTopInset: number = Number.isFinite(input.vp.topInset) && input.vp.topInset > 0 ? input.vp.topInset : 0;
  const safeBotInset: number = Number.isFinite(input.bottomInsetVp) && input.bottomInsetVp > 0 ? input.bottomInsetVp : 0;
  const topRowClearance: number = (input.topBarHeightVp !== undefined && Number.isFinite(input.topBarHeightVp) && input.topBarHeightVp > 0)
    ? Math.max(42, Math.ceil(input.topBarHeightVp) + 8)
    : 42;
  const baseTop: number = input.controlsVisible
    ? (input.liveTopPadVp + topRowClearance)
    : ((landscape ? 0 : safeTopInset) + input.edgePadVp);
  const insets: FsClockFloatingCornerInsets = geoFsClockFloatingCornerInsets({
    vp: input.vp,
    foldable: input.foldable,
    cutout: input.cutout,
    itemCount: input.itemCount,
    wideBar: input.wideBar,
    corner: input.corner,
    baseTopOverride: baseTop,
    baseSideOverride: input.baseSideVp
  });
  if (input.corner === 'top_left') {
    return { left: insets.left, top: insets.top };
  }
  if (input.corner === 'bottom_left') {
    const bot: number = (input.controlsVisible ? 74 : input.edgePadVp) + (landscape ? 0 : safeBotInset);
    return { left: insets.left, bottom: bot };
  }
  if (input.corner === 'bottom_right') {
    const bot: number = (input.controlsVisible ? 74 : input.edgePadVp) + (landscape ? 0 : safeBotInset);
    return { right: insets.right, bottom: bot };
  }
  return { right: insets.right, top: insets.top };
}

/** 播放舞台顶部弹幕安全避让计算入参（融合状态栏安全区与物理摄像头刘海/挖孔实时坐标）。 */
export interface DanmakuTopSafePadInput {
  vp: PlayerViewport;
  /** 当前窗口坐标系下的物理挖孔快照（来自 `SafeArea` 订阅 `TYPE_CUTOUT`） */
  cutout: WindowCutoutSnapshot | null;
  /** 检测到顶部物理刘海/挖孔侵入舞台时追加的呼吸间距（vp，默认 4） */
  cutoutGapVp?: number;
}

/**
 * 判定顶边物理挖孔是否为紧贴左/右边缘的紧凑角落打孔（例如 Pura X Max / Mate X / Mate XT 内屏单孔，或平板四角小圆孔）：
 * - 宽度紧凑（`<= min(72vp, 12% 窗口宽)`）且完全落在最外侧边角带（`<= min(96vp, 14% 窗口宽)`）内；
 * - 此类角落小圆孔既不遮挡居中置顶弹幕（mode=5）与顶部居中胶囊，也仅在极边缘短暂掠过滚动弹幕，
 *   不应强推整条弹幕画布下移一行（约 40+ vp）导致顶部大片留空且用户将「顶部起始边距」调至 0 仍无法贴边；
 * - 宽居中刘海（如 MatePad Pro 13.2" 210vp 居中刘海）、居中单孔/药丸或非边缘宽缺口均返回 false，保持严格纵向避让。
 */
export function geoIsCompactCornerTopCutout(rLeft: number, rRight: number, winW: number): boolean {
  const rawWidth: number = rRight - rLeft;
  if (!Number.isFinite(rawWidth) || rawWidth <= 0 || !Number.isFinite(winW) || winW <= 0) {
    return false;
  }
  const maxCornerWidth: number = Math.min(72, Math.round(winW * 0.12));
  if (rawWidth > maxCornerWidth) {
    return false;
  }
  const cornerBand: number = Math.min(96, Math.round(winW * 0.14));
  return rRight <= cornerBand || rLeft >= (winW - cornerBand);
}

/**
 * 计算当前视频舞台顶边需要为物理摄像头刘海/挖孔让出的垂直安全高度（vp）：
 * - 基于舞台在窗口坐标系中的真实区域 `[0, stageW] x [stageTopY, stageTopY + stageH]` 与 `TYPE_CUTOUT` 做 2D 相交判定；
 * - 优先检测 `snap.top`（覆盖 MatePad Pro 13.2 等平板横屏顶部居中刘海与顶边居中打孔），大屏下同步检查 `snap.left` / `snap.right`；
 * - 紧贴左/右极边角的紧凑单孔摄像头（如 Pura X Max 内屏右上角 `27x27vp`、Mate X / Mate XT 内屏边角单孔）通过
 *   `geoIsCompactCornerTopCutout` 豁免整行下推，避免全宽顶部留空一行导致用户设置 `顶部起始边距 = 0` 仍无法贴边；
 * - 直板手机横屏全屏时摄像头位于左/右居中（`localTop >> 32`）且无顶边刘海，严格返回 0 保持零回归；
 * - 竖屏非全屏时外层黑色顶衬已将舞台下推 `vp.topInset`，若刘海完全位于舞台顶边之上同样返回 0；
 * - 平板倒置 180 度（刘海位于 `snap.bottom`）、无刘海平板、多窗未触顶或过渡期旧快照均返回 0。
 */
export function geoStageTopCutoutAvoidPad(input: DanmakuTopSafePadInput): number {
  const snap: WindowCutoutSnapshot | null = input.cutout;
  if (snap === null || !isCutoutSnapshotFreshForVp(snap, input.vp)) {
    return 0;
  }

  const winW: number = snap.winW;
  const winH: number = snap.winH;
  const stagePinnedToTop: boolean = input.vp.isFullscreen || geoIsWideSplitLayout(input.vp) || input.vp.hideStatusBar === true;
  const safeTopInset: number = Number.isFinite(input.vp.topInset) && input.vp.topInset > 0 ? input.vp.topInset : 0;
  const stageTopY: number = stagePinnedToTop ? 0 : safeTopInset;
  const stageRightX: number = Math.min(winW, Math.max(0, geoEffectiveStageW(input.vp)));
  const stageH: number = Math.max(120, geoEffectiveStageH(input.vp));
  if (stageRightX <= 0) {
    return 0;
  }

  const rawGap: number = input.cutoutGapVp !== undefined && Number.isFinite(input.cutoutGapVp)
    ? input.cutoutGapVp
    : 4;
  const gapVp: number = Math.max(0, Math.min(16, Math.round(rawGap)));
  const maxAvoidVp: number = Math.max(0, Math.min(96, Math.floor(stageH * 0.25)));
  if (maxAvoidVp <= 0) {
    return 0;
  }

  const allowSideCornerCheck: boolean = input.vp.largeScreen || stageH >= 480;
  const candidates: CutoutRectVp[] = allowSideCornerCheck
    ? [snap.top, snap.left, snap.right]
    : [snap.top];

  let avoidVp: number = 0;
  for (let i = 0; i < candidates.length; i++) {
    const r: CutoutRectVp = candidates[i];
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
    // 水平方向须与当前视频舞台相交（左右分栏时自动忽略落在右栏上方的右上角挖孔）
    if (rLeft >= stageRightX || rRight <= 0) {
      continue;
    }
    const localTop: number = rTop - stageTopY;
    const localBottom: number = rBottom - stageTopY;
    if (localBottom <= 0) {
      continue;
    }
    const maxTopOffset: number = i === 0 ? 36 : 32;
    if (localTop > maxTopOffset || localBottom > 96) {
      continue;
    }
    if (geoIsCompactCornerTopCutout(rLeft, rRight, winW)) {
      continue;
    }
    const needed: number = Math.min(maxAvoidVp, Math.ceil(localBottom) + gapVp);
    if (needed > avoidVp) {
      avoidVp = needed;
    }
  }
  return avoidVp;
}

/**
 * 计算隐藏顶部状态栏时，收起态紧凑顶栏需要为顶边居中/宽刘海挖孔预留的顶部安全内边距（vp）：
 * - 仅在开启「播放页隐藏顶部状态栏」且竖屏堆叠态（舞台顶格贴边）时检测；
 * - 角落小圆孔与无刘海设备返回 0，保持最紧凑 48vp；居中摄像头（如直板机 / Pura X Max 竖屏）返回精确避让高度防按钮与标题被开孔遮挡。
 */
export function geoCollapsedBarTopCutoutPad(vp: PlayerViewport, cutout: WindowCutoutSnapshot | null): number {
  if (vp.hideStatusBar !== true || vp.isFullscreen || geoIsWideSplitLayout(vp) || vp.isLive) {
    return 0;
  }
  return geoStageTopCutoutAvoidPad({
    vp: vp,
    cutout: cutout,
    cutoutGapVp: 2
  });
}

/**
 * 计算宽屏左右分栏右侧评论/信息栏的有效顶部避让（vp）：
 * - 未隐藏状态栏时返回 `vp.topInset`（与既有行为一致）；
 * - 开启「播放页隐藏顶部状态栏」后：若右侧信息栏顶部存在物理摄像头挖孔（如 Pura X Max 横屏右上角 `898,10,27,27`），
 *   仅按该挖孔底边做最小避让防止「发弹幕」胶囊被遮挡；无挖孔（平板/2in1/180 度倒置横屏）则归零释放全部评论高度。
 */
export function geoWideSplitRightPanelTopInset(vp: PlayerViewport, cutout: WindowCutoutSnapshot | null): number {
  const safeTop: number = Number.isFinite(vp.topInset) && vp.topInset > 0 ? vp.topInset : 0;
  if (!geoIsWideSplitLayout(vp)) {
    return geoPlayerStageTopSpacerHeight(vp);
  }
  if (vp.hideStatusBar !== true) {
    return safeTop;
  }
  if (cutout === null || !isCutoutSnapshotFreshForVp(cutout, vp)) {
    return 0;
  }
  const winW: number = cutout.winW;
  const winH: number = cutout.winH;
  const rightStartX: number = Math.max(0, Math.min(winW, geoSplitStageWidth(vp)));
  const candidates: CutoutRectVp[] = [cutout.top, cutout.right];
  let needTop: number = 0;
  for (let i = 0; i < candidates.length; i++) {
    const r: CutoutRectVp = candidates[i];
    if (!Number.isFinite(r.width) || !Number.isFinite(r.height) || r.width <= 0 || r.height <= 0) {
      continue;
    }
    const rLeft: number = Math.max(0, Number.isFinite(r.left) ? r.left : 0);
    const rTop: number = Math.max(0, Number.isFinite(r.top) ? r.top : 0);
    const rRight: number = Math.min(winW, rLeft + r.width);
    const rBottom: number = Math.min(winH, rTop + r.height);
    if (rRight <= rightStartX || rLeft >= winW) {
      continue;
    }
    if (rTop > 36 || rBottom > 96 || rBottom <= 0) {
      continue;
    }
    const clamped: number = Math.min(56, Math.ceil(rBottom));
    if (clamped > needTop) {
      needTop = clamped;
    }
  }
  return needTop;
}

/**
 * 播放页 / 直播页弹幕画布最终顶部安全内边距（vp）：
 * - 大屏/折叠屏展开态全屏（含横屏全屏与近方形/竖屏内屏全屏）已隐藏系统状态栏，不叠加冻结的 `vp.topInset`，
 *   仅在存在真正侵占顶边主视区的非角落物理刘海/居中挖孔时通过 `geoStageTopCutoutAvoidPad` 避让；
 * - 宽屏左右分栏开启「播放页隐藏顶部状态栏」时同理不叠加 `vp.topInset`，仅避让真实侵入左舞台的非角落挖孔；
 * - 其余状态保持 `geoTopOverlaySafePad` 与物理刘海取较大值。
 */
export function geoDanmakuTopSafePad(input: DanmakuTopSafePadInput): number {
  const hideStatusInLargeFs: boolean = input.vp.isFullscreen && input.vp.largeScreen;
  const baseOverlayPad: number = hideStatusInLargeFs ? 0 : geoTopOverlaySafePad(input.vp);
  const cutoutAvoidPad: number = geoStageTopCutoutAvoidPad(input);
  return Math.max(baseOverlayPad, cutoutAvoidPad);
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
  carDisplayActive?: boolean;
  panelLayoutMode?: PlayerPanelLayoutMode;
  dualSettingOn: boolean;
  hasCommentsTab: boolean;
  wideSplitRatio?: number;
  portraitSplitRatio?: number;
  dragStageWidthVp?: number;
  aspectMode?: string;
  nonFsFillAdaptiveEnabled?: boolean;
  holdDefaultStageForManualCover?: boolean;
  hideStatusBar?: boolean;
  cutout?: WindowCutoutSnapshot | null;
}

export function computePlayerPanelMetrics(input: PlayerPanelMetricsInput): PlayerPanelMetrics {
  const safeW: number = input.winW > 100 ? input.winW : 390;
  const safeH: number = input.winH > 100 ? input.winH : 844;
  const safeTop: number = Number.isFinite(input.topInset) && input.topInset >= 0 ? input.topInset : 0;
  const safeBottom: number = Number.isFinite(input.bottomInset) && input.bottomInset >= 0 ? input.bottomInset : 0;
  const resolvedMode: PlayerPanelLayoutMode = resolveViewportPanelLayoutMode(
    input.panelLayoutMode,
    input.dualSettingOn
  );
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
    carDisplayActive: input.carDisplayActive,
    panelLayoutMode: resolvedMode,
    dualSettingOn: resolvedMode === PLAYER_PANEL_LAYOUT_BOTTOM_DUAL,
    hasCommentsTab: input.hasCommentsTab,
    wideSplitRatio: input.wideSplitRatio,
    portraitSplitRatio: input.portraitSplitRatio,
    dragStageWidthVp: input.dragStageWidthVp,
    aspectMode: input.aspectMode,
    nonFsFillAdaptiveEnabled: input.nonFsFillAdaptiveEnabled,
    holdDefaultStageForManualCover: input.holdDefaultStageForManualCover,
    hideStatusBar: input.hideStatusBar === true
  };
  const wideSplit: boolean = geoIsWideSplitLayout(vp);
  const effectivePanelTopInset: number = wideSplit
    ? geoWideSplitRightPanelTopInset(vp, input.cutout !== undefined ? input.cutout : null)
    : geoPlayerStageTopSpacerHeight(vp);
  const bottomDual: boolean = geoIsBottomDualColumnEligible(
    vp,
    resolvedMode === PLAYER_PANEL_LAYOUT_BOTTOM_DUAL,
    input.hasCommentsTab,
    resolvedMode
  );
  const compactSplit: boolean = geoIsCompactSplitPanelRaw(vp);
  const compactHeight: boolean = geoIsCompactPanelHeight(vp);
  const shortPanel: boolean = geoIsShortCommentViewport(vp);
  const scrollableSortBar: boolean = geoShouldUseScrollableCommentSortBar(compactHeight, bottomDual);
  const relatedCols: number = (wideSplit || bottomDual) ? 1 : resolveListColumns(safeW);
  const singleAvailW: number = geoSinglePanelAvailWidth(vp);
  return {
    winW: safeW,
    winH: safeH,
    topInset: effectivePanelTopInset,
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

/**
 * 基于冻结信息区快照 `panelMetrics`（强制 `isFullscreen = false`）判定底部面板是否具备竖屏下拉放大结构资格：
 * - 与实时舞台高度 `geoPortraitStageExpandBounds(layoutVp)` 解耦，防止竖屏视频进退全屏或旋转切换横屏全屏期间
 *   因 `isFullscreen` / 实时横屏窗口尺寸变化导致隐藏保活面板误卸载顶部拉手、拍平 14vp 圆角并触发重排（#707）。
 */
export function geoIsPanelPortraitExpandEligible(
  metrics: PlayerPanelMetrics,
  isLive: boolean,
  videoW: number,
  videoH: number,
  portraitStageExpandEnabled: boolean,
  audioOnlyMode: boolean,
  aspectMode: string = 'fit',
  nonFsFillAdaptiveEnabled: boolean = true
): boolean {
  const default16x9H: number = geoPortraitStageHeight(metrics.winW, metrics.winH, metrics.topInset);
  const adapted: NonFsFillAdaptiveStageResult = resolveNonFullscreenFillAdaptiveStageHeight({
    winW: metrics.winW,
    winH: metrics.winH,
    topInset: metrics.topInset,
    default16x9H: default16x9H,
    isFullscreen: false,
    isWideSplit: metrics.wideSplit,
    audioOnlyMode: audioOnlyMode,
    videoW: videoW,
    videoH: videoH,
    aspectMode: aspectMode,
    adaptiveFillEnabled: nonFsFillAdaptiveEnabled
  });
  return resolvePortraitStageExpandBounds({
    winW: metrics.winW,
    winH: metrics.winH,
    topInset: metrics.topInset,
    bottomInset: metrics.bottomInset,
    normalH: adapted.stageH,
    isFullscreen: false,
    isWideSplit: metrics.wideSplit,
    isBottomDual: metrics.bottomDual,
    isLive: isLive,
    videoW: videoW,
    videoH: videoH,
    enabled: portraitStageExpandEnabled,
    audioOnlyMode: audioOnlyMode
  }).eligible;
}

/**
 * 播放舞台顶/底控制条纵向预算入参（零 SDK 依赖，供 #495 高界面缩放防下移裁切与多端短舞台复用）。
 */
export interface PlayerControlVerticalInput {
  stageH: number;
  isFullscreen: boolean;
  isWideFullscreenBar: boolean;
  topPadVp: number;
  bottomPadVp: number;
  ctrlTopRowH: number;
  hasTopSecondRow: boolean;
  hasVrRow: boolean;
  hasChapters: boolean;
  hasHighEnergy: boolean;
  useTwoRowBottomBar: boolean;
  hideProgressBar: boolean;
  useNativeGlass: boolean;
  ctrlBotPlaySize: number;
  ctrlBotFsHeight: number;
  actionsOnTop?: boolean;
  sliderBlockSize?: number;
  /** 可选：播放页按键大小缩放百分比（65..125，默认 100） */
  controlScalePct?: number;
  /** 可选：是否启用无底框极简外观（默认 false） */
  minimalChrome?: boolean;
}

/** 播放舞台顶/底控制条纵向排版结果。 */
export interface PlayerControlVerticalMetrics {
  /** 是否进入矮舞台紧凑纵向排版（uiScale > 100% 导致逻辑舞台高度收紧，或小折叠/分屏短舞台） */
  tightStage: boolean;
  topPadBottom: number;
  topColumnSpace: number;
  topHostHeight: number;
  bottomPadTop: number;
  bottomPadBottom: number;
  bottomColumnSpace: number;
  chapterHostHeight: number;
  chapterBottomGap: number;
  sliderRowHeight: number;
  highEnergyWaveHeight: number;
  row2HostHeight: number;
  row2HostNegMargin: number;
  fullscreenSubtitleFloor: number;
  estimatedTotalHeight: number;
}

/**
 * 计算播放控制条的纵向宿主高度与安全间距：
 * - 100% 常规比例（竖屏 >= 200vp、横屏全屏 >= 340vp）保持既有宽松视觉，仅剔除顶栏宿主冗余透明死区与竖屏底栏虚高；
 * - 界面缩放 > 100% 导致逻辑舞台收紧（如竖屏 180~196vp、横屏 288~335vp）时，自动收紧内边距、章节条与高能轨高度，
 *   配合外层 Stack 顶/底独立锚定，杜绝底栏被顶栏向下挤出舞台底边造成控件遮挡裁切。
 */
export function geoPlayerControlVerticalMetrics(input: PlayerControlVerticalInput): PlayerControlVerticalMetrics {
  const safeStageH: number = Number.isFinite(input.stageH) && input.stageH > 80
    ? input.stageH
    : (input.isFullscreen ? 390 : 210);
  const safeTopPad: number = Number.isFinite(input.topPadVp) && input.topPadVp >= 0 ? input.topPadVp : 4;
  const safeBotPad: number = Number.isFinite(input.bottomPadVp) && input.bottomPadVp >= 0
    ? input.bottomPadVp
    : (input.isFullscreen ? 14 : 8);
  const safeTopRowH: number = Number.isFinite(input.ctrlTopRowH) && input.ctrlTopRowH > 0
    ? input.ctrlTopRowH
    : (input.isWideFullscreenBar ? 42 : 32);
  const tightStage: boolean = (!input.isFullscreen && safeStageH < 200) ||
    (input.isFullscreen && safeStageH < 340);
  const scale: number = input.controlScalePct !== undefined
    ? normalizeControlScalePct(input.controlScalePct) / 100
    : 1.0;
  const minimal: boolean = input.minimalChrome === true;
  const customSizing: boolean = Math.abs(scale - 1.0) >= 0.001 || minimal;

  const baseTopColumnSpace: number = input.isFullscreen ? (tightStage ? 4 : 6) : (tightStage ? 2 : 4);
  const topColumnSpace: number = customSizing
    ? scaleControlDim(baseTopColumnSpace, Math.min(1.15, scale) * (minimal ? 0.72 : 1.0), 2, 8)
    : baseTopColumnSpace;
  const baseTopPadBottom: number = input.isFullscreen ? (tightStage ? 6 : 14) : (tightStage ? 4 : 10);
  const topPadBottom: number = customSizing
    ? scaleControlDim(baseTopPadBottom, Math.min(1.15, scale) * (minimal ? 0.58 : 1.0), 3, 18)
    : baseTopPadBottom;
  const row1AllocH: number = safeTopRowH + (tightStage ? 2 : 4);
  const baseOnlineRowH: number = input.isWideFullscreenBar ? (tightStage ? 24 : 28) : (tightStage ? 19 : 22);
  const onlineRowH: number = input.hasTopSecondRow
    ? (topColumnSpace + (customSizing ? scaleControlDim(baseOnlineRowH, scale * (minimal ? 0.82 : 1.0), 15, 36) : baseOnlineRowH))
    : 0;
  const vrRowH: number = input.hasVrRow
    ? (topColumnSpace + (input.isFullscreen ? (tightStage ? 28 : 34) : (tightStage ? 24 : 28)))
    : 0;
  const topHaloExtra: number = tightStage ? 2 : 4;
  const topHostHeight: number = safeTopPad + row1AllocH + onlineRowH + vrRowH + topPadBottom + topHaloExtra;

  const baseBottomColumnSpace: number = (input.isFullscreen && input.useTwoRowBottomBar && !input.hideProgressBar)
    ? (tightStage ? 2 : 4)
    : 0;
  const bottomColumnSpace: number = (baseBottomColumnSpace > 0 && (minimal || scale < 0.9))
    ? Math.min(baseBottomColumnSpace, 2)
    : baseBottomColumnSpace;
  const baseBottomPadTop: number = (input.useTwoRowBottomBar && !input.hideProgressBar)
    ? (tightStage ? 4 : 10)
    : (tightStage ? 8 : 14);
  const bottomPadTop: number = customSizing
    ? scaleControlDim(baseBottomPadTop, Math.min(1.15, scale) * (minimal ? 0.55 : 1.0), 3, 16)
    : baseBottomPadTop;
  const bottomPadBottom: number = (!input.isFullscreen && tightStage)
    ? Math.min(safeBotPad, 4)
    : safeBotPad;
  const baseChapterHostHeight: number = input.useNativeGlass ? (tightStage ? 28 : 34) : 26;
  const chapterHostHeight: number = customSizing
    ? scaleControlDim(baseChapterHostHeight, scale * (minimal ? 0.88 : 1.0), 22, 46)
    : baseChapterHostHeight;
  const chapterBottomGap: number = input.useNativeGlass ? (tightStage ? 1 : 2) : (tightStage ? 2 : 4);

  let baseSliderRowHeight: number;
  if (input.useTwoRowBottomBar) {
    if (input.isFullscreen) {
      baseSliderRowHeight = input.hasHighEnergy ? (tightStage ? 38 : 46) : (tightStage ? 28 : 34);
    } else {
      baseSliderRowHeight = input.hasHighEnergy ? (tightStage ? 34 : 40) : (tightStage ? 22 : 28);
    }
  } else {
    baseSliderRowHeight = input.isFullscreen ? (tightStage ? 40 : 46) : (tightStage ? 34 : 40);
  }
  const sliderRowHeight: number = customSizing
    ? scaleControlDim(
      baseSliderRowHeight,
      scale * (minimal ? 0.84 : 1.0),
      input.hasHighEnergy ? 28 : 18,
      input.hasHighEnergy ? 54 : 48
    )
    : baseSliderRowHeight;
  const highEnergyWaveHeight: number = input.isFullscreen ? (tightStage ? 16 : 21) : (tightStage ? 15 : 19);

  const row2NetH: number = Math.max(
    Number.isFinite(input.ctrlBotPlaySize) && input.ctrlBotPlaySize > 0 ? input.ctrlBotPlaySize : 32,
    Number.isFinite(input.ctrlBotFsHeight) && input.ctrlBotFsHeight > 0 ? input.ctrlBotFsHeight : 34
  );
  const row2HostNegMargin: number = tightStage ? 4 : 6;
  const row2HostHeight: number = row2NetH + row2HostNegMargin * 2;

  const estChapterH: number = input.hasChapters ? (chapterHostHeight + chapterBottomGap + bottomColumnSpace) : 0;
  const estSliderH: number = !input.hideProgressBar ? sliderRowHeight : 0;
  const estRow2H: number = input.useTwoRowBottomBar ? (row2NetH + (!input.hideProgressBar ? bottomColumnSpace : 0)) : 0;
  const estBottomCoreH: number = input.useTwoRowBottomBar
    ? (estSliderH + estRow2H)
    : Math.max(estSliderH, row2NetH);
  const bottomContentH: number = estChapterH + estBottomCoreH + bottomPadBottom;
  // 普通进度行居顶时复用上半段透明触摸区。时间文字至少占 18vp，字幕另留 4vp。
  const plainSliderOnTop: boolean = input.useTwoRowBottomBar && !input.hideProgressBar &&
    !input.actionsOnTop && !input.hasChapters && !input.hasHighEnergy;
  const transparentTop: number = plainSliderOnTop
    ? Math.max(0, (sliderRowHeight - Math.max(18, input.sliderBlockSize ?? 0)) / 2)
    : 0;

  return {
    tightStage: tightStage,
    topPadBottom: topPadBottom,
    topColumnSpace: topColumnSpace,
    topHostHeight: topHostHeight,
    bottomPadTop: bottomPadTop,
    bottomPadBottom: bottomPadBottom,
    bottomColumnSpace: bottomColumnSpace,
    chapterHostHeight: chapterHostHeight,
    chapterBottomGap: chapterBottomGap,
    sliderRowHeight: sliderRowHeight,
    highEnergyWaveHeight: highEnergyWaveHeight,
    row2HostHeight: row2HostHeight,
    row2HostNegMargin: row2HostNegMargin,
    fullscreenSubtitleFloor: Math.ceil(bottomContentH - transparentTop + 4),
    estimatedTotalHeight: topHostHeight + (bottomPadTop + bottomContentH)
  };
}

/** 播放底栏第二行横向预算入参（零 SDK 依赖，精确计入 Blank 额外间隙，防高缩放下全屏切换键与右侧胶囊被挤出裁切）。 */
export interface PlayerBottomRow2Input {
  stageW: number;
  sidePadLeft: number;
  sidePadRight: number;
  isFullscreen: boolean;
  isWideFullscreenBar: boolean;
  canSwitchEpisode: boolean;
  episodeBadgeLen: number;
  hasMergedDanmaku: boolean;
  hasSendDmOnly: boolean;
  hasQuality: boolean;
  qualityBadgeLen: number;
  hasSpeed: boolean;
  hasSubtitle: boolean;
  hasAspect: boolean;
  hasCast: boolean;
  hasScreenshot?: boolean;
  hasOrientSwitch: boolean;
  orientHasLabel: boolean;
  /** 可选：播放页按键大小缩放百分比（65..125，默认 100） */
  controlScalePct?: number;
  /** 可选：是否启用无底框极简外观（默认 false） */
  minimalChrome?: boolean;
}

/** 播放底栏第二行渐进紧凑排版方案。 */
export interface PlayerBottomRow2Layout {
  /** 0 = 原生宽松, 1 = 收紧间隙/胶囊内边距, 2 = 精简字幕或发弹幕文案, 3 = 窄屏极限紧缩 */
  compactTier: number;
  rowSpace: number;
  pillPadH: number;
  pillPadV: number;
  pillFont: number;
  pillIcon: number;
  playSize: number;
  playIcon: number;
  epBtnSize: number;
  epIcon: number;
  fsBtnWidth: number;
  fsBtnHeight: number;
  fsIcon: number;
  showSendDmLabel: boolean;
  showMergedDmGear: boolean;
  mergedDmPadLeft: number;
  mergedDmPadRight: number;
  mergedDmGearSize: number;
  mergedDmGearHeight: number;
  mergedDmMsgPadLeft: number;
  mergedDmMsgPadRight: number;
  compactSubtitleLabel: boolean;
  compactEpisodeLabel: boolean;
  showEpisodePrevNext: boolean;
  showOrientLabel: boolean;
  estimatedWidth: number;
  usableWidth: number;
}

function estimateBottomRow2Width(
  input: PlayerBottomRow2Input,
  rowSpace: number,
  pillPadH: number,
  pillFont: number,
  pillIcon: number,
  playSize: number,
  epBtnSize: number,
  fsBtnWidth: number,
  showSendDmLabel: boolean,
  showMergedDmGear: boolean,
  mergedDmPadLeft: number,
  mergedDmPadRight: number,
  mergedDmGearSize: number,
  mergedDmMsgPadLeft: number,
  mergedDmMsgPadRight: number,
  compactSubtitleLabel: boolean,
  compactEpisodeLabel: boolean,
  showEpisodePrevNext: boolean,
  showOrientLabel: boolean
): number {
  let width: number = playSize + fsBtnWidth;
  // 含 play、Blank()、fs 三个必驻子项（ArkUI Row 内 Blank() 即使缩至 0vp 仍占一份 space）
  let childCount: number = 3;

  if (input.canSwitchEpisode && showEpisodePrevNext) {
    width += epBtnSize * 2;
    childCount += 2;
  }
  if (input.hasMergedDanmaku) {
    let dmW: number = Math.ceil(pillFont * 1.15) + mergedDmPadLeft + mergedDmPadRight;
    if (showMergedDmGear) {
      dmW += 1 + mergedDmGearSize;
    }
    dmW += mergedDmMsgPadLeft + pillIcon + (showSendDmLabel ? (5 + Math.ceil(pillFont * 3.1)) : 0) + mergedDmMsgPadRight;
    width += dmW;
    childCount += 1;
  } else if (input.hasSendDmOnly) {
    width += pillPadH * 2 + pillIcon + (showSendDmLabel ? (6 + Math.ceil(pillFont * 3.1)) : 0);
    childCount += 1;
  }
  if (input.canSwitchEpisode) {
    const epLen: number = Math.max(2, input.episodeBadgeLen);
    const epTextW: number = compactEpisodeLabel
      ? Math.ceil(pillFont * 2.1)
      : Math.ceil(pillFont * (2.15 + Math.max(0, epLen - 2) * 0.48));
    width += pillPadH * 2 + pillIcon + (input.isFullscreen ? 5 : 4) + epTextW;
    childCount += 1;
  }
  if (input.hasQuality) {
    const qLen: number = Math.max(3, input.qualityBadgeLen);
    width += pillPadH * 2 + Math.ceil(pillFont * qLen * 0.62);
    childCount += 1;
  }
  if (input.hasSpeed) {
    width += pillPadH * 2 + Math.ceil(pillFont * 2.05);
    childCount += 1;
  }
  if (input.hasSubtitle) {
    const subTextW: number = compactSubtitleLabel ? Math.ceil(pillFont * 2.1) : Math.ceil(pillFont * 3.15);
    width += pillPadH * 2 + subTextW;
    childCount += 1;
  }
  if (input.hasAspect) {
    width += pillPadH * 2 + Math.ceil(pillFont * 2.1);
    childCount += 1;
  }
  if (input.hasCast) {
    width += epBtnSize;
    childCount += 1;
  }
  if (input.hasScreenshot === true) {
    width += epBtnSize;
    childCount += 1;
  }
  if (input.hasOrientSwitch) {
    width += showOrientLabel
      ? (pillPadH * 2 + pillIcon + 5 + Math.ceil(pillFont * 2.1))
      : epBtnSize;
    childCount += 1;
  }
  return Math.ceil(width + Math.max(0, childCount - 1) * rowSpace);
}

/**
 * 为播放底栏第二行按当前逻辑舞台宽度渐进分配间距、内边距与胶囊文案：
 * - 100% 常规宽横屏命中 Tier 0，完全保留既有宽松布局与完整文案；
 * - 界面缩放 > 100% 导致逻辑舞台收窄（如 720vp / 667vp / 640vp 横屏全屏或 288~340vp 竖屏全屏）时，
 *   按「收紧间距与胶囊内边距 -> 精简 AI字幕/发弹幕文案 -> 极窄屏紧凑按钮」顺序回退，
 *   始终确保最右侧退出/进入全屏键完整可见不被裁切。
 */
export function geoPlayerBottomRow2Layout(input: PlayerBottomRow2Input): PlayerBottomRow2Layout {
  const safeW: number = Number.isFinite(input.stageW) && input.stageW > 100
    ? input.stageW
    : (input.isFullscreen ? 800 : 390);
  const safeLeft: number = Number.isFinite(input.sidePadLeft) && input.sidePadLeft >= 0 ? input.sidePadLeft : 10;
  const safeRight: number = Number.isFinite(input.sidePadRight) && input.sidePadRight >= 0 ? input.sidePadRight : 10;
  const usableW: number = Math.max(180, Math.floor(safeW - safeLeft - safeRight));
  const wideBar: boolean = input.isWideFullscreenBar;
  const scale: number = input.controlScalePct !== undefined
    ? normalizeControlScalePct(input.controlScalePct) / 100
    : 1.0;
  const minimal: boolean = input.minimalChrome === true;
  const customSizing: boolean = Math.abs(scale - 1.0) >= 0.001 || minimal;
  const btnFactor: number = scale * (minimal ? 0.86 : 1.0);
  const padHFactor: number = scale * (minimal ? 0.72 : 1.0);
  const padVFactor: number = scale * (minimal ? 0.62 : 1.0);
  const spaceFactor: number = scale * (minimal ? 0.85 : 1.0);

  const rawRowSpace: number = (wideBar && safeW >= 660)
    ? ((input.hasOrientSwitch && input.canSwitchEpisode) ? 7 : 10)
    : 6;
  const rawPillPadH: number = safeW >= 660
    ? (wideBar ? 13 : (input.isFullscreen ? 10 : 8))
    : (input.isFullscreen ? 9 : 8);
  const rawPillPadV: number = wideBar ? 7.5 : (input.isFullscreen ? 6.5 : 5);
  const rawPillFont: number = wideBar ? 14 : (input.isFullscreen ? 13 : 11);
  const rawPillIcon: number = wideBar ? 16 : (input.isFullscreen ? 14.5 : 12);
  const rawPlaySize: number = wideBar ? 44 : (input.isFullscreen ? 40 : 32);
  const rawPlayIcon: number = wideBar ? 25 : (input.isFullscreen ? 23 : 19);
  const rawEpSize: number = wideBar ? 40 : (input.isFullscreen ? 36 : 30);
  const rawEpIcon: number = wideBar ? 20 : (input.isFullscreen ? 18 : 16);
  const rawFsW: number = wideBar ? 44 : (input.isFullscreen ? 42 : 40);
  const rawFsH: number = input.isFullscreen ? 42 : 34;
  const rawFsIcon: number = wideBar ? 23 : (input.isFullscreen ? 21 : 18);
  const baseShowSendDmLabel: boolean = input.hasMergedDanmaku ? (safeW >= 540) : (safeW >= 520);
  const rawMergedLeft: number = wideBar ? 11 : 9;
  const rawMergedRight: number = wideBar ? 8 : 6;
  const rawMergedGear: number = wideBar ? 32 : 26;
  const rawMergedGearH: number = wideBar ? 34 : 28;
  const rawMergedMsgLeft: number = wideBar ? 10 : 8;
  const rawMergedMsgRight: number = wideBar ? 12 : 9;
  const baseCompactSub: boolean = safeW < 540;
  const baseShowOrientLabel: boolean = input.orientHasLabel;

  const baseRowSpace: number = customSizing ? scaleControlDim(rawRowSpace, spaceFactor, 3, 14) : rawRowSpace;
  const basePillPadH: number = customSizing ? scaleControlDim(rawPillPadH, padHFactor, 4, 17) : rawPillPadH;
  const basePillPadV: number = customSizing ? scaleControlDim(rawPillPadV, padVFactor, 2.5, 11) : rawPillPadV;
  const basePillFont: number = customSizing ? scaleControlDim(rawPillFont, scale, 9.5, 17.5) : rawPillFont;
  const basePillIcon: number = customSizing ? scaleControlDim(rawPillIcon, scale, 10.5, 20) : rawPillIcon;
  const basePlaySize: number = customSizing ? scaleControlDim(rawPlaySize, btnFactor, 24, 54) : rawPlaySize;
  const basePlayIcon: number = customSizing ? scaleControlDim(rawPlayIcon, scale, 15, 31) : rawPlayIcon;
  const baseEpSize: number = customSizing ? scaleControlDim(rawEpSize, btnFactor, 22, 50) : rawEpSize;
  const baseEpIcon: number = customSizing ? scaleControlDim(rawEpIcon, scale, 13, 25) : rawEpIcon;
  const baseFsW: number = customSizing ? scaleControlDim(rawFsW, btnFactor, 26, 54) : rawFsW;
  const baseFsH: number = customSizing ? scaleControlDim(rawFsH, btnFactor, 26, 52) : rawFsH;
  const baseFsIcon: number = customSizing ? scaleControlDim(rawFsIcon, scale, 14, 29) : rawFsIcon;
  const baseMergedLeft: number = customSizing ? scaleControlDim(rawMergedLeft, padHFactor, 4, 14) : rawMergedLeft;
  const baseMergedRight: number = customSizing ? scaleControlDim(rawMergedRight, padHFactor, 3, 11) : rawMergedRight;
  const baseMergedGear: number = customSizing ? scaleControlDim(rawMergedGear, btnFactor, 18, 40) : rawMergedGear;
  const baseMergedGearH: number = customSizing ? scaleControlDim(rawMergedGearH, btnFactor, 18, 42) : rawMergedGearH;
  const baseMergedMsgLeft: number = customSizing ? scaleControlDim(rawMergedMsgLeft, padHFactor, 4, 13) : rawMergedMsgLeft;
  const baseMergedMsgRight: number = customSizing ? scaleControlDim(rawMergedMsgRight, padHFactor, 4, 15) : rawMergedMsgRight;

  const build = (
    tier: number,
    rowSpace: number,
    pillPadH: number,
    pillPadV: number,
    pillFont: number,
    pillIcon: number,
    playSize: number,
    playIcon: number,
    epBtnSize: number,
    epIcon: number,
    fsBtnWidth: number,
    fsBtnHeight: number,
    fsIcon: number,
    showSendDmLabel: boolean,
    showMergedDmGear: boolean,
    mergedDmPadLeft: number,
    mergedDmPadRight: number,
    mergedDmGearSize: number,
    mergedDmGearHeight: number,
    mergedDmMsgPadLeft: number,
    mergedDmMsgPadRight: number,
    compactSubtitleLabel: boolean,
    compactEpisodeLabel: boolean,
    showEpisodePrevNext: boolean,
    showOrientLabel: boolean
  ): PlayerBottomRow2Layout => {
    const est: number = estimateBottomRow2Width(
      input, rowSpace, pillPadH, pillFont, pillIcon, playSize, epBtnSize, fsBtnWidth,
      showSendDmLabel, showMergedDmGear, mergedDmPadLeft, mergedDmPadRight, mergedDmGearSize,
      mergedDmMsgPadLeft, mergedDmMsgPadRight, compactSubtitleLabel, compactEpisodeLabel,
      showEpisodePrevNext, showOrientLabel
    );
    return {
      compactTier: tier,
      rowSpace: rowSpace,
      pillPadH: pillPadH,
      pillPadV: pillPadV,
      pillFont: pillFont,
      pillIcon: pillIcon,
      playSize: playSize,
      playIcon: playIcon,
      epBtnSize: epBtnSize,
      epIcon: epIcon,
      fsBtnWidth: fsBtnWidth,
      fsBtnHeight: fsBtnHeight,
      fsIcon: fsIcon,
      showSendDmLabel: showSendDmLabel,
      showMergedDmGear: showMergedDmGear,
      mergedDmPadLeft: mergedDmPadLeft,
      mergedDmPadRight: mergedDmPadRight,
      mergedDmGearSize: mergedDmGearSize,
      mergedDmGearHeight: mergedDmGearHeight,
      mergedDmMsgPadLeft: mergedDmMsgPadLeft,
      mergedDmMsgPadRight: mergedDmMsgPadRight,
      compactSubtitleLabel: compactSubtitleLabel,
      compactEpisodeLabel: compactEpisodeLabel,
      showEpisodePrevNext: showEpisodePrevNext,
      showOrientLabel: showOrientLabel,
      estimatedWidth: est,
      usableWidth: usableW
    };
  };

  // Tier 0: 原生宽松配置（100% 缩放及宽屏保持 100% 一致）
  const t0: PlayerBottomRow2Layout = build(
    0, baseRowSpace, basePillPadH, basePillPadV, basePillFont, basePillIcon,
    basePlaySize, basePlayIcon, baseEpSize, baseEpIcon, baseFsW, baseFsH, baseFsIcon,
    baseShowSendDmLabel, true, baseMergedLeft, baseMergedRight, baseMergedGear, baseMergedGearH,
    baseMergedMsgLeft, baseMergedMsgRight, baseCompactSub, false, true, baseShowOrientLabel
  );
  if (t0.estimatedWidth <= usableW - 4) {
    return t0;
  }

  // Tier 1: 收紧间隙与胶囊水平内边距（完整保留发弹幕 / 选集 / AI字幕文字）
  const t1Space: number = Math.min(baseRowSpace, customSizing ? scaleControlDim(6, spaceFactor, 3, 8) : 6);
  const t1PadH: number = Math.min(basePillPadH, customSizing ? scaleControlDim(wideBar ? 8.5 : 7, padHFactor, 3.5, 11) : (wideBar ? 8.5 : 7));
  const t1MergedLeft: number = customSizing ? scaleControlDim(wideBar ? 8.5 : 7, padHFactor, 3.5, 11) : (wideBar ? 8.5 : 7);
  const t1MergedRight: number = customSizing ? scaleControlDim(wideBar ? 6 : 5, padHFactor, 2.5, 8) : (wideBar ? 6 : 5);
  const t1MergedGear: number = customSizing ? scaleControlDim(wideBar ? 28 : 24, btnFactor, 17, 36) : (wideBar ? 28 : 24);
  const t1MergedMsgLeft: number = customSizing ? scaleControlDim(wideBar ? 7.5 : 6, padHFactor, 3.5, 10) : (wideBar ? 7.5 : 6);
  const t1MergedMsgRight: number = customSizing ? scaleControlDim(wideBar ? 9 : 7, padHFactor, 4, 12) : (wideBar ? 9 : 7);
  const t1: PlayerBottomRow2Layout = build(
    1, t1Space, t1PadH, basePillPadV, basePillFont, basePillIcon,
    basePlaySize, basePlayIcon, baseEpSize, baseEpIcon, baseFsW, baseFsH, baseFsIcon,
    baseShowSendDmLabel, true, t1MergedLeft, t1MergedRight, t1MergedGear, baseMergedGearH,
    t1MergedMsgLeft, t1MergedMsgRight, baseCompactSub, false, true, false
  );
  if (t1.estimatedWidth <= usableW - 4) {
    return t1;
  }

  // Tier 2a: 先将「AI字幕」精简为「字幕」，仍尽量保留「发弹幕」文案
  const t2a: PlayerBottomRow2Layout = build(
    2, Math.min(t1Space, 5), Math.min(t1PadH, customSizing ? scaleControlDim(7.5, padHFactor, 3.5, 10) : 7.5),
    basePillPadV, basePillFont, basePillIcon,
    basePlaySize, basePlayIcon, baseEpSize, baseEpIcon, baseFsW, baseFsH, baseFsIcon,
    baseShowSendDmLabel, true, t1MergedLeft, t1MergedRight, t1MergedGear, baseMergedGearH,
    t1MergedMsgLeft, t1MergedMsgRight, true, false, true, false
  );
  if (t2a.estimatedWidth <= usableW - 4) {
    return t2a;
  }

  // Tier 2b: 将发弹幕收起为消息图标并同步精简「字幕」，保留完整按钮触控尺寸
  const t2b: PlayerBottomRow2Layout = build(
    2, Math.min(t1Space, 5), Math.min(t1PadH, customSizing ? scaleControlDim(7, padHFactor, 3.5, 9.5) : 7),
    basePillPadV, basePillFont, basePillIcon,
    basePlaySize, basePlayIcon, baseEpSize, baseEpIcon, baseFsW, baseFsH, baseFsIcon,
    false, true, t1MergedLeft, t1MergedRight, t1MergedGear, baseMergedGearH,
    customSizing ? scaleControlDim(wideBar ? 8 : 6, padHFactor, 3.5, 10) : (wideBar ? 8 : 6),
    customSizing ? scaleControlDim(wideBar ? 9 : 7, padHFactor, 4, 11) : (wideBar ? 9 : 7),
    true, false, true, false
  );
  if (t2b.estimatedWidth <= usableW - 4) {
    return t2b;
  }

  // Tier 2c: 全屏且含选集时优先精简「选集」文案并收起冗余上/下一集圆钮（相邻「选集」可直达），保留用户自定义大号按键缩放而不骤降尺寸
  if (input.isFullscreen && input.canSwitchEpisode) {
    const t2c: PlayerBottomRow2Layout = build(
      2, Math.min(t1Space, 5), Math.min(t1PadH, customSizing ? scaleControlDim(7, padHFactor, 3.5, 9.5) : 7),
      basePillPadV, basePillFont, basePillIcon,
      basePlaySize, basePlayIcon, baseEpSize, baseEpIcon, baseFsW, baseFsH, baseFsIcon,
      false, true, t1MergedLeft, t1MergedRight, t1MergedGear, baseMergedGearH,
      customSizing ? scaleControlDim(wideBar ? 8 : 6, padHFactor, 3.5, 10) : (wideBar ? 8 : 6),
      customSizing ? scaleControlDim(wideBar ? 9 : 7, padHFactor, 4, 11) : (wideBar ? 9 : 7),
      true, true, false, false
    );
    if (t2c.estimatedWidth <= usableW - 4) {
      return t2c;
    }
  }

  // Tier 2d: 用户调大按键（scale > 1.0）在竖屏全屏或阔折叠屏触顶时，先尝试收纳弹幕设置齿轮（长按「弹」仍直达）并沿 [1.0, scale] 平滑求最大不溢出倍率，杜绝「放大反而骤缩」
  if (scale > 1.001) {
    const stepCandidates: number[] = [];
    for (let s: number = scale; s >= 0.999; s -= 0.05) {
      stepCandidates.push(Math.max(1.0, Math.round(s * 100) / 100));
    }
    if (stepCandidates[stepCandidates.length - 1] > 1.001) {
      stepCandidates.push(1.0);
    }
    const hidePrevNext: boolean = input.isFullscreen && input.canSwitchEpisode;
    for (let gearPass: number = 0; gearPass < 2; gearPass++) {
      const keepGear: boolean = gearPass === 0;
      for (let i: number = 0; i < stepCandidates.length; i++) {
        const fs: number = stepCandidates[i];
        const bf: number = fs * (minimal ? 0.86 : 1.0);
        const phf: number = fs * (minimal ? 0.72 : 1.0);
        const pvf: number = fs * (minimal ? 0.62 : 1.0);
        const cand: PlayerBottomRow2Layout = build(
          2,
          4,
          scaleControlDim(6.5, phf, 3.5, 9),
          scaleControlDim(rawPillPadV, pvf, 2.5, 11),
          scaleControlDim(rawPillFont, fs, 9.5, 17.5),
          scaleControlDim(rawPillIcon, fs, 10.5, 20),
          scaleControlDim(rawPlaySize, bf, 24, 54),
          scaleControlDim(rawPlayIcon, fs, 15, 31),
          scaleControlDim(rawEpSize, bf, 22, 50),
          scaleControlDim(rawEpIcon, fs, 13, 25),
          scaleControlDim(rawFsW, bf, 26, 54),
          scaleControlDim(rawFsH, bf, 26, 52),
          scaleControlDim(rawFsIcon, fs, 14, 29),
          false,
          keepGear,
          scaleControlDim(wideBar ? 8 : 6.5, phf, 3.5, 10),
          scaleControlDim(wideBar ? 5.5 : 4.5, phf, 2.5, 7.5),
          keepGear ? scaleControlDim(wideBar ? 26 : 22, bf, 16, 34) : 0,
          scaleControlDim(rawMergedGearH, bf, 18, 42),
          scaleControlDim(wideBar ? 7 : 5.5, phf, 3.5, 9),
          scaleControlDim(wideBar ? 8 : 6, phf, 3.5, 10),
          true,
          input.canSwitchEpisode,
          !hidePrevNext,
          false
        );
        if (cand.estimatedWidth <= usableW - 2) {
          return cand;
        }
      }
    }
  }

  // Tier 3a: 极限窄屏紧缩（小字号 + 紧凑按钮 + 选集精简文案；先在极限紧凑骨架内尝试按当前倍率求最大安全缩放，杜绝窄屏 100%->125% 纹丝不动）
  const t3MaxScale: number = Math.min(scale, 1.15);
  const t3Scale: number = Math.min(scale, 1.0);
  const t3BtnFactor: number = t3Scale * (minimal ? 0.88 : 1.0);
  const t3PadHFactor: number = t3Scale * (minimal ? 0.78 : 1.0);
  const t3PadVFactor: number = t3Scale * (minimal ? 0.72 : 1.0);
  const t3Custom: boolean = Math.abs(t3Scale - 1.0) >= 0.001 || minimal;

  if (scale > 1.001) {
    const hidePrevNext3: boolean = input.isFullscreen && input.canSwitchEpisode;
    for (let s3: number = t3MaxScale; s3 >= 1.02; s3 -= 0.04) {
      const bf3: number = s3 * (minimal ? 0.88 : 1.0);
      const phf3: number = s3 * (minimal ? 0.78 : 1.0);
      const pvf3: number = s3 * (minimal ? 0.72 : 1.0);
      const t3Boost: PlayerBottomRow2Layout = build(
        3,
        3.5,
        scaleControlDim(5.5, phf3, 3.5, 7),
        scaleControlDim(input.isFullscreen ? 5 : 4, pvf3, 2.5, 7),
        scaleControlDim(input.isFullscreen ? 11.5 : 10.5, s3, 9, 14),
        scaleControlDim(input.isFullscreen ? 13 : 11.5, s3, 10, 16),
        scaleControlDim(input.isFullscreen ? 34 : 30, bf3, 24, 42),
        scaleControlDim(input.isFullscreen ? 19 : 17, s3, 14, 24),
        scaleControlDim(input.isFullscreen ? 30 : 28, bf3, 22, 36),
        scaleControlDim(input.isFullscreen ? 16 : 14, s3, 12, 20),
        scaleControlDim(input.isFullscreen ? 36 : 34, bf3, 26, 44),
        scaleControlDim(input.isFullscreen ? 36 : 32, bf3, 26, 44),
        scaleControlDim(input.isFullscreen ? 19 : 17, s3, 14, 24),
        false,
        false,
        6,
        4.5,
        0,
        scaleControlDim(24, bf3, 18, 30),
        5.5,
        6,
        true,
        true,
        !hidePrevNext3,
        false
      );
      if (t3Boost.estimatedWidth <= usableW - 2) {
        return t3Boost;
      }
    }
  }

  const t3Font: number = t3Custom ? scaleControlDim(input.isFullscreen ? 11.5 : 10.5, t3Scale, 9, 12) : (input.isFullscreen ? 11.5 : 10.5);
  const t3Icon: number = t3Custom ? scaleControlDim(input.isFullscreen ? 13 : 11.5, t3Scale, 10, 14) : (input.isFullscreen ? 13 : 11.5);
  const t3Play: number = t3Custom ? scaleControlDim(input.isFullscreen ? 34 : 30, t3BtnFactor, 24, 36) : (input.isFullscreen ? 34 : 30);
  const t3PlayIcon: number = t3Custom ? scaleControlDim(input.isFullscreen ? 19 : 17, t3Scale, 14, 20) : (input.isFullscreen ? 19 : 17);
  const t3Ep: number = t3Custom ? scaleControlDim(input.isFullscreen ? 30 : 28, t3BtnFactor, 22, 32) : (input.isFullscreen ? 30 : 28);
  const t3EpIcon: number = t3Custom ? scaleControlDim(input.isFullscreen ? 16 : 14, t3Scale, 12, 17) : (input.isFullscreen ? 16 : 14);
  const t3FsW: number = t3Custom ? scaleControlDim(input.isFullscreen ? 36 : 34, t3BtnFactor, 26, 38) : (input.isFullscreen ? 36 : 34);
  const t3FsH: number = t3Custom ? scaleControlDim(input.isFullscreen ? 36 : 32, t3BtnFactor, 26, 38) : (input.isFullscreen ? 36 : 32);
  const t3FsIcon: number = t3Custom ? scaleControlDim(input.isFullscreen ? 19 : 17, t3Scale, 14, 20) : (input.isFullscreen ? 19 : 17);
  const t3PadH: number = t3Custom ? scaleControlDim(6, t3PadHFactor, 3.5, 6.5) : 6;
  const t3PadV: number = t3Custom ? scaleControlDim(input.isFullscreen ? 5 : 4, t3PadVFactor, 2.5, 5.5) : (input.isFullscreen ? 5 : 4);
  const t3GearSize: number = t3Custom ? scaleControlDim(22, t3BtnFactor, 16, 24) : 22;
  const t3GearH: number = t3Custom ? scaleControlDim(24, t3BtnFactor, 18, 26) : 24;
  const t3a: PlayerBottomRow2Layout = build(
    3, 4, t3PadH, t3PadV, t3Font, t3Icon,
    t3Play, t3PlayIcon, t3Ep, t3EpIcon, t3FsW, t3FsH, t3FsIcon,
    false, true, 6.5, 4.5, t3GearSize, t3GearH, 6, 6.5, true, true, true, false
  );
  if (t3a.estimatedWidth <= usableW - 2) {
    return t3a;
  }

  // Tier 3b: 全屏超窄宽度（如竖屏全屏 288~340vp 且含选集）隐藏冗余上一集/下一集圆钮（相邻「选集」直达列表）
  if (input.isFullscreen && input.canSwitchEpisode) {
    const t3b: PlayerBottomRow2Layout = build(
      3, 4, t3PadH, t3PadV, t3Font, t3Icon,
      t3Play, t3PlayIcon, t3Ep, t3EpIcon, t3FsW, t3FsH, t3FsIcon,
      false, true, 6.5, 4.5, t3GearSize, t3GearH, 6, 6.5, true, true, false, false
    );
    if (t3b.estimatedWidth <= usableW - 2) {
      return t3b;
    }
  }

  // Tier 3c: 最终兜底（保留弹幕开关+发弹幕，长按「弹」可开样式面板）
  return build(
    3, 3.5, Math.min(t3PadH, 5.5), t3PadV, t3Font, t3Icon,
    Math.min(t3Play, 32), t3PlayIcon, t3Ep, t3EpIcon, t3FsW, t3FsH, t3FsIcon,
    false, false, 6, 4.5, 0, t3GearH, 5.5, 6, true, true, !(input.isFullscreen && input.canSwitchEpisode), false
  );
}
