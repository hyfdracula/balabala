/**
 * 主窗口多窗状态（悬浮窗 / 分屏 / 桌面最大化）事件驱动缓存器（零 HarmonyOS SDK 依赖，供 SafeArea 与回归单测复用）：
 * - 消除构建期或手势/动画期间高频调用 `win.getWindowStatus()` 触发的数千次主线程同步 Binder IPC（`WMSPc: OnGetWindowStatus`）；
 * - 仅在窗口绑定初始化、未成功订阅 `windowStatusChange` 或显式失效时才允许同步回查，命中缓存后严格 O(1) 返回。
 */
export class WindowStatusCache {
  private ready: boolean = false;
  private bound: boolean = false;
  private multiWindow: boolean = false;

  isReady(): boolean {
    return this.ready;
  }

  isEventBound(): boolean {
    return this.bound;
  }

  isMultiWindow(): boolean {
    return this.multiWindow;
  }

  /** 判断当前读取是否可直接命中内存缓存（无需跨进程调用 getWindowStatus） */
  canUseCached(sameMainWindow: boolean): boolean {
    return sameMainWindow && this.ready;
  }

  /** 是否需要在安全区刷新兜底中补查一次窗口状态（事件监听成功绑定后无需重复同步 IPC） */
  needsFallbackRefresh(): boolean {
    return !this.ready || !this.bound;
  }

  seed(isMultiWindow: boolean): void {
    this.multiWindow = isMultiWindow;
    this.ready = true;
  }

  markEventBound(bound: boolean): void {
    this.bound = bound;
  }

  updateFromEvent(isMultiWindow: boolean): void {
    this.multiWindow = isMultiWindow;
    this.ready = true;
  }

  reset(): void {
    this.ready = false;
    this.bound = false;
    this.multiWindow = false;
  }
}

/**
 * 判定窗口状态枚举值是否属于系统接管方向的多窗模式（FLOATING / SPLIT_SCREEN / MAXIMIZE）。
 */
export function isMultiWindowStatusCode(
  status: number,
  floatingCode: number,
  splitScreenCode: number,
  maximizeCode: number
): boolean {
  return status === floatingCode || status === splitScreenCode || status === maximizeCode;
}
