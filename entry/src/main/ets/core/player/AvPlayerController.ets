import { media } from '@kit.MediaKit';
import { avSession } from '@kit.AVSessionKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { wantAgent, WantAgent } from '@kit.AbilityKit';
import { PiPWindow } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppCtx } from '../../common/AppCtx';
import { DiagLog } from '../../common/DiagLog';
import { PlayStreamBundle, VideoStreamTrack } from '../../common/Types';
import { BILI_REFERER, BILI_WEB_UA, BiliHttp } from '../net/BiliHttp';
import { NetUtil } from '../net/NetUtil';
import { AppSettings, PrefsStore } from '../storage/PrefsStore';
import { LocalMpdServer } from './DashMpdBuilder';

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
  onCastDeviceChange?: (state: avSession.ConnectionState, device: avSession.OutputDeviceInfo) => void;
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
  // 全局预热 AVPlayer 实例池：复用已创建并 reset 的原生播放器，省去每次进页 ~120ms createAVPlayer 冷启动开销
  private static pooledPlayer: media.AVPlayer | null = null;
  private static poolWarming: boolean = false;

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

  private player: media.AVPlayer | null = null;
  private createPromise: Promise<void> | null = null;
  private session: avSession.AVSession | null = null;
  private pipCtrl: PiPWindow.PiPController | null = null;
  private bgRunning: boolean = false;
  private disposed: boolean = false;
  private surfaceId: string = '';
  private currentState: string = 'idle';
  private prepareStarted: boolean = false;
  private audioOnlyActive: boolean = false;
  private pendingSeekMs: number = 0;
  private currentSpeed: number = 1.0;
  private currentVolume: number = 1.0;
  private loopSingle: boolean = false;
  private videoWidth: number = 0;
  private videoHeight: number = 0;
  private autoPlayNextPrepare: boolean = true;
  private stallTimestamps: number[] = [];

  // 多轨道平滑升清/无缝切清晰度状态
  private activeVideoLadder: VideoStreamTrack[] = [];
  private activeQualityId: number = 0;
  private pendingUpgradeTarget: VideoStreamTrack | null = null;
  private upgradeTimer: number = -1;

  // 三级自愈兜底链：Direct-DASH -> Proxy-DASH -> Direct-MP4
  private fallbackDirectUrl: string = '';
  private fallbackProxyBundle: PlayStreamBundle | null = null;
  private fallbackProxyLadder: VideoStreamTrack[] = [];
  private fallbackProxyAudio: VideoStreamTrack | null = null;
  private fallbackProxyQuickTrack: VideoStreamTrack | null = null;
  private fallbackStage: number = 0; // 0=主链路, 1=已试二级兜底, 2=已试三级兜底

  private loadGen: number = 0;
  private opChain: Promise<void> = Promise.resolve();
  private currentTitle: string = '';
  private currentAuthor: string = '';
  private currentCover: string = '';
  private currentDurationMs: number = 0;
  private callbacks: PlayerCallbacks;

  constructor(callbacks: PlayerCallbacks) {
    this.callbacks = callbacks;
  }

  private clearUpgradeTimer(): void {
    if (this.upgradeTimer >= 0) {
      clearTimeout(this.upgradeTimer);
      this.upgradeTimer = -1;
    }
  }

  private claimAudioFocus(): void {
    const prev: AvPlayerController | null = AvPlayerController.activeOwner;
    if (prev !== null && prev !== this) {
      prev.silenceAndPauseNow(false);
    }
    AvPlayerController.activeOwner = this;
  }

  /**
   * 同步 0ms 立即静音并中断播放：
   * - 供返回键/侧滑、页面 onHidden、全局音频互斥以及 release() 首行同步调用；
   * - 不等待任何异步 IPC / 退场动画，彻底消除退出视频后的 1 秒声音残留与双音轨叠加。
   */
  silenceAndPauseNow(stopping: boolean = false): void {
    this.clearUpgradeTimer();
    this.pendingUpgradeTarget = null;
    this.autoPlayNextPrepare = false;
    if (stopping) {
      this.disposed = true;
      this.loadGen += 1;
    }
    if (AvPlayerController.activeOwner === this) {
      AvPlayerController.activeOwner = null;
    }
    if (this.player !== null) {
      const canControl: boolean = this.currentState === 'prepared' || this.currentState === 'playing' ||
        this.currentState === 'paused' || this.currentState === 'completed';
      if (canControl) {
        try {
          this.player.setVolume(0);
        } catch (_ve) {
        }
      }
      if (stopping) {
        if (canControl) {
          try {
            void this.player.stop().catch(() => {});
          } catch (_se) {
          }
        }
      } else if (this.currentState === 'playing') {
        try {
          void this.player.pause().catch(() => {});
        } catch (_pe) {
        }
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

  private buildHeaders(): Record<string, string> {
    const h: Record<string, string> = {
      'Referer': BILI_REFERER,
      'User-Agent': BILI_WEB_UA
    };
    const ck: string = BiliHttp.cookieHeader();
    if (ck !== '') {
      h['Cookie'] = ck;
    }
    if (PrefsStore.settings().biliDirectTraffic) {
      h['X-Bili-Traffic-Mode'] = 'direct';
    }
    return h;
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
        let av: media.AVPlayer | null = AvPlayerController.pooledPlayer;
        if (av !== null) {
          AvPlayerController.pooledPlayer = null;
        } else {
          av = await media.createAVPlayer();
        }
        if (this.disposed) {
          if (AvPlayerController.pooledPlayer === null) {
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
        this.bindEvents(av);
        if (this.surfaceId !== '' && this.currentState === 'initialized') {
          try {
            av.surfaceId = this.surfaceId;
          } catch (_se) {
          }
        }
      } catch (e) {
        DiagLog.record('PLAYER', 'createAVPlayer failed: ' + String(e));
        this.callbacks.onError('初始化原生播放器失败: ' + String(e));
      } finally {
        this.createPromise = null;
      }
    })();
    await this.createPromise;
  }

  async init(surfaceId: string): Promise<void> {
    this.surfaceId = surfaceId;
    await this.ensureCreated();
    if (this.player !== null && this.currentState === 'initialized' && surfaceId !== '') {
      this.triggerPrepareIfReady(this.player, this.loadGen);
    }
  }

  private triggerPrepareIfReady(av: media.AVPlayer, gen: number): void {
    if (this.disposed || gen !== this.loadGen || this.prepareStarted || this.currentState !== 'initialized') {
      return;
    }
    if (this.surfaceId === '' && !this.audioOnlyActive) {
      return;
    }
    this.prepareStarted = true;
    if (this.surfaceId !== '') {
      try {
        av.surfaceId = this.surfaceId;
      } catch (_se) {
      }
    }
    av.prepare().catch((err: BusinessError) => {
      if (this.disposed || gen !== this.loadGen || this.currentState === 'idle' || this.currentState === 'released') {
        return;
      }
      this.handlePlaybackError(gen, '准备播放失败: ' + err.message);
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
    // 若刚刚发生缓冲抖动，延后 2.5 秒再升清，优先保流畅
    const now: number = Date.now();
    if (this.stallTimestamps.length > 0 && (now - this.stallTimestamps[this.stallTimestamps.length - 1]) < 2500) {
      this.scheduleSmoothUpgrade(gen, 2500);
      return;
    }
    const target: VideoStreamTrack = this.pendingUpgradeTarget;
    this.pendingUpgradeTarget = null;
    await this.selectTrackBySpec(target, media.SwitchMode.SMOOTH);
  }

  /** 通过鸿蒙原生 AVPlayer.selectTrack(SwitchMode.SMOOTH) 无缝切换 DASH 轨道，零重置零黑屏 */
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
        const br: number = Number(desc[media.MediaDescriptionKey.MD_KEY_BITRATE] ?? 0);
        const sizeDiff: number = Math.abs(w - target.width) + Math.abs(h - target.height);
        const brDiff: number = target.bandwidth > 0 && br > 0 ? Math.abs(br - target.bandwidth) / 10000 : 0;
        const score: number = sizeDiff * 1000 + brDiff;
        if (score < bestScore) {
          bestScore = score;
          bestIdx = tIdx;
        }
      }
      if (bestIdx >= 0) {
        await this.player.selectTrack(bestIdx, mode);
        this.activeQualityId = target.id;
        if (this.callbacks.onQualityChanged !== undefined) {
          this.callbacks.onQualityChanged(target.id, target.label);
        }
        return true;
      }
    } catch (_e) {
    }
    return false;
  }

  /** 若目标清晰度已在当前 DASH 轨道阶梯中，直接平滑原位切换，无需重新加载播放器 */
  async selectQualityInPlace(qn: number): Promise<boolean> {
    this.clearUpgradeTimer();
    this.pendingUpgradeTarget = null;
    if (this.activeVideoLadder.length <= 1) {
      return false;
    }
    let found: VideoStreamTrack | null = null;
    for (let i = 0; i < this.activeVideoLadder.length; i++) {
      if (this.activeVideoLadder[i].id === qn) {
        found = this.activeVideoLadder[i];
        break;
      }
    }
    if (found === null) {
      return false;
    }
    return this.selectTrackBySpec(found, media.SwitchMode.SMOOTH);
  }

  private bindEvents(av: media.AVPlayer): void {
    av.on('stateChange', (state: string) => {
      const gen: number = this.loadGen;
      this.currentState = state;
      this.callbacks.onStateChange(state);
      if (state === 'idle') {
        this.prepareStarted = false;
      } else if (state === 'initialized') {
        this.prepareStarted = false;
        if (this.disposed || gen !== this.loadGen) {
          return;
        }
        this.triggerPrepareIfReady(av, gen);
      } else if (state === 'prepared') {
        if (this.disposed || gen !== this.loadGen) {
          try {
            av.setVolume(0);
            void av.stop().catch(() => {});
          } catch (_de) {
          }
          return;
        }
        try {
          av.loop = this.loopSingle;
          if (this.pendingSeekMs > 1500) {
            av.seek(this.pendingSeekMs, media.SeekMode.SEEK_PREV_SYNC);
            this.pendingSeekMs = 0;
          }
          if (this.currentSpeed !== 1.0) {
            av.setSpeed(this.mapSpeed(this.currentSpeed));
          }
          av.setVolume(this.currentVolume);
        } catch (_pe) {
        }
        if (this.autoPlayNextPrepare) {
          if (this.disposed || gen !== this.loadGen || this.currentState !== 'prepared') {
            return;
          }
          this.claimAudioFocus();
          av.play().catch((err: BusinessError) => {
            if (this.disposed || gen !== this.loadGen || this.currentState === 'idle' || this.currentState === 'released') {
              return;
            }
            this.handlePlaybackError(gen, '启动播放失败: ' + err.message);
          });
          void this.syncAvSessionState(true, 0);
        } else {
          this.callbacks.onBuffering(false);
          void this.syncAvSessionState(false, 0);
        }
      } else if (state === 'playing') {
        if (this.disposed || AvPlayerController.activeOwner !== this) {
          try {
            av.setVolume(0);
            void av.pause().catch(() => {});
          } catch (_ge) {
          }
          return;
        }
        this.callbacks.onBuffering(false);
        void this.syncAvSessionState(true, av.currentTime);
        // 首帧流畅起播后，延迟 1.1s 无缝升至目标高画质
        if (this.pendingUpgradeTarget !== null) {
          this.scheduleSmoothUpgrade(gen, 1100);
        }
      } else if (state === 'paused') {
        void this.syncAvSessionState(false, av.currentTime);
      } else if (state === 'completed') {
        void this.syncAvSessionState(false, this.currentDurationMs);
        this.callbacks.onCompleted();
      }
    });

    av.on('timeUpdate', (timeMs: number) => {
      this.callbacks.onTimeUpdate(timeMs);
    });

    av.on('durationUpdate', (durMs: number) => {
      this.currentDurationMs = durMs;
      this.callbacks.onDuration(durMs);
    });

    av.on('videoSizeChange', (width: number, height: number) => {
      if (width > 0 && height > 0) {
        this.videoWidth = width;
        this.videoHeight = height;
        if (this.callbacks.onVideoSize !== undefined) {
          this.callbacks.onVideoSize(width, height);
        }
        this.notifyMatchedQualityBySize(width, height);
      }
    });

    av.on('trackChange', (_index: number, isSelected: boolean) => {
      if (isSelected && this.videoWidth > 0 && this.videoHeight > 0) {
        this.notifyMatchedQualityBySize(this.videoWidth, this.videoHeight);
      }
    });

    av.on('bufferingUpdate', (infoType: media.BufferingInfoType, _val: number) => {
      if (infoType === media.BufferingInfoType.BUFFERING_START) {
        this.callbacks.onBuffering(true);
        if (PrefsStore.settings().autoDowngradeStutter && this.currentState === 'playing') {
          const now: number = Date.now();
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
        this.callbacks.onBuffering(false);
      }
    });

    av.on('startRenderFrame', () => {
      if (this.disposed) {
        return;
      }
      this.callbacks.onBuffering(false);
      if (this.callbacks.onFirstFrame !== undefined) {
        this.callbacks.onFirstFrame();
      }
    });

    av.on('error', (err: BusinessError) => {
      const gen: number = this.loadGen;
      if (this.currentState === 'idle' || this.currentState === 'released') {
        return;
      }
      this.handlePlaybackError(gen, err.message !== '' ? err.message : ('错误码 ' + err.code));
    });
  }

  private handlePlaybackError(gen: number, msg: string): void {
    if (gen !== this.loadGen) {
      return;
    }
    this.clearUpgradeTimer();
    DiagLog.record('PLAYER', 'error stage=' + String(this.fallbackStage) + ' qn=' + String(this.activeQualityId) + ' msg=' + msg);
    // Stage 1 兜底：若直连 CDN DASH 异常，无缝切至带 backupUrls 故障转移的短连接反代 DASH
    if (this.fallbackStage < 1 && this.fallbackProxyBundle !== null && this.fallbackProxyLadder.length > 0) {
      this.fallbackStage = 1;
      DiagLog.record('PLAYER', 'fallback -> stage1 proxy-dash');
      const b: PlayStreamBundle = this.fallbackProxyBundle;
      const ladder: VideoStreamTrack[] = this.fallbackProxyLadder;
      const a: VideoStreamTrack | null = this.fallbackProxyAudio;
      const qt: VideoStreamTrack | null = this.fallbackProxyQuickTrack;
      this.fallbackProxyBundle = null;
      this.fallbackProxyLadder = [];
      this.fallbackProxyAudio = null;
      this.fallbackProxyQuickTrack = null;
      void this.loadDashSession(gen, b, ladder, a, qt, 'proxy');
      return;
    }
    // Stage 2 兜底：回退同源 MP4 直链
    if (this.fallbackStage < 2 && this.fallbackDirectUrl !== '') {
      this.fallbackStage = 2;
      DiagLog.record('PLAYER', 'fallback -> stage2 direct-mp4');
      const url: string = this.fallbackDirectUrl;
      this.fallbackDirectUrl = '';
      this.activeVideoLadder = [];
      this.pendingUpgradeTarget = null;
      void this.loadDirectUrlInternal(gen, url, this.pendingSeekMs);
      return;
    }
    DiagLog.record('PLAYER', 'unrecovered error: ' + msg);
    this.callbacks.onError(msg);
  }

  setMetadata(title: string, author: string, cover: string, durationMs: number): void {
    this.currentTitle = title;
    this.currentAuthor = author;
    this.currentCover = cover;
    this.currentDurationMs = durationMs;
    void this.ensureAvSession();
  }

  private cloneTrackWithCdn(t: VideoStreamTrack, cfg: AppSettings, isAudio: boolean): VideoStreamTrack {
    const primaryUrl: string = (isAudio && cfg.audioIgnoreCdn)
      ? t.baseUrl
      : NetUtil.pickCdnUrl(t.baseUrl, t.backupUrls, cfg.cdnNode, cfg.biliDirectTraffic, cfg.customCdnHost);
    return {
      id: t.id,
      label: t.label,
      baseUrl: primaryUrl,
      backupUrls: t.backupUrls,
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
    const low: string = codecs.toLowerCase();
    if (low.startsWith('hev') || low.startsWith('hvc')) {
      return 'hevc';
    }
    if (low.startsWith('av01') || low.startsWith('av1')) {
      return 'av1';
    }
    return 'avc';
  }

  /**
   * 构造同编码清晰度阶梯（按 id / bandwidth 升序）：
   * - 包含 <= effectiveTarget 且与目标轨同编码族的所有档位，用于低清极速出首帧 + 无缝升清 + 原位切画质。
   */
  private buildVideoLadder(
    rawTracks: VideoStreamTrack[],
    targetTrack: VideoStreamTrack,
    cfg: AppSettings
  ): VideoStreamTrack[] {
    const targetFamily: string = this.codecFamilyOf(targetTrack.codecs);
    const byQn: Map<number, VideoStreamTrack> = new Map<number, VideoStreamTrack>();
    for (let i = 0; i < rawTracks.length; i++) {
      const t: VideoStreamTrack = rawTracks[i];
      if (t.id > targetTrack.id) {
        continue;
      }
      if (this.codecFamilyOf(t.codecs) !== targetFamily) {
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

  /** 智能选择最佳清晰度阶梯与 CDN 线路，直连多码率 DASH（低清秒开→自动升清）/ 纯音频 / 直链起播 */
  async playBundle(
    bundle: PlayStreamBundle,
    targetQuality: number,
    directFallbackUrl: string,
    startMs: number = 0,
    autoPlay: boolean = true,
    audioOnly: boolean = false,
    preferDirect: boolean = false,
    allowFastStart: boolean = true
  ): Promise<VideoStreamTrack | null> {
    if (this.disposed) {
      return null;
    }
    await this.ensureCreated();
    if (this.disposed) {
      return null;
    }
    const gen: number = ++this.loadGen;
    this.audioOnlyActive = audioOnly;
    this.prepareStarted = false;
    const cfg: AppSettings = PrefsStore.settings();
    this.clearUpgradeTimer();
    this.pendingUpgradeTarget = null;
    this.activeVideoLadder = [];
    this.fallbackStage = 0;
    this.stallTimestamps = [];
    this.autoPlayNextPrepare = autoPlay;
    if (autoPlay) {
      this.claimAudioFocus();
    }
    this.fallbackDirectUrl = directFallbackUrl !== '' ? directFallbackUrl : bundle.durlFallbackUrl;
    this.fallbackProxyBundle = null;
    this.fallbackProxyLadder = [];
    this.fallbackProxyAudio = null;
    this.fallbackProxyQuickTrack = null;
    this.pendingSeekMs = startMs;

    // 仅音频模式（听视频）：只拉取 DASH 音频轨，大幅省流并支持后台持续播放
    if (audioOnly && bundle.dashAudios.length > 0) {
      const targetAudioQn: number = NetUtil.isCellular() ? cfg.cellularAudioQuality : cfg.wifiAudioQuality;
      const pickedAudioOnly: VideoStreamTrack = this.pickBestAudioTrack(bundle.dashAudios, targetAudioQn);
      const audioUrl: string = cfg.audioIgnoreCdn
        ? pickedAudioOnly.baseUrl
        : NetUtil.pickCdnUrl(pickedAudioOnly.baseUrl, pickedAudioOnly.backupUrls, cfg.cdnNode, cfg.biliDirectTraffic, cfg.customCdnHost);
      await this.loadDirectUrlInternal(gen, audioUrl, startMs);
      return pickedAudioOnly;
    }

    // 流畅优先模式强制最高 720P 起播
    let effectiveTarget: number = targetQuality;
    if (cfg.smoothPriority === 'on' && effectiveTarget > 64) {
      effectiveTarget = 64;
    }

    let videoLadder: VideoStreamTrack[] = [];
    let targetTrack: VideoStreamTrack | null = null;
    let quickStartTrack: VideoStreamTrack | null = null;
    let audioTrack: VideoStreamTrack | null = null;

    if (bundle.dashVideos.length > 0) {
      const rawBest: VideoStreamTrack = this.pickBestVideoTrack(bundle.dashVideos, effectiveTarget, cfg.preferVideoCodec);
      videoLadder = this.buildVideoLadder(bundle.dashVideos, rawBest, cfg);
      targetTrack = videoLadder[videoLadder.length - 1];
      if (allowFastStart && cfg.smartFastStart && videoLadder.length > 1) {
        quickStartTrack = this.pickQuickStartTrack(videoLadder, targetTrack);
      }
      const initialTrack: VideoStreamTrack = quickStartTrack !== null ? quickStartTrack : targetTrack;
      this.activeVideoLadder = videoLadder;
      this.activeQualityId = initialTrack.id;
      if (quickStartTrack !== null && targetTrack.id > quickStartTrack.id) {
        this.pendingUpgradeTarget = targetTrack;
      }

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
      }
    }

    // Story 竖屏秒开或用户显式选择「直链兼容 (MP4)」引擎时优先走同源 MP4 直链，失败时无缝切回 DASH
    if ((preferDirect || cfg.playerEngine === 'direct_mp4') && this.fallbackDirectUrl !== '') {
      const directUrl: string = this.fallbackDirectUrl;
      this.fallbackDirectUrl = '';
      if (videoLadder.length > 0) {
        this.fallbackProxyBundle = bundle;
        this.fallbackProxyLadder = videoLadder;
        this.fallbackProxyAudio = audioTrack;
        this.fallbackProxyQuickTrack = quickStartTrack;
      } else {
        this.fallbackStage = 2;
      }
      await this.loadDirectUrlInternal(gen, directUrl, startMs);
      return quickStartTrack !== null ? quickStartTrack : targetTrack;
    }

    if (videoLadder.length > 0 && targetTrack !== null) {
      // 精简 MPD 轨道表（仅放秒开轨 + 目标轨），减少 HiStreamer 解析耗时，同时保留二级直连 DASH 兜底
      const compactLadder: VideoStreamTrack[] = (quickStartTrack !== null && quickStartTrack.id !== targetTrack.id)
        ? [quickStartTrack, targetTrack]
        : [targetTrack];
      this.activeVideoLadder = compactLadder;
      this.fallbackProxyBundle = bundle;
      this.fallbackProxyLadder = compactLadder;
      this.fallbackProxyAudio = audioTrack;
      this.fallbackProxyQuickTrack = quickStartTrack;
      // 主链路走 100% 原生 C++ HiStreamer 直连就近 CDN DASH（零 JS 代理、零 rcp 带宽争抢，保留反代+MP4 二三级兜底）
      await this.loadDashSession(gen, bundle, compactLadder, audioTrack, quickStartTrack, 'direct');
      return quickStartTrack !== null ? quickStartTrack : targetTrack;
    }

    if (this.fallbackDirectUrl !== '') {
      this.fallbackStage = 2;
      const directUrl: string = this.fallbackDirectUrl;
      this.fallbackDirectUrl = '';
      await this.loadDirectUrlInternal(gen, directUrl, startMs);
      return null;
    }
    this.callbacks.onError('未获取到可用视频流');
    return null;
  }

  private matchesPreferredCodec(codecs: string, prefer: string): boolean {
    const low: string = codecs.toLowerCase();
    if (prefer === 'hevc') {
      return low.startsWith('hev') || low.startsWith('hvc');
    }
    if (prefer === 'av1') {
      return low.startsWith('av01') || low.startsWith('av1');
    }
    return low.startsWith('avc');
  }

  private pickBestAudioTrack(tracks: VideoStreamTrack[], targetAudioQn: number): VideoStreamTrack {
    for (let i = 0; i < tracks.length; i++) {
      if (tracks[i].id === targetAudioQn) {
        return tracks[i];
      }
    }
    let best: VideoStreamTrack = tracks[0];
    for (let i = 0; i < tracks.length; i++) {
      const t: VideoStreamTrack = tracks[i];
      if (t.id <= targetAudioQn && t.id > best.id) {
        best = t;
      }
    }
    return best;
  }

  private pickBestVideoTrack(tracks: VideoStreamTrack[], targetQn: number, preferCodec: string = 'avc'): VideoStreamTrack {
    // 优先寻找匹配目标清晰度且匹配首选编码（AVC / HEVC / AV1）的轨道
    let exactAny: VideoStreamTrack | null = null;
    for (let i = 0; i < tracks.length; i++) {
      const t: VideoStreamTrack = tracks[i];
      if (t.id === targetQn) {
        if (this.matchesPreferredCodec(t.codecs, preferCodec)) {
          return t;
        }
        if (exactAny === null) {
          exactAny = t;
        }
      }
    }
    if (exactAny !== null) {
      return exactAny;
    }
    // 否则找不超过 targetQn 的最高清且首选编码的轨道
    let best: VideoStreamTrack = tracks[0];
    for (let i = 0; i < tracks.length; i++) {
      const t: VideoStreamTrack = tracks[i];
      if (t.id <= targetQn && (t.id > best.id || (t.id === best.id && this.matchesPreferredCodec(t.codecs, preferCodec)))) {
        best = t;
      }
    }
    return best;
  }

  private async loadDashSession(
    gen: number,
    bundle: PlayStreamBundle,
    videoLadder: VideoStreamTrack[],
    audioTrack: VideoStreamTrack | null,
    quickStartTrack: VideoStreamTrack | null,
    dashMode: string
  ): Promise<void> {
    await this.enqueueOp(async () => {
      if (gen !== this.loadGen || this.player === null) {
        return;
      }
      try {
        this.prepareStarted = false;
        if (this.currentState !== 'idle' && this.currentState !== 'released') {
          await this.player.reset();
        }
        if (gen !== this.loadGen || this.player === null) {
          return;
        }
        let mpdUrl: string = '';
        if (dashMode === 'hybrid') {
          mpdUrl = await LocalMpdServer.shared().publishHybridDashSession(bundle, videoLadder, audioTrack);
        } else if (dashMode === 'proxy') {
          mpdUrl = await LocalMpdServer.shared().publishProxyDashSession(bundle, videoLadder, audioTrack);
        } else {
          mpdUrl = await LocalMpdServer.shared().publishDirectDashSession(bundle, videoLadder, audioTrack);
        }
        if (gen !== this.loadGen || this.player === null) {
          return;
        }
        if (mpdUrl === '') {
          this.handlePlaybackError(gen, '本机 MPD 服务启动失败');
          return;
        }
        const cfgNow: AppSettings = PrefsStore.settings();
        const bufDur: number = cfgNow.smoothPriority === 'on'
          ? Math.min(3, cfgNow.bufferDurationSec)
          : Math.max(2, cfgNow.bufferDurationSec);
        const startTrack: VideoStreamTrack = quickStartTrack !== null
          ? quickStartTrack
          : videoLadder[videoLadder.length - 1];
        const src: media.MediaSource = media.createMediaSourceWithUrl(mpdUrl, this.buildHeaders());
        const strategy: media.PlaybackStrategy = {
          preferredBufferDuration: bufDur,
          preferredBufferDurationForPlaying: quickStartTrack !== null ? 0.1 : 0.2,
          showFirstFrameOnPrepare: true
        };
        if (startTrack.width > 0 && startTrack.height > 0) {
          strategy.preferredWidth = startTrack.width;
          strategy.preferredHeight = startTrack.height;
        }
        await this.player.setMediaSource(src, strategy);
      } catch (e) {
        if (gen !== this.loadGen) {
          return;
        }
        this.handlePlaybackError(gen, '加载 DASH 流失败: ' + String(e));
      }
    });
  }

  private async loadDirectUrlInternal(gen: number, url: string, startMs: number): Promise<void> {
    if (url === '') {
      return;
    }
    this.pendingSeekMs = startMs;
    await this.enqueueOp(async () => {
      if (gen !== this.loadGen || this.player === null) {
        return;
      }
      try {
        if (this.currentState !== 'idle' && this.currentState !== 'released') {
          await this.player.reset();
        }
        if (gen !== this.loadGen || this.player === null) {
          return;
        }
        const directBuf: number = Math.max(2, PrefsStore.settings().bufferDurationSec);
        const src: media.MediaSource = media.createMediaSourceWithUrl(url, this.buildHeaders());
        await this.player.setMediaSource(src, {
          preferredBufferDuration: directBuf,
          preferredBufferDurationForPlaying: 0.3,
          showFirstFrameOnPrepare: true
        });
      } catch (e) {
        if (gen !== this.loadGen) {
          return;
        }
        this.handlePlaybackError(gen, '加载视频流失败: ' + String(e));
      }
    });
  }

  async loadDirectUrl(url: string, startMs: number = 0, autoPlay: boolean = true): Promise<void> {
    if (this.disposed || url === '') {
      return;
    }
    await this.ensureCreated();
    if (this.disposed || this.player === null) {
      return;
    }
    const gen: number = ++this.loadGen;
    this.clearUpgradeTimer();
    this.pendingUpgradeTarget = null;
    this.activeVideoLadder = [];
    this.fallbackStage = 2;
    this.autoPlayNextPrepare = autoPlay;
    if (autoPlay) {
      this.claimAudioFocus();
    }
    this.fallbackDirectUrl = '';
    this.fallbackProxyBundle = null;
    this.fallbackProxyLadder = [];
    this.fallbackProxyAudio = null;
    this.fallbackProxyQuickTrack = null;
    await this.loadDirectUrlInternal(gen, url, startMs);
  }

  togglePlayPause(): void {
    if (this.disposed || this.player === null) {
      return;
    }
    if (this.currentState === 'playing') {
      void this.player.pause().catch(() => {});
    } else if (this.currentState === 'paused' || this.currentState === 'prepared' || this.currentState === 'completed') {
      this.claimAudioFocus();
      try {
        this.player.setVolume(this.currentVolume);
      } catch (_ve) {
      }
      void this.player.play().catch(() => {});
    }
  }

  pause(): void {
    if (this.player !== null && this.currentState === 'playing') {
      void this.player.pause().catch(() => {});
    }
  }

  play(): void {
    if (!this.disposed && this.player !== null && (this.currentState === 'paused' || this.currentState === 'prepared' || this.currentState === 'completed')) {
      this.claimAudioFocus();
      try {
        this.player.setVolume(this.currentVolume);
      } catch (_ve) {
      }
      void this.player.play().catch(() => {});
    }
  }

  seekTo(ms: number): void {
    if (this.player === null) {
      return;
    }
    const clamped: number = Math.max(0, Math.floor(ms));
    if (this.currentState === 'prepared' || this.currentState === 'playing' ||
      this.currentState === 'paused' || this.currentState === 'completed') {
      this.player.seek(clamped, media.SeekMode.SEEK_CLOSEST);
    }
  }

  setSpeed(speed: number): void {
    this.currentSpeed = speed;
    if (this.player !== null && (this.currentState === 'prepared' || this.currentState === 'playing' ||
      this.currentState === 'paused')) {
      this.player.setSpeed(this.mapSpeed(speed));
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

  /** 启动后台音频播放保活与系统播控中心 */
  async enableBackgroundAudio(enable: boolean): Promise<void> {
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      return;
    }
    if (enable && !this.bgRunning) {
      try {
        const info: wantAgent.WantAgentInfo = {
          wants: [{ bundleName: AppCtx.bundleName(), abilityName: AppCtx.abilityName() }],
          actionType: wantAgent.OperationType.START_ABILITY,
          requestCode: 0,
          actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
        };
        const agent: WantAgent = await wantAgent.getWantAgent(info);
        await backgroundTaskManager.startBackgroundRunning(ctx, backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK, agent);
        this.bgRunning = true;
      } catch (_e) {
      }
    } else if (!enable && this.bgRunning) {
      try {
        await backgroundTaskManager.stopBackgroundRunning(ctx);
      } catch (_e) {
      }
      this.bgRunning = false;
    }
  }

  getAvSession(): avSession.AVSession | null {
    return this.session;
  }

  async ensureSessionReady(): Promise<avSession.AVSession | null> {
    await this.ensureAvSession();
    return this.session;
  }

  private async ensureAvSession(): Promise<void> {
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      return;
    }
    try {
      if (this.session === null) {
        this.session = await avSession.createAVSession(ctx, 'BalaBalaPlayer', 'video');
        try {
          await this.session.setExtras({ 'requireAbilityList': ['url-cast'] });
        } catch (_ex) {
        }
        this.session.on('play', () => {
          this.play();
        });
        this.session.on('pause', () => {
          this.pause();
        });
        this.session.on('seek', (timeMs: number) => {
          this.seekTo(timeMs);
        });
        this.session.on('outputDeviceChange', (state: avSession.ConnectionState, device: avSession.OutputDeviceInfo) => {
          if (this.callbacks.onCastDeviceChange !== undefined) {
            this.callbacks.onCastDeviceChange(state, device);
          }
        });
        await this.session.activate();
      }
      await this.session.setAVMetadata({
        assetId: 'balabala_video',
        title: this.currentTitle,
        artist: this.currentAuthor,
        mediaImage: this.currentCover,
        duration: this.currentDurationMs > 0 ? this.currentDurationMs : 0
      });
    } catch (_e) {
    }
  }

  private async syncAvSessionState(playing: boolean, positionMs: number): Promise<void> {
    if (this.session === null) {
      return;
    }
    try {
      await this.session.setAVPlaybackState({
        state: playing ? avSession.PlaybackState.PLAYBACK_STATE_PLAY : avSession.PlaybackState.PLAYBACK_STATE_PAUSE,
        position: { elapsedTime: Math.max(0, Math.floor(positionMs)), updateTime: Date.now() },
        speed: this.currentSpeed
      });
    } catch (_e) {
    }
  }

  /** 启动鸿蒙原生画中画小窗（PiPWindow） */
  async startPiP(xController: XComponentController, navigationId: string): Promise<boolean> {
    try {
      if (!PiPWindow.isPiPEnabled()) {
        return false;
      }
      const ctx = AppCtx.abilityOrNull();
      if (ctx === null) {
        return false;
      }
      if (this.pipCtrl === null) {
        this.pipCtrl = await PiPWindow.create({
          context: ctx,
          componentController: xController,
          navigationId: navigationId,
          templateType: PiPWindow.PiPTemplateType.VIDEO_PLAY,
          contentWidth: 1920,
          contentHeight: 1080
        });
        this.pipCtrl.on('controlPanelActionEvent', (event: PiPWindow.PiPActionEventType, status?: number) => {
          if (event === 'playbackStateChanged') {
            if (status === 1) {
              this.play();
            } else {
              this.pause();
            }
          }
        });
      }
      await this.pipCtrl.startPiP();
      return true;
    } catch (_e) {
      return false;
    }
  }

  async stopPiP(): Promise<void> {
    if (this.pipCtrl !== null) {
      try {
        await this.pipCtrl.stopPiP();
      } catch (_e) {
      }
    }
  }

  async release(): Promise<void> {
    this.silenceAndPauseNow(true);
    this.fallbackDirectUrl = '';
    this.fallbackProxyBundle = null;
    this.fallbackProxyLadder = [];
    this.fallbackProxyAudio = null;
    this.fallbackProxyQuickTrack = null;
    this.activeVideoLadder = [];
    await this.stopPiP();
    this.pipCtrl = null;
    await this.enableBackgroundAudio(false);
    if (this.session !== null) {
      try {
        await this.session.deactivate();
        await this.session.destroy();
      } catch (_e) {
      }
      this.session = null;
    }
    await this.enqueueOp(async () => {
      if (this.player !== null) {
        const av: media.AVPlayer = this.player;
        this.player = null;
        try {
          av.off('stateChange');
          av.off('timeUpdate');
          av.off('durationUpdate');
          av.off('videoSizeChange');
          av.off('trackChange');
          av.off('bufferingUpdate');
          av.off('startRenderFrame');
          av.off('error');
        } catch (_oe) {
        }
        let recycled: boolean = false;
        if (AvPlayerController.pooledPlayer === null) {
          try {
            await av.reset();
            AvPlayerController.pooledPlayer = av;
            recycled = true;
          } catch (_re) {
          }
        }
        if (!recycled) {
          try {
            await av.release();
          } catch (_e) {
          }
        }
      }
      this.currentState = 'released';
    });
  }
}
