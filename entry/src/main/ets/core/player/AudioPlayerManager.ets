import { fileIo } from '@kit.CoreFileKit';
import { DiagLog } from '../../common/DiagLog';
import { InAppPipManager } from '../../common/InAppPip';
import { StorageKeys } from '../../common/StorageKeys';
import { Toast } from '../../common/Toast';
import {
  AudioQueueSnapshot,
  AudioTrackItem,
  AudioUpSourceContinuation,
  AudioUpSourceCursor,
  LivePlayInfo,
  OfflineCacheItem,
  PlayerRouteParam,
  PlayStreamBundle,
  SubtitleCue,
  VideoCardItem,
  VideoDetailModel,
  VideoPagePart,
  VideoSeasonEpisode,
  VideoStreamTrack,
  VideoViewPoint
} from '../../common/Types';
import { BiliUpSpaceApi, UpVideosPage } from '../api/BiliUpSpaceApi';
import { BiliVideoApi, PlayerV2Meta, qualityLabelOf } from '../api/BiliVideoApi';
import {
  UpSourcePageAdvanceMeta,
  appendUniqueUpSourceTracks,
  applyMultiUpSourcePageToContinuation,
  applySingleUpSourcePageToContinuation,
  formatAudioUpSourceLabel,
  hasMoreUpSourcePages,
  normalizeAudioUpSourceContinuation,
  pickNextMultiUpSourceCursorIndex,
  resolveContinuousLoopModeForUpSource,
  shouldFetchMoreUpSourceOnAdvance,
  shouldPrefetchNextUpSourcePage
} from '../../feature/listen/ListenUpSourceRules';
import { BiliHttp } from '../net/BiliHttp';
import { PrefsStore } from '../storage/PrefsStore';
import { isResumePositionCompleted, isWatchProgressCompleted } from '../storage/WatchProgressHelper';
import { WatchProgressSync } from '../storage/WatchProgressSync';
import { AvPlayerController, PlayerCallbacks } from './AvPlayerController';
import {
  AUDIO_LOOP_MODE_LIST,
  AudioAutoCompleteDecision,
  AudioLoopMode,
  cycleAudioLoopMode,
  normalizeAudioLoopMode,
  resolveAudioAutoCompleteDecision,
  resolveAudioNextIndex,
  resolveAudioPrevIndex,
  shouldEnableNativeSingleLoop,
  shouldPrewarmNextAudioTrack
} from './AudioLoopModeRules';
import {
  AudioSmartToggleAction,
  AudioTrackFetchKind,
  decideAudioToggleWithLoadState,
  resolveAudioColdStartResumePosMs,
  resolveAudioTrackFetchKind
} from './AudioResumeRules';
import { normalizeLocalFilePath } from './OfflinePlaybackRules';
import { PlayPreloadCache } from './PlayPreloadCache';
import { SleepTimerManager } from './SleepTimerManager';
import { AudioToggleAction, decideAudioUiToggleIntent, shouldDispatchUiProgressUpdate } from './SystemMediaBridge';
import {
  resolveAuthoritativeVideoCid,
  shouldRetryStreamWithAuthoritativeCid,
  VideoCidResolution
} from './VideoCidRules';
import { playerResolveAudioManagerBgPlayPolicy } from '../../feature/player/PlayerAudioModeRules';

interface CachedAudioBundle {
  bundle: PlayStreamBundle;
  fetchedAt: number;
}

export interface AudioHandoffOptions {
  autoPlay?: boolean;
  videoReturnMode?: boolean;
  expandMiniBar?: boolean;
  isBangumi?: boolean;
  seasonId?: number;
  epId?: number;
  durationMs?: number;
  preloadedLiveUrls?: string[];
}

const STREAM_CACHE_TTL_MS: number = 10 * 60 * 1000;

export function audioQualityShortLabel(qn: number): string {
  if (qn === 30251) {
    return 'Hi-Res';
  }
  if (qn === 30250) {
    return '杜比';
  }
  if (qn === 30280) {
    return '192K';
  }
  if (qn === 30232) {
    return '132K';
  }
  if (qn === 30216) {
    return '64K';
  }
  if (qn <= 0) {
    return '自动';
  }
  return qualityLabelOf(qn);
}

/**
 * 全局独立音频播放引擎（BiliMusic 音频能力核心）：
 * - 独立持有纯音频模式 AvPlayerController，完全脱离 PlayerPage 生命周期，支持跨页收听、锁屏/蓝牙切歌与后台保活；
 * - 支持队列管理、列表循环/顺序播放/播完暂停/单曲循环/随机播放、倍速、定时关闭、音质切换（Hi-Res/杜比/192K/132K/64K）、
 *   曲末自动预热下一首流与后台切歌宽限保活；
 * - 自动同步字幕（作为实时滚动歌词）、章节目录、分 P 展开，以及与完整视频播放页的断点互转。
 */
export class AudioPlayerManager {
  private static instance: AudioPlayerManager | null = null;

  static shared(): AudioPlayerManager {
    if (AudioPlayerManager.instance === null) {
      AudioPlayerManager.instance = new AudioPlayerManager();
    }
    return AudioPlayerManager.instance;
  }

  static makeTrackKey(bvid: string, cid: number, roomId: number = 0): string {
    if (roomId > 0) {
      return 'live_' + String(roomId);
    }
    return 'av_' + bvid + '_' + String(cid);
  }

  static fromVideoCard(card: VideoCardItem, sourceTag: string = ''): AudioTrackItem {
    const isLive: boolean = card.isLive === true || card.roomId > 0;
    return {
      key: AudioPlayerManager.makeTrackKey(card.bvid, card.cid, isLive ? card.roomId : 0),
      bvid: card.bvid,
      aid: card.aid,
      cid: card.cid,
      title: card.title,
      artist: card.ownerName,
      artistMid: card.ownerMid,
      artistFace: card.ownerFace,
      cover: card.cover,
      durationSec: card.duration > 0 ? card.duration : 0,
      isLive: isLive,
      roomId: isLive ? card.roomId : 0,
      localFilePath: card.localFilePath !== undefined && card.localFilePath !== '' ? card.localFilePath : undefined,
      sourceTag: sourceTag !== '' ? sourceTag : (card.tname !== '' ? card.tname : undefined)
    };
  }

  static fromOfflineCache(item: OfflineCacheItem): AudioTrackItem {
    return {
      key: AudioPlayerManager.makeTrackKey(item.bvid, item.cid, 0),
      bvid: item.bvid,
      aid: 0,
      cid: item.cid,
      title: item.title,
      artist: item.ownerName,
      artistMid: 0,
      artistFace: '',
      cover: item.cover,
      durationSec: item.durationSec > 0 ? item.durationSec : 0,
      localFilePath: item.filePath,
      sourceTag: '离线缓存'
    };
  }

  private ctrl: AvPlayerController | null = null;
  private queue: AudioTrackItem[] = [];
  private currentIdx: number = -1;
  private isPlaying: boolean = false;
  private isBuffering: boolean = false;
  private posMs: number = 0;
  private durMs: number = 0;
  private speed: number = 1.0;
  private loopMode: AudioLoopMode = AUDIO_LOOP_MODE_LIST;
  private qualityLabel: string = '音频';
  private activeAudioQn: number = 0;
  private errorMsg: string = '';

  private lyrics: SubtitleCue[] = [];
  private chapters: VideoViewPoint[] = [];
  private currentParts: VideoPagePart[] = [];
  private currentSeasonEps: VideoSeasonEpisode[] = [];
  private currentSeasonTitle: string = '';
  private availableAudioTracks: VideoStreamTrack[] = [];

  private loadSeq: number = 0;
  private loadInFlight: boolean = false;
  private loadStartedTs: number = 0;
  private prewarmedKey: string = '';
  private streamCache: Map<string, CachedAudioBundle> = new Map<string, CachedAudioBundle>();
  private liveUrlCache: Map<number, string[]> = new Map<number, string[]>();
  private lastPersistTs: number = 0;
  private lastUiPosSyncTs: number = 0;
  private lastHeartbeatSec: number = -1;

  private initialized: boolean = false;
  private videoReturnMode: boolean = false;
  private upSourceContinuation: AudioUpSourceContinuation | null = null;
  private continuationFetchInFlight: boolean = false;
  private continuationFetchPromise: Promise<number> | null = null;
  private continuationSeq: number = 0;

  private constructor() {
    AvPlayerController.setAudioFocusClaimListener((nextOwner: AvPlayerController): void => {
      this.handleExternalAudioFocusClaimed(nextOwner);
    });
  }

  /** 当前全局听引擎是否存在活跃听单/后台听视频会话（含播放中与暂停挂起态） */
  hasActiveSession(): boolean {
    return this.queue.length > 0 && this.currentIdx >= 0 && this.currentIdx < this.queue.length;
  }

  /** 当前全局听引擎是否正处于发声、缓冲加载或起播在途态 */
  isActivelyPlaying(): boolean {
    if (!this.hasActiveSession()) {
      return false;
    }
    return this.isPlaying ||
      this.loadInFlight ||
      (this.ctrl !== null && !this.ctrl.isDisposed() && this.ctrl.isActivelyPlayingOrResuming());
  }

  /** 返回当前持有的未释放底层播放器实例（供新页面手动待播态避让误静音） */
  getActiveController(): AvPlayerController | null {
    if (this.ctrl === null || this.ctrl.isDisposed()) {
      return null;
    }
    return this.ctrl;
  }

  /** 任意外部视频/直播/Story 播放器真正起播抢占焦点时，同步打断并替换/暂停当前全局音频会话（#831） */
  private handleExternalAudioFocusClaimed(nextOwner: AvPlayerController): void {
    if (this.ctrl !== null && nextOwner === this.ctrl) {
      return;
    }
    if (!this.hasActiveSession()) {
      return;
    }
    DiagLog.record('AUDIO', 'preempted by external playback videoReturn=' + (this.videoReturnMode ? '1' : '0'));
    this.pauseForVideoPlayerEntry();
  }

  /** 冷启动按需恢复上次听单快照（仅恢复上下文，不自动发声打扰用户） */
  initFromStorage(): void {
    if (this.initialized) {
      return;
    }
    this.initialized = true;
    const savedLoopMode: AudioLoopMode = PrefsStore.loadAudioLoopMode();
    const snap: AudioQueueSnapshot | null = PrefsStore.loadAudioQueueSnapshot();
    if (snap === null || snap.queue.length === 0) {
      this.loopMode = savedLoopMode;
      this.upSourceContinuation = null;
      this.syncAppStorage(false);
      return;
    }
    this.queue = snap.queue;
    this.currentIdx = snap.index;
    this.posMs = snap.positionMs;
    this.loopMode = normalizeAudioLoopMode(snap.loopMode);
    this.speed = snap.speed;
    this.videoReturnMode = snap.videoReturnMode === true;
    this.upSourceContinuation = normalizeAudioUpSourceContinuation(
      snap.upSourceContinuation as Object | undefined
    );
    const cur: AudioTrackItem | null = this.getCurrentTrack();
    const snapDurMs: number = snap.durationMs !== undefined && snap.durationMs > 0 ? snap.durationMs : 0;
    this.durMs = snapDurMs > 0 ? snapDurMs : (cur !== null && cur.durationSec > 0 ? cur.durationSec * 1000 : 0);
    if (cur !== null) {
      this.posMs = resolveAudioColdStartResumePosMs(this.posMs, this.durMs, cur.isLive === true);
    }
    this.syncAppStorage(true);
  }

  getUpSourceContinuation(): AudioUpSourceContinuation | null {
    return this.upSourceContinuation;
  }

  private clearUpSourceContinuation(): void {
    this.continuationSeq += 1;
    this.upSourceContinuation = null;
    this.continuationFetchInFlight = false;
    this.continuationFetchPromise = null;
    AppStorage.setOrCreate(StorageKeys.AUDIO_UP_SOURCE_LABEL, '');
    AppStorage.setOrCreate(StorageKeys.AUDIO_UP_SOURCE_LOADING_MORE, false);
  }

  getLoopMode(): AudioLoopMode {
    return this.loopMode;
  }

  getQueue(): AudioTrackItem[] {
    return this.queue.slice();
  }

  getCurrentIndex(): number {
    return this.currentIdx;
  }

  getCurrentTrack(): AudioTrackItem | null {
    if (this.currentIdx < 0 || this.currentIdx >= this.queue.length) {
      return null;
    }
    return this.queue[this.currentIdx];
  }

  getLyrics(): SubtitleCue[] {
    return this.lyrics;
  }

  getChapters(): VideoViewPoint[] {
    return this.chapters;
  }

  getCurrentParts(): VideoPagePart[] {
    return this.currentParts;
  }

  getCurrentSeasonEpisodes(): VideoSeasonEpisode[] {
    return this.currentSeasonEps;
  }

  getCurrentSeasonTitle(): string {
    return this.currentSeasonTitle;
  }

  getAvailableAudioTracks(): VideoStreamTrack[] {
    return this.availableAudioTracks;
  }

  getActiveAudioQn(): number {
    return this.activeAudioQn;
  }

  private ensureController(): AvPlayerController {
    if (this.ctrl !== null && !this.ctrl.isDisposed()) {
      return this.ctrl;
    }
    const cbs: PlayerCallbacks = {
      onStateChange: (state: string) => {
        const playingNow: boolean = state === 'playing';
        if (this.isPlaying !== playingNow) {
          this.isPlaying = playingNow;
          AppStorage.setOrCreate('audioPlaying', playingNow);
        }
        if (state === 'playing') {
          this.isBuffering = false;
          this.errorMsg = '';
          AppStorage.setOrCreate('audioBuffering', false);
          AppStorage.setOrCreate('audioError', '');
        } else if (state === 'paused' || state === 'stopped' || state === 'completed') {
          this.isBuffering = false;
          AppStorage.setOrCreate('audioBuffering', false);
        }
      },
      onTimeUpdate: (timeMs: number) => {
        if (!Number.isFinite(timeMs) || timeMs < 0) {
          return;
        }
        this.posMs = Math.floor(timeMs);
        const nowTs: number = Date.now();
        if (shouldDispatchUiProgressUpdate(AvPlayerController.isAppInBackground(), nowTs, this.lastUiPosSyncTs, 250)) {
          this.lastUiPosSyncTs = nowTs;
          AppStorage.setOrCreate('audioPosMs', this.posMs);
        }
        this.handlePlaybackTick();
      },
      onDuration: (durationMs: number) => {
        if (Number.isFinite(durationMs) && durationMs > 0) {
          this.durMs = Math.floor(durationMs);
          AppStorage.setOrCreate('audioDurMs', this.durMs);
        }
      },
      onBuffering: (buffering: boolean) => {
        if (this.isBuffering !== buffering) {
          this.isBuffering = buffering;
          AppStorage.setOrCreate('audioBuffering', buffering);
        }
      },
      onCompleted: () => {
        this.handleTrackCompleted();
      },
      onError: (msg: string) => {
        this.isPlaying = false;
        this.isBuffering = false;
        this.errorMsg = msg !== '' ? msg : '音频加载失败';
        AppStorage.setOrCreate('audioPlaying', false);
        AppStorage.setOrCreate('audioBuffering', false);
        AppStorage.setOrCreate('audioError', this.errorMsg);
        DiagLog.record('AUDIO', 'playback err=' + this.errorMsg);
      },
      onRefreshStream: async (resumeMs: number): Promise<boolean> => {
        const cur: AudioTrackItem | null = this.getCurrentTrack();
        if (cur === null) {
          return false;
        }
        this.streamCache.delete(cur.key);
        const wantAutoPlay: boolean = this.ctrl === null || !this.ctrl.isUserPaused();
        await this.loadTrackAt(this.currentIdx, resumeMs, wantAutoPlay, true);
        return true;
      },
      onPlayNext: () => {
        void this.playNext(false);
      },
      onPlayPrevious: () => {
        void this.playPrevious();
      },
      onExternalSeek: (targetMs: number) => {
        this.posMs = Math.max(0, Math.floor(targetMs));
        if (!AvPlayerController.isAppInBackground()) {
          this.lastUiPosSyncTs = Date.now();
          AppStorage.setOrCreate('audioPosMs', this.posMs);
        }
      }
    };
    this.ctrl = new AvPlayerController(cbs);
    return this.ctrl;
  }

  private handlePlaybackTick(): void {
    const cur: AudioTrackItem | null = this.getCurrentTrack();
    if (cur === null) {
      return;
    }
    const now: number = Date.now();
    // 1. 定期落盘进度与 B 站观看心跳（尊重无痕模式）
    if (now - this.lastPersistTs >= 5000) {
      this.lastPersistTs = now;
      this.persistSnapshot();
      const sec: number = Math.floor(this.posMs / 1000);
      if (!cur.isLive && cur.bvid !== '' && sec > 3 && !PrefsStore.settings().incognitoMode) {
        const durSec: number = this.durMs > 0 ? Math.floor(this.durMs / 1000) : Math.max(0, Math.floor(cur.durationSec));
        WatchProgressSync.recordLocalProgress(cur.bvid, cur.cid, sec, durSec, false, 0);
        if (BiliHttp.hasLoginCookie() && cur.cid > 0 && Math.abs(sec - this.lastHeartbeatSec) >= 15) {
          this.lastHeartbeatSec = sec;
          const reportSec: number = isWatchProgressCompleted(sec, durSec, false) ? -1 : sec;
          void BiliVideoApi.reportHeartbeat(cur.bvid, cur.cid, reportSec, durSec);
        }
      }
    }
    // 2. 曲末最后 15 秒预热下一首流地址，确保锁屏/后台跨曲零卡顿秒切（单曲循环 / 播完暂停 / 顺序播放末尾自动跳过）
    this.maybePrefetchUpSourceNextPage();
    if (shouldPrewarmNextAudioTrack(this.loopMode, cur.isLive === true, this.queue.length, this.currentIdx, this.durMs, this.posMs)) {
      const nextIdx: number = this.computeNextIndex(true);
      if (nextIdx >= 0 && nextIdx !== this.currentIdx) {
        const nextTrack: AudioTrackItem = this.queue[nextIdx];
        if (!nextTrack.isLive && (nextTrack.localFilePath ?? '') === '' && this.prewarmedKey !== nextTrack.key) {
          this.prewarmedKey = nextTrack.key;
          void this.prewarmTrackStream(nextTrack);
        }
      }
    }
  }

  private async prewarmTrackStream(track: AudioTrackItem): Promise<void> {
    if (track.isBangumi === true && (track.epId ?? 0) > 0) {
      try {
        const bgBundle: PlayStreamBundle | null = await BiliVideoApi.fetchBangumiPlayUrl(track.epId ?? 0, track.cid, 80);
        if (bgBundle !== null && (bgBundle.dashAudios.length > 0 || bgBundle.durlFallbackUrl !== '')) {
          this.streamCache.set(track.key, { bundle: bgBundle, fetchedAt: Date.now() });
        }
      } catch (_be) {
      }
      return;
    }
    if (track.bvid === '') {
      return;
    }
    try {
      let cid: number = PlayPreloadCache.resolveKnownCid(track.bvid, track.cid);
      if (cid > 0 && cid !== track.cid) {
        track.cid = cid;
      }
      if (cid <= 0) {
        const detail: VideoDetailModel | null = await BiliVideoApi.fetchDetail(track.bvid);
        if (detail !== null && detail.cid > 0) {
          cid = detail.cid;
          track.cid = cid;
          if (track.aid <= 0 && detail.aid > 0) {
            track.aid = detail.aid;
          }
        }
      }
      if (cid <= 0) {
        return;
      }
      let bundle: PlayStreamBundle | null = await BiliVideoApi.fetchPlayUrl(track.bvid, cid, 80);
      if (bundle === null || (bundle.dashAudios.length === 0 && bundle.durlFallbackUrl === '')) {
        const authDetail: VideoDetailModel | null = await BiliVideoApi.fetchDetail(track.bvid);
        const authCidRes: VideoCidResolution = resolveAuthoritativeVideoCid(authDetail, cid);
        if (shouldRetryStreamWithAuthoritativeCid(cid, authCidRes)) {
          PlayPreloadCache.recordStaleCidRedirect(track.bvid, cid, authCidRes.cid);
          cid = authCidRes.cid;
          track.cid = cid;
          bundle = await BiliVideoApi.fetchPlayUrl(track.bvid, cid, 80);
        }
      }
      if (bundle !== null && (bundle.dashAudios.length > 0 || bundle.durlFallbackUrl !== '')) {
        this.streamCache.set(track.key, { bundle: bundle, fetchedAt: Date.now() });
      }
    } catch (_e) {
    }
  }

  private handleTrackCompleted(): void {
    const finishedTrack: AudioTrackItem | null = this.getCurrentTrack();
    if (finishedTrack !== null && !finishedTrack.isLive && finishedTrack.bvid !== '' && !PrefsStore.settings().incognitoMode) {
      const doneDurSec: number = this.durMs > 0
        ? Math.max(1, Math.round(this.durMs / 1000))
        : Math.max(1, Math.floor(finishedTrack.durationSec));
      WatchProgressSync.recordLocalProgress(
        finishedTrack.bvid,
        finishedTrack.cid,
        doneDurSec,
        doneDurSec,
        true,
        0
      );
      AppStorage.setOrCreate('mineAssetsTick', Date.now());
      AppStorage.setOrCreate('mineHistoryTick', Date.now());
      if (BiliHttp.hasLoginCookie() && finishedTrack.cid > 0) {
        void BiliVideoApi.reportHeartbeat(finishedTrack.bvid, finishedTrack.cid, -1, doneDurSec).then(() => {
          AppStorage.setOrCreate('mineHistoryTick', Date.now());
        });
      }
    }
    const sleepConsumed: boolean = SleepTimerManager.shared().consumeAfterCurrentStop(false, true);
    if (
      !sleepConsumed &&
      shouldFetchMoreUpSourceOnAdvance(
        this.loopMode,
        this.queue.length,
        this.currentIdx,
        true,
        this.upSourceContinuation
      )
    ) {
      AvPlayerController.extendBackgroundSwitchGrace(10000);
      void this.advanceAfterUpSourceFetch(true);
      return;
    }
    this.finishTrackCompletedDecision(sleepConsumed);
  }

  private finishTrackCompletedDecision(sleepConsumed: boolean): void {
    const decision: AudioAutoCompleteDecision = resolveAudioAutoCompleteDecision(
      sleepConsumed,
      this.queue.length,
      this.currentIdx,
      this.loopMode
    );
    if (decision.action === 'replay_single') {
      AvPlayerController.extendBackgroundSwitchGrace(5000);
      if (this.ctrl !== null && !this.ctrl.isDisposed()) {
        this.ctrl.seekTo(0);
        this.ctrl.play();
      }
      return;
    }
    if (decision.action === 'play_next' && decision.nextIndex >= 0) {
      // 锁屏后台跨曲切换前延长 AUDIO_PLAYBACK 长时任务保活窗口，防异步拉流间隙被冻结
      AvPlayerController.extendBackgroundSwitchGrace(8500);
      void this.loadTrackAt(decision.nextIndex, 0, true, false);
      return;
    }
    this.isPlaying = false;
    this.posMs = 0;
    AppStorage.setOrCreate('audioPlaying', false);
    AppStorage.setOrCreate('audioPosMs', 0);
    this.persistSnapshot(true);
    if (decision.foregroundToast !== '' && !AvPlayerController.isAppInBackground()) {
      Toast.playerInfo(decision.foregroundToast);
    }
  }

  private maybePrefetchUpSourceNextPage(): void {
    if (
      shouldPrefetchNextUpSourcePage(
        this.loopMode,
        this.queue.length,
        this.currentIdx,
        this.upSourceContinuation,
        this.continuationFetchInFlight
      )
    ) {
      void this.loadMoreUpSourceTracks();
    }
  }

  /**
   * 自动拉取当前 UP 主来源（单 UP 或多 UP 混播）下一页投稿并去重追加至播放队列：
   * - 复用在途 Promise，避免播到队尾时并发重复拉取或提前误判 0 条回绕；
   * - 校验 continuationSeq，切换队列后自动丢弃过期分页响应。
   */
  async loadMoreUpSourceTracks(): Promise<number> {
    if (this.continuationFetchInFlight && this.continuationFetchPromise !== null) {
      return await this.continuationFetchPromise;
    }
    if (!hasMoreUpSourcePages(this.upSourceContinuation)) {
      return 0;
    }
    const seq: number = this.continuationSeq;
    const cont: AudioUpSourceContinuation | null = this.upSourceContinuation;
    if (cont === null) {
      return 0;
    }
    this.continuationFetchInFlight = true;
    AppStorage.setOrCreate(StorageKeys.AUDIO_UP_SOURCE_LOADING_MORE, true);

    const task: Promise<number> = (async (): Promise<number> => {
      try {
        if (cont.kind === 'up_single') {
          const pageRes: UpVideosPage = await BiliUpSpaceApi.fetchUpVideosPage(
            cont.mid,
            cont.nextPage,
            cont.order,
            '',
            cont.lastAid
          );
          if (seq !== this.continuationSeq || this.upSourceContinuation === null) {
            return 0;
          }
          const appended = appendUniqueUpSourceTracks(
            this.queue,
            pageRes.items,
            cont.upName,
            cont.upFace,
            '来源 · ' + cont.upName
          );
          const singleMeta: UpSourcePageAdvanceMeta = {
            hasMore: pageRes.hasMore,
            totalCount: pageRes.totalCount,
            lastAid: pageRes.lastAid,
            ok: pageRes.ok
          };
          this.upSourceContinuation = applySingleUpSourcePageToContinuation(
            this.upSourceContinuation,
            singleMeta,
            appended.addedCount
          );
          if (pageRes.totalCount > 0 && PrefsStore.isListenUpSource(cont.mid)) {
            PrefsStore.updateListenUpSourceMeta(cont.mid, pageRes.totalCount);
          }
          if (appended.addedCount > 0) {
            this.queue = appended.queue;
            this.syncAppStorage(true);
            this.persistSnapshot(false);
          } else {
            this.syncAppStorage(false);
            this.persistSnapshot(false);
          }
          return appended.addedCount;
        }

        const cIdx: number = pickNextMultiUpSourceCursorIndex(cont);
        const cursors: AudioUpSourceCursor[] = cont.multiCursors ?? [];
        if (cIdx < 0 || cIdx >= cursors.length) {
          return 0;
        }
        const curCursor: AudioUpSourceCursor = cursors[cIdx];
        const pageRes: UpVideosPage = await BiliUpSpaceApi.fetchUpVideosPage(
          curCursor.mid,
          curCursor.nextPage,
          'pubdate',
          '',
          curCursor.lastAid
        );
        if (seq !== this.continuationSeq || this.upSourceContinuation === null) {
          return 0;
        }
        const appended = appendUniqueUpSourceTracks(
          this.queue,
          pageRes.items,
          curCursor.name,
          curCursor.face,
          '来源 · ' + curCursor.name
        );
        const multiMeta: UpSourcePageAdvanceMeta = {
          hasMore: pageRes.hasMore,
          totalCount: pageRes.totalCount,
          lastAid: pageRes.lastAid,
          ok: pageRes.ok
        };
        this.upSourceContinuation = applyMultiUpSourcePageToContinuation(
          this.upSourceContinuation,
          cIdx,
          multiMeta,
          appended.addedCount
        );
        if (pageRes.totalCount > 0 && PrefsStore.isListenUpSource(curCursor.mid)) {
          PrefsStore.updateListenUpSourceMeta(curCursor.mid, pageRes.totalCount);
        }
        if (appended.addedCount > 0) {
          this.queue = appended.queue;
          this.syncAppStorage(true);
          this.persistSnapshot(false);
        } else {
          this.syncAppStorage(false);
          this.persistSnapshot(false);
        }
        return appended.addedCount;
      } catch (err) {
        DiagLog.record('AUDIO', 'loadMoreUpSourceTracks err=' + String(err));
        return 0;
      } finally {
        if (seq === this.continuationSeq) {
          this.continuationFetchInFlight = false;
          this.continuationFetchPromise = null;
          AppStorage.setOrCreate(StorageKeys.AUDIO_UP_SOURCE_LOADING_MORE, false);
        }
      }
    })();

    this.continuationFetchPromise = task;
    return await task;
  }

  private async advanceAfterUpSourceFetch(fromAutoComplete: boolean): Promise<void> {
    const prevLen: number = this.queue.length;
    const prevSeq: number = this.continuationSeq;
    await this.loadMoreUpSourceTracks();
    if (prevSeq !== this.continuationSeq) {
      return;
    }
    if (this.queue.length > prevLen && prevLen < this.queue.length) {
      AvPlayerController.extendBackgroundSwitchGrace(8500);
      await this.loadTrackAt(prevLen, 0, true, false);
      return;
    }
    if (fromAutoComplete) {
      this.finishTrackCompletedDecision(false);
      return;
    }
    const nextIdx: number = this.computeNextIndex(false);
    if (nextIdx < 0) {
      Toast.playerInfo('已到听单末尾');
      return;
    }
    AvPlayerController.extendBackgroundSwitchGrace(8000);
    await this.loadTrackAt(nextIdx, 0, true, false);
  }

  private computeNextIndex(fromAutoComplete: boolean): number {
    return resolveAudioNextIndex(this.queue.length, this.currentIdx, this.loopMode, fromAutoComplete);
  }

  private computePrevIndex(): number {
    return resolveAudioPrevIndex(this.queue.length, this.currentIdx, this.loopMode);
  }

  private syncAppStorage(bumpQueueRev: boolean): void {
    const cur: AudioTrackItem | null = this.getCurrentTrack();
    AppStorage.setOrCreate('audioActive', cur !== null);
    AppStorage.setOrCreate('audioPlaying', this.isPlaying);
    AppStorage.setOrCreate('audioBuffering', this.isBuffering);
    AppStorage.setOrCreate('audioError', this.errorMsg);
    AppStorage.setOrCreate('audioTrackKey', cur !== null ? cur.key : '');
    AppStorage.setOrCreate('audioTitle', cur !== null ? cur.title : '');
    AppStorage.setOrCreate('audioArtist', cur !== null ? cur.artist : '');
    AppStorage.setOrCreate('audioCover', cur !== null ? cur.cover : '');
    AppStorage.setOrCreate('audioIsLive', cur !== null && cur.isLive === true);
    AppStorage.setOrCreate('audioPosMs', this.posMs);
    AppStorage.setOrCreate('audioDurMs', this.durMs);
    AppStorage.setOrCreate('audioSpeed', this.speed);
    AppStorage.setOrCreate(StorageKeys.AUDIO_LOOP_MODE, this.loopMode);
    AppStorage.setOrCreate('audioQualityLabel', this.qualityLabel);
    AppStorage.setOrCreate('audioSleepMode', SleepTimerManager.shared().getModeMin());
    AppStorage.setOrCreate('audioSleepRemainSec', SleepTimerManager.shared().getRemainSec());
    AppStorage.setOrCreate(StorageKeys.AUDIO_VIDEO_RETURN_MODE, cur !== null && this.videoReturnMode);
    AppStorage.setOrCreate(StorageKeys.AUDIO_UP_SOURCE_LABEL, cur !== null ? formatAudioUpSourceLabel(this.upSourceContinuation) : '');
    AppStorage.setOrCreate(StorageKeys.AUDIO_UP_SOURCE_LOADING_MORE, cur !== null && this.continuationFetchInFlight);
    if (bumpQueueRev) {
      const prevRev: number = AppStorage.get<number>('audioQueueRev') ?? 0;
      AppStorage.setOrCreate('audioQueueRev', prevRev + 1);
    }
  }

  private bumpMetaRev(): void {
    const prev: number = AppStorage.get<number>('audioMetaRev') ?? 0;
    AppStorage.setOrCreate('audioMetaRev', prev + 1);
  }

  private persistSnapshot(syncFlush: boolean = false): void {
    if (this.queue.length === 0 || this.currentIdx < 0) {
      PrefsStore.saveAudioQueueSnapshot(null, syncFlush);
      return;
    }
    PrefsStore.saveAudioQueueSnapshot({
      queue: this.queue,
      index: this.currentIdx,
      positionMs: this.posMs,
      loopMode: this.loopMode,
      speed: this.speed,
      videoReturnMode: this.videoReturnMode ? true : undefined,
      durationMs: this.durMs > 0 ? this.durMs : undefined,
      upSourceContinuation: this.upSourceContinuation !== null ? this.upSourceContinuation : undefined
    }, syncFlush);
  }

  /** 应用退后台或销毁前同步落盘当前实时进度与上下文，杜绝冷杀丢快照 */
  flushSnapshotImmediate(): void {
    if (this.queue.length === 0 || this.currentIdx < 0) {
      return;
    }
    if (this.ctrl !== null && !this.ctrl.isDisposed()) {
      const livePos: number = this.ctrl.getCurrentPosMs();
      if (Number.isFinite(livePos) && livePos > 0) {
        this.posMs = Math.floor(livePos);
      }
    }
    this.persistSnapshot(true);
  }

  async playQueue(
    tracks: AudioTrackItem[],
    startIndex: number = 0,
    startMs: number = 0,
    autoPlay: boolean = true,
    preserveVideoReturnMode: boolean = false,
    preserveUpContinuation: boolean = false
  ): Promise<void> {
    if (tracks.length === 0) {
      return;
    }
    if (!this.initialized) {
      this.loopMode = PrefsStore.loadAudioLoopMode();
      this.initialized = true;
    }
    // 互斥关闭应用内视频小窗，彻底杜绝双轨重叠与浮层冲突
    if (InAppPipManager.isActive()) {
      InAppPipManager.close();
    }
    if (!preserveVideoReturnMode) {
      this.videoReturnMode = false;
    }
    if (!preserveUpContinuation) {
      this.clearUpSourceContinuation();
    }
    this.queue = tracks.slice();
    const safeIdx: number = Math.max(0, Math.min(this.queue.length - 1, startIndex));
    await this.loadTrackAt(safeIdx, startMs, autoPlay, false);
  }

  /** 启动带 UP 主来源自动跨页续播能力的纯音频队列（单 UP 或多 UP 来源混播通用） */
  async playUpSourceQueue(
    tracks: AudioTrackItem[],
    startIndex: number,
    continuation: AudioUpSourceContinuation,
    autoPlay: boolean = true,
    ensureContinuousMode: boolean = true
  ): Promise<void> {
    if (tracks.length === 0) {
      return;
    }
    if (!this.initialized) {
      this.loopMode = PrefsStore.loadAudioLoopMode();
      this.initialized = true;
    }
    const targetLoop: AudioLoopMode = resolveContinuousLoopModeForUpSource(this.loopMode, ensureContinuousMode);
    if (targetLoop !== this.loopMode) {
      this.setLoopMode(targetLoop);
    }
    this.continuationSeq += 1;
    this.continuationFetchInFlight = false;
    this.continuationFetchPromise = null;
    this.upSourceContinuation = normalizeAudioUpSourceContinuation(continuation as Object);
    await this.playQueue(tracks, startIndex, 0, autoPlay, false, true);
  }

  /**
   * 进入低功耗暂停挂起态（#617 关闭后台播放或视频已暂停时离页）：
   * - 释放旧音频控制器、不发起任何拉流与解码、不申请后台长时任务；
   * - 保留预载流缓存与精确进度，展示听视频播控条，用户可随时一点即播或点击直返视频详情页。
   */
  private suspendTracksInPausedStandby(
    tracks: AudioTrackItem[],
    startIndex: number,
    startMs: number,
    durationMsHint: number = 0
  ): void {
    if (tracks.length === 0) {
      return;
    }
    if (!this.initialized) {
      this.loopMode = PrefsStore.loadAudioLoopMode();
      this.initialized = true;
    }
    if (InAppPipManager.isActive()) {
      InAppPipManager.close();
    }
    this.loadSeq += 1;
    this.loadInFlight = false;
    this.clearUpSourceContinuation();
    if (this.ctrl !== null && !this.ctrl.isDisposed()) {
      const dead: AvPlayerController = this.ctrl;
      this.ctrl = null;
      dead.silenceAndPauseNow(true);
      void dead.release();
    }
    this.queue = tracks.slice();
    const safeIdx: number = Math.max(0, Math.min(this.queue.length - 1, startIndex));
    this.currentIdx = safeIdx;
    const track: AudioTrackItem = this.queue[safeIdx];
    const resolvedDurMs: number = durationMsHint > 0
      ? Math.floor(durationMsHint)
      : (track.durationSec > 0 ? track.durationSec * 1000 : 0);
    this.durMs = resolvedDurMs;
    const rawStartMs: number = Math.max(0, Math.floor(startMs));
    this.posMs = (track.isLive !== true && rawStartMs > 0 && isResumePositionCompleted(rawStartMs, this.durMs, false))
      ? 0
      : rawStartMs;
    this.isPlaying = false;
    this.isBuffering = false;
    this.errorMsg = '';
    this.prewarmedKey = '';
    this.lastHeartbeatSec = -1;
    this.lyrics = [];
    this.chapters = [];
    this.currentParts = [];
    this.currentSeasonEps = [];
    this.currentSeasonTitle = '';
    this.availableAudioTracks = [];
    this.qualityLabel = track.isLive === true
      ? '听直播'
      : ((track.localFilePath ?? '') !== '' ? '离线' : '听视频');
    this.syncAppStorage(true);
    this.bumpMetaRev();
    this.persistSnapshot(false);
  }

  async playSingleCard(
    card: VideoCardItem,
    queueCards?: VideoCardItem[],
    index: number = 0,
    startMs: number = 0,
    sourceTag: string = ''
  ): Promise<void> {
    if (queueCards !== undefined && queueCards.length > 0) {
      const tracks: AudioTrackItem[] = [];
      for (let i = 0; i < queueCards.length; i++) {
        tracks.push(AudioPlayerManager.fromVideoCard(queueCards[i], sourceTag));
      }
      const safeIdx: number = Math.max(0, Math.min(tracks.length - 1, index));
      await this.playQueue(tracks, safeIdx, startMs, true);
      return;
    }
    const single: AudioTrackItem = AudioPlayerManager.fromVideoCard(card, sourceTag);
    await this.playQueue([single], 0, startMs, true);
  }

  /** 从视频卡片/竖屏等入口直接以全屏「听音乐」模式起播，免先加载视频画面 */
  openVideoCardInMusicPlayer(
    card: VideoCardItem,
    sourceTag: string = '视频卡片',
    startMs: number = 0
  ): void {
    if (card.isLive || card.bvid.trim() === '') {
      return;
    }
    void this.playSingleCard(card, undefined, 0, Math.max(0, Math.floor(startMs)), sourceTag);
    AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_SHEET_OPEN, true);
  }

  /** 从视频播放页无感移交至全局纯音频引擎（保留当前进度、队列与已拉取流缓存；支持 #617 低功耗暂停挂起与直返视频） */
  async handoffFromVideoPlayer(
    card: VideoCardItem,
    startMs: number,
    playlistCards?: VideoCardItem[],
    playlistIdx: number = 0,
    preloadedBundle?: PlayStreamBundle | null,
    options?: AudioHandoffOptions
  ): Promise<void> {
    const autoPlay: boolean = options?.autoPlay !== false;
    const videoReturn: boolean = options?.videoReturnMode === true;
    const expandMini: boolean = options?.expandMiniBar === true;
    const isBangumi: boolean = options?.isBangumi === true;
    const seasonId: number = options?.seasonId !== undefined && options.seasonId > 0 ? Math.floor(options.seasonId) : 0;
    const epId: number = options?.epId !== undefined && options.epId > 0 ? Math.floor(options.epId) : 0;
    const durHintMs: number = options?.durationMs !== undefined && options.durationMs > 0
      ? Math.floor(options.durationMs)
      : ((preloadedBundle !== undefined && preloadedBundle !== null && preloadedBundle.durationMs > 0)
        ? Math.floor(preloadedBundle.durationMs)
        : 0);
    const canPrimeBundle: boolean = preloadedBundle !== undefined && preloadedBundle !== null &&
      (preloadedBundle.dashAudios.length > 0 || preloadedBundle.durlFallbackUrl !== '');

    const sourceTag: string = card.isLive === true ? '直播续听' : '播放页续听';
    let tracks: AudioTrackItem[] = [];
    let matchedIdx: number = 0;
    if (playlistCards !== undefined && playlistCards.length > 0) {
      matchedIdx = -1;
      for (let i = 0; i < playlistCards.length; i++) {
        const t: AudioTrackItem = AudioPlayerManager.fromVideoCard(playlistCards[i], sourceTag);
        tracks.push(t);
        const matchedItem: boolean = card.isLive === true
          ? (playlistCards[i].isLive === true && playlistCards[i].roomId === card.roomId && card.roomId > 0)
          : (playlistCards[i].bvid === card.bvid &&
            (card.cid <= 0 || playlistCards[i].cid === card.cid || playlistCards[i].cid <= 0));
        if (matchedIdx < 0 && matchedItem) {
          matchedIdx = i;
        }
      }
      if (matchedIdx < 0) {
        tracks.unshift(AudioPlayerManager.fromVideoCard(card, sourceTag));
        matchedIdx = 0;
      } else {
        if (card.isLive !== true && card.cid > 0) {
          tracks[matchedIdx].cid = card.cid;
          tracks[matchedIdx].key = AudioPlayerManager.makeTrackKey(tracks[matchedIdx].bvid, card.cid, 0);
        }
        if (card.isLive !== true && playlistIdx >= 0 && playlistIdx < tracks.length && tracks[playlistIdx].bvid === card.bvid) {
          matchedIdx = playlistIdx;
        }
      }
    } else {
      tracks = [AudioPlayerManager.fromVideoCard(card, sourceTag)];
      matchedIdx = 0;
    }
    if (card.isLive === true && card.roomId > 0 &&
      options?.preloadedLiveUrls !== undefined && options.preloadedLiveUrls.length > 0) {
      this.liveUrlCache.set(Math.floor(card.roomId), options.preloadedLiveUrls.slice());
    }

    if (isBangumi) {
      for (let i = 0; i < tracks.length; i++) {
        tracks[i].isBangumi = true;
        if (seasonId > 0) {
          tracks[i].seasonId = seasonId;
        }
      }
      if (matchedIdx >= 0 && matchedIdx < tracks.length && epId > 0) {
        tracks[matchedIdx].epId = epId;
      }
    }
    if (canPrimeBundle && preloadedBundle !== undefined && preloadedBundle !== null &&
      matchedIdx >= 0 && matchedIdx < tracks.length) {
      this.streamCache.set(tracks[matchedIdx].key, { bundle: preloadedBundle, fetchedAt: Date.now() });
    }

    this.videoReturnMode = videoReturn;
    const safeStartMs: number = Math.max(0, Math.floor(startMs));
    if (!autoPlay) {
      this.suspendTracksInPausedStandby(tracks, matchedIdx, safeStartMs, durHintMs);
      if (expandMini) {
        AppStorage.setOrCreate(StorageKeys.AUDIO_MINI_EXPAND_REQ, Date.now());
      }
      return;
    }
    const playTask: Promise<void> = this.playQueue(tracks, matchedIdx, safeStartMs, true, true);
    if (expandMini) {
      AppStorage.setOrCreate(StorageKeys.AUDIO_MINI_EXPAND_REQ, Date.now());
    }
    await playTask;
  }

  /** 进入任意视频/直播/Story 播放页或新视频开始播放时清理或静音已有音频会话，避免双轨混音或过期视频播控条残留 */
  pauseForVideoPlayerEntry(): void {
    if (this.videoReturnMode) {
      this.stopAndDismiss();
      return;
    }
    if (this.isPlaying || this.loadInFlight ||
      (this.ctrl !== null && !this.ctrl.isDisposed() && this.ctrl.isActivelyPlayingOrResuming())) {
      this.pause();
    }
  }

  /** 点击视频/直播后台听播控条直返播放页：构建精确进度路由参数并关闭本次临时音频会话 */
  consumeVideoReturnToPlayer(): PlayerRouteParam | null {
    const wasPlayingNow: boolean = this.isPlaying || (this.isBuffering && this.loadInFlight);
    const param: PlayerRouteParam | null = this.buildVideoRouteParam();
    if (param === null) {
      return null;
    }
    param.forceVideoMode = true;
    param.forcePlayerPage = true;
    param.fromBgListen = true;
    param.bgListenWasPlaying = wasPlayingNow;
    this.stopAndDismiss();
    return param;
  }

  /** 一键切回视频播放页：暂停纯音频并携带精确进度与队列 */
  buildVideoRouteParam(): PlayerRouteParam | null {
    const cur: AudioTrackItem | null = this.getCurrentTrack();
    if (cur === null) {
      return null;
    }
    this.pause();
    if (cur.isLive === true && (cur.roomId ?? 0) > 0) {
      return {
        bvid: '',
        aid: cur.roomId ?? 0,
        cid: cur.roomId ?? 0,
        title: cur.title,
        cover: cur.cover,
        ownerName: cur.artist,
        ownerMid: cur.artistMid,
        ownerFace: cur.artistFace,
        duration: 0,
        isLive: true,
        roomId: cur.roomId ?? 0
      };
    }
    const cards: VideoCardItem[] = [];
    for (let i = 0; i < this.queue.length; i++) {
      const t: AudioTrackItem = this.queue[i];
      if (!t.isLive && t.bvid !== '') {
        cards.push({
          id: 'aq_' + t.key + '_' + i,
          bvid: t.bvid,
          aid: t.aid,
          cid: t.cid,
          title: t.title,
          cover: t.cover,
          ownerName: t.artist,
          ownerMid: t.artistMid,
          ownerFace: t.artistFace,
          viewCount: 0,
          danmakuCount: 0,
          likeCount: 0,
          duration: t.durationSec,
          pubdate: 0,
          tname: t.sourceTag ?? '',
          badgeText: '',
          isLive: false,
          roomId: 0,
          progressSec: 0,
          localFilePath: (t.localFilePath !== undefined && t.localFilePath !== '') ? t.localFilePath : undefined,
          preferOffline: (t.localFilePath !== undefined && t.localFilePath !== '') ? true : undefined
        });
      }
    }
    let idx: number = 0;
    for (let i = 0; i < cards.length; i++) {
      if (cards[i].bvid === cur.bvid && (cur.cid <= 0 || cards[i].cid === cur.cid)) {
        idx = i;
        break;
      }
    }
    const audioDurMs: number = this.durMs > 0 ? this.durMs : (cur.durationSec > 0 ? cur.durationSec * 1000 : 0);
    const audioHandoffStartMs: number | undefined = (this.posMs > 1000 && !isResumePositionCompleted(this.posMs, audioDurMs, false))
      ? this.posMs
      : undefined;
    const curLocalPath: string = cur.localFilePath !== undefined ? cur.localFilePath.trim() : '';
    return {
      bvid: cur.bvid,
      aid: cur.aid,
      cid: cur.cid,
      title: cur.title,
      cover: cur.cover,
      ownerName: cur.artist,
      ownerMid: cur.artistMid,
      ownerFace: cur.artistFace,
      duration: cur.durationSec,
      startMs: audioHandoffStartMs,
      startMsIsAutoResume: audioHandoffStartMs !== undefined ? true : undefined,
      localFilePath: curLocalPath !== '' ? curLocalPath : undefined,
      preferOffline: curLocalPath !== '' ? true : undefined,
      isBangumi: cur.isBangumi === true ? true : undefined,
      seasonId: (cur.seasonId !== undefined && cur.seasonId > 0) ? cur.seasonId : undefined,
      epId: (cur.epId !== undefined && cur.epId > 0) ? cur.epId : undefined,
      playlist: cards.length > 1 ? cards : undefined,
      playlistIndex: cards.length > 1 ? idx : undefined,
      playlistTitle: cards.length > 1
        ? ((cur.sourceTag !== undefined && cur.sourceTag.trim() !== '') ? cur.sourceTag.trim() : '听单续看')
        : undefined,
      playlistKind: cards.length > 1
        ? (cur.sourceTag === '稍后再看' ? 'watch_later' : 'custom')
        : undefined,
      forceVideoMode: true,
      forcePlayerPage: (curLocalPath !== '' || cur.isBangumi === true) ? true : undefined
    };
  }

  enqueueNext(track: AudioTrackItem): void {
    if (this.queue.length === 0) {
      void this.playQueue([track], 0, 0, true);
      return;
    }
    // 若已在队列中先移除旧位置再插至下一首
    for (let i = 0; i < this.queue.length; i++) {
      if (this.queue[i].key === track.key) {
        if (i === this.currentIdx) {
          Toast.info('当前正在播放这首音频');
          return;
        }
        this.queue.splice(i, 1);
        if (i < this.currentIdx) {
          this.currentIdx -= 1;
        }
        break;
      }
    }
    const insertIdx: number = Math.max(0, Math.min(this.queue.length, this.currentIdx + 1));
    this.queue.splice(insertIdx, 0, track);
    this.syncAppStorage(true);
    this.persistSnapshot();
    Toast.ok('已设为下一首播放');
  }

  appendToQueue(track: AudioTrackItem): void {
    if (this.queue.length === 0) {
      void this.playQueue([track], 0, 0, true);
      return;
    }
    for (let i = 0; i < this.queue.length; i++) {
      if (this.queue[i].key === track.key) {
        Toast.info('已在当前听单队列中');
        return;
      }
    }
    this.queue.push(track);
    this.syncAppStorage(true);
    this.persistSnapshot();
    Toast.ok('已加入听单队列');
  }

  removeQueueAt(index: number): void {
    if (index < 0 || index >= this.queue.length) {
      return;
    }
    const removingCurrent: boolean = index === this.currentIdx;
    this.queue.splice(index, 1);
    if (this.queue.length === 0) {
      this.stopAndDismiss();
      return;
    }
    if (removingCurrent) {
      const nextIdx: number = Math.min(index, this.queue.length - 1);
      void this.loadTrackAt(nextIdx, 0, this.isPlaying, false);
    } else {
      if (index < this.currentIdx) {
        this.currentIdx -= 1;
      }
      this.syncAppStorage(true);
      this.persistSnapshot();
    }
  }

  clearQueue(): void {
    this.stopAndDismiss();
  }

  async jumpToIndex(index: number): Promise<void> {
    if (index < 0 || index >= this.queue.length) {
      return;
    }
    await this.loadTrackAt(index, 0, true, false);
  }

  async playNext(fromAutoComplete: boolean = false): Promise<void> {
    if (
      shouldFetchMoreUpSourceOnAdvance(
        this.loopMode,
        this.queue.length,
        this.currentIdx,
        fromAutoComplete,
        this.upSourceContinuation
      )
    ) {
      AvPlayerController.extendBackgroundSwitchGrace(10000);
      await this.advanceAfterUpSourceFetch(fromAutoComplete);
      return;
    }
    const nextIdx: number = this.computeNextIndex(fromAutoComplete);
    if (nextIdx < 0) {
      Toast.playerInfo('已到听单末尾');
      return;
    }
    AvPlayerController.extendBackgroundSwitchGrace(8000);
    await this.loadTrackAt(nextIdx, 0, true, false);
  }

  async playPrevious(): Promise<void> {
    const cur: AudioTrackItem | null = this.getCurrentTrack();
    if (cur !== null && !cur.isLive && this.posMs > 5000 && this.queue.length <= 1) {
      this.seekTo(0);
      return;
    }
    const prevIdx: number = this.computePrevIndex();
    if (prevIdx < 0) {
      if (cur !== null && !cur.isLive && this.posMs > 3000) {
        this.seekTo(0);
      } else {
        Toast.playerInfo('已到听单开头');
      }
      return;
    }
    AvPlayerController.extendBackgroundSwitchGrace(8000);
    await this.loadTrackAt(prevIdx, 0, true, false);
  }

  /** 应用切回前台时立即补刷最新播放进度并对齐权威播放按钮态，消除后台期间静默同步导致的进度与图标滞后 */
  syncForegroundState(): void {
    if (this.queue.length === 0 || this.currentIdx < 0) {
      return;
    }
    this.lastUiPosSyncTs = Date.now();
    AppStorage.setOrCreate('audioPosMs', this.posMs);
    if (this.ctrl !== null && !this.ctrl.isDisposed()) {
      const effectivePlaying: boolean = this.ctrl.isEffectiveUiPlaying();
      if (this.isPlaying !== effectivePlaying) {
        this.isPlaying = effectivePlaying;
        AppStorage.setOrCreate('audioPlaying', effectivePlaying);
      }
      if (!effectivePlaying && this.isBuffering) {
        this.isBuffering = false;
        AppStorage.setOrCreate('audioBuffering', false);
      }
      this.ctrl.reconcileUiStateNow();
    }
  }

  async retryCurrentTrack(): Promise<void> {
    if (this.queue.length === 0 || this.currentIdx < 0 || this.currentIdx >= this.queue.length) {
      return;
    }
    const cur: AudioTrackItem | null = this.getCurrentTrack();
    if (cur !== null) {
      this.streamCache.delete(cur.key);
    }
    await this.loadTrackAt(this.currentIdx, this.posMs, true, true);
  }

  togglePlayPause(): void {
    if (this.queue.length === 0 || this.currentIdx < 0) {
      return;
    }
    const hasLiveCtrl: boolean = this.ctrl !== null && !this.ctrl.isDisposed();
    const st: string = hasLiveCtrl && this.ctrl !== null ? this.ctrl.getState() : 'idle';
    const baseAction: AudioToggleAction = decideAudioUiToggleIntent(this.isPlaying, st, hasLiveCtrl);
    const nowTs: number = Date.now();
    const loadAgeMs: number = this.loadStartedTs > 0 ? Math.max(0, nowTs - this.loadStartedTs) : 0;
    const streamExpired: boolean = hasLiveCtrl && this.ctrl !== null && this.ctrl.isActiveMediaSourceLikelyExpired(nowTs);
    const action: AudioSmartToggleAction = decideAudioToggleWithLoadState({
      uiPlaying: baseAction === 'pause',
      loadInFlight: this.loadInFlight,
      loadAgeMs: loadAgeMs,
      nativeState: st,
      hasLiveController: hasLiveCtrl && baseAction !== 'reload_track',
      streamLikelyExpired: streamExpired
    });
    if (action === 'pause') {
      this.pause();
      return;
    }
    if (action === 'noop_loading') {
      return;
    }
    if (action === 'reload_track') {
      if (InAppPipManager.isActive()) {
        InAppPipManager.close();
      }
      const cur: AudioTrackItem | null = this.getCurrentTrack();
      if (cur !== null && (hasLiveCtrl || streamExpired)) {
        this.streamCache.delete(cur.key);
      }
      const resumePos: number = st === 'completed' ? 0 : this.posMs;
      void this.loadTrackAt(this.currentIdx, resumePos, true, hasLiveCtrl || streamExpired);
      return;
    }
    if (InAppPipManager.isActive()) {
      InAppPipManager.close();
    }
    if (this.ctrl !== null && !this.ctrl.isDisposed()) {
      this.ctrl.setBackgroundPlayPolicy(playerResolveAudioManagerBgPlayPolicy(this.videoReturnMode));
      if (action === 'replay_from_start') {
        this.posMs = 0;
        this.lastUiPosSyncTs = nowTs;
        AppStorage.setOrCreate('audioPosMs', 0);
        this.ctrl.seekTo(0);
      }
      const started: boolean = this.ctrl.play();
      if (started && st !== 'initialized') {
        this.isPlaying = true;
        this.errorMsg = '';
        AppStorage.setOrCreate('audioPlaying', true);
        AppStorage.setOrCreate('audioError', '');
      }
    }
  }

  pause(): void {
    if (this.loadInFlight) {
      this.loadSeq += 1;
    }
    this.loadInFlight = false;
    if (this.ctrl !== null && !this.ctrl.isDisposed()) {
      this.ctrl.pause();
    }
    this.isPlaying = false;
    this.isBuffering = false;
    AppStorage.setOrCreate('audioPlaying', false);
    AppStorage.setOrCreate('audioBuffering', false);
    this.persistSnapshot(false);
  }

  seekTo(ms: number): void {
    const cur: AudioTrackItem | null = this.getCurrentTrack();
    if (cur === null || cur.isLive === true) {
      return;
    }
    const clamped: number = Math.max(0, this.durMs > 0 ? Math.min(this.durMs, Math.floor(ms)) : Math.floor(ms));
    this.posMs = clamped;
    this.lastUiPosSyncTs = Date.now();
    AppStorage.setOrCreate('audioPosMs', clamped);
    if (this.ctrl !== null && !this.ctrl.isDisposed()) {
      this.ctrl.seekTo(clamped);
    }
    this.persistSnapshot(false);
  }

  setSpeed(nextSpeed: number): void {
    const clean: number = Math.max(0.5, Math.min(2.0, nextSpeed));
    this.speed = clean;
    AppStorage.setOrCreate('audioSpeed', clean);
    if (this.ctrl !== null && !this.ctrl.isDisposed()) {
      this.ctrl.setSpeed(clean);
    }
    this.persistSnapshot(true);
  }

  prewarmSpeedAudio(): void {
    if (this.ctrl !== null && !this.ctrl.isDisposed()) {
      this.ctrl.prewarmPitchAudio();
    }
  }

  cycleLoopMode(): AudioLoopMode {
    const next: AudioLoopMode = cycleAudioLoopMode(this.loopMode);
    this.setLoopMode(next);
    return next;
  }

  setLoopMode(mode: string): void {
    const safe: AudioLoopMode = normalizeAudioLoopMode(mode);
    this.loopMode = safe;
    this.prewarmedKey = '';
    AppStorage.setOrCreate(StorageKeys.AUDIO_LOOP_MODE, safe);
    PrefsStore.saveAudioLoopMode(safe, true);
    if (this.ctrl !== null && !this.ctrl.isDisposed()) {
      this.ctrl.setLooping(shouldEnableNativeSingleLoop(safe));
    }
    this.persistSnapshot(true);
  }

  /** 动态切换纯音频音质（Hi-Res / 杜比 / 192K / 132K / 64K / 自动）并保留断点平滑生效 */
  async setAudioQualityPref(qn: number): Promise<void> {
    const cfg = PrefsStore.settings();
    cfg.audioQualityPref = qn;
    PrefsStore.saveSettings(cfg);
    const cur: AudioTrackItem | null = this.getCurrentTrack();
    if (cur === null || cur.isLive === true || (cur.localFilePath ?? '') !== '') {
      return;
    }
    await this.loadTrackAt(this.currentIdx, this.posMs, this.isPlaying || true, true);
  }

  setSleepTimer(minutes: number): void {
    SleepTimerManager.shared().setTimer(minutes, false, true, true);
  }

  /** 供全站睡眠定时到期调用：若音频正在播放则安全暂停并更新 UI 状态 */
  pauseForSleepTimer(): void {
    if (this.isPlaying || (this.ctrl !== null && !this.ctrl.isDisposed() && this.ctrl.getState() === 'playing')) {
      this.pause();
      Toast.playerInfo('定时关闭时间到，已暂停音频');
    }
  }

  stopAndDismiss(): void {
    if (!this.initialized) {
      this.loopMode = PrefsStore.loadAudioLoopMode();
      this.initialized = true;
    }
    this.loadSeq += 1;
    this.loadInFlight = false;
    this.clearUpSourceContinuation();
    if (this.ctrl !== null && !this.ctrl.isDisposed()) {
      const dead: AvPlayerController = this.ctrl;
      this.ctrl = null;
      dead.silenceAndPauseNow(true);
      void dead.release();
    }
    this.queue = [];
    this.currentIdx = -1;
    this.videoReturnMode = false;
    this.isPlaying = false;
    this.isBuffering = false;
    this.posMs = 0;
    this.durMs = 0;
    this.errorMsg = '';
    this.lyrics = [];
    this.chapters = [];
    this.currentParts = [];
    this.currentSeasonEps = [];
    this.currentSeasonTitle = '';
    this.availableAudioTracks = [];
    AppStorage.setOrCreate('audioPlayerSheetOpen', false);
    this.syncAppStorage(true);
    this.bumpMetaRev();
    this.persistSnapshot(false);
  }

  /** 将当前多 P 稿件或合集一键展开为专辑曲目并替换/插入当前播放队列 */
  async expandCurrentAlbumToQueue(): Promise<number> {
    const cur: AudioTrackItem | null = this.getCurrentTrack();
    if (cur === null || cur.isLive === true || cur.bvid === '') {
      return 0;
    }
    const tracks: AudioTrackItem[] = [];
    let matchedIdx: number = 0;
    if (this.currentParts.length > 1) {
      for (let i = 0; i < this.currentParts.length; i++) {
        const p: VideoPagePart = this.currentParts[i];
        const label: string = p.part !== '' ? p.part : ('P' + String(p.page));
        tracks.push({
          key: AudioPlayerManager.makeTrackKey(cur.bvid, p.cid, 0),
          bvid: cur.bvid,
          aid: cur.aid,
          cid: p.cid,
          title: label,
          artist: cur.artist,
          artistMid: cur.artistMid,
          artistFace: cur.artistFace,
          cover: cur.cover,
          durationSec: p.duration > 0 ? p.duration : 0,
          partLabel: 'P' + String(p.page),
          sourceTag: cur.title
        });
        if (p.cid === cur.cid) {
          matchedIdx = i;
        }
      }
    } else if (this.currentSeasonEps.length > 1) {
      for (let i = 0; i < this.currentSeasonEps.length; i++) {
        const ep: VideoSeasonEpisode = this.currentSeasonEps[i];
        tracks.push({
          key: AudioPlayerManager.makeTrackKey(ep.bvid, ep.cid, 0),
          bvid: ep.bvid,
          aid: ep.aid,
          cid: ep.cid,
          title: ep.title,
          artist: cur.artist,
          artistMid: cur.artistMid,
          artistFace: cur.artistFace,
          cover: ep.cover !== '' ? ep.cover : cur.cover,
          durationSec: ep.duration > 0 ? ep.duration : 0,
          sourceTag: this.currentSeasonTitle !== '' ? this.currentSeasonTitle : '合集'
        });
        if (ep.bvid === cur.bvid) {
          matchedIdx = i;
        }
      }
    }
    if (tracks.length <= 1) {
      return 0;
    }
    this.clearUpSourceContinuation();
    this.queue = tracks;
    this.currentIdx = matchedIdx;
    this.syncAppStorage(true);
    this.persistSnapshot();
    return tracks.length;
  }

  /** 在当前视频的分 P 列表内直接切换分 P 音频 */
  async switchToPart(part: VideoPagePart): Promise<void> {
    const cur: AudioTrackItem | null = this.getCurrentTrack();
    if (cur === null || cur.bvid === '' || part.cid <= 0) {
      return;
    }
    const nextTrack: AudioTrackItem = {
      key: AudioPlayerManager.makeTrackKey(cur.bvid, part.cid, 0),
      bvid: cur.bvid,
      aid: cur.aid,
      cid: part.cid,
      title: part.part !== '' ? part.part : cur.title,
      artist: cur.artist,
      artistMid: cur.artistMid,
      artistFace: cur.artistFace,
      cover: cur.cover,
      durationSec: part.duration > 0 ? part.duration : cur.durationSec,
      partLabel: 'P' + String(part.page),
      sourceTag: cur.sourceTag
    };
    this.queue[this.currentIdx] = nextTrack;
    await this.loadTrackAt(this.currentIdx, 0, true, false);
  }

  private async loadTrackAt(
    index: number,
    startMs: number,
    autoPlay: boolean,
    forceRefreshUrl: boolean
  ): Promise<void> {
    if (index < 0 || index >= this.queue.length) {
      return;
    }
    const seq: number = ++this.loadSeq;
    this.loadInFlight = true;
    this.loadStartedTs = Date.now();
    const prevTrack: AudioTrackItem | null = this.getCurrentTrack();
    this.currentIdx = index;
    const track: AudioTrackItem = this.queue[index];
    const sameTrack: boolean = prevTrack !== null && prevTrack.key === track.key;
    this.durMs = track.durationSec > 0 ? track.durationSec * 1000 : (sameTrack ? this.durMs : 0);
    this.posMs = resolveAudioColdStartResumePosMs(startMs, this.durMs, track.isLive === true);
    this.isBuffering = true;
    this.errorMsg = '';
    this.prewarmedKey = '';
    this.lastHeartbeatSec = -1;
    this.lyrics = [];
    this.chapters = [];
    this.currentParts = [];
    this.currentSeasonEps = [];
    this.currentSeasonTitle = '';
    this.availableAudioTracks = [];
    this.qualityLabel = track.isLive === true
      ? (this.videoReturnMode ? '听直播' : '电台')
      : ((track.localFilePath ?? '') !== '' ? '离线' : '音频');
    this.syncAppStorage(true);
    this.bumpMetaRev();
    PrefsStore.recordRecentAudioTrack(track);
    this.persistSnapshot(false);
    this.maybePrefetchUpSourceNextPage();

    try {
      const ctrl: AvPlayerController = this.ensureController();
      ctrl.abortCurrentLoad();
      ctrl.setBackgroundPlayPolicy(playerResolveAudioManagerBgPlayPolicy(this.videoReturnMode));
      ctrl.setMetadata(track.title, track.artist, track.cover, this.durMs);
      ctrl.setSpeed(this.speed);
      ctrl.setLooping(shouldEnableNativeSingleLoop(this.loopMode));

      let fetchKind: AudioTrackFetchKind = resolveAudioTrackFetchKind(track);

      // 1. 本地离线缓存音频直播（冷启动若离线文件已被清理或不可读且存在在线身份，自动无缝回退在线音频流）
      if (fetchKind === 'local') {
        const localPath: string = (track.localFilePath ?? '').trim();
        const cleanLocalPath: string = normalizeLocalFilePath(localPath);
        let localReadable: boolean = false;
        if (cleanLocalPath !== '') {
          try {
            if (fileIo.accessSync(cleanLocalPath)) {
              const st: fileIo.Stat = fileIo.statSync(cleanLocalPath);
              localReadable = st.size > 0;
            }
          } catch (_fe) {
            localReadable = false;
          }
        }
        if (localReadable) {
          const fileUrl: string = localPath.startsWith('file://') ? localPath : ('file://' + localPath);
          this.activeAudioQn = 0;
          this.qualityLabel = '离线';
          AppStorage.setOrCreate('audioQualityLabel', '离线');
          await ctrl.loadDirectUrl(fileUrl, this.posMs, autoPlay, false, true, true);
          return;
        }
        DiagLog.record('AUDIO', 'local file missing on resume -> fallback online bvid=' + track.bvid);
        track.localFilePath = undefined;
        fetchKind = resolveAudioTrackFetchKind(track);
        if (fetchKind === 'invalid') {
          this.isBuffering = false;
          this.errorMsg = '本地缓存文件不存在或已被移除';
          AppStorage.setOrCreate('audioBuffering', false);
          AppStorage.setOrCreate('audioError', this.errorMsg);
          return;
        }
        this.qualityLabel = fetchKind === 'live' ? '电台' : '音频';
        AppStorage.setOrCreate('audioQualityLabel', this.qualityLabel);
        this.persistSnapshot(true);
      }

      // 2. B 站电台 / 后台听直播纯音频流
      if (fetchKind === 'live') {
        const roomId: number = track.roomId ?? 0;
        const liveInfo: LivePlayInfo = await BiliVideoApi.fetchLivePlayInfo(roomId, 80);
        if (seq !== this.loadSeq) {
          return;
        }
        const urls: string[] = [];
        for (let i = 0; i < liveInfo.candidates.length; i++) {
          urls.push(liveInfo.candidates[i].url);
        }
        if (urls.length === 0) {
          const fallbackUrls: string[] | undefined = this.liveUrlCache.get(Math.floor(roomId));
          if (fallbackUrls !== undefined && fallbackUrls.length > 0) {
            for (let i = 0; i < fallbackUrls.length; i++) {
              urls.push(fallbackUrls[i]);
            }
          }
        }
        if (urls.length === 0) {
          this.isBuffering = false;
          this.errorMsg = liveInfo.errorMsg !== '' ? liveInfo.errorMsg : (this.videoReturnMode ? '直播暂未开播' : '电台暂未开播');
          AppStorage.setOrCreate('audioBuffering', false);
          AppStorage.setOrCreate('audioError', this.errorMsg);
          Toast.err(this.errorMsg);
          return;
        }
        this.qualityLabel = this.videoReturnMode ? '听直播' : '电台';
        AppStorage.setOrCreate('audioQualityLabel', this.qualityLabel);
        await ctrl.loadLiveStream(urls, autoPlay, true, true);
        return;
      }

      // 3. 普通稿件与番剧 PGC 纯音频流（优先命中移交预载缓存；冷启动缓存为空时完整兼容番剧 epId/seasonId、WBI 冷刷新重试与 MP4 兜底）
      let bundle: PlayStreamBundle | null = null;
      if (!forceRefreshUrl) {
        const cached: CachedAudioBundle | undefined = this.streamCache.get(track.key);
        if (cached !== undefined && (Date.now() - cached.fetchedAt) < STREAM_CACHE_TTL_MS) {
          bundle = cached.bundle;
        }
      }
      let detailCache: VideoDetailModel | null = null;
      if (bundle === null && fetchKind === 'bangumi') {
        let epId: number = track.epId ?? 0;
        const seasonId: number = track.seasonId ?? 0;
        if ((epId <= 0 || track.cid <= 0) && (seasonId > 0 || epId > 0)) {
          const bgDetail: VideoDetailModel | null = await BiliVideoApi.fetchBangumiDetail(seasonId, epId);
          if (seq !== this.loadSeq) {
            return;
          }
          if (bgDetail !== null) {
            detailCache = bgDetail;
            if (epId <= 0 && (bgDetail.epId ?? 0) > 0) {
              epId = bgDetail.epId ?? 0;
              track.epId = epId;
            }
            if (track.cid <= 0 && bgDetail.cid > 0) {
              track.cid = bgDetail.cid;
            }
            if (track.bvid === '' && bgDetail.bvid !== '') {
              track.bvid = bgDetail.bvid;
            }
            if (track.aid <= 0 && bgDetail.aid > 0) {
              track.aid = bgDetail.aid;
            }
            if (track.durationSec <= 0 && bgDetail.duration > 0) {
              track.durationSec = bgDetail.duration;
              this.durMs = bgDetail.duration * 1000;
              AppStorage.setOrCreate('audioDurMs', this.durMs);
            }
            ctrl.setMetadata(track.title, track.artist, track.cover, this.durMs);
          }
        }
        if (epId > 0 || track.cid > 0) {
          bundle = await BiliVideoApi.fetchBangumiPlayUrl(epId, track.cid, 80);
          if (seq !== this.loadSeq) {
            return;
          }
        }
      } else if (bundle === null && fetchKind === 'ugc') {
        if ((track.cid <= 0 || track.aid <= 0) && track.bvid !== '') {
          detailCache = await BiliVideoApi.fetchDetail(track.bvid);
          if (seq !== this.loadSeq) {
            return;
          }
          if (detailCache !== null) {
            if (track.cid <= 0 && detailCache.cid > 0) {
              track.cid = detailCache.cid;
            }
            if (track.aid <= 0 && detailCache.aid > 0) {
              track.aid = detailCache.aid;
            }
            if (track.durationSec <= 0 && detailCache.duration > 0) {
              track.durationSec = detailCache.duration;
              this.durMs = detailCache.duration * 1000;
              AppStorage.setOrCreate('audioDurMs', this.durMs);
            }
            if (track.cover === '' && detailCache.cover !== '') {
              track.cover = detailCache.cover;
              AppStorage.setOrCreate('audioCover', track.cover);
            }
            if (track.artist === '' && detailCache.ownerName !== '') {
              track.artist = detailCache.ownerName;
              AppStorage.setOrCreate('audioArtist', track.artist);
            }
            if (detailCache.isBangumi === true && (detailCache.epId ?? 0) > 0) {
              track.isBangumi = true;
              track.epId = detailCache.epId;
              if ((detailCache.seasonId ?? 0) > 0) {
                track.seasonId = detailCache.seasonId;
              }
            }
            ctrl.setMetadata(track.title, track.artist, track.cover, this.durMs);
          }
        }
        if (track.isBangumi === true && (track.epId ?? 0) > 0) {
          bundle = await BiliVideoApi.fetchBangumiPlayUrl(track.epId ?? 0, track.cid, 80);
          if (seq !== this.loadSeq) {
            return;
          }
        } else if (track.bvid !== '' && track.cid > 0) {
          const resolvedCid: number = PlayPreloadCache.resolveKnownCid(track.bvid, track.cid);
          if (resolvedCid > 0 && resolvedCid !== track.cid) {
            track.cid = resolvedCid;
          }
          bundle = await BiliVideoApi.fetchPlayUrl(track.bvid, track.cid, 80);
          if (seq !== this.loadSeq) {
            return;
          }
          if (bundle === null || (bundle.dashAudios.length === 0 && bundle.durlFallbackUrl === '')) {
            // 冷启动首帧偶发 WBI / buvid 未就绪或 cid 过期：先查权威详情与番剧重定向，再强制刷新 WBI 重试一次，最终回退 HTML5 MP4
            const authDetail: VideoDetailModel | null = detailCache !== null
              ? detailCache
              : await BiliVideoApi.fetchDetail(track.bvid);
            if (seq !== this.loadSeq) {
              return;
            }
            if (authDetail !== null) {
              detailCache = authDetail;
            }
            if (authDetail !== null && authDetail.isBangumi === true && (authDetail.epId ?? 0) > 0) {
              track.isBangumi = true;
              track.epId = authDetail.epId;
              if ((authDetail.seasonId ?? 0) > 0) {
                track.seasonId = authDetail.seasonId;
              }
              bundle = await BiliVideoApi.fetchBangumiPlayUrl(authDetail.epId ?? 0, track.cid, 80);
              if (seq !== this.loadSeq) {
                return;
              }
            } else {
              const authCidRes: VideoCidResolution = resolveAuthoritativeVideoCid(authDetail, track.cid);
              if (shouldRetryStreamWithAuthoritativeCid(track.cid, authCidRes)) {
                const oldCid: number = track.cid;
                if (oldCid > 0) {
                  PlayPreloadCache.recordStaleCidRedirect(track.bvid, oldCid, authCidRes.cid);
                }
                track.cid = authCidRes.cid;
              }
              await BiliHttp.ensureBuvid();
              await BiliHttp.getWbiMixinKey(true);
              if (seq !== this.loadSeq) {
                return;
              }
              bundle = await BiliVideoApi.fetchPlayUrl(track.bvid, track.cid, 80);
              if (seq !== this.loadSeq) {
                return;
              }
              if (bundle === null || (bundle.dashAudios.length === 0 && bundle.durlFallbackUrl === '')) {
                const mp4Url: string = await BiliVideoApi.fetchDirectMp4Url(track.bvid, track.cid, 64);
                if (seq !== this.loadSeq) {
                  return;
                }
                if (mp4Url !== '') {
                  bundle = {
                    quality: 64,
                    acceptQuality: [64],
                    acceptDescription: ['720P'],
                    durationMs: this.durMs,
                    dashVideos: [],
                    dashAudios: [],
                    durlFallbackUrl: mp4Url
                  };
                }
              }
            }
          }
        }
      } else if (bundle === null) {
        this.isBuffering = false;
        this.errorMsg = '无法解析音频信息';
        AppStorage.setOrCreate('audioBuffering', false);
        AppStorage.setOrCreate('audioError', this.errorMsg);
        return;
      }

      if (bundle !== null && (bundle.dashAudios.length > 0 || bundle.durlFallbackUrl !== '')) {
        this.streamCache.set(track.key, { bundle: bundle, fetchedAt: Date.now() });
      }
      if (bundle === null || (bundle.dashAudios.length === 0 && bundle.durlFallbackUrl === '')) {
        this.isBuffering = false;
        this.errorMsg = '未获取到可用音频流';
        AppStorage.setOrCreate('audioBuffering', false);
        AppStorage.setOrCreate('audioError', this.errorMsg);
        DiagLog.record('AUDIO', 'loadTrackAt empty stream bvid=' + track.bvid + ' cid=' + String(track.cid) +
          ' epId=' + String(track.epId ?? 0));
        return;
      }

      if (bundle.durationMs > 0) {
        this.durMs = Math.floor(bundle.durationMs);
        AppStorage.setOrCreate('audioDurMs', this.durMs);
        ctrl.setMetadata(track.title, track.artist, track.cover, this.durMs);
        const checkedPosMs: number = resolveAudioColdStartResumePosMs(this.posMs, this.durMs, false);
        if (checkedPosMs !== this.posMs) {
          this.posMs = checkedPosMs;
          AppStorage.setOrCreate('audioPosMs', checkedPosMs);
        }
      }

      // 整理可用音频档位供播放器面板切换展示
      const uniqueAudios: VideoStreamTrack[] = [];
      const seenIds: Set<number> = new Set<number>();
      for (let i = 0; i < bundle.dashAudios.length; i++) {
        const at: VideoStreamTrack = bundle.dashAudios[i];
        if (!seenIds.has(at.id)) {
          seenIds.add(at.id);
          uniqueAudios.push(at);
        }
      }
      this.availableAudioTracks = uniqueAudios;
      this.bumpMetaRev();

      const prefAudioQn: number = PrefsStore.settings().audioQualityPref;
      const picked: VideoStreamTrack | null = await ctrl.playBundle(
        bundle,
        80,
        bundle.durlFallbackUrl,
        this.posMs,
        autoPlay,
        true,
        false,
        false,
        async (): Promise<string> => {
          if (track.isBangumi === true && (track.epId ?? 0) > 0) {
            const castUrls: string[] = await BiliVideoApi.fetchCastPlayUrls(track.bvid, track.cid, 64, track.epId ?? 0);
            return castUrls.length > 0 ? castUrls[0] : '';
          }
          if (track.bvid === '' || track.cid <= 0) {
            return '';
          }
          return await BiliVideoApi.fetchDirectMp4Url(track.bvid, track.cid, 64);
        },
        false,
        false,
        prefAudioQn,
        true
      );
      if (seq !== this.loadSeq) {
        return;
      }
      if (picked !== null) {
        this.activeAudioQn = picked.id;
        this.qualityLabel = audioQualityShortLabel(picked.id);
        AppStorage.setOrCreate('audioQualityLabel', this.qualityLabel);
      } else {
        this.activeAudioQn = 0;
        this.qualityLabel = '音频';
        AppStorage.setOrCreate('audioQualityLabel', '音频');
      }

      // 异步拉取字幕（实时歌词）、章节与分 P / 合集元数据，绝不阻塞音频首播
      void this.loadAuxiliaryMetadata(seq, track, detailCache);
    } catch (err) {
      if (seq === this.loadSeq) {
        this.isPlaying = false;
        this.isBuffering = false;
        this.errorMsg = '音频加载失败，请重试';
        AppStorage.setOrCreate('audioPlaying', false);
        AppStorage.setOrCreate('audioBuffering', false);
        AppStorage.setOrCreate('audioError', this.errorMsg);
        DiagLog.record('AUDIO', 'loadTrackAt exception=' + String(err));
      }
    } finally {
      if (seq === this.loadSeq) {
        this.loadInFlight = false;
      }
    }
  }

  private async loadAuxiliaryMetadata(
    seq: number,
    track: AudioTrackItem,
    existingDetail: VideoDetailModel | null
  ): Promise<void> {
    if (track.bvid === '' && existingDetail === null) {
      return;
    }
    try {
      const detail: VideoDetailModel | null = existingDetail !== null
        ? existingDetail
        : await BiliVideoApi.fetchDetail(track.bvid);
      if (seq !== this.loadSeq) {
        return;
      }
      if (detail !== null) {
        this.currentParts = detail.pages ?? [];
        this.currentSeasonEps = detail.seasonEpisodes ?? [];
        this.currentSeasonTitle = detail.seasonTitle ?? '';
      }
      const v2: PlayerV2Meta = await BiliVideoApi.fetchPlayerV2Meta(track.bvid, track.cid);
      if (seq !== this.loadSeq) {
        return;
      }
      if (v2.viewPoints.length > 0) {
        this.chapters = v2.viewPoints;
      } else if (detail !== null && detail.desc !== '') {
        this.chapters = BiliVideoApi.parseDescChapters(detail.desc, detail.duration);
      }
      this.bumpMetaRev();

      if (v2.subtitles.length > 0) {
        const zhIdx: number = BiliVideoApi.pickChineseSubtitleIndex(v2.subtitles);
        const bestSub = zhIdx >= 0 ? v2.subtitles[zhIdx] : v2.subtitles[0];
        const cues: SubtitleCue[] = await BiliVideoApi.fetchSubtitleCuesByUrl(bestSub.url);
        if (seq !== this.loadSeq) {
          return;
        }
        this.lyrics = cues;
        this.bumpMetaRev();
      }
    } catch (_e) {
    }
  }
}
