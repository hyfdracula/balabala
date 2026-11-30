import { fileIo } from '@kit.CoreFileKit';
import { HdsNavDestination } from '@kit.UIDesignKit';
import { AppCtx } from '../../common/AppCtx';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { AiFlowGlow } from '../../common/MotionWidgets';
import { SafeArea } from '../../common/SafeArea';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  ActiveContinuePayload,
  AiOutlinePart,
  AiSummaryItem,
  CommentItem,
  DanmakuItem,
  FavFolderItem,
  PlayerRouteParam,
  PlayStreamBundle,
  SponsorSegment,
  StoryRouteParam,
  SubtitleCue,
  UpSpaceRouteParam,
  VideoCardItem,
  VideoDetailModel,
  VideoNoteItem,
  VideoPagePart
} from '../../common/Types';
import { AiClientApi } from '../../core/api/AiClientApi';
import { BiliUserApi } from '../../core/api/BiliUserApi';
import { BiliVideoApi, qualityLabelOf } from '../../core/api/BiliVideoApi';
import { SponsorBlockApi } from '../../core/api/SponsorBlockApi';
import { DanmakuOverlay } from '../../core/danmaku/DanmakuOverlay';
import { BiliDanmakuApi } from '../../core/danmaku/DanmakuProto';
import { BiliHttp } from '../../core/net/BiliHttp';
import { NetUtil } from '../../core/net/NetUtil';
import { AvPlayerController } from '../../core/player/AvPlayerController';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { VideoCardView } from '../home/VideoCardView';

const SPEED_LIST: number[] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 3.0];

function buildPlayerPanelTabs(cfg: AppSettings): SegmentOption[] {
  const out: SegmentOption[] = [{ id: 'intro', label: '简介' }];
  const order: string[] = cfg.infoPanelTabs.length > 0 ? cfg.infoPanelTabs : ['comments', 'ai'];
  for (let i = 0; i < order.length; i++) {
    const id: string = order[i];
    if (id === 'comments') {
      out.push({ id: 'comments', label: '评论' });
    } else if (id === 'related') {
      out.push({ id: 'related', label: '推荐' });
    } else if (id === 'ai') {
      out.push({ id: 'ai', label: 'AI 总结' });
    }
  }
  return out;
}

/**
 * 旗舰原生播放页（AVPlayer DASH+MP4 / TaskPool+DisplaySync 弹幕 / 空降助手 / 画中画 / AI 总结 / 笔记）：
 * - 支持封面 geometryTransition 一镜到底、手势（双击暂停、长按 2x 倍速、横滑调进度、左滑亮度）；
 * - 面向小白设计清晰易懂的液态玻璃浮层（清晰度、倍速、发弹幕、记笔记、收藏夹）。
 */
@Component
export struct PlayerPage {
  @Consume('stack') stack: NavPathStack;
  @Prop param: PlayerRouteParam = {
    bvid: '', aid: 0, cid: 0, title: '', cover: '',
    ownerName: '', ownerMid: 0, ownerFace: '', duration: 0
  };

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

  // 播放状态
  @State private currentBvid: string = '';
  @State private currentCid: number = 0;
  @State private detail: VideoDetailModel | null = null;
  @State private related: VideoCardItem[] = [];
  @State private streamBundle: PlayStreamBundle | null = null;
  @State private currentQuality: number = 80;
  @State private isPlaying: boolean = false;
  @State private isBuffering: boolean = true;
  @State private firstFrameReady: boolean = false;
  @State private playError: string = '';
  @State private currentMs: number = 0;
  @State private durationMs: number = 0;
  @State private isDraggingSlider: boolean = false;
  @State private dragPreviewMs: number = 0;
  @State private playbackSpeed: number = 1.0;
  @State private longPressBoosting: boolean = false;
  @State private isFullscreen: boolean = false;
  @State private controlsVisible: boolean = true;
  @State private aspectMode: string = 'fit'; // 'fit' | 'fill' | 'stretch'
  @State private videoScale: number = 1.0;
  @State private videoPanX: number = 0;
  @State private videoPanY: number = 0;
  @State private gestureHudText: string = '';
  @State private dataSaverHold: boolean = false;
  @State private cellularConfirmHold: boolean = false;
  @State private panelTabs: SegmentOption[] = [
    { id: 'intro', label: '简介' },
    { id: 'comments', label: '评论' },
    { id: 'ai', label: 'AI 总结' }
  ];
  @State private tripleCharging: boolean = false;
  @State private smartGripLeft: boolean = false;
  @State private cachingOffline: boolean = false;

  // 弹幕与空降助手
  @State private danmakus: DanmakuItem[] = [];
  @State private danmakuOn: boolean = true;
  @State private danmakuSeekRev: number = 0;
  @State private danmakuOpacity: number = 0.85;
  @State private danmakuFontScale: number = 1.0;
  @State private danmakuArea: number = 0.5;
  @State private danmakuSpeed: number = 1.0;
  @State private sponsorSegments: SponsorSegment[] = [];
  @State private activeSponsorSeg: SponsorSegment | null = null;

  // 互动、评论、AI 总结与面板状态
  @State private activeTab: string = 'intro';
  @State private descExpanded: boolean = false;
  @State private liked: boolean = false;
  @State private coined: boolean = false;
  @State private faved: boolean = false;
  @State private likeCount: number = 0;
  @State private comments: CommentItem[] = [];
  @State private commentsLoading: boolean = false;
  @State private commentDraft: string = '';
  @State private subSheetOpen: boolean = false;
  @State private subRoot: CommentItem | null = null;
  @State private subReplies: CommentItem[] = [];

  @State private aiSummary: AiSummaryItem | null = null;
  @State private aiLoading: boolean = false;
  @State private aiError: string = '';

  @State private qualitySheetOpen: boolean = false;
  @State private speedSheetOpen: boolean = false;
  @State private dmSheetOpen: boolean = false;
  @State private dmDraft: string = '';
  @State private noteSheetOpen: boolean = false;
  @State private noteDraft: string = '';
  @State private favSheetOpen: boolean = false;
  @State private favFolders: FavFolderItem[] = [];

  private xController: XComponentController = new XComponentController();
  private avCtrl: AvPlayerController | null = null;
  private surfaceId: string = '';
  private hideCtrlTimer: number = -1;
  private lastHeartbeatSec: number = 0;
  private loadedDmSegments: Set<number> = new Set<number>();
  private speedBeforeBoost: number = 1.0;
  private gestureStartMs: number = 0;
  private brightnessVal: number = 0.6;
  private volumeVal: number = 0.85;
  private dragMode: string = ''; // 'seek' | 'brightness' | 'volume' | 'pan'
  private stageW: number = 390;
  private stageH: number = 220;
  private pinchBaseScale: number = 1.0;
  private panBaseX: number = 0;
  private panBaseY: number = 0;
  private tripleHoldInterval: number = -1;
  private tripleHoldCompleteTimer: number = -1;
  private bypassNetworkHold: boolean = false;

  aboutToAppear(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.currentQuality = NetUtil.isCellular() ? cfg.cellularQuality : cfg.wifiQuality;
    this.danmakuOn = cfg.danmakuOn;
    this.danmakuOpacity = cfg.danmakuOpacity;
    this.danmakuFontScale = cfg.danmakuFontScale;
    this.danmakuArea = cfg.danmakuArea;
    this.danmakuSpeed = cfg.danmakuSpeed;
    this.aspectMode = cfg.lockAspectRatio ? cfg.savedAspectRatio : 'fit';
    this.smartGripLeft = cfg.smartGripOn;
    this.panelTabs = buildPlayerPanelTabs(cfg);
    let initialTab: string = cfg.defaultVideoTab;
    let foundInitial: boolean = false;
    for (let i = 0; i < this.panelTabs.length; i++) {
      if (this.panelTabs[i].id === initialTab) {
        foundInitial = true;
        break;
      }
    }
    this.activeTab = foundInitial ? initialTab : 'intro';

    this.currentBvid = this.param.bvid;
    this.currentCid = this.param.cid;
    this.durationMs = this.param.duration * 1000;

    this.avCtrl = new AvPlayerController({
      onStateChange: (st: string) => {
        this.isPlaying = st === 'playing';
        if (st === 'playing') {
          this.firstFrameReady = true;
          this.isBuffering = false;
          this.playError = '';
          this.scheduleAutoHideControls();
        }
      },
      onTimeUpdate: (ms: number) => {
        if (!this.isDraggingSlider) {
          this.currentMs = ms;
        }
        this.onProgressTick(ms);
      },
      onDuration: (durMs: number) => {
        if (durMs > 0) {
          this.durationMs = durMs;
        }
      },
      onBuffering: (buf: boolean) => {
        this.isBuffering = buf;
      },
      onCompleted: () => {
        this.isPlaying = false;
        this.controlsVisible = true;
        if (this.isFullscreen && PrefsStore.settings().exitFullscreenOnComplete) {
          this.toggleFullscreen();
        }
        if (PrefsStore.settings().autoPlayNext && this.related.length > 0 && !this.param.isLive) {
          Toast.info('即将自动连播下一个视频');
          this.switchToVideo(this.related[0]);
        }
      },
      onError: (msg: string) => {
        this.isBuffering = false;
        this.playError = msg;
      },
      onStutterDowngrade: () => {
        this.tryDowngradeQualityOnStutter();
      }
    });

    void SafeArea.setKeepScreenOn(true);
    SafeArea.syncSystemBar(true, '#000000');
    if (PrefsStore.settings().bgPlay) {
      void this.avCtrl.enableBackgroundAudio(true);
    }
    this.scheduleAutoHideControls();
  }

  aboutToDisappear(): void {
    this.clearHideTimer();
    this.stopTripleCharge();
    AppStorage.setOrCreate('activeContinuePlay', undefined);
    if (this.currentBvid !== '' && this.currentMs > 2000) {
      PrefsStore.saveProgressSec(this.currentBvid, this.currentMs / 1000);
      AppStorage.setOrCreate('mineAssetsTick', Date.now());
      void BiliVideoApi.reportHeartbeat(this.currentBvid, this.currentCid, this.currentMs / 1000);
    }
    if (this.isFullscreen) {
      void SafeArea.setFullscreenPlayer(false);
    }
    void SafeArea.setKeepScreenOn(false);
    void SafeArea.setScreenBrightness(-1);
    SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg);
    if (this.avCtrl !== null) {
      void this.avCtrl.release();
      this.avCtrl = null;
    }
  }

  private tryDowngradeQualityOnStutter(): void {
    const ladder: number[] = [120, 116, 112, 80, 64, 32, 16];
    let nextQn: number = 0;
    for (let i = 0; i < ladder.length; i++) {
      if (ladder[i] < this.currentQuality) {
        nextQn = ladder[i];
        break;
      }
    }
    if (nextQn > 0 && this.currentBvid !== '') {
      Toast.info('检测到连续卡顿，已自动降至 ' + qualityLabelOf(nextQn));
      void this.switchQuality(nextQn);
    }
  }

  private startTripleCharge(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可长按点赞一键三连');
      return;
    }
    this.stopTripleCharge();
    this.tripleCharging = true;
    const hapticsOn: boolean = PrefsStore.settings().tripleHoldHaptics;
    if (hapticsOn) {
      Haptics.tick();
      this.tripleHoldInterval = setInterval(() => {
        if (this.tripleCharging) {
          Haptics.tick();
        }
      }, 130);
    }
    this.tripleHoldCompleteTimer = setTimeout(() => {
      this.stopTripleCharge();
      this.handleTriple();
    }, 1350);
  }

  private stopTripleCharge(): void {
    this.tripleCharging = false;
    if (this.tripleHoldInterval >= 0) {
      clearInterval(this.tripleHoldInterval);
      this.tripleHoldInterval = -1;
    }
    if (this.tripleHoldCompleteTimer >= 0) {
      clearTimeout(this.tripleHoldCompleteTimer);
      this.tripleHoldCompleteTimer = -1;
    }
  }

  private cycleAspectRatio(): void {
    const next: string = this.aspectMode === 'fit' ? 'fill' : (this.aspectMode === 'fill' ? 'stretch' : 'fit');
    this.aspectMode = next;
    this.videoScale = 1.0;
    this.videoPanX = 0;
    this.videoPanY = 0;
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.lockAspectRatio) {
      cfg.savedAspectRatio = next;
      PrefsStore.saveSettings(cfg);
    }
    Haptics.tick();
    Toast.info('画面比例：' + (next === 'fit' ? '适应' : (next === 'fill' ? '填充' : '拉伸')));
  }

  private aspectLabel(): string {
    if (this.aspectMode === 'fill') {
      return '填充';
    }
    if (this.aspectMode === 'stretch') {
      return '拉伸';
    }
    return '适应';
  }

  private clearHideTimer(): void {
    if (this.hideCtrlTimer >= 0) {
      clearTimeout(this.hideCtrlTimer);
      this.hideCtrlTimer = -1;
    }
  }

  private scheduleAutoHideControls(): void {
    this.clearHideTimer();
    this.hideCtrlTimer = setTimeout(() => {
      this.hideCtrlTimer = -1;
      if (this.isPlaying && !this.isDraggingSlider) {
        this.controlsVisible = false;
      }
    }, 3600);
  }

  private toggleControls(): void {
    this.controlsVisible = !this.controlsVisible;
    if (this.controlsVisible) {
      this.scheduleAutoHideControls();
    }
  }

  private async onSurfaceReady(sid: string): Promise<void> {
    this.surfaceId = sid;
    if (this.avCtrl !== null) {
      await this.avCtrl.init(sid);
    }
    if (this.param.isLive === true && this.param.roomId !== undefined && this.param.roomId > 0) {
      await this.startLivePlayback(this.param.roomId);
    } else if (this.currentBvid !== '') {
      await this.loadVideoSession(this.currentBvid, this.currentCid);
    }
  }

  private async startLivePlayback(roomId: number): Promise<void> {
    this.isBuffering = true;
    this.playError = '';
    const liveUrl: string = await BiliVideoApi.fetchLivePlayUrl(roomId, 150);
    if (liveUrl === '') {
      this.isBuffering = false;
      this.playError = '当前直播间未开播或流地址不可用';
      return;
    }
    if (this.avCtrl !== null) {
      this.avCtrl.setMetadata(this.param.title, this.param.ownerName, this.param.cover, 0);
      await this.avCtrl.loadDirectUrl(liveUrl, 0);
    }
  }

  private async loadVideoSession(bvid: string, preferredCid: number): Promise<void> {
    this.currentBvid = bvid;
    this.isBuffering = true;
    this.firstFrameReady = false;
    this.playError = '';
    this.danmakus = [];
    this.loadedDmSegments.clear();
    this.sponsorSegments = [];
    this.activeSponsorSeg = null;
    this.aiSummary = null;
    this.aiError = '';

    const detail: VideoDetailModel | null = await BiliVideoApi.fetchDetail(bvid);
    if (detail !== null) {
      this.detail = detail;
      this.likeCount = detail.likeCount;
      this.currentCid = preferredCid > 0 ? preferredCid : detail.cid;
      this.durationMs = detail.duration * 1000;
      PrefsStore.pushLocalHistory({
        id: 'lh_' + detail.bvid,
        bvid: detail.bvid,
        aid: detail.aid,
        cid: this.currentCid,
        title: detail.title,
        cover: detail.cover,
        ownerName: detail.ownerName,
        ownerMid: detail.ownerMid,
        ownerFace: detail.ownerFace,
        viewCount: detail.viewCount,
        danmakuCount: detail.danmakuCount,
        likeCount: detail.likeCount,
        duration: detail.duration,
        pubdate: detail.pubdate,
        tname: detail.tname,
        badgeText: '',
        isLive: false,
        roomId: 0,
        progressSec: PrefsStore.loadProgressSec(detail.bvid)
      });
      AppStorage.setOrCreate('mineAssetsTick', Date.now());
    } else if (preferredCid <= 0) {
      this.isBuffering = false;
      this.playError = '获取视频详情失败，请检查网络连接';
      return;
    }

    const activeCid: number = this.currentCid;
    const savedSec: number = PrefsStore.loadProgressSec(bvid);
    const paramStart: number = this.param.startMs !== undefined && this.param.startMs > 0 ? this.param.startMs : 0;
    const resumeMs: number = paramStart > 0
      ? paramStart
      : (savedSec > 5 && savedSec < ((this.durationMs / 1000) - 8) ? savedSec * 1000 : 0);

    const cfg: AppSettings = PrefsStore.settings();
    const isCell: boolean = NetUtil.isCellular();
    this.dataSaverHold = false;
    this.cellularConfirmHold = false;

    const relTask = BiliVideoApi.fetchRelated(bvid);
    const cmtOid: string = detail !== null ? String(detail.aid) : bvid;
    const cmtTask = BiliVideoApi.fetchComments(cmtOid, 1, 1, 2);

    void relTask.then((list: VideoCardItem[]) => {
      this.related = list;
    });
    this.commentsLoading = true;
    void cmtTask.then((list: CommentItem[]) => {
      this.comments = list;
      this.commentsLoading = false;
    });

    if (this.activeTab === 'ai' && cfg.aiSummaryOn && this.aiSummary === null) {
      void this.loadAiSummary();
    }

    // 省流量阅读模式 / 移动数据播放提醒拦截（评论、字幕与 AI 总结依然正常加载）
    if (isCell && !this.bypassNetworkHold) {
      if (cfg.dataSaverReadMode) {
        this.isBuffering = false;
        this.dataSaverHold = true;
        return;
      }
      if (cfg.cellularWarn) {
        this.isBuffering = false;
        this.cellularConfirmHold = true;
        return;
      }
    }

    // 并行拉取播放流、MP4 兜底直链、弹幕首片与 9 类空降助手片段
    const streamTask = BiliVideoApi.fetchPlayUrl(bvid, activeCid, this.currentQuality);
    const mp4FallbackTask = BiliVideoApi.fetchDirectMp4Url(bvid, activeCid, 64);

    const stream: PlayStreamBundle | null = await streamTask;
    const directMp4: string = await mp4FallbackTask;
    this.streamBundle = stream;

    if (this.avCtrl !== null) {
      const tTitle: string = detail !== null ? detail.title : this.param.title;
      const tAuthor: string = detail !== null ? detail.ownerName : this.param.ownerName;
      const tCover: string = detail !== null ? detail.cover : this.param.cover;
      this.avCtrl.setMetadata(tTitle, tAuthor, tCover, this.durationMs);

      if (stream !== null) {
        const picked = await this.avCtrl.playBundle(stream, this.currentQuality, directMp4, resumeMs, cfg.autoPlayOnEnter);
        if (picked !== null) {
          this.currentQuality = picked.id;
          // 若开启「Story 视频自动竖屏连刷」且检测到原生竖屏视频，自动跳转至竖屏连刷页
          if (cfg.storyAutoVertical && this.param.startMs === undefined && picked.height > picked.width * 1.15 && detail !== null) {
            const singleCard: VideoCardItem = {
              id: 'story_' + detail.bvid, bvid: detail.bvid, aid: detail.aid, cid: activeCid,
              title: detail.title, cover: detail.cover, ownerName: detail.ownerName,
              ownerMid: detail.ownerMid, ownerFace: detail.ownerFace, viewCount: detail.viewCount,
              danmakuCount: detail.danmakuCount, likeCount: detail.likeCount, duration: detail.duration,
              pubdate: detail.pubdate, tname: detail.tname, badgeText: '竖屏', isLive: false, roomId: 0, progressSec: 0
            };
            const sp: StoryRouteParam = { initialItems: [singleCard], startIndex: 0 };
            this.stack.replacePathByName('story', sp);
            return;
          }
        }
      } else if (directMp4 !== '') {
        await this.avCtrl.loadDirectUrl(directMp4, resumeMs);
      } else {
        this.isBuffering = false;
        this.playError = '未能解析到可播放地址';
      }
    }

    void this.loadDanmakuSegment(activeCid, 1);
    if (cfg.sponsorBlockOn) {
      void SponsorBlockApi.fetchSegments(bvid, activeCid, cfg.sponsorActions).then((segs: SponsorSegment[]) => {
        this.sponsorSegments = segs;
      });
    }
  }

  private async loadDanmakuSegment(cid: number, segIdx: number): Promise<void> {
    if (cid <= 0 || this.loadedDmSegments.has(segIdx)) {
      return;
    }
    this.loadedDmSegments.add(segIdx);
    const segList: DanmakuItem[] = await BiliDanmakuApi.fetchSegment(cid, segIdx);
    if (segList.length > 0 && cid === this.currentCid) {
      const merged: DanmakuItem[] = this.danmakus.concat(segList);
      merged.sort((a: DanmakuItem, b: DanmakuItem) => a.progressMs - b.progressMs);
      this.danmakus = merged;
    }
  }

  private onProgressTick(ms: number): void {
    const sec: number = ms / 1000;
    // 动态预加载下一段 6 分钟弹幕分片
    const segIdx: number = Math.floor(sec / 360) + 1;
    if (!this.loadedDmSegments.has(segIdx) && this.currentCid > 0) {
      void this.loadDanmakuSegment(this.currentCid, segIdx);
    }

    // 每 12 秒保存一次断点进度并上报云端心跳
    if (Math.abs(sec - this.lastHeartbeatSec) >= 12) {
      this.lastHeartbeatSec = sec;
      if (this.currentBvid !== '') {
        PrefsStore.saveProgressSec(this.currentBvid, sec);
        void BiliVideoApi.reportHeartbeat(this.currentBvid, this.currentCid, sec);
      }
    }

    // 同步当前播放上下文至鸿蒙应用接续（Continuation）状态
    if (this.currentBvid !== '') {
      const cont: ActiveContinuePayload = {
        bvid: this.currentBvid,
        aid: this.detail !== null ? this.detail.aid : this.param.aid,
        cid: this.currentCid,
        title: this.detail !== null ? this.detail.title : this.param.title,
        cover: this.detail !== null ? this.detail.cover : this.param.cover,
        ownerName: this.detail !== null ? this.detail.ownerName : this.param.ownerName,
        ownerMid: this.detail !== null ? this.detail.ownerMid : this.param.ownerMid,
        ownerFace: this.detail !== null ? this.detail.ownerFace : this.param.ownerFace,
        duration: Math.floor(this.durationMs / 1000),
        progressMs: ms
      };
      AppStorage.setOrCreate('activeContinuePlay', cont);
    }

    // 空降助手 9 类独立策略检测（auto / manual / bar / off）
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.sponsorBlockOn && this.sponsorSegments.length > 0) {
      let hit: SponsorSegment | null = null;
      let hitAction: string = 'off';
      for (let i = 0; i < this.sponsorSegments.length; i++) {
        const s: SponsorSegment = this.sponsorSegments[i];
        const act: string = cfg.sponsorActions[s.category] ?? 'manual';
        if (act === 'off' || act === 'bar') {
          continue;
        }
        if (sec >= s.startSec && sec < s.endSec - 0.8) {
          hit = s;
          hitAction = act;
          break;
        }
      }
      if (hit !== null && hitAction === 'auto' && !hit.skipped) {
        hit.skipped = true;
        this.activeSponsorSeg = null;
        this.seekAndSync(hit.endSec * 1000);
        Haptics.soft();
        Toast.info('空降助手已跳过：' + hit.label);
      } else if (hit !== null && hitAction === 'manual' && !hit.skipped) {
        this.activeSponsorSeg = hit;
      } else {
        this.activeSponsorSeg = null;
      }
    }
  }

  private seekAndSync(targetMs: number): void {
    const clamped: number = Math.max(0, Math.min(this.durationMs > 0 ? this.durationMs : targetMs, targetMs));
    this.currentMs = clamped;
    this.danmakuSeekRev += 1;
    if (this.avCtrl !== null) {
      this.avCtrl.seekTo(clamped);
    }
  }

  private switchToVideo(item: VideoCardItem): void {
    this.liked = false;
    this.coined = false;
    this.faved = false;
    this.activeTab = 'intro';
    void this.loadVideoSession(item.bvid, item.cid);
  }

  private switchPart(part: VideoPagePart): void {
    if (part.cid === this.currentCid) {
      return;
    }
    Haptics.tick();
    void this.loadVideoSession(this.currentBvid, part.cid);
  }

  private async switchQuality(qn: number): Promise<void> {
    this.qualitySheetOpen = false;
    if (qn === this.currentQuality) {
      return;
    }
    Haptics.tick();
    this.currentQuality = qn;
    const pos: number = this.currentMs;
    const stream: PlayStreamBundle | null = await BiliVideoApi.fetchPlayUrl(this.currentBvid, this.currentCid, qn);
    const directMp4: string = await BiliVideoApi.fetchDirectMp4Url(this.currentBvid, this.currentCid, Math.min(qn, 80));
    this.streamBundle = stream;
    if (stream !== null && this.avCtrl !== null) {
      await this.avCtrl.playBundle(stream, qn, directMp4, pos);
      Toast.ok('已切换至 ' + qualityLabelOf(qn));
    }
  }

  private applySpeed(sp: number): void {
    this.speedSheetOpen = false;
    this.playbackSpeed = sp;
    Haptics.tick();
    if (this.avCtrl !== null) {
      this.avCtrl.setSpeed(sp);
    }
    Toast.info('倍速 ' + sp + 'x');
  }

  private toggleFullscreen(): void {
    this.isFullscreen = !this.isFullscreen;
    if (!this.isFullscreen) {
      this.videoScale = 1.0;
      this.videoPanX = 0;
      this.videoPanY = 0;
    }
    Haptics.soft();
    void SafeArea.setFullscreenPlayer(this.isFullscreen);
    this.scheduleAutoHideControls();
  }

  private handleBackAction(): void {
    Haptics.soft();
    if (this.isFullscreen) {
      this.toggleFullscreen();
      return;
    }
    if (PrefsStore.settings().autoPip && this.isPlaying) {
      this.triggerPiP();
    }
    this.stack.pop();
  }

  private triggerPiP(): void {
    Haptics.tap();
    if (this.avCtrl === null) {
      return;
    }
    void this.avCtrl.startPiP(this.xController, 'balabala_nav_root').then((ok: boolean) => {
      if (!ok) {
        Toast.info('当前设备暂不支持系统画中画');
      }
    });
  }

  private async loadAiSummary(): Promise<void> {
    if (this.aiLoading || this.currentBvid === '') {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (!cfg.aiSummaryOn) {
      this.aiError = 'AI 总结已在设置中关闭，前往「设置 → AI 总结」即可重新开启';
      return;
    }
    this.aiLoading = true;
    this.aiError = '';
    const d: VideoDetailModel | null = this.detail;
    const title: string = d !== null ? d.title : this.param.title;
    const desc: string = d !== null ? d.desc : '';
    const cover: string = d !== null ? d.cover : this.param.cover;
    let res: AiSummaryItem | null = null;

    // 1. 若用户配置了自定义模型 API Key，优先拉取 B 站字幕并调用自配模型生成高质量章节总结
    if (cfg.aiApiKey.trim() !== '' && cfg.aiBaseUrl.trim() !== '' && cfg.aiModel.trim() !== '') {
      const cues: SubtitleCue[] = await AiClientApi.fetchBiliSubtitles(this.currentBvid, this.currentCid);
      res = await AiClientApi.generateCustomSummary(cfg, this.currentBvid, title, desc, cover, cues);
    }

    // 2. 兜底或未配置 Key 时，免费直取 B 站官方 AI 视频总结
    if (res === null) {
      res = await BiliVideoApi.fetchBiliAiSummary(
        this.currentBvid,
        this.currentCid,
        d !== null ? d.ownerMid : this.param.ownerMid,
        title,
        cover
      );
    }

    this.aiLoading = false;
    if (res !== null) {
      this.aiSummary = res;
      PrefsStore.saveAiSummary(res);
      Haptics.success();
    } else {
      this.aiError = cfg.aiApiKey.trim() !== ''
        ? '自定义 AI 模型调用失败或无返回，请前往「设置 → AI 总结」检查接口与密钥'
        : '该视频暂无 B 站官方 AI 总结；可在「设置 → AI 总结」填入 DeepSeek / 百炼 / 硅基流动等密钥解锁全视频总结';
    }
  }

  private async handleOfflineCache(): Promise<void> {
    if (this.cachingOffline || this.currentBvid === '' || this.currentCid <= 0) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.wifiOnlyDownload && NetUtil.isCellular()) {
      Haptics.warn();
      Toast.err('当前已开启「仅 Wi-Fi 下载」，请连接 Wi-Fi 后缓存');
      return;
    }
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      return;
    }
    this.cachingOffline = true;
    Haptics.tap();
    const qn: number = cfg.defaultCacheQuality > 0 ? cfg.defaultCacheQuality : Math.min(80, this.currentQuality);
    Toast.info('开始缓存 ' + qualityLabelOf(qn).split(' ')[0] + ' 至本机...');
    try {
      const mp4Url: string = await BiliVideoApi.fetchDirectMp4Url(this.currentBvid, this.currentCid, qn);
      if (mp4Url === '') {
        Toast.err('未能获取可离线缓存的视频流');
        this.cachingOffline = false;
        return;
      }
      const bytesRes = await BiliHttp.getBytes(mp4Url);
      if (!bytesRes.ok || bytesRes.data === null || bytesRes.data.byteLength <= 0) {
        Toast.err('视频流下载失败');
        this.cachingOffline = false;
        return;
      }
      const dir: string = ctx.filesDir + '/offline';
      try {
        fileIo.mkdirSync(dir);
      } catch (_e) {
      }
      const outPath: string = dir + '/' + this.currentBvid + '_' + this.currentCid + '.mp4';
      const fd = fileIo.openSync(outPath, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(fd.fd, bytesRes.data);
      fileIo.closeSync(fd.fd);

      const d: VideoDetailModel | null = this.detail;
      PrefsStore.saveOfflineCache({
        bvid: this.currentBvid,
        cid: this.currentCid,
        title: d !== null ? d.title : this.param.title,
        cover: d !== null ? d.cover : this.param.cover,
        ownerName: d !== null ? d.ownerName : this.param.ownerName,
        qualityLabel: qualityLabelOf(qn).split(' ')[0],
        filePath: outPath,
        sizeBytes: bytesRes.data.byteLength,
        durationSec: Math.floor(this.durationMs / 1000),
        createdAt: Date.now()
      });
      AppStorage.setOrCreate('mineAssetsTick', Date.now());
      Haptics.success();
      Toast.ok('已缓存至「我的 → 离线缓存」（' + Format.bytes(bytesRes.data.byteLength) + '）');
    } catch (_e) {
      Toast.err('写入本机缓存失败');
    }
    this.cachingOffline = false;
  }

  private handleLike(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点赞互动');
      return;
    }
    const next: boolean = !this.liked;
    if (next && PrefsStore.settings().likeHaptics) {
      Haptics.confirm();
    }
    void BiliVideoApi.likeVideo(this.currentBvid, next).then((ok: boolean) => {
      if (ok) {
        this.liked = next;
        this.likeCount = Math.max(0, this.likeCount + (next ? 1 : -1));
        if (next) {
          Toast.ok('点赞成功');
        }
      } else {
        Toast.err('点赞失败');
      }
    });
  }

  private handleCoin(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可投币');
      return;
    }
    Haptics.confirm();
    void BiliVideoApi.coinVideo(this.currentBvid, 1).then((ok: boolean) => {
      if (ok) {
        this.coined = true;
        this.liked = true;
        Haptics.success();
        Toast.ok('投币 +1 成功');
      } else {
        Toast.err('投币失败（可能已投满）');
      }
    });
  }

  private handleTriple(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可一键三连');
      return;
    }
    Haptics.confirm();
    void BiliVideoApi.tripleVideo(this.currentBvid).then((ok: boolean) => {
      if (ok) {
        this.liked = true;
        this.coined = true;
        this.faved = true;
        Haptics.success();
        Toast.ok('一键三连成功！');
      } else {
        Toast.err('三连失败，请稍后再试');
      }
    });
  }

  private openFavSheet(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可收藏到收藏夹');
      return;
    }
    Haptics.tap();
    this.favSheetOpen = true;
    const mid: number = BiliHttp.cookieMid();
    if (mid > 0) {
      void BiliUserApi.fetchFavFoldersWithFirstCovers(mid).then((list: FavFolderItem[]) => {
        this.favFolders = list;
      });
    }
  }

  private saveNoteNow(): void {
    const txt: string = this.noteDraft.trim();
    if (txt === '') {
      return;
    }
    const note: VideoNoteItem = {
      id: 'note_' + Date.now(),
      bvid: this.currentBvid,
      title: this.detail !== null ? this.detail.title : this.param.title,
      cover: this.detail !== null ? this.detail.cover : this.param.cover,
      timestampSec: Math.floor(this.currentMs / 1000),
      content: txt,
      updatedAt: Date.now()
    };
    PrefsStore.saveNote(note);
    this.noteDraft = '';
    this.noteSheetOpen = false;
    Haptics.success();
    Toast.ok('笔记已保存至「我的 → 视频笔记」');
  }

  private sendDanmakuNow(): void {
    const txt: string = this.dmDraft.trim();
    if (txt === '') {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可发送弹幕');
      return;
    }
    Haptics.confirm();
    void BiliDanmakuApi.sendDanmaku(this.currentBvid, this.currentCid, txt, this.currentMs).then((ok: boolean) => {
      if (ok) {
        const localDm: DanmakuItem = {
          id: 'self_' + Date.now(),
          progressMs: this.currentMs + 80,
          mode: 1,
          fontSize: 25,
          colorHex: '#FFFFFF',
          content: txt,
          weight: 10
        };
        const next: DanmakuItem[] = this.danmakus.concat([localDm]);
        next.sort((a: DanmakuItem, b: DanmakuItem) => a.progressMs - b.progressMs);
        this.danmakus = next;
        this.dmDraft = '';
        this.dmSheetOpen = false;
        Toast.ok('弹幕发射成功');
      } else {
        Toast.err('发送弹幕失败');
      }
    });
  }

  private submitComment(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可发表评论');
      return;
    }
    const oid: string = this.detail !== null ? String(this.detail.aid) : this.currentBvid;
    const msg: string = this.commentDraft.trim();
    if (msg === '') {
      return;
    }
    Haptics.confirm();
    void BiliVideoApi.postComment(oid, 1, msg).then((ok: boolean) => {
      if (ok) {
        this.commentDraft = '';
        Toast.ok('评论已发表');
        void BiliVideoApi.fetchComments(oid, 1, 1, 2).then((list: CommentItem[]) => {
          this.comments = list;
        });
      } else {
        Toast.err('发表评论失败');
      }
    });
  }

  private openSubReplies(c: CommentItem): void {
    Haptics.tap();
    this.subRoot = c;
    this.subReplies = c.subReplies;
    this.subSheetOpen = true;
    void BiliVideoApi.fetchSubComments(c.oid, c.type, c.rpid, 1).then((list: CommentItem[]) => {
      if (list.length > 0) {
        this.subReplies = list;
      }
    });
  }

  @Builder
  qualitySheet() {
    Column({ space: 8 }) {
      Text('选择画质清晰度')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')
        .padding({ bottom: 4 })

      ForEach(
        this.streamBundle !== null && this.streamBundle.acceptQuality.length > 0
          ? this.streamBundle.acceptQuality
          : [80, 64, 32, 16],
        (qn: number) => {
          Row() {
            Text(qualityLabelOf(qn))
              .fontSize(Tokens.fsBody)
              .fontWeight(this.currentQuality === qn ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.currentQuality === qn ? Tokens.accent : Tokens.fg)
            Blank()
            if (this.currentQuality === qn) {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(16)
                .fontColor([Tokens.accent])
            }
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 12, bottom: 12 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.currentQuality === qn ? Tokens.accentSoft : Tokens.surface2)
          .onClick(() => {
            void this.switchQuality(qn);
          })
        },
        (qn: number) => String(qn)
      )
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 24 })
  }

  @Builder
  speedSheet() {
    Column({ space: 10 }) {
      Text('播放倍速')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')

      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(SPEED_LIST, (sp: number) => {
          Text(sp + 'x')
            .fontSize(Tokens.fsBody)
            .fontWeight(this.playbackSpeed === sp ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.playbackSpeed === sp ? Tokens.accentInk : Tokens.fg)
            .padding({ left: 18, right: 18, top: 10, bottom: 10 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.playbackSpeed === sp ? Tokens.accent : Tokens.surface2)
            .margin({ right: 8, bottom: 8 })
            .onClick(() => {
              this.applySpeed(sp);
            })
        }, (sp: number) => String(sp))
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 24 })
  }

  @Builder
  noteSheet() {
    Column({ space: 12 }) {
      Row() {
        Text('记一条视频笔记')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        Text('当前时间 ' + Format.durationMs(this.currentMs))
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.accent)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accentSoft)
      }
      .width('100%')

      TextArea({ text: this.noteDraft, placeholder: '记录这一刻的重点、灵感或书签...' })
        .width('100%')
        .height(100)
        .fontSize(Tokens.fsBody)
        .fontColor(Tokens.fg)
        .placeholderColor(Tokens.dim2)
        .backgroundColor(Tokens.surface2)
        .borderRadius(Tokens.rMd)
        .onChange((v: string) => {
          this.noteDraft = v;
        })

      Text('保存笔记')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.accentInk)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 12, bottom: 12 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.accent)
        .onClick(() => {
          this.saveNoteNow();
        })
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 24 })
  }

  @Builder
  dmComposeSheet() {
    Column({ space: 12 }) {
      Row() {
        Text('发射弹幕')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        Toggle({ type: ToggleType.Switch, isOn: this.danmakuOn })
          .selectedColor(Tokens.accent)
          .onChange((on: boolean) => {
            Haptics.toggle(on);
            this.danmakuOn = on;
            const cfg: AppSettings = PrefsStore.settings();
            cfg.danmakuOn = on;
            PrefsStore.saveSettings(cfg);
          })
      }
      .width('100%')

      Row({ space: 8 }) {
        TextInput({ text: this.dmDraft, placeholder: '发条友善的弹幕见证当下...' })
          .layoutWeight(1)
          .height(40)
          .fontSize(Tokens.fsBody)
          .fontColor(Tokens.fg)
          .placeholderColor(Tokens.dim2)
          .backgroundColor(Tokens.surface2)
          .borderRadius(Tokens.rPill)
          .padding({ left: 14, right: 14 })
          .onChange((v: string) => {
            this.dmDraft = v;
          })
          .onSubmit(() => {
            this.sendDanmakuNow();
          })
        Text('发射')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 16, right: 16, top: 10, bottom: 10 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .onClick(() => {
            this.sendDanmakuNow();
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 24 })
  }

  @Builder
  favPickSheet() {
    Column({ space: 10 }) {
      Text('收藏到收藏夹')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')

      ForEach(this.favFolders, (f: FavFolderItem) => {
        Row({ space: 10 }) {
          if (f.cover !== '') {
            Image(f.cover)
              .width(56)
              .height(36)
              .borderRadius(6)
              .objectFit(ImageFit.Cover)
          }
          Column({ space: 2 }) {
            Text(f.title)
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
            Text(f.mediaCount + ' 个内容')
              .fontSize(11)
              .fontColor(Tokens.dim2)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Text('加入')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
        }
        .width('100%')
        .padding(10)
        .borderRadius(Tokens.rMd)
        .backgroundColor(Tokens.surface2)
        .onClick(() => {
          const aid: number = this.detail !== null ? this.detail.aid : this.param.aid;
          void BiliVideoApi.favoriteVideo(aid, f.id, false).then((ok: boolean) => {
            this.favSheetOpen = false;
            if (ok) {
              this.faved = true;
              Haptics.success();
              Toast.ok('已收藏至「' + f.title + '」');
            } else {
              Toast.err('收藏失败');
            }
          });
        })
      }, (f: FavFolderItem) => String(f.id))
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 24 })
  }

  @Builder
  subReplySheet() {
    Column({ space: 10 }) {
      Text('楼中楼回复')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')
        .padding({ left: 16, right: 16, top: 6 })

      List({ space: 10 }) {
        ForEach(this.subReplies, (c: CommentItem) => {
          ListItem() {
            Row({ space: 10 }) {
              Image(c.avatar)
                .width(32)
                .height(32)
                .borderRadius(16)
                .objectFit(ImageFit.Cover)
              Column({ space: 4 }) {
                Text(c.uname)
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.dim)
                Text(c.content)
                  .fontSize(Tokens.fsBody)
                  .fontColor(Tokens.fg)
                  .lineHeight(20)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)
            }
            .width('100%')
            .padding({ left: 16, right: 16, top: 4, bottom: 4 })
            .alignItems(VerticalAlign.Top)
          }
        }, (c: CommentItem) => c.rpid)
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
  }

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Column() {
        // 状态栏黑色顶衬（竖屏视频上方留出安全区）
        if (!this.isFullscreen) {
          Row()
            .width('100%')
            .height(this.topInset)
            .backgroundColor('#000000')
        }

        // 1. 顶部原生视频舞台（XComponent + DanmakuOverlay + 全自定义手势 + 液态玻璃控条）
        Stack({ alignContent: Alignment.Center }) {
          XComponent({
            id: 'balabala_video_surface',
            type: XComponentType.SURFACE,
            controller: this.xController
          })
            .width(this.aspectMode === 'fill' ? '122%' : '100%')
            .height(this.aspectMode === 'fill' ? '122%' : '100%')
            .scale({ x: this.videoScale, y: this.videoScale })
            .translate({ x: this.videoPanX, y: this.videoPanY })
            .onLoad(() => {
              const sid: string = this.xController.getXComponentSurfaceId();
              void this.onSurfaceReady(sid);
            })

          // 首帧前封面占位（与列表卡片一镜到底衔接）
          if (!this.firstFrameReady) {
            Image(this.detail !== null && this.detail.cover !== '' ? this.detail.cover : this.param.cover)
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Cover)
              .geometryTransition(Motion.geoId(this.param.geoId ?? ('v_' + this.param.bvid)), { follow: false })
          }

          // 原生 60/120Hz 弹幕画布层
          DanmakuOverlay({
            items: this.danmakus,
            isPlaying: this.isPlaying,
            dmEnabled: this.danmakuOn && this.param.isLive !== true && !this.dataSaverHold,
            seekRevision: this.danmakuSeekRev,
            currentMs: this.currentMs,
            playbackSpeed: this.playbackSpeed,
            opacityLevel: this.danmakuOpacity,
            fontScale: this.danmakuFontScale,
            displayArea: this.danmakuArea,
            speedScale: this.danmakuSpeed
          })
            .width('100%')
            .height('100%')

          // 全自定义手势交互层（双击方案、横滑时长+防误触角落、左亮右音、长按自定义倍速/延迟、双指缩放平移）
          Row()
            .width('100%')
            .height('100%')
            .gesture(
              GestureGroup(GestureMode.Parallel,
                GestureGroup(GestureMode.Exclusive,
                  TapGesture({ count: 2 })
                    .onAction((e: GestureEvent) => {
                      const cfg: AppSettings = PrefsStore.settings();
                      if (this.param.isLive === true || cfg.doubleTapAction === 'none') {
                        return;
                      }
                      Haptics.tap();
                      if (cfg.doubleTapAction === 'seek_10' && this.durationMs > 0) {
                        const tapX: number = e.fingerList.length > 0 ? e.fingerList[0].localX : (this.stageW * 0.5);
                        if (tapX < this.stageW * 0.33) {
                          this.seekAndSync(this.currentMs - 10000);
                          Toast.info('快退 10 秒');
                          return;
                        } else if (tapX > this.stageW * 0.67) {
                          this.seekAndSync(this.currentMs + 10000);
                          Toast.info('快进 10 秒');
                          return;
                        }
                      }
                      if (this.avCtrl !== null) {
                        this.avCtrl.togglePlayPause();
                      }
                      this.controlsVisible = true;
                      this.scheduleAutoHideControls();
                    }),
                  TapGesture({ count: 1 })
                    .onAction(() => {
                      this.toggleControls();
                    }),
                  LongPressGesture({ repeat: false, duration: PrefsStore.settings().longPressDelayMs })
                    .onAction(() => {
                      const cfg: AppSettings = PrefsStore.settings();
                      if (!cfg.longPressBoostOn || !this.isPlaying || this.param.isLive === true) {
                        return;
                      }
                      Haptics.long();
                      this.speedBeforeBoost = this.playbackSpeed;
                      this.longPressBoosting = true;
                      this.playbackSpeed = cfg.longPressSpeed;
                      if (this.avCtrl !== null) {
                        this.avCtrl.setSpeed(cfg.longPressSpeed);
                      }
                    })
                    .onActionEnd(() => {
                      if (this.longPressBoosting) {
                        this.longPressBoosting = false;
                        this.playbackSpeed = this.speedBeforeBoost;
                        if (this.avCtrl !== null) {
                          this.avCtrl.setSpeed(this.speedBeforeBoost);
                        }
                      }
                    }),
                  PanGesture({ direction: PanDirection.All, distance: 12 })
                    .onActionStart((e: GestureEvent) => {
                      const cfg: AppSettings = PrefsStore.settings();
                      const startX: number = e.fingerList.length > 0 ? e.fingerList[0].localX : (this.stageW * 0.5);
                      const startY: number = e.fingerList.length > 0 ? e.fingerList[0].localY : (this.stageH * 0.5);
                      // 若处于缩放状态，单指拖动直接平移画面
                      if (this.videoScale > 1.05 && cfg.pinchZoomOn) {
                        this.dragMode = 'pan';
                        this.panBaseX = this.videoPanX;
                        this.panBaseY = this.videoPanY;
                        return;
                      }
                      // 角落防误触（上下左右 10% 边缘起手不触发）
                      if (startX < this.stageW * 0.08 || startX > this.stageW * 0.92 ||
                        startY < this.stageH * 0.1 || startY > this.stageH * 0.9) {
                        this.dragMode = '';
                        return;
                      }
                      this.gestureStartMs = this.currentMs;
                      if (Math.abs(e.offsetX) >= Math.abs(e.offsetY)) {
                        if (cfg.slideSeekOn && this.param.isLive !== true && this.durationMs > 0) {
                          this.dragMode = 'seek';
                          this.isDraggingSlider = true;
                          this.dragPreviewMs = this.currentMs;
                        } else {
                          this.dragMode = '';
                        }
                      } else {
                        if (cfg.verticalGestureMode === 'off') {
                          this.dragMode = '';
                          return;
                        }
                        const isLeft: boolean = startX < this.stageW * 0.5;
                        const wantBright: boolean = cfg.verticalGestureMode === 'left_bright_right_vol' ? isLeft : !isLeft;
                        if (wantBright && cfg.leftSlideBrightness) {
                          this.dragMode = 'brightness';
                        } else if (!wantBright && cfg.rightSlideVolume) {
                          this.dragMode = 'volume';
                        } else {
                          this.dragMode = '';
                        }
                      }
                    })
                    .onActionUpdate((e: GestureEvent) => {
                      if (this.dragMode === 'pan') {
                        const maxPan: number = Math.max(40, (this.videoScale - 1) * this.stageW * 0.45);
                        this.videoPanX = Math.max(-maxPan, Math.min(maxPan, this.panBaseX + e.offsetX));
                        this.videoPanY = Math.max(-maxPan, Math.min(maxPan, this.panBaseY + e.offsetY));
                      } else if (this.dragMode === 'seek' && this.durationMs > 0) {
                        const rangeCfg: string = PrefsStore.settings().slideSeekRange;
                        const spanMs: number = rangeCfg === '60' ? 60000
                          : (rangeCfg === '90' ? 90000 : (rangeCfg === '180' ? 180000 : this.durationMs));
                        const deltaMs: number = (e.offsetX / Math.max(200, this.stageW)) * spanMs;
                        this.dragPreviewMs = Math.max(0, Math.min(this.durationMs, this.gestureStartMs + deltaMs));
                      } else if (this.dragMode === 'brightness') {
                        this.brightnessVal = Math.max(0.05, Math.min(1.0, this.brightnessVal - e.offsetY * 0.002));
                        void SafeArea.setScreenBrightness(this.brightnessVal);
                        this.gestureHudText = '亮度 ' + Math.round(this.brightnessVal * 100) + '%';
                      } else if (this.dragMode === 'volume') {
                        this.volumeVal = Math.max(0.0, Math.min(1.0, this.volumeVal - e.offsetY * 0.002));
                        if (this.avCtrl !== null) {
                          this.avCtrl.setVolume(this.volumeVal);
                        }
                        this.gestureHudText = '音量 ' + Math.round(this.volumeVal * 100) + '%';
                      }
                    })
                    .onActionEnd(() => {
                      if (this.dragMode === 'seek' && this.isDraggingSlider) {
                        this.isDraggingSlider = false;
                        this.seekAndSync(this.dragPreviewMs);
                      }
                      this.dragMode = '';
                      this.gestureHudText = '';
                    })
                ),
                PinchGesture({ fingers: 2 })
                  .onActionStart(() => {
                    this.pinchBaseScale = this.videoScale;
                  })
                  .onActionUpdate((e: GestureEvent) => {
                    if (!PrefsStore.settings().pinchZoomOn) {
                      return;
                    }
                    const nextS: number = Math.max(1.0, Math.min(4.0, this.pinchBaseScale * e.scale));
                    this.videoScale = nextS;
                    if (nextS <= 1.02) {
                      this.videoPanX = 0;
                      this.videoPanY = 0;
                    }
                  })
              )
            )

          // 省流阅读模式 / 移动数据确认拦截层
          if (this.dataSaverHold || this.cellularConfirmHold) {
            Column({ space: 10 }) {
              Text(this.dataSaverHold ? '省流阅读模式已生效' : '当前处于移动数据网络')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFFFFF')
              Text(this.dataSaverHold
                ? '暂不加载视频与弹幕，下方评论与 AI 总结可正常浏览'
                : '继续播放将消耗移动流量（已按流量默认画质准备）')
                .fontSize(Tokens.fsCaption)
                .fontColor('#D9FFFFFF')
                .textAlign(TextAlign.Center)
                .padding({ left: 16, right: 16 })
              Text('继续加载并播放')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .padding({ left: 18, right: 18, top: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accent)
                .onClick(() => {
                  Haptics.tap();
                  this.bypassNetworkHold = true;
                  this.dataSaverHold = false;
                  this.cellularConfirmHold = false;
                  void this.loadVideoSession(this.currentBvid, this.currentCid);
                })
            }
            .padding(16)
            .borderRadius(Tokens.rCard)
            .backgroundColor('#BF000000')
          }

          // 暂停时的中央大播放按钮（受「手势操控 → 中央播放按钮」控制）
          if (!this.isPlaying && !this.isBuffering && this.playError === '' &&
            !this.dataSaverHold && !this.cellularConfirmHold && PrefsStore.settings().centerPlayBtn) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.play_fill'))
                .fontSize(30)
                .fontColor(['#F2FFFFFF'])
            }
            .width(62)
            .height(62)
            .borderRadius(31)
            .backgroundColor('#73000000')
            .border({ width: 1, color: '#40FFFFFF' })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
            .onClick(() => {
              Haptics.tap();
              if (this.avCtrl !== null) {
                this.avCtrl.togglePlayPause();
              }
            })
          }

          // 加载中 / 播放报错 / 长按倍速 / 亮度音量 HUD / 拖拽预览状态浮层
          if (this.isBuffering && this.playError === '' && !this.dataSaverHold && !this.cellularConfirmHold) {
            LoadingProgress().width(36).height(36).color('#FFFFFF')
          }

          if (this.playError !== '') {
            Column({ space: 8 }) {
              Text(this.playError)
                .fontSize(Tokens.fsCaption)
                .fontColor('#FFFFFF')
                .textAlign(TextAlign.Center)
                .padding({ left: 16, right: 16 })
              Text('重试播放')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .padding({ left: 16, right: 16, top: 7, bottom: 7 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accent)
                .onClick(() => {
                  Haptics.tap();
                  if (this.param.isLive === true && this.param.roomId !== undefined) {
                    void this.startLivePlayback(this.param.roomId);
                  } else {
                    void this.loadVideoSession(this.currentBvid, this.currentCid);
                  }
                })
            }
            .padding(14)
            .borderRadius(Tokens.rCard)
            .backgroundColor('#B3000000')
          }

          if (this.longPressBoosting) {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.forward_end_fill'))
                .fontSize(14)
                .fontColor(['#FFFFFF'])
              Text(this.playbackSpeed + 'x 倍速播放中')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
            }
            .padding({ left: 14, right: 14, top: 7, bottom: 7 })
            .borderRadius(Tokens.rPill)
            .backgroundColor('#B3000000')
            .position({ x: '34%', y: 18 })
          }

          if (this.gestureHudText !== '') {
            Text(this.gestureHudText)
              .fontSize(Tokens.fsSub)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .padding({ left: 16, right: 16, top: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor('#B8000000')
          }

          if (this.isDraggingSlider) {
            Text(Format.durationMs(this.dragPreviewMs) + ' / ' + Format.durationMs(this.durationMs))
              .fontSize(Tokens.fsSub)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .padding({ left: 16, right: 16, top: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor('#B8000000')
          }

          // PiliPlus 双指缩放还原按钮（或任意缩放超过 1.05x 时可一键复位）
          if (this.videoScale > 1.05 && PrefsStore.settings().pinchZoomMode === 'piliplus') {
            Text('还原 1.0x')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor('#B3000000')
              .position({ x: '40%', y: 18 })
              .onClick(() => {
                Haptics.soft();
                this.videoScale = 1.0;
                this.videoPanX = 0;
                this.videoPanY = 0;
              })
          }

          // 空降助手手动跳过悬浮胶囊
          if (this.activeSponsorSeg !== null) {
            Row({ space: 6 }) {
              Text('跳过 ' + this.activeSponsorSeg.label)
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
              SymbolGlyph($r('sys.symbol.forward_end_fill'))
                .fontSize(13)
                .fontColor(['#FFFFFF'])
            }
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .borderRadius(Tokens.rPill)
            .backgroundColor('#CC10B981')
            .position({ x: 14, y: this.isFullscreen ? '72%' : 140 })
            .transition(Motion.pillFloatTransition())
            .onClick(() => {
              if (this.activeSponsorSeg !== null) {
                Haptics.soft();
                this.activeSponsorSeg.skipped = true;
                this.seekAndSync(this.activeSponsorSeg.endSec * 1000);
                this.activeSponsorSeg = null;
              }
            })
          }

          // 隐藏控条时的底部极细进度线 + 空降助手彩色片段标记
          if (!this.controlsVisible && this.param.isLive !== true && this.durationMs > 0 && PrefsStore.settings().hiddenBottomProgress) {
            Stack({ alignContent: Alignment.Start }) {
              Row()
                .width('100%')
                .height(2.5)
                .backgroundColor('#3DFFFFFF')
              Row()
                .width(Math.min(100, Math.max(0, Math.round((this.currentMs / this.durationMs) * 100))) + '%')
                .height(2.5)
                .backgroundColor(Tokens.accent)
              ForEach(this.sponsorSegments, (seg: SponsorSegment) => {
                Row()
                  .width(Math.max(1, Math.round(((seg.endSec - seg.startSec) * 1000 / Math.max(1, this.durationMs)) * 100)) + '%')
                  .height(2.5)
                  .backgroundColor(seg.color)
                  .position({ x: Math.min(99, Math.round((seg.startSec * 1000 / Math.max(1, this.durationMs)) * 100)) + '%', y: 0 })
              }, (seg: SponsorSegment) => seg.uuid)
            }
            .width('100%')
            .height(2.5)
            .position({ x: 0, y: '100%' })
            .translate({ y: -2.5 })
            .hitTestBehavior(HitTestMode.None)
          }

          // 顶部与底部播放控制条
          if (this.controlsVisible) {
            Column() {
              // 顶部条
              Row({ space: 8 }) {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.chevron_left'))
                    .fontSize(20)
                    .fontColor(['#FFFFFF'])
                }
                .width(34)
                .height(34)
                .borderRadius(17)
                .backgroundColor('#55000000')
                .onClick(() => {
                  this.handleBackAction();
                })

                Text(this.detail !== null ? this.detail.title : this.param.title)
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)

                if (this.param.isLive !== true) {
                  Text(this.danmakuOn ? '弹开' : '弹关')
                    .fontSize(11)
                    .fontColor(this.danmakuOn ? Tokens.accent : '#CCFFFFFF')
                    .padding({ left: 7, right: 7, top: 4, bottom: 4 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor('#66000000')
                    .onClick(() => {
                      Haptics.tap();
                      this.dmSheetOpen = true;
                    })

                  Text(qualityLabelOf(this.currentQuality).split(' ')[0])
                    .fontSize(11)
                    .fontColor('#FFFFFF')
                    .padding({ left: 7, right: 7, top: 4, bottom: 4 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor('#66000000')
                    .onClick(() => {
                      Haptics.tap();
                      this.qualitySheetOpen = true;
                    })

                  Text(this.playbackSpeed + 'x')
                    .fontSize(11)
                    .fontColor('#FFFFFF')
                    .padding({ left: 7, right: 7, top: 4, bottom: 4 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor('#66000000')
                    .onClick(() => {
                      Haptics.tap();
                      this.speedSheetOpen = true;
                    })

                  if (this.isFullscreen) {
                    Text(this.aspectLabel())
                      .fontSize(11)
                      .fontColor('#FFFFFF')
                      .padding({ left: 7, right: 7, top: 4, bottom: 4 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor('#66000000')
                      .onClick(() => {
                        this.cycleAspectRatio();
                      })
                  }
                }

                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.picture_on_square'))
                    .fontSize(16)
                    .fontColor(['#FFFFFF'])
                }
                .width(30)
                .height(30)
                .borderRadius(15)
                .backgroundColor('#55000000')
                .onClick(() => {
                  this.triggerPiP();
                })
              }
              .width('100%')
              .padding({ left: 10, right: 10, top: 10, bottom: 14 })
              .linearGradient({
                angle: 180,
                colors: [['#A6000000', 0.0], ['#00000000', 1.0]]
              })

              Blank()

              // 底部条
              Row({ space: 8 }) {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph(this.isPlaying ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
                    .fontSize(19)
                    .fontColor(['#FFFFFF'])
                }
                .width(32)
                .height(32)
                .onClick(() => {
                  Haptics.tap();
                  if (this.avCtrl !== null) {
                    this.avCtrl.togglePlayPause();
                  }
                  this.scheduleAutoHideControls();
                })

                if (this.param.isLive === true) {
                  Text('直播中')
                    .fontSize(11.5)
                    .fontColor('#FFFFFF')
                    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accent)
                  Blank()
                } else {
                  Text(Format.durationMs(this.isDraggingSlider ? this.dragPreviewMs : this.currentMs))
                    .fontSize(11)
                    .fontColor('#FFFFFF')

                  Slider({
                    value: this.isDraggingSlider ? this.dragPreviewMs : this.currentMs,
                    min: 0,
                    max: Math.max(1000, this.durationMs),
                    style: SliderStyle.OutSet
                  })
                    .layoutWeight(1)
                    .trackColor('#59FFFFFF')
                    .selectedColor(Tokens.accent)
                    .blockColor('#FFFFFF')
                    .trackThickness(3)
                    .onChange((val: number, mode: SliderChangeMode) => {
                      if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                        this.isDraggingSlider = true;
                        this.dragPreviewMs = val;
                      } else if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                        this.isDraggingSlider = false;
                        this.seekAndSync(val);
                        this.scheduleAutoHideControls();
                      }
                    })

                  Text(Format.durationMs(this.durationMs))
                    .fontSize(11)
                    .fontColor('#CCFFFFFF')
                }

                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph(this.isFullscreen
                    ? $r('sys.symbol.arrow_down_right_and_arrow_up_left')
                    : $r('sys.symbol.arrow_up_left_and_arrow_down_right'))
                    .fontSize(17)
                    .fontColor(['#FFFFFF'])
                }
                .width(32)
                .height(32)
                .onClick(() => {
                  this.toggleFullscreen();
                })
              }
              .width('100%')
              .padding({ left: 10, right: 10, top: 14, bottom: 8 })
              .linearGradient({
                angle: 180,
                colors: [['#00000000', 0.0], ['#B8000000', 1.0]]
              })
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')
            .height('100%')
            .hitTestBehavior(HitTestMode.Transparent)
          }
        }
        .width('100%')
        .height(this.isFullscreen ? '100%' : undefined)
        .aspectRatio(this.isFullscreen ? undefined : 1.777)
        .backgroundColor('#000000')
        .clip(true)
        .onAreaChange((_o: Area, n: Area) => {
          this.stageW = Math.max(100, Number(n.width));
          this.stageH = Math.max(100, Number(n.height));
        })

        // 2. 下半区（自定义顺序信息面板：简介 + 评论 / 推荐 / AI 总结）
        if (!this.isFullscreen) {
          Stack({ alignContent: this.smartGripLeft ? Alignment.BottomStart : Alignment.BottomEnd }) {
          Column() {
            Row() {
              SlidingSegment({
                options: this.panelTabs,
                selected: this.activeTab,
                compact: true,
                onSelect: (id: string) => {
                  this.activeTab = id;
                  if (id === 'ai' && this.aiSummary === null && !this.aiLoading) {
                    void this.loadAiSummary();
                  }
                }
              })
              Blank()
              if (this.param.isLive !== true) {
                Row({ space: 6 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    if (this.cachingOffline) {
                      LoadingProgress().width(14).height(14).color(Tokens.accent)
                    } else {
                      SymbolGlyph($r('sys.symbol.arrow_down_circle'))
                        .fontSize(15)
                        .fontColor([Tokens.accent])
                    }
                  }
                  .width(28)
                  .height(28)
                  .borderRadius(14)
                  .backgroundColor(Tokens.accentSoft)
                  .onClick(() => {
                    void this.handleOfflineCache();
                  })

                  Row({ space: 4 }) {
                    SymbolGlyph($r('sys.symbol.square_and_pencil'))
                      .fontSize(14)
                      .fontColor([Tokens.accent])
                    Text('记笔记')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.accent)
                  }
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .onClick(() => {
                    Haptics.tap();
                    this.noteSheetOpen = true;
                  })
                }
              }
            }
            .width('100%')
            .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 10, bottom: 8 })
            .border({ width: { bottom: 0.5 }, color: Tokens.lineSoft })

            if (this.activeTab === 'intro') {
              Scroll() {
                Column({ space: 12 }) {
                  // UP 主信息条
                  Row({ space: 10 }) {
                    Image(this.detail !== null && this.detail.ownerFace !== '' ? this.detail.ownerFace : this.param.ownerFace)
                      .width(40)
                      .height(40)
                      .borderRadius(20)
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(Tokens.surface2)
                    Column({ space: 2 }) {
                      Text(this.detail !== null ? this.detail.ownerName : this.param.ownerName)
                        .fontSize(Tokens.fsBody)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(Tokens.fg)
                      if (this.detail !== null) {
                        Text(Format.count(this.detail.viewCount) + '播放 · ' +
                          Format.count(this.detail.danmakuCount) + '弹幕 · ' +
                          Format.relativeTime(this.detail.pubdate))
                          .fontSize(11.5)
                          .fontColor(Tokens.dim2)
                      }
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    Text('主页 >')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.accent)
                      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.accentSoft)
                  }
                  .width('100%')
                  .onClick(() => {
                    const mid: number = this.detail !== null ? this.detail.ownerMid : this.param.ownerMid;
                    if (mid > 0) {
                      Haptics.tap();
                      const p: UpSpaceRouteParam = {
                        mid: mid,
                        name: this.detail !== null ? this.detail.ownerName : this.param.ownerName,
                        face: this.detail !== null ? this.detail.ownerFace : this.param.ownerFace
                      };
                      this.stack.pushPathByName('up_space', p);
                    }
                  })

                  // 标题与可折叠简介（阅读型容器展开/收起采用无回弹 220ms Motion.std）
                  Column({ space: 6 }) {
                    Text(this.detail !== null ? this.detail.title : this.param.title)
                      .fontSize(Tokens.fsSection)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                      .lineHeight(23)
                      .width('100%')
                    if (this.detail !== null && this.detail.desc !== '') {
                      Text(this.detail.desc)
                        .fontSize(Tokens.fsCaption)
                        .fontColor(Tokens.dim)
                        .lineHeight(19)
                        .maxLines(this.descExpanded ? 30 : 2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .width('100%')
                    }
                  }
                  .width('100%')
                  .onClick(() => {
                    Haptics.tick();
                    this.getUIContext().animateTo(Motion.readingOpts(), () => {
                      this.descExpanded = !this.descExpanded;
                    });
                  })

                  // 一键互动行（直接绑定 @State + ReplaceSymbolEffect 矢量形变 + 严格正整数数字翻滚）
                  if (this.param.isLive !== true) {
                    Row() {
                      Column({ space: 4 }) {
                        SymbolGlyph(this.liked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                          .fontSize(21)
                          .fontColor([(this.liked || this.tripleCharging) ? Tokens.accent : Tokens.fg])
                          .symbolEffect(Motion.replaceEffect(), this.liked ? 1 : 0)
                        Text(this.tripleCharging ? '三连充能...' : (this.likeCount > 0 ? Format.count(this.likeCount) : '点赞'))
                          .fontSize(11)
                          .fontColor((this.liked || this.tripleCharging) ? Tokens.accent : Tokens.dim)
                          .contentTransition(this.tripleCharging ? undefined : Motion.numTransitionIfPos(this.likeCount))
                      }
                      .layoutWeight(1)
                      .padding({ top: 8, bottom: 8 })
                      .borderRadius(Tokens.rMd)
                      .backgroundColor(this.tripleCharging ? Tokens.accentSoft : Color.Transparent)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .gesture(
                        LongPressGesture({ repeat: false, duration: 350 })
                          .onAction(() => {
                            this.startTripleCharge();
                          })
                          .onActionEnd(() => {
                            this.stopTripleCharge();
                          })
                          .onActionCancel(() => {
                            this.stopTripleCharge();
                          })
                      )
                      .onClick(() => {
                        this.handleLike();
                      })

                      Column({ space: 4 }) {
                        SymbolGlyph($r('sys.symbol.coins_circle'))
                          .fontSize(21)
                          .fontColor([this.coined ? Tokens.accent : Tokens.fg])
                        Text(this.coined ? '已投币' : (this.detail !== null && this.detail.coinCount > 0 ? Format.count(this.detail.coinCount) : '投币'))
                          .fontSize(11)
                          .fontColor(this.coined ? Tokens.accent : Tokens.dim)
                      }
                      .layoutWeight(1)
                      .padding({ top: 8, bottom: 8 })
                      .borderRadius(Tokens.rMd)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .onClick(() => {
                        this.handleCoin();
                      })

                      Column({ space: 4 }) {
                        SymbolGlyph(this.faved ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
                          .fontSize(21)
                          .fontColor([this.faved ? Tokens.accent : Tokens.fg])
                          .symbolEffect(Motion.replaceEffect(), this.faved ? 1 : 0)
                        Text(this.faved ? '已收藏' : (this.detail !== null && this.detail.favoriteCount > 0 ? Format.count(this.detail.favoriteCount) : '收藏'))
                          .fontSize(11)
                          .fontColor(this.faved ? Tokens.accent : Tokens.dim)
                      }
                      .layoutWeight(1)
                      .padding({ top: 8, bottom: 8 })
                      .borderRadius(Tokens.rMd)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .onClick(() => {
                        this.openFavSheet();
                      })

                      Column({ space: 4 }) {
                        SymbolGlyph($r('sys.symbol.bolt_fill'))
                          .fontSize(21)
                          .fontColor([(this.liked && this.coined && this.faved) ? Tokens.accent : Tokens.fg])
                        Text('三连')
                          .fontSize(11)
                          .fontColor((this.liked && this.coined && this.faved) ? Tokens.accent : Tokens.dim)
                      }
                      .layoutWeight(1)
                      .padding({ top: 8, bottom: 8 })
                      .borderRadius(Tokens.rMd)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .onClick(() => {
                        this.handleTriple();
                      })

                      Column({ space: 4 }) {
                        SymbolGlyph($r('sys.symbol.clock'))
                          .fontSize(21)
                          .fontColor([Tokens.fg])
                        Text('稍后再看')
                          .fontSize(11)
                          .fontColor(Tokens.dim)
                      }
                      .layoutWeight(1)
                      .padding({ top: 8, bottom: 8 })
                      .borderRadius(Tokens.rMd)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
                      .onClick(() => {
                        if (!BiliHttp.hasLoginCookie()) {
                          Toast.info('登录后即可加入稍后再看');
                          return;
                        }
                        void BiliVideoApi.addWatchLater(this.currentBvid).then((ok: boolean) => {
                          if (ok) {
                            Haptics.success();
                            Toast.ok('已加入稍后再看');
                            AppStorage.setOrCreate('mineAssetsTick', Date.now());
                          }
                        });
                      })
                    }
                    .width('100%')
                    .padding({ top: 4, bottom: 4 })
                    .borderRadius(Tokens.rCard)
                    .backgroundColor(Mat.cardBg(this.hdsOn))
                    .border(Mat.cardBorder(this.hdsOn))
                  }

                  // 分 P 选集横滑条
                  if (this.detail !== null && this.detail.pages.length > 1) {
                    Column({ space: 8 }) {
                      Text('选集（共 ' + this.detail.pages.length + ' P）')
                        .fontSize(Tokens.fsFoot)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(Tokens.fg)
                      Scroll() {
                        Row({ space: 8 }) {
                          ForEach(this.detail.pages, (pt: VideoPagePart) => {
                            Text('P' + pt.page + ' ' + pt.part)
                              .fontSize(Tokens.fsCaption)
                              .fontWeight(pt.cid === this.currentCid ? FontWeight.Bold : FontWeight.Normal)
                              .fontColor(pt.cid === this.currentCid ? Tokens.accent : Tokens.fg)
                              .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                              .borderRadius(Tokens.rMd)
                              .backgroundColor(pt.cid === this.currentCid ? Tokens.accentSoft : Tokens.surface2)
                              .border({
                                width: pt.cid === this.currentCid ? 1 : 0,
                                color: Tokens.accent
                              })
                              .constraintSize({ maxWidth: 180 })
                              .maxLines(1)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                              .onClick(() => {
                                this.switchPart(pt);
                              })
                          }, (pt: VideoPagePart) => String(pt.cid))
                        }
                      }
                      .scrollable(ScrollDirection.Horizontal)
                      .align(Alignment.Start)
                      .scrollBar(BarState.Off)
                      .width('100%')
                    }
                    .width('100%')
                    .alignItems(HorizontalAlign.Start)
                  }

                  // 相关推荐
                  if (this.related.length > 0) {
                    Text('相关推荐')
                      .fontSize(Tokens.fsSub)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                      .width('100%')
                      .padding({ top: 4 })

                    Column({ space: 10 }) {
                      ForEach(this.related, (item: VideoCardItem) => {
                        VideoCardView({
                          item: item,
                          columns: 1,
                          entered: true,
                          onOpen: (v: VideoCardItem) => {
                            this.switchToVideo(v);
                          }
                        })
                      }, (item: VideoCardItem) => item.id)
                    }
                    .width('100%')
                  }

                  Blank().height(this.bottomInset + 24)
                }
                .width('100%')
                .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 10 })
              }
              .layoutWeight(1)
              .align(Alignment.Top)
              .scrollBar(BarState.Off)
            } else if (this.activeTab === 'comments') {
              Column() {
                if (this.commentsLoading) {
                  Column() {
                    LoadingProgress().width(28).height(28).color(Tokens.accent)
                  }
                  .layoutWeight(1)
                  .justifyContent(FlexAlign.Center)
                } else {
                  List({ space: 10 }) {
                    ForEach(this.comments, (c: CommentItem, cIdx: number) => {
                      ListItem() {
                        Row({ space: 10 }) {
                          Image(c.avatar)
                            .width(34)
                            .height(34)
                            .borderRadius(17)
                            .objectFit(ImageFit.Cover)
                            .backgroundColor(Tokens.surface2)
                          Column({ space: 5 }) {
                            Row({ space: 6 }) {
                              Text(c.uname)
                                .fontSize(Tokens.fsCaption)
                                .fontWeight(FontWeight.Medium)
                                .fontColor(Tokens.dim)
                              if (c.isTop) {
                                Text('置顶')
                                  .fontSize(9.5)
                                  .fontColor(Tokens.accent)
                                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                                  .borderRadius(4)
                                  .backgroundColor(Tokens.accentSoft)
                              }
                              Blank()
                              Text(Format.relativeTime(c.ctime))
                                .fontSize(11)
                                .fontColor(Tokens.dim2)
                            }
                            .width('100%')

                            Text(c.content)
                              .fontSize(Tokens.fsBody)
                              .fontColor(Tokens.fg)
                              .lineHeight(20)
                              .width('100%')

                            Row({ space: 16 }) {
                              Row({ space: 4 }) {
                                SymbolGlyph(c.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                                  .fontSize(14)
                                  .fontColor([c.isLiked ? Tokens.accent : Tokens.dim2])
                                Text(Format.count(c.likeCount))
                                  .fontSize(11.5)
                                  .fontColor(c.isLiked ? Tokens.accent : Tokens.dim2)
                              }
                              .onClick(() => {
                                const nextLike: boolean = !c.isLiked;
                                Haptics.tap();
                                void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, nextLike).then((ok: boolean) => {
                                  if (ok) {
                                    const arr: CommentItem[] = this.comments.slice();
                                    arr[cIdx] = {
                                      rpid: c.rpid, oid: c.oid, type: c.type, mid: c.mid, uname: c.uname,
                                      avatar: c.avatar, level: c.level, content: c.content,
                                      likeCount: Math.max(0, c.likeCount + (nextLike ? 1 : -1)),
                                      replyCount: c.replyCount, isLiked: nextLike, ctime: c.ctime,
                                      location: c.location, isTop: c.isTop, isUpOwner: c.isUpOwner,
                                      subReplies: c.subReplies
                                    };
                                    this.comments = arr;
                                  }
                                });
                              })

                              if (c.replyCount > 0) {
                                Text('共 ' + c.replyCount + ' 条回复 >')
                                  .fontSize(11.5)
                                  .fontColor(Tokens.accent)
                                  .onClick(() => {
                                    this.openSubReplies(c);
                                  })
                              }
                            }
                            .width('100%')
                            .padding({ top: 2 })
                          }
                          .layoutWeight(1)
                          .alignItems(HorizontalAlign.Start)
                        }
                        .width('100%')
                        .alignItems(VerticalAlign.Top)
                        .padding(12)
                        .borderRadius(Tokens.rCard)
                        .backgroundColor(Mat.cardBg(this.hdsOn))
                        .border(Mat.cardBorder(this.hdsOn))
                      }
                    }, (c: CommentItem) => c.rpid)
                  }
                  .layoutWeight(1)
                  .width('100%')
                  .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 8, bottom: 8 })
                  .scrollBar(BarState.Off)
                }

                // 底部发评论条
                Row({ space: 8 }) {
                  TextInput({ text: this.commentDraft, placeholder: '发一条友善的评论...' })
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(Tokens.fsBody)
                    .fontColor(Tokens.fg)
                    .placeholderColor(Tokens.dim2)
                    .backgroundColor(Tokens.surface2)
                    .borderRadius(Tokens.rPill)
                    .padding({ left: 14, right: 14 })
                    .onChange((v: string) => {
                      this.commentDraft = v;
                    })
                    .onSubmit(() => {
                      this.submitComment();
                    })
                  Text('发送')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accentInk)
                    .padding({ left: 14, right: 14, top: 9, bottom: 9 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accent)
                    .onClick(() => {
                      this.submitComment();
                    })
                }
                .width('100%')
                .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 8, bottom: this.bottomInset + 8 })
                .border({ width: { top: 0.5 }, color: Tokens.lineSoft })
              }
              .layoutWeight(1)
              .width('100%')
            } else if (this.activeTab === 'related') {
              Scroll() {
                Column({ space: 10 }) {
                  ForEach(this.related, (item: VideoCardItem) => {
                    VideoCardView({
                      item: item,
                      columns: 1,
                      entered: true,
                      onOpen: (v: VideoCardItem) => {
                        this.switchToVideo(v);
                      }
                    })
                  }, (item: VideoCardItem) => 'rtab_' + item.id)
                  Blank().height(this.bottomInset + 24)
                }
                .width('100%')
                .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 10 })
              }
              .layoutWeight(1)
              .align(Alignment.Top)
              .scrollBar(BarState.Off)
            } else {
              // AI 总结页签（零配置开箱即用，点击章节时间戳直接跳转！）
              Scroll() {
                Column({ space: 12 }) {
                  if (this.aiLoading) {
                    Stack({ alignContent: Alignment.Center }) {
                      AiFlowGlow({ radius: Tokens.rCard })
                      Column({ space: 10 }) {
                        LoadingProgress().width(30).height(30).color(Tokens.accent)
                        Text('正在获取视频 AI 总结与章节要点...').fontSize(Tokens.fsCaption).fontColor(Tokens.dim)
                      }
                      .width('100%')
                      .padding({ top: 56, bottom: 56, left: 20, right: 20 })
                      .alignItems(HorizontalAlign.Center)
                    }
                    .width('100%')
                    .borderRadius(Tokens.rCard)
                    .backgroundColor(Mat.cardBg(this.hdsOn))
                    .border(Mat.cardBorder(this.hdsOn))
                    .clip(true)
                  } else if (this.aiSummary !== null) {
                    Column({ space: 8 }) {
                      Row({ space: 6 }) {
                        SymbolGlyph($r('sys.symbol.wand_and_stars'))
                          .fontSize(17)
                          .fontColor([Tokens.accent])
                        Text('一句话核心结论')
                          .fontSize(Tokens.fsSub)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(Tokens.fg)
                      }
                      Text(this.aiSummary.summary)
                        .fontSize(Tokens.fsBody)
                        .fontColor(Tokens.fg)
                        .lineHeight(22)
                    }
                    .width('100%')
                    .padding(14)
                    .borderRadius(Tokens.rCard)
                    .backgroundColor(Tokens.accentTintCard)
                    .border({ width: 1, color: Tokens.accentTintBorder })
                    .alignItems(HorizontalAlign.Start)

                    ForEach(this.aiSummary.outline, (part: AiOutlinePart, idx: number) => {
                      Column({ space: 6 }) {
                        Row({ space: 8 }) {
                          Text(Format.duration(part.timestamp))
                            .fontSize(11.5)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(Tokens.accent)
                            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor(Tokens.accentSoft)
                          Text(part.title)
                            .fontSize(Tokens.fsBody)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(Tokens.fg)
                            .layoutWeight(1)
                        }
                        .width('100%')

                        ForEach(part.points, (pt: string, pi: number) => {
                          Row({ space: 7 }) {
                            Row()
                              .width(4)
                              .height(4)
                              .borderRadius(2)
                              .backgroundColor(Tokens.accent)
                              .margin({ top: 8 })
                            Text(pt)
                              .fontSize(Tokens.fsFoot)
                              .fontColor(Tokens.dim)
                              .lineHeight(20)
                              .layoutWeight(1)
                          }
                          .width('100%')
                          .alignItems(VerticalAlign.Top)
                        }, (_pt: string, pi: number) => idx + '_' + pi)
                      }
                      .width('100%')
                      .padding(14)
                      .borderRadius(Tokens.rCard)
                      .backgroundColor(Mat.cardBg(this.hdsOn))
                      .border(Mat.cardBorder(this.hdsOn))
                      .alignItems(HorizontalAlign.Start)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                      .onClick(() => {
                        Haptics.tick();
                        this.seekAndSync(part.timestamp * 1000);
                        Toast.info('已跳转至 ' + Format.duration(part.timestamp));
                      })
                    }, (part: AiOutlinePart, idx: number) => part.title + '_' + idx)
                  } else {
                    Column({ space: 12 }) {
                      Text(this.aiError !== '' ? this.aiError : '点击下方按钮读取该视频的 AI 总结与章节时间轴')
                        .fontSize(Tokens.fsFoot)
                        .fontColor(Tokens.dim2)
                        .textAlign(TextAlign.Center)
                      Text('立即获取 AI 总结')
                        .fontSize(Tokens.fsBody)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.accentInk)
                        .padding({ left: 20, right: 20, top: 10, bottom: 10 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.accent)
                        .onClick(() => {
                          Haptics.tap();
                          void this.loadAiSummary();
                        })
                    }
                    .width('100%')
                    .padding({ top: 64, bottom: 64, left: 24, right: 24 })
                    .alignItems(HorizontalAlign.Center)
                  }
                  Blank().height(this.bottomInset + 24)
                }
                .width('100%')
                .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 10 })
              }
              .layoutWeight(1)
              .align(Alignment.Top)
              .scrollBar(BarState.Off)
            }
          }
          .width('100%')
          .height('100%')
          .backgroundColor(Tokens.bg)

          // 智能握感：左手/右手大拇指侧「评」快捷悬浮按钮（非对称弹性进出转场）
          if (this.activeTab !== 'comments' && this.param.isLive !== true) {
            Stack({ alignContent: Alignment.Center }) {
              Text('评')
                .fontSize(14)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.accent)
            }
            .width(42)
            .height(42)
            .borderRadius(21)
            .backgroundColor(this.hdsOn ? Color.Transparent : Tokens.surface)
            .backgroundEffect(Mat.glassEffect(this.hdsOn, true))
            .border(Mat.glassRimBorder(this.hdsOn))
            .shadow(Mat.glassFloatShadow(this.hdsOn))
            .margin({
              left: this.smartGripLeft ? 16 : 0,
              right: this.smartGripLeft ? 0 : 16,
              bottom: this.bottomInset + 18
            })
            .transition(Motion.fabTransition(this.motionMode))
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.tap();
              this.activeTab = 'comments';
            })
          }
          }
          .layoutWeight(1)
          .width('100%')
        }
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.isFullscreen ? '#000000' : Tokens.bg)

        // 6 个 bindSheet 分别挂载于独立 0x0 锚点，彻底杜绝 HarmonyOS 6 同节点互相覆盖
        Row().width(0).height(0)
          .bindSheet($$this.qualitySheetOpen, this.qualitySheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.qualitySheetOpen = false;
          }))
        Row().width(0).height(0)
          .bindSheet($$this.speedSheetOpen, this.speedSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.speedSheetOpen = false;
          }))
        Row().width(0).height(0)
          .bindSheet($$this.noteSheetOpen, this.noteSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.noteSheetOpen = false;
          }))
        Row().width(0).height(0)
          .bindSheet($$this.dmSheetOpen, this.dmComposeSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.dmSheetOpen = false;
          }))
        Row().width(0).height(0)
          .bindSheet($$this.favSheetOpen, this.favPickSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.favSheetOpen = false;
          }))
        Row().width(0).height(0)
          .bindSheet($$this.subSheetOpen, this.subReplySheet(), Mat.sheetOpts(this.hdsOn, '64%', () => {
            this.subSheetOpen = false;
          }))
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.isFullscreen ? '#000000' : Tokens.bg)
    }
    .hideTitleBar(true)
    .hideBackButton(true)
    .backgroundColor(this.isFullscreen ? '#000000' : Tokens.bg)
  }
}
