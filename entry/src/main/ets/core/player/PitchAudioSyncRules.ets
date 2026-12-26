/**
 * 倍速保调音频引擎（WSOLA 侧路引擎）纯逻辑决策与同步规则。
 * 独立于鸿蒙运行期与 NAPI，供单测直接验证激活门控、音量仲裁、URI 分发与时钟漂移纠偏。
 */

export const PITCH_SPEED_EPSILON: number = 0.01;
export const PITCH_OPEN_TIMEOUT_MS: number = 4500;
export const PITCH_DRIFT_DEADBAND_MS: number = 35;
export const PITCH_DRIFT_HARD_RESYNC_MS: number = 350;
export const PITCH_DRIFT_CATASTROPHIC_RESYNC_MS: number = 900;
export const PITCH_SPEED_SWITCH_SETTLE_MS: number = 650;
export const PITCH_SPEED_RELEASE_CONVERGE_MS: number = 1400;
export const PITCH_RESYNC_COOLDOWN_MS: number = 1500;
export const PITCH_DRIFT_MAX_CORRECTION: number = 0.05;
export const PITCH_DRIFT_SETTLE_MAX_CORRECTION: number = 0.08;
export const PITCH_IN_RAM_CATCHUP_MAX_WALL_MS: number = 1500;
export const PITCH_OPEN_POLL_MS: number = 16;
export const PITCH_ACTIVE_POLL_MS: number = 450;
export const PITCH_INITIAL_SEEK_LEAD_WALL_MS: number = 220;
export const PITCH_MIN_START_MARGIN_MS: number = 24;
export const PITCH_MIN_START_FLOOR_MS: number = 120;
export const PITCH_HIGH_WATER_EXTRA_MS: number = 96;
export const PITCH_HIGH_WATER_FLOOR_MS: number = 240;

export const PITCH_STATE_IDLE: number = 0;
export const PITCH_STATE_OPENING: number = 1;
export const PITCH_STATE_READY: number = 2;
export const PITCH_STATE_PLAYING: number = 3;
export const PITCH_STATE_PAUSED: number = 4;
export const PITCH_STATE_ENDED: number = 5;
export const PITCH_STATE_ERROR: number = 6;

export interface PitchActivationInput {
  disposed: boolean;
  liveStreamMode: boolean;
  remoteCastActive: boolean;
  speed: number;
  nativeState: string;
  failedForCurrentSource: boolean;
  hasAudioSource: boolean;
}

export type PitchAudioUriKind = 'ready_uri' | 'needs_proxy' | 'none';

export interface PitchAudioUriPlan {
  kind: PitchAudioUriKind;
  uri: string;
}

export interface PitchDriftAction {
  mode: 'hold' | 'nudge' | 'resync';
  effectiveTempo: number;
}

export function normalizePitchPlaybackSpeed(speed: number): number {
  if (!Number.isFinite(speed) || speed <= 0) {
    return 1.0;
  }
  if (speed < 0.5) {
    return 0.5;
  }
  if (speed > 3.0) {
    return 3.0;
  }
  return speed;
}

export function isVariablePlaybackSpeed(speed: number): boolean {
  if (!Number.isFinite(speed) || speed <= 0) {
    return false;
  }
  return Math.abs(speed - 1.0) > PITCH_SPEED_EPSILON;
}

export function isPitchEligibleNativeState(nativeState: string): boolean {
  return nativeState === 'prepared' || nativeState === 'playing' || nativeState === 'paused';
}

export function shouldActivatePitchAudioSidecar(input: PitchActivationInput): boolean {
  if (input.disposed || input.liveStreamMode || input.remoteCastActive || input.failedForCurrentSource) {
    return false;
  }
  if (!input.hasAudioSource) {
    return false;
  }
  if (!isVariablePlaybackSpeed(input.speed)) {
    return false;
  }
  return isPitchEligibleNativeState(input.nativeState);
}

/**
 * 同一片源一旦开启过保调侧路或用户打开倍速面板触发预热，切回 1.0x 时保持侧路原速直通（零重开/零切流停顿），
 * 仅在切源、直播、投屏、完播、销毁或异常回退时退出。
 */
export function shouldKeepPitchAudioSidecarActive(
  input: PitchActivationInput,
  stickyActive: boolean,
  prewarmRequested: boolean
): boolean {
  if (input.disposed || input.liveStreamMode || input.remoteCastActive || input.failedForCurrentSource) {
    return false;
  }
  if (!input.hasAudioSource || !isPitchEligibleNativeState(input.nativeState)) {
    return false;
  }
  if (stickyActive || prewarmRequested) {
    return true;
  }
  return isVariablePlaybackSpeed(input.speed);
}

/** 解析侧路直链音频兜底地址：MP4 兜底流未写入 directSourceUrl 时回退使用当前主点播地址，直播严格返回空串 */
export function resolveDirectFallbackAudioUrl(
  liveStreamMode: boolean,
  directSourceUrl: string,
  primaryVideoUrl: string
): string {
  if (liveStreamMode) {
    return '';
  }
  const cleanDirect: string = directSourceUrl.trim();
  if (cleanDirect !== '') {
    return cleanDirect;
  }
  return primaryVideoUrl.trim();
}

/** 计算侧路首次打开解封装定位目标：播放态按实测主时钟与启播前置余量补偿，避免冷开后落后主时钟触发二次 seek 停顿 */
export function computePitchInitialSeekTargetMs(
  masterPosMs: number,
  masterPlaying: boolean,
  speed: number,
  openElapsedMs: number,
  durationMs: number
): number {
  const basePos: number = Number.isFinite(masterPosMs) && masterPosMs > 0 ? masterPosMs : 0;
  const cleanSpeed: number = normalizePitchPlaybackSpeed(speed);
  let target: number = basePos;
  if (masterPlaying) {
    const elapsedClamped: number = Number.isFinite(openElapsedMs) && openElapsedMs > 0
      ? Math.min(450, openElapsedMs)
      : 0;
    const leadMediaMs: number = (elapsedClamped + PITCH_INITIAL_SEEK_LEAD_WALL_MS) * cleanSpeed;
    target = basePos + leadMediaMs;
  }
  if (Number.isFinite(durationMs) && durationMs > 600) {
    const maxSafe: number = Math.max(0, durationMs - 500);
    if (target > maxSafe) {
      target = maxSafe;
    }
  }
  return Math.max(0, Math.round(target));
}

/** 动态计算起播最小缓冲帧数：严格大于 OHAudio 启动瞬时连拉 2 次回调块长 + 24ms 余量，杜绝预热阶段欠载静音 */
export function computePitchMinStartFrames(sampleRate: number, callbackFrames: number): number {
  const sr: number = Number.isFinite(sampleRate) && sampleRate >= 8000 ? Math.floor(sampleRate) : 48000;
  const cb: number = Number.isFinite(callbackFrames) && callbackFrames > 0
    ? Math.min(Math.floor(sr * 0.25), Math.floor(callbackFrames))
    : Math.floor((sr * 40) / 1000);
  const floorFrames: number = Math.floor((sr * PITCH_MIN_START_FLOOR_MS) / 1000);
  const marginFrames: number = Math.floor((sr * PITCH_MIN_START_MARGIN_MS) / 1000);
  return Math.max(floorFrames, cb * 2 + marginFrames);
}

/** 动态计算解码高水位帧数：始终高于起播水位 96ms，防止大回调块设备刚启播即打空环形缓冲 */
export function computePitchHighWaterFrames(sampleRate: number, callbackFrames: number): number {
  const sr: number = Number.isFinite(sampleRate) && sampleRate >= 8000 ? Math.floor(sampleRate) : 48000;
  const minStart: number = computePitchMinStartFrames(sr, callbackFrames);
  const floorHigh: number = Math.floor((sr * PITCH_HIGH_WATER_FLOOR_MS) / 1000);
  const extraFrames: number = Math.floor((sr * PITCH_HIGH_WATER_EXTRA_MS) / 1000);
  return Math.max(floorHigh, minStart + extraFrames);
}

/** 倍速切换后 650ms 稳定窗内抑制常规 350ms 硬重定位（仅放行 >900ms 循环回绕/大跳变），消除变速瞬间误 seek 停顿 */
export function shouldAllowHardPitchResync(
  wallDriftMs: number,
  elapsedSinceSpeedChangeMs: number,
  elapsedSinceLastResyncMs: number
): boolean {
  if (!Number.isFinite(wallDriftMs)) {
    return false;
  }
  const absDrift: number = Math.abs(wallDriftMs);
  if (absDrift <= PITCH_DRIFT_HARD_RESYNC_MS) {
    return false;
  }
  if (elapsedSinceLastResyncMs >= 0 && elapsedSinceLastResyncMs < PITCH_RESYNC_COOLDOWN_MS) {
    return false;
  }
  if (elapsedSinceSpeedChangeMs >= 0 && elapsedSinceSpeedChangeMs < PITCH_SPEED_SWITCH_SETTLE_MS) {
    return absDrift > PITCH_DRIFT_CATASTROPHIC_RESYNC_MS;
  }
  return true;
}

export function shouldSidecarPlayNow(
  nativeState: string,
  isBuffering: boolean,
  userPausedIntent: boolean,
  seekPending: boolean
): boolean {
  if (userPausedIntent || isBuffering || seekPending) {
    return false;
  }
  return nativeState === 'playing';
}

export function computeEffectiveAvVolume(currentVolume: number, sidecarOwnsOutput: boolean): number {
  if (sidecarOwnsOutput) {
    return 0.0;
  }
  if (!Number.isFinite(currentVolume)) {
    return 1.0;
  }
  if (currentVolume <= 0.0) {
    return 0.0;
  }
  if (currentVolume >= 1.0) {
    return 1.0;
  }
  return currentVolume;
}

export function classifyLocalOrProxyAudioUri(
  directUrl: string,
  dashAudioProxyUrl: string
): PitchAudioUriPlan {
  const cleanDash: string = dashAudioProxyUrl.trim();
  if (cleanDash !== '') {
    return { kind: 'ready_uri', uri: cleanDash };
  }
  const cleanDirect: string = directUrl.trim();
  if (cleanDirect === '') {
    return { kind: 'none', uri: '' };
  }
  if (cleanDirect.startsWith('file://') || cleanDirect.startsWith('/')) {
    return { kind: 'ready_uri', uri: cleanDirect };
  }
  if (cleanDirect.startsWith('http://127.0.0.1:')) {
    return { kind: 'ready_uri', uri: cleanDirect };
  }
  if (cleanDirect.startsWith('http://') || cleanDirect.startsWith('https://')) {
    return { kind: 'needs_proxy', uri: cleanDirect };
  }
  return { kind: 'none', uri: '' };
}

export function computePitchDriftAction(targetSpeed: number, mediaDriftMs: number): PitchDriftAction {
  const baseSpeed: number = normalizePitchPlaybackSpeed(targetSpeed);
  if (!Number.isFinite(mediaDriftMs)) {
    return { mode: 'hold', effectiveTempo: baseSpeed };
  }
  // Convert media-timeline drift into real wall-clock drift so 3.0x playback does not false-trigger hard resyncs
  const wallDriftMs: number = mediaDriftMs / Math.max(0.5, baseSpeed);
  const absWallDrift: number = Math.abs(wallDriftMs);
  if (absWallDrift <= PITCH_DRIFT_DEADBAND_MS) {
    return { mode: 'hold', effectiveTempo: baseSpeed };
  }
  if (absWallDrift > PITCH_DRIFT_HARD_RESYNC_MS) {
    return { mode: 'resync', effectiveTempo: baseSpeed };
  }
  const rawCorr: number = wallDriftMs / 1800.0;
  const clampedCorr: number = Math.max(-PITCH_DRIFT_MAX_CORRECTION, Math.min(PITCH_DRIFT_MAX_CORRECTION, rawCorr));
  const eff: number = Math.max(0.45, Math.min(3.25, baseSpeed * (1.0 + clampedCorr)));
  return { mode: 'nudge', effectiveTempo: eff };
}

export function shouldFallbackOnSidecarStatus(
  state: number,
  healthy: boolean,
  ready: boolean,
  elapsedOpenMs: number
): boolean {
  if (!healthy || state === PITCH_STATE_ERROR) {
    return true;
  }
  if (!ready && state === PITCH_STATE_OPENING && elapsedOpenMs >= PITCH_OPEN_TIMEOUT_MS) {
    return true;
  }
  return false;
}

/**
 * 决策 `PitchAudioSidecar.syncState()` 在原生侧路已运行期间是否同步覆盖 C++ 主时钟：
 * - 倍速刚切换瞬间（`speedChanged=true`）且播放/暂停态未变、侧路已接管发声（`ownsAudioOutput=true`）时，
 *   此时 `AVPlayer.currentTime` 仍滞留在切速前旧时钟（实测落后 `AudioSink` 约 200~550ms），
 *   严禁立刻调用 `syncPitchAudioMasterTime` 覆盖 C++ `SetSpeed()` 刚刚分段积分出的连续时钟，
 *   待切速后真实的 `timeUpdate` 回调自然对齐，杜绝松手回 1.0x 后 0.7~1.0s 误触发硬 seek 停顿。
 */
export function shouldSyncMasterTimeOnSidecarUpdate(
  speedChanged: boolean,
  playingStateChanged: boolean,
  ownsAudioOutput: boolean
): boolean {
  if (speedChanged && !playingStateChanged && ownsAudioOutput) {
    return false;
  }
  return true;
}

/**
 * 决策侧路音频落后主时钟时，是否优先采用零暂停的内存 WSOLA 重拉（In-RAM Splice）追帧而非硬 demuxer seek：
 * - 当 `wallDriftMs` 超过硬重同步阈值但仍落在内存解码历史覆盖窗（`<= PITCH_IN_RAM_CATCHUP_MAX_WALL_MS`）且
 *   `rawHistoryCoversTarget=true` 时，直接在内存中沿 WSOLA 重叠窗口平滑前跳对齐，零 `OH_AudioRenderer_Pause`、
 *   零 `OH_AVDemuxer_SeekToTime`、零 HTTP 回源抖动。
 */
export function canUseInRamPitchCatchup(
  wallDriftMs: number,
  rawHistoryCoversTarget: boolean,
  targetSpeed: number
): boolean {
  if (!rawHistoryCoversTarget || !Number.isFinite(wallDriftMs) || !Number.isFinite(targetSpeed) || targetSpeed <= 0) {
    return false;
  }
  return wallDriftMs > PITCH_DRIFT_HARD_RESYNC_MS && wallDriftMs <= PITCH_IN_RAM_CATCHUP_MAX_WALL_MS;
}
