export interface VrSessionHandle {
  sessionId: number;
  videoSurfaceId: string;
}

export const createSession: (displaySurfaceId: string, widthPx: number, heightPx: number) => VrSessionHandle;
export const resizeSession: (sessionId: number, widthPx: number, heightPx: number) => void;
export const setCamera: (
  sessionId: number,
  yawDeg: number,
  pitchDeg: number,
  rollDeg: number,
  fovDeg: number,
  projectionMode: number,
  mirrored: boolean
) => void;
export const setPaused: (sessionId: number, paused: boolean) => void;
export const destroySession: (sessionId: number) => void;

export interface VpeProbeState {
  tier: number;
  envOk: boolean;
  exactSdr2Hdr: boolean;
  baseCsc: boolean;
  cscCreate: boolean;
}

export const isVpeSdr2HdrSupported: (forceRefresh?: boolean) => boolean;
export const getVpeSdr2HdrProbeState: (forceRefresh?: boolean) => VpeProbeState;
export const createColorSession: (
  displaySurfaceId: string,
  widthPx: number,
  heightPx: number,
  mode: number
) => VrSessionHandle;
export const resizeColorSession: (sessionId: number, widthPx: number, heightPx: number) => void;
export const setColorPaused: (sessionId: number, paused: boolean) => void;
export const hasColorSessionError: (sessionId: number) => boolean;
export const getColorSessionErrorCode: (sessionId: number) => number;
export interface AudioTranscodeResult {
  ok: boolean;
  outputBytes: number;
  durationMs: number;
  truncated: boolean;
  sourceBitrateBps: number;
  error: string;
}

export const destroyColorSession: (sessionId: number) => void;
export const transcodeAudioToAac: (
  srcPath: string,
  dstPath: string,
  targetBitrateBps: number,
  maxOutputBytes: number
) => Promise<AudioTranscodeResult>;

export interface Mp4RemuxResult {
  ok: boolean;
  outputBytes: number;
  durationMs: number;
  videoFrames: number;
  audioFrames: number;
  error: string;
}

export const muxDashToMp4: (
  videoPath: string,
  audioPath: string,
  outputPath: string
) => Promise<Mp4RemuxResult>;

export interface PitchAudioStatus {
  state: number;
  ready: boolean;
  healthy: boolean;
  positionMs: number;
  driftMs: number;
  sampleRate: number;
  channels: number;
  error: string;
}

export const createPitchAudioSession: () => number;
export const openPitchAudioUri: (
  sessionId: number,
  uri: string,
  startPosMs: number,
  speed: number,
  volume: number,
  usageMode: number
) => boolean;
export const setPitchAudioPlaying: (sessionId: number, playing: boolean) => void;
export const setPitchAudioSpeed: (sessionId: number, speed: number) => void;
export const setPitchAudioVolume: (sessionId: number, volume: number) => void;
export const seekPitchAudio: (sessionId: number, targetMs: number) => void;
export const syncPitchAudioMasterTime: (sessionId: number, masterPosMs: number, masterPlaying: boolean) => void;
export const getPitchAudioStatus: (sessionId: number) => PitchAudioStatus;
export const stopPitchAudioSession: (sessionId: number) => void;
export const destroyPitchAudioSession: (sessionId: number) => void;
