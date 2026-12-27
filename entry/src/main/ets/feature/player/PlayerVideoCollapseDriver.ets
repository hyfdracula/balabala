import displaySync from '@ohos.graphics.displaySync';
import { Motion } from '../../common/Motion';
import { VideoCollapseFrameCoalescer } from './PlayerVideoCollapseRules';

/**
 * 评论区视频收起/展开 120Hz VSync 驱动与 LTPO 帧率投票器：
 * - 在手指拖拽期间（评论列表 `onWillScroll` 返回 `{ offsetRemain: 0 }` 时系统不再为滚动投票 120Hz）
 *   通过 `displaySync` 主动申请 `{ expected: 120, min: 90, max: 120 }` 高刷窗口，消除 LTPO 跌回 60Hz 产生的明显掉帧感；
 * - 将 240Hz~300Hz 触控采样合批至每 VSync 仅提交 1 次最新进度，避免单帧多次写入 `@State` 引起冗余 ArkUI 脏更新；
 * - 同时提供单帧预热调度 `scheduleNextFrame`，让空闲态首次切入合成层与 `animateTo` 错开 1 帧，杜绝同帧双次 `FlushBuild`；
 * - 严格按需启停并在 `dispose()` 彻底解绑，静息态零功耗、零监听残留。
 */
export class PlayerVideoCollapseDriver {
  private readonly coalescer: VideoCollapseFrameCoalescer = new VideoCollapseFrameCoalescer();
  private dragSync: displaySync.DisplaySync | null = null;
  private dragCallback: ((progress: number) => void) | null = null;
  private dragFrameListener: ((info: displaySync.IntervalInfo) => void) | null = null;
  private dragRunning: boolean = false;

  private nextFrameSync: displaySync.DisplaySync | null = null;
  private nextFrameListener: ((info: displaySync.IntervalInfo) => void) | null = null;
  private nextFramePendingCb: (() => void) | null = null;

  startDrag(initialProgress: number, onApplyProgress: (progress: number) => void): void {
    this.cancelNextFrame();
    this.coalescer.reset(initialProgress);
    this.dragCallback = onApplyProgress;
    if (this.dragRunning) {
      return;
    }
    try {
      const sync: displaySync.DisplaySync = displaySync.create();
      sync.setExpectedFrameRateRange(Motion.highPriorityFrameRate());
      const listener = (_info: displaySync.IntervalInfo): void => {
        const nextP: number | null = this.coalescer.drain();
        if (nextP !== null && this.dragCallback !== null) {
          this.dragCallback(nextP);
        }
      };
      sync.on('frame', listener);
      sync.start();
      this.dragSync = sync;
      this.dragFrameListener = listener;
      this.dragRunning = true;
    } catch (_e) {
      this.stopDragSyncOnly();
    }
  }

  /**
   * 投递拖拽进度：
   * - `immediate = true`（起手首帧或需即时对齐）立即提交并标记已刷；
   * - 其余高频 TouchMove 交由 120Hz DisplaySync 每帧合批提交（若 DisplaySync 不可用则无缝回退同步提交）。
   */
  pushDragProgress(progress: number, immediate: boolean, onApplyProgress: (progress: number) => void): void {
    if (immediate || !this.dragRunning) {
      if (this.coalescer.queue(progress)) {
        const flushed: number | null = this.coalescer.drain();
        if (flushed !== null) {
          onApplyProgress(flushed);
        }
      }
      return;
    }
    this.dragCallback = onApplyProgress;
    this.coalescer.queue(progress);
  }

  /** 抬手/交接前立即冲刷最后 1 帧挂起进度并停止 120Hz DisplaySync 投票。 */
  flushAndStopDrag(onApplyProgress?: (progress: number) => void): void {
    const tail: number | null = this.coalescer.drain();
    const cb: ((progress: number) => void) | null = onApplyProgress !== undefined ? onApplyProgress : this.dragCallback;
    this.stopDragSyncOnly();
    this.dragCallback = null;
    if (tail !== null && cb !== null) {
      cb(tail);
    }
  }

  stopDrag(): void {
    this.stopDragSyncOnly();
    this.dragCallback = null;
    this.coalescer.reset();
  }

  isDragRunning(): boolean {
    return this.dragRunning;
  }

  /**
   * 在下 1 个 VSync 帧回调（供空闲态首次切入合成态后启动 `animateTo`，避免与 0ms 布局切换同帧竞争双次 FlushBuild）；
   * 若 DisplaySync 不可用则同步执行兜底。
   */
  scheduleNextFrame(callback: () => void): void {
    this.cancelNextFrame();
    this.nextFramePendingCb = callback;
    try {
      const sync: displaySync.DisplaySync = displaySync.create();
      sync.setExpectedFrameRateRange(Motion.highPriorityFrameRate());
      const listener = (_info: displaySync.IntervalInfo): void => {
        const run: (() => void) | null = this.nextFramePendingCb;
        this.cancelNextFrame();
        if (run !== null) {
          run();
        }
      };
      sync.on('frame', listener);
      sync.start();
      this.nextFrameSync = sync;
      this.nextFrameListener = listener;
    } catch (_e) {
      const run: (() => void) | null = this.nextFramePendingCb;
      this.cancelNextFrame();
      if (run !== null) {
        run();
      }
    }
  }

  cancelNextFrame(): void {
    this.nextFramePendingCb = null;
    const sync: displaySync.DisplaySync | null = this.nextFrameSync;
    const listener: ((info: displaySync.IntervalInfo) => void) | null = this.nextFrameListener;
    this.nextFrameSync = null;
    this.nextFrameListener = null;
    if (sync !== null) {
      try {
        if (listener !== null) {
          sync.off('frame', listener);
        }
        sync.stop();
      } catch (_e) {}
    }
  }

  dispose(): void {
    this.stopDrag();
    this.cancelNextFrame();
  }

  private stopDragSyncOnly(): void {
    this.dragRunning = false;
    const sync: displaySync.DisplaySync | null = this.dragSync;
    const listener: ((info: displaySync.IntervalInfo) => void) | null = this.dragFrameListener;
    this.dragSync = null;
    this.dragFrameListener = null;
    if (sync !== null) {
      try {
        if (listener !== null) {
          sync.off('frame', listener);
        }
        sync.stop();
      } catch (_e) {}
    }
  }
}
