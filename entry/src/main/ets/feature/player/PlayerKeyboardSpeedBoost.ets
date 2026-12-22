/**
 * 播放页键盘右方向键（→）长按 0.5 秒倍速播放纯状态机与按键去重工具：
 * - 短按（< 500ms 松开）：在 KeyType.Up 时触发常规快进 +5 秒，不破坏原有轻按快进体验；
 * - 长按（>= 500ms）：自动按当前设置的触屏长按倍速（PrefsStore.settings().longPressSpeed）启动临时倍速播放，
 *   期间忽略系统自动连发 KeyType.Down，松开 KeyType.Up 后自动恢复长按前原倍速（常规 1x 播放即恢复 1x）；
 * - 长按期间若用户使用鼠标点击顶部倍速胶囊「点击锁定」，立即切入 locked_held 态并锁定当前倍速，
 *   后续继续按住与松开右方向键均保持锁定态不回退、不误触发 +5 秒快进；
 * - 零 HarmonyOS SDK 依赖，全部边界由 Node 回归单测覆盖，定时器统一由宿主 PlayerSessionScope 托管。
 */

export const KEYBOARD_RIGHT_HOLD_DELAY_MS: number = 500;
export const KEYBOARD_RIGHT_SHORT_SEEK_MS: number = 5000;
export const KEYBOARD_RIGHT_DEFAULT_BOOST_SPEED: number = 2.0;
export const KEY_DEDUP_NO_TS_WINDOW_MS: number = 28;

export type KeyboardRightHoldPhase = 'idle' | 'holding' | 'boosting' | 'locked_held';

export type KeyboardRightKeyAction =
  | 'none'
  | 'arm_timer'
  | 'start_boost'
  | 'short_seek'
  | 'stop_restore'
  | 'release_locked'
  | 'cancelled_restore'
  | 'cancelled_idle';

export interface KeyboardRightKeyDecision {
  action: KeyboardRightKeyAction;
  consumed: boolean;
  cancelTimer: boolean;
}

export interface KeyboardRightHostBridge {
  isBlocked: () => boolean;
  isScreenLocked: () => boolean;
  canBoostNow: () => boolean;
  canSeekNow: () => boolean;
  scheduleHoldTimer: (seq: number, delayMs: number) => void;
  cancelHoldTimer: () => void;
  onScreenLockedHint: () => void;
  onShortSeek: (deltaMs: number) => void;
  onStartBoost: () => void;
  onStopRestore: () => void;
}

export interface KeyDedupState {
  lastType: number;
  lastCode: number;
  lastTs: number;
  lastAtMs: number;
}

export function createKeyDedupState(): KeyDedupState {
  return {
    lastType: -1,
    lastCode: -1,
    lastTs: -1,
    lastAtMs: 0
  };
}

/**
 * 跨叶锚点 / 播放页宿主 / 根容器与 onKeyPreIme -> onKeyEvent 的按键事件幂等去重：
 * 必须同时匹配 (evType, keyCode)，避免短促轻按（Down 与 Up 间隔 < 28ms 且无时间戳）误吞 KeyType.Up。
 */
export function checkAndRecordKeyEventDedup(
  state: KeyDedupState,
  evType: number,
  keyCode: number,
  evTs: number,
  nowMs: number
): boolean {
  if (evType === state.lastType && keyCode === state.lastCode) {
    if (evTs > 0 && evTs === state.lastTs) {
      return true;
    }
    if (evTs <= 0 && (nowMs - state.lastAtMs) < KEY_DEDUP_NO_TS_WINDOW_MS) {
      return true;
    }
  }
  state.lastType = evType;
  state.lastCode = keyCode;
  state.lastTs = evTs;
  state.lastAtMs = nowMs;
  return false;
}

/** 归一化触屏长按倍速配置值（兜底 2.0x）。 */
export function resolveKeyboardBoostSpeed(configuredLongPressSpeed: number): number {
  if (Number.isFinite(configuredLongPressSpeed) && configuredLongPressSpeed > 0.5 && configuredLongPressSpeed <= 8.0) {
    return configuredLongPressSpeed;
  }
  return KEYBOARD_RIGHT_DEFAULT_BOOST_SPEED;
}

/**
 * 计算键盘长按右方向键生效时的目标倍速：
 * - 若进入长按前已处于锁定倍速状态，保持当前已锁定倍速（与触屏长按保持一致）；
 * - 否则采用当前设置的触屏长按倍速（PrefsStore.settings().longPressSpeed）。
 */
export function resolveKeyboardBoostTargetSpeed(
  wasLocked: boolean,
  currentSpeed: number,
  configuredLongPressSpeed: number
): number {
  if (wasLocked && Number.isFinite(currentSpeed) && currentSpeed > 0.25 && currentSpeed <= 8.0) {
    return currentSpeed;
  }
  return resolveKeyboardBoostSpeed(configuredLongPressSpeed);
}

/**
 * 计算键盘长按倍速顶部胶囊距舞台顶边偏移（vp）：
 * 控制条展开时统一避让顶栏按钮行（含竖屏窄屏右上角 1080P/倍速 胶囊），防止鼠标点击「点击锁定」时与顶栏重叠误触。
 */
export function resolveKeyboardBoostHudTopPad(
  controlsVisible: boolean,
  isFullscreen: boolean,
  topControlsBarPadTop: number,
  hiddenTopPad: number
): number {
  if (controlsVisible) {
    return topControlsBarPadTop + (isFullscreen ? 48 : 42);
  }
  return hiddenTopPad;
}

export class KeyboardRightHoldController {
  readonly holdDelayMs: number;
  private phase: KeyboardRightHoldPhase = 'idle';
  private pressStartMs: number = 0;
  private holdSeq: number = 0;

  constructor(holdDelayMs: number = KEYBOARD_RIGHT_HOLD_DELAY_MS) {
    this.holdDelayMs = (Number.isFinite(holdDelayMs) && holdDelayMs >= 100)
      ? Math.round(holdDelayMs)
      : KEYBOARD_RIGHT_HOLD_DELAY_MS;
  }

  getPhase(): KeyboardRightHoldPhase {
    return this.phase;
  }

  getHoldSeq(): number {
    return this.holdSeq;
  }

  isActive(): boolean {
    return this.phase !== 'idle';
  }

  isHolding(): boolean {
    return this.phase === 'holding';
  }

  isBoosting(): boolean {
    return this.phase === 'boosting';
  }

  isLockedHeld(): boolean {
    return this.phase === 'locked_held';
  }

  onKeyDown(nowMs: number, canBoost: boolean, canSeek: boolean): KeyboardRightKeyDecision {
    if (this.phase === 'idle') {
      if (!canBoost) {
        if (canSeek) {
          return { action: 'short_seek', consumed: true, cancelTimer: false };
        }
        return { action: 'none', consumed: false, cancelTimer: false };
      }
      this.phase = 'holding';
      this.pressStartMs = nowMs;
      this.holdSeq += 1;
      return { action: 'arm_timer', consumed: true, cancelTimer: false };
    }

    if (this.phase === 'holding') {
      if (!canBoost) {
        this.phase = 'idle';
        this.pressStartMs = 0;
        this.holdSeq += 1;
        return { action: 'cancelled_idle', consumed: true, cancelTimer: true };
      }
      if ((nowMs - this.pressStartMs) >= this.holdDelayMs) {
        this.phase = 'boosting';
        return { action: 'start_boost', consumed: true, cancelTimer: true };
      }
      return { action: 'none', consumed: true, cancelTimer: false };
    }

    if (this.phase === 'boosting') {
      if (!canBoost) {
        this.phase = 'idle';
        this.pressStartMs = 0;
        this.holdSeq += 1;
        return { action: 'cancelled_restore', consumed: true, cancelTimer: true };
      }
      return { action: 'none', consumed: true, cancelTimer: false };
    }

    // locked_held: 忽略按住期间的系统自动连发 Down
    return { action: 'none', consumed: true, cancelTimer: false };
  }

  onHoldTimerFired(seq: number, canBoost: boolean): KeyboardRightKeyDecision {
    if (seq !== this.holdSeq || this.phase !== 'holding') {
      return { action: 'none', consumed: false, cancelTimer: false };
    }
    if (!canBoost) {
      this.phase = 'idle';
      this.pressStartMs = 0;
      this.holdSeq += 1;
      return { action: 'cancelled_idle', consumed: false, cancelTimer: false };
    }
    this.phase = 'boosting';
    return { action: 'start_boost', consumed: false, cancelTimer: false };
  }

  onKeyUp(allowShortSeek: boolean): KeyboardRightKeyDecision {
    if (this.phase === 'idle') {
      return { action: 'none', consumed: false, cancelTimer: false };
    }
    const prev: KeyboardRightHoldPhase = this.phase;
    this.phase = 'idle';
    this.pressStartMs = 0;
    this.holdSeq += 1;
    if (prev === 'holding') {
      return {
        action: allowShortSeek ? 'short_seek' : 'cancelled_idle',
        consumed: true,
        cancelTimer: true
      };
    }
    if (prev === 'boosting') {
      return { action: 'stop_restore', consumed: true, cancelTimer: true };
    }
    return { action: 'release_locked', consumed: true, cancelTimer: true };
  }

  /** 在键盘长按倍速期间由鼠标/触控点击锁定倍速时调用，后续松开右方向键将保持锁定态。 */
  lockWhileBoosting(): boolean {
    if (this.phase !== 'boosting') {
      return false;
    }
    this.phase = 'locked_held';
    return true;
  }

  /** 按住期间若用户手动切换了倍速（菜单或 ,/. 快捷键），吸收本次按键周期，避免松键时覆盖新倍速。 */
  absorbAsHandled(): boolean {
    if (this.phase === 'holding' || this.phase === 'boosting') {
      this.phase = 'locked_held';
      this.holdSeq += 1;
      return true;
    }
    return false;
  }

  /** 切后台/旋转/切视频/暂停/播完/锁屏/触屏手势抢占时强制中止在途长按态。 */
  cancel(): KeyboardRightKeyDecision {
    if (this.phase === 'idle') {
      return { action: 'none', consumed: false, cancelTimer: false };
    }
    const wasBoosting: boolean = this.phase === 'boosting';
    this.phase = 'idle';
    this.pressStartMs = 0;
    this.holdSeq += 1;
    return {
      action: wasBoosting ? 'cancelled_restore' : 'cancelled_idle',
      consumed: false,
      cancelTimer: true
    };
  }

  /**
   * 统一编排右方向键 Down/Up 事件（含去重、修饰键放行、弹窗/输入态放行、锁屏提示、定时起速与松手结算），
   * 供宿主在 onKeyPreIme 与 onKeyEvent 双阶段共享调用，返回 true 表示事件已消费。
   */
  handleKeyEvent(
    evTypeDown: boolean,
    evTypeUp: boolean,
    keyCode: number,
    rightKeyCode: number,
    hasAnyModifier: boolean,
    evTs: number,
    nowMs: number,
    dedup: KeyDedupState,
    host: KeyboardRightHostBridge
  ): boolean {
    if (keyCode !== rightKeyCode || (!evTypeDown && !evTypeUp)) {
      return false;
    }
    const normType: number = evTypeDown ? 0 : 1;

    if (evTypeUp) {
      if (!this.isActive()) {
        return false;
      }
      if (checkAndRecordKeyEventDedup(dedup, normType, keyCode, evTs, nowMs)) {
        return true;
      }
      const allowShortSeek: boolean = !host.isBlocked() && !host.isScreenLocked();
      const dec: KeyboardRightKeyDecision = this.onKeyUp(allowShortSeek);
      if (dec.cancelTimer) {
        host.cancelHoldTimer();
      }
      if (dec.action === 'short_seek') {
        host.onShortSeek(KEYBOARD_RIGHT_SHORT_SEEK_MS);
      } else if (dec.action === 'stop_restore') {
        host.onStopRestore();
      }
      return dec.consumed;
    }

    if (hasAnyModifier || host.isBlocked()) {
      return false;
    }
    if (checkAndRecordKeyEventDedup(dedup, normType, keyCode, evTs, nowMs)) {
      return true;
    }
    if (host.isScreenLocked()) {
      host.onScreenLockedHint();
      return true;
    }
    const dec: KeyboardRightKeyDecision = this.onKeyDown(nowMs, host.canBoostNow(), host.canSeekNow());
    if (dec.cancelTimer) {
      host.cancelHoldTimer();
    }
    if (dec.action === 'arm_timer') {
      host.scheduleHoldTimer(this.getHoldSeq(), this.holdDelayMs);
    } else if (dec.action === 'start_boost') {
      host.onStartBoost();
    } else if (dec.action === 'short_seek') {
      host.onShortSeek(KEYBOARD_RIGHT_SHORT_SEEK_MS);
    } else if (dec.action === 'cancelled_restore') {
      host.onStopRestore();
    }
    return dec.consumed;
  }
}
