import { avSession } from '@kit.AVSessionKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { common, wantAgent, WantAgent } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppCtx } from '../../common/AppCtx';
import { DiagLog } from '../../common/DiagLog';
import { Format } from '../../common/Format';
import { PrefsStore } from '../storage/PrefsStore';

export { decidePauseAction, PauseNativeAction } from './PlayPauseTransition';

// =========================================================================
// Pure, zero-SDK state-machine rules (directly unit-tested in Node)
// =========================================================================

export type ForegroundReturnAction =
  | 'defer_surface'
  | 'rebuild_source'
  | 'mark_rebuild_paused'
  | 'sync_playing_active'
  | 'resume_playing'
  | 'stay_paused'
  | 'recover_stopped'
  | 'prepare_initialized'
  | 'noop';

export interface ForegroundReturnInput {
  needSurface: boolean;
  hasSurface: boolean;
  nativeState: string;
  needRebuild: boolean;
  hasRecoverableSource: boolean;
  userPausedIntent: boolean;
  bgInterruptedByAudioFocus: boolean;
  pausedForBgDisabled: boolean;
  autoResumeOnForeground: boolean;
  wasPlayingBeforeBg: boolean;
  needsForegroundRecover: boolean;
}

export interface ForegroundReturnDecision {
  action: ForegroundReturnAction;
  wantResume: boolean;
}

/**
 * 前台恢复核心状态决策机（守卫 #329 / #396 听视频与后台切换后播控响应）：
 * - 用户主动暂停或因音频焦点抢占暂停时绝不越权强行续播；
 * - 未开后台播放被系统/应用自动暂停时，严格按 `autoResumeOnForeground` 决定是否自动续播；
 * - Surface 仍在重建且需要续播时延迟至新 Surface 到达，避免无画面黑屏解码；
 * - 代理失效或需要重建源时走 `rebuild_source`（若用户未要续播则只打标 `mark_rebuild_paused` 延后至下次点击播放）。
 */
export function decideForegroundReturn(input: ForegroundReturnInput): ForegroundReturnDecision {
  const allowBgDisabledResume: boolean = !input.pausedForBgDisabled || input.autoResumeOnForeground;
  const wantResume: boolean = !input.userPausedIntent &&
    !input.bgInterruptedByAudioFocus &&
    allowBgDisabledResume &&
    (input.wasPlayingBeforeBg || input.needsForegroundRecover);
  const st: string = input.nativeState;

  if (input.needSurface && !input.hasSurface && wantResume &&
    (input.needRebuild || st === 'paused' || st === 'prepared' || st === 'stopped' ||
      st === 'error' || st === 'idle' || st === 'released')) {
    return { action: 'defer_surface', wantResume: wantResume };
  }
  if (input.needRebuild && input.hasRecoverableSource) {
    return {
      action: (wantResume || st === 'playing') ? 'rebuild_source' : 'mark_rebuild_paused',
      wantResume: wantResume
    };
  }
  if (st === 'playing') {
    return { action: 'sync_playing_active', wantResume: wantResume };
  }
  if (st === 'paused' || st === 'prepared') {
    return { action: wantResume ? 'resume_playing' : 'stay_paused', wantResume: wantResume };
  }
  if (st === 'stopped' || st === 'error' || st === 'idle' || st === 'released') {
    return {
      action: (wantResume && input.hasRecoverableSource) ? 'recover_stopped' : 'mark_rebuild_paused',
      wantResume: wantResume
    };
  }
  if (st === 'initialized' && wantResume) {
    return { action: 'prepare_initialized', wantResume: wantResume };
  }
  return { action: 'noop', wantResume: wantResume };
}

export type AudioToggleAction = 'reload_track' | 'pause' | 'play';

/**
 * 独立音频引擎（听音乐页 / 迷你播控条 / 听 Tab）的播放/暂停意图仲裁：
 * - 以 UI 当前可见态 `uiPlaying` 为唯一权威驱动暂停/播放，避免异步 `pause()` 落定前或音频焦点打断后 UI 与底层 `av.state` 反相。
 */
export function decideAudioUiToggleIntent(
  uiPlaying: boolean,
  nativeState: string,
  hasLiveController: boolean
): AudioToggleAction {
  if (uiPlaying) {
    return 'pause';
  }
  if (!hasLiveController) {
    return 'reload_track';
  }
  if (nativeState === 'idle' || nativeState === 'error' || nativeState === 'released') {
    return 'reload_track';
  }
  return 'play';
}

/**
 * 控制后台/前台播放进度是否向 ArkUI 响应式状态（`@State` / `AppStorage`）广播：
 * - 退后台期间（`appInBackground=true`）严格静默，避免 10Hz 进度风暴在离屏窗口堆积脏树导致切回前台卡屏与按钮失灵；
 * - 前台按 `minIntervalMs` 节流刷新，兼顾进度条顺滑与重型模糊/玻璃页面帧率稳定。
 */
export function shouldDispatchUiProgressUpdate(
  appInBackground: boolean,
  nowMs: number,
  lastDispatchMs: number,
  minIntervalMs: number
): boolean {
  if (appInBackground) {
    return false;
  }
  if (minIntervalMs <= 0 || lastDispatchMs <= 0) {
    return true;
  }
  const elapsed: number = nowMs - lastDispatchMs;
  return elapsed < 0 || elapsed >= minIntervalMs;
}

/**
 * 判定新建共享 AVSession 的初始类型：
 * - 打开系统视频投播面板 (`requireVideoForCast=true`) 时强制返回 `'video'`（防 AVCastPicker 列表为空）；
 * - 纯音频流或系统不支持 video 会话后台保活且当前需后台/投播时返回 `'audio'`。
 */
export function decideAvSessionInitType(
  requireVideoForCast: boolean,
  pureAudioStream: boolean,
  bgPlayModeUnsupported: boolean,
  canPlayInBackground: boolean,
  remoteCastActive: boolean
): 'audio' | 'video' {
  if (requireVideoForCast) {
    return 'video';
  }
  if (pureAudioStream || (bgPlayModeUnsupported && (canPlayInBackground || remoteCastActive))) {
    return 'audio';
  }
  return 'video';
}

export function shouldRebuildSessionForCast(
  requireVideoForCast: boolean,
  remoteCastActive: boolean,
  currentType: 'audio' | 'video'
): boolean {
  return requireVideoForCast && !remoteCastActive && currentType !== 'video';
}

export function shouldDowngradeSessionToAudio(
  requireVideoForCast: boolean,
  remoteCastActive: boolean,
  canPlayInBackground: boolean,
  currentType: 'audio' | 'video'
): boolean {
  return !requireVideoForCast && !remoteCastActive && canPlayInBackground && currentType === 'video';
}

export type BgTask9800005Action = 'already_active' | 'preserve_bg_state' | 'stop_and_retry';

export interface BgTask9800005Input {
  hasActiveTasksAfter: boolean;
  appInBackground: boolean;
  confirmedSuspendedOnly: boolean;
  querySucceeded: boolean;
  wasRunningBefore: boolean;
}

/** 9800005 冲突恢复策略：后台态除非证实仅剩已挂起任务，否则严禁盲目 stop 误杀活跃保活任务 */
export function decideBgTask9800005Recovery(input: BgTask9800005Input): BgTask9800005Action {
  if (input.hasActiveTasksAfter) {
    return 'already_active';
  }
  if (input.appInBackground && !input.confirmedSuspendedOnly) {
    return 'preserve_bg_state';
  }
  return 'stop_and_retry';
}

export function computeAvSessionCommandMask(
  liveStreamMode: boolean,
  hasPrev: boolean,
  hasNext: boolean
): number {
  if (liveStreamMode) {
    return 0;
  }
  let mask: number = 1 | 2 | 4; // seek + fastForward + rewind
  if (hasPrev) {
    mask |= 8;
  }
  if (hasNext) {
    mask |= 16;
  }
  return mask;
}

/** 判断新旧播控元数据是否完全一致，用于消除单次切视频重复触发多次 setAVMetadata IPC 与封面重复下载 */
export function isSameMediaMetadata(
  prevTitle: string,
  prevAuthor: string,
  prevCover: string,
  prevDurationMs: number,
  nextTitle: string,
  nextAuthor: string,
  nextCover: string,
  nextDurationMs: number
): boolean {
  const safePrevDur: number = Number.isFinite(prevDurationMs) && prevDurationMs > 0 ? Math.floor(prevDurationMs) : 0;
  const safeNextDur: number = Number.isFinite(nextDurationMs) && nextDurationMs > 0 ? Math.floor(nextDurationMs) : 0;
  return prevTitle === nextTitle &&
    prevAuthor === nextAuthor &&
    prevCover === nextCover &&
    safePrevDur === safeNextDur;
}

/** 为系统播控中心收敛封面尺寸（480px 缩略图），避免原生 AVSession 拉取数 MB 原图触发 libcurl 超时阻塞队列 */
export function resolveAvSessionCoverUrl(rawCover: string): string {
  const trimmed: string = rawCover.trim();
  if (trimmed === '') {
    return '';
  }
  return Format.imgUrl(trimmed, 480);
}

export function resolveAvSessionSkipIntervalSec(doubleTapSeekSec: number): number {
  if (doubleTapSeekSec >= 30) {
    return 30;
  }
  if (doubleTapSeekSec >= 15) {
    return 15;
  }
  return 10;
}

export function resolveAvSessionSkipIntervalMs(rawTime: number | undefined, doubleTapSeekSec: number): number {
  if (rawTime !== undefined && Number.isFinite(rawTime) && rawTime > 0) {
    // AVControlCommandType 传入 SkipIntervals（秒：10/15/30），部分控制器或投播接口传入毫秒（>=1000）
    return rawTime < 1000 ? Math.floor(rawTime * 1000) : Math.floor(rawTime);
  }
  return resolveAvSessionSkipIntervalSec(doubleTapSeekSec) * 1000;
}

export const IDLE_SESSION_DESTROY_DELAY_MS: number = 220;
export const SESSION_RECREATE_SETTLE_MS: number = 90;

export type SessionReleaseReason =
  | 'host_disposed'
  | 'session_disabled'
  | 'app_background_idle'
  | 'cast_ended_idle'
  | 'ability_destroy';

export type IdleSessionTeardownMode =
  | 'keep'
  | 'deactivate_only'
  | 'schedule_destroy'
  | 'destroy_now';

export interface IdleSessionTeardownInput {
  hasSharedSession: boolean;
  hasActiveOwner: boolean;
  hasLiveBackgroundOwner: boolean;
  hasExternalKeepAlive: boolean;
  callerMatchesSessionOwner: boolean;
  reason: SessionReleaseReason;
  appInBackground: boolean;
}

export interface IdleSessionTeardownDecision {
  mode: IdleSessionTeardownMode;
  delayMs: number;
}

/**
 * 进程级共享 AVSession 的空闲回收决策机（根治 #496 退出视频/退后台后通知中心残留播控卡片）：
 * - HarmonyOS 中仅调用 deactivate() + PLAYBACK_STATE_PAUSE 不会立即移除通知栏/锁屏播控卡片（系统会保留至多 10 分钟），
 *   必须在无任何活跃播放与投屏保活时执行 off + deactivate + destroy；
 * - 前台正常退出播放页/直播/Story/小窗/听单 (`host_disposed`) 走极短防抖窗口（220ms），吸收同进程非无缝交接并秒级清空卡片；
 * - Story 切槽 (`session_disabled`) 仅 deactivate 不销毁，避免高频划动触发 destroy/create 竞态；
 * - 退后台空闲 (`app_background_idle`)、远端系统投播结束空闲 (`cast_ended_idle`)、Ability 销毁 (`ability_destroy`) 或后台释放时 0ms 立即销毁，避免后台定时器被冻结。
 */
export function decideIdleSessionTeardown(input: IdleSessionTeardownInput): IdleSessionTeardownDecision {
  if (!input.hasSharedSession) {
    return { mode: 'keep', delayMs: 0 };
  }
  if (input.reason === 'ability_destroy') {
    return { mode: 'destroy_now', delayMs: 0 };
  }
  if (input.hasActiveOwner || input.hasLiveBackgroundOwner || input.hasExternalKeepAlive) {
    return { mode: 'keep', delayMs: 0 };
  }
  if (input.reason === 'app_background_idle' || input.reason === 'cast_ended_idle') {
    return { mode: 'destroy_now', delayMs: 0 };
  }
  if (!input.callerMatchesSessionOwner) {
    return { mode: 'keep', delayMs: 0 };
  }
  if (input.reason === 'session_disabled') {
    return { mode: 'deactivate_only', delayMs: 0 };
  }
  if (input.appInBackground) {
    return { mode: 'destroy_now', delayMs: 0 };
  }
  return { mode: 'schedule_destroy', delayMs: IDLE_SESSION_DESTROY_DELAY_MS };
}

/**
 * 计算 AVSession 销毁后重新 createAVSession 所需的最小安全落定等待时长：
 * - 遵循 HarmonyOS 官方 AVSession FAQ，避免旧会话异步销毁尚未完全落定时立即重建触发创建失败。
 */
export function computeSessionRecreateSettleDelayMs(
  lastDestroyedAtMs: number,
  nowMs: number,
  settleWindowMs: number = SESSION_RECREATE_SETTLE_MS
): number {
  if (!Number.isFinite(lastDestroyedAtMs) || lastDestroyedAtMs <= 0 || !Number.isFinite(nowMs)) {
    return 0;
  }
  const safeWindow: number = Number.isFinite(settleWindowMs) && settleWindowMs > 0 ? Math.floor(settleWindowMs) : 0;
  if (safeWindow <= 0) {
    return 0;
  }
  const elapsed: number = nowMs - lastDestroyedAtMs;
  if (elapsed < 0 || elapsed >= safeWindow) {
    return 0;
  }
  return Math.ceil(safeWindow - elapsed);
}

// =========================================================================
// System Media Bridge (Process-wide AVSession + AUDIO_PLAYBACK Background Task)
// =========================================================================

export interface SystemMediaHost {
  isDisposed(): boolean;
  isAvSessionEnabled(): boolean;
  isRemoteCastActive(): boolean;
  canPlayInBackground(): boolean;
  isPureAudioStream(): boolean;
  isAudioOnlyActive(): boolean;
  isLiveStreamMode(): boolean;
  isAutoPlayNextPrepare(): boolean;
  getState(): string;
  getNativePlayingNow(): boolean;
  getBestResumePosMs(): number;
  getCurrentSpeed(): number;
  getCurrentDurationMs(): number;
  getMetadataAssetId(): string;
  getCurrentTitle(): string;
  getCurrentAuthor(): string;
  getCurrentCover(): string;
  isMetadataDirty(): boolean;
  setMetadataDirty(dirty: boolean): void;
  setSessionRebuildingUntil(ts: number): void;
  setRemoteCastActiveFromBridge(active: boolean): void;
  notifyCastDeviceChange(state: avSession.ConnectionState, device: avSession.OutputDeviceInfo): void;
  hasPrevCommand(): boolean;
  hasNextCommand(): boolean;
  pause(): void;
  handleSessionPlayCommand(): Promise<void>;
  handleSessionAbsoluteSeek(timeMs: number): void;
  handleSessionRelativeSeek(deltaMs: number): void;
  handleSessionPlayPrevious(): void;
  handleSessionPlayNext(): void;
}

export class SystemMediaBridge {
  private static activeOwnerProvider: () => SystemMediaHost | null = () => null;
  private static appInBackground: boolean = false;

  // 进程唯一 AVSession 单例与串行操作链
  private static sessionOpChain: Promise<void> = Promise.resolve();
  private static sharedSession: avSession.AVSession | null = null;
  private static sharedSessionType: avSession.AVSessionType = 'video';
  private static sharedSessionActivated: boolean = false;
  private static sharedSessionListenersBound: boolean = false;
  private static sharedSessionOwner: SystemMediaHost | null = null;
  private static sharedSessionBgMode: number = -1;
  private static sharedSessionCmdMask: number = -1;
  private static sharedSessionCastExtrasSet: boolean = false;
  private static bgPlayModeUnsupported: boolean = false;
  private static ensureSessionTicket: number = 0;
  private static idleDestroyTimer: number = -1;
  private static idleDestroyTicket: number = 0;
  private static lastSessionDestroyedAt: number = 0;
  private static systemCastConnected: boolean = false;

  // UIAbility 级全局后台长时任务状态
  private static bgTaskRunning: boolean = false;
  private static bgTaskSuspended: boolean = false;
  private static bgTaskListenersBound: boolean = false;
  private static bgTaskOpChain: Promise<void> = Promise.resolve();
  private static bgTaskStopTimer: number = -1;
  private static trackSwitchKeepAliveUntil: number = 0;
  private static cachedWantAgent: WantAgent | null = null;
  private static onBgTaskCancelCb: ((info: backgroundTaskManager.ContinuousTaskCancelInfo) => void) | null = null;
  private static onBgTaskSuspendCb: ((info: backgroundTaskManager.ContinuousTaskSuspendInfo) => void) | null = null;
  private static onBgTaskActiveCb: ((info: backgroundTaskManager.ContinuousTaskActiveInfo) => void) | null = null;

  static bindActiveOwnerProvider(provider: () => SystemMediaHost | null): void {
    SystemMediaBridge.activeOwnerProvider = provider;
  }

  static isAppInBackground(): boolean {
    return SystemMediaBridge.appInBackground;
  }

  static setAppInBackground(inBg: boolean): void {
    SystemMediaBridge.appInBackground = inBg;
  }

  static getSharedSession(): avSession.AVSession | null {
    return SystemMediaBridge.sharedSession;
  }

  static getSharedSessionType(): avSession.AVSessionType {
    return SystemMediaBridge.sharedSessionType;
  }

  static isSharedSessionActivated(): boolean {
    return SystemMediaBridge.sharedSessionActivated;
  }

  static getSharedSessionOwner(): SystemMediaHost | null {
    return SystemMediaBridge.sharedSessionOwner;
  }

  static transferSessionOwner(prev: SystemMediaHost, next: SystemMediaHost | null): void {
    if (SystemMediaBridge.sharedSessionOwner === prev) {
      SystemMediaBridge.sharedSessionOwner = next;
    }
  }

  private static clearIdleDestroyTimer(): void {
    SystemMediaBridge.idleDestroyTicket += 1;
    if (SystemMediaBridge.idleDestroyTimer >= 0) {
      clearTimeout(SystemMediaBridge.idleDestroyTimer);
      SystemMediaBridge.idleDestroyTimer = -1;
    }
  }

  static cancelPendingSessionDestroy(): void {
    SystemMediaBridge.clearIdleDestroyTimer();
  }

  static setSystemCastConnected(connected: boolean): void {
    const wasConnected: boolean = SystemMediaBridge.systemCastConnected;
    SystemMediaBridge.systemCastConnected = connected;
    if (connected) {
      SystemMediaBridge.clearIdleDestroyTimer();
    } else if (wasConnected) {
      void SystemMediaBridge.releaseSessionIfIdle('cast_ended_idle');
    }
  }

  private static hasLiveActiveOwner(): boolean {
    const active: SystemMediaHost | null = SystemMediaBridge.activeOwnerProvider();
    return active !== null && !active.isDisposed();
  }

  private static hasExternalKeepAlive(): boolean {
    return SystemMediaBridge.systemCastConnected;
  }

  private static clearSharedSessionRefs(): void {
    SystemMediaBridge.sharedSession = null;
    SystemMediaBridge.sharedSessionActivated = false;
    SystemMediaBridge.sharedSessionListenersBound = false;
    SystemMediaBridge.sharedSessionOwner = null;
    SystemMediaBridge.sharedSessionBgMode = -1;
    SystemMediaBridge.sharedSessionCmdMask = -1;
    SystemMediaBridge.sharedSessionCastExtrasSet = false;
  }

  private static async detachAndDestroySession(s: avSession.AVSession, reason: string): Promise<void> {
    try {
      await s.setAVPlaybackState({
        state: avSession.PlaybackState.PLAYBACK_STATE_STOP,
        position: { elapsedTime: 0, updateTime: Date.now() },
        speed: 1.0
      });
    } catch (_st) {
    }
    try {
      await s.setBackgroundPlayMode(avSession.BackgroundPlayMode.DISABLE_BACKGROUND_PLAY);
    } catch (_bm) {
    }
    try {
      s.off('play');
    } catch (_o1) {
    }
    try {
      s.off('pause');
    } catch (_o2) {
    }
    try {
      s.off('stop');
    } catch (_o3) {
    }
    try {
      s.off('seek');
    } catch (_o4) {
    }
    try {
      s.off('fastForward');
    } catch (_o5) {
    }
    try {
      s.off('rewind');
    } catch (_o6) {
    }
    try {
      s.off('playPrevious');
    } catch (_o7) {
    }
    try {
      s.off('playNext');
    } catch (_o8) {
    }
    try {
      s.off('outputDeviceChange');
    } catch (_o9) {
    }
    try {
      await s.deactivate();
    } catch (_de) {
    }
    try {
      await s.destroy();
    } catch (_ds) {
    }
    SystemMediaBridge.lastSessionDestroyedAt = Date.now();
    DiagLog.record('AVS', 'destroySession ok reason=' + reason);
  }

  private static scheduleIdleSessionDestroy(delayMs: number, reason: SessionReleaseReason): void {
    SystemMediaBridge.clearIdleDestroyTimer();
    const ticket: number = SystemMediaBridge.idleDestroyTicket;
    const safeDelay: number = Math.max(0, Math.floor(delayMs));
    SystemMediaBridge.idleDestroyTimer = setTimeout(() => {
      SystemMediaBridge.idleDestroyTimer = -1;
      if (ticket !== SystemMediaBridge.idleDestroyTicket) {
        return;
      }
      void SystemMediaBridge.enqueueSessionOp(async () => {
        if (ticket !== SystemMediaBridge.idleDestroyTicket) {
          return;
        }
        const s: avSession.AVSession | null = SystemMediaBridge.sharedSession;
        const owner: SystemMediaHost | null = SystemMediaBridge.sharedSessionOwner;
        const decision: IdleSessionTeardownDecision = decideIdleSessionTeardown({
          hasSharedSession: s !== null,
          hasActiveOwner: SystemMediaBridge.hasLiveActiveOwner(),
          hasLiveBackgroundOwner: SystemMediaBridge.hasLiveBackgroundOwner(),
          hasExternalKeepAlive: SystemMediaBridge.hasExternalKeepAlive(),
          callerMatchesSessionOwner: owner === null || owner.isDisposed(),
          reason: reason,
          appInBackground: true
        });
        if (s === null || decision.mode !== 'destroy_now') {
          return;
        }
        SystemMediaBridge.clearSharedSessionRefs();
        await SystemMediaBridge.detachAndDestroySession(s, reason + '_timer');
      });
    }, safeDelay);
  }

  static isBgTaskHealthy(): boolean {
    return SystemMediaBridge.bgTaskRunning && !SystemMediaBridge.bgTaskSuspended;
  }

  private static clearBgTaskStopTimer(): void {
    if (SystemMediaBridge.bgTaskStopTimer >= 0) {
      clearTimeout(SystemMediaBridge.bgTaskStopTimer);
      SystemMediaBridge.bgTaskStopTimer = -1;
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
    const next: Promise<void> = SystemMediaBridge.bgTaskOpChain.then(run, run);
    SystemMediaBridge.bgTaskOpChain = next;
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
    const next: Promise<void> = SystemMediaBridge.sessionOpChain.then(run, run);
    SystemMediaBridge.sessionOpChain = next;
    return next;
  }

  private static async getOrCreateWantAgent(): Promise<WantAgent | null> {
    if (SystemMediaBridge.cachedWantAgent !== null) {
      return SystemMediaBridge.cachedWantAgent;
    }
    try {
      const info: wantAgent.WantAgentInfo = {
        wants: [{ bundleName: AppCtx.bundleName(), abilityName: AppCtx.abilityName() }],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent: WantAgent = await wantAgent.getWantAgent(info);
      SystemMediaBridge.cachedWantAgent = agent;
      return agent;
    } catch (err) {
      DiagLog.record('BG', 'getWantAgent fail=' + String(err));
      return null;
    }
  }

  static hasLiveBackgroundOwner(): boolean {
    const owner: SystemMediaHost | null = SystemMediaBridge.activeOwnerProvider();
    if (owner === null || owner.isDisposed() || !owner.isAvSessionEnabled()) {
      return false;
    }
    if (owner.isRemoteCastActive()) {
      return true;
    }
    if (!owner.canPlayInBackground()) {
      return false;
    }
    if (owner.isAudioOnlyActive() && Date.now() < SystemMediaBridge.trackSwitchKeepAliveUntil) {
      return true;
    }
    const st: string = owner.getState();
    return st === 'playing' || (owner.isAutoPlayNextPrepare() && (st === 'initialized' || st === 'prepared'));
  }

  private static ensureBgTaskListeners(): void {
    if (SystemMediaBridge.bgTaskListenersBound) {
      return;
    }
    SystemMediaBridge.bgTaskListenersBound = true;
    const cancelCb = (info: backgroundTaskManager.ContinuousTaskCancelInfo): void => {
      SystemMediaBridge.bgTaskRunning = false;
      SystemMediaBridge.bgTaskSuspended = false;
      DiagLog.record('BG', 'continuousTaskCancel id=' + String(info.id) + ' reason=' + String(info.reason));
      if (info.reason === backgroundTaskManager.ContinuousTaskCancelReason.USER_CANCEL ||
        info.reason === backgroundTaskManager.ContinuousTaskCancelReason.USER_CANCEL_REMOVE_NOTIFICATION) {
        const owner: SystemMediaHost | null = SystemMediaBridge.activeOwnerProvider();
        if (owner !== null && !owner.isDisposed()) {
          owner.pause();
        }
      }
    };
    const suspendCb = (info: backgroundTaskManager.ContinuousTaskSuspendInfo): void => {
      SystemMediaBridge.bgTaskSuspended = info.suspendState;
      DiagLog.record('BG', 'continuousTaskSuspend id=' + String(info.continuousTaskId) +
        ' state=' + (info.suspendState ? '1' : '0') + ' reason=' + String(info.suspendReason));
      if (info.suspendState && SystemMediaBridge.hasLiveBackgroundOwner()) {
        const owner: SystemMediaHost | null = SystemMediaBridge.activeOwnerProvider();
        if (owner !== null && !owner.isDisposed()) {
          void SystemMediaBridge.ensureSession(owner, false);
        }
      }
    };
    const activeCb = (info: backgroundTaskManager.ContinuousTaskActiveInfo): void => {
      SystemMediaBridge.bgTaskSuspended = false;
      DiagLog.record('BG', 'continuousTaskActive id=' + String(info.id));
    };
    SystemMediaBridge.onBgTaskCancelCb = cancelCb;
    SystemMediaBridge.onBgTaskSuspendCb = suspendCb;
    SystemMediaBridge.onBgTaskActiveCb = activeCb;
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

  static extendBackgroundSwitchGrace(graceMs: number = 6500): void {
    const safeMs: number = Math.max(1500, Math.min(15000, Math.floor(graceMs)));
    SystemMediaBridge.trackSwitchKeepAliveUntil = Math.max(
      SystemMediaBridge.trackSwitchKeepAliveUntil,
      Date.now() + safeMs
    );
    SystemMediaBridge.clearBgTaskStopTimer();
  }

  static acquireBackgroundTask(forceRefresh: boolean = false): Promise<boolean> {
    SystemMediaBridge.clearBgTaskStopTimer();
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      return Promise.resolve(false);
    }
    let resultOk: boolean = false;
    const task: Promise<void> = SystemMediaBridge.enqueueBgTaskOp(async () => {
      SystemMediaBridge.ensureBgTaskListeners();
      let needStart: boolean = !SystemMediaBridge.bgTaskRunning || SystemMediaBridge.bgTaskSuspended;
      if (!needStart && forceRefresh) {
        try {
          const activeList: backgroundTaskManager.ContinuousTaskInfo[] =
            await backgroundTaskManager.getAllContinuousTasks(ctx, false);
          if (activeList.length > 0) {
            SystemMediaBridge.bgTaskRunning = true;
            SystemMediaBridge.bgTaskSuspended = false;
            resultOk = true;
            return;
          }
          needStart = true;
        } catch (qe) {
          DiagLog.record('BG', 'getAllContinuousTasks err=' + String(qe));
          if (SystemMediaBridge.appInBackground && SystemMediaBridge.bgTaskRunning && !SystemMediaBridge.bgTaskSuspended) {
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
      if (SystemMediaBridge.bgTaskSuspended) {
        try {
          await backgroundTaskManager.stopBackgroundRunning(ctx);
        } catch (_stErr) {
        }
        SystemMediaBridge.bgTaskRunning = false;
        SystemMediaBridge.bgTaskSuspended = false;
      }
      const agent: WantAgent | null = await SystemMediaBridge.getOrCreateWantAgent();
      if (agent === null) {
        resultOk = false;
        return;
      }
      try {
        await backgroundTaskManager.startBackgroundRunning(ctx, backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK, agent);
        SystemMediaBridge.bgTaskRunning = true;
        SystemMediaBridge.bgTaskSuspended = false;
        DiagLog.record('BG', 'startBackgroundRunning ok');
        resultOk = true;
      } catch (err) {
        const be: BusinessError = err as BusinessError;
        DiagLog.record('BG', 'startBackgroundRunning err=' + String(be.code ?? '') + ' ' + String(be.message ?? err));
        if (be.code === 9800005) {
          let querySucceeded: boolean = false;
          let hasActiveAfter: boolean = false;
          let confirmedSuspendedOnly: boolean = false;
          try {
            const activeAfter: backgroundTaskManager.ContinuousTaskInfo[] =
              await backgroundTaskManager.getAllContinuousTasks(ctx, false);
            querySucceeded = true;
            hasActiveAfter = activeAfter.length > 0;
            if (!hasActiveAfter) {
              const allWithSuspended: backgroundTaskManager.ContinuousTaskInfo[] =
                await backgroundTaskManager.getAllContinuousTasks(ctx, true);
              confirmedSuspendedOnly = allWithSuspended.length > 0;
            }
          } catch (_ge) {
          }
          const action: BgTask9800005Action = decideBgTask9800005Recovery({
            hasActiveTasksAfter: hasActiveAfter,
            appInBackground: SystemMediaBridge.appInBackground,
            confirmedSuspendedOnly: confirmedSuspendedOnly,
            querySucceeded: querySucceeded,
            wasRunningBefore: SystemMediaBridge.bgTaskRunning
          });
          if (action === 'already_active') {
            SystemMediaBridge.bgTaskRunning = true;
            SystemMediaBridge.bgTaskSuspended = false;
            resultOk = true;
            return;
          }
          if (action === 'preserve_bg_state') {
            resultOk = SystemMediaBridge.bgTaskRunning;
            return;
          }
          try {
            await backgroundTaskManager.stopBackgroundRunning(ctx);
          } catch (_se2) {
          }
          try {
            await backgroundTaskManager.startBackgroundRunning(ctx, backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK, agent);
            SystemMediaBridge.bgTaskRunning = true;
            SystemMediaBridge.bgTaskSuspended = false;
            DiagLog.record('BG', 'startBackgroundRunning retry ok');
            resultOk = true;
          } catch (retryErr) {
            SystemMediaBridge.bgTaskRunning = false;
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

  static releaseBackgroundTask(immediate: boolean = true): void {
    SystemMediaBridge.clearBgTaskStopTimer();
    if (!immediate) {
      SystemMediaBridge.scheduleReleaseBackgroundTask(2500);
      return;
    }
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      SystemMediaBridge.bgTaskRunning = false;
      SystemMediaBridge.bgTaskSuspended = false;
      return;
    }
    void SystemMediaBridge.enqueueBgTaskOp(async () => {
      if (SystemMediaBridge.hasLiveBackgroundOwner()) {
        return;
      }
      if (!SystemMediaBridge.bgTaskRunning && !SystemMediaBridge.bgTaskSuspended) {
        return;
      }
      try {
        await backgroundTaskManager.stopBackgroundRunning(ctx);
        DiagLog.record('BG', 'stopBackgroundRunning ok');
      } catch (_e) {
      }
      SystemMediaBridge.bgTaskRunning = false;
      SystemMediaBridge.bgTaskSuspended = false;
    });
  }

  static scheduleReleaseBackgroundTask(delayMs: number = 2500): void {
    SystemMediaBridge.clearBgTaskStopTimer();
    SystemMediaBridge.bgTaskStopTimer = setTimeout(() => {
      SystemMediaBridge.bgTaskStopTimer = -1;
      if (!SystemMediaBridge.hasLiveBackgroundOwner()) {
        SystemMediaBridge.releaseBackgroundTask(true);
      }
    }, delayMs);
  }

  static teardownAll(): void {
    SystemMediaBridge.clearBgTaskStopTimer();
    SystemMediaBridge.clearIdleDestroyTimer();
    SystemMediaBridge.systemCastConnected = false;
    if (SystemMediaBridge.bgTaskListenersBound) {
      SystemMediaBridge.bgTaskListenersBound = false;
      try {
        if (SystemMediaBridge.onBgTaskCancelCb !== null) {
          backgroundTaskManager.off('continuousTaskCancel', SystemMediaBridge.onBgTaskCancelCb);
        }
      } catch (_ce) {
      }
      try {
        if (SystemMediaBridge.onBgTaskSuspendCb !== null) {
          backgroundTaskManager.off('continuousTaskSuspend', SystemMediaBridge.onBgTaskSuspendCb);
        }
      } catch (_se) {
      }
      try {
        if (SystemMediaBridge.onBgTaskActiveCb !== null) {
          backgroundTaskManager.off('continuousTaskActive', SystemMediaBridge.onBgTaskActiveCb);
        }
      } catch (_ae) {
      }
      SystemMediaBridge.onBgTaskCancelCb = null;
      SystemMediaBridge.onBgTaskSuspendCb = null;
      SystemMediaBridge.onBgTaskActiveCb = null;
    }
    if (SystemMediaBridge.sharedSession !== null) {
      const deadSess: avSession.AVSession = SystemMediaBridge.sharedSession;
      SystemMediaBridge.clearSharedSessionRefs();
      void SystemMediaBridge.enqueueSessionOp(async () => {
        await SystemMediaBridge.detachAndDestroySession(deadSess, 'ability_destroy');
      });
    }
    const ctx = AppCtx.abilityOrNull();
    if (ctx !== null && (SystemMediaBridge.bgTaskRunning || SystemMediaBridge.bgTaskSuspended)) {
      void backgroundTaskManager.stopBackgroundRunning(ctx).catch(() => {});
    }
    SystemMediaBridge.bgTaskRunning = false;
    SystemMediaBridge.bgTaskSuspended = false;
    SystemMediaBridge.cachedWantAgent = null;
  }

  private static resolveSessionCommandOwner(): SystemMediaHost | null {
    const active: SystemMediaHost | null = SystemMediaBridge.activeOwnerProvider();
    if (active !== null && !active.isDisposed() && active.isAvSessionEnabled() && !active.isRemoteCastActive()) {
      return active;
    }
    const sharedOwner: SystemMediaHost | null = SystemMediaBridge.sharedSessionOwner;
    if (sharedOwner !== null && !sharedOwner.isDisposed() &&
      sharedOwner.isAvSessionEnabled() && !sharedOwner.isRemoteCastActive()) {
      return sharedOwner;
    }
    return null;
  }

  private static resolveSkipIntervalEnum(): avSession.SkipIntervals {
    const sec: number = resolveAvSessionSkipIntervalSec(PrefsStore.settings().doubleTapSeekSec);
    if (sec >= 30) {
      return avSession.SkipIntervals.SECONDS_30;
    }
    if (sec >= 15) {
      return avSession.SkipIntervals.SECONDS_15;
    }
    return avSession.SkipIntervals.SECONDS_10;
  }

  private static async applyCommandSupport(host: SystemMediaHost, s: avSession.AVSession): Promise<void> {
    const mask: number = computeAvSessionCommandMask(
      host.isLiveStreamMode(),
      host.hasPrevCommand(),
      host.hasNextCommand()
    );
    const prev: number = SystemMediaBridge.sharedSessionCmdMask;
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
          const owner: SystemMediaHost | null = SystemMediaBridge.resolveSessionCommandOwner();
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
          const owner: SystemMediaHost | null = SystemMediaBridge.resolveSessionCommandOwner();
          if (owner !== null) {
            owner.handleSessionRelativeSeek(
              resolveAvSessionSkipIntervalMs(time, PrefsStore.settings().doubleTapSeekSec)
            );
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
          const owner: SystemMediaHost | null = SystemMediaBridge.resolveSessionCommandOwner();
          if (owner !== null) {
            owner.handleSessionRelativeSeek(
              -resolveAvSessionSkipIntervalMs(time, PrefsStore.settings().doubleTapSeekSec)
            );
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
          const owner: SystemMediaHost | null = SystemMediaBridge.resolveSessionCommandOwner();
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
          const owner: SystemMediaHost | null = SystemMediaBridge.resolveSessionCommandOwner();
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
      SystemMediaBridge.sharedSessionCmdMask = mask;
      DiagLog.record('AVS', 'cmdMask=' + String(mask) + ' types=' + controlTypes.join(','));
    } catch (ce) {
      SystemMediaBridge.sharedSessionCmdMask = -1;
      DiagLog.record('AVS', 'applyCmdSupport err=' + String(ce));
    }
  }

  static syncCommands(host: SystemMediaHost): Promise<void> {
    if (host.isDisposed() || !host.isAvSessionEnabled()) {
      return Promise.resolve();
    }
    return SystemMediaBridge.enqueueSessionOp(async () => {
      const s: avSession.AVSession | null = SystemMediaBridge.sharedSession;
      if (host.isDisposed() || !host.isAvSessionEnabled() || s === null) {
        return;
      }
      const active: SystemMediaHost | null = SystemMediaBridge.activeOwnerProvider();
      if (active !== null && active !== host) {
        return;
      }
      await SystemMediaBridge.applyCommandSupport(host, s);
    });
  }

  private static bindSharedSessionListeners(s: avSession.AVSession): void {
    if (SystemMediaBridge.sharedSessionListenersBound) {
      return;
    }
    SystemMediaBridge.sharedSessionListenersBound = true;
    try {
      s.on('play', () => {
        const owner: SystemMediaHost | null = SystemMediaBridge.resolveSessionCommandOwner();
        if (owner !== null) {
          void owner.handleSessionPlayCommand();
        }
      });
      s.on('pause', () => {
        DiagLog.record('AVS', 'cmd pause');
        const owner: SystemMediaHost | null = SystemMediaBridge.resolveSessionCommandOwner();
        if (owner !== null) {
          owner.pause();
        }
      });
      s.on('stop', () => {
        DiagLog.record('AVS', 'cmd stop');
        const owner: SystemMediaHost | null = SystemMediaBridge.resolveSessionCommandOwner();
        if (owner !== null) {
          owner.pause();
        }
      });
      s.on('outputDeviceChange', (state: avSession.ConnectionState, device: avSession.OutputDeviceInfo) => {
        const devs = device.devices;
        const hasDev: boolean = devs !== undefined && devs.length > 0;
        const isRemote: boolean = hasDev && devs[0].castCategory === avSession.AVCastCategory.CATEGORY_REMOTE;
        const isLocal: boolean = hasDev && devs[0].castCategory === avSession.AVCastCategory.CATEGORY_LOCAL;
        if (state === avSession.ConnectionState.STATE_CONNECTED && isRemote) {
          SystemMediaBridge.systemCastConnected = true;
          SystemMediaBridge.clearIdleDestroyTimer();
        } else if (state === avSession.ConnectionState.STATE_DISCONNECTED || isLocal) {
          const wasCast: boolean = SystemMediaBridge.systemCastConnected;
          SystemMediaBridge.systemCastConnected = false;
          if (wasCast && !SystemMediaBridge.hasLiveActiveOwner() && !SystemMediaBridge.hasLiveBackgroundOwner()) {
            void SystemMediaBridge.releaseSessionIfIdle('cast_ended_idle');
          }
        }
        const active: SystemMediaHost | null = SystemMediaBridge.activeOwnerProvider();
        const shared: SystemMediaHost | null = SystemMediaBridge.sharedSessionOwner;
        const target: SystemMediaHost | null = (active !== null && !active.isDisposed())
          ? active
          : ((shared !== null && !shared.isDisposed()) ? shared : null);
        if (target === null) {
          return;
        }
        if (state === avSession.ConnectionState.STATE_CONNECTED && isRemote) {
          target.setRemoteCastActiveFromBridge(true);
          void SystemMediaBridge.acquireBackgroundTask(true);
        } else if (state === avSession.ConnectionState.STATE_DISCONNECTED || isLocal) {
          target.setRemoteCastActiveFromBridge(false);
        }
        target.notifyCastDeviceChange(state, device);
      });
    } catch (le) {
      DiagLog.record('AVS', 'bindListeners err=' + String(le));
    }
  }

  private static async createOrAdoptSharedSession(
    ctx: common.UIAbilityContext,
    desiredType: avSession.AVSessionType
  ): Promise<avSession.AVSession | null> {
    const settleDelay: number = computeSessionRecreateSettleDelayMs(
      SystemMediaBridge.lastSessionDestroyedAt,
      Date.now(),
      SESSION_RECREATE_SETTLE_MS
    );
    if (settleDelay > 0) {
      await new Promise<void>((resolve: () => void) => {
        setTimeout(resolve, settleDelay);
      });
    }
    let created: avSession.AVSession | null = null;
    try {
      created = await avSession.createAVSession(ctx, 'BalaBalaPlayer', desiredType);
    } catch (createErr) {
      const cbe: BusinessError = createErr as BusinessError;
      DiagLog.record('AVS', 'createAVSession(' + desiredType + ') err=' + String(cbe.code ?? '') + ' ' + String(cbe.message ?? createErr));
      let existing: avSession.AVSession | null = null;
      try {
        existing = await avSession.getAVSession(ctx);
      } catch (_getErr) {
        existing = null;
      }
      if (existing !== null) {
        if (desiredType === 'video') {
          created = existing;
        } else {
          await SystemMediaBridge.detachAndDestroySession(existing, 'adopt_replace');
          await new Promise<void>((resolve: () => void) => {
            setTimeout(resolve, SESSION_RECREATE_SETTLE_MS);
          });
          try {
            created = await avSession.createAVSession(ctx, 'BalaBalaPlayer', desiredType);
          } catch (retryErr) {
            DiagLog.record('AVS', 'createAVSession(' + desiredType + ') retry fail=' + String(retryErr));
            return null;
          }
        }
      } else {
        // 旧会话异步销毁尾声时 getAVSession 可能为空但首次 createAVSession 刚碰撞，退避 100ms 重试一次
        await new Promise<void>((resolve: () => void) => {
          setTimeout(resolve, 100);
        });
        try {
          created = await avSession.createAVSession(ctx, 'BalaBalaPlayer', desiredType);
        } catch (retryErr2) {
          DiagLog.record('AVS', 'createAVSession(' + desiredType + ') settle retry fail=' + String(retryErr2));
          return null;
        }
      }
    }
    if (created === null) {
      return null;
    }
    SystemMediaBridge.sharedSession = created;
    SystemMediaBridge.sharedSessionType = desiredType;
    SystemMediaBridge.sharedSessionActivated = false;
    SystemMediaBridge.sharedSessionListenersBound = false;
    SystemMediaBridge.sharedSessionBgMode = -1;
    SystemMediaBridge.sharedSessionCmdMask = -1;
    SystemMediaBridge.sharedSessionCastExtrasSet = false;
    const launchAgent: WantAgent | null = await SystemMediaBridge.getOrCreateWantAgent();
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
    SystemMediaBridge.bindSharedSessionListeners(created);
    return created;
  }

  private static async applyBackgroundMode(host: SystemMediaHost, s: avSession.AVSession): Promise<boolean> {
    const wantBg: boolean = host.canPlayInBackground() || host.isRemoteCastActive();
    const targetCode: number = wantBg ? 1 : 0;
    if (SystemMediaBridge.sharedSessionActivated && SystemMediaBridge.sharedSessionBgMode === targetCode) {
      return true;
    }
    try {
      const mode: avSession.BackgroundPlayMode = wantBg
        ? avSession.BackgroundPlayMode.ENABLE_BACKGROUND_PLAY
        : avSession.BackgroundPlayMode.DISABLE_BACKGROUND_PLAY;
      await s.setBackgroundPlayMode(mode);
      SystemMediaBridge.sharedSessionBgMode = targetCode;
      DiagLog.record('AVS', 'bgMode=' + (wantBg ? 'ENABLE' : 'DISABLE') + ' type=' + SystemMediaBridge.sharedSessionType);
      return true;
    } catch (bmErr) {
      SystemMediaBridge.sharedSessionBgMode = -1;
      DiagLog.record('AVS', 'setBackgroundPlayMode err=' + String(bmErr));
      return false;
    }
  }

  static syncBackgroundMode(host: SystemMediaHost): Promise<void> {
    if (host.isDisposed() || !host.isAvSessionEnabled()) {
      return Promise.resolve();
    }
    return SystemMediaBridge.enqueueSessionOp(async () => {
      if (host.isDisposed() || !host.isAvSessionEnabled() || SystemMediaBridge.sharedSession === null) {
        return;
      }
      const active: SystemMediaHost | null = SystemMediaBridge.activeOwnerProvider();
      if (active !== null && active !== host) {
        return;
      }
      const modeOk: boolean = await SystemMediaBridge.applyBackgroundMode(host, SystemMediaBridge.sharedSession);
      if (!modeOk && shouldDowngradeSessionToAudio(
        false, host.isRemoteCastActive(), host.canPlayInBackground(), SystemMediaBridge.sharedSessionType as ('audio' | 'video')
      )) {
        await SystemMediaBridge.fallbackSessionToAudioMode(host, true);
      }
    });
  }

  static switchSessionToAudioForBackground(host: SystemMediaHost): Promise<void> {
    if (host.isDisposed() || !host.isAvSessionEnabled()) {
      return Promise.resolve();
    }
    return SystemMediaBridge.enqueueSessionOp(async () => {
      if (host.isDisposed() || !host.isAvSessionEnabled()) {
        return;
      }
      const active: SystemMediaHost | null = SystemMediaBridge.activeOwnerProvider();
      if (active !== null && active !== host) {
        return;
      }
      if (shouldDowngradeSessionToAudio(
        false, host.isRemoteCastActive(), host.canPlayInBackground(), SystemMediaBridge.sharedSessionType as ('audio' | 'video')
      )) {
        await SystemMediaBridge.fallbackSessionToAudioMode(host, true);
      }
    });
  }

  private static async fallbackSessionToAudioMode(host: SystemMediaHost, markUnsupported: boolean = true): Promise<void> {
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null || host.isDisposed() || !host.isAvSessionEnabled() || host.isRemoteCastActive()) {
      return;
    }
    if (markUnsupported) {
      SystemMediaBridge.bgPlayModeUnsupported = true;
    }
    host.setSessionRebuildingUntil(Date.now() + 1800);
    DiagLog.record('AVS', 'fallback video -> audio session for background play');
    const oldSess: avSession.AVSession | null = SystemMediaBridge.sharedSession;
    SystemMediaBridge.clearSharedSessionRefs();
    if (oldSess !== null) {
      await SystemMediaBridge.detachAndDestroySession(oldSess, 'fallback_audio');
    }
    const audioSess: avSession.AVSession | null = await SystemMediaBridge.createOrAdoptSharedSession(ctx, 'audio');
    if (audioSess !== null) {
      SystemMediaBridge.sharedSessionOwner = host;
      host.setMetadataDirty(true);
      await SystemMediaBridge.applyCommandSupport(host, audioSess);
      await SystemMediaBridge.writeMetadata(host, audioSess);
      await SystemMediaBridge.applyBackgroundMode(host, audioSess);
      try {
        await audioSess.activate();
        SystemMediaBridge.sharedSessionActivated = true;
      } catch (_ae) {
      }
      try {
        await audioSess.setExtras({ 'requireAbilityList': ['url-cast'] });
        SystemMediaBridge.sharedSessionCastExtrasSet = true;
      } catch (_ex) {
      }
      await SystemMediaBridge.writePlaybackState(
        audioSess,
        host.getNativePlayingNow(),
        host.getBestResumePosMs(),
        host.getCurrentSpeed()
      );
    }
  }

  private static async writeMetadata(host: SystemMediaHost, s: avSession.AVSession): Promise<void> {
    const castFilter: avSession.ProtocolType =
      (avSession.ProtocolType.TYPE_CAST_PLUS_STREAM | avSession.ProtocolType.TYPE_DLNA) as avSession.ProtocolType;
    const isLive: boolean = host.isLiveStreamMode();
    const durMs: number = host.getCurrentDurationMs();
    const meta: avSession.AVMetadata = {
      assetId: host.getMetadataAssetId() !== '' ? host.getMetadataAssetId() : 'balabala_0',
      title: host.getCurrentTitle() !== '' ? host.getCurrentTitle() : 'BalaBala',
      artist: host.getCurrentAuthor(),
      duration: isLive ? -1 : (durMs > 0 ? Math.floor(durMs) : 0),
      filter: castFilter
    };
    if (!isLive) {
      meta.skipIntervals = SystemMediaBridge.resolveSkipIntervalEnum();
    }
    const cleanCover: string = resolveAvSessionCoverUrl(host.getCurrentCover());
    if (cleanCover !== '') {
      meta.mediaImage = cleanCover;
    }
    try {
      await s.setAVMetadata(meta);
      host.setMetadataDirty(false);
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
          host.setMetadataDirty(false);
        } catch (metaErr2) {
          DiagLog.record('AVS', 'setAVMetadata plain err=' + String(metaErr2));
        }
      }
    }
  }

  private static async writePlaybackState(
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

  static deactivateSessionIfOwner(
    host: SystemMediaHost,
    reason: SessionReleaseReason = 'host_disposed'
  ): Promise<void> {
    if (SystemMediaBridge.sharedSession === null) {
      return Promise.resolve();
    }
    return SystemMediaBridge.enqueueSessionOp(async () => {
      const s: avSession.AVSession | null = SystemMediaBridge.sharedSession;
      if (s === null) {
        return;
      }
      const decision: IdleSessionTeardownDecision = decideIdleSessionTeardown({
        hasSharedSession: true,
        hasActiveOwner: SystemMediaBridge.hasLiveActiveOwner(),
        hasLiveBackgroundOwner: SystemMediaBridge.hasLiveBackgroundOwner(),
        hasExternalKeepAlive: SystemMediaBridge.hasExternalKeepAlive(),
        callerMatchesSessionOwner: SystemMediaBridge.sharedSessionOwner === host ||
          SystemMediaBridge.sharedSessionOwner === null,
        reason: reason,
        appInBackground: SystemMediaBridge.appInBackground
      });
      if (decision.mode === 'keep') {
        return;
      }
      if (decision.mode === 'destroy_now') {
        SystemMediaBridge.clearIdleDestroyTimer();
        SystemMediaBridge.clearSharedSessionRefs();
        await SystemMediaBridge.detachAndDestroySession(s, reason);
        return;
      }
      if (decision.mode === 'schedule_destroy') {
        try {
          await s.setAVPlaybackState({
            state: avSession.PlaybackState.PLAYBACK_STATE_STOP,
            position: { elapsedTime: 0, updateTime: Date.now() },
            speed: 1.0
          });
        } catch (_st) {
        }
      } else {
        await SystemMediaBridge.writePlaybackState(s, false, host.getBestResumePosMs(), host.getCurrentSpeed());
      }
      try {
        await s.setBackgroundPlayMode(avSession.BackgroundPlayMode.DISABLE_BACKGROUND_PLAY);
        SystemMediaBridge.sharedSessionBgMode = 0;
      } catch (_bm) {
        SystemMediaBridge.sharedSessionBgMode = -1;
      }
      if (SystemMediaBridge.sharedSessionActivated) {
        try {
          await s.deactivate();
        } catch (_de) {
        }
        SystemMediaBridge.sharedSessionActivated = false;
      }
      SystemMediaBridge.sharedSessionOwner = null;
      if (decision.mode === 'schedule_destroy') {
        SystemMediaBridge.scheduleIdleSessionDestroy(decision.delayMs, reason);
      }
    });
  }

  /** 应用退后台或系统投播断开且无活跃播放时立即彻底销毁残留 AVSession，杜绝通知中心/锁屏残留已退出视频卡片 */
  static releaseSessionIfIdle(reason: SessionReleaseReason = 'app_background_idle'): Promise<void> {
    if (reason === 'app_background_idle' || reason === 'cast_ended_idle' || reason === 'ability_destroy') {
      SystemMediaBridge.clearIdleDestroyTimer();
    }
    if (SystemMediaBridge.sharedSession === null) {
      return Promise.resolve();
    }
    return SystemMediaBridge.enqueueSessionOp(async () => {
      const s: avSession.AVSession | null = SystemMediaBridge.sharedSession;
      if (s === null) {
        return;
      }
      const decision: IdleSessionTeardownDecision = decideIdleSessionTeardown({
        hasSharedSession: true,
        hasActiveOwner: SystemMediaBridge.hasLiveActiveOwner(),
        hasLiveBackgroundOwner: SystemMediaBridge.hasLiveBackgroundOwner(),
        hasExternalKeepAlive: SystemMediaBridge.hasExternalKeepAlive(),
        callerMatchesSessionOwner: true,
        reason: reason,
        appInBackground: SystemMediaBridge.appInBackground
      });
      if (decision.mode === 'destroy_now') {
        SystemMediaBridge.clearIdleDestroyTimer();
        SystemMediaBridge.clearSharedSessionRefs();
        await SystemMediaBridge.detachAndDestroySession(s, reason);
      } else if (decision.mode === 'schedule_destroy') {
        SystemMediaBridge.scheduleIdleSessionDestroy(decision.delayMs, reason);
      }
    });
  }

  static async ensureSession(host: SystemMediaHost, requireVideoForCast: boolean = false): Promise<void> {
    if (host.isDisposed() || !host.isAvSessionEnabled()) {
      return;
    }
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      return;
    }
    SystemMediaBridge.clearIdleDestroyTimer();
    const ticket: number = ++SystemMediaBridge.ensureSessionTicket;
    await SystemMediaBridge.enqueueSessionOp(async () => {
      if (host.isDisposed() || !host.isAvSessionEnabled()) {
        return;
      }
      SystemMediaBridge.clearIdleDestroyTimer();
      if (!requireVideoForCast && ticket !== SystemMediaBridge.ensureSessionTicket &&
        SystemMediaBridge.sharedSession !== null && SystemMediaBridge.sharedSessionActivated &&
        SystemMediaBridge.sharedSessionOwner === host) {
        return;
      }
      const active: SystemMediaHost | null = SystemMediaBridge.activeOwnerProvider();
      if (active !== null && active !== host) {
        return;
      }
      try {
        // 打开系统视频投播面板时，若此前因后台保活降级过 audio 会话，需恢复为 video 会话，避免 AVCastPicker(sessionType='video') 设备列表为空
        if (SystemMediaBridge.sharedSession !== null && shouldRebuildSessionForCast(
          requireVideoForCast, host.isRemoteCastActive(), SystemMediaBridge.sharedSessionType as ('audio' | 'video')
        )) {
          const oldSess: avSession.AVSession = SystemMediaBridge.sharedSession;
          SystemMediaBridge.clearSharedSessionRefs();
          await SystemMediaBridge.detachAndDestroySession(oldSess, 'rebuild_cast_video');
        }
        if (SystemMediaBridge.sharedSession === null) {
          const initType: 'audio' | 'video' = decideAvSessionInitType(
            requireVideoForCast,
            host.isPureAudioStream(),
            SystemMediaBridge.bgPlayModeUnsupported,
            host.canPlayInBackground(),
            host.isRemoteCastActive()
          );
          await SystemMediaBridge.createOrAdoptSharedSession(ctx, initType);
        } else if (!requireVideoForCast && !host.isRemoteCastActive() && host.isPureAudioStream() &&
          SystemMediaBridge.sharedSessionType === 'video') {
          await SystemMediaBridge.fallbackSessionToAudioMode(host, false);
        }
        if (host.isDisposed() || !host.isAvSessionEnabled() || SystemMediaBridge.sharedSession === null) {
          if (SystemMediaBridge.sharedSession !== null && SystemMediaBridge.sharedSessionOwner === null &&
            !SystemMediaBridge.hasLiveActiveOwner() && !SystemMediaBridge.hasLiveBackgroundOwner() &&
            !SystemMediaBridge.hasExternalKeepAlive()) {
            const orphanSess: avSession.AVSession = SystemMediaBridge.sharedSession;
            SystemMediaBridge.clearSharedSessionRefs();
            await SystemMediaBridge.detachAndDestroySession(orphanSess, 'ensure_aborted_orphan');
          }
          return;
        }
        const ownerSwitched: boolean = SystemMediaBridge.sharedSessionOwner !== host;
        SystemMediaBridge.sharedSessionOwner = host;
        let preModeOk: boolean = false;
        if (!SystemMediaBridge.sharedSessionActivated) {
          preModeOk = await SystemMediaBridge.applyBackgroundMode(host, SystemMediaBridge.sharedSession);
          await SystemMediaBridge.applyCommandSupport(host, SystemMediaBridge.sharedSession);
          if (ownerSwitched || host.isMetadataDirty()) {
            await SystemMediaBridge.writeMetadata(host, SystemMediaBridge.sharedSession);
          }
          await SystemMediaBridge.sharedSession.activate();
          SystemMediaBridge.sharedSessionActivated = true;
        }
        if (SystemMediaBridge.sharedSessionActivated && !SystemMediaBridge.sharedSessionCastExtrasSet) {
          try {
            await SystemMediaBridge.sharedSession.setExtras({ 'requireAbilityList': ['url-cast'] });
            SystemMediaBridge.sharedSessionCastExtrasSet = true;
          } catch (exErr) {
            DiagLog.record('AVS', 'setExtras url-cast err=' + String(exErr));
          }
        }
        const modeOk: boolean = preModeOk ? true : await SystemMediaBridge.applyBackgroundMode(host, SystemMediaBridge.sharedSession);
        if (!modeOk && shouldDowngradeSessionToAudio(
          requireVideoForCast, host.isRemoteCastActive(), host.canPlayInBackground(), SystemMediaBridge.sharedSessionType as ('audio' | 'video')
        )) {
          await SystemMediaBridge.fallbackSessionToAudioMode(host, true);
        }
        const activeSess: avSession.AVSession | null = SystemMediaBridge.sharedSession;
        if (activeSess !== null && host.isAvSessionEnabled() && !host.isDisposed()) {
          await SystemMediaBridge.applyCommandSupport(host, activeSess);
          if (ownerSwitched || host.isMetadataDirty()) {
            await SystemMediaBridge.writeMetadata(host, activeSess);
          }
          await SystemMediaBridge.writePlaybackState(
            activeSess,
            host.getNativePlayingNow(),
            host.getBestResumePosMs(),
            host.getCurrentSpeed()
          );
        }
      } catch (e) {
        DiagLog.record('AVS', 'ensureAvSession err=' + String(e));
      }
    });
  }

  static syncPlaybackState(host: SystemMediaHost, playing: boolean, positionMs: number): Promise<void> {
    if (host.isDisposed() || !host.isAvSessionEnabled()) {
      return Promise.resolve();
    }
    const speedSnap: number = host.getCurrentSpeed();
    return SystemMediaBridge.enqueueSessionOp(async () => {
      const s: avSession.AVSession | null = SystemMediaBridge.sharedSession;
      if (host.isDisposed() || !host.isAvSessionEnabled() || s === null) {
        return;
      }
      const active: SystemMediaHost | null = SystemMediaBridge.activeOwnerProvider();
      if (active !== null && active !== host) {
        return;
      }
      if (playing && !SystemMediaBridge.sharedSessionActivated) {
        SystemMediaBridge.clearIdleDestroyTimer();
        try {
          await s.activate();
          SystemMediaBridge.sharedSessionActivated = true;
        } catch (_ae) {
        }
      }
      await SystemMediaBridge.writePlaybackState(s, playing, positionMs, speedSnap);
    });
  }
}
