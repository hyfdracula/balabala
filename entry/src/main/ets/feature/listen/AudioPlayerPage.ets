import { CommonModifier } from '@kit.ArkUI';
import { resolvePagePad } from '../../common/Adaptive';
import { Format } from '../../common/Format';
import { GlassToastHost } from '../../common/GlassToastHost';
import { Haptics } from '../../common/Haptics';
import { GLASS_STRENGTH_DEFAULT, GLASS_TOP_BAR_ON_DEFAULT, Mat, resolveRegionGlassActive } from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { SleepTimerSheetView } from '../../common/SleepTimerSheet';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  AudioTrackItem,
  LocalAudioPlaylist,
  PlayerRouteParam,
  SubtitleCue,
  UpSpaceRouteParam,
  VideoPagePart,
  VideoSeasonEpisode,
  VideoStreamTrack,
  VideoViewPoint
} from '../../common/Types';
import { BiliVideoApi, qualityLabelOf, VideoActionResult, VideoRelationState } from '../../core/api/BiliVideoApi';
import { BiliHttp } from '../../core/net/BiliHttp';
import {
  AUDIO_LOOP_LONG_PRESS_MS,
  AUDIO_LOOP_MODE_OPTIONS,
  AudioLoopMode,
  AudioLoopModeOption,
  audioLoopModeA11yText,
  audioLoopModeLabel,
  audioLoopModeShortLabel,
  audioLoopModeToast,
  isAudioLoopModeHighlighted,
  normalizeAudioLoopMode,
  shouldSuppressAudioLoopTapAfterLongPress
} from '../../core/player/AudioLoopModeRules';
import { AudioPlayerManager, audioQualityShortLabel } from '../../core/player/AudioPlayerManager';
import { AvPlayerController } from '../../core/player/AvPlayerController';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { DynamicStatStore } from '../dynamic/DynamicStatStore';
import { SeekHapticTracker } from '../player/PlayerGestureEngine';
import {
  buildEpisodeLocateSig,
  EPISODE_SMOOTH_SCROLL_MAX_DISTANCE,
  resolveActivePartIndex,
  resolveAudioChaptersListTargetIndex,
  resolveAudioChaptersListTotalItems,
  resolveEpisodeDisplayIndex,
  resolveEpisodeInitialIndex,
  shouldRelocateEpisodeOnExtentChange,
  shouldRetryEpisodeLocateAfterSettle,
  shouldScrollToEpisodeLocate,
  shouldUseSmoothEpisodeScroll
} from '../player/PlayerEpisodeLocateHelpers';
import { playerChapterIndexAtMs } from '../player/PlayerPureHelpers';
import { playerClampSliderValueMs, shouldAcceptSimpleSliderEnd } from '../player/PlayerSliderClockRules';
import {
  AUDIO_MINI_EXPAND_ANIM_DEFAULT,
  computeAudioPlayerSwipeCollapseProgress,
  shouldCommitAudioPlayerSwipeCollapse
} from './AudioMiniBarRules';
import { LISTEN_UP_SOURCE_SORT_PUBDATE } from './ListenUpSourceRules';

const PHONE_VIEW_TABS: SegmentOption[] = [
  { id: 'disc', label: '唱片' },
  { id: 'lyrics', label: '歌词' },
  { id: 'chapters', label: '章节' }
];

const SPLIT_PANEL_TABS: SegmentOption[] = [
  { id: 'queue', label: '播放队列' },
  { id: 'lyrics', label: '歌词字幕' },
  { id: 'chapters', label: '章节分P' }
];

const AUDIO_SPEED_OPTS: number[] = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

interface QualityChoiceItem {
  qn: number;
  label: string;
  desc: string;
}

/**
 * 沉浸式全屏音频播放器（BiliMusic 风格全功能音频台）：
 * - 手机竖屏支持「唱片 / 歌词字幕 / 章节分P」无缝切换，平板与折叠屏展开态自动启用左右双栏分屏；
 * - 支持实时音质切换（Hi-Res / 杜比 / 192K / 132K / 64K）、倍速、列表循环/顺序播放/播完暂停/单曲循环/随机播放、定时关闭、
 *   本地自建歌单收藏、多 P/合集一键展开队列以及一键无缝跳转至视频播放页断点续看。
 */
@Component
export struct AudioPlayerPage {
  onClose: () => void = () => {};
  onOpenVideo: (param: PlayerRouteParam) => void = () => {};
  onOpenUpSpace: (param: UpSpaceRouteParam) => void = () => {};

  @StorageLink('audioActive') audioActive: boolean = false;
  @StorageLink('audioPlaying') audioPlaying: boolean = false;
  @StorageLink('audioBuffering') audioBuffering: boolean = false;
  @StorageLink('audioError') audioError: string = '';
  @StorageLink('audioTrackKey') @Watch('onAudioTrackKeyChange') audioTrackKey: string = '';
  @StorageLink('audioTitle') audioTitle: string = '';
  @StorageLink('audioArtist') audioArtist: string = '';
  @StorageLink('audioCover') audioCover: string = '';
  @StorageLink('audioIsLive') audioIsLive: boolean = false;
  @StorageLink('audioPosMs') @Watch('onPosMsUpdate') audioPosMs: number = 0;
  @StorageLink('audioDurMs') audioDurMs: number = 0;
  @StorageLink('audioSpeed') audioSpeed: number = 1.0;
  @StorageLink(StorageKeys.AUDIO_LOOP_MODE) audioLoopMode: string = 'list';
  @StorageLink('audioQualityLabel') audioQualityLabel: string = '音频';
  @StorageLink(StorageKeys.AUDIO_VIDEO_RETURN_MODE) audioVideoReturnMode: boolean = false;
  @StorageLink('audioQueueRev') @Watch('syncManagerData') audioQueueRev: number = 0;
  @StorageLink('audioMetaRev') @Watch('syncManagerData') audioMetaRev: number = 0;
  @StorageLink('audioSleepMode') audioSleepMode: number = 0;
  @StorageLink('audioSleepRemainSec') audioSleepRemainSec: number = 0;
  @StorageLink(StorageKeys.LISTEN_UP_SOURCES_REV) listenUpSourcesRev: number = 0;
  @StorageLink('appForegroundResumeTick') @Watch('onAppForegroundResume') appForegroundResumeTick: number = 0;

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink(StorageKeys.GLASS_TOP_BAR_ON) glassTopBarOn: boolean = GLASS_TOP_BAR_ON_DEFAULT;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink(StorageKeys.AUDIO_MINI_EXPAND_ANIM_ON) audioMiniExpandAnimOn: boolean = AUDIO_MINI_EXPAND_ANIM_DEFAULT;
  @StorageLink('authRefreshTick') @Watch('onAuthRefresh') authRefreshTick: number = 0;

  @State private phoneTab: string = 'disc';
  @State private splitTab: string = 'queue';
  @State private dragging: boolean = false;
  @State private dragMs: number = 0;
  @State private queueList: AudioTrackItem[] = [];
  @State private currentIdx: number = -1;
  @State private lyrics: SubtitleCue[] = [];
  @State private activeLyricIdx: number = -1;
  @State private chapters: VideoViewPoint[] = [];
  @State private activeChapterIdx: number = -1;
  @State private parts: VideoPagePart[] = [];
  @State private currentPartCid: number = 0;
  @State private seasonEps: VideoSeasonEpisode[] = [];
  @State private seasonTitle: string = '';
  @State private audioTracks: VideoStreamTrack[] = [];
  @State private liked: boolean = false;
  private pageDisposed: boolean = false;
  private lastRelationTrackKey: string = '';
  private relationReqSeq: number = 0;
  private likePending: boolean = false;
  private likeReqSeq: number = 0;

  @State private sheetKind: string = ''; // '' | 'queue' | 'quality' | 'speed' | 'sleep' | 'playlist' | 'loop'
  @State private sheetOpen: boolean = false;
  @State private localPlaylists: LocalAudioPlaylist[] = [];
  @State private newPlaylistDraft: string = '';
  private loopLongPressActive: boolean = false;
  private lastLoopLongPressTs: number = 0;

  private lyricScroller: Scroller = new Scroller();
  private queueListScroller: ListScroller = new ListScroller();
  private chaptersPartsScroller: ListScroller = new ListScroller();
  private queueListReady: boolean = false;
  private chaptersPartsListReady: boolean = false;
  private chaptersPartsVisibleStart: number = -1;
  private chaptersPartsVisibleEnd: number = -1;
  private lastChaptersPartsHeightVp: number = 0;
  private chaptersPartsUserBrowsed: boolean = false;
  private lastLocatedQueueSig: string = '';
  private lastLocatedChaptersPartsSig: string = '';
  private queueLocateTimer: number = -1;
  private chaptersPartsLocateTimer: number = -1;
  private chaptersPartsVerifyTimer: number = -1;
  private readonly seekHaptics: SeekHapticTracker = new SeekHapticTracker();
  private readonly topBarModifier: CommonModifier = new CommonModifier().clip(false);
  private readonly segBarModifier: CommonModifier = new CommonModifier().clip(false);
  private readonly transportRowModifier: CommonModifier = new CommonModifier().clip(false);
  private readonly utilRowModifier: CommonModifier = new CommonModifier().clip(false);
  private swipeCollapseActive: boolean = false;

  private isChromeGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn);
  }

  private capsuleBg(active: boolean): ResourceColor {
    const glassOn: boolean = this.isChromeGlassOn();
    if (Mat.useNativeGlass(glassOn, true, this.materialQuality)) {
      return Color.Transparent;
    }
    if (active) {
      return this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft;
    }
    return Mat.floatingBg(glassOn, true, this.themeDark, this.materialQuality);
  }

  private actionSheetOptions(): SheetOptions {
    const opts: SheetOptions = Mat.sheetOpts(
      this.hdsOn,
      this.sheetKind === 'queue' ? SheetSize.MEDIUM : SheetSize.FIT_CONTENT,
      () => {
        this.sheetOpen = false;
      },
      false,
      true,
      false,
      this.glassStrength
    );
    if (this.sheetKind === 'queue') {
      opts.detents = [SheetSize.MEDIUM, SheetSize.LARGE];
    } else {
      opts.detents = [SheetSize.FIT_CONTENT];
    }
    return opts;
  }

  aboutToAppear(): void {
    this.pageDisposed = false;
    this.queueListReady = false;
    this.chaptersPartsListReady = false;
    this.chaptersPartsUserBrowsed = false;
    this.lastChaptersPartsHeightVp = 0;
    this.lastLocatedQueueSig = '';
    this.lastLocatedChaptersPartsSig = '';
    this.loopLongPressActive = false;
    this.lastLoopLongPressTs = 0;
    this.syncManagerData();
    this.localPlaylists = PrefsStore.loadLocalAudioPlaylists();
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    this.clearQueueLocateTimer();
    this.clearChaptersPartsLocateTimer();
    this.clearChaptersPartsVerifyTimer();
    this.seekHaptics.reset();
    this.queueListReady = false;
    this.chaptersPartsListReady = false;
    this.chaptersPartsVisibleStart = -1;
    this.chaptersPartsVisibleEnd = -1;
    this.lastChaptersPartsHeightVp = 0;
    this.chaptersPartsUserBrowsed = false;
    this.lastLocatedQueueSig = '';
    this.lastLocatedChaptersPartsSig = '';
    this.loopLongPressActive = false;
    this.lastLoopLongPressTs = 0;
    if (this.swipeCollapseActive) {
      this.swipeCollapseActive = false;
      AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_EXPAND_DRAGGING, false);
    }
  }

  private startSwipeCollapse(e: GestureEvent): void {
    if (this.dragging || this.sheetOpen) {
      return;
    }
    this.swipeCollapseActive = true;
    if (this.audioMiniExpandAnimOn) {
      const collapseP: number = computeAudioPlayerSwipeCollapseProgress(e.offsetY, this.winHeightVp);
      AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_EXPAND_PROGRESS, Math.max(0, 1 - collapseP));
      AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_EXPAND_DRAGGING, true);
    }
  }

  private updateSwipeCollapse(e: GestureEvent): void {
    if (!this.swipeCollapseActive || !this.audioMiniExpandAnimOn) {
      return;
    }
    const collapseP: number = computeAudioPlayerSwipeCollapseProgress(e.offsetY, this.winHeightVp);
    AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_EXPAND_PROGRESS, Math.max(0, 1 - collapseP));
  }

  private endSwipeCollapse(e: GestureEvent): void {
    if (!this.swipeCollapseActive) {
      return;
    }
    this.swipeCollapseActive = false;
    const commit: boolean = shouldCommitAudioPlayerSwipeCollapse(e.offsetY, e.velocityY, this.winHeightVp);
    if (commit) {
      Haptics.soft();
      // 先提交关闭态再释放拖拽态，确保 Index 在当前位置顺滑弹簧收拢回底部播控条
      this.onClose();
    }
    if (this.audioMiniExpandAnimOn) {
      AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_EXPAND_DRAGGING, false);
    }
  }

  private cancelSwipeCollapse(): void {
    if (!this.swipeCollapseActive) {
      return;
    }
    this.swipeCollapseActive = false;
    if (this.audioMiniExpandAnimOn) {
      AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_EXPAND_DRAGGING, false);
    }
  }

  private clearQueueLocateTimer(): void {
    if (this.queueLocateTimer >= 0) {
      clearTimeout(this.queueLocateTimer);
      this.queueLocateTimer = -1;
    }
  }

  private clearChaptersPartsLocateTimer(): void {
    if (this.chaptersPartsLocateTimer >= 0) {
      clearTimeout(this.chaptersPartsLocateTimer);
      this.chaptersPartsLocateTimer = -1;
    }
  }

  private clearChaptersPartsVerifyTimer(): void {
    if (this.chaptersPartsVerifyTimer >= 0) {
      clearTimeout(this.chaptersPartsVerifyTimer);
      this.chaptersPartsVerifyTimer = -1;
    }
  }

  private isChaptersTabVisible(): boolean {
    return this.isSplitLayout() ? this.splitTab === 'chapters' : this.phoneTab === 'chapters';
  }

  private audioActivePartIdx(): number {
    return this.parts.length > 1 ? resolveActivePartIndex(this.parts, this.currentPartCid, 0) : -1;
  }

  private audioChaptersPartsTargetIdx(): number {
    const hasAlbumHeader: boolean = this.parts.length > 1 || this.seasonEps.length > 1;
    return resolveAudioChaptersListTargetIndex(
      hasAlbumHeader,
      this.parts.length,
      this.audioActivePartIdx(),
      this.chapters.length,
      this.activeChapterIdx
    );
  }

  private audioChaptersPartsTotalItems(): number {
    const hasAlbumHeader: boolean = this.parts.length > 1 || this.seasonEps.length > 1;
    return resolveAudioChaptersListTotalItems(hasAlbumHeader, this.parts.length, this.chapters.length);
  }

  private chaptersPartsInitialIndex(): number {
    return resolveEpisodeInitialIndex(
      this.audioChaptersPartsTargetIdx(),
      this.audioChaptersPartsTotalItems(),
      false,
      1
    );
  }

  private scheduleChaptersPartsLocate(smooth: boolean, forceRelocate: boolean = false): void {
    this.clearChaptersPartsLocateTimer();
    this.chaptersPartsLocateTimer = setTimeout(() => {
      this.chaptersPartsLocateTimer = -1;
      this.locateChaptersParts(smooth, forceRelocate);
    }, 16);
  }

  private scheduleChaptersPartsVerify(targetSig: string, targetIdx: number, total: number, delayMs: number): void {
    this.clearChaptersPartsVerifyTimer();
    this.chaptersPartsVerifyTimer = setTimeout(() => {
      this.chaptersPartsVerifyTimer = -1;
      if (this.pageDisposed || !this.chaptersPartsListReady || !this.isChaptersTabVisible() ||
        this.chaptersPartsUserBrowsed || this.lastLocatedChaptersPartsSig !== targetSig) {
        return;
      }
      if (!shouldRetryEpisodeLocateAfterSettle(targetIdx, total, this.chaptersPartsVisibleStart, this.chaptersPartsVisibleEnd)) {
        return;
      }
      try {
        this.chaptersPartsScroller.scrollToIndex(
          targetIdx,
          false,
          targetIdx === 0 ? ScrollAlign.START : ScrollAlign.CENTER
        );
      } catch (_e) {
      }
    }, delayMs);
  }

  private locateChaptersParts(smooth: boolean, forceRelocate: boolean = false): void {
    if (this.pageDisposed || !this.chaptersPartsListReady || !this.isChaptersTabVisible()) {
      return;
    }
    const total: number = this.audioChaptersPartsTotalItems();
    const targetIdx: number = this.audioChaptersPartsTargetIdx();
    if (targetIdx < 0 || total <= 1) {
      return;
    }
    const sig: string = buildEpisodeLocateSig(this.audioTrackKey, this.currentPartCid, this.chapters.length, targetIdx, total);
    const prevSig: string = forceRelocate ? '' : this.lastLocatedChaptersPartsSig;
    if (!shouldScrollToEpisodeLocate(sig, prevSig, targetIdx, total, forceRelocate)) {
      this.lastLocatedChaptersPartsSig = sig;
      return;
    }
    const useSmooth: boolean = shouldUseSmoothEpisodeScroll(
      targetIdx,
      this.chaptersPartsVisibleStart,
      this.chaptersPartsVisibleEnd,
      smooth,
      EPISODE_SMOOTH_SCROLL_MAX_DISTANCE
    );
    this.clearChaptersPartsVerifyTimer();
    try {
      this.chaptersPartsScroller.scrollToIndex(
        targetIdx,
        useSmooth,
        targetIdx === 0 ? ScrollAlign.START : ScrollAlign.CENTER
      );
      this.lastLocatedChaptersPartsSig = sig;
      this.scheduleChaptersPartsVerify(sig, targetIdx, total, useSmooth ? 340 : 200);
    } catch (_e) {
    }
  }

  private queueInitialIndex(): number {
    return resolveEpisodeInitialIndex(this.currentIdx, this.queueList.length, false, 1);
  }

  private scheduleQueueLocate(smooth: boolean): void {
    this.clearQueueLocateTimer();
    this.queueLocateTimer = setTimeout(() => {
      this.queueLocateTimer = -1;
      this.locateQueue(smooth);
    }, 16);
  }

  private locateQueue(smooth: boolean): void {
    if (this.pageDisposed || !this.queueListReady) {
      return;
    }
    const total: number = this.queueList.length;
    const displayIdx: number = resolveEpisodeDisplayIndex(this.currentIdx, total, false);
    if (displayIdx < 0) {
      return;
    }
    const sig: string = buildEpisodeLocateSig(this.audioTrackKey, this.currentIdx, this.audioQueueRev, displayIdx, total);
    if (!shouldScrollToEpisodeLocate(sig, this.lastLocatedQueueSig, displayIdx, total)) {
      this.lastLocatedQueueSig = sig;
      return;
    }
    try {
      this.queueListScroller.scrollToIndex(
        displayIdx,
        smooth,
        displayIdx === 0 ? ScrollAlign.START : ScrollAlign.CENTER
      );
      this.lastLocatedQueueSig = sig;
    } catch (_e) {
    }
  }

  private onAudioTrackKeyChange(): void {
    this.seekHaptics.reset();
    this.chaptersPartsUserBrowsed = false;
    this.syncTrackLikeRelation(false);
    this.scheduleQueueLocate(true);
    this.scheduleChaptersPartsLocate(false, true);
  }

  private onAuthRefresh(): void {
    this.syncTrackLikeRelation(true);
  }

  private resolveTrackRelationKey(cur: AudioTrackItem | null): string {
    if (cur === null || cur.isLive === true) {
      return '';
    }
    if (cur.bvid !== '') {
      return cur.bvid;
    }
    return cur.aid > 0 ? String(cur.aid) : '';
  }

  private syncTrackLikeRelation(force: boolean = false): void {
    const cur: AudioTrackItem | null = AudioPlayerManager.shared().getCurrentTrack();
    const trackKey: string = this.resolveTrackRelationKey(cur);
    if (!force && trackKey === this.lastRelationTrackKey) {
      return;
    }
    this.lastRelationTrackKey = trackKey;
    this.liked = false;
    this.likePending = false;
    if (cur === null || trackKey === '' || !BiliHttp.hasLoginCookie()) {
      return;
    }
    const reqSeq: number = ++this.relationReqSeq;
    void BiliVideoApi.fetchVideoRelation(cur.bvid, cur.aid).then((rel: VideoRelationState | null) => {
      if (rel === null || this.pageDisposed || reqSeq !== this.relationReqSeq || trackKey !== this.lastRelationTrackKey) {
        return;
      }
      if (!this.likePending) {
        this.liked = rel.like;
        DynamicStatStore.syncVideoLikeState(cur.bvid, cur.aid, rel.like, undefined, false);
      }
    });
  }

  private syncManagerData(): void {
    const mgr: AudioPlayerManager = AudioPlayerManager.shared();
    const cur: AudioTrackItem | null = mgr.getCurrentTrack();
    this.queueList = mgr.getQueue();
    this.currentIdx = mgr.getCurrentIndex();
    this.currentPartCid = cur !== null ? cur.cid : 0;
    this.lyrics = mgr.getLyrics();
    this.chapters = mgr.getChapters();
    this.parts = mgr.getCurrentParts();
    this.seasonEps = mgr.getCurrentSeasonEpisodes();
    this.seasonTitle = mgr.getCurrentSeasonTitle();
    this.audioTracks = mgr.getAvailableAudioTracks();
    this.updateActiveLyricIndex();
    this.updateActiveChapterIndex(false);
    this.syncTrackLikeRelation(false);
    this.scheduleQueueLocate(true);
    if (this.isChaptersTabVisible() && (!this.chaptersPartsUserBrowsed || this.lastLocatedChaptersPartsSig === '')) {
      this.scheduleChaptersPartsLocate(false);
    }
  }

  private onAppForegroundResume(): void {
    AudioPlayerManager.shared().syncForegroundState();
    if (!this.dragging) {
      this.updateActiveLyricIndex();
      this.updateActiveChapterIndex(false);
    }
  }

  private onPosMsUpdate(): void {
    if (!this.dragging && !AvPlayerController.isAppInBackground()) {
      this.updateActiveLyricIndex();
      this.updateActiveChapterIndex(true);
    }
  }

  private updateActiveChapterIndex(smooth: boolean): void {
    const nextIdx: number = playerChapterIndexAtMs(this.chapters, this.audioPosMs);
    if (nextIdx !== this.activeChapterIdx) {
      this.activeChapterIdx = nextIdx;
      if (nextIdx >= 0 && this.isChaptersTabVisible() &&
        (!this.chaptersPartsUserBrowsed || this.lastLocatedChaptersPartsSig === '')) {
        this.scheduleChaptersPartsLocate(smooth && this.lastLocatedChaptersPartsSig !== '');
      }
    }
  }

  private updateActiveLyricIndex(): void {
    if (this.lyrics.length === 0) {
      this.activeLyricIdx = -1;
      return;
    }
    const sec: number = this.audioPosMs / 1000;
    let found: number = -1;
    for (let i = 0; i < this.lyrics.length; i++) {
      if (sec >= this.lyrics[i].fromSec && sec <= this.lyrics[i].toSec + 0.35) {
        found = i;
        break;
      }
      if (sec >= this.lyrics[i].fromSec) {
        found = i;
      }
    }
    if (found !== this.activeLyricIdx) {
      this.activeLyricIdx = found;
      if (found >= 0 && ((this.isSplitLayout() && this.splitTab === 'lyrics') ||
        (!this.isSplitLayout() && this.phoneTab === 'lyrics'))) {
        try {
          this.lyricScroller.scrollToIndex(Math.max(0, found - 2), true);
        } catch (_e) {
        }
      }
    }
  }

  private isSplitLayout(): boolean {
    return this.winWidthVp >= 700;
  }

  private coverArtSize(): number {
    if (this.isSplitLayout()) {
      return Math.max(180, Math.min(268, Math.floor(this.winHeightVp * 0.34)));
    }
    const wCap: number = Math.floor(this.winWidthVp - 84);
    const hCap: number = Math.floor(this.winHeightVp * 0.30);
    return Math.max(168, Math.min(264, Math.min(wCap, hCap)));
  }

  private loopLabel(): string {
    return audioLoopModeLabel(this.audioLoopMode);
  }

  private loopSymbolRes(mode: string): Resource {
    const m: AudioLoopMode = normalizeAudioLoopMode(mode);
    if (m === 'single') {
      return $r('sys.symbol.repeat_1');
    }
    if (m === 'random') {
      return $r('sys.symbol.shuffle');
    }
    if (m === 'order') {
      return $r('sys.symbol.order_play');
    }
    if (m === 'pause') {
      return $r('sys.symbol.pause_circle');
    }
    return $r('sys.symbol.repeat');
  }

  private sleepShortLabel(): string {
    if (this.audioSleepMode === -1) {
      return '播完本曲';
    }
    if (this.audioSleepMode > 0 && this.audioSleepRemainSec > 0) {
      return Format.duration(this.audioSleepRemainSec);
    }
    return '定时';
  }

  private speedLabel(): string {
    return this.audioSpeed === 1.0 ? '倍速' : (String(this.audioSpeed) + 'x');
  }

  private openSheet(kind: string): void {
    Haptics.tick();
    if (kind === 'playlist') {
      this.localPlaylists = PrefsStore.loadLocalAudioPlaylists();
      this.newPlaylistDraft = '';
    }
    this.sheetKind = kind;
    this.sheetOpen = true;
  }

  private buildQualityChoices(): QualityChoiceItem[] {
    const list: QualityChoiceItem[] = [
      { qn: 0, label: '自动（跟随播放设置）', desc: '按 Wi-Fi / 移动网络默认音质自动匹配' }
    ];
    const presets: QualityChoiceItem[] = [
      { qn: 30251, label: 'Hi-Res 无损', desc: 'FLAC 高解析度无损音轨（无则自动降级）' },
      { qn: 30250, label: '杜比全景声', desc: 'Dolby Atmos 空间音轨（无则自动降级）' },
      { qn: 30280, label: '192K 高品质', desc: 'B 站主流高码率 AAC 音频' },
      { qn: 30232, label: '132K 均衡', desc: '兼顾清晰度与流量消耗' },
      { qn: 30216, label: '64K 省流', desc: '适合弱网与移动流量听播客' }
    ];
    for (let i = 0; i < presets.length; i++) {
      const p: QualityChoiceItem = presets[i];
      let hasTrack: boolean = false;
      for (let j = 0; j < this.audioTracks.length; j++) {
        if (this.audioTracks[j].id === p.qn) {
          hasTrack = true;
          break;
        }
      }
      list.push({
        qn: p.qn,
        label: hasTrack ? (p.label + ' · 可用') : p.label,
        desc: p.desc
      });
    }
    return list;
  }

  private async handleLikeCurrent(): Promise<void> {
    const cur: AudioTrackItem | null = AudioPlayerManager.shared().getCurrentTrack();
    const targetKey: string = this.resolveTrackRelationKey(cur);
    if (cur === null || cur.isLive === true || targetKey === '') {
      Toast.info('当前条目暂不支持点赞');
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号后再点赞');
      return;
    }
    if (this.likePending) {
      return;
    }
    Haptics.tap();
    const next: boolean = !this.liked;
    this.likePending = true;
    const reqSeq: number = ++this.likeReqSeq;
    try {
      const res: VideoActionResult = await BiliVideoApi.likeVideoDetailed(cur.bvid, next, cur.aid);
      if (this.pageDisposed || targetKey !== this.lastRelationTrackKey) {
        return;
      }
      if (res.ok) {
        const finalLiked: boolean = res.liked !== undefined ? res.liked : next;
        this.liked = finalLiked;
        DynamicStatStore.syncVideoLikeState(cur.bvid, cur.aid, finalLiked, undefined, true);
        if (res.alreadySynced === true) {
          Toast.info(finalLiked ? '你已赞过该稿件' : '已取消点赞');
        } else {
          Toast.ok(finalLiked ? '已点赞该稿件' : '已取消点赞');
        }
      } else {
        Toast.err(res.message !== '' ? res.message : '点赞操作失败，请稍后重试');
      }
    } finally {
      if (reqSeq === this.likeReqSeq) {
        this.likePending = false;
      }
    }
  }

  private async handleExpandAlbum(): Promise<void> {
    Haptics.tap();
    const count: number = await AudioPlayerManager.shared().expandCurrentAlbumToQueue();
    if (count > 1) {
      Toast.ok('已展开全部 ' + String(count) + ' 首曲目到听单队列');
    } else {
      Toast.info('当前音频没有更多分 P 或合集');
    }
  }

  private jumpToVideo(): void {
    const param: PlayerRouteParam | null = this.audioVideoReturnMode
      ? AudioPlayerManager.shared().consumeVideoReturnToPlayer()
      : AudioPlayerManager.shared().buildVideoRouteParam();
    if (param === null) {
      return;
    }
    Haptics.tap();
    this.onClose();
    this.onOpenVideo(param);
  }

  private jumpToArtistSpace(): void {
    const cur: AudioTrackItem | null = AudioPlayerManager.shared().getCurrentTrack();
    if (cur === null || cur.artistMid <= 0) {
      return;
    }
    Haptics.tap();
    this.onClose();
    const upParam: UpSpaceRouteParam = {
      mid: cur.artistMid,
      name: cur.artist,
      face: cur.artistFace,
      playingBvid: cur.bvid !== '' ? cur.bvid : undefined,
      playingAid: cur.aid > 0 ? cur.aid : undefined
    };
    this.onOpenUpSpace(upParam);
  }

  @Builder
  topHeaderBarInner() {
    Row({ space: 10 }) {
      // 左：收起全屏音频页
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.chevron_down'))
          .fontSize(20)
          .maxFontScale(1.15)
          .fontColor([Mat.floatingIcon(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)])
      }
      .width(38)
      .height(38)
      .borderRadius(19)
      .backgroundColor(Mat.floatingBg(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality))
      .backgroundEffect(Mat.floatingEffect(this.isChromeGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
      .border(Mat.floatingBorder(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .shadow(Mat.floatingShadow(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality))
      .systemMaterial(Mat.capsule(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
      .onClick(() => {
        Haptics.soft();
        this.onClose();
      })

      // 中：音质徽章（点击切 Hi-Res/杜比/192K/132K/64K）
      Row({ space: 5 }) {
        SymbolGlyph($r('sys.symbol.music_fill'))
          .fontSize(13)
          .maxFontScale(1.15)
          .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
        Text(this.audioQualityLabel)
          .fontSize(12)
          .maxFontScale(1.15)
          .maxLines(1)
          .fontWeight(FontWeight.Medium)
          .fontColor(Mat.floatingFg(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
        if (!this.audioIsLive) {
          SymbolGlyph($r('sys.symbol.chevron_down'))
            .fontSize(10)
            .maxFontScale(1.15)
            .fontColor([Mat.floatingSubIcon(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)])
        }
      }
      .height(34)
      .padding({ left: 12, right: 12 })
      .borderRadius(Tokens.rPill)
      .backgroundColor(Mat.floatingBg(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality))
      .backgroundEffect(Mat.floatingEffect(this.isChromeGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
      .border(Mat.floatingBorder(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .shadow(Mat.floatingShadow(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality))
      .systemMaterial(Mat.capsule(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .alignItems(VerticalAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .onClick(() => {
        if (!this.audioIsLive) {
          this.openSheet('quality');
        }
      })

      Blank()

      // 右：一键切到视频/直播播放页断点续看
      Row({ space: 5 }) {
        SymbolGlyph($r('sys.symbol.play_video'))
          .fontSize(15)
          .maxFontScale(1.15)
          .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
        Text(this.audioIsLive
          ? (this.audioVideoReturnMode ? '回直播' : '看直播')
          : (this.audioVideoReturnMode ? '回视频' : '看视频'))
          .fontSize(12.5)
          .maxFontScale(1.15)
          .maxLines(1)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
      }
      .height(34)
      .padding({ left: 12, right: 13 })
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.capsuleBg(true))
      .backgroundEffect(Mat.floatingEffect(this.isChromeGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
      .border(Mat.floatingBorder(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .shadow(Mat.floatingShadow(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality))
      .systemMaterial(Mat.capsule(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .alignItems(VerticalAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .onClick(() => {
        this.jumpToVideo();
      })
    }
    .width('100%')
    .height('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  topHeaderBar() {
    Tabs({ barPosition: BarPosition.End, barModifier: this.topBarModifier }) {
      TabContent() {
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor(Color.Transparent)
          .hitTestBehavior(HitTestMode.None)
      }
      .tabBar(this.topHeaderBarInner())
    }
    .vertical(false)
    .scrollable(false)
    .barOverlap(true)
    .barBackgroundColor(Color.Transparent)
    .barBackgroundBlurStyle(BlurStyle.NONE)
    .barWidth('100%')
    .barHeight('100%')
    .divider(null)
    .width('100%')
    .height(44)
    .clip(false)
    .expandSafeArea([], [])
    .backgroundColor(Color.Transparent)
  }

  @Builder
  phoneViewSegmentTabBar() {
    Row() {
      SlidingSegment({
        options: PHONE_VIEW_TABS,
        selected: this.phoneTab,
        compact: true,
        floatingGlass: true,
        inMaterialScope: true,
        capsuleWidth: 210,
        equalWidth: true,
        onSelect: (id: string) => {
          this.phoneTab = id;
        }
      })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  discCoverView() {
    Column({ space: 16 }) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        if (this.audioCover !== '') {
          Image(this.audioCover)
            .width(this.coverArtSize())
            .height(this.coverArtSize())
            .borderRadius(24)
            .objectFit(ImageFit.Cover)
            .shadow({
              radius: 28,
              color: this.themeDark ? '#66000000' : '#260F172A',
              offsetX: 0,
              offsetY: 12
            })
        } else {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.headphones'))
              .fontSize(54)
              .fontColor([Tokens.dim2])
          }
          .width(this.coverArtSize())
          .height(this.coverArtSize())
          .borderRadius(24)
          .backgroundColor(Tokens.surface2)
        }

        if (this.audioIsLive) {
          Text(this.audioVideoReturnMode ? '听直播' : '直播电台')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor('#E53945')
            .margin({ right: 12, bottom: 12 })
        }
      }

      Column({ space: 6 }) {
        Text(this.audioTitle !== '' ? this.audioTitle : '未选择音频')
          .fontSize(18.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .maxLines(2)
          .textAlign(TextAlign.Center)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        Row({ space: 8 }) {
          Row({ space: 6 }) {
            Text(this.audioArtist !== '' ? this.audioArtist : 'BalaBala 音频')
              .fontSize(13.5)
              .fontColor(Tokens.dim)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ minWidth: 0 })
              .flexShrink(1)
            if ((AudioPlayerManager.shared().getCurrentTrack()?.artistMid ?? 0) > 0) {
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(11)
                .fontColor([Tokens.dim2])
                .flexShrink(0)
            }
          }
          .constraintSize({ minWidth: 0 })
          .flexShrink(1)
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .onClick(() => {
            this.jumpToArtistSpace();
          })

          if (!this.audioIsLive && (AudioPlayerManager.shared().getCurrentTrack()?.artistMid ?? 0) > 0) {
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.headphones'))
                .fontSize(11.5)
                .maxFontScale(1.12)
                .fontColor([
                  this.listenUpSourcesRev >= 0 &&
                    PrefsStore.isListenUpSource(AudioPlayerManager.shared().getCurrentTrack()?.artistMid ?? 0)
                    ? Tokens.accent
                    : Tokens.dim
                ])
              Text(
                this.listenUpSourcesRev >= 0 &&
                  PrefsStore.isListenUpSource(AudioPlayerManager.shared().getCurrentTrack()?.artistMid ?? 0)
                  ? '已加听来源'
                  : '加入听来源'
              )
                .fontSize(11)
                .maxFontScale(1.15)
                .maxLines(1)
                .fontWeight(FontWeight.Medium)
                .fontColor(
                  this.listenUpSourcesRev >= 0 &&
                    PrefsStore.isListenUpSource(AudioPlayerManager.shared().getCurrentTrack()?.artistMid ?? 0)
                    ? Tokens.accent
                    : Tokens.dim
                )
            }
            .id('audio_player_up_source_btn')
            .padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(
              this.listenUpSourcesRev >= 0 &&
                PrefsStore.isListenUpSource(AudioPlayerManager.shared().getCurrentTrack()?.artistMid ?? 0)
                ? Tokens.accentSoft
                : Tokens.surface2
            )
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              const cur: AudioTrackItem | null = AudioPlayerManager.shared().getCurrentTrack();
              if (cur === null || cur.artistMid <= 0) {
                return;
              }
              const upName: string = cur.artist !== '' ? cur.artist : ('UP ' + String(cur.artistMid));
              const added: boolean = PrefsStore.toggleListenUpSource({
                mid: cur.artistMid,
                name: upName,
                face: cur.artistFace,
                sign: '',
                fans: 0,
                addedAt: Date.now(),
                lastPlayedAt: 0,
                totalVideos: 0,
                sortOrder: LISTEN_UP_SOURCE_SORT_PUBDATE
              });
              if (added) {
                Haptics.success();
                Toast.ok('已将「' + upName + '」加入听视频来源');
              } else {
                Haptics.soft();
                Toast.info('已移出听视频来源「' + upName + '」');
              }
            })
          }
        }
        .constraintSize({ maxWidth: '100%' })
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .gesture(
      PanGesture({ direction: PanDirection.Down, distance: 10 })
        .onActionStart((e: GestureEvent) => {
          this.startSwipeCollapse(e);
        })
        .onActionUpdate((e: GestureEvent) => {
          this.updateSwipeCollapse(e);
        })
        .onActionEnd((e: GestureEvent) => {
          this.endSwipeCollapse(e);
        })
        .onActionCancel(() => {
          this.cancelSwipeCollapse();
        })
    )
  }

  @Builder
  lyricsPanelView() {
    if (this.lyrics.length === 0) {
      Column({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.doc_plaintext'))
          .fontSize(32)
          .fontColor([Tokens.dim2])
        Text('当前音频暂无 CC / AI 字幕歌词')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.dim)
        Text('支持字幕的歌曲与播客会自动同步滚动展示')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    } else {
      List({ space: 12, scroller: this.lyricScroller }) {
        ForEach(this.lyrics, (cue: SubtitleCue, idx: number) => {
          ListItem() {
            Text(cue.content)
              .fontSize(idx === this.activeLyricIdx ? 16.5 : 14)
              .fontWeight(idx === this.activeLyricIdx ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(idx === this.activeLyricIdx
                ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                : Tokens.dim)
              .lineHeight(idx === this.activeLyricIdx ? 24 : 21)
              .textAlign(this.isSplitLayout() ? TextAlign.Start : TextAlign.Center)
              .width('100%')
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .onClick(() => {
                Haptics.tick();
                AudioPlayerManager.shared().seekTo(Math.floor(cue.fromSec * 1000));
              })
          }
        }, (cue: SubtitleCue, idx: number) => 'lrc_' + String(idx) + '_' + String(Math.floor(cue.fromSec * 10)))
      }
      .width('100%')
      .height('100%')
      .align(Alignment.TopStart)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .padding({ top: 12, bottom: 16 })
    }
  }

  @Builder
  chaptersAndPartsView() {
    if (this.chapters.length === 0 && this.parts.length <= 1 && this.seasonEps.length <= 1) {
      Column({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.list_bullet_square'))
          .fontSize(32)
          .fontColor([Tokens.dim2])
        Text('当前音频暂无分段章节或多分 P')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.dim)
        Text('多 P 音乐合集与带时间轴的播客会在此展示曲目目录')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
    } else {
      List({ space: 8, initialIndex: this.chaptersPartsInitialIndex(), scroller: this.chaptersPartsScroller }) {
        if (this.parts.length > 1 || this.seasonEps.length > 1) {
          ListItem() {
            Row() {
              Text(this.parts.length > 1
                ? ('专辑分 P（' + String(this.parts.length) + ' 首）')
                : ('合集：' + (this.seasonTitle !== '' ? this.seasonTitle : '相关剧集')))
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.fg)
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text('全部加入队列')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
                .onClick(() => {
                  void this.handleExpandAlbum();
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
        }

        if (this.parts.length > 1) {
          ForEach(this.parts, (pt: VideoPagePart, pIdx: number) => {
            ListItem() {
              Row({ space: 10 }) {
                Text('P' + String(pt.page))
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(pIdx === this.audioActivePartIdx() ? Tokens.accentInk : Tokens.accent)
                  .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                  .borderRadius(6)
                  .backgroundColor(pIdx === this.audioActivePartIdx() ? Tokens.accent : Tokens.accentSoft)
                Text(pt.part !== '' ? pt.part : ('第 ' + String(pt.page) + ' 集'))
                  .fontSize(13.5)
                  .fontWeight(pIdx === this.audioActivePartIdx() ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(pIdx === this.audioActivePartIdx() ? Tokens.accent : Tokens.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Text(Format.duration(pt.duration))
                  .fontSize(12)
                  .fontColor(Tokens.dim2)
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(pIdx === this.audioActivePartIdx() ? Tokens.accentTintCard : Tokens.surface2)
              .border({ width: pIdx === this.audioActivePartIdx() ? 1 : 0, color: Tokens.accentTintBorder })
              .onClick(() => {
                Haptics.tap();
                this.chaptersPartsUserBrowsed = false;
                void AudioPlayerManager.shared().switchToPart(pt);
              })
            }
          }, (pt: VideoPagePart) => 'pt_' + String(pt.cid))
        }

        if (this.chapters.length > 0) {
          ListItem() {
            Text('时间轴章节（' + String(this.chapters.length) + '）')
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
              .width('100%')
              .padding({ top: this.parts.length > 1 ? 6 : 0 })
          }
          ForEach(this.chapters, (vp: VideoViewPoint, idx: number) => {
            ListItem() {
              Row({ space: 10 }) {
                Text(Format.duration(vp.fromSec))
                  .fontSize(12)
                  .fontWeight(idx === this.activeChapterIdx ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(idx === this.activeChapterIdx ? Tokens.accentInk : Tokens.accent)
                  .textAlign(TextAlign.Center)
                  .constraintSize({ minWidth: 46 })
                  .padding(idx === this.activeChapterIdx ? { left: 6, right: 6, top: 2, bottom: 2 } : { left: 0, right: 0, top: 0, bottom: 0 })
                  .borderRadius(idx === this.activeChapterIdx ? 5 : 0)
                  .backgroundColor(idx === this.activeChapterIdx ? Tokens.accent : Color.Transparent)
                Text(vp.content)
                  .fontSize(13.5)
                  .fontWeight(idx === this.activeChapterIdx ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(idx === this.activeChapterIdx ? Tokens.accent : Tokens.fg)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                if (idx === this.activeChapterIdx) {
                  Text('播放中')
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accent)
                    .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accentSoft)
                    .flexShrink(0)
                }
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(idx === this.activeChapterIdx ? Tokens.accentTintCard : Tokens.surface2)
              .border({ width: idx === this.activeChapterIdx ? 1 : 0, color: Tokens.accentTintBorder })
              .onClick(() => {
                Haptics.tick();
                this.chaptersPartsUserBrowsed = false;
                this.activeChapterIdx = idx;
                AudioPlayerManager.shared().seekTo(vp.fromSec * 1000);
              })
            }
          }, (vp: VideoViewPoint, idx: number) => 'vp_' + String(idx) + '_' + String(vp.fromSec))
        }
      }
      .id('audio_player_chapters_parts_list')
      .width('100%')
      .height('100%')
      .padding({ top: 6, bottom: 16 })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .onScrollIndex((start: number, end: number) => {
        this.chaptersPartsVisibleStart = start;
        this.chaptersPartsVisibleEnd = end;
      })
      .onTouch((ev: TouchEvent) => {
        if (ev.type === TouchType.Down) {
          this.clearChaptersPartsVerifyTimer();
        } else if (ev.type === TouchType.Move) {
          this.chaptersPartsUserBrowsed = true;
          this.clearChaptersPartsVerifyTimer();
          this.clearChaptersPartsLocateTimer();
        }
      })
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const h: number = Number(newArea.height);
        if (Number.isFinite(h) && h > 0) {
          const prevH: number = this.lastChaptersPartsHeightVp;
          this.lastChaptersPartsHeightVp = h;
          const resized: boolean = shouldRelocateEpisodeOnExtentChange(prevH, h, this.audioChaptersPartsTotalItems());
          this.chaptersPartsListReady = true;
          this.updateActiveChapterIndex(false);
          if (resized && !this.chaptersPartsUserBrowsed) {
            this.scheduleChaptersPartsLocate(false, true);
          } else if (!this.chaptersPartsUserBrowsed || this.lastLocatedChaptersPartsSig === '') {
            this.locateChaptersParts(false);
          }
        } else {
          this.chaptersPartsListReady = false;
        }
      })
      .onDisAppear(() => {
        this.clearChaptersPartsLocateTimer();
        this.clearChaptersPartsVerifyTimer();
        this.chaptersPartsListReady = false;
        this.chaptersPartsVisibleStart = -1;
        this.chaptersPartsVisibleEnd = -1;
        this.lastChaptersPartsHeightVp = 0;
        this.chaptersPartsUserBrowsed = false;
        this.lastLocatedChaptersPartsSig = '';
      })
    }
  }

  @Builder
  queueListView() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text('当前播放队列（' + String(this.queueList.length) + '）')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .constraintSize({ minWidth: 0 })

        Row({ space: 4 }) {
          SymbolGlyph(this.loopSymbolRes(this.audioLoopMode))
            .fontSize(12.5)
            .maxFontScale(1.12)
            .fontColor([isAudioLoopModeHighlighted(this.audioLoopMode)
              ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
              : Tokens.dim])
          Text(this.loopLabel())
            .fontSize(11.5)
            .maxFontScale(1.12)
            .fontWeight(FontWeight.Medium)
            .fontColor(isAudioLoopModeHighlighted(this.audioLoopMode)
              ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
              : Tokens.dim)
            .maxLines(1)
        }
        .id('audio_player_queue_loop_btn')
        .accessibilityText('切换播放模式，当前' + this.loopLabel())
        .height(28)
        .padding({ left: 9, right: 10 })
        .borderRadius(14)
        .backgroundColor(isAudioLoopModeHighlighted(this.audioLoopMode) ? Tokens.accentSoft : Tokens.surface2)
        .alignItems(VerticalAlign.Center)
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .onClick(() => {
          Haptics.tick();
          const nextMode: AudioLoopMode = AudioPlayerManager.shared().cycleLoopMode();
          Toast.playerInfo(audioLoopModeToast(nextMode));
        })

        if (this.queueList.length > 0) {
          Text('清空')
            .fontSize(12.5)
            .fontColor(Tokens.dim)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .flexShrink(0)
            .onClick(() => {
              Haptics.soft();
              this.sheetOpen = false;
              AudioPlayerManager.shared().clearQueue();
            })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      List({ space: 6, initialIndex: this.queueInitialIndex(), scroller: this.queueListScroller }) {
        ForEach(this.queueList, (tr: AudioTrackItem, idx: number) => {
          ListItem() {
            Row({ space: 10 }) {
              if (idx === this.currentIdx) {
                SymbolGlyph($r('sys.symbol.music_fill'))
                  .fontSize(15)
                  .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
                  .width(20)
              } else {
                Text(String(idx + 1))
                  .fontSize(12)
                  .fontColor(Tokens.dim2)
                  .textAlign(TextAlign.Center)
                  .width(20)
              }
              Column({ space: 2 }) {
                Text(tr.title)
                  .fontSize(13.5)
                  .fontWeight(idx === this.currentIdx ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(idx === this.currentIdx
                    ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                    : Tokens.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                Text(tr.artist + (tr.durationSec > 0 ? (' · ' + Format.duration(tr.durationSec)) : ''))
                  .fontSize(11.5)
                  .fontColor(Tokens.dim)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(13)
                  .fontColor([Tokens.dim2])
              }
              .width(28)
              .height(28)
              .borderRadius(14)
              .onClick(() => {
                Haptics.soft();
                AudioPlayerManager.shared().removeQueueAt(idx);
              })
            }
            .width('100%')
            .padding({ left: 10, right: 8, top: 9, bottom: 9 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(idx === this.currentIdx ? Tokens.accentSoft : Tokens.surface2)
            .onClick(() => {
              Haptics.tap();
              void AudioPlayerManager.shared().jumpToIndex(idx);
            })
          }
        }, (tr: AudioTrackItem, idx: number) => 'ql_' + String(idx) + '_' + tr.key)
      }
      .width('100%')
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const h: number = Number(newArea.height);
        if (Number.isFinite(h) && h > 0) {
          this.queueListReady = true;
          this.locateQueue(false);
        }
      })
      .onDisAppear(() => {
        this.queueListReady = false;
        this.lastLocatedQueueSig = '';
      })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  transportMainRowInner() {
    Row() {
      Column({ space: 1.5 }) {
        SymbolGlyph(this.loopSymbolRes(this.audioLoopMode))
          .fontSize(18)
          .maxFontScale(1.15)
          .fontColor([isAudioLoopModeHighlighted(this.audioLoopMode)
            ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            : Mat.floatingIcon(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)])
        Text(audioLoopModeShortLabel(this.audioLoopMode))
          .fontSize(audioLoopModeShortLabel(this.audioLoopMode).length >= 3 ? 8.5 : 9.5)
          .maxFontScale(1.1)
          .maxLines(1)
          .fontColor(isAudioLoopModeHighlighted(this.audioLoopMode)
            ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            : Mat.floatingSubFg(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      }
      .id('audio_player_loop_btn')
      .accessibilityText(audioLoopModeA11yText(this.audioLoopMode))
      .width(46)
      .height(46)
      .borderRadius(23)
      .backgroundColor(this.capsuleBg(isAudioLoopModeHighlighted(this.audioLoopMode)))
      .backgroundEffect(Mat.floatingEffect(this.isChromeGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
      .border(Mat.floatingBorder(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .shadow(Mat.floatingShadow(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality))
      .systemMaterial(Mat.capsule(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
      .onTouch((ev: TouchEvent) => {
        if (ev.type === TouchType.Down) {
          this.loopLongPressActive = false;
        } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
          if (this.loopLongPressActive) {
            this.loopLongPressActive = false;
            this.lastLoopLongPressTs = Date.now();
          }
        }
      })
      .onClick(() => {
        if (shouldSuppressAudioLoopTapAfterLongPress(this.loopLongPressActive, this.lastLoopLongPressTs, Date.now())) {
          return;
        }
        Haptics.tick();
        const nextMode: AudioLoopMode = AudioPlayerManager.shared().cycleLoopMode();
        Toast.playerInfo(audioLoopModeToast(nextMode));
      })
      .gesture(
        LongPressGesture({ repeat: false, duration: AUDIO_LOOP_LONG_PRESS_MS })
          .onAction(() => {
            this.loopLongPressActive = true;
            this.lastLoopLongPressTs = Date.now();
            this.openSheet('loop');
          })
          .onActionCancel(() => {
            this.loopLongPressActive = false;
            this.lastLoopLongPressTs = Date.now();
          })
      )

      Blank()

      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.backward_end_fill'))
          .fontSize(22)
          .maxFontScale(1.15)
          .fontColor([Mat.floatingIcon(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)])
      }
      .width(48)
      .height(48)
      .borderRadius(24)
      .backgroundColor(Mat.floatingBg(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality))
      .backgroundEffect(Mat.floatingEffect(this.isChromeGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
      .border(Mat.floatingBorder(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .shadow(Mat.floatingShadow(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality))
      .systemMaterial(Mat.capsule(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
      .onClick(() => {
        Haptics.tap();
        void AudioPlayerManager.shared().playPrevious();
      })

      Blank()

      Stack({ alignContent: Alignment.Center }) {
        if (this.audioBuffering) {
          LoadingProgress()
            .width(28)
            .height(28)
            .color(Tokens.accentInk)
        } else {
          SymbolGlyph(this.audioPlaying ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
            .fontSize(28)
            .maxFontScale(1.15)
            .fontColor([Tokens.accentInk])
            .symbolEffect(Motion.replaceEffect(), this.audioPlaying ? 1 : 0)
        }
      }
      .id('audio_player_play_btn')
      .accessibilityText(this.audioPlaying ? '暂停' : '播放')
      .width(64)
      .height(64)
      .borderRadius(32)
      .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
      .shadow({
        radius: 18,
        color: this.accentRev >= 0 ? Tokens.accentGlow : Tokens.accentGlow,
        offsetX: 0,
        offsetY: 6
      })
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
      .onClick(() => {
        Haptics.tap();
        AudioPlayerManager.shared().togglePlayPause();
      })

      Blank()

      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.forward_end_fill'))
          .fontSize(22)
          .maxFontScale(1.15)
          .fontColor([Mat.floatingIcon(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)])
      }
      .width(48)
      .height(48)
      .borderRadius(24)
      .backgroundColor(Mat.floatingBg(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality))
      .backgroundEffect(Mat.floatingEffect(this.isChromeGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
      .border(Mat.floatingBorder(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .shadow(Mat.floatingShadow(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality))
      .systemMaterial(Mat.capsule(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
      .onClick(() => {
        Haptics.tap();
        void AudioPlayerManager.shared().playNext(false);
      })

      Blank()

      Column({ space: 1.5 }) {
        SymbolGlyph($r('sys.symbol.list_bullet'))
          .fontSize(18)
          .maxFontScale(1.15)
          .fontColor([Mat.floatingIcon(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)])
        Text(String(this.queueList.length))
          .fontSize(9.5)
          .maxFontScale(1.1)
          .maxLines(1)
          .fontColor(Mat.floatingSubFg(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      }
      .width(46)
      .height(46)
      .borderRadius(23)
      .backgroundColor(Mat.floatingBg(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality))
      .backgroundEffect(Mat.floatingEffect(this.isChromeGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
      .border(Mat.floatingBorder(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .shadow(Mat.floatingShadow(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality))
      .systemMaterial(Mat.capsule(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
      .onClick(() => {
        if (this.isSplitLayout()) {
          this.splitTab = 'queue';
        } else {
          this.openSheet('queue');
        }
      })
    }
    .width('100%')
    .height('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  transportUtilRowInner() {
    Row({ space: 8 }) {
      if (!this.audioIsLive) {
        Row({ space: 4 }) {
          Text(this.speedLabel())
            .fontSize(12)
            .maxFontScale(1.15)
            .maxLines(1)
            .fontWeight(this.audioSpeed !== 1.0 ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.audioSpeed !== 1.0
              ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
              : Mat.floatingFg(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
        }
        .height(34)
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.capsuleBg(this.audioSpeed !== 1.0))
        .backgroundEffect(Mat.floatingEffect(this.isChromeGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
        .border(Mat.floatingBorder(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
        .shadow(Mat.floatingShadow(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality))
        .systemMaterial(Mat.capsule(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .onClick(() => {
          AudioPlayerManager.shared().prewarmSpeedAudio();
          this.openSheet('speed');
        })
      }

      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.clock'))
          .fontSize(13)
          .maxFontScale(1.15)
          .fontColor([this.audioSleepMode !== 0
            ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            : Mat.floatingIcon(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)])
        Text(this.sleepShortLabel())
          .fontSize(12)
          .maxFontScale(1.15)
          .maxLines(1)
          .fontWeight(this.audioSleepMode !== 0 ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.audioSleepMode !== 0
            ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            : Mat.floatingFg(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      }
      .height(34)
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.capsuleBg(this.audioSleepMode !== 0))
      .backgroundEffect(Mat.floatingEffect(this.isChromeGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
      .border(Mat.floatingBorder(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .shadow(Mat.floatingShadow(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality))
      .systemMaterial(Mat.capsule(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .onClick(() => {
        this.openSheet('sleep');
      })

      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.plus'))
          .fontSize(13)
          .maxFontScale(1.15)
          .fontColor([Mat.floatingIcon(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)])
        Text('加歌单')
          .fontSize(12)
          .maxFontScale(1.15)
          .maxLines(1)
          .fontWeight(FontWeight.Medium)
          .fontColor(Mat.floatingFg(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      }
      .height(34)
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .borderRadius(Tokens.rPill)
      .backgroundColor(Mat.floatingBg(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality))
      .backgroundEffect(Mat.floatingEffect(this.isChromeGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
      .border(Mat.floatingBorder(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .shadow(Mat.floatingShadow(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality))
      .systemMaterial(Mat.capsule(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .onClick(() => {
        this.openSheet('playlist');
      })

      if (!this.audioIsLive) {
        Row({ space: 4 }) {
          SymbolGlyph(this.liked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
            .fontSize(13)
            .maxFontScale(1.15)
            .fontColor([this.liked
              ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
              : Mat.floatingIcon(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)])
          Text(this.liked ? '已赞' : '点赞')
            .fontSize(12)
            .maxFontScale(1.15)
            .maxLines(1)
            .fontWeight(this.liked ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.liked
              ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
              : Mat.floatingFg(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
        }
        .height(34)
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center)
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.capsuleBg(this.liked))
        .backgroundEffect(Mat.floatingEffect(this.isChromeGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
        .border(Mat.floatingBorder(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
        .shadow(Mat.floatingShadow(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality))
        .systemMaterial(Mat.capsule(this.isChromeGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .onClick(() => {
          void this.handleLikeCurrent();
        })
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  transportBlock() {
    Column({ space: 12 }) {
      if (this.audioError !== '') {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.exclamationmark_circle_fill'))
            .fontSize(15)
            .fontColor([Tokens.err])
          Text(this.audioError)
            .fontSize(12)
            .fontColor(Tokens.err)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text('重试')
            .fontSize(12)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.accent)
            .onClick(() => {
              Haptics.tap();
              void AudioPlayerManager.shared().retryCurrentTrack();
            })
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(Tokens.surface2)
      }

      // 进度条
      if (!this.audioIsLive) {
        Column({ space: 2 }) {
          Slider({
            value: playerClampSliderValueMs(this.dragging ? this.dragMs : this.audioPosMs, this.audioDurMs, 100),
            min: 0,
            max: this.audioDurMs > 0 ? this.audioDurMs : 100,
            step: 500,
            style: SliderStyle.OutSet
          })
            .width('100%')
            .trackThickness(4)
            .blockColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            .selectedColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            .trackColor(Tokens.line)
            .onChange((val: number, mode: SliderChangeMode) => {
              if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                if (mode === SliderChangeMode.Begin || !this.dragging) {
                  this.seekHaptics.begin(val, this.audioDurMs, this.audioDurMs);
                } else {
                  const seekCfg: AppSettings = PrefsStore.settings();
                  if (this.seekHaptics.update(val, Date.now(), seekCfg.haptics, seekCfg.seekHaptics)) {
                    Haptics.tick();
                  }
                }
                this.dragging = true;
                this.dragMs = Math.floor(val);
              } else {
                const wasDragging: boolean = this.dragging;
                this.dragging = false;
                this.seekHaptics.reset();
                if (mode === SliderChangeMode.End && !shouldAcceptSimpleSliderEnd(wasDragging)) {
                  return;
                }
                AudioPlayerManager.shared().seekTo(Math.floor(val));
              }
            })
          Row() {
            Text(Format.durationMs(this.dragging ? this.dragMs : this.audioPosMs))
              .fontSize(11.5)
              .fontColor(Tokens.dim)
            Blank()
            Text(Format.durationMs(this.audioDurMs))
              .fontSize(11.5)
              .fontColor(Tokens.dim)
          }
          .width('100%')
          .padding({ left: 4, right: 4 })
        }
        .width('100%')
      } else {
        Row({ space: 6 }) {
          Row()
            .width(7)
            .height(7)
            .borderRadius(4)
            .backgroundColor('#E53945')
          Text('实时电台音频流 · 支持后台锁屏收听')
            .fontSize(12)
            .fontColor(Tokens.dim)
        }
        .width('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ top: 6, bottom: 6 })
      }

      // 主播控五键：循环 / 上一首 / 播放暂停 / 下一首 / 队列（独立 Tabs BarPosition.End 作用域激活原生液态玻璃）
      Tabs({ barPosition: BarPosition.End, barModifier: this.transportRowModifier }) {
        TabContent() {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.None)
        }
        .tabBar(this.transportMainRowInner())
      }
      .vertical(false)
      .scrollable(false)
      .barOverlap(true)
      .barBackgroundColor(Color.Transparent)
      .barBackgroundBlurStyle(BlurStyle.NONE)
      .barWidth('100%')
      .barHeight('100%')
      .divider(null)
      .width('100%')
      .height(72)
      .clip(false)
      .expandSafeArea([], [])
      .backgroundColor(Color.Transparent)

      // 底部工具胶囊行（倍速 · 定时 · 加歌单 · 点赞）
      Tabs({ barPosition: BarPosition.End, barModifier: this.utilRowModifier }) {
        TabContent() {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.None)
        }
        .tabBar(this.transportUtilRowInner())
      }
      .vertical(false)
      .scrollable(false)
      .barOverlap(true)
      .barBackgroundColor(Color.Transparent)
      .barBackgroundBlurStyle(BlurStyle.NONE)
      .barWidth('100%')
      .barHeight('100%')
      .divider(null)
      .width('100%')
      .height(42)
      .clip(false)
      .expandSafeArea([], [])
      .backgroundColor(Color.Transparent)
    }
    .width('100%')
  }

  @Builder
  actionSheetBuilder() {
    Column({ space: 12 }) {
      if (this.sheetKind === 'queue') {
        this.queueListView()
      } else if (this.sheetKind === 'quality') {
        Text('选择纯音频音质')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .width('100%')
        Column({ space: 8 }) {
          ForEach(this.buildQualityChoices(), (item: QualityChoiceItem) => {
            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text(item.label)
                  .fontSize(Tokens.fsBody)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(PrefsStore.settings().audioQualityPref === item.qn ? Tokens.accent : Tokens.fg)
                Text(item.desc)
                  .fontSize(11.5)
                  .fontColor(Tokens.dim)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (PrefsStore.settings().audioQualityPref === item.qn) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(16)
                  .fontColor([Tokens.accent])
              }
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 11, bottom: 11 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(PrefsStore.settings().audioQualityPref === item.qn ? Tokens.accentSoft : Tokens.surface2)
            .onClick(() => {
              this.sheetOpen = false;
              Toast.playerOk('已切换音质偏好：' + audioQualityShortLabel(item.qn));
              void AudioPlayerManager.shared().setAudioQualityPref(item.qn);
            })
          }, (item: QualityChoiceItem) => 'aqc_' + String(item.qn))
        }
        .width('100%')
      } else if (this.sheetKind === 'speed') {
        Text('音频播放倍速')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .width('100%')
        Row({ space: 8 }) {
          ForEach(AUDIO_SPEED_OPTS, (sp: number) => {
            Text(String(sp) + 'x')
              .fontSize(13.5)
              .fontWeight(this.audioSpeed === sp ? FontWeight.Bold : FontWeight.Medium)
              .fontColor(this.audioSpeed === sp ? Tokens.accentInk : Tokens.fg)
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .height(40)
              .borderRadius(Tokens.rMd)
              .backgroundColor(this.audioSpeed === sp ? Tokens.accent : Tokens.surface2)
              .onClick(() => {
                Haptics.tick();
                AudioPlayerManager.shared().setSpeed(sp);
                this.sheetOpen = false;
                Toast.playerOk('倍速已设为 ' + String(sp) + 'x');
              })
          }, (sp: number) => 'sp_' + String(sp))
        }
        .width('100%')
      } else if (this.sheetKind === 'sleep') {
        SleepTimerSheetView({
          isLive: false,
          isAudioContext: true,
          bottomInset: this.bottomInset,
          showHeader: true,
          embedded: true,
          idPrefix: 'audio_sleep_sheet',
          onDismiss: () => {
            this.sheetOpen = false;
          }
        })
      } else if (this.sheetKind === 'loop') {
        Text('选择播放模式')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .width('100%')
        Column({ space: 8 }) {
          ForEach(AUDIO_LOOP_MODE_OPTIONS, (item: AudioLoopModeOption) => {
            Row({ space: 12 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph(this.loopSymbolRes(item.id))
                  .fontSize(18)
                  .maxFontScale(1.15)
                  .fontColor([normalizeAudioLoopMode(this.audioLoopMode) === item.id
                    ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                    : Tokens.fg])
              }
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor(normalizeAudioLoopMode(this.audioLoopMode) === item.id
                ? (this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
                : Tokens.surface3)
              .flexShrink(0)

              Column({ space: 2 }) {
                Text(item.label)
                  .fontSize(Tokens.fsBody)
                  .fontWeight(normalizeAudioLoopMode(this.audioLoopMode) === item.id ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(normalizeAudioLoopMode(this.audioLoopMode) === item.id
                    ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                    : Tokens.fg)
                Text(item.desc)
                  .fontSize(11.5)
                  .fontColor(Tokens.dim)
                  .maxLines(2)
              }
              .layoutWeight(1)
              .constraintSize({ minWidth: 0 })
              .alignItems(HorizontalAlign.Start)

              if (normalizeAudioLoopMode(this.audioLoopMode) === item.id) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(16)
                  .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
                  .flexShrink(0)
              }
            }
            .id('audio_loop_opt_' + item.id)
            .width('100%')
            .padding({ left: 12, right: 14, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(normalizeAudioLoopMode(this.audioLoopMode) === item.id ? Tokens.accentSoft : Tokens.surface2)
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .onClick(() => {
              Haptics.tick();
              AudioPlayerManager.shared().setLoopMode(item.id);
              this.sheetOpen = false;
              Toast.playerOk(item.toastText);
            })
          }, (item: AudioLoopModeOption) => 'alo_' + item.id)
        }
        .width('100%')
      } else if (this.sheetKind === 'playlist') {
        Text('收藏到本地歌单')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .width('100%')
        Row({ space: 8 }) {
          TextInput({ text: this.newPlaylistDraft, placeholder: '输入新歌单名（如：通勤听歌 / 深夜纯音）' })
            .layoutWeight(1)
            .height(40)
            .fontSize(Tokens.fsBody)
            .fontColor(Tokens.fg)
            .placeholderColor(Tokens.dim2)
            .backgroundColor(Tokens.surface2)
            .borderRadius(Tokens.rMd)
            .padding({ left: 12, right: 12 })
            .onChange((v: string) => { this.newPlaylistDraft = v; })
          Text('新建')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accentInk)
            .padding({ left: 14, right: 14, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(Tokens.accent)
            .onClick(() => {
              const name: string = this.newPlaylistDraft.trim();
              if (name === '') {
                Toast.info('请先输入歌单名称');
                return;
              }
              this.localPlaylists = PrefsStore.createLocalAudioPlaylist(name);
              this.newPlaylistDraft = '';
              AppStorage.setOrCreate('listenPlaylistRev', Date.now());
              Toast.ok('已新建歌单「' + name + '」');
            })
        }
        .width('100%')

        if (this.localPlaylists.length === 0) {
          Text('还没有本地歌单，在上方输入名称即可创建')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
            .padding({ top: 16, bottom: 16 })
        } else {
          Column({ space: 8 }) {
            ForEach(this.localPlaylists, (pl: LocalAudioPlaylist) => {
              Row({ space: 10 }) {
                SymbolGlyph($r('sys.symbol.folder_fill'))
                  .fontSize(18)
                  .fontColor([Tokens.accent])
                Column({ space: 2 }) {
                  Text(pl.name)
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                  Text(String(pl.tracks.length) + ' 首音频')
                    .fontSize(11.5)
                    .fontColor(Tokens.dim)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                SymbolGlyph($r('sys.symbol.plus'))
                  .fontSize(16)
                  .fontColor([Tokens.accent])
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 11, bottom: 11 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.surface2)
              .onClick(() => {
                const cur: AudioTrackItem | null = AudioPlayerManager.shared().getCurrentTrack();
                if (cur !== null) {
                  this.localPlaylists = PrefsStore.addTrackToLocalAudioPlaylist(pl.id, cur);
                  AppStorage.setOrCreate('listenPlaylistRev', Date.now());
                  this.sheetOpen = false;
                  Haptics.success();
                  Toast.ok('已加入歌单「' + pl.name + '」');
                }
              })
            }, (pl: LocalAudioPlaylist) => 'pl_pick_' + pl.id + '_' + String(pl.tracks.length))
          }
          .width('100%')
        }
      }
    }
    .width('100%')
    .height(this.sheetKind === 'queue' ? '100%' : undefined)
    .padding({ left: 18, right: 18, top: 18, bottom: Math.max(20, this.bottomInset + 14) })
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 氛围感柔和模糊封面底层（经典实色皮肤自动退化为干净纯底色，兼顾功耗与深浅色对比度）
      if (this.hdsOn && this.materialQuality !== 'smooth' && this.audioCover !== '') {
        Image(this.audioCover)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
          .blur(64)
          .opacity(this.themeDark ? 0.24 : 0.16)
          .hitTestBehavior(HitTestMode.None)
      }

      Column({ space: 12 }) {
        // 华为音乐风格顶部下拉手势条 + 顶栏（支持下拉跟手收起回迷你播控条）
        Column({ space: 6 }) {
          Row()
            .id('audio_player_drag_handle')
            .width(36)
            .height(4)
            .borderRadius(2)
            .backgroundColor(this.themeDark ? '#40FFFFFF' : '#26000000')
          this.topHeaderBar()
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
        .gesture(
          PanGesture({ direction: PanDirection.Down, distance: 8 })
            .onActionStart((e: GestureEvent) => {
              this.startSwipeCollapse(e);
            })
            .onActionUpdate((e: GestureEvent) => {
              this.updateSwipeCollapse(e);
            })
            .onActionEnd((e: GestureEvent) => {
              this.endSwipeCollapse(e);
            })
            .onActionCancel(() => {
              this.cancelSwipeCollapse();
            })
        )

        if (this.isSplitLayout()) {
          // 平板 / 折叠屏展开态：左右双栏沉浸式音乐台
          Row({ space: 22 }) {
            Column({ space: 16 }) {
              Blank()
              this.discCoverView()
              Blank()
              this.transportBlock()
            }
            .width('48%')
            .height('100%')

            Column({ space: 12 }) {
              SlidingSegment({
                options: SPLIT_PANEL_TABS,
                selected: this.splitTab,
                compact: true,
                equalWidth: true,
                onSelect: (id: string) => {
                  this.splitTab = id;
                }
              })
              Stack() {
                if (this.splitTab === 'queue') {
                  this.queueListView()
                } else if (this.splitTab === 'lyrics') {
                  this.lyricsPanelView()
                } else {
                  this.chaptersAndPartsView()
                }
              }
              .width('100%')
              .layoutWeight(1)
            }
            .layoutWeight(1)
            .height('100%')
            .padding(14)
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
          }
          .width('100%')
          .layoutWeight(1)
        } else {
          // 手机竖屏：唱片 / 歌词 / 章节三视图切换 + 底部播控
          Row() {
            Tabs({ barPosition: BarPosition.End, barModifier: this.segBarModifier }) {
              TabContent() {
                Column()
                  .width('100%')
                  .height('100%')
                  .backgroundColor(Color.Transparent)
                  .hitTestBehavior(HitTestMode.None)
              }
              .tabBar(this.phoneViewSegmentTabBar())
            }
            .vertical(false)
            .scrollable(false)
            .barOverlap(true)
            .barBackgroundColor(Color.Transparent)
            .barBackgroundBlurStyle(BlurStyle.NONE)
            .barWidth('100%')
            .barHeight('100%')
            .divider(null)
            .width(226)
            .height(44)
            .clip(false)
            .expandSafeArea([], [])
            .backgroundColor(Color.Transparent)
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)

          Stack({ alignContent: Alignment.Center }) {
            if (this.phoneTab === 'disc') {
              this.discCoverView()
            } else if (this.phoneTab === 'lyrics') {
              this.lyricsPanelView()
            } else {
              this.chaptersAndPartsView()
            }
          }
          .width('100%')
          .layoutWeight(1)

          this.transportBlock()
        }
      }
      .width('100%')
      .height('100%')
      .padding({
        left: resolvePagePad(this.winWidthVp) + 4,
        right: resolvePagePad(this.winWidthVp) + 4,
        top: this.topInset + 10,
        bottom: Math.max(18, this.bottomInset + 14)
      })

      // bindContentCover 模态层正常由顶层 SubWindow Toast 覆盖；仅当主宿主降级为内联兜底时镜像渲染（inlineFallbackOnly = true 避免与主宿主争抢子窗），
      // 外层宿主必须显式设置 HitTestMode.None，否则 ArkUI 自定义组件外框会拦截下方所有播控按钮触控
      Row() {
        GlassToastHost({ inlineFallbackOnly: true })
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.None)

      // 独立 0x0 锚点承载队列 / 音质 / 倍速 / 定时 / 播放模式 / 加歌单半模态弹窗（同步联动原生液态玻璃与全局光感强度）
      Row()
        .width(0)
        .height(0)
        .bindSheet($$this.sheetOpen, this.actionSheetBuilder(), this.actionSheetOptions())
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Tokens.bg)
  }
}
