/**
 * 播放页 / 直播间横屏旋转自动全屏纯逻辑决策引擎（零鸿蒙 SDK 依赖，支持 Node 单元测试）：
 * - 统一收口横屏自动全屏准入资格（竖屏流/多窗/大屏默认左右分栏保护）；
 * - 统一收口窗口尺寸变化（跟随系统旋转）与重力感应（无视系统旋转锁定）双向进退全屏仲裁；
 * - 统一收口手动进退全屏后的反向抑制窗口、折叠屏开合过渡抑制与半模态弹窗防抢切逻辑。
 */

export type PlayerPendingManualOrient = '' | 'landscape' | 'portrait';
export type PlayerGravityOrientLike = 'portrait' | 'landscape' | 'landscape_inverted';
export type PlayerWindowAutoFsAction = 'noop' | 'enter' | 'exit';
export type PlayerGravityAutoFsAction = 'noop' | 'stop_watch' | 'enter' | 'exit' | 'set_landscape_side';

export const AUTO_ROTATE_MANUAL_SUPPRESS_MS: number = 900;
export const AUTO_ROTATE_FOLD_SUPPRESS_MS: number = 1000;

export interface PlayerAutoRotateCapInput {
  autoRotatePlayer: boolean;
  isPortraitVideo: boolean;
  isMultiWindow: boolean;
  isLargeScreen: boolean;
  autoRotateLargeScreenFullscreen: boolean;
}

export interface PlayerGravityWatchInput {
  pageActive: boolean;
  pageDisposed: boolean;
  appBackgrounded: boolean;
  exitingOrPip: boolean;
  popCommitted: boolean;
  autoRotateIgnoreSysLock: boolean;
  canAutoRotate: boolean;
}

export interface PlayerInitialAutoFsInput {
  canAutoRotate: boolean;
  isNowLandscape: boolean;
  isFullscreen: boolean;
  isLargeScreen: boolean;
}

export interface PlayerManualFsGravitySuppressInput {
  targetFullscreen: boolean;
  isLargeScreen: boolean;
  autoRotateLargeScreenFullscreen: boolean;
  isMultiWindow: boolean;
  isPortraitFs: boolean;
}

export interface PlayerAutoRotateModePatch {
  autoRotatePlayer: boolean;
  autoRotateIgnoreSysLock: boolean;
  resolvedMode: string;
}

export interface PlayerWindowAutoFsInput {
  winW: number;
  winH: number;
  isInitial: boolean;
  nowMs: number;
  isFullscreen: boolean;
  screenLocked: boolean;
  isLargeScreen: boolean;
  canAutoRotate: boolean;
  hasBlockingModal: boolean;
  lastWinLandscape: boolean;
  pendingManualOrient: PlayerPendingManualOrient;
  autoRotateSuppressUntil: number;
  foldTransitionSuppressUntil: number;
}

export interface PlayerWindowAutoFsDecision {
  action: PlayerWindowAutoFsAction;
  nextLastWinLandscape: boolean;
  nextPendingManualOrient: PlayerPendingManualOrient;
  nextAutoRotateSuppressUntil: number;
}

export interface PlayerGravityAutoFsInput {
  orient: PlayerGravityOrientLike;
  nowMs: number;
  autoRotateIgnoreSysLock: boolean;
  canAutoRotate: boolean;
  isFullscreen: boolean;
  screenLocked: boolean;
  isPortraitFullscreen: boolean;
  isSystemRotationLocked: boolean;
  hasBlockingModal: boolean;
  gravitySuppressedTarget: PlayerPendingManualOrient;
  autoRotateSuppressUntil: number;
  foldTransitionSuppressUntil: number;
}

export interface PlayerGravityAutoFsDecision {
  action: PlayerGravityAutoFsAction;
  landscapeInverted: boolean;
  nextGravitySuppressedTarget: PlayerPendingManualOrient;
}

export interface PlayerModalCloseAutoFsInput {
  winW: number;
  winH: number;
  nowMs: number;
  isFullscreen: boolean;
  screenLocked: boolean;
  isLargeScreen: boolean;
  canAutoRotate: boolean;
  hasBlockingModal: boolean;
  isPortraitFsPreferred: boolean;
  modalBlockedOrientFlip: boolean;
  lastWinLandscape: boolean;
  pendingManualOrient: PlayerPendingManualOrient;
  autoRotateSuppressUntil: number;
  foldTransitionSuppressUntil: number;
}

export interface PlayerModalCloseAutoFsDecision {
  action: PlayerWindowAutoFsAction;
  nextLastWinLandscape: boolean;
  clearModalBlockedFlip: boolean;
}

/** 判定当前播放会话是否具备横屏旋转自动全屏资格（竖屏流、多窗与大屏未开启开关时一律不自动抢切）。 */
export function playerCanAutoRotateFullscreen(input: PlayerAutoRotateCapInput): boolean {
  if (!input.autoRotatePlayer || input.isPortraitVideo || input.isMultiWindow) {
    return false;
  }
  if (input.isLargeScreen && !input.autoRotateLargeScreenFullscreen) {
    return false;
  }
  return true;
}

/** 判定当前是否应保持重力/加速度计方向监听（仅在「忽略系统旋转锁定」且前台活跃时开启）。 */
export function playerShouldWatchGravityRotation(input: PlayerGravityWatchInput): boolean {
  return input.pageActive &&
    !input.pageDisposed &&
    !input.appBackgrounded &&
    !input.exitingOrPip &&
    !input.popCommitted &&
    input.autoRotateIgnoreSysLock &&
    input.canAutoRotate;
}

/** 判定直板机/外屏在已处于横屏态进入播放页或直播间时是否应直接落地全屏，避免出现横屏半屏挤压。 */
export function playerShouldEnterAutoFullscreenOnAppear(input: PlayerInitialAutoFsInput): boolean {
  return input.canAutoRotate &&
    input.isNowLandscape &&
    !input.isFullscreen &&
    !input.isLargeScreen;
}

/**
 * 手动进退横屏全屏时计算应暂缓的相反重力方向：
 * 避免用户握持手机竖屏点全屏、或横屏点退出全屏后立刻被重力感应抢切回原状态，
 * 待设备实际转至相反方向后再自动解除抑制。
 */
export function playerResolveManualFsGravitySuppressTarget(
  input: PlayerManualFsGravitySuppressInput
): PlayerPendingManualOrient {
  if ((!input.isLargeScreen || input.autoRotateLargeScreenFullscreen) &&
    !input.isMultiWindow &&
    !input.isPortraitFs) {
    return input.targetFullscreen ? 'portrait' : 'landscape';
  }
  return '';
}

/** 将工具箱三态模式（off / system / gravity）映射为设置字段增量更新（关闭时保留用户原重力偏好）。 */
export function resolveAutoRotateModePatch(
  mode: string,
  prevIgnoreSysLock: boolean
): PlayerAutoRotateModePatch {
  if (mode === 'off') {
    return {
      autoRotatePlayer: false,
      autoRotateIgnoreSysLock: prevIgnoreSysLock,
      resolvedMode: 'off'
    };
  }
  if (mode === 'gravity') {
    return {
      autoRotatePlayer: true,
      autoRotateIgnoreSysLock: true,
      resolvedMode: 'gravity'
    };
  }
  return {
    autoRotatePlayer: true,
    autoRotateIgnoreSysLock: false,
    resolvedMode: 'system'
  };
}

/**
 * 根据窗口宽高变化解算自动进退全屏动作（跟随系统自动旋转通道）：
 * - 屏蔽半模态弹窗、折叠开合过渡期与手动切屏抑制窗口；
 * - 平板/折叠屏展开态即使开启大屏旋转自动全屏，也仅在真正由竖转横时触发，保留初始横屏进页与手动退出后的左右分栏；
 * - 全屏锁屏期间禁止横转竖自动退全屏。
 */
export function resolvePlayerWindowAutoFullscreen(
  input: PlayerWindowAutoFsInput
): PlayerWindowAutoFsDecision {
  if (!Number.isFinite(input.winW) || !Number.isFinite(input.winH) || input.winW <= 0 || input.winH <= 0) {
    return {
      action: 'noop',
      nextLastWinLandscape: input.lastWinLandscape,
      nextPendingManualOrient: input.pendingManualOrient,
      nextAutoRotateSuppressUntil: input.autoRotateSuppressUntil
    };
  }
  const isNowLandscape: boolean = input.winW > input.winH;
  if (input.hasBlockingModal || input.nowMs < input.foldTransitionSuppressUntil) {
    return {
      action: 'noop',
      nextLastWinLandscape: isNowLandscape,
      nextPendingManualOrient: input.pendingManualOrient,
      nextAutoRotateSuppressUntil: input.autoRotateSuppressUntil
    };
  }

  let nextPending: PlayerPendingManualOrient = input.pendingManualOrient;
  let nextSuppressUntil: number = input.autoRotateSuppressUntil;
  if (nextPending !== '') {
    if ((nextPending === 'landscape' && isNowLandscape) ||
      (nextPending === 'portrait' && !isNowLandscape)) {
      return {
        action: 'noop',
        nextLastWinLandscape: isNowLandscape,
        nextPendingManualOrient: '',
        nextAutoRotateSuppressUntil: 0
      };
    }
    if (input.nowMs < nextSuppressUntil) {
      return {
        action: 'noop',
        nextLastWinLandscape: input.lastWinLandscape,
        nextPendingManualOrient: nextPending,
        nextAutoRotateSuppressUntil: nextSuppressUntil
      };
    }
    nextPending = '';
  } else if (input.nowMs < nextSuppressUntil) {
    return {
      action: 'noop',
      nextLastWinLandscape: isNowLandscape,
      nextPendingManualOrient: '',
      nextAutoRotateSuppressUntil: nextSuppressUntil
    };
  }

  const wasLandscape: boolean = input.lastWinLandscape;
  if (!input.canAutoRotate) {
    return {
      action: 'noop',
      nextLastWinLandscape: isNowLandscape,
      nextPendingManualOrient: nextPending,
      nextAutoRotateSuppressUntil: nextSuppressUntil
    };
  }
  if (isNowLandscape && !input.isFullscreen) {
    if (!input.isLargeScreen || (!input.isInitial && !wasLandscape)) {
      return {
        action: 'enter',
        nextLastWinLandscape: isNowLandscape,
        nextPendingManualOrient: nextPending,
        nextAutoRotateSuppressUntil: nextSuppressUntil
      };
    }
  } else if (!isNowLandscape && input.isFullscreen && !input.screenLocked && !input.isInitial && wasLandscape) {
    return {
      action: 'exit',
      nextLastWinLandscape: isNowLandscape,
      nextPendingManualOrient: nextPending,
      nextAutoRotateSuppressUntil: nextSuppressUntil
    };
  }
  return {
    action: 'noop',
    nextLastWinLandscape: isNowLandscape,
    nextPendingManualOrient: nextPending,
    nextAutoRotateSuppressUntil: nextSuppressUntil
  };
}

/**
 * 根据重力传感器物理朝向解算自动进退全屏及 180 度正反横屏切换（无视系统旋转锁定通道）。
 */
export function resolvePlayerGravityAutoFullscreen(
  input: PlayerGravityAutoFsInput
): PlayerGravityAutoFsDecision {
  if (!input.autoRotateIgnoreSysLock || !input.canAutoRotate) {
    return {
      action: 'stop_watch',
      landscapeInverted: false,
      nextGravitySuppressedTarget: input.gravitySuppressedTarget
    };
  }
  if (input.nowMs < input.foldTransitionSuppressUntil || input.nowMs < input.autoRotateSuppressUntil) {
    return {
      action: 'noop',
      landscapeInverted: false,
      nextGravitySuppressedTarget: input.gravitySuppressedTarget
    };
  }
  const isPhysLandscape: boolean = input.orient === 'landscape' || input.orient === 'landscape_inverted';
  let nextSuppressed: PlayerPendingManualOrient = input.gravitySuppressedTarget;
  if (nextSuppressed !== '') {
    if ((nextSuppressed === 'landscape' && isPhysLandscape) ||
      (nextSuppressed === 'portrait' && !isPhysLandscape)) {
      return {
        action: 'noop',
        landscapeInverted: false,
        nextGravitySuppressedTarget: nextSuppressed
      };
    }
    nextSuppressed = '';
  }
  if (input.hasBlockingModal) {
    return {
      action: 'noop',
      landscapeInverted: false,
      nextGravitySuppressedTarget: nextSuppressed
    };
  }
  if (isPhysLandscape) {
    const inverted: boolean = input.orient === 'landscape_inverted';
    if (!input.isFullscreen) {
      return {
        action: 'enter',
        landscapeInverted: inverted,
        nextGravitySuppressedTarget: nextSuppressed
      };
    }
    if (!input.screenLocked && !input.isPortraitFullscreen && input.isSystemRotationLocked) {
      return {
        action: 'set_landscape_side',
        landscapeInverted: inverted,
        nextGravitySuppressedTarget: nextSuppressed
      };
    }
    return {
      action: 'noop',
      landscapeInverted: inverted,
      nextGravitySuppressedTarget: nextSuppressed
    };
  }
  if (input.isFullscreen && !input.screenLocked && !input.isPortraitFullscreen) {
    return {
      action: 'exit',
      landscapeInverted: false,
      nextGravitySuppressedTarget: nextSuppressed
    };
  }
  return {
    action: 'noop',
    landscapeInverted: false,
    nextGravitySuppressedTarget: nextSuppressed
  };
}

/**
 * 阻塞弹窗（清晰度 / 播放工具箱 / 弹幕设置 / 发送弹幕 / 粉丝牌 / 投屏等）关闭后的横竖屏全屏补同步决策：
 * - 若弹窗关闭时仍有其他弹窗或弹窗切换过渡在途（`hasBlockingModal === true`），保留 `modalBlockedOrientFlip` 暂不触发；
 * - 直板机/折叠外屏若已处于横屏且非全屏，关闭弹窗后立刻补进全屏，杜绝滞留在横屏非全屏挤扁聊天室/详情页；
 * - 若弹窗打开期间窗口由横屏全屏旋回竖屏（`modalBlockedOrientFlip === true`），关闭弹窗后按未锁屏且非竖屏全屏偏好补退全屏，
 *   避免直板机/大屏卡在竖屏全屏上下大黑边态。
 */
export function resolvePlayerAutoFullscreenAfterModalClose(
  input: PlayerModalCloseAutoFsInput
): PlayerModalCloseAutoFsDecision {
  if (!Number.isFinite(input.winW) || !Number.isFinite(input.winH) || input.winW <= 0 || input.winH <= 0) {
    return {
      action: 'noop',
      nextLastWinLandscape: input.lastWinLandscape,
      clearModalBlockedFlip: false
    };
  }
  if (input.hasBlockingModal) {
    return {
      action: 'noop',
      nextLastWinLandscape: input.lastWinLandscape,
      clearModalBlockedFlip: false
    };
  }
  const isNowLandscape: boolean = input.winW > input.winH;
  if (!input.canAutoRotate || input.nowMs < input.foldTransitionSuppressUntil) {
    return {
      action: 'noop',
      nextLastWinLandscape: isNowLandscape,
      clearModalBlockedFlip: true
    };
  }
  if (input.pendingManualOrient !== '' && input.nowMs < input.autoRotateSuppressUntil) {
    const manualInFlight: boolean =
      (input.pendingManualOrient === 'landscape' && !isNowLandscape) ||
      (input.pendingManualOrient === 'portrait' && isNowLandscape);
    if (manualInFlight) {
      return {
        action: 'noop',
        nextLastWinLandscape: isNowLandscape,
        clearModalBlockedFlip: true
      };
    }
  }
  if (isNowLandscape && !input.isFullscreen) {
    if (!input.isLargeScreen || input.modalBlockedOrientFlip) {
      return {
        action: 'enter',
        nextLastWinLandscape: isNowLandscape,
        clearModalBlockedFlip: true
      };
    }
  } else if (!isNowLandscape && input.isFullscreen && !input.screenLocked &&
    !input.isPortraitFsPreferred && input.modalBlockedOrientFlip) {
    return {
      action: 'exit',
      nextLastWinLandscape: isNowLandscape,
      clearModalBlockedFlip: true
    };
  }
  return {
    action: 'noop',
    nextLastWinLandscape: isNowLandscape,
    clearModalBlockedFlip: true
  };
}
