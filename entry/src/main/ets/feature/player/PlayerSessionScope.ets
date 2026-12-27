/**
 * PlayerSessionScope: unified AbortToken / session generation + named TimerBag for PlayerPage.
 *
 * Keeps two isolated timer lifecycles:
 * - pageTimers: survives in-place video switches, cleared atomically on dispose() (aboutToDisappear).
 * - sessionTimers: cleared atomically on every nextSession() (video / bangumi / live switch) AND on dispose().
 *
 * Pure ArkTS with zero HarmonyOS SDK imports so every invariant is covered by Node regression tests.
 */

export interface TimerScheduler {
  scheduleTimeout(fn: () => void, delayMs: number): number;
  cancelTimeout(id: number): void;
  scheduleInterval(fn: () => void, intervalMs: number): number;
  cancelInterval(id: number): void;
}

class DefaultTimerScheduler implements TimerScheduler {
  scheduleTimeout(fn: () => void, delayMs: number): number {
    return setTimeout(fn, delayMs);
  }

  cancelTimeout(id: number): void {
    clearTimeout(id);
  }

  scheduleInterval(fn: () => void, intervalMs: number): number {
    return setInterval(fn, intervalMs);
  }

  cancelInterval(id: number): void {
    clearInterval(id);
  }
}

class TimerEntry {
  id: number;
  isInterval: boolean;

  constructor(id: number, isInterval: boolean) {
    this.id = id;
    this.isInterval = isInterval;
  }
}

export class TimerBag {
  private readonly scheduler: TimerScheduler;
  private readonly entries: Map<string, TimerEntry> = new Map<string, TimerEntry>();
  private disposed: boolean = false;

  constructor(scheduler?: TimerScheduler) {
    this.scheduler = scheduler !== undefined ? scheduler : new DefaultTimerScheduler();
  }

  has(key: string): boolean {
    return this.entries.has(key);
  }

  activeCount(): number {
    return this.entries.size;
  }

  isDisposed(): boolean {
    return this.disposed;
  }

  schedule(key: string, delayMs: number, fn: () => void): void {
    if (this.disposed) {
      return;
    }
    this.cancel(key);
    const delay: number = delayMs > 0 ? delayMs : 0;
    const entry: TimerEntry = new TimerEntry(-1, false);
    this.entries.set(key, entry);
    const id: number = this.scheduler.scheduleTimeout(() => {
      const current: TimerEntry | undefined = this.entries.get(key);
      if (current !== entry) {
        return;
      }
      this.entries.delete(key);
      if (this.disposed) {
        return;
      }
      fn();
    }, delay);
    entry.id = id;
  }

  scheduleInterval(key: string, intervalMs: number, fn: () => void): void {
    if (this.disposed) {
      return;
    }
    this.cancel(key);
    const interval: number = intervalMs > 0 ? intervalMs : 1;
    const entry: TimerEntry = new TimerEntry(-1, true);
    this.entries.set(key, entry);
    const id: number = this.scheduler.scheduleInterval(() => {
      const current: TimerEntry | undefined = this.entries.get(key);
      if (current !== entry || this.disposed) {
        return;
      }
      fn();
    }, interval);
    entry.id = id;
  }

  cancel(key: string): void {
    const existing: TimerEntry | undefined = this.entries.get(key);
    if (existing === undefined) {
      return;
    }
    this.entries.delete(key);
    if (existing.id >= 0) {
      if (existing.isInterval) {
        this.scheduler.cancelInterval(existing.id);
      } else {
        this.scheduler.cancelTimeout(existing.id);
      }
    }
  }

  cancelPrefix(prefix: string): void {
    const keys: string[] = [];
    this.entries.forEach((_v: TimerEntry, k: string) => {
      if (k.startsWith(prefix)) {
        keys.push(k);
      }
    });
    for (let i = 0; i < keys.length; i++) {
      this.cancel(keys[i]);
    }
  }

  clearAll(): void {
    const entriesToCancel: TimerEntry[] = [];
    this.entries.forEach((v: TimerEntry) => {
      entriesToCancel.push(v);
    });
    this.entries.clear();
    for (let i = 0; i < entriesToCancel.length; i++) {
      const e: TimerEntry = entriesToCancel[i];
      if (e.id >= 0) {
        if (e.isInterval) {
          this.scheduler.cancelInterval(e.id);
        } else {
          this.scheduler.cancelTimeout(e.id);
        }
      }
    }
  }

  dispose(): void {
    this.disposed = true;
    this.clearAll();
  }
}

export class PlayerSessionScope {
  private readonly pageTimers: TimerBag;
  private readonly sessionTimers: TimerBag;
  private currentSessionSeq: number = 0;
  private disposed: boolean = false;

  constructor(scheduler?: TimerScheduler) {
    this.pageTimers = new TimerBag(scheduler);
    this.sessionTimers = new TimerBag(scheduler);
  }

  get sessionSeq(): number {
    return this.currentSessionSeq;
  }

  isDisposed(): boolean {
    return this.disposed;
  }

  isAlive(): boolean {
    return !this.disposed;
  }

  isCurrent(seq: number): boolean {
    return !this.disposed && seq === this.currentSessionSeq;
  }

  /** Advance to a new playback session and cancel all timers bound to the previous session. */
  nextSession(): number {
    this.currentSessionSeq += 1;
    this.sessionTimers.clearAll();
    return this.currentSessionSeq;
  }

  /** Schedule a page-lifetime timeout; auto-cancels prior timer of the same key and drops after dispose(). */
  schedulePage(key: string, delayMs: number, fn: () => void): void {
    if (this.disposed) {
      return;
    }
    this.pageTimers.schedule(key, delayMs, () => {
      if (this.disposed) {
        return;
      }
      fn();
    });
  }

  /** Schedule a page-lifetime interval; auto-cancels prior timer of the same key and drops after dispose(). */
  schedulePageInterval(key: string, intervalMs: number, fn: () => void): void {
    if (this.disposed) {
      return;
    }
    this.pageTimers.scheduleInterval(key, intervalMs, () => {
      if (this.disposed) {
        this.pageTimers.cancel(key);
        return;
      }
      fn();
    });
  }

  /** Schedule a session-lifetime timeout; auto-cancels on nextSession() or dispose(). */
  scheduleSession(key: string, delayMs: number, fn: () => void): void {
    if (this.disposed) {
      return;
    }
    const expectedSeq: number = this.currentSessionSeq;
    this.sessionTimers.schedule(key, delayMs, () => {
      if (this.disposed || expectedSeq !== this.currentSessionSeq) {
        return;
      }
      fn();
    });
  }

  scheduleSessionInterval(key: string, intervalMs: number, fn: () => void): void {
    if (this.disposed) {
      return;
    }
    const expectedSeq: number = this.currentSessionSeq;
    this.sessionTimers.scheduleInterval(key, intervalMs, () => {
      if (this.disposed || expectedSeq !== this.currentSessionSeq) {
        this.sessionTimers.cancel(key);
        return;
      }
      fn();
    });
  }

  cancelPage(key: string): void {
    this.pageTimers.cancel(key);
  }

  cancelPagePrefix(prefix: string): void {
    this.pageTimers.cancelPrefix(prefix);
  }

  cancelSession(key: string): void {
    this.sessionTimers.cancel(key);
  }

  cancelSessionPrefix(prefix: string): void {
    this.sessionTimers.cancelPrefix(prefix);
  }

  hasPageTimer(key: string): boolean {
    return this.pageTimers.has(key);
  }

  hasSessionTimer(key: string): boolean {
    return this.sessionTimers.has(key);
  }

  activePageTimerCount(): number {
    return this.pageTimers.activeCount();
  }

  activeSessionTimerCount(): number {
    return this.sessionTimers.activeCount();
  }

  /**
   * Schedule detached post-teardown work (e.g. staggered native AvPlayer release or Home cache wakeup after page exit)
   * that intentionally survives `dispose()` while keeping host pages free of raw timer calls.
   */
  static scheduleDetached(delayMs: number, fn: () => void): void {
    const safeDelay: number = Number.isFinite(delayMs) && delayMs > 0 ? Math.floor(delayMs) : 0;
    setTimeout(fn, safeDelay);
  }

  /** Permanently dispose the scope on aboutToDisappear: invalidates every seq token and clears all timers. */
  dispose(): void {
    this.disposed = true;
    this.currentSessionSeq += 1;
    this.sessionTimers.dispose();
    this.pageTimers.dispose();
  }
}
