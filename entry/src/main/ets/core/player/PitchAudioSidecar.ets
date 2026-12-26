import { hilog } from '@kit.PerformanceAnalysisKit';
import vrRender, { PitchAudioStatus } from 'libvr_render.so';
import { DiagLog } from '../../common/DiagLog';
import { LocalMpdServer } from './DashMpdBuilder';
import {
  classifyLocalOrProxyAudioUri,
  normalizePitchPlaybackSpeed,
  PITCH_ACTIVE_POLL_MS,
  PITCH_OPEN_POLL_MS,
  PitchAudioUriPlan,
  shouldFallbackOnSidecarStatus,
  shouldKeepPitchAudioSidecarActive,
  shouldSidecarPlayNow,
  shouldSyncMasterTimeOnSidecarUpdate
} from './PitchAudioSyncRules';

export interface PitchSidecarSyncContext {
  sourceKey: string;
  disposed: boolean;
  liveStreamMode: boolean;
  remoteCastActive: boolean;
  pureAudioStream: boolean;
  speed: number;
  volume: number;
  nativeState: string;
  isBuffering: boolean;
  userPausedIntent: boolean;
  seekPending: boolean;
  currentPosMs: number;
  activeDashSid: number;
  directAudioUrl: string;
  directBackupUrls: string[];
  directMimeType: string;
}

/**
 * 原生立体声 WSOLA 倍速原调音频侧路协调器：
 * - 当播放倍速 != 1.0x（0.5x / 0.75x / 1.25x / 1.5x / 1.75x / 2.0x / 3.0x）时接管音频输出；
 * - 底层通过本机回环音频代理（或本地缓存文件 FD）独立解码 PCM，经无重采样立体声 WSOLA 变速后
 *   以原生 1.0x 速率送入 OH_AudioRenderer（完全绕开系统 AVPlayer AudioSpeed/libsonic 导致的变调失真）；
 * - 侧路预热完成前保持 AVPlayer 原声不断音；就绪瞬间无声隙接管；任何解封装/解码/渲染异常立即无感回退 AVPlayer 原声。
 */
export class PitchAudioSidecar {
  private nativeSessionId: number = 0;
  private standaloneProxySid: number = 0;
  private activeSourceKey: string = '';
  private failedSourceKey: string = '';
  private stickyActiveForSource: boolean = false;
  private prewarmRequestedSourceKey: string = '';
  private openedUri: string = '';
  private openingToken: number = 0;
  private openStartedTs: number = 0;
  private isOpen: boolean = false;
  private ownsAudioOutput: boolean = false;
  private lastPlayingCmd: boolean = false;
  private lastAppliedSpeed: number = 1.0;
  private lastAppliedVolume: number = 1.0;
  private pollTimer: number = -1;
  private destroyed: boolean = false;
  private lastCtx: PitchSidecarSyncContext | null = null;
  private onOwnershipChange: (ownsAudio: boolean) => void;

  constructor(onOwnershipChange: (ownsAudio: boolean) => void) {
    this.onOwnershipChange = onOwnershipChange;
  }

  isAudibleOwner(): boolean {
    return this.ownsAudioOutput && !this.destroyed;
  }

  isOpenOrActive(): boolean {
    return (this.isOpen || this.ownsAudioOutput) && !this.destroyed;
  }

  prewarm(ctx: PitchSidecarSyncContext): void {
    if (this.destroyed || ctx.disposed || ctx.sourceKey === '') {
      return;
    }
    this.prewarmRequestedSourceKey = ctx.sourceKey;
    this.syncState(ctx);
  }

  private setOwnership(nextOwns: boolean): void {
    if (this.ownsAudioOutput === nextOwns) {
      return;
    }
    this.ownsAudioOutput = nextOwns;
    this.onOwnershipChange(nextOwns);
  }

  private clearPollTimer(): void {
    if (this.pollTimer >= 0) {
      clearTimeout(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  private releaseStandaloneProxy(): void {
    const sid: number = this.standaloneProxySid;
    this.standaloneProxySid = 0;
    if (sid > 0) {
      LocalMpdServer.shared().cancelSession(sid);
    }
  }

  private ensureNativeSession(): number {
    if (this.destroyed) {
      return 0;
    }
    if (this.nativeSessionId <= 0) {
      try {
        this.nativeSessionId = vrRender.createPitchAudioSession();
      } catch (err) {
        const msg: string = 'pitch createSession err=' + String(err);
        DiagLog.record('AUDIO', msg);
        hilog.warn(0x0000, 'BalaPitch', '%{public}s', msg);
        this.nativeSessionId = 0;
      }
    }
    return this.nativeSessionId;
  }

  private stopActiveRun(keepFailedMark: boolean): void {
    this.openingToken += 1;
    this.clearPollTimer();
    const hadOpen: boolean = this.isOpen;
    this.isOpen = false;
    this.stickyActiveForSource = false;
    this.prewarmRequestedSourceKey = '';
    this.openedUri = '';
    this.openStartedTs = 0;
    this.lastPlayingCmd = false;
    if (!keepFailedMark) {
      this.failedSourceKey = '';
    }
    if (this.nativeSessionId > 0) {
      try {
        vrRender.stopPitchAudioSession(this.nativeSessionId);
      } catch (_e) {
      }
    }
    this.releaseStandaloneProxy();
    this.setOwnership(false);
    if (hadOpen) {
      const stopMsg: string = 'pitch sidecar stopped keepFail=' + (keepFailedMark ? '1' : '0');
      DiagLog.record('AUDIO', stopMsg);
      hilog.info(0x0000, 'BalaPitch', '%{public}s', stopMsg);
    }
  }

  private markFailedAndFallback(sourceKey: string, reason: string): void {
    if (sourceKey !== '') {
      this.failedSourceKey = sourceKey;
    }
    const fbMsg: string = 'pitch sidecar fallback reason=' + reason;
    DiagLog.record('AUDIO', fbMsg);
    hilog.warn(0x0000, 'BalaPitch', '%{public}s', fbMsg);
    this.stopActiveRun(true);
  }

  private resolveAudioSourcePlan(ctx: PitchSidecarSyncContext): PitchAudioUriPlan {
    const dashAudioProxyUrl: string = ctx.activeDashSid > 0
      ? LocalMpdServer.shared().getSessionAudioProxyUrl(ctx.activeDashSid)
      : '';
    return classifyLocalOrProxyAudioUri(ctx.directAudioUrl, dashAudioProxyUrl);
  }

  syncState(ctx: PitchSidecarSyncContext): void {
    this.lastCtx = ctx;
    if (this.destroyed || ctx.disposed) {
      this.stopActiveRun(false);
      return;
    }

    if (ctx.sourceKey !== this.activeSourceKey) {
      this.activeSourceKey = ctx.sourceKey;
      const keepPrewarm: boolean = this.prewarmRequestedSourceKey !== '' && this.prewarmRequestedSourceKey === ctx.sourceKey;
      this.stopActiveRun(false);
      if (keepPrewarm) {
        this.prewarmRequestedSourceKey = ctx.sourceKey;
      }
    }

    const uriPlan: PitchAudioUriPlan = this.resolveAudioSourcePlan(ctx);
    const prewarmForSource: boolean = this.prewarmRequestedSourceKey !== '' && this.prewarmRequestedSourceKey === ctx.sourceKey;
    const shouldActivate: boolean = shouldKeepPitchAudioSidecarActive({
      disposed: ctx.disposed,
      liveStreamMode: ctx.liveStreamMode,
      remoteCastActive: ctx.remoteCastActive,
      speed: ctx.speed,
      nativeState: ctx.nativeState,
      failedForCurrentSource: this.failedSourceKey !== '' && this.failedSourceKey === ctx.sourceKey,
      hasAudioSource: uriPlan.kind !== 'none'
    }, this.stickyActiveForSource, prewarmForSource);

    if (!shouldActivate) {
      if (this.isOpen || this.ownsAudioOutput) {
        this.stopActiveRun(this.failedSourceKey !== '' && this.failedSourceKey === ctx.sourceKey);
      }
      return;
    }

    this.stickyActiveForSource = true;

    const cleanSpeed: number = normalizePitchPlaybackSpeed(ctx.speed);
    const cleanVol: number = Math.max(0.0, Math.min(1.0, Number.isFinite(ctx.volume) ? ctx.volume : 1.0));
    const wantPlay: boolean = shouldSidecarPlayNow(
      ctx.nativeState,
      ctx.isBuffering,
      ctx.userPausedIntent,
      ctx.seekPending
    );

    if (!this.isOpen) {
      void this.beginOpen(ctx, uriPlan, cleanSpeed, cleanVol);
      return;
    }

    if (this.nativeSessionId > 0) {
      const speedChanged: boolean = Math.abs(this.lastAppliedSpeed - cleanSpeed) > 0.001;
      if (speedChanged) {
        this.lastAppliedSpeed = cleanSpeed;
        try {
          vrRender.setPitchAudioSpeed(this.nativeSessionId, cleanSpeed);
        } catch (_se) {
        }
      }
      if (Math.abs(this.lastAppliedVolume - cleanVol) > 0.001) {
        this.lastAppliedVolume = cleanVol;
        try {
          vrRender.setPitchAudioVolume(this.nativeSessionId, cleanVol);
        } catch (_ve) {
        }
      }
      const playingChanged: boolean = this.lastPlayingCmd !== wantPlay;
      const syncMasterNow: boolean = shouldSyncMasterTimeOnSidecarUpdate(
        speedChanged,
        playingChanged,
        this.ownsAudioOutput
      );
      if (this.ownsAudioOutput) {
        this.applyPlayingState(wantPlay, syncMasterNow ? ctx.currentPosMs : -1);
      } else if (syncMasterNow && ctx.currentPosMs >= 0) {
        try {
          vrRender.syncPitchAudioMasterTime(this.nativeSessionId, Math.max(0, Math.floor(ctx.currentPosMs)), wantPlay);
        } catch (_ms) {
        }
      }
    }
  }

  private applyPlayingState(wantPlay: boolean, masterPosMs: number): void {
    if (this.nativeSessionId <= 0 || !this.isOpen) {
      return;
    }
    try {
      if (masterPosMs >= 0) {
        vrRender.syncPitchAudioMasterTime(this.nativeSessionId, masterPosMs, wantPlay);
      }
      if (this.lastPlayingCmd !== wantPlay) {
        this.lastPlayingCmd = wantPlay;
        vrRender.setPitchAudioPlaying(this.nativeSessionId, wantPlay);
      }
    } catch (_pe) {
    }
  }

  private async beginOpen(
    ctx: PitchSidecarSyncContext,
    uriPlan: PitchAudioUriPlan,
    cleanSpeed: number,
    cleanVol: number
  ): Promise<void> {
    const token: number = ++this.openingToken;
    const sourceKey: string = ctx.sourceKey;
    this.isOpen = true;
    this.openStartedTs = Date.now();
    this.lastAppliedSpeed = cleanSpeed;
    this.lastAppliedVolume = cleanVol;
    this.lastPlayingCmd = false;

    let targetUri: string = uriPlan.uri;
    if (uriPlan.kind === 'needs_proxy') {
      try {
        const mime: string = ctx.directMimeType !== '' ? ctx.directMimeType : 'audio/mp4';
        const proxySid: number = await LocalMpdServer.shared().publishStandaloneAudioProxy(
          uriPlan.uri,
          ctx.directBackupUrls,
          mime
        );
        if (this.destroyed || token !== this.openingToken || this.activeSourceKey !== sourceKey) {
          if (proxySid > 0) {
            LocalMpdServer.shared().cancelSession(proxySid);
          }
          return;
        }
        if (proxySid <= 0) {
          this.markFailedAndFallback(sourceKey, 'standalone_proxy_failed');
          return;
        }
        this.releaseStandaloneProxy();
        this.standaloneProxySid = proxySid;
        targetUri = LocalMpdServer.shared().getSessionAudioProxyUrl(proxySid);
      } catch (err) {
        if (!this.destroyed && token === this.openingToken) {
          this.markFailedAndFallback(sourceKey, 'standalone_proxy_err:' + String(err));
        }
        return;
      }
    }

    if (this.destroyed || token !== this.openingToken || targetUri === '') {
      if (!this.destroyed && token === this.openingToken) {
        this.markFailedAndFallback(sourceKey, 'empty_target_uri');
      }
      return;
    }

    const sid: number = this.ensureNativeSession();
    if (sid <= 0) {
      this.markFailedAndFallback(sourceKey, 'native_session_unavailable');
      return;
    }

    const latestCtx: PitchSidecarSyncContext = this.lastCtx !== null && this.lastCtx.sourceKey === sourceKey
      ? this.lastCtx
      : ctx;
    const startMs: number = Math.max(0, Math.floor(latestCtx.currentPosMs));
    const latestSpeed: number = normalizePitchPlaybackSpeed(latestCtx.speed);
    const latestVol: number = Math.max(0.0, Math.min(1.0, Number.isFinite(latestCtx.volume) ? latestCtx.volume : cleanVol));
    const usageMode: number = latestCtx.pureAudioStream ? 1 : 0;
    this.lastAppliedSpeed = latestSpeed;
    this.lastAppliedVolume = latestVol;

    let openOk: boolean = false;
    try {
      openOk = vrRender.openPitchAudioUri(sid, targetUri, startMs, latestSpeed, latestVol, usageMode);
    } catch (err) {
      DiagLog.record('AUDIO', 'pitch openUri err=' + String(err));
      openOk = false;
    }
    if (!openOk) {
      this.markFailedAndFallback(sourceKey, 'open_uri_rejected');
      return;
    }

    this.openedUri = targetUri;
    const wantPlayOnOpen: boolean = shouldSidecarPlayNow(
      latestCtx.nativeState,
      latestCtx.isBuffering,
      latestCtx.userPausedIntent,
      latestCtx.seekPending
    );
    try {
      vrRender.syncPitchAudioMasterTime(sid, startMs, wantPlayOnOpen);
    } catch (_me) {
    }
    const openMsg: string = 'pitch sidecar open sid=' + String(sid) +
      ' speed=' + String(latestSpeed) +
      ' startMs=' + String(startMs) +
      ' usage=' + String(usageMode);
    DiagLog.record('AUDIO', openMsg);
    hilog.info(0x0000, 'BalaPitch', '%{public}s', openMsg);
    this.scheduleStatusPoll(token, sourceKey, PITCH_OPEN_POLL_MS);
  }

  private scheduleStatusPoll(token: number, sourceKey: string, delayMs: number): void {
    this.clearPollTimer();
    if (this.destroyed || token !== this.openingToken || !this.isOpen) {
      return;
    }
    this.pollTimer = setTimeout(() => {
      this.pollTimer = -1;
      if (this.destroyed || token !== this.openingToken || !this.isOpen || this.nativeSessionId <= 0) {
        return;
      }
      this.checkNativeHealthAndPromote(token, sourceKey);
    }, delayMs);
  }

  private checkNativeHealthAndPromote(token: number, sourceKey: string): void {
    if (this.destroyed || !this.isOpen || this.nativeSessionId <= 0) {
      return;
    }
    let st: PitchAudioStatus | null = null;
    try {
      st = vrRender.getPitchAudioStatus(this.nativeSessionId);
    } catch (_e) {
      this.markFailedAndFallback(sourceKey, 'status_query_throw');
      return;
    }
    if (st === null) {
      return;
    }
    const elapsedMs: number = this.openStartedTs > 0 ? Math.max(0, Date.now() - this.openStartedTs) : 0;
    if (shouldFallbackOnSidecarStatus(st.state, st.healthy, st.ready, elapsedMs)) {
      const errTag: string = st.error !== '' ? st.error : ('open_timeout_' + String(elapsedMs) + 'ms');
      this.markFailedAndFallback(sourceKey, errTag);
      return;
    }

    if (st.ready && !this.ownsAudioOutput) {
      const curCtx: PitchSidecarSyncContext | null = this.lastCtx;
      const wantPlay: boolean = curCtx !== null && shouldSidecarPlayNow(
        curCtx.nativeState,
        curCtx.isBuffering,
        curCtx.userPausedIntent,
        curCtx.seekPending
      );
      const posMs: number = curCtx !== null ? Math.max(0, Math.floor(curCtx.currentPosMs)) : 0;
      this.applyPlayingState(wantPlay, posMs);
      this.setOwnership(true);
      const actMsg: string = 'pitch sidecar active sid=' + String(this.nativeSessionId) +
        ' sr=' + String(st.sampleRate) +
        ' ch=' + String(st.channels) +
        ' openMs=' + String(elapsedMs);
      DiagLog.record('AUDIO', actMsg);
      hilog.info(0x0000, 'BalaPitch', '%{public}s', actMsg);
      this.scheduleStatusPoll(token, sourceKey, PITCH_ACTIVE_POLL_MS);
      return;
    }

    this.scheduleStatusPoll(token, sourceKey, this.ownsAudioOutput ? PITCH_ACTIVE_POLL_MS : PITCH_OPEN_POLL_MS);
  }

  onTimeUpdate(timeMs: number, avPlaying: boolean): void {
    if (this.destroyed || !this.isOpen || this.nativeSessionId <= 0) {
      return;
    }
    const cleanMs: number = Math.max(0, Math.floor(timeMs));
    if (this.lastCtx !== null) {
      this.lastCtx.currentPosMs = cleanMs;
    }
    const wantPlay: boolean = avPlaying &&
      (this.lastCtx === null || (!this.lastCtx.isBuffering && !this.lastCtx.userPausedIntent && !this.lastCtx.seekPending));
    try {
      vrRender.syncPitchAudioMasterTime(this.nativeSessionId, cleanMs, wantPlay);
    } catch (_e) {
    }
    if (this.ownsAudioOutput) {
      if (this.lastPlayingCmd !== wantPlay) {
        this.lastPlayingCmd = wantPlay;
        try {
          vrRender.setPitchAudioPlaying(this.nativeSessionId, wantPlay);
        } catch (_pe) {
        }
      }
    }
  }

  onSeek(targetMs: number): void {
    if (this.destroyed || !this.isOpen || this.nativeSessionId <= 0) {
      return;
    }
    const cleanMs: number = Math.max(0, Math.floor(targetMs));
    if (this.lastCtx !== null) {
      this.lastCtx.currentPosMs = cleanMs;
    }
    try {
      vrRender.seekPitchAudio(this.nativeSessionId, cleanMs);
    } catch (_e) {
    }
  }

  setVolume(vol: number): void {
    const cleanVol: number = Math.max(0.0, Math.min(1.0, Number.isFinite(vol) ? vol : 1.0));
    this.lastAppliedVolume = cleanVol;
    if (this.lastCtx !== null) {
      this.lastCtx.volume = cleanVol;
    }
    if (this.destroyed || !this.isOpen || this.nativeSessionId <= 0) {
      return;
    }
    try {
      vrRender.setPitchAudioVolume(this.nativeSessionId, cleanVol);
    } catch (_e) {
    }
  }

  pauseImmediate(): void {
    if (this.destroyed || !this.isOpen || this.nativeSessionId <= 0) {
      return;
    }
    this.lastPlayingCmd = false;
    try {
      vrRender.setPitchAudioPlaying(this.nativeSessionId, false);
    } catch (_e) {
    }
  }

  resetForNewSource(): void {
    this.activeSourceKey = '';
    this.lastCtx = null;
    this.stopActiveRun(false);
  }

  destroy(): void {
    if (this.destroyed) {
      return;
    }
    this.destroyed = true;
    this.openingToken += 1;
    this.clearPollTimer();
    this.isOpen = false;
    this.stickyActiveForSource = false;
    this.prewarmRequestedSourceKey = '';
    this.openedUri = '';
    this.lastPlayingCmd = false;
    this.lastCtx = null;
    this.ownsAudioOutput = false;
    this.releaseStandaloneProxy();
    const sid: number = this.nativeSessionId;
    this.nativeSessionId = 0;
    if (sid > 0) {
      try {
        vrRender.destroyPitchAudioSession(sid);
      } catch (_e) {
      }
    }
  }
}
