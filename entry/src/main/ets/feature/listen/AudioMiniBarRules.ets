/**
 * 听视频 / 独立听迷你播控条几何规范与华为音乐风格展开动效纯逻辑模块
 * （零鸿蒙 SDK 依赖，可供 Node 秒级回归单测与 AudioMiniBar / Index / AudioPlayerPage 共同复用）：
 * - 收窄迷你播控条纵向高度（紧凑 44vp / 标准 46vp / 宽屏 48vp，较旧版 56vp 收窄约 18%），
 *   配合环形播放进度环 + 播放列表快捷入口按钮，对齐华为音乐 HarmonyOS NEXT 轻盈胶囊比例；
 * - 统一收口上滑跟手展开（滑动展开）、点选展开（胶囊升起形变）与全屏音频台下滑收起的进度、阈值、姿态矩阵；
 * - 统一收口右侧迷你悬浮球横滑展开判定与「播控栏展开动效」自由开关的默认态和降级策略。
 */

export const AUDIO_MINI_EXPAND_ANIM_DEFAULT: boolean = true;

export const AUDIO_MINI_BAR_HEIGHT_COMPACT_VP: number = 44;
export const AUDIO_MINI_BAR_HEIGHT_STANDARD_VP: number = 46;
export const AUDIO_MINI_BAR_HEIGHT_WIDE_VP: number = 48;
export const AUDIO_MINI_BAR_DOCK_GAP_VP: number = 8;

export const AUDIO_MINI_SWIPE_EXPAND_MIN_OFFSET_VP: number = 48;
export const AUDIO_MINI_SWIPE_EXPAND_FLICK_OFFSET_VP: number = 14;
export const AUDIO_MINI_SWIPE_EXPAND_FLICK_VELOCITY_VPS: number = -380;

export const AUDIO_PLAYER_SWIPE_COLLAPSE_MIN_OFFSET_VP: number = 72;
export const AUDIO_PLAYER_SWIPE_COLLAPSE_FLICK_OFFSET_VP: number = 18;
export const AUDIO_PLAYER_SWIPE_COLLAPSE_FLICK_VELOCITY_VPS: number = 460;

export const AUDIO_RIGHT_ORB_SWIPE_EXPAND_MIN_OFFSET_VP: number = -24;
export const AUDIO_RIGHT_ORB_SWIPE_EXPAND_FLICK_OFFSET_VP: number = -10;
export const AUDIO_RIGHT_ORB_SWIPE_EXPAND_FLICK_VELOCITY_VPS: number = -300;

export interface AudioMiniBarGeometry {
  heightVp: number;
  coverSizeVp: number;
  coverRingSizeVp: number;
  playBtnSizeVp: number;
  playIconSizeVp: number;
  actionBtnSizeVp: number;
  actionIconSizeVp: number;
  closeBtnSizeVp: number;
  closeIconSizeVp: number;
  titleFontSizeVp: number;
  subtitleFontSizeVp: number;
  horizontalPadLeftVp: number;
  horizontalPadRightVp: number;
  showNextBtn: boolean;
  rightExpandedHeightVp: number;
  rightExpandedWidthVp: number;
}

export interface AudioPlayerExpandPose {
  progress: number;
  sheetTranslateY: number;
  sheetScaleX: number;
  sheetScaleY: number;
  sheetBorderRadius: number;
  sheetOpacity: number;
  backdropOpacity: number;
  miniBarOpacity: number;
  miniBarTranslateY: number;
  miniBarScale: number;
}

function clamp(v: number, lo: number, hi: number): number {
  if (!Number.isFinite(v)) {
    return lo;
  }
  if (v < lo) {
    return lo;
  }
  if (v > hi) {
    return hi;
  }
  return v;
}

function round1(v: number): number {
  const r: number = Math.round(v * 10) / 10;
  return r === 0 ? 0 : r;
}

function round3(v: number): number {
  const r: number = Math.round(v * 1000) / 1000;
  return r === 0 ? 0 : r;
}

/**
 * 计算迷你音频播控条与右侧展开胶囊的华为音乐紧凑比例尺寸：
 * - 较旧版 56vp 纵向收窄至 44 / 46 / 48vp，消除与底栏叠放时的厚重感；
 * - 进度环整合至播放/暂停键外圈，省出底部进度条占位，封面与双行标题留白更匀称；
 * - 极窄分屏（barWidth < 300vp）自动隐藏次要「下一首」键，确保标题、播放环、播放列表与关闭键不挤压。
 */
export function computeAudioMiniBarGeometry(
  winWidthVp: number,
  winHeightVp: number,
  barWidthVp: number,
  rightMarginVp: number
): AudioMiniBarGeometry {
  const safeW: number = (Number.isFinite(winWidthVp) && winWidthVp > 120) ? winWidthVp : 390;
  const safeH: number = (Number.isFinite(winHeightVp) && winHeightVp > 120) ? winHeightVp : 844;
  const safeBarW: number = (Number.isFinite(barWidthVp) && barWidthVp > 120) ? barWidthVp : Math.min(safeW - 28, 520);
  const safeRm: number = (Number.isFinite(rightMarginVp) && rightMarginVp >= 0) ? rightMarginVp : 12;

  const isCompact: boolean = safeW < 360 || safeH < 460;
  const isWide: boolean = safeW >= 600 && !isCompact;

  const heightVp: number = isCompact
    ? AUDIO_MINI_BAR_HEIGHT_COMPACT_VP
    : (isWide ? AUDIO_MINI_BAR_HEIGHT_WIDE_VP : AUDIO_MINI_BAR_HEIGHT_STANDARD_VP);

  const coverSizeVp: number = isCompact ? 30 : (isWide ? 36 : 34);
  const coverRingSizeVp: number = coverSizeVp + 2;
  const playBtnSizeVp: number = isCompact ? 30 : (isWide ? 34 : 32);
  const playIconSizeVp: number = isCompact ? 13 : (isWide ? 15 : 14);
  const actionBtnSizeVp: number = isCompact ? 26 : (isWide ? 30 : 28);
  const actionIconSizeVp: number = isCompact ? 15 : (isWide ? 17 : 16);
  const closeBtnSizeVp: number = isCompact ? 22 : (isWide ? 26 : 24);
  const closeIconSizeVp: number = isCompact ? 11 : 12;
  const titleFontSizeVp: number = isCompact ? 12.5 : 13;
  const subtitleFontSizeVp: number = isCompact ? 10 : 10.5;
  const horizontalPadLeftVp: number = isCompact ? 6 : 7;
  const horizontalPadRightVp: number = isCompact ? 7 : 8;
  const showNextBtn: boolean = safeBarW >= 300;

  const maxRightAvail: number = Math.max(256, Math.floor(safeW - safeRm * 2));
  const rightTarget: number = isWide ? 376 : (isCompact ? 316 : 352);
  const rightExpandedWidthVp: number = Math.min(maxRightAvail, rightTarget);

  return {
    heightVp: heightVp,
    coverSizeVp: coverSizeVp,
    coverRingSizeVp: coverRingSizeVp,
    playBtnSizeVp: playBtnSizeVp,
    playIconSizeVp: playIconSizeVp,
    actionBtnSizeVp: actionBtnSizeVp,
    actionIconSizeVp: actionIconSizeVp,
    closeBtnSizeVp: closeBtnSizeVp,
    closeIconSizeVp: closeIconSizeVp,
    titleFontSizeVp: titleFontSizeVp,
    subtitleFontSizeVp: subtitleFontSizeVp,
    horizontalPadLeftVp: horizontalPadLeftVp,
    horizontalPadRightVp: horizontalPadRightVp,
    showNextBtn: showNextBtn,
    rightExpandedHeightVp: heightVp,
    rightExpandedWidthVp: rightExpandedWidthVp
  };
}

/** 计算上滑展开的标准手势行程（vp） */
export function resolveAudioMiniSwipeSpanVp(winHeightVp: number): number {
  const safeH: number = (Number.isFinite(winHeightVp) && winHeightVp > 160) ? winHeightVp : 844;
  return Math.round(clamp(safeH * 0.42, 220, 380));
}

/**
 * 将底部播控条的上滑位移（offsetY < 0 为向上）映射为 [0, 1] 跟手展开进度：
 * - 仅响应向上拖动，向下回拉自动钳制在 0，杜绝抖动穿透。
 */
export function computeAudioMiniSwipeExpandProgress(offsetY: number, winHeightVp: number): number {
  if (!Number.isFinite(offsetY) || offsetY >= 0) {
    return 0;
  }
  const span: number = resolveAudioMiniSwipeSpanVp(winHeightVp);
  return round3(clamp((-offsetY) / span, 0, 1));
}

/** 判定底部播控条上滑松手时是否应提交展开至全屏音乐台 */
export function shouldCommitAudioMiniSwipeExpand(
  offsetY: number,
  velocityY: number,
  winHeightVp: number
): boolean {
  if (!Number.isFinite(offsetY) || offsetY >= 0) {
    return false;
  }
  const dragUp: number = -offsetY;
  const span: number = resolveAudioMiniSwipeSpanVp(winHeightVp);
  const threshold: number = Math.max(AUDIO_MINI_SWIPE_EXPAND_MIN_OFFSET_VP, Math.round(span * 0.14));
  if (dragUp >= threshold) {
    return true;
  }
  if (Number.isFinite(velocityY) &&
    velocityY <= AUDIO_MINI_SWIPE_EXPAND_FLICK_VELOCITY_VPS &&
    dragUp >= AUDIO_MINI_SWIPE_EXPAND_FLICK_OFFSET_VP) {
    return true;
  }
  return false;
}

/**
 * 将全屏音乐台的下滑位移（offsetY > 0 为向下）映射为 [0, 1] 收起进度（0 维持展开，1 完全收起）：
 */
export function computeAudioPlayerSwipeCollapseProgress(offsetY: number, winHeightVp: number): number {
  if (!Number.isFinite(offsetY) || offsetY <= 0) {
    return 0;
  }
  const span: number = resolveAudioMiniSwipeSpanVp(winHeightVp);
  return round3(clamp(offsetY / span, 0, 1));
}

/** 判定全屏音乐台下滑松手时是否应提交收起回迷你播控条 */
export function shouldCommitAudioPlayerSwipeCollapse(
  offsetY: number,
  velocityY: number,
  winHeightVp: number
): boolean {
  if (!Number.isFinite(offsetY) || offsetY <= 0) {
    return false;
  }
  const span: number = resolveAudioMiniSwipeSpanVp(winHeightVp);
  const threshold: number = Math.max(AUDIO_PLAYER_SWIPE_COLLAPSE_MIN_OFFSET_VP, Math.round(span * 0.22));
  if (offsetY >= threshold) {
    return true;
  }
  if (Number.isFinite(velocityY) &&
    velocityY >= AUDIO_PLAYER_SWIPE_COLLAPSE_FLICK_VELOCITY_VPS &&
    offsetY >= AUDIO_PLAYER_SWIPE_COLLAPSE_FLICK_OFFSET_VP) {
    return true;
  }
  return false;
}

/** 判定右侧迷你悬浮球左滑松手时是否展开为紧凑播控胶囊 */
export function shouldCommitAudioRightOrbSwipeExpand(offsetX: number, velocityX: number): boolean {
  if (!Number.isFinite(offsetX) || offsetX >= 0) {
    return false;
  }
  if (offsetX <= AUDIO_RIGHT_ORB_SWIPE_EXPAND_MIN_OFFSET_VP) {
    return true;
  }
  if (Number.isFinite(velocityX) &&
    velocityX <= AUDIO_RIGHT_ORB_SWIPE_EXPAND_FLICK_VELOCITY_VPS &&
    offsetX <= AUDIO_RIGHT_ORB_SWIPE_EXPAND_FLICK_OFFSET_VP) {
    return true;
  }
  return false;
}

/**
 * 华为音乐官方风格播控栏 <-> 全屏音乐台展开姿态计算器：
 * - progress = 0：完全收起为底部播控条，全屏页停驻于播控条底部锚点且完全透明；
 * - 0 < progress < 1：跟手/弹簧展开中途，全屏页自底部圆角胶囊（28vp -> 0vp）向上升起并柔和放大（0.90 -> 1.0），
 *   背景压暗形成空间层次，迷你播控条同步轻盈上浮并交叉淡出；
 * - progress = 1：全屏音乐台完整铺满零圆角、零偏移；
 * - animEnabled = false（用户关闭展开动效）：直接零缩放、零圆角形变直切，保留全部点选/滑动功能。
 */
export function computeAudioPlayerExpandPose(
  progress: number,
  winHeightVp: number,
  miniBarBottomVp: number,
  miniBarHeightVp: number,
  animEnabled: boolean,
  flagshipMotion: boolean
): AudioPlayerExpandPose {
  const p: number = clamp(progress, 0, 1);
  if (!animEnabled) {
    const shown: boolean = p > 0;
    return {
      progress: shown ? 1 : 0,
      sheetTranslateY: 0,
      sheetScaleX: 1,
      sheetScaleY: 1,
      sheetBorderRadius: 0,
      sheetOpacity: shown ? 1 : 0,
      backdropOpacity: 0,
      miniBarOpacity: shown ? 0 : 1,
      miniBarTranslateY: 0,
      miniBarScale: 1
    };
  }

  const safeH: number = (Number.isFinite(winHeightVp) && winHeightVp > 160) ? winHeightVp : 844;
  const safeBottom: number = clamp(miniBarBottomVp, 0, safeH * 0.5);
  const safeBarH: number = clamp(miniBarHeightVp, 36, 72);
  const travelStartY: number = Math.max(180, Math.round(safeH - safeBottom - safeBarH));

  const inv: number = 1 - p;
  const startScaleX: number = flagshipMotion ? 0.90 : 0.95;
  const startScaleY: number = flagshipMotion ? 0.93 : 0.97;
  const maxRadius: number = flagshipMotion ? 28 : 18;

  const sheetTranslateY: number = round1(travelStartY * inv);
  const sheetScaleX: number = round3(startScaleX + (1 - startScaleX) * p);
  const sheetScaleY: number = round3(startScaleY + (1 - startScaleY) * p);
  const sheetBorderRadius: number = round1(maxRadius * inv);
  const sheetOpacity: number = round3(clamp(p * 3.4, 0, 1));
  const backdropOpacity: number = round3(clamp(p * 0.42, 0, 0.42));

  const miniPhase: number = clamp(p * 2.4, 0, 1);
  const miniBarOpacity: number = round3(clamp(1 - p * 2.8, 0, 1));
  const miniBarTranslateY: number = round1((flagshipMotion ? -18 : -10) * miniPhase);
  const miniBarScale: number = round3(1 + (flagshipMotion ? 0.03 : 0.015) * miniPhase);

  return {
    progress: round3(p),
    sheetTranslateY: sheetTranslateY,
    sheetScaleX: sheetScaleX,
    sheetScaleY: sheetScaleY,
    sheetBorderRadius: sheetBorderRadius,
    sheetOpacity: sheetOpacity,
    backdropOpacity: backdropOpacity,
    miniBarOpacity: miniBarOpacity,
    miniBarTranslateY: miniBarTranslateY,
    miniBarScale: miniBarScale
  };
}

/** 判定迷你音频条在展开/收起过渡期间是否需要保持挂载（避免开合中途闪断或打断上滑手势） */
export function shouldKeepAudioMiniBarMounted(
  baseVisible: boolean,
  audioPlayerSheetOpen: boolean,
  expandDragging: boolean,
  expandProgress: number,
  animEnabled: boolean
): boolean {
  if (!baseVisible) {
    return false;
  }
  if (!audioPlayerSheetOpen) {
    return true;
  }
  if (expandDragging) {
    return true;
  }
  if (!animEnabled) {
    return false;
  }
  return clamp(expandProgress, 0, 1) < 0.985;
}

/** 格式化环形进度值（0..1000） */
export function resolveAudioMiniRingValue(
  isLive: boolean,
  posMs: number,
  durMs: number
): number {
  if (isLive || !Number.isFinite(durMs) || durMs <= 0) {
    return 0;
  }
  const safePos: number = (Number.isFinite(posMs) && posMs > 0) ? posMs : 0;
  const ratio: number = clamp(safePos / durMs, 0, 1);
  return Math.round(ratio * 1000);
}

/** 后台听会话在新视频实际接管时由音频管理器清除。 */
export function allowsAudioMiniBarOnRoute(route: string, videoReturnMode: boolean): boolean {
  return route !== 'story' && route !== 'login' && (route !== 'player' || videoReturnMode);
}
