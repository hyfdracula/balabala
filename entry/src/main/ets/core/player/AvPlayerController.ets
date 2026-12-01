import { media } from '@kit.MediaKit';
import { avSession } from '@kit.AVSessionKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { wantAgent, WantAgent } from '@kit.AbilityKit';
import { PiPWindow } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppCtx } from '../../common/AppCtx';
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
  onStutterDowngrade?: () => void;
  onVideoSize?: (width: number, height: number) => void;
}

/**
 * 鸿蒙原生播放引擎控制器（PlayerEngine 实现）：
 * - 优先使用 AVPlayer + MediaSourceLoader 硬件直解 B 站 DASH 音画分离流（1080P/4K/60帧）；
 * - 遇到不支持编码或源异常时，无缝回退至带 Referer/Cookie 的 MP4 durl 或直播 HLS 流；
 * - 集成 AVSession 系统播控中心、AUDIO_PLAYBACK 后台保活与 PiPWindow 系统画中画。
 */
export class AvPlayerController {
  // 全局单活音视频播放互斥锁：任意新视频起播时瞬间静音并暂停旧实例，彻底杜绝双视频同时发声
  private static activeOwner: AvPlayerController | null = null;

  private player: media.AVPlayer | null = null;
  private session: avSession.AVSession | null = null;
  private pipCtrl: PiPWindow.PiPController | null = null;
  private bgRunning: boolean = false;
  private disposed: boolean = false;
  private surfaceId: string = '';
  private currentState: string = 'idle';
  private pendingSeekMs: number = 0;
  private currentSpeed: number = 1.0;
  private currentVolume: number = 1.0;
  private loopSingle: boolean = false;
  private videoWidth: number = 0;
  private videoHeight: number = 0;
  private autoPlayNextPrepare: boolean = true;
  private stallTimestamps: number[] = [];
  private fallbackDirectUrl: string = '';
  private fallbackDashBundle: PlayStreamBundle | null = null;
  private fallbackDashVideo: VideoStreamTrack | null = null;
  private fallbackDashAudio: VideoStreamTrack | null = null;
  private triedFallback: boolean = false;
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

  async init(surfaceId: string): Promise<void> {
    this.surfaceId = surfaceId;
    if (this.player !== null) {
      if (this.currentState === 'initialized' && surfaceId !== '') {
        this.player.surfaceId = surfaceId;
      }
      return;
    }
    try {
      const av: media.AVPlayer = await media.createAVPlayer();
      this.player = av;
      this.bindEvents(av);
    } catch (e) {
      this.callbacks.onError('初始化原生播放器失败: ' + String(e));
    }
  }

  private bindEvents(av: media.AVPlayer): void {
    av.on('stateChange', (state: string) => {
      const gen: number = this.loadGen;
      this.currentState = state;
      this.callbacks.onStateChange(state);
      if (state === 'initialized') {
        if (this.disposed || gen !== this.loadGen) {
          return;
        }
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
    if (!this.triedFallback && this.fallbackDirectUrl !== '') {
      this.triedFallback = true;
      const url: string = this.fallbackDirectUrl;
      this.fallbackDirectUrl = '';
      void this.loadDirectUrlInternal(gen, url, this.pendingSeekMs);
      return;
    }
    if (!this.triedFallback && this.fallbackDashBundle !== null && this.fallbackDashVideo !== null) {
      this.triedFallback = true;
      const b: PlayStreamBundle = this.fallbackDashBundle;
      const v: VideoStreamTrack = this.fallbackDashVideo;
      const a: VideoStreamTrack | null = this.fallbackDashAudio;
      this.fallbackDashBundle = null;
      this.fallbackDashVideo = null;
      this.fallbackDashAudio = null;
      void this.loadDashSession(gen, b, v, a);
      return;
    }
    this.callbacks.onError(msg);
  }

  setMetadata(title: string, author: string, cover: string, durationMs: number): void {
    this.currentTitle = title;
    this.currentAuthor = author;
    this.currentCover = cover;
    this.currentDurationMs = durationMs;
    void this.ensureAvSession();
  }

  /** 智能选择最佳清晰度轨道与 CDN 线路，并通过本机反代 DASH / 纯音频 / 直链起播 */
  async playBundle(
    bundle: PlayStreamBundle,
    targetQuality: number,
    directFallbackUrl: string,
    startMs: number = 0,
    autoPlay: boolean = true,
    audioOnly: boolean = false,
    preferDirect: boolean = false
  ): Promise<VideoStreamTrack | null> {
    if (this.disposed) {
      return null;
    }
    const gen: number = ++this.loadGen;
    const cfg: AppSettings = PrefsStore.settings();
    this.triedFallback = false;
    this.stallTimestamps = [];
    this.autoPlayNextPrepare = autoPlay;
    if (autoPlay) {
      this.claimAudioFocus();
    }
    this.fallbackDirectUrl = directFallbackUrl !== '' ? directFallbackUrl : bundle.durlFallbackUrl;
    this.fallbackDashBundle = null;
    this.fallbackDashVideo = null;
    this.fallbackDashAudio = null;
    this.pendingSeekMs = startMs;

    // 仅音频模式（听视频）：只拉取 DASH 音频轨，大幅省流并支持后台持续播放
    if (audioOnly && bundle.dashAudios.length > 0) {
      const pickedAudioOnly: VideoStreamTrack = bundle.dashAudios[0];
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

    let videoTrack: VideoStreamTrack | null = null;
    let audioTrack: VideoStreamTrack | null = null;
    if (bundle.dashVideos.length > 0) {
      const pickedVideo: VideoStreamTrack = this.pickBestVideoTrack(bundle.dashVideos, effectiveTarget);
      if (pickedVideo.width > 0 && pickedVideo.height > 0) {
        this.videoWidth = pickedVideo.width;
        this.videoHeight = pickedVideo.height;
        if (this.callbacks.onVideoSize !== undefined) {
          this.callbacks.onVideoSize(pickedVideo.width, pickedVideo.height);
        }
      }
      const pickedAudio: VideoStreamTrack | null = bundle.dashAudios.length > 0 ? bundle.dashAudios[0] : null;
      videoTrack = {
        id: pickedVideo.id,
        label: pickedVideo.label,
        baseUrl: NetUtil.pickCdnUrl(pickedVideo.baseUrl, pickedVideo.backupUrls, cfg.cdnNode, cfg.biliDirectTraffic, cfg.customCdnHost),
        backupUrls: pickedVideo.backupUrls,
        bandwidth: pickedVideo.bandwidth,
        mimeType: pickedVideo.mimeType,
        codecs: pickedVideo.codecs,
        width: pickedVideo.width,
        height: pickedVideo.height,
        frameRate: pickedVideo.frameRate,
        initRange: pickedVideo.initRange,
        indexRange: pickedVideo.indexRange
      };
      if (pickedAudio !== null) {
        audioTrack = {
          id: pickedAudio.id,
          label: pickedAudio.label,
          baseUrl: cfg.audioIgnoreCdn
            ? pickedAudio.baseUrl
            : NetUtil.pickCdnUrl(pickedAudio.baseUrl, pickedAudio.backupUrls, cfg.cdnNode, cfg.biliDirectTraffic, cfg.customCdnHost),
          backupUrls: pickedAudio.backupUrls,
          bandwidth: pickedAudio.bandwidth,
          mimeType: pickedAudio.mimeType,
          codecs: pickedAudio.codecs,
          width: pickedAudio.width,
          height: pickedAudio.height,
          frameRate: pickedAudio.frameRate,
          initRange: pickedAudio.initRange,
          indexRange: pickedAudio.indexRange
        };
      }
    }

    // Story 竖屏秒开或用户显式选择「直链兼容 (MP4)」引擎时优先走同源 MP4 直链，失败时无缝切回 DASH
    if ((preferDirect || cfg.playerEngine === 'direct_mp4') && this.fallbackDirectUrl !== '') {
      const directUrl: string = this.fallbackDirectUrl;
      this.fallbackDirectUrl = '';
      if (videoTrack !== null) {
        this.fallbackDashBundle = bundle;
        this.fallbackDashVideo = videoTrack;
        this.fallbackDashAudio = audioTrack;
      } else {
        this.triedFallback = true;
      }
      await this.loadDirectUrlInternal(gen, directUrl, startMs);
      return videoTrack;
    }

    if (videoTrack !== null) {
      await this.loadDashSession(gen, bundle, videoTrack, audioTrack);
      return videoTrack;
    }

    if (this.fallbackDirectUrl !== '') {
      this.triedFallback = true;
      const directUrl: string = this.fallbackDirectUrl;
      this.fallbackDirectUrl = '';
      await this.loadDirectUrlInternal(gen, directUrl, startMs);
      return null;
    }
    this.callbacks.onError('未获取到可用视频流');
    return null;
  }

  private pickBestVideoTrack(tracks: VideoStreamTrack[], targetQn: number): VideoStreamTrack {
    // 优先寻找匹配目标清晰度且为 H.264 (avc1) 的轨道（鸿蒙硬解兼容性与功耗最佳）
    let exactAny: VideoStreamTrack | null = null;
    for (let i = 0; i < tracks.length; i++) {
      const t: VideoStreamTrack = tracks[i];
      if (t.id === targetQn) {
        if (t.codecs.startsWith('avc')) {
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
    // 否则找不超过 targetQn 的最高清 AVC 轨道
    let best: VideoStreamTrack = tracks[0];
    for (let i = 0; i < tracks.length; i++) {
      const t: VideoStreamTrack = tracks[i];
      if (t.id <= targetQn && (t.id > best.id || (t.id === best.id && t.codecs.startsWith('avc')))) {
        best = t;
      }
    }
    return best;
  }

  private async loadDashSession(
    gen: number,
    bundle: PlayStreamBundle,
    videoTrack: VideoStreamTrack,
    audioTrack: VideoStreamTrack | null
  ): Promise<void> {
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
        const mpdUrl: string = await LocalMpdServer.shared().publishDashSession(bundle, videoTrack, audioTrack);
        if (gen !== this.loadGen || this.player === null) {
          return;
        }
        if (mpdUrl === '') {
          this.handlePlaybackError(gen, '本机 MPD 服务启动失败');
          return;
        }
        const bufDur: number = PrefsStore.settings().smoothPriority === 'on' ? 3 : 5;
        const src: media.MediaSource = media.createMediaSourceWithUrl(mpdUrl, this.buildHeaders());
        await this.player.setMediaSource(src, {
          preferredBufferDuration: bufDur,
          preferredBufferDurationForPlaying: 0.5,
          showFirstFrameOnPrepare: true
        });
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
        const src: media.MediaSource = media.createMediaSourceWithUrl(url, this.buildHeaders());
        await this.player.setMediaSource(src, {
          preferredBufferDuration: 4,
          preferredBufferDurationForPlaying: 0.5,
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
    if (this.disposed || this.player === null || url === '') {
      return;
    }
    const gen: number = ++this.loadGen;
    this.triedFallback = true;
    this.autoPlayNextPrepare = autoPlay;
    if (autoPlay) {
      this.claimAudioFocus();
    }
    this.fallbackDirectUrl = '';
    this.fallbackDashBundle = null;
    this.fallbackDashVideo = null;
    this.fallbackDashAudio = null;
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

  private async ensureAvSession(): Promise<void> {
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      return;
    }
    try {
      if (this.session === null) {
        this.session = await avSession.createAVSession(ctx, 'BalaBalaPlayer', 'video');
        this.session.on('play', () => {
          this.play();
        });
        this.session.on('pause', () => {
          this.pause();
        });
        this.session.on('seek', (timeMs: number) => {
          this.seekTo(timeMs);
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
    this.fallbackDashBundle = null;
    this.fallbackDashVideo = null;
    this.fallbackDashAudio = null;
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
        try {
          await this.player.release();
        } catch (_e) {
        }
        this.player = null;
      }
      this.currentState = 'released';
    });
  }
}
