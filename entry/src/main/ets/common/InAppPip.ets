import { UIContext } from '@kit.ArkUI';
import { DOCK_BOTTOM_OFFSET_DEFAULT, normalizeDockBottomOffset } from './DockConfig';
import { Format } from './Format';
import { Haptics } from './Haptics';
import { HeroRectVp } from './HeroTransition';
import {
  computePipControlLayout,
  computePipSeekTargetMs,
  formatPipSeekDeltaLabel,
  InAppPipControlLayout,
  mergeDetailIntoPipPayload,
  PipAutoCompleteDecision,
  PipCloseAction,
  PipQueueStatus,
  pipShouldKeepScreenOn,
  PipSwitchResult,
  resolvePipAutoComplete,
  resolvePipCloseAction,
  resolvePipEpisodeSwitch,
  resolvePipExpandPageIndex,
  resolvePipQueueStatus,
  resolvePipSeekStepSec,
  shouldUsePipExpandTokenGrace
} from './InAppPipHelpers';
import { GLASS_STRENGTH_DEFAULT, Mat, PLAYER_GLASS_TIER_DEFAULT, PlayerGlassTier } from './Mat';
import { ANIM_SPEED_BALANCED, Motion } from './Motion';
import { SafeArea } from './SafeArea';
import { StorageKeys } from './StorageKeys';
import { TABLET_NAV_MODE_BOTTOM, isShellSideRailActive } from './TabletNavPolicy';
import { Toast } from './Toast';
import { Tokens } from './Tokens';
import {
  DanmakuItem,
  InAppPipPayload,
  LiveDanmakuMsg,
  LivePlayInfo,
  OfflineCacheItem,
  PlayerRouteParam,
  PlayStreamBundle,
  SponsorSegment,
  VideoCardItem,
  VideoDetailModel,
  VideoSeasonEpisode
} from './Types';
import { VideoGalleryHelper } from './VideoGalleryHelper';
import { BiliVideoApi } from '../core/api/BiliVideoApi';
import { SponsorBlockApi, isSponsorSegmentHit, resolveSponsorAction } from '../core/api/SponsorBlockApi';
import {
  SponsorSkipFadeHost,
  SponsorSkipFadeModel,
  SponsorSkipFadeOverlay
} from '../feature/player/SponsorSkipFadeOverlay';
import { DanmakuHitBridge, DanmakuOverlay } from '../core/danmaku/DanmakuOverlay';
import { shouldFreezeDanmakuDuringBuffering } from '../core/danmaku/DanmakuPinRules';
import {
  DanmakuPrefsSnapshot,
  danmakuEffectiveArea,
  danmakuPrefsEqual,
  danmakuPrefsFromSettings
} from '../core/danmaku/DanmakuPrefsModel';
import { BiliDanmakuApi, DanmakuSegmentResult } from '../core/danmaku/DanmakuProto';
import {
  resolvePipDanmakuTopMargin,
  shouldEnablePipDanmaku,
  shouldSyncDanmakuClockInBackground
} from '../core/danmaku/PipDanmakuRules';
import { SystemPipDanmakuController } from '../core/danmaku/SystemPipDanmakuController';
import { LiveWsClient } from '../core/live/LiveWsClient';
import { avToBv } from '../core/net/Md5';
import { NetUtil } from '../core/net/NetUtil';
import { AvPlayerController, computeVideoRenderBox, PlayerCallbacks, VideoRenderBox } from '../core/player/AvPlayerController';
import { SleepTimerManager } from '../core/player/SleepTimerManager';
import { formatSleepBadgeText } from '../core/player/SleepTimerRules';
import {
  resolveSystemPipForegroundAction,
  shouldExecuteScheduledForegroundPipStop,
  SYSTEM_PIP_FG_AUTO_STOP_DELAY_MS,
  SYSTEM_PIP_REARM_AFTER_FG_STOP_DELAY_MS,
  SystemPipForegroundAction
} from '../core/player/SystemPipLifecycleRules';
import {
  OfflinePlaybackDecision,
  resolveOfflinePlaybackCandidate
} from '../core/player/OfflinePlaybackRules';
import { PlayPreloadCache } from '../core/player/PlayPreloadCache';
import { resolveControlsVisibleOnSessionStart } from '../feature/player/PlayerControlsVisibilityPolicy';
import {
  resolveAuthoritativeVideoCid,
  shouldRetryStreamWithAuthoritativeCid,
  VideoCidResolution
} from '../core/player/VideoCidRules';
import { ColorSurfaceView } from '../core/player/ColorSurfaceView';
import { canBundlePlayDolbyVision } from '../core/player/DolbyVisionPolicy';
import {
  applyOpaqueVideoSurfaceConfig,
  ColorStageSyncOutcome,
  createDefaultColorPlan,
  EffectiveColorPlan,
  refreshSystemAiHdrOnForeground,
  resolveNativeHdrBoostActive,
  resolveScopedSdrColorMode,
  shouldBypassVideoStageBlurForHdr,
  subscribeColorCapabilityChange,
  VideoColorStageHost
} from '../core/player/VideoColorController';
import { AppSettings, PrefsStore } from '../core/storage/PrefsStore';
import { isResumePositionCompleted, isWatchProgressCompleted } from '../core/storage/WatchProgressHelper';
import { WatchProgressSync } from '../core/storage/WatchProgressSync';
import { buildLiveWsOverlayDanmakuItem, isLiveDanmakuBlocked } from '../feature/live/LivePlayerHelpers';
import { PlayerPipSessionSnapshot, PlayerPipSessionStore } from '../feature/player/PlayerPipSessionStore';
import { playerBuildSponsorConfigSig, playerMergeDanmakuItems } from '../feature/player/PlayerPureHelpers';
import { SponsorBarRenderSegment, buildSponsorBarSegments } from '../feature/player/PlayerSponsorBarRules';
import { SponsorTrackSegmentsView } from '../feature/player/SponsorTrackSegmentsView';

export interface InAppPipSize {
  w: number;
  h: number;
}

export interface InAppPipHandoff {
  key: string;
  ctrl: AvPlayerController;
  bundle: PlayStreamBundle | null;
  isHdr: boolean;
}

export interface InAppPipReclaimResult {
  mediaKey: string;
  payload: InAppPipPayload;
  ctrl: AvPlayerController | null;
  bundle: PlayStreamBundle | null;
  isHdr: boolean;
  posMs: number;
  wasPlaying: boolean;
}

/**
 * 全局应用内浮动小窗状态管理器（对齐 PiliNara In-App Floating Mini-Player）：
 * 通过 AppStorage 驱动根页面 Index 中的浮动小窗，支持拖曳、缩放、暂停/续播、
 * 直播刷新、空降助手自动跳过及与完整播放页共享同一活跃 AVPlayer 的零中断无缝互转。
 */
export class InAppPipManager {
  static readonly CARD_RADIUS_VP: number = 14;

  private static revSeq: number = 0;
  private static openHandoff: InAppPipHandoff | null = null;
  private static openHandoffTimer: number = -1;
  private static expandHandoff: InAppPipHandoff | null = null;
  private static expandHandoffTimer: number = -1;
  private static overlayReclaimFn: (() => InAppPipReclaimResult | null) | null = null;

  /**
   * 根据视频真实宽高比与当前窗口尺寸计算应用内悬浮小窗的自适应卡片宽高（单位：vp）：
   * - 完整兼容 21:9 超宽电影、16:9 标准横屏、4:3、1:1 及 9:16 竖屏视频，严禁写死 196:112 导致人物拉伸变形；
   * - 兼顾直板机与折叠屏展开态/平板的舒适视觉面积与边界安全约束。
   */
  static computeCardSize(
    winW: number,
    winH: number,
    scale: number,
    videoW: number = 16,
    videoH: number = 9
  ): InAppPipSize {
    const safeW: number = Number.isFinite(winW) && winW > 100 ? winW : 390;
    const safeH: number = Number.isFinite(winH) && winH > 100 ? winH : 844;
    const safeScale: number = Number.isFinite(scale) ? Math.max(0.85, Math.min(1.55, scale)) : 1.0;
    const rawRatio: number = (videoW > 0 && videoH > 0) ? (videoW / videoH) : (16 / 9);
    const ratio: number = Math.max(0.54, Math.min(2.40, rawRatio));
    const maxW: number = Math.max(140, Math.min(Math.round(safeW - 20), Math.round(safeW * 0.64)));
    const maxH: number = Math.max(120, Math.min(340, Math.round(safeH * 0.38)));

    if (ratio < 0.96) {
      const baseH: number = safeW >= 600 ? 232 : 210;
      let h: number = Math.min(maxH, Math.max(132, Math.round(baseH * safeScale)));
      let w: number = Math.round(h * ratio);
      if (w < 104) {
        w = 104;
        h = Math.min(maxH, Math.round(w / ratio));
      }
      if (w > maxW) {
        w = maxW;
        h = Math.max(110, Math.round(w / ratio));
      }
      return { w: w, h: h };
    }

    const baseW: number = safeW >= 600
      ? (ratio > 2.0 ? 256 : 224)
      : (ratio > 2.0 ? 222 : 196);
    let w: number = Math.min(maxW, Math.max(140, Math.round(baseW * safeScale)));
    let h: number = Math.round(w / ratio);
    if (h > maxH) {
      h = maxH;
      w = Math.min(maxW, Math.max(128, Math.round(h * ratio)));
    }
    if (h < 88) {
      h = 88;
      w = Math.min(maxW, Math.round(h * ratio));
    }
    return { w: w, h: h };
  }

  /**
   * 精确预测应用内悬浮小窗在当前窗口尺寸与上次拖曳/缩放记忆下的落点矩形（单位：vp）。
   * 供 PlayerPage 一镜到底收敛至小窗与 InAppPipOverlay 挂载定位共用，确保像素级对齐。
   */
  static predictTargetRect(
    winW: number,
    winH: number,
    topInset: number,
    bottomInset: number,
    videoW: number = 16,
    videoH: number = 9
  ): HeroRectVp {
    const safeW: number = Number.isFinite(winW) && winW > 100 ? winW : 390;
    const safeH: number = Number.isFinite(winH) && winH > 100 ? winH : 844;
    const savedX: number | undefined = AppStorage.get<number>('inAppPipLastX');
    const savedY: number | undefined = AppStorage.get<number>('inAppPipLastY');
    const savedS: number | undefined = AppStorage.get<number>('inAppPipLastScale');
    const scale: number = savedS !== undefined && savedS >= 0.85 && savedS <= 1.55 ? savedS : 1.0;
    const sz: InAppPipSize = InAppPipManager.computeCardSize(safeW, safeH, scale, videoW, videoH);
    const w: number = sz.w;
    const h: number = sz.h;
    const clampX = (x: number): number => Math.max(8, Math.min(Math.max(8, safeW - w - 8), x));
    const clampY = (y: number): number => Math.max(topInset + 8, Math.min(Math.max(topInset + 8, safeH - h - bottomInset - 12), y));
    const left: number = savedX !== undefined ? clampX(savedX) : Math.max(12, safeW - w - 14);
    const tabletNavMode: string = AppStorage.get<string>(StorageKeys.TABLET_NAV_MODE) ?? TABLET_NAV_MODE_BOTTOM;
    const sideRailOn: boolean = isShellSideRailActive(tabletNavMode, safeW);
    const dockExtraLift: number = sideRailOn
      ? 0
      : Math.max(
        0,
        normalizeDockBottomOffset(AppStorage.get<number>(StorageKeys.DOCK_BOTTOM_OFFSET_VP) ?? DOCK_BOTTOM_OFFSET_DEFAULT)
      );
    const defaultBottomClearance: number = sideRailOn ? 20 : (96 + dockExtraLift);
    const top: number = savedY !== undefined ? clampY(savedY) : Math.max(topInset + 20, safeH - h - bottomInset - defaultBottomClearance);
    return {
      left: left,
      top: top,
      width: w,
      height: h
    };
  }

  /** 结束一镜到底收敛前的隐藏预热态，使已热切换好画面的小窗就位显形 */
  static revealFromHero(): void {
    AppStorage.setOrCreate('inAppPipHeroHidden', false);
  }

  static makeMediaKey(bvid: string, cid: number, roomId: number = 0, epId: number = 0): string {
    if (roomId > 0) {
      return 'live|' + String(roomId);
    }
    if (epId > 0) {
      return 'ep|' + String(epId) + '|' + String(cid);
    }
    return 'bv|' + bvid + '|' + String(cid);
  }

  static hasExpandHandoff(): boolean {
    return InAppPipManager.expandHandoff !== null && !InAppPipManager.expandHandoff.ctrl.isDisposed();
  }

  private static clearOpenHandoff(releaseCtrl: boolean): void {
    if (InAppPipManager.openHandoffTimer >= 0) {
      clearTimeout(InAppPipManager.openHandoffTimer);
      InAppPipManager.openHandoffTimer = -1;
    }
    const old: InAppPipHandoff | null = InAppPipManager.openHandoff;
    InAppPipManager.openHandoff = null;
    if (releaseCtrl && old !== null && !old.ctrl.isDisposed()) {
      old.ctrl.silenceAndPauseNow(true);
      void old.ctrl.release();
    }
  }

  private static clearExpandHandoff(releaseCtrl: boolean): void {
    if (InAppPipManager.expandHandoffTimer >= 0) {
      clearTimeout(InAppPipManager.expandHandoffTimer);
      InAppPipManager.expandHandoffTimer = -1;
    }
    const old: InAppPipHandoff | null = InAppPipManager.expandHandoff;
    InAppPipManager.expandHandoff = null;
    if (releaseCtrl && old !== null && !old.ctrl.isDisposed()) {
      old.ctrl.silenceAndPauseNow(true);
      void old.ctrl.release();
    }
  }

  static open(
    payload: InAppPipPayload,
    liveCtrl?: AvPlayerController | null,
    liveBundle?: PlayStreamBundle | null,
    liveHdr: boolean = false,
    deferRevealForHero: boolean = false
  ): void {
    InAppPipManager.clearOpenHandoff(true);
    InAppPipManager.clearExpandHandoff(true);
    if (liveCtrl !== undefined && liveCtrl !== null && !liveCtrl.isDisposed()) {
      const key: string = InAppPipManager.makeMediaKey(
        payload.bvid,
        payload.cid,
        payload.roomId ?? 0,
        payload.epId ?? 0
      );
      InAppPipManager.openHandoff = {
        key: key,
        ctrl: liveCtrl,
        bundle: liveBundle !== undefined ? liveBundle : liveCtrl.getActiveStreamBundle(),
        isHdr: liveHdr || liveCtrl.isHdrActive()
      };
      InAppPipManager.openHandoffTimer = setTimeout(() => {
        InAppPipManager.openHandoffTimer = -1;
        InAppPipManager.clearOpenHandoff(true);
      }, 4500);
    }
    AppStorage.setOrCreate('inAppPipHeroHidden', deferRevealForHero);
    InAppPipManager.revSeq += 1;
    AppStorage.setOrCreate('inAppPipPayload', payload);
    AppStorage.setOrCreate('inAppPipRev', InAppPipManager.revSeq);
  }

  static claimOpenHandoff(key: string): InAppPipHandoff | null {
    const cur: InAppPipHandoff | null = InAppPipManager.openHandoff;
    if (cur === null) {
      return null;
    }
    if (cur.key === key && !cur.ctrl.isDisposed()) {
      InAppPipManager.clearOpenHandoff(false);
      return cur;
    }
    InAppPipManager.clearOpenHandoff(true);
    return null;
  }

  static stashExpandHandoff(
    key: string,
    ctrl: AvPlayerController,
    bundle: PlayStreamBundle | null,
    isHdr: boolean
  ): void {
    InAppPipManager.clearExpandHandoff(true);
    if (ctrl.isDisposed()) {
      return;
    }
    InAppPipManager.expandHandoff = {
      key: key,
      ctrl: ctrl,
      bundle: bundle !== null ? bundle : ctrl.getActiveStreamBundle(),
      isHdr: isHdr || ctrl.isHdrActive()
    };
    InAppPipManager.expandHandoffTimer = setTimeout(() => {
      InAppPipManager.expandHandoffTimer = -1;
      InAppPipManager.clearExpandHandoff(true);
    }, 4500);
  }

  static claimExpandHandoff(key: string): InAppPipHandoff | null {
    const cur: InAppPipHandoff | null = InAppPipManager.expandHandoff;
    if (cur === null) {
      return null;
    }
    if (cur.key === key && !cur.ctrl.isDisposed()) {
      InAppPipManager.clearExpandHandoff(false);
      return cur;
    }
    InAppPipManager.clearExpandHandoff(true);
    return null;
  }

  /** 小窗内部切集/元数据补全时原地刷新共享 payload，不递增 rev 避免重复触发外部开窗逻辑 */
  static updatePayloadInPlace(payload: InAppPipPayload): void {
    AppStorage.setOrCreate('inAppPipPayload', payload);
  }

  static close(): void {
    const hadHandoff: boolean = InAppPipManager.openHandoff !== null || InAppPipManager.openHandoffTimer >= 0;
    InAppPipManager.clearOpenHandoff(true);
    const hadPayload: boolean = AppStorage.get<InAppPipPayload>('inAppPipPayload') !== undefined;
    const hadHidden: boolean = AppStorage.get<boolean>('inAppPipHeroHidden') === true;
    if (hadHidden) {
      AppStorage.setOrCreate('inAppPipHeroHidden', false);
    }
    if (!hadPayload && !hadHandoff) {
      return;
    }
    InAppPipManager.revSeq += 1;
    AppStorage.setOrCreate('inAppPipPayload', undefined);
    AppStorage.setOrCreate('inAppPipRev', InAppPipManager.revSeq);
  }

  static disposeAllHandoffs(): void {
    InAppPipManager.clearOpenHandoff(true);
    InAppPipManager.clearExpandHandoff(true);
    PlayerPipSessionStore.clearSnapshot();
  }

  static isActive(): boolean {
    const p: InAppPipPayload | undefined = AppStorage.get<InAppPipPayload>('inAppPipPayload');
    return p !== undefined && (p.bvid !== '' || (p.roomId ?? 0) > 0 || (p.epId ?? 0) > 0);
  }

  static registerOverlayReclaimHandler(fn: (() => InAppPipReclaimResult | null) | null): void {
    InAppPipManager.overlayReclaimFn = fn;
  }

  /**
   * 供栈内滞留的原播放页在 onShown 返回时同步无缝收回借出的小窗控制器（零重载、不经异步释放）：
   * - 优先拦截尚未被 InAppPipOverlay 认领的极速回退 openHandoff；
   * - 否则向当前存活的 InAppPipOverlay 同步拆离活跃控制器并关闭悬浮小窗。
   */
  static reclaimActiveOverlayForPlayer(): InAppPipReclaimResult | null {
    const pendingOpen: InAppPipHandoff | null = InAppPipManager.openHandoff;
    if (pendingOpen !== null) {
      const payloadSnap: InAppPipPayload | undefined = AppStorage.get<InAppPipPayload>('inAppPipPayload');
      InAppPipManager.clearOpenHandoff(false);
      InAppPipManager.close();
      if (payloadSnap !== undefined && !pendingOpen.ctrl.isDisposed()) {
        const livePos: number = pendingOpen.ctrl.getCurrentPosMs();
        return {
          mediaKey: pendingOpen.key,
          payload: payloadSnap,
          ctrl: pendingOpen.ctrl,
          bundle: pendingOpen.bundle,
          isHdr: pendingOpen.isHdr,
          posMs: livePos > 0 ? livePos : payloadSnap.startMs,
          wasPlaying: pendingOpen.ctrl.getState() === 'playing'
        };
      }
      if (!pendingOpen.ctrl.isDisposed()) {
        pendingOpen.ctrl.silenceAndPauseNow(true);
        void pendingOpen.ctrl.release();
      }
      return null;
    }
    if (InAppPipManager.overlayReclaimFn !== null) {
      return InAppPipManager.overlayReclaimFn();
    }
    return null;
  }
}

/**
 * 应用内可拖曳、可双指/双击缩放的浮动视频小窗组件（挂载于 Index 根页面顶层）。
 */
@Component
export struct InAppPipOverlay {
  onExpand: (param: PlayerRouteParam) => void = () => {};

  @StorageLink('inAppPipPayload') payload: InAppPipPayload | undefined = undefined;
  @StorageLink('inAppPipRev') @Watch('onPayloadChanged') rev: number = 0;
  @StorageLink('inAppPipHeroHidden') @Watch('onHeroHiddenChanged') heroHidden: boolean = false;
  @StorageLink('appForegroundResumeTick') @Watch('onAppForegroundResume') fgResumeTick: number = 0;
  @StorageLink(StorageKeys.APP_IN_BACKGROUND) @Watch('onKeepScreenOnDepChange') appInBackground: boolean = false;
  @StorageLink('playbackRev') @Watch('onSettingsRev') playbackRev: number = 0;
  @StorageLink('danmakuRev') @Watch('onDanmakuSettingsRev') danmakuRev: number = 0;
  @StorageLink('topInset') @Watch('onViewportChanged') topInset: number = 40;
  @StorageLink('bottomInset') @Watch('onViewportChanged') bottomInset: number = 20;
  @StorageLink('winWidthVp') @Watch('onViewportChanged') winWidthVp: number = 412;
  @StorageLink('winHeightVp') @Watch('onViewportChanged') winHeightVp: number = 915;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;
  @StorageLink('playerControlsImmersive') playerControlsImmersive: boolean = PrefsStore.settings().playerControlsImmersive;
  @StorageLink(StorageKeys.IN_APP_PIP_SHOW_SEEK_BTNS) showSeekBtns: boolean = PrefsStore.settings().inAppPipShowSeekBtns;
  @StorageLink(StorageKeys.IN_APP_PIP_SHOW_EPISODE_BTNS) showEpisodeBtns: boolean = PrefsStore.settings().inAppPipShowEpisodeBtns;
  @StorageLink(StorageKeys.IN_APP_PIP_SHOW_TIME_INFO) showTimeInfo: boolean = PrefsStore.settings().inAppPipShowTimeInfo;
  @StorageLink(StorageKeys.SPONSOR_SHOW_BAR_SEGMENTS) sponsorShowBarSegments: boolean = PrefsStore.settings().sponsorShowBarSegments;
  @StorageLink(StorageKeys.SLEEP_TIMER_MODE) sleepModeMin: number = 0;
  @StorageLink(StorageKeys.SLEEP_TIMER_REMAIN_SEC) sleepRemainSec: number = 0;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;

  @State private posX: number = 180;
  @State private posY: number = 560;
  @State private pipScale: number = 1.0;
  @State private videoW: number = 16;
  @State private videoH: number = 9;
  @State @Watch('onKeepScreenOnDepChange') private isPlaying: boolean = false;
  @State @Watch('onKeepScreenOnDepChange') private isBuffering: boolean = true;
  @State private currentMs: number = 0;
  @State private durationMs: number = 0;
  @State private controlsShown: boolean = true;
  @State private isHdrActive: boolean = false;
  @State private colorPlan: EffectiveColorPlan = createDefaultColorPlan();
  @State @Watch('onKeepScreenOnDepChange') private systemPipActive: boolean = false;
  @State private suppressEnterAnim: boolean = false;
  @State private heroControlsOpacity: number = 1;
  @State private closeFadeOpacity: number = 1;
  @State private closeFadeScale: number = 1;
  @State private seekStepSec: number = resolvePipSeekStepSec(PrefsStore.settings().doubleTapSeekSec);
  @State private seekFeedbackLabel: string = '';
  @State private queueStatus: PipQueueStatus = resolvePipQueueStatus(undefined);
  @State private sponsorSegs: SponsorSegment[] = [];
  @State private sponsorFadeModel: SponsorSkipFadeModel = new SponsorSkipFadeModel();
  private sponsorFadeHost: SponsorSkipFadeHost = new SponsorSkipFadeHost(
    this.sponsorFadeModel,
    (): UIContext | null => this.resolvePipFadeUiContext(),
    (targetMs: number) => {
      this.executePipSponsorSeek(targetMs);
    }
  );
  @State private danmakuOn: boolean = PrefsStore.settings().danmakuOn;
  @State private pipHideDanmaku: boolean = PrefsStore.settings().pipHideDanmaku;
  @State private dmPrefs: DanmakuPrefsSnapshot = danmakuPrefsFromSettings(PrefsStore.settings());
  @State private danmakuSeekRev: number = 0;

  private readonly wideGamutToken: string = SafeArea.newDarkToken('pip_hdr');
  private readonly keepScreenOnToken: string = SafeArea.newDarkToken('pip_kso');
  private readonly colorHost: VideoColorStageHost = new VideoColorStageHost(PrefsStore.settings().sdrFullColorMode);
  private colorCapUnsub: () => void = () => {};
  private readonly dmHitBridge: DanmakuHitBridge = new DanmakuHitBridge();
  private readonly pipDmCtrl: SystemPipDanmakuController = new SystemPipDanmakuController();
  private danmakus: DanmakuItem[] = [];
  private loadedDmSegments: Set<number> = new Set<number>();
  private loadingDmSegments: Set<number> = new Set<number>();
  private dmSegFailAt: Map<number, number> = new Map<number, number>();
  private dmBoundCid: number = 0;
  private liveWs: LiveWsClient | null = null;
  private liveWsRoomId: number = 0;
  private sleepStopUnsub: (() => void) | null = null;

  private xController: XComponentController = new XComponentController();
  private avCtrl: AvPlayerController | null = null;
  private handoffBundle: PlayStreamBundle | null = null;
  private surfaceId: string = '';
  private dragStartX: number = 0;
  private dragStartY: number = 0;
  private pinchBaseScale: number = 1.0;
  private sponsorLoadedSig: string = '';
  private activeKey: string = '';
  private playSeq: number = 0;
  private expanding: boolean = false;
  private manualClosing: boolean = false;
  private manualCloseTimer: number = -1;
  private expandTokenGraceActive: boolean = false;
  private expandTokenGraceTimer: number = -1;
  private pendingFgReturnAfterPipStop: boolean = false;
  private hideTimer: number = -1;
  private heroRevealGuardTimer: number = -1;
  private seekFeedbackTimer: number = -1;
  private fgPipAutoStopTimer: number = -1;
  private fgPipRearmTimer: number = -1;
  private seekAccumDeltaSec: number = 0;
  private seekPendingTargetMs: number = -1;
  private seekGuardUntilTs: number = 0;
  private lastControlClickTs: number = 0;

  aboutToAppear(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.seekStepSec = resolvePipSeekStepSec(cfg.doubleTapSeekSec);
    this.showSeekBtns = cfg.inAppPipShowSeekBtns;
    this.showEpisodeBtns = cfg.inAppPipShowEpisodeBtns;
    this.showTimeInfo = cfg.inAppPipShowTimeInfo;
    this.dmHitBridge.setMirror(this.pipDmCtrl.getBridge());
    this.syncDanmakuSettingsFromPrefs(false);
    this.queueStatus = resolvePipQueueStatus(this.payload);
    this.controlsShown = resolveControlsVisibleOnSessionStart({
      showControlsOnAutoPlay: cfg.showControlsOnAutoPlay,
      willAutoPlay: true
    });
    this.syncPositionForOpen();
    this.colorHost.setOnRuntimeError((kind: 'vpe') => {
      this.handleColorPipelineFallback(kind);
    });
    this.colorCapUnsub = subscribeColorCapabilityChange(() => {
      this.syncColorDisplayState();
    });
    this.syncColorDisplayState();
    this.syncKeepScreenOnState(true);
    this.sleepStopUnsub = SleepTimerManager.shared().registerStopHandler('in_app_pip_' + this.keepScreenOnToken, () => {
      if (this.avCtrl !== null) {
        this.avCtrl.pause();
      }
      this.isPlaying = false;
      this.pipDmCtrl.setPlaying(false);
      this.isBuffering = false;
      this.controlsShown = true;
      this.syncKeepScreenOnState(false);
    });
    if (this.heroHidden) {
      this.suppressEnterAnim = true;
      this.heroControlsOpacity = 0;
      this.armHeroRevealGuardTimer();
    }
    InAppPipManager.registerOverlayReclaimHandler((): InAppPipReclaimResult | null => this.reclaimForHostPlayer());
  }

  aboutToDisappear(): void {
    InAppPipManager.registerOverlayReclaimHandler(null);
    if (this.sleepStopUnsub !== null) {
      this.sleepStopUnsub();
      this.sleepStopUnsub = null;
    }
    this.clearHideTimer();
    this.clearHeroRevealGuardTimer();
    this.clearFgPipTimers();
    this.clearManualCloseTimer();
    this.sponsorFadeHost.dispose();
    this.flushExpandTokenGraceNow();
    this.resetSeekFeedbackState();
    this.resetPipDanmakuSession(true);
    this.dmHitBridge.setMirror(null);
    this.pipDmCtrl.dispose();
    this.colorCapUnsub();
    this.colorCapUnsub = () => {};
    this.colorHost.dispose();
    SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
    void this.releasePlayer(true);
  }

  private clearManualCloseTimer(): void {
    if (this.manualCloseTimer >= 0) {
      clearTimeout(this.manualCloseTimer);
      this.manualCloseTimer = -1;
    }
    this.manualClosing = false;
  }

  private clearExpandTokenGraceTimer(): void {
    if (this.expandTokenGraceTimer >= 0) {
      clearTimeout(this.expandTokenGraceTimer);
      this.expandTokenGraceTimer = -1;
    }
  }

  private flushExpandTokenGraceNow(): void {
    this.clearExpandTokenGraceTimer();
    if (this.expandTokenGraceActive) {
      this.expandTokenGraceActive = false;
      SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
      SafeArea.leaveWideGamut(this.wideGamutToken);
    }
  }

  private armExpandTokenGrace(): void {
    this.clearExpandTokenGraceTimer();
    this.expandTokenGraceActive = true;
    this.expandTokenGraceTimer = setTimeout(() => {
      this.expandTokenGraceTimer = -1;
      if (this.expandTokenGraceActive) {
        this.expandTokenGraceActive = false;
        if (this.payload === undefined) {
          SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
          SafeArea.leaveWideGamut(this.wideGamutToken);
        }
      }
    }, 240);
  }

  private clearFgPipTimers(): void {
    if (this.fgPipAutoStopTimer >= 0) {
      clearTimeout(this.fgPipAutoStopTimer);
      this.fgPipAutoStopTimer = -1;
    }
    if (this.fgPipRearmTimer >= 0) {
      clearTimeout(this.fgPipRearmTimer);
      this.fgPipRearmTimer = -1;
    }
  }

  private syncKeepScreenOnState(force: boolean = false): void {
    const wantOn: boolean = pipShouldKeepScreenOn({
      keepScreenOnEnabled: PrefsStore.settings().keepScreenOn,
      hasPayload: this.payload !== undefined,
      appBackgrounded: this.appInBackground,
      systemPipActive: this.systemPipActive,
      expanding: this.expanding,
      isPlaying: this.isPlaying,
      isBuffering: this.isBuffering
    });
    if (wantOn) {
      SafeArea.enterKeepScreenOn(this.keepScreenOnToken, force);
    } else {
      SafeArea.leaveKeepScreenOn(this.keepScreenOnToken, force);
    }
  }

  private onKeepScreenOnDepChange(): void {
    if (this.appInBackground) {
      this.sponsorFadeHost.cancel(true);
      this.clearFgPipTimers();
    } else if (this.payload !== undefined) {
      const pipCfg: AppSettings = PrefsStore.settings();
      refreshSystemAiHdrOnForeground(resolveScopedSdrColorMode(
        pipCfg.sdrFullColorMode,
        pipCfg.sdrFullColorPip && !this.systemPipActive
      ));
    }
    this.syncKeepScreenOnState(false);
    this.pipDmCtrl.setBuffering(this.isBuffering);
  }

  private effectiveSurfaceId(): string {
    return this.colorHost.effectiveSurfaceId(this.surfaceId);
  }

  private syncColorDisplayState(): void {
    const cfg: AppSettings = PrefsStore.settings();
    const rawMode: string = resolveScopedSdrColorMode(
      cfg.sdrFullColorMode,
      this.payload !== undefined && cfg.sdrFullColorPip && !this.systemPipActive
    );
    const outcome: ColorStageSyncOutcome = this.colorHost.syncPlan({
      rawMode: rawMode,
      nativeHdrActive: this.isHdrActive,
      vrActive: false,
      audioOnly: false,
      videoW: this.videoW,
      videoH: this.videoH,
      directSurfaceId: this.surfaceId,
      avCtrl: this.avCtrl,
      teardownStandbyPipOnNonDirect: !this.systemPipActive
    });
    if (outcome.planChanged) {
      this.colorPlan = outcome.plan;
    }
    if (outcome.surfaceKindChanged) {
      this.syncAutoSystemPiP();
    }
    if (this.payload !== undefined && outcome.plan.wantWideGamut && !this.systemPipActive) {
      SafeArea.enterWideGamut(this.wideGamutToken);
    } else {
      SafeArea.leaveWideGamut(this.wideGamutToken);
    }
  }

  private handleColorPipelineFallback(kind: 'vpe'): void {
    this.colorHost.markFailed(kind);
    this.syncColorDisplayState();
  }

  private handleSurfaceAttached(sid: string): void {
    if (sid === '' || this.payload === undefined) {
      return;
    }
    const nextKey: string = this.makePayloadSessionKey(this.payload);
    if (nextKey !== this.activeKey) {
      this.activeKey = nextKey;
      void this.startPlayback(this.payload, true);
    } else if (this.avCtrl !== null) {
      this.avCtrl.updateSurface(sid);
      void this.avCtrl.handleForegroundReturn(sid);
      this.syncAutoSystemPiP();
    }
  }

  private clearHeroRevealGuardTimer(): void {
    if (this.heroRevealGuardTimer >= 0) {
      clearTimeout(this.heroRevealGuardTimer);
      this.heroRevealGuardTimer = -1;
    }
  }

  private armHeroRevealGuardTimer(): void {
    this.clearHeroRevealGuardTimer();
    this.heroRevealGuardTimer = setTimeout(() => {
      this.heroRevealGuardTimer = -1;
      if (this.heroHidden) {
        InAppPipManager.revealFromHero();
      }
    }, Motion.scaleDuration(420, this.animationSpeed, 240));
  }

  private onHeroHiddenChanged(): void {
    if (this.heroHidden) {
      this.suppressEnterAnim = true;
      this.heroControlsOpacity = 0;
      this.armHeroRevealGuardTimer();
      return;
    }
    this.clearHeroRevealGuardTimer();
    if (this.heroControlsOpacity < 1) {
      try {
        this.getUIContext().animateTo(Motion.fadeOpts(110, this.animationSpeed), () => {
          this.heroControlsOpacity = 1;
        });
      } catch (_e) {
        this.heroControlsOpacity = 1;
      }
    }
    this.syncAutoSystemPiP();
  }

  private pipTransition(): TransitionEffect {
    if (this.suppressEnterAnim) {
      return TransitionEffect.IDENTITY;
    }
    // 退场交由显式手动关闭动效控制，展开还原/路由关闭时使用 IDENTITY 即刻卸载旧 XComponent 与双 Tabs 玻璃层，
    // 彻底消除 120ms 离场叠加动画与中段 Surface 销毁引发的播放页还原掉帧
    return Motion.pillFloatEnterOnlyTransition(this.animationSpeed);
  }

  private syncPositionForOpen(): void {
    const savedS: number | undefined = AppStorage.get<number>('inAppPipLastScale');
    this.pipScale = savedS !== undefined && savedS >= 0.85 && savedS <= 1.55 ? savedS : 1.0;
    const rect: HeroRectVp = InAppPipManager.predictTargetRect(
      this.winWidthVp,
      this.winHeightVp,
      this.topInset,
      this.bottomInset,
      this.videoW,
      this.videoH
    );
    this.posX = rect.left;
    this.posY = rect.top;
  }

  private onViewportChanged(): void {
    const sz: InAppPipSize = this.cardSize();
    this.posX = this.clampX(this.posX, sz.w);
    this.posY = this.clampY(this.posY, sz.h);
  }

  private applyVideoDimensions(vw: number, vh: number): void {
    if (!Number.isFinite(vw) || !Number.isFinite(vh) || vw <= 0 || vh <= 0) {
      return;
    }
    const prevRatio: number = this.videoH > 0 ? (this.videoW / this.videoH) : (16 / 9);
    const nextRatio: number = vw / vh;
    this.videoW = vw;
    this.videoH = vh;
    this.syncColorDisplayState();
    if (Math.abs(prevRatio - nextRatio) > 0.02) {
      this.onViewportChanged();
    }
  }

  private scheduleForegroundPipAutoStop(): void {
    if (this.fgPipAutoStopTimer >= 0) {
      clearTimeout(this.fgPipAutoStopTimer);
    }
    const seq: number = this.playSeq;
    this.fgPipAutoStopTimer = setTimeout(() => {
      this.fgPipAutoStopTimer = -1;
      void this.executeForegroundPipAutoStop(seq);
    }, SYSTEM_PIP_FG_AUTO_STOP_DELAY_MS);
  }

  private async executeForegroundPipAutoStop(seq: number): Promise<void> {
    const ctrl: AvPlayerController | null = this.avCtrl;
    if (seq !== this.playSeq || ctrl === null || !shouldExecuteScheduledForegroundPipStop({
      hostAlive: this.payload !== undefined && !this.expanding,
      appInBackground: this.appInBackground || AvPlayerController.isAppInBackground(),
      pipActive: ctrl.isPipActive(),
      pipRestoring: ctrl.isPipRestoring(),
      pipStopping: ctrl.isPipStopping(),
      lifecycleState: ctrl.getPipLifecycleState()
    })) {
      return;
    }
    await ctrl.stopPiP('inapp_fg_return');
    this.pipDmCtrl.onPipStopped();
    if (seq !== this.playSeq || this.avCtrl !== ctrl || this.payload === undefined ||
      this.expanding || this.appInBackground || AvPlayerController.isAppInBackground()) {
      return;
    }
    this.systemPipActive = false;
    this.pendingFgReturnAfterPipStop = false;
    this.colorHost.setPausedIfActive(false);
    let liveSid: string = this.effectiveSurfaceId();
    if (this.colorHost.isDirect()) {
      try {
        const queried: string = this.xController.getXComponentSurfaceId();
        if (queried !== '') {
          liveSid = queried;
          this.surfaceId = queried;
        }
      } catch (_se) {
      }
    }
    if (liveSid !== '') {
      ctrl.updateSurface(liveSid, true);
    }
    this.syncColorDisplayState();
    if (this.colorHost.wantWideGamut()) {
      SafeArea.enterWideGamut(this.wideGamutToken);
    }
    const effectivePlaying: boolean = ctrl.isEffectiveUiPlaying();
    this.isPlaying = effectivePlaying;
    if (!effectivePlaying) {
      this.isBuffering = false;
    }
    const freshPos: number = ctrl.getBestResumePosMs();
    if (freshPos >= 0) {
      this.currentMs = freshPos;
    }
    ctrl.reconcileUiStateNow();
    void ctrl.handleForegroundReturn(liveSid);
    SafeArea.scheduleSettledInsetsRefresh();
    this.syncKeepScreenOnState(true);
    if (this.fgPipRearmTimer >= 0) {
      clearTimeout(this.fgPipRearmTimer);
    }
    this.fgPipRearmTimer = setTimeout(() => {
      this.fgPipRearmTimer = -1;
      if (seq === this.playSeq && this.avCtrl === ctrl && this.payload !== undefined &&
        !this.expanding && !this.appInBackground && !AvPlayerController.isAppInBackground()) {
        this.syncAutoSystemPiP();
      }
    }, SYSTEM_PIP_REARM_AFTER_FG_STOP_DELAY_MS);
  }

  private onAppForegroundResume(): void {
    if (this.payload === undefined || this.avCtrl === null) {
      return;
    }
    const fgPipAction: SystemPipForegroundAction = resolveSystemPipForegroundAction({
      hostAlive: !this.expanding,
      appInBackground: AvPlayerController.isAppInBackground(),
      pipActive: this.avCtrl.isPipActive(),
      pipRestoring: this.avCtrl.isPipRestoring(),
      pipStopping: this.avCtrl.isPipStopping(),
      lifecycleState: this.avCtrl.getPipLifecycleState()
    });
    if (fgPipAction === 'defer_until_pip_settled') {
      this.clearFgPipTimers();
      this.systemPipActive = false;
      this.pendingFgReturnAfterPipStop = true;
      return;
    }
    if (fgPipAction === 'schedule_auto_stop') {
      this.systemPipActive = true;
      this.scheduleForegroundPipAutoStop();
      return;
    }
    this.clearFgPipTimers();
    this.pendingFgReturnAfterPipStop = false;
    this.systemPipActive = false;
    this.colorHost.setPausedIfActive(false);
    let liveSid: string = this.effectiveSurfaceId();
    if (this.colorHost.isDirect()) {
      try {
        const queried: string = this.xController.getXComponentSurfaceId();
        if (queried !== '') {
          liveSid = queried;
          this.surfaceId = queried;
        }
      } catch (_se) {
      }
    }
    if (this.colorHost.wantWideGamut()) {
      SafeArea.enterWideGamut(this.wideGamutToken);
    }
    const effectivePlaying: boolean = this.avCtrl.isEffectiveUiPlaying();
    this.isPlaying = effectivePlaying;
    if (!effectivePlaying) {
      this.isBuffering = false;
    }
    const freshPos: number = this.avCtrl.getBestResumePosMs();
    if (freshPos >= 0) {
      this.currentMs = freshPos;
    }
    this.avCtrl.reconcileUiStateNow();
    void this.avCtrl.handleForegroundReturn(liveSid);
    this.syncAutoSystemPiP();
    this.syncKeepScreenOnState(true);
  }

  private resolvePipHdrBoost(controllerHdr: boolean, ctrl: AvPlayerController | null): boolean {
    if (this.payload !== undefined && this.payload.isLive === true) {
      return controllerHdr;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const bundle: PlayStreamBundle | null = ctrl !== null ? ctrl.getActiveStreamBundle() : this.handoffBundle;
    const bundleCanDv: boolean = bundle === null || canBundlePlayDolbyVision(
      bundle,
      SafeArea.isDisplayDolbyVisionSupported(),
      cfg.dolbyVisionMode
    );
    const reqQn: number = this.payload !== undefined ? this.payload.quality : 0;
    return resolveNativeHdrBoostActive({
      controllerHdrActive: controllerHdr,
      activeQualityId: ctrl !== null ? ctrl.getActiveQualityId() : 0,
      requestedQualityId: reqQn,
      bundleCanPlayDolbyVision: bundleCanDv,
      hdrPlayEnabled: cfg.hdrPlayEnabled
    });
  }

  private onSettingsRev(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.seekStepSec = resolvePipSeekStepSec(cfg.doubleTapSeekSec);
    this.showSeekBtns = cfg.inAppPipShowSeekBtns;
    this.showEpisodeBtns = cfg.inAppPipShowEpisodeBtns;
    this.showTimeInfo = cfg.inAppPipShowTimeInfo;
    this.colorHost.resetFailures();
    this.isHdrActive = this.resolvePipHdrBoost(this.avCtrl !== null && this.avCtrl.isHdrActive(), this.avCtrl);
    this.syncColorDisplayState();
    this.syncAutoSystemPiP();
    this.syncKeepScreenOnState(true);
    this.avCtrl?.syncLiveAudioBoostFromPrefs();
    this.syncPipSponsorSegmentsOnSettingsChange(cfg);
  }

  private syncPipSponsorSegmentsOnSettingsChange(cfg: AppSettings): void {
    const p: InAppPipPayload | undefined = this.payload;
    if (!cfg.sponsorBlockOn || p === undefined || p.isLive === true || p.bvid === '') {
      this.sponsorSegs = [];
      this.sponsorLoadedSig = '';
      return;
    }
    const sig: string = p.bvid + '|' + p.cid + '|' + playerBuildSponsorConfigSig(cfg);
    if (sig === this.sponsorLoadedSig) {
      return;
    }
    this.sponsorLoadedSig = sig;
    const seq: number = this.playSeq;
    void SponsorBlockApi.fetchSegments(p.bvid, p.cid, cfg.sponsorActions, cfg.sponsorBlockServer).then((segs: SponsorSegment[]) => {
      if (seq === this.playSeq) {
        this.sponsorSegs = segs;
      }
    });
  }

  private visiblePipSponsorBarSegments(): SponsorBarRenderSegment[] {
    if (this.payload === undefined || this.payload.isLive === true || this.durationMs <= 0 || this.sponsorSegs.length === 0) {
      return [];
    }
    const cfg: AppSettings = this.playbackRev >= 0 ? PrefsStore.settings() : PrefsStore.settings();
    return buildSponsorBarSegments(
      this.sponsorSegs,
      this.durationMs,
      cfg.sponsorActions,
      this.sponsorShowBarSegments,
      cfg.sponsorBlockOn
    );
  }

  private onDanmakuSettingsRev(): void {
    this.syncDanmakuSettingsFromPrefs(true);
  }

  private shouldEnablePipDanmakuNow(p: InAppPipPayload | undefined): boolean {
    if (p === undefined) {
      return false;
    }
    return shouldEnablePipDanmaku({
      danmakuOn: this.danmakuOn,
      pipHideDanmaku: this.pipHideDanmaku,
      audioOnlyMode: false,
      isLive: p.isLive === true
    });
  }

  private shouldShowInAppPipDanmakuOverlay(): boolean {
    return !this.systemPipActive && !this.heroHidden && this.shouldEnablePipDanmakuNow(this.payload);
  }

  private syncPipDanmakuControllerState(): void {
    const p: InAppPipPayload | undefined = this.payload;
    const isLive: boolean = p !== undefined && p.isLive === true;
    const enabled: boolean = this.shouldEnablePipDanmakuNow(p);
    this.pipDmCtrl.configure(isLive, enabled, this.isPlaying, this.dmPrefs, this.isBuffering);
  }

  private resolveSystemPipCustomUi(): SystemPipDanmakuController | null {
    this.syncPipDanmakuControllerState();
    return this.shouldEnablePipDanmakuNow(this.payload) ? this.pipDmCtrl : null;
  }

  private disconnectPipLiveWs(): void {
    if (this.liveWs !== null) {
      try {
        this.liveWs.disconnect();
      } catch (_de) {
      }
      this.liveWs = null;
    }
    this.liveWsRoomId = 0;
  }

  private resetPipDanmakuSession(clearBridge: boolean = true): void {
    this.disconnectPipLiveWs();
    this.danmakus = [];
    this.loadedDmSegments.clear();
    this.loadingDmSegments.clear();
    this.dmSegFailAt.clear();
    this.dmBoundCid = 0;
    if (clearBridge) {
      this.dmHitBridge.clearLive();
      this.dmHitBridge.setItems([]);
    }
  }

  private syncDanmakuSettingsFromPrefs(resyncActive: boolean): void {
    const cfg: AppSettings = PrefsStore.settings();
    if (this.danmakuOn !== cfg.danmakuOn) {
      this.danmakuOn = cfg.danmakuOn;
    }
    if (this.pipHideDanmaku !== cfg.pipHideDanmaku) {
      this.pipHideDanmaku = cfg.pipHideDanmaku;
    }
    const nextPrefs: DanmakuPrefsSnapshot = danmakuPrefsFromSettings(cfg);
    if (!danmakuPrefsEqual(this.dmPrefs, nextPrefs)) {
      this.dmPrefs = nextPrefs;
    }
    this.syncPipDanmakuControllerState();
    if (!resyncActive) {
      return;
    }
    if (this.payload !== undefined) {
      this.syncPipDanmakuForPayload(this.payload, this.playSeq);
      this.syncAutoSystemPiP();
    }
  }

  private syncPipDanmakuForPayload(p: InAppPipPayload, seq: number): void {
    this.syncPipDanmakuControllerState();
    if (!this.shouldEnablePipDanmakuNow(p)) {
      this.resetPipDanmakuSession(true);
      return;
    }
    if (p.isLive === true) {
      const rid: number = p.roomId ?? 0;
      if (rid <= 0) {
        this.disconnectPipLiveWs();
        return;
      }
      if (this.liveWs !== null && this.liveWsRoomId === rid) {
        return;
      }
      this.disconnectPipLiveWs();
      this.dmHitBridge.clearLive();
      this.liveWsRoomId = rid;
      const ws: LiveWsClient = new LiveWsClient({
        onDanmaku: (msg: LiveDanmakuMsg) => {
          if (seq !== this.playSeq || !this.shouldEnablePipDanmakuNow(this.payload)) {
            return;
          }
          if (isLiveDanmakuBlocked(msg, this.dmPrefs.blockedWords, this.dmPrefs.blockedHashes)) {
            return;
          }
          this.dmHitBridge.pushLive(buildLiveWsOverlayDanmakuItem(msg));
        },
        onSuperChat: () => {},
        onPopularity: () => {}
      });
      this.liveWs = ws;
      void ws.connect(rid);
      return;
    }
    this.disconnectPipLiveWs();
    if (p.cid <= 0) {
      return;
    }
    if (this.dmBoundCid !== p.cid) {
      this.danmakus = [];
      this.loadedDmSegments.clear();
      this.loadingDmSegments.clear();
      this.dmSegFailAt.clear();
      this.dmBoundCid = p.cid;
      this.dmHitBridge.setItems([]);
      const mediaKey: string = InAppPipManager.makeMediaKey(p.bvid, p.cid, 0, p.epId ?? 0);
      const snap: PlayerPipSessionSnapshot | null = PlayerPipSessionStore.peekSnapshot(mediaKey);
      if (snap !== null && snap.cid === p.cid && snap.danmakus.length > 0) {
        this.danmakus = snap.danmakus.slice();
        for (let i = 0; i < snap.loadedDmSegments.length; i++) {
          this.loadedDmSegments.add(snap.loadedDmSegments[i]);
        }
        this.dmHitBridge.setItems(this.danmakus);
      }
    }
    const speed: number = this.avCtrl !== null ? this.avCtrl.getCurrentSpeed() : 1.0;
    this.dmHitBridge.setPlaybackSpeed(speed);
    const curMs: number = Math.max(0, this.currentMs > 0 ? this.currentMs : p.startMs);
    this.dmHitBridge.setTimeMs(curMs);
    this.ensurePipDanmakuForMs(p.cid, p.aid, curMs, seq, true);
  }

  private ensurePipDanmakuForMs(
    cid: number,
    aid: number,
    ms: number,
    seq: number,
    preloadNext: boolean
  ): void {
    if (cid <= 0 || cid !== this.dmBoundCid || seq !== this.playSeq) {
      return;
    }
    const safeMs: number = Math.max(0, Number.isFinite(ms) ? ms : 0);
    const curSeg: number = Math.floor(safeMs / 360000) + 1;
    if (!this.loadedDmSegments.has(curSeg) && !this.loadingDmSegments.has(curSeg)) {
      void this.loadPipDanmakuSegment(cid, aid, curSeg, seq);
    }
    if (preloadNext) {
      const offsetInSegMs: number = safeMs % 360000;
      const nextSegStartMs: number = curSeg * 360000;
      const hasNextSeg: boolean = this.durationMs <= 0 || nextSegStartMs < this.durationMs;
      if (offsetInSegMs >= 270000 && hasNextSeg) {
        const nextSeg: number = curSeg + 1;
        if (!this.loadedDmSegments.has(nextSeg) && !this.loadingDmSegments.has(nextSeg)) {
          void this.loadPipDanmakuSegment(cid, aid, nextSeg, seq);
        }
      }
    }
  }

  private async loadPipDanmakuSegment(
    cid: number,
    aid: number,
    segIdx: number,
    seq: number
  ): Promise<void> {
    if (cid <= 0 || segIdx <= 0 || cid !== this.dmBoundCid || seq !== this.playSeq) {
      return;
    }
    if (this.loadedDmSegments.has(segIdx) || this.loadingDmSegments.has(segIdx)) {
      return;
    }
    const lastFailAt: number | undefined = this.dmSegFailAt.get(segIdx);
    if (lastFailAt !== undefined && (Date.now() - lastFailAt) < 4000) {
      return;
    }
    this.loadingDmSegments.add(segIdx);
    let res: DanmakuSegmentResult = { ok: false, items: [], statusCode: 0 };
    try {
      res = await BiliDanmakuApi.fetchSegmentResult(
        cid,
        segIdx,
        aid,
        () => seq !== this.playSeq || cid !== this.dmBoundCid
      );
    } finally {
      if (cid === this.dmBoundCid) {
        this.loadingDmSegments.delete(segIdx);
      }
    }
    if (seq !== this.playSeq || cid !== this.dmBoundCid || !this.shouldEnablePipDanmakuNow(this.payload)) {
      return;
    }
    if (!res.ok) {
      this.dmSegFailAt.set(segIdx, Date.now());
      return;
    }
    this.dmSegFailAt.delete(segIdx);
    this.loadedDmSegments.add(segIdx);
    if (res.items.length > 0) {
      const merged: DanmakuItem[] = playerMergeDanmakuItems(this.danmakus, res.items);
      this.danmakus = merged;
      this.dmHitBridge.setItems(merged);
    }
  }

  private bindAvPipStateListener(ctrl: AvPlayerController, seq: number): void {
    ctrl.setPipVisibilityListener((visible: boolean) => {
      if (seq === this.playSeq && this.avCtrl === ctrl) {
        this.pipDmCtrl.setPipVisible(visible);
      }
    });
    ctrl.setPipStateListener((active: boolean, _reason: string) => {
      if (seq !== this.playSeq || this.avCtrl !== ctrl) {
        return;
      }
      this.systemPipActive = active;
      this.syncColorDisplayState();
      if (active) {
        this.syncPipDanmakuControllerState();
        this.pipDmCtrl.setPipVisible(true);
        if (this.payload !== undefined && this.shouldEnablePipDanmakuNow(this.payload)) {
          this.syncPipDanmakuForPayload(this.payload, seq);
        }
        this.pendingFgReturnAfterPipStop = false;
        this.clearHideTimer();
      } else {
        this.clearFgPipTimers();
        const pipSettled: boolean = !ctrl.hasLiveOrTransitioningPiP();
        if (pipSettled) {
          this.pipDmCtrl.onPipStopped();
          SafeArea.scheduleSettledInsetsRefresh();
          if (this.pendingFgReturnAfterPipStop) {
            this.pendingFgReturnAfterPipStop = false;
            this.colorHost.setPausedIfActive(false);
            let liveSid: string = this.effectiveSurfaceId();
            if (this.colorHost.isDirect()) {
              try {
                const queried: string = this.xController.getXComponentSurfaceId();
                if (queried !== '') {
                  liveSid = queried;
                  this.surfaceId = queried;
                }
              } catch (_se) {
              }
            }
            if (this.colorHost.wantWideGamut()) {
              SafeArea.enterWideGamut(this.wideGamutToken);
            }
            void ctrl.handleForegroundReturn(liveSid);
          }
          if (this.payload !== undefined && !this.expanding) {
            this.syncAutoSystemPiP();
          }
        }
      }
    });
  }

  private shouldArmAutoSystemPiP(): boolean {
    const cfg: AppSettings = PrefsStore.settings();
    return cfg.autoSystemPipOnBackground &&
      this.payload !== undefined &&
      !this.expanding &&
      this.avCtrl !== null &&
      !this.avCtrl.isDisposed() &&
      this.colorHost.isDirect() &&
      this.surfaceId !== '' &&
      this.isPlaying;
  }

  private syncAutoSystemPiP(): void {
    if (this.avCtrl === null || this.avCtrl.isDisposed()) {
      return;
    }
    if (this.systemPipActive || this.avCtrl.isPipRestoring() || this.avCtrl.hasLiveOrTransitioningPiP()) {
      return;
    }
    const enable: boolean = this.shouldArmAutoSystemPiP();
    const customUi: SystemPipDanmakuController | null = enable ? this.resolveSystemPipCustomUi() : null;
    void this.avCtrl.setAutoPiPEnabled(enable, enable ? this.xController : null, '', customUi);
  }

  private cardSize(): InAppPipSize {
    return InAppPipManager.computeCardSize(this.winWidthVp, this.winHeightVp, this.pipScale, this.videoW, this.videoH);
  }

  private cardWidth(): number {
    return this.cardSize().w;
  }

  private cardHeight(): number {
    return this.cardSize().h;
  }

  private renderVideoBox(): VideoRenderBox {
    const sz: InAppPipSize = this.cardSize();
    return computeVideoRenderBox(sz.w, sz.h, this.videoW, this.videoH, 'fit');
  }

  private clampX(x: number, w: number): number {
    return Math.max(8, Math.min(Math.max(8, this.winWidthVp - w - 8), x));
  }

  private clampY(y: number, h: number): number {
    return Math.max(this.topInset + 8, Math.min(Math.max(this.topInset + 8, this.winHeightVp - h - this.bottomInset - 12), y));
  }

  private clearHideTimer(): void {
    if (this.hideTimer >= 0) {
      clearTimeout(this.hideTimer);
      this.hideTimer = -1;
    }
  }

  private clearSeekFeedbackTimer(): void {
    if (this.seekFeedbackTimer >= 0) {
      clearTimeout(this.seekFeedbackTimer);
      this.seekFeedbackTimer = -1;
    }
  }

  private resetSeekFeedbackState(): void {
    this.clearSeekFeedbackTimer();
    this.seekAccumDeltaSec = 0;
    this.seekPendingTargetMs = -1;
    this.seekGuardUntilTs = 0;
    this.seekFeedbackLabel = '';
  }

  private markControlInteraction(): void {
    this.lastControlClickTs = Date.now();
  }

  private makePayloadSessionKey(p: InAppPipPayload): string {
    return p.bvid + '_' + String(p.cid) + '_' + String(p.epId ?? 0) + '_' + String(p.roomId ?? 0) + '_' + String(this.rev);
  }

  private controlLayout(): InAppPipControlLayout {
    const sz: InAppPipSize = this.cardSize();
    return computePipControlLayout(
      sz.w,
      sz.h,
      this.payload !== undefined && this.payload.isLive === true,
      this.showSeekBtns,
      this.showEpisodeBtns,
      this.showTimeInfo
    );
  }

  private scheduleHideControls(): void {
    this.clearHideTimer();
    const delayMs: number = PrefsStore.settings().extendControlsDuration ? 5000 : 3200;
    this.hideTimer = setTimeout(() => {
      this.hideTimer = -1;
      if (this.isPlaying) {
        this.controlsShown = false;
      }
    }, delayMs);
  }

  private recordCompletedProgress(p: InAppPipPayload | undefined): void {
    if (p === undefined || p.isLive === true || p.bvid === '' || PrefsStore.settings().incognitoMode) {
      return;
    }
    const durSec: number = this.durationMs > 0
      ? Math.max(1, Math.round(this.durationMs / 1000))
      : (p.duration > 0 ? Math.floor(p.duration) : Math.max(1, Math.round(this.currentMs / 1000)));
    WatchProgressSync.recordLocalProgress(p.bvid, p.cid, durSec, durSec, true, p.epId ?? 0);
    AppStorage.setOrCreate('mineAssetsTick', Date.now());
    AppStorage.setOrCreate('mineHistoryTick', Date.now());
    void BiliVideoApi.reportHeartbeat(p.bvid, p.cid, -1, durSec).then(() => {
      AppStorage.setOrCreate('mineHistoryTick', Date.now());
    });
  }

  private persistCurrentProgress(p: InAppPipPayload | undefined): void {
    if (p === undefined || p.isLive === true || p.bvid === '' || PrefsStore.settings().incognitoMode) {
      return;
    }
    const livePos: number = this.avCtrl !== null ? this.avCtrl.getCurrentPosMs() : 0;
    const saveMs: number = Math.max(this.currentMs, livePos);
    const durSec: number = this.durationMs > 0
      ? Math.floor(this.durationMs / 1000)
      : (p.duration > 0 ? Math.floor(p.duration) : 0);
    if (saveMs > 2000) {
      WatchProgressSync.recordLocalProgress(p.bvid, p.cid, saveMs / 1000, durSec, false, p.epId ?? 0);
      AppStorage.setOrCreate('mineAssetsTick', Date.now());
      AppStorage.setOrCreate('mineHistoryTick', Date.now());
      const reportSec: number = isWatchProgressCompleted(saveMs / 1000, durSec, false) ? -1 : (saveMs / 1000);
      void BiliVideoApi.reportHeartbeat(p.bvid, p.cid, reportSec, durSec).then(() => {
        AppStorage.setOrCreate('mineHistoryTick', Date.now());
      });
    }
  }

  private handleRelativeSeek(deltaMs: number, fromUserTap: boolean = false): void {
    if (this.payload === undefined || this.payload.isLive === true || this.avCtrl === null) {
      return;
    }
    if (!Number.isFinite(deltaMs) || deltaMs === 0) {
      return;
    }
    this.sponsorFadeHost.cancel(false);
    if (fromUserTap) {
      this.markControlInteraction();
      Haptics.tick();
    }
    const livePos: number = this.avCtrl.getCurrentPosMs();
    const baseMs: number = this.seekPendingTargetMs >= 0
      ? this.seekPendingTargetMs
      : (livePos > 0 ? livePos : this.currentMs);
    const liveDur: number = this.avCtrl.getCurrentDurationMs();
    const maxDurMs: number = Math.max(this.durationMs, liveDur);
    const targetMs: number = computePipSeekTargetMs(baseMs, maxDurMs, deltaMs);
    const stepSec: number = Math.round(deltaMs / 1000);
    if ((this.seekAccumDeltaSec > 0 && stepSec < 0) || (this.seekAccumDeltaSec < 0 && stepSec > 0)) {
      this.seekAccumDeltaSec = stepSec;
    } else {
      this.seekAccumDeltaSec += stepSec;
    }
    this.seekPendingTargetMs = targetMs;
    this.seekGuardUntilTs = Date.now() + 450;
    this.currentMs = targetMs;
    this.dmHitBridge.setTimeMs(targetMs);
    this.danmakuSeekRev += 1;
    this.pipDmCtrl.notifySeek(targetMs);
    if (this.payload !== undefined && this.shouldEnablePipDanmakuNow(this.payload)) {
      this.ensurePipDanmakuForMs(this.payload.cid, this.payload.aid, targetMs, this.playSeq, true);
    }
    this.seekFeedbackLabel = formatPipSeekDeltaLabel(this.seekAccumDeltaSec);
    this.avCtrl.seekTo(targetMs);
    this.avCtrl.syncExternalSeekPosition(targetMs);
    this.clearSeekFeedbackTimer();
    this.seekFeedbackTimer = setTimeout(() => {
      this.seekFeedbackTimer = -1;
      this.seekAccumDeltaSec = 0;
      this.seekPendingTargetMs = -1;
      this.seekGuardUntilTs = 0;
      this.seekFeedbackLabel = '';
    }, 1300);
    if (this.controlsShown) {
      this.scheduleHideControls();
    }
  }

  private applySwitchedPayload(nextPayload: InAppPipPayload, toastText: string): void {
    if (this.avCtrl !== null) {
      this.avCtrl.abortCurrentLoad();
      if (PrefsStore.settings().speedResetPerVideo && this.avCtrl.getCurrentSpeed() !== 1.0) {
        this.avCtrl.setSpeed(1.0);
      }
    }
    const prevPayload: InAppPipPayload | undefined = this.payload;
    if (prevPayload !== undefined) {
      const prevKey: string = InAppPipManager.makeMediaKey(prevPayload.bvid, prevPayload.cid, prevPayload.roomId ?? 0, prevPayload.epId ?? 0);
      const nextKey: string = InAppPipManager.makeMediaKey(nextPayload.bvid, nextPayload.cid, nextPayload.roomId ?? 0, nextPayload.epId ?? 0);
      if (prevKey !== nextKey) {
        PlayerPipSessionStore.clearSnapshot(prevKey);
      }
    }
    this.resetSeekFeedbackState();
    this.colorHost.resetFailures();
    if (nextPayload.videoWidth !== undefined && nextPayload.videoWidth > 0 &&
      nextPayload.videoHeight !== undefined && nextPayload.videoHeight > 0) {
      this.applyVideoDimensions(nextPayload.videoWidth, nextPayload.videoHeight);
    }
    nextPayload.coverHostStackIndex = undefined;
    nextPayload.coverHostMediaKey = undefined;
    InAppPipManager.updatePayloadInPlace(nextPayload);
    this.queueStatus = resolvePipQueueStatus(nextPayload);
    this.activeKey = this.makePayloadSessionKey(nextPayload);
    this.currentMs = nextPayload.startMs;
    this.durationMs = nextPayload.duration > 0 ? nextPayload.duration * 1000 : 0;
    this.isBuffering = true;
    const nextPipCtrlVisible: boolean = resolveControlsVisibleOnSessionStart({
      showControlsOnAutoPlay: PrefsStore.settings().showControlsOnAutoPlay,
      willAutoPlay: true
    });
    this.controlsShown = nextPipCtrlVisible;
    this.syncColorDisplayState();
    if (toastText !== '') {
      Toast.playerInfo(toastText);
    }
    if (nextPipCtrlVisible) {
      this.scheduleHideControls();
    } else {
      this.clearHideTimer();
    }
    if (this.effectiveSurfaceId() !== '') {
      void this.startPlayback(nextPayload, false);
    }
  }

  private handleSwitchEpisode(direction: number, fromUserTap: boolean = false): void {
    if (this.expanding || this.payload === undefined || this.payload.isLive === true) {
      return;
    }
    if (fromUserTap) {
      this.markControlInteraction();
    }
    const res: PipSwitchResult = resolvePipEpisodeSwitch(this.payload, direction);
    if (!res.switched || res.nextPayload === null) {
      if (fromUserTap) {
        Haptics.soft();
      }
      if (res.toastText !== '') {
        Toast.playerInfo(res.toastText);
      }
      if (this.controlsShown) {
        this.scheduleHideControls();
      }
      return;
    }
    if (fromUserTap) {
      Haptics.tick();
    }
    this.persistCurrentProgress(this.payload);
    this.applySwitchedPayload(res.nextPayload, res.toastText);
  }

  private onPayloadChanged(): void {
    const p: InAppPipPayload | undefined = this.payload;
    if (p === undefined) {
      this.clearManualCloseTimer();
      this.sponsorFadeHost.cancel(false);
      this.activeKey = '';
      this.surfaceId = '';
      this.colorPlan = this.colorHost.detach(true);
      this.clearHideTimer();
      this.clearHeroRevealGuardTimer();
      this.clearFgPipTimers();
      this.resetSeekFeedbackState();
      this.resetPipDanmakuSession(true);
      this.pipDmCtrl.onPipStopped();
      this.queueStatus = resolvePipQueueStatus(undefined);
      this.suppressEnterAnim = false;
      this.heroControlsOpacity = 1;
      this.closeFadeOpacity = 1;
      this.closeFadeScale = 1;
      if (!this.expandTokenGraceActive) {
        SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
      }
      void this.releasePlayer(true);
      return;
    }
    this.clearManualCloseTimer();
    this.clearExpandTokenGraceTimer();
    this.expandTokenGraceActive = false;
    this.closeFadeOpacity = 1;
    this.closeFadeScale = 1;
    this.colorHost.resetFailures();
    const cfg: AppSettings = PrefsStore.settings();
    this.seekStepSec = resolvePipSeekStepSec(cfg.doubleTapSeekSec);
    this.showSeekBtns = cfg.inAppPipShowSeekBtns;
    this.showEpisodeBtns = cfg.inAppPipShowEpisodeBtns;
    this.showTimeInfo = cfg.inAppPipShowTimeInfo;
    this.queueStatus = resolvePipQueueStatus(p);
    this.resetSeekFeedbackState();
    if (p.videoWidth !== undefined && p.videoWidth > 0 && p.videoHeight !== undefined && p.videoHeight > 0) {
      this.videoW = p.videoWidth;
      this.videoH = p.videoHeight;
    } else {
      this.videoW = 16;
      this.videoH = 9;
    }
    const hideForHero: boolean = this.heroHidden || AppStorage.get<boolean>('inAppPipHeroHidden') === true;
    if (hideForHero) {
      this.suppressEnterAnim = true;
      this.heroControlsOpacity = 0;
      this.armHeroRevealGuardTimer();
    } else {
      this.clearHeroRevealGuardTimer();
      this.suppressEnterAnim = false;
      this.heroControlsOpacity = 1;
    }
    if (this.activeKey === '') {
      this.syncPositionForOpen();
      this.controlsShown = resolveControlsVisibleOnSessionStart({
        showControlsOnAutoPlay: cfg.showControlsOnAutoPlay,
        willAutoPlay: true
      });
      if (!this.controlsShown) {
        this.clearHideTimer();
      }
    } else {
      this.onViewportChanged();
    }
    this.syncColorDisplayState();
    this.syncKeepScreenOnState(true);
    const nextKey: string = this.makePayloadSessionKey(p);
    if (nextKey !== this.activeKey && this.effectiveSurfaceId() !== '') {
      this.activeKey = nextKey;
      void this.startPlayback(p);
    }
  }

  private async releasePlayer(invalidateSeq: boolean = true): Promise<void> {
    this.sponsorFadeHost.cancel(false);
    this.clearFgPipTimers();
    if (invalidateSeq) {
      this.playSeq += 1;
    }
    if (this.avCtrl !== null) {
      const old: AvPlayerController = this.avCtrl;
      this.avCtrl = null;
      old.setPipStateListener(null);
      old.setPipVisibilityListener(null);
      old.silenceAndPauseNow(true);
      await old.release();
    }
    this.pipDmCtrl.onPipStopped();
    this.pipDmCtrl.setPlaying(false);
    this.handoffBundle = null;
    this.isPlaying = false;
    this.isBuffering = false;
    this.isHdrActive = false;
    this.systemPipActive = false;
    if (!this.expandTokenGraceActive) {
      SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
    }
    if (invalidateSeq) {
      this.colorPlan = this.colorHost.detach(true);
      if (!this.expandTokenGraceActive) {
        SafeArea.leaveWideGamut(this.wideGamutToken);
      }
    } else if (!this.colorHost.wantWideGamut() && !this.expandTokenGraceActive) {
      SafeArea.leaveWideGamut(this.wideGamutToken);
    }
  }

  private buildPipCallbacks(seq: number, isLive: boolean): PlayerCallbacks {
    const cbs: PlayerCallbacks = {
      onStateChange: (st: string) => {
        if (seq !== this.playSeq) {
          return;
        }
        const nextPlaying: boolean = st === 'playing';
        this.isPlaying = nextPlaying;
        this.pipDmCtrl.setPlaying(nextPlaying);
        if (nextPlaying) {
          this.isBuffering = false;
          if (this.controlsShown) {
            this.scheduleHideControls();
          }
        }
        this.syncAutoSystemPiP();
      },
      onSeekDone: (landedMs: number) => {
        if (seq === this.playSeq) {
          this.sponsorFadeHost.notifySeekLanded(landedMs);
        }
      },
      onTimeUpdate: (ms: number) => {
        if (seq !== this.playSeq) {
          return;
        }
        if (Date.now() < this.seekGuardUntilTs && this.seekPendingTargetMs >= 0 &&
          Math.abs(ms - this.seekPendingTargetMs) > 2500) {
          return;
        }
        if (this.seekPendingTargetMs >= 0 && Math.abs(ms - this.seekPendingTargetMs) <= 2500) {
          this.seekGuardUntilTs = 0;
        }
        if (AvPlayerController.isAppInBackground()) {
          const pNow: InAppPipPayload | undefined = this.payload;
          if (pNow !== undefined && shouldSyncDanmakuClockInBackground({
            systemPipLive: this.systemPipActive || (this.avCtrl !== null && this.avCtrl.hasLiveOrTransitioningPiP()),
            danmakuOn: this.danmakuOn,
            pipHideDanmaku: this.pipHideDanmaku,
            audioOnlyMode: false,
            isLive: isLive
          })) {
            this.dmHitBridge.setTimeMs(ms);
            this.ensurePipDanmakuForMs(pNow.cid, pNow.aid, ms, seq, true);
          }
          this.checkSponsorSkip(ms);
          return;
        }
        this.currentMs = ms;
        this.sponsorFadeHost.notifyTimeProgress(ms);
        if (!isLive && this.payload !== undefined && this.shouldEnablePipDanmakuNow(this.payload)) {
          this.dmHitBridge.setTimeMs(ms);
          this.ensurePipDanmakuForMs(this.payload.cid, this.payload.aid, ms, seq, true);
        }
        this.checkSponsorSkip(ms);
      },
      onDuration: (durMs: number) => {
        if (seq !== this.playSeq) {
          return;
        }
        if (durMs > 0) {
          this.durationMs = durMs;
        }
      },
      onBuffering: (b: boolean) => {
        if (seq !== this.playSeq) {
          return;
        }
        this.isBuffering = b;
      },
      onCompleted: () => {
        if (seq !== this.playSeq) {
          return;
        }
        this.recordCompletedProgress(this.payload);
        if (SleepTimerManager.shared().consumeAfterCurrentStop(this.payload !== undefined && this.payload.isLive === true, false)) {
          this.isPlaying = false;
          this.pipDmCtrl.setPlaying(false);
          this.isBuffering = false;
          this.controlsShown = true;
          this.syncKeepScreenOnState(false);
          this.syncAutoSystemPiP();
          return;
        }
        const dec: PipAutoCompleteDecision = resolvePipAutoComplete(this.payload, PrefsStore.settings().autoPlayNext);
        if (dec.action === 'replay' && this.avCtrl !== null) {
          this.currentMs = 0;
          this.dmHitBridge.setTimeMs(0);
          this.danmakuSeekRev += 1;
          this.pipDmCtrl.notifySeek(0);
          this.avCtrl.seekTo(0);
          this.avCtrl.play();
          return;
        }
        if (dec.action === 'switch' && dec.nextPayload !== null) {
          this.applySwitchedPayload(dec.nextPayload, dec.toastText);
          return;
        }
        if (dec.toastText !== '') {
          Toast.playerInfo(dec.toastText);
        }
        this.isPlaying = false;
        this.isBuffering = false;
        this.pipDmCtrl.setPlaying(false);
        this.controlsShown = true;
        this.syncAutoSystemPiP();
      },
      onError: () => {
        if (seq !== this.playSeq) {
          return;
        }
        this.sponsorFadeHost.cancel(false);
        this.isBuffering = false;
        this.controlsShown = true;
      },
      onVideoSize: (w: number, h: number) => {
        if (seq !== this.playSeq) {
          return;
        }
        this.applyVideoDimensions(w, h);
        if (this.avCtrl !== null) {
          this.avCtrl.syncPipContentSize(w, h);
        }
      },
      onHdrStateChange: (isHdr: boolean) => {
        if (seq !== this.playSeq) {
          return;
        }
        this.isHdrActive = this.resolvePipHdrBoost(isHdr, this.avCtrl);
        this.syncColorDisplayState();
      },
      onRefreshStream: async (resumeMs: number): Promise<boolean> => {
        if (seq !== this.playSeq || this.payload === undefined || this.avCtrl === null) {
          return false;
        }
        const p: InAppPipPayload = this.payload;
        const ctrl: AvPlayerController = this.avCtrl;
        if (p.isLive === true && (p.roomId ?? 0) > 0) {
          const liveInfo: LivePlayInfo = await BiliVideoApi.fetchLivePlayInfo(p.roomId ?? 0, PrefsStore.settings().liveQuality);
          if (seq !== this.playSeq || this.avCtrl !== ctrl || liveInfo.candidates.length === 0) {
            return false;
          }
          const liveUrls: string[] = [];
          for (let i = 0; i < liveInfo.candidates.length; i++) {
            liveUrls.push(liveInfo.candidates[i].url);
          }
          await ctrl.loadLiveStream(liveUrls, true, true);
          return true;
        }
        let freshBundle: PlayStreamBundle | null = null;
        if (p.isBangumi === true && (p.epId ?? 0) > 0) {
          freshBundle = await BiliVideoApi.fetchBangumiPlayUrl(p.epId ?? 0, p.cid, p.quality);
        } else if (p.bvid !== '' && p.cid > 0) {
          freshBundle = await BiliVideoApi.fetchPlayUrl(p.bvid, p.cid, p.quality);
        }
        if (seq !== this.playSeq || this.avCtrl !== ctrl || freshBundle === null) {
          return false;
        }
        this.handoffBundle = freshBundle;
        const fallbackQn: number = Math.min(p.quality, 64);
        const mp4Resolver = (): Promise<string> => BiliVideoApi.fetchDirectMp4Url(p.bvid, p.cid, fallbackQn);
        await ctrl.playBundle(freshBundle, p.quality, freshBundle.durlFallbackUrl, resumeMs, true, false, false, true, mp4Resolver);
        return true;
      },
      onExternalSeek: (targetMs: number) => {
        if (seq !== this.playSeq) {
          return;
        }
        this.currentMs = targetMs;
        this.dmHitBridge.setTimeMs(targetMs);
        this.danmakuSeekRev += 1;
        this.pipDmCtrl.notifySeek(targetMs);
        if (!isLive && this.payload !== undefined && this.shouldEnablePipDanmakuNow(this.payload)) {
          this.ensurePipDanmakuForMs(this.payload.cid, this.payload.aid, targetMs, seq, true);
        }
      }
    };
    if (!isLive) {
      cbs.onFastForward = (deltaMs: number) => {
        if (seq === this.playSeq) {
          this.handleRelativeSeek(deltaMs, false);
        }
      };
      cbs.onRewind = (deltaMs: number) => {
        if (seq === this.playSeq) {
          this.handleRelativeSeek(-deltaMs, false);
        }
      };
      cbs.onPlayNext = () => {
        if (seq === this.playSeq) {
          this.handleSwitchEpisode(1, false);
        }
      };
      cbs.onPlayPrevious = () => {
        if (seq === this.playSeq) {
          this.handleSwitchEpisode(-1, false);
        }
      };
    }
    return cbs;
  }

  private async hydratePipMetadataIfNeeded(p: InAppPipPayload, seq: number, ctrl: AvPlayerController): Promise<InAppPipPayload> {
    let cur: InAppPipPayload = p;
    if (cur.isLive === true) {
      return cur;
    }
    if (cur.bvid === '' && cur.aid > 0) {
      cur.bvid = avToBv(cur.aid);
    }
    if (cur.isBangumi === true && cur.cid <= 0 && ((cur.seasonId ?? 0) > 0 || (cur.epId ?? 0) > 0)) {
      const bgDetail: VideoDetailModel | null = await BiliVideoApi.fetchBangumiDetail(cur.seasonId ?? 0, cur.epId ?? 0);
      if (seq !== this.playSeq || this.avCtrl !== ctrl || bgDetail === null) {
        return cur;
      }
      cur = mergeDetailIntoPipPayload(cur, bgDetail);
      const targetEpId: number = cur.epId ?? 0;
      if (targetEpId > 0 && bgDetail.seasonEpisodes !== undefined) {
        for (let i = 0; i < bgDetail.seasonEpisodes.length; i++) {
          const ep: VideoSeasonEpisode = bgDetail.seasonEpisodes[i];
          if ((ep.epId ?? 0) === targetEpId) {
            if (ep.cid > 0) {
              cur.cid = ep.cid;
            }
            if (ep.bvid !== '') {
              cur.bvid = ep.bvid;
            }
            if (ep.aid > 0) {
              cur.aid = ep.aid;
            }
            if (ep.duration > 0) {
              cur.duration = ep.duration;
            }
            if (ep.title !== '') {
              cur.title = ep.title;
            }
            break;
          }
        }
      }
    } else if (cur.bvid !== '' && cur.cid <= 0) {
      const vDetail: VideoDetailModel | null = await BiliVideoApi.fetchDetail(cur.bvid);
      if (seq !== this.playSeq || this.avCtrl !== ctrl || vDetail === null) {
        return cur;
      }
      cur = mergeDetailIntoPipPayload(cur, vDetail);
    }
    return cur;
  }

  private scheduleReplenishRelated(p: InAppPipPayload, seq: number): void {
    if (p.isLive === true || p.bvid === '') {
      return;
    }
    const hasFixedQueue: boolean = (p.playlist !== undefined && p.playlist.length > 1) ||
      (p.isBangumi !== true && p.pages !== undefined && p.pages.length > 1) ||
      (p.seasonEpisodes !== undefined && p.seasonEpisodes.length > 1);
    if (hasFixedQueue) {
      return;
    }
    const existingLen: number = p.related !== undefined ? p.related.length : 0;
    if (existingLen >= 3) {
      return;
    }
    const targetBv: string = p.bvid;
    void BiliVideoApi.fetchRelated(targetBv).then((fetched: VideoCardItem[]) => {
      if (seq !== this.playSeq || this.payload === undefined || this.payload.bvid !== targetBv || fetched.length === 0) {
        return;
      }
      const base: InAppPipPayload = this.payload;
      const merged: VideoCardItem[] = base.related !== undefined ? base.related.slice() : [];
      const seen: Set<string> = new Set<string>();
      seen.add(targetBv);
      for (let i = 0; i < merged.length; i++) {
        if (merged[i].bvid !== '') {
          seen.add(merged[i].bvid);
        }
      }
      if (base.history !== undefined) {
        for (let i = 0; i < base.history.length; i++) {
          if (base.history[i].bvid !== '') {
            seen.add(base.history[i].bvid);
          }
        }
      }
      for (let i = 0; i < fetched.length && merged.length < 20; i++) {
        const it: VideoCardItem = fetched[i];
        const bv: string = it.bvid !== '' ? it.bvid : (it.aid > 0 ? avToBv(it.aid) : '');
        if (bv !== '' && !seen.has(bv)) {
          seen.add(bv);
          merged.push(it);
        }
      }
      base.related = merged;
      InAppPipManager.updatePayloadInPlace(base);
      this.queueStatus = resolvePipQueueStatus(base);
    });
  }

  private async startPlayback(p: InAppPipPayload, allowAdopt: boolean = true): Promise<void> {
    const seq: number = ++this.playSeq;
    const isLive: boolean = p.isLive === true;
    const mediaKey: string = InAppPipManager.makeMediaKey(p.bvid, p.cid, p.roomId ?? 0, p.epId ?? 0);
    const adopted: InAppPipHandoff | null = allowAdopt ? InAppPipManager.claimOpenHandoff(mediaKey) : null;
    this.sponsorSegs = [];
    this.sponsorLoadedSig = '';
    if (adopted !== null && !adopted.ctrl.isDisposed()) {
      if (this.avCtrl !== null) {
        await this.releasePlayer(false);
        if (seq !== this.playSeq || this.payload === undefined || this.effectiveSurfaceId() === '') {
          adopted.ctrl.silenceAndPauseNow(true);
          void adopted.ctrl.release();
          return;
        }
      }
      const ctrl: AvPlayerController = adopted.ctrl;
      ctrl.setLiveStreamMode(isLive);
      this.avCtrl = ctrl;
      this.handoffBundle = adopted.bundle;
      if (ctrl.hasLiveOrTransitioningPiP()) {
        await ctrl.stopPiP('inapp_adopt_guard');
        if (seq !== this.playSeq || this.avCtrl !== ctrl || this.payload === undefined) {
          return;
        }
      }
      this.systemPipActive = false;
      const vw: number = ctrl.getVideoWidth();
      const vh: number = ctrl.getVideoHeight();
      if (vw > 0 && vh > 0) {
        this.applyVideoDimensions(vw, vh);
      }
      ctrl.rebindCallbacks(this.buildPipCallbacks(seq, isLive));
      this.bindAvPipStateListener(ctrl, seq);
      const adoptSid: string = this.effectiveSurfaceId();
      if (adoptSid !== '') {
        ctrl.updateSurface(adoptSid);
      }
      const st: string = ctrl.getState();
      this.isPlaying = st === 'playing';
      this.isBuffering = st === 'initialized';
      const livePos: number = ctrl.getCurrentPosMs();
      this.currentMs = livePos > 0 ? livePos : p.startMs;
      const liveDur: number = ctrl.getCurrentDurationMs();
      this.durationMs = liveDur > 0 ? liveDur : (p.duration * 1000);
      this.isHdrActive = this.resolvePipHdrBoost(adopted.isHdr || ctrl.isHdrActive(), ctrl);
      this.syncColorDisplayState();
      if (!this.isPlaying) {
        this.controlsShown = true;
        this.clearHideTimer();
      } else if (this.controlsShown) {
        this.scheduleHideControls();
      }
      ctrl.syncPipContentSize(this.videoW, this.videoH);
      this.syncPipDanmakuForPayload(p, seq);
      this.syncAutoSystemPiP();
      this.queueStatus = resolvePipQueueStatus(p);
      this.scheduleReplenishRelated(p, seq);
      const cfgAdopt: AppSettings = PrefsStore.settings();
      if (cfgAdopt.sponsorBlockOn && p.bvid !== '' && !isLive) {
        this.sponsorLoadedSig = p.bvid + '|' + p.cid + '|' + playerBuildSponsorConfigSig(cfgAdopt);
        void SponsorBlockApi.fetchSegments(p.bvid, p.cid, cfgAdopt.sponsorActions, cfgAdopt.sponsorBlockServer).then((segs: SponsorSegment[]) => {
          if (seq === this.playSeq) {
            this.sponsorSegs = segs;
          }
        });
      } else {
        this.sponsorLoadedSig = '';
      }
      return;
    }

    this.isBuffering = true;
    this.currentMs = p.startMs;
    this.durationMs = p.duration * 1000;
    await this.releasePlayer(false);
    const liveInitSid: string = this.effectiveSurfaceId();
    if (seq !== this.playSeq || this.payload === undefined || liveInitSid === '') {
      return;
    }
    const ctrl: AvPlayerController = new AvPlayerController(this.buildPipCallbacks(seq, isLive));
    ctrl.setLiveStreamMode(isLive);
    this.avCtrl = ctrl;
    this.bindAvPipStateListener(ctrl, seq);
    await ctrl.init(liveInitSid);
    if (seq !== this.playSeq || this.avCtrl !== ctrl) {
      return;
    }

    const workP: InAppPipPayload = await this.hydratePipMetadataIfNeeded(p, seq, ctrl);
    if (seq !== this.playSeq || this.avCtrl !== ctrl) {
      return;
    }
    if (workP !== p) {
      InAppPipManager.updatePayloadInPlace(workP);
      this.activeKey = this.makePayloadSessionKey(workP);
      this.queueStatus = resolvePipQueueStatus(workP);
      if (workP.duration > 0) {
        this.durationMs = workP.duration * 1000;
      }
      if (workP.videoWidth !== undefined && workP.videoWidth > 0 &&
        workP.videoHeight !== undefined && workP.videoHeight > 0) {
        this.applyVideoDimensions(workP.videoWidth, workP.videoHeight);
      }
    }
    ctrl.setMetadata(
      this.queueStatus.displayTitle !== '' ? this.queueStatus.displayTitle : workP.title,
      workP.ownerName,
      workP.cover,
      workP.duration * 1000
    );
    this.syncPipDanmakuForPayload(workP, seq);

    if (workP.isLive === true && (workP.roomId ?? 0) > 0) {
      const liveInfo: LivePlayInfo = await BiliVideoApi.fetchLivePlayInfo(workP.roomId ?? 0, PrefsStore.settings().liveQuality);
      const liveUrls: string[] = [];
      for (let i = 0; i < liveInfo.candidates.length; i++) {
        liveUrls.push(liveInfo.candidates[i].url);
      }
      if (liveUrls.length > 0 && seq === this.playSeq && this.avCtrl === ctrl) {
        await ctrl.loadLiveStream(liveUrls, true, true);
      } else if (seq === this.playSeq && this.avCtrl === ctrl) {
        this.isBuffering = false;
      }
      return;
    }

    const netConnected: boolean = NetUtil.getCompactNetworkStatus().connected;
    const pipCaches: OfflineCacheItem[] = PrefsStore.loadOfflineCaches();
    const pipOfflineDecision: OfflinePlaybackDecision = resolveOfflinePlaybackCandidate({
      explicitFilePath: workP.localFilePath,
      preferOffline: workP.preferOffline,
      bvid: workP.bvid,
      cid: workP.cid,
      epId: workP.epId,
      caches: pipCaches,
      isFileReady: (fp: string): boolean => VideoGalleryHelper.isLocalVideoReady(fp),
      networkConnected: netConnected,
      onlineFailed: false
    });
    if (pipOfflineDecision.shouldPlayLocal) {
      this.handoffBundle = null;
      await ctrl.loadDirectUrl(pipOfflineDecision.localFilePath, workP.startMs, true);
      return;
    }

    if (netConnected) {
      this.scheduleReplenishRelated(workP, seq);
    }

    const cfg: AppSettings = PrefsStore.settings();
    if (netConnected && cfg.sponsorBlockOn && workP.bvid !== '' && workP.cid > 0) {
      this.sponsorLoadedSig = workP.bvid + '|' + workP.cid + '|' + playerBuildSponsorConfigSig(cfg);
      void SponsorBlockApi.fetchSegments(workP.bvid, workP.cid, cfg.sponsorActions, cfg.sponsorBlockServer).then((segs: SponsorSegment[]) => {
        if (seq === this.playSeq) {
          this.sponsorSegs = segs;
        }
      });
    } else {
      this.sponsorLoadedSig = '';
    }

    if (workP.isBangumi !== true && workP.bvid !== '' && workP.cid > 0) {
      const knownCid: number = PlayPreloadCache.resolveKnownCid(workP.bvid, workP.cid);
      if (knownCid > 0 && knownCid !== workP.cid) {
        workP.cid = knownCid;
      }
    }

    let bundle: PlayStreamBundle | null = null;
    if (workP.isBangumi === true && (workP.epId ?? 0) > 0 && workP.cid > 0) {
      bundle = await BiliVideoApi.fetchBangumiPlayUrl(workP.epId ?? 0, workP.cid, workP.quality);
    } else if (workP.bvid !== '' && workP.cid > 0) {
      bundle = await BiliVideoApi.fetchPlayUrl(workP.bvid, workP.cid, workP.quality);
    }
    if (seq !== this.playSeq || this.avCtrl !== ctrl) {
      return;
    }
    if (bundle === null && workP.isBangumi !== true && workP.bvid !== '' && workP.cid > 0) {
      const authDetail: VideoDetailModel | null = await BiliVideoApi.fetchDetail(workP.bvid);
      if (seq !== this.playSeq || this.avCtrl !== ctrl) {
        return;
      }
      const authCidRes: VideoCidResolution = resolveAuthoritativeVideoCid(authDetail, workP.cid);
      if (shouldRetryStreamWithAuthoritativeCid(workP.cid, authCidRes)) {
        const oldCid: number = workP.cid;
        PlayPreloadCache.recordStaleCidRedirect(workP.bvid, oldCid, authCidRes.cid);
        workP.cid = authCidRes.cid;
        if (this.payload !== null && this.payload.bvid === workP.bvid && this.payload.cid === oldCid) {
          this.payload.cid = authCidRes.cid;
        }
        this.syncPipDanmakuForPayload(workP, seq);
        bundle = await BiliVideoApi.fetchPlayUrl(workP.bvid, workP.cid, workP.quality);
        if (seq !== this.playSeq || this.avCtrl !== ctrl) {
          return;
        }
      }
    }
    this.handoffBundle = bundle;
    if (bundle !== null) {
      const fallbackQn: number = Math.min(workP.quality, 64);
      const mp4Resolver = (): Promise<string> => BiliVideoApi.fetchDirectMp4Url(workP.bvid, workP.cid, fallbackQn);
      await ctrl.playBundle(bundle, workP.quality, bundle.durlFallbackUrl, workP.startMs, true, false, false, true, mp4Resolver);
    } else if (workP.bvid !== '' && workP.cid > 0) {
      const mp4: string = await BiliVideoApi.fetchDirectMp4Url(workP.bvid, workP.cid, 64);
      if (seq !== this.playSeq || this.avCtrl !== ctrl) {
        return;
      }
      if (mp4 !== '') {
        await ctrl.loadDirectUrl(mp4, workP.startMs, true);
      } else {
        const pipFallback: OfflinePlaybackDecision = resolveOfflinePlaybackCandidate({
          explicitFilePath: workP.localFilePath,
          preferOffline: false,
          bvid: workP.bvid,
          cid: workP.cid,
          epId: workP.epId,
          caches: pipCaches,
          isFileReady: (fp: string): boolean => VideoGalleryHelper.isLocalVideoReady(fp),
          networkConnected: netConnected,
          onlineFailed: true
        });
        if (pipFallback.shouldPlayLocal) {
          await ctrl.loadDirectUrl(pipFallback.localFilePath, workP.startMs, true);
        } else {
          this.isBuffering = false;
          this.controlsShown = true;
          Toast.info('该剧集暂不可播放，可切换其他集数或展开查看');
        }
      }
    } else {
      this.isBuffering = false;
      this.controlsShown = true;
      Toast.info('该剧集暂不可播放，可切换其他集数或展开查看');
    }
  }

  private resolvePipFadeUiContext(): UIContext | null {
    try {
      return this.getUIContext();
    } catch (_e) {
      return null;
    }
  }

  private executePipSponsorSeek(targetMs: number): void {
    if (this.avCtrl === null) {
      return;
    }
    const maxDurMs: number = Math.max(this.durationMs, this.avCtrl.getCurrentDurationMs());
    const clamped: number = Math.max(0, maxDurMs > 0 ? Math.min(maxDurMs, Math.round(targetMs)) : Math.round(targetMs));
    this.currentMs = clamped;
    this.dmHitBridge.setTimeMs(clamped);
    this.danmakuSeekRev += 1;
    this.pipDmCtrl.notifySeek(clamped);
    if (this.payload !== undefined && this.shouldEnablePipDanmakuNow(this.payload)) {
      this.ensurePipDanmakuForMs(this.payload.cid, this.payload.aid, clamped, this.playSeq, true);
    }
    this.avCtrl.seekTo(clamped);
  }

  private checkSponsorSkip(ms: number): void {
    const cfg: AppSettings = PrefsStore.settings();
    if (!cfg.sponsorBlockOn || this.sponsorSegs.length === 0 || this.avCtrl === null) {
      return;
    }
    const sec: number = ms / 1000;
    for (let i = 0; i < this.sponsorSegs.length; i++) {
      const s: SponsorSegment = this.sponsorSegs[i];
      const act: string = resolveSponsorAction(cfg.sponsorActions, s.category);
      if (act === 'auto' && !s.skipped && isSponsorSegmentHit(sec, s)) {
        s.skipped = true;
        const targetMs: number = s.endSec * 1000;
        const bgNow: boolean = this.appInBackground || AvPlayerController.isAppInBackground();
        this.sponsorFadeHost.triggerOrSeekDirect(
          targetMs,
          {
            sponsorSkipFadeOn: cfg.sponsorSkipFadeOn,
            reduceMotion: cfg.reduceMotion,
            backgroundOnly: bgNow,
            audioOnlyMode: false,
            pageActive: this.payload !== undefined,
            suppressVisualTransition: this.heroHidden || this.systemPipActive || this.expanding,
            firstFrameReady: this.isPlaying || this.currentMs > 0,
            fromMs: ms,
            targetMs: targetMs
          },
          this.animationSpeed,
          true
        );
        Toast.playerInfo('小窗空降已跳过：' + s.label);
        break;
      }
    }
  }

  private async handleExpand(): Promise<void> {
    if (this.expanding) {
      return;
    }
    const p: InAppPipPayload | undefined = this.payload;
    if (p === undefined) {
      return;
    }
    this.clearManualCloseTimer();
    this.sponsorFadeHost.cancel(true);
    this.expanding = true;
    this.markControlInteraction();
    Haptics.tap();
    const livePos: number = this.avCtrl !== null ? this.avCtrl.getCurrentPosMs() : 0;
    const rawResumeMs: number = livePos > 1000 ? livePos : (this.currentMs > 1000 ? this.currentMs : p.startMs);
    const liveDurMs: number = this.durationMs > 0 ? this.durationMs : (p.duration > 0 ? p.duration * 1000 : 0);
    const wasCompletedInPip: boolean = this.avCtrl !== null && this.avCtrl.getState() === 'completed';
    const pipEnded: boolean = p.isLive !== true && isResumePositionCompleted(rawResumeMs, liveDurMs, wasCompletedInPip);
    const resumeMs: number | undefined = pipEnded ? undefined : (rawResumeMs > 0 ? rawResumeMs : undefined);
    const hadKeepScreenOnOrWideGamut: boolean = this.isPlaying || this.isBuffering || this.colorHost.wantWideGamut();
    this.clearHideTimer();
    this.clearFgPipTimers();
    this.resetSeekFeedbackState();
    let seamlessAdopted: boolean = false;
    try {
      if (!pipEnded && this.avCtrl !== null && this.avCtrl.canSeamlessHandoff()) {
        seamlessAdopted = true;
        const liveCtrl: AvPlayerController = this.avCtrl;
        const bundleSnap: PlayStreamBundle | null = this.handoffBundle;
        const hdrSnap: boolean = this.isHdrActive;
        this.playSeq += 1;
        this.avCtrl = null;
        this.handoffBundle = null;
        // 严禁在 await teardownPiPForExit 与 InAppPipManager.close() 之前修改 @State（尤其是 colorPlan），
        // 否则会触发临终整树重绘或把 VPE ColorSurfaceView 临时换成直连 XComponent 造成掉帧
        this.colorHost.detachForHandoff(liveCtrl);
        liveCtrl.setPipStateListener(null);
        liveCtrl.setPipVisibilityListener(null);
        this.resetPipDanmakuSession(true);
        this.pipDmCtrl.onPipStopped();
        await liveCtrl.teardownPiPForExit('inapp_expand');
        liveCtrl.detachCallbacks();
        const key: string = InAppPipManager.makeMediaKey(p.bvid, p.cid, p.roomId ?? 0, p.epId ?? 0);
        InAppPipManager.stashExpandHandoff(key, liveCtrl, bundleSnap, hdrSnap);
      } else {
        await this.releasePlayer(true);
      }
      if (shouldUsePipExpandTokenGrace(seamlessAdopted, hadKeepScreenOnOrWideGamut)) {
        this.armExpandTokenGrace();
      } else {
        SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
        SafeArea.leaveWideGamut(this.wideGamutToken);
      }
      InAppPipManager.close();
      const curKey: string = InAppPipManager.makeMediaKey(p.bvid, p.cid, p.roomId ?? 0, p.epId ?? 0);
      const hasMatchingCoverHost: boolean = p.coverHostStackIndex !== undefined &&
        p.coverHostMediaKey !== undefined &&
        p.coverHostMediaKey !== '' &&
        p.coverHostMediaKey === curKey;
      const routeParam: PlayerRouteParam = {
        bvid: p.bvid,
        aid: p.aid,
        cid: p.cid,
        title: p.title,
        cover: p.cover,
        ownerName: p.ownerName,
        ownerMid: p.ownerMid,
        ownerFace: p.ownerFace,
        duration: p.duration,
        startMs: resumeMs,
        startMsIsAutoResume: !seamlessAdopted && resumeMs !== undefined ? true : undefined,
        pageIndex: resolvePipExpandPageIndex(p),
        isLive: p.isLive,
        roomId: p.roomId,
        isBangumi: p.isBangumi,
        seasonId: p.seasonId,
        epId: p.epId,
        playlist: p.playlist !== undefined && p.playlist.length > 0 ? p.playlist.slice() : undefined,
        playlistIndex: p.playlist !== undefined && p.playlist.length > 0 ? p.playlistIndex : undefined,
        playlistTitle: p.playlist !== undefined && p.playlist.length > 0 ? p.playlistTitle : undefined,
        playlistKind: p.playlist !== undefined && p.playlist.length > 0 ? p.playlistKind : undefined,
        videoWidth: this.videoW,
        videoHeight: this.videoH,
        is360: p.is360,
        fromInAppPip: true,
        forcePlayerPage: (p.preferOffline === true || (p.localFilePath !== undefined && p.localFilePath !== '')) ? true : undefined,
        localFilePath: p.localFilePath,
        preferOffline: p.preferOffline,
        offlineQualityLabel: p.offlineQualityLabel,
        coverHostStackIndex: hasMatchingCoverHost ? p.coverHostStackIndex : undefined,
        coverHostMediaKey: hasMatchingCoverHost ? p.coverHostMediaKey : undefined
      };
      this.onExpand(routeParam);
    } finally {
      this.expanding = false;
    }
  }

  private reclaimForHostPlayer(): InAppPipReclaimResult | null {
    const p: InAppPipPayload | undefined = this.payload;
    if (p === undefined || this.expanding) {
      return null;
    }
    this.clearManualCloseTimer();
    this.sponsorFadeHost.cancel(true);
    this.clearHideTimer();
    this.clearFgPipTimers();
    this.resetSeekFeedbackState();
    const liveCtrl: AvPlayerController | null = this.avCtrl;
    const bundleSnap: PlayStreamBundle | null = this.handoffBundle;
    const hdrSnap: boolean = this.isHdrActive;
    const livePos: number = liveCtrl !== null ? liveCtrl.getCurrentPosMs() : 0;
    const effPos: number = livePos > 0 ? livePos : (this.currentMs > 0 ? this.currentMs : p.startMs);
    const wasPlaying: boolean = liveCtrl !== null
      ? (liveCtrl.getState() === 'playing' || (!liveCtrl.isUserPaused() && this.isPlaying))
      : this.isPlaying;
    const mediaKey: string = InAppPipManager.makeMediaKey(p.bvid, p.cid, p.roomId ?? 0, p.epId ?? 0);
    const hadKeepScreenOnOrWideGamut: boolean = this.isPlaying || this.isBuffering || this.colorHost.wantWideGamut();
    this.playSeq += 1;
    this.avCtrl = null;
    this.handoffBundle = null;
    const canHandBack: boolean = liveCtrl !== null && !liveCtrl.isDisposed() && liveCtrl.canSeamlessHandoff();
    if (canHandBack && liveCtrl !== null) {
      this.colorHost.detachForHandoff(liveCtrl);
      liveCtrl.setPipStateListener(null);
      liveCtrl.setPipVisibilityListener(null);
      this.resetPipDanmakuSession(true);
      this.pipDmCtrl.onPipStopped();
      if (liveCtrl.hasLiveOrTransitioningPiP()) {
        void liveCtrl.stopPiP('inapp_reclaim');
      }
      liveCtrl.detachCallbacks();
      if (shouldUsePipExpandTokenGrace(true, hadKeepScreenOnOrWideGamut)) {
        this.armExpandTokenGrace();
      } else {
        SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
        SafeArea.leaveWideGamut(this.wideGamutToken);
      }
      InAppPipManager.close();
      return {
        mediaKey: mediaKey,
        payload: p,
        ctrl: liveCtrl,
        bundle: bundleSnap,
        isHdr: hdrSnap,
        posMs: effPos,
        wasPlaying: wasPlaying
      };
    }
    if (liveCtrl !== null && !liveCtrl.isDisposed()) {
      liveCtrl.setPipStateListener(null);
      liveCtrl.setPipVisibilityListener(null);
      liveCtrl.silenceAndPauseNow(true);
      void liveCtrl.release();
    }
    this.resetPipDanmakuSession(true);
    this.pipDmCtrl.onPipStopped();
    SafeArea.leaveKeepScreenOn(this.keepScreenOnToken);
    SafeArea.leaveWideGamut(this.wideGamutToken);
    InAppPipManager.close();
    return {
      mediaKey: mediaKey,
      payload: p,
      ctrl: null,
      bundle: null,
      isHdr: false,
      posMs: effPos,
      wasPlaying: wasPlaying
    };
  }

  private isPipCtrlImmersiveActive(): boolean {
    if (shouldBypassVideoStageBlurForHdr(this.isHdrActive, this.colorPlan.effectiveMode)) {
      return false;
    }
    return this.glassStrength >= 0 && this.playerGlassTier.length > 0 && this.playerControlsImmersive && this.hdsOn && this.materialQuality !== 'smooth';
  }

  private useNativePipCtrlGlass(): boolean {
    return this.isPipCtrlImmersiveActive() && Mat.useNativeGlass(this.hdsOn, true, this.materialQuality);
  }

  private handlePipClose(): void {
    if (this.manualClosing || this.expanding) {
      return;
    }
    this.markControlInteraction();
    Haptics.soft();
    this.persistCurrentProgress(this.payload);
    if (this.payload !== undefined) {
      PlayerPipSessionStore.clearSnapshot(
        InAppPipManager.makeMediaKey(this.payload.bvid, this.payload.cid, this.payload.roomId ?? 0, this.payload.epId ?? 0)
      );
    }
    this.clearHideTimer();
    this.resetSeekFeedbackState();
    this.pendingFgReturnAfterPipStop = false;
    this.flushExpandTokenGraceNow();
    void this.releasePlayer(true);
    const closeAction: PipCloseAction = resolvePipCloseAction('manual_close', PrefsStore.settings().reduceMotion);
    if (closeAction !== 'animate_fade_out') {
      InAppPipManager.close();
      return;
    }
    this.manualClosing = true;
    const closeDur: number = Motion.scaleDuration(120, this.animationSpeed, 55);
    const finishClose = (): void => {
      if (!this.manualClosing) {
        return;
      }
      this.clearManualCloseTimer();
      InAppPipManager.close();
    };
    this.manualCloseTimer = setTimeout(() => {
      this.manualCloseTimer = -1;
      finishClose();
    }, closeDur + 40);
    try {
      this.getUIContext().animateTo({
        duration: closeDur,
        curve: Motion.std,
        onFinish: () => {
          finishClose();
        }
      }, () => {
        this.closeFadeOpacity = 0;
        this.closeFadeScale = 0.9;
      });
    } catch (_e) {
      finishClose();
    }
  }

  private rewindSymbol(): Resource {
    if (this.seekStepSec >= 30) {
      return $r('sys.symbol.gobackward_30');
    }
    if (this.seekStepSec >= 15) {
      return $r('sys.symbol.gobackward_15');
    }
    return $r('sys.symbol.gobackward_10');
  }

  private forwardSymbol(): Resource {
    if (this.seekStepSec >= 30) {
      return $r('sys.symbol.goforward_30');
    }
    if (this.seekStepSec >= 15) {
      return $r('sys.symbol.goforward_15');
    }
    return $r('sys.symbol.goforward_10');
  }

  @Builder
  pipTopBarInner(inScope: boolean) {
    Row({ space: 4 }) {
      Text(this.payload !== undefined && this.payload.isLive === true
        ? '直播小窗'
        : (this.queueStatus.displayTitle !== ''
          ? this.queueStatus.displayTitle
          : (this.payload !== undefined ? this.payload.title : '')))
        .fontSize(this.controlLayout().titleFontSize)
        .fontColor('#E6FFFFFF')
        .textAlign(TextAlign.Start)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .ellipsisMode(EllipsisMode.END)
        .wordBreak(WordBreak.BREAK_ALL)
        .constraintSize({ minWidth: 0 })
        .clip(true)
        .layoutWeight(1)

      if (this.payload !== undefined && this.payload.isLive === true) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
            .fontSize(this.controlLayout().topIconSize)
            .fontColor([Mat.videoCtrlIcon(
              this.isPipCtrlImmersiveActive(),
              inScope,
              this.materialQuality,
              '#FFFFFF',
              this.glassStrength
            )])
        }
        .id('pip_refresh_btn')
        .accessibilityText('刷新直播')
        .width(this.controlLayout().topBtnSize)
        .height(this.controlLayout().topBtnSize)
        .borderRadius(this.controlLayout().topBtnSize / 2)
        .backgroundColor(Mat.videoCtrlBg(
          this.isPipCtrlImmersiveActive(),
          inScope,
          this.materialQuality,
          '#73000000'
        ))
        .backgroundEffect(Mat.videoCtrlEffect(
          this.isPipCtrlImmersiveActive(),
          inScope,
          this.materialQuality,
          this.glassStrength
        ))
        .border(Mat.videoCtrlBorder(
          this.isPipCtrlImmersiveActive(),
          inScope,
          this.materialQuality,
          undefined,
          this.glassStrength
        ))
        .shadow(Mat.videoCtrlShadow(
          this.isPipCtrlImmersiveActive(),
          inScope,
          this.materialQuality
        ))
        .systemMaterial(Mat.videoCtrl(
          this.isPipCtrlImmersiveActive(),
          true,
          inScope,
          this.themeDark,
          this.materialQuality,
          this.glassStrength
        ))
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
        .onClick(() => {
          this.markControlInteraction();
          if (this.payload !== undefined) {
            Haptics.tick();
            void this.startPlayback(this.payload, false);
          }
        })
      }

      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.arrow_up_left_and_arrow_down_right'))
          .fontSize(this.controlLayout().topIconSize)
          .fontColor([Mat.videoCtrlIcon(
            this.isPipCtrlImmersiveActive(),
            inScope,
            this.materialQuality,
            '#FFFFFF',
            this.glassStrength
          )])
      }
      .id('pip_expand_btn')
      .accessibilityText('展开播放页')
      .width(this.controlLayout().topBtnSize)
      .height(this.controlLayout().topBtnSize)
      .borderRadius(this.controlLayout().topBtnSize / 2)
      .backgroundColor(Mat.videoCtrlBg(
        this.isPipCtrlImmersiveActive(),
        inScope,
        this.materialQuality,
        '#73000000'
      ))
      .backgroundEffect(Mat.videoCtrlEffect(
        this.isPipCtrlImmersiveActive(),
        inScope,
        this.materialQuality,
        this.glassStrength
      ))
      .border(Mat.videoCtrlBorder(
        this.isPipCtrlImmersiveActive(),
        inScope,
        this.materialQuality,
        undefined,
        this.glassStrength
      ))
      .shadow(Mat.videoCtrlShadow(
        this.isPipCtrlImmersiveActive(),
        inScope,
        this.materialQuality
      ))
      .systemMaterial(Mat.videoCtrl(
        this.isPipCtrlImmersiveActive(),
        true,
        inScope,
        this.themeDark,
        this.materialQuality,
        this.glassStrength
      ))
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
      .onClick(() => {
        void this.handleExpand();
      })

      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(this.controlLayout().topIconSize)
          .fontColor([Mat.videoCtrlIcon(
            this.isPipCtrlImmersiveActive(),
            inScope,
            this.materialQuality,
            '#FFFFFF',
            this.glassStrength
          )])
      }
      .id('pip_close_btn')
      .accessibilityText('关闭小窗')
      .width(this.controlLayout().topBtnSize)
      .height(this.controlLayout().topBtnSize)
      .borderRadius(this.controlLayout().topBtnSize / 2)
      .backgroundColor(Mat.videoCtrlBg(
        this.isPipCtrlImmersiveActive(),
        inScope,
        this.materialQuality,
        '#73000000'
      ))
      .backgroundEffect(Mat.videoCtrlEffect(
        this.isPipCtrlImmersiveActive(),
        inScope,
        this.materialQuality,
        this.glassStrength
      ))
      .border(Mat.videoCtrlBorder(
        this.isPipCtrlImmersiveActive(),
        inScope,
        this.materialQuality,
        undefined,
        this.glassStrength
      ))
      .shadow(Mat.videoCtrlShadow(
        this.isPipCtrlImmersiveActive(),
        inScope,
        this.materialQuality
      ))
      .systemMaterial(Mat.videoCtrl(
        this.isPipCtrlImmersiveActive(),
        true,
        inScope,
        this.themeDark,
        this.materialQuality,
        this.glassStrength
      ))
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
      .onClick(() => {
        this.handlePipClose();
      })
    }
    .width('100%')
    .padding({ left: 8, right: 6, top: 5, bottom: inScope ? 4 : 0 })
    .alignItems(VerticalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  pipTopBarTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Row() {
        this.pipTopBarInner(true)
      }
      .width('100%')
      .height('100%')
      .alignItems(VerticalAlign.Center)
      .clip(false)
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  @Builder
  pipPrevBtn(inScope: boolean) {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph($r('sys.symbol.backward_end_fill'))
        .fontSize(this.controlLayout().sideIconSize)
        .fontColor([Mat.videoCtrlIcon(
          this.isPipCtrlImmersiveActive(),
          inScope,
          this.materialQuality,
          '#FFFFFF',
          this.glassStrength
        )])
        .opacity(this.queueStatus.hasPrev ? 1 : 0.38)
    }
    .id('pip_prev_btn')
    .accessibilityText('上一集')
    .width(this.controlLayout().sideBtnSize)
    .height(this.controlLayout().sideBtnSize)
    .borderRadius(this.controlLayout().sideBtnSize / 2)
    .backgroundColor(Mat.videoCtrlBg(
      this.isPipCtrlImmersiveActive(),
      inScope,
      this.materialQuality,
      '#6E000000'
    ))
    .backgroundEffect(Mat.videoCtrlEffect(
      this.isPipCtrlImmersiveActive(),
      inScope,
      this.materialQuality,
      this.glassStrength
    ))
    .border(Mat.videoCtrlBorder(
      this.isPipCtrlImmersiveActive(),
      inScope,
      this.materialQuality,
      undefined,
      this.glassStrength
    ))
    .shadow(Mat.videoCtrlShadow(
      this.isPipCtrlImmersiveActive(),
      inScope,
      this.materialQuality
    ))
    .systemMaterial(Mat.videoCtrl(
      this.isPipCtrlImmersiveActive(),
      true,
      inScope,
      this.themeDark,
      this.materialQuality,
      this.glassStrength
    ))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.88 })
    .onClick(() => {
      this.handleSwitchEpisode(-1, true);
    })
  }

  @Builder
  pipRewindBtn(inScope: boolean) {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph(this.rewindSymbol())
        .fontSize(this.controlLayout().sideIconSize)
        .fontColor([Mat.videoCtrlIcon(
          this.isPipCtrlImmersiveActive(),
          inScope,
          this.materialQuality,
          '#FFFFFF',
          this.glassStrength
        )])
    }
    .id('pip_rewind_btn')
    .accessibilityText('快退' + String(this.seekStepSec) + '秒')
    .width(this.controlLayout().sideBtnSize)
    .height(this.controlLayout().sideBtnSize)
    .borderRadius(this.controlLayout().sideBtnSize / 2)
    .backgroundColor(Mat.videoCtrlBg(
      this.isPipCtrlImmersiveActive(),
      inScope,
      this.materialQuality,
      '#6E000000'
    ))
    .backgroundEffect(Mat.videoCtrlEffect(
      this.isPipCtrlImmersiveActive(),
      inScope,
      this.materialQuality,
      this.glassStrength
    ))
    .border(Mat.videoCtrlBorder(
      this.isPipCtrlImmersiveActive(),
      inScope,
      this.materialQuality,
      undefined,
      this.glassStrength
    ))
    .shadow(Mat.videoCtrlShadow(
      this.isPipCtrlImmersiveActive(),
      inScope,
      this.materialQuality
    ))
    .systemMaterial(Mat.videoCtrl(
      this.isPipCtrlImmersiveActive(),
      true,
      inScope,
      this.themeDark,
      this.materialQuality,
      this.glassStrength
    ))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.88 })
    .onClick(() => {
      this.handleRelativeSeek(-this.seekStepSec * 1000, true);
    })
  }

  @Builder
  pipCenterPlayInner(inScope: boolean) {
    Stack({ alignContent: Alignment.Center }) {
      if (this.isBuffering) {
        LoadingProgress()
          .width(this.controlLayout().playIconSize)
          .height(this.controlLayout().playIconSize)
          .color(Mat.videoCtrlIcon(
            this.isPipCtrlImmersiveActive(),
            inScope,
            this.materialQuality,
            '#FFFFFF',
            this.glassStrength
          ))
      } else {
        SymbolGlyph(this.isPlaying ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
          .fontSize(this.controlLayout().playIconSize)
          .fontColor([Mat.videoCtrlIcon(
            this.isPipCtrlImmersiveActive(),
            inScope,
            this.materialQuality,
            '#FFFFFF',
            this.glassStrength
          )])
          .symbolEffect(Motion.replaceEffect(), this.isPlaying ? 1 : 0)
      }
    }
    .id('pip_play_pause_btn')
    .accessibilityText(this.isPlaying ? '暂停' : '播放')
    .width(this.controlLayout().playBtnSize)
    .height(this.controlLayout().playBtnSize)
    .borderRadius(this.controlLayout().playBtnSize / 2)
    .backgroundColor(Mat.videoCtrlBg(
      this.isPipCtrlImmersiveActive(),
      inScope,
      this.materialQuality,
      '#80000000'
    ))
    .backgroundEffect(Mat.videoCtrlEffect(
      this.isPipCtrlImmersiveActive(),
      inScope,
      this.materialQuality,
      this.glassStrength
    ))
    .border(Mat.videoCtrlBorder(
      this.isPipCtrlImmersiveActive(),
      inScope,
      this.materialQuality,
      undefined,
      this.glassStrength
    ))
    .shadow(Mat.videoCtrlShadow(
      this.isPipCtrlImmersiveActive(),
      inScope,
      this.materialQuality
    ))
    .systemMaterial(Mat.videoCtrl(
      this.isPipCtrlImmersiveActive(),
      true,
      inScope,
      this.themeDark,
      this.materialQuality,
      this.glassStrength
    ))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
    .onClick(() => {
      this.markControlInteraction();
      Haptics.tap();
      if (this.avCtrl !== null) {
        const wantPlay: boolean = !this.isPlaying;
        if (wantPlay) {
          this.avCtrl.play();
        } else {
          this.isPlaying = false;
          this.isBuffering = false;
          this.avCtrl.pause();
        }
      }
      this.scheduleHideControls();
    })
  }

  @Builder
  pipForwardBtn(inScope: boolean) {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph(this.forwardSymbol())
        .fontSize(this.controlLayout().sideIconSize)
        .fontColor([Mat.videoCtrlIcon(
          this.isPipCtrlImmersiveActive(),
          inScope,
          this.materialQuality,
          '#FFFFFF',
          this.glassStrength
        )])
    }
    .id('pip_forward_btn')
    .accessibilityText('快进' + String(this.seekStepSec) + '秒')
    .width(this.controlLayout().sideBtnSize)
    .height(this.controlLayout().sideBtnSize)
    .borderRadius(this.controlLayout().sideBtnSize / 2)
    .backgroundColor(Mat.videoCtrlBg(
      this.isPipCtrlImmersiveActive(),
      inScope,
      this.materialQuality,
      '#6E000000'
    ))
    .backgroundEffect(Mat.videoCtrlEffect(
      this.isPipCtrlImmersiveActive(),
      inScope,
      this.materialQuality,
      this.glassStrength
    ))
    .border(Mat.videoCtrlBorder(
      this.isPipCtrlImmersiveActive(),
      inScope,
      this.materialQuality,
      undefined,
      this.glassStrength
    ))
    .shadow(Mat.videoCtrlShadow(
      this.isPipCtrlImmersiveActive(),
      inScope,
      this.materialQuality
    ))
    .systemMaterial(Mat.videoCtrl(
      this.isPipCtrlImmersiveActive(),
      true,
      inScope,
      this.themeDark,
      this.materialQuality,
      this.glassStrength
    ))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.88 })
    .onClick(() => {
      this.handleRelativeSeek(this.seekStepSec * 1000, true);
    })
  }

  @Builder
  pipNextBtn(inScope: boolean) {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph($r('sys.symbol.forward_end_fill'))
        .fontSize(this.controlLayout().sideIconSize)
        .fontColor([Mat.videoCtrlIcon(
          this.isPipCtrlImmersiveActive(),
          inScope,
          this.materialQuality,
          '#FFFFFF',
          this.glassStrength
        )])
        .opacity(this.queueStatus.hasNext ? 1 : 0.38)
    }
    .id('pip_next_btn')
    .accessibilityText('下一集')
    .width(this.controlLayout().sideBtnSize)
    .height(this.controlLayout().sideBtnSize)
    .borderRadius(this.controlLayout().sideBtnSize / 2)
    .backgroundColor(Mat.videoCtrlBg(
      this.isPipCtrlImmersiveActive(),
      inScope,
      this.materialQuality,
      '#6E000000'
    ))
    .backgroundEffect(Mat.videoCtrlEffect(
      this.isPipCtrlImmersiveActive(),
      inScope,
      this.materialQuality,
      this.glassStrength
    ))
    .border(Mat.videoCtrlBorder(
      this.isPipCtrlImmersiveActive(),
      inScope,
      this.materialQuality,
      undefined,
      this.glassStrength
    ))
    .shadow(Mat.videoCtrlShadow(
      this.isPipCtrlImmersiveActive(),
      inScope,
      this.materialQuality
    ))
    .systemMaterial(Mat.videoCtrl(
      this.isPipCtrlImmersiveActive(),
      true,
      inScope,
      this.themeDark,
      this.materialQuality,
      this.glassStrength
    ))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.88 })
    .onClick(() => {
      this.handleSwitchEpisode(1, true);
    })
  }

  @Builder
  pipTransportClusterInner(inScope: boolean) {
    if (this.controlLayout().mode === 'live' || this.controlLayout().mode === 'minimal') {
      this.pipCenterPlayInner(inScope)
    } else if (this.controlLayout().mode === 'singleRow') {
      Row({ space: this.controlLayout().btnGap }) {
        if (this.showEpisodeBtns) {
          this.pipPrevBtn(inScope)
        }
        if (this.showSeekBtns) {
          this.pipRewindBtn(inScope)
        }
        this.pipCenterPlayInner(inScope)
        if (this.showSeekBtns) {
          this.pipForwardBtn(inScope)
        }
        if (this.showEpisodeBtns) {
          this.pipNextBtn(inScope)
        }
      }
      .alignItems(VerticalAlign.Center)
      .justifyContent(FlexAlign.Center)
      .hitTestBehavior(HitTestMode.Transparent)
    } else {
      Column({ space: this.controlLayout().rowGap }) {
        Row({ space: this.controlLayout().btnGap }) {
          this.pipRewindBtn(inScope)
          this.pipCenterPlayInner(inScope)
          this.pipForwardBtn(inScope)
        }
        .alignItems(VerticalAlign.Center)
        .justifyContent(FlexAlign.Center)
        .hitTestBehavior(HitTestMode.Transparent)

        Row({ space: this.controlLayout().btnGap + 4 }) {
          this.pipPrevBtn(inScope)
          this.pipNextBtn(inScope)
        }
        .alignItems(VerticalAlign.Center)
        .justifyContent(FlexAlign.Center)
        .hitTestBehavior(HitTestMode.Transparent)
      }
      .alignItems(HorizontalAlign.Center)
      .justifyContent(FlexAlign.Center)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  @Builder
  pipTransportClusterTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.pipTransportClusterInner(true)
      }
      .width('100%')
      .height('100%')
      .clip(false)
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.payload !== undefined) {
        Stack({ alignContent: Alignment.Center }) {
          if (this.colorPlan.surfaceKind === 'vpe') {
            ColorSurfaceView({
              surfaceKey: 'balabala_inapp_pip_vpe',
              colorCtrl: this.colorHost.ctrl,
              surfaceKind: 'vpe',
              hdrBrightnessVal: this.colorPlan.hdrBrightness,
              hdrTypeVal: this.colorPlan.hdrType,
              onVideoSurfaceReady: (vSid: string, dSid: string) => {
                this.colorHost.onVideoSurfaceReady(vSid, dSid);
                if (this.colorPlan.surfaceKind === 'vpe') {
                  this.handleSurfaceAttached(vSid);
                }
              },
              onVideoSurfaceDestroyed: (vSid: string) => {
                this.colorHost.onVideoSurfaceDestroyed(vSid, this.avCtrl);
              },
              onColorInitFailed: (kind: 'vpe') => {
                this.handleColorPipelineFallback(kind);
              }
            })
              .width(this.renderVideoBox().w)
              .height(this.renderVideoBox().h)
          } else {
            XComponent({
              id: 'balabala_inapp_pip_surface',
              type: XComponentType.SURFACE,
              controller: this.xController
            })
              .width(this.renderVideoBox().w)
              .height(this.renderVideoBox().h)
              .backgroundColor('#000000')
              .hdrBrightness(this.colorPlan.hdrBrightness, this.colorPlan.hdrType)
              .onLoad(() => {
                applyOpaqueVideoSurfaceConfig(this.xController);
                this.surfaceId = this.xController.getXComponentSurfaceId();
                if (this.colorPlan.surfaceKind === 'direct') {
                  this.handleSurfaceAttached(this.surfaceId);
                }
              })
              .onDestroy(() => {
                const oldSid: string = this.surfaceId;
                this.surfaceId = '';
                if (this.avCtrl !== null) {
                  if (!this.systemPipActive && !this.avCtrl.hasLiveOrTransitioningPiP()) {
                    void this.avCtrl.teardownStandbyPiP();
                  }
                  this.avCtrl.markSurfaceDetached(oldSid);
                }
              })
          }

        SponsorSkipFadeOverlay({
          model: this.sponsorFadeModel,
          overlayId: 'pip_sponsor_skip_fade_veil'
        })

        if (this.shouldShowInAppPipDanmakuOverlay()) {
          DanmakuOverlay({
            isLive: this.payload.isLive === true,
            isPlaying: this.isPlaying,
            pausedForTransition: this.heroHidden || this.systemPipActive ||
              shouldFreezeDanmakuDuringBuffering(this.payload.isLive === true, this.isBuffering),
            compactPipMode: true,
            dmEnabled: this.shouldShowInAppPipDanmakuOverlay(),
            seekRevision: this.danmakuSeekRev,
            opacityLevel: this.dmPrefs.opacity,
            fontScale: this.dmPrefs.fontScale,
            displayArea: danmakuEffectiveArea(this.dmPrefs, this.payload.isLive === true),
            speedScale: this.dmPrefs.speed,
            lineHeightScale: this.dmPrefs.lineHeight,
            strokeStyle: this.dmPrefs.strokeStyle,
            strokeWidth: this.dmPrefs.strokeWidth,
            fontWeightMode: this.dmPrefs.fontWeight,
            fontFamily: this.dmPrefs.fontFamily,
            topMargin: resolvePipDanmakuTopMargin(this.dmPrefs.topMargin),
            bottomAvoid: 4,
            densityMode: this.dmPrefs.density,
            minWeight: this.dmPrefs.minWeight,
            adaptiveSize: this.dmPrefs.adaptiveSize,
            uniformWhite: this.dmPrefs.uniformWhite,
            liveShowUser: this.dmPrefs.liveShowUser,
            blockScroll: this.dmPrefs.blockScroll,
            blockTop: this.dmPrefs.blockTop,
            blockBottom: this.dmPrefs.blockBottom,
            blockColor: this.dmPrefs.blockColor,
            mergeDup: this.dmPrefs.mergeDup,
            mergeScaleOn: this.dmPrefs.mergeScaleOn,
            mergeThreshold: this.dmPrefs.mergeThreshold,
            mergeRate: this.dmPrefs.mergeRate,
            blockedWords: this.dmPrefs.blockedWords,
            blockedHashes: this.dmPrefs.blockedHashes,
            hitBridge: this.dmHitBridge
          })
            .id('pip_danmaku_overlay')
            .width('100%')
            .height('100%')
            .opacity(this.controlsShown ? 0.55 : 1.0)
            .hitTestBehavior(HitTestMode.None)
        }

        if (this.isBuffering && !this.controlsShown && !this.systemPipActive) {
          LoadingProgress().width(24).height(24).color('#FFFFFF')
        }

        if (!this.controlsShown && this.seekFeedbackLabel !== '' && !this.systemPipActive) {
          Text(this.seekFeedbackLabel)
            .id('pip_seek_badge_float')
            .fontSize(11)
            .fontWeight(FontWeight.Bold)
            .fontColor('#FFFFFF')
            .padding({ left: 8, right: 8, top: 3, bottom: 3 })
            .borderRadius(Tokens.rPill)
            .backgroundColor('#99000000')
            .hitTestBehavior(HitTestMode.None)
        }

        if (this.sleepModeMin !== 0 && !this.systemPipActive && !this.controlsShown) {
          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.timer'))
              .fontSize(9.5)
              .fontColor([Tokens.accent])
            Text(formatSleepBadgeText(this.sleepModeMin, this.sleepRemainSec, false))
              .fontSize(9.5)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .maxLines(1)
          }
          .id('pip_sleep_badge')
          .padding({ left: 6, right: 6, top: 2.5, bottom: 2.5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor('#8C000000')
          .position({ x: 6, y: 6 })
          .hitTestBehavior(HitTestMode.None)
        }

        if (this.controlsShown && !this.systemPipActive) {
          Column() {
            // 顶部栏：展开全屏 / 直播刷新 / 关闭
            if (this.useNativePipCtrlGlass()) {
              WithTheme({ colorMode: ThemeColorMode.DARK }) {
                Tabs({ barPosition: BarPosition.End }) {
                  TabContent() {
                    Column()
                      .width('100%')
                      .height('100%')
                      .backgroundColor(Color.Transparent)
                      .hitTestBehavior(HitTestMode.None)
                  }
                  .tabBar(this.pipTopBarTabBar())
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
                .height(this.controlLayout().topBarH)
                .clip(false)
                .backgroundColor(Color.Transparent)
                .hitTestBehavior(HitTestMode.Transparent)
              }
            } else {
              this.pipTopBarInner(false)
            }

            Blank()

            // 中央播控集群：按用户开关自由组合（极简单键 / 仅快进快退 / 仅上下集 / 全套 5 键）
            if (this.useNativePipCtrlGlass()) {
              WithTheme({ colorMode: ThemeColorMode.DARK }) {
                Tabs({ barPosition: BarPosition.End }) {
                  TabContent() {
                    Column()
                      .width('100%')
                      .height('100%')
                      .backgroundColor(Color.Transparent)
                      .hitTestBehavior(HitTestMode.None)
                  }
                  .tabBar(this.pipTransportClusterTabBar())
                }
                .vertical(false)
                .scrollable(false)
                .barOverlap(true)
                .barBackgroundColor(Color.Transparent)
                .barBackgroundBlurStyle(BlurStyle.NONE)
                .barWidth('100%')
                .barHeight('100%')
                .divider(null)
                .width((this.controlLayout().mode === 'live' || this.controlLayout().mode === 'minimal') ? 46 : '100%')
                .height(this.controlLayout().transportHostH)
                .clip(false)
                .backgroundColor(Color.Transparent)
                .hitTestBehavior(HitTestMode.Transparent)
              }
            } else {
              this.pipTransportClusterInner(false)
            }

            Blank()

            // 底部快进反馈 / 时间与集数角标（遵循用户「底部时间与集数信息」开关及小窗高度自适应）
            if (this.payload.isLive !== true &&
              (this.seekFeedbackLabel !== '' || (this.controlLayout().showFooter && (this.durationMs > 0 || this.queueStatus.indexLabel !== '')))) {
              Row({ space: 4 }) {
                if (this.seekFeedbackLabel !== '') {
                  Text(this.seekFeedbackLabel)
                    .id('pip_seek_badge')
                    .fontSize(this.controlLayout().footerFontSize)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#FFFFFF')
                    .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accent)
                }
                if (this.durationMs > 0 && (this.controlLayout().showFooter || this.seekFeedbackLabel !== '')) {
                  Text(Format.durationMs(this.currentMs) + ' / ' + Format.durationMs(this.durationMs))
                    .fontSize(this.controlLayout().footerFontSize)
                    .fontColor('#E6FFFFFF')
                    .maxLines(1)
                }
                Blank()
                if (this.controlLayout().showFooter && this.queueStatus.indexLabel !== '') {
                  Text(this.queueStatus.indexLabel)
                    .fontSize(this.controlLayout().footerFontSize)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#D9FFFFFF')
                    .maxLines(1)
                }
              }
              .id('pip_footer_info')
              .width('100%')
              .padding({ left: 8, right: 8, bottom: 3 })
              .alignItems(VerticalAlign.Center)
              .hitTestBehavior(HitTestMode.None)
            }

            // 底部极细进度条（叠加空降助手彩色片段标记）
            if (this.payload.isLive !== true && this.durationMs > 0) {
              Stack({ alignContent: Alignment.Start }) {
                Row().width('100%').height(2.5).backgroundColor('#4DFFFFFF')
                Row()
                  .width(Math.min(100, Math.max(0, Math.round((this.currentMs / this.durationMs) * 100))) + '%')
                  .height(2.5)
                  .backgroundColor(Tokens.accent)
                if (this.visiblePipSponsorBarSegments().length > 0) {
                  SponsorTrackSegmentsView({
                    segments: this.visiblePipSponsorBarSegments(),
                    progressRatio: 0,
                    trackThickness: 2.5,
                    thumbRadius: 0,
                    avoidThumb: false,
                    compactLine: true
                  })
                    .id('pip_sponsor_track_mini')
                    .width('100%')
                    .height(2.5)
                }
              }
              .width('100%')
              .height(2.5)
            }
          }
          .width('100%')
          .height('100%')
          .backgroundColor(this.isPipCtrlImmersiveActive() ? '#24000000' : '#33000000')
          .opacity(this.heroControlsOpacity)
        }
      }
      .width(this.cardWidth())
      .height(this.cardHeight())
      .borderRadius(InAppPipManager.CARD_RADIUS_VP)
      .backgroundColor('#000000')
      .clip(true)
      .border({ width: 1, color: '#4DFFFFFF' })
      .shadow({ radius: 22, color: '#59000000', offsetX: 0, offsetY: 8 })
      .position({ x: this.posX, y: this.posY })
      .scale({ x: this.closeFadeScale, y: this.closeFadeScale })
      .opacity((this.heroHidden || this.systemPipActive) ? 0 : this.closeFadeOpacity)
      .hitTestBehavior((this.heroHidden || this.systemPipActive || this.manualClosing) ? HitTestMode.None : HitTestMode.Default)
      .transition(this.pipTransition())
      .gesture(
        GestureGroup(GestureMode.Parallel,
          TapGesture({ count: 2 })
            .onAction(() => {
              if (Date.now() - this.lastControlClickTs < 420) {
                return;
              }
              Haptics.tick();
              const nextScale: number = this.pipScale < 1.2 ? 1.35 : 1.0;
              this.pipScale = nextScale;
              this.posX = this.clampX(this.posX, this.cardWidth());
              this.posY = this.clampY(this.posY, this.cardHeight());
              AppStorage.setOrCreate('inAppPipLastScale', nextScale);
            }),
          TapGesture({ count: 1 })
            .onAction(() => {
              if (Date.now() - this.lastControlClickTs < 180) {
                return;
              }
              this.controlsShown = !this.controlsShown;
              if (this.controlsShown) {
                this.scheduleHideControls();
              }
            }),
          PanGesture({ direction: PanDirection.All, distance: 4 })
            .onActionStart(() => {
              this.dragStartX = this.posX;
              this.dragStartY = this.posY;
            })
            .onActionUpdate((e: GestureEvent) => {
              this.posX = this.clampX(this.dragStartX + e.offsetX, this.cardWidth());
              this.posY = this.clampY(this.dragStartY + e.offsetY, this.cardHeight());
            })
            .onActionEnd(() => {
              AppStorage.setOrCreate('inAppPipLastX', this.posX);
              AppStorage.setOrCreate('inAppPipLastY', this.posY);
            }),
          PinchGesture({ fingers: 2 })
            .onActionStart(() => {
              this.pinchBaseScale = this.pipScale;
            })
            .onActionUpdate((e: GestureEvent) => {
              const nextS: number = Math.max(0.85, Math.min(1.55, this.pinchBaseScale * e.scale));
              this.pipScale = nextS;
              this.posX = this.clampX(this.posX, this.cardWidth());
              this.posY = this.clampY(this.posY, this.cardHeight());
              AppStorage.setOrCreate('inAppPipLastScale', nextS);
            })
        )
      )
      }
    }
    .width('100%')
    .height('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
