import displaySync from '@ohos.graphics.displaySync';
import { Motion } from '../../common/Motion';
import { PortraitExpandFrameCoalescer } from './PlayerPortraitExpandRules';

/**
 * 竖屏视频半屏展开/收回 120Hz VSync 驱动与 LTPO 帧率投票器：
 * - 手指拖拽期间（底部面板 `onWillScroll` 返回 `{ offsetRemain: 0 }` 时系统停止为列表投票高刷）
 *   主动申请 `{ expected: 120, min: 90, max: 120 }` 高刷窗口，消除 LTPO 跌回 60Hz 引发的卡顿；
 * - 将 240Hz~300Hz 触控采样合批至每 VSync 仅提交 1 次最新舞台高度，避免单帧多次写入 `@State`；
 * - 提供单帧预热调度 `scheduleNextFrame`，将空闲态首次切入合成层（0ms 布局锁定）与 `animateTo`
 *   落位弹簧严格错开 1 帧，杜绝同帧双次 `FlushBuild` 与动画合帧跳变；
 * - 严格按需启停并在 `dispose()` 彻底解绑，静息态零功耗、零监听残留。
 */
export class PlayerPortraitExpandDriver {
  private readonly coalescer: PortraitExpandFrameCoalescer = new PortraitExpandFrameCoalescer();
  private dragSync: displaySync.DisplaySync | null = null;
  private dragCallback: ((stageH: number) => void) | null = null;
  private dragFrameListener: ((info: displaySync.IntervalInfo) => void) | null = null;
  private dragRunning: boolean = false;

  private nextFrameSync: displaySync.DisplaySync | null = null;
  private nextFrameListener: ((info: displaySync.IntervalInfo) => void) | null = null;
  private nextFramePendingCb: (() => void) | null = null;

  startDrag(initialStageH: number, minH: number, maxH: number, onApplyStageH: (stageH: number) => void): void {
    this.cancelNextFrame();
    this.coalescer.reset(initialStageH, minH, maxH);
    this.dragCallback = onApplyStageH;
    if (this.dragRunning) {
      return;
    }
    try {
      const sync: displaySync.DisplaySync = displaySync.create();
      sync.setExpectedFrameRateRange(Motion.highPriorityFrameRate());
      const listener = (_info: displaySync.IntervalInfo): void => {
        const nextH: number | null = this.coalescer.drain();
        if (nextH !== null && this.dragCallback !== null) {
          this.dragCallback(nextH);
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

  pushDragHeight(stageH: number, immediate: boolean, onApplyStageH: (stageH: number) => void): void {
    if (immediate || !this.dragRunning) {
      if (this.coalescer.queue(stageH)) {
        const flushed: number | null = this.coalescer.drain();
        if (flushed !== null) {
          onApplyStageH(flushed);
        }
      }
      return;
    }
    this.dragCallback = onApplyStageH;
    this.coalescer.queue(stageH);
  }

  flushAndStopDrag(onApplyStageH?: (stageH: number) => void): void {
    const tail: number | null = this.coalescer.drain();
    const cb: ((stageH: number) => void) | null = onApplyStageH !== undefined ? onApplyStageH : this.dragCallback;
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
