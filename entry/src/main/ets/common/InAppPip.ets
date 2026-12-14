import { Haptics } from './Haptics';
import { HeroRectVp } from './HeroTransition';
import { GLASS_STRENGTH_DEFAULT, Mat } from './Mat';
import { Motion } from './Motion';
import { SafeArea } from './SafeArea';
import { Toast } from './Toast';
import { Tokens } from './Tokens';
import { InAppPipPayload, LivePlayInfo, PlayerRouteParam, PlayStreamBundle, SponsorSegment } from './Types';
import { BiliVideoApi } from '../core/api/BiliVideoApi';
import { SponsorBlockApi, isSponsorSegmentHit, resolveSponsorAction } from '../core/api/SponsorBlockApi';
import { AvPlayerController, computeVideoRenderBox, PlayerCallbacks, VideoRenderBox } from '../core/player/AvPlayerController';
import { AppSettings, PrefsStore } from '../core/storage/PrefsStore';
import { PlayerPipSessionStore } from '../feature/player/PlayerPipSessionStore';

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
    const top: number = savedY !== undefined ? clampY(savedY) : Math.max(topInset + 20, safeH - h - bottomInset - 96);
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

  static close(): void {
    InAppPipManager.clearOpenHandoff(true);
    AppStorage.setOrCreate('inAppPipHeroHidden', false);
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
  @StorageLink('playbackRev') @Watch('onSettingsRev') playbackRev: number = 0;
  @StorageLink('topInset') @Watch('onViewportChanged') topInset: number = 40;
  @StorageLink('bottomInset') @Watch('onViewportChanged') bottomInset: number = 20;
  @StorageLink('winWidthVp') @Watch('onViewportChanged') winWidthVp: number = 412;
  @StorageLink('winHeightVp') @Watch('onViewportChanged') winHeightVp: number = 915;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('playerControlsImmersive') playerControlsImmersive: boolean = PrefsStore.settings().playerControlsImmersive;

  @State private posX: number = 180;
  @State private posY: number = 560;
  @State private pipScale: number = 1.0;
  @State private videoW: number = 16;
  @State private videoH: number = 9;
  @State private isPlaying: boolean = false;
  @State private isBuffering: boolean = true;
  @State private currentMs: number = 0;
  @State private durationMs: number = 0;
  @State private controlsShown: boolean = true;
  @State private isHdrActive: boolean = false;
  @State private systemPipActive: boolean = false;
  @State private suppressEnterAnim: boolean = false;
  @State private heroControlsOpacity: number = 1;

  private readonly wideGamutToken: string = SafeArea.newDarkToken('pip_hdr');

  private xController: XComponentController = new XComponentController();
  private avCtrl: AvPlayerController | null = null;
  private handoffBundle: PlayStreamBundle | null = null;
  private surfaceId: string = '';
  private dragStartX: number = 0;
  private dragStartY: number = 0;
  private pinchBaseScale: number = 1.0;
  private sponsorSegs: SponsorSegment[] = [];
  private activeKey: string = '';
  private playSeq: number = 0;
  private expanding: boolean = false;
  private pendingFgReturnAfterPipStop: boolean = false;
  private hideTimer: number = -1;
  private heroRevealGuardTimer: number = -1;

  aboutToAppear(): void {
    this.syncPositionForOpen();
    if (this.heroHidden) {
      this.suppressEnterAnim = true;
      this.heroControlsOpacity = 0;
      this.armHeroRevealGuardTimer();
    }
  }

  aboutToDisappear(): void {
    this.clearHideTimer();
    this.clearHeroRevealGuardTimer();
    void this.releasePlayer(true);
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
    }, 420);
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
        this.getUIContext().animateTo({ duration: 110, curve: Motion.std }, () => {
          this.heroControlsOpacity = 1;
        });
      } catch (_e) {
        this.heroControlsOpacity = 1;
      }
    }
    this.syncAutoSystemPiP();
  }

  private pipTransition(): TransitionEffect {
    if (!this.suppressEnterAnim) {
      return Motion.pillFloatTransition();
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.IDENTITY,
      TransitionEffect.OPACITY.animation({ duration: 120, curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.9, y: 0.9 }).animation({ duration: 120, curve: Motion.std }))
    );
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
    if (Math.abs(prevRatio - nextRatio) > 0.02) {
      this.onViewportChanged();
    }
  }

  private onAppForegroundResume(): void {
    if (this.payload === undefined || this.avCtrl === null) {
      return;
    }
    if (this.avCtrl.isPipActive()) {
      if (this.avCtrl.isPipRestoring()) {
        this.systemPipActive = false;
        this.pendingFgReturnAfterPipStop = true;
      } else {
        this.systemPipActive = true;
      }
      return;
    }
    this.pendingFgReturnAfterPipStop = false;
    this.systemPipActive = false;
    let liveSid: string = this.surfaceId;
    try {
      const queried: string = this.xController.getXComponentSurfaceId();
      if (queried !== '') {
        liveSid = queried;
        this.surfaceId = queried;
      }
    } catch (_se) {
    }
    void this.avCtrl.handleForegroundReturn(liveSid);
    this.syncAutoSystemPiP();
  }

  private onSettingsRev(): void {
    this.syncAutoSystemPiP();
  }

  private bindAvPipStateListener(ctrl: AvPlayerController, seq: number): void {
    ctrl.setPipStateListener((active: boolean, _reason: string) => {
      if (seq !== this.playSeq || this.avCtrl !== ctrl) {
        return;
      }
      this.systemPipActive = active;
      if (active) {
        this.pendingFgReturnAfterPipStop = false;
        this.clearHideTimer();
      } else {
        const pipSettled: boolean = !ctrl.isPipActive() && !ctrl.isPipRestoring();
        if (pipSettled) {
          SafeArea.scheduleSettledInsetsRefresh();
          if (this.pendingFgReturnAfterPipStop) {
            this.pendingFgReturnAfterPipStop = false;
            let liveSid: string = this.surfaceId;
            try {
              const queried: string = this.xController.getXComponentSurfaceId();
              if (queried !== '') {
                liveSid = queried;
                this.surfaceId = queried;
              }
            } catch (_se) {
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
      this.surfaceId !== '' &&
      this.isPlaying;
  }

  private syncAutoSystemPiP(): void {
    if (this.avCtrl === null || this.avCtrl.isDisposed()) {
      return;
    }
    if (this.systemPipActive || this.avCtrl.isPipActive() || this.avCtrl.isPipRestoring()) {
      return;
    }
    const enable: boolean = this.shouldArmAutoSystemPiP();
    void this.avCtrl.setAutoPiPEnabled(enable, enable ? this.xController : null, '');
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

  private scheduleHideControls(): void {
    this.clearHideTimer();
    this.hideTimer = setTimeout(() => {
      this.hideTimer = -1;
      if (this.isPlaying) {
        this.controlsShown = false;
      }
    }, 3200);
  }

  private onPayloadChanged(): void {
    const p: InAppPipPayload | undefined = this.payload;
    if (p === undefined) {
      this.activeKey = '';
      this.surfaceId = '';
      this.clearHideTimer();
      this.clearHeroRevealGuardTimer();
      this.suppressEnterAnim = false;
      this.heroControlsOpacity = 1;
      void this.releasePlayer(true);
      return;
    }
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
      this.controlsShown = true;
    } else {
      this.onViewportChanged();
    }
    const nextKey: string = p.bvid + '_' + p.cid + '_' + (p.roomId ?? 0) + '_' + this.rev;
    if (nextKey !== this.activeKey && this.surfaceId !== '') {
      this.activeKey = nextKey;
      void this.startPlayback(p);
    }
  }

  private async releasePlayer(invalidateSeq: boolean = true): Promise<void> {
    if (invalidateSeq) {
      this.playSeq += 1;
    }
    if (this.avCtrl !== null) {
      const old: AvPlayerController = this.avCtrl;
      this.avCtrl = null;
      old.setPipStateListener(null);
      old.silenceAndPauseNow(true);
      await old.release();
    }
    this.handoffBundle = null;
    this.isPlaying = false;
    this.isBuffering = false;
    this.isHdrActive = false;
    this.systemPipActive = false;
    SafeArea.leaveWideGamut(this.wideGamutToken);
  }

  private buildPipCallbacks(seq: number): PlayerCallbacks {
    return {
      onStateChange: (st: string) => {
        if (seq !== this.playSeq) {
          return;
        }
        this.isPlaying = st === 'playing';
        if (st === 'playing') {
          this.isBuffering = false;
          this.scheduleHideControls();
        }
        this.syncAutoSystemPiP();
      },
      onTimeUpdate: (ms: number) => {
        if (seq !== this.playSeq) {
          return;
        }
        this.currentMs = ms;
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
        this.isPlaying = false;
        this.controlsShown = true;
        this.syncAutoSystemPiP();
      },
      onError: () => {
        if (seq !== this.playSeq) {
          return;
        }
        this.isBuffering = false;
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
        const allow: boolean = isHdr && PrefsStore.settings().hdrPlayEnabled;
        this.isHdrActive = allow;
        if (allow) {
          SafeArea.enterWideGamut(this.wideGamutToken);
        } else {
          SafeArea.leaveWideGamut(this.wideGamutToken);
        }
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
      }
    };
  }

  private async startPlayback(p: InAppPipPayload, allowAdopt: boolean = true): Promise<void> {
    const seq: number = ++this.playSeq;
    const mediaKey: string = InAppPipManager.makeMediaKey(p.bvid, p.cid, p.roomId ?? 0, p.epId ?? 0);
    const adopted: InAppPipHandoff | null = allowAdopt ? InAppPipManager.claimOpenHandoff(mediaKey) : null;
    this.sponsorSegs = [];
    if (adopted !== null && !adopted.ctrl.isDisposed()) {
      if (this.avCtrl !== null) {
        await this.releasePlayer(false);
        if (seq !== this.playSeq || this.payload === undefined || this.surfaceId === '') {
          adopted.ctrl.silenceAndPauseNow(true);
          void adopted.ctrl.release();
          return;
        }
      }
      const ctrl: AvPlayerController = adopted.ctrl;
      this.avCtrl = ctrl;
      this.handoffBundle = adopted.bundle;
      const vw: number = ctrl.getVideoWidth();
      const vh: number = ctrl.getVideoHeight();
      if (vw > 0 && vh > 0) {
        this.applyVideoDimensions(vw, vh);
      }
      ctrl.rebindCallbacks(this.buildPipCallbacks(seq));
      this.bindAvPipStateListener(ctrl, seq);
      ctrl.updateSurface(this.surfaceId);
      const st: string = ctrl.getState();
      this.isPlaying = st === 'playing';
      this.isBuffering = st === 'initialized';
      const livePos: number = ctrl.getCurrentPosMs();
      this.currentMs = livePos > 0 ? livePos : p.startMs;
      const liveDur: number = ctrl.getCurrentDurationMs();
      this.durationMs = liveDur > 0 ? liveDur : (p.duration * 1000);
      const allowHdr: boolean = (adopted.isHdr || ctrl.isHdrActive()) && PrefsStore.settings().hdrPlayEnabled;
      this.isHdrActive = allowHdr;
      if (allowHdr) {
        SafeArea.enterWideGamut(this.wideGamutToken);
      } else {
        SafeArea.leaveWideGamut(this.wideGamutToken);
      }
      if (this.isPlaying) {
        this.scheduleHideControls();
      }
      ctrl.syncPipContentSize(this.videoW, this.videoH);
      this.syncAutoSystemPiP();
      const cfgAdopt: AppSettings = PrefsStore.settings();
      if (cfgAdopt.sponsorBlockOn && p.bvid !== '' && p.isLive !== true) {
        void SponsorBlockApi.fetchSegments(p.bvid, p.cid, cfgAdopt.sponsorActions).then((segs: SponsorSegment[]) => {
          if (seq === this.playSeq) {
            this.sponsorSegs = segs;
          }
        });
      }
      return;
    }

    this.isBuffering = true;
    this.currentMs = p.startMs;
    this.durationMs = p.duration * 1000;
    await this.releasePlayer(false);
    if (seq !== this.playSeq || this.payload === undefined || this.surfaceId === '') {
      return;
    }
    const ctrl: AvPlayerController = new AvPlayerController(this.buildPipCallbacks(seq));
    this.avCtrl = ctrl;
    this.bindAvPipStateListener(ctrl, seq);
    await ctrl.init(this.surfaceId);
    if (seq !== this.playSeq || this.avCtrl !== ctrl) {
      return;
    }
    ctrl.setMetadata(p.title, p.ownerName, p.cover, p.duration * 1000);

    if (p.isLive === true && (p.roomId ?? 0) > 0) {
      const liveInfo: LivePlayInfo = await BiliVideoApi.fetchLivePlayInfo(p.roomId ?? 0, PrefsStore.settings().liveQuality);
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

    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.sponsorBlockOn && p.bvid !== '') {
      void SponsorBlockApi.fetchSegments(p.bvid, p.cid, cfg.sponsorActions).then((segs: SponsorSegment[]) => {
        if (seq === this.playSeq) {
          this.sponsorSegs = segs;
        }
      });
    }

    let bundle: PlayStreamBundle | null = null;
    if (p.isBangumi === true && (p.epId ?? 0) > 0) {
      bundle = await BiliVideoApi.fetchBangumiPlayUrl(p.epId ?? 0, p.cid, p.quality);
    } else if (p.bvid !== '' && p.cid > 0) {
      bundle = await BiliVideoApi.fetchPlayUrl(p.bvid, p.cid, p.quality);
    }
    if (seq !== this.playSeq || this.avCtrl !== ctrl) {
      return;
    }
    this.handoffBundle = bundle;
    if (bundle !== null) {
      const fallbackQn: number = Math.min(p.quality, 64);
      const mp4Resolver = (): Promise<string> => BiliVideoApi.fetchDirectMp4Url(p.bvid, p.cid, fallbackQn);
      await ctrl.playBundle(bundle, p.quality, bundle.durlFallbackUrl, p.startMs, true, false, false, true, mp4Resolver);
    } else if (p.bvid !== '' && p.cid > 0) {
      const mp4: string = await BiliVideoApi.fetchDirectMp4Url(p.bvid, p.cid, 64);
      if (mp4 !== '' && seq === this.playSeq && this.avCtrl === ctrl) {
        await ctrl.loadDirectUrl(mp4, p.startMs, true);
      }
    }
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
        this.avCtrl.seekTo(s.endSec * 1000);
        Toast.info('小窗空降已跳过：' + s.label);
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
    this.expanding = true;
    Haptics.tap();
    const livePos: number = this.avCtrl !== null ? this.avCtrl.getCurrentPosMs() : 0;
    const resumeMs: number = livePos > 1000 ? livePos : (this.currentMs > 1000 ? this.currentMs : p.startMs);
    this.clearHideTimer();
    try {
      if (this.avCtrl !== null && this.avCtrl.canSeamlessHandoff()) {
        const liveCtrl: AvPlayerController = this.avCtrl;
        const bundleSnap: PlayStreamBundle | null = this.handoffBundle;
        const hdrSnap: boolean = this.isHdrActive;
        this.playSeq += 1;
        this.avCtrl = null;
        this.handoffBundle = null;
        this.isPlaying = false;
        this.isBuffering = false;
        this.isHdrActive = false;
        this.systemPipActive = false;
        SafeArea.leaveWideGamut(this.wideGamutToken);
        liveCtrl.setPipStateListener(null);
        await (liveCtrl.isPipActive() ? liveCtrl.stopPiP() : liveCtrl.teardownStandbyPiP());
        liveCtrl.detachCallbacks();
        const key: string = InAppPipManager.makeMediaKey(p.bvid, p.cid, p.roomId ?? 0, p.epId ?? 0);
        InAppPipManager.stashExpandHandoff(key, liveCtrl, bundleSnap, hdrSnap);
      } else {
        await this.releasePlayer(true);
      }
      InAppPipManager.close();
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
        isLive: p.isLive,
        roomId: p.roomId,
        isBangumi: p.isBangumi,
        seasonId: p.seasonId,
        epId: p.epId,
        videoWidth: this.videoW,
        videoHeight: this.videoH,
        is360: p.is360,
        fromInAppPip: true
      };
      this.onExpand(routeParam);
    } finally {
      this.expanding = false;
    }
  }

  private isPipCtrlImmersiveActive(): boolean {
    return this.glassStrength >= 0 && this.playerControlsImmersive && this.hdsOn && this.materialQuality !== 'smooth';
  }

  private useNativePipCtrlGlass(): boolean {
    return this.isPipCtrlImmersiveActive() && Mat.useNativeGlass(this.hdsOn, true, this.materialQuality);
  }

  private handlePipClose(): void {
    Haptics.soft();
    const saveMs: number = this.avCtrl !== null
      ? Math.max(this.currentMs, this.avCtrl.getCurrentPosMs())
      : this.currentMs;
    if (this.payload !== undefined && this.payload.isLive !== true && this.payload.bvid !== '' &&
      saveMs > 2000 && !PrefsStore.settings().incognitoMode) {
      PrefsStore.saveProgressSec(this.payload.bvid, saveMs / 1000);
      AppStorage.setOrCreate('mineAssetsTick', Date.now());
      AppStorage.setOrCreate('mineHistoryTick', Date.now());
      void BiliVideoApi.reportHeartbeat(this.payload.bvid, this.payload.cid, saveMs / 1000).then(() => {
        AppStorage.setOrCreate('mineHistoryTick', Date.now());
      });
    }
    if (this.payload !== undefined) {
      PlayerPipSessionStore.clearSnapshot(
        InAppPipManager.makeMediaKey(this.payload.bvid, this.payload.cid, this.payload.roomId ?? 0, this.payload.epId ?? 0)
      );
    }
    this.clearHideTimer();
    this.pendingFgReturnAfterPipStop = false;
    void this.releasePlayer(true);
    InAppPipManager.close();
  }

  @Builder
  pipTopBarInner(inScope: boolean) {
    Row({ space: 4 }) {
      Text(this.payload !== undefined && this.payload.isLive === true
        ? '直播小窗'
        : (this.payload !== undefined ? this.payload.title : ''))
        .fontSize(10)
        .fontColor('#E6FFFFFF')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      if (this.payload !== undefined && this.payload.isLive === true) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
            .fontSize(12)
            .fontColor([Mat.videoCtrlIcon(
              this.isPipCtrlImmersiveActive(),
              inScope,
              this.materialQuality,
              '#FFFFFF',
              this.glassStrength
            )])
        }
        .id('pip_refresh_btn')
        .width(22)
        .height(22)
        .borderRadius(11)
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
        .onClick(() => {
          if (this.payload !== undefined) {
            Haptics.tick();
            void this.startPlayback(this.payload, false);
          }
        })
      }

      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.arrow_up_left_and_arrow_down_right'))
          .fontSize(12)
          .fontColor([Mat.videoCtrlIcon(
            this.isPipCtrlImmersiveActive(),
            inScope,
            this.materialQuality,
            '#FFFFFF',
            this.glassStrength
          )])
      }
      .id('pip_expand_btn')
      .width(22)
      .height(22)
      .borderRadius(11)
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
      .onClick(() => {
        void this.handleExpand();
      })

      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(12)
          .fontColor([Mat.videoCtrlIcon(
            this.isPipCtrlImmersiveActive(),
            inScope,
            this.materialQuality,
            '#FFFFFF',
            this.glassStrength
          )])
      }
      .id('pip_close_btn')
      .width(22)
      .height(22)
      .borderRadius(11)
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
      .onClick(() => {
        this.handlePipClose();
      })
    }
    .width('100%')
    .padding({ left: 8, right: 6, top: 6, bottom: inScope ? 6 : 0 })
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
  pipCenterPlayInner(inScope: boolean) {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph(this.isPlaying ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
        .fontSize(18)
        .fontColor([Mat.videoCtrlIcon(
          this.isPipCtrlImmersiveActive(),
          inScope,
          this.materialQuality,
          '#FFFFFF',
          this.glassStrength
        )])
    }
    .id('pip_play_pause_btn')
    .width(34)
    .height(34)
    .borderRadius(17)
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
    .onClick(() => {
      Haptics.tap();
      if (this.avCtrl !== null) {
        this.avCtrl.togglePlayPause();
      }
      this.scheduleHideControls();
    })
  }

  @Builder
  pipCenterPlayTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Stack({ alignContent: Alignment.Center }) {
        this.pipCenterPlayInner(true)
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
          XComponent({
            id: 'balabala_inapp_pip_surface',
            type: XComponentType.SURFACE,
            controller: this.xController
          })
            .width(this.renderVideoBox().w)
            .height(this.renderVideoBox().h)
            .hdrBrightness(this.isHdrActive ? 1.0 : 0.0)
          .onLoad(() => {
            this.surfaceId = this.xController.getXComponentSurfaceId();
            if (this.payload !== undefined) {
              const nextKey: string = this.payload.bvid + '_' + this.payload.cid + '_' + (this.payload.roomId ?? 0) + '_' + this.rev;
              if (nextKey !== this.activeKey) {
                this.activeKey = nextKey;
                void this.startPlayback(this.payload, true);
              } else if (this.avCtrl !== null) {
                this.avCtrl.updateSurface(this.surfaceId);
                void this.avCtrl.handleForegroundReturn(this.surfaceId);
                this.syncAutoSystemPiP();
              }
            }
          })
          .onDestroy(() => {
            const oldSid: string = this.surfaceId;
            this.surfaceId = '';
            if (this.avCtrl !== null) {
              if (!this.systemPipActive) {
                void this.avCtrl.teardownStandbyPiP();
              }
              this.avCtrl.markSurfaceDetached(oldSid);
            }
          })

        if (this.isBuffering && !this.systemPipActive) {
          LoadingProgress().width(24).height(24).color('#FFFFFF')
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
                .height(34)
                .clip(false)
                .backgroundColor(Color.Transparent)
                .hitTestBehavior(HitTestMode.Transparent)
              }
            } else {
              this.pipTopBarInner(false)
            }

            Blank()

            // 中央播放/暂停键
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
                  .tabBar(this.pipCenterPlayTabBar())
                }
                .vertical(false)
                .scrollable(false)
                .barOverlap(true)
                .barBackgroundColor(Color.Transparent)
                .barBackgroundBlurStyle(BlurStyle.NONE)
                .barWidth('100%')
                .barHeight('100%')
                .divider(null)
                .width(46)
                .height(46)
                .clip(false)
                .backgroundColor(Color.Transparent)
                .hitTestBehavior(HitTestMode.Transparent)
              }
            } else {
              this.pipCenterPlayInner(false)
            }

            Blank()

            // 底部极细进度条
            if (this.payload.isLive !== true && this.durationMs > 0) {
              Stack({ alignContent: Alignment.Start }) {
                Row().width('100%').height(2.5).backgroundColor('#4DFFFFFF')
                Row()
                  .width(Math.min(100, Math.max(0, Math.round((this.currentMs / this.durationMs) * 100))) + '%')
                  .height(2.5)
                  .backgroundColor(Tokens.accent)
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
      .opacity((this.heroHidden || this.systemPipActive) ? 0 : 1)
      .hitTestBehavior((this.heroHidden || this.systemPipActive) ? HitTestMode.None : HitTestMode.Default)
      .transition(this.pipTransition())
      .gesture(
        GestureGroup(GestureMode.Parallel,
          TapGesture({ count: 2 })
            .onAction(() => {
              Haptics.tick();
              const nextScale: number = this.pipScale < 1.2 ? 1.35 : 1.0;
              this.pipScale = nextScale;
              this.posX = this.clampX(this.posX, this.cardWidth());
              this.posY = this.clampY(this.posY, this.cardHeight());
              AppStorage.setOrCreate('inAppPipLastScale', nextScale);
            }),
          TapGesture({ count: 1 })
            .onAction(() => {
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
