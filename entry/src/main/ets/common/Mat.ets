import uiMaterial from '@ohos.arkui.uiMaterial';
import { hdsMaterial } from '@kit.UIDesignKit';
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

  private static hwImmersive: boolean | undefined = undefined;
  private static hwMaterial: boolean | undefined = undefined;

  static invalidate(): void {
    Mat.barCache = undefined;
    Mat.capsuleCache = undefined;
    Mat.titlePillCache = undefined;
    Mat.dockCapsuleCache = undefined;
    Mat.overlayCache = undefined;
    Mat.thickCache = undefined;
    Mat.cachedQuality = '';
  }

  private static syncQualityCache(): string {
    const q: string = AppStorage.get<string>('materialQuality') ?? 'exquisite';
    if (q !== Mat.cachedQuality) {
      Mat.barCache = undefined;
      Mat.capsuleCache = undefined;
      Mat.titlePillCache = undefined;
      Mat.dockCapsuleCache = undefined;
      Mat.overlayCache = undefined;
      Mat.thickCache = undefined;
      Mat.cachedQuality = q;
    }
    return q;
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
  static useNativeGlass(on: boolean, inScope: boolean = true): boolean {
    if (!on || !inScope || !Mat.isNativeSupported()) {
      return false;
    }
    const q: string = Mat.syncQualityCache();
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
    tintColor: string,
    interactive: boolean,
    applyShadow: boolean,
    lightColor?: string
  ): uiMaterial.Material {
    try {
      const opts: uiMaterial.ImmersiveOptions = {
        style: style,
        materialColor: tintColor,
        applyShadow: applyShadow,
        interactive: interactive
      };
      if (lightColor !== undefined) {
        const light: uiMaterial.LightEffectOptions = { color: lightColor };
        opts.lightEffect = light;
      }
      return new uiMaterial.ImmersiveMaterial(opts);
    } catch (_e) {
      return uiMaterial.Material.empty;
    }
  }

  static bar(): uiMaterial.Material {
    Mat.syncQualityCache();
    if (Mat.barCache === undefined) {
      Mat.barCache = Mat.make(
        uiMaterial.ImmersiveStyle.REGULAR,
        Tokens.isDark ? '#8C121620' : '#A6FFFFFF',
        false,
        false,
        Tokens.isDark ? '#66FFFFFF' : '#CCFFFFFF'
      );
    }
    return Mat.barCache as uiMaterial.Material;
  }

  /** 顶部/底部可交互悬浮圆钮与胶囊（导航标题栏 / 底部 TabBar 作用域内生效原生折射光感） */
  static capsule(on: boolean, inScope: boolean = true): uiMaterial.Material {
    if (!Mat.useNativeGlass(on, inScope)) {
      return uiMaterial.Material.empty;
    }
    const q: string = Mat.syncQualityCache();
    if (Mat.capsuleCache === undefined) {
      const isSoft: boolean = q === 'soft';
      Mat.capsuleCache = Mat.make(
        isSoft ? uiMaterial.ImmersiveStyle.THIN : uiMaterial.ImmersiveStyle.ULTRA_THIN,
        Tokens.isDark
          ? (isSoft ? '#3D161B26' : '#29161B26')
          : (isSoft ? '#45FFFFFF' : '#29FFFFFF'),
        true,
        true,
        Tokens.isDark ? '#99FFFFFF' : '#FFFFFFFF'
      );
    }
    return Mat.capsuleCache as uiMaterial.Material;
  }

  /** 顶部非交互/展示型悬浮标题胶囊（轻盈通透折射，不压暗底部文字） */
  static titlePill(on: boolean, interactive: boolean = false, inScope: boolean = true): uiMaterial.Material {
    if (interactive) {
      return Mat.capsule(on, inScope);
    }
    if (!Mat.useNativeGlass(on, inScope)) {
      return uiMaterial.Material.empty;
    }
    const q: string = Mat.syncQualityCache();
    if (Mat.titlePillCache === undefined) {
      const isSoft: boolean = q === 'soft';
      Mat.titlePillCache = Mat.make(
        isSoft ? uiMaterial.ImmersiveStyle.THIN : uiMaterial.ImmersiveStyle.ULTRA_THIN,
        Tokens.isDark
          ? (isSoft ? '#40161B26' : '#2B161B26')
          : (isSoft ? '#4AFFFFFF' : '#2EFFFFFF'),
        false,
        true,
        Tokens.isDark ? '#8CFFFFFF' : '#FFFFFFFF'
      );
    }
    return Mat.titlePillCache as uiMaterial.Material;
  }

  /** 底部悬浮主导航胶囊（横向 Tabs BarPosition.End TabBar 作用域内原生折射光感） */
  static dockCapsule(on: boolean, inScope: boolean = true): uiMaterial.Material {
    if (!Mat.useNativeGlass(on, inScope)) {
      return uiMaterial.Material.empty;
    }
    const q: string = Mat.syncQualityCache();
    if (Mat.dockCapsuleCache === undefined) {
      const isSoft: boolean = q === 'soft';
      Mat.dockCapsuleCache = Mat.make(
        isSoft ? uiMaterial.ImmersiveStyle.REGULAR : uiMaterial.ImmersiveStyle.THIN,
        Tokens.isDark
          ? (isSoft ? '#4D141A26' : '#33141A26')
          : (isSoft ? '#52FFFFFF' : '#33FFFFFF'),
        true,
        true,
        Tokens.isDark ? '#99FFFFFF' : '#FFFFFFFF'
      );
    }
    return Mat.dockCapsuleCache as uiMaterial.Material;
  }

  static overlay(glass: boolean): uiMaterial.Material {
    if (!Mat.useNativeGlass(glass, true)) {
      return uiMaterial.Material.empty;
    }
    Mat.syncQualityCache();
    if (Mat.overlayCache === undefined) {
      Mat.overlayCache = Mat.make(
        uiMaterial.ImmersiveStyle.THIN,
        Tokens.isDark ? '#38141A26' : '#3BFFFFFF',
        false,
        true,
        Tokens.isDark ? '#73FFFFFF' : '#F2FFFFFF'
      );
    }
    return Mat.overlayCache as uiMaterial.Material;
  }

  static thick(glass: boolean): uiMaterial.Material {
    if (!Mat.useNativeGlass(glass, true)) {
      return uiMaterial.Material.empty;
    }
    Mat.syncQualityCache();
    if (Mat.thickCache === undefined) {
      Mat.thickCache = Mat.make(
        uiMaterial.ImmersiveStyle.ULTRA_THICK,
        Tokens.isDark ? '#EB1C2333' : '#F5FFFFFF',
        true,
        true,
        Tokens.isDark ? '#8CFFFFFF' : '#FFFFFFFF'
      );
    }
    return Mat.thickCache as uiMaterial.Material;
  }

  /** 悬浮胶囊/圆钮底色：原生沉浸光感开启时必须完全透明，避免遮挡材质层 */
  static floatingBg(glass: boolean, inScope: boolean = true): ResourceColor {
    if (Mat.useNativeGlass(glass, inScope)) {
      return Color.Transparent;
    }
    if (!glass) {
      return Tokens.surface;
    }
    const q: string = AppStorage.get<string>('materialQuality') ?? 'exquisite';
    if (q === 'smooth') {
      return Tokens.isDark ? '#D9161B26' : '#EBFFFFFF';
    }
    return Color.Transparent;
  }

  /** 悬浮胶囊/圆钮模糊回退：原生沉浸光感开启时返回 undefined，严格杜绝重复叠加模糊 */
  static floatingEffect(glass: boolean, inScope: boolean = true, dense: boolean = false): BackgroundEffectOptions | undefined {
    if (Mat.useNativeGlass(glass, inScope)) {
      return undefined;
    }
    if (!glass) {
      return undefined;
    }
    const q: string = AppStorage.get<string>('materialQuality') ?? 'exquisite';
    if (q === 'smooth') {
      return undefined;
    }
    return Mat.glassEffect(true, dense);
  }

  /** 悬浮胶囊/圆钮描边：原生沉浸光感自带光学折射高光环，不再叠加硬边框 */
  static floatingBorder(glass: boolean, inScope: boolean = true): BorderOptions {
    if (Mat.useNativeGlass(glass, inScope)) {
      const none: BorderOptions = { width: 0, color: Color.Transparent };
      return none;
    }
    return Mat.glassRimBorder(glass);
  }

  /** 悬浮胶囊/圆钮阴影：原生沉浸光感开启 applyShadow 时返回 undefined，杜绝双重阴影 */
  static floatingShadow(glass: boolean, inScope: boolean = true): ShadowOptions | undefined {
    if (Mat.useNativeGlass(glass, inScope)) {
      return undefined;
    }
    if (!glass) {
      return Mat.floatShadow(false);
    }
    const q: string = AppStorage.get<string>('materialQuality') ?? 'exquisite';
    if (q === 'smooth') {
      return Mat.floatShadow(false);
    }
    return Mat.glassFloatShadow(true);
  }

  /** 页面内悬浮玻璃材质（支持 精美/轻柔/流畅 三档实时切换） */
  static glassEffect(glass: boolean, dense: boolean = false): BackgroundEffectOptions {
    const q: string = AppStorage.get<string>('materialQuality') ?? 'exquisite';
    if (!glass || q === 'smooth') {
      const off: BackgroundEffectOptions = { radius: 0, color: Color.Transparent };
      return off;
    }
    const isSoft: boolean = q === 'soft';
    const opts: BackgroundEffectOptions = {
      radius: isSoft ? (dense ? 18 : 14) : (dense ? 30 : 22),
      saturation: isSoft ? (Tokens.isDark ? 1.18 : 1.12) : (Tokens.isDark ? 1.45 : 1.35),
      brightness: Tokens.isDark ? 0.96 : 1.02,
      color: dense
        ? (Tokens.isDark ? (isSoft ? '#88141A26' : '#6E141A26') : (isSoft ? '#A6FFFFFF' : '#85FFFFFF'))
        : (Tokens.isDark ? (isSoft ? '#5A161B26' : '#42161B26') : (isSoft ? '#78FFFFFF' : '#52FFFFFF')),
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

  static glassRimBorder(glass: boolean): BorderOptions {
    const b: BorderOptions = {
      width: 1,
      color: glass ? (Tokens.isDark ? '#4DFFFFFF' : '#CCFFFFFF') : Tokens.line
    };
    return b;
  }

  static glassFloatShadow(glass: boolean): ShadowOptions {
    if (glass) {
      const s: ShadowOptions = {
        radius: 20,
        color: Tokens.isDark ? '#52000000' : '#1C1C2C4D',
        offsetX: 0,
        offsetY: 6
      };
      return s;
    }
    return Mat.floatShadow(false);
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

  static floatShadow(glass: boolean): ShadowOptions {
    if (glass) {
      const s: ShadowOptions = {
        radius: 24,
        color: Tokens.popShadow,
        offsetX: 0,
        offsetY: 8
      };
      return s;
    }
    const flat: ShadowOptions = {
      radius: 8,
      color: Tokens.isDark ? '#24000000' : '#10101828',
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
    const opts: SheetOptions = {
      height: height,
      dragBar: dragBar,
      showClose: showClose,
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
    return opts;
  }
}
