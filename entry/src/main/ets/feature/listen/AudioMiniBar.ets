import { CommonModifier } from '@kit.ArkUI';
import { isCompactWidth, resolvePagePad } from '../../common/Adaptive';
import {
  BOTTOM_BAR_MASK_DEFAULT,
  BottomBarBackdrop,
  BottomBarMaskStyle
} from '../../common/Chrome';
import { isShellDockAutoCollapsed, resolveSubPageAudioBottomMaskHeightVp } from '../../common/SafeAreaReservePolicy';
import {
  DOCK_BOTTOM_OFFSET_DEFAULT,
  DOCK_FOLLOW_SYSTEM_SCALE_DEFAULT,
  DOCK_FOLLOW_SYSTEM_HEIGHT_DEFAULT,
  resolveDockBaseOrbSizeVp,
  resolveDockBottomMarginVp,
  resolveDockCompactViewport
} from '../../common/DockConfig';
import { TABLET_NAV_MODE_BOTTOM, isShellSideRailActive } from '../../common/TabletNavPolicy';
import { Haptics } from '../../common/Haptics';
import {
  FLOATING_GLASS_INVERT_DEFAULT,
  FloatingGlassInvertMode,
  GLASS_DOCK_ON_DEFAULT,
  GLASS_STRENGTH_DEFAULT,
  Mat,
  resolveRegionGlassActive
} from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from '../../common/Motion';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import { PlayerRouteParam } from '../../common/Types';
import { AudioPlayerManager } from '../../core/player/AudioPlayerManager';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  formatAudioMiniBarSubtitle,
  resolveAudioMiniBarTapAction
} from '../player/PlayerAudioModeRules';
import {
  AUDIO_MINI_BAR_DOCK_GAP_VP,
  AudioMiniBarGeometry,
  AudioPlayerExpandPose,
  allowsAudioMiniBarOnRoute,
  computeAudioMiniBarGeometry,
  computeAudioMiniSwipeExpandProgress,
  computeAudioPlayerExpandPose,
  resolveAudioMiniRingValue,
  shouldCommitAudioMiniSwipeExpand,
  shouldCommitAudioRightOrbSwipeExpand,
  shouldKeepAudioMiniBarMounted
} from './AudioMiniBarRules';
import {
  AudioMiniOrbBounds,
  AudioMiniOrbCommitResult,
  AudioMiniOrbDragSession,
  beginAudioMiniOrbDrag,
  commitAudioMiniOrbDrag,
  computeAudioMiniOrbBounds,
  computeAudioMiniRestingBottom,
  createIdleAudioMiniOrbDragSession,
  updateAudioMiniOrbDrag
} from './AudioMiniOrbDragHelper';
import { AudioQueueSheetView } from './AudioQueueSheetView';

const MINI_AUTO_COLLAPSE_MS: number = 6500;

/**
 * 全局悬浮迷你音频播放控件（挂载于 Index 根页面顶层，脱离视频播放页独立常驻）：
 * - 默认模式（audioMiniRightMode = false）：参考华为音乐官方样式收窄纵向高度（44/46/48vp），
 *   悬停于底栏胶囊正上方，集成环形播放进度播放/暂停键、当前播放列表半屏快捷按钮、下一首与关闭键；
 *   支持点击平滑形变展开与上滑跟手展开至全屏音乐台（动效可由「听视频播控栏展开动效」开关自由控制）；
 * - 右侧迷你模式（audioMiniRightMode = true）：收起为屏幕右侧边缘圆形迷你悬浮球，带环形播放进度与状态角标，
 *   支持上下拖动调位并记忆、点击或左滑向左展开紧凑播控胶囊（播放/暂停进度环 · 播放列表 · 下一首 · 关闭 · 收起），
 *   点空白区域、点收起键、右滑或空闲后自动收起，支持上滑直接展开全屏音乐台；
 * - 进入视频播放页、Story 竖屏连刷、全屏或大图预览时自动隐退，完整兼容沉浸光感液态玻璃与经典实色双皮肤、深浅色与 AMOLED 纯黑。
 */
@Component
export struct AudioMiniBar {
  @StorageLink('audioActive') @Watch('onMiniContextChanged') audioActive: boolean = false;
  @StorageLink('audioPlaying') audioPlaying: boolean = false;
  @StorageLink('audioBuffering') audioBuffering: boolean = false;
  @StorageLink('audioError') audioError: string = '';
  @StorageLink('audioTitle') audioTitle: string = '';
  @StorageLink('audioArtist') audioArtist: string = '';
  @StorageLink('audioCover') audioCover: string = '';
  @StorageLink('audioIsLive') audioIsLive: boolean = false;
  @StorageLink('audioPosMs') audioPosMs: number = 0;
  @StorageLink('audioDurMs') audioDurMs: number = 0;
  @StorageLink('audioQualityLabel') audioQualityLabel: string = '音频';
  @StorageLink('audioPlayerSheetOpen') @Watch('onMiniContextChanged') audioPlayerSheetOpen: boolean = false;
  @StorageLink(StorageKeys.AUDIO_VIDEO_RETURN_MODE) @Watch('onMiniContextChanged') audioVideoReturnMode: boolean = false;
  @StorageLink(StorageKeys.AUDIO_MINI_EXPAND_REQ) @Watch('onExpandReqChanged') audioMiniExpandReq: number = 0;
  @StorageLink(StorageKeys.AUDIO_MINI_RIGHT_MODE) @Watch('onMiniContextChanged') audioMiniRightMode: boolean =
    PrefsStore.settings().audioMiniRightMode;
  @StorageLink(StorageKeys.AUDIO_MINI_RIGHT_Y_RATIO) @Watch('onMiniRatioChanged') audioMiniRightYRatio: number =
    PrefsStore.settings().audioMiniRightYRatio;
  @StorageLink(StorageKeys.AUDIO_MINI_EXPAND_ANIM_ON) audioMiniExpandAnimOn: boolean =
    PrefsStore.settings().audioMiniExpandAnimOn;
  @StorageLink(StorageKeys.AUDIO_PLAYER_EXPAND_PROGRESS) audioExpandProgress: number = 0;
  @StorageLink(StorageKeys.AUDIO_PLAYER_EXPAND_DRAGGING) audioExpandDragging: boolean = false;

  @StorageLink('navStackDepth') @Watch('onMiniContextChanged') navStackDepth: number = 0;
  @StorageLink('navTopRoute') @Watch('onMiniContextChanged') navTopRoute: string = '';
  @StorageLink('playerFullscreenActive') @Watch('onMiniContextChanged') playerFullscreenActive: boolean = false;
  @StorageLink('bigImg') @Watch('onMiniContextChanged') bigImg: string = '';
  @StorageLink('dockWidth') @Watch('onDockLayoutChanged') dockWidth: string = 'auto';
  @StorageLink(StorageKeys.SHELL_TAB) @Watch('onDockLayoutChanged') shellTab: number = 0;
  @StorageLink(StorageKeys.DOCK_ALWAYS_SHOW) @Watch('onDockLayoutChanged') dockAlwaysShow: boolean = false;
  @StorageLink('dockAutoHide') @Watch('onDockLayoutChanged') dockAutoHide: boolean = false;
  @StorageLink('dockHidden') @Watch('onDockLayoutChanged') dockHidden: boolean = false;
  @StorageLink(StorageKeys.DOCK_BOTTOM_OFFSET_VP) @Watch('onDockLayoutChanged') dockBottomOffsetVp: number = DOCK_BOTTOM_OFFSET_DEFAULT;
  @StorageLink(StorageKeys.DOCK_FOLLOW_SYSTEM_SCALE) @Watch('onDockLayoutChanged') dockFollowSystemScale: boolean = DOCK_FOLLOW_SYSTEM_SCALE_DEFAULT;
  @StorageLink(StorageKeys.DOCK_FOLLOW_SYSTEM_HEIGHT) @Watch('onDockLayoutChanged') dockFollowSystemHeight: boolean = DOCK_FOLLOW_SYSTEM_HEIGHT_DEFAULT;
  @StorageLink(StorageKeys.EFFECTIVE_UI_SCALE) @Watch('onViewportMetricsChanged') effectiveUiScale: number = 1.0;
  @StorageLink(StorageKeys.TABLET_NAV_MODE) @Watch('onDockLayoutChanged') tabletNavMode: string = TABLET_NAV_MODE_BOTTOM;

  @StorageLink('topInset') @Watch('onViewportMetricsChanged') topInset: number = 40;
  @StorageLink('bottomInset') @Watch('onViewportMetricsChanged') bottomInset: number = 20;
  @StorageLink('winWidthVp') @Watch('onViewportMetricsChanged') winWidthVp: number = 390;
  @StorageLink('winHeightVp') @Watch('onViewportMetricsChanged') winHeightVp: number = 844;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.FLOATING_GLASS_INVERT_MODE) floatingGlassInvertMode: FloatingGlassInvertMode = FLOATING_GLASS_INVERT_DEFAULT;
  @StorageLink(StorageKeys.GLASS_DOCK_ON) glassDockOn: boolean = GLASS_DOCK_ON_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink(StorageKeys.BOTTOM_BAR_MASK_STYLE) bottomBarMaskStyle: BottomBarMaskStyle = BOTTOM_BAR_MASK_DEFAULT;

  onOpenVideo: (p: PlayerRouteParam) => void = () => {};

  @State private miniExpanded: boolean = false;
  @State private deferVideoBar: boolean = false;
  private videoBarSeq: number = 0;
  private videoReturnActive: boolean = false;
  @State private queueSheetOpen: boolean = false;
  @State private draggingMini: boolean = false;
  @State private pressingMini: boolean = false;
  @State private dragTranslateY: number = 0;
  @State private orbRestingBottomVp: number = -1;

  private readonly miniBarModifier: CommonModifier = new CommonModifier().clip(false);
  private readonly miniOrbModifier: CommonModifier = new CommonModifier().clip(false);
  private readonly miniExpandedModifier: CommonModifier = new CommonModifier().clip(false);
  private collapseTimer: number = -1;
  private dragResetTimer: number = -1;
  private swipeResetTimer: number = -1;
  private dragMoved: boolean = false;
  private swipeMoved: boolean = false;
  private swipeExpandActive: boolean = false;
  private dragSession: AudioMiniOrbDragSession = createIdleAudioMiniOrbDragSession();
  private touchDownGlobalY: number = Number.NaN;
  private dockAnimUntilMs: number = 0;
  private pendingAutoExpand: boolean = false;
  private lastHandledExpandReq: number = 0;

  aboutToAppear(): void {
    this.videoReturnActive = this.audioActive && this.audioVideoReturnMode;
    this.deferVideoBar = false;
    this.orbRestingBottomVp = this.miniRestingBottom();
    this.syncMiniAnchorToStorage();
  }

  private isDockGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassDockOn);
  }

  aboutToDisappear(): void {
    this.videoBarSeq += 1;
    this.clearCollapseTimer();
    this.clearDragResetTimer();
    this.clearSwipeResetTimer();
    this.resetTransientDragState();
    this.resetSwipeExpandState();
  }

  private clearCollapseTimer(): void {
    if (this.collapseTimer >= 0) {
      clearTimeout(this.collapseTimer);
      this.collapseTimer = -1;
    }
  }

  private clearDragResetTimer(): void {
    if (this.dragResetTimer >= 0) {
      clearTimeout(this.dragResetTimer);
      this.dragResetTimer = -1;
    }
  }

  private clearSwipeResetTimer(): void {
    if (this.swipeResetTimer >= 0) {
      clearTimeout(this.swipeResetTimer);
      this.swipeResetTimer = -1;
    }
  }

  private resetSwipeExpandState(): void {
    this.clearSwipeResetTimer();
    if (this.swipeExpandActive) {
      this.swipeExpandActive = false;
      AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_EXPAND_DRAGGING, false);
    }
    this.swipeMoved = false;
  }

  private resetTransientDragState(): void {
    this.clearDragResetTimer();
    this.dragSession = createIdleAudioMiniOrbDragSession();
    this.draggingMini = false;
    this.pressingMini = false;
    this.dragTranslateY = 0;
    this.dragMoved = false;
    this.touchDownGlobalY = Number.NaN;
  }

  private barGeo(): AudioMiniBarGeometry {
    return computeAudioMiniBarGeometry(
      this.winWidthVp,
      this.winHeightVp,
      this.barWidth(),
      this.miniRightMargin()
    );
  }

  private syncMiniAnchorToStorage(): void {
    const geo: AudioMiniBarGeometry = this.barGeo();
    const anchorBottom: number = this.audioMiniRightMode
      ? this.orbLayoutBottom()
      : this.resolvedBottomOffset();
    AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_MINI_ANCHOR_BOTTOM, anchorBottom);
    AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_MINI_ANCHOR_HEIGHT, geo.heightVp);
  }

  private openQueueSheet(): void {
    if (this.miniExpanded) {
      this.closeMiniExpanded();
    }
    this.queueSheetOpen = true;
  }

  private queueSheetOptions(): SheetOptions {
    const opts: SheetOptions = Mat.sheetOpts(
      this.hdsOn,
      SheetSize.MEDIUM,
      () => {
        this.queueSheetOpen = false;
      },
      false,
      true,
      false,
      this.glassStrength
    );
    opts.detents = [SheetSize.MEDIUM, SheetSize.LARGE];
    return opts;
  }

  private onExpandReqChanged(): void {
    if (this.audioMiniExpandReq <= 0 || this.audioMiniExpandReq === this.lastHandledExpandReq) {
      return;
    }
    this.lastHandledExpandReq = this.audioMiniExpandReq;
    if (!this.audioMiniRightMode) {
      return;
    }
    if (this.shouldShow()) {
      this.pendingAutoExpand = false;
      this.openMiniExpanded();
    } else {
      this.pendingAutoExpand = true;
    }
  }

  private openMiniPrimaryTarget(): void {
    this.syncMiniAnchorToStorage();
    if (resolveAudioMiniBarTapAction(this.audioVideoReturnMode) === 'open_video') {
      const param: PlayerRouteParam | null = AudioPlayerManager.shared().consumeVideoReturnToPlayer();
      if (param !== null) {
        this.onOpenVideo(param);
        return;
      }
    }
    AppStorage.setOrCreate('audioPlayerSheetOpen', true);
  }

  private startSwipeExpand(e: GestureEvent): void {
    if (this.queueSheetOpen) {
      return;
    }
    this.clearSwipeResetTimer();
    this.swipeMoved = true;
    this.swipeExpandActive = true;
    this.syncMiniAnchorToStorage();
    if (this.audioMiniExpandAnimOn) {
      const progress: number = computeAudioMiniSwipeExpandProgress(e.offsetY, this.winHeightVp);
      AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_EXPAND_PROGRESS, progress);
      AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_EXPAND_DRAGGING, true);
    }
  }

  private updateSwipeExpand(e: GestureEvent): void {
    if (!this.swipeExpandActive || !this.audioMiniExpandAnimOn) {
      return;
    }
    const progress: number = computeAudioMiniSwipeExpandProgress(e.offsetY, this.winHeightVp);
    AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_EXPAND_PROGRESS, progress);
  }

  private endSwipeExpand(e: GestureEvent, fromRightCapsule: boolean): void {
    if (!this.swipeExpandActive) {
      return;
    }
    this.swipeExpandActive = false;
    const commit: boolean = shouldCommitAudioMiniSwipeExpand(e.offsetY, e.velocityY, this.winHeightVp);
    if (commit) {
      Haptics.tap();
      if (fromRightCapsule) {
        this.closeMiniExpanded();
      }
      // 先提交打开态再释放拖拽态，保证 Index 在单次原子切换中衔接弹簧续展，零回弹闪断
      AppStorage.setOrCreate('audioPlayerSheetOpen', true);
    }
    if (this.audioMiniExpandAnimOn) {
      AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_EXPAND_DRAGGING, false);
    }
    this.clearSwipeResetTimer();
    this.swipeResetTimer = setTimeout(() => {
      this.swipeResetTimer = -1;
      this.swipeMoved = false;
    }, 90);
  }

  private cancelSwipeExpand(): void {
    if (!this.swipeExpandActive) {
      return;
    }
    this.swipeExpandActive = false;
    if (this.audioMiniExpandAnimOn) {
      AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_EXPAND_DRAGGING, false);
    }
    this.swipeMoved = false;
  }

  // 仅推迟新接续的播控条首绘，音频照常接管。避开返回首帧中胶囊隐式动画触发的全页测量。
  private syncVideoBarMount(): void {
    const returning: boolean = this.audioActive && this.audioVideoReturnMode;
    if (returning === this.videoReturnActive) {
      return;
    }
    this.videoReturnActive = returning;
    const seq: number = ++this.videoBarSeq;
    this.deferVideoBar = returning && Motion.remainingTransitionMs('player_hero_pop') > 0;
    if (this.deferVideoBar) {
      void Motion.awaitTransitionSettle(520).then(() => {
        if (seq !== this.videoBarSeq) {
          return;
        }
        this.deferVideoBar = false;
        if (this.pendingAutoExpand && this.audioMiniRightMode && this.shouldShow()) {
          this.pendingAutoExpand = false;
          this.openMiniExpanded();
        }
      });
    }
  }

  private onMiniContextChanged(): void {
    this.syncVideoBarMount();
    if (this.miniExpanded) {
      this.miniExpanded = false;
    }
    if (this.queueSheetOpen && (!this.audioActive || this.audioPlayerSheetOpen || !this.isBaseVisible())) {
      this.queueSheetOpen = false;
    }
    this.resetTransientDragState();
    this.clearCollapseTimer();
    this.dockAnimUntilMs = 0;
    this.orbRestingBottomVp = this.miniRestingBottom();
    if (this.pendingAutoExpand && this.audioMiniRightMode && this.shouldShow()) {
      this.pendingAutoExpand = false;
      this.openMiniExpanded();
    } else if (!this.audioActive) {
      this.pendingAutoExpand = false;
      this.resetSwipeExpandState();
    }
  }

  private onMiniRatioChanged(): void {
    if (this.draggingMini) {
      return;
    }
    this.dockAnimUntilMs = 0;
    this.orbRestingBottomVp = this.miniRestingBottom();
  }

  private onViewportMetricsChanged(): void {
    if (this.draggingMini) {
      this.resetTransientDragState();
    }
    this.dockAnimUntilMs = 0;
    this.orbRestingBottomVp = this.miniRestingBottom();
  }

  private onDockLayoutChanged(): void {
    if (this.draggingMini) {
      return;
    }
    const nextBottom: number = this.miniRestingBottom();
    if (this.orbRestingBottomVp < 0 || !this.shouldShow() || !this.audioMiniRightMode) {
      this.dockAnimUntilMs = 0;
      this.orbRestingBottomVp = nextBottom;
      return;
    }
    if (nextBottom === this.orbRestingBottomVp) {
      return;
    }
    const anim: AnimateParam = Motion.isFlagship(this.motionMode)
      ? Motion.baseElastic(0, this.animationSpeed)
      : Motion.readingOpts(this.animationSpeed);
    this.dockAnimUntilMs = Date.now() + Motion.scaleDuration(480, this.animationSpeed, 220);
    try {
      this.getUIContext().animateTo(anim, () => {
        this.orbRestingBottomVp = nextBottom;
      });
    } catch (_e) {
      this.dockAnimUntilMs = 0;
      this.orbRestingBottomVp = nextBottom;
    }
  }

  private scheduleAutoCollapse(): void {
    this.clearCollapseTimer();
    this.collapseTimer = setTimeout(() => {
      this.collapseTimer = -1;
      this.miniExpanded = false;
    }, MINI_AUTO_COLLAPSE_MS);
  }

  private openMiniExpanded(): void {
    this.miniExpanded = true;
    this.scheduleAutoCollapse();
  }

  private closeMiniExpanded(): void {
    this.clearCollapseTimer();
    if (this.miniExpanded) {
      this.miniExpanded = false;
    }
  }

  private isBaseVisible(): boolean {
    if (!this.audioActive || this.playerFullscreenActive || this.bigImg !== '') {
      return false;
    }
    return allowsAudioMiniBarOnRoute(this.navTopRoute, this.audioVideoReturnMode);
  }

  private shouldShow(): boolean {
    if (this.deferVideoBar) {
      return false;
    }
    return shouldKeepAudioMiniBarMounted(
      this.isBaseVisible(),
      this.audioPlayerSheetOpen,
      this.audioExpandDragging,
      this.audioExpandProgress,
      this.audioMiniExpandAnimOn
    );
  }

  private resolvedBottomOffset(): number {
    const compact: boolean = resolveDockCompactViewport(
      this.winWidthVp,
      this.winHeightVp,
      this.effectiveUiScale,
      this.dockFollowSystemScale
    );
    if (this.navStackDepth > 0 || isShellDockAutoCollapsed(this.dockAutoHide, this.dockAlwaysShow, this.dockHidden, this.shellTab) ||
      isShellSideRailActive(this.tabletNavMode, this.winWidthVp)) {
      return Math.max(10, this.bottomInset + 10);
    }
    const orbSize: number = resolveDockBaseOrbSizeVp(this.dockWidth, compact, this.dockFollowSystemHeight);
    const dockMargin: number = resolveDockBottomMarginVp(this.bottomInset, compact, this.dockBottomOffsetVp);
    return dockMargin + orbSize + AUDIO_MINI_BAR_DOCK_GAP_VP;
  }

  private progressRatio(): number {
    if (this.audioIsLive || this.audioDurMs <= 0) {
      return 0;
    }
    return Math.max(0, Math.min(1, this.audioPosMs / this.audioDurMs));
  }

  private subtitleText(): string {
    return formatAudioMiniBarSubtitle(
      this.audioError,
      this.audioBuffering,
      this.audioArtist,
      this.audioQualityLabel,
      this.audioVideoReturnMode,
      this.audioPlaying,
      this.audioIsLive
    );
  }

  private barWidth(): number {
    const pad: number = resolvePagePad(this.winWidthVp);
    const avail: number = Math.max(260, this.winWidthVp - pad * 2);
    return Math.min(avail, 520);
  }

  private miniOrbSize(): number {
    const compact: boolean = isCompactWidth(this.winWidthVp) || (this.winHeightVp > 100 && this.winHeightVp < 460);
    if (compact) {
      return 48;
    }
    if (this.winWidthVp >= 600) {
      return 54;
    }
    return 52;
  }

  private miniRightMargin(): number {
    if (this.winWidthVp >= 600) {
      return Math.max(14, resolvePagePad(this.winWidthVp));
    }
    return isCompactWidth(this.winWidthVp) ? 10 : 12;
  }

  private miniSafeMinBottom(): number {
    if (this.navStackDepth > 0 || isShellDockAutoCollapsed(this.dockAutoHide, this.dockAlwaysShow, this.dockHidden, this.shellTab)) {
      return Math.max(18, this.bottomInset + 18);
    }
    return this.resolvedBottomOffset() + 8;
  }

  private miniOrbBounds(): AudioMiniOrbBounds {
    return computeAudioMiniOrbBounds(
      this.winHeightVp,
      this.topInset,
      this.miniOrbSize(),
      this.miniSafeMinBottom()
    );
  }

  private miniRestingBottom(): number {
    return computeAudioMiniRestingBottom(this.miniOrbBounds(), this.audioMiniRightYRatio);
  }

  private orbLayoutBottom(): number {
    if (this.orbRestingBottomVp >= 0) {
      return this.orbRestingBottomVp;
    }
    return this.miniRestingBottom();
  }

  private miniOrbVisualScale(): number {
    if (this.draggingMini) {
      return 1.07;
    }
    if (this.pressingMini) {
      return 0.94;
    }
    return 1.0;
  }

  private extractTouchWindowY(ev: TouchEvent): number {
    if (ev.touches !== undefined && ev.touches.length > 0) {
      const t: TouchObject | undefined = ev.touches[0];
      if (t !== undefined && Number.isFinite(t.windowY) && (t.windowX > 0 || t.windowY > 0)) {
        return t.windowY;
      }
    }
    return Number.NaN;
  }

  private extractGestureGlobalY(e: GestureEvent): number {
    if (e.fingerList !== undefined && e.fingerList.length > 0) {
      const f: FingerInfo | undefined = e.fingerList[0];
      if (f !== undefined && Number.isFinite(f.globalY) && (f.globalX > 0 || f.globalY > 0)) {
        return f.globalY;
      }
    }
    return Number.NaN;
  }

  private startMiniDrag(e: GestureEvent): void {
    const bounds: AudioMiniOrbBounds = this.miniOrbBounds();
    // 严格先按静止位置公式求当前真实起点，严禁先置 draggingMini=true 再读位置
    const startBottom: number = computeAudioMiniRestingBottom(bounds, this.audioMiniRightYRatio);
    if (Date.now() < this.dockAnimUntilMs || this.orbRestingBottomVp !== startBottom) {
      this.dockAnimUntilMs = 0;
      try {
        this.getUIContext().animateTo({ duration: 0 }, () => {
          this.orbRestingBottomVp = startBottom;
        });
      } catch (_err) {
        this.orbRestingBottomVp = startBottom;
      }
    }
    const eventGlobalY: number = this.extractGestureGlobalY(e);
    const eventOffsetY: number = Number.isFinite(e.offsetY) ? e.offsetY : 0;
    const session: AudioMiniOrbDragSession = beginAudioMiniOrbDrag(
      bounds,
      startBottom,
      this.touchDownGlobalY,
      eventGlobalY,
      eventOffsetY
    );
    this.dragSession = session;
    this.dragTranslateY = session.translateY;
    this.dragMoved = session.moved;
    this.draggingMini = true;
  }

  private updateMiniDrag(e: GestureEvent): void {
    if (!this.dragSession.active) {
      return;
    }
    const bounds: AudioMiniOrbBounds = this.miniOrbBounds();
    const eventGlobalY: number = this.extractGestureGlobalY(e);
    const eventOffsetY: number = Number.isFinite(e.offsetY) ? e.offsetY : Number.NaN;
    const next: AudioMiniOrbDragSession = updateAudioMiniOrbDrag(
      this.dragSession,
      bounds,
      eventGlobalY,
      eventOffsetY
    );
    this.dragSession = next;
    this.dragTranslateY = next.translateY;
    this.dragMoved = next.moved;
  }

  private commitMiniDrag(e?: GestureEvent): void {
    if (!this.dragSession.active) {
      this.resetTransientDragState();
      return;
    }
    const bounds: AudioMiniOrbBounds = this.miniOrbBounds();
    const eventGlobalY: number = e !== undefined ? this.extractGestureGlobalY(e) : Number.NaN;
    const eventOffsetY: number = (e !== undefined && Number.isFinite(e.offsetY)) ? e.offsetY : Number.NaN;
    const commit: AudioMiniOrbCommitResult = commitAudioMiniOrbDrag(
      this.dragSession,
      bounds,
      eventGlobalY,
      eventOffsetY
    );
    // 同一帧内将 GPU translateY 无动画回零并同步落地布局底边距，视觉位置 0vp 跳变、零弹簧回弹
    this.dragSession = createIdleAudioMiniOrbDragSession();
    this.dockAnimUntilMs = 0;
    this.draggingMini = false;
    this.pressingMini = false;
    this.touchDownGlobalY = Number.NaN;
    this.dragTranslateY = 0;
    this.orbRestingBottomVp = commit.finalBottom;
    if (commit.didMove) {
      Haptics.soft();
      if (commit.positionChanged) {
        PrefsStore.saveAudioMiniRightYRatio(commit.ratio);
      }
      this.dragMoved = true;
      this.clearDragResetTimer();
      this.dragResetTimer = setTimeout(() => {
        this.dragResetTimer = -1;
        this.dragMoved = false;
      }, 90);
    } else {
      this.dragMoved = false;
    }
  }

  private cancelMiniDrag(): void {
    this.resetTransientDragState();
    this.dockAnimUntilMs = 0;
    this.orbRestingBottomVp = this.miniRestingBottom();
  }

  private orbBadgeRingColor(): string {
    if (this.themeDark) {
      return this.pureBlackDark ? '#000000' : '#141820';
    }
    return '#FFFFFF';
  }

  private ringTrackColor(): ResourceColor {
    if (this.isDockGlassOn()) {
      return this.themeDark ? '#30FFFFFF' : '#1E000000';
    }
    return Tokens.line;
  }

  private rightExpandTransition(): TransitionEffect {
    if (!this.audioMiniExpandAnimOn) {
      return TransitionEffect.IDENTITY;
    }
    const enterAnim: AnimateParam = Motion.flagshipSnappy(0, this.animationSpeed);
    const startScaleX: number = Motion.isFlagship(this.motionMode) ? 0.64 : 0.86;
    const exitFade: AnimateParam = Motion.fadeOpts(110, this.animationSpeed);
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation(Motion.fadeOpts(140, this.animationSpeed))
        .combine(TransitionEffect.scale({ x: startScaleX, y: 0.90, centerX: '100%', centerY: '50%' }).animation(enterAnim))
        .combine(TransitionEffect.translate({ x: Motion.isFlagship(this.motionMode) ? 14 : 6 }).animation(enterAnim)),
      TransitionEffect.OPACITY.animation(exitFade)
        .combine(TransitionEffect.scale({ x: 0.80, y: 0.94, centerX: '100%', centerY: '50%' })
          .animation(exitFade))
    );
  }

  @Builder
  queueSheetBuilder() {
    AudioQueueSheetView({
      idPrefix: 'audio_mini_queue',
      showPadding: true,
      onClose: () => {
        this.queueSheetOpen = false;
      }
    })
  }

  @Builder
  miniBarCapsule() {
    Row({ space: 8 }) {
      // 左侧紧凑圆形专辑封面（对齐华为音乐轻盈比例，不加黑底遮挡封面主体）
      Stack({ alignContent: Alignment.Center }) {
        if (this.audioCover !== '') {
          Image(this.audioCover)
            .width(this.barGeo().coverSizeVp)
            .height(this.barGeo().coverSizeVp)
            .borderRadius(this.barGeo().coverSizeVp / 2)
            .objectFit(ImageFit.Cover)
        } else {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.headphones'))
              .fontSize(15)
              .maxFontScale(1.1)
              .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
          }
          .width(this.barGeo().coverSizeVp)
          .height(this.barGeo().coverSizeVp)
          .borderRadius(this.barGeo().coverSizeVp / 2)
          .backgroundColor(this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
        }
      }
      .width(this.barGeo().coverRingSizeVp)
      .height(this.barGeo().coverRingSizeVp)
      .borderRadius(this.barGeo().coverRingSizeVp / 2)
      .flexShrink(0)
      .border({
        width: 1.2,
        color: this.audioError !== ''
          ? Tokens.err
          : (this.audioPlaying
            ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            : (this.isDockGlassOn()
              ? (this.themeDark ? '#38FFFFFF' : '#24000000')
              : Tokens.line))
      })

      // 中部精炼双行曲名与副标题（高对比自动适配深浅色与沉浸光感）
      Column({ space: 1 }) {
        Text(this.audioTitle !== '' ? this.audioTitle : '未命名音频')
          .fontSize(this.barGeo().titleFontSizeVp)
          .maxFontScale(1.14)
          .fontWeight(FontWeight.Medium)
          .fontColor(Mat.floatingFg(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(this.subtitleText())
          .fontSize(this.barGeo().subtitleFontSizeVp)
          .maxFontScale(1.12)
          .fontColor(this.audioError !== ''
            ? Tokens.err
            : Mat.floatingSubFg(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .alignItems(HorizontalAlign.Start)

      // 右侧华为音乐风格播控组：环形进度播放/暂停 · 播放列表 · 下一首 · 关闭
      Row({ space: 3 }) {
        // 播放/暂停键 + 集成环形进度圈（参照华为音乐官方迷你条）
        Stack({ alignContent: Alignment.Center }) {
          if (!this.audioIsLive && this.audioDurMs > 0) {
            Progress({
              value: resolveAudioMiniRingValue(this.audioIsLive, this.audioPosMs, this.audioDurMs),
              total: 1000,
              type: ProgressType.Ring
            })
              .width(this.barGeo().playBtnSizeVp)
              .height(this.barGeo().playBtnSizeVp)
              .color(this.audioError !== '' ? Tokens.err : (this.accentRev >= 0 ? Tokens.accent : Tokens.accent))
              .backgroundColor(this.ringTrackColor())
              .style({ strokeWidth: 2.0, shadow: false })
              .hitTestBehavior(HitTestMode.None)
          } else {
            Row()
              .width(this.barGeo().playBtnSizeVp)
              .height(this.barGeo().playBtnSizeVp)
              .borderRadius(this.barGeo().playBtnSizeVp / 2)
              .border({
                width: 1.6,
                color: this.audioPlaying
                  ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                  : this.ringTrackColor()
              })
              .hitTestBehavior(HitTestMode.None)
          }

          if (this.audioBuffering) {
            LoadingProgress()
              .width(15)
              .height(15)
              .color(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
          } else {
            SymbolGlyph(this.audioPlaying ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
              .fontSize(this.barGeo().playIconSizeVp)
              .maxFontScale(1.12)
              .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
              .margin({ left: this.audioPlaying ? 0 : 1 })
              .symbolEffect(Motion.replaceEffect(), this.audioPlaying ? 1 : 0)
          }
        }
        .id('audio_mini_play_pause_btn')
        .width(this.barGeo().playBtnSizeVp)
        .height(this.barGeo().playBtnSizeVp)
        .borderRadius(this.barGeo().playBtnSizeVp / 2)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
        .accessibilityText(this.audioPlaying ? '暂停播放' : '继续播放')
        .onClick(() => {
          Haptics.tap();
          AudioPlayerManager.shared().togglePlayPause();
        })

        // 播放列表快捷按钮（参照华为音乐官方入口，直接拉起当前队列半模态）
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.music_note_list'))
            .fontSize(this.barGeo().actionIconSizeVp)
            .maxFontScale(1.12)
            .fontColor([Mat.floatingIcon(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode)])
        }
        .id('audio_mini_playlist_btn')
        .width(this.barGeo().actionBtnSizeVp)
        .height(this.barGeo().actionBtnSizeVp)
        .borderRadius(this.barGeo().actionBtnSizeVp / 2)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
        .accessibilityText('播放列表')
        .onClick(() => {
          Haptics.tap();
          this.openQueueSheet();
        })

        if (this.barGeo().showNextBtn) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.forward_end_fill'))
              .fontSize(this.barGeo().actionIconSizeVp - 1.5)
              .maxFontScale(1.12)
              .fontColor([Mat.floatingIcon(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode)])
          }
          .id('audio_mini_next_btn')
          .width(this.barGeo().actionBtnSizeVp)
          .height(this.barGeo().actionBtnSizeVp)
          .borderRadius(this.barGeo().actionBtnSizeVp / 2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
          .accessibilityText('下一首')
          .onClick(() => {
            Haptics.tap();
            void AudioPlayerManager.shared().playNext(false);
          })
        }

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(this.barGeo().closeIconSizeVp)
            .maxFontScale(1.12)
            .fontColor([Mat.floatingSubIcon(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode)])
        }
        .id('audio_mini_close_btn')
        .width(this.barGeo().closeBtnSizeVp)
        .height(this.barGeo().closeBtnSizeVp)
        .borderRadius(this.barGeo().closeBtnSizeVp / 2)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
        .accessibilityText('关闭音频播控条')
        .onClick(() => {
          Haptics.soft();
          this.queueSheetOpen = false;
          AudioPlayerManager.shared().stopAndDismiss();
        })
      }
      .alignItems(VerticalAlign.Center)
      .flexShrink(0)
    }
    .id('audio_mini_bar_capsule')
    .width('100%')
    .height('100%')
    .padding({ left: this.barGeo().horizontalPadLeftVp, right: this.barGeo().horizontalPadRightVp })
    .alignItems(VerticalAlign.Center)
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.floatingBg(this.isDockGlassOn(), true, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.floatingEffect(this.isDockGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
    .border(Mat.floatingBorder(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
    .shadow(Mat.floatingShadow(this.isDockGlassOn(), true, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.dockCapsule(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, this.floatingGlassInvertMode))
    .onClick(() => {
      if (this.swipeMoved) {
        return;
      }
      Haptics.tap();
      this.openMiniPrimaryTarget();
    })
    .gesture(
      PanGesture({ direction: PanDirection.Up, distance: 6 })
        .onActionStart((e: GestureEvent) => {
          this.startSwipeExpand(e);
        })
        .onActionUpdate((e: GestureEvent) => {
          this.updateSwipeExpand(e);
        })
        .onActionEnd((e: GestureEvent) => {
          this.endSwipeExpand(e, false);
        })
        .onActionCancel(() => {
          this.cancelSwipeExpand();
        })
    )
  }

  @Builder
  rightMiniOrb() {
    Stack({ alignContent: Alignment.Center }) {
      // 环形播放进度（非直播且已知时长时实时描边）
      if (!this.audioIsLive && this.audioDurMs > 0) {
        Progress({
          value: Math.round(this.progressRatio() * 1000),
          total: 1000,
          type: ProgressType.Ring
        })
          .width(this.miniOrbSize() - 4)
          .height(this.miniOrbSize() - 4)
          .color(this.audioError !== '' ? Tokens.err : (this.accentRev >= 0 ? Tokens.accent : Tokens.accent))
          .backgroundColor(this.isDockGlassOn()
            ? (this.themeDark ? '#33FFFFFF' : '#1F000000')
            : Tokens.line)
          .style({ strokeWidth: 2.2, shadow: false })
          .hitTestBehavior(HitTestMode.None)
      }

      // 中央圆形专辑封面（无封面时展示主题耳机占位）
      Stack({ alignContent: Alignment.Center }) {
        if (this.audioCover !== '') {
          Image(this.audioCover)
            .width(this.miniOrbSize() - 10)
            .height(this.miniOrbSize() - 10)
            .borderRadius((this.miniOrbSize() - 10) / 2)
            .objectFit(ImageFit.Cover)
        } else {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.headphones'))
              .fontSize(18)
              .maxFontScale(1.12)
              .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
          }
          .width(this.miniOrbSize() - 10)
          .height(this.miniOrbSize() - 10)
          .borderRadius((this.miniOrbSize() - 10) / 2)
          .backgroundColor(this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
        }

        if (this.audioBuffering) {
          Stack({ alignContent: Alignment.Center }) {
            LoadingProgress()
              .width(15)
              .height(15)
              .color('#FFFFFF')
          }
          .width(24)
          .height(24)
          .borderRadius(12)
          .backgroundColor('#990B0D12')
        } else if (this.audioError !== '') {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.exclamationmark_circle_fill'))
              .fontSize(13)
              .maxFontScale(1.1)
              .fontColor(['#FFFFFF'])
          }
          .width(22)
          .height(22)
          .borderRadius(11)
          .backgroundColor('#CCEF4444')
        } else if (!this.audioPlaying) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.play_fill'))
              .fontSize(11)
              .maxFontScale(1.1)
              .fontColor(['#FFFFFF'])
              .margin({ left: 1.5 })
          }
          .width(22)
          .height(22)
          .borderRadius(11)
          .backgroundColor('#990B0D12')
        }
      }
      .width(this.miniOrbSize() - 10)
      .height(this.miniOrbSize() - 10)
      .borderRadius((this.miniOrbSize() - 10) / 2)
      .border({
        width: (this.audioIsLive || this.audioDurMs <= 0) ? 1.5 : 0,
        color: this.audioError !== ''
          ? Tokens.err
          : (this.audioPlaying
            ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            : (this.isDockGlassOn()
              ? (this.themeDark ? '#38FFFFFF' : '#24000000')
              : Tokens.line))
      })
      .hitTestBehavior(HitTestMode.None)

      // 正在播放时的右下角主题音符小徽标（保持封面主体清晰可辨）
      if (this.audioPlaying && !this.audioBuffering && this.audioError === '') {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.music_fill'))
            .fontSize(8.5)
            .maxFontScale(1.08)
            .fontColor([Tokens.accentInk])
        }
        .width(16)
        .height(16)
        .borderRadius(8)
        .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
        .border({ width: 1.5, color: this.orbBadgeRingColor() })
        .position({ x: this.miniOrbSize() - 17, y: this.miniOrbSize() - 17 })
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
    .borderRadius(this.miniOrbSize() / 2)
    .backgroundColor(Mat.floatingBg(this.isDockGlassOn(), true, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.floatingEffect(this.isDockGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
    .border(Mat.floatingBorder(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
    .shadow(Mat.floatingShadow(this.isDockGlassOn(), true, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.dockCapsule(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, this.floatingGlassInvertMode))
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  rightMiniExpandedCapsule() {
    Row({ space: 5 }) {
      // 左侧封面与曲目信息区：点击进入全屏音乐台并自动收起悬浮条
      Row({ space: 7 }) {
        Stack({ alignContent: Alignment.Center }) {
          if (this.audioCover !== '') {
            Image(this.audioCover)
              .width(this.barGeo().coverSizeVp - 2)
              .height(this.barGeo().coverSizeVp - 2)
              .borderRadius((this.barGeo().coverSizeVp - 2) / 2)
              .objectFit(ImageFit.Cover)
          } else {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.headphones'))
                .fontSize(14)
                .maxFontScale(1.1)
                .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
            }
            .width(this.barGeo().coverSizeVp - 2)
            .height(this.barGeo().coverSizeVp - 2)
            .borderRadius((this.barGeo().coverSizeVp - 2) / 2)
            .backgroundColor(this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
          }
        }
        .width(this.barGeo().coverSizeVp)
        .height(this.barGeo().coverSizeVp)
        .borderRadius(this.barGeo().coverSizeVp / 2)
        .flexShrink(0)
        .border({
          width: 1.2,
          color: this.audioPlaying
            ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            : (this.isDockGlassOn()
              ? (this.themeDark ? '#38FFFFFF' : '#24000000')
              : Tokens.line)
        })

        Column({ space: 1 }) {
          Text(this.audioTitle !== '' ? this.audioTitle : '未命名音频')
            .fontSize(12.5)
            .maxFontScale(1.14)
            .fontWeight(FontWeight.Medium)
            .fontColor(Mat.floatingFg(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(this.subtitleText())
            .fontSize(10)
            .maxFontScale(1.12)
            .fontColor(this.audioError !== ''
              ? Tokens.err
              : Mat.floatingSubFg(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .layoutWeight(1)
        .constraintSize({ minWidth: 0 })
        .alignItems(HorizontalAlign.Start)
      }
      .id('audio_mini_right_open_btn')
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .height('100%')
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        if (this.swipeMoved) {
          return;
        }
        Haptics.tap();
        this.closeMiniExpanded();
        this.openMiniPrimaryTarget();
      })

      // 右侧播控按钮组（环形进度播放/暂停 · 播放列表 · 下一首 · 关闭 · 收起至右侧）
      Row({ space: 2 }) {
        Stack({ alignContent: Alignment.Center }) {
          if (!this.audioIsLive && this.audioDurMs > 0) {
            Progress({
              value: resolveAudioMiniRingValue(this.audioIsLive, this.audioPosMs, this.audioDurMs),
              total: 1000,
              type: ProgressType.Ring
            })
              .width(30)
              .height(30)
              .color(this.audioError !== '' ? Tokens.err : (this.accentRev >= 0 ? Tokens.accent : Tokens.accent))
              .backgroundColor(this.ringTrackColor())
              .style({ strokeWidth: 1.9, shadow: false })
              .hitTestBehavior(HitTestMode.None)
          } else {
            Row()
              .width(30)
              .height(30)
              .borderRadius(15)
              .border({
                width: 1.5,
                color: this.audioPlaying
                  ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
                  : this.ringTrackColor()
              })
              .hitTestBehavior(HitTestMode.None)
          }

          if (this.audioBuffering) {
            LoadingProgress()
              .width(14)
              .height(14)
              .color(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
          } else {
            SymbolGlyph(this.audioPlaying ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
              .fontSize(13.5)
              .maxFontScale(1.12)
              .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
              .margin({ left: this.audioPlaying ? 0 : 1 })
              .symbolEffect(Motion.replaceEffect(), this.audioPlaying ? 1 : 0)
          }
        }
        .id('audio_mini_right_play_pause_btn')
        .width(30)
        .height(30)
        .borderRadius(15)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
        .accessibilityText(this.audioPlaying ? '暂停播放' : '继续播放')
        .onClick(() => {
          Haptics.tap();
          this.scheduleAutoCollapse();
          AudioPlayerManager.shared().togglePlayPause();
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.music_note_list'))
            .fontSize(15)
            .maxFontScale(1.12)
            .fontColor([Mat.floatingIcon(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode)])
        }
        .id('audio_mini_right_playlist_btn')
        .width(26)
        .height(26)
        .borderRadius(13)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
        .accessibilityText('播放列表')
        .onClick(() => {
          Haptics.tap();
          this.openQueueSheet();
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.forward_end_fill'))
            .fontSize(14)
            .maxFontScale(1.12)
            .fontColor([Mat.floatingIcon(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode)])
        }
        .width(26)
        .height(26)
        .borderRadius(13)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
        .accessibilityText('下一首')
        .onClick(() => {
          Haptics.tap();
          this.scheduleAutoCollapse();
          void AudioPlayerManager.shared().playNext(false);
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(11.5)
            .maxFontScale(1.12)
            .fontColor([Mat.floatingSubIcon(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode)])
        }
        .id('audio_mini_right_close_btn')
        .width(24)
        .height(24)
        .borderRadius(12)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
        .accessibilityText('停止并关闭音频播放')
        .onClick(() => {
          Haptics.soft();
          this.queueSheetOpen = false;
          this.closeMiniExpanded();
          AudioPlayerManager.shared().stopAndDismiss();
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(12)
            .maxFontScale(1.12)
            .fontColor([Mat.floatingIcon(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode)])
        }
        .id('audio_mini_collapse_btn')
        .width(24)
        .height(24)
        .borderRadius(12)
        .backgroundColor(this.themeDark ? '#1AFFFFFF' : '#12000000')
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
        .accessibilityText('收起为右侧迷你悬浮球')
        .onClick(() => {
          Haptics.soft();
          this.closeMiniExpanded();
        })
      }
      .alignItems(VerticalAlign.Center)
      .flexShrink(0)
    }
    .id('audio_mini_right_expanded')
    .width('100%')
    .height('100%')
    .padding({ left: 7, right: 6 })
    .alignItems(VerticalAlign.Center)
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.floatingBg(this.isDockGlassOn(), true, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.floatingEffect(this.isDockGlassOn(), true, false, this.themeDark, this.materialQuality, this.glassStrength))
    .border(Mat.floatingBorder(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
    .shadow(Mat.floatingShadow(this.isDockGlassOn(), true, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.dockCapsule(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, this.floatingGlassInvertMode))
    .gesture(
      GestureGroup(
        GestureMode.Exclusive,
        PanGesture({ direction: PanDirection.Right, distance: 12 })
          .onActionEnd((e: GestureEvent) => {
            if (e.offsetX > 32) {
              Haptics.soft();
              this.closeMiniExpanded();
            }
          }),
        PanGesture({ direction: PanDirection.Up, distance: 10 })
          .onActionStart((e: GestureEvent) => {
            this.startSwipeExpand(e);
          })
          .onActionUpdate((e: GestureEvent) => {
            this.updateSwipeExpand(e);
          })
          .onActionEnd((e: GestureEvent) => {
            this.endSwipeExpand(e, true);
          })
          .onActionCancel(() => {
            this.cancelSwipeExpand();
          })
      )
    )
  }

  private currentMiniExpandPose(): AudioPlayerExpandPose {
    const geo: AudioMiniBarGeometry = this.barGeo();
    return computeAudioPlayerExpandPose(
      this.audioExpandProgress,
      this.winHeightVp,
      this.resolvedBottomOffset(),
      geo.heightVp,
      this.audioMiniExpandAnimOn,
      Motion.isFlagship(this.motionMode)
    );
  }

  build() {
    if (this.audioActive) {
      Stack({ alignContent: Alignment.Bottom }) {
        if (this.shouldShow()) {
          if (this.audioMiniRightMode) {
            Stack({ alignContent: Alignment.BottomEnd }) {
              // 展开态下点击外部任意空白区域即刻收起为右侧迷你球，收起态不挂载以 100% 透传页面触控
              if (this.miniExpanded) {
                Column()
                  .width('100%')
                  .height('100%')
                  .backgroundColor(Color.Transparent)
                  .hitTestBehavior(HitTestMode.Block)
                  .onClick(() => {
                    this.closeMiniExpanded();
                  })
              }

              if (this.miniExpanded) {
                Stack() {
                  Tabs({ barPosition: BarPosition.End, barModifier: this.miniExpandedModifier }) {
                    TabContent() {
                      Column()
                        .width('100%')
                        .height('100%')
                        .backgroundColor(Color.Transparent)
                        .hitTestBehavior(HitTestMode.None)
                    }
                    .tabBar(this.rightMiniExpandedCapsule())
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
                  .height('100%')
                  .clip(false)
                  .expandSafeArea([], [])
                  .backgroundColor(Color.Transparent)
                }
                .width(this.barGeo().rightExpandedWidthVp)
                .height(this.barGeo().rightExpandedHeightVp)
                .clip(false)
                .backgroundColor(Color.Transparent)
                .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)
                .margin({ right: this.miniRightMargin(), bottom: this.orbLayoutBottom() })
                .transition(this.rightExpandTransition())
              } else {
                Stack({ alignContent: Alignment.Center }) {
                  // 内层纯视觉缩放容器：与外层手势宿主及位移节点彻底解耦，避免 scale 干扰 PanGesture 坐标与距离判定
                  Stack() {
                    Tabs({ barPosition: BarPosition.End, barModifier: this.miniOrbModifier }) {
                      TabContent() {
                        Column()
                          .width('100%')
                          .height('100%')
                          .backgroundColor(Color.Transparent)
                          .hitTestBehavior(HitTestMode.None)
                      }
                      .tabBar(this.rightMiniOrb())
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
                    .height('100%')
                    .clip(false)
                    .expandSafeArea([], [])
                    .backgroundColor(Color.Transparent)
                    .hitTestBehavior(HitTestMode.None)
                  }
                  .width('100%')
                  .height('100%')
                  .clip(false)
                  .backgroundColor(Color.Transparent)
                  .scale({ x: this.miniOrbVisualScale(), y: this.miniOrbVisualScale() })
                  .animation(Motion.flagshipSnappy(0, this.animationSpeed))
                  .hitTestBehavior(HitTestMode.None)
                }
                .id('audio_mini_right_orb')
                .width(this.miniOrbSize())
                .height(this.miniOrbSize())
                .clip(false)
                .backgroundColor(Color.Transparent)
                .hitTestBehavior(HitTestMode.Block)
                .accessibilityText(this.audioTitle !== ''
                  ? ('音频悬浮球，' + this.audioTitle + '，点击或左滑展开播控，上下拖动调整位置')
                  : '音频悬浮球，点击或左滑展开播控，上下拖动调整位置')
                .margin({ right: this.miniRightMargin(), bottom: this.orbLayoutBottom() })
                .translate({ x: 0, y: this.dragTranslateY })
                .transition(Motion.fabTransition(this.motionMode, this.animationSpeed))
                .onTouch((ev: TouchEvent) => {
                  if (ev.type === TouchType.Down) {
                    this.pressingMini = true;
                    this.touchDownGlobalY = this.extractTouchWindowY(ev);
                  } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
                    this.pressingMini = false;
                    if (!this.draggingMini) {
                      this.touchDownGlobalY = Number.NaN;
                    }
                  }
                })
                .gesture(
                  GestureGroup(
                    GestureMode.Exclusive,
                    PanGesture({ direction: PanDirection.Vertical, distance: 4 })
                      .onActionStart((e: GestureEvent) => {
                        this.startMiniDrag(e);
                      })
                      .onActionUpdate((e: GestureEvent) => {
                        this.updateMiniDrag(e);
                      })
                      .onActionEnd((e: GestureEvent) => {
                        this.commitMiniDrag(e);
                      })
                      .onActionCancel(() => {
                        this.cancelMiniDrag();
                      }),
                    PanGesture({ direction: PanDirection.Left, distance: 10 })
                      .onActionEnd((e: GestureEvent) => {
                        if (shouldCommitAudioRightOrbSwipeExpand(e.offsetX, e.velocityX)) {
                          Haptics.tap();
                          this.openMiniExpanded();
                        }
                      }),
                    TapGesture({ count: 1 })
                      .onAction(() => {
                        if (this.dragMoved || this.draggingMini) {
                          return;
                        }
                        Haptics.tap();
                        this.openMiniExpanded();
                      })
                  )
                )
              }
            }
            .width('100%')
            .height('100%')
            .opacity(this.currentMiniExpandPose().miniBarOpacity)
            .hitTestBehavior(this.miniExpanded ? HitTestMode.Default : HitTestMode.None)
          } else {
            Stack({ alignContent: Alignment.Bottom }) {
              // 二级页悬浮底部音频横条时，按底部栏遮罩样式在播控条正下方铺设背底（主壳页由 ShellPage 统一铺底防双层叠加）
              if (this.navStackDepth > 0 && this.bottomBarMaskStyle !== 'none') {
                BottomBarBackdrop({
                  maskHeightVp: resolveSubPageAudioBottomMaskHeightVp(this.bottomBarMaskStyle, this.bottomInset)
                })
                  .id('audio_mini_subpage_bottom_backdrop')
                  .opacity(this.currentMiniExpandPose().miniBarOpacity)
                  .hitTestBehavior(HitTestMode.None)
                  .zIndex(0)
              }
              // 紧贴迷你音频条尺寸的横向 Tabs BarPosition.End 承载宿主：与下方 Dock 共享 API 26 原生 ImmersiveMaterial 液态折射作用域
              Stack() {
                Tabs({ barPosition: BarPosition.End, barModifier: this.miniBarModifier }) {
                  TabContent() {
                    Column()
                      .width('100%')
                      .height('100%')
                      .backgroundColor(Color.Transparent)
                      .hitTestBehavior(HitTestMode.None)
                  }
                  .tabBar(this.miniBarCapsule())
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
                .height('100%')
                .clip(false)
                .expandSafeArea([], [])
                .backgroundColor(Color.Transparent)
              }
              .width(this.barWidth())
              .height(this.barGeo().heightVp)
              .clip(false)
              .backgroundColor(Color.Transparent)
              .hitTestBehavior(HitTestMode.BLOCK_HIERARCHY)
              .margin({ bottom: this.resolvedBottomOffset() })
              .opacity(this.currentMiniExpandPose().miniBarOpacity)
              .translate({ x: 0, y: this.currentMiniExpandPose().miniBarTranslateY })
              .scale({
                x: this.currentMiniExpandPose().miniBarScale,
                y: this.currentMiniExpandPose().miniBarScale
              })
              .animation(this.audioExpandDragging
                ? null
                : (Motion.isFlagship(this.motionMode)
                  ? Motion.baseElastic(0, this.animationSpeed)
                  : Motion.readingOpts(this.animationSpeed)))
              .transition(Motion.pillFloatTransition(this.animationSpeed))
            }
            .width('100%')
            .height('100%')
            .hitTestBehavior(HitTestMode.None)
          }
        }

        // 独立 0x0 锚点承载当前播放列表半模态（底部条与右侧悬浮球共用，关闭右侧胶囊时不会意外卸载）
        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.queueSheetOpen, this.queueSheetBuilder(), this.queueSheetOptions())
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.None)
    }
  }
}
