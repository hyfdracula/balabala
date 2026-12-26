/**
 * 双指缩放进退全屏规则与纯逻辑状态机（零鸿蒙 SDK / ArkUI / 业务模块依赖的纯叶子模块，供 PlayerPage / LivePlayerPage / PrefsStore 共享 SSOT）：
 * - 对标 B 站官方 HD 平板端交互：非全屏状态双指外扩放大进入全屏，全屏 1.0x 未缩放状态双指捏合缩小退出全屏；
 * - 完整保留既有 0.25x~4.0x 双指画面缩放：直板手机默认不改原交互，大屏全屏外扩或已缩放状态下无缝走画面缩放；
 * - 带方向判定死区、进退全屏迟滞防抖、弹性预览倍率与取消兜底，杜绝误触、闪烁或旋转中断残留缩放态。
 */

/** 与 PlayerModels.VIDEO_SCALE_SNAP_EPS 保持一致的 1.0x 吸附误差阈值 */
const PINCH_FS_ZOOM_SNAP_EPS: number = 0.05;

export type PinchFullscreenMode = 'large_screen' | 'all' | 'off';

export const PINCH_FULLSCREEN_MODE_DEFAULT: PinchFullscreenMode = 'large_screen';

export const PINCH_FULLSCREEN_MODES: PinchFullscreenMode[] = [
  'large_screen',
  'all',
  'off'
];

/** 方向判定死区（PinchGesture 本身已有 12vp 起手距离，±4% 即可立即响应并过滤起手微抖） */
export const PINCH_FS_DIR_OUT_THRESHOLD: number = 1.04;
export const PINCH_FS_DIR_IN_THRESHOLD: number = 0.96;

/** 进全屏 / 退全屏的触发与回退取消迟滞阈值 */
export const PINCH_FS_ENTER_ARM_SCALE: number = 1.18;
export const PINCH_FS_ENTER_DISARM_SCALE: number = 1.11;
export const PINCH_FS_EXIT_ARM_SCALE: number = 0.84;
export const PINCH_FS_EXIT_DISARM_SCALE: number = 0.90;

/** 捏合预览期间施加给视频画面的轻柔弹性缩放边界（避免大幅裁切或缩成黑点） */
export const PINCH_FS_PREVIEW_MAX_SCALE: number = 1.14;
export const PINCH_FS_PREVIEW_MIN_SCALE: number = 0.86;

export type PinchSessionBranch =
  'none' | 'undecided' | 'zoom' | 'enter_fullscreen' | 'exit_fullscreen' | 'ignored';

export type PinchFullscreenHudIcon = '' | 'pinch_enter' | 'pinch_exit';

export type PinchFullscreenFinishAction =
  'noop' | 'finish_zoom' | 'enter_fullscreen' | 'exit_fullscreen' | 'cancel_preview';

export interface PinchFullscreenGateInput {
  mode: string;
  isLargeScreen: boolean;
  isFullscreen: boolean;
  videoScale: number;
  screenLocked: boolean;
  audioOnlyMode: boolean;
  vrModeActive: boolean;
  blockedByHold: boolean;
  videoCollapsed: boolean;
  isTransitionBusy: boolean;
}

export interface PinchFullscreenSessionState {
  branch: PinchSessionBranch;
  armed: boolean;
  previewScale: number;
}

export interface PinchSessionStepOutcome {
  mode: 'pending' | 'zoom' | 'pinch_fs' | 'ignored';
  branch: PinchSessionBranch;
  armed: boolean;
  shouldTickHaptic: boolean;
  previewScale: number;
  hudText: string;
  hudIcon: PinchFullscreenHudIcon;
}

export interface PinchSessionFinishOutcome {
  action: PinchFullscreenFinishAction;
  resetPreviewScale: boolean;
  clearFsHud: boolean;
}

export function normalizePinchFullscreenMode(raw: string | undefined): PinchFullscreenMode {
  if (raw === 'all' || raw === 'off' || raw === 'large_screen') {
    return raw;
  }
  return PINCH_FULLSCREEN_MODE_DEFAULT;
}

export function isPinchFullscreenEnabledForDevice(mode: string, isLargeScreen: boolean): boolean {
  const norm: PinchFullscreenMode = normalizePinchFullscreenMode(mode);
  if (norm === 'off') {
    return false;
  }
  if (norm === 'all') {
    return true;
  }
  return isLargeScreen;
}

export function formatPinchFullscreenShortLabel(mode: string): string {
  const norm: PinchFullscreenMode = normalizePinchFullscreenMode(mode);
  if (norm === 'all') {
    return '所有设备';
  }
  if (norm === 'off') {
    return '关闭';
  }
  return '平板 / 大屏';
}

export function formatPinchFullscreenPillLabel(mode: string): string {
  const norm: PinchFullscreenMode = normalizePinchFullscreenMode(mode);
  if (norm === 'all') {
    return '全部设备';
  }
  if (norm === 'off') {
    return '关闭';
  }
  return '平板/大屏';
}

export function formatPinchFullscreenToast(mode: string): string {
  const norm: PinchFullscreenMode = normalizePinchFullscreenMode(mode);
  if (norm === 'all') {
    return '已开启全设备双指外扩进全屏 / 双指捏合退全屏';
  }
  if (norm === 'off') {
    return '已关闭双指放大进退全屏（仅保留画面缩放）';
  }
  return '已设为平板 / 大屏默认启用双指外扩进全屏与捏合退全屏';
}

export function formatPinchGestureSummaryText(pinchZoomOn: boolean, pinchFullscreenMode: string): string {
  const norm: PinchFullscreenMode = normalizePinchFullscreenMode(pinchFullscreenMode);
  const fsDesc: string = norm === 'all'
    ? '所有设备非全屏外扩进全屏、全屏未缩放时捏合退全屏'
    : (norm === 'large_screen'
      ? '平板/大屏非全屏外扩进全屏、全屏未缩放时捏合退全屏'
      : '');
  if (pinchZoomOn && fsDesc !== '') {
    return fsDesc + '；画面缩放支持 0.25x~4x 及单指平移';
  }
  if (pinchZoomOn) {
    return '0.25x~4x 缩放画面（缩小/放大各 4 倍，缩放后单指拖动平移，退出全屏自动复位）';
  }
  if (fsDesc !== '') {
    return fsDesc + '（画面缩放已关闭）';
  }
  return '已关闭';
}

export function createPinchFullscreenSessionState(): PinchFullscreenSessionState {
  return {
    branch: 'none',
    armed: false,
    previewScale: 1.0
  };
}

export function resetPinchFullscreenSession(state: PinchFullscreenSessionState): void {
  state.branch = 'none';
  state.armed = false;
  state.previewScale = 1.0;
}

export function isPinchFullscreenActiveBranch(branch: PinchSessionBranch): boolean {
  return branch === 'enter_fullscreen' || branch === 'exit_fullscreen';
}

/**
 * 判定当前播放状态是否具备通过双指捏合触发进退全屏的资格：
 * - 严格排除锁屏、纯音频听视频、360° 全景、省流/流量待确认、收起小条与旋转/转场中态；
 * - 若当前画面已处于缩放态（videoScale 偏离 1.0x 超出吸附区），优先保留画面缩放回正，绝不中途抢切全屏。
 */
export function canTriggerPinchFullscreen(input: PinchFullscreenGateInput): boolean {
  if (input.screenLocked || input.audioOnlyMode || input.vrModeActive ||
    input.blockedByHold || input.videoCollapsed || input.isTransitionBusy) {
    return false;
  }
  if (Number.isFinite(input.videoScale) && Math.abs(input.videoScale - 1.0) > PINCH_FS_ZOOM_SNAP_EPS) {
    return false;
  }
  return isPinchFullscreenEnabledForDevice(input.mode, input.isLargeScreen);
}

/**
 * 手势识别器准入判定：只要画面缩放（或 VR）与双指进退全屏任一路径可用，即放行 PinchGesture。
 */
export function canAcceptPinchGesture(zoomAllowed: boolean, pinchFsInput: PinchFullscreenGateInput): boolean {
  return zoomAllowed || canTriggerPinchFullscreen(pinchFsInput);
}

/**
 * 初始化一次双指手势会话分支：
 * - 具备进退全屏资格时先置为 `undecided`，待首段有效外扩/内缩明确方向后再分流，避免 HUD 先闪出缩放条；
 * - 不具备进退全屏资格（例如直板手机默认模式或已处于缩放态）时直接进入 `zoom`，保持零延迟原有体验。
 */
export function beginPinchSession(
  state: PinchFullscreenSessionState,
  input: PinchFullscreenGateInput,
  zoomAllowed: boolean
): PinchSessionBranch {
  resetPinchFullscreenSession(state);
  if (canTriggerPinchFullscreen(input)) {
    state.branch = 'undecided';
    return 'undecided';
  }
  if (zoomAllowed) {
    state.branch = 'zoom';
    return 'zoom';
  }
  state.branch = 'none';
  return 'none';
}

function computeEnterPreviewScale(gestureScale: number): number {
  if (!Number.isFinite(gestureScale) || gestureScale <= 1.0) {
    return 1.0;
  }
  return Math.min(PINCH_FS_PREVIEW_MAX_SCALE, 1.0 + (gestureScale - 1.0) * 0.22);
}

function computeExitPreviewScale(gestureScale: number): number {
  if (!Number.isFinite(gestureScale) || gestureScale >= 1.0) {
    return 1.0;
  }
  return Math.max(PINCH_FS_PREVIEW_MIN_SCALE, 1.0 - (1.0 - gestureScale) * 0.30);
}

/**
 * 单帧推进双指手势状态机：
 * - 非全屏态外扩锁定 `enter_fullscreen`，内缩在允许缩放时转交 `zoom`；
 * - 全屏 1.0x 态内缩锁定 `exit_fullscreen`，外扩在允许缩放时转交 `zoom`（全屏放大看细节不受影响）；
 * - 一旦锁定 `enter_fullscreen` 或 `exit_fullscreen`，反向拉回仅安全取消全屏并回弹至 1.0x，绝不串台成画面缩放。
 */
export function stepPinchSession(
  state: PinchFullscreenSessionState,
  gestureScale: number,
  isFullscreen: boolean,
  zoomAllowed: boolean
): PinchSessionStepOutcome {
  if (!Number.isFinite(gestureScale) || gestureScale <= 0) {
    return {
      mode: 'pending',
      branch: state.branch,
      armed: state.armed,
      shouldTickHaptic: false,
      previewScale: state.previewScale,
      hudText: '',
      hudIcon: ''
    };
  }

  if (state.branch === 'undecided') {
    if (gestureScale >= PINCH_FS_DIR_OUT_THRESHOLD) {
      if (!isFullscreen) {
        state.branch = 'enter_fullscreen';
      } else if (zoomAllowed) {
        state.branch = 'zoom';
      } else {
        state.branch = 'ignored';
      }
    } else if (gestureScale <= PINCH_FS_DIR_IN_THRESHOLD) {
      if (isFullscreen) {
        state.branch = 'exit_fullscreen';
      } else if (zoomAllowed) {
        state.branch = 'zoom';
      } else {
        state.branch = 'ignored';
      }
    } else {
      return {
        mode: 'pending',
        branch: 'undecided',
        armed: false,
        shouldTickHaptic: false,
        previewScale: 1.0,
        hudText: '',
        hudIcon: ''
      };
    }
  }

  if (state.branch === 'zoom') {
    return {
      mode: 'zoom',
      branch: 'zoom',
      armed: false,
      shouldTickHaptic: false,
      previewScale: 1.0,
      hudText: '',
      hudIcon: ''
    };
  }

  if (state.branch === 'enter_fullscreen') {
    let nextArmed: boolean = state.armed;
    if (!nextArmed && gestureScale >= PINCH_FS_ENTER_ARM_SCALE) {
      nextArmed = true;
    } else if (nextArmed && gestureScale < PINCH_FS_ENTER_DISARM_SCALE) {
      nextArmed = false;
    }
    const tick: boolean = nextArmed !== state.armed;
    state.armed = nextArmed;
    state.previewScale = computeEnterPreviewScale(gestureScale);
    return {
      mode: 'pinch_fs',
      branch: 'enter_fullscreen',
      armed: nextArmed,
      shouldTickHaptic: tick,
      previewScale: state.previewScale,
      hudText: nextArmed ? '松手进入全屏' : '继续放大进入全屏',
      hudIcon: 'pinch_enter'
    };
  }

  if (state.branch === 'exit_fullscreen') {
    let nextArmed: boolean = state.armed;
    if (!nextArmed && gestureScale <= PINCH_FS_EXIT_ARM_SCALE) {
      nextArmed = true;
    } else if (nextArmed && gestureScale > PINCH_FS_EXIT_DISARM_SCALE) {
      nextArmed = false;
    }
    const tick: boolean = nextArmed !== state.armed;
    state.armed = nextArmed;
    state.previewScale = computeExitPreviewScale(gestureScale);
    return {
      mode: 'pinch_fs',
      branch: 'exit_fullscreen',
      armed: nextArmed,
      shouldTickHaptic: tick,
      previewScale: state.previewScale,
      hudText: nextArmed ? '松手退出全屏' : '继续缩小退出全屏',
      hudIcon: 'pinch_exit'
    };
  }

  return {
    mode: 'ignored',
    branch: state.branch,
    armed: false,
    shouldTickHaptic: false,
    previewScale: 1.0,
    hudText: '',
    hudIcon: ''
  };
}

/**
 * 结算双指手势会话：
 * - `commitFullscreen === true`（正常抬指结束）：已就绪的 `enter_fullscreen` / `exit_fullscreen` 提交全屏切换；
 * - `commitFullscreen === false`（系统打断 / Cancel / 新起手自愈 / 旋转退后台）：严禁触发全屏，仅复位预览倍率与浮层。
 */
export function finishPinchSession(
  state: PinchFullscreenSessionState,
  commitFullscreen: boolean
): PinchSessionFinishOutcome {
  const prevBranch: PinchSessionBranch = state.branch;
  const wasArmed: boolean = state.armed;
  resetPinchFullscreenSession(state);

  if (prevBranch === 'enter_fullscreen') {
    return {
      action: (commitFullscreen && wasArmed) ? 'enter_fullscreen' : 'cancel_preview',
      resetPreviewScale: true,
      clearFsHud: true
    };
  }
  if (prevBranch === 'exit_fullscreen') {
    return {
      action: (commitFullscreen && wasArmed) ? 'exit_fullscreen' : 'cancel_preview',
      resetPreviewScale: true,
      clearFsHud: true
    };
  }
  if (prevBranch === 'zoom') {
    return {
      action: 'finish_zoom',
      resetPreviewScale: false,
      clearFsHud: false
    };
  }
  return {
    action: 'noop',
    resetPreviewScale: false,
    clearFsHud: false
  };
}
