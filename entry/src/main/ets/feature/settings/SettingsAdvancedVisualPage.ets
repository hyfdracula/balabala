import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { AppCtx } from '../../common/AppCtx';
import { FloatingBarSpec } from '../../common/Chrome';
import {
  commentSendImmersiveSubtitle,
  commentSendImmersiveToast
} from '../../common/CommentSendGlassPolicy';
import { shouldShowDockActiveBg } from '../../common/DockConfig';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import {
  FLOATING_GLASS_INVERT_AUTO,
  FLOATING_GLASS_INVERT_DEFAULT,
  FLOATING_GLASS_INVERT_OPTIONS,
  FLOATING_GLASS_INVERT_SMOOTH,
  FloatingGlassInvertMode,
  FloatingGlassInvertModeMeta,
  GLASS_INVERT_THRESHOLD,
  GLASS_REGION_COMMENT,
  GLASS_REGION_DOCK,
  GLASS_REGION_SHEET,
  GLASS_REGION_STORY_RAIL,
  GLASS_REGION_TOP_BAR,
  GLASS_STRENGTH_DEFAULT,
  GLASS_STRENGTH_MAX,
  GLASS_STRENGTH_MIN,
  GLASS_STRENGTH_PRESETS,
  GlassRegion,
  GlassRegionFlags,
  GlassStrengthPreset,
  Mat,
  PLAYER_GLASS_TIER_BALANCED,
  PLAYER_GLASS_TIER_CRYSTAL,
  PLAYER_GLASS_TIER_DEFAULT,
  PLAYER_GLASS_TIER_OPTIONS,
  PLAYER_GLASS_TIER_STABLE,
  PlayerGlassTier,
  PlayerGlassTierMeta,
  TOP_BAR_MASK_DEFAULT,
  TOP_BAR_MASK_STYLES,
  TopBarMaskStyle,
  TopBarMaskStyleMeta,
  floatingGlassInvertModeLabel,
  floatingGlassInvertModeShortLabel,
  floatingGlassModeInvertAllowed,
  glassRegionToggleToast,
  glassStrengthSummary,
  glassStrengthTierLabel,
  isTopBarMaskPowerHeavy,
  normalizeFloatingGlassInvertMode,
  normalizeGlassStrength,
  normalizePlayerGlassTier,
  playerGlassTierLabel,
  playerGlassTierShortLabel,
  playerPanelGlassInvertAllowed,
  playerPanelGlassTintAlpha,
  smoothFloatingGlassTintAlpha,
  summarizeGlassRegionsSubtitle,
  summarizeGlassRegionsValue,
  topBarMaskStyleMeta,
  videoStageGlassTintAlpha
} from '../../common/Mat';
import {
  ANIM_SPEED_BALANCED,
  ANIM_SPEED_ELEGANT,
  ANIM_SPEED_FAST,
  BloomWaveTracker,
  ENTER_ANIM_OFF,
  Motion,
  MOTION_CLASSIC,
  MOTION_VIVID
} from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import {
  BOTTOM_BAR_MASK_STYLES,
  BottomBarMaskStyle,
  BottomBarMaskStyleMeta,
  bottomBarMaskStyleMeta
} from '../../common/SafeAreaReservePolicy';
import { Toast } from '../../common/Toast';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { SettingsGlassRegionsSheet } from './SettingsGlassRegionsSheet';
import { isSettingNewBadgeActive } from './SettingsNewBadgeCatalog';
import {
  storyCardHeroStatusSubtitle,
  storyCardHeroToggleToast
} from '../story/StoryCardHeroPolicy';
import {
  AnchorPopupOptions,
  DockDynamicPreviewBadge,
  OptionSheetContent,
  PickOption,
  SettingsBottomSpacer,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsToggleRow,
  VividSpinIcon,
  settingsCardBorder,
  settingsReactiveChipBg,
  settingsReactiveChipFg,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH
} from './SettingsWidgets';

const MOTION_OPTIONS: PickOption[] = [
  { id: MOTION_VIVID, label: '灵动', desc: '空间瀑布绽放、180° 图标旋正、顶栏横扫与光效（默认）' },
  { id: MOTION_CLASSIC, label: '经典', desc: '保留统一弹簧、数字翻滚、一镜到底与触感，更简洁克制' }
];

const ANIM_SPEED_OPTIONS: PickOption[] = [
  { id: ANIM_SPEED_ELEGANT, label: '优雅', desc: '1.7x 舒展非线性变速，充分呈现一镜到底与弹簧微动效' },
  { id: ANIM_SPEED_BALANCED, label: '均衡', desc: '1.0x 默认推荐：细腻顺滑与跟手响应黄金平衡' },
  { id: ANIM_SPEED_FAST, label: '快速', desc: '0.5x 干脆疾速，切页、弹窗与一镜到底瞬间响应' }
];
const SPEED_PREVIEW_CARDS: number[] = [0, 1];

const SKIN_OPTIONS: PickOption[] = [
  { id: 'glass', label: '沉浸光感', desc: '液态玻璃实时模糊与高光描边，通透轻盈' },
  { id: 'solid', label: '经典实色', desc: '零模糊纯实色卡片与清晰边框，极致省电高帧' }
];

const PLAYER_CTRL_STYLE_OPTIONS: PickOption[] = [
  { id: 'dark_blur', label: '原始黑色模糊', desc: '默认推荐：低功耗暗色半透控制按钮，省电稳帧' },
  { id: 'glass', label: '沉浸光感按钮', desc: '播放页与竖屏连刷画面按钮升级为实时折射光感，增加额外渲染功耗' }
];

const ANIM_OPTIONS: PickOption[] = [
  { id: 'scale', label: '缩放展开', desc: '由小到大弹性绽放入场，动感鲜明（默认）' },
  { id: 'glow', label: '微亮落位', desc: '斜向柔光扫过提亮并轻缓落位，通透细腻' },
  { id: 'float', label: '上浮', desc: '自下而上大幅顺滑上浮入场，层次清晰' },
  { id: 'off', label: '关闭', desc: '关闭条目入场动效，卡片直接呈现' }
];

const MATERIAL_OPTIONS: PickOption[] = [
  { id: 'exquisite', label: '精美', desc: '高饱和原生 HDS 沉浸液态玻璃与光感描边' },
  { id: 'soft', label: '轻柔', desc: '柔和低饱和磨砂质感，柔和通透' },
  { id: 'smooth', label: '流畅', desc: '关闭实时 GPU 模糊，切换至经典实色皮肤' }
];

export function countPowerVisualSwitches(cfg: AppSettings): number {
  let n: number = 0;
  if (isTopBarMaskPowerHeavy(cfg.topBarMaskStyle)) {
    n += 1;
  }
  if (cfg.searchResultImmersive) {
    n += 1;
  }
  if (cfg.upSpaceImmersive) {
    n += 1;
  }
  if (cfg.playerControlsImmersive) {
    n += 1;
  }
  if (cfg.playerPanelImmersive) {
    n += 1;
  }
  if (cfg.danmakuComposeImmersive) {
    n += 1;
  }
  if (cfg.commentSendImmersive) {
    n += 1;
  }
  return n;
}

export function summarizeAdvancedVisual(cfg: AppSettings, hdsOn: boolean): string {
  const extra: number = countPowerVisualSwitches(cfg);
  if (!hdsOn || cfg.materialQuality === 'smooth') {
    return extra > 0 ? ('实色省电 · 进阶' + extra + '项') : '经典实色 · 省电';
  }
  const tier: string = cfg.materialQuality === 'soft' ? '轻柔' : '精美';
  return extra > 0 ? (tier + ' · 已开' + extra + '项') : ('光感 · ' + tier);
}

/**
 * 高级视觉与光感（功耗相关）独立统一大类页：
 * - 集中管理实时液态玻璃折射、顶部羽化模糊与高帧共享转场等功耗敏感视觉选项；
 * - 支持 settingsRev + onShown 双向热同步及搜索锚点定位高亮（skin / blur / player_glass / motion）。
 */
@Component
export struct SettingsAdvancedVisualPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_advanced_visual');
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private activeSheet: string = ''; // '' | 'material' | 'dockGlass' | 'floatingGlassInvert' | 'glassRegions' | 'anim' | 'animSpeed' | 'topMask' | 'playerGlassTier'
  @State private sheetOpen: boolean = false;
  @State private dockGlowSlider: number = GLASS_STRENGTH_DEFAULT;
  private dockGlowSliding: boolean = false;
  @State private motionPopupOpen: boolean = false;
  @State private skinPopupOpen: boolean = false;
  @State private playerCtrlPopupOpen: boolean = false;
  @State private entered: boolean = true;
  @State private speedPreviewActive: boolean = true;
  @State private highlightAnchor: string = '';

  @State private headerScrolled: boolean = false;
  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;
  private highlightTimer: number = -1;
  private speedPreviewTimer: number = -1;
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

  aboutToDisappear(): void {
    this.wave.cancelEnter();
    this.pageTrans.unbind();
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
      this.highlightTimer = -1;
    }
    if (this.speedPreviewTimer >= 0) {
      clearTimeout(this.speedPreviewTimer);
      this.speedPreviewTimer = -1;
    }
  }

  private syncFromStore(): void {
    this.cfg = PrefsStore.settings();
    if (!this.dockGlowSliding) {
      this.dockGlowSlider = normalizeGlassStrength(this.cfg.dockGlassStrength);
    }
    this.lastRev = this.settingsRev;
  }

  private glowPresetChipBg(selected: boolean): string {
    return settingsReactiveChipBg(selected, this.themeDark, this.pureBlackDark, this.accentRev);
  }

  private glowPresetChipFg(selected: boolean): string {
    return settingsReactiveChipFg(selected, this.themeDark, this.pureBlackDark, this.accentRev, false);
  }

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    this.cfg = PrefsStore.settings();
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

  private optionLabel(list: PickOption[], id: string): string {
    for (let i = 0; i < list.length; i++) {
      if (list[i].id === id) {
        return list[i].label;
      }
    }
    return list.length > 0 ? list[0].label : '';
  }

  private useBloom(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private cardDist(key: string, fallback: number): number {
    return this.wave.distanceOf(key, fallback);
  }

  private cardDelayOf(key: string, fallback: number): number {
    return Motion.bloomDelayByDistance(this.cardDist(key, fallback), Motion.BASE_DELAY_SECONDARY, this.animationSpeed);
  }

  private replaySpeedPreview(): void {
    if (this.speedPreviewTimer >= 0) {
      clearTimeout(this.speedPreviewTimer);
      this.speedPreviewTimer = -1;
    }
    this.speedPreviewActive = false;
    this.speedPreviewTimer = setTimeout(() => {
      this.speedPreviewTimer = -1;
      this.speedPreviewActive = true;
    }, 56);
  }

  private dockGlowActive(): boolean {
    return this.hdsOn && this.cfg.materialQuality !== 'smooth';
  }

  private currentGlassRegionFlags(): GlassRegionFlags {
    return {
      glassDockOn: this.cfg.glassDockOn,
      glassTopBarOn: this.cfg.glassTopBarOn,
      glassCommentOn: this.cfg.glassCommentOn,
      glassSheetOn: this.cfg.glassSheetOn,
      glassStoryRailOn: this.cfg.glassStoryRailOn
    };
  }

  private updateGlassRegion(region: GlassRegion, nextOn: boolean): void {
    Mat.invalidate();
    this.save((c: AppSettings) => {
      if (region === GLASS_REGION_DOCK) {
        c.glassDockOn = nextOn;
      } else if (region === GLASS_REGION_TOP_BAR) {
        c.glassTopBarOn = nextOn;
      } else if (region === GLASS_REGION_COMMENT) {
        c.glassCommentOn = nextOn;
      } else if (region === GLASS_REGION_SHEET) {
        c.glassSheetOn = nextOn;
      } else if (region === GLASS_REGION_STORY_RAIL) {
        c.glassStoryRailOn = nextOn;
      }
    });
    Toast.ok(glassRegionToggleToast(region, nextOn, this.dockGlowActive()));
  }

  private setAllGlassRegions(nextOn: boolean): void {
    Mat.invalidate();
    this.save((c: AppSettings) => {
      c.glassDockOn = nextOn;
      c.glassTopBarOn = nextOn;
      c.glassCommentOn = nextOn;
      c.glassSheetOn = nextOn;
      c.glassStoryRailOn = nextOn;
    });
    Toast.ok(nextOn ? '已开启全部 5 项区域沉浸光感' : '已单独关闭全部 5 项区域沉浸光感');
  }

  private openSheet(kind: string): void {
    if (kind === 'dockGlass') {
      this.dockGlowSlider = normalizeGlassStrength(this.cfg.dockGlassStrength);
    }
    this.activeSheet = kind;
    this.sheetOpen = true;
    if (kind === 'animSpeed') {
      this.replaySpeedPreview();
    }
  }

  private commitDockGlassStrength(nextVal: number, showTip: boolean = false): void {
    const normalized: number = normalizeGlassStrength(nextVal);
    this.dockGlowSlider = normalized;
    Mat.invalidate();
    this.save((c: AppSettings) => {
      c.dockGlassStrength = normalized;
    });
    if (showTip) {
      Toast.ok('全局沉浸光感已设为「' + glassStrengthSummary(normalized) + '」');
    }
  }

  private currentFloatingGlassInvertMode(): FloatingGlassInvertMode {
    return normalizeFloatingGlassInvertMode(this.cfg.floatingGlassInvertMode);
  }

  private floatingGlassInvertRowSubtitle(): string {
    if (!this.dockGlowActive()) {
      return '当前为经典实色 / 流畅档，切回「沉浸光感」且非流畅档后生效';
    }
    if (this.currentFloatingGlassInvertMode() === FLOATING_GLASS_INVERT_AUTO) {
      return '原生自动反色：浅色模式下随背景明暗触发系统级黑白反色，保留旧版原味反射效果';
    }
    return '柔顺防跳变（默认）：以柔焦液态玻璃随黑白背景滑动连续平滑过渡，消除黑白反色突变';
  }

  private floatingGlassPreviewCapsuleBg(mode: FloatingGlassInvertMode): string {
    const s: number = normalizeGlassStrength(this.cfg.dockGlassStrength);
    if (s < GLASS_INVERT_THRESHOLD) {
      const frac: number = (GLASS_INVERT_THRESHOLD - s) / GLASS_INVERT_THRESHOLD;
      const a: number = Math.round(0x75 + frac * (0xDE - 0x75));
      const h: string = a.toString(16).toUpperCase().padStart(2, '0');
      return '#' + h + (this.themeDark ? '141A26' : 'FFFFFF');
    }
    if (mode === FLOATING_GLASS_INVERT_SMOOTH) {
      const alpha: number = smoothFloatingGlassTintAlpha(this.themeDark, s, this.cfg.materialQuality === 'soft');
      const h: string = Math.max(0, Math.min(255, Math.round(alpha))).toString(16).toUpperCase().padStart(2, '0');
      return '#' + h + (this.themeDark ? '141A26' : 'FFFFFF');
    }
    if (this.themeDark) {
      const alpha: number = smoothFloatingGlassTintAlpha(true, s, this.cfg.materialQuality === 'soft');
      const h: string = Math.max(0, Math.min(255, Math.round(alpha))).toString(16).toUpperCase().padStart(2, '0');
      return '#' + h + '141A26';
    }
    const frac: number = (100 - s) / (100 - GLASS_INVERT_THRESHOLD);
    const a: number = Math.round(0x18 + frac * (0x42 - 0x18));
    const h: string = a.toString(16).toUpperCase().padStart(2, '0');
    return '#' + h + '0F172A';
  }

  private floatingGlassPreviewFg(mode: FloatingGlassInvertMode): string {
    const s: number = normalizeGlassStrength(this.cfg.dockGlassStrength);
    if (floatingGlassModeInvertAllowed(this.themeDark, s, false, mode)) {
      return '#F8FAFC';
    }
    return this.themeDark ? '#F2F4F8' : '#18191C';
  }

  private floatingGlassPreviewBadge(mode: FloatingGlassInvertMode): string {
    const s: number = normalizeGlassStrength(this.cfg.dockGlassStrength);
    if (s < GLASS_INVERT_THRESHOLD) {
      return '低于 60% · 磨砂锁极性';
    }
    if (mode === FLOATING_GLASS_INVERT_SMOOTH) {
      return '柔焦通透 · 黑白连续平滑';
    }
    if (this.themeDark) {
      return '深色模式 · 暗底稳态光感';
    }
    return '原生自动反色 · 随底色翻黑/白';
  }

  private dockGlowDescOf(strength: number): string {
    const s: number = normalizeGlassStrength(strength);
    const smoothMode: boolean = this.currentFloatingGlassInvertMode() === FLOATING_GLASS_INVERT_SMOOTH;
    if (s >= GLASS_INVERT_THRESHOLD && smoothMode) {
      if (s >= 95) {
        return '极致轻透液态玻璃（当前已启用柔顺防跳变），保留原生折射高光且黑白背景滑动连续平滑无闪跳';
      }
      if (s >= 80) {
        return '推荐均衡档（当前已启用柔顺防跳变），顶栏、底栏与悬浮胶囊呈柔焦通透液态玻璃，黑白划过顺滑不突变';
      }
      return '清透柔焦液态玻璃（当前已启用柔顺防跳变），兼顾通透折射与黑白背景滑动时的平滑过渡与可读性';
    }
    for (let i = 0; i < GLASS_STRENGTH_PRESETS.length; i++) {
      if (GLASS_STRENGTH_PRESETS[i].strength === s) {
        return GLASS_STRENGTH_PRESETS[i].desc;
      }
    }
    if (s >= GLASS_INVERT_THRESHOLD) {
      return '全局超薄通透液态玻璃，顶栏、底栏、悬浮胶囊与播放浮层自动随底色变深并智能反色';
    }
    return '全局增强半透明磨砂底衬并固定高对比前景色，优先保证文字与图标在各类画面下清晰易读';
  }

  private dockPreviewCapsuleBg(strength: number): string {
    const s: number = normalizeGlassStrength(strength);
    if (s >= GLASS_INVERT_THRESHOLD) {
      if (this.currentFloatingGlassInvertMode() === FLOATING_GLASS_INVERT_SMOOTH) {
        const alpha: number = smoothFloatingGlassTintAlpha(this.themeDark, s, this.cfg.materialQuality === 'soft');
        const h: string = Math.max(0, Math.min(255, Math.round(alpha))).toString(16).toUpperCase().padStart(2, '0');
        return '#' + h + (this.themeDark ? '141A26' : 'FFFFFF');
      }
      const frac: number = (100 - s) / (100 - GLASS_INVERT_THRESHOLD);
      const a: number = Math.round(0x28 + frac * (0x4D - 0x28));
      const h: string = a.toString(16).toUpperCase().padStart(2, '0');
      return '#' + h + '0F172A';
    }
    const frac: number = (GLASS_INVERT_THRESHOLD - s) / GLASS_INVERT_THRESHOLD;
    const a: number = Math.round(0x75 + frac * (0xDE - 0x75));
    const h: string = a.toString(16).toUpperCase().padStart(2, '0');
    return '#' + h + (this.themeDark ? '141A26' : 'FFFFFF');
  }

  private dockPreviewOrbBg(strength: number): string {
    const s: number = normalizeGlassStrength(strength);
    if (s >= GLASS_INVERT_THRESHOLD && this.currentFloatingGlassInvertMode() !== FLOATING_GLASS_INVERT_SMOOTH) {
      const frac: number = (100 - s) / (100 - GLASS_INVERT_THRESHOLD);
      const a: number = Math.round(0x2E + frac * (0x54 - 0x2E));
      const h: string = a.toString(16).toUpperCase().padStart(2, '0');
      return '#' + h + 'FFFFFF';
    }
    return this.dockPreviewCapsuleBg(s);
  }

  private dockPreviewBorderColor(strength: number): string {
    const s: number = normalizeGlassStrength(strength);
    if (s >= GLASS_INVERT_THRESHOLD) {
      return '#8CFFFFFF';
    }
    return this.themeDark ? '#40FFFFFF' : '#CCFFFFFF';
  }

  private dockPreviewTabFg(strength: number): string {
    const s: number = normalizeGlassStrength(strength);
    if (s >= GLASS_INVERT_THRESHOLD && this.currentFloatingGlassInvertMode() !== FLOATING_GLASS_INVERT_SMOOTH) {
      return '#F8FAFC';
    }
    return this.themeDark ? '#DCE2EC' : '#18191C';
  }

  private dockPreviewOrbFg(strength: number): string {
    const s: number = normalizeGlassStrength(strength);
    if (s >= GLASS_INVERT_THRESHOLD && this.currentFloatingGlassInvertMode() !== FLOATING_GLASS_INVERT_SMOOTH) {
      return '#18191C';
    }
    return this.themeDark ? '#F2F4F8' : '#18191C';
  }

  private applyPowerSavingVisuals(): void {
    Haptics.confirm();
    this.save((c: AppSettings) => {
      c.topBarMaskStyle = TOP_BAR_MASK_DEFAULT;
      c.topBarGlassMask = false;
      c.topBarGlassMaskMigratedV2 = true;
      c.searchResultImmersive = false;
      c.upSpaceImmersive = false;
      c.playerControlsImmersive = false;
      c.playerPanelImmersive = false;
      c.danmakuComposeImmersive = false;
      c.commentSendImmersive = false;
    });
    Toast.ok('已关闭全部可选高耗光感与顶部栏模糊遮罩（保留基础皮肤）');
  }

  private currentTopMaskMeta(): TopBarMaskStyleMeta {
    return topBarMaskStyleMeta(this.cfg.topBarMaskStyle);
  }

  private topMaskRowSubtitle(): string {
    const meta: TopBarMaskStyleMeta = this.currentTopMaskMeta();
    const base: string = meta.powerTag + ' · ' + meta.desc;
    if (!this.dockGlowActive() && meta.isPowerHeavy) {
      return base + '（当前实色/流畅档仅显示渐变或实栏）';
    }
    return base;
  }

  private currentBottomMaskMeta(): BottomBarMaskStyleMeta {
    return bottomBarMaskStyleMeta(this.cfg.bottomBarMaskStyle);
  }

  private bottomMaskRowSubtitle(): string {
    const meta: BottomBarMaskStyleMeta = this.currentBottomMaskMeta();
    return meta.powerTag + ' · ' + meta.desc;
  }

  private currentPlayerGlassTier(): PlayerGlassTier {
    return normalizePlayerGlassTier(this.cfg.playerGlassTier);
  }

  private playerGlassTierRowSubtitle(): string {
    if (!this.dockGlowActive()) {
      return '当前为经典实色 / 流畅档，切回「沉浸光感」且非流畅档后生效';
    }
    const tier: PlayerGlassTier = this.currentPlayerGlassTier();
    if (tier === PLAYER_GLASS_TIER_CRYSTAL) {
      return '极致纯透反色：高强度零赋色液态玻璃折射 + 浅色信息区实时自动反色（需全局光感 >= 60%）';
    }
    if (tier === PLAYER_GLASS_TIER_BALANCED) {
      return '均衡通透反色：恢复浅色信息区自动反色并减轻薄纱，视频按钮切换轻透薄纱，兼顾通透与可读性';
    }
    return '稳态高对比（默认）：视频按钮保留烟熏暗底防白屏发白，信息区胶囊锁定极性防滚动闪跳；可切换通透反色档位';
  }

  private playerGlassPreviewPanelBg(tier: PlayerGlassTier): string {
    const s: number = normalizeGlassStrength(this.cfg.dockGlassStrength);
    if (s < GLASS_INVERT_THRESHOLD) {
      return this.themeDark ? '#99141A26' : '#A6FFFFFF';
    }
    const alpha: number = playerPanelGlassTintAlpha(this.themeDark, s, this.cfg.materialQuality === 'soft', tier);
    if (alpha < 0) {
      return this.themeDark ? '#14141A26' : '#14FFFFFF';
    }
    const h: string = Math.max(0, Math.min(255, Math.round(alpha))).toString(16).toUpperCase().padStart(2, '0');
    return '#' + h + (this.themeDark ? '141A26' : 'FFFFFF');
  }

  private playerGlassPreviewPanelFg(tier: PlayerGlassTier): string {
    const s: number = normalizeGlassStrength(this.cfg.dockGlassStrength);
    if (playerPanelGlassInvertAllowed(this.themeDark, s, false, tier)) {
      return '#F8FAFC';
    }
    return this.themeDark ? '#F2F4F8' : '#18191C';
  }

  private playerGlassPreviewStageBg(tier: PlayerGlassTier): string {
    const s: number = normalizeGlassStrength(this.cfg.dockGlassStrength);
    const alpha: number = videoStageGlassTintAlpha(s, this.cfg.materialQuality === 'soft', false, false, tier);
    if (alpha < 0) {
      return '#16FFFFFF';
    }
    const h: string = Math.max(0, Math.min(255, Math.round(alpha))).toString(16).toUpperCase().padStart(2, '0');
    return '#' + h + '141A26';
  }

  private playerGlassPreviewStageFg(_tier: PlayerGlassTier): string {
    return '#FFFFFF';
  }

  private playerGlassPreviewPanelBadge(tier: PlayerGlassTier): string {
    const s: number = normalizeGlassStrength(this.cfg.dockGlassStrength);
    if (tier === PLAYER_GLASS_TIER_STABLE) {
      return '信息区 · 稳态锁极性';
    }
    if (this.themeDark) {
      return tier === PLAYER_GLASS_TIER_CRYSTAL ? '信息区 · 轻透暗纱' : '信息区 · 柔透暗纱';
    }
    if (s < GLASS_INVERT_THRESHOLD) {
      return '信息区 · 低于60%不反色';
    }
    return tier === PLAYER_GLASS_TIER_CRYSTAL ? '信息区 · 零赋色反色' : '信息区 · 浅色自动反色';
  }

  private playerGlassPreviewStageBadge(tier: PlayerGlassTier): string {
    const s: number = normalizeGlassStrength(this.cfg.dockGlassStrength);
    if (tier === PLAYER_GLASS_TIER_STABLE) {
      return '画面钮 · 烟熏高对比';
    }
    if (s < GLASS_INVERT_THRESHOLD) {
      return '画面钮 · 低强度磨砂';
    }
    return tier === PLAYER_GLASS_TIER_CRYSTAL ? '画面钮 · 零赋色纯透' : '画面钮 · 轻透薄纱';
  }

  private topMaskPowerFg(tone: 'low' | 'mid' | 'high'): string {
    if (tone === 'low') {
      return this.pal.ok;
    }
    if (tone === 'high') {
      return this.pal.warn;
    }
    return this.pal.dim;
  }

  private topMaskPowerBg(tone: 'low' | 'mid' | 'high'): string {
    if (tone === 'low') {
      return this.themeDark ? '#243DDC97' : '#1A12B76A';
    }
    if (tone === 'high') {
      return this.themeDark ? '#26F5B83D' : '#1EE59500';
    }
    return this.themeDark ? '#26A0A9B8' : '#1A61666D';
  }

  @Builder
  skinPopupBuilder() {
    AnchorPopupOptions({
      options: SKIN_OPTIONS,
      selectedId: this.hdsOn ? 'glass' : 'solid',
      onPick: (id: string) => {
        this.skinPopupOpen = false;
        Mat.invalidate();
        const isGlass: boolean = id === 'glass';
        this.save((c: AppSettings) => {
          c.hdsOn = isGlass;
          if (!isGlass) {
            c.materialQuality = 'smooth';
          } else if (c.materialQuality === 'smooth') {
            c.materialQuality = 'exquisite';
          }
        });
        Toast.ok(isGlass ? '已切换至「沉浸光感 · 液态玻璃」皮肤' : '已切换至「经典实色」省电皮肤');
      }
    })
  }

  @Builder
  playerCtrlPopupBuilder() {
    AnchorPopupOptions({
      options: PLAYER_CTRL_STYLE_OPTIONS,
      selectedId: this.cfg.playerControlsImmersive ? 'glass' : 'dark_blur',
      onPick: (id: string) => {
        this.playerCtrlPopupOpen = false;
        const enableGlass: boolean = id === 'glass';
        this.save((c: AppSettings) => {
          c.playerControlsImmersive = enableGlass;
        });
        if (enableGlass) {
          if (!this.hdsOn || this.cfg.materialQuality === 'smooth') {
            Toast.info('已设为「沉浸光感」按钮（需开启沉浸光感皮肤）');
          } else {
            Toast.info('已切换为「沉浸光感」播放按钮（增加额外功耗）');
          }
        } else {
          Toast.ok('已恢复「原始黑色模糊」播放按钮（默认省电）');
        }
      }
    })
  }

  @Builder
  motionPopupBuilder() {
    AnchorPopupOptions({
      options: MOTION_OPTIONS,
      selectedId: this.cfg.motionMode,
      onPick: (id: string) => {
        this.motionPopupOpen = false;
        const normalized: string = Motion.normalize(id);
        this.save((c: AppSettings) => {
          c.motionMode = normalized;
          c.reduceMotion = normalized === MOTION_CLASSIC;
        });
        Toast.ok(normalized === MOTION_VIVID ? '已切换至「灵动」交互动效' : '已切换至「经典」交互动效');
      }
    })
  }

  @Builder
  pickerSheet() {
    if (this.activeSheet === 'material') {
      OptionSheetContent({
        title: '沉浸光感材质',
        options: MATERIAL_OPTIONS,
        selectedId: this.cfg.materialQuality,
        onPick: (id: string) => {
          Mat.invalidate();
          this.save((c: AppSettings) => {
            c.materialQuality = id;
            c.hdsOn = id !== 'smooth';
          });
          this.sheetOpen = false;
        }
      })
    } else if (this.activeSheet === 'animSpeed') {
      Column({ space: 12 }) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text('动画速度')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
            Text('全站转场、页签滑动与物理弹簧立即按新速率生效')
              .fontSize(11.5)
              .fontColor(this.pal.dim2)
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          Text('重播')
            .id('anim_speed_preview_replay')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accentSoft)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.soft();
              this.replaySpeedPreview();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 实时变速预览舞台（滑轨非线性转场 + 双卡错峰弹簧，点选任一档位即时重播）
        Column({ space: 10 }) {
          Row() {
            Text('实时预览 · ' + Motion.animSpeedLabel(this.cfg.animationSpeed) + ' (' + Motion.animSpeedBadgeText(this.cfg.animationSpeed) + ')')
              .id('anim_speed_preview_label')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
            Blank()
            Text('转场 ' + HeroTransition.playerOpenDuration(this.cfg.animationSpeed) + 'ms · 切页 ' + Motion.swiperDuration(330, this.cfg.animationSpeed) + 'ms')
              .id('anim_speed_preview_metrics')
              .fontSize(11)
              .fontColor(this.pal.dim2)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // 1. 非线性/物理回弹滑轨（同步验证一镜到底 / 页面切入回弹曲线）
          Stack({ alignContent: Alignment.Start }) {
            Row()
              .width('100%')
              .height(8)
              .borderRadius(4)
              .backgroundColor(this.themeDark ? '#24FFFFFF' : '#160F172A')
            Row()
              .width(this.speedPreviewActive ? '100%' : '18%')
              .height(8)
              .borderRadius(4)
              .backgroundColor(this.pal.accent)
              .animation(this.speedPreviewActive
                ? {
                  duration: HeroTransition.playerOpenDuration(this.cfg.animationSpeed),
                  curve: HeroTransition.playerOpenCurveFor(this.cfg.animationSpeed, this.motionMode),
                  expectedFrameRateRange: Motion.highPriorityFrameRate()
                }
                : null)
          }
          .width('100%')
          .height(8)
          .borderRadius(4)
          .clip(true)

          // 2. 双卡错峰弹簧入场预览（同步验证物理弹簧与错峰延时倍率）
          Row({ space: 10 }) {
            ForEach(SPEED_PREVIEW_CARDS, (idx: number) => {
              Row({ space: 8 }) {
                Row()
                  .width(28)
                  .height(28)
                  .borderRadius(Tokens.rSm)
                  .backgroundColor(idx === 0 ? this.pal.accentSoft : (this.themeDark ? '#26FFFFFF' : '#180F172A'))
                Column({ space: 4 }) {
                  Row()
                    .width('78%')
                    .height(6)
                    .borderRadius(3)
                    .backgroundColor(this.themeDark ? '#3DFFFFFF' : '#260F172A')
                  Row()
                    .width('50%')
                    .height(5)
                    .borderRadius(2.5)
                    .backgroundColor(this.themeDark ? '#24FFFFFF' : '#160F172A')
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .layoutWeight(1)
              .padding({ left: 8, right: 8, top: 8, bottom: 8 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
              .border(Mat.cardBorder(this.hdsOn, this.pal))
              .alignItems(VerticalAlign.Center)
              .opacity(this.speedPreviewActive ? 1 : 0.15)
              .scale({
                x: this.speedPreviewActive ? 1 : 0.78,
                y: this.speedPreviewActive ? 1 : 0.78
              })
              .translate({ y: this.speedPreviewActive ? 0 : 18 })
              .animation(this.speedPreviewActive
                ? Motion.flagshipSpring(idx * 90, this.cfg.animationSpeed)
                : null)
            }, (idx: number) => 'sp_card_' + idx)
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(Tokens.rCard)
        .backgroundColor(this.pal.surface2)
        .clip(true)

        Column({ space: 8 }) {
          ForEach(ANIM_SPEED_OPTIONS, (opt: PickOption) => {
            Row({ space: 10 }) {
              Column({ space: 3 }) {
                Row({ space: 6 }) {
                  Text(opt.label)
                    .fontSize(Tokens.fsBody)
                    .fontWeight(Motion.normalizeAnimSpeed(this.cfg.animationSpeed) === opt.id ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(Motion.normalizeAnimSpeed(this.cfg.animationSpeed) === opt.id ? this.pal.accent : this.pal.fg)
                  Text(Motion.animSpeedBadgeText(opt.id))
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Motion.normalizeAnimSpeed(this.cfg.animationSpeed) === opt.id ? this.pal.accent : this.pal.dim)
                    .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Motion.normalizeAnimSpeed(this.cfg.animationSpeed) === opt.id ? this.pal.accentSoft : this.pal.surface)
                }
                .alignItems(VerticalAlign.Center)

                if (opt.desc !== undefined && opt.desc !== '') {
                  Text(opt.desc)
                    .fontSize(11.5)
                    .lineHeight(16)
                    .fontColor(this.pal.dim2)
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (Motion.normalizeAnimSpeed(this.cfg.animationSpeed) === opt.id) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(17)
                  .fontColor([this.pal.accent])
                  .symbolEffect(Motion.bounceEffect(EffectDirection.UP), true)
              }
            }
            .id('anim_speed_opt_' + opt.id)
            .width('100%')
            .padding({ left: 14, right: 14, top: 11, bottom: 11 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(Motion.normalizeAnimSpeed(this.cfg.animationSpeed) === opt.id ? this.pal.accentSoft : this.pal.surface2)
            .border({
              width: Motion.normalizeAnimSpeed(this.cfg.animationSpeed) === opt.id ? 1 : 0,
              color: Motion.normalizeAnimSpeed(this.cfg.animationSpeed) === opt.id ? this.pal.accent : Color.Transparent
            })
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              Haptics.tick();
              const normalized: string = Motion.normalizeAnimSpeed(opt.id);
              this.save((c: AppSettings) => {
                c.animationSpeed = normalized;
              });
              this.replaySpeedPreview();
              Toast.ok('动画速度已切换为「' + Motion.animSpeedLabel(normalized) + '」');
            })
          }, (opt: PickOption) => 'as_' + opt.id)
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    } else if (this.activeSheet === 'anim') {
      OptionSheetContent({
        title: '条目入场动效',
        options: ANIM_OPTIONS,
        selectedId: this.cfg.itemEnterAnim,
        onPick: (id: string) => {
          this.save((c: AppSettings) => { c.itemEnterAnim = id; });
          AppStorage.setOrCreate('homeEnterAnimPreviewTick', Date.now());
          this.sheetOpen = false;
          Toast.info(id === ENTER_ANIM_OFF ? '已关闭条目入场动效' : ('已切换为「' + this.optionLabel(ANIM_OPTIONS, id) + '」条目入场动效'));
        }
      })
    } else if (this.activeSheet === 'topMask') {
      Column({ space: 10 }) {
        Column({ space: 3 }) {
          Text('顶部栏遮罩样式')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
          Text('7 种风格切换即时生效，全站顶栏、播放页信息区与二级页统一适配深浅色及纯黑模式（含零功耗纯色安全区防遮挡）')
            .fontSize(11.5)
            .lineHeight(16)
            .fontColor(this.pal.dim2)
        }
        .width('100%')
        .padding({ left: 4, bottom: 2 })
        .alignItems(HorizontalAlign.Start)

        Scroll() {
          Column({ space: 8 }) {
            ForEach(TOP_BAR_MASK_STYLES, (opt: TopBarMaskStyleMeta) => {
              Row({ space: 10 }) {
                Column({ space: 4 }) {
                  Row({ space: 6 }) {
                    Text(opt.label)
                      .fontSize(Tokens.fsBody)
                      .fontWeight(this.cfg.topBarMaskStyle === opt.id ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(this.cfg.topBarMaskStyle === opt.id ? this.pal.accent : this.pal.fg)
                    Text(opt.powerTag)
                      .fontSize(10.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.topMaskPowerFg(opt.powerTone))
                      .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.topMaskPowerBg(opt.powerTone))
                  }
                  .alignItems(VerticalAlign.Center)

                  Text(opt.desc)
                    .fontSize(11.5)
                    .lineHeight(16)
                    .fontColor(this.pal.dim2)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (this.cfg.topBarMaskStyle === opt.id) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(17)
                    .fontColor([this.pal.accent])
                    .symbolEffect(Motion.bounceEffect(EffectDirection.UP), true)
                }
              }
              .id('top_mask_opt_' + opt.id)
              .width('100%')
              .padding({ left: 14, right: 14, top: 11, bottom: 11 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(this.cfg.topBarMaskStyle === opt.id ? this.pal.accentSoft : this.pal.surface2)
              .border({
                width: this.cfg.topBarMaskStyle === opt.id ? 1 : 0,
                color: this.cfg.topBarMaskStyle === opt.id ? this.pal.accent : Color.Transparent
              })
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => {
                Haptics.tick();
                const picked: TopBarMaskStyle = opt.id;
                this.save((c: AppSettings) => {
                  c.topBarMaskStyle = picked;
                  c.topBarGlassMask = picked !== 'none';
                  c.topBarGlassMaskMigratedV2 = true;
                });
                this.sheetOpen = false;
                Toast.ok('顶部栏遮罩已切换为「' + opt.label + '」');
              })
            }, (opt: TopBarMaskStyleMeta) => 'tbm_' + opt.id + '_' + (this.cfg.topBarMaskStyle === opt.id ? '1' : '0'))
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxHeight: 540 })
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    } else if (this.activeSheet === 'bottomMask') {
      Column({ space: 10 }) {
        Column({ space: 3 }) {
          Text('底部栏与安全区遮罩')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
          Text('为首页/动态/听/我的底部导航栏与迷你音频播控条铺设纯色渐隐或安全区防遮挡背底，全模式零模糊功耗')
            .fontSize(11.5)
            .lineHeight(16)
            .fontColor(this.pal.dim2)
        }
        .width('100%')
        .padding({ left: 4, bottom: 2 })
        .alignItems(HorizontalAlign.Start)

        Column({ space: 8 }) {
          ForEach(BOTTOM_BAR_MASK_STYLES, (opt: BottomBarMaskStyleMeta) => {
            Row({ space: 10 }) {
              Column({ space: 4 }) {
                Row({ space: 6 }) {
                  Text(opt.label)
                    .fontSize(Tokens.fsBody)
                    .fontWeight(this.cfg.bottomBarMaskStyle === opt.id ? FontWeight.Bold : FontWeight.Medium)
                    .fontColor(this.cfg.bottomBarMaskStyle === opt.id ? this.pal.accent : this.pal.fg)
                  Text(opt.powerTag)
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.topMaskPowerFg(opt.powerTone))
                    .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.topMaskPowerBg(opt.powerTone))
                }
                .alignItems(VerticalAlign.Center)

                Text(opt.desc)
                  .fontSize(11.5)
                  .lineHeight(16)
                  .fontColor(this.pal.dim2)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (this.cfg.bottomBarMaskStyle === opt.id) {
                SymbolGlyph($r('sys.symbol.checkmark'))
                  .fontSize(17)
                  .fontColor([this.pal.accent])
                  .symbolEffect(Motion.bounceEffect(EffectDirection.UP), true)
              }
            }
            .id('bottom_mask_opt_' + opt.id)
            .width('100%')
            .padding({ left: 14, right: 14, top: 11, bottom: 11 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.cfg.bottomBarMaskStyle === opt.id ? this.pal.accentSoft : this.pal.surface2)
            .border({
              width: this.cfg.bottomBarMaskStyle === opt.id ? 1 : 0,
              color: this.cfg.bottomBarMaskStyle === opt.id ? this.pal.accent : Color.Transparent
            })
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              Haptics.tick();
              const picked: BottomBarMaskStyle = opt.id;
              this.save((c: AppSettings) => {
                c.bottomBarMaskStyle = picked;
              });
              this.sheetOpen = false;
              Toast.ok('底部栏遮罩已切换为「' + opt.label + '」');
            })
          }, (opt: BottomBarMaskStyleMeta) => 'bbm_' + opt.id + '_' + (this.cfg.bottomBarMaskStyle === opt.id ? '1' : '0'))
        }
        .width('100%')
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    } else if (this.activeSheet === 'glassRegions') {
      SettingsGlassRegionsSheet({
        onToggleRegion: (region: GlassRegion, nextOn: boolean) => {
          this.updateGlassRegion(region, nextOn);
        },
        onSetAllRegions: (nextOn: boolean) => {
          this.setAllGlassRegions(nextOn);
        },
        onEnableGlobalGlass: () => {
          Mat.invalidate();
          this.save((c: AppSettings) => {
            c.hdsOn = true;
            c.materialQuality = 'exquisite';
          });
          Toast.ok('已切换至「沉浸光感 · 液态玻璃」皮肤');
        }
      })
    } else if (this.activeSheet === 'floatingGlassInvert') {
      Scroll() {
        Column({ space: 12 }) {
          Row({ space: 8 }) {
            Column({ space: 2 }) {
              Text('顶栏与底栏光感反色模式')
                .fontSize(Tokens.fsSection)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.fg)
                .maxFontScale(1.15)
              Text('控制顶栏与底栏液态玻璃在黑白背景滑动切换时的过渡策略')
                .fontSize(11.5)
                .lineHeight(16)
                .fontColor(this.pal.dim2)
                .maxFontScale(1.15)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            if (this.currentFloatingGlassInvertMode() !== FLOATING_GLASS_INVERT_DEFAULT) {
              Text('恢复默认')
                .id('floating_glass_invert_reset_btn')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .maxFontScale(1.15)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  Mat.invalidate();
                  this.save((c: AppSettings) => {
                    c.floatingGlassInvertMode = FLOATING_GLASS_INVERT_DEFAULT;
                  });
                  Toast.ok('已恢复「柔顺防跳变」默认模式');
                })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // 黑白强对比接缝实时对照舞台：模拟视频深黑封面与纯白底色交界处顶/底栏划过的过渡表现
          Stack({ alignContent: Alignment.Bottom }) {
            Row() {
              Column({ space: 5 }) {
                Row().width('68%').height(9).borderRadius(4.5).backgroundColor('#38FFFFFF')
                Row().width('46%').height(7).borderRadius(3.5).backgroundColor('#22FFFFFF')
              }
              .layoutWeight(50)
              .height('100%')
              .padding({ left: 12, top: 48 })
              .alignItems(HorizontalAlign.Start)
              .backgroundColor('#090B10')

              Column({ space: 5 }) {
                Row().width('68%').height(9).borderRadius(4.5).backgroundColor('#260F172A')
                Row().width('46%').height(7).borderRadius(3.5).backgroundColor('#180F172A')
              }
              .layoutWeight(50)
              .height('100%')
              .padding({ right: 12, top: 48 })
              .alignItems(HorizontalAlign.End)
              .backgroundColor('#F8FAFC')
            }
            .width('100%')
            .height('100%')

            // 顶部模拟跨黑白接缝的悬浮分段胶囊 + 状态徽标
            Row({ space: 8 }) {
              Row({ space: 4 }) {
                Text('推荐')
                  .fontSize(10)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.pal.accentInk)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accent)
                Text('热门')
                  .fontSize(10)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.floatingGlassPreviewFg(this.currentFloatingGlassInvertMode()))
                  .padding({ left: 5, right: 5, top: 3, bottom: 3 })
                Text('番剧')
                  .fontSize(10)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.floatingGlassPreviewFg(this.currentFloatingGlassInvertMode()))
                  .padding({ left: 4, right: 6, top: 3, bottom: 3 })
              }
              .height(28)
              .padding({ left: 3, right: 3 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.floatingGlassPreviewCapsuleBg(this.currentFloatingGlassInvertMode()))
              .backgroundEffect(Mat.glassPreviewEffect(this.themeDark, this.cfg.dockGlassStrength, this.cfg.materialQuality))
              .border({ width: 0.8, color: '#8CFFFFFF' })
              .alignItems(VerticalAlign.Center)

              Blank()

              Text(this.floatingGlassPreviewBadge(this.currentFloatingGlassInvertMode()))
                .id('floating_glass_invert_preview_badge')
                .fontSize(9.5)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .maxLines(1)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(Tokens.rPill)
                .backgroundColor('#800F172A')
            }
            .width('100%')
            .position({ x: 0, y: 10 })
            .padding({ left: 10, right: 10 })
            .alignItems(VerticalAlign.Center)

            // 底部模拟跨黑白接缝的底栏导航胶囊
            Row() {
              Column({ space: 2 }) {
                SymbolGlyph($r('sys.symbol.house_fill')).fontSize(14).fontColor([this.pal.accent])
                Text('首页').fontSize(9.5).fontWeight(FontWeight.Bold).fontColor(this.pal.accent)
              }
              .layoutWeight(1)
              .height('100%')
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)

              Column({ space: 2 }) {
                SymbolGlyph($r('sys.symbol.bolt')).fontSize(14).fontColor([this.floatingGlassPreviewFg(this.currentFloatingGlassInvertMode())])
                Text('动态').fontSize(9.5).fontWeight(FontWeight.Medium).fontColor(this.floatingGlassPreviewFg(this.currentFloatingGlassInvertMode()))
              }
              .layoutWeight(1)
              .height('100%')
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)

              Column({ space: 2 }) {
                SymbolGlyph($r('sys.symbol.person')).fontSize(14).fontColor([this.floatingGlassPreviewFg(this.currentFloatingGlassInvertMode())])
                Text('我的').fontSize(9.5).fontWeight(FontWeight.Medium).fontColor(this.floatingGlassPreviewFg(this.currentFloatingGlassInvertMode()))
              }
              .layoutWeight(1)
              .height('100%')
              .justifyContent(FlexAlign.Center)
              .alignItems(HorizontalAlign.Center)
            }
            .width(196)
            .height(40)
            .padding({ left: 6, right: 6 })
            .margin({ bottom: 10 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.floatingGlassPreviewCapsuleBg(this.currentFloatingGlassInvertMode()))
            .backgroundEffect(Mat.glassPreviewEffect(this.themeDark, this.cfg.dockGlassStrength, this.cfg.materialQuality))
            .border({ width: 0.8, color: '#8CFFFFFF' })
          }
          .width('100%')
          .height(126)
          .borderRadius(Tokens.rCard)
          .border({ width: 0.5, color: this.pal.line })
          .clip(true)

          if (!this.dockGlowActive()) {
            Row({ space: 10 }) {
              Text('当前为经典实色 / 流畅档，切回「沉浸光感」皮肤后即时生效。')
                .fontSize(11.5)
                .lineHeight(16)
                .fontColor(this.pal.warn)
                .layoutWeight(1)
              Text('立即启用')
                .fontSize(11.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.accentInk)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accent)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  Mat.invalidate();
                  this.save((c: AppSettings) => {
                    c.hdsOn = true;
                    c.materialQuality = 'exquisite';
                  });
                  Toast.ok('已切换至「沉浸光感 · 液态玻璃」皮肤');
                })
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.pal.surface2)
            .alignItems(VerticalAlign.Center)
          } else if (this.currentFloatingGlassInvertMode() === FLOATING_GLASS_INVERT_AUTO && this.cfg.dockGlassStrength < GLASS_INVERT_THRESHOLD) {
            Row({ space: 10 }) {
              Text('当前全局沉浸光感强度为 ' + String(this.cfg.dockGlassStrength) + '%，调至 60% 以上可触发原生自动反色。')
                .fontSize(11.5)
                .lineHeight(16)
                .fontColor(this.pal.warn)
                .layoutWeight(1)
              Text('调至 80%')
                .fontSize(11.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.accentInk)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accent)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  this.commitDockGlassStrength(GLASS_STRENGTH_DEFAULT, true);
                })
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.pal.surface2)
            .alignItems(VerticalAlign.Center)
          }

          Column({ space: 8 }) {
            ForEach(FLOATING_GLASS_INVERT_OPTIONS, (opt: FloatingGlassInvertModeMeta) => {
              Row({ space: 10 }) {
                Column({ space: 3 }) {
                  Row({ space: 6 }) {
                    Text(opt.label)
                      .fontSize(Tokens.fsBody)
                      .fontWeight(this.currentFloatingGlassInvertMode() === opt.id ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(this.currentFloatingGlassInvertMode() === opt.id ? this.pal.accent : this.pal.fg)
                    Text(opt.badge)
                      .fontSize(10.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.currentFloatingGlassInvertMode() === opt.id ? this.pal.accent : this.pal.dim)
                      .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.currentFloatingGlassInvertMode() === opt.id ? this.pal.accentSoft : this.pal.surface)
                  }
                  .alignItems(VerticalAlign.Center)

                  Text(opt.desc)
                    .fontSize(11.5)
                    .lineHeight(16.5)
                    .fontColor(this.pal.dim2)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (this.currentFloatingGlassInvertMode() === opt.id) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(17)
                    .fontColor([this.pal.accent])
                    .symbolEffect(Motion.bounceEffect(EffectDirection.UP), true)
                }
              }
              .id('floating_glass_invert_opt_' + opt.id)
              .width('100%')
              .padding({ left: 14, right: 14, top: 11, bottom: 11 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(this.currentFloatingGlassInvertMode() === opt.id ? this.pal.accentSoft : this.pal.surface2)
              .border({
                width: this.currentFloatingGlassInvertMode() === opt.id ? 1 : 0,
                color: this.currentFloatingGlassInvertMode() === opt.id ? this.pal.accent : Color.Transparent
              })
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .accessibilityText(opt.label + (this.currentFloatingGlassInvertMode() === opt.id ? '，已选中' : ''))
              .onClick(() => {
                Haptics.tick();
                Mat.invalidate();
                const picked: FloatingGlassInvertMode = opt.id;
                this.save((c: AppSettings) => {
                  c.floatingGlassInvertMode = picked;
                });
                Toast.ok('顶底栏光感反色模式已切换为「' + floatingGlassInvertModeLabel(picked) + '」');
              })
            }, (opt: FloatingGlassInvertModeMeta) => 'fgi_' + opt.id)
          }
          .width('100%')

          Text('提示：即时作用于顶栏、底栏导航、平板侧边栏、迷你音频条与全站悬浮胶囊，且与「播放页光感通透与反色档次」相互独立。')
            .fontSize(11)
            .lineHeight(16)
            .fontColor(this.pal.dim2)
            .width('100%')
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 8, bottom: 26 })
      }
      .width('100%')
      .constraintSize({ maxHeight: 580 })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    } else if (this.activeSheet === 'playerGlassTier') {
      Scroll() {
        Column({ space: 12 }) {
          Row({ space: 8 }) {
            Column({ space: 2 }) {
              Text('播放页光感通透与反色档次')
                .fontSize(Tokens.fsSection)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.fg)
                .maxFontScale(1.15)
              Text('调节播放画面控制按钮、竖屏连刷圆钮与信息区悬浮胶囊的通透程度及自动反色策略')
                .fontSize(11.5)
                .lineHeight(16)
                .fontColor(this.pal.dim2)
                .maxFontScale(1.15)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            if (this.currentPlayerGlassTier() !== PLAYER_GLASS_TIER_DEFAULT) {
              Text('恢复默认')
                .id('player_glass_tier_reset_btn')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .maxFontScale(1.15)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  Mat.invalidate();
                  this.save((c: AppSettings) => {
                    c.playerGlassTier = PLAYER_GLASS_TIER_DEFAULT;
                  });
                  Toast.ok('已恢复「稳态高对比」默认档次');
                })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          // 双区实时对照预览舞台：左半模拟播放页信息区悬浮胶囊，右半模拟亮面视频上播放控制圆钮
          Row({ space: 8 }) {
            Stack({ alignContent: Alignment.Bottom }) {
              Column() {
                Row().width('100%').layoutWeight(1)
                  .linearGradient({
                    angle: 135,
                    colors: this.themeDark
                      ? [['#0B1220', 0.0], ['#1E293B', 1.0]]
                      : [['#1E293B', 0.0], ['#334155', 0.65], ['#E2E8F0', 1.0]]
                  })
              }
              .width('100%')
              .height('100%')

              Text(this.playerGlassPreviewPanelBadge(this.currentPlayerGlassTier()))
                .id('player_glass_tier_panel_badge')
                .fontSize(9.5)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .maxLines(1)
                .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                .borderRadius(Tokens.rPill)
                .backgroundColor('#730F172A')
                .position({ x: 8, y: 8 })

              Row({ space: 6 }) {
                Text('简介')
                  .fontSize(10.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.pal.accentInk)
                  .padding({ left: 8, right: 8, top: 3.5, bottom: 3.5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accent)
                Text('评论')
                  .fontSize(10.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.playerGlassPreviewPanelFg(this.currentPlayerGlassTier()))
                  .padding({ left: 4, right: 6, top: 3.5, bottom: 3.5 })
              }
              .height(30)
              .padding({ left: 4, right: 4 })
              .margin({ bottom: 14 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.playerGlassPreviewPanelBg(this.currentPlayerGlassTier()))
              .border({ width: 0.8, color: '#8CFFFFFF' })
              .alignItems(VerticalAlign.Center)
            }
            .layoutWeight(1)
            .height(104)
            .borderRadius(Tokens.rCard)
            .border({ width: 0.5, color: this.pal.line })
            .clip(true)

            Stack({ alignContent: Alignment.Bottom }) {
              Row()
                .width('100%')
                .height('100%')
                .linearGradient({
                  angle: 135,
                  colors: [['#0F172A', 0.0], ['#334155', 0.52], ['#94A3B8', 1.0]]
                })

              Text(this.playerGlassPreviewStageBadge(this.currentPlayerGlassTier()))
                .id('player_glass_tier_stage_badge')
                .fontSize(9.5)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .maxLines(1)
                .padding({ left: 7, right: 7, top: 3, bottom: 3 })
                .borderRadius(Tokens.rPill)
                .backgroundColor('#730F172A')
                .position({ x: 8, y: 8 })

              Row({ space: 10 }) {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.play_fill'))
                    .fontSize(15)
                    .fontColor([this.playerGlassPreviewStageFg(this.currentPlayerGlassTier())])
                }
                .width(34)
                .height(34)
                .borderRadius(17)
                .backgroundColor(this.playerGlassPreviewStageBg(this.currentPlayerGlassTier()))
                .border({ width: 0.8, color: '#99FFFFFF' })

                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.hand_thumbsup_fill'))
                    .fontSize(15)
                    .fontColor([this.playerGlassPreviewStageFg(this.currentPlayerGlassTier())])
                }
                .width(34)
                .height(34)
                .borderRadius(17)
                .backgroundColor(this.playerGlassPreviewStageBg(this.currentPlayerGlassTier()))
                .border({ width: 0.8, color: '#99FFFFFF' })
              }
              .margin({ bottom: 12 })
              .alignItems(VerticalAlign.Center)
            }
            .layoutWeight(1)
            .height(104)
            .borderRadius(Tokens.rCard)
            .border({ width: 0.5, color: this.pal.line })
            .clip(true)
          }
          .width('100%')

          if (!this.dockGlowActive()) {
            Row({ space: 10 }) {
              Text('当前为经典实色 / 流畅档，切回「沉浸光感」皮肤后即时生效。')
                .fontSize(11.5)
                .lineHeight(16)
                .fontColor(this.pal.warn)
                .layoutWeight(1)
              Text('立即启用')
                .fontSize(11.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.accentInk)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accent)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  Mat.invalidate();
                  this.save((c: AppSettings) => {
                    c.hdsOn = true;
                    c.materialQuality = 'exquisite';
                  });
                  Toast.ok('已切换至「沉浸光感 · 液态玻璃」皮肤');
                })
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.pal.surface2)
            .alignItems(VerticalAlign.Center)
          } else if (this.currentPlayerGlassTier() !== PLAYER_GLASS_TIER_STABLE && this.cfg.dockGlassStrength < GLASS_INVERT_THRESHOLD) {
            Row({ space: 10 }) {
              Text('当前全局沉浸光感强度为 ' + String(this.cfg.dockGlassStrength) + '%，调至 60% 以上可触发原生自动反色。')
                .fontSize(11.5)
                .lineHeight(16)
                .fontColor(this.pal.warn)
                .layoutWeight(1)
              Text('调至 80%')
                .fontSize(11.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.accentInk)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accent)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  this.commitDockGlassStrength(GLASS_STRENGTH_DEFAULT, true);
                })
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.pal.surface2)
            .alignItems(VerticalAlign.Center)
          }

          Column({ space: 8 }) {
            ForEach(PLAYER_GLASS_TIER_OPTIONS, (opt: PlayerGlassTierMeta) => {
              Row({ space: 10 }) {
                Column({ space: 3 }) {
                  Row({ space: 6 }) {
                    Text(opt.label)
                      .fontSize(Tokens.fsBody)
                      .fontWeight(this.currentPlayerGlassTier() === opt.id ? FontWeight.Bold : FontWeight.Medium)
                      .fontColor(this.currentPlayerGlassTier() === opt.id ? this.pal.accent : this.pal.fg)
                    Text(opt.badge)
                      .fontSize(10.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.currentPlayerGlassTier() === opt.id ? this.pal.accent : this.pal.dim)
                      .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.currentPlayerGlassTier() === opt.id ? this.pal.accentSoft : this.pal.surface)
                  }
                  .alignItems(VerticalAlign.Center)

                  Text(opt.desc)
                    .fontSize(11.5)
                    .lineHeight(16.5)
                    .fontColor(this.pal.dim2)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (this.currentPlayerGlassTier() === opt.id) {
                  SymbolGlyph($r('sys.symbol.checkmark'))
                    .fontSize(17)
                    .fontColor([this.pal.accent])
                    .symbolEffect(Motion.bounceEffect(EffectDirection.UP), true)
                }
              }
              .id('player_glass_tier_opt_' + opt.id)
              .width('100%')
              .padding({ left: 14, right: 14, top: 11, bottom: 11 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(this.currentPlayerGlassTier() === opt.id ? this.pal.accentSoft : this.pal.surface2)
              .border({
                width: this.currentPlayerGlassTier() === opt.id ? 1 : 0,
                color: this.currentPlayerGlassTier() === opt.id ? this.pal.accent : Color.Transparent
              })
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .accessibilityText(opt.label + (this.currentPlayerGlassTier() === opt.id ? '，已选中' : ''))
              .onClick(() => {
                Haptics.tick();
                Mat.invalidate();
                const picked: PlayerGlassTier = opt.id;
                this.save((c: AppSettings) => {
                  c.playerGlassTier = picked;
                });
                Toast.ok('播放页光感档次已切换为「' + playerGlassTierLabel(picked) + '」');
              })
            }, (opt: PlayerGlassTierMeta) => 'pgt_' + opt.id)
          }
          .width('100%')

          Text('提示：对竖屏连刷互动圆钮即时生效；开启「播放画面控制按钮样式 -> 沉浸光感」或「播放页信息区按钮沉浸光感」后，点播播放页同步按该档次生效。')
            .fontSize(11)
            .lineHeight(16)
            .fontColor(this.pal.dim2)
            .width('100%')
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 8, bottom: 26 })
      }
      .width('100%')
      .constraintSize({ maxHeight: 580 })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    } else {
      Scroll() {
        Column({ space: 14 }) {
          Row() {
            Text('全局沉浸光感强度')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
              .maxFontScale(1.15)
            Blank()
            if (this.dockGlowSlider !== GLASS_STRENGTH_DEFAULT) {
              Text('恢复默认')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .maxFontScale(1.15)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
                .margin({ right: 8 })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  this.commitDockGlassStrength(GLASS_STRENGTH_DEFAULT, true);
                })
            }
            Text(glassStrengthTierLabel(this.dockGlowSlider) + ' · ' + String(this.dockGlowSlider) + '%')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.accent)
              .maxFontScale(1.15)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface2)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Stack({ alignContent: Alignment.Bottom }) {
            Row() {
              Column({ space: 6 }) {
                Row().width('62%').height(10).borderRadius(5).backgroundColor('#38FFFFFF')
                Row().width('42%').height(8).borderRadius(4).backgroundColor('#24FFFFFF')
              }
              .layoutWeight(68)
              .height('100%')
              .padding({ left: 12, top: 52 })
              .alignItems(HorizontalAlign.Start)
              .linearGradient({
                angle: 135,
                colors: [['#0F172A', 0.0], ['#1E293B', 0.55], ['#312E81', 1.0]]
              })

              Column({ space: 6 }) {
                Row().width('66%').height(10).borderRadius(5).backgroundColor('#4D0F172A')
                Row().width('46%').height(8).borderRadius(4).backgroundColor('#280F172A')
              }
              .layoutWeight(32)
              .height('100%')
              .padding({ right: 12, top: 52 })
              .alignItems(HorizontalAlign.End)
              .linearGradient({
                angle: 135,
                colors: [['#DBEAFE', 0.0], ['#FCE7F3', 0.55], ['#FEF3C7', 1.0]]
              })
            }
            .width('100%')
            .height('100%')

            // 模拟顶栏悬浮返回钮 + 顶栏分段胶囊 + 全局反色状态徽标
            Row({ space: 6 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.chevron_left'))
                  .fontSize(12)
                  .maxFontScale(1.1)
                  .fontColor([this.dockPreviewTabFg(this.dockGlowSlider)])
              }
              .width(28)
              .height(28)
              .borderRadius(14)
              .backgroundColor(this.dockPreviewCapsuleBg(this.dockGlowSlider))
              .backgroundEffect(Mat.glassPreviewEffect(this.themeDark, this.dockGlowSlider, this.cfg.materialQuality))
              .border({ width: 1, color: this.dockPreviewBorderColor(this.dockGlowSlider) })

              Row({ space: 4 }) {
                Text('推荐')
                  .fontSize(10)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.pal.accentInk)
                  .maxFontScale(1.1)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accent)
                Text('热门')
                  .fontSize(10)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.dockPreviewTabFg(this.dockGlowSlider))
                  .maxFontScale(1.1)
                  .padding({ left: 5, right: 7, top: 3, bottom: 3 })
              }
              .height(28)
              .padding({ left: 3, right: 3 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.dockPreviewCapsuleBg(this.dockGlowSlider))
              .backgroundEffect(Mat.glassPreviewEffect(this.themeDark, this.dockGlowSlider, this.cfg.materialQuality))
              .border({ width: 1, color: this.dockPreviewBorderColor(this.dockGlowSlider) })
              .alignItems(VerticalAlign.Center)

              Blank()

              Text(this.dockGlowSlider < GLASS_INVERT_THRESHOLD
                ? '固定高对比磨砂'
                : (this.currentFloatingGlassInvertMode() === FLOATING_GLASS_INVERT_SMOOTH ? '柔顺防跳变' : '原生自动反色'))
                .fontSize(10)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFF')
                .maxFontScale(1.1)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(Tokens.rPill)
                .backgroundColor('#730F172A')
            }
            .width('100%')
            .position({ x: 0, y: 10 })
            .padding({ left: 10, right: 10 })
            .alignItems(VerticalAlign.Center)

            Row({ space: 8 }) {
              Row() {
                Column({ space: 2 }) {
                  SymbolGlyph($r('sys.symbol.house_fill')).fontSize(15).maxFontScale(1.1).fontColor([this.pal.accent])
                  Text('首页').fontSize(9.5).maxFontScale(1.1).fontWeight(FontWeight.Bold).fontColor(this.pal.accent)
                }
                .layoutWeight(1)
                .height('100%')
                .borderRadius(Tokens.rPill)
                .backgroundColor(shouldShowDockActiveBg(true, this.cfg.dockActiveBg) ? this.pal.accentSoft : Color.Transparent)
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Center)

                Column({ space: 2 }) {
                  Stack({ alignContent: Alignment.TopEnd }) {
                    SymbolGlyph($r('sys.symbol.bolt')).fontSize(15).maxFontScale(1.1).fontColor([this.dockPreviewTabFg(this.dockGlowSlider)])
                    DockDynamicPreviewBadge({ mode: this.cfg.dockDynamicBadgeMode })
                  }
                  .clip(false)
                  Text('动态').fontSize(9.5).maxFontScale(1.1).fontWeight(FontWeight.Medium).fontColor(this.dockPreviewTabFg(this.dockGlowSlider))
                }
                .layoutWeight(1)
                .height('100%')
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Center)

                Column({ space: 2 }) {
                  SymbolGlyph($r('sys.symbol.person')).fontSize(15).maxFontScale(1.1).fontColor([this.dockPreviewTabFg(this.dockGlowSlider)])
                  Text('我的').fontSize(9.5).maxFontScale(1.1).fontWeight(FontWeight.Medium).fontColor(this.dockPreviewTabFg(this.dockGlowSlider))
                }
                .layoutWeight(1)
                .height('100%')
                .justifyContent(FlexAlign.Center)
                .alignItems(HorizontalAlign.Center)
              }
              .width(196)
              .height(44)
              .padding({ left: 4, right: 4, top: 3, bottom: 3 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.dockPreviewCapsuleBg(this.dockGlowSlider))
              .backgroundEffect(Mat.glassPreviewEffect(this.themeDark, this.dockGlowSlider, this.cfg.materialQuality))
              .border({ width: 1, color: this.dockPreviewBorderColor(this.dockGlowSlider) })

              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.magnifyingglass'))
                  .fontSize(16)
                  .maxFontScale(1.1)
                  .fontColor([this.dockPreviewOrbFg(this.dockGlowSlider)])
              }
              .width(44)
              .height(44)
              .borderRadius(22)
              .backgroundColor(this.dockPreviewOrbBg(this.dockGlowSlider))
              .backgroundEffect(Mat.glassPreviewEffect(this.themeDark, this.dockGlowSlider, this.cfg.materialQuality))
              .border({ width: 1, color: this.dockPreviewBorderColor(this.dockGlowSlider) })
            }
            .margin({ bottom: 12 })
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .height(142)
          .borderRadius(Tokens.rCard)
          .border({ width: 0.5, color: this.pal.line })
          .clip(true)

          Text(this.dockGlowDescOf(this.dockGlowSlider))
            .fontSize(11.5)
            .lineHeight(17)
            .fontColor(this.pal.dim)
            .maxFontScale(1.15)
            .width('100%')

          if (!this.dockGlowActive()) {
            Row({ space: 10 }) {
              Text('当前为经典实色 / 流畅档，切换为「沉浸光感」皮肤后即时生效。')
                .fontSize(11.5)
                .lineHeight(16)
                .fontColor(this.pal.warn)
                .maxFontScale(1.15)
                .layoutWeight(1)
              Text('立即启用')
                .fontSize(11.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.accentInk)
                .maxFontScale(1.15)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accent)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  Mat.invalidate();
                  this.save((c: AppSettings) => {
                    c.hdsOn = true;
                    c.materialQuality = 'exquisite';
                  });
                  Toast.ok('已切换至「沉浸光感 · 液态玻璃」皮肤');
                })
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.pal.surface2)
            .alignItems(VerticalAlign.Center)
          }

          Column({ space: 6 }) {
            Row({ space: 8 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.minus')).fontSize(15).maxFontScale(1.1).fontColor([this.pal.fg])
              }
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor(this.pal.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tick();
                const nextVal: number = Math.max(GLASS_STRENGTH_MIN, this.dockGlowSlider - 5);
                this.commitDockGlassStrength(nextVal, false);
              })

              Slider({
                value: this.dockGlowSlider,
                min: GLASS_STRENGTH_MIN,
                max: GLASS_STRENGTH_MAX,
                step: 5,
                style: SliderStyle.OutSet
              })
                .layoutWeight(1)
                .selectedColor(this.pal.accent)
                .blockColor('#FFFFFF')
                .trackColor(this.pal.surface3)
                .onChange((v: number, mode: SliderChangeMode) => {
                  const snapped: number = Math.max(
                    GLASS_STRENGTH_MIN,
                    Math.min(GLASS_STRENGTH_MAX, Math.round(v / 5) * 5)
                  );
                  this.dockGlowSlider = snapped;
                  if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                    this.dockGlowSliding = true;
                    if (mode === SliderChangeMode.Moving) {
                      AppStorage.setOrCreate('dockGlassStrength', snapped);
                    }
                  } else if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                    this.dockGlowSliding = false;
                    Haptics.tick();
                    this.commitDockGlassStrength(snapped, false);
                  }
                })

              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.plus')).fontSize(15).maxFontScale(1.1).fontColor([this.pal.fg])
              }
              .width(34)
              .height(34)
              .borderRadius(17)
              .backgroundColor(this.pal.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tick();
                const nextVal: number = Math.min(GLASS_STRENGTH_MAX, this.dockGlowSlider + 5);
                this.commitDockGlassStrength(nextVal, false);
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row() {
              Text('0% 磨砂').fontSize(11).fontColor(this.pal.dim2).maxFontScale(1.1)
              Blank()
              Text(this.currentFloatingGlassInvertMode() === FLOATING_GLASS_INVERT_SMOOTH
                ? '60% 高通透柔焦'
                : '60% 开启自动反色')
                .fontSize(11)
                .fontColor(this.dockGlowSlider >= GLASS_INVERT_THRESHOLD ? this.pal.accent : this.pal.dim2)
                .maxFontScale(1.1)
              Blank()
              Text('100% 极致').fontSize(11).fontColor(this.pal.dim2).maxFontScale(1.1)
            }
            .width('100%')
            .padding({ left: 42, right: 42 })
          }
          .width('100%')

          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(GLASS_STRENGTH_PRESETS, (p: GlassStrengthPreset) => {
              Text(p.label + ' ' + p.shortLabel)
                .fontSize(Tokens.fsCaption)
                .maxFontScale(1.15)
                .fontWeight(this.dockGlowSlider === p.strength ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.glowPresetChipFg(this.dockGlowSlider === p.strength))
                .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                .margin({ right: 8, bottom: 8 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.glowPresetChipBg(this.dockGlowSlider === p.strength))
                .animation(Motion.flagshipSnappy(0, this.animationSpeed))
                .accessibilityText(p.label + (this.dockGlowSlider === p.strength ? '，已选中' : ''))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  Haptics.tick();
                  this.commitDockGlassStrength(p.strength, false);
                })
            }, (p: GlassStrengthPreset) => 'adv_dg_' + p.shortLabel)
          }
          .width('100%')
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 8, bottom: 26 })
      }
      .width('100%')
      .constraintSize({ maxHeight: 580 })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '高级视觉与光感',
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

            // 顶部功耗说明与一键省电快捷卡
            Row({ space: 12 }) {
              VividSpinIcon({
                symbol: $r('sys.symbol.battery_bolt'),
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_power', 0),
                glyphSize: 22,
                slotSize: 24
              })

              Column({ space: 4 }) {
                Text('功耗与渲染说明')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.pal.fg)
                Text('本页集中管理实时液态玻璃折射、顶部栏遮罩与高帧动效等影响功耗的视觉特性，当前已开 ' +
                  countPowerVisualSwitches(this.cfg) + ' / 7 项高耗模糊与光感。')
                  .fontSize(11.5)
                  .lineHeight(16.5)
                  .fontColor(this.pal.dim2)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              if (countPowerVisualSwitches(this.cfg) > 0) {
                Text('一键省电')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.pal.accentInk)
                  .padding({ left: 11, right: 11, top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accent)
                  .flexShrink(0)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    this.applyPowerSavingVisuals();
                  })
              } else {
                Text('省电推荐')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accent)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accentSoft)
                  .flexShrink(0)
              }
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .alignItems(VerticalAlign.Center)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('av_c_power', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('av_c_power')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('av_c_power', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('av_c_power', n); })

            // 1. 皮肤与光感基础
            SettingsGroupTitle({
              label: '皮肤与光感档位',
              entered: this.entered,
              distanceVp: this.cardDist('av_g_skin', 40)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('av_g_skin', n); })

            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.rectangle_stack'),
                title: '视觉皮肤',
                subtitle: '沉浸光感（液态玻璃实时折射） / 经典实色（极致省电）',
                valueText: this.hdsOn ? '沉浸光感' : '经典实色',
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_skin', 80),
                onTap: () => { this.skinPopupOpen = true; }
              })
                .bindPopup(
                  this.skinPopupOpen,
                  Mat.popupOpts(
                    this.hdsOn,
                    () => { this.skinPopupBuilder(); },
                    Placement.BottomRight,
                    { x: -12, y: 2 },
                    (visible: boolean) => { this.skinPopupOpen = visible; },
                    18,
                    Motion.popupMenuTransition(this.motionMode, true, this.animationSpeed)
                  )
                )
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.paintbrush'),
                title: '沉浸光感材质',
                subtitle: '精美（高饱和折射） / 轻柔 / 流畅（关闭实时 GPU 模糊）',
                valueText: this.optionLabel(MATERIAL_OPTIONS, this.cfg.materialQuality),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_skin', 80),
                onTap: () => { this.openSheet('material'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.sun_max'),
                title: '全局沉浸光感强度',
                subtitle: '统一调节顶栏、底栏、悬浮胶囊、播放浮层与弹窗液态玻璃通透度及光感强度',
                valueText: this.dockGlowActive()
                  ? glassStrengthSummary(this.cfg.dockGlassStrength)
                  : '实色模式未启用',
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_skin', 80),
                onTap: () => { this.openSheet('dockGlass'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.circle_lefthalf_inset_filled'),
                title: '顶栏与底栏光感反色模式',
                subtitle: this.floatingGlassInvertRowSubtitle(),
                valueText: this.dockGlowActive()
                  ? floatingGlassInvertModeShortLabel(this.cfg.floatingGlassInvertMode)
                  : '实色模式未启用',
                showArrow: true,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_skin', 80),
                onTap: () => { this.openSheet('floatingGlassInvert'); }
              })
                .id('settings_av_floating_glass_invert_row')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.square_grid_2x2'),
                title: '沉浸光感分区域控制',
                subtitle: summarizeGlassRegionsSubtitle(this.currentGlassRegionFlags(), this.dockGlowActive()),
                valueText: summarizeGlassRegionsValue(this.currentGlassRegionFlags(), this.dockGlowActive()),
                showArrow: true,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_skin', 80),
                onTap: () => { this.openSheet('glassRegions'); }
              })
                .id('settings_av_glass_regions_row')
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.sun_max'),
                title: '评论区触摸光圈',
                subtitle: this.dockGlowActive() && this.cfg.glassCommentOn
                  ? '在评论或楼中楼抽屉中按住时，指尖会出现白色光晕'
                  : '需开启沉浸光感和分区域中的「评论区与楼中楼」',
                isOn: this.cfg.commentTouchLight,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_skin', 80),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.commentTouchLight = v; });
                }
              })
                .id('settings_av_comment_touch_light_toggle')
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'skin' || this.highlightAnchor === 'glass_regions' || this.highlightAnchor === 'floating_glass_invert', this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('av_c_skin', 80), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('av_c_skin')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('av_c_skin', 80), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('av_c_skin', n);
              this.recordAnchor('skin', n);
              this.recordAnchor('glass_regions', n);
              this.recordAnchor('floating_glass_invert', n);
            })

            // 2. 全局与二级界面羽化模糊（功耗相关）
            SettingsGroupTitle({
              label: '顶栏与二级界面羽化模糊',
              entered: this.entered,
              distanceVp: this.cardDist('av_g_blur', 220)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('av_g_blur', n); })

            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.rectangle_stack'),
                title: '顶部栏遮罩样式',
                subtitle: this.topMaskRowSubtitle(),
                valueText: this.currentTopMaskMeta().shortLabel,
                showArrow: true,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_blur', 260),
                onTap: () => { this.openSheet('topMask'); }
              })
                .id('settings_av_top_mask_row')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.align_bottom'),
                title: '底部栏与安全区遮罩',
                subtitle: this.bottomMaskRowSubtitle(),
                valueText: this.currentBottomMaskMeta().shortLabel,
                showArrow: true,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_blur', 260),
                onTap: () => { this.openSheet('bottomMask'); }
              })
                .id('settings_av_bottom_mask_row')
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.magnifyingglass'),
                title: '搜索结果页沉浸效果',
                subtitle: '在搜索后的二级结果页顶部栏目叠加增强羽化玻璃沉浸层（默认关闭，开启可能增加一定功耗）',
                isOn: this.cfg.searchResultImmersive,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_blur', 260),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.searchResultImmersive = v; });
                  Toast.info(v ? '已开启搜索结果页沉浸效果（可能增加一定功耗）' : '已关闭搜索结果页沉浸效果');
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.person_fill'),
                title: '用户主页与账号主页光感效果',
                subtitle: !this.dockGlowActive()
                  ? '当前为经典实色皮肤，切回「沉浸光感」且非流畅档后生效（其强度与全局统一）'
                  : '页内分类与筛选按钮应用光感材质，下滑吸顶时四项分类栏启用实时反射光感并叠加顶部羽化模糊，其强度与全局统一（默认关闭，开启增加渲染功耗）',
                isOn: this.cfg.upSpaceImmersive,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_blur', 260),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.upSpaceImmersive = v; });
                  if (v) {
                    if (!this.dockGlowActive()) {
                      Toast.info('已开启主页光感效果（需切换沉浸光感皮肤生效）');
                    } else {
                      Toast.info('已开启主页光感效果（强度与全局统一）');
                    }
                  } else {
                    Toast.ok('已关闭主页光感效果');
                  }
                }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'blur', this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('av_c_blur', 260), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('av_c_blur')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('av_c_blur', 260), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('av_c_blur', n);
              this.recordAnchor('blur', n);
            })

            // 3. 播放界面沉浸光感（功耗相关）
            SettingsGroupTitle({
              label: '播放界面光感（功耗相关）',
              entered: this.entered,
              distanceVp: this.cardDist('av_g_player', 380)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('av_g_player', n); })

            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.play_circle_fill'),
                title: '播放画面控制按钮样式',
                subtitle: !this.dockGlowActive()
                  ? '当前为经典实色皮肤，切回「沉浸光感」皮肤后实时光感按钮生效'
                  : '原始黑色模糊（默认省电） / 沉浸光感按钮（播放页与竖屏连刷画面按钮升级为实时折射光感，增加额外功耗）',
                valueText: this.cfg.playerControlsImmersive ? '沉浸光感' : '原始黑色模糊',
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_player', 420),
                onTap: () => { this.playerCtrlPopupOpen = true; }
              })
                .bindPopup(
                  this.playerCtrlPopupOpen,
                  Mat.popupOpts(
                    this.hdsOn,
                    () => { this.playerCtrlPopupBuilder(); },
                    Placement.BottomRight,
                    { x: -12, y: 2 },
                    (visible: boolean) => { this.playerCtrlPopupOpen = visible; },
                    18,
                    Motion.popupMenuTransition(this.motionMode, true, this.animationSpeed)
                  )
                )
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.sun_max'),
                title: '播放页信息区按钮沉浸光感',
                subtitle: !this.dockGlowActive()
                  ? '当前为经典实色皮肤，需切回「沉浸光感」且非流畅档生效'
                  : '为播放页标签栏、评论筛选区与右下发布按钮适配一级界面同款实时折射光感（默认关闭，开启即认可额外渲染功耗增加）',
                isOn: this.cfg.playerPanelImmersive,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_player', 420),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.playerPanelImmersive = v; });
                  if (v) {
                    if (!this.dockGlowActive()) {
                      Toast.info('已开启播放页信息区沉浸光感（需视觉皮肤为「沉浸光感」且非流畅档生效，将增加额外功耗）');
                    } else {
                      Toast.info('已开启播放页信息区沉浸光感（将增加额外渲染功耗）');
                    }
                  } else {
                    Toast.ok('已关闭播放页信息区沉浸光感');
                  }
                }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.circle_lefthalf_inset_filled'),
                title: '播放页光感通透与反色档次',
                subtitle: this.playerGlassTierRowSubtitle(),
                valueText: this.dockGlowActive()
                  ? playerGlassTierShortLabel(this.cfg.playerGlassTier)
                  : '实色模式未启用',
                showArrow: true,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_player', 420),
                onTap: () => { this.openSheet('playerGlassTier'); }
              })
                .id('settings_av_player_glass_tier_row')
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.message_fill'),
                title: '发弹幕界面玻璃材质',
                subtitle: !this.dockGlowActive()
                  ? '当前为经典实色皮肤，切回「沉浸光感」且非流畅档后生效（强度与全局光感统一）'
                  : '为视频与直播发弹幕界面（含竖屏连刷弹幕面板）适配通透液态玻璃材质与文字可读性增强，强度与全局光感统一（默认关闭，开启增加渲染功耗）',
                isOn: this.cfg.danmakuComposeImmersive,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_player', 420),
                onChanged: (v: boolean) => {
                  Mat.invalidate();
                  this.save((c: AppSettings) => { c.danmakuComposeImmersive = v; });
                  if (v) {
                    if (!this.dockGlowActive()) {
                      Toast.info('已开启发弹幕界面玻璃材质（需切换沉浸光感皮肤且非流畅档生效）');
                    } else {
                      Toast.info('已开启发弹幕界面玻璃材质（强度与全局统一）');
                    }
                  } else {
                    Toast.ok('已关闭发弹幕界面玻璃材质');
                  }
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.paperplane_fill'),
                title: '评论区发送按钮沉浸光感',
                subtitle: commentSendImmersiveSubtitle(this.dockGlowActive(), this.cfg.glassCommentOn),
                isOn: this.cfg.commentSendImmersive,
                showNewBadge: isSettingNewBadgeActive('comment_send_immersive', AppCtx.appVersion()),
                newBadgeId: 'settings_new_badge_av_comment_send_immersive',
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_player', 420),
                onChanged: (v: boolean) => {
                  Mat.invalidate();
                  this.save((c: AppSettings) => { c.commentSendImmersive = v; });
                  const msg: string = commentSendImmersiveToast(v, this.dockGlowActive(), this.cfg.glassCommentOn);
                  if (v) {
                    Toast.info(msg);
                  } else {
                    Toast.ok(msg);
                  }
                }
              })
                .id('settings_av_comment_send_immersive_toggle')
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'player_glass', this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('av_c_player', 420), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('av_c_player')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('av_c_player', 420), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('av_c_player', n);
              this.recordAnchor('player_glass', n);
            })

            // 4. 动效与转场（功耗相关）
            SettingsGroupTitle({
              label: '动效与转场',
              entered: this.entered,
              distanceVp: this.cardDist('av_g_motion', 520)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('av_g_motion', n); })

            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.wand_and_stars'),
                title: '交互动效',
                subtitle: '灵动（瀑布绽放/180°旋正/顶栏横扫） / 经典（更省电克制）',
                valueText: this.optionLabel(MOTION_OPTIONS, this.cfg.motionMode),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_motion', 560),
                onTap: () => { this.motionPopupOpen = true; }
              })
                .bindPopup(
                  this.motionPopupOpen,
                  Mat.popupOpts(
                    this.hdsOn,
                    () => { this.motionPopupBuilder(); },
                    Placement.BottomRight,
                    { x: -12, y: 2 },
                    (visible: boolean) => { this.motionPopupOpen = visible; },
                    18,
                    Motion.popupMenuTransition(this.motionMode, true, this.animationSpeed)
                  )
                )
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.slider_horizontal_2'),
                title: '动画速度',
                subtitle: '统一调节一镜到底、全屏切屏、页签滑动与物理弹簧的变速节奏（优雅 / 均衡 / 快速）',
                valueText: Motion.animSpeedLabel(this.cfg.animationSpeed),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_motion', 560),
                onTap: () => { this.openSheet('animSpeed'); }
              })
                .id('settings_av_anim_speed_row')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.bolt_fill'),
                title: '条目入场动效',
                subtitle: '首页卡片加载入场动画（缩放展开 / 微亮落位 / 上浮 / 关闭）',
                valueText: this.optionLabel(ANIM_OPTIONS, this.cfg.itemEnterAnim),
                showArrow: false,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_motion', 560),
                onTap: () => { this.openSheet('anim'); }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
                title: '一镜到底转场',
                subtitle: '视频卡片进播放页、搜索页弹出展开与查看大图平滑归位（涉及实时离屏快照，关闭则使用默认转场）',
                isOn: this.cfg.longTakeTransitionOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_motion', 560),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.longTakeTransitionOn = v; });
                  Toast.ok(v ? '已开启一镜到底转场' : '已关闭一镜到底，恢复默认转场');
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.rectangle_portrait_on_rectangle_portrait'),
                title: '竖屏视频封面展开过渡',
                subtitle: storyCardHeroStatusSubtitle(this.cfg.longTakeTransitionOn, this.cfg.storyCardHeroTransition),
                isOn: this.cfg.storyCardHeroTransition,
                disabled: !this.cfg.longTakeTransitionOn,
                entered: this.entered,
                cardDelay: this.cardDelayOf('av_c_motion', 560),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.storyCardHeroTransition = v; });
                  Toast.ok(storyCardHeroToggleToast(this.cfg.longTakeTransitionOn, v));
                }
              })
                .id('settings_av_story_card_hero_row')
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'motion', this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('av_c_motion', 560), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('av_c_motion')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('av_c_motion', 560), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('av_c_motion', n);
              this.recordAnchor('motion', n);
            })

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

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.sheetOpen, this.pickerSheet(), Mat.sheetOpts(this.hdsOn && this.cfg.glassSheetOn, SheetSize.FIT_CONTENT, () => {
            this.dockGlowSliding = false;
            if (this.activeSheet === 'dockGlass' && this.dockGlowSlider !== this.cfg.dockGlassStrength) {
              this.commitDockGlassStrength(this.dockGlowSlider, false);
            }
            this.sheetOpen = false;
          }, false, true, false, this.cfg.dockGlassStrength, this.pal, GLASS_REGION_SHEET))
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
