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

export interface PickedDanmakuCardFrame {
  x: number;
  y: number;
  width: number;
}

export type PickedDanmakuStageTapAction = 'dismiss_only' | 'pick_danmaku' | 'toggle_controls';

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
 * 计算点选弹幕浮卡的显式宽高与安全落位（严禁仅写 maxWidth 引发横屏居中溢出）：
 * - 兼容直板竖屏、横屏全屏、折叠屏双栏、Pura X 矮视口与平板宽屏；
 * - 纵向自动夹逼在舞台可见高度内，避免短舞台底部裁切。
 */
export function computePickedDanmakuCardFrame(
  stageW: number,
  stageH: number,
  sidePad: number,
  preferredTopY: number,
  estimatedCardH: number = 96
): PickedDanmakuCardFrame {
  const safeW: number = Number.isFinite(stageW) && stageW > 0 ? stageW : 360;
  const safeH: number = Number.isFinite(stageH) && stageH > 0 ? stageH : 220;
  const safePad: number = Number.isFinite(sidePad) && sidePad >= 0 ? sidePad : 12;
  const availW: number = Math.max(220, safeW - safePad * 2);
  const cardW: number = Math.min(392, availW);
  const clampedX: number = Math.max(0, Math.min(safePad, Math.max(0, safeW - cardW)));
  const safeEstH: number = Number.isFinite(estimatedCardH) && estimatedCardH > 0 ? estimatedCardH : 96;
  const minTop: number = 8;
  const maxTop: number = Math.max(minTop, safeH - safeEstH - 10);
  const rawTop: number = Number.isFinite(preferredTopY) ? preferredTopY : minTop;
  const clampedY: number = Math.max(minTop, Math.min(maxTop, rawTop));
  return {
    x: clampedX,
    y: clampedY,
    width: cardW
  };
}
