import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { AppIconCatalog } from '../../common/AppIconCatalog';
import {
  formatLockNonPlayerPortraitSubtitle,
  formatLockNonPlayerPortraitTitle,
  formatLockNonPlayerPortraitToast
} from '../../common/AppOrientationPolicy';
import { SettingsSimpleModeExpandBar } from './SettingsModeSwitcherCard';
import {
  normalizeLaunchSplashCoverChoreo
} from '../../common/LaunchCoverChoreoPolicy';
import {
  LAUNCH_SPLASH_ICON_NONE,
  LAUNCH_SPLASH_MODE_OPTIONS,
  LaunchSplashIconMode,
  isLaunchSplashDisabled,
  launchSplashIconModeLabel,
  normalizeLaunchSplashIconMode
} from '../../common/LaunchSplashPolicy';
import { FloatingBarSpec } from '../../common/Chrome';
import {
  dynDetailTopBarAutoHideSubtitle,
  dynDetailTopBarAutoHideToast
} from '../../common/SubPageTopBarPolicy';
import {
  DOCK_BOTTOM_OFFSET_DEFAULT,
  DOCK_BOTTOM_OFFSET_MAX,
  DOCK_BOTTOM_OFFSET_MIN,
  DOCK_BOTTOM_OFFSET_PRESETS,
  DOCK_SYSTEM_DEFAULT_HEIGHT_VP,
  DockBottomOffsetPreset,
  dockAlwaysShowSubtitle,
  dockAlwaysShowToast,
  dockBottomOffsetBadge,
  dockBottomOffsetSummary,
  normalizeDockBottomOffset,
  resolveDockBaseOrbSizeVp,
  resolveDockBottomMarginVp,
  resolveDockCompactViewport,
  shouldShowDockActiveBg,
  summarizeDockCustom
} from '../../common/DockConfig';
import {
  DOCK_DYNAMIC_BADGE_COUNT,
  DOCK_DYNAMIC_BADGE_DOT,
  DOCK_DYNAMIC_BADGE_OFF,
  DockDynamicBadgeMode,
  dockDynamicBadgeModeDesc,
  dockDynamicBadgeModeLabel,
  normalizeDockDynamicBadgeMode
} from '../../common/DynamicUnreadPolicy';
import {
  TABLET_NAV_MODE_BOTTOM,
  TABLET_NAV_MODE_SIDE_LEFT,
  TABLET_NAV_MODE_SIDE_RIGHT,
  TabletNavMode,
  normalizeTabletNavMode,
  tabletNavModeDesc,
  tabletNavModeLabel,
  tabletNavModeShortLabel,
  tabletNavModeToast
} from '../../common/TabletNavPolicy';
import {
  FONT_SCALE_DEFAULT,
  FONT_SCALE_MAX,
  FONT_SCALE_MIN,
  FONT_SCALE_PRESETS,
  FONT_SCALE_SYSTEM,
  PC_UI_SCALE_DEFAULT,
  PC_UI_SCALE_PRESETS,
  ScalePreset,
  UI_SCALE_MAX,
  UI_SCALE_MIN,
  UI_SCALE_PRESETS,
  UI_SCALE_SYSTEM,
  fontScaleSummary,
  normalizeFontScale,
  normalizePcUiScale,
  normalizeUiScale,
  pcUiScaleSummary,
  uiScaleSummary
} from '../../common/DisplayScale';
import { Haptics } from '../../common/Haptics';
import { Mat, topBarMaskShortLabel } from '../../common/Mat';
import { bottomBarMaskShortLabel } from '../../common/SafeAreaReservePolicy';
import {
  ANIM_SPEED_BALANCED,
  BloomWaveTracker,
  ENTER_ANIM_GLOW,
  ENTER_ANIM_OFF,
  Motion,
  MOTION_VIVID
} from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { THEME_AUTO, THEME_DARK, THEME_LIGHT, applyAccentColor, applyPureBlackDark, requestThemeSwitch } from '../../common/Theme';
import { Toast } from '../../common/Toast';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ACCENT_PRESETS, AccentPreset, ThemePalette, Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  PlayerInfoBoxStyle,
  normalizePlayerInfoBoxStyle,
  playerInfoBoxStyleShortLabel,
  playerInfoBoxStyleToastText
} from '../player/PlayerInfoBoxStylePolicy';
import { PlayerInfoBoxStyleSheet } from './PlayerInfoBoxStyleSheet';
import {
  HomeCoverAspectRatio,
  homeCoverAspectShortLabel,
  homeCoverAspectToastText,
  normalizeHomeCoverAspectRatio
} from '../home/HomeCoverAspectPolicy';
import { HomeCoverAspectSheet } from './HomeCoverAspectSheet';
import {
  HOME_COVER_MARGIN_DEFAULT_VP,
  homeCoverMarginShortLabel,
  homeCoverMarginSubtitle,
  homeCoverMarginToastText,
  normalizeHomeCoverMarginVp
} from '../home/HomeCoverMarginPolicy';
import { HomeCoverMarginSheet } from './HomeCoverMarginSheet';
import {
  HOME_TAB_RCMD,
  HomeTabId,
  homeTabLabel,
  normalizeHomeTabs,
  resolveEffectiveHomeTab,
  summarizeHomeTabs
} from '../home/HomeTabsConfig';
import { HomeTabsCustomSheet } from '../home/HomeTabsCustomSheet';
import {
  SettingsAdvancedVisualPage,
  countPowerVisualSwitches,
  summarizeAdvancedVisual
} from './SettingsAdvancedVisualPage';
import { SettingsAppIconPage } from './SettingsAppIconPage';
import { makeSettingsAnchorParam } from './SettingsRegistry';
import {
  PureBlackDarkToggleDecision,
  evaluatePureBlackDarkToggle,
  pureBlackDarkToggleSubtitle
} from './SettingsSwitchRules';
import {
  DockDynamicPreviewBadge,
  OptionSheetContent,
  PickOption,
  SettingsBottomSpacer,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsSwitch,
  SettingsToggleRow,
  settingsCardBorder,
  settingsReactiveChipBg,
  settingsReactiveChipFg,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH,
  settingsFootnotePadH
} from './SettingsWidgets';

export {
  SettingsAdvancedVisualPage,
  SettingsAppIconPage,
  countPowerVisualSwitches,
  summarizeAdvancedVisual
};

const THEME_OPTIONS: PickOption[] = [
  { id: THEME_AUTO, label: '跟随系统', desc: '自动随鸿蒙系统深浅模式切换' },
  { id: THEME_LIGHT, label: '浅色', desc: '明亮干净的日间视觉' },
  { id: THEME_DARK, label: '深色', desc: '深邃低眩光夜间护眼视觉' }
];

const LAUNCH_SPLASH_PICK_OPTIONS: PickOption[] = [
  { id: LAUNCH_SPLASH_MODE_OPTIONS[0].id, label: LAUNCH_SPLASH_MODE_OPTIONS[0].label, desc: LAUNCH_SPLASH_MODE_OPTIONS[0].desc },
  { id: LAUNCH_SPLASH_MODE_OPTIONS[1].id, label: LAUNCH_SPLASH_MODE_OPTIONS[1].label, desc: LAUNCH_SPLASH_MODE_OPTIONS[1].desc },
  { id: LAUNCH_SPLASH_MODE_OPTIONS[2].id, label: LAUNCH_SPLASH_MODE_OPTIONS[2].label, desc: LAUNCH_SPLASH_MODE_OPTIONS[2].desc }
];

const LAYOUT_OPTIONS: PickOption[] = [
  { id: 'list', label: '长条', desc: '单列横向卡片，标题与播放量一目了然' },
  { id: 'grid2', label: '双列卡', desc: '经典双列瀑布流，一屏信息均衡' },
  { id: 'grid3', label: '三列卡', desc: '高密度三列浏览，快速扫图' },
  { id: 'large', label: '大封面', desc: '16:9 宽幅大封面沉浸卡片' }
];

const DYN_LAYOUT_OPTIONS: PickOption[] = [
  { id: '', label: '自动', desc: '平板/大屏默认多列瀑布流，手机默认大卡片' },
  { id: 'list', label: '长条', desc: '紧凑横向条卡片，平板自动扩展为 2~3 列' },
  { id: 'grid2', label: '双列卡', desc: '均衡瀑布流卡片，平板自动扩展为 3~5 列' },
  { id: 'grid3', label: '三列卡', desc: '高密度多列紧凑视图，平板自动扩展为 4~5 列' },
  { id: 'large', label: '大卡片', desc: '经典完整动态卡片（大屏居中限宽阅读）' }
];

const ANIM_OPTIONS: PickOption[] = [
  { id: 'scale', label: '缩放展开', desc: '由小到大弹性绽放入场，动感鲜明（默认）' },
  { id: 'glow', label: '微亮落位', desc: '斜向柔光扫过提亮并轻缓落位，通透细腻' },
  { id: 'float', label: '上浮', desc: '自下而上大幅顺滑上浮入场，层次清晰' },
  { id: 'off', label: '关闭', desc: '关闭条目入场动效，卡片直接呈现' }
];
const ANIM_PREVIEW_IDX: number[] = [0, 1];

const TOP_BAR_WIDTH_OPTIONS: PickOption[] = [
  { id: 'fill', label: '铺满', desc: '延伸至右侧按钮，频道标签均匀分布' },
  { id: 'standard', label: '标准', desc: '默认舒适触控胶囊（248vp）' },
  { id: 'compact', label: '紧凑', desc: '精炼小巧胶囊，释放更多顶栏留白（212vp）' },
  { id: 'mini', label: '迷你', desc: '极致轻巧窄幅顶栏，保留更多画面（182vp）' }
];

const DOCK_WIDTH_OPTIONS: PickOption[] = [
  { id: 'auto', label: '自适应', desc: '根据屏幕宽度自动匹配最佳比例' },
  { id: 'standard', label: '标准', desc: '宽裕舒适触控胶囊（248vp）' },
  { id: 'compact', label: '紧凑', desc: '精炼小巧胶囊（212vp）' },
  { id: 'mini', label: '迷你', desc: '极致极简底栏，释放更多画面（182vp）' }
];

const DOCK_LAYOUT_OPTIONS: PickOption[] = [
  { id: 'center', label: '居中', desc: '导航胶囊与右侧功能圆钮整体居中紧邻（默认）' },
  { id: 'split', label: '分开', desc: '导航胶囊靠左、快捷按钮靠右两端分布' }
];

const DOCK_DYNAMIC_BADGE_OPTIONS: PickOption[] = [
  { id: DOCK_DYNAMIC_BADGE_OFF, label: '关闭（默认）', desc: '不显示角标，也不检查新动态' },
  { id: DOCK_DYNAMIC_BADGE_COUNT, label: '数字角标', desc: dockDynamicBadgeModeDesc(DOCK_DYNAMIC_BADGE_COUNT) },
  { id: DOCK_DYNAMIC_BADGE_DOT, label: '精简红点', desc: dockDynamicBadgeModeDesc(DOCK_DYNAMIC_BADGE_DOT) }
];

const TABLET_NAV_MODE_OPTIONS: PickOption[] = [
  { id: TABLET_NAV_MODE_BOTTOM, label: tabletNavModeLabel(TABLET_NAV_MODE_BOTTOM), desc: tabletNavModeDesc(TABLET_NAV_MODE_BOTTOM) },
  { id: TABLET_NAV_MODE_SIDE_LEFT, label: tabletNavModeLabel(TABLET_NAV_MODE_SIDE_LEFT), desc: tabletNavModeDesc(TABLET_NAV_MODE_SIDE_LEFT) },
  { id: TABLET_NAV_MODE_SIDE_RIGHT, label: tabletNavModeLabel(TABLET_NAV_MODE_SIDE_RIGHT), desc: tabletNavModeDesc(TABLET_NAV_MODE_SIDE_RIGHT) }
];

const START_TAB_OPTIONS: PickOption[] = [
  { id: '0', label: '首页（默认）', desc: '启动应用直接进入首页推荐流' },
  { id: '1', label: '动态', desc: '启动应用直接进入关注动态流' },
  { id: '3', label: '听', desc: '启动应用直接进入独立音频与歌单空间' },
  { id: '2', label: '我的', desc: '启动应用直接进入个人中心与稍后再看' }
];

const UP_TAB_OPTIONS: PickOption[] = [
  { id: 'videos', label: '投稿视频（默认）' },
  { id: 'dynamics', label: '动态' }
];

const HOME_SWIPE_OPTIONS: PickOption[] = [
  { id: 'off', label: '关闭横滑切频道', desc: '彻底杜绝首页滑动误切，仅通过顶部标签点击平滑切换' },
  { id: 'normal', label: '标准灵敏度', desc: '横向滑动即可跟手滑移并平滑切换频道' },
  { id: 'anti', label: '防误触（默认）', desc: '需明显横向手势主导才触发跟手滑移，竖滑刷流防误触' },
  { id: 'strong', label: '强防误触', desc: '需严格水平方向手势才触发跟手滑移，单手刷流零误触' }
];

/**
 * 外观设置二级页：
 * - 主题、8色主题色、交互动效双档（灵动/经典，锚点玻璃下拉实时零重启切换）、
 *   双皮肤（沉浸光感/经典实色）与三档材质、条目展示与入场动效、底栏配置、三级线性马达震动反馈；
 * - 全页采用真实空间距离瀑布绽放（中心轴等比生长，零纵向抖动）与二段 180° 旋正纯色图标。
 */
@Component
export struct SettingsAppearancePage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_appearance');
  @Prop anchorId: string = '';
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('simpleSettingsMode') simpleSettingsMode: boolean = false;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;
  @StorageLink('sysFontScale') sysFontScale: number = 1.0;
  @StorageLink('effectiveFontScale') effectiveFontScale: number = 1.0;
  @StorageLink('effectiveUiScale') effectiveUiScale: number = 1.0;
  @StorageLink(StorageKeys.FREE_WINDOW_MODE) freeWindowMode: boolean = false;
  @StorageLink('uiScaleClamped') uiScaleClamped: boolean = false;
  @StorageLink('uiScaleSupported') uiScaleSupported: boolean = true;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private activeSheet: string = ''; // '' | 'theme' | 'accent' | 'fontScale' | 'uiScale' | 'pcUiScale' | 'layout' | 'dynLayout' | 'anim' | 'topBarW' | 'dockW' | 'dockL' | 'dockHeight' | 'startTab' | 'homeTab' | 'homeSwipe' | 'upTab'
  @State private sheetOpen: boolean = false;
  @State private fontSliderPct: number = 100;
  @State private fontSliding: boolean = false;
  @State private uiSliderPct: number = 100;
  @State private uiSliding: boolean = false;
  @State private pcUiSliderPct: number = 135;
  @State private pcUiSliding: boolean = false;
  @State private dockOffsetSlider: number = DOCK_BOTTOM_OFFSET_DEFAULT;
  @State private dockOffsetSliding: boolean = false;
  @State private tabletPreviewCollapsed: boolean = false;
  @State private entered: boolean = true;
  @State private animPreviewEntered: boolean = true;
  @State private highlightAnchor: string = '';

  @State private headerScrolled: boolean = false;
  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;
  private animPreviewTimer: number = -1;
  private highlightTimer: number = -1;
  private anchorScrolled: boolean = false;
  private lastRev: number = -1;

  aboutToAppear(): void {
    this.syncFromStore();
    if (this.anchorId !== '') {
      this.highlightAnchor = this.anchorId;
      this.scheduleHighlightClear();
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

  private syncFromStore(): void {
    this.cfg = PrefsStore.settings();
    if (!this.dockOffsetSliding) {
      this.dockOffsetSlider = normalizeDockBottomOffset(this.cfg.dockBottomOffsetVp);
    }
    this.lastRev = this.settingsRev;
  }

  private presetChipBg(selected: boolean): string {
    return settingsReactiveChipBg(selected, this.themeDark, this.pureBlackDark, this.accentRev);
  }

  private presetChipFg(selected: boolean): string {
    return settingsReactiveChipFg(selected, this.themeDark, this.pureBlackDark, this.accentRev, false);
  }

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
  }

  aboutToDisappear(): void {
    this.wave.cancelEnter();
    this.pageTrans.unbind();
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    if (this.animPreviewTimer >= 0) {
      clearTimeout(this.animPreviewTimer);
      this.animPreviewTimer = -1;
    }
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
      this.highlightTimer = -1;
    }
  }

  private scheduleHighlightClear(): void {
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
    }
    this.highlightTimer = setTimeout(() => {
      this.highlightTimer = -1;
      this.highlightAnchor = '';
    }, 2400);
  }

  private recordAnchor(id: string, area: Area): void {
    const y: number = Number(area.position.y);
    if (Number.isFinite(y) && y >= 0 && !this.anchorScrolled && this.anchorId === id) {
      this.anchorScrolled = true;
      const targetY: number = Math.max(0, y - FloatingBarSpec.contentTopPad(this.topInset, false) - 12);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
    }
  }

  private replayAnimPreview(): void {
    if (this.animPreviewTimer >= 0) {
      clearTimeout(this.animPreviewTimer);
      this.animPreviewTimer = -1;
    }
    if (!Motion.isItemEnterAnimEnabled(this.cfg.itemEnterAnim)) {
      this.animPreviewEntered = true;
      return;
    }
    this.animPreviewEntered = false;
    this.animPreviewTimer = setTimeout(() => {
      this.animPreviewTimer = -1;
      this.animPreviewEntered = true;
    }, 100);
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    this.cfg = PrefsStore.settings();
  }

  private openSheet(kind: string): void {
    if (kind === 'fontScale') {
      const base: number = this.cfg.fontScale === FONT_SCALE_SYSTEM ? this.sysFontScale : this.cfg.fontScale;
      this.fontSliderPct = Math.max(80, Math.min(150, Math.round(base * 100)));
      this.fontSliding = false;
    } else if (kind === 'uiScale') {
      const base: number = this.cfg.uiScale === UI_SCALE_SYSTEM ? this.effectiveUiScale : this.cfg.uiScale;
      this.uiSliderPct = Math.max(75, Math.min(160, Math.round(base * 100)));
      this.uiSliding = false;
    } else if (kind === 'pcUiScale') {
      const base: number = this.cfg.pcUiScale === PC_UI_SCALE_DEFAULT
        ? (this.freeWindowMode ? this.effectiveUiScale : 1.35)
        : this.cfg.pcUiScale;
      this.pcUiSliderPct = Math.max(75, Math.min(160, Math.round(base * 100)));
      this.pcUiSliding = false;
    } else if (kind === 'dockHeight') {
      this.dockOffsetSlider = normalizeDockBottomOffset(this.cfg.dockBottomOffsetVp);
      this.dockOffsetSliding = false;
    } else if (kind === 'tabletNavMode') {
      this.tabletPreviewCollapsed = false;
    }
    this.activeSheet = kind;
    this.sheetOpen = true;
    if (kind === 'anim') {
      this.replayAnimPreview();
    }
  }

  private commitFontScale(nextScale: number, showTip: boolean = false): void {
    const normalized: number = normalizeFontScale(nextScale);
    this.fontSliding = false;
    const displayBase: number = normalized === FONT_SCALE_SYSTEM ? this.sysFontScale : normalized;
    this.fontSliderPct = Math.max(80, Math.min(150, Math.round(displayBase * 100)));
    this.save((c: AppSettings) => {
      c.fontScale = normalized;
    });
    if (showTip) {
      Toast.ok('字体大小已设为「' + fontScaleSummary(normalized) + '」');
    }
  }

  private commitUiScale(nextScale: number, showTip: boolean = false): void {
    const normalized: number = normalizeUiScale(nextScale);
    this.uiSliding = false;
    const displayBase: number = normalized === UI_SCALE_SYSTEM ? 1.0 : normalized;
    this.uiSliderPct = Math.max(75, Math.min(160, Math.round(displayBase * 100)));
    this.save((c: AppSettings) => {
      c.uiScale = normalized;
    });
    if (showTip) {
      Toast.ok('界面缩放已设为「' + uiScaleSummary(normalized) + '」');
    }
  }

  private commitPcUiScale(nextScale: number, showTip: boolean = false): void {
    const normalized: number = normalizePcUiScale(nextScale);
    this.pcUiSliding = false;
    const displayBase: number = normalized === PC_UI_SCALE_DEFAULT ? 1.0 : normalized;
    this.pcUiSliderPct = Math.max(75, Math.min(160, Math.round(displayBase * 100)));
    this.save((c: AppSettings) => {
      c.pcUiScale = normalized;
    });
    if (showTip) {
      Toast.ok('电脑模式界面缩放已设为「' + pcUiScaleSummary(normalized) + '」');
    }
  }

  private pcUiBadgeText(): string {
    if (this.pcUiSliding) {
      return this.pcUiSliderPct + '%';
    }
    if (this.cfg.pcUiScale === PC_UI_SCALE_DEFAULT) {
      return this.freeWindowMode
        ? ('跟随全局 · ' + Math.round(this.effectiveUiScale * 100) + '%')
        : '跟随全局';
    }
    return pcUiScaleSummary(this.cfg.pcUiScale);
  }

  private commitDockBottomOffset(nextVal: number, showTip: boolean = false): void {
    const normalized: number = normalizeDockBottomOffset(nextVal);
    this.dockOffsetSliding = false;
    this.dockOffsetSlider = normalized;
    this.save((c: AppSettings) => {
      c.dockBottomOffsetVp = normalized;
    });
    if (showTip) {
      Toast.ok('底部导航栏位置已设为「' + dockBottomOffsetSummary(normalized) + '」');
    }
  }

  private dockOffsetDescOf(offsetVp: number): string {
    const v: number = normalizeDockBottomOffset(offsetVp);
    for (let i = 0; i < DOCK_BOTTOM_OFFSET_PRESETS.length; i++) {
      if (DOCK_BOTTOM_OFFSET_PRESETS[i].offsetVp === v) {
        return DOCK_BOTTOM_OFFSET_PRESETS[i].desc;
      }
    }
    if (v < 0) {
      return '自定义下移贴底，底部内容留白与迷你音频播控条同步联动';
    }
    if (v > 0) {
      return '自定义上移抬高，底部内容留白与迷你音频播控条同步上移避让';
    }
    return '保留原版默认位置与底部安全区间距';
  }

  private dockCurrentHeightVp(): number {
    const compact: boolean = resolveDockCompactViewport(
      this.winWidthVp,
      this.winHeightVp,
      this.effectiveUiScale,
      this.cfg.dockFollowSystemScale
    );
    return resolveDockBaseOrbSizeVp(this.cfg.dockWidth, compact, this.cfg.dockFollowSystemHeight);
  }

  private dockPreviewBarH(): number {
    return Math.max(30, Math.round(this.dockCurrentHeightVp() * 42 / 58));
  }

  private enabledHomeTabOptions(): PickOption[] {
    const enabled: HomeTabId[] = normalizeHomeTabs(this.cfg.homeTabs);
    const out: PickOption[] = [];
    for (let i = 0; i < enabled.length; i++) {
      const id: HomeTabId = enabled[i];
      out.push({
        id: id,
        label: id === HOME_TAB_RCMD ? '推荐（默认）' : homeTabLabel(id)
      });
    }
    return out;
  }

  private effectiveDefaultHomeTabLabel(): string {
    const eff: HomeTabId = resolveEffectiveHomeTab(this.cfg.defaultHomeTab, this.cfg.homeTabs);
    return eff === HOME_TAB_RCMD ? '推荐（默认）' : homeTabLabel(eff);
  }

  private fontPreviewMultiplier(): number {
    if (!this.fontSliding) {
      return 1.0;
    }
    const curEff: number = this.effectiveFontScale > 0.4 ? this.effectiveFontScale : 1.0;
    return (this.fontSliderPct / 100) / curEff;
  }

  private fontBadgeText(): string {
    if (this.fontSliding) {
      return this.fontSliderPct + '%';
    }
    if (this.cfg.fontScale === FONT_SCALE_SYSTEM) {
      return '跟随系统 · ' + Math.round(this.sysFontScale * 100) + '%';
    }
    return fontScaleSummary(this.cfg.fontScale);
  }

  private uiBadgeText(): string {
    if (this.uiSliding) {
      return this.uiSliderPct + '%';
    }
    if (this.cfg.uiScale === UI_SCALE_SYSTEM) {
      return '跟随系统 · ' + Math.round(this.effectiveUiScale * 100) + '%';
    }
    return uiScaleSummary(this.cfg.uiScale);
  }

  private optionLabel(list: PickOption[], id: string): string {
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === id) {
        return list[i].label;
      }
    }
    return list.length > 0 ? list[0].label : '';
  }

  private accentLabel(): string {
    for (let i = 0; i < ACCENT_PRESETS.length; i++) {
      if (ACCENT_PRESETS[i].id === this.cfg.accentId) {
        return ACCENT_PRESETS[i].name;
      }
    }
    return '珊瑚粉';
  }

  private cardDist(key: string, fallback: number): number {
    return this.wave.distanceOf(key, fallback);
  }

  private cardDelayOf(key: string, fallback: number): number {
    return Motion.bloomDelayByDistance(this.cardDist(key, fallback), Motion.BASE_DELAY_SECONDARY);
  }

  private useBloom(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  @Builder
  pickerSheet() {
    if (this.activeSheet === 'accent') {
      Column({ space: 14 }) {
        Text('主题色')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
          .width('100%')

        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween }) {
          ForEach(ACCENT_PRESETS, (p: AccentPreset) => {
            Column({ space: 6 }) {
              Stack({ alignContent: Alignment.Center }) {
                Row()
                  .width(40)
                  .height(40)
                  .borderRadius(20)
                  .backgroundColor(p.light)
                if (this.cfg.accentId === p.id) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(18)
                    .fontColor(['#FFFFFF'])
                    .symbolEffect(Motion.bounceEffect(EffectDirection.UP), true)
                }
              }
              .width(48)
              .height(48)
              .borderRadius(24)
              .border({
                width: this.cfg.accentId === p.id ? 2.5 : 0,
                color: p.light
              })
              Text(p.name)
                .fontSize(11.5)
                .maxFontScale(1.15)
                .maxLines(1)
                .fontWeight(this.cfg.accentId === p.id ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.cfg.accentId === p.id ? this.pal.accent : this.pal.dim)
            }
            .width('24%')
            .margin({ bottom: 12 })
            .alignItems(HorizontalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.tick();
              applyAccentColor(p.id);
              this.save((c: AppSettings) => { c.accentId = p.id; });
              this.sheetOpen = false;
            })
          }, (p: AccentPreset) => p.id)
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    } else if (this.activeSheet === 'fontScale') {
      Scroll() {
        Column({ space: 14 }) {
          Row({ space: 6 }) {
            Text('字体大小')
              .fontSize(Tokens.fsSection)
              .minFontSize(13)
              .maxFontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
              .maxFontScale(1.12)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ minWidth: 0 })
              .layoutWeight(1)
            if (this.cfg.fontScale !== FONT_SCALE_DEFAULT) {
              Text('恢复标准')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .maxFontScale(1.1)
                .maxLines(1)
                .padding({ left: this.winWidthVp < 350 ? 8 : 10, right: this.winWidthVp < 350 ? 8 : 10, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  this.commitFontScale(FONT_SCALE_DEFAULT, true);
                })
            }
            Text(this.fontBadgeText())
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.accent)
              .maxFontScale(1.1)
              .maxLines(1)
              .padding({ left: this.winWidthVp < 350 ? 8 : 10, right: this.winWidthVp < 350 ? 8 : 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface2)
              .flexShrink(0)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // 实时字号预览卡片（滑动期间零延迟实时缩放预览，松手或点选即全站秒生效）
          Column({ space: 6 }) {
            Text('实时字号预览')
              .fontSize(11)
              .fontColor(this.pal.dim2)
              .maxFontScale(1.1)
              .width('100%')
            Text('【4K】鸿蒙原生体验分享：更舒适清晰的追番与刷视频字号')
              .fontSize(Tokens.fsBody * this.fontPreviewMultiplier())
              .lineHeight(20 * this.fontPreviewMultiplier())
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Text('BalaBala 频道 · 12.8万播放 · 刚刚')
              .fontSize(Tokens.fsCaption * this.fontPreviewMultiplier())
              .fontColor(this.pal.dim2)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
            Text('评论预览：字号放大后，评论区长文、动态与专栏阅读都会同步变得更清晰省眼。')
              .fontSize(Tokens.fsFoot * this.fontPreviewMultiplier())
              .lineHeight(19 * this.fontPreviewMultiplier())
              .fontColor(this.pal.dim)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 12, bottom: 12 })
          .borderRadius(Tokens.rCard)
          .backgroundColor(this.pal.surface2)
          .border({ width: 0.5, color: this.pal.line })

          // 跟随系统字体开关
          Row({ space: 10 }) {
            Column({ space: 2 }) {
              Text('跟随系统字体')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .maxFontScale(1.15)
              Text('开启后自动同步鸿蒙系统字体大小（当前系统 ' + Math.round(this.sysFontScale * 100) + '%）')
                .fontSize(11.5)
                .fontColor(this.pal.dim2)
                .maxFontScale(1.15)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            SettingsSwitch({
              isOn: this.cfg.fontScale === FONT_SCALE_SYSTEM,
              onChanged: (val: boolean) => {
                if (val) {
                  this.commitFontScale(FONT_SCALE_SYSTEM, false);
                } else {
                  const fallback: number = Math.max(FONT_SCALE_MIN, Math.min(FONT_SCALE_MAX, this.sysFontScale));
                  this.commitFontScale(fallback, false);
                }
              }
            })
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.pal.surface2)
          .alignItems(VerticalAlign.Center)

          // 底栏完全跟随系统界面缩放开关（同步直达，简洁模式也可调节）
          Row({ space: 10 }) {
            Column({ space: 2 }) {
              Text('底栏完全跟随系统界面缩放')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .maxFontScale(1.15)
              Text(this.cfg.dockFollowSystemScale
                ? '已开启：底栏大小、高度与距底间距严格按系统界面缩放等比变化，与其他应用保持统一'
                : '开启后调整系统界面缩放时底栏不再误触紧凑收缩，完整随缩放比例同步变化')
                .fontSize(11.5)
                .lineHeight(16.5)
                .fontColor(this.pal.dim2)
                .maxFontScale(1.15)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            SettingsSwitch({
              isOn: this.cfg.dockFollowSystemScale,
              onChanged: (val: boolean) => {
                this.save((c: AppSettings) => { c.dockFollowSystemScale = val; });
                Toast.ok(val ? '已开启底栏完全跟随系统界面缩放' : '已恢复底栏默认紧凑适配策略');
              }
            })
          }
          .id('ui_scale_sheet_dock_follow_toggle')
          .width('100%')
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.pal.surface2)
          .alignItems(VerticalAlign.Center)

          // 精细滑动调节条 + 步进按钮
          Column({ space: 6 }) {
            Row({ space: 8 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.minus'))
                  .fontSize(15)
                  .maxFontScale(1.1)
                  .fontColor([this.pal.fg])
              }
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor(this.pal.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tick();
                const nextPct: number = Math.max(80, this.fontSliderPct - 5);
                this.commitFontScale(nextPct / 100, false);
              })

              Slider({
                value: this.fontSliderPct,
                min: 80,
                max: 150,
                step: 5,
                style: SliderStyle.OutSet
              })
                .layoutWeight(1)
                .selectedColor(this.pal.accent)
                .blockColor('#FFFFFF')
                .trackColor(this.pal.surface3)
                .onChange((v: number, mode: SliderChangeMode) => {
                  const snapped: number = Math.max(80, Math.min(150, Math.round(v / 5) * 5));
                  this.fontSliderPct = snapped;
                  if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                    this.fontSliding = true;
                  } else {
                    Haptics.tick();
                    this.commitFontScale(snapped / 100, false);
                  }
                })

              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.plus'))
                  .fontSize(15)
                  .maxFontScale(1.1)
                  .fontColor([this.pal.fg])
              }
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor(this.pal.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tick();
                const nextPct: number = Math.min(150, this.fontSliderPct + 5);
                this.commitFontScale(nextPct / 100, false);
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row() {
              Text('80% 小')
                .fontSize(11)
                .fontColor(this.pal.dim2)
                .maxFontScale(1.1)
                .maxLines(1)
              Blank()
              Text('100% 标准')
                .fontSize(11)
                .fontColor(this.pal.dim2)
                .maxFontScale(1.1)
                .maxLines(1)
              Blank()
              Text('150% 特大')
                .fontSize(11)
                .fontColor(this.pal.dim2)
                .maxFontScale(1.1)
                .maxLines(1)
            }
            .width('100%')
            .padding({ left: this.winWidthVp < 350 ? 6 : 36, right: this.winWidthVp < 350 ? 6 : 36 })
          }
          .width('100%')

          // 快捷档位胶囊
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(FONT_SCALE_PRESETS, (p: ScalePreset) => {
              Text(p.label + ' ' + p.shortLabel)
                .fontSize(Tokens.fsCaption)
                .maxFontScale(1.15)
                .fontWeight(this.cfg.fontScale !== FONT_SCALE_SYSTEM && Math.abs(this.cfg.fontScale - p.scale) < 0.005
                  ? FontWeight.Bold
                  : FontWeight.Medium)
                .fontColor(this.presetChipFg(this.cfg.fontScale !== FONT_SCALE_SYSTEM && Math.abs(this.cfg.fontScale - p.scale) < 0.005))
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.presetChipBg(this.cfg.fontScale !== FONT_SCALE_SYSTEM && Math.abs(this.cfg.fontScale - p.scale) < 0.005))
                .animation(Motion.flagshipSnappy(0, this.animationSpeed))
                .accessibilityText(p.label + (this.cfg.fontScale !== FONT_SCALE_SYSTEM && Math.abs(this.cfg.fontScale - p.scale) < 0.005 ? '，已选中' : ''))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  Haptics.tick();
                  this.commitFontScale(p.scale, false);
                })
            }, (p: ScalePreset) => 'fs_' + p.shortLabel)
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 8, bottom: Math.max(26, this.bottomInset + 20) })
      }
      .width('100%')
      .constraintSize({ maxHeight: Math.max(260, Math.min(560, Math.round(this.winHeightVp * 0.72))) })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    } else if (this.activeSheet === 'uiScale') {
      Scroll() {
        Column({ space: 14 }) {
          Row({ space: 6 }) {
            Text('界面缩放')
              .fontSize(Tokens.fsSection)
              .minFontSize(13)
              .maxFontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
              .maxFontScale(1.12)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ minWidth: 0 })
              .layoutWeight(1)
            if (this.cfg.uiScale !== UI_SCALE_SYSTEM) {
              Text(this.winWidthVp < 360 ? '恢复默认' : '恢复跟随系统')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .maxFontScale(1.1)
                .maxLines(1)
                .padding({ left: this.winWidthVp < 350 ? 8 : 10, right: this.winWidthVp < 350 ? 8 : 10, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  this.commitUiScale(UI_SCALE_SYSTEM, true);
                })
            }
            Text(this.uiBadgeText())
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.accent)
              .maxFontScale(1.1)
              .maxLines(1)
              .padding({ left: this.winWidthVp < 350 ? 8 : 10, right: this.winWidthVp < 350 ? 8 : 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface2)
              .flexShrink(0)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // 当前窗口显示密度状态卡
          Column({ space: 6 }) {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.aspectratio'))
                .fontSize(16)
                .maxFontScale(1.15)
                .fontColor([this.pal.accent])
              Text('当前逻辑视口宽度 ' + this.winWidthVp + ' vp · 生效比例 ' + Math.round(this.effectiveUiScale * 100) + '%')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .maxFontScale(1.15)
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Text('整体调节卡片、按钮、图标与文字的显示比例：缩小可一屏展示更多视频与评论，放大让页面更清晰易点，不影响视频播放画质。')
              .fontSize(11.5)
              .lineHeight(17)
              .fontColor(this.pal.dim)
              .maxFontScale(1.15)
              .width('100%')

            if (this.uiScaleClamped) {
              Text('提示：当前屏幕密度已达系统允许上限，已自动按最高可用缩放比例生效。')
                .fontSize(11)
                .lineHeight(16)
                .fontColor(this.pal.warn)
                .maxFontScale(1.15)
                .width('100%')
            }
            if (!this.uiScaleSupported) {
              Text('提示：当前设备形态或窗口模式暂不支持自定义窗口缩放，已保持系统默认比例。')
                .fontSize(11)
                .lineHeight(16)
                .fontColor(this.pal.warn)
                .maxFontScale(1.15)
                .width('100%')
            }
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 12, bottom: 12 })
          .borderRadius(Tokens.rCard)
          .backgroundColor(this.pal.surface2)
          .border({ width: 0.5, color: this.pal.line })

          // 跟随系统显示大小开关
          Row({ space: 10 }) {
            Column({ space: 2 }) {
              Text('跟随系统显示大小')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .maxFontScale(1.15)
              Text('关闭后可为 BalaBala 单独设定全局界面缩放比例')
                .fontSize(11.5)
                .fontColor(this.pal.dim2)
                .maxFontScale(1.15)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            SettingsSwitch({
              isOn: this.cfg.uiScale === UI_SCALE_SYSTEM,
              onChanged: (val: boolean) => {
                if (val) {
                  this.commitUiScale(UI_SCALE_SYSTEM, false);
                } else {
                  const fallback: number = Math.max(UI_SCALE_MIN, Math.min(UI_SCALE_MAX, this.effectiveUiScale));
                  this.commitUiScale(fallback, false);
                }
              }
            })
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.pal.surface2)
          .alignItems(VerticalAlign.Center)

          // 精细滑动调节条 + 步进按钮
          Column({ space: 6 }) {
            Row({ space: 8 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.minus'))
                  .fontSize(15)
                  .maxFontScale(1.1)
                  .fontColor([this.pal.fg])
              }
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor(this.pal.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tick();
                const nextPct: number = Math.max(75, this.uiSliderPct - 5);
                this.commitUiScale(nextPct / 100, false);
              })

              Slider({
                value: this.uiSliderPct,
                min: 75,
                max: 160,
                step: 5,
                style: SliderStyle.OutSet
              })
                .layoutWeight(1)
                .selectedColor(this.pal.accent)
                .blockColor('#FFFFFF')
                .trackColor(this.pal.surface3)
                .onChange((v: number, mode: SliderChangeMode) => {
                  const snapped: number = Math.max(75, Math.min(160, Math.round(v / 5) * 5));
                  this.uiSliderPct = snapped;
                  if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                    this.uiSliding = true;
                  } else {
                    Haptics.tick();
                    this.commitUiScale(snapped / 100, false);
                  }
                })

              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.plus'))
                  .fontSize(15)
                  .maxFontScale(1.1)
                  .fontColor([this.pal.fg])
              }
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor(this.pal.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tick();
                const nextPct: number = Math.min(160, this.uiSliderPct + 5);
                this.commitUiScale(nextPct / 100, false);
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row() {
              Text('75% 极紧凑')
                .fontSize(11)
                .fontColor(this.pal.dim2)
                .maxFontScale(1.1)
                .maxLines(1)
              Blank()
              Text('100% 标准')
                .fontSize(11)
                .fontColor(this.pal.dim2)
                .maxFontScale(1.1)
                .maxLines(1)
              Blank()
              Text('160% 大屏')
                .fontSize(11)
                .fontColor(this.pal.dim2)
                .maxFontScale(1.1)
                .maxLines(1)
            }
            .width('100%')
            .padding({ left: this.winWidthVp < 350 ? 4 : 36, right: this.winWidthVp < 350 ? 4 : 36 })
          }
          .width('100%')

          // 快捷档位胶囊
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(UI_SCALE_PRESETS, (p: ScalePreset) => {
              Text(p.label + ' ' + p.shortLabel)
                .fontSize(Tokens.fsCaption)
                .maxFontScale(1.15)
                .fontWeight(this.cfg.uiScale !== UI_SCALE_SYSTEM && Math.abs(this.cfg.uiScale - p.scale) < 0.005
                  ? FontWeight.Bold
                  : FontWeight.Medium)
                .fontColor(this.presetChipFg(this.cfg.uiScale !== UI_SCALE_SYSTEM && Math.abs(this.cfg.uiScale - p.scale) < 0.005))
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.presetChipBg(this.cfg.uiScale !== UI_SCALE_SYSTEM && Math.abs(this.cfg.uiScale - p.scale) < 0.005))
                .animation(Motion.flagshipSnappy(0, this.animationSpeed))
                .accessibilityText(p.label + (this.cfg.uiScale !== UI_SCALE_SYSTEM && Math.abs(this.cfg.uiScale - p.scale) < 0.005 ? '，已选中' : ''))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  Haptics.tick();
                  this.commitUiScale(p.scale, false);
                })
            }, (p: ScalePreset) => 'us_' + p.shortLabel)
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 8, bottom: Math.max(26, this.bottomInset + 20) })
      }
      .width('100%')
      .constraintSize({ maxHeight: Math.max(260, Math.min(560, Math.round(this.winHeightVp * 0.72))) })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    } else if (this.activeSheet === 'pcUiScale') {
      Scroll() {
        Column({ space: 14 }) {
          Row({ space: 6 }) {
            Text('电脑模式界面缩放')
              .fontSize(Tokens.fsSection)
              .minFontSize(13)
              .maxFontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
              .maxFontScale(1.12)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ minWidth: 0 })
              .layoutWeight(1)
            if (this.cfg.pcUiScale !== PC_UI_SCALE_DEFAULT) {
              Text('恢复跟随')
                .id('pc_ui_scale_sheet_reset_btn')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .maxFontScale(1.1)
                .maxLines(1)
                .padding({ left: this.winWidthVp < 350 ? 8 : 10, right: this.winWidthVp < 350 ? 8 : 10, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  this.commitPcUiScale(PC_UI_SCALE_DEFAULT, true);
                })
            }
            Text(this.pcUiBadgeText())
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.accent)
              .maxFontScale(1.1)
              .maxLines(1)
              .padding({ left: this.winWidthVp < 350 ? 8 : 10, right: this.winWidthVp < 350 ? 8 : 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface2)
              .flexShrink(0)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Column({ space: 6 }) {
            Row({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.aspectratio'))
                .fontSize(16)
                .maxFontScale(1.15)
                .fontColor([this.pal.accent])
              Text(this.freeWindowMode
                ? ('当前处于自由窗口/电脑模式 · 视口 ' + this.winWidthVp + ' vp · 生效 ' + Math.round(this.effectiveUiScale * 100) + '%')
                : '当前为非自由窗口态，此比例将在进入电脑模式或自由多窗时自动生效')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .maxFontScale(1.15)
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Text('专为 MatePad 电脑模式与 2in1 自由窗口设计的独立缩放：可将偏小的按钮、导航栏与文字放大至 125%~160%，切回平板常规模式时自动还原平板原有比例，互不干扰。')
              .fontSize(11.5)
              .lineHeight(17)
              .fontColor(this.pal.dim)
              .maxFontScale(1.15)
              .width('100%')
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 12, bottom: 12 })
          .borderRadius(Tokens.rCard)
          .backgroundColor(this.pal.surface2)
          .border({ width: 0.5, color: this.pal.line })

          Row({ space: 10 }) {
            Column({ space: 2 }) {
              Text('跟随全局界面缩放')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .maxFontScale(1.15)
              Text('关闭后可为电脑模式/自由窗口单独指定放大比例')
                .fontSize(11.5)
                .fontColor(this.pal.dim2)
                .maxFontScale(1.15)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            SettingsSwitch({
              isOn: this.cfg.pcUiScale === PC_UI_SCALE_DEFAULT,
              onChanged: (val: boolean) => {
                if (val) {
                  this.commitPcUiScale(PC_UI_SCALE_DEFAULT, false);
                } else {
                  const fallback: number = Math.max(UI_SCALE_MIN, Math.min(UI_SCALE_MAX, this.pcUiSliderPct / 100));
                  this.commitPcUiScale(fallback, false);
                }
              }
            })
          }
          .id('pc_ui_scale_sheet_follow_toggle')
          .width('100%')
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.pal.surface2)
          .alignItems(VerticalAlign.Center)

          Column({ space: 6 }) {
            Row({ space: 8 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.minus'))
                  .fontSize(15)
                  .maxFontScale(1.1)
                  .fontColor([this.pal.fg])
              }
              .id('pc_ui_scale_sheet_minus_btn')
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor(this.pal.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tick();
                const nextPct: number = Math.max(75, this.pcUiSliderPct - 5);
                this.commitPcUiScale(nextPct / 100, false);
              })

              Slider({
                value: this.pcUiSliderPct,
                min: 75,
                max: 160,
                step: 5,
                style: SliderStyle.OutSet
              })
                .id('pc_ui_scale_sheet_slider')
                .layoutWeight(1)
                .selectedColor(this.pal.accent)
                .blockColor('#FFFFFF')
                .trackColor(this.pal.surface3)
                .onChange((v: number, mode: SliderChangeMode) => {
                  const snapped: number = Math.max(75, Math.min(160, Math.round(v / 5) * 5));
                  this.pcUiSliderPct = snapped;
                  if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                    this.pcUiSliding = true;
                  } else {
                    Haptics.tick();
                    this.commitPcUiScale(snapped / 100, false);
                  }
                })

              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.plus'))
                  .fontSize(15)
                  .maxFontScale(1.1)
                  .fontColor([this.pal.fg])
              }
              .id('pc_ui_scale_sheet_plus_btn')
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor(this.pal.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tick();
                const nextPct: number = Math.min(160, this.pcUiSliderPct + 5);
                this.commitPcUiScale(nextPct / 100, false);
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row() {
              Text('75% 紧凑')
                .fontSize(11)
                .fontColor(this.pal.dim2)
                .maxFontScale(1.1)
                .maxLines(1)
              Blank()
              Text('125% 舒适')
                .fontSize(11)
                .fontColor(this.pal.dim2)
                .maxFontScale(1.1)
                .maxLines(1)
              Blank()
              Text('160% 超大')
                .fontSize(11)
                .fontColor(this.pal.dim2)
                .maxFontScale(1.1)
                .maxLines(1)
            }
            .width('100%')
            .padding({ left: this.winWidthVp < 350 ? 4 : 36, right: this.winWidthVp < 350 ? 4 : 36 })
          }
          .width('100%')

          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(PC_UI_SCALE_PRESETS, (p: ScalePreset) => {
              Text(p.label + ' ' + p.shortLabel)
                .id('pc_ui_scale_sheet_preset_' + String(Math.round(p.scale * 100)))
                .fontSize(Tokens.fsCaption)
                .maxFontScale(1.15)
                .fontWeight(this.cfg.pcUiScale !== PC_UI_SCALE_DEFAULT && Math.abs(this.cfg.pcUiScale - p.scale) < 0.005
                  ? FontWeight.Bold
                  : FontWeight.Medium)
                .fontColor(this.presetChipFg(this.cfg.pcUiScale !== PC_UI_SCALE_DEFAULT && Math.abs(this.cfg.pcUiScale - p.scale) < 0.005))
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.presetChipBg(this.cfg.pcUiScale !== PC_UI_SCALE_DEFAULT && Math.abs(this.cfg.pcUiScale - p.scale) < 0.005))
                .animation(Motion.flagshipSnappy(0, this.animationSpeed))
                .accessibilityText(p.label + (this.cfg.pcUiScale !== PC_UI_SCALE_DEFAULT && Math.abs(this.cfg.pcUiScale - p.scale) < 0.005 ? '，已选中' : ''))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  Haptics.tick();
                  this.commitPcUiScale(p.scale, false);
                })
            }, (p: ScalePreset) => 'pcus_' + p.shortLabel)
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 8, bottom: Math.max(26, this.bottomInset + 20) })
      }
      .width('100%')
      .constraintSize({ maxHeight: Math.max(260, Math.min(560, Math.round(this.winHeightVp * 0.72))) })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    } else if (this.activeSheet === 'theme') {
      OptionSheetContent({
        title: '主题模式',
        options: THEME_OPTIONS,
        selectedId: this.cfg.themeMode,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.themeMode = id; });
          requestThemeSwitch(id);
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'launchSplash') {
      OptionSheetContent({
        title: '冷启动画面',
        options: LAUNCH_SPLASH_PICK_OPTIONS,
        selectedId: normalizeLaunchSplashIconMode(this.cfg.launchSplashIconMode),
        onPick: (id: string) => {
          const nextMode: LaunchSplashIconMode = normalizeLaunchSplashIconMode(id);
          this.save((c: AppSettings) => { c.launchSplashIconMode = nextMode; });
          this.sheetOpen = false;
          if (nextMode === LAUNCH_SPLASH_ICON_NONE) {
            Toast.ok('已关闭启动页，下次打开将直接进入主页');
          } else {
            Toast.ok('冷启动画面已切换为「' + launchSplashIconModeLabel(nextMode) + '」');
          }
        }
      })
    } else if (this.activeSheet === 'layout') {
      OptionSheetContent({
        title: '条目展示',
        options: LAYOUT_OPTIONS,
        selectedId: this.cfg.homeLayout,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.homeLayout = id; });
          this.sheetOpen = false;
          Toast.info('已切换为「' + this.optionLabel(LAYOUT_OPTIONS, id) + '」');
        }
      })
    } else if (this.activeSheet === 'dynLayout') {
      OptionSheetContent({
        title: '动态条目展示',
        options: DYN_LAYOUT_OPTIONS,
        selectedId: this.cfg.dynLayout,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.dynLayout = id; });
          this.sheetOpen = false;
          Toast.info('动态布局已切换为「' + this.optionLabel(DYN_LAYOUT_OPTIONS, id) + '」');
        }
      })
    } else if (this.activeSheet === 'anim') {
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          Text('条目入场动效')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .layoutWeight(1)
          if (this.cfg.itemEnterAnim !== ENTER_ANIM_OFF) {
            Text('重播预览')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accentSoft)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.tick();
                this.replayAnimPreview();
              })
          }
          Text('完成')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accentInk)
            .padding({ left: 12, right: 12, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accent)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.sheetOpen = false;
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 实时双卡动效预览舞台（点选下方任意风格立即回放所见即所得，清晰对比三套差异）
        Column({ space: 6 }) {
          Row({ space: 10 }) {
            ForEach(ANIM_PREVIEW_IDX, (idx: number) => {
              Stack({ alignContent: Alignment.Center }) {
                Column({ space: 6 }) {
                  Row()
                    .width('100%')
                    .height(58)
                    .borderRadius(Tokens.rSm)
                    .linearGradient({
                      angle: 135,
                      colors: idx === 0
                        ? [[this.pal.accentSoft, 0.0], [this.pal.surface2, 1.0]]
                        : [[this.pal.surface2, 0.0], [this.pal.accentSoft, 1.0]]
                    })
                  Column({ space: 4 }) {
                    Row()
                      .width('86%')
                      .height(7)
                      .borderRadius(3.5)
                      .backgroundColor(this.themeDark ? '#3DFFFFFF' : '#260F172A')
                    Row()
                      .width('56%')
                      .height(6)
                      .borderRadius(3)
                      .backgroundColor(this.themeDark ? '#24FFFFFF' : '#160F172A')
                  }
                  .width('100%')
                  .alignItems(HorizontalAlign.Start)
                  .padding({ left: 2, right: 2 })
                }
                .width('100%')
                .height('100%')
                .padding(7)

                if (this.cfg.itemEnterAnim === ENTER_ANIM_GLOW) {
                  Row()
                    .width('72%')
                    .height('190%')
                    .rotate({ z: 1, angle: 18 })
                    .translate({ x: this.animPreviewEntered ? '160%' : '-125%' })
                    .animation(this.animPreviewEntered
                      ? Motion.itemEnterGlowSweepAnim(idx * 120, this.motionMode, 12, this.animationSpeed)
                      : null)
                    .linearGradient({
                      angle: 90,
                      colors: this.themeDark
                        ? [['#00FFFFFF', 0.0], ['#55FFFFFF', 0.24], ['#D9FFFFFF', 0.48], [this.pal.accentSoft, 0.72], ['#00FFFFFF', 1.0]]
                        : [['#00FFFFFF', 0.0], [this.pal.accentSoft, 0.20], ['#F0FFFFFF', 0.48], [this.pal.accentTintBorder, 0.74], ['#00FFFFFF', 1.0]]
                    })
                    .opacity(this.animPreviewEntered ? 0 : 0.96)
                    .animation(this.animPreviewEntered
                      ? Motion.itemEnterGlowFadeAnim(idx * 120, this.motionMode, 12, this.animationSpeed)
                      : null)
                    .hitTestBehavior(HitTestMode.None)
                }
              }
              .layoutWeight(1)
              .height(102)
              .borderRadius(Tokens.rMd)
              .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
              .border(Mat.cardBorder(this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.animPreviewEntered ? 1 : 0)
              .animation(this.animPreviewEntered
                ? Motion.itemEnterOpacityAnim(idx * 120, this.motionMode, this.cfg.itemEnterAnim, 12, this.animationSpeed)
                : null)
              .scale({
                x: this.animPreviewEntered ? 1 : Motion.itemEnterStartScale(this.cfg.itemEnterAnim),
                y: this.animPreviewEntered ? 1 : Motion.itemEnterStartScale(this.cfg.itemEnterAnim)
              })
              .translate({
                y: this.animPreviewEntered ? 0 : Motion.itemEnterStartLift(this.cfg.itemEnterAnim)
              })
              .animation(this.animPreviewEntered
                ? Motion.itemEnterTransformAnim(idx * 120, this.motionMode, this.cfg.itemEnterAnim, 12, this.animationSpeed)
                : null)
            }, (idx: number) => 'anim_prev_' + idx)
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 12, bottom: 12 })
          .borderRadius(Tokens.rCard)
          .backgroundColor(this.pal.surface2)
          .clip(true)

          Text('生效场景：首页刷新/切换频道及播放页相关推荐卡片入场')
            .fontSize(11)
            .fontColor(this.pal.dim2)
            .width('100%')
        }
        .width('100%')

        Column({ space: 8 }) {
          ForEach(ANIM_OPTIONS, (opt: PickOption) => {
            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text(opt.label)
                  .fontSize(Tokens.fsBody)
                  .fontWeight(this.cfg.itemEnterAnim === opt.id ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.cfg.itemEnterAnim === opt.id ? this.pal.accent : this.pal.fg)
                if (opt.desc !== undefined && opt.desc !== '') {
                  Text(opt.desc)
                    .fontSize(11.5)
                    .fontColor(this.pal.dim2)
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (this.cfg.itemEnterAnim === opt.id) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(17)
                  .fontColor([this.pal.accent])
                  .symbolEffect(Motion.bounceEffect(EffectDirection.UP), true)
              }
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 11, bottom: 11 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.cfg.itemEnterAnim === opt.id ? this.pal.accentSoft : this.pal.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              Haptics.tick();
              this.save((c: AppSettings) => { c.itemEnterAnim = opt.id; });
              AppStorage.setOrCreate('homeEnterAnimPreviewTick', Date.now());
              this.replayAnimPreview();
              Toast.info(opt.id === ENTER_ANIM_OFF ? '已关闭条目入场动效' : ('已切换为「' + opt.label + '」条目入场动效'));
            })
          }, (opt: PickOption) => opt.id)
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    } else if (this.activeSheet === 'topBarW') {
      OptionSheetContent({
        title: '顶部导航栏宽度',
        options: TOP_BAR_WIDTH_OPTIONS,
        selectedId: this.cfg.topBarWidth,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.topBarWidth = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'dockW') {
      OptionSheetContent({
        title: '底部导航栏宽度',
        options: DOCK_WIDTH_OPTIONS,
        selectedId: this.cfg.dockWidth,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.dockWidth = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'dockHeight') {
      Scroll() {
        Column({ space: 14 }) {
          Row({ space: 6 }) {
            Text('底部导航栏位置高度')
              .fontSize(Tokens.fsSection)
              .minFontSize(13)
              .maxFontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
              .maxFontScale(1.12)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ minWidth: 0 })
              .layoutWeight(1)
            if (this.dockOffsetSlider !== DOCK_BOTTOM_OFFSET_DEFAULT) {
              Text('恢复默认')
                .id('dock_offset_sheet_reset_btn')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .maxFontScale(1.1)
                .maxLines(1)
                .padding({ left: this.winWidthVp < 350 ? 8 : 10, right: this.winWidthVp < 350 ? 8 : 10, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  this.commitDockBottomOffset(DOCK_BOTTOM_OFFSET_DEFAULT, true);
                })
            }
            Text(dockBottomOffsetBadge(this.dockOffsetSlider))
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.accent)
              .maxFontScale(1.1)
              .maxLines(1)
              .padding({ left: this.winWidthVp < 350 ? 8 : 10, right: this.winWidthVp < 350 ? 8 : 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface2)
              .flexShrink(0)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // 跟随系统默认高度开关（悬浮式底部页签标准 56vp）
          Row({ space: 10 }) {
            Column({ space: 2 }) {
              Text('跟随系统高度')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .maxFontScale(1.15)
              Text(this.cfg.dockFollowSystemHeight
                ? '已开启：底栏高度对齐系统悬浮式底部页签标准 ' + String(DOCK_SYSTEM_DEFAULT_HEIGHT_VP) + ' vp'
                : '关闭时保持当前 ' + String(this.dockCurrentHeightVp()) + ' vp；开启后统一对齐系统默认高度 ' +
                  String(DOCK_SYSTEM_DEFAULT_HEIGHT_VP) + ' vp')
                .fontSize(11.5)
                .lineHeight(16.5)
                .fontColor(this.pal.dim2)
                .maxFontScale(1.15)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            SettingsSwitch({
              isOn: this.cfg.dockFollowSystemHeight,
              onChanged: (val: boolean) => {
                this.save((c: AppSettings) => { c.dockFollowSystemHeight = val; });
                Toast.ok(val ? '已开启跟随系统高度' : '已恢复自定义底栏高度');
              }
            })
          }
          .id('dock_height_sheet_follow_system_toggle')
          .width('100%')
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.pal.surface2)
          .alignItems(VerticalAlign.Center)

          // 实时屏底位置预览舞台（1:1 映射距屏底间距与系统底部安全区参考线）
          Column({ space: 8 }) {
            Row({ space: 6 }) {
              Text('实时屏底预览')
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.dim)
                .maxFontScale(1.1)
              Blank()
              Text('高度 ' + String(this.dockCurrentHeightVp()) +
                ' vp · 距屏底 ' + String(resolveDockBottomMarginVp(this.bottomInset, false, this.dockOffsetSlider)) +
                ' vp · 安全区 ' + String(this.bottomInset) + ' vp')
                .fontSize(10.5)
                .fontColor(this.pal.dim2)
                .maxFontScale(1.1)
                .maxLines(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Stack({ alignContent: Alignment.Bottom }) {
              // 顶部模拟首页双列内容卡片背景
              Column({ space: 8 }) {
                Row({ space: 8 }) {
                  Column()
                    .layoutWeight(1)
                    .height(48)
                    .borderRadius(Tokens.rSm)
                    .backgroundColor(this.themeDark ? '#1AFFFFFF' : '#120F172A')
                  Column()
                    .layoutWeight(1)
                    .height(48)
                    .borderRadius(Tokens.rSm)
                    .backgroundColor(this.themeDark ? '#1AFFFFFF' : '#120F172A')
                }
                .width('100%')

                Row({ space: 8 }) {
                  Column()
                    .layoutWeight(1)
                    .height(48)
                    .borderRadius(Tokens.rSm)
                    .backgroundColor(this.themeDark ? '#12FFFFFF' : '#0B0F172A')
                  Column()
                    .layoutWeight(1)
                    .height(48)
                    .borderRadius(Tokens.rSm)
                    .backgroundColor(this.themeDark ? '#12FFFFFF' : '#0B0F172A')
                }
                .width('100%')
              }
              .width('100%')
              .height('100%')
              .padding({ left: 12, right: 12, top: 10 })
              .justifyContent(FlexAlign.Start)
              .hitTestBehavior(HitTestMode.None)

              // 系统底部安全区上沿参考虚线
              Row()
                .width('100%')
                .height(Math.min(60, Math.max(8, this.bottomInset)))
                .border({
                  width: { top: 0.7 },
                  style: BorderStyle.Dashed,
                  color: this.themeDark ? '#38FFFFFF' : '#2E0F172A'
                })
                .backgroundColor(this.themeDark ? '#0DFFFFFF' : '#080F172A')
                .hitTestBehavior(HitTestMode.None)

              // 模拟悬浮底栏（主胶囊 + 搜索圆钮）随偏移量实时上下滑动
              Row({ space: 8 }) {
                Row({ space: 4 }) {
                  Row() {
                    SymbolGlyph($r('sys.symbol.house_fill'))
                      .fontSize(15)
                      .fontColor([this.pal.accent])
                  }
                  .width(42)
                  .height(Math.max(24, this.dockPreviewBarH() - 8))
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(shouldShowDockActiveBg(true, this.cfg.dockActiveBg) ? this.pal.accentSoft : Color.Transparent)
                  .justifyContent(FlexAlign.Center)

                  Row() {
                    Stack({ alignContent: Alignment.TopEnd }) {
                      SymbolGlyph($r('sys.symbol.bolt'))
                        .fontSize(15)
                        .fontColor([this.pal.dim])
                      DockDynamicPreviewBadge({ mode: this.cfg.dockDynamicBadgeMode })
                    }
                    .clip(false)
                  }
                  .width(38)
                  .height(Math.max(24, this.dockPreviewBarH() - 8))
                  .justifyContent(FlexAlign.Center)

                  Row() {
                    SymbolGlyph($r('sys.symbol.person'))
                      .fontSize(15)
                      .fontColor([this.pal.dim])
                  }
                  .width(38)
                  .height(Math.max(24, this.dockPreviewBarH() - 8))
                  .justifyContent(FlexAlign.Center)
                }
                .height(this.dockPreviewBarH())
                .padding({ left: 5, right: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
                .border({ width: 0.8, color: this.pal.line })
                .shadow({ radius: 10, color: this.themeDark ? '#55000000' : '#180F172A', offsetX: 0, offsetY: 3 })
                .alignItems(VerticalAlign.Center)

                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.magnifyingglass'))
                    .fontSize(15)
                    .fontColor([this.pal.fg])
                }
                .width(this.dockPreviewBarH())
                .height(this.dockPreviewBarH())
                .borderRadius(this.dockPreviewBarH() / 2)
                .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
                .border({ width: 0.8, color: this.pal.line })
                .shadow({ radius: 10, color: this.themeDark ? '#55000000' : '#180F172A', offsetX: 0, offsetY: 3 })
              }
              .margin({
                bottom: Math.min(84, resolveDockBottomMarginVp(this.bottomInset, false, this.dockOffsetSlider))
              })
              .animation(this.dockOffsetSliding ? null : Motion.flagshipSnappy(0, this.animationSpeed))
              .hitTestBehavior(HitTestMode.None)

              // 模拟系统底部手势提示条
              Row()
                .width(96)
                .height(4)
                .borderRadius(2)
                .backgroundColor(this.themeDark ? '#70FFFFFF' : '#4A0F172A')
                .margin({ bottom: 7 })
                .hitTestBehavior(HitTestMode.None)
            }
            .width('100%')
            .height(152)
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.pal.bg)
            .border({ width: 0.6, color: this.pal.line })
            .clip(true)

            Text(this.dockOffsetDescOf(this.dockOffsetSlider))
              .fontSize(11.5)
              .lineHeight(17)
              .fontColor(this.pal.dim2)
              .maxFontScale(1.15)
              .width('100%')
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .borderRadius(Tokens.rCard)
          .backgroundColor(this.pal.surface2)
          .border({ width: 0.5, color: this.pal.line })

          // 精细滑动调节条 + 步进按钮
          Column({ space: 6 }) {
            Row({ space: 8 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.minus'))
                  .fontSize(15)
                  .maxFontScale(1.1)
                  .fontColor([this.pal.fg])
              }
              .id('dock_offset_sheet_minus_btn')
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor(this.pal.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tick();
                this.commitDockBottomOffset(this.dockOffsetSlider - 2, false);
              })

              Slider({
                value: this.dockOffsetSlider,
                min: DOCK_BOTTOM_OFFSET_MIN,
                max: DOCK_BOTTOM_OFFSET_MAX,
                step: 1,
                style: SliderStyle.OutSet
              })
                .id('dock_offset_sheet_slider')
                .layoutWeight(1)
                .selectedColor(this.pal.accent)
                .blockColor('#FFFFFF')
                .trackColor(this.pal.surface3)
                .onChange((v: number, mode: SliderChangeMode) => {
                  const snapped: number = normalizeDockBottomOffset(v);
                  this.dockOffsetSlider = snapped;
                  if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                    this.dockOffsetSliding = true;
                  } else {
                    Haptics.tick();
                    this.commitDockBottomOffset(snapped, false);
                  }
                })

              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.plus'))
                  .fontSize(15)
                  .maxFontScale(1.1)
                  .fontColor([this.pal.fg])
              }
              .id('dock_offset_sheet_plus_btn')
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor(this.pal.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tick();
                this.commitDockBottomOffset(this.dockOffsetSlider + 2, false);
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row() {
              Text(String(DOCK_BOTTOM_OFFSET_MIN) + ' vp 贴底')
                .fontSize(11)
                .fontColor(this.pal.dim2)
                .maxFontScale(1.1)
                .maxLines(1)
              Blank()
              Text('0 vp 默认')
                .fontSize(11)
                .fontColor(this.pal.dim2)
                .maxFontScale(1.1)
                .maxLines(1)
              Blank()
              Text('+' + String(DOCK_BOTTOM_OFFSET_MAX) + ' vp 抬高')
                .fontSize(11)
                .fontColor(this.pal.dim2)
                .maxFontScale(1.1)
                .maxLines(1)
            }
            .width('100%')
            .padding({ left: this.winWidthVp < 350 ? 4 : 36, right: this.winWidthVp < 350 ? 4 : 36 })
          }
          .width('100%')

          // 快捷高度档位胶囊
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(DOCK_BOTTOM_OFFSET_PRESETS, (p: DockBottomOffsetPreset) => {
              Text(p.label + ' ' + (p.offsetVp > 0 ? '+' + String(p.offsetVp) : String(p.offsetVp)) + 'vp')
                .id('dock_offset_sheet_preset_' + p.id)
                .fontSize(Tokens.fsCaption)
                .maxFontScale(1.15)
                .fontWeight(this.dockOffsetSlider === p.offsetVp ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.presetChipFg(this.dockOffsetSlider === p.offsetVp))
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.presetChipBg(this.dockOffsetSlider === p.offsetVp))
                .animation(Motion.flagshipSnappy(0, this.animationSpeed))
                .accessibilityText(p.label + (this.dockOffsetSlider === p.offsetVp ? '，已选中' : ''))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  Haptics.tick();
                  this.commitDockBottomOffset(p.offsetVp, false);
                })
            }, (p: DockBottomOffsetPreset) => 'dock_off_p_' + p.id)
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 8, bottom: Math.max(26, this.bottomInset + 20) })
      }
      .width('100%')
      .constraintSize({ maxHeight: Math.max(260, Math.min(560, Math.round(this.winHeightVp * 0.72))) })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    } else if (this.activeSheet === 'dockDynBadge') {
      OptionSheetContent({
        title: '动态更新数量',
        options: DOCK_DYNAMIC_BADGE_OPTIONS,
        selectedId: normalizeDockDynamicBadgeMode(this.cfg.dockDynamicBadgeMode),
        onPick: (id: string) => {
          const nextMode: DockDynamicBadgeMode = normalizeDockDynamicBadgeMode(id);
          this.save((c: AppSettings) => { c.dockDynamicBadgeMode = nextMode; });
          this.sheetOpen = false;
          Toast.ok('动态提醒已设为「' + dockDynamicBadgeModeLabel(nextMode) + '」');
        }
      })
        .id('settings_appearance_dock_dyn_badge_sheet')
    } else if (this.activeSheet === 'startTab') {
      OptionSheetContent({
        title: '默认启动页',
        options: START_TAB_OPTIONS,
        selectedId: String(this.cfg.defaultStartTab),
        onPick: (id: string) => {
          const idx: number = Number(id);
          this.save((c: AppSettings) => { c.defaultStartTab = Number.isFinite(idx) ? idx : 0; });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'homeTabs') {
      HomeTabsCustomSheet({
        bottomInset: this.bottomInset,
        winHeightVp: this.winHeightVp,
        onClose: () => {
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'homeTab') {
      OptionSheetContent({
        title: '首页默认频道',
        options: this.enabledHomeTabOptions(),
        selectedId: resolveEffectiveHomeTab(this.cfg.defaultHomeTab, this.cfg.homeTabs),
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.defaultHomeTab = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'upTab') {
      OptionSheetContent({
        title: 'UP 主空间默认标签',
        options: UP_TAB_OPTIONS,
        selectedId: this.cfg.upSpaceDefaultTab,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.upSpaceDefaultTab = id; });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'tabletNavMode') {
      Scroll() {
        Column({ space: 14 }) {
          Row({ space: 8 }) {
            Text('平板 / 大屏导航栏形态')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ minWidth: 0 })
              .layoutWeight(1)
            Text(tabletNavModeShortLabel(this.cfg.tabletNavMode))
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.accent)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accentSoft)
              .flexShrink(0)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // 平板横屏实时形态预览（可体验侧边悬浮栏一键收起/展开效果）
          Column({ space: 8 }) {
            Row({ space: 6 }) {
              Text('平板宽屏预览')
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.dim)
              Blank()
              if (normalizeTabletNavMode(this.cfg.tabletNavMode) !== TABLET_NAV_MODE_BOTTOM) {
                Text(this.tabletPreviewCollapsed ? '点击边缘拉手展开' : '点击箭头可一键收起')
                  .fontSize(10.5)
                  .fontColor(this.pal.accent)
              } else {
                Text('默认底部悬浮 · 不强制左侧栏')
                  .fontSize(10.5)
                  .fontColor(this.pal.dim2)
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Stack({ alignContent: Alignment.Center }) {
              // 模拟平板三列视频流画布
              Column({ space: 7 }) {
                Row({ space: 6 }) {
                  Row()
                    .width(74)
                    .height(14)
                    .borderRadius(7)
                    .backgroundColor(this.themeDark ? '#24FFFFFF' : '#180F172A')
                  Blank()
                  Row()
                    .width(14)
                    .height(14)
                    .borderRadius(7)
                    .backgroundColor(this.themeDark ? '#24FFFFFF' : '#180F172A')
                }
                .width('100%')

                Row({ space: 6 }) {
                  Column().layoutWeight(1).height(42).borderRadius(6).backgroundColor(this.themeDark ? '#1AFFFFFF' : '#120F172A')
                  Column().layoutWeight(1).height(42).borderRadius(6).backgroundColor(this.themeDark ? '#1AFFFFFF' : '#120F172A')
                  Column().layoutWeight(1).height(42).borderRadius(6).backgroundColor(this.themeDark ? '#1AFFFFFF' : '#120F172A')
                }
                .width('100%')

                Row({ space: 6 }) {
                  Column().layoutWeight(1).height(42).borderRadius(6).backgroundColor(this.themeDark ? '#12FFFFFF' : '#0B0F172A')
                  Column().layoutWeight(1).height(42).borderRadius(6).backgroundColor(this.themeDark ? '#12FFFFFF' : '#0B0F172A')
                  Column().layoutWeight(1).height(42).borderRadius(6).backgroundColor(this.themeDark ? '#12FFFFFF' : '#0B0F172A')
                }
                .width('100%')
              }
              .width('100%')
              .height('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .justifyContent(FlexAlign.Start)
              .hitTestBehavior(HitTestMode.None)

              if (normalizeTabletNavMode(this.cfg.tabletNavMode) === TABLET_NAV_MODE_BOTTOM) {
                Row({ space: 6 }) {
                  Row({ space: 6 }) {
                    SymbolGlyph($r('sys.symbol.house_fill')).fontSize(12).fontColor([this.pal.accent])
                    SymbolGlyph($r('sys.symbol.bolt')).fontSize(12).fontColor([this.pal.dim])
                    SymbolGlyph($r('sys.symbol.headphones')).fontSize(12).fontColor([this.pal.dim])
                    SymbolGlyph($r('sys.symbol.person')).fontSize(12).fontColor([this.pal.dim])
                  }
                  .height(28)
                  .padding({ left: 10, right: 10 })
                  .borderRadius(14)
                  .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
                  .border({ width: 0.8, color: this.pal.line })
                  .shadow({ radius: 8, color: this.themeDark ? '#55000000' : '#1A0F172A', offsetX: 0, offsetY: 2 })
                  .alignItems(VerticalAlign.Center)

                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(12).fontColor([this.pal.fg])
                  }
                  .width(28)
                  .height(28)
                  .borderRadius(14)
                  .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
                  .border({ width: 0.8, color: this.pal.line })
                  .shadow({ radius: 8, color: this.themeDark ? '#55000000' : '#1A0F172A', offsetX: 0, offsetY: 2 })
                }
                .position({ x: 0, y: 98 })
                .width('100%')
                .justifyContent(FlexAlign.Center)
                .hitTestBehavior(HitTestMode.None)
              } else {
                Row() {
                  if (normalizeTabletNavMode(this.cfg.tabletNavMode) === TABLET_NAV_MODE_SIDE_RIGHT) {
                    Blank()
                  }
                  if (!this.tabletPreviewCollapsed) {
                    Column({ space: 5 }) {
                      SymbolGlyph($r('sys.symbol.house_fill')).fontSize(12).fontColor([this.pal.accent])
                      SymbolGlyph($r('sys.symbol.bolt')).fontSize(12).fontColor([this.pal.dim])
                      SymbolGlyph($r('sys.symbol.person')).fontSize(12).fontColor([this.pal.dim])
                      Row().width(16).height(0.6).backgroundColor(this.pal.line)
                      SymbolGlyph(normalizeTabletNavMode(this.cfg.tabletNavMode) === TABLET_NAV_MODE_SIDE_RIGHT
                        ? $r('sys.symbol.chevron_right')
                        : $r('sys.symbol.chevron_left'))
                        .fontSize(11)
                        .fontColor([this.pal.fg])
                    }
                    .id('tablet_nav_preview_rail')
                    .width(30)
                    .padding({ top: 7, bottom: 7 })
                    .borderRadius(15)
                    .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
                    .border({ width: 0.8, color: this.pal.accent })
                    .shadow({ radius: 8, color: this.themeDark ? '#55000000' : '#1A0F172A', offsetX: 0, offsetY: 2 })
                    .alignItems(HorizontalAlign.Center)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      Haptics.soft();
                      this.tabletPreviewCollapsed = true;
                    })
                  } else {
                    Stack({ alignContent: Alignment.Center }) {
                      SymbolGlyph(normalizeTabletNavMode(this.cfg.tabletNavMode) === TABLET_NAV_MODE_SIDE_RIGHT
                        ? $r('sys.symbol.chevron_left')
                        : $r('sys.symbol.chevron_right'))
                        .fontSize(11)
                        .fontColor([this.pal.accent])
                    }
                    .id('tablet_nav_preview_handle')
                    .width(18)
                    .height(40)
                    .borderRadius(9)
                    .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
                    .border({ width: 0.8, color: this.pal.accent })
                    .shadow({ radius: 6, color: this.themeDark ? '#55000000' : '#1A0F172A', offsetX: 0, offsetY: 2 })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      Haptics.tap();
                      this.tabletPreviewCollapsed = false;
                    })
                  }
                }
                .width('100%')
                .height('100%')
                .padding({ left: 8, right: 8 })
                .alignItems(VerticalAlign.Center)
              }
            }
            .width('100%')
            .height(136)
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.pal.bg)
            .border({ width: 0.6, color: this.pal.line })
            .clip(true)

            Text('仅在宽屏（>= 600vp，平板 / 2in1 / 折叠屏展开态）生效，直板手机与窄分屏自动保持底部悬浮栏。')
              .fontSize(11.5)
              .lineHeight(17)
              .fontColor(this.pal.dim2)
              .width('100%')
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 10, bottom: 10 })
          .borderRadius(Tokens.rCard)
          .backgroundColor(this.pal.surface2)
          .border({ width: 0.5, color: this.pal.line })

          Column({ space: 8 }) {
            ForEach(TABLET_NAV_MODE_OPTIONS, (opt: PickOption) => {
              Row({ space: 10 }) {
                Column({ space: 3 }) {
                  Text(opt.label)
                    .fontSize(Tokens.fsBody)
                    .fontWeight(normalizeTabletNavMode(this.cfg.tabletNavMode) === opt.id ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(normalizeTabletNavMode(this.cfg.tabletNavMode) === opt.id ? this.pal.accent : this.pal.fg)
                  if (opt.desc !== undefined && opt.desc !== '') {
                    Text(opt.desc)
                      .fontSize(11.5)
                      .lineHeight(16.5)
                      .fontColor(this.pal.dim2)
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (normalizeTabletNavMode(this.cfg.tabletNavMode) === opt.id) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(17)
                    .fontColor([this.pal.accent])
                    .symbolEffect(Motion.bounceEffect(EffectDirection.UP), true)
                }
              }
              .id('tablet_nav_opt_' + opt.id)
              .width('100%')
              .padding({ left: 14, right: 14, top: 11, bottom: 11 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(normalizeTabletNavMode(this.cfg.tabletNavMode) === opt.id ? this.pal.accentSoft : this.pal.surface2)
              .border({
                width: normalizeTabletNavMode(this.cfg.tabletNavMode) === opt.id ? 0.8 : 0.4,
                color: normalizeTabletNavMode(this.cfg.tabletNavMode) === opt.id ? this.pal.accent : this.pal.line
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => {
                const nextMode: TabletNavMode = normalizeTabletNavMode(opt.id);
                Haptics.tick();
                this.tabletPreviewCollapsed = false;
                this.save((c: AppSettings) => {
                  c.tabletNavMode = nextMode;
                });
                Toast.ok(tabletNavModeToast(nextMode));
              })
            }, (opt: PickOption) => 'tnav_' + opt.id)
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 8, bottom: Math.max(26, this.bottomInset + 20) })
      }
      .width('100%')
      .constraintSize({ maxHeight: Math.max(260, Math.min(560, Math.round(this.winHeightVp * 0.72))) })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    } else if (this.activeSheet === 'infoBoxStyle') {
      PlayerInfoBoxStyleSheet({
        selectedStyle: normalizePlayerInfoBoxStyle(this.cfg.playerInfoBoxStyle),
        onSelect: (style: PlayerInfoBoxStyle) => {
          const normalized: PlayerInfoBoxStyle = normalizePlayerInfoBoxStyle(style);
          this.save((c: AppSettings) => { c.playerInfoBoxStyle = normalized; });
          Toast.ok(playerInfoBoxStyleToastText(normalized));
        }
      })
    } else if (this.activeSheet === 'coverAspect') {
      HomeCoverAspectSheet({
        selectedRatio: normalizeHomeCoverAspectRatio(this.cfg.homeCoverAspectRatio),
        onSelect: (ratio: HomeCoverAspectRatio) => {
          const normalized: HomeCoverAspectRatio = normalizeHomeCoverAspectRatio(ratio);
          this.save((c: AppSettings) => { c.homeCoverAspectRatio = normalized; });
          Toast.ok(homeCoverAspectToastText(normalized));
        }
      })
    } else if (this.activeSheet === 'coverMargin') {
      HomeCoverMarginSheet({
        customOn: this.cfg.homeCoverMarginEnabled === true,
        marginVp: normalizeHomeCoverMarginVp(this.cfg.homeCoverMarginVp),
        onEnabledChange: (enabled: boolean) => {
          this.save((c: AppSettings) => { c.homeCoverMarginEnabled = enabled; });
          Toast.ok(enabled ? '已开启自定义首页封面左右边距' : '已恢复首页封面默认边距');
        },
        onMarginChange: (vp: number) => {
          const normalized: number = normalizeHomeCoverMarginVp(vp);
          this.save((c: AppSettings) => { c.homeCoverMarginVp = normalized; });
        },
        onReset: () => {
          this.save((c: AppSettings) => {
            c.homeCoverMarginEnabled = false;
            c.homeCoverMarginVp = HOME_COVER_MARGIN_DEFAULT_VP;
          });
          Toast.ok(homeCoverMarginToastText(false, HOME_COVER_MARGIN_DEFAULT_VP));
        }
      })
    } else if (this.activeSheet === 'homeSwipe') {
      OptionSheetContent({
        title: '首页横滑切频道防误触阈值',
        options: HOME_SWIPE_OPTIONS,
        selectedId: this.cfg.homeSwipeMode,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.homeSwipeMode = id; });
          this.sheetOpen = false;
        }
      })
    } else {
      OptionSheetContent({
        title: '页签与迷你栏布局',
        options: DOCK_LAYOUT_OPTIONS,
        selectedId: this.cfg.dockLayout,
        onPick: (id: string) => {
          this.save((c: AppSettings) => {
            c.dockLayout = id;
            if (id === 'center' || id === 'split') {
              c.dockBarAlign = id;
            }
          });
          this.sheetOpen = false;
        }
      })
    }
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '外观设置',
      topInset: this.topInset,
      scrolled: this.headerScrolled,
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll(this.scroller) {
          Column({ space: 9 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            SettingsGroupTitle({
                label: '主题',
                entered: this.entered,
                distanceVp: this.cardDist('g_theme', 0)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_theme', n); })

              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.moon'),
                  title: '主题',
                  valueText: this.optionLabel(THEME_OPTIONS, this.cfg.themeMode),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_theme', 40),
                  onTap: () => { this.openSheet('theme'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.paintpalette'),
                  title: '主题色',
                  valueText: this.accentLabel(),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_theme', 40),
                  onTap: () => { this.openSheet('accent'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.paintbrush'),
                  title: '应用图标',
                  subtitle: '精选预设与 ' + AppIconCatalog.TOTAL_COMBINATIONS + ' 款样式配色自由定制',
                  valueText: AppIconCatalog.shortValueLabelOf(this.cfg.appIcon),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_theme', 40),
                  onTap: () => {
                    this.stack.pushPathByName('settings_icon', null);
                  }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.bolt_circle'),
                  title: '冷启动画面',
                  subtitle: '可跟随桌面自定义图标，或关闭启动页直接进入主页',
                  valueText: launchSplashIconModeLabel(this.cfg.launchSplashIconMode),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_theme', 40),
                  onTap: () => { this.openSheet('launchSplash'); }
                })
                  .id('settings_appearance_launch_splash_row')
                if (!isLaunchSplashDisabled(this.cfg.launchSplashIconMode)) {
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.square_grid_2x2'),
                    title: '冷启动灵动封面汇聚',
                    subtitle: '开屏弹出本地预缓存封面并 1:1 归位首页（适配单列/多列）',
                    isOn: normalizeLaunchSplashCoverChoreo(this.cfg.launchSplashCoverChoreo),
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_theme', 40),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.launchSplashCoverChoreo = v; });
                      Toast.ok(v ? '已开启冷启动灵动封面汇聚' : '已切换为极简图标启动');
                    }
                  })
                    .id('settings_appearance_launch_cover_choreo_row')
                }
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.moon_fill'),
                  title: '纯黑深色主题（AMOLED）',
                  subtitle: pureBlackDarkToggleSubtitle(this.cfg.themeMode, this.themeDark, this.cfg.pureBlackDark),
                  isOn: this.cfg.pureBlackDark,
                  disabled: this.cfg.themeMode === THEME_LIGHT,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_theme', 40),
                  onChanged: (v: boolean) => {
                    const decision: PureBlackDarkToggleDecision =
                      evaluatePureBlackDarkToggle(v, this.cfg.themeMode, this.themeDark);
                    this.save((c: AppSettings) => {
                      c.pureBlackDark = decision.pureBlackDark;
                      c.themeMode = decision.nextThemeMode;
                    });
                    applyPureBlackDark(decision.pureBlackDark);
                    if (decision.requestThemeSwitch) {
                      requestThemeSwitch(decision.nextThemeMode);
                      Toast.ok('已切换为深色并开启纯黑背景');
                    }
                  }
                })
                  .id('settings_appearance_pure_black_dark_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.eye_slash'),
                  title: '深色下封面压暗护眼',
                  subtitle: this.cfg.themeMode === THEME_LIGHT
                    ? '当前固定为浅色主题，切至「深色」或「跟随系统」后可用'
                    : '深色模式下为明亮视频封面叠加柔和压暗滤镜（查看大图不受影响）',
                  isOn: this.cfg.darkCoverDim,
                  disabled: this.cfg.themeMode === THEME_LIGHT,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_theme', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.darkCoverDim = v; });
                  }
                })
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'theme', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_theme', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_theme')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_theme', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_theme', n);
                this.recordAnchor('theme', n);
              })

              SettingsGroupTitle({
                label: '显示与缩放',
                entered: this.entered,
                distanceVp: this.cardDist('g_scale', 110)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_scale', n); })

              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.textformat_size_square'),
                  title: '字体大小',
                  subtitle: '独立调节全站文字字号，或跟随系统字体设置',
                  valueText: fontScaleSummary(this.cfg.fontScale),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_scale', 140),
                  onTap: () => { this.openSheet('fontScale'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.aspectratio'),
                  title: '界面缩放',
                  subtitle: '整体调节卡片、图标与控件显示密度（75%~160%，不影响视频画质）',
                  valueText: uiScaleSummary(this.cfg.uiScale),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_scale', 140),
                  onTap: () => { this.openSheet('uiScale'); }
                })
                SettingsDivider()
                Row() {
                  SettingsLinkRow({
                    icon: $r('sys.symbol.rectangle_on_rectangle'),
                    title: '电脑模式独立界面缩放',
                    subtitle: '在电脑模式或自由窗口下单独放大按钮与界面（75%~160%），切回平板自动还原',
                    valueText: pcUiScaleSummary(this.cfg.pcUiScale),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_scale', 140),
                    onTap: () => { this.openSheet('pcUiScale'); }
                  })
                }
                .id('settings_appearance_pc_ui_scale_row')
                .width('100%')
                SettingsDivider()
                Row() {
                  SettingsToggleRow({
                    icon: $r('sys.symbol.uiwindow_split_1x2'),
                    title: '电脑模式沉浸式标题栏',
                    subtitle: '隐藏自由窗口白色系统标题栏，使顶部导航栏与窗口三键融合排布（空白处可拖动窗口）',
                    isOn: this.cfg.pcImmersiveTitleBar,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_scale', 140),
                    onChanged: (val: boolean) => {
                      this.save((c: AppSettings) => { c.pcImmersiveTitleBar = val; });
                      Toast.ok(val ? '已开启电脑模式沉浸式标题栏' : '已恢复系统默认窗口标题栏');
                    }
                  })
                }
                .id('settings_appearance_pc_immersive_title_toggle')
                .width('100%')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.rectangle_portrait_rotate'),
                  title: formatLockNonPlayerPortraitTitle(),
                  subtitle: formatLockNonPlayerPortraitSubtitle(true),
                  isOn: this.cfg.lockNonPlayerPortrait,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_scale', 140),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.lockNonPlayerPortrait = v; });
                    Toast.ok(formatLockNonPlayerPortraitToast(v));
                  }
                })
                  .id('settings_appearance_lock_non_player_portrait_toggle')
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
              .border(settingsGroupBorder(
                this.playerInfoBoxStyle,
                this.hdsOn,
                this.highlightAnchor === 'scale' || this.highlightAnchor === 'lock_non_player_portrait',
                this.winWidthVp,
                this.pal
              ))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_scale', 140), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_scale')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_scale', 140), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_scale', n);
                this.recordAnchor('scale', n);
                this.recordAnchor('lock_non_player_portrait', n);
              })

              SettingsGroupTitle({
                label: '高级视觉与光感（功耗相关）',
                entered: this.entered,
                distanceVp: this.cardDist('g_motion', 140)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_motion', n); })

              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.sun_max'),
                  title: '高级视觉与光感',
                  subtitle: '统一管理沉浸光感皮肤、材质档位、顶部遮罩样式、搜索与播放页光感及动效转场',
                  valueText: summarizeAdvancedVisual(this.cfg, this.hdsOn),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_motion', 180),
                  onTap: () => {
                    this.stack.pushPathByName('settings_advanced_visual', null);
                  }
                })
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_motion', 180), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_motion')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_motion', 180), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_motion', n); })

              SettingsGroupTitle({
                label: '首页与卡片',
                entered: this.entered,
                distanceVp: this.cardDist('g_ui', 340)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_ui', n); })

              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.rectangle_split_2x1'),
                  title: '条目展示',
                  subtitle: '长条 / 双列卡 / 三列卡 / 大封面',
                  valueText: this.optionLabel(LAYOUT_OPTIONS, this.cfg.homeLayout),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_ui', 380),
                  onTap: () => { this.openSheet('layout'); }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.list_bullet'),
                  title: '卡片与信息区样式',
                  subtitle: '圆角卡片式（默认）或全局官方方形接续式（首页、动态、我的、设置与播放页同步生效）',
                  valueText: playerInfoBoxStyleShortLabel(this.cfg.playerInfoBoxStyle),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_ui', 380),
                  onTap: () => { this.openSheet('infoBoxStyle'); }
                })
                  .id('settings_appearance_info_box_style_row')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.aspectratio'),
                  title: '首页封面比例',
                  subtitle: '默认自适应列数，支持固定 16:9 宽屏不裁切、16:10 经典或 4:3 官方高画幅',
                  valueText: homeCoverAspectShortLabel(this.cfg.homeCoverAspectRatio),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_ui', 380),
                  onTap: () => { this.openSheet('coverAspect'); }
                })
                  .id('settings_appearance_cover_aspect_ratio_row')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.arrow_left_arrow_right'),
                  title: '首页封面左右边距',
                  subtitle: homeCoverMarginSubtitle(this.cfg.homeCoverMarginEnabled, this.cfg.homeCoverMarginVp),
                  valueText: homeCoverMarginShortLabel(this.cfg.homeCoverMarginEnabled, this.cfg.homeCoverMarginVp),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_ui', 380),
                  onTap: () => { this.openSheet('coverMargin'); }
                })
                  .id('settings_appearance_cover_margin_row')
                if (!this.simpleSettingsMode) {
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.square_grid_2x2'),
                    title: '动态条目展示',
                    subtitle: '自动 / 长条 / 双列卡 / 三列卡 / 大卡片',
                    valueText: this.optionLabel(DYN_LAYOUT_OPTIONS, this.cfg.dynLayout),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_ui', 380),
                    onTap: () => { this.openSheet('dynLayout'); }
                  })
                }
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'layout' || this.highlightAnchor === 'info_box_style', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_ui', 380), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_ui')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_ui', 380), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_ui', n);
                this.recordAnchor('layout', n);
                this.recordAnchor('info_box_style', n);
              })

              SettingsGroupTitle({
                label: '顶栏与底栏',
                entered: this.entered,
                distanceVp: this.cardDist('g_dock', 500)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_dock', n); })

              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.slider_horizontal_2'),
                  title: '导航栏自定义',
                  subtitle: '可视化自由拖拽画布、任意增删功能入口、圆钮/胶囊自由拆合与仅图标极简态',
                  valueText: summarizeDockCustom(this.cfg),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dock', 540),
                  onTap: () => {
                    this.stack.pushPathByName('settings_dock_custom', null);
                  }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.bolt_fill'),
                  title: '动态更新数量',
                  subtitle: dockDynamicBadgeModeDesc(this.cfg.dockDynamicBadgeMode),
                  valueText: dockDynamicBadgeModeLabel(this.cfg.dockDynamicBadgeMode),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dock', 540),
                  onTap: () => { this.openSheet('dockDynBadge'); }
                })
                  .id('settings_appearance_dock_dyn_badge_row')
                if (!this.simpleSettingsMode) {
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.arrow_left_arrow_right'),
                    title: '顶部导航栏宽度',
                    subtitle: '铺满 / 标准 / 紧凑 / 迷你',
                    valueText: this.optionLabel(TOP_BAR_WIDTH_OPTIONS, this.cfg.topBarWidth),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dock', 540),
                    onTap: () => { this.openSheet('topBarW'); }
                  })
                }
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.list_bullet_square'),
                  title: '首页顶部频道标签',
                  subtitle: '自定义首页顶部频道与官方分区（「推荐」必留，1~12 项）与左右顺序',
                  valueText: summarizeHomeTabs(this.cfg.homeTabs),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dock', 540),
                  onTap: () => { this.openSheet('homeTabs'); }
                })
                  .id('settings_appearance_home_tabs_row')
                if (!this.simpleSettingsMode) {
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.dot_grid_1x2'),
                    title: '底部导航栏宽度',
                    subtitle: '自适应 / 标准 / 紧凑 / 迷你',
                    valueText: this.optionLabel(DOCK_WIDTH_OPTIONS, this.cfg.dockWidth),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dock', 540),
                    onTap: () => { this.openSheet('dockW'); }
                  })
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.align_bottom'),
                    title: '底部导航栏位置高度',
                    subtitle: '自由下移贴底或上移抬高，适配多端安全区与内容留白',
                    valueText: dockBottomOffsetSummary(this.cfg.dockBottomOffsetVp),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dock', 540),
                    onTap: () => { this.openSheet('dockHeight'); }
                  })
                    .id('settings_appearance_dock_bottom_offset_row')
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
                    title: '跟随系统高度',
                    subtitle: this.cfg.dockFollowSystemHeight
                      ? '已开启：底栏高度对齐系统悬浮式底部页签标准 ' + String(DOCK_SYSTEM_DEFAULT_HEIGHT_VP) + ' vp，与系统手势区观感统一'
                      : '关闭时保持原有底栏高度；开启后统一对齐系统默认高度 ' + String(DOCK_SYSTEM_DEFAULT_HEIGHT_VP) + ' vp',
                    isOn: this.cfg.dockFollowSystemHeight,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dock', 540),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.dockFollowSystemHeight = v; });
                      Toast.ok(v ? '已开启跟随系统高度' : '已恢复自定义底栏高度');
                    }
                  })
                    .id('settings_appearance_dock_follow_sys_height_toggle')
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.rectangle_stack'),
                    title: '顶栏与底栏安全区遮罩',
                    subtitle: '减少滚动内容穿透状态栏、顶栏与底栏/迷你播控条造成的重叠观感（含零功耗纯色安全区防遮挡）',
                    valueText: topBarMaskShortLabel(this.cfg.topBarMaskStyle) + ' / ' + bottomBarMaskShortLabel(this.cfg.bottomBarMaskStyle),
                    showArrow: true,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dock', 540),
                    onTap: () => {
                      this.stack.pushPathByName('settings_advanced_visual', makeSettingsAnchorParam('blur'));
                    }
                  })
                    .id('settings_appearance_safe_mask_row')
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.aspectratio'),
                    title: '底栏完全跟随系统界面缩放',
                    subtitle: this.cfg.dockFollowSystemScale
                      ? '已开启：底栏高度、胶囊宽度、距底间距与图标严格按当前界面缩放（' + Math.round(this.effectiveUiScale * 100) + '%）等比联动，与其他应用保持统一'
                      : '关闭时调大系统界面缩放易触发底栏紧凑收缩；开启后底栏大小与高度完整跟随系统界面缩放变化',
                    isOn: this.cfg.dockFollowSystemScale,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dock', 540),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.dockFollowSystemScale = v; });
                      Toast.ok(v ? '已开启底栏完全跟随系统界面缩放' : '已恢复底栏默认紧凑适配策略');
                    }
                  })
                    .id('settings_appearance_dock_follow_sys_scale_toggle')
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.uiwindow_split_1x2'),
                    title: '平板 / 大屏导航栏形态',
                    subtitle: '默认底部悬浮不强制左侧栏；宽屏下可按需切为可一键收起/展开的左或右侧悬浮栏',
                    valueText: tabletNavModeShortLabel(this.cfg.tabletNavMode),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dock', 540),
                    onTap: () => { this.openSheet('tabletNavMode'); }
                  })
                    .id('settings_appearance_tablet_nav_mode_row')
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.rectangle_split_2x1'),
                    title: '页签与迷你栏布局',
                    subtitle: this.cfg.dockCustomOn
                      ? '当前已启用「导航栏自定义」，可在上方自由设置靠右/靠左/分开'
                      : '居中 / 分开（默认居中）',
                    valueText: this.optionLabel(DOCK_LAYOUT_OPTIONS, this.cfg.dockLayout),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dock', 540),
                    onTap: () => { this.openSheet('dockL'); }
                  })
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.paintpalette'),
                    title: '底部导航栏选中底色',
                    subtitle: this.cfg.dockActiveBg
                      ? '选中底栏页签时叠加主题色柔和底色遮罩（关闭后仅保留实心图标与主题色高亮）'
                      : '已去除选中态底色遮罩，仅以实心图标与主题色高亮标识当前页签',
                    isOn: this.cfg.dockActiveBg,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dock', 540),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.dockActiveBg = v; });
                      Toast.ok(v ? '已开启底部导航栏选中底色' : '已去除底部导航栏选中底色');
                    }
                  })
                    .id('settings_appearance_dock_active_bg_toggle')
                }
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.chevron_up'),
                  title: '顶栏滚动隐藏',
                  subtitle: '首页与动态上滑隐藏顶部悬浮栏，下滑恢复',
                  isOn: this.cfg.topBarAutoHide,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dock', 540),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.topBarAutoHide = v; });
                    if (!v) {
                      AppStorage.setOrCreate('topBarHidden', false);
                    }
                  }
                })
                if (!this.simpleSettingsMode) {
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.chevron_up'),
                    title: '动态详情页上滑隐藏顶栏',
                    subtitle: dynDetailTopBarAutoHideSubtitle(this.cfg.dynDetailTopBarAutoHide),
                    isOn: this.cfg.dynDetailTopBarAutoHide,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dock', 540),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.dynDetailTopBarAutoHide = v; });
                      Toast.info(dynDetailTopBarAutoHideToast(v));
                    }
                  })
                    .id('settings_appearance_dyn_detail_topbar_autohide_toggle')
                }
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.align_bottom'),
                  title: '底部导航栏常驻显示',
                  subtitle: dockAlwaysShowSubtitle(this.cfg.dockAlwaysShow),
                  isOn: this.cfg.dockAlwaysShow,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_dock', 540),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => {
                      c.dockAlwaysShow = v;
                      c.dockAutoHide = !v;
                    });
                    if (v) {
                      AppStorage.setOrCreate('dockHidden', false);
                    }
                    Toast.ok(dockAlwaysShowToast(v));
                  }
                })
                  .id('settings_appearance_dock_always_show_toggle')
                if (!this.simpleSettingsMode) {
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.music_fill'),
                    title: '听视频播控改用右侧迷你悬浮球',
                    subtitle: '开启后将音频悬浮播控收起至右侧边缘，点击展开或上下拖动调位，避免与底栏叠成双导航栏（默认保留底部条）',
                    isOn: this.cfg.audioMiniRightMode,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dock', 540),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => {
                        c.audioMiniRightMode = v;
                      });
                      Toast.ok(v ? '已切换为右侧迷你悬浮播控' : '已恢复底部悬浮播控条');
                    }
                  })
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.chevron_up_circle'),
                    title: '听视频播控栏展开动效',
                    subtitle: '参考华为音乐样式，开启后支持上滑播控条跟手展开、点选平滑形变展开与全屏下滑收起；关闭后切为轻快直开',
                    isOn: this.cfg.audioMiniExpandAnimOn,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dock', 540),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => {
                        c.audioMiniExpandAnimOn = v;
                      });
                      Toast.ok(v ? '已开启播控栏展开动效' : '已关闭播控栏展开动效');
                    }
                  })
                    .id('settings_appearance_audio_mini_expand_anim_toggle')
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.house'),
                    title: '默认启动页',
                    subtitle: '冷启动应用时默认进入的底栏页签',
                    valueText: this.optionLabel(START_TAB_OPTIONS, String(this.cfg.defaultStartTab)),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dock', 540),
                    onTap: () => { this.openSheet('startTab'); }
                  })
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.play_circle'),
                    title: '首页默认频道',
                    subtitle: '进入首页时默认打开的内容频道（仅显示已启用的首页顶部标签）',
                    valueText: this.effectiveDefaultHomeTabLabel(),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dock', 540),
                    onTap: () => { this.openSheet('homeTab'); }
                  })
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.hand_tap'),
                    title: '首页横滑切频道',
                    subtitle: '调整灵敏度或关闭横滑切换',
                    valueText: this.optionLabel(HOME_SWIPE_OPTIONS, this.cfg.homeSwipeMode),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dock', 540),
                    onTap: () => { this.openSheet('homeSwipe'); }
                  })
                  SettingsDivider()
                  SettingsLinkRow({
                    icon: $r('sys.symbol.person_fill'),
                    title: 'UP 主空间默认标签',
                    subtitle: '打开 UP 主个人空间时优先展示投稿视频或动态',
                    valueText: this.optionLabel(UP_TAB_OPTIONS, this.cfg.upSpaceDefaultTab),
                    showArrow: false,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dock', 540),
                    onTap: () => { this.openSheet('upTab'); }
                  })
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.arrow_clockwise'),
                    title: '返回时直接退出',
                    subtitle: '关闭后在「动态 / 我的」按返回先切回「首页」；退出确认方式（弹框/两次侧滑/直接）见「同步与通用」',
                    isOn: this.cfg.backExitDirect,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_dock', 540),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.backExitDirect = v; });
                    }
                  })
                }
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'dock', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_dock', 540), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_dock')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_dock', 540), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_dock', n);
                this.recordAnchor('dock', n);
              })

              SettingsGroupTitle({
                label: '触感反馈',
                entered: this.entered,
                distanceVp: this.cardDist('g_hap', 700)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_hap', n); })

              Column() {
                SettingsToggleRow({
                  icon: $r('sys.symbol.bolt_fill'),
                  title: '震动反馈',
                  subtitle: '全站语义线性马达触感与页签轻触反馈',
                  isOn: this.cfg.haptics,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_hap', 740),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.haptics = v; });
                  }
                })
                if (!this.simpleSettingsMode) {
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.hand_thumbsup_fill'),
                    title: '点赞震动反馈',
                    subtitle: this.cfg.haptics
                      ? '点赞成功时的触感确认，取消点赞不震'
                      : '需先开启上方「震动反馈」总开关',
                    isOn: this.cfg.likeHaptics,
                    disabled: !this.cfg.haptics,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_hap', 740),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.likeHaptics = v; });
                    }
                  })
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.flame_fill'),
                    title: '三连长按震动',
                    subtitle: this.cfg.haptics
                      ? '长按点赞三连期间持续震动，松手即停'
                      : '需先开启上方「震动反馈」总开关',
                    isOn: this.cfg.tripleHoldHaptics,
                    disabled: !this.cfg.haptics,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_hap', 740),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.tripleHoldHaptics = v; });
                    }
                  })
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.sun_max'),
                    title: '亮度调节震感反馈',
                    subtitle: this.cfg.haptics
                      ? '播放页与直播间上下滑动调节屏幕亮度时按刻度触发线性马达震动（与「手势操控」同步）'
                      : '需先开启上方「震动反馈」总开关',
                    isOn: this.cfg.brightnessHaptics,
                    disabled: !this.cfg.haptics,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_hap', 740),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.brightnessHaptics = v; });
                    }
                  })
                    .id('settings_appearance_brightness_haptics_toggle')
                  SettingsDivider()
                  SettingsToggleRow({
                    icon: $r('sys.symbol.arrow_left_arrow_right'),
                    title: '进度调节震感反馈',
                    subtitle: this.cfg.haptics
                      ? '播放页、Story 与音频页滑动或拖动进度条调节播放进度时按刻度触发线性马达震动（与「手势操控」同步）'
                      : '需先开启上方「震动反馈」总开关',
                    isOn: this.cfg.seekHaptics,
                    disabled: !this.cfg.haptics,
                    entered: this.entered,
                    cardDelay: this.cardDelayOf('c_hap', 740),
                    onChanged: (v: boolean) => {
                      this.save((c: AppSettings) => { c.seekHaptics = v; });
                    }
                  })
                    .id('settings_appearance_seek_haptics_toggle')
                }
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'haptics', this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_hap', 740), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_hap')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_hap', 740), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_hap', n);
                this.recordAnchor('haptics', n);
              })

              if (this.simpleSettingsMode) {
                SettingsSimpleModeExpandBar({
                  hintText: '当前处于简洁模式，已隐藏进阶外观与顶栏/底栏自定义项',
                  playerInfoBoxStyle: this.playerInfoBoxStyle,
                  winWidthVp: this.winWidthVp,
                  pal: this.pal,
                  onSwitchFullMode: () => {
                    this.simpleSettingsMode = false;
                    this.save((c: AppSettings) => {
                      c.simpleSettingsMode = false;
                    });
                    Toast.ok('已切换至完整模式，展开全部外观设置');
                  }
                })
                  .id('appearance_expand_full_mode_bar')
              }

              SettingsBottomSpacer()
            }
            .width('100%')
            .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
            .padding({ left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), top: 2 })
          }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .onDidScroll(() => {
          this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
        })
        .onScrollStop(() => {
          this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
        })
        .edgeEffect(EdgeEffect.Spring)

        // 独立 0x0 锚点挂载 bindSheet，杜绝同节点冲突
        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.sheetOpen, this.pickerSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            if (this.activeSheet === 'dockHeight' && this.dockOffsetSlider !== this.cfg.dockBottomOffsetVp) {
              this.commitDockBottomOffset(this.dockOffsetSlider, false);
            }
            this.sheetOpen = false;
          }))
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.pal.bg)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .onShown(() => {
      this.syncFromStore();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Color.Transparent)
  }
}
