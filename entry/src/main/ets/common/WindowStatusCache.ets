/**
 * 主窗口多窗状态（悬浮窗 / 分屏 / 桌面最大化 / 自由窗口模式）事件驱动缓存器（零 HarmonyOS SDK 依赖，供 SafeArea 与回归单测复用）：
 * - 消除构建期或手势/动画期间高频调用 `win.getWindowStatus()` / `win.isInFreeWindowMode()` 触发的主线程同步 Binder IPC；
 * - 仅在窗口绑定初始化、未成功订阅事件或显式失效时才允许同步回查，命中缓存后严格 O(1) 返回；
 * - 细粒度区分 `FLOATING` / `SPLIT_SCREEN` / `MAXIMIZE` / `freeWindowMode`，供平板与大屏悬浮窗比例保护决策使用（#807）。
 */
export class WindowStatusCache {
  private ready: boolean = false;
  private bound: boolean = false;
  private multiWindow: boolean = false;
  private floating: boolean = false;
  private splitScreen: boolean = false;
  private maximized: boolean = false;
  private freeWindowReady: boolean = false;
  private freeWindowBound: boolean = false;
  private freeWindowMode: boolean = false;

  isReady(): boolean {
    return this.ready;
  }

  isEventBound(): boolean {
    return this.bound;
  }

  isMultiWindow(): boolean {
    return this.multiWindow;
  }

  isFloating(): boolean {
    return this.floating;
  }

  isSplitScreen(): boolean {
    return this.splitScreen;
  }

  isMaximized(): boolean {
    return this.maximized;
  }

  isFreeWindowReady(): boolean {
    return this.freeWindowReady;
  }

  isFreeWindowEventBound(): boolean {
    return this.freeWindowBound;
  }

  isFreeWindowMode(): boolean {
    return this.freeWindowMode;
  }

  /** 判断当前读取是否可直接命中内存缓存（无需跨进程调用 getWindowStatus） */
  canUseCached(sameMainWindow: boolean): boolean {
    return sameMainWindow && this.ready;
  }

  /** 判断自由窗口模式读取是否可直接命中内存缓存（无需跨进程调用 isInFreeWindowMode） */
  canUseCachedFreeWindow(sameMainWindow: boolean): boolean {
    return sameMainWindow && this.freeWindowReady;
  }

  /** 是否需要在安全区刷新兜底中补查一次窗口状态（事件监听成功绑定后无需重复同步 IPC） */
  needsFallbackRefresh(): boolean {
    return !this.ready || !this.bound;
  }

  needsFreeWindowFallbackRefresh(): boolean {
    return !this.freeWindowReady || !this.freeWindowBound;
  }

  seed(isMultiWindow: boolean): void {
    this.multiWindow = isMultiWindow;
    if (!isMultiWindow) {
      this.floating = false;
      this.splitScreen = false;
      this.maximized = false;
    }
    this.ready = true;
  }

  seedStatus(
    status: number,
    floatingCode: number,
    splitScreenCode: number,
    maximizeCode: number
  ): void {
    this.floating = status === floatingCode;
    this.splitScreen = status === splitScreenCode;
    this.maximized = status === maximizeCode;
    this.multiWindow = this.floating || this.splitScreen || this.maximized;
    this.ready = true;
  }

  markEventBound(bound: boolean): void {
    this.bound = bound;
  }

  updateFromEvent(isMultiWindow: boolean): void {
    this.multiWindow = isMultiWindow;
    if (!isMultiWindow) {
      this.floating = false;
      this.splitScreen = false;
      this.maximized = false;
    }
    this.ready = true;
  }

  updateStatusFromEvent(
    status: number,
    floatingCode: number,
    splitScreenCode: number,
    maximizeCode: number
  ): void {
    this.seedStatus(status, floatingCode, splitScreenCode, maximizeCode);
  }

  seedFreeWindowMode(isFreeWindow: boolean): void {
    this.freeWindowMode = isFreeWindow;
    this.freeWindowReady = true;
  }

  markFreeWindowEventBound(bound: boolean): void {
    this.freeWindowBound = bound;
  }

  updateFreeWindowModeFromEvent(isFreeWindow: boolean): void {
    this.freeWindowMode = isFreeWindow;
    this.freeWindowReady = true;
  }

  reset(): void {
    this.ready = false;
    this.bound = false;
    this.multiWindow = false;
    this.floating = false;
    this.splitScreen = false;
    this.maximized = false;
    this.freeWindowReady = false;
    this.freeWindowBound = false;
    this.freeWindowMode = false;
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
