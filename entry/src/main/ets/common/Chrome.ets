import { resolvePagePad } from './Adaptive';
import { Haptics } from './Haptics';
import { Mat } from './Mat';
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

  /** 可选顶部渐变玻璃遮罩总高（严格止步于胶囊底部且位于内容起始线之上，绝不向下延伸遮盖控件） */
  static topMaskHeightVp(topInset: number, doubleRow: boolean = false): number {
    return topInset + (doubleRow ? 90 : 52);
  }

  /** 顶部柔焦玻璃层高度（仅覆盖状态栏区域，避免在导航胶囊或下方卡片处形成横向分界/遮挡） */
  static topMaskBlurHeightVp(topInset: number): number {
    return Math.max(24, topInset + 4);
  }

  /** 顶部栏目沉浸玻璃渐变遮罩色标（兼容浅色 / 深色 / AMOLED 纯黑，底部平滑衰减至完全透明） */
  static topMaskGradientColors(themeDark: boolean, pureBlackDark: boolean): Array<[ResourceColor, number]> {
    if (themeDark) {
      if (pureBlackDark) {
        return [['#E6000000', 0.0], ['#B8000000', 0.46], ['#4D000000', 0.78], ['#00000000', 1.0]];
      }
      return [['#E60B0D12', 0.0], ['#B30B0D12', 0.46], ['#470B0D12', 0.78], ['#000B0D12', 1.0]];
    }
    return [['#EBF4F6F9', 0.0], ['#B8F4F6F9', 0.46], ['#4DF4F6F9', 0.78], ['#00F4F6F9', 1.0]];
  }

  /** 顶部状态栏带柔焦玻璃层配置（仅在开启遮罩、沉浸光感且非流畅档时生效） */
  static topMaskBlurEffect(hdsOn: boolean, themeDark: boolean, pureBlackDark: boolean, quality: string = ''): BackgroundEffectOptions | undefined {
    if (!hdsOn || quality === 'smooth') {
      return undefined;
    }
    const tint: string = themeDark
      ? (pureBlackDark ? '#47000000' : '#470B0D12')
      : '#52F4F6F9';
    return {
      radius: quality === 'soft' ? 12 : 18,
      saturation: 1.08,
      brightness: themeDark ? 0.95 : 1.02,
      color: tint
    };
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
    return Mat.floatingBorder(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality);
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
              : Mat.floatingIcon(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality)])
            .symbolEffect(Motion.replaceEffect(), this.replaceTrigger)
            .rotate({ z: 1, angle: this.spinAngle })
            .animation(Motion.iconTapSpinAnim(this.motionMode))
        } else {
          SymbolGlyph(this.symbol)
            .fontSize(this.iconSize)
            .maxFontScale(1.15)
            .fontColor([this.accentTint
              ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
              : Mat.floatingIcon(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality)])
            .rotate({ z: 1, angle: this.spinAngle })
            .animation(Motion.iconTapSpinAnim(this.motionMode))
        }
      }
      .width(this.btnSize)
      .height(this.btnSize)
      .borderRadius(Tokens.rPill)
      .backgroundColor(Mat.floatingBg(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
      .backgroundEffect(Mat.floatingEffect(this.hdsOn, this.inMaterialScope, false, this.themeDark, this.materialQuality))
      .border(this.rimBorder())
      .shadow(Mat.floatingShadow(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
      .systemMaterial(Mat.capsule(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))

      if (this.badgeCount > 0) {
        Text(this.badgeText())
          .fontSize(9.5)
          .maxFontScale(1.15)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
          .borderRadius(Tokens.rPill)
          .backgroundColor('#EF4444')
          .contentTransition(Motion.numTransitionIfPos(this.badgeCount))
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
            .fontColor(Mat.floatingFg(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: this.maxWidthVp - (this.trailingSymbol !== undefined ? 40 : 28) })

          if (this.trailingSymbol !== undefined) {
            SymbolGlyph(this.trailingSymbol)
              .fontSize(12)
              .maxFontScale(1.15)
              .fontColor([Mat.floatingSubIcon(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality)])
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
              .fontColor(Mat.floatingSubFg(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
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
    .backgroundEffect(Mat.floatingEffect(this.hdsOn, this.inMaterialScope, false, this.themeDark, this.materialQuality))
    .border(Mat.floatingBorder(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
    .shadow(Mat.floatingShadow(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.titlePill(this.hdsOn, this.clickable, this.inMaterialScope, this.themeDark, this.materialQuality))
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
            : Mat.floatingIcon(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality)])
      }
      Text(this.label)
        .fontSize(Tokens.fsFoot)
        .maxFontScale(1.15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.accentText
          ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
          : Mat.floatingFg(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
        .maxLines(1)
    }
    .height(40)
    .padding({ left: 14, right: 14 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.floatingBg(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.floatingEffect(this.hdsOn, this.inMaterialScope, false, this.themeDark, this.materialQuality))
    .border(Mat.floatingBorder(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
    .shadow(Mat.floatingShadow(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.capsule(this.hdsOn, this.inMaterialScope, this.themeDark, this.materialQuality))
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
  onBack: () => void = () => {};
  onRight: () => void = () => {};

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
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
    const rightReserve: number = this.rightLabel !== '' ? 96 : (this.rightSymbol !== undefined ? 54 : 12);
    const pad: number = resolvePagePad(this.winWidthVp);
    return Math.max(140, this.winWidthVp - pad * 2 - 40 - 10 - rightReserve);
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.topBarGlassMask) {
        Stack({ alignContent: Alignment.Top }) {
          if (FloatingBarSpec.topMaskBlurEffect(this.hdsOn, this.themeDark, this.pureBlackDark, this.materialQuality) !== undefined) {
            Row()
              .width('100%')
              .height(FloatingBarSpec.topMaskBlurHeightVp(this.topInset))
              .backgroundEffect(FloatingBarSpec.topMaskBlurEffect(this.hdsOn, this.themeDark, this.pureBlackDark, this.materialQuality))
          }
          Row()
            .width('100%')
            .height('100%')
            .linearGradient({
              direction: GradientDirection.Bottom,
              colors: FloatingBarSpec.topMaskGradientColors(this.themeDark, this.pureBlackDark)
            })
        }
        .width('100%')
        .height(FloatingBarSpec.topMaskHeightVp(this.topInset, false))
        .zIndex(0)
        .hitTestBehavior(HitTestMode.None)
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
            accentText: true,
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
