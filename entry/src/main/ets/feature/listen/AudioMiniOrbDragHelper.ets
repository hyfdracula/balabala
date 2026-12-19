/**
 * 右侧音频迷你悬浮球（智控球）纵向拖动几何与状态计算纯逻辑模块：
 * - 严格隔离「静止停靠位置计算」与「拖动会话状态」，彻底杜绝先置 dragging=true 再读取起点导致每次均从 minB 起始的逻辑错序；
 * - 拖动过程优先以应用窗口绝对纵坐标（TouchObject.windowY / FingerInfo.globalY）换算 1:1 跟手位移，
 *   配合外层零布局动画的 GPU translate，避免布局 margin 高频重排与隐式弹簧动画拖尾；
 * - 所有几何边界与落位比例计算均做有限数兜底与严格区间钳制，兼容直板/横屏/折叠外屏/平板/分屏与底栏自动隐藏态。
 */

export const AUDIO_MINI_ORB_DEFAULT_Y_RATIO: number = 0.12;
export const AUDIO_MINI_ORB_DRAG_MOVED_THRESHOLD_VP: number = 4;

export interface AudioMiniOrbBounds {
  minBottom: number;
  maxBottom: number;
}

export interface AudioMiniOrbDragSession {
  active: boolean;
  startBottom: number;
  currentBottom: number;
  translateY: number;
  anchorGlobalY: number;
  anchorOffsetY: number;
  moved: boolean;
}

export interface AudioMiniOrbCommitResult {
  finalBottom: number;
  ratio: number;
  didMove: boolean;
  positionChanged: boolean;
}

/** 归一化右侧悬浮球纵向比例到 [0, 1]（非有限数回退默认值 0.12） */
export function clampAudioMiniYRatio(ratio: number): number {
  if (!Number.isFinite(ratio)) {
    return AUDIO_MINI_ORB_DEFAULT_Y_RATIO;
  }
  if (ratio < 0) {
    return 0;
  }
  if (ratio > 1) {
    return 1;
  }
  return ratio;
}

/** 与 PrefsStore.saveAudioMiniRightYRatio 保持一致的 3 位小数持久化舍入 */
export function roundAudioMiniYRatio(ratio: number): number {
  const safe: number = clampAudioMiniYRatio(ratio);
  return Math.round(safe * 1000) / 1000;
}

/** 计算右侧悬浮球纵向安全停靠区间 [minBottom, maxBottom]（单位 vp） */
export function computeAudioMiniOrbBounds(
  winHeightVp: number,
  topInset: number,
  orbSize: number,
  safeMinBottom: number
): AudioMiniOrbBounds {
  const minB: number = Number.isFinite(safeMinBottom) ? Math.max(0, Math.round(safeMinBottom)) : 18;
  const safeTop: number = Number.isFinite(topInset) ? Math.max(0, topInset) : 40;
  const topClear: number = safeTop + 76;
  const safeOrb: number = Number.isFinite(orbSize) && orbSize > 0 ? orbSize : 52;
  const itemH: number = Math.max(safeOrb, 56);
  const safeWinH: number = Number.isFinite(winHeightVp) && winHeightVp > 0 ? winHeightVp : 844;
  const maxB: number = Math.max(minB, Math.round(safeWinH - topClear - itemH));
  return { minBottom: minB, maxBottom: maxB };
}

/**
 * 纯函数计算悬浮球静止停靠时的底部边距（vp）：
 * 仅依赖安全边界与持久化比例，绝不读取任何瞬态拖动标志或历史起点。
 */
export function computeAudioMiniRestingBottom(bounds: AudioMiniOrbBounds, yRatio: number): number {
  const minB: number = bounds.minBottom;
  const maxB: number = Math.max(minB, bounds.maxBottom);
  const ratio: number = clampAudioMiniYRatio(yRatio);
  const base: number = minB + (maxB - minB) * ratio;
  return Math.max(minB, Math.min(maxB, Math.round(base)));
}

/** 构造空闲态拖动会话 */
export function createIdleAudioMiniOrbDragSession(): AudioMiniOrbDragSession {
  return {
    active: false,
    startBottom: 0,
    currentBottom: 0,
    translateY: 0,
    anchorGlobalY: Number.NaN,
    anchorOffsetY: 0,
    moved: false
  };
}

/**
 * 启动一次纵向拖动会话：
 * - 起点严格采用当前真实静止位置 restingBottom；
 * - 若具备有效的手指按下窗口坐标 touchDownGlobalY（且与 Pan 起点事件坐标自洽），直接以按下点为锚，
 *   消除触发阈值 distance 带来的首帧滞后；否则自动以 eventGlobalY - eventOffsetY 反推窗口锚点或回退 offsetY。
 */
export function beginAudioMiniOrbDrag(
  bounds: AudioMiniOrbBounds,
  restingBottom: number,
  touchDownGlobalY: number,
  eventGlobalY: number,
  eventOffsetY: number
): AudioMiniOrbDragSession {
  const minB: number = bounds.minBottom;
  const maxB: number = Math.max(minB, bounds.maxBottom);
  const rawStart: number = Number.isFinite(restingBottom) ? restingBottom : minB;
  const startBottom: number = Math.max(minB, Math.min(maxB, Math.round(rawStart)));
  const safeOffsetY: number = Number.isFinite(eventOffsetY) ? eventOffsetY : 0;

  let anchorGlobalY: number = Number.NaN;
  const anchorOffsetY: number = 0;

  if (Number.isFinite(eventGlobalY)) {
    if (Number.isFinite(touchDownGlobalY) && Math.abs((eventGlobalY - touchDownGlobalY) - safeOffsetY) <= 48) {
      anchorGlobalY = touchDownGlobalY;
    } else {
      anchorGlobalY = eventGlobalY - safeOffsetY;
    }
  }

  const deltaY: number = (Number.isFinite(anchorGlobalY) && Number.isFinite(eventGlobalY))
    ? (eventGlobalY - anchorGlobalY)
    : (safeOffsetY - anchorOffsetY);
  const currentBottom: number = Math.max(minB, Math.min(maxB, Math.round(startBottom - deltaY)));
  const translateY: number = startBottom - currentBottom;
  const moved: boolean =
    Math.abs(deltaY) > AUDIO_MINI_ORB_DRAG_MOVED_THRESHOLD_VP ||
    Math.abs(currentBottom - startBottom) >= 1;

  return {
    active: true,
    startBottom: startBottom,
    currentBottom: currentBottom,
    translateY: translateY,
    anchorGlobalY: anchorGlobalY,
    anchorOffsetY: anchorOffsetY,
    moved: moved
  };
}

/**
 * 更新一次纵向拖动帧：
 * - translateY = startBottom - currentBottom（上移为负、下移为正，与 ArkUI translate.y 坐标系一致）；
 * - 净视觉底边距恒等于 startBottom - translateY === currentBottom。
 */
export function updateAudioMiniOrbDrag(
  session: AudioMiniOrbDragSession,
  bounds: AudioMiniOrbBounds,
  eventGlobalY: number,
  eventOffsetY: number
): AudioMiniOrbDragSession {
  if (!session.active) {
    return session;
  }
  const minB: number = bounds.minBottom;
  const maxB: number = Math.max(minB, bounds.maxBottom);

  let deltaY: number = 0;
  if (Number.isFinite(session.anchorGlobalY) && Number.isFinite(eventGlobalY)) {
    deltaY = eventGlobalY - session.anchorGlobalY;
  } else if (!Number.isFinite(session.anchorGlobalY) && Number.isFinite(eventOffsetY)) {
    deltaY = eventOffsetY - session.anchorOffsetY;
  } else {
    // 结束态若事件缺失同源坐标（如松手帧 fingerList 为空），维持上一帧已确认位置，严禁回跳
    const clampedKeep: number = Math.max(minB, Math.min(maxB, Math.round(session.currentBottom)));
    return {
      active: true,
      startBottom: session.startBottom,
      currentBottom: clampedKeep,
      translateY: session.startBottom - clampedKeep,
      anchorGlobalY: session.anchorGlobalY,
      anchorOffsetY: session.anchorOffsetY,
      moved: session.moved
    };
  }

  const currentBottom: number = Math.max(minB, Math.min(maxB, Math.round(session.startBottom - deltaY)));
  const translateY: number = session.startBottom - currentBottom;
  const moved: boolean =
    session.moved ||
    Math.abs(deltaY) > AUDIO_MINI_ORB_DRAG_MOVED_THRESHOLD_VP ||
    Math.abs(currentBottom - session.startBottom) >= 1;

  return {
    active: true,
    startBottom: session.startBottom,
    currentBottom: currentBottom,
    translateY: translateY,
    anchorGlobalY: session.anchorGlobalY,
    anchorOffsetY: session.anchorOffsetY,
    moved: moved
  };
}

/** 结束本次拖动并产出最终停靠底边距与持久化比例 */
export function commitAudioMiniOrbDrag(
  session: AudioMiniOrbDragSession,
  bounds: AudioMiniOrbBounds,
  eventGlobalY: number = Number.NaN,
  eventOffsetY: number = Number.NaN
): AudioMiniOrbCommitResult {
  const minB: number = bounds.minBottom;
  const maxB: number = Math.max(minB, bounds.maxBottom);
  const settled: AudioMiniOrbDragSession = session.active
    ? updateAudioMiniOrbDrag(session, bounds, eventGlobalY, eventOffsetY)
    : session;
  const finalBottom: number = Math.max(minB, Math.min(maxB, Math.round(settled.currentBottom)));
  const rawRatio: number = maxB > minB
    ? (finalBottom - minB) / (maxB - minB)
    : AUDIO_MINI_ORB_DEFAULT_Y_RATIO;
  const ratio: number = roundAudioMiniYRatio(rawRatio);
  const positionChanged: boolean = Math.abs(finalBottom - settled.startBottom) >= 1;
  return {
    finalBottom: finalBottom,
    ratio: ratio,
    didMove: settled.moved,
    positionChanged: positionChanged
  };
}
