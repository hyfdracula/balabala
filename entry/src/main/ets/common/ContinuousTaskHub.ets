import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { common, WantAgent } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { DiagLog } from './DiagLog';
import {
  BgTaskChannel,
  BgTaskEventTarget,
  BgTaskSnapshotLite,
  BgTaskStopStrategy,
  filterContinuousTasksForChannel,
  resolveBgTaskStopStrategy,
  resolveContinuousTaskEventTarget
} from '../core/storage/OfflineDownloadBgRules';

export interface ContinuousTaskChannelCallbacks {
  onCancel: (info: backgroundTaskManager.ContinuousTaskCancelInfo) => void;
  onSuspend: (info: backgroundTaskManager.ContinuousTaskSuspendInfo) => void;
  onActive: (info: backgroundTaskManager.ContinuousTaskActiveInfo) => void;
}

export interface ContinuousTaskStartResult {
  ok: boolean;
  continuousTaskId: number;
  notificationId: number;
  errorCode: number;
  errorMsg: string;
}

/**
 * UIAbility 进程级多长时任务协同中枢（API 21+ ContinuousTaskRequest）：
 * - 统一托管 HarmonyOS `backgroundTaskManager` 全局唯一事件监听（`continuousTaskCancel` / `Suspend` / `Active`），
 *   彻底避免音视频后台播控（AUDIO_PLAYBACK）与离线缓存后台下载（DATA_TRANSFER）重复注册触发 `401` 错误；
 * - 串行化全部跨通道长时任务 IPC 操作，并通过 `continuousTaskId` 独立启停，确保音频暂停绝不误杀后台下载、
 *   下载完成或通知移除绝不误停后台听视频/听直播；
 * - 兼容仅同通道 9800005 挂起清理重试，严禁在兄弟通道活跃时调用无参 `stopBackgroundRunning(ctx)`。
 */
export class ContinuousTaskHub {
  private static opChain: Promise<void> = Promise.resolve();
  private static listenersBound: boolean = false;
  private static audioTaskId: number = -1;
  private static audioNotificationId: number = -1;
  private static dataTaskId: number = -1;
  private static dataNotificationId: number = -1;
  private static audioCallbacks: ContinuousTaskChannelCallbacks | null = null;
  private static dataCallbacks: ContinuousTaskChannelCallbacks | null = null;

  private static cancelCb: ((info: backgroundTaskManager.ContinuousTaskCancelInfo) => void) | null = null;
  private static suspendCb: ((info: backgroundTaskManager.ContinuousTaskSuspendInfo) => void) | null = null;
  private static activeCb: ((info: backgroundTaskManager.ContinuousTaskActiveInfo) => void) | null = null;

  static registerChannelCallbacks(channel: BgTaskChannel, callbacks: ContinuousTaskChannelCallbacks): void {
    if (channel === 'audio') {
      ContinuousTaskHub.audioCallbacks = callbacks;
    } else {
      ContinuousTaskHub.dataCallbacks = callbacks;
    }
    ContinuousTaskHub.ensureListenersBound();
  }

  static getTrackedTaskId(channel: BgTaskChannel): number {
    return channel === 'audio' ? ContinuousTaskHub.audioTaskId : ContinuousTaskHub.dataTaskId;
  }

  static getTrackedNotificationId(channel: BgTaskChannel): number {
    return channel === 'audio' ? ContinuousTaskHub.audioNotificationId : ContinuousTaskHub.dataNotificationId;
  }

  static setTrackedTask(channel: BgTaskChannel, taskId: number, notificationId: number): void {
    const safeTaskId: number = Number.isFinite(taskId) && taskId > 0 ? Math.floor(taskId) : -1;
    const safeNotifId: number = Number.isFinite(notificationId) && notificationId >= 0 ? Math.floor(notificationId) : -1;
    if (channel === 'audio') {
      ContinuousTaskHub.audioTaskId = safeTaskId;
      ContinuousTaskHub.audioNotificationId = safeNotifId;
    } else {
      ContinuousTaskHub.dataTaskId = safeTaskId;
      ContinuousTaskHub.dataNotificationId = safeNotifId;
    }
  }

  static clearTrackedTask(channel: BgTaskChannel): void {
    ContinuousTaskHub.setTrackedTask(channel, -1, -1);
  }

  static hasSiblingTrackedTask(channel: BgTaskChannel): boolean {
    return channel === 'audio'
      ? ContinuousTaskHub.dataTaskId > 0
      : ContinuousTaskHub.audioTaskId > 0;
  }

  static enqueueOp(task: () => Promise<void>): Promise<void> {
    const run = async (): Promise<void> => {
      try {
        await task();
      } catch (err) {
        DiagLog.record('BG', 'hubOp err=' + String(err));
      }
    };
    const next: Promise<void> = ContinuousTaskHub.opChain.then(run, run);
    ContinuousTaskHub.opChain = next;
    return next;
  }

  private static ensureListenersBound(): void {
    if (ContinuousTaskHub.listenersBound) {
      return;
    }
    ContinuousTaskHub.listenersBound = true;
    const onCancel = (info: backgroundTaskManager.ContinuousTaskCancelInfo): void => {
      const target: BgTaskEventTarget = resolveContinuousTaskEventTarget(
        info.id,
        ContinuousTaskHub.audioTaskId,
        ContinuousTaskHub.dataTaskId
      );
      DiagLog.record('BG', 'hubCancel id=' + String(info.id) +
        ' reason=' + String(info.reason) + ' target=' + target);
      if (target === 'audio' || target === 'both_unknown') {
        ContinuousTaskHub.clearTrackedTask('audio');
        if (ContinuousTaskHub.audioCallbacks !== null) {
          ContinuousTaskHub.audioCallbacks.onCancel(info);
        }
      }
      if (target === 'data_transfer' || target === 'both_unknown') {
        ContinuousTaskHub.clearTrackedTask('data_transfer');
        if (ContinuousTaskHub.dataCallbacks !== null) {
          ContinuousTaskHub.dataCallbacks.onCancel(info);
        }
      }
    };
    const onSuspend = (info: backgroundTaskManager.ContinuousTaskSuspendInfo): void => {
      const target: BgTaskEventTarget = resolveContinuousTaskEventTarget(
        info.continuousTaskId,
        ContinuousTaskHub.audioTaskId,
        ContinuousTaskHub.dataTaskId
      );
      DiagLog.record('BG', 'hubSuspend id=' + String(info.continuousTaskId) +
        ' state=' + (info.suspendState ? '1' : '0') +
        ' reason=' + String(info.suspendReason) + ' target=' + target);
      if ((target === 'audio' || target === 'both_unknown') && ContinuousTaskHub.audioCallbacks !== null) {
        ContinuousTaskHub.audioCallbacks.onSuspend(info);
      }
      if ((target === 'data_transfer' || target === 'both_unknown') && ContinuousTaskHub.dataCallbacks !== null) {
        ContinuousTaskHub.dataCallbacks.onSuspend(info);
      }
    };
    const onActive = (info: backgroundTaskManager.ContinuousTaskActiveInfo): void => {
      const target: BgTaskEventTarget = resolveContinuousTaskEventTarget(
        info.id,
        ContinuousTaskHub.audioTaskId,
        ContinuousTaskHub.dataTaskId
      );
      DiagLog.record('BG', 'hubActive id=' + String(info.id) + ' target=' + target);
      if ((target === 'audio' || target === 'both_unknown') && ContinuousTaskHub.audioCallbacks !== null) {
        ContinuousTaskHub.audioCallbacks.onActive(info);
      }
      if ((target === 'data_transfer' || target === 'both_unknown') && ContinuousTaskHub.dataCallbacks !== null) {
        ContinuousTaskHub.dataCallbacks.onActive(info);
      }
    };
    ContinuousTaskHub.cancelCb = onCancel;
    ContinuousTaskHub.suspendCb = onSuspend;
    ContinuousTaskHub.activeCb = onActive;
    try {
      backgroundTaskManager.on('continuousTaskCancel', onCancel);
    } catch (ce) {
      DiagLog.record('BG', 'hub on cancel err=' + String(ce));
    }
    try {
      backgroundTaskManager.on('continuousTaskSuspend', onSuspend);
    } catch (se) {
      DiagLog.record('BG', 'hub on suspend err=' + String(se));
    }
    try {
      backgroundTaskManager.on('continuousTaskActive', onActive);
    } catch (ae) {
      DiagLog.record('BG', 'hub on active err=' + String(ae));
    }
  }

  private static toLiteList(raw: backgroundTaskManager.ContinuousTaskInfo[]): BgTaskSnapshotLite[] {
    const out: BgTaskSnapshotLite[] = [];
    for (let i = 0; i < raw.length; i++) {
      const it: backgroundTaskManager.ContinuousTaskInfo = raw[i];
      out.push({
        continuousTaskId: it.continuousTaskId,
        notificationId: it.notificationId,
        backgroundModes: it.backgroundModes !== undefined ? it.backgroundModes : [],
        suspendState: it.suspendState === true
      });
    }
    return out;
  }

  static async queryChannelTasks(
    ctx: common.UIAbilityContext,
    channel: BgTaskChannel,
    includeSuspended: boolean
  ): Promise<BgTaskSnapshotLite[]> {
    const allRaw: backgroundTaskManager.ContinuousTaskInfo[] =
      await backgroundTaskManager.getAllContinuousTasks(ctx, includeSuspended);
    return filterContinuousTasksForChannel(ContinuousTaskHub.toLiteList(allRaw), channel);
  }

  static async startChannelTask(
    ctx: common.UIAbilityContext,
    channel: BgTaskChannel,
    agent: WantAgent
  ): Promise<ContinuousTaskStartResult> {
    ContinuousTaskHub.ensureListenersBound();
    const request: backgroundTaskManager.ContinuousTaskRequest = new backgroundTaskManager.ContinuousTaskRequest();
    if (channel === 'audio') {
      request.backgroundTaskModes = [backgroundTaskManager.BackgroundTaskMode.MODE_AUDIO_PLAYBACK];
      request.backgroundTaskSubmodes = [backgroundTaskManager.BackgroundTaskSubmode.SUBMODE_NORMAL_NOTIFICATION];
    } else {
      request.backgroundTaskModes = [backgroundTaskManager.BackgroundTaskMode.MODE_DATA_TRANSFER];
      request.backgroundTaskSubmodes = [backgroundTaskManager.BackgroundTaskSubmode.SUBMODE_LIVE_VIEW_NOTIFICATION];
    }
    request.wantAgent = agent;
    request.combinedTaskNotification = false;

    try {
      const notif: backgroundTaskManager.ContinuousTaskNotification =
        await backgroundTaskManager.startBackgroundRunning(ctx, request);
      const taskId: number = notif.continuousTaskId !== undefined && Number.isFinite(notif.continuousTaskId)
        ? Math.floor(notif.continuousTaskId)
        : -1;
      const notifId: number = Number.isFinite(notif.notificationId) ? Math.floor(notif.notificationId) : -1;
      ContinuousTaskHub.setTrackedTask(channel, taskId, notifId);
      DiagLog.record('BG', 'startChannel ok ch=' + channel +
        ' taskId=' + String(taskId) + ' notifId=' + String(notifId));
      return {
        ok: true,
        continuousTaskId: taskId,
        notificationId: notifId,
        errorCode: 0,
        errorMsg: ''
      };
    } catch (err) {
      const be: BusinessError = err as BusinessError;
      const code: number = typeof be.code === 'number' ? be.code : -1;
      const msg: string = be.message !== undefined ? String(be.message) : String(err);
      DiagLog.record('BG', 'startChannel err ch=' + channel + ' code=' + String(code) + ' msg=' + msg);
      return {
        ok: false,
        continuousTaskId: -1,
        notificationId: -1,
        errorCode: code,
        errorMsg: msg
      };
    }
  }

  /**
   * 仅停止指定通道的长时任务：
   * 1. 优先按本通道已记录的 `continuousTaskId` 精确停止；
   * 2. 同时扫描系统中属于本通道的残留任务逐 ID 清理；
   * 3. 绝不在兄弟通道存在活跃任务时调用无参 `stopBackgroundRunning(ctx)`。
   */
  static async stopChannelTask(ctx: common.UIAbilityContext, channel: BgTaskChannel): Promise<void> {
    const trackedId: number = ContinuousTaskHub.getTrackedTaskId(channel);
    const hasSibling: boolean = ContinuousTaskHub.hasSiblingTrackedTask(channel);
    const strategy: BgTaskStopStrategy = resolveBgTaskStopStrategy(trackedId, hasSibling);

    const stoppedIds: Set<number> = new Set<number>();
    if (strategy === 'stop_by_id' && trackedId > 0) {
      try {
        await backgroundTaskManager.stopBackgroundRunning(ctx, trackedId);
        stoppedIds.add(trackedId);
        DiagLog.record('BG', 'stopChannel byId ok ch=' + channel + ' id=' + String(trackedId));
      } catch (e) {
        DiagLog.record('BG', 'stopChannel byId err ch=' + channel + ' id=' + String(trackedId) + ' ' + String(e));
      }
    }

    let siblingConfirmedInSystem: boolean = hasSibling;
    try {
      const allRaw: backgroundTaskManager.ContinuousTaskInfo[] =
        await backgroundTaskManager.getAllContinuousTasks(ctx, true);
      const allLite: BgTaskSnapshotLite[] = ContinuousTaskHub.toLiteList(allRaw);
      const siblingCh: BgTaskChannel = channel === 'audio' ? 'data_transfer' : 'audio';
      const siblingTasks: BgTaskSnapshotLite[] = filterContinuousTasksForChannel(allLite, siblingCh);
      siblingConfirmedInSystem = hasSibling || siblingTasks.length > 0;
      const sameTasks: BgTaskSnapshotLite[] = filterContinuousTasksForChannel(allLite, channel);
      for (let i = 0; i < sameTasks.length; i++) {
        const tid: number = sameTasks[i].continuousTaskId;
        if (tid > 0 && !stoppedIds.has(tid)) {
          try {
            await backgroundTaskManager.stopBackgroundRunning(ctx, tid);
            stoppedIds.add(tid);
            DiagLog.record('BG', 'stopChannel residual ok ch=' + channel + ' id=' + String(tid));
          } catch (re) {
            DiagLog.record('BG', 'stopChannel residual err ch=' + channel + ' id=' + String(tid) + ' ' + String(re));
          }
        }
      }
    } catch (_qe) {
      if (strategy === 'stop_all' && !siblingConfirmedInSystem) {
        try {
          await backgroundTaskManager.stopBackgroundRunning(ctx);
          DiagLog.record('BG', 'stopChannel fallbackAll ok ch=' + channel);
        } catch (_fe) {
        }
      }
    }

    ContinuousTaskHub.clearTrackedTask(channel);
  }

  static disposeAll(ctx: common.UIAbilityContext | null): void {
    if (ContinuousTaskHub.listenersBound) {
      ContinuousTaskHub.listenersBound = false;
      try {
        if (ContinuousTaskHub.cancelCb !== null) {
          backgroundTaskManager.off('continuousTaskCancel', ContinuousTaskHub.cancelCb);
        }
      } catch (_ce) {
      }
      try {
        if (ContinuousTaskHub.suspendCb !== null) {
          backgroundTaskManager.off('continuousTaskSuspend', ContinuousTaskHub.suspendCb);
        }
      } catch (_se) {
      }
      try {
        if (ContinuousTaskHub.activeCb !== null) {
          backgroundTaskManager.off('continuousTaskActive', ContinuousTaskHub.activeCb);
        }
      } catch (_ae) {
      }
      ContinuousTaskHub.cancelCb = null;
      ContinuousTaskHub.suspendCb = null;
      ContinuousTaskHub.activeCb = null;
    }
    const hadAny: boolean = ContinuousTaskHub.audioTaskId > 0 || ContinuousTaskHub.dataTaskId > 0;
    ContinuousTaskHub.audioTaskId = -1;
    ContinuousTaskHub.audioNotificationId = -1;
    ContinuousTaskHub.dataTaskId = -1;
    ContinuousTaskHub.dataNotificationId = -1;
    ContinuousTaskHub.audioCallbacks = null;
    ContinuousTaskHub.dataCallbacks = null;
    if (ctx !== null && hadAny) {
      void backgroundTaskManager.stopBackgroundRunning(ctx).catch(() => {});
    }
  }
}
