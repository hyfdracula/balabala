import uiMaterial from '@ohos.arkui.uiMaterial';
import { hdsMaterial } from '@kit.UIDesignKit';
import { BREAKPOINT_SM_END } from './Adaptive';
import { Tokens } from './Tokens';

export const DOCK_GLASS_STRENGTH_MIN: number = 0;
export const DOCK_GLASS_STRENGTH_MAX: number = 100;
export const DOCK_GLASS_STRENGTH_DEFAULT: number = 80;
/** 底部沉浸光感开启系统自动随底色变深反色的强度阈值（≥60% 启用自动反色，<60% 采用固定高对比磨砂） */
export const DOCK_GLASS_INVERT_THRESHOLD: number = 60;

export interface DockGlassPreset {
  strength: number;
  label: string;
  shortLabel: string;
  desc: string;
}

export const DOCK_GLASS_PRESETS: DockGlassPreset[] = [
  { strength: 0, label: '磨砂清晰', shortLabel: '0%', desc: '厚磨砂固定高对比，弱化透底折射，文字图标最醒目' },
  { strength: 25, label: '高对比', shortLabel: '25%', desc: '柔和半透底衬 + 固定前景色，兼顾质感与防误反色' },
  { strength: 50, label: '柔和均衡', shortLabel: '50%', desc: '轻柔通透与稳定高对比并存，日常浏览舒适耐看' },
  { strength: 80, label: '晶透光感', shortLabel: '80%', desc: '推荐默认：超薄液态玻璃 + 随底色自动变深与反色' },
  { strength: 100, label: '极致通透', shortLabel: '100%', desc: '零赋色纯原生液态玻璃折射，还原最强沉浸光感' }
];

export function normalizeDockGlassStrength(raw: number): number {
  if (!Number.isFinite(raw)) {
    return DOCK_GLASS_STRENGTH_DEFAULT;
  }
  const clamped: number = Math.max(DOCK_GLASS_STRENGTH_MIN, Math.min(DOCK_GLASS_STRENGTH_MAX, raw));
  return Math.round(clamped);
}

export function dockGlassStrengthTierLabel(raw: number): string {
  const s: number = normalizeDockGlassStrength(raw);
  for (let i = 0; i < DOCK_GLASS_PRESETS.length; i++) {
    if (DOCK_GLASS_PRESETS[i].strength === s) {
      return DOCK_GLASS_PRESETS[i].label;
    }
  }
  if (s >= 90) {
    return '极致通透';
  }
  if (s >= DOCK_GLASS_INVERT_THRESHOLD) {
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

export function dockGlassStrengthSummary(raw: number): string {
  const s: number = normalizeDockGlassStrength(raw);
  return dockGlassStrengthTierLabel(s) + ' · ' + String(s) + '%';
}

/**
 * 双皮肤液态玻璃材质引擎（移植自 Agent Mobile）：
 * - hdsOn = true ：沉浸光感 · 液态玻璃（原生 API 26 ImmersiveMaterial + Rosen 实时玻璃模糊）
 * - hdsOn = false：经典实色 · 高对比皮肤（零模糊纯实色卡片 + 1px 清晰边框）
 */
export class Mat {
  private static barCache: uiMaterial.Material | undefined = undefined;
  private static capsuleCache: uiMaterial.Material | undefined = undefined;
  private static titlePillCache: uiMaterial.Material | undefined = undefined;
  private static dockCapsuleCache: uiMaterial.Material | undefined = undefined;
  private static storyOrbCache: uiMaterial.Material | undefined = undefined;
  private static videoCtrlCache: uiMaterial.Material | undefined = undefined;
  private static videoCtrlStaticCache: uiMaterial.Material | undefined = undefined;
  private static overlayCache: uiMaterial.Material | undefined = undefined;
  private static sheetCache: uiMaterial.Material | undefined = undefined;
  private static thickCache: uiMaterial.Material | undefined = undefined;
  private static cachedQuality: string = '';
  private static cachedDark: boolean = false;
  private static cachedDockStrength: number = -1;

  private static hwImmersive: boolean | undefined = undefined;
  private static hwMaterial: boolean | undefined = undefined;
  private static hwLowCompute: boolean | undefined = undefined;

  static invalidate(): void {
    Mat.barCache = undefined;
    Mat.capsuleCache = undefined;
    Mat.titlePillCache = undefined;
    Mat.dockCapsuleCache = undefined;
    Mat.storyOrbCache = undefined;
    Mat.videoCtrlCache = undefined;
    Mat.videoCtrlStaticCache = undefined;
    Mat.overlayCache = undefined;
    Mat.sheetCache = undefined;
    Mat.thickCache = undefined;
    Mat.cachedQuality = '';
    Mat.cachedDockStrength = -1;
  }

  private static hexAlpha(alpha: number): string {
    const clamped: number = Math.max(0, Math.min(255, Math.round(alpha)));
    const hex: string = clamped.toString(16).toUpperCase();
    return hex.length < 2 ? ('0' + hex) : hex;
  }

  static resolveDockGlassStrength(strength?: number): number {
    if (strength !== undefined && Number.isFinite(strength)) {
      return normalizeDockGlassStrength(strength);
    }
    const stored: number | undefined = AppStorage.get<number>('dockGlassStrength');
    return stored !== undefined ? normalizeDockGlassStrength(stored) : DOCK_GLASS_STRENGTH_DEFAULT;
  }

  private static resolveQuality(quality: string = ''): string {
    return quality !== '' ? quality : (AppStorage.get<string>('materialQuality') ?? 'exquisite');
  }

  private static syncCache(dark: boolean = Tokens.isDark, quality: string = ''): string {
    const q: string = Mat.resolveQuality(quality);
    if (q !== Mat.cachedQuality || dark !== Mat.cachedDark) {
      Mat.barCache = undefined;
      Mat.capsuleCache = undefined;
      Mat.titlePillCache = undefined;
      Mat.dockCapsuleCache = undefined;
      Mat.storyOrbCache = undefined;
      Mat.videoCtrlCache = undefined;
      Mat.videoCtrlStaticCache = undefined;
      Mat.overlayCache = undefined;
      Mat.sheetCache = undefined;
      Mat.thickCache = undefined;
      Mat.cachedQuality = q;
      Mat.cachedDark = dark;
      Mat.cachedDockStrength = -1;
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
    colorInvert: boolean = false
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
      if (lightColor !== undefined) {
        const light: uiMaterial.LightEffectOptions = { color: lightColor };
        opts.lightEffect = light;
      }
      return new uiMaterial.ImmersiveMaterial(opts);
    } catch (_e) {
      return uiMaterial.Material.empty;
    }
  }

  static bar(dark: boolean = Tokens.isDark, quality: string = ''): uiMaterial.Material {
    Mat.syncCache(dark, quality);
    if (Mat.barCache === undefined) {
      Mat.barCache = Mat.make(
        uiMaterial.ImmersiveStyle.REGULAR,
        dark ? '#8C121620' : '#A6FFFFFF',
        false,
        false,
        dark ? '#66FFFFFF' : '#CCFFFFFF',
        false
      );
    }
    return Mat.barCache as uiMaterial.Material;
  }

  /** 顶部/底部可交互悬浮圆钮与胶囊（导航标题栏 / 底部 TabBar 作用域内生效原生折射光感 + 随底色自动黑白反色） */
  static capsule(on: boolean, inScope: boolean = true, dark: boolean = Tokens.isDark, quality: string = ''): uiMaterial.Material {
    if (!Mat.useNativeGlass(on, inScope, quality)) {
      return uiMaterial.Material.empty;
    }
    const q: string = Mat.syncCache(dark, quality);
    if (Mat.capsuleCache === undefined) {
      const isSoft: boolean = q === 'soft';
      const tint: string | undefined = isSoft && !Mat.isLowComputeLevel()
        ? (dark ? '#2B161B26' : '#33FFFFFF')
        : undefined;
      Mat.capsuleCache = Mat.make(
        isSoft ? uiMaterial.ImmersiveStyle.THIN : uiMaterial.ImmersiveStyle.ULTRA_THIN,
        tint,
        true,
        true,
        dark ? '#99FFFFFF' : '#FFFFFFFF',
        true
      );
    }
    return Mat.capsuleCache as uiMaterial.Material;
  }

  /** 顶部非交互/展示型悬浮标题胶囊（轻盈通透折射 + 随底色自动黑白反色） */
  static titlePill(on: boolean, interactive: boolean = false, inScope: boolean = true, dark: boolean = Tokens.isDark, quality: string = ''): uiMaterial.Material {
    if (interactive) {
      return Mat.capsule(on, inScope, dark, quality);
    }
    if (!Mat.useNativeGlass(on, inScope, quality)) {
      return uiMaterial.Material.empty;
    }
    const q: string = Mat.syncCache(dark, quality);
    if (Mat.titlePillCache === undefined) {
      const isSoft: boolean = q === 'soft';
      const tint: string | undefined = isSoft && !Mat.isLowComputeLevel()
        ? (dark ? '#2E161B26' : '#36FFFFFF')
        : undefined;
      Mat.titlePillCache = Mat.make(
        isSoft ? uiMaterial.ImmersiveStyle.THIN : uiMaterial.ImmersiveStyle.ULTRA_THIN,
        tint,
        false,
        true,
        dark ? '#8CFFFFFF' : '#FFFFFFFF',
        true
      );
    }
    return Mat.titlePillCache as uiMaterial.Material;
  }

  /** 当前底部 Dock 栏是否启用原生随底色自动变深反色（需原生沉浸光感开启、非低算力档且光感强度 ≥ 60%） */
  static dockUsesColorInvert(on: boolean, inScope: boolean = true, quality: string = '', strength?: number): boolean {
    if (!Mat.useNativeGlass(on, inScope, quality) || Mat.isLowComputeLevel()) {
      return false;
    }
    return Mat.resolveDockGlassStrength(strength) >= DOCK_GLASS_INVERT_THRESHOLD;
  }

  /**
   * 底部悬浮主导航胶囊与底栏快捷圆钮（横向 Tabs BarPosition.End TabBar 作用域内原生折射光感）：
   * - 支持 0%~100% 底部沉浸光感强度实时无级调节；
   * - ≥ 60%（默认 80%）：ULTRA_THIN/THIN 超薄液态玻璃 + 极轻/零赋色 + 系统自动随底色变深反色（100% 还原零赋色纯原生折射）；
   * - < 60%：渐进增强半透明磨砂底衬并固定高对比前景色，兼顾可读性与防异质封面反色干扰。
   */
  static dockCapsule(
    on: boolean,
    inScope: boolean = true,
    dark: boolean = Tokens.isDark,
    quality: string = '',
    strength?: number
  ): uiMaterial.Material {
    if (!Mat.useNativeGlass(on, inScope, quality)) {
      return uiMaterial.Material.empty;
    }
    const q: string = Mat.syncCache(dark, quality);
    const s: number = Mat.resolveDockGlassStrength(strength);
    if (s !== Mat.cachedDockStrength) {
      Mat.dockCapsuleCache = undefined;
      Mat.cachedDockStrength = s;
    }
    if (Mat.dockCapsuleCache === undefined) {
      const isSoft: boolean = q === 'soft';
      const invert: boolean = !Mat.isLowComputeLevel() && s >= DOCK_GLASS_INVERT_THRESHOLD;
      let style: uiMaterial.ImmersiveStyle;
      if (s >= 75) {
        style = (isSoft && s < 90) ? uiMaterial.ImmersiveStyle.THIN : uiMaterial.ImmersiveStyle.ULTRA_THIN;
      } else if (s >= 45) {
        style = uiMaterial.ImmersiveStyle.THIN;
      } else if (s >= 20) {
        style = uiMaterial.ImmersiveStyle.REGULAR;
      } else {
        style = uiMaterial.ImmersiveStyle.THICK;
      }

      let tint: string | undefined = undefined;
      if (Mat.isLowComputeLevel()) {
        const tLow: number = s / 100;
        const lowAlpha: number = dark
          ? (0xE6 - tLow * (0xE6 - 0xB8))
          : (0xEB - tLow * (0xEB - 0xC2));
        tint = '#' + Mat.hexAlpha(lowAlpha) + (dark ? '161B26' : 'FFFFFF');
      } else if (s < 95) {
        if (s >= DOCK_GLASS_INVERT_THRESHOLD) {
          const frac: number = (95 - s) / 35;
          const baseAlpha: number = dark
            ? (0x0A + frac * (0x3A - 0x0A))
            : (0x0A + frac * (0x3D - 0x0A));
          const softBoost: number = isSoft ? 0x10 : 0;
          tint = '#' + Mat.hexAlpha(baseAlpha + softBoost) + (dark ? '141A26' : 'FFFFFF');
        } else {
          const frac: number = (DOCK_GLASS_INVERT_THRESHOLD - s) / DOCK_GLASS_INVERT_THRESHOLD;
          const baseAlpha: number = dark
            ? (0x66 + frac * (0xCC - 0x66))
            : (0x64 + frac * (0xCC - 0x64));
          const softBoost: number = isSoft ? 0x0C : 0;
          tint = '#' + Mat.hexAlpha(Math.min(0xDC, baseAlpha + softBoost)) + (dark ? '141A26' : 'FFFFFF');
        }
      }

      const t: number = s / 100;
      const lightAlpha: number = dark
        ? (0x47 + t * (0xB8 - 0x47))
        : (0x80 + t * (0xFF - 0x80));
      const lightColor: string = '#' + Mat.hexAlpha(lightAlpha) + 'FFFFFF';

      Mat.dockCapsuleCache = Mat.make(
        style,
        tint,
        true,
        true,
        lightColor,
        invert
      );
    }
    return Mat.dockCapsuleCache as uiMaterial.Material;
  }

  /**
   * 竖屏 Story 视频浮层互动圆钮原生沉浸光感材质（需置于横向 Tabs BarPosition.End 作用域内生效）：
   * - 精美档（高/中算力）：零赋色 ULTRA_THIN 液态玻璃折射 + 实时视频底色映射与自动反色 + 触控形变与光感反馈；
   * - 轻柔档：THIN 轻暗玻璃底衬，降低高对比画面折射干扰；
   * - 低算力设备：深半透赋色并关闭反色，确保视频画面上图标始终清晰可读。
   */
  static storyOrb(on: boolean, inScope: boolean = true, dark: boolean = Tokens.isDark, quality: string = ''): uiMaterial.Material {
    if (!Mat.useNativeGlass(on, inScope, quality)) {
      return uiMaterial.Material.empty;
    }
    const q: string = Mat.syncCache(dark, quality);
    if (Mat.storyOrbCache === undefined) {
      const isSoft: boolean = q === 'soft';
      const lowCompute: boolean = Mat.isLowComputeLevel();
      const tint: string | undefined = lowCompute
        ? '#99141A26'
        : (isSoft ? '#2E101622' : undefined);
      Mat.storyOrbCache = Mat.make(
        isSoft ? uiMaterial.ImmersiveStyle.THIN : uiMaterial.ImmersiveStyle.ULTRA_THIN,
        tint,
        true,
        true,
        '#CCFFFFFF',
        !lowCompute
      );
    }
    return Mat.storyOrbCache as uiMaterial.Material;
  }

  /** Story 浮层互动圆钮默认图标色：采用系统可反色高对比资源 font_on_primary（浅深色默认纯白，高光背景由原生 colorInvert 智能反色），彻底规避浅色模式下暗底/黑边图标变黑不可读 */
  static storyOrbIcon(on: boolean, inScope: boolean = true, quality: string = ''): ResourceColor {
    if (Mat.useNativeGlass(on, inScope, quality) && !Mat.isLowComputeLevel()) {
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

  /** Story 浮层互动圆钮 Rosen GPU 实时背景映射模糊回退（非原生设备开启沉浸光感时实时采样映射视频画面，原生时返回 undefined 严防双重模糊） */
  static storyOrbEffect(on: boolean, inScope: boolean = true, quality: string = ''): BackgroundEffectOptions | undefined {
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
    const opts: BackgroundEffectOptions = {
      radius: isSoft ? 14 : 22,
      saturation: isSoft ? 1.25 : 1.5,
      brightness: 1.0,
      color: isSoft ? '#52101622' : '#36101622',
      adaptiveColor: AdaptiveColor.AVERAGE,
      policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    };
    return opts;
  }

  /** Story 浮层互动圆钮描边：原生材质自带光学折射高光环不再叠加硬边框，GPU 回退态提供轻盈透亮光边 */
  static storyOrbBorder(on: boolean, inScope: boolean = true, quality: string = ''): BorderOptions {
    if (Mat.useNativeGlass(on, inScope, quality)) {
      const none: BorderOptions = { width: 0, color: Color.Transparent };
      return none;
    }
    if (!on || Mat.resolveQuality(quality) === 'smooth') {
      const flat: BorderOptions = { width: 0.5, color: '#26FFFFFF' };
      return flat;
    }
    const rim: BorderOptions = { width: 0.85, color: '#59FFFFFF' };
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
   * - 精美档（高/中算力）：零赋色 ULTRA_THIN 原生液态玻璃折射 + 实时画面底色映射与自动反色 + 触控形变与光感反馈（与 storyOrb 完全统一）；
   * - 轻柔档：THIN 轻暗玻璃底衬，降低高对比画面折射干扰；
   * - 低算力设备：深半透赋色并关闭反色，确保视频画面上图标与文案清晰可读。
   */
  static videoCtrl(
    on: boolean,
    interactive: boolean = true,
    inScope: boolean = true,
    dark: boolean = Tokens.isDark,
    quality: string = ''
  ): uiMaterial.Material {
    if (!Mat.useNativeGlass(on, inScope, quality)) {
      return uiMaterial.Material.empty;
    }
    const q: string = Mat.syncCache(dark, quality);
    const isSoft: boolean = q === 'soft';
    const lowCompute: boolean = Mat.isLowComputeLevel();
    const tint: string | undefined = lowCompute
      ? '#99141A26'
      : (isSoft ? '#2E101622' : undefined);
    const style: uiMaterial.ImmersiveStyle = isSoft
      ? uiMaterial.ImmersiveStyle.THIN
      : uiMaterial.ImmersiveStyle.ULTRA_THIN;
    if (interactive) {
      if (Mat.videoCtrlCache === undefined) {
        Mat.videoCtrlCache = Mat.make(style, tint, true, true, '#CCFFFFFF', !lowCompute);
      }
      return Mat.videoCtrlCache as uiMaterial.Material;
    }
    if (Mat.videoCtrlStaticCache === undefined) {
      Mat.videoCtrlStaticCache = Mat.make(style, tint, false, true, '#CCFFFFFF', !lowCompute);
    }
    return Mat.videoCtrlStaticCache as uiMaterial.Material;
  }

  static videoCtrlIcon(
    on: boolean,
    inScope: boolean = true,
    quality: string = '',
    fallback: string = '#FFFFFF'
  ): ResourceColor {
    if (Mat.useNativeGlass(on, inScope, quality) && !Mat.isLowComputeLevel()) {
      return $r('sys.color.font_on_primary');
    }
    return fallback;
  }

  static videoCtrlSubIcon(
    on: boolean,
    inScope: boolean = true,
    quality: string = '',
    fallback: string = '#CCFFFFFF'
  ): ResourceColor {
    if (Mat.useNativeGlass(on, inScope, quality) && !Mat.isLowComputeLevel()) {
      return $r('sys.color.font_on_primary');
    }
    return fallback;
  }

  static videoCtrlFg(
    on: boolean,
    inScope: boolean = true,
    quality: string = '',
    fallback: string = '#FFFFFF'
  ): ResourceColor {
    if (Mat.useNativeGlass(on, inScope, quality) && !Mat.isLowComputeLevel()) {
      return $r('sys.color.font_on_primary');
    }
    return fallback;
  }

  static videoCtrlSubFg(
    on: boolean,
    inScope: boolean = true,
    quality: string = '',
    fallback: string = '#CCFFFFFF'
  ): ResourceColor {
    if (Mat.useNativeGlass(on, inScope, quality) && !Mat.isLowComputeLevel()) {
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
    quality: string = ''
  ): BackgroundEffectOptions | undefined {
    if (!on || Mat.useNativeGlass(on, inScope, quality)) {
      return undefined;
    }
    const q: string = Mat.resolveQuality(quality);
    if (q === 'smooth') {
      return undefined;
    }
    const isSoft: boolean = q === 'soft';
    const opts: BackgroundEffectOptions = {
      radius: isSoft ? 14 : 22,
      saturation: isSoft ? 1.25 : 1.5,
      brightness: 0.96,
      color: isSoft ? '#66141A26' : '#52141A26',
      adaptiveColor: AdaptiveColor.AVERAGE,
      policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    };
    return opts;
  }

  static videoCtrlBorder(
    on: boolean,
    inScope: boolean = true,
    quality: string = '',
    legacyBorder?: BorderOptions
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
    const rim: BorderOptions = { width: 0.9, color: '#6BFFFFFF' };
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

  static overlay(glass: boolean, dark: boolean = Tokens.isDark, quality: string = ''): uiMaterial.Material {
    if (!Mat.useNativeGlass(glass, true, quality)) {
      return uiMaterial.Material.empty;
    }
    Mat.syncCache(dark, quality);
    if (Mat.overlayCache === undefined) {
      Mat.overlayCache = Mat.make(
        uiMaterial.ImmersiveStyle.THIN,
        dark ? '#38141A26' : '#3BFFFFFF',
        false,
        true,
        dark ? '#73FFFFFF' : '#F2FFFFFF',
        false
      );
    }
    return Mat.overlayCache as uiMaterial.Material;
  }

  static thick(glass: boolean, dark: boolean = Tokens.isDark, quality: string = ''): uiMaterial.Material {
    if (!Mat.useNativeGlass(glass, true, quality)) {
      return uiMaterial.Material.empty;
    }
    Mat.syncCache(dark, quality);
    if (Mat.thickCache === undefined) {
      Mat.thickCache = Mat.make(
        uiMaterial.ImmersiveStyle.ULTRA_THICK,
        dark ? '#EB1C2333' : '#F5FFFFFF',
        false,
        true,
        dark ? '#8CFFFFFF' : '#FFFFFFFF',
        false
      );
    }
    return Mat.thickCache as uiMaterial.Material;
  }

  /** 半模态面板专用沉浸光感材质：常规场景采用高可读 THICK，全屏视频叠层（overVideo=true）升级为 ULTRA_THICK 严防视频底色透出致选项发浅难辨 */
  static sheetMaterial(
    glass: boolean,
    dark: boolean = Tokens.isDark,
    quality: string = '',
    overVideo: boolean = false
  ): uiMaterial.Material {
    if (!Mat.useNativeGlass(glass, true, quality)) {
      return uiMaterial.Material.empty;
    }
    if (overVideo) {
      return Mat.thick(glass, dark, quality);
    }
    Mat.syncCache(dark, quality);
    if (Mat.sheetCache === undefined) {
      Mat.sheetCache = Mat.make(
        uiMaterial.ImmersiveStyle.THICK,
        dark ? '#D9171B24' : '#EBF7F9FC',
        false,
        true,
        dark ? '#80FFFFFF' : '#F7FFFFFF',
        false
      );
    }
    return Mat.sheetCache as uiMaterial.Material;
  }

  /** 悬浮胶囊/圆钮主文字色：原生沉浸光感下返回系统可自动反色资源，否则按当前深浅主题返回静态令牌 */
  static floatingFg(glass: boolean, inScope: boolean = true, dark: boolean = Tokens.isDark, quality: string = ''): ResourceColor {
    if (Mat.useNativeGlass(glass, inScope, quality)) {
      return $r('sys.color.font_primary');
    }
    return dark ? '#F2F4F8' : '#18191C';
  }

  /** 悬浮胶囊/圆钮次级文字色：原生沉浸光感下返回系统可自动反色资源 */
  static floatingSubFg(glass: boolean, inScope: boolean = true, dark: boolean = Tokens.isDark, quality: string = ''): ResourceColor {
    if (Mat.useNativeGlass(glass, inScope, quality)) {
      return $r('sys.color.font_secondary');
    }
    return dark ? '#A0A9B8' : '#61666D';
  }

  /** 悬浮胶囊/圆钮主图标色：原生沉浸光感下返回系统可自动反色资源 */
  static floatingIcon(glass: boolean, inScope: boolean = true, dark: boolean = Tokens.isDark, quality: string = ''): ResourceColor {
    if (Mat.useNativeGlass(glass, inScope, quality)) {
      return $r('sys.color.icon_primary');
    }
    return dark ? '#F2F4F8' : '#18191C';
  }

  /** 悬浮胶囊/圆钮次级图标色：原生沉浸光感下返回系统可自动反色资源 */
  static floatingSubIcon(glass: boolean, inScope: boolean = true, dark: boolean = Tokens.isDark, quality: string = ''): ResourceColor {
    if (Mat.useNativeGlass(glass, inScope, quality)) {
      return $r('sys.color.icon_secondary');
    }
    return dark ? '#A0A9B8' : '#61666D';
  }

  /** 底部 Dock 栏主图标色：高强度原生光感开启自动反色时跟随系统反色资源，低强度磨砂/实色下固定高对比主题纯色 */
  static dockIcon(
    dark: boolean = Tokens.isDark,
    glass: boolean = true,
    quality: string = '',
    strength?: number
  ): ResourceColor {
    if (Mat.dockUsesColorInvert(glass, true, quality, strength)) {
      return $r('sys.color.icon_primary');
    }
    return dark ? '#F2F4F8' : '#18191C';
  }

  /** 底部 Dock 栏未选中页签图标色：高强度自动反色下采用高辨识 primary 反色资源，低强度下采用固定高对比色 */
  static dockTabIcon(
    dark: boolean = Tokens.isDark,
    glass: boolean = true,
    quality: string = '',
    strength?: number
  ): ResourceColor {
    if (Mat.dockUsesColorInvert(glass, true, quality, strength)) {
      return $r('sys.color.icon_primary');
    }
    return dark ? '#DCE2EC' : '#262A33';
  }

  /** 底部 Dock 栏未选中页签文字色：高强度自动反色下采用高辨识 primary 反色资源，低强度下采用固定高对比色 */
  static dockTabFg(
    dark: boolean = Tokens.isDark,
    glass: boolean = true,
    quality: string = '',
    strength?: number
  ): ResourceColor {
    if (Mat.dockUsesColorInvert(glass, true, quality, strength)) {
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

  /** 外观设置预览舞台专用底栏光感模糊参数（直观实时呈现不同强度档位的通透与磨砂变化） */
  static dockPreviewEffect(dark: boolean, strength: number, quality: string = ''): BackgroundEffectOptions {
    const q: string = Mat.resolveQuality(quality);
    return Mat.buildDockBlurEffect(dark, q === 'soft', normalizeDockGlassStrength(strength));
  }

  private static buildDockBlurEffect(dark: boolean, isSoft: boolean, strength: number): BackgroundEffectOptions {
    const t: number = normalizeDockGlassStrength(strength) / 100;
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

  /** 悬浮胶囊/圆钮模糊回退：原生沉浸光感开启时返回 undefined，严格杜绝重复叠加模糊 */
  static floatingEffect(glass: boolean, inScope: boolean = true, dense: boolean = false, dark: boolean = Tokens.isDark, quality: string = ''): BackgroundEffectOptions | undefined {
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
    return Mat.glassEffect(true, dense, dark, q);
  }

  /** 悬浮胶囊/圆钮描边：原生沉浸光感自带光学折射高光环，不再叠加硬边框 */
  static floatingBorder(glass: boolean, inScope: boolean = true, dark: boolean = Tokens.isDark, quality: string = ''): BorderOptions {
    if (Mat.useNativeGlass(glass, inScope, quality)) {
      const none: BorderOptions = { width: 0, color: Color.Transparent };
      return none;
    }
    return Mat.glassRimBorder(glass, dark);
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

  /** 页面内悬浮玻璃材质（支持 精美/轻柔/流畅 三档实时切换） */
  static glassEffect(glass: boolean, dense: boolean = false, dark: boolean = Tokens.isDark, quality: string = ''): BackgroundEffectOptions {
    const q: string = Mat.resolveQuality(quality);
    if (!glass || q === 'smooth') {
      const off: BackgroundEffectOptions = { radius: 0, color: Color.Transparent };
      return off;
    }
    const isSoft: boolean = q === 'soft';
    const opts: BackgroundEffectOptions = {
      radius: isSoft ? (dense ? 18 : 14) : (dense ? 30 : 22),
      saturation: isSoft ? (dark ? 1.18 : 1.12) : (dark ? 1.45 : 1.35),
      brightness: dark ? 0.96 : 1.02,
      color: dense
        ? (dark ? (isSoft ? '#B3141A26' : '#9E141A26') : (isSoft ? '#BDFFFFFF' : '#A6FFFFFF'))
        : (dark ? (isSoft ? '#5A161B26' : '#42161B26') : (isSoft ? '#78FFFFFF' : '#52FFFFFF')),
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

  static glassRimBorder(glass: boolean, dark: boolean = Tokens.isDark): BorderOptions {
    const b: BorderOptions = {
      width: 1,
      color: glass ? (dark ? '#4DFFFFFF' : '#CCFFFFFF') : (dark ? '#262D3B' : '#E4E8F0')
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

  static cardBg(glass: boolean): string {
    return glass ? Tokens.glassStrong : Tokens.surface;
  }

  static cardBorderColor(glass: boolean): string {
    if (glass) {
      return Tokens.isDark ? '#2BFFFFFF' : '#BAFFFFFF';
    }
    return Tokens.line;
  }

  static cardBorder(glass: boolean): BorderOptions {
    const b: BorderOptions = {
      width: 1,
      color: Mat.cardBorderColor(glass)
    };
    return b;
  }

  static cardShadow(glass: boolean): ShadowOptions {
    if (glass) {
      const s: ShadowOptions = {
        radius: 16,
        color: Tokens.isDark ? '#38000000' : '#141C2C4D',
        offsetX: 0,
        offsetY: 5
      };
      return s;
    }
    const empty: ShadowOptions = { radius: 0, color: Color.Transparent };
    return empty;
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

  static floatBorderColor(glass: boolean): string {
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
    transition?: TransitionEffect
  ): CustomPopupOptions {
    const native: boolean = Mat.useNativeGlass(glass, true);
    const smoothOff: boolean = glass && Mat.resolveQuality('') === 'smooth';
    const opts: CustomPopupOptions = {
      builder: builder,
      placement: placement,
      popupColor: (!glass || smoothOff)
        ? Tokens.surface
        : (native ? Color.Transparent : (Tokens.isDark ? '#CC141A26' : '#E0FFFFFF')),
      backgroundBlurStyle: (!glass || native || smoothOff)
        ? BlurStyle.NONE
        : BlurStyle.COMPONENT_THICK,
      systemMaterial: native ? Mat.sheetMaterial(true, Tokens.isDark, '', false) : uiMaterial.Material.empty,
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
    overVideo: boolean = false
  ): SheetOptions {
    const native: boolean = Mat.useNativeGlass(glass, true);
    const smoothOff: boolean = glass && Mat.resolveQuality('') === 'smooth';
    const winW: number = AppStorage.get<number>('playerWinWidthVp') ?? AppStorage.get<number>('winWidthVp') ?? 390;
    const fallbackGlassBg: ResourceColor = overVideo
      ? (Tokens.isDark ? '#EB171B24' : '#F2FFFFFF')
      : (Tokens.isDark ? '#D9171B24' : '#E8FFFFFF');
    const opts: SheetOptions = {
      height: height,
      preferType: SheetType.BOTTOM,
      dragBar: dragBar,
      showClose: showClose,
      enableOutsideInteractive: false,
      backgroundColor: (!glass || smoothOff)
        ? Tokens.surface
        : (native ? Color.Transparent : fallbackGlassBg),
      blurStyle: (!glass || native || smoothOff)
        ? BlurStyle.NONE
        : (overVideo ? BlurStyle.COMPONENT_ULTRA_THICK : BlurStyle.COMPONENT_THICK),
      maskColor: glass
        ? (Tokens.isDark ? '#2B000000' : (overVideo ? '#24000000' : '#140F172A'))
        : (Tokens.isDark ? '#73000000' : '#400F172A'),
      borderWidth: 1,
      borderColor: glass ? Mat.floatBorderColor(true) : Tokens.line,
      systemMaterial: native ? Mat.sheetMaterial(true, Tokens.isDark, '', overVideo) : uiMaterial.Material.empty,
      onDisappear: onDisappear
    };
    if (winW >= BREAKPOINT_SM_END) {
      opts.width = Math.min(600, Math.max(420, Math.round(winW - 48)));
    }
    return opts;
  }
}
