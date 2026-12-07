import uiMaterial from '@ohos.arkui.uiMaterial';
import { hdsMaterial } from '@kit.UIDesignKit';
import { BREAKPOINT_SM_END } from './Adaptive';
import { Tokens } from './Tokens';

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
  private static overlayCache: uiMaterial.Material | undefined = undefined;
  private static thickCache: uiMaterial.Material | undefined = undefined;
  private static cachedQuality: string = '';
  private static cachedDark: boolean = false;

  private static hwImmersive: boolean | undefined = undefined;
  private static hwMaterial: boolean | undefined = undefined;
  private static hwLowCompute: boolean | undefined = undefined;

  static invalidate(): void {
    Mat.barCache = undefined;
    Mat.capsuleCache = undefined;
    Mat.titlePillCache = undefined;
    Mat.dockCapsuleCache = undefined;
    Mat.overlayCache = undefined;
    Mat.thickCache = undefined;
    Mat.cachedQuality = '';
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
      Mat.overlayCache = undefined;
      Mat.thickCache = undefined;
      Mat.cachedQuality = q;
      Mat.cachedDark = dark;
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

  /** 底部悬浮主导航胶囊与底栏快捷圆钮（横向 Tabs BarPosition.End TabBar 作用域内原生折射光感，叠加主题半透明磨砂赋色并固定高对比前景色，杜绝异质封面背景下的反色误判与发灰发暗） */
  static dockCapsule(on: boolean, inScope: boolean = true, dark: boolean = Tokens.isDark, quality: string = ''): uiMaterial.Material {
    if (!Mat.useNativeGlass(on, inScope, quality)) {
      return uiMaterial.Material.empty;
    }
    const q: string = Mat.syncCache(dark, quality);
    if (Mat.dockCapsuleCache === undefined) {
      const isSoft: boolean = q === 'soft';
      const tint: string = Mat.isLowComputeLevel()
        ? (dark ? '#E0161B26' : '#E8FFFFFF')
        : (isSoft
          ? (dark ? '#BF141A26' : '#C7FFFFFF')
          : (dark ? '#AD141A26' : '#A6FFFFFF'));
      Mat.dockCapsuleCache = Mat.make(
        isSoft ? uiMaterial.ImmersiveStyle.REGULAR : uiMaterial.ImmersiveStyle.THIN,
        tint,
        true,
        true,
        dark ? '#99FFFFFF' : '#FFFFFFFF',
        false
      );
    }
    return Mat.dockCapsuleCache as uiMaterial.Material;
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
        true,
        true,
        dark ? '#8CFFFFFF' : '#FFFFFFFF',
        false
      );
    }
    return Mat.thickCache as uiMaterial.Material;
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

  /** 底部 Dock 栏主图标色（搜索等快捷圆钮，高对比主题纯色，不受异质封面误反色影响） */
  static dockIcon(dark: boolean = Tokens.isDark): ResourceColor {
    return dark ? '#F2F4F8' : '#18191C';
  }

  /** 底部 Dock 栏未选中页签图标色（兼顾清晰辨识度与选中态层级） */
  static dockTabIcon(dark: boolean = Tokens.isDark): ResourceColor {
    return dark ? '#DCE2EC' : '#262A33';
  }

  /** 底部 Dock 栏未选中页签文字色（兼顾清晰辨识度与选中态层级） */
  static dockTabFg(dark: boolean = Tokens.isDark): ResourceColor {
    return dark ? '#DCE2EC' : '#262A33';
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
    const native: boolean = glass && Mat.isNativeSupported();
    const opts: CustomPopupOptions = {
      builder: builder,
      placement: placement,
      popupColor: glass
        ? (native ? Color.Transparent : (Tokens.isDark ? '#66141A26' : '#73FFFFFF'))
        : Tokens.surface,
      backgroundBlurStyle: glass
        ? (native ? BlurStyle.NONE : BlurStyle.COMPONENT_THIN)
        : BlurStyle.NONE,
      systemMaterial: native ? Mat.overlay(true) : uiMaterial.Material.empty,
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
    dragBar: boolean = true
  ): SheetOptions {
    const native: boolean = glass && Mat.isNativeSupported();
    const winW: number = AppStorage.get<number>('winWidthVp') ?? 390;
    const opts: SheetOptions = {
      height: height,
      preferType: SheetType.BOTTOM,
      dragBar: dragBar,
      showClose: showClose,
      enableOutsideInteractive: false,
      backgroundColor: glass
        ? (native ? Color.Transparent : (Tokens.isDark ? '#66141A26' : '#73FFFFFF'))
        : Tokens.surface,
      blurStyle: glass ? (native ? BlurStyle.NONE : BlurStyle.COMPONENT_THIN) : BlurStyle.NONE,
      maskColor: glass
        ? (Tokens.isDark ? '#2B000000' : '#140F172A')
        : (Tokens.isDark ? '#73000000' : '#400F172A'),
      borderWidth: 1,
      borderColor: glass ? Mat.floatBorderColor(true) : Tokens.line,
      systemMaterial: native ? Mat.overlay(true) : uiMaterial.Material.empty,
      onDisappear: onDisappear
    };
    if (winW >= BREAKPOINT_SM_END) {
      opts.width = Math.min(600, Math.max(420, Math.round(winW - 48)));
    }
    return opts;
  }
}
