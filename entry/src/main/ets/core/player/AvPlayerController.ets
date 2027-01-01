import { media } from '@kit.MediaKit';
import { audio } from '@kit.AudioKit';
import { avSession } from '@kit.AVSessionKit';
import { fileIo } from '@kit.CoreFileKit';
import { NodeController, PiPWindow } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppCtx } from '../../common/AppCtx';
import { DiagLog } from '../../common/DiagLog';
import { SafeArea } from '../../common/SafeArea';
import {
  AVPLAYER_WARM_POOL_RETRY_MS,
  shouldDeferAvPlayerWarmPool
} from '../../common/ScrollPerfRules';
import { StorageKeys } from '../../common/StorageKeys';
import { PlayStreamBundle, VideoStreamTrack } from '../../common/Types';
import { isHdrTrackMetadata } from './VideoColorRules';
import { isDolbyVisionQuality, isDolbyVisionTrack, isHdrTrack } from '../api/BiliVideoApi';
import {
  AV_BG_PLAY_POLICY_BG_LISTEN_MANUAL,
  AV_BG_PLAY_POLICY_DEFAULT,
  AV_BG_PLAY_POLICY_STRICT_BG_PLAY,
  AvBgPlayPolicy,
  playerResolveControllerCanPlayInBackground,
  playerShouldFallbackPipTimeoutToBgListen,
  playerShouldGrantManualBgListenOnSessionPlay
} from '../../feature/player/PlayerAudioModeRules';
import {
  liveResolveEffectiveAutoBgListen,
  liveResolveEffectiveBgPlay
} from '../../feature/live/LiveBgListenRules';
import { shouldRebindPipControllerForCustomUi } from '../danmaku/PipDanmakuRules';
import { shouldCancelOrphanDashSession } from '../../feature/player/PlayerHistorySwitchPolicy';
import { BILI_REFERER, BILI_WEB_UA } from '../net/BiliHttp';
import { NetUtil } from '../net/NetUtil';
import { AppSettings, PrefsStore } from '../storage/PrefsStore';
import { reconcileResumeWithActualDuration } from '../storage/WatchProgressHelper';
import { LocalMpdServer } from './DashMpdBuilder';
import {
  buildPureAudioCandidateQueue,
  isMediaUrlLikelyExpired,
  PureAudioCandidate,
  shouldRebuildPlayerForPureAudioSwitch,
  shouldRefreshStreamFromApiOnRecover
} from './AudioResumeRules';
import {
  DOLBY_VISION_MODE_COMPAT,
  isDolbyVisionTrackPlayable,
  needsDolbyVisionBaseLayerNormalize
} from './DolbyVisionPolicy';
import {
  DashBufferStrategy,
  resolveDashPlaybackBufferStrategy,
  shouldExtendMidStallGraceForProxy,
  shouldPenalizeCdnOnProxyError
} from './DashStreamCachePolicy';
import {
  buildLocalFdUrl,
  isLocalMediaSource,
  normalizeLocalFilePath,
  shouldAllowLocalPlaybackRecoverySkipApi
} from './OfflinePlaybackRules';
import {
  isAvStateReadyForLoudnessGain,
  LiveAudioLoudnessController,
  shouldApplyLoudnessGainUpdate
} from './LiveAudioLoudnessRules';
import {
  LivePlaybackStrategyPlan,
  resolveLivePlaybackStrategy,
  resolveLivePrepareWatchdogMs
} from './LiveStreamStrategyRules';
import { PitchAudioSidecar, PitchSidecarSyncContext } from './PitchAudioSidecar';
import { computeEffectiveAvVolume, resolveDirectFallbackAudioUrl } from './PitchAudioSyncRules';
import { SleepTimerManager } from './SleepTimerManager';
import {
  AVPLAYER_HDR_MODE_HDR,
  AVPLAYER_HDR_MODE_SDR,
  AVPLAYER_HDR_MODE_VIRGIN,
  canReusePooledAvPlayerForTarget,
  computeVideoRenderBox,
  evaluatePrematureCompletedState,
  isSeekPositionWithinLandedWindow,
  LONG_PRESS_BOOST_RELEASE_GRACE_MS,
  PlaybackTransport,
  resolvePlayerSeekPrecisionMode,
  sanitizeStartupStartPosMs,
  shouldAllowStutterDowngradeNow,
  shouldApplyNativeSpeedOnPrepare,
  shouldClearSeekPendingOnTimeAdvance,
  shouldDropStartupSeekNearEnd,
  shouldIgnoreSuddenEofTimeJump,
  shouldRebuildAvPlayerAfterResets,
  shouldRebuildAvPlayerForHdrTransition,
  shouldRebuildAvPlayerForLiveStream,
  shouldRecycleAvPlayerToPool,
  shouldRetryDirtySpeedResetOnTimeout,
  shouldSuppressTimeUpdateDuringSeek,
  shouldSyncNativeSpeedOnResume,
  VideoRenderBox
} from './PlaybackTransport';
import {
  decidePauseAction,
  PAUSE_VERIFY_WATCHDOG_MS,
  PauseNativeAction,
  PendingPlayPauseIntent,
  PLAY_PAUSE_INTENT_TIMEOUT_MS,
  PlayPauseReconcileAction,
  reconcilePlayPauseStateChange,
  resolveEffectiveToggleAction,
  resolveEffectiveUiPlaying,
  resolveFastPositionMs,
  shouldEmitOptimisticPause,
  shouldEmitOptimisticPlay,
  shouldSyncPlayingOnFirstFrame
} from './PlayPauseTransition';
import {
  decideForegroundReturn,
  ForegroundReturnDecision,
  isSameMediaMetadata,
  resolveAvSessionSkipIntervalMs,
  SessionReleaseReason,
  SystemMediaBridge,
  SystemMediaHost
} from './SystemMediaBridge';
import {
  isSystemPipLiveOrTransitioningState,
  resolveSystemPipTeardownMode,
  resolveSystemPipTemplateSpec,
  shouldPausePlaybackOnSystemPipStopped,
  shouldRebindSystemPipController,
  shouldRetryStopPipAfterStartError,
  shouldWaitForPipStoppedSignal,
  SYSTEM_PIP_STATE_ABOUT_TO_RESTORE,
  SYSTEM_PIP_STATE_ABOUT_TO_START,
  SYSTEM_PIP_STATE_ABOUT_TO_STOP,
  SYSTEM_PIP_STATE_IDLE,
  SYSTEM_PIP_STATE_STARTED,
  SYSTEM_PIP_STATE_STOPPED,
  SYSTEM_PIP_STOP_RETRY_WAIT_MS,
  SYSTEM_PIP_STOP_SETTLE_WAIT_MS,
  SystemPipTeardownMode,
  SystemPipTemplateSpec
} from './SystemPipLifecycleRules';

import {
  resolveShowFirstFrameOnPrepare
} from '../../feature/player/PlayerCoverDisplayPolicy';

export { computeVideoRenderBox, resolveEffectiveVideoAspectMode, VideoRenderBox } from './PlaybackTransport';

export interface PlayerCallbacks {
  onStateChange: (state: string) => void;
  onTimeUpdate: (timeMs: number) => void;
  onDuration: (durationMs: number) => void;
  onBuffering: (isBuffering: boolean) => void;
  onCompleted: () => void;
  onError: (msg: string) => void;
  onFirstFrame?: () => void;
  onSeekDone?: (landedMs: number) => void;
  onStutterDowngrade?: () => void;
  onVideoSize?: (width: number, height: number) => void;
  onQualityChanged?: (qn: number, label: string) => void;
  onHdrStateChange?: (isHdr: boolean) => void;
  onLiveLoudnessGainChange?: (gainDb: number) => void;
  onCastDeviceChange?: (state: avSession.ConnectionState, device: avSession.OutputDeviceInfo) => void;
  onRefreshStream?: (resumeMs: number) => Promise<boolean>;
  onPlayNext?: () => void;
  onPlayPrevious?: () => void;
  onFastForward?: (deltaMs: number) => void;
  onRewind?: (deltaMs: number) => void;
  onExternalSeek?: (targetMs: number) => void;
}

interface PooledAvPlayerLease {
  player: media.AVPlayer;
  lastHdrMode: number;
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
export class AvPlayerController implements SystemMediaHost {
  // 全局单活音视频播放互斥锁：任意新视频起播时瞬间静音并暂停旧实例，彻底杜绝双视频同时发声
  private static activeOwner: AvPlayerController | null = null;
  // 进程级单活自动画中画控制器跟踪：确保同一时刻至多 1 个 PiPController 处于 autoStart 登记态，避免多实例残留或重复 setAutoStartEnabled(true) 触发 WMS 脱钩
  private static activeAutoPipCtrl: PiPWindow.PiPController | null = null;
  private static activeAutoPipOwner: AvPlayerController | null = null;
  private static avSessionAssetSeq: number = 0;
  // 全局预热 AVPlayer 实例池：复用已创建并 reset 的原生播放器，省去每次进页 ~120ms createAVPlayer 冷启动开销
  private static pooledPlayer: media.AVPlayer | null = null;
  private static pooledPlayerLastHdr: number = AVPLAYER_HDR_MODE_VIRGIN;
  private static poolWarming: boolean = false;
  private static warmPoolBusyChecker: (() => boolean) | null = null;
  private static warmPoolRetryTimer: number = -1;
  private static warmPoolDeferCount: number = 0;
  private static appInBackground: boolean = false;
  private static bridgeBound: boolean = false;
  private static audioFocusClaimListener: ((nextOwner: AvPlayerController, prevOwner: AvPlayerController | null) => void) | null = null;

  /** 注册全局播放焦点接管监听（供全局音频引擎在任意新视频/直播/Story 真正起播时同步打断并替换后台听会话，#831） */
  static setAudioFocusClaimListener(
    listener: ((nextOwner: AvPlayerController, prevOwner: AvPlayerController | null) => void) | null
  ): void {
    AvPlayerController.audioFocusClaimListener = listener;
  }

  private static ensureBridgeBound(): void {
    if (!AvPlayerController.bridgeBound) {
      AvPlayerController.bridgeBound = true;
      SystemMediaBridge.bindActiveOwnerProvider(() => AvPlayerController.activeOwner);
    }
  }

  /** 为独立音频模式切歌续播延长后台长时任务保活窗口，避免后台异步拉流间隙被系统冻结 */
  static extendBackgroundSwitchGrace(graceMs: number = 6500): void {
    AvPlayerController.ensureBridgeBound();
    SystemMediaBridge.extendBackgroundSwitchGrace(graceMs);
  }

  private static acquireBackgroundTask(forceRefresh: boolean = false): Promise<boolean> {
    AvPlayerController.ensureBridgeBound();
    return SystemMediaBridge.acquireBackgroundTask(forceRefresh);
  }

  private static releaseBackgroundTask(immediate: boolean = true): void {
    AvPlayerController.ensureBridgeBound();
    SystemMediaBridge.releaseBackgroundTask(immediate);
  }

  private static scheduleReleaseBackgroundTask(delayMs: number = 2500): void {
    AvPlayerController.ensureBridgeBound();
    SystemMediaBridge.scheduleReleaseBackgroundTask(delayMs);
  }

  /** 判断指定控制器是否仍为当前活跃或 AVSession 持有者（防止失活页退后台误干扰其他活跃音频引擎） */
  static isActiveOrSessionOwner(ctrl: AvPlayerController | null): boolean {
    if (ctrl === null || ctrl.disposed) {
      return false;
    }
    if (AvPlayerController.activeOwner === ctrl) {
      return true;
    }
    return AvPlayerController.activeOwner === null && SystemMediaBridge.getSharedSessionOwner() === ctrl;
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

  /** 设置页切换「后台播放 / 直播后台播放 / 后台听」开关时立即同步当前活跃播放器的 AVSession 后台模式与长时任务 */
  static syncBackgroundPlaySetting(): void {
    const owner: AvPlayerController | null = AvPlayerController.activeOwner;
    if (owner === null || owner.disposed || !owner.avSessionEnabled) {
      const cfgNow: AppSettings = PrefsStore.settings();
      if (!cfgNow.bgPlay && !cfgNow.liveBgPlay) {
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
      } else if (SystemMediaBridge.getSharedSession() !== null) {
        void owner.syncAvSessionBackgroundMode();
      }
    } else {
      if (SystemMediaBridge.getSharedSession() !== null) {
        void owner.syncAvSessionBackgroundMode();
      }
      AvPlayerController.releaseBackgroundTask(true);
    }
  }

  /** 设置页切换「直播音量增强」策略时立即同步当前活跃直播播放器（覆盖直播间、应用内小窗与独立听直播） */
  static syncLiveAudioBoostSetting(): void {
    const owner: AvPlayerController | null = AvPlayerController.activeOwner;
    if (owner !== null && !owner.disposed) {
      owner.syncLiveAudioBoostFromPrefs();
    }
  }

  /** 由 EntryAbility.onWillBackground / onBackground / onForeground / windowStageEvent 统一通知应用前后台切换（幂等防抖） */
  static notifyAppBackground(inBg: boolean): void {
    AvPlayerController.ensureBridgeBound();
    const wasInBg: boolean = AvPlayerController.appInBackground;
    AvPlayerController.appInBackground = inBg;
    AppStorage.setOrCreate(StorageKeys.APP_IN_BACKGROUND, inBg);
    SystemMediaBridge.setAppInBackground(inBg);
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
        void SystemMediaBridge.releaseSessionIfIdle('app_background_idle');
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
    SystemMediaBridge.teardownAll();
  }

  /** 新播放页 / 直播间 / Story 进场时立即 0ms 静音暂停仍在后台（如跳页保持播放）运行的旧活跃播放器 */
  static silenceActiveOwnerOnNewPlayerEntry(keepCtrl: AvPlayerController | null = null): void {
    const prev: AvPlayerController | null = AvPlayerController.activeOwner;
    if (prev !== null && prev !== keepCtrl && !prev.disposed) {
      if (prev.hasLiveOrTransitioningPiP()) {
        void prev.stopPiP('new_player_entry');
      }
      prev.silenceAndPauseNow(false);
    }
  }

  /** 供全站睡眠定时到期调用：暂停当前活跃 AVPlayer 实例（含后台播放兜底）并释放后台保活任务 */
  static pauseActivePlayback(): boolean {
    const owner: AvPlayerController | null = AvPlayerController.activeOwner;
    if (owner === null || owner.disposed) {
      return false;
    }
    const st: string = owner.getState();
    const activePlayback: boolean = st === 'playing' || owner.autoPlayNextPrepare;
    if (!activePlayback) {
      return false;
    }
    owner.pause();
    AvPlayerController.scheduleReleaseBackgroundTask(1200);
    return true;
  }

  static isProxyDashPreferred(): boolean {
    return true;
  }

  static setWarmPoolBusyChecker(checker: (() => boolean) | null): void {
    AvPlayerController.warmPoolBusyChecker = checker;
    if (checker === null && AvPlayerController.warmPoolRetryTimer >= 0) {
      clearTimeout(AvPlayerController.warmPoolRetryTimer);
      AvPlayerController.warmPoolRetryTimer = -1;
      AvPlayerController.warmPoolDeferCount = 0;
    }
  }

  private static isUiBusyForWarmPool(): boolean {
    if (AvPlayerController.warmPoolBusyChecker === null) {
      return false;
    }
    try {
      return AvPlayerController.warmPoolBusyChecker();
    } catch (_e) {
      return false;
    }
  }

  static warmPool(): void {
    void LocalMpdServer.shared().warmUp();
    if (AvPlayerController.pooledPlayer !== null || AvPlayerController.poolWarming) {
      return;
    }
    if (shouldDeferAvPlayerWarmPool(AvPlayerController.isUiBusyForWarmPool(), AvPlayerController.warmPoolDeferCount)) {
      if (AvPlayerController.warmPoolRetryTimer < 0) {
        AvPlayerController.warmPoolDeferCount += 1;
        AvPlayerController.warmPoolRetryTimer = setTimeout(() => {
          AvPlayerController.warmPoolRetryTimer = -1;
          AvPlayerController.warmPool();
        }, AVPLAYER_WARM_POOL_RETRY_MS);
      }
      return;
    }
    if (AvPlayerController.warmPoolRetryTimer >= 0) {
      clearTimeout(AvPlayerController.warmPoolRetryTimer);
      AvPlayerController.warmPoolRetryTimer = -1;
    }
    AvPlayerController.warmPoolDeferCount = 0;
    AvPlayerController.poolWarming = true;
    void media.createAVPlayer().then((av: media.AVPlayer) => {
      if (AvPlayerController.pooledPlayer === null) {
        AvPlayerController.pooledPlayer = av;
        AvPlayerController.pooledPlayerLastHdr = AVPLAYER_HDR_MODE_VIRGIN;
      } else {
        void av.release().catch(() => {});
      }
    }).catch(() => {}).finally(() => {
      AvPlayerController.poolWarming = false;
    });
  }

  private static async takePooledOrCreate(requireVirginForHdr: boolean = false): Promise<PooledAvPlayerLease> {
    let av: media.AVPlayer | null = AvPlayerController.pooledPlayer;
    if (av !== null) {
      const pooledMode: number = AvPlayerController.pooledPlayerLastHdr;
      if (!canReusePooledAvPlayerForTarget(pooledMode, requireVirginForHdr)) {
        const fresh: media.AVPlayer = await media.createAVPlayer();
        return { player: fresh, lastHdrMode: AVPLAYER_HDR_MODE_VIRGIN };
      }
      AvPlayerController.pooledPlayer = null;
      AvPlayerController.pooledPlayerLastHdr = AVPLAYER_HDR_MODE_VIRGIN;
      let st: string = '';
      try {
        st = av.state;
      } catch (_e) {
      }
      if (st === 'idle') {
        return { player: av, lastHdrMode: pooledMode };
      }
      void av.release().catch(() => {});
    }
    const created: media.AVPlayer = await media.createAVPlayer();
    return { player: created, lastHdrMode: AVPLAYER_HDR_MODE_VIRGIN };
  }

  private player: media.AVPlayer | null = null;
  private playerLastHdrMode: number = AVPLAYER_HDR_MODE_VIRGIN;
  private reuseResetCount: number = 0;
  private pendingOldRelease: Promise<void> | null = null;
  private createPromise: Promise<void> | null = null;
  private pipCtrl: PiPWindow.PiPController | null = null;
  private pipActive: boolean = false;
  private pipAutoStartArmed: boolean = false;
  private pipAutoStartDesired: boolean = false;
  private pipAutoStartWrittenTrue: boolean = false;
  private pipRestoring: boolean = false;
  private pipStopping: boolean = false;
  private pipLifecycleState: number = SYSTEM_PIP_STATE_IDLE;
  private pipStopPromise: Promise<void> | null = null;
  private pipStopWaiters: Array<() => void> = [];
  private pipComponentController: XComponentController | null = null;
  private pipNavigationId: string = '';
  private pipTemplateLiveMode: boolean = false;
  private pipCustomUiController: NodeController | null = null;
  private pipInitPromise: Promise<PiPWindow.PiPController | null> | null = null;
  private pipEpoch: number = 0;
  private pipFallbackPauseTimer: number = -1;
  private pipStateListener: ((active: boolean, reason: string) => void) | null = null;
  private pipVisibilityListener: ((visible: boolean) => void) | null = null;
  private pipAutoFallbackListener: (() => boolean) | null = null;
  private manualBgListenResumeListener: (() => boolean) | null = null;
  private bgManualListenGranted: boolean = false;
  private bgManualListenEpoch: number = 0;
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
  private bgPlayPolicy: AvBgPlayPolicy = AV_BG_PLAY_POLICY_DEFAULT;
  private pausedByAudioInterrupt: boolean = false;
  private userPausedIntent: boolean = false;
  private pendingPlayPauseIntent: PendingPlayPauseIntent = '';
  private pendingPlayPauseSeq: number = 0;
  private pendingPlayPauseTs: number = 0;
  private pendingPlayReissueCount: number = 0;
  private pendingPlayReconcileTimer: number = -1;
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
  private pauseVerifyTimer: number = -1;
  private recoverStartedTs: number = 0;
  private metadataAssetId: string = 'balabala_0';
  private metadataDirty: boolean = true;
  private sessionEnsuredForGen: number = 0;
  private pendingSeekMs: number = 0;
  private pendingSeekIsAutoResume: boolean = false;
  private nextStartAutoResume: boolean = false;
  private awaitingInitialSeekPlay: boolean = false;
  private initialSeekTargetMs: number = 0;
  private initialSeekPlayTimer: number = -1;
  private postPlayVerifySeekMs: number = 0;
  private currentSpeed: number = 1.0;
  private appliedNativeSpeedEnum: number = -1;
  private nativePlayerSpeedDirty: boolean = false;
  private nativePlayerEverNonDefaultSpeed: boolean = false;
  private postResetDirtySpeedPending: boolean = false;
  private speedResetRetryCount: number = 0;
  private speedChangePending: boolean = false;
  private pendingNativeSpeed: number = -1;
  private speedDoneGuardTimer: number = -1;
  private avSessionSpeedSyncTimer: number = -1;
  private longPressBoostActive: boolean = false;
  private longPressBoostReleaseGraceUntilTs: number = 0;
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
  private pureAudioFallbackQueue: PureAudioCandidate[] = [];
  private activeSourceFetchedAtMs: number = 0;
  private fallbackStage: number = 0; // 0=主链路, 1=已试反代DASH, 2=已试HDR/编码降级DASH, 3=已试Direct-MP4
  private currentDashMode: string = ''; // 'direct' | 'proxy' | 'mp4' | 'live' | 'local'
  private activeDashSid: number = 0;
  private activeLocalFd: number = -1;
  private activePrimaryVideoUrl: string = '';
  private activeDirectFailedBeforeFrame: boolean = false;
  private firstFrameEmitted: boolean = false;
  private loadStartTs: number = 0;
  private startupWatchdogTimer: number = -1;
  private deferredSessionTimer: number = -1;
  private metadataSyncTimer: number = -1;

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
  private readonly loudnessCtrl: LiveAudioLoudnessController = new LiveAudioLoudnessController();
  private amplitudeSubAttached: boolean = false;
  private nativePlayerLoudnessDirty: boolean = false;
  private pitchSidecar: PitchAudioSidecar;
  private callbacks: PlayerCallbacks;

  constructor(callbacks: PlayerCallbacks) {
    AvPlayerController.ensureBridgeBound();
    this.callbacks = callbacks;
    this.pitchSidecar = new PitchAudioSidecar((_ownsAudio: boolean) => {
      if (this.player !== null && !this.disposed) {
        this.applyAvOutputVolume(this.player);
      }
    });
  }

  private applyAvOutputVolume(av: media.AVPlayer): void {
    const targetVol: number = computeEffectiveAvVolume(this.currentVolume, this.pitchSidecar.isAudibleOwner());
    try {
      av.setVolume(targetVol);
    } catch (_ve) {
    }
  }

  private notifyLiveLoudnessGain(gainDb: number): void {
    if (this.callbacks.onLiveLoudnessGainChange !== undefined) {
      this.callbacks.onLiveLoudnessGainChange(gainDb);
    }
  }

  private syncAmplitudeSubscription(av: media.AVPlayer | null): void {
    if (av === null) {
      this.amplitudeSubAttached = false;
      return;
    }
    const wantSub: boolean = !this.disposed && this.loudnessCtrl.shouldObserveAmplitude();
    if (wantSub === this.amplitudeSubAttached) {
      return;
    }
    if (wantSub) {
      try {
        av.on('amplitudeUpdate', (amps: Array<number>) => {
          if (!this.isCurrentEventSource(av) || !this.liveStreamMode) {
            return;
          }
          const nextDb: number | null = this.loudnessCtrl.onAmplitudeSample(amps);
          if (nextDb !== null) {
            this.applyAvLoudnessGain(av, false);
          }
        });
        this.amplitudeSubAttached = true;
      } catch (_ae) {
        this.amplitudeSubAttached = false;
      }
    } else {
      try {
        av.off('amplitudeUpdate');
      } catch (_oe) {
      }
      this.amplitudeSubAttached = false;
    }
  }

  private applyAvLoudnessGain(av: media.AVPlayer, force: boolean = false): void {
    const st: string = this.getNativeState(av);
    if (!isAvStateReadyForLoudnessGain(st)) {
      return;
    }
    const targetDb: number = this.liveStreamMode ? this.loudnessCtrl.getTargetGainDb() : 0.0;
    const prevApplied: number = this.loudnessCtrl.getAppliedGainDb();
    if (!force && !shouldApplyLoudnessGainUpdate(targetDb, prevApplied)) {
      return;
    }
    if (!this.liveStreamMode && targetDb === 0.0 && prevApplied === 0.0 && !this.nativePlayerLoudnessDirty) {
      return;
    }
    const genSnap: number = this.loadGen;
    this.loudnessCtrl.markApplied(targetDb);
    if (targetDb > 0.0) {
      this.nativePlayerLoudnessDirty = true;
    }
    this.notifyLiveLoudnessGain(targetDb);
    try {
      av.setLoudnessGain(targetDb).then(() => {
        if (!this.disposed && this.player === av && this.loadGen === genSnap) {
          DiagLog.record('AUDIO', 'setLoudnessGain ok live=' + (this.liveStreamMode ? '1' : '0') + ' db=' + targetDb.toFixed(1));
        }
      }).catch((err: BusinessError) => {
        if (!this.disposed && this.player === av && this.loadGen === genSnap &&
          Math.abs(this.loudnessCtrl.getAppliedGainDb() - targetDb) < 0.05) {
          this.loudnessCtrl.markApplied(prevApplied);
        }
        DiagLog.record('AUDIO', 'setLoudnessGain err=' + String(err.code) + ' ' + err.message);
      });
    } catch (_le) {
      this.loudnessCtrl.markApplied(prevApplied);
    }
  }

  private buildPitchAudioSyncContext(knownNativeState?: string): PitchSidecarSyncContext {
    const nativeSt: string = knownNativeState !== undefined && knownNativeState !== ''
      ? knownNativeState
      : (this.player !== null ? this.getNativeState(this.player) : this.currentState);
    const directUrl: string = resolveDirectFallbackAudioUrl(
      this.liveStreamMode,
      this.activeSourceDirectUrl,
      this.activePrimaryVideoUrl
    );
    const backupUrls: string[] = [];
    if (this.activeSourceAudio !== null && this.activeSourceAudio.backupUrls.length > 0) {
      for (let i = 0; i < this.activeSourceAudio.backupUrls.length; i++) {
        const bu: string = this.activeSourceAudio.backupUrls[i];
        if (bu !== '') {
          backupUrls.push(bu);
        }
      }
    } else if (this.activeSourceFallbackDirectUrl !== '' && this.activeSourceFallbackDirectUrl !== directUrl) {
      backupUrls.push(this.activeSourceFallbackDirectUrl);
    }
    return {
      sourceKey: String(this.loadGen) + ':' + String(this.attemptGen),
      disposed: this.disposed,
      liveStreamMode: this.liveStreamMode,
      remoteCastActive: this.remoteCastActive,
      pureAudioStream: this.pureAudioStream,
      speed: this.currentSpeed,
      volume: this.currentVolume,
      nativeState: nativeSt,
      isBuffering: this.isBufferingNow,
      userPausedIntent: this.userPausedIntent,
      seekPending: this.seekPending,
      currentPosMs: this.getBestResumePosMs(),
      activeDashSid: this.activeDashSid,
      directAudioUrl: directUrl,
      directBackupUrls: backupUrls,
      directMimeType: this.activeSourceAudio !== null && this.activeSourceAudio.mimeType !== ''
        ? this.activeSourceAudio.mimeType
        : 'audio/mp4'
    };
  }

  private syncPitchAudioSidecar(knownNativeState?: string): void {
    this.pitchSidecar.syncState(this.buildPitchAudioSyncContext(knownNativeState));
  }

  /** 在用户打开倍速选择面板时提前热身保调侧路（以 1.0x 原速直通就绪），消除首次倍速切换时的冷启停顿与变调瞬变 */
  prewarmPitchAudio(): void {
    if (this.disposed || this.liveStreamMode || this.remoteCastActive || this.player === null) {
      return;
    }
    if (this.pitchSidecar.isOpenOrActive()) {
      return;
    }
    const nativeSt: string = this.getNativeState(this.player);
    if (nativeSt !== 'prepared' && nativeSt !== 'playing' && nativeSt !== 'paused') {
      return;
    }
    this.pitchSidecar.prewarm(this.buildPitchAudioSyncContext(nativeSt));
  }

  isDisposed(): boolean {
    return this.disposed;
  }

  hasNativePlayer(): boolean {
    return !this.disposed && this.player !== null;
  }

  isPureAudioStream(): boolean {
    return this.pureAudioStream;
  }

  /** 判断当前已装载的远程流 URL 是否已过期（跨天或长时暂停后避免在失效签名直链上死循环） */
  isActiveMediaSourceLikelyExpired(nowMs: number = Date.now()): boolean {
    if (this.disposed || this.liveStreamMode || this.currentDashMode === 'local') {
      return false;
    }
    const urlToCheck: string = this.activeSourceDirectUrl !== ''
      ? this.activeSourceDirectUrl
      : this.activePrimaryVideoUrl;
    return isMediaUrlLikelyExpired(urlToCheck, this.activeSourceFetchedAtMs, nowMs);
  }

  isAvSessionEnabled(): boolean {
    return this.avSessionEnabled;
  }

  isRemoteCastActive(): boolean {
    return this.remoteCastActive;
  }

  isAudioOnlyActive(): boolean {
    return this.audioOnlyActive;
  }

  /** 同步表面级纯音频模式（如直播间手动/自动「听直播」卸载视频画面但复用原流保活），确保后台播放仲裁、锁屏续播与 AVSession 行为一致 */
  setAudioOnlyActive(active: boolean): void {
    if (this.disposed) {
      return;
    }
    const next: boolean = active === true;
    if (this.audioOnlyActive === next) {
      return;
    }
    this.audioOnlyActive = next;
    if (next) {
      this.disarmAutoPiPNow(true);
    }
    if (SystemMediaBridge.getSharedSession() !== null && this.avSessionEnabled) {
      void this.syncAvSessionBackgroundMode();
    }
  }

  /** 后台纯音频切回前景有画面时：若需自动续播但新 Surface 尚未就绪，标记待恢复以便 XComponent.onLoad 到位后立即续播 */
  markPendingSurfaceRestoreIfNeeded(wantAutoPlay: boolean): void {
    if (this.disposed || !wantAutoPlay) {
      return;
    }
    const st: string = this.getState();
    if (st !== 'playing' && this.hasRecoverableSource()) {
      this.needsForegroundRecover = true;
    }
  }

  /** 预先标记当前控制器归属直播流，避免首帧拉流尚未落定前进入后台时误读点播开关 */
  setLiveStreamMode(isLive: boolean): void {
    this.liveStreamMode = isLive === true;
  }

  getLiveCandidates(): string[] {
    return this.liveCandidates.slice();
  }

  hasLiveMediaSource(): boolean {
    return this.liveCandidates.length > 0 || this.hasRecoverableSource();
  }

  /** 设置控制器后台播放授权策略（default / bg_listen_managed / bg_listen_manual / strict_bg_play） */
  setBackgroundPlayPolicy(policy: AvBgPlayPolicy): void {
    this.bgPlayPolicy = policy;
    if (policy !== AV_BG_PLAY_POLICY_BG_LISTEN_MANUAL) {
      this.bgManualListenGranted = false;
      this.bgManualListenEpoch = 0;
    }
  }

  getBackgroundPlayPolicy(): AvBgPlayPolicy {
    return this.bgPlayPolicy;
  }

  /** 当前后台周期是否已由用户通过系统播控中心/锁屏/耳机手动点播解锁后台听视频/听直播（#767） */
  isManualBgListenGranted(): boolean {
    return this.bgManualListenGranted && this.bgManualListenEpoch === this.bgEpoch && AvPlayerController.appInBackground;
  }

  setManualBgListenResumeListener(listener: (() => boolean) | null): void {
    this.manualBgListenResumeListener = listener;
  }

  /** 兼容接口：控制纯音频态是否严格仅服从总「后台播放」开关 */
  setBgPlayStrictlyFollowsPref(strict: boolean): void {
    this.bgPlayPolicy = strict ? AV_BG_PLAY_POLICY_STRICT_BG_PLAY : AV_BG_PLAY_POLICY_DEFAULT;
  }

  wasPlayingBeforeBackground(): boolean {
    return this.wasPlayingBeforeBg;
  }

  isBgInterruptedByAudioFocus(): boolean {
    return this.bgInterruptedByAudioFocus;
  }

  isPausedForBackgroundDisabled(): boolean {
    return this.pausedForBgDisabled;
  }

  isLiveStreamMode(): boolean {
    return this.liveStreamMode;
  }

  isAutoPlayNextPrepare(): boolean {
    return this.autoPlayNextPrepare;
  }

  getNativePlayingNow(): boolean {
    return this.player !== null ? this.getNativeState(this.player) === 'playing' : this.currentState === 'playing';
  }

  isUserPaused(): boolean {
    return this.userPausedIntent;
  }

  isPlayTransitionPending(): boolean {
    if (this.pendingPlayPauseIntent !== 'play' || this.pendingPlayPauseTs <= 0) {
      return false;
    }
    const age: number = Date.now() - this.pendingPlayPauseTs;
    return age >= 0 && age < PLAY_PAUSE_INTENT_TIMEOUT_MS;
  }

  /** 权威 UI 播放态判定（融合原生状态、用户暂停意图与异步 play/pause 过渡窗），供各播放页切回前台与按钮点击校准 */
  isEffectiveUiPlaying(): boolean {
    if (this.disposed) {
      return false;
    }
    const st: string = this.player !== null ? this.getNativeState(this.player) : this.currentState;
    const intentAgeMs: number = this.pendingPlayPauseTs > 0 ? Math.max(0, Date.now() - this.pendingPlayPauseTs) : -1;
    return resolveEffectiveUiPlaying(st, this.userPausedIntent, this.pendingPlayPauseIntent, intentAgeMs);
  }

  /** 主动将当前真实/权威播放态回推给 UI 回调与系统播控（供切回前台、页面 onShown 消除图标滞留） */
  reconcileUiStateNow(): void {
    if (this.disposed) {
      return;
    }
    const av: media.AVPlayer | null = this.player;
    const st: string = av !== null ? this.getNativeState(av) : this.currentState;
    const intentAgeMs: number = this.pendingPlayPauseTs > 0 ? Math.max(0, Date.now() - this.pendingPlayPauseTs) : -1;
    const effectivePlaying: boolean = resolveEffectiveUiPlaying(
      st,
      this.userPausedIntent,
      this.pendingPlayPauseIntent,
      intentAgeMs
    );
    if (this.userPausedIntent) {
      this.currentState = 'paused';
      this.callbacks.onBuffering(false);
      this.callbacks.onStateChange('paused');
      this.syncPipPlaybackStatus(false);
      if (av !== null && st === 'playing') {
        this.pitchSidecar.pauseImmediate();
        this.armPauseVerifyWatchdog(this.loadGen, this.attemptGen);
        void av.pause().catch(() => {
          if (!this.disposed && this.player === av && this.userPausedIntent) {
            this.pitchSidecar.pauseImmediate();
            this.needsRebuildOnPlay = this.hasRecoverableSource();
            try {
              av.setVolume(0);
              void av.stop().catch(() => {});
            } catch (_se) {
            }
          }
        });
      }
      void this.syncAvSessionState(false, this.getFastResumePosMs());
      return;
    }
    if (effectivePlaying) {
      // 视频首帧上屏前严禁提前发射 playing 误撤封面造成闪黑；纯音频/听视频无封面风险可直接同步
      if (st === 'playing' || this.firstFrameEmitted || this.pureAudioStream || this.audioOnlyActive) {
        this.currentState = 'playing';
        if (!this.isBufferingNow) {
          this.callbacks.onBuffering(false);
        }
        this.callbacks.onStateChange('playing');
        this.syncPipPlaybackStatus(true);
      }
      return;
    }
    if (st === 'paused' || st === 'stopped' || st === 'completed' || st === 'error' || st === 'idle') {
      this.currentState = st;
      this.callbacks.onBuffering(false);
      this.callbacks.onStateChange(st);
      this.syncPipPlaybackStatus(false);
    }
  }

  getMetadataAssetId(): string {
    return this.metadataAssetId;
  }

  getCurrentTitle(): string {
    return this.currentTitle;
  }

  getCurrentAuthor(): string {
    return this.currentAuthor;
  }

  getCurrentCover(): string {
    return this.currentCover;
  }

  isMetadataDirty(): boolean {
    return this.metadataDirty;
  }

  setMetadataDirty(dirty: boolean): void {
    this.metadataDirty = dirty;
  }

  setSessionRebuildingUntil(ts: number): void {
    this.sessionRebuildingUntil = ts;
  }

  setRemoteCastActiveFromBridge(active: boolean): void {
    this.remoteCastActive = active;
  }

  notifyCastDeviceChange(state: avSession.ConnectionState, device: avSession.OutputDeviceInfo): void {
    if (this.callbacks.onCastDeviceChange !== undefined) {
      this.callbacks.onCastDeviceChange(state, device);
    }
  }

  hasPrevCommand(): boolean {
    return this.callbacks.onPlayPrevious !== undefined;
  }

  hasNextCommand(): boolean {
    return this.callbacks.onPlayNext !== undefined;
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
    if (SystemMediaBridge.getSharedSession() !== null && this.avSessionEnabled &&
      (AvPlayerController.activeOwner === this || SystemMediaBridge.getSharedSessionOwner() === this)) {
      void this.syncAvSessionCommands();
    }
  }

  /** 页面退场移交前摘除旧页面回调，保持底层 AVPlayer / AVSession / 后台长时任务持续运行不中断 */
  detachCallbacks(): void {
    this.pipAutoFallbackListener = null;
    this.manualBgListenResumeListener = null;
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

  /** 标记当前是否处于长按临时倍速手势期（期间及松手短稳定窗内抑制误触发永久降画质重建，并保持代理倍速同步） */
  setLongPressBoostActive(active: boolean): void {
    this.longPressBoostActive = active;
    this.stallTimestamps = [];
    if (active) {
      this.longPressBoostReleaseGraceUntilTs = 0;
    } else {
      this.longPressBoostReleaseGraceUntilTs = Date.now() + LONG_PRESS_BOOST_RELEASE_GRACE_MS;
      if (this.activeDashSid > 0) {
        LocalMpdServer.shared().setSessionPlaybackSpeed(this.activeDashSid, this.currentSpeed);
      }
    }
  }

  /** 控制是否为本播放器激活系统 AVSession（Story 后台预加载槽位需关闭，防抢占正在播放的视频播控态） */
  setAvSessionEnabled(enabled: boolean): void {
    this.avSessionEnabled = enabled;
    if (!enabled) {
      void this.deactivateAvSessionIfOwner(this.disposed ? 'host_disposed' : 'session_disabled');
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

  private syncCompactPlayback(active: boolean): void {
    if (this.activeDashSid > 0) {
      LocalMpdServer.shared().setCompactPlaybackActive(this.activeDashSid, active);
    }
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
    if (this.disposed || gen !== this.loadGen || this.activeIsHdr || this.pureAudioStream || this.audioOnlyActive) {
      return;
    }
    const attempt: number = this.attemptGen;
    const source: number = this.sourceGen;
    try {
      const tracks: Array<media.MediaDescription> = await av.getTrackDescription();
      if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen || source !== this.sourceGen ||
        av !== this.player || this.activeIsHdr || this.pureAudioStream || this.audioOnlyActive) {
        return;
      }
      for (let i = 0; i < tracks.length; i++) {
        const desc: media.MediaDescription = tracks[i];
        const tType: number = Number(desc[media.MediaDescriptionKey.MD_KEY_TRACK_TYPE] ?? -1);
        if (tType !== media.MediaType.MEDIA_TYPE_VID) {
          continue;
        }
        const hdrRaw: Object | undefined = desc[media.MediaDescriptionKey.MD_KEY_HDR_TYPE];
        if (isHdrTrackMetadata(hdrRaw)) {
          this.playerLastHdrMode = AVPLAYER_HDR_MODE_HDR;
          this.notifyHdrState(true);
          return;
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

  private clearMetadataSyncTimer(): void {
    if (this.metadataSyncTimer >= 0) {
      clearTimeout(this.metadataSyncTimer);
      this.metadataSyncTimer = -1;
    }
  }

  private cancelActiveDashSession(): void {
    const prevSid: number = this.activeDashSid;
    this.activeDashSid = 0;
    if (prevSid > 0) {
      LocalMpdServer.shared().cancelSession(prevSid);
    }
  }

  private closeFdSafe(fd: number): void {
    if (fd >= 0) {
      try {
        fileIo.closeSync(fd);
      } catch (_ce) {
      }
    }
  }

  private closeActiveLocalFd(): void {
    const fd: number = this.activeLocalFd;
    this.activeLocalFd = -1;
    this.closeFdSafe(fd);
  }

  isLocalFileActive(): boolean {
    return this.currentDashMode === 'local';
  }

  private resetSpeedTransitionState(): void {
    this.appliedNativeSpeedEnum = -1;
    this.speedChangePending = false;
    this.pendingNativeSpeed = -1;
    this.speedResetRetryCount = 0;
    this.clearSpeedDoneGuardTimer();
    this.clearAvSessionSpeedSyncTimer();
  }

  private scheduleAvSessionSpeedSync(): void {
    this.clearAvSessionSpeedSyncTimer();
    if (SystemMediaBridge.getSharedSession() === null || !this.avSessionEnabled || this.disposed) {
      return;
    }
    this.avSessionSpeedSyncTimer = setTimeout(() => {
      this.avSessionSpeedSyncTimer = -1;
      if (this.disposed || this.player === null || SystemMediaBridge.getSharedSession() === null || !this.avSessionEnabled) {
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
      } else if (shouldRetryDirtySpeedResetOnTimeout(
        this.liveStreamMode,
        this.currentSpeed,
        this.postResetDirtySpeedPending,
        this.speedResetRetryCount
      )) {
        this.speedResetRetryCount += 1;
        this.appliedNativeSpeedEnum = -1;
        const stNow: string = this.getNativeState(av);
        if (stNow === 'prepared' || stNow === 'playing' || stNow === 'paused') {
          this.applyNativeSpeed(av, 1.0, false);
        }
      }
    }, 450);
    if (targetEnum !== media.PlaybackSpeed.SPEED_FORWARD_1_00_X) {
      this.nativePlayerSpeedDirty = true;
      this.nativePlayerEverNonDefaultSpeed = true;
      this.postResetDirtySpeedPending = false;
    }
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
    if (syncSession && SystemMediaBridge.getSharedSession() !== null && this.avSessionEnabled) {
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

  private clearPauseVerifyWatchdog(): void {
    if (this.pauseVerifyTimer >= 0) {
      clearTimeout(this.pauseVerifyTimer);
      this.pauseVerifyTimer = -1;
    }
  }

  /** 暂停校验看门狗（1.2s）：防止后台切回瞬间原生 AVPlayer 对 av.pause() 丢弃或卡死在 playing，二次补停失败即静音强停并标原位重建 */
  private armPauseVerifyWatchdog(gen: number, attempt: number, retryAttempt: number = 0): void {
    this.clearPauseVerifyWatchdog();
    if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen || this.player === null) {
      return;
    }
    this.pauseVerifyTimer = setTimeout(() => {
      this.pauseVerifyTimer = -1;
      if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen ||
        this.player === null || !this.userPausedIntent) {
        return;
      }
      const av: media.AVPlayer = this.player;
      const st: string = this.getNativeState(av);
      if (st !== 'playing') {
        return;
      }
      this.pitchSidecar.pauseImmediate();
      if (retryAttempt >= 1) {
        DiagLog.record('PLAYER', 'pause-verify still playing after retry -> force stop & rebuild');
        this.clearPendingPlayPauseIntent();
        this.needsRebuildOnPlay = this.hasRecoverableSource();
        try {
          av.setVolume(0);
          void av.stop().catch(() => {});
        } catch (_se) {
        }
        this.currentState = 'paused';
        this.callbacks.onBuffering(false);
        this.callbacks.onStateChange('paused');
        this.syncPipPlaybackStatus(false);
        void this.syncAvSessionState(false, this.getFastResumePosMs());
        return;
      }
      DiagLog.record('PLAYER', 'pause-verify stuck in playing -> reissue pause');
      this.armPauseVerifyWatchdog(gen, attempt, retryAttempt + 1);
      void av.pause().catch((err: BusinessError) => {
        DiagLog.record('PLAYER', 'pause-verify retry failed err=' + String(err.code) + ' ' + err.message);
        if (this.disposed || this.player !== av || !this.userPausedIntent) {
          return;
        }
        this.clearPauseVerifyWatchdog();
        this.clearPendingPlayPauseIntent();
        this.pitchSidecar.pauseImmediate();
        this.needsRebuildOnPlay = this.hasRecoverableSource();
        try {
          av.setVolume(0);
          void av.stop().catch(() => {});
        } catch (_se2) {
        }
        this.currentState = 'paused';
        this.callbacks.onBuffering(false);
        this.callbacks.onStateChange('paused');
        this.syncPipPlaybackStatus(false);
        void this.syncAvSessionState(false, this.getFastResumePosMs());
      });
    }, PAUSE_VERIFY_WATCHDOG_MS);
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
    this.clearPauseVerifyWatchdog();
    this.clearMidRecoveryWatchdogs();
    this.clearProgressStallWatchdog();
  }

  /** 热路径免同步 IPC 进度读取：350ms 内有新鲜 timeUpdate 缓存直接命中，消除点击播放/暂停瞬间同步 Binder 阻塞 */
  private getFastResumePosMs(): number {
    return resolveFastPositionMs(this.lastKnownPosMs, this.lastPosWallTs, Date.now(), () => {
      if (this.player !== null && this.sourceGen > 0 && this.sourceGen === this.loadGen) {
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
    });
  }

  private clearPendingPlayPauseIntent(): void {
    if (this.pendingPlayReconcileTimer >= 0) {
      clearTimeout(this.pendingPlayReconcileTimer);
      this.pendingPlayReconcileTimer = -1;
    }
    this.pendingPlayPauseIntent = '';
    this.pendingPlayPauseTs = 0;
    this.pendingPlayReissueCount = 0;
  }

  /** 异步 play/pause 乐观过渡兜底定时器（1500ms）：超时未落定时按底层真实状态校准 UI 与原生状态 */
  private armPendingPlayPauseReconcile(seq: number): void {
    if (this.pendingPlayReconcileTimer >= 0) {
      clearTimeout(this.pendingPlayReconcileTimer);
      this.pendingPlayReconcileTimer = -1;
    }
    this.pendingPlayReconcileTimer = setTimeout(() => {
      this.pendingPlayReconcileTimer = -1;
      if (this.disposed || this.pendingPlayPauseSeq !== seq || this.pendingPlayPauseIntent === '') {
        return;
      }
      const expiredIntent: PendingPlayPauseIntent = this.pendingPlayPauseIntent;
      this.pendingPlayPauseIntent = '';
      this.pendingPlayPauseTs = 0;
      this.pendingPlayReissueCount = 0;
      const av: media.AVPlayer | null = this.player;
      const st: string = av !== null ? this.getNativeState(av) : this.currentState;
      DiagLog.record('PLAYER', 'pending-intent timeout intent=' + expiredIntent + ' native=' + st +
        ' userPaused=' + (this.userPausedIntent ? '1' : '0'));
      if (this.userPausedIntent && av !== null && st === 'playing') {
        this.pitchSidecar.pauseImmediate();
        this.currentState = 'paused';
        this.callbacks.onBuffering(false);
        this.callbacks.onStateChange('paused');
        this.syncPipPlaybackStatus(false);
        this.armPauseVerifyWatchdog(this.loadGen, this.attemptGen);
        void av.pause().catch(() => {});
        return;
      }
      if (st === 'playing' || st === 'paused' || st === 'stopped' || st === 'completed' || st === 'error' || st === 'idle') {
        this.currentState = st;
        if (st !== 'playing') {
          this.callbacks.onBuffering(false);
        }
        this.callbacks.onStateChange(st);
        this.syncPipPlaybackStatus(st === 'playing');
      }
    }, PLAY_PAUSE_INTENT_TIMEOUT_MS);
  }

  getBestResumePosMs(): number {
    if (this.player !== null && this.sourceGen > 0 && this.sourceGen === this.loadGen) {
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
        const isProxyNow: boolean = this.currentDashMode === 'proxy' && !this.liveStreamMode && this.activeDashSid > 0;
        const proxyGraceOk: boolean = isProxyNow && shouldExtendMidStallGraceForProxy({
          isProxyMode: true,
          graceExtended: graceExtended,
          proxyDead: proxyDead,
          proxyErr: proxyErr,
          lastDeliveryAgeMs: LocalMpdServer.shared().getSessionLastDeliveryAgeMs(this.activeDashSid),
          activeFetches: LocalMpdServer.shared().getSessionActiveFetchCount(this.activeDashSid)
        });
        if (curRate >= 64000 || proxyGraceOk) {
          // 弱网高码率确有实时下载流量，或本机代理近期仍在持续投递/活跃拉流时，再给 1 次宽限期防误杀重载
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
      const seekElapsedMs: number = this.seekStartTs > 0 ? Math.max(0, Date.now() - this.seekStartTs) : 0;
      // 若期间虽未收到 seekDone 但播放时间已在目标精确着陆窗口内持续推进，视为已恢复并清理卡死态
      if (this.seekStartTs > 0 &&
        this.lastProgressAdvanceTs > this.seekStartTs + 300 &&
        isSeekPositionWithinLandedWindow(this.lastKnownPosMs, targetMs, seekElapsedMs, this.currentSpeed, st === 'playing')) {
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
    this.clearPauseVerifyWatchdog();
    this.clearPendingPlayPauseIntent();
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

    const isLocalRecovery: boolean = shouldAllowLocalPlaybackRecoverySkipApi(this.currentDashMode);
    // 仅在网络卡加载 / 拉流超时 / 播中报错 / 假完播断流场景降权故障 CDN，避开纯前后台/Surface 重建与本地离线文件自愈
    const isNetworkStallReason: boolean = !isLocalRecovery && (reason.indexOf('stall') >= 0 ||
      reason.indexOf('timeout') >= 0 ||
      reason.indexOf('upstream') >= 0 ||
      reason.indexOf('error') >= 0 ||
      reason.indexOf('premature') >= 0 ||
      reason.indexOf('frozen') >= 0);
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
      if (!isLocalRecovery && !this.liveStreamMode && !(this.pureAudioStream && this.currentDashMode !== 'proxy')) {
        LocalMpdServer.shared().recycleMediaSession();
        await LocalMpdServer.shared().ensureHealthy();
        if (this.disposed || gen !== this.loadGen) {
          return;
        }
      }

      const streamExpiredNow: boolean = this.isActiveMediaSourceLikelyExpired(Date.now());
      const shouldRefreshFromApi: boolean = shouldRefreshStreamFromApiOnRecover({
        isLocalRecovery: isLocalRecovery,
        hasRefreshCallback: this.callbacks.onRefreshStream !== undefined,
        liveStreamMode: this.liveStreamMode,
        hadUpstreamErr: hadUpstreamErr,
        midRecoveryCount: this.midRecoveryCount,
        pureAudioStream: this.pureAudioStream,
        reason: reason,
        hasActiveSourceBundle: this.activeSourceBundle !== null,
        streamLikelyExpired: streamExpiredNow,
        remainingPureAudioFallbacks: this.pureAudioFallbackQueue.length
      });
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
      this.pendingSeekIsAutoResume = false;
      const effectiveAutoPlay: boolean = autoPlay && !this.userPausedIntent;
      this.autoPlayNextPrepare = effectiveAutoPlay;
      if (effectiveAutoPlay) {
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
        const recDvMode: string = cfg.dolbyVisionMode ?? DOLBY_VISION_MODE_COMPAT;
        const recIsHdr: boolean = isHdrTrack(targetTrack) &&
          isDolbyVisionTrackPlayable(targetTrack, SafeArea.isDisplayDolbyVisionSupported(), recDvMode);
        if (this.callbacks.onQualityChanged !== undefined) {
          this.callbacks.onQualityChanged(targetTrack.id, targetTrack.label);
        }
        this.notifyHdrState(recIsHdr);
        this.prepareHdrFallback(bundle, targetTrack, audioTrack, cfg);
        this.fallbackProxyBundle = nextMode === 'proxy' ? bundle : null;
        this.fallbackProxyLadder = nextMode === 'proxy' ? [targetTrack] : [];
        this.fallbackProxyAudio = nextMode === 'proxy' ? audioTrack : null;
        this.fallbackProxyQuickTrack = null;
        this.fallbackDirectUrl = this.activeSourceFallbackDirectUrl;
        this.fallbackDirectResolver = this.activeSourceFallbackResolver;
        await this.loadDashSession(gen, nextAttempt, bundle, [targetTrack], audioTrack, null, nextMode, true, recIsHdr);
        return;
      }

      if (this.pureAudioStream && this.pureAudioFallbackQueue.length > 0) {
        const nextCand: PureAudioCandidate | undefined = this.pureAudioFallbackQueue.shift();
        if (nextCand !== undefined && nextCand.url !== '') {
          this.activeSourceDirectUrl = nextCand.url;
          this.fallbackStage = 0;
          DiagLog.record('PLAYER', 'mid-recover pure-audio next candidate ' + nextCand.stageTag + ' qn=' + String(nextCand.trackId));
          await this.loadDirectUrlInternal(gen, nextAttempt, nextCand.url, resumeMs, true, false);
          return;
        }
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

  /** 当前控制器是否允许在退后台/息屏期间继续播放（按流类型分流：直播走 liveBgPlay/liveAutoBgListenOnLeave，点播走 bgPlay/autoBgListenOnLeave） */
  canPlayInBackground(): boolean {
    const cfg: AppSettings = PrefsStore.settings();
    return playerResolveControllerCanPlayInBackground({
      policy: this.bgPlayPolicy,
      audioOnlyActive: this.audioOnlyActive,
      pipActive: this.pipActive,
      autoPiPArmed: this.isAutoPiPArmed(),
      bgPlayEnabled: liveResolveEffectiveBgPlay(this.liveStreamMode, cfg.bgPlay, cfg.liveBgPlay),
      autoBgListenOnLeave: liveResolveEffectiveAutoBgListen(
        this.liveStreamMode,
        cfg.autoBgListenOnLeave,
        cfg.liveAutoBgListenOnLeave
      ),
      manualBgListenGranted: this.isManualBgListenGranted()
    });
  }

  isPipActive(): boolean {
    return this.pipActive;
  }

  isPipRestoring(): boolean {
    return this.pipRestoring;
  }

  isPipStopping(): boolean {
    return this.pipStopping || this.pipLifecycleState === SYSTEM_PIP_STATE_ABOUT_TO_STOP;
  }

  getPipLifecycleState(): number {
    return this.pipLifecycleState;
  }

  hasLiveOrTransitioningPiP(): boolean {
    return isSystemPipLiveOrTransitioningState(
      this.pipActive,
      this.pipRestoring,
      this.pipStopping,
      this.pipLifecycleState
    );
  }

  private flushPipStopWaiters(): void {
    if (this.pipStopWaiters.length === 0) {
      return;
    }
    const waiters: Array<() => void> = this.pipStopWaiters.splice(0, this.pipStopWaiters.length);
    for (let i = 0; i < waiters.length; i++) {
      try {
        waiters[i]();
      } catch (_we) {
      }
    }
  }

  isAutoPiPArmed(): boolean {
    return this.pipAutoStartArmed && this.pipCtrl !== null && !this.audioOnlyActive;
  }

  setPipStateListener(listener: ((active: boolean, reason: string) => void) | null): void {
    this.pipStateListener = listener;
  }

  setPipVisibilityListener(listener: ((visible: boolean) => void) | null): void {
    this.pipVisibilityListener = listener;
  }

  setPipAutoFallbackListener(listener: (() => boolean) | null): void {
    this.pipAutoFallbackListener = listener;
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
    this.bgManualListenGranted = false;
    this.bgManualListenEpoch = 0;
    this.bgEnteredAtTs = Date.now();
    this.bgInterruptedByAudioFocus = false;
    const st: string = this.getState();
    this.wasPlayingBeforeBg = !this.userPausedIntent &&
      (st === 'playing' || (this.autoPlayNextPrepare && (st === 'initialized' || st === 'prepared')));
    // 仅依靠自动系统画中画（未开启对应类型后台播放）时：若系统侧画中画开关关闭或息屏未实际拉起浮窗，900ms 后自动兜底降级或暂停避免后台偷跑声音
    const enterCfg: AppSettings = PrefsStore.settings();
    const enterBgPlay: boolean = liveResolveEffectiveBgPlay(this.liveStreamMode, enterCfg.bgPlay, enterCfg.liveBgPlay);
    if (this.wasPlayingBeforeBg &&
      this.isAutoPiPArmed() &&
      !this.pipActive &&
      !enterBgPlay &&
      !this.audioOnlyActive &&
      !this.remoteCastActive) {
      const snapEpoch: number = this.bgEpoch;
      this.pipFallbackPauseTimer = setTimeout(() => {
        this.pipFallbackPauseTimer = -1;
        if (this.disposed || !AvPlayerController.appInBackground || this.bgEpoch !== snapEpoch) {
          return;
        }
        const curCfg: AppSettings = PrefsStore.settings();
        const curBgPlay: boolean = liveResolveEffectiveBgPlay(this.liveStreamMode, curCfg.bgPlay, curCfg.liveBgPlay);
        const curAutoBgListen: boolean = liveResolveEffectiveAutoBgListen(
          this.liveStreamMode,
          curCfg.autoBgListenOnLeave,
          curCfg.liveAutoBgListenOnLeave
        );
        if (!this.pipActive && !curBgPlay && !this.audioOnlyActive && !this.remoteCastActive) {
          if (playerShouldFallbackPipTimeoutToBgListen(
            curAutoBgListen,
            this.pipActive,
            curBgPlay,
            this.audioOnlyActive,
            this.remoteCastActive
          ) && this.pipAutoFallbackListener !== null && this.pipAutoFallbackListener()) {
            DiagLog.record('PLAYER', 'auto-PiP did not start in background -> fallback to bg listen');
            return;
          }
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
    this.bgManualListenGranted = false;
    this.bgManualListenEpoch = 0;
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
    const decision: ForegroundReturnDecision = decideForegroundReturn({
      needSurface: needSurface,
      hasSurface: this.surfaceId !== '',
      nativeState: st,
      needRebuild: needRebuild,
      hasRecoverableSource: this.hasRecoverableSource(),
      userPausedIntent: this.userPausedIntent,
      bgInterruptedByAudioFocus: this.bgInterruptedByAudioFocus,
      pausedForBgDisabled: this.pausedForBgDisabled,
      autoResumeOnForeground: PrefsStore.settings().autoResumeOnForeground,
      wasPlayingBeforeBg: this.wasPlayingBeforeBg,
      needsForegroundRecover: this.needsForegroundRecover
    });
    const wantResume: boolean = decision.wantResume;

    if (decision.action === 'defer_surface') {
      // Surface 正在重建中，保留待恢复标记，待 XComponent.onLoad / onShown 传入新 surfaceId 后立即接续恢复
      this.needsForegroundRecover = true;
      return;
    }
    this.needsForegroundRecover = false;
    this.pausedForBgDisabled = false;

    DiagLog.record('BG', 'fg-return state=' + st + ' wantResume=' + (wantResume ? '1' : '0') +
      ' action=' + decision.action + ' proxyDead=' + (proxyDead ? '1' : '0') +
      ' rebuild=' + (this.needsRebuildOnPlay ? '1' : '0') +
      ' sid=' + (this.surfaceId !== '' ? 'ok' : 'empty'));

    if (SystemMediaBridge.getSharedSession() !== null && this.avSessionEnabled) {
      void this.syncAvSessionBackgroundMode();
      void this.syncAvSessionState(st === 'playing', this.getBestResumePosMs());
    }

    if (decision.action === 'rebuild_source') {
      this.needsRebuildOnPlay = false;
      void this.recoverPlaybackAt(
        this.getBestResumePosMs(),
        proxyDead ? 'fg-proxy-dead' : 'fg-surface-rebind-err',
        true,
        false
      );
      return;
    }

    if (decision.action === 'mark_rebuild_paused') {
      if (this.hasRecoverableSource()) {
        this.needsRebuildOnPlay = true;
      }
      if (st === 'stopped' || st === 'error' || st === 'idle' || st === 'released') {
        this.callbacks.onBuffering(false);
        this.callbacks.onStateChange(st === 'stopped' ? 'stopped' : 'paused');
      }
      return;
    }

    if (decision.action === 'sync_playing_active') {
      this.applyAvOutputVolume(av);
      this.applyAvLoudnessGain(av);
      this.syncPitchAudioSidecar();
      if (!this.isBufferingNow) {
        this.callbacks.onBuffering(false);
      }
      this.callbacks.onStateChange('playing');
      if (this.avSessionEnabled && this.canPlayInBackground()) {
        if (!SystemMediaBridge.isBgTaskHealthy()) {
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

    if (decision.action === 'resume_playing') {
      if (this.currentDashMode === 'proxy' && this.bgEnteredAtTs > 0 && (Date.now() - this.bgEnteredAtTs) >= 15000) {
        LocalMpdServer.shared().recycleMediaSession();
      }
      this.play();
      this.armForegroundHealthWatchdog(this.loadGen, this.attemptGen, 2400, false);
      return;
    }

    if (decision.action === 'stay_paused') {
      this.callbacks.onBuffering(false);
      this.callbacks.onStateChange(st);
      return;
    }

    if (decision.action === 'recover_stopped') {
      void this.recoverPlaybackAt(this.getBestResumePosMs(), 'fg-state-' + st, true, false);
      return;
    }

    if (decision.action === 'prepare_initialized') {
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
      if (!recentlyPrepared || !SystemMediaBridge.isBgTaskHealthy()) {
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
    this.clearPauseVerifyWatchdog();
    this.clearPendingPlayPauseIntent();
    this.pausedByAudioInterrupt = false;
    this.needsForegroundRecover = false;
    this.pausedForBgDisabled = this.wasPlayingBeforeBg;
    if (!this.pipActive) {
      this.disarmAutoPiPNow();
    }
    if (SystemMediaBridge.getSharedSession() !== null && this.avSessionEnabled) {
      void this.syncAvSessionBackgroundMode();
    }
    this.pitchSidecar.pauseImmediate();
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

  /**
   * 未开对应「后台播放」时直接上滑退后台进入后台听暂停待命态（#767）：
   * - 优雅暂停并释放 AUDIO_PLAYBACK 后台长时任务（绝不自动后台发声）；
   * - 若退后台前正在播放且 AVSession 尚未落盘，补齐暂停态系统播控卡片供用户在播控中心/锁屏/耳机手动点击播放。
   */
  prepareForPausedBgListenStandby(ensureSessionCard: boolean): void {
    if (this.disposed) {
      return;
    }
    this.pauseForBackgroundDisabled();
    if (ensureSessionCard && this.avSessionEnabled) {
      this.flushDeferredAvSession(this.loadGen);
      void this.syncAvSessionState(false, this.getFastResumePosMs());
    }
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
    if (!this.avSessionEnabled) {
      return;
    }
    if (this.sessionEnsuredForGen === gen &&
      SystemMediaBridge.getSharedSession() !== null &&
      SystemMediaBridge.isSharedSessionActivated() &&
      SystemMediaBridge.getSharedSessionOwner() === this &&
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
      this.fallbackDirectUrl !== '' || this.fallbackDirectResolver !== null ||
      (this.pureAudioStream && this.pureAudioFallbackQueue.length > 0);
    if (this.currentDashMode === 'live') {
      const isFinalLive: boolean = !this.hasNextLiveCandidate();
      const livePrepMs: number = resolveLivePrepareWatchdogMs(this.activePrimaryVideoUrl, isFinalLive);
      this.startupWatchdogTimer = setTimeout(() => {
        this.startupWatchdogTimer = -1;
        if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen ||
          this.firstFrameEmitted || this.currentState !== 'initialized') {
          return;
        }
        DiagLog.record('PLAYER', 'live prepare stalled >' + String(livePrepMs) + 'ms idx=' + String(this.liveCandidateIdx) + ' -> failover');
        this.handlePlaybackError(gen, attempt, isFinalLive ? '直播线路准备超时，请重试' : '直播线路准备超时，自动切换备用线路');
      }, livePrepMs);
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
    if (this.currentDashMode === 'live') {
      const isFinalLive: boolean = !this.hasNextLiveCandidate();
      const liveFirstFrameMs: number = isFinalLive ? 7500 : 6000;
      this.startupWatchdogTimer = setTimeout(() => {
        this.startupWatchdogTimer = -1;
        if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen ||
          this.firstFrameEmitted || this.player === null) {
          return;
        }
        if (this.currentState !== 'prepared' && this.currentState !== 'playing') {
          return;
        }
        DiagLog.record('PLAYER', 'live firstFrame stalled >' + String(liveFirstFrameMs) + 'ms idx=' + String(this.liveCandidateIdx) + ' -> failover');
        this.handlePlaybackError(gen, attempt, isFinalLive ? '直播首帧拉流超时，请重试' : '直播首帧拉流超时，自动切换备用线路');
      }, liveFirstFrameMs);
      return;
    }
    const stageAtArm: number = this.fallbackStage;
    const hasNextFallback: boolean = this.fallbackProxyBundle !== null || this.fallbackAltBundle !== null ||
      this.fallbackDirectUrl !== '' || this.fallbackDirectResolver !== null ||
      (this.pureAudioStream && this.pureAudioFallbackQueue.length > 0);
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
    SystemMediaBridge.cancelPendingSessionDestroy();
    const prev: AvPlayerController | null = AvPlayerController.activeOwner;
    if (prev !== null && prev !== this) {
      if (prev.hasLiveOrTransitioningPiP()) {
        void prev.stopPiP('owner_preempted');
      }
      prev.silenceAndPauseNow(false);
      SystemMediaBridge.transferSessionOwner(prev, this.avSessionEnabled ? this : null);
    }
    AvPlayerController.activeOwner = this;
    const claimListener = AvPlayerController.audioFocusClaimListener;
    if (claimListener !== null) {
      try {
        claimListener(this, prev);
      } catch (_clErr) {
      }
    }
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
      if (this.amplitudeSubAttached) {
        av.off('amplitudeUpdate');
      }
      av.off('error');
    } catch (_oe) {
    }
    this.amplitudeSubAttached = false;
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
    this.clearMetadataSyncTimer();
    if (this.deferredSessionTimer >= 0) {
      clearTimeout(this.deferredSessionTimer);
      this.deferredSessionTimer = -1;
    }
    this.clearPendingPlayPauseIntent();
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
    this.pendingSeekMs = 0;
    this.pendingSeekIsAutoResume = false;
    this.nextStartAutoResume = false;
    this.initialSeekTargetMs = 0;
    this.pendingNextSeekMs = -1;
    this.awaitingInitialSeekPlay = false;
    this.postPlayVerifySeekMs = 0;
    this.currentDurationMs = 0;
    this.lastKnownPosMs = 0;
    this.lastPosWallTs = Date.now();
    this.lastTimeUpdateMs = -1;
    this.lastAdvancePosMs = -1;
    this.lastProgressAdvanceTs = 0;
    this.firstFrameEmitted = false;
    this.prematureCompletedCount = 0;
    this.lastPrematureCompletedPosMs = -1;
    this.clearInitialSeekTimer();
    this.resetSpeedTransitionState();
    this.longPressBoostActive = false;
    this.longPressBoostReleaseGraceUntilTs = 0;
    this.activeSourceBundle = null;
    this.activeSourceAudio = null;
    this.activeSourceDirectUrl = '';
    this.activeSourceFallbackDirectUrl = '';
    this.activeSourceFallbackResolver = null;
    this.fallbackDirectUrl = '';
    this.fallbackDirectResolver = null;
    this.fallbackProxyBundle = null;
    this.fallbackProxyLadder = [];
    this.fallbackProxyAudio = null;
    this.fallbackProxyQuickTrack = null;
    this.pureAudioFallbackQueue = [];
    this.activeSourceFetchedAtMs = 0;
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
    this.pitchSidecar.resetForNewSource();
    this.cancelActiveDashSession();
    LocalMpdServer.shared().cancelOrphanPrewarmSlots();
  }

  /**
   * 同步 0ms 立即静音并中断播放：
   * - 供返回键/侧滑、页面 onHidden、全局音频互斥以及 release() 首行同步调用；
   * - 不等待任何异步 IPC / 退场动画，彻底消除退出视频后的 1 秒声音残留与双音轨叠加；
   * - keepVideoFrame=true 时用 pause() 代替 stop()，在 0ms 静音停播的同时保留硬件 Surface 末帧，避免退场转场闪黑。
   */
  silenceAndPauseNow(stopping: boolean = false, keepVideoFrame: boolean = false, deferBgRelease: boolean = false): void {
    this.syncCompactPlayback(false);
    if (!this.pipActive || stopping) {
      this.disarmAutoPiPNow(stopping);
    }
    this.clearUpgradeTimer();
    this.clearStartupWatchdog();
    this.clearMetadataSyncTimer();
    if (this.deferredSessionTimer >= 0) {
      clearTimeout(this.deferredSessionTimer);
      this.deferredSessionTimer = -1;
    }
    this.clearPendingPlayPauseIntent();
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
    if (stopping) {
      this.pitchSidecar.resetForNewSource();
      this.cancelActiveDashSession();
    } else {
      this.pitchSidecar.pauseImmediate();
    }
    if (wasOwner && SystemMediaBridge.getSharedSession() !== null && this.avSessionEnabled && !stopping) {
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

  /**
   * 播放页被应用内非媒体子页面（如 UP 主空间 / 搜索 / 网页）覆盖时的温和静音暂停：
   * - 立即 0ms 静音并暂停播放、撤除待机系统画中画，不留残音；
   * - 与 `silenceAndPauseNow` 的核心区别：严禁篡改 `userPausedIntent`（不写入 `true`），
   *   使返回播放页时 `onShown` 的 `resumeOnNavReturn` 能正确判定非用户手动暂停并自动续播；
   * - 同时保留 `activeOwner` 引用，确保若用户在子页面打开新视频，`silenceActiveOwnerOnNewPlayerEntry` / `claimAudioFocus`
   *   会自动将旧实例置 `userPausedIntent = true`，避免退回旧页时意外抢播。
   */
  pauseForNavigationCover(): void {
    if (this.disposed) {
      return;
    }
    if (!this.pipActive) {
      this.disarmAutoPiPNow(false);
    }
    this.clearUpgradeTimer();
    this.clearStartupWatchdog();
    this.clearMetadataSyncTimer();
    if (this.deferredSessionTimer >= 0) {
      clearTimeout(this.deferredSessionTimer);
      this.deferredSessionTimer = -1;
    }
    this.clearPendingPlayPauseIntent();
    this.resetBufferingTracking();
    this.pendingUpgradeTarget = null;
    this.pendingPromoteAutoPlay = false;
    this.autoPlayNextPrepare = false;
    this.pausedByAudioInterrupt = false;
    this.bgInterruptedByAudioFocus = false;
    this.needsForegroundRecover = false;
    this.wasPlayingBeforeBg = false;
    this.pausedForBgDisabled = false;
    this.resumeGuardUntilTs = 0;
    this.resumeAnchorPosMs = -1;
    this.resumeStartedTs = 0;
    const snapPos: number = this.getBestResumePosMs();
    if (!this.liveStreamMode && snapPos >= 0) {
      this.pausedPosSnapshotMs = snapPos;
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
      if (st === 'playing') {
        try {
          void this.player.pause().catch(() => {});
        } catch (_pe) {
        }
      }
    }
    this.pitchSidecar.pauseImmediate();
    if (AvPlayerController.activeOwner === this && SystemMediaBridge.getSharedSession() !== null && this.avSessionEnabled) {
      void this.syncAvSessionState(false, snapPos);
    }
    if (!this.remoteCastActive && (AvPlayerController.activeOwner === this || AvPlayerController.activeOwner === null)) {
      AvPlayerController.scheduleReleaseBackgroundTask(1500);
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
  private async prepareIdlePlayer(forceRebuild: boolean, requireVirginForHdr: boolean = false): Promise<media.AVPlayer | null> {
    if (this.disposed) {
      return null;
    }
    this.sourceGen = 0;
    this.activeAttemptGen = 0;
    this.prepareStarted = false;
    this.boundNativeSurfaceId = '';
    this.initialSeekTargetMs = 0;
    this.awaitingInitialSeekPlay = false;
    this.postPlayVerifySeekMs = 0;
    this.clearInitialSeekTimer();
    this.clearPendingPlayPauseIntent();
    this.clearPauseVerifyWatchdog();
    this.resetSpeedTransitionState();

    if (this.player !== null) {
      const oldAv: media.AVPlayer = this.player;
      const realState: string = this.getNativeState(oldAv);
      const effectiveForceRebuild: boolean = this.liveStreamMode
        ? shouldRebuildAvPlayerForLiveStream(forceRebuild, this.nativePlayerSpeedDirty || this.nativePlayerEverNonDefaultSpeed)
        : (forceRebuild || this.nativePlayerLoudnessDirty);
      let needRebuild: boolean = shouldRebuildAvPlayerAfterResets(
        this.reuseResetCount, effectiveForceRebuild, this.hadFatalError, realState
      );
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
        this.closeActiveLocalFd();
        if (realState !== 'idle') {
          this.reuseResetCount += 1;
          this.postResetDirtySpeedPending = this.nativePlayerSpeedDirty;
        }
        this.loudnessCtrl.resetAppliedOnPlayerReset();
        this.currentState = 'idle';
        this.syncAmplitudeSubscription(oldAv);
        return oldAv;
      }
      DiagLog.record('PLAYER', 'rebuild AVPlayer (state=' + realState + ' fatal=' + (this.hadFatalError ? '1' : '0') +
        ' force=' + (forceRebuild ? '1' : '0') + ' resets=' + String(this.reuseResetCount) + ')');
      this.unbindEvents(oldAv);
      this.player = null;
      this.playerLastHdrMode = AVPLAYER_HDR_MODE_VIRGIN;
      this.reuseResetCount = 0;
      this.nativePlayerSpeedDirty = false;
      this.nativePlayerEverNonDefaultSpeed = false;
      this.postResetDirtySpeedPending = false;
      this.nativePlayerLoudnessDirty = false;
      this.loudnessCtrl.resetAppliedOnPlayerReset();
      this.currentState = 'idle';
      const oldLocalFd: number = this.activeLocalFd;
      this.activeLocalFd = -1;
      // 异步释放旧实例并与新播放器创建/MPD 预加载并行执行，仅在绑定新 Surface 前有限等待（<=500ms）防生产者冲突
      const relTask: Promise<void> = oldAv.release().catch(() => {});
      this.pendingOldRelease = relTask;
      void relTask.finally(() => {
        this.closeFdSafe(oldLocalFd);
        if (this.pendingOldRelease === relTask) {
          this.pendingOldRelease = null;
        }
      });
    } else {
      this.closeActiveLocalFd();
    }

    if (this.disposed) {
      return null;
    }
    const lease: PooledAvPlayerLease = await AvPlayerController.takePooledOrCreate(requireVirginForHdr);
    const freshAv: media.AVPlayer = lease.player;
    if (this.disposed) {
      try {
        await freshAv.release();
      } catch (_dr) {
      }
      return null;
    }
    this.player = freshAv;
    this.playerLastHdrMode = lease.lastHdrMode;
    this.reuseResetCount = 0;
    this.nativePlayerSpeedDirty = false;
    this.nativePlayerEverNonDefaultSpeed = false;
    this.postResetDirtySpeedPending = false;
    this.nativePlayerLoudnessDirty = false;
    this.loudnessCtrl.resetAppliedOnPlayerReset();
    this.currentState = 'idle';
    this.hadFatalError = false;
    this.bindEvents(freshAv);
    // 避开切集/换实例首帧建流与滑屏尖峰，延后并在空闲窗口再补齐热池备用 AVPlayer
    if (AvPlayerController.pooledPlayer === null) {
      setTimeout(() => {
        if (!this.disposed) {
          AvPlayerController.warmPool();
        }
      }, 650);
    }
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
        const lease: PooledAvPlayerLease = await AvPlayerController.takePooledOrCreate(false);
        const av: media.AVPlayer = lease.player;
        if (this.disposed) {
          if (AvPlayerController.pooledPlayer === null && this.getNativeState(av) === 'idle') {
            AvPlayerController.pooledPlayer = av;
            AvPlayerController.pooledPlayerLastHdr = lease.lastHdrMode;
          } else {
            try {
              await av.release();
            } catch (_re) {
            }
          }
          return;
        }
        this.player = av;
        this.playerLastHdrMode = lease.lastHdrMode;
        this.nativePlayerSpeedDirty = false;
        this.nativePlayerEverNonDefaultSpeed = false;
        this.postResetDirtySpeedPending = false;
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
    const startNativePrepare = (): void => {
      if (this.disposed || this.player !== av || gen !== this.loadGen || attempt !== this.attemptGen) {
        return;
      }
      if (this.getNativeState(av) !== 'initialized') {
        return;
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
    };
    if (this.currentDashMode === 'local') {
      const localCfg: AppSettings = PrefsStore.settings();
      const showLocalFirstFrame: boolean = resolveShowFirstFrameOnPrepare({
        pureAudioStream: this.pureAudioStream,
        isLiveStream: false,
        pendingSeekMs: this.pendingSeekMs,
        autoPlayNextPrepare: this.autoPlayNextPrepare,
        playerShowCover: localCfg.playerShowCover
      });
      if (showLocalFirstFrame) {
        try {
          void av.setPlaybackStrategy({ showFirstFrameOnPrepare: true }).then(() => {
            startNativePrepare();
          }, () => {
            startNativePrepare();
          });
          return;
        } catch (_lse) {
        }
      }
    }
    startNativePrepare();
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
    if (this.userPausedIntent) {
      this.autoPlayNextPrepare = false;
      this.clearPendingPlayPauseIntent();
      this.clearStartupWatchdog();
      this.callbacks.onBuffering(false);
      this.currentState = 'paused';
      this.callbacks.onStateChange('paused');
      return;
    }
    if (this.getNativeState(av) !== 'prepared') {
      return;
    }
    this.claimAudioFocus();
    this.lastPosWallTs = Date.now();
    // 防止复用的热池实例或中断恢复前残留 setVolume(0) 导致偶发无声；侧路保调引擎接管时保持 AVPlayer 静音
    this.applyAvOutputVolume(av);
    this.applyAvLoudnessGain(av);
    this.pendingPlayPauseSeq += 1;
    this.pendingPlayPauseIntent = 'play';
    this.pendingPlayPauseTs = Date.now();
    this.pendingPlayReissueCount = 0;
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
      if (this.canPlayInBackground() && SystemMediaBridge.getSharedSessionType() === 'video') {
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
        this.applyAvOutputVolume(av);
        this.applyAvLoudnessGain(av);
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

  private resolveNativeOrTotalDurationMs(av: media.AVPlayer): number {
    try {
      const d: number = av.duration;
      if (Number.isFinite(d) && d > 0) {
        return Math.floor(d);
      }
    } catch (_de) {
    }
    return this.resolveTotalDurationMs(av);
  }

  /**
   * 判定本次 AVPlayer `completed` 是否属于网络短暂卡顿/断流引发的假完播（Premature EOF）：
   * - 仅对点播生效，直播流沿用专用断流重连逻辑；
   * - 同时校验原生 currentTime 与按实测时间推进投影出的可达最大位置，覆盖 Histreamer 断流停在中途与断流瞬间把 currentTime 贴齐 duration 两种表现；
   * - 兼容正常播完、高倍速、后台长时听视频、空降跳过片尾与手动拖至结尾，绝不误拦真实完播。
   * 返回值：>= 0 表示应原位恢复续播的毫秒位置，-1 表示真实完播。
   */
  private evaluatePrematureCompleted(av: media.AVPlayer): number {
    let nativeCur: number = -1;
    try {
      const cur: number = av.currentTime;
      if (Number.isFinite(cur) && cur >= 0) {
        nativeCur = Math.floor(cur);
      }
    } catch (_ce) {
    }
    const hadUpstreamErr: boolean = this.currentDashMode === 'proxy' &&
      this.activeDashSid > 0 &&
      LocalMpdServer.shared().hasSessionUpstreamError(this.activeDashSid);
    return evaluatePrematureCompletedState({
      liveStreamMode: this.liveStreamMode,
      totalDurMs: this.resolveTotalDurationMs(av),
      hadUpstreamErr: hadUpstreamErr,
      nativeCurMs: nativeCur,
      lastKnownPosMs: this.lastKnownPosMs,
      seekPending: this.seekPending,
      seekTargetMs: this.seekTargetMs,
      firstFrameEmitted: this.firstFrameEmitted,
      lastPosWallTs: this.lastPosWallTs,
      currentSpeed: this.currentSpeed,
      resumeAnchorPosMs: this.resumeAnchorPosMs,
      resumeStartedTs: this.resumeStartedTs,
      resumeGuardUntilTs: this.resumeGuardUntilTs,
      nowTs: Date.now()
    });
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
            this.pitchSidecar.pauseImmediate();
            if (this.userPausedIntent) {
              this.currentState = 'paused';
            }
            try {
              av.setVolume(0);
              void av.pause().catch(() => {});
            } catch (_ge2) {
            }
            return;
          }
        }
      }
      const isUserOrNormalReason: boolean = reason !== media.StateChangeReason.BACKGROUND;
      const intentAgeMs: number = this.pendingPlayPauseTs > 0 ? Math.max(0, Date.now() - this.pendingPlayPauseTs) : -1;
      const reconcileAction: PlayPauseReconcileAction = reconcilePlayPauseStateChange({
        incomingState: state,
        isUserOrNormalReason: isUserOrNormalReason,
        pendingIntent: this.pendingPlayPauseIntent,
        intentAgeMs: intentAgeMs,
        userPausedIntent: this.userPausedIntent,
        appInBackground: AvPlayerController.appInBackground,
        pausedByAudioInterrupt: this.pausedByAudioInterrupt,
        bgInterruptedByAudioFocus: this.bgInterruptedByAudioFocus,
        pausedForBgDisabled: this.pausedForBgDisabled,
        reissuePlayCount: this.pendingPlayReissueCount
      });
      if (reconcileAction === 'suppress_and_reissue_pause') {
        this.pitchSidecar.pauseImmediate();
        this.currentState = 'paused';
        this.callbacks.onBuffering(false);
        this.callbacks.onStateChange('paused');
        this.syncPipPlaybackStatus(false);
        void this.syncAvSessionState(false, this.getFastResumePosMs());
        this.armPauseVerifyWatchdog(boundGen, boundAttempt);
        DiagLog.record('PLAYER', 'suppress stale playing while userPaused -> reissue pause');
        void av.pause().catch((err: BusinessError) => {
          DiagLog.record('PLAYER', 'reissue pause failed err=' + String(err.code) + ' ' + err.message);
          if (this.disposed || this.player !== av || !this.userPausedIntent) {
            return;
          }
          this.clearPauseVerifyWatchdog();
          this.clearPendingPlayPauseIntent();
          this.pitchSidecar.pauseImmediate();
          this.needsRebuildOnPlay = this.hasRecoverableSource();
          try {
            av.setVolume(0);
            void av.stop().catch(() => {});
          } catch (_se) {
          }
        });
        return;
      }
      if (reconcileAction === 'suppress_and_reissue_play') {
        this.pendingPlayReissueCount += 1;
        this.pendingPlayPauseTs = Date.now();
        this.clearPauseVerifyWatchdog();
        this.armPendingPlayPauseReconcile(this.pendingPlayPauseSeq);
        DiagLog.record('PLAYER', 'suppress stale paused during pending play #' + String(this.pendingPlayReissueCount));
        void av.play().catch(() => {
          if (!this.disposed && this.player === av && this.pendingPlayPauseIntent === 'play') {
            this.clearPendingPlayPauseIntent();
            this.currentState = 'paused';
            this.callbacks.onBuffering(false);
            this.callbacks.onStateChange('paused');
            this.syncPipPlaybackStatus(false);
          }
        });
        return;
      }
      this.clearPendingPlayPauseIntent();
      this.clearPauseVerifyWatchdog();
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
        // 轨道色彩识别属于当前视频源，不依赖后台媒体卡片或 AVSession 的创建时机。
        void this.probeTrackHdr(av, boundGen);
        let deferredPlayForSeek: boolean = false;
        try {
          if (!this.liveStreamMode) {
            av.loop = this.loopSingle;
            if (shouldApplyNativeSpeedOnPrepare(this.liveStreamMode, this.currentSpeed, this.nativePlayerSpeedDirty)) {
              if (Math.abs(this.currentSpeed - 1.0) <= 0.01 && this.nativePlayerSpeedDirty) {
                DiagLog.record('PLAYER', 'prepared reset dirty native speed -> 1.0x');
              }
              this.applyNativeSpeed(av, this.currentSpeed, false);
            } else {
              this.appliedNativeSpeedEnum = media.PlaybackSpeed.SPEED_FORWARD_1_00_X;
            }
          } else {
            // 鸿蒙 AVPlayer 直播流禁止 seek / setSpeed / loop，否则易触发 5400102/5400106
            this.pendingSeekMs = 0;
            this.pendingSeekIsAutoResume = false;
          }
          this.applyAvOutputVolume(av);
          this.applyAvLoudnessGain(av);
        } catch (_pe) {
        }
        if (!this.liveStreamMode && this.pendingSeekMs > 500) {
          // 必须先以原生流真实时长二次校验起播 seek：自动续播落在片尾/已看完区间直接归零，杜绝停在结尾仅播一秒
          const rawPendingMs: number = Math.floor(this.pendingSeekMs);
          const wasAutoResume: boolean = this.pendingSeekIsAutoResume;
          this.pendingSeekMs = 0;
          this.pendingSeekIsAutoResume = false;
          const nativeDurMs: number = this.resolveNativeOrTotalDurationMs(av);
          const reconciledMs: number = reconcileResumeWithActualDuration(rawPendingMs, nativeDurMs, wasAutoResume);
          const dropNearEnd: boolean = !this.firstFrameEmitted &&
            !this.recoveringMidPlayback &&
            shouldDropStartupSeekNearEnd(reconciledMs, nativeDurMs);
          const targetSeekMs: number = dropNearEnd ? 0 : reconciledMs;
          if (targetSeekMs <= 500) {
            this.initialSeekTargetMs = 0;
            this.postPlayVerifySeekMs = 0;
            this.lastKnownPosMs = 0;
            this.lastPosWallTs = Date.now();
            DiagLog.record(
              'PLAYER',
              'prepared reset end-seek raw=' + String(rawPendingMs) +
                ' dur=' + String(nativeDurMs) +
                ' auto=' + (wasAutoResume ? '1' : '0') +
                ' dropNearEnd=' + (dropNearEnd ? '1' : '0') + ' -> 0'
            );
            if (wasAutoResume || dropNearEnd) {
              this.callbacks.onTimeUpdate(0);
            }
          } else {
            // 必须先完成 prepared 态 seek 再 play()，避免 HiStreamer 并发 play() 冲掉定位或从 00:00 抢播
            this.initialSeekTargetMs = targetSeekMs;
            this.postPlayVerifySeekMs = targetSeekMs;
            this.lastKnownPosMs = targetSeekMs;
            this.lastPosWallTs = Date.now();
            this.seekPending = true;
            this.seekTargetMs = targetSeekMs;
            this.seekStartTs = Date.now();
            try {
              // 播中自愈 / 切画质 / 断点续播使用 SEEK_CLOSEST 精确对齐目标时间点，杜绝长 GOP 视频向前回跳 3~10 秒
              av.seek(targetSeekMs, this.resolveNativeSeekMode());
              if (this.autoPlayNextPrepare && !this.userPausedIntent) {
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
        }
        this.syncPitchAudioSidecar();
        if (this.autoPlayNextPrepare && !this.userPausedIntent) {
          if (!deferredPlayForSeek) {
            this.startPreparedPlayback(av, boundGen, boundAttempt);
          }
        } else {
          this.autoPlayNextPrepare = false;
          this.clearStartupWatchdog();
          this.callbacks.onBuffering(false);
          if (this.userPausedIntent) {
            this.currentState = 'paused';
            this.callbacks.onStateChange('paused');
          }
          if (AvPlayerController.activeOwner === this || this.remoteCastActive) {
            this.flushDeferredAvSession(boundGen);
          }
        }
      } else if (state === 'playing') {
        this.syncCompactPlayback(true);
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
        this.applyAvOutputVolume(av);
        this.applyAvLoudnessGain(av);
        if (shouldSyncNativeSpeedOnResume(
          this.liveStreamMode,
          'playing',
          this.currentSpeed,
          this.nativePlayerSpeedDirty,
          this.appliedNativeSpeedEnum,
          this.mapSpeed(this.currentSpeed),
          this.speedChangePending
        )) {
          this.applyNativeSpeed(av, this.currentSpeed, false);
        }
        this.syncPitchAudioSidecar();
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
                av.seek(verifyTarget, this.resolveNativeSeekMode());
              }
            }
          } catch (_vse) {
          }
        }
        if (this.avSessionEnabled) {
          if (this.canPlayInBackground() || this.remoteCastActive) {
            this.flushDeferredAvSession(boundGen);
            void AvPlayerController.acquireBackgroundTask(AvPlayerController.appInBackground);
          } else if (SystemMediaBridge.getSharedSession() === null || !SystemMediaBridge.isSharedSessionActivated() ||
            SystemMediaBridge.getSharedSessionOwner() !== this) {
            if (AvPlayerController.appInBackground) {
              this.flushDeferredAvSession(boundGen);
            } else {
              this.scheduleDeferredAvSession(boundGen);
            }
          } else {
            void this.syncAvSessionState(true, this.getFastResumePosMs());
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
        this.syncCompactPlayback(false);
        this.pitchSidecar.pauseImmediate();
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
          this.applyAvOutputVolume(av);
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
        void this.syncAvSessionState(false, this.getFastResumePosMs());
        this.syncPitchAudioSidecar();
        if (!this.remoteCastActive && !this.recoveringMidPlayback &&
          (AvPlayerController.activeOwner === this || AvPlayerController.activeOwner === null)) {
          AvPlayerController.scheduleReleaseBackgroundTask(2500);
        }
      } else if (state === 'stopped') {
        this.pitchSidecar.pauseImmediate();
        this.syncPitchAudioSidecar();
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
        this.pitchSidecar.pauseImmediate();
        this.syncPitchAudioSidecar();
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
      SleepTimerManager.shared().checkDeadlineThrottled();
      if (!this.liveStreamMode && this.postPlayVerifySeekMs > 2000 && this.currentState === 'playing') {
        const verifyTarget: number = this.postPlayVerifySeekMs;
        this.postPlayVerifySeekMs = 0;
        if (timeMs < 1200) {
          DiagLog.record('PLAYER', 'timeUpdate seek verify cur=' + String(Math.floor(timeMs)) + ' -> ' + String(verifyTarget));
          this.seekPending = true;
          this.seekTargetMs = verifyTarget;
          this.seekStartTs = Date.now();
          try {
            av.seek(verifyTarget, this.resolveNativeSeekMode());
          } catch (_tvse) {
          }
          return;
        }
      }
      if ((this.awaitingInitialSeekPlay || this.pendingSeekMs > 1500 || (this.bgRecovering && this.lastKnownPosMs > 2000)) &&
        timeMs < 1500) {
        return;
      }
      const now: number = Date.now();
      if (shouldSuppressTimeUpdateDuringSeek({
        seekPending: this.seekPending,
        seekTargetMs: this.seekTargetMs,
        seekStartTs: this.seekStartTs,
        timeMs: timeMs,
        nowTs: now,
        currentSpeed: this.currentSpeed,
        isPlaying: this.currentState === 'playing'
      })) {
        return;
      }
      // 须在 markFirstFrameRendered 与更新 lastKnownPosMs 之前拦截断流 EOF 瞬间无 seek 情况下进度条突然贴齐片尾的异常跳变，
      // 彻底保护从未看过的视频起播首帧前断流时不误标首帧或跳过 evaluatePrematureCompleted
      const totalDurForJump: number = this.resolveTotalDurationMs(av);
      if (shouldIgnoreSuddenEofTimeJump({
        liveStreamMode: this.liveStreamMode,
        seekPending: this.seekPending,
        timeMs: timeMs,
        totalDurMs: totalDurForJump,
        lastKnownPosMs: this.lastKnownPosMs,
        lastPosWallTs: this.lastPosWallTs,
        currentSpeed: this.currentSpeed,
        resumeAnchorPosMs: this.resumeAnchorPosMs,
        resumeStartedTs: this.resumeStartedTs,
        resumeGuardUntilTs: this.resumeGuardUntilTs,
        nowTs: now
      })) {
        DiagLog.record('PLAYER', 'ignore eof timeUpdate jump ' + String(this.lastKnownPosMs) + '->' + String(Math.floor(timeMs)) + '/' + String(totalDurForJump));
        return;
      }
      if (timeMs > 0 && !this.firstFrameEmitted) {
        this.markFirstFrameRendered(this.loadGen);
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
        if (shouldClearSeekPendingOnTimeAdvance({
          seekPending: this.seekPending,
          seekTargetMs: this.seekTargetMs,
          seekStartTs: this.seekStartTs,
          timeMs: timeMs,
          nowTs: now,
          currentSpeed: this.currentSpeed,
          isPlaying: this.currentState === 'playing'
        })) {
          this.seekPending = false;
          this.seekTargetMs = -1;
          if (this.seekWatchdogTimer >= 0) {
            clearTimeout(this.seekWatchdogTimer);
            this.seekWatchdogTimer = -1;
          }
          if (this.callbacks.onSeekDone !== undefined) {
            this.callbacks.onSeekDone(timeMs);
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
        this.syncPitchAudioSidecar();
      }
      this.pitchSidecar.onTimeUpdate(timeMs, this.currentState === 'playing');
      this.callbacks.onTimeUpdate(timeMs);
    });

    av.on('seekDone', (seekDoneTime: number) => {
      if (!this.isCurrentEventSource(av)) {
        return;
      }
      this.clearInitialSeekTimer();
      const prevSeekTarget: number = this.seekTargetMs;
      const prevSeekStartTs: number = this.seekStartTs;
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
        if (this.pendingNextSeekMs < 0 && SystemMediaBridge.getSharedSession() !== null && this.avSessionEnabled &&
          AvPlayerController.isActiveOrSessionOwner(this)) {
          void this.syncAvSessionState(this.currentState === 'playing', this.lastKnownPosMs);
        }
      }
      if (prevSeekTarget >= 0 && syncedDonePos) {
        const costMs: number = prevSeekStartTs > 0 ? Math.max(0, Date.now() - prevSeekStartTs) : 0;
        const deltaMs: number = this.lastKnownPosMs - prevSeekTarget;
        const seekMsg: string = 'seekDone mode=' + this.currentDashMode +
          ' target=' + String(prevSeekTarget) +
          ' landed=' + String(this.lastKnownPosMs) +
          ' delta=' + String(deltaMs) +
          ' cost=' + String(costMs) + 'ms';
        DiagLog.record('PLAYER', seekMsg);
        hilog.info(0x0000, 'BalaPlayer', '%{public}s', seekMsg);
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
        const settledSeekMs: number = syncedDonePos
          ? this.lastKnownPosMs
          : (prevSeekTarget >= 0 ? prevSeekTarget : this.lastKnownPosMs);
        if (this.callbacks.onSeekDone !== undefined) {
          this.callbacks.onSeekDone(settledSeekMs);
        }
        if (syncedDonePos) {
          this.pitchSidecar.onSeek(this.lastKnownPosMs);
          this.syncPitchAudioSidecar();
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
      // 严禁在 speedDone 瞬间读取滞后的 av.currentTime 覆写 WSOLA 侧路主时钟（此时 AudioSink 尚未完成排空，读值落后 200~550ms），交由后续真实 timeUpdate 自然对齐
      const queued: number = this.pendingNativeSpeed;
      this.pendingNativeSpeed = -1;
      if (queued > 0 && this.mapSpeed(queued) !== this.appliedNativeSpeedEnum) {
        if (speedEnum !== media.PlaybackSpeed.SPEED_FORWARD_1_00_X ||
          this.mapSpeed(queued) !== media.PlaybackSpeed.SPEED_FORWARD_1_00_X) {
          this.nativePlayerSpeedDirty = true;
          this.nativePlayerEverNonDefaultSpeed = true;
        }
        const stNow: string = this.getNativeState(av);
        if (stNow === 'prepared' || stNow === 'playing' || stNow === 'paused') {
          this.applyNativeSpeed(av, queued, true);
        }
      } else if (this.sourceGen > 0) {
        this.nativePlayerSpeedDirty = speedEnum !== media.PlaybackSpeed.SPEED_FORWARD_1_00_X;
        if (speedEnum === media.PlaybackSpeed.SPEED_FORWARD_1_00_X) {
          this.postResetDirtySpeedPending = false;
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
        if (SystemMediaBridge.getSharedSession() !== null && SystemMediaBridge.getSharedSessionOwner() === this && this.avSessionEnabled) {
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
        this.pitchSidecar.pauseImmediate();
        this.syncPitchAudioSidecar();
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
        // 起播/切画质刚完成、拖拽定位、长按临时倍速或本地离线播放期间不计入永久降画质卡顿
        const inWarmupWindow: boolean = this.loadStartTs > 0 && (now - this.loadStartTs) < 4000;
        if (!this.liveStreamMode && !shouldAllowLocalPlaybackRecoverySkipApi(this.currentDashMode) &&
          shouldAllowStutterDowngradeNow(this.longPressBoostActive, now, this.longPressBoostReleaseGraceUntilTs) &&
          PrefsStore.settings().autoDowngradeStutter &&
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
        this.syncPitchAudioSidecar();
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
      if (shouldSyncPlayingOnFirstFrame(
        this.userPausedIntent,
        this.autoPlayNextPrepare,
        this.pendingPlayPauseIntent,
        this.currentState
      )) {
        this.currentState = 'playing';
        this.callbacks.onStateChange('playing');
        this.syncPipPlaybackStatus(true);
      }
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
          this.pitchSidecar.pauseImmediate();
          if (realSt === 'playing') {
            try {
              void av.pause().catch(() => {});
            } catch (_pe) {
            }
          }
          this.clearResumeVerifyWatchdog();
          this.clearPauseVerifyWatchdog();
          this.clearPendingPlayPauseIntent();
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

    this.syncAmplitudeSubscription(av);
  }

  private pickStage1SafeTrack(
    bundle: PlayStreamBundle,
    currentLadder: VideoStreamTrack[],
    quickTrack: VideoStreamTrack | null,
    cfg: AppSettings
  ): VideoStreamTrack {
    return PlaybackTransport.pickStage1SafeTrack(
      bundle,
      currentLadder,
      quickTrack,
      cfg,
      this.exactQualityActive,
      this.fallbackTargetQuality,
      SafeArea.isDisplayDolbyVisionSupported(),
      SafeArea.isDisplayHdrSupported()
    );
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
    this.pitchSidecar.pauseImmediate();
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
      const hasProxyErr: boolean = this.activeDashSid > 0 && LocalMpdServer.shared().hasSessionUpstreamError(this.activeDashSid);
      const ramHits: number = this.activeDashSid > 0 ? LocalMpdServer.shared().getSessionRamHitCount(this.activeDashSid) : 0;
      if (shouldPenalizeCdnOnProxyError({
        hasUpstreamError: hasProxyErr,
        ramHits: ramHits,
        firstFrameEmitted: this.firstFrameEmitted,
        errorMsg: msg
      })) {
        this.reportActiveHostsFailed('proxy-error-stage' + String(this.fallbackStage));
      }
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
      const stage1Cfg: AppSettings = PrefsStore.settings();
      let safeTrack: VideoStreamTrack = this.pickStage1SafeTrack(b, ladder, qt, stage1Cfg);
      // 第一阶段可能已经从杜比切到 HDR，或从 AV1 切到 HEVC。按实际重试轨道重新安排下一档。
      if (this.fallbackAltTrack !== null) {
        this.prepareHdrFallback(b, safeTrack, a, stage1Cfg);
      }
      // 若直连目标轨仍需本机代理完成 Profile 8 dvh1->hvc1 init 归一化，继续保留代理模式防绕过归一化
      let effectiveStage1Mode: string = nextMode;
      if (effectiveStage1Mode === 'direct' && !SafeArea.isDisplayDolbyVisionSupported() &&
        needsDolbyVisionBaseLayerNormalize(safeTrack.codecs)) {
        effectiveStage1Mode = 'proxy';
      }
      // 直连模式优先使用接口原始签名 URL（不经 Tier4 跨节点主机名改写，防止 403 Forbidden）
      if (effectiveStage1Mode === 'direct') {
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
      const stage1DvMode: string = PrefsStore.settings().dolbyVisionMode;
      const stage1IsHdr: boolean = isHdrTrack(safeTrack) &&
        isDolbyVisionTrackPlayable(safeTrack, SafeArea.isDisplayDolbyVisionSupported(), stage1DvMode);
      if (this.callbacks.onQualityChanged !== undefined) {
        this.callbacks.onQualityChanged(safeTrack.id, safeTrack.label);
      }
      this.notifyHdrState(stage1IsHdr);
      void this.loadDashSession(gen, nextAttempt, b, stage1Ladder, a, null, effectiveStage1Mode, true, stage1IsHdr);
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
      this.activeTargetTrackWidth = altTrack.width;
      this.activeTargetTrackHeight = altTrack.height;
      this.activePrimaryVideoUrl = altTrack.baseUrl;
      this.pendingUpgradeTarget = null;
      if (this.callbacks.onQualityChanged !== undefined) {
        this.callbacks.onQualityChanged(altTrack.id, altTrack.label);
      }
      this.notifyHdrState(altIsHdr);
      DiagLog.record('PLAYER', 'fallback -> stage2 alt-dash qn=' + String(altTrack.id) + ' codecs=' + altTrack.codecs);
      void this.loadDashSession(gen, nextAttempt, altBundle, [altTrack], altAudio, null, 'proxy', true, altIsHdr);
      return;
    }

    // 纯音频多级兜底队列：剩余 CDN -> 原始签名 URL -> 标准 AAC 降档 (30280/30232/30216) -> durl
    if (this.pureAudioStream && this.pureAudioFallbackQueue.length > 0) {
      if (this.activePrimaryVideoUrl !== '') {
        NetUtil.reportHostFailure(this.activePrimaryVideoUrl);
      }
      const nextAudioCand: PureAudioCandidate | undefined = this.pureAudioFallbackQueue.shift();
      if (nextAudioCand !== undefined && nextAudioCand.url !== '') {
        this.isBufferingNow = true;
        this.callbacks.onBuffering(true);
        const nextAttempt: number = ++this.attemptGen;
        this.activeSourceDirectUrl = nextAudioCand.url;
        DiagLog.record('PLAYER', 'fallback -> pure-audio ' + nextAudioCand.stageTag + ' qn=' + String(nextAudioCand.trackId));
        void this.loadDirectUrlInternal(gen, nextAttempt, nextAudioCand.url, this.pendingSeekMs, true);
        return;
      }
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
          } else if (this.pureAudioStream && this.callbacks.onRefreshStream !== undefined &&
            !this.recoveringMidPlayback && this.midRecoveryCount < 1) {
            void this.recoverPlaybackAt(this.getBestResumePosMs(), 'pure-audio-all-candidates-failed', true, false);
          } else {
            DiagLog.record('PLAYER', 'unrecovered error (no mp4 fallback): ' + msg);
            this.callbacks.onError(msg);
          }
        }).catch(() => {
          if (this.disposed || gen !== this.loadGen || nextAttempt !== this.attemptGen) {
            return;
          }
          if (this.pureAudioStream && this.callbacks.onRefreshStream !== undefined &&
            !this.recoveringMidPlayback && this.midRecoveryCount < 1) {
            void this.recoverPlaybackAt(this.getBestResumePosMs(), 'pure-audio-all-candidates-failed', true, false);
          } else {
            DiagLog.record('PLAYER', 'unrecovered error (mp4 resolver failed): ' + msg);
            this.callbacks.onError(msg);
          }
        });
        return;
      }
    }

    if (this.pureAudioStream && !this.recoveringMidPlayback &&
      this.callbacks.onRefreshStream !== undefined && this.midRecoveryCount < 1) {
      DiagLog.record('PLAYER', 'pure-audio fallbacks exhausted -> refresh stream via API');
      void this.recoverPlaybackAt(this.getBestResumePosMs(), 'pure-audio-all-candidates-failed', true, false);
      return;
    }

    DiagLog.record('PLAYER', 'unrecovered error: ' + msg);
    this.callbacks.onError(msg);
  }

  setMetadata(title: string, author: string, cover: string, durationMs: number): void {
    const cleanDur: number = Number.isFinite(durationMs) && durationMs > 0 ? Math.floor(durationMs) : 0;
    if (isSameMediaMetadata(
      this.currentTitle, this.currentAuthor, this.currentCover, this.currentDurationMs,
      title, author, cover, cleanDur
    )) {
      return;
    }
    this.currentTitle = title;
    this.currentAuthor = author;
    this.currentCover = cover;
    this.currentDurationMs = cleanDur;
    this.metadataAssetId = 'balabala_' + String(++AvPlayerController.avSessionAssetSeq);
    this.metadataDirty = true;
    // 合并同次切视频期间连续触发的 3~4 次 setMetadata，避免在系统 AVSession 串行队列堆积过期封面下载
    if (SystemMediaBridge.getSharedSession() !== null && SystemMediaBridge.getSharedSessionOwner() === this && this.avSessionEnabled) {
      this.clearMetadataSyncTimer();
      const genSnap: number = this.loadGen;
      this.metadataSyncTimer = setTimeout(() => {
        this.metadataSyncTimer = -1;
        if (!this.disposed && genSnap === this.loadGen && this.avSessionEnabled &&
          SystemMediaBridge.getSharedSession() !== null && SystemMediaBridge.getSharedSessionOwner() === this) {
          void this.ensureAvSession();
        }
      }, 350);
    }
  }

  private cloneTrackWithCdn(t: VideoStreamTrack, cfg: AppSettings, isAudio: boolean): VideoStreamTrack {
    return PlaybackTransport.cloneTrackWithCdn(t, cfg, isAudio);
  }

  private codecFamilyOf(codecs: string): string {
    return PlaybackTransport.codecFamilyOf(codecs);
  }

  private buildVideoLadder(
    rawTracks: VideoStreamTrack[],
    targetTrack: VideoStreamTrack,
    cfg: AppSettings
  ): VideoStreamTrack[] {
    return PlaybackTransport.buildVideoLadder(rawTracks, targetTrack, cfg);
  }

  private pickQuickStartTrack(ladder: VideoStreamTrack[], targetTrack: VideoStreamTrack): VideoStreamTrack | null {
    return PlaybackTransport.pickQuickStartTrack(ladder, targetTrack, NetUtil.isCellular());
  }

  /** 标记紧随其后的 playBundle / loadDirectUrl 起播 seek 属于自动断点续播（供 prepared 态按原生流时长二次防片尾校验，消费一次即自动复位） */
  setNextStartAutoResume(enabled: boolean): void {
    this.nextStartAutoResume = enabled === true;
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
    preferredAudioQn: number = 0,
    startIsAutoResume: boolean = false
  ): Promise<VideoStreamTrack | null> {
    const effectiveAutoResume: boolean = startIsAutoResume || this.nextStartAutoResume;
    this.nextStartAutoResume = false;
    if (this.disposed) {
      return null;
    }
    await this.ensureCreated();
    if (this.disposed) {
      return null;
    }
    const prevPureAudio: boolean = this.pureAudioStream;
    const willPureAudio: boolean = audioOnly && bundle.dashAudios.length > 0;
    const curAvState: string = this.player !== null ? this.getNativeState(this.player) : this.currentState;
    const effectiveRebuild: boolean = shouldRebuildPlayerForPureAudioSwitch(
      forceRebuild,
      prevPureAudio,
      willPureAudio,
      this.playerLastHdrMode,
      curAvState,
      this.hadFatalError
    );
    const gen: number = ++this.loadGen;
    const attempt: number = ++this.attemptGen;
    this.audioOnlyActive = audioOnly;
    this.liveStreamMode = false;
    this.liveCandidates = [];
    this.loudnessCtrl.resetForSource(false, PrefsStore.settings().liveAudioBoostMode);
    this.syncAmplitudeSubscription(this.player);
    this.notifyLiveLoudnessGain(0.0);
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
    this.clearPendingPlayPauseIntent();
    this.clearPauseVerifyWatchdog();
    this.bgAutoRecoverCount = 0;
    this.bgRecovering = false;
    if (SystemMediaBridge.getSharedSession() !== null && this.avSessionEnabled &&
      AvPlayerController.isActiveOrSessionOwner(this)) {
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
    this.initialSeekTargetMs = 0;
    this.postPlayVerifySeekMs = 0;
    this.currentDurationMs = bundle.durationMs > 0 ? Math.floor(bundle.durationMs) : 0;
    const effectiveStartMs: number = this.recoveringMidPlayback
      ? Math.max(0, Math.floor(startMs))
      : sanitizeStartupStartPosMs(startMs, this.currentDurationMs);
    this.lastKnownPosMs = effectiveStartMs;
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
    this.pureAudioFallbackQueue = [];
    this.activeSourceFetchedAtMs = Date.now();
    this.pendingSeekMs = effectiveStartMs;
    this.pendingSeekIsAutoResume = effectiveAutoResume && effectiveStartMs > 0;

    // 仅音频模式（听视频 / 独立听）：只拉取 DASH 音频轨，大幅省流并支持后台持续播放；
    // 完整保留全量 CDN 候选、原始签名 URL、标准 AAC 降档（30280/30232/30216）与 MP4 懒解析兜底，杜绝冷启动单节点失败断链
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
      this.pureAudioFallbackQueue = buildPureAudioCandidateQueue(
        bundle.dashAudios,
        pickedAudioOnly.id,
        audioUrl,
        orderedAudioUrls,
        this.fallbackDirectUrl
      );
      // 保留 fallbackDirectResolver 作最终兜底（清空 fallbackDirectUrl 防止 Stage 3 提前消费覆盖 resolver）
      this.fallbackDirectUrl = '';
      this.activeSourceFallbackDirectUrl = this.pureAudioFallbackQueue.length > 0
        ? this.pureAudioFallbackQueue[0].url
        : audioUrl;
      this.activeSourceDirectUrl = audioUrl;
      await this.loadDirectUrlInternal(gen, attempt, audioUrl, effectiveStartMs, effectiveRebuild, false, effectiveAutoResume);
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
      const dvMode: string = cfg.dolbyVisionMode ?? DOLBY_VISION_MODE_COMPAT;
      const rawBest: VideoStreamTrack = this.pickBestVideoTrack(
        bundle.dashVideos,
        effectiveTarget,
        cfg.preferVideoCodec,
        allowAutoHdr,
        cfg.hdrPlayEnabled,
        exactQuality
      );
      if (!isDolbyVisionTrackPlayable(rawBest, dvSupported, dvMode)) {
        // 极端兜底：若片源所有 DASH 轨均为不可直播的杜比视界（如仅 Profile 5），优先回退至标准 SDR MP4 避免偏紫偏绿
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
          await this.loadDirectUrlInternal(gen, attempt, sdrMp4Url, effectiveStartMs, effectiveRebuild, false, effectiveAutoResume);
          return null;
        }
        // 只有不兼容的杜比轨且无普通视频可回退时，禁止把 Profile 5 当 SDR 送去解码。
        this.notifyHdrState(false);
        this.callbacks.onError('当前设备无法播放此杜比视界片源，暂无兼容清晰度');
        return null;
      }
      if (isDolbyVisionQuality(effectiveTarget) && !isDolbyVisionTrack(rawBest)) {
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
            ' dvMode=' + dvMode +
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
      const targetIsHdr: boolean = isHdrTrack(targetTrack) && isDolbyVisionTrackPlayable(targetTrack, dvSupported, dvMode);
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
      if (targetIsHdr || isDolbyVisionTrack(targetTrack)) {
        this.prepareHdrFallback(bundle, rawBest, audioTrack, cfg);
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
      await this.loadDirectUrlInternal(gen, attempt, directUrl, effectiveStartMs, effectiveRebuild, false, effectiveAutoResume);
      return (targetTrack !== null && targetTrack.id <= 64) ? targetTrack : null;
    }

    if (videoLadder.length > 0 && targetTrack !== null) {
      const dvModeNow: string = cfg.dolbyVisionMode ?? DOLBY_VISION_MODE_COMPAT;
      const allowTargetHdr: boolean = isHdrTrack(targetTrack) &&
        isDolbyVisionTrackPlayable(targetTrack, SafeArea.isDisplayDolbyVisionSupported(), dvModeNow);
      if (this.callbacks.onQualityChanged !== undefined) {
        this.callbacks.onQualityChanged(targetTrack.id, targetTrack.label);
      }
      this.notifyHdrState(allowTargetHdr);
      // 单轨目标 MPD 直出目标清晰度，配合流式 RAM 预热 + 多 CDN 故障转移加速代理，保证首帧清晰无切轨滞留
      const compactLadder: VideoStreamTrack[] = [targetTrack];
      this.activeVideoLadder = compactLadder;
      this.activePrimaryVideoUrl = targetTrack.baseUrl;
      this.fallbackProxyBundle = bundle;
      this.fallbackProxyLadder = compactLadder;
      this.fallbackProxyAudio = audioTrack;
      this.fallbackProxyQuickTrack = null;
      const dashRebuild: boolean = effectiveRebuild ||
        shouldRebuildAvPlayerForHdrTransition(this.playerLastHdrMode, allowTargetHdr);
      await this.loadDashSession(gen, attempt, bundle, compactLadder, audioTrack, null, 'proxy', dashRebuild, allowTargetHdr);
      return targetTrack;
    }

    if (this.fallbackDirectUrl !== '') {
      this.fallbackStage = 3;
      this.notifyHdrState(false);
      const directUrl: string = this.fallbackDirectUrl;
      this.activeSourceDirectUrl = directUrl;
      this.fallbackDirectUrl = '';
      await this.loadDirectUrlInternal(gen, attempt, directUrl, effectiveStartMs, effectiveRebuild, false, effectiveAutoResume);
      return null;
    }
    this.notifyHdrState(false);
    this.callbacks.onError('未获取到可用视频流');
    return null;
  }

  private pickBestAudioTrack(tracks: VideoStreamTrack[], targetAudioQn: number): VideoStreamTrack {
    return PlaybackTransport.pickBestAudioTrack(tracks, targetAudioQn);
  }

  private prepareHdrFallback(
    bundle: PlayStreamBundle, track: VideoStreamTrack, audio: VideoStreamTrack | null, cfg: AppSettings
  ): void {
    const alt: VideoStreamTrack | null = isHdrTrack(track) || isDolbyVisionTrack(track)
      ? this.pickHdrFallbackTrack(bundle.dashVideos, track, cfg.preferVideoCodec, cfg) : null;
    this.fallbackAltTrack = alt;
    this.fallbackAltBundle = alt !== null ? bundle : null;
    this.fallbackAltAudio = alt !== null ? audio : null;
  }

  private pickHdrFallbackTrack(
    tracks: VideoStreamTrack[],
    failedTrack: VideoStreamTrack,
    preferCodec: string,
    cfg: AppSettings
  ): VideoStreamTrack | null {
    return PlaybackTransport.pickHdrFallbackTrack(
      tracks, failedTrack, preferCodec, cfg, SafeArea.isDisplayHdrSupported()
    );
  }

  private pickBestVideoTrack(
    tracks: VideoStreamTrack[],
    targetQn: number,
    preferCodec: string = 'auto',
    allowAutoHdr: boolean = false,
    hdrEnabled: boolean = true,
    exactQuality: boolean = false
  ): VideoStreamTrack {
    return PlaybackTransport.pickBestVideoTrack(
      tracks,
      targetQn,
      preferCodec,
      allowAutoHdr,
      hdrEnabled,
      exactQuality,
      SafeArea.isDisplayDolbyVisionSupported(),
      SafeArea.isDisplayHdrSupported(),
      PrefsStore.settings().dolbyVisionMode
    );
  }

  private async loadDashSession(
    gen: number,
    attempt: number,
    bundle: PlayStreamBundle,
    videoLadder: VideoStreamTrack[],
    audioTrack: VideoStreamTrack | null,
    quickStartTrack: VideoStreamTrack | null,
    dashMode: string,
    forceRebuild: boolean = false,
    requireVirginForHdr: boolean = false
  ): Promise<void> {
    await this.enqueueOp(async () => {
      if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen) {
        return;
      }
      try {
        this.pitchSidecar.resetForNewSource();
        this.cancelActiveDashSession();
        this.currentDashMode = dashMode === 'proxy' ? 'proxy' : 'direct';
        const av: media.AVPlayer | null = await this.prepareIdlePlayer(forceRebuild, requireVirginForHdr);
        if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen || av === null) {
          return;
        }
        const isSeekStart: boolean = this.pendingSeekMs > 1500;
        await LocalMpdServer.shared().ensureHealthy();
        let mpdUrl: string = '';
        if (dashMode === 'hybrid') {
          mpdUrl = await LocalMpdServer.shared().publishHybridDashSession(
            bundle,
            videoLadder,
            audioTrack,
            this.currentSpeed,
            this.compactBufferMode
          );
        } else if (dashMode === 'proxy') {
          mpdUrl = await LocalMpdServer.shared().publishProxyDashSession(
            bundle,
            videoLadder,
            audioTrack,
            isSeekStart,
            this.currentSpeed,
            this.compactBufferMode
          );
        } else {
          mpdUrl = await LocalMpdServer.shared().publishDirectDashSession(bundle, videoLadder, audioTrack);
        }
        if (mpdUrl === '') {
          await LocalMpdServer.shared().restart();
          if (dashMode === 'proxy') {
            mpdUrl = await LocalMpdServer.shared().publishProxyDashSession(
              bundle,
              videoLadder,
              audioTrack,
              isSeekStart,
              this.currentSpeed,
              this.compactBufferMode
            );
          } else {
            mpdUrl = await LocalMpdServer.shared().publishDirectDashSession(bundle, videoLadder, audioTrack);
          }
        }
        const sidMatch: RegExpMatchArray | null = mpdUrl.match(/\/stream_(\d+)\.mpd/);
        const publishedSid: number = (sidMatch !== null && sidMatch.length > 1)
          ? Number(sidMatch[1])
          : (mpdUrl !== '' ? LocalMpdServer.shared().lastSessionId() : 0);
        if (shouldCancelOrphanDashSession({
          publishedSid: publishedSid,
          disposed: this.disposed,
          gen: gen,
          currentLoadGen: this.loadGen,
          attempt: attempt,
          currentAttemptGen: this.attemptGen,
          playerStillMatches: this.player === av
        })) {
          LocalMpdServer.shared().cancelSession(publishedSid);
          return;
        }
        if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen || this.player !== av) {
          return;
        }
        if (this.activeDashSid > 0 && this.activeDashSid !== publishedSid) {
          LocalMpdServer.shared().cancelSession(this.activeDashSid);
        }
        this.activeDashSid = publishedSid;
        if (mpdUrl === '') {
          this.handlePlaybackError(gen, attempt, '本机 MPD 服务启动失败');
          return;
        }
        const cfgNow: AppSettings = PrefsStore.settings();
        const startTrack: VideoStreamTrack = quickStartTrack !== null
          ? quickStartTrack
          : videoLadder[videoLadder.length - 1];
        // 按华为官方流媒体优化标准：同时显式配置 preferredBufferDuration（环形缓冲上限）与
        // preferredBufferDurationForPlaying（起播/拖动复播水位线），彻底消除未设置复播水线时
        // HiStreamer 在拖动进度条后退回 5~15 秒重缓冲等待的卡顿问题
        const bufPlan: DashBufferStrategy = resolveDashPlaybackBufferStrategy({
          trackId: startTrack.id,
          width: startTrack.width,
          height: startTrack.height,
          bandwidth: startTrack.bandwidth,
          bufferDurationSec: cfgNow.bufferDurationSec,
          compactBufferMode: this.compactBufferMode,
          smoothPriority: cfgNow.smoothPriority,
          isCellular: NetUtil.isCellular()
        });
        const src: media.MediaSource = media.createMediaSourceWithUrl(mpdUrl, this.buildHeaders());
        const wantHdr: boolean = this.activeIsHdr && SafeArea.isDisplayHdrSupported();
        const strategy: media.PlaybackStrategy = {
          preferredBufferDuration: bufPlan.preferredBufferDuration,
          preferredBufferDurationForPlaying: bufPlan.preferredBufferDurationForPlaying,
          showFirstFrameOnPrepare: resolveShowFirstFrameOnPrepare({
            pureAudioStream: this.pureAudioStream,
            isLiveStream: false,
            pendingSeekMs: this.pendingSeekMs,
            autoPlayNextPrepare: this.autoPlayNextPrepare,
            playerShowCover: cfgNow.playerShowCover
          }),
          preferredHdr: wantHdr
        };
        if (startTrack.width > 0 && startTrack.height > 0) {
          strategy.preferredWidth = startTrack.width;
          strategy.preferredHeight = startTrack.height;
        }
        this.sourceGen = gen;
        this.activeAttemptGen = attempt;
        this.prepareStarted = false;
        this.playerLastHdrMode = (this.activeIsHdr || wantHdr) ? AVPLAYER_HDR_MODE_HDR : AVPLAYER_HDR_MODE_SDR;
        await av.setMediaSource(src, strategy);
        if (shouldCancelOrphanDashSession({
          publishedSid: publishedSid,
          disposed: this.disposed,
          gen: gen,
          currentLoadGen: this.loadGen,
          attempt: attempt,
          currentAttemptGen: this.attemptGen,
          playerStillMatches: this.player === av
        })) {
          LocalMpdServer.shared().cancelSession(publishedSid);
          if (this.activeDashSid === publishedSid) {
            this.activeDashSid = 0;
          }
          return;
        }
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
    isLiveStream: boolean = false,
    startIsAutoResume: boolean = false
  ): Promise<void> {
    if (url === '') {
      return;
    }
    this.pendingSeekMs = isLiveStream ? 0 : startMs;
    this.pendingSeekIsAutoResume = !isLiveStream && startIsAutoResume && startMs > 0;
    await this.enqueueOp(async () => {
      if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen) {
        return;
      }
      try {
        this.pitchSidecar.resetForNewSource();
        this.cancelActiveDashSession();
        if (this.activeIsHdr) {
          this.notifyHdrState(false);
        }
        const isLocal: boolean = !isLiveStream && isLocalMediaSource(url);
        const localPath: string = isLocal ? normalizeLocalFilePath(url) : '';
        this.currentDashMode = isLiveStream ? 'live' : (isLocal ? 'local' : 'mp4');
        this.activePrimaryVideoUrl = isLocal ? localPath : url;
        const directRebuild: boolean = forceRebuild ||
          shouldRebuildAvPlayerForHdrTransition(this.playerLastHdrMode, this.activeIsHdr);
        const av: media.AVPlayer | null = await this.prepareIdlePlayer(directRebuild, this.activeIsHdr);
        if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen || av === null) {
          return;
        }
        if (isLocal) {
          let opened: fileIo.File | null = null;
          try {
            if (localPath === '' || !fileIo.accessSync(localPath)) {
              this.hadFatalError = true;
              this.handlePlaybackError(gen, attempt, '本地缓存文件不存在或已被移除');
              return;
            }
            const st: fileIo.Stat = fileIo.statSync(localPath);
            if (st.size <= 0) {
              this.hadFatalError = true;
              this.handlePlaybackError(gen, attempt, '本地缓存文件为空或已损坏');
              return;
            }
            opened = fileIo.openSync(localPath, fileIo.OpenMode.READ_ONLY);
          } catch (fe) {
            this.hadFatalError = true;
            this.handlePlaybackError(gen, attempt, '打开本地缓存文件失败: ' + String(fe));
            return;
          }
          if (this.disposed || gen !== this.loadGen || attempt !== this.attemptGen || this.player !== av) {
            this.closeFdSafe(opened.fd);
            return;
          }
          const fdUrl: string = buildLocalFdUrl(opened.fd);
          this.sourceGen = gen;
          this.activeAttemptGen = attempt;
          this.prepareStarted = false;
          this.activeLocalFd = opened.fd;
          this.playerLastHdrMode = this.activeIsHdr ? AVPLAYER_HDR_MODE_HDR : AVPLAYER_HDR_MODE_SDR;
          DiagLog.record('PLAYER', 'loadLocal fd=' + String(opened.fd) + ' audioOnly=' + (this.pureAudioStream ? '1' : '0'));
          try {
            av.url = fdUrl;
          } catch (ue) {
            this.closeActiveLocalFd();
            this.sourceGen = 0;
            this.activeAttemptGen = 0;
            this.hadFatalError = true;
            this.handlePlaybackError(gen, attempt, '加载本地视频失败: ' + String(ue));
            return;
          }
          if (!this.disposed && gen === this.loadGen && attempt === this.attemptGen &&
            this.player === av && this.getNativeState(av) === 'initialized') {
            this.triggerPrepareIfReady(av, gen, attempt);
          }
          return;
        }
        const cfgNow: AppSettings = PrefsStore.settings();
        const isCell: boolean = NetUtil.isCellular();
        const src: media.MediaSource = media.createMediaSourceWithUrl(url, this.buildHeaders(isLiveStream));
        const directStrategy: media.PlaybackStrategy = {};
        if (isLiveStream) {
          const livePlan: LivePlaybackStrategyPlan = resolveLivePlaybackStrategy({
            url: url,
            compactBufferMode: this.compactBufferMode,
            pureAudioStream: this.pureAudioStream,
            isCellular: isCell,
            smoothPriority: cfgNow.smoothPriority,
            bufferDurationSec: cfgNow.bufferDurationSec
          });
          if (livePlan.preferredBufferDuration !== undefined) {
            directStrategy.preferredBufferDuration = livePlan.preferredBufferDuration;
          }
          if (livePlan.preferredBufferDurationForPlaying !== undefined) {
            directStrategy.preferredBufferDurationForPlaying = livePlan.preferredBufferDurationForPlaying;
          }
          if (livePlan.thresholdForAutoQuickPlay !== undefined) {
            directStrategy.thresholdForAutoQuickPlay = livePlan.thresholdForAutoQuickPlay;
          }
          directStrategy.showFirstFrameOnPrepare = livePlan.showFirstFrameOnPrepare;
          directStrategy.preferredHdr = livePlan.preferredHdr;
        } else {
          const directBuf: number = this.compactBufferMode
            ? 4
            : Math.min(20, Math.max(10, cfgNow.bufferDurationSec * 2));
          directStrategy.preferredBufferDuration = directBuf;
          directStrategy.preferredBufferDurationForPlaying = 0.15;
          directStrategy.showFirstFrameOnPrepare = resolveShowFirstFrameOnPrepare({
            pureAudioStream: this.pureAudioStream,
            isLiveStream: false,
            pendingSeekMs: this.pendingSeekMs,
            autoPlayNextPrepare: this.autoPlayNextPrepare,
            playerShowCover: cfgNow.playerShowCover
          });
          directStrategy.preferredHdr = !this.pureAudioStream && cfgNow.hdrPlayEnabled && SafeArea.isDisplayHdrSupported();
        }
        this.sourceGen = gen;
        this.activeAttemptGen = attempt;
        this.prepareStarted = false;
        this.playerLastHdrMode = this.activeIsHdr ? AVPLAYER_HDR_MODE_HDR : AVPLAYER_HDR_MODE_SDR;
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
    const initLiveGainDb: number = this.loudnessCtrl.resetForSource(true, PrefsStore.settings().liveAudioBoostMode);
    this.syncAmplitudeSubscription(this.player);
    this.notifyLiveLoudnessGain(initLiveGainDb);
    if (SystemMediaBridge.getSharedSession() !== null && this.avSessionEnabled &&
      AvPlayerController.isActiveOrSessionOwner(this)) {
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
    this.pendingSeekIsAutoResume = false;
    this.nextStartAutoResume = false;
    this.initialSeekTargetMs = 0;
    this.postPlayVerifySeekMs = 0;
    this.currentDurationMs = 0;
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
    this.clearPendingPlayPauseIntent();
    this.clearPauseVerifyWatchdog();
    this.bgAutoRecoverCount = 0;
    this.bgRecovering = false;
    this.activeDirectFailedBeforeFrame = false;
    this.loadStartTs = Date.now();
    this.pendingUpgradeTarget = null;
    this.activeVideoLadder = [];
    this.activeQualityId = 0;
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
    const liveForceRebuild: boolean = shouldRebuildAvPlayerForLiveStream(
      forceRebuild,
      this.nativePlayerSpeedDirty || this.nativePlayerEverNonDefaultSpeed
    );
    await this.loadDirectUrlInternal(gen, attempt, primaryUrl, 0, liveForceRebuild, true);
  }

  async loadDirectUrl(
    url: string,
    startMs: number = 0,
    autoPlay: boolean = true,
    forceRebuild: boolean = false,
    audioOnly: boolean = false,
    startIsAutoResume: boolean = false
  ): Promise<void> {
    const effectiveAutoResume: boolean = startIsAutoResume || this.nextStartAutoResume;
    this.nextStartAutoResume = false;
    const cleanUrl: string = isLocalMediaSource(url) ? normalizeLocalFilePath(url) : url.trim();
    if (this.disposed || cleanUrl === '') {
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
    this.loudnessCtrl.resetForSource(false, PrefsStore.settings().liveAudioBoostMode);
    this.syncAmplitudeSubscription(this.player);
    this.notifyLiveLoudnessGain(0.0);
    if (SystemMediaBridge.getSharedSession() !== null && this.avSessionEnabled &&
      AvPlayerController.isActiveOrSessionOwner(this)) {
      void this.syncAvSessionCommands();
    }
    this.liveCandidateIdx = 0;
    this.liveStallTimestamps = [];
    this.liveAutoRotateCount = 0;
    this.lastLiveRotateTs = 0;
    this.livePausedAtTs = 0;
    this.initialSeekTargetMs = 0;
    this.postPlayVerifySeekMs = 0;
    this.currentDurationMs = 0;
    const effectiveDirectStartMs: number = this.recoveringMidPlayback
      ? Math.max(0, Math.floor(startMs))
      : sanitizeStartupStartPosMs(startMs, this.currentDurationMs);
    this.lastKnownPosMs = effectiveDirectStartMs;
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
    this.clearPendingPlayPauseIntent();
    this.clearPauseVerifyWatchdog();
    this.bgAutoRecoverCount = 0;
    this.bgRecovering = false;
    this.activeDirectFailedBeforeFrame = false;
    this.loadStartTs = Date.now();
    this.pendingUpgradeTarget = null;
    this.activeVideoLadder = [];
    this.activeQualityId = 0;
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
    this.activeSourceDirectUrl = cleanUrl;
    this.activeSourceFallbackDirectUrl = cleanUrl;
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
    this.pureAudioFallbackQueue = [];
    this.activeSourceFetchedAtMs = Date.now();
    await this.loadDirectUrlInternal(gen, attempt, cleanUrl, effectiveDirectStartMs, forceRebuild, false, effectiveAutoResume);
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
    const intentAgeMs: number = this.pendingPlayPauseTs > 0 ? Math.max(0, Date.now() - this.pendingPlayPauseTs) : -1;
    const action: 'pause' | 'play' = this.userPausedIntent
      ? 'play'
      : resolveEffectiveToggleAction(st, this.pendingPlayPauseIntent, intentAgeMs);
    if (action === 'pause') {
      this.pause();
      return true;
    }
    return this.play();
  }

  pause(): void {
    this.syncCompactPlayback(false);
    this.pitchSidecar.pauseImmediate();
    this.clearFgHealthTimer();
    this.clearResumeVerifyWatchdog();
    this.clearPauseVerifyWatchdog();
    this.clearMidRecoveryWatchdogs();
    this.clearProgressStallWatchdog();
    this.pausedByAudioInterrupt = false;
    this.needsForegroundRecover = false;
    this.pausedForBgDisabled = false;
    const nowPauseTs: number = Date.now();
    this.userPausedIntent = true;
    this.userPausedAtTs = nowPauseTs;
    this.lastPosWallTs = nowPauseTs;
    if (this.isBufferingNow) {
      this.isBufferingNow = false;
      this.bufferingStartTs = 0;
    }
    const avRef: media.AVPlayer | null = this.player;
    const st: string = avRef !== null ? this.getNativeState(avRef) : this.currentState;
    const prevPending: PendingPlayPauseIntent = this.pendingPlayPauseIntent;
    const pauseAction: PauseNativeAction = decidePauseAction(avRef !== null, st);
    const optimisticPause: boolean = shouldEmitOptimisticPause(st, prevPending);

    // 1. 异步 IPC 优先：第一时间派发 av.pause()，避免被 av.currentTime / PiP 同步 Binder 阻塞
    if (pauseAction === 'call_native_pause' && avRef !== null) {
      this.pendingPlayPauseSeq += 1;
      const mySeq: number = this.pendingPlayPauseSeq;
      this.pendingPlayPauseIntent = 'pause';
      this.pendingPlayPauseTs = nowPauseTs;
      this.pendingPlayReissueCount = 0;
      const pauseGen: number = this.loadGen;
      const pauseAttempt: number = this.attemptGen;
      this.armPendingPlayPauseReconcile(mySeq);
      this.armPauseVerifyWatchdog(pauseGen, pauseAttempt);
      void avRef.pause().catch((err: BusinessError) => {
        DiagLog.record('PLAYER', 'pause failed state=' + st + ' err=' + String(err.code) + ' ' + err.message);
        if (this.disposed || this.player !== avRef || !this.userPausedIntent) {
          return;
        }
        this.clearPauseVerifyWatchdog();
        this.clearPendingPlayPauseIntent();
        this.pitchSidecar.pauseImmediate();
        this.needsRebuildOnPlay = this.hasRecoverableSource();
        try {
          avRef.setVolume(0);
          void avRef.stop().catch(() => {});
        } catch (_se) {
        }
        this.currentState = 'paused';
        this.callbacks.onBuffering(false);
        this.callbacks.onStateChange('paused');
        this.syncPipPlaybackStatus(false);
        void this.syncAvSessionState(false, this.getFastResumePosMs());
      });
    } else if (pauseAction === 'cancel_pending_prepare_and_emit_paused') {
      this.autoPlayNextPrepare = false;
      this.clearStartupWatchdog();
      this.clearInitialSeekTimer();
      this.awaitingInitialSeekPlay = false;
      if (optimisticPause) {
        this.pendingPlayPauseSeq += 1;
        this.pendingPlayPauseIntent = 'pause';
        this.pendingPlayPauseTs = nowPauseTs;
        this.pendingPlayReissueCount = 0;
        this.armPendingPlayPauseReconcile(this.pendingPlayPauseSeq);
      } else {
        this.clearPendingPlayPauseIntent();
      }
      if (!this.remoteCastActive) {
        AvPlayerController.scheduleReleaseBackgroundTask(2000);
      }
    } else {
      this.autoPlayNextPrepare = false;
      this.clearPendingPlayPauseIntent();
      if (!this.remoteCastActive) {
        AvPlayerController.scheduleReleaseBackgroundTask(2000);
      }
    }

    // 2. 0ms 乐观收敛 UI 暂停态、缓冲态与画中画状态，杜绝点击暂停后图标卡滞或永不切换
    this.currentState = 'paused';
    this.callbacks.onBuffering(false);
    this.callbacks.onStateChange('paused');
    this.syncPipPlaybackStatus(false);

    // 3. 热路径免同步 IPC 读断点并同步解除自动画中画与 AVSession 播控态
    const snapPos: number = this.getFastResumePosMs();
    if (snapPos >= 0) {
      this.pausedPosSnapshotMs = snapPos;
    }
    if (!this.pipActive) {
      this.disarmAutoPiPNow();
    }
    void this.syncAvSessionState(false, snapPos);
  }

  play(): boolean {
    if (this.disposed) {
      return false;
    }
    this.clearPauseVerifyWatchdog();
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
      const anchorPos: number = pausedSnapPos >= 0 ? pausedSnapPos : this.getFastResumePosMs();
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
    const kickBgSession = (): void => {
      if (this.avSessionEnabled && (this.canPlayInBackground() || this.remoteCastActive)) {
        void AvPlayerController.acquireBackgroundTask(AvPlayerController.appInBackground);
        if (SystemMediaBridge.getSharedSession() === null || !SystemMediaBridge.isSharedSessionActivated() ||
          SystemMediaBridge.getSharedSessionOwner() !== this) {
          this.flushDeferredAvSession(this.loadGen);
        } else {
          void this.syncAvSessionBackgroundMode();
        }
      }
    };
    if (this.player === null) {
      this.clearPendingPlayPauseIntent();
      if (this.hasRecoverableSource()) {
        kickBgSession();
        void this.recoverPlaybackAt(this.liveStreamMode ? 0 : this.getFastResumePosMs(), 'play-no-player', true, true);
        return true;
      }
      return false;
    }
    const av: media.AVPlayer = this.player;
    const st: string = this.getNativeState(av);
    const proxyDead: boolean = this.currentDashMode === 'proxy' &&
      this.activeDashSid > 0 &&
      !LocalMpdServer.shared().isSessionAlive(this.activeDashSid);
    const expiredAudioSource: boolean = this.pureAudioStream &&
      !this.liveStreamMode &&
      this.currentDashMode !== 'local' &&
      this.callbacks.onRefreshStream !== undefined &&
      this.isActiveMediaSourceLikelyExpired(nowPlayTs);
    if ((proxyDead || this.needsRebuildOnPlay || expiredAudioSource) && this.hasRecoverableSource()) {
      const why: string = expiredAudioSource ? 'play-expired-url' : (proxyDead ? 'play-proxy-dead' : 'play-needs-rebuild');
      this.needsRebuildOnPlay = false;
      this.clearPendingPlayPauseIntent();
      kickBgSession();
      const targetPos: number = (st === 'completed' && !this.liveStreamMode) ? 0 : this.getFastResumePosMs();
      void this.recoverPlaybackAt(targetPos, why, true, true);
      return true;
    }
    if (st === 'playing') {
      this.clearPendingPlayPauseIntent();
      this.claimAudioFocus();
      this.syncCompactPlayback(true);
      this.applyAvOutputVolume(av);
      this.applyAvLoudnessGain(av);
      this.syncPitchAudioSidecar();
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
            kickBgSession();
            void this.recoverPlaybackAt(this.getBestResumePosMs(), 'play-while-frozen', true, true);
            return true;
          }
        }
      } else if (this.bufferingStartTs > 0 && (Date.now() - this.bufferingStartTs) >= 3500 && this.hasRecoverableSource()) {
        kickBgSession();
        void this.recoverPlaybackAt(this.getBestResumePosMs(), 'play-while-stalled', true, true);
        return true;
      }
      this.currentState = 'playing';
      this.callbacks.onStateChange('playing');
      this.syncPipPlaybackStatus(true);
      kickBgSession();
      this.armResumeVerifyWatchdog(this.loadGen, this.attemptGen, this.getFastResumePosMs());
      return true;
    }
    if (st === 'paused' || st === 'prepared' || st === 'completed') {
      const livePausedLong: boolean = this.liveStreamMode && this.hasRecoverableSource() &&
        (st === 'completed' || (st === 'paused' && this.livePausedAtTs > 0 && (Date.now() - this.livePausedAtTs) >= 8000));
      // 直播暂停超过 8s 或遇到 completed 时，旧连接/HLS 窗口多已失效，直接拉最新直播流追帧续播
      if (livePausedLong) {
        this.livePausedAtTs = 0;
        this.clearPendingPlayPauseIntent();
        kickBgSession();
        void this.recoverPlaybackAt(0, 'live-resume-refresh', true, true);
        return true;
      }
      // 点播若在暂停期间底层意外滑入 completed 且暂停前远未播完，禁止从 0 重播或触发下一集，直接在暂停断点原位重建续播
      let pausedCompletedMidway: boolean = false;
      let targetResumeMidway: number = 0;
      if (!this.liveStreamMode && st === 'completed' && this.hasRecoverableSource()) {
        const totalDurResume: number = this.resolveTotalDurationMs(av);
        const endTolResume: number = Math.min(8000, Math.max(4000, Math.floor(totalDurResume * 0.02)));
        const targetResume: number = pausedSnapPos >= 0 ? pausedSnapPos : this.lastKnownPosMs;
        if (totalDurResume > 6000 && targetResume >= 0 && targetResume < totalDurResume - endTolResume) {
          pausedCompletedMidway = true;
          targetResumeMidway = targetResume;
        }
      }
      if (pausedCompletedMidway) {
        DiagLog.record('PLAYER', 'play() from paused-completed pos=' + String(targetResumeMidway) + ' -> recover');
        this.clearPendingPlayPauseIntent();
        kickBgSession();
        void this.recoverPlaybackAt(targetResumeMidway, 'play-after-paused-eof', true, true);
        return true;
      }
      this.autoPlayNextPrepare = true;
      this.claimAudioFocus();
      try {
        if (shouldSyncNativeSpeedOnResume(
          this.liveStreamMode,
          st,
          this.currentSpeed,
          this.nativePlayerSpeedDirty,
          this.appliedNativeSpeedEnum,
          this.mapSpeed(this.currentSpeed),
          this.speedChangePending
        )) {
          this.applyNativeSpeed(av, this.currentSpeed, false);
        }
        this.applyAvOutputVolume(av);
        this.applyAvLoudnessGain(av);
      } catch (_ve) {
      }
      this.syncPitchAudioSidecar();
      this.pendingPlayPauseSeq += 1;
      const mySeq: number = this.pendingPlayPauseSeq;
      this.pendingPlayPauseIntent = 'play';
      this.pendingPlayPauseTs = nowPlayTs;
      this.pendingPlayReissueCount = 0;
      const optimisticPlay: boolean = shouldEmitOptimisticPlay(
        st,
        this.firstFrameEmitted,
        false,
        true,
        false,
        false,
        this.pureAudioStream || this.audioOnlyActive
      );
      // 热路径优先派发 av.play()，再补发 0ms 乐观 UI 与后台会话任务
      void av.play().catch((err: BusinessError) => {
        if (this.disposed || this.player !== av) {
          return;
        }
        if (this.pendingPlayPauseSeq === mySeq) {
          this.clearPendingPlayPauseIntent();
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
      if (optimisticPlay) {
        this.currentState = 'playing';
        this.callbacks.onBuffering(false);
        this.callbacks.onStateChange('playing');
        this.syncPipPlaybackStatus(true);
      }
      this.armPendingPlayPauseReconcile(mySeq);
      const basePosBeforePlay: number = st === 'completed' ? 0 : this.getFastResumePosMs();
      if (st === 'completed') {
        this.lastKnownPosMs = 0;
        this.lastPosWallTs = nowPlayTs;
      }
      if (st === 'prepared' && !this.firstFrameEmitted &&
        this.sourceGen === this.loadGen && this.activeAttemptGen === this.attemptGen) {
        this.armPostPrepareWatchdog(this.loadGen, this.attemptGen);
      }
      this.armResumeVerifyWatchdog(this.loadGen, this.attemptGen, basePosBeforePlay);
      kickBgSession();
      return true;
    }
    kickBgSession();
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

  private resolveNativeSeekMode(): media.SeekMode {
    return resolvePlayerSeekPrecisionMode(this.liveStreamMode) === 'closest'
      ? media.SeekMode.SEEK_CLOSEST
      : media.SeekMode.SEEK_PREV_SYNC;
  }

  seekTo(ms: number): void {
    if (this.disposed || this.liveStreamMode) {
      return;
    }
    const rawClamped: number = Number.isFinite(ms) ? Math.max(0, Math.floor(ms)) : 0;
    const clamped: number = this.currentDurationMs > 0 ? Math.min(this.currentDurationMs, rawClamped) : rawClamped;
    this.pendingSeekIsAutoResume = false;
    this.lastKnownPosMs = clamped;
    this.lastPosWallTs = Date.now();
    if (this.pausedPosSnapshotMs >= 0) {
      this.pausedPosSnapshotMs = clamped;
    }
    if (this.resumeAnchorPosMs >= 0) {
      this.resumeAnchorPosMs = clamped;
    }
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

    // 冷启动装载首帧窗口内处于 idle/initialized 且未出错时，仅更新 pendingSeekMs 交由 prepared 态定位，避免误拆在途 AVPlayer 触发 user-seek-bad-state
    const inActiveColdStartup: boolean = !this.firstFrameEmitted &&
      !this.hadFatalError &&
      !proxyDead &&
      !stuckBuffering &&
      this.loadStartTs > 0 &&
      (Date.now() - this.loadStartTs) < 5000 &&
      (st === 'idle' || st === 'initialized');
    if (inActiveColdStartup) {
      this.pendingSeekMs = clamped;
      return;
    }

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
        // 统一使用帧精确跳转（SEEK_CLOSEST），与松手单次提交交互及起播自愈链路保持一致，消除长 GOP 与短视频回跳数秒偏差
        av.seek(clamped, this.resolveNativeSeekMode());
      } catch (_se) {
        this.seekPending = false;
        if (this.hasRecoverableSource()) {
          void this.recoverPlaybackAt(clamped, 'seek-throw', st !== 'paused', true);
        }
        return;
      }
      this.pitchSidecar.onSeek(clamped);
      this.syncPitchAudioSidecar();
      this.armSeekWatchdog(this.loadGen, this.attemptGen, clamped, st !== 'paused');
    }
  }

  setSpeed(speed: number): void {
    if (this.liveStreamMode) {
      this.currentSpeed = 1.0;
      if (this.activeDashSid > 0) {
        LocalMpdServer.shared().setSessionPlaybackSpeed(this.activeDashSid, 1.0);
      }
      this.syncPitchAudioSidecar();
      return;
    }
    const cleanSpeed: number = Number.isFinite(speed) && speed > 0 ? speed : 1.0;
    this.currentSpeed = cleanSpeed;
    if (this.activeDashSid > 0) {
      LocalMpdServer.shared().setSessionPlaybackSpeed(this.activeDashSid, cleanSpeed);
    }
    let knownSt: string | undefined = undefined;
    if (this.player !== null) {
      const st: string = this.getNativeState(this.player);
      knownSt = st;
      if (st === 'prepared' || st === 'playing' || st === 'paused') {
        this.applyNativeSpeed(this.player, cleanSpeed, true);
      }
    }
    this.syncPitchAudioSidecar(knownSt);
  }

  setVolume(vol: number): void {
    const clamped: number = Math.max(0.0, Math.min(1.0, vol));
    this.currentVolume = clamped;
    this.pitchSidecar.setVolume(clamped);
    if (this.player !== null && (this.currentState === 'prepared' || this.currentState === 'playing' ||
      this.currentState === 'paused' || this.currentState === 'completed')) {
      this.applyAvOutputVolume(this.player);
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

  /** 获取当前直播音频响度补偿增益（dB）；非直播态恒为 0 */
  getActiveLoudnessGainDb(): number {
    return this.liveStreamMode ? this.loudnessCtrl.getTargetGainDb() : 0.0;
  }

  /** 从全局设置同步直播音量增强策略并在播中实时生效（直播间工具箱 / 设置页 / 小窗共用） */
  syncLiveAudioBoostFromPrefs(): void {
    this.setLiveAudioBoostMode(PrefsStore.settings().liveAudioBoostMode);
  }

  /** 实时切换直播音频响度补偿模式（智能均衡 / 原声 / +4dB / +8dB / +12dB），无需重载直播流 */
  setLiveAudioBoostMode(rawMode: string): void {
    const nextDb: number = this.loudnessCtrl.setMode(rawMode);
    if (this.disposed) {
      return;
    }
    this.syncAmplitudeSubscription(this.player);
    this.notifyLiveLoudnessGain(nextDb);
    if (this.player !== null) {
      this.applyAvLoudnessGain(this.player, true);
    }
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
    return this.avSessionEnabled && !this.disposed ? SystemMediaBridge.getSharedSession() : null;
  }

  getAvSessionType(): avSession.AVSessionType {
    return SystemMediaBridge.getSharedSessionType();
  }

  /** 同步局域网 DLNA / NVA 投屏保活状态，避免息屏/切后台冻结本机投屏代理 */
  setRemoteCastActive(active: boolean): void {
    if (this.disposed) {
      return;
    }
    this.remoteCastActive = active;
    this.syncPitchAudioSidecar();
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
    void this.syncAvSessionState(this.getNativePlayingNow(), clamped);
  }

  handleSessionAbsoluteSeek(timeMs: number): void {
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

  handleSessionRelativeSeek(deltaMs: number): void {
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

  handleSessionPlayPrevious(): void {
    if (this.disposed || this.liveStreamMode) {
      return;
    }
    DiagLog.record('AVS', 'cmd playPrevious');
    if (this.callbacks.onPlayPrevious !== undefined) {
      this.callbacks.onPlayPrevious();
    }
  }

  handleSessionPlayNext(): void {
    if (this.disposed || this.liveStreamMode) {
      return;
    }
    DiagLog.record('AVS', 'cmd playNext');
    if (this.callbacks.onPlayNext !== undefined) {
      this.callbacks.onPlayNext();
    }
  }

  async handleSessionPlayCommand(): Promise<void> {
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
    const cfgNow: AppSettings = PrefsStore.settings();
    const effectiveBgPlay: boolean = liveResolveEffectiveBgPlay(this.liveStreamMode, cfgNow.bgPlay, cfgNow.liveBgPlay);
    const effectiveAutoBgListen: boolean = liveResolveEffectiveAutoBgListen(
      this.liveStreamMode,
      cfgNow.autoBgListenOnLeave,
      cfgNow.liveAutoBgListenOnLeave
    );
    const grantManualBgListen: boolean = playerShouldGrantManualBgListenOnSessionPlay(
      AvPlayerController.appInBackground,
      this.bgPlayPolicy,
      effectiveBgPlay,
      effectiveAutoBgListen
    );
    if (grantManualBgListen) {
      if (this.bgEpoch === this.fgHandledEpoch) {
        this.markEnteredBackground();
      }
      this.bgManualListenGranted = true;
      this.bgManualListenEpoch = this.bgEpoch;
      AvPlayerController.extendBackgroundSwitchGrace(8500);
      DiagLog.record('AVS', 'manual bg-listen play granted epoch=' + String(this.bgEpoch));
    }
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
    if (grantManualBgListen && this.manualBgListenResumeListener !== null) {
      const switchedByHost: boolean = this.manualBgListenResumeListener();
      if (switchedByHost) {
        return;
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

  private syncAvSessionCommands(): Promise<void> {
    return SystemMediaBridge.syncCommands(this);
  }

  private syncAvSessionBackgroundMode(): Promise<void> {
    return SystemMediaBridge.syncBackgroundMode(this);
  }

  private switchSessionToAudioForBackground(): Promise<void> {
    return SystemMediaBridge.switchSessionToAudioForBackground(this);
  }

  private deactivateAvSessionIfOwner(reason: SessionReleaseReason = 'host_disposed'): Promise<void> {
    return SystemMediaBridge.deactivateSessionIfOwner(this, reason);
  }

  private async ensureAvSession(requireVideoForCast: boolean = false): Promise<void> {
    await SystemMediaBridge.ensureSession(this, requireVideoForCast);
  }

  private syncAvSessionState(playing: boolean, positionMs: number): Promise<void> {
    return SystemMediaBridge.syncPlaybackState(this, playing, positionMs);
  }

  private detachPipControllerListeners(ctrl: PiPWindow.PiPController): void {
    const needDisableAutoStart: boolean = this.pipAutoStartWrittenTrue || AvPlayerController.activeAutoPipCtrl === ctrl;
    AvPlayerController.clearActiveAutoPipRef(ctrl, this);
    this.pipAutoStartWrittenTrue = false;
    if (needDisableAutoStart) {
      try {
        ctrl.setAutoStartEnabled(false);
      } catch (_ae) {
      }
    }
    try {
      ctrl.off('stateChange');
    } catch (_oe) {
    }
    try {
      ctrl.off('controlPanelActionEvent');
    } catch (_ce) {
    }
    try {
      ctrl.off('activeStatusChange');
    } catch (_ae2) {
    }
  }

  private async ensurePipController(
    xController: XComponentController,
    navigationId: string,
    customUIController: NodeController | null = null
  ): Promise<PiPWindow.PiPController | null> {
    if (this.disposed) {
      return null;
    }
    if (this.pipStopPromise !== null) {
      await this.pipStopPromise;
      if (this.disposed) {
        return null;
      }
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
      const sameCustomUi: boolean = this.pipCustomUiController === customUIController &&
        !shouldRebindPipControllerForCustomUi(this.pipCustomUiController !== null, customUIController !== null);
      if (sameCustomUi && !shouldRebindSystemPipController(
        this.pipComponentController === xController,
        this.pipNavigationId,
        navigationId,
        this.pipTemplateLiveMode,
        this.liveStreamMode
      )) {
        return this.pipCtrl;
      }
      await this.stopPiP('rebind_controller');
    }
    if (this.pipInitPromise !== null) {
      const existing: PiPWindow.PiPController | null = await this.pipInitPromise;
      if (!this.disposed &&
        existing !== null &&
        this.pipCtrl === existing &&
        this.pipCustomUiController === customUIController &&
        !shouldRebindSystemPipController(
          this.pipComponentController === xController,
          this.pipNavigationId,
          navigationId,
          this.pipTemplateLiveMode,
          this.liveStreamMode
        )) {
        return existing;
      }
      return null;
    }
    const contentW: number = this.videoWidth > 0 ? Math.round(this.videoWidth) : 1920;
    const contentH: number = this.videoHeight > 0 ? Math.round(this.videoHeight) : 1080;
    const createEpoch: number = this.pipEpoch;
    const templateSpec: SystemPipTemplateSpec = resolveSystemPipTemplateSpec(this.liveStreamMode);
    const task: Promise<PiPWindow.PiPController | null> = (async () => {
      try {
        const pipCfg: PiPWindow.PiPConfiguration = {
          context: ctx,
          componentController: xController,
          templateType: templateSpec.templateMode === 'live'
            ? PiPWindow.PiPTemplateType.VIDEO_LIVE
            : PiPWindow.PiPTemplateType.VIDEO_PLAY,
          contentWidth: contentW,
          contentHeight: contentH
        };
        if (templateSpec.useLivePlayPauseControl) {
          pipCfg.controlGroups = [PiPWindow.VideoLiveControlGroup.VIDEO_PLAY_PAUSE];
        }
        if (navigationId !== '') {
          pipCfg.navigationId = navigationId;
        }
        if (customUIController !== null) {
          pipCfg.customUIController = customUIController;
        }
        const ctrl: PiPWindow.PiPController = await PiPWindow.create(pipCfg);
        if (this.disposed || createEpoch !== this.pipEpoch) {
          this.detachPipControllerListeners(ctrl);
          return null;
        }
        ctrl.on('stateChange', (state: PiPWindow.PiPState, reason: string) => {
          const rText: string = reason !== undefined ? String(reason) : '';
          this.pipLifecycleState = state;
          if (state === PiPWindow.PiPState.ABOUT_TO_START || state === PiPWindow.PiPState.STARTED) {
            this.clearPipFallbackPauseTimer();
            this.pipRestoring = false;
            this.pipActive = true;
            DiagLog.record('PLAYER', 'PiP state=' + String(state) + ' reason=' + rText);
            if (state === PiPWindow.PiPState.STARTED) {
              this.flushPipStopWaiters();
            }
            if (this.pipStopping) {
              return;
            }
            this.syncPipPlaybackStatus(this.getState() === 'playing');
            if (SystemMediaBridge.getSharedSession() !== null && this.avSessionEnabled) {
              void this.syncAvSessionBackgroundMode();
            }
            if (this.pipStateListener !== null) {
              try {
                this.pipStateListener(true, rText);
              } catch (_le) {
              }
            }
          } else if (state === PiPWindow.PiPState.ABOUT_TO_STOP) {
            this.clearPipFallbackPauseTimer();
            this.pipLifecycleState = SYSTEM_PIP_STATE_ABOUT_TO_STOP;
            DiagLog.record('PLAYER', 'PiP stopping state=' + String(state) + ' reason=' + rText);
          } else if (state === PiPWindow.PiPState.ABOUT_TO_RESTORE) {
            this.clearPipFallbackPauseTimer();
            this.pipRestoring = true;
            this.pipLifecycleState = SYSTEM_PIP_STATE_ABOUT_TO_RESTORE;
            DiagLog.record('PLAYER', 'PiP restoring reason=' + rText);
            if (!this.pipStopping && this.pipStateListener !== null) {
              try {
                this.pipStateListener(false, rText);
              } catch (_le) {
              }
            }
          } else if (state === PiPWindow.PiPState.STOPPED || state === PiPWindow.PiPState.ERROR) {
            this.clearPipFallbackPauseTimer();
            const wasRestoring: boolean = this.pipRestoring || rText === 'panelActionRestore';
            const wasStoppingByApp: boolean = this.pipStopping || rText === 'requestDelete';
            this.pipRestoring = false;
            this.pipActive = false;
            this.pipLifecycleState = state === PiPWindow.PiPState.STOPPED ? SYSTEM_PIP_STATE_STOPPED : state;
            DiagLog.record('PLAYER', 'PiP ended state=' + String(state) + ' reason=' + rText);
            this.flushPipStopWaiters();
            if (this.userPausedIntent || this.getState() !== 'playing') {
              this.disarmAutoPiPNow(true);
            }
            const pipStopCfg: AppSettings = PrefsStore.settings();
            if (shouldPausePlaybackOnSystemPipStopped({
              appInBackground: AvPlayerController.appInBackground,
              wasRestoring: wasRestoring,
              stoppedByApp: wasStoppingByApp,
              state: state,
              reason: rText,
              bgPlayEnabled: liveResolveEffectiveBgPlay(this.liveStreamMode, pipStopCfg.bgPlay, pipStopCfg.liveBgPlay),
              audioOnlyActive: this.audioOnlyActive,
              remoteCastActive: this.remoteCastActive
            })) {
              // 用户在后台主动关闭/拖删画中画浮窗时暂停播放（含显式关闭与 pre-6.1 非还原停止）
              this.pauseForBackgroundDisabled();
            }
            if (SystemMediaBridge.getSharedSession() !== null && this.avSessionEnabled) {
              void this.syncAvSessionBackgroundMode();
            }
            if (!wasStoppingByApp && this.pipStateListener !== null) {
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
            this.handleSessionRelativeSeek(resolveAvSessionSkipIntervalMs(undefined, PrefsStore.settings().doubleTapSeekSec));
          } else if (event === 'fastBackward') {
            this.handleSessionRelativeSeek(-resolveAvSessionSkipIntervalMs(undefined, PrefsStore.settings().doubleTapSeekSec));
          } else if (event === 'nextVideo') {
            this.handleSessionPlayNext();
          } else if (event === 'previousVideo') {
            this.handleSessionPlayPrevious();
          }
        });
        try {
          ctrl.on('activeStatusChange', (visible: boolean) => {
            if (this.pipVisibilityListener !== null) {
              try {
                this.pipVisibilityListener(visible);
              } catch (_ve) {
              }
            }
          });
        } catch (_asErr) {
        }
        this.pipCtrl = ctrl;
        this.pipComponentController = xController;
        this.pipNavigationId = navigationId;
        this.pipTemplateLiveMode = templateSpec.templateMode === 'live';
        this.pipCustomUiController = customUIController;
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
      this.pipAutoStartWrittenTrue ||
      (this.pipCtrl !== null && AvPlayerController.activeAutoPipCtrl === this.pipCtrl) ||
      AvPlayerController.activeAutoPipOwner === this;
    this.pipAutoStartDesired = false;
    this.pipAutoStartArmed = false;
    this.clearPipFallbackPauseTimer();
    if (this.pipInitPromise !== null) {
      this.pipEpoch += 1;
    }
    if (this.pipCtrl !== null) {
      if ((force || wasArmed) && (this.pipAutoStartWrittenTrue || AvPlayerController.activeAutoPipCtrl === this.pipCtrl)) {
        try {
          this.pipCtrl.setAutoStartEnabled(false);
        } catch (_e) {
        }
      }
      this.pipAutoStartWrittenTrue = false;
      AvPlayerController.clearActiveAutoPipRef(this.pipCtrl, this);
    } else if (AvPlayerController.activeAutoPipOwner === this) {
      const staleCtrl: PiPWindow.PiPController | null = AvPlayerController.activeAutoPipCtrl;
      AvPlayerController.activeAutoPipCtrl = null;
      AvPlayerController.activeAutoPipOwner = null;
      this.pipAutoStartWrittenTrue = false;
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
    navigationId: string,
    customUIController: NodeController | null = null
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
      this.pipCustomUiController === customUIController &&
      !shouldRebindSystemPipController(
        this.pipComponentController === xController,
        this.pipNavigationId,
        navigationId,
        this.pipTemplateLiveMode,
        this.liveStreamMode
      ) &&
      AvPlayerController.activeAutoPipCtrl === this.pipCtrl &&
      AvPlayerController.activeAutoPipOwner === this) {
      return true;
    }
    const ctrl: PiPWindow.PiPController | null = await this.ensurePipController(xController, navigationId, customUIController);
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
        prevOwner.pipAutoStartWrittenTrue = false;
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
      this.pipAutoStartWrittenTrue = true;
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
      this.pipAutoStartWrittenTrue = false;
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
    if (this.pipCtrl !== null && !this.hasLiveOrTransitioningPiP()) {
      const ctrl: PiPWindow.PiPController = this.pipCtrl;
      this.pipCtrl = null;
      this.pipComponentController = null;
      this.pipNavigationId = '';
      this.pipTemplateLiveMode = false;
      this.pipCustomUiController = null;
      this.detachPipControllerListeners(ctrl);
    } else if (this.pipCtrl !== null) {
      const needDisable: boolean = this.pipAutoStartWrittenTrue || AvPlayerController.activeAutoPipCtrl === this.pipCtrl;
      AvPlayerController.clearActiveAutoPipRef(this.pipCtrl, this);
      this.pipAutoStartWrittenTrue = false;
      if (needDisable) {
        try {
          this.pipCtrl.setAutoStartEnabled(false);
        } catch (_e) {
        }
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

  /** 离页、移交应用内小窗或切换渲染表面前统一收拢系统画中画：活跃/过渡态等 stopPiP 彻底销毁，预备态零耗时摘除 */
  async teardownPiPForExit(reasonTag: string = 'exit'): Promise<void> {
    const mode: SystemPipTeardownMode = resolveSystemPipTeardownMode({
      pipActive: this.pipActive,
      pipRestoring: this.pipRestoring,
      pipStopping: this.isPipStopping(),
      lifecycleState: this.pipLifecycleState,
      hasStandbyController: this.pipCtrl !== null ||
        this.pipAutoStartArmed ||
        this.pipAutoStartDesired ||
        this.pipInitPromise !== null ||
        AvPlayerController.activeAutoPipOwner === this
    });
    if (mode === 'stop_active') {
      await this.stopPiP(reasonTag);
      return;
    }
    if (mode === 'teardown_standby') {
      await this.teardownStandbyPiP();
    }
  }

  /** 启动鸿蒙原生画中画小窗（PiPWindow） */
  async startPiP(
    xController: XComponentController,
    navigationId: string,
    customUIController: NodeController | null = null
  ): Promise<boolean> {
    try {
      const ctrl: PiPWindow.PiPController | null = await this.ensurePipController(xController, navigationId, customUIController);
      if (ctrl === null) {
        return false;
      }
      await ctrl.startPiP();
      this.pipActive = true;
      this.pipLifecycleState = SYSTEM_PIP_STATE_STARTED;
      this.syncPipPlaybackStatus(this.getState() === 'playing');
      return true;
    } catch (e) {
      const be: BusinessError = e as BusinessError;
      DiagLog.record('PLAYER', 'startPiP failed code=' + String(be.code ?? '') + ' msg=' + String(be.message ?? e));
      this.pipActive = false;
      this.pipAutoStartArmed = false;
      this.pipLifecycleState = SYSTEM_PIP_STATE_IDLE;
      if (this.pipCtrl !== null) {
        const failedCtrl: PiPWindow.PiPController = this.pipCtrl;
        this.pipCtrl = null;
        this.pipComponentController = null;
        this.pipNavigationId = '';
        this.pipTemplateLiveMode = false;
        this.pipCustomUiController = null;
        this.detachPipControllerListeners(failedCtrl);
      }
      return false;
    }
  }

  async stopPiP(reasonTag: string = 'app'): Promise<void> {
    this.pipEpoch += 1;
    this.clearPipFallbackPauseTimer();
    this.pipAutoStartDesired = false;
    this.pipAutoStartArmed = false;
    if (this.pipStopPromise !== null) {
      await this.pipStopPromise;
      return;
    }
    const ctrl: PiPWindow.PiPController | null = this.pipCtrl;
    if (ctrl === null) {
      this.pipRestoring = false;
      this.pipActive = false;
      this.pipStopping = false;
      this.pipLifecycleState = SYSTEM_PIP_STATE_IDLE;
      if (AvPlayerController.activeAutoPipOwner === this) {
        const staleCtrl: PiPWindow.PiPController | null = AvPlayerController.activeAutoPipCtrl;
        AvPlayerController.activeAutoPipCtrl = null;
        AvPlayerController.activeAutoPipOwner = null;
        this.pipAutoStartWrittenTrue = false;
        if (staleCtrl !== null) {
          try {
            staleCtrl.setAutoStartEnabled(false);
          } catch (_se) {
          }
        }
      }
      return;
    }
    const needDisableAutoStart: boolean = this.pipAutoStartWrittenTrue || AvPlayerController.activeAutoPipCtrl === ctrl;
    AvPlayerController.clearActiveAutoPipRef(ctrl, this);
    this.pipAutoStartWrittenTrue = false;
    if (needDisableAutoStart) {
      try {
        ctrl.setAutoStartEnabled(false);
      } catch (_ae) {
      }
    }
    const liveOrTransitioning: boolean = this.hasLiveOrTransitioningPiP();
    const curState: number = this.pipLifecycleState;
    const alreadyStopping: boolean = curState === SYSTEM_PIP_STATE_ABOUT_TO_STOP;
    this.pipCtrl = null;
    this.pipComponentController = null;
    this.pipNavigationId = '';
    this.pipTemplateLiveMode = false;
    this.pipCustomUiController = null;
    if (!liveOrTransitioning) {
      this.pipRestoring = false;
      this.pipActive = false;
      this.pipStopping = false;
      this.pipLifecycleState = SYSTEM_PIP_STATE_IDLE;
      this.detachPipControllerListeners(ctrl);
      return;
    }
    this.pipStopping = true;
    const waitPipSignal = (timeoutMs: number): Promise<void> => {
      return new Promise<void>((resolve) => {
        let settled: boolean = false;
        const finish = (): void => {
          if (!settled) {
            settled = true;
            resolve();
          }
        };
        this.pipStopWaiters.push(finish);
        setTimeout(finish, timeoutMs);
      });
    };
    const stopTask: Promise<void> = (async () => {
      let stoppedOk: boolean = false;
      DiagLog.record('PLAYER', 'stopPiP start st=' + String(curState) + ' reason=' + reasonTag);
      try {
        if (alreadyStopping) {
          await waitPipSignal(SYSTEM_PIP_STOP_SETTLE_WAIT_MS);
          stoppedOk = true;
        } else {
          try {
            await ctrl.stopPiP();
            stoppedOk = true;
          } catch (e) {
            const be: BusinessError = e as BusinessError;
            DiagLog.record('PLAYER', 'stopPiP err code=' + String(be.code ?? '') + ' st=' + String(this.pipLifecycleState) + ' reason=' + reasonTag);
            if (shouldRetryStopPipAfterStartError(this.pipLifecycleState)) {
              await waitPipSignal(SYSTEM_PIP_STOP_RETRY_WAIT_MS);
              if (this.pipLifecycleState !== SYSTEM_PIP_STATE_STOPPED &&
                this.pipLifecycleState !== SYSTEM_PIP_STATE_ABOUT_TO_STOP) {
                try {
                  await ctrl.stopPiP();
                  stoppedOk = true;
                } catch (_retryErr) {
                }
              } else {
                stoppedOk = true;
              }
            }
          }
          if (shouldWaitForPipStoppedSignal(stoppedOk, this.pipLifecycleState)) {
            await waitPipSignal(SYSTEM_PIP_STOP_SETTLE_WAIT_MS);
          }
        }
      } finally {
        this.detachPipControllerListeners(ctrl);
        this.pipActive = false;
        this.pipRestoring = false;
        this.pipStopping = false;
        this.pipLifecycleState = SYSTEM_PIP_STATE_IDLE;
        this.flushPipStopWaiters();
        DiagLog.record('PLAYER', 'stopPiP done ok=' + (stoppedOk ? '1' : '0') + ' reason=' + reasonTag);
      }
    })();
    this.pipStopPromise = stopTask;
    try {
      await stopTask;
    } finally {
      if (this.pipStopPromise === stopTask) {
        this.pipStopPromise = null;
      }
    }
  }

  async release(): Promise<void> {
    this.remoteCastActive = false;
    this.pipStateListener = null;
    this.pipVisibilityListener = null;
    this.pipAutoFallbackListener = null;
    this.manualBgListenResumeListener = null;
    this.bgManualListenGranted = false;
    this.bgManualListenEpoch = 0;
    this.clearPipFallbackPauseTimer();
    this.clearMetadataSyncTimer();
    this.detachCallbacks();
    this.silenceAndPauseNow(true);
    this.pitchSidecar.destroy();
    this.cancelActiveDashSession();
    this.fallbackDirectUrl = '';
    this.fallbackDirectResolver = null;
    this.fallbackProxyBundle = null;
    this.fallbackProxyLadder = [];
    this.fallbackProxyAudio = null;
    this.fallbackProxyQuickTrack = null;
    this.pureAudioFallbackQueue = [];
    this.activeSourceFetchedAtMs = 0;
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
    this.activeQualityId = 0;
    this.activeIsHdr = false;
    this.boundNativeSurfaceId = '';
    this.pendingSeekMs = 0;
    this.pendingSeekIsAutoResume = false;
    this.nextStartAutoResume = false;
    this.initialSeekTargetMs = 0;
    this.awaitingInitialSeekPlay = false;
    this.postPlayVerifySeekMs = 0;
    this.clearInitialSeekTimer();
    this.clearPendingPlayPauseIntent();
    this.clearPauseVerifyWatchdog();
    this.resetSpeedTransitionState();
    this.longPressBoostActive = false;
    this.longPressBoostReleaseGraceUntilTs = 0;
    this.postResetDirtySpeedPending = false;
    const teardownSideTasks: Promise<void> = (async () => {
      await this.stopPiP();
      this.pipCtrl = null;
      AvPlayerController.releaseBackgroundTask(true);
      await this.deactivateAvSessionIfOwner('host_disposed');
    })();
    const recycleTask: Promise<void> = this.enqueueOp(async () => {
      const oldLocalFd: number = this.activeLocalFd;
      this.activeLocalFd = -1;
      try {
        if (this.player !== null) {
          const av: media.AVPlayer = this.player;
          const resetsSnap: number = this.reuseResetCount;
          const lastHdrSnap: number = this.playerLastHdrMode;
          const speedDirtySnap: boolean = this.nativePlayerSpeedDirty || this.nativePlayerEverNonDefaultSpeed;
          const loudnessDirtySnap: boolean = this.nativePlayerLoudnessDirty;
          this.player = null;
          this.playerLastHdrMode = AVPLAYER_HDR_MODE_VIRGIN;
          this.reuseResetCount = 0;
          this.nativePlayerSpeedDirty = false;
          this.nativePlayerEverNonDefaultSpeed = false;
          this.nativePlayerLoudnessDirty = false;
          this.loudnessCtrl.resetAppliedOnPlayerReset();
          this.unbindEvents(av);
          let recycled: boolean = false;
          // 仅在播放器从未出现致命异常、非 HDR 脏态、连续 reset 次数未超阈值、未曾被设过非 1.0x 倍速且未设过非零直播响度增益且 reset 后确认为干净 idle 状态时才回收进热池
          if (lastHdrSnap !== AVPLAYER_HDR_MODE_HDR && !loudnessDirtySnap &&
            shouldRecycleAvPlayerToPool(resetsSnap, this.hadFatalError, AvPlayerController.pooledPlayer !== null, speedDirtySnap)) {
            try {
              await av.reset();
              if (this.getNativeState(av) === 'idle') {
                AvPlayerController.pooledPlayer = av;
                AvPlayerController.pooledPlayerLastHdr = lastHdrSnap === AVPLAYER_HDR_MODE_VIRGIN
                  ? AVPLAYER_HDR_MODE_VIRGIN
                  : AVPLAYER_HDR_MODE_SDR;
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
      } finally {
        this.closeFdSafe(oldLocalFd);
      }
      this.currentState = 'released';
      if (AvPlayerController.activeOwner === null) {
        LocalMpdServer.shared().releaseIdleResources();
      }
    });
    await Promise.all([teardownSideTasks, recycleTask]);
  }
}
