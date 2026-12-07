import { audio, AVVolumePanel } from '@kit.AudioKit';
import { AVCastPicker, AVCastPickerStyle, avSession } from '@kit.AVSessionKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { Adaptive, BREAKPOINT_SM_END, isCompactHeight, isCompactWidth, resolveListColumns, resolvePagePad } from '../../common/Adaptive';
import { AiCommentFoldBar } from '../../common/AiCommentFoldBar';
import { FloatingBarSpec } from '../../common/Chrome';
import { DafeiyuCommentBanner } from '../../common/DafeiyuCommentBanner';
import { DiagLog } from '../../common/DiagLog';
import { AppCtx } from '../../common/AppCtx';
import { CommentImageStrip, CommentPicStrip, pickAndUploadCommentPics } from '../../common/CommentPicHelper';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroPlayerGeom, HeroPlayerHandler, HeroRectVp, HeroSourceSnapshot, HeroTransition } from '../../common/HeroTransition';
import { InAppPipHandoff, InAppPipManager } from '../../common/InAppPip';
import { Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { AiFlowGlow } from '../../common/MotionWidgets';
import { EmotePickerBar, RichEmoteText } from '../../common/RichEmoteText';
import { DeviceGravityOrient, SafeArea } from '../../common/SafeArea';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { SmartGrip } from '../../common/SmartGrip';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  ActiveContinuePayload,
  AiOutlinePart,
  AiSummaryItem,
  CommentItem,
  CommentJumpTarget,
  DanmakuItem,
  FansMedalItem,
  FavFolderItem,
  InAppPipPayload,
  LiveDanmakuMsg,
  LivePlayInfo,
  LiveQualityOption,
  LiveSuperChatMsg,
  OfflineCacheFolder,
  PlayerRouteParam,
  PlayStreamBundle,
  SearchRouteParam,
  SponsorSegment,
  StoryRouteParam,
  SubtitleCue,
  SubtitleTrackMeta,
  UpSpaceRouteParam,
  UploadedDynPic,
  VideoCardItem,
  VideoDetailModel,
  VideoHighEnergy,
  VideoNoteItem,
  VideoPagePart,
  VideoSeasonEpisode,
  VideoShotInfo,
  VideoViewPoint
} from '../../common/Types';
import { AiClientApi } from '../../core/api/AiClientApi';
import { BiliUserApi, OwnerCardStats } from '../../core/api/BiliUserApi';
import { BiliVideoApi, CommentFetchMeta, CommentThreadResult, isHdrQuality, liveQualityLabelOf, PlayerV2Meta, qualityBadgeText, qualityLabelOf } from '../../core/api/BiliVideoApi';
import { SponsorBlockApi } from '../../core/api/SponsorBlockApi';
import { DanmakuHitBridge, DanmakuOverlay } from '../../core/danmaku/DanmakuOverlay';
import {
  BiliDanmakuApi,
  DanmakuLikeStat,
  DanmakuSendResult,
  DanmakuThumbupResult
} from '../../core/danmaku/DanmakuProto';
import {
  DANMAKU_SEND_COLORS,
  DanmakuQuickPanel,
  DanmakuSendColor,
  danmakuColorHexOf
} from '../../core/danmaku/DanmakuSettingsPanel';
import { AiCommentGuard } from '../../core/filter/AiCommentGuard';
import { HomeFilterEngine, matchAnyPattern } from '../../core/filter/HomeFilterEngine';
import { LiveWsClient } from '../../core/live/LiveWsClient';
import { BiliHttp } from '../../core/net/BiliHttp';
import { avToBv, bvToAv } from '../../core/net/Md5';
import { NetUtil } from '../../core/net/NetUtil';
import { AvPlayerController, computeVideoRenderBox, PlayerCallbacks, VideoRenderBox } from '../../core/player/AvPlayerController';
import { LocalMpdServer } from '../../core/player/DashMpdBuilder';
import { PlayPreloadCache, WarmBangumiEntry, WarmVideoEntry } from '../../core/player/PlayPreloadCache';
import {
  resolveVideoShotFrame,
  VideoShotCache,
  VideoShotFrameLoc,
  VideoShotPreviewCanvas
} from '../../core/player/VideoShotPreview';
import {
  VR_FOV_DEFAULT,
  VR_PROJ_DUAL_EYE,
  VR_PROJ_PLANET,
  VR_PROJ_SPHERE,
  VrController,
  vrProjectionLabel
} from '../../core/player/VrController';
import { VrSurfaceView } from '../../core/player/VrSurfaceView';
import { CastManager, CastMediaRequest, CastStateSnapshot } from '../../core/cast/CastManager';
import { CastDevice } from '../../core/cast/DlnaCastClient';
import { HomeRcmdCache } from '../../core/storage/HomeRcmdCache';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { AiSubtitleChatView } from '../ai/AiChatSheet';
import {
  applyVideoNotInterested,
  filterListAfterNotInterested,
  VideoCardView,
  VideoNotInterestedReason
} from '../home/VideoCardView';

const SPEED_LIST: number[] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 3.0];
const LONG_SLIDE_SPEEDS: number[] = [0.5, 1.0, 1.25, 1.5, 2.0, 3.0];
const ASPECT_MODES: string[] = ['fit', 'fill', 'stretch', '16:9', '4:3', '1:1'];
const LOOP_MODES: string[] = ['pause', 'single', 'list', 'reverse', 'random'];
const AUTO_ROTATE_MODES: string[] = ['off', 'system', 'gravity'];
const SLEEP_MINUTES: number[] = [0, -1, 15, 30, 60, 120];
// 双指缩放范围：0.25x（缩小 4 倍 / -4x）~ 4.0x（放大 4 倍 / +4x）
const VIDEO_SCALE_MIN: number = 0.25;
const VIDEO_SCALE_MAX: number = 4.0;
const VIDEO_SCALE_SNAP_EPS: number = 0.05;
const AI_SUB_TABS: SegmentOption[] = [
  { id: 'summary', label: 'AI 总结' },
  { id: 'chat', label: 'AI 字幕问答' }
];
const COMMENT_SORT_TABS: SegmentOption[] = [
  { id: '3', label: '按热度' },
  { id: '2', label: '按时间' }
];

/** B 站同款平滑高能曲线 Canvas：紧贴进度条轨道上方绘制连续渐变波峰，并按精确播放比例无级分色 */
@Component
struct HighEnergyWaveView {
  @Prop @Watch('redraw') samples: number[] = [];
  @Prop @Watch('redraw') progressRatio: number = 0;
  @Prop @Watch('redraw') accentColor: string = '#FB7299';

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;
  private drawW: number = 0;
  private drawH: number = 0;

  private buildCurvePath(w: number, baseY: number, maxAmp: number, minAmp: number): void {
    const pts: number[] = this.samples;
    const n: number = pts.length;
    if (n < 2) {
      return;
    }
    const stepX: number = w / (n - 1);
    const xs: number[] = [];
    const ys: number[] = [];
    for (let i = 0; i < n; i++) {
      const v: number = Number.isFinite(pts[i]) ? Math.max(0, Math.min(1, pts[i])) : 0;
      const amp: number = minAmp + v * (maxAmp - minAmp);
      xs.push(i * stepX);
      ys.push(Math.max(1.2, baseY - amp));
    }
    this.ctx.beginPath();
    this.ctx.moveTo(0, baseY);
    this.ctx.lineTo(xs[0], ys[0]);
    for (let i = 1; i < n - 1; i++) {
      const midX: number = (xs[i] + xs[i + 1]) * 0.5;
      const midY: number = (ys[i] + ys[i + 1]) * 0.5;
      this.ctx.quadraticCurveTo(xs[i], ys[i], midX, midY);
    }
    this.ctx.lineTo(xs[n - 1], ys[n - 1]);
    this.ctx.lineTo(w, baseY);
    this.ctx.closePath();
  }

  private buildTopStrokePath(w: number, baseY: number, maxAmp: number, minAmp: number): void {
    const pts: number[] = this.samples;
    const n: number = pts.length;
    if (n < 2) {
      return;
    }
    const stepX: number = w / (n - 1);
    const xs: number[] = [];
    const ys: number[] = [];
    for (let i = 0; i < n; i++) {
      const v: number = Number.isFinite(pts[i]) ? Math.max(0, Math.min(1, pts[i])) : 0;
      const amp: number = minAmp + v * (maxAmp - minAmp);
      xs.push(i * stepX);
      ys.push(Math.max(1.2, baseY - amp));
    }
    this.ctx.beginPath();
    this.ctx.moveTo(xs[0], ys[0]);
    for (let i = 1; i < n - 1; i++) {
      const midX: number = (xs[i] + xs[i + 1]) * 0.5;
      const midY: number = (ys[i] + ys[i + 1]) * 0.5;
      this.ctx.quadraticCurveTo(xs[i], ys[i], midX, midY);
    }
    this.ctx.lineTo(xs[n - 1], ys[n - 1]);
  }

  private redraw(): void {
    if (!this.ready) {
      return;
    }
    const w: number = this.ctx.width > 0 ? this.ctx.width : this.drawW;
    const h: number = this.ctx.height > 0 ? this.ctx.height : this.drawH;
    if (w <= 4 || h <= 4) {
      return;
    }
    this.ctx.clearRect(0, 0, w, h);
    if (this.samples.length < 2) {
      return;
    }
    const baseY: number = h - 0.5;
    const maxAmp: number = Math.max(6, h - 2.5);
    const minAmp: number = 1.6;
    const ratio: number = Math.max(0, Math.min(1, Number.isFinite(this.progressRatio) ? this.progressRatio : 0));
    const splitX: number = w * ratio;

    // 1. 未播区域（右侧半透明柔白渐变填充 + 轮廓线）
    if (splitX < w) {
      this.ctx.save();
      this.ctx.beginPath();
      this.ctx.rect(splitX, 0, w - splitX, h);
      this.ctx.clip();
      const unplayedGrad: CanvasGradient = this.ctx.createLinearGradient(0, 0, 0, baseY);
      unplayedGrad.addColorStop(0.0, 'rgba(255, 255, 255, 0.46)');
      unplayedGrad.addColorStop(1.0, 'rgba(255, 255, 255, 0.10)');
      this.buildCurvePath(w, baseY, maxAmp, minAmp);
      this.ctx.fillStyle = unplayedGrad;
      this.ctx.fill();
      this.buildTopStrokePath(w, baseY, maxAmp, minAmp);
      this.ctx.strokeStyle = 'rgba(255, 255, 255, 0.72)';
      this.ctx.lineWidth = 1.1;
      this.ctx.stroke();
      this.ctx.restore();
    }

    // 2. 已播区域（左侧品牌主题色渐变填充 + 高亮脊线，精确对齐白点位置）
    if (splitX > 0.5) {
      this.ctx.save();
      this.ctx.beginPath();
      this.ctx.rect(0, 0, splitX, h);
      this.ctx.clip();
      const playedGrad: CanvasGradient = this.ctx.createLinearGradient(0, 0, 0, baseY);
      playedGrad.addColorStop(0.0, this.hexToRgba(this.accentColor, 0.68));
      playedGrad.addColorStop(1.0, this.hexToRgba(this.accentColor, 0.16));
      this.buildCurvePath(w, baseY, maxAmp, minAmp);
      this.ctx.fillStyle = playedGrad;
      this.ctx.fill();
      this.buildTopStrokePath(w, baseY, maxAmp, minAmp);
      this.ctx.strokeStyle = this.accentColor;
      this.ctx.lineWidth = 1.4;
      this.ctx.stroke();
      this.ctx.restore();
    }
  }

  private hexToRgba(hex: string, alpha: number): string {
    const clean: string = hex.replace('#', '').trim();
    const rgbHex: string = clean.length === 8 ? clean.substring(2) : clean;
    if (rgbHex.length === 6) {
      const r: number = parseInt(rgbHex.substring(0, 2), 16);
      const g: number = parseInt(rgbHex.substring(2, 4), 16);
      const b: number = parseInt(rgbHex.substring(4, 6), 16);
      if (Number.isFinite(r) && Number.isFinite(g) && Number.isFinite(b)) {
        return 'rgba(' + r + ', ' + g + ', ' + b + ', ' + alpha.toFixed(2) + ')';
      }
    }
    return 'rgba(251, 114, 153, ' + alpha.toFixed(2) + ')';
  }

  build() {
    Canvas(this.ctx)
      .width('100%')
      .height('100%')
      .onReady(() => {
        this.ready = true;
        this.redraw();
      })
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const nw: number = Number(newArea.width);
        const nh: number = Number(newArea.height);
        if (Number.isFinite(nw) && nw > 0) {
          this.drawW = nw;
        }
        if (Number.isFinite(nh) && nh > 0) {
          this.drawH = nh;
        }
        if (this.ready) {
          this.redraw();
        }
      })
  }
}

/** 进度条章节分段节点刻度层：与 Slider 轨道严格对齐，绘制高对比度分段刻度标记（零触控拦截） */
@Component
struct ChapterTrackMarkersView {
  @Prop @Watch('redraw') markerRatios: number[] = [];
  @Prop @Watch('redraw') progressRatio: number = 0;
  @Prop @Watch('redraw') activeChapterRatio: number = -1;
  @Prop @Watch('redraw') accentColor: string = '#FB7299';

  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private ready: boolean = false;
  private drawW: number = 0;
  private drawH: number = 0;

  private drawRoundRect(x: number, y: number, w: number, h: number, r: number): void {
    const rad: number = Math.min(r, w * 0.5, h * 0.5);
    this.ctx.beginPath();
    this.ctx.moveTo(x + rad, y);
    this.ctx.lineTo(x + w - rad, y);
    this.ctx.quadraticCurveTo(x + w, y, x + w, y + rad);
    this.ctx.lineTo(x + w, y + h - rad);
    this.ctx.quadraticCurveTo(x + w, y + h, x + w - rad, y + h);
    this.ctx.lineTo(x + rad, y + h);
    this.ctx.quadraticCurveTo(x, y + h, x, y + h - rad);
    this.ctx.lineTo(x, y + rad);
    this.ctx.quadraticCurveTo(x, y, x + rad, y);
    this.ctx.closePath();
  }

  private redraw(): void {
    if (!this.ready) {
      return;
    }
    const w: number = this.ctx.width > 0 ? this.ctx.width : this.drawW;
    const h: number = this.ctx.height > 0 ? this.ctx.height : this.drawH;
    if (w <= 8 || h <= 4) {
      return;
    }
    this.ctx.clearRect(0, 0, w, h);
    if (this.markerRatios.length === 0) {
      return;
    }
    const midY: number = h * 0.5;
    const thumbX: number = w * Math.max(0, Math.min(1, Number.isFinite(this.progressRatio) ? this.progressRatio : 0));
    for (let i = 0; i < this.markerRatios.length; i++) {
      const r: number = this.markerRatios[i];
      if (!Number.isFinite(r) || r <= 0.005 || r >= 0.995) {
        continue;
      }
      const x: number = w * r;
      // 避开当前拖拽/播放圆点正中心，保持滑块清晰不被切穿
      if (Math.abs(x - thumbX) < 6.5) {
        continue;
      }
      const isCurrentEdge: boolean = this.activeChapterRatio > 0 && Math.abs(r - this.activeChapterRatio) < 0.002;
      const tickW: number = isCurrentEdge ? 2.6 : 2.0;
      const tickH: number = isCurrentEdge ? 8.0 : 6.2;
      // 深色外缘切口保证任意明暗画面下均有清晰节点边界
      this.drawRoundRect(x - (tickW + 1.4) * 0.5, midY - (tickH + 1.4) * 0.5, tickW + 1.4, tickH + 1.4, 1.4);
      this.ctx.fillStyle = 'rgba(0, 0, 0, 0.72)';
      this.ctx.fill();
      // 节点高亮主色
      this.drawRoundRect(x - tickW * 0.5, midY - tickH * 0.5, tickW, tickH, 1.0);
      this.ctx.fillStyle = isCurrentEdge ? '#FFFFFF' : (r <= this.progressRatio ? '#FFF5F8' : 'rgba(255, 255, 255, 0.92)');
      this.ctx.fill();
    }
  }

  build() {
    Canvas(this.ctx)
      .width('100%')
      .height('100%')
      .onReady(() => {
        this.ready = true;
        this.redraw();
      })
      .onAreaChange((_oldArea: Area, newArea: Area) => {
        const nw: number = Number(newArea.width);
        const nh: number = Number(newArea.height);
        if (Number.isFinite(nw) && nw > 0) {
          this.drawW = nw;
        }
        if (Number.isFinite(nh) && nh > 0) {
          this.drawH = nh;
        }
        if (this.ready) {
          this.redraw();
        }
      })
  }
}

/** 播放工具箱快捷功能磁贴（独立 @Component + @Prop 确保 @State 切换时高亮状态实时刷新） */
@Component
struct PlayerMoreToolTile {
  sym: Resource = $r('sys.symbol.gearshape');
  @Prop label: string = '';
  @Prop active: boolean = false;
  onTap: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Column({ space: 5 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(this.sym)
          .fontSize(20)
          .fontColor([this.active ? Tokens.accentInk : Tokens.fg])
      }
      .width(42)
      .height(42)
      .borderRadius(21)
      .backgroundColor(this.active ? Tokens.accent : Tokens.surface2)
      Text(this.label)
        .fontSize(11)
        .fontWeight(this.active ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.active ? Tokens.accent : Tokens.dim)
        .maxLines(1)
    }
    .width('25%')
    .margin({ bottom: 10 })
    .alignItems(HorizontalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      this.onTap();
    })
  }
}

const MAX_VIDEO_HISTORY_DEPTH: number = 50;

interface PlayerHistoryEntry {
  bvid: string;
  aid: number;
  cid: number;
  title: string;
  cover: string;
  ownerName: string;
  ownerMid: number;
  ownerFace: string;
  duration: number;
  viewCount: number;
  danmakuCount: number;
  likeCount: number;
  pubdate: number;
  tname: string;
  resumeMs: number;
  videoWidth: number;
  videoHeight: number;
  is360: boolean;
  isBangumi: boolean;
  seasonId: number;
  epId: number;
  playlistIdx: number;
  activeTab: string;
  wasRootVideo: boolean;
  detailSnapshot: VideoDetailModel | null;
  relatedSnapshot: VideoCardItem[];
}

function buildPlayerPanelTabs(cfg: AppSettings, isBangumi: boolean = false): SegmentOption[] {
  const out: SegmentOption[] = [{ id: 'intro', label: '简介' }];
  const hideComments: boolean = isBangumi ? cfg.hideBangumiComments : cfg.hideVideoComments;
  const order: string[] = cfg.infoPanelTabs.length > 0 ? cfg.infoPanelTabs : ['comments', 'ai'];
  for (let i = 0; i < order.length; i++) {
    const id: string = order[i];
    if (id === 'comments') {
      if (!hideComments) {
        out.push({ id: 'comments', label: '评论' });
      }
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
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('winMetricsRev') @Watch('onWindowMetricsChange') winMetricsRev: number = 0;
  @StorageLink('foldChangeRev') @Watch('onFoldChange') foldChangeRev: number = 0;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('playerPanelImmersive') playerPanelImmersive: boolean = false;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('darkCoverDim') darkCoverDim: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('smartGripOn') smartGripOn: boolean = false;
  @StorageLink('smartGripSide') smartGripSide: string = 'right';
  @StorageLink('settingsRev') @Watch('onGlobalSettingsRev') settingsRev: number = 0;
  @StorageLink('appForegroundResumeTick') @Watch('onAppForegroundResume') appForegroundResumeTick: number = 0;
  @StorageLink('aiCommentFilterMode') aiCommentFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  @StorageLink('aiCommentThreshold') aiCommentThreshold: number = PrefsStore.settings().aiCommentThreshold;
  @StorageLink('aiCommentAvatarScan') aiCommentAvatarScan: boolean = PrefsStore.settings().aiCommentAvatarScan;
  @StorageLink('dafeiyuShowCount') dafeiyuShowCount: boolean = PrefsStore.settings().dafeiyuShowCount;
  @StorageLink('dafeiyuStatsTick') dafeiyuStatsTick: number = 0;

  // 播放状态
  @State private currentBvid: string = '';
  @State private currentAid: number = 0;
  @State private currentCid: number = 0;
  @State private detail: VideoDetailModel | null = null;
  @State private related: VideoCardItem[] = [];
  @State private streamBundle: PlayStreamBundle | null = null;
  @State private currentQuality: number = 80;
  @State private isHdrActive: boolean = false;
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
  @State private infoPanelMounted: boolean = true;
  @State private controlsVisible: boolean = true;
  @State private aspectMode: string = 'fit'; // 'fit' | 'fill' | 'stretch' | '16:9' | '4:3' | '1:1'
  @State private stageW: number = 390;
  @State private stageH: number = 220;
  @State private videoW: number = 16;
  @State private videoH: number = 9;
  @State private videoMirrored: boolean = false;
  // 一镜到底共享元素转场态（仅在 PUSH/POP 约 300ms 转场期间激活，播放期零额外开销）
  @State private heroActive: boolean = false;
  @State private heroScrimAlpha: number = 0;
  @State private heroScale: number = 1;
  @State private heroTx: number = 0;
  @State private heroTy: number = 0;
  @State private heroClipW: number = 390;
  @State private heroClipH: number = 844;
  @State private heroInnerX: number = 0;
  @State private heroInnerY: number = 0;
  @State private heroRadius: number = 0;
  @State private heroWinW: number = 390;
  @State private heroWinH: number = 844;
  @State private heroPanelOpacity: number = 1;
  @State private heroOverlayOpacity: number = 1;
  @State private heroShellOpacity: number = 1;
  @State private heroPopFrozen: boolean = false;
  @State private heroPopSnap: image.PixelMap | null = null;
  @State private heroPopSnapOpacity: number = 1;

  private navDestId: string = '';
  private panelNavStack: NavPathStack = new NavPathStack();
  private heroSource: HeroSourceSnapshot | null = null;
  private heroHandlerObj: HeroPlayerHandler | null = null;
  private heroPushDoneFn: (() => void) | null = null;
  private heroPopDoneFn: (() => void) | null = null;
  private heroPushStarted: boolean = false;
  private heroPushRunning: boolean = false;
  private heroGuardTimer: number = -1;
  private heroFallbackTimer: number = -1;
  private heroPipRevealTimer: number = -1;
  private heroDeferredPopTimer: number = -1;
  private exitingToMiniWindow: boolean = false;
  private heroPopTargetPip: boolean = false;
  private popCommitted: boolean = false;
  private switchedInPlace: boolean = false;
  private suppressStoryAutoRedirect: boolean = false;
  private switchingVideoSession: boolean = false;
  private restoredRelatedBvid: string = '';
  private videoHistoryStack: PlayerHistoryEntry[] = [];
  @State private videoHistoryDepth: number = 0;
  @State private navStackDepth: number = 1;
  private sessionAppliedResumeMs: number = 0;
  private rootBoxW: number = 0;
  private rootBoxH: number = 0;
  private lastWinLandscape: boolean = false;
  private autoRotateSuppressUntil: number = 0;
  private pendingManualOrient: string = ''; // '' | 'landscape' | 'portrait'
  private pendingEnterFsToLandscape: boolean = false;
  private pendingEnterFsTimer: number = -1;
  private gravitySuppressedTarget: string = ''; // '' | 'landscape' | 'portrait'
  private pendingExitFsToPortrait: boolean = false;
  private pendingExitFsTimer: number = -1;
  private fsControlsRevealTimer: number = -1;
  private suppressCloudResume: boolean = false;
  private lastLargeScreen: boolean = false;
  private lastFoldDisplayMode: number = 0;
  private lastFoldState: string = 'folded';
  private pendingFoldModeReconcile: boolean = false;
  private foldTransitionSuppressUntil: number = 0;
  @State private screenLocked: boolean = false;
  @State private audioOnlyMode: boolean = false;
  @State private playLoopMode: string = 'list'; // 'pause' | 'single' | 'list' | 'reverse'
  @State private autoRotateMode: string = 'system'; // 'off' | 'system' | 'gravity'
  @State private autoRotateLargeScreenFs: boolean = false;
  @State private autoRotateReturnComments: boolean = false;
  @State private autoSystemPipEnabled: boolean = false;
  @State private sleepModeMin: number = 0; // 0 关闭 | -1 播完当前集 | 15/30/60/120 或自定义分钟
  @State private sleepRemainSec: number = 0;
  @State private sleepCustomEditorOpen: boolean = false;
  @State private sleepCustomInput: string = '';
  @State private videoScale: number = 1.0;
  @State private videoPanX: number = 0;
  @State private videoPanY: number = 0;
  @State private isZoomInteracting: boolean = false;
  @State private zoomHudVisible: boolean = false;
  @State private gestureHudText: string = '';
  @State private gestureHudKind: string = ''; // 'volume' | 'brightness' | ''
  @State private gestureHudPct: number = 0;
  @State private sysVolLevel: number = 7;
  @State private volPanelMounted: boolean = false;
  @State private dataSaverHold: boolean = false;
  @State private cellularConfirmHold: boolean = false;
  @State private panelTabs: SegmentOption[] = [
    { id: 'intro', label: '简介' },
    { id: 'comments', label: '评论' },
    { id: 'ai', label: 'AI 总结' }
  ];
  @State private tripleCharging: boolean = false;
  @State private cachingOffline: boolean = false;

  // 弹幕、字幕、空降、高能曲线与分段章节（全面对齐 PiliPlus）
  @State private danmakus: DanmakuItem[] = [];
  @State private danmakuOn: boolean = true;
  @State private danmakuSeekRev: number = 0;
  @State private danmakuOpacity: number = 0.85;
  @State private danmakuFontScale: number = 0.9;
  @State private danmakuArea: number = 0.35;
  @State private danmakuSpeed: number = 1.0;
  @State private danmakuStrokeStyle: string = 'outline';
  @State private danmakuStrokeWidth: number = 1.4;
  @State private danmakuFontWeight: string = 'medium';
  @State private danmakuTopMargin: number = 2;
  @State private danmakuDensity: string = 'balanced';
  @State private danmakuMinWeight: number = 0;
  @State private danmakuAdaptiveSize: boolean = true;
  @State private danmakuUniformWhite: boolean = false;
  @State private danmakuBottomAvoidSub: boolean = true;
  @State private danmakuLiveShowUser: boolean = false;
  @State private danmakuLiveArea: number = 0;
  @State private danmakuLiveChatFontSize: number = 13;
  @State private danmakuLiveShowMedal: boolean = true;
  @State private danmakuLiveShowScBanner: boolean = true;
  @State private dmBlockScroll: boolean = false;
  @State private dmBlockTop: boolean = false;
  @State private dmBlockBottom: boolean = false;
  @State private dmBlockColor: boolean = false;
  @State private dmMergeDup: boolean = true;
  @State private dmMergeScaleOn: boolean = true;
  @State private dmMergeThreshold: number = 2;
  @State private dmMergeRate: number = 0.15;
  @State private dmBlockedWords: string[] = [];
  @State private dmBlockedHashes: string[] = [];
  @State private dmSendColorDec: number = 16777215;
  @State private dmSendMode: number = 1;
  @State private dmSendFontSize: number = 25;
  @State private pickedDanmaku: DanmakuItem | null = null;
  @State private speedLockedBySlide: boolean = false;
  @State private longPressLockArmed: boolean = false;
  @State private seekCancelArmed: boolean = false;
  @State private dblSeekSide: string = ''; // 'left' | 'right' | ''
  @State private dblSeekAccumSec: number = 0;
  @State private fsSwipeHudText: string = '';
  @State private fsSwipeArmed: boolean = false;
  @State private sponsorSegments: SponsorSegment[] = [];
  @State private activeSponsorSeg: SponsorSegment | null = null;
  @State private subtitleTracks: SubtitleTrackMeta[] = [];
  @State private activeSubIdx: number = -1;
  @State private secondarySubIdx: number = -1;
  @State private subtitleCues: SubtitleCue[] = [];
  @State private secondarySubtitleCues: SubtitleCue[] = [];
  @State private subtitleOn: boolean = true;
  @State private subtitleFontSize: number = 14;
  @State private secondarySubFontSize: number = 12;
  @State private secondarySubOpacity: number = 0.85;
  @State private subtitleSpacing: number = 4;
  @State private activeSubtitleText: string = '';
  @State private activeSecondarySubText: string = '';
  @State private aiSubMode: string = 'summary'; // 'summary' | 'chat'
  // 直播间实时 WebSocket 弹幕 / SC / 粉丝牌状态（对齐 PiliNara）
  @State private liveDanmakus: LiveDanmakuMsg[] = [];
  @State private liveSuperChats: LiveSuperChatMsg[] = [];
  @State private livePopularity: number = 0;
  @State private liveWsConnected: boolean = false;
  @State private liveWsStatus: string = '正在连接弹幕...';
  @State private liveChatDraft: string = '';
  @State private liveEmoteOpen: boolean = false;
  @State private liveColorBarOpen: boolean = false;
  @State private liveChatAutoScroll: boolean = true;
  @State private liveChatUnread: number = 0;
  @State private pickedLiveMsg: LiveDanmakuMsg | null = null;
  @State private liveScBannerDismissedId: string = '';
  private lastLiveSentText: string = '';
  private lastLiveSentAtMs: number = 0;
  private liveHistoryLoadedRoomId: number = 0;
  @State private liveQualities: LiveQualityOption[] = [];
  @State private currentLiveQn: number = 150;
  @State private fansMedals: FansMedalItem[] = [];
  @State private medalSheetOpen: boolean = false;
  @State private commentEmoteOpen: boolean = false;
  @State private subEmoteOpen: boolean = false;
  @State private viewPoints: VideoViewPoint[] = [];
  @State private chapterRatios: number[] = [];
  @State private activeChapterIdx: number = -1;
  private hasOfficialViewPoints: boolean = false;
  @State private highEnergy: VideoHighEnergy | null = null;
  @State private highEnergyBars: number[] = [];
  @State private videoShot: VideoShotInfo | null = null;
  @State private dragPreviewSheetUrl: string = '';
  @State private dragPreviewCol: number = 0;
  @State private dragPreviewRow: number = 0;
  @State private dragPreviewRev: number = 0;
  private videoShotCache: VideoShotCache = new VideoShotCache();
  private videoShotRequestedKey: string = '';
  private lastPreviewFrameKey: string = '';
  @State private onlineTotal: string = '';
  @State private videoTags: string[] = [];
  @State private ownerFollowed: boolean = false;
  @State private ownerFans: number = -1;
  @State private ownerVideos: number = -1;
  private ownerStatsMid: number = 0;
  private ownerStatsLoadingMid: number = 0;
  private ownerStatsSeq: number = 0;
  private ownerFollowTouched: boolean = false;
  @State private bangumiFollowed: boolean = false;
  @State private currentEpId: number = 0;
  @State private playlistItems: VideoCardItem[] = [];
  @State private playlistIdx: number = -1;
  private playedVideoHistory: VideoCardItem[] = [];

  // 互动、评论、AI 总结与面板状态
  @State private activeTab: string = 'intro';
  @State private descExpanded: boolean = false;
  @State private liked: boolean = false;
  @State private coined: boolean = false;
  @State private faved: boolean = false;
  @State private likeCount: number = 0;
  @State private comments: CommentItem[] = [];
  @State private commentSortMode: number = 3; // 3 按热度 | 2 按时间
  @State private commentsLoading: boolean = false;
  @State private commentLoadingMore: boolean = false;
  @State private commentHasMore: boolean = true;
  @State private commentLoadError: string = '';
  @State private commentClosed: boolean = false;
  @State private commentFilteredOutCount: number = 0;
  @State private expandedCommentIds: string[] = [];
  @State private unfoldedAiCommentIds: string[] = [];
  private lastAiFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  private lastAiConfigSig: string = AiCommentGuard.configSignature(PrefsStore.settings());
  private lastDropFilterSig: string = AiCommentGuard.dropFilterSignature(PrefsStore.settings());
  private readonly aiMainScopeKey: string = 'player_main_' + String(Date.now());
  private readonly aiSubScopeKey: string = 'player_sub_' + String(Date.now());
  @State private commentDraft: string = '';
  @State private commentPics: UploadedDynPic[] = [];
  @State private commentUploading: boolean = false;
  @State private commentComposeOpen: boolean = false;
  @State private subSheetOpen: boolean = false;
  @State private subRoot: CommentItem | null = null;
  @State private subReplyTarget: CommentItem | null = null;
  @State private subReplies: CommentItem[] = [];
  @State private subLoading: boolean = false;
  @State private subLoadingMore: boolean = false;
  @State private subHasMore: boolean = true;
  @State private subReplyDraft: string = '';
  @State private subReplyPics: UploadedDynPic[] = [];
  @State private subReplyUploading: boolean = false;
  @State private subForceShowRoot: boolean = false;
  @State private highlightMainRpid: string = '';
  @State private highlightSubRpid: string = '';
  private pendingCommentJump: CommentJumpTarget | null = null;
  private subListScroller: Scroller = new Scroller();
  @State private episodeSheetOpen: boolean = false;
  @State private episodeSheetKind: string = 'auto'; // 'auto' | 'parts' | 'season'
  @State private danmakuLineHeight: number = 1.28;
  private commentPage: number = 1;
  private subPage: number = 1;

  @State private aiSummary: AiSummaryItem | null = null;
  @State private aiLoading: boolean = false;
  @State private aiError: string = '';

  @State private qualitySheetOpen: boolean = false;
  @State private speedSheetOpen: boolean = false;
  @State private dmSheetOpen: boolean = false;
  @State private dmSettingsSheetOpen: boolean = false;
  @State private dmListSheetOpen: boolean = false;
  @State private dmListFilter: string = 'near'; // 'near' | 'all'
  @State private dmListQuery: string = '';
  @State private dmListLoading: boolean = false;
  @State private dmListAnchorMs: number = 0;
  @State private dmLikeRev: number = 0;
  private dmLikeStats: Map<string, DanmakuLikeStat> = new Map<string, DanmakuLikeStat>();
  private dmLikePending: Set<string> = new Set<string>();
  private dmStatsFetched: Set<string> = new Set<string>();
  @State private moreSheetOpen: boolean = false;
  @State private castSheetOpen: boolean = false;
  @State private castSessionReady: boolean = false;
  @State private castState: CastStateSnapshot = CastManager.shared().snapshot();
  @State private castManualIp: string = '';
  @State private dmDraft: string = '';
  @State private noteSheetOpen: boolean = false;
  @State private noteDraft: string = '';
  @State private favSheetOpen: boolean = false;
  @State private favFolders: FavFolderItem[] = [];
  @State private downloadSheetOpen: boolean = false;
  @State private downloadQn: number = 80;
  @State private cacheFolders: OfflineCacheFolder[] = [];
  @State private newCacheFolderDraft: string = '';
  @State private introScrolled: boolean = false;
  @State private isVrVideo: boolean = false;
  @State private vrModeActive: boolean = false;
  @State private vrProjectionMode: number = VR_PROJ_SPHERE;
  @State private vrGyroOn: boolean = true;
  @State private vrFovDeg: number = VR_FOV_DEFAULT;
  @State private vrFovHudVisible: boolean = false;

  private readonly darkBarToken: string = SafeArea.newDarkToken('player');
  private readonly wideGamutToken: string = SafeArea.newDarkToken('player_hdr');
  private readonly playerOrientToken: string = SafeArea.newDarkToken('player_orient');

  private introScroller: Scroller = new Scroller();
  private xController: XComponentController = new XComponentController();
  private vrCtrl: VrController = new VrController();
  private vrVideoSurfaceId: string = '';
  private vrDisplaySurfaceId: string = '';
  private vrUserDisabledBvid: string = '';
  private vrAutoToastBvid: string = '';
  private vrPanLastX: number = 0;
  private vrPanLastY: number = 0;
  private vrFovHudTimer: number = -1;
  private avCtrl: AvPlayerController | null = null;
  private surfaceId: string = '';
  private prefetchedBvid: string = '';
  private prefetchedCid: number = 0;
  private prefetchedDetailTask: Promise<VideoDetailModel | null> | null = null;
  private prefetchedStreamTask: Promise<PlayStreamBundle | null> | null = null;
  private prefetchedMp4Task: Promise<string> | null = null;
  private prefetchedBangumiTask: Promise<VideoDetailModel | null> | null = null;
  private prefetchedBangumiEntry: WarmBangumiEntry | null = null;
  private nextPrewarmTimer: number = -1;
  private hideCtrlTimer: number = -1;
  private sleepInterval: number = -1;
  private lastHeartbeatSec: number = 0;
  private loadedDmSegments: Set<number> = new Set<number>();
  private speedBeforeBoost: number = 1.0;
  private gestureStartMs: number = 0;
  private seekPanStartOffsetX: number = 0;
  private brightnessVal: number = 0.5;
  private hasCustomBrightness: boolean = false;
  private gestureStartBright: number = 0.5;
  private volumeVal: number = 1.0;
  private gestureStartSysVol: number = 7;
  private sysVolMin: number = 0;
  private sysVolMax: number = 15;
  private sysVolReady: boolean = false;
  private volManager: audio.AudioVolumeManager | null = null;
  private sysVolCb: ((ev: audio.StreamVolumeEvent) => void) | null = null;
  private volPanelHideTimer: number = -1;
  private dragMode: string = ''; // 'seek' | 'brightness' | 'volume' | 'pan'
  private pinchBaseScale: number = 1.0;
  private pinchBasePanX: number = 0;
  private pinchBasePanY: number = 0;
  private isPinching: boolean = false;
  private pinchHitEdge: boolean = false;
  private pinchLastSide: number = 0;
  private lastPinchEndMs: number = 0;
  private zoomHudHideTimer: number = -1;
  private panBaseX: number = 0;
  private panBaseY: number = 0;
  private tripleHoldInterval: number = -1;
  private tripleHoldCompleteTimer: number = -1;
  private bypassNetworkHold: boolean = false;
  private dmHitBridge: DanmakuHitBridge = new DanmakuHitBridge();
  private pickedDmHideTimer: number = -1;
  private longPressStartX: number = 0;
  private longPressStartY: number = 0;
  private longPressBaseSpeedIdx: number = 4;
  private dblSeekResetTimer: number = -1;
  private fsSwipeAlreadyTriggered: boolean = false;
  private portraitQualityBeforeFs: number = 0;
  private qualitySwitchSeq: number = 0;
  private liveWs: LiveWsClient | null = null;
  private liveRealRoomId: number = 0;
  private liveClockStartMs: number = 0;
  private liveEosReconnectCount: number = 0;
  private liveChatScroller: Scroller = new Scroller();
  private liveDanmakuBatch: LiveDanmakuMsg[] = [];
  private liveDanmakuFlushTimer: number = -1;
  private liveChatScrollTimer: number = -1;
  private liveChatScrollFollowTimer: number = -1;
  private liveChatLastEndIdx: number = -1;
  private liveChatScrollingUp: boolean = false;
  private lastLiveChatSmoothScrollMs: number = 0;
  private lastLivePopUpdateTs: number = 0;
  private pageActive: boolean = true;
  private appBackgrounded: boolean = false;
  private willHideNavPending: boolean = false;
  private willDisappearPending: boolean = false;
  private ownStackIndex: number = -1;
  private pageDisposed: boolean = false;
  private enteringPip: boolean = false;
  private openingInAppPip: boolean = false;
  private adoptedFromInAppPip: boolean = false;

  private isStillTopDestination(): boolean {
    if (this.ownStackIndex < 0) {
      return false;
    }
    const names: string[] = this.stack.getAllPathName();
    return names.length === this.ownStackIndex + 1 && names[this.ownStackIndex] === 'player';
  }

  private canBackgroundPlay(): boolean {
    const pipAllowed: boolean = this.avCtrl !== null && (this.avCtrl.isPipActive() || this.avCtrl.isAutoPiPArmed());
    return this.audioOnlyMode || this.enteringPip || pipAllowed || PrefsStore.settings().bgPlay;
  }

  private isPlaybackPermitted(): boolean {
    return !this.pageDisposed && this.pageActive && (!this.appBackgrounded || this.canBackgroundPlay());
  }
  private castUnsub: (() => void) | null = null;
  private panelSwiperCtrl: SwiperController = new SwiperController();
  private panelSwiperInitIdx: number = 0;
  private initialSessionBooted: boolean = false;
  private pendingSecondaryLoad: (() => void) | null = null;
  private secondaryFallbackTimer: number = -1;
  private hasPlayerDuration: boolean = false;
  private videoSessionSeq: number = 0;
  private secondaryDispatchedSessionSeq: number = 0;
  private commentReqSeq: number = 0;
  private loadedCommentOid: string = '';
  private loadingCommentOid: string = '';

  private clearPendingSecondaryLoads(): void {
    this.pendingSecondaryLoad = null;
    if (this.secondaryFallbackTimer >= 0) {
      clearTimeout(this.secondaryFallbackTimer);
      this.secondaryFallbackTimer = -1;
    }
    if (this.nextPrewarmTimer >= 0) {
      clearTimeout(this.nextPrewarmTimer);
      this.nextPrewarmTimer = -1;
    }
  }

  private scheduleNextItemPrewarm(bvid: string, activeCid: number): void {
    if (this.nextPrewarmTimer >= 0) {
      clearTimeout(this.nextPrewarmTimer);
      this.nextPrewarmTimer = -1;
    }
    if (NetUtil.isCellular() || !this.pageActive || this.appBackgrounded || this.param.isLive === true) {
      return;
    }
    this.nextPrewarmTimer = setTimeout(() => {
      this.nextPrewarmTimer = -1;
      if (!this.pageActive || this.appBackgrounded || this.currentBvid !== bvid || NetUtil.isCellular()) {
        return;
      }
      // 1. 多分 P 视频：静默预缓存下一 P
      if (this.detail !== null && this.detail.pages.length > 1 && this.detail.isBangumi !== true) {
        for (let i = 0; i < this.detail.pages.length - 1; i++) {
          if (this.detail.pages[i].cid === activeCid) {
            const nxtPart: VideoPagePart = this.detail.pages[i + 1];
            if (nxtPart.cid > 0) {
              PlayPreloadCache.warmNextInBackground(bvid, nxtPart.cid);
              return;
            }
          }
        }
      }
      // 2. 播放列表连播：静默预缓存下一条（延后至稳定播放 10 秒后启动，避免开播前几秒与当前高码率视频抢占主线程与带宽）
      if (this.playlistItems.length > 1 && this.playlistIdx >= 0 && (this.playlistIdx + 1) < this.playlistItems.length) {
        const nxtItem: VideoCardItem = this.playlistItems[this.playlistIdx + 1];
        if (!nxtItem.isLive && nxtItem.bvid !== '') {
          PlayPreloadCache.warmNextInBackground(nxtItem.bvid, nxtItem.cid);
        }
      }
    }, 10000);
  }

  private deferredServicesBooted: boolean = false;

  private ensureDeferredPlayerServices(): void {
    if (this.deferredServicesBooted || !this.pageActive || this.pageDisposed) {
      return;
    }
    this.deferredServicesBooted = true;
    this.initSystemVolume();
  }

  private flushPendingSecondaryLoads(): void {
    if (!this.pageActive || this.pageDisposed) {
      return;
    }
    this.ensureDeferredPlayerServices();
    if (this.appBackgrounded) {
      return;
    }
    if (this.secondaryFallbackTimer >= 0) {
      clearTimeout(this.secondaryFallbackTimer);
      this.secondaryFallbackTimer = -1;
    }
    const task: (() => void) | null = this.pendingSecondaryLoad;
    this.pendingSecondaryLoad = null;
    if (task !== null) {
      task();
    }
  }

  private scheduleSecondaryLoads(
    bvid: string,
    activeCid: number,
    cmtOid: string,
    cfg: AppSettings,
    immediate: boolean,
    sessionSeq: number
  ): void {
    this.clearPendingSecondaryLoads();
    if (immediate || this.firstFrameReady) {
      this.triggerSecondaryLoads(bvid, activeCid, cmtOid, cfg, sessionSeq);
      return;
    }
    this.pendingSecondaryLoad = () => {
      if (this.pageActive && !this.pageDisposed && sessionSeq === this.videoSessionSeq && this.currentBvid === bvid) {
        this.triggerSecondaryLoads(bvid, activeCid, cmtOid, cfg, sessionSeq);
      }
    };
    // 首帧渲染后立即释放次要请求；若弱网/首帧较慢，最迟 1.2s 兜底释放，确保评论与简介不空白
    this.secondaryFallbackTimer = setTimeout(() => {
      this.secondaryFallbackTimer = -1;
      this.flushPendingSecondaryLoads();
    }, 1200);
  }

  private panelTabIndexOf(id: string): number {
    for (let i = 0; i < this.panelTabs.length; i++) {
      if (this.panelTabs[i].id === id) {
        return i;
      }
    }
    return 0;
  }

  private selectPanelTab(id: string, animate: boolean = true): void {
    const idx: number = this.panelTabIndexOf(id);
    if (idx >= 0 && idx < this.panelTabs.length) {
      this.panelSwiperInitIdx = idx;
      this.activeTab = this.panelTabs[idx].id;
      try {
        this.panelSwiperCtrl.changeIndex(idx, animate);
      } catch (_e) {
      }
      if (this.activeTab === 'comments' && this.pendingSecondaryLoad !== null) {
        this.flushPendingSecondaryLoads();
      }
      if (this.activeTab === 'ai' && this.aiSummary === null && !this.aiLoading) {
        void this.loadAiSummary();
      }
    }
  }

  private buildPlayerCallbacks(): PlayerCallbacks {
    return {
      onStateChange: (st: string) => {
        if (this.switchingVideoSession && st !== 'playing') {
          this.isPlaying = false;
          return;
        }
        this.isPlaying = st === 'playing';
        if (st === 'playing') {
          this.switchingVideoSession = false;
          this.firstFrameReady = true;
          this.isBuffering = false;
          this.playError = '';
          this.liveEosReconnectCount = 0;
          this.flushPendingSecondaryLoads();
          this.scheduleAutoHideControls();
        }
        this.syncAutoSystemPiP();
      },
      onFirstFrame: () => {
        this.firstFrameReady = true;
        this.isBuffering = false;
        this.playError = '';
        this.liveEosReconnectCount = 0;
        this.flushPendingSecondaryLoads();
        this.scheduleNextItemPrewarm(this.currentBvid, this.currentCid);
      },
      onCastDeviceChange: (state: avSession.ConnectionState, device: avSession.OutputDeviceInfo) => {
        if (state === avSession.ConnectionState.STATE_CONNECTED && device.devices !== undefined &&
          device.devices.length > 0 && device.devices[0].castCategory === avSession.AVCastCategory.CATEGORY_REMOTE) {
          if (this.avCtrl !== null) {
            this.avCtrl.pause();
          }
        }
        const sess: avSession.AVSession | null = this.avCtrl !== null ? this.avCtrl.getAvSession() : null;
        void CastManager.shared().handleSystemOutputDeviceChange(sess, state, device, this.buildCastRequest());
      },
      onTimeUpdate: (ms: number) => {
        if (this.param.isLive === true || this.switchingVideoSession) {
          return;
        }
        if (!this.isDraggingSlider) {
          this.currentMs = ms;
        }
        this.onProgressTick(ms);
      },
      onDuration: (durMs: number) => {
        if (this.switchingVideoSession) {
          return;
        }
        if (durMs > 0) {
          this.hasPlayerDuration = true;
          this.durationMs = durMs;
          this.onDurationUpdated();
        }
      },
      onBuffering: (buf: boolean) => {
        if (this.switchingVideoSession && !buf) {
          return;
        }
        this.isBuffering = buf;
      },
      onCompleted: () => {
        this.isPlaying = false;
        this.controlsVisible = true;
        // 直播流严禁执行单集循环 seek(0)，偶发断流 EOS 自动拉最新线路重连（最多 2 次）
        if (this.param.isLive === true) {
          if (this.isPlaybackPermitted() && this.liveEosReconnectCount < 2) {
            this.liveEosReconnectCount += 1;
            this.isBuffering = true;
            void this.refreshActiveStreamForRecovery(0).then((ok: boolean) => {
              if (!ok && !this.pageDisposed) {
                this.isBuffering = false;
                this.playError = '直播流已中断，点击重试刷新';
              }
            });
          }
          return;
        }
        if (this.sleepModeMin === -1) {
          this.sleepModeMin = 0;
          Toast.info('定时关闭：当前视频已播完，已停止连播');
          return;
        }
        if (this.playLoopMode === 'single') {
          this.seekAndSync(0);
          if (this.avCtrl !== null) {
            this.avCtrl.play();
          }
          return;
        }
        if (this.isFullscreen && PrefsStore.settings().exitFullscreenOnComplete) {
          this.toggleFullscreen();
        }
        if (this.playLoopMode === 'pause') {
          return;
        }
        const advanced: boolean = this.tryAdvanceNextEpisode(this.playLoopMode);
        if (!advanced && PrefsStore.settings().autoPlayNext && this.related.length > 0) {
          const pickIdx: number = this.playLoopMode === 'random'
            ? Math.floor(Math.random() * this.related.length)
            : 0;
          Toast.info(this.playLoopMode === 'random' ? '随机连播推荐视频' : '即将自动连播下一个视频');
          this.switchToVideo(this.related[pickIdx], true);
        }
      },
      onError: (msg: string) => {
        this.isBuffering = false;
        this.playError = msg;
        this.flushPendingSecondaryLoads();
      },
      onStutterDowngrade: () => {
        this.tryDowngradeQualityOnStutter();
      },
      onVideoSize: (w: number, h: number) => {
        if (w > 0 && h > 0) {
          this.updateVideoDimensions(w, h);
        }
      },
      onQualityChanged: (qn: number, _label: string) => {
        if (qn > 0 && qn < 30000) {
          this.currentQuality = qn;
        }
      },
      onHdrStateChange: (isHdr: boolean) => {
        this.syncHdrDisplayState(isHdr);
      },
      onRefreshStream: (resumeMs: number): Promise<boolean> => {
        return this.refreshActiveStreamForRecovery(resumeMs);
      },
      onPlayNext: this.param.isLive === true ? undefined : () => {
        this.handleExternalPlayNext();
      },
      onPlayPrevious: this.param.isLive === true ? undefined : () => {
        this.handleExternalPlayPrevious();
      },
      onFastForward: this.param.isLive === true ? undefined : (deltaMs: number) => {
        this.handleExternalRelativeSeek(deltaMs);
      },
      onRewind: this.param.isLive === true ? undefined : (deltaMs: number) => {
        this.handleExternalRelativeSeek(-deltaMs);
      },
      onExternalSeek: this.param.isLive === true ? undefined : (targetMs: number) => {
        this.handleExternalSeekCommand(targetMs);
      }
    };
  }

  aboutToAppear(): void {
    this.pageActive = true;
    this.pageDisposed = false;
    this.enteringPip = false;
    this.openingInAppPip = false;
    this.adoptedFromInAppPip = false;
    const cfg: AppSettings = PrefsStore.settings();
    const isCellInit: boolean = NetUtil.isCellular();
    let initQn: number = isCellInit ? cfg.cellularQuality : cfg.wifiQuality;
    if (!isCellInit && cfg.hdrPlayEnabled && SafeArea.isDisplayHdrSupported() && initQn === 120) {
      initQn = 125;
    }
    this.currentQuality = initQn;
    this.currentLiveQn = cfg.liveQuality > 0 ? cfg.liveQuality : 150;
    this.syncDanmakuStateFromPrefs();
    this.playbackSpeed = this.param.isLive === true
      ? 1.0
      : (cfg.defaultPlaybackSpeed > 0 ? cfg.defaultPlaybackSpeed : 1.0);
    this.descExpanded = cfg.defaultExpandDesc;
    this.commentSortMode = cfg.defaultCommentSort === 2 ? 2 : 3;
    this.subtitleOn = cfg.subtitleOn;
    this.subtitleFontSize = cfg.subtitleFontSize;
    this.secondarySubFontSize = cfg.secondarySubFontSize;
    this.secondarySubOpacity = cfg.secondarySubOpacity;
    this.subtitleSpacing = cfg.subtitleSpacing;
    this.playLoopMode = cfg.playLoopMode;
    this.autoRotateMode = this.resolveAutoRotateMode(cfg);
    this.autoRotateLargeScreenFs = cfg.autoRotateLargeScreenFullscreen;
    this.autoRotateReturnComments = cfg.autoRotateReturnComments;
    this.autoSystemPipEnabled = cfg.autoSystemPipOnBackground;
    this.aspectMode = cfg.lockAspectRatio ? cfg.savedAspectRatio : 'fit';
    if (this.param.playlist !== undefined && this.param.playlist.length > 0) {
      this.playlistItems = this.param.playlist.slice();
      this.playlistIdx = this.param.playlistIndex !== undefined ? this.param.playlistIndex : 0;
    }
    this.currentEpId = this.param.epId !== undefined ? this.param.epId : 0;
    const hasCommentJump: boolean = this.param.commentJump !== undefined;
    if (hasCommentJump && this.param.commentJump !== undefined) {
      this.pendingCommentJump = this.param.commentJump;
      this.highlightMainRpid = this.param.commentJump.rootId !== ''
        ? this.param.commentJump.rootId
        : this.param.commentJump.targetRpid;
    }
    this.panelTabs = buildPlayerPanelTabs(cfg, this.param.isBangumi === true);
    if (hasCommentJump || this.param.initialTab === 'comments') {
      let hasCommentsTab: boolean = false;
      for (let i = 0; i < this.panelTabs.length; i++) {
        if (this.panelTabs[i].id === 'comments') {
          hasCommentsTab = true;
          break;
        }
      }
      if (!hasCommentsTab) {
        const nextTabs: SegmentOption[] = this.panelTabs.slice();
        nextTabs.splice(Math.min(1, nextTabs.length), 0, { id: 'comments', label: '评论' });
        this.panelTabs = nextTabs;
      }
    }
    let initialTab: string = hasCommentJump
      ? 'comments'
      : ((this.param.initialTab !== undefined && this.param.initialTab !== '') ? this.param.initialTab : cfg.defaultVideoTab);
    let foundInitial: boolean = false;
    for (let i = 0; i < this.panelTabs.length; i++) {
      if (this.panelTabs[i].id === initialTab) {
        foundInitial = true;
        break;
      }
    }
    this.activeTab = foundInitial ? initialTab : 'intro';
    if (this.param.videoWidth !== undefined && this.param.videoWidth > 0 &&
      this.param.videoHeight !== undefined && this.param.videoHeight > 0) {
      this.videoW = this.param.videoWidth;
      this.videoH = this.param.videoHeight;
    }
    if (this.param.is360 === true && this.param.isLive !== true) {
      this.isVrVideo = true;
      this.vrModeActive = true;
      this.vrProjectionMode = VR_PROJ_SPHERE;
      this.vrFovDeg = VR_FOV_DEFAULT;
      this.vrCtrl.resetCameraState(false);
      this.vrCtrl.setGyroEnabled(this.vrGyroOn);
    }
    this.panelSwiperInitIdx = this.panelTabIndexOf(this.activeTab);
    this.lastLargeScreen = SafeArea.isLargeScreenFormFactor();
    this.lastFoldDisplayMode = AppStorage.get<number>('foldDisplayMode') ?? 0;
    this.lastFoldState = AppStorage.get<string>('foldState') ?? 'folded';
    this.pendingFoldModeReconcile = false;
    this.foldTransitionSuppressUntil = 0;
    this.lastWinLandscape = this.winWidthVp > this.winHeightVp && this.winHeightVp > 0;
    SafeArea.enterPlayerOrientationScope(this.playerOrientToken);
    if (cfg.autoFullscreenOnEnter && !hasCommentJump && !this.isFullscreen) {
      this.isFullscreen = true;
      this.infoPanelMounted = false;
      const isPort: boolean = cfg.fullscreenOrientation === 'portrait'
        ? true
        : (cfg.fullscreenOrientation === 'landscape' ? false : this.isPortraitVideo());
      const willForceOrient: boolean = !SafeArea.isCurrentMultiWindow() && (
        !this.lastLargeScreen ||
        (!isPort && !this.lastWinLandscape && !SafeArea.isCurrentNearSquare())
      );
      if (willForceOrient) {
        this.pendingManualOrient = isPort ? 'portrait' : 'landscape';
        this.autoRotateSuppressUntil = Date.now() + 900;
        if (!isPort && !this.lastLargeScreen) {
          this.gravitySuppressedTarget = 'portrait';
        }
      } else {
        this.pendingManualOrient = '';
        this.autoRotateSuppressUntil = 0;
      }
      void SafeArea.setFullscreenPlayer(true, isPort, false, cfg.autoRotatePlayer);
    } else if (this.canAutoRotateFullscreen() && this.lastWinLandscape && !this.isFullscreen && !this.lastLargeScreen) {
      this.isFullscreen = true;
      this.infoPanelMounted = false;
      void SafeArea.setFullscreenPlayer(true, false, true, cfg.autoRotatePlayer);
    } else {
      this.infoPanelMounted = true;
      void SafeArea.syncPlayerAutoRotatePolicy(cfg.autoRotatePlayer, this.isFullscreen, this.isPortraitVideo());
    }
    this.stageW = this.effectiveStageW();
    this.stageH = this.effectiveStageH();
    this.syncGravitySensorWatch();

    // 兼容仅传 aid（如 App 端推荐卡片）场景，自动换算为 BV 号，杜绝首页视频黑屏不播
    this.currentBvid = this.param.bvid !== ''
      ? this.param.bvid
      : (this.param.aid > 0 ? avToBv(this.param.aid) : '');
    this.currentAid = this.param.aid > 0 ? Math.floor(this.param.aid) : bvToAv(this.currentBvid);
    this.currentCid = this.param.cid;
    this.durationMs = this.param.duration * 1000;

    // 若由应用内悬浮小窗无缝还原，直接接管活跃 AvPlayerController（热换绑 Surface，零卡顿、不从头重启）
    const expandKey: string = InAppPipManager.makeMediaKey(
      this.currentBvid,
      this.currentCid,
      this.param.roomId ?? 0,
      this.currentEpId
    );
    const adopted: InAppPipHandoff | null = InAppPipManager.claimExpandHandoff(expandKey);
    // 进入完整播放页时关闭其他已有应用内悬浮小窗，避免双路音频叠加
    InAppPipManager.close();
    if (adopted !== null && !adopted.ctrl.isDisposed()) {
      this.adoptedFromInAppPip = true;
      this.avCtrl = adopted.ctrl;
      this.avCtrl.rebindCallbacks(this.buildPlayerCallbacks());
      if (adopted.bundle !== null) {
        this.streamBundle = adopted.bundle;
      }
      const liveSt: string = adopted.ctrl.getState();
      this.isPlaying = liveSt === 'playing';
      this.firstFrameReady = true;
      this.isBuffering = false;
      const livePos: number = adopted.ctrl.getCurrentPosMs();
      if (livePos > 0) {
        this.currentMs = livePos;
      }
      const liveDur: number = adopted.ctrl.getCurrentDurationMs();
      if (liveDur > 0) {
        this.durationMs = liveDur;
        this.hasPlayerDuration = true;
      }
      const vw: number = adopted.ctrl.getVideoWidth();
      const vh: number = adopted.ctrl.getVideoHeight();
      if (vw > 0 && vh > 0) {
        this.updateVideoDimensions(vw, vh);
      }
      const liveQn: number = adopted.ctrl.getActiveQualityId();
      if (liveQn > 0 && liveQn < 30000) {
        this.currentQuality = liveQn;
      }
      if (this.param.isLive !== true) {
        this.playbackSpeed = adopted.ctrl.getCurrentSpeed();
        adopted.ctrl.setLooping(this.playLoopMode === 'single');
      }
      this.syncHdrDisplayState(adopted.isHdr || adopted.ctrl.isHdrActive());
    } else {
      this.avCtrl = new AvPlayerController(this.buildPlayerCallbacks());
      if (this.param.isLive !== true) {
        this.avCtrl.setLooping(this.playLoopMode === 'single');
        if (this.playbackSpeed !== 1.0) {
          this.avCtrl.setSpeed(this.playbackSpeed);
        }
      }
      // 并行预创建原生 AVPlayer，不等 XComponent onLoad，削减首帧等待
      void this.avCtrl.ensureCreated();
    }
    this.bindAvPipStateListener();

    this.armHeroPushIfAvailable();

    void SafeArea.setKeepScreenOn(true);
    SafeArea.enterDarkSurface(this.darkBarToken);
    // 将 AudioKit 音量监听与后台音频保活 IPC 延后至首帧后启动，缩短进页到 XComponent 挂载耗时
    this.castUnsub = CastManager.shared().subscribe((snap: CastStateSnapshot) => {
      this.castState = snap;
    });
    // 优先消费点击卡片瞬间发起的全局预热任务，否则在 aboutToAppear 立即并行预拉取详情 + 播放流 + 首帧字节
    if (this.param.isBangumi === true && ((this.param.seasonId ?? 0) > 0 || (this.param.epId ?? 0) > 0)) {
      const sidNow: number = this.param.seasonId ?? 0;
      const epNow: number = this.param.epId ?? 0;
      if (this.adoptedFromInAppPip) {
        this.prefetchedBangumiEntry = null;
        this.prefetchedBangumiTask = BiliVideoApi.fetchBangumiDetail(sidNow, epNow);
      } else {
        const bgmWarm: WarmBangumiEntry | null = PlayPreloadCache.takeBangumi(sidNow, epNow);
        if (bgmWarm !== null) {
          this.prefetchedBangumiEntry = bgmWarm;
          this.prefetchedBangumiTask = bgmWarm.detailTask;
        } else {
          const freshBgm: WarmBangumiEntry | null = PlayPreloadCache.warmBangumi(sidNow, epNow, false);
          const consumedBgm: WarmBangumiEntry | null = freshBgm !== null ? PlayPreloadCache.takeBangumi(sidNow, epNow) : null;
          if (consumedBgm !== null) {
            this.prefetchedBangumiEntry = consumedBgm;
            this.prefetchedBangumiTask = consumedBgm.detailTask;
          } else {
            this.prefetchedBangumiTask = BiliVideoApi.fetchBangumiDetail(sidNow, epNow);
          }
        }
      }
      this.initialSessionBooted = true;
      void this.loadBangumiSession(sidNow, epNow);
    } else if (this.param.isLive !== true && this.currentBvid !== '') {
      this.prefetchedBvid = this.currentBvid;
      this.prefetchedCid = this.currentCid;
      const bvNow: string = this.currentBvid;
      const qnNow: number = this.currentQuality;
      if (this.adoptedFromInAppPip || (this.currentCid <= 0 && (this.param.pageIndex ?? 0) > 1)) {
        this.prefetchedDetailTask = BiliVideoApi.fetchDetail(bvNow);
        this.prefetchedStreamTask = null;
        this.prefetchedMp4Task = null;
      } else {
        const warm: WarmVideoEntry | null = PlayPreloadCache.take(bvNow, this.currentCid);
        if (warm !== null) {
          this.prefetchedDetailTask = warm.detailTask !== null ? warm.detailTask : BiliVideoApi.fetchDetail(bvNow);
          this.prefetchedStreamTask = warm.streamTask;
          this.prefetchedMp4Task = warm.mp4Task;
        } else {
          const freshWarm: WarmVideoEntry | null = PlayPreloadCache.warmVideo(bvNow, this.currentCid, qnNow, true);
          const consumed: WarmVideoEntry | null = freshWarm !== null ? PlayPreloadCache.take(bvNow, this.currentCid) : null;
          if (consumed !== null) {
            this.prefetchedDetailTask = consumed.detailTask !== null ? consumed.detailTask : BiliVideoApi.fetchDetail(bvNow);
            this.prefetchedStreamTask = consumed.streamTask;
            this.prefetchedMp4Task = consumed.mp4Task;
          } else {
            this.prefetchedDetailTask = BiliVideoApi.fetchDetail(bvNow);
            this.prefetchedStreamTask = null;
            this.prefetchedMp4Task = null;
          }
        }
      }
      // 立即在 aboutToAppear 阶段并行启动播放器会话（不阻塞等待 XComponent.onLoad 动画完毕，surface 就绪即刻 prepare）
      this.initialSessionBooted = true;
      void this.loadVideoSession(this.currentBvid, this.currentCid, this.currentAid);
    } else if (this.param.isLive === true && (this.param.roomId ?? 0) > 0) {
      // 直播间同样在 aboutToAppear 阶段提前并行拉取直播流与 WS 弹幕，Surface 就绪后立即 prepare 提速起播
      this.initialSessionBooted = true;
      void this.startLivePlayback(this.param.roomId!, false, false);
    }
    this.scheduleAutoHideControls();
  }

  private initSystemVolume(): void {
    if (this.volManager !== null) {
      return;
    }
    try {
      const vm: audio.AudioVolumeManager = audio.getAudioManager().getVolumeManager();
      this.volManager = vm;
      this.sysVolMin = vm.getMinVolumeByStream(audio.StreamUsage.STREAM_USAGE_MUSIC);
      this.sysVolMax = Math.max(this.sysVolMin + 1, vm.getMaxVolumeByStream(audio.StreamUsage.STREAM_USAGE_MUSIC));
      const cur: number = vm.getVolumeByStream(audio.StreamUsage.STREAM_USAGE_MUSIC);
      this.sysVolLevel = Math.max(this.sysVolMin, Math.min(this.sysVolMax, cur));
      this.sysVolReady = true;
      this.sysVolCb = (ev: audio.StreamVolumeEvent) => {
        if (this.dragMode !== 'volume') {
          this.sysVolLevel = Math.max(this.sysVolMin, Math.min(this.sysVolMax, ev.volume));
        }
      };
      vm.on('streamVolumeChange', audio.StreamUsage.STREAM_USAGE_MUSIC, this.sysVolCb);
    } catch (_e) {
      this.sysVolReady = false;
    }
  }

  private readFreshSystemVolume(): number {
    if (this.volManager !== null) {
      try {
        const cur: number = this.volManager.getVolumeByStream(audio.StreamUsage.STREAM_USAGE_MUSIC);
        return Math.max(this.sysVolMin, Math.min(this.sysVolMax, cur));
      } catch (_e) {
      }
    }
    return this.sysVolLevel;
  }

  private releaseSystemVolume(): void {
    if (this.volPanelHideTimer >= 0) {
      clearTimeout(this.volPanelHideTimer);
      this.volPanelHideTimer = -1;
    }
    if (this.volManager !== null && this.sysVolCb !== null) {
      try {
        this.volManager.off('streamVolumeChange', this.sysVolCb);
      } catch (_e) {
      }
    }
    this.sysVolCb = null;
    this.volManager = null;
    this.volPanelMounted = false;
  }

  aboutToDisappear(): void {
    this.pageActive = false;
    this.pageDisposed = true;
    AiCommentGuard.invalidateScope(this.aiMainScopeKey);
    AiCommentGuard.invalidateScope(this.aiSubScopeKey);
    this.clearHeroTimers();
    this.clearPendingFullscreenTimers();
    this.releaseHeroPopSnap();
    if (this.heroPopTargetPip) {
      InAppPipManager.revealFromHero();
    }
    if (this.navDestId !== '' || this.heroHandlerObj !== null) {
      HeroTransition.unregisterPlayer(this.navDestId, this.heroHandlerObj);
      this.navDestId = '';
      this.heroHandlerObj = null;
      if (this.heroPushDoneFn !== null) {
        HeroTransition.endNavTransition(this.heroPushDoneFn);
        this.heroPushDoneFn = null;
      }
      if (this.heroPopDoneFn !== null) {
        HeroTransition.endNavTransition(this.heroPopDoneFn);
        this.heroPopDoneFn = null;
      }
    }
    this.clearHideTimer();
    this.clearSleepTimer();
    this.clearPendingSecondaryLoads();
    this.videoHistoryStack = [];
    this.videoHistoryDepth = 0;
    this.switchingVideoSession = false;
    this.restoredRelatedBvid = '';
    this.resetPreviewShotState(true);
    if (this.liveWs !== null) {
      this.liveWs.disconnect();
      this.liveWs = null;
    }
    this.clearLiveDanmakuBatch();
    if (this.pickedDmHideTimer >= 0) {
      clearTimeout(this.pickedDmHideTimer);
      this.pickedDmHideTimer = -1;
    }
    if (this.dblSeekResetTimer >= 0) {
      clearTimeout(this.dblSeekResetTimer);
      this.dblSeekResetTimer = -1;
    }
    this.clearZoomHudTimer();
    this.clearVrFovHudTimer();
    this.vrCtrl.detach();
    this.stopTripleCharge();
    this.releaseSystemVolume();
    if (this.castUnsub !== null) {
      this.castUnsub();
      this.castUnsub = null;
    }
    AppStorage.setOrCreate('activeContinuePlay', undefined);
    this.persistCurrentProgressNow();
    SafeArea.stopGravityRotationWatch(this.playerOrientToken);
    SafeArea.leavePlayerOrientationScope(this.playerOrientToken);
    if (this.isFullscreen) {
      void SafeArea.setFullscreenPlayer(false, false, false, true);
    } else {
      void SafeArea.releasePlayerPortraitLock();
    }
    void SafeArea.setKeepScreenOn(false);
    void SafeArea.setScreenBrightness(-1);
    SafeArea.leaveWideGamut(this.wideGamutToken);
    SafeArea.leaveDarkSurface(this.darkBarToken, Tokens.isDark, Tokens.bg);
    if (this.avCtrl !== null) {
      this.avCtrl.setPipStateListener(null);
      void this.avCtrl.release();
      this.avCtrl = null;
    }
  }

  private clearHeroTimers(): void {
    if (this.heroGuardTimer >= 0) {
      clearTimeout(this.heroGuardTimer);
      this.heroGuardTimer = -1;
    }
    if (this.heroFallbackTimer >= 0) {
      clearTimeout(this.heroFallbackTimer);
      this.heroFallbackTimer = -1;
    }
    if (this.heroPipRevealTimer >= 0) {
      clearTimeout(this.heroPipRevealTimer);
      this.heroPipRevealTimer = -1;
    }
    if (this.heroDeferredPopTimer >= 0) {
      clearTimeout(this.heroDeferredPopTimer);
      this.heroDeferredPopTimer = -1;
    }
  }

  private releaseHeroPopSnap(): void {
    const old: image.PixelMap | null = this.heroPopSnap;
    this.heroPopSnap = null;
    if (old !== null) {
      try {
        void old.release().catch(() => {});
      } catch (_re) {
      }
    }
  }

  private resetHeroExitState(): void {
    this.clearHeroTimers();
    this.clearPendingFullscreenTimers();
    this.releaseHeroPopSnap();
    this.exitingToMiniWindow = false;
    this.heroPopTargetPip = false;
    this.popCommitted = false;
    this.heroPopFrozen = false;
    this.heroPopSnapOpacity = 1;
    this.heroShellOpacity = 1;
    if (this.heroActive && !this.heroPushRunning) {
      this.settleHeroImmediate();
    }
  }

  private resolvedStageCover(): string {
    const raw: string = this.detail !== null && this.detail.cover !== '' ? this.detail.cover : this.param.cover;
    if (raw === '') {
      return '';
    }
    return HomeRcmdCache.resolveCover(raw);
  }

  private isLocalStageCover(): boolean {
    return this.resolvedStageCover().startsWith('file://');
  }

  private shouldHideVideoSurfaceForHero(): boolean {
    return this.heroPopFrozen && (this.audioOnlyMode || this.heroPopSnap !== null || this.resolvedStageCover() !== '');
  }

  private persistCurrentProgressNow(): void {
    if (this.param.isLive === true || this.currentBvid === '' || PrefsStore.settings().incognitoMode) {
      return;
    }
    const livePos: number = this.avCtrl !== null ? this.avCtrl.getCurrentPosMs() : 0;
    const bestMs: number = Math.max(this.currentMs, livePos);
    if (bestMs > 2000) {
      PrefsStore.saveProgressSec(this.currentBvid, bestMs / 1000, this.currentCid);
      AppStorage.setOrCreate('mineAssetsTick', Date.now());
      void BiliVideoApi.reportHeartbeat(this.currentBvid, this.currentCid, bestMs / 1000);
    }
  }

  /**
   * 用户主动播放/暂停统一入口：
   * - 以 UI 当前所见态（或强制播放意图）驱动显式 play() / pause()，杜绝音频打断/恢复竞态导致的 UI 与原生状态反相（点播放反被暂停）；
   * - 当底层播放器无源或已失效导致 play() 返回 false 时，自动重载当前视频/番剧/直播会话恢复播放。
   */
  private handleUserPlayPause(forcePlay: boolean = false): void {
    if (this.avCtrl === null) {
      return;
    }
    const wantPlay: boolean = forcePlay || !this.isPlaying;
    if (wantPlay) {
      this.pageActive = true;
      this.appBackgrounded = false;
      this.playError = '';
      const ok: boolean = this.avCtrl.play();
      if (!ok) {
        if (this.param.isLive === true && this.param.roomId !== undefined) {
          void this.startLivePlayback(this.param.roomId, true, false);
        } else if (this.detail !== null && this.detail.isBangumi === true) {
          void this.loadBangumiSession(this.detail.seasonId ?? (this.param.seasonId ?? 0), this.currentEpId, this.currentAid);
        } else if (this.currentBvid !== '') {
          void this.loadVideoSession(this.currentBvid, this.currentCid, this.currentAid);
        }
      }
    } else {
      this.avCtrl.pause();
    }
  }

  private finishActiveHeroPushIfAny(): void {
    const doneFn: (() => void) | null = this.heroPushDoneFn;
    this.heroPushDoneFn = null;
    this.heroPushRunning = false;
    if (doneFn !== null) {
      try {
        doneFn();
      } catch (_e) {
      }
    }
  }

  private canHeroPopToMiniWindow(): boolean {
    return HeroTransition.isEnabled() && !this.isFullscreen;
  }

  private canHeroPopToCard(): boolean {
    if (this.heroSource === null || !HeroTransition.isEnabled() || this.isFullscreen ||
      this.switchedInPlace || this.enteringPip ||
      this.exitingToMiniWindow) {
      return false;
    }
    const curW: number = this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
    const curH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
    if (Math.abs(curW - this.heroSource.winW) > 6 || Math.abs(curH - this.heroSource.winH) > 6) {
      return false;
    }
    return true;
  }

  private computeActiveHeroGeom(srcRect: HeroRectVp, radiusVp: number, winW: number, winH: number): HeroPlayerGeom {
    if (this.isWideSplitLayout()) {
      return HeroTransition.computePlayerSplitGeom(srcRect, radiusVp, winW, winH, this.splitStageWidth());
    }
    return HeroTransition.computePlayerGeom(srcRect, radiusVp, winW, winH, this.topInset, this.portraitStageHeight());
  }

  private prepareHeroPopVisuals(): void {
    this.releaseHeroPopSnap();
    const snapSid: string = (this.vrModeActive && this.vrDisplaySurfaceId !== '') ? this.vrDisplaySurfaceId : this.surfaceId;
    if (snapSid !== '' && this.firstFrameReady && !this.audioOnlyMode) {
      try {
        this.heroPopSnap = image.createPixelMapFromSurfaceSync(snapSid);
      } catch (_se) {
        this.heroPopSnap = null;
      }
    }
    this.heroPopSnapOpacity = 1;
    this.heroPopFrozen = true;
  }

  private stageCoverFit(): ImageFit {
    const w: number = this.rootBoxW > 100 ? this.rootBoxW : (this.winWidthVp > 100 ? this.winWidthVp : 390);
    const h: number = this.portraitStageHeight();
    if (this.heroPopTargetPip) {
      return ImageFit.Contain;
    }
    if (this.isPortraitSplitLayout()) {
      return ImageFit.Contain;
    }
    if (this.heroSource !== null && this.param.isBangumi !== true) {
      if (this.isWideSplitLayout() && this.heroActive) {
        return ImageFit.Cover;
      }
      const sr: HeroRectVp = this.heroSource.rect;
      if (sr.width > sr.height * 1.08 && h > 0 && (w / h) <= 2.08) {
        return ImageFit.Cover;
      }
    }
    return ImageFit.Contain;
  }

  private settleHeroImmediate(): void {
    this.clearHeroTimers();
    this.heroPushRunning = false;
    this.heroPushDoneFn = null;
    this.heroActive = false;
    this.heroScale = 1;
    this.heroTx = 0;
    this.heroTy = 0;
    this.heroInnerX = 0;
    this.heroInnerY = 0;
    this.heroRadius = 0;
    this.heroScrimAlpha = 0;
    this.heroPanelOpacity = 1;
    this.heroOverlayOpacity = 1;
    this.heroShellOpacity = 1;
  }

  private armHeroPushIfAvailable(): void {
    this.heroShellOpacity = 1;
    this.heroPopFrozen = false;
    this.heroPopSnapOpacity = 1;
    this.heroPopTargetPip = false;
    this.exitingToMiniWindow = false;
    this.popCommitted = false;
    if (this.adoptedFromInAppPip || this.isFullscreen || !HeroTransition.isEnabled()) {
      HeroTransition.clearPendingPlayerSource();
      return;
    }
    const matchKey: string = HeroTransition.playerMatchKey(
      this.currentBvid,
      this.param.roomId,
      this.param.seasonId,
      this.currentEpId
    );
    const snap: HeroSourceSnapshot | null = HeroTransition.consumePendingPlayerSource(matchKey);
    if (snap === null) {
      DiagLog.record('HERO', 'player_arm miss key=' + matchKey);
      return;
    }
    this.heroSource = snap;
    const winW: number = this.winWidthVp > 100 ? this.winWidthVp : snap.winW;
    const winH: number = this.winHeightVp > 100 ? this.winHeightVp : snap.winH;
    const geom: HeroPlayerGeom = this.computeActiveHeroGeom(snap.rect, snap.radiusVp, winW, winH);
    this.heroWinW = winW;
    this.heroWinH = winH;
    this.heroScale = geom.scale;
    this.heroTx = geom.tx;
    this.heroTy = geom.ty;
    this.heroClipW = geom.clipW;
    this.heroClipH = geom.clipH;
    this.heroInnerX = geom.innerX;
    this.heroInnerY = geom.innerY;
    this.heroRadius = geom.radius;
    this.heroScrimAlpha = 0;
    this.heroPanelOpacity = 0;
    this.heroOverlayOpacity = 0;
    this.heroPushStarted = false;
    this.heroPushRunning = false;
    this.heroActive = true;

    // 立即在 aboutToAppear 预注册 HeroHandler，彻底消除连续快速开关视频时 customNavContentTransition 抢先于 onReady 导致的失效
    const handler: HeroPlayerHandler = this.ensureHeroHandler();
    HeroTransition.registerPendingPlayer(handler);
    DiagLog.record('HERO', 'player_arm ok key=' + matchKey + ' split=' + (this.isWideSplitLayout() ? '1' : '0'));

    this.clearHeroTimers();
    this.heroGuardTimer = setTimeout(() => {
      this.heroGuardTimer = -1;
      if (!this.heroPushStarted && this.heroActive) {
        DiagLog.record('HERO', 'player_guard settle key=' + matchKey);
        this.settleHeroImmediate();
      }
    }, 520);
  }

  private ensureHeroHandler(): HeroPlayerHandler {
    if (this.heroHandlerObj !== null) {
      return this.heroHandlerObj;
    }
    const handler: HeroPlayerHandler = {
      canPush: (): boolean => {
        return this.heroSource !== null &&
          HeroTransition.isEnabled() &&
          !this.isFullscreen &&
          !this.adoptedFromInAppPip &&
          !this.heroPushStarted;
      },
      runPush: (proxy: NavigationTransitionProxy): void => {
        this.heroPushStarted = true;
        this.heroPushRunning = true;
        this.clearHeroTimers();
        const winW: number = this.rootBoxW > 100 ? this.rootBoxW : (this.winWidthVp > 100 ? this.winWidthVp : this.heroWinW);
        const winH: number = this.rootBoxH > 100 ? this.rootBoxH : (this.winHeightVp > 100 ? this.winHeightVp : this.heroWinH);
        this.heroWinW = winW;
        this.heroWinH = winH;
        this.heroShellOpacity = 1;
        this.heroActive = true;
        DiagLog.record('HERO', 'player_push start');

        let finished: boolean = false;
        const done = (): void => {
          if (finished || this.heroPushDoneFn !== done) {
            return;
          }
          finished = true;
          this.heroPushDoneFn = null;
          HeroTransition.endNavTransition(done);
          this.settleHeroImmediate();
          DiagLog.record('HERO', 'player_push done');
          try {
            proxy.finishTransition();
          } catch (_e) {
          }
        };
        this.heroPushDoneFn = done;
        HeroTransition.beginNavTransition('push', done);

        this.heroFallbackTimer = setTimeout(() => {
          this.heroFallbackTimer = -1;
          done();
        }, 720);

        try {
          this.getUIContext().animateTo({
            curve: HeroTransition.openSpring,
            onFinish: () => {
              done();
            }
          }, () => {
            this.heroScale = 1;
            this.heroTx = 0;
            this.heroTy = 0;
            this.heroClipW = winW;
            this.heroClipH = winH;
            this.heroInnerX = 0;
            this.heroInnerY = 0;
            this.heroRadius = 0;
          });
          this.getUIContext().animateTo({ duration: 180, curve: Motion.std }, () => {
            this.heroScrimAlpha = this.themeDark ? 0.44 : 0.28;
          });
          this.getUIContext().animateTo({ duration: 240, delay: 65, curve: Motion.std }, () => {
            this.heroPanelOpacity = 1;
          });
          this.getUIContext().animateTo({ duration: 200, delay: 110, curve: Motion.std }, () => {
            this.heroOverlayOpacity = 1;
          });
        } catch (_e) {
          done();
        }
      },
      onPushEnded: (): void => {
        if (this.heroPushDoneFn !== null) {
          HeroTransition.endNavTransition(this.heroPushDoneFn);
          this.heroPushDoneFn = null;
        }
        if (!this.popCommitted) {
          this.settleHeroImmediate();
        } else {
          this.heroPushRunning = false;
        }
      },
      canPop: (): boolean => {
        if (this.heroPopTargetPip) {
          return this.canHeroPopToMiniWindow();
        }
        return this.canHeroPopToCard();
      },
      runPop: (proxy: NavigationTransitionProxy): void => {
        if (this.heroPushRunning) {
          this.finishActiveHeroPushIfAny();
        }
        this.clearHeroTimers();
        const toPip: boolean = this.heroPopTargetPip;
        if (!this.heroPopFrozen) {
          this.prepareHeroPopVisuals();
        }
        DiagLog.record('HERO', 'player_pop start pip=' + (toPip ? '1' : '0'));
        let finished: boolean = false;
        const done = (): void => {
          if (finished || this.heroPopDoneFn !== done) {
            return;
          }
          finished = true;
          this.heroPopDoneFn = null;
          HeroTransition.endNavTransition(done);
          this.clearHeroTimers();
          if (toPip) {
            InAppPipManager.revealFromHero();
          }
          DiagLog.record('HERO', 'player_pop done');
          try {
            proxy.finishTransition();
          } catch (_e) {
          }
        };
        this.heroPopDoneFn = done;
        HeroTransition.beginNavTransition('pop', done);

        let winW: number = this.rootBoxW > 100 ? this.rootBoxW : (this.winWidthVp > 100 ? this.winWidthVp : 390);
        let winH: number = this.rootBoxH > 100 ? this.rootBoxH : (this.winHeightVp > 100 ? this.winHeightVp : 844);
        let targetRect: HeroRectVp;
        let targetRadius: number;

        if (toPip) {
          const pipWinW: number = this.winWidthVp > 100 ? this.winWidthVp : winW;
          const pipWinH: number = this.winHeightVp > 100 ? this.winHeightVp : winH;
          targetRect = InAppPipManager.predictTargetRect(
            pipWinW,
            pipWinH,
            this.topInset,
            this.bottomInset,
            this.videoW,
            this.videoH
          );
          targetRadius = InAppPipManager.CARD_RADIUS_VP;
        } else {
          const snap: HeroSourceSnapshot | null = this.heroSource;
          if (snap === null) {
            done();
            return;
          }
          winW = this.rootBoxW > 100 ? this.rootBoxW : (this.winWidthVp > 100 ? this.winWidthVp : snap.winW);
          winH = this.rootBoxH > 100 ? this.rootBoxH : (this.winHeightVp > 100 ? this.winHeightVp : snap.winH);
          const liveRect: HeroRectVp | null = HeroTransition.measureRectById(this.getUIContext(), snap.nodeId, true);
          targetRect = liveRect !== null ? liveRect : snap.rect;
          targetRadius = snap.radiusVp;
        }

        const target: HeroPlayerGeom = this.computeActiveHeroGeom(targetRect, targetRadius, winW, winH);

        this.heroWinW = winW;
        this.heroWinH = winH;
        this.heroClipW = winW;
        this.heroClipH = winH;
        this.heroScale = 1;
        this.heroTx = 0;
        this.heroTy = 0;
        this.heroInnerX = 0;
        this.heroInnerY = 0;
        this.heroRadius = 0;
        this.heroShellOpacity = 1;
        this.heroScrimAlpha = this.themeDark ? 0.44 : 0.28;
        this.heroPanelOpacity = 1;
        this.heroOverlayOpacity = 1;
        this.heroActive = true;

        const closeDurMs: number = toPip ? 320 : 340;
        this.heroFallbackTimer = setTimeout(() => {
          this.heroFallbackTimer = -1;
          done();
        }, 560);

        if (toPip) {
          this.heroPipRevealTimer = setTimeout(() => {
            this.heroPipRevealTimer = -1;
            InAppPipManager.revealFromHero();
          }, 265);
        }

        try {
          this.getUIContext().animateTo({
            duration: closeDurMs,
            curve: HeroTransition.closeCurve,
            onFinish: () => {
              done();
            }
          }, () => {
            this.heroScale = target.scale;
            this.heroTx = target.tx;
            this.heroTy = target.ty;
            this.heroClipW = target.clipW;
            this.heroClipH = target.clipH;
            this.heroInnerX = target.innerX;
            this.heroInnerY = target.innerY;
            this.heroRadius = target.radius;
          });
          this.getUIContext().animateTo({ duration: 130, curve: Motion.std }, () => {
            this.heroPanelOpacity = 0;
            this.heroOverlayOpacity = 0;
          });
          this.getUIContext().animateTo({ duration: 260, curve: Motion.std }, () => {
            this.heroScrimAlpha = 0;
          });
          if (!toPip && this.heroPopSnap !== null && this.resolvedStageCover() !== '') {
            this.getUIContext().animateTo({ duration: 190, delay: 40, curve: Motion.std }, () => {
              this.heroPopSnapOpacity = 0;
            });
          }
          this.getUIContext().animateTo({
            duration: toPip ? 60 : 75,
            delay: toPip ? 260 : 265,
            curve: Motion.std
          }, () => {
            this.heroShellOpacity = 0;
          });
        } catch (_e) {
          done();
        }
      },
      onPopEnded: (): void => {
        if (this.heroPopDoneFn !== null) {
          HeroTransition.endNavTransition(this.heroPopDoneFn);
          this.heroPopDoneFn = null;
        }
        this.clearHeroTimers();
        if (this.heroPopTargetPip) {
          InAppPipManager.revealFromHero();
        }
        // 保持 heroActive 与 heroShellOpacity=0 直至 NavDestination 销毁，避免退场末帧闪回全屏
        this.heroShellOpacity = 0;
      }
    };
    this.heroHandlerObj = handler;
    return handler;
  }

  private registerHeroHandlers(destId: string): void {
    HeroTransition.registerPlayer(destId, this.ensureHeroHandler());
  }

  private syncHdrDisplayState(active: boolean): void {
    const allowBoost: boolean = active && (PrefsStore.settings().hdrPlayEnabled || isHdrQuality(this.currentQuality));
    this.isHdrActive = allowBoost;
    if (allowBoost && this.pageActive && !this.appBackgrounded) {
      SafeArea.enterWideGamut(this.wideGamutToken);
    } else {
      SafeArea.leaveWideGamut(this.wideGamutToken);
    }
  }

  private hasTrackForQuality(qn: number): boolean {
    if (this.streamBundle === null) {
      return false;
    }
    for (let i = 0; i < this.streamBundle.dashVideos.length; i++) {
      if (this.streamBundle.dashVideos[i].id === qn) {
        return true;
      }
    }
    return false;
  }

  private tryDowngradeQualityOnStutter(): void {
    const ladder: number[] = [127, 126, 125, 120, 116, 112, 80, 64, 32, 16];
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

  private async refreshActiveStreamForRecovery(resumeMs: number): Promise<boolean> {
    if (!this.isPlaybackPermitted() || this.avCtrl === null) {
      return false;
    }
    const sessionSeq: number = this.videoSessionSeq;
    const ctrl: AvPlayerController = this.avCtrl;
    const targetQn: number = this.currentQuality > 0 ? this.currentQuality : 80;

    if (this.param.isLive === true && (this.param.roomId ?? 0) > 0) {
      const targetLiveQn: number = this.currentLiveQn > 0 ? this.currentLiveQn : PrefsStore.settings().liveQuality;
      const liveInfo: LivePlayInfo = await BiliVideoApi.fetchLivePlayInfo(this.param.roomId!, targetLiveQn);
      if (!this.isPlaybackPermitted() || sessionSeq !== this.videoSessionSeq || this.avCtrl !== ctrl) {
        return false;
      }
      if (liveInfo.roomId > 0) {
        this.liveRealRoomId = liveInfo.roomId;
      }
      if (liveInfo.qualities.length > 0) {
        this.liveQualities = liveInfo.qualities;
      }
      if (liveInfo.currentQn > 0) {
        this.currentLiveQn = liveInfo.currentQn;
      }
      const urls: string[] = [];
      for (let i = 0; i < liveInfo.candidates.length; i++) {
        urls.push(liveInfo.candidates[i].url);
      }
      if (urls.length === 0) {
        return false;
      }
      await ctrl.loadLiveStream(urls, true, true);
      return true;
    }

    const bvid: string = this.currentBvid;
    const cid: number = this.currentCid;
    const isBangumi: boolean = (this.detail !== null && this.detail.isBangumi === true) || this.param.isBangumi === true;
    const epId: number = this.currentEpId > 0 ? this.currentEpId : (this.param.epId ?? 0);
    if (!isBangumi && (bvid === '' || cid <= 0)) {
      return false;
    }

    let freshStream: PlayStreamBundle | null = null;
    if (isBangumi && (epId > 0 || cid > 0)) {
      freshStream = await BiliVideoApi.fetchBangumiPlayUrl(epId, cid, targetQn);
    } else {
      freshStream = await BiliVideoApi.fetchPlayUrl(bvid, cid, targetQn);
    }
    if (!this.isPlaybackPermitted() || sessionSeq !== this.videoSessionSeq || this.avCtrl !== ctrl) {
      return false;
    }
    const latestPos: number = this.currentMs > 0 ? this.currentMs : resumeMs;
    if (freshStream !== null && (freshStream.dashVideos.length > 0 || freshStream.durlFallbackUrl !== '')) {
      this.streamBundle = freshStream;
      const fallbackQn: number = Math.min(targetQn, 64);
      const mp4Resolver = (!isBangumi && bvid !== '' && cid > 0)
        ? (): Promise<string> => BiliVideoApi.fetchDirectMp4Url(bvid, cid, fallbackQn)
        : undefined;
      await ctrl.playBundle(
        freshStream,
        targetQn,
        freshStream.durlFallbackUrl,
        latestPos,
        true,
        this.audioOnlyMode,
        false,
        false,
        mp4Resolver,
        true,
        true
      );
      return true;
    }
    if (!isBangumi && bvid !== '' && cid > 0) {
      const freshMp4: string = await BiliVideoApi.fetchDirectMp4Url(bvid, cid, Math.min(targetQn, 64));
      if (this.isPlaybackPermitted() && sessionSeq === this.videoSessionSeq && this.avCtrl === ctrl && freshMp4 !== '') {
        await ctrl.loadDirectUrl(freshMp4, latestPos, true, true);
        return true;
      }
    }
    return false;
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

  /** 同步计算当前舞台逻辑宽度（直接锚定实时窗口尺寸，避免横竖屏旋转首帧沿用滞后的 onAreaChange 旧值） */
  private effectiveStageW(): number {
    const winW: number = this.winWidthVp > 100 ? this.winWidthVp : (this.stageW > 100 ? this.stageW : 390);
    if (this.isFullscreen) {
      return winW;
    }
    if (this.isWideSplitLayout()) {
      return this.splitStageWidth();
    }
    return winW;
  }

  /** 同步计算当前舞台逻辑高度（与 Flex 舞台尺寸表达式严格对齐，消除旋转首帧 XComponent 越界与二次补动画） */
  private effectiveStageH(): number {
    const winH: number = this.winHeightVp > 100 ? this.winHeightVp : (this.stageH > 100 ? this.stageH : 844);
    if (this.isFullscreen || this.isWideSplitLayout()) {
      return winH;
    }
    return this.portraitStageHeight();
  }

  private renderVideoBox(): VideoRenderBox {
    return computeVideoRenderBox(this.effectiveStageW(), this.effectiveStageH(), this.videoW, this.videoH, this.aspectMode);
  }

  private isVideoZoomed(): boolean {
    return Math.abs(this.videoScale - 1.0) > VIDEO_SCALE_SNAP_EPS;
  }

  private maxVideoPanX(scale: number): number {
    if (scale <= 1.0) {
      return 0;
    }
    const box: VideoRenderBox = this.renderVideoBox();
    const overflow: number = (box.w * scale - this.effectiveStageW()) * 0.5;
    return overflow > 0 ? overflow : 0;
  }

  private maxVideoPanY(scale: number): number {
    if (scale <= 1.0) {
      return 0;
    }
    const box: VideoRenderBox = this.renderVideoBox();
    const overflow: number = (box.h * scale - this.effectiveStageH()) * 0.5;
    return overflow > 0 ? overflow : 0;
  }

  private clampVideoPan(scale: number = this.videoScale): void {
    if (scale <= 1.02) {
      if (this.videoPanX !== 0 || this.videoPanY !== 0) {
        this.videoPanX = 0;
        this.videoPanY = 0;
      }
      return;
    }
    const maxX: number = this.maxVideoPanX(scale);
    const maxY: number = this.maxVideoPanY(scale);
    const nextX: number = Math.max(-maxX, Math.min(maxX, this.videoPanX));
    const nextY: number = Math.max(-maxY, Math.min(maxY, this.videoPanY));
    if (nextX !== this.videoPanX) {
      this.videoPanX = nextX;
    }
    if (nextY !== this.videoPanY) {
      this.videoPanY = nextY;
    }
  }

  private clearZoomHudTimer(): void {
    if (this.zoomHudHideTimer >= 0) {
      clearTimeout(this.zoomHudHideTimer);
      this.zoomHudHideTimer = -1;
    }
  }

  private scheduleHideZoomHud(delayMs: number = 850): void {
    this.clearZoomHudTimer();
    this.zoomHudHideTimer = setTimeout(() => {
      this.zoomHudHideTimer = -1;
      this.zoomHudVisible = false;
    }, delayMs);
  }

  private resetVideoZoom(flashHud: boolean = false): void {
    this.isPinching = false;
    this.isZoomInteracting = false;
    this.videoScale = 1.0;
    this.videoPanX = 0;
    this.videoPanY = 0;
    if (flashHud) {
      this.zoomHudVisible = true;
      this.scheduleHideZoomHud(700);
    } else {
      this.clearZoomHudTimer();
      this.zoomHudVisible = false;
    }
  }

  private formatVideoScale(scale: number): string {
    const clamped: number = Math.max(VIDEO_SCALE_MIN, Math.min(VIDEO_SCALE_MAX, scale));
    if (Math.abs(clamped - 1.0) <= 0.005) {
      return '1.0x';
    }
    if (clamped < 1.0) {
      return clamped.toFixed(2) + 'x';
    }
    return clamped.toFixed(1) + 'x';
  }

  private zoomHudNorm(): number {
    const safeScale: number = Math.max(VIDEO_SCALE_MIN, Math.min(VIDEO_SCALE_MAX, this.videoScale));
    const raw: number = (Math.log(safeScale) / Math.LN2) / 2.0;
    return Math.max(-1, Math.min(1, raw));
  }

  private zoomHudBarWidth(): number {
    const norm: number = this.zoomHudNorm();
    return Math.round(Math.abs(norm) * 52);
  }

  private zoomHudBarStartX(): number {
    const norm: number = this.zoomHudNorm();
    if (norm < 0) {
      return 52 - Math.round(-norm * 52);
    }
    return 52;
  }

  private cancelDragForPinch(): void {
    if (this.isDraggingSlider) {
      this.isDraggingSlider = false;
    }
    this.seekCancelArmed = false;
    this.fsSwipeArmed = false;
    this.fsSwipeAlreadyTriggered = false;
    this.fsSwipeHudText = '';
    this.dragMode = '';
    this.gestureHudKind = '';
    this.gestureHudText = '';
    if (this.volPanelMounted) {
      if (this.volPanelHideTimer >= 0) {
        clearTimeout(this.volPanelHideTimer);
        this.volPanelHideTimer = -1;
      }
      this.volPanelMounted = false;
    }
    if (this.longPressBoosting) {
      this.longPressBoosting = false;
      this.longPressLockArmed = false;
      this.speedLockedBySlide = false;
      this.playbackSpeed = this.speedBeforeBoost;
      if (this.avCtrl !== null) {
        this.avCtrl.setSpeed(this.speedBeforeBoost);
      }
    }
  }

  private finishPinchZoom(): void {
    if (!this.isPinching) {
      return;
    }
    this.isPinching = false;
    this.isZoomInteracting = false;
    this.lastPinchEndMs = Date.now();
    if (Math.abs(this.videoScale - 1.0) <= VIDEO_SCALE_SNAP_EPS) {
      if (this.videoScale !== 1.0) {
        Haptics.tick();
      }
      this.videoScale = 1.0;
      this.videoPanX = 0;
      this.videoPanY = 0;
    } else {
      this.clampVideoPan();
    }
    this.scheduleHideZoomHud();
  }

  private isPortraitVideo(): boolean {
    return this.videoH > this.videoW * 1.05;
  }

  private isPortraitFullscreen(): boolean {
    return this.isFullscreen && this.winHeightVp >= this.winWidthVp;
  }

  private isLandscapeFullscreen(): boolean {
    return this.isFullscreen && this.winWidthVp > this.winHeightVp;
  }

  private isWideSplitViewportForPortrait(): boolean {
    // 折叠屏展开态（Mate X / Pura X 等 600vp+ 近方/宽内屏）与平板统一支持竖屏视频左右分栏
    return this.winWidthVp >= BREAKPOINT_SM_END;
  }

  private isPortraitSplitLayout(): boolean {
    return !this.isFullscreen &&
      this.param.isLive !== true &&
      this.isPortraitVideo() &&
      this.isWideSplitViewportForPortrait();
  }

  private isWideSplitLayout(): boolean {
    return (!this.isFullscreen && this.winWidthVp >= 820 && this.winWidthVp > this.winHeightVp) ||
      this.isPortraitSplitLayout();
  }

  private splitStageWidth(): number {
    const w: number = this.winWidthVp > 100 ? this.winWidthVp : 840;
    if (this.isPortraitSplitLayout()) {
      const availH: number = this.winHeightVp > 240 ? this.winHeightVp : 760;
      const vRatio: number = (this.videoW > 0 && this.videoH > 0) ? (this.videoW / this.videoH) : (9 / 16);
      // 参照 pilipalax 折叠屏展开态竖屏左右分栏：左侧按视频真实竖屏比例满高铺满（最高约 62%），右侧保持清晰可读信息栏
      const idealW: number = Math.round(availH * vRatio);
      const minRightW: number = w >= 720 ? 292 : 262;
      const maxLeftW: number = Math.max(240, Math.min(Math.round(w * 0.62), w - minRightW));
      const minLeftW: number = Math.min(maxLeftW, Math.max(260, Math.round(w * 0.38)));
      return Math.max(minLeftW, Math.min(maxLeftW, idealW));
    }
    return Math.max(440, Math.min(Math.round(w * 0.58), w - 360));
  }

  private isCompactSplitPanel(): boolean {
    if (this.isWideSplitLayout()) {
      return (this.winWidthVp - this.splitStageWidth()) < 360;
    }
    return isCompactWidth(this.winWidthVp);
  }

  private estimatedPortraitPanelHeight(): number {
    if (this.isWideSplitLayout()) {
      return this.winHeightVp > 100 ? this.winHeightVp : 760;
    }
    const h: number = this.winHeightVp > 100 ? this.winHeightVp : 844;
    return Math.max(0, h - this.topInset - this.portraitStageHeight());
  }

  /** 下半区信息面板高度局促（小折叠 1:1 外屏 / 半高分屏等）：收起悬浮大圆钮并允许评论区头部随列表滚动，避免遮挡与零可视区 */
  private isCompactPanelHeight(): boolean {
    return !this.isFullscreen && !this.isWideSplitLayout() && this.estimatedPortraitPanelHeight() < 240;
  }

  private relatedGridCols(): number {
    if (this.isWideSplitLayout()) {
      return 1;
    }
    return resolveListColumns(this.winWidthVp);
  }

  private relatedRows(): VideoCardItem[][] {
    const cols: number = this.relatedGridCols();
    const rows: VideoCardItem[][] = [];
    for (let i = 0; i < this.related.length; i += cols) {
      rows.push(this.related.slice(i, i + cols));
    }
    return rows;
  }

  private portraitStageHeight(): number {
    const w: number = this.winWidthVp > 100 ? this.winWidthVp : 390;
    const h: number = this.winHeightVp > 100 ? this.winHeightVp : 844;
    const byRatio: number = Math.round(w / 1.777);
    if (isCompactHeight(h)) {
      const availH: number = Math.max(200, h - this.topInset);
      const shortMaxH: number = Math.max(126, Math.round(availH * 0.48));
      return Math.max(120, Math.min(byRatio, shortMaxH));
    }
    const maxRatio: number = (w >= BREAKPOINT_SM_END && h >= BREAKPOINT_SM_END) ? 0.50 : 0.44;
    const maxH: number = Math.max(200, Math.round(h * maxRatio));
    return Math.max(180, Math.min(byRatio, maxH));
  }

  private showTopBarTitle(): boolean {
    // 竖屏半屏时下方简介区已完整展示视频大标题，顶栏空间有限，仅在全屏/宽屏/直播时显示顶栏标题，避免与弹幕/画质/倍速/投屏控件挤压重叠
    return this.isFullscreen || this.stageW >= 520 || this.param.isLive === true;
  }

  private showWideFullscreenPills(): boolean {
    return this.isFullscreen && this.stageW >= 520;
  }

  private isWideFullscreenBar(): boolean {
    return this.isFullscreen && this.stageW >= 520;
  }

  private ctrlTopBackSize(): number {
    return this.isWideFullscreenBar() ? 42 : (this.isFullscreen ? 36 : 32);
  }

  private ctrlTopBackIcon(): number {
    return this.isWideFullscreenBar() ? 23 : (this.isFullscreen ? 21 : 19);
  }

  private ctrlTopActionSize(): number {
    return this.isWideFullscreenBar() ? 40 : (this.isFullscreen ? 35 : 30);
  }

  private ctrlTopTitleFont(): number {
    return this.isWideFullscreenBar() ? 16 : (this.isFullscreen ? 14.5 : Tokens.fsFoot);
  }

  private ctrlTopPillFont(): number {
    return this.isWideFullscreenBar() ? 14 : (this.isFullscreen ? 13 : 11);
  }

  private ctrlTopPillPadH(): number {
    return this.isWideFullscreenBar() ? 11 : (this.isFullscreen ? 9 : 7);
  }

  private ctrlTopPillPadV(): number {
    return this.isWideFullscreenBar() ? 7 : (this.isFullscreen ? 5.5 : 4);
  }

  private ctrlTopGearSize(): number {
    return this.isWideFullscreenBar() ? 34 : (this.isFullscreen ? 28 : 24);
  }

  private ctrlTopGearIcon(): number {
    return this.isWideFullscreenBar() ? 16 : (this.isFullscreen ? 14 : 12.5);
  }

  private ctrlBotTimeFont(): number {
    return this.isWideFullscreenBar() ? 14 : (this.isFullscreen ? 13 : 11);
  }

  private ctrlBotPlaySize(): number {
    return this.isWideFullscreenBar() ? 44 : (this.isFullscreen ? 40 : 32);
  }

  private ctrlBotPlayIcon(): number {
    return this.isWideFullscreenBar() ? 25 : (this.isFullscreen ? 23 : 19);
  }

  private ctrlBotEpBtnSize(): number {
    return this.isWideFullscreenBar() ? 40 : (this.isFullscreen ? 36 : 30);
  }

  private ctrlBotEpIcon(): number {
    return this.isWideFullscreenBar() ? 20 : (this.isFullscreen ? 18 : 16);
  }

  private ctrlBotFsSize(): number {
    return this.isWideFullscreenBar() ? 44 : (this.isFullscreen ? 42 : 40);
  }

  private ctrlBotFsIcon(): number {
    return this.isWideFullscreenBar() ? 23 : (this.isFullscreen ? 21 : 18);
  }

  private ctrlBotPillFont(): number {
    return this.isWideFullscreenBar() ? 14 : (this.isFullscreen ? 13 : 11);
  }

  private ctrlBotPillIcon(): number {
    return this.isWideFullscreenBar() ? 16 : (this.isFullscreen ? 14.5 : 12);
  }

  private ctrlBotPillPadH(): number {
    return this.isWideFullscreenBar() ? 13 : (this.isFullscreen ? 10 : 8);
  }

  private ctrlBotPillPadV(): number {
    return this.isWideFullscreenBar() ? 7.5 : (this.isFullscreen ? 6.5 : 5);
  }

  /**
   * 滑动快进/快退低加速度平滑映射：
   * - 扣除起手阈值偏移，避免刚触发横滑时时间突然跳变；
   * - 以不低于 520vp 的参考宽度归一化，消除竖屏灵敏度翻倍；
   * - 默认自适应模式按时长平方根阻尼封顶，并采用低加速渐进曲线，微调细腻易控。
   */
  private computeSlideSeekDeltaMs(offsetX: number, rangeCfg: string): number {
    if (this.durationMs <= 0) {
      return 0;
    }
    const dx: number = offsetX - this.seekPanStartOffsetX;
    if (dx === 0) {
      return 0;
    }
    const refW: number = Math.max(520, this.stageW);
    let spanMs: number = 0;
    if (rangeCfg === '30') {
      spanMs = 30000;
    } else if (rangeCfg === '60') {
      spanMs = 60000;
    } else if (rangeCfg === '90') {
      spanMs = 90000;
    } else if (rangeCfg === '180') {
      spanMs = 180000;
    } else {
      const durSec: number = this.durationMs / 1000;
      const adaptiveSec: number = Math.min(durSec * 0.6, 20 + Math.sqrt(durSec) * 2.0);
      spanMs = Math.min(this.durationMs, Math.max(15000, Math.round(adaptiveSec * 1000)));
    }
    const absU: number = Math.abs(dx) / refW;
    const curvedU: number = 0.48 * absU + 0.52 * absU * Math.min(1.0, absU);
    return (dx >= 0 ? 1 : -1) * curvedU * spanMs;
  }

  private shouldShowOnlineWatching(): boolean {
    return this.settingsRev >= 0 &&
      this.param.isLive !== true &&
      PrefsStore.settings().showOnlineWatching &&
      this.onlineTotal.trim() !== '';
  }

  private shouldShowHomeButton(): boolean {
    return !this.isFullscreen && (this.videoHistoryDepth > 0 || this.navStackDepth > 1);
  }

  private showOnlinePillInlineInTopBar(): boolean {
    if (!this.shouldShowOnlineWatching()) {
      return false;
    }
    const extraLeft: number = this.shouldShowHomeButton() ? 64 : 0;
    if (this.showTopBarTitle()) {
      return this.stageW >= (520 + extraLeft);
    }
    const hasStoryPill: boolean = this.isPortraitVideo() && !this.isFullscreen;
    const hasVrPill: boolean = this.isVrVideo || this.vrModeActive;
    const extraRight: number = (hasStoryPill ? 120 : 0) + (hasVrPill ? 46 : 0);
    return this.stageW >= (340 + extraLeft + extraRight);
  }

  private ownerSubtitleText(): string {
    if (this.detail !== null && this.detail.isBangumi === true) {
      const bParts: string[] = [];
      if (this.detail.tname !== '') {
        bParts.push(this.detail.tname);
      }
      if (this.detail.seasonEpisodes !== undefined && this.detail.seasonEpisodes.length > 0) {
        bParts.push('全' + this.detail.seasonEpisodes.length + '话');
      }
      return bParts.join(' · ');
    }
    const parts: string[] = [];
    if (this.ownerFans >= 0) {
      parts.push(Format.count(this.ownerFans) + '粉丝');
    }
    if (this.ownerVideos >= 0) {
      parts.push(Format.count(this.ownerVideos) + '视频');
    }
    return parts.join(' · ');
  }

  private clearOwnerCardStats(): void {
    this.ownerStatsSeq++;
    this.ownerStatsMid = 0;
    this.ownerStatsLoadingMid = 0;
    this.ownerFans = -1;
    this.ownerVideos = -1;
    this.ownerFollowed = false;
    this.ownerFollowTouched = false;
  }

  private requestOwnerCardStats(mid: number, force: boolean = false): void {
    if (this.param.isLive === true || !Number.isFinite(mid) || mid <= 0) {
      return;
    }
    const cleanMid: number = Math.floor(mid);
    if (!force && (cleanMid === this.ownerStatsMid || cleanMid === this.ownerStatsLoadingMid)) {
      return;
    }
    if (cleanMid !== this.ownerStatsMid) {
      this.ownerFans = -1;
      this.ownerVideos = -1;
      this.ownerStatsMid = 0;
      this.ownerFollowed = false;
      this.ownerFollowTouched = false;
    }
    const reqSeq: number = ++this.ownerStatsSeq;
    this.ownerStatsLoadingMid = cleanMid;
    void BiliUserApi.fetchOwnerCardStats(cleanMid).then((stats: OwnerCardStats | null) => {
      if (this.pageDisposed || reqSeq !== this.ownerStatsSeq) {
        return;
      }
      this.ownerStatsLoadingMid = 0;
      if (stats === null) {
        return;
      }
      if (this.detail !== null && (this.detail.isBangumi === true || (this.detail.ownerMid > 0 && this.detail.ownerMid !== cleanMid))) {
        return;
      }
      this.ownerStatsMid = cleanMid;
      this.ownerFans = stats.fans;
      this.ownerVideos = stats.videos;
      if (!this.ownerFollowTouched && stats.hasFollowState && BiliHttp.hasLoginCookie()) {
        this.ownerFollowed = stats.following;
      }
    });
  }

  private topOverlaySafePad(): number {
    return (this.isPortraitFullscreen() || this.isWideSplitLayout()) ? this.topInset : 0;
  }

  private audioOnlyCoverSize(): number {
    if (this.isFullscreen) {
      return this.stageH < 340 ? 108 : 140;
    }
    if (this.stageH < 235) {
      return 60;
    }
    if (this.stageH < 280) {
      return 76;
    }
    return 92;
  }

  private audioOnlyBottomAvoid(): number {
    if (this.isFullscreen || !this.controlsVisible || this.screenLocked) {
      return 0;
    }
    if (this.stageH < 235) {
      return 38;
    }
    if (this.stageH < 300) {
      return 32;
    }
    return 0;
  }

  private openCurrentInStory(): void {
    if (this.param.isLive === true || this.currentBvid === '') {
      return;
    }
    Haptics.tap();
    const d: VideoDetailModel | null = this.detail;
    const card: VideoCardItem = {
      id: 'story_from_player_' + this.currentBvid,
      bvid: this.currentBvid,
      aid: d !== null ? d.aid : this.param.aid,
      cid: this.currentCid,
      title: d !== null ? d.title : this.param.title,
      cover: d !== null && d.cover !== '' ? d.cover : this.param.cover,
      ownerName: d !== null && d.ownerName !== '' ? d.ownerName : this.param.ownerName,
      ownerMid: d !== null && d.ownerMid > 0 ? d.ownerMid : this.param.ownerMid,
      ownerFace: d !== null && d.ownerFace !== '' ? d.ownerFace : this.param.ownerFace,
      viewCount: d !== null && d.viewCount > 0 ? d.viewCount : (this.param.viewCount ?? 0),
      danmakuCount: d !== null ? d.danmakuCount : 0,
      likeCount: this.likeCount,
      duration: Math.round(this.durationMs / 1000),
      pubdate: d !== null ? d.pubdate : 0,
      tname: d !== null ? d.tname : '',
      badgeText: '',
      isLive: false,
      roomId: 0,
      progressSec: Math.round(this.currentMs / 1000),
      width: this.videoW,
      height: this.videoH
    };
    this.pageActive = false;
    if (this.avCtrl !== null) {
      this.avCtrl.silenceAndPauseNow(false);
    }
    const sp: StoryRouteParam = { initialItems: [card], startIndex: 0 };
    this.stack.pushPathByName('story', sp);
  }

  private triggerStackDoubleSeek(side: string, seekSec: number): void {
    if (this.dblSeekResetTimer >= 0) {
      clearTimeout(this.dblSeekResetTimer);
      this.dblSeekResetTimer = -1;
    }
    if (this.dblSeekSide === side) {
      this.dblSeekAccumSec += seekSec;
    } else {
      this.dblSeekSide = side;
      this.dblSeekAccumSec = seekSec;
    }
    this.dblSeekResetTimer = setTimeout(() => {
      this.dblSeekResetTimer = -1;
      this.dblSeekSide = '';
      this.dblSeekAccumSec = 0;
    }, 850);
  }

  private applyAspectMode(next: string): void {
    this.aspectMode = next;
    this.resetVideoZoom(false);
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.lockAspectRatio) {
      cfg.savedAspectRatio = next;
      PrefsStore.saveSettings(cfg);
    }
    Haptics.tick();
    Toast.info('画面比例：' + this.aspectLabelOf(next));
  }

  private cycleAspectRatio(): void {
    const idx: number = ASPECT_MODES.indexOf(this.aspectMode);
    const next: string = ASPECT_MODES[(idx + 1) % ASPECT_MODES.length];
    this.applyAspectMode(next);
  }

  private aspectLabelOf(mode: string): string {
    if (mode === 'fill') {
      return '裁剪填充';
    }
    if (mode === 'stretch') {
      return '拉伸铺满';
    }
    if (mode === '16:9' || mode === '4:3' || mode === '1:1') {
      return mode;
    }
    return '默认适应';
  }

  private aspectLabel(): string {
    return this.aspectLabelOf(this.aspectMode);
  }

  private loopModeLabel(mode: string): string {
    if (mode === 'single') {
      return '单集循环';
    }
    if (mode === 'list') {
      return '顺序连播';
    }
    if (mode === 'reverse') {
      return '倒序连播';
    }
    if (mode === 'random') {
      return '随机连播';
    }
    return '播完暂停';
  }

  private setLoopMode(mode: string): void {
    this.playLoopMode = mode;
    if (this.avCtrl !== null) {
      this.avCtrl.setLooping(mode === 'single');
    }
    const cfg: AppSettings = PrefsStore.settings();
    cfg.playLoopMode = mode;
    PrefsStore.saveSettings(cfg);
    Haptics.tick();
    Toast.info('播放模式：' + this.loopModeLabel(mode));
  }

  private clearSleepTimer(): void {
    if (this.sleepInterval >= 0) {
      clearInterval(this.sleepInterval);
      this.sleepInterval = -1;
    }
    this.sleepRemainSec = 0;
  }

  private setSleepTimer(minutes: number): void {
    this.clearSleepTimer();
    this.sleepModeMin = minutes;
    Haptics.tick();
    if (minutes === 0) {
      Toast.info('已关闭定时暂停');
      return;
    }
    if (minutes === -1) {
      Toast.info('定时关闭：播完当前集后暂停');
      return;
    }
    this.sleepRemainSec = minutes * 60;
    Toast.info('已设置 ' + minutes + ' 分钟后自动暂停');
    this.sleepInterval = setInterval(() => {
      if (this.sleepRemainSec > 1) {
        this.sleepRemainSec -= 1;
      } else {
        this.clearSleepTimer();
        this.sleepModeMin = 0;
        if (this.avCtrl !== null) {
          this.avCtrl.pause();
        }
        Toast.info('定时时间已到，已暂停播放');
      }
    }, 1000);
  }

  private sleepLabelOf(min: number): string {
    if (min === 0) {
      return '不开启';
    }
    if (min === -1) {
      return '播完本集';
    }
    return min + ' 分钟';
  }

  private isCustomSleepActive(): boolean {
    return this.sleepModeMin > 0 && SLEEP_MINUTES.indexOf(this.sleepModeMin) < 0;
  }

  private adjustCustomSleepDraft(delta: number): void {
    const parsed: number = parseInt(this.sleepCustomInput.trim(), 10);
    const base: number = Number.isFinite(parsed) && parsed > 0 ? parsed : 45;
    const next: number = Math.max(1, Math.min(1440, base + delta));
    this.sleepCustomInput = String(next);
    Haptics.tick();
  }

  private applyCustomSleepTimer(): void {
    const raw: string = this.sleepCustomInput.trim();
    const mins: number = parseInt(raw, 10);
    if (!/^\d+$/.test(raw) || !Number.isFinite(mins) || mins < 1 || mins > 1440) {
      Toast.info('请输入 1 ~ 1440 分钟的整数');
      return;
    }
    this.sleepCustomEditorOpen = false;
    this.setSleepTimer(mins);
  }

  private async toggleAudioOnlyMode(): Promise<void> {
    const next: boolean = !this.audioOnlyMode;
    this.audioOnlyMode = next;
    this.playError = '';
    if (next) {
      this.resetVideoZoom(false);
    }
    this.syncAutoSystemPiP();
    if (this.vrModeActive) {
      this.vrCtrl.setPaused(next);
    }
    Haptics.toggle(next);
    if (this.streamBundle !== null && this.avCtrl !== null) {
      this.isBuffering = true;
      const pos: number = this.currentMs;
      const safeQn: number = (this.currentQuality > 0 && this.currentQuality < 30000) ? this.currentQuality : 80;
      await this.avCtrl.playBundle(
        this.streamBundle,
        safeQn,
        this.streamBundle.durlFallbackUrl,
        pos,
        true,
        next,
        false,
        false,
        undefined,
        true
      );
      if (this.pageDisposed || this.audioOnlyMode !== next) {
        return;
      }
      Toast.ok(next ? '已切换「听视频」纯音频省流模式' : '已恢复视频画面');
    } else {
      Toast.ok(next ? '已切换「听视频」模式' : '已恢复视频画面');
    }
  }

  private onGlobalSettingsRev(): void {
    this.syncDanmakuStateFromPrefs();
    this.syncAiCommentGuardFromPrefs();
    const cfg: AppSettings = PrefsStore.settings();
    this.autoRotateMode = this.resolveAutoRotateMode(cfg);
    this.autoRotateLargeScreenFs = cfg.autoRotateLargeScreenFullscreen;
    this.autoRotateReturnComments = cfg.autoRotateReturnComments;
    this.autoSystemPipEnabled = cfg.autoSystemPipOnBackground;
    void SafeArea.syncPlayerAutoRotatePolicy(cfg.autoRotatePlayer, this.isFullscreen, this.isPortraitVideo());
    this.syncGravitySensorWatch();
    this.syncAutoSystemPiP();
    if (cfg.autoRotatePlayer) {
      this.syncAutoFullscreenFromWindow(true);
    }
  }

  private onAppForegroundResume(): void {
    if (!this.pageActive || this.pageDisposed || this.openingInAppPip || this.popCommitted) {
      return;
    }
    this.appBackgrounded = false;
    if (this.avCtrl !== null && !this.avCtrl.isPipActive()) {
      this.enteringPip = false;
    }
    this.syncGravitySensorWatch();
    this.syncAutoSystemPiP();
  }

  private syncAiCommentGuardFromPrefs(): void {
    const cfg: AppSettings = PrefsStore.settings();
    const prevMode: string = this.lastAiFilterMode;
    const prevDropSig: string = this.lastDropFilterSig;
    const nextSig: string = AiCommentGuard.configSignature(cfg);
    if (nextSig === this.lastAiConfigSig) {
      return;
    }
    const nextDropSig: string = AiCommentGuard.dropFilterSignature(cfg);
    this.lastAiFilterMode = cfg.aiCommentFilterMode;
    this.lastAiConfigSig = nextSig;
    this.lastDropFilterSig = nextDropSig;
    this.unfoldedAiCommentIds = [];
    const targetOid: string = this.loadedCommentOid !== '' ? this.loadedCommentOid : this.resolveCommentOid(this.currentBvid);
    const shouldReload: boolean = prevMode === 'hide' ||
      prevDropSig !== nextDropSig ||
      (this.comments.length === 0 && (this.commentFilteredOutCount > 0 || this.commentLoadError !== ''));
    if (shouldReload && targetOid !== '') {
      void this.loadVideoComments(targetOid, this.commentSortMode, this.videoSessionSeq);
      if (this.subSheetOpen && this.subRoot !== null) {
        this.openSubReplies(this.subRoot);
      }
      return;
    }
    const upMid: number = this.resolveCurrentOwnerMid();
    if (this.comments.length > 0) {
      const prevLen: number = this.comments.length;
      const reapplied: CommentItem[] = HomeFilterEngine.reapplyCommentFilter(this.comments, upMid, false);
      this.comments = reapplied;
      if (reapplied.length === 0 && prevLen > 0) {
        this.commentFilteredOutCount = prevLen;
      }
      this.scheduleMainAvatarScan(this.comments, true);
    }
    if (this.subReplies.length > 0) {
      this.subReplies = HomeFilterEngine.reapplyCommentFilter(this.subReplies, upMid, true);
      this.scheduleSubAvatarScan(this.subReplies, true);
    }
  }

  private isAiUnfolded(key: string): boolean {
    return this.unfoldedAiCommentIds.indexOf(key) >= 0;
  }

  private unfoldAiComment(key: string): void {
    if (this.unfoldedAiCommentIds.indexOf(key) < 0) {
      this.unfoldedAiCommentIds = this.unfoldedAiCommentIds.concat([key]);
    }
  }

  private isAiFolded(c: CommentItem, key: string): boolean {
    return AiCommentGuard.shouldFold(c, this.aiCommentFilterMode, this.aiCommentThreshold, this.isAiUnfolded(key));
  }

  private blockAiCommentUser(c: CommentItem): void {
    if (c.mid <= 0) {
      return;
    }
    PrefsStore.addLocalBlockedUp(c.mid, c.uname);
    AiCommentGuard.notifyBlockedMidsInScope(c.oid !== '' ? c.oid : this.loadedCommentOid, c.type > 0 ? c.type : 1, [c.mid]);
    this.comments = AiCommentGuard.removeMidFromList(this.comments, c.mid);
    this.subReplies = AiCommentGuard.removeMidFromList(this.subReplies, c.mid);
    Toast.ok('已拉黑该用户并移除评论');
  }

  private batchBlockAiCommentMids(mids: number[]): void {
    if (mids.length === 0) {
      return;
    }
    this.comments = AiCommentGuard.removeMidsFromList(this.comments, mids);
    this.subReplies = AiCommentGuard.removeMidsFromList(this.subReplies, mids);
  }

  private scheduleMainAvatarScan(list: CommentItem[], resetScope: boolean): void {
    AiCommentGuard.scheduleGreyZoneScan(
      this.aiMainScopeKey,
      list,
      this.resolveCurrentOwnerMid(),
      (rpid: string, newScore: number, newReason: string, mode: string) => {
        if (this.pageDisposed) {
          return;
        }
        const next: CommentItem[] | null = AiCommentGuard.applyAvatarHitToList(
          this.comments, rpid, newScore, newReason, mode
        );
        if (next !== null) {
          this.comments = next;
        }
      },
      resetScope
    );
  }

  private scheduleSubAvatarScan(list: CommentItem[], resetScope: boolean): void {
    AiCommentGuard.scheduleGreyZoneScan(
      this.aiSubScopeKey,
      list,
      this.resolveCurrentOwnerMid(),
      (rpid: string, newScore: number, newReason: string, mode: string) => {
        if (this.pageDisposed) {
          return;
        }
        const next: CommentItem[] | null = AiCommentGuard.applyAvatarHitToList(
          this.subReplies, rpid, newScore, newReason, mode
        );
        if (next !== null) {
          this.subReplies = next;
        }
      },
      resetScope,
      true
    );
  }

  private syncDanmakuStateFromPrefs(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.danmakuOn = cfg.danmakuOn;
    this.danmakuOpacity = cfg.danmakuOpacity;
    this.danmakuFontScale = cfg.danmakuFontScale;
    this.danmakuArea = cfg.danmakuArea;
    this.danmakuSpeed = cfg.danmakuSpeed;
    this.danmakuLineHeight = cfg.danmakuLineHeight;
    this.danmakuStrokeStyle = cfg.danmakuStrokeStyle;
    this.danmakuStrokeWidth = cfg.danmakuStrokeWidth;
    this.danmakuFontWeight = cfg.danmakuFontWeight;
    this.danmakuTopMargin = cfg.danmakuTopMargin;
    this.danmakuDensity = cfg.danmakuDensity;
    this.danmakuMinWeight = cfg.danmakuMinWeight;
    this.danmakuAdaptiveSize = cfg.danmakuAdaptiveSize;
    this.danmakuUniformWhite = cfg.danmakuUniformWhite;
    this.danmakuBottomAvoidSub = cfg.danmakuBottomAvoidSub;
    this.danmakuLiveShowUser = cfg.danmakuLiveShowUser;
    this.danmakuLiveArea = cfg.danmakuLiveArea;
    this.danmakuLiveChatFontSize = cfg.danmakuLiveChatFontSize;
    this.danmakuLiveShowMedal = cfg.danmakuLiveShowMedal;
    this.danmakuLiveShowScBanner = cfg.danmakuLiveShowScBanner;
    this.dmBlockScroll = cfg.danmakuBlockScroll;
    this.dmBlockTop = cfg.danmakuBlockTop;
    this.dmBlockBottom = cfg.danmakuBlockBottom;
    this.dmBlockColor = cfg.danmakuBlockColor;
    this.dmMergeDup = cfg.danmakuMergeDup;
    this.dmMergeScaleOn = cfg.danmakuMergeScaleOn;
    this.dmMergeThreshold = cfg.danmakuMergeThreshold;
    this.dmMergeRate = cfg.danmakuMergeRate;
    this.dmBlockedWords = cfg.danmakuBlockedWords.slice();
    this.dmBlockedHashes = cfg.danmakuBlockedHashes.slice();
  }

  private effectiveDanmakuArea(): number {
    if (this.param.isLive === true && this.danmakuLiveArea > 0) {
      return this.danmakuLiveArea;
    }
    return this.danmakuArea;
  }

  private danmakuBottomAvoidVp(): number {
    if (!this.danmakuBottomAvoidSub) {
      return 10;
    }
    const hasSub: boolean = this.subtitleOn && !this.audioOnlyMode &&
      (this.activeSubtitleText !== '' || this.activeSecondarySubText !== '');
    if (hasSub) {
      return this.controlsVisible ? 104 : 62;
    }
    return this.controlsVisible ? 52 : 10;
  }

  private isLiveMsgBlocked(msg: LiveDanmakuMsg): boolean {
    if (msg.isSelf === true) {
      return false;
    }
    if (this.dmBlockedHashes.length > 0 && msg.uid > 0) {
      if (this.dmBlockedHashes.indexOf('live_' + msg.uid) >= 0) {
        return true;
      }
    }
    if (this.dmBlockedWords.length > 0 && matchAnyPattern(msg.content, this.dmBlockedWords)) {
      return true;
    }
    return false;
  }

  private saveDanmakuPrefs(): void {
    const cfg: AppSettings = PrefsStore.settings();
    cfg.danmakuOn = this.danmakuOn;
    cfg.danmakuOpacity = this.danmakuOpacity;
    cfg.danmakuFontScale = this.danmakuFontScale;
    cfg.danmakuArea = this.danmakuArea;
    cfg.danmakuSpeed = this.danmakuSpeed;
    cfg.danmakuLineHeight = this.danmakuLineHeight;
    cfg.danmakuBlockScroll = this.dmBlockScroll;
    cfg.danmakuBlockTop = this.dmBlockTop;
    cfg.danmakuBlockBottom = this.dmBlockBottom;
    cfg.danmakuBlockColor = this.dmBlockColor;
    cfg.danmakuMergeDup = this.dmMergeDup;
    cfg.danmakuMergeScaleOn = this.dmMergeScaleOn;
    cfg.danmakuMergeThreshold = this.dmMergeThreshold;
    cfg.danmakuMergeRate = this.dmMergeRate;
    cfg.danmakuBlockedWords = this.dmBlockedWords.slice();
    cfg.danmakuBlockedHashes = this.dmBlockedHashes.slice();
    PrefsStore.saveSettings(cfg);
  }

  private resetDanmakuLikeCache(): void {
    this.dmLikeStats.clear();
    this.dmLikePending.clear();
    this.dmStatsFetched.clear();
    this.dmListQuery = '';
    this.dmListAnchorMs = 0;
    this.pickedDanmaku = null;
    if (this.pickedDmHideTimer >= 0) {
      clearTimeout(this.pickedDmHideTimer);
      this.pickedDmHideTimer = -1;
    }
    this.dmLikeRev += 1;
  }

  private canLikeDanmaku(dm: DanmakuItem): boolean {
    return this.param.isLive !== true && this.currentCid > 0 && BiliDanmakuApi.isRealDanmakuId(dm.id);
  }

  private isDanmakuLiked(dm: DanmakuItem): boolean {
    const _rev: number = this.dmLikeRev;
    if (_rev < 0) {
      return false;
    }
    const stat: DanmakuLikeStat | undefined = this.dmLikeStats.get(dm.id);
    if (stat !== undefined) {
      return stat.userLike;
    }
    return dm.isLiked === true;
  }

  private danmakuLikeCount(dm: DanmakuItem): number {
    const _rev: number = this.dmLikeRev;
    if (_rev < 0) {
      return 0;
    }
    const stat: DanmakuLikeStat | undefined = this.dmLikeStats.get(dm.id);
    if (stat !== undefined) {
      return stat.likes;
    }
    return dm.likeCount ?? 0;
  }

  private schedulePickedDmAutoHide(delayMs: number = 5500): void {
    if (this.pickedDmHideTimer >= 0) {
      clearTimeout(this.pickedDmHideTimer);
    }
    this.pickedDmHideTimer = setTimeout(() => {
      this.pickedDmHideTimer = -1;
      this.pickedDanmaku = null;
    }, delayMs);
  }

  private fetchDanmakuLikeStatsBatch(items: DanmakuItem[], force: boolean = false): void {
    if (this.param.isLive === true || this.currentCid <= 0 || items.length === 0) {
      return;
    }
    const cidSnap: number = this.currentCid;
    const ids: string[] = [];
    for (let i = 0; i < items.length && ids.length < 40; i++) {
      const id: string = items[i].id.trim();
      if (!BiliDanmakuApi.isRealDanmakuId(id)) {
        continue;
      }
      if (!force && this.dmStatsFetched.has(id)) {
        continue;
      }
      this.dmStatsFetched.add(id);
      ids.push(id);
    }
    if (ids.length === 0) {
      return;
    }
    void BiliDanmakuApi.fetchDanmakuLikeStats(cidSnap, ids).then((stats: Map<string, DanmakuLikeStat>) => {
      if (this.pageDisposed || cidSnap !== this.currentCid || stats.size === 0) {
        return;
      }
      stats.forEach((val: DanmakuLikeStat, key: string) => {
        if (!this.dmLikePending.has(key)) {
          this.dmLikeStats.set(key, val);
        }
      });
      this.dmLikeRev += 1;
    });
  }

  private toggleDanmakuLike(dm: DanmakuItem): void {
    if (!this.canLikeDanmaku(dm)) {
      Toast.info('该弹幕暂不支持点赞');
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号后再点赞弹幕');
      return;
    }
    const dmId: string = dm.id.trim();
    if (this.dmLikePending.has(dmId)) {
      return;
    }
    const prev: DanmakuLikeStat = this.dmLikeStats.get(dmId) ?? {
      likes: dm.likeCount ?? 0,
      userLike: dm.isLiked === true
    };
    const nextLike: boolean = !prev.userLike;
    const nextLikes: number = nextLike ? (prev.likes + 1) : Math.max(0, prev.likes - 1);

    this.dmLikePending.add(dmId);
    this.dmLikeStats.set(dmId, { likes: nextLikes, userLike: nextLike });
    this.dmStatsFetched.add(dmId);
    this.dmLikeRev += 1;

    if (this.pickedDanmaku !== null && this.pickedDanmaku.id === dm.id) {
      this.schedulePickedDmAutoHide(5500);
    }
    if (nextLike) {
      if (PrefsStore.settings().likeHaptics) {
        Haptics.confirm();
      }
    } else {
      Haptics.soft();
    }

    const cidSnap: number = this.currentCid;
    void BiliDanmakuApi.thumbupDanmaku(cidSnap, dmId, nextLike).then((res: DanmakuThumbupResult) => {
      this.dmLikePending.delete(dmId);
      if (this.pageDisposed || cidSnap !== this.currentCid) {
        return;
      }
      if (res.ok) {
        Toast.ok(nextLike ? '已点赞该弹幕' : '已取消弹幕点赞');
      } else {
        this.dmLikeStats.set(dmId, prev);
        this.dmLikeRev += 1;
        Toast.err(res.message);
      }
    });
  }

  private showPickedDanmaku(dm: DanmakuItem): void {
    this.pickedDanmaku = dm;
    this.schedulePickedDmAutoHide(5500);
    if (this.canLikeDanmaku(dm)) {
      this.fetchDanmakuLikeStatsBatch([dm], false);
    }
  }

  private visibleDanmakuListItems(): DanmakuItem[] {
    if (this.danmakus.length === 0) {
      return [];
    }
    const q: string = this.dmListQuery.trim().toLowerCase();
    if (q !== '') {
      const matched: DanmakuItem[] = [];
      for (let i = 0; i < this.danmakus.length && matched.length < 200; i++) {
        const it: DanmakuItem = this.danmakus[i];
        if (it.content.toLowerCase().indexOf(q) >= 0) {
          matched.push(it);
        }
      }
      return matched;
    }
    if (this.dmListFilter === 'all') {
      return this.danmakus.length > 300 ? this.danmakus.slice(0, 300) : this.danmakus;
    }
    // 'near'：优先展示打开列表或点按「当前附近」时锚定播放进度前后的弹幕，避免播放推进导致列表持续跳动误触
    const cur: number = this.dmListAnchorMs;
    const minMs: number = Math.max(0, cur - 30000);
    const maxMs: number = cur + 45000;
    const near: DanmakuItem[] = [];
    for (let i = 0; i < this.danmakus.length && near.length < 160; i++) {
      const it: DanmakuItem = this.danmakus[i];
      if (it.progressMs >= minMs && it.progressMs <= maxMs) {
        near.push(it);
      }
    }
    if (near.length >= 12) {
      return near;
    }
    // 窗口内弹幕偏少时，取距离当前进度最近的 60 条
    let pivot: number = 0;
    while (pivot < this.danmakus.length && this.danmakus[pivot].progressMs < cur) {
      pivot++;
    }
    const start: number = Math.max(0, pivot - 20);
    const end: number = Math.min(this.danmakus.length, start + 60);
    return this.danmakus.slice(start, end);
  }

  private openDanmakuListSheet(): void {
    if (this.param.isLive === true) {
      Toast.info('直播间请在下方实时聊天流互动');
      return;
    }
    Haptics.tap();
    this.dmListAnchorMs = this.currentMs;
    this.dmListSheetOpen = true;
    const curSeg: number = Math.max(1, Math.floor(this.currentMs / 360000) + 1);
    if (this.currentCid > 0 && (this.danmakus.length === 0 || !this.loadedDmSegments.has(curSeg))) {
      this.dmListLoading = true;
      void this.loadDanmakuSegment(this.currentCid, curSeg).then(() => {
        this.dmListLoading = false;
        this.fetchDanmakuLikeStatsBatch(this.visibleDanmakuListItems().slice(0, 36));
      }, () => {
        this.dmListLoading = false;
      });
    } else {
      this.fetchDanmakuLikeStatsBatch(this.visibleDanmakuListItems().slice(0, 36));
    }
  }

  private dmDotColor(hex: string): string {
    const clean: string = hex.trim().toUpperCase();
    if (clean === '' || clean === '#FFFFFF' || clean === '#FFFFFFFF') {
      return Tokens.accent;
    }
    return clean;
  }

  private async selectSubtitleTrack(idx: number): Promise<void> {
    if (idx < 0 || idx >= this.subtitleTracks.length) {
      this.subtitleOn = false;
      this.activeSubIdx = -1;
      this.secondarySubIdx = -1;
      this.subtitleCues = [];
      this.secondarySubtitleCues = [];
      this.activeSubtitleText = '';
      this.activeSecondarySubText = '';
      const cfg: AppSettings = PrefsStore.settings();
      cfg.subtitleOn = false;
      PrefsStore.saveSettings(cfg);
      Toast.info('已关闭字幕');
      return;
    }
    this.subtitleOn = true;
    this.activeSubIdx = idx;
    const cfg: AppSettings = PrefsStore.settings();
    cfg.subtitleOn = true;
    PrefsStore.saveSettings(cfg);
    const track: SubtitleTrackMeta = this.subtitleTracks[idx];
    const cues: SubtitleCue[] = await BiliVideoApi.fetchSubtitleCuesByUrl(track.url);
    this.subtitleCues = cues;
    this.syncSubtitleAtMs(this.currentMs);
    Toast.ok('主字幕：' + track.lanDoc);
  }

  private async selectSecondarySubtitleTrack(idx: number): Promise<void> {
    if (idx < 0 || idx >= this.subtitleTracks.length || idx === this.activeSubIdx) {
      this.secondarySubIdx = -1;
      this.secondarySubtitleCues = [];
      this.activeSecondarySubText = '';
      Toast.info('已关闭副字幕');
      return;
    }
    this.subtitleOn = true;
    this.secondarySubIdx = idx;
    const track: SubtitleTrackMeta = this.subtitleTracks[idx];
    const cues: SubtitleCue[] = await BiliVideoApi.fetchSubtitleCuesByUrl(track.url);
    this.secondarySubtitleCues = cues;
    this.syncSubtitleAtMs(this.currentMs);
    Toast.ok('双语副字幕：' + track.lanDoc);
  }

  private findCueTextAtSec(cues: SubtitleCue[], sec: number): string {
    if (cues.length === 0) {
      return '';
    }
    let lo: number = 0;
    let hi: number = cues.length - 1;
    while (lo <= hi) {
      const mid: number = (lo + hi) >>> 1;
      const cue: SubtitleCue = cues[mid];
      if (sec < cue.fromSec) {
        hi = mid - 1;
      } else if (sec > cue.toSec) {
        lo = mid + 1;
      } else {
        return cue.content;
      }
    }
    return '';
  }

  private syncSubtitleAtMs(ms: number): void {
    if (!this.subtitleOn) {
      if (this.activeSubtitleText !== '') {
        this.activeSubtitleText = '';
      }
      if (this.activeSecondarySubText !== '') {
        this.activeSecondarySubText = '';
      }
      return;
    }
    const sec: number = ms / 1000;
    const primary: string = this.findCueTextAtSec(this.subtitleCues, sec);
    if (primary !== this.activeSubtitleText) {
      this.activeSubtitleText = primary;
    }
    const secondary: string = this.findCueTextAtSec(this.secondarySubtitleCues, sec);
    if (secondary !== this.activeSecondarySubText) {
      this.activeSecondarySubText = secondary;
    }
  }

  private formatSubStamp(sec: number, comma: boolean): string {
    const totalMs: number = Math.max(0, Math.round(sec * 1000));
    const h: number = Math.floor(totalMs / 3600000);
    const m: number = Math.floor((totalMs % 3600000) / 60000);
    const s: number = Math.floor((totalMs % 60000) / 1000);
    const ms: number = totalMs % 1000;
    const p2 = (n: number): string => n < 10 ? ('0' + n) : String(n);
    const p3 = (n: number): string => n < 10 ? ('00' + n) : (n < 100 ? ('0' + n) : String(n));
    return p2(h) + ':' + p2(m) + ':' + p2(s) + (comma ? ',' : '.') + p3(ms);
  }

  private exportSubtitles(fmt: 'srt' | 'vtt'): void {
    if (this.subtitleCues.length === 0) {
      Toast.info('当前视频暂无已加载的字幕可导出');
      return;
    }
    const lines: string[] = [];
    if (fmt === 'vtt') {
      lines.push('WEBVTT');
      lines.push('');
    }
    for (let i = 0; i < this.subtitleCues.length; i++) {
      const c: SubtitleCue = this.subtitleCues[i];
      if (fmt === 'srt') {
        lines.push(String(i + 1));
      }
      lines.push(this.formatSubStamp(c.fromSec, fmt === 'srt') + ' --> ' + this.formatSubStamp(c.toSec, fmt === 'srt'));
      lines.push(c.content);
      lines.push('');
    }
    const text: string = lines.join('\n');
    const ctx = AppCtx.abilityOrNull();
    if (ctx !== null) {
      try {
        const dir: string = ctx.filesDir + '/subtitles';
        try {
          fileIo.mkdirSync(dir);
        } catch (_e) {
        }
        const path: string = dir + '/' + this.currentBvid + '_' + this.currentCid + '.' + fmt;
        const fd = fileIo.openSync(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
        fileIo.writeSync(fd.fd, text);
        fileIo.closeSync(fd.fd);
      } catch (_e) {
      }
    }
    Format.copyText(text);
    Haptics.success();
    Toast.ok('已保存并复制 ' + fmt.toUpperCase() + ' 字幕（共 ' + this.subtitleCues.length + ' 条）');
  }

  private pickNextIndex(cur: number, len: number, mode: string): number {
    if (len <= 1) {
      return -1;
    }
    if (mode === 'random') {
      let r: number = Math.floor(Math.random() * len);
      if (r === cur) {
        r = (cur + 1) % len;
      }
      return r;
    }
    const step: number = mode === 'reverse' ? -1 : 1;
    const next: number = cur + step;
    return next >= 0 && next < len ? next : -1;
  }

  private tryAdvanceNextEpisode(mode: string): boolean {
    // 1. 优先连播外部播放队列（稍后再看 / 收藏夹 / 离线文件夹连播）
    if (this.playlistItems.length > 1 && this.playlistIdx >= 0) {
      const nextIdx: number = this.pickNextIndex(this.playlistIdx, this.playlistItems.length, mode);
      if (nextIdx >= 0) {
        const prevIdx: number = this.playlistIdx;
        this.playlistIdx = nextIdx;
        Toast.info((mode === 'random' ? '随机连播' : '正在连播') + '列表第 ' + (nextIdx + 1) + ' 项');
        this.switchToVideo(this.playlistItems[nextIdx], true, true, false, prevIdx);
        return true;
      }
    }
    // 2. 分 P 选集连播
    if (this.detail !== null && this.detail.pages.length > 1) {
      let curP: number = -1;
      for (let i = 0; i < this.detail.pages.length; i++) {
        if (this.detail.pages[i].cid === this.currentCid) {
          curP = i;
          break;
        }
      }
      const nextP: number = curP >= 0 ? this.pickNextIndex(curP, this.detail.pages.length, mode) : -1;
      if (nextP >= 0) {
        const targetPart: VideoPagePart = this.detail.pages[nextP];
        if (this.detail.isBangumi === true && this.detail.seasonEpisodes !== undefined && nextP < this.detail.seasonEpisodes.length) {
          this.switchSeasonEpisode(this.detail.seasonEpisodes[nextP]);
          return true;
        }
        Toast.info((mode === 'random' ? '随机连播' : '自动连播') + ' P' + targetPart.page);
        this.switchPart(targetPart);
        return true;
      }
    }
    // 3. 视频合集（ugc_season）连播
    if (this.detail !== null && this.detail.seasonEpisodes !== undefined && this.detail.seasonEpisodes.length > 1) {
      let curE: number = -1;
      for (let i = 0; i < this.detail.seasonEpisodes.length; i++) {
        if (this.detail.seasonEpisodes[i].bvid === this.currentBvid && this.detail.seasonEpisodes[i].cid === this.currentCid) {
          curE = i;
          break;
        }
      }
      const nextE: number = curE >= 0 ? this.pickNextIndex(curE, this.detail.seasonEpisodes.length, mode) : -1;
      if (nextE >= 0) {
        this.switchSeasonEpisode(this.detail.seasonEpisodes[nextE]);
        return true;
      }
    }
    return false;
  }

  private hasMultiParts(): boolean {
    return this.param.isLive !== true &&
      this.detail !== null &&
      this.detail.isBangumi !== true &&
      this.detail.pages.length > 1;
  }

  private currentPartIndex(): number {
    if (!this.hasMultiParts() || this.detail === null) {
      return -1;
    }
    for (let i = 0; i < this.detail.pages.length; i++) {
      if (this.detail.pages[i].cid === this.currentCid) {
        return i;
      }
    }
    return 0;
  }

  private hasSeasonEpisodes(): boolean {
    return this.param.isLive !== true &&
      this.detail !== null &&
      this.detail.seasonEpisodes !== undefined &&
      this.detail.seasonEpisodes.length > 1;
  }

  private hasChapters(): boolean {
    return this.param.isLive !== true && this.viewPoints.length > 0;
  }

  private canSwitchEpisodeList(): boolean {
    return this.hasMultiParts() || this.hasSeasonEpisodes();
  }

  private pickerSheetTabCount(): number {
    let n: number = 0;
    if (this.hasMultiParts()) {
      n += 1;
    }
    if (this.hasSeasonEpisodes()) {
      n += 1;
    }
    if (this.hasChapters()) {
      n += 1;
    }
    return n;
  }

  private resolveActiveEpisodeSheetKind(): string {
    if (this.episodeSheetKind === 'chapters' && this.hasChapters()) {
      return 'chapters';
    }
    if (this.episodeSheetKind === 'parts' && this.hasMultiParts()) {
      return 'parts';
    }
    if (this.episodeSheetKind === 'season' && this.hasSeasonEpisodes()) {
      return 'season';
    }
    if (this.hasMultiParts()) {
      return 'parts';
    }
    if (this.hasSeasonEpisodes()) {
      return 'season';
    }
    return 'chapters';
  }

  private openEpisodePicker(preferKind: string = 'auto'): void {
    if (!this.canSwitchEpisodeList() && !this.hasChapters()) {
      return;
    }
    Haptics.tap();
    this.episodeSheetKind = preferKind;
    this.episodeSheetOpen = true;
    this.scheduleAutoHideControls();
  }

  private hasPrevPartOrEp(): boolean {
    if (this.hasMultiParts()) {
      return this.currentPartIndex() > 0;
    }
    if (this.hasSeasonEpisodes()) {
      return this.currentSeasonEpisodeIndex() > 0;
    }
    return false;
  }

  private hasNextPartOrEp(): boolean {
    if (this.hasMultiParts() && this.detail !== null) {
      const idx: number = this.currentPartIndex();
      return idx >= 0 && idx < this.detail.pages.length - 1;
    }
    if (this.hasSeasonEpisodes() && this.detail !== null && this.detail.seasonEpisodes !== undefined) {
      const idx: number = this.currentSeasonEpisodeIndex();
      return idx >= 0 && idx < this.detail.seasonEpisodes.length - 1;
    }
    return false;
  }

  private episodePickerBadgeText(): string {
    if (this.hasMultiParts() && this.detail !== null) {
      const idx: number = this.currentPartIndex();
      return '选集 P' + String(idx >= 0 ? idx + 1 : 1) + '/' + String(this.detail.pages.length);
    }
    if (this.hasSeasonEpisodes() && this.detail !== null && this.detail.seasonEpisodes !== undefined) {
      const idx: number = this.currentSeasonEpisodeIndex();
      return '选集 ' + String(idx >= 0 ? idx + 1 : 1) + '/' + String(this.detail.seasonEpisodes.length);
    }
    return '选集';
  }

  private switchPrevPartOrEp(): void {
    if (this.hasMultiParts() && this.detail !== null) {
      const idx: number = this.currentPartIndex();
      if (idx > 0) {
        const pt: VideoPagePart = this.detail.pages[idx - 1];
        Toast.info('上一P：P' + pt.page + (pt.part !== '' ? (' ' + pt.part) : ''));
        this.switchPart(pt);
        this.scheduleAutoHideControls();
      } else {
        Toast.info('已经是第 1 P 了');
      }
      return;
    }
    if (this.hasSeasonEpisodes() && this.detail !== null && this.detail.seasonEpisodes !== undefined) {
      const idx: number = this.currentSeasonEpisodeIndex();
      if (idx > 0) {
        const ep: VideoSeasonEpisode = this.detail.seasonEpisodes[idx - 1];
        Toast.info('上一集：' + ep.title);
        this.switchSeasonEpisode(ep);
        this.scheduleAutoHideControls();
      } else {
        Toast.info('已经是第 1 集了');
      }
    }
  }

  private switchNextPartOrEp(): void {
    if (this.hasMultiParts() && this.detail !== null) {
      const idx: number = this.currentPartIndex();
      if (idx >= 0 && idx < this.detail.pages.length - 1) {
        const pt: VideoPagePart = this.detail.pages[idx + 1];
        Toast.info('下一P：P' + pt.page + (pt.part !== '' ? (' ' + pt.part) : ''));
        this.switchPart(pt);
        this.scheduleAutoHideControls();
      } else {
        Toast.info('已经是最后一 P 了');
      }
      return;
    }
    if (this.hasSeasonEpisodes() && this.detail !== null && this.detail.seasonEpisodes !== undefined) {
      const idx: number = this.currentSeasonEpisodeIndex();
      if (idx >= 0 && idx < this.detail.seasonEpisodes.length - 1) {
        const ep: VideoSeasonEpisode = this.detail.seasonEpisodes[idx + 1];
        Toast.info('下一集：' + ep.title);
        this.switchSeasonEpisode(ep);
        this.scheduleAutoHideControls();
      } else {
        Toast.info('已经是最后一集了');
      }
    }
  }

  private resolveAvSessionTitle(): string {
    const detailMatches: boolean = this.detail !== null &&
      (this.detail.isBangumi === true || this.detail.bvid === '' || this.detail.bvid === this.currentBvid);
    const base: string = detailMatches && this.detail !== null && this.detail.title !== ''
      ? this.detail.title
      : this.param.title;
    if (detailMatches && this.hasMultiParts() && this.detail !== null) {
      const idx: number = this.currentPartIndex();
      if (idx >= 0 && idx < this.detail.pages.length) {
        const pt: VideoPagePart = this.detail.pages[idx];
        const pLabel: string = 'P' + String(pt.page > 0 ? pt.page : (idx + 1));
        return pt.part !== '' ? (pLabel + ' ' + pt.part + ' · ' + base) : (pLabel + ' · ' + base);
      }
    }
    return base;
  }

  private buildCurrentHistoryCard(): VideoCardItem | null {
    if (this.param.isLive === true || this.currentBvid === '') {
      return null;
    }
    const d: VideoDetailModel | null = this.detail;
    const matched: boolean = d !== null && d.bvid === this.currentBvid;
    return {
      id: 'hist_' + this.currentBvid + '_' + String(this.currentCid),
      bvid: this.currentBvid,
      aid: matched && d !== null && d.aid > 0 ? d.aid : this.currentAid,
      cid: this.currentCid,
      title: matched && d !== null && d.title !== '' ? d.title : this.param.title,
      cover: matched && d !== null && d.cover !== '' ? d.cover : this.param.cover,
      ownerName: matched && d !== null ? d.ownerName : this.param.ownerName,
      ownerMid: matched && d !== null ? d.ownerMid : this.param.ownerMid,
      ownerFace: matched && d !== null ? d.ownerFace : this.param.ownerFace,
      viewCount: matched && d !== null ? d.viewCount : (this.param.viewCount ?? 0),
      danmakuCount: matched && d !== null ? d.danmakuCount : 0,
      likeCount: matched && d !== null ? d.likeCount : 0,
      duration: matched && d !== null && d.duration > 0
        ? d.duration
        : (this.durationMs > 0 ? Math.floor(this.durationMs / 1000) : this.param.duration),
      pubdate: matched && d !== null ? d.pubdate : 0,
      tname: matched && d !== null ? d.tname : '',
      badgeText: '',
      isLive: false,
      roomId: 0,
      progressSec: Math.floor(this.currentMs / 1000),
      width: this.videoW > 0 ? this.videoW : undefined,
      height: this.videoH > 0 ? this.videoH : undefined
    };
  }

  private handleExternalSeekCommand(targetMs: number): void {
    if (this.pageDisposed || this.param.isLive === true) {
      return;
    }
    if (this.castState.protocol !== 'none') {
      void CastManager.shared().seekToSec(Math.max(0, Math.floor(targetMs / 1000)));
      return;
    }
    const maxMs: number = this.durationMs > 0 ? this.durationMs : Math.max(0, targetMs);
    const clamped: number = Math.max(0, Math.min(maxMs, Math.floor(targetMs)));
    this.currentMs = clamped;
    this.danmakuSeekRev += 1;
  }

  private handleExternalRelativeSeek(signedDeltaMs: number): void {
    if (this.pageDisposed || this.param.isLive === true || !Number.isFinite(signedDeltaMs) || signedDeltaMs === 0) {
      return;
    }
    if (this.castState.protocol !== 'none') {
      const deltaSec: number = Math.round(signedDeltaMs / 1000);
      const maxSec: number = this.castState.durationSec > 0 ? this.castState.durationSec : Math.max(0, this.castState.positionSec + Math.max(0, deltaSec));
      const targetSec: number = Math.max(0, Math.min(maxSec, this.castState.positionSec + deltaSec));
      void CastManager.shared().seekToSec(targetSec);
      return;
    }
    const ctrlPos: number = this.avCtrl !== null ? this.avCtrl.getCurrentPosMs() : 0;
    const baseMs: number = ctrlPos > 0 ? ctrlPos : this.currentMs;
    const rawTarget: number = baseMs + signedDeltaMs;
    const maxMs: number = this.durationMs > 0 ? this.durationMs : Math.max(0, rawTarget);
    const targetMs: number = Math.max(0, Math.min(maxMs, rawTarget));
    this.seekAndSync(targetMs);
    if (this.avCtrl !== null) {
      this.avCtrl.syncExternalSeekPosition(targetMs);
    }
  }

  private handleExternalPlayPrevious(): void {
    if (this.pageDisposed || this.param.isLive === true) {
      return;
    }
    // 1. 外部播放队列（稍后再看 / 收藏夹 / 离线文件夹连播）
    if (this.playlistItems.length > 1 && this.playlistIdx >= 0) {
      const prevIdx: number = this.playlistIdx > 0
        ? (this.playlistIdx - 1)
        : (this.playLoopMode === 'list' ? (this.playlistItems.length - 1) : -1);
      if (prevIdx >= 0) {
        this.playlistIdx = prevIdx;
        Toast.info('上一项：' + this.playlistItems[prevIdx].title);
        this.switchToVideo(this.playlistItems[prevIdx], true, false, true);
        return;
      }
    }
    // 2. 分 P 选集
    if (this.hasMultiParts() && this.detail !== null) {
      const idx: number = this.currentPartIndex();
      const prevIdx: number = idx > 0
        ? (idx - 1)
        : (this.playLoopMode === 'list' ? (this.detail.pages.length - 1) : -1);
      if (prevIdx >= 0) {
        const pt: VideoPagePart = this.detail.pages[prevIdx];
        Toast.info('上一P：P' + pt.page + (pt.part !== '' ? (' ' + pt.part) : ''));
        this.switchPart(pt, true);
        return;
      }
    }
    // 3. 视频合集 / 番剧正片
    if (this.hasSeasonEpisodes() && this.detail !== null && this.detail.seasonEpisodes !== undefined) {
      const idx: number = this.currentSeasonEpisodeIndex();
      const prevIdx: number = idx > 0
        ? (idx - 1)
        : (this.playLoopMode === 'list' ? (this.detail.seasonEpisodes.length - 1) : -1);
      if (prevIdx >= 0) {
        const ep: VideoSeasonEpisode = this.detail.seasonEpisodes[prevIdx];
        Toast.info('上一集：' + ep.title);
        this.switchSeasonEpisode(ep, true);
        return;
      }
    }
    // 4. 页内已播放历史回退
    if (this.playedVideoHistory.length > 0) {
      const prevVideo: VideoCardItem | undefined = this.playedVideoHistory.pop();
      if (prevVideo !== undefined) {
        Toast.info('返回上一视频：' + prevVideo.title);
        this.switchToVideo(prevVideo, true, false, true);
        return;
      }
    }
    // 5. 处于第 1 集 / 首个视频时，从头重播当前视频
    this.seekAndSync(0);
    if (this.avCtrl !== null) {
      this.avCtrl.syncExternalSeekPosition(0);
      if (!this.isPlaying && this.isPlaybackPermitted()) {
        this.avCtrl.play();
      }
    }
    Toast.info('已回到本集开头');
  }

  private handleExternalPlayNext(): void {
    if (this.pageDisposed || this.param.isLive === true) {
      return;
    }
    // 1. 外部播放队列
    if (this.playlistItems.length > 1 && this.playlistIdx >= 0) {
      const nextIdx: number = (this.playlistIdx + 1) < this.playlistItems.length
        ? (this.playlistIdx + 1)
        : (this.playLoopMode === 'list' ? 0 : -1);
      if (nextIdx >= 0) {
        this.playlistIdx = nextIdx;
        Toast.info('下一项：' + this.playlistItems[nextIdx].title);
        this.switchToVideo(this.playlistItems[nextIdx], true, false, true);
        return;
      }
    }
    // 2. 分 P 选集
    if (this.hasMultiParts() && this.detail !== null) {
      const idx: number = this.currentPartIndex();
      const nextIdx: number = (idx >= 0 && idx + 1 < this.detail.pages.length)
        ? (idx + 1)
        : (this.playLoopMode === 'list' ? 0 : -1);
      if (nextIdx >= 0) {
        const pt: VideoPagePart = this.detail.pages[nextIdx];
        Toast.info('下一P：P' + pt.page + (pt.part !== '' ? (' ' + pt.part) : ''));
        this.switchPart(pt, true);
        return;
      }
    }
    // 3. 视频合集 / 番剧正片
    if (this.hasSeasonEpisodes() && this.detail !== null && this.detail.seasonEpisodes !== undefined) {
      const idx: number = this.currentSeasonEpisodeIndex();
      const nextIdx: number = (idx >= 0 && idx + 1 < this.detail.seasonEpisodes.length)
        ? (idx + 1)
        : (this.playLoopMode === 'list' ? 0 : -1);
      if (nextIdx >= 0) {
        const ep: VideoSeasonEpisode = this.detail.seasonEpisodes[nextIdx];
        Toast.info('下一集：' + ep.title);
        this.switchSeasonEpisode(ep, true);
        return;
      }
    }
    // 4. 普通单集视频自动切入下一条相关推荐
    for (let i = 0; i < this.related.length; i++) {
      const cand: VideoCardItem = this.related[i];
      const candBv: string = cand.bvid !== '' ? cand.bvid : (cand.aid > 0 ? avToBv(cand.aid) : '');
      if (candBv !== '' && candBv !== this.currentBvid) {
        Toast.info('下一个视频：' + cand.title);
        this.switchToVideo(cand, true, true, true);
        return;
      }
    }
    Toast.info('已经是最后一集了');
  }

  private switchSeasonEpisode(ep: VideoSeasonEpisode, forceAutoPlay: boolean = false): void {
    this.persistCurrentProgressNow();
    Haptics.tick();
    this.switchedInPlace = true;
    HeroTransition.clearPendingPlayerSource();
    this.currentEpId = ep.epId !== undefined ? ep.epId : 0;
    this.hasPlayerDuration = false;
    this.currentMs = 0;
    this.lastHeartbeatSec = 0;
    this.danmakuSeekRev += 1;
    this.durationMs = ep.duration > 0 ? ep.duration * 1000 : 0;
    if (this.avCtrl !== null) {
      const authorSnap: string = this.detail !== null ? this.detail.ownerName : this.param.ownerName;
      const coverSnap: string = ep.cover !== '' ? ep.cover : (this.detail !== null ? this.detail.cover : this.param.cover);
      this.avCtrl.setMetadata(ep.title, authorSnap, coverSnap, this.durationMs);
    }
    if (this.detail !== null && this.detail.isBangumi === true) {
      void this.loadBangumiSession(this.detail.seasonId ?? 0, this.currentEpId, ep.aid, forceAutoPlay);
      return;
    }
    this.liked = false;
    this.coined = false;
    this.faved = false;
    void this.loadVideoSession(ep.bvid, ep.cid, ep.aid, true, forceAutoPlay);
  }

  private isLongCommentText(text: string): boolean {
    if (text.length > 160) {
      return true;
    }
    let nl: number = 0;
    for (let i = 0; i < text.length; i++) {
      if (text.charCodeAt(i) === 10) {
        nl += 1;
        if (nl >= 5) {
          return true;
        }
      }
    }
    return false;
  }

  private isCommentExpanded(rpid: string): boolean {
    return this.expandedCommentIds.indexOf(rpid) >= 0;
  }

  private toggleCommentExpanded(rpid: string): void {
    Haptics.tick();
    const idx: number = this.expandedCommentIds.indexOf(rpid);
    if (idx >= 0) {
      const next: string[] = this.expandedCommentIds.slice();
      next.splice(idx, 1);
      this.expandedCommentIds = next;
    } else {
      this.expandedCommentIds = this.expandedCommentIds.concat([rpid]);
    }
  }

  private resolveCommentOid(bvid: string = this.currentBvid, knownAid: number = 0): string {
    if (knownAid > 0) {
      return String(Math.floor(knownAid));
    }
    if (this.detail !== null && this.detail.aid > 0) {
      if (bvid !== '' && this.detail.bvid === bvid) {
        return String(this.detail.aid);
      }
      if (bvid === '' && this.currentAid > 0 && this.detail.aid === this.currentAid) {
        return String(this.detail.aid);
      }
    }
    if (this.currentAid > 0 && (bvid === '' || bvid === this.currentBvid)) {
      return String(this.currentAid);
    }
    if (this.param.aid > 0 && bvid !== '' && bvid === this.param.bvid) {
      return String(this.param.aid);
    }
    if (bvid !== '') {
      const av: number = bvToAv(bvid);
      if (av > 0) {
        return String(av);
      }
      return bvid;
    }
    return '';
  }

  private resetCommentStateForSwitch(startLoading: boolean): void {
    this.commentReqSeq += 1;
    AiCommentGuard.invalidateScope(this.aiMainScopeKey);
    AiCommentGuard.invalidateScope(this.aiSubScopeKey);
    this.loadedCommentOid = '';
    this.loadingCommentOid = '';
    this.comments = [];
    this.commentPage = 1;
    this.commentHasMore = true;
    this.commentLoadingMore = false;
    this.commentLoadError = '';
    this.commentClosed = false;
    this.commentFilteredOutCount = 0;
    this.commentsLoading = startLoading;
    this.expandedCommentIds = [];
    this.unfoldedAiCommentIds = [];
    this.subSheetOpen = false;
    this.subRoot = null;
    this.subReplies = [];
    this.subReplyTarget = null;
    this.subReplyDraft = '';
    this.subReplyPics = [];
    this.subReplyUploading = false;
    this.subEmoteOpen = false;
    this.subLoading = false;
    this.subLoadingMore = false;
    this.subHasMore = true;
    this.subPage = 1;
    this.commentComposeOpen = false;
    this.commentDraft = '';
    this.commentPics = [];
    this.commentUploading = false;
    this.commentEmoteOpen = false;
  }

  private isSameCurrentVideo(aid: number, bvid: string): boolean {
    if (this.currentAid > 0 && aid > 0 && aid === this.currentAid) {
      return true;
    }
    if (this.currentBvid !== '' && bvid !== '' && bvid.toLowerCase() === this.currentBvid.toLowerCase()) {
      return true;
    }
    return false;
  }

  private resolveCurrentOwnerMid(): number {
    if (this.detail !== null && this.detail.ownerMid > 0 && this.isSameCurrentVideo(this.detail.aid, this.detail.bvid)) {
      return this.detail.ownerMid;
    }
    if (this.param.ownerMid > 0 && this.isSameCurrentVideo(this.param.aid, this.param.bvid)) {
      return this.param.ownerMid;
    }
    return 0;
  }

  private resolveCurrentStaffMids(): number[] {
    if (this.detail !== null &&
      this.detail.staffMids !== undefined &&
      this.detail.staffMids.length > 0 &&
      this.isSameCurrentVideo(this.detail.aid, this.detail.bvid)) {
      return this.detail.staffMids;
    }
    return [];
  }

  private isUpComment(c: CommentItem): boolean {
    if (c.isUpOwner) {
      return true;
    }
    if (c.mid <= 0) {
      return false;
    }
    const ownerMid: number = this.resolveCurrentOwnerMid();
    if (ownerMid > 0 && c.mid === ownerMid) {
      return true;
    }
    const staffs: number[] = this.resolveCurrentStaffMids();
    return staffs.length > 0 && staffs.indexOf(c.mid) >= 0;
  }

  private patchCommentUpFlag(c: CommentItem): CommentItem {
    const nextIsUp: boolean = this.isUpComment(c);
    let subsChanged: boolean = false;
    let nextSubs: CommentItem[] = c.subReplies;
    if (c.subReplies.length > 0) {
      const mapped: CommentItem[] = [];
      for (let i = 0; i < c.subReplies.length; i++) {
        const sr: CommentItem = c.subReplies[i];
        const patchedSr: CommentItem = this.patchCommentUpFlag(sr);
        if (patchedSr !== sr) {
          subsChanged = true;
        }
        mapped.push(patchedSr);
      }
      if (subsChanged) {
        nextSubs = mapped;
      }
    }
    if (nextIsUp === c.isUpOwner && !subsChanged) {
      return c;
    }
    return {
      rpid: c.rpid, oid: c.oid, type: c.type, mid: c.mid, uname: c.uname,
      avatar: c.avatar, level: c.level, content: c.content,
      likeCount: c.likeCount, replyCount: c.replyCount,
      isLiked: c.isLiked, isDisliked: c.isDisliked, ctime: c.ctime,
      location: c.location, isTop: c.isTop, isUpOwner: nextIsUp,
      subReplies: nextSubs, isGoods: c.isGoods, images: c.images,
      upLiked: c.upLiked, upReplied: c.upReplied,
      sign: c.sign, vipStatus: c.vipStatus, officialVerify: c.officialVerify,
      aiBotScore: nextIsUp ? undefined : c.aiBotScore,
      aiBotReason: nextIsUp ? undefined : c.aiBotReason,
      aiBotRuleHit: nextIsUp ? undefined : c.aiBotRuleHit
    };
  }

  private reconcileCommentsUpOwner(): void {
    if (this.comments.length > 0) {
      let changed: boolean = false;
      const next: CommentItem[] = [];
      for (let i = 0; i < this.comments.length; i++) {
        const cur: CommentItem = this.comments[i];
        const patched: CommentItem = this.patchCommentUpFlag(cur);
        if (patched !== cur) {
          changed = true;
        }
        next.push(patched);
      }
      if (changed) {
        this.comments = next;
      }
    }
    if (this.subRoot !== null) {
      const patchedRoot: CommentItem = this.patchCommentUpFlag(this.subRoot);
      if (patchedRoot !== this.subRoot) {
        this.subRoot = patchedRoot;
      }
    }
    if (this.subReplies.length > 0) {
      let subChanged: boolean = false;
      const nextSub: CommentItem[] = [];
      for (let i = 0; i < this.subReplies.length; i++) {
        const cur: CommentItem = this.subReplies[i];
        const patched: CommentItem = this.patchCommentUpFlag(cur);
        if (patched !== cur) {
          subChanged = true;
        }
        nextSub.push(patched);
      }
      if (subChanged) {
        this.subReplies = nextSub;
      }
    }
  }

  private async loadVideoComments(cmtOid: string, mode: number, sessionSeq: number): Promise<void> {
    const cleanOid: string = cmtOid.trim();
    const reqSeq: number = ++this.commentReqSeq;
    this.commentPage = 1;
    this.commentHasMore = true;
    this.commentLoadingMore = false;
    this.commentLoadError = '';
    this.commentClosed = false;
    this.commentFilteredOutCount = 0;
    this.expandedCommentIds = [];
    this.unfoldedAiCommentIds = [];
    AiCommentGuard.invalidateScope(this.aiMainScopeKey);
    if (cleanOid === '' || cleanOid === '0') {
      this.comments = [];
      this.commentHasMore = false;
      this.loadingCommentOid = '';
      this.commentsLoading = false;
      return;
    }
    this.loadingCommentOid = cleanOid;
    this.commentsLoading = true;
    const seekRpid: string = this.pendingCommentJump !== null
      ? (this.pendingCommentJump.targetRpid !== '' ? this.pendingCommentJump.targetRpid : this.pendingCommentJump.rootId)
      : '';
    try {
      const list: CommentItem[] = await BiliVideoApi.fetchComments(
        cleanOid, 1, 1, mode, this.resolveCurrentOwnerMid(), this.resolveCurrentStaffMids(), seekRpid
      );
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || reqSeq !== this.commentReqSeq || mode !== this.commentSortMode) {
        return;
      }
      const meta: CommentFetchMeta = BiliVideoApi.getLastCommentFetchMeta(cleanOid, 1);
      this.comments = list;
      this.commentClosed = meta.closed;
      this.commentLoadError = meta.ok ? '' : (meta.errorMsg !== '' ? meta.errorMsg : '评论加载失败');
      this.commentFilteredOutCount = (meta.ok && !meta.closed && list.length === 0 && meta.rawCount > 0)
        ? meta.filteredOutCount
        : 0;
      this.commentHasMore = meta.ok && !meta.closed && meta.hasMore;
      this.loadedCommentOid = cleanOid;
      this.loadingCommentOid = '';
      this.commentsLoading = false;
      this.scheduleMainAvatarScan(list, true);
      if (this.pendingCommentJump !== null) {
        void this.consumePendingCommentJump(cleanOid, sessionSeq);
      }
    } catch (_e) {
      if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && reqSeq === this.commentReqSeq) {
        this.commentLoadError = '评论加载异常';
        this.loadingCommentOid = '';
        this.commentsLoading = false;
      }
    }
  }

  private async consumePendingCommentJump(resolvedOid: string, sessionSeq: number): Promise<void> {
    const jump: CommentJumpTarget | null = this.pendingCommentJump;
    if (jump === null) {
      return;
    }
    this.pendingCommentJump = null;
    const oid: string = jump.oid !== '' ? jump.oid : resolvedOid;
    const ctype: number = jump.type > 0 ? jump.type : 1;
    const rootId: string = jump.rootId !== '' ? jump.rootId : jump.targetRpid;
    const targetId: string = jump.targetRpid !== '' ? jump.targetRpid : rootId;
    if (oid === '' || rootId === '') {
      return;
    }
    const thread: CommentThreadResult = await BiliVideoApi.fetchCommentThread(
      oid, ctype, rootId, targetId, this.resolveCurrentOwnerMid(), this.resolveCurrentStaffMids()
    );
    if (this.pageDisposed || !this.pageActive || sessionSeq !== this.videoSessionSeq) {
      return;
    }
    if (!thread.ok || thread.root === null) {
      Toast.info(thread.errorMsg !== '' ? thread.errorMsg : '未找到对应评论，可能已被删除');
      return;
    }
    const rootItem: CommentItem = thread.root;
    this.highlightMainRpid = rootItem.rpid;
    this.highlightSubRpid = targetId;
    // 确保主评论列表顶部也能看到该楼层
    let existsInMain: boolean = false;
    for (let i = 0; i < this.comments.length; i++) {
      if (this.comments[i].rpid === rootItem.rpid) {
        existsInMain = true;
        break;
      }
    }
    if (!existsInMain) {
      this.comments = [rootItem].concat(this.comments);
    }
    this.subForceShowRoot = true;
    this.subRoot = rootItem;
    this.subReplies = thread.replies;
    this.subPage = 1;
    this.subHasMore = thread.hasMore;
    this.subLoadingMore = false;
    this.subLoading = false;
    this.subReplyDraft = '';
    this.subReplyPics = [];
    this.subReplyUploading = false;
    this.subEmoteOpen = false;
    let matchedIdx: number = -1;
    let matchedSub: CommentItem | null = null;
    if (targetId !== '' && targetId !== rootItem.rpid) {
      for (let i = 0; i < thread.replies.length; i++) {
        if (thread.replies[i].rpid === targetId) {
          matchedIdx = i;
          matchedSub = thread.replies[i];
          break;
        }
      }
    }
    this.subReplyTarget = (matchedSub !== null && jump.autoReply !== false) ? matchedSub : null;
    this.subSheetOpen = true;
    if (matchedIdx >= 0) {
      const targetListIdx: number = matchedIdx + 1; // 0 号位为楼主原评论卡片
      setTimeout(() => {
        if (!this.pageDisposed && this.subSheetOpen) {
          try {
            this.subListScroller.scrollToIndex(targetListIdx, true, ScrollAlign.CENTER);
          } catch (_e) {
          }
        }
      }, 150);
    }
  }

  private async reloadComments(mode: number): Promise<void> {
    this.commentSortMode = mode;
    const cmtOid: string = this.resolveCommentOid(this.currentBvid);
    await this.loadVideoComments(cmtOid, mode, this.videoSessionSeq);
  }

  private async loadMoreComments(): Promise<void> {
    if (this.commentsLoading || this.commentLoadingMore || !this.commentHasMore) {
      return;
    }
    const cmtOid: string = this.resolveCommentOid(this.currentBvid);
    if (cmtOid === '' || cmtOid === '0') {
      return;
    }
    const sessionSeq: number = this.videoSessionSeq;
    const reqSeq: number = this.commentReqSeq;
    const reqSort: number = this.commentSortMode;
    this.commentLoadingMore = true;
    const nextPage: number = this.commentPage + 1;
    try {
      const more: CommentItem[] = await BiliVideoApi.fetchComments(
        cmtOid, 1, nextPage, reqSort, this.resolveCurrentOwnerMid(), this.resolveCurrentStaffMids()
      );
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || reqSeq !== this.commentReqSeq || reqSort !== this.commentSortMode) {
        return;
      }
      const meta: CommentFetchMeta = BiliVideoApi.getLastCommentFetchMeta(cmtOid, 1);
      if (!meta.ok) {
        this.commentLoadingMore = false;
        Toast.info('加载更多失败：' + (meta.errorMsg !== '' ? meta.errorMsg : '请稍后重试'));
        return;
      }
      if (more.length > 0) {
        const seen: Set<string> = new Set<string>();
        for (let i = 0; i < this.comments.length; i++) {
          seen.add(this.comments[i].rpid);
        }
        const merged: CommentItem[] = this.comments.slice();
        let added: number = 0;
        for (let i = 0; i < more.length; i++) {
          if (!seen.has(more[i].rpid)) {
            seen.add(more[i].rpid);
            merged.push(more[i]);
            added += 1;
          }
        }
        this.comments = merged;
        this.commentFilteredOutCount = 0;
        this.commentPage = nextPage;
        this.commentHasMore = meta.hasMore && (added > 0 || meta.rawCount > 0);
        this.scheduleMainAvatarScan(more, false);
      } else if (meta.rawCount > 0 && meta.hasMore) {
        this.commentPage = nextPage;
        if (this.comments.length === 0) {
          this.commentFilteredOutCount += meta.filteredOutCount;
        }
        this.commentHasMore = meta.hasMore;
      } else {
        this.commentHasMore = false;
      }
      this.commentLoadingMore = false;
    } catch (_e) {
      if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && reqSeq === this.commentReqSeq) {
        this.commentLoadingMore = false;
      }
    }
  }

  private toggleOwnerFollow(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    if (this.detail !== null && this.detail.isBangumi === true && (this.detail.seasonId ?? 0) > 0) {
      const nextFollow: boolean = !this.bangumiFollowed;
      void BiliVideoApi.followBangumi(this.detail.seasonId ?? 0, nextFollow).then((ok: boolean) => {
        if (ok) {
          this.bangumiFollowed = nextFollow;
          Haptics.success();
          Toast.ok(nextFollow ? '已加入追番' : '已取消追番');
        }
      });
      return;
    }
    const mid: number = this.detail !== null ? this.detail.ownerMid : this.param.ownerMid;
    if (mid <= 0) {
      return;
    }
    const next: boolean = !this.ownerFollowed;
    void BiliUserApi.modifyRelation(mid, next).then((ok: boolean) => {
      if (ok) {
        this.ownerFollowed = next;
        this.ownerFollowTouched = true;
        if (this.ownerFans >= 0) {
          this.ownerFans = Math.max(0, this.ownerFans + (next ? 1 : -1));
        }
        if (next) {
          Haptics.success();
          Toast.ok('已关注 UP 主');
        } else {
          Haptics.soft();
          Toast.info('已取消关注');
        }
      } else {
        Toast.err('操作失败');
      }
    });
  }

  private currentEffectiveDurationSec(): number {
    if (this.durationMs > 0) {
      return this.durationMs / 1000;
    }
    if (this.detail !== null) {
      if (this.currentCid > 0) {
        for (let i = 0; i < this.detail.pages.length; i++) {
          if (this.detail.pages[i].cid === this.currentCid && this.detail.pages[i].duration > 0) {
            return this.detail.pages[i].duration;
          }
        }
      }
      if (this.detail.duration > 0) {
        return this.detail.duration;
      }
    }
    return this.param.duration > 0 ? this.param.duration : 0;
  }

  private sampleHighEnergyBars(he: VideoHighEnergy | null, durationSec: number, barCount: number = 72): number[] {
    if (he === null || he.events.length === 0 || barCount <= 1) {
      return [];
    }
    const events: number[] = he.events;
    const len: number = events.length;
    const stepSec: number = Number.isFinite(he.stepSec) && he.stepSec > 0 ? he.stepSec : 0;
    const rawBars: number[] = [];

    // 判断时间轴跨度是否与视频真实时长一致；若官方 PBP 返回的 step_sec * len 明显短于真实时长（异常截断），自动退化为全区间等比映射，避免后半段整片压平
    const pbpSpanSec: number = stepSec * len;
    const useTimeAxis: boolean = durationSec > 0 && stepSec > 0 && pbpSpanSec >= durationSec * 0.72;

    if (useTimeAxis) {
      const isGaussian: boolean = he.source === 'gaussian';
      for (let b = 0; b < barCount; b++) {
        const tMid: number = (b / (barCount - 1)) * durationSec;
        const tStart: number = Math.max(0, ((b - 0.5) / (barCount - 1)) * durationSec);
        const tEnd: number = Math.min(durationSec, ((b + 0.5) / (barCount - 1)) * durationSec);
        let sampleVal: number = 0;

        if (isGaussian) {
          const u: number = Math.max(0, Math.min(len - 1, (tMid / stepSec) - 0.5));
          const i0: number = Math.floor(u);
          const i1: number = Math.min(len - 1, i0 + 1);
          const frac: number = u - i0;
          const v0: number = Number.isFinite(events[i0]) ? Math.max(0, events[i0]) : 0;
          const v1: number = Number.isFinite(events[i1]) ? Math.max(0, events[i1]) : 0;
          sampleVal = v0 * (1 - frac) + v1 * frac;
        } else {
          // 区间均值 + 中点线性插值：保留真实高能波峰的同时避免单点离群毛刺压扁整条曲线
          const uMid: number = Math.max(0, Math.min(len - 1, tMid / stepSec));
          const i0: number = Math.floor(uMid);
          const i1: number = Math.min(len - 1, i0 + 1);
          const frac: number = uMid - i0;
          const v0: number = Number.isFinite(events[i0]) ? Math.max(0, events[i0]) : 0;
          const v1: number = Number.isFinite(events[i1]) ? Math.max(0, events[i1]) : 0;
          const interpVal: number = v0 * (1 - frac) + v1 * frac;

          const iMin: number = Math.max(0, Math.floor(tStart / stepSec));
          const iMax: number = Math.min(len - 1, Math.ceil(tEnd / stepSec));
          let sum: number = 0;
          let cnt: number = 0;
          for (let i = iMin; i <= iMax; i++) {
            const rv: number = Number.isFinite(events[i]) ? Math.max(0, events[i]) : 0;
            sum += rv;
            cnt += 1;
          }
          const avgVal: number = cnt > 0 ? (sum / cnt) : interpVal;
          sampleVal = interpVal * 0.5 + avgVal * 0.5;
        }
        rawBars.push(sampleVal);
      }
    } else {
      for (let b = 0; b < barCount; b++) {
        const u: number = len > 1 ? (b / (barCount - 1)) * (len - 1) : 0;
        const i0: number = Math.floor(u);
        const i1: number = Math.min(len - 1, i0 + 1);
        const frac: number = u - i0;
        const v0: number = Number.isFinite(events[i0]) ? Math.max(0, events[i0]) : 0;
        const v1: number = Number.isFinite(events[i1]) ? Math.max(0, events[i1]) : 0;
        rawBars.push(v0 * (1 - frac) + v1 * frac);
      }
    }

    // 稳健分位归一化（去底噪 + P96 防极值压扁 + 0.72 感知幂次 + 三点平滑），避免片头单点高能把中后段全部压死成平直线
    let minV: number = rawBars[0];
    let maxV: number = rawBars[0];
    for (let i = 1; i < rawBars.length; i++) {
      if (rawBars[i] < minV) {
        minV = rawBars[i];
      }
      if (rawBars[i] > maxV) {
        maxV = rawBars[i];
      }
    }
    if (maxV <= 0) {
      return [];
    }
    const sorted: number[] = rawBars.slice().sort((a: number, b: number) => a - b);
    const p96Idx: number = Math.min(sorted.length - 1, Math.floor(sorted.length * 0.96));
    const p96: number = sorted[p96Idx];
    const floorV: number = minV * 0.85;
    const ceilV: number = (p96 - floorV) > 1e-6 ? p96 : maxV;
    const spanV: number = ceilV - floorV;

    const shaped: number[] = [];
    for (let i = 0; i < rawBars.length; i++) {
      const linear: number = spanV > 1e-6
        ? Math.max(0, Math.min(1, (rawBars[i] - floorV) / spanV))
        : (rawBars[i] > 0 ? 0.35 : 0);
      shaped.push(Math.pow(linear, 0.72));
    }

    const smoothed: number[] = [];
    for (let i = 0; i < shaped.length; i++) {
      const prev: number = i > 0 ? shaped[i - 1] : shaped[i];
      const curr: number = shaped[i];
      const next: number = i + 1 < shaped.length ? shaped[i + 1] : shaped[i];
      smoothed.push(Math.max(0, Math.min(1, prev * 0.22 + curr * 0.56 + next * 0.22)));
    }
    return smoothed;
  }

  private refreshHighEnergyBars(): void {
    this.highEnergyBars = this.sampleHighEnergyBars(this.highEnergy, this.currentEffectiveDurationSec(), 72);
  }

  private shouldShowHighEnergyBar(): boolean {
    return this.settingsRev >= 0 &&
      (this.controlsVisible || this.isDraggingSlider) &&
      PrefsStore.settings().danmakuHighEnergyMode !== 'off' &&
      this.highEnergyBars.length >= 2 &&
      this.param.isLive !== true;
  }

  private currentProgressRatio(): number {
    if (this.durationMs <= 0) {
      return 0;
    }
    const activeMs: number = this.isDraggingSlider ? this.dragPreviewMs : this.currentMs;
    return Math.max(0, Math.min(1, activeMs / this.durationMs));
  }

  private sponsorBarStartPct(seg: SponsorSegment): string {
    if (this.durationMs <= 0) {
      return '0%';
    }
    const pct: number = Math.max(0, Math.min(99.5, (seg.startSec * 1000 / this.durationMs) * 100));
    return pct.toFixed(2) + '%';
  }

  private sponsorBarWidthPct(seg: SponsorSegment): string {
    if (this.durationMs <= 0) {
      return '0%';
    }
    const startPct: number = Math.max(0, Math.min(99.5, (seg.startSec * 1000 / this.durationMs) * 100));
    const rawW: number = ((seg.endSec - seg.startSec) * 1000 / this.durationMs) * 100;
    const clampedW: number = Math.max(0.5, Math.min(100 - startPct, rawW));
    return clampedW.toFixed(2) + '%';
  }

  private tryBuildLocalHighEnergy(): void {
    const cfg: AppSettings = PrefsStore.settings();
    const heMode: string = cfg.danmakuHighEnergyMode;
    if (heMode === 'off' || heMode === 'official') {
      return;
    }
    if (this.highEnergy !== null && this.highEnergy.source === 'pbp' && heMode !== 'gaussian') {
      return;
    }
    if (heMode === 'auto' && !cfg.danmakuGaussianCurve) {
      return;
    }
    if (this.danmakus.length < 8) {
      return;
    }
    const durSec: number = this.currentEffectiveDurationSec();
    if (durSec <= 5) {
      return;
    }
    const neededSegs: number = Math.max(1, Math.ceil(durSec / 360));
    if (this.loadedDmSegments.size < neededSegs) {
      if (neededSegs <= 5 && this.currentCid > 0 && !this.pageDisposed) {
        for (let s = 1; s <= neededSegs; s++) {
          if (!this.loadedDmSegments.has(s)) {
            void this.loadDanmakuSegment(this.currentCid, s);
          }
        }
      }
      return;
    }
    const localCurve: VideoHighEnergy | null = BiliDanmakuApi.computeGaussianHighEnergy(this.danmakus, durSec);
    if (localCurve !== null) {
      this.highEnergy = localCurve;
      this.refreshHighEnergyBars();
    }
  }

  private onDurationUpdated(): void {
    this.rebuildChapterMarkerRatios();
    if (this.highEnergy !== null && this.highEnergy.source === 'gaussian') {
      const durSec: number = this.currentEffectiveDurationSec();
      const prevDur: number = this.highEnergy.durationSec ?? 0;
      if (durSec > 5 && Math.abs(durSec - prevDur) >= 2) {
        const neededSegs: number = Math.max(1, Math.ceil(durSec / 360));
        if (this.loadedDmSegments.size >= neededSegs && this.danmakus.length >= 8) {
          this.highEnergy = BiliDanmakuApi.computeGaussianHighEnergy(this.danmakus, durSec);
        } else {
          this.highEnergy = null;
        }
      }
    } else if (this.highEnergy === null) {
      this.tryBuildLocalHighEnergy();
    }
    this.refreshHighEnergyBars();
  }

  private fetchOfficialHighEnergy(bvid: string, cid: number, aid: number = 0): void {
    const effectiveAid: number = aid > 0
      ? aid
      : (this.detail !== null && this.detail.bvid === bvid && this.detail.aid > 0
        ? this.detail.aid
        : (bvid === this.param.bvid ? this.param.aid : 0));
    void BiliVideoApi.fetchHighEnergy(cid, effectiveAid, bvid).then((he: VideoHighEnergy | null) => {
      if (cid !== this.currentCid) {
        return;
      }
      const modeNow: string = PrefsStore.settings().danmakuHighEnergyMode;
      if (modeNow === 'off' || modeNow === 'gaussian') {
        return;
      }
      if (he !== null && he.events.length > 0) {
        this.highEnergy = he;
        this.refreshHighEnergyBars();
      } else if (modeNow === 'auto' && PrefsStore.settings().danmakuGaussianCurve) {
        this.tryBuildLocalHighEnergy();
      }
    });
  }

  private syncHighEnergyForCurrentMode(): void {
    const heMode: string = PrefsStore.settings().danmakuHighEnergyMode;
    if (heMode === 'off') {
      if (this.highEnergy !== null || this.highEnergyBars.length > 0) {
        this.highEnergy = null;
        this.highEnergyBars = [];
      }
      return;
    }
    if (heMode === 'gaussian') {
      if (this.highEnergy === null || this.highEnergy.source !== 'gaussian') {
        this.highEnergy = null;
        this.highEnergyBars = [];
        this.tryBuildLocalHighEnergy();
      }
      return;
    }
    if (heMode === 'official' && this.highEnergy !== null && this.highEnergy.source !== 'pbp') {
      this.highEnergy = null;
      this.highEnergyBars = [];
    }
    if (this.highEnergy === null && this.currentCid > 0) {
      this.fetchOfficialHighEnergy(this.currentBvid, this.currentCid);
    }
  }

  private tryApplyDescChaptersFallback(): void {
    if (this.param.isLive === true || this.hasOfficialViewPoints || this.viewPoints.length > 0) {
      return;
    }
    if (this.detail === null || this.detail.desc === '') {
      return;
    }
    const durSec: number = this.chapterDurationSec();
    const parsed: VideoViewPoint[] = BiliVideoApi.parseDescChapters(this.detail.desc, durSec);
    if (parsed.length >= 2) {
      this.viewPoints = parsed;
      this.rebuildChapterMarkerRatios();
    }
  }

  private chapterDurationSec(): number {
    const baseSec: number = this.currentEffectiveDurationSec();
    if (baseSec > 0) {
      return baseSec;
    }
    if (this.viewPoints.length > 0) {
      const last: VideoViewPoint = this.viewPoints[this.viewPoints.length - 1];
      return Math.max(last.toSec, last.fromSec);
    }
    return 0;
  }

  private rebuildChapterMarkerRatios(): void {
    if (this.param.isLive === true || this.viewPoints.length === 0) {
      if (this.chapterRatios.length > 0) {
        this.chapterRatios = [];
      }
      this.activeChapterIdx = -1;
      return;
    }
    const durSec: number = this.chapterDurationSec();
    const ratios: number[] = [];
    if (durSec > 1) {
      for (let i = 0; i < this.viewPoints.length; i++) {
        const startSec: number = this.viewPoints[i].fromSec;
        if (startSec > 0 && startSec < durSec) {
          ratios.push(startSec / durSec);
        }
      }
    }
    this.chapterRatios = ratios;
    this.syncActiveChapterIndex(this.isDraggingSlider ? this.dragPreviewMs : this.currentMs);
  }

  private chapterIndexAtMs(ms: number): number {
    if (this.viewPoints.length === 0) {
      return -1;
    }
    const sec: number = Math.max(0, ms / 1000);
    let fallbackIdx: number = -1;
    for (let i = 0; i < this.viewPoints.length; i++) {
      const vp: VideoViewPoint = this.viewPoints[i];
      if (sec >= vp.fromSec && (vp.toSec > vp.fromSec ? sec < vp.toSec : sec <= vp.toSec)) {
        return i;
      }
      if (sec >= vp.fromSec) {
        fallbackIdx = i;
      }
    }
    if (fallbackIdx >= 0) {
      return fallbackIdx;
    }
    return sec < this.viewPoints[0].fromSec ? -1 : (this.viewPoints.length - 1);
  }

  private syncActiveChapterIndex(ms: number): void {
    const nextIdx: number = this.chapterIndexAtMs(ms);
    if (nextIdx !== this.activeChapterIdx) {
      this.activeChapterIdx = nextIdx;
    }
  }

  private activeChapterStartRatio(): number {
    const idx: number = this.activeChapterIdx;
    if (idx < 0 || idx >= this.viewPoints.length) {
      return -1;
    }
    const durSec: number = this.chapterDurationSec();
    if (durSec <= 1) {
      return -1;
    }
    const fromSec: number = this.viewPoints[idx].fromSec;
    return (fromSec > 0 && fromSec < durSec) ? (fromSec / durSec) : -1;
  }

  private activeChapterPillLabel(): string {
    if (this.viewPoints.length === 0) {
      return '';
    }
    const idx: number = this.activeChapterIdx >= 0 && this.activeChapterIdx < this.viewPoints.length
      ? this.activeChapterIdx
      : 0;
    const prefix: string = this.activeChapterIdx >= 0
      ? (String(idx + 1) + '/' + String(this.viewPoints.length) + ' · ')
      : ('共 ' + String(this.viewPoints.length) + ' 节 · ');
    return prefix + this.viewPoints[idx].content;
  }

  private chapterRangeLabel(vp: VideoViewPoint, idx: number): string {
    const endSec: number = vp.toSec > vp.fromSec
      ? vp.toSec
      : ((idx + 1 < this.viewPoints.length && this.viewPoints[idx + 1].fromSec > vp.fromSec)
        ? this.viewPoints[idx + 1].fromSec
        : Math.max(vp.fromSec, Math.floor(this.chapterDurationSec())));
    const span: number = Math.max(0, endSec - vp.fromSec);
    if (span > 0) {
      return Format.duration(vp.fromSec) + ' - ' + Format.duration(endSec) + ' · ' + Format.duration(span);
    }
    return Format.duration(vp.fromSec);
  }

  private seekToChapter(vp: VideoViewPoint, closeSheet: boolean = false): void {
    Haptics.tick();
    if (closeSheet) {
      this.episodeSheetOpen = false;
    }
    this.seekAndSync(vp.fromSec * 1000, true);
    Toast.info('跳转章节：' + vp.content);
    this.scheduleAutoHideControls();
  }

  private jumpRelativeChapter(delta: number): void {
    if (this.viewPoints.length === 0) {
      return;
    }
    const baseIdx: number = this.activeChapterIdx >= 0 ? this.activeChapterIdx : 0;
    const targetIdx: number = Math.max(0, Math.min(this.viewPoints.length - 1, baseIdx + delta));
    if (targetIdx === baseIdx && this.activeChapterIdx >= 0) {
      Toast.info(delta < 0 ? '已在第一节' : '已在最后一节');
      return;
    }
    this.seekToChapter(this.viewPoints[targetIdx], false);
  }

  private viewPointTitleAt(ms: number): string {
    const idx: number = this.chapterIndexAtMs(ms);
    if (idx < 0 || idx >= this.viewPoints.length) {
      return '';
    }
    return this.viewPoints[idx].content;
  }

  private viewPointBadgeAt(ms: number): string {
    const idx: number = this.chapterIndexAtMs(ms);
    if (idx < 0 || idx >= this.viewPoints.length) {
      return '';
    }
    return '第 ' + String(idx + 1) + '/' + String(this.viewPoints.length) + ' 节 · ' + this.viewPoints[idx].content;
  }

  private resetPreviewShotState(dispose: boolean = false): void {
    this.videoShot = null;
    this.dragPreviewSheetUrl = '';
    this.dragPreviewCol = 0;
    this.dragPreviewRow = 0;
    this.dragPreviewRev = 0;
    this.videoShotRequestedKey = '';
    this.lastPreviewFrameKey = '';
    this.videoShotCache.clear(!dispose);
  }

  private requestVideoShotMeta(bvid: string, cid: number, sessionSeq: number): void {
    if (bvid === '') {
      return;
    }
    const reqKey: string = bvid + ':' + String(cid > 0 ? cid : 0);
    if (this.videoShotRequestedKey === reqKey) {
      return;
    }
    if (cid <= 0 && this.videoShot !== null) {
      return;
    }
    this.videoShotRequestedKey = reqKey;
    void BiliVideoApi.fetchVideoShot(bvid, cid).then((vs: VideoShotInfo | null) => {
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || bvid !== this.currentBvid) {
        return;
      }
      if (cid > 0 && this.currentCid > 0 && cid !== this.currentCid) {
        return;
      }
      if (vs === null) {
        if (this.videoShotRequestedKey === reqKey) {
          this.videoShotRequestedKey = '';
        }
        return;
      }
      this.videoShot = vs;
      if (vs.images.length > 0) {
        if (this.isDraggingSlider) {
          this.syncDragPreviewFrame(this.dragPreviewMs);
        } else if (!NetUtil.isCellular()) {
          // 延后 4.5s 再静默预解码缩略图雪碧图，避免开播前几秒在主线程抢占网络与解码资源
          const firstSheet: string = vs.images[0];
          setTimeout(() => {
            if (!this.pageDisposed && sessionSeq === this.videoSessionSeq &&
              this.videoShot === vs && !NetUtil.isCellular()) {
              void this.videoShotCache.ensureSheet(firstSheet, vs);
            }
          }, 4500);
        }
      }
    });
  }

  private previewShotBoxW(): number {
    const shot: VideoShotInfo | null = this.videoShot;
    const rawRatio: number = (shot !== null && shot.imgXSize > 0 && shot.imgYSize > 0)
      ? (shot.imgXSize / shot.imgYSize)
      : (16 / 9);
    const ratio: number = Math.max(0.5, Math.min(2.5, rawRatio));
    const large: boolean = this.isFullscreen || this.stageH >= 280;
    const maxW: number = large ? 160 : 128;
    const maxH: number = large ? 96 : 76;
    const hAtMaxW: number = Math.round(maxW / ratio);
    if (hAtMaxW <= maxH) {
      return maxW;
    }
    return Math.max(48, Math.round(maxH * ratio));
  }

  private previewShotBoxH(): number {
    const shot: VideoShotInfo | null = this.videoShot;
    const rawRatio: number = (shot !== null && shot.imgXSize > 0 && shot.imgYSize > 0)
      ? (shot.imgXSize / shot.imgYSize)
      : (16 / 9);
    const ratio: number = Math.max(0.5, Math.min(2.5, rawRatio));
    const large: boolean = this.isFullscreen || this.stageH >= 280;
    const maxW: number = large ? 160 : 128;
    const maxH: number = large ? 96 : 76;
    return Math.min(maxH, Math.max(44, Math.round(maxW / ratio)));
  }

  private syncDragPreviewFrame(ms: number): void {
    const shot: VideoShotInfo | null = this.videoShot;
    if (shot === null) {
      if (this.currentBvid !== '' && this.param.isLive !== true) {
        this.requestVideoShotMeta(this.currentBvid, this.currentCid, this.videoSessionSeq);
      }
      this.dragPreviewSheetUrl = '';
      this.lastPreviewFrameKey = '';
      return;
    }
    const loc: VideoShotFrameLoc | null = resolveVideoShotFrame(shot, ms);
    if (loc === null) {
      this.dragPreviewSheetUrl = '';
      this.lastPreviewFrameKey = '';
      return;
    }
    const frameKey: string = String(loc.sheetIdx) + ':' + String(loc.col) + ':' + String(loc.row);
    if (frameKey === this.lastPreviewFrameKey &&
      this.dragPreviewSheetUrl === loc.sheetUrl &&
      this.videoShotCache.hasSheet(loc.sheetUrl)) {
      return;
    }
    if (this.videoShotCache.hasSheet(loc.sheetUrl)) {
      this.dragPreviewSheetUrl = loc.sheetUrl;
      this.dragPreviewCol = loc.col;
      this.dragPreviewRow = loc.row;
      this.dragPreviewRev += 1;
      this.lastPreviewFrameKey = frameKey;
      if (loc.nextSheetUrl !== '' && !this.videoShotCache.hasSheet(loc.nextSheetUrl) && !this.videoShotCache.isFailed(loc.nextSheetUrl)) {
        void this.videoShotCache.ensureSheet(loc.nextSheetUrl, shot);
      }
      return;
    }
    const reqSessionSeq: number = this.videoSessionSeq;
    void this.videoShotCache.ensureSheet(loc.sheetUrl, shot).then((ok: boolean) => {
      if (!ok || this.pageDisposed || reqSessionSeq !== this.videoSessionSeq || this.videoShot !== shot) {
        return;
      }
      if (!this.isDraggingSlider) {
        return;
      }
      const latestLoc: VideoShotFrameLoc | null = resolveVideoShotFrame(this.videoShot, this.dragPreviewMs);
      if (latestLoc === null || !this.videoShotCache.hasSheet(latestLoc.sheetUrl)) {
        return;
      }
      this.dragPreviewSheetUrl = latestLoc.sheetUrl;
      this.dragPreviewCol = latestLoc.col;
      this.dragPreviewRow = latestLoc.row;
      this.dragPreviewRev += 1;
      this.lastPreviewFrameKey = String(latestLoc.sheetIdx) + ':' + String(latestLoc.col) + ':' + String(latestLoc.row);
    });
  }

  private clearHideTimer(): void {
    if (this.hideCtrlTimer >= 0) {
      clearTimeout(this.hideCtrlTimer);
      this.hideCtrlTimer = -1;
    }
  }

  private scheduleAutoHideControls(): void {
    this.clearHideTimer();
    const timeoutMs: number = PrefsStore.settings().extendControlsDuration ? 12000 : 3600;
    this.hideCtrlTimer = setTimeout(() => {
      this.hideCtrlTimer = -1;
      if (this.isPlaying && !this.isDraggingSlider) {
        this.controlsVisible = false;
      }
    }, timeoutMs);
  }

  private toggleControls(): void {
    this.clearFsControlsRevealTimer();
    this.controlsVisible = !this.controlsVisible;
    if (this.controlsVisible) {
      this.scheduleAutoHideControls();
    }
  }

  private clearVrFovHudTimer(): void {
    if (this.vrFovHudTimer >= 0) {
      clearTimeout(this.vrFovHudTimer);
      this.vrFovHudTimer = -1;
    }
  }

  private showVrFovHud(keepOpen: boolean): void {
    this.clearVrFovHudTimer();
    this.vrFovHudVisible = true;
    if (!keepOpen) {
      this.vrFovHudTimer = setTimeout(() => {
        this.vrFovHudTimer = -1;
        this.vrFovHudVisible = false;
      }, 900);
    }
  }

  private resetVrForVideoSwitch(): void {
    this.clearVrFovHudTimer();
    this.vrFovHudVisible = false;
    this.vrCtrl.detach();
    this.vrCtrl.resetCameraState(false);
    this.vrVideoSurfaceId = '';
    this.vrDisplaySurfaceId = '';
    this.vrUserDisabledBvid = '';
    this.vrAutoToastBvid = '';
    this.isVrVideo = false;
    this.vrModeActive = false;
    this.vrProjectionMode = VR_PROJ_SPHERE;
    this.vrFovDeg = VR_FOV_DEFAULT;
  }

  private notifyDetectedVrVideo(bvid: string): void {
    if (this.pageDisposed || this.param.isLive === true) {
      return;
    }
    if (bvid !== '' && bvid !== this.currentBvid) {
      return;
    }
    this.isVrVideo = true;
    if (!this.vrModeActive && this.vrUserDisabledBvid !== this.currentBvid && !this.audioOnlyMode) {
      this.enableVrMode(true);
    }
  }

  private enableVrMode(autoTriggered: boolean): void {
    if (this.param.isLive === true || this.audioOnlyMode) {
      return;
    }
    if (!this.vrModeActive) {
      this.resetVideoZoom(false);
      this.vrCtrl.resetCameraState(false);
      this.vrProjectionMode = VR_PROJ_SPHERE;
      this.vrFovDeg = VR_FOV_DEFAULT;
      this.vrCtrl.setMirrored(this.videoMirrored);
      this.vrCtrl.setGyroEnabled(this.vrGyroOn);
      if (this.surfaceId !== '' && this.avCtrl !== null) {
        this.avCtrl.markSurfaceDetached(this.surfaceId);
      }
      this.vrModeActive = true;
      if (this.avCtrl !== null) {
        void this.avCtrl.teardownStandbyPiP();
      }
      if (this.currentBvid !== '' && this.vrUserDisabledBvid === this.currentBvid) {
        this.vrUserDisabledBvid = '';
      }
    }
    if (autoTriggered) {
      if (this.vrAutoToastBvid !== this.currentBvid) {
        this.vrAutoToastBvid = this.currentBvid;
        Toast.info('已开启 360° 全景模式，拖曳或转动手机环顾视角');
      }
    } else {
      Haptics.tick();
      Toast.ok('已开启 360° 全景视角');
    }
  }

  private disableVrMode(userManual: boolean): void {
    if (userManual) {
      this.vrUserDisabledBvid = this.currentBvid;
      Haptics.tick();
      Toast.info('已切换为普通平面画面');
    }
    this.clearVrFovHudTimer();
    this.vrFovHudVisible = false;
    const oldVrSid: string = this.vrVideoSurfaceId;
    this.vrCtrl.detach();
    this.vrVideoSurfaceId = '';
    this.vrDisplaySurfaceId = '';
    if (oldVrSid !== '' && this.avCtrl !== null) {
      this.avCtrl.markSurfaceDetached(oldVrSid);
    }
    this.vrModeActive = false;
    this.syncAutoSystemPiP();
  }

  private toggleVrMode(): void {
    if (this.vrModeActive) {
      this.disableVrMode(true);
    } else {
      this.enableVrMode(false);
    }
  }

  private toggleVrGyro(): void {
    const next: boolean = !this.vrGyroOn;
    this.vrGyroOn = next;
    Haptics.tick();
    const ok: boolean = this.vrCtrl.setGyroEnabled(next);
    if (!next) {
      Toast.info('已关闭陀螺仪，可手势拖曳环顾');
    } else if (!ok) {
      Toast.info('当前设备不支持陀螺仪，请手势拖曳视角');
    } else {
      Toast.info('已开启陀螺仪体感视角');
    }
    this.scheduleAutoHideControls();
  }

  private recenterVrView(): void {
    Haptics.tick();
    this.vrCtrl.recenterAnimated();
    this.vrFovDeg = VR_FOV_DEFAULT;
    Toast.info('已回正全景视角');
    this.scheduleAutoHideControls();
  }

  private setVrProjection(mode: number): void {
    Haptics.tick();
    this.vrProjectionMode = mode;
    this.vrCtrl.setProjectionMode(mode);
    Toast.info('全景视图：' + vrProjectionLabel(mode));
    this.scheduleAutoHideControls();
  }

  private async onVrVideoSurfaceReady(videoSid: string, displaySid: string): Promise<void> {
    this.vrVideoSurfaceId = videoSid;
    this.vrDisplaySurfaceId = displaySid;
    this.vrCtrl.setMirrored(this.videoMirrored);
    this.vrCtrl.setProjectionMode(this.vrProjectionMode);
    this.vrCtrl.setGyroEnabled(this.vrGyroOn);
    this.vrCtrl.setPaused(this.audioOnlyMode || this.appBackgrounded);
    if (this.avCtrl !== null) {
      await this.avCtrl.init(videoSid);
      if (this.initialSessionBooted && !this.appBackgrounded) {
        this.avCtrl.updateSurface(videoSid);
      }
    }
    if (this.param.isBangumi === true && ((this.param.seasonId ?? 0) > 0 || (this.param.epId ?? 0) > 0) && !this.initialSessionBooted) {
      this.initialSessionBooted = true;
      await this.loadBangumiSession(this.param.seasonId ?? 0, this.param.epId ?? 0);
    } else if (this.currentBvid !== '' && !this.initialSessionBooted) {
      this.initialSessionBooted = true;
      await this.loadVideoSession(this.currentBvid, this.currentCid, this.currentAid);
    }
  }

  private async onSurfaceReady(sid: string): Promise<void> {
    this.surfaceId = sid;
    if (this.vrModeActive) {
      return;
    }
    if (this.avCtrl !== null) {
      await this.avCtrl.init(sid);
      if (this.initialSessionBooted && !this.appBackgrounded) {
        void this.avCtrl.handleForegroundReturn(sid);
      }
      this.syncAutoSystemPiP();
    }
    if (this.param.isLive === true && this.param.roomId !== undefined && this.param.roomId > 0 && !this.initialSessionBooted) {
      this.initialSessionBooted = true;
      await this.startLivePlayback(this.param.roomId, false, false);
    } else if (this.param.isBangumi === true && ((this.param.seasonId ?? 0) > 0 || (this.param.epId ?? 0) > 0) && !this.initialSessionBooted) {
      this.initialSessionBooted = true;
      await this.loadBangumiSession(this.param.seasonId ?? 0, this.param.epId ?? 0);
    } else if (this.currentBvid !== '' && !this.initialSessionBooted) {
      this.initialSessionBooted = true;
      await this.loadVideoSession(this.currentBvid, this.currentCid, this.currentAid);
    }
  }

  private resolvePreferredSessionQuality(): number {
    const cfg: AppSettings = PrefsStore.settings();
    const isCell: boolean = NetUtil.isCellular();
    let qn: number = isCell ? cfg.cellularQuality : cfg.wifiQuality;
    if (this.isFullscreen && cfg.fullscreenQuality > 0) {
      qn = cfg.fullscreenQuality;
    } else if (!isCell && cfg.hdrPlayEnabled && SafeArea.isDisplayHdrSupported() && qn === 120) {
      qn = 125;
    }
    return qn;
  }

  private async loadBangumiSession(
    seasonId: number,
    epId: number,
    preferredAid: number = 0,
    forceAutoPlay: boolean = false
  ): Promise<void> {
    const sessionSeq: number = ++this.videoSessionSeq;
    const adoptingLive: boolean = this.adoptedFromInAppPip;
    this.adoptedFromInAppPip = false;
    this.clearPendingSecondaryLoads();
    this.resetVrForVideoSwitch();
    if (!adoptingLive) {
      this.isBuffering = true;
      this.firstFrameReady = false;
      this.syncHdrDisplayState(false);
      this.hasPlayerDuration = false;
    }
    this.playError = '';
    this.danmakus = [];
    this.loadedDmSegments.clear();
    this.resetDanmakuLikeCache();
    this.subtitleTracks = [];
    this.subtitleCues = [];
    this.activeSubtitleText = '';
    this.viewPoints = [];
    this.hasOfficialViewPoints = false;
    this.chapterRatios = [];
    this.activeChapterIdx = -1;
    this.highEnergy = null;
    this.highEnergyBars = [];
    this.resetPreviewShotState(false);
    this.onlineTotal = '';
    this.clearOwnerCardStats();
    this.currentAid = preferredAid > 0 ? Math.floor(preferredAid) : 0;
    this.resetCommentStateForSwitch(true);

    let detail: VideoDetailModel | null = null;
    let bgmStreamTask: Promise<PlayStreamBundle | null> | null = null;
    const bgmEntry: WarmBangumiEntry | null = this.prefetchedBangumiEntry ?? PlayPreloadCache.takeBangumi(seasonId, epId);
    this.prefetchedBangumiEntry = null;
    if (bgmEntry !== null) {
      this.prefetchedBangumiTask = null;
      bgmStreamTask = bgmEntry.streamTask;
      detail = await bgmEntry.detailTask;
    } else if (this.prefetchedBangumiTask !== null) {
      const bt: Promise<VideoDetailModel | null> = this.prefetchedBangumiTask;
      this.prefetchedBangumiTask = null;
      detail = await bt;
    } else {
      detail = await BiliVideoApi.fetchBangumiDetail(seasonId, epId);
    }
    if (this.pageDisposed || sessionSeq !== this.videoSessionSeq) {
      return;
    }
    if (detail === null) {
      this.switchingVideoSession = false;
      this.isBuffering = false;
      this.commentsLoading = false;
      this.playError = '加载番剧信息失败，请稍后重试';
      return;
    }
    this.detail = detail;
    this.currentBvid = detail.bvid;
    this.currentAid = detail.aid;
    this.currentCid = detail.cid;
    this.likeCount = detail.likeCount;
    if (!this.hasPlayerDuration || this.durationMs <= 0) {
      this.durationMs = detail.duration * 1000;
      this.onDurationUpdated();
    }
    let activeEpId: number = epId;
    if (activeEpId <= 0 && detail.seasonEpisodes !== undefined && detail.seasonEpisodes.length > 0) {
      activeEpId = detail.seasonEpisodes[0].epId ?? 0;
    }
    this.currentEpId = activeEpId;

    if (adoptingLive) {
      this.switchingVideoSession = false;
      if (this.avCtrl !== null) {
        this.avCtrl.setMetadata(detail.title, detail.ownerName, detail.cover, this.durationMs);
      }
      if (this.streamBundle === null) {
        void BiliVideoApi.fetchBangumiPlayUrl(activeEpId, detail.cid, this.currentQuality).then((s: PlayStreamBundle | null) => {
          if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && s !== null) {
            this.streamBundle = s;
          }
        });
      }
    } else {
      let stream: PlayStreamBundle | null = bgmStreamTask !== null ? await bgmStreamTask : null;
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq) {
        return;
      }
      if (stream === null) {
        stream = await BiliVideoApi.fetchBangumiPlayUrl(activeEpId, detail.cid, this.currentQuality);
        if (this.pageDisposed || sessionSeq !== this.videoSessionSeq) {
          return;
        }
        if (stream !== null) {
          PlayPreloadCache.prewarmBundle(stream, this.currentQuality, true);
        }
      }
      this.streamBundle = stream;
      if (this.avCtrl !== null) {
        this.switchingVideoSession = false;
        this.isBuffering = true;
        this.avCtrl.setMetadata(detail.title, detail.ownerName, detail.cover, this.durationMs);
        if (stream !== null) {
          const bCfg: AppSettings = PrefsStore.settings();
          const allowAutoPlay: boolean = (forceAutoPlay || (bCfg.autoPlayOnEnter && (!bCfg.autoPlayWifiOnly || !NetUtil.isCellular()))) && this.isPlaybackPermitted();
          const bgmSavedSec: number = detail.bvid !== '' ? PrefsStore.loadProgressSec(detail.bvid, detail.cid) : 0;
          const bgmDurSec: number = detail.duration > 0 ? detail.duration : this.param.duration;
          const startPosMs: number = (this.param.startMs !== undefined && this.param.startMs > 0)
            ? this.param.startMs
            : (bgmSavedSec >= 3 && (bgmDurSec <= 0 || bgmSavedSec < (bgmDurSec - 5)) ? bgmSavedSec * 1000 : 0);
          this.sessionAppliedResumeMs = startPosMs;
          const picked = await this.avCtrl.playBundle(stream, this.currentQuality, stream.durlFallbackUrl, startPosMs, allowAutoPlay, this.audioOnlyMode);
          if (this.pageDisposed || sessionSeq !== this.videoSessionSeq) {
            return;
          }
          if (picked !== null && !this.audioOnlyMode && picked.id > 0 && picked.id < 30000) {
            this.currentQuality = picked.id;
          }
        } else {
          this.isBuffering = false;
          this.playError = '该剧集需大会员或当前地区不可播放';
        }
      }
    }
    if (detail.cid > 0) {
      void this.loadDanmakuSegment(detail.cid, 1);
      if (detail.bvid !== '') {
        void this.loadAuxiliaryMeta(detail.bvid, detail.cid, detail.aid);
      }
    }
    if (detail.aid > 0) {
      void this.loadVideoComments(String(detail.aid), this.commentSortMode, sessionSeq);
    } else {
      this.commentsLoading = false;
    }
  }

  private async loadAuxiliaryMeta(bvid: string, cid: number, aid: number = 0): Promise<void> {
    if (this.detail !== null && this.detail.isBangumi !== true && this.detail.ownerMid > 0) {
      this.requestOwnerCardStats(this.detail.ownerMid);
    } else if (this.detail === null && this.param.isBangumi !== true && this.param.ownerMid > 0) {
      this.requestOwnerCardStats(this.param.ownerMid);
    }
    void BiliVideoApi.fetchOnlineTotal(bvid, cid).then((cnt: string) => {
      if (bvid === this.currentBvid) {
        this.onlineTotal = cnt;
      }
    });
    void BiliVideoApi.fetchVideoTags(bvid).then((tags: string[]) => {
      if (bvid === this.currentBvid) {
        this.videoTags = tags;
      }
    });
    const heMode: string = PrefsStore.settings().danmakuHighEnergyMode;
    if (heMode === 'gaussian') {
      this.tryBuildLocalHighEnergy();
    } else if (heMode !== 'off') {
      this.fetchOfficialHighEnergy(bvid, cid, aid);
    }
    this.requestVideoShotMeta(bvid, cid, this.videoSessionSeq);
    void BiliVideoApi.fetchPlayerV2Meta(bvid, cid).then((meta: PlayerV2Meta) => {
      if (cid !== this.currentCid) {
        return;
      }
      if (meta.viewPoints.length > 0) {
        this.hasOfficialViewPoints = true;
        this.viewPoints = meta.viewPoints;
        this.rebuildChapterMarkerRatios();
      } else {
        this.hasOfficialViewPoints = false;
        this.tryApplyDescChaptersFallback();
      }
      this.subtitleTracks = meta.subtitles;
      if (meta.is360 === true) {
        this.notifyDetectedVrVideo(bvid);
      }
      // 云端进度兜底：当本地与路由均无续播点且刚起播在前 4 秒时，若云端存在有效断点则自动同步续播；
      // 主动切换分 P 时禁止云端旧分 P 进度回拉，且多分 P 视频严格要求 cloudCid === cid
      const cloudPosMs: number = meta.lastPlayTimeMs ?? 0;
      const cloudCid: number = meta.lastPlayCid ?? 0;
      const isMultiPartVideo: boolean = this.detail !== null && this.detail.pages.length > 1 && this.detail.isBangumi !== true;
      const cloudCidMatched: boolean = isMultiPartVideo ? (cloudCid > 0 && cloudCid === cid) : (cloudCid <= 0 || cloudCid === cid);
      if (!this.suppressCloudResume &&
        this.sessionAppliedResumeMs === 0 &&
        cloudPosMs > 3000 &&
        cloudCidMatched &&
        this.currentMs < 4000 &&
        (this.durationMs <= 0 || cloudPosMs < (this.durationMs - 5000)) &&
        this.avCtrl !== null &&
        !this.pageDisposed &&
        this.param.isLive !== true) {
        this.sessionAppliedResumeMs = cloudPosMs;
        this.currentMs = cloudPosMs;
        this.danmakuSeekRev += 1;
        this.avCtrl.seekTo(cloudPosMs);
        Toast.info('已同步上次进度 ' + Format.durationMs(cloudPosMs));
      }
      const subPref: string = PrefsStore.settings().subtitlePref;
      if (this.subtitleOn && subPref !== 'manual' && meta.subtitles.length > 0) {
        let pickIdx: number = 0;
        if (subPref === 'zh') {
          for (let i = 0; i < meta.subtitles.length; i++) {
            if (meta.subtitles[i].lan.indexOf('zh') >= 0) {
              pickIdx = i;
              break;
            }
          }
        }
        this.activeSubIdx = pickIdx;
        void BiliVideoApi.fetchSubtitleCuesByUrl(meta.subtitles[pickIdx].url).then((cues: SubtitleCue[]) => {
          if (cid === this.currentCid) {
            this.subtitleCues = cues;
            this.syncSubtitleAtMs(this.currentMs);
          }
        });
      }
    });
  }

  private liveQualityOptions(): LiveQualityOption[] {
    if (this.liveQualities.length > 0) {
      return this.liveQualities;
    }
    const defaults: LiveQualityOption[] = [
      { qn: 10000, desc: '原画' },
      { qn: 400, desc: '蓝光' },
      { qn: 250, desc: '超清' },
      { qn: 150, desc: '高清' },
      { qn: 80, desc: '流畅' }
    ];
    return defaults;
  }

  private liveQualityBadgeText(): string {
    for (let i = 0; i < this.liveQualities.length; i++) {
      if (this.liveQualities[i].qn === this.currentLiveQn && this.liveQualities[i].desc !== '') {
        return this.liveQualities[i].desc;
      }
    }
    return liveQualityLabelOf(this.currentLiveQn);
  }

  private async recordLiveWatchHistory(roomId: number, liveStatus: number): Promise<void> {
    if (roomId <= 0 || PrefsStore.settings().incognitoMode) {
      return;
    }
    void BiliUserApi.reportLiveRoomEntry(roomId);
    let title: string = this.param.title;
    let cover: string = this.param.cover;
    let ownerName: string = this.param.ownerName;
    let ownerMid: number = this.param.ownerMid;
    let ownerFace: string = this.param.ownerFace;
    let areaName: string = '直播';
    let resolvedStatus: number = liveStatus;
    if (title === '' || title === ('直播间 ' + roomId) || cover === '' || ownerName === '') {
      const brief = await BiliUserApi.fetchLiveRoomBrief(roomId);
      if (brief !== null) {
        if (brief.title !== '') {
          title = brief.title;
        }
        if (brief.cover !== '') {
          cover = brief.cover;
        }
        if (brief.ownerName !== '') {
          ownerName = brief.ownerName;
        }
        if (brief.ownerMid > 0) {
          ownerMid = brief.ownerMid;
        }
        if (brief.ownerFace !== '') {
          ownerFace = brief.ownerFace;
        }
        if (brief.areaName !== '') {
          areaName = brief.areaName;
        }
        resolvedStatus = brief.liveStatus;
      }
    }
    const nowSec: number = Math.floor(Date.now() / 1000);
    PrefsStore.pushLocalHistory({
      id: 'local_live_' + roomId,
      bvid: '',
      aid: roomId,
      cid: 0,
      title: title !== '' ? title : ('直播间 ' + roomId),
      cover: cover,
      ownerName: ownerName,
      ownerMid: ownerMid,
      ownerFace: ownerFace,
      viewCount: 0,
      danmakuCount: 0,
      likeCount: 0,
      duration: 0,
      pubdate: nowSec,
      tname: areaName,
      badgeText: resolvedStatus === 1 ? '直播中' : (resolvedStatus === 2 ? '轮播中' : '未开播'),
      isLive: true,
      roomId: roomId,
      progressSec: 0,
      historyBusiness: 'live',
      liveStatus: resolvedStatus
    });
    AppStorage.setOrCreate('mineAssetsTick', Date.now());
  }

  private async switchLiveQuality(qn: number): Promise<void> {
    this.qualitySheetOpen = false;
    const rid: number = this.liveRealRoomId > 0 ? this.liveRealRoomId : (this.param.roomId ?? 0);
    if (rid <= 0 || qn <= 0) {
      return;
    }
    this.currentLiveQn = qn;
    Haptics.tick();
    Toast.info('切换直播画质：' + this.liveQualityBadgeText());
    await this.startLivePlayback(rid, true, true);
  }

  private async startLivePlayback(roomId: number, forceRebuild: boolean = false, keepWs: boolean = false): Promise<void> {
    const sessionSeq: number = ++this.videoSessionSeq;
    const adoptingLive: boolean = this.adoptedFromInAppPip && !forceRebuild;
    this.adoptedFromInAppPip = false;
    if (!adoptingLive) {
      this.isBuffering = true;
      this.firstFrameReady = false;
      this.syncHdrDisplayState(false);
    }
    this.playError = '';
    this.resetVrForVideoSwitch();
    this.liveEosReconnectCount = 0;
    if (!adoptingLive && this.avCtrl !== null) {
      this.avCtrl.abortCurrentLoad();
    }
    if (!keepWs || this.liveWs === null) {
      this.liveRealRoomId = roomId;
      this.clearLiveDanmakuBatch();
      this.lastLivePopUpdateTs = 0;
      this.liveDanmakus = [];
      this.liveSuperChats = [];
      this.danmakus = [];
      this.liveChatAutoScroll = true;
      this.liveChatUnread = 0;
      this.liveChatLastEndIdx = -1;
      this.liveChatScrollingUp = false;
      this.lastLiveChatSmoothScrollMs = 0;
      this.pickedLiveMsg = null;
      this.liveScBannerDismissedId = '';
      this.liveHistoryLoadedRoomId = 0;
      this.dmHitBridge.clearLive();
      this.liveClockStartMs = Date.now();
      this.connectLiveWs(roomId);
      void this.loadLiveHistory(roomId);
    }
    const targetLiveQn: number = this.currentLiveQn > 0 ? this.currentLiveQn : PrefsStore.settings().liveQuality;
    const liveInfo: LivePlayInfo = await BiliVideoApi.fetchLivePlayInfo(roomId, targetLiveQn);
    if (this.pageDisposed || sessionSeq !== this.videoSessionSeq) {
      return;
    }
    if (liveInfo.roomId > 0) {
      this.liveRealRoomId = liveInfo.roomId;
    }
    const effectiveRoomId: number = this.liveRealRoomId > 0 ? this.liveRealRoomId : roomId;
    if (!keepWs && effectiveRoomId > 0) {
      void this.recordLiveWatchHistory(effectiveRoomId, liveInfo.liveStatus);
    }
    if (liveInfo.qualities.length > 0) {
      this.liveQualities = liveInfo.qualities;
    }
    if (liveInfo.currentQn > 0) {
      this.currentLiveQn = liveInfo.currentQn;
    }
    if (adoptingLive) {
      if (this.avCtrl !== null) {
        this.avCtrl.setMetadata(this.param.title, this.param.ownerName, this.param.cover, 0);
      }
      return;
    }
    const urls: string[] = [];
    for (let i = 0; i < liveInfo.candidates.length; i++) {
      urls.push(liveInfo.candidates[i].url);
    }
    if (urls.length === 0) {
      this.isBuffering = false;
      this.playError = liveInfo.errorMsg !== '' ? liveInfo.errorMsg : '当前直播间未开播或流地址不可用';
      return;
    }
    if (this.avCtrl !== null) {
      this.avCtrl.setMetadata(this.param.title, this.param.ownerName, this.param.cover, 0);
      await this.avCtrl.loadLiveStream(urls, this.isPlaybackPermitted(), forceRebuild);
    }
  }

  private async loadLiveHistory(roomId: number): Promise<void> {
    if (roomId <= 0 || this.liveHistoryLoadedRoomId === roomId) {
      return;
    }
    this.liveHistoryLoadedRoomId = roomId;
    const hist: LiveDanmakuMsg[] = await BiliUserApi.fetchLiveHistoryDanmaku(roomId);
    if (this.pageDisposed || hist.length === 0) {
      return;
    }
    const filtered: LiveDanmakuMsg[] = [];
    for (let i = 0; i < hist.length; i++) {
      if (!this.isLiveMsgBlocked(hist[i])) {
        filtered.push(hist[i]);
      }
    }
    if (filtered.length === 0) {
      return;
    }
    if (this.liveDanmakus.length === 0) {
      this.liveDanmakus = filtered;
      if (this.liveChatAutoScroll && !this.isFullscreen) {
        this.scheduleLiveChatScrollToBottom(false, true);
      }
    }
  }

  private clearLiveChatScrollTimers(): void {
    if (this.liveChatScrollTimer >= 0) {
      clearTimeout(this.liveChatScrollTimer);
      this.liveChatScrollTimer = -1;
    }
    if (this.liveChatScrollFollowTimer >= 0) {
      clearTimeout(this.liveChatScrollFollowTimer);
      this.liveChatScrollFollowTimer = -1;
    }
  }

  private isLiveChatScrollerAtEndSafe(): boolean {
    if (this.liveDanmakus.length <= 1) {
      return true;
    }
    try {
      return this.liveChatScroller.isAtEnd();
    } catch (_e) {
      return false;
    }
  }

  private isLiveChatAtBottom(): boolean {
    const total: number = this.liveDanmakus.length;
    if (total <= 1) {
      return true;
    }
    if (this.isLiveChatScrollerAtEndSafe()) {
      return true;
    }
    return this.liveChatLastEndIdx >= total - 1;
  }

  private resumeLiveChatAutoScroll(): void {
    this.liveChatScrollingUp = false;
    if (!this.liveChatAutoScroll) {
      this.liveChatAutoScroll = true;
    }
    if (this.liveChatUnread > 0) {
      this.liveChatUnread = 0;
    }
  }

  private performLiveChatScrollToBottom(smooth: boolean): void {
    const total: number = this.liveDanmakus.length;
    if (this.pageDisposed || this.isFullscreen || !this.liveChatAutoScroll || total <= 0) {
      return;
    }
    try {
      if (smooth) {
        this.lastLiveChatSmoothScrollMs = Date.now();
        this.liveChatScroller.scrollToIndex(total - 1, true, ScrollAlign.END);
      } else {
        this.liveChatScroller.scrollToIndex(total - 1, false, ScrollAlign.END);
        this.liveChatScroller.scrollEdge(Edge.Bottom);
      }
    } catch (_se) {
    }
  }

  /**
   * 渲染帧后再执行直播弹幕区滚底：
   * 避免刚更新 @State liveDanmakus 同步调用 scrollToIndex 时，List 尚未完成挂载/子节点 Diff/高度测量导致滚底失效或被截断。
   */
  private scheduleLiveChatScrollToBottom(smooth: boolean, ensureFollowUp: boolean = false): void {
    if (this.pageDisposed || this.isFullscreen || !this.liveChatAutoScroll || this.liveDanmakus.length === 0) {
      return;
    }
    this.clearLiveChatScrollTimers();
    const delayMs: number = ensureFollowUp ? 32 : 24;
    this.liveChatScrollTimer = setTimeout(() => {
      this.liveChatScrollTimer = -1;
      if (this.pageDisposed || this.isFullscreen || !this.liveChatAutoScroll || this.liveDanmakus.length === 0) {
        return;
      }
      this.performLiveChatScrollToBottom(smooth);
    }, delayMs);

    if (ensureFollowUp || smooth) {
      const followDelayMs: number = smooth ? 340 : 140;
      this.liveChatScrollFollowTimer = setTimeout(() => {
        this.liveChatScrollFollowTimer = -1;
        if (this.pageDisposed || this.isFullscreen || !this.liveChatAutoScroll || this.liveDanmakus.length === 0) {
          return;
        }
        if (!this.isLiveChatScrollerAtEndSafe()) {
          this.performLiveChatScrollToBottom(false);
        }
      }, followDelayMs);
    }
  }

  private scrollLiveChatToBottom(): void {
    this.resumeLiveChatAutoScroll();
    if (this.liveDanmakus.length > 0 && !this.isFullscreen) {
      this.scheduleLiveChatScrollToBottom(true, true);
    }
  }

  private clearLiveDanmakuBatch(): void {
    this.liveDanmakuBatch = [];
    if (this.liveDanmakuFlushTimer >= 0) {
      clearTimeout(this.liveDanmakuFlushTimer);
      this.liveDanmakuFlushTimer = -1;
    }
    this.clearLiveChatScrollTimers();
  }

  private scheduleLiveDanmakuFlush(): void {
    if (this.liveDanmakuFlushTimer >= 0 || this.pageDisposed || this.isFullscreen) {
      return;
    }
    // 180ms 合并批量上屏，避免高人气直播间每秒数十次全量数组拷贝与平滑滚动抢占视频解码/渲染帧
    this.liveDanmakuFlushTimer = setTimeout(() => {
      this.liveDanmakuFlushTimer = -1;
      this.flushLiveDanmakuBatch();
    }, 180);
  }

  private flushLiveDanmakuBatch(): void {
    if (this.pageDisposed || this.isFullscreen || this.liveDanmakuBatch.length === 0) {
      return;
    }
    const wasEmpty: boolean = this.liveDanmakus.length === 0;
    const incoming: LiveDanmakuMsg[] = this.liveDanmakuBatch;
    this.liveDanmakuBatch = [];
    const nextList: LiveDanmakuMsg[] = this.liveDanmakus.concat(incoming);
    const trimmedHead: boolean = nextList.length > 120;
    if (trimmedHead) {
      nextList.splice(0, nextList.length - 120);
    }
    this.liveDanmakus = nextList;
    if (this.liveChatAutoScroll) {
      // 首次挂载、满 120 条头部裁剪、多条并发刷屏或高频连续到达时直接贴底，避免平滑动画堆积或越界失效
      const now: number = Date.now();
      const useSmooth: boolean = !wasEmpty && !trimmedHead && incoming.length === 1 &&
        (now - this.lastLiveChatSmoothScrollMs) >= 360;
      this.scheduleLiveChatScrollToBottom(useSmooth, wasEmpty || trimmedHead);
    } else {
      this.liveChatUnread += incoming.length;
    }
  }

  private connectLiveWs(roomId: number): void {
    if (this.liveWs !== null) {
      this.liveWs.disconnect();
      this.liveWs = null;
    }
    this.liveWsConnected = false;
    this.liveWsStatus = '正在连接实时弹幕...';
    const ws: LiveWsClient = new LiveWsClient({
      onRoomResolved: (realId: number) => {
        if (realId > 0) {
          this.liveRealRoomId = realId;
          if (this.liveDanmakus.length === 0) {
            void this.loadLiveHistory(realId);
          }
        }
      },
      onDanmaku: (msg: LiveDanmakuMsg) => {
        if (this.isLiveMsgBlocked(msg)) {
          return;
        }
        const myMid: number = BiliHttp.cookieMid();
        const isEchoSelf: boolean = this.lastLiveSentText !== '' &&
          msg.content === this.lastLiveSentText &&
          (Date.now() - this.lastLiveSentAtMs) < 4500 &&
          (myMid <= 0 || msg.uid === myMid);
        if (isEchoSelf) {
          msg.isSelf = true;
        }
        if (!isEchoSelf) {
          const overlayItem: DanmakuItem = {
            id: msg.id,
            progressMs: 0,
            mode: msg.mode !== undefined ? msg.mode : 1,
            fontSize: msg.fontSize !== undefined ? msg.fontSize : 25,
            colorHex: msg.colorHex,
            content: msg.content,
            weight: 10,
            senderHash: msg.uid > 0 ? ('live_' + msg.uid) : '',
            senderName: msg.uname
          };
          this.dmHitBridge.pushLive(overlayItem);
        }
        this.liveDanmakuBatch.push(msg);
        if (this.liveDanmakuBatch.length > 120) {
          this.liveDanmakuBatch.splice(0, this.liveDanmakuBatch.length - 120);
        }
        if (!this.isFullscreen) {
          this.scheduleLiveDanmakuFlush();
        }
      },
      onSuperChat: (sc: LiveSuperChatMsg) => {
        const nextSc: LiveSuperChatMsg[] = [sc].concat(this.liveSuperChats);
        if (nextSc.length > 20) {
          nextSc.length = 20;
        }
        this.liveSuperChats = nextSc;
        if (this.liveScBannerDismissedId === sc.id) {
          this.liveScBannerDismissedId = '';
        }
      },
      onPopularity: (pop: number) => {
        if (pop > 0) {
          const now: number = Date.now();
          if (this.livePopularity === 0 || (now - this.lastLivePopUpdateTs) >= 1500) {
            this.lastLivePopUpdateTs = now;
            this.livePopularity = pop;
          }
        }
      },
      onStatus: (connected: boolean, info: string) => {
        this.liveWsConnected = connected;
        this.liveWsStatus = info;
      }
    });
    this.liveWs = ws;
    void ws.connect(roomId);
  }

  private sendLiveDanmakuNow(overrideText?: string, closeCompose: boolean = false): void {
    const rid: number = this.liveRealRoomId > 0 ? this.liveRealRoomId : (this.param.roomId ?? 0);
    const msg: string = (overrideText !== undefined ? overrideText : this.liveChatDraft).trim();
    if (rid <= 0 || msg === '') {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可发送直播弹幕');
      return;
    }
    Haptics.confirm();
    const sendColor: number = this.dmSendColorDec;
    const sendMode: number = this.dmSendMode === 5 ? 5 : 1;
    void BiliUserApi.sendLiveDanmaku(rid, msg, sendColor, sendMode).then((ok: boolean) => {
      if (ok) {
        if (overrideText === undefined) {
          this.liveChatDraft = '';
        } else {
          this.dmDraft = '';
        }
        if (closeCompose) {
          this.dmSheetOpen = false;
        }
        this.liveEmoteOpen = false;
        this.liveColorBarOpen = false;
        this.lastLiveSentText = msg;
        this.lastLiveSentAtMs = Date.now();
        const selfOverlay: DanmakuItem = {
          id: 'self_live_' + Date.now(),
          progressMs: 0,
          mode: sendMode,
          fontSize: 25,
          colorHex: danmakuColorHexOf(sendColor),
          content: msg,
          weight: 10,
          senderName: '我',
          isSelf: true
        };
        this.dmHitBridge.pushLocal(selfOverlay);
        if (overrideText === undefined && !this.liveChatAutoScroll) {
          this.scrollLiveChatToBottom();
        }
        Haptics.success();
        Toast.ok('直播弹幕已发送');
      } else {
        Toast.err('发送直播弹幕失败');
      }
    });
  }

  private openFansMedalSheet(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可管理直播粉丝牌');
      return;
    }
    Haptics.tap();
    this.medalSheetOpen = true;
    void BiliUserApi.fetchMyFansMedals().then((list: FansMedalItem[]) => {
      this.fansMedals = list;
    });
  }

  private canOpenInAppMiniWindow(): boolean {
    const rid: number = this.liveRealRoomId > 0 ? this.liveRealRoomId : (this.param.roomId ?? 0);
    const epId: number = this.currentEpId > 0 ? this.currentEpId : (this.param.epId ?? 0);
    if (this.param.isLive === true) {
      return rid > 0;
    }
    if ((this.detail !== null && this.detail.isBangumi === true) || this.param.isBangumi === true) {
      return epId > 0 || (this.currentBvid !== '' && this.currentCid > 0);
    }
    return this.currentBvid !== '' && this.currentCid > 0;
  }

  private shouldAutoOpenInAppMiniWindow(): boolean {
    if (!PrefsStore.settings().autoPip) {
      return false;
    }
    if (!this.canOpenInAppMiniWindow()) {
      return false;
    }
    if (this.castState.protocol !== 'none') {
      return false;
    }
    return this.isPlaying || (this.avCtrl !== null && this.avCtrl.getState() === 'playing');
  }

  private async openInAppMiniWindow(
    silentAuto: boolean = false,
    customToast: string = '',
    clearToHome: boolean = false
  ): Promise<void> {
    if (this.openingInAppPip || this.popCommitted || this.pageDisposed || !this.canOpenInAppMiniWindow()) {
      return;
    }
    const willHeroPip: boolean = !clearToHome && this.canHeroPopToMiniWindow();
    this.openingInAppPip = true;
    this.exitingToMiniWindow = true;
    this.heroPopTargetPip = willHeroPip;
    this.popCommitted = true;
    SafeArea.stopGravityRotationWatch(this.playerOrientToken);
    if (this.avCtrl !== null) {
      this.avCtrl.setPipStateListener(null);
      void this.avCtrl.teardownStandbyPiP();
    }
    if (!silentAuto) {
      Haptics.tap();
    }
    const d: VideoDetailModel | null = this.detail;
    const rid: number = this.liveRealRoomId > 0 ? this.liveRealRoomId : (this.param.roomId ?? 0);
    const livePosNow: number = this.avCtrl !== null ? this.avCtrl.getCurrentPosMs() : 0;
    this.persistCurrentProgressNow();
    const payload: InAppPipPayload = {
      bvid: this.currentBvid,
      aid: d !== null ? d.aid : this.param.aid,
      cid: this.currentCid,
      title: d !== null ? d.title : this.param.title,
      cover: d !== null ? d.cover : this.param.cover,
      ownerName: d !== null ? d.ownerName : this.param.ownerName,
      ownerMid: d !== null ? d.ownerMid : this.param.ownerMid,
      ownerFace: d !== null ? d.ownerFace : this.param.ownerFace,
      duration: Math.floor(this.durationMs / 1000),
      startMs: this.param.isLive === true ? 0 : (livePosNow > 0 ? livePosNow : this.currentMs),
      quality: this.currentQuality,
      isLive: this.param.isLive,
      roomId: rid > 0 ? rid : this.param.roomId,
      isBangumi: d !== null ? d.isBangumi : this.param.isBangumi,
      seasonId: d !== null ? d.seasonId : this.param.seasonId,
      epId: this.currentEpId > 0 ? this.currentEpId : this.param.epId,
      videoWidth: this.videoW,
      videoHeight: this.videoH,
      is360: this.isVrVideo
    };
    this.pageActive = false;
    if (willHeroPip) {
      // 在移交 AVPlayer / 卸载页面 Surface 前同步冻结当前实时视频帧，确保一镜到底平滑收敛到小窗
      this.prepareHeroPopVisuals();
    }
    let popped: boolean = false;
    try {
      let handoffCtrl: AvPlayerController | null = null;
      if (!this.audioOnlyMode && !this.vrModeActive && this.avCtrl !== null && this.avCtrl.canSeamlessHandoff()) {
        // 零中断移交活跃播放器给应用内小窗：不静音、不暂停、不重拉流，直接热切换渲染 Surface 保持连续播放
        handoffCtrl = this.avCtrl;
        this.avCtrl = null;
        handoffCtrl.detachCallbacks();
      } else if (this.avCtrl !== null) {
        const old: AvPlayerController = this.avCtrl;
        this.avCtrl = null;
        old.silenceAndPauseNow(true, willHeroPip);
        await old.release();
      }
      InAppPipManager.open(payload, handoffCtrl, this.streamBundle, this.isHdrActive, willHeroPip);
      if (customToast !== '') {
        Toast.info(customToast);
      } else if (!silentAuto) {
        Toast.ok('已切入应用内悬浮小窗（可拖曳 / 双指缩放）');
      }
      if (!this.pageDisposed) {
        popped = true;
        if (clearToHome && this.stack.size() > 1) {
          this.stack.clear(true);
        } else {
          this.stack.pop();
        }
      }
    } finally {
      if (!popped) {
        if (willHeroPip) {
          InAppPipManager.revealFromHero();
        }
        this.openingInAppPip = false;
        this.exitingToMiniWindow = false;
        this.heroPopTargetPip = false;
        this.popCommitted = false;
        this.heroPopFrozen = false;
        this.releaseHeroPopSnap();
      }
    }
  }

  private async loadVideoSession(
    bvid: string,
    preferredCid: number,
    preferredAid: number = 0,
    forceStartZero: boolean = false,
    forceAutoPlay: boolean = false,
    overrideResumeMs: number = -1
  ): Promise<void> {
    const prevBvid: string = this.currentBvid;
    const isVideoChanged: boolean = prevBvid !== '' && bvid !== prevBvid;
    const adoptingLive: boolean = this.adoptedFromInAppPip && !isVideoChanged;
    this.adoptedFromInAppPip = false;
    this.suppressCloudResume = forceStartZero || overrideResumeMs >= 0;
    const sessionSeq: number = ++this.videoSessionSeq;
    this.clearPendingSecondaryLoads();
    this.currentBvid = bvid;
    const resolvedAidInit: number = preferredAid > 0
      ? Math.floor(preferredAid)
      : (this.detail !== null && this.detail.bvid === bvid && this.detail.aid > 0
        ? this.detail.aid
        : (bvid === this.param.bvid && this.param.aid > 0 ? Math.floor(this.param.aid) : bvToAv(bvid)));
    this.currentAid = resolvedAidInit;
    if (isVideoChanged) {
      this.currentCid = preferredCid > 0 ? preferredCid : 0;
      this.resetVrForVideoSwitch();
      this.resetCommentStateForSwitch(true);
    } else if (this.comments.length === 0) {
      this.commentsLoading = true;
    }
    if (!adoptingLive) {
      this.isBuffering = true;
      this.firstFrameReady = false;
      this.syncHdrDisplayState(false);
      this.hasPlayerDuration = false;
    }
    this.playError = '';
    this.danmakus = [];
    this.loadedDmSegments.clear();
    this.resetDanmakuLikeCache();
    this.sponsorSegments = [];
    this.activeSponsorSeg = null;
    this.subtitleTracks = [];
    this.activeSubIdx = -1;
    this.secondarySubIdx = -1;
    this.subtitleCues = [];
    this.secondarySubtitleCues = [];
    this.activeSubtitleText = '';
    this.activeSecondarySubText = '';
    this.pickedDanmaku = null;
    this.speedLockedBySlide = false;
    this.longPressLockArmed = false;
    this.resetVideoZoom(false);
    this.viewPoints = [];
    this.hasOfficialViewPoints = false;
    this.chapterRatios = [];
    this.activeChapterIdx = -1;
    this.highEnergy = null;
    this.highEnergyBars = [];
    this.resetPreviewShotState(false);
    this.onlineTotal = '';
    this.videoTags = [];
    this.aiSummary = null;
    this.aiError = '';
    if (!adoptingLive && PrefsStore.settings().speedResetPerVideo && this.playbackSpeed !== 1.0) {
      this.playbackSpeed = 1.0;
      if (this.avCtrl !== null) {
        this.avCtrl.setSpeed(1.0);
      }
    }

    // 优先复用 aboutToAppear 阶段已发出的预拉取任务，消除 Surface 等待与串行接口瀑布流
    let detail: VideoDetailModel | null = null;
    let detailTaskInFlight: Promise<VideoDetailModel | null> | null = null;
    let streamTask: Promise<PlayStreamBundle | null> | null = null;
    let mp4Task: Promise<string> | null = null;
    const cfgPre: AppSettings = PrefsStore.settings();
    const preferFastDirect: boolean = cfgPre.playerEngine === 'direct_mp4' && !this.audioOnlyMode;
    if (this.prefetchedBvid === bvid && this.prefetchedDetailTask !== null) {
      const dt: Promise<VideoDetailModel | null> = this.prefetchedDetailTask;
      const cidMatched: boolean = (this.prefetchedCid > 0 && (preferredCid <= 0 || preferredCid === this.prefetchedCid)) ||
        (preferredCid <= 0 && this.prefetchedStreamTask !== null);
      const st: Promise<PlayStreamBundle | null> | null = cidMatched ? this.prefetchedStreamTask : null;
      const mt: Promise<string> | null = cidMatched ? this.prefetchedMp4Task : null;
      this.prefetchedBvid = '';
      this.prefetchedCid = 0;
      this.prefetchedDetailTask = null;
      this.prefetchedStreamTask = null;
      this.prefetchedMp4Task = null;
      streamTask = st;
      mp4Task = mt;
      // 若 cid 已已知且流请求已在飞，先不等待 detail，直接先拿到流起播；若 cid 未知但 streamTask 已串联在飞，同样并发应用 detail
      if (streamTask !== null || mp4Task !== null) {
        detailTaskInFlight = dt;
        const fastCid: number = preferredCid > 0 ? preferredCid : this.currentCid;
        if (fastCid > 0) {
          this.currentCid = fastCid;
        }
        void dt.then((d: VideoDetailModel | null) => {
          if (d !== null && !this.pageDisposed && sessionSeq === this.videoSessionSeq && this.currentBvid === bvid) {
            this.applyLoadedDetail(d, fastCid > 0 ? fastCid : d.cid);
          }
        });
      } else {
        detail = await dt;
      }
    } else {
      // 页内切换相关视频 / 分 P / 播放列表时，优先消费手指按下瞬间或后台已预热的全局缓存任务
      const warmHit: WarmVideoEntry | null = PlayPreloadCache.take(bvid, preferredCid);
      if (warmHit !== null) {
        streamTask = warmHit.streamTask;
        mp4Task = warmHit.mp4Task;
        const fastCid: number = preferredCid > 0 ? preferredCid : (warmHit.cid > 0 ? warmHit.cid : this.currentCid);
        if (fastCid > 0) {
          this.currentCid = fastCid;
        }
        const dtWarm: Promise<VideoDetailModel | null> = warmHit.detailTask !== null
          ? warmHit.detailTask
          : BiliVideoApi.fetchDetail(bvid);
        detailTaskInFlight = dtWarm;
        void dtWarm.then((d: VideoDetailModel | null) => {
          if (d !== null && !this.pageDisposed && sessionSeq === this.videoSessionSeq && this.currentBvid === bvid) {
            this.applyLoadedDetail(d, fastCid > 0 ? fastCid : d.cid);
          }
        });
      } else if (preferredCid > 0) {
        // cid 已知时，详情与播放流完全并行拉取，拿到流瞬间立即预热首段字节
        const reqQn: number = this.currentQuality;
        streamTask = BiliVideoApi.fetchPlayUrl(bvid, preferredCid, reqQn).then((b: PlayStreamBundle | null) => {
          PlayPreloadCache.prewarmBundle(b, reqQn, true);
          return b;
        });
        if (preferFastDirect) {
          mp4Task = BiliVideoApi.fetchDirectMp4Url(bvid, preferredCid, Math.min(this.currentQuality, 64));
        }
        const dt: Promise<VideoDetailModel | null> = BiliVideoApi.fetchDetail(bvid);
        detailTaskInFlight = dt;
        this.currentCid = preferredCid;
        void dt.then((d: VideoDetailModel | null) => {
          if (d !== null && !this.pageDisposed && sessionSeq === this.videoSessionSeq && this.currentBvid === bvid) {
            this.applyLoadedDetail(d, preferredCid);
          }
        });
      } else {
        detail = await BiliVideoApi.fetchDetail(bvid);
      }
    }

    if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
      return;
    }

    if (detail !== null) {
      let targetCid: number = preferredCid > 0 ? preferredCid : detail.cid;
      if (preferredCid <= 0 && !isVideoChanged && this.param.pageIndex !== undefined && this.param.pageIndex > 1 && detail.pages.length > 0) {
        const wantPage: number = Math.floor(this.param.pageIndex);
        let matchedCid: number = 0;
        for (let pi = 0; pi < detail.pages.length; pi++) {
          if (detail.pages[pi].page === wantPage && detail.pages[pi].cid > 0) {
            matchedCid = detail.pages[pi].cid;
            break;
          }
        }
        if (matchedCid <= 0 && wantPage >= 1 && wantPage <= detail.pages.length && detail.pages[wantPage - 1].cid > 0) {
          matchedCid = detail.pages[wantPage - 1].cid;
        }
        if (matchedCid > 0) {
          targetCid = matchedCid;
        }
      }
      this.applyLoadedDetail(detail, targetCid);
    } else if (preferredCid <= 0 && this.currentCid <= 0 && streamTask === null) {
      this.switchingVideoSession = false;
      this.isBuffering = false;
      this.commentsLoading = false;
      this.playError = '获取视频详情失败，请检查网络连接';
      return;
    }

    const activeCid: number = this.currentCid;
    let resumeMs: number = 0;
    if (forceStartZero) {
      // 分 P / 选集主动切换：严格从 00:00 从头起播，绝不继承上一 P 的退出时间戳
      resumeMs = 0;
      this.sessionAppliedResumeMs = -1;
      if (!adoptingLive) {
        this.currentMs = 0;
        this.lastHeartbeatSec = 0;
        this.danmakuSeekRev += 1;
      }
    } else if (overrideResumeMs >= 0) {
      // 页内返回上一视频：按离开前的精确进度续播，不受无痕模式或心跳上报间隔限制
      resumeMs = overrideResumeMs;
      this.sessionAppliedResumeMs = resumeMs > 0 ? resumeMs : -1;
      if (!adoptingLive) {
        this.currentMs = resumeMs;
        this.lastHeartbeatSec = Math.floor(resumeMs / 1000);
        this.danmakuSeekRev += 1;
      }
    } else {
      const savedSec: number = PrefsStore.loadProgressSec(bvid, activeCid);
      const matchesInitialParam: boolean = !isVideoChanged && (this.param.bvid === '' || this.param.bvid === bvid);
      const paramStart: number = matchesInitialParam && this.param.startMs !== undefined && this.param.startMs > 0
        ? this.param.startMs
        : 0;
      const durSecEst: number = this.durationMs > 0 ? (this.durationMs / 1000) : (matchesInitialParam ? this.param.duration : 0);
      resumeMs = paramStart > 0
        ? paramStart
        : (savedSec >= 3 && (durSecEst <= 0 || savedSec < (durSecEst - 5)) ? savedSec * 1000 : 0);
      this.sessionAppliedResumeMs = resumeMs;
      if (resumeMs > 0 && !adoptingLive) {
        this.currentMs = resumeMs;
        if (paramStart > 0 && matchesInitialParam) {
          Toast.info('已从上次进度 ' + Format.durationMs(resumeMs) + ' 续播');
        }
      }
    }

    const cfg: AppSettings = PrefsStore.settings();
    if (adoptingLive) {
      this.switchingVideoSession = false;
      // 由应用内小窗无缝接管：仅补齐简介/评论/弹幕与清晰度元数据，严禁重起播打断正在连续播放的视频
      const resolvedCidAdopt: number = this.currentCid > 0 ? this.currentCid : activeCid;
      if (this.avCtrl !== null) {
        const detailMatchesA: boolean = this.detail !== null && this.detail.bvid === bvid;
        const tTitleA: string = this.resolveAvSessionTitle();
        const tAuthorA: string = detailMatchesA && this.detail !== null ? this.detail.ownerName : this.param.ownerName;
        const tCoverA: string = detailMatchesA && this.detail !== null ? this.detail.cover : this.param.cover;
        this.avCtrl.setMetadata(tTitleA, tAuthorA, tCoverA, this.durationMs);
      }
      if (this.streamBundle === null && resolvedCidAdopt > 0) {
        void BiliVideoApi.fetchPlayUrl(bvid, resolvedCidAdopt, this.currentQuality).then((s: PlayStreamBundle | null) => {
          if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && this.currentBvid === bvid && s !== null) {
            this.streamBundle = s;
          }
        });
      }
      const cmtOidAdopt: string = this.resolveCommentOid(bvid, detail !== null ? detail.aid : resolvedAidInit);
      this.scheduleSecondaryLoads(bvid, resolvedCidAdopt, cmtOidAdopt, cfg, true, sessionSeq);
      return;
    }
    const isCell: boolean = NetUtil.isCellular();
    this.dataSaverHold = false;
    this.cellularConfirmHold = false;

    // 省流量阅读模式 / 移动数据播放提醒拦截（评论、字幕与 AI 总结依然正常加载）
    if (isCell && !this.bypassNetworkHold) {
      const holdOid: string = this.resolveCommentOid(bvid, detail !== null ? detail.aid : resolvedAidInit);
      this.triggerSecondaryLoads(bvid, activeCid, holdOid, cfg, sessionSeq);
      if (cfg.dataSaverReadMode) {
        this.switchingVideoSession = false;
        this.isBuffering = false;
        this.dataSaverHold = true;
        return;
      }
      if (cfg.cellularWarn) {
        this.switchingVideoSession = false;
        this.isBuffering = false;
        this.cellularConfirmHold = true;
        return;
      }
    }

    // 最高优先级起播策略：
    // - 游客态或 <= 720P 场景：直走 C++ 原生同源 MP4 直链（零本机回环代理开销、零丢包、首帧秒开），同时后台保留 DASH 轨道用于清晰度切换；
    // - 登录 1080P/4K 场景：直走零缓冲 Keep-Alive 本机反代 DASH 流，绝不阻塞等待兜底 MP4。
    if (streamTask === null) {
      const reqQn2: number = this.currentQuality;
      streamTask = BiliVideoApi.fetchPlayUrl(bvid, activeCid, reqQn2).then((b: PlayStreamBundle | null) => {
        PlayPreloadCache.prewarmBundle(b, reqQn2, true);
        return b;
      });
    }
    if (preferFastDirect && mp4Task === null) {
      mp4Task = BiliVideoApi.fetchDirectMp4Url(bvid, activeCid, Math.min(this.currentQuality, 64));
    }

    let stream: PlayStreamBundle | null = null;
    let directMp4: string = '';
    if (preferFastDirect && mp4Task !== null) {
      // 极速路径：拿到 MP4 直链立即原生硬解起播，不等待 DASH 元数据返回；DASH 元数据随后静默补齐清晰度选项
      directMp4 = await mp4Task;
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
        return;
      }
      if (directMp4 !== '') {
        const bgStreamTask: Promise<PlayStreamBundle | null> = streamTask;
        void bgStreamTask.then((s: PlayStreamBundle | null) => {
          if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && this.currentBvid === bvid && s !== null) {
            this.streamBundle = s;
            if (s.durationMs > 0 && !this.hasPlayerDuration) {
              this.durationMs = s.durationMs;
              this.onDurationUpdated();
            }
          }
        });
      } else {
        stream = await streamTask;
        if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
          return;
        }
        this.streamBundle = stream;
      }
    } else {
      stream = await streamTask;
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
        return;
      }
      if (stream !== null && stream.durationMs > 0 && !this.hasPlayerDuration) {
        this.durationMs = stream.durationMs;
        this.onDurationUpdated();
      }
      this.streamBundle = stream;
      directMp4 = stream !== null ? stream.durlFallbackUrl : '';
      const fallbackCid: number = this.currentCid > 0 ? this.currentCid : activeCid;
      if (stream === null && fallbackCid > 0) {
        directMp4 = await BiliVideoApi.fetchDirectMp4Url(bvid, fallbackCid, 64);
        if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
          return;
        }
      }
    }

    const resolvedCidNow: number = this.currentCid > 0 ? this.currentCid : activeCid;
    let willAutoPlay: boolean = false;
    if (this.avCtrl !== null) {
      const detailMatchesNow: boolean = this.detail !== null && this.detail.bvid === bvid;
      const tTitle: string = this.resolveAvSessionTitle();
      const tAuthor: string = detailMatchesNow && this.detail !== null ? this.detail.ownerName : this.param.ownerName;
      const tCover: string = detailMatchesNow && this.detail !== null ? this.detail.cover : this.param.cover;
      const allowAutoPlay: boolean = (forceAutoPlay || (cfg.autoPlayOnEnter && (!cfg.autoPlayWifiOnly || !NetUtil.isCellular()))) && this.isPlaybackPermitted();
      willAutoPlay = allowAutoPlay;
      if (detailMatchesNow || !this.switchedInPlace) {
        this.avCtrl.setMetadata(tTitle, tAuthor, tCover, this.durationMs);
      }

      // 若开启「Story 视频自动竖屏连刷」且流元数据本身即原生竖屏，在启动 AVPlayer 前直接移交已拉取的流并切入竖屏页；
      // 折叠屏展开态 / 平板宽窗自动保留在播放页内采用「左竖屏视频 + 右简介评论」分栏排版（顶栏仍保留一键进 Story 沉浸刷入口）；
      // 从相关推荐切入或返回历史视频时保留在播放页内，避免替换路由破坏逐级返回栈。
      if (cfg.storyAutoVertical &&
        !this.appBackgrounded &&
        !this.suppressStoryAutoRedirect &&
        this.videoHistoryStack.length === 0 &&
        !this.isWideSplitViewportForPortrait() &&
        this.param.startMs === undefined &&
        stream !== null &&
        stream.dashVideos.length > 0) {
        const probeTr = stream.dashVideos[0];
        if (probeTr.width > 0 && probeTr.height > probeTr.width * 1.15) {
          let dNow: VideoDetailModel | null = this.detail;
          if (dNow === null && this.param.ownerFace === '' && detailTaskInFlight !== null) {
            const waited: VideoDetailModel | null = await Promise.race<VideoDetailModel | null>([
              detailTaskInFlight.catch(() => null),
              new Promise<VideoDetailModel | null>((resolve: (v: VideoDetailModel | null) => void) => {
                setTimeout(() => resolve(null), 220);
              })
            ]);
            if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
              return;
            }
            if (waited !== null) {
              dNow = waited;
              this.detail = waited;
            } else if (this.detail !== null) {
              dNow = this.detail;
            }
          }
          const singleCard: VideoCardItem = {
            id: 'story_' + bvid, bvid: bvid, aid: dNow !== null ? dNow.aid : this.param.aid, cid: resolvedCidNow,
            title: tTitle, cover: tCover,
            ownerName: (dNow !== null && dNow.ownerName !== '') ? dNow.ownerName : tAuthor,
            ownerMid: (dNow !== null && dNow.ownerMid > 0) ? dNow.ownerMid : this.param.ownerMid,
            ownerFace: (dNow !== null && dNow.ownerFace !== '') ? dNow.ownerFace : this.param.ownerFace,
            viewCount: (dNow !== null && dNow.viewCount > 0) ? dNow.viewCount : (this.param.viewCount ?? 0),
            danmakuCount: dNow !== null ? dNow.danmakuCount : 0,
            likeCount: dNow !== null ? dNow.likeCount : 0,
            duration: (dNow !== null && dNow.duration > 0) ? dNow.duration : this.param.duration,
            pubdate: dNow !== null ? dNow.pubdate : 0,
            tname: dNow !== null ? dNow.tname : '',
            badgeText: '竖屏', isLive: false, roomId: 0, progressSec: 0,
            width: probeTr.width, height: probeTr.height
          };
          PlayPreloadCache.putReady(bvid, resolvedCidNow, this.currentQuality, dNow, stream, dNow === null ? detailTaskInFlight : null);
          if (this.avCtrl !== null) {
            const oldCtrl: AvPlayerController = this.avCtrl;
            this.avCtrl = null;
            oldCtrl.silenceAndPauseNow(true);
            await oldCtrl.release();
          }
          const sp: StoryRouteParam = { initialItems: [singleCard], startIndex: 0 };
          this.stack.replacePathByName('story', sp);
          return;
        }
      }

      this.switchingVideoSession = false;
      this.isBuffering = true;
      if (preferFastDirect && directMp4 !== '') {
        if (this.currentQuality > 64) {
          this.currentQuality = 64;
        }
        await this.avCtrl.loadDirectUrl(directMp4, resumeMs, allowAutoPlay);
      } else if (stream !== null) {
        const fallbackQn: number = Math.min(this.currentQuality, 64);
        const mp4Resolver = (): Promise<string> => BiliVideoApi.fetchDirectMp4Url(bvid, resolvedCidNow, fallbackQn);
        const picked = await this.avCtrl.playBundle(
          stream,
          this.currentQuality,
          directMp4,
          resumeMs,
          allowAutoPlay,
          this.audioOnlyMode,
          false,
          true,
          mp4Resolver
        );
        if (picked !== null && sessionSeq === this.videoSessionSeq && !this.audioOnlyMode && picked.id > 0 && picked.id < 30000) {
          this.currentQuality = picked.id;
        }
      } else if (directMp4 !== '') {
        await this.avCtrl.loadDirectUrl(directMp4, resumeMs, allowAutoPlay);
      } else {
        this.isBuffering = false;
        this.playError = '未能解析到可播放地址';
      }
    }

    if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || this.currentBvid !== bvid) {
      return;
    }

    // 延后至首帧渲染完成后再释放推荐/评论/弹幕/标签/空降助手等 8+ 路并发请求，确保 100% 带宽与主线程留给视频首帧
    const cmtOid: string = this.resolveCommentOid(bvid, detail !== null ? detail.aid : resolvedAidInit);
    this.scheduleSecondaryLoads(
      bvid,
      resolvedCidNow,
      cmtOid,
      cfg,
      !willAutoPlay || this.playError !== '' || this.activeTab === 'comments',
      sessionSeq
    );
  }

  private applyLoadedDetail(detail: VideoDetailModel, resolvedCid: number): void {
    this.detail = detail;
    if (detail.isBangumi === true || detail.ownerMid <= 0) {
      this.clearOwnerCardStats();
    } else {
      this.requestOwnerCardStats(detail.ownerMid);
    }
    if (detail.aid > 0) {
      this.currentAid = detail.aid;
    }
    this.reconcileCommentsUpOwner();
    this.likeCount = detail.likeCount;
    if (resolvedCid > 0) {
      this.currentCid = resolvedCid;
    } else if (detail.cid > 0) {
      this.currentCid = detail.cid;
    }
    let partDurSec: number = 0;
    for (let i = 0; i < detail.pages.length; i++) {
      if (detail.pages[i].cid === this.currentCid && detail.pages[i].duration > 0) {
        partDurSec = detail.pages[i].duration;
        break;
      }
    }
    const effectiveDurSec: number = partDurSec > 0 ? partDurSec : detail.duration;
    if (effectiveDurSec > 0 && (!this.hasPlayerDuration || this.durationMs <= 0)) {
      this.durationMs = effectiveDurSec * 1000;
      this.onDurationUpdated();
    }
    if (detail.width !== undefined && detail.width > 0 && detail.height !== undefined && detail.height > 0) {
      this.updateVideoDimensions(detail.width, detail.height);
    }
    this.tryApplyDescChaptersFallback();
    if (detail.is360 === true) {
      this.notifyDetectedVrVideo(detail.bvid);
    }
    if (this.avCtrl !== null && this.param.isLive !== true) {
      this.avCtrl.setMetadata(this.resolveAvSessionTitle(), detail.ownerName, detail.cover, this.durationMs);
    }
    if (!PrefsStore.settings().incognitoMode) {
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
    }
    // 兜底：若次要加载已派发但当时缺少有效 aid/cid，拿到详情真实 aid/cid 后自动补刷评论区与进度条预览快照
    if (detail.bvid === this.currentBvid &&
      this.secondaryDispatchedSessionSeq === this.videoSessionSeq) {
      if (detail.aid > 0) {
        const detailOid: string = String(detail.aid);
        if (this.loadedCommentOid !== detailOid && this.loadingCommentOid !== detailOid) {
          void this.loadVideoComments(detailOid, this.commentSortMode, this.videoSessionSeq);
        }
      }
      if (this.currentCid > 0 && this.videoShot === null) {
        this.requestVideoShotMeta(detail.bvid, this.currentCid, this.videoSessionSeq);
      }
    }
  }

  private handleRelatedNotInterested(item: VideoCardItem, reason: VideoNotInterestedReason): void {
    const msg: string = applyVideoNotInterested(item, reason);
    this.related = filterListAfterNotInterested(this.related, item, reason);
    Haptics.soft();
    Toast.ok(msg);
  }

  private handleRelatedBlockUp(item: VideoCardItem): void {
    if (item.ownerMid <= 0) {
      return;
    }
    PrefsStore.addLocalBlockedUp(item.ownerMid, item.ownerName);
    HomeRcmdCache.removeByOwnerMid(item.ownerMid);
    this.related = this.related.filter((v: VideoCardItem) => v.ownerMid !== item.ownerMid);
    Toast.ok('已加入本地无限黑名单：「' + item.ownerName + '」');
  }

  private triggerSecondaryLoads(
    bvid: string,
    activeCid: number,
    cmtOid: string,
    cfg: AppSettings,
    sessionSeq: number
  ): void {
    if (this.pageDisposed || sessionSeq !== this.videoSessionSeq) {
      return;
    }
    this.secondaryDispatchedSessionSeq = sessionSeq;
    if (this.restoredRelatedBvid === bvid && this.related.length > 0) {
      this.restoredRelatedBvid = '';
    } else {
      this.restoredRelatedBvid = '';
      void BiliVideoApi.fetchRelated(bvid).then((list: VideoCardItem[]) => {
        if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && this.currentBvid === bvid) {
          this.related = list;
        }
      });
    }
    const resolvedOid: string = this.resolveCommentOid(bvid, /^\d+$/.test(cmtOid) ? Number(cmtOid) : 0);
    if (resolvedOid === '' || resolvedOid !== this.loadedCommentOid || this.comments.length === 0) {
      if (resolvedOid === '' || resolvedOid !== this.loadingCommentOid) {
        void this.loadVideoComments(resolvedOid, this.commentSortMode, sessionSeq);
      }
    } else {
      this.commentsLoading = false;
    }
    const aidForMeta: number = this.currentAid > 0 && this.currentBvid === bvid
      ? this.currentAid
      : (this.detail !== null && this.detail.bvid === bvid && this.detail.aid > 0
        ? this.detail.aid
        : (bvid === this.param.bvid ? this.param.aid : 0));
    void this.loadAuxiliaryMeta(bvid, activeCid, aidForMeta);
    if (this.activeTab === 'ai' && cfg.aiSummaryOn && this.aiSummary === null) {
      void this.loadAiSummary();
    }
    if (this.danmakuOn || cfg.danmakuHighEnergyMode === 'gaussian' ||
      (cfg.danmakuHighEnergyMode === 'auto' && cfg.danmakuGaussianCurve)) {
      void this.loadDanmakuSegment(activeCid, 1);
    }
    if (cfg.sponsorBlockOn) {
      void SponsorBlockApi.fetchSegments(bvid, activeCid, cfg.sponsorActions).then((segs: SponsorSegment[]) => {
        if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && this.currentBvid === bvid) {
          this.sponsorSegments = segs;
        }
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
      this.tryBuildLocalHighEnergy();
    }
  }

  private onProgressTick(ms: number): void {
    const sec: number = ms / 1000;
    this.syncSubtitleAtMs(ms);
    if (this.viewPoints.length > 0 && !this.isDraggingSlider) {
      this.syncActiveChapterIndex(ms);
    }
    // 动态预加载下一段 6 分钟弹幕分片（仅开启弹幕时拉取，避免关闭弹幕时白白消耗主线程解析 protobuf）
    if (this.danmakuOn && this.currentCid > 0) {
      const segIdx: number = Math.floor(sec / 360) + 1;
      if (!this.loadedDmSegments.has(segIdx)) {
        void this.loadDanmakuSegment(this.currentCid, segIdx);
      }
    }

    // 每 12 秒保存一次断点进度并上报云端心跳（无痕模式下静默跳过）
    if (Math.abs(sec - this.lastHeartbeatSec) >= 12) {
      this.lastHeartbeatSec = sec;
      if (this.currentBvid !== '' && !PrefsStore.settings().incognitoMode) {
        PrefsStore.saveProgressSec(this.currentBvid, sec, this.currentCid);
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

  private seekAndSync(targetMs: number, fromUserSeek: boolean = false): void {
    let destMs: number = targetMs;
    const cfg: AppSettings = PrefsStore.settings();
    if (fromUserSeek && cfg.sponsorBlockOn && cfg.sponsorSeekAutoSkip && this.sponsorSegments.length > 0) {
      const targetSec: number = destMs / 1000;
      for (let i = 0; i < this.sponsorSegments.length; i++) {
        const s: SponsorSegment = this.sponsorSegments[i];
        const act: string = cfg.sponsorActions[s.category] ?? 'manual';
        if (act === 'auto' && targetSec >= s.startSec && targetSec < s.endSec - 0.8) {
          s.skipped = true;
          destMs = s.endSec * 1000;
          Haptics.soft();
          Toast.info('拖入空降片段，已自动跳过：' + s.label);
          break;
        }
      }
    }
    const clamped: number = Math.max(0, Math.min(this.durationMs > 0 ? this.durationMs : destMs, destMs));
    this.currentMs = clamped;
    this.syncActiveChapterIndex(clamped);
    this.danmakuSeekRev += 1;
    if (this.avCtrl !== null) {
      this.avCtrl.seekTo(clamped);
    }
  }

  private scrollIntroToTop(): void {
    try {
      this.introScroller.scrollEdge(Edge.Top);
    } catch (_e) {
    }
    this.introScrolled = false;
  }

  private captureCurrentVideoHistoryEntry(overridePlaylistIdx?: number): PlayerHistoryEntry | null {
    if (this.param.isLive === true) {
      return null;
    }
    const d: VideoDetailModel | null = this.detail;
    const isBangumi: boolean = (d !== null && d.isBangumi === true) ||
      (d === null && this.param.isBangumi === true && !this.switchedInPlace);
    const seasonId: number = d !== null && d.seasonId !== undefined ? d.seasonId : (this.param.seasonId ?? 0);
    const epId: number = this.currentEpId > 0 ? this.currentEpId : (this.param.epId ?? 0);
    if (this.currentBvid === '' && !(isBangumi && (seasonId > 0 || epId > 0))) {
      return null;
    }
    const durationSec: number = this.durationMs > 0
      ? Math.floor(this.durationMs / 1000)
      : (d !== null && d.duration > 0 ? d.duration : this.param.duration);
    const livePos: number = this.avCtrl !== null ? this.avCtrl.getCurrentPosMs() : 0;
    const bestMs: number = Math.max(this.currentMs, livePos);
    const durMs: number = this.durationMs > 0 ? this.durationMs : (durationSec * 1000);
    // 接近播完（距片尾 5 秒内）返回时从头起播，避免回退后瞬间触发播完自动连播
    const savedResumeMs: number = (bestMs >= 2000 && (durMs <= 0 || bestMs < durMs - 5000)) ? bestMs : 0;
    const detailSnap: VideoDetailModel | null = (d !== null && (d.bvid === this.currentBvid || isBangumi)) ? d : null;
    return {
      bvid: this.currentBvid,
      aid: this.currentAid > 0 ? this.currentAid : (d !== null ? d.aid : this.param.aid),
      cid: this.currentCid > 0 ? this.currentCid : (d !== null ? d.cid : this.param.cid),
      title: d !== null && d.title !== '' ? d.title : this.param.title,
      cover: d !== null && d.cover !== '' ? d.cover : this.param.cover,
      ownerName: d !== null && d.ownerName !== '' ? d.ownerName : this.param.ownerName,
      ownerMid: d !== null && d.ownerMid > 0 ? d.ownerMid : this.param.ownerMid,
      ownerFace: d !== null && d.ownerFace !== '' ? d.ownerFace : this.param.ownerFace,
      duration: durationSec,
      viewCount: d !== null ? d.viewCount : (this.param.viewCount ?? 0),
      danmakuCount: d !== null ? d.danmakuCount : 0,
      likeCount: this.likeCount > 0 ? this.likeCount : (d !== null ? d.likeCount : 0),
      pubdate: d !== null ? d.pubdate : 0,
      tname: d !== null ? d.tname : '',
      resumeMs: savedResumeMs,
      videoWidth: this.videoW,
      videoHeight: this.videoH,
      is360: this.isVrVideo,
      isBangumi: isBangumi,
      seasonId: seasonId,
      epId: epId,
      playlistIdx: overridePlaylistIdx !== undefined ? overridePlaylistIdx : this.playlistIdx,
      activeTab: this.activeTab,
      wasRootVideo: !this.switchedInPlace,
      detailSnapshot: detailSnap,
      relatedSnapshot: this.related.slice()
    };
  }

  private pushVideoHistoryEntry(entry: PlayerHistoryEntry | null): void {
    if (entry === null) {
      return;
    }
    if (this.videoHistoryStack.length >= MAX_VIDEO_HISTORY_DEPTH) {
      this.videoHistoryStack.shift();
    }
    this.videoHistoryStack.push(entry);
    this.videoHistoryDepth = this.videoHistoryStack.length;
  }

  private buildStubDetailForCard(item: VideoCardItem, targetBvid: string): VideoDetailModel {
    return {
      bvid: targetBvid,
      aid: item.aid > 0 ? Math.floor(item.aid) : bvToAv(targetBvid),
      cid: item.cid,
      title: item.title,
      desc: '',
      cover: item.cover,
      duration: item.duration,
      pubdate: item.pubdate,
      tname: item.tname,
      ownerMid: item.ownerMid,
      ownerName: item.ownerName,
      ownerFace: item.ownerFace,
      viewCount: item.viewCount,
      danmakuCount: item.danmakuCount,
      replyCount: 0,
      favoriteCount: 0,
      coinCount: 0,
      shareCount: 0,
      likeCount: item.likeCount,
      pages: [],
      width: item.width,
      height: item.height,
      is360: item.is360
    };
  }

  private buildStubDetailForHistory(entry: PlayerHistoryEntry): VideoDetailModel {
    if (entry.detailSnapshot !== null) {
      return entry.detailSnapshot;
    }
    return {
      bvid: entry.bvid,
      aid: entry.aid,
      cid: entry.cid,
      title: entry.title,
      desc: '',
      cover: entry.cover,
      duration: entry.duration,
      pubdate: entry.pubdate,
      tname: entry.tname,
      ownerMid: entry.ownerMid,
      ownerName: entry.ownerName,
      ownerFace: entry.ownerFace,
      viewCount: entry.viewCount,
      danmakuCount: entry.danmakuCount,
      replyCount: 0,
      favoriteCount: 0,
      coinCount: 0,
      shareCount: 0,
      likeCount: entry.likeCount,
      pages: [],
      width: entry.videoWidth,
      height: entry.videoHeight,
      isBangumi: entry.isBangumi,
      seasonId: entry.seasonId > 0 ? entry.seasonId : undefined,
      is360: entry.is360
    };
  }

  private popVideoHistory(): boolean {
    if (this.videoHistoryStack.length === 0) {
      return false;
    }
    const entry: PlayerHistoryEntry | undefined = this.videoHistoryStack.pop();
    this.videoHistoryDepth = this.videoHistoryStack.length;
    if (entry === undefined) {
      return false;
    }
    this.persistCurrentProgressNow();
    this.switchingVideoSession = true;
    this.isPlaying = false;
    this.isBuffering = true;
    this.firstFrameReady = false;
    if (this.avCtrl !== null) {
      this.avCtrl.pause();
    }
    HeroTransition.clearPendingPlayerSource();
    this.switchedInPlace = !entry.wasRootVideo;
    this.suppressStoryAutoRedirect = true;
    this.playlistIdx = entry.playlistIdx;
    this.currentEpId = entry.epId;
    if (entry.videoWidth > 0 && entry.videoHeight > 0) {
      this.videoW = entry.videoWidth;
      this.videoH = entry.videoHeight;
    }
    this.liked = false;
    this.coined = false;
    this.faved = false;
    this.descExpanded = PrefsStore.settings().defaultExpandDesc;
    this.detail = this.buildStubDetailForHistory(entry);
    this.likeCount = entry.detailSnapshot !== null ? entry.detailSnapshot.likeCount : entry.likeCount;
    if (entry.isBangumi) {
      this.clearOwnerCardStats();
    } else if (entry.ownerMid > 0 && entry.ownerMid !== this.ownerStatsMid) {
      this.requestOwnerCardStats(entry.ownerMid);
    } else if (entry.ownerMid <= 0) {
      this.clearOwnerCardStats();
    }
    this.currentQuality = this.resolvePreferredSessionQuality();
    this.hasPlayerDuration = false;
    this.durationMs = entry.duration > 0 ? entry.duration * 1000 : 0;
    this.currentMs = entry.resumeMs > 0 ? entry.resumeMs : 0;
    this.lastHeartbeatSec = Math.floor(this.currentMs / 1000);
    this.danmakuSeekRev += 1;
    if (entry.relatedSnapshot.length > 0) {
      this.related = entry.relatedSnapshot.slice();
      this.restoredRelatedBvid = entry.bvid;
    } else {
      this.related = [];
      this.restoredRelatedBvid = '';
    }
    this.controlsVisible = true;
    this.scheduleAutoHideControls();
    this.scrollIntroToTop();
    if (entry.isBangumi && (entry.seasonId > 0 || entry.epId > 0)) {
      void this.loadBangumiSession(entry.seasonId, entry.epId, entry.aid);
    } else {
      void this.loadVideoSession(entry.bvid, entry.cid, entry.aid, false, false, entry.resumeMs);
    }
    this.selectPanelTab(entry.activeTab, false);
    return true;
  }

  private switchToVideo(
    item: VideoCardItem,
    keepTab: boolean = false,
    pushHistory: boolean = true,
    forceAutoPlay: boolean = false,
    prevPlaylistIdx?: number
  ): void {
    const targetBvid: string = item.bvid !== '' ? item.bvid : (item.aid > 0 ? avToBv(item.aid) : '');
    if (targetBvid === '') {
      return;
    }
    const isSameVideo: boolean = targetBvid === this.currentBvid && (item.cid <= 0 || item.cid === this.currentCid);
    if (pushHistory && !isSameVideo) {
      this.pushVideoHistoryEntry(this.captureCurrentVideoHistoryEntry(prevPlaylistIdx));
      if (this.currentBvid !== '' && this.currentBvid !== targetBvid) {
        const snap: VideoCardItem | null = this.buildCurrentHistoryCard();
        if (snap !== null) {
          this.playedVideoHistory.push(snap);
          if (this.playedVideoHistory.length > 30) {
            this.playedVideoHistory.shift();
          }
        }
      }
    }
    this.persistCurrentProgressNow();
    this.switchingVideoSession = true;
    this.isPlaying = false;
    this.isBuffering = true;
    this.firstFrameReady = false;
    if (this.avCtrl !== null) {
      this.avCtrl.pause();
    }
    this.switchedInPlace = true;
    this.suppressStoryAutoRedirect = true;
    this.pendingCommentJump = null;
    this.highlightMainRpid = '';
    this.highlightSubRpid = '';
    this.subForceShowRoot = false;
    HeroTransition.clearPendingPlayerSource();
    if (item.width !== undefined && item.width > 0 && item.height !== undefined && item.height > 0) {
      this.updateVideoDimensions(item.width, item.height);
    } else {
      this.updateVideoDimensions(16, 9);
    }
    this.liked = false;
    this.coined = false;
    this.faved = false;
    this.descExpanded = PrefsStore.settings().defaultExpandDesc;
    this.currentEpId = 0;
    this.detail = this.buildStubDetailForCard(item, targetBvid);
    this.likeCount = item.likeCount;
    this.related = [];
    this.restoredRelatedBvid = '';
    if (item.ownerMid > 0 && item.ownerMid !== this.ownerStatsMid) {
      this.requestOwnerCardStats(item.ownerMid);
    } else if (item.ownerMid <= 0) {
      this.clearOwnerCardStats();
    }
    this.currentQuality = this.resolvePreferredSessionQuality();
    this.hasPlayerDuration = false;
    this.durationMs = item.duration > 0 ? item.duration * 1000 : 0;
    this.currentMs = 0;
    this.lastHeartbeatSec = 0;
    this.danmakuSeekRev += 1;
    this.controlsVisible = true;
    this.scheduleAutoHideControls();
    this.scrollIntroToTop();
    if (this.avCtrl !== null) {
      this.avCtrl.setMetadata(item.title, item.ownerName, item.cover, this.durationMs);
    }
    if (!keepTab) {
      this.selectPanelTab('intro', false);
    }
    void this.loadVideoSession(targetBvid, item.cid, item.aid, false, forceAutoPlay);
  }

  private switchPart(part: VideoPagePart, forceAutoPlay: boolean = false): void {
    if (part.cid === this.currentCid) {
      return;
    }
    // 切换分 P 前先按当前 cid 持久化上一 P 进度，新分 P 强制从 00:00 从头起播
    this.persistCurrentProgressNow();
    Haptics.tick();
    this.hasPlayerDuration = false;
    this.currentMs = 0;
    this.lastHeartbeatSec = 0;
    this.danmakuSeekRev += 1;
    this.durationMs = part.duration > 0 ? part.duration * 1000 : 0;
    void this.loadVideoSession(this.currentBvid, part.cid, this.currentAid, true, forceAutoPlay);
  }

  private async switchQuality(qn: number): Promise<void> {
    this.qualitySheetOpen = false;
    const forceResync: boolean = qn === this.currentQuality;
    if (forceResync && this.avCtrl !== null && this.avCtrl.isActualResolutionMatched(qn) &&
      !this.isBuffering && this.playError === '') {
      return;
    }
    Haptics.tick();
    const switchSeq: number = ++this.qualitySwitchSeq;
    const sessionSeq: number = this.videoSessionSeq;
    this.currentQuality = qn;
    this.playError = '';
    this.isBuffering = true;

    const isBangumi: boolean = (this.detail !== null && this.detail.isBangumi === true) || this.param.isBangumi === true;
    if (forceResync) {
      LocalMpdServer.shared().recycleMediaSession();
    }
    let stream: PlayStreamBundle | null = forceResync ? null : this.streamBundle;
    let hasTrack: boolean = false;
    if (stream !== null) {
      for (let i = 0; i < stream.dashVideos.length; i++) {
        if (stream.dashVideos[i].id === qn) {
          hasTrack = true;
          break;
        }
      }
    }
    if (!hasTrack) {
      if (isBangumi && (this.currentEpId > 0 || this.currentCid > 0)) {
        stream = await BiliVideoApi.fetchBangumiPlayUrl(this.currentEpId, this.currentCid, qn);
      } else {
        stream = await BiliVideoApi.fetchPlayUrl(this.currentBvid, this.currentCid, qn);
      }
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || switchSeq !== this.qualitySwitchSeq) {
        return;
      }
      if (stream !== null) {
        this.streamBundle = stream;
      }
    }
    if (stream === null || this.avCtrl === null) {
      if (!this.pageDisposed && sessionSeq === this.videoSessionSeq && switchSeq === this.qualitySwitchSeq) {
        this.isBuffering = false;
        Toast.err('切换清晰度失败，请稍后重试');
      }
      return;
    }
    const livePos: number = this.avCtrl.getCurrentPosMs();
    const pos: number = livePos > 0 ? livePos : this.currentMs;
    const bvidNow: string = this.currentBvid;
    const cidNow: number = this.currentCid;
    const fallbackQn: number = Math.min(qn, 64);
    const mp4Resolver = (!isBangumi && bvidNow !== '' && cidNow > 0)
      ? (): Promise<string> => BiliVideoApi.fetchDirectMp4Url(bvidNow, cidNow, fallbackQn)
      : undefined;
    // 采用单轨精确清晰度 + 热池干净重建（forceRebuild=true），确保 1080P 立即生效且彻底规避 SwitchMode.SMOOTH 低清滞留与 reset 残留卡顿
    const picked = await this.avCtrl.playBundle(
      stream,
      qn,
      stream.durlFallbackUrl,
      pos,
      true,
      this.audioOnlyMode,
      false,
      false,
      mp4Resolver,
      true,
      true
    );
    if (this.pageDisposed || sessionSeq !== this.videoSessionSeq || switchSeq !== this.qualitySwitchSeq) {
      return;
    }
    if (picked !== null && !this.audioOnlyMode && picked.id > 0 && picked.id < 30000) {
      this.currentQuality = picked.id;
      if (picked.id === qn) {
        if (isHdrQuality(qn) && !SafeArea.isDisplayHdrSupported()) {
          Toast.ok('已切换至 ' + qualityLabelOf(qn) + '（当前屏幕以 SDR 映射显示）');
        } else {
          Toast.ok('已切换至 ' + qualityLabelOf(qn));
        }
      } else {
        Toast.info('当前账号或片源暂不支持 ' + qualityLabelOf(qn) + '，当前为 ' + qualityLabelOf(picked.id));
      }
    } else {
      Toast.ok('已切换至 ' + qualityLabelOf(qn));
    }
  }

  private applySpeed(sp: number): void {
    this.speedSheetOpen = false;
    this.speedLockedBySlide = false;
    this.speedBeforeBoost = sp;
    this.playbackSpeed = sp;
    Haptics.tick();
    if (this.avCtrl !== null) {
      this.avCtrl.setSpeed(sp);
    }
    Toast.info('倍速 ' + sp + 'x');
  }

  private resolveAutoRotateMode(cfg: AppSettings): string {
    if (!cfg.autoRotatePlayer) {
      return 'off';
    }
    return cfg.autoRotateIgnoreSysLock ? 'gravity' : 'system';
  }

  private autoRotateModeLabel(mode: string): string {
    if (mode === 'off') {
      return '关闭';
    }
    if (mode === 'gravity') {
      return '重力感应（无视系统锁）';
    }
    return '跟随系统旋转';
  }

  private setAutoRotateMode(mode: string): void {
    Haptics.tick();
    const cfg: AppSettings = PrefsStore.settings();
    if (mode === 'off') {
      cfg.autoRotatePlayer = false;
    } else if (mode === 'gravity') {
      cfg.autoRotatePlayer = true;
      cfg.autoRotateIgnoreSysLock = true;
    } else {
      cfg.autoRotatePlayer = true;
      cfg.autoRotateIgnoreSysLock = false;
    }
    this.autoRotateMode = this.resolveAutoRotateMode(cfg);
    this.gravitySuppressedTarget = '';
    PrefsStore.saveSettings(cfg);
    void SafeArea.syncPlayerAutoRotatePolicy(cfg.autoRotatePlayer, this.isFullscreen, this.isPortraitVideo());
    this.syncGravitySensorWatch();
    Toast.info('横屏自动全屏：' + this.autoRotateModeLabel(this.autoRotateMode));
  }

  private toggleAutoRotateLargeScreenFs(): void {
    Haptics.tick();
    const cfg: AppSettings = PrefsStore.settings();
    cfg.autoRotateLargeScreenFullscreen = !cfg.autoRotateLargeScreenFullscreen;
    if (cfg.autoRotateLargeScreenFullscreen && !cfg.autoRotatePlayer) {
      cfg.autoRotatePlayer = true;
    }
    this.autoRotateMode = this.resolveAutoRotateMode(cfg);
    this.autoRotateLargeScreenFs = cfg.autoRotateLargeScreenFullscreen;
    this.gravitySuppressedTarget = '';
    PrefsStore.saveSettings(cfg);
    this.syncGravitySensorWatch();
    Toast.info(cfg.autoRotateLargeScreenFullscreen
      ? '大屏/折叠屏展开态：横置旋转自动全屏已开启'
      : '大屏/折叠屏展开态：已恢复横屏左右分栏');
  }

  private toggleAutoRotateReturnComments(): void {
    Haptics.tick();
    const cfg: AppSettings = PrefsStore.settings();
    cfg.autoRotateReturnComments = !cfg.autoRotateReturnComments;
    this.autoRotateReturnComments = cfg.autoRotateReturnComments;
    PrefsStore.saveSettings(cfg);
    Toast.info(cfg.autoRotateReturnComments
      ? '旋转退出全屏将自动切至评论区'
      : '旋转退出全屏将保留原详情页签');
  }

  private hasPanelTab(id: string): boolean {
    for (let i = 0; i < this.panelTabs.length; i++) {
      if (this.panelTabs[i].id === id) {
        return true;
      }
    }
    return false;
  }

  private updateVideoDimensions(w: number, h: number): void {
    if (w <= 0 || h <= 0) {
      return;
    }
    const wasPortrait: boolean = this.isPortraitVideo();
    this.videoW = w;
    this.videoH = h;
    if (this.avCtrl !== null) {
      this.avCtrl.syncPipContentSize(w, h);
    }
    const nowPortrait: boolean = this.isPortraitVideo();
    if (wasPortrait !== nowPortrait && this.pageActive && !this.pageDisposed && !this.popCommitted) {
      const cfg: AppSettings = PrefsStore.settings();
      void SafeArea.syncPlayerAutoRotatePolicy(cfg.autoRotatePlayer, this.isFullscreen, nowPortrait);
      this.syncGravitySensorWatch();
    }
  }

  private canAutoRotateFullscreen(): boolean {
    const cfg: AppSettings = PrefsStore.settings();
    if (!cfg.autoRotatePlayer || this.isPortraitVideo() || SafeArea.isCurrentMultiWindow()) {
      return false;
    }
    if (SafeArea.isLargeScreenFormFactor() && !cfg.autoRotateLargeScreenFullscreen) {
      return false;
    }
    return true;
  }

  private hasBlockingModalForAutoRotate(): boolean {
    const openImg: string | undefined = AppStorage.get<string>('bigImg');
    if (openImg !== undefined && openImg !== '') {
      return true;
    }
    return this.commentComposeOpen ||
      this.subSheetOpen ||
      this.noteSheetOpen ||
      this.moreSheetOpen ||
      this.dmSheetOpen ||
      this.dmSettingsSheetOpen ||
      this.castSheetOpen ||
      this.downloadSheetOpen ||
      this.qualitySheetOpen ||
      this.speedSheetOpen ||
      this.episodeSheetOpen ||
      this.favSheetOpen ||
      this.medalSheetOpen;
  }

  private syncGravitySensorWatch(): void {
    const cfg: AppSettings = PrefsStore.settings();
    const shouldWatch: boolean = this.pageActive &&
      !this.pageDisposed &&
      !this.appBackgrounded &&
      !this.enteringPip &&
      !this.openingInAppPip &&
      !this.popCommitted &&
      cfg.autoRotateIgnoreSysLock &&
      this.canAutoRotateFullscreen();
    if (shouldWatch) {
      SafeArea.startGravityRotationWatch(this.playerOrientToken, (orient: DeviceGravityOrient) => {
        this.handleGravityOrientation(orient);
      });
    } else {
      SafeArea.stopGravityRotationWatch(this.playerOrientToken);
    }
  }

  private handleGravityOrientation(orient: DeviceGravityOrient): void {
    if (!this.pageActive || this.pageDisposed || this.appBackgrounded ||
      this.enteringPip || this.openingInAppPip || this.popCommitted) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (!cfg.autoRotateIgnoreSysLock || !this.canAutoRotateFullscreen()) {
      SafeArea.stopGravityRotationWatch(this.playerOrientToken);
      return;
    }
    const now: number = Date.now();
    if (now < this.foldTransitionSuppressUntil || now < this.autoRotateSuppressUntil) {
      return;
    }
    const isPhysLandscape: boolean = orient === 'landscape' || orient === 'landscape_inverted';
    if (this.gravitySuppressedTarget !== '') {
      if ((this.gravitySuppressedTarget === 'landscape' && isPhysLandscape) ||
        (this.gravitySuppressedTarget === 'portrait' && !isPhysLandscape)) {
        return;
      }
      this.gravitySuppressedTarget = '';
    }
    if (this.hasBlockingModalForAutoRotate()) {
      return;
    }
    if (isPhysLandscape) {
      const inverted: boolean = orient === 'landscape_inverted';
      if (!this.isFullscreen) {
        this.applyFullscreenState(true, true, true, inverted);
      } else if (!this.screenLocked && !this.isPortraitFullscreen() && SafeArea.isSystemRotationLocked()) {
        void SafeArea.setLandscapeSide(inverted, cfg.autoRotateLargeScreenFullscreen);
      }
    } else {
      if (this.isFullscreen && !this.screenLocked && !this.isPortraitFullscreen()) {
        this.applyFullscreenState(false, true, true, false);
      }
    }
  }

  private onFoldChange(): void {
    if (!this.pageActive || this.pageDisposed || this.enteringPip || this.openingInAppPip || this.popCommitted) {
      return;
    }
    this.reconcileFoldOrientation(false);
  }

  private reconcileFoldOrientation(fromLifecycle: boolean): void {
    const nowLarge: boolean = SafeArea.isLargeScreenFormFactor();
    const nowMode: number = AppStorage.get<number>('foldDisplayMode') ?? 0;
    const nowFold: string = AppStorage.get<string>('foldState') ?? 'folded';
    const largeChanged: boolean = nowLarge !== this.lastLargeScreen;
    const modeChanged: boolean = nowMode > 0 && this.lastFoldDisplayMode > 0 && nowMode !== this.lastFoldDisplayMode;
    const foldChanged: boolean = nowFold !== this.lastFoldState;

    this.lastLargeScreen = nowLarge;
    if (nowMode > 0) {
      this.lastFoldDisplayMode = nowMode;
    }
    this.lastFoldState = nowFold;

    const shouldFlushDeferred: boolean = this.pendingFoldModeReconcile && (nowLarge || nowFold === 'expanded' || nowFold === 'folded');
    if (!largeChanged && !modeChanged && !foldChanged && !shouldFlushDeferred) {
      return;
    }

    // 折叠屏开合过渡期间屏蔽自动旋转进退全屏误判，并同步最新窗口横竖态基线
    if (!fromLifecycle) {
      this.foldTransitionSuppressUntil = Date.now() + 1000;
    }
    if (this.winWidthVp > 0 && this.winHeightVp > 0) {
      this.lastWinLandscape = this.winWidthVp > this.winHeightVp;
    }

    if (!largeChanged && !modeChanged && !shouldFlushDeferred) {
      return;
    }

    // 切入内屏全屏显示模式（FOLD_DISPLAY_MODE_FULL=1）瞬间若窗口尺寸尚未完成切换（如 PXM 外屏->内屏首帧），
    // 暂缓至紧随其后的 windowSizeChange 或展开完成态统一校正，避免在旧外屏尺寸上误走小屏分支
    if (modeChanged && !largeChanged && nowMode === 1 && !nowLarge && nowFold !== 'expanded') {
      this.pendingFoldModeReconcile = true;
      return;
    }
    this.pendingFoldModeReconcile = false;

    const cfg: AppSettings = PrefsStore.settings();
    const isPortFs: boolean = cfg.fullscreenOrientation === 'portrait'
      ? true
      : (cfg.fullscreenOrientation === 'landscape' ? false : this.isPortraitVideo());
    if (nowLarge) {
      this.pendingManualOrient = '';
      this.autoRotateSuppressUntil = 0;
    } else if (this.isFullscreen) {
      this.pendingManualOrient = isPortFs ? 'portrait' : 'landscape';
      this.autoRotateSuppressUntil = Date.now() + 1000;
    } else {
      this.pendingManualOrient = '';
    }
    void SafeArea.reconcilePlayerOrientationOnFoldChange(
      this.isFullscreen,
      isPortFs,
      cfg.autoRotatePlayer,
      this.screenLocked
    );
    this.syncGravitySensorWatch();
  }

  private clearFsControlsRevealTimer(): void {
    if (this.fsControlsRevealTimer >= 0) {
      clearTimeout(this.fsControlsRevealTimer);
      this.fsControlsRevealTimer = -1;
    }
  }

  private scheduleFsControlsReveal(delayMs: number): void {
    this.clearFsControlsRevealTimer();
    this.fsControlsRevealTimer = setTimeout(() => {
      this.fsControlsRevealTimer = -1;
      if (this.pageDisposed || !this.pageActive || this.pendingEnterFsToLandscape || this.pendingExitFsToPortrait) {
        return;
      }
      this.controlsVisible = true;
      this.scheduleAutoHideControls();
    }, delayMs);
  }

  private clearPendingEnterFullscreen(): void {
    this.pendingEnterFsToLandscape = false;
    if (this.pendingEnterFsTimer >= 0) {
      clearTimeout(this.pendingEnterFsTimer);
      this.pendingEnterFsTimer = -1;
    }
  }

  private clearPendingExitFullscreen(): void {
    this.pendingExitFsToPortrait = false;
    if (this.pendingExitFsTimer >= 0) {
      clearTimeout(this.pendingExitFsTimer);
      this.pendingExitFsTimer = -1;
    }
  }

  private clearPendingFullscreenTimers(): void {
    this.clearPendingEnterFullscreen();
    this.clearPendingExitFullscreen();
    this.clearFsControlsRevealTimer();
  }

  private settleHeroIfActiveForRotation(): void {
    if (!this.heroActive) {
      return;
    }
    if (this.heroPushDoneFn !== null) {
      const doneFn: () => void = this.heroPushDoneFn;
      this.heroPushDoneFn = null;
      try {
        doneFn();
      } catch (_e) {
        this.settleHeroImmediate();
      }
    } else if (!this.popCommitted) {
      this.settleHeroImmediate();
    }
  }

  private commitEnterFullscreenUi(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.isFullscreen = true;
    this.stageW = this.effectiveStageW();
    this.stageH = this.effectiveStageH();
    if (cfg.fullscreenQuality > 0 && cfg.fullscreenQuality !== this.currentQuality && this.param.isLive !== true && this.currentBvid !== '') {
      this.portraitQualityBeforeFs = this.currentQuality;
      void this.switchQuality(cfg.fullscreenQuality);
    }
    this.clearHideTimer();
    this.controlsVisible = false;
  }

  private finishPendingEnterFullscreen(): void {
    if (!this.pendingEnterFsToLandscape) {
      return;
    }
    this.clearPendingEnterFullscreen();
    if (this.pageDisposed || this.isFullscreen) {
      return;
    }
    this.pendingManualOrient = '';
    this.autoRotateSuppressUntil = 0;
    if (this.winWidthVp > 0 && this.winHeightVp > 0) {
      this.lastWinLandscape = this.winWidthVp > this.winHeightVp;
    }
    this.commitEnterFullscreenUi();
  }

  private commitExitFullscreenUi(deferControlsMs: number = 0): void {
    this.panelSwiperInitIdx = this.panelTabIndexOf(this.activeTab);
    this.infoPanelMounted = true;
    this.isFullscreen = false;
    this.screenLocked = false;
    this.stageW = this.effectiveStageW();
    this.stageH = this.effectiveStageH();
    this.resetVideoZoom(false);
    if (this.activeTab === 'comments' && this.pendingSecondaryLoad !== null) {
      this.flushPendingSecondaryLoads();
    }
    if (this.param.isLive === true) {
      if (this.liveDanmakuBatch.length > 0) {
        this.flushLiveDanmakuBatch();
      } else if (this.liveChatAutoScroll && this.liveDanmakus.length > 0) {
        this.scheduleLiveChatScrollToBottom(false, true);
      }
    }
    if (this.portraitQualityBeforeFs > 0 && this.portraitQualityBeforeFs !== this.currentQuality && this.param.isLive !== true && this.currentBvid !== '') {
      const restoreQn: number = this.portraitQualityBeforeFs;
      this.portraitQualityBeforeFs = 0;
      void this.switchQuality(restoreQn);
    } else {
      this.portraitQualityBeforeFs = 0;
    }
    if (deferControlsMs > 0) {
      this.controlsVisible = false;
      this.scheduleFsControlsReveal(deferControlsMs);
    } else {
      this.clearFsControlsRevealTimer();
      this.controlsVisible = true;
      this.scheduleAutoHideControls();
    }
  }

  private finishPendingExitFullscreen(): void {
    if (!this.pendingExitFsToPortrait) {
      return;
    }
    this.clearPendingExitFullscreen();
    if (this.pageDisposed || !this.isFullscreen) {
      return;
    }
    this.pendingManualOrient = '';
    this.autoRotateSuppressUntil = 0;
    if (this.winWidthVp > 0 && this.winHeightVp > 0) {
      this.lastWinLandscape = this.winWidthVp > this.winHeightVp;
    }
    // 旋转期间暂缓 220ms 再轻柔显露控制栏，避免横竖屏按钮在旋转中段重排变形
    this.commitExitFullscreenUi(220);
  }

  private onWindowMetricsChange(): void {
    if (!this.pageActive || this.pageDisposed || this.enteringPip || this.openingInAppPip || this.popCommitted) {
      return;
    }
    if (this.heroActive) {
      this.settleHeroIfActiveForRotation();
    }
    // 从竖屏手动进横屏全屏时，待 windowSizeChange 携带横屏尺寸到达的同一帧提交全屏态，由系统旋转动画一气呵成
    if (this.pendingEnterFsToLandscape && this.winWidthVp > 0 && this.winHeightVp > 0 && this.winWidthVp > this.winHeightVp) {
      this.finishPendingEnterFullscreen();
      return;
    }
    // 从横屏全屏切回竖屏时，待窗口真正完成旋转至竖态后再展开详情面板，彻底消除横屏先闪出详情页再旋转的割裂感
    if (this.pendingExitFsToPortrait && this.winWidthVp > 0 && this.winHeightVp > 0 && this.winWidthVp <= this.winHeightVp) {
      this.finishPendingExitFullscreen();
      return;
    }
    this.stageW = this.effectiveStageW();
    this.stageH = this.effectiveStageH();
    // 窗口尺寸变化可能早于 foldStatusChange 反映外屏<->内屏切换（如 PXM 459x672 -> 939x664），优先对齐折叠态旋转策略
    this.reconcileFoldOrientation(false);
    this.syncAutoFullscreenFromWindow(false);
  }

  private syncAutoFullscreenFromWindow(isInitial: boolean): void {
    if (!this.pageActive || this.pageDisposed || this.enteringPip || this.openingInAppPip || this.popCommitted) {
      return;
    }
    const w: number = this.winWidthVp;
    const h: number = this.winHeightVp;
    if (w <= 0 || h <= 0) {
      return;
    }
    const isNowLandscape: boolean = w > h;
    if (this.hasBlockingModalForAutoRotate()) {
      this.lastWinLandscape = isNowLandscape;
      return;
    }
    const now: number = Date.now();
    if (now < this.foldTransitionSuppressUntil) {
      this.lastWinLandscape = isNowLandscape;
      return;
    }
    if (this.pendingManualOrient !== '') {
      if ((this.pendingManualOrient === 'landscape' && isNowLandscape) ||
        (this.pendingManualOrient === 'portrait' && !isNowLandscape)) {
        this.pendingManualOrient = '';
        this.autoRotateSuppressUntil = 0;
        this.lastWinLandscape = isNowLandscape;
        return;
      }
      if (now < this.autoRotateSuppressUntil) {
        return;
      }
      this.pendingManualOrient = '';
    } else if (now < this.autoRotateSuppressUntil) {
      this.lastWinLandscape = isNowLandscape;
      return;
    }

    const wasLandscape: boolean = this.lastWinLandscape;
    this.lastWinLandscape = isNowLandscape;
    if (!this.canAutoRotateFullscreen()) {
      return;
    }
    const isLargeNow: boolean = SafeArea.isLargeScreenFormFactor();
    if (isNowLandscape && !this.isFullscreen) {
      // 平板/折叠屏展开态仅在真正由竖转横时自动全屏，初始横屏进页或手动退出后保留现有左右分栏效果
      if (!isLargeNow || (!isInitial && !wasLandscape)) {
        this.applyFullscreenState(true, true);
      }
    } else if (!isNowLandscape && this.isFullscreen && !this.screenLocked && !isInitial && wasLandscape) {
      this.applyFullscreenState(false, true);
    }
  }

  private toggleScreenLock(): void {
    Haptics.toggle(!this.screenLocked);
    this.screenLocked = !this.screenLocked;
    const cfg: AppSettings = PrefsStore.settings();
    void SafeArea.setPlayerScreenLockOrientation(
      this.screenLocked,
      cfg.autoRotatePlayer,
      this.isPortraitFullscreen()
    );
    if (!this.screenLocked) {
      this.gravitySuppressedTarget = this.isFullscreen && !this.isPortraitFullscreen() ? 'portrait' : '';
      SafeArea.resetGravityStableState(this.playerOrientToken);
    }
    Toast.info(this.screenLocked ? '屏幕已锁定，点击解锁恢复操控' : '已解除屏幕锁定');
    this.scheduleAutoHideControls();
  }

  private applyFullscreenState(
    targetFullscreen: boolean,
    fromRotation: boolean,
    viaGravity: boolean = false,
    landscapeInverted: boolean = false
  ): void {
    this.clearPendingFullscreenTimers();
    if (this.isFullscreen === targetFullscreen) {
      return;
    }
    this.panelSwiperInitIdx = this.panelTabIndexOf(this.activeTab);
    this.settleHeroIfActiveForRotation();
    const cfg: AppSettings = PrefsStore.settings();
    const isPortFs: boolean = (fromRotation && targetFullscreen)
      ? false
      : (cfg.fullscreenOrientation === 'portrait'
        ? true
        : (cfg.fullscreenOrientation === 'landscape' ? false : this.isPortraitVideo()));
    const preserveOrient: boolean = fromRotation && !viaGravity;

    // 手动从竖屏进入横屏全屏：先下发窗口旋转至横屏并同步隐藏状态栏，待 windowSizeChange 送达横屏尺寸的同一帧提交全屏态，避免旋转前竖屏黑屏跳变
    if (targetFullscreen && !fromRotation && !isPortFs && !(this.winWidthVp > this.winHeightVp) && SafeArea.willEnterLandscapeOnFullscreen(isPortFs)) {
      Haptics.soft();
      this.pendingEnterFsToLandscape = true;
      this.pendingManualOrient = 'landscape';
      this.autoRotateSuppressUntil = Date.now() + 900;
      this.clearHideTimer();
      this.controlsVisible = false;
      void SafeArea.setFullscreenPlayer(true, isPortFs, false, cfg.autoRotatePlayer);
      this.pendingEnterFsTimer = setTimeout(() => {
        this.pendingEnterFsTimer = -1;
        this.finishPendingEnterFullscreen();
      }, 420);
      return;
    }

    // 手动从横屏全屏退出回竖屏：先下发窗口旋回竖屏，待窗口尺寸完成竖屏切换后再展示下方详情面板，避免先弹详情页再旋转闪烁
    if (!targetFullscreen && !fromRotation && this.winWidthVp > this.winHeightVp && SafeArea.willRestorePortraitOnExitFullscreen()) {
      Haptics.soft();
      this.clearPendingExitFullscreen();
      if (!SafeArea.isCurrentMultiWindow() && !isPortFs) {
        this.gravitySuppressedTarget = 'landscape';
      } else {
        this.gravitySuppressedTarget = '';
      }
      this.pendingExitFsToPortrait = true;
      this.pendingManualOrient = 'portrait';
      this.autoRotateSuppressUntil = Date.now() + 900;
      this.screenLocked = false;
      this.clearHideTimer();
      this.controlsVisible = false;
      void SafeArea.setFullscreenPlayer(false, isPortFs, false, cfg.autoRotatePlayer);
      this.pendingExitFsTimer = setTimeout(() => {
        this.pendingExitFsTimer = -1;
        this.finishPendingExitFullscreen();
      }, 420);
      return;
    }

    const commitLayout = (): void => {
      if (!targetFullscreen) {
        this.infoPanelMounted = true;
      }
      this.isFullscreen = targetFullscreen;
      this.stageW = this.effectiveStageW();
      this.stageH = this.effectiveStageH();
    };
    if (!fromRotation && !cfg.reduceMotion) {
      try {
        this.getUIContext().animateTo({ duration: 260, curve: Motion.std }, commitLayout);
      } catch (_ae) {
        commitLayout();
      }
    } else {
      commitLayout();
    }
    if (this.isFullscreen) {
      if (cfg.fullscreenQuality > 0 && cfg.fullscreenQuality !== this.currentQuality && this.param.isLive !== true && this.currentBvid !== '') {
        this.portraitQualityBeforeFs = this.currentQuality;
        void this.switchQuality(cfg.fullscreenQuality);
      }
    } else {
      this.screenLocked = false;
      this.resetVideoZoom(false);
      if (fromRotation && cfg.autoRotateReturnComments && this.param.isLive !== true && this.hasPanelTab('comments')) {
        this.selectPanelTab('comments', false);
      }
      if (this.activeTab === 'comments' && this.pendingSecondaryLoad !== null) {
        this.flushPendingSecondaryLoads();
      }
      if (this.param.isLive === true) {
        if (this.liveDanmakuBatch.length > 0) {
          this.flushLiveDanmakuBatch();
        } else if (this.liveChatAutoScroll && this.liveDanmakus.length > 0) {
          this.scheduleLiveChatScrollToBottom(false, true);
        }
      }
      if (this.portraitQualityBeforeFs > 0 && this.portraitQualityBeforeFs !== this.currentQuality && this.param.isLive !== true && this.currentBvid !== '') {
        const restoreQn: number = this.portraitQualityBeforeFs;
        this.portraitQualityBeforeFs = 0;
        void this.switchQuality(restoreQn);
      } else {
        this.portraitQualityBeforeFs = 0;
      }
    }
    if (!fromRotation) {
      Haptics.soft();
      if ((!SafeArea.isLargeScreenFormFactor() || cfg.autoRotateLargeScreenFullscreen) &&
        !SafeArea.isCurrentMultiWindow() && !isPortFs) {
        // 手动进退全屏时暂缓相反方向的重力感应抢切，待手机先回正/转横后再恢复自动跟随
        this.gravitySuppressedTarget = targetFullscreen ? 'portrait' : 'landscape';
      } else {
        this.gravitySuppressedTarget = '';
      }
    } else if (viaGravity) {
      this.gravitySuppressedTarget = '';
    }
    if (!preserveOrient) {
      const willForceOrient: boolean = !SafeArea.isCurrentMultiWindow() && (
        !SafeArea.isLargeScreenFormFactor() ||
        (targetFullscreen && !isPortFs && !(this.winWidthVp > this.winHeightVp) && !SafeArea.isCurrentNearSquare())
      );
      if (willForceOrient) {
        this.pendingManualOrient = targetFullscreen ? (isPortFs ? 'portrait' : 'landscape') : 'portrait';
        this.autoRotateSuppressUntil = Date.now() + 900;
      } else {
        this.pendingManualOrient = '';
        this.autoRotateSuppressUntil = 0;
      }
    }
    void SafeArea.setFullscreenPlayer(
      this.isFullscreen,
      isPortFs,
      preserveOrient,
      cfg.autoRotatePlayer,
      landscapeInverted
    );
    this.scheduleAutoHideControls();
  }

  private toggleFullscreen(): void {
    this.applyFullscreenState(!this.isFullscreen, false);
  }

  private handleBackAction(): void {
    if (this.openingInAppPip || this.popCommitted || this.pendingExitFsToPortrait || this.pendingEnterFsToLandscape) {
      return;
    }
    Haptics.soft();
    const openImg: string | undefined = AppStorage.get<string>('bigImg');
    if (openImg !== undefined && openImg !== '') {
      AppStorage.setOrCreate('bigImgCloseReq', Date.now());
      return;
    }
    if (this.isFullscreen) {
      this.toggleFullscreen();
      return;
    }
    if (this.popVideoHistory()) {
      return;
    }
    if (this.shouldAutoOpenInAppMiniWindow()) {
      void this.openInAppMiniWindow(true);
      return;
    }
    this.persistCurrentProgressNow();
    const hadPushInFlight: boolean = this.heroPushRunning;
    if (hadPushInFlight) {
      this.finishActiveHeroPushIfAny();
    }
    this.popCommitted = true;
    this.pageActive = false;
    SafeArea.stopGravityRotationWatch(this.playerOrientToken);
    if (this.avCtrl !== null) {
      void this.avCtrl.teardownStandbyPiP();
    }
    if (this.canHeroPopToCard()) {
      this.prepareHeroPopVisuals();
    }
    if (this.avCtrl !== null) {
      this.avCtrl.silenceAndPauseNow(true, true);
    }
    if (hadPushInFlight) {
      this.heroDeferredPopTimer = setTimeout(() => {
        this.heroDeferredPopTimer = -1;
        if (!this.pageDisposed) {
          this.stack.pop();
        }
      }, 24);
    } else {
      this.stack.pop();
    }
  }

  private handleBackHomeAction(): void {
    if (this.openingInAppPip || this.popCommitted || this.pendingExitFsToPortrait) {
      return;
    }
    Haptics.soft();
    const openImg: string | undefined = AppStorage.get<string>('bigImg');
    if (openImg !== undefined && openImg !== '') {
      AppStorage.setOrCreate('bigImgCloseReq', Date.now());
      return;
    }
    if (this.isFullscreen) {
      this.toggleFullscreen();
      return;
    }
    const stackCount: number = this.stack.size();
    const prevShellTab: number = AppStorage.get<number>('shellTab') ?? 0;
    const needClearStack: boolean = stackCount > 1;
    if (this.shouldAutoOpenInAppMiniWindow()) {
      AppStorage.setOrCreate('shellTab', 0);
      AppStorage.setOrCreate('dockHidden', false);
      void this.openInAppMiniWindow(true, '', needClearStack);
      return;
    }
    this.persistCurrentProgressNow();
    const hadPushInFlight: boolean = this.heroPushRunning;
    if (hadPushInFlight) {
      this.finishActiveHeroPushIfAny();
    }
    this.videoHistoryStack = [];
    this.videoHistoryDepth = 0;
    this.popCommitted = true;
    this.pageActive = false;
    if (needClearStack || prevShellTab !== 0) {
      this.switchedInPlace = true;
    }
    AppStorage.setOrCreate('shellTab', 0);
    AppStorage.setOrCreate('dockHidden', false);
    if (this.canHeroPopToCard()) {
      this.prepareHeroPopVisuals();
    }
    if (this.avCtrl !== null) {
      this.avCtrl.silenceAndPauseNow(true, true);
    }
    const exitToHome = (): void => {
      if (this.pageDisposed) {
        return;
      }
      if (this.stack.size() > 1) {
        this.stack.clear(true);
      } else {
        this.stack.pop();
      }
    };
    if (hadPushInFlight) {
      this.heroDeferredPopTimer = setTimeout(() => {
        this.heroDeferredPopTimer = -1;
        exitToHome();
      }, 24);
    } else {
      exitToHome();
    }
  }

  private bindAvPipStateListener(): void {
    if (this.avCtrl === null) {
      return;
    }
    this.avCtrl.setPipStateListener((active: boolean, _reason: string) => {
      if (this.pageDisposed) {
        return;
      }
      this.enteringPip = active;
      if (active) {
        SafeArea.stopGravityRotationWatch(this.playerOrientToken);
      } else if (this.pageActive && !this.appBackgrounded && !this.popCommitted) {
        this.syncGravitySensorWatch();
        this.syncAutoSystemPiP();
      }
    });
  }

  private shouldArmAutoSystemPiP(): boolean {
    const cfg: AppSettings = PrefsStore.settings();
    return cfg.autoSystemPipOnBackground &&
      this.pageActive &&
      !this.pageDisposed &&
      !this.popCommitted &&
      !this.openingInAppPip &&
      !this.audioOnlyMode &&
      !this.vrModeActive &&
      this.avCtrl !== null &&
      this.surfaceId !== '' &&
      this.isPlaying;
  }

  private syncAutoSystemPiP(): void {
    if (this.avCtrl === null) {
      return;
    }
    const enable: boolean = this.shouldArmAutoSystemPiP();
    void this.avCtrl.setAutoPiPEnabled(enable, enable ? this.xController : null, 'balabala_nav_root');
  }

  private toggleAutoSystemPipSetting(): void {
    Haptics.tick();
    const cfg: AppSettings = PrefsStore.settings();
    cfg.autoSystemPipOnBackground = !cfg.autoSystemPipOnBackground;
    this.autoSystemPipEnabled = cfg.autoSystemPipOnBackground;
    PrefsStore.saveSettings(cfg);
    this.syncAutoSystemPiP();
    Toast.info(cfg.autoSystemPipOnBackground
      ? '已开启退后台自动系统画中画（需系统智慧多窗允许）'
      : '已关闭退后台自动系统画中画');
  }

  private triggerPiP(): void {
    Haptics.tap();
    if (this.avCtrl === null) {
      return;
    }
    if (this.vrModeActive) {
      if (PrefsStore.settings().inAppPipEnabled && this.canOpenInAppMiniWindow()) {
        void this.openInAppMiniWindow(false, '全景视频暂不支持系统画中画，已切入应用内小窗');
      } else {
        Toast.info('全景模式暂不支持系统画中画，可先退出全景或使用应用内小窗');
      }
      return;
    }
    this.enteringPip = true;
    SafeArea.stopGravityRotationWatch(this.playerOrientToken);
    void this.avCtrl.startPiP(this.xController, 'balabala_nav_root').then((ok: boolean) => {
      if (this.pageDisposed) {
        return;
      }
      if (!ok) {
        this.enteringPip = false;
        if (PrefsStore.settings().inAppPipEnabled && this.canOpenInAppMiniWindow()) {
          void this.openInAppMiniWindow(false, '当前窗口暂不支持系统画中画，已切入应用内小窗');
        } else {
          this.syncGravitySensorWatch();
          Toast.info('当前设备或窗口模式暂不支持系统画中画');
        }
      }
    });
  }

  private async loadAiSummary(): Promise<void> {
    if (this.aiLoading || this.currentBvid === '') {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (!cfg.aiSummaryOn) {
      this.aiError = 'AI 总结已在设置中关闭，前往「设置 / AI 总结」即可重新开启';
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
        ? '自定义 AI 模型调用失败或无返回，请前往「设置 / AI 总结」检查接口与密钥'
        : '该视频暂无 B 站官方 AI 总结；可在「设置 / AI 总结」填入 DeepSeek / 百炼 / 硅基流动等密钥解锁全视频总结';
    }
  }

  private openDownloadSheet(): void {
    if (this.cachingOffline || this.currentBvid === '' || this.currentCid <= 0) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.wifiOnlyDownload && NetUtil.isCellular()) {
      Haptics.warn();
      Toast.err('当前已开启「仅 Wi-Fi 下载」，请连接 Wi-Fi 后缓存');
      return;
    }
    Haptics.tap();
    this.cacheFolders = PrefsStore.loadCacheFolders();
    this.newCacheFolderDraft = '';
    this.downloadQn = cfg.defaultCacheQuality > 0 ? cfg.defaultCacheQuality : Math.min(80, this.currentQuality);
    if (this.downloadQn !== 80 && this.downloadQn !== 64 && this.downloadQn !== 32 && this.downloadQn !== 16) {
      this.downloadQn = 80;
    }
    this.downloadSheetOpen = true;
  }

  private sanitizeMp4FileName(): string {
    const rawTitle: string = (this.detail !== null && this.detail.title !== '' ? this.detail.title : this.param.title).trim();
    const cleaned: string = rawTitle.replace(/[\\/:*?"<>|\r\n\t]/g, '_').replace(/\s+/g, ' ').trim();
    const base: string = cleaned !== '' ? cleaned.slice(0, 56) : this.currentBvid;
    return base + '_' + this.currentBvid + '.mp4';
  }

  private async downloadToSystemFolder(): Promise<void> {
    if (this.cachingOffline || this.currentBvid === '' || this.currentCid <= 0) {
      return;
    }
    const ctx = AppCtx.abilityOrNull();
    if (ctx === null) {
      return;
    }
    this.downloadSheetOpen = false;
    const qn: number = this.downloadQn;
    const fileName: string = this.sanitizeMp4FileName();
    let targetUri: string = '';
    try {
      const saveOpts: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      saveOpts.newFileNames = [fileName];
      saveOpts.fileSuffixChoices = ['MP4 视频|.mp4'];
      const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(ctx);
      const uris: Array<string> = await docPicker.save(saveOpts);
      if (uris.length === 0 || uris[0] === '') {
        return;
      }
      targetUri = uris[0];
    } catch (_e) {
      Toast.err('打开系统文件夹选择器失败');
      return;
    }

    this.cachingOffline = true;
    Haptics.tap();
    Toast.info('开始下载 ' + qualityLabelOf(qn).split(' ')[0] + ' 至所选文件夹...');
    try {
      const mp4Url: string = await BiliVideoApi.fetchDirectMp4Url(this.currentBvid, this.currentCid, qn);
      if (mp4Url === '') {
        Toast.err('未能获取可下载的视频流');
        this.cachingOffline = false;
        return;
      }
      const bytesRes = await BiliHttp.getBytes(mp4Url);
      if (!bytesRes.ok || bytesRes.data === null || bytesRes.data.byteLength <= 0) {
        Toast.err('视频流下载失败');
        this.cachingOffline = false;
        return;
      }
      const fd = fileIo.openSync(targetUri, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.TRUNC);
      fileIo.writeSync(fd.fd, bytesRes.data);
      fileIo.closeSync(fd.fd);
      Haptics.success();
      Toast.ok('已保存至所选文件夹（' + Format.bytes(bytesRes.data.byteLength) + '）');
    } catch (_e) {
      Toast.err('写入所选文件夹失败');
    }
    this.cachingOffline = false;
  }

  private async handleOfflineCache(folderId: string = '', folderName: string = '默认未归档'): Promise<void> {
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
    this.downloadSheetOpen = false;
    this.cachingOffline = true;
    Haptics.tap();
    const qn: number = this.downloadQn > 0 ? this.downloadQn : (cfg.defaultCacheQuality > 0 ? cfg.defaultCacheQuality : Math.min(80, this.currentQuality));
    Toast.info('开始缓存 ' + qualityLabelOf(qn).split(' ')[0] + ' 至「' + folderName + '」...');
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
      const rootDir: string = ctx.filesDir + '/offline';
      try {
        fileIo.mkdirSync(rootDir);
      } catch (_e) {
      }
      const targetDir: string = folderId !== '' ? (rootDir + '/' + folderId) : rootDir;
      if (folderId !== '') {
        try {
          fileIo.mkdirSync(targetDir);
        } catch (_e) {
        }
      }
      const outPath: string = targetDir + '/' + this.currentBvid + '_' + this.currentCid + '.mp4';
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
        createdAt: Date.now(),
        folderId: folderId,
        subtitleCuesJson: this.subtitleCues.length > 0 ? JSON.stringify(this.subtitleCues) : ''
      });
      AppStorage.setOrCreate('mineAssetsTick', Date.now());
      Haptics.success();
      Toast.ok('已缓存至「' + folderName + '」（' + Format.bytes(bytesRes.data.byteLength) + '）');
    } catch (_e) {
      Toast.err('写入本机缓存失败');
    }
    this.cachingOffline = false;
  }

  @Builder
  downloadSheet() {
    Column({ space: 12 }) {
      Text('选择下载位置与文件夹')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .width('100%')

      // 清晰度快速切换
      Row({ space: 6 }) {
        Text('清晰度')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
        ForEach([80, 64, 32, 16], (qn: number) => {
          Text(qn === 80 ? '1080P' : (qn === 64 ? '720P' : (qn === 32 ? '480P' : '360P')))
            .fontSize(11.5)
            .fontWeight(this.downloadQn === qn ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.downloadQn === qn ? Tokens.accentInk : Tokens.dim)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.downloadQn === qn ? Tokens.accent : Tokens.surface2)
            .onClick(() => {
              Haptics.tick();
              this.downloadQn = qn;
            })
        }, (qn: number) => 'dqn_' + qn + '_' + (this.downloadQn === qn ? '1' : '0'))
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // 1. 系统文件管理自由选择目录保存 MP4
      Row({ space: 12 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.folder_fill'))
            .fontSize(20)
            .fontColor([Tokens.accentInk])
        }
        .width(40)
        .height(40)
        .borderRadius(12)
        .backgroundColor(Tokens.accent)

        Column({ space: 2 }) {
          Text('选择系统文件夹保存 (.mp4)')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Text('打开系统文件管理器，自由选择保存目录与文件名')
            .fontSize(11.5)
            .fontColor(Tokens.dim2)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(14)
          .fontColor([Tokens.accent])
      }
      .width('100%')
      .padding(12)
      .borderRadius(Tokens.rCard)
      .backgroundColor(Tokens.accentSoft)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
      .onClick(() => {
        void this.downloadToSystemFolder();
      })

      // 2. 应用内离线缓存文件夹（支持离线断网播放 & 当场新建文件夹）
      Text('缓存至应用内离线文件夹（支持离线播放）')
        .fontSize(Tokens.fsCaption)
        .fontColor(Tokens.dim2)
        .width('100%')
        .padding({ top: 2 })

      Scroll() {
        Column({ space: 8 }) {
          Row({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.folder'))
              .fontSize(17)
              .fontColor([Tokens.dim])
            Text('默认离线文件夹（未归档）')
              .fontSize(Tokens.fsBody)
              .fontColor(Tokens.fg)
              .layoutWeight(1)
            Text('缓存到此')
              .fontSize(11.5)
              .fontColor(Tokens.accent)
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 11, bottom: 11 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
          .onClick(() => {
            void this.handleOfflineCache('', '默认未归档');
          })

          ForEach(this.cacheFolders, (f: OfflineCacheFolder) => {
            Row({ space: 10 }) {
              SymbolGlyph($r('sys.symbol.folder_fill'))
                .fontSize(17)
                .fontColor([Tokens.accent])
              Text(f.name)
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text('缓存到此')
                .fontSize(11.5)
                .fontColor(Tokens.accent)
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 11, bottom: 11 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(Tokens.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .onClick(() => {
              void this.handleOfflineCache(f.id, f.name);
            })
          }, (f: OfflineCacheFolder) => 'dlf_' + f.id)
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: 220 })
      .scrollBar(BarState.Off)

      // 快捷新建应用内文件夹
      Row({ space: 8 }) {
        TextInput({ text: this.newCacheFolderDraft, placeholder: '新建离线文件夹名称...' })
          .layoutWeight(1)
          .height(38)
          .fontSize(13)
          .fontColor(Tokens.fg)
          .placeholderColor(Tokens.dim2)
          .backgroundColor(Tokens.surface2)
          .borderRadius(Tokens.rMd)
          .padding({ left: 12, right: 12 })
          .onChange((v: string) => { this.newCacheFolderDraft = v; })
        Text('+ 新建')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 12, right: 12, top: 9, bottom: 9 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.accent)
          .onClick(() => {
            const name: string = this.newCacheFolderDraft.trim();
            if (name === '') {
              Toast.info('请输入文件夹名称');
              return;
            }
            this.cacheFolders = PrefsStore.createCacheFolder(name);
            this.newCacheFolderDraft = '';
            Haptics.success();
            Toast.ok('已新建文件夹「' + name + '」');
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 14, bottom: 26 })
    .backgroundColor(Tokens.bg)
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
    const mid: number = BiliHttp.cookieMid();
    if (PrefsStore.settings().quickFavDefault && mid > 0 && this.detail !== null && this.detail.aid > 0) {
      void BiliUserApi.fetchFavFoldersWithFirstCovers(mid).then((list: FavFolderItem[]) => {
        this.favFolders = list;
        if (list.length > 0 && this.detail !== null) {
          void BiliVideoApi.favoriteVideo(this.detail.aid, list[0].id, false).then((ok: boolean) => {
            if (ok) {
              this.faved = true;
              Haptics.success();
              Toast.ok('已快速收藏至「' + list[0].title + '」');
            } else {
              this.favSheetOpen = true;
            }
          });
        } else {
          this.favSheetOpen = true;
        }
      });
      return;
    }
    this.favSheetOpen = true;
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
    Toast.ok('笔记已保存至「我的 / 视频笔记」');
  }

  private sendDanmakuNow(): void {
    if (this.param.isLive === true) {
      this.sendLiveDanmakuNow(this.dmDraft, true);
      return;
    }
    const txt: string = this.dmDraft.trim();
    if (txt === '') {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可发送弹幕');
      return;
    }
    Haptics.confirm();
    const sendMode: number = this.dmSendMode;
    const sendColor: number = this.dmSendColorDec;
    const sendFs: number = this.dmSendFontSize;
    void BiliDanmakuApi.sendDanmakuWithId(this.currentBvid, this.currentCid, txt, this.currentMs, sendMode, sendColor, sendFs)
      .then((res: DanmakuSendResult) => {
      if (res.ok) {
        const localDm: DanmakuItem = {
          id: res.dmidStr !== '' ? res.dmidStr : ('self_' + Date.now()),
          progressMs: this.currentMs + 80,
          mode: sendMode,
          fontSize: sendFs,
          colorHex: danmakuColorHexOf(sendColor),
          content: txt,
          weight: 10,
          isSelf: true
        };
        if (!this.danmakuOn) {
          this.danmakuOn = true;
          this.saveDanmakuPrefs();
          if (this.currentCid > 0) {
            const curSeg: number = Math.floor(this.currentMs / 360000) + 1;
            if (!this.loadedDmSegments.has(curSeg)) {
              void this.loadDanmakuSegment(this.currentCid, curSeg);
            }
          }
        }
        const next: DanmakuItem[] = this.danmakus.concat([localDm]);
        next.sort((a: DanmakuItem, b: DanmakuItem) => a.progressMs - b.progressMs);
        this.danmakus = next;
        this.dmHitBridge.pushLocal(localDm);
        this.dmDraft = '';
        this.dmSheetOpen = false;
        Toast.ok('弹幕发射成功');
      } else {
        Toast.err('发送弹幕失败');
      }
    });
  }

  private async pickMainCommentPics(): Promise<void> {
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

  private async pickSubCommentPics(): Promise<void> {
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

  private submitComment(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可发表评论');
      return;
    }
    if (this.commentUploading) {
      Toast.info('图片正在上传，请稍候...');
      return;
    }
    const oid: string = this.resolveCommentOid(this.currentBvid);
    if (oid === '' || oid === '0') {
      Toast.err('当前视频信息加载中，请稍后再试');
      return;
    }
    const msg: string = this.commentDraft.trim();
    if (msg === '' && this.commentPics.length === 0) {
      return;
    }
    const pics: UploadedDynPic[] = this.commentPics.slice();
    const sessionSeq: number = this.videoSessionSeq;
    Haptics.confirm();
    void BiliVideoApi.postComment(oid, 1, msg, '', '', pics).then((ok: boolean) => {
      if (this.pageDisposed || sessionSeq !== this.videoSessionSeq) {
        return;
      }
      if (ok) {
        this.commentDraft = '';
        this.commentPics = [];
        this.commentComposeOpen = false;
        Toast.ok(pics.length > 0 ? '带图评论已发表' : '评论已发表');
        this.commentSortMode = 2;
        void this.loadVideoComments(oid, 2, sessionSeq);
      } else {
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '发表评论失败');
      }
    });
  }

  private openSubReplies(c: CommentItem): void {
    Haptics.tap();
    this.subForceShowRoot = false;
    this.highlightSubRpid = '';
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
    this.subSheetOpen = true;
    AiCommentGuard.invalidateScope(this.aiSubScopeKey);
    const targetRpid: string = c.rpid;
    void BiliVideoApi.fetchSubComments(
      c.oid, c.type, c.rpid, 1, this.resolveCurrentOwnerMid(), this.resolveCurrentStaffMids()
    ).then((list: CommentItem[]) => {
      if (this.subRoot !== null && this.subRoot.rpid === targetRpid) {
        if (list.length > 0) {
          this.subReplies = list;
          this.scheduleSubAvatarScan(list, true);
        }
        this.subHasMore = list.length >= 10;
        this.subLoading = false;
      }
    });
  }

  private toggleSubReplyLike(c: CommentItem, sIdx: number): void {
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
            subReplies: cur.subReplies, isGoods: cur.isGoods, images: cur.images,
            upLiked: cur.upLiked, upReplied: cur.upReplied,
            sign: cur.sign, vipStatus: cur.vipStatus, officialVerify: cur.officialVerify,
            aiBotScore: cur.aiBotScore, aiBotReason: cur.aiBotReason, aiBotRuleHit: cur.aiBotRuleHit
          };
          this.subReplies = arr;
        }
      } else {
        Toast.err('点赞失败，请检查登录状态');
      }
    });
  }

  private toggleSubReplyDislike(c: CommentItem, sIdx: number): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('登录后即可操作');
      return;
    }
    const nextDis: boolean = c.isDisliked !== true;
    Haptics.tick();
    void BiliVideoApi.dislikeComment(c.oid, c.type, c.rpid, nextDis).then((ok: boolean) => {
      if (ok) {
        const arr: CommentItem[] = this.subReplies.slice();
        if (sIdx >= 0 && sIdx < arr.length) {
          const cur: CommentItem = arr[sIdx];
          arr[sIdx] = {
            rpid: cur.rpid, oid: cur.oid, type: cur.type, mid: cur.mid, uname: cur.uname,
            avatar: cur.avatar, level: cur.level, content: cur.content,
            likeCount: cur.likeCount,
            replyCount: cur.replyCount, isLiked: nextDis ? false : cur.isLiked,
            isDisliked: nextDis, ctime: cur.ctime,
            location: cur.location, isTop: cur.isTop, isUpOwner: cur.isUpOwner,
            subReplies: cur.subReplies, isGoods: cur.isGoods, images: cur.images,
            upLiked: cur.upLiked, upReplied: cur.upReplied,
            sign: cur.sign, vipStatus: cur.vipStatus, officialVerify: cur.officialVerify,
            aiBotScore: cur.aiBotScore, aiBotReason: cur.aiBotReason, aiBotRuleHit: cur.aiBotRuleHit
          };
          this.subReplies = arr;
        }
      } else {
        Toast.err('操作失败，请稍后重试');
      }
    });
  }

  private async loadMoreSubReplies(): Promise<void> {
    if (this.subRoot === null || this.subLoading || this.subLoadingMore || !this.subHasMore) {
      return;
    }
    const root: CommentItem = this.subRoot;
    this.subLoadingMore = true;
    const nextPage: number = this.subPage + 1;
    const more: CommentItem[] = await BiliVideoApi.fetchSubComments(
      root.oid, root.type, root.rpid, nextPage, this.resolveCurrentOwnerMid(), this.resolveCurrentStaffMids()
    );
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
        this.scheduleSubAvatarScan(more, false);
      } else {
        this.subHasMore = false;
      }
    }
    this.subLoadingMore = false;
  }

  @Builder
  qualitySheet() {
    Column({ space: 8 }) {
      if (this.param.isLive === true) {
        ForEach(
          this.liveQualityOptions(),
          (opt: LiveQualityOption) => {
            Row({ space: 6 }) {
              Text(opt.desc !== '' ? opt.desc : liveQualityLabelOf(opt.qn))
                .fontSize(Tokens.fsBody)
                .fontWeight(this.currentLiveQn === opt.qn ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.currentLiveQn === opt.qn ? Tokens.accent : Tokens.fg)
              Blank()
              if (this.currentLiveQn === opt.qn) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(16)
                  .fontColor([Tokens.accent])
              }
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.currentLiveQn === opt.qn ? Tokens.accentSoft : Tokens.surface2)
            .onClick(() => {
              void this.switchLiveQuality(opt.qn);
            })
          },
          (opt: LiveQualityOption) => 'lqn_' + String(opt.qn) + '_' + (this.currentLiveQn === opt.qn ? '1' : '0')
        )
      } else {
        ForEach(
          this.streamBundle !== null && this.streamBundle.acceptQuality.length > 0
            ? this.streamBundle.acceptQuality
            : [80, 64, 32, 16],
          (qn: number) => {
            Row({ space: 6 }) {
              Text(qualityLabelOf(qn))
                .fontSize(Tokens.fsBody)
                .fontWeight(this.currentQuality === qn ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.currentQuality === qn ? Tokens.accent : Tokens.fg)
              if (isHdrQuality(qn)) {
                Text(qn === 126 ? 'Dolby' : 'HDR')
                  .fontSize(10)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.currentQuality === qn ? Tokens.accent : '#D97706')
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.currentQuality === qn ? Tokens.surface : '#24F59E0B')
              }
              if (isHdrQuality(qn) && !SafeArea.isDisplayHdrSupported()) {
                Text('SDR映射')
                  .fontSize(10)
                  .fontColor(Tokens.dim2)
                  .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface)
              }
              if (qn >= 112 && this.streamBundle !== null && this.streamBundle.dashVideos.length > 0 && !this.hasTrackForQuality(qn)) {
                Text('大会员')
                  .fontSize(10)
                  .fontColor(Tokens.dim2)
                  .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface)
              }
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
          (qn: number) => String(qn) + '_' + (this.currentQuality === qn ? '1' : '0')
        )
      }
    }
    .width('100%')
    .height('auto')
    .padding({ left: 18, right: 18, top: 6, bottom: Math.max(24, this.bottomInset + 14) })
  }

  @Builder
  speedSheet() {
    Column({ space: 10 }) {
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
        }, (sp: number) => String(sp) + '_' + (this.playbackSpeed === sp ? '1' : '0'))
      }
      .width('100%')
    }
    .width('100%')
    .height('auto')
    .padding({ left: 18, right: 18, top: 6, bottom: Math.max(24, this.bottomInset + 14) })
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

  private isGripLeft(): boolean {
    return SmartGrip.isLeft(this.smartGripOn, this.smartGripSide);
  }

  @Builder
  commentComposeSheet() {
    Column({ space: 12 }) {
      Row() {
        Text('发表评论')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([Tokens.dim])
        }
        .width(30)
        .height(30)
        .borderRadius(15)
        .backgroundColor(Tokens.surface2)
        .onClick(() => {
          this.commentComposeOpen = false;
        })
      }
      .width('100%')

      CommentPicStrip({
        pics: this.commentPics,
        uploading: this.commentUploading,
        onRemove: (idx: number) => {
          const next: UploadedDynPic[] = this.commentPics.slice();
          next.splice(idx, 1);
          this.commentPics = next;
        },
        onAddMore: () => {
          void this.pickMainCommentPics();
        }
      })

      if (this.commentEmoteOpen) {
        EmotePickerBar({
          onPick: (tok: string) => {
            this.commentDraft = this.commentDraft + tok;
          }
        })
      }

      Row({ space: 8 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.face_smiling'))
            .fontSize(19)
            .fontColor([this.commentEmoteOpen ? Tokens.accent : Tokens.dim])
        }
        .width(38)
        .height(38)
        .borderRadius(19)
        .backgroundColor(Tokens.surface2)
        .onClick(() => {
          Haptics.tick();
          this.commentEmoteOpen = !this.commentEmoteOpen;
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.picture_on_square'))
            .fontSize(18)
            .fontColor([(this.commentPics.length > 0 || this.commentUploading) ? Tokens.accent : Tokens.dim])
        }
        .width(38)
        .height(38)
        .borderRadius(19)
        .backgroundColor(this.commentPics.length > 0 ? Tokens.accentSoft : Tokens.surface2)
        .onClick(() => {
          Haptics.tap();
          void this.pickMainCommentPics();
        })

        TextInput({ text: this.commentDraft, placeholder: '发一条友善的评论...' })
          .layoutWeight(1)
          .height(42)
          .fontSize(Tokens.fsBody)
          .fontColor(Tokens.fg)
          .placeholderColor(Tokens.dim2)
          .backgroundColor(Tokens.surface2)
          .borderRadius(Tokens.rPill)
          .padding({ left: 14, right: 14 })
          .defaultFocus(true)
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
          .padding({ left: 16, right: 16, top: 10, bottom: 10 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.submitComment();
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 18, bottom: this.bottomInset + 20 })
  }

  @Builder
  dmComposeSheet() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text(this.param.isLive === true ? '发送直播弹幕' : '发射弹幕')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        if (this.param.isLive !== true) {
          Text('弹幕列表')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.surface2)
            .onClick(() => {
              this.dmSheetOpen = false;
              this.openDanmakuListSheet();
            })
        }
        Text('样式设置')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accent)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accentSoft)
          .onClick(() => {
            Haptics.tap();
            this.dmSheetOpen = false;
            this.dmSettingsSheetOpen = true;
          })
        Toggle({ type: ToggleType.Switch, isOn: this.danmakuOn })
          .selectedColor(Tokens.accent)
          .onChange((on: boolean) => {
            Haptics.toggle(on);
            this.danmakuOn = on;
            this.saveDanmakuPrefs();
            if (on && this.currentCid > 0) {
              const curSeg: number = Math.floor(this.currentMs / 360000) + 1;
              if (!this.loadedDmSegments.has(curSeg)) {
                void this.loadDanmakuSegment(this.currentCid, curSeg);
              }
            }
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // 弹幕位置与字号快捷选项
      Row({ space: 6 }) {
        Text('滚动')
          .fontSize(11.5)
          .fontWeight(this.dmSendMode === 1 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.dmSendMode === 1 ? Tokens.accentInk : Tokens.fg)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.dmSendMode === 1 ? Tokens.accent : Tokens.surface2)
          .onClick(() => { Haptics.tick(); this.dmSendMode = 1; })
        Text('顶部')
          .fontSize(11.5)
          .fontWeight(this.dmSendMode === 5 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.dmSendMode === 5 ? Tokens.accentInk : Tokens.fg)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.dmSendMode === 5 ? Tokens.accent : Tokens.surface2)
          .onClick(() => { Haptics.tick(); this.dmSendMode = 5; })
        if (this.param.isLive !== true) {
          Text('底部')
            .fontSize(11.5)
            .fontWeight(this.dmSendMode === 4 ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.dmSendMode === 4 ? Tokens.accentInk : Tokens.fg)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.dmSendMode === 4 ? Tokens.accent : Tokens.surface2)
            .onClick(() => { Haptics.tick(); this.dmSendMode = 4; })
          Blank()
          Text('小字')
            .fontSize(11.5)
            .fontWeight(this.dmSendFontSize === 18 ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.dmSendFontSize === 18 ? Tokens.accentInk : Tokens.fg)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.dmSendFontSize === 18 ? Tokens.accent : Tokens.surface2)
            .onClick(() => { Haptics.tick(); this.dmSendFontSize = 18; })
          Text('标准')
            .fontSize(11.5)
            .fontWeight(this.dmSendFontSize === 25 ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.dmSendFontSize === 25 ? Tokens.accentInk : Tokens.fg)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.dmSendFontSize === 25 ? Tokens.accent : Tokens.surface2)
            .onClick(() => { Haptics.tick(); this.dmSendFontSize = 25; })
        }
      }
      .width('100%')

      // 弹幕颜色色板
      Row({ space: 8 }) {
        ForEach(DANMAKU_SEND_COLORS, (clr: DanmakuSendColor) => {
          Stack({ alignContent: Alignment.Center }) {
            Row()
              .width(22)
              .height(22)
              .borderRadius(11)
              .backgroundColor(clr.hex)
              .border({
                width: this.dmSendColorDec === clr.dec ? 2 : 0.8,
                color: this.dmSendColorDec === clr.dec ? Tokens.accent : Tokens.line
              })
          }
          .width(26)
          .height(26)
          .borderRadius(13)
          .onClick(() => {
            Haptics.tick();
            this.dmSendColorDec = clr.dec;
          })
        }, (clr: DanmakuSendColor) => 'dmc_' + clr.dec + '_' + (this.dmSendColorDec === clr.dec ? '1' : '0'))
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceBetween)

      Row({ space: 8 }) {
        TextInput({
          text: this.dmDraft,
          placeholder: this.param.isLive === true ? '发条实时直播弹幕互动...' : '发条友善的弹幕见证当下...'
        })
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

  private isCurrentSeasonEpisode(ep: VideoSeasonEpisode): boolean {
    if (ep.cid > 0 && this.currentCid > 0) {
      return ep.cid === this.currentCid;
    }
    return ep.bvid !== '' && ep.bvid === this.currentBvid;
  }

  private seasonEpisodesHaveCover(): boolean {
    if (this.detail === null || this.detail.seasonEpisodes === undefined) {
      return false;
    }
    for (let i = 0; i < this.detail.seasonEpisodes.length; i++) {
      if (this.detail.seasonEpisodes[i].cover !== '') {
        return true;
      }
    }
    return false;
  }
  private currentSeasonEpisodeIndex(): number {
    if (this.detail === null || this.detail.seasonEpisodes === undefined) {
      return 0;
    }
    for (let i = 0; i < this.detail.seasonEpisodes.length; i++) {
      const ep: VideoSeasonEpisode = this.detail.seasonEpisodes[i];
      if (this.isCurrentSeasonEpisode(ep)) {
        return i;
      }
    }
    return 0;
  }

  private submitSubReply(): void {
    const raw: string = this.subReplyDraft.trim();
    if ((raw === '' && this.subReplyPics.length === 0) || this.subRoot === null) {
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
    const childTarget: CommentItem | null = this.subReplyTarget;
    const textPart: string = raw !== '' ? raw : '[图片]';
    const finalMsg: string = childTarget !== null ? ('回复 @' + childTarget.uname + ' :' + textPart) : textPart;
    const parentId: string = childTarget !== null ? childTarget.rpid : root.rpid;
    const pics: UploadedDynPic[] = this.subReplyPics.slice();
    Haptics.confirm();
    void BiliVideoApi.postComment(root.oid, root.type, finalMsg, root.rpid, parentId, pics).then((ok: boolean) => {
      if (ok) {
        this.subReplyDraft = '';
        this.subReplyPics = [];
        this.subReplyTarget = null;
        this.subEmoteOpen = false;
        Haptics.success();
        Toast.ok(pics.length > 0 ? '带图回复已发送' : '回复已发送');
        void BiliVideoApi.fetchSubComments(
          root.oid, root.type, root.rpid, 1, this.resolveCurrentOwnerMid(), this.resolveCurrentStaffMids()
        ).then((list: CommentItem[]) => {
          if (!this.pageDisposed && this.subRoot !== null && this.subRoot.rpid === root.rpid && list.length > 0) {
            this.subReplies = list;
            this.scheduleSubAvatarScan(list, true);
          }
        });
      } else {
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '发送回复失败');
      }
    });
  }

  @Builder
  episodeListSheet() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text(this.resolveActiveEpisodeSheetKind() === 'chapters'
              ? '章节'
              : (this.resolveActiveEpisodeSheetKind() === 'parts'
                ? '分P'
                : (this.detail !== null && this.detail.isBangumi === true ? '正片' : '合集')))
              .fontSize(10)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.accentInk)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(5)
              .backgroundColor(Tokens.accent)
            Text(this.resolveActiveEpisodeSheetKind() === 'chapters'
              ? (this.detail !== null ? this.detail.title : '视频章节分段')
              : (this.resolveActiveEpisodeSheetKind() === 'parts'
                ? (this.detail !== null ? this.detail.title : '分 P 选集')
                : (this.detail !== null ? (this.detail.seasonTitle ?? '视频合集') : '视频合集')))
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
          .width('100%')
          if (this.resolveActiveEpisodeSheetKind() === 'chapters') {
            Text('共 ' + this.viewPoints.length + ' 个章节' +
              (this.activeChapterIdx >= 0 ? (' · 当前第 ' + (this.activeChapterIdx + 1) + ' 节') : '') +
              ' · 点击直达进度')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
          } else if (this.resolveActiveEpisodeSheetKind() === 'parts' && this.detail !== null) {
            Text('当前播放 P' + (this.currentPartIndex() + 1) + ' / ' + this.detail.pages.length + ' · 切 P 从头起播')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
          } else if (this.detail !== null && this.detail.seasonEpisodes !== undefined) {
            Text('当前播放第 ' + (this.currentSeasonEpisodeIndex() + 1) + ' / ' + this.detail.seasonEpisodes.length + ' 集')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
          }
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
          this.episodeSheetOpen = false;
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 20, bottom: 6 })
      .alignItems(VerticalAlign.Center)

      if (this.pickerSheetTabCount() > 1) {
        Row({ space: 8 }) {
          if (this.hasMultiParts()) {
            Text('视频分P (' + (this.detail !== null ? this.detail.pages.length : 0) + ')')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.resolveActiveEpisodeSheetKind() === 'parts' ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.resolveActiveEpisodeSheetKind() === 'parts' ? Tokens.accent : Tokens.dim)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.resolveActiveEpisodeSheetKind() === 'parts' ? Tokens.accentSoft : Tokens.surface2)
              .onClick(() => {
                Haptics.tick();
                this.episodeSheetKind = 'parts';
              })
          }
          if (this.hasSeasonEpisodes()) {
            Text('所属合集 (' + (this.detail !== null && this.detail.seasonEpisodes !== undefined ? this.detail.seasonEpisodes.length : 0) + ')')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.resolveActiveEpisodeSheetKind() === 'season' ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.resolveActiveEpisodeSheetKind() === 'season' ? Tokens.accent : Tokens.dim)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.resolveActiveEpisodeSheetKind() === 'season' ? Tokens.accentSoft : Tokens.surface2)
              .onClick(() => {
                Haptics.tick();
                this.episodeSheetKind = 'season';
              })
          }
          if (this.hasChapters()) {
            Text('章节分段 (' + this.viewPoints.length + ')')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.resolveActiveEpisodeSheetKind() === 'chapters' ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.resolveActiveEpisodeSheetKind() === 'chapters' ? Tokens.accent : Tokens.dim)
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.resolveActiveEpisodeSheetKind() === 'chapters' ? Tokens.accentSoft : Tokens.surface2)
              .onClick(() => {
                Haptics.tick();
                this.episodeSheetKind = 'chapters';
              })
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16 })
      }

      if (this.resolveActiveEpisodeSheetKind() === 'chapters' && this.viewPoints.length > 0) {
        List({ space: 8 }) {
          ForEach(this.viewPoints, (vp: VideoViewPoint, vIdx: number) => {
            ListItem() {
              Row({ space: 10 }) {
                if (vp.imgUrl !== '') {
                  Stack({ alignContent: Alignment.BottomEnd }) {
                    Image(vp.imgUrl)
                      .width(88)
                      .height(50)
                      .borderRadius(Tokens.rSm)
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(Tokens.surface3)
                    Text(Format.duration(vp.fromSec))
                      .fontSize(9.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor('#FFFFFF')
                      .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                      .borderRadius(4)
                      .backgroundColor('#B3000000')
                      .margin({ right: 4, bottom: 4 })
                  }
                  .width(88)
                  .height(50)
                  .flexShrink(0)
                } else {
                  Text(Format.duration(vp.fromSec))
                    .fontSize(11)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(vIdx === this.activeChapterIdx ? Tokens.accentInk : Tokens.accent)
                    .textAlign(TextAlign.Center)
                    .constraintSize({ minWidth: 48 })
                    .padding({ left: 8, right: 8, top: 5, bottom: 5 })
                    .borderRadius(Tokens.rSm)
                    .backgroundColor(vIdx === this.activeChapterIdx ? Tokens.accent : Tokens.accentSoft)
                    .flexShrink(0)
                }

                Column({ space: 3 }) {
                  Text(String(vIdx + 1) + '. ' + vp.content)
                    .fontSize(Tokens.fsBody)
                    .fontWeight(vIdx === this.activeChapterIdx ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(vIdx === this.activeChapterIdx ? Tokens.accent : Tokens.fg)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(this.chapterRangeLabel(vp, vIdx))
                    .fontSize(11)
                    .fontColor(Tokens.dim2)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (vIdx === this.activeChapterIdx) {
                  Text('播放中')
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accent)
                    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accentSoft)
                    .flexShrink(0)
                }
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 9, bottom: 9 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(vIdx === this.activeChapterIdx ? Tokens.accentTintCard : Tokens.surface2)
              .border({ width: vIdx === this.activeChapterIdx ? 1 : 0, color: Tokens.accentTintBorder })
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .onClick(() => {
                this.seekToChapter(vp, true);
              })
            }
          }, (vp: VideoViewPoint, vIdx: number) => 'csheet_' + vIdx + '_' + vp.fromSec + '_' + (vIdx === this.activeChapterIdx ? '1' : '0'))
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 20 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
      } else if (this.resolveActiveEpisodeSheetKind() === 'parts' && this.detail !== null && this.detail.pages.length > 0) {
        List({ space: 8 }) {
          ForEach(this.detail.pages, (pt: VideoPagePart, ptIdx: number) => {
            ListItem() {
              Row({ space: 10 }) {
                Text('P' + String(pt.page > 0 ? pt.page : (ptIdx + 1)))
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(pt.cid === this.currentCid ? Tokens.accentInk : Tokens.dim)
                  .textAlign(TextAlign.Center)
                  .constraintSize({ minWidth: 32 })
                  .height(26)
                  .padding({ left: 6, right: 6 })
                  .borderRadius(13)
                  .backgroundColor(pt.cid === this.currentCid ? Tokens.accent : Tokens.surface2)

                Column({ space: 3 }) {
                  Text(pt.part !== '' ? pt.part : ('第 ' + String(pt.page > 0 ? pt.page : (ptIdx + 1)) + ' P'))
                    .fontSize(Tokens.fsBody)
                    .fontWeight(pt.cid === this.currentCid ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(pt.cid === this.currentCid ? Tokens.accent : Tokens.fg)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (pt.duration > 0) {
                    Text(Format.duration(pt.duration))
                      .fontSize(11)
                      .fontColor(Tokens.dim2)
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (pt.cid === this.currentCid) {
                  Text('播放中')
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accent)
                    .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accentSoft)
                }
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(pt.cid === this.currentCid ? Tokens.accentTintCard : Tokens.surface2)
              .border({ width: pt.cid === this.currentCid ? 1 : 0, color: Tokens.accentTintBorder })
              .onTouch((ev: TouchEvent) => {
                if (pt.cid !== this.currentCid && this.currentBvid !== '') {
                  if (ev.type === TouchType.Down) {
                    PlayPreloadCache.warmOnTouch(this.currentBvid, pt.cid, this.currentQuality);
                  } else if (ev.type === TouchType.Cancel) {
                    PlayPreloadCache.cancelTouchPrewarm(this.currentBvid, pt.cid);
                  }
                }
              })
              .onClick(() => {
                this.episodeSheetOpen = false;
                this.switchPart(pt);
              })
            }
          }, (pt: VideoPagePart, ptIdx: number) => 'psheet_' + ptIdx + '_' + pt.cid + '_' + (pt.cid === this.currentCid ? '1' : '0'))
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 20 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
      } else if (this.detail !== null && this.detail.seasonEpisodes !== undefined) {
        List({ space: 8, initialIndex: Math.max(0, this.currentSeasonEpisodeIndex() - 1) }) {
          ForEach(this.detail.seasonEpisodes, (ep: VideoSeasonEpisode, epIdx: number) => {
            ListItem() {
              Row({ space: 10 }) {
                Stack({ alignContent: Alignment.BottomEnd }) {
                  if (ep.cover !== '') {
                    Image(ep.cover)
                      .width('100%')
                      .height('100%')
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(Tokens.surface)
                  } else {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.play_circle'))
                        .fontSize(22)
                        .fontColor([Tokens.dim2])
                    }
                    .width('100%')
                    .height('100%')
                    .backgroundColor(Tokens.surface)
                  }

                  if (ep.cover !== '' && this.themeDark && this.darkCoverDim) {
                    Row()
                      .width('100%')
                      .height('100%')
                      .backgroundColor('#38000000')
                      .hitTestBehavior(HitTestMode.None)
                  }

                  if (ep.duration > 0) {
                    Row()
                      .width('100%')
                      .height(24)
                      .linearGradient({
                        angle: 180,
                        colors: [['#00000000', 0.0], ['#9E000000', 1.0]]
                      })
                      .hitTestBehavior(HitTestMode.None)

                    Text(Format.duration(ep.duration))
                      .fontSize(9.5)
                      .fontColor('#FFFFFF')
                      .padding({ left: 4.5, right: 4.5, top: 1, bottom: 1 })
                      .borderRadius(4)
                      .backgroundColor('#8C000000')
                      .margin({ right: 4, bottom: 4 })
                      .hitTestBehavior(HitTestMode.None)
                  }

                  Text(String(epIdx + 1))
                    .fontSize(9.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.isCurrentSeasonEpisode(ep) ? Tokens.accentInk : '#FFFFFF')
                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                    .borderRadius(5)
                    .backgroundColor(this.isCurrentSeasonEpisode(ep) ? Tokens.accent : '#99000000')
                    .position({ x: 4, y: 4 })
                    .hitTestBehavior(HitTestMode.None)

                  if (ep.badge !== undefined && ep.badge !== '') {
                    Text(ep.badge)
                      .fontSize(9)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#FFFFFF')
                      .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                      .borderRadius(4)
                      .backgroundColor(Tokens.accent)
                      .position({ right: 4, top: 4 })
                      .hitTestBehavior(HitTestMode.None)
                  }
                }
                .width(108)
                .height(66)
                .borderRadius(Tokens.rSm)
                .clip(true)
                .backgroundColor(Tokens.surface)
                .flexShrink(0)

                Column({ space: 4 }) {
                  Text(ep.title)
                    .fontSize(Tokens.fsBody)
                    .lineHeight(19)
                    .fontWeight(this.isCurrentSeasonEpisode(ep) ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.isCurrentSeasonEpisode(ep) ? Tokens.accent : Tokens.fg)
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')

                  Row({ space: 6 }) {
                    if (this.isCurrentSeasonEpisode(ep)) {
                      Text('播放中')
                        .fontSize(10)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.accent)
                        .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.accentSoft)
                    }
                    if (ep.viewCount !== undefined && ep.viewCount > 0) {
                      Row({ space: 3 }) {
                        SymbolGlyph($r('sys.symbol.play_circle'))
                          .fontSize(11)
                          .fontColor([Tokens.dim2])
                        Text(Format.count(ep.viewCount))
                          .fontSize(11)
                          .fontColor(Tokens.dim2)
                      }
                      .alignItems(VerticalAlign.Center)
                    } else if (!this.isCurrentSeasonEpisode(ep)) {
                      Text('第 ' + String(epIdx + 1) + ' 集')
                        .fontSize(11)
                        .fontColor(Tokens.dim2)
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                }
                .layoutWeight(1)
                .height(66)
                .justifyContent(FlexAlign.SpaceBetween)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .padding({ left: 8, right: 10, top: 8, bottom: 8 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(this.isCurrentSeasonEpisode(ep) ? Tokens.accentTintCard : Tokens.surface2)
              .border({ width: this.isCurrentSeasonEpisode(ep) ? 1 : 0, color: Tokens.accentTintBorder })
              .alignItems(VerticalAlign.Center)
              .onTouch((ev: TouchEvent) => {
                if (!this.isCurrentSeasonEpisode(ep) && ep.bvid !== '' && ep.cid > 0 &&
                  (this.detail === null || this.detail.isBangumi !== true)) {
                  if (ev.type === TouchType.Down) {
                    PlayPreloadCache.warmOnTouch(ep.bvid, ep.cid, this.currentQuality);
                  } else if (ev.type === TouchType.Cancel) {
                    PlayPreloadCache.cancelTouchPrewarm(ep.bvid, ep.cid);
                  }
                }
              })
              .onClick(() => {
                this.episodeSheetOpen = false;
                this.switchSeasonEpisode(ep);
              })
            }
          }, (ep: VideoSeasonEpisode, epIdx: number) => 'esheet_' + epIdx + '_' + ep.bvid + '_' + ep.cid + '_' + (this.isCurrentSeasonEpisode(ep) ? '1' : '0'))
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 20 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  subReplySheet() {
    Column({ space: 0 }) {
      // 紧凑单行顶栏：不重复展示楼主原文（避免超长原评挤占高度卡死滚动），直接全屏展示楼中楼回复
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(this.subRoot !== null ? ('回复 @' + PrefsStore.formatUpName(this.subRoot.mid, this.subRoot.uname)) : '全部回复')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.subRoot !== null) {
            Text('共 ' + Math.max(this.subRoot.replyCount, this.subReplies.length) + ' 条回复')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
          }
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
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .onClick(() => {
          this.subSheetOpen = false;
        })
      }
      .width('100%')
      .padding({ left: 18, right: 16, top: 20, bottom: 12 })
      .alignItems(VerticalAlign.Center)
      .border({ width: { bottom: 0.5 }, color: Tokens.lineSoft })

      if (this.subLoading && this.subReplies.length === 0 && !this.subForceShowRoot) {
        Column() {
          LoadingProgress().width(28).height(28).color(Tokens.accent)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.subReplies.length === 0 && !(this.subRoot !== null && (this.subForceShowRoot || PrefsStore.settings().subReplyShowRoot))) {
        Column() {
          Text('暂无回复，快来抢沙发吧')
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.dim2)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 12, scroller: this.subListScroller }) {
          if ((this.subForceShowRoot || PrefsStore.settings().subReplyShowRoot) && this.subRoot !== null) {
            ListItem() {
              Row({ space: 10 }) {
                Image(this.subRoot.avatar)
                  .width(34).height(34).borderRadius(17).objectFit(ImageFit.Cover).backgroundColor(Tokens.surface2)
                Column({ space: 4 }) {
                  Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
                    Text(PrefsStore.formatUpName(this.subRoot.mid, this.subRoot.uname) + '（楼主）')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .flexShrink(1)
                    if (this.isUpComment(this.subRoot)) {
                      Text('UP')
                        .fontSize(9.5)
                        .fontWeight(FontWeight.Bold)
                        .fontColor('#FFFFFF')
                        .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                        .borderRadius(4)
                        .backgroundColor(Tokens.accent)
                        .margin({ left: 5 })
                        .flexShrink(0)
                    }
                    if (this.highlightSubRpid !== '' && this.highlightSubRpid === this.subRoot.rpid) {
                      Text('定位评论')
                        .fontSize(9.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.accent)
                        .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                        .borderRadius(4)
                        .backgroundColor(Tokens.accentSoft)
                        .margin({ left: 5 })
                        .flexShrink(0)
                    }
                  }
                  .width('100%')
                  RichEmoteText({
                    content: this.subRoot.content,
                    fontSizeVal: Tokens.fsBody,
                    fontColorVal: Tokens.fg,
                    lineHeightVal: 20
                  })
                  if (this.subRoot.images !== undefined && this.subRoot.images.length > 0) {
                    CommentImageStrip({
                      images: this.subRoot.images,
                      thumbSize: 72,
                      keyPrefix: 'psubr_' + this.subRoot.rpid
                    })
                  }
                }
                .layoutWeight(1).alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .padding({ left: 18, right: 18, top: 10, bottom: 12 })
              .backgroundColor(this.highlightSubRpid !== '' && this.highlightSubRpid === this.subRoot.rpid ? Tokens.accentSoft : Tokens.surface2)
              .alignItems(VerticalAlign.Top)
            }
          }
          if (this.subReplies.length === 0 && !this.subLoading) {
            ListItem() {
              Column() {
                Text('暂无其他回复，在下方直接回复该评论')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.dim2)
              }
              .width('100%')
              .padding({ top: 32, bottom: 24 })
              .alignItems(HorizontalAlign.Center)
            }
          }
          ForEach(this.subReplies, (c: CommentItem, sIdx: number) => {
            ListItem() {
              if (this.isAiFolded(c, 'sub_' + c.rpid) && c.rpid !== this.highlightSubRpid) {
                Row() {
                  AiCommentFoldBar({
                    reason: c.aiBotReason ?? '',
                    score: c.aiBotScore ?? 0,
                    isRuleHit: c.aiBotRuleHit === true,
                    canBlock: c.mid > 0,
                    compact: true,
                    onExpand: () => { this.unfoldAiComment('sub_' + c.rpid); },
                    onBlock: () => { this.blockAiCommentUser(c); }
                  })
                }
                .width('100%')
                .padding({ left: 18, right: 18, top: 2, bottom: 2 })
              } else {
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
                      this.subSheetOpen = false;
                      const up: UpSpaceRouteParam = { mid: c.mid, name: c.uname, face: c.avatar };
                      this.stack.pushPathByName('up_space', up);
                    }
                  })
                Column({ space: 4 }) {
                  Row({ space: 6 }) {
                    Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
                      Text(PrefsStore.formatUpName(c.mid, c.uname))
                        .fontSize(Tokens.fsCaption)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.dim)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .flexShrink(1)
                      if (this.isUpComment(c)) {
                        Text('UP')
                          .fontSize(9.5)
                          .fontWeight(FontWeight.Bold)
                          .fontColor('#FFFFFF')
                          .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                          .borderRadius(4)
                          .backgroundColor(Tokens.accent)
                          .margin({ left: 5 })
                          .flexShrink(0)
                      }
                      if (c.level > 0) {
                        Text('LV' + c.level)
                          .fontSize(9.5)
                          .fontColor('#FFFFFF')
                          .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(Tokens.levelBg)
                          .margin({ left: 5 })
                          .flexShrink(0)
                      }
                      if (c.upLiked === true) {
                        Text('UP赞过')
                          .fontSize(9.5)
                          .fontColor(Tokens.accent)
                          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(Tokens.accentSoft)
                          .margin({ left: 5 })
                          .flexShrink(0)
                      }
                      if (this.highlightSubRpid !== '' && c.rpid === this.highlightSubRpid) {
                        Text('定位回复')
                          .fontSize(9.5)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.accent)
                          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(Tokens.accentSoft)
                          .margin({ left: 5 })
                          .flexShrink(0)
                      }
                    }
                    .layoutWeight(1)
                    Text(Format.relativeTime(c.ctime))
                      .fontSize(10.5)
                      .fontColor(Tokens.dim2)
                      .maxLines(1)
                      .flexShrink(0)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  RichEmoteText({
                    content: c.content,
                    fontSizeVal: Tokens.fsBody,
                    fontColorVal: Tokens.fg,
                    lineHeightVal: 20,
                    maxLinesVal: PrefsStore.settings().commentFoldLines > 0 && this.isLongCommentText(c.content) && !this.isCommentExpanded('sub_' + c.rpid)
                      ? PrefsStore.settings().commentFoldLines : 0
                  })

                  if (PrefsStore.settings().commentFoldLines > 0 && this.isLongCommentText(c.content)) {
                    Text(this.isCommentExpanded('sub_' + c.rpid) ? '收起' : '展开全文')
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.accent)
                      .padding({ top: 2, bottom: 2 })
                      .onClick(() => {
                        this.toggleCommentExpanded('sub_' + c.rpid);
                      })
                  }

                  if (c.images !== undefined && c.images.length > 0) {
                    CommentImageStrip({
                      images: c.images,
                      thumbSize: 72,
                      keyPrefix: 'psub_' + c.rpid
                    })
                  }

                  Row({ space: 14 }) {
                    if (PrefsStore.settings().swapCommentLikeDislike) {
                      Row() {
                        SymbolGlyph(c.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                          .fontSize(13.5)
                          .fontColor([c.isDisliked === true ? Tokens.accent : Tokens.dim2])
                      }
                      .padding({ top: 4, bottom: 4, left: 2, right: 6 })
                      .onClick(() => {
                        this.toggleSubReplyDislike(c, sIdx);
                      })
                    }

                    Row({ space: 4 }) {
                      SymbolGlyph(c.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                        .fontSize(13.5)
                        .fontColor([c.isLiked ? Tokens.accent : Tokens.dim2])
                      Text(c.likeCount > 0 ? Format.count(c.likeCount) : '赞')
                        .fontSize(11)
                        .fontColor(c.isLiked ? Tokens.accent : Tokens.dim2)
                    }
                    .padding({ top: 4, bottom: 4, right: 6 })
                    .onClick(() => {
                      this.toggleSubReplyLike(c, sIdx);
                    })

                    if (!PrefsStore.settings().swapCommentLikeDislike) {
                      Row() {
                        SymbolGlyph(c.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                          .fontSize(13.5)
                          .fontColor([c.isDisliked === true ? Tokens.accent : Tokens.dim2])
                      }
                      .padding({ top: 4, bottom: 4, left: 2, right: 6 })
                      .onClick(() => {
                        this.toggleSubReplyDislike(c, sIdx);
                      })
                    }

                    Text('回复')
                      .fontSize(11)
                      .fontColor(Tokens.dim2)
                      .padding({ top: 4, bottom: 4, left: 2, right: 6 })
                      .onClick(() => {
                        Haptics.tap();
                        this.subReplyTarget = c;
                      })

                    if (c.location !== '') {
                      Text(c.location.replace('IP属地：', ''))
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
              .padding({ left: 18, right: 18, top: 6, bottom: 6 })
              .backgroundColor(this.highlightSubRpid !== '' && c.rpid === this.highlightSubRpid ? Tokens.accentSoft : Color.Transparent)
              .alignItems(VerticalAlign.Top)
              .parallelGesture(
                LongPressGesture({ repeat: false, duration: 420 })
                  .onAction(() => {
                    if (Format.copyText(c.content)) {
                      Haptics.success();
                      Toast.ok('已复制回复内容');
                    }
                  })
              )
              }
            }
          }, (c: CommentItem) => c.rpid + '_' + (c.isLiked ? '1' : '0') + '_' + (c.isDisliked === true ? '1' : '0') + '_' + c.likeCount + '_' + (this.isCommentExpanded('sub_' + c.rpid) ? 'e' : 'c') + '_' + (this.isUpComment(c) ? 'u' : '') + (c.upLiked === true ? 'l' : '') + '_' + (this.highlightSubRpid === c.rpid ? 'hl' : '') + '_' + (this.isAiFolded(c, 'sub_' + c.rpid) ? ('af' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0) + (c.aiBotReason ?? '')) : 'an'))

          ListItem() {
            Row() {
              if (this.subLoadingMore) {
                LoadingProgress().width(18).height(18).color(Tokens.accent)
              } else if (!this.subHasMore) {
                Text('已显示全部回复').fontSize(11).fontColor(Tokens.dim2)
              }
            }
            .width('100%')
            .height(36)
            .justifyContent(FlexAlign.Center)
          }
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ top: 10, bottom: 8 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
        .onReachEnd(() => {
          void this.loadMoreSubReplies();
        })
      }

      // 底部快捷回复楼中楼输入框（支持回复楼主或指定子评论 + B 站表情选择）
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
              .onClick(() => {
                this.subReplyTarget = null;
              })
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
          onAddMore: () => {
            void this.pickSubCommentPics();
          }
        })
        if (this.subEmoteOpen) {
          EmotePickerBar({
            onPick: (tok: string) => {
              this.subReplyDraft = this.subReplyDraft + tok;
            }
          })
        }
        Row({ space: 8 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.face_smiling'))
              .fontSize(18)
              .fontColor([this.subEmoteOpen ? Tokens.accent : Tokens.dim])
          }
          .width(36)
          .height(36)
          .borderRadius(18)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            Haptics.tick();
            this.subEmoteOpen = !this.subEmoteOpen;
          })

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.picture_on_square'))
              .fontSize(17)
              .fontColor([(this.subReplyPics.length > 0 || this.subReplyUploading) ? Tokens.accent : Tokens.dim])
          }
          .width(36)
          .height(36)
          .borderRadius(18)
          .backgroundColor(this.subReplyPics.length > 0 ? Tokens.accentSoft : Tokens.surface2)
          .onClick(() => {
            Haptics.tap();
            void this.pickSubCommentPics();
          })

          TextInput({
            text: this.subReplyDraft,
            placeholder: this.subReplyTarget !== null
              ? ('回复 @' + this.subReplyTarget.uname + '...')
              : (this.subRoot !== null ? ('回复 @' + this.subRoot.uname + '...') : '发表回复...')
          })
            .layoutWeight(1)
            .height(38)
            .fontSize(Tokens.fsBody)
            .fontColor(Tokens.fg)
            .placeholderColor(Tokens.dim2)
            .backgroundColor(Tokens.surface2)
            .borderRadius(Tokens.rPill)
            .padding({ left: 14, right: 14 })
            .onChange((v: string) => {
              this.subReplyDraft = v;
            })
            .onSubmit(() => {
              this.submitSubReply();
            })

          Text('发送')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accentInk)
            .padding({ left: 14, right: 14, top: 9, bottom: 9 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accent)
            .onClick(() => {
              this.submitSubReply();
            })
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 20 })
      .border({ width: { top: 0.5 }, color: Tokens.lineSoft })
    }
    .width('100%')
    .height('100%')
  }

  private sheetViewportWidthVp(): number {
    if (this.isFullscreen && this.stageW > 100) {
      return Math.round(this.stageW);
    }
    return this.winWidthVp > 100 ? this.winWidthVp : 390;
  }

  private sheetViewportHeightVp(): number {
    if (this.isFullscreen && this.stageH > 100) {
      return Math.round(this.stageH);
    }
    return this.winHeightVp > 100 ? this.winHeightVp : 844;
  }

  /**
   * 播放工具类半模态统一配置：
   * - 横屏宽窗（w >= 600 && w > h）使用原生 SheetType.SIDE 右侧全高抽屉，彻底消除居中弹窗矮窗与下拉手势冲突；
   * - 宽屏竖态（折叠屏展开/平板竖屏）使用 SheetType.CENTER + FIT_CONTENT；
   * - 竖屏手机使用 SheetType.BOTTOM + 明确数值高度（上方留出播放器画幅），并完全交由 bindSheet 内置 SheetScroll 单层滚动。
   */
  private toolSheetOpts(
    onDisappear: () => void,
    titleText?: string,
    portraitMaxVp: number = 540,
    portraitRatio: number = 0.66
  ): SheetOptions {
    const w: number = this.sheetViewportWidthVp();
    const h: number = this.sheetViewportHeightVp();
    const landscapeSide: boolean = this.isFullscreen && w >= 600 && w > h;
    const portraitHeightVp: number = h < 460
      ? Math.max(220, Math.round(h * 0.86))
      : (w < 600 && w > h
        ? Math.max(220, Math.round(h * 0.86))
        : Math.max(260, Math.min(portraitMaxVp, Math.round(h * portraitRatio))));
    const sheetH: SheetSize | Length = landscapeSide ? SheetSize.LARGE : portraitHeightVp;
    const hasTitle: boolean = titleText !== undefined && titleText !== '';
    const opts: SheetOptions = Mat.sheetOpts(this.hdsOn, sheetH, onDisappear, hasTitle, !landscapeSide);
    if (landscapeSide) {
      opts.height = undefined;
      opts.preferType = SheetType.SIDE;
      opts.width = Math.max(320, Math.min(400, Math.round(w * 0.52)));
    } else {
      opts.preferType = SheetType.BOTTOM;
    }
    if (hasTitle && titleText !== undefined) {
      opts.title = { title: titleText };
    }
    return opts;
  }

  /** 轻量选择类面板（画质 / 倍速）：全屏横屏右侧抽屉，其余统一底部展开与手机端保持一致 */
  private compactSheetOpts(onDisappear: () => void, titleText: string): SheetOptions {
    const w: number = this.sheetViewportWidthVp();
    const h: number = this.sheetViewportHeightVp();
    const landscapeSide: boolean = this.isFullscreen && w >= 600 && w > h;
    const opts: SheetOptions = Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, onDisappear, true, !landscapeSide);
    if (landscapeSide) {
      opts.height = undefined;
      opts.preferType = SheetType.SIDE;
      opts.width = Math.max(300, Math.min(360, Math.round(w * 0.46)));
    } else {
      opts.preferType = SheetType.BOTTOM;
    }
    opts.title = { title: titleText };
    return opts;
  }

  /** 短输入表单类弹窗（发射弹幕 / 笔记 / 评论输入 / 收藏 / 粉丝牌 / 下载）：统一底部展开，与手机端一致 */
  private modalFitSheetOpts(onDisappear: () => void): SheetOptions {
    const opts: SheetOptions = Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, onDisappear, false, true);
    opts.preferType = SheetType.BOTTOM;
    return opts;
  }

  /** 长列表固定顶底栏面板（楼中楼评论 / 合集选集）：全屏横屏右侧全高抽屉，其余统一底部展开 */
  private listSheetOpts(onDisappear: () => void, portraitRatio: number): SheetOptions {
    const w: number = this.sheetViewportWidthVp();
    const h: number = this.sheetViewportHeightVp();
    const landscapeSide: boolean = this.isFullscreen && w >= 600 && w > h;
    const targetH: SheetSize | Length = landscapeSide
      ? SheetSize.LARGE
      : (h < 460
        ? Math.max(220, Math.round(h * 0.86))
        : Math.max(300, Math.min(640, Math.round(h * portraitRatio))));
    const opts: SheetOptions = Mat.sheetOpts(this.hdsOn, targetH, onDisappear, false, !landscapeSide);
    if (landscapeSide) {
      opts.height = undefined;
      opts.preferType = SheetType.SIDE;
      opts.width = Math.max(360, Math.min(440, Math.round(w * 0.52)));
    } else {
      opts.preferType = SheetType.BOTTOM;
    }
    return opts;
  }

  @Builder
  dmSettingsSheet() {
    DanmakuQuickPanel({
      isLive: this.param.isLive === true,
      isStory: false,
      bottomInset: this.bottomInset,
      onSettingsChanged: () => {
        this.syncDanmakuStateFromPrefs();
      }
    })
  }

  @Builder
  dmListSheet() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text('弹幕列表')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Text('已加载 ' + String(this.danmakus.length) + ' 条 · 点按时间跳转，右侧可点赞互动')
            .fontSize(11)
            .fontColor(Tokens.dim2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('发弹幕')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tap();
            this.dmListSheetOpen = false;
            this.dmSheetOpen = true;
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 8 }) {
        Row({ space: 4 }) {
          Text('当前附近')
            .fontSize(11.5)
            .fontWeight(this.dmListFilter === 'near' ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.dmListFilter === 'near' ? Tokens.accentInk : Tokens.dim)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.dmListFilter === 'near' ? Tokens.accent : Tokens.surface2)
            .onClick(() => {
              Haptics.tick();
              this.dmListFilter = 'near';
              this.dmListAnchorMs = this.currentMs;
              this.fetchDanmakuLikeStatsBatch(this.visibleDanmakuListItems().slice(0, 36));
            })
          Text('全部时间')
            .fontSize(11.5)
            .fontWeight(this.dmListFilter === 'all' ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.dmListFilter === 'all' ? Tokens.accentInk : Tokens.dim)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.dmListFilter === 'all' ? Tokens.accent : Tokens.surface2)
            .onClick(() => {
              Haptics.tick();
              this.dmListFilter = 'all';
              this.fetchDanmakuLikeStatsBatch(this.visibleDanmakuListItems().slice(0, 36));
            })
        }

        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(13)
            .fontColor([Tokens.dim2])
          TextInput({ text: this.dmListQuery, placeholder: '搜索弹幕...' })
            .layoutWeight(1)
            .height(30)
            .fontSize(12)
            .fontColor(Tokens.fg)
            .placeholderColor(Tokens.dim2)
            .backgroundColor(Color.Transparent)
            .padding({ left: 0, right: 0 })
            .onChange((v: string) => {
              this.dmListQuery = v;
              this.fetchDanmakuLikeStatsBatch(this.visibleDanmakuListItems().slice(0, 24));
            })
          if (this.dmListQuery !== '') {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize(11)
              .fontColor([Tokens.dim2])
              .padding(3)
              .onClick(() => {
                this.dmListQuery = '';
                this.fetchDanmakuLikeStatsBatch(this.visibleDanmakuListItems().slice(0, 24));
              })
          }
        }
        .layoutWeight(1)
        .padding({ left: 10, right: 8 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(Tokens.surface2)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.dmListLoading && this.danmakus.length === 0) {
        Column({ space: 8 }) {
          LoadingProgress().width(28).height(28).color(Tokens.accent)
          Text('正在加载弹幕列表...').fontSize(Tokens.fsCaption).fontColor(Tokens.dim2)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.visibleDanmakuListItems().length === 0) {
        Column({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.message')).fontSize(28).fontColor([Tokens.dim2])
          Text(this.danmakus.length === 0 ? '当前视频暂无已加载弹幕' : '没有匹配的弹幕内容')
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.dim2)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 8 }) {
          ForEach(this.visibleDanmakuListItems(), (dm: DanmakuItem) => {
            ListItem() {
              Row({ space: 8 }) {
                Text(Format.durationMs(dm.progressMs))
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                  .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                  .borderRadius(Tokens.rSm)
                  .backgroundColor(Tokens.accentSoft)
                  .flexShrink(0)
                  .onClick(() => {
                    Haptics.tick();
                    this.seekAndSync(dm.progressMs, false);
                    Toast.info('已跳转至 ' + Format.durationMs(dm.progressMs));
                  })

                Row()
                  .width(6)
                  .height(6)
                  .borderRadius(3)
                  .backgroundColor(this.dmDotColor(dm.colorHex))
                  .flexShrink(0)

                Text(dm.content)
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.fg)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                  .onClick(() => {
                    if (Format.copyText(dm.content)) {
                      Haptics.soft();
                      Toast.ok('已复制弹幕内容');
                    }
                  })

                if (this.canLikeDanmaku(dm)) {
                  Row({ space: 4 }) {
                    SymbolGlyph(this.isDanmakuLiked(dm)
                      ? $r('sys.symbol.hand_thumbsup_fill')
                      : $r('sys.symbol.hand_thumbsup'))
                      .fontSize(13.5)
                      .fontColor([this.isDanmakuLiked(dm) ? Tokens.accentInk : Tokens.dim])
                    if (this.danmakuLikeCount(dm) > 0) {
                      Text(Format.count(this.danmakuLikeCount(dm)))
                        .fontSize(11)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.isDanmakuLiked(dm) ? Tokens.accentInk : Tokens.dim)
                    } else {
                      Text(this.isDanmakuLiked(dm) ? '已赞' : '赞')
                        .fontSize(11)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.isDanmakuLiked(dm) ? Tokens.accentInk : Tokens.dim)
                    }
                  }
                  .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.isDanmakuLiked(dm) ? Tokens.accent : Tokens.surface2)
                  .flexShrink(0)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                  .onClick(() => {
                    this.toggleDanmakuLike(dm);
                  })
                }
              }
              .width('100%')
              .padding({ left: 10, right: 10, top: 9, bottom: 9 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .alignItems(VerticalAlign.Center)
            }
          }, (dm: DanmakuItem, idx: number) => dm.id + '_' + String(dm.progressMs) + '_' + String(idx))
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)
        .onScrollIndex((start: number, end: number) => {
          const curItems: DanmakuItem[] = this.visibleDanmakuListItems();
          if (curItems.length > 0 && end >= start) {
            const from: number = Math.max(0, start);
            const to: number = Math.min(curItems.length, end + 6);
            this.fetchDanmakuLikeStatsBatch(curItems.slice(from, to));
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: this.bottomInset + 16 })
  }

  private buildCastRequest(): CastMediaRequest {
    const d: VideoDetailModel | null = this.detail;
    const durSec: number = this.durationMs > 0
      ? Math.floor(this.durationMs / 1000)
      : (d !== null ? d.duration : this.param.duration);
    const rid: number = this.liveRealRoomId > 0 ? this.liveRealRoomId : (this.param.roomId ?? 0);
    return {
      bvid: this.currentBvid,
      aid: d !== null && d.aid > 0 ? d.aid : this.param.aid,
      cid: this.currentCid,
      title: d !== null && d.title !== '' ? d.title : this.param.title,
      cover: d !== null && d.cover !== '' ? d.cover : this.param.cover,
      durationSec: durSec,
      startSec: Math.floor(this.currentMs / 1000),
      qn: this.currentQuality,
      danmaku: this.danmakuOn,
      isLive: this.param.isLive === true,
      roomId: rid,
      epId: this.currentEpId > 0 ? this.currentEpId : (this.param.epId ?? 0),
      seasonId: d !== null && (d.seasonId ?? 0) > 0 ? (d.seasonId ?? 0) : (this.param.seasonId ?? 0),
      fallbackDirectUrl: this.streamBundle !== null ? this.streamBundle.durlFallbackUrl : ''
    };
  }

  private openCastSheet(): void {
    Haptics.tap();
    this.castSheetOpen = true;
    void CastManager.shared().scanDevices();
    if (this.avCtrl !== null) {
      this.castSessionReady = this.avCtrl.getAvSession() !== null && this.avCtrl.getAvSessionType() === 'video';
      void this.avCtrl.ensureSessionReady(true).then((sess: avSession.AVSession | null) => {
        if (!this.pageDisposed) {
          this.castSessionReady = true;
          // 若系统播控已在远端投播态（例如镜像转投播或上次未断开），主动检测同步
          if (sess !== null && CastManager.shared().snapshot().protocol === 'none') {
            try {
              const outDev: avSession.OutputDeviceInfo = sess.getOutputDeviceSync();
              if (outDev.devices !== undefined && outDev.devices.length > 0 &&
                outDev.devices[0].castCategory === avSession.AVCastCategory.CATEGORY_REMOTE) {
                if (this.avCtrl !== null) {
                  this.avCtrl.pause();
                  this.avCtrl.setRemoteCastActive(true);
                }
                void CastManager.shared().handleSystemOutputDeviceChange(
                  sess,
                  avSession.ConnectionState.STATE_CONNECTED,
                  outDev,
                  this.buildCastRequest()
                );
              }
            } catch (_ge) {
            }
          }
        }
      });
    } else {
      this.castSessionReady = true;
    }
  }

  @Builder
  systemCastPickerCard() {
    Row({ space: 12 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.TV_tv'))
          .fontSize(18)
          .fontColor([Tokens.accent])
      }
      .width(34)
      .height(34)
      .borderRadius(17)
      .backgroundColor(Tokens.accentSoft)

      Column({ space: 2 }) {
        Text('系统投播（Cast+ / 智慧屏 / DLNA）')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text('点击呼出系统投播列表，自动代理防 403')
          .fontSize(11)
          .fontColor(Tokens.dim2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(14)
        .fontColor([Tokens.dim2])
    }
    .width('100%')
    .height('100%')
    .padding({ left: 12, right: 12 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(Tokens.surface2)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  castSheet() {
    Column({ space: 14 }) {
      // 1. 正在投屏时的遥控面板（播放/暂停/进度/音量/云视听小电视弹幕/断开）
      if (this.castState.protocol !== 'none' && this.castState.activeDeviceName !== '') {
        Column({ space: 12 }) {
          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.TV_tv_fill'))
              .fontSize(20)
              .fontColor([Tokens.accent])
            Column({ space: 2 }) {
              Text(this.castState.activeDeviceName)
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.fg)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.castState.statusText)
                .fontSize(11)
                .fontColor(Tokens.accent)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Text('退出投屏')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.err)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.surface)
              .onClick(() => {
                Haptics.soft();
                if (this.avCtrl !== null) {
                  this.avCtrl.setRemoteCastActive(false);
                }
                void CastManager.shared().stopCasting();
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (this.castState.durationSec > 0) {
            Row({ space: 8 }) {
              Text(Format.duration(this.castState.positionSec))
                .fontSize(11)
                .fontColor(Tokens.dim2)
              Slider({
                value: this.castState.positionSec,
                min: 0,
                max: Math.max(1, this.castState.durationSec),
                style: SliderStyle.OutSet
              })
                .layoutWeight(1)
                .selectedColor(Tokens.accent)
                .onChange((val: number, mode: SliderChangeMode) => {
                  if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                    void CastManager.shared().seekToSec(val);
                  }
                })
              Text(Format.duration(this.castState.durationSec))
                .fontSize(11)
                .fontColor(Tokens.dim2)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }

          Row({ space: 8 }) {
            Text(this.castState.playing ? '暂停' : '播放')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
              .layoutWeight(1)
              .textAlign(TextAlign.Center)
              .padding({ top: 9, bottom: 9 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .onClick(() => {
                Haptics.tap();
                void CastManager.shared().togglePlayPause();
              })

            Text('音量 -')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.fg)
              .padding({ left: 12, right: 12, top: 9, bottom: 9 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.surface)
              .onClick(() => {
                Haptics.tick();
                void CastManager.shared().adjustVolume(-10);
              })

            Text('音量 +')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.fg)
              .padding({ left: 12, right: 12, top: 9, bottom: 9 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.surface)
              .onClick(() => {
                Haptics.tick();
                void CastManager.shared().adjustVolume(10);
              })

            if (this.castState.protocol === 'nva') {
              Text(this.castState.danmakuOn ? '弹幕开' : '弹幕关')
                .fontSize(Tokens.fsCaption)
                .fontColor(this.castState.danmakuOn ? Tokens.accent : Tokens.dim)
                .padding({ left: 10, right: 10, top: 9, bottom: 9 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.castState.danmakuOn ? Tokens.accentSoft : Tokens.surface)
                .onClick(() => {
                  Haptics.tick();
                  void CastManager.shared().toggleTvDanmaku();
                })
            }
          }
          .width('100%')
        }
        .width('100%')
        .padding(14)
        .borderRadius(Tokens.rCard)
        .backgroundColor(Tokens.accentTintCard)
        .border({ width: 1, color: Tokens.accentTintBorder })
      }

      // 2. 华为系统投播入口（待 AVSession 激活并声明 url-cast 后再挂载，避免空设备列表）
      if (this.castSessionReady) {
        AVCastPicker({
          sessionType: 'video',
          pickerStyle: AVCastPickerStyle.STYLE_PANEL,
          normalColor: Tokens.accent,
          activeColor: Tokens.accent,
          customPicker: () => this.systemCastPickerCard()
        })
          .width('100%')
          .height(60)
      } else {
        Row() {
          this.systemCastPickerCard()
        }
        .width('100%')
        .height(60)
        .opacity(0.75)
      }

      // 3. 局域网设备列表（自动识别云视听小电视 + 标准 DLNA 电视）
      Column({ space: 8 }) {
        Row({ space: 8 }) {
          Text('局域网设备')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
          if (this.castState.lanIp !== '') {
            Text('本机 ' + this.castState.lanIp)
              .fontSize(11)
              .fontColor(Tokens.dim2)
          }
          Blank()
          Text(this.castState.scanning ? '扫描中...' : '刷新')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
            .onClick(() => {
              Haptics.tap();
              void CastManager.shared().scanDevices();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.castState.scanning && this.castState.devices.length === 0) {
          Row({ space: 8 }) {
            LoadingProgress().width(18).height(18).color(Tokens.accent)
            Text('正在搜索电视设备...').fontSize(Tokens.fsCaption).fontColor(Tokens.dim2)
          }
          .width('100%')
          .padding({ top: 14, bottom: 14 })
          .justifyContent(FlexAlign.Center)
        } else if (this.castState.devices.length === 0) {
          Text(this.castState.statusText !== '' ? this.castState.statusText : '未发现设备，请确保手机与电视在同一 Wi-Fi')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
            .width('100%')
            .padding({ top: 8, bottom: 8 })
        } else {
          if (this.castState.protocol === 'none' && this.castState.statusText !== '') {
            Text(this.castState.statusText)
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
              .width('100%')
              .padding({ bottom: 2 })
          }
          ForEach(this.castState.devices, (dev: CastDevice) => {
            Row({ space: 10 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.TV_tv'))
                  .fontSize(18)
                  .fontColor([dev.isBiliTv ? Tokens.accent : Tokens.fg])
              }
              .width(36)
              .height(36)
              .borderRadius(18)
              .backgroundColor(dev.isBiliTv ? Tokens.accentSoft : Tokens.surface)

              Column({ space: 2 }) {
                Row({ space: 6 }) {
                  Text(dev.name)
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(dev.isBiliTv ? '云视听小电视' : 'DLNA')
                    .fontSize(9.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(dev.isBiliTv ? Tokens.accentInk : Tokens.dim)
                    .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(dev.isBiliTv ? Tokens.accent : Tokens.surface)
                }
                Text(dev.host + (dev.modelName !== '' ? (' · ' + dev.modelName) : ''))
                  .fontSize(11)
                  .fontColor(Tokens.dim2)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Text(this.castState.connectingDeviceId === dev.id ? '连接中...' : '投屏')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accent)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accentSoft)
            }
            .width('100%')
            .padding(11)
            .borderRadius(Tokens.rMd)
            .backgroundColor(Tokens.surface2)
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
            .onClick(() => {
              if (this.castState.connectingDeviceId !== '') {
                return;
              }
              Haptics.confirm();
              if (this.avCtrl !== null) {
                this.avCtrl.pause();
              }
              void CastManager.shared().castToDevice(dev, this.buildCastRequest()).then((ok: boolean) => {
                if (ok) {
                  if (this.avCtrl !== null) {
                    this.avCtrl.setRemoteCastActive(true);
                  }
                  Haptics.success();
                  Toast.ok('已投屏到 ' + dev.name);
                } else {
                  const errTip: string = CastManager.shared().snapshot().statusText;
                  Toast.err(errTip !== '' ? errTip : '投屏失败');
                }
              });
            })
          }, (dev: CastDevice) => dev.id + '_' + dev.host + '_' + (this.castState.connectingDeviceId === dev.id ? '1' : '0'))
        }
      }
      .width('100%')

      // 4. 手动输入电视 IP（路由器隔离组播兜底）+ 复制投屏诊断日志
      Row({ space: 8 }) {
        TextInput({ text: this.castManualIp, placeholder: '输入电视 IP（如 192.168.1.8 或 IP:端口）' })
          .layoutWeight(1)
          .height(36)
          .fontSize(12.5)
          .placeholderFont({ size: 12 })
          .fontColor(Tokens.fg)
          .placeholderColor(Tokens.dim2)
          .backgroundColor(Tokens.surface2)
          .borderRadius(Tokens.rPill)
          .padding({ left: 12, right: 12 })
          .onChange((v: string) => { this.castManualIp = v; })
        Text('添加')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 14, right: 14, top: 8, bottom: 8 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .onClick(() => {
            const ip: string = this.castManualIp.trim();
            if (ip === '') {
              return;
            }
            Haptics.tap();
            void CastManager.shared().addManualDevice(ip).then(() => {
              this.castManualIp = '';
              Toast.ok('已添加设备，点击即可投屏');
            });
          })
      }
      .width('100%')

      Row() {
        Text('复制投屏诊断日志')
          .fontSize(11.5)
          .fontColor(Tokens.dim2)
          .padding({ top: 4, bottom: 4 })
          .onClick(() => {
            const logs: string = CastManager.shared().getDiagnosticLogs();
            if (Format.copyText(logs !== '' ? logs : '暂无投屏日志')) {
              Haptics.tick();
              Toast.ok('已复制投屏诊断日志');
            }
          })
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
    }
    .width('100%')
    .height('auto')
    .padding({ left: 18, right: 18, top: 6, bottom: Math.max(24, this.bottomInset + 14) })
  }

  @Builder
  moreOptionsSheet() {
    Column({ space: 16 }) {
      // 1. 画面比例（6 档无拉伸适配）
      Column({ space: 8 }) {
        Row() {
          Text('画面比例').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
          Blank()
          Text(this.videoW + ' × ' + this.videoH).fontSize(11).fontColor(Tokens.dim2)
        }.width('100%')
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(ASPECT_MODES, (m: string) => {
            Text(this.aspectLabelOf(m))
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.aspectMode === m ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.aspectMode === m ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.aspectMode === m ? Tokens.accent : Tokens.surface2)
              .onClick(() => {
                this.applyAspectMode(m);
              })
          }, (m: string) => m + '_' + (this.aspectMode === m ? '1' : '0'))
        }.width('100%')
      }.width('100%')

      // 2. 快捷功能格（独立 @Component 确保点击切换高亮态实时刷新）
      Column() {
        Flex({ wrap: FlexWrap.Wrap }) {
          PlayerMoreToolTile({
            sym: $r('sys.symbol.TV_tv'),
            label: this.castState.protocol !== 'none' ? '投屏中' : '投屏电视',
            active: this.castState.protocol !== 'none',
            onTap: () => {
              this.moreSheetOpen = false;
              this.openCastSheet();
            }
          })
          PlayerMoreToolTile({
            sym: $r('sys.symbol.headphones'),
            label: this.audioOnlyMode ? '返回画面' : '听视频',
            active: this.audioOnlyMode,
            onTap: () => {
              this.moreSheetOpen = false;
              void this.toggleAudioOnlyMode();
            }
          })
          PlayerMoreToolTile({
            sym: $r('sys.symbol.arrow_clockwise'),
            label: this.vrModeActive ? '退出全景' : '360°全景',
            active: this.vrModeActive,
            onTap: () => {
              this.moreSheetOpen = false;
              this.toggleVrMode();
            }
          })
          PlayerMoreToolTile({
            sym: $r('sys.symbol.arrow_left_arrow_right'),
            label: '镜像翻转',
            active: this.videoMirrored,
            onTap: () => {
              Haptics.tick();
              this.videoMirrored = !this.videoMirrored;
              this.vrCtrl.setMirrored(this.videoMirrored);
              Toast.info(this.videoMirrored ? '已开启画面水平镜像' : '已关闭画面镜像');
            }
          })
          PlayerMoreToolTile({
            sym: $r('sys.symbol.gearshape'),
            label: '弹幕设置',
            active: false,
            onTap: () => {
              this.moreSheetOpen = false;
              this.dmSettingsSheetOpen = true;
            }
          })
          if (this.param.isLive !== true) {
            PlayerMoreToolTile({
              sym: $r('sys.symbol.message'),
              label: '弹幕列表',
              active: false,
              onTap: () => {
                this.moreSheetOpen = false;
                this.openDanmakuListSheet();
              }
            })
          }
          PlayerMoreToolTile({
            sym: $r('sys.symbol.picture_on_square'),
            label: '应用内小窗',
            active: false,
            onTap: () => {
              this.moreSheetOpen = false;
              void this.openInAppMiniWindow();
            }
          })
          PlayerMoreToolTile({
            sym: $r('sys.symbol.picture_on_square'),
            label: '系统画中画',
            active: false,
            onTap: () => {
              this.moreSheetOpen = false;
              this.triggerPiP();
            }
          })
          PlayerMoreToolTile({
            sym: $r('sys.symbol.rectangle_on_rectangle'),
            label: this.autoSystemPipEnabled ? '自动画中画' : '退后台浮窗',
            active: this.autoSystemPipEnabled,
            onTap: () => {
              this.toggleAutoSystemPipSetting();
            }
          })
          PlayerMoreToolTile({
            sym: $r('sys.symbol.link'),
            label: '复制链接',
            active: false,
            onTap: () => {
              const rid: number = this.liveRealRoomId > 0 ? this.liveRealRoomId : (this.param.roomId ?? 0);
              const link: string = this.param.isLive === true
                ? ('https://live.bilibili.com/' + String(rid))
                : ('https://www.bilibili.com/video/' + this.currentBvid);
              if (Format.copyText(link)) {
                Haptics.success();
                Toast.ok(this.param.isLive === true ? '已复制直播间链接' : '已复制视频链接');
              }
              this.moreSheetOpen = false;
            }
          })
          PlayerMoreToolTile({
            sym: $r('sys.symbol.picture_on_square'),
            label: '看高清封面',
            active: false,
            onTap: () => {
              const cov: string = this.detail !== null && this.detail.cover !== '' ? this.detail.cover : this.param.cover;
              if (cov !== '') {
                this.moreSheetOpen = false;
                HeroTransition.openBigImage(this.getUIContext(), cov, '', 0);
              }
            }
          })
        }.width('100%')
      }.width('100%')

      // 2.5 360° 全景 / VR 投影与陀螺仪控制（全景模式下展示）
      if (this.vrModeActive) {
        Column({ space: 8 }) {
          Row() {
            Text('360° 全景视角').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
            Blank()
            Text('视场角 ' + Math.round(this.vrFovDeg) + '°').fontSize(11).fontColor(Tokens.dim2)
          }.width('100%')
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach([VR_PROJ_SPHERE, VR_PROJ_PLANET, VR_PROJ_DUAL_EYE], (pm: number) => {
              Text(vrProjectionLabel(pm))
                .fontSize(Tokens.fsCaption)
                .fontWeight(this.vrProjectionMode === pm ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.vrProjectionMode === pm ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.vrProjectionMode === pm ? Tokens.accent : Tokens.surface2)
                .onClick(() => {
                  this.setVrProjection(pm);
                })
            }, (pm: number) => 'vrp_' + pm + '_' + (this.vrProjectionMode === pm ? '1' : '0'))
            Text(this.vrGyroOn ? '陀螺仪：开' : '陀螺仪：关')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.vrGyroOn ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.vrGyroOn ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.vrGyroOn ? Tokens.accent : Tokens.surface2)
              .onClick(() => {
                this.toggleVrGyro();
              })
            Text('视角回正')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.fg)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.surface2)
              .onClick(() => {
                this.recenterVrView();
              })
          }.width('100%')
        }.width('100%')
      }

      // 3. CC / AI 外挂双语字幕切换与 SRT / VTT 导出
      if (this.subtitleTracks.length > 0) {
        Column({ space: 8 }) {
          Row() {
            Text('CC / AI 双语字幕').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
            Blank()
            if (this.subtitleCues.length > 0) {
              Row({ space: 6 }) {
                Text('导出 SRT')
                  .fontSize(11)
                  .fontColor(Tokens.accent)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .onClick(() => { this.exportSubtitles('srt'); })
                Text('导出 VTT')
                  .fontSize(11)
                  .fontColor(Tokens.accent)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .onClick(() => { this.exportSubtitles('vtt'); })
              }
            }
          }.width('100%')

          Flex({ wrap: FlexWrap.Wrap }) {
            Text('关闭字幕')
              .fontSize(Tokens.fsCaption)
              .fontColor(!this.subtitleOn ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(!this.subtitleOn ? Tokens.accent : Tokens.surface2)
              .onClick(() => { void this.selectSubtitleTrack(-1); })
            ForEach(this.subtitleTracks, (tr: SubtitleTrackMeta, tIdx: number) => {
              Text('主 · ' + tr.lanDoc)
                .fontSize(Tokens.fsCaption)
                .fontColor(this.subtitleOn && this.activeSubIdx === tIdx ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.subtitleOn && this.activeSubIdx === tIdx ? Tokens.accent : Tokens.surface2)
                .onClick(() => { void this.selectSubtitleTrack(tIdx); })
            }, (tr: SubtitleTrackMeta, tIdx: number) => 'sub1_' + tr.id + '_' + tr.lan + '_' + (this.subtitleOn && this.activeSubIdx === tIdx ? '1' : '0'))
          }.width('100%')

          if (this.subtitleTracks.length > 1 && this.subtitleOn) {
            Text('副字幕轨（双语同屏对照）').fontSize(11.5).fontColor(Tokens.dim2).width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              Text('关闭副轨')
                .fontSize(11.5)
                .fontColor(this.secondarySubIdx < 0 ? Tokens.accentInk : Tokens.fg)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.secondarySubIdx < 0 ? Tokens.accent : Tokens.surface2)
                .onClick(() => { void this.selectSecondarySubtitleTrack(-1); })
              ForEach(this.subtitleTracks, (tr: SubtitleTrackMeta, tIdx: number) => {
                if (tIdx !== this.activeSubIdx) {
                  Text('副 · ' + tr.lanDoc)
                    .fontSize(11.5)
                    .fontColor(this.secondarySubIdx === tIdx ? Tokens.accentInk : Tokens.fg)
                    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .margin({ right: 8, bottom: 8 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.secondarySubIdx === tIdx ? Tokens.accent : Tokens.surface2)
                    .onClick(() => { void this.selectSecondarySubtitleTrack(tIdx); })
                }
              }, (tr: SubtitleTrackMeta, tIdx: number) => 'sub2_' + tr.id + '_' + tr.lan + '_' + this.activeSubIdx + '_' + (this.secondarySubIdx === tIdx ? '1' : '0'))
            }.width('100%')
          }
        }.width('100%')
      }

      // 4. 横屏视频旋转自动全屏
      Column({ space: 8 }) {
        Row() {
          Text('横屏旋转自动全屏').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
          Blank()
          Text('仅横屏视频生效').fontSize(11).fontColor(Tokens.dim2)
        }.width('100%')
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(AUTO_ROTATE_MODES, (rm: string) => {
            Text(this.autoRotateModeLabel(rm))
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.autoRotateMode === rm ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.autoRotateMode === rm ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.autoRotateMode === rm ? Tokens.accent : Tokens.surface2)
              .onClick(() => { this.setAutoRotateMode(rm); })
          }, (rm: string) => 'rot_' + rm + '_' + (this.autoRotateMode === rm ? '1' : '0'))
          if (this.autoRotateMode !== 'off') {
            Text(this.autoRotateLargeScreenFs ? '大屏旋转自动全屏：开' : '大屏旋转自动全屏：关')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.autoRotateLargeScreenFs ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.autoRotateLargeScreenFs ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.autoRotateLargeScreenFs ? Tokens.accent : Tokens.surface2)
              .onClick(() => { this.toggleAutoRotateLargeScreenFs(); })
            Text(this.autoRotateReturnComments ? '退全屏回评论区：开' : '退全屏回评论区：关')
              .fontSize(Tokens.fsCaption)
              .fontWeight(this.autoRotateReturnComments ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.autoRotateReturnComments ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.autoRotateReturnComments ? Tokens.accent : Tokens.surface2)
              .onClick(() => { this.toggleAutoRotateReturnComments(); })
          }
        }.width('100%')
      }.width('100%')

      // 5. 播放循环模式
      Column({ space: 8 }) {
        Text('播完行为 / 循环模式').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg).width('100%')
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(LOOP_MODES, (lm: string) => {
            Text(this.loopModeLabel(lm))
              .fontSize(Tokens.fsCaption)
              .fontColor(this.playLoopMode === lm ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.playLoopMode === lm ? Tokens.accent : Tokens.surface2)
              .onClick(() => { this.setLoopMode(lm); })
          }, (lm: string) => lm + '_' + (this.playLoopMode === lm ? '1' : '0'))
        }.width('100%')
      }.width('100%')

      // 5. 定时关闭
      Column({ space: 8 }) {
        Row() {
          Text('定时关闭').fontSize(Tokens.fsFoot).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
          Blank()
          if (this.sleepRemainSec > 0) {
            Text('剩余 ' + Format.duration(this.sleepRemainSec)).fontSize(11).fontColor(Tokens.accent)
          }
        }.width('100%')
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(SLEEP_MINUTES, (sm: number) => {
            Text(this.sleepLabelOf(sm))
              .fontSize(Tokens.fsCaption)
              .fontColor(this.sleepModeMin === sm ? Tokens.accentInk : Tokens.fg)
              .padding({ left: 12, right: 12, top: 7, bottom: 7 })
              .margin({ right: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.sleepModeMin === sm ? Tokens.accent : Tokens.surface2)
              .onClick(() => {
                this.sleepCustomEditorOpen = false;
                this.setSleepTimer(sm);
              })
          }, (sm: number) => String(sm) + '_' + (this.sleepModeMin === sm ? '1' : '0'))
          Text(this.isCustomSleepActive() ? ('自定义 · ' + this.sleepModeMin + ' 分钟') : '自定义')
            .fontSize(Tokens.fsCaption)
            .fontWeight((this.sleepCustomEditorOpen || this.isCustomSleepActive()) ? FontWeight.Medium : FontWeight.Normal)
            .fontColor((this.sleepCustomEditorOpen || this.isCustomSleepActive()) ? Tokens.accentInk : Tokens.fg)
            .padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .margin({ right: 8, bottom: 8 })
            .borderRadius(Tokens.rPill)
            .backgroundColor((this.sleepCustomEditorOpen || this.isCustomSleepActive()) ? Tokens.accent : Tokens.surface2)
            .onClick(() => {
              Haptics.tap();
              this.sleepCustomEditorOpen = !this.sleepCustomEditorOpen;
              if (this.sleepCustomEditorOpen) {
                if (this.isCustomSleepActive()) {
                  this.sleepCustomInput = String(this.sleepModeMin);
                } else if (this.sleepCustomInput.trim() === '') {
                  this.sleepCustomInput = '45';
                }
              }
            })
        }.width('100%')

        if (this.sleepCustomEditorOpen) {
          Row({ space: 8 }) {
            Text('-15')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.surface2)
              .onClick(() => {
                this.adjustCustomSleepDraft(-15);
              })
            TextInput({ text: this.sleepCustomInput, placeholder: '1~1440 分钟' })
              .type(InputType.Number)
              .maxLength(4)
              .enterKeyType(EnterKeyType.Done)
              .layoutWeight(1)
              .height(36)
              .fontSize(Tokens.fsBody)
              .fontColor(Tokens.fg)
              .placeholderColor(Tokens.dim2)
              .backgroundColor(Tokens.surface2)
              .borderRadius(Tokens.rMd)
              .padding({ left: 12, right: 12 })
              .onChange((v: string) => {
                this.sleepCustomInput = v.replace(/[^\d]/g, '');
              })
              .onSubmit(() => {
                this.applyCustomSleepTimer();
              })
            Text('+15')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.fg)
              .padding({ left: 10, right: 10, top: 8, bottom: 8 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.surface2)
              .onClick(() => {
                this.adjustCustomSleepDraft(15);
              })
            Text('确定')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
              .padding({ left: 14, right: 14, top: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .onClick(() => {
                this.applyCustomSleepTimer();
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
      }.width('100%')
    }
    .width('100%')
    .height('auto')
    .padding({ left: 18, right: 18, top: 6, bottom: Math.max(24, this.bottomInset + 14) })
  }

  @Builder
  onlineWatchingPill(allowShrink: boolean) {
    Row({ space: this.isWideFullscreenBar() ? 5 : 4 }) {
      Row()
        .width(this.isWideFullscreenBar() ? 6 : 5)
        .height(this.isWideFullscreenBar() ? 6 : 5)
        .borderRadius(this.isWideFullscreenBar() ? 3 : 2.5)
        .backgroundColor('#34D399')
        .flexShrink(0)
      Text(this.onlineTotal.trim() + '人在看')
        .fontSize(this.isWideFullscreenBar() ? 13 : (this.isFullscreen ? 12 : 10.5))
        .fontWeight(FontWeight.Medium)
        .fontColor('#E6FFFFFF')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ minWidth: 0 })
        .flexShrink(allowShrink ? 1 : 0)
    }
    .padding({
      left: this.isWideFullscreenBar() ? 10 : 7,
      right: this.isWideFullscreenBar() ? 10 : 7,
      top: this.isWideFullscreenBar() ? 5 : 3,
      bottom: this.isWideFullscreenBar() ? 5 : 3
    })
    .borderRadius(Tokens.rPill)
    .backgroundColor('#55000000')
    .alignItems(VerticalAlign.Center)
    .constraintSize({ minWidth: 0, maxWidth: this.isWideFullscreenBar() ? 152 : 112 })
    .flexShrink(allowShrink ? 1 : 0)
  }

  @Builder
  fansMedalSheet() {
    Column({ space: 10 }) {
      Row() {
        Text('直播粉丝勋章（佩戴 / 卸下）')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        Text('卸下当前')
          .fontSize(11.5)
          .fontColor(Tokens.err)
          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            Haptics.soft();
            void BiliUserApi.wearFansMedal(0).then((ok: boolean) => {
              if (ok) {
                Toast.ok('已卸下粉丝勋章');
                this.medalSheetOpen = false;
              } else {
                Toast.err('操作失败');
              }
            });
          })
      }
      .width('100%')

      if (this.fansMedals.length === 0) {
        Text('暂无可用粉丝勋章，或请先登录 B 站账号')
          .fontSize(Tokens.fsFoot)
          .fontColor(Tokens.dim2)
          .padding({ top: 20, bottom: 20 })
      } else {
        Scroll() {
          Column({ space: 8 }) {
            ForEach(this.fansMedals, (m: FansMedalItem) => {
              Row({ space: 10 }) {
                Text(m.medalName + ' Lv.' + m.level)
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .borderRadius(6)
                  .backgroundColor(m.colorHex)
                Text(m.targetName !== '' ? m.targetName : ('主播 ' + m.targetUid))
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Text(m.isWearing ? '已佩戴' : '佩戴')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(m.isWearing ? Tokens.accent : Tokens.accentInk)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(m.isWearing ? Tokens.accentSoft : Tokens.accent)
              }
              .width('100%')
              .padding(10)
              .borderRadius(Tokens.rMd)
              .backgroundColor(Tokens.surface2)
              .onClick(() => {
                Haptics.confirm();
                void BiliUserApi.wearFansMedal(m.medalId).then((ok: boolean) => {
                  if (ok) {
                    Toast.ok('已佩戴「' + m.medalName + '」');
                    this.medalSheetOpen = false;
                  } else {
                    Toast.err('佩戴失败');
                  }
                });
              })
            }, (m: FansMedalItem) => String(m.medalId))
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxHeight: 360 })
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .padding({ left: 18, right: 18, top: 8, bottom: 26 })
  }

  @Builder
  commentSortBar(insideList: boolean) {
    Row({ space: 6 }) {
      Text('评论 ' + (this.detail !== null && this.detail.aid > 0 && this.detail.aid === this.currentAid && this.detail.replyCount > 0
        ? Format.count(this.detail.replyCount)
        : (this.commentsLoading ? '' : String(this.comments.length))))
        .fontSize(this.isCompactPanelHeight() ? 12.5 : Tokens.fsFoot)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      Row({ space: this.isCompactSplitPanel() ? 4 : 6 }) {
        if (this.isCompactPanelHeight()) {
          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.square_and_pencil'))
              .fontSize(11.5)
              .fontColor([Tokens.accent])
            Text('写评论')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accent)
              .maxLines(1)
          }
          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accentSoft)
          .flexShrink(0)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tap();
            this.commentComposeOpen = true;
          })
        }

        Text('按热度')
          .fontSize(this.isCompactSplitPanel() ? 11 : 11.5)
          .fontWeight(this.commentSortMode === 3 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.commentSortMode === 3 ? Tokens.accent : Tokens.dim2)
          .padding({ left: this.isCompactSplitPanel() ? 8 : 10, right: this.isCompactSplitPanel() ? 8 : 10, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.commentSortMode === 3 ? Tokens.accentSoft : Tokens.surface2)
          .flexShrink(0)
          .onClick(() => {
            if (this.commentSortMode !== 3) {
              Haptics.tick();
              void this.reloadComments(3);
            }
          })
        Text('按时间')
          .fontSize(this.isCompactSplitPanel() ? 11 : 11.5)
          .fontWeight(this.commentSortMode === 2 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.commentSortMode === 2 ? Tokens.accent : Tokens.dim2)
          .padding({ left: this.isCompactSplitPanel() ? 8 : 10, right: this.isCompactSplitPanel() ? 8 : 10, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.commentSortMode === 2 ? Tokens.accentSoft : Tokens.surface2)
          .flexShrink(0)
          .onClick(() => {
            if (this.commentSortMode !== 2) {
              Haptics.tick();
              void this.reloadComments(2);
            }
          })
      }
      .flexShrink(0)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding(insideList
      ? { left: 0, right: 0, top: 2, bottom: 2 }
      : {
          left: this.isCompactSplitPanel() ? 10 : Tokens.pagePad,
          right: this.isCompactSplitPanel() ? 10 : Tokens.pagePad,
          top: this.isCompactPanelHeight() ? 5 : 8,
          bottom: 4
        })
  }

  @Builder
  commentDafeiyuBar(insideList: boolean) {
    Row() {
      DafeiyuCommentBanner({
        oid: this.loadedCommentOid !== '' ? this.loadedCommentOid : (this.currentAid > 0 ? String(this.currentAid) : ''),
        commentType: 1,
        inSheet: false,
        compact: this.isCompactSplitPanel() || this.isCompactPanelHeight(),
        onBatchBlock: (mids: number[]) => { this.batchBlockAiCommentMids(mids); },
        onOpenFullSettings: () => { this.stack.pushPathByName('settings_dafeiyu', null); }
      })
    }
    .width('100%')
    .padding(insideList
      ? { left: 0, right: 0, top: 0, bottom: 2 }
      : {
          left: this.isCompactSplitPanel() ? 10 : Tokens.pagePad,
          right: this.isCompactSplitPanel() ? 10 : Tokens.pagePad,
          top: 2,
          bottom: 4
        })
  }

  /** 是否启用播放页信息区原生沉浸光感（需用户手动开启 + 视觉皮肤为沉浸光感 + 非流畅档） */
  private isPlayerPanelImmersiveActive(): boolean {
    return this.playerPanelImmersive && this.hdsOn && this.materialQuality !== 'smooth';
  }

  private isDafeiyuBannerVisible(): boolean {
    if (this.aiCommentFilterMode === 'off') {
      return false;
    }
    if (this.dafeiyuShowCount) {
      return true;
    }
    const _tick: number = this.dafeiyuStatsTick;
    if (_tick < 0) {
      return false;
    }
    const oid: string = this.loadedCommentOid !== '' ? this.loadedCommentOid : (this.currentAid > 0 ? String(this.currentAid) : '');
    return AiCommentGuard.getScopeSnapshot(oid, 1).totalCount > 0;
  }

  private commentCountLabel(): string {
    return '评论 ' + (this.detail !== null && this.detail.aid > 0 && this.detail.aid === this.currentAid && this.detail.replyCount > 0
      ? Format.count(this.detail.replyCount)
      : (this.commentsLoading ? '' : String(this.comments.length)));
  }

  private playerPanelHeaderTopPad(): number {
    return this.isWideSplitLayout() ? (this.topInset + 8) : 8;
  }

  private playerPanelHeaderHeight(): number {
    const topPad: number = this.playerPanelHeaderTopPad();
    if (this.activeTab === 'comments') {
      return topPad + (this.isDafeiyuBannerVisible() ? 142 : 98);
    }
    if (this.activeTab === 'ai') {
      return topPad + 98;
    }
    return topPad + 54;
  }

  private playerPanelContentTopPadFor(tabId: string): number {
    if (!this.isPlayerPanelImmersiveActive()) {
      return tabId === 'comments' ? 8 : 10;
    }
    const topPad: number = this.playerPanelHeaderTopPad();
    if (tabId === 'comments') {
      return topPad + (this.isDafeiyuBannerVisible() ? 136 : 92);
    }
    if (tabId === 'ai') {
      return topPad + 92;
    }
    return topPad + 50;
  }

  private playerFabBarHeight(): number {
    return 56 + this.bottomInset + 32;
  }

  /**
   * 播放页信息区悬浮沉浸光感顶栏（挂载于局部 Navigation.title BarStyle.STACK 作用域内）：
   * - 100% 激活 API 26 原生硬件 ImmersiveMaterial 实时折射光感（与一级界面完全一致）；
   * - 透明留白区域全透传触摸，下方简介 / 评论 / AI 内容区无缝穿透顶栏滚动。
   */
  @Builder
  playerPanelFloatingHeader() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.isWideSplitLayout() && !this.themeDark) {
        Row()
          .width('100%')
          .height(this.topInset)
          .linearGradient({
            direction: GradientDirection.Bottom,
            colors: [['#1A000000', 0.0], ['#00000000', 1.0]]
          })
          .hitTestBehavior(HitTestMode.None)
      }

      Column({ space: 8 }) {
        // 第一行：简介 / 评论 / AI 总结 分段胶囊 + 下载圆钮 + 记笔记胶囊
        Row({ space: 6 }) {
          Row() {
            SlidingSegment({
              options: this.panelTabs,
              selected: this.activeTab,
              compact: true,
              floatingGlass: true,
              inMaterialScope: true,
              scrollable: this.isCompactSplitPanel() || this.panelTabs.length >= 4,
              onSelect: (id: string) => {
                this.selectPanelTab(id, true);
              }
            })
          }
          .layoutWeight(1)
          .hitTestBehavior(HitTestMode.Transparent)

          if (this.param.isLive !== true) {
            Row({ space: 6 }) {
              Stack({ alignContent: Alignment.Center }) {
                if (this.cachingOffline) {
                  LoadingProgress().width(15).height(15).color(Tokens.accent)
                } else {
                  SymbolGlyph($r('sys.symbol.arrow_down_circle'))
                    .fontSize(17)
                    .fontColor([Mat.floatingIcon(this.hdsOn, true, this.themeDark, this.materialQuality)])
                }
              }
              .width(36)
              .height(36)
              .borderRadius(Tokens.rPill)
              .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
              .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality))
              .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality))
              .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
              .systemMaterial(Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality))
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .accessibilityText('下载缓存')
              .onClick(() => {
                this.openDownloadSheet();
              })

              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.square_and_pencil'))
                  .fontSize(14)
                  .fontColor([Mat.floatingIcon(this.hdsOn, true, this.themeDark, this.materialQuality)])
                if (!this.isCompactSplitPanel()) {
                  Text('记笔记')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality))
                    .maxLines(1)
                }
              }
              .width(this.isCompactSplitPanel() ? 36 : undefined)
              .height(36)
              .justifyContent(FlexAlign.Center)
              .alignItems(VerticalAlign.Center)
              .padding(this.isCompactSplitPanel() ? 0 : { left: 11, right: 11 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
              .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality))
              .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality))
              .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
              .systemMaterial(Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality))
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .accessibilityText('记笔记')
              .onClick(() => {
                Haptics.tap();
                this.noteSheetOpen = true;
              })
            }
            .alignItems(VerticalAlign.Center)
            .hitTestBehavior(HitTestMode.Transparent)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .hitTestBehavior(HitTestMode.Transparent)

        // 评论页第二行 & 第三行：评论数胶囊 + 按热度/按时间分段胶囊 + 大肥鱼净化悬浮胶囊条
        if (this.activeTab === 'comments') {
          Row({ space: 8 }) {
            Row() {
              Text(this.commentCountLabel())
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Bold)
                .fontColor(Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality))
                .maxLines(1)
            }
            .height(33)
            .padding({ left: 12, right: 12 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
            .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality))
            .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality))
            .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
            .systemMaterial(Mat.titlePill(this.hdsOn, false, true, this.themeDark, this.materialQuality))
            .alignItems(VerticalAlign.Center)

            Blank()
              .hitTestBehavior(HitTestMode.None)

            SlidingSegment({
              options: COMMENT_SORT_TABS,
              selected: String(this.commentSortMode),
              compact: true,
              floatingGlass: true,
              inMaterialScope: true,
              sizePreset: 'compact',
              onSelect: (id: string) => {
                const mode: number = id === '2' ? 2 : 3;
                if (this.commentSortMode !== mode) {
                  void this.reloadComments(mode);
                }
              }
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .hitTestBehavior(HitTestMode.Transparent)

          DafeiyuCommentBanner({
            oid: this.loadedCommentOid !== '' ? this.loadedCommentOid : (this.currentAid > 0 ? String(this.currentAid) : ''),
            commentType: 1,
            inSheet: false,
            floatingGlass: true,
            onBatchBlock: (mids: number[]) => { this.batchBlockAiCommentMids(mids); },
            onOpenFullSettings: () => { this.stack.pushPathByName('settings_dafeiyu', null); }
          })
        } else if (this.activeTab === 'ai') {
          // AI 页第二行：AI 总结 / AI 字幕问答 悬浮胶囊 + 重新总结胶囊
          Row({ space: 8 }) {
            SlidingSegment({
              options: AI_SUB_TABS,
              selected: this.aiSubMode,
              compact: true,
              floatingGlass: true,
              inMaterialScope: true,
              sizePreset: 'compact',
              onSelect: (id: string) => {
                this.aiSubMode = id;
              }
            })

            Blank()
              .hitTestBehavior(HitTestMode.None)

            if (this.aiSubMode === 'summary' && this.aiSummary !== null && !this.aiLoading) {
              Row() {
                Text('重新总结')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality))
                  .maxLines(1)
              }
              .height(33)
              .padding({ left: 12, right: 12 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality))
              .backgroundEffect(Mat.floatingEffect(this.hdsOn, true, false, this.themeDark, this.materialQuality))
              .border(Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality))
              .shadow(Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality))
              .systemMaterial(Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality))
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.tap();
                void this.loadAiSummary();
              })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .hitTestBehavior(HitTestMode.Transparent)
        }
      }
      .width('100%')
      .padding({
        left: Tokens.pagePad,
        right: Tokens.pagePad,
        top: this.playerPanelHeaderTopPad(),
        bottom: 8
      })
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }

  /** 播放页右下角（或左手握姿左下角）悬浮发布 / 直达评论圆形光感按钮 */
  @Builder
  playerBottomFabOrb(immersive: boolean) {
    if (this.activeTab === 'comments' && this.param.isLive !== true && !this.isCompactPanelHeight()) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.square_and_pencil_fill'))
          .fontSize(21)
          .fontColor([immersive
            ? Mat.floatingIcon(this.hdsOn, true, this.themeDark, this.materialQuality)
            : Tokens.fg])
      }
      .width(56)
      .height(56)
      .borderRadius(28)
      .backgroundColor(immersive
        ? Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality)
        : (this.hdsOn ? Color.Transparent : Tokens.surface))
      .backgroundEffect(immersive
        ? Mat.floatingEffect(this.hdsOn, true, true, this.themeDark, this.materialQuality)
        : Mat.glassEffect(this.hdsOn, true))
      .border(immersive
        ? Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality)
        : Mat.glassRimBorder(this.hdsOn))
      .shadow(immersive
        ? Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality)
        : Mat.glassFloatShadow(this.hdsOn))
      .systemMaterial(immersive
        ? Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality)
        : Mat.empty())
      .transition(SmartGrip.edgeTransition(this.isGripLeft()))
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .accessibilityText('发表评论')
      .onClick(() => {
        Haptics.tap();
        this.commentComposeOpen = true;
      })
    } else if (this.activeTab !== 'comments' && this.param.isLive !== true && !this.isCompactPanelHeight() && this.smartGripOn && this.introScrolled) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.message_fill'))
          .fontSize(21)
          .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
      }
      .width(52)
      .height(52)
      .borderRadius(26)
      .backgroundColor(immersive
        ? Mat.floatingBg(this.hdsOn, true, this.themeDark, this.materialQuality)
        : (this.hdsOn ? Color.Transparent : Tokens.surface))
      .backgroundEffect(immersive
        ? Mat.floatingEffect(this.hdsOn, true, true, this.themeDark, this.materialQuality)
        : Mat.glassEffect(this.hdsOn, true))
      .border(immersive
        ? Mat.floatingBorder(this.hdsOn, true, this.themeDark, this.materialQuality)
        : Mat.glassRimBorder(this.hdsOn))
      .shadow(immersive
        ? Mat.floatingShadow(this.hdsOn, true, this.themeDark, this.materialQuality)
        : Mat.glassFloatShadow(this.hdsOn))
      .systemMaterial(immersive
        ? Mat.capsule(this.hdsOn, true, this.themeDark, this.materialQuality)
        : Mat.empty())
      .transition(SmartGrip.edgeTransition(this.isGripLeft()))
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
      .accessibilityText('直达评论区')
      .onClick(() => {
        Haptics.tap();
        this.selectPanelTab('comments', true);
      })
    }
  }

  /** 横向 Tabs BarPosition.End 底部 TabBar 作用域内悬浮发布圆钮（100% 激活 API 26 原生 ImmersiveMaterial） */
  @Builder
  playerPanelBottomFabBar() {
    Stack({ alignContent: Alignment.Bottom }) {
      Row() {
        if (this.isGripLeft()) {
          this.playerBottomFabOrb(true)
          Blank().hitTestBehavior(HitTestMode.None)
        } else {
          Blank().hitTestBehavior(HitTestMode.None)
          this.playerBottomFabOrb(true)
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16 })
      .margin({ bottom: this.bottomInset + 16 })
      .alignItems(VerticalAlign.Center)
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Color.Transparent)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  playerPanelSwiper(fillHeight: boolean) {
            Swiper(this.panelSwiperCtrl) {
              ForEach(this.panelTabs, (tab: SegmentOption) => {
                if (tab.id === 'intro') {
              Scroll(this.introScroller) {
                Column({ space: 12 }) {
                  // UP 主 / 番剧信息条（UP 主名字下方展示粉丝数与发布视频数 + 一键关注/追番）
                  Row({ space: 10 }) {
                    Image(this.detail !== null && this.detail.ownerFace !== '' ? this.detail.ownerFace : this.param.ownerFace)
                      .width(40)
                      .height(40)
                      .borderRadius(20)
                      .objectFit(ImageFit.Cover)
                      .backgroundColor(Tokens.surface2)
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
                    Column({ space: 2 }) {
                      Text(PrefsStore.formatUpName(
                        this.detail !== null ? this.detail.ownerMid : this.param.ownerMid,
                        this.detail !== null ? this.detail.ownerName : this.param.ownerName
                      ))
                        .fontSize(Tokens.fsBody)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(Tokens.fg)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      if (this.ownerSubtitleText() !== '') {
                        Text(this.ownerSubtitleText())
                          .fontSize(11.5)
                          .fontColor(Tokens.dim2)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)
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

                    Text(
                      this.detail !== null && this.detail.isBangumi === true
                        ? (this.bangumiFollowed ? '已追番' : '追番')
                        : (this.ownerFollowed ? '已关注' : '关注')
                    )
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(
                        (this.detail !== null && this.detail.isBangumi === true ? this.bangumiFollowed : this.ownerFollowed)
                          ? Tokens.dim
                          : Tokens.accentInk
                      )
                      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(
                        (this.detail !== null && this.detail.isBangumi === true ? this.bangumiFollowed : this.ownerFollowed)
                          ? Tokens.surface2
                          : Tokens.accent
                      )
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .onClick(() => {
                        this.toggleOwnerFollow();
                      })
                  }
                  .width('100%')

                  // 标题、播放量/弹幕/独立发布日期行与可折叠简介（阅读型容器展开/收起采用无回弹 220ms Motion.std）
                  Column({ space: 6 }) {
                    Row({ space: 6 }) {
                      Text(this.detail !== null ? this.detail.title : this.param.title)
                        .fontSize(this.isCompactSplitPanel() ? 15.5 : Tokens.fsSection)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(Tokens.fg)
                        .lineHeight(this.isCompactSplitPanel() ? 21 : 23)
                        .maxLines(this.descExpanded ? 6 : 2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .layoutWeight(1)
                      SymbolGlyph(this.descExpanded ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
                        .fontSize(13)
                        .fontColor([Tokens.dim2])
                        .margin({ top: 4 })
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Top)

                    if (this.detail !== null) {
                      Column({ space: 3 }) {
                        Row({ space: 12 }) {
                          Row({ space: 3 }) {
                            SymbolGlyph($r('sys.symbol.play_circle'))
                              .fontSize(12.5)
                              .fontColor([Tokens.dim2])
                            Text(Format.count(this.detail.viewCount) + '播放')
                              .fontSize(12)
                              .fontColor(Tokens.dim2)
                              .maxLines(1)
                          }
                          .alignItems(VerticalAlign.Center)

                          Row({ space: 3 }) {
                            SymbolGlyph($r('sys.symbol.message'))
                              .fontSize(12)
                              .fontColor([Tokens.accent])
                            Text(Format.count(this.detail.danmakuCount) + '弹幕')
                              .fontSize(12)
                              .fontColor(Tokens.accent)
                              .maxLines(1)
                            SymbolGlyph($r('sys.symbol.chevron_right'))
                              .fontSize(10)
                              .fontColor([Tokens.accent])
                          }
                          .padding({ left: 7, right: 6, top: 2, bottom: 2 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor(Tokens.accentSoft)
                          .alignItems(VerticalAlign.Center)
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                          .onClick(() => {
                            this.openDanmakuListSheet();
                          })
                        }
                        .width('100%')
                        .alignItems(VerticalAlign.Center)

                        if (this.detail.pubdate > 0) {
                          Row({ space: 4 }) {
                            SymbolGlyph($r('sys.symbol.clock'))
                              .fontSize(11.5)
                              .fontColor([Tokens.dim2])
                            Text(Format.pubDateTime(this.detail.pubdate))
                              .fontSize(11.5)
                              .fontColor(Tokens.dim2)
                              .maxLines(1)
                          }
                          .width('100%')
                          .alignItems(VerticalAlign.Center)
                        }
                      }
                      .width('100%')
                      .alignItems(HorizontalAlign.Start)
                    }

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
                  .alignItems(HorizontalAlign.Start)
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
                          .fontSize(this.isCompactSplitPanel() ? 19 : 21)
                          .fontColor([Tokens.fg])
                        Text(this.isCompactSplitPanel() ? '稍后' : '稍后再看')
                          .fontSize(this.isCompactSplitPanel() ? 10.5 : 11)
                          .fontColor(Tokens.dim)
                          .maxLines(1)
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

                  // 分 P 选集横滑条（番剧由下方专属「正片」合集卡片统一承载，避免重复出现两份选集）
                  if (this.detail !== null && this.detail.pages.length > 1 && this.detail.isBangumi !== true) {
                    Column({ space: 8 }) {
                      Row({ space: 6 }) {
                        Text('选集（共 ' + this.detail.pages.length + ' P）')
                          .fontSize(Tokens.fsFoot)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(Tokens.fg)
                        Blank()
                        Row({ space: 2 }) {
                          Text('P' + (this.currentPartIndex() + 1) + '/' + this.detail.pages.length + ' 全部')
                            .fontSize(11.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(Tokens.accent)
                          SymbolGlyph($r('sys.symbol.chevron_right'))
                            .fontSize(12.5)
                            .fontColor([Tokens.accent])
                        }
                        .padding({ left: 8, right: 6, top: 3, bottom: 3 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.accentSoft)
                        .onClick(() => {
                          this.openEpisodePicker('parts');
                        })
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)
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
                              .onTouch((ev: TouchEvent) => {
                                if (pt.cid !== this.currentCid && this.currentBvid !== '') {
                                  if (ev.type === TouchType.Down) {
                                    PlayPreloadCache.warmOnTouch(this.currentBvid, pt.cid, this.currentQuality);
                                  } else if (ev.type === TouchType.Cancel) {
                                    PlayPreloadCache.cancelTouchPrewarm(this.currentBvid, pt.cid);
                                  }
                                }
                              })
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

                  // UP 主分段章节（view_points 点击直达进度）
                  if (this.viewPoints.length > 0) {
                    Column({ space: 6 }) {
                      Text('视频分段（' + this.viewPoints.length + ' 节）')
                        .fontSize(Tokens.fsFoot)
                        .fontWeight(FontWeight.Bold)
                        .fontColor(Tokens.fg)
                      Scroll() {
                        Row({ space: 8 }) {
                          ForEach(this.viewPoints, (vp: VideoViewPoint, vIdx: number) => {
                            Row({ space: 5 }) {
                              Text(Format.duration(vp.fromSec))
                                .fontSize(11)
                                .fontWeight(FontWeight.Bold)
                                .fontColor(Tokens.accent)
                              Text(vp.content)
                                .fontSize(Tokens.fsCaption)
                                .fontColor(Tokens.fg)
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                                .constraintSize({ maxWidth: 160 })
                            }
                            .padding({ left: 10, right: 10, top: 7, bottom: 7 })
                            .borderRadius(Tokens.rMd)
                            .backgroundColor(Tokens.surface2)
                            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                            .onClick(() => {
                              Haptics.tick();
                              this.seekAndSync(vp.fromSec * 1000);
                              Toast.info('跳转分段：' + vp.content);
                            })
                          }, (vp: VideoViewPoint, vIdx: number) => 'vp_' + vIdx + '_' + vp.fromSec)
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

                  // UP 主分段章节（view_points 节点标记 + 缩略图/胶囊卡片 + 完整章节面板入口）
                  if (this.viewPoints.length > 0) {
                    Column({ space: 8 }) {
                      Row({ space: 6 }) {
                        SymbolGlyph($r('sys.symbol.list_bullet'))
                          .fontSize(14)
                          .fontColor([Tokens.accent])
                        Text('视频章节（' + this.viewPoints.length + ' 节）')
                          .fontSize(Tokens.fsFoot)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(Tokens.fg)
                        Blank()
                        Row({ space: 2 }) {
                          Text(this.activeChapterIdx >= 0
                            ? ('第 ' + (this.activeChapterIdx + 1) + '/' + this.viewPoints.length + ' 节 · 全部')
                            : '全部章节')
                            .fontSize(11.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(Tokens.accent)
                          SymbolGlyph($r('sys.symbol.chevron_right'))
                            .fontSize(12)
                            .fontColor([Tokens.accent])
                        }
                        .onClick(() => {
                          this.openEpisodePicker('chapters');
                        })
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)

                      Scroll() {
                        Row({ space: 8 }) {
                          ForEach(this.viewPoints, (vp: VideoViewPoint, vIdx: number) => {
                            if (vp.imgUrl !== '') {
                              Column({ space: 5 }) {
                                Stack({ alignContent: Alignment.BottomStart }) {
                                  Image(vp.imgUrl)
                                    .width(120)
                                    .height(66)
                                    .borderRadius(Tokens.rSm)
                                    .objectFit(ImageFit.Cover)
                                    .backgroundColor(Tokens.surface3)
                                  Row({ space: 4 }) {
                                    Text(Format.duration(vp.fromSec))
                                      .fontSize(10)
                                      .fontWeight(FontWeight.Bold)
                                      .fontColor('#FFFFFF')
                                      .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                                      .borderRadius(4)
                                      .backgroundColor(vIdx === this.activeChapterIdx ? Tokens.accent : '#B3000000')
                                    if (vIdx === this.activeChapterIdx) {
                                      Text('播放中')
                                        .fontSize(9.5)
                                        .fontWeight(FontWeight.Bold)
                                        .fontColor('#FFFFFF')
                                        .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                                        .borderRadius(4)
                                        .backgroundColor('#CC000000')
                                    }
                                  }
                                  .margin({ left: 4, bottom: 4 })
                                }
                                .width(120)
                                .height(66)

                                Text(vp.content)
                                  .fontSize(11.5)
                                  .fontWeight(vIdx === this.activeChapterIdx ? FontWeight.Bold : FontWeight.Normal)
                                  .fontColor(vIdx === this.activeChapterIdx ? Tokens.accent : Tokens.fg)
                                  .maxLines(1)
                                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                                  .width(120)
                              }
                              .padding(6)
                              .borderRadius(Tokens.rMd)
                              .backgroundColor(vIdx === this.activeChapterIdx ? Tokens.accentTintCard : Tokens.surface2)
                              .border({ width: vIdx === this.activeChapterIdx ? 1 : 0, color: Tokens.accentTintBorder })
                              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                              .onClick(() => {
                                this.seekToChapter(vp, false);
                              })
                            } else {
                              Row({ space: 6 }) {
                                Text(Format.duration(vp.fromSec))
                                  .fontSize(11)
                                  .fontWeight(FontWeight.Bold)
                                  .fontColor(vIdx === this.activeChapterIdx ? Tokens.accentInk : Tokens.accent)
                                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                                  .borderRadius(5)
                                  .backgroundColor(vIdx === this.activeChapterIdx ? Tokens.accent : Tokens.accentSoft)
                                Text(vp.content)
                                  .fontSize(Tokens.fsCaption)
                                  .fontWeight(vIdx === this.activeChapterIdx ? FontWeight.Bold : FontWeight.Normal)
                                  .fontColor(vIdx === this.activeChapterIdx ? Tokens.accent : Tokens.fg)
                                  .maxLines(1)
                                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                                  .constraintSize({ maxWidth: 164 })
                              }
                              .padding({ left: 9, right: 10, top: 7, bottom: 7 })
                              .borderRadius(Tokens.rMd)
                              .backgroundColor(vIdx === this.activeChapterIdx ? Tokens.accentTintCard : Tokens.surface2)
                              .border({ width: vIdx === this.activeChapterIdx ? 1 : 0, color: Tokens.accentTintBorder })
                              .alignItems(VerticalAlign.Center)
                              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                              .onClick(() => {
                                this.seekToChapter(vp, false);
                              })
                            }
                          }, (vp: VideoViewPoint, vIdx: number) => 'vp_' + vIdx + '_' + vp.fromSec + '_' + (vIdx === this.activeChapterIdx ? '1' : '0'))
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

                  // 官方风格视频合集 / 番剧正片剧集卡片（独立强调色卡片 + 合集角标 + 第 X/N 集 + 右箭头，与下方中性标签彻底区分）
                  if (this.detail !== null && this.detail.seasonEpisodes !== undefined && this.detail.seasonEpisodes.length > 1) {
                    Column({ space: 10 }) {
                      // 顶部合集横条（带官方风格图标、合集角标、当前集数与右箭头，点击展开完整选集列表）
                      Row({ space: 8 }) {
                        SymbolGlyph($r('sys.symbol.rectangle_stack'))
                          .fontSize(15)
                          .fontColor([Tokens.accent])
                        Text(this.detail.isBangumi === true ? '正片' : '合集')
                          .fontSize(10)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(Tokens.accentInk)
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                          .borderRadius(5)
                          .backgroundColor(Tokens.accent)
                        Text(this.detail.seasonTitle !== undefined && this.detail.seasonTitle !== ''
                          ? this.detail.seasonTitle
                          : '视频合集')
                          .fontSize(Tokens.fsFoot)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(Tokens.fg)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .layoutWeight(1)
                        Row({ space: 2 }) {
                          Text((this.currentSeasonEpisodeIndex() + 1) + '/' + this.detail.seasonEpisodes.length)
                            .fontSize(11.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(Tokens.accent)
                          SymbolGlyph($r('sys.symbol.chevron_right'))
                            .fontSize(13)
                            .fontColor([Tokens.accent])
                        }
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)
                      .onClick(() => {
                        this.openEpisodePicker('season');
                      })

                      // 卡片内剧集快选条（优先带封面缩略图卡片，无封面时降级为序号文本胶囊）
                      Scroll() {
                        Row({ space: 8 }) {
                          ForEach(this.detail.seasonEpisodes, (ep: VideoSeasonEpisode, epIdx: number) => {
                            if (this.seasonEpisodesHaveCover()) {
                              Column({ space: 0 }) {
                                Stack({ alignContent: Alignment.TopStart }) {
                                  if (ep.cover !== '') {
                                    Image(ep.cover)
                                      .width('100%')
                                      .height('100%')
                                      .objectFit(ImageFit.Cover)
                                      .backgroundColor(Tokens.surface2)
                                  } else {
                                    Stack({ alignContent: Alignment.Center }) {
                                      SymbolGlyph($r('sys.symbol.play_square'))
                                        .fontSize(22)
                                        .fontColor([Tokens.dim2])
                                    }
                                    .width('100%')
                                    .height('100%')
                                    .backgroundColor(Tokens.surface2)
                                  }

                                  Row()
                                    .width('100%')
                                    .height(26)
                                    .linearGradient({
                                      angle: 180,
                                      colors: [['#00000000', 0.0], ['#8A000000', 1.0]]
                                    })
                                    .position({ left: 0, bottom: 0 })
                                    .hitTestBehavior(HitTestMode.None)

                                  Text(this.isCurrentSeasonEpisode(ep) ? '播放中' : String(epIdx + 1))
                                    .fontSize(9.5)
                                    .fontWeight(FontWeight.Bold)
                                    .fontColor(this.isCurrentSeasonEpisode(ep) ? Tokens.accentInk : '#FFFFFF')
                                    .textAlign(TextAlign.Center)
                                    .constraintSize({ minWidth: 18 })
                                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                                    .borderRadius(6)
                                    .backgroundColor(this.isCurrentSeasonEpisode(ep) ? Tokens.accent : '#A6000000')
                                    .margin({ left: 5, top: 5 })

                                  if (ep.badge !== undefined && ep.badge !== '') {
                                    Text(ep.badge)
                                      .fontSize(8.5)
                                      .fontWeight(FontWeight.Medium)
                                      .fontColor('#FFFFFF')
                                      .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                                      .borderRadius(4)
                                      .backgroundColor(Tokens.accent)
                                      .position({ right: 5, top: 5 })
                                  }

                                  if (ep.duration > 0) {
                                    Text(Format.duration(ep.duration))
                                      .fontSize(9.5)
                                      .fontColor('#FFFFFF')
                                      .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                                      .borderRadius(4)
                                      .backgroundColor('#8C000000')
                                      .position({ right: 5, bottom: 5 })
                                  }
                                }
                                .width('100%')
                                .height(78)
                                .clip(true)

                                Column() {
                                  Text(ep.title)
                                    .fontSize(11.5)
                                    .fontWeight(this.isCurrentSeasonEpisode(ep) ? FontWeight.Bold : FontWeight.Normal)
                                    .fontColor(this.isCurrentSeasonEpisode(ep) ? Tokens.accent : Tokens.fg)
                                    .maxLines(2)
                                    .lineHeight(15.5)
                                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                                    .width('100%')
                                }
                                .width('100%')
                                .height(42)
                                .padding({ left: 7, right: 7, top: 5, bottom: 6 })
                                .alignItems(HorizontalAlign.Start)
                                .justifyContent(FlexAlign.Start)
                              }
                              .width(138)
                              .borderRadius(Tokens.rMd)
                              .clip(true)
                              .backgroundColor(this.isCurrentSeasonEpisode(ep) ? Tokens.accentSoft : Mat.cardBg(this.hdsOn))
                              .border({
                                width: this.isCurrentSeasonEpisode(ep) ? 1.5 : 0.5,
                                color: this.isCurrentSeasonEpisode(ep) ? Tokens.accent : Tokens.lineSoft
                              })
                              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                              .onClick(() => {
                                this.switchSeasonEpisode(ep);
                              })
                            } else {
                              Row({ space: 6 }) {
                                Text(String(epIdx + 1))
                                  .fontSize(10.5)
                                  .fontWeight(FontWeight.Bold)
                                  .fontColor(this.isCurrentSeasonEpisode(ep) ? Tokens.accentInk : Tokens.dim)
                                  .textAlign(TextAlign.Center)
                                  .width(20)
                                  .height(20)
                                  .borderRadius(10)
                                  .backgroundColor(this.isCurrentSeasonEpisode(ep) ? Tokens.accent : Tokens.surface2)
                                Text(ep.title)
                                  .fontSize(Tokens.fsCaption)
                                  .fontWeight(this.isCurrentSeasonEpisode(ep) ? FontWeight.Bold : FontWeight.Normal)
                                  .fontColor(this.isCurrentSeasonEpisode(ep) ? Tokens.accent : Tokens.fg)
                                  .maxLines(1)
                                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                                  .constraintSize({ maxWidth: 168 })
                                if (ep.badge !== undefined && ep.badge !== '') {
                                  Text(ep.badge)
                                    .fontSize(9)
                                    .fontColor('#FFFFFF')
                                    .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                                    .borderRadius(4)
                                    .backgroundColor(Tokens.accent)
                                }
                              }
                              .padding({ left: 8, right: 10, top: 7, bottom: 7 })
                              .borderRadius(Tokens.rSm)
                              .backgroundColor(this.isCurrentSeasonEpisode(ep) ? Tokens.accentSoft : Mat.cardBg(this.hdsOn))
                              .border({
                                width: this.isCurrentSeasonEpisode(ep) ? 1 : 0.5,
                                color: this.isCurrentSeasonEpisode(ep) ? Tokens.accent : Tokens.lineSoft
                              })
                              .onClick(() => {
                                this.switchSeasonEpisode(ep);
                              })
                            }
                          }, (ep: VideoSeasonEpisode, epIdx: number) => 'sep_' + epIdx + '_' + ep.cid)
                        }
                      }
                      .scrollable(ScrollDirection.Horizontal)
                      .align(Alignment.Start)
                      .scrollBar(BarState.Off)
                      .width('100%')
                    }
                    .width('100%')
                    .padding(12)
                    .borderRadius(Tokens.rCard)
                    .backgroundColor(Tokens.accentTintCard)
                    .border({ width: 1, color: Tokens.accentTintBorder })
                    .alignItems(HorizontalAlign.Start)
                  }

                  // 视频标签（独立中性灰描边胶囊，与上方强调色合集卡片形成清晰视觉层级）
                  if (this.videoTags.length > 0) {
                    Scroll() {
                      Row({ space: 6 }) {
                        ForEach(this.videoTags, (tag: string) => {
                          Text('# ' + tag)
                            .fontSize(11)
                            .fontColor(Tokens.dim2)
                            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor(Tokens.surface2)
                            .border({ width: 0.5, color: Tokens.lineSoft })
                            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                            .onClick(() => {
                              Haptics.tap();
                              HeroTransition.clearPendingSearchSource();
                              const sp: SearchRouteParam = { initialKeyword: tag };
                              this.stack.pushPathByName('search', sp);
                            })
                        }, (tag: string) => tag)
                      }
                    }
                    .scrollable(ScrollDirection.Horizontal)
                    .align(Alignment.Start)
                    .scrollBar(BarState.Off)
                    .width('100%')
                  }

                  // 相关推荐
                  if (PrefsStore.settings().showRelatedVideos && this.related.length > 0) {
                    Text('相关推荐')
                      .fontSize(Tokens.fsSub)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                      .width('100%')
                      .padding({ top: 4 })

                    if (this.relatedGridCols() <= 1) {
                      Column({ space: 10 }) {
                        ForEach(this.related, (item: VideoCardItem) => {
                          VideoCardView({
                            item: item,
                            columns: 1,
                            compactList: this.isCompactSplitPanel(),
                            entered: true,
                            onOpen: (v: VideoCardItem) => {
                              this.switchToVideo(v);
                            },
                            onBlockUp: (v: VideoCardItem) => {
                              this.handleRelatedBlockUp(v);
                            },
                            onNotInterested: (v: VideoCardItem, reason: VideoNotInterestedReason) => {
                              this.handleRelatedNotInterested(v, reason);
                            }
                          })
                        }, (item: VideoCardItem) => item.id)
                      }
                      .width('100%')
                    } else {
                      Column({ space: 10 }) {
                        ForEach(this.relatedRows(), (rowItems: VideoCardItem[], rIdx: number) => {
                          Row({ space: 10 }) {
                            ForEach(rowItems, (item: VideoCardItem) => {
                              Column() {
                                VideoCardView({
                                  item: item,
                                  columns: 1,
                                  compactList: this.winWidthVp < 740,
                                  entered: true,
                                  onOpen: (v: VideoCardItem) => {
                                    this.switchToVideo(v);
                                  },
                                  onBlockUp: (v: VideoCardItem) => {
                                    this.handleRelatedBlockUp(v);
                                  },
                                  onNotInterested: (v: VideoCardItem, reason: VideoNotInterestedReason) => {
                                    this.handleRelatedNotInterested(v, reason);
                                  }
                                })
                              }
                              .layoutWeight(1)
                            }, (item: VideoCardItem) => 'rel_' + item.id)
                            if (rowItems.length < this.relatedGridCols()) {
                              Blank().layoutWeight(this.relatedGridCols() - rowItems.length)
                            }
                          }
                          .width('100%')
                          .alignItems(VerticalAlign.Top)
                        }, (rowItems: VideoCardItem[], rIdx: number) => 'rel_r_' + rIdx + '_' + rowItems.map((v: VideoCardItem) => v.id).join('|') + '_' + this.relatedGridCols())
                      }
                      .width('100%')
                    }
                  }

                  Blank().height(this.bottomInset + 24)
                }
                .width('100%')
                .padding({
                  left: this.isCompactSplitPanel() ? 10 : (this.isWideSplitLayout() ? Tokens.pagePad : resolvePagePad(this.winWidthVp)),
                  right: this.isCompactSplitPanel() ? 10 : (this.isWideSplitLayout() ? Tokens.pagePad : resolvePagePad(this.winWidthVp)),
                  top: this.playerPanelContentTopPadFor('intro')
                })
              }
              .width('100%')
              .height('100%')
              .align(Alignment.Top)
              .scrollBar(BarState.Off)
              .onDidScroll(() => {
                const sc: boolean = this.introScroller.currentOffset().yOffset > 140;
                if (sc !== this.introScrolled) {
                  this.introScrolled = sc;
                }
              })
            } else if (tab.id === 'comments') {
              Column() {
                // 常规屏固定排序栏与大肥鱼净化条；小折叠外屏/矮屏有评论时纳入列表首项随正文滚动；开启沉浸光感时移至悬浮顶栏
                if (!this.isPlayerPanelImmersiveActive() && (!this.isCompactPanelHeight() || this.commentsLoading || this.comments.length === 0)) {
                  this.commentSortBar(false)
                  this.commentDafeiyuBar(false)
                }

                if (this.commentsLoading) {
                  Column() {
                    LoadingProgress().width(28).height(28).color(Tokens.accent)
                  }
                  .layoutWeight(1)
                  .width('100%')
                  .padding({ top: this.isPlayerPanelImmersiveActive() ? this.playerPanelContentTopPadFor('comments') : 0 })
                  .justifyContent(FlexAlign.Center)
                } else if (this.comments.length === 0) {
                  Column({ space: 10 }) {
                    if (this.commentClosed) {
                      Text('该视频已关闭评论区')
                        .fontSize(Tokens.fsFoot)
                        .fontColor(Tokens.dim2)
                    } else if (this.commentLoadError !== '') {
                      Text('评论加载失败：' + this.commentLoadError)
                        .fontSize(Tokens.fsFoot)
                        .fontColor(Tokens.dim)
                        .textAlign(TextAlign.Center)
                        .padding({ left: 24, right: 24 })
                      Text('重新加载')
                        .fontSize(12)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.accentInk)
                        .padding({ left: 16, right: 16, top: 7, bottom: 7 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.accent)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                        .onClick(() => {
                          Haptics.tap();
                          void this.reloadComments(this.commentSortMode);
                        })
                    } else if (this.commentFilteredOutCount > 0) {
                      Text('当前页 ' + this.commentFilteredOutCount + ' 条评论已被筛选规则隐藏')
                        .fontSize(Tokens.fsFoot)
                        .fontColor(Tokens.dim)
                        .textAlign(TextAlign.Center)
                        .padding({ left: 24, right: 24 })
                      Row({ space: 10 }) {
                        if (this.commentHasMore) {
                          Text(this.commentLoadingMore ? '加载中...' : '加载下一页')
                            .fontSize(12)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(Tokens.accentInk)
                            .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor(Tokens.accent)
                            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                            .onClick(() => {
                              Haptics.tap();
                              void this.loadMoreComments();
                            })
                        }
                        Text('调整筛选')
                          .fontSize(12)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.accent)
                          .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor(Tokens.accentSoft)
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                          .onClick(() => {
                            Haptics.tap();
                            this.stack.pushPathByName('settings_dyn_comment', null);
                          })
                      }
                    } else {
                      Text('暂无评论，来抢个沙发')
                        .fontSize(Tokens.fsFoot)
                        .fontColor(Tokens.dim2)
                      if (this.detail !== null && this.detail.replyCount > 0) {
                        Text('刷新评论')
                          .fontSize(12)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.accent)
                          .padding({ left: 14, right: 14, top: 6, bottom: 6 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor(Tokens.accentSoft)
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                          .onClick(() => {
                            Haptics.tap();
                            void this.reloadComments(this.commentSortMode);
                          })
                      }
                    }
                  }
                  .layoutWeight(1)
                  .width('100%')
                  .padding({ top: this.isPlayerPanelImmersiveActive() ? this.playerPanelContentTopPadFor('comments') : 0 })
                  .justifyContent(FlexAlign.Center)
                  .alignItems(HorizontalAlign.Center)
                } else {
                  List({ space: this.isCompactPanelHeight() ? 8 : 10 }) {
                    if (this.isCompactPanelHeight() && !this.isPlayerPanelImmersiveActive()) {
                      ListItem() {
                        Column({ space: 4 }) {
                          this.commentSortBar(true)
                          this.commentDafeiyuBar(true)
                        }
                        .width('100%')
                      }
                    }
                    ForEach(this.comments, (c: CommentItem, cIdx: number) => {
                      ListItem() {
                        if (this.isAiFolded(c, c.rpid) && c.rpid !== this.highlightMainRpid) {
                          AiCommentFoldBar({
                            reason: c.aiBotReason ?? '',
                            score: c.aiBotScore ?? 0,
                            isRuleHit: c.aiBotRuleHit === true,
                            canBlock: c.mid > 0,
                            onExpand: () => { this.unfoldAiComment(c.rpid); },
                            onBlock: () => { this.blockAiCommentUser(c); }
                          })
                        } else {
                        Row({ space: 10 }) {
                          Image(c.avatar)
                            .width(34)
                            .height(34)
                            .borderRadius(17)
                            .objectFit(ImageFit.Cover)
                            .backgroundColor(Tokens.surface2)
                            .onClick(() => {
                              if (c.mid > 0) {
                                Haptics.tap();
                                const up: UpSpaceRouteParam = { mid: c.mid, name: c.uname, face: c.avatar };
                                this.stack.pushPathByName('up_space', up);
                              }
                            })
                          Column({ space: 5 }) {
                            Row({ space: 6 }) {
                              Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
                                Text(PrefsStore.formatUpName(c.mid, c.uname))
                                  .fontSize(Tokens.fsCaption)
                                  .fontWeight(FontWeight.Medium)
                                  .fontColor(Tokens.dim)
                                  .maxLines(1)
                                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                                  .flexShrink(1)
                                if (this.isUpComment(c)) {
                                  Text('UP')
                                    .fontSize(9.5)
                                    .fontWeight(FontWeight.Bold)
                                    .fontColor('#FFFFFF')
                                    .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                                    .borderRadius(4)
                                    .backgroundColor(Tokens.accent)
                                    .margin({ left: 5 })
                                    .flexShrink(0)
                                }
                                if (c.level > 0) {
                                  Text('LV' + c.level)
                                    .fontSize(9)
                                    .fontWeight(FontWeight.Bold)
                                    .fontColor('#FFFFFF')
                                    .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                                    .borderRadius(4)
                                    .backgroundColor(Tokens.levelBg)
                                    .margin({ left: 5 })
                                    .flexShrink(0)
                                }
                                if (c.isTop) {
                                  Text('置顶')
                                    .fontSize(9.5)
                                    .fontColor(Tokens.accent)
                                    .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                                    .borderRadius(4)
                                    .backgroundColor(Tokens.accentSoft)
                                    .margin({ left: 5 })
                                    .flexShrink(0)
                                }
                                if (c.upLiked === true) {
                                  Text('UP赞过')
                                    .fontSize(9.5)
                                    .fontColor(Tokens.accent)
                                    .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                                    .borderRadius(4)
                                    .backgroundColor(Tokens.accentSoft)
                                    .margin({ left: 5 })
                                    .flexShrink(0)
                                }
                                if (this.highlightMainRpid !== '' && c.rpid === this.highlightMainRpid) {
                                  Text('定位评论')
                                    .fontSize(9.5)
                                    .fontWeight(FontWeight.Medium)
                                    .fontColor(Tokens.accent)
                                    .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                                    .borderRadius(4)
                                    .backgroundColor(Tokens.accentSoft)
                                    .margin({ left: 5 })
                                    .flexShrink(0)
                                }
                              }
                              .layoutWeight(1)
                              Text(Format.relativeTime(c.ctime) + (c.location !== '' ? (' · ' + c.location.replace('IP属地：', '')) : ''))
                                .fontSize(10.5)
                                .fontColor(Tokens.dim2)
                                .maxLines(1)
                                .flexShrink(0)
                            }
                            .width('100%')
                            .alignItems(VerticalAlign.Center)

                            RichEmoteText({
                              content: c.content,
                              fontSizeVal: Tokens.fsBody,
                              fontColorVal: Tokens.fg,
                              lineHeightVal: 20,
                              maxLinesVal: PrefsStore.settings().commentFoldLines > 0 && this.isLongCommentText(c.content) && !this.isCommentExpanded(c.rpid)
                                ? PrefsStore.settings().commentFoldLines : 0
                            })

                            if (PrefsStore.settings().commentFoldLines > 0 && this.isLongCommentText(c.content)) {
                              Text(this.isCommentExpanded(c.rpid) ? '收起' : '展开全文')
                                .fontSize(11.5)
                                .fontWeight(FontWeight.Medium)
                                .fontColor(Tokens.accent)
                                .padding({ top: 2, bottom: 2 })
                                .onClick(() => {
                                  this.toggleCommentExpanded(c.rpid);
                                })
                            }

                            // 评论中带时间轴（如 03:45）快捷空降跳转胶囊
                            if (Format.extractTimestampSec(c.content) >= 0) {
                              Text('空降至 ' + Format.duration(Format.extractTimestampSec(c.content)))
                                .fontSize(11)
                                .fontWeight(FontWeight.Medium)
                                .fontColor(Tokens.accent)
                                .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                                .borderRadius(Tokens.rPill)
                                .backgroundColor(Tokens.accentSoft)
                                .onClick(() => {
                                  const ts: number = Format.extractTimestampSec(c.content);
                                  if (ts >= 0) {
                                    Haptics.tick();
                                    this.seekAndSync(ts * 1000);
                                    Toast.info('已跳转至 ' + Format.duration(ts));
                                  }
                                })
                            }

                            // 带图评论图片预览（复用全站多图画廊，支持左右滑动切换与一镜到底归位）
                            if (c.images !== undefined && c.images.length > 0) {
                              CommentImageStrip({
                                images: c.images,
                                thumbSize: 84,
                                keyPrefix: 'pcmt_' + c.rpid
                              })
                            }

                            Row({ space: 12 }) {
                              if (PrefsStore.settings().swapCommentLikeDislike) {
                                Row() {
                                  SymbolGlyph(c.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                                    .fontSize(15)
                                    .fontColor([c.isDisliked === true ? Tokens.accent : Tokens.dim2])
                                }
                                .padding({ left: 2, right: 6, top: 5, bottom: 5 })
                                .onClick(() => {
                                  if (!BiliHttp.hasLoginCookie()) {
                                    Toast.info('登录后即可操作');
                                    return;
                                  }
                                  const nextDis: boolean = c.isDisliked !== true;
                                  Haptics.tick();
                                  void BiliVideoApi.dislikeComment(c.oid, c.type, c.rpid, nextDis).then((ok: boolean) => {
                                    if (ok) {
                                      const arr: CommentItem[] = this.comments.slice();
                                      if (cIdx >= 0 && cIdx < arr.length && arr[cIdx].rpid === c.rpid) {
                                        arr[cIdx] = {
                                          rpid: c.rpid, oid: c.oid, type: c.type, mid: c.mid, uname: c.uname,
                                          avatar: c.avatar, level: c.level, content: c.content,
                                          likeCount: c.likeCount,
                                          replyCount: c.replyCount, isLiked: nextDis ? false : c.isLiked,
                                          isDisliked: nextDis, ctime: c.ctime,
                                          location: c.location, isTop: c.isTop, isUpOwner: c.isUpOwner,
                                          subReplies: c.subReplies, isGoods: c.isGoods, images: c.images,
                                          upLiked: c.upLiked, upReplied: c.upReplied,
                                          sign: c.sign, vipStatus: c.vipStatus, officialVerify: c.officialVerify,
                                          aiBotScore: c.aiBotScore, aiBotReason: c.aiBotReason, aiBotRuleHit: c.aiBotRuleHit
                                        };
                                        this.comments = arr;
                                      }
                                    } else {
                                      Toast.err('操作失败，请稍后重试');
                                    }
                                  });
                                })
                              }

                              Row({ space: 4 }) {
                                SymbolGlyph(c.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                                  .fontSize(15)
                                  .fontColor([c.isLiked ? Tokens.accent : Tokens.dim2])
                                Text(c.likeCount > 0 ? Format.count(c.likeCount) : '赞')
                                  .fontSize(11.5)
                                  .fontColor(c.isLiked ? Tokens.accent : Tokens.dim2)
                                  .contentTransition(Motion.numTransitionIfPos(c.likeCount))
                              }
                              .padding({ left: 2, right: 8, top: 5, bottom: 5 })
                              .onClick(() => {
                                if (!BiliHttp.hasLoginCookie()) {
                                  Toast.info('登录后即可点赞评论');
                                  return;
                                }
                                const nextLike: boolean = !c.isLiked;
                                Haptics.tap();
                                void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, nextLike).then((ok: boolean) => {
                                  if (ok) {
                                    const arr: CommentItem[] = this.comments.slice();
                                    if (cIdx >= 0 && cIdx < arr.length && arr[cIdx].rpid === c.rpid) {
                                      arr[cIdx] = {
                                        rpid: c.rpid, oid: c.oid, type: c.type, mid: c.mid, uname: c.uname,
                                        avatar: c.avatar, level: c.level, content: c.content,
                                        likeCount: Math.max(0, c.likeCount + (nextLike ? 1 : -1)),
                                        replyCount: c.replyCount, isLiked: nextLike, isDisliked: false, ctime: c.ctime,
                                        location: c.location, isTop: c.isTop, isUpOwner: c.isUpOwner,
                                        subReplies: c.subReplies, isGoods: c.isGoods, images: c.images,
                                        upLiked: c.upLiked, upReplied: c.upReplied,
                                        sign: c.sign, vipStatus: c.vipStatus, officialVerify: c.officialVerify,
                                        aiBotScore: c.aiBotScore, aiBotReason: c.aiBotReason, aiBotRuleHit: c.aiBotRuleHit
                                      };
                                      this.comments = arr;
                                    }
                                  } else {
                                    Toast.err('点赞失败，请检查登录状态');
                                  }
                                });
                              })

                              if (!PrefsStore.settings().swapCommentLikeDislike) {
                                Row() {
                                  SymbolGlyph(c.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                                    .fontSize(15)
                                    .fontColor([c.isDisliked === true ? Tokens.accent : Tokens.dim2])
                                }
                                .padding({ left: 2, right: 6, top: 5, bottom: 5 })
                                .onClick(() => {
                                  if (!BiliHttp.hasLoginCookie()) {
                                    Toast.info('登录后即可操作');
                                    return;
                                  }
                                  const nextDis: boolean = c.isDisliked !== true;
                                  Haptics.tick();
                                  void BiliVideoApi.dislikeComment(c.oid, c.type, c.rpid, nextDis).then((ok: boolean) => {
                                    if (ok) {
                                      const arr: CommentItem[] = this.comments.slice();
                                      if (cIdx >= 0 && cIdx < arr.length && arr[cIdx].rpid === c.rpid) {
                                        arr[cIdx] = {
                                          rpid: c.rpid, oid: c.oid, type: c.type, mid: c.mid, uname: c.uname,
                                          avatar: c.avatar, level: c.level, content: c.content,
                                          likeCount: c.likeCount,
                                          replyCount: c.replyCount, isLiked: nextDis ? false : c.isLiked,
                                          isDisliked: nextDis, ctime: c.ctime,
                                          location: c.location, isTop: c.isTop, isUpOwner: c.isUpOwner,
                                          subReplies: c.subReplies, isGoods: c.isGoods, images: c.images,
                                          upLiked: c.upLiked, upReplied: c.upReplied,
                                          sign: c.sign, vipStatus: c.vipStatus, officialVerify: c.officialVerify,
                                          aiBotScore: c.aiBotScore, aiBotReason: c.aiBotReason, aiBotRuleHit: c.aiBotRuleHit
                                        };
                                        this.comments = arr;
                                      }
                                    } else {
                                      Toast.err('操作失败，请稍后重试');
                                    }
                                  });
                                })
                              }

                              Text('回复')
                                .fontSize(11.5)
                                .fontColor(Tokens.dim2)
                                .padding({ left: 4, right: 6, top: 5, bottom: 5 })
                                .onClick(() => {
                                  this.openSubReplies(c);
                                })

                              if (c.replyCount > 0) {
                                Text('共 ' + c.replyCount + ' 条回复 >')
                                  .fontSize(11.5)
                                  .fontColor(Tokens.accent)
                                  .padding({ left: 4, right: 4, top: 5, bottom: 5 })
                                  .onClick(() => {
                                    this.openSubReplies(c);
                                  })
                              }
                            }
                            .width('100%')
                            .alignItems(VerticalAlign.Center)
                          }
                          .layoutWeight(1)
                          .alignItems(HorizontalAlign.Start)
                        }
                        .width('100%')
                        .alignItems(VerticalAlign.Top)
                        .padding(12)
                        .borderRadius(Tokens.rCard)
                        .backgroundColor(Mat.cardBg(this.hdsOn))
                        .border(this.highlightMainRpid !== '' && c.rpid === this.highlightMainRpid
                          ? { width: 1.2, color: Tokens.accent }
                          : Mat.cardBorder(this.hdsOn))
                        .parallelGesture(
                          LongPressGesture({ repeat: false, duration: 420 })
                            .onAction(() => {
                              if (Format.copyText(c.content)) {
                                Haptics.success();
                                Toast.ok('已复制评论内容');
                              }
                            })
                        )
                        }
                      }
                    }, (c: CommentItem) => c.oid + '_' + c.rpid + '_' + (c.isLiked ? '1' : '0') + '_' + (c.isDisliked === true ? '1' : '0') + '_' + c.likeCount + '_' + c.replyCount + '_' + (this.isCommentExpanded(c.rpid) ? 'e' : 'c') + '_' + (this.isUpComment(c) ? 'u' : '') + (c.upLiked === true ? 'l' : '') + '_' + (this.highlightMainRpid === c.rpid ? 'hl' : '') + '_' + (this.isAiFolded(c, c.rpid) ? ('af' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0) + (c.aiBotReason ?? '')) : 'an'))
                    ListItem() {
                      Column({ space: 6 }) {
                        if (this.commentLoadingMore) {
                          LoadingProgress().width(20).height(20).color(Tokens.accent)
                        } else if (!this.commentHasMore && this.comments.length > 0) {
                          Text('已加载全部评论').fontSize(11).fontColor(Tokens.dim2)
                        }
                      }
                      .width('100%')
                      .height(this.isCompactPanelHeight() ? Math.max(16, this.bottomInset + 12) : (this.bottomInset + 86))
                      .padding({ top: 10 })
                      .alignItems(HorizontalAlign.Center)
                    }
                  }
                  .layoutWeight(1)
                  .width('100%')
                  .contentStartOffset(this.isPlayerPanelImmersiveActive() ? this.playerPanelContentTopPadFor('comments') : 0)
                  .padding({
                    left: this.isCompactSplitPanel() ? 10 : Tokens.pagePad,
                    right: this.isCompactSplitPanel() ? 10 : Tokens.pagePad,
                    top: this.isPlayerPanelImmersiveActive() ? 0 : (this.isCompactPanelHeight() ? 4 : 8),
                    bottom: 0
                  })
                  .scrollBar(BarState.Off)
                  .edgeEffect(EdgeEffect.Spring)
                  .onReachEnd(() => {
                    void this.loadMoreComments();
                  })
                }
              }
              .width('100%')
              .height('100%')
            } else if (tab.id === 'related') {
              Scroll() {
                Column({ space: 10 }) {
                  ForEach(this.related, (item: VideoCardItem) => {
                    VideoCardView({
                      item: item,
                      columns: 1,
                      compactList: this.isCompactSplitPanel(),
                      entered: true,
                      onOpen: (v: VideoCardItem) => {
                        this.switchToVideo(v);
                      },
                      onBlockUp: (v: VideoCardItem) => {
                        this.handleRelatedBlockUp(v);
                      },
                      onNotInterested: (v: VideoCardItem, reason: VideoNotInterestedReason) => {
                        this.handleRelatedNotInterested(v, reason);
                      }
                    })
                  }, (item: VideoCardItem) => 'rtab_' + item.id)
                  Blank().height(this.bottomInset + 24)
                }
                .width('100%')
                .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: this.playerPanelContentTopPadFor('related') })
              }
              .width('100%')
              .height('100%')
              .align(Alignment.Top)
              .scrollBar(BarState.Off)
            } else {
              // AI 总结 + AI 字幕流式多轮问答（对齐 PiliNara）
              Column() {
                if (!this.isPlayerPanelImmersiveActive()) {
                  Row() {
                    SlidingSegment({
                      options: AI_SUB_TABS,
                      selected: this.aiSubMode,
                      compact: true,
                      onSelect: (id: string) => {
                        this.aiSubMode = id;
                      }
                    })
                    Blank()
                    if (this.aiSubMode === 'summary' && this.aiSummary !== null && !this.aiLoading) {
                      Text('重新总结')
                        .fontSize(11)
                        .fontColor(Tokens.accent)
                        .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.accentSoft)
                        .onClick(() => {
                          Haptics.tap();
                          void this.loadAiSummary();
                        })
                    }
                  }
                  .width('100%')
                  .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 8, bottom: 4 })
                }

                if (this.aiSubMode === 'chat') {
                  AiSubtitleChatView({
                    bvid: this.currentBvid,
                    title: this.detail !== null ? this.detail.title : this.param.title,
                    desc: this.detail !== null ? this.detail.desc : '',
                    subtitleCues: this.subtitleCues,
                    onSeekSec: (sec: number) => {
                      this.seekAndSync(sec * 1000, false);
                      Toast.info('已跳转至 ' + Format.duration(sec));
                    },
                    onOpenSettings: () => {
                      this.stack.pushPathByName('settings_ai', null);
                    }
                  })
                    .layoutWeight(1)
                    .width('100%')
                    .padding({ top: this.isPlayerPanelImmersiveActive() ? this.playerPanelContentTopPadFor('ai') : 0 })
                } else {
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
                          .padding(this.isCompactPanelHeight()
                            ? { top: 16, bottom: 16, left: 16, right: 16 }
                            : { top: 56, bottom: 56, left: 20, right: 20 })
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
                        .padding(this.isCompactPanelHeight()
                          ? { top: 16, bottom: 16, left: 16, right: 16 }
                          : { top: 64, bottom: 64, left: 24, right: 24 })
                        .alignItems(HorizontalAlign.Center)
                      }
                      Blank().height(this.bottomInset + 24)
                    }
                    .width('100%')
                    .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: this.isPlayerPanelImmersiveActive() ? this.playerPanelContentTopPadFor('ai') : 6 })
                  }
                  .layoutWeight(1)
                  .align(Alignment.Top)
                  .scrollBar(BarState.Off)
                }
              }
              .width('100%')
              .height('100%')
            }
              }, (tab: SegmentOption) => 'ptab_' + tab.id)
            }
            .index(this.panelSwiperInitIdx)
            .loop(false)
            .indicator(false)
            .cachedCount(2)
            .effectMode(EdgeEffect.Spring)
            .duration(260)
            .curve(Curve.FastOutSlowIn)
            .onAnimationStart((_fromIdx: number, targetIdx: number) => {
              if (targetIdx >= 0 && targetIdx < this.panelTabs.length) {
                this.panelSwiperInitIdx = targetIdx;
                const nextId: string = this.panelTabs[targetIdx].id;
                if (this.activeTab !== nextId) {
                  this.activeTab = nextId;
                  if (nextId === 'comments' && this.pendingSecondaryLoad !== null) {
                    this.flushPendingSecondaryLoads();
                  }
                  if (nextId === 'ai' && this.aiSummary === null && !this.aiLoading) {
                    void this.loadAiSummary();
                  }
                }
              }
            })
            .onChange((idx: number) => {
              if (idx >= 0 && idx < this.panelTabs.length) {
                this.panelSwiperInitIdx = idx;
                const nextId: string = this.panelTabs[idx].id;
                if (this.activeTab !== nextId) {
                  Haptics.tick();
                  this.activeTab = nextId;
                  if (nextId === 'comments' && this.pendingSecondaryLoad !== null) {
                    this.flushPendingSecondaryLoads();
                  }
                  if (nextId === 'ai' && this.aiSummary === null && !this.aiLoading) {
                    void this.loadAiSummary();
                  }
                }
              }
            })
            .layoutWeight(fillHeight ? 0 : 1)
            .height(fillHeight ? '100%' : undefined)
            .width('100%')
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.TopStart }) {
        if (this.heroActive) {
          Row()
            .width('100%')
            .height('100%')
            .backgroundColor('#000000')
            .opacity(this.heroScrimAlpha)
            .hitTestBehavior(HitTestMode.None)
        }

        Stack({ alignContent: Alignment.TopStart }) {
        Column() {
        // 状态栏黑色顶衬（保活节点，随全屏/左右分栏无缝收放高度，避免反复挂载卸载引发旋转抖动）
        Row()
          .width('100%')
          .height((this.isFullscreen || this.isWideSplitLayout()) ? 0 : this.topInset)
          .backgroundColor('#000000')

        Flex({ direction: this.isWideSplitLayout() ? FlexDirection.Row : FlexDirection.Column }) {
        // 1. 原生视频舞台（直板机/方形内屏置顶，宽横屏展开态左侧分栏；单树保活避免开合重建表面）
        Stack({ alignContent: Alignment.Center }) {
          if (!this.shouldHideVideoSurfaceForHero()) {
            if (this.vrModeActive) {
              VrSurfaceView({
                surfaceKey: 'balabala_vr_surface',
                vrCtrl: this.vrCtrl,
                hdrActive: this.isHdrActive,
                onVideoSurfaceReady: (vSid: string, dSid: string) => {
                  void this.onVrVideoSurfaceReady(vSid, dSid);
                },
                onVideoSurfaceDestroyed: (vSid: string) => {
                  this.vrVideoSurfaceId = '';
                  this.vrDisplaySurfaceId = '';
                  if (this.avCtrl !== null) {
                    this.avCtrl.markSurfaceDetached(vSid);
                  }
                },
                onVrInitFailed: () => {
                  Toast.info('当前设备暂不支持全景渲染，已回退普通画面');
                  this.disableVrMode(false);
                }
              })
                .width('100%')
                .height('100%')
            } else {
              XComponent({
                id: 'balabala_video_surface',
                type: XComponentType.SURFACE,
                controller: this.xController
              })
                .scale({
                  x: this.videoMirrored ? -this.videoScale : this.videoScale,
                  y: this.videoScale
                })
                .translate({ x: this.videoPanX, y: this.videoPanY })
                .animation(this.isZoomInteracting ? null : Motion.flagshipSpring())
                .width(this.renderVideoBox().w)
                .height(this.renderVideoBox().h)
                .hdrBrightness(this.isHdrActive ? 1.0 : 0.0)
                .onLoad(() => {
                  const sid: string = this.xController.getXComponentSurfaceId();
                  void this.onSurfaceReady(sid);
                })
                .onDestroy(() => {
                  const oldSid: string = this.surfaceId;
                  this.surfaceId = '';
                  if (this.avCtrl !== null) {
                    this.avCtrl.markSurfaceDetached(oldSid);
                  }
                })
            }
          }

          // 首帧前封面占位，以及一镜到底退场冻结时作为快照淡出后的无缝底图
          if ((!this.firstFrameReady || this.heroPopFrozen) && !this.audioOnlyMode) {
            Image(this.resolvedStageCover())
              .width('100%')
              .height('100%')
              .objectFit(this.stageCoverFit())
              .syncLoad(this.isLocalStageCover())
          }

          // 一镜到底退场瞬间捕获的实时视频冻结帧（规避 XComponentType.SURFACE 缩放/释放闪黑）
          if (this.heroPopFrozen && this.heroPopSnap !== null && !this.audioOnlyMode) {
            Image(this.heroPopSnap)
              .width(this.renderVideoBox().w)
              .height(this.renderVideoBox().h)
              .objectFit(ImageFit.Fill)
              .syncLoad(true)
              .scale({
                x: this.videoMirrored ? -this.videoScale : this.videoScale,
                y: this.videoScale
              })
              .translate({ x: this.videoPanX, y: this.videoPanY })
              .opacity(this.heroPopSnapOpacity)
          }

          // 原生 60/120Hz 弹幕画布层（视频 + 直播 WS 实时弹幕 / 自适应字号 / 描边阴影 / Pakku 合并 / 正则 / 发送者哈希 / 点击命中）
          DanmakuOverlay({
            items: this.danmakus,
            isLive: this.param.isLive === true,
            isPlaying: this.isPlaying || (this.param.isLive === true && this.liveWsConnected),
            dmEnabled: this.danmakuOn && !this.audioOnlyMode && !this.dataSaverHold,
            seekRevision: this.danmakuSeekRev,
            currentMs: this.param.isLive === true ? 0 : this.currentMs,
            playbackSpeed: this.playbackSpeed,
            opacityLevel: this.danmakuOpacity,
            fontScale: this.danmakuFontScale,
            displayArea: this.effectiveDanmakuArea(),
            speedScale: this.danmakuSpeed,
            lineHeightScale: this.danmakuLineHeight,
            strokeStyle: this.danmakuStrokeStyle,
            strokeWidth: this.danmakuStrokeWidth,
            fontWeightMode: this.danmakuFontWeight,
            topMargin: this.danmakuTopMargin,
            bottomAvoid: this.danmakuBottomAvoidVp(),
            densityMode: this.danmakuDensity,
            minWeight: this.danmakuMinWeight,
            adaptiveSize: this.danmakuAdaptiveSize,
            uniformWhite: this.danmakuUniformWhite,
            liveShowUser: this.danmakuLiveShowUser,
            blockScroll: this.dmBlockScroll,
            blockTop: this.dmBlockTop,
            blockBottom: this.dmBlockBottom,
            blockColor: this.dmBlockColor,
            mergeDup: this.dmMergeDup,
            mergeScaleOn: this.dmMergeScaleOn,
            mergeThreshold: this.dmMergeThreshold,
            mergeRate: this.dmMergeRate,
            blockedWords: this.dmBlockedWords,
            blockedHashes: this.dmBlockedHashes,
            hitBridge: this.dmHitBridge
          })
            .width('100%')
            .height('100%')
            .padding({ top: this.topOverlaySafePad() })
            .opacity(this.heroPopFrozen ? 0 : (this.controlsVisible ? 0.55 : 1.0) * this.heroOverlayOpacity)
            .animation(this.heroActive || this.heroPopFrozen ? null : { duration: 160, curve: Curve.EaseOut })

          // CC / AI 外挂双语字幕实时叠加层（支持主/副双轨独立字号与透明度）
          if (this.subtitleOn && (this.activeSubtitleText !== '' || this.activeSecondarySubText !== '') && !this.audioOnlyMode) {
            Column({ space: this.subtitleSpacing }) {
              Blank()
              if (this.activeSubtitleText !== '') {
                Text(this.activeSubtitleText)
                  .fontSize(this.isFullscreen ? this.subtitleFontSize + 3 : this.subtitleFontSize)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
                  .textAlign(TextAlign.Center)
                  .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                  .borderRadius(6)
                  .backgroundColor('#99000000')
                  .constraintSize({ maxWidth: '88%' })
              }
              if (this.activeSecondarySubText !== '') {
                Text(this.activeSecondarySubText)
                  .fontSize(this.isFullscreen ? this.secondarySubFontSize + 2 : this.secondarySubFontSize)
                  .fontWeight(FontWeight.Normal)
                  .fontColor('#F2FFFFFF')
                  .opacity(this.secondarySubOpacity)
                  .textAlign(TextAlign.Center)
                  .padding({ left: 9, right: 9, top: 3, bottom: 3 })
                  .borderRadius(6)
                  .backgroundColor('#80000000')
                  .constraintSize({ maxWidth: '86%' })
              }
            }
            .width('100%')
            .height('100%')
            .padding({
              bottom: this.controlsVisible
                ? ((this.isFullscreen
                  ? (this.shouldShowHighEnergyBar() ? 80 : 70)
                  : (this.shouldShowHighEnergyBar() ? 60 : 52)) + (this.canSwitchEpisodeList() ? 24 : 0))
                : 14
            })
            .alignItems(HorizontalAlign.Center)
            .opacity(this.heroPopFrozen ? 0 : this.heroOverlayOpacity)
            .hitTestBehavior(HitTestMode.None)
          }

          // 全自定义手势交互层（锁屏时仅响应单击呼出解锁钮；支持三区双击累加、中区竖滑进退全屏、长按上滑锁定+左右调速、横滑上滑取消与智感拇指侧映射）
          Row()
            .width('100%')
            .height('100%')
            .onTouch((ev: TouchEvent) => {
              if (ev.touches.length === 0) {
                return;
              }
              const x: number = ev.touches[0].x;
              const y: number = ev.touches[0].y;
              if (ev.type === TouchType.Down) {
                this.longPressStartX = x;
                this.longPressStartY = y;
                this.longPressLockArmed = false;
              } else if (ev.type === TouchType.Move && this.longPressBoosting) {
                const cfg: AppSettings = PrefsStore.settings();
                if (cfg.longPressSlideUpLock) {
                  const armed: boolean = (this.longPressStartY - y) >= 44;
                  if (armed !== this.longPressLockArmed) {
                    this.longPressLockArmed = armed;
                    Haptics.tick();
                  }
                }
                if (cfg.longPressSlideSpeed) {
                  const step: number = Math.round((x - this.longPressStartX) / 48);
                  const nextIdx: number = Math.max(0, Math.min(LONG_SLIDE_SPEEDS.length - 1, this.longPressBaseSpeedIdx + step));
                  const nextSp: number = LONG_SLIDE_SPEEDS[nextIdx];
                  if (nextSp !== this.playbackSpeed) {
                    this.playbackSpeed = nextSp;
                    if (this.avCtrl !== null) {
                      this.avCtrl.setSpeed(nextSp);
                    }
                    Haptics.tick();
                  }
                }
              }
            })
            .gesture(
              GestureGroup(GestureMode.Parallel,
                GestureGroup(GestureMode.Exclusive,
                  TapGesture({ count: 2 })
                    .onAction((e: GestureEvent) => {
                      if (this.screenLocked || this.isPinching) {
                        return;
                      }
                      const cfg: AppSettings = PrefsStore.settings();
                      if (this.param.isLive === true || cfg.doubleTapAction === 'none') {
                        return;
                      }
                      Haptics.tap();
                      if (cfg.doubleTapAction === 'seek_10' && this.durationMs > 0) {
                        const seekSec: number = Math.max(5, cfg.doubleTapSeekSec);
                        const tapFinger: FingerInfo | undefined = (e.fingerList !== undefined && e.fingerList.length > 0) ? e.fingerList[0] : undefined;
                        const tapX: number = tapFinger !== undefined ? tapFinger.localX : (this.stageW * 0.5);
                        if (tapX < this.stageW * 0.33) {
                          this.seekAndSync(this.currentMs - seekSec * 1000, true);
                          if (cfg.doubleTapStackSeek) {
                            this.triggerStackDoubleSeek('left', seekSec);
                          } else {
                            Toast.info('快退 ' + seekSec + ' 秒');
                          }
                          return;
                        } else if (tapX > this.stageW * 0.67) {
                          this.seekAndSync(this.currentMs + seekSec * 1000, true);
                          if (cfg.doubleTapStackSeek) {
                            this.triggerStackDoubleSeek('right', seekSec);
                          } else {
                            Toast.info('快进 ' + seekSec + ' 秒');
                          }
                          return;
                        }
                      }
                      this.handleUserPlayPause(false);
                      this.controlsVisible = true;
                      this.scheduleAutoHideControls();
                    }),
                  TapGesture({ count: 1 })
                    .onAction((e: GestureEvent) => {
                      if (this.isPinching) {
                        return;
                      }
                      const singleFinger: FingerInfo | undefined = (e.fingerList !== undefined && e.fingerList.length > 0) ? e.fingerList[0] : undefined;
                      if (!this.screenLocked && PrefsStore.settings().danmakuClickEnabled && this.danmakuOn && !this.audioOnlyMode && singleFinger !== undefined) {
                        const tx: number = singleFinger.localX;
                        const ty: number = singleFinger.localY - this.topOverlaySafePad();
                        const hitDm: DanmakuItem | null = this.dmHitBridge.hitTest(tx, ty);
                        if (hitDm !== null) {
                          Haptics.tick();
                          this.showPickedDanmaku(hitDm);
                          return;
                        }
                      }
                      this.pickedDanmaku = null;
                      this.toggleControls();
                    }),
                  LongPressGesture({ repeat: false, duration: PrefsStore.settings().longPressDelayMs })
                    .onAction(() => {
                      if (this.screenLocked || this.isPinching) {
                        return;
                      }
                      const cfg: AppSettings = PrefsStore.settings();
                      if (!cfg.longPressBoostOn || !this.isPlaying || this.param.isLive === true) {
                        return;
                      }
                      Haptics.long();
                      // 若当前已处于「上滑锁定倍速」状态，保留最初锁前原速，绝不被锁定倍速覆盖
                      if (!this.speedLockedBySlide) {
                        this.speedBeforeBoost = this.playbackSpeed;
                      }
                      this.longPressBoosting = true;
                      this.longPressLockArmed = false;
                      this.speedLockedBySlide = false;
                      const startSp: number = this.playbackSpeed > this.speedBeforeBoost ? this.playbackSpeed : cfg.longPressSpeed;
                      let baseIdx: number = 4;
                      let bestDiff: number = 99;
                      for (let i = 0; i < LONG_SLIDE_SPEEDS.length; i++) {
                        const diff: number = Math.abs(LONG_SLIDE_SPEEDS[i] - startSp);
                        if (diff < bestDiff) {
                          bestDiff = diff;
                          baseIdx = i;
                        }
                      }
                      this.longPressBaseSpeedIdx = baseIdx;
                      this.playbackSpeed = startSp;
                      if (this.avCtrl !== null) {
                        this.avCtrl.setSpeed(startSp);
                      }
                    })
                    .onActionEnd(() => {
                      if (this.longPressBoosting) {
                        const lockNow: boolean = this.longPressLockArmed && PrefsStore.settings().longPressSlideUpLock;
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
                  PanGesture({ fingers: 1, direction: PanDirection.All, distance: 12, isFingerCountLimited: true })
                    .onActionStart((e: GestureEvent) => {
                      if (this.screenLocked || this.isPinching) {
                        this.dragMode = '';
                        return;
                      }
                      const cfg: AppSettings = PrefsStore.settings();
                      const panFinger: FingerInfo | undefined = (e.fingerList !== undefined && e.fingerList.length > 0) ? e.fingerList[0] : undefined;
                      const startX: number = panFinger !== undefined ? panFinger.localX : (this.stageW * 0.5);
                      const startY: number = panFinger !== undefined ? panFinger.localY : (this.stageH * 0.5);
                      // 360° 全景模式下，单指全向拖曳直接旋转全景镜头（仅保留 12vp 系统返回侧边防误触）
                      if (this.vrModeActive && !this.audioOnlyMode && !this.dataSaverHold && !this.cellularConfirmHold) {
                        if (Date.now() - this.lastPinchEndMs < 160 || startX < 12 || startX > this.stageW - 12) {
                          this.dragMode = '';
                          return;
                        }
                        this.dragMode = 'vr_look';
                        this.vrPanLastX = 0;
                        this.vrPanLastY = 0;
                        this.vrCtrl.onDragStart();
                        return;
                      }
                      // 若处于放大状态，单指拖动直接平移画面（缩小状态下保留正常进退/亮音手势）
                      if (this.videoScale > 1.0 + VIDEO_SCALE_SNAP_EPS && cfg.pinchZoomOn && !this.audioOnlyMode) {
                        this.dragMode = 'pan';
                        this.isZoomInteracting = true;
                        this.panBaseX = this.videoPanX;
                        this.panBaseY = this.videoPanY;
                        return;
                      }
                      // 双指缩放刚松手短时间内抑制单指顺滑误触（避免先后抬指触发寻址/亮音）
                      if (Date.now() - this.lastPinchEndMs < 180) {
                        this.dragMode = '';
                        return;
                      }
                      this.clearZoomHudTimer();
                      this.zoomHudVisible = false;
                      // 角落防误触（上下左右 8~10% 边缘起手不触发）
                      if (startX < this.stageW * 0.08 || startX > this.stageW * 0.92 ||
                        startY < this.stageH * 0.1 || startY > this.stageH * 0.9) {
                        this.dragMode = '';
                        return;
                      }
                      this.gestureStartMs = this.currentMs;
                      this.seekCancelArmed = false;
                      this.fsSwipeArmed = false;
                      this.fsSwipeAlreadyTriggered = false;
                      this.fsSwipeHudText = '';
                      if (Math.abs(e.offsetX) >= Math.abs(e.offsetY)) {
                        if (cfg.slideSeekOn && this.param.isLive !== true && this.durationMs > 0) {
                          this.dragMode = 'seek';
                          this.seekPanStartOffsetX = e.offsetX;
                          this.isDraggingSlider = true;
                          this.dragPreviewMs = this.currentMs;
                          this.syncDragPreviewFrame(this.dragPreviewMs);
                        } else {
                          this.dragMode = '';
                        }
                      } else {
                        // 中区 1/3 竖滑进退全屏（PiliNara / PiliPlus / BiliPai / YouTube）
                        if (cfg.centerSwipeFullscreen !== 'off' &&
                          startX >= this.stageW * 0.34 && startX <= this.stageW * 0.66) {
                          this.dragMode = 'fullscreen';
                          return;
                        }
                        if (cfg.verticalGestureMode === 'off') {
                          this.dragMode = '';
                          return;
                        }
                        const isLeft: boolean = startX < this.stageW * 0.5;
                        let wantBright: boolean = cfg.verticalGestureMode === 'left_bright_right_vol' ? isLeft : !isLeft;
                        // 鸿蒙智感握姿单手模式：大拇指侧上下滑直接调节音量，对侧调节亮度
                        if (cfg.smartGripOn && cfg.smartGripInvertVert) {
                          const thumbLeft: boolean = SmartGrip.isLeft(this.smartGripOn, this.smartGripSide);
                          wantBright = thumbLeft ? !isLeft : isLeft;
                        }
                        if (wantBright && cfg.leftSlideBrightness) {
                          this.dragMode = 'brightness';
                          if (!this.hasCustomBrightness) {
                            this.brightnessVal = SafeArea.getScreenBrightness(0.5);
                          }
                          this.gestureStartBright = this.brightnessVal;
                          this.gestureHudKind = 'brightness';
                          this.gestureHudPct = Math.round(this.brightnessVal * 100);
                          this.gestureHudText = '亮度 ' + this.gestureHudPct + '%';
                        } else if (!wantBright && cfg.rightSlideVolume) {
                          this.dragMode = 'volume';
                          if (this.volPanelHideTimer >= 0) {
                            clearTimeout(this.volPanelHideTimer);
                            this.volPanelHideTimer = -1;
                          }
                          if (!this.sysVolReady) {
                            this.initSystemVolume();
                          }
                          if (this.sysVolReady) {
                            const curVol: number = this.readFreshSystemVolume();
                            this.gestureStartSysVol = curVol;
                            this.sysVolLevel = curVol;
                            this.volPanelMounted = true;
                            const span: number = Math.max(1, this.sysVolMax - this.sysVolMin);
                            this.gestureHudPct = Math.round(((curVol - this.sysVolMin) / span) * 100);
                          } else {
                            this.gestureStartSysVol = this.volumeVal;
                            this.gestureHudPct = Math.round(this.volumeVal * 100);
                          }
                          this.gestureHudKind = 'volume';
                          this.gestureHudText = '音量 ' + this.gestureHudPct + '%';
                        } else {
                          this.dragMode = '';
                        }
                      }
                    })
                    .onActionUpdate((e: GestureEvent) => {
                      if (this.isPinching) {
                        return;
                      }
                      if (this.dragMode === 'vr_look') {
                        const dx: number = e.offsetX - this.vrPanLastX;
                        const dy: number = e.offsetY - this.vrPanLastY;
                        this.vrPanLastX = e.offsetX;
                        this.vrPanLastY = e.offsetY;
                        this.vrCtrl.onDragDelta(dx, dy, this.stageW, this.stageH, true);
                      } else if (this.dragMode === 'pan') {
                        const maxX: number = this.maxVideoPanX(this.videoScale);
                        const maxY: number = this.maxVideoPanY(this.videoScale);
                        this.videoPanX = Math.max(-maxX, Math.min(maxX, this.panBaseX + e.offsetX));
                        this.videoPanY = Math.max(-maxY, Math.min(maxY, this.panBaseY + e.offsetY));
                      } else if (this.dragMode === 'fullscreen') {
                        const cfg: AppSettings = PrefsStore.settings();
                        const dist: number = this.isFullscreen
                          ? e.offsetY
                          : (cfg.centerSwipeFullscreen === 'down_enter' ? e.offsetY : -e.offsetY);
                        if (cfg.swipeFullscreenOnRelease) {
                          const armed: boolean = dist >= 48;
                          if (armed !== this.fsSwipeArmed) {
                            this.fsSwipeArmed = armed;
                            Haptics.tick();
                          }
                          if (this.isFullscreen) {
                            this.fsSwipeHudText = armed
                              ? '松手退出全屏（拉回取消）'
                              : (dist > 8 ? '继续下滑退出全屏' : '已取消退出全屏');
                          } else {
                            this.fsSwipeHudText = armed
                              ? '松手进入全屏（拉回取消）'
                              : (dist > 8
                                ? (cfg.centerSwipeFullscreen === 'down_enter' ? '继续下滑进入全屏' : '继续上滑进入全屏')
                                : '已取消进入全屏');
                          }
                        } else if (dist >= 48 && !this.fsSwipeAlreadyTriggered) {
                          this.fsSwipeAlreadyTriggered = true;
                          this.fsSwipeHudText = '';
                          this.dragMode = '';
                          this.toggleFullscreen();
                        }
                      } else if (this.dragMode === 'seek' && this.durationMs > 0) {
                        const cfg: AppSettings = PrefsStore.settings();
                        if (cfg.slideSeekCancelUp) {
                          const cancelNow: boolean = e.offsetY <= -48;
                          if (cancelNow !== this.seekCancelArmed) {
                            this.seekCancelArmed = cancelNow;
                            Haptics.tick();
                          }
                        }
                        if (!this.seekCancelArmed) {
                          const deltaMs: number = this.computeSlideSeekDeltaMs(e.offsetX, cfg.slideSeekRange);
                          this.dragPreviewMs = Math.max(0, Math.min(this.durationMs, this.gestureStartMs + deltaMs));
                          this.syncDragPreviewFrame(this.dragPreviewMs);
                        }
                      } else if (this.dragMode === 'brightness') {
                        const dragSpan: number = this.isFullscreen ? Math.max(280, this.stageH * 0.78) : Math.max(260, this.stageH * 1.15);
                        const ratioDelta: number = -e.offsetY / dragSpan;
                        const nextBright: number = Math.max(0.02, Math.min(1.0, this.gestureStartBright + ratioDelta));
                        this.brightnessVal = nextBright;
                        this.hasCustomBrightness = true;
                        void SafeArea.setScreenBrightness(nextBright);
                        this.gestureHudKind = 'brightness';
                        this.gestureHudPct = Math.round(nextBright * 100);
                        this.gestureHudText = '亮度 ' + this.gestureHudPct + '%';
                      } else if (this.dragMode === 'volume') {
                        // 线性 1:1 映射系统媒体音量（基于起始音量 + 累计位移 / 滑动行程，彻底杜绝帧累积加速度）
                        const dragSpan: number = this.isFullscreen ? Math.max(280, this.stageH * 0.78) : Math.max(260, this.stageH * 1.15);
                        const ratioDelta: number = -e.offsetY / dragSpan;
                        if (this.sysVolReady) {
                          const span: number = Math.max(1, this.sysVolMax - this.sysVolMin);
                          const targetFloat: number = Math.max(
                            this.sysVolMin,
                            Math.min(this.sysVolMax, this.gestureStartSysVol + ratioDelta * span)
                          );
                          const targetStep: number = Math.round(targetFloat);
                          if (targetStep !== this.sysVolLevel) {
                            this.sysVolLevel = targetStep;
                            Haptics.tick();
                          }
                          const pct: number = Math.round(((targetStep - this.sysVolMin) / span) * 100);
                          this.gestureHudKind = 'volume';
                          this.gestureHudPct = pct;
                          this.gestureHudText = '音量 ' + pct + '%';
                        } else {
                          const nextVol: number = Math.max(0.0, Math.min(1.0, this.gestureStartSysVol + ratioDelta));
                          this.volumeVal = nextVol;
                          if (this.avCtrl !== null) {
                            this.avCtrl.setVolume(nextVol);
                          }
                          this.gestureHudKind = 'volume';
                          this.gestureHudPct = Math.round(nextVol * 100);
                          this.gestureHudText = '音量 ' + this.gestureHudPct + '%';
                        }
                      }
                    })
                    .onActionEnd((e: GestureEvent) => {
                      if (this.dragMode === 'vr_look') {
                        this.vrCtrl.onDragEnd(e.velocityX, e.velocityY, this.stageW, this.stageH, true);
                      } else if (this.dragMode === 'seek' && this.isDraggingSlider) {
                        const cancelled: boolean = this.seekCancelArmed;
                        this.isDraggingSlider = false;
                        this.seekCancelArmed = false;
                        if (cancelled) {
                          Toast.info('已取消进度跳转');
                        } else {
                          this.seekAndSync(this.dragPreviewMs, true);
                        }
                      } else if (this.dragMode === 'fullscreen') {
                        const doToggle: boolean = this.fsSwipeArmed && !this.fsSwipeAlreadyTriggered;
                        this.fsSwipeArmed = false;
                        this.fsSwipeAlreadyTriggered = false;
                        this.fsSwipeHudText = '';
                        if (doToggle) {
                          this.toggleFullscreen();
                        }
                      }
                      if (this.dragMode === 'volume' && this.volPanelMounted) {
                        if (this.volPanelHideTimer >= 0) {
                          clearTimeout(this.volPanelHideTimer);
                        }
                        this.volPanelHideTimer = setTimeout(() => {
                          this.volPanelHideTimer = -1;
                          this.volPanelMounted = false;
                        }, 500);
                      }
                      if (this.dragMode === 'pan' && !this.isPinching) {
                        this.isZoomInteracting = false;
                      }
                      this.dragMode = '';
                      this.gestureHudKind = '';
                      this.gestureHudText = '';
                    })
                    .onActionCancel(() => {
                      if (this.dragMode === 'vr_look') {
                        this.vrCtrl.onDragCancel();
                      }
                      if (this.isDraggingSlider) {
                        this.isDraggingSlider = false;
                      }
                      this.seekCancelArmed = false;
                      this.fsSwipeArmed = false;
                      this.fsSwipeAlreadyTriggered = false;
                      this.fsSwipeHudText = '';
                      if (this.volPanelMounted) {
                        if (this.volPanelHideTimer >= 0) {
                          clearTimeout(this.volPanelHideTimer);
                        }
                        this.volPanelHideTimer = setTimeout(() => {
                          this.volPanelHideTimer = -1;
                          this.volPanelMounted = false;
                        }, 500);
                      }
                      if (this.dragMode === 'pan' && !this.isPinching) {
                        this.isZoomInteracting = false;
                      }
                      this.dragMode = '';
                      this.gestureHudKind = '';
                      this.gestureHudText = '';
                    })
                ),
                PinchGesture({ fingers: 2 })
                  .onActionStart(() => {
                    if (this.vrModeActive && !this.screenLocked && !this.audioOnlyMode &&
                      !this.dataSaverHold && !this.cellularConfirmHold) {
                      this.cancelDragForPinch();
                      this.isPinching = true;
                      this.vrCtrl.onPinchStart();
                      this.showVrFovHud(true);
                      return;
                    }
                    if (this.screenLocked || !PrefsStore.settings().pinchZoomOn || this.audioOnlyMode ||
                      this.dataSaverHold || this.cellularConfirmHold) {
                      this.isPinching = false;
                      return;
                    }
                    this.cancelDragForPinch();
                    this.isPinching = true;
                    this.isZoomInteracting = true;
                    this.pinchBaseScale = this.videoScale;
                    this.pinchBasePanX = this.videoPanX;
                    this.pinchBasePanY = this.videoPanY;
                    this.pinchHitEdge = false;
                    this.pinchLastSide = this.videoScale < 1.0 ? -1 : (this.videoScale > 1.0 ? 1 : 0);
                    this.clearZoomHudTimer();
                    this.zoomHudVisible = true;
                  })
                  .onActionUpdate((e: GestureEvent) => {
                    if (this.vrModeActive && this.isPinching && !this.screenLocked && !this.audioOnlyMode) {
                      if (!Number.isFinite(e.scale) || e.scale <= 0) {
                        return;
                      }
                      const nextFov: number = this.vrCtrl.onPinchUpdate(e.scale);
                      this.vrFovDeg = Math.round(nextFov);
                      this.showVrFovHud(true);
                      return;
                    }
                    if (!this.isPinching || this.screenLocked || !PrefsStore.settings().pinchZoomOn || this.audioOnlyMode) {
                      return;
                    }
                    if (!Number.isFinite(e.scale) || e.scale <= 0) {
                      return;
                    }
                    const rawS: number = this.pinchBaseScale * e.scale;
                    const nextS: number = Math.max(VIDEO_SCALE_MIN, Math.min(VIDEO_SCALE_MAX, rawS));
                    const atEdge: boolean = rawS <= VIDEO_SCALE_MIN || rawS >= VIDEO_SCALE_MAX;
                    if (atEdge && !this.pinchHitEdge) {
                      this.pinchHitEdge = true;
                      Haptics.tick();
                    } else if (!atEdge) {
                      this.pinchHitEdge = false;
                    }
                    const nextSide: number = nextS < 1.0 ? -1 : (nextS > 1.0 ? 1 : 0);
                    if (this.pinchLastSide !== 0 && nextSide !== this.pinchLastSide) {
                      Haptics.tick();
                    }
                    if (nextSide !== 0) {
                      this.pinchLastSide = nextSide;
                    }
                    this.videoScale = nextS;
                    if (nextS <= 1.02) {
                      this.videoPanX = 0;
                      this.videoPanY = 0;
                    } else {
                      const ratio: number = nextS / Math.max(VIDEO_SCALE_MIN, this.pinchBaseScale);
                      const maxX: number = this.maxVideoPanX(nextS);
                      const maxY: number = this.maxVideoPanY(nextS);
                      this.videoPanX = Math.max(-maxX, Math.min(maxX, this.pinchBasePanX * ratio));
                      this.videoPanY = Math.max(-maxY, Math.min(maxY, this.pinchBasePanY * ratio));
                    }
                    this.zoomHudVisible = true;
                  })
                  .onActionEnd(() => {
                    if (this.vrModeActive) {
                      this.isPinching = false;
                      this.lastPinchEndMs = Date.now();
                      this.showVrFovHud(false);
                      return;
                    }
                    this.finishPinchZoom();
                  })
                  .onActionCancel(() => {
                    if (this.vrModeActive) {
                      this.isPinching = false;
                      this.lastPinchEndMs = Date.now();
                      this.showVrFovHud(false);
                      return;
                    }
                    this.finishPinchZoom();
                  })
              )
            )

          // 听视频（纯音频省流模式）专辑视觉封面舞台（置于全屏手势层之上，背景与装饰元素透传手势，仅「切换回视频画面」按钮拦截点击）
          if (this.audioOnlyMode && this.playError === '') {
            Column({ space: this.isFullscreen ? 10 : (this.stageH < 235 ? 6 : 8) }) {
              Image(this.detail !== null && this.detail.cover !== '' ? this.detail.cover : this.param.cover)
                .width(this.audioOnlyCoverSize())
                .height(this.audioOnlyCoverSize())
                .borderRadius(this.audioOnlyCoverSize() / 2)
                .objectFit(ImageFit.Cover)
                .border({ width: 2, color: Tokens.accent })
                .hitTestBehavior(HitTestMode.None)
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.headphones'))
                  .fontSize(14)
                  .fontColor([Tokens.accent])
                  .hitTestBehavior(HitTestMode.None)
                Text('听视频模式')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#E6FFFFFF')
                  .hitTestBehavior(HitTestMode.None)
              }
              .hitTestBehavior(HitTestMode.None)
              if (!this.screenLocked) {
                Text('切换回视频画面')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
                  .padding({ left: 14, right: 14, top: 6, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor('#66FFFFFF')
                  .border({ width: 0.5, color: '#40FFFFFF' })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .hitTestBehavior(HitTestMode.Block)
                  .onClick(() => {
                    void this.toggleAudioOnlyMode();
                  })
              }
            }
            .width('100%')
            .height('100%')
            .padding({ bottom: this.audioOnlyBottomAvoid() })
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            .backgroundColor('#E60B0D12')
            .hitTestBehavior(HitTestMode.None)
          }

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
                  void this.loadVideoSession(this.currentBvid, this.currentCid, this.currentAid);
                })
            }
            .padding(16)
            .borderRadius(Tokens.rCard)
            .backgroundColor('#BF000000')
          }

          // 暂停时的中央大播放按钮（受「手势操控 / 中央播放按钮」控制；听视频模式隐藏以免遮挡专辑封面）
          if (!this.isPlaying && !this.isBuffering && this.playError === '' && !this.audioOnlyMode &&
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
              this.handleUserPlayPause(true);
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
              Row({ space: 10 }) {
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
                      void this.startLivePlayback(this.param.roomId, true, false);
                    } else if (this.detail !== null && this.detail.isBangumi === true) {
                      void this.loadBangumiSession(this.detail.seasonId ?? (this.param.seasonId ?? 0), this.currentEpId, this.currentAid);
                    } else {
                      void this.loadVideoSession(this.currentBvid, this.currentCid, this.currentAid);
                    }
                  })
                if (this.audioOnlyMode) {
                  Text('切回视频画面')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFF')
                    .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor('#59FFFFFF')
                    .border({ width: 0.5, color: '#40FFFFFF' })
                    .onClick(() => {
                      void this.toggleAudioOnlyMode();
                    })
                }
              }
            }
            .padding(14)
            .borderRadius(Tokens.rCard)
            .backgroundColor('#B3000000')
          }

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
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFF')
                }
                if (PrefsStore.settings().longPressSlideSpeed) {
                  Row({ space: 6 }) {
                    ForEach(LONG_SLIDE_SPEEDS, (sp: number) => {
                      Text(sp + 'x')
                        .fontSize(10.5)
                        .fontWeight(this.playbackSpeed === sp ? FontWeight.Bold : FontWeight.Normal)
                        .fontColor(this.playbackSpeed === sp ? Tokens.accent : '#A6FFFFFF')
                    }, (sp: number) => 'lps_' + sp)
                  }
                }
                if (PrefsStore.settings().longPressSlideUpLock) {
                  Row({ space: 4 }) {
                    SymbolGlyph($r('sys.symbol.chevron_up'))
                      .fontSize(11)
                      .fontColor([this.longPressLockArmed ? Tokens.accent : '#CCFFFFFF'])
                    Text(this.longPressLockArmed ? '已触发锁定区' : (PrefsStore.settings().longPressSlideSpeed ? '左右调速 · 上滑锁定' : '上滑锁定'))
                      .fontSize(10.5)
                      .fontColor(this.longPressLockArmed ? Tokens.accent : '#CCFFFFFF')
                  }
                }
              }
              .padding({ left: 14, right: 14, top: 7, bottom: 7 })
              .borderRadius(Tokens.rCard)
              .backgroundColor(this.longPressLockArmed ? '#CC111827' : '#B8000000')
              .border({ width: this.longPressLockArmed ? 1 : 0.5, color: this.longPressLockArmed ? Tokens.accent : '#33FFFFFF' })
              .alignItems(HorizontalAlign.Center)
            }
            .width('100%')
            .padding({ top: this.topOverlaySafePad() + 8 })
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
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
              }
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor('#B8000000')
              .onClick(() => {
                Haptics.soft();
                this.speedLockedBySlide = false;
                this.playbackSpeed = this.speedBeforeBoost;
                if (this.avCtrl !== null) {
                  this.avCtrl.setSpeed(this.speedBeforeBoost);
                }
                Toast.info('已恢复 ' + this.speedBeforeBoost + 'x 倍速');
              })
            }
            .width('100%')
            .padding({ top: this.topOverlaySafePad() + 8 })
            .alignItems(HorizontalAlign.Center)
            .position({ x: 0, y: 0 })
            .hitTestBehavior(HitTestMode.Transparent)
          }

          // 点选弹幕快捷互动浮卡（支持弹幕点赞 / 复制 / 屏蔽词 / 屏蔽发送者 / 打开弹幕列表，自适应窄屏与全屏）
          if (this.pickedDanmaku !== null) {
            Column({ space: 7 }) {
              Row({ space: 6 }) {
                if (this.param.isLive !== true) {
                  Text(Format.durationMs(this.pickedDanmaku.progressMs))
                    .fontSize(10)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFE4EC')
                    .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rSm)
                    .backgroundColor('#59FB7299')
                    .flexShrink(0)
                }
                Text((this.pickedDanmaku.senderName !== undefined && this.pickedDanmaku.senderName !== ''
                  ? (this.pickedDanmaku.senderName + ': ') : '') + this.pickedDanmaku.content)
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.xmark'))
                    .fontSize(11)
                    .fontColor(['#B3FFFFFF'])
                }
                .width(22)
                .height(22)
                .borderRadius(11)
                .backgroundColor('#24FFFFFF')
                .flexShrink(0)
                .onClick(() => {
                  this.pickedDanmaku = null;
                })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
                if (this.canLikeDanmaku(this.pickedDanmaku)) {
                  Row({ space: 4 }) {
                    SymbolGlyph(this.isDanmakuLiked(this.pickedDanmaku)
                      ? $r('sys.symbol.hand_thumbsup_fill')
                      : $r('sys.symbol.hand_thumbsup'))
                      .fontSize(12.5)
                      .fontColor(['#FFFFFF'])
                    Text(this.danmakuLikeCount(this.pickedDanmaku) > 0
                      ? Format.count(this.danmakuLikeCount(this.pickedDanmaku))
                      : (this.isDanmakuLiked(this.pickedDanmaku) ? '已赞' : '点赞'))
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#FFFFFF')
                  }
                  .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
                  .margin({ right: 6, bottom: 4 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.isDanmakuLiked(this.pickedDanmaku) ? Tokens.accent : '#42FFFFFF')
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                  .onClick(() => {
                    if (this.pickedDanmaku !== null) {
                      this.toggleDanmakuLike(this.pickedDanmaku);
                    }
                  })
                }
                Text('复制')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
                  .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
                  .margin({ right: 6, bottom: 4 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor('#38FFFFFF')
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                  .onClick(() => {
                    if (this.pickedDanmaku !== null && Format.copyText(this.pickedDanmaku.content)) {
                      Haptics.success();
                      Toast.ok('已复制弹幕');
                    }
                    this.pickedDanmaku = null;
                  })
                Text('屏蔽词')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
                  .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
                  .margin({ right: 6, bottom: 4 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor('#80EF4444')
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                  .onClick(() => {
                    if (this.pickedDanmaku !== null) {
                      const kw: string = this.pickedDanmaku.content.trim();
                      if (kw !== '' && this.dmBlockedWords.indexOf(kw) < 0) {
                        const next: string[] = this.dmBlockedWords.slice();
                        next.push(kw);
                        this.dmBlockedWords = next;
                        this.saveDanmakuPrefs();
                        Haptics.soft();
                        Toast.ok('已屏蔽该弹幕词');
                      }
                    }
                    this.pickedDanmaku = null;
                  })
                if (this.pickedDanmaku.senderHash !== undefined && this.pickedDanmaku.senderHash !== '') {
                  Text('屏蔽TA')
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFF')
                    .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
                    .margin({ right: 6, bottom: 4 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor('#99DC2626')
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                    .onClick(() => {
                      if (this.pickedDanmaku !== null && this.pickedDanmaku.senderHash !== undefined) {
                        const h: string = this.pickedDanmaku.senderHash;
                        if (h !== '' && this.dmBlockedHashes.indexOf(h) < 0) {
                          const next: string[] = this.dmBlockedHashes.slice();
                          next.push(h);
                          this.dmBlockedHashes = next;
                          this.saveDanmakuPrefs();
                          Haptics.soft();
                          Toast.ok('已屏蔽该弹幕发送者');
                        }
                      }
                      this.pickedDanmaku = null;
                    })
                }
                if (this.param.isLive !== true) {
                  Text('列表')
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#E6FFFFFF')
                    .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
                    .margin({ bottom: 4 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor('#2EFFFFFF')
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                    .onClick(() => {
                      this.pickedDanmaku = null;
                      this.openDanmakuListSheet();
                    })
                }
              }
              .width('100%')
            }
            .constraintSize({ maxWidth: Math.min(392, Math.max(248, this.effectiveStageW() - 24)) })
            .padding({ left: 12, right: 10, top: 8, bottom: 8 })
            .borderRadius(Tokens.rCard)
            .backgroundColor('#E0111827')
            .border({ width: 0.6, color: '#45FFFFFF' })
            .shadow({ radius: 14, color: '#59000000', offsetY: 4 })
            .position({ x: 12, y: this.topOverlaySafePad() + 42 })
            .onClick(() => {
              this.schedulePickedDmAutoHide(5500);
            })
          }

          if (this.gestureHudText !== '') {
            Row({ space: 10 }) {
              SymbolGlyph(this.gestureHudKind === 'brightness'
                ? $r('sys.symbol.sun_max')
                : (this.gestureHudPct <= 0 ? $r('sys.symbol.speaker_slash') : $r('sys.symbol.speaker_wave_2')))
                .fontSize(17)
                .fontColor(['#FFFFFF'])

              Stack({ alignContent: Alignment.Start }) {
                Row()
                  .width(104)
                  .height(4)
                  .borderRadius(2)
                  .backgroundColor('#4DFFFFFF')
                Row()
                  .width(Math.max(0, Math.min(104, Math.round(104 * (this.gestureHudPct / 100)))))
                  .height(4)
                  .borderRadius(2)
                  .backgroundColor(Tokens.accent)
              }
              .width(104)
              .height(4)

              Text(this.gestureHudPct + '%')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFFFFF')
                .width(38)
                .textAlign(TextAlign.End)
            }
            .padding({ left: 14, right: 14, top: 10, bottom: 10 })
            .borderRadius(Tokens.rPill)
            .backgroundColor('#C4000000')
            .border({ width: 0.5, color: '#2EFFFFFF' })
            .alignItems(VerticalAlign.Center)
            .hitTestBehavior(HitTestMode.None)
          }

          // 360° 全景双指缩放 FOV 提示 HUD
          if (this.vrModeActive && this.vrFovHudVisible && this.gestureHudText === '' && !this.isDraggingSlider) {
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(14)
                .fontColor(['#FFFFFF'])
              Text('全景视场角 ' + Math.round(this.vrFovDeg) + '°')
                .fontSize(12.5)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
            }
            .padding({ left: 14, right: 14, top: 7, bottom: 7 })
            .borderRadius(Tokens.rPill)
            .backgroundColor('#C4000000')
            .border({ width: 0.5, color: '#38FFFFFF' })
            .hitTestBehavior(HitTestMode.None)
          }

          // 双指缩放倍率 HUD（对数对称刻度条：左端 0.25x 缩小 4 倍 <-> 中点 1.0x <-> 右端 4.0x 放大 4 倍）
          if (this.zoomHudVisible && this.gestureHudText === '' && !this.isDraggingSlider && this.fsSwipeHudText === '') {
            Row({ space: 10 }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(16)
                .fontColor(['#FFFFFF'])

              Stack({ alignContent: Alignment.Center }) {
                Row()
                  .width(104)
                  .height(4)
                  .borderRadius(2)
                  .backgroundColor('#4DFFFFFF')
                Row()
                  .width(1.5)
                  .height(8)
                  .borderRadius(1)
                  .backgroundColor('#A6FFFFFF')
                if (this.zoomHudBarWidth() > 0) {
                  Row()
                    .width(this.zoomHudBarWidth())
                    .height(4)
                    .borderRadius(2)
                    .backgroundColor(Tokens.accent)
                    .position({ x: this.zoomHudBarStartX(), y: 2 })
                }
              }
              .width(104)
              .height(8)

              Text(this.formatVideoScale(this.videoScale))
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Bold)
                .fontColor(!this.isVideoZoomed() ? Tokens.accent : '#FFFFFF')
                .width(46)
                .textAlign(TextAlign.End)
            }
            .padding({ left: 14, right: 14, top: 10, bottom: 10 })
            .borderRadius(Tokens.rPill)
            .backgroundColor('#C4000000')
            .border({ width: 0.5, color: '#2EFFFFFF' })
            .alignItems(VerticalAlign.Center)
            .hitTestBehavior(HitTestMode.None)
          }

          // 三区双击连续累加跳转侧边 HUD（<< -20s / +30s >>）
          if (this.dblSeekSide !== '' && this.dblSeekAccumSec > 0) {
            Row({ space: 6 }) {
              if (this.dblSeekSide === 'left') {
                SymbolGlyph($r('sys.symbol.backward_end_fill'))
                  .fontSize(15)
                  .fontColor(['#FFFFFF'])
                Text('-' + this.dblSeekAccumSec + 's')
                  .fontSize(Tokens.fsSub)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
              } else {
                Text('+' + this.dblSeekAccumSec + 's')
                  .fontSize(Tokens.fsSub)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                SymbolGlyph($r('sys.symbol.forward_end_fill'))
                  .fontSize(15)
                  .fontColor(['#FFFFFF'])
              }
            }
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .borderRadius(Tokens.rPill)
            .backgroundColor('#C4000000')
            .border({ width: 0.5, color: '#38FFFFFF' })
            .position({ x: this.dblSeekSide === 'left' ? '12%' : '68%', y: '42%' })
            .hitTestBehavior(HitTestMode.None)
          }

          // 中区竖滑进退全屏松手确认 HUD（PiliNara 防误触）
          if (this.fsSwipeHudText !== '') {
            Row({ space: 7 }) {
              SymbolGlyph(this.isFullscreen ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_up'))
                .fontSize(14)
                .fontColor([this.fsSwipeArmed ? Tokens.accent : '#FFFFFF'])
              Text(this.fsSwipeHudText)
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.fsSwipeArmed ? Tokens.accent : '#FFFFFF')
            }
            .padding({ left: 14, right: 14, top: 9, bottom: 9 })
            .borderRadius(Tokens.rPill)
            .backgroundColor('#CC000000')
            .border({ width: this.fsSwipeArmed ? 1 : 0.5, color: this.fsSwipeArmed ? Tokens.accent : '#33FFFFFF' })
            .hitTestBehavior(HitTestMode.None)
          }

          if (this.isDraggingSlider) {
            Column({ space: 5 }) {
              if (this.seekCancelArmed) {
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.xmark'))
                    .fontSize(14)
                    .fontColor(['#F87171'])
                  Text('松手取消跳转 · 保持原进度')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#FCA5A5')
                }
              } else {
                if (this.dragPreviewSheetUrl !== '') {
                  VideoShotPreviewCanvas({
                    cache: this.videoShotCache,
                    sheetUrl: this.dragPreviewSheetUrl,
                    col: this.dragPreviewCol,
                    row: this.dragPreviewRow,
                    renderRev: this.dragPreviewRev,
                    boxW: this.previewShotBoxW(),
                    boxH: this.previewShotBoxH()
                  })
                }
                Text(Format.durationMs(this.dragPreviewMs) + ' / ' + Format.durationMs(this.durationMs))
                  .fontSize(Tokens.fsSub)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                if (this.viewPointBadgeAt(this.dragPreviewMs) !== '') {
                  Row({ space: 4 }) {
                    SymbolGlyph($r('sys.symbol.list_bullet'))
                      .fontSize(11)
                      .fontColor([Tokens.accent])
                    Text(this.viewPointBadgeAt(this.dragPreviewMs))
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#FFFFFF')
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .constraintSize({ maxWidth: 200 })
                  }
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor('#33FFFFFF')
                  .alignItems(VerticalAlign.Center)
                }
                if (this.dragMode === 'seek' && PrefsStore.settings().slideSeekCancelUp) {
                  Text('上滑取消跳转')
                    .fontSize(10.5)
                    .fontColor('#B3FFFFFF')
                }
              }
            }
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .borderRadius(Tokens.rCard)
            .backgroundColor(this.seekCancelArmed ? '#D92B0F14' : '#CC000000')
            .border({ width: this.seekCancelArmed ? 1 : 0.5, color: this.seekCancelArmed ? '#EF4444' : '#33FFFFFF' })
            .alignItems(HorizontalAlign.Center)
            .hitTestBehavior(HitTestMode.None)
          }

          // 全屏防误触锁屏钮（左侧居中悬浮 + 可选右侧镜像锁屏钮）
          if (this.isFullscreen && this.controlsVisible && PrefsStore.settings().showFullscreenLockBtn) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph(this.screenLocked ? $r('sys.symbol.lock_fill') : $r('sys.symbol.lock_open'))
                .fontSize(22)
                .fontColor([this.screenLocked ? Tokens.accent : '#FFFFFF'])
            }
            .width(46)
            .height(46)
            .borderRadius(23)
            .backgroundColor('#73000000')
            .position({ x: 18, y: '43%' })
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => {
              this.toggleScreenLock();
            })

            if (PrefsStore.settings().fullscreenRightLock) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph(this.screenLocked ? $r('sys.symbol.lock_fill') : $r('sys.symbol.lock_open'))
                  .fontSize(22)
                  .fontColor([this.screenLocked ? Tokens.accent : '#FFFFFF'])
              }
              .width(46)
              .height(46)
              .borderRadius(23)
              .backgroundColor('#73000000')
              .position({ x: '100%', y: '43%' })
              .translate({ x: -64 })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                this.toggleScreenLock();
              })
            }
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
            .position({ x: 14, y: this.isFullscreen ? '72%' : Math.max(44, Math.min(140, Math.round(this.stageH - 44))) })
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
                .width(Math.min(100, Math.max(0, (this.currentMs / this.durationMs) * 100)).toFixed(2) + '%')
                .height(2.5)
                .backgroundColor(Tokens.accent)
              ForEach(this.sponsorSegments, (seg: SponsorSegment) => {
                Row()
                  .width(this.sponsorBarWidthPct(seg))
                  .height(2.5)
                  .backgroundColor(seg.color)
                  .position({ x: this.sponsorBarStartPct(seg), y: 0 })
              }, (seg: SponsorSegment) => seg.uuid)
            }
            .width('100%')
            .height(2.5)
            .position({ x: 0, y: '100%' })
            .translate({ y: this.isPortraitFullscreen() ? -(this.bottomInset + 2.5) : -2.5 })
            .hitTestBehavior(HitTestMode.None)
          }

          // 顶部与底部播放控制条（锁屏时隐藏以免误触）
          if (this.controlsVisible && !this.screenLocked) {
            Column() {
              // 顶部条（返回键与顶栏适度上移紧贴安全区，展示实时观看人数胶囊并拆分「弹幕开关 + 样式设置」直达入口）
              Column({ space: this.isFullscreen ? 6 : 4 }) {
                Row({ space: this.isWideFullscreenBar() ? 10 : (this.isFullscreen ? 6 : (this.stageW < 360 ? 3 : (this.stageW < 420 ? 4 : 6))) }) {
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.chevron_left'))
                      .fontSize(this.ctrlTopBackIcon())
                      .fontColor(['#FFFFFF'])
                  }
                  .id('player_back_btn')
                  .accessibilityText('返回上一页')
                  .width(this.ctrlTopBackSize())
                  .height(this.ctrlTopBackSize())
                  .borderRadius(this.ctrlTopBackSize() / 2)
                  .backgroundColor('#55000000')
                  .flexShrink(0)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                  .onClick(() => {
                    this.handleBackAction();
                  })

                  if (this.shouldShowHomeButton()) {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.house'))
                        .fontSize(16)
                        .fontColor(['#FFFFFF'])
                    }
                    .id('player_back_home_btn')
                    .accessibilityText('返回首页')
                    .width(32)
                    .height(32)
                    .borderRadius(16)
                    .backgroundColor('#55000000')
                    .flexShrink(0)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                    .onClick(() => {
                      this.handleBackHomeAction();
                    })
                  }

                  if (this.showTopBarTitle()) {
                    Text(this.detail !== null ? this.detail.title : this.param.title)
                      .fontSize(this.ctrlTopTitleFont())
                      .fontWeight(this.isFullscreen ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor('#FFFFFF')
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .constraintSize({ minWidth: 0 })
                      .layoutWeight(1)
                    if (this.showOnlinePillInlineInTopBar()) {
                      this.onlineWatchingPill(false)
                    }
                  } else {
                    if (this.showOnlinePillInlineInTopBar()) {
                      this.onlineWatchingPill(true)
                    }
                    Blank()
                  }

                  if (this.showWideFullscreenPills() && this.param.isLive !== true && this.danmakus.length > 0) {
                    Text(Format.count(this.danmakus.length) + ' 弹幕')
                      .fontSize(13)
                      .fontColor('#E6FFFFFF')
                      .maxLines(1)
                      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor('#55000000')
                      .flexShrink(0)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.93 })
                      .onClick(() => {
                        this.openDanmakuListSheet();
                      })
                  }

                  if (this.param.isLive !== true && this.isPortraitVideo() && !this.isFullscreen) {
                    Text('竖屏刷')
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.accent)
                      .maxLines(1)
                      .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor('#73000000')
                      .flexShrink(0)
                      .onClick(() => {
                        this.openCurrentInStory();
                      })
                  }

                  // 二合一弹幕开关 + 直达样式设置胶囊（点击「弹」开关，点击设置图标直开自定义面板）
                  Row({ space: 0 }) {
                    Text(this.danmakuOn ? '弹' : '弹关')
                      .fontSize(this.ctrlTopPillFont())
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.danmakuOn ? Tokens.accent : '#CCFFFFFF')
                      .maxLines(1)
                      .padding({
                        left: this.ctrlTopPillPadH() + 1,
                        right: this.isWideFullscreenBar() ? 9 : 6,
                        top: this.ctrlTopPillPadV(),
                        bottom: this.ctrlTopPillPadV()
                      })
                      .onClick(() => {
                        this.danmakuOn = !this.danmakuOn;
                        Haptics.toggle(this.danmakuOn);
                        this.saveDanmakuPrefs();
                        if (this.danmakuOn && this.currentCid > 0) {
                          const curSeg: number = Math.floor(this.currentMs / 360000) + 1;
                          if (!this.loadedDmSegments.has(curSeg)) {
                            void this.loadDanmakuSegment(this.currentCid, curSeg);
                          }
                        }
                        Toast.info(this.danmakuOn ? '已开启弹幕' : '已关闭弹幕');
                        this.scheduleAutoHideControls();
                      })
                      .gesture(
                        LongPressGesture({ repeat: false, duration: 350 })
                          .onAction(() => {
                            Haptics.tap();
                            this.dmSettingsSheetOpen = true;
                          })
                      )
                    Row()
                      .width(0.5)
                      .height(this.isWideFullscreenBar() ? 16 : 12)
                      .backgroundColor('#38FFFFFF')
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.gearshape'))
                        .fontSize(this.ctrlTopGearIcon())
                        .fontColor(['#E6FFFFFF'])
                    }
                    .width(this.ctrlTopGearSize())
                    .height(this.ctrlTopGearSize())
                    .padding({ right: 2 })
                    .onClick(() => {
                      Haptics.tap();
                      this.dmSettingsSheetOpen = true;
                    })
                  }
                  .borderRadius(Tokens.rPill)
                  .backgroundColor('#66000000')
                  .alignItems(VerticalAlign.Center)
                  .flexShrink(0)

                  if (this.param.isLive === true) {
                    Text(this.liveQualityBadgeText())
                      .fontSize(this.ctrlTopPillFont())
                      .fontWeight(this.isFullscreen ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor('#FFFFFF')
                      .maxLines(1)
                      .padding({ left: this.ctrlTopPillPadH(), right: this.ctrlTopPillPadH(), top: this.ctrlTopPillPadV(), bottom: this.ctrlTopPillPadV() })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor('#66000000')
                      .flexShrink(0)
                      .onClick(() => {
                        Haptics.tap();
                        this.qualitySheetOpen = true;
                      })
                  } else {
                    if (this.isVrVideo || this.vrModeActive) {
                      Text('360°')
                        .fontSize(this.ctrlTopPillFont())
                        .fontWeight(this.vrModeActive ? FontWeight.Bold : (this.isFullscreen ? FontWeight.Medium : FontWeight.Normal))
                        .fontColor('#FFFFFF')
                        .maxLines(1)
                        .padding({ left: this.ctrlTopPillPadH(), right: this.ctrlTopPillPadH(), top: this.ctrlTopPillPadV(), bottom: this.ctrlTopPillPadV() })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.vrModeActive ? '#CCFB7299' : '#66000000')
                        .flexShrink(0)
                        .onClick(() => {
                          this.toggleVrMode();
                        })
                    }

                    Text(this.audioOnlyMode ? '音频' : qualityBadgeText(this.currentQuality))
                      .fontSize(this.ctrlTopPillFont())
                      .fontWeight(this.isHdrActive ? FontWeight.Bold : (this.isFullscreen ? FontWeight.Medium : FontWeight.Normal))
                      .fontColor(this.isHdrActive ? '#FFD666' : '#FFFFFF')
                      .maxLines(1)
                      .padding({
                        left: (!this.isFullscreen && this.stageW < 360) ? 5.5 : this.ctrlTopPillPadH(),
                        right: (!this.isFullscreen && this.stageW < 360) ? 5.5 : this.ctrlTopPillPadH(),
                        top: this.ctrlTopPillPadV(),
                        bottom: this.ctrlTopPillPadV()
                      })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor('#66000000')
                      .flexShrink(0)
                      .onClick(() => {
                        Haptics.tap();
                        this.qualitySheetOpen = true;
                      })

                    Text(this.playbackSpeed + 'x')
                      .fontSize(this.ctrlTopPillFont())
                      .fontWeight(this.isFullscreen ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor('#FFFFFF')
                      .maxLines(1)
                      .padding({
                        left: (!this.isFullscreen && this.stageW < 360) ? 5.5 : this.ctrlTopPillPadH(),
                        right: (!this.isFullscreen && this.stageW < 360) ? 5.5 : this.ctrlTopPillPadH(),
                        top: this.ctrlTopPillPadV(),
                        bottom: this.ctrlTopPillPadV()
                      })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor('#66000000')
                      .flexShrink(0)
                      .onClick(() => {
                        Haptics.tap();
                        this.speedSheetOpen = true;
                      })

                    if (this.showWideFullscreenPills() && !this.vrModeActive) {
                      Text(this.aspectLabel())
                        .fontSize(this.ctrlTopPillFont())
                        .fontWeight(FontWeight.Medium)
                        .fontColor('#FFFFFF')
                        .maxLines(1)
                        .padding({ left: this.ctrlTopPillPadH(), right: this.ctrlTopPillPadH(), top: this.ctrlTopPillPadV(), bottom: this.ctrlTopPillPadV() })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor('#66000000')
                        .flexShrink(0)
                        .onClick(() => {
                          this.cycleAspectRatio();
                        })
                    }
                  }

                  // 顶栏投屏按钮
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.TV_tv'))
                      .fontSize(this.isWideFullscreenBar() ? 20 : (this.isFullscreen ? 17 : (this.stageW < 360 ? 14 : 15)))
                      .fontColor([this.castState.protocol !== 'none' ? Tokens.accent : '#FFFFFF'])
                  }
                  .width((!this.isFullscreen && this.stageW < 360) ? 28 : this.ctrlTopActionSize())
                  .height((!this.isFullscreen && this.stageW < 360) ? 28 : this.ctrlTopActionSize())
                  .borderRadius(((!this.isFullscreen && this.stageW < 360) ? 28 : this.ctrlTopActionSize()) / 2)
                  .backgroundColor(this.castState.protocol !== 'none' ? '#801F0F16' : '#55000000')
                  .flexShrink(0)
                  .onClick(() => {
                    this.openCastSheet();
                  })

                  // 播放器「更多工具箱」
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
                      .fontSize(this.isWideFullscreenBar() ? 21 : (this.isFullscreen ? 18 : (this.stageW < 360 ? 15 : 16)))
                      .fontColor(['#FFFFFF'])
                  }
                  .width((!this.isFullscreen && this.stageW < 360) ? 28 : this.ctrlTopActionSize())
                  .height((!this.isFullscreen && this.stageW < 360) ? 28 : this.ctrlTopActionSize())
                  .borderRadius(((!this.isFullscreen && this.stageW < 360) ? 28 : this.ctrlTopActionSize()) / 2)
                  .backgroundColor('#55000000')
                  .flexShrink(0)
                  .onClick(() => {
                    Haptics.tap();
                    this.moreSheetOpen = true;
                  })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                if (this.shouldShowOnlineWatching() && !this.showOnlinePillInlineInTopBar() && this.pickedDanmaku === null) {
                  this.onlineWatchingPill(false)
                }

                // 360° 全景快捷操控条（切换投影 / 陀螺仪 / 视角回正，紧凑玻璃胶囊不遮挡画面中心）
                if (this.vrModeActive && !this.audioOnlyMode) {
                  Row({ space: this.isFullscreen ? 8 : 6 }) {
                    Text(vrProjectionLabel(this.vrProjectionMode))
                      .fontSize(this.isFullscreen ? 13.5 : 11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor('#FFFFFF')
                      .padding({ left: this.isFullscreen ? 12 : 9, right: this.isFullscreen ? 12 : 9, top: this.isFullscreen ? 6 : 4, bottom: this.isFullscreen ? 6 : 4 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor('#80000000')
                      .border({ width: 0.5, color: '#38FFFFFF' })
                      .onClick(() => {
                        this.setVrProjection((this.vrProjectionMode + 1) % 3);
                      })
                    Row({ space: 5 }) {
                      Circle()
                        .width(this.isFullscreen ? 7 : 6)
                        .height(this.isFullscreen ? 7 : 6)
                        .fill(this.vrGyroOn ? Tokens.accent : '#80FFFFFF')
                      Text('陀螺仪')
                        .fontSize(this.isFullscreen ? 13.5 : 11)
                        .fontColor('#FFFFFF')
                    }
                    .padding({ left: this.isFullscreen ? 11 : 8, right: this.isFullscreen ? 12 : 9, top: this.isFullscreen ? 6 : 4, bottom: this.isFullscreen ? 6 : 4 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.vrGyroOn ? '#73FB7299' : '#80000000')
                    .border({ width: 0.5, color: this.vrGyroOn ? '#99FB7299' : '#38FFFFFF' })
                    .alignItems(VerticalAlign.Center)
                    .onClick(() => {
                      this.toggleVrGyro();
                    })
                    Row({ space: 5 }) {
                      SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                        .fontSize(this.isFullscreen ? 13.5 : 11)
                        .fontColor(['#FFFFFF'])
                      Text('回正')
                        .fontSize(this.isFullscreen ? 13.5 : 11)
                        .fontColor('#FFFFFF')
                    }
                    .padding({ left: this.isFullscreen ? 11 : 8, right: this.isFullscreen ? 12 : 9, top: this.isFullscreen ? 6 : 4, bottom: this.isFullscreen ? 6 : 4 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor('#80000000')
                    .border({ width: 0.5, color: '#38FFFFFF' })
                    .alignItems(VerticalAlign.Center)
                    .onClick(() => {
                      this.recenterVrView();
                    })
                  }
                  .padding({ left: 2, top: 2 })
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding({
                left: this.isLandscapeFullscreen() ? 22 : 10,
                right: this.isLandscapeFullscreen() ? 22 : 10,
                top: this.topOverlaySafePad() + (this.isLandscapeFullscreen() ? 10 : 4),
                bottom: this.isFullscreen ? 14 : 10
              })
              .linearGradient({
                angle: 180,
                colors: [['#A6000000', 0.0], ['#00000000', 1.0]]
              })

              // 底部控制区（高能折线与 Slider 共用同一 layoutWeight(1) 轨道容器精确对齐；多分 P / 合集剧集自动升级为双行控条，提供上一 P / 下一 P 与直达选集入口）
              Column({ space: this.isFullscreen && this.canSwitchEpisodeList() ? 4 : 0 }) {
                if (this.hasChapters() && !this.audioOnlyMode) {
                  Row({ space: 6 }) {
                    Row({ space: 5 }) {
                      SymbolGlyph($r('sys.symbol.list_bullet'))
                        .fontSize(11.5)
                        .fontColor([Tokens.accent])
                      Text(this.activeChapterPillLabel())
                        .fontSize(11)
                        .fontWeight(FontWeight.Medium)
                        .fontColor('#FFFFFF')
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .constraintSize({ maxWidth: this.isFullscreen ? 320 : 210 })
                      SymbolGlyph($r('sys.symbol.chevron_right'))
                        .fontSize(11)
                        .fontColor(['#B3FFFFFF'])
                    }
                    .padding({ left: 9, right: 8, top: 4, bottom: 4 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor('#73000000')
                    .border({ width: 0.5, color: '#33FFFFFF' })
                    .alignItems(VerticalAlign.Center)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      this.openEpisodePicker('chapters');
                    })

                    if (this.viewPoints.length > 1 && this.stageW >= 440) {
                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r('sys.symbol.chevron_left'))
                          .fontSize(12)
                          .fontColor([this.activeChapterIdx > 0 ? '#FFFFFF' : '#55FFFFFF'])
                      }
                      .width(24)
                      .height(24)
                      .borderRadius(12)
                      .backgroundColor('#59000000')
                      .border({ width: 0.5, color: '#29FFFFFF' })
                      .onClick(() => {
                        this.jumpRelativeChapter(-1);
                      })
                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r('sys.symbol.chevron_right'))
                          .fontSize(12)
                          .fontColor([(this.activeChapterIdx < this.viewPoints.length - 1) ? '#FFFFFF' : '#55FFFFFF'])
                      }
                      .width(24)
                      .height(24)
                      .borderRadius(12)
                      .backgroundColor('#59000000')
                      .border({ width: 0.5, color: '#29FFFFFF' })
                      .onClick(() => {
                        this.jumpRelativeChapter(1);
                      })
                    }
                  }
                  .width('100%')
                  .padding({ bottom: 4 })
                  .alignItems(VerticalAlign.Center)
                }

                if (this.canSwitchEpisodeList()) {
                  // Row 1：全宽进度条与时间轴（含高能波形与章节分段节点标记）
                  Row({ space: this.isFullscreen ? 10 : 8 }) {
                    Text(Format.durationMs(this.isDraggingSlider ? this.dragPreviewMs : this.currentMs))
                      .fontSize(this.ctrlBotTimeFont())
                      .fontWeight(this.isFullscreen ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor('#FFFFFF')
                      .maxLines(1)
                      .flexShrink(0)

                    Stack({ alignContent: Alignment.Center }) {
                      if (this.shouldShowHighEnergyBar()) {
                        Row() {
                          HighEnergyWaveView({
                            samples: this.highEnergyBars,
                            progressRatio: this.currentProgressRatio(),
                            accentColor: Tokens.accent
                          })
                        }
                        .width('100%')
                        .height(this.isFullscreen ? 21 : 19)
                        .padding({ left: 6, right: 6 })
                        .position({ x: 0, y: 0 })
                        .hitTestBehavior(HitTestMode.None)
                      }

                      Slider({
                        value: this.isDraggingSlider ? this.dragPreviewMs : this.currentMs,
                        min: 0,
                        max: Math.max(1000, this.durationMs),
                        style: SliderStyle.OutSet
                      })
                        .width('100%')
                        .trackColor('#59FFFFFF')
                        .selectedColor(Tokens.accent)
                        .blockColor('#FFFFFF')
                        .trackThickness(this.isFullscreen ? 4 : 3)
                        .blockSize(this.isFullscreen ? { width: 16, height: 16 } : { width: 12, height: 12 })
                        .onChange((val: number, mode: SliderChangeMode) => {
                          if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                            if (mode === SliderChangeMode.Begin) {
                              this.seekCancelArmed = false;
                            }
                            this.isDraggingSlider = true;
                            this.dragPreviewMs = val;
                            this.syncActiveChapterIndex(val);
                            this.syncDragPreviewFrame(val);
                          } else if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                            this.isDraggingSlider = false;
                            this.seekAndSync(val, true);
                            this.scheduleAutoHideControls();
                          }
                        })

                      if (this.chapterRatios.length > 0) {
                        Row() {
                          ChapterTrackMarkersView({
                            markerRatios: this.chapterRatios,
                            progressRatio: this.currentProgressRatio(),
                            activeChapterRatio: this.activeChapterStartRatio(),
                            accentColor: Tokens.accent
                          })
                        }
                        .width('100%')
                        .height(12)
                        .padding({ left: 6, right: 6 })
                        .hitTestBehavior(HitTestMode.None)
                      }
                    }
                    .layoutWeight(1)
                    .height(this.isFullscreen ? (this.shouldShowHighEnergyBar() ? 46 : 34) : (this.shouldShowHighEnergyBar() ? 40 : 28))
                    .clip(false)

                    Text(Format.durationMs(this.durationMs))
                      .fontSize(this.ctrlBotTimeFont())
                      .fontWeight(this.isFullscreen ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor('#CCFFFFFF')
                      .maxLines(1)
                      .flexShrink(0)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  // Row 2：播放/暂停 + 上一P + 下一P + 全屏发弹幕 + 选集胶囊 + 全屏切换
                  Row({ space: this.isWideFullscreenBar() ? 10 : 6 }) {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph(this.isPlaying ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
                        .fontSize(this.ctrlBotPlayIcon())
                        .fontColor(['#FFFFFF'])
                    }
                    .width(this.ctrlBotPlaySize())
                    .height(this.ctrlBotPlaySize())
                    .flexShrink(0)
                    .onClick(() => {
                      Haptics.tap();
                      this.handleUserPlayPause(false);
                      this.scheduleAutoHideControls();
                    })

                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.backward_end_fill'))
                        .fontSize(this.ctrlBotEpIcon())
                        .fontColor([this.hasPrevPartOrEp() ? '#FFFFFF' : '#55FFFFFF'])
                    }
                    .width(this.ctrlBotEpBtnSize())
                    .height(this.ctrlBotEpBtnSize())
                    .borderRadius(this.ctrlBotEpBtnSize() / 2)
                    .backgroundColor('#38000000')
                    .flexShrink(0)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
                    .onClick(() => {
                      this.switchPrevPartOrEp();
                    })

                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph($r('sys.symbol.forward_end_fill'))
                        .fontSize(this.ctrlBotEpIcon())
                        .fontColor([this.hasNextPartOrEp() ? '#FFFFFF' : '#55FFFFFF'])
                    }
                    .width(this.ctrlBotEpBtnSize())
                    .height(this.ctrlBotEpBtnSize())
                    .borderRadius(this.ctrlBotEpBtnSize() / 2)
                    .backgroundColor('#38000000')
                    .flexShrink(0)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
                    .onClick(() => {
                      this.switchNextPartOrEp();
                    })

                    if (this.isFullscreen) {
                      Row({ space: 6 }) {
                        SymbolGlyph($r('sys.symbol.message'))
                          .fontSize(this.ctrlBotPillIcon())
                          .fontColor(['#E6FFFFFF'])
                        if (this.stageW >= 520) {
                          Text('发弹幕')
                            .fontSize(this.ctrlBotPillFont())
                            .fontWeight(FontWeight.Medium)
                            .fontColor('#E6FFFFFF')
                            .maxLines(1)
                        }
                      }
                      .padding({ left: this.ctrlBotPillPadH(), right: this.ctrlBotPillPadH(), top: this.ctrlBotPillPadV(), bottom: this.ctrlBotPillPadV() })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor('#55000000')
                      .flexShrink(0)
                      .onClick(() => {
                        Haptics.tap();
                        this.dmSheetOpen = true;
                      })
                    }

                    Blank()

                    Row({ space: this.isFullscreen ? 6 : 4 }) {
                      SymbolGlyph($r('sys.symbol.rectangle_stack'))
                        .fontSize(this.ctrlBotPillIcon())
                        .fontColor(['#FFFFFF'])
                      Text(this.episodePickerBadgeText())
                        .fontSize(this.ctrlBotPillFont())
                        .fontWeight(FontWeight.Medium)
                        .fontColor('#FFFFFF')
                        .maxLines(1)
                    }
                    .padding({ left: this.ctrlBotPillPadH(), right: this.ctrlBotPillPadH(), top: this.ctrlBotPillPadV(), bottom: this.ctrlBotPillPadV() })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor('#66000000')
                    .border({ width: 0.5, color: '#33FFFFFF' })
                    .flexShrink(0)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.93 })
                    .onClick(() => {
                      this.openEpisodePicker(this.hasMultiParts() ? 'parts' : 'season');
                    })

                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph(this.isFullscreen
                        ? $r('sys.symbol.arrow_down_right_and_arrow_up_left')
                        : $r('sys.symbol.arrow_up_left_and_arrow_down_right'))
                        .fontSize(this.ctrlBotFsIcon())
                        .fontColor(['#FFFFFF'])
                    }
                    .width(this.ctrlBotFsSize())
                    .height(this.isFullscreen ? 42 : 34)
                    .borderRadius(this.isFullscreen ? 21 : 17)
                    .flexShrink(0)
                    .onClick(() => {
                      this.toggleFullscreen();
                    })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                } else {
                  Row({ space: this.isWideFullscreenBar() ? 10 : 8 }) {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph(this.isPlaying ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
                        .fontSize(this.ctrlBotPlayIcon())
                        .fontColor(['#FFFFFF'])
                    }
                    .width(this.ctrlBotPlaySize())
                    .height(this.ctrlBotPlaySize())
                    .flexShrink(0)
                    .onClick(() => {
                      Haptics.tap();
                      this.handleUserPlayPause(false);
                      this.scheduleAutoHideControls();
                    })

                    if (this.param.isLive === true) {
                      Text('直播中')
                        .fontSize(this.isFullscreen ? 14 : 11.5)
                        .fontWeight(this.isFullscreen ? FontWeight.Medium : FontWeight.Normal)
                        .fontColor('#FFFFFF')
                        .maxLines(1)
                        .padding({ left: this.isFullscreen ? 12 : 8, right: this.isFullscreen ? 12 : 8, top: this.isFullscreen ? 6 : 3, bottom: this.isFullscreen ? 6 : 3 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.accent)
                        .flexShrink(0)
                      Text('刷新')
                        .fontSize(this.isFullscreen ? 14 : 11)
                        .fontWeight(this.isFullscreen ? FontWeight.Medium : FontWeight.Normal)
                        .fontColor('#E6FFFFFF')
                        .maxLines(1)
                        .padding({ left: this.isFullscreen ? 12 : 8, right: this.isFullscreen ? 12 : 8, top: this.isFullscreen ? 6 : 3, bottom: this.isFullscreen ? 6 : 3 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor('#55000000')
                        .flexShrink(0)
                        .onClick(() => {
                          const rid: number = this.liveRealRoomId > 0 ? this.liveRealRoomId : (this.param.roomId ?? 0);
                          if (rid > 0) {
                            Haptics.tap();
                            Toast.info('正在刷新直播流...');
                            void this.startLivePlayback(rid, true, true);
                          }
                        })
                      if (this.isFullscreen) {
                        Row({ space: 6 }) {
                          SymbolGlyph($r('sys.symbol.message'))
                            .fontSize(this.ctrlBotPillIcon())
                            .fontColor(['#E6FFFFFF'])
                          Text('发弹幕')
                            .fontSize(this.ctrlBotPillFont())
                            .fontWeight(FontWeight.Medium)
                            .fontColor('#E6FFFFFF')
                            .maxLines(1)
                        }
                        .padding({ left: this.ctrlBotPillPadH(), right: this.ctrlBotPillPadH(), top: this.ctrlBotPillPadV(), bottom: this.ctrlBotPillPadV() })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor('#55000000')
                        .flexShrink(0)
                        .onClick(() => {
                          Haptics.tap();
                          this.dmSheetOpen = true;
                        })
                      }
                      Blank()
                    } else {
                      if (this.isFullscreen) {
                        Row({ space: 6 }) {
                          SymbolGlyph($r('sys.symbol.message'))
                            .fontSize(this.ctrlBotPillIcon())
                            .fontColor(['#E6FFFFFF'])
                          if (this.stageW >= 520) {
                            Text('发弹幕')
                              .fontSize(this.ctrlBotPillFont())
                              .fontWeight(FontWeight.Medium)
                              .fontColor('#E6FFFFFF')
                              .maxLines(1)
                          }
                        }
                        .padding({ left: this.ctrlBotPillPadH(), right: this.ctrlBotPillPadH(), top: this.ctrlBotPillPadV(), bottom: this.ctrlBotPillPadV() })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor('#55000000')
                        .flexShrink(0)
                        .onClick(() => {
                          Haptics.tap();
                          this.dmSheetOpen = true;
                        })
                      }
                      Text(Format.durationMs(this.isDraggingSlider ? this.dragPreviewMs : this.currentMs))
                        .fontSize(this.ctrlBotTimeFont())
                        .fontWeight(this.isFullscreen ? FontWeight.Medium : FontWeight.Normal)
                        .fontColor('#FFFFFF')
                        .maxLines(1)
                        .flexShrink(0)

                      Stack({ alignContent: Alignment.Center }) {
                        // B 站同款平滑高能进度条曲线：底边紧贴 Slider 滑轨顶沿，左右 6vp 缩进与滑轨严格同宽
                        if (this.shouldShowHighEnergyBar()) {
                          Row() {
                            HighEnergyWaveView({
                              samples: this.highEnergyBars,
                              progressRatio: this.currentProgressRatio(),
                              accentColor: Tokens.accent
                            })
                          }
                          .width('100%')
                          .height(this.isFullscreen ? 21 : 19)
                          .padding({ left: 6, right: 6 })
                          .position({ x: 0, y: 0 })
                          .hitTestBehavior(HitTestMode.None)
                        }

                        Slider({
                          value: this.isDraggingSlider ? this.dragPreviewMs : this.currentMs,
                          min: 0,
                          max: Math.max(1000, this.durationMs),
                          style: SliderStyle.OutSet
                        })
                          .width('100%')
                          .trackColor('#59FFFFFF')
                          .selectedColor(Tokens.accent)
                          .blockColor('#FFFFFF')
                          .trackThickness(this.isFullscreen ? 4 : 3)
                          .blockSize(this.isFullscreen ? { width: 16, height: 16 } : { width: 12, height: 12 })
                          .onChange((val: number, mode: SliderChangeMode) => {
                            if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                              if (mode === SliderChangeMode.Begin) {
                                this.seekCancelArmed = false;
                              }
                              this.isDraggingSlider = true;
                              this.dragPreviewMs = val;
                              this.syncActiveChapterIndex(val);
                              this.syncDragPreviewFrame(val);
                            } else if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                              this.isDraggingSlider = false;
                              this.seekAndSync(val, true);
                              this.scheduleAutoHideControls();
                            }
                          })

                        if (this.chapterRatios.length > 0) {
                          Row() {
                            ChapterTrackMarkersView({
                              markerRatios: this.chapterRatios,
                              progressRatio: this.currentProgressRatio(),
                              activeChapterRatio: this.activeChapterStartRatio(),
                              accentColor: Tokens.accent
                            })
                          }
                          .width('100%')
                          .height(12)
                          .padding({ left: 6, right: 6 })
                          .hitTestBehavior(HitTestMode.None)
                        }
                      }
                      .layoutWeight(1)
                      .height(this.isFullscreen ? 46 : 40)
                      .clip(false)

                      Text(Format.durationMs(this.durationMs))
                        .fontSize(this.ctrlBotTimeFont())
                        .fontWeight(this.isFullscreen ? FontWeight.Medium : FontWeight.Normal)
                        .fontColor('#CCFFFFFF')
                        .maxLines(1)
                        .flexShrink(0)
                    }

                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph(this.isFullscreen
                        ? $r('sys.symbol.arrow_down_right_and_arrow_up_left')
                        : $r('sys.symbol.arrow_up_left_and_arrow_down_right'))
                        .fontSize(this.ctrlBotFsIcon())
                        .fontColor(['#FFFFFF'])
                    }
                    .width(this.ctrlBotFsSize())
                    .height(this.ctrlBotFsSize())
                    .borderRadius(this.ctrlBotFsSize() / 2)
                    .flexShrink(0)
                    .onClick(() => {
                      this.toggleFullscreen();
                    })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                }
              }
              .width('100%')
              .padding({
                left: this.isLandscapeFullscreen() ? 22 : 10,
                right: this.isLandscapeFullscreen() ? 22 : 10,
                top: this.canSwitchEpisodeList() ? 10 : 14,
                bottom: (this.isPortraitFullscreen() || this.isWideSplitLayout()) ? (this.bottomInset + 10) : (this.isLandscapeFullscreen() ? 14 : 8)
              })
              .linearGradient({
                angle: 180,
                colors: [['#00000000', 0.0], ['#B8000000', 1.0]]
              })
              .hitTestBehavior(HitTestMode.Transparent)
            }
            .width('100%')
            .height('100%')
            .justifyContent(FlexAlign.SpaceBetween)
            .opacity(this.heroOverlayOpacity)
            .hitTestBehavior(HitTestMode.Transparent)
          }

          // 双指缩放一键复位胶囊（支持缩小与放大双向复位；PiliPlus 模式常驻，自由模式随控制栏显隐）
          if (this.isVideoZoomed() && !this.screenLocked && !this.audioOnlyMode && !this.isPinching &&
            !this.longPressBoosting && (PrefsStore.settings().pinchZoomMode === 'piliplus' || this.controlsVisible)) {
            Row() {
              Row({ space: 5 }) {
                SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                  .fontSize(12)
                  .fontColor(['#FFFFFF'])
                Text(this.formatVideoScale(this.videoScale) + ' · 还原')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
              }
              .padding({ left: 11, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor('#B8000000')
              .border({ width: 0.5, color: '#38FFFFFF' })
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.soft();
                this.resetVideoZoom(true);
                if (this.controlsVisible) {
                  this.scheduleAutoHideControls();
                }
              })
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .position({ x: 0, y: this.topOverlaySafePad() + ((this.controlsVisible || this.speedLockedBySlide) ? (this.isFullscreen ? 62 : 46) : 8) })
            .hitTestBehavior(HitTestMode.Transparent)
          }

          // 直播全屏醒目留言（SuperChat）悬浮横幅
          if (this.isFullscreen && this.param.isLive === true && this.danmakuLiveShowScBanner &&
            this.liveSuperChats.length > 0 && this.liveSuperChats[0].id !== this.liveScBannerDismissedId) {
            Row({ space: 8 }) {
              if (this.liveSuperChats[0].face !== '') {
                Image(this.liveSuperChats[0].face)
                  .width(22)
                  .height(22)
                  .borderRadius(11)
                  .objectFit(ImageFit.Cover)
              }
              Column({ space: 1 }) {
                Row({ space: 6 }) {
                  Text(this.liveSuperChats[0].uname)
                    .fontSize(11)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#FFFFFF')
                    .maxLines(1)
                  Text('SC ¥' + this.liveSuperChats[0].price)
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#FEF08A')
                }
                Text(this.liveSuperChats[0].message)
                  .fontSize(11.5)
                  .fontColor('#FFFFFF')
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .constraintSize({ maxWidth: 230 })
              .alignItems(HorizontalAlign.Start)

              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(11)
                  .fontColor(['#CCFFFFFF'])
              }
              .width(22)
              .height(22)
              .borderRadius(11)
              .backgroundColor('#33000000')
              .onClick(() => {
                Haptics.soft();
                this.liveScBannerDismissedId = this.liveSuperChats[0].id;
              })
            }
            .padding({ left: 10, right: 8, top: 6, bottom: 6 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.liveSuperChats[0].bgColor !== '' ? this.liveSuperChats[0].bgColor : '#D92A60B2')
            .border({ width: 0.5, color: '#4DFFFFFF' })
            .alignItems(VerticalAlign.Center)
            .position({ x: this.isLandscapeFullscreen() ? 20 : 12, y: '100%' })
            .translate({ y: this.controlsVisible ? -108 : -62 })
          }
        }
        .width(this.isWideSplitLayout() ? this.splitStageWidth() : '100%')
        .height((this.isFullscreen || this.isWideSplitLayout()) ? '100%' : this.portraitStageHeight())
        .backgroundColor('#000000')
        .clip(true)
        .onAreaChange((_o: Area, n: Area) => {
          this.stageW = Math.max(100, Number(n.width));
          this.stageH = Math.max(100, Number(n.height));
          this.clampVideoPan();
        })

        // 2. 下半区（全屏切换时以 Visibility.None 保活整棵子树，彻底消除旋转首帧销毁/重建 100+ 节点引起的掉帧，并保留评论滚动进度）
        if ((!this.isFullscreen || this.infoPanelMounted) && this.param.isLive === true) {
          Column() {
            if (this.isWideSplitLayout()) {
              Row()
                .width('100%')
                .height(this.topInset)
                .linearGradient(this.themeDark
                  ? { direction: GradientDirection.Bottom, colors: [[Tokens.bg, 0.0], [Tokens.bg, 1.0]] }
                  : { direction: GradientDirection.Bottom, colors: [['#38000000', 0.0], ['#00000000', 1.0]] })
            }
            // 直播间顶部状态与快捷栏（人气 / 连接态 / 弹幕设置 / 粉丝牌 / 应用内小窗）
            Row({ space: this.isCompactSplitPanel() ? 4 : 6 }) {
              Row({ space: 5 }) {
                Row()
                  .width(7)
                  .height(7)
                  .borderRadius(3.5)
                  .backgroundColor(this.liveWsConnected ? '#10B981' : Tokens.dim2)
                Text(this.liveWsConnected && this.livePopularity > 0
                  ? (Format.count(this.livePopularity) + ' 人气')
                  : this.liveWsStatus)
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .padding({ left: this.isCompactSplitPanel() ? 8 : 10, right: this.isCompactSplitPanel() ? 8 : 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.surface2)
              .constraintSize({ maxWidth: this.isCompactSplitPanel() ? 112 : 160 })
              .onClick(() => {
                if (!this.liveWsConnected) {
                  const rid: number = this.liveRealRoomId > 0 ? this.liveRealRoomId : (this.param.roomId ?? 0);
                  if (rid > 0) {
                    Haptics.tap();
                    this.connectLiveWs(rid);
                  }
                }
              })

              Blank()

              Row({ space: 4 }) {
                SymbolGlyph($r('sys.symbol.gearshape'))
                  .fontSize(12)
                  .fontColor([Tokens.accent])
                Text(this.isCompactSplitPanel() ? '弹幕' : '弹幕设置')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
              }
              .padding({ left: this.isCompactSplitPanel() ? 7 : 9, right: this.isCompactSplitPanel() ? 7 : 9, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accentSoft)
              .flexShrink(0)
              .onClick(() => {
                Haptics.tap();
                this.dmSettingsSheetOpen = true;
              })

              Text('粉丝牌')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
                .padding({ left: this.isCompactSplitPanel() ? 7 : 9, right: this.isCompactSplitPanel() ? 7 : 9, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.surface2)
                .flexShrink(0)
                .onClick(() => { this.openFansMedalSheet(); })

              if (PrefsStore.settings().inAppPipEnabled) {
                Text('小窗')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
                  .padding({ left: this.isCompactSplitPanel() ? 7 : 9, right: this.isCompactSplitPanel() ? 7 : 9, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .flexShrink(0)
                  .onClick(() => { void this.openInAppMiniWindow(); })
              }
            }
            .width('100%')
            .padding({
              left: this.isCompactSplitPanel() ? 10 : Tokens.pagePad,
              right: this.isCompactSplitPanel() ? 10 : Tokens.pagePad,
              top: this.isCompactPanelHeight() ? 6 : 10,
              bottom: this.isCompactPanelHeight() ? 6 : 8
            })
            .border({ width: { bottom: 0.5 }, color: Tokens.lineSoft })

            // 醒目留言 (SuperChat) 横滑条
            if (this.liveSuperChats.length > 0) {
              Scroll() {
                Row({ space: 8 }) {
                  ForEach(this.liveSuperChats, (sc: LiveSuperChatMsg) => {
                    Column({ space: 4 }) {
                      Row({ space: 6 }) {
                        if (sc.face !== '') {
                          Image(sc.face)
                            .width(20)
                            .height(20)
                            .borderRadius(10)
                            .objectFit(ImageFit.Cover)
                        }
                        Text(sc.uname)
                          .fontSize(11)
                          .fontWeight(FontWeight.Bold)
                          .fontColor('#FFFFFF')
                          .maxLines(1)
                        Text('¥' + sc.price)
                          .fontSize(10.5)
                          .fontWeight(FontWeight.Bold)
                          .fontColor('#FEF08A')
                      }
                      Text(sc.message)
                        .fontSize(11.5)
                        .fontColor('#FFFFFF')
                        .maxLines(2)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .width(210)
                    .padding({ left: 10, right: 10, top: 7, bottom: 7 })
                    .borderRadius(Tokens.rMd)
                    .backgroundColor(sc.bgColor !== '' ? sc.bgColor : '#2A60B2')
                    .alignItems(HorizontalAlign.Start)
                  }, (sc: LiveSuperChatMsg) => sc.id)
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .width('100%')
              .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 8, bottom: 4 })
            }

            // 点选聊天流弹幕快捷操作栏（复制 / 屏蔽词 / 屏蔽TA）
            if (this.pickedLiveMsg !== null) {
              Row({ space: 6 }) {
                Text(this.pickedLiveMsg.uname + ': ' + this.pickedLiveMsg.content)
                  .fontSize(11.5)
                  .fontColor(Tokens.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
                Text('复制')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .onClick(() => {
                    if (this.pickedLiveMsg !== null && Format.copyText(this.pickedLiveMsg.content)) {
                      Haptics.success();
                      Toast.ok('已复制弹幕');
                    }
                    this.pickedLiveMsg = null;
                  })
                Text('屏蔽词')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FFFFFF')
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor('#E53945')
                  .onClick(() => {
                    if (this.pickedLiveMsg !== null) {
                      const kw: string = this.pickedLiveMsg.content.trim();
                      if (kw !== '' && this.dmBlockedWords.indexOf(kw) < 0) {
                        const next: string[] = this.dmBlockedWords.slice();
                        next.push(kw);
                        this.dmBlockedWords = next;
                        this.saveDanmakuPrefs();
                        this.liveDanmakus = this.liveDanmakus.filter((m: LiveDanmakuMsg) => !this.isLiveMsgBlocked(m));
                        Haptics.soft();
                        Toast.ok('已屏蔽该弹幕词');
                      }
                    }
                    this.pickedLiveMsg = null;
                  })
                if (this.pickedLiveMsg.uid > 0) {
                  Text('屏蔽TA')
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFF')
                    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor('#B91C1C')
                    .onClick(() => {
                      if (this.pickedLiveMsg !== null && this.pickedLiveMsg.uid > 0) {
                        const h: string = 'live_' + this.pickedLiveMsg.uid;
                        if (this.dmBlockedHashes.indexOf(h) < 0) {
                          const next: string[] = this.dmBlockedHashes.slice();
                          next.push(h);
                          this.dmBlockedHashes = next;
                          this.saveDanmakuPrefs();
                          this.liveDanmakus = this.liveDanmakus.filter((m: LiveDanmakuMsg) => !this.isLiveMsgBlocked(m));
                          Haptics.soft();
                          Toast.ok('已屏蔽该用户弹幕');
                        }
                      }
                      this.pickedLiveMsg = null;
                    })
                }
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.xmark'))
                    .fontSize(12)
                    .fontColor([Tokens.dim2])
                }
                .width(24)
                .height(24)
                .onClick(() => { this.pickedLiveMsg = null; })
              }
              .width('100%')
              .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 6, bottom: 6 })
              .backgroundColor(Tokens.surface)
              .border({ width: { bottom: 0.5 }, color: Tokens.lineSoft })
              .alignItems(VerticalAlign.Center)
            }

            // 实时弹幕互动流（支持自定义字号、粉丝牌显隐、点击操作、上翻暂停自动滚底 + 未读回底胶囊）
            if (this.liveDanmakus.length === 0) {
              Column({ space: 8 }) {
                Text(this.liveWsConnected ? '实时弹幕已就绪，等待观众互动...' : this.liveWsStatus)
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.dim2)
                if (!this.liveWsConnected) {
                  Text('重新连接弹幕')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accent)
                    .padding({ left: 12, right: 12, top: 5, bottom: 5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accentSoft)
                    .onClick(() => {
                      const rid: number = this.liveRealRoomId > 0 ? this.liveRealRoomId : (this.param.roomId ?? 0);
                      if (rid > 0) {
                        Haptics.tap();
                        this.connectLiveWs(rid);
                      }
                    })
                } else {
                  Text('点击下方输入框即可发送实时弹幕与表情')
                    .fontSize(11.5)
                    .fontColor(Tokens.dim2)
                }
              }
              .layoutWeight(1)
              .width('100%')
              .justifyContent(FlexAlign.Center)
            } else {
              Stack({ alignContent: Alignment.Bottom }) {
                List({ space: 6, scroller: this.liveChatScroller }) {
                  ForEach(this.liveDanmakus, (dm: LiveDanmakuMsg) => {
                    ListItem() {
                      Row({ space: 6 }) {
                        if (this.danmakuLiveShowMedal && dm.medalName !== '' && dm.medalLevel > 0) {
                          Text(dm.medalName + ' ' + dm.medalLevel)
                            .fontSize(9.5)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(Tokens.accent)
                            .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                            .borderRadius(4)
                            .backgroundColor(Tokens.accentSoft)
                            .flexShrink(0)
                        }
                        Text(dm.uname + '：')
                          .fontSize(Math.max(10.5, this.danmakuLiveChatFontSize - 1))
                          .fontWeight(dm.isSelf === true ? FontWeight.Bold : FontWeight.Medium)
                          .fontColor(dm.isSelf === true ? Tokens.accent : Tokens.dim)
                          .flexShrink(0)
                        Column() {
                          if (dm.content.indexOf('[') >= 0) {
                            RichEmoteText({
                              content: dm.content,
                              fontSizeVal: this.danmakuLiveChatFontSize,
                              fontColorVal: Tokens.fg,
                              lineHeightVal: Math.round(this.danmakuLiveChatFontSize * 1.42)
                            })
                          } else {
                            Text(dm.content)
                              .fontSize(this.danmakuLiveChatFontSize)
                              .fontColor(Tokens.fg)
                              .lineHeight(Math.round(this.danmakuLiveChatFontSize * 1.42))
                              .width('100%')
                          }
                        }
                        .layoutWeight(1)
                      }
                      .width('100%')
                      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                      .borderRadius(Tokens.rSm)
                      .backgroundColor(this.pickedLiveMsg !== null && this.pickedLiveMsg.id === dm.id
                        ? Tokens.accentSoft : Mat.cardBg(this.hdsOn))
                      .alignItems(VerticalAlign.Top)
                      .onClick(() => {
                        Haptics.tick();
                        this.pickedLiveMsg = (this.pickedLiveMsg !== null && this.pickedLiveMsg.id === dm.id) ? null : dm;
                      })
                    }
                  }, (dm: LiveDanmakuMsg) => dm.id)
                }
                .width('100%')
                .height('100%')
                .cachedCount(6)
                .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 6, bottom: 8 })
                .scrollBar(BarState.Off)
                .onAreaChange((oldArea: Area, newArea: Area) => {
                  const oldH: number = Number(oldArea.height);
                  const newH: number = Number(newArea.height);
                  if (this.liveChatAutoScroll && !this.isFullscreen && this.liveDanmakus.length > 0 &&
                    Math.abs(newH - oldH) > 2) {
                    this.scheduleLiveChatScrollToBottom(false, false);
                  }
                })
                .onScrollIndex((_start: number, end: number) => {
                  this.liveChatLastEndIdx = end;
                })
                .onWillScroll((scrollOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource) => {
                  const isUserSource: boolean =
                    scrollSource === ScrollSource.DRAG ||
                    scrollSource === ScrollSource.FLING ||
                    scrollSource === ScrollSource.OTHER_USER_INPUT ||
                    scrollSource === ScrollSource.SCROLL_BAR ||
                    scrollSource === ScrollSource.SCROLL_BAR_FLING;
                  if (!isUserSource) {
                    return;
                  }
                  if (scrollOffset < -1) {
                    // 用户主动上翻历史弹幕：立即中止待执行的滚底任务，避免抢手
                    this.liveChatScrollingUp = true;
                    this.clearLiveChatScrollTimers();
                  } else if (scrollOffset > 1) {
                    this.liveChatScrollingUp = false;
                  }
                })
                .onDidScroll((scrollOffset: number, scrollState: ScrollState) => {
                  if (scrollState !== ScrollState.Scroll && scrollState !== ScrollState.Fling) {
                    return;
                  }
                  if (scrollOffset < -1) {
                    this.liveChatScrollingUp = true;
                    this.clearLiveChatScrollTimers();
                    if (this.liveChatAutoScroll && !this.isLiveChatScrollerAtEndSafe()) {
                      this.liveChatAutoScroll = false;
                    }
                  } else if (scrollOffset > 1) {
                    this.liveChatScrollingUp = false;
                    if (!this.liveChatAutoScroll && this.isLiveChatScrollerAtEndSafe()) {
                      this.resumeLiveChatAutoScroll();
                    }
                  }
                })
                .onReachEnd(() => {
                  if (!this.liveChatAutoScroll && !this.liveChatScrollingUp) {
                    this.resumeLiveChatAutoScroll();
                  }
                })
                .onScrollStop(() => {
                  this.liveChatScrollingUp = false;
                  if (!this.liveChatAutoScroll && this.isLiveChatAtBottom()) {
                    this.resumeLiveChatAutoScroll();
                  }
                })

                if (!this.liveChatAutoScroll && this.liveDanmakus.length > 0) {
                  Row({ space: 4 }) {
                    SymbolGlyph($r('sys.symbol.chevron_down'))
                      .fontSize(12)
                      .fontColor([Tokens.accentInk])
                    Text(this.liveChatUnread > 0 ? (this.liveChatUnread + ' 条新弹幕') : '回到底部')
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.accentInk)
                  }
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .margin({ bottom: 10 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accent)
                  .shadow({ radius: 10, color: '#33000000', offsetX: 0, offsetY: 3 })
                  .onClick(() => {
                    Haptics.tick();
                    this.scrollLiveChatToBottom();
                  })
                }
              }
              .layoutWeight(1)
              .width('100%')
            }

            // 直播弹幕输入栏 + 颜色/模式选择条 + B 站表情选择器
            Column({ space: 8 }) {
              if (this.liveColorBarOpen) {
                Row({ space: 6 }) {
                  Text('滚动')
                    .fontSize(11)
                    .fontWeight(this.dmSendMode === 1 ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(this.dmSendMode === 1 ? Tokens.accentInk : Tokens.fg)
                    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.dmSendMode === 1 ? Tokens.accent : Tokens.surface2)
                    .onClick(() => { Haptics.tick(); this.dmSendMode = 1; })
                  Text('顶部')
                    .fontSize(11)
                    .fontWeight(this.dmSendMode === 5 ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(this.dmSendMode === 5 ? Tokens.accentInk : Tokens.fg)
                    .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.dmSendMode === 5 ? Tokens.accent : Tokens.surface2)
                    .onClick(() => { Haptics.tick(); this.dmSendMode = 5; })
                  Row({ space: 5 }) {
                    ForEach(DANMAKU_SEND_COLORS, (clr: DanmakuSendColor) => {
                      Row()
                        .width(18)
                        .height(18)
                        .borderRadius(9)
                        .backgroundColor(clr.hex)
                        .border({
                          width: this.dmSendColorDec === clr.dec ? 2 : 0.8,
                          color: this.dmSendColorDec === clr.dec ? Tokens.accent : Tokens.line
                        })
                        .onClick(() => {
                          Haptics.tick();
                          this.dmSendColorDec = clr.dec;
                        })
                    }, (clr: DanmakuSendColor) => 'lclr_' + clr.dec + '_' + (this.dmSendColorDec === clr.dec ? '1' : '0'))
                  }
                  .layoutWeight(1)
                  .justifyContent(FlexAlign.End)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
              }
              if (this.liveEmoteOpen) {
                EmotePickerBar({
                  onPick: (tok: string) => {
                    this.liveChatDraft = this.liveChatDraft + tok;
                  }
                })
              }
              Row({ space: 7 }) {
                Stack({ alignContent: Alignment.Center }) {
                  Row()
                    .width(16)
                    .height(16)
                    .borderRadius(8)
                    .backgroundColor(danmakuColorHexOf(this.dmSendColorDec))
                    .border({ width: 1.5, color: this.liveColorBarOpen ? Tokens.accent : Tokens.dim2 })
                }
                .width(32)
                .height(32)
                .borderRadius(16)
                .backgroundColor(Tokens.surface2)
                .onClick(() => {
                  Haptics.tick();
                  this.liveColorBarOpen = !this.liveColorBarOpen;
                  if (this.liveColorBarOpen) {
                    this.liveEmoteOpen = false;
                  }
                })

                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.face_smiling'))
                    .fontSize(17)
                    .fontColor([this.liveEmoteOpen ? Tokens.accent : Tokens.dim])
                }
                .width(32)
                .height(32)
                .borderRadius(16)
                .backgroundColor(Tokens.surface2)
                .onClick(() => {
                  Haptics.tick();
                  this.liveEmoteOpen = !this.liveEmoteOpen;
                  if (this.liveEmoteOpen) {
                    this.liveColorBarOpen = false;
                  }
                })

                TextInput({ text: this.liveChatDraft, placeholder: '发条实时直播弹幕互动...' })
                  .layoutWeight(1)
                  .height(36)
                  .fontSize(Tokens.fsBody)
                  .fontColor(Tokens.fg)
                  .placeholderColor(Tokens.dim2)
                  .backgroundColor(Tokens.surface2)
                  .borderRadius(Tokens.rPill)
                  .padding({ left: 12, right: 12 })
                  .onChange((v: string) => { this.liveChatDraft = v; })
                  .onSubmit(() => { this.sendLiveDanmakuNow(); })

                Text('发射')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accentInk)
                  .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accent)
                  .onClick(() => { this.sendLiveDanmakuNow(); })
              }
              .width('100%')
            }
            .width('100%')
            .padding({
              left: this.isCompactSplitPanel() ? 10 : 12,
              right: this.isCompactSplitPanel() ? 10 : 12,
              top: this.isCompactPanelHeight() ? 5 : 8,
              bottom: this.isCompactPanelHeight() ? Math.max(6, this.bottomInset + 4) : (this.bottomInset + 10)
            })
            .backgroundColor(Tokens.bg)
            .border({ width: { top: 0.5 }, color: Tokens.lineSoft })
          }
          .layoutWeight(1)
          .width('100%')
          .height(this.isWideSplitLayout() ? '100%' : undefined)
          .backgroundColor(Tokens.bg)
          .border({ width: { left: this.isWideSplitLayout() ? 0.5 : 0 }, color: Tokens.lineSoft })
          .opacity(this.heroPanelOpacity)
          .visibility(this.isFullscreen ? Visibility.None : Visibility.Visible)
        } else if (!this.isFullscreen || this.infoPanelMounted) {
          if (this.isPlayerPanelImmersiveActive()) {
            Stack() {
              Navigation(this.panelNavStack) {
                Tabs({ barPosition: BarPosition.End }) {
                  TabContent() {
                    this.playerPanelSwiper(true)
                  }
                  .tabBar(this.playerPanelBottomFabBar())
                }
                .vertical(false)
                .scrollable(false)
                .barOverlap(true)
                .barBackgroundColor(Color.Transparent)
                .barBackgroundBlurStyle(BlurStyle.NONE)
                .barWidth('100%')
                .barHeight(this.playerFabBarHeight())
                .divider(null)
                .width('100%')
                .height('100%')
                .backgroundColor(Tokens.bg)
              }
              .mode(NavigationMode.Stack)
              .title(
                {
                  builder: () => {
                    this.playerPanelFloatingHeader();
                  },
                  height: this.playerPanelHeaderHeight()
                },
                FloatingBarSpec.titleOpts()
              )
              .hideBackButton(true)
              .hideToolBar(true)
              .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
              .width('100%')
              .height('100%')
              .backgroundColor(Tokens.bg)
            }
            .layoutWeight(1)
            .width('100%')
            .height(this.isWideSplitLayout() ? '100%' : undefined)
            .border({ width: { left: this.isWideSplitLayout() ? 0.5 : 0 }, color: Tokens.lineSoft })
            .opacity(this.heroPanelOpacity)
            .visibility(this.isFullscreen ? Visibility.None : Visibility.Visible)
          } else {
            Stack({ alignContent: this.isGripLeft() ? Alignment.BottomStart : Alignment.BottomEnd }) {
              Column() {
                if (this.isWideSplitLayout()) {
                  Row()
                    .width('100%')
                    .height(this.topInset)
                    .linearGradient(this.themeDark
                      ? { direction: GradientDirection.Bottom, colors: [[Tokens.bg, 0.0], [Tokens.bg, 1.0]] }
                      : { direction: GradientDirection.Bottom, colors: [['#1A000000', 0.0], ['#00000000', 1.0]] })
                }
                Row({ space: 6 }) {
                  Row() {
                    SlidingSegment({
                      options: this.panelTabs,
                      selected: this.activeTab,
                      compact: true,
                      scrollable: this.isCompactSplitPanel(),
                      sizePreset: this.isCompactSplitPanel() ? 'compact' : '',
                      onSelect: (id: string) => {
                        this.selectPanelTab(id, true);
                      }
                    })
                  }
                  .layoutWeight(1)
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
                      .accessibilityText('离线缓存')
                      .onClick(() => {
                        this.openDownloadSheet();
                      })

                      Row({ space: 4 }) {
                        SymbolGlyph($r('sys.symbol.square_and_pencil'))
                          .fontSize(14)
                          .fontColor([Tokens.accent])
                        if (!this.isCompactSplitPanel()) {
                          Text('记笔记')
                            .fontSize(Tokens.fsCaption)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(Tokens.accent)
                        }
                      }
                      .width(this.isCompactSplitPanel() ? 28 : undefined)
                      .height(this.isCompactSplitPanel() ? 28 : undefined)
                      .justifyContent(FlexAlign.Center)
                      .padding(this.isCompactSplitPanel()
                        ? { left: 0, right: 0, top: 0, bottom: 0 }
                        : { left: 10, right: 10, top: 6, bottom: 6 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.accentSoft)
                      .accessibilityText('记笔记')
                      .onClick(() => {
                        Haptics.tap();
                        this.noteSheetOpen = true;
                      })
                    }
                    .flexShrink(0)
                  }
                }
                .width('100%')
                .padding({
                  left: this.isCompactSplitPanel() ? 10 : Tokens.pagePad,
                  right: this.isCompactSplitPanel() ? 10 : Tokens.pagePad,
                  top: this.isCompactPanelHeight() ? 6 : 10,
                  bottom: this.isCompactPanelHeight() ? 6 : 8
                })
                .border({ width: { bottom: 0.5 }, color: Tokens.lineSoft })

                this.playerPanelSwiper(false)
              }
              .width('100%')
              .height('100%')
              .backgroundColor(Tokens.bg)

              // 评论页：悬浮液态玻璃圆形发评论键（默认非沉浸态保持轻量高斯模糊，并随智感握姿左右切换）
              Row() {
                this.playerBottomFabOrb(false)
              }
              .margin(this.isGripLeft()
                ? { left: 16, bottom: this.bottomInset + 16 }
                : { right: 16, bottom: this.bottomInset + 16 })
            }
            .layoutWeight(1)
            .width('100%')
            .height(this.isWideSplitLayout() ? '100%' : undefined)
            .border({ width: { left: this.isWideSplitLayout() ? 0.5 : 0 }, color: Tokens.lineSoft })
            .opacity(this.heroPanelOpacity)
            .visibility(this.isFullscreen ? Visibility.None : Visibility.Visible)
          }
        }
        }
        .layoutWeight(1)
        .width('100%')
        }
        .width(this.heroActive ? this.heroWinW : '100%')
        .height(this.heroActive ? this.heroWinH : '100%')
        .position(this.heroActive ? { x: this.heroInnerX, y: this.heroInnerY } : undefined)
        .backgroundColor(this.isFullscreen ? '#000000' : Tokens.bg)
        }
        .width(this.heroActive ? this.heroClipW : '100%')
        .height(this.heroActive ? this.heroClipH : '100%')
        .borderRadius(this.heroActive ? this.heroRadius : 0)
        .clip(this.heroActive)
        .scale({ x: this.heroScale, y: this.heroScale, centerX: 0, centerY: 0 })
        .translate({ x: this.heroTx, y: this.heroTy })
        .opacity(this.heroActive ? this.heroShellOpacity : 1)

        // 鸿蒙原生系统媒体音量面板（仅在音量滑动调节期间挂载，彻底与系统音量同步且不影响物理键原生面板）
        if (this.volPanelMounted) {
          AVVolumePanel({
            volumeLevel: this.sysVolLevel,
            volumeParameter: {
              position: { x: -1, y: -1 }
            }
          })
            .width(0)
            .height(0)
            .hitTestBehavior(HitTestMode.None)
        }

        // 各 bindSheet 分别挂载于独立 0x0 锚点，彻底杜绝 HarmonyOS 6 同节点互相覆盖
        Row().width(0).height(0)
          .bindSheet($$this.qualitySheetOpen, this.qualitySheet(), this.compactSheetOpts(() => {
            this.qualitySheetOpen = false;
          }, '选择画质清晰度'))
        Row().width(0).height(0)
          .bindSheet($$this.speedSheetOpen, this.speedSheet(), this.compactSheetOpts(() => {
            this.speedSheetOpen = false;
          }, '播放倍速'))
        Row().width(0).height(0)
          .bindSheet($$this.noteSheetOpen, this.noteSheet(), this.modalFitSheetOpts(() => {
            this.noteSheetOpen = false;
          }))
        Row().width(0).height(0)
          .bindSheet($$this.dmSheetOpen, this.dmComposeSheet(), this.modalFitSheetOpts(() => {
            this.dmSheetOpen = false;
          }))
        Row().width(0).height(0)
          .bindSheet($$this.favSheetOpen, this.favPickSheet(), this.modalFitSheetOpts(() => {
            this.favSheetOpen = false;
          }))
        Row().width(0).height(0)
          .bindSheet($$this.subSheetOpen, this.subReplySheet(), this.listSheetOpts(() => {
            this.subSheetOpen = false;
          }, 0.74))
        Row().width(0).height(0)
          .bindSheet($$this.episodeSheetOpen, this.episodeListSheet(), this.listSheetOpts(() => {
            this.episodeSheetOpen = false;
          }, 0.66))
        Row().width(0).height(0)
          .bindSheet($$this.dmSettingsSheetOpen, this.dmSettingsSheet(), this.toolSheetOpts(() => {
            this.dmSettingsSheetOpen = false;
          }, undefined, 560, 0.68))
        Row().width(0).height(0)
          .bindSheet($$this.dmListSheetOpen, this.dmListSheet(), this.listSheetOpts(() => {
            this.dmListSheetOpen = false;
          }, 0.72))
        Row().width(0).height(0)
          .bindSheet($$this.moreSheetOpen, this.moreOptionsSheet(), this.toolSheetOpts(() => {
            this.moreSheetOpen = false;
            this.sleepCustomEditorOpen = false;
          }, '播放工具箱', 520, 0.66))
        Row().width(0).height(0)
          .bindSheet($$this.commentComposeOpen, this.commentComposeSheet(), this.modalFitSheetOpts(() => {
            this.commentComposeOpen = false;
          }))
        Row().width(0).height(0)
          .bindSheet($$this.medalSheetOpen, this.fansMedalSheet(), this.modalFitSheetOpts(() => {
            this.medalSheetOpen = false;
          }))
        Row().width(0).height(0)
          .bindSheet($$this.castSheetOpen, this.castSheet(), this.toolSheetOpts(() => {
            this.castSheetOpen = false;
          }, '电视投屏', 520, 0.66))
        Row().width(0).height(0)
          .bindSheet($$this.downloadSheetOpen, this.downloadSheet(), this.modalFitSheetOpts(() => {
            this.downloadSheetOpen = false;
          }))
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.heroActive ? Color.Transparent : (this.isFullscreen ? '#000000' : Tokens.bg))
      .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END])
      .onAreaChange((_o: Area, n: Area) => {
        const w: number = Number(n.width);
        const h: number = Number(n.height);
        if (Number.isFinite(w) && w > 100) {
          this.rootBoxW = w;
        }
        if (Number.isFinite(h) && h > 100) {
          this.rootBoxH = h;
        }
      })
    }
    .hideTitleBar(true)
    .hideBackButton(true)
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(this.heroActive ? Color.Transparent : (this.isFullscreen ? '#000000' : Tokens.bg))
    .onReady((ctx: NavDestinationContext) => {
      const sz: number = this.stack.size();
      this.ownStackIndex = sz > 0 ? sz - 1 : -1;
      this.navStackDepth = sz > 0 ? sz : 1;
      this.willDisappearPending = false;
      const destId: string = ctx.navDestinationId !== undefined ? ctx.navDestinationId : '';
      if (destId !== '') {
        this.navDestId = destId;
        this.registerHeroHandlers(destId);
      }
    })
    .onWillShow(() => {
      this.willHideNavPending = false;
      this.willDisappearPending = false;
    })
    .onWillHide(() => {
      this.willHideNavPending = true;
    })
    .onActive(() => {
      this.willHideNavPending = false;
    })
    .onWillDisappear(() => {
      this.willDisappearPending = true;
    })
    .onShown((_reason?: VisibilityChangeReason) => {
      const szShown: number = this.stack.size();
      if (szShown > 0) {
        this.navStackDepth = szShown;
      }
      this.willHideNavPending = false;
      this.willDisappearPending = false;
      this.appBackgrounded = false;
      this.pageActive = true;
      this.enteringPip = false;
      this.openingInAppPip = false;
      if (this.heroPopFrozen || this.exitingToMiniWindow || this.heroPopTargetPip || this.popCommitted) {
        this.resetHeroExitState();
      }
      if (InAppPipManager.isActive()) {
        InAppPipManager.close();
      }
      SafeArea.refreshCurrentInsets();
      SafeArea.enterDarkSurface(this.darkBarToken);
      if (this.isHdrActive) {
        SafeArea.enterWideGamut(this.wideGamutToken);
      }
      if (this.vrModeActive) {
        this.vrCtrl.setPaused(this.audioOnlyMode);
      }
      if (this.avCtrl !== null) {
        let liveSid: string = this.vrModeActive ? this.vrVideoSurfaceId : this.surfaceId;
        if (!this.vrModeActive) {
          try {
            const queried: string = this.xController.getXComponentSurfaceId();
            if (queried !== '') {
              liveSid = queried;
              this.surfaceId = queried;
            }
          } catch (_se) {
          }
        }
        const st: string = this.avCtrl.getState();
        this.isPlaying = st === 'playing';
        if (st === 'paused' || st === 'prepared' || st === 'stopped') {
          this.isBuffering = false;
        }
        void this.avCtrl.handleForegroundReturn(liveSid);
      }
      if (this.pendingSecondaryLoad !== null) {
        this.flushPendingSecondaryLoads();
      }
      if (this.param.isLive !== true && this.currentCid > 0) {
        this.syncHighEnergyForCurrentMode();
      }
      this.syncDanmakuStateFromPrefs();
      const shownCfg: AppSettings = PrefsStore.settings();
      this.autoRotateMode = this.resolveAutoRotateMode(shownCfg);
      this.autoRotateLargeScreenFs = shownCfg.autoRotateLargeScreenFullscreen;
      this.autoRotateReturnComments = shownCfg.autoRotateReturnComments;
      this.autoSystemPipEnabled = shownCfg.autoSystemPipOnBackground;
      SafeArea.enterPlayerOrientationScope(this.playerOrientToken);
      Adaptive.refreshFromWindow(true);
      this.reconcileFoldOrientation(true);
      void SafeArea.syncPlayerAutoRotatePolicy(
        PrefsStore.settings().autoRotatePlayer,
        this.isFullscreen,
        this.isPortraitVideo()
      );
      this.syncAutoFullscreenFromWindow(true);
      this.syncGravitySensorWatch();
      if (this.param.isLive === true && !this.isFullscreen && this.liveChatAutoScroll && this.liveDanmakus.length > 0) {
        this.scheduleLiveChatScrollToBottom(false, false);
      }
      this.syncAutoSystemPiP();
    })
    .onHidden((reason?: VisibilityChangeReason) => {
      const navWillHide: boolean = this.willHideNavPending;
      this.willHideNavPending = false;
      if (reason === VisibilityChangeReason.CONTENT_COVER) {
        // 查看评论大图等全屏模态遮挡时保留当前播放状态，不误静音/暂停
        return;
      }
      const isNavTransition: boolean = reason === VisibilityChangeReason.TRANSITION;
      const isAppBackground: boolean = reason === VisibilityChangeReason.APP_STATE ||
        (!isNavTransition && AvPlayerController.isAppInBackground()) ||
        (!isNavTransition && !this.willDisappearPending && this.isStillTopDestination()) ||
        (reason === undefined && !navWillHide && !this.willDisappearPending);
      if (isAppBackground) {
        // 应用退至后台或息屏：区分「后台播放/听视频模式」与「站内路由跳转」，禁止误调用 silenceAndPauseNow
        this.appBackgrounded = true;
        SafeArea.stopGravityRotationWatch(this.playerOrientToken);
        if (this.vrModeActive) {
          this.vrCtrl.setPaused(true);
        }
        SafeArea.leaveWideGamut(this.wideGamutToken);
        if (!this.enteringPip && this.avCtrl !== null) {
          if (this.canBackgroundPlay() || this.castState.protocol !== 'none') {
            this.avCtrl.prepareForBackgroundPlay();
          } else {
            this.avCtrl.pauseForBackgroundDisabled();
          }
        }
        return;
      }
      this.pageActive = false;
      SafeArea.stopGravityRotationWatch(this.playerOrientToken);
      if (this.vrModeActive) {
        this.vrCtrl.setPaused(true);
      }
      SafeArea.leavePlayerOrientationScope(this.playerOrientToken);
      void SafeArea.releasePlayerPortraitLock();
      SafeArea.leaveWideGamut(this.wideGamutToken);
      SafeArea.leaveDarkSurface(this.darkBarToken, Tokens.isDark, Tokens.bg);
      if (!this.enteringPip && this.avCtrl !== null) {
        void this.avCtrl.teardownStandbyPiP();
        this.avCtrl.silenceAndPauseNow(false);
      }
    })
    .onBackPressed(() => {
      if (this.openingInAppPip || this.popCommitted || this.pendingExitFsToPortrait || this.pendingEnterFsToLandscape) {
        return true;
      }
      const openImg: string | undefined = AppStorage.get<string>('bigImg');
      if (openImg !== undefined && openImg !== '') {
        AppStorage.setOrCreate('bigImgCloseReq', Date.now());
        return true;
      }
      if (this.screenLocked) {
        Toast.info('请先点击左侧锁屏图标解锁');
        return true;
      }
      if (this.isFullscreen) {
        this.toggleFullscreen();
        return true;
      }
      if (this.popVideoHistory()) {
        Haptics.soft();
        return true;
      }
      if (this.shouldAutoOpenInAppMiniWindow()) {
        void this.openInAppMiniWindow(true);
        return true;
      }
      this.persistCurrentProgressNow();
      const hadPushInFlight: boolean = this.heroPushRunning;
      if (hadPushInFlight) {
        this.finishActiveHeroPushIfAny();
      }
      this.popCommitted = true;
      this.pageActive = false;
      if (this.canHeroPopToCard()) {
        this.prepareHeroPopVisuals();
      }
      if (this.avCtrl !== null) {
        this.avCtrl.silenceAndPauseNow(true, true);
      }
      if (hadPushInFlight) {
        this.heroDeferredPopTimer = setTimeout(() => {
          this.heroDeferredPopTimer = -1;
          if (!this.pageDisposed) {
            this.stack.pop();
          }
        }, 24);
        return true;
      }
      return false;
    })
  }
}
