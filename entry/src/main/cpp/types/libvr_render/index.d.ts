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

export const isVpeSdr2HdrSupported: () => boolean;
export const createColorSession: (
  displaySurfaceId: string,
  widthPx: number,
  heightPx: number,
  mode: number
) => VrSessionHandle;
export const resizeColorSession: (sessionId: number, widthPx: number, heightPx: number) => void;
export const setColorPaused: (sessionId: number, paused: boolean) => void;
export const hasColorSessionError: (sessionId: number) => boolean;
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
