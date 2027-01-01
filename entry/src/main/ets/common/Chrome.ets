import { resolvePagePad } from './Adaptive';
import { Haptics } from './Haptics';
import {
  FLOATING_GLASS_INVERT_DEFAULT,
  FloatingGlassInvertMode,
  GLASS_STRENGTH_DEFAULT,
  GLASS_TOP_BAR_ON_DEFAULT,
  Mat,
  TOP_BAR_MASK_DEFAULT,
  TopBarMaskStyle,
  normalizeGlassStrength,
  normalizeTopBarMaskStyle,
  resolveRegionGlassActive
} from './Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from './Motion';
import {
  BOTTOM_BAR_MASK_DEFAULT,
  BottomBarMaskStyle,
  bottomMaskGradientColors,
  bottomMaskSolidBgColor,
  bottomMaskTopLineColor,
  isBottomAudioMiniBarOccupying,
  normalizeBottomBarMaskStyle,
  resolveSubPageBottomReserveVp
} from './SafeAreaReservePolicy';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette, resolveAppearanceThemeBg } from './ThemeAppearance';
import { ThemePalette, Tokens } from './Tokens';

export { TopBarMaskStyle, TOP_BAR_MASK_DEFAULT, normalizeTopBarMaskStyle } from './Mat';
export { BottomBarMaskStyle, BOTTOM_BAR_MASK_DEFAULT, normalizeBottomBarMaskStyle } from './SafeAreaReservePolicy';

/**
 * 全站悬浮顶栏几何与导航配置单一真源：
 * - Navigation / NavDestination 采用 BarStyle.STACK + Color.Transparent，悬浮栏独立保护滚动内容上方的标题区；
 * - 顶栏内全部圆钮与标题胶囊均落于原生标题栏作用域内，100% 激活 API 26 硬件 ImmersiveMaterial 液态折射光感。
 */
export class FloatingBarSpec {
  /** 单行悬浮顶栏内容高（上 6 + 42 胶囊 + 下 14 阴影余量 = 62vp） */
  static readonly SINGLE_H: number = 62;
  /** 双行悬浮顶栏内容高（首页含子分区浮签：6 + 40 + 8 + 32 + 16 = 102vp） */
  static readonly DOUBLE_H: number = 102;
  /** ignoreLayoutSafeArea(TOP) 下标题栏从 y=0 起算，由 builder 自动避让状态栏 topInset */
  static readonly BUILDER_ADDS_TOP_INSET: boolean = true;

  static titleH(topInset: number, doubleRow: boolean = false): number {
    const base: number = doubleRow ? FloatingBarSpec.DOUBLE_H : FloatingBarSpec.SINGLE_H;
    return FloatingBarSpec.BUILDER_ADDS_TOP_INSET ? (topInset + base) : base;
  }

  static titleTopPad(topInset: number): number {
    return FloatingBarSpec.BUILDER_ADDS_TOP_INSET ? (topInset + 6) : 6;
  }

  /** 滚动内容区顶部留白（静止时位于悬浮胶囊正下方约 8vp，也是滚动时标题底衬的淡出终点） */
  static contentTopPad(topInset: number, doubleRow: boolean = false): number {
    return topInset + (doubleRow ? 94 : 56);
  }

  /** 回弹时回到透明状态。路由切换时 Scroller 可能尚未挂载，此时维持原状态。 */
  static titleScrolledAt(y: number, previous: boolean): boolean {
    return Number.isFinite(y) ? y > 12 : previous;
  }

  static readTitleScrolled(scroller: Scroller, previous: boolean): boolean {
    try {
      return FloatingBarSpec.titleScrolledAt(scroller.currentOffset().yOffset, previous);
    } catch (_e) {
      return previous;
    }
  }

  /** 标准无遮罩叠层标题栏配置 */
  static titleOpts(): NavigationTitleOptions {
    const opts: NavigationTitleOptions = {
      barStyle: BarStyle.STACK,
      backgroundColor: Color.Transparent
    };
    return opts;
  }

  /** 可选顶部渐变玻璃遮罩总高（对齐标题栏安全高度，在导航胶囊下方留出平滑羽化收尾带，绝不硬切） */
  static topMaskHeightVp(topInset: number, doubleRow: boolean = false): number {
    return topInset + (doubleRow ? FloatingBarSpec.DOUBLE_H : FloatingBarSpec.SINGLE_H);
  }

  /** 顶部上层深柔焦核心带高度（平滑覆盖状态栏并向胶囊区渐弱，与外层柔焦叠出多级景深） */
  static topMaskCoreBlurHeightVp(topInset: number, totalHeightVp: number, immersive: boolean = false): number {
    const ratio: number = immersive ? 0.64 : 0.68;
    return Math.min(totalHeightVp, Math.max(topInset + 18, Math.round(totalHeightVp * ratio)));
  }

  /** 顶部柔焦层外延渐隐遮罩色标（白→透明，通过 DST_IN 让模糊本身自上而下羽化消失，消除一刀切硬边） */
  static topMaskOuterFadeStops(immersive: boolean = false): Array<[ResourceColor, number]> {
    if (immersive) {
      return [
        ['#FFFFFFFF', 0.0],
        ['#F7FFFFFF', 0.42],
        ['#B8FFFFFF', 0.68],
        ['#45FFFFFF', 0.86],
        ['#00FFFFFF', 1.0]
      ];
    }
    return [
      ['#FFFFFFFF', 0.0],
      ['#F0FFFFFF', 0.34],
      ['#9EFFFFFF', 0.62],
      ['#36FFFFFF', 0.84],
      ['#00FFFFFF', 1.0]
    ];
  }

  /** 顶部深柔焦核心带渐隐遮罩色标（状态栏区域饱满柔化，向胶囊中下部自然褪净） */
  static topMaskCoreFadeStops(): Array<[ResourceColor, number]> {
    return [
      ['#FFFFFFFF', 0.0],
      ['#D9FFFFFF', 0.38],
      ['#59FFFFFF', 0.72],
      ['#00FFFFFF', 1.0]
    ];
  }

  /** 顶部通透大气渐变色标（多段低不透明度平滑衰减，保留底层内容色彩透出而非一片实白） */
  static topMaskGradientColors(
    themeDark: boolean,
    pureBlackDark: boolean,
    blurActive: boolean = true,
    immersive: boolean = false
  ): Array<[ResourceColor, number]> {
    if (themeDark) {
      if (pureBlackDark) {
        if (!blurActive) {
          return [['#C4000000', 0.0], ['#8A000000', 0.28], ['#47000000', 0.58], ['#17000000', 0.82], ['#00000000', 1.0]];
        }
        if (immersive) {
          return [['#A3000000', 0.0], ['#75000000', 0.28], ['#40000000', 0.56], ['#17000000', 0.80], ['#00000000', 1.0]];
        }
        return [['#91000000', 0.0], ['#63000000', 0.26], ['#33000000', 0.54], ['#10000000', 0.80], ['#00000000', 1.0]];
      }
      if (!blurActive) {
        return [['#BA0B0D12', 0.0], ['#820B0D12', 0.28], ['#420B0D12', 0.58], ['#140B0D12', 0.82], ['#000B0D12', 1.0]];
      }
      if (immersive) {
        return [['#960B0D12', 0.0], ['#6B0B0D12', 0.28], ['#3B0B0D12', 0.56], ['#140B0D12', 0.80], ['#000B0D12', 1.0]];
      }
      return [['#870B0D12', 0.0], ['#5C0B0D12', 0.26], ['#2E0B0D12', 0.54], ['#0D0B0D12', 0.80], ['#000B0D12', 1.0]];
    }
    if (!blurActive) {
      return [['#B0F4F6F9', 0.0], ['#7AF4F6F9', 0.28], ['#3DF4F6F9', 0.58], ['#12F4F6F9', 0.82], ['#00F4F6F9', 1.0]];
    }
    if (immersive) {
      return [['#82F4F6F9', 0.0], ['#5EF4F6F9', 0.28], ['#33F4F6F9', 0.56], ['#12F4F6F9', 0.80], ['#00F4F6F9', 1.0]];
    }
    return [['#73F4F6F9', 0.0], ['#4FF4F6F9', 0.26], ['#26F4F6F9', 0.54], ['#0AF4F6F9', 0.80], ['#00F4F6F9', 1.0]];
  }

  private static hexAlpha(alpha: number): string {
    const clamped: number = Math.max(0, Math.min(255, Math.round(alpha)));
    const hex: string = clamped.toString(16).toUpperCase();
    return hex.length < 2 ? ('0' + hex) : hex;
  }

  /** 外层通透柔焦玻璃配置（极低底色浓度 + 适度提饱，同步响应 0%~100% 全局光感强度） */
  static topMaskBlurEffect(
    hdsOn: boolean,
    themeDark: boolean,
    pureBlackDark: boolean,
    quality: string = '',
    immersive: boolean = false,
    strength: number = GLASS_STRENGTH_DEFAULT
  ): BackgroundEffectOptions | undefined {
    if (!immersive && (!hdsOn || quality === 'smooth')) {
      return undefined;
    }
    const t: number = normalizeGlassStrength(strength) / 100;
    const baseRadius: number = immersive
      ? (!hdsOn || quality === 'smooth' ? 12 : (quality === 'soft' ? 15 : 22))
      : (quality === 'soft' ? 11 : 17);
    const radius: number = Math.max(8, Math.round(baseRadius + (0.8 - t) * 5));
    const baseAlpha: number = themeDark
      ? (pureBlackDark ? (immersive ? 0x21 : 0x1A) : (immersive ? 0x1F : 0x17))
      : (immersive ? 0x17 : 0x12);
    const alpha: number = Math.max(0x0A, Math.min(0x40, Math.round(baseAlpha + (0.8 - t) * 0x16)));
    const rgb: string = themeDark ? (pureBlackDark ? '000000' : '0B0D12') : 'F4F6F9';
    const baseSat: number = themeDark ? (immersive ? 1.38 : 1.32) : (immersive ? 1.30 : 1.26);
    const saturation: number = Number(Math.max(1.04, baseSat - (0.8 - t) * 0.24).toFixed(2));
    return {
      radius: radius,
      saturation: saturation,
      brightness: themeDark ? 0.95 : 1.03,
      color: '#' + FloatingBarSpec.hexAlpha(alpha) + rgb,
      adaptiveColor: AdaptiveColor.DEFAULT,
      policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    };
  }

  /** 上层核心深柔焦配置（仅在沉浸光感非流畅档启用，同步响应 0%~100% 全局光感强度） */
  static topMaskCoreBlurEffect(
    hdsOn: boolean,
    themeDark: boolean,
    pureBlackDark: boolean,
    quality: string = '',
    immersive: boolean = false,
    strength: number = GLASS_STRENGTH_DEFAULT
  ): BackgroundEffectOptions | undefined {
    if (!hdsOn || quality === 'smooth') {
      return undefined;
    }
    const t: number = normalizeGlassStrength(strength) / 100;
    const baseRadius: number = immersive
      ? (quality === 'soft' ? 22 : 34)
      : (quality === 'soft' ? 18 : 28);
    const radius: number = Math.max(12, Math.round(baseRadius + (0.8 - t) * 6));
    const baseAlpha: number = themeDark
      ? (pureBlackDark ? (immersive ? 0x26 : 0x1F) : (immersive ? 0x24 : 0x1C))
      : (immersive ? 0x1C : 0x14);
    const alpha: number = Math.max(0x0C, Math.min(0x48, Math.round(baseAlpha + (0.8 - t) * 0x18)));
    const rgb: string = themeDark ? (pureBlackDark ? '000000' : '0B0D12') : 'F4F6F9';
    const baseSat: number = themeDark ? (immersive ? 1.44 : 1.38) : (immersive ? 1.34 : 1.30);
    const saturation: number = Number(Math.max(1.06, baseSat - (0.8 - t) * 0.26).toFixed(2));
    return {
      radius: radius,
      saturation: saturation,
      brightness: themeDark ? 0.94 : 1.03,
      color: '#' + FloatingBarSpec.hexAlpha(alpha) + rgb,
      adaptiveColor: AdaptiveColor.DEFAULT,
      policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    };
  }

  /** 样式 2（纯色平滑渐隐）：零模糊 4 段背景色平滑渐隐（兼容浅色 / 深色 / AMOLED 纯黑） */
  static topMaskPureGradientColors(
    themeDark: boolean,
    pureBlackDark: boolean
  ): Array<[ResourceColor, number]> {
    if (themeDark) {
      if (pureBlackDark) {
        return [['#F0000000', 0.0], ['#BA000000', 0.44], ['#4D000000', 0.76], ['#00000000', 1.0]];
      }
      return [['#EB0B0D12', 0.0], ['#B50B0D12', 0.44], ['#470B0D12', 0.76], ['#000B0D12', 1.0]];
    }
    return [['#ECF4F6F9', 0.0], ['#B8F4F6F9', 0.44], ['#4DF4F6F9', 0.76], ['#00F4F6F9', 1.0]];
  }

  /** 默认样式仅保护标题文字，末端 8vp 羽化。多行筛选条、分栏面板按各自的实际内容起点计算。 */
  static topMaskScrollSafetyColors(
    themeDark: boolean,
    pureBlackDark: boolean,
    topInset: number = 40,
    doubleRow: boolean = false,
    contentTopVp: number = 0
  ): Array<[ResourceColor, number]> {
    const inset: number = Number.isFinite(topInset) ? Math.max(0, topInset) : 40;
    const total: number = Number.isFinite(contentTopVp) && contentTopVp > 0
      ? contentTopVp : FloatingBarSpec.contentTopPad(inset, doubleRow);
    const fadeStart: number = Math.max(0.5, Math.min(0.96, 1 - 8 / total));
    const rgb: string = resolveAppearanceThemeBg(themeDark, pureBlackDark).substring(1);
    const opaque: string = '#FF' + rgb;
    return [[opaque, 0], [opaque, fadeStart], ['#00' + rgb, 1]];
  }

  /** 样式 3（浓雾玻璃遮罩）：高度覆盖胶囊下方 +6vp；边缘过渡态（edgeOnly）严格贴合目标高度 */
  static denseFogMaskHeightVp(totalHeightVp: number, edgeOnly: boolean = false): number {
    if (edgeOnly) {
      return Math.max(36, totalHeightVp);
    }
    return Math.max(42, totalHeightVp + 6);
  }

  /** 样式 3（浓雾玻璃遮罩）：状态栏带单层强柔焦高度 */
  static denseFogBlurHeightVp(topInset: number, doubleRow: boolean, totalHeightVp: number): number {
    const isMulti: boolean = doubleRow || totalHeightVp > topInset + FloatingBarSpec.SINGLE_H + 16;
    const base: number = topInset + (isMulti ? 38 : 16);
    return Math.min(totalHeightVp, Math.max(topInset + 14, base));
  }

  /** 样式 3（浓雾玻璃遮罩）：4 段浓渐变色标（参考 d71974d，强遮挡高可读） */
  static denseFogGradientColors(
    themeDark: boolean,
    pureBlackDark: boolean
  ): Array<[ResourceColor, number]> {
    if (themeDark) {
      if (pureBlackDark) {
        return [['#F5000000', 0.0], ['#D9000000', 0.44], ['#6E000000', 0.76], ['#00000000', 1.0]];
      }
      return [['#F20B0D12', 0.0], ['#D40B0D12', 0.44], ['#660B0D12', 0.76], ['#000B0D12', 1.0]];
    }
    return [['#F2F4F6F9', 0.0], ['#D6F4F6F9', 0.44], ['#6BF4F6F9', 0.76], ['#00F4F6F9', 1.0]];
  }

  /** 样式 3（浓雾玻璃遮罩）：状态栏单层较强柔焦（默认 80% 强度精确还原 soft 14 / exquisite 22、sat 1.12、#5C/#66） */
  static denseFogBlurEffect(
    hdsOn: boolean,
    themeDark: boolean,
    pureBlackDark: boolean,
    quality: string = '',
    strength: number = GLASS_STRENGTH_DEFAULT
  ): BackgroundEffectOptions | undefined {
    if (!hdsOn || quality === 'smooth') {
      return undefined;
    }
    const t: number = normalizeGlassStrength(strength) / 100;
    const baseRadius: number = quality === 'soft' ? 14 : 22;
    const radius: number = Math.max(8, Math.round(baseRadius + (0.8 - t) * 4));
    const baseAlpha: number = themeDark ? 0x5C : 0x66;
    const alpha: number = Math.max(0x38, Math.min(0x88, Math.round(baseAlpha + (0.8 - t) * 0x1A)));
    const rgb: string = themeDark ? (pureBlackDark ? '000000' : '0B0D12') : 'F4F6F9';
    const saturation: number = Number(Math.max(1.04, 1.12 - (0.8 - t) * 0.08).toFixed(2));
    return {
      radius: radius,
      saturation: saturation,
      brightness: themeDark ? 0.94 : 1.03,
      color: '#' + FloatingBarSpec.hexAlpha(alpha) + rgb,
      adaptiveColor: AdaptiveColor.DEFAULT,
      policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    };
  }

  /** 样式 4（紧凑单层柔焦）：总高严格收紧止步于胶囊底边，不压下方卡片；窄边缘过渡态不反向撑高 */
  static compactMaskHeightVp(topInset: number, doubleRow: boolean, totalHeightVp: number): number {
    if (totalHeightVp < topInset + 52) {
      return Math.max(24, totalHeightVp);
    }
    if (doubleRow && totalHeightVp <= topInset + FloatingBarSpec.DOUBLE_H + 2) {
      return topInset + 90;
    }
    if (!doubleRow && totalHeightVp <= topInset + FloatingBarSpec.SINGLE_H + 2) {
      return topInset + 52;
    }
    return Math.max(topInset + 52, totalHeightVp - 10);
  }

  /** 样式 4（紧凑单层柔焦）：状态栏窄带柔焦高度（参考 23b2918；无状态栏局部窄边按比例收束防底边硬切漏出） */
  static compactBlurHeightVp(topInset: number, resolvedMaskHeightVp: number = 0): number {
    const base: number = Math.max(24, topInset + 4);
    if (resolvedMaskHeightVp > 0) {
      if (topInset <= 0) {
        return Math.max(16, Math.min(base, Math.round(resolvedMaskHeightVp * 0.48)));
      }
      return Math.min(resolvedMaskHeightVp, base);
    }
    return base;
  }

  /** 样式 4（紧凑单层柔焦）：4 段中度渐变色标（参考 23b2918） */
  static compactGradientColors(
    themeDark: boolean,
    pureBlackDark: boolean
  ): Array<[ResourceColor, number]> {
    if (themeDark) {
      if (pureBlackDark) {
        return [['#E6000000', 0.0], ['#B8000000', 0.46], ['#4D000000', 0.78], ['#00000000', 1.0]];
      }
      return [['#E60B0D12', 0.0], ['#B30B0D12', 0.46], ['#470B0D12', 0.78], ['#000B0D12', 1.0]];
    }
    return [['#EBF4F6F9', 0.0], ['#B8F4F6F9', 0.46], ['#4DF4F6F9', 0.78], ['#00F4F6F9', 1.0]];
  }

  /** 样式 4（紧凑单层柔焦）：状态栏窄带轻柔焦（默认 80% 强度精确还原 soft 12 / exquisite 18、sat 1.08、#47/#52） */
  static compactBlurEffect(
    hdsOn: boolean,
    themeDark: boolean,
    pureBlackDark: boolean,
    quality: string = '',
    strength: number = GLASS_STRENGTH_DEFAULT
  ): BackgroundEffectOptions | undefined {
    if (!hdsOn || quality === 'smooth') {
      return undefined;
    }
    const t: number = normalizeGlassStrength(strength) / 100;
    const baseRadius: number = quality === 'soft' ? 12 : 18;
    const radius: number = Math.max(8, Math.round(baseRadius + (0.8 - t) * 4));
    const baseAlpha: number = themeDark ? 0x47 : 0x52;
    const alpha: number = Math.max(0x28, Math.min(0x78, Math.round(baseAlpha + (0.8 - t) * 0x16)));
    const rgb: string = themeDark ? (pureBlackDark ? '000000' : '0B0D12') : 'F4F6F9';
    const saturation: number = Number(Math.max(1.02, 1.08 - (0.8 - t) * 0.06).toFixed(2));
    return {
      radius: radius,
      saturation: saturation,
      brightness: themeDark ? 0.95 : 1.02,
      color: '#' + FloatingBarSpec.hexAlpha(alpha) + rgb,
      adaptiveColor: AdaptiveColor.DEFAULT,
      policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    };
  }

  /** 样式 6（滚动吸顶磨砂）：对齐内容起始线高度，底边细线绝不压盖下方首卡 */
  static stickyMaskHeightVp(topInset: number, doubleRow: boolean, totalHeightVp: number): number {
    if (doubleRow && totalHeightVp <= topInset + FloatingBarSpec.DOUBLE_H + 2) {
      return FloatingBarSpec.contentTopPad(topInset, true);
    }
    if (!doubleRow && totalHeightVp <= topInset + FloatingBarSpec.SINGLE_H + 2) {
      return FloatingBarSpec.contentTopPad(topInset, false);
    }
    return Math.max(FloatingBarSpec.contentTopPad(topInset, false), totalHeightVp - 6);
  }

  /** 样式 6（滚动吸顶磨砂）：全宽高密度磨砂玻璃（参考 9ad6ce8 Mat.headerScrollGlass） */
  static stickyFrostedBlurEffect(
    hdsOn: boolean,
    themeDark: boolean,
    pureBlackDark: boolean,
    quality: string = '',
    strength: number = GLASS_STRENGTH_DEFAULT
  ): BackgroundEffectOptions | undefined {
    if (!hdsOn || quality === 'smooth') {
      return undefined;
    }
    const isSoft: boolean = quality === 'soft';
    const t: number = normalizeGlassStrength(strength) / 100;
    const baseRadius: number = isSoft ? 22 : 34;
    const radius: number = Math.max(14, Math.round(baseRadius + (0.8 - t) * 6));
    const baseAlpha: number = themeDark ? (pureBlackDark ? 0xD9 : 0xCC) : 0xDC;
    const alpha: number = Math.max(0xA6, Math.min(0xF0, Math.round(baseAlpha + (0.8 - t) * 0x1A)));
    const rgb: string = themeDark ? (pureBlackDark ? '000000' : '0B0D12') : 'F4F6F9';
    const baseSat: number = isSoft ? 1.12 : (themeDark ? 1.35 : 1.25);
    const saturation: number = Number(Math.max(1.05, baseSat - (0.8 - t) * 0.10).toFixed(2));
    return {
      radius: radius,
      saturation: saturation,
      brightness: themeDark ? 0.92 : 1.02,
      color: '#' + FloatingBarSpec.hexAlpha(alpha) + rgb,
      adaptiveColor: AdaptiveColor.DEFAULT,
      policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    };
  }

  /** 样式 6（滚动吸顶磨砂）：实色皮肤/流畅档/旋转降级时的主题背景实色 */
  static stickySolidBgColor(themeDark: boolean, pureBlackDark: boolean): string {
    if (themeDark) {
      return pureBlackDark ? '#000000' : '#0B0D12';
    }
    return '#F4F6F9';
  }

  /** 样式 6（滚动吸顶磨砂）：底部 0.5vp 细分隔线色（与 Tokens.lineSoft 一致且严格响应主题切换） */
  static stickyLineSoftColor(themeDark: boolean, pureBlackDark: boolean): string {
    if (themeDark) {
      return pureBlackDark ? '#151922' : '#1B202B';
    }
    return '#EDF0F5';
  }

  /**
   * 解析顶部遮罩实际生效样式：
   * - 局部边缘过渡态（edgeOnly=true，如播放页评论区下滑隐藏悬浮胶囊后）将吸顶实栏（sticky_frosted）
   *   自动转为无底边线羽化模糊（feathered），避免悬空带 0.5vp 硬底边的空工具栏，同时保留全场景顶部柔化。
   */
  static resolveEffectiveMaskStyle(
    rawStyle: string | undefined,
    immersive: boolean = false,
    forceFeathered: boolean = false,
    edgeOnly: boolean = false
  ): TopBarMaskStyle {
    if (immersive) {
      return 'feathered';
    }
    const s: TopBarMaskStyle = normalizeTopBarMaskStyle(rawStyle);
    if (s === 'none') {
      return forceFeathered ? 'feathered' : 'none';
    }
    if (edgeOnly && s === 'sticky_frosted') {
      return 'feathered';
    }
    if (edgeOnly && s === 'solid_safe') {
      return 'gradient';
    }
    return s;
  }

  /** 按样式与边缘模式计算遮罩最终高度（供 TopGradientBlurBackdrop 与回归单测共用单一真源） */
  static resolveBackdropHeightVp(
    style: TopBarMaskStyle,
    topInset: number,
    doubleRow: boolean,
    maskHeightVp: number,
    edgeOnly: boolean = false,
    titleContentTopVp: number = 0
  ): number {
    if (style === 'none') {
      return !edgeOnly && Number.isFinite(titleContentTopVp) ? Math.max(0, titleContentTopVp) : 0;
    }
    const safeH: number = Math.max(36, maskHeightVp);
    if (style === 'dense_fog') {
      return FloatingBarSpec.denseFogMaskHeightVp(safeH, edgeOnly);
    }
    if (style === 'compact_glass') {
      return FloatingBarSpec.compactMaskHeightVp(topInset, doubleRow, safeH);
    }
    if (style === 'sticky_frosted' || style === 'solid_safe') {
      return FloatingBarSpec.stickyMaskHeightVp(topInset, doubleRow, safeH);
    }
    return safeH;
  }
}

/**
 * 全站统一顶部栏遮罩背景（由 topBarMaskStyle 驱动 7 种样式）：
 * - none: 默认透明，滚动内容进入悬浮标题区时增加与主题背景同色的无模糊底衬；
 * - gradient: 零模糊 4 段纯色平滑渐隐；
 * - solid_safe: 纯色安全区，附底边细分隔线；
 * - dense_fog: 覆盖胶囊 +6vp 浓雾玻璃遮罩；
 * - compact_glass: 紧贴胶囊底边紧凑单层柔焦；
 * - feathered: 双层渐进羽化模糊（OFFSCREEN + DST_IN 离屏渐隐 + 5 段轻渐变，完整保留现行实现）；
 * - sticky_frosted: 顶部透明，滚动吸顶后平滑过渡为全宽高密度磨砂实栏 + 0.5vp 底边线；
 * - 完整兼容浅色 / 深色 / AMOLED 纯黑、沉浸光感与经典实色皮肤、精美/轻柔/流畅材质档与全局光感强度，全区域 HitTestMode.None 透传交互。
 */
@Component
export struct TopGradientBlurBackdrop {
  @Prop maskHeightVp: number = 96;
  @Prop topInset: number = 40;
  @Prop doubleRow: boolean = false;
  @Prop immersive: boolean = false;
  @Prop forceFeathered: boolean = false;
  @Prop stickyScrolled: boolean = true;
  // 只有悬浮标题传入内容起点。普通装饰层及收起的标题保持零高度。
  @Prop titleContentTopVp: number = 0;
  @Prop edgeOnly: boolean = false;
  @Prop suppressHeavyBlur: boolean = false;

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('windowRotating') windowRotating: boolean = false;
  @StorageLink('topBarMaskStyle') topBarMaskStyle: TopBarMaskStyle = TOP_BAR_MASK_DEFAULT;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;

  private effectiveStyle(): TopBarMaskStyle {
    return FloatingBarSpec.resolveEffectiveMaskStyle(
      this.topBarMaskStyle, this.immersive, this.forceFeathered, this.edgeOnly
    );
  }

  private outerBlurEffect(): BackgroundEffectOptions | undefined {
    return FloatingBarSpec.topMaskBlurEffect(
      this.hdsOn, this.themeDark, this.pureBlackDark, this.materialQuality, this.immersive, this.glassStrength
    );
  }

  private coreBlurEffect(): BackgroundEffectOptions | undefined {
    return FloatingBarSpec.topMaskCoreBlurEffect(
      this.hdsOn, this.themeDark, this.pureBlackDark, this.materialQuality, this.immersive, this.glassStrength
    );
  }

  private denseFogBlur(): BackgroundEffectOptions | undefined {
    return FloatingBarSpec.denseFogBlurEffect(
      this.hdsOn, this.themeDark, this.pureBlackDark, this.materialQuality, this.glassStrength
    );
  }

  private compactBlur(): BackgroundEffectOptions | undefined {
    return FloatingBarSpec.compactBlurEffect(
      this.hdsOn, this.themeDark, this.pureBlackDark, this.materialQuality, this.glassStrength
    );
  }

  private stickyBlur(): BackgroundEffectOptions | undefined {
    return FloatingBarSpec.stickyFrostedBlurEffect(
      this.hdsOn, this.themeDark, this.pureBlackDark, this.materialQuality, this.glassStrength
    );
  }

  private safeHeight(): number {
    return Math.max(36, this.maskHeightVp);
  }

  private resolvedBackdropHeight(): number {
    return FloatingBarSpec.resolveBackdropHeightVp(
      this.effectiveStyle(), this.topInset, this.doubleRow, this.maskHeightVp, this.edgeOnly, this.titleContentTopVp
    );
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.effectiveStyle() === 'none' && this.resolvedBackdropHeight() > 0) {
        Row()
          .width('100%')
          .height('100%')
          .linearGradient({
            direction: GradientDirection.Bottom,
            colors: FloatingBarSpec.topMaskScrollSafetyColors(
              this.themeDark, this.pureBlackDark, this.topInset, this.doubleRow, this.titleContentTopVp
            )
          })
          .opacity(this.stickyScrolled ? 1 : 0)
          .animation(Motion.fadeOpts(180, this.animationSpeed))
          .hitTestBehavior(HitTestMode.None)
      } else if (this.effectiveStyle() === 'gradient') {
        // 样式 2：纯色平滑渐隐（零模糊省电）
        Row()
          .width('100%')
          .height('100%')
          .linearGradient({
            direction: GradientDirection.Bottom,
            colors: FloatingBarSpec.topMaskPureGradientColors(this.themeDark, this.pureBlackDark)
          })
          .hitTestBehavior(HitTestMode.None)
      } else if (this.effectiveStyle() === 'solid_safe') {
        // 样式 3：纯色安全区防遮挡（零模糊不透明主题背景 + 0.5vp 底边细线，彻底隔绝状态栏与顶栏背后内容穿帮）
        Row()
          .width('100%')
          .height('100%')
          .backgroundColor(FloatingBarSpec.stickySolidBgColor(this.themeDark, this.pureBlackDark))
          .border({
            width: { bottom: 0.5 },
            color: FloatingBarSpec.stickyLineSoftColor(this.themeDark, this.pureBlackDark)
          })
          .hitTestBehavior(HitTestMode.None)
      } else if (this.effectiveStyle() === 'dense_fog') {
        // 样式 3：浓雾玻璃遮罩（状态栏单层强柔焦 + 4 段浓渐变，覆盖胶囊下方 +6vp）
        if (!this.windowRotating && !this.suppressHeavyBlur && this.denseFogBlur() !== undefined) {
          Row()
            .width('100%')
            .height(FloatingBarSpec.denseFogBlurHeightVp(this.topInset, this.doubleRow, this.resolvedBackdropHeight()))
            .backgroundEffect(this.denseFogBlur())
            .hitTestBehavior(HitTestMode.None)
        }
        Row()
          .width('100%')
          .height('100%')
          .linearGradient({
            direction: GradientDirection.Bottom,
            colors: FloatingBarSpec.denseFogGradientColors(this.themeDark, this.pureBlackDark)
          })
          .hitTestBehavior(HitTestMode.None)
      } else if (this.effectiveStyle() === 'compact_glass') {
        // 样式 4：紧凑单层柔焦玻璃（严格止步于胶囊底边，状态栏窄带轻柔焦 + 中度渐变）
        if (!this.windowRotating && !this.suppressHeavyBlur && this.compactBlur() !== undefined) {
          Row()
            .width('100%')
            .height(FloatingBarSpec.compactBlurHeightVp(this.topInset, this.resolvedBackdropHeight()))
            .backgroundEffect(this.compactBlur())
            .hitTestBehavior(HitTestMode.None)
        }
        Row()
          .width('100%')
          .height('100%')
          .linearGradient({
            direction: GradientDirection.Bottom,
            colors: FloatingBarSpec.compactGradientColors(this.themeDark, this.pureBlackDark)
          })
          .hitTestBehavior(HitTestMode.None)
      } else if (this.effectiveStyle() === 'sticky_frosted') {
        // 样式 6：滚动吸顶磨砂实栏（顶部透明，上滑平滑浮出全宽磨砂玻璃/主题实色 + 0.5vp 底边线）
        if (this.stickyScrolled) {
          if (!this.windowRotating && !this.suppressHeavyBlur && this.stickyBlur() !== undefined) {
            Row()
              .width('100%')
              .height('100%')
              .backgroundColor(Color.Transparent)
              .backgroundEffect(this.stickyBlur())
              .border({
                width: { bottom: 0.5 },
                color: FloatingBarSpec.stickyLineSoftColor(this.themeDark, this.pureBlackDark)
              })
              .transition(TransitionEffect.OPACITY.animation(Motion.fadeOpts(200, this.animationSpeed)))
              .hitTestBehavior(HitTestMode.None)
          } else {
            Row()
              .width('100%')
              .height('100%')
              .backgroundColor(FloatingBarSpec.stickySolidBgColor(this.themeDark, this.pureBlackDark))
              .border({
                width: { bottom: 0.5 },
                color: FloatingBarSpec.stickyLineSoftColor(this.themeDark, this.pureBlackDark)
              })
              .transition(TransitionEffect.OPACITY.animation(Motion.fadeOpts(200, this.animationSpeed)))
              .hitTestBehavior(HitTestMode.None)
          }
        }
      } else if (this.effectiveStyle() === 'feathered') {
        // 样式 5：双层渐进羽化模糊（完整保留现行 8fc6c8c + 650a658 全部实现）
        // 第一层：全高通透柔焦玻璃（经 OFFSCREEN + DST_IN 垂直羽化至完全透明，无任何底部硬边）
        if (this.outerBlurEffect() !== undefined) {
          Stack() {
            Column()
              .width('100%')
              .height('100%')
              .linearGradient({
                direction: GradientDirection.Bottom,
                colors: FloatingBarSpec.topMaskOuterFadeStops(this.immersive)
              })
              .blendMode(BlendMode.DST_IN)
          }
          .width('100%')
          .height('100%')
          .backgroundEffect(this.outerBlurEffect())
          .blendMode(BlendMode.SRC_OVER, BlendApplyType.OFFSCREEN)
          .hitTestBehavior(HitTestMode.None)
        }

        // 第二层：状态栏上沿深柔焦核心带（强柔焦向胶囊中段平滑衰减，构筑由深至浅的光学景深层次；旋转与纯 GPU 缩放合成期暂缓双层离屏模糊重分配）
        if (!this.windowRotating && !this.suppressHeavyBlur && this.coreBlurEffect() !== undefined) {
          Stack() {
            Column()
              .width('100%')
              .height('100%')
              .linearGradient({
                direction: GradientDirection.Bottom,
                colors: FloatingBarSpec.topMaskCoreFadeStops()
              })
              .blendMode(BlendMode.DST_IN)
          }
          .width('100%')
          .height(FloatingBarSpec.topMaskCoreBlurHeightVp(this.topInset, this.safeHeight(), this.immersive))
          .backgroundEffect(this.coreBlurEffect())
          .blendMode(BlendMode.SRC_OVER, BlendApplyType.OFFSCREEN)
          .hitTestBehavior(HitTestMode.None)
        }

        // 第三层：低浓度通透大气渐变色罩（逐步降低不透明度至全透明，保证状态栏读数清晰同时底层色彩自然透出）
        Row()
          .width('100%')
          .height('100%')
          .linearGradient({
            direction: GradientDirection.Bottom,
            colors: FloatingBarSpec.topMaskGradientColors(
              this.themeDark, this.pureBlackDark, this.outerBlurEffect() !== undefined, this.immersive
            )
          })
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height(this.resolvedBackdropHeight())
    .hitTestBehavior(HitTestMode.None)
  }
}

/**
 * 全站统一底部栏与手势安全区遮罩背景（零模糊低功耗，全区域 HitTestMode.None 透传交互）：
 * - none：不渲染任何背底；
 * - gradient：4 段背景色自底向上平滑渐隐；
 * - solid_safe：不透明主题底色 + 顶边 0.5vp 细分隔线，彻底隔离底部导航栏/迷你播控条背后的滚动内容穿帮。
 */
@Component
export struct BottomBarBackdrop {
  @Prop maskHeightVp: number = 0;

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink(StorageKeys.BOTTOM_BAR_MASK_STYLE) bottomBarMaskStyle: BottomBarMaskStyle = BOTTOM_BAR_MASK_DEFAULT;

  private effectiveStyle(): BottomBarMaskStyle {
    return normalizeBottomBarMaskStyle(this.bottomBarMaskStyle);
  }

  private gradientColors(): Array<[ResourceColor, number]> {
    const raw: Array<[string, number]> = bottomMaskGradientColors(this.themeDark, this.pureBlackDark);
    const out: Array<[ResourceColor, number]> = [];
    for (let i = 0; i < raw.length; i++) {
      out.push([raw[i][0], raw[i][1]]);
    }
    return out;
  }

  build() {
    if (this.effectiveStyle() !== 'none' && this.maskHeightVp > 0) {
      Stack({ alignContent: Alignment.Bottom }) {
        if (this.effectiveStyle() === 'gradient') {
          Row()
            .width('100%')
            .height('100%')
            .linearGradient({
              direction: GradientDirection.Top,
              colors: this.gradientColors()
            })
            .hitTestBehavior(HitTestMode.None)
        } else if (this.effectiveStyle() === 'solid_safe') {
          Row()
            .width('100%')
            .height('100%')
            .backgroundColor(bottomMaskSolidBgColor(this.themeDark, this.pureBlackDark))
            .border({
              width: { top: 0.5 },
              color: bottomMaskTopLineColor(this.themeDark, this.pureBlackDark)
            })
            .hitTestBehavior(HitTestMode.None)
        }
      }
      .width('100%')
      .height(this.maskHeightVp)
      .hitTestBehavior(HitTestMode.None)
    }
  }
}

/** 主壳滚动视口外的固定行。用 Row 保持明确高度，避免 Blank 吞掉加权内容区。 */
@Component
export struct ShellBottomSpacer {
  @Prop insetVp: number = 0;

  build() {
    Row()
      .width('100%')
      .height(this.insetVp)
      .hitTestBehavior(HitTestMode.None)
  }
}

/**
 * 二级页通用底部避让留白叶子组件（供全站设置页及列表二级页复用）：
 * 独立订阅底部安全区与底部横条迷你音频播控状态，播放音频时自动增高留白避免末行被 AudioMiniBar 永久遮挡。
 */
@Component
export struct SubPageBottomSpacer {
  @Prop baseExtraVp: number = 24;

  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink(StorageKeys.AUDIO_ACTIVE) audioActive: boolean = false;
  @StorageLink(StorageKeys.AUDIO_PLAYER_SHEET_OPEN) audioPlayerSheetOpen: boolean = false;
  @StorageLink(StorageKeys.AUDIO_MINI_RIGHT_MODE) audioMiniRightMode: boolean = false;

  private resolvedHeightVp(): number {
    return resolveSubPageBottomReserveVp(
      this.bottomInset,
      this.baseExtraVp,
      isBottomAudioMiniBarOccupying(this.audioActive, this.audioPlayerSheetOpen, this.audioMiniRightMode)
    );
  }

  build() {
    Row()
      .width('100%')
      .height(this.resolvedHeightVp())
      .hitTestBehavior(HitTestMode.None)
  }
}

/**
 * 悬浮液态玻璃圆形矢量图标按钮：
 * - 处于 Navigation/NavDestination 标题栏或底部 Tabs TabBar 作用域内时，自动启用 API 26 原生 ImmersiveMaterial；
 * - 经典实色皮肤（hdsOn=false）或流畅材质档自动回退为清晰无糊实体圆钮；
 * - 支持 ReplaceSymbolEffect 原生矢量图标形变与 180° 欠阻尼交互旋正。
 */
@Component
export struct GlassSymbolButton {
  @Prop symbol: Resource = $r('sys.symbol.chevron_left');
  @Prop label: string = '';
  @Prop btnSize: number = 40;
  @Prop iconSize: number = 20;
  @Prop badgeCount: number = 0;
  @Prop badgeDotOnly: boolean = false;
  @Prop badgeTestId: string = '';
  @Prop accentTint: boolean = false;
  @Prop spinAngle: number = 0;
  @Prop replaceTrigger: number = -1;
  @Prop inMaterialScope: boolean = true;
  onTap: () => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.FLOATING_GLASS_INVERT_MODE) floatingGlassInvertMode: FloatingGlassInvertMode = FLOATING_GLASS_INVERT_DEFAULT;
  @StorageLink(StorageKeys.GLASS_TOP_BAR_ON) glassTopBarOn: boolean = GLASS_TOP_BAR_ON_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;

  @State private pressing: boolean = false;

  private isTopBarGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn);
  }

  private badgeText(): string {
    if (this.badgeCount <= 0) {
      return '';
    }
    return this.badgeCount > 99 ? '99+' : String(this.badgeCount);
  }

  @Builder
  private badgeInner() {
    if (this.badgeDotOnly) {
      Row()
        .width(8)
        .height(8)
        .borderRadius(4)
        .backgroundColor('#EF4444')
        .offset({ x: 2, y: -1 })
        .hitTestBehavior(HitTestMode.None)
    } else if (this.badgeCount > 0) {
      Text(this.badgeText())
        .fontSize(9.5)
        .maxFontScale(1.15)
        .fontWeight(FontWeight.Bold)
        .fontColor('#FFFFFF')
        .padding({ left: 5, right: 5, top: 1, bottom: 1 })
        .borderRadius(Tokens.rPill)
        .backgroundColor('#EF4444')
        .contentTransition(this.badgeCount <= 99 ? Motion.numTransitionIfPos(this.badgeCount) : undefined)
        .offset({ x: 4, y: -3 })
        .hitTestBehavior(HitTestMode.None)
    }
  }

  private rimBorder(): BorderOptions {
    const glassOn: boolean = this.isTopBarGlassOn();
    if (Mat.useNativeGlass(glassOn, this.inMaterialScope, this.materialQuality)) {
      const none: BorderOptions = { width: 0, color: Color.Transparent };
      return none;
    }
    if (this.pressing && Motion.isFlagship(this.motionMode) && glassOn) {
      const lit: BorderOptions = {
        width: 1.2,
        color: this.pal.accent
      };
      return lit;
    }
    return Mat.floatingBorder(glassOn, this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength);
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Stack({ alignContent: Alignment.Center }) {
        if (this.replaceTrigger >= 0) {
          SymbolGlyph(this.symbol)
            .fontSize(this.iconSize)
            .maxFontScale(1.15)
            .fontColor([this.accentTint
              ? this.pal.accent
              : Mat.floatingIcon(this.isTopBarGlassOn(), this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode)])
            .symbolEffect(Motion.replaceEffect(), this.replaceTrigger)
            .rotate({ z: 1, angle: this.spinAngle })
            .animation(Motion.iconTapSpinAnim(this.motionMode, this.animationSpeed))
        } else {
          SymbolGlyph(this.symbol)
            .fontSize(this.iconSize)
            .maxFontScale(1.15)
            .fontColor([this.accentTint
              ? this.pal.accent
              : Mat.floatingIcon(this.isTopBarGlassOn(), this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode)])
            .rotate({ z: 1, angle: this.spinAngle })
            .animation(Motion.iconTapSpinAnim(this.motionMode, this.animationSpeed))
        }
      }
      .width(this.btnSize)
      .height(this.btnSize)
      .borderRadius(Tokens.rPill)
      .backgroundColor(Mat.floatingBg(this.isTopBarGlassOn(), this.inMaterialScope, this.themeDark, this.materialQuality))
      .backgroundEffect(Mat.floatingEffect(this.isTopBarGlassOn(), this.inMaterialScope, false, this.themeDark, this.materialQuality, this.glassStrength))
      .border(this.rimBorder())
      .shadow(Mat.floatingShadow(this.isTopBarGlassOn(), this.inMaterialScope, this.themeDark, this.materialQuality))
      .systemMaterial(Mat.capsule(this.isTopBarGlassOn(), this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode))

      if (this.badgeDotOnly || this.badgeCount > 0) {
        if (this.badgeTestId !== '') {
          Stack() {
            this.badgeInner()
          }
          .id(this.badgeTestId)
          .clip(false)
          .hitTestBehavior(HitTestMode.None)
        } else {
          Stack() {
            this.badgeInner()
          }
          .clip(false)
          .hitTestBehavior(HitTestMode.None)
        }
      }
    }
    .width(this.btnSize)
    .height(this.btnSize)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .accessibilityText(this.label)
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        this.pressing = true;
      } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
        this.pressing = false;
      }
    })
    .onClick(() => {
      if (this.label === '返回') {
        Haptics.soft();
      } else {
        Haptics.tap();
      }
      this.onTap();
    })
  }
}

/**
 * 顶部独立悬浮液态玻璃标题胶囊（对齐鸿蒙 API 26 沉浸光感设计范式）：
 * - 按内容自适应宽度而非拉满整行，底部滚动内容从胶囊四周与状态栏背后自然透出；
 * - 支持可选副标题状态圆点、右侧下拉/展开图标及交互点击。
 */
@Component
export struct FloatingTitlePill {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop dotColor: string = '';
  @Prop trailingSymbol: Resource | undefined = undefined;
  @Prop maxWidthVp: number = 228;
  @Prop hPadVp: number = 15;
  @Prop titleFontSizeVp: number = 16;
  @Prop pillHeightVp: number = 0;
  @Prop clickable: boolean = false;
  @Prop inMaterialScope: boolean = true;
  onTap: () => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.FLOATING_GLASS_INVERT_MODE) floatingGlassInvertMode: FloatingGlassInvertMode = FLOATING_GLASS_INVERT_DEFAULT;
  @StorageLink(StorageKeys.GLASS_TOP_BAR_ON) glassTopBarOn: boolean = GLASS_TOP_BAR_ON_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  private isTopBarGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn);
  }

  private resolvedHPad(): number {
    return Number.isFinite(this.hPadVp) && this.hPadVp >= 6 ? this.hPadVp : 15;
  }

  private resolvedTitleFontSize(): number {
    const base: number = Number.isFinite(this.titleFontSizeVp) && this.titleFontSizeVp >= 12 ? this.titleFontSizeVp : 16;
    return this.subtitle !== '' ? Math.min(14.5, base) : base;
  }

  private resolvedPillHeight(): number {
    if (Number.isFinite(this.pillHeightVp) && this.pillHeightVp >= 32) {
      return this.subtitle !== '' ? Math.max(40, this.pillHeightVp) : this.pillHeightVp;
    }
    return this.subtitle !== '' ? 42 : 40;
  }

  private resolvedTitleTextMaxW(): number {
    const padDeduction: number = Math.max(16, this.resolvedHPad() * 2 - 2);
    const trailDeduction: number = this.trailingSymbol !== undefined ? 12 : 0;
    return Math.max(24, this.maxWidthVp - padDeduction - trailDeduction);
  }

  private resolvedSubTextMaxW(): number {
    const padDeduction: number = Math.max(16, this.resolvedHPad() * 2 + 4);
    return Math.max(24, this.maxWidthVp - padDeduction);
  }

  build() {
    Row({ space: 6 }) {
      Column({ space: this.subtitle !== '' ? 1 : 0 }) {
        Row({ space: 4 }) {
          Text(this.title)
            .fontSize(this.resolvedTitleFontSize())
            .maxFontScale(1.15)
            .fontWeight(FontWeight.Bold)
            .fontColor(Mat.floatingFg(this.isTopBarGlassOn(), this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: this.resolvedTitleTextMaxW() })

          if (this.trailingSymbol !== undefined) {
            SymbolGlyph(this.trailingSymbol)
              .fontSize(12)
              .maxFontScale(1.15)
              .fontColor([Mat.floatingSubIcon(this.isTopBarGlassOn(), this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode)])
          }
        }
        .alignItems(VerticalAlign.Center)

        if (this.subtitle !== '') {
          Row({ space: 4 }) {
            if (this.dotColor !== '') {
              Row()
                .width(6)
                .height(6)
                .borderRadius(3)
                .backgroundColor(this.dotColor)
            }
            Text(this.subtitle)
              .fontSize(10.5)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Medium)
              .fontColor(Mat.floatingSubFg(this.isTopBarGlassOn(), this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: this.resolvedSubTextMaxW() })
          }
          .alignItems(VerticalAlign.Center)
        }
      }
      .alignItems(HorizontalAlign.Start)
    }
    .height(this.resolvedPillHeight())
    .padding({ left: this.resolvedHPad(), right: this.resolvedHPad() })
    .constraintSize({ maxWidth: this.maxWidthVp })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.floatingBg(this.isTopBarGlassOn(), this.inMaterialScope, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.floatingEffect(this.isTopBarGlassOn(), this.inMaterialScope, false, this.themeDark, this.materialQuality, this.glassStrength))
    .border(Mat.floatingBorder(this.isTopBarGlassOn(), this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength))
    .shadow(Mat.floatingShadow(this.isTopBarGlassOn(), this.inMaterialScope, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.titlePill(this.isTopBarGlassOn(), this.clickable, this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength, this.floatingGlassInvertMode))
    .alignItems(VerticalAlign.Center)
    .clickEffect(this.clickable ? { level: ClickEffectLevel.LIGHT, scale: 0.95 } : null)
    .onClick(() => {
      if (this.clickable) {
        Haptics.tap();
        this.onTap();
      }
    })
  }
}

/**
 * 顶部悬浮液态玻璃文字操作胶囊（如「清空」「全部已读」「全部动态」「搜索」）。
 */
@Component
export struct FloatingTextPill {
  @Prop label: string = '';
  @Prop leadingSymbol: Resource | undefined = undefined;
  @Prop accentText: boolean = true;
  @Prop inMaterialScope: boolean = true;
  @Prop hPadVp: number = 14;
  @Prop pillHeightVp: number = 40;
  onTap: () => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.FLOATING_GLASS_INVERT_MODE) floatingGlassInvertMode: FloatingGlassInvertMode = FLOATING_GLASS_INVERT_DEFAULT;
  @StorageLink(StorageKeys.GLASS_TOP_BAR_ON) glassTopBarOn: boolean = GLASS_TOP_BAR_ON_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  private isTopBarGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassTopBarOn);
  }

  private resolvedHPad(): number {
    return Number.isFinite(this.hPadVp) && this.hPadVp >= 6 ? this.hPadVp : 14;
  }

  private resolvedHeight(): number {
    return Number.isFinite(this.pillHeightVp) && this.pillHeightVp >= 32 ? this.pillHeightVp : 40;
  }

  build() {
    Row({ space: 4 }) {
      if (this.leadingSymbol !== undefined) {
        SymbolGlyph(this.leadingSymbol)
          .fontSize(13)
          .maxFontScale(1.15)
          .fontColor([this.accentText
            ? this.pal.accent
            : Mat.floatingIcon(this.isTopBarGlassOn(), this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode)])
      }
      Text(this.label)
        .fontSize(Tokens.fsFoot)
        .maxFontScale(1.15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.accentText
          ? this.pal.accent
          : Mat.floatingFg(this.isTopBarGlassOn(), this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode))
        .maxLines(1)
    }
    .height(this.resolvedHeight())
    .padding({ left: this.resolvedHPad(), right: this.resolvedHPad() })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.floatingBg(this.isTopBarGlassOn(), this.inMaterialScope, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.floatingEffect(this.isTopBarGlassOn(), this.inMaterialScope, false, this.themeDark, this.materialQuality, this.glassStrength))
    .border(Mat.floatingBorder(this.isTopBarGlassOn(), this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength))
    .shadow(Mat.floatingShadow(this.isTopBarGlassOn(), this.inMaterialScope, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.capsule(this.isTopBarGlassOn(), this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode))
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      Haptics.tap();
      this.onTap();
    })
  }
}

/**
 * 二级页完全悬浮零遮罩标题栏（配合 NavDestination.title(..., BarStyle.STACK) 使用）：
 * - 左：独立悬浮圆形返回键；中左：独立悬浮液态玻璃标题胶囊；右：独立悬浮操作圆钮/文字胶囊；
 * - 整条背景 100% 透明零遮罩，中间空白区透传触摸，页面内容可一直滑动至状态栏下方。
 */
@Component
export struct SubPageHeader {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop scrolled: boolean = true;
  @Prop collapsed: boolean = false;
  @Prop backBtnId: string = '';
  @Prop titlePillId: string = '';
  @Prop rightSymbol: Resource | undefined = undefined;
  @Prop rightLabel: string = '';
  @Prop rightLeadingSymbol: Resource | undefined = undefined;
  @Prop rightAccent: boolean = true;
  onBack: () => void = () => {};
  onRight: () => void = () => {};

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink(StorageKeys.TITLE_BTN_RIGHT_RESERVE_VP) titleBtnRightReserveVp: number = 0;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('windowRotating') windowRotating: boolean = false;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;

  @State private hdrEntered: boolean = true;
  private sweepTimer: number = -1;

  aboutToAppear(): void {
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.hdrEntered = false;
      this.sweepTimer = setTimeout(() => {
        this.sweepTimer = -1;
        this.hdrEntered = true;
      }, 24);
    } else {
      this.hdrEntered = true;
    }
  }

  aboutToDisappear(): void {
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private collapseAnim(): AnimateParam {
    if (this.collapsed) {
      return Motion.isFlagship(this.motionMode)
        ? Motion.flagshipSpring(0, this.animationSpeed)
        : Motion.readingOpts(this.animationSpeed);
    }
    return Motion.isFlagship(this.motionMode)
      ? Motion.baseElastic(0, this.animationSpeed)
      : Motion.flagshipSnappy(0, this.animationSpeed);
  }

  private titlePillMaxW(): number {
    const rightReserve: number = this.rightLabel !== ''
      ? (this.rightLeadingSymbol !== undefined ? 114 : 96)
      : (this.rightSymbol !== undefined ? 54 : 12);
    const pad: number = resolvePagePad(this.winWidthVp);
    return Math.max(112, this.winWidthVp - this.titleBtnRightReserveVp - pad * 2 - 40 - 10 - rightReserve);
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      TopGradientBlurBackdrop({
        maskHeightVp: FloatingBarSpec.topMaskHeightVp(this.topInset, false),
        titleContentTopVp: FloatingBarSpec.contentTopPad(this.topInset, false),
        topInset: this.topInset,
        doubleRow: false,
        immersive: false,
        stickyScrolled: this.scrolled
      })
        .zIndex(0)
        .animation(null)
        .opacity(this.collapsed ? 0 : 1)
        .animation(this.collapseAnim())
        .hitTestBehavior(HitTestMode.None)

      Row({ space: 10 }) {
      // 返回圆钮（横扫最晚落位：-64vp, 160ms）
      Row() {
        if (this.backBtnId !== '') {
          GlassSymbolButton({
            symbol: $r('sys.symbol.chevron_left'),
            label: '返回',
            btnSize: 40,
            iconSize: 20,
            onTap: () => {
              this.onBack();
            }
          })
            .id(this.backBtnId)
        } else {
          GlassSymbolButton({
            symbol: $r('sys.symbol.chevron_left'),
            label: '返回',
            btnSize: 40,
            iconSize: 20,
            onTap: () => {
              this.onBack();
            }
          })
        }
      }
      .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
      .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode, this.animationSpeed) : null)
      .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_BACK_X : 0 })
      .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode, this.animationSpeed) : null)

      // 独立悬浮标题胶囊（中拍横扫：-110vp, 78ms）
      Row() {
        if (this.titlePillId !== '') {
          FloatingTitlePill({
            title: this.title,
            subtitle: this.subtitle,
            maxWidthVp: this.titlePillMaxW()
          })
            .id(this.titlePillId)
        } else {
          FloatingTitlePill({
            title: this.title,
            subtitle: this.subtitle,
            maxWidthVp: this.titlePillMaxW()
          })
        }
      }
      .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
      .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode, this.animationSpeed) : null)
      .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_TITLE_X : 0 })
      .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode, this.animationSpeed) : null)

      Blank()
        .hitTestBehavior(HitTestMode.None)

      // 右侧独立悬浮按钮（首拍率先横扫：-150vp, 40ms）
      if (this.rightLabel !== '') {
        Row() {
          FloatingTextPill({
            label: this.rightLabel,
            leadingSymbol: this.rightLeadingSymbol,
            accentText: this.rightAccent,
            onTap: () => {
              this.onRight();
            }
          })
        }
        .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode, this.animationSpeed) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_RIGHT_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode, this.animationSpeed) : null)
      } else if (this.rightSymbol !== undefined) {
        Row() {
          GlassSymbolButton({
            symbol: this.rightSymbol,
            label: '更多',
            btnSize: 40,
            iconSize: 19,
            onTap: () => {
              this.onRight();
            }
          })
        }
        .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode, this.animationSpeed) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_RIGHT_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode, this.animationSpeed) : null)
      }
    }
      .width('100%')
      .padding({
        left: resolvePagePad(this.winWidthVp),
        right: resolvePagePad(this.winWidthVp) + this.titleBtnRightReserveVp,
        top: FloatingBarSpec.titleTopPad(this.topInset),
        bottom: 8
      })
      .backgroundColor(Color.Transparent)
      .zIndex(1)
      .hitTestBehavior(this.collapsed ? HitTestMode.None : HitTestMode.Transparent)
      .enabled(!this.collapsed)
      .alignItems(VerticalAlign.Center)
      .animation(null)
      .translate({ y: this.collapsed ? -20 : 0 })
      .opacity(this.collapsed ? 0 : 1)
      .animation(this.collapseAnim())
    }
    .width('100%')
    .hitTestBehavior(this.collapsed ? HitTestMode.None : HitTestMode.Transparent)
  }
}

/**
 * 统一空状态 / 加载失败重试占位组件。
 */
@Component
export struct EmptyStateView {
  symbol: Resource = $r('sys.symbol.play_video');
  @Prop title: string = '暂无内容';
  @Prop desc: string = '';
  @Prop actionLabel: string = '';
  onAction: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  build() {
    Column({ space: 10 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(this.symbol)
          .fontSize(30)
          .fontColor([this.pal.accent])
      }
      .width(64)
      .height(64)
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.pal.accentSoft)

      Text(this.title)
        .fontSize(Tokens.fsSub)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.pal.fg)

      if (this.desc !== '') {
        Text(this.desc)
          .fontSize(Tokens.fsFoot)
          .fontColor(this.pal.dim2)
          .textAlign(TextAlign.Center)
          .constraintSize({ maxWidth: 260 })
      }

      if (this.actionLabel !== '') {
        Text(this.actionLabel)
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accentInk)
          .padding({ left: 20, right: 20, top: 9, bottom: 9 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accent)
          .margin({ top: 4 })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tap();
            this.onAction();
          })
      }
    }
    .width('100%')
    .padding({ top: 64, bottom: 64, left: 24, right: 24 })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }
}
