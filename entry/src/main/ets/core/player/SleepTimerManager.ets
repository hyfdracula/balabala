/**
 * 全站统一睡眠定时 / 自动停止播放运行时引擎（单实例）：
 * - 零向上循环依赖：仅依赖 SleepTimerRules / StorageKeys / Toast / Haptics，核心播放器与各页面按需注册停播回调；
 * - 跨页面持久化存活：切入应用内悬浮小窗、跳转竖屏连刷、转入听音乐页、切换分集或退入后台均持续准确计时；
 * - 双重防漂移校准：以绝对系统截止时间戳计算剩余秒数，除 1s 定时刷新外，由 AvPlayerController 后台播控心跳与
 *   EntryAbility.onForeground() 双通道即时核对，确保息屏听视频/后台播放也能按时停播。
 */

import { Haptics } from '../../common/Haptics';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import {
  SLEEP_TIMER_AFTER_CURRENT,
  SLEEP_TIMER_EXTEND_MINUTES,
  SLEEP_TIMER_OFF,
  SleepExtendResult,
  computeExtendedSleepState,
  computeSleepDeadlineMs,
  computeSleepRemainSec,
  formatSleepSetToast,
  hasSleepDeadlineExpired,
  normalizeSleepTimerMinutes,
  shouldConsumeAfterCurrentStop
} from './SleepTimerRules';

export class SleepTimerManager {
  private static inst: SleepTimerManager | null = null;

  private modeMin: number = SLEEP_TIMER_OFF;
  private deadlineEpochMs: number = 0;
  private remainSec: number = 0;
  private tickTimer: number = -1;
  private lastThrottleCheckMs: number = 0;
  private readonly stopHandlers: Map<string, () => void> = new Map<string, () => void>();

  private constructor() {
    this.syncAppStorage();
  }

  static shared(): SleepTimerManager {
    if (SleepTimerManager.inst === null) {
      SleepTimerManager.inst = new SleepTimerManager();
    }
    return SleepTimerManager.inst;
  }

  getModeMin(): number {
    return this.modeMin;
  }

  getRemainSec(): number {
    return this.remainSec;
  }

  getDeadlineEpochMs(): number {
    return this.deadlineEpochMs;
  }

  isActive(): boolean {
    return this.modeMin !== SLEEP_TIMER_OFF;
  }

  /** 注册停播回调（返回配对注销函数，页面须在 aboutToDisappear 调用防泄漏） */
  registerStopHandler(id: string, handler: () => void): () => void {
    this.stopHandlers.set(id, handler);
    return () => {
      const cur: (() => void) | undefined = this.stopHandlers.get(id);
      if (cur === handler) {
        this.stopHandlers.delete(id);
      }
    };
  }

  unregisterStopHandler(id: string): void {
    this.stopHandlers.delete(id);
  }

  /** 设定定时停止（0 关闭 / -1 播完当前 / 1~1440 分钟） */
  setTimer(minutes: number, isLive: boolean = false, isAudio: boolean = false, silent: boolean = false): number {
    const normalized: number = normalizeSleepTimerMinutes(minutes, isLive);
    this.stopTickInterval();
    this.modeMin = normalized;
    if (normalized === SLEEP_TIMER_OFF) {
      this.deadlineEpochMs = 0;
      this.remainSec = 0;
      this.syncAppStorage();
      if (!silent) {
        Haptics.tick();
        Toast.info(formatSleepSetToast(SLEEP_TIMER_OFF, isAudio));
      }
      return normalized;
    }
    if (normalized === SLEEP_TIMER_AFTER_CURRENT) {
      this.deadlineEpochMs = 0;
      this.remainSec = 0;
      this.syncAppStorage();
      if (!silent) {
        Haptics.tick();
        Toast.ok(formatSleepSetToast(SLEEP_TIMER_AFTER_CURRENT, isAudio));
      }
      return normalized;
    }
    const nowMs: number = Date.now();
    this.deadlineEpochMs = computeSleepDeadlineMs(normalized, nowMs);
    this.remainSec = computeSleepRemainSec(this.deadlineEpochMs, nowMs);
    this.syncAppStorage();
    this.startTickInterval();
    if (!silent) {
      Haptics.tick();
      Toast.ok(formatSleepSetToast(normalized, isAudio));
    }
    return normalized;
  }

  /** 在当前倒计时基础上延长指定分钟数（默认 +10 分钟） */
  extendByMinutes(addMinutes: number = SLEEP_TIMER_EXTEND_MINUTES, silent: boolean = false): boolean {
    const nowMs: number = Date.now();
    const res: SleepExtendResult = computeExtendedSleepState(
      this.modeMin,
      this.deadlineEpochMs,
      addMinutes,
      nowMs
    );
    if (res.addedMinutes <= 0) {
      if (!silent) {
        Toast.info('已达最大定时上限（24 小时）');
      }
      return false;
    }
    this.stopTickInterval();
    this.modeMin = res.modeMin;
    this.deadlineEpochMs = res.deadlineEpochMs;
    this.remainSec = res.remainSec;
    this.syncAppStorage();
    this.startTickInterval();
    if (!silent) {
      Haptics.tick();
      Toast.ok('定时已延长 ' + String(res.addedMinutes) + ' 分钟');
    }
    return true;
  }

  /** 关闭当前定时 */
  cancel(silent: boolean = false): void {
    this.setTimer(SLEEP_TIMER_OFF, false, false, silent);
  }

  /**
   * 当视频 / Story / 小窗 / 音频曲目播完时调用：
   * 若处于「播完当前后停止」模式，则消费本次定时并通知调用方停止连播/循环。
   */
  consumeAfterCurrentStop(isLive: boolean = false, isAudio: boolean = false): boolean {
    if (!shouldConsumeAfterCurrentStop(this.modeMin, isLive)) {
      return false;
    }
    this.stopTickInterval();
    this.modeMin = SLEEP_TIMER_OFF;
    this.deadlineEpochMs = 0;
    this.remainSec = 0;
    this.syncAppStorage();
    Toast.playerInfo(isAudio ? '定时停止：当前曲目已播完，已停止连播' : '定时停止：当前视频已播完，已停止连播');
    return true;
  }

  /** 立即按系统当前真实时间核对截止时间（用于前台恢复、页面显示或定时回调） */
  reconcileNow(): boolean {
    if (this.modeMin <= 0 || this.deadlineEpochMs <= 0) {
      return false;
    }
    const nowMs: number = Date.now();
    if (hasSleepDeadlineExpired(this.modeMin, this.deadlineEpochMs, nowMs)) {
      this.triggerExpiryStop();
      return true;
    }
    const nextRemain: number = computeSleepRemainSec(this.deadlineEpochMs, nowMs);
    if (nextRemain !== this.remainSec) {
      this.remainSec = nextRemain;
      this.syncAppStorage();
    }
    if (this.tickTimer < 0) {
      this.startTickInterval();
    }
    return false;
  }

  /** 供 AvPlayerController 在播放 timeUpdate（含后台音频播放）中轻量触发的节流校准（<=1Hz） */
  checkDeadlineThrottled(): void {
    if (this.modeMin <= 0 || this.deadlineEpochMs <= 0) {
      return;
    }
    const nowMs: number = Date.now();
    if (nowMs - this.lastThrottleCheckMs < 900 && nowMs < this.deadlineEpochMs) {
      return;
    }
    this.lastThrottleCheckMs = nowMs;
    this.reconcileNow();
  }

  /** Ability 销毁时释放定时器与回调引用 */
  dispose(): void {
    this.stopTickInterval();
    this.modeMin = SLEEP_TIMER_OFF;
    this.deadlineEpochMs = 0;
    this.remainSec = 0;
    this.stopHandlers.clear();
    this.syncAppStorage();
  }

  private startTickInterval(): void {
    this.stopTickInterval();
    this.tickTimer = setInterval(() => {
      this.reconcileNow();
    }, 1000);
  }

  private stopTickInterval(): void {
    if (this.tickTimer >= 0) {
      clearInterval(this.tickTimer);
      this.tickTimer = -1;
    }
  }

  private triggerExpiryStop(): void {
    this.stopTickInterval();
    this.modeMin = SLEEP_TIMER_OFF;
    this.deadlineEpochMs = 0;
    this.remainSec = 0;
    this.syncAppStorage();

    Toast.playerInfo('定时时间已到，已自动停止播放');
    const handlers: Array<() => void> = [];
    this.stopHandlers.forEach((fn: () => void) => {
      handlers.push(fn);
    });
    for (let i = 0; i < handlers.length; i++) {
      try {
        handlers[i]();
      } catch (_e) {
      }
    }
  }

  private syncAppStorage(): void {
    AppStorage.setOrCreate(StorageKeys.SLEEP_TIMER_MODE, this.modeMin);
    AppStorage.setOrCreate(StorageKeys.SLEEP_TIMER_REMAIN_SEC, this.remainSec);
    AppStorage.setOrCreate(StorageKeys.SLEEP_TIMER_DEADLINE_MS, this.deadlineEpochMs);
    // 向后兼容「听」页面与音频小条已绑定的 StorageLink 键
    AppStorage.setOrCreate(StorageKeys.AUDIO_SLEEP_MODE, this.modeMin);
    AppStorage.setOrCreate(StorageKeys.AUDIO_SLEEP_REMAIN_SEC, this.remainSec);
  }
}
