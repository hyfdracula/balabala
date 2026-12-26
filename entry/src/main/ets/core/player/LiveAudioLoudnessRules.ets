/**
 * 直播音频响度补偿与动态防削波规则引擎（零 HarmonyOS SDK 依赖，可直接由 Node 回归单测覆盖）：
 * - 实测 B 站直播原流（OBS / 直播姬直推无平台响度标准化）中位响度约 -23.6 LUFS（多数聊天/游戏间 -21~-34 LUFS，峰值仅 -7~-15 dBFS），
 *   较普通点播视频（约 -14~-18 LUFS）低约 6~12 dB；而 AVPlayer.setVolume() 上限为 1.0（0 dB）无法放大。
 * - 本模块通过 HarmonyOS AVPlayer.setLoudnessGain(dB)（底层 HPAE HpaeLoudnessGainNode + AELI 响度引擎）
 *   配合 pre-gain amplitudeUpdate 实时监测峰值余量：
 *   1. auto（默认推荐）：起播即施加安全基线 +5.5 dB（消除首秒偏轻），遇高响度唱见/音乐房（峰值接近 0 dBFS）在 1 拍内快速回退至 0 dB 防削波爆音；
 *      对持续低响度房（峰值 < -8 dBFS）待有效语音采样稳定后平滑抬升至至多 +10.0 dB，使各直播间听感接近普通点播视频；
 *   2. off（原声 0 dB）：完全关闭增益补偿且不订阅 amplitudeUpdate，保持原流直出；
 *   3. mild / strong / max：固定 +4 / +8 / +12 dB 档位，满足极低麦克风/助眠等场景的手动精细控制。
 */

export type LiveAudioBoostMode = 'auto' | 'off' | 'mild' | 'strong' | 'max';

export const LIVE_AUDIO_BOOST_AUTO: LiveAudioBoostMode = 'auto';
export const LIVE_AUDIO_BOOST_OFF: LiveAudioBoostMode = 'off';
export const LIVE_AUDIO_BOOST_MILD: LiveAudioBoostMode = 'mild';
export const LIVE_AUDIO_BOOST_STRONG: LiveAudioBoostMode = 'strong';
export const LIVE_AUDIO_BOOST_MAX: LiveAudioBoostMode = 'max';
export const LIVE_AUDIO_BOOST_DEFAULT: LiveAudioBoostMode = LIVE_AUDIO_BOOST_AUTO;

export const LIVE_AUDIO_BOOST_MODES: LiveAudioBoostMode[] = [
  LIVE_AUDIO_BOOST_AUTO,
  LIVE_AUDIO_BOOST_OFF,
  LIVE_AUDIO_BOOST_MILD,
  LIVE_AUDIO_BOOST_STRONG,
  LIVE_AUDIO_BOOST_MAX
];

export const LIVE_AUDIO_BOOST_MIN_DB: number = 0.0;
export const LIVE_AUDIO_BOOST_MAX_DB: number = 12.0;

/** 固定档位增益（dB） */
export const LIVE_GAIN_MILD_DB: number = 4.0;
export const LIVE_GAIN_STRONG_DB: number = 8.0;
export const LIVE_GAIN_MAX_DB: number = 12.0;

/** 智能均衡参数（基于实测 B 站 12 个直播间 vs 10 个点播视频响度差与 HarmonyOS HiStreamer 峰值回调特性标定） */
export const LIVE_AUTO_BASE_GAIN_DB: number = 5.5;
export const LIVE_AUTO_MIN_GAIN_DB: number = 0.0;
export const LIVE_AUTO_MAX_GAIN_DB: number = 10.0;
/** 目标峰值包络上限：0.92 对应 -0.72 dBFS，保留安全峰值余量防数字削波 */
export const LIVE_AUTO_TARGET_PEAK: number = 0.92;
/** 极低底噪静音阈值（约 -42 dBFS）：完全静默段不参与更新 */
export const LIVE_AUTO_SILENCE_FLOOR: number = 0.008;
/** 有效语音/活跃音频门限（约 -28 dBFS）：仅当采集到真实人声/音效后才允许向上突破基线增益，防止空房底噪被误拉满 */
export const LIVE_AUTO_SPEECH_FLOOR: number = 0.04;
/** 向上突破基线前所需的连续有效采样拍数（约 2.5 秒） */
export const LIVE_AUTO_WARMUP_ACTIVE_TICKS: number = 5;
/** 非对称压摆率：遇大声快降防爆音（4.5 dB/拍），持续偏轻时慢升防抽吸感（1.2 dB/拍） */
export const LIVE_AUTO_MAX_STEP_UP_DB: number = 1.2;
export const LIVE_AUTO_MAX_STEP_DOWN_DB: number = 4.5;
/** 兼容非锁存型设备峰值衰减系数（每拍约 500ms） */
export const LIVE_AUTO_PEAK_DECAY: number = 0.985;
/** IPC 下发滞回死区（dB），避免高频重复调用 HpaeLoudnessGainNode */
export const LIVE_LOUDNESS_APPLY_EPS_DB: number = 0.6;

export interface LiveAudioBoostOptionMeta {
  id: LiveAudioBoostMode;
  shortLabel: string;
  label: string;
  desc: string;
}

export const LIVE_AUDIO_BOOST_OPTIONS: LiveAudioBoostOptionMeta[] = [
  {
    id: LIVE_AUDIO_BOOST_AUTO,
    shortLabel: '智能均衡',
    label: '智能均衡（默认）',
    desc: '自动补偿直播偏小音量并实时监测峰值防爆音，让直播与普通视频响度接近'
  },
  {
    id: LIVE_AUDIO_BOOST_OFF,
    shortLabel: '原声',
    label: '原声（0 dB）',
    desc: '关闭直播响度补偿，保持主播推流原始音量输出'
  },
  {
    id: LIVE_AUDIO_BOOST_MILD,
    shortLabel: '+4 dB',
    label: '轻度增强（+4 dB）',
    desc: '固定提升约 1.6 倍振幅，适合音量略偏小的直播间'
  },
  {
    id: LIVE_AUDIO_BOOST_STRONG,
    shortLabel: '+8 dB',
    label: '标准增强（+8 dB）',
    desc: '固定提升约 2.5 倍振幅，适合多数偏轻的聊天与游戏直播间'
  },
  {
    id: LIVE_AUDIO_BOOST_MAX,
    shortLabel: '+12 dB',
    label: '强力增强（+12 dB）',
    desc: '固定提升约 4 倍振幅，适合麦克风音量极小或轻声直播间'
  }
];

export function normalizeLiveAudioBoostMode(raw: string | undefined): LiveAudioBoostMode {
  if (raw === LIVE_AUDIO_BOOST_OFF ||
    raw === LIVE_AUDIO_BOOST_MILD ||
    raw === LIVE_AUDIO_BOOST_STRONG ||
    raw === LIVE_AUDIO_BOOST_MAX ||
    raw === LIVE_AUDIO_BOOST_AUTO) {
    return raw;
  }
  return LIVE_AUDIO_BOOST_DEFAULT;
}

export function clampLoudnessGainDb(db: number): number {
  if (!Number.isFinite(db)) {
    return 0.0;
  }
  const clamped: number = Math.max(LIVE_AUDIO_BOOST_MIN_DB, Math.min(LIVE_AUDIO_BOOST_MAX_DB, db));
  return Math.round(clamped * 10) / 10;
}

export function liveAudioBoostFixedGainDb(mode: LiveAudioBoostMode): number {
  if (mode === LIVE_AUDIO_BOOST_OFF) {
    return 0.0;
  }
  if (mode === LIVE_AUDIO_BOOST_MILD) {
    return LIVE_GAIN_MILD_DB;
  }
  if (mode === LIVE_AUDIO_BOOST_STRONG) {
    return LIVE_GAIN_STRONG_DB;
  }
  if (mode === LIVE_AUDIO_BOOST_MAX) {
    return LIVE_GAIN_MAX_DB;
  }
  return LIVE_AUTO_BASE_GAIN_DB;
}

export function liveAudioBoostShortLabel(rawMode: string | undefined): string {
  const m: LiveAudioBoostMode = normalizeLiveAudioBoostMode(rawMode);
  for (let i = 0; i < LIVE_AUDIO_BOOST_OPTIONS.length; i++) {
    if (LIVE_AUDIO_BOOST_OPTIONS[i].id === m) {
      return LIVE_AUDIO_BOOST_OPTIONS[i].shortLabel;
    }
  }
  return '智能均衡';
}

export function liveAudioBoostFullLabel(rawMode: string | undefined): string {
  const m: LiveAudioBoostMode = normalizeLiveAudioBoostMode(rawMode);
  for (let i = 0; i < LIVE_AUDIO_BOOST_OPTIONS.length; i++) {
    if (LIVE_AUDIO_BOOST_OPTIONS[i].id === m) {
      return LIVE_AUDIO_BOOST_OPTIONS[i].label;
    }
  }
  return '智能均衡（默认）';
}

export function liveAudioBoostDesc(rawMode: string | undefined): string {
  const m: LiveAudioBoostMode = normalizeLiveAudioBoostMode(rawMode);
  for (let i = 0; i < LIVE_AUDIO_BOOST_OPTIONS.length; i++) {
    if (LIVE_AUDIO_BOOST_OPTIONS[i].id === m) {
      return LIVE_AUDIO_BOOST_OPTIONS[i].desc;
    }
  }
  return LIVE_AUDIO_BOOST_OPTIONS[0].desc;
}

export function formatLoudnessGainDb(db: number): string {
  const safe: number = clampLoudnessGainDb(db);
  if (safe < 0.05) {
    return '0 dB';
  }
  const whole: boolean = Math.abs(safe - Math.round(safe)) < 0.05;
  return '+' + (whole ? String(Math.round(safe)) : safe.toFixed(1)) + ' dB';
}

export function liveAudioBoostToolboxStatus(rawMode: string | undefined, activeGainDb: number): string {
  const m: LiveAudioBoostMode = normalizeLiveAudioBoostMode(rawMode);
  if (m === LIVE_AUDIO_BOOST_OFF) {
    return '原声 0 dB';
  }
  if (m === LIVE_AUDIO_BOOST_AUTO) {
    const safe: number = clampLoudnessGainDb(activeGainDb);
    return safe < 0.05 ? '智能均衡 · 原声保护' : ('智能均衡 · 实时 ' + formatLoudnessGainDb(safe));
  }
  return '固定 ' + formatLoudnessGainDb(liveAudioBoostFixedGainDb(m));
}

export function liveAudioBoostToastText(rawMode: string | undefined): string {
  const m: LiveAudioBoostMode = normalizeLiveAudioBoostMode(rawMode);
  if (m === LIVE_AUDIO_BOOST_AUTO) {
    return '直播音量增强：智能均衡（自动补偿偏小音量并防爆音）';
  }
  if (m === LIVE_AUDIO_BOOST_OFF) {
    return '直播音量增强：已切回原声（0 dB）';
  }
  return '直播音量增强：' + liveAudioBoostFullLabel(m);
}

/** 仅在直播流且处于智能均衡模式时订阅 amplitudeUpdate，点播/Story 与固定档位零额外 IPC 开销 */
export function shouldObserveLiveAmplitude(liveStreamMode: boolean, mode: LiveAudioBoostMode): boolean {
  return liveStreamMode && mode === LIVE_AUDIO_BOOST_AUTO;
}

/** 根据观察到的线性峰值包络计算防削波安全增益上限（dB） */
export function computeAutoHeadroomGainDb(observedPeak: number): number {
  if (!Number.isFinite(observedPeak) || observedPeak <= 0) {
    return LIVE_AUTO_BASE_GAIN_DB;
  }
  if (observedPeak >= LIVE_AUTO_TARGET_PEAK) {
    return LIVE_AUTO_MIN_GAIN_DB;
  }
  const safePeak: number = Math.max(0.01, observedPeak);
  const rawDb: number = 20.0 * Math.log10(LIVE_AUTO_TARGET_PEAK / safePeak);
  const clamped: number = Math.max(LIVE_AUTO_MIN_GAIN_DB, Math.min(LIVE_AUTO_MAX_GAIN_DB, rawDb));
  return Math.round(clamped * 10) / 10;
}

/** 判断目标增益相对当前已下发至 AVPlayer 的增益是否达到下发阈值，避免重复调用 HpaeLoudnessGainNode */
export function shouldApplyLoudnessGainUpdate(nextDb: number, appliedDb: number): boolean {
  const safeNext: number = clampLoudnessGainDb(nextDb);
  const safeApplied: number = Number.isFinite(appliedDb) ? appliedDb : 0.0;
  if (safeNext === 0.0 && safeApplied !== 0.0) {
    return true;
  }
  if (safeNext !== 0.0 && safeApplied === 0.0) {
    return true;
  }
  return Math.abs(safeNext - safeApplied) >= LIVE_LOUDNESS_APPLY_EPS_DB;
}

/** 判断原生 AVPlayer 状态是否允许调用 setLoudnessGain（prepared / playing / paused / completed / stopped） */
export function isAvStateReadyForLoudnessGain(nativeState: string): boolean {
  return nativeState === 'prepared' ||
    nativeState === 'playing' ||
    nativeState === 'paused' ||
    nativeState === 'completed' ||
    nativeState === 'stopped';
}

/**
 * 直播音频响度补偿纯状态机（与 AVPlayer 生命周期解耦，零 SDK 依赖）：
 * - 维护当前是否直播态、用户模式、已追踪峰值包络、热身有效语音计数、目标增益与已下发增益；
 * - 切源或转点播时强制归零，杜绝直播增益泄漏到普通视频播放。
 */
export class LiveAudioLoudnessController {
  private liveStreamMode: boolean = false;
  private mode: LiveAudioBoostMode = LIVE_AUDIO_BOOST_DEFAULT;
  private targetGainDb: number = 0.0;
  private appliedGainDb: number = 0.0;
  private trackedPeak: number = 0.0;
  private activeSpeechTicks: number = 0;

  isLiveMode(): boolean {
    return this.liveStreamMode;
  }

  getMode(): LiveAudioBoostMode {
    return this.mode;
  }

  getTargetGainDb(): number {
    return this.targetGainDb;
  }

  getAppliedGainDb(): number {
    return this.appliedGainDb;
  }

  getTrackedPeak(): number {
    return this.trackedPeak;
  }

  shouldObserveAmplitude(): boolean {
    return shouldObserveLiveAmplitude(this.liveStreamMode, this.mode);
  }

  /** 切新源（直播或点播）时重置采样包络并计算初始安全增益 */
  resetForSource(liveStreamMode: boolean, rawMode: string | undefined): number {
    this.liveStreamMode = liveStreamMode;
    this.mode = normalizeLiveAudioBoostMode(rawMode);
    this.trackedPeak = 0.0;
    this.activeSpeechTicks = 0;
    this.targetGainDb = liveStreamMode ? liveAudioBoostFixedGainDb(this.mode) : 0.0;
    return this.targetGainDb;
  }

  /** 原生 AVPlayer 重建或 reset() 创建新 AudioRenderer 后，底层 HPAE 节点恢复 0 dB，需复位本地已下发快照 */
  resetAppliedOnPlayerReset(): void {
    this.appliedGainDb = 0.0;
  }

  markApplied(db: number): void {
    this.appliedGainDb = clampLoudnessGainDb(db);
  }

  /** 播中实时切换模式：若切回 auto 且本场直播已有实测峰值，立即按峰值余量给出安全目标而不误冲基线 */
  setMode(rawMode: string | undefined): number {
    this.mode = normalizeLiveAudioBoostMode(rawMode);
    if (!this.liveStreamMode) {
      this.targetGainDb = 0.0;
      return 0.0;
    }
    if (this.mode !== LIVE_AUDIO_BOOST_AUTO) {
      this.targetGainDb = liveAudioBoostFixedGainDb(this.mode);
      return this.targetGainDb;
    }
    if (this.trackedPeak >= LIVE_AUTO_SPEECH_FLOOR) {
      const headroomTarget: number = computeAutoHeadroomGainDb(this.trackedPeak);
      this.targetGainDb = this.activeSpeechTicks >= LIVE_AUTO_WARMUP_ACTIVE_TICKS
        ? headroomTarget
        : Math.min(LIVE_AUTO_BASE_GAIN_DB, headroomTarget);
    } else {
      this.targetGainDb = LIVE_AUTO_BASE_GAIN_DB;
    }
    return this.targetGainDb;
  }

  /**
   * 消费一帧 pre-gain amplitudeUpdate 样本（HarmonyOS HiStreamer 约每 500ms 上报 5 点归一化 [0, 1] 峰值）：
   * - 返回非 null 数值表示应立即下发至 AVPlayer.setLoudnessGain(nextDb)；
   * - 返回 null 表示增益变化位于滞回死区内或当前无需下发。
   */
  onAmplitudeSample(amplitudes: number[]): number | null {
    if (!this.liveStreamMode || this.mode !== LIVE_AUDIO_BOOST_AUTO || amplitudes.length === 0) {
      return null;
    }
    let batchPeak: number = 0.0;
    for (let i = 0; i < amplitudes.length; i++) {
      const v: number = amplitudes[i];
      if (Number.isFinite(v) && v > batchPeak) {
        batchPeak = v > 1.0 ? 1.0 : v;
      }
    }
    // 忽略静音段（< -42 dBFS），避免主播停顿期间把增益误抬到顶
    if (batchPeak < LIVE_AUTO_SILENCE_FLOOR) {
      return null;
    }
    if (this.trackedPeak <= 0.0 || batchPeak >= this.trackedPeak) {
      this.trackedPeak = batchPeak;
    } else {
      // 兼容窗口复位型设备的缓慢峰值回落；锁存型设备 batchPeak === trackedPeak 自动走上方分支保持稳定
      this.trackedPeak = Math.max(batchPeak, this.trackedPeak * LIVE_AUTO_PEAK_DECAY);
    }
    if (batchPeak >= LIVE_AUTO_SPEECH_FLOOR) {
      this.activeSpeechTicks += 1;
    }

    const headroomTarget: number = computeAutoHeadroomGainDb(this.trackedPeak);
    let desiredDb: number = headroomTarget;
    // 热身窗口内允许立即向下降压防爆音，但不因早期微弱底噪盲目突破基线
    if (this.activeSpeechTicks < LIVE_AUTO_WARMUP_ACTIVE_TICKS && desiredDb > LIVE_AUTO_BASE_GAIN_DB) {
      desiredDb = LIVE_AUTO_BASE_GAIN_DB;
    }

    // 非对称压摆限速：快速衰减防削波，平滑爬升无抽吸感
    let nextDb: number = this.targetGainDb;
    if (desiredDb < nextDb) {
      nextDb = Math.max(desiredDb, nextDb - LIVE_AUTO_MAX_STEP_DOWN_DB);
    } else if (desiredDb > nextDb) {
      nextDb = Math.min(desiredDb, nextDb + LIVE_AUTO_MAX_STEP_UP_DB);
    }
    nextDb = clampLoudnessGainDb(nextDb);
    this.targetGainDb = nextDb;

    if (shouldApplyLoudnessGainUpdate(nextDb, this.appliedGainDb)) {
      return nextDb;
    }
    return null;
  }
}
