import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { wantAgent, WantAgent } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppCtx } from '../../common/AppCtx';
import { ContinuousTaskHub, ContinuousTaskStartResult } from '../../common/ContinuousTaskHub';
import { DiagLog } from '../../common/DiagLog';
import { StorageKeys } from '../../common/StorageKeys';
import {
  BgTaskSnapshotLite,
  buildOfflineDownloadLiveViewPayload,
  normalizeBgOfflineDownload,
  OFFLINE_BG_PROGRESS_HEARTBEAT_MS,
  OFFLINE_LIVE_VIEW_TEMPLATE_NAME,
  OFFLINE_LIVE_VIEW_TYPE_CODE_DATA_TRANSFER,
  OfflineDownloadNotificationInput,
  OfflineDownloadNotificationPayload,
  shouldAcquireDataTransferForDownload,
  shouldPublishDownloadProgressUpdate,
  shouldReacquireDataTransferOnBackgroundTransition
} from './OfflineDownloadBgRules';
import { PrefsStore } from './PrefsStore';

const DATA_TRANSFER_WANT_REQUEST_CODE: number = 1;

/**
 * 离线缓存 / 视频导出专用后台长时任务（DATA_TRANSFER）与实况窗进度通知控制器：
 * - 通过引用计数租约（activeLeases）同时覆盖「离线缓存队列」与「导出到系统文件夹」；
 * - 经 ContinuousTaskHub 独立申请 MODE_DATA_TRANSFER + SUBMODE_LIVE_VIEW_NOTIFICATION 长时任务，
 *   与后台听视频/听直播（AUDIO_PLAYBACK）完全隔离、互不误杀；
 * - 定期向系统实况窗推送 downloadTemplate 下载进度，并附带 45s 心跳保活，防止长视频封装或弱网触发 10 分钟撤单；
 * - 所有任务结束或关闭开关后按 continuousTaskId 精准释放，零残留通知。
 */
export class OfflineDownloadBgController {
  private static activeLeases: Set<string> = new Set<string>();
  private static callbacksRegistered: boolean = false;
  private static taskRunning: boolean = false;
  private static taskSuspended: boolean = false;
  private static userCanceledInCurrentRun: boolean = false;
  private static cachedWantAgent: WantAgent | null = null;
  private static heartbeatTimer: number = -1;

  private static lastMeta: OfflineDownloadNotificationInput | null = null;
  private static hasPublishedOnce: boolean = false;
  private static lastPublishMs: number = 0;
  private static lastPublishedProgress: number = -1;
  private static lastPublishedStage: string = '';
  private static lastPublishedTitle: string = '';

  static isTaskActive(): boolean {
    return OfflineDownloadBgController.taskRunning && !OfflineDownloadBgController.taskSuspended;
  }

  static activeLeaseCount(): number {
    return OfflineDownloadBgController.activeLeases.size;
  }

  private static syncActiveStorage(): void {
    AppStorage.setOrCreate(
      StorageKeys.OFFLINE_BG_TASK_ACTIVE,
      OfflineDownloadBgController.isTaskActive()
    );
  }

  private static resetPublishState(): void {
    OfflineDownloadBgController.hasPublishedOnce = false;
    OfflineDownloadBgController.lastPublishMs = 0;
    OfflineDownloadBgController.lastPublishedProgress = -1;
    OfflineDownloadBgController.lastPublishedStage = '';
    OfflineDownloadBgController.lastPublishedTitle = '';
  }

  private static stopHeartbeat(): void {
    if (OfflineDownloadBgController.heartbeatTimer >= 0) {
      clearInterval(OfflineDownloadBgController.heartbeatTimer);
      OfflineDownloadBgController.heartbeatTimer = -1;
    }
  }

  private static ensureHeartbeat(): void {
    if (OfflineDownloadBgController.heartbeatTimer >= 0) {
      return;
    }
    OfflineDownloadBgController.heartbeatTimer = setInterval(() => {
      if (OfflineDownloadBgController.activeLeases.size === 0 ||
        !OfflineDownloadBgController.taskRunning ||
        OfflineDownloadBgController.lastMeta === null) {
        OfflineDownloadBgController.stopHeartbeat();
        return;
      }
      OfflineDownloadBgController.publishProgressIfNeeded(OfflineDownloadBgController.lastMeta, false);
    }, OFFLINE_BG_PROGRESS_HEARTBEAT_MS);
  }

  private static ensureCallbacksRegistered(): void {
    if (OfflineDownloadBgController.callbacksRegistered) {
      return;
    }
    OfflineDownloadBgController.callbacksRegistered = true;
    ContinuousTaskHub.registerChannelCallbacks('data_transfer', {
      onCancel: (info: backgroundTaskManager.ContinuousTaskCancelInfo) => {
        OfflineDownloadBgController.taskRunning = false;
        OfflineDownloadBgController.taskSuspended = false;
        OfflineDownloadBgController.stopHeartbeat();
        OfflineDownloadBgController.resetPublishState();
        if (info.reason === backgroundTaskManager.ContinuousTaskCancelReason.USER_CANCEL ||
          info.reason === backgroundTaskManager.ContinuousTaskCancelReason.USER_CANCEL_REMOVE_NOTIFICATION) {
          OfflineDownloadBgController.userCanceledInCurrentRun = true;
        }
        OfflineDownloadBgController.syncActiveStorage();
        DiagLog.record('CACHE_BG', 'taskCancel id=' + String(info.id) + ' reason=' + String(info.reason));
      },
      onSuspend: (info: backgroundTaskManager.ContinuousTaskSuspendInfo) => {
        OfflineDownloadBgController.taskSuspended = info.suspendState;
        OfflineDownloadBgController.syncActiveStorage();
        DiagLog.record('CACHE_BG', 'taskSuspend id=' + String(info.continuousTaskId) +
          ' state=' + (info.suspendState ? '1' : '0') + ' reason=' + String(info.suspendReason));
        if (info.suspendState && OfflineDownloadBgController.lastMeta !== null) {
          OfflineDownloadBgController.publishProgressIfNeeded(OfflineDownloadBgController.lastMeta, true);
        }
      },
      onActive: (info: backgroundTaskManager.ContinuousTaskActiveInfo) => {
        OfflineDownloadBgController.taskSuspended = false;
        OfflineDownloadBgController.syncActiveStorage();
        DiagLog.record('CACHE_BG', 'taskActive id=' + String(info.id));
      }
    });
  }

  private static async getOrCreateWantAgent(): Promise<WantAgent | null> {
    if (OfflineDownloadBgController.cachedWantAgent !== null) {
      return OfflineDownloadBgController.cachedWantAgent;
    }
    try {
      const info: wantAgent.WantAgentInfo = {
        wants: [{
          bundleName: AppCtx.bundleName(),
          abilityName: AppCtx.abilityName(),
          parameters: {
            'balabalaOfflineNav': 'hub_offline'
          }
        }],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: DATA_TRANSFER_WANT_REQUEST_CODE,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent: WantAgent = await wantAgent.getWantAgent(info);
      OfflineDownloadBgController.cachedWantAgent = agent;
      return agent;
    } catch (err) {
      DiagLog.record('CACHE_BG', 'getWantAgent fail=' + String(err));
      return null;
    }
  }

  private static isEnabledInPrefs(): boolean {
    return normalizeBgOfflineDownload(PrefsStore.settings().bgOfflineDownload);
  }

  private static publishProgressIfNeeded(meta: OfflineDownloadNotificationInput, force: boolean): void {
    const notifId: number = ContinuousTaskHub.getTrackedNotificationId('data_transfer');
    if (!OfflineDownloadBgController.taskRunning || notifId < 0) {
      return;
    }
    const payload: OfflineDownloadNotificationPayload = buildOfflineDownloadLiveViewPayload(meta);
    const nowMs: number = Date.now();
    const shouldSend: boolean = shouldPublishDownloadProgressUpdate({
      hasPublishedOnce: OfflineDownloadBgController.hasPublishedOnce,
      nowMs: nowMs,
      lastPublishMs: OfflineDownloadBgController.lastPublishMs,
      lastProgress: OfflineDownloadBgController.lastPublishedProgress,
      nextProgress: payload.progressValue,
      lastStage: OfflineDownloadBgController.lastPublishedStage,
      nextStage: meta.stage,
      lastTitle: OfflineDownloadBgController.lastPublishedTitle,
      nextTitle: payload.templateTitle,
      force: force
    });
    if (!shouldSend) {
      return;
    }
    OfflineDownloadBgController.hasPublishedOnce = true;
    OfflineDownloadBgController.lastPublishMs = nowMs;
    OfflineDownloadBgController.lastPublishedProgress = payload.progressValue;
    OfflineDownloadBgController.lastPublishedStage = meta.stage;
    OfflineDownloadBgController.lastPublishedTitle = payload.templateTitle;

    const downloadTemplate: notificationManager.NotificationTemplate = {
      name: OFFLINE_LIVE_VIEW_TEMPLATE_NAME,
      data: {
        'title': payload.templateTitle,
        'fileName': payload.templateFileName,
        'progressValue': payload.progressValue
      }
    };
    const req: notificationManager.NotificationRequest = {
      id: notifId,
      notificationSlotType: notificationManager.SlotType.LIVE_VIEW,
      content: {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_SYSTEM_LIVE_VIEW,
        systemLiveView: {
          typeCode: OFFLINE_LIVE_VIEW_TYPE_CODE_DATA_TRANSFER,
          title: payload.liveViewTitle,
          text: payload.liveViewText
        }
      },
      template: downloadTemplate
    };
    try {
      void notificationManager.publish(req).catch((err: BusinessError) => {
        DiagLog.record('CACHE_BG', 'publishLiveView err=' + String(err.code ?? '') + ' ' + String(err.message ?? err));
      });
    } catch (e) {
      DiagLog.record('CACHE_BG', 'publishLiveView throw=' + String(e));
    }
  }

  private static async ensureDataTransferTask(forceVerify: boolean): Promise<boolean> {
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      return false;
    }
    let okResult: boolean = false;
    await ContinuousTaskHub.enqueueOp(async () => {
      OfflineDownloadBgController.ensureCallbacksRegistered();
      if (!shouldAcquireDataTransferForDownload(
        OfflineDownloadBgController.isEnabledInPrefs(),
        OfflineDownloadBgController.activeLeases.size
      )) {
        okResult = false;
        return;
      }

      let needStart: boolean = !OfflineDownloadBgController.taskRunning ||
        OfflineDownloadBgController.taskSuspended ||
        ContinuousTaskHub.getTrackedTaskId('data_transfer') <= 0;

      if (!needStart && forceVerify) {
        try {
          const activeList: BgTaskSnapshotLite[] = await ContinuousTaskHub.queryChannelTasks(ctx, 'data_transfer', false);
          if (activeList.length > 0) {
            ContinuousTaskHub.setTrackedTask(
              'data_transfer',
              activeList[0].continuousTaskId,
              activeList[0].notificationId
            );
            OfflineDownloadBgController.taskRunning = true;
            OfflineDownloadBgController.taskSuspended = false;
            OfflineDownloadBgController.syncActiveStorage();
            okResult = true;
            return;
          }
          needStart = true;
        } catch (qe) {
          DiagLog.record('CACHE_BG', 'queryDataTransfer err=' + String(qe));
          if (OfflineDownloadBgController.taskRunning && !OfflineDownloadBgController.taskSuspended) {
            okResult = true;
            return;
          }
          needStart = true;
        }
      }

      if (!needStart) {
        okResult = true;
        return;
      }

      if (OfflineDownloadBgController.taskSuspended) {
        await ContinuousTaskHub.stopChannelTask(ctx, 'data_transfer');
        OfflineDownloadBgController.taskRunning = false;
        OfflineDownloadBgController.taskSuspended = false;
      }

      const agent: WantAgent | null = await OfflineDownloadBgController.getOrCreateWantAgent();
      if (agent === null) {
        okResult = false;
        return;
      }

      let startRes: ContinuousTaskStartResult = await ContinuousTaskHub.startChannelTask(ctx, 'data_transfer', agent);
      if (!startRes.ok && startRes.errorCode === 9800005) {
        try {
          const activeAfter: BgTaskSnapshotLite[] = await ContinuousTaskHub.queryChannelTasks(ctx, 'data_transfer', false);
          if (activeAfter.length > 0) {
            ContinuousTaskHub.setTrackedTask(
              'data_transfer',
              activeAfter[0].continuousTaskId,
              activeAfter[0].notificationId
            );
            OfflineDownloadBgController.taskRunning = true;
            OfflineDownloadBgController.taskSuspended = false;
            OfflineDownloadBgController.ensureHeartbeat();
            OfflineDownloadBgController.syncActiveStorage();
            if (OfflineDownloadBgController.lastMeta !== null) {
              OfflineDownloadBgController.publishProgressIfNeeded(OfflineDownloadBgController.lastMeta, true);
            }
            okResult = true;
            return;
          }
          await ContinuousTaskHub.stopChannelTask(ctx, 'data_transfer');
          startRes = await ContinuousTaskHub.startChannelTask(ctx, 'data_transfer', agent);
        } catch (_re) {
        }
      }

      if (startRes.ok) {
        OfflineDownloadBgController.taskRunning = true;
        OfflineDownloadBgController.taskSuspended = false;
        OfflineDownloadBgController.resetPublishState();
        OfflineDownloadBgController.ensureHeartbeat();
        OfflineDownloadBgController.syncActiveStorage();
        if (OfflineDownloadBgController.lastMeta !== null) {
          OfflineDownloadBgController.publishProgressIfNeeded(OfflineDownloadBgController.lastMeta, true);
        }
        okResult = true;
      } else {
        OfflineDownloadBgController.taskRunning = false;
        OfflineDownloadBgController.taskSuspended = false;
        OfflineDownloadBgController.syncActiveStorage();
        okResult = false;
      }
    });
    return okResult;
  }

  private static async stopDataTransferTask(): Promise<void> {
    OfflineDownloadBgController.stopHeartbeat();
    OfflineDownloadBgController.resetPublishState();
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      OfflineDownloadBgController.taskRunning = false;
      OfflineDownloadBgController.taskSuspended = false;
      OfflineDownloadBgController.syncActiveStorage();
      return;
    }
    await ContinuousTaskHub.enqueueOp(async () => {
      if (OfflineDownloadBgController.activeLeases.size > 0 && OfflineDownloadBgController.isEnabledInPrefs()) {
        return;
      }
      if (!OfflineDownloadBgController.taskRunning &&
        !OfflineDownloadBgController.taskSuspended &&
        ContinuousTaskHub.getTrackedTaskId('data_transfer') <= 0) {
        OfflineDownloadBgController.syncActiveStorage();
        return;
      }
      await ContinuousTaskHub.stopChannelTask(ctx, 'data_transfer');
      OfflineDownloadBgController.taskRunning = false;
      OfflineDownloadBgController.taskSuspended = false;
      OfflineDownloadBgController.syncActiveStorage();
    });
  }

  static beginTransferLease(leaseId: string, initialMeta: OfflineDownloadNotificationInput): Promise<boolean> {
    if (leaseId !== '') {
      OfflineDownloadBgController.activeLeases.add(leaseId);
    }
    OfflineDownloadBgController.lastMeta = initialMeta;
    OfflineDownloadBgController.userCanceledInCurrentRun = false;
    if (!shouldAcquireDataTransferForDownload(
      OfflineDownloadBgController.isEnabledInPrefs(),
      OfflineDownloadBgController.activeLeases.size
    )) {
      OfflineDownloadBgController.syncActiveStorage();
      return Promise.resolve(false);
    }
    return OfflineDownloadBgController.ensureDataTransferTask(false);
  }

  static reportProgress(leaseId: string, meta: OfflineDownloadNotificationInput, force: boolean = false): void {
    if (leaseId !== '' && !OfflineDownloadBgController.activeLeases.has(leaseId)) {
      return;
    }
    OfflineDownloadBgController.lastMeta = meta;
    if (OfflineDownloadBgController.taskRunning) {
      OfflineDownloadBgController.publishProgressIfNeeded(meta, force);
    }
  }

  static endTransferLease(leaseId: string): void {
    if (leaseId !== '') {
      OfflineDownloadBgController.activeLeases.delete(leaseId);
    }
    if (OfflineDownloadBgController.activeLeases.size === 0) {
      OfflineDownloadBgController.lastMeta = null;
      OfflineDownloadBgController.userCanceledInCurrentRun = false;
      void OfflineDownloadBgController.stopDataTransferTask();
    }
  }

  /** 应用失焦 / 退后台 / 息屏瞬间提前确保 DATA_TRANSFER 长时任务处于激活态 */
  static onBackgroundTransition(): void {
    if (!shouldReacquireDataTransferOnBackgroundTransition(
      OfflineDownloadBgController.isEnabledInPrefs(),
      OfflineDownloadBgController.activeLeases.size,
      OfflineDownloadBgController.taskRunning,
      OfflineDownloadBgController.taskSuspended,
      OfflineDownloadBgController.userCanceledInCurrentRun
    )) {
      if (OfflineDownloadBgController.taskRunning && OfflineDownloadBgController.lastMeta !== null) {
        OfflineDownloadBgController.publishProgressIfNeeded(OfflineDownloadBgController.lastMeta, true);
      }
      return;
    }
    void OfflineDownloadBgController.ensureDataTransferTask(true);
  }

  /** 切回前台时恢复用户取消标志并在仍有活跃下载时补齐保活任务 */
  static onForegroundReturn(): void {
    OfflineDownloadBgController.userCanceledInCurrentRun = false;
    if (shouldAcquireDataTransferForDownload(
      OfflineDownloadBgController.isEnabledInPrefs(),
      OfflineDownloadBgController.activeLeases.size
    ) && (!OfflineDownloadBgController.taskRunning || OfflineDownloadBgController.taskSuspended)) {
      void OfflineDownloadBgController.ensureDataTransferTask(true);
    }
  }

  /** 设置页或下载面板实时切换「后台离线缓存」开关时立即生效 */
  static syncSettingChanged(enabled: boolean): void {
    const norm: boolean = normalizeBgOfflineDownload(enabled);
    if (norm && OfflineDownloadBgController.activeLeases.size > 0) {
      OfflineDownloadBgController.userCanceledInCurrentRun = false;
      void OfflineDownloadBgController.ensureDataTransferTask(true);
    } else if (!norm) {
      void OfflineDownloadBgController.stopDataTransferTask();
    }
  }

  static teardown(): void {
    OfflineDownloadBgController.activeLeases.clear();
    OfflineDownloadBgController.lastMeta = null;
    OfflineDownloadBgController.userCanceledInCurrentRun = false;
    OfflineDownloadBgController.stopHeartbeat();
    OfflineDownloadBgController.resetPublishState();
    OfflineDownloadBgController.taskRunning = false;
    OfflineDownloadBgController.taskSuspended = false;
    OfflineDownloadBgController.callbacksRegistered = false;
    OfflineDownloadBgController.cachedWantAgent = null;
    OfflineDownloadBgController.syncActiveStorage();
  }
}
