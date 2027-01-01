/**
 * 播放页 / 直播间横屏旋转自动全屏纯逻辑决策引擎（零鸿蒙 SDK 依赖，支持 Node 单元测试）：
 * - 统一收口横屏自动全屏准入资格（竖屏流/多窗/大屏默认左右分栏保护）；
 * - 统一收口窗口尺寸变化（跟随系统旋转）与重力感应（无视系统旋转锁定）双向进退全屏仲裁；
 * - 统一收口手动进退全屏后的反向抑制窗口、折叠屏开合过渡抑制与半模态弹窗防抢切逻辑。
 */

import { GravityOrientation } from '../../common/GravityOrientation';

export type PlayerPendingManualOrient = '' | 'landscape' | 'portrait';
export type PlayerGravityOrientLike = GravityOrientation;
export type PlayerFullscreenRotation = 'off' | 'landscape' | 'all';
export type PlayerWindowAutoFsAction = 'noop' | 'enter' | 'exit';
export type PlayerGravityAutoFsAction = 'noop' | 'stop_watch' | 'enter' | 'exit' | 'set_landscape_side' | 'rotate_fullscreen';
export type PlayerCompleteExitFsAction = 'noop' | 'exit_now' | 'defer_until_foreground';
export type PlayerPendingExitTimeoutAction = 'commit_exit' | 'abort_keep_fullscreen';
export type PlayerPendingOrientDeferMode = 'none' | 'wait_landscape' | 'wait_portrait';
export type PlayerForegroundPipReconcileAction =
  | 'noop'
  | 'enter_fullscreen_preserve'
  | 'restore_portrait_policy'
  | 'run_deferred_exit'
  | 'sync_fullscreen_chrome';

export const AUTO_ROTATE_MANUAL_SUPPRESS_MS: number = 900;
export const AUTO_ROTATE_FOLD_SUPPRESS_MS: number = 1000;

export interface PlayerAutoRotateCapInput {
  autoRotatePlayer: boolean;
  isPortraitVideo: boolean;
  isMultiWindow: boolean;
  isLargeScreen: boolean;
  autoRotateLargeScreenFullscreen: boolean;
}

export interface PlayerFullscreenRotationInput {
  isFullscreen: boolean;
  enabled: boolean;
  canAutoRotate: boolean;
  isLargeScreen: boolean;
  isMultiWindow: boolean;
  isLive: boolean;
}

export interface PlayerGravityWatchInput {
  fullscreenRotation?: PlayerFullscreenRotation;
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

export interface PlayerLargeScreenDirectFullscreenInput {
  enabled: boolean;
  isLargeScreen: boolean;
  isMultiWindow: boolean;
  hasCommentJump: boolean;
  restoringSession?: boolean;
  audioOnlyMode: boolean;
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
  fullscreenRotation?: PlayerFullscreenRotation;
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
  fullscreenRotation?: PlayerFullscreenRotation;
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
  fullscreenRotation?: PlayerFullscreenRotation;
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

/** 全屏内跟随独立于横置自动进全屏。大屏、多窗和直播继续使用原有的方向策略。 */
export function resolvePlayerFullscreenRotation(input: PlayerFullscreenRotationInput): PlayerFullscreenRotation {
  if (!input.isFullscreen || input.isLargeScreen || input.isMultiWindow || input.isLive) {
    return 'off';
  }
  if (input.enabled) { return 'all'; }
  return input.canAutoRotate ? 'landscape' : 'off';
}

/** 前台活跃时按需监听，详情页只有原来的重力进退模式可以订阅。 */
export function playerShouldWatchGravityRotation(input: PlayerGravityWatchInput): boolean {
  return input.pageActive &&
    !input.pageDisposed &&
    !input.appBackgrounded &&
    !input.exitingOrPip &&
    !input.popCommitted &&
    ((input.autoRotateIgnoreSysLock && input.canAutoRotate) ||
      input.fullscreenRotation === 'landscape' || input.fullscreenRotation === 'all');
}

/** 判定直板机/外屏在已处于横屏态进入播放页或直播间时是否应直接落地全屏，避免出现横屏半屏挤压。 */
export function playerShouldEnterAutoFullscreenOnAppear(input: PlayerInitialAutoFsInput): boolean {
  return input.canAutoRotate &&
    input.isNowLandscape &&
    !input.isFullscreen &&
    !input.isLargeScreen;
}

/**
 * 判定大屏形态点击视频/直播时是否直接落地全屏：
 * - 仅在平板 / 折叠屏展开态 / 2in1 / 车机大屏生效，手机保持原有分栏与旋转规则；
 * - 多窗 / 分屏 / 评论跳转 / 记住纯音频态一律不抢占，避免打断阅读、评论定位或听视频；
 * - 默认关闭，由用户显式开启后只影响后续进入的播放页 / 直播间。
 */
export function playerShouldEnterLargeScreenDirectFullscreen(
  input: PlayerLargeScreenDirectFullscreenInput
): boolean {
  return input.enabled &&
    input.isLargeScreen &&
    !input.isMultiWindow &&
    input.restoringSession !== true &&
    !input.hasCommentJump &&
    !input.audioOnlyMode;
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
  } else if (!isNowLandscape && input.isFullscreen && input.fullscreenRotation !== 'all' &&
    !input.screenLocked && !input.isInitial && wasLandscape) {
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
 * 全屏内转向优先于进退全屏。普通跟随系统模式只补偿等宽高的正反横屏翻转。
 */
export function resolvePlayerGravityAutoFullscreen(
  input: PlayerGravityAutoFsInput
): PlayerGravityAutoFsDecision {
  const gravityEntry: boolean = input.autoRotateIgnoreSysLock && input.canAutoRotate;
  const rotateInPlace: boolean = input.isFullscreen && input.fullscreenRotation === 'all';
  const followSide: boolean = input.isFullscreen && input.fullscreenRotation === 'landscape' && input.canAutoRotate;
  if (!gravityEntry && !rotateInPlace && !followSide) {
    return {
      action: 'stop_watch',
      landscapeInverted: false,
      nextGravitySuppressedTarget: input.gravitySuppressedTarget
    };
  }
  if (input.nowMs < input.foldTransitionSuppressUntil || input.nowMs < input.autoRotateSuppressUntil ||
    (input.orient === 'portrait_inverted' && !rotateInPlace)) {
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
  if (input.hasBlockingModal || input.screenLocked) {
    return {
      action: 'noop',
      landscapeInverted: false,
      nextGravitySuppressedTarget: nextSuppressed
    };
  }
  if (rotateInPlace) {
    return {
      action: 'rotate_fullscreen',
      landscapeInverted: input.orient === 'landscape_inverted',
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
    if (!input.isPortraitFullscreen && ((followSide && !input.isSystemRotationLocked) ||
      (gravityEntry && input.isSystemRotationLocked))) {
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
  if (gravityEntry && input.isFullscreen && !input.isPortraitFullscreen) {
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
  } else if (!isNowLandscape && input.isFullscreen && input.fullscreenRotation !== 'all' && !input.screenLocked &&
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

export interface PlayerCompleteExitFsInput {
  isFullscreen: boolean;
  exitFullscreenOnComplete: boolean;
  inBackgroundOrPip: boolean;
  willAutoAdvance: boolean;
}

export interface PlayerPendingExitTimeoutInput {
  winW: number;
  winH: number;
  inBackgroundOrPip: boolean;
  isLargeScreen: boolean;
  isMultiWindow: boolean;
  pendingPopToStory: boolean;
}

export interface PlayerPendingOrientDeferInput {
  targetFullscreen: boolean;
  preserveOrientation: boolean;
  isPortraitFullscreen: boolean;
  isCurrentlyLandscape: boolean;
  willEnterLandscape: boolean;
  willRestorePortrait: boolean;
}

export interface PlayerForegroundPipReconcileInput {
  pageActive: boolean;
  pageDisposed: boolean;
  appBackgrounded: boolean;
  pipInFlight: boolean;
  popCommitted: boolean;
  hasBlockingModal: boolean;
  winW: number;
  winH: number;
  isFullscreen: boolean;
  isLargeScreen: boolean;
  isMultiWindow: boolean;
  isPortraitVideo: boolean;
  autoRotatePlayer: boolean;
  pendingExitFullscreenOnFgReturn: boolean;
  isPlaying: boolean;
}

/**
 * 判定视频播完（onCompleted）时「全屏播完自动退出全屏」的执行时机：
 * - 前台且无活跃系统画中画时立即退全屏（exit_now）；
 * - 后台或系统画中画（PiP）激活/还原过渡期间严禁向隐藏主窗派发竖屏旋转与 700ms 兜底切态，
 *   避免鸿蒙 WMS 忽略隐藏窗旋转后在横屏窗口中挂载并展示视频详情面板：
 *   - 若后续会继续自动连播下一集/下一视频（willAutoAdvance=true），保持全屏态（noop）；
 *   - 若播完即停（willAutoAdvance=false），延后至返回前台且 PiP 落定后再执行退全屏（defer_until_foreground）。
 */
export function resolvePlayerCompleteExitFullscreenAction(
  input: PlayerCompleteExitFsInput
): PlayerCompleteExitFsAction {
  if (!input.isFullscreen || !input.exitFullscreenOnComplete) {
    return 'noop';
  }
  if (!input.inBackgroundOrPip) {
    return 'exit_now';
  }
  return input.willAutoAdvance ? 'noop' : 'defer_until_foreground';
}

/**
 * 判定横屏退全屏 pendingExitFsToPortrait 700ms 兜底超时或被后台/PiP 中断时的收尾策略：
 * - 若返回 Story 流程在途，放行原有退栈提交；
 * - 若当前处于后台或系统画中画、且直板机/折叠外屏非多窗态下窗口仍为横屏（winW > winH），
 *   严禁将 isFullscreen 置为 false 并展开详情区，改为中止本次退全屏并维持全屏视频态。
 */
export function resolvePlayerPendingExitTimeoutAction(
  input: PlayerPendingExitTimeoutInput
): PlayerPendingExitTimeoutAction {
  if (input.pendingPopToStory) {
    return 'commit_exit';
  }
  const stillLandscape: boolean = Number.isFinite(input.winW) && Number.isFinite(input.winH) &&
    input.winW > 0 && input.winH > 0 && input.winW > input.winH;
  if (input.inBackgroundOrPip && stillLandscape && !input.isLargeScreen && !input.isMultiWindow) {
    return 'abort_keep_fullscreen';
  }
  return 'commit_exit';
}

/**
 * 判定全屏切换是否应先下发窗口旋转、待 windowSizeChange 送达目标朝向后再提交 UI：
 * - 同时覆盖「手动点按」与「重力感应触发（viaGravity=true, preserveOrientation=false）」两条尚待系统旋转的通道；
 * - 避免重力感应在系统尚未完成竖屏旋转（或 PiP/前台切换期 WMS 忽略旋转请求）时抢先在横屏窗口中挂载详情面板。
 */
export function resolvePlayerPendingOrientDeferMode(
  input: PlayerPendingOrientDeferInput
): PlayerPendingOrientDeferMode {
  if (input.preserveOrientation) {
    return 'none';
  }
  if (input.targetFullscreen && !input.isPortraitFullscreen && !input.isCurrentlyLandscape && input.willEnterLandscape) {
    return 'wait_landscape';
  }
  if (!input.targetFullscreen && input.isCurrentlyLandscape && input.willRestorePortrait) {
    return 'wait_portrait';
  }
  return 'none';
}

/**
 * 前台恢复（onForeground / onShown）与系统画中画落定（PiP STOPPED / 前台自动停窗）后的横竖屏与全屏态统一收口仲裁：
 * 1. 直板机/折叠外屏非多窗态下，横屏窗口（winW > winH）绝不允许停留在非全屏详情态：
 *    - 若为竖屏视频且 PiP 已落定，刷新竖屏锁定策略让系统旋回竖屏（restore_portrait_policy）；
 *    - 其余横屏窗口（含 PiP 仍悬浮于应用之上、或自动旋转已关闭的横屏视频）立即无旋转 IPC 收口至全屏视频态（enter_fullscreen_preserve）；
 * 2. 平板/折叠屏展开态（isLargeScreen）与自由多窗/分屏（isMultiWindow）严格保留横屏分栏与多窗详情布局；
 * 3. 若此前存在后台播完延后退全屏标记且当前仍在全屏且未恢复播放，于前台且 PiP 落定后执行干净退全屏（run_deferred_exit）；
 * 4. 维持全屏回到前台且 PiP 落定后，补同步沉浸黑底、状态栏隐藏、横向多窗状态与物理挖孔（sync_fullscreen_chrome）。
 */
export function resolvePlayerForegroundPipReconcile(
  input: PlayerForegroundPipReconcileInput
): PlayerForegroundPipReconcileAction {
  if (!input.pageActive || input.pageDisposed || input.popCommitted || input.appBackgrounded) {
    return 'noop';
  }
  const validSize: boolean = Number.isFinite(input.winW) && Number.isFinite(input.winH) &&
    input.winW > 0 && input.winH > 0;
  const isNowLandscape: boolean = validSize && input.winW > input.winH;
  const isStraightPhoneFullWindow: boolean = !input.isLargeScreen && !input.isMultiWindow;

  if (isStraightPhoneFullWindow && isNowLandscape && !input.isFullscreen) {
    if (input.hasBlockingModal) {
      return 'noop';
    }
    if (input.isPortraitVideo && !input.pipInFlight) {
      return 'restore_portrait_policy';
    }
    return 'enter_fullscreen_preserve';
  }

  if (input.pipInFlight) {
    return 'noop';
  }

  if (input.pendingExitFullscreenOnFgReturn && input.isFullscreen && !input.isPlaying) {
    return 'run_deferred_exit';
  }

  if (input.isFullscreen) {
    return 'sync_fullscreen_chrome';
  }

  return 'noop';
}
