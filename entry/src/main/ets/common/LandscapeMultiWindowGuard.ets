/**
 * 鸿蒙智慧多窗横向悬浮窗（横屏小窗）纯逻辑决策与单飞归并协调器（零 SDK 依赖，支持 Node 回归单测）：
 * - 配合 `module.json5` 中的 `preferMultiWindowOrientation: "landscape_auto"`，
 *   仅在横屏全屏播放时开启 `enableLandscapeMultiWindow()`，在退出全屏、竖屏视频全屏或离开播放页时关闭 `disableLandscapeMultiWindow()`；
 * - 单飞串行归并（Single-Flight Coalescing）消除快速连点全屏/退全屏或切集时的异步竞态，确保窗口管理器状态严格收敛至最新意图。
 */
export function shouldEnableLandscapeMultiWindow(
  fullscreen: boolean,
  portraitFullscreen: boolean
): boolean {
  return fullscreen && !portraitFullscreen;
}

export class LandscapeMultiWindowCoordinator {
  private desired: boolean = false;
  private applied: boolean = false;
  private draining: boolean = false;
  private pendingForce: boolean = false;
  private epoch: number = 0;
  private activeDrain: Promise<void> | null = null;

  wantEnabled(): boolean {
    return this.desired;
  }

  isApplied(): boolean {
    return this.applied;
  }

  setDesired(want: boolean): void {
    this.desired = want;
  }

  /** 窗口实例变更时重置已应用态并隔离旧窗口在途请求，保留当前意图供新窗口重刷 */
  markWindowChanged(): void {
    this.epoch += 1;
    this.applied = false;
    this.draining = false;
    this.pendingForce = false;
    this.activeDrain = null;
  }

  /** 窗口卸载时清空目标意图与运行态 */
  reset(): void {
    this.epoch += 1;
    this.desired = false;
    this.applied = false;
    this.draining = false;
    this.pendingForce = false;
    this.activeDrain = null;
  }

  sync(applyFn: (wantEnabled: boolean) => Promise<boolean>, force: boolean = false): Promise<void> {
    if (force) {
      this.pendingForce = true;
    }
    if (this.draining && this.activeDrain !== null) {
      return this.activeDrain;
    }
    if (!this.pendingForce && this.desired === this.applied) {
      return Promise.resolve();
    }
    this.draining = true;
    const myEpoch: number = this.epoch;
    const run = async (): Promise<void> => {
      try {
        while (this.epoch === myEpoch) {
          const want: boolean = this.desired;
          const mustApply: boolean = this.pendingForce || want !== this.applied;
          if (!mustApply) {
            break;
          }
          this.pendingForce = false;
          let ok: boolean = false;
          try {
            ok = await applyFn(want);
          } catch (_e) {
            ok = false;
          }
          if (!ok) {
            break;
          }
          if (this.epoch === myEpoch) {
            this.applied = want;
          }
        }
      } finally {
        if (this.epoch === myEpoch) {
          this.draining = false;
          this.activeDrain = null;
        }
      }
    };
    this.activeDrain = run();
    return this.activeDrain;
  }
}
