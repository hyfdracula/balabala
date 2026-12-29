/**
 * 播放控件起播自动显隐与待手动起播策略纯逻辑模块（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 统一收口点播 / 番剧 / 离线缓存 / 直播间 / 应用内悬浮小窗在「首次进页、路由复用、页内切集/连播、
 *   播完循环/连播、网络拦截/报错/未自动起播兜底」等全部节点上的控制栏初始显隐与单击画面起播决策；
 * - 默认开启（`showControlsOnAutoPlay = true`），完整保留原有交互习惯；
 * - 关闭后（`showControlsOnAutoPlay = false`），满足自动播放条件时直接以纯净无遮挡画面起播，
 *   不强制弹出控制栏数秒，用户单点画面可随时呼出；若未自动播放、触发省流/流量确认拦截或发生播放报错，
 *   仍自动展示控制栏确保返回键与重试入口立即可用。
 */

export const PLAYER_SHOW_CONTROLS_ON_AUTO_PLAY_DEFAULT: boolean = true;

/** 长按倍速播放时自动隐藏顶底播放控制条默认开关（开启后长按起速即刻收起控条避免常驻遮挡画面，关闭可恢复原行为）。 */
export const PLAYER_LONG_PRESS_HIDE_CONTROLS_DEFAULT: boolean = true;

export function normalizeShowControlsOnAutoPlay(raw: boolean | undefined | null): boolean {
  if (typeof raw === 'boolean') {
    return raw;
  }
  return PLAYER_SHOW_CONTROLS_ON_AUTO_PLAY_DEFAULT;
}

export function normalizeLongPressHideControls(raw: boolean | undefined | null): boolean {
  if (typeof raw === 'boolean') {
    return raw;
  }
  return PLAYER_LONG_PRESS_HIDE_CONTROLS_DEFAULT;
}

export interface LongPressBoostControlsStartInput {
  longPressHideControls: boolean | undefined | null;
  controlsVisible: boolean;
  screenLocked: boolean;
  videoCollapsed: boolean;
  hasBlockingStageOverlay: boolean;
}

export interface LongPressBoostControlsStartOutcome {
  shouldHideControls: boolean;
  shouldClearPendingReveal: boolean;
}

/**
 * 决策触屏长按或键盘右方向键长按进入倍速播放瞬间对播放控制栏的显隐动作：
 * - 开关开启（默认）且非锁屏、非收起态、无阻塞型舞台浮层/面板时：
 *   - 清理待触发的全屏控制栏延时弹出定时器（`shouldClearPendingReveal = true`），杜绝旋转进全屏后 300ms 竞态反手弹出控制条；
 *   - 若控制条当前可见则立即收起（`shouldHideControls = true`），并让顶部倍速浮层自然上移至顶边安全区、恢复弹幕不透明度且仅保留极细底边进度线；
 * - 开关关闭时完整保留既有行为，不强制隐藏控制条。
 */
export function resolveControlsVisibilityOnLongPressBoostStart(
  input: LongPressBoostControlsStartInput
): LongPressBoostControlsStartOutcome {
  if (!normalizeLongPressHideControls(input.longPressHideControls)) {
    return {
      shouldHideControls: false,
      shouldClearPendingReveal: false
    };
  }
  if (input.screenLocked || input.videoCollapsed || input.hasBlockingStageOverlay) {
    return {
      shouldHideControls: false,
      shouldClearPendingReveal: false
    };
  }
  return {
    shouldHideControls: input.controlsVisible,
    shouldClearPendingReveal: true
  };
}

/**
 * 判定自动隐藏定时器（`scheduleAutoHideControls` / `ensureAutoHideArmedIfNeeded`）是否应因长按倍速而暂缓收起控制栏：
 * - 开启「长按倍速时自动隐藏控制栏」时恒返回 `false`，根治长按期间定时器被 `longPressBoosting` 永久挂起导致控制条常驻遮挡画面；
 * - 关闭该开关时返回 `longPressBoosting`，完整保留旧版长按期间维持当前控制栏不中途自动消失的行为。
 */
export function shouldDeferAutoHideForLongPress(
  longPressBoosting: boolean,
  longPressHideControls: boolean | undefined | null
): boolean {
  if (!longPressBoosting) {
    return false;
  }
  return !normalizeLongPressHideControls(longPressHideControls);
}

/**
 * 判定全屏切屏后的延时弹出控制栏回调（`fs.controlsReveal`）是否应因正在长按倍速而被抑制。
 */
export function shouldSuppressControlsRevealDuringLongPress(
  longPressBoosting: boolean,
  longPressHideControls: boolean | undefined | null
): boolean {
  return longPressBoosting && normalizeLongPressHideControls(longPressHideControls);
}

export function formatShowControlsOnAutoPlayStatusLabel(enabled: boolean): string {
  return enabled ? '显示（默认）' : '已关闭';
}

export interface SessionCellularProbeGateInput {
  adoptedLive: boolean;
  forceAutoPlay: boolean;
  suppressAutoPlay?: boolean;
  autoPlayOnEnter: boolean;
  autoPlayWifiOnly: boolean;
  isOffline: boolean;
  isBangumi: boolean;
  isLive: boolean;
  bypassNetworkHold: boolean;
  dataSaverReadMode: boolean;
  cellularWarn: boolean;
}

export interface PlayerSessionAutoPlayPredictInput {
  adoptedLive: boolean;
  adoptedIsPlaying: boolean;
  forceAutoPlay: boolean;
  suppressAutoPlay?: boolean;
  autoPlayOnEnter: boolean;
  autoPlayWifiOnly: boolean;
  isCellular: boolean;
  isOffline: boolean;
  isBangumi: boolean;
  isLive: boolean;
  bypassNetworkHold: boolean;
  dataSaverReadMode: boolean;
  cellularWarn: boolean;
}

export interface PlayerSessionAutoPlayPrediction {
  willAutoPlay: boolean;
  willHitNetworkHold: boolean;
}

export interface StageTapManualStartInput {
  awaitingManualStart: boolean;
  screenLocked: boolean;
  isUiPlaying: boolean;
  playError: string;
  dataSaverHold?: boolean;
  cellularConfirmHold?: boolean;
  videoCollapsed?: boolean;
  autoNextOverlayVisible?: boolean;
}

export type ManualPlayDispatchAction =
  | 'adopt_playing'
  | 'promote_inflight_load'
  | 'reload_with_force_autoplay';

export interface SessionControlsVisibilityInput {
  showControlsOnAutoPlay: boolean | undefined | null;
  willAutoPlay: boolean;
  hasNetworkHold?: boolean;
  hasPlayError?: boolean;
}

export interface CompletedControlsOutcomeInput {
  showControlsOnAutoPlay: boolean | undefined | null;
  willLoopSingle: boolean;
  willAutoAdvance: boolean;
  sleepStopTriggered: boolean;
}

/**
 * 判定新会话启动预测时是否真有必要在主线程调用同步 `NetUtil.isCellular()`：
 * - 默认配置下（未开省流阅读/流量提醒且未开「仅 Wi-Fi 自动播放」），以及小窗接管、直播或离线缓存会话直接跳过同步 Binder IPC，
 *   杜绝进页主线程冗余同步网络查询引发偶发冻屏。
 */
export function shouldProbeCellularForSessionAutoPlay(
  input: SessionCellularProbeGateInput
): boolean {
  if (input.adoptedLive || input.isLive || input.isOffline) {
    return false;
  }
  const needHoldProbe: boolean = !input.isBangumi &&
    !input.bypassNetworkHold &&
    (input.dataSaverReadMode || input.cellularWarn);
  const needWifiAutoPlayProbe: boolean = !input.forceAutoPlay &&
    input.suppressAutoPlay !== true &&
    input.autoPlayOnEnter &&
    input.autoPlayWifiOnly;
  return needHoldProbe || needWifiAutoPlayProbe;
}

/**
 * 预测新会话启动时是否会自动起播或命中蜂窝网络拦截，供进入首帧同步决定初始 `controlsVisible`（零首帧闪现）。
 */
export function predictPlayerSessionAutoPlay(
  input: PlayerSessionAutoPlayPredictInput
): PlayerSessionAutoPlayPrediction {
  if (input.adoptedLive) {
    return {
      willAutoPlay: input.adoptedIsPlaying,
      willHitNetworkHold: false
    };
  }
  const willHitHold: boolean = !input.isLive &&
    !input.isBangumi &&
    !input.isOffline &&
    input.isCellular &&
    !input.bypassNetworkHold &&
    (input.dataSaverReadMode || input.cellularWarn);
  if (willHitHold) {
    return {
      willAutoPlay: false,
      willHitNetworkHold: true
    };
  }
  if (input.suppressAutoPlay === true) {
    return {
      willAutoPlay: false,
      willHitNetworkHold: false
    };
  }
  if (input.isLive || input.isOffline) {
    return {
      willAutoPlay: input.forceAutoPlay || input.autoPlayOnEnter,
      willHitNetworkHold: false
    };
  }
  const autoPlayAllowed: boolean = input.forceAutoPlay ||
    (input.autoPlayOnEnter && (!input.autoPlayWifiOnly || !input.isCellular));
  return {
    willAutoPlay: autoPlayAllowed,
    willHitNetworkHold: false
  };
}

/**
 * 统一决策会话启动瞬间控制栏是否应自动弹出：
 * - 开关开启（默认）：始终展示控制栏并在起播后按定时自动隐藏；
 * - 开关关闭：仅在预计自动起播且无报错、无网络拦截时保持隐藏；
 *   若未自动播放（如关闭自动播放、仅 Wi-Fi 自动播放于蜂窝网、小窗暂停还原）、命中省流/流量拦截或报错，则自动展示控制栏。
 */
export function resolveControlsVisibleOnSessionStart(
  input: SessionControlsVisibilityInput
): boolean {
  if (normalizeShowControlsOnAutoPlay(input.showControlsOnAutoPlay)) {
    return true;
  }
  if (input.hasPlayError === true || input.hasNetworkHold === true || !input.willAutoPlay) {
    return true;
  }
  return false;
}

/**
 * 统一决策播放结束（`onCompleted`）时控制栏是否应弹出：
 * - 真正停播（定时关闭生效，或既不单集循环也不自动连播下一集/下一视频）：始终展示控制栏以便重播或返回；
 * - 紧接着单集循环或自动连播下一条：跟随 `showControlsOnAutoPlay` 开关，关闭时不强行闪出控制栏。
 */
export function resolveControlsVisibleOnPlaybackCompleted(
  input: CompletedControlsOutcomeInput
): boolean {
  if (input.sleepStopTriggered || (!input.willLoopSingle && !input.willAutoAdvance)) {
    return true;
  }
  return normalizeShowControlsOnAutoPlay(input.showControlsOnAutoPlay);
}

/**
 * 异步拉流/起播期间发生阻塞或异常（报错、省流/流量确认拦截、最终判定不自动起播）时，是否应兜底呼出控制栏。
 */
export function shouldRevealControlsOnSessionBlocked(
  playError: string,
  dataSaverHold: boolean,
  cellularConfirmHold: boolean,
  allowAutoPlay: boolean
): boolean {
  return playError !== '' || dataSaverHold || cellularConfirmHold || !allowAutoPlay;
}

/**
 * 预测新会话启动时是否进入「未自动起播、停留封面等待点击画面任意处手动起播」状态：
 * - 从悬浮小窗/竖屏连刷接管现存播放器（`adoptedLive === true`）或命中省流/蜂窝流量拦截卡时不启用；
 * - 其余未自动起播场景（关闭「进入视频页自动播放」、蜂窝网触发「仅 Wi-Fi 自动播放」、或显式抑制自动起播）均启用。
 */
export function shouldAwaitManualStartOnSessionStart(
  pred: PlayerSessionAutoPlayPrediction,
  adoptedLive: boolean
): boolean {
  if (adoptedLive || pred.willHitNetworkHold) {
    return false;
  }
  return !pred.willAutoPlay;
}

/**
 * 异步拉流/解析完成、得出最终 `allowAutoPlay` 后收敛是否维持待手动起播态：
 * 仅当最终不自动起播、且无省流/流量确认卡与播放报错时保持 `true`。
 */
export function shouldAwaitManualStartOnResolvedLoad(
  allowAutoPlay: boolean,
  dataSaverHold: boolean,
  cellularConfirmHold: boolean,
  playError: string
): boolean {
  return !allowAutoPlay && !dataSaverHold && !cellularConfirmHold && playError === '';
}

/**
 * 判定用户单击播放画面任意非控件区域时，是否应直接开始播放（参考 PiliPlus 方案）：
 * - 仅在当前会话尚未开始播放且处于「待手动起播」态（`awaitingManualStart === true`）时接管单击起播；
 * - 锁屏、已开始播放/待首帧起播中、收起为紧凑顶栏、播完连播倒计时、省流/流量确认卡或播放报错态均不误触；
 * - 一旦本会话开始播放，调用方清零 `awaitingManualStart`，后续暂停态单击保持原有显隐控制栏行为。
 */
export function shouldSingleTapStageStartPlayback(input: StageTapManualStartInput): boolean {
  if (!input.awaitingManualStart) {
    return false;
  }
  if (input.screenLocked || input.isUiPlaying) {
    return false;
  }
  if (input.playError !== '') {
    return false;
  }
  if (input.dataSaverHold === true || input.cellularConfirmHold === true) {
    return false;
  }
  if (input.videoCollapsed === true || input.autoNextOverlayVisible === true) {
    return false;
  }
  return true;
}

/**
 * 决策用户手动触发起播（点击画面/中央圆钮/底栏播放键）时的底层调度分支：
 * - 若本会话初始拉流/prepare 仍在途（`sessionLoadInFlight === true`），直接晋升在途任务为自动起播，
 *   避免中断已有网络请求导致重复拉流或竞态丢播；
 * - 否则优先采用原生 `play()` 结果；仅当底层无源/失效返回 `false` 时以 `forceAutoPlay = true` 重载起播。
 */
export function resolveManualPlayDispatchAction(
  sessionLoadInFlight: boolean,
  nativePlayAccepted: boolean
): ManualPlayDispatchAction {
  if (sessionLoadInFlight) {
    return 'promote_inflight_load';
  }
  return nativePlayAccepted ? 'adopt_playing' : 'reload_with_force_autoplay';
}
