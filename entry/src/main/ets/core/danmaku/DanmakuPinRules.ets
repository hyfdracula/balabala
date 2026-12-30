export interface DanmakuMotionStepInput {
  isPinned: boolean;
  x: number;
  width: number;
  speedPxPerSec: number;
  dtSec: number;
  clockMs: number;
  spawnedAtMs: number;
  durationMs: number;
  pinnedFixedElapsedMs: number;
}

export interface DanmakuMotionStepResult {
  alive: boolean;
  nextX: number;
  nextSpawnedAtMs: number;
}

export interface PickedDanmakuAnchor {
  x: number;
  y: number;
  width: number;
  height: number;
  tapX: number;
}

export type PickedDanmakuPlacement = 'below' | 'above' | 'fallback';

export interface PickedDanmakuCardFrame {
  x: number;
  y: number;
  width: number;
  placement: PickedDanmakuPlacement;
  arrowOffsetX: number;
}

export type PickedDanmakuStageTapAction = 'dismiss_only' | 'pick_danmaku' | 'toggle_controls';

export const PICKED_DANMAKU_CARET_HEIGHT: number = 7;
export const PICKED_DANMAKU_ANCHOR_GAP: number = 10;
const PICKED_DANMAKU_ARROW_MIN_INSET: number = 24;

/**
 * 判定弹幕 DisplaySync 60Hz 帧循环是否需要保持运行：
 * - 暂停、关闭弹幕或处于转场/旋转过渡期时一律停表；
 * - 无活跃弹幕且画布已清空时：直播仅在有待消费弹幕时运行，点播仅在已载入弹幕列表时运行，
 *   避免 0 弹幕 HDR 视频或静默直播间持续 60Hz 空转唤醒主线程与 VSync 合成。
 */
export function shouldRunDanmakuDisplaySync(
  isPlaying: boolean,
  dmEnabled: boolean,
  pausedForTransition: boolean,
  isLive: boolean,
  liveItemsCount: number,
  pendingLiveCount: number,
  activeCount: number,
  canvasDirty: boolean,
  appInBackground: boolean = false
): boolean {
  if (!isPlaying || !dmEnabled || pausedForTransition || appInBackground) {
    return false;
  }
  if (activeCount > 0 || canvasDirty) {
    return true;
  }
  return isLive ? pendingLiveCount > 0 : liveItemsCount > 0;
}

/**
 * 判定点播视频缓冲暂停期间弹幕层是否同步冻结：
 * - 点播弹幕按媒体时间轴推进，AVPlayer 缓冲时 isPlaying 仍维持 true，仅 isBuffering 置真，
 *   必须显式冻结画布帧循环，待缓冲结束后从原位置续滚，避免画面停住而弹幕继续漂移；
 * - 直播弹幕跟随实时消息流而非媒体进度，缓冲期间不冻结。
 */
export function shouldFreezeDanmakuDuringBuffering(isLive: boolean, isBuffering: boolean): boolean {
  return !isLive && isBuffering;
}

/**
 * 判断画布上某条活跃弹幕是否处于被点选冻结状态：
 * - 优先使用运行时唯一 activeUid 精确匹配，杜绝空 id 或重复文案误冻其它弹幕；
 * - 兜底仅在未解析到 activeUid 时按非空 itemId 匹配。
 */
export function isActiveDanmakuPinned(
  activeUid: number,
  pinnedActiveUid: number,
  itemId: string,
  pinnedItemId: string
): boolean {
  if (pinnedActiveUid > 0) {
    return activeUid === pinnedActiveUid;
  }
  return pinnedItemId !== '' && itemId === pinnedItemId;
}

/** 计算固定顶部/底部弹幕被点选瞬间的已展示时长，便于冻结期间锁住剩余倒计时 */
export function computePickedDanmakuFixedElapsedMs(
  clockMs: number,
  spawnedAtMs: number,
  durationMs: number
): number {
  const safeDur: number = Number.isFinite(durationMs) && durationMs > 0 ? durationMs : 0;
  const rawElapsed: number = (Number.isFinite(clockMs) && Number.isFinite(spawnedAtMs))
    ? (clockMs - spawnedAtMs)
    : 0;
  return Math.max(0, Math.min(safeDur, rawElapsed));
}

/**
 * 单条活跃弹幕单帧步进纯函数：
 * - 滚动弹幕（speedPxPerSec > 0）被点选冻结时保持当前 x 坐标不变且不提前离场，关闭选项后下一帧即从原位平滑续滚；
 * - 固定顶/底弹幕（speedPxPerSec <= 0）被点选冻结时同步推移 spawnedAtMs 锁住剩余停留时长，松开后自然走完余下时长。
 */
export function stepDanmakuMotion(input: DanmakuMotionStepInput): DanmakuMotionStepResult {
  const safeDt: number = Number.isFinite(input.dtSec) && input.dtSec > 0 ? input.dtSec : 0;
  const safeDur: number = Number.isFinite(input.durationMs) && input.durationMs > 0 ? input.durationMs : 0;
  if (input.isPinned) {
    if (input.speedPxPerSec > 0) {
      return {
        alive: true,
        nextX: input.x,
        nextSpawnedAtMs: input.spawnedAtMs
      };
    }
    const clampedElapsed: number = Math.max(0, Math.min(safeDur, Number.isFinite(input.pinnedFixedElapsedMs) ? input.pinnedFixedElapsedMs : 0));
    return {
      alive: true,
      nextX: input.x,
      nextSpawnedAtMs: input.clockMs - clampedElapsed
    };
  }
  if (input.speedPxPerSec > 0) {
    const nextX: number = input.x - input.speedPxPerSec * safeDt;
    return {
      alive: (nextX + input.width) >= -24,
      nextX: nextX,
      nextSpawnedAtMs: input.spawnedAtMs
    };
  }
  const alive: boolean = Math.abs(input.clockMs - input.spawnedAtMs) <= safeDur;
  return {
    alive: alive,
    nextX: input.x,
    nextSpawnedAtMs: input.spawnedAtMs
  };
}

/**
 * 播放舞台单击与点选弹幕浮卡仲裁：
 * - 当弹幕选项菜单已展开时，点按菜单外任何区域仅负责立刻关闭菜单并放行该条弹幕继续滚动，
 *   绝不连带呼出/隐藏播放控制栏，也不重新点选穿透到下方的另一条弹幕。
 */
export function decideStageTapWithPickedDanmaku(
  pickedDanmakuOpen: boolean,
  hitNewDanmaku: boolean
): PickedDanmakuStageTapAction {
  if (pickedDanmakuOpen) {
    return 'dismiss_only';
  }
  if (hitNewDanmaku) {
    return 'pick_danmaku';
  }
  return 'toggle_controls';
}

/**
 * 估算点选弹幕浮卡首帧高度（用于在 onAreaChange 实测高度回来之前即精确对齐下方/上方落位，消除首帧跳动）。
 */
export function estimatePickedDanmakuCardHeight(
  cardW: number,
  displayText: string,
  isLive: boolean,
  canLike: boolean,
  hasSenderHash: boolean
): number {
  const safeW: number = Number.isFinite(cardW) && cardW > 0 ? cardW : 336;
  const availTextW: number = Math.max(80, safeW - 22 - (isLive ? 0 : 48) - 36);
  let estTextW: number = 0;
  for (let i = 0; i < displayText.length; i++) {
    const code: number = displayText.charCodeAt(i);
    estTextW += code > 127 ? 12 : 6.8;
  }
  const textRowH: number = estTextW > availTextW ? 34 : 24;
  const compact: boolean = safeW < 360;
  const pillPadH: number = compact ? 15 : 18;
  const pillGap: number = compact ? 4.5 : 6;
  let totalPillW: number = 0;
  let pillCount: number = 0;
  if (canLike) {
    totalPillW += pillPadH + 40;
    pillCount++;
  }
  // 复制 + 屏蔽词 + 关闭点选
  totalPillW += (pillPadH + 22) + (pillPadH + 33) + (pillPadH + 44);
  pillCount += 3;
  if (hasSenderHash) {
    totalPillW += pillPadH + 35;
    pillCount++;
  }
  if (!isLive) {
    totalPillW += pillPadH + 22;
    pillCount++;
  }
  totalPillW += Math.max(0, pillCount - 1) * pillGap;
  const innerW: number = Math.max(120, safeW - 22);
  const pillsRowH: number = totalPillW > innerW ? 56 : 28;
  return 16 + textRowH + 7 + pillsRowH;
}

/**
 * 计算点选弹幕浮卡的显式宽高、上下翻转与水平对齐落位（严禁仅写 maxWidth 引发横屏居中溢出）：
 * - 传入被选弹幕舞台锚框 anchor 时，优先紧贴该条弹幕正下方并水平居中对齐（超长弹幕就近跟随指尖）；
 * - 若下方空间不足（如底部弹幕或竖屏低轨），自动翻转至该条弹幕正上方，绝不遮挡被选弹幕或裁切出屏；
 * - 未传 anchor 时回退顶部安全落位，兼容旧调用与兜底场景；
 * - 兼容直板竖屏、横屏全屏、折叠屏双栏、Pura X 矮视口与平板宽屏物理挖孔顶距。
 */
export function computePickedDanmakuCardFrame(
  stageW: number,
  stageH: number,
  sidePad: number,
  preferredTopY: number,
  estimatedCardH: number = 96,
  anchor?: PickedDanmakuAnchor | null,
  topSafePad: number = 8
): PickedDanmakuCardFrame {
  const safeW: number = Number.isFinite(stageW) && stageW > 0 ? stageW : 360;
  const safeH: number = Number.isFinite(stageH) && stageH > 0 ? stageH : 220;
  const safePad: number = Number.isFinite(sidePad) && sidePad >= 0 ? sidePad : 12;
  const availW: number = Math.max(220, safeW - safePad * 2);
  const cardW: number = Math.min(392, availW);
  const minX: number = Math.max(0, Math.min(safePad, Math.max(0, safeW - cardW)));
  const maxX: number = Math.max(minX, safeW - safePad - cardW);
  const safeEstH: number = Number.isFinite(estimatedCardH) && estimatedCardH > 0 ? estimatedCardH : 96;
  const minTop: number = Math.max(8, Number.isFinite(topSafePad) && topSafePad > 0 ? Math.round(topSafePad) : 8);
  const bottomPad: number = 10;
  const maxTop: number = Math.max(minTop, safeH - safeEstH - bottomPad);

  const hasValidAnchor: boolean = anchor !== null && anchor !== undefined &&
    Number.isFinite(anchor.x) && Number.isFinite(anchor.y) &&
    Number.isFinite(anchor.width) && Number.isFinite(anchor.height) &&
    anchor.width > 0 && anchor.height > 0;

  if (!hasValidAnchor) {
    const rawTop: number = Number.isFinite(preferredTopY) ? preferredTopY : minTop;
    const clampedY: number = Math.max(minTop, Math.min(maxTop, rawTop));
    return {
      x: minX,
      y: clampedY,
      width: cardW,
      placement: 'fallback',
      arrowOffsetX: -1
    };
  }

  const a: PickedDanmakuAnchor = anchor!;
  const visLeft: number = Math.max(0, Math.min(safeW, a.x));
  const visRight: number = Math.max(visLeft, Math.min(safeW, a.x + a.width));
  const visW: number = visRight - visLeft;
  const hasTapX: boolean = Number.isFinite(a.tapX) && a.tapX >= 0 && a.tapX <= safeW;
  let focusX: number;
  if (visW <= 0) {
    focusX = hasTapX ? a.tapX : (safeW * 0.5);
  } else if (visW > cardW * 0.75 && hasTapX) {
    const inset: number = Math.min(16, visW * 0.25);
    focusX = Math.max(visLeft + inset, Math.min(visRight - inset, a.tapX));
  } else {
    focusX = (visLeft + visRight) * 0.5;
  }

  const desiredX: number = Math.round(focusX - cardW * 0.5);
  const cardX: number = Math.max(minX, Math.min(maxX, desiredX));

  const anchorTop: number = Math.max(0, Math.min(safeH, a.y));
  const anchorBottom: number = Math.max(anchorTop, Math.min(safeH, a.y + a.height));
  const belowMinTop: number = Math.max(minTop, Math.round(anchorBottom + PICKED_DANMAKU_ANCHOR_GAP));
  const fitsBelow: boolean = (belowMinTop + safeEstH) <= (safeH - bottomPad);
  const aboveCandidateY: number = Math.round(anchorTop - PICKED_DANMAKU_ANCHOR_GAP - safeEstH);
  const fitsAbove: boolean = aboveCandidateY >= minTop;

  let cardY: number;
  let placement: PickedDanmakuPlacement;
  if (fitsBelow) {
    cardY = belowMinTop;
    placement = 'below';
  } else if (fitsAbove) {
    cardY = aboveCandidateY;
    placement = 'above';
  } else {
    const spaceBelow: number = (safeH - bottomPad) - anchorBottom;
    const spaceAbove: number = anchorTop - minTop;
    if (spaceBelow >= spaceAbove) {
      cardY = Math.max(minTop, Math.min(maxTop, belowMinTop));
      placement = 'below';
    } else {
      cardY = Math.max(minTop, Math.min(maxTop, aboveCandidateY));
      placement = 'above';
    }
  }

  const hasClearBelowGap: boolean = placement === 'below' &&
    cardY >= (anchorBottom + PICKED_DANMAKU_CARET_HEIGHT + 1);
  const hasClearAboveGap: boolean = placement === 'above' &&
    (cardY + safeEstH + PICKED_DANMAKU_CARET_HEIGHT + 1) <= anchorTop;
  let arrowOffsetX: number = -1;
  if (hasClearBelowGap || hasClearAboveGap) {
    const inset: number = Math.min(PICKED_DANMAKU_ARROW_MIN_INSET, Math.floor(cardW * 0.25));
    arrowOffsetX = Math.round(Math.max(inset, Math.min(cardW - inset, focusX - cardX)));
  }

  return {
    x: cardX,
    y: cardY,
    width: cardW,
    placement: placement,
    arrowOffsetX: arrowOffsetX
  };
}
