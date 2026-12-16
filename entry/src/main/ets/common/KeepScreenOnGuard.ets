/**
 * 窗口屏幕常亮引用计数与单飞归并协调器（零 HarmonyOS SDK 依赖，支持 Node 回归单测）：
 * - 通过多业务 token（播放页 / Story / 直播 / 应用内小窗）独立引用计数决定窗口是否需要常亮；
 * - 单飞串行归并（Single-Flight Coalescing）彻底消除快速切页/接力切换时的 `leave -> enter`
 *   或 `enter -> leave` 异步竞态，保证 `setWindowKeepScreenOn` 严格按序收敛至最新 token 状态。
 */
export class KeepScreenOnCoordinator {
  private readonly tokens: Set<string> = new Set<string>();
  private applied: boolean = false;
  private draining: boolean = false;
  private pendingForce: boolean = false;
  private epoch: number = 0;
  private activeDrain: Promise<void> | null = null;

  enter(token: string): void {
    if (token !== '') {
      this.tokens.add(token);
    }
  }

  leave(token: string): void {
    if (token !== '') {
      this.tokens.delete(token);
    }
  }

  wantOn(): boolean {
    return this.tokens.size > 0;
  }

  tokenCount(): number {
    return this.tokens.size;
  }

  isApplied(): boolean {
    return this.applied;
  }

  /** 窗口实例变更时重置已应用态并隔离旧窗口在途请求，保留当前活跃 token 供新窗口重刷 */
  markWindowChanged(): void {
    this.epoch += 1;
    this.applied = false;
    this.draining = false;
    this.pendingForce = false;
    this.activeDrain = null;
  }

  /** 窗口卸载时清空所有 token 与运行态 */
  reset(): void {
    this.epoch += 1;
    this.tokens.clear();
    this.applied = false;
    this.draining = false;
    this.pendingForce = false;
    this.activeDrain = null;
  }

  sync(applyFn: (wantOn: boolean) => Promise<void>, force: boolean = false): Promise<void> {
    if (force) {
      this.pendingForce = true;
    }
    if (this.draining && this.activeDrain !== null) {
      return this.activeDrain;
    }
    const wantNow: boolean = this.tokens.size > 0;
    if (!this.pendingForce && wantNow === this.applied) {
      return Promise.resolve();
    }
    this.draining = true;
    const myEpoch: number = this.epoch;
    const run = async (): Promise<void> => {
      try {
        while (this.epoch === myEpoch) {
          const want: boolean = this.tokens.size > 0;
          const mustApply: boolean = this.pendingForce || want !== this.applied;
          if (!mustApply) {
            break;
          }
          this.pendingForce = false;
          try {
            await applyFn(want);
            if (this.epoch === myEpoch) {
              this.applied = want;
            }
          } catch (_e) {
            break;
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
