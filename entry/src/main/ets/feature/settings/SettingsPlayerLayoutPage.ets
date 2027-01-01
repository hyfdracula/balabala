import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  BottomRowOrderMode,
  CTRL_SCALE_PCT_DEFAULT,
  CTRL_SCALE_PCT_MAX,
  CTRL_SCALE_PCT_MIN,
  CTRL_SCALE_QUICK_STEPS,
  ControlChromeStyle,
  ControlSlotPlacement,
  DanmakuCountPlacement,
  FLOAT_CLOCK_EDGE_AUTO,
  FLOAT_CLOCK_EDGE_MAX,
  FLOAT_CLOCK_EDGE_MIN,
  FS_BOTTOM_PAD_MAX,
  FS_BOTTOM_PAD_MIN,
  FS_BOTTOM_SIDE_AUTO,
  FS_CTRL_SCALE_FOLLOW,
  FS_SIDE_PAD_DEFAULT,
  FS_SIDE_PAD_MAX,
  FS_SIDE_PAD_MIN,
  FS_TOP_PAD_AUTO,
  FS_TOP_PAD_MAX,
  FS_TOP_PAD_MIN,
  FsClockFloatCorner,
  FsStatusPosMode,
  LOCK_EDGE_PAD_MAX,
  LOCK_EDGE_PAD_MIN,
  LOCK_POS_Y_MAX,
  LOCK_POS_Y_MIN,
  LockBtnSideMode,
  OnlinePillPosMode,
  PORTRAIT_FS_TOP_OFFSET_MAX,
  PORTRAIT_FS_TOP_OFFSET_MIN,
  PlayerControlLayoutConfig,
  PlayerLayoutPresetId,
  PlayerLayoutPresetSpec,
  ResolvedPlayerControlSlots,
  SPONSOR_POS_Y_MAX,
  SPONSOR_POS_Y_MIN,
  buildPlayerLayoutPreset,
  clonePlayerControlLayout,
  controlScaleQuickLabel,
  defaultPlayerControlLayout,
  detectPlayerLayoutPreset,
  resolveEffectiveControlScalePct,
  resolveFsStatusPlacement,
  resolveLockButtonVisibility,
  resolveOnlinePillPlacement,
  resolvePlayerControlSlots
} from '../player/PlayerControlLayout';
import {
  normalizeSubtitleBtnMode,
  normalizeSubtitleBtnTapMode
} from '../player/PlayerSubtitleRules';
import { makeSettingsAnchorParam } from './SettingsRegistry';
import {
  PickOption,
  SettingsBottomSpacer,
  SettingsChipSelectorRow,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsToggleRow,
  VividSpinIcon,
  settingsCardBorder,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH,
  settingsInsetRowPadH
} from './SettingsWidgets';

const SECTION_TABS: SegmentOption[] = [
  { id: 'bars', label: '大小顶底' },
  { id: 'slots', label: '按钮栏位' },
  { id: 'side', label: '锁屏浮标' },
  { id: 'status', label: '状态人数' }
];

const PRESET_IDS: PlayerLayoutPresetId[] = ['minimal', 'default', 'compact_top', 'one_hand', 'classic_top'];

const CHROME_STYLE_OPTS: PickOption[] = [
  { id: 'pill', label: '胶囊底框（默认）' },
  { id: 'minimal', label: '无底框极简' }
];

const SLOT_4_OPTS: PickOption[] = [
  { id: 'auto', label: '自动' },
  { id: 'top', label: '顶栏' },
  { id: 'bottom', label: '底栏' },
  { id: 'hidden', label: '收纳' }
];

const DM_COUNT_OPTS: PickOption[] = [
  { id: 'auto', label: '自动' },
  { id: 'top', label: '顶栏' },
  { id: 'hidden', label: '隐藏' }
];

const BOTTOM_ORDER_OPTS: PickOption[] = [
  { id: 'progress_top', label: '进度条在上' },
  { id: 'actions_top', label: '操作栏在上' }
];

const CTRL_STYLE_OPTS: PickOption[] = [
  { id: 'clean', label: '简洁顶栏' },
  { id: 'classic', label: '经典顶栏' }
];

const LOCK_SIDE_OPTS: PickOption[] = [
  { id: 'auto', label: '跟随旧项' },
  { id: 'left', label: '仅左侧' },
  { id: 'right', label: '仅右侧' },
  { id: 'both', label: '两侧显示' }
];

const SPONSOR_SIDE_OPTS: PickOption[] = [
  { id: 'left', label: '画面左侧' },
  { id: 'right', label: '画面右侧' }
];

const FS_STATUS_POS_OPTS: PickOption[] = [
  { id: 'auto', label: '自动' },
  { id: 'top_inline', label: '顶栏行内右' },
  { id: 'top_inline_left', label: '顶栏行内左' },
  { id: 'top_second_right', label: '顶栏二行右' },
  { id: 'top_second_left', label: '顶栏二行左' },
  { id: 'bottom_right', label: '底栏右上方' },
  { id: 'bottom_left', label: '底栏左上方' }
];

const FLOAT_CORNER_OPTS: PickOption[] = [
  { id: 'top_right', label: '右上角' },
  { id: 'top_left', label: '左上角' },
  { id: 'bottom_right', label: '右下角' },
  { id: 'bottom_left', label: '左下角' }
];

const ONLINE_POS_OPTS: PickOption[] = [
  { id: 'auto', label: '自动' },
  { id: 'top_inline', label: '顶栏行内' },
  { id: 'top_second_left', label: '顶栏二行左' },
  { id: 'top_second_right', label: '顶栏二行右' },
  { id: 'hidden', label: '隐藏' }
];

const SUBTITLE_SCOPE_OPTS: PickOption[] = [
  { id: 'all', label: '全部画面' },
  { id: 'fullscreen', label: '全屏/宽屏' },
  { id: 'has_sub', label: '仅可用时' },
  { id: 'off', label: '隐藏' }
];

const SUBTITLE_TAP_OPTS: PickOption[] = [
  { id: 'toggle', label: '单击一键开关' },
  { id: 'menu', label: '单击打开面板' }
];

/**
 * 播放界面各控件位置高自由度自定义页：
 * - 顶部内嵌可交互横屏全屏实时预览画布（支持直接在画面内上下拖动顶栏、底栏、锁屏键与跳过胶囊，点选联动切换分组）；
 * - 4 套场景预设（默认均衡 / 贴顶紧凑 / 单手低位 / 经典贴顶）一键切换与一键恢复默认；
 * - 精细调节顶栏距顶/左右边距、竖屏全屏顶栏偏移、底栏距底/左右边距/双行顺序、按钮顶/底/收纳自由分配、
 *   锁屏键方位与高度、全屏状态胶囊与常驻浮标四角、同时在看与空降跳过位置。
 */
@Component
export struct SettingsPlayerLayoutPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_player_layout');
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('sysStatusBarVp') sysStatusBarVp: number = 38;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('playbackRev') @Watch('onPlaybackRev') playbackRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private activeTab: string = 'bars';
  @State private selectedZone: string = 'top'; // 'top' | 'bottom' | 'lock' | 'status' | 'sponsor'
  @State private canvasW: number = 340;
  @State private canvasH: number = 192;
  @State private entered: boolean = true;
  @State private headerScrolled: boolean = false;
  private scroller: Scroller = new Scroller();

  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;
  private lastPlaybackRev: number = -1;
  private dragStartVal: number = 0;

  aboutToAppear(): void {
    this.syncFromStore();
    if (this.anchorId === 'slots' || this.anchorId === 'side' || this.anchorId === 'status' || this.anchorId === 'bars') {
      this.activeTab = this.anchorId;
    }
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.entered = false;

      this.wave.armEnter(() => {

        this.entered = true;

      });
    } else {
      this.entered = true;
    }
  }

  aboutToDisappear(): void {
    this.wave.cancelEnter();
    this.pageTrans.unbind();
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
  }

  private useBloom(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private cardDist(key: string, fallback: number): number {
    return this.wave.distanceOf(key, fallback);
  }

  private cardDelayOf(key: string, fallback: number): number {
    return Motion.bloomDelayByDistance(this.cardDist(key, fallback), Motion.BASE_DELAY_SECONDARY);
  }

  private presetIcon(pid: PlayerLayoutPresetId): Resource {
    if (pid === 'minimal') {
      return $r('sys.symbol.eye');
    }
    if (pid === 'compact_top') {
      return $r('sys.symbol.adapt_window_height');
    }
    if (pid === 'one_hand') {
      return $r('sys.symbol.hand');
    }
    if (pid === 'classic_top') {
      return $r('sys.symbol.rectangle_split_2x1');
    }
    return $r('sys.symbol.square_grid_2x2');
  }

  private previewCtrlScale(): number {
    return resolveEffectiveControlScalePct(this.layout(), true) / 100;
  }

  private isPreviewMinimal(): boolean {
    return this.layout().controlChromeStyle === 'minimal';
  }

  private pDim(base: number, minVal: number, maxVal: number): number {
    const v: number = Math.round(base * this.previewCtrlScale() * 2) / 2;
    return Math.max(minVal, Math.min(maxVal, v));
  }

  private syncFromStore(): void {
    this.cfg = PrefsStore.settings();
    this.lastPlaybackRev = this.playbackRev;
  }

  private onPlaybackRev(): void {
    if (this.playbackRev === this.lastPlaybackRev) {
      return;
    }
    this.syncFromStore();
  }

  private save(mutator: (c: AppSettings) => void): void {
    const next: AppSettings = PrefsStore.settings();
    next.playerLayout = clonePlayerControlLayout(next.playerLayout);
    mutator(next);
    PrefsStore.saveSettings(next);
    this.lastPlaybackRev = AppStorage.get<number>('playbackRev') ?? this.playbackRev;
    this.cfg = PrefsStore.settings();
  }

  private mutateLayout(mutator: (l: PlayerControlLayoutConfig) => void): void {
    this.save((c: AppSettings) => {
      mutator(c.playerLayout);
    });
  }

  private layout(): PlayerControlLayoutConfig {
    return this.cfg.playerLayout;
  }

  private autoLandscapeTopVp(): number {
    const raw: number = this.sysStatusBarVp > 0 ? this.sysStatusBarVp : this.topInset;
    return Math.max(34, Math.min(54, Math.ceil(raw))) + 4;
  }

  private effectiveLandscapeTopVp(): number {
    const l: PlayerControlLayoutConfig = this.layout();
    return l.fsTopBarPadVp >= 0 ? l.fsTopBarPadVp : this.autoLandscapeTopVp();
  }

  private effectiveBottomSideVp(): number {
    const l: PlayerControlLayoutConfig = this.layout();
    return l.fsBottomSidePadVp >= 0 ? l.fsBottomSidePadVp : FS_SIDE_PAD_DEFAULT;
  }

  private previewScaleY(): number {
    return Math.max(0.35, Math.min(0.85, this.canvasH / 380));
  }

  private previewScaleX(): number {
    return Math.max(0.35, Math.min(0.85, this.canvasW / 800));
  }

  private previewSlots(): ResolvedPlayerControlSlots {
    const isClean: boolean = this.cfg.playerControlBarStyle !== 'classic';
    return resolvePlayerControlSlots(this.layout(), {
      isFullscreen: true,
      isWideSplit: false,
      isLive: false,
      stageW: 820,
      isCleanStyle: isClean,
      hasDanmaku: true,
      canSwitchEpisode: false,
      subtitleEnabled: this.cfg.playerSubtitleBtnMode !== 'off',
      subtitleInTopDefault: !isClean && this.cfg.playerSubtitleBtnMode !== 'off',
      vrModeActive: false,
      isCasting: false
    });
  }

  private applyPreset(presetId: PlayerLayoutPresetId): void {
    const spec: PlayerLayoutPresetSpec = buildPlayerLayoutPreset(presetId);
    Haptics.tick();
    this.save((c: AppSettings) => {
      c.playerControlBarStyle = spec.controlBarStyle;
      c.playerLayout = clonePlayerControlLayout(spec.layout);
      if (presetId === 'one_hand') {
        c.showFullscreenLockBtn = true;
        c.fullscreenRightLock = true;
      } else if (presetId === 'default') {
        c.showFullscreenLockBtn = true;
      }
    });
    Toast.ok('已应用「' + spec.title + '」布局预设');
  }

  private resetAll(): void {
    Haptics.soft();
    this.save((c: AppSettings) => {
      c.playerControlBarStyle = 'clean';
      c.playerLayout = defaultPlayerControlLayout();
    });
    Toast.info('已恢复默认播放界面控件位置');
  }

  @Builder
  previewMiniPill(label: string, accent: boolean = false) {
    Text(label)
      .fontSize(this.pDim(8.5, 6.5, 11))
      .fontWeight(FontWeight.Medium)
      .fontColor(accent ? Tokens.accent : '#EBFFFFFF')
      .maxLines(1)
      .padding({
        left: this.isPreviewMinimal() ? this.pDim(3, 2, 4.5) : this.pDim(5, 3.5, 7),
        right: this.isPreviewMinimal() ? this.pDim(3, 2, 4.5) : this.pDim(5, 3.5, 7),
        top: this.isPreviewMinimal() ? this.pDim(1, 0.5, 2) : this.pDim(2, 1, 3.5),
        bottom: this.isPreviewMinimal() ? this.pDim(1, 0.5, 2) : this.pDim(2, 1, 3.5)
      })
      .borderRadius(99)
      .backgroundColor(this.isPreviewMinimal() ? Color.Transparent : '#7A000000')
      .border(this.isPreviewMinimal()
        ? { width: 0, color: Color.Transparent }
        : { width: 0.5, color: accent ? Tokens.accent : '#38FFFFFF' })
      .flexShrink(0)
  }

  @Builder
  previewInteractiveCanvas() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        VividSpinIcon({
          symbol: $r('sys.symbol.TV_tv'),
          entered: this.entered,
          cardDelay: this.cardDelayOf('c_preview', 0),
          glyphSize: 20,
          slotSize: 22
        })
        Text('横屏全屏实时预览')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Text('可上下拖动顶栏 / 底栏 / 锁屏键')
          .fontSize(11)
          .fontColor(Tokens.dim2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text('重置')
          .id('player_layout_reset_btn')
          .fontSize(11.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accent)
          .padding({ left: 9, right: 9, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accentSoft)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.resetAll();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // 模拟横屏视频画面舞台
      Stack({ alignContent: Alignment.TopStart }) {
        // 画面底纹与中央轻微十字参考线
        Column()
          .width('100%')
          .height('100%')
          .linearGradient({
            angle: 135,
            colors: [['#161D2B', 0.0], ['#243147', 0.52], ['#121822', 1.0]]
          })

        // 系统状态栏参考高度虚线（提示默认自动避让区）
        Row() {
          Text('系统状态栏区 · 约 ' + this.autoLandscapeTopVp() + 'vp')
            .fontSize(8)
            .fontColor('#66FFFFFF')
            .padding({ left: 6, top: 2 })
        }
        .width('100%')
        .height(Math.max(12, Math.round(this.autoLandscapeTopVp() * this.previewScaleY())))
        .border({ width: { bottom: 0.6 }, color: '#33FFFFFF', style: BorderStyle.Dashed })
        .alignItems(VerticalAlign.Top)
        .hitTestBehavior(HitTestMode.None)

        // 顶部控制栏（可垂直拖动）
        Column({ space: 3 }) {
          Row({ space: 4 }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.chevron_left'))
                .fontSize(this.pDim(10, 7.5, 13))
                .fontColor(['#FFFFFF'])
            }
            .width(this.pDim(this.isPreviewMinimal() ? 15 : 18, 12, 23))
            .height(this.pDim(this.isPreviewMinimal() ? 15 : 18, 12, 23))
            .borderRadius(12)
            .backgroundColor(this.isPreviewMinimal() ? Color.Transparent : '#73000000')
            .border(this.isPreviewMinimal()
              ? { width: 0, color: Color.Transparent }
              : { width: 0.5, color: this.selectedZone === 'top' ? Tokens.accent : '#38FFFFFF' })

            if (resolveFsStatusPlacement(true, this.cfg.playerControlBarStyle !== 'classic', this.layout()).topInlineLeft) {
              this.previewMiniPill('12:00 85%')
            }

            Text('示例视频标题')
              .fontSize(this.pDim(9.5, 7.5, 12))
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)

            if (resolveOnlinePillPlacement(this.cfg.showOnlineWatching, true, false, this.cfg.playerControlBarStyle === 'classic', this.layout()).topInline) {
              this.previewMiniPill('1人在看')
            }
            if (this.previewSlots().topDanmakuCount) {
              this.previewMiniPill('165弹幕')
            }
            if (this.previewSlots().topDanmakuCtrl) {
              this.previewMiniPill('弹|设', true)
            }
            if (this.previewSlots().topQuality) {
              this.previewMiniPill('1080P')
            }
            if (this.previewSlots().topSpeed) {
              this.previewMiniPill('1.0x')
            }
            if (this.previewSlots().topSubtitle) {
              this.previewMiniPill('字幕')
            }
            if (this.previewSlots().topAspect) {
              this.previewMiniPill('适应')
            }
            if (this.previewSlots().topCast) {
              this.previewMiniPill('TV')
            }
            if (this.previewSlots().topScreenshot) {
              this.previewMiniPill('截图')
            }
            if (resolveFsStatusPlacement(true, this.cfg.playerControlBarStyle !== 'classic', this.layout()).topInline) {
              this.previewMiniPill('12:00 85%')
            }

            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
                .fontSize(this.pDim(9.5, 7, 12.5))
                .fontColor(['#FFFFFF'])
            }
            .width(this.pDim(this.isPreviewMinimal() ? 15 : 18, 12, 23))
            .height(this.pDim(this.isPreviewMinimal() ? 15 : 18, 12, 23))
            .borderRadius(12)
            .backgroundColor(this.isPreviewMinimal() ? Color.Transparent : '#73000000')
            .border(this.isPreviewMinimal()
              ? { width: 0, color: Color.Transparent }
              : { width: 0.5, color: this.selectedZone === 'top' ? Tokens.accent : '#38FFFFFF' })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // 顶栏第二行（在看人数 / 状态信息）
          if (resolveOnlinePillPlacement(this.cfg.showOnlineWatching, true, false, this.cfg.playerControlBarStyle === 'classic', this.layout()).topSecondLeft ||
            resolveOnlinePillPlacement(this.cfg.showOnlineWatching, true, false, this.cfg.playerControlBarStyle === 'classic', this.layout()).topSecondRight ||
            resolveFsStatusPlacement(true, this.cfg.playerControlBarStyle !== 'classic', this.layout()).topSecondLeft ||
            resolveFsStatusPlacement(true, this.cfg.playerControlBarStyle !== 'classic', this.layout()).topSecondRight) {
            Row({ space: 4 }) {
              if (resolveOnlinePillPlacement(this.cfg.showOnlineWatching, true, false, this.cfg.playerControlBarStyle === 'classic', this.layout()).topSecondLeft) {
                this.previewMiniPill('1人在看')
              }
              if (resolveFsStatusPlacement(true, this.cfg.playerControlBarStyle !== 'classic', this.layout()).topSecondLeft) {
                this.previewMiniPill('12:00 85%')
              }
              Blank()
              if (resolveOnlinePillPlacement(this.cfg.showOnlineWatching, true, false, this.cfg.playerControlBarStyle === 'classic', this.layout()).topSecondRight) {
                this.previewMiniPill('1人在看')
              }
              if (resolveFsStatusPlacement(true, this.cfg.playerControlBarStyle !== 'classic', this.layout()).topSecondRight) {
                this.previewMiniPill('12:00 85%')
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
        }
        .id('player_layout_preview_topbar')
        .width('100%')
        .padding({
          left: Math.max(4, Math.round(this.layout().fsTopSidePadVp * this.previewScaleX())),
          right: Math.max(4, Math.round(this.layout().fsTopSidePadVp * this.previewScaleX())),
          top: 3,
          bottom: 3
        })
        .border({
          width: this.selectedZone === 'top' ? 1 : 0,
          color: Tokens.accent
        })
        .borderRadius(6)
        .position({ x: 0, y: Math.max(2, Math.round(this.effectiveLandscapeTopVp() * this.previewScaleY())) })
        .onClick(() => {
          this.selectedZone = 'top';
          this.activeTab = 'bars';
        })
        .gesture(
          PanGesture({ direction: PanDirection.Vertical, distance: 2 })
            .onActionStart(() => {
              this.selectedZone = 'top';
              this.dragStartVal = this.effectiveLandscapeTopVp();
            })
            .onActionUpdate((ev: GestureEvent) => {
              const deltaVp: number = ev.offsetY / this.previewScaleY();
              const nextVp: number = Math.max(FS_TOP_PAD_MIN, Math.min(FS_TOP_PAD_MAX, Math.round(this.dragStartVal + deltaVp)));
              if (nextVp !== this.layout().fsTopBarPadVp) {
                this.mutateLayout((l: PlayerControlLayoutConfig) => {
                  l.fsTopBarPadVp = nextVp;
                });
              }
            })
            .onActionEnd(() => {
              Haptics.tick();
            })
        )

        // 左/右锁屏键（可垂直拖动）
        if (resolveLockButtonVisibility(this.cfg.showFullscreenLockBtn, this.cfg.fullscreenRightLock, this.layout().lockBtnSide).showLeft) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.lock_open'))
              .fontSize(this.pDim(10.5, 7.5, 13.5))
              .fontColor(['#FFFFFF'])
          }
          .id('player_layout_preview_lock_left')
          .width(this.pDim(this.isPreviewMinimal() ? 19 : 22, 14, 28))
          .height(this.pDim(this.isPreviewMinimal() ? 19 : 22, 14, 28))
          .borderRadius(14)
          .backgroundColor(this.isPreviewMinimal() ? '#40000000' : '#80000000')
          .border({ width: this.selectedZone === 'lock' ? 1.2 : (this.isPreviewMinimal() ? 0 : 0.6), color: this.selectedZone === 'lock' ? Tokens.accent : '#4DFFFFFF' })
          .position({
            x: Math.max(3, Math.round(this.layout().lockBtnEdgePadVp * this.previewScaleX())),
            y: this.layout().lockBtnPosY + '%'
          })
          .translate({ y: -(this.pDim(this.isPreviewMinimal() ? 19 : 22, 14, 28) / 2) })
          .onClick(() => {
            this.selectedZone = 'lock';
            this.activeTab = 'side';
          })
          .gesture(
            PanGesture({ direction: PanDirection.Vertical, distance: 2 })
              .onActionStart(() => {
                this.selectedZone = 'lock';
                this.dragStartVal = this.layout().lockBtnPosY;
              })
              .onActionUpdate((ev: GestureEvent) => {
                const deltaPct: number = (ev.offsetY / Math.max(80, this.canvasH)) * 100;
                const nextPct: number = Math.max(LOCK_POS_Y_MIN, Math.min(LOCK_POS_Y_MAX, Math.round(this.dragStartVal + deltaPct)));
                if (nextPct !== this.layout().lockBtnPosY) {
                  this.mutateLayout((l: PlayerControlLayoutConfig) => {
                    l.lockBtnPosY = nextPct;
                  });
                }
              })
              .onActionEnd(() => {
                Haptics.tick();
              })
          )
        }

        if (resolveLockButtonVisibility(this.cfg.showFullscreenLockBtn, this.cfg.fullscreenRightLock, this.layout().lockBtnSide).showRight) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.lock_open'))
              .fontSize(this.pDim(10.5, 7.5, 13.5))
              .fontColor(['#FFFFFF'])
          }
          .id('player_layout_preview_lock_right')
          .width(this.pDim(this.isPreviewMinimal() ? 19 : 22, 14, 28))
          .height(this.pDim(this.isPreviewMinimal() ? 19 : 22, 14, 28))
          .borderRadius(14)
          .backgroundColor(this.isPreviewMinimal() ? '#40000000' : '#80000000')
          .border({ width: this.selectedZone === 'lock' ? 1.2 : (this.isPreviewMinimal() ? 0 : 0.6), color: this.selectedZone === 'lock' ? Tokens.accent : '#4DFFFFFF' })
          .position({
            x: '100%',
            y: this.layout().lockBtnPosY + '%'
          })
          .translate({
            x: -(this.pDim(this.isPreviewMinimal() ? 19 : 22, 14, 28) + Math.max(3, Math.round(this.layout().lockBtnEdgePadVp * this.previewScaleX()))),
            y: -(this.pDim(this.isPreviewMinimal() ? 19 : 22, 14, 28) / 2)
          })
          .onClick(() => {
            this.selectedZone = 'lock';
            this.activeTab = 'side';
          })
          .gesture(
            PanGesture({ direction: PanDirection.Vertical, distance: 2 })
              .onActionStart(() => {
                this.selectedZone = 'lock';
                this.dragStartVal = this.layout().lockBtnPosY;
              })
              .onActionUpdate((ev: GestureEvent) => {
                const deltaPct: number = (ev.offsetY / Math.max(80, this.canvasH)) * 100;
                const nextPct: number = Math.max(LOCK_POS_Y_MIN, Math.min(LOCK_POS_Y_MAX, Math.round(this.dragStartVal + deltaPct)));
                if (nextPct !== this.layout().lockBtnPosY) {
                  this.mutateLayout((l: PlayerControlLayoutConfig) => {
                    l.lockBtnPosY = nextPct;
                  });
                }
              })
              .onActionEnd(() => {
                Haptics.tick();
              })
          )
        }

        // 空降跳过胶囊示意（点击切换至锁屏浮标页）
        Row() {
          Text('跳过广告')
            .fontSize(this.pDim(8, 6.5, 10.5))
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .padding({ left: this.pDim(6, 4, 8), right: this.pDim(6, 4, 8), top: this.pDim(2.5, 1.5, 4), bottom: this.pDim(2.5, 1.5, 4) })
            .borderRadius(99)
            .backgroundColor('#CC10B981')
            .border({ width: this.selectedZone === 'sponsor' ? 1 : 0, color: '#FFFFFF' })
            .onClick(() => {
              this.selectedZone = 'sponsor';
              this.activeTab = 'side';
            })
        }
        .width('100%')
        .justifyContent(this.layout().sponsorPillSide === 'right' ? FlexAlign.End : FlexAlign.Start)
        .padding({ left: 8, right: 8 })
        .position({ x: 0, y: this.layout().sponsorPillPosY + '%' })
        .translate({ y: -9 })
        .hitTestBehavior(HitTestMode.Transparent)

        // 底部控制栏（可垂直拖动）
        Column({ space: 3 }) {
          if (resolveFsStatusPlacement(true, this.cfg.playerControlBarStyle !== 'classic', this.layout()).bottomLeft ||
            resolveFsStatusPlacement(true, this.cfg.playerControlBarStyle !== 'classic', this.layout()).bottomRight) {
            Row() {
              if (resolveFsStatusPlacement(true, this.cfg.playerControlBarStyle !== 'classic', this.layout()).bottomLeft) {
                this.previewMiniPill('12:00 85%')
              }
              Blank()
              if (resolveFsStatusPlacement(true, this.cfg.playerControlBarStyle !== 'classic', this.layout()).bottomRight) {
                this.previewMiniPill('12:00 85%')
              }
            }
            .width('100%')
          }

          if (this.previewSlots().useTwoRowBottomBar) {
            if (this.layout().fsBottomRowOrder === 'progress_top') {
              this.previewProgressRow()
              this.previewBottomActionRow()
            } else {
              this.previewBottomActionRow()
              this.previewProgressRow()
            }
          } else {
            Row({ space: 5 }) {
              SymbolGlyph($r('sys.symbol.pause_fill')).fontSize(this.pDim(10, 7.5, 13)).fontColor(['#FFFFFF'])
              this.previewMiniPill('发弹幕')
              Row() {
                Row().width('48%').height(2.5).borderRadius(1.5).backgroundColor(Tokens.accent)
              }
              .layoutWeight(1)
              .height(2.5)
              .borderRadius(1.5)
              .backgroundColor('#4DFFFFFF')
              SymbolGlyph($r('sys.symbol.arrow_down_right_and_arrow_up_left')).fontSize(this.pDim(10, 7.5, 13)).fontColor(['#FFFFFF'])
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
        }
        .id('player_layout_preview_bottombar')
        .width('100%')
        .padding({
          left: Math.max(4, Math.round(this.effectiveBottomSideVp() * this.previewScaleX())),
          right: Math.max(4, Math.round(this.effectiveBottomSideVp() * this.previewScaleX())),
          top: 3,
          bottom: 3
        })
        .border({
          width: this.selectedZone === 'bottom' ? 1 : 0,
          color: Tokens.accent
        })
        .borderRadius(6)
        .position({ x: 0, y: '100%' })
        .translate({
          y: -(Math.max(2, Math.round(this.layout().fsBottomPadVp * this.previewScaleY())) +
            (this.previewSlots().useTwoRowBottomBar ? 38 : 22) +
            ((resolveFsStatusPlacement(true, this.cfg.playerControlBarStyle !== 'classic', this.layout()).bottomLeft ||
              resolveFsStatusPlacement(true, this.cfg.playerControlBarStyle !== 'classic', this.layout()).bottomRight) ? 16 : 0))
        })
        .onClick(() => {
          this.selectedZone = 'bottom';
          this.activeTab = 'bars';
        })
        .gesture(
          PanGesture({ direction: PanDirection.Vertical, distance: 2 })
            .onActionStart(() => {
              this.selectedZone = 'bottom';
              this.dragStartVal = this.layout().fsBottomPadVp;
            })
            .onActionUpdate((ev: GestureEvent) => {
              const deltaVp: number = -ev.offsetY / this.previewScaleY();
              const nextVp: number = Math.max(FS_BOTTOM_PAD_MIN, Math.min(FS_BOTTOM_PAD_MAX, Math.round(this.dragStartVal + deltaVp)));
              if (nextVp !== this.layout().fsBottomPadVp) {
                this.mutateLayout((l: PlayerControlLayoutConfig) => {
                  l.fsBottomPadVp = nextVp;
                });
              }
            })
            .onActionEnd(() => {
              Haptics.tick();
            })
        )
      }
      .width('100%')
      .height(196)
      .borderRadius(Tokens.rLg)
      .clip(true)
      .border({ width: 0.8, color: Tokens.lineSoft })
      .onAreaChange((_o: Area, n: Area) => {
        const w: number = Number(n.width);
        const h: number = Number(n.height);
        if (Number.isFinite(w) && w > 120) {
          this.canvasW = w;
        }
        if (Number.isFinite(h) && h > 80) {
          this.canvasH = h;
        }
      })

      // 实时数值状态条
      Row({ space: 6 }) {
        Text((this.layout().fsControlScalePct >= 0 ? '全屏 ' : '按键 ') + resolveEffectiveControlScalePct(this.layout(), true) + '%')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor((resolveEffectiveControlScalePct(this.layout(), true) !== CTRL_SCALE_PCT_DEFAULT ||
            this.layout().fsControlScalePct >= 0) ? Tokens.accent : Tokens.dim)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(Tokens.rPill)
          .backgroundColor((resolveEffectiveControlScalePct(this.layout(), true) !== CTRL_SCALE_PCT_DEFAULT ||
            this.layout().fsControlScalePct >= 0) ? Tokens.accentSoft : Tokens.surface2)
          .onClick(() => { this.activeTab = 'bars'; })

        Text('顶栏 ' + (this.layout().fsTopBarPadVp < 0 ? ('自动 ' + this.autoLandscapeTopVp() + 'vp') : (this.layout().fsTopBarPadVp + 'vp')))
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.selectedZone === 'top' ? Tokens.accent : Tokens.dim)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.selectedZone === 'top' ? Tokens.accentSoft : Tokens.surface2)
          .onClick(() => { this.selectedZone = 'top'; this.activeTab = 'bars'; })

        Text('底栏 ' + this.layout().fsBottomPadVp + 'vp')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.selectedZone === 'bottom' ? Tokens.accent : Tokens.dim)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.selectedZone === 'bottom' ? Tokens.accentSoft : Tokens.surface2)
          .onClick(() => { this.selectedZone = 'bottom'; this.activeTab = 'bars'; })

        Blank()

        Text(this.isPreviewMinimal() ? '无底框' : '胶囊框')
          .fontSize(11)
          .fontColor(this.isPreviewMinimal() ? Tokens.accent : Tokens.dim2)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding(12)
    .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
    .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
    .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
    .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
    .animation(this.useBloom() && this.entered
      ? Motion.bloomOpacityAnimByDist(this.cardDist('c_preview', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY)
      : null)
    .scale({
      x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
      y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
      centerY: this.wave.scaleCenterY('c_preview')
    })
    .animation(this.useBloom() && this.entered
      ? Motion.bloomTransformAnimByDist(this.cardDist('c_preview', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY)
      : null)
    .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_preview', n); })
  }

  @Builder
  previewProgressRow() {
    Row({ space: 4 }) {
      Text('03:42').fontSize(this.pDim(8, 6, 10.5)).fontColor('#E6FFFFFF')
      Row() {
        Row().width('56%').height(2.5).borderRadius(1.5).backgroundColor(Tokens.accent)
      }
      .layoutWeight(1)
      .height(2.5)
      .borderRadius(1.5)
      .backgroundColor('#4DFFFFFF')
      Text('04:40').fontSize(this.pDim(8, 6, 10.5)).fontColor('#B3FFFFFF')
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  previewBottomActionRow() {
    Row({ space: 4 }) {
      SymbolGlyph($r('sys.symbol.pause_fill')).fontSize(this.pDim(10, 7.5, 13)).fontColor(['#FFFFFF'])
      if (this.previewSlots().bottomMergedDanmaku) {
        this.previewMiniPill('弹|设|发', true)
      } else if (this.previewSlots().bottomSendDmOnly) {
        this.previewMiniPill('发弹幕')
      }
      Blank()
      if (this.previewSlots().bottomQuality) {
        this.previewMiniPill('1080P')
      }
      if (this.previewSlots().bottomSpeed) {
        this.previewMiniPill('1.0x')
      }
      if (this.previewSlots().bottomSubtitle) {
        this.previewMiniPill('字幕')
      }
      if (this.previewSlots().bottomAspect) {
        this.previewMiniPill('适应')
      }
      if (this.previewSlots().bottomCast) {
        this.previewMiniPill('TV')
      }
      if (this.previewSlots().bottomScreenshot) {
        this.previewMiniPill('截图')
      }
      SymbolGlyph($r('sys.symbol.arrow_down_right_and_arrow_up_left')).fontSize(this.pDim(10, 7.5, 13)).fontColor(['#FFFFFF'])
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  presetsGridCard() {
    Column({ space: 8 }) {
      SettingsGroupTitle({
        label: '快捷场景预设',
        entered: this.entered,
        distanceVp: this.cardDist('g_presets', 160)
      })
        .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_presets', n); })

      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
        ForEach(PRESET_IDS, (pid: PlayerLayoutPresetId) => {
          Column({ space: 3 }) {
            Row({ space: 6 }) {
              VividSpinIcon({
                symbol: this.presetIcon(pid),
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_preset_' + pid, 200),
                glyphSize: 18,
                slotSize: 20
              })
              Text(buildPlayerLayoutPreset(pid).title)
                .fontSize(13)
                .fontWeight(detectPlayerLayoutPreset(this.layout(), this.cfg.playerControlBarStyle) === pid
                  ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(detectPlayerLayoutPreset(this.layout(), this.cfg.playerControlBarStyle) === pid
                  ? Tokens.accent : Tokens.fg)
                .maxLines(1)
              Blank()
              if (detectPlayerLayoutPreset(this.layout(), this.cfg.playerControlBarStyle) === pid) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(12)
                  .fontColor([Tokens.accent])
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            Text(buildPlayerLayoutPreset(pid).desc)
              .fontSize(10.5)
              .fontColor(Tokens.dim2)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          .id('player_layout_preset_' + pid)
          .width(pid === 'minimal' ? '100%' : '48.5%')
          .padding({ left: 11, right: 11, top: 9, bottom: 9 })
          .margin({ bottom: 8 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(detectPlayerLayoutPreset(this.layout(), this.cfg.playerControlBarStyle) === pid
            ? Tokens.accentSoft : Mat.cardBg(this.hdsOn))
          .border({
            width: detectPlayerLayoutPreset(this.layout(), this.cfg.playerControlBarStyle) === pid ? 1 : 0.5,
            color: detectPlayerLayoutPreset(this.layout(), this.cfg.playerControlBarStyle) === pid
              ? Tokens.accent : Tokens.lineSoft
          })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => {
            this.applyPreset(pid);
          })
          .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
          .animation(this.useBloom() && this.entered
            ? Motion.bloomOpacityAnimByDist(this.cardDist('c_preset_' + pid, 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
            : null)
          .scale({
            x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
            y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
          })
          .animation(this.useBloom() && this.entered
            ? Motion.bloomTransformAnimByDist(this.cardDist('c_preset_' + pid, 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
            : null)
          .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_preset_' + pid, n); })
        }, (pid: PlayerLayoutPresetId) => 'plp_' + pid + '_' +
          (detectPlayerLayoutPreset(this.layout(), this.cfg.playerControlBarStyle) === pid ? '1' : '0'))
      }
      .width('100%')
    }
    .width('100%')
  }

  build() {
    NavDestination() {
      Scroll(this.scroller) {
        Column() {
          Column({ space: 12 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

          this.previewInteractiveCanvas()
          this.presetsGridCard()

          Row() {
            SlidingSegment({
              options: SECTION_TABS,
              selected: this.activeTab,
              compact: true,
              equalWidth: true,
              onSelect: (id: string) => {
                this.activeTab = id;
              }
            })
          }
          .width('100%')
          .padding({
            left: settingsInsetRowPadH(this.playerInfoBoxStyle, this.winWidthVp),
            right: settingsInsetRowPadH(this.playerInfoBoxStyle, this.winWidthVp)
          })
          .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
          .animation(this.useBloom() && this.entered
            ? Motion.bloomOpacityAnimByDist(this.cardDist('c_seg', 300), this.motionMode, Motion.BASE_DELAY_SECONDARY)
            : null)
          .scale({
            x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
            y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
            centerY: this.wave.scaleCenterY('c_seg')
          })
          .animation(this.useBloom() && this.entered
            ? Motion.bloomTransformAnimByDist(this.cardDist('c_seg', 300), this.motionMode, Motion.BASE_DELAY_SECONDARY)
            : null)
          .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_seg', n); })

          if (this.activeTab === 'bars') {
            SettingsGroupTitle({
              label: '按键大小与极简外观',
              entered: this.entered,
              distanceVp: this.cardDist('g_size_chrome', 320)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_size_chrome', n); })

            Column() {
              Column({ space: 8 }) {
                Row({ space: 10 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.enlarge_window'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_size_chrome', 350),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Column({ space: 2 }) {
                    Text('播放页按键大小（全局）')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.fg)
                    Text(this.layout().controlScalePct === CTRL_SCALE_PCT_DEFAULT
                      ? '当前 100% 标准大小；同步作用于点播半屏/全屏、竖屏全屏与直播播放页'
                      : ('已全局缩放至 ' + this.layout().controlScalePct + '%（覆盖点播半屏/全屏、竖屏连刷与直播播放页）'))
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Text(this.layout().controlScalePct === CTRL_SCALE_PCT_DEFAULT ? '默认 100%' : (this.layout().controlScalePct + '%'))
                    .id('player_layout_scale_reset_btn')
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.layout().controlScalePct === CTRL_SCALE_PCT_DEFAULT ? Tokens.accentInk : Tokens.accent)
                    .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.layout().controlScalePct === CTRL_SCALE_PCT_DEFAULT ? Tokens.accent : Tokens.accentSoft)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      Haptics.tick();
                      this.mutateLayout((l: PlayerControlLayoutConfig) => {
                        l.controlScalePct = l.controlScalePct === CTRL_SCALE_PCT_DEFAULT ? 80 : CTRL_SCALE_PCT_DEFAULT;
                      });
                    })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Slider({
                  value: this.layout().controlScalePct,
                  min: CTRL_SCALE_PCT_MIN,
                  max: CTRL_SCALE_PCT_MAX,
                  step: 1
                })
                  .id('player_layout_scale_slider')
                  .selectedColor(Tokens.accent)
                  .onChange((v: number) => {
                    this.mutateLayout((l: PlayerControlLayoutConfig) => {
                      l.controlScalePct = Math.round(v);
                    });
                  })

                Row({ space: 6 }) {
                  ForEach(CTRL_SCALE_QUICK_STEPS, (pct: number) => {
                    Text(controlScaleQuickLabel(pct))
                      .id('player_layout_scale_chip_' + pct)
                      .fontSize(11)
                      .fontWeight(this.layout().controlScalePct === pct ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(this.layout().controlScalePct === pct ? Tokens.accentInk : Tokens.dim)
                      .textAlign(TextAlign.Center)
                      .maxLines(1)
                      .layoutWeight(1)
                      .padding({ top: 5, bottom: 5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.layout().controlScalePct === pct ? Tokens.accent : Tokens.surface2)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .onClick(() => {
                        Haptics.tick();
                        this.mutateLayout((l: PlayerControlLayoutConfig) => {
                          l.controlScalePct = pct;
                        });
                      })
                  }, (pct: number) => 'plsc_' + pct)
                }
                .width('100%')
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 12 })

              SettingsDivider()

              // 全屏播放页独立按键大小（可选与半屏分离，覆盖横屏全屏 / 竖屏全屏 Story / 直播全屏）
              Column({ space: 8 }) {
                Row({ space: 10 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_size_chrome', 350),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Column({ space: 2 }) {
                    Text('全屏播放页独立按键大小')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.fg)
                    Text(this.layout().fsControlScalePct < 0
                      ? ('当前跟随全局（' + this.layout().controlScalePct + '%）；拖动滑块可为横屏全屏、竖屏全屏与直播全屏单独调整，不影响半屏')
                      : ('全屏已独立设为 ' + this.layout().fsControlScalePct + '%（覆盖横屏/竖屏全屏与直播全屏，半屏保持 ' + this.layout().controlScalePct + '%）'))
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Text(this.layout().fsControlScalePct < 0 ? '跟随全局' : ('独立 ' + this.layout().fsControlScalePct + '%'))
                    .id('player_layout_fs_scale_follow_btn')
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.layout().fsControlScalePct < 0 ? Tokens.accentInk : Tokens.accent)
                    .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.layout().fsControlScalePct < 0 ? Tokens.accent : Tokens.accentSoft)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      Haptics.tick();
                      this.mutateLayout((l: PlayerControlLayoutConfig) => {
                        l.fsControlScalePct = l.fsControlScalePct < 0
                          ? (l.controlScalePct === CTRL_SCALE_PCT_DEFAULT ? 85 : l.controlScalePct)
                          : FS_CTRL_SCALE_FOLLOW;
                      });
                    })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Slider({
                  value: resolveEffectiveControlScalePct(this.layout(), true),
                  min: CTRL_SCALE_PCT_MIN,
                  max: CTRL_SCALE_PCT_MAX,
                  step: 1
                })
                  .id('player_layout_fs_scale_slider')
                  .selectedColor(Tokens.accent)
                  .onChange((v: number) => {
                    this.mutateLayout((l: PlayerControlLayoutConfig) => {
                      l.fsControlScalePct = Math.round(v);
                    });
                  })

                Row({ space: 6 }) {
                  ForEach(CTRL_SCALE_QUICK_STEPS, (pct: number) => {
                    Text(controlScaleQuickLabel(pct))
                      .id('player_layout_fs_scale_chip_' + pct)
                      .fontSize(11)
                      .fontWeight(this.layout().fsControlScalePct === pct ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(this.layout().fsControlScalePct === pct ? Tokens.accentInk : Tokens.dim)
                      .textAlign(TextAlign.Center)
                      .maxLines(1)
                      .layoutWeight(1)
                      .padding({ top: 5, bottom: 5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.layout().fsControlScalePct === pct ? Tokens.accent : Tokens.surface2)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .onClick(() => {
                        Haptics.tick();
                        this.mutateLayout((l: PlayerControlLayoutConfig) => {
                          l.fsControlScalePct = pct;
                        });
                      })
                  }, (pct: number) => 'plfssc_' + pct)
                }
                .width('100%')
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 12 })

              SettingsDivider()

              SettingsChipSelectorRow({
                icon: $r('sys.symbol.circle_lefthalf_inset_filled'),
                title: '按键底框外观样式',
                subtitle: '选「无底框极简」去除圆形与胶囊厚底框，仅保留高对比图标与文字，减少观影画面遮挡',
                options: CHROME_STYLE_OPTS,
                selectedId: this.layout().controlChromeStyle,
                idPrefix: 'pl_chrome_style',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_size_chrome', 350),
                onPick: (id: string) => {
                  this.mutateLayout((l: PlayerControlLayoutConfig) => {
                    l.controlChromeStyle = (id === 'minimal' ? 'minimal' : 'pill') as ControlChromeStyle;
                  });
                }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_size_chrome', 350), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_size_chrome')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_size_chrome', 350), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_size_chrome', n); })

            SettingsGroupTitle({
              label: '顶栏空间位置',
              entered: this.entered,
              distanceVp: this.cardDist('g_top_bar', 340)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_top_bar', n); })

            Column() {
              // 横屏全屏顶栏距顶（解决 #400 核心入口）
              Column({ space: 8 }) {
                Row({ space: 10 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.align_top'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_top_bar', 380),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Column({ space: 2 }) {
                    Text('横屏顶栏距顶距离')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.fg)
                    Text(this.layout().fsTopBarPadVp < 0
                      ? ('当前自动避让系统下拉状态栏（约 ' + this.autoLandscapeTopVp() + 'vp）；拖动滑块可上移至贴顶')
                      : ('已自定义距顶 ' + this.layout().fsTopBarPadVp + ' vp（点右侧可恢复自动避让）'))
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Text(this.layout().fsTopBarPadVp < 0 ? '自动避让' : (this.layout().fsTopBarPadVp + ' vp'))
                    .id('player_layout_top_auto_btn')
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.layout().fsTopBarPadVp < 0 ? Tokens.accentInk : Tokens.accent)
                    .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.layout().fsTopBarPadVp < 0 ? Tokens.accent : Tokens.accentSoft)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      Haptics.tick();
                      this.selectedZone = 'top';
                      this.mutateLayout((l: PlayerControlLayoutConfig) => {
                        l.fsTopBarPadVp = l.fsTopBarPadVp < 0 ? 10 : FS_TOP_PAD_AUTO;
                      });
                    })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Slider({
                  value: this.effectiveLandscapeTopVp(),
                  min: FS_TOP_PAD_MIN,
                  max: FS_TOP_PAD_MAX,
                  step: 1
                })
                  .id('player_layout_top_pad_slider')
                  .selectedColor(Tokens.accent)
                  .onChange((v: number) => {
                    this.selectedZone = 'top';
                    this.mutateLayout((l: PlayerControlLayoutConfig) => {
                      l.fsTopBarPadVp = Math.round(v);
                    });
                  })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 10 })

              SettingsDivider()

              // 横屏顶栏左右内边距
              Column({ space: 6 }) {
                Row({ space: 10 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.adapt_window_width'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_top_bar', 380),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text('横屏顶栏左右边距')
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                  Blank()
                  Text(this.layout().fsTopSidePadVp + ' vp')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.accent)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                Text('向内缩可避让横屏挖孔摄像头，向外扩可让标题与按钮更贴近屏幕边缘')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim2)
                  .width('100%')
                Slider({
                  value: this.layout().fsTopSidePadVp,
                  min: FS_SIDE_PAD_MIN,
                  max: FS_SIDE_PAD_MAX,
                  step: 1
                })
                  .id('player_layout_top_side_slider')
                  .selectedColor(Tokens.accent)
                  .onChange((v: number) => {
                    this.selectedZone = 'top';
                    this.mutateLayout((l: PlayerControlLayoutConfig) => {
                      l.fsTopSidePadVp = Math.round(v);
                    });
                  })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 10 })

              SettingsDivider()

              // 竖屏全屏顶栏纵向微调
              Column({ space: 6 }) {
                Row({ space: 10 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.adapt_window_height'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_top_bar', 380),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text('竖屏全屏顶栏上下微调')
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                  Blank()
                  Text((this.layout().portraitFsTopOffsetVp > 0 ? '+' : '') + this.layout().portraitFsTopOffsetVp + ' vp')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.accent)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                Text('仅影响竖屏全屏状态（默认 0vp 精准对齐状态栏下沿，竖屏半屏不受影响）')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim2)
                  .width('100%')
                Slider({
                  value: this.layout().portraitFsTopOffsetVp,
                  min: PORTRAIT_FS_TOP_OFFSET_MIN,
                  max: PORTRAIT_FS_TOP_OFFSET_MAX,
                  step: 1
                })
                  .selectedColor(Tokens.accent)
                  .onChange((v: number) => {
                    this.mutateLayout((l: PlayerControlLayoutConfig) => {
                      l.portraitFsTopOffsetVp = Math.round(v);
                    });
                  })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 10 })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_top_bar', 380), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_top_bar')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_top_bar', 380), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_top_bar', n); })

            SettingsGroupTitle({
              label: '底栏空间位置与排布',
              entered: this.entered,
              distanceVp: this.cardDist('g_bot_bar', 500)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_bot_bar', n); })

            Column() {
              Column({ space: 6 }) {
                Row({ space: 10 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.align_bottom'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_bot_bar', 540),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text('全屏底栏距底高度')
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                  Blank()
                  Text(this.layout().fsBottomPadVp + ' vp')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.accent)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                Text('增大可抬高底栏避免误触底部手势条，减小可贴近底边扩大视频视野（默认 14vp）')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim2)
                  .width('100%')
                Slider({
                  value: this.layout().fsBottomPadVp,
                  min: FS_BOTTOM_PAD_MIN,
                  max: FS_BOTTOM_PAD_MAX,
                  step: 1
                })
                  .id('player_layout_bottom_pad_slider')
                  .selectedColor(Tokens.accent)
                  .onChange((v: number) => {
                    this.selectedZone = 'bottom';
                    this.mutateLayout((l: PlayerControlLayoutConfig) => {
                      l.fsBottomPadVp = Math.round(v);
                    });
                  })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 10 })

              SettingsDivider()

              Column({ space: 6 }) {
                Row({ space: 10 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.arrow_left_arrow_right'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_bot_bar', 540),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Column({ space: 2 }) {
                    Text('全屏底栏左右边距')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.fg)
                    Text(this.layout().fsBottomSidePadVp < 0
                      ? '当前自动避让屏幕底部圆角（横屏默认 22vp 起）'
                      : ('已自定义左右边距 ' + this.layout().fsBottomSidePadVp + ' vp'))
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Text(this.layout().fsBottomSidePadVp < 0 ? '自动圆角' : (this.layout().fsBottomSidePadVp + ' vp'))
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.layout().fsBottomSidePadVp < 0 ? Tokens.accentInk : Tokens.accent)
                    .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.layout().fsBottomSidePadVp < 0 ? Tokens.accent : Tokens.accentSoft)
                    .onClick(() => {
                      Haptics.tick();
                      this.selectedZone = 'bottom';
                      this.mutateLayout((l: PlayerControlLayoutConfig) => {
                        l.fsBottomSidePadVp = l.fsBottomSidePadVp < 0 ? 16 : FS_BOTTOM_SIDE_AUTO;
                      });
                    })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Slider({
                  value: this.effectiveBottomSideVp(),
                  min: FS_SIDE_PAD_MIN,
                  max: FS_SIDE_PAD_MAX,
                  step: 1
                })
                  .selectedColor(Tokens.accent)
                  .onChange((v: number) => {
                    this.selectedZone = 'bottom';
                    this.mutateLayout((l: PlayerControlLayoutConfig) => {
                      l.fsBottomSidePadVp = Math.round(v);
                    });
                  })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 10 })

              SettingsDivider()

              SettingsChipSelectorRow({
                icon: $r('sys.symbol.arrow_2_circlepath'),
                title: '双行底栏上下排布顺序',
                subtitle: '控制进度条与操作按钮行谁在上方（单手党可将进度条放最底边）',
                options: BOTTOM_ORDER_OPTS,
                selectedId: this.layout().fsBottomRowOrder,
                idPrefix: 'pl_bot_order',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_bot_bar', 540),
                onPick: (id: string) => {
                  this.selectedZone = 'bottom';
                  this.mutateLayout((l: PlayerControlLayoutConfig) => {
                    l.fsBottomRowOrder = id === 'actions_top' ? 'actions_top' : 'progress_top';
                  });
                }
              })

              SettingsDivider()

              SettingsChipSelectorRow({
                icon: $r('sys.symbol.slider_horizontal_2'),
                title: '基础控制栏风格',
                subtitle: '所有未单独定制的按钮均按此基础风格自动分布',
                options: CTRL_STYLE_OPTS,
                selectedId: this.cfg.playerControlBarStyle === 'classic' ? 'classic' : 'clean',
                idPrefix: 'pl_ctrl_style',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_bot_bar', 540),
                onPick: (id: string) => {
                  this.save((c: AppSettings) => {
                    c.playerControlBarStyle = id === 'classic' ? 'classic' : 'clean';
                  });
                }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_bot_bar', 540), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_bot_bar')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_bot_bar', 540), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_bot_bar', n); })
          } else if (this.activeTab === 'slots') {
            SettingsGroupTitle({
              label: '全屏 / 宽屏按钮位置自由分配',
              entered: this.entered,
              distanceVp: this.cardDist('g_slots', 340)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_slots', n); })

            Column() {
              SettingsChipSelectorRow({
                icon: $r('sys.symbol.ellipsis_message_fill'),
                title: '弹幕开关与样式设置',
                subtitle: '选「底栏」将与发弹幕合并为一颗胶囊，选「顶栏」还原顶栏二合一按钮',
                options: SLOT_4_OPTS,
                selectedId: this.layout().danmakuCtrlPos,
                idPrefix: 'pl_slot_dm',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slots', 380),
                onPick: (id: string) => {
                  this.mutateLayout((l: PlayerControlLayoutConfig) => { l.danmakuCtrlPos = id as ControlSlotPlacement; });
                }
              })
              SettingsDivider()
              SettingsChipSelectorRow({
                icon: $r('sys.symbol.hd_square_fill'),
                title: '画质清晰度按钮',
                subtitle: '选「收纳」仅在「更多」工具箱中切换画质',
                options: SLOT_4_OPTS,
                selectedId: this.layout().qualityBtnPos,
                idPrefix: 'pl_slot_qn',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slots', 380),
                onPick: (id: string) => {
                  this.mutateLayout((l: PlayerControlLayoutConfig) => { l.qualityBtnPos = id as ControlSlotPlacement; });
                }
              })
              SettingsDivider()
              SettingsChipSelectorRow({
                icon: $r('sys.symbol.bolt_fill'),
                title: '播放倍速按钮',
                subtitle: '自由摆放在顶栏、底栏或收纳进「更多」',
                options: SLOT_4_OPTS,
                selectedId: this.layout().speedBtnPos,
                idPrefix: 'pl_slot_sp',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slots', 380),
                onPick: (id: string) => {
                  this.mutateLayout((l: PlayerControlLayoutConfig) => { l.speedBtnPos = id as ControlSlotPlacement; });
                }
              })
              SettingsDivider()
              SettingsChipSelectorRow({
                icon: $r('sys.symbol.AI_subtitles'),
                title: 'AI 字幕按钮栏位',
                subtitle: '竖屏半屏与全屏同步生效；选顶栏或底栏时若此前隐藏将自动恢复显示',
                options: SLOT_4_OPTS,
                selectedId: this.layout().subtitleBtnPos,
                idPrefix: 'pl_slot_sub',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slots', 380),
                onPick: (id: string) => {
                  const slot: ControlSlotPlacement = id as ControlSlotPlacement;
                  let autoRestored: boolean = false;
                  this.save((c: AppSettings) => {
                    c.playerLayout = clonePlayerControlLayout(c.playerLayout);
                    c.playerLayout.subtitleBtnPos = slot;
                    if ((slot === 'top' || slot === 'bottom') && normalizeSubtitleBtnMode(c.playerSubtitleBtnMode) === 'off') {
                      c.playerSubtitleBtnMode = 'all';
                      autoRestored = true;
                    }
                  });
                  if (autoRestored) {
                    Toast.info('已同步开启 AI 字幕控件按钮（全部画面）');
                  }
                }
              })
              SettingsDivider()
              SettingsChipSelectorRow({
                icon: $r('sys.symbol.eye'),
                title: 'AI 字幕按钮显示范围',
                subtitle: '默认在竖屏半屏与全屏均直接展示，可随时切换为仅全屏/仅可用时/隐藏',
                options: SUBTITLE_SCOPE_OPTS,
                selectedId: normalizeSubtitleBtnMode(this.cfg.playerSubtitleBtnMode),
                idPrefix: 'pl_sub_scope',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slots', 380),
                onPick: (id: string) => {
                  const nextMode: string = normalizeSubtitleBtnMode(id);
                  this.save((c: AppSettings) => {
                    c.playerSubtitleBtnMode = nextMode;
                    if (nextMode !== 'off' && c.playerLayout.subtitleBtnPos === 'hidden') {
                      c.playerLayout = clonePlayerControlLayout(c.playerLayout);
                      c.playerLayout.subtitleBtnPos = 'auto';
                    }
                  });
                }
              })
              SettingsDivider()
              SettingsChipSelectorRow({
                icon: $r('sys.symbol.hand_tap'),
                title: 'AI 字幕按钮点击方式',
                subtitle: '默认单击直接一键开关字幕（长按选轨与样式），也可切回单击打开字幕面板',
                options: SUBTITLE_TAP_OPTS,
                selectedId: normalizeSubtitleBtnTapMode(this.cfg.playerSubtitleBtnTapMode),
                idPrefix: 'pl_sub_tap',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slots', 380),
                onPick: (id: string) => {
                  this.save((c: AppSettings) => {
                    c.playerSubtitleBtnTapMode = normalizeSubtitleBtnTapMode(id);
                  });
                }
              })
              SettingsDivider()
              SettingsChipSelectorRow({
                icon: $r('sys.symbol.aspectratio'),
                title: '画面比例切换按钮',
                subtitle: '可在全屏顶栏或底栏一键循环切画面比例',
                options: SLOT_4_OPTS,
                selectedId: this.layout().aspectBtnPos,
                idPrefix: 'pl_slot_aspect',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slots', 380),
                onPick: (id: string) => {
                  this.mutateLayout((l: PlayerControlLayoutConfig) => { l.aspectBtnPos = id as ControlSlotPlacement; });
                }
              })
              SettingsDivider()
              SettingsChipSelectorRow({
                icon: $r('sys.symbol.TV_tv'),
                title: '投屏电视按钮',
                subtitle: '选「收纳」时仅在投屏连接中自动亮起提示，平时不占空间',
                options: SLOT_4_OPTS,
                selectedId: this.layout().castBtnPos,
                idPrefix: 'pl_slot_cast',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slots', 380),
                onPick: (id: string) => {
                  this.mutateLayout((l: PlayerControlLayoutConfig) => { l.castBtnPos = id as ControlSlotPlacement; });
                }
              })
              SettingsDivider()
              SettingsChipSelectorRow({
                icon: $r('sys.symbol.camera'),
                title: '无弹幕视频截图按钮',
                subtitle: '一键截取当前无弹幕原始比例视频帧并保存至相册，选「收纳」仅保留在更多工具箱',
                options: SLOT_4_OPTS,
                selectedId: this.layout().screenshotBtnPos,
                idPrefix: 'pl_slot_shot',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slots', 380),
                onPick: (id: string) => {
                  this.mutateLayout((l: PlayerControlLayoutConfig) => { l.screenshotBtnPos = id as ControlSlotPlacement; });
                }
              })
              SettingsDivider()
              SettingsChipSelectorRow({
                icon: $r('sys.symbol.list_bullet'),
                title: '弹幕数快捷入口',
                subtitle: '在横屏宽屏顶栏展示弹幕总数并一键打开弹幕列表',
                options: DM_COUNT_OPTS,
                selectedId: this.layout().danmakuCountPos,
                idPrefix: 'pl_slot_dmcnt',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_slots', 380),
                onPick: (id: string) => {
                  this.mutateLayout((l: PlayerControlLayoutConfig) => { l.danmakuCountPos = id as DanmakuCountPlacement; });
                }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_slots', 380), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_slots')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_slots', 380), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_slots', n); })
          } else if (this.activeTab === 'side') {
            SettingsGroupTitle({
              label: '全屏锁屏按钮位置',
              entered: this.entered,
              distanceVp: this.cardDist('g_lock_pos', 340)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_lock_pos', n); })

            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.lock_fill'),
                title: '全屏显示锁屏按钮',
                subtitle: '关闭后隐藏左右防误触锁屏键',
                isOn: this.cfg.showFullscreenLockBtn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_lock_pos', 380),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.showFullscreenLockBtn = v; });
                }
              })
              SettingsDivider()
              SettingsChipSelectorRow({
                icon: $r('sys.symbol.rectangle_split_2x1'),
                title: '锁屏按钮所在侧边',
                subtitle: '支持仅放左侧、仅放右侧或左右双侧对称',
                options: LOCK_SIDE_OPTS,
                selectedId: this.layout().lockBtnSide,
                idPrefix: 'pl_lock_side',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_lock_pos', 380),
                onPick: (id: string) => {
                  this.selectedZone = 'lock';
                  this.save((c: AppSettings) => {
                    c.playerLayout.lockBtnSide = id as LockBtnSideMode;
                    if (id === 'both') {
                      c.fullscreenRightLock = true;
                    } else if (id === 'left') {
                      c.fullscreenRightLock = false;
                    }
                  });
                }
              })
              SettingsDivider()
              Column({ space: 6 }) {
                Row({ space: 10 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.adapt_window_height'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_lock_pos', 380),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text('锁屏按钮纵向位置')
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                  Blank()
                  Text(this.layout().lockBtnPosY + '%')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.accent)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                Text('默认 43% 居中偏上；调至 60%~75% 方便大拇指单手解锁')
                  .fontSize(11.5)
                  .fontColor(Tokens.dim2)
                  .width('100%')
                Slider({
                  value: this.layout().lockBtnPosY,
                  min: LOCK_POS_Y_MIN,
                  max: LOCK_POS_Y_MAX,
                  step: 1
                })
                  .id('player_layout_lock_y_slider')
                  .selectedColor(Tokens.accent)
                  .onChange((v: number) => {
                    this.selectedZone = 'lock';
                    this.mutateLayout((l: PlayerControlLayoutConfig) => {
                      l.lockBtnPosY = Math.round(v);
                    });
                  })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 10 })

              SettingsDivider()
              Column({ space: 6 }) {
                Row({ space: 10 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.adapt_window_width'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_lock_pos', 380),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text('锁屏按钮距侧边距离')
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                  Blank()
                  Text(this.layout().lockBtnEdgePadVp + ' vp')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.accent)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                Slider({
                  value: this.layout().lockBtnEdgePadVp,
                  min: LOCK_EDGE_PAD_MIN,
                  max: LOCK_EDGE_PAD_MAX,
                  step: 1
                })
                  .selectedColor(Tokens.accent)
                  .onChange((v: number) => {
                    this.selectedZone = 'lock';
                    this.mutateLayout((l: PlayerControlLayoutConfig) => {
                      l.lockBtnEdgePadVp = Math.round(v);
                    });
                  })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 10 })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_lock_pos', 380), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_lock_pos')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_lock_pos', 380), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_lock_pos', n); })

            SettingsGroupTitle({
              label: '空降跳过胶囊位置',
              entered: this.entered,
              distanceVp: this.cardDist('g_sponsor_pos', 500)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_sponsor_pos', n); })

            Column() {
              SettingsChipSelectorRow({
                icon: $r('sys.symbol.paperplane_fill'),
                title: '跳过胶囊停靠侧边',
                subtitle: '全屏遇到广告/恰饭等手动跳过片段时，胶囊展示在左侧或右侧',
                options: SPONSOR_SIDE_OPTS,
                selectedId: this.layout().sponsorPillSide,
                idPrefix: 'pl_sponsor_side',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_sponsor_pos', 540),
                onPick: (id: string) => {
                  this.selectedZone = 'sponsor';
                  this.mutateLayout((l: PlayerControlLayoutConfig) => {
                    l.sponsorPillSide = id === 'right' ? 'right' : 'left';
                  });
                }
              })
              SettingsDivider()
              Column({ space: 6 }) {
                Row({ space: 10 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.fast_forward'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_sponsor_pos', 540),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Text('跳过胶囊纵向位置')
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.fg)
                  Blank()
                  Text(this.layout().sponsorPillPosY + '%')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.accent)
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)
                Slider({
                  value: this.layout().sponsorPillPosY,
                  min: SPONSOR_POS_Y_MIN,
                  max: SPONSOR_POS_Y_MAX,
                  step: 1
                })
                  .selectedColor(Tokens.accent)
                  .onChange((v: number) => {
                    this.selectedZone = 'sponsor';
                    this.mutateLayout((l: PlayerControlLayoutConfig) => {
                      l.sponsorPillPosY = Math.round(v);
                    });
                  })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 10 })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_sponsor_pos', 540), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_sponsor_pos')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_sponsor_pos', 540), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_sponsor_pos', n); })
          } else {
            SettingsGroupTitle({
              label: '全屏时间 / 电量 / 网络胶囊位置',
              entered: this.entered,
              distanceVp: this.cardDist('g_status_pos', 340)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_status_pos', n); })

            Column() {
              SettingsChipSelectorRow({
                icon: $r('sys.symbol.clock'),
                title: '唤出控制栏时状态胶囊位置',
                subtitle: '可强行单行并入顶栏、固定第二行或移至底栏上方，彻底避免顶栏额外换行',
                options: FS_STATUS_POS_OPTS,
                selectedId: this.layout().fsStatusPos,
                idPrefix: 'pl_status_pos',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_status_pos', 380),
                onPick: (id: string) => {
                  this.selectedZone = 'status';
                  this.mutateLayout((l: PlayerControlLayoutConfig) => {
                    l.fsStatusPos = id as FsStatusPosMode;
                  });
                }
              })
              SettingsDivider()
              SettingsChipSelectorRow({
                icon: $r('sys.symbol.enlarge_window'),
                title: '全屏常驻轻透状态浮标角落',
                subtitle: '开启「全屏常驻显示」且隐藏控制栏或锁屏时的停靠角落',
                options: FLOAT_CORNER_OPTS,
                selectedId: this.layout().fsClockFloatPos,
                idPrefix: 'pl_float_corner',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_status_pos', 380),
                onPick: (id: string) => {
                  this.mutateLayout((l: PlayerControlLayoutConfig) => {
                    l.fsClockFloatPos = id as FsClockFloatCorner;
                  });
                }
              })
              SettingsDivider()
              Column({ space: 6 }) {
                Row({ space: 10 }) {
                  VividSpinIcon({
                    symbol: $r('sys.symbol.align_top'),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_status_pos', 380),
                    glyphSize: 20,
                    slotSize: 22
                  })
                  Column({ space: 2 }) {
                    Text('常驻状态浮标距顶/底边距离')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.fg)
                    Text(this.layout().fsClockFloatEdgeVp < 0
                      ? '当前默认 10vp（点击右侧可切换自定义距离）'
                      : ('当前自定义 ' + this.layout().fsClockFloatEdgeVp + ' vp'))
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  Text(this.layout().fsClockFloatEdgeVp < 0 ? '默认' : (this.layout().fsClockFloatEdgeVp + ' vp'))
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.layout().fsClockFloatEdgeVp < 0 ? Tokens.accentInk : Tokens.accent)
                    .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.layout().fsClockFloatEdgeVp < 0 ? Tokens.accent : Tokens.accentSoft)
                    .onClick(() => {
                      Haptics.tick();
                      this.mutateLayout((l: PlayerControlLayoutConfig) => {
                        l.fsClockFloatEdgeVp = l.fsClockFloatEdgeVp < 0 ? 10 : FLOAT_CLOCK_EDGE_AUTO;
                      });
                    })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                Slider({
                  value: this.layout().fsClockFloatEdgeVp >= 0 ? this.layout().fsClockFloatEdgeVp : 10,
                  min: FLOAT_CLOCK_EDGE_MIN,
                  max: FLOAT_CLOCK_EDGE_MAX,
                  step: 1
                })
                  .selectedColor(Tokens.accent)
                  .onChange((v: number) => {
                    this.mutateLayout((l: PlayerControlLayoutConfig) => {
                      l.fsClockFloatEdgeVp = Math.round(v);
                    });
                  })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 12, bottom: 10 })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_status_pos', 380), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_status_pos')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_status_pos', 380), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_status_pos', n); })

            SettingsGroupTitle({
              label: '同时在看人数位置',
              entered: this.entered,
              distanceVp: this.cardDist('g_online_pos', 500)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_online_pos', n); })

            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.person_2'),
                title: '显示同时在看人数',
                isOn: this.cfg.showOnlineWatching,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_online_pos', 540),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.showOnlineWatching = v; });
                }
              })
              SettingsDivider()
              SettingsChipSelectorRow({
                icon: $r('sys.symbol.eye'),
                title: '全屏 / 宽屏在看人数胶囊位置',
                subtitle: '简洁顶栏默认放第二行左对齐；改为「顶栏行内」可进一步压薄顶栏高度',
                options: ONLINE_POS_OPTS,
                selectedId: this.layout().onlinePillPos,
                idPrefix: 'pl_online_pos',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_online_pos', 540),
                onPick: (id: string) => {
                  this.mutateLayout((l: PlayerControlLayoutConfig) => {
                    l.onlinePillPos = id as OnlinePillPosMode;
                  });
                }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_online_pos', 540), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_online_pos')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_online_pos', 540), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_online_pos', n); })
          }

          SettingsGroupTitle({
            label: '关联界面自定义',
            entered: this.entered,
            distanceVp: this.cardDist('g_rel_custom', 660)
          })
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_rel_custom', n); })

          Column() {
            SettingsLinkRow({
              icon: $r('sys.symbol.AI_subtitles'),
              title: 'AI 字幕位置与样式自定义',
              subtitle: '调节横屏 / 竖屏字幕距底比例、字号、对齐与底框样式',
              entered: this.entered,
              cardDelay: this.cardDelayOf('c_rel_custom', 700),
              onTap: () => {
                this.stack.pushPathByName('settings_danmaku', makeSettingsAnchorParam('subtitle'));
              }
            })
            SettingsDivider()
            SettingsLinkRow({
              icon: $r('sys.symbol.uiwindow_split_1x2'),
              title: '首页顶栏与底栏自由编排',
              subtitle: '自由拖拽主页底部胶囊、独立圆钮与顶栏扩展入口位置',
              entered: this.entered,
              cardDelay: this.cardDelayOf('c_rel_custom', 700),
              onTap: () => {
                this.stack.pushPathByName('settings_dock_custom', null);
              }
            })
          }
          .width('100%')
          .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
          .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
          .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
          .clip(true)
          .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
          .animation(this.useBloom() && this.entered
            ? Motion.bloomOpacityAnimByDist(this.cardDist('c_rel_custom', 700), this.motionMode, Motion.BASE_DELAY_SECONDARY)
            : null)
          .scale({
            x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
            y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
            centerY: this.wave.scaleCenterY('c_rel_custom')
          })
          .animation(this.useBloom() && this.entered
            ? Motion.bloomTransformAnimByDist(this.cardDist('c_rel_custom', 700), this.motionMode, Motion.BASE_DELAY_SECONDARY)
            : null)
          .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_rel_custom', n); })

            SettingsBottomSpacer()
          }
          .width('100%')
          .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0
            ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) }
            : {})
          .padding({ left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp) })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .onDidScroll(() => {
        this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
      })
      .onScrollStop(() => {
        this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
      })
      .edgeEffect(EdgeEffect.Spring)
      .align(Alignment.Top)
    }
    .title(
      { builder: () => { this.titleBarBuilder(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }

  @Builder
  titleBarBuilder() {
    SettingsHeader({
      title: '播放界面按键大小与位置',
      topInset: this.topInset,
      scrolled: this.headerScrolled,
      onBack: () => {
        this.stack.pop();
      }
    })
  }
}
