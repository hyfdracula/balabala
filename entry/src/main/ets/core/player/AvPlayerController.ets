import { media } from '@kit.MediaKit';
import { audio } from '@kit.AudioKit';
import { avSession } from '@kit.AVSessionKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { PiPWindow } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppCtx } from '../../common/AppCtx';
import { DiagLog } from '../../common/DiagLog';
import { Format } from '../../common/Format';
import { SafeArea } from '../../common/SafeArea';
import { PlayStreamBundle, VideoStreamTrack } from '../../common/Types';
import { isDolbyVisionQuality, isDolbyVisionTrack, isHdrQuality, isHdrTrack } from '../api/BiliVideoApi';
import { BILI_REFERER, BILI_WEB_UA } from '../net/BiliHttp';
import { NetUtil } from '../net/NetUtil';
import { AppSettings, PrefsStore } from '../storage/PrefsStore';
import { isFpsCompatibleForSmoothSwitch, LocalMpdServer } from './DashMpdBuilder';

export interface VideoRenderBox {
  w: number;
  h: number;
}

/**
 * 全平台零拉伸视频渲染尺寸计算器（对齐 PiliPlus 6 档画面比例）：
 * - 'fit'（默认适应）：严格保持视频原始宽高比完整落在舞台内，绝不拉伸变形；
 * - 'fill'（裁剪填充）：严格保持视频原始宽高比铺满舞台并对称裁剪边缘，绝不拉伸变形；
 * - 'stretch'（拉伸铺满）：仅用户显式指定时占满舞台；
 * - '16:9' / '4:3' / '1:1'：按指定目标画幅无变形居中等比适配。
 */
export function computeVideoRenderBox(
  stageW: number,
  stageH: number,
  videoW: number,
  videoH: number,
  aspectMode: string
): VideoRenderBox {
  const sw: number = stageW > 1 ? stageW : 390;
  const sh: number = stageH > 1 ? stageH : 220;
  if (aspectMode === 'stretch') {
    return { w: sw, h: sh };
  }
  let targetRatio: number = (videoW > 0 && videoH > 0) ? (videoW / videoH) : (16 / 9);
  if (aspectMode === '16:9') {
    targetRatio = 16 / 9;
  } else if (aspectMode === '4:3') {
    targetRatio = 4 / 3;
  } else if (aspectMode === '1:1') {
    targetRatio = 1.0;
  }
  const stageRatio: number = sw / sh;
  if (aspectMode === 'fill') {
    if (targetRatio > stageRatio) {
      return { w: Math.ceil(sh * targetRatio), h: sh };
    }
    return { w: sw, h: Math.ceil(sw / targetRatio) };
  }
  if (targetRatio > stageRatio) {
    return { w: sw, h: Math.max(1, Math.round(sw / targetRatio)) };
  }
  return { w: Math.max(1, Math.round(sh * targetRatio)), h: sh };
}

export interface PlayerCallbacks {
  onStateChange: (state: string) => void;
  onTimeUpdate: (timeMs: number) => void;
  onDuration: (durationMs: number) => void;
  onBuffering: (isBuffering: boolean) => void;
  onCompleted: () => void;
  onError: (msg: string) => void;
  onFirstFrame?: () => void;
  onStutterDowngrade?: () => void;
  onVideoSize?: (width: number, height: number) => void;
  onQualityChanged?: (qn: number, label: string) => void;
  onHdrStateChange?: (isHdr: boolean) => void;
  onCastDeviceChange?: (state: avSession.ConnectionState, device: avSession.OutputDeviceInfo) => void;
  onRefreshStream?: (resumeMs: number) => Promise<boolean>;
  onPlayNext?: () => void;
  onPlayPrevious?: () => void;
  onFastForward?: (deltaMs: number) => void;
  onRewind?: (deltaMs: number) => void;
  onExternalSeek?: (targetMs: number) => void;
}

/**
 * 鸿蒙原生播放引擎控制器（PlayerEngine 实现）：
 * 1. 直连多码率 MPEG-DASH：MPD 内同时写入低清秒开轨 + 目标高清轨（同编码），由 HiStreamer 原生 C++ 线程
 *    直接携带 Referer/UA/Cookie 连接 B 站 CDN，彻底消除 JS 反代卡顿与 127.0.0.1 errorCode 52；
 * 2. 低清秒开→自动升清：开启智能起播时优先以 480P/360P 低起播水位线（0.25s）极速出首帧，
 *    稳定播放 1.1s 后自动通过 selectTrack(SwitchMode.SMOOTH) 无缝升至目标 1080P/60帧/4K，零重置零黑屏；
 * 3. 三级自愈兜底：直连 DASH -> 容错短连接本机反代 DASH（带 backupUrls 故障转移）-> 同源 MP4 直链；
 * 4. 集成 AVSession 系统播控中心、AUDIO_PLAYBACK 后台保活与 PiPWindow 系统画中画。
 */
export class AvPlayerController {
  // 全局单活音视频播放互斥锁：任意新视频起播时瞬间静音并暂停旧实例，彻底杜绝双视频同时发声
  private static activeOwner: AvPlayerController | null = null;
  // 进程级单活自动画中画控制器跟踪：确保同一时刻至多 1 个 PiPController 处于 autoStart 登记态，避免多实例残留或重复 setAutoStartEnabled(true) 触发 WMS 脱钩
  private static activeAutoPipCtrl: PiPWindow.PiPController | null = null;
  private static activeAutoPipOwner: AvPlayerController | null = null;
  // 进程唯一 AVSession 单例与串行操作链：跨页/小窗/Story 切槽复用同一会话，避免异步 destroy/create 竞态失败或残留死句柄
  private static sessionOpChain: Promise<void> = Promise.resolve();
  private static sharedSession: avSession.AVSession | null = null;
  private static sharedSessionType: avSession.AVSessionType = 'video';
  private static sharedSessionActivated: boolean = false;
  private static sharedSessionListenersBound: boolean = false;
  private static sharedSessionOwner: AvPlayerController | null = null;
  private static sharedSessionBgMode: number = -1; // -1 未设置 | 0 DISABLE | 1 ENABLE（去重免首帧阶段高频 Binder IPC）
  private static sharedSessionCmdMask: number = -1; // -1 未同步 | bit0=seek bit1=ff bit2=rw bit3=prev bit4=next
  private static sharedSessionCastExtrasSet: boolean = false;
  private static bgPlayModeUnsupported: boolean = false;
  private static avSessionAssetSeq: number = 0;
  // 全局预热 AVPlayer 实例池：复用已创建并 reset 的原生播放器，省去每次进页 ~120ms createAVPlayer 冷启动开销
  private static pooledPlayer: media.AVPlayer | null = null;
  private static poolWarming: boolean = false;
  // UIAbility 级全局后台长时任务状态（鸿蒙长时任务按 UIAbility 单例管控，严禁多实例各自维护过期标志位）
  private static appInBackground: boolean = false;
  private static bgTaskRunning: boolean = false;
  private static bgTaskSuspended: boolean = false;
  private static bgTaskListenersBound: boolean = false;
  private static bgTaskOpChain: Promise<void> = Promise.resolve();
  private static bgTaskStopTimer: number = -1;
  // 后台跨曲自动切歌保活宽限截止时间戳：防止上一首 completed 到下一首异步拉流起播的 200~800ms 间隙误杀 AUDIO_PLAYBACK 长时任务
  private static trackSwitchKeepAliveUntil: number = 0;
  private static cachedWantAgent: WantAgent | null = null;
  private static onBgTaskCancelCb: ((info: backgroundTaskManager.ContinuousTaskCancelInfo) => void) | null = null;
  private static onBgTaskSuspendCb: ((info: backgroundTaskManager.ContinuousTaskSuspendInfo) => void) | null = null;
  private static onBgTaskActiveCb: ((info: backgroundTaskManager.ContinuousTaskActiveInfo) => void) | null = null;

  private static clearBgTaskStopTimer(): void {
    if (AvPlayerController.bgTaskStopTimer >= 0) {
      clearTimeout(AvPlayerController.bgTaskStopTimer);
      AvPlayerController.bgTaskStopTimer = -1;
    }
  }

  private static enqueueBgTaskOp(task: () => Promise<void>): Promise<void> {
    const run = async (): Promise<void> => {
      try {
        await task();
      } catch (err) {
        DiagLog.record('BG', 'bgTaskOp err=' + String(err));
      }
    };
    const next: Promise<void> = AvPlayerController.bgTaskOpChain.then(run, run);
    AvPlayerController.bgTaskOpChain = next;
    return next;
  }

  private static enqueueSessionOp(task: () => Promise<void>): Promise<void> {
    const run = async (): Promise<void> => {
      try {
        await task();
      } catch (err) {
        DiagLog.record('AVS', 'sessionOp err=' + String(err));
      }
    };
    const next: Promise<void> = AvPlayerController.sessionOpChain.then(run, run);
    AvPlayerController.sessionOpChain = next;
    return next;
  }

  private static async getOrCreateWantAgent(): Promise<WantAgent | null> {
    if (AvPlayerController.cachedWantAgent !== null) {
      return AvPlayerController.cachedWantAgent;
    }
    try {
      const info: wantAgent.WantAgentInfo = {
        wants: [{ bundleName: AppCtx.bundleName(), abilityName: AppCtx.abilityName() }],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent: WantAgent = await wantAgent.getWantAgent(info);
      AvPlayerController.cachedWantAgent = agent;
      return agent;
    } catch (err) {
      DiagLog.record('BG', 'getWantAgent fail=' + String(err));
      return null;
    }
  }

  private static ensureBgTaskListeners(): void {
    if (AvPlayerController.bgTaskListenersBound) {
      return;
    }
    AvPlayerController.bgTaskListenersBound = true;
    const cancelCb = (info: backgroundTaskManager.ContinuousTaskCancelInfo): void => {
      AvPlayerController.bgTaskRunning = false;
      AvPlayerController.bgTaskSuspended = false;
      DiagLog.record('BG', 'continuousTaskCancel id=' + String(info.id) + ' reason=' + String(info.reason));
      if (info.reason === backgroundTaskManager.ContinuousTaskCancelReason.USER_CANCEL ||
        info.reason === backgroundTaskManager.ContinuousTaskCancelReason.USER_CANCEL_REMOVE_NOTIFICATION) {
        const owner: AvPlayerController | null = AvPlayerController.activeOwner;
        if (owner !== null && !owner.disposed) {
          owner.pause();
        }
      }
    };
    const suspendCb = (info: backgroundTaskManager.ContinuousTaskSuspendInfo): void => {
      AvPlayerController.bgTaskSuspended = info.suspendState;
      DiagLog.record('BG', 'continuousTaskSuspend id=' + String(info.continuousTaskId) +
        ' state=' + (info.suspendState ? '1' : '0') + ' reason=' + String(info.suspendReason));
      if (info.suspendState && AvPlayerController.hasLiveBackgroundOwner()) {
        const owner: AvPlayerController | null = AvPlayerController.activeOwner;
        if (owner !== null && !owner.disposed) {
          void owner.ensureAvSession();
        }
      }
    };
    const activeCb = (info: backgroundTaskManager.ContinuousTaskActiveInfo): void => {
      AvPlayerController.bgTaskSuspended = false;
      DiagLog.record('BG', 'continuousTaskActive id=' + String(info.id));
    };
    AvPlayerController.onBgTaskCancelCb = cancelCb;
    AvPlayerController.onBgTaskSuspendCb = suspendCb;
    AvPlayerController.onBgTaskActiveCb = activeCb;
    try {
      backgroundTaskManager.on('continuousTaskCancel', cancelCb);
    } catch (_ce) {
    }
    try {
      backgroundTaskManager.on('continuousTaskSuspend', suspendCb);
    } catch (_se) {
    }
    try {
      backgroundTaskManager.on('continuousTaskActive', activeCb);
    } catch (_ae) {
    }
  }

  /** 为独立音频模式切歌续播延长后台长时任务保活窗口，避免后台异步拉流间隙被系统冻结 */
  static extendBackgroundSwitchGrace(graceMs: number = 6500): void {
    const safeMs: number = Math.max(1500, Math.min(15000, Math.floor(graceMs)));
    AvPlayerController.trackSwitchKeepAliveUntil = Math.max(
      AvPlayerController.trackSwitchKeepAliveUntil,
      Date.now() + safeMs
    );
    AvPlayerController.clearBgTaskStopTimer();
  }

  private static hasLiveBackgroundOwner(): boolean {
    const owner: AvPlayerController | null = AvPlayerController.activeOwner;
    if (owner === null || owner.disposed || !owner.avSessionEnabled) {
      return false;
    }
    if (owner.remoteCastActive) {
      return true;
    }
    if (!owner.canPlayInBackground()) {
      return false;
    }
    if (owner.audioOnlyActive && Date.now() < AvPlayerController.trackSwitchKeepAliveUntil) {
      return true;
    }
    const st: string = owner.getState();
    return st === 'playing' || (owner.autoPlayNextPrepare && (st === 'initialized' || st === 'prepared'));
  }

  /**
   * 串行申请/校验 AUDIO_PLAYBACK 后台长时任务：
   * - forceRefresh=true 时主动查询系统活跃长时任务（不含已挂起任务），彻底消除系统悄悄取消/挂起后标志位陈旧导致的「恢复播放几秒再被掐断」；
   * - 遇到 9800005 冲突时自动校验是否已有活跃任务或清理残留后重试一次。
   */
  private static acquireBackgroundTask(forceRefresh: boolean = false): Promise<boolean> {
    AvPlayerController.clearBgTaskStopTimer();
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      return Promise.resolve(false);
    }
    let resultOk: boolean = false;
    const task: Promise<void> = AvPlayerController.enqueueBgTaskOp(async () => {
      AvPlayerController.ensureBgTaskListeners();
      let needStart: boolean = !AvPlayerController.bgTaskRunning || AvPlayerController.bgTaskSuspended;
      if (!needStart && forceRefresh) {
        try {
          const activeList: backgroundTaskManager.ContinuousTaskInfo[] =
            await backgroundTaskManager.getAllContinuousTasks(ctx, false);
          if (activeList.length > 0) {
            AvPlayerController.bgTaskRunning = true;
            AvPlayerController.bgTaskSuspended = false;
            resultOk = true;
            return;
          }
          needStart = true;
        } catch (qe) {
          DiagLog.record('BG', 'getAllContinuousTasks err=' + String(qe));
          if (AvPlayerController.appInBackground && AvPlayerController.bgTaskRunning && !AvPlayerController.bgTaskSuspended) {
            // 已在后台且长时任务此前申请成功、未收到挂起或取消事件时，查询偶发异常绝不可盲目 stop+restart 误杀保活任务
            resultOk = true;
            return;
          }
          needStart = true;
        }
      }
      if (!needStart) {
        resultOk = true;
        return;
      }
      if (AvPlayerController.bgTaskSuspended) {
        try {
          await backgroundTaskManager.stopBackgroundRunning(ctx);
        } catch (_stErr) {
        }
        AvPlayerController.bgTaskRunning = false;
        AvPlayerController.bgTaskSuspended = false;
      }
      const agent: WantAgent | null = await AvPlayerController.getOrCreateWantAgent();
      if (agent === null) {
        resultOk = false;
        return;
      }
      try {
        await backgroundTaskManager.startBackgroundRunning(ctx, backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK, agent);
        AvPlayerController.bgTaskRunning = true;
        AvPlayerController.bgTaskSuspended = false;
        DiagLog.record('BG', 'startBackgroundRunning ok');
        resultOk = true;
      } catch (err) {
        const be: BusinessError = err as BusinessError;
        DiagLog.record('BG', 'startBackgroundRunning err=' + String(be.code ?? '') + ' ' + String(be.message ?? err));
        if (be.code === 9800005) {
          // 9800005：系统可能已有活跃任务或已挂起残留任务；先查活跃列表，后台态除非证实仅剩挂起任务，否则严禁 stop 误杀活跃保活
          let querySucceeded: boolean = false;
          let confirmedSuspendedOnly: boolean = false;
          try {
            const activeAfter: backgroundTaskManager.ContinuousTaskInfo[] =
              await backgroundTaskManager.getAllContinuousTasks(ctx, false);
            querySucceeded = true;
            if (activeAfter.length > 0) {
              AvPlayerController.bgTaskRunning = true;
              AvPlayerController.bgTaskSuspended = false;
              resultOk = true;
              return;
            }
            const allWithSuspended: backgroundTaskManager.ContinuousTaskInfo[] =
              await backgroundTaskManager.getAllContinuousTasks(ctx, true);
            confirmedSuspendedOnly = allWithSuspended.length > 0;
          } catch (_ge) {
          }
          if (AvPlayerController.appInBackground && !confirmedSuspendedOnly) {
            if (!querySucceeded && AvPlayerController.bgTaskRunning) {
              resultOk = true;
              return;
            }
            resultOk = AvPlayerController.bgTaskRunning;
            return;
          }
          try {
            await backgroundTaskManager.stopBackgroundRunning(ctx);
          } catch (_se2) {
          }
          try {
            await backgroundTaskManager.startBackgroundRunning(ctx, backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK, agent);
            AvPlayerController.bgTaskRunning = true;
            AvPlayerController.bgTaskSuspended = false;
            DiagLog.record('BG', 'startBackgroundRunning retry ok');
            resultOk = true;
          } catch (retryErr) {
            AvPlayerController.bgTaskRunning = false;
            DiagLog.record('BG', 'startBackgroundRunning retry fail=' + String(retryErr));
            resultOk = false;
          }
        } else {
          resultOk = false;
        }
      }
    });
    return task.then(() => resultOk);
  }

  private static releaseBackgroundTask(immediate: boolean = true): void {
    AvPlayerController.clearBgTaskStopTimer();
    if (!immediate) {
      AvPlayerController.scheduleReleaseBackgroundTask(2500);
      return;
    }
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      AvPlayerController.bgTaskRunning = false;
      AvPlayerController.bgTaskSuspended = false;
      return;
    }
    void AvPlayerController.enqueueBgTaskOp(async () => {
      // 严禁旧实例释放时误杀新活跃播放器的后台长时任务
      if (AvPlayerController.hasLiveBackgroundOwner()) {
        return;
      }
      if (!AvPlayerController.bgTaskRunning && !AvPlayerController.bgTaskSuspended) {
        return;
      }
      try {
        await backgroundTaskManager.stopBackgroundRunning(ctx);
        DiagLog.record('BG', 'stopBackgroundRunning ok');
      } catch (_e) {
      }
      AvPlayerController.bgTaskRunning = false;
      AvPlayerController.bgTaskSuspended = false;
    });
  }

  private static scheduleReleaseBackgroundTask(delayMs: number = 2500): void {
    AvPlayerController.clearBgTaskStopTimer();
    AvPlayerController.bgTaskStopTimer = setTimeout(() => {
      AvPlayerController.bgTaskStopTimer = -1;
      if (!AvPlayerController.hasLiveBackgroundOwner()) {
        AvPlayerController.releaseBackgroundTask(true);
      }
    }, delayMs);
  }

  /** 判断指定控制器是否仍为当前活跃或 AVSession 持有者（防止失活页退后台误干扰其他活跃音频引擎） */
  static isActiveOrSessionOwner(ctrl: AvPlayerController | null): boolean {
    if (ctrl === null || ctrl.disposed) {
      return false;
    }
    if (AvPlayerController.activeOwner === ctrl) {
      return true;
    }
    return AvPlayerController.activeOwner === null && AvPlayerController.sharedSessionOwner === ctrl;
  }

  static isAppInBackground(): boolean {
    return AvPlayerController.appInBackground;
  }

  private static clearActiveAutoPipRef(ctrl: PiPWindow.PiPController | null, owner?: AvPlayerController): void {
    if ((ctrl !== null && AvPlayerController.activeAutoPipCtrl === ctrl) ||
      (owner !== undefined && AvPlayerController.activeAutoPipOwner === owner)) {
      AvPlayerController.activeAutoPipCtrl = null;
      AvPlayerController.activeAutoPipOwner = null;
    }
  }

  /** 切后台/窗口失焦瞬间兜底：若当前无正在播放的视频或已关闭自动画中画开关，同步强制解除系统自动画中画登记 */
  static disarmAutoPiPIfNotPlaying(): void {
    const ctrl: PiPWindow.PiPController | null = AvPlayerController.activeAutoPipCtrl;
    const owner: AvPlayerController | null = AvPlayerController.activeAutoPipOwner;
    if (owner !== null && owner.pipActive) {
      return;
    }
    const keepArmed: boolean = owner !== null &&
      !owner.disposed &&
      !owner.userPausedIntent &&
      !owner.audioOnlyActive &&
      owner.pipAutoStartDesired &&
      owner.pipAutoStartArmed &&
      owner.pipCtrl === ctrl &&
      owner.getState() === 'playing' &&
      PrefsStore.settings().autoSystemPipOnBackground;
    if (keepArmed) {
      return;
    }
    if (owner !== null) {
      owner.pipAutoStartDesired = false;
      owner.pipAutoStartArmed = false;
      owner.clearPipFallbackPauseTimer();
    }
    if (ctrl !== null) {
      AvPlayerController.activeAutoPipCtrl = null;
      AvPlayerController.activeAutoPipOwner = null;
      try {
        ctrl.setAutoStartEnabled(false);
      } catch (_e) {
      }
    }
  }

  /** 关闭自动画中画设置或 Ability 销毁时，同步解除进程内残留的自动画中画登记 */
  static disarmAnyAutoPiPNow(): void {
    const owner: AvPlayerController | null = AvPlayerController.activeAutoPipOwner;
    const ctrl: PiPWindow.PiPController | null = AvPlayerController.activeAutoPipCtrl;
    AvPlayerController.activeAutoPipCtrl = null;
    AvPlayerController.activeAutoPipOwner = null;
    if (owner !== null) {
      owner.pipAutoStartDesired = false;
      owner.pipAutoStartArmed = false;
      owner.clearPipFallbackPauseTimer();
    }
    if (ctrl !== null) {
      try {
        ctrl.setAutoStartEnabled(false);
      } catch (_e) {
      }
    }
    const active: AvPlayerController | null = AvPlayerController.activeOwner;
    if (active !== null && active !== owner) {
      active.disarmAutoPiPNow(true);
    }
  }

  /** 当前活跃播放器是否已就绪自动系统画中画或正处于画中画状态（供退后台/手势过渡瞬间启停纯黑遮幕） */
  static isActiveAutoPiPArmed(): boolean {
    const owner: AvPlayerController | null = AvPlayerController.activeOwner;
    if (owner === null || owner.disposed) {
      return false;
    }
    return owner.pipActive || (owner.pipAutoStartArmed && owner.getState() === 'playing');
  }

  /** 窗口失焦/进入多任务手势瞬间提前预热 AVSession 与后台长时任务（仅在允许后台播放且正在播放时触发，绝不误暂停） */
  static prewarmBackgroundIfAllowed(): void {
    const owner: AvPlayerController | null = AvPlayerController.activeOwner;
    if (owner === null || owner.disposed || !owner.avSessionEnabled) {
      return;
    }
    if (!owner.canPlayInBackground() && !owner.remoteCastActive) {
      return;
    }
    const st: string = owner.getState();
    const activePlayback: boolean = st === 'playing' ||
      (owner.autoPlayNextPrepare && (st === 'initialized' || st === 'prepared'));
    if (!activePlayback && !owner.remoteCastActive) {
      return;
    }
    void owner.ensureAvSession();
    void AvPlayerController.acquireBackgroundTask(false);
  }

  /** 设置页切换「后台播放」开关时立即同步当前活跃播放器的 AVSession 后台模式与长时任务 */
  static syncBackgroundPlaySetting(): void {
    const owner: AvPlayerController | null = AvPlayerController.activeOwner;
    if (owner === null || owner.disposed || !owner.avSessionEnabled) {
      if (!PrefsStore.settings().bgPlay) {
        AvPlayerController.releaseBackgroundTask(true);
      }
      return;
    }
    const st: string = owner.getState();
    const activePlayback: boolean = st === 'playing' ||
      (owner.autoPlayNextPrepare && (st === 'initialized' || st === 'prepared'));
    if (owner.canPlayInBackground() || owner.remoteCastActive) {
      if (activePlayback || owner.remoteCastActive) {
        void owner.ensureAvSession();
        void AvPlayerController.acquireBackgroundTask(false);
      } else if (AvPlayerController.sharedSession !== null) {
        void owner.syncAvSessionBackgroundMode();
      }
    } else {
      if (AvPlayerController.sharedSession !== null) {
        void owner.syncAvSessionBackgroundMode();
      }
      AvPlayerController.releaseBackgroundTask(true);
    }
  }

  /** 由 EntryAbility.onWillBackground / onBackground / onForeground / windowStageEvent 统一通知应用前后台切换（幂等防抖） */
  static notifyAppBackground(inBg: boolean): void {
    const wasInBg: boolean = AvPlayerController.appInBackground;
    AvPlayerController.appInBackground = inBg;
    const owner: AvPlayerController | null = AvPlayerController.activeOwner;
    if (inBg) {
      AvPlayerController.disarmAutoPiPIfNotPlaying();
      if (wasInBg) {
        return;
      }
      if (owner !== null && !owner.disposed) {
        owner.markEnteredBackground();
        if (owner.canPlayInBackground() || owner.remoteCastActive) {
          owner.prepareForBackgroundPlay();
        } else {
          owner.pauseForBackgroundDisabled();
        }
      } else {
        AvPlayerController.releaseBackgroundTask(true);
      }
      return;
    }
    if (!wasInBg) {
      return;
    }
    if (owner !== null && !owner.disposed) {
      void owner.handleForegroundReturn('');
    }
  }

  /** Ability 销毁时注销长时任务监听、释放进程级 AVSession 并清理残留任务 */
  static teardownBackgroundTasks(): void {
    AvPlayerController.disarmAnyAutoPiPNow();
    AvPlayerController.clearBgTaskStopTimer();
    if (AvPlayerController.bgTaskListenersBound) {
      AvPlayerController.bgTaskListenersBound = false;
      try {
        if (AvPlayerController.onBgTaskCancelCb !== null) {
          backgroundTaskManager.off('continuousTaskCancel', AvPlayerController.onBgTaskCancelCb);
        }
      } catch (_ce) {
      }
      try {
        if (AvPlayerController.onBgTaskSuspendCb !== null) {
          backgroundTaskManager.off('continuousTaskSuspend', AvPlayerController.onBgTaskSuspendCb);
        }
      } catch (_se) {
      }
      try {
        if (AvPlayerController.onBgTaskActiveCb !== null) {
          backgroundTaskManager.off('continuousTaskActive', AvPlayerController.onBgTaskActiveCb);
        }
      } catch (_ae) {
      }
      AvPlayerController.onBgTaskCancelCb = null;
      AvPlayerController.onBgTaskSuspendCb = null;
      AvPlayerController.onBgTaskActiveCb = null;
    }
    if (AvPlayerController.sharedSession !== null) {
      const deadSess: avSession.AVSession = AvPlayerController.sharedSession;
      AvPlayerController.sharedSession = null;
      AvPlayerController.sharedSessionActivated = false;
      AvPlayerController.sharedSessionListenersBound = false;
      AvPlayerController.sharedSessionOwner = null;
      AvPlayerController.sharedSessionCmdMask = -1;
      AvPlayerController.sharedSessionCastExtrasSet = false;
      void AvPlayerController.enqueueSessionOp(async () => {
        try {
          await deadSess.deactivate();
        } catch (_de) {
        }
        try {
          await deadSess.destroy();
        } catch (_ds) {
        }
      });
    }
    const ctx = AppCtx.abilityOrNull();
    if (ctx !== null && (AvPlayerController.bgTaskRunning || AvPlayerController.bgTaskSuspended)) {
      void backgroundTaskManager.stopBackgroundRunning(ctx).catch(() => {});
    }
    AvPlayerController.bgTaskRunning = false;
    AvPlayerController.bgTaskSuspended = false;
    AvPlayerController.cachedWantAgent = null;
  }

  static isProxyDashPreferred(): boolean {
    return true;
  }

  static warmPool(): void {
    void LocalMpdServer.shared().warmUp();
    if (AvPlayerController.pooledPlayer !== null || AvPlayerController.poolWarming) {
      return;
    }
    AvPlayerController.poolWarming = true;
    void media.createAVPlayer().then((av: media.AVPlayer) => {
      if (AvPlayerController.pooledPlayer === null) {
        AvPlayerController.pooledPlayer = av;
      } else {
        void av.release().catch(() => {});
      }
    }).catch(() => {}).finally(() => {
      AvPlayerController.poolWarming = false;
    });
  }

  private static async takePooledOrCreate(): Promise<media.AVPlayer> {
    let av: media.AVPlayer | null = AvPlayerController.pooledPlayer;
    if (av !== null) {
      AvPlayerController.pooledPlayer = null;
      let st: string = '';
      try {
        st = av.state;
      } catch (_e) {
      }
      if (st === 'idle') {
        return av;
      }
      void av.release().catch(() => {});
    }
    return media.createAVPlayer();
  }

  private player: media.AVPlayer | null = null;
  private pendingOldRelease: Promise<void> | null = null;
  private createPromise: Promise<void> | null = null;
  private pipCtrl: PiPWindow.PiPController | null = null;
  private pipActive: boolean = false;
  private pipAutoStartArmed: boolean = false;
  private pipAutoStartDesired: boolean = false;
  private pipRestoring: boolean = false;
  private pipComponentController: XComponentController | null = null;
  private pipNavigationId: string = '';
  private pipInitPromise: Promise<PiPWindow.PiPController | null> | null = null;
  private pipEpoch: number = 0;
  private pipFallbackPauseTimer: number = -1;
  private pipStateListener: ((active: boolean, reason: string) => void) | null = null;
  private remoteCastActive: boolean = false;
  private disposed: boolean = false;
  private surfaceId: string = '';
  private boundNativeSurfaceId: string = '';
  private currentState: string = 'idle';
  private prepareStarted: boolean = false;
  private prepareStartedTs: number = 0;
  private hadFatalError: boolean = false;
  private audioOnlyActive: boolean = false;
  private pureAudioStream: boolean = false;
  private pausedByAudioInterrupt: boolean = false;
  private userPausedIntent: boolean = false;
  private lastAudioInterruptTs: number = 0;
  private sessionRebuildingUntil: number = 0;
  private bgAutoRecoverCount: number = 0;
  private bgRecovering: boolean = false;
  private lastBgPrepareTs: number = 0;
  private bgEpoch: number = 0;
  private fgHandledEpoch: number = 0;
  private wasPlayingBeforeBg: boolean = false;
  private pausedForBgDisabled: boolean = false;
  private bgInterruptedByAudioFocus: boolean = false;
  private needsForegroundRecover: boolean = false;
  private needsRebuildOnPlay: boolean = false;
  private bgEnteredAtTs: number = 0;
  private fgHealthTimer: number = -1;
  private resumeVerifyTimer: number = -1;
  private recoverStartedTs: number = 0;
  private metadataAssetId: string = 'balabala_0';
  private metadataDirty: boolean = true;
  private sessionEnsuredForGen: number = 0;
  private pendingSeekMs: number = 0;
  private awaitingInitialSeekPlay: boolean = false;
  private initialSeekTargetMs: number = 0;
  private initialSeekPlayTimer: number = -1;
  private postPlayVerifySeekMs: number = 0;
  private currentSpeed: number = 1.0;
  private appliedNativeSpeedEnum: number = -1;
  private speedChangePending: boolean = false;
  private pendingNativeSpeed: number = -1;
  private speedDoneGuardTimer: number = -1;
  private avSessionSpeedSyncTimer: number = -1;
  private longPressBoostActive: boolean = false;
  private currentVolume: number = 1.0;
  private loopSingle: boolean = false;
  private videoWidth: number = 0;
  private videoHeight: number = 0;
  private actualDecodedWidth: number = 0;
  private actualDecodedHeight: number = 0;
  private activeTargetTrackWidth: number = 0;
  private activeTargetTrackHeight: number = 0;
  private exactQualityActive: boolean = false;
  private autoPlayNextPrepare: boolean = true;
  private stallTimestamps: number[] = [];

  // 多轨道平滑升清/无缝切清晰度状态
  private activeVideoLadder: VideoStreamTrack[] = [];
  private activeQualityId: number = 0;
  private activeIsHdr: boolean = false;
  private pendingUpgradeTarget: VideoStreamTrack | null = null;
  private upgradeTimer: number = -1;
  private upgradeRetryCount: number = 0;

  // 四级自愈兜底链：Direct-DASH -> Proxy-DASH -> HDR/编码降级 DASH -> Direct-MP4（含按需懒拉取与起播超时看门狗）
  private fallbackDirectUrl: string = '';
  private fallbackDirectResolver: (() => Promise<string>) | null = null;
  private fallbackTargetQuality: number = 80;
  private fallbackProxyBundle: PlayStreamBundle | null = null;
  private fallbackProxyLadder: VideoStreamTrack[] = [];
  private fallbackProxyAudio: VideoStreamTrack | null = null;
  private fallbackProxyQuickTrack: VideoStreamTrack | null = null;
  private fallbackAltBundle: PlayStreamBundle | null = null;
  private fallbackAltTrack: VideoStreamTrack | null = null;
  private fallbackAltAudio: VideoStreamTrack | null = null;
  private fallbackStage: number = 0; // 0=主链路, 1=已试反代DASH, 2=已试HDR/编码降级DASH, 3=已试Direct-MP4
  private currentDashMode: string = ''; // 'direct' | 'proxy' | 'mp4'
  private activeDashSid: number = 0;
  private activePrimaryVideoUrl: string = '';
  private activeDirectFailedBeforeFrame: boolean = false;
  private firstFrameEmitted: boolean = false;
  private loadStartTs: number = 0;
  private startupWatchdogTimer: number = -1;
  private deferredSessionTimer: number = -1;

  // 双层代数隔离：loadGen 隔离不同视频切换，attemptGen/sourceGen 隔离旧流异步回调与同次失败重复上报
  private loadGen: number = 0;
  private sourceGen: number = 0;
  private attemptGen: number = 0;
  private activeAttemptGen: number = 0;
  private handledAttemptGen: number = 0;
  private opChain: Promise<void> = Promise.resolve();
  private currentTitle: string = '';
  private currentAuthor: string = '';
  private currentCover: string = '';
  private currentDurationMs: number = 0;
  private avSessionEnabled: boolean = true;
  private compactBufferMode: boolean = false;
  private pendingPromoteAutoPlay: boolean = false;

  // 播中卡加载 / 拖进度卡死自愈状态（保留当前源上下文、实时进度、seekDone 追踪与防死循环节流）
  private lastKnownPosMs: number = 0;
  private lastPosWallTs: number = 0;
  private userPausedAtTs: number = 0;
  private pausedPosSnapshotMs: number = -1;
  private resumeGuardUntilTs: number = 0;
  private resumeAnchorPosMs: number = -1;
  private resumeStartedTs: number = 0;
  private lastTimeUpdateMs: number = -1;
  private lastAdvancePosMs: number = -1;
  private lastProgressAdvanceTs: number = 0;
  private isBufferingNow: boolean = false;
  private bufferingStartTs: number = 0;
  private lastBufferingEndTs: number = 0;
  private bufferingProgressBaseMs: number = -1;
  private prematureCompletedCount: number = 0;
  private lastPrematureCompletedPosMs: number = -1;
  private seekPending: boolean = false;
  private seekTargetMs: number = -1;
  private pendingNextSeekMs: number = -1;
  private seekStartTs: number = 0;
  private midStallWatchdogTimer: number = -1;
  private seekWatchdogTimer: number = -1;
  private progressStallTimer: number = -1;
  private progressWatchLastPosMs: number = -1;
  private progressWatchStallSinceTs: number = 0;
  private midRecoveryCount: number = 0;
  private lastMidRecoveryTs: number = 0;
  private recoveringMidPlayback: boolean = false;
  private activeSourceBundle: PlayStreamBundle | null = null;
  private activeSourceAudio: VideoStreamTrack | null = null;
  private activeSourceDirectUrl: string = '';
  private activeSourceFallbackDirectUrl: string = '';
  private activeSourceFallbackResolver: (() => Promise<string>) | null = null;
  private activeSourceTargetQn: number = 80;
  // 直播专用状态：独立 live.bilibili.com 请求头、多协议/多 CDN 故障转移队列与起播看门狗，严格禁用 seek/setSpeed/loop
  private liveStreamMode: boolean = false;
  private liveCandidates: string[] = [];
  private liveCandidateIdx: number = 0;
  private livePausedAtTs: number = 0;
  private liveStallTimestamps: number[] = [];
  private liveAutoRotateCount: number = 0;
  private lastLiveRotateTs: number = 0;
  private callbacks: PlayerCallbacks;

  constructor(callbacks: PlayerCallbacks) {
    this.callbacks = callbacks;
  }

  isDisposed(): boolean {
    return this.disposed;
  }

  isPureAudioStream(): boolean {
    return this.pureAudioStream;
  }

  /** 是否支持零中断移交至应用内小窗/完整播放页（同实例无缝热切换渲染 Surface，不重拉流、不从头起播） */
  canSeamlessHandoff(): boolean {
    if (this.disposed || this.player === null || this.pureAudioStream || this.hadFatalError) {
      return false;
    }
    const st: string = this.getNativeState(this.player);
    return st === 'playing' || st === 'paused' || st === 'prepared';
  }

  /** 无缝切换宿主页面回调（PlayerPage <-> InAppPipOverlay 共享同一活跃 AVPlayer 时调用） */
  rebindCallbacks(callbacks: PlayerCallbacks): void {
    this.callbacks = callbacks;
    if (AvPlayerController.sharedSession !== null && this.avSessionEnabled &&
      (AvPlayerController.activeOwner === this || AvPlayerController.sharedSessionOwner === this)) {
      void this.syncAvSessionCommands();
    }
  }

  /** 页面退场移交前摘除旧页面回调，保持底层 AVPlayer / AVSession / 后台长时任务持续运行不中断 */
  detachCallbacks(): void {
    this.callbacks = {
      onStateChange: () => {},
      onTimeUpdate: () => {},
      onDuration: () => {},
      onBuffering: () => {},
      onCompleted: () => {},
      onError: () => {}
    };
  }

  getCurrentPosMs(): number {
    return this.getBestResumePosMs();
  }

  getCurrentDurationMs(): number {
    return this.currentDurationMs;
  }

  getActiveQualityId(): number {
    return this.activeQualityId;
  }

  /** 判断当前底层解码画面是否确实已生效为目标清晰度（防止 UI 显示 1080P 但实际仍处于低清或 MP4 兜底时无法重切） */
  isActualResolutionMatched(targetQn: number): boolean {
    if (this.disposed || this.player === null || this.hadFatalError || this.isBufferingNow) {
      return false;
    }
    if (this.activeQualityId !== targetQn) {
      return false;
    }
    if (this.currentDashMode === 'mp4' && targetQn >= 80) {
      return false;
    }
    if (this.actualDecodedWidth > 0 && this.actualDecodedHeight > 0 &&
      this.activeTargetTrackWidth > 0 && this.activeTargetTrackHeight > 0) {
      const actualLong: number = Math.max(this.actualDecodedWidth, this.actualDecodedHeight);
      const targetLong: number = Math.max(this.activeTargetTrackWidth, this.activeTargetTrackHeight);
      if (actualLong < targetLong * 0.85) {
        return false;
      }
    }
    return true;
  }

  getActiveStreamBundle(): PlayStreamBundle | null {
    return this.activeSourceBundle;
  }

  getCurrentSpeed(): number {
    return this.currentSpeed;
  }

  /** 标记当前是否处于长按临时倍速手势期（期间抑制误触发永久降画质重建，并保持代理倍速同步） */
  setLongPressBoostActive(active: boolean): void {
    this.longPressBoostActive = active;
    if (active) {
      this.stallTimestamps = [];
    } else if (this.activeDashSid > 0) {
      LocalMpdServer.shared().setSessionPlaybackSpeed(this.activeDashSid, this.currentSpeed);
    }
  }

  /** 控制是否为本播放器激活系统 AVSession（Story 后台预加载槽位需关闭，防抢占正在播放的视频播控态） */
  setAvSessionEnabled(enabled: boolean): void {
    this.avSessionEnabled = enabled;
    if (!enabled) {
      void this.deactivateAvSessionIfOwner();
    } else if (!this.disposed && this.currentState === 'playing' && AvPlayerController.activeOwner === this) {
      if (this.canPlayInBackground() || this.remoteCastActive) {
        this.flushDeferredAvSession(this.loadGen);
        void AvPlayerController.acquireBackgroundTask(AvPlayerController.appInBackground);
      } else {
        this.scheduleDeferredAvSession(this.loadGen);
      }
    }
  }

  /** 紧凑环形缓冲模式（用于 Story 竖屏多槽位预加载，将环形缓冲收敛至 4MB 防多实例抢带宽与涨内存） */
  setCompactBufferMode(compact: boolean): void {
    this.compactBufferMode = compact;
  }

  isFirstFrameEmitted(): boolean {
    return this.firstFrameEmitted;
  }

  /** 将正在后台预加载或已 prepared 的槽位无缝晋升为自动起播态，免去重建 prepare */
  promoteToAutoPlay(): boolean {
    if (this.disposed) {
      return false;
    }
    this.pendingPromoteAutoPlay = true;
    this.autoPlayNextPrepare = true;
    this.userPausedIntent = false;
    this.claimAudioFocus();
    if (this.player === null) {
      return this.loadGen > 0 && !this.hadFatalError;
    }
    const st: string = this.getNativeState(this.player);
    if (st === 'prepared' || st === 'paused' || st === 'completed' || st === 'playing' || st === 'stopped' || st === 'initialized') {
      return this.play();
    }
    return this.loadGen > 0 && !this.hadFatalError;
  }

  private notifyHdrState(isHdr: boolean): void {
    this.activeIsHdr = isHdr;
    if (this.callbacks.onHdrStateChange !== undefined) {
      this.callbacks.onHdrStateChange(isHdr);
    }
  }

  isHdrActive(): boolean {
    return this.activeIsHdr;
  }

  private async probeTrackHdr(av: media.AVPlayer, gen: number): Promise<void> {
    if (this.disposed || gen !== this.loadGen || this.activeIsHdr) {
      return;
    }
    try {
      const tracks: Array<media.MediaDescription> = await av.getTrackDescription();
      if (this.disposed || gen !== this.loadGen) {
        return;
      }
      for (let i = 0; i < tracks.length; i++) {
        const desc: media.MediaDescription = tracks[i];
        const tType: number = Number(desc[media.MediaDescriptionKey.MD_KEY_TRACK_TYPE] ?? -1);
        if (tType !== media.MediaType.MEDIA_TYPE_VID) {
          continue;
        }
        const hdrRaw: Object | undefined = desc[media.MediaDescriptionKey.MD_KEY_HDR_TYPE];
        if (hdrRaw !== undefined && hdrRaw !== null) {
          if (typeof hdrRaw === 'number' && hdrRaw > 0) {
            this.notifyHdrState(true);
            return;
          }
          const s: string = String(hdrRaw).trim().toLowerCase();
          if (s !== '' && s !== '0' && s !== 'none' && s !== 'sdr' && s !== 'av_hdr_type_none') {
            this.notifyHdrState(true);
            return;
          }
        }
      }
    } catch (_e) {
    }
  }

  private clearUpgradeTimer(): void {
    if (this.upgradeTimer >= 0) {
      clearTimeout(this.upgradeTimer);
      this.upgradeTimer = -1;
    }
  }

  private clearInitialSeekTimer(): void {
    if (this.initialSeekPlayTimer >= 0) {
      clearTimeout(this.initialSeekPlayTimer);
      this.initialSeekPlayTimer = -1;
    }
  }

  private clearSpeedDoneGuardTimer(): void {
    if (this.speedDoneGuardTimer >= 0) {
      clearTimeout(this.speedDoneGuardTimer);
      this.speedDoneGuardTimer = -1;
    }
  }

  private clearAvSessionSpeedSyncTimer(): void {
    if (this.avSessionSpeedSyncTimer >= 0) {
      clearTimeout(this.avSessionSpeedSyncTimer);
      this.avSessionSpeedSyncTimer = -1;
    }
  }

  private resetSpeedTransitionState(): void {
    this.appliedNativeSpeedEnum = -1;
    this.speedChangePending = false;
    this.pendingNativeSpeed = -1;
    this.clearSpeedDoneGuardTimer();
    this.clearAvSessionSpeedSyncTimer();
  }

  private scheduleAvSessionSpeedSync(): void {
    this.clearAvSessionSpeedSyncTimer();
    if (AvPlayerController.sharedSession === null || !this.avSessionEnabled || this.disposed) {
      return;
    }
    this.avSessionSpeedSyncTimer = setTimeout(() => {
      this.avSessionSpeedSyncTimer = -1;
      if (this.disposed || this.player === null || AvPlayerController.sharedSession === null || !this.avSessionEnabled) {
        return;
      }
      const st: string = this.getNativeState(this.player);
      void this.syncAvSessionState(st === 'playing', this.getBestResumePosMs());
    }, 240);
  }

  /** 串行化并去重原生 AVPlayer.setSpeed 调用，等待 speedDone（450ms 超时兜底）防止手势连切倍速引发音画同步重建卡顿 */
  private applyNativeSpeed(av: media.AVPlayer, speed: number, syncSession: boolean): void {
    const targetEnum: media.PlaybackSpeed = this.mapSpeed(speed);
    if (!this.speedChangePending && this.appliedNativeSpeedEnum === targetEnum) {
      return;
    }
    if (this.speedChangePending) {
      this.pendingNativeSpeed = speed;
      return;
    }
    this.speedChangePending = true;
    this.pendingNativeSpeed = -1;
    this.clearSpeedDoneGuardTimer();
    this.speedDoneGuardTimer = setTimeout(() => {
      this.speedDoneGuardTimer = -1;
      this.speedChangePending = false;
      if (this.disposed || this.player !== av) {
        this.pendingNativeSpeed = -1;
        return;
      }
      const queued: number = this.pendingNativeSpeed;
      this.pendingNativeSpeed = -1;
      if (queued > 0 && this.mapSpeed(queued) !== this.appliedNativeSpeedEnum) {
        const stNow: string = this.getNativeState(av);
        if (stNow === 'prepared' || stNow === 'playing' || stNow === 'paused') {
          this.applyNativeSpeed(av, queued, true);
        }
      }
    }, 450);
    try {
      av.setSpeed(targetEnum);
      this.appliedNativeSpeedEnum = targetEnum;
    } catch (err) {
      this.speedChangePending = false;
      this.pendingNativeSpeed = -1;
      this.clearSpeedDoneGuardTimer();
      DiagLog.record('PLAYER', 'setSpeed err target=' + String(speed) + ' err=' + String(err));
      return;
    }
    if (syncSession && AvPlayerController.sharedSession !== null && this.avSessionEnabled) {
      this.scheduleAvSessionSpeedSync();
    }
  }

  private clearStartupWatchdog(): void {
    this.clearInitialSeekTimer();
    if (this.startupWatchdogTimer >= 0) {
      clearTimeout(this.startupWatchdogTimer);
      this.startupWatchdogTimer = -1;
    }
    if (this.deferredSessionTimer >= 0) {
      clearTimeout(this.deferredSessionTimer);
      this.deferredSessionTimer = -1;
    }
  }

  private clearFgHealthTimer(): void {
    if (this.fgHealthTimer >= 0) {
      clearTimeout(this.fgHealthTimer);
      this.fgHealthTimer = -1;
    }
  }

  private clearResumeVerifyWatchdog(): void {
    if (this.resumeVerifyTimer >= 0) {
      clearTimeout(this.resumeVerifyTimer);
      this.resumeVerifyTimer = -1;
    }
  }

  /** 用户点击继续播放后 1.8s 活性校验：若未能切入 playing 或时间轴冻结，自动原位重建续播，彻底消除“点继续播放无效” */
  private armResumeVerifyWatchdog(gen: number, attempt: number, basePosMs: number): void {
    this.clearResumeVerifyWatchdog();
    if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen ||
      this.player === null || !this.hasRecoverableSource()) {
      return;
    }
    const baseAdvTs: number = this.lastProgressAdvanceTs;
    this.resumeVerifyTimer = setTimeout(() => {
      this.resumeVerifyTimer = -1;
      if (this.disposed || this.userPausedIntent || gen !== this.loadGen || attempt !== this.attemptGen ||
        this.player === null || this.recoveringMidPlayback) {
        return;
      }
      const av: media.AVPlayer = this.player;
      const curSt: string = this.getNativeState(av);
      if (curSt === 'completed') {
        return;
      }
      if (curSt !== 'playing') {
        DiagLog.record('PLAYER', 'resume-verify stuck state=' + curSt + ' -> recover');
        void this.recoverPlaybackAt(this.liveStreamMode ? 0 : this.getBestResumePosMs(), 'resume-stuck-' + curSt, true, true);
        return;
      }
      if (this.isBufferingNow) {
        return;
      }
      let nativeCur: number = -1;
      try {
        const raw: number = av.currentTime;
        if (Number.isFinite(raw) && raw >= 0) {
          nativeCur = Math.floor(raw);
        }
      } catch (_ce) {
      }
      const advanced: boolean = (nativeCur >= 0 && Math.abs(nativeCur - basePosMs) >= 120) ||
        (this.lastProgressAdvanceTs > baseAdvTs);
      if (!advanced && (this.currentDurationMs <= 0 || basePosMs < this.currentDurationMs - 2000)) {
        DiagLog.record('PLAYER', 'resume-verify frozen pos=' + String(basePosMs) + ' -> recover');
        void this.recoverPlaybackAt(this.liveStreamMode ? 0 : this.getBestResumePosMs(), 'resume-frozen', true, true);
      }
    }, 1800);
  }

  private clearMidRecoveryWatchdogs(): void {
    if (this.midStallWatchdogTimer >= 0) {
      clearTimeout(this.midStallWatchdogTimer);
      this.midStallWatchdogTimer = -1;
    }
    if (this.seekWatchdogTimer >= 0) {
      clearTimeout(this.seekWatchdogTimer);
      this.seekWatchdogTimer = -1;
    }
  }

  private clearProgressStallWatchdog(): void {
    if (this.progressStallTimer >= 0) {
      clearInterval(this.progressStallTimer);
      this.progressStallTimer = -1;
    }
    this.progressWatchLastPosMs = -1;
    this.progressWatchStallSinceTs = 0;
  }

  private armProgressStallWatchdog(gen: number, attempt: number): void {
    this.clearProgressStallWatchdog();
    if (this.disposed || AvPlayerController.appInBackground || gen !== this.loadGen || attempt !== this.attemptGen ||
      this.player === null || AvPlayerController.activeOwner !== this || this.liveStreamMode ||
      !this.hasRecoverableSource()) {
      return;
    }
    this.progressWatchLastPosMs = this.getBestResumePosMs();
    this.progressWatchStallSinceTs = 0;
    this.progressStallTimer = setInterval(() => {
      if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen ||
        this.player === null || AvPlayerController.activeOwner !== this) {
        this.clearProgressStallWatchdog();
        return;
      }
      if (AvPlayerController.appInBackground || this.userPausedIntent || this.liveStreamMode ||
        this.recoveringMidPlayback || !this.firstFrameEmitted || this.seekPending) {
        this.progressWatchLastPosMs = -1;
        this.progressWatchStallSinceTs = 0;
        return;
      }
      if (this.isBufferingNow && this.midStallWatchdogTimer >= 0) {
        this.progressWatchStallSinceTs = 0;
        return;
      }
      const av: media.AVPlayer = this.player;
      const st: string = this.getNativeState(av);
      if (st !== 'playing') {
        if (st === 'paused' || st === 'stopped' || st === 'completed' || st === 'idle' || st === 'error' || st === 'released') {
          this.clearProgressStallWatchdog();
        }
        return;
      }
      let curMs: number = -1;
      try {
        const rawCur: number = av.currentTime;
        if (Number.isFinite(rawCur) && rawCur >= 0) {
          curMs = Math.floor(rawCur);
        }
      } catch (_ce) {
      }
      if (curMs < 0) {
        return;
      }
      if (this.currentDurationMs > 0 && curMs >= this.currentDurationMs - 2500) {
        this.progressWatchLastPosMs = curMs;
        this.progressWatchStallSinceTs = 0;
        return;
      }
      if (this.progressWatchLastPosMs < 0 || (curMs - this.progressWatchLastPosMs) >= 100) {
        this.progressWatchLastPosMs = curMs;
        this.progressWatchStallSinceTs = 0;
        return;
      }
      const now: number = Date.now();
      if (this.progressWatchStallSinceTs <= 0) {
        this.progressWatchStallSinceTs = now;
        return;
      }
      const frozenMs: number = now - this.progressWatchStallSinceTs;
      if (frozenMs < 4800) {
        return;
      }
      const proxyDead: boolean = this.currentDashMode === 'proxy' &&
        this.activeDashSid > 0 &&
        !LocalMpdServer.shared().isSessionAlive(this.activeDashSid);
      const proxyErr: boolean = this.currentDashMode === 'proxy' &&
        this.activeDashSid > 0 &&
        LocalMpdServer.shared().hasSessionUpstreamError(this.activeDashSid);
      if (proxyDead || proxyErr) {
        const why: string = proxyDead ? 'silent-stall-proxy-dead' : 'silent-stall-proxy-err';
        DiagLog.record('PLAYER', 'silent-stall-watchdog reason=' + why + ' frozen=' + String(frozenMs) + 'ms pos=' + String(curMs));
        this.clearProgressStallWatchdog();
        void this.recoverPlaybackAt(this.getBestResumePosMs(), why, true, false);
        return;
      }
      void av.getPlaybackInfo().then((info: media.PlaybackInfo) => {
        if (this.disposed || AvPlayerController.appInBackground || gen !== this.loadGen || attempt !== this.attemptGen ||
          this.player !== av || this.recoveringMidPlayback || this.userPausedIntent || this.seekPending) {
          return;
        }
        if (this.getNativeState(av) !== 'playing') {
          return;
        }
        let checkCur: number = -1;
        try {
          const rawCheck: number = av.currentTime;
          if (Number.isFinite(rawCheck) && rawCheck >= 0) {
            checkCur = Math.floor(rawCheck);
          }
        } catch (_ce2) {
        }
        if (checkCur >= 0 && (checkCur - curMs) >= 100) {
          this.progressWatchLastPosMs = checkCur;
          this.progressWatchStallSinceTs = 0;
          return;
        }
        const curRate: number = Number(info[media.PlaybackInfoKey.DOWNLOAD_RATE] ?? 0);
        if (frozenMs >= 9500 || curRate < 64000) {
          DiagLog.record('PLAYER', 'silent-stall-watchdog frozen=' + String(frozenMs) + 'ms pos=' + String(curMs) +
            ' rate=' + String(curRate));
          this.clearProgressStallWatchdog();
          void this.recoverPlaybackAt(this.getBestResumePosMs(), 'silent-play-stall', true, false);
        }
      }).catch(() => {
        if (!this.disposed && !AvPlayerController.appInBackground && gen === this.loadGen &&
          attempt === this.attemptGen && !this.recoveringMidPlayback && !this.userPausedIntent && !this.seekPending) {
          DiagLog.record('PLAYER', 'silent-stall-watchdog frozen=' + String(frozenMs) + 'ms pos=' + String(curMs) + ' info-err');
          this.clearProgressStallWatchdog();
          void this.recoverPlaybackAt(this.getBestResumePosMs(), 'silent-play-stall', true, false);
        }
      });
    }, 2500);
  }

  private resetBufferingTracking(): void {
    this.isBufferingNow = false;
    this.bufferingStartTs = 0;
    this.bufferingProgressBaseMs = -1;
    this.seekPending = false;
    this.seekTargetMs = -1;
    this.pendingNextSeekMs = -1;
    this.seekStartTs = 0;
    this.awaitingInitialSeekPlay = false;
    this.clearInitialSeekTimer();
    this.clearFgHealthTimer();
    this.clearResumeVerifyWatchdog();
    this.clearMidRecoveryWatchdogs();
    this.clearProgressStallWatchdog();
  }

  private getBestResumePosMs(): number {
    if (this.player !== null) {
      try {
        const cur: number = this.player.currentTime;
        if (Number.isFinite(cur) && cur > 0) {
          this.lastKnownPosMs = Math.max(0, Math.floor(cur));
          return this.lastKnownPosMs;
        }
      } catch (_e) {
      }
    }
    return Math.max(0, Math.floor(this.lastKnownPosMs));
  }

  private hasRecoverableSource(): boolean {
    return this.activeSourceBundle !== null ||
      this.activeSourceDirectUrl !== '' ||
      this.activeSourceFallbackDirectUrl !== '' ||
      this.activeSourceFallbackResolver !== null ||
      this.callbacks.onRefreshStream !== undefined;
  }

  private armMidStallWatchdog(gen: number, attempt: number, graceExtended: boolean = false): void {
    if (this.midStallWatchdogTimer >= 0) {
      clearTimeout(this.midStallWatchdogTimer);
      this.midStallWatchdogTimer = -1;
    }
    if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen ||
      !this.firstFrameEmitted || this.currentState !== 'playing' ||
      AvPlayerController.activeOwner !== this || this.recoveringMidPlayback || !this.hasRecoverableSource()) {
      return;
    }
    const waitMs: number = this.liveStreamMode
      ? (graceExtended ? 4000 : 5200)
      : (graceExtended ? 4500 : 5500);
    this.midStallWatchdogTimer = setTimeout(() => {
      this.midStallWatchdogTimer = -1;
      if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen ||
        this.player === null || this.recoveringMidPlayback || AvPlayerController.activeOwner !== this) {
        return;
      }
      const av: media.AVPlayer = this.player;
      const st: string = this.getNativeState(av);
      if (st !== 'playing') {
        return;
      }
      if (!this.isBufferingNow) {
        return;
      }
      const now: number = Date.now();
      // 后台期间 UI 回调可能节流，额外校验原生 currentTime 推进，杜绝后台正常播放被误判卡顿并重建重播
      let nativeAdvanced: boolean = false;
      try {
        const curNative: number = av.currentTime;
        if (Number.isFinite(curNative) && this.bufferingProgressBaseMs >= 0 && (curNative - this.bufferingProgressBaseMs) >= 350) {
          nativeAdvanced = true;
          this.lastKnownPosMs = Math.max(this.lastKnownPosMs, Math.floor(curNative));
        }
      } catch (_ce) {
      }
      if (nativeAdvanced || (this.bufferingStartTs > 0 &&
        this.lastProgressAdvanceTs > this.bufferingStartTs + 500 &&
        (now - this.lastProgressAdvanceTs) < 2500)) {
        this.isBufferingNow = false;
        this.bufferingStartTs = 0;
        this.callbacks.onBuffering(false);
        return;
      }
      const proxyDead: boolean = this.currentDashMode === 'proxy' &&
        this.activeDashSid > 0 &&
        !LocalMpdServer.shared().isSessionAlive(this.activeDashSid);
      const proxyErr: boolean = this.currentDashMode === 'proxy' &&
        this.activeDashSid > 0 &&
        LocalMpdServer.shared().hasSessionUpstreamError(this.activeDashSid);
      if (proxyDead || proxyErr || graceExtended) {
        const why: string = proxyDead ? 'proxy-dead' : (proxyErr ? 'proxy-upstream-err' : 'mid-buffering-timeout');
        if (this.liveStreamMode && this.activePrimaryVideoUrl !== '') {
          NetUtil.reportHostSlow(this.activePrimaryVideoUrl);
          if (this.rotateToNextLiveCandidate(gen, 'live-mid-stall-timeout')) {
            return;
          }
        }
        void this.recoverPlaybackAt(this.getBestResumePosMs(), why, true, false);
        return;
      }
      void av.getPlaybackInfo().then((info: media.PlaybackInfo) => {
        if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen ||
          this.player !== av || this.recoveringMidPlayback || !this.isBufferingNow) {
          return;
        }
        if (this.getNativeState(av) !== 'playing') {
          return;
        }
        const curRate: number = Number(info[media.PlaybackInfoKey.DOWNLOAD_RATE] ?? 0);
        if (curRate >= 64000) {
          // 弱网高码率确有实时下载流量，再给 1 次宽限期防误杀，超时仍卡死则切线/原位自愈（不采信历史平均速率防掩盖瞬时断流）
          this.armMidStallWatchdog(gen, attempt, true);
        } else {
          if (this.liveStreamMode && this.activePrimaryVideoUrl !== '') {
            NetUtil.reportHostSlow(this.activePrimaryVideoUrl);
            if (this.rotateToNextLiveCandidate(gen, 'live-mid-stall-zero-rate')) {
              return;
            }
          }
          void this.recoverPlaybackAt(this.getBestResumePosMs(), 'mid-buffering-stall', true, false);
        }
      }).catch(() => {
        if (!this.disposed && gen === this.loadGen && attempt === this.attemptGen &&
          this.isBufferingNow && !this.recoveringMidPlayback) {
          if (this.liveStreamMode && this.activePrimaryVideoUrl !== '') {
            NetUtil.reportHostSlow(this.activePrimaryVideoUrl);
            if (this.rotateToNextLiveCandidate(gen, 'live-mid-stall-err')) {
              return;
            }
          }
          void this.recoverPlaybackAt(this.getBestResumePosMs(), 'mid-buffering-stall', true, false);
        }
      });
    }, waitMs);
  }

  private armSeekWatchdog(gen: number, attempt: number, targetMs: number, wantAutoPlay: boolean): void {
    if (this.seekWatchdogTimer >= 0) {
      clearTimeout(this.seekWatchdogTimer);
      this.seekWatchdogTimer = -1;
    }
    if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen || !this.hasRecoverableSource()) {
      return;
    }
    this.seekWatchdogTimer = setTimeout(() => {
      this.seekWatchdogTimer = -1;
      if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen ||
        this.player === null || this.recoveringMidPlayback || !this.seekPending) {
        return;
      }
      const st: string = this.getNativeState(this.player);
      // 若期间虽未收到 seekDone 但播放时间已推进至目标附近，视为已恢复并清理卡死态
      if (this.seekStartTs > 0 &&
        this.lastProgressAdvanceTs > this.seekStartTs + 300 &&
        Math.abs(this.lastKnownPosMs - targetMs) <= 20000) {
        this.seekPending = false;
        this.seekTargetMs = -1;
        if (this.isBufferingNow && st === 'playing') {
          this.isBufferingNow = false;
          this.bufferingStartTs = 0;
          this.callbacks.onBuffering(false);
        }
        return;
      }
      void this.recoverPlaybackAt(targetMs, 'seek-stall-timeout', wantAutoPlay, true);
    }, 4500);
  }

  /** 将当前卡顿/超时的 CDN 节点标记降权并清理对应预热槽，确保自愈切流时立即轮换到健康云镜像 */
  private reportActiveHostsFailed(reason: string): void {
    if (this.liveStreamMode) {
      return;
    }
    const hostsReported: string[] = [];
    const penalize = (url: string): void => {
      if (url === '') {
        return;
      }
      const host: string = NetUtil.extractHost(url);
      if (host !== '' && !host.startsWith('127.0.0.1') && hostsReported.indexOf(host) < 0) {
        hostsReported.push(host);
        NetUtil.reportHostFailure(url);
      }
    };
    if (this.currentDashMode === 'proxy' && this.activeDashSid > 0) {
      const activeUrls: string[] = LocalMpdServer.shared().getSessionActiveUrls(this.activeDashSid);
      for (let i = 0; i < activeUrls.length; i++) {
        penalize(activeUrls[i]);
      }
      LocalMpdServer.shared().clearSessionHeadSlots(this.activeDashSid);
    }
    penalize(this.activePrimaryVideoUrl);
    if (hostsReported.length > 0) {
      DiagLog.record('PLAYER', 'penalize-cdn reason=' + reason + ' hosts=' + hostsReported.join(','));
    }
  }

  /**
   * 播中异常卡加载 / 拖进度卡死原位自愈：
   * 1. 对当前卡顿的 CDN 节点降权并清理陈旧预热槽，重置底层 rcp HTTP/2 连接池并确保 127.0.0.1 代理健康；
   * 2. 若代理上游已报 4xx/5xx 或 URL 疑似过期（或第 2 次自愈），向页面请求刷新最新带签名流地址并从 targetMs 续播；
   * 3. 否则直接销毁疑似卡死的原生 AVPlayer 实例（forceRebuild=true），单轨无切轨竞争原位重建并续播到精确时间点。
   */
  private async recoverPlaybackAt(
    targetMs: number,
    reason: string,
    autoPlay: boolean,
    userTriggered: boolean
  ): Promise<void> {
    if (this.disposed || this.recoveringMidPlayback || !this.hasRecoverableSource()) {
      return;
    }
    const now: number = Date.now();
    if ((now - this.lastMidRecoveryTs) > 90000) {
      this.midRecoveryCount = 0;
    }
    if (!userTriggered && this.midRecoveryCount >= 3) {
      DiagLog.record('PLAYER', 'mid-recover budget exhausted reason=' + reason);
      this.isBufferingNow = false;
      this.bufferingStartTs = 0;
      this.callbacks.onBuffering(false);
      this.callbacks.onError('当前线路加载超时，请点击重试或切换播放线路');
      return;
    }
    if (userTriggered) {
      if ((now - this.lastMidRecoveryTs) < 800) {
        return;
      }
      // 用户主动点击继续播放/拖拽自愈始终重置自动重试配额，杜绝配额耗尽后无法恢复
      this.midRecoveryCount = 0;
    }
    const gen: number = this.loadGen;
    if (gen <= 0) {
      return;
    }
    this.recoveringMidPlayback = true;
    this.recoverStartedTs = now;
    this.midRecoveryCount += 1;
    this.lastMidRecoveryTs = now;
    this.clearUpgradeTimer();
    this.clearStartupWatchdog();
    this.clearFgHealthTimer();
    this.clearResumeVerifyWatchdog();
    this.clearMidRecoveryWatchdogs();
    this.clearProgressStallWatchdog();
    this.pendingUpgradeTarget = null;
    this.seekPending = false;
    this.seekTargetMs = -1;
    this.pendingNextSeekMs = -1;
    this.lastTimeUpdateMs = -1;
    this.lastAdvancePosMs = -1;

    const resumeMs: number = this.liveStreamMode ? 0 : Math.max(0, Math.floor(targetMs));
    this.lastKnownPosMs = resumeMs;
    this.lastPosWallTs = now;
    this.userPausedAtTs = 0;
    this.pausedPosSnapshotMs = -1;
    this.resumeGuardUntilTs = 0;
    this.resumeAnchorPosMs = -1;
    this.resumeStartedTs = 0;
    const hadUpstreamErr: boolean = !this.liveStreamMode && this.currentDashMode === 'proxy' &&
      this.activeDashSid > 0 &&
      LocalMpdServer.shared().hasSessionUpstreamError(this.activeDashSid);

    // 仅在网络卡加载 / 拉流超时 / 播中报错 / 假完播断流场景降权故障 CDN，避开纯前后台/Surface 重建误伤健康节点
    const isNetworkStallReason: boolean = reason.indexOf('stall') >= 0 ||
      reason.indexOf('timeout') >= 0 ||
      reason.indexOf('upstream') >= 0 ||
      reason.indexOf('error') >= 0 ||
      reason.indexOf('premature') >= 0 ||
      reason.indexOf('frozen') >= 0;
    if (isNetworkStallReason) {
      this.reportActiveHostsFailed(reason);
    }

    DiagLog.record(
      'PLAYER',
      'mid-recover #' + String(this.midRecoveryCount) + ' reason=' + reason +
        ' pos=' + String(resumeMs) + 'ms mode=' + this.currentDashMode +
        ' upErr=' + (hadUpstreamErr ? '1' : '0')
    );

    this.isBufferingNow = true;
    this.bufferingStartTs = Date.now();
    this.bufferingProgressBaseMs = resumeMs;
    this.callbacks.onBuffering(true);

    try {
      if (!this.liveStreamMode) {
        LocalMpdServer.shared().recycleMediaSession();
        await LocalMpdServer.shared().ensureHealthy();
        if (this.disposed || gen !== this.loadGen) {
          return;
        }
      }

      const shouldRefreshFromApi: boolean = this.callbacks.onRefreshStream !== undefined &&
        (this.liveStreamMode || hadUpstreamErr || this.midRecoveryCount >= 2 ||
          (this.pureAudioStream && reason.indexOf('premature') >= 0 && this.midRecoveryCount >= 1) ||
          this.activeSourceBundle === null);
      if (shouldRefreshFromApi && this.callbacks.onRefreshStream !== undefined) {
        let refreshed: boolean = false;
        try {
          refreshed = await this.callbacks.onRefreshStream(resumeMs);
        } catch (_re) {
          refreshed = false;
        }
        if (refreshed || this.disposed || gen !== this.loadGen) {
          return;
        }
      }

      const nextAttempt: number = ++this.attemptGen;
      this.firstFrameEmitted = false;
      this.hadFatalError = true;
      this.prepareStarted = false;
      this.pendingSeekMs = this.liveStreamMode ? 0 : resumeMs;
      this.autoPlayNextPrepare = autoPlay;
      if (autoPlay) {
        this.claimAudioFocus();
      }

      if (!this.liveStreamMode && this.activeSourceBundle !== null && !this.audioOnlyActive && this.currentDashMode !== 'mp4') {
        const bundle: PlayStreamBundle = this.activeSourceBundle;
        const cfg: AppSettings = PrefsStore.settings();
        const targetQn: number = this.activeQualityId > 0 ? this.activeQualityId : this.activeSourceTargetQn;
        const pickedRaw: VideoStreamTrack = this.pickBestVideoTrack(
          bundle.dashVideos,
          targetQn,
          cfg.preferVideoCodec,
          false,
          cfg.hdrPlayEnabled,
          this.exactQualityActive
        );
        const targetTrack: VideoStreamTrack = this.cloneTrackWithCdn(pickedRaw, cfg, false);
        const audioTrack: VideoStreamTrack | null = this.activeSourceAudio !== null
          ? this.cloneTrackWithCdn(this.activeSourceAudio, cfg, true)
          : null;
        const nextMode: string = (this.currentDashMode === 'proxy' && this.midRecoveryCount >= 2)
          ? 'direct'
          : 'proxy';
        this.fallbackStage = nextMode === 'proxy' ? 0 : 1;
        this.activeVideoLadder = [targetTrack];
        this.activeQualityId = targetTrack.id;
        this.actualDecodedWidth = 0;
        this.actualDecodedHeight = 0;
        this.activeTargetTrackWidth = targetTrack.width;
        this.activeTargetTrackHeight = targetTrack.height;
        this.activePrimaryVideoUrl = targetTrack.baseUrl;
        this.fallbackProxyBundle = nextMode === 'proxy' ? bundle : null;
        this.fallbackProxyLadder = nextMode === 'proxy' ? [targetTrack] : [];
        this.fallbackProxyAudio = nextMode === 'proxy' ? audioTrack : null;
        this.fallbackProxyQuickTrack = null;
        this.fallbackDirectUrl = this.activeSourceFallbackDirectUrl;
        this.fallbackDirectResolver = this.activeSourceFallbackResolver;
        await this.loadDashSession(gen, nextAttempt, bundle, [targetTrack], audioTrack, null, nextMode, true);
        return;
      }

      const directUrl: string = this.activeSourceDirectUrl !== ''
        ? this.activeSourceDirectUrl
        : this.activeSourceFallbackDirectUrl;
      if (directUrl !== '') {
        this.fallbackStage = 3;
        await this.loadDirectUrlInternal(gen, nextAttempt, directUrl, resumeMs, true, this.liveStreamMode);
        return;
      }
      if (this.activeSourceFallbackResolver !== null) {
        const resolvedMp4: string = await this.activeSourceFallbackResolver();
        if (!this.disposed && gen === this.loadGen && nextAttempt === this.attemptGen && resolvedMp4 !== '') {
          this.fallbackStage = 3;
          await this.loadDirectUrlInternal(gen, nextAttempt, resolvedMp4, resumeMs, true);
        }
      }
    } finally {
      this.recoveringMidPlayback = false;
      this.recoverStartedTs = 0;
    }
  }

  /** 当前控制器是否允许在退后台/息屏期间继续播放（听视频模式、画中画、退后台自动画中画就绪或开启「后台播放」设置） */
  canPlayInBackground(): boolean {
    return this.audioOnlyActive || this.pipActive || this.isAutoPiPArmed() || PrefsStore.settings().bgPlay;
  }

  isPipActive(): boolean {
    return this.pipActive;
  }

  isAutoPiPArmed(): boolean {
    return this.pipAutoStartArmed && this.pipCtrl !== null && !this.audioOnlyActive;
  }

  setPipStateListener(listener: ((active: boolean, reason: string) => void) | null): void {
    this.pipStateListener = listener;
  }

  private clearPipFallbackPauseTimer(): void {
    if (this.pipFallbackPauseTimer >= 0) {
      clearTimeout(this.pipFallbackPauseTimer);
      this.pipFallbackPauseTimer = -1;
    }
  }

  /** 记录应用切入后台时的播放快照，供切回前台时精准决定是否恢复及触发卡死巡检（同一后台周期内幂等，避免 onHidden 先暂停后再覆写快照） */
  private markEnteredBackground(): void {
    this.clearFgHealthTimer();
    this.clearProgressStallWatchdog();
    if (this.bgEpoch > this.fgHandledEpoch) {
      return;
    }
    this.clearPipFallbackPauseTimer();
    this.bgEpoch += 1;
    this.bgEnteredAtTs = Date.now();
    this.bgInterruptedByAudioFocus = false;
    const st: string = this.getState();
    this.wasPlayingBeforeBg = !this.userPausedIntent &&
      (st === 'playing' || (this.autoPlayNextPrepare && (st === 'initialized' || st === 'prepared')));
    // 仅依靠自动系统画中画（未开启纯音频后台播放）时：若系统侧画中画开关关闭或息屏未实际拉起浮窗，900ms 后自动兜底暂停避免后台偷跑声音
    if (this.wasPlayingBeforeBg &&
      this.isAutoPiPArmed() &&
      !this.pipActive &&
      !PrefsStore.settings().bgPlay &&
      !this.audioOnlyActive &&
      !this.remoteCastActive) {
      const snapEpoch: number = this.bgEpoch;
      this.pipFallbackPauseTimer = setTimeout(() => {
        this.pipFallbackPauseTimer = -1;
        if (this.disposed || !AvPlayerController.appInBackground || this.bgEpoch !== snapEpoch) {
          return;
        }
        if (!this.pipActive && !PrefsStore.settings().bgPlay && !this.audioOnlyActive && !this.remoteCastActive) {
          DiagLog.record('PLAYER', 'auto-PiP did not start in background, pausing playback');
          this.pauseForBackgroundDisabled();
        }
      }, 900);
    }
  }

  /** 切回前台后的播放活性巡检：若状态看似 playing 或恢复后长时间零推进，自动原位重建续播 */
  private armForegroundHealthWatchdog(gen: number, attempt: number, delayMs: number, graceExtended: boolean): void {
    this.clearFgHealthTimer();
    if (this.disposed || AvPlayerController.appInBackground || gen !== this.loadGen || attempt !== this.attemptGen ||
      this.player === null || AvPlayerController.activeOwner !== this || this.recoveringMidPlayback ||
      !this.hasRecoverableSource() || this.userPausedIntent) {
      return;
    }
    const basePos: number = this.getBestResumePosMs();
    const baseAdvTs: number = this.lastProgressAdvanceTs;
    if (!this.liveStreamMode && this.currentDurationMs > 0 && basePos >= this.currentDurationMs - 2500) {
      return;
    }
    this.fgHealthTimer = setTimeout(() => {
      this.fgHealthTimer = -1;
      if (this.disposed || AvPlayerController.appInBackground || gen !== this.loadGen || attempt !== this.attemptGen ||
        this.player === null || AvPlayerController.activeOwner !== this || this.recoveringMidPlayback ||
        this.userPausedIntent) {
        return;
      }
      const av: media.AVPlayer = this.player;
      const st: string = this.getNativeState(av);
      if (st === 'completed') {
        return;
      }
      if (st === 'stopped' || st === 'error' || st === 'idle' || st === 'released') {
        void this.recoverPlaybackAt(this.getBestResumePosMs(), 'fg-watchdog-' + st, true, false);
        return;
      }
      if (st !== 'playing') {
        if (!this.bgInterruptedByAudioFocus && (st === 'paused' || st === 'prepared')) {
          if (!graceExtended) {
            this.play();
            this.armForegroundHealthWatchdog(gen, attempt, 2200, true);
          } else {
            void this.recoverPlaybackAt(this.getBestResumePosMs(), 'fg-watchdog-stuck-' + st, true, false);
          }
        }
        return;
      }
      let nativeCur: number = -1;
      try {
        const cur: number = av.currentTime;
        if (Number.isFinite(cur) && cur >= 0) {
          nativeCur = Math.floor(cur);
        }
      } catch (_ce) {
      }
      const advanced: boolean = (nativeCur >= 0 && (nativeCur - basePos) >= 200) ||
        this.lastProgressAdvanceTs > baseAdvTs;
      if (advanced) {
        return;
      }
      const proxyDead: boolean = this.currentDashMode === 'proxy' &&
        this.activeDashSid > 0 &&
        !LocalMpdServer.shared().isSessionAlive(this.activeDashSid);
      const proxyErr: boolean = this.currentDashMode === 'proxy' &&
        this.activeDashSid > 0 &&
        LocalMpdServer.shared().hasSessionUpstreamError(this.activeDashSid);
      if (proxyDead || proxyErr || graceExtended) {
        const why: string = proxyDead ? 'fg-watchdog-proxy-dead' : (proxyErr ? 'fg-watchdog-proxy-err' : 'fg-watchdog-frozen');
        void this.recoverPlaybackAt(this.getBestResumePosMs(), why, true, false);
        return;
      }
      void av.getPlaybackInfo().then((info: media.PlaybackInfo) => {
        if (this.disposed || AvPlayerController.appInBackground || gen !== this.loadGen || attempt !== this.attemptGen ||
          this.player !== av || this.recoveringMidPlayback || this.userPausedIntent) {
          return;
        }
        if (this.getNativeState(av) !== 'playing') {
          return;
        }
        const curRate: number = Number(info[media.PlaybackInfoKey.DOWNLOAD_RATE] ?? 0);
        if ((this.isBufferingNow && curRate >= 64000) || (this.liveStreamMode && curRate >= 16000)) {
          this.armForegroundHealthWatchdog(gen, attempt, 3000, true);
        } else {
          void this.recoverPlaybackAt(this.getBestResumePosMs(), 'fg-watchdog-frozen', true, false);
        }
      }).catch(() => {
        if (!this.disposed && !AvPlayerController.appInBackground && gen === this.loadGen &&
          attempt === this.attemptGen && !this.recoveringMidPlayback && !this.userPausedIntent) {
          void this.recoverPlaybackAt(this.getBestResumePosMs(), 'fg-watchdog-frozen', true, false);
        }
      });
    }, delayMs);
  }

  /**
   * 应用从后台切回前台后的统一恢复入口（供 EntryAbility.onForeground、PlayerPage/StoryPage.onShown、InAppPipOverlay 幂等调用）：
   * 1. 重绑最新有效 XComponent Surface（避免后台 Surface 销毁重建后黑屏或绑到失效句柄）；
   * 2. 主动校验 127.0.0.1 本机代理套接字与端口一致性，端口失效时原位无缝重建续播；
   * 3. 若后台期间被系统暂停/强停/异常且非用户主动暂停，自动恢复播放并挂载回前台活性巡检防僵死。
   */
  async handleForegroundReturn(liveSurfaceId: string = ''): Promise<void> {
    if (this.disposed) {
      return;
    }
    this.clearPipFallbackPauseTimer();
    const needSurface: boolean = !this.pureAudioStream && !this.audioOnlyActive;
    if (liveSurfaceId !== '' && !this.pureAudioStream) {
      this.updateSurface(liveSurfaceId, true);
    }
    if (this.player === null || this.bgEpoch === 0) {
      return;
    }
    if (this.fgHandledEpoch === this.bgEpoch) {
      if (!this.needsForegroundRecover || (needSurface && this.surfaceId === '')) {
        return;
      }
    }
    if (AvPlayerController.activeOwner !== this) {
      return;
    }
    this.fgHandledEpoch = this.bgEpoch;
    this.bgAutoRecoverCount = 0;

    if (this.currentDashMode === 'proxy') {
      await LocalMpdServer.shared().checkHealthNow();
      if (this.disposed || AvPlayerController.appInBackground || this.player === null ||
        AvPlayerController.activeOwner !== this) {
        return;
      }
    }

    const av: media.AVPlayer = this.player;
    const st: string = this.getNativeState(av);
    const proxyDead: boolean = this.currentDashMode === 'proxy' &&
      this.activeDashSid > 0 &&
      !LocalMpdServer.shared().isSessionAlive(this.activeDashSid);
    const needRebuild: boolean = proxyDead || this.needsRebuildOnPlay;
    const allowBgDisabledResume: boolean = !this.pausedForBgDisabled ||
      PrefsStore.settings().autoResumeOnForeground;
    const wantResume: boolean = !this.userPausedIntent &&
      !this.bgInterruptedByAudioFocus &&
      allowBgDisabledResume &&
      (this.wasPlayingBeforeBg || this.needsForegroundRecover);

    if (needSurface && this.surfaceId === '' && wantResume &&
      (needRebuild || st === 'paused' || st === 'prepared' || st === 'stopped' || st === 'error' || st === 'idle' || st === 'released')) {
      // Surface 正在重建中，保留待恢复标记，待 XComponent.onLoad / onShown 传入新 surfaceId 后立即接续恢复
      this.needsForegroundRecover = true;
      return;
    }
    this.needsForegroundRecover = false;
    this.pausedForBgDisabled = false;

    DiagLog.record('BG', 'fg-return state=' + st + ' wantResume=' + (wantResume ? '1' : '0') +
      ' proxyDead=' + (proxyDead ? '1' : '0') + ' rebuild=' + (this.needsRebuildOnPlay ? '1' : '0') +
      ' sid=' + (this.surfaceId !== '' ? 'ok' : 'empty'));

    if (AvPlayerController.sharedSession !== null && this.avSessionEnabled) {
      void this.syncAvSessionBackgroundMode();
      void this.syncAvSessionState(st === 'playing', this.getBestResumePosMs());
    }

    if (needRebuild && this.hasRecoverableSource()) {
      if (wantResume || st === 'playing') {
        this.needsRebuildOnPlay = false;
        void this.recoverPlaybackAt(
          this.getBestResumePosMs(),
          proxyDead ? 'fg-proxy-dead' : 'fg-surface-rebind-err',
          true,
          false
        );
      } else {
        this.needsRebuildOnPlay = true;
      }
      return;
    }

    if (st === 'playing') {
      try {
        av.setVolume(this.currentVolume);
      } catch (_ve) {
      }
      this.callbacks.onStateChange('playing');
      if (this.avSessionEnabled && this.canPlayInBackground()) {
        if (!AvPlayerController.bgTaskRunning || AvPlayerController.bgTaskSuspended) {
          void AvPlayerController.acquireBackgroundTask(true);
        }
        if (this.pendingUpgradeTarget !== null) {
          this.scheduleSmoothUpgrade(this.loadGen, 650);
        }
      }
      this.armForegroundHealthWatchdog(this.loadGen, this.attemptGen, 2000, false);
      this.armProgressStallWatchdog(this.loadGen, this.attemptGen);
      return;
    }

    if (st === 'paused' || st === 'prepared') {
      if (wantResume) {
        if (this.currentDashMode === 'proxy' && this.bgEnteredAtTs > 0 && (Date.now() - this.bgEnteredAtTs) >= 15000) {
          LocalMpdServer.shared().recycleMediaSession();
        }
        this.play();
        this.armForegroundHealthWatchdog(this.loadGen, this.attemptGen, 2400, false);
      } else {
        this.callbacks.onBuffering(false);
        this.callbacks.onStateChange(st);
      }
      return;
    }

    if (st === 'stopped' || st === 'error' || st === 'idle' || st === 'released') {
      if (wantResume && this.hasRecoverableSource()) {
        void this.recoverPlaybackAt(this.getBestResumePosMs(), 'fg-state-' + st, true, false);
      } else {
        if (this.hasRecoverableSource()) {
          this.needsRebuildOnPlay = true;
        }
        this.callbacks.onBuffering(false);
        this.callbacks.onStateChange(st === 'stopped' ? 'stopped' : 'paused');
      }
      return;
    }

    if (st === 'initialized' && wantResume) {
      this.autoPlayNextPrepare = true;
      if (!this.prepareStarted &&
        (this.pureAudioStream || this.surfaceId !== '') &&
        this.sourceGen > 0 &&
        this.sourceGen === this.loadGen &&
        this.activeAttemptGen > 0 &&
        this.activeAttemptGen === this.attemptGen) {
        this.triggerPrepareIfReady(av, this.sourceGen, this.activeAttemptGen);
      }
    }
  }

  /** 应用切后台或息屏前立即就绪 AVSession 后台模式、播放状态与 AUDIO_PLAYBACK 长时任务 */
  prepareForBackgroundPlay(): void {
    if (this.disposed || !this.avSessionEnabled) {
      return;
    }
    if (this.bgEpoch === this.fgHandledEpoch) {
      this.markEnteredBackground();
    }
    const now: number = Date.now();
    const recentlyPrepared: boolean = (now - this.lastBgPrepareTs) < 400;
    this.lastBgPrepareTs = now;
    const st: string = this.getState();
    const activePlayback: boolean = st === 'playing' ||
      (this.autoPlayNextPrepare && (st === 'initialized' || st === 'prepared'));
    if (this.deferredSessionTimer >= 0) {
      clearTimeout(this.deferredSessionTimer);
      this.deferredSessionTimer = -1;
    }
    void this.ensureAvSession();
    if (activePlayback || this.remoteCastActive) {
      if (!recentlyPrepared || !AvPlayerController.bgTaskRunning || AvPlayerController.bgTaskSuspended) {
        void AvPlayerController.acquireBackgroundTask(!recentlyPrepared);
      }
    } else {
      AvPlayerController.releaseBackgroundTask(true);
    }
  }

  /** 关闭后台播放开关时退后台优雅暂停（保留音量不置 0，不污染 userPausedIntent，并记录退后台前播放态供切回前台自动续播） */
  pauseForBackgroundDisabled(): void {
    if (this.disposed) {
      return;
    }
    if (this.bgEpoch === this.fgHandledEpoch) {
      this.markEnteredBackground();
    }
    if (this.remoteCastActive) {
      // 正在向电视投屏时必须维持后台保活，避免系统冻结本机防 403 局域网代理导致电视断流
      this.prepareForBackgroundPlay();
      return;
    }
    this.clearFgHealthTimer();
    this.clearResumeVerifyWatchdog();
    this.pausedByAudioInterrupt = false;
    this.needsForegroundRecover = false;
    this.pausedForBgDisabled = this.wasPlayingBeforeBg;
    if (!this.pipActive) {
      this.disarmAutoPiPNow();
    }
    if (AvPlayerController.sharedSession !== null && this.avSessionEnabled) {
      void this.syncAvSessionBackgroundMode();
    }
    if (this.player !== null) {
      const st: string = this.getNativeState(this.player);
      if (st === 'playing') {
        void this.player.pause().catch(() => {});
      } else if (st === 'initialized' || st === 'prepared') {
        this.autoPlayNextPrepare = false;
      }
    }
    AvPlayerController.releaseBackgroundTask(true);
  }

  private flushDeferredAvSession(gen: number): void {
    if (this.deferredSessionTimer >= 0) {
      clearTimeout(this.deferredSessionTimer);
      this.deferredSessionTimer = -1;
    }
    if (this.disposed || gen !== this.loadGen) {
      return;
    }
    const av: media.AVPlayer | null = this.player;
    if (av !== null) {
      void this.probeTrackHdr(av, gen);
    }
    if (!this.avSessionEnabled) {
      return;
    }
    if (this.sessionEnsuredForGen === gen &&
      AvPlayerController.sharedSession !== null &&
      AvPlayerController.sharedSessionActivated &&
      AvPlayerController.sharedSessionOwner === this &&
      !this.metadataDirty) {
      const isPlayingNow: boolean = av !== null ? this.getNativeState(av) === 'playing' : this.currentState === 'playing';
      void this.syncAvSessionState(isPlayingNow, this.getBestResumePosMs());
      return;
    }
    this.sessionEnsuredForGen = gen;
    // ensureAvSession 内部在 create/activate/setBackgroundPlayMode/setAVMetadata 完成后会立即同步真实播放状态，消除空会话竞态
    void this.ensureAvSession();
  }

  private scheduleDeferredAvSession(gen: number): void {
    if (this.deferredSessionTimer >= 0) {
      clearTimeout(this.deferredSessionTimer);
    }
    this.deferredSessionTimer = setTimeout(() => {
      this.deferredSessionTimer = -1;
      this.flushDeferredAvSession(gen);
    }, 600);
  }

  private hasNextLiveCandidate(): boolean {
    return this.liveStreamMode && (this.liveCandidateIdx + 1) < this.liveCandidates.length;
  }

  /** 直播播中频繁微卡顿或长时间停滞时，将慢节点软降权并无感切换至下一健康 CDN/协议候选（FLV <-> HLS fMP4） */
  private rotateToNextLiveCandidate(gen: number, reason: string): boolean {
    if (this.disposed || !this.liveStreamMode || gen !== this.loadGen || !this.hasNextLiveCandidate()) {
      return false;
    }
    this.liveCandidateIdx += 1;
    const nextLiveUrl: string = this.liveCandidates[this.liveCandidateIdx];
    const nextAttempt: number = ++this.attemptGen;
    this.clearStartupWatchdog();
    this.clearMidRecoveryWatchdogs();
    this.liveStallTimestamps = [];
    this.lastLiveRotateTs = Date.now();
    this.firstFrameEmitted = false;
    this.loadStartTs = Date.now();
    this.activeSourceDirectUrl = nextLiveUrl;
    this.activeSourceFallbackDirectUrl = nextLiveUrl;
    this.activePrimaryVideoUrl = nextLiveUrl;
    this.isBufferingNow = true;
    this.callbacks.onBuffering(true);
    DiagLog.record('PLAYER', reason + ' -> live #' + String(this.liveCandidateIdx) + ' host=' + NetUtil.extractHost(nextLiveUrl));
    void this.loadDirectUrlInternal(gen, nextAttempt, nextLiveUrl, 0, true, true);
    return true;
  }

  private armPrepareWatchdog(gen: number, attempt: number): void {
    this.clearStartupWatchdog();
    if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen || this.firstFrameEmitted) {
      return;
    }
    const stageAtArm: number = this.fallbackStage;
    const hasNextFallback: boolean = this.fallbackProxyBundle !== null || this.fallbackAltBundle !== null ||
      this.fallbackDirectUrl !== '' || this.fallbackDirectResolver !== null;
    if (this.currentDashMode === 'live' && this.hasNextLiveCandidate()) {
      // 直播节点（含 1.0~1.5s 抗抖动起播缓冲）6.8s 未完成准备才判定超时，避免误杀正常拉流中的高清/原画线路
      this.startupWatchdogTimer = setTimeout(() => {
        this.startupWatchdogTimer = -1;
        if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen ||
          this.firstFrameEmitted || this.currentState !== 'initialized') {
          return;
        }
        DiagLog.record('PLAYER', 'live prepare stalled >6.8s idx=' + String(this.liveCandidateIdx) + ' -> failover');
        this.handlePlaybackError(gen, attempt, '直播线路准备超时，自动切换备用线路');
      }, 6800);
    } else if (this.currentDashMode === 'proxy' && stageAtArm < 3 && hasNextFallback) {
      // 1080P 及以上清晰度或播中切画质带 seek 场景适当放宽准备超时，避免未完成切流即误触发直连/降级兜底
      const proxyPrepMs: number = (this.pendingSeekMs > 1500 || this.activeQualityId >= 80) ? 5500 : 3800;
      this.startupWatchdogTimer = setTimeout(() => {
        this.startupWatchdogTimer = -1;
        if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen || stageAtArm !== this.fallbackStage ||
          this.firstFrameEmitted || this.currentState !== 'initialized') {
          return;
        }
        DiagLog.record('PLAYER', 'proxy-dash prepare stalled >' + String(proxyPrepMs) + 'ms -> failover');
        this.handlePlaybackError(gen, attempt, '加速通道准备超时，自动切换备用线路');
      }, proxyPrepMs);
    } else if (this.currentDashMode === 'direct' && stageAtArm < 3 && hasNextFallback) {
      const directPrepMs: number = (this.pendingSeekMs > 1500 || this.activeQualityId >= 80) ? 3800 : 2200;
      this.startupWatchdogTimer = setTimeout(() => {
        this.startupWatchdogTimer = -1;
        if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen || stageAtArm !== this.fallbackStage ||
          this.firstFrameEmitted || this.currentState !== 'initialized') {
          return;
        }
        this.activeDirectFailedBeforeFrame = true;
        DiagLog.record('PLAYER', 'direct-dash prepare stalled >' + String(directPrepMs) + 'ms -> failover');
        this.handlePlaybackError(gen, attempt, '直连通道准备超时，自动切换备用线路');
      }, directPrepMs);
    } else if (!this.liveStreamMode && this.hasRecoverableSource()) {
      // 终态 / MP4 / 恢复通道准备超时兜底，防止 initialized 态无限挂起转圈
      this.startupWatchdogTimer = setTimeout(() => {
        this.startupWatchdogTimer = -1;
        if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen || stageAtArm !== this.fallbackStage ||
          this.firstFrameEmitted || this.currentState !== 'initialized') {
          return;
        }
        DiagLog.record('PLAYER', this.currentDashMode + ' final prepare stalled >7500ms -> recover');
        this.reportActiveHostsFailed('final-prepare-stall');
        if (hasNextFallback && stageAtArm < 3) {
          this.handlePlaybackError(gen, attempt, '视频准备超时，自动切换备用线路');
        } else {
          void this.recoverPlaybackAt(this.getBestResumePosMs(), 'final-prepare-stall', true, false);
        }
      }, 7500);
    }
  }

  private armPostPrepareWatchdog(gen: number, attempt: number, graceExtended: boolean = false): void {
    this.clearStartupWatchdog();
    if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen || this.firstFrameEmitted || !this.autoPlayNextPrepare) {
      return;
    }
    if (this.currentDashMode === 'live' && this.hasNextLiveCandidate()) {
      // 直播 prepared 后 6.5s 仍未渲染首帧，判定该协议/节点无数据流或解码异常，自动切下一候选
      this.startupWatchdogTimer = setTimeout(() => {
        this.startupWatchdogTimer = -1;
        if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen ||
          this.firstFrameEmitted || this.player === null) {
          return;
        }
        if (this.currentState !== 'prepared' && this.currentState !== 'playing') {
          return;
        }
        DiagLog.record('PLAYER', 'live firstFrame stalled >6.5s idx=' + String(this.liveCandidateIdx) + ' -> failover');
        this.handlePlaybackError(gen, attempt, '直播首帧拉流超时，自动切换备用线路');
      }, 6500);
      return;
    }
    const stageAtArm: number = this.fallbackStage;
    const hasNextFallback: boolean = this.fallbackProxyBundle !== null || this.fallbackAltBundle !== null ||
      this.fallbackDirectUrl !== '' || this.fallbackDirectResolver !== null;
    if (this.liveStreamMode || (!hasNextFallback && !this.hasRecoverableSource())) {
      return;
    }
    const postPrepMs: number = graceExtended
      ? 4500
      : ((this.initialSeekTargetMs > 1500 || this.activeQualityId >= 80) ? 5000 : 3200);
    const triggerPostPrepRecovery = (rateLog: string): void => {
      DiagLog.record('PLAYER', this.currentDashMode + ' firstFrame stalled >' + String(postPrepMs) +
        'ms ext=' + (graceExtended ? '1' : '0') + ' rate=' + rateLog + ' -> failover');
      this.reportActiveHostsFailed('post-prepare-stall');
      if (hasNextFallback && stageAtArm < 3) {
        this.handlePlaybackError(gen, attempt, '首帧分片拉流超时，自动切换备用线路');
      } else {
        void this.recoverPlaybackAt(this.getBestResumePosMs(), 'post-prepare-stall', true, false);
      }
    };
    this.startupWatchdogTimer = setTimeout(() => {
      this.startupWatchdogTimer = -1;
      if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen || stageAtArm !== this.fallbackStage ||
        this.firstFrameEmitted || this.player === null) {
        return;
      }
      if (this.currentState !== 'prepared' && this.currentState !== 'playing') {
        return;
      }
      const proxyErr: boolean = this.currentDashMode === 'proxy' &&
        this.activeDashSid > 0 &&
        LocalMpdServer.shared().hasSessionUpstreamError(this.activeDashSid);
      if (proxyErr || graceExtended) {
        triggerPostPrepRecovery(proxyErr ? 'proxy-err' : 'grace-expired');
        return;
      }
      const av: media.AVPlayer = this.player;
      void av.getPlaybackInfo().then((info: media.PlaybackInfo) => {
        if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen || stageAtArm !== this.fallbackStage || this.firstFrameEmitted) {
          return;
        }
        // 仅检视实时 DOWNLOAD_RATE（严禁用历史 AVG_DOWNLOAD_RATE，避免 init/sidx RAM 瞬时峰值掩盖正文分片 0 速率卡死）
        const curRate: number = Number(info[media.PlaybackInfoKey.DOWNLOAD_RATE] ?? 0);
        if (curRate >= 32000) {
          // 确有实时拉流时仅延展 1 次 4.5s 宽限期，超时仍未出首帧则强制切线自愈，彻底消除永久转圈
          this.armPostPrepareWatchdog(gen, attempt, true);
        } else {
          triggerPostPrepRecovery(String(curRate));
        }
      }).catch(() => {
        if (!this.disposed && gen === this.loadGen && attempt === this.attemptGen &&
          stageAtArm === this.fallbackStage && !this.firstFrameEmitted) {
          triggerPostPrepRecovery('info-err');
        }
      });
    }, postPrepMs);
  }

  private markFirstFrameRendered(gen: number): void {
    if (this.disposed || gen !== this.loadGen || this.firstFrameEmitted) {
      return;
    }
    this.firstFrameEmitted = true;
    this.clearStartupWatchdog();
    if (this.liveStreamMode && this.activePrimaryVideoUrl !== '') {
      // 直播首帧只解除坏节点黑名单，不覆盖点播 upos 热节点亲和、也不贸然清除慢节点标记
      NetUtil.reportHostSuccess(this.activePrimaryVideoUrl, false);
    }
    const costMs: number = this.loadStartTs > 0 ? Math.max(0, Date.now() - this.loadStartTs) : 0;
    const ramHits: number = this.currentDashMode === 'proxy'
      ? LocalMpdServer.shared().getSessionRamHitCount(this.activeDashSid)
      : 0;
    DiagLog.record('PLAYER', 'firstFrame mode=' + this.currentDashMode + ' qn=' + String(this.activeQualityId) +
      ' cost=' + String(costMs) + 'ms ram=' + String(ramHits));
    // 首帧渲染后再激活 AVSession 与 HDR 轨道探测，避免首帧前 Binder IPC 抢占解码线程
    this.flushDeferredAvSession(gen);
    // 首帧渲染完毕后，在后台轻量预热平滑升清目标高画质轨的 init+sidx，消除升清切轨卡顿
    if (this.currentDashMode === 'proxy' && this.pendingUpgradeTarget !== null && this.activeVideoLadder.length > 1) {
      LocalMpdServer.shared().prewarmUpgradeTrack(
        this.activeDashSid,
        this.activeVideoLadder.length - 1,
        this.pendingUpgradeTarget
      );
    }
    // 首帧稳定后再异步补齐 1 个热池备用 AVPlayer，避免下次切视频或兜底时冷创建耗时
    if (AvPlayerController.pooledPlayer === null) {
      setTimeout(() => {
        AvPlayerController.warmPool();
      }, 300);
    }
  }

  private claimAudioFocus(): void {
    const prev: AvPlayerController | null = AvPlayerController.activeOwner;
    if (prev !== null && prev !== this) {
      prev.silenceAndPauseNow(false);
      if (AvPlayerController.sharedSessionOwner === prev) {
        AvPlayerController.sharedSessionOwner = this.avSessionEnabled ? this : null;
      }
    }
    AvPlayerController.activeOwner = this;
  }

  private getNativeState(av: media.AVPlayer): string {
    try {
      const st: string = av.state;
      if (st !== undefined && st !== '') {
        this.currentState = st;
        return st;
      }
    } catch (_e) {
    }
    return this.currentState;
  }

  private isCurrentEventSource(av: media.AVPlayer): boolean {
    return !this.disposed &&
      this.player === av &&
      this.sourceGen > 0 &&
      this.sourceGen === this.loadGen &&
      this.activeAttemptGen > 0 &&
      this.activeAttemptGen === this.attemptGen;
  }

  private unbindEvents(av: media.AVPlayer): void {
    try {
      av.off('stateChange');
      av.off('timeUpdate');
      av.off('durationUpdate');
      av.off('videoSizeChange');
      av.off('trackChange');
      av.off('bufferingUpdate');
      av.off('seekDone');
      av.off('speedDone');
      av.off('startRenderFrame');
      av.off('audioInterrupt');
      av.off('error');
    } catch (_oe) {
    }
  }

  /**
   * 立即中断当前在途加载与旧流回调并静音暂停：
   * - 供竖屏连刷快速切条或手动重试在发起网络请求前调用，彻底阻断旧视频异步 prepare/error 污染新视频。
   */
  abortCurrentLoad(): void {
    if (!this.pipActive) {
      this.disarmAutoPiPNow();
    }
    this.clearUpgradeTimer();
    this.clearStartupWatchdog();
    this.resetBufferingTracking();
    this.pendingUpgradeTarget = null;
    this.pendingPromoteAutoPlay = false;
    this.pausedByAudioInterrupt = false;
    this.bgInterruptedByAudioFocus = false;
    this.needsForegroundRecover = false;
    this.needsRebuildOnPlay = false;
    this.userPausedAtTs = 0;
    this.pausedPosSnapshotMs = -1;
    this.resumeGuardUntilTs = 0;
    this.resumeAnchorPosMs = -1;
    this.resumeStartedTs = 0;
    this.loadGen += 1;
    this.attemptGen += 1;
    this.sourceGen = 0;
    this.activeAttemptGen = 0;
    this.prepareStarted = false;
    this.boundNativeSurfaceId = '';
    this.awaitingInitialSeekPlay = false;
    this.postPlayVerifySeekMs = 0;
    this.clearInitialSeekTimer();
    this.resetSpeedTransitionState();
    this.longPressBoostActive = false;
    this.fallbackDirectUrl = '';
    this.fallbackDirectResolver = null;
    this.fallbackProxyBundle = null;
    this.fallbackProxyLadder = [];
    this.fallbackProxyAudio = null;
    this.fallbackProxyQuickTrack = null;
    this.liveCandidates = [];
    this.liveCandidateIdx = 0;
    this.liveStallTimestamps = [];
    this.liveAutoRotateCount = 0;
    this.lastLiveRotateTs = 0;
    if (this.player !== null) {
      const st: string = this.getNativeState(this.player);
      if (st === 'prepared' || st === 'playing' || st === 'paused' || st === 'completed') {
        try {
          this.player.setVolume(0);
        } catch (_ve) {
        }
      }
      if (st === 'playing') {
        try {
          void this.player.pause().catch(() => {});
        } catch (_pe) {
        }
      }
    }
  }

  /**
   * 同步 0ms 立即静音并中断播放：
   * - 供返回键/侧滑、页面 onHidden、全局音频互斥以及 release() 首行同步调用；
   * - 不等待任何异步 IPC / 退场动画，彻底消除退出视频后的 1 秒声音残留与双音轨叠加；
   * - keepVideoFrame=true 时用 pause() 代替 stop()，在 0ms 静音停播的同时保留硬件 Surface 末帧，避免退场转场闪黑。
   */
  silenceAndPauseNow(stopping: boolean = false, keepVideoFrame: boolean = false, deferBgRelease: boolean = false): void {
    if (!this.pipActive || stopping) {
      this.disarmAutoPiPNow(stopping);
    }
    this.clearUpgradeTimer();
    this.clearStartupWatchdog();
    this.resetBufferingTracking();
    this.pendingUpgradeTarget = null;
    this.pendingPromoteAutoPlay = false;
    this.autoPlayNextPrepare = false;
    this.pausedByAudioInterrupt = false;
    this.bgInterruptedByAudioFocus = false;
    this.needsForegroundRecover = false;
    this.needsRebuildOnPlay = false;
    this.wasPlayingBeforeBg = false;
    this.pausedForBgDisabled = false;
    this.userPausedIntent = true;
    this.userPausedAtTs = Date.now();
    this.pausedPosSnapshotMs = -1;
    this.resumeGuardUntilTs = 0;
    this.resumeAnchorPosMs = -1;
    this.resumeStartedTs = 0;
    const wasOwner: boolean = AvPlayerController.activeOwner === this;
    if (stopping) {
      this.disposed = true;
      this.loadGen += 1;
      this.attemptGen += 1;
      this.sourceGen = 0;
      this.activeAttemptGen = 0;
      this.prepareStarted = false;
    }
    if (wasOwner) {
      AvPlayerController.activeOwner = null;
    }
    if (this.player !== null) {
      const st: string = this.getNativeState(this.player);
      const canControl: boolean = st === 'prepared' || st === 'playing' ||
        st === 'paused' || st === 'completed';
      if (canControl) {
        try {
          this.player.setVolume(0);
        } catch (_ve) {
        }
      }
      if (stopping && !keepVideoFrame) {
        if (canControl) {
          try {
            void this.player.stop().catch(() => {});
          } catch (_se) {
          }
        }
      } else if (st === 'playing') {
        try {
          void this.player.pause().catch(() => {});
        } catch (_pe) {
        }
      }
    }
    if (wasOwner && AvPlayerController.sharedSession !== null && this.avSessionEnabled && !stopping) {
      void this.syncAvSessionState(false, this.getBestResumePosMs());
    }
    if (!deferBgRelease && (wasOwner || AvPlayerController.activeOwner === null)) {
      if (stopping) {
        AvPlayerController.releaseBackgroundTask(true);
      } else if (!this.remoteCastActive) {
        AvPlayerController.scheduleReleaseBackgroundTask(1500);
      }
    }
  }

  private enqueueOp(task: () => Promise<void>): Promise<void> {
    const next: Promise<void> = this.opChain.then(task, task);
    this.opChain = next;
    return next;
  }

  private mapSpeed(speed: number): media.PlaybackSpeed {
    if (speed <= 0.6) {
      return media.PlaybackSpeed.SPEED_FORWARD_0_50_X;
    }
    if (speed <= 0.85) {
      return media.PlaybackSpeed.SPEED_FORWARD_0_75_X;
    }
    if (speed <= 1.1) {
      return media.PlaybackSpeed.SPEED_FORWARD_1_00_X;
    }
    if (speed <= 1.35) {
      return media.PlaybackSpeed.SPEED_FORWARD_1_25_X;
    }
    if (speed <= 1.6) {
      return media.PlaybackSpeed.SPEED_FORWARD_1_50_X;
    }
    if (speed <= 1.85) {
      return media.PlaybackSpeed.SPEED_FORWARD_1_75_X;
    }
    if (speed <= 2.4) {
      return media.PlaybackSpeed.SPEED_FORWARD_2_00_X;
    }
    return media.PlaybackSpeed.SPEED_FORWARD_3_00_X;
  }

  private buildHeaders(forLive: boolean = false): Record<string, string> {
    // 媒体分片与直链仅校验 URL 签名 + Referer + User-Agent；直播流必须携带 live.bilibili.com 防盗链头
    const h: Record<string, string> = {
      'Referer': forLive ? 'https://live.bilibili.com/' : BILI_REFERER,
      'User-Agent': BILI_WEB_UA
    };
    if (forLive) {
      h['Origin'] = 'https://live.bilibili.com';
    }
    return h;
  }

  /**
   * 串行 opChain 内确保拿到处于干净 idle 状态的原生 AVPlayer：
   * - 真实读取 av.state 避免异步 stateChange 滞后导致的 5400102；
   * - 重建时并行释放旧实例并优先从热池 0ms 取出新实例，避免阻塞在卡死的旧 prepare() 上。
   */
  private async prepareIdlePlayer(forceRebuild: boolean): Promise<media.AVPlayer | null> {
    if (this.disposed) {
      return null;
    }
    this.sourceGen = 0;
    this.activeAttemptGen = 0;
    this.prepareStarted = false;
    this.boundNativeSurfaceId = '';
    this.awaitingInitialSeekPlay = false;
    this.postPlayVerifySeekMs = 0;
    this.clearInitialSeekTimer();
    this.resetSpeedTransitionState();

    if (this.player !== null) {
      const oldAv: media.AVPlayer = this.player;
      const realState: string = this.getNativeState(oldAv);
      let needRebuild: boolean = forceRebuild || this.hadFatalError || realState === 'error' || realState === 'released';
      if (!needRebuild && realState !== 'idle') {
        try {
          // 限时 1.2s 等待 reset()，防止原生 AVPlayer 卡死在异常态永久锁死 opChain
          let resetDone: boolean = false;
          await new Promise<void>((resolve: () => void) => {
            const t: number = setTimeout(() => {
              if (!resetDone) {
                resetDone = true;
                needRebuild = true;
                DiagLog.record('PLAYER', 'oldAv.reset() timeout >1.2s -> force rebuild');
                resolve();
              }
            }, 1200);
            oldAv.reset().then(() => {
              if (!resetDone) {
                resetDone = true;
                clearTimeout(t);
                resolve();
              }
            }).catch(() => {
              if (!resetDone) {
                resetDone = true;
                clearTimeout(t);
                needRebuild = true;
                resolve();
              }
            });
          });
          if (!needRebuild) {
            const afterState: string = this.getNativeState(oldAv);
            if (afterState !== 'idle') {
              needRebuild = true;
            }
          }
        } catch (_re) {
          needRebuild = true;
        }
      }
      if (!needRebuild) {
        this.currentState = 'idle';
        return oldAv;
      }
      DiagLog.record('PLAYER', 'rebuild AVPlayer (state=' + realState + ' fatal=' + (this.hadFatalError ? '1' : '0') + ' force=' + (forceRebuild ? '1' : '0') + ')');
      this.unbindEvents(oldAv);
      this.player = null;
      this.currentState = 'idle';
      // 异步释放旧实例并与新播放器创建/MPD 预加载并行执行，仅在绑定新 Surface 前有限等待（<=500ms）防生产者冲突
      const relTask: Promise<void> = oldAv.release().catch(() => {});
      this.pendingOldRelease = relTask;
      void relTask.finally(() => {
        if (this.pendingOldRelease === relTask) {
          this.pendingOldRelease = null;
        }
      });
    }

    if (this.disposed) {
      return null;
    }
    const freshAv: media.AVPlayer = await AvPlayerController.takePooledOrCreate();
    if (this.disposed) {
      try {
        await freshAv.release();
      } catch (_dr) {
      }
      return null;
    }
    this.player = freshAv;
    this.currentState = 'idle';
    this.hadFatalError = false;
    this.bindEvents(freshAv);
    return freshAv;
  }

  /** 优先从全局热池 0ms 取出已初始化原生 AVPlayer，免去冷创建耗时 */
  async ensureCreated(): Promise<void> {
    if (this.player !== null || this.disposed) {
      return;
    }
    if (this.createPromise !== null) {
      await this.createPromise;
      return;
    }
    this.createPromise = (async () => {
      try {
        const av: media.AVPlayer = await AvPlayerController.takePooledOrCreate();
        if (this.disposed) {
          if (AvPlayerController.pooledPlayer === null && this.getNativeState(av) === 'idle') {
            AvPlayerController.pooledPlayer = av;
          } else {
            try {
              await av.release();
            } catch (_re) {
            }
          }
          return;
        }
        this.player = av;
        this.currentState = 'idle';
        this.hadFatalError = false;
        this.bindEvents(av);
      } catch (e) {
        DiagLog.record('PLAYER', 'createAVPlayer failed: ' + String(e));
        this.callbacks.onError('初始化原生播放器失败: ' + String(e));
      } finally {
        this.createPromise = null;
      }
    })();
    await this.createPromise;
  }

  /** 标记当前原生 Surface 已销毁/解绑（同步清理失效 surfaceId，防止重建播放器时误绑已销毁句柄导致黑屏或异常） */
  markSurfaceDetached(detachedSurfaceId: string = ''): void {
    this.boundNativeSurfaceId = '';
    if (detachedSurfaceId === '' || this.surfaceId === detachedSurfaceId) {
      this.surfaceId = '';
    }
  }

  /**
   * 播放中/暂停态热更新渲染 Surface（鸿蒙 AVPlayer 支持在 prepared/playing/paused/completed/stopped 态直接换绑 surfaceId）：
   * - 用于 PlayerPage <-> InAppPipOverlay 零中断移交，以及切后台/折叠屏展开 Surface 重建后无缝恢复画面。
   */
  updateSurface(surfaceId: string, fromFgReturn: boolean = false): void {
    this.surfaceId = surfaceId;
    if (this.disposed || this.player === null || surfaceId === '' || this.pureAudioStream) {
      return;
    }
    const av: media.AVPlayer = this.player;
    const st: string = this.getNativeState(av);
    if (st === 'initialized') {
      if (this.prepareStarted && this.boundNativeSurfaceId !== surfaceId && this.hasRecoverableSource()) {
        DiagLog.record('PLAYER', 'surface switched during prepare, rebuild on new surface');
        void this.recoverPlaybackAt(this.getBestResumePosMs(), 'surface-switch-init', this.autoPlayNextPrepare, false);
        return;
      }
      if (this.sourceGen > 0 &&
        this.sourceGen === this.loadGen &&
        this.activeAttemptGen > 0 &&
        this.activeAttemptGen === this.attemptGen) {
        this.triggerPrepareIfReady(av, this.sourceGen, this.activeAttemptGen);
      }
      return;
    }
    let reboundNewSurface: boolean = false;
    if (st === 'prepared' || st === 'playing' || st === 'paused' || st === 'completed' || st === 'stopped') {
      if (surfaceId !== this.boundNativeSurfaceId) {
        try {
          av.surfaceId = surfaceId;
          this.boundNativeSurfaceId = surfaceId;
          reboundNewSurface = true;
          DiagLog.record('PLAYER', 'live surfaceId rebound state=' + st);
        } catch (se) {
          DiagLog.record('PLAYER', 'live surfaceId rebind err=' + String(se));
          if (this.hasRecoverableSource()) {
            this.needsRebuildOnPlay = true;
            if (!fromFgReturn && !AvPlayerController.appInBackground && st === 'playing' &&
              AvPlayerController.activeOwner === this) {
              this.needsRebuildOnPlay = false;
              void this.recoverPlaybackAt(this.getBestResumePosMs(), 'surface-rebind-err', true, false);
              return;
            }
          }
        }
      }
    }
    if (!fromFgReturn && !AvPlayerController.appInBackground && AvPlayerController.activeOwner === this) {
      if (this.needsForegroundRecover) {
        void this.handleForegroundReturn('');
      } else if (reboundNewSurface && st === 'playing') {
        this.armForegroundHealthWatchdog(this.loadGen, this.attemptGen, 2000, false);
      }
    }
  }

  async init(surfaceId: string): Promise<void> {
    this.surfaceId = surfaceId;
    await this.ensureCreated();
    if (this.disposed || this.player === null || surfaceId === '') {
      return;
    }
    this.updateSurface(surfaceId);
  }

  private triggerPrepareIfReady(av: media.AVPlayer, gen: number, attempt: number): void {
    if (this.disposed || this.player !== av || gen !== this.loadGen || attempt !== this.attemptGen || this.prepareStarted) {
      return;
    }
    if (this.getNativeState(av) !== 'initialized') {
      return;
    }
    if (this.surfaceId === '' && !this.audioOnlyActive) {
      return;
    }
    if (this.pendingOldRelease !== null) {
      this.prepareStarted = true;
    this.prepareStartedTs = Date.now();
      const waitTask: Promise<void> = this.pendingOldRelease;
      const bounded: Promise<void> = new Promise<void>((resolve: () => void) => {
        let done: boolean = false;
        const finish = (): void => {
          if (!done) {
            done = true;
            clearTimeout(t);
            resolve();
          }
        };
        const t: number = setTimeout(finish, 500);
        void waitTask.then(finish, finish);
      });
      void bounded.then(() => {
        if (this.pendingOldRelease === waitTask) {
          this.pendingOldRelease = null;
        }
        this.prepareStarted = false;
        this.triggerPrepareIfReady(av, gen, attempt);
      });
      return;
    }
    this.prepareStarted = true;
    this.prepareStartedTs = Date.now();
    // 在 initialized 态显式声明音频流类型（纯音频用 MUSIC，常规视频/直播用 MOVIE），确保后台播控与投播策略绝不落入 STREAM_USAGE_UNKNOWN
    try {
      av.audioRendererInfo = {
        usage: this.pureAudioStream ? audio.StreamUsage.STREAM_USAGE_MUSIC : audio.StreamUsage.STREAM_USAGE_MOVIE,
        rendererFlags: 0
      };
    } catch (_ae) {
    }
    if (!this.pureAudioStream && this.surfaceId !== '') {
      try {
        av.surfaceId = this.surfaceId;
        this.boundNativeSurfaceId = this.surfaceId;
      } catch (_se) {
      }
    }
    this.armPrepareWatchdog(gen, attempt);
    av.prepare().catch((err: BusinessError) => {
      if (this.disposed || this.player !== av || gen !== this.loadGen || attempt !== this.attemptGen) {
        return;
      }
      const realState: string = this.getNativeState(av);
      if (realState === 'idle' || realState === 'released') {
        return;
      }
      this.hadFatalError = true;
      this.handlePlaybackError(gen, attempt, '准备播放失败: ' + err.message);
    });
  }

  private notifyMatchedQualityBySize(width: number, height: number): void {
    if (this.activeVideoLadder.length === 0 || this.callbacks.onQualityChanged === undefined) {
      return;
    }
    let best: VideoStreamTrack | null = null;
    let bestDiff: number = 999999;
    for (let i = 0; i < this.activeVideoLadder.length; i++) {
      const t: VideoStreamTrack = this.activeVideoLadder[i];
      if (t.width > 0 && t.height > 0) {
        const diff: number = Math.abs(t.width - width) + Math.abs(t.height - height);
        if (diff < bestDiff) {
          bestDiff = diff;
          best = t;
        }
      }
    }
    if (best !== null && bestDiff <= 32 && best.id !== this.activeQualityId) {
      this.activeQualityId = best.id;
      this.callbacks.onQualityChanged(best.id, best.label);
    }
  }

  private scheduleSmoothUpgrade(gen: number, delayMs: number): void {
    this.clearUpgradeTimer();
    if (this.pendingUpgradeTarget === null || this.disposed || gen !== this.loadGen) {
      return;
    }
    this.upgradeTimer = setTimeout(() => {
      this.upgradeTimer = -1;
      void this.performSmoothUpgrade(gen);
    }, delayMs);
  }

  private async performSmoothUpgrade(gen: number): Promise<void> {
    if (this.disposed || gen !== this.loadGen || this.player === null || this.pendingUpgradeTarget === null) {
      return;
    }
    if (this.currentState !== 'playing') {
      return;
    }
    // 后台/息屏期间暂缓视频轨升清，待回到前台再切高画质，省电且避免后台解码器重配引发卡顿
    if (AvPlayerController.appInBackground) {
      return;
    }
    // 若正在缓冲或拖拽跳转中，暂缓平滑升清避免与寻址/缓冲产生竞态卡死
    if (this.isBufferingNow || this.seekPending) {
      this.scheduleSmoothUpgrade(gen, 2500);
      return;
    }
    // 若刚刚发生缓冲抖动，延后 2.5 秒再升清，优先保流畅
    const now: number = Date.now();
    if (this.stallTimestamps.length > 0 && (now - this.stallTimestamps[this.stallTimestamps.length - 1]) < 2500) {
      this.scheduleSmoothUpgrade(gen, 2500);
      return;
    }
    const target: VideoStreamTrack = this.pendingUpgradeTarget;
    // 升清至高码率（如 1080P60 / 4K）前检测当前下载速率，避免弱网强升导致二次卡顿转圈
    if (target.bandwidth >= 3000000 && this.upgradeRetryCount < 2) {
      try {
        const info: media.PlaybackInfo = await this.player.getPlaybackInfo();
        if (this.disposed || gen !== this.loadGen || this.currentState !== 'playing') {
          return;
        }
        const avgRate: number = Number(info[media.PlaybackInfoKey.AVG_DOWNLOAD_RATE] ?? 0);
        const curRate: number = Number(info[media.PlaybackInfoKey.DOWNLOAD_RATE] ?? 0);
        const observedRate: number = Math.max(avgRate, curRate);
        if (observedRate > 0 && observedRate < target.bandwidth * 0.65) {
          this.upgradeRetryCount += 1;
          this.scheduleSmoothUpgrade(gen, 4000);
          return;
        }
      } catch (_ie) {
      }
    }
    this.pendingUpgradeTarget = null;
    await this.selectTrackBySpec(target, media.SwitchMode.SMOOTH);
  }

  /** 通过鸿蒙原生 AVPlayer.selectTrack 切换轨道（严格校验分辨率匹配，不提前虚报清晰度） */
  private async selectTrackBySpec(target: VideoStreamTrack, mode: media.SwitchMode): Promise<boolean> {
    if (this.disposed || this.player === null) {
      return false;
    }
    if (this.currentState !== 'prepared' && this.currentState !== 'playing' && this.currentState !== 'paused') {
      return false;
    }
    try {
      const tracks: Array<media.MediaDescription> = await this.player.getTrackDescription();
      let bestIdx: number = -1;
      let bestScore: number = 999999999;
      let bestSizeDiff: number = 999999999;
      for (let i = 0; i < tracks.length; i++) {
        const desc: media.MediaDescription = tracks[i];
        const tType: number = Number(desc[media.MediaDescriptionKey.MD_KEY_TRACK_TYPE] ?? -1);
        if (tType !== media.MediaType.MEDIA_TYPE_VID) {
          continue;
        }
        const tIdx: number = Number(desc[media.MediaDescriptionKey.MD_KEY_TRACK_INDEX] ?? -1);
        if (tIdx < 0) {
          continue;
        }
        const w: number = Number(desc[media.MediaDescriptionKey.MD_KEY_WIDTH] ?? 0);
        const h: number = Number(desc[media.MediaDescriptionKey.MD_KEY_HEIGHT] ?? 0);
        if (w <= 0 || h <= 0) {
          continue;
        }
        const br: number = Number(desc[media.MediaDescriptionKey.MD_KEY_BITRATE] ?? 0);
        const sizeDiff: number = Math.abs(w - target.width) + Math.abs(h - target.height);
        const brDiff: number = target.bandwidth > 0 && br > 0 ? Math.abs(br - target.bandwidth) / 10000 : 0;
        const score: number = sizeDiff * 1000 + brDiff;
        if (score < bestScore) {
          bestScore = score;
          bestSizeDiff = sizeDiff;
          bestIdx = tIdx;
        }
      }
      if (bestIdx >= 0 && bestSizeDiff <= 64) {
        await this.player.selectTrack(bestIdx, mode);
        return true;
      }
    } catch (_e) {
    }
    return false;
  }

  /** B 站 DASH 各清晰度独立 .m4s 分片（SegmentBase）使用 SwitchMode.SMOOTH 会滞留数十秒旧缓冲低清画面且易触发跨档解码卡顿，交由上层单轨热池重建即时生效 */
  async selectQualityInPlace(_qn: number): Promise<boolean> {
    this.clearUpgradeTimer();
    this.pendingUpgradeTarget = null;
    return false;
  }

  private startPreparedPlayback(av: media.AVPlayer, boundGen: number, boundAttempt: number): void {
    if (this.disposed || this.player !== av || boundGen !== this.loadGen || boundAttempt !== this.attemptGen) {
      return;
    }
    if (this.getNativeState(av) !== 'prepared') {
      return;
    }
    this.claimAudioFocus();
    try {
      // 防止复用的热池实例或中断恢复前残留 setVolume(0) 导致偶发无声
      av.setVolume(this.currentVolume);
    } catch (_ve) {
    }
    this.armPostPrepareWatchdog(boundGen, boundAttempt);
    av.play().catch((err: BusinessError) => {
      if (this.disposed || this.player !== av || boundGen !== this.loadGen || boundAttempt !== this.attemptGen) {
        return;
      }
      const realState: string = this.getNativeState(av);
      if (realState === 'idle' || realState === 'released') {
        return;
      }
      this.hadFatalError = true;
      this.handlePlaybackError(boundGen, boundAttempt, '启动播放失败: ' + err.message);
    });
    // 开启后台播放时起播即刻准备 AVSession，普通场景延后至首帧后（600ms 兜底）避免竞争首帧
    if (this.avSessionEnabled && (this.canPlayInBackground() || this.remoteCastActive)) {
      this.flushDeferredAvSession(boundGen);
    } else {
      this.scheduleDeferredAvSession(boundGen);
    }
  }

  private async recoverFromBackgroundPause(av: media.AVPlayer, gen: number, attempt: number): Promise<void> {
    if (this.bgRecovering || this.disposed) {
      return;
    }
    this.bgRecovering = true;
    this.bgAutoRecoverCount += 1;
    DiagLog.record('BG', 'auto-recover from BACKGROUND state #' + String(this.bgAutoRecoverCount));
    try {
      if (this.canPlayInBackground() && AvPlayerController.sharedSessionType === 'video') {
        // 若 video 类型会话仍被系统后台策略强停，主动切至系统默认允许后台播放的 audio 会话再恢复
        await this.switchSessionToAudioForBackground();
      } else {
        await this.ensureAvSession();
      }
      await AvPlayerController.acquireBackgroundTask(true);
      if (this.disposed || this.userPausedIntent || this.pausedByAudioInterrupt || this.bgInterruptedByAudioFocus ||
        (AvPlayerController.appInBackground && !this.canPlayInBackground()) || AvPlayerController.activeOwner !== this ||
        this.player !== av || gen !== this.loadGen || attempt !== this.attemptGen) {
        return;
      }
      const realSt: string = this.getNativeState(av);
      if (realSt === 'paused') {
        try {
          av.setVolume(this.currentVolume);
        } catch (_ve) {
        }
        await av.play();
        DiagLog.record('BG', 'auto-recover play ok');
        return;
      }
      if (realSt === 'stopped') {
        if (!this.pureAudioStream && this.surfaceId === '') {
          // 后台 Surface 已被回收时不在无画布状态强行 prepare，标记待切回前台后立刻原位重建续播
          this.needsForegroundRecover = true;
          DiagLog.record('BG', 'auto-recover deferred to foreground (no surface)');
          return;
        }
        // 系统后台强停进入 stopped 态时必须保留断点进度再 prepare，严禁从 00:00 重头起播
        const resumePos: number = this.getBestResumePosMs();
        if (!this.liveStreamMode && resumePos > 500) {
          this.pendingSeekMs = Math.max(this.pendingSeekMs, resumePos);
        }
        this.autoPlayNextPrepare = true;
        await av.prepare();
        DiagLog.record('BG', 'auto-recover prepare from stopped pos=' + String(this.pendingSeekMs));
        return;
      }
    } catch (err) {
      DiagLog.record('BG', 'auto-recover play fail=' + String(err));
    } finally {
      this.bgRecovering = false;
    }
    if (!this.disposed && this.player === av && gen === this.loadGen && attempt === this.attemptGen &&
      this.getNativeState(av) !== 'playing') {
      if (!this.userPausedIntent && !this.bgInterruptedByAudioFocus) {
        this.needsForegroundRecover = true;
      }
      this.callbacks.onStateChange('paused');
      void this.syncAvSessionState(false, this.getBestResumePosMs());
      if (!this.remoteCastActive && !this.recoveringMidPlayback) {
        AvPlayerController.scheduleReleaseBackgroundTask(2500);
      }
    }
  }

  private resolveTotalDurationMs(av: media.AVPlayer): number {
    if (this.currentDurationMs > 0) {
      return this.currentDurationMs;
    }
    try {
      const d: number = av.duration;
      if (Number.isFinite(d) && d > 0) {
        return Math.floor(d);
      }
    } catch (_de) {
    }
    if (this.activeSourceBundle !== null && this.activeSourceBundle.durationMs > 0) {
      return Math.floor(this.activeSourceBundle.durationMs);
    }
    return 0;
  }

  /**
   * 判定本次 AVPlayer `completed` 是否属于网络短暂卡顿/断流引发的假完播（Premature EOF）：
   * - 仅对点播生效，直播流沿用专用断流重连逻辑；
   * - 同时校验原生 currentTime 与按实测时间推进投影出的可达最大位置，覆盖 Histreamer 断流停在中途与断流瞬间把 currentTime 贴齐 duration 两种表现；
   * - 兼容正常播完、高倍速、后台长时听视频、空降跳过片尾与手动拖至结尾，绝不误拦真实完播。
   * 返回值：>= 0 表示应原位恢复续播的毫秒位置，-1 表示真实完播。
   */
  private evaluatePrematureCompleted(av: media.AVPlayer): number {
    if (this.liveStreamMode) {
      return -1;
    }
    const totalDurMs: number = this.resolveTotalDurationMs(av);
    if (totalDurMs <= 0) {
      return -1;
    }
    const hadUpstreamErr: boolean = this.currentDashMode === 'proxy' &&
      this.activeDashSid > 0 &&
      LocalMpdServer.shared().hasSessionUpstreamError(this.activeDashSid);
    if (totalDurMs < 6000) {
      if (!hadUpstreamErr) {
        return -1;
      }
      const posShort: number = Math.max(0, this.lastKnownPosMs);
      return posShort < Math.floor(totalDurMs * 0.5) ? posShort : -1;
    }
    const endToleranceMs: number = totalDurMs < 8000
      ? Math.max(2000, Math.floor(totalDurMs * 0.35))
      : Math.min(8000, Math.max(4000, Math.floor(totalDurMs * 0.02)));
    const endThresholdMs: number = Math.max(0, totalDurMs - endToleranceMs);

    let nativeCur: number = -1;
    try {
      const cur: number = av.currentTime;
      if (Number.isFinite(cur) && cur >= 0) {
        nativeCur = Math.floor(cur);
      }
    } catch (_ce) {
    }
    const knownPos: number = (this.seekPending && this.seekTargetMs >= 0)
      ? Math.max(this.lastKnownPosMs, this.seekTargetMs)
      : this.lastKnownPosMs;

    // 情况 0：锁屏/播控中心暂停后刚点恢复播放（resumeGuard 保护窗内），严禁因暂停期间连接断开触发的假 EOF 误切下一集
    const nowTs: number = Date.now();
    if (this.resumeAnchorPosMs >= 0 && this.resumeAnchorPosMs < endThresholdMs && nowTs <= this.resumeGuardUntilTs) {
      const elapsedSinceResume: number = this.resumeStartedTs > 0 ? Math.max(0, nowTs - this.resumeStartedTs) : 0;
      const speedBoundResume: number = Math.max(1.0, this.currentSpeed) * 1.25;
      const maxPosFromResume: number = this.resumeAnchorPosMs + elapsedSinceResume * speedBoundResume + 3500;
      if (maxPosFromResume < endThresholdMs) {
        return Math.max(0, this.resumeAnchorPosMs);
      }
    }

    // 情况 1：AVPlayer 自身汇报的当前进度明显早于片尾阈值
    if (nativeCur >= 0 && nativeCur < endThresholdMs) {
      const bestPos: number = (knownPos >= 0 && knownPos < endThresholdMs)
        ? Math.max(nativeCur, knownPos)
        : nativeCur;
      return Math.max(0, bestPos);
    }

    // 情况 2：部分网络断流时底层会在进入 completed 瞬间将 currentTime 贴齐总时长，校验距上次有效进度的真实流逝时间是否可能抵达片尾
    if ((this.firstFrameEmitted || knownPos > 0) && knownPos >= 0 && knownPos < endThresholdMs && this.lastPosWallTs > 0) {
      const elapsedWallMs: number = Math.max(0, nowTs - this.lastPosWallTs);
      const speedBound: number = Math.max(1.0, this.currentSpeed) * 1.25;
      const projectedMaxPosMs: number = knownPos + elapsedWallMs * speedBound + 3500;
      if (projectedMaxPosMs < endThresholdMs) {
        return Math.max(0, knownPos);
      }
    }
    return -1;
  }

  private bindEvents(av: media.AVPlayer): void {
    av.on('stateChange', (state: string, reason: media.StateChangeReason) => {
      if (this.player !== av) {
        return;
      }
      this.currentState = state;
      if (state === 'idle') {
        this.prepareStarted = false;
        this.resetSpeedTransitionState();
        this.clearProgressStallWatchdog();
      } else if (state === 'error') {
        this.hadFatalError = true;
        this.prepareStarted = false;
        this.resetSpeedTransitionState();
        this.clearProgressStallWatchdog();
      }
      const boundGen: number = this.sourceGen;
      const boundAttempt: number = this.activeAttemptGen;
      if (this.disposed || boundGen === 0 || boundGen !== this.loadGen || boundAttempt === 0 || boundAttempt !== this.attemptGen) {
        if (state === 'prepared' || state === 'playing') {
          try {
            av.setVolume(0);
            void av.stop().catch(() => {});
          } catch (_st) {
          }
        }
        return;
      }
      if (state === 'playing') {
        if (this.disposed) {
          try {
            av.setVolume(0);
            void av.pause().catch(() => {});
          } catch (_ge) {
          }
          return;
        }
        if (AvPlayerController.activeOwner !== this) {
          if (AvPlayerController.activeOwner === null && !this.userPausedIntent && !AvPlayerController.appInBackground) {
            // 前台播放期若 activeOwner 被瞬态生命周期误清，主动补认领避免无故自暂停
            AvPlayerController.activeOwner = this;
          } else {
            try {
              av.setVolume(0);
              void av.pause().catch(() => {});
            } catch (_ge2) {
            }
            return;
          }
        }
      }
      if (state === 'completed') {
        if (this.recoveringMidPlayback) {
          return;
        }
        // 用户处于主动暂停态（如锁屏暂停期间后台断流）收到 completed 时，严禁误触发 onCompleted 跳到下一视频，保留原位断点待用户点播放重建续播
        if (!this.liveStreamMode && this.userPausedIntent) {
          const holdPos: number = this.pausedPosSnapshotMs >= 0 ? this.pausedPosSnapshotMs : this.getBestResumePosMs();
          this.clearStartupWatchdog();
          this.resetBufferingTracking();
          this.callbacks.onBuffering(false);
          this.needsRebuildOnPlay = true;
          this.currentState = 'paused';
          this.callbacks.onStateChange('paused');
          this.syncPipPlaybackStatus(false);
          void this.syncAvSessionState(false, holdPos);
          DiagLog.record('PLAYER', 'ignore completed while userPaused pos=' + String(holdPos) + 'ms -> hold current');
          return;
        }
        const prematurePosMs: number = this.evaluatePrematureCompleted(av);
        if (prematurePosMs >= 0) {
          const totalDurMs: number = this.resolveTotalDurationMs(av);
          const remMs: number = Math.max(0, totalDurMs - prematurePosMs);
          const inResumeGuard: boolean = this.resumeAnchorPosMs >= 0 && Date.now() <= this.resumeGuardUntilTs;
          const hadUpstreamErr: boolean = this.currentDashMode === 'proxy' &&
            this.activeDashSid > 0 &&
            LocalMpdServer.shared().hasSessionUpstreamError(this.activeDashSid);
          const wasBufferingRecently: boolean = this.isBufferingNow ||
            (this.lastBufferingEndTs > 0 && (Date.now() - this.lastBufferingEndTs) < 6000);
          if (!this.userPausedIntent && this.hasRecoverableSource() && (this.prematureCompletedCount < 3 || inResumeGuard)) {
            this.prematureCompletedCount += 1;
            this.lastPrematureCompletedPosMs = prematurePosMs;
            this.clearStartupWatchdog();
            this.clearMidRecoveryWatchdogs();
            this.clearProgressStallWatchdog();
            DiagLog.record(
              'PLAYER',
              'premature completed #' + String(this.prematureCompletedCount) +
                ' pos=' + String(prematurePosMs) + '/' + String(totalDurMs) +
                'ms upErr=' + (hadUpstreamErr ? '1' : '0') +
                ' buf=' + (wasBufferingRecently ? '1' : '0') +
                ' resumeGuard=' + (inResumeGuard ? '1' : '0')
            );
            this.isBufferingNow = true;
            this.bufferingStartTs = Date.now();
            this.bufferingProgressBaseMs = prematurePosMs;
            this.callbacks.onBuffering(true);
            void this.recoverPlaybackAt(
              prematurePosMs,
              inResumeGuard ? 'bg-resume-premature-eof' : 'premature-completed-eof',
              true,
              inResumeGuard
            );
            return;
          }
          if (inResumeGuard || hadUpstreamErr || wasBufferingRecently || remMs > Math.max(15000, Math.floor(totalDurMs * 0.15))) {
            this.clearStartupWatchdog();
            this.resetBufferingTracking();
            this.callbacks.onBuffering(false);
            this.currentState = 'paused';
            this.callbacks.onStateChange('paused');
            this.syncPipPlaybackStatus(false);
            void this.syncAvSessionState(false, prematurePosMs);
            DiagLog.record(
              'PLAYER',
              'premature completed retries exhausted pos=' + String(prematurePosMs) + '/' + String(totalDurMs) + 'ms -> hold current video'
            );
            this.callbacks.onError('网络波动导致播放中断，请点击重试');
            return;
          }
        }
      }
      if (state !== 'playing' && !this.pipActive) {
        this.disarmAutoPiPNow();
      }
      this.callbacks.onStateChange(state);
      if (state === 'playing' || state === 'paused' || state === 'completed' || state === 'stopped') {
        this.syncPipPlaybackStatus(state === 'playing');
      }
      if (state === 'initialized') {
        this.triggerPrepareIfReady(av, boundGen, boundAttempt);
      } else if (state === 'prepared') {
        let deferredPlayForSeek: boolean = false;
        try {
          if (!this.liveStreamMode) {
            av.loop = this.loopSingle;
            if (this.currentSpeed !== 1.0) {
              this.applyNativeSpeed(av, this.currentSpeed, false);
            } else {
              this.appliedNativeSpeedEnum = media.PlaybackSpeed.SPEED_FORWARD_1_00_X;
            }
          } else {
            // 鸿蒙 AVPlayer 直播流禁止 seek / setSpeed / loop，否则易触发 5400102/5400106
            this.pendingSeekMs = 0;
          }
          av.setVolume(this.currentVolume);
        } catch (_pe) {
        }
        if (!this.liveStreamMode && this.pendingSeekMs > 500) {
          // 必须先完成 prepared 态 seek 再 play()，避免 HiStreamer 并发 play() 冲掉定位或从 00:00 抢播
          const targetSeekMs: number = Math.floor(this.pendingSeekMs);
          this.pendingSeekMs = 0;
          this.initialSeekTargetMs = targetSeekMs;
          this.postPlayVerifySeekMs = targetSeekMs;
          this.lastKnownPosMs = targetSeekMs;
          this.lastPosWallTs = Date.now();
          this.seekPending = true;
          this.seekTargetMs = targetSeekMs;
          this.seekStartTs = Date.now();
          try {
            // 播中自愈 / 切画质 / 断点续播使用 SEEK_CLOSEST 精确对齐目标时间点，杜绝长 GOP 视频向前回跳 3~10 秒
            av.seek(targetSeekMs, media.SeekMode.SEEK_CLOSEST);
            if (this.autoPlayNextPrepare) {
              deferredPlayForSeek = true;
              this.awaitingInitialSeekPlay = true;
              this.clearInitialSeekTimer();
              this.initialSeekPlayTimer = setTimeout(() => {
                this.initialSeekPlayTimer = -1;
                if (!this.awaitingInitialSeekPlay || this.disposed || this.player !== av ||
                  boundGen !== this.loadGen || boundAttempt !== this.attemptGen) {
                  return;
                }
                this.awaitingInitialSeekPlay = false;
                this.seekPending = false;
                this.seekTargetMs = -1;
                if (this.autoPlayNextPrepare && !this.userPausedIntent && this.getNativeState(av) === 'prepared') {
                  this.startPreparedPlayback(av, boundGen, boundAttempt);
                }
              }, 1800);
            }
          } catch (_ske) {
            this.awaitingInitialSeekPlay = false;
            deferredPlayForSeek = false;
          }
        }
        if (this.autoPlayNextPrepare) {
          if (!deferredPlayForSeek) {
            this.startPreparedPlayback(av, boundGen, boundAttempt);
          }
        } else {
          this.clearStartupWatchdog();
          this.callbacks.onBuffering(false);
          this.flushDeferredAvSession(boundGen);
        }
      } else if (state === 'playing') {
        this.lastPosWallTs = Date.now();
        this.hadFatalError = false;
        this.pausedByAudioInterrupt = false;
        this.userPausedIntent = false;
        this.needsForegroundRecover = false;
        this.needsRebuildOnPlay = false;
        this.awaitingInitialSeekPlay = false;
        this.clearInitialSeekTimer();
        this.livePausedAtTs = 0;
        this.isBufferingNow = false;
        this.bufferingStartTs = 0;
        this.clearMidRecoveryWatchdogs();
        this.callbacks.onBuffering(false);
        try {
          av.setVolume(this.currentVolume);
        } catch (_pve) {
        }
        // 兜底校验：仅当流彻底忽略 prepared 态 seek 跌回片头 (<1.5s) 时补发一次精确跳转，避免长 GOP 误差触发二次向前回退
        if (!this.liveStreamMode && this.postPlayVerifySeekMs > 3000) {
          const verifyTarget: number = this.postPlayVerifySeekMs;
          try {
            const curAtPlay: number = av.currentTime;
            if (Number.isFinite(curAtPlay) && curAtPlay >= 0) {
              this.postPlayVerifySeekMs = 0;
              if (curAtPlay < 1500) {
                DiagLog.record('PLAYER', 'post-play seek verify cur=' + String(Math.floor(curAtPlay)) + ' -> ' + String(verifyTarget));
                this.seekPending = true;
                this.seekTargetMs = verifyTarget;
                this.seekStartTs = Date.now();
                av.seek(verifyTarget, media.SeekMode.SEEK_CLOSEST);
              }
            }
          } catch (_vse) {
          }
        }
        if (this.avSessionEnabled) {
          if (this.canPlayInBackground() || this.remoteCastActive) {
            this.flushDeferredAvSession(boundGen);
            void AvPlayerController.acquireBackgroundTask(AvPlayerController.appInBackground);
          } else if (AvPlayerController.sharedSession === null || !AvPlayerController.sharedSessionActivated ||
            AvPlayerController.sharedSessionOwner !== this) {
            if (AvPlayerController.appInBackground) {
              this.flushDeferredAvSession(boundGen);
            } else {
              this.scheduleDeferredAvSession(boundGen);
            }
          } else {
            void this.syncAvSessionState(true, av.currentTime);
          }
        }
        // 首帧流畅起播后，延迟 0.65s 无缝升至目标高画质（目标轨 init+sidx 已在首帧后完成预热）
        if (this.pendingUpgradeTarget !== null && !AvPlayerController.appInBackground) {
          this.scheduleSmoothUpgrade(boundGen, 650);
        }
        if (!AvPlayerController.appInBackground) {
          this.armProgressStallWatchdog(boundGen, boundAttempt);
        }
      } else if (state === 'paused') {
        this.clearStartupWatchdog();
        this.resetBufferingTracking();
        if (this.liveStreamMode) {
          this.livePausedAtTs = Date.now();
        }
        this.callbacks.onBuffering(false);
        DiagLog.record('PLAYER', 'paused reason=' + String(reason) + ' bg=' + (AvPlayerController.appInBackground ? '1' : '0') +
          ' user=' + (this.userPausedIntent ? '1' : '0'));
        const inSessionRebuild: boolean = Date.now() < this.sessionRebuildingUntil;
        const isForegroundFalsePause: boolean = !AvPlayerController.appInBackground &&
          (reason === media.StateChangeReason.BACKGROUND || inSessionRebuild) &&
          AvPlayerController.activeOwner === this &&
          !this.userPausedIntent &&
          !this.pausedForBgDisabled &&
          !this.pausedByAudioInterrupt &&
          (Date.now() - this.lastAudioInterruptTs) > 1200 &&
          !this.bgRecovering &&
          this.bgAutoRecoverCount < 3;
        if (isForegroundFalsePause) {
          this.bgAutoRecoverCount += 1;
          DiagLog.record('PLAYER', 'fg false-pause auto-resume reason=' + String(reason) + ' #' + String(this.bgAutoRecoverCount));
          try {
            av.setVolume(this.currentVolume);
          } catch (_fve) {
          }
          const basePos: number = this.getBestResumePosMs();
          this.armResumeVerifyWatchdog(boundGen, boundAttempt, basePos);
          void av.play().catch(() => {
            if (!this.disposed && !this.userPausedIntent && this.hasRecoverableSource()) {
              void this.recoverPlaybackAt(this.getBestResumePosMs(), 'fg-false-pause-err', true, false);
            }
          });
          return;
        }
        const isUnintendedBgPause: boolean = reason === media.StateChangeReason.BACKGROUND &&
          AvPlayerController.activeOwner === this &&
          this.avSessionEnabled &&
          this.canPlayInBackground() &&
          !this.userPausedIntent &&
          !this.pausedByAudioInterrupt &&
          (Date.now() - this.lastAudioInterruptTs) > 1500 &&
          !this.bgRecovering &&
          this.bgAutoRecoverCount < 2;
        if (isUnintendedBgPause) {
          void this.recoverFromBackgroundPause(av, boundGen, boundAttempt);
          return;
        }
        if (reason === media.StateChangeReason.BACKGROUND && this.canPlayInBackground() &&
          !this.userPausedIntent && !this.bgInterruptedByAudioFocus) {
          this.needsForegroundRecover = true;
        }
        void this.syncAvSessionState(false, av.currentTime);
        if (!this.remoteCastActive && !this.recoveringMidPlayback &&
          (AvPlayerController.activeOwner === this || AvPlayerController.activeOwner === null)) {
          AvPlayerController.scheduleReleaseBackgroundTask(2500);
        }
      } else if (state === 'stopped') {
        this.clearStartupWatchdog();
        this.resetBufferingTracking();
        this.callbacks.onBuffering(false);
        DiagLog.record('PLAYER', 'stopped reason=' + String(reason) + ' bg=' + (AvPlayerController.appInBackground ? '1' : '0') +
          ' pos=' + String(this.lastKnownPosMs));
        const isUnintendedBgStop: boolean = reason === media.StateChangeReason.BACKGROUND &&
          AvPlayerController.activeOwner === this &&
          this.avSessionEnabled &&
          this.canPlayInBackground() &&
          !this.userPausedIntent &&
          !this.pausedByAudioInterrupt &&
          (Date.now() - this.lastAudioInterruptTs) > 1500 &&
          !this.bgRecovering &&
          this.bgAutoRecoverCount < 2;
        if (isUnintendedBgStop) {
          void this.recoverFromBackgroundPause(av, boundGen, boundAttempt);
          return;
        }
        if (reason === media.StateChangeReason.BACKGROUND && this.canPlayInBackground() &&
          !this.userPausedIntent && !this.bgInterruptedByAudioFocus) {
          this.needsForegroundRecover = true;
        }
        void this.syncAvSessionState(false, this.getBestResumePosMs());
      } else if (state === 'completed') {
        this.clearStartupWatchdog();
        this.resetBufferingTracking();
        void this.syncAvSessionState(false, this.currentDurationMs);
        this.callbacks.onCompleted();
        if (!this.remoteCastActive &&
          (AvPlayerController.activeOwner === this || AvPlayerController.activeOwner === null)) {
          AvPlayerController.scheduleReleaseBackgroundTask(3000);
        }
      }
    });

    av.on('timeUpdate', (timeMs: number) => {
      if (!this.isCurrentEventSource(av)) {
        return;
      }
      if (this.currentState === 'stopped' || this.currentState === 'idle' || this.currentState === 'initialized') {
        return;
      }
      if (!this.liveStreamMode && this.postPlayVerifySeekMs > 2000 && this.currentState === 'playing') {
        const verifyTarget: number = this.postPlayVerifySeekMs;
        this.postPlayVerifySeekMs = 0;
        if (timeMs < 1200) {
          DiagLog.record('PLAYER', 'timeUpdate seek verify cur=' + String(Math.floor(timeMs)) + ' -> ' + String(verifyTarget));
          this.seekPending = true;
          this.seekTargetMs = verifyTarget;
          this.seekStartTs = Date.now();
          try {
            av.seek(verifyTarget, media.SeekMode.SEEK_CLOSEST);
          } catch (_tvse) {
          }
          return;
        }
      }
      if ((this.awaitingInitialSeekPlay || this.pendingSeekMs > 1500 || (this.bgRecovering && this.lastKnownPosMs > 2000)) &&
        timeMs < 1500) {
        return;
      }
      if (this.seekPending && this.seekTargetMs >= 0) {
        const seekElapsed: number = Date.now() - this.seekStartTs;
        const distToTarget: number = Math.abs(timeMs - this.seekTargetMs);
        if ((seekElapsed < 2500 && distToTarget > 15000) || (seekElapsed < 600 && distToTarget > 1500)) {
          return;
        }
      }
      if (timeMs > 0 && !this.firstFrameEmitted) {
        this.markFirstFrameRendered(this.loadGen);
      }
      const now: number = Date.now();
      // 拦截断流 EOF 瞬间无 seek 情况下进度条突然贴齐片尾的异常跳变，保护 evaluatePrematureCompleted 保留真实断点
      if (!this.liveStreamMode && !this.seekPending) {
        const totalDurForJump: number = this.resolveTotalDurationMs(av);
        if (totalDurForJump > 8000) {
          const endTolJump: number = Math.min(8000, Math.max(4000, Math.floor(totalDurForJump * 0.02)));
          const endThrJump: number = Math.max(0, totalDurForJump - endTolJump);
          const refPos: number = (this.resumeAnchorPosMs >= 0 && now <= this.resumeGuardUntilTs)
            ? Math.min(this.lastKnownPosMs >= 0 ? this.lastKnownPosMs : this.resumeAnchorPosMs, this.resumeAnchorPosMs)
            : this.lastKnownPosMs;
          if (refPos >= 0 && refPos < endThrJump && timeMs >= endThrJump) {
            const refTs: number = (this.resumeStartedTs > 0 && now <= this.resumeGuardUntilTs)
              ? this.resumeStartedTs
              : this.lastPosWallTs;
            const elapsedTickMs: number = refTs > 0 ? Math.max(0, now - refTs) : 0;
            const maxReachableMs: number = refPos + elapsedTickMs * Math.max(1.0, this.currentSpeed) * 1.35 + 6000;
            if (timeMs > maxReachableMs) {
              DiagLog.record('PLAYER', 'ignore eof timeUpdate jump ' + String(refPos) + '->' + String(Math.floor(timeMs)) + '/' + String(totalDurForJump));
              return;
            }
          }
        }
      }
      this.lastKnownPosMs = Math.max(0, Math.floor(timeMs));
      this.lastPosWallTs = now;
      this.lastTimeUpdateMs = timeMs;
      if (this.prematureCompletedCount > 0 && this.lastPrematureCompletedPosMs >= 0 &&
        this.lastKnownPosMs >= this.lastPrematureCompletedPosMs + 5000) {
        this.prematureCompletedCount = 0;
        this.lastPrematureCompletedPosMs = -1;
      }
      if (this.lastAdvancePosMs < 0 || timeMs < this.lastAdvancePosMs) {
        this.lastAdvancePosMs = timeMs;
      } else if ((timeMs - this.lastAdvancePosMs) >= 120) {
        this.lastAdvancePosMs = timeMs;
        this.lastProgressAdvanceTs = now;
        this.userPausedAtTs = 0;
        this.pausedPosSnapshotMs = -1;
        this.clearResumeVerifyWatchdog();
        if (this.bgAutoRecoverCount > 0 && !AvPlayerController.appInBackground) {
          this.bgAutoRecoverCount = 0;
        }
        if (this.midRecoveryCount > 0 && this.lastMidRecoveryTs > 0 && (now - this.lastMidRecoveryTs) >= 25000) {
          this.midRecoveryCount = 0;
        }
        if (this.seekPending && this.seekTargetMs >= 0 && Math.abs(timeMs - this.seekTargetMs) <= 15000) {
          this.seekPending = false;
          this.seekTargetMs = -1;
          if (this.seekWatchdogTimer >= 0) {
            clearTimeout(this.seekWatchdogTimer);
            this.seekWatchdogTimer = -1;
          }
        }
      }
      // 兜底消除鸿蒙 AVPlayer 偶发漏发 BUFFERING_END 导致的“画面已恢复推进却一直转圈”（独立于 100ms 逐帧间隔，兼容 0.5x/0.75x 倍速）
      if (this.isBufferingNow && this.currentState === 'playing' &&
        this.bufferingProgressBaseMs >= 0 && (timeMs - this.bufferingProgressBaseMs) >= 350) {
        this.isBufferingNow = false;
        this.bufferingStartTs = 0;
        this.clearMidRecoveryWatchdogs();
        this.callbacks.onBuffering(false);
      }
      this.callbacks.onTimeUpdate(timeMs);
    });

    av.on('seekDone', (seekDoneTime: number) => {
      if (!this.isCurrentEventSource(av)) {
        return;
      }
      this.clearInitialSeekTimer();
      let syncedDonePos: boolean = false;
      if (Number.isFinite(seekDoneTime) && seekDoneTime >= 0) {
        if (this.postPlayVerifySeekMs > 1500 && seekDoneTime >= this.postPlayVerifySeekMs - 4000) {
          this.postPlayVerifySeekMs = 0;
          this.lastKnownPosMs = Math.floor(seekDoneTime);
          this.lastPosWallTs = Date.now();
          syncedDonePos = true;
        } else if (!(this.postPlayVerifySeekMs > 1500 && seekDoneTime < 1500)) {
          this.lastKnownPosMs = Math.floor(seekDoneTime);
          this.lastPosWallTs = Date.now();
          syncedDonePos = true;
        }
        if (AvPlayerController.sharedSession !== null && this.avSessionEnabled) {
          void this.syncAvSessionState(this.currentState === 'playing', this.lastKnownPosMs);
        }
      }
      this.seekPending = false;
      this.seekTargetMs = -1;
      if (this.seekWatchdogTimer >= 0) {
        clearTimeout(this.seekWatchdogTimer);
        this.seekWatchdogTimer = -1;
      }
      if (this.awaitingInitialSeekPlay) {
        this.awaitingInitialSeekPlay = false;
        if (!this.disposed && !this.userPausedIntent && this.autoPlayNextPrepare &&
          this.player === av && this.getNativeState(av) === 'prepared') {
          this.startPreparedPlayback(av, this.loadGen, this.attemptGen);
        }
        return;
      }
      if (this.pendingNextSeekMs >= 0) {
        const nextMs: number = this.pendingNextSeekMs;
        this.pendingNextSeekMs = -1;
        this.seekTo(nextMs);
      } else {
        if (syncedDonePos) {
          this.callbacks.onTimeUpdate(this.lastKnownPosMs);
        }
        if (this.isBufferingNow && this.currentState === 'playing') {
          // seek 完成后若仍处于缓冲态，刷新播中卡顿看门狗以防跳转后新分片拉流卡死
          this.bufferingStartTs = Date.now();
          this.bufferingProgressBaseMs = this.lastKnownPosMs;
          this.armMidStallWatchdog(this.loadGen, this.attemptGen, false);
        }
      }
    });

    av.on('speedDone', (speedEnum: number) => {
      if (!this.isCurrentEventSource(av)) {
        return;
      }
      this.appliedNativeSpeedEnum = speedEnum;
      this.speedChangePending = false;
      this.clearSpeedDoneGuardTimer();
      const queued: number = this.pendingNativeSpeed;
      this.pendingNativeSpeed = -1;
      if (queued > 0 && this.mapSpeed(queued) !== this.appliedNativeSpeedEnum) {
        const stNow: string = this.getNativeState(av);
        if (stNow === 'prepared' || stNow === 'playing' || stNow === 'paused') {
          this.applyNativeSpeed(av, queued, true);
        }
      }
    });

    av.on('durationUpdate', (durMs: number) => {
      if (!this.isCurrentEventSource(av)) {
        return;
      }
      const cleanDur: number = Number.isFinite(durMs) && durMs > 0 ? Math.floor(durMs) : 0;
      const prevDur: number = this.currentDurationMs;
      this.currentDurationMs = cleanDur;
      this.callbacks.onDuration(durMs);
      if (cleanDur > 0 && Math.abs(cleanDur - prevDur) >= 1000) {
        this.metadataDirty = true;
        if (AvPlayerController.sharedSession !== null && AvPlayerController.sharedSessionOwner === this && this.avSessionEnabled) {
          void this.ensureAvSession();
        }
      }
    });

    av.on('videoSizeChange', (width: number, height: number) => {
      if (!this.isCurrentEventSource(av)) {
        return;
      }
      if (width > 0 && height > 0) {
        this.videoWidth = width;
        this.videoHeight = height;
        this.actualDecodedWidth = width;
        this.actualDecodedHeight = height;
        if (this.callbacks.onVideoSize !== undefined) {
          this.callbacks.onVideoSize(width, height);
        }
        this.notifyMatchedQualityBySize(width, height);
      }
    });

    av.on('trackChange', (_index: number, isSelected: boolean) => {
      if (!this.isCurrentEventSource(av)) {
        return;
      }
      if (isSelected && this.actualDecodedWidth > 0 && this.actualDecodedHeight > 0) {
        this.notifyMatchedQualityBySize(this.actualDecodedWidth, this.actualDecodedHeight);
      }
    });

    av.on('bufferingUpdate', (infoType: media.BufferingInfoType, _val: number) => {
      if (!this.isCurrentEventSource(av)) {
        return;
      }
      if (infoType === media.BufferingInfoType.BUFFERING_START) {
        const now: number = Date.now();
        if (!this.isBufferingNow) {
          this.isBufferingNow = true;
          this.bufferingStartTs = now;
          this.bufferingProgressBaseMs = this.lastKnownPosMs;
        }
        this.callbacks.onBuffering(true);
        if (this.firstFrameEmitted && this.currentState === 'playing') {
          this.armMidStallWatchdog(this.loadGen, this.attemptGen, false);
        }
        // 直播连续微卡顿检测：对 1.5s 内同一波解封装抖动去重，25 秒内出现 >=3 次独立欠载缓冲时软降权并轮转至下一健康 CDN/协议
        const liveInWarmup: boolean = this.loadStartTs > 0 && (now - this.loadStartTs) < 5500;
        if (this.liveStreamMode && this.firstFrameEmitted && this.currentState === 'playing' && !liveInWarmup) {
          const lastLiveStall: number = this.liveStallTimestamps.length > 0
            ? this.liveStallTimestamps[this.liveStallTimestamps.length - 1]
            : 0;
          if (lastLiveStall === 0 || (now - lastLiveStall) >= 1500) {
            this.liveStallTimestamps.push(now);
            const recentLive: number[] = [];
            for (let i = 0; i < this.liveStallTimestamps.length; i++) {
              if (now - this.liveStallTimestamps[i] <= 25000) {
                recentLive.push(this.liveStallTimestamps[i]);
              }
            }
            this.liveStallTimestamps = recentLive;
            if (this.liveStallTimestamps.length >= 3 && this.hasNextLiveCandidate() &&
              this.liveAutoRotateCount < 3 && (now - this.lastLiveRotateTs) >= 18000) {
              this.liveAutoRotateCount += 1;
              if (this.activePrimaryVideoUrl !== '') {
                NetUtil.reportHostSlow(this.activePrimaryVideoUrl);
              }
              this.rotateToNextLiveCandidate(this.loadGen, 'live-stutter-rotate');
            }
          }
        }
        // 起播/切画质刚完成、拖拽定位或长按临时倍速期间不计入永久降画质卡顿，避免长按倍速中途重建播放器造成断流卡死
        const inWarmupWindow: boolean = this.loadStartTs > 0 && (now - this.loadStartTs) < 4000;
        if (!this.liveStreamMode && !this.longPressBoostActive && PrefsStore.settings().autoDowngradeStutter &&
          this.currentState === 'playing' && !this.seekPending && !inWarmupWindow) {
          this.stallTimestamps.push(now);
          const recent: number[] = [];
          for (let i = 0; i < this.stallTimestamps.length; i++) {
            if (now - this.stallTimestamps[i] <= 15000) {
              recent.push(this.stallTimestamps[i]);
            }
          }
          this.stallTimestamps = recent;
          if (this.stallTimestamps.length >= 3 && this.callbacks.onStutterDowngrade !== undefined) {
            this.stallTimestamps = [];
            this.callbacks.onStutterDowngrade();
          }
        }
      } else if (infoType === media.BufferingInfoType.BUFFERING_END) {
        this.isBufferingNow = false;
        this.bufferingStartTs = 0;
        this.lastBufferingEndTs = Date.now();
        this.bufferingProgressBaseMs = -1;
        if (this.midStallWatchdogTimer >= 0) {
          clearTimeout(this.midStallWatchdogTimer);
          this.midStallWatchdogTimer = -1;
        }
        this.callbacks.onBuffering(false);
      }
    });

    av.on('startRenderFrame', () => {
      if (!this.isCurrentEventSource(av)) {
        return;
      }
      this.hadFatalError = false;
      this.isBufferingNow = false;
      this.bufferingStartTs = 0;
      this.clearMidRecoveryWatchdogs();
      this.markFirstFrameRendered(this.loadGen);
      this.callbacks.onBuffering(false);
      if (this.callbacks.onFirstFrame !== undefined) {
        this.callbacks.onFirstFrame();
      }
    });

    av.on('audioInterrupt', (ev: audio.InterruptEvent) => {
      if (!this.isCurrentEventSource(av)) {
        return;
      }
      DiagLog.record('AUDIO', 'interrupt force=' + String(ev.forceType) + ' hint=' + String(ev.hintType));
      if (ev.forceType === audio.InterruptForceType.INTERRUPT_FORCE) {
        if (ev.hintType === audio.InterruptHint.INTERRUPT_HINT_PAUSE ||
          ev.hintType === audio.InterruptHint.INTERRUPT_HINT_STOP) {
          // AVSession 切换重建期间系统可能下发瞬态音频焦点打断，前台非用户暂停态自动恢复，避免播中无故停住
          if (!AvPlayerController.appInBackground && !this.userPausedIntent &&
            Date.now() < this.sessionRebuildingUntil && AvPlayerController.activeOwner === this) {
            DiagLog.record('AUDIO', 'ignore transient interrupt during AVSession rebuild');
            setTimeout(() => {
              if (!this.disposed && !this.userPausedIntent && !AvPlayerController.appInBackground && this.player === av) {
                this.play();
              }
            }, 140);
            return;
          }
          this.lastAudioInterruptTs = Date.now();
          const realSt: string = this.getNativeState(av);
          const wasPlaying: boolean = this.currentState === 'playing' || realSt === 'playing' ||
            (this.autoPlayNextPrepare && (realSt === 'initialized' || realSt === 'prepared'));
          this.pausedByAudioInterrupt = ev.hintType === audio.InterruptHint.INTERRUPT_HINT_PAUSE && wasPlaying;
          if (ev.hintType === audio.InterruptHint.INTERRUPT_HINT_STOP && AvPlayerController.appInBackground && !this.pausedForBgDisabled) {
            this.bgInterruptedByAudioFocus = true;
          }
          // 遵循鸿蒙音频焦点规范：收到 INTERRUPT_FORCE 强打断时 AVPlayer 状态可能仍停在 playing，必须主动 pause 并同步内部态避免 UI/原生脱节
          const targetSt: string = realSt === 'stopped' ? 'stopped' : 'paused';
          this.currentState = targetSt;
          if (realSt === 'playing') {
            try {
              void av.pause().catch(() => {});
            } catch (_pe) {
            }
          }
          this.clearResumeVerifyWatchdog();
          this.clearProgressStallWatchdog();
          this.callbacks.onBuffering(false);
          this.callbacks.onStateChange(targetSt);
          void this.syncAvSessionState(false, this.getBestResumePosMs());
          if (!this.remoteCastActive) {
            AvPlayerController.scheduleReleaseBackgroundTask(2000);
          }
        }
      } else if (ev.forceType === audio.InterruptForceType.INTERRUPT_SHARE) {
        if (ev.hintType === audio.InterruptHint.INTERRUPT_HINT_RESUME) {
          this.bgInterruptedByAudioFocus = false;
          if (this.pausedByAudioInterrupt) {
            this.pausedByAudioInterrupt = false;
            void this.handleSessionPlayCommand();
          }
        }
      }
    });

    av.on('error', (err: BusinessError) => {
      if (this.player !== av) {
        return;
      }
      const boundGen: number = this.sourceGen;
      const boundAttempt: number = this.activeAttemptGen;
      if (this.disposed || boundGen === 0 || boundGen !== this.loadGen || boundAttempt === 0 || boundAttempt !== this.attemptGen) {
        return;
      }
      const realState: string = this.getNativeState(av);
      if (realState === 'idle' || realState === 'released') {
        return;
      }
      this.hadFatalError = true;
      if (AvPlayerController.appInBackground && !this.userPausedIntent && !this.bgInterruptedByAudioFocus &&
        (this.wasPlayingBeforeBg || this.currentState === 'playing')) {
        this.needsForegroundRecover = true;
      }
      this.handlePlaybackError(boundGen, boundAttempt, err.message !== '' ? err.message : ('错误码 ' + err.code));
    });
  }

  private pickStage1SafeTrack(
    bundle: PlayStreamBundle,
    currentLadder: VideoStreamTrack[],
    quickTrack: VideoStreamTrack | null,
    cfg: AppSettings
  ): VideoStreamTrack {
    const baseCandidate: VideoStreamTrack = quickTrack !== null
      ? quickTrack
      : currentLadder[currentLadder.length - 1];
    // 若当前为 HDR 真彩 (125) 在代理链路偶发异常，Stage 1 切换直连时先保留 125（优先 HEVC 10-bit），避免未验证解码即骤降 1080P AVC；
    // 若直连 125 仍解码失败，再由 Stage 2 (pickHdrFallbackTrack) 依次平滑降级至 4K SDR (120)
    if (baseCandidate.id === 125 && !isDolbyVisionTrack(baseCandidate)) {
      const fam: string = this.codecFamilyOf(baseCandidate.codecs);
      if (fam !== 'hevc10' && fam !== 'hevc') {
        for (let i = 0; i < bundle.dashVideos.length; i++) {
          const t: VideoStreamTrack = bundle.dashVideos[i];
          const tf: string = this.codecFamilyOf(t.codecs);
          if (t.id === 125 && !isDolbyVisionTrack(t) && (tf === 'hevc10' || tf === 'hevc')) {
            return this.cloneTrackWithCdn(t, cfg, false);
          }
        }
      }
      return baseCandidate;
    }
    // 若主链路使用了 HEVC / AV1 或超 1080P 轨失败，二级兜底自动选用全机型硬解最稳的 AVC 轨道（手动指定高画质时优先保持同画质 AVC）
    const capQn: number = this.exactQualityActive ? this.fallbackTargetQuality : Math.min(this.fallbackTargetQuality, 80);
    if (this.codecFamilyOf(baseCandidate.codecs) !== 'avc' || (!this.exactQualityActive && baseCandidate.id > 80)) {
      const avcTracks: VideoStreamTrack[] = [];
      for (let i = 0; i < bundle.dashVideos.length; i++) {
        if (this.codecFamilyOf(bundle.dashVideos[i].codecs) === 'avc' && !isHdrTrack(bundle.dashVideos[i])) {
          avcTracks.push(bundle.dashVideos[i]);
        }
      }
      if (avcTracks.length > 0) {
        const safeAvc: VideoStreamTrack = this.pickBestVideoTrack(avcTracks, capQn, 'avc');
        return this.cloneTrackWithCdn(safeAvc, cfg, false);
      }
    }
    return baseCandidate;
  }

  private handlePlaybackError(gen: number, attempt: number, msg: string): void {
    if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen) {
      return;
    }
    // 同一次 attempt 内 on('error') 与 prepare().catch() 会成对触发，去重防止跳过 Stage 1/2 兜底
    if (this.handledAttemptGen === attempt) {
      return;
    }
    this.handledAttemptGen = attempt;
    this.clearUpgradeTimer();
    this.clearStartupWatchdog();
    this.clearFgHealthTimer();
    this.clearMidRecoveryWatchdogs();
    this.clearProgressStallWatchdog();
    // 播中出错触发多级兜底时保留当前播放进度，避免从 00:00 重头播放（直播模式严格禁止 seek）
    if (!this.liveStreamMode) {
      const preservePos: number = this.pendingSeekMs > 1500
        ? this.pendingSeekMs
        : (this.lastKnownPosMs > 1500 ? this.lastKnownPosMs : 0);
      if (preservePos > 1500) {
        this.pendingSeekMs = preservePos;
      }
    } else {
      this.pendingSeekMs = 0;
    }
    if ((this.currentDashMode === 'direct' || this.liveStreamMode) && !this.firstFrameEmitted) {
      if (this.currentDashMode === 'direct') {
        this.activeDirectFailedBeforeFrame = true;
      }
      if (this.activePrimaryVideoUrl !== '') {
        NetUtil.reportHostFailure(this.activePrimaryVideoUrl);
      }
    } else if (this.currentDashMode === 'proxy' && !this.liveStreamMode) {
      this.reportActiveHostsFailed('proxy-error-stage' + String(this.fallbackStage));
    }
    DiagLog.record('PLAYER', 'error stage=' + String(this.fallbackStage) + ' mode=' + this.currentDashMode + ' qn=' + String(this.activeQualityId) + ' msg=' + msg);

    // 直播多协议/多 CDN 自动故障转移：FLV -> HLS fMP4 -> HLS TS -> 备用节点 -> HEVC 兜底
    if (this.liveStreamMode) {
      if ((this.liveCandidateIdx + 1) < this.liveCandidates.length) {
        this.liveCandidateIdx += 1;
        const nextLiveUrl: string = this.liveCandidates[this.liveCandidateIdx];
        const nextAttempt: number = ++this.attemptGen;
        this.activeSourceDirectUrl = nextLiveUrl;
        this.activeSourceFallbackDirectUrl = nextLiveUrl;
        this.activePrimaryVideoUrl = nextLiveUrl;
        DiagLog.record('PLAYER', 'fallback -> live #' + String(this.liveCandidateIdx) + ' host=' + NetUtil.extractHost(nextLiveUrl));
        void this.loadDirectUrlInternal(gen, nextAttempt, nextLiveUrl, 0, true, true);
        return;
      }
      if (this.firstFrameEmitted && this.callbacks.onRefreshStream !== undefined && !this.recoveringMidPlayback) {
        void this.recoverPlaybackAt(0, 'live-mid-error', true, false);
        return;
      }
      DiagLog.record('PLAYER', 'unrecovered live error: ' + msg);
      this.callbacks.onError(msg);
      return;
    }

    // 播中偶发错误优先走原位自愈（刷新连接池/换健康 CDN 并保持当前清晰度），避免误落入降清兜底
    if (this.firstFrameEmitted && !this.recoveringMidPlayback && this.midRecoveryCount < 2 && this.hasRecoverableSource()) {
      void this.recoverPlaybackAt(this.getBestResumePosMs(), 'mid-playback-error', true, false);
      return;
    }

    // Stage 1 兜底：若当前走代理失败则切换直连单轨（尽量保持目标清晰度，仅在 HEVC/AV1 失败时降编码为同清晰度 AVC）；若当前走直连/MP4 失败则切预热代理 DASH
    if (this.fallbackStage < 1 && this.fallbackProxyBundle !== null && this.fallbackProxyLadder.length > 0) {
      this.fallbackStage = 1;
      this.isBufferingNow = true;
      this.callbacks.onBuffering(true);
      const nextAttempt: number = ++this.attemptGen;
      const nextMode: string = this.currentDashMode === 'proxy' ? 'direct' : 'proxy';
      DiagLog.record('PLAYER', 'fallback -> stage1 ' + nextMode + '-dash');
      const b: PlayStreamBundle = this.fallbackProxyBundle;
      const ladder: VideoStreamTrack[] = this.fallbackProxyLadder;
      let a: VideoStreamTrack | null = this.fallbackProxyAudio;
      const qt: VideoStreamTrack | null = this.fallbackProxyQuickTrack;
      this.fallbackProxyBundle = null;
      this.fallbackProxyLadder = [];
      this.fallbackProxyAudio = null;
      this.fallbackProxyQuickTrack = null;
      let safeTrack: VideoStreamTrack = this.pickStage1SafeTrack(b, ladder, qt, PrefsStore.settings());
      // 直连模式优先使用接口原始签名 URL（不经 Tier4 跨节点主机名改写，防止 403 Forbidden）
      if (nextMode === 'direct') {
        for (let i = 0; i < b.dashVideos.length; i++) {
          if (b.dashVideos[i].id === safeTrack.id && b.dashVideos[i].codecs === safeTrack.codecs) {
            safeTrack = b.dashVideos[i];
            break;
          }
        }
        if (a !== null) {
          for (let i = 0; i < b.dashAudios.length; i++) {
            if (b.dashAudios[i].id === a.id) {
              a = b.dashAudios[i];
              break;
            }
          }
        }
      }
      const stage1Ladder: VideoStreamTrack[] = [safeTrack];
      this.activeVideoLadder = stage1Ladder;
      this.activeQualityId = safeTrack.id;
      this.activeTargetTrackWidth = safeTrack.width;
      this.activeTargetTrackHeight = safeTrack.height;
      this.pendingUpgradeTarget = null;
      if (this.callbacks.onQualityChanged !== undefined) {
        this.callbacks.onQualityChanged(safeTrack.id, safeTrack.label);
      }
      void this.loadDashSession(gen, nextAttempt, b, stage1Ladder, a, null, nextMode, true);
      return;
    }
    // Stage 2 兜底：若 HDR / 杜比视界 / 10-bit 轨解码失败，重建干净 AVPlayer 并通过预热代理降级至兼容 HDR10/SDR DASH 轨
    if (this.fallbackStage < 2 && this.fallbackAltBundle !== null && this.fallbackAltTrack !== null) {
      this.fallbackStage = 2;
      this.isBufferingNow = true;
      this.callbacks.onBuffering(true);
      const nextAttempt: number = ++this.attemptGen;
      const altBundle: PlayStreamBundle = this.fallbackAltBundle;
      const altTrack: VideoStreamTrack = this.fallbackAltTrack;
      const altAudio: VideoStreamTrack | null = this.fallbackAltAudio;
      this.fallbackAltBundle = null;
      this.fallbackAltTrack = null;
      this.fallbackAltAudio = null;
      const altIsHdr: boolean = isHdrTrack(altTrack);
      this.activeVideoLadder = [altTrack];
      this.activeQualityId = altTrack.id;
      this.pendingUpgradeTarget = null;
      this.notifyHdrState(altIsHdr);
      if (this.callbacks.onQualityChanged !== undefined) {
        this.callbacks.onQualityChanged(altTrack.id, altTrack.label);
      }
      DiagLog.record('PLAYER', 'fallback -> stage2 alt-dash qn=' + String(altTrack.id) + ' codecs=' + altTrack.codecs);
      void this.loadDashSession(gen, nextAttempt, altBundle, [altTrack], altAudio, null, 'proxy', true);
      return;
    }

    // Stage 3 兜底：重建干净 AVPlayer 并回退同源 MP4 直链（支持按需懒拉取 html5 MP4，彻底绕开 MPD/DASH）
    if (this.fallbackStage < 3 && (this.fallbackDirectUrl !== '' || this.fallbackDirectResolver !== null)) {
      this.fallbackStage = 3;
      this.isBufferingNow = true;
      this.callbacks.onBuffering(true);
      const nextAttempt: number = ++this.attemptGen;
      const url: string = this.fallbackDirectUrl;
      const resolver: (() => Promise<string>) | null = this.fallbackDirectResolver;
      this.fallbackDirectUrl = '';
      this.fallbackDirectResolver = null;
      this.activeVideoLadder = [];
      this.pendingUpgradeTarget = null;
      this.notifyHdrState(false);
      if (url !== '') {
        DiagLog.record('PLAYER', 'fallback -> stage3 direct-mp4');
        void this.loadDirectUrlInternal(gen, nextAttempt, url, this.pendingSeekMs, true);
        return;
      }
      if (resolver !== null) {
        DiagLog.record('PLAYER', 'fallback -> stage3 lazy direct-mp4');
        void resolver().then((resolvedUrl: string) => {
          if (this.disposed || gen !== this.loadGen || nextAttempt !== this.attemptGen) {
            return;
          }
          if (resolvedUrl !== '') {
            void this.loadDirectUrlInternal(gen, nextAttempt, resolvedUrl, this.pendingSeekMs, true);
          } else {
            DiagLog.record('PLAYER', 'unrecovered error (no mp4 fallback): ' + msg);
            this.callbacks.onError(msg);
          }
        }).catch(() => {
          if (this.disposed || gen !== this.loadGen || nextAttempt !== this.attemptGen) {
            return;
          }
          DiagLog.record('PLAYER', 'unrecovered error (mp4 resolver failed): ' + msg);
          this.callbacks.onError(msg);
        });
        return;
      }
    }

    DiagLog.record('PLAYER', 'unrecovered error: ' + msg);
    this.callbacks.onError(msg);
  }

  setMetadata(title: string, author: string, cover: string, durationMs: number): void {
    this.currentTitle = title;
    this.currentAuthor = author;
    this.currentCover = cover;
    this.currentDurationMs = Number.isFinite(durationMs) && durationMs > 0 ? Math.floor(durationMs) : 0;
    this.metadataAssetId = 'balabala_' + String(++AvPlayerController.avSessionAssetSeq);
    this.metadataDirty = true;
    // 若系统播控会话已由本控制器持有则即时刷新，否则延后至起播阶段统一激活并写入元数据
    if (AvPlayerController.sharedSession !== null && AvPlayerController.sharedSessionOwner === this && this.avSessionEnabled) {
      void this.ensureAvSession();
    }
  }

  private cloneTrackWithCdn(t: VideoStreamTrack, cfg: AppSettings, isAudio: boolean): VideoStreamTrack {
    const enforceDirectCell: boolean = cfg.biliDirectTraffic && NetUtil.isCellular();
    const ordered: string[] = (isAudio && cfg.audioIgnoreCdn && !enforceDirectCell)
      ? [t.baseUrl].concat(t.backupUrls)
      : NetUtil.buildOrderedCdnUrls(t.baseUrl, t.backupUrls, cfg.cdnNode, cfg.biliDirectTraffic, cfg.customCdnHost);
    const primaryUrl: string = ordered.length > 0 ? ordered[0] : t.baseUrl;
    const backups: string[] = ordered.length > 1 ? ordered.slice(1) : t.backupUrls;
    return {
      id: t.id,
      label: t.label,
      baseUrl: primaryUrl,
      backupUrls: backups,
      bandwidth: t.bandwidth,
      mimeType: t.mimeType,
      codecs: t.codecs,
      width: t.width,
      height: t.height,
      frameRate: t.frameRate,
      initRange: t.initRange,
      indexRange: t.indexRange
    };
  }

  private codecFamilyOf(codecs: string): string {
    const low: string = codecs.toLowerCase().trim();
    if (low.startsWith('dvh1') || low.startsWith('dvhe') || low.startsWith('dav1')) {
      return 'dv';
    }
    if (low.startsWith('hev1.2.') || low.startsWith('hvc1.2.')) {
      return 'hevc10';
    }
    if (low.startsWith('hev') || low.startsWith('hvc')) {
      return 'hevc';
    }
    if (low.startsWith('av01.')) {
      const parts: string[] = low.split('.');
      if (parts.length >= 4 && (parts[3] === '10' || parts[3] === '12')) {
        return 'av1_10';
      }
      return 'av1';
    }
    if (low.startsWith('av1')) {
      return 'av1';
    }
    return 'avc';
  }

  /**
   * 构造同编码清晰度阶梯（按 id / bandwidth 升序）：
   * - 包含 <= effectiveTarget 且与目标轨同编码族的所有档位，用于低清极速出首帧 + 无缝升清 + 原位切画质；
   * - HDR / 杜比视界 / 10-bit 轨道必须独占单轨 MPD，禁止与 8-bit SDR 轨混入同一 AdaptationSet，
   *   确保硬件解码器与 Surface 直接按 10-bit HDR 管线初始化。
   */
  private buildVideoLadder(
    rawTracks: VideoStreamTrack[],
    targetTrack: VideoStreamTrack,
    cfg: AppSettings
  ): VideoStreamTrack[] {
    if (isHdrTrack(targetTrack)) {
      return [this.cloneTrackWithCdn(targetTrack, cfg, false)];
    }
    const targetFamily: string = this.codecFamilyOf(targetTrack.codecs);
    const byQn: Map<number, VideoStreamTrack> = new Map<number, VideoStreamTrack>();
    for (let i = 0; i < rawTracks.length; i++) {
      const t: VideoStreamTrack = rawTracks[i];
      if (t.id > targetTrack.id || isHdrTrack(t)) {
        continue;
      }
      if (this.codecFamilyOf(t.codecs) !== targetFamily) {
        continue;
      }
      if (!isFpsCompatibleForSmoothSwitch(t, targetTrack)) {
        continue;
      }
      const existing: VideoStreamTrack | undefined = byQn.get(t.id);
      if (existing === undefined || t.bandwidth < existing.bandwidth) {
        byQn.set(t.id, this.cloneTrackWithCdn(t, cfg, false));
      }
    }
    // 确保目标轨一定在阶梯顶端
    byQn.set(targetTrack.id, this.cloneTrackWithCdn(targetTrack, cfg, false));
    const list: VideoStreamTrack[] = [];
    byQn.forEach((v: VideoStreamTrack) => {
      list.push(v);
    });
    list.sort((a: VideoStreamTrack, b: VideoStreamTrack) => {
      if (a.id !== b.id) {
        return a.id - b.id;
      }
      return a.bandwidth - b.bandwidth;
    });
    return list;
  }

  /** 选择低清秒开起播轨：优先 480P (32)，其次 360P (16)，再次低于目标轨的最低档位 */
  private pickQuickStartTrack(ladder: VideoStreamTrack[], targetTrack: VideoStreamTrack): VideoStreamTrack | null {
    if (ladder.length <= 1) {
      return null;
    }
    let pick480: VideoStreamTrack | null = null;
    let pick360: VideoStreamTrack | null = null;
    let lowestBelow: VideoStreamTrack | null = null;
    for (let i = 0; i < ladder.length; i++) {
      const t: VideoStreamTrack = ladder[i];
      if (t.id >= targetTrack.id) {
        continue;
      }
      if (lowestBelow === null) {
        lowestBelow = t;
      }
      if (t.id === 32) {
        pick480 = t;
      } else if (t.id === 16) {
        pick360 = t;
      }
    }
    if (NetUtil.isCellular()) {
      if (pick360 !== null) {
        return pick360;
      }
      if (pick480 !== null) {
        return pick480;
      }
    } else {
      if (pick480 !== null) {
        return pick480;
      }
      if (pick360 !== null) {
        return pick360;
      }
    }
    return lowestBelow;
  }

  /** 智能选择最佳清晰度阶梯与 CDN 线路，自适应直连/预热代理多码率 DASH（低清秒开→自动升清）/ HDR 10-bit 专属单轨 / 纯音频 / 直链起播 */
  async playBundle(
    bundle: PlayStreamBundle,
    targetQuality: number,
    directFallbackUrl: string,
    startMs: number = 0,
    autoPlay: boolean = true,
    audioOnly: boolean = false,
    preferDirect: boolean = false,
    allowFastStart: boolean = true,
    directFallbackResolver?: () => Promise<string>,
    forceRebuild: boolean = false,
    exactQuality: boolean = false,
    preferredAudioQn: number = 0
  ): Promise<VideoStreamTrack | null> {
    if (this.disposed) {
      return null;
    }
    await this.ensureCreated();
    if (this.disposed) {
      return null;
    }
    const prevPureAudio: boolean = this.pureAudioStream;
    const willPureAudio: boolean = audioOnly && bundle.dashAudios.length > 0;
    const effectiveRebuild: boolean = forceRebuild || prevPureAudio !== willPureAudio;
    const gen: number = ++this.loadGen;
    const attempt: number = ++this.attemptGen;
    this.audioOnlyActive = audioOnly;
    this.liveStreamMode = false;
    this.liveCandidates = [];
    this.liveCandidateIdx = 0;
    this.liveStallTimestamps = [];
    this.liveAutoRotateCount = 0;
    this.lastLiveRotateTs = 0;
    this.livePausedAtTs = 0;
    this.pureAudioStream = false;
    this.pausedByAudioInterrupt = false;
    this.bgInterruptedByAudioFocus = false;
    this.needsForegroundRecover = false;
    this.needsRebuildOnPlay = false;
    this.pausedForBgDisabled = false;
    this.userPausedIntent = false;
    this.bgAutoRecoverCount = 0;
    this.bgRecovering = false;
    if (AvPlayerController.sharedSession !== null && this.avSessionEnabled) {
      void this.syncAvSessionBackgroundMode();
      void this.syncAvSessionCommands();
    }
    this.prepareStarted = false;
    this.firstFrameEmitted = false;
    this.actualDecodedWidth = 0;
    this.actualDecodedHeight = 0;
    this.activeTargetTrackWidth = 0;
    this.activeTargetTrackHeight = 0;
    this.exactQualityActive = exactQuality;
    this.activeDirectFailedBeforeFrame = false;
    this.loadStartTs = Date.now();
    this.upgradeRetryCount = 0;
    const cfg: AppSettings = PrefsStore.settings();
    this.clearUpgradeTimer();
    this.clearStartupWatchdog();
    this.resetBufferingTracking();
    this.lastKnownPosMs = Math.max(0, Math.floor(startMs));
    this.lastPosWallTs = Date.now();
    this.userPausedAtTs = 0;
    this.pausedPosSnapshotMs = -1;
    this.resumeGuardUntilTs = 0;
    this.resumeAnchorPosMs = -1;
    this.resumeStartedTs = 0;
    this.lastTimeUpdateMs = -1;
    this.lastAdvancePosMs = -1;
    this.lastProgressAdvanceTs = 0;
    if (!this.recoveringMidPlayback) {
      this.midRecoveryCount = 0;
      this.prematureCompletedCount = 0;
      this.lastPrematureCompletedPosMs = -1;
    }
    this.pendingUpgradeTarget = null;
    this.activeVideoLadder = [];
    this.fallbackStage = 0;
    this.stallTimestamps = [];
    const effectiveAutoPlay: boolean = autoPlay || this.pendingPromoteAutoPlay;
    this.pendingPromoteAutoPlay = false;
    this.autoPlayNextPrepare = effectiveAutoPlay;
    if (effectiveAutoPlay) {
      this.claimAudioFocus();
      if (this.avSessionEnabled && this.canPlayInBackground() && AvPlayerController.appInBackground) {
        void AvPlayerController.acquireBackgroundTask(true);
      }
    }
    this.fallbackDirectUrl = directFallbackUrl !== '' ? directFallbackUrl : bundle.durlFallbackUrl;
    this.fallbackDirectResolver = directFallbackResolver !== undefined ? directFallbackResolver : null;
    this.activeSourceBundle = bundle;
    this.activeSourceAudio = null;
    this.activeSourceDirectUrl = '';
    this.activeSourceFallbackDirectUrl = this.fallbackDirectUrl;
    this.activeSourceFallbackResolver = this.fallbackDirectResolver;
    this.activeSourceTargetQn = targetQuality;
    this.fallbackProxyBundle = null;
    this.fallbackProxyLadder = [];
    this.fallbackProxyAudio = null;
    this.fallbackProxyQuickTrack = null;
    this.fallbackAltBundle = null;
    this.fallbackAltTrack = null;
    this.fallbackAltAudio = null;
    this.pendingSeekMs = startMs;

    // 仅音频模式（听视频 / 独立听）：只拉取 DASH 音频轨，大幅省流并支持后台持续播放
    if (audioOnly && bundle.dashAudios.length > 0) {
      this.pureAudioStream = true;
      this.notifyHdrState(false);
      const targetAudioQn: number = preferredAudioQn > 0
        ? preferredAudioQn
        : (NetUtil.isCellular() ? cfg.cellularAudioQuality : cfg.wifiAudioQuality);
      const pickedAudioOnly: VideoStreamTrack = this.pickBestAudioTrack(bundle.dashAudios, targetAudioQn);
      const enforceDirectCell: boolean = cfg.biliDirectTraffic && NetUtil.isCellular();
      const orderedAudioUrls: string[] = (cfg.audioIgnoreCdn && !enforceDirectCell)
        ? [pickedAudioOnly.baseUrl].concat(pickedAudioOnly.backupUrls ?? [])
        : NetUtil.buildOrderedCdnUrls(pickedAudioOnly.baseUrl, pickedAudioOnly.backupUrls, cfg.cdnNode, cfg.biliDirectTraffic, cfg.customCdnHost);
      const audioUrl: string = orderedAudioUrls.length > 0 ? orderedAudioUrls[0] : pickedAudioOnly.baseUrl;
      let backupAudioUrl: string = '';
      for (let i = 1; i < orderedAudioUrls.length; i++) {
        const cand: string = orderedAudioUrls[i];
        if (cand !== '' && cand !== audioUrl) {
          backupAudioUrl = cand;
          break;
        }
      }
      if (backupAudioUrl !== '') {
        this.fallbackDirectUrl = backupAudioUrl;
        this.activeSourceFallbackDirectUrl = backupAudioUrl;
      }
      this.activeSourceDirectUrl = audioUrl;
      await this.loadDirectUrlInternal(gen, attempt, audioUrl, startMs, effectiveRebuild);
      return pickedAudioOnly;
    }

    // 流畅优先模式强制最高 720P 起播（手动精确指定画质时不拦截）
    let effectiveTarget: number = targetQuality;
    if (!exactQuality && cfg.smoothPriority === 'on' && effectiveTarget > 64) {
      effectiveTarget = 64;
    }
    this.fallbackTargetQuality = effectiveTarget;
    const allowAutoHdr: boolean = !exactQuality && cfg.hdrPlayEnabled &&
      SafeArea.isDisplayHdrSupported() && !NetUtil.isCellular() && cfg.smoothPriority !== 'on';

    let videoLadder: VideoStreamTrack[] = [];
    let targetTrack: VideoStreamTrack | null = null;
    let audioTrack: VideoStreamTrack | null = null;

    if (bundle.dashVideos.length > 0) {
      const dvSupported: boolean = SafeArea.isDisplayDolbyVisionSupported();
      const rawBest: VideoStreamTrack = this.pickBestVideoTrack(
        bundle.dashVideos,
        effectiveTarget,
        cfg.preferVideoCodec,
        allowAutoHdr,
        cfg.hdrPlayEnabled,
        exactQuality
      );
      if (!dvSupported && isDolbyVisionTrack(rawBest)) {
        // 极端兜底：若片源所有 DASH 轨均为杜比视界且本机不支持其色彩映射，优先回退至标准 SDR MP4 避免偏紫偏绿
        let sdrMp4Url: string = this.fallbackDirectUrl;
        if (sdrMp4Url === '' && this.fallbackDirectResolver !== null) {
          try {
            sdrMp4Url = await this.fallbackDirectResolver();
          } catch (_dvMp4Err) {
            sdrMp4Url = '';
          }
          if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen) {
            return null;
          }
        }
        if (sdrMp4Url !== '') {
          DiagLog.record('PLAYER', 'dv-downgrade dash-only-dv -> direct-mp4 qn=' + String(rawBest.id));
          this.fallbackStage = 3;
          this.activeSourceDirectUrl = sdrMp4Url;
          this.fallbackDirectUrl = '';
          this.fallbackDirectResolver = null;
          this.activeVideoLadder = [];
          this.activeQualityId = Math.min(effectiveTarget, 64);
          this.notifyHdrState(false);
          if (this.callbacks.onQualityChanged !== undefined) {
            this.callbacks.onQualityChanged(this.activeQualityId, String(this.activeQualityId) + 'P');
          }
          await this.loadDirectUrlInternal(gen, attempt, sdrMp4Url, startMs, effectiveRebuild);
          return null;
        }
      }
      if (!dvSupported && isDolbyVisionQuality(effectiveTarget) && !isDolbyVisionTrack(rawBest)) {
        let has125Track: boolean = false;
        for (let i = 0; i < bundle.dashVideos.length; i++) {
          if (bundle.dashVideos[i].id === 125 && !isDolbyVisionTrack(bundle.dashVideos[i])) {
            has125Track = true;
            break;
          }
        }
        DiagLog.record(
          'PLAYER',
          'dv-downgrade qn=126 -> qn=' + String(rawBest.id) +
            ' codecs=' + rawBest.codecs +
            ' hdrOn=' + (cfg.hdrPlayEnabled ? '1' : '0') +
            ' hdrDisp=' + (SafeArea.isDisplayHdrSupported() ? '1' : '0') +
            ' has125=' + (has125Track ? '1' : '0')
        );
      }
      const targetCloned: VideoStreamTrack = this.cloneTrackWithCdn(rawBest, cfg, false);
      // B 站 DASH 为各清晰度独立 .m4s (SegmentBase)，直出目标单轨 MPD + RAM 首片预热可保证首帧即为清晰目标分辨率，
      // 彻底消除 480P->1080P SwitchMode.SMOOTH 缓冲滞留导致“显示 1080P 却一直模糊”及跨档切轨解码卡顿
      videoLadder = [targetCloned];
      targetTrack = targetCloned;
      const targetIsHdr: boolean = isHdrTrack(targetTrack) && (!isDolbyVisionTrack(targetTrack) || dvSupported);
      this.activeVideoLadder = videoLadder;
      this.activeQualityId = targetTrack.id;
      this.activeTargetTrackWidth = targetTrack.width;
      this.activeTargetTrackHeight = targetTrack.height;
      this.pendingUpgradeTarget = null;

      if (targetTrack.width > 0 && targetTrack.height > 0) {
        this.videoWidth = targetTrack.width;
        this.videoHeight = targetTrack.height;
        if (this.callbacks.onVideoSize !== undefined) {
          this.callbacks.onVideoSize(targetTrack.width, targetTrack.height);
        }
      }
      const targetAudioQn: number = NetUtil.isCellular() ? cfg.cellularAudioQuality : cfg.wifiAudioQuality;
      const pickedAudio: VideoStreamTrack | null = bundle.dashAudios.length > 0
        ? this.pickBestAudioTrack(bundle.dashAudios, targetAudioQn)
        : null;
      if (pickedAudio !== null) {
        audioTrack = this.cloneTrackWithCdn(pickedAudio, cfg, true);
        this.activeSourceAudio = audioTrack;
      }
      if (targetIsHdr) {
        const altTrack: VideoStreamTrack | null = this.pickHdrFallbackTrack(
          bundle.dashVideos,
          rawBest,
          cfg.preferVideoCodec,
          cfg
        );
        if (altTrack !== null) {
          this.fallbackAltBundle = bundle;
          this.fallbackAltTrack = altTrack;
          this.fallbackAltAudio = audioTrack;
        }
      }
    }

    // Story 竖屏秒开或用户显式选择「直链兼容 (MP4)」引擎时优先走同源 MP4 直链（手动选择 1080P 及以上或 HDR 轨时强制走 DASH，避免低清 MP4 冒充 1080P）
    const requiresDashTrack: boolean = exactQuality && targetTrack !== null && (isHdrTrack(targetTrack) || targetTrack.id >= 80);
    if (!requiresDashTrack && (preferDirect || cfg.playerEngine === 'direct_mp4') && this.fallbackDirectUrl !== '') {
      const directUrl: string = this.fallbackDirectUrl;
      this.activeSourceDirectUrl = directUrl;
      this.fallbackDirectUrl = '';
      this.fallbackDirectResolver = null;
      this.notifyHdrState(false);
      if (videoLadder.length > 0) {
        this.fallbackProxyBundle = bundle;
        this.fallbackProxyLadder = videoLadder;
        this.fallbackProxyAudio = audioTrack;
        this.fallbackProxyQuickTrack = null;
      } else {
        this.fallbackStage = 3;
      }
      this.activeQualityId = Math.min(effectiveTarget, 64);
      await this.loadDirectUrlInternal(gen, attempt, directUrl, startMs, effectiveRebuild);
      return (targetTrack !== null && targetTrack.id <= 64) ? targetTrack : null;
    }

    if (videoLadder.length > 0 && targetTrack !== null) {
      const allowTargetHdr: boolean = isHdrTrack(targetTrack) &&
        (!isDolbyVisionTrack(targetTrack) || SafeArea.isDisplayDolbyVisionSupported());
      this.notifyHdrState(allowTargetHdr);
      // 单轨目标 MPD 直出目标清晰度，配合流式 RAM 预热 + 多 CDN 故障转移加速代理，保证首帧清晰无切轨滞留
      const compactLadder: VideoStreamTrack[] = [targetTrack];
      this.activeVideoLadder = compactLadder;
      this.activePrimaryVideoUrl = targetTrack.baseUrl;
      this.fallbackProxyBundle = bundle;
      this.fallbackProxyLadder = compactLadder;
      this.fallbackProxyAudio = audioTrack;
      this.fallbackProxyQuickTrack = null;
      await this.loadDashSession(gen, attempt, bundle, compactLadder, audioTrack, null, 'proxy', effectiveRebuild);
      return targetTrack;
    }

    if (this.fallbackDirectUrl !== '') {
      this.fallbackStage = 3;
      this.notifyHdrState(false);
      const directUrl: string = this.fallbackDirectUrl;
      this.activeSourceDirectUrl = directUrl;
      this.fallbackDirectUrl = '';
      await this.loadDirectUrlInternal(gen, attempt, directUrl, startMs, effectiveRebuild);
      return null;
    }
    this.notifyHdrState(false);
    this.callbacks.onError('未获取到可用视频流');
    return null;
  }

  private matchesPreferredCodec(codecs: string, prefer: string): boolean {
    const low: string = codecs.toLowerCase().trim();
    if (prefer === 'hevc') {
      return low.startsWith('hev') || low.startsWith('hvc') || low.startsWith('dvh1') || low.startsWith('dvhe');
    }
    if (prefer === 'av1') {
      return low.startsWith('av01') || low.startsWith('av1') || low.startsWith('dav1');
    }
    return low.startsWith('avc');
  }

  private audioQualityRank(id: number): number {
    if (id === 30251) {
      return 5; // Hi-Res 无损
    }
    if (id === 30250) {
      return 4; // 杜比全景声
    }
    if (id === 30280) {
      return 3; // 192K 高品质
    }
    if (id === 30232) {
      return 2; // 132K 均衡
    }
    if (id === 30216) {
      return 1; // 64K 省流
    }
    return 0;
  }

  private pickBestAudioTrack(tracks: VideoStreamTrack[], targetAudioQn: number): VideoStreamTrack {
    for (let i = 0; i < tracks.length; i++) {
      if (tracks[i].id === targetAudioQn) {
        return tracks[i];
      }
    }
    const targetRank: number = this.audioQualityRank(targetAudioQn);
    let bestBelow: VideoStreamTrack | null = null;
    let bestBelowRank: number = -1;
    let lowestTrack: VideoStreamTrack = tracks[0];
    let lowestRank: number = this.audioQualityRank(tracks[0].id);
    for (let i = 0; i < tracks.length; i++) {
      const t: VideoStreamTrack = tracks[i];
      const rk: number = this.audioQualityRank(t.id);
      if (rk <= targetRank && (bestBelow === null || rk > bestBelowRank || (rk === bestBelowRank && t.bandwidth > bestBelow.bandwidth))) {
        bestBelow = t;
        bestBelowRank = rk;
      }
      if (rk < lowestRank) {
        lowestRank = rk;
        lowestTrack = t;
      }
    }
    return bestBelow !== null ? bestBelow : lowestTrack;
  }

  private isUhdTrack(t: VideoStreamTrack): boolean {
    return t.id >= 120 || t.width >= 2560 || t.height >= 1440;
  }

  private codecPriorityScore(
    codecs: string,
    prefer: string,
    hdrCandidate: boolean,
    uhdCandidate: boolean = false
  ): number {
    const low: string = codecs.toLowerCase().trim();
    const isAvcLike: boolean = low.startsWith('avc');
    const isHevcLike: boolean = low.startsWith('hev') || low.startsWith('hvc') ||
      low.startsWith('dvh1') || low.startsWith('dvhe');
    const isAv1Like: boolean = low.startsWith('av01') || low.startsWith('av1') || low.startsWith('dav1');

    // 智能默认编码策略（对齐官方客户端）：4K/8K/HDR 优先 HEVC（码率减半、硬解缓冲翻倍、消除高码率卡顿），1080P 及以下优先 AVC 极速起播
    if (prefer === 'auto' || prefer === '') {
      if (hdrCandidate || uhdCandidate) {
        if (isHevcLike) {
          return 100;
        }
        if (isAvcLike) {
          return 75;
        }
        if (isAv1Like) {
          return 55;
        }
        return 30;
      }
      if (isAvcLike) {
        return 100;
      }
      if (isHevcLike) {
        return 85;
      }
      if (isAv1Like) {
        return 55;
      }
      return 30;
    }

    if (this.matchesPreferredCodec(codecs, prefer)) {
      return 100;
    }
    if (hdrCandidate) {
      // 鸿蒙硬件解码对 10-bit HEVC HDR10/HLG/Vivid 兼容性最高，次选 AV1
      if (isHevcLike) {
        return 85;
      }
      if (isAv1Like) {
        return 60;
      }
      return 40;
    }
    if (uhdCandidate) {
      if (isHevcLike) {
        return 85;
      }
      if (isAvcLike) {
        return 75;
      }
      if (isAv1Like) {
        return 55;
      }
      return 30;
    }
    if (isAvcLike) {
      return 80;
    }
    if (isHevcLike) {
      return 70;
    }
    if (isAv1Like) {
      return 50;
    }
    return 30;
  }

  private pickHdrFallbackTrack(
    tracks: VideoStreamTrack[],
    failedTrack: VideoStreamTrack,
    preferCodec: string,
    cfg: AppSettings
  ): VideoStreamTrack | null {
    const hdrSupported: boolean = SafeArea.isDisplayHdrSupported();
    // 1. 杜比视界 (126) 失败且屏幕支持 HDR 并开启 HDR 开关时，优先降级到 HDR 真彩 (125) HEVC 10-bit，再降级至 4K SDR (120)
    if (failedTrack.id === 126 && hdrSupported && cfg.hdrPlayEnabled) {
      let best125: VideoStreamTrack | null = null;
      let best125Score: number = -1;
      for (let i = 0; i < tracks.length; i++) {
        const t: VideoStreamTrack = tracks[i];
        if (t.id === 125 && !isDolbyVisionTrack(t)) {
          const sc: number = this.codecPriorityScore(t.codecs, 'hevc', true, true);
          if (sc > best125Score) {
            best125Score = sc;
            best125 = t;
          }
        }
      }
      if (best125 !== null) {
        return this.cloneTrackWithCdn(best125, cfg, false);
      }
    }
    // 2. 若 125 的 AV1 10-bit 失败，先尝试同档位 125 HEVC 10-bit
    if (failedTrack.id === 125 && this.codecFamilyOf(failedTrack.codecs) !== 'hevc10' &&
      this.codecFamilyOf(failedTrack.codecs) !== 'hevc') {
      for (let i = 0; i < tracks.length; i++) {
        const t: VideoStreamTrack = tracks[i];
        const fam: string = this.codecFamilyOf(t.codecs);
        if (t.id === 125 && !isDolbyVisionTrack(t) && (fam === 'hevc10' || fam === 'hevc')) {
          return this.cloneTrackWithCdn(t, cfg, false);
        }
      }
    }
    // 3. 最终降级到同源最高画质 SDR DASH 轨（如 4K 120 / 1080P60 / 1080P）
    let bestSdr: VideoStreamTrack | null = null;
    let bestSdrScore: number = -1;
    for (let i = 0; i < tracks.length; i++) {
      const t: VideoStreamTrack = tracks[i];
      if (isHdrTrack(t) || isDolbyVisionTrack(t)) {
        continue;
      }
      const sc: number = this.codecPriorityScore(t.codecs, preferCodec, false, this.isUhdTrack(t));
      if (bestSdr === null || t.id > bestSdr.id || (t.id === bestSdr.id && sc > bestSdrScore)) {
        bestSdr = t;
        bestSdrScore = sc;
      }
    }
    return bestSdr !== null ? this.cloneTrackWithCdn(bestSdr, cfg, false) : null;
  }

  private pickBestVideoTrack(
    tracks: VideoStreamTrack[],
    targetQn: number,
    preferCodec: string = 'auto',
    allowAutoHdr: boolean = false,
    hdrEnabled: boolean = true,
    _exactQuality: boolean = false
  ): VideoStreamTrack {
    const dvSupported: boolean = SafeArea.isDisplayDolbyVisionSupported();
    const hdrSupported: boolean = SafeArea.isDisplayHdrSupported();
    let pool: VideoStreamTrack[] = tracks;
    let dvDowngraded: boolean = false;
    // 设备不支持杜比视界色彩映射时，自动过滤杜比视界轨（qn=126 或 dvh1/dvhe/dav1），彻底杜绝偏紫偏绿花屏
    if (!dvSupported) {
      const nonDv: VideoStreamTrack[] = [];
      for (let i = 0; i < tracks.length; i++) {
        if (!isDolbyVisionTrack(tracks[i])) {
          nonDv.push(tracks[i]);
        }
      }
      if (nonDv.length > 0) {
        pool = nonDv;
        if (isDolbyVisionQuality(targetQn)) {
          dvDowngraded = true;
        }
      }
    }

    let effectiveQn: number = targetQn;
    if (dvDowngraded) {
      // 杜比视界自动降级策略：屏幕支持 HDR 且开启 HDR 开关时优先降级至 HDR 真彩 (125)，片源无 125 轨或不支持 HDR 时再降级至 4K SDR (120)
      effectiveQn = (hdrEnabled && hdrSupported) ? 125 : 120;
    } else if (allowAutoHdr && hdrEnabled && effectiveQn >= 120 && effectiveQn < 125) {
      // Wi-Fi 4K 默认画质在 HDR 屏幕 + 开启 HDR 播放时自动优先选用 HDR 真彩 (125)（含杜比片源附带的 125 轨）
      for (let i = 0; i < pool.length; i++) {
        if (pool[i].id === 125) {
          effectiveQn = 125;
          break;
        }
      }
    }

    // 仅在关闭 HDR 开关，或由杜比视界降级到不支持 HDR 的屏幕时，跳过 10-bit HDR 轨直取清晰 SDR 轨（4K 120 等）
    const avoidHdr: boolean = (dvDowngraded && (!hdrEnabled || !hdrSupported)) ||
      (!hdrEnabled && !isHdrQuality(effectiveQn));

    // 1. 优先寻找匹配目标清晰度且编码兼容度最高的轨道
    let exactBest: VideoStreamTrack | null = null;
    let exactScore: number = -1;
    for (let i = 0; i < pool.length; i++) {
      const t: VideoStreamTrack = pool[i];
      if (t.id === effectiveQn && !(avoidHdr && isHdrTrack(t))) {
        const sc: number = this.codecPriorityScore(t.codecs, preferCodec, isHdrTrack(t), this.isUhdTrack(t));
        if (sc > exactScore) {
          exactScore = sc;
          exactBest = t;
        }
      }
    }
    if (exactBest === null && avoidHdr && effectiveQn >= 120) {
      // 兜底：若 4K (120) 档位仅存在 10-bit 编码轨（非 125 HDR 真彩、非杜比视界），仍优先保留 4K 而非跌回 1080P
      for (let i = 0; i < pool.length; i++) {
        const t: VideoStreamTrack = pool[i];
        if (t.id === 120 && !isDolbyVisionTrack(t)) {
          const sc: number = this.codecPriorityScore(t.codecs, preferCodec, false, true);
          if (sc > exactScore) {
            exactScore = sc;
            exactBest = t;
          }
        }
      }
    }
    if (exactBest !== null) {
      return exactBest;
    }
    // 2. 否则找不超过 effectiveQn 的最高清轨道
    let best: VideoStreamTrack | null = null;
    let bestScore: number = -1;
    for (let i = 0; i < pool.length; i++) {
      const t: VideoStreamTrack = pool[i];
      if (t.id > effectiveQn) {
        continue;
      }
      if (avoidHdr && isHdrTrack(t)) {
        continue;
      }
      const sc: number = this.codecPriorityScore(t.codecs, preferCodec, isHdrTrack(t), this.isUhdTrack(t));
      if (best === null || t.id > best.id || (t.id === best.id && sc > bestScore)) {
        best = t;
        bestScore = sc;
      }
    }
    if (best !== null) {
      return best;
    }
    // 3. 若全部轨道高于 effectiveQn（或仅剩 HDR 轨），回退选取最低可用档位（优先 SDR）
    let fallback: VideoStreamTrack = pool[0];
    for (let i = 1; i < pool.length; i++) {
      const t: VideoStreamTrack = pool[i];
      const tHdr: boolean = isHdrTrack(t);
      const fbHdr: boolean = isHdrTrack(fallback);
      if (avoidHdr && tHdr !== fbHdr) {
        if (!tHdr) {
          fallback = t;
        }
        continue;
      }
      if (t.id < fallback.id || (t.id === fallback.id &&
        this.codecPriorityScore(t.codecs, preferCodec, tHdr, this.isUhdTrack(t)) >
        this.codecPriorityScore(fallback.codecs, preferCodec, fbHdr, this.isUhdTrack(fallback)))) {
        fallback = t;
      }
    }
    return fallback;
  }

  private async loadDashSession(
    gen: number,
    attempt: number,
    bundle: PlayStreamBundle,
    videoLadder: VideoStreamTrack[],
    audioTrack: VideoStreamTrack | null,
    quickStartTrack: VideoStreamTrack | null,
    dashMode: string,
    forceRebuild: boolean = false
  ): Promise<void> {
    await this.enqueueOp(async () => {
      if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen) {
        return;
      }
      try {
        this.currentDashMode = dashMode === 'proxy' ? 'proxy' : 'direct';
        const av: media.AVPlayer | null = await this.prepareIdlePlayer(forceRebuild);
        if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen || av === null) {
          return;
        }
        const isSeekStart: boolean = this.pendingSeekMs > 1500;
        await LocalMpdServer.shared().ensureHealthy();
        let mpdUrl: string = '';
        if (dashMode === 'hybrid') {
          mpdUrl = await LocalMpdServer.shared().publishHybridDashSession(bundle, videoLadder, audioTrack, this.currentSpeed);
        } else if (dashMode === 'proxy') {
          mpdUrl = await LocalMpdServer.shared().publishProxyDashSession(bundle, videoLadder, audioTrack, isSeekStart, this.currentSpeed);
        } else {
          mpdUrl = await LocalMpdServer.shared().publishDirectDashSession(bundle, videoLadder, audioTrack);
        }
        if (mpdUrl === '') {
          await LocalMpdServer.shared().restart();
          if (dashMode === 'proxy') {
            mpdUrl = await LocalMpdServer.shared().publishProxyDashSession(bundle, videoLadder, audioTrack, isSeekStart, this.currentSpeed);
          } else {
            mpdUrl = await LocalMpdServer.shared().publishDirectDashSession(bundle, videoLadder, audioTrack);
          }
        }
        const sidMatch: RegExpMatchArray | null = mpdUrl.match(/\/stream_(\d+)\.mpd/);
        this.activeDashSid = (sidMatch !== null && sidMatch.length > 1)
          ? Number(sidMatch[1])
          : LocalMpdServer.shared().lastSessionId();
        if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen || this.player !== av) {
          return;
        }
        if (mpdUrl === '') {
          this.handlePlaybackError(gen, attempt, '本机 MPD 服务启动失败');
          return;
        }
        const cfgNow: AppSettings = PrefsStore.settings();
        const startTrack: VideoStreamTrack = quickStartTrack !== null
          ? quickStartTrack
          : videoLadder[videoLadder.length - 1];
        // 按华为官方流媒体优化标准：preferredBufferDuration 控制环形缓冲上限（N*1MB）；
        // 1080P+/60fps/4K/HDR/8K 等高码率轨给满 20MB 环形缓冲以承载长按 2x/3x 倍速吞吐；
        // Story 紧凑缓冲模式在高分辨率轨同样放宽至 14MB / 0.5s 复播水位，避免 0.2s 过低水位引发倍速高频微卡顿循环
        const isHighResTrack: boolean = startTrack.id >= 112 || startTrack.height >= 1440 ||
          startTrack.width >= 2560 || startTrack.bandwidth >= 4500000;
        const bufDur: number = this.compactBufferMode
          ? (isHighResTrack ? 14 : (startTrack.id >= 80 ? 10 : 5))
          : (cfgNow.smoothPriority === 'on'
            ? Math.min(12, Math.max(6, cfgNow.bufferDurationSec * 2))
            : (isHighResTrack
              ? 20
              : (startTrack.id >= 80
                ? Math.min(20, Math.max(18, cfgNow.bufferDurationSec * 3))
                : Math.min(20, Math.max(12, cfgNow.bufferDurationSec * 2)))));
        const src: media.MediaSource = media.createMediaSourceWithUrl(mpdUrl, this.buildHeaders());
        const wantHdr: boolean = this.activeIsHdr && SafeArea.isDisplayHdrSupported();
        const strategy: media.PlaybackStrategy = {
          preferredBufferDuration: bufDur,
          showFirstFrameOnPrepare: !isSeekStart,
          preferredHdr: wantHdr
        };
        if (this.compactBufferMode) {
          strategy.preferredBufferDurationForPlaying = isHighResTrack ? 0.5 : 0.2;
        }
        if (startTrack.width > 0 && startTrack.height > 0) {
          strategy.preferredWidth = startTrack.width;
          strategy.preferredHeight = startTrack.height;
        }
        this.sourceGen = gen;
        this.activeAttemptGen = attempt;
        this.prepareStarted = false;
        await av.setMediaSource(src, strategy);
        if (!this.disposed && gen === this.loadGen && attempt === this.attemptGen &&
          this.player === av && this.getNativeState(av) === 'initialized') {
          this.triggerPrepareIfReady(av, gen, attempt);
        }
      } catch (e) {
        if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen) {
          return;
        }
        this.sourceGen = 0;
        this.activeAttemptGen = 0;
        this.hadFatalError = true;
        this.handlePlaybackError(gen, attempt, '加载 DASH 流失败: ' + String(e));
      }
    });
  }

  private async loadDirectUrlInternal(
    gen: number,
    attempt: number,
    url: string,
    startMs: number,
    forceRebuild: boolean = false,
    isLiveStream: boolean = false
  ): Promise<void> {
    if (url === '') {
      return;
    }
    this.pendingSeekMs = isLiveStream ? 0 : startMs;
    await this.enqueueOp(async () => {
      if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen) {
        return;
      }
      try {
        this.currentDashMode = isLiveStream ? 'live' : 'mp4';
        this.activePrimaryVideoUrl = url;
        const av: media.AVPlayer | null = await this.prepareIdlePlayer(forceRebuild);
        if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen || av === null) {
          return;
        }
        const cfgNow: AppSettings = PrefsStore.settings();
        const isCell: boolean = NetUtil.isCellular();
        // 直播缓冲与抗抖动策略（对齐华为官方流媒体优化标准）：
        // 1. 环形缓冲由原 4MB（低于官方 5MB 下限）提升至 12~18MB，使原画/蓝光直播具备与普通点播同等级的抗网络抖动能力；
        // 2. 起播/复播水位线由 0.5s 提升至 1.0s（蜂窝/长缓冲 1.5s），兼顾秒开与覆盖完整 1s fMP4 分片/GOP，避免 0.5s 欠载循环卡顿；
        // 3. 启用鸿蒙原生直播智能追帧水位线 thresholdForAutoQuickPlay（5.0s+），大缓冲下依然自动 1.2x 追帧控制延迟不累积。
        const livePlayWaterline: number = isCell ? 1.5 : (cfgNow.bufferDurationSec >= 8 ? 1.5 : 1.0);
        const directBuf: number = isLiveStream
          ? (this.compactBufferMode
            ? 6
            : (cfgNow.smoothPriority === 'on'
              ? Math.min(12, Math.max(8, cfgNow.bufferDurationSec * 2))
              : Math.min(18, Math.max(12, cfgNow.bufferDurationSec * 2 + 2))))
          : (this.compactBufferMode
            ? 4
            : Math.min(20, Math.max(10, cfgNow.bufferDurationSec * 2)));
        const src: media.MediaSource = media.createMediaSourceWithUrl(url, this.buildHeaders(isLiveStream));
        const directStrategy: media.PlaybackStrategy = {
          preferredBufferDuration: directBuf,
          preferredBufferDurationForPlaying: isLiveStream ? livePlayWaterline : 0.15,
          showFirstFrameOnPrepare: !this.pureAudioStream && (isLiveStream || this.pendingSeekMs <= 1500),
          preferredHdr: !isLiveStream && !this.pureAudioStream && cfgNow.hdrPlayEnabled && SafeArea.isDisplayHdrSupported()
        };
        if (isLiveStream) {
          directStrategy.thresholdForAutoQuickPlay = Math.max(5.0, livePlayWaterline + 3.5);
        }
        this.sourceGen = gen;
        this.activeAttemptGen = attempt;
        this.prepareStarted = false;
        await av.setMediaSource(src, directStrategy);
        if (!this.disposed && gen === this.loadGen && attempt === this.attemptGen &&
          this.player === av && this.getNativeState(av) === 'initialized') {
          this.triggerPrepareIfReady(av, gen, attempt);
        }
      } catch (e) {
        if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen) {
          return;
        }
        this.sourceGen = 0;
        this.activeAttemptGen = 0;
        this.hadFatalError = true;
        this.handlePlaybackError(gen, attempt, (isLiveStream ? '加载直播流失败: ' : '加载视频流失败: ') + String(e));
      }
    });
  }

  /**
   * 直播专用起播入口：
   * - 接收跨协议/多 CDN 候选队列，携带 live.bilibili.com 防盗链头与低延迟缓冲策略；
   * - 启用起播准备/首帧看门狗，单节点超时或解封装报错自动重建 AVPlayer 切换下一候选；
   * - 严格屏蔽 seek / setSpeed / loop，杜绝鸿蒙 AVPlayer 直播态 5400102/5400106 异常。
   */
  async loadLiveStream(
    candidates: string[],
    autoPlay: boolean = true,
    forceRebuild: boolean = true,
    audioOnly: boolean = false
  ): Promise<void> {
    if (this.disposed) {
      return;
    }
    const cleanUrls: string[] = [];
    for (let i = 0; i < candidates.length; i++) {
      const u: string = candidates[i].trim();
      if (u !== '' && cleanUrls.indexOf(u) < 0) {
        cleanUrls.push(u);
      }
    }
    if (cleanUrls.length === 0) {
      return;
    }
    await this.ensureCreated();
    if (this.disposed) {
      return;
    }
    const gen: number = ++this.loadGen;
    const attempt: number = ++this.attemptGen;
    this.clearUpgradeTimer();
    this.clearStartupWatchdog();
    this.resetBufferingTracking();
    this.liveStreamMode = true;
    this.liveCandidates = cleanUrls;
    if (AvPlayerController.sharedSession !== null && this.avSessionEnabled) {
      void this.syncAvSessionCommands();
    }
    this.liveCandidateIdx = 0;
    this.livePausedAtTs = 0;
    this.liveStallTimestamps = [];
    this.liveAutoRotateCount = 0;
    this.lastLiveRotateTs = 0;
    this.currentSpeed = 1.0;
    this.loopSingle = false;
    this.pendingSeekMs = 0;
    this.lastKnownPosMs = 0;
    this.lastPosWallTs = Date.now();
    this.lastTimeUpdateMs = -1;
    this.lastAdvancePosMs = -1;
    this.lastProgressAdvanceTs = 0;
    if (!this.recoveringMidPlayback) {
      this.midRecoveryCount = 0;
      this.prematureCompletedCount = 0;
      this.lastPrematureCompletedPosMs = -1;
    }
    this.firstFrameEmitted = false;
    this.audioOnlyActive = audioOnly;
    this.pureAudioStream = audioOnly;
    this.pausedByAudioInterrupt = false;
    this.bgInterruptedByAudioFocus = false;
    this.needsForegroundRecover = false;
    this.needsRebuildOnPlay = false;
    this.pausedForBgDisabled = false;
    this.userPausedIntent = false;
    this.bgAutoRecoverCount = 0;
    this.bgRecovering = false;
    this.activeDirectFailedBeforeFrame = false;
    this.loadStartTs = Date.now();
    this.pendingUpgradeTarget = null;
    this.activeVideoLadder = [];
    this.fallbackStage = 3;
    this.notifyHdrState(false);
    const effectiveAutoPlay: boolean = autoPlay || this.pendingPromoteAutoPlay;
    this.pendingPromoteAutoPlay = false;
    this.autoPlayNextPrepare = effectiveAutoPlay;
    if (effectiveAutoPlay) {
      this.claimAudioFocus();
      if (this.avSessionEnabled && this.canPlayInBackground() && AvPlayerController.appInBackground) {
        void AvPlayerController.acquireBackgroundTask(true);
      }
    }
    const primaryUrl: string = cleanUrls[0];
    this.activeSourceBundle = null;
    this.activeSourceAudio = null;
    this.activeSourceDirectUrl = primaryUrl;
    this.activeSourceFallbackDirectUrl = primaryUrl;
    this.activeSourceFallbackResolver = null;
    this.activePrimaryVideoUrl = primaryUrl;
    this.fallbackDirectUrl = '';
    this.fallbackDirectResolver = null;
    this.fallbackProxyBundle = null;
    this.fallbackProxyLadder = [];
    this.fallbackProxyAudio = null;
    this.fallbackProxyQuickTrack = null;
    this.fallbackAltBundle = null;
    this.fallbackAltTrack = null;
    this.fallbackAltAudio = null;
    DiagLog.record('PLAYER', 'loadLive count=' + String(cleanUrls.length) + ' host0=' + NetUtil.extractHost(primaryUrl));
    await this.loadDirectUrlInternal(gen, attempt, primaryUrl, 0, forceRebuild, true);
  }

  async loadDirectUrl(
    url: string,
    startMs: number = 0,
    autoPlay: boolean = true,
    forceRebuild: boolean = false,
    audioOnly: boolean = false
  ): Promise<void> {
    if (this.disposed || url === '') {
      return;
    }
    await this.ensureCreated();
    if (this.disposed) {
      return;
    }
    const gen: number = ++this.loadGen;
    const attempt: number = ++this.attemptGen;
    this.clearUpgradeTimer();
    this.clearStartupWatchdog();
    this.resetBufferingTracking();
    this.liveStreamMode = false;
    this.liveCandidates = [];
    if (AvPlayerController.sharedSession !== null && this.avSessionEnabled) {
      void this.syncAvSessionCommands();
    }
    this.liveCandidateIdx = 0;
    this.liveStallTimestamps = [];
    this.liveAutoRotateCount = 0;
    this.lastLiveRotateTs = 0;
    this.livePausedAtTs = 0;
    this.lastKnownPosMs = Math.max(0, Math.floor(startMs));
    this.lastPosWallTs = Date.now();
    this.userPausedAtTs = 0;
    this.pausedPosSnapshotMs = -1;
    this.resumeGuardUntilTs = 0;
    this.resumeAnchorPosMs = -1;
    this.resumeStartedTs = 0;
    this.lastTimeUpdateMs = -1;
    this.lastAdvancePosMs = -1;
    this.lastProgressAdvanceTs = 0;
    if (!this.recoveringMidPlayback) {
      this.midRecoveryCount = 0;
      this.prematureCompletedCount = 0;
      this.lastPrematureCompletedPosMs = -1;
    }
    this.firstFrameEmitted = false;
    this.audioOnlyActive = audioOnly;
    this.pureAudioStream = audioOnly;
    this.pausedByAudioInterrupt = false;
    this.bgInterruptedByAudioFocus = false;
    this.needsForegroundRecover = false;
    this.needsRebuildOnPlay = false;
    this.pausedForBgDisabled = false;
    this.userPausedIntent = false;
    this.bgAutoRecoverCount = 0;
    this.bgRecovering = false;
    this.activeDirectFailedBeforeFrame = false;
    this.loadStartTs = Date.now();
    this.pendingUpgradeTarget = null;
    this.activeVideoLadder = [];
    this.fallbackStage = 3;
    this.notifyHdrState(false);
    const effectiveAutoPlay: boolean = autoPlay || this.pendingPromoteAutoPlay;
    this.pendingPromoteAutoPlay = false;
    this.autoPlayNextPrepare = effectiveAutoPlay;
    if (effectiveAutoPlay) {
      this.claimAudioFocus();
      if (this.avSessionEnabled && this.canPlayInBackground() && AvPlayerController.appInBackground) {
        void AvPlayerController.acquireBackgroundTask(true);
      }
    }
    this.activeSourceBundle = null;
    this.activeSourceAudio = null;
    this.activeSourceDirectUrl = url;
    this.activeSourceFallbackDirectUrl = url;
    this.activeSourceFallbackResolver = null;
    this.fallbackDirectUrl = '';
    this.fallbackDirectResolver = null;
    this.fallbackProxyBundle = null;
    this.fallbackProxyLadder = [];
    this.fallbackProxyAudio = null;
    this.fallbackProxyQuickTrack = null;
    this.fallbackAltBundle = null;
    this.fallbackAltTrack = null;
    this.fallbackAltAudio = null;
    await this.loadDirectUrlInternal(gen, attempt, url, startMs, forceRebuild);
  }

  getState(): string {
    if (this.player !== null) {
      return this.getNativeState(this.player);
    }
    return this.currentState;
  }

  /** 是否处于非用户主动暂停的在播或起播衔接态（供站内路由覆盖后返回自动续播判定） */
  isActivelyPlayingOrResuming(): boolean {
    if (this.disposed || this.userPausedIntent) {
      return false;
    }
    const st: string = this.getState();
    return st === 'playing' || (this.autoPlayNextPrepare && (st === 'initialized' || st === 'prepared'));
  }

  togglePlayPause(): boolean {
    if (this.disposed || this.player === null) {
      return false;
    }
    const st: string = this.getNativeState(this.player);
    if (st === 'playing') {
      this.pause();
      return true;
    }
    return this.play();
  }

  pause(): void {
    this.clearFgHealthTimer();
    this.clearResumeVerifyWatchdog();
    this.pausedByAudioInterrupt = false;
    this.needsForegroundRecover = false;
    this.pausedForBgDisabled = false;
    const nowPauseTs: number = Date.now();
    this.userPausedIntent = true;
    this.userPausedAtTs = nowPauseTs;
    const snapPos: number = this.getBestResumePosMs();
    if (snapPos >= 0) {
      this.pausedPosSnapshotMs = snapPos;
    }
    this.lastPosWallTs = nowPauseTs;
    if (!this.pipActive) {
      this.disarmAutoPiPNow();
    }
    if (this.player === null) {
      return;
    }
    const st: string = this.getNativeState(this.player);
    if (st === 'playing') {
      void this.player.pause().catch((err: BusinessError) => {
        DiagLog.record('PLAYER', 'pause failed state=' + st + ' err=' + String(err.code) + ' ' + err.message);
      });
    } else if (st === 'initialized' || st === 'prepared') {
      this.autoPlayNextPrepare = false;
      if (!this.remoteCastActive) {
        AvPlayerController.scheduleReleaseBackgroundTask(2000);
      }
    }
  }

  play(): boolean {
    if (this.disposed) {
      return false;
    }
    const nowPlayTs: number = Date.now();
    const pausedSnapPos: number = this.pausedPosSnapshotMs;
    const wasUserPaused: boolean = this.userPausedIntent || this.userPausedAtTs > 0;
    this.pausedByAudioInterrupt = false;
    this.bgInterruptedByAudioFocus = false;
    this.needsForegroundRecover = false;
    this.pausedForBgDisabled = false;
    this.userPausedIntent = false;
    this.bgAutoRecoverCount = 0;
    this.awaitingInitialSeekPlay = false;
    this.clearInitialSeekTimer();
    // 每次恢复播放立即刷新墙钟锚点，杜绝锁屏/暂停等待时长计入 evaluatePrematureCompleted 的流逝时间导致假完播跳下一视频
    this.lastPosWallTs = nowPlayTs;
    if (wasUserPaused && !this.liveStreamMode) {
      const anchorPos: number = pausedSnapPos >= 0 ? pausedSnapPos : this.getBestResumePosMs();
      this.resumeAnchorPosMs = Math.max(0, anchorPos);
      this.resumeStartedTs = nowPlayTs;
      this.resumeGuardUntilTs = nowPlayTs + 8000;
    }
    // 若上一轮后台自愈卡死超过 6 秒，用户手动点播放时强制解卡并允许立即重建续播
    if (this.recoveringMidPlayback && this.recoverStartedTs > 0 && (Date.now() - this.recoverStartedTs) >= 6000) {
      DiagLog.record('PLAYER', 'play() broke stale mid-recovery >6s');
      this.recoveringMidPlayback = false;
      this.recoverStartedTs = 0;
      this.attemptGen += 1;
    }
    if (this.player === null) {
      if (this.hasRecoverableSource()) {
        void this.recoverPlaybackAt(this.liveStreamMode ? 0 : this.getBestResumePosMs(), 'play-no-player', true, true);
        return true;
      }
      return false;
    }
    const av: media.AVPlayer = this.player;
    const st: string = this.getNativeState(av);
    if (this.avSessionEnabled && (this.canPlayInBackground() || this.remoteCastActive)) {
      void AvPlayerController.acquireBackgroundTask(AvPlayerController.appInBackground);
      if (AvPlayerController.sharedSession === null || !AvPlayerController.sharedSessionActivated ||
        AvPlayerController.sharedSessionOwner !== this) {
        this.flushDeferredAvSession(this.loadGen);
      } else {
        void this.syncAvSessionBackgroundMode();
      }
    }
    const proxyDead: boolean = this.currentDashMode === 'proxy' &&
      this.activeDashSid > 0 &&
      !LocalMpdServer.shared().isSessionAlive(this.activeDashSid);
    if ((proxyDead || this.needsRebuildOnPlay) && this.hasRecoverableSource()) {
      const why: string = proxyDead ? 'play-proxy-dead' : 'play-needs-rebuild';
      this.needsRebuildOnPlay = false;
      void this.recoverPlaybackAt(this.getBestResumePosMs(), why, true, true);
      return true;
    }
    if (st === 'playing') {
      this.claimAudioFocus();
      try {
        av.setVolume(this.currentVolume);
      } catch (_ve) {
      }
      if (!this.isBufferingNow) {
        this.callbacks.onBuffering(false);
        if (!this.liveStreamMode && this.lastProgressAdvanceTs > 0 &&
          (Date.now() - this.lastProgressAdvanceTs) >= 3000 && this.hasRecoverableSource()) {
          let nativeStuck: boolean = true;
          try {
            const curNative: number = av.currentTime;
            if (Number.isFinite(curNative) && curNative > this.lastKnownPosMs + 150) {
              nativeStuck = false;
              this.lastKnownPosMs = Math.floor(curNative);
              this.lastProgressAdvanceTs = Date.now();
            }
          } catch (_ce) {
          }
          if (nativeStuck) {
            void this.recoverPlaybackAt(this.getBestResumePosMs(), 'play-while-frozen', true, true);
            return true;
          }
        }
      } else if (this.bufferingStartTs > 0 && (Date.now() - this.bufferingStartTs) >= 3500 && this.hasRecoverableSource()) {
        void this.recoverPlaybackAt(this.getBestResumePosMs(), 'play-while-stalled', true, true);
        return true;
      }
      this.callbacks.onStateChange('playing');
      this.armResumeVerifyWatchdog(this.loadGen, this.attemptGen, this.getBestResumePosMs());
      return true;
    }
    if (st === 'paused' || st === 'prepared' || st === 'completed') {
      // 直播暂停超过 8s 或遇到 completed 时，旧连接/HLS 窗口多已失效，直接拉最新直播流追帧续播
      if (this.liveStreamMode && this.hasRecoverableSource() &&
        (st === 'completed' || (st === 'paused' && this.livePausedAtTs > 0 && (Date.now() - this.livePausedAtTs) >= 8000))) {
        this.livePausedAtTs = 0;
        void this.recoverPlaybackAt(0, 'live-resume-refresh', true, true);
        return true;
      }
      // 点播若在暂停期间底层意外滑入 completed 且暂停前远未播完，禁止从 0 重播或触发下一集，直接在暂停断点原位重建续播
      if (!this.liveStreamMode && st === 'completed' && this.hasRecoverableSource()) {
        const totalDurResume: number = this.resolveTotalDurationMs(av);
        const endTolResume: number = Math.min(8000, Math.max(4000, Math.floor(totalDurResume * 0.02)));
        const targetResume: number = pausedSnapPos >= 0 ? pausedSnapPos : this.lastKnownPosMs;
        if (totalDurResume > 6000 && targetResume >= 0 && targetResume < totalDurResume - endTolResume) {
          DiagLog.record('PLAYER', 'play() from paused-completed pos=' + String(targetResume) + '/' + String(totalDurResume) + ' -> recover');
          void this.recoverPlaybackAt(targetResume, 'play-after-paused-eof', true, true);
          return true;
        }
      }
      this.autoPlayNextPrepare = true;
      this.claimAudioFocus();
      try {
        if (!this.liveStreamMode && this.currentSpeed !== 1.0 && st !== 'completed') {
          this.applyNativeSpeed(av, this.currentSpeed, false);
        }
        av.setVolume(this.currentVolume);
      } catch (_ve) {
      }
      const basePosBeforePlay: number = st === 'completed' ? 0 : this.getBestResumePosMs();
      if (st === 'prepared' && !this.firstFrameEmitted &&
        this.sourceGen === this.loadGen && this.activeAttemptGen === this.attemptGen) {
        this.armPostPrepareWatchdog(this.loadGen, this.attemptGen);
      }
      this.armResumeVerifyWatchdog(this.loadGen, this.attemptGen, basePosBeforePlay);
      void av.play().catch((err: BusinessError) => {
        if (this.disposed || this.player !== av) {
          return;
        }
        const afterSt: string = this.getNativeState(av);
        DiagLog.record('PLAYER', 'resume play failed state=' + st + '->' + afterSt + ' err=' + String(err.code) + ' ' + err.message);
        if (this.hasRecoverableSource()) {
          void this.recoverPlaybackAt(
            this.liveStreamMode ? 0 : this.getBestResumePosMs(),
            this.liveStreamMode ? 'live-resume-err' : ('play-resume-err-' + afterSt),
            true,
            true
          );
          return;
        }
        if (afterSt === 'stopped') {
          const resumePos: number = this.getBestResumePosMs();
          if (!this.liveStreamMode && resumePos > 500) {
            this.pendingSeekMs = Math.max(this.pendingSeekMs, resumePos);
          }
          this.autoPlayNextPrepare = true;
          void av.prepare().catch(() => {
            if (!this.disposed && this.player === av) {
              this.hadFatalError = true;
              this.callbacks.onError('恢复播放失败，点击重试');
            }
          });
        } else if (afterSt === 'error' || afterSt === 'idle' || afterSt === 'released') {
          this.hadFatalError = true;
          this.callbacks.onError('恢复播放失败，点击重试');
        }
      });
      return true;
    }
    if (st === 'stopped') {
      if (this.liveStreamMode && this.hasRecoverableSource()) {
        void this.recoverPlaybackAt(0, 'live-resume-stopped', true, true);
        return true;
      }
      const resumePos: number = this.getBestResumePosMs();
      if (this.hasRecoverableSource() &&
        (this.currentDashMode === 'proxy' || (!this.pureAudioStream && !this.audioOnlyActive && this.boundNativeSurfaceId === ''))) {
        void this.recoverPlaybackAt(resumePos, 'play-from-stopped', true, true);
        return true;
      }
      if (!this.liveStreamMode && resumePos > 500) {
        this.pendingSeekMs = Math.max(this.pendingSeekMs, resumePos);
      }
      this.autoPlayNextPrepare = true;
      this.claimAudioFocus();
      if (!this.pureAudioStream && this.surfaceId !== '' && this.surfaceId !== this.boundNativeSurfaceId) {
        try {
          av.surfaceId = this.surfaceId;
          this.boundNativeSurfaceId = this.surfaceId;
        } catch (_sbe) {
        }
      }
      this.armResumeVerifyWatchdog(this.loadGen, this.attemptGen, resumePos);
      void av.prepare().catch((err: BusinessError) => {
        if (this.disposed || this.player !== av) {
          return;
        }
        DiagLog.record('PLAYER', 'prepare from stopped failed err=' + String(err.code) + ' ' + err.message);
        if (this.hasRecoverableSource()) {
          void this.recoverPlaybackAt(resumePos, 'prepare-stopped-err', true, true);
          return;
        }
        this.hadFatalError = true;
        this.callbacks.onError('恢复播放失败，点击重试');
      });
      return true;
    }
    if (st === 'initialized') {
      this.autoPlayNextPrepare = true;
      this.claimAudioFocus();
      if (this.prepareStarted && this.prepareStartedTs > 0 && (Date.now() - this.prepareStartedTs) >= 2500 &&
        this.hasRecoverableSource()) {
        DiagLog.record('PLAYER', 'play() detected stalled prepare >2.5s -> recover');
        void this.recoverPlaybackAt(this.liveStreamMode ? 0 : this.getBestResumePosMs(), 'play-stuck-initialized', true, true);
        return true;
      }
      if (!this.prepareStarted &&
        this.sourceGen > 0 &&
        this.sourceGen === this.loadGen &&
        this.activeAttemptGen > 0 &&
        this.activeAttemptGen === this.attemptGen) {
        this.triggerPrepareIfReady(av, this.sourceGen, this.activeAttemptGen);
      }
      return true;
    }
    if ((st === 'error' || st === 'idle' || st === 'released') && this.loadGen > 0 && this.hasRecoverableSource()) {
      void this.recoverPlaybackAt(this.getBestResumePosMs(), 'play-bad-state', true, true);
      return true;
    }
    return false;
  }

  seekTo(ms: number): void {
    if (this.disposed || this.liveStreamMode) {
      return;
    }
    const clamped: number = Math.max(0, Math.floor(ms));
    this.lastKnownPosMs = clamped;
    this.lastPosWallTs = Date.now();
    if (this.recoveringMidPlayback) {
      // 正在原位重建恢复中：刷新目标跳转位置，待 prepared 阶段直接定位到最新拖拽点
      this.pendingSeekMs = clamped;
      return;
    }
    if (this.player === null) {
      if (this.hasRecoverableSource()) {
        void this.recoverPlaybackAt(clamped, 'user-seek-no-player', true, true);
      }
      return;
    }
    const av: media.AVPlayer = this.player;
    const st: string = this.getNativeState(av);
    const proxyDead: boolean = this.currentDashMode === 'proxy' &&
      this.activeDashSid > 0 &&
      !LocalMpdServer.shared().isSessionAlive(this.activeDashSid);
    const stuckBuffering: boolean = this.isBufferingNow &&
      this.bufferingStartTs > 0 &&
      (Date.now() - this.bufferingStartTs) >= 3500;

    // 若播放器已陷入持续卡加载 (>=3.5s)、代理通道已失活或底层进入异常态，拖拽进度条直接触发原位重建脱困
    if (this.hasRecoverableSource() &&
      (st === 'error' || st === 'idle' || st === 'released' || st === 'stopped' || proxyDead || stuckBuffering)) {
      void this.recoverPlaybackAt(
        clamped,
        stuckBuffering ? 'user-seek-while-stalled' : 'user-seek-bad-state',
        st !== 'paused',
        true
      );
      return;
    }
    if (st === 'initialized') {
      this.pendingSeekMs = clamped;
      return;
    }
    if (st === 'prepared' || st === 'playing' || st === 'paused' || st === 'completed') {
      // 防连续双击/拖条叠发 seek 造成 HiStreamer 状态机锁死：上一跳未满 2.5s 时合并保留最新目标位
      if (this.seekPending && (Date.now() - this.seekStartTs) < 2500) {
        this.pendingNextSeekMs = clamped;
        return;
      }
      this.seekPending = true;
      this.seekTargetMs = clamped;
      this.pendingNextSeekMs = -1;
      this.seekStartTs = Date.now();
      this.bufferingProgressBaseMs = clamped;
      try {
        // 使用关键帧同步跳转（SEEK_PREV_SYNC），免去 SEEK_CLOSEST 在长 GOP 视频上解码数百帧导致的 1-4 秒拖进度卡顿
        av.seek(clamped, media.SeekMode.SEEK_PREV_SYNC);
      } catch (_se) {
        this.seekPending = false;
        if (this.hasRecoverableSource()) {
          void this.recoverPlaybackAt(clamped, 'seek-throw', st !== 'paused', true);
        }
        return;
      }
      this.armSeekWatchdog(this.loadGen, this.attemptGen, clamped, st !== 'paused');
    }
  }

  setSpeed(speed: number): void {
    if (this.liveStreamMode) {
      this.currentSpeed = 1.0;
      if (this.activeDashSid > 0) {
        LocalMpdServer.shared().setSessionPlaybackSpeed(this.activeDashSid, 1.0);
      }
      return;
    }
    const cleanSpeed: number = Number.isFinite(speed) && speed > 0 ? speed : 1.0;
    this.currentSpeed = cleanSpeed;
    if (this.activeDashSid > 0) {
      LocalMpdServer.shared().setSessionPlaybackSpeed(this.activeDashSid, cleanSpeed);
    }
    if (this.player !== null) {
      const st: string = this.getNativeState(this.player);
      if (st === 'prepared' || st === 'playing' || st === 'paused') {
        this.applyNativeSpeed(this.player, cleanSpeed, true);
      }
    }
  }

  setVolume(vol: number): void {
    const clamped: number = Math.max(0.0, Math.min(1.0, vol));
    this.currentVolume = clamped;
    if (this.player !== null && (this.currentState === 'prepared' || this.currentState === 'playing' ||
      this.currentState === 'paused' || this.currentState === 'completed')) {
      this.player.setVolume(clamped);
    }
  }

  setLooping(loop: boolean): void {
    if (this.liveStreamMode) {
      this.loopSingle = false;
      return;
    }
    this.loopSingle = loop;
    if (this.player !== null && (this.currentState === 'prepared' || this.currentState === 'playing' ||
      this.currentState === 'paused' || this.currentState === 'completed')) {
      this.player.loop = loop;
    }
  }

  getVideoWidth(): number {
    return this.videoWidth;
  }

  getVideoHeight(): number {
    return this.videoHeight;
  }

  getVolume(): number {
    return this.currentVolume;
  }

  /** 启动或关闭后台音频播放保活长时任务（委托至 UIAbility 全局状态机） */
  async enableBackgroundAudio(enable: boolean): Promise<void> {
    if (enable) {
      if (this.canPlayInBackground() || this.remoteCastActive) {
        await AvPlayerController.acquireBackgroundTask(true);
      }
    } else {
      AvPlayerController.releaseBackgroundTask(true);
    }
  }

  getAvSession(): avSession.AVSession | null {
    return this.avSessionEnabled && !this.disposed ? AvPlayerController.sharedSession : null;
  }

  getAvSessionType(): avSession.AVSessionType {
    return AvPlayerController.sharedSessionType;
  }

  /** 同步局域网 DLNA / NVA 投屏保活状态，避免息屏/切后台冻结本机投屏代理 */
  setRemoteCastActive(active: boolean): void {
    if (this.disposed) {
      return;
    }
    this.remoteCastActive = active;
    if (active) {
      void AvPlayerController.acquireBackgroundTask(true);
    } else if (!this.canPlayInBackground()) {
      void this.syncAvSessionBackgroundMode();
    }
  }

  async ensureSessionReady(requireVideoForCast: boolean = false): Promise<avSession.AVSession | null> {
    await this.ensureAvSession(requireVideoForCast);
    return this.getAvSession();
  }

  /** 由宿主在响应外部快进/快退/跳转后即时同步系统播控中心进度条 */
  syncExternalSeekPosition(targetMs: number): void {
    if (this.disposed || !this.avSessionEnabled || this.liveStreamMode) {
      return;
    }
    const maxMs: number = this.currentDurationMs > 0 ? this.currentDurationMs : Math.max(0, Math.floor(targetMs));
    const clamped: number = Math.max(0, Math.min(maxMs, Math.floor(targetMs)));
    const isPlayingNow: boolean = this.player !== null
      ? this.getNativeState(this.player) === 'playing'
      : this.currentState === 'playing';
    void this.syncAvSessionState(isPlayingNow, clamped);
  }

  private static resolveSessionCommandOwner(): AvPlayerController | null {
    if (AvPlayerController.activeOwner !== null && !AvPlayerController.activeOwner.disposed &&
      AvPlayerController.activeOwner.avSessionEnabled && !AvPlayerController.activeOwner.remoteCastActive) {
      return AvPlayerController.activeOwner;
    }
    if (AvPlayerController.sharedSessionOwner !== null && !AvPlayerController.sharedSessionOwner.disposed &&
      AvPlayerController.sharedSessionOwner.avSessionEnabled && !AvPlayerController.sharedSessionOwner.remoteCastActive) {
      return AvPlayerController.sharedSessionOwner;
    }
    return null;
  }

  private static resolveSkipIntervalEnum(): avSession.SkipIntervals {
    const sec: number = PrefsStore.settings().doubleTapSeekSec;
    if (sec >= 30) {
      return avSession.SkipIntervals.SECONDS_30;
    }
    if (sec >= 15) {
      return avSession.SkipIntervals.SECONDS_15;
    }
    return avSession.SkipIntervals.SECONDS_10;
  }

  private static resolveSkipIntervalMs(rawTime?: number): number {
    if (rawTime !== undefined && Number.isFinite(rawTime) && rawTime > 0) {
      // AVControlCommandType 传入 SkipIntervals（秒：10/15/30），部分控制器或投播接口传入毫秒（>=1000）
      return rawTime < 1000 ? Math.floor(rawTime * 1000) : Math.floor(rawTime);
    }
    return AvPlayerController.resolveSkipIntervalEnum() * 1000;
  }

  private computeAvSessionCmdMask(): number {
    if (this.liveStreamMode) {
      return 0;
    }
    let mask: number = 1 | 2 | 4; // seek + fastForward + rewind
    if (this.callbacks.onPlayPrevious !== undefined) {
      mask |= 8;
    }
    if (this.callbacks.onPlayNext !== undefined) {
      mask |= 16;
    }
    return mask;
  }

  private handleSessionAbsoluteSeek(timeMs: number): void {
    if (this.disposed || this.liveStreamMode || !Number.isFinite(timeMs)) {
      return;
    }
    const maxMs: number = this.currentDurationMs > 0 ? this.currentDurationMs : Math.max(0, Math.floor(timeMs));
    const clamped: number = Math.max(0, Math.min(maxMs, Math.floor(timeMs)));
    DiagLog.record('AVS', 'cmd seek targetMs=' + String(clamped));
    this.seekTo(clamped);
    if (this.callbacks.onExternalSeek !== undefined) {
      this.callbacks.onExternalSeek(clamped);
    }
    this.syncExternalSeekPosition(clamped);
  }

  private handleSessionRelativeSeek(deltaMs: number): void {
    if (this.disposed || this.liveStreamMode || !Number.isFinite(deltaMs) || deltaMs === 0) {
      return;
    }
    DiagLog.record('AVS', 'cmd ' + (deltaMs > 0 ? 'fastForward' : 'rewind') + ' deltaMs=' + String(deltaMs));
    if (deltaMs > 0 && this.callbacks.onFastForward !== undefined) {
      this.callbacks.onFastForward(deltaMs);
      return;
    }
    if (deltaMs < 0 && this.callbacks.onRewind !== undefined) {
      this.callbacks.onRewind(Math.abs(deltaMs));
      return;
    }
    const baseMs: number = this.getBestResumePosMs();
    const rawTarget: number = baseMs + deltaMs;
    const maxMs: number = this.currentDurationMs > 0 ? this.currentDurationMs : Math.max(0, rawTarget);
    const targetMs: number = Math.max(0, Math.min(maxMs, rawTarget));
    this.seekTo(targetMs);
    if (this.callbacks.onExternalSeek !== undefined) {
      this.callbacks.onExternalSeek(targetMs);
    }
    this.syncExternalSeekPosition(targetMs);
  }

  private handleSessionPlayPrevious(): void {
    if (this.disposed || this.liveStreamMode) {
      return;
    }
    DiagLog.record('AVS', 'cmd playPrevious');
    if (this.callbacks.onPlayPrevious !== undefined) {
      this.callbacks.onPlayPrevious();
    }
  }

  private handleSessionPlayNext(): void {
    if (this.disposed || this.liveStreamMode) {
      return;
    }
    DiagLog.record('AVS', 'cmd playNext');
    if (this.callbacks.onPlayNext !== undefined) {
      this.callbacks.onPlayNext();
    }
  }

  private async applyAvSessionCommandSupport(s: avSession.AVSession): Promise<void> {
    const mask: number = this.computeAvSessionCmdMask();
    const prev: number = AvPlayerController.sharedSessionCmdMask;
    if (prev === mask) {
      return;
    }
    const wantSeek: boolean = (mask & 1) !== 0;
    const wantFf: boolean = (mask & 2) !== 0;
    const wantRw: boolean = (mask & 4) !== 0;
    const wantPrev: boolean = (mask & 8) !== 0;
    const wantNext: boolean = (mask & 16) !== 0;
    const hadSeek: boolean = prev >= 0 && (prev & 1) !== 0;
    const hadFf: boolean = prev >= 0 && (prev & 2) !== 0;
    const hadRw: boolean = prev >= 0 && (prev & 4) !== 0;
    const hadPrev: boolean = prev >= 0 && (prev & 8) !== 0;
    const hadNext: boolean = prev >= 0 && (prev & 16) !== 0;

    try {
      if (wantSeek && !hadSeek) {
        s.on('seek', (timeMs: number) => {
          const owner: AvPlayerController | null = AvPlayerController.resolveSessionCommandOwner();
          if (owner !== null) {
            owner.handleSessionAbsoluteSeek(timeMs);
          }
        });
      } else if (!wantSeek && (hadSeek || prev < 0)) {
        try {
          s.off('seek');
        } catch (_os) {
        }
      }

      if (wantFf && !hadFf) {
        s.on('fastForward', (time?: number) => {
          const owner: AvPlayerController | null = AvPlayerController.resolveSessionCommandOwner();
          if (owner !== null) {
            owner.handleSessionRelativeSeek(AvPlayerController.resolveSkipIntervalMs(time));
          }
        });
      } else if (!wantFf && (hadFf || prev < 0)) {
        try {
          s.off('fastForward');
        } catch (_of) {
        }
      }

      if (wantRw && !hadRw) {
        s.on('rewind', (time?: number) => {
          const owner: AvPlayerController | null = AvPlayerController.resolveSessionCommandOwner();
          if (owner !== null) {
            owner.handleSessionRelativeSeek(-AvPlayerController.resolveSkipIntervalMs(time));
          }
        });
      } else if (!wantRw && (hadRw || prev < 0)) {
        try {
          s.off('rewind');
        } catch (_or) {
        }
      }

      if (wantPrev && !hadPrev) {
        s.on('playPrevious', () => {
          const owner: AvPlayerController | null = AvPlayerController.resolveSessionCommandOwner();
          if (owner !== null) {
            owner.handleSessionPlayPrevious();
          }
        });
      } else if (!wantPrev && (hadPrev || prev < 0)) {
        try {
          s.off('playPrevious');
        } catch (_op) {
        }
      }

      if (wantNext && !hadNext) {
        s.on('playNext', () => {
          const owner: AvPlayerController | null = AvPlayerController.resolveSessionCommandOwner();
          if (owner !== null) {
            owner.handleSessionPlayNext();
          }
        });
      } else if (!wantNext && (hadNext || prev < 0)) {
        try {
          s.off('playNext');
        } catch (_on) {
        }
      }

      // 显式声明播控中心五元组/三元组按钮类型，确保通知中心与实况窗（含降级 audio 会话）完整点亮上下集与快进快退
      const controlTypes: Array<avSession.AVMediaCenterControlType> = [];
      if (wantPrev) {
        controlTypes.push('playPrevious');
      }
      if (wantNext) {
        controlTypes.push('playNext');
      }
      if (wantRw) {
        controlTypes.push('rewind');
      }
      if (wantFf) {
        controlTypes.push('fastForward');
      }
      try {
        await s.setMediaCenterControlType(controlTypes);
      } catch (_mcErr) {
      }
      AvPlayerController.sharedSessionCmdMask = mask;
      DiagLog.record('AVS', 'cmdMask=' + String(mask) + ' types=' + controlTypes.join(','));
    } catch (ce) {
      AvPlayerController.sharedSessionCmdMask = -1;
      DiagLog.record('AVS', 'applyCmdSupport err=' + String(ce));
    }
  }

  private syncAvSessionCommands(): Promise<void> {
    if (this.disposed || !this.avSessionEnabled) {
      return Promise.resolve();
    }
    return AvPlayerController.enqueueSessionOp(async () => {
      const s: avSession.AVSession | null = AvPlayerController.sharedSession;
      if (this.disposed || !this.avSessionEnabled || s === null) {
        return;
      }
      if (AvPlayerController.activeOwner !== null && AvPlayerController.activeOwner !== this) {
        return;
      }
      await this.applyAvSessionCommandSupport(s);
    });
  }

  private static bindSharedSessionListeners(s: avSession.AVSession): void {
    if (AvPlayerController.sharedSessionListenersBound) {
      return;
    }
    AvPlayerController.sharedSessionListenersBound = true;
    try {
      s.on('play', () => {
        const owner: AvPlayerController | null = AvPlayerController.resolveSessionCommandOwner();
        if (owner !== null) {
          void owner.handleSessionPlayCommand();
        }
      });
      s.on('pause', () => {
        DiagLog.record('AVS', 'cmd pause');
        const owner: AvPlayerController | null = AvPlayerController.resolveSessionCommandOwner();
        if (owner !== null) {
          owner.pause();
        }
      });
      s.on('stop', () => {
        DiagLog.record('AVS', 'cmd stop');
        const owner: AvPlayerController | null = AvPlayerController.resolveSessionCommandOwner();
        if (owner !== null) {
          owner.pause();
        }
      });
      s.on('outputDeviceChange', (state: avSession.ConnectionState, device: avSession.OutputDeviceInfo) => {
        const target: AvPlayerController | null = (AvPlayerController.activeOwner !== null && !AvPlayerController.activeOwner.disposed)
          ? AvPlayerController.activeOwner
          : ((AvPlayerController.sharedSessionOwner !== null && !AvPlayerController.sharedSessionOwner.disposed)
            ? AvPlayerController.sharedSessionOwner
            : null);
        if (target === null) {
          return;
        }
        const devs = device.devices;
        const hasDev: boolean = devs !== undefined && devs.length > 0;
        const isRemote: boolean = hasDev && devs[0].castCategory === avSession.AVCastCategory.CATEGORY_REMOTE;
        const isLocal: boolean = hasDev && devs[0].castCategory === avSession.AVCastCategory.CATEGORY_LOCAL;
        if (state === avSession.ConnectionState.STATE_CONNECTED && isRemote) {
          target.remoteCastActive = true;
          void AvPlayerController.acquireBackgroundTask(true);
        } else if (state === avSession.ConnectionState.STATE_DISCONNECTED || isLocal) {
          target.remoteCastActive = false;
        }
        if (target.callbacks.onCastDeviceChange !== undefined) {
          target.callbacks.onCastDeviceChange(state, device);
        }
      });
    } catch (le) {
      DiagLog.record('AVS', 'bindListeners err=' + String(le));
    }
  }

  private static async createOrAdoptSharedSession(
    ctx: common.UIAbilityContext,
    desiredType: avSession.AVSessionType
  ): Promise<avSession.AVSession | null> {
    let created: avSession.AVSession | null = null;
    try {
      created = await avSession.createAVSession(ctx, 'BalaBalaPlayer', desiredType);
    } catch (createErr) {
      const cbe: BusinessError = createErr as BusinessError;
      DiagLog.record('AVS', 'createAVSession(' + desiredType + ') err=' + String(cbe.code ?? '') + ' ' + String(cbe.message ?? createErr));
      try {
        const existing: avSession.AVSession = await avSession.getAVSession(ctx);
        if (desiredType === 'video') {
          created = existing;
        } else {
          try {
            await existing.deactivate();
          } catch (_de) {
          }
          try {
            await existing.destroy();
          } catch (_ds) {
          }
          await new Promise<void>((resolve: () => void) => {
            setTimeout(resolve, 80);
          });
          created = await avSession.createAVSession(ctx, 'BalaBalaPlayer', desiredType);
        }
      } catch (retryErr) {
        DiagLog.record('AVS', 'createAVSession(' + desiredType + ') retry fail=' + String(retryErr));
        return null;
      }
    }
    if (created === null) {
      return null;
    }
    AvPlayerController.sharedSession = created;
    AvPlayerController.sharedSessionType = desiredType;
    AvPlayerController.sharedSessionActivated = false;
    AvPlayerController.sharedSessionListenersBound = false;
    AvPlayerController.sharedSessionBgMode = -1;
    AvPlayerController.sharedSessionCmdMask = -1;
    AvPlayerController.sharedSessionCastExtrasSet = false;
    const launchAgent: WantAgent | null = await AvPlayerController.getOrCreateWantAgent();
    if (launchAgent !== null) {
      try {
        await created.setLaunchAbility(launchAgent);
      } catch (_le) {
      }
    }
    try {
      await created.setExtras({ 'requireAbilityList': ['url-cast'] });
    } catch (_ex) {
    }
    AvPlayerController.bindSharedSessionListeners(created);
    return created;
  }

  private async applyAvSessionBackgroundMode(s: avSession.AVSession): Promise<boolean> {
    const wantBg: boolean = this.canPlayInBackground() || this.remoteCastActive;
    const targetCode: number = wantBg ? 1 : 0;
    if (AvPlayerController.sharedSessionActivated && AvPlayerController.sharedSessionBgMode === targetCode) {
      return true;
    }
    try {
      const mode: avSession.BackgroundPlayMode = wantBg
        ? avSession.BackgroundPlayMode.ENABLE_BACKGROUND_PLAY
        : avSession.BackgroundPlayMode.DISABLE_BACKGROUND_PLAY;
      await s.setBackgroundPlayMode(mode);
      AvPlayerController.sharedSessionBgMode = targetCode;
      DiagLog.record('AVS', 'bgMode=' + (wantBg ? 'ENABLE' : 'DISABLE') + ' type=' + AvPlayerController.sharedSessionType);
      return true;
    } catch (bmErr) {
      AvPlayerController.sharedSessionBgMode = -1;
      DiagLog.record('AVS', 'setBackgroundPlayMode err=' + String(bmErr));
      return false;
    }
  }

  private syncAvSessionBackgroundMode(): Promise<void> {
    if (this.disposed || !this.avSessionEnabled) {
      return Promise.resolve();
    }
    return AvPlayerController.enqueueSessionOp(async () => {
      if (this.disposed || !this.avSessionEnabled || AvPlayerController.sharedSession === null) {
        return;
      }
      if (AvPlayerController.activeOwner !== null && AvPlayerController.activeOwner !== this) {
        return;
      }
      const modeOk: boolean = await this.applyAvSessionBackgroundMode(AvPlayerController.sharedSession);
      if (!modeOk && !this.remoteCastActive && this.canPlayInBackground() &&
        AvPlayerController.sharedSessionType === 'video') {
        await this.fallbackSessionToAudioMode();
      }
    });
  }

  /** 后台期间若 video 会话仍遭系统强制暂停，切换至系统原生默认保活的 audio 会话再恢复播放 */
  private switchSessionToAudioForBackground(): Promise<void> {
    if (this.disposed || !this.avSessionEnabled) {
      return Promise.resolve();
    }
    return AvPlayerController.enqueueSessionOp(async () => {
      if (this.disposed || !this.avSessionEnabled) {
        return;
      }
      if (AvPlayerController.activeOwner !== null && AvPlayerController.activeOwner !== this) {
        return;
      }
      if (!this.remoteCastActive && this.canPlayInBackground() &&
        AvPlayerController.sharedSessionType === 'video') {
        await this.fallbackSessionToAudioMode();
      }
    });
  }

  /** 若 video 类型会话不支持或设置 ENABLE_BACKGROUND_PLAY 失败，自动降级重建默认支持后台播放的 audio 会话 */
  private async fallbackSessionToAudioMode(markUnsupported: boolean = true): Promise<void> {
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null || this.disposed || !this.avSessionEnabled || this.remoteCastActive) {
      return;
    }
    if (markUnsupported) {
      AvPlayerController.bgPlayModeUnsupported = true;
    }
    this.sessionRebuildingUntil = Date.now() + 1800;
    DiagLog.record('AVS', 'fallback video -> audio session for background play');
    const oldSess: avSession.AVSession | null = AvPlayerController.sharedSession;
    AvPlayerController.sharedSession = null;
    AvPlayerController.sharedSessionActivated = false;
    AvPlayerController.sharedSessionListenersBound = false;
    AvPlayerController.sharedSessionBgMode = -1;
    AvPlayerController.sharedSessionCmdMask = -1;
    if (oldSess !== null) {
      try {
        await oldSess.deactivate();
      } catch (_de) {
      }
      try {
        await oldSess.destroy();
      } catch (_ds) {
      }
      await new Promise<void>((resolve: () => void) => {
        setTimeout(resolve, 80);
      });
    }
    const audioSess: avSession.AVSession | null = await AvPlayerController.createOrAdoptSharedSession(ctx, 'audio');
    if (audioSess !== null) {
      AvPlayerController.sharedSessionOwner = this;
      this.metadataDirty = true;
      await this.applyAvSessionCommandSupport(audioSess);
      await this.writeAvSessionMetadata(audioSess);
      await this.applyAvSessionBackgroundMode(audioSess);
      try {
        await audioSess.activate();
        AvPlayerController.sharedSessionActivated = true;
      } catch (_ae) {
      }
      try {
        await audioSess.setExtras({ 'requireAbilityList': ['url-cast'] });
        AvPlayerController.sharedSessionCastExtrasSet = true;
      } catch (_ex) {
      }
      const isPlayingNow: boolean = this.player !== null
        ? this.getNativeState(this.player) === 'playing'
        : this.currentState === 'playing';
      await this.writeAvSessionPlaybackState(
        audioSess,
        isPlayingNow,
        this.getBestResumePosMs(),
        this.currentSpeed
      );
    }
  }

  private async handleSessionPlayCommand(): Promise<void> {
    if (this.disposed) {
      return;
    }
    const nowCmdTs: number = Date.now();
    const pausedDurMs: number = this.userPausedAtTs > 0 ? Math.max(0, nowCmdTs - this.userPausedAtTs) : 0;
    const anchorPos: number = this.pausedPosSnapshotMs >= 0 ? this.pausedPosSnapshotMs : this.getBestResumePosMs();
    DiagLog.record('AVS', 'cmd play bg=' + (AvPlayerController.appInBackground ? '1' : '0') +
      ' pauseMs=' + String(pausedDurMs) + ' pos=' + String(anchorPos));
    this.userPausedIntent = false;
    this.bgAutoRecoverCount = 0;
    this.lastPosWallTs = nowCmdTs;
    if (!this.liveStreamMode) {
      this.resumeAnchorPosMs = Math.max(0, anchorPos);
      this.resumeStartedTs = nowCmdTs;
      this.resumeGuardUntilTs = nowCmdTs + 8000;
    }
    // 锁屏/播控中心继续播放或焦点恢复时，先同步后台播放模式并确保长时任务与本机代理健康就绪，再调用 AVPlayer.play()
    if (AvPlayerController.appInBackground || this.canPlayInBackground()) {
      await this.ensureAvSession();
      await AvPlayerController.acquireBackgroundTask(true);
    }
    if (this.disposed) {
      return;
    }
    if (this.currentDashMode === 'proxy') {
      await LocalMpdServer.shared().checkHealthNow();
      if (this.disposed) {
        return;
      }
      const proxyDeadNow: boolean = this.activeDashSid > 0 && !LocalMpdServer.shared().isSessionAlive(this.activeDashSid);
      if (proxyDeadNow || (AvPlayerController.appInBackground && pausedDurMs >= 15000)) {
        LocalMpdServer.shared().recycleMediaSession();
        if (proxyDeadNow) {
          this.needsRebuildOnPlay = true;
        }
      }
    }
    if (!this.disposed) {
      this.lastPosWallTs = Date.now();
      if (!this.liveStreamMode) {
        this.resumeStartedTs = this.lastPosWallTs;
        this.resumeGuardUntilTs = this.lastPosWallTs + 8000;
      }
      this.play();
    }
  }

  private async writeAvSessionMetadata(s: avSession.AVSession): Promise<void> {
    const castFilter: avSession.ProtocolType =
      (avSession.ProtocolType.TYPE_CAST_PLUS_STREAM | avSession.ProtocolType.TYPE_DLNA) as avSession.ProtocolType;
    const meta: avSession.AVMetadata = {
      assetId: this.metadataAssetId !== '' ? this.metadataAssetId : 'balabala_0',
      title: this.currentTitle !== '' ? this.currentTitle : 'BalaBala',
      artist: this.currentAuthor,
      duration: this.liveStreamMode ? -1 : (this.currentDurationMs > 0 ? Math.floor(this.currentDurationMs) : 0),
      filter: castFilter
    };
    if (!this.liveStreamMode) {
      meta.skipIntervals = AvPlayerController.resolveSkipIntervalEnum();
    }
    const cleanCover: string = Format.origImgUrl(this.currentCover);
    if (cleanCover !== '') {
      meta.mediaImage = cleanCover;
    }
    try {
      await s.setAVMetadata(meta);
      this.metadataDirty = false;
    } catch (metaErr) {
      DiagLog.record('AVS', 'setAVMetadata err=' + String(metaErr));
      if (meta.mediaImage !== undefined) {
        const plainMeta: avSession.AVMetadata = {
          assetId: meta.assetId,
          title: meta.title,
          artist: meta.artist,
          duration: meta.duration,
          filter: castFilter
        };
        if (meta.skipIntervals !== undefined) {
          plainMeta.skipIntervals = meta.skipIntervals;
        }
        try {
          await s.setAVMetadata(plainMeta);
          this.metadataDirty = false;
        } catch (metaErr2) {
          DiagLog.record('AVS', 'setAVMetadata plain err=' + String(metaErr2));
        }
      }
    }
  }

  private async writeAvSessionPlaybackState(
    s: avSession.AVSession,
    playing: boolean,
    positionMs: number,
    speed: number
  ): Promise<void> {
    const safePos: number = Number.isFinite(positionMs) && positionMs > 0 ? Math.floor(positionMs) : 0;
    const safeSpeed: number = Number.isFinite(speed) && speed > 0 ? speed : 1.0;
    try {
      await s.setAVPlaybackState({
        state: playing ? avSession.PlaybackState.PLAYBACK_STATE_PLAY : avSession.PlaybackState.PLAYBACK_STATE_PAUSE,
        position: { elapsedTime: safePos, updateTime: Date.now() },
        speed: safeSpeed
      });
    } catch (stErr) {
      DiagLog.record('AVS', 'setAVPlaybackState err=' + String(stErr));
    }
  }

  /** 仅当本实例仍是会话持有者且全局已无活跃播放器时反激活单例会话，绝不销毁复用句柄 */
  private deactivateAvSessionIfOwner(): Promise<void> {
    if (AvPlayerController.sharedSession === null) {
      return Promise.resolve();
    }
    return AvPlayerController.enqueueSessionOp(async () => {
      const s: avSession.AVSession | null = AvPlayerController.sharedSession;
      if (s === null) {
        return;
      }
      if (AvPlayerController.sharedSessionOwner !== this || AvPlayerController.activeOwner !== null ||
        AvPlayerController.hasLiveBackgroundOwner()) {
        return;
      }
      await this.writeAvSessionPlaybackState(s, false, this.getBestResumePosMs(), this.currentSpeed);
      try {
        await s.setBackgroundPlayMode(avSession.BackgroundPlayMode.DISABLE_BACKGROUND_PLAY);
        AvPlayerController.sharedSessionBgMode = 0;
      } catch (_bm) {
        AvPlayerController.sharedSessionBgMode = -1;
      }
      if (AvPlayerController.sharedSessionActivated) {
        try {
          await s.deactivate();
        } catch (_de) {
        }
        AvPlayerController.sharedSessionActivated = false;
      }
      AvPlayerController.sharedSessionOwner = null;
    });
  }

  private async ensureAvSession(requireVideoForCast: boolean = false): Promise<void> {
    if (this.disposed || !this.avSessionEnabled) {
      return;
    }
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      return;
    }
    await AvPlayerController.enqueueSessionOp(async () => {
      if (this.disposed || !this.avSessionEnabled) {
        return;
      }
      if (AvPlayerController.activeOwner !== null && AvPlayerController.activeOwner !== this) {
        return;
      }
      try {
        // 打开系统视频投播面板时，若此前因后台保活降级过 audio 会话，需恢复为 video 会话，避免 AVCastPicker(sessionType='video') 设备列表为空
        if (requireVideoForCast && !this.remoteCastActive &&
          AvPlayerController.sharedSession !== null && AvPlayerController.sharedSessionType !== 'video') {
          const oldSess: avSession.AVSession = AvPlayerController.sharedSession;
          AvPlayerController.sharedSession = null;
          AvPlayerController.sharedSessionActivated = false;
          AvPlayerController.sharedSessionListenersBound = false;
          AvPlayerController.sharedSessionBgMode = -1;
          AvPlayerController.sharedSessionCastExtrasSet = false;
          try {
            await oldSess.deactivate();
          } catch (_de) {
          }
          try {
            await oldSess.destroy();
          } catch (_ds) {
          }
          await new Promise<void>((resolve: () => void) => {
            setTimeout(resolve, 80);
          });
        }
        if (AvPlayerController.sharedSession === null) {
          const wantAudioInit: boolean = !requireVideoForCast && (
            this.pureAudioStream ||
            (AvPlayerController.bgPlayModeUnsupported && (this.canPlayInBackground() || this.remoteCastActive))
          );
          await AvPlayerController.createOrAdoptSharedSession(ctx, wantAudioInit ? 'audio' : 'video');
        } else if (!requireVideoForCast && !this.remoteCastActive && this.pureAudioStream &&
          AvPlayerController.sharedSessionType === 'video') {
          await this.fallbackSessionToAudioMode(false);
        }
        if (this.disposed || !this.avSessionEnabled || AvPlayerController.sharedSession === null) {
          return;
        }
        const ownerSwitched: boolean = AvPlayerController.sharedSessionOwner !== this;
        AvPlayerController.sharedSessionOwner = this;
        let preModeOk: boolean = false;
        if (!AvPlayerController.sharedSessionActivated) {
          // 优先在 activate() 前完成后台模式、控制指令与媒体元数据注册，确保通知中心与实况窗首帧即点亮全部可用按钮
          preModeOk = await this.applyAvSessionBackgroundMode(AvPlayerController.sharedSession);
          await this.applyAvSessionCommandSupport(AvPlayerController.sharedSession);
          if (ownerSwitched || this.metadataDirty) {
            await this.writeAvSessionMetadata(AvPlayerController.sharedSession);
          }
          await AvPlayerController.sharedSession.activate();
          AvPlayerController.sharedSessionActivated = true;
        }
        // 激活后确保声明支持 url-cast，使系统 AVCastPicker 正常发现 Cast+ 与 DLNA 设备
        if (AvPlayerController.sharedSessionActivated && !AvPlayerController.sharedSessionCastExtrasSet) {
          try {
            await AvPlayerController.sharedSession.setExtras({ 'requireAbilityList': ['url-cast'] });
            AvPlayerController.sharedSessionCastExtrasSet = true;
          } catch (exErr) {
            DiagLog.record('AVS', 'setExtras url-cast err=' + String(exErr));
          }
        }
        // 激活前设置失败或会话原已激活时再次显式同步后台模式；仍失败且非远端投播/投播选单态则降级为 audio 会话
        const modeOk: boolean = preModeOk ? true : await this.applyAvSessionBackgroundMode(AvPlayerController.sharedSession);
        if (!modeOk && !requireVideoForCast && !this.remoteCastActive && this.canPlayInBackground() &&
          AvPlayerController.sharedSessionType === 'video') {
          await this.fallbackSessionToAudioMode();
        }
        const activeSess: avSession.AVSession | null = AvPlayerController.sharedSession;
        if (activeSess !== null && this.avSessionEnabled && !this.disposed) {
          await this.applyAvSessionCommandSupport(activeSess);
          if (ownerSwitched || this.metadataDirty) {
            await this.writeAvSessionMetadata(activeSess);
          }
          const isPlayingNow: boolean = this.player !== null
            ? this.getNativeState(this.player) === 'playing'
            : this.currentState === 'playing';
          await this.writeAvSessionPlaybackState(
            activeSess,
            isPlayingNow,
            this.getBestResumePosMs(),
            this.currentSpeed
          );
        }
      } catch (e) {
        DiagLog.record('AVS', 'ensureAvSession err=' + String(e));
      }
    });
  }

  private syncAvSessionState(playing: boolean, positionMs: number): Promise<void> {
    if (this.disposed || !this.avSessionEnabled) {
      return Promise.resolve();
    }
    const speedSnap: number = this.currentSpeed;
    return AvPlayerController.enqueueSessionOp(async () => {
      const s: avSession.AVSession | null = AvPlayerController.sharedSession;
      if (this.disposed || !this.avSessionEnabled || s === null) {
        return;
      }
      if (AvPlayerController.activeOwner !== null && AvPlayerController.activeOwner !== this) {
        return;
      }
      if (playing && !AvPlayerController.sharedSessionActivated) {
        try {
          await s.activate();
          AvPlayerController.sharedSessionActivated = true;
        } catch (_ae) {
        }
      }
      await this.writeAvSessionPlaybackState(s, playing, positionMs, speedSnap);
    });
  }

  private detachPipControllerListeners(ctrl: PiPWindow.PiPController): void {
    AvPlayerController.clearActiveAutoPipRef(ctrl, this);
    try {
      ctrl.setAutoStartEnabled(false);
    } catch (_ae) {
    }
    try {
      ctrl.off('stateChange');
    } catch (_oe) {
    }
    try {
      ctrl.off('controlPanelActionEvent');
    } catch (_ce) {
    }
  }

  private async ensurePipController(
    xController: XComponentController,
    navigationId: string
  ): Promise<PiPWindow.PiPController | null> {
    if (this.disposed) {
      return null;
    }
    try {
      if (!canIUse('SystemCapability.Window.SessionManager') || !PiPWindow.isPiPEnabled()) {
        DiagLog.record('PLAYER', 'PiP disabled by OS (isPiPEnabled=false)');
        return null;
      }
    } catch (_ce) {
      return null;
    }
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      return null;
    }
    if (this.pipCtrl !== null) {
      if (this.pipComponentController === xController && this.pipNavigationId === navigationId) {
        return this.pipCtrl;
      }
      await this.stopPiP();
    }
    if (this.pipInitPromise !== null) {
      const existing: PiPWindow.PiPController | null = await this.pipInitPromise;
      if (!this.disposed && existing !== null && this.pipCtrl === existing && this.pipComponentController === xController) {
        return existing;
      }
      return null;
    }
    const contentW: number = this.videoWidth > 0 ? Math.round(this.videoWidth) : 1920;
    const contentH: number = this.videoHeight > 0 ? Math.round(this.videoHeight) : 1080;
    const createEpoch: number = this.pipEpoch;
    const task: Promise<PiPWindow.PiPController | null> = (async () => {
      try {
        const pipCfg: PiPWindow.PiPConfiguration = {
          context: ctx,
          componentController: xController,
          templateType: PiPWindow.PiPTemplateType.VIDEO_PLAY,
          contentWidth: contentW,
          contentHeight: contentH
        };
        if (navigationId !== '') {
          pipCfg.navigationId = navigationId;
        }
        const ctrl: PiPWindow.PiPController = await PiPWindow.create(pipCfg);
        if (this.disposed || createEpoch !== this.pipEpoch) {
          this.detachPipControllerListeners(ctrl);
          return null;
        }
        ctrl.on('stateChange', (state: PiPWindow.PiPState, reason: string) => {
          const rText: string = reason !== undefined ? String(reason) : '';
          if (state === PiPWindow.PiPState.ABOUT_TO_START || state === PiPWindow.PiPState.STARTED) {
            this.clearPipFallbackPauseTimer();
            this.pipRestoring = false;
            this.pipActive = true;
            DiagLog.record('PLAYER', 'PiP state=' + String(state) + ' reason=' + rText);
            this.syncPipPlaybackStatus(this.getState() === 'playing');
            if (AvPlayerController.sharedSession !== null && this.avSessionEnabled) {
              void this.syncAvSessionBackgroundMode();
            }
            if (this.pipStateListener !== null) {
              try {
                this.pipStateListener(true, rText);
              } catch (_le) {
              }
            }
          } else if (state === PiPWindow.PiPState.ABOUT_TO_RESTORE) {
            this.clearPipFallbackPauseTimer();
            this.pipRestoring = true;
            DiagLog.record('PLAYER', 'PiP restoring reason=' + rText);
            if (this.pipStateListener !== null) {
              try {
                this.pipStateListener(false, rText);
              } catch (_le) {
              }
            }
          } else if (state === PiPWindow.PiPState.STOPPED || state === PiPWindow.PiPState.ERROR) {
            this.clearPipFallbackPauseTimer();
            const wasRestoring: boolean = this.pipRestoring || rText === 'panelActionRestore';
            this.pipRestoring = false;
            this.pipActive = false;
            DiagLog.record('PLAYER', 'PiP ended state=' + String(state) + ' reason=' + rText);
            if (this.userPausedIntent || this.getState() !== 'playing') {
              this.disarmAutoPiPNow(true);
            }
            if (AvPlayerController.appInBackground && !wasRestoring && state === PiPWindow.PiPState.STOPPED) {
              // 用户在后台主动关闭/拖删画中画浮窗时暂停播放（含显式关闭与 pre-6.1 非还原停止）
              const explicitClose: boolean = rText === 'panelActionDelete' || rText === 'dragDelete';
              if (explicitClose || (!PrefsStore.settings().bgPlay && !this.audioOnlyActive && !this.remoteCastActive)) {
                this.pauseForBackgroundDisabled();
              }
            }
            if (AvPlayerController.sharedSession !== null && this.avSessionEnabled) {
              void this.syncAvSessionBackgroundMode();
            }
            if (this.pipStateListener !== null) {
              try {
                this.pipStateListener(false, rText);
              } catch (_le) {
              }
            }
          }
        });
        ctrl.on('controlPanelActionEvent', (event: PiPWindow.PiPActionEventType, status?: number) => {
          if (event === 'playbackStateChanged') {
            if (status === 1) {
              void this.handleSessionPlayCommand();
            } else {
              this.pause();
            }
          } else if (event === 'fastForward') {
            this.handleSessionRelativeSeek(AvPlayerController.resolveSkipIntervalMs());
          } else if (event === 'fastBackward') {
            this.handleSessionRelativeSeek(-AvPlayerController.resolveSkipIntervalMs());
          } else if (event === 'nextVideo') {
            this.handleSessionPlayNext();
          } else if (event === 'previousVideo') {
            this.handleSessionPlayPrevious();
          }
        });
        this.pipCtrl = ctrl;
        this.pipComponentController = xController;
        this.pipNavigationId = navigationId;
        return ctrl;
      } catch (e) {
        const be: BusinessError = e as BusinessError;
        DiagLog.record('PLAYER', 'createPiP failed code=' + String(be.code ?? '') + ' msg=' + String(be.message ?? e));
        return null;
      }
    })();
    this.pipInitPromise = task;
    try {
      return await task;
    } finally {
      if (this.pipInitPromise === task) {
        this.pipInitPromise = null;
      }
    }
  }

  syncPipPlaybackStatus(playing: boolean): void {
    if (this.pipCtrl === null || this.disposed || !this.pipActive) {
      return;
    }
    try {
      this.pipCtrl.updatePiPControlStatus(
        PiPWindow.PiPControlType.VIDEO_PLAY_PAUSE,
        playing ? PiPWindow.PiPControlStatus.PLAY : PiPWindow.PiPControlStatus.PAUSE
      );
    } catch (_e) {
    }
  }

  /** 同步 0ms 解除当前播放器的退后台自动画中画登记，消除 pause()/退栈 异步窗口导致的桌面残留模糊画中画 */
  disarmAutoPiPNow(force: boolean = false): void {
    const wasArmed: boolean = this.pipAutoStartArmed ||
      (this.pipCtrl !== null && AvPlayerController.activeAutoPipCtrl === this.pipCtrl) ||
      AvPlayerController.activeAutoPipOwner === this;
    this.pipAutoStartDesired = false;
    this.pipAutoStartArmed = false;
    this.clearPipFallbackPauseTimer();
    if (this.pipInitPromise !== null) {
      this.pipEpoch += 1;
    }
    if (this.pipCtrl !== null) {
      if (force || wasArmed) {
        try {
          this.pipCtrl.setAutoStartEnabled(false);
        } catch (_e) {
        }
      }
      AvPlayerController.clearActiveAutoPipRef(this.pipCtrl, this);
    } else if (AvPlayerController.activeAutoPipOwner === this) {
      const staleCtrl: PiPWindow.PiPController | null = AvPlayerController.activeAutoPipCtrl;
      AvPlayerController.activeAutoPipCtrl = null;
      AvPlayerController.activeAutoPipOwner = null;
      if (staleCtrl !== null) {
        try {
          staleCtrl.setAutoStartEnabled(false);
        } catch (_se) {
        }
      }
    }
  }

  syncPipContentSize(width: number, height: number): void {
    if (this.pipCtrl === null || this.disposed || width <= 0 || height <= 0) {
      return;
    }
    try {
      this.pipCtrl.updateContentSize(Math.round(width), Math.round(height));
    } catch (_e) {
    }
  }

  /** 按播放状态与设置同步「应用退后台自动启动系统画中画」（setAutoStartEnabled） */
  async setAutoPiPEnabled(
    enabled: boolean,
    xController: XComponentController | null,
    navigationId: string
  ): Promise<boolean> {
    if (!enabled) {
      this.disarmAutoPiPNow(true);
      return true;
    }
    const isPlayingNow: boolean = !this.userPausedIntent && this.getState() === 'playing';
    if (this.disposed || xController === null || this.audioOnlyActive || !isPlayingNow) {
      this.disarmAutoPiPNow();
      return false;
    }
    this.pipAutoStartDesired = true;
    // 幂等去重：HarmonyOS WMSPiP 对同一 controller 重复调用 setAutoStartEnabled(true) 会引发 DetachAutoStartController 脱钩
    if (this.pipAutoStartArmed &&
      this.pipCtrl !== null &&
      this.pipComponentController === xController &&
      this.pipNavigationId === navigationId &&
      AvPlayerController.activeAutoPipCtrl === this.pipCtrl &&
      AvPlayerController.activeAutoPipOwner === this) {
      return true;
    }
    const ctrl: PiPWindow.PiPController | null = await this.ensurePipController(xController, navigationId);
    const stillPlaying: boolean = !this.userPausedIntent && this.getState() === 'playing';
    if (ctrl === null || this.disposed || !this.pipAutoStartDesired || this.audioOnlyActive || this.pipCtrl !== ctrl || !stillPlaying) {
      this.pipAutoStartDesired = false;
      this.pipAutoStartArmed = false;
      if (ctrl !== null) {
        try {
          ctrl.setAutoStartEnabled(false);
        } catch (_e) {
        }
        AvPlayerController.clearActiveAutoPipRef(ctrl, this);
      }
      return false;
    }
    if (this.pipAutoStartArmed &&
      AvPlayerController.activeAutoPipCtrl === ctrl &&
      AvPlayerController.activeAutoPipOwner === this) {
      return true;
    }
    const prevCtrl: PiPWindow.PiPController | null = AvPlayerController.activeAutoPipCtrl;
    const prevOwner: AvPlayerController | null = AvPlayerController.activeAutoPipOwner;
    if (prevCtrl !== null && prevCtrl !== ctrl) {
      AvPlayerController.activeAutoPipCtrl = null;
      AvPlayerController.activeAutoPipOwner = null;
      if (prevOwner !== null && prevOwner !== this) {
        prevOwner.pipAutoStartDesired = false;
        prevOwner.pipAutoStartArmed = false;
        prevOwner.clearPipFallbackPauseTimer();
      }
      try {
        prevCtrl.setAutoStartEnabled(false);
      } catch (_pe) {
      }
    }
    try {
      ctrl.setAutoStartEnabled(true);
      this.pipAutoStartArmed = true;
      AvPlayerController.activeAutoPipCtrl = ctrl;
      AvPlayerController.activeAutoPipOwner = this;
      if (this.pipActive) {
        this.syncPipPlaybackStatus(true);
      }
      return true;
    } catch (e) {
      const be: BusinessError = e as BusinessError;
      DiagLog.record('PLAYER', 'setAutoStartEnabled failed code=' + String(be.code ?? '') + ' msg=' + String(be.message ?? e));
      this.pipAutoStartArmed = false;
      AvPlayerController.clearActiveAutoPipRef(ctrl, this);
      return false;
    }
  }

  /** 站内路由离开播放页时释放未激活的自动画中画预备控制器，避免缓存过期 Navigation 栈顶 */
  async teardownStandbyPiP(): Promise<void> {
    this.pipEpoch += 1;
    this.pipAutoStartDesired = false;
    this.pipAutoStartArmed = false;
    this.clearPipFallbackPauseTimer();
    if (this.pipCtrl !== null && !this.pipActive) {
      const ctrl: PiPWindow.PiPController = this.pipCtrl;
      this.pipCtrl = null;
      this.pipComponentController = null;
      this.pipNavigationId = '';
      this.detachPipControllerListeners(ctrl);
    } else if (this.pipCtrl !== null) {
      AvPlayerController.clearActiveAutoPipRef(this.pipCtrl, this);
      try {
        this.pipCtrl.setAutoStartEnabled(false);
      } catch (_e) {
      }
    } else if (AvPlayerController.activeAutoPipOwner === this) {
      const staleCtrl: PiPWindow.PiPController | null = AvPlayerController.activeAutoPipCtrl;
      AvPlayerController.activeAutoPipCtrl = null;
      AvPlayerController.activeAutoPipOwner = null;
      if (staleCtrl !== null) {
        try {
          staleCtrl.setAutoStartEnabled(false);
        } catch (_se) {
        }
      }
    }
  }

  /** 启动鸿蒙原生画中画小窗（PiPWindow） */
  async startPiP(xController: XComponentController, navigationId: string): Promise<boolean> {
    try {
      const ctrl: PiPWindow.PiPController | null = await this.ensurePipController(xController, navigationId);
      if (ctrl === null) {
        return false;
      }
      await ctrl.startPiP();
      this.pipActive = true;
      this.syncPipPlaybackStatus(this.getState() === 'playing');
      return true;
    } catch (e) {
      const be: BusinessError = e as BusinessError;
      DiagLog.record('PLAYER', 'startPiP failed code=' + String(be.code ?? '') + ' msg=' + String(be.message ?? e));
      this.pipActive = false;
      this.pipAutoStartArmed = false;
      if (this.pipCtrl !== null) {
        const failedCtrl: PiPWindow.PiPController = this.pipCtrl;
        this.pipCtrl = null;
        this.pipComponentController = null;
        this.pipNavigationId = '';
        this.detachPipControllerListeners(failedCtrl);
      }
      return false;
    }
  }

  async stopPiP(): Promise<void> {
    this.pipEpoch += 1;
    this.clearPipFallbackPauseTimer();
    this.pipAutoStartDesired = false;
    this.pipAutoStartArmed = false;
    this.pipRestoring = false;
    const wasActive: boolean = this.pipActive;
    this.pipActive = false;
    if (this.pipCtrl !== null) {
      const ctrl: PiPWindow.PiPController = this.pipCtrl;
      this.pipCtrl = null;
      this.pipComponentController = null;
      this.pipNavigationId = '';
      this.detachPipControllerListeners(ctrl);
      if (wasActive) {
        try {
          await ctrl.stopPiP();
        } catch (_e) {
        }
      }
    }
  }

  async release(): Promise<void> {
    this.remoteCastActive = false;
    this.pipStateListener = null;
    this.clearPipFallbackPauseTimer();
    this.silenceAndPauseNow(true);
    this.fallbackDirectUrl = '';
    this.fallbackDirectResolver = null;
    this.fallbackProxyBundle = null;
    this.fallbackProxyLadder = [];
    this.fallbackProxyAudio = null;
    this.fallbackProxyQuickTrack = null;
    this.liveCandidates = [];
    this.liveCandidateIdx = 0;
    this.liveStallTimestamps = [];
    this.liveAutoRotateCount = 0;
    this.lastLiveRotateTs = 0;
    this.fallbackAltBundle = null;
    this.fallbackAltTrack = null;
    this.fallbackAltAudio = null;
    this.activeSourceBundle = null;
    this.activeSourceAudio = null;
    this.activeSourceDirectUrl = '';
    this.activeSourceFallbackDirectUrl = '';
    this.activeSourceFallbackResolver = null;
    this.activeVideoLadder = [];
    this.activeIsHdr = false;
    this.boundNativeSurfaceId = '';
    this.awaitingInitialSeekPlay = false;
    this.postPlayVerifySeekMs = 0;
    this.clearInitialSeekTimer();
    this.resetSpeedTransitionState();
    this.longPressBoostActive = false;
    const teardownSideTasks: Promise<void> = (async () => {
      await this.stopPiP();
      this.pipCtrl = null;
      AvPlayerController.releaseBackgroundTask(true);
      await this.deactivateAvSessionIfOwner();
    })();
    const recycleTask: Promise<void> = this.enqueueOp(async () => {
      if (this.player !== null) {
        const av: media.AVPlayer = this.player;
        this.player = null;
        this.unbindEvents(av);
        let recycled: boolean = false;
        // 仅在播放器从未出现致命异常且 reset 后确认为干净 idle 状态时才回收进热池，绝不污染下一次进页
        if (!this.hadFatalError && AvPlayerController.pooledPlayer === null) {
          try {
            await av.reset();
            if (this.getNativeState(av) === 'idle') {
              AvPlayerController.pooledPlayer = av;
              recycled = true;
            }
          } catch (_re) {
          }
        }
        if (!recycled) {
          try {
            await av.release();
          } catch (_e) {
          }
          if (AvPlayerController.pooledPlayer === null) {
            AvPlayerController.warmPool();
          }
        }
      }
      this.currentState = 'released';
    });
    await Promise.all([teardownSideTasks, recycleTask]);
  }
}
