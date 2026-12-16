/**
 * 播放页及兄弟播放器进度条防误触与跨会话时钟隔离纯逻辑核心（零 HarmonyOS SDK 依赖）：
 * - 统一夹紧 ArkUI Slider 绑定值至 [0, max]，彻底阻断长视频切入短视频瞬间 `value > max` 引发的内部夹紧回调；
 * - 统一门禁 Slider `Click` / `End` 提交，拦截无真实拖拽或无近期触摸时 ArkUI 合成的幽灵 `SliderChangeMode.End`；
 * - 统一按 `videoSessionSeq` 隔离延迟回补的 `latestTimeUpdateMs`，防止上一视频旧进度覆写新视频 `currentMs`。
 */

export interface SliderCommitGuardInput {
  isEndMode: boolean;
  switchingVideoSession: boolean;
  durationMs: number;
  wasDraggingSlider: boolean;
  sliderBarTouchActive: boolean;
  sliderBarTouchTs: number;
  nowTs: number;
}

/** 夹紧 ArkUI Slider 绑定值至 [0, max]，避免新旧条目切换瞬间 value > max 触发系统内部夹紧回调 */
export function playerClampSliderValueMs(
  rawMs: number,
  durationMs: number,
  minMax: number = 1000
): number {
  const floorMax: number = Number.isFinite(minMax) && minMax > 0 ? minMax : 1000;
  const maxMs: number = Math.max(floorMax, Number.isFinite(durationMs) && durationMs > 0 ? durationMs : 0);
  if (!Number.isFinite(rawMs) || rawMs <= 0) {
    return 0;
  }
  return Math.min(maxMs, rawMs);
}

/**
 * 校验 PlayerPage Slider onChange 提交（Click / End）是否来自真实用户交互：
 * - 切视频会话过渡期间（switchingVideoSession）或时长未就绪时一律忽略；
 * - SliderChangeMode.End 必须伴随真实拖拽（Begin/Moving）或近期触摸事件，彻底阻断 ArkUI value > max 自动夹紧引发的幽灵 seek(durationMs)。
 */
export function shouldAcceptPlayerSliderCommit(input: SliderCommitGuardInput): boolean {
  if (input.switchingVideoSession || !Number.isFinite(input.durationMs) || input.durationMs <= 0) {
    return false;
  }
  if (!input.isEndMode) {
    return true;
  }
  if (input.wasDraggingSlider || input.sliderBarTouchActive) {
    return true;
  }
  return input.sliderBarTouchTs > 0 &&
    (input.nowTs - input.sliderBarTouchTs) >= 0 &&
    (input.nowTs - input.sliderBarTouchTs) < 600;
}

/**
 * 校验单态进度条（StoryPage / AudioPlayerPage / PlayerCastSheet）的 End 回调是否来自真实拖拽：
 * - 无先导 Begin/Moving 拖拽态的 End 回调一律视为 ArkUI value > max 自动夹紧合成事件，直接丢弃。
 */
export function shouldAcceptSimpleSliderEnd(wasDragging: boolean): boolean {
  return wasDragging === true;
}

/**
 * 校验转场/旋转收尾时是否允许用 latestTimeUpdateMs 回补 currentMs：
 * - 严格按 videoSessionSeq 隔离跨视频旧时间戳，防止前一条长视频的 94s 回写到新切入的 28s 短视频；
 * - 返回 -1 表示无需/禁止同步。
 */
export function resolveDeferredTimeSyncMs(
  latestTimeUpdateMs: number,
  latestSessionSeq: number,
  currentSessionSeq: number,
  currentMs: number,
  durationMs: number,
  isDraggingSlider: boolean,
  switchingVideoSession: boolean
): number {
  if (isDraggingSlider || switchingVideoSession) {
    return -1;
  }
  if (latestSessionSeq <= 0 || latestSessionSeq !== currentSessionSeq) {
    return -1;
  }
  if (!Number.isFinite(latestTimeUpdateMs) || latestTimeUpdateMs <= 0) {
    return -1;
  }
  const safeDur: number = Number.isFinite(durationMs) && durationMs > 0 ? durationMs : 0;
  const clamped: number = safeDur > 0 ? Math.min(latestTimeUpdateMs, safeDur) : latestTimeUpdateMs;
  return clamped !== currentMs ? clamped : -1;
}
