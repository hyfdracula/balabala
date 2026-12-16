/**
 * 倍速保调音频引擎（WSOLA 侧路引擎）纯逻辑决策与同步规则。
 * 独立于鸿蒙运行期与 NAPI，供单测直接验证激活门控、音量仲裁、URI 分发与时钟漂移纠偏。
 */

export const PITCH_SPEED_EPSILON: number = 0.01;
export const PITCH_OPEN_TIMEOUT_MS: number = 4500;
export const PITCH_DRIFT_DEADBAND_MS: number = 35;
export const PITCH_DRIFT_HARD_RESYNC_MS: number = 350;
export const PITCH_DRIFT_MAX_CORRECTION: number = 0.05;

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
