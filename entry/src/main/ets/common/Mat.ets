import uiMaterial from '@ohos.arkui.uiMaterial';
import { hdsMaterial } from '@kit.UIDesignKit';
import { BREAKPOINT_SM_END } from './Adaptive';
import {
  darkFloatingGlassTintAlpha,
  FLOATING_GLASS_INVERT_AUTO,
  FLOATING_GLASS_INVERT_DEFAULT,
  FLOATING_GLASS_INVERT_OPTIONS,
  FLOATING_GLASS_INVERT_SMOOTH,
  FloatingGlassInvertMode,
  FloatingGlassInvertModeMeta,
  floatingGlassInvertAllowed,
  floatingGlassInvertModeLabel,
  floatingGlassInvertModeMeta,
  floatingGlassInvertModeShortLabel,
  floatingGlassModeInvertAllowed,
  floatingGlassUsesThinDiffusion,
  GLASS_INVERT_THRESHOLD,
  GLASS_STRENGTH_DEFAULT,
  GLASS_STRENGTH_MAX,
  GLASS_STRENGTH_MIN,
  immersiveMaterialLightEffectAllowed,
  normalizeFloatingGlassInvertMode,
  normalizePlayerGlassTier,
  PLAYER_GLASS_TIER_BALANCED,
  PLAYER_GLASS_TIER_CRYSTAL,
  PLAYER_GLASS_TIER_DEFAULT,
  PLAYER_GLASS_TIER_OPTIONS,
  PLAYER_GLASS_TIER_STABLE,
  PlayerGlassTier,
  PlayerGlassTierMeta,
  playerGlassTierLabel,
  playerGlassTierMeta,
  playerGlassTierShortLabel,
  playerPanelGlassInvertAllowed,
  playerPanelGlassTintAlpha,
  playerPanelGlassUsesStablePolarity,
  resolveImmersiveLightEffectColor,
  smoothFloatingGlassTintAlpha,
  stableFloatingGlassTintAlpha,
  videoMinimalSymbolShadowSpec,
  videoStageBlurTintAlpha,
  videoStageGlassInvertAllowed,
  videoStageGlassTintAlpha,
  VideoSymbolShadowSpec
} from './GlassPolicy';
import {
  GLASS_COMMENT_ON_DEFAULT,
  GLASS_DOCK_ON_DEFAULT,
  GLASS_REGION_COMMENT,
  GLASS_REGION_COUNT,
  GLASS_REGION_DOCK,
  GLASS_REGION_OPTIONS,
  GLASS_REGION_SHEET,
  GLASS_REGION_STORY_RAIL,
  GLASS_REGION_TOP_BAR,
  GLASS_SHEET_ON_DEFAULT,
  GLASS_STORY_RAIL_ON_DEFAULT,
  GLASS_TOP_BAR_ON_DEFAULT,
  GlassRegion,
  GlassRegionFlags,
  GlassRegionMeta,
  countDisabledGlassRegions,
  countEnabledGlassRegions,
  defaultGlassRegionFlags,
  glassRegionMeta,
  glassRegionToggleToast,
  glassRegionsSignature,
  isGlassRegionEnabledInFlags,
  normalizeGlassRegionFlag,
  resolveRegionGlassActive,
  summarizeGlassRegionsSubtitle,
  summarizeGlassRegionsValue,
  useCommentTouchLight
} from './GlassRegionPolicy';
import { StorageKeys } from './StorageKeys';
import { ThemePalette, Tokens } from './Tokens';

export {
  GLASS_COMMENT_ON_DEFAULT,
  GLASS_DOCK_ON_DEFAULT,
  GLASS_REGION_COMMENT,
  GLASS_REGION_COUNT,
  GLASS_REGION_DOCK,
  GLASS_REGION_OPTIONS,
  GLASS_REGION_SHEET,
  GLASS_REGION_STORY_RAIL,
  GLASS_REGION_TOP_BAR,
  GLASS_SHEET_ON_DEFAULT,
  GLASS_STORY_RAIL_ON_DEFAULT,
  GLASS_TOP_BAR_ON_DEFAULT,
  GlassRegion,
  GlassRegionFlags,
  GlassRegionMeta,
  countDisabledGlassRegions,
  countEnabledGlassRegions,
  defaultGlassRegionFlags,
  glassRegionMeta,
  glassRegionToggleToast,
  glassRegionsSignature,
  isGlassRegionEnabledInFlags,
  normalizeGlassRegionFlag,
  resolveRegionGlassActive,
  summarizeGlassRegionsSubtitle,
  summarizeGlassRegionsValue
} from './GlassRegionPolicy';

export {
  darkFloatingGlassTintAlpha,
  FLOATING_GLASS_INVERT_AUTO,
  FLOATING_GLASS_INVERT_DEFAULT,
  FLOATING_GLASS_INVERT_OPTIONS,
  FLOATING_GLASS_INVERT_SMOOTH,
  FloatingGlassInvertMode,
  FloatingGlassInvertModeMeta,
  floatingGlassInvertAllowed,
  floatingGlassInvertModeLabel,
  floatingGlassInvertModeMeta,
  floatingGlassInvertModeShortLabel,
  floatingGlassModeInvertAllowed,
  floatingGlassUsesThinDiffusion,
  GLASS_INVERT_THRESHOLD,
  GLASS_STRENGTH_DEFAULT,
  GLASS_STRENGTH_MAX,
  GLASS_STRENGTH_MIN,
  immersiveMaterialLightEffectAllowed,
  normalizeFloatingGlassInvertMode,
  normalizePlayerGlassTier,
  PLAYER_GLASS_TIER_BALANCED,
  PLAYER_GLASS_TIER_CRYSTAL,
  PLAYER_GLASS_TIER_DEFAULT,
  PLAYER_GLASS_TIER_OPTIONS,
  PLAYER_GLASS_TIER_STABLE,
  PlayerGlassTier,
  PlayerGlassTierMeta,
  playerGlassTierLabel,
  playerGlassTierMeta,
  playerGlassTierShortLabel,
  playerPanelGlassInvertAllowed,
  playerPanelGlassTintAlpha,
  playerPanelGlassUsesStablePolarity,
  resolveImmersiveLightEffectColor,
  smoothFloatingGlassTintAlpha,
  stableFloatingGlassTintAlpha,
  videoMinimalSymbolShadowSpec,
  videoStageBlurTintAlpha,
  videoStageGlassInvertAllowed,
  videoStageGlassTintAlpha,
  VideoSymbolShadowSpec
} from './GlassPolicy';

export const DOCK_GLASS_STRENGTH_MIN: number = GLASS_STRENGTH_MIN;
export const DOCK_GLASS_STRENGTH_MAX: number = GLASS_STRENGTH_MAX;
export const DOCK_GLASS_STRENGTH_DEFAULT: number = GLASS_STRENGTH_DEFAULT;
export const DOCK_GLASS_INVERT_THRESHOLD: number = GLASS_INVERT_THRESHOLD;

export interface GlassStrengthPreset {
  strength: number;
  label: string;
  shortLabel: string;
  desc: string;
}

export type DockGlassPreset = GlassStrengthPreset;

export const GLASS_STRENGTH_PRESETS: GlassStrengthPreset[] = [
  { strength: 0, label: '磨砂清晰', shortLabel: '0%', desc: '全局厚磨砂固定高对比，弱化透底折射，文字图标最醒目' },
  { strength: 25, label: '高对比', shortLabel: '25%', desc: '全局柔和半透底衬 + 固定前景色，兼顾质感与防误反色' },
  { strength: 50, label: '柔和均衡', shortLabel: '50%', desc: '全局轻柔通透与稳定高对比并存，日常浏览舒适耐看' },
  { strength: 80, label: '晶透光感', shortLabel: '80%', desc: '推荐默认：全局超薄液态玻璃 + 随底色自动变深与反色' },
  { strength: 100, label: '极致通透', shortLabel: '100%', desc: '全局零赋色纯原生液态玻璃折射，还原最强沉浸光感' }
];

export const DOCK_GLASS_PRESETS: DockGlassPreset[] = GLASS_STRENGTH_PRESETS;

export function normalizeGlassStrength(raw: number): number {
  if (!Number.isFinite(raw)) {
    return GLASS_STRENGTH_DEFAULT;
  }
  const clamped: number = Math.max(GLASS_STRENGTH_MIN, Math.min(GLASS_STRENGTH_MAX, raw));
  return Math.round(clamped);
}

export function normalizeDockGlassStrength(raw: number): number {
  return normalizeGlassStrength(raw);
}

export function glassStrengthTierLabel(raw: number): string {
  const s: number = normalizeGlassStrength(raw);
  for (let i = 0; i < GLASS_STRENGTH_PRESETS.length; i++) {
    if (GLASS_STRENGTH_PRESETS[i].strength === s) {
      return GLASS_STRENGTH_PRESETS[i].label;
    }
  }
  if (s >= 90) {
    return '极致通透';
  }
  if (s >= GLASS_INVERT_THRESHOLD) {
    return '晶透光感';
  }
  if (s >= 35) {
    return '柔和均衡';
  }
  if (s >= 15) {
    return '高对比';
  }
  return '磨砂清晰';
}

export function dockGlassStrengthTierLabel(raw: number): string {
  return glassStrengthTierLabel(raw);
}

export function glassStrengthSummary(raw: number): string {
  const s: number = normalizeGlassStrength(raw);
  return glassStrengthTierLabel(s) + ' · ' + String(s) + '%';
}

export function dockGlassStrengthSummary(raw: number): string {
  return glassStrengthSummary(raw);
}

/** 顶部栏遮罩 7 种可选样式 */
export type TopBarMaskStyle =
  'none' | 'gradient' | 'solid_safe' | 'dense_fog' | 'compact_glass' | 'feathered' | 'sticky_frosted';

export const TOP_BAR_MASK_DEFAULT: TopBarMaskStyle = 'none';

export interface TopBarMaskStyleMeta {
  id: TopBarMaskStyle;
  label: string;
  shortLabel: string;
  powerTag: string;
  powerTone: 'low' | 'mid' | 'high';
  isPowerHeavy: boolean;
  desc: string;
}

export const TOP_BAR_MASK_STYLES: TopBarMaskStyleMeta[] = [
  {
    id: 'none',
    label: '完全无遮罩',
    shortLabel: '无遮罩',
    powerTag: '零功耗',
    powerTone: 'low',
    isPowerHeavy: false,
    desc: '不添加模糊，列表滑入悬浮标题区域时用页面底色保护文字（默认）'
  },
  {
    id: 'gradient',
    label: '纯色平滑渐隐',
    shortLabel: '纯色渐隐',
    powerTag: '零模糊省电',
    powerTone: 'low',
    isPowerHeavy: false,
    desc: '不叠加高斯模糊，仅用 4 段背景色平滑渐隐压住顶部杂色，极低功耗'
  },
  {
    id: 'solid_safe',
    label: '纯色安全区防遮挡',
    shortLabel: '纯色安全区',
    powerTag: '零功耗',
    powerTone: 'low',
    isPowerHeavy: false,
    desc: '状态栏与顶部栏区域铺设不透明主题底色及 0.5vp 底边线，零模糊彻底隔离滚动穿帮与状态栏重叠'
  },
  {
    id: 'dense_fog',
    label: '浓雾玻璃遮罩',
    shortLabel: '浓雾玻璃',
    powerTag: '中功耗',
    powerTone: 'mid',
    isPowerHeavy: true,
    desc: '覆盖胶囊下方 +6vp，状态栏单层强柔焦配 4 段浓渐变，强遮挡最易读'
  },
  {
    id: 'compact_glass',
    label: '紧凑单层柔焦',
    shortLabel: '紧凑柔焦',
    powerTag: '中低功耗',
    powerTone: 'mid',
    isPowerHeavy: true,
    desc: '总高紧贴胶囊底边不压下方卡片，状态栏窄带轻柔焦配中度渐变，均衡利落'
  },
  {
    id: 'feathered',
    label: '双层渐进羽化',
    shortLabel: '双层羽化',
    powerTag: '较高功耗',
    powerTone: 'high',
    isPowerHeavy: true,
    desc: '外层通透柔焦 + 上沿深柔焦离屏羽化渐隐 + 5 段轻渐变，通透光感层次'
  },
  {
    id: 'sticky_frosted',
    label: '滚动吸顶磨砂',
    shortLabel: '吸顶磨砂',
    powerTag: '按需磨砂',
    powerTone: 'mid',
    isPowerHeavy: true,
    desc: '主页面顶部静止透明，上滑平滑浮出全宽磨砂玻璃与 0.5vp 底边线，经典防穿帮'
  }
];

export function isValidTopBarMaskStyle(raw: string): boolean {
  return raw === 'none' ||
    raw === 'gradient' ||
    raw === 'solid_safe' ||
    raw === 'dense_fog' ||
    raw === 'compact_glass' ||
    raw === 'feathered' ||
    raw === 'sticky_frosted';
}

export function normalizeTopBarMaskStyle(raw: string | undefined): TopBarMaskStyle {
  if (raw === 'gradient' || raw === 'solid_safe' || raw === 'dense_fog' || raw === 'compact_glass' ||
    raw === 'feathered' || raw === 'sticky_frosted') {
    return raw;
  }
  return 'none';
}

export function topBarMaskStyleMeta(raw: string | undefined): TopBarMaskStyleMeta {
  const id: TopBarMaskStyle = normalizeTopBarMaskStyle(raw);
  for (let i = 0; i < TOP_BAR_MASK_STYLES.length; i++) {
    if (TOP_BAR_MASK_STYLES[i].id === id) {
      return TOP_BAR_MASK_STYLES[i];
    }
  }
  return TOP_BAR_MASK_STYLES[0];
}

export function topBarMaskShortLabel(raw: string | undefined): string {
  return topBarMaskStyleMeta(raw).shortLabel;
}

export function isTopBarMaskPowerHeavy(raw: string | undefined): boolean {
  return topBarMaskStyleMeta(raw).isPowerHeavy;
}

/**
 * 双皮肤液态玻璃材质引擎（移植自 Agent Mobile）：
 * - hdsOn = true ：沉浸光感 · 液态玻璃（原生 API 26 ImmersiveMaterial + Rosen 实时玻璃模糊）
 * - hdsOn = false：经典实色 · 高对比皮肤（零模糊纯实色卡片 + 1px 清晰边框）
 */
export class Mat {
  private static barCache: uiMaterial.Material | undefined = undefined;
  private static capsuleCache: uiMaterial.Material | undefined = undefined;
  private static stableCapsuleCache: uiMaterial.Material | undefined = undefined;
  private static titlePillCache: uiMaterial.Material | undefined = undefined;
  private static dockCapsuleCache: uiMaterial.Material | undefined = undefined;
  private static storyOrbCache: uiMaterial.Material | undefined = undefined;
  private static videoCtrlCache: uiMaterial.Material | undefined = undefined;
  private static videoCtrlStaticCache: uiMaterial.Material | undefined = undefined;
  private static overlayCache: uiMaterial.Material | undefined = undefined;
  private static sheetCache: uiMaterial.Material[] = [];
  private static thickCache: uiMaterial.Material[] = [];
  private static dmComposeCache: uiMaterial.Material | undefined = undefined;
  private static dmComposeOverVideoCache: uiMaterial.Material | undefined = undefined;
  private static cachedQuality: string = '';
  private static cachedDark: boolean = false;
  private static cachedGlassStrength: number = -1;
  private static cachedPlayerGlassTier: string = '';
  private static cachedFloatingInvertMode: string = '';

  private static hwImmersive: boolean | undefined = undefined;
  private static hwMaterial: boolean | undefined = undefined;
  private static hwLowCompute: boolean | undefined = undefined;

  static invalidate(): void {
    Mat.barCache = undefined;
    Mat.capsuleCache = undefined;
    Mat.stableCapsuleCache = undefined;
    Mat.titlePillCache = undefined;
    Mat.dockCapsuleCache = undefined;
    Mat.storyOrbCache = undefined;
    Mat.videoCtrlCache = undefined;
    Mat.videoCtrlStaticCache = undefined;
    Mat.overlayCache = undefined;
    Mat.sheetCache = [];
    Mat.thickCache = [];
    Mat.dmComposeCache = undefined;
    Mat.dmComposeOverVideoCache = undefined;
    Mat.cachedQuality = '';
    Mat.cachedGlassStrength = -1;
    Mat.cachedPlayerGlassTier = '';
    Mat.cachedFloatingInvertMode = '';
  }

  private static hexAlpha(alpha: number): string {
    const clamped: number = Math.max(0, Math.min(255, Math.round(alpha)));
    const hex: string = clamped.toString(16).toUpperCase();
    return hex.length < 2 ? ('0' + hex) : hex;
  }

  static resolveGlassStrength(strength?: number): number {
    if (strength !== undefined && Number.isFinite(strength)) {
      return normalizeGlassStrength(strength);
    }
    const stored: number | undefined = AppStorage.get<number>('dockGlassStrength');
    return stored !== undefined ? normalizeGlassStrength(stored) : GLASS_STRENGTH_DEFAULT;
  }

  static resolveDockGlassStrength(strength?: number): number {
    return Mat.resolveGlassStrength(strength);
  }

  static resolvePlayerGlassTier(tier?: string): PlayerGlassTier {
    if (tier !== undefined && tier !== '') {
      return normalizePlayerGlassTier(tier);
    }
    const stored: string | undefined = AppStorage.get<string>(StorageKeys.PLAYER_GLASS_TIER);
    return normalizePlayerGlassTier(stored);
  }

  static resolveFloatingGlassInvertMode(mode?: string): FloatingGlassInvertMode {
    if (mode !== undefined && mode !== '') {
      return normalizeFloatingGlassInvertMode(mode);
    }
    const stored: string | undefined = AppStorage.get<string>(StorageKeys.FLOATING_GLASS_INVERT_MODE);
    return normalizeFloatingGlassInvertMode(stored);
  }

  private static resolveQuality(quality: string = ''): string {
    return quality !== '' ? quality : (AppStorage.get<string>('materialQuality') ?? 'exquisite');
  }

  private static syncCache(
    dark: boolean = Tokens.isDark,
    quality: string = '',
    strength?: number,
    playerTier?: string,
    floatingInvertMode?: string
  ): string {
    const q: string = Mat.resolveQuality(quality);
    const s: number = Mat.resolveGlassStrength(strength);
    const pt: PlayerGlassTier = Mat.resolvePlayerGlassTier(playerTier);
    const fm: FloatingGlassInvertMode = Mat.resolveFloatingGlassInvertMode(floatingInvertMode);
    if (
      q !== Mat.cachedQuality ||
      dark !== Mat.cachedDark ||
      s !== Mat.cachedGlassStrength ||
      pt !== Mat.cachedPlayerGlassTier ||
      fm !== Mat.cachedFloatingInvertMode
    ) {
      Mat.barCache = undefined;
      Mat.capsuleCache = undefined;
      Mat.stableCapsuleCache = undefined;
      Mat.titlePillCache = undefined;
      Mat.dockCapsuleCache = undefined;
      Mat.storyOrbCache = undefined;
      Mat.videoCtrlCache = undefined;
      Mat.videoCtrlStaticCache = undefined;
      Mat.overlayCache = undefined;
      Mat.sheetCache = [];
      Mat.thickCache = [];
      Mat.dmComposeCache = undefined;
      Mat.dmComposeOverVideoCache = undefined;
      Mat.cachedQuality = q;
      Mat.cachedDark = dark;
      Mat.cachedGlassStrength = s;
      Mat.cachedPlayerGlassTier = pt;
      Mat.cachedFloatingInvertMode = fm;
    }
    return q;
  }

  private static isLowComputeLevel(): boolean {
    if (Mat.hwLowCompute === undefined) {
      try {
        Mat.hwLowCompute = uiMaterial.getGlobalMaterialLevel() === uiMaterial.MaterialLevel.SMOOTH;
      } catch (_e) {
        Mat.hwLowCompute = false;
      }
    }
    return Mat.hwLowCompute === true;
  }

  private static checkHwImmersive(): boolean {
    if (Mat.hwImmersive === undefined) {
      try {
        const types: hdsMaterial.MaterialType[] = hdsMaterial.getSystemMaterialTypes();
        Mat.hwImmersive = types.indexOf(hdsMaterial.MaterialType.IMMERSIVE) >= 0;
      } catch (_e) {
        Mat.hwImmersive = false;
      }
    }
    return Mat.hwImmersive === true;
  }

  static isNativeSupported(): boolean {
    if (Mat.hwMaterial === undefined) {
      try {
        Mat.hwMaterial = uiMaterial.isImmersiveMaterialSupported();
      } catch (_e) {
        Mat.hwMaterial = false;
      }
    }
    return Mat.hwMaterial === true;
  }

  /** 当前是否应走 API 26 原生硬件沉浸光感（沉浸光感开 + 设备支持 + 非流畅纯简档） */
  static useNativeGlass(on: boolean, inScope: boolean = true, quality: string = ''): boolean {
    if (!on || !inScope || !Mat.isNativeSupported()) {
      return false;
    }
    const q: string = Mat.resolveQuality(quality);
    return q !== 'smooth';
  }

  /** 读取指定分区域沉浸光感独立开关（未初始化默认 true，与老用户默认体验保持一致） */
  static isRegionEnabled(region: GlassRegion): boolean {
    let key: string = StorageKeys.GLASS_SHEET_ON;
    if (region === GLASS_REGION_DOCK) {
      key = StorageKeys.GLASS_DOCK_ON;
    } else if (region === GLASS_REGION_TOP_BAR) {
      key = StorageKeys.GLASS_TOP_BAR_ON;
    } else if (region === GLASS_REGION_COMMENT) {
      key = StorageKeys.GLASS_COMMENT_ON;
    } else if (region === GLASS_REGION_STORY_RAIL) {
      key = StorageKeys.GLASS_STORY_RAIL_ON;
    }
    const stored: boolean | undefined = AppStorage.get<boolean>(key);
    return stored !== false;
  }

  /** 将全局沉浸光感状态与分区域独立开关合成为最终区域生效值 */
  static resolveRegionGlass(glass: boolean, region: GlassRegion): boolean {
    if (!glass) {
      return false;
    }
    return Mat.isRegionEnabled(region);
  }

  static isImmersiveReady(): boolean {
    const v: boolean | undefined = AppStorage.get<boolean>('hdsOn');
    if (v === false) {
      return false;
    }
    return Mat.checkHwImmersive();
  }

  static empty(): uiMaterial.Material {
    return uiMaterial.Material.empty;
  }

  private static make(
    style: uiMaterial.ImmersiveStyle,
    tintColor: string | undefined,
    interactive: boolean,
    applyShadow: boolean,
    lightColor?: string,
    colorInvert: boolean = false,
    commentLight: boolean = false
  ): uiMaterial.Material {
    try {
      const opts: uiMaterial.ImmersiveOptions = {
        style: style,
        applyShadow: applyShadow,
        interactive: interactive,
        colorInvert: colorInvert
      };
      if (tintColor !== undefined) {
        opts.materialColor = tintColor;
      }
      // 只打开光源，抽屉仍保持非交互材质，避免按压形变。
      const resolvedLight: string | null = commentLight ? '#CCFFFFFF' : resolveImmersiveLightEffectColor(interactive, lightColor);
      if (resolvedLight !== null) {
        const light: uiMaterial.LightEffectOptions = { color: resolvedLight };
        opts.lightEffect = light;
      } else {
        opts.lightEffect = null;
      }
      return new uiMaterial.ImmersiveMaterial(opts);
    } catch (_e) {
      return uiMaterial.Material.empty;
    }
  }

  private static resolveGlassStyle(isSoft: boolean, s: number): uiMaterial.ImmersiveStyle {
    if (s >= 75) {
      return (isSoft && s < 90) ? uiMaterial.ImmersiveStyle.THIN : uiMaterial.ImmersiveStyle.ULTRA_THIN;
    }
    if (s >= 45) {
      return uiMaterial.ImmersiveStyle.THIN;
    }
    if (s >= 20) {
      return uiMaterial.ImmersiveStyle.REGULAR;
    }
    return uiMaterial.ImmersiveStyle.THICK;
  }

  private static resolveFloatingGlassStyle(
    isSoft: boolean,
    s: number,
    floatingMode: FloatingGlassInvertMode
  ): uiMaterial.ImmersiveStyle {
    if (s >= 75) {
      return floatingGlassUsesThinDiffusion(isSoft, s, floatingMode)
        ? uiMaterial.ImmersiveStyle.THIN
        : uiMaterial.ImmersiveStyle.ULTRA_THIN;
    }
    return Mat.resolveGlassStyle(isSoft, s);
  }

  /** 全局统一的悬浮胶囊/圆钮/标题胶囊原生沉浸光感材质构造器（0%~100% 实时响应强度；全局顶底栏遵循 floatingGlassInvertMode 柔顺防跳变策略，播放页信息区按 playerGlassTier 分档控制） */
  private static makeFloatingGlass(
    dark: boolean,
    isSoft: boolean,
    s: number,
    interactive: boolean,
    lightScale: number = 1.0,
    allowInvert: boolean = true,
    playerPanelTier?: PlayerGlassTier,
    floatingInvertMode?: FloatingGlassInvertMode
  ): uiMaterial.Material {
    const lowCompute: boolean = Mat.isLowComputeLevel();
    const isPlayerPanel: boolean = !allowInvert;
    const resolvedPanelTier: PlayerGlassTier = playerPanelTier !== undefined
      ? normalizePlayerGlassTier(playerPanelTier)
      : Mat.resolvePlayerGlassTier();
    const resolvedFloatingMode: FloatingGlassInvertMode = floatingInvertMode !== undefined
      ? normalizeFloatingGlassInvertMode(floatingInvertMode)
      : Mat.resolveFloatingGlassInvertMode();
    const invert: boolean = isPlayerPanel
      ? playerPanelGlassInvertAllowed(dark, s, lowCompute, resolvedPanelTier)
      : floatingGlassModeInvertAllowed(dark, s, lowCompute, resolvedFloatingMode);
    const style: uiMaterial.ImmersiveStyle = isPlayerPanel
      ? Mat.resolveGlassStyle(isSoft, s)
      : Mat.resolveFloatingGlassStyle(isSoft, s, resolvedFloatingMode);

    let tint: string | undefined = undefined;
    if (lowCompute) {
      const tLow: number = s / 100;
      const lowAlpha: number = dark
        ? (0xE6 - tLow * (0xE6 - 0xB8))
        : (0xEB - tLow * (0xEB - 0xC2));
      tint = '#' + Mat.hexAlpha(lowAlpha) + (dark ? '161B26' : 'FFFFFF');
    } else if (isPlayerPanel && s >= GLASS_INVERT_THRESHOLD) {
      const panelAlpha: number = playerPanelGlassTintAlpha(dark, s, isSoft, resolvedPanelTier);
      if (panelAlpha >= 0) {
        tint = '#' + Mat.hexAlpha(panelAlpha) + (dark ? '141A26' : 'FFFFFF');
      }
    } else if (!invert && s >= GLASS_INVERT_THRESHOLD) {
      tint = '#' + Mat.hexAlpha(smoothFloatingGlassTintAlpha(dark, s, isSoft)) + (dark ? '141A26' : 'FFFFFF');
    } else if (s < 95) {
      if (s >= GLASS_INVERT_THRESHOLD) {
        const frac: number = (95 - s) / 35;
        const baseAlpha: number = 0x0A + frac * (0x3D - 0x0A);
        const softBoost: number = isSoft ? 0x10 : 0;
        tint = '#' + Mat.hexAlpha(baseAlpha + softBoost) + 'FFFFFF';
      } else {
        const frac: number = (GLASS_INVERT_THRESHOLD - s) / GLASS_INVERT_THRESHOLD;
        const baseAlpha: number = dark
          ? (0x66 + frac * (0xCC - 0x66))
          : (0x64 + frac * (0xCC - 0x64));
        const softBoost: number = isSoft ? 0x0C : 0;
        tint = '#' + Mat.hexAlpha(Math.min(0xDC, baseAlpha + softBoost)) + (dark ? '141A26' : 'FFFFFF');
      }
    }

    let lightColor: string | undefined = undefined;
    if (interactive) {
      const t: number = s / 100;
      const lightAlpha: number = (dark
        ? (0x47 + t * (0xB8 - 0x47))
        : (0x80 + t * (0xFF - 0x80))) * lightScale;
      lightColor = '#' + Mat.hexAlpha(lightAlpha) + 'FFFFFF';
    }

    return Mat.make(style, tint, interactive, true, lightColor, invert);
  }

  /** 视频舞台浮层（Story 互动圆钮 / 播放控制按钮 / 手势 HUD）原生沉浸光感材质构造器：默认稳态高对比烟熏暗底，支持按 playerGlassTier 分档切换通透与反色 */
  private static makeVideoStageGlass(
    isSoft: boolean,
    s: number,
    interactive: boolean,
    darkRgbHex: string,
    tier?: PlayerGlassTier
  ): uiMaterial.Material {
    const lowCompute: boolean = Mat.isLowComputeLevel();
    const isHud: boolean = !interactive;
    const resolvedTier: PlayerGlassTier = Mat.resolvePlayerGlassTier(tier);
    const invert: boolean = videoStageGlassInvertAllowed(s, lowCompute, resolvedTier, isHud);
    const style: uiMaterial.ImmersiveStyle = isHud
      ? (s >= 45 ? uiMaterial.ImmersiveStyle.THIN : (s >= 20 ? uiMaterial.ImmersiveStyle.REGULAR : uiMaterial.ImmersiveStyle.THICK))
      : Mat.resolveGlassStyle(isSoft, s);

    const tintAlpha: number = videoStageGlassTintAlpha(s, isSoft, lowCompute, isHud, resolvedTier);
    const resolvedTint: string | undefined = tintAlpha >= 0 ? ('#' + Mat.hexAlpha(tintAlpha) + darkRgbHex) : undefined;

    let lightColor: string | undefined = undefined;
    if (interactive) {
      const t: number = s / 100;
      const lightAlpha: number = 0x52 + t * (0xCC - 0x52);
      lightColor = '#' + Mat.hexAlpha(lightAlpha) + 'FFFFFF';
    }

    return Mat.make(style, resolvedTint, interactive, true, lightColor, invert);
  }

  static bar(dark: boolean = Tokens.isDark, quality: string = '', strength?: number): uiMaterial.Material {
    const q: string = Mat.syncCache(dark, quality, strength);
    if (Mat.barCache === undefined) {
      const s: number = Mat.resolveGlassStrength(strength);
      const t: number = s / 100;
      const isSoft: boolean = q === 'soft';
      const style: uiMaterial.ImmersiveStyle = (s >= 75 && !isSoft)
        ? uiMaterial.ImmersiveStyle.THIN
        : (s >= 25 ? uiMaterial.ImmersiveStyle.REGULAR : uiMaterial.ImmersiveStyle.THICK);
      const alpha: number = dark
        ? (0xC4 - t * (0xC4 - (isSoft ? 0x8A : 0x7A)))
        : (0xD6 - t * (0xD6 - (isSoft ? 0xA4 : 0x94)));
      Mat.barCache = Mat.make(
        style,
        '#' + Mat.hexAlpha(alpha) + (dark ? '121620' : 'FFFFFF'),
        false,
        false,
        undefined,
        false
      );
    }
    return Mat.barCache as uiMaterial.Material;
  }

  /** 底部悬浮输入栏/操作条原生沉浸光感材质（经典实色皮肤与流畅档严格返回 Material.empty） */
  static barMaterial(
    on: boolean,
    inScope: boolean = true,
    dark: boolean = Tokens.isDark,
    quality: string = '',
    strength?: number
  ): uiMaterial.Material {
    if (!Mat.useNativeGlass(on, inScope, quality)) {
      return uiMaterial.Material.empty;
    }
    return Mat.bar(dark, quality, strength);
  }

  /** 底部悬浮输入栏/操作条底色：原生沉浸光感与非原生模糊态透明，经典实色与流畅档安全回退高对比实底（兼容 AMOLED 纯黑） */
  static barBg(on: boolean, inScope: boolean = true, dark: boolean = Tokens.isDark, quality: string = ''): ResourceColor {
    if (Mat.useNativeGlass(on, inScope, quality)) {
      return Color.Transparent;
    }
    if (!on) {
      return dark ? (Tokens.pureBlackDark ? '#000000' : '#0B0D12') : '#F4F6F9';
    }
    const q: string = Mat.resolveQuality(quality);
    if (q === 'smooth') {
      return dark ? (Tokens.pureBlackDark ? '#0E1016' : '#171B24') : '#FFFFFF';
    }
    return Color.Transparent;
  }

  /** 底部悬浮输入栏/操作条模糊回退：原生沉浸光感、经典实色或流畅档均关闭离屏模糊，仅非原生设备沉浸态启用 Rosen 模糊 */
  static barEffect(
    on: boolean,
    inScope: boolean = true,
    dark: boolean = Tokens.isDark,
    quality: string = '',
    strength?: number
  ): BackgroundEffectOptions | undefined {
    if (Mat.useNativeGlass(on, inScope, quality) || !on) {
      return undefined;
    }
    const q: string = Mat.resolveQuality(quality);
    if (q === 'smooth') {
      return undefined;
    }
    return Mat.glassEffect(true, true, dark, q, strength);
  }

  /** 当前悬浮胶囊/圆钮/底栏是否启用原生随底色自动变深反色（播放页信息区 stablePolarity=true 时按 playerGlassTier 分档决策，其余全局顶底栏遵循 floatingGlassInvertMode） */
  static floatingUsesColorInvert(
    on: boolean,
    inScope: boolean = true,
    quality: string = '',
    strength?: number,
    dark: boolean = Tokens.isDark,
    stablePolarity: boolean = false,
    playerTier?: string,
    floatingInvertMode?: string
  ): boolean {
    if (!Mat.useNativeGlass(on, inScope, quality)) {
      return false;
    }
    const s: number = Mat.resolveGlassStrength(strength);
    const lowCompute: boolean = Mat.isLowComputeLevel();
    if (stablePolarity) {
      return playerPanelGlassInvertAllowed(dark, s, lowCompute, Mat.resolvePlayerGlassTier(playerTier));
    }
    return floatingGlassModeInvertAllowed(dark, s, lowCompute, Mat.resolveFloatingGlassInvertMode(floatingInvertMode));
  }

  /** 视频舞台浮层（Story 圆钮 / 播放控制按钮 / 手势 HUD）是否启用原生反色：统一交由 videoStageGlassInvertAllowed 决策 */
  static videoStageUsesColorInvert(
    on: boolean,
    inScope: boolean = true,
    quality: string = '',
    strength?: number,
    playerTier?: string,
    isHud: boolean = false
  ): boolean {
    if (!Mat.useNativeGlass(on, inScope, quality)) {
      return false;
    }
    return videoStageGlassInvertAllowed(
      Mat.resolveGlassStrength(strength),
      Mat.isLowComputeLevel(),
      Mat.resolvePlayerGlassTier(playerTier),
      isHud
    );
  }

  /** 顶部/底部/页内可交互悬浮圆钮与胶囊（导航标题栏 / 底部 TabBar 作用域内生效原生折射光感，统一响应 0%~100% 全局强度） */
  static capsule(
    on: boolean,
    inScope: boolean = true,
    dark: boolean = Tokens.isDark,
    quality: string = '',
    strength?: number,
    stablePolarity: boolean = false,
    playerTier?: string,
    floatingInvertMode?: string
  ): uiMaterial.Material {
    if (!Mat.useNativeGlass(on, inScope, quality)) {
      return uiMaterial.Material.empty;
    }
    const q: string = Mat.syncCache(dark, quality, strength, playerTier, floatingInvertMode);
    if (stablePolarity) {
      if (Mat.stableCapsuleCache === undefined) {
        const s: number = Mat.resolveGlassStrength(strength);
        Mat.stableCapsuleCache = Mat.makeFloatingGlass(
          dark,
          q === 'soft',
          s,
          true,
          1.0,
          false,
          Mat.resolvePlayerGlassTier(playerTier)
        );
      }
      return Mat.stableCapsuleCache as uiMaterial.Material;
    }
    if (Mat.capsuleCache === undefined) {
      const s: number = Mat.resolveGlassStrength(strength);
      Mat.capsuleCache = Mat.makeFloatingGlass(
        dark,
        q === 'soft',
        s,
        true,
        1.0,
        true,
        undefined,
        Mat.resolveFloatingGlassInvertMode(floatingInvertMode)
      );
    }
    return Mat.capsuleCache as uiMaterial.Material;
  }

  /** 顶部非交互/展示型悬浮标题胶囊（统一响应 0%~100% 全局光感强度与反色模式） */
  static titlePill(
    on: boolean,
    interactive: boolean = false,
    inScope: boolean = true,
    dark: boolean = Tokens.isDark,
    quality: string = '',
    strength?: number,
    floatingInvertMode?: string
  ): uiMaterial.Material {
    if (interactive) {
      return Mat.capsule(on, inScope, dark, quality, strength, false, undefined, floatingInvertMode);
    }
    if (!Mat.useNativeGlass(on, inScope, quality)) {
      return uiMaterial.Material.empty;
    }
    const q: string = Mat.syncCache(dark, quality, strength, undefined, floatingInvertMode);
    if (Mat.titlePillCache === undefined) {
      const s: number = Mat.resolveGlassStrength(strength);
      Mat.titlePillCache = Mat.makeFloatingGlass(
        dark,
        q === 'soft',
        s,
        false,
        0.94,
        true,
        undefined,
        Mat.resolveFloatingGlassInvertMode(floatingInvertMode)
      );
    }
    return Mat.titlePillCache as uiMaterial.Material;
  }

  /** 当前底部 Dock 栏是否启用原生随底色自动变深反色（与全局悬浮胶囊共享模式、阈值与算力判定） */
  static dockUsesColorInvert(
    on: boolean,
    inScope: boolean = true,
    quality: string = '',
    strength?: number,
    dark: boolean = Tokens.isDark,
    floatingInvertMode?: string
  ): boolean {
    return Mat.floatingUsesColorInvert(on, inScope, quality, strength, dark, false, undefined, floatingInvertMode);
  }

  /**
   * 底部悬浮主导航胶囊与底栏快捷圆钮（横向 Tabs BarPosition.End TabBar 作用域内原生折射光感）：
   * - 统一响应 0%~100% 全局沉浸光感强度与顶底栏反色模式（默认柔顺防跳变，可选旧版原生自动反色）；
   * - 默认柔顺防跳变下保留原生液态玻璃折射、高光与按压形变，并以柔焦薄纱实现黑白背景划过时的连续平滑过渡；
   * - < 60%：渐进增强半透明磨砂底衬并固定高对比前景色，兼顾可读性与防异质封面干扰。
   */
  static dockCapsule(
    on: boolean,
    inScope: boolean = true,
    dark: boolean = Tokens.isDark,
    quality: string = '',
    strength?: number,
    floatingInvertMode?: string
  ): uiMaterial.Material {
    if (!Mat.useNativeGlass(on, inScope, quality)) {
      return uiMaterial.Material.empty;
    }
    const q: string = Mat.syncCache(dark, quality, strength, undefined, floatingInvertMode);
    if (Mat.dockCapsuleCache === undefined) {
      const s: number = Mat.resolveGlassStrength(strength);
      Mat.dockCapsuleCache = Mat.makeFloatingGlass(
        dark,
        q === 'soft',
        s,
        true,
        1.0,
        true,
        undefined,
        Mat.resolveFloatingGlassInvertMode(floatingInvertMode)
      );
    }
    return Mat.dockCapsuleCache as uiMaterial.Material;
  }

  /**
   * 竖屏 Story 视频浮层互动圆钮原生沉浸光感材质（需置于横向 Tabs BarPosition.End 作用域内生效）：
   * - 统一响应 0%~100% 全局光感强度（≥60% 开启实时视频底色自动反色，100% 零赋色纯折射；<60% 增强暗色磨砂底衬并固定纯白高对比图标）；
   * - 低算力设备：深半透赋色并关闭反色，确保视频画面上图标始终清晰可读。
   */
  static storyOrb(
    on: boolean,
    inScope: boolean = true,
    dark: boolean = Tokens.isDark,
    quality: string = '',
    strength?: number,
    playerTier?: string
  ): uiMaterial.Material {
    if (!Mat.useNativeGlass(on, inScope, quality)) {
      return uiMaterial.Material.empty;
    }
    const q: string = Mat.syncCache(dark, quality, strength, playerTier);
    if (Mat.storyOrbCache === undefined) {
      const s: number = Mat.resolveGlassStrength(strength);
      Mat.storyOrbCache = Mat.makeVideoStageGlass(
        q === 'soft',
        s,
        true,
        '101622',
        Mat.resolvePlayerGlassTier(playerTier)
      );
    }
    return Mat.storyOrbCache as uiMaterial.Material;
  }

  /**
   * Story 浮层互动圆钮默认图标色：
   * - 实测鸿蒙 API 26 在 WithTheme(DARK) + 透明 TabContent 的 Story 黑色信箱边（#000000）上，
   *   若传入 sys.color.icon_primary 且开启 colorInvert，会退化为黑底黑字（#E5000000）导致图标隐身；
   * - 因此视频舞台圆钮严格遵守 AGENTS/DEVELOPMENT 约束，启用高通透/反色档时使用 $r('sys.color.font_on_primary')，
   *   稳态或低算力下固定 '#FFFFFF'，彻底杜绝黑边隐身（信息区浮窗则通过 floatingFg/floatingIcon 走 font_primary/icon_primary 实现浅色自动反色）。
   */
  static storyOrbIcon(
    on: boolean,
    inScope: boolean = true,
    quality: string = '',
    strength?: number,
    playerTier?: string
  ): ResourceColor {
    if (Mat.videoStageUsesColorInvert(on, inScope, quality, strength, playerTier, false)) {
      return $r('sys.color.font_on_primary');
    }
    return '#FFFFFF';
  }

  /** Story 浮层互动圆钮底色：原生沉浸光感或 GPU 实时模糊时保持全透明防遮挡，经典实色/流畅档回退半透暗底 */
  static storyOrbBg(on: boolean, inScope: boolean = true, quality: string = ''): ResourceColor {
    if (Mat.useNativeGlass(on, inScope, quality)) {
      return Color.Transparent;
    }
    if (!on || Mat.resolveQuality(quality) === 'smooth') {
      return '#6E000000';
    }
    return Color.Transparent;
  }

  /** Story 浮层互动圆钮 Rosen GPU 实时背景映射模糊回退（非原生设备开启沉浸光感时同步响应 0%~100% 全局强度与播放页光感档次，原生时返回 undefined 严防双重模糊） */
  static storyOrbEffect(
    on: boolean,
    inScope: boolean = true,
    quality: string = '',
    strength?: number,
    playerTier?: string
  ): BackgroundEffectOptions | undefined {
    if (Mat.useNativeGlass(on, inScope, quality)) {
      return undefined;
    }
    if (!on) {
      return undefined;
    }
    const q: string = Mat.resolveQuality(quality);
    if (q === 'smooth') {
      return undefined;
    }
    const isSoft: boolean = q === 'soft';
    const s: number = Mat.resolveGlassStrength(strength);
    const t: number = s / 100;
    const radius: number = Math.round((isSoft ? 22 : 28) - t * 8);
    const saturation: number = Number(((isSoft ? 1.06 : 1.12) + t * (isSoft ? 0.22 : 0.44)).toFixed(2));
    const alpha: number = videoStageBlurTintAlpha(s, isSoft, false, Mat.resolvePlayerGlassTier(playerTier));
    const opts: BackgroundEffectOptions = {
      radius: radius,
      saturation: saturation,
      brightness: 0.94,
      color: '#' + Mat.hexAlpha(alpha) + '101622',
      adaptiveColor: AdaptiveColor.AVERAGE,
      policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    };
    return opts;
  }

  /** Story 浮层互动圆钮描边：原生材质自带光学折射高光环不再叠加硬边框，GPU 回退态随全局强度调节光边明度 */
  static storyOrbBorder(on: boolean, inScope: boolean = true, quality: string = '', strength?: number): BorderOptions {
    if (Mat.useNativeGlass(on, inScope, quality)) {
      const none: BorderOptions = { width: 0, color: Color.Transparent };
      return none;
    }
    if (!on || Mat.resolveQuality(quality) === 'smooth') {
      const flat: BorderOptions = { width: 0.5, color: '#26FFFFFF' };
      return flat;
    }
    const t: number = Mat.resolveGlassStrength(strength) / 100;
    const rimAlpha: number = 0x33 + t * (0x6B - 0x33);
    const rim: BorderOptions = { width: 0.85, color: '#' + Mat.hexAlpha(rimAlpha) + 'FFFFFF' };
    return rim;
  }

  /** Story 浮层互动圆钮阴影：原生材质由 applyShadow 统一接管防双重阴影 */
  static storyOrbShadow(on: boolean, inScope: boolean = true, quality: string = ''): ShadowOptions | undefined {
    if (Mat.useNativeGlass(on, inScope, quality)) {
      return undefined;
    }
    if (!on || Mat.resolveQuality(quality) === 'smooth') {
      return undefined;
    }
    const s: ShadowOptions = {
      radius: 16,
      color: '#4D000000',
      offsetX: 0,
      offsetY: 5
    };
    return s;
  }

  /**
   * 播放画面悬浮控制按钮与胶囊沉浸光感材质（PlayerPage / StoryPage 共用，可选开启，默认保持原始黑色模糊以控制功耗）：
   * - 统一响应 0%~100% 全局沉浸光感强度（≥60% 开启实时画面底色自动反色，100% 零赋色纯折射；<60% 增强暗色磨砂底衬并固定高对比浅色）；
   * - 低算力设备：深半透赋色并关闭反色，确保视频画面上图标与文案清晰可读。
   */
  static videoCtrl(
    on: boolean,
    interactive: boolean = true,
    inScope: boolean = true,
    dark: boolean = Tokens.isDark,
    quality: string = '',
    strength?: number,
    playerTier?: string
  ): uiMaterial.Material {
    if (!Mat.useNativeGlass(on, inScope, quality)) {
      return uiMaterial.Material.empty;
    }
    const q: string = Mat.syncCache(dark, quality, strength, playerTier);
    const isSoft: boolean = q === 'soft';
    const s: number = Mat.resolveGlassStrength(strength);
    const resolvedTier: PlayerGlassTier = Mat.resolvePlayerGlassTier(playerTier);
    if (interactive) {
      if (Mat.videoCtrlCache === undefined) {
        Mat.videoCtrlCache = Mat.makeVideoStageGlass(isSoft, s, true, '141A26', resolvedTier);
      }
      return Mat.videoCtrlCache as uiMaterial.Material;
    }
    if (Mat.videoCtrlStaticCache === undefined) {
      Mat.videoCtrlStaticCache = Mat.makeVideoStageGlass(isSoft, s, false, '0F1420', resolvedTier);
    }
    return Mat.videoCtrlStaticCache as uiMaterial.Material;
  }

  static videoCtrlIcon(
    on: boolean,
    inScope: boolean = true,
    quality: string = '',
    fallback: string = '#FFFFFF',
    strength?: number,
    playerTier?: string,
    isHud: boolean = false
  ): ResourceColor {
    if (Mat.videoStageUsesColorInvert(on, inScope, quality, strength, playerTier, isHud)) {
      return $r('sys.color.font_on_primary');
    }
    return fallback;
  }

  static videoCtrlSubIcon(
    on: boolean,
    inScope: boolean = true,
    quality: string = '',
    fallback: string = '#CCFFFFFF',
    strength?: number,
    playerTier?: string,
    isHud: boolean = false
  ): ResourceColor {
    if (Mat.videoStageUsesColorInvert(on, inScope, quality, strength, playerTier, isHud)) {
      return $r('sys.color.font_on_primary');
    }
    return fallback;
  }

  static videoCtrlFg(
    on: boolean,
    inScope: boolean = true,
    quality: string = '',
    fallback: string = '#FFFFFF',
    strength?: number,
    playerTier?: string,
    isHud: boolean = false
  ): ResourceColor {
    if (Mat.videoStageUsesColorInvert(on, inScope, quality, strength, playerTier, isHud)) {
      return $r('sys.color.font_on_primary');
    }
    return fallback;
  }

  static videoCtrlSubFg(
    on: boolean,
    inScope: boolean = true,
    quality: string = '',
    fallback: string = '#CCFFFFFF',
    strength?: number,
    playerTier?: string,
    isHud: boolean = false
  ): ResourceColor {
    if (Mat.videoStageUsesColorInvert(on, inScope, quality, strength, playerTier, isHud)) {
      return $r('sys.color.font_on_primary');
    }
    return fallback;
  }

  static videoCtrlDivider(on: boolean, inScope: boolean = true, quality: string = ''): ResourceColor {
    if (Mat.useNativeGlass(on, inScope, quality)) {
      return '#52FFFFFF';
    }
    return '#38FFFFFF';
  }

  static videoCtrlBg(
    on: boolean,
    inScope: boolean = true,
    quality: string = '',
    legacyBg: string = '#66000000'
  ): ResourceColor {
    if (!on) {
      return legacyBg;
    }
    if (Mat.useNativeGlass(on, inScope, quality)) {
      return Color.Transparent;
    }
    if (Mat.resolveQuality(quality) === 'smooth') {
      return legacyBg;
    }
    return Color.Transparent;
  }

  static videoCtrlEffect(
    on: boolean,
    inScope: boolean = true,
    quality: string = '',
    strength?: number,
    isHud: boolean = false,
    playerTier?: string
  ): BackgroundEffectOptions | undefined {
    if (!on || Mat.useNativeGlass(on, inScope, quality)) {
      return undefined;
    }
    const q: string = Mat.resolveQuality(quality);
    if (q === 'smooth') {
      return undefined;
    }
    const isSoft: boolean = q === 'soft';
    const s: number = Mat.resolveGlassStrength(strength);
    const t: number = s / 100;
    const radius: number = Math.round((isSoft ? 22 : 28) - t * 8);
    const saturation: number = Number(((isSoft ? 1.06 : 1.12) + t * (isSoft ? 0.22 : 0.44)).toFixed(2));
    const alpha: number = videoStageBlurTintAlpha(s, isSoft, isHud, Mat.resolvePlayerGlassTier(playerTier));
    const opts: BackgroundEffectOptions = {
      radius: radius,
      saturation: saturation,
      brightness: isHud ? 0.88 : 0.94,
      color: '#' + Mat.hexAlpha(alpha) + (isHud ? '0F1420' : '141A26'),
      adaptiveColor: AdaptiveColor.AVERAGE,
      policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    };
    return opts;
  }

  static videoCtrlBorder(
    on: boolean,
    inScope: boolean = true,
    quality: string = '',
    legacyBorder?: BorderOptions,
    strength?: number
  ): BorderOptions {
    if (!on || Mat.resolveQuality(quality) === 'smooth') {
      if (legacyBorder !== undefined) {
        return legacyBorder;
      }
      const none: BorderOptions = { width: 0, color: Color.Transparent };
      return none;
    }
    if (Mat.useNativeGlass(on, inScope, quality)) {
      const nativeNone: BorderOptions = { width: 0, color: Color.Transparent };
      return nativeNone;
    }
    const t: number = Mat.resolveGlassStrength(strength) / 100;
    const rimAlpha: number = 0x38 + t * (0x75 - 0x38);
    const rim: BorderOptions = { width: 0.9, color: '#' + Mat.hexAlpha(rimAlpha) + 'FFFFFF' };
    return rim;
  }

  static videoCtrlShadow(
    on: boolean,
    inScope: boolean = true,
    quality: string = ''
  ): ShadowOptions | undefined {
    if (!on || Mat.useNativeGlass(on, inScope, quality) || Mat.resolveQuality(quality) === 'smooth') {
      return undefined;
    }
    const s: ShadowOptions = {
      radius: 14,
      color: '#47000000',
      offsetX: 0,
      offsetY: 4
    };
    return s;
  }

  /**
   * 极简无外圈视频符号（如仅保留三角的中央播放键）的字形轮廓阴影，专供 `SymbolGlyph.symbolShadow(...)` 消费。
   * 严禁传给 `SymbolGlyph.shadow(...)`，否则 Rosen 会按符号矩形占位框绘制方形黑边。
   */
  static videoMinimalSymbolShadow(): ShadowOptions {
    const spec: VideoSymbolShadowSpec = videoMinimalSymbolShadowSpec();
    const s: ShadowOptions = {
      radius: spec.radius,
      color: spec.color,
      offsetX: spec.offsetX,
      offsetY: spec.offsetY
    };
    return s;
  }

  /**
   * 极简无底框视频文字控件（如 1080P / 1.0x / 字幕 / 发弹幕）的文字描边阴影，专供 `Text.textShadow(...)` 消费，
   * 确保去除黑底/玻璃胶囊后在纯白高亮视频画面上依然清晰可读。
   */
  static videoMinimalTextShadow(): ShadowOptions {
    const s: ShadowOptions = {
      radius: 4,
      color: '#A6000000',
      offsetX: 0,
      offsetY: 1
    };
    return s;
  }

  /** 无阴影占位对象，安全传给 `Text.textShadow(...)` / `SymbolGlyph.symbolShadow(...)`。 */
  static videoNoShadow(): ShadowOptions {
    const none: ShadowOptions = {
      radius: 0,
      color: '#00000000',
      offsetX: 0,
      offsetY: 0
    };
    return none;
  }

  static overlay(glass: boolean, dark: boolean = Tokens.isDark, quality: string = '', strength?: number): uiMaterial.Material {
    if (!Mat.useNativeGlass(glass, true, quality)) {
      return uiMaterial.Material.empty;
    }
    const q: string = Mat.syncCache(dark, quality, strength);
    if (Mat.overlayCache === undefined) {
      const s: number = Mat.resolveGlassStrength(strength);
      const t: number = s / 100;
      const isSoft: boolean = q === 'soft';
      const style: uiMaterial.ImmersiveStyle = s >= 65
        ? uiMaterial.ImmersiveStyle.THIN
        : (s >= 25 ? uiMaterial.ImmersiveStyle.REGULAR : uiMaterial.ImmersiveStyle.THICK);
      const alpha: number = dark
        ? (0xB8 - t * (0xB8 - (isSoft ? 0x45 : 0x2E)))
        : (0xBD - t * (0xBD - (isSoft ? 0x4D : 0x30)));
      Mat.overlayCache = Mat.make(
        style,
        '#' + Mat.hexAlpha(alpha) + (dark ? '141A26' : 'FFFFFF'),
        false,
        true,
        undefined,
        false
      );
    }
    return Mat.overlayCache as uiMaterial.Material;
  }

  static thick(glass: boolean, dark: boolean = Tokens.isDark, quality: string = '', strength?: number, commentLight: boolean = false): uiMaterial.Material {
    if (!Mat.useNativeGlass(glass, true, quality)) {
      return uiMaterial.Material.empty;
    }
    const q: string = Mat.syncCache(dark, quality, strength);
    const slot: number = commentLight ? 1 : 0;
    if (Mat.thickCache[slot] === undefined) {
      const s: number = Mat.resolveGlassStrength(strength);
      const t: number = s / 100;
      const isSoft: boolean = q === 'soft';
      const style: uiMaterial.ImmersiveStyle = (s >= 90 && !isSoft)
        ? uiMaterial.ImmersiveStyle.THICK
        : uiMaterial.ImmersiveStyle.ULTRA_THICK;
      const alpha: number = dark
        ? (0xF7 - t * (0xF7 - (isSoft ? 0xE5 : 0xDB)))
        : (0xFC - t * (0xFC - (isSoft ? 0xEE : 0xE6)));
      Mat.thickCache[slot] = Mat.make(
        style,
        '#' + Mat.hexAlpha(alpha) + (dark ? '1C2333' : 'FFFFFF'),
        false,
        true,
        undefined,
        false,
        commentLight
      );
    }
    return Mat.thickCache[slot];
  }

  /** 半模态面板专用沉浸光感材质：温和响应全局强度同时严守面板文字可读性，全屏视频叠层（overVideo=true）保持高遮盖防画面透出；仅评论抽屉可选开启触摸光圈 */
  static sheetMaterial(
    glass: boolean,
    dark: boolean = Tokens.isDark,
    quality: string = '',
    overVideo: boolean = false,
    strength?: number,
    commentLight: boolean = false
  ): uiMaterial.Material {
    if (!Mat.useNativeGlass(glass, true, quality)) {
      return uiMaterial.Material.empty;
    }
    if (overVideo) {
      return Mat.thick(glass, dark, quality, strength, commentLight);
    }
    const q: string = Mat.syncCache(dark, quality, strength);
    const slot: number = commentLight ? 1 : 0;
    if (Mat.sheetCache[slot] === undefined) {
      const s: number = Mat.resolveGlassStrength(strength);
      const t: number = s / 100;
      const isSoft: boolean = q === 'soft';
      let style: uiMaterial.ImmersiveStyle;
      if (s >= 90 && !isSoft) {
        style = uiMaterial.ImmersiveStyle.REGULAR;
      } else if (s >= 25) {
        style = uiMaterial.ImmersiveStyle.THICK;
      } else {
        style = uiMaterial.ImmersiveStyle.ULTRA_THICK;
      }
      const alpha: number = dark
        ? Math.min(0xF5, (0xF2 - t * (0xF2 - 0xC2)) + (isSoft ? 0x0A : 0))
        : Math.min(0xFA, (0xFA - t * (0xFA - 0xCF)) + (isSoft ? 0x0A : 0));
      Mat.sheetCache[slot] = Mat.make(
        style,
        '#' + Mat.hexAlpha(alpha) + (dark ? '171B24' : 'F7F9FC'),
        false,
        true,
        undefined,
        false,
        commentLight
      );
    }
    return Mat.sheetCache[slot];
  }

  /** 发弹幕界面专属沉浸液态玻璃材质：相比普通半模态拥有更高通透折射感，同时通过深浅色校色薄纱保证视频/直播画面与文字双重可读性；显式关闭 lightEffect 防止输入按压出现光圈 */
  static danmakuComposeMaterial(
    glass: boolean,
    dark: boolean = Tokens.isDark,
    quality: string = '',
    overVideo: boolean = false,
    strength?: number
  ): uiMaterial.Material {
    if (!Mat.useNativeGlass(glass, true, quality)) {
      return uiMaterial.Material.empty;
    }
    const q: string = Mat.syncCache(dark, quality, strength);
    const cached: uiMaterial.Material | undefined = overVideo ? Mat.dmComposeOverVideoCache : Mat.dmComposeCache;
    if (cached !== undefined) {
      return cached;
    }
    const s: number = Mat.resolveGlassStrength(strength);
    const t: number = s / 100;
    const isSoft: boolean = q === 'soft';
    const lowCompute: boolean = Mat.isLowComputeLevel();
    let style: uiMaterial.ImmersiveStyle;
    if (lowCompute) {
      style = uiMaterial.ImmersiveStyle.REGULAR;
    } else if (s >= 70 && !isSoft) {
      style = uiMaterial.ImmersiveStyle.THIN;
    } else if (s >= 30) {
      style = uiMaterial.ImmersiveStyle.REGULAR;
    } else {
      style = uiMaterial.ImmersiveStyle.THICK;
    }
    let alpha: number;
    if (lowCompute) {
      alpha = dark
        ? (0xDC - t * (0xDC - 0xB8))
        : (0xE2 - t * (0xE2 - 0xC2));
    } else if (dark) {
      const baseMax: number = overVideo ? 0xC0 : 0xB5;
      const baseMin: number = overVideo ? 0x59 : 0x4D;
      alpha = Math.min(0xDC, (baseMax - t * (baseMax - baseMin)) + (isSoft ? 0x0C : 0));
    } else {
      const baseMax: number = overVideo ? 0xC4 : 0xBA;
      const baseMin: number = overVideo ? 0x5E : 0x52;
      alpha = Math.min(0xE0, (baseMax - t * (baseMax - baseMin)) + (isSoft ? 0x0C : 0));
    }
    const tintRgb: string = dark ? '121722' : (lowCompute ? 'F6F8FC' : 'FFFFFF');
    const built: uiMaterial.Material = Mat.make(
      style,
      '#' + Mat.hexAlpha(alpha) + tintRgb,
      false,
      true,
      undefined,
      false
    );
    if (overVideo) {
      Mat.dmComposeOverVideoCache = built;
    } else {
      Mat.dmComposeCache = built;
    }
    return built;
  }

  /** 悬浮胶囊/圆钮主文字色：高强度原生光感开启自动反色时返回系统反色资源，柔顺防跳变/低强度/实色下固定高对比主题纯色 */
  static floatingFg(
    glass: boolean,
    inScope: boolean = true,
    dark: boolean = Tokens.isDark,
    quality: string = '',
    strength?: number,
    stablePolarity: boolean = false,
    playerTier?: string,
    floatingInvertMode?: string
  ): ResourceColor {
    if (Mat.floatingUsesColorInvert(glass, inScope, quality, strength, dark, stablePolarity, playerTier, floatingInvertMode)) {
      return $r('sys.color.font_primary');
    }
    return dark ? '#F2F4F8' : '#18191C';
  }

  /** 悬浮胶囊/圆钮次级文字色：高强度原生光感开启自动反色时返回系统反色资源，柔顺防跳变/低强度下固定高对比次级色 */
  static floatingSubFg(
    glass: boolean,
    inScope: boolean = true,
    dark: boolean = Tokens.isDark,
    quality: string = '',
    strength?: number,
    stablePolarity: boolean = false,
    playerTier?: string,
    floatingInvertMode?: string
  ): ResourceColor {
    if (Mat.floatingUsesColorInvert(glass, inScope, quality, strength, dark, stablePolarity, playerTier, floatingInvertMode)) {
      return $r('sys.color.font_secondary');
    }
    return dark ? '#A0A9B8' : '#61666D';
  }

  /** 悬浮胶囊/圆钮主图标色：高强度原生光感开启自动反色时返回系统反色资源，柔顺防跳变/低强度下固定高对比主题纯色 */
  static floatingIcon(
    glass: boolean,
    inScope: boolean = true,
    dark: boolean = Tokens.isDark,
    quality: string = '',
    strength?: number,
    stablePolarity: boolean = false,
    playerTier?: string,
    floatingInvertMode?: string
  ): ResourceColor {
    if (Mat.floatingUsesColorInvert(glass, inScope, quality, strength, dark, stablePolarity, playerTier, floatingInvertMode)) {
      return $r('sys.color.icon_primary');
    }
    return dark ? '#F2F4F8' : '#18191C';
  }

  /** 悬浮胶囊/圆钮次级图标色：高强度原生光感开启自动反色时返回系统反色资源，柔顺防跳变/低强度下固定高对比次级色 */
  static floatingSubIcon(
    glass: boolean,
    inScope: boolean = true,
    dark: boolean = Tokens.isDark,
    quality: string = '',
    strength?: number,
    stablePolarity: boolean = false,
    playerTier?: string,
    floatingInvertMode?: string
  ): ResourceColor {
    if (Mat.floatingUsesColorInvert(glass, inScope, quality, strength, dark, stablePolarity, playerTier, floatingInvertMode)) {
      return $r('sys.color.icon_secondary');
    }
    return dark ? '#A0A9B8' : '#61666D';
  }

  /** 底部 Dock 栏主图标色：高强度原生光感开启自动反色时跟随系统反色资源，柔顺防跳变/低强度/实色下固定高对比主题纯色 */
  static dockIcon(
    dark: boolean = Tokens.isDark,
    glass: boolean = true,
    quality: string = '',
    strength?: number,
    floatingInvertMode?: string
  ): ResourceColor {
    if (Mat.dockUsesColorInvert(glass, true, quality, strength, dark, floatingInvertMode)) {
      return $r('sys.color.icon_primary');
    }
    return dark ? '#F2F4F8' : '#18191C';
  }

  /** 底部 Dock 栏未选中页签图标色：高强度自动反色下采用高辨识 primary 反色资源，柔顺防跳变/低强度下采用固定高对比色 */
  static dockTabIcon(
    dark: boolean = Tokens.isDark,
    glass: boolean = true,
    quality: string = '',
    strength?: number,
    floatingInvertMode?: string
  ): ResourceColor {
    if (Mat.dockUsesColorInvert(glass, true, quality, strength, dark, floatingInvertMode)) {
      return $r('sys.color.icon_primary');
    }
    return dark ? '#DCE2EC' : '#262A33';
  }

  /** 底部 Dock 栏未选中页签文字色：高强度自动反色下采用高辨识 primary 反色资源，柔顺防跳变/低强度下采用固定高对比色 */
  static dockTabFg(
    dark: boolean = Tokens.isDark,
    glass: boolean = true,
    quality: string = '',
    strength?: number,
    floatingInvertMode?: string
  ): ResourceColor {
    if (Mat.dockUsesColorInvert(glass, true, quality, strength, dark, floatingInvertMode)) {
      return $r('sys.color.font_primary');
    }
    return dark ? '#DCE2EC' : '#262A33';
  }

  /** 底部 Dock 栏 Rosen GPU 模糊回退：原生沉浸光感开启时返回 undefined 严防双重模糊，非原生回退时同步响应 0%~100% 强度 */
  static dockEffect(
    glass: boolean,
    inScope: boolean = true,
    dark: boolean = Tokens.isDark,
    quality: string = '',
    strength?: number
  ): BackgroundEffectOptions | undefined {
    if (Mat.useNativeGlass(glass, inScope, quality)) {
      return undefined;
    }
    if (!glass) {
      return undefined;
    }
    const q: string = Mat.resolveQuality(quality);
    if (q === 'smooth') {
      return undefined;
    }
    return Mat.buildDockBlurEffect(dark, q === 'soft', Mat.resolveDockGlassStrength(strength));
  }

  /** 外观设置预览舞台专用全局光感模糊参数（直观实时呈现不同强度档位的通透与磨砂变化） */
  static glassPreviewEffect(dark: boolean, strength: number, quality: string = ''): BackgroundEffectOptions {
    const q: string = Mat.resolveQuality(quality);
    return Mat.buildDockBlurEffect(dark, q === 'soft', normalizeGlassStrength(strength));
  }

  /** 兼容旧调用：外观设置预览舞台光感模糊参数 */
  static dockPreviewEffect(dark: boolean, strength: number, quality: string = ''): BackgroundEffectOptions {
    return Mat.glassPreviewEffect(dark, strength, quality);
  }

  private static buildDockBlurEffect(dark: boolean, isSoft: boolean, strength: number): BackgroundEffectOptions {
    const t: number = normalizeGlassStrength(strength) / 100;
    const radius: number = Math.round((isSoft ? 26 : 32) - t * (isSoft ? 10 : 15));
    const saturation: number = Number(((isSoft ? 1.04 : 1.06) + t * (isSoft ? 0.24 : 0.46)).toFixed(2));
    const brightness: number = dark
      ? Number((0.98 - t * 0.05).toFixed(2))
      : Number((1.00 + t * 0.03).toFixed(2));
    const alpha: number = dark
      ? Math.round(0xCC - t * (0xCC - 0x30))
      : Math.round(0xD6 - t * (0xD6 - 0x36));
    const opts: BackgroundEffectOptions = {
      radius: radius,
      saturation: saturation,
      brightness: brightness,
      color: '#' + Mat.hexAlpha(alpha) + (dark ? '141A26' : 'FFFFFF'),
      adaptiveColor: AdaptiveColor.DEFAULT,
      policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    };
    return opts;
  }

  /** 悬浮胶囊/圆钮底色：原生沉浸光感开启时必须完全透明，避免遮挡材质层 */
  static floatingBg(glass: boolean, inScope: boolean = true, dark: boolean = Tokens.isDark, quality: string = ''): ResourceColor {
    if (Mat.useNativeGlass(glass, inScope, quality)) {
      return Color.Transparent;
    }
    if (!glass) {
      return dark ? (Tokens.pureBlackDark ? '#0E1016' : '#171B24') : '#FFFFFF';
    }
    const q: string = Mat.resolveQuality(quality);
    if (q === 'smooth') {
      return dark ? '#D9161B26' : '#EBFFFFFF';
    }
    return Color.Transparent;
  }

  /** 悬浮胶囊/圆钮模糊回退：原生沉浸光感开启时返回 undefined，严格杜绝重复叠加模糊；非原生回退同步响应 0%~100% 全局强度 */
  static floatingEffect(
    glass: boolean,
    inScope: boolean = true,
    dense: boolean = false,
    dark: boolean = Tokens.isDark,
    quality: string = '',
    strength?: number
  ): BackgroundEffectOptions | undefined {
    if (Mat.useNativeGlass(glass, inScope, quality)) {
      return undefined;
    }
    if (!glass) {
      return undefined;
    }
    const q: string = Mat.resolveQuality(quality);
    if (q === 'smooth') {
      return undefined;
    }
    return Mat.glassEffect(true, dense, dark, q, strength);
  }

  /** 悬浮胶囊/圆钮描边：原生沉浸光感自带光学折射高光环，不再叠加硬边框；非原生回退随全局强度调节高光描边 */
  static floatingBorder(
    glass: boolean,
    inScope: boolean = true,
    dark: boolean = Tokens.isDark,
    quality: string = '',
    strength?: number
  ): BorderOptions {
    if (Mat.useNativeGlass(glass, inScope, quality)) {
      const none: BorderOptions = { width: 0, color: Color.Transparent };
      return none;
    }
    return Mat.glassRimBorder(glass, dark, strength);
  }

  /** 悬浮胶囊/圆钮阴影：原生沉浸光感开启 applyShadow 时返回 undefined，杜绝双重阴影 */
  static floatingShadow(glass: boolean, inScope: boolean = true, dark: boolean = Tokens.isDark, quality: string = ''): ShadowOptions | undefined {
    if (Mat.useNativeGlass(glass, inScope, quality)) {
      return undefined;
    }
    if (!glass) {
      return Mat.floatShadow(false, dark);
    }
    const q: string = Mat.resolveQuality(quality);
    if (q === 'smooth') {
      return Mat.floatShadow(false, dark);
    }
    return Mat.glassFloatShadow(true, dark);
  }

  /** 页面内悬浮玻璃材质（支持 精美/轻柔/流畅 三档 + 0%~100% 全局光感强度实时响应） */
  static glassEffect(
    glass: boolean,
    dense: boolean = false,
    dark: boolean = Tokens.isDark,
    quality: string = '',
    strength?: number
  ): BackgroundEffectOptions {
    const q: string = Mat.resolveQuality(quality);
    if (!glass || q === 'smooth') {
      const off: BackgroundEffectOptions = { radius: 0, color: Color.Transparent };
      return off;
    }
    const isSoft: boolean = q === 'soft';
    const t: number = Mat.resolveGlassStrength(strength) / 100;
    let radius: number;
    let saturation: number;
    let brightness: number;
    let alpha: number;
    if (dense) {
      radius = Math.round((isSoft ? 24 : 34) - t * (isSoft ? 8 : 10));
      saturation = Number(((isSoft ? 1.06 : 1.10) + t * (isSoft ? 0.20 : 0.42)).toFixed(2));
      brightness = dark
        ? Number((0.98 - t * 0.03).toFixed(2))
        : Number((1.00 + t * 0.03).toFixed(2));
      alpha = dark
        ? Math.round((isSoft ? 0xE6 : 0xDE) - t * ((isSoft ? 0xE6 : 0xDE) - (isSoft ? 0x8F : 0x73)))
        : Math.round((isSoft ? 0xEB : 0xE6) - t * ((isSoft ? 0xEB : 0xE6) - (isSoft ? 0x9E : 0x80)));
    } else {
      radius = Math.round((isSoft ? 24 : 30) - t * (isSoft ? 10 : 12));
      saturation = Number(((isSoft ? 1.04 : 1.08) + t * (isSoft ? 0.22 : 0.44)).toFixed(2));
      brightness = dark
        ? Number((0.98 - t * 0.04).toFixed(2))
        : Number((1.00 + t * 0.03).toFixed(2));
      alpha = dark
        ? Math.round((isSoft ? 0xD4 : 0xC8) - t * ((isSoft ? 0xD4 : 0xC8) - (isSoft ? 0x45 : 0x2E)))
        : Math.round((isSoft ? 0xDE : 0xD2) - t * ((isSoft ? 0xDE : 0xD2) - (isSoft ? 0x5C : 0x38)));
    }
    const opts: BackgroundEffectOptions = {
      radius: radius,
      saturation: saturation,
      brightness: brightness,
      color: '#' + Mat.hexAlpha(alpha) + (dark ? '141A26' : 'FFFFFF'),
      adaptiveColor: AdaptiveColor.DEFAULT,
      policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    };
    return opts;
  }

  /** 完全零遮罩透明底色（顶部不再绘制任何全宽吸顶遮罩条） */
  static headerIdleBg(): string {
    return '#00000000';
  }

  /** 顶部完全悬浮零遮罩：始终返回全透明 */
  static headerBarBg(_glass: boolean, _scrolled: boolean): string {
    return '#00000000';
  }

  /** 顶部完全悬浮零遮罩：始终关闭顶栏整条模糊 */
  static headerBarEffect(_glass: boolean, _scrolled: boolean): BackgroundEffectOptions {
    const off: BackgroundEffectOptions = {
      radius: 0,
      saturation: 1.0,
      brightness: 1.0,
      color: '#00000000'
    };
    return off;
  }

  /** 兼容旧调用：零遮罩透明 */
  static headerScrollGlass(_glass: boolean): BackgroundEffectOptions {
    return Mat.headerBarEffect(false, false);
  }

  static glassRimBorder(glass: boolean, dark: boolean = Tokens.isDark, strength?: number): BorderOptions {
    let rimColor: string;
    if (glass) {
      const t: number = Mat.resolveGlassStrength(strength) / 100;
      const alpha: number = dark
        ? (0x28 + t * (0x5E - 0x28))
        : (0x8C + t * (0xE0 - 0x8C));
      rimColor = '#' + Mat.hexAlpha(alpha) + 'FFFFFF';
    } else {
      rimColor = dark ? '#262D3B' : '#E4E8F0';
    }
    const b: BorderOptions = {
      width: 1,
      color: rimColor
    };
    return b;
  }

  static glassFloatShadow(glass: boolean, dark: boolean = Tokens.isDark): ShadowOptions {
    if (glass) {
      const s: ShadowOptions = {
        radius: 20,
        color: dark ? '#52000000' : '#1C1C2C4D',
        offsetX: 0,
        offsetY: 6
      };
      return s;
    }
    return Mat.floatShadow(false, dark);
  }

  static cardBg(glass: boolean, pal?: ThemePalette): string {
    if (pal !== undefined) {
      return glass ? pal.glassStrong : pal.surface;
    }
    return glass ? Tokens.glassStrong : Tokens.surface;
  }

  static cardBorderColor(glass: boolean, pal?: ThemePalette): string {
    if (pal !== undefined) {
      if (glass) {
        return pal.isDark ? '#2BFFFFFF' : '#BAFFFFFF';
      }
      return pal.line;
    }
    if (glass) {
      return Tokens.isDark ? '#2BFFFFFF' : '#BAFFFFFF';
    }
    return Tokens.line;
  }

  static cardBorder(glass: boolean, pal?: ThemePalette): BorderOptions {
    const b: BorderOptions = {
      width: 1,
      color: Mat.cardBorderColor(glass, pal)
    };
    return b;
  }

  static cardShadow(glass: boolean, pal?: ThemePalette): ShadowOptions {
    if (glass) {
      const dark: boolean = pal !== undefined ? pal.isDark : Tokens.isDark;
      const s: ShadowOptions = {
        radius: 16,
        color: dark ? '#38000000' : '#141C2C4D',
        offsetX: 0,
        offsetY: 5
      };
      return s;
    }
    const empty: ShadowOptions = { radius: 0, color: Color.Transparent };
    return empty;
  }

  /** 高密度滚动视频流卡片轻量化阴影：暗色/流畅档/关闭光感时零阴影节点，浅色态收窄采样半径显著减轻 RenderService 离屏阴影负载 */
  static feedCardShadow(glass: boolean, pal?: ThemePalette): ShadowOptions | undefined {
    if (!glass) {
      return undefined;
    }
    const q: string = Mat.resolveQuality('');
    if (q === 'smooth') {
      return undefined;
    }
    const dark: boolean = pal !== undefined ? pal.isDark : Tokens.isDark;
    if (dark) {
      return undefined;
    }
    const s: ShadowOptions = {
      radius: 4,
      color: '#0E1C2C4D',
      offsetX: 0,
      offsetY: 1.5
    };
    return s;
  }

  static floatShadow(glass: boolean, dark: boolean = Tokens.isDark): ShadowOptions {
    if (glass) {
      const s: ShadowOptions = {
        radius: 24,
        color: dark ? '#45000000' : '#1C1C2C4D',
        offsetX: 0,
        offsetY: 8
      };
      return s;
    }
    const flat: ShadowOptions = {
      radius: 8,
      color: dark ? '#24000000' : '#10101828',
      offsetX: 0,
      offsetY: 2
    };
    return flat;
  }

  static floatBorderColor(glass: boolean, pal?: ThemePalette): string {
    if (pal !== undefined) {
      if (glass) {
        return pal.isDark ? '#47FFFFFF' : '#B8FFFFFF';
      }
      return pal.line;
    }
    if (glass) {
      return Tokens.isDark ? '#47FFFFFF' : '#B8FFFFFF';
    }
    return Tokens.line;
  }

  static popupOpts(
    glass: boolean,
    builder: CustomBuilder,
    placement: Placement,
    offset: Position,
    onStateChange: (visible: boolean) => void,
    radius: number = 20,
    transition?: TransitionEffect,
    strength?: number,
    pal?: ThemePalette,
    region: GlassRegion = GLASS_REGION_SHEET
  ): CustomPopupOptions {
    const effectiveGlass: boolean = Mat.resolveRegionGlass(glass, region);
    const dark: boolean = pal !== undefined ? pal.isDark : Tokens.isDark;
    const surfaceBg: string = pal !== undefined ? pal.surface : Tokens.surface;
    const native: boolean = Mat.useNativeGlass(effectiveGlass, true);
    const smoothOff: boolean = effectiveGlass && Mat.resolveQuality('') === 'smooth';
    const s: number = Mat.resolveGlassStrength(strength);
    const t: number = s / 100;
    const fallbackPopupBg: string = dark
      ? ('#' + Mat.hexAlpha(0xEB - t * (0xEB - 0xBA)) + '141A26')
      : ('#' + Mat.hexAlpha(0xF5 - t * (0xF5 - 0xCC)) + 'FFFFFF');
    const opts: CustomPopupOptions = {
      builder: builder,
      placement: placement,
      popupColor: (!effectiveGlass || smoothOff)
        ? surfaceBg
        : (native ? Color.Transparent : fallbackPopupBg),
      backgroundBlurStyle: (!effectiveGlass || native || smoothOff)
        ? BlurStyle.NONE
        : (s >= 85 ? BlurStyle.COMPONENT_REGULAR : BlurStyle.COMPONENT_THICK),
      systemMaterial: native ? Mat.sheetMaterial(true, dark, '', false, s) : uiMaterial.Material.empty,
      enableArrow: false,
      radius: radius,
      offset: offset,
      onStateChange: (e) => {
        onStateChange(e.isVisible);
      }
    };
    if (transition !== undefined) {
      opts.transition = transition;
    }
    return opts;
  }

  static sheetOpts(
    glass: boolean,
    height: SheetSize | Length,
    onDisappear?: () => void,
    showClose: boolean = false,
    dragBar: boolean = true,
    overVideo: boolean = false,
    strength?: number,
    pal?: ThemePalette,
    region: GlassRegion = GLASS_REGION_SHEET
  ): SheetOptions {
    const effectiveGlass: boolean = Mat.resolveRegionGlass(glass, region);
    const dark: boolean = pal !== undefined ? pal.isDark : Tokens.isDark;
    const surfaceBg: string = pal !== undefined ? pal.surface : Tokens.surface;
    const lineColor: string = pal !== undefined ? pal.line : Tokens.line;
    const native: boolean = Mat.useNativeGlass(effectiveGlass, true);
    const smoothOff: boolean = effectiveGlass && Mat.resolveQuality('') === 'smooth';
    const s: number = Mat.resolveGlassStrength(strength);
    const t: number = s / 100;
    const winW: number = AppStorage.get<number>('playerWinWidthVp') ?? AppStorage.get<number>('winWidthVp') ?? 390;
    const fallbackGlassBg: ResourceColor = overVideo
      ? (dark
        ? ('#' + Mat.hexAlpha(0xF5 - t * (0xF5 - 0xDB)) + '171B24')
        : ('#' + Mat.hexAlpha(0xFA - t * (0xFA - 0xE6)) + 'FFFFFF'))
      : (dark
        ? ('#' + Mat.hexAlpha(0xF0 - t * (0xF0 - 0xC2)) + '171B24')
        : ('#' + Mat.hexAlpha(0xF7 - t * (0xF7 - 0xD1)) + 'FFFFFF'));
    const opts: SheetOptions = {
      height: height,
      preferType: SheetType.BOTTOM,
      dragBar: dragBar,
      showClose: showClose,
      enableOutsideInteractive: false,
      backgroundColor: (!effectiveGlass || smoothOff)
        ? surfaceBg
        : (native ? Color.Transparent : fallbackGlassBg),
      blurStyle: (!effectiveGlass || native || smoothOff)
        ? BlurStyle.NONE
        : (overVideo
          ? (s >= 90 ? BlurStyle.COMPONENT_THICK : BlurStyle.COMPONENT_ULTRA_THICK)
          : (s >= 90 ? BlurStyle.COMPONENT_REGULAR : BlurStyle.COMPONENT_THICK)),
      maskColor: effectiveGlass
        ? (dark ? '#2B000000' : (overVideo ? '#24000000' : '#140F172A'))
        : (dark ? '#73000000' : '#400F172A'),
      borderWidth: 1,
      borderColor: effectiveGlass ? Mat.floatBorderColor(true, pal) : lineColor,
      systemMaterial: native ? Mat.sheetMaterial(true, dark, '', overVideo, s,
        useCommentTouchLight(region, native, AppStorage.get<boolean>(StorageKeys.COMMENT_TOUCH_LIGHT) ?? false)) : uiMaterial.Material.empty,
      onDisappear: onDisappear
    };
    if (winW >= BREAKPOINT_SM_END) {
      opts.width = Math.min(600, Math.max(420, Math.round(winW - 48)));
    }
    return opts;
  }

  /** 发弹幕界面（视频/直播/竖屏连刷）专属半模态配置：开启「发弹幕界面玻璃材质」时启用通透液态玻璃与输入法联动避让 */
  static danmakuComposeSheetOpts(
    glassOn: boolean,
    hdsOn: boolean,
    onDisappear?: () => void,
    overVideo: boolean = false,
    dragBar: boolean = true,
    strength?: number,
    pal?: ThemePalette
  ): SheetOptions {
    const dark: boolean = pal !== undefined ? pal.isDark : Tokens.isDark;
    const smoothOff: boolean = Mat.resolveQuality('') === 'smooth';
    if (!glassOn || !hdsOn || smoothOff) {
      const fallbackOpts: SheetOptions = Mat.sheetOpts(hdsOn, SheetSize.FIT_CONTENT, onDisappear, false, dragBar, overVideo, strength, pal);
      fallbackOpts.preferType = SheetType.BOTTOM;
      fallbackOpts.keyboardAvoidMode = SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE;
      return fallbackOpts;
    }
    const native: boolean = Mat.useNativeGlass(true, true);
    const s: number = Mat.resolveGlassStrength(strength);
    const t: number = s / 100;
    const winW: number = AppStorage.get<number>('playerWinWidthVp') ?? AppStorage.get<number>('winWidthVp') ?? 390;
    const maskClr: ResourceColor = dark
      ? '#24000000'
      : (overVideo ? '#1A000000' : '#120F172A');
    let opts: SheetOptions;
    if (native) {
      // 遵循 API 26 官方规范：原生 systemMaterial 生效时不叠加冲突的 backgroundColor / border，避免压暗或遮蔽液态玻璃折射
      opts = {
        height: SheetSize.FIT_CONTENT,
        preferType: SheetType.BOTTOM,
        dragBar: dragBar,
        showClose: false,
        enableOutsideInteractive: false,
        blurStyle: BlurStyle.NONE,
        maskColor: maskClr,
        keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE,
        systemMaterial: Mat.danmakuComposeMaterial(true, dark, '', overVideo, s),
        onDisappear: onDisappear
      };
    } else {
      const bgAlpha: number = dark
        ? Math.round((overVideo ? 0xC2 : 0xB8) - t * ((overVideo ? 0xC2 : 0xB8) - (overVideo ? 0x6B : 0x5E)))
        : Math.round((overVideo ? 0xC8 : 0xBE) - t * ((overVideo ? 0xC8 : 0xBE) - (overVideo ? 0x78 : 0x6B)));
      const fallbackGlassBg: ResourceColor = '#' + Mat.hexAlpha(bgAlpha) + (dark ? '121722' : 'FFFFFF');
      opts = {
        height: SheetSize.FIT_CONTENT,
        preferType: SheetType.BOTTOM,
        dragBar: dragBar,
        showClose: false,
        enableOutsideInteractive: false,
        backgroundColor: fallbackGlassBg,
        blurStyle: s >= 65
          ? BlurStyle.COMPONENT_THIN
          : (s >= 30 ? BlurStyle.COMPONENT_REGULAR : BlurStyle.COMPONENT_THICK),
        maskColor: maskClr,
        borderWidth: 1,
        borderColor: Mat.glassRimBorder(true, dark, s).color,
        keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE,
        systemMaterial: uiMaterial.Material.empty,
        onDisappear: onDisappear
      };
    }
    if (winW >= BREAKPOINT_SM_END) {
      opts.width = Math.min(600, Math.max(420, Math.round(winW - 48)));
    }
    return opts;
  }
}
