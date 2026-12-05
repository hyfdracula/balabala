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
