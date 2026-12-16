/**
 * 全仓统一播放 / 暂停乐观状态、双向异步竞态仲裁与暂停必收敛纯逻辑（零 SDK 依赖，支持 Node 单测直跑）：
 * - 统一收口 #356（点击暂停/播放 0ms 乐观响应、首帧补发 playing、热路径免阻塞 IPC、连点乱序仲裁）
 *   与 #396（听视频/听音乐后台切回双向竞态仲裁、暂停必收敛与 1.2s 停滞校验、权威 UI 播放态判定）；
 * - 严格守卫视频首帧前封面防黑闪（!firstFrameEmitted && !isAudioOnly 不提前撤封面）、纯音频流 0ms 乐观续播、
 *   prepared 态不短路（保证 seek/倍速/音量初始化完整执行）与外部中断/切后台立即回滚。
 */

export type PendingPlayPauseIntent = '' | 'play' | 'pause';

export const PLAY_PAUSE_INTENT_TIMEOUT_MS: number = 1500;
export const PAUSE_VERIFY_WATCHDOG_MS: number = 1200;
export const FRESH_POS_CACHE_MAX_AGE_MS: number = 350;
export const MAX_PENDING_PLAY_REISSUE: number = 2;

export type PauseNativeAction =
  | 'call_native_pause'
  | 'cancel_pending_prepare_and_emit_paused'
  | 'emit_paused_only';

export interface PlayPauseReconcileInput {
  incomingState: string;
  isUserOrNormalReason: boolean;
  pendingIntent: PendingPlayPauseIntent;
  intentAgeMs: number;
  userPausedIntent: boolean;
  appInBackground: boolean;
  pausedByAudioInterrupt: boolean;
  bgInterruptedByAudioFocus?: boolean;
  pausedForBgDisabled: boolean;
  reissuePlayCount: number;
}

export type PlayPauseReconcileAction =
  | 'emit_clear'
  | 'suppress_and_reissue_pause'
  | 'suppress_and_reissue_play';

export function isTerminalOrLifecycleState(state: string): boolean {
  return state === 'idle' ||
    state === 'initialized' ||
    state === 'prepared' ||
    state === 'stopped' ||
    state === 'completed' ||
    state === 'error' ||
    state === 'released';
}

/**
 * 决定 `AvPlayerController.pause()` 的原生操作分支：
 * - 无论底层当前是否仍处于 `'playing'`，调用方都会同步收敛 UI 为暂停态，杜绝原生已停/异常时按钮永久卡在暂停图标。
 */
export function decidePauseAction(hasPlayer: boolean, nativeState: string): PauseNativeAction {
  if (!hasPlayer) {
    return 'emit_paused_only';
  }
  if (nativeState === 'playing') {
    return 'call_native_pause';
  }
  if (nativeState === 'initialized' || nativeState === 'prepared') {
    return 'cancel_pending_prepare_and_emit_paused';
  }
  return 'emit_paused_only';
}

/**
 * 判断点击暂停时是否处于在途异步暂停过渡窗（需挂载兜底仲裁）：
 * - 正在播放（nativeState === 'playing'），或正在取消一笔尚未落定的起播/续播（pendingIntent === 'play'）时立即切 UI，
 *   避免被动等待 HiStreamer / AudioRenderer 排空 IPC 造成明显卡顿感。
 */
export function shouldEmitOptimisticPause(
  nativeState: string,
  pendingIntent: PendingPlayPauseIntent
): boolean {
  return nativeState === 'playing' || pendingIntent === 'play';
}

/**
 * 判断点击播放时是否可 0ms 乐观通知 UI 切至播放态：
 * - 视频模式下仅在已有画面首帧（firstFrameEmitted）且无需重建底层会话时立即回调 'playing'，
 *   严禁在首帧前（prepared 封面占位期）提前触发 onStateChange('playing') 误撤封面造成闪黑；
 * - 纯音频 / 听视频模式（isAudioOnly=true）无视频画面黑闪风险且不会触发 startRenderFrame，允许直接 0ms 乐观同步。
 */
export function shouldEmitOptimisticPlay(
  nativeState: string,
  firstFrameEmitted: boolean,
  needsRebuild: boolean,
  hasPlayer: boolean,
  livePausedLong: boolean,
  pausedCompletedMidway: boolean,
  isAudioOnly: boolean = false
): boolean {
  if (!hasPlayer || needsRebuild || livePausedLong || pausedCompletedMidway) {
    return false;
  }
  if (!firstFrameEmitted && !isAudioOnly) {
    return false;
  }
  return nativeState === 'paused' ||
    nativeState === 'prepared' ||
    nativeState === 'completed' ||
    nativeState === 'playing';
}

/**
 * 首帧 startRenderFrame 已真正上屏时，若非用户主动暂停且处于自动起播/用户待播窗口而原生 stateChange('playing') 尚未到达，
 * 立即补发 'playing'，杜绝「画面已正常播放但中央播放圆钮与底栏图标仍滞留 500ms 才切为暂停态」的割裂卡顿。
 */
export function shouldSyncPlayingOnFirstFrame(
  userPausedIntent: boolean,
  autoPlayNextPrepare: boolean,
  pendingIntent: PendingPlayPauseIntent,
  currentState: string
): boolean {
  if (userPausedIntent || currentState === 'playing') {
    return false;
  }
  return autoPlayNextPrepare || pendingIntent === 'play';
}

/**
 * 权威 UI 播放态判定（综合原生状态、用户暂停意图与在途异步 play/pause 过渡窗）：
 * - 用户已主动暂停一律返回 false；
 * - 有效过渡窗内优先返回最新用户意图（'pause' -> false / 'play' -> true）；
 * - 稳态回退原生状态 `nativeState === 'playing'`。
 */
export function resolveEffectiveUiPlaying(
  nativeState: string,
  userPausedIntent: boolean,
  pendingIntent: PendingPlayPauseIntent,
  intentAgeMs: number
): boolean {
  if (userPausedIntent) {
    return false;
  }
  const withinWindow: boolean = intentAgeMs >= 0 && intentAgeMs < PLAY_PAUSE_INTENT_TIMEOUT_MS;
  if (withinWindow && pendingIntent === 'pause') {
    return false;
  }
  if (withinWindow && pendingIntent === 'play') {
    return true;
  }
  return nativeState === 'playing';
}

/**
 * 连点切换判定（供 togglePlayPause 在异步 IPC 未落定窗口内以最新用户意图取反，防止 50ms 内连点两次重复发同向指令）。
 */
export function resolveEffectiveToggleAction(
  nativeState: string,
  pendingIntent: PendingPlayPauseIntent,
  intentAgeMs: number
): 'pause' | 'play' {
  return resolveEffectiveUiPlaying(nativeState, false, pendingIntent, intentAgeMs) ? 'pause' : 'play';
}

/**
 * 原生 stateChange 到达后的统一双向竞态仲裁：
 * 1. 终态/重建态/prepared 一律放行并清掉 pendingIntent（绝不掩盖报错/播完/停止，绝不截断 prepared 的 seek/倍速/音量初始化）；
 * 2. 若用户已点击暂停（userPausedIntent）却迟到一帧 'playing'，拦截 UI 闪回并立即补发 av.pause()（配合 1.2s 校验兜底）；
 * 3. 若用户刚点击播放（pendingIntent === 'play'）却收到此前未落定 av.pause() 的滞后 'paused'（正常/用户原因、前台无中断且在窗口内），
 *    拦截 UI 闪烁并补发 av.play()（受 MAX_PENDING_PLAY_REISSUE 上限兜底，防死循环）。
 */
export function reconcilePlayPauseStateChange(input: PlayPauseReconcileInput): PlayPauseReconcileAction {
  if (isTerminalOrLifecycleState(input.incomingState)) {
    return 'emit_clear';
  }
  if (input.incomingState === 'playing') {
    if (input.userPausedIntent) {
      return 'suppress_and_reissue_pause';
    }
    return 'emit_clear';
  }
  if (input.incomingState === 'paused') {
    const withinWindow: boolean = input.intentAgeMs >= 0 && input.intentAgeMs < PLAY_PAUSE_INTENT_TIMEOUT_MS;
    if (input.pendingIntent === 'play' &&
      withinWindow &&
      !input.userPausedIntent &&
      !input.appInBackground &&
      !input.pausedByAudioInterrupt &&
      input.bgInterruptedByAudioFocus !== true &&
      !input.pausedForBgDisabled &&
      input.isUserOrNormalReason &&
      input.reissuePlayCount < MAX_PENDING_PLAY_REISSUE) {
      return 'suppress_and_reissue_play';
    }
    return 'emit_clear';
  }
  return 'emit_clear';
}

/**
 * 热路径进度读取：350ms 内有新鲜 timeUpdate 缓存时直接返回，免去点击暂停/播放瞬间对 media_service 发起同步 av.currentTime Binder IPC。
 */
export function resolveFastPositionMs(
  lastKnownPosMs: number,
  lastPosWallTs: number,
  nowTs: number,
  readNativePos: () => number
): number {
  const age: number = nowTs - lastPosWallTs;
  if (lastKnownPosMs > 0 && lastPosWallTs > 0 && age >= 0 && age <= FRESH_POS_CACHE_MAX_AGE_MS) {
    return Math.floor(lastKnownPosMs);
  }
  const live: number = readNativePos();
  return Number.isFinite(live) && live > 0 ? Math.floor(live) : Math.max(0, Math.floor(lastKnownPosMs));
}
