import { CommentImageStrip, CommentPicStrip, pickAndUploadCommentPics } from '../../common/CommentPicHelper';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { EmotePickerBar, RichEmoteText } from '../../common/RichEmoteText';
import { SafeArea } from '../../common/SafeArea';
import { SmartGrip } from '../../common/SmartGrip';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  CommentItem,
  DanmakuItem,
  FavFolderItem,
  PlayStreamBundle,
  PlayerRouteParam,
  StoryRouteParam,
  UpSpaceRouteParam,
  UploadedDynPic,
  VideoCardItem,
  VideoDetailModel
} from '../../common/Types';
import { BiliFeedApi, FeedResult } from '../../core/api/BiliFeedApi';
import { BiliUserApi } from '../../core/api/BiliUserApi';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { DanmakuOverlay } from '../../core/danmaku/DanmakuOverlay';
import { BiliDanmakuApi } from '../../core/danmaku/DanmakuProto';
import { BiliHttp } from '../../core/net/BiliHttp';
import { AvPlayerController, computeVideoRenderBox, VideoRenderBox } from '../../core/player/AvPlayerController';
import { PlayPreloadCache, WarmVideoEntry } from '../../core/player/PlayPreloadCache';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';

const STORY_SPEEDS: number[] = [1.0, 1.5, 2.0, 3.0];

interface StoryHeartBurst {
  id: number;
  x: number;
  y: number;
  angle: number;
  flying: boolean;
}

/**
 * 沉浸式竖屏连刷 Story 模式（全面修复手机端可用性）：
 * - 接入 B 站原生竖屏 Story 流接口（app.bilibili.com/x/v2/feed/index/story），真 9:16 竖屏连刷；
 * - 严格序列化 XComponent Surface 就绪与 AVPlayer 初始化，彻底消除竞态白屏/卡死；
 * - 支持上下滑切换、单击暂停/播放、双击点赞、底部拖动进度条、评论抽屉、稍后再看与进详情页；
 * - 遇到弱网/流异常显示一键「重试 / 下一条」，永不永久转圈。
 */
@Component
export struct StoryPage {
  @Consume('stack') stack: NavPathStack;
  @Prop param: StoryRouteParam = {};
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('smartGripOn') smartGripOn: boolean = false;
  @StorageLink('smartGripSide') smartGripSide: string = 'right';

  @State private items: VideoCardItem[] = [];
  @State private currentIndex: number = 0;
  @State private isPlaying: boolean = false;
  @State private isBuffering: boolean = true;
  @State private playError: string = '';
  @State private currentMs: number = 0;
  @State private durationMs: number = 0;
  @State private isSeeking: boolean = false;
  @State private isPanSeeking: boolean = false;
  @State private panSeekCancelArmed: boolean = false;
  @State private seekPreviewMs: number = 0;
  @State private likedIds: string[] = [];
  @State private favedIds: string[] = [];
  @State private favSheetOpen: boolean = false;
  @State private favFolders: FavFolderItem[] = [];
  @State private favLoading: boolean = false;
  @State private stageW: number = 390;
  @State private stageH: number = 844;
  @State private videoW: number = 9;
  @State private videoH: number = 16;
  @State private storyFillMode: boolean = false;

  // 竖屏长按倍速 / 上滑锁定 / 左右调速
  @State private playbackSpeed: number = 1.0;
  @State private longPressBoosting: boolean = false;
  @State private longPressLockArmed: boolean = false;
  @State private speedLockedBySlide: boolean = false;

  // 竖屏弹幕叠层 & 双击飘心动画
  @State private storyDanmakuOn: boolean = false;
  @State private danmakus: DanmakuItem[] = [];
  @State private danmakuSeekRev: number = 0;
  @State private heartBursts: StoryHeartBurst[] = [];

  // Story 评论抽屉（支持无限分页、热度/时间切换、点赞与楼中楼全部回复）& 底部弹幕输入抽屉
  @State private commentSheetOpen: boolean = false;
  @State private comments: CommentItem[] = [];
  @State private commentsLoading: boolean = false;
  @State private commentsLoadingMore: boolean = false;
  @State private commentsHasMore: boolean = true;
  @State private commentSortMode: number = 3;
  @State private commentDraft: string = '';
  @State private commentPics: UploadedDynPic[] = [];
  @State private commentUploading: boolean = false;
  @State private commentEmoteOpen: boolean = false;
  @State private expandedCommentIds: string[] = [];
  @State private subRoot: CommentItem | null = null;
  @State private subReplies: CommentItem[] = [];
  @State private subLoading: boolean = false;
  @State private subLoadingMore: boolean = false;
  @State private subHasMore: boolean = true;
  @State private subReplyTarget: CommentItem | null = null;
  @State private subReplyDraft: string = '';
  @State private subReplyPics: UploadedDynPic[] = [];
  @State private subReplyUploading: boolean = false;
  @State private subEmoteOpen: boolean = false;
  @State private dmComposeOpen: boolean = false;
  @State private dmDraft: string = '';
  @State private firstFrameReady: boolean = false;
  @State private isHdrActive: boolean = false;

  private readonly darkBarToken: string = SafeArea.newDarkToken('story');
  private readonly wideGamutToken: string = SafeArea.newDarkToken('story_hdr');
  private commentPage: number = 1;
  private commentOid: string = '';
  private subPage: number = 1;
  private favTargetAid: number = 0;
  private favTargetKey: string = '';

  private avCtrl: AvPlayerController | null = null;
  private xController: XComponentController = new XComponentController();
  private swiperCtrl: SwiperController = new SwiperController();
  private surfaceReady: boolean = false;
  private sessionSeq: number = 0;
  private currentCid: number = 0;
  private loadingFeed: boolean = false;
  private singleTapTimer: number = -1;
  private stallWatchdogTimer: number = -1;
  private pendingNextPrefetch: (() => void) | null = null;
  private nextPrefetchFallbackTimer: number = -1;
  private pageActive: boolean = true;
  private lastTouchX: number = 195;
  private lastTouchY: number = 420;
  private longPressStartX: number = 0;
  private longPressStartY: number = 0;
  private longPressBaseIdx: number = 2;
  private speedBeforeBoost: number = 1.0;
  private panStartMs: number = 0;
  private heartSeq: number = 0;
  private lastResumeTapMs: number = 0;

  private clearSingleTapTimer(): void {
    if (this.singleTapTimer >= 0) {
      clearTimeout(this.singleTapTimer);
      this.singleTapTimer = -1;
    }
  }

  private clearStallWatchdog(): void {
    if (this.stallWatchdogTimer >= 0) {
      clearTimeout(this.stallWatchdogTimer);
      this.stallWatchdogTimer = -1;
    }
  }

  private armStallWatchdog(seq: number, bvid: string, cid: number, storyQn: number): void {
    this.clearStallWatchdog();
    this.stallWatchdogTimer = setTimeout(() => {
      this.stallWatchdogTimer = -1;
      if (seq !== this.sessionSeq || !this.pageActive || this.avCtrl === null) {
        return;
      }
      if (this.firstFrameReady || this.currentMs > 100 || this.playError !== '') {
        return;
      }
      // 8 秒仍未出首帧则重建干净实例并自动切换同源 MP4 直链自愈，彻底杜绝无限转圈
      void BiliVideoApi.fetchDirectMp4Url(bvid, cid, Math.min(storyQn, 64)).then((mp4: string) => {
        if (seq !== this.sessionSeq || !this.pageActive || this.avCtrl === null || this.firstFrameReady) {
          return;
        }
        if (mp4 !== '') {
          void this.avCtrl.loadDirectUrl(mp4, 0, this.pageActive, true);
        } else {
          this.isBuffering = false;
          this.playError = '加载超时，点击重试';
        }
      });
    }, 8000);
  }

  private clearPendingNextPrefetch(): void {
    this.pendingNextPrefetch = null;
    if (this.nextPrefetchFallbackTimer >= 0) {
      clearTimeout(this.nextPrefetchFallbackTimer);
      this.nextPrefetchFallbackTimer = -1;
    }
  }

  private flushPendingNextPrefetch(): void {
    if (this.nextPrefetchFallbackTimer >= 0) {
      clearTimeout(this.nextPrefetchFallbackTimer);
      this.nextPrefetchFallbackTimer = -1;
    }
    const task: (() => void) | null = this.pendingNextPrefetch;
    this.pendingNextPrefetch = null;
    if (task !== null) {
      task();
    }
  }

  private scheduleNextPrefetch(idx: number, seq: number): void {
    this.clearPendingNextPrefetch();
    if (this.firstFrameReady) {
      this.prefetchNextItem(idx);
      return;
    }
    this.pendingNextPrefetch = () => {
      if (this.pageActive && seq === this.sessionSeq) {
        this.prefetchNextItem(idx);
      }
    };
    // 当前条出首帧后立即预热下一条的 playurl + 首段 RAM；弱网兜底 1.1s 释放，绝不抢占当前条首帧带宽
    this.nextPrefetchFallbackTimer = setTimeout(() => {
      this.nextPrefetchFallbackTimer = -1;
      this.flushPendingNextPrefetch();
    }, 1100);
  }

  private prefetchNextItem(idx: number): void {
    const nextIdx: number = idx + 1;
    if (nextIdx >= 0 && nextIdx < this.items.length) {
      const nxt: VideoCardItem = this.items[nextIdx];
      if (nxt.bvid !== '') {
        PlayPreloadCache.warmVideo(nxt.bvid, nxt.cid, PrefsStore.settings().storyQuality, false);
      }
    }
  }

  private spawnHeartAt(x: number, y: number): void {
    const id: number = ++this.heartSeq;
    const angle: number = ((id % 5) - 2) * 8;
    const burst: StoryHeartBurst = {
      id: id,
      x: Math.max(48, Math.min(this.stageW - 48, x)),
      y: Math.max(120, Math.min(this.stageH - 180, y)),
      angle: angle,
      flying: false
    };
    const next: StoryHeartBurst[] = this.heartBursts.slice();
    next.push(burst);
    this.heartBursts = next;
    setTimeout(() => {
      if (!this.pageActive) {
        return;
      }
      const updated: StoryHeartBurst[] = [];
      for (let i = 0; i < this.heartBursts.length; i++) {
        const b: StoryHeartBurst = this.heartBursts[i];
        if (b.id === id) {
          updated.push({ id: b.id, x: b.x, y: b.y, angle: b.angle, flying: true });
        } else {
          updated.push(b);
        }
      }
      this.heartBursts = updated;
    }, 24);
    setTimeout(() => {
      if (!this.pageActive) {
        return;
      }
      this.heartBursts = this.heartBursts.filter((b: StoryHeartBurst) => b.id !== id);
    }, 760);
  }

  private resumeCurrentPlayback(): void {
    this.clearSingleTapTimer();
    Haptics.tap();
    if (this.playError !== '') {
      void this.playItemAt(this.currentIndex, true);
      return;
    }
    this.lastResumeTapMs = Date.now();
    if (this.avCtrl === null) {
      return;
    }
    const resumed: boolean = this.avCtrl.play();
    if (!resumed) {
      void this.playItemAt(this.currentIndex, true);
    }
  }

  private handleStageTap(): void {
    if (this.playError !== '') {
      this.clearSingleTapTimer();
      Haptics.tap();
      void this.playItemAt(this.currentIndex, true);
      return;
    }
    // 暂停态单击任意舞台区域 0ms 立即续播（避免 220ms 延时被连点/双击点赞吞掉导致无法继续播放）
    if (!this.isPlaying) {
      if (!this.firstFrameReady && this.isBuffering) {
        return;
      }
      if (Date.now() - this.lastResumeTapMs < 320) {
        return;
      }
      this.resumeCurrentPlayback();
      return;
    }
    // 刚恢复播放 320ms 内的第二次点击（如双击续播习惯）不误触重新暂停
    if (Date.now() - this.lastResumeTapMs < 320) {
      return;
    }
    if (this.singleTapTimer >= 0) {
      // 220ms 内再次点击判定为双击点赞 + 飘心动画，取消单击暂停
      this.clearSingleTapTimer();
      Haptics.confirm();
      this.spawnHeartAt(this.lastTouchX, this.lastTouchY);
      this.toggleLikeCurrent(true);
      return;
    }
    this.singleTapTimer = setTimeout(() => {
      this.singleTapTimer = -1;
      Haptics.tap();
      if (this.playError !== '') {
        void this.playItemAt(this.currentIndex, true);
      } else if (this.avCtrl !== null) {
        const ok: boolean = this.avCtrl.togglePlayPause();
        if (!ok) {
          void this.playItemAt(this.currentIndex, true);
        }
      }
    }, 220);
  }

  private toggleStoryDanmaku(): void {
    this.storyDanmakuOn = !this.storyDanmakuOn;
    Haptics.toggle(this.storyDanmakuOn);
    const cfg: AppSettings = PrefsStore.settings();
    cfg.storyDanmakuOn = this.storyDanmakuOn;
    PrefsStore.saveSettings(cfg);
    Toast.info(this.storyDanmakuOn ? '已开启竖屏弹幕' : '已关闭竖屏弹幕');
    if (this.storyDanmakuOn && this.currentCid > 0 && this.danmakus.length === 0) {
      void this.loadDanmakuFor(this.currentCid, this.sessionSeq);
    }
  }

  private async loadDanmakuFor(cid: number, seq: number): Promise<void> {
    if (cid <= 0) {
      return;
    }
    const list: DanmakuItem[] = await BiliDanmakuApi.fetchSegment(cid, 1);
    if (seq !== this.sessionSeq || !this.pageActive) {
      return;
    }
    this.danmakus = list;
    this.danmakuSeekRev += 1;
  }

  private resetStorySpeed(): void {
    this.speedLockedBySlide = false;
    this.longPressBoosting = false;
    this.longPressLockArmed = false;
    this.playbackSpeed = 1.0;
    if (this.avCtrl !== null) {
      this.avCtrl.setSpeed(1.0);
    }
  }

  aboutToAppear(): void {
    SafeArea.enterDarkSurface(this.darkBarToken);
    void SafeArea.setKeepScreenOn(true);
    this.storyDanmakuOn = PrefsStore.settings().storyDanmakuOn;
    this.commentSortMode = PrefsStore.settings().defaultCommentSort === 2 ? 2 : 3;

    this.avCtrl = new AvPlayerController({
      onStateChange: (st: string) => {
        this.isPlaying = st === 'playing';
        if (st === 'playing') {
          this.firstFrameReady = true;
          this.isBuffering = false;
          this.playError = '';
          this.clearStallWatchdog();
          this.flushPendingNextPrefetch();
        } else if (st === 'paused' || st === 'stopped') {
          this.isBuffering = false;
        }
      },
      onFirstFrame: () => {
        this.firstFrameReady = true;
        this.isBuffering = false;
        this.playError = '';
        this.clearStallWatchdog();
        this.flushPendingNextPrefetch();
      },
      onTimeUpdate: (ms: number) => {
        if (!this.isSeeking && !this.isPanSeeking) {
          this.currentMs = ms;
        }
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
        if (this.currentIndex + 1 < this.items.length) {
          this.swiperCtrl.showNext();
        } else if (this.avCtrl !== null) {
          this.avCtrl.seekTo(0);
          this.avCtrl.play();
        }
      },
      onError: (msg: string) => {
        if (!this.pageActive) {
          return;
        }
        this.clearStallWatchdog();
        this.isBuffering = false;
        this.isPlaying = false;
        this.playError = msg !== '' ? msg : '视频流加载失败';
      },
      onVideoSize: (w: number, h: number) => {
        if (w > 0 && h > 0) {
          this.videoW = w;
          this.videoH = h;
        }
      },
      onHdrStateChange: (isHdr: boolean) => {
        const allow: boolean = isHdr && PrefsStore.settings().hdrPlayEnabled;
        this.isHdrActive = allow;
        if (allow && this.pageActive) {
          SafeArea.enterWideGamut(this.wideGamutToken);
        } else {
          SafeArea.leaveWideGamut(this.wideGamutToken);
        }
      }
    });
    // 与 XComponent 挂载并行获取热池 AVPlayer，减少 Story 首条起播等待
    void this.avCtrl.ensureCreated();

    if (this.param.initialItems !== undefined && this.param.initialItems.length > 0) {
      this.items = this.param.initialItems.slice();
      this.currentIndex = this.param.startIndex !== undefined ? this.param.startIndex : 0;
      const first: VideoCardItem = this.items[this.currentIndex];
      if (first.width !== undefined && first.width > 0 && first.height !== undefined && first.height > 0) {
        this.videoW = first.width;
        this.videoH = first.height;
      }
      // 进页瞬间不等 XComponent 挂载即启动首条 playurl + 首段 RAM 预热
      if (first.bvid !== '') {
        PlayPreloadCache.warmVideo(first.bvid, first.cid, PrefsStore.settings().storyQuality, false);
      }
      // 传入单条竖屏视频时立即异步补齐后续 Story 流，确保立刻可上滑连刷
      if (this.items.length < 4) {
        void this.loadMoreFeed(first.aid);
      }
    } else {
      void this.loadMoreFeed(0);
    }
  }

  aboutToDisappear(): void {
    this.pageActive = false;
    this.clearSingleTapTimer();
    this.clearStallWatchdog();
    this.clearPendingNextPrefetch();
    this.sessionSeq += 1;
    void SafeArea.setKeepScreenOn(false);
    SafeArea.leaveWideGamut(this.wideGamutToken);
    SafeArea.leaveDarkSurface(this.darkBarToken, Tokens.isDark, Tokens.bg);
    if (this.avCtrl !== null) {
      this.avCtrl.silenceAndPauseNow(true);
      void this.avCtrl.release();
      this.avCtrl = null;
    }
  }

  private async loadMoreFeed(anchorAid: number): Promise<void> {
    if (this.loadingFeed) {
      return;
    }
    this.loadingFeed = true;
    const res: FeedResult = await BiliFeedApi.fetchStoryFeed(anchorAid);
    this.loadingFeed = false;
    if (res.items.length > 0) {
      const seen: Set<string> = new Set<string>();
      for (let i = 0; i < this.items.length; i++) {
        const k: string = this.items[i].bvid !== '' ? this.items[i].bvid : String(this.items[i].aid);
        seen.add(k);
      }
      const next: VideoCardItem[] = this.items.slice();
      for (let i = 0; i < res.items.length; i++) {
        const k: string = res.items[i].bvid !== '' ? res.items[i].bvid : String(res.items[i].aid);
        if (!seen.has(k)) {
          seen.add(k);
          next.push(res.items[i]);
        }
      }
      const wasEmpty: boolean = this.items.length === 0;
      this.items = next;
      if (wasEmpty && this.surfaceReady) {
        void this.playItemAt(0);
      } else if (wasEmpty && next.length > 0 && next[0].bvid !== '') {
        PlayPreloadCache.warmVideo(next[0].bvid, next[0].cid, PrefsStore.settings().storyQuality, false);
      }
    }
  }

  private async onSurfaceReady(sid: string): Promise<void> {
    if (this.avCtrl !== null) {
      await this.avCtrl.init(sid);
    }
    this.surfaceReady = true;
    if (this.items.length > 0) {
      void this.playItemAt(this.currentIndex);
    }
  }

  private async playItemAt(idx: number, forceFresh: boolean = false): Promise<void> {
    if (idx < 0 || idx >= this.items.length || this.avCtrl === null || !this.surfaceReady) {
      return;
    }
    const seq: number = ++this.sessionSeq;
    const item: VideoCardItem = this.items[idx];
    this.clearStallWatchdog();
    this.clearPendingNextPrefetch();
    this.lastResumeTapMs = 0;
    // 立即作废旧视频在途 prepare/error 回调并静音，杜绝切条或重试期间旧流报错串扰当前视频
    this.avCtrl.abortCurrentLoad();
    this.firstFrameReady = false;
    this.isBuffering = true;
    this.playError = '';
    this.currentMs = 0;
    this.danmakus = [];
    this.danmakuSeekRev += 1;
    this.currentCid = item.cid;
    if (PrefsStore.settings().speedResetPerVideo && this.playbackSpeed !== 1.0) {
      this.resetStorySpeed();
    }
    this.durationMs = item.duration * 1000;
    if (item.width !== undefined && item.width > 0 && item.height !== undefined && item.height > 0) {
      this.videoW = item.width;
      this.videoH = item.height;
    }

    let bvid: string = item.bvid;
    let cid: number = item.cid;
    const storyQn: number = PrefsStore.settings().storyQuality;
    // 手动重试跳过预热缓存重新拉取最新签名流地址；正常连刷优先消费已预热任务免等待
    const warm: WarmVideoEntry | null = (!forceFresh && bvid !== '') ? PlayPreloadCache.take(bvid, cid) : null;
    let stream: PlayStreamBundle | null = null;
    if (warm !== null) {
      if (cid <= 0 && warm.detailTask !== null) {
        const wd: VideoDetailModel | null = await warm.detailTask;
        if (seq !== this.sessionSeq) {
          return;
        }
        if (wd !== null) {
          bvid = wd.bvid !== '' ? wd.bvid : bvid;
          cid = wd.cid;
          if (wd.width !== undefined && wd.width > 0 && wd.height !== undefined && wd.height > 0) {
            this.videoW = wd.width;
            this.videoH = wd.height;
          }
          if (wd.duration > 0) {
            this.durationMs = wd.duration * 1000;
          }
        }
      }
      stream = await warm.streamTask;
      if (seq !== this.sessionSeq || this.avCtrl === null) {
        return;
      }
    }
    if (bvid === '' || cid <= 0) {
      const detail: VideoDetailModel | null = await BiliVideoApi.fetchDetail(bvid !== '' ? bvid : String(item.aid));
      if (seq !== this.sessionSeq) {
        return;
      }
      if (detail !== null) {
        bvid = detail.bvid;
        cid = detail.cid;
        if (detail.width !== undefined && detail.width > 0 && detail.height !== undefined && detail.height > 0) {
          this.videoW = detail.width;
          this.videoH = detail.height;
        }
        if (detail.duration > 0) {
          this.durationMs = detail.duration * 1000;
        }
      }
    }
    if (bvid === '' || cid <= 0) {
      this.isBuffering = false;
      this.playError = '无法获取该视频播放参数';
      return;
    }
    this.currentCid = cid;
    if (this.storyDanmakuOn) {
      void this.loadDanmakuFor(cid, seq);
    }
    if (stream === null) {
      stream = await BiliVideoApi.fetchPlayUrl(bvid, cid, storyQn);
    }
    if (seq !== this.sessionSeq || this.avCtrl === null) {
      return;
    }
    // 优先采用 DASH 视频流真实宽高，确保横屏视频绝不被错误裁成 9:16 竖屏拉伸
    if (stream !== null && stream.dashVideos.length > 0) {
      const tr = stream.dashVideos[0];
      if (tr.width > 0 && tr.height > 0) {
        this.videoW = tr.width;
        this.videoH = tr.height;
      }
    }
    const directMp4: string = stream !== null ? stream.durlFallbackUrl : '';
    const resolvedBvid: string = bvid;
    const resolvedCid: number = cid;
    const mp4FallbackResolver = (): Promise<string> => BiliVideoApi.fetchDirectMp4Url(resolvedBvid, resolvedCid, Math.min(storyQn, 64));
    this.playError = '';
    this.isBuffering = true;
    this.avCtrl.setMetadata(item.title, item.ownerName, item.cover, this.durationMs);
    this.armStallWatchdog(seq, resolvedBvid, resolvedCid, storyQn);
    if (stream !== null && (stream.dashVideos.length > 0 || directMp4 !== '')) {
      // 480P 及以下单轨直出免切轨抖动，同时挂载三级按需 MP4 懒兜底；手动重试强制重建干净 AVPlayer
      await this.avCtrl.playBundle(
        stream,
        storyQn,
        directMp4,
        0,
        this.pageActive,
        false,
        false,
        storyQn > 32,
        mp4FallbackResolver,
        forceFresh
      );
    } else {
      const fbMp4: string = await BiliVideoApi.fetchDirectMp4Url(resolvedBvid, resolvedCid, Math.min(storyQn, 64));
      if (seq !== this.sessionSeq || this.avCtrl === null) {
        return;
      }
      if (fbMp4 !== '') {
        await this.avCtrl.loadDirectUrl(fbMp4, 0, this.pageActive, forceFresh);
      } else {
        this.clearStallWatchdog();
        this.isBuffering = false;
        this.playError = '未能解析到可播放地址';
      }
    }
    // 当前条首帧就绪后再预热下一条的 playurl 与首段 RAM（不与当前条抢带宽），上滑秒开
    this.scheduleNextPrefetch(idx, seq);
    if (idx >= this.items.length - 3) {
      void this.loadMoreFeed(item.aid);
    }
  }

  private currentItem(): VideoCardItem | null {
    if (this.currentIndex >= 0 && this.currentIndex < this.items.length) {
      return this.items[this.currentIndex];
    }
    return null;
  }

  private isLiked(item: VideoCardItem): boolean {
    const key: string = item.bvid !== '' ? item.bvid : String(item.aid);
    return this.likedIds.indexOf(key) >= 0;
  }

  private isFaved(item: VideoCardItem): boolean {
    const key: string = item.bvid !== '' ? item.bvid : String(item.aid);
    return this.favedIds.indexOf(key) >= 0;
  }

  private async openFavCurrent(): Promise<void> {
    const it: VideoCardItem | null = this.currentItem();
    if (it === null) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可收藏到收藏夹');
      return;
    }
    Haptics.tap();
    const key: string = it.bvid !== '' ? it.bvid : String(it.aid);
    let aid: number = it.aid;
    if (aid <= 0 && it.bvid !== '') {
      const detail: VideoDetailModel | null = await BiliVideoApi.fetchDetail(it.bvid);
      if (detail !== null && detail.aid > 0) {
        aid = detail.aid;
      }
    }
    if (aid <= 0) {
      Toast.err('未能解析视频 ID，暂无法收藏');
      return;
    }
    this.favTargetAid = aid;
    this.favTargetKey = key;
    const mid: number = BiliHttp.cookieMid();
    if (mid <= 0) {
      Toast.err('登录态缺少用户 ID，请重新登录');
      return;
    }
    this.favLoading = true;
    const folders: FavFolderItem[] = await BiliUserApi.fetchFavFoldersWithFirstCovers(mid);
    this.favFolders = folders;
    this.favLoading = false;
    if (PrefsStore.settings().quickFavDefault && folders.length > 0) {
      const ok: boolean = await BiliVideoApi.favoriteVideo(aid, folders[0].id, false);
      if (ok) {
        if (this.favedIds.indexOf(key) < 0) {
          this.favedIds = this.favedIds.concat([key]);
        }
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
        Haptics.success();
        Toast.ok('已收藏至「' + folders[0].title + '」');
      } else {
        Toast.err('收藏失败，请稍后重试');
      }
      return;
    }
    this.favSheetOpen = true;
  }

  private applyFavToFolder(folder: FavFolderItem): void {
    if (this.favTargetAid <= 0) {
      return;
    }
    const key: string = this.favTargetKey;
    Haptics.confirm();
    void BiliVideoApi.favoriteVideo(this.favTargetAid, folder.id, false).then((ok: boolean) => {
      if (ok) {
        if (key !== '' && this.favedIds.indexOf(key) < 0) {
          this.favedIds = this.favedIds.concat([key]);
        }
        this.favSheetOpen = false;
        AppStorage.setOrCreate('mineAssetsTick', Date.now());
        Haptics.success();
        Toast.ok('已收藏至「' + folder.title + '」');
      } else {
        Toast.err('收藏失败，请稍后重试');
      }
    });
  }

  private isLongCommentText(content: string): boolean {
    if (content.length >= 160) {
      return true;
    }
    let breaks: number = 0;
    for (let i = 0; i < content.length; i++) {
      if (content.charAt(i) === '\n') {
        breaks += 1;
        if (breaks >= 5) {
          return true;
        }
      }
    }
    return false;
  }

  private isCommentExpanded(key: string): boolean {
    return this.expandedCommentIds.indexOf(key) >= 0;
  }

  private toggleCommentExpanded(key: string): void {
    Haptics.tick();
    const idx: number = this.expandedCommentIds.indexOf(key);
    const next: string[] = this.expandedCommentIds.slice();
    if (idx >= 0) {
      next.splice(idx, 1);
    } else {
      next.push(key);
    }
    this.expandedCommentIds = next;
  }

  private toggleLikeCurrent(forceLike: boolean = false): void {
    const it: VideoCardItem | null = this.currentItem();
    if (it === null || it.bvid === '') {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点赞互动');
      return;
    }
    const already: boolean = this.isLiked(it);
    const next: boolean = forceLike ? true : !already;
    if (already && forceLike) {
      Haptics.confirm();
      return;
    }
    if (next && PrefsStore.settings().likeHaptics) {
      Haptics.confirm();
    }
    const key: string = it.bvid !== '' ? it.bvid : String(it.aid);
    void BiliVideoApi.likeVideo(it.bvid, next).then((ok: boolean) => {
      if (ok) {
        if (next) {
          this.likedIds = this.likedIds.concat([key]);
          Toast.ok('点赞成功');
        } else {
          this.likedIds = this.likedIds.filter((k: string) => k !== key);
        }
      }
    });
  }

  private async pickStoryCommentPics(): Promise<void> {
    if (this.commentUploading) {
      return;
    }
    const next: UploadedDynPic[] | null = await pickAndUploadCommentPics(
      this.commentPics,
      9,
      (u: boolean) => { this.commentUploading = u; }
    );
    if (next !== null) {
      this.commentPics = next;
    }
  }

  private async pickStorySubPics(): Promise<void> {
    if (this.subReplyUploading) {
      return;
    }
    const next: UploadedDynPic[] | null = await pickAndUploadCommentPics(
      this.subReplyPics,
      9,
      (u: boolean) => { this.subReplyUploading = u; }
    );
    if (next !== null) {
      this.subReplyPics = next;
    }
  }

  private openCommentsCurrent(): void {
    const it: VideoCardItem | null = this.currentItem();
    if (it === null) {
      return;
    }
    Haptics.tap();
    const oid: string = it.aid > 0 ? String(it.aid) : it.bvid;
    this.commentOid = oid;
    this.comments = [];
    this.commentPage = 1;
    this.commentsHasMore = true;
    this.commentsLoadingMore = false;
    this.commentDraft = '';
    this.commentPics = [];
    this.commentUploading = false;
    this.commentEmoteOpen = false;
    this.expandedCommentIds = [];
    this.subRoot = null;
    this.subReplies = [];
    this.subReplyTarget = null;
    this.subReplyDraft = '';
    this.subReplyPics = [];
    this.subEmoteOpen = false;
    this.commentsLoading = true;
    this.commentSheetOpen = true;
    void this.loadStoryComments(true);
  }

  private async loadStoryComments(reset: boolean): Promise<void> {
    const oid: string = this.commentOid;
    if (oid === '') {
      this.commentsLoading = false;
      this.commentsLoadingMore = false;
      return;
    }
    if (reset) {
      this.commentPage = 1;
      this.commentsLoading = true;
      this.commentsHasMore = true;
    } else {
      if (this.commentsLoading || this.commentsLoadingMore || !this.commentsHasMore) {
        return;
      }
      this.commentsLoadingMore = true;
    }
    const reqPage: number = reset ? 1 : (this.commentPage + 1);
    const reqSort: number = this.commentSortMode;
    const list: CommentItem[] = await BiliVideoApi.fetchComments(oid, 1, reqPage, reqSort);
    if (this.commentOid !== oid || this.commentSortMode !== reqSort) {
      return;
    }
    if (reset) {
      this.comments = list;
      this.commentPage = 1;
      this.commentsHasMore = list.length >= 10;
      this.commentsLoading = false;
    } else {
      if (list.length > 0) {
        const seen: Set<string> = new Set<string>();
        for (let i = 0; i < this.comments.length; i++) {
          seen.add(this.comments[i].rpid);
        }
        const merged: CommentItem[] = this.comments.slice();
        let added: number = 0;
        for (let i = 0; i < list.length; i++) {
          if (!seen.has(list[i].rpid)) {
            seen.add(list[i].rpid);
            merged.push(list[i]);
            added += 1;
          }
        }
        this.comments = merged;
        this.commentPage = reqPage;
        this.commentsHasMore = added > 0 && list.length >= 10;
      } else {
        this.commentsHasMore = false;
      }
      this.commentsLoadingMore = false;
    }
  }

  private switchStoryCommentSort(mode: number): void {
    if (this.commentSortMode === mode) {
      return;
    }
    Haptics.tick();
    this.commentSortMode = mode;
    this.comments = [];
    void this.loadStoryComments(true);
  }

  private toggleStoryCommentLike(c: CommentItem, idx: number): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点赞评论');
      return;
    }
    const nextLike: boolean = !c.isLiked;
    Haptics.tap();
    void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, nextLike).then((ok: boolean) => {
      if (ok) {
        const arr: CommentItem[] = this.comments.slice();
        if (idx >= 0 && idx < arr.length) {
          const cur: CommentItem = arr[idx];
          arr[idx] = {
            rpid: cur.rpid, oid: cur.oid, type: cur.type, mid: cur.mid, uname: cur.uname,
            avatar: cur.avatar, level: cur.level, content: cur.content,
            likeCount: Math.max(0, cur.likeCount + (nextLike ? 1 : -1)),
            replyCount: cur.replyCount, isLiked: nextLike, isDisliked: false, ctime: cur.ctime,
            location: cur.location, isTop: cur.isTop, isUpOwner: cur.isUpOwner,
            subReplies: cur.subReplies, isGoods: cur.isGoods, images: cur.images
          };
          this.comments = arr;
        }
      } else {
        Toast.err('点赞失败');
      }
    });
  }

  private openStorySubReplies(c: CommentItem): void {
    Haptics.tap();
    this.subRoot = c;
    this.subReplyTarget = null;
    this.subReplyDraft = '';
    this.subReplyPics = [];
    this.subReplyUploading = false;
    this.subEmoteOpen = false;
    this.subReplies = c.subReplies.slice();
    this.subPage = 1;
    this.subHasMore = true;
    this.subLoadingMore = false;
    this.subLoading = true;
    const targetRpid: string = c.rpid;
    void BiliVideoApi.fetchSubComments(c.oid, c.type, c.rpid, 1).then((list: CommentItem[]) => {
      if (this.subRoot !== null && this.subRoot.rpid === targetRpid) {
        if (list.length > 0) {
          this.subReplies = list;
        }
        this.subHasMore = list.length >= 10;
        this.subLoading = false;
      }
    });
  }

  private async loadMoreStorySubReplies(): Promise<void> {
    if (this.subRoot === null || this.subLoading || this.subLoadingMore || !this.subHasMore) {
      return;
    }
    const root: CommentItem = this.subRoot;
    this.subLoadingMore = true;
    const nextPage: number = this.subPage + 1;
    const more: CommentItem[] = await BiliVideoApi.fetchSubComments(root.oid, root.type, root.rpid, nextPage);
    if (this.subRoot !== null && this.subRoot.rpid === root.rpid) {
      if (more.length > 0) {
        const seen: Set<string> = new Set<string>();
        for (let i = 0; i < this.subReplies.length; i++) {
          seen.add(this.subReplies[i].rpid);
        }
        const merged: CommentItem[] = this.subReplies.slice();
        let added: number = 0;
        for (let i = 0; i < more.length; i++) {
          if (!seen.has(more[i].rpid)) {
            seen.add(more[i].rpid);
            merged.push(more[i]);
            added += 1;
          }
        }
        this.subReplies = merged;
        this.subPage = nextPage;
        this.subHasMore = added > 0 && more.length >= 10;
      } else {
        this.subHasMore = false;
      }
    }
    this.subLoadingMore = false;
  }

  private toggleStorySubReplyLike(c: CommentItem, sIdx: number): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可点赞评论');
      return;
    }
    const nextLike: boolean = !c.isLiked;
    Haptics.tap();
    void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, nextLike).then((ok: boolean) => {
      if (ok) {
        const arr: CommentItem[] = this.subReplies.slice();
        if (sIdx >= 0 && sIdx < arr.length) {
          const cur: CommentItem = arr[sIdx];
          arr[sIdx] = {
            rpid: cur.rpid, oid: cur.oid, type: cur.type, mid: cur.mid, uname: cur.uname,
            avatar: cur.avatar, level: cur.level, content: cur.content,
            likeCount: Math.max(0, cur.likeCount + (nextLike ? 1 : -1)),
            replyCount: cur.replyCount, isLiked: nextLike, isDisliked: false, ctime: cur.ctime,
            location: cur.location, isTop: cur.isTop, isUpOwner: cur.isUpOwner,
            subReplies: cur.subReplies, isGoods: cur.isGoods, images: cur.images
          };
          this.subReplies = arr;
        }
      } else {
        Toast.err('点赞失败');
      }
    });
  }

  private submitStorySubReply(): void {
    if (this.subRoot === null) {
      return;
    }
    const raw: string = this.subReplyDraft.trim();
    if (raw === '' && this.subReplyPics.length === 0) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可回复评论');
      return;
    }
    if (this.subReplyUploading) {
      Toast.info('图片正在上传，请稍候...');
      return;
    }
    const root: CommentItem = this.subRoot;
    const target: CommentItem | null = this.subReplyTarget;
    const finalMsg: string = target !== null ? ('回复 @' + target.uname + ' :' + raw) : raw;
    const parentRpid: string = target !== null ? target.rpid : root.rpid;
    const pics: UploadedDynPic[] = this.subReplyPics.slice();
    Haptics.confirm();
    void BiliVideoApi.postComment(root.oid, root.type, finalMsg, root.rpid, parentRpid, pics).then((ok: boolean) => {
      if (ok) {
        this.subReplyDraft = '';
        this.subReplyPics = [];
        this.subReplyTarget = null;
        this.subEmoteOpen = false;
        Toast.ok(pics.length > 0 ? '带图回复已发送' : '回复已发送');
        void BiliVideoApi.fetchSubComments(root.oid, root.type, root.rpid, 1).then((list: CommentItem[]) => {
          if (this.subRoot !== null && this.subRoot.rpid === root.rpid) {
            this.subReplies = list;
            this.subPage = 1;
            this.subHasMore = list.length >= 10;
          }
        });
      } else {
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '回复发送失败');
      }
    });
  }

  private submitStoryComment(): void {
    const it: VideoCardItem | null = this.currentItem();
    const msg: string = this.commentDraft.trim();
    if (it === null || (msg === '' && this.commentPics.length === 0)) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可发表评论');
      return;
    }
    if (this.commentUploading) {
      Toast.info('图片正在上传，请稍候...');
      return;
    }
    const oid: string = this.commentOid !== '' ? this.commentOid : (it.aid > 0 ? String(it.aid) : it.bvid);
    const pics: UploadedDynPic[] = this.commentPics.slice();
    Haptics.confirm();
    void BiliVideoApi.postComment(oid, 1, msg, '', '', pics).then((ok: boolean) => {
      if (ok) {
        this.commentDraft = '';
        this.commentPics = [];
        this.commentEmoteOpen = false;
        Toast.ok(pics.length > 0 ? '带图评论已发送' : '评论已发送');
        void this.loadStoryComments(true);
      } else {
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '评论发送失败');
      }
    });
  }

  private openDetailCurrent(): void {
    const it: VideoCardItem | null = this.currentItem();
    if (it === null) {
      return;
    }
    Haptics.tap();
    this.pageActive = false;
    if (this.avCtrl !== null) {
      this.avCtrl.silenceAndPauseNow(false);
    }
    const resolvedCid: number = this.currentCid > 0 ? this.currentCid : it.cid;
    if (it.bvid !== '') {
      PlayPreloadCache.warmVideo(it.bvid, resolvedCid);
    }
    const p: PlayerRouteParam = {
      bvid: it.bvid,
      aid: it.aid,
      cid: resolvedCid,
      title: it.title,
      cover: it.cover,
      ownerName: it.ownerName,
      ownerMid: it.ownerMid,
      ownerFace: it.ownerFace,
      duration: it.duration,
      startMs: this.currentMs
    };
    this.stack.pushPathByName('player', p);
  }

  private storyRenderBox(): VideoRenderBox {
    // 默认严格使用 'fit' 原比例完整显示（普通 20:9 手机与 Pura X 16:10 阔折叠均零裁切，绝不丢失左右或上下画面内容）；双指捏合可按需切换铺满
    const mode: string = this.storyFillMode ? 'fill' : 'fit';
    return computeVideoRenderBox(this.stageW, this.stageH, this.videoW, this.videoH, mode);
  }

  private submitStoryDanmaku(): void {
    const it: VideoCardItem | null = this.currentItem();
    const txt: string = this.dmDraft.trim();
    if (it === null || txt === '') {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可发送弹幕');
      return;
    }
    if (this.currentCid <= 0) {
      return;
    }
    Haptics.confirm();
    const cid: number = this.currentCid;
    const bvid: string = it.bvid;
    const posMs: number = Math.max(0, Math.floor(this.currentMs));
    void BiliDanmakuApi.sendDanmaku(bvid, cid, txt, posMs).then((ok: boolean) => {
      if (ok) {
        this.dmDraft = '';
        this.dmComposeOpen = false;
        if (!this.storyDanmakuOn) {
          this.storyDanmakuOn = true;
        }
        const localItem: DanmakuItem = {
          id: 'local_s_' + Date.now(),
          progressMs: posMs + 60,
          mode: 1,
          fontSize: 25,
          colorHex: '#FFFFFF',
          content: txt,
          weight: 10
        };
        this.danmakus = this.danmakus.concat([localItem]);
        Toast.ok('弹幕已发送');
      } else {
        Toast.err('发送弹幕失败');
      }
    });
  }

  @Builder
  storyDanmakuSheet() {
    Column({ space: 12 }) {
      Text('发一条弹幕')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')
      Row({ space: 8 }) {
        TextInput({ text: this.dmDraft, placeholder: '发个友善的弹幕见证当下...' })
          .layoutWeight(1)
          .height(40)
          .fontSize(Tokens.fsBody)
          .fontColor(Tokens.fg)
          .placeholderColor(Tokens.dim2)
          .backgroundColor(Tokens.surface2)
          .borderRadius(Tokens.rPill)
          .padding({ left: 14, right: 14 })
          .onChange((v: string) => { this.dmDraft = v; })
          .onSubmit(() => { this.submitStoryDanmaku(); })
        Text('发送')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 16, right: 16, top: 10, bottom: 10 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .onClick(() => { this.submitStoryDanmaku(); })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: 24 })
    .backgroundColor(Tokens.bg)
  }

  @Builder
  storyFavSheet() {
    Column({ space: 10 }) {
      Text('收藏到收藏夹')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')
        .padding({ bottom: 2 })

      if (this.favLoading) {
        Row() {
          LoadingProgress().width(24).height(24).color(Tokens.accent)
        }
        .width('100%')
        .height(72)
        .justifyContent(FlexAlign.Center)
      } else if (this.favFolders.length === 0) {
        Text('暂未拉取到收藏夹，请确认账号登录状态')
          .fontSize(Tokens.fsFoot)
          .fontColor(Tokens.dim2)
          .padding({ top: 14, bottom: 14 })
      } else {
        Scroll() {
          Column({ space: 8 }) {
            ForEach(this.favFolders, (f: FavFolderItem) => {
              Row({ space: 10 }) {
                SymbolGlyph($r('sys.symbol.star_fill'))
                  .fontSize(17)
                  .fontColor([Tokens.accent])
                Column({ space: 2 }) {
                  Text(f.title)
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(f.mediaCount + ' 个内容')
                    .fontSize(11.5)
                    .fontColor(Tokens.dim2)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Text('收藏')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .onClick(() => {
                this.applyFavToFolder(f);
              })
            }, (f: FavFolderItem) => String(f.id))
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxHeight: 340 })
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 14, bottom: 26 })
    .backgroundColor(Tokens.bg)
  }

  @Builder
  storyActionRail(item: VideoCardItem) {
    Column({ space: 10 }) {
      Column({ space: 2.5 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.hand_thumbsup_fill'))
            .fontSize(20)
            .fontColor([this.isLiked(item) ? Tokens.accent : '#FFFFFF'])
        }
        .width(40)
        .height(40)
        .borderRadius(20)
        .backgroundColor('#59000000')
        Text(item.likeCount > 0 ? Format.count(item.likeCount) : '点赞')
          .fontSize(11)
          .fontColor('#FFFFFF')
      }
      .onClick(() => { this.toggleLikeCurrent(false); })

      Column({ space: 2.5 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.message_fill'))
            .fontSize(18.5)
            .fontColor(['#FFFFFF'])
        }
        .width(40)
        .height(40)
        .borderRadius(20)
        .backgroundColor('#59000000')
        Text('评论').fontSize(11).fontColor('#FFFFFF')
      }
      .onClick(() => { this.openCommentsCurrent(); })

      Column({ space: 2.5 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.star_fill'))
            .fontSize(20)
            .fontColor([this.isFaved(item) ? Tokens.accent : '#FFFFFF'])
        }
        .width(40)
        .height(40)
        .borderRadius(20)
        .backgroundColor('#59000000')
        Text('收藏').fontSize(11).fontColor('#FFFFFF')
      }
      .onClick(() => { void this.openFavCurrent(); })

      Column({ space: 2.5 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.info_circle'))
            .fontSize(19.5)
            .fontColor(['#FFFFFF'])
        }
        .width(40)
        .height(40)
        .borderRadius(20)
        .backgroundColor('#59000000')
        Text('详情').fontSize(11).fontColor('#FFFFFF')
      }
      .onClick(() => { this.openDetailCurrent(); })
    }
    .alignItems(HorizontalAlign.Center)
    .transition(SmartGrip.edgeTransition(SmartGrip.isLeft(this.smartGripOn, this.smartGripSide)))
  }

  @Builder
  storyCommentSheet() {
    Column({ space: 0 }) {
      if (this.subRoot !== null) {
        // 楼中楼全部回复视图（支持无限加载、按设置隐藏楼主原消息、点赞、带图/表情回复）
        Row({ space: 8 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(16)
              .fontColor([Tokens.fg])
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            Haptics.tick();
            this.subRoot = null;
            this.subReplyTarget = null;
            this.subEmoteOpen = false;
          })

          Column({ space: 2 }) {
            Text('回复 @' + PrefsStore.formatUpName(this.subRoot.mid, this.subRoot.uname))
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('共 ' + Math.max(this.subRoot.replyCount, this.subReplies.length) + ' 条回复')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(15)
              .fontColor([Tokens.dim])
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            this.subRoot = null;
            this.commentSheetOpen = false;
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 18, bottom: 10 })
        .border({ width: { bottom: 0.5 }, color: Tokens.lineSoft })

        if (this.subLoading && this.subReplies.length === 0) {
          Column() {
            LoadingProgress().width(28).height(28).color(Tokens.accent)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else if (this.subReplies.length === 0) {
          Column() {
            Text('暂无回复，来抢个沙发吧').fontSize(Tokens.fsFoot).fontColor(Tokens.dim2)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 12 }) {
            if (PrefsStore.settings().subReplyShowRoot && this.subRoot !== null) {
              ListItem() {
                Row({ space: 10 }) {
                  Image(this.subRoot.avatar)
                    .width(32).height(32).borderRadius(16).objectFit(ImageFit.Cover).backgroundColor(Tokens.surface2)
                  Column({ space: 4 }) {
                    Text(PrefsStore.formatUpName(this.subRoot.mid, this.subRoot.uname) + '（楼主）')
                      .fontSize(Tokens.fsCaption).fontWeight(FontWeight.Bold).fontColor(Tokens.fg)
                    RichEmoteText({
                      content: this.subRoot.content,
                      fontSizeVal: Tokens.fsBody,
                      fontColorVal: Tokens.fg,
                      lineHeightVal: 20
                    })
                    if (this.subRoot.images !== undefined && this.subRoot.images.length > 0) {
                      CommentImageStrip({
                        images: this.subRoot.images,
                        thumbSize: 70,
                        keyPrefix: 'ssubr_' + this.subRoot.rpid
                      })
                    }
                  }
                  .layoutWeight(1).alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 8, bottom: 10 })
                .backgroundColor(Tokens.surface2)
                .alignItems(VerticalAlign.Top)
              }
            }

            ForEach(this.subReplies, (sc: CommentItem, sIdx: number) => {
              ListItem() {
                Row({ space: 10 }) {
                  Image(sc.avatar)
                    .width(30)
                    .height(30)
                    .borderRadius(15)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(Tokens.surface2)
                    .onClick(() => {
                      if (sc.mid > 0) {
                        Haptics.tap();
                        this.commentSheetOpen = false;
                        const up: UpSpaceRouteParam = { mid: sc.mid, name: sc.uname, face: sc.avatar };
                        this.stack.pushPathByName('up_space', up);
                      }
                    })
                  Column({ space: 4 }) {
                    Row({ space: 6 }) {
                      Text(PrefsStore.formatUpName(sc.mid, sc.uname))
                        .fontSize(Tokens.fsCaption)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.dim)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (sc.level > 0) {
                        Text('LV' + sc.level)
                          .fontSize(9.5)
                          .fontColor('#FFFFFF')
                          .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(Tokens.levelBg)
                      }
                      Blank()
                      Text(Format.relativeTime(sc.ctime))
                        .fontSize(10.5)
                        .fontColor(Tokens.dim2)
                    }
                    .width('100%')

                    RichEmoteText({
                      content: sc.content,
                      fontSizeVal: Tokens.fsBody,
                      fontColorVal: Tokens.fg,
                      lineHeightVal: 20,
                      maxLinesVal: PrefsStore.settings().commentFoldLines > 0 && this.isLongCommentText(sc.content) && !this.isCommentExpanded('ssub_' + sc.rpid)
                        ? PrefsStore.settings().commentFoldLines : 0
                    })

                    if (PrefsStore.settings().commentFoldLines > 0 && this.isLongCommentText(sc.content)) {
                      Text(this.isCommentExpanded('ssub_' + sc.rpid) ? '收起' : '展开全文')
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.accent)
                        .onClick(() => { this.toggleCommentExpanded('ssub_' + sc.rpid); })
                    }

                    if (sc.images !== undefined && sc.images.length > 0) {
                      CommentImageStrip({
                        images: sc.images,
                        thumbSize: 70,
                        keyPrefix: 'ssimg_' + sc.rpid
                      })
                    }

                    Row({ space: 14 }) {
                      Row({ space: 4 }) {
                        SymbolGlyph(sc.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                          .fontSize(13)
                          .fontColor([sc.isLiked ? Tokens.accent : Tokens.dim2])
                        Text(sc.likeCount > 0 ? Format.count(sc.likeCount) : '赞')
                          .fontSize(11)
                          .fontColor(sc.isLiked ? Tokens.accent : Tokens.dim2)
                      }
                      .padding({ top: 3, bottom: 3, right: 6 })
                      .onClick(() => { this.toggleStorySubReplyLike(sc, sIdx); })

                      Text('回复')
                        .fontSize(11)
                        .fontColor(Tokens.dim2)
                        .padding({ top: 3, bottom: 3, left: 2, right: 6 })
                        .onClick(() => {
                          Haptics.tap();
                          this.subReplyTarget = sc;
                        })

                      if (sc.location !== '') {
                        Text(sc.location.replace('IP属地：', ''))
                          .fontSize(10.5)
                          .fontColor(Tokens.dim2)
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 2, bottom: 2 })
                .alignItems(VerticalAlign.Top)
              }
            }, (sc: CommentItem) => sc.rpid + '_' + (sc.isLiked ? '1' : '0') + '_' + sc.likeCount + '_' + (this.isCommentExpanded('ssub_' + sc.rpid) ? 'e' : 'c'))

            ListItem() {
              Row() {
                if (this.subLoadingMore) {
                  LoadingProgress().width(18).height(18).color(Tokens.accent)
                } else if (!this.subHasMore) {
                  Text('已显示全部回复').fontSize(11).fontColor(Tokens.dim2)
                } else {
                  Text('上滑加载更多回复').fontSize(11).fontColor(Tokens.dim2)
                }
              }
              .width('100%')
              .height(36)
              .justifyContent(FlexAlign.Center)
            }
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ top: 10, bottom: 6 })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .nestedScroll({
            scrollForward: NestedScrollMode.SELF_FIRST,
            scrollBackward: NestedScrollMode.SELF_FIRST
          })
          .onReachEnd(() => {
            void this.loadMoreStorySubReplies();
          })
        }

        Column({ space: 6 }) {
          if (this.subReplyTarget !== null) {
            Row({ space: 6 }) {
              Text('正在回复 @' + PrefsStore.formatUpName(this.subReplyTarget.mid, this.subReplyTarget.uname))
                .fontSize(11.5)
                .fontColor(Tokens.accent)
              Blank()
              Text('取消')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
                .onClick(() => { this.subReplyTarget = null; })
            }
            .width('100%')
          }
          CommentPicStrip({
            pics: this.subReplyPics,
            uploading: this.subReplyUploading,
            onRemove: (idx: number) => {
              const next: UploadedDynPic[] = this.subReplyPics.slice();
              next.splice(idx, 1);
              this.subReplyPics = next;
            },
            onAddMore: () => { void this.pickStorySubPics(); }
          })
          if (this.subEmoteOpen) {
            EmotePickerBar({
              onPick: (token: string) => {
                this.subReplyDraft = this.subReplyDraft + token;
              }
            })
          }
          Row({ space: 8 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.picture_on_square'))
                .fontSize(17)
                .fontColor([(this.subReplyPics.length > 0 || this.subReplyUploading) ? Tokens.accent : Tokens.dim])
            }
            .width(34)
            .height(34)
            .borderRadius(17)
            .backgroundColor(this.subReplyPics.length > 0 ? Tokens.accentSoft : Tokens.surface2)
            .onClick(() => {
              Haptics.tap();
              void this.pickStorySubPics();
            })

            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.face'))
                .fontSize(17)
                .fontColor([this.subEmoteOpen ? Tokens.accent : Tokens.dim])
            }
            .width(34)
            .height(34)
            .borderRadius(17)
            .backgroundColor(this.subEmoteOpen ? Tokens.accentSoft : Tokens.surface2)
            .onClick(() => {
              Haptics.tick();
              this.subEmoteOpen = !this.subEmoteOpen;
            })

            TextInput({
              text: this.subReplyDraft,
              placeholder: this.subReplyTarget !== null ? ('回复 @' + this.subReplyTarget.uname + '...') : '回复这条评论...'
            })
              .layoutWeight(1)
              .height(38)
              .fontSize(Tokens.fsBody)
              .fontColor(Tokens.fg)
              .placeholderColor(Tokens.dim2)
              .backgroundColor(Tokens.surface2)
              .borderRadius(Tokens.rPill)
              .padding({ left: 14, right: 14 })
              .onChange((v: string) => { this.subReplyDraft = v; })
              .onSubmit(() => { this.submitStorySubReply(); })
            Text('发送')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
              .padding({ left: 14, right: 14, top: 9, bottom: 9 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .onClick(() => { this.submitStorySubReply(); })
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 6, bottom: 18 })
        .border({ width: { top: 0.5 }, color: Tokens.lineSoft })
      } else {
        // 主评论列表（支持无限分页上滑加载、按热度/按时间排序、点赞、内联热评预览与点击进入楼中楼）
        Row({ space: 8 }) {
          Text('评论 ' + (this.comments.length > 0 ? String(this.comments.length) : ''))
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)

          Row({ space: 4 }) {
            Text('按热度')
              .fontSize(11.5)
              .fontWeight(this.commentSortMode === 3 ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.commentSortMode === 3 ? Tokens.accent : Tokens.dim2)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.commentSortMode === 3 ? Tokens.accentSoft : Color.Transparent)
              .onClick(() => { this.switchStoryCommentSort(3); })
            Text('按时间')
              .fontSize(11.5)
              .fontWeight(this.commentSortMode === 2 ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.commentSortMode === 2 ? Tokens.accent : Tokens.dim2)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.commentSortMode === 2 ? Tokens.accentSoft : Color.Transparent)
              .onClick(() => { this.switchStoryCommentSort(2); })
          }

          Blank()
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(15)
              .fontColor([Tokens.dim])
          }
          .width(32)
          .height(32)
          .borderRadius(16)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            this.commentSheetOpen = false;
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 18, bottom: 10 })
        .border({ width: { bottom: 0.5 }, color: Tokens.lineSoft })

        if (this.commentsLoading) {
          Column() {
            LoadingProgress().width(28).height(28).color(Tokens.accent)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else if (this.comments.length === 0) {
          Column() {
            Text('暂无评论，来抢个沙发').fontSize(Tokens.fsFoot).fontColor(Tokens.dim2)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else {
          List({ space: 14 }) {
            ForEach(this.comments, (c: CommentItem, cIdx: number) => {
              ListItem() {
                Row({ space: 10 }) {
                  Image(c.avatar)
                    .width(32)
                    .height(32)
                    .borderRadius(16)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(Tokens.surface2)
                    .onClick(() => {
                      if (c.mid > 0) {
                        Haptics.tap();
                        this.commentSheetOpen = false;
                        const up: UpSpaceRouteParam = { mid: c.mid, name: c.uname, face: c.avatar };
                        this.stack.pushPathByName('up_space', up);
                      }
                    })
                  Column({ space: 4 }) {
                    Row({ space: 6 }) {
                      Text(PrefsStore.formatUpName(c.mid, c.uname))
                        .fontSize(Tokens.fsCaption)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.dim)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (c.isUpOwner) {
                        Text('UP')
                          .fontSize(9)
                          .fontWeight(FontWeight.Bold)
                          .fontColor('#FFFFFF')
                          .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(Tokens.accent)
                      }
                      if (c.level > 0) {
                        Text('LV' + c.level)
                          .fontSize(9.5)
                          .fontColor('#FFFFFF')
                          .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(Tokens.levelBg)
                      }
                      Blank()
                      Text(Format.relativeTime(c.ctime)).fontSize(10.5).fontColor(Tokens.dim2)
                    }
                    .width('100%')

                    RichEmoteText({
                      content: c.content,
                      fontSizeVal: Tokens.fsBody,
                      fontColorVal: Tokens.fg,
                      lineHeightVal: 20,
                      maxLinesVal: PrefsStore.settings().commentFoldLines > 0 && this.isLongCommentText(c.content) && !this.isCommentExpanded('sm_' + c.rpid)
                        ? PrefsStore.settings().commentFoldLines : 0
                    })

                    if (PrefsStore.settings().commentFoldLines > 0 && this.isLongCommentText(c.content)) {
                      Text(this.isCommentExpanded('sm_' + c.rpid) ? '收起' : '展开全文')
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.accent)
                        .onClick(() => { this.toggleCommentExpanded('sm_' + c.rpid); })
                    }

                    if (c.images !== undefined && c.images.length > 0) {
                      CommentImageStrip({
                        images: c.images,
                        thumbSize: 72,
                        keyPrefix: 'simg_' + c.rpid
                      })
                    }

                    Row({ space: 14 }) {
                      Row({ space: 4 }) {
                        SymbolGlyph(c.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                          .fontSize(13.5)
                          .fontColor([c.isLiked ? Tokens.accent : Tokens.dim2])
                        Text(c.likeCount > 0 ? Format.count(c.likeCount) : '赞')
                          .fontSize(11)
                          .fontColor(c.isLiked ? Tokens.accent : Tokens.dim2)
                      }
                      .padding({ top: 3, bottom: 3, right: 6 })
                      .onClick(() => { this.toggleStoryCommentLike(c, cIdx); })

                      Row({ space: 4 }) {
                        SymbolGlyph($r('sys.symbol.message'))
                          .fontSize(13)
                          .fontColor([Tokens.dim2])
                        Text(c.replyCount > 0 ? String(c.replyCount) : '回复')
                          .fontSize(11)
                          .fontColor(Tokens.dim2)
                      }
                      .padding({ top: 3, bottom: 3, left: 2, right: 6 })
                      .onClick(() => { this.openStorySubReplies(c); })

                      if (c.location !== '') {
                        Text(c.location.replace('IP属地：', ''))
                          .fontSize(10.5)
                          .fontColor(Tokens.dim2)
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    // 楼中楼预览卡片（点击直接展开全部楼中楼回复）
                    if (c.subReplies.length > 0 || c.replyCount > 0) {
                      Column({ space: 4 }) {
                        ForEach(c.subReplies.slice(0, 2), (sr: CommentItem) => {
                          RichEmoteText({
                            content: PrefsStore.formatUpName(sr.mid, sr.uname) + '：' + sr.content,
                            fontSizeVal: 12,
                            fontColorVal: Tokens.dim,
                            lineHeightVal: 17,
                            maxLinesVal: 2
                          })
                        }, (sr: CommentItem) => 'sprv_' + sr.rpid)

                        Row({ space: 2 }) {
                          Text('共 ' + Math.max(c.replyCount, c.subReplies.length) + ' 条回复')
                            .fontSize(11.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(Tokens.accent)
                          SymbolGlyph($r('sys.symbol.chevron_right'))
                            .fontSize(11)
                            .fontColor([Tokens.accent])
                        }
                        .padding({ top: 1 })
                      }
                      .width('100%')
                      .padding({ left: 10, right: 10, top: 8, bottom: 8 })
                      .margin({ top: 2 })
                      .borderRadius(Tokens.rMd)
                      .backgroundColor(Tokens.surface2)
                      .alignItems(HorizontalAlign.Start)
                      .onClick(() => { this.openStorySubReplies(c); })
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 2, bottom: 2 })
                .alignItems(VerticalAlign.Top)
              }
            }, (c: CommentItem) => c.rpid + '_' + (c.isLiked ? '1' : '0') + '_' + c.likeCount + '_' + (this.isCommentExpanded('sm_' + c.rpid) ? 'e' : 'c'))

            ListItem() {
              Row() {
                if (this.commentsLoadingMore) {
                  LoadingProgress().width(18).height(18).color(Tokens.accent)
                } else if (!this.commentsHasMore) {
                  Text('已加载全部评论').fontSize(11).fontColor(Tokens.dim2)
                } else {
                  Text('上滑加载更多评论').fontSize(11).fontColor(Tokens.dim2)
                }
              }
              .width('100%')
              .height(40)
              .justifyContent(FlexAlign.Center)
            }
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ top: 10, bottom: 6 })
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .nestedScroll({
            scrollForward: NestedScrollMode.SELF_FIRST,
            scrollBackward: NestedScrollMode.SELF_FIRST
          })
          .onReachEnd(() => {
            void this.loadStoryComments(false);
          })
        }

        Column({ space: 6 }) {
          CommentPicStrip({
            pics: this.commentPics,
            uploading: this.commentUploading,
            onRemove: (idx: number) => {
              const next: UploadedDynPic[] = this.commentPics.slice();
              next.splice(idx, 1);
              this.commentPics = next;
            },
            onAddMore: () => {
              void this.pickStoryCommentPics();
            }
          })
          if (this.commentEmoteOpen) {
            EmotePickerBar({
              onPick: (token: string) => {
                this.commentDraft = this.commentDraft + token;
              }
            })
          }
          Row({ space: 8 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.picture_on_square'))
                .fontSize(17)
                .fontColor([(this.commentPics.length > 0 || this.commentUploading) ? Tokens.accent : Tokens.dim])
            }
            .width(34)
            .height(34)
            .borderRadius(17)
            .backgroundColor(this.commentPics.length > 0 ? Tokens.accentSoft : Tokens.surface2)
            .onClick(() => {
              Haptics.tap();
              void this.pickStoryCommentPics();
            })

            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.face'))
                .fontSize(17)
                .fontColor([this.commentEmoteOpen ? Tokens.accent : Tokens.dim])
            }
            .width(34)
            .height(34)
            .borderRadius(17)
            .backgroundColor(this.commentEmoteOpen ? Tokens.accentSoft : Tokens.surface2)
            .onClick(() => {
              Haptics.tick();
              this.commentEmoteOpen = !this.commentEmoteOpen;
            })

            TextInput({ text: this.commentDraft, placeholder: '发一条友善的评论...' })
              .layoutWeight(1)
              .height(38)
              .fontSize(Tokens.fsBody)
              .fontColor(Tokens.fg)
              .placeholderColor(Tokens.dim2)
              .backgroundColor(Tokens.surface2)
              .borderRadius(Tokens.rPill)
              .padding({ left: 14, right: 14 })
              .onChange((v: string) => { this.commentDraft = v; })
              .onSubmit(() => { this.submitStoryComment(); })
            Text('发送')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
              .padding({ left: 14, right: 14, top: 9, bottom: 9 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .onClick(() => { this.submitStoryComment(); })
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 6, bottom: 18 })
        .border({ width: { top: 0.5 }, color: Tokens.lineSoft })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Tokens.bg)
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Center }) {
        // 底层单一复用的 XComponent 硬件播放舞台（按视频真实分辨率自适应，零拉伸）
        XComponent({
          id: 'balabala_story_surface',
          type: XComponentType.SURFACE,
          controller: this.xController
        })
          .width(this.storyRenderBox().w)
          .height(this.storyRenderBox().h)
          .hdrBrightness(this.isHdrActive ? 1.0 : 0.0)
          .onLoad(() => {
            const sid: string = this.xController.getXComponentSurfaceId();
            void this.onSurfaceReady(sid);
          })

        // 竖屏 60/120Hz 原生弹幕叠加层（仅覆盖顶部 36% 区域，不遮挡人物主体与底部文案）
        if (this.storyDanmakuOn && this.danmakus.length > 0) {
          DanmakuOverlay({
            items: this.danmakus,
            isPlaying: this.isPlaying,
            dmEnabled: this.storyDanmakuOn && !this.isBuffering && this.playError === '',
            seekRevision: this.danmakuSeekRev,
            currentMs: this.currentMs,
            playbackSpeed: this.playbackSpeed,
            opacityLevel: PrefsStore.settings().danmakuOpacity,
            fontScale: Math.max(0.85, PrefsStore.settings().danmakuFontScale * 0.92),
            displayArea: 0.36,
            speedScale: PrefsStore.settings().danmakuSpeed,
            lineHeightScale: PrefsStore.settings().danmakuLineHeight,
            blockScroll: PrefsStore.settings().danmakuBlockScroll,
            blockTop: PrefsStore.settings().danmakuBlockTop,
            blockBottom: true,
            blockColor: PrefsStore.settings().danmakuBlockColor,
            mergeDup: PrefsStore.settings().danmakuMergeDup,
            mergeScaleOn: PrefsStore.settings().danmakuMergeScaleOn,
            mergeThreshold: PrefsStore.settings().danmakuMergeThreshold,
            mergeRate: PrefsStore.settings().danmakuMergeRate,
            blockedWords: PrefsStore.settings().danmakuBlockedWords,
            blockedHashes: PrefsStore.settings().danmakuBlockedHashes
          })
            .width('100%')
            .height('100%')
            .padding({ top: this.topInset + 56 })
            .hitTestBehavior(HitTestMode.None)
        }

        // 上下滑动翻页控制层（透明手势 + 封面/文案叠层）
        if (this.items.length > 0) {
          Swiper(this.swiperCtrl) {
            ForEach(this.items, (item: VideoCardItem, idx: number) => {
              Stack({ alignContent: Alignment.BottomStart }) {
                // 非当前或首帧前显示清晰封面（默认严格 Contain 完整显示，与播放舞台一致零裁切零跳变）
                if (idx !== this.currentIndex || !this.firstFrameReady || this.playError !== '') {
                  Image(item.cover)
                    .width('100%')
                    .height('100%')
                    .objectFit(this.storyFillMode ? ImageFit.Cover : ImageFit.Contain)
                    .backgroundColor('#000000')
                }

                // 全屏竖屏交互热区：单击暂停、双击飘心点赞、长按 2x 调速/上滑锁定、横滑调进度(+上滑取消)，丝滑兼容 Swiper 上下切视频
                Row()
                  .width('100%')
                  .height('100%')
                  .backgroundColor('#01000000')
                  .onTouch((ev: TouchEvent) => {
                    if (ev.touches.length === 0) {
                      return;
                    }
                    const tx: number = ev.touches[0].x;
                    const ty: number = ev.touches[0].y;
                    if (ev.type === TouchType.Down) {
                      this.lastTouchX = tx;
                      this.lastTouchY = ty;
                      this.longPressStartX = tx;
                      this.longPressStartY = ty;
                      this.longPressLockArmed = false;
                    } else if (ev.type === TouchType.Move && this.longPressBoosting) {
                      const armed: boolean = (this.longPressStartY - ty) >= 44;
                      if (armed !== this.longPressLockArmed) {
                        this.longPressLockArmed = armed;
                        Haptics.tick();
                      }
                      const step: number = Math.round((tx - this.longPressStartX) / 52);
                      const nextIdx: number = Math.max(0, Math.min(STORY_SPEEDS.length - 1, this.longPressBaseIdx + step));
                      const nextSp: number = STORY_SPEEDS[nextIdx];
                      if (nextSp !== this.playbackSpeed) {
                        this.playbackSpeed = nextSp;
                        if (this.avCtrl !== null) {
                          this.avCtrl.setSpeed(nextSp);
                        }
                        Haptics.tick();
                      }
                    }
                  })
                  .gesture(
                    GestureGroup(GestureMode.Parallel,
                      LongPressGesture({ repeat: false, duration: 320 })
                        .onAction(() => {
                          if (!this.isPlaying || this.playError !== '') {
                            return;
                          }
                          this.clearSingleTapTimer();
                          Haptics.long();
                          if (!this.speedLockedBySlide) {
                            this.speedBeforeBoost = this.playbackSpeed;
                          }
                          this.longPressBoosting = true;
                          this.longPressLockArmed = false;
                          this.speedLockedBySlide = false;
                          const startSp: number = this.playbackSpeed > this.speedBeforeBoost ? this.playbackSpeed : 2.0;
                          let bIdx: number = 2;
                          for (let i = 0; i < STORY_SPEEDS.length; i++) {
                            if (STORY_SPEEDS[i] === startSp) {
                              bIdx = i;
                              break;
                            }
                          }
                          this.longPressBaseIdx = bIdx;
                          this.playbackSpeed = startSp;
                          if (this.avCtrl !== null) {
                            this.avCtrl.setSpeed(startSp);
                          }
                        })
                        .onActionEnd(() => {
                          if (this.longPressBoosting) {
                            const lockNow: boolean = this.longPressLockArmed;
                            this.longPressBoosting = false;
                            this.longPressLockArmed = false;
                            if (lockNow) {
                              this.speedLockedBySlide = true;
                              Haptics.success();
                              Toast.ok('已锁定 ' + this.playbackSpeed + 'x 倍速');
                            } else {
                              this.speedLockedBySlide = false;
                              this.playbackSpeed = this.speedBeforeBoost;
                              if (this.avCtrl !== null) {
                                this.avCtrl.setSpeed(this.speedBeforeBoost);
                              }
                            }
                          }
                        })
                        .onActionCancel(() => {
                          if (this.longPressBoosting) {
                            this.longPressBoosting = false;
                            this.longPressLockArmed = false;
                            this.speedLockedBySlide = false;
                            this.playbackSpeed = this.speedBeforeBoost;
                            if (this.avCtrl !== null) {
                              this.avCtrl.setSpeed(this.speedBeforeBoost);
                            }
                          }
                        }),
                      PanGesture({ direction: PanDirection.Horizontal, distance: 16 })
                        .onActionStart(() => {
                          if (this.longPressBoosting || this.durationMs <= 0) {
                            return;
                          }
                          this.clearSingleTapTimer();
                          this.isPanSeeking = true;
                          this.panSeekCancelArmed = false;
                          this.panStartMs = this.currentMs;
                          this.seekPreviewMs = this.currentMs;
                        })
                        .onActionUpdate((e: GestureEvent) => {
                          if (!this.isPanSeeking || this.durationMs <= 0) {
                            return;
                          }
                          const cancelNow: boolean = e.offsetY <= -48;
                          if (cancelNow !== this.panSeekCancelArmed) {
                            this.panSeekCancelArmed = cancelNow;
                            Haptics.tick();
                          }
                          if (!this.panSeekCancelArmed) {
                            const spanMs: number = Math.min(this.durationMs, 90000);
                            const deltaMs: number = (e.offsetX / Math.max(200, this.stageW)) * spanMs;
                            this.seekPreviewMs = Math.max(0, Math.min(this.durationMs, this.panStartMs + deltaMs));
                          }
                        })
                        .onActionEnd(() => {
                          if (!this.isPanSeeking) {
                            return;
                          }
                          const cancelled: boolean = this.panSeekCancelArmed;
                          this.isPanSeeking = false;
                          this.panSeekCancelArmed = false;
                          if (cancelled) {
                            Toast.info('已取消进度跳转');
                          } else {
                            this.currentMs = this.seekPreviewMs;
                            this.danmakuSeekRev += 1;
                            if (this.avCtrl !== null) {
                              this.avCtrl.seekTo(this.seekPreviewMs);
                            }
                          }
                        })
                        .onActionCancel(() => {
                          this.isPanSeeking = false;
                          this.panSeekCancelArmed = false;
                        }),
                      PinchGesture({ fingers: 2, distance: 12 })
                        .onActionEnd((e: GestureEvent) => {
                          if (e.scale > 1.15 && !this.storyFillMode) {
                            this.storyFillMode = true;
                            Haptics.tick();
                            Toast.info('已切换为全屏铺满');
                          } else if (e.scale < 0.88 && this.storyFillMode) {
                            this.storyFillMode = false;
                            Haptics.tick();
                            Toast.info('已恢复完整画面');
                          }
                        })
                    )
                  )
                  .onClick(() => {
                    this.handleStageTap();
                  })

                // 暂停大播放按钮（直接居中挂载并绑定点击，避免全屏 HitTestMode.None 外层+默认命中子容器阻断底层点击，点按 0ms 立即续播）
                if (idx === this.currentIndex && !this.isPlaying && !this.isBuffering && this.playError === '') {
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.play_fill'))
                      .fontSize(38)
                      .fontColor(['#E6FFFFFF'])
                  }
                  .width(72)
                  .height(72)
                  .borderRadius(36)
                  .backgroundColor('#66000000')
                  .border({ width: 1, color: '#33FFFFFF' })
                  .position({ x: '50%', y: '50%' })
                  .markAnchor({ x: 36, y: 36 })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
                  .onClick(() => {
                    this.resumeCurrentPlayback();
                  })
                }

                // 流加载失败容错面板（居中对齐，绝不卡死转圈）
                if (idx === this.currentIndex && this.playError !== '') {
                  Column() {
                    Column({ space: 12 }) {
                      Text(this.playError)
                        .fontSize(Tokens.fsFoot)
                        .fontColor('#FFFFFF')
                      Row({ space: 10 }) {
                        Text('重试')
                          .fontSize(Tokens.fsCaption)
                          .fontWeight(FontWeight.Medium)
                          .fontColor('#FFFFFF')
                          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor(Tokens.accent)
                          .onClick(() => {
                            void this.playItemAt(this.currentIndex, true);
                          })
                        if (this.currentIndex + 1 < this.items.length) {
                          Text('下一条')
                            .fontSize(Tokens.fsCaption)
                            .fontColor('#FFFFFF')
                            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor('#66FFFFFF')
                            .onClick(() => {
                              this.swiperCtrl.showNext();
                            })
                        }
                      }
                    }
                    .padding(18)
                    .borderRadius(Tokens.rCard)
                    .backgroundColor('#B8000000')
                  }
                  .width('100%')
                  .height('100%')
                  .justifyContent(FlexAlign.Center)
                  .alignItems(HorizontalAlign.Center)
                  .hitTestBehavior(HitTestMode.Transparent)
                }

                // 底部渐变信息 + 可拖动进度条 + 官方风格底栏（弹幕输入 + 弹幕开关）
                Column({ space: 6 }) {
                  Row({ space: 12 }) {
                    if (SmartGrip.isLeft(this.smartGripOn, this.smartGripSide)) {
                      this.storyActionRail(item)
                    }

                    Column({ space: 5 }) {
                      Row({ space: 8 }) {
                        if (item.ownerFace !== '') {
                          Image(item.ownerFace)
                            .width(32)
                            .height(32)
                            .borderRadius(16)
                            .objectFit(ImageFit.Cover)
                            .border({ width: 1.5, color: '#CCFFFFFF' })
                        }
                        Text('@' + item.ownerName)
                          .fontSize(Tokens.fsBody)
                          .fontWeight(FontWeight.Bold)
                          .fontColor('#FFFFFF')
                      }
                      .onClick(() => {
                        if (item.ownerMid > 0) {
                          Haptics.tap();
                          const up: UpSpaceRouteParam = { mid: item.ownerMid, name: item.ownerName, face: item.ownerFace };
                          this.stack.pushPathByName('up_space', up);
                        }
                      })

                      Text(item.title)
                        .fontSize(Tokens.fsSub)
                        .fontColor('#F2FFFFFF')
                        .maxLines(2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .lineHeight(20)

                      Text((item.viewCount > 0 ? (Format.count(item.viewCount) + '播放 · ') : '') + Format.duration(item.duration))
                        .fontSize(11.5)
                        .fontColor('#B3FFFFFF')
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)
                    .hitTestBehavior(HitTestMode.Transparent)

                    if (!SmartGrip.isLeft(this.smartGripOn, this.smartGripSide)) {
                      this.storyActionRail(item)
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Bottom)
                  .hitTestBehavior(HitTestMode.Transparent)

                  // 底部可拖动进度条
                  if (idx === this.currentIndex && this.durationMs > 0) {
                    Row({ space: 8 }) {
                      Text(Format.durationMs((this.isSeeking || this.isPanSeeking) ? this.seekPreviewMs : this.currentMs))
                        .fontSize(10.5)
                        .fontColor('#CCFFFFFF')
                      Slider({
                        value: (this.isSeeking || this.isPanSeeking) ? this.seekPreviewMs : this.currentMs,
                        min: 0,
                        max: Math.max(1000, this.durationMs),
                        style: SliderStyle.OutSet
                      })
                        .layoutWeight(1)
                        .trackThickness(2.5)
                        .trackColor('#4DFFFFFF')
                        .selectedColor(Tokens.accent)
                        .blockColor('#FFFFFF')
                        .onChange((val: number, mode: SliderChangeMode) => {
                          if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                            this.isSeeking = true;
                            this.seekPreviewMs = val;
                          } else {
                            this.isSeeking = false;
                            this.currentMs = val;
                            this.danmakuSeekRev += 1;
                            if (this.avCtrl !== null) {
                              this.avCtrl.seekTo(val);
                            }
                          }
                        })
                      Text(Format.durationMs(this.durationMs))
                        .fontSize(10.5)
                        .fontColor('#CCFFFFFF')
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                  }

                  // 官方同款底部弹幕输入与开关栏（将弹幕开关从右侧移至底栏，降低点赞/评论高度至自然拇指区）
                  Row({ space: 8 }) {
                    Row() {
                      Text('发个友善的弹幕见证当下')
                        .fontSize(12)
                        .fontColor('#99FFFFFF')
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1)
                      Text(this.storyDanmakuOn ? '弹' : '弹关')
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(this.storyDanmakuOn ? Tokens.accent : '#99FFFFFF')
                        .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.storyDanmakuOn ? '#33FB7299' : '#26FFFFFF')
                        .onClick(() => {
                          this.toggleStoryDanmaku();
                        })
                    }
                    .layoutWeight(1)
                    .height(34)
                    .padding({ left: 13, right: 6 })
                    .borderRadius(17)
                    .backgroundColor('#2BFFFFFF')
                    .alignItems(VerticalAlign.Center)
                    .onClick(() => {
                      Haptics.tap();
                      this.dmComposeOpen = true;
                    })
                  }
                  .width('100%')
                  .padding({ top: 2 })
                }
                .width('100%')
                .padding({ left: 14, right: 12, top: 36, bottom: this.bottomInset + 8 })
                .linearGradient({
                  angle: 180,
                  colors: [['#00000000', 0.0], ['#CC000000', 1.0]]
                })
                .hitTestBehavior(HitTestMode.Transparent)
              }
              .width('100%')
              .height('100%')
            }, (item: VideoCardItem) => item.id)
          }
          .index(this.currentIndex)
          .vertical(true)
          .loop(false)
          .cachedCount(1)
          .indicator(false)
          .width('100%')
          .height('100%')
          .onChange((idx: number) => {
            this.clearSingleTapTimer();
            this.lastResumeTapMs = 0;
            this.currentIndex = idx;
            Haptics.soft();
            if (this.avCtrl !== null) {
              this.avCtrl.abortCurrentLoad();
            }
            void this.playItemAt(idx);
          })
        } else {
          LoadingProgress().width(36).height(36).color('#FFFFFF')
        }

        // 双击点赞飘心特效层
        ForEach(this.heartBursts, (hb: StoryHeartBurst) => {
          SymbolGlyph($r('sys.symbol.heart_fill'))
            .fontSize(82)
            .fontColor(['#FB7299'])
            .position({ x: hb.x - 41, y: hb.y - 41 })
            .rotate({ z: 1, angle: hb.angle })
            .scale({ x: hb.flying ? 1.38 : 0.45, y: hb.flying ? 1.38 : 0.45 })
            .translate({ y: hb.flying ? -84 : 0 })
            .opacity(hb.flying ? 0 : 1)
            .animation({ duration: 640, curve: Curve.EaseOut })
            .hitTestBehavior(HitTestMode.None)
        }, (hb: StoryHeartBurst) => 'hb_' + hb.id)

        // 全屏横滑进度 / 上滑取消预览 HUD
        if (this.isPanSeeking || this.isSeeking) {
          Column({ space: 4 }) {
            if (this.panSeekCancelArmed) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(14)
                  .fontColor(['#F87171'])
                Text('松手取消')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FCA5A5')
              }
            } else {
              Text(Format.durationMs(this.seekPreviewMs) + ' / ' + Format.durationMs(this.durationMs))
                .fontSize(18)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFFFFF')
              if (this.isPanSeeking) {
                Text('上滑取消')
                  .fontSize(11)
                  .fontColor('#B3FFFFFF')
              }
            }
          }
          .padding({ left: 18, right: 18, top: 10, bottom: 10 })
          .borderRadius(Tokens.rCard)
          .backgroundColor(this.panSeekCancelArmed ? '#D92B0F14' : '#C4000000')
          .border({ width: this.panSeekCancelArmed ? 1 : 0.5, color: this.panSeekCancelArmed ? '#EF4444' : '#33FFFFFF' })
          .hitTestBehavior(HitTestMode.None)
        }

        // 顶部倍速调速/锁速 HUD 浮层（严格居中适配任意屏幕宽度）
        if (this.longPressBoosting) {
          Column() {
            Column({ space: 5 }) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.forward_end_fill'))
                  .fontSize(14)
                  .fontColor(['#FFFFFF'])
                Text(this.longPressLockArmed
                  ? ('松手锁定 ' + this.playbackSpeed + 'x')
                  : (this.playbackSpeed + 'x'))
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
              }
              Row({ space: 8 }) {
                ForEach(STORY_SPEEDS, (sp: number) => {
                  Text(sp + 'x')
                    .fontSize(11)
                    .fontWeight(this.playbackSpeed === sp ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(this.playbackSpeed === sp ? Tokens.accent : '#A6FFFFFF')
                }, (sp: number) => 'ssp_' + sp)
              }
              Text(this.longPressLockArmed ? '已触发锁定区' : '左右调速 · 上滑锁定')
                .fontSize(10.5)
                .fontColor(this.longPressLockArmed ? Tokens.accent : '#CCFFFFFF')
            }
            .padding({ left: 16, right: 16, top: 8, bottom: 8 })
            .borderRadius(Tokens.rCard)
            .backgroundColor(this.longPressLockArmed ? '#CC111827' : '#BF000000')
            .border({ width: this.longPressLockArmed ? 1 : 0.5, color: this.longPressLockArmed ? Tokens.accent : '#38FFFFFF' })
            .alignItems(HorizontalAlign.Center)
          }
          .width('100%')
          .padding({ top: this.topInset + 54 })
          .alignItems(HorizontalAlign.Center)
          .position({ x: 0, y: 0 })
          .hitTestBehavior(HitTestMode.None)
        } else if (this.speedLockedBySlide) {
          Column() {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.lock_fill'))
                .fontSize(12)
                .fontColor([Tokens.accent])
              Text('锁定 ' + this.playbackSpeed + 'x · 恢复')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
            }
            .padding({ left: 13, right: 13, top: 7, bottom: 7 })
            .borderRadius(Tokens.rPill)
            .backgroundColor('#BF000000')
            .border({ width: 0.5, color: '#38FFFFFF' })
            .onClick(() => {
              Haptics.soft();
              this.resetStorySpeed();
              Toast.info('已恢复 1.0x 原速');
            })
          }
          .width('100%')
          .padding({ top: this.topInset + 54 })
          .alignItems(HorizontalAlign.Center)
          .position({ x: 0, y: 0 })
          .hitTestBehavior(HitTestMode.Transparent)
        }

        if (this.isBuffering && this.playError === '') {
          LoadingProgress().width(34).height(34).color('#FFFFFF').hitTestBehavior(HitTestMode.None)
        }

        // 左上角极简返回按钮（去除冗余「Story 竖屏连刷」标签，保持纯净观感）
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(20)
            .fontColor(['#FFFFFF'])
        }
        .width(38)
        .height(38)
        .borderRadius(19)
        .backgroundColor('#59000000')
        .position({ x: 14, y: this.topInset + 10 })
        .onClick(() => {
          Haptics.tap();
          this.pageActive = false;
          if (this.avCtrl !== null) {
            this.avCtrl.silenceAndPauseNow(true);
          }
          this.stack.pop();
        })

        // 独立 0x0 锚点挂载 Story 评论、收藏与发弹幕抽屉
        Row().width(0).height(0)
          .bindSheet($$this.commentSheetOpen, this.storyCommentSheet(), Mat.sheetOpts(this.hdsOn, '74%', () => {
            this.commentSheetOpen = false;
            this.subRoot = null;
          }))
        Row().width(0).height(0)
          .bindSheet($$this.favSheetOpen, this.storyFavSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.favSheetOpen = false;
          }))
        Row().width(0).height(0)
          .bindSheet($$this.dmComposeOpen, this.storyDanmakuSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.dmComposeOpen = false;
          }))
      }
      .width('100%')
      .height('100%')
      .clip(true)
      .backgroundColor('#000000')
      .onAreaChange((_o: Area, n: Area) => {
        const w: number = Number(n.width);
        const h: number = Number(n.height);
        if (Number.isFinite(w) && w > 100 && Number.isFinite(h) && h > 100) {
          this.stageW = w;
          this.stageH = h;
        }
      })
    }
    .hideTitleBar(true)
    .hideBackButton(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor('#000000')
    .onShown(() => {
      this.pageActive = true;
      SafeArea.enterDarkSurface(this.darkBarToken);
      if (this.isHdrActive) {
        SafeArea.enterWideGamut(this.wideGamutToken);
      }
      if (this.avCtrl !== null) {
        const st: string = this.avCtrl.getState();
        this.isPlaying = st === 'playing';
        if (st === 'paused' || st === 'prepared' || st === 'stopped') {
          this.isBuffering = false;
        }
      }
    })
    .onHidden(() => {
      this.pageActive = false;
      this.clearSingleTapTimer();
      SafeArea.leaveWideGamut(this.wideGamutToken);
      SafeArea.leaveDarkSurface(this.darkBarToken, Tokens.isDark, Tokens.bg);
      if (this.avCtrl !== null) {
        this.avCtrl.silenceAndPauseNow(false);
      }
    })
    .onBackPressed(() => {
      const openImg: string | undefined = AppStorage.get<string>('bigImg');
      if (openImg !== undefined && openImg !== '') {
        AppStorage.setOrCreate('bigImgCloseReq', Date.now());
        return true;
      }
      if (this.commentSheetOpen) {
        if (this.subRoot !== null) {
          this.subRoot = null;
        } else {
          this.commentSheetOpen = false;
        }
        return true;
      }
      if (this.favSheetOpen) {
        this.favSheetOpen = false;
        return true;
      }
      if (this.dmComposeOpen) {
        this.dmComposeOpen = false;
        return true;
      }
      this.pageActive = false;
      if (this.avCtrl !== null) {
        this.avCtrl.silenceAndPauseNow(true);
      }
      return false;
    })
  }
}
