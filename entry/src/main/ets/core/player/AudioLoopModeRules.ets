/**
 * 独立「听」音频引擎播放模式（列表循环 / 顺序播放 / 播完暂停 / 单曲循环 / 随机播放）纯逻辑规则模块
 * （零 HarmonyOS SDK 依赖，可直接由 Node 回归单测覆盖）：
 * - 统一归一化与持久化合法性校验，防止冷启动或历史快照异常值把新模式误降级；
 * - 统一收口自然播完决策（含睡眠定时「播完本曲」优先级）、曲末 15 秒预热拦截、手动上下首边界与长按防误触；
 * - 严格保留既有默认模式（list）与单击前 3 步轮切习惯（list -> single -> random -> order -> pause），不破坏老用户操作预期。
 */

export type AudioLoopMode = 'list' | 'single' | 'random' | 'order' | 'pause';

export const AUDIO_LOOP_MODE_LIST: AudioLoopMode = 'list';
export const AUDIO_LOOP_MODE_SINGLE: AudioLoopMode = 'single';
export const AUDIO_LOOP_MODE_RANDOM: AudioLoopMode = 'random';
export const AUDIO_LOOP_MODE_ORDER: AudioLoopMode = 'order';
export const AUDIO_LOOP_MODE_PAUSE: AudioLoopMode = 'pause';

/** 单击播控条循环按钮的 5 态轮切顺序：保留既有 list -> single -> random 习惯，顺延接入顺序播放与播完暂停 */
export const AUDIO_LOOP_MODE_CYCLE_ORDER: AudioLoopMode[] = [
  AUDIO_LOOP_MODE_LIST,
  AUDIO_LOOP_MODE_SINGLE,
  AUDIO_LOOP_MODE_RANDOM,
  AUDIO_LOOP_MODE_ORDER,
  AUDIO_LOOP_MODE_PAUSE
];

export const AUDIO_LOOP_LONG_PRESS_MS: number = 380;
export const AUDIO_LOOP_LONG_PRESS_TAP_COOLDOWN_MS: number = 450;

export interface AudioLoopModeOption {
  id: AudioLoopMode;
  label: string;
  shortLabel: string;
  desc: string;
  toastText: string;
  symbolName: string;
}

/** 播放模式选择半模态弹窗的完整列表（按日常收听语义排列，支持一键直达任意模式） */
export const AUDIO_LOOP_MODE_OPTIONS: AudioLoopModeOption[] = [
  {
    id: AUDIO_LOOP_MODE_LIST,
    label: '列表循环',
    shortLabel: '循环',
    desc: '按列表顺序循环播放，播完最后一首后回到第一首继续播放',
    toastText: '列表循环',
    symbolName: 'repeat'
  },
  {
    id: AUDIO_LOOP_MODE_ORDER,
    label: '顺序播放',
    shortLabel: '顺序',
    desc: '按列表顺序播放，听完列表最后一首后自动暂停',
    toastText: '顺序播放（播完列表后暂停）',
    symbolName: 'order_play'
  },
  {
    id: AUDIO_LOOP_MODE_PAUSE,
    label: '播完暂停',
    shortLabel: '播完停',
    desc: '听完当前内容后自动暂停播放，不自动切换下一首',
    toastText: '播完暂停（听完当前后暂停）',
    symbolName: 'pause_circle'
  },
  {
    id: AUDIO_LOOP_MODE_SINGLE,
    label: '单曲循环',
    shortLabel: '单曲',
    desc: '重复循环播放当前内容',
    toastText: '单曲循环',
    symbolName: 'repeat_1'
  },
  {
    id: AUDIO_LOOP_MODE_RANDOM,
    label: '随机播放',
    shortLabel: '随机',
    desc: '在当前队列中随机切换播放下一首',
    toastText: '随机播放',
    symbolName: 'shuffle'
  }
];

export type AudioAutoCompleteAction =
  | 'stop_sleep'
  | 'replay_single'
  | 'play_next'
  | 'stop_pause_mode'
  | 'stop_order_end'
  | 'stop_list_end';

export interface AudioAutoCompleteDecision {
  action: AudioAutoCompleteAction;
  nextIndex: number;
  foregroundToast: string;
}

/** 归一化播放模式，任何未知或空值安全回退为默认「列表循环」 */
export function normalizeAudioLoopMode(raw: string | undefined | null): AudioLoopMode {
  if (
    raw === AUDIO_LOOP_MODE_SINGLE ||
    raw === AUDIO_LOOP_MODE_RANDOM ||
    raw === AUDIO_LOOP_MODE_ORDER ||
    raw === AUDIO_LOOP_MODE_PAUSE ||
    raw === AUDIO_LOOP_MODE_LIST
  ) {
    return raw;
  }
  return AUDIO_LOOP_MODE_LIST;
}

/** 按轮切顺序推进至下一个播放模式 */
export function cycleAudioLoopMode(current: string | undefined | null): AudioLoopMode {
  const norm: AudioLoopMode = normalizeAudioLoopMode(current);
  const idx: number = AUDIO_LOOP_MODE_CYCLE_ORDER.indexOf(norm);
  if (idx < 0) {
    return AUDIO_LOOP_MODE_LIST;
  }
  return AUDIO_LOOP_MODE_CYCLE_ORDER[(idx + 1) % AUDIO_LOOP_MODE_CYCLE_ORDER.length];
}

export function audioLoopModeOption(mode: string | undefined | null): AudioLoopModeOption {
  const norm: AudioLoopMode = normalizeAudioLoopMode(mode);
  for (let i = 0; i < AUDIO_LOOP_MODE_OPTIONS.length; i++) {
    if (AUDIO_LOOP_MODE_OPTIONS[i].id === norm) {
      return AUDIO_LOOP_MODE_OPTIONS[i];
    }
  }
  return AUDIO_LOOP_MODE_OPTIONS[0];
}

export function audioLoopModeLabel(mode: string | undefined | null): string {
  return audioLoopModeOption(mode).label;
}

export function audioLoopModeShortLabel(mode: string | undefined | null): string {
  return audioLoopModeOption(mode).shortLabel;
}

export function audioLoopModeToast(mode: string | undefined | null): string {
  return audioLoopModeOption(mode).toastText;
}

export function audioLoopModeA11yText(mode: string | undefined | null): string {
  return '播放模式：' + audioLoopModeLabel(mode) + '，轻点切换，长按选择全部模式';
}

/** 非默认模式（单曲 / 随机 / 顺序 / 播完暂停）高亮强调，便于一眼区分当前处于哪种特殊播控策略 */
export function isAudioLoopModeHighlighted(mode: string | undefined | null): boolean {
  return normalizeAudioLoopMode(mode) !== AUDIO_LOOP_MODE_LIST;
}

/** 仅单曲循环启用底层 AVPlayer 原生单曲 loop，其余模式（含播完暂停 / 顺序播放）须由 onCompleted 精确仲裁 */
export function shouldEnableNativeSingleLoop(mode: string | undefined | null): boolean {
  return normalizeAudioLoopMode(mode) === AUDIO_LOOP_MODE_SINGLE;
}

function clampRandomUnit(rawUnit: number | undefined): number {
  const u: number = rawUnit !== undefined && Number.isFinite(rawUnit) ? rawUnit : Math.random();
  if (u <= 0) {
    return 0;
  }
  if (u >= 1) {
    return 0.999999999;
  }
  return u;
}

/**
 * 计算下一首索引：
 * - 自然播完（fromAutoComplete=true）：
 *   - pause：始终返回 -1（听完当前即暂停）；
 *   - order：顺序推进至 cur+1，播完列表最后一项（cur >= n-1）返回 -1（听完列表末尾即暂停）；
 *   - list：多曲队列循环回绕 0；单曲队列保持既有不自动死循环语义返回 -1；
 *   - single：返回当前曲目索引；
 *   - random：多曲随机切至非当前曲目，单曲回 0。
 * - 手动点击下一首（fromAutoComplete=false）：
 *   - order / pause：按顺序前进一首，已在末尾返回 -1（提示「已到听单末尾」）；
 *   - list / single：多曲回绕至 0，单曲返回 0；
 *   - random：多曲随机切至非当前曲目，单曲返回 0。
 */
export function resolveAudioNextIndex(
  queueLength: number,
  currentIdx: number,
  mode: string | undefined | null,
  fromAutoComplete: boolean,
  randomUnit?: number
): number {
  const n: number = Number.isFinite(queueLength) ? Math.floor(queueLength) : 0;
  if (n <= 0) {
    return -1;
  }
  const m: AudioLoopMode = normalizeAudioLoopMode(mode);
  const cur: number = (Number.isFinite(currentIdx) && currentIdx >= 0 && currentIdx < n)
    ? Math.floor(currentIdx)
    : 0;

  if (fromAutoComplete) {
    if (m === AUDIO_LOOP_MODE_PAUSE) {
      return -1;
    }
    if (m === AUDIO_LOOP_MODE_SINGLE) {
      return cur;
    }
    if (m === AUDIO_LOOP_MODE_ORDER) {
      const nextOrd: number = cur + 1;
      return nextOrd < n ? nextOrd : -1;
    }
    if (m === AUDIO_LOOP_MODE_LIST) {
      if (n === 1) {
        return -1;
      }
      return (cur + 1) % n;
    }
    // random
    if (n === 1) {
      return 0;
    }
    let pickAuto: number = Math.floor(clampRandomUnit(randomUnit) * n);
    if (pickAuto === cur) {
      pickAuto = (cur + 1) % n;
    }
    return pickAuto;
  }

  // 手动切换下一首
  if (m === AUDIO_LOOP_MODE_ORDER || m === AUDIO_LOOP_MODE_PAUSE) {
    const nextLinear: number = cur + 1;
    return nextLinear < n ? nextLinear : -1;
  }
  if (n === 1) {
    return 0;
  }
  if (m === AUDIO_LOOP_MODE_RANDOM) {
    let pickManual: number = Math.floor(clampRandomUnit(randomUnit) * n);
    if (pickManual === cur) {
      pickManual = (cur + 1) % n;
    }
    return pickManual;
  }
  return (cur + 1) % n;
}

/**
 * 计算手动点击上一首的索引：
 * - order / pause：按线性顺序回退一首，已在首曲（cur <= 0）返回 -1；
 * - list / single：循环回绕至队尾；
 * - random：多曲随机切至非当前曲目。
 */
export function resolveAudioPrevIndex(
  queueLength: number,
  currentIdx: number,
  mode: string | undefined | null,
  randomUnit?: number
): number {
  const n: number = Number.isFinite(queueLength) ? Math.floor(queueLength) : 0;
  if (n <= 0) {
    return -1;
  }
  const m: AudioLoopMode = normalizeAudioLoopMode(mode);
  const cur: number = (Number.isFinite(currentIdx) && currentIdx >= 0 && currentIdx < n)
    ? Math.floor(currentIdx)
    : 0;

  if (m === AUDIO_LOOP_MODE_ORDER || m === AUDIO_LOOP_MODE_PAUSE) {
    return cur > 0 ? (cur - 1) : -1;
  }
  if (n === 1) {
    return 0;
  }
  if (m === AUDIO_LOOP_MODE_RANDOM) {
    let pickPrev: number = Math.floor(clampRandomUnit(randomUnit) * n);
    if (pickPrev === cur) {
      pickPrev = (cur - 1 + n) % n;
    }
    return pickPrev;
  }
  return (cur - 1 + n) % n;
}

/**
 * 判定曲末最后 15 秒是否需要预热下一首流地址：
 * - 直播、单曲循环、播完暂停一律不预热，避免无效拉流与额外流量消耗；
 * - 顺序播放仅在尚未到达队列最后一首时预热下一首，播到末尾不预热首曲。
 */
export function shouldPrewarmNextAudioTrack(
  mode: string | undefined | null,
  isLive: boolean,
  queueLength: number,
  currentIdx: number,
  durationMs: number,
  posMs: number
): boolean {
  if (isLive || !Number.isFinite(durationMs) || !Number.isFinite(posMs)) {
    return false;
  }
  if (queueLength <= 1 || durationMs <= 25000 || (durationMs - posMs) > 15000) {
    return false;
  }
  const m: AudioLoopMode = normalizeAudioLoopMode(mode);
  if (m === AUDIO_LOOP_MODE_SINGLE || m === AUDIO_LOOP_MODE_PAUSE) {
    return false;
  }
  if (m === AUDIO_LOOP_MODE_ORDER) {
    return currentIdx >= 0 && currentIdx + 1 < queueLength;
  }
  return true;
}

/**
 * 自然播完时的统一状态机仲裁（优先级：睡眠定时播完本曲 > 单曲循环 > 播完暂停 > 顺序播放/列表循环/随机播放）。
 */
export function resolveAudioAutoCompleteDecision(
  sleepAfterCurrentConsumed: boolean,
  queueLength: number,
  currentIdx: number,
  mode: string | undefined | null,
  randomUnit?: number
): AudioAutoCompleteDecision {
  if (sleepAfterCurrentConsumed) {
    return {
      action: 'stop_sleep',
      nextIndex: -1,
      foregroundToast: ''
    };
  }
  const n: number = Number.isFinite(queueLength) ? Math.floor(queueLength) : 0;
  const m: AudioLoopMode = normalizeAudioLoopMode(mode);
  if (m === AUDIO_LOOP_MODE_SINGLE && n > 0) {
    const cur: number = (Number.isFinite(currentIdx) && currentIdx >= 0 && currentIdx < n)
      ? Math.floor(currentIdx)
      : 0;
    return {
      action: 'replay_single',
      nextIndex: cur,
      foregroundToast: ''
    };
  }
  if (m === AUDIO_LOOP_MODE_PAUSE) {
    return {
      action: 'stop_pause_mode',
      nextIndex: -1,
      foregroundToast: '当前内容已播完，已自动暂停'
    };
  }
  const nextIdx: number = resolveAudioNextIndex(n, currentIdx, m, true, randomUnit);
  if (nextIdx >= 0) {
    return {
      action: 'play_next',
      nextIndex: nextIdx,
      foregroundToast: ''
    };
  }
  if (m === AUDIO_LOOP_MODE_ORDER) {
    return {
      action: 'stop_order_end',
      nextIndex: -1,
      foregroundToast: '列表已播完，已自动暂停'
    };
  }
  return {
    action: 'stop_list_end',
    nextIndex: -1,
    foregroundToast: ''
  };
}

/** 拦截长按弹出模式选择面板后松手触发的尾部 onClick 穿透（兼容 API 26 LongPressGesture 生命周期） */
export function shouldSuppressAudioLoopTapAfterLongPress(
  longPressActive: boolean,
  lastLongPressTs: number,
  nowMs: number
): boolean {
  if (longPressActive) {
    return true;
  }
  if (lastLongPressTs <= 0) {
    return false;
  }
  const elapsed: number = nowMs - lastLongPressTs;
  return elapsed >= 0 && elapsed < AUDIO_LOOP_LONG_PRESS_TAP_COOLDOWN_MS;
}
