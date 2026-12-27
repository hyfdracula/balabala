/**
 * 横屏全屏侧边评论栏开合纯 GPU 协同动效引擎（零 HarmonyOS SDK / ArkUI 依赖，支持 Node 秒级单测）：
 * - 与竖屏 Story 评论区（StoryCommentMotion，#367）保持同一 120Hz 物理弹簧开合节奏与三档动效速度联动；
 * - 开合全程保持视频 Surface（XComponent / ColorSurfaceView）锚定在完整全屏画幅 `fullBox`，
 *   通过纯 GPU `scale / translateX` 与右侧评论抽屉的 `translateX / opacity` 同频协同过渡，
 *   彻底杜绝逐帧重排 `Flex / DanmakuOverlay / PlayerCommentTabView` 与 HWC Surface 尺寸重配闪黑；
 * - 完整覆盖连点反打（中途逆转）、弱动画模式（reduceMotion）、横竖屏旋转/窗口缩放中止、
 *   以及异常丢帧时的兜底提交超时计算。
 */

export const FS_COMMENT_DRAWER_START_OPACITY_VIVID: number = 0.90;
export const FS_COMMENT_DRAWER_START_OPACITY_CLASSIC: number = 0.95;
export const FS_COMMENT_BODY_START_OFFSET_VIVID_VP: number = 16;
export const FS_COMMENT_BODY_START_OFFSET_CLASSIC_VP: number = 8;
export const FS_COMMENT_BODY_START_OPACITY_VIVID: number = 0.86;
export const FS_COMMENT_BODY_START_OPACITY_CLASSIC: number = 0.94;
export const FS_COMMENT_RIM_SHADOW_RADIUS_VP: number = 20;
export const FS_COMMENT_RIM_SHADOW_OFFSET_X_VP: number = -4;

export type FsCommentMotionAction =
  | 'noop'
  | 'commit_immediate'
  | 'animate_open_fresh'
  | 'animate_close_from_settled'
  | 'animate_reverse_midflight';

export interface FsCommentMotionDecisionInput {
  targetOpen: boolean;
  currentlyOpen: boolean;
  currentlyMounted: boolean;
  currentlyCompositing: boolean;
  canOpenNow: boolean;
  drawerWidth: number;
  animate: boolean;
  reduceMotion: boolean;
  windowRotating: boolean;
  orientationTransitioning: boolean;
  pageDisposed: boolean;
  heroActive: boolean;
  navPushTransitionActive: boolean;
}

export interface FsCommentMotionPlan {
  action: FsCommentMotionAction;
  targetOpen: boolean;
  startProgress: number;
  targetProgress: number;
}

export interface FsCommentVideoBox {
  w: number;
  h: number;
}

export interface FsCommentDrawerVisualPose {
  drawerTranslateX: number;
  drawerOpacity: number;
  bodyTranslateX: number;
  bodyOpacity: number;
  showRimShadow: boolean;
}

export interface FsCommentStageVideoPoseInput {
  compositing: boolean;
  settledOpen: boolean;
  progress: number;
  fullStageW: number;
  stageH: number;
  drawerW: number;
  videoW: number;
  videoH: number;
  fullAspectMode: string;
  splitAspectMode: string;
  videoScale: number;
  videoMirrored: boolean;
  videoPanX: number;
  videoPanY: number;
  compFullBoxW?: number;
  compFullBoxH?: number;
  compSplitBoxW?: number;
  compSplitBoxH?: number;
}

export interface FsCommentStageVideoPose {
  anchored: boolean;
  layoutW: number;
  layoutH: number;
  scaleX: number;
  scaleY: number;
  translateX: number;
  translateY: number;
  coverScaleX: number;
  coverScaleY: number;
  coverTranslateX: number;
  centerOverlayTranslateX: number;
  vrScaleX: number;
  vrTranslateX: number;
}

function clampUnit(v: number): number {
  if (!Number.isFinite(v)) {
    return 0;
  }
  if (v < 0) {
    return 0;
  }
  if (v > 1) {
    return 1;
  }
  return v;
}

function clampScaleRatio(v: number): number {
  if (!Number.isFinite(v) || v <= 0) {
    return 1;
  }
  if (v < 0.2) {
    return 0.2;
  }
  if (v > 2.0) {
    return 2.0;
  }
  return v;
}

function cleanZero(v: number): number {
  return Math.abs(v) < 0.0001 ? 0 : v;
}

/**
 * 计算指定舞台尺寸下的视频内容渲染框（与 `computeVideoRenderBox` 公式严格一致，零 SDK 依赖），
 * 供横屏评论栏展开/收起合成态计算纯 GPU 缩放倍率，避免动画全程改动 XComponent/ColorSurfaceView 物理尺寸。
 */
export function computeFsCommentVideoBox(
  stageW: number,
  stageH: number,
  videoW: number,
  videoH: number,
  aspectMode: string
): FsCommentVideoBox {
  const sw: number = Number.isFinite(stageW) && stageW > 1 ? stageW : 840;
  const sh: number = Number.isFinite(stageH) && stageH > 1 ? stageH : 390;
  if (aspectMode === 'stretch') {
    return { w: sw, h: sh };
  }
  let targetRatio: number = (Number.isFinite(videoW) && videoW > 0 && Number.isFinite(videoH) && videoH > 0)
    ? (videoW / videoH)
    : (16 / 9);
  if (aspectMode === '16:9') {
    targetRatio = 16 / 9;
  } else if (aspectMode === '4:3') {
    targetRatio = 4 / 3;
  } else if (aspectMode === '1:1') {
    targetRatio = 1.0;
  }
  const stageRatio: number = sw / sh;
  if (aspectMode === 'fill') {
    if (targetRatio > stageRatio) {
      return { w: Math.ceil(sh * targetRatio), h: sh };
    }
    return { w: sw, h: Math.ceil(sw / targetRatio) };
  }
  if (targetRatio > stageRatio) {
    return { w: sw, h: Math.max(1, Math.round(sw / targetRatio)) };
  }
  return { w: Math.max(1, Math.round(sh * targetRatio)), h: sh };
}

/**
 * 仲裁横屏侧边评论栏开合请求应执行的过渡路径：
 * - 若当前视口不支持横屏评论栏或宽度无效：统一收敛为关闭（已关闭态返回 noop，否则立即回退关闭）；
 * - 若已处于目标稳态（无在途合成且挂载状态一致）：返回 noop，避免重复启动动画；
 * - 若关闭动画/弱动画/旋转/转场/离页受限：返回 `commit_immediate` 原子直达终态；
 * - 若正在合成动画途中（快速连点开合）：返回 `animate_reverse_midflight`，原地平滑反向接力；
 * - 否则分别进入 `animate_open_fresh`（0 -> 1）或 `animate_close_from_settled`（1 -> 0）。
 */
export function resolveFsCommentMotionPlan(input: FsCommentMotionDecisionInput): FsCommentMotionPlan {
  const safeDrawerW: number = Number.isFinite(input.drawerWidth) && input.drawerWidth > 0 ? input.drawerWidth : 0;
  const eligible: boolean = input.canOpenNow && safeDrawerW > 0;
  if (!eligible) {
    if (!input.currentlyOpen && !input.currentlyMounted && !input.currentlyCompositing) {
      return { action: 'noop', targetOpen: false, startProgress: 0, targetProgress: 0 };
    }
    return { action: 'commit_immediate', targetOpen: false, startProgress: 0, targetProgress: 0 };
  }
  const effectiveTarget: boolean = input.targetOpen;
  if (input.currentlyOpen === effectiveTarget &&
    !input.currentlyCompositing &&
    input.currentlyMounted === effectiveTarget) {
    return {
      action: 'noop',
      targetOpen: effectiveTarget,
      startProgress: effectiveTarget ? 1 : 0,
      targetProgress: effectiveTarget ? 1 : 0
    };
  }
  const blocked: boolean = !input.animate ||
    input.reduceMotion ||
    input.windowRotating ||
    input.orientationTransitioning ||
    input.pageDisposed ||
    input.heroActive ||
    input.navPushTransitionActive;
  if (blocked) {
    return {
      action: 'commit_immediate',
      targetOpen: effectiveTarget,
      startProgress: effectiveTarget ? 1 : 0,
      targetProgress: effectiveTarget ? 1 : 0
    };
  }
  if (input.currentlyCompositing && input.currentlyMounted) {
    return {
      action: 'animate_reverse_midflight',
      targetOpen: effectiveTarget,
      startProgress: input.currentlyOpen ? 1 : 0,
      targetProgress: effectiveTarget ? 1 : 0
    };
  }
  if (effectiveTarget) {
    return {
      action: 'animate_open_fresh',
      targetOpen: true,
      startProgress: 0,
      targetProgress: 1
    };
  }
  return {
    action: 'animate_close_from_settled',
    targetOpen: false,
    startProgress: 1,
    targetProgress: 0
  };
}

/**
 * 计算右侧评论抽屉在过渡进度 `progress ∈ [0, 1]` 下的位移、透明度与内部内容层视差承接姿态：
 * - `progress = 0`：整体停泊在右边缘外（`+drawerWidth`），内容层附加轻度右偏与柔和透明；
 * - `progress = 1`：完整贴合右缘落位（`0`），内容层归零满不透明，全程零闪烁与零回弹露黑边。
 */
export function resolveFsCommentDrawerVisualPose(
  progress: number,
  drawerWidth: number,
  isFlagshipMotion: boolean,
  compositing: boolean
): FsCommentDrawerVisualPose {
  const p: number = clampUnit(progress);
  const safeW: number = Number.isFinite(drawerWidth) && drawerWidth > 0 ? drawerWidth : 356;
  const startDrawerOpacity: number = isFlagshipMotion
    ? FS_COMMENT_DRAWER_START_OPACITY_VIVID
    : FS_COMMENT_DRAWER_START_OPACITY_CLASSIC;
  const startBodyOffset: number = isFlagshipMotion
    ? FS_COMMENT_BODY_START_OFFSET_VIVID_VP
    : FS_COMMENT_BODY_START_OFFSET_CLASSIC_VP;
  const startBodyOpacity: number = isFlagshipMotion
    ? FS_COMMENT_BODY_START_OPACITY_VIVID
    : FS_COMMENT_BODY_START_OPACITY_CLASSIC;

  const drawerTx: number = cleanZero(Math.round(((1 - p) * safeW) * 10) / 10);
  const drawerOpacity: number = Math.round((startDrawerOpacity + (1 - startDrawerOpacity) * p) * 1000) / 1000;
  const bodyTx: number = cleanZero(Math.round(((1 - p) * startBodyOffset) * 10) / 10);
  const bodyOpacity: number = Math.round((startBodyOpacity + (1 - startBodyOpacity) * p) * 1000) / 1000;

  return {
    drawerTranslateX: drawerTx,
    drawerOpacity: drawerOpacity,
    bodyTranslateX: bodyTx,
    bodyOpacity: bodyOpacity,
    showRimShadow: compositing
  };
}

/**
 * 计算横屏评论栏开合与展开稳态下左侧视频舞台（XComponent / ColorSurfaceView / 封面 / 中央控件 / VR）的纯 GPU 姿态：
 * - 无论开合合成态还是展开稳态，视频 Surface 始终锚定全屏画框 `fullBox`，零尺寸重配、零 HWC 闪切；
 * - 合成态（舞台容器维持整屏宽 `fullStageW`）：随 `progress` 连续缩放到 `splitBox / fullBox` 并左移 `-drawerW / 2 * progress`；
 * - 展开稳态（舞台容器收束为 `fullStageW - drawerW`）：保持同等缩放比、`translateX` 归零，前后两帧视觉坐标完全重合（0.000px 跳变）；
 * - 完整保留用户双指放大、镜像与拖拽平移偏移。
 */
export function resolveFsCommentStageVideoPose(
  input: FsCommentStageVideoPoseInput
): FsCommentStageVideoPose {
  const safeFullW: number = Number.isFinite(input.fullStageW) && input.fullStageW > 100 ? input.fullStageW : 840;
  const safeH: number = Number.isFinite(input.stageH) && input.stageH > 100 ? input.stageH : 390;
  const safeDrawerW: number = Number.isFinite(input.drawerW) && input.drawerW > 0
    ? Math.min(input.drawerW, Math.max(0, safeFullW - 240))
    : 0;
  const splitStageW: number = Math.max(240, Math.floor(safeFullW - safeDrawerW));
  const safeScale: number = Number.isFinite(input.videoScale) && input.videoScale > 0 ? input.videoScale : 1;
  const safePanX: number = Number.isFinite(input.videoPanX) ? input.videoPanX : 0;
  const safePanY: number = Number.isFinite(input.videoPanY) ? input.videoPanY : 0;
  const signX: number = input.videoMirrored ? -1 : 1;

  const fullBox: FsCommentVideoBox = (
    input.compFullBoxW !== undefined && input.compFullBoxH !== undefined &&
    Number.isFinite(input.compFullBoxW) && input.compFullBoxW > 1 &&
    Number.isFinite(input.compFullBoxH) && input.compFullBoxH > 1
  )
    ? { w: input.compFullBoxW, h: input.compFullBoxH }
    : computeFsCommentVideoBox(safeFullW, safeH, input.videoW, input.videoH, input.fullAspectMode);

  if ((!input.compositing && !input.settledOpen) || safeDrawerW <= 0) {
    return {
      anchored: false,
      layoutW: fullBox.w,
      layoutH: fullBox.h,
      scaleX: signX * safeScale,
      scaleY: safeScale,
      translateX: cleanZero(safePanX),
      translateY: cleanZero(safePanY),
      coverScaleX: 1,
      coverScaleY: 1,
      coverTranslateX: 0,
      centerOverlayTranslateX: 0,
      vrScaleX: 1,
      vrTranslateX: 0
    };
  }

  const splitBox: FsCommentVideoBox = (
    input.compSplitBoxW !== undefined && input.compSplitBoxH !== undefined &&
    Number.isFinite(input.compSplitBoxW) && input.compSplitBoxW > 1 &&
    Number.isFinite(input.compSplitBoxH) && input.compSplitBoxH > 1
  )
    ? { w: input.compSplitBoxW, h: input.compSplitBoxH }
    : computeFsCommentVideoBox(splitStageW, safeH, input.videoW, input.videoH, input.splitAspectMode);

  const ratioX: number = clampScaleRatio(splitBox.w / Math.max(1, fullBox.w));
  const ratioY: number = clampScaleRatio(splitBox.h / Math.max(1, fullBox.h));

  if (input.compositing) {
    const p: number = clampUnit(input.progress);
    const curScaleX: number = Math.round((1 + (ratioX - 1) * p) * 10000) / 10000;
    const curScaleY: number = Math.round((1 + (ratioY - 1) * p) * 10000) / 10000;
    const centerShiftX: number = cleanZero(Math.round((-(safeDrawerW * 0.5) * p) * 10) / 10);
    const vrRatioX: number = clampScaleRatio(splitStageW / safeFullW);
    const curVrScaleX: number = Math.round((1 + (vrRatioX - 1) * p) * 10000) / 10000;
    return {
      anchored: true,
      layoutW: fullBox.w,
      layoutH: fullBox.h,
      scaleX: signX * safeScale * curScaleX,
      scaleY: safeScale * curScaleY,
      translateX: cleanZero(safePanX + centerShiftX),
      translateY: cleanZero(safePanY),
      coverScaleX: curScaleX,
      coverScaleY: curScaleY,
      coverTranslateX: centerShiftX,
      centerOverlayTranslateX: centerShiftX,
      vrScaleX: curVrScaleX,
      vrTranslateX: centerShiftX
    };
  }

  // 展开稳态：Stage 容器宽度已原子收束为 splitStageW，中心自然位于 splitStageW / 2，故 centerShiftX = 0
  return {
    anchored: true,
    layoutW: fullBox.w,
    layoutH: fullBox.h,
    scaleX: signX * safeScale * ratioX,
    scaleY: safeScale * ratioY,
    translateX: cleanZero(safePanX),
    translateY: cleanZero(safePanY),
    coverScaleX: 1,
    coverScaleY: 1,
    coverTranslateX: 0,
    centerOverlayTranslateX: 0,
    vrScaleX: 1,
    vrTranslateX: 0
  };
}

/**
 * 计算横屏评论栏开合动画的兜底落位超时（毫秒）：
 * - 覆盖优雅 / 均衡 / 快速三档速度下物理弹簧与减速曲线尾段，防止系统打断漏发 `onFinish` 导致合成态残留。
 */
export function resolveFsCommentSettleFallbackMs(
  opening: boolean,
  isFlagship: boolean,
  scaledOpenBaseMs: number,
  scaledCloseMs: number
): number {
  const safeOpenMs: number = Number.isFinite(scaledOpenBaseMs) && scaledOpenBaseMs > 60 ? scaledOpenBaseMs : 220;
  const safeCloseMs: number = Number.isFinite(scaledCloseMs) && scaledCloseMs > 60 ? scaledCloseMs : 250;
  if (opening) {
    return Math.round(isFlagship ? (safeOpenMs * 1.9 + 240) : (safeOpenMs + 140));
  }
  return Math.round(safeCloseMs + 140);
}

/**
 * 宿主侧非 `@State` 横屏评论动效快照控制器（消除额外响应式脏刷，统一管理代次防串台与合成锚点）：
 */
export class FsCommentDrawerMotionHost {
  animSeq: number = 0;
  compWinW: number = 0;
  compStageH: number = 0;
  compDrawerW: number = 0;
  compFullBoxW: number = 0;
  compFullBoxH: number = 0;
  compSplitBoxW: number = 0;
  compSplitBoxH: number = 0;

  nextAnimSeq(): number {
    this.animSeq += 1;
    return this.animSeq;
  }

  capture(
    winW: number,
    stageH: number,
    drawerW: number,
    fullBox: FsCommentVideoBox,
    splitBox: FsCommentVideoBox
  ): void {
    this.compWinW = winW;
    this.compStageH = stageH;
    this.compDrawerW = drawerW;
    this.compFullBoxW = fullBox.w;
    this.compFullBoxH = fullBox.h;
    this.compSplitBoxW = splitBox.w;
    this.compSplitBoxH = splitBox.h;
  }

  captureForViewport(
    fullW: number,
    stageH: number,
    drawerW: number,
    splitW: number,
    videoW: number,
    videoH: number,
    fullAspectMode: string,
    splitAspectMode: string
  ): void {
    const fullBox: FsCommentVideoBox = computeFsCommentVideoBox(fullW, stageH, videoW, videoH, fullAspectMode);
    const splitBox: FsCommentVideoBox = computeFsCommentVideoBox(splitW, stageH, videoW, videoH, splitAspectMode);
    this.capture(fullW, stageH, drawerW, fullBox, splitBox);
  }

  stagePoseFor(
    compositing: boolean,
    settledOpen: boolean,
    progress: number,
    fallbackFullW: number,
    fallbackStageH: number,
    drawerW: number,
    videoW: number,
    videoH: number,
    fullAspectMode: string,
    splitAspectMode: string,
    videoScale: number,
    videoMirrored: boolean,
    videoPanX: number,
    videoPanY: number
  ): FsCommentStageVideoPose {
    const fullW: number = (compositing && this.compWinW > 100) ? this.compWinW : fallbackFullW;
    const stageH: number = (compositing && this.compStageH > 100) ? this.compStageH : fallbackStageH;
    return resolveFsCommentStageVideoPose({
      compositing: compositing,
      settledOpen: settledOpen,
      progress: progress,
      fullStageW: fullW,
      stageH: stageH,
      drawerW: drawerW,
      videoW: videoW,
      videoH: videoH,
      fullAspectMode: fullAspectMode,
      splitAspectMode: splitAspectMode,
      videoScale: videoScale,
      videoMirrored: videoMirrored,
      videoPanX: videoPanX,
      videoPanY: videoPanY,
      compFullBoxW: compositing ? this.compFullBoxW : undefined,
      compFullBoxH: compositing ? this.compFullBoxH : undefined,
      compSplitBoxW: compositing ? this.compSplitBoxW : undefined,
      compSplitBoxH: compositing ? this.compSplitBoxH : undefined
    });
  }

  reset(): void {
    this.compWinW = 0;
    this.compStageH = 0;
    this.compDrawerW = 0;
    this.compFullBoxW = 0;
    this.compFullBoxH = 0;
    this.compSplitBoxW = 0;
    this.compSplitBoxH = 0;
  }
}
