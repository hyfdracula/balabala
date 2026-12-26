/**
 * 播放控件起播自动显隐策略纯逻辑模块（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 统一收口点播 / 番剧 / 离线缓存 / 直播间 / 应用内悬浮小窗在「首次进页、路由复用、页内切集/连播、
 *   播完循环/连播、网络拦截/报错/未自动起播兜底」等全部节点上的控制栏初始显隐决策；
 * - 默认开启（`showControlsOnAutoPlay = true`），完整保留原有交互习惯；
 * - 关闭后（`showControlsOnAutoPlay = false`），满足自动播放条件时直接以纯净无遮挡画面起播，
 *   不强制弹出控制栏数秒，用户单点画面可随时呼出；若未自动播放、触发省流/流量确认拦截或发生播放报错，
 *   仍自动展示控制栏确保返回键与重试入口立即可用。
 */

export const PLAYER_SHOW_CONTROLS_ON_AUTO_PLAY_DEFAULT: boolean = true;

export function normalizeShowControlsOnAutoPlay(raw: boolean | undefined | null): boolean {
  if (typeof raw === 'boolean') {
    return raw;
  }
  return PLAYER_SHOW_CONTROLS_ON_AUTO_PLAY_DEFAULT;
}

export function formatShowControlsOnAutoPlayStatusLabel(enabled: boolean): string {
  return enabled ? '显示（默认）' : '已关闭';
}

export interface PlayerSessionAutoPlayPredictInput {
  adoptedLive: boolean;
  adoptedIsPlaying: boolean;
  forceAutoPlay: boolean;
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
