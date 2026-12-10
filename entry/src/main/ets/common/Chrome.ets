import { resolvePagePad } from './Adaptive';
import { Haptics } from './Haptics';
import { GLASS_STRENGTH_DEFAULT, Mat, normalizeGlassStrength } from './Mat';
import { Motion, MOTION_VIVID } from './Motion';
import { Tokens } from './Tokens';

/**
 * 全站悬浮顶栏几何与导航配置单一真源：
 * - Navigation / NavDestination 采用 BarStyle.STACK + Color.Transparent，彻底零遮罩、内容全屏穿透至状态栏下方；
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

  /** 滚动内容区顶部留白（静止时位于悬浮胶囊正下方 ~8vp，上滑时无缝穿透悬浮胶囊与状态栏背后） */
  static contentTopPad(topInset: number, doubleRow: boolean = false): number {
    return topInset + (doubleRow ? 94 : 56);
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
}

/**
 * 全站统一顶层渐进式羽化模糊背景（对标华为音乐 / HDS 沉浸光感渐变模糊）：
 * - 通过 OFFSCREEN + DST_IN 线性渐隐蒙版对实时背景模糊本身做垂直羽化，彻底消除硬切横线；
 * - 双层渐进模糊（上层深柔焦核心带 + 全高通透柔焦层）配合低不透明度多段大气渐变，底层色彩通透漫射而不泛实白；
 * - 完整兼容浅色 / 深色 / AMOLED 纯黑、经典实色皮肤与精美/轻柔/流畅三档材质，全区域 HitTestMode.None 透传交互。
 */
@Component
export struct TopGradientBlurBackdrop {
  @Prop maskHeightVp: number = 96;
  @Prop topInset: number = 40;
  @Prop immersive: boolean = false;

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('windowRotating') windowRotating: boolean = false;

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

  private safeHeight(): number {
    return Math.max(36, this.maskHeightVp);
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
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

      // 第二层：状态栏上沿深柔焦核心带（强柔焦向胶囊中段平滑衰减，构筑由深至浅的光学景深层次；旋转动画期暂缓双层离屏模糊重分配）
      if (!this.windowRotating && this.coreBlurEffect() !== undefined) {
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
    .width('100%')
    .height(this.safeHeight())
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
  @Prop accentTint: boolean = false;
  @Prop spinAngle: number = 0;
  @Prop replaceTrigger: number = -1;
  @Prop inMaterialScope: boolean = true;
  onTap: () => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

  @State private pressing: boolean = false;

  private badgeText(): string {
    if (this.badgeCount <= 0) {
      return '';
    }
    return this.badgeCount > 99 ? '99+' : String(this.badgeCount);
  }

  private rimBorder(): BorderOptions {
    if (Mat.useNativeGlass(this.hdsOn, this.inMaterialScope, this.materialQuality)) {
      const none: BorderOptions = { width: 0, color: Color.Transparent };
      return none;
    }
    if (this.pressing && Motion.isFlagship(this.motionMode) && this.hdsOn) {
      const lit: BorderOptions = {
        width: 1.2,
        color: this.accentRev >= 0 ? Tokens.accent : Tokens.accent
      };
      return lit;
    }
    return Mat.floatingBorder(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength);
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Stack({ alignContent: Alignment.Center }) {
        if (this.replaceTrigger >= 0) {
          SymbolGlyph(this.symbol)
            .fontSize(this.iconSize)
            .maxFontScale(1.15)
            .fontColor([this.accentTint
              ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
              : Mat.floatingIcon(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength)])
            .symbolEffect(Motion.replaceEffect(), this.replaceTrigger)
            .rotate({ z: 1, angle: this.spinAngle })
            .animation(Motion.iconTapSpinAnim(this.motionMode))
        } else {
          SymbolGlyph(this.symbol)
            .fontSize(this.iconSize)
            .maxFontScale(1.15)
            .fontColor([this.accentTint
              ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
              : Mat.floatingIcon(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength)])
            .rotate({ z: 1, angle: this.spinAngle })
            .animation(Motion.iconTapSpinAnim(this.motionMode))
        }
      }
      .width(this.btnSize)
      .height(this.btnSize)
      .borderRadius(Tokens.rPill)
      .backgroundColor(Mat.floatingBg(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
      .backgroundEffect(Mat.floatingEffect(this.hdsOn, this.inMaterialScope, false, this.themeDark, this.materialQuality, this.glassStrength))
      .border(this.rimBorder())
      .shadow(Mat.floatingShadow(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
      .systemMaterial(Mat.capsule(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength))

      if (this.badgeCount > 0) {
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
  @Prop clickable: boolean = false;
  @Prop inMaterialScope: boolean = true;
  onTap: () => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Row({ space: 6 }) {
      Column({ space: this.subtitle !== '' ? 1 : 0 }) {
        Row({ space: 4 }) {
          Text(this.title)
            .fontSize(this.subtitle !== '' ? 14.5 : 16)
            .maxFontScale(1.15)
            .fontWeight(FontWeight.Bold)
            .fontColor(Mat.floatingFg(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: this.maxWidthVp - (this.trailingSymbol !== undefined ? 40 : 28) })

          if (this.trailingSymbol !== undefined) {
            SymbolGlyph(this.trailingSymbol)
              .fontSize(12)
              .maxFontScale(1.15)
              .fontColor([Mat.floatingSubIcon(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength)])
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
              .fontColor(Mat.floatingSubFg(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: this.maxWidthVp - 34 })
          }
          .alignItems(VerticalAlign.Center)
        }
      }
      .alignItems(HorizontalAlign.Start)
    }
    .height(this.subtitle !== '' ? 42 : 40)
    .padding({ left: 15, right: 15 })
    .constraintSize({ maxWidth: this.maxWidthVp })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.floatingBg(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.floatingEffect(this.hdsOn, this.inMaterialScope, false, this.themeDark, this.materialQuality, this.glassStrength))
    .border(Mat.floatingBorder(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength))
    .shadow(Mat.floatingShadow(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.titlePill(this.hdsOn, this.clickable, this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength))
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
  onTap: () => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Row({ space: 4 }) {
      if (this.leadingSymbol !== undefined) {
        SymbolGlyph(this.leadingSymbol)
          .fontSize(13)
          .maxFontScale(1.15)
          .fontColor([this.accentText
            ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            : Mat.floatingIcon(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength)])
      }
      Text(this.label)
        .fontSize(Tokens.fsFoot)
        .maxFontScale(1.15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.accentText
          ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
          : Mat.floatingFg(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength))
        .maxLines(1)
    }
    .height(40)
    .padding({ left: 14, right: 14 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.floatingBg(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.floatingEffect(this.hdsOn, this.inMaterialScope, false, this.themeDark, this.materialQuality, this.glassStrength))
    .border(Mat.floatingBorder(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength))
    .shadow(Mat.floatingShadow(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.capsule(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality, this.glassStrength))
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
  @Prop scrolled: boolean = false;
  @Prop rightSymbol: Resource | undefined = undefined;
  @Prop rightLabel: string = '';
  @Prop rightLeadingSymbol: Resource | undefined = undefined;
  @Prop rightAccent: boolean = true;
  onBack: () => void = () => {};
  onRight: () => void = () => {};

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('windowRotating') windowRotating: boolean = false;
  @StorageLink('topBarGlassMask') topBarGlassMask: boolean = false;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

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

  private titlePillMaxW(): number {
    const rightReserve: number = this.rightLabel !== ''
      ? (this.rightLeadingSymbol !== undefined ? 114 : 96)
      : (this.rightSymbol !== undefined ? 54 : 12);
    const pad: number = resolvePagePad(this.winWidthVp);
    return Math.max(112, this.winWidthVp - pad * 2 - 40 - 10 - rightReserve);
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.topBarGlassMask) {
        TopGradientBlurBackdrop({
          maskHeightVp: FloatingBarSpec.topMaskHeightVp(this.topInset, false),
          topInset: this.topInset,
          immersive: false
        })
          .zIndex(0)
      }

      Row({ space: 10 }) {
      // 返回圆钮（横扫最晚落位：-64vp, 160ms）
      Row() {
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
      .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
      .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode) : null)
      .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_BACK_X : 0 })
      .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode) : null)

      // 独立悬浮标题胶囊（中拍横扫：-110vp, 78ms）
      Row() {
        FloatingTitlePill({
          title: this.title,
          subtitle: this.subtitle,
          maxWidthVp: this.titlePillMaxW()
        })
      }
      .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
      .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)
      .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_TITLE_X : 0 })
      .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)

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
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_RIGHT_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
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
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_RIGHT_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
      }
    }
      .width('100%')
      .padding({
        left: resolvePagePad(this.winWidthVp),
        right: resolvePagePad(this.winWidthVp),
        top: FloatingBarSpec.titleTopPad(this.topInset),
        bottom: 8
      })
      .backgroundColor(Color.Transparent)
      .zIndex(1)
      .hitTestBehavior(HitTestMode.Transparent)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .hitTestBehavior(HitTestMode.Transparent)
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

  build() {
    Column({ space: 10 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(this.symbol)
          .fontSize(30)
          .fontColor([Tokens.accent])
      }
      .width(64)
      .height(64)
      .borderRadius(Tokens.rPill)
      .backgroundColor(Tokens.accentSoft)

      Text(this.title)
        .fontSize(Tokens.fsSub)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.fg)

      if (this.desc !== '') {
        Text(this.desc)
          .fontSize(Tokens.fsFoot)
          .fontColor(Tokens.dim2)
          .textAlign(TextAlign.Center)
          .constraintSize({ maxWidth: 260 })
      }

      if (this.actionLabel !== '') {
        Text(this.actionLabel)
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 20, right: 20, top: 9, bottom: 9 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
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
