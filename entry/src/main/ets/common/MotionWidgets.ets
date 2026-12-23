import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from './Motion';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { ThemePalette, Tokens } from './Tokens';

let aiGlowRoundCounter: number = 0;

/**
 * 纯主题色无底块图标二段式 180° 欠阻尼弹簧旋正组件：
 * - 灵动档（vivid）：
 *   - 第一拍（cardDelay + 64ms）：opacity 0->1（95ms std）+ scale 0.14->1.0（iconFlyScaleSpring）饱满显形；
 *   - 第二拍（cardDelay + 88ms）：绕 Z 轴 180° -> 0°（iconFlyRotateSpring，过冲约 -11° 后利落回正）。
 * - 经典档（classic）：直接端正落位，无旋转负担。
 */
@Component
export struct VividSpinIcon {
  symbol: Resource = $r('sys.symbol.star');
  svgIcon?: Resource = undefined;
  @Prop entered: boolean = true;
  @Prop cardDelay: number = 0;
  @Prop glyphSize: number = 22;
  @Prop slotSize: number = 24;
  @Prop danger: boolean = false;
  @Prop customColor: string = '';

  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  private tintColor(): string {
    if (this.customColor !== '') {
      return this.customColor;
    }
    return this.danger ? this.pal.err : this.pal.accent;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Stack({ alignContent: Alignment.Center }) {
        if (this.svgIcon !== undefined) {
          Image(this.svgIcon)
            .width(this.glyphSize)
            .height(this.glyphSize)
            .objectFit(ImageFit.Contain)
            .fillColor(this.tintColor())
            .draggable(false)
            .syncLoad(true)
            .hitTestBehavior(HitTestMode.None)
        } else {
          SymbolGlyph(this.symbol)
            .fontSize(this.glyphSize)
            .maxFontScale(1.15)
            .fontColor([this.tintColor()])
        }
      }
      .opacity(Motion.isFlagship(this.motionMode) ? (this.entered ? 1 : 0) : 1)
      .animation(this.entered ? Motion.iconOpacityAnim(this.cardDelay, this.motionMode, this.animationSpeed) : null)
      .scale({
        x: Motion.isFlagship(this.motionMode) ? (this.entered ? 1 : 0.14) : 1,
        y: Motion.isFlagship(this.motionMode) ? (this.entered ? 1 : 0.14) : 1
      })
      .animation(this.entered ? Motion.iconScaleAnim(this.cardDelay, this.motionMode, this.animationSpeed) : null)
      .rotate({
        z: 1,
        angle: Motion.isFlagship(this.motionMode) ? (this.entered ? 0 : 180) : 0
      })
      .animation(this.entered ? Motion.iconRotateAnim(this.cardDelay, this.motionMode, this.animationSpeed) : null)
    }
    .width(this.slotSize)
    .height(this.slotSize)
    .flexShrink(0)
  }
}

/**
 * 运行态液态流光层（仅在 AI 总结生成中等运行态挂载，卸载自动停帧释放 GPU 资源）：
 * 按轮次轮换 5 套同主题色系液态光效（双边流光、呼吸光晕、三波同心涟漪、斜向焦散流光带、双极漂移光斑），
 * 全程 HitTestMode.None 零触控阻挡，灵动档展现丰富动态，经典档保持克制静态微光。
 */
@Component
export struct AiFlowGlow {
  @Prop radius: number = 16;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  @State private variant: number = 0;
  @State private phase: number = 0;
  private tickTimer: number = -1;

  aboutToAppear(): void {
    aiGlowRoundCounter = (aiGlowRoundCounter + 1) % 5;
    this.variant = aiGlowRoundCounter;
    if (!Motion.isFlagship(this.motionMode)) {
      return;
    }
    this.phase = 1;
    this.tickTimer = setInterval(() => {
      this.phase = (this.phase + 1) % 4;
    }, 920);
  }

  aboutToDisappear(): void {
    if (this.tickTimer >= 0) {
      clearInterval(this.tickTimer);
      this.tickTimer = -1;
    }
  }

  private waveShiftX(): string {
    if (this.phase === 0) {
      return '-42%';
    }
    if (this.phase === 1) {
      return '38%';
    }
    if (this.phase === 2) {
      return '16%';
    }
    return '-24%';
  }

  private ringScale(offset: number): number {
    const p: number = (this.phase + offset) % 4;
    return 0.55 + p * 0.32;
  }

  private ringOpacity(offset: number): number {
    const p: number = (this.phase + offset) % 4;
    return p === 3 ? 0.04 : (0.28 - p * 0.07);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.variant === 0 || !Motion.isFlagship(this.motionMode)) {
        // 变体 1：双边同色呼吸流光带
        Row()
          .width('100%')
          .height('100%')
          .borderRadius(this.radius)
          .border({ width: 1.5, color: this.pal.accent })
          .opacity(this.phase % 2 === 0 ? 0.22 : 0.52)
          .animation({ duration: 860, curve: Motion.std })
      } else if (this.variant === 1) {
        // 变体 2：斜向焦散扫光带
        Row()
          .width('56%')
          .height('180%')
          .rotate({ z: 1, angle: 24 })
          .translate({ x: this.waveShiftX() })
          .linearGradient({
            angle: 90,
            colors: [['#00000000', 0.0], [this.pal.accentSoft, 0.5], ['#00000000', 1.0]]
          })
          .opacity(0.85)
          .animation({ duration: 880, curve: Motion.std })
      } else if (this.variant === 2) {
        // 变体 3：三波同心涟漪 RippleRing
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width(120)
            .height(120)
            .borderRadius(60)
            .border({ width: 1.5, color: this.pal.accent })
            .scale({ x: this.ringScale(0), y: this.ringScale(0) })
            .opacity(this.ringOpacity(0))
            .animation({ duration: 880, curve: Motion.std })
          Row()
            .width(120)
            .height(120)
            .borderRadius(60)
            .border({ width: 1.5, color: this.pal.accent })
            .scale({ x: this.ringScale(1), y: this.ringScale(1) })
            .opacity(this.ringOpacity(1))
            .animation({ duration: 880, curve: Motion.std })
          Row()
            .width(120)
            .height(120)
            .borderRadius(60)
            .border({ width: 1.5, color: this.pal.accent })
            .scale({ x: this.ringScale(2), y: this.ringScale(2) })
            .opacity(this.ringOpacity(2))
            .animation({ duration: 880, curve: Motion.std })
        }
        .width('100%')
        .height('100%')
      } else if (this.variant === 3) {
        // 变体 4：环轨呼吸光晕
        Row()
          .width('84%')
          .height('84%')
          .borderRadius(999)
          .backgroundColor(this.pal.accentSoft)
          .scale({
            x: this.phase % 2 === 0 ? 0.92 : 1.12,
            y: this.phase % 2 === 0 ? 0.92 : 1.12
          })
          .opacity(this.phase % 2 === 0 ? 0.30 : 0.60)
          .animation({ duration: 860, curve: Motion.std })
      } else {
        // 变体 5：双极漂移液态光斑
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width(110)
            .height(110)
            .borderRadius(55)
            .backgroundColor(this.pal.accentSoft)
            .translate({
              x: this.phase % 2 === 0 ? -48 : 48,
              y: this.phase % 2 === 0 ? -16 : 16
            })
            .opacity(0.65)
            .animation({ duration: 900, curve: Motion.std })
          Row()
            .width(88)
            .height(88)
            .borderRadius(44)
            .backgroundColor(this.pal.accentTintBorder)
            .translate({
              x: this.phase % 2 === 0 ? 46 : -46,
              y: this.phase % 2 === 0 ? 18 : -18
            })
            .opacity(0.45)
            .animation({ duration: 900, curve: Motion.std })
        }
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
    .borderRadius(this.radius)
    .clip(true)
    .hitTestBehavior(HitTestMode.None)
  }
}
