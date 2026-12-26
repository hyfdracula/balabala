import { CommonModifier } from '@kit.ArkUI';
import { DOCK_BOTTOM_OFFSET_DEFAULT, normalizeDockBottomOffset } from './DockConfig';
import { GLASS_SHEET_ON_DEFAULT, GLASS_STRENGTH_DEFAULT, Mat, resolveRegionGlassActive } from './Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from './Motion';
import { StorageKeys } from './StorageKeys';
import { TABLET_NAV_MODE_BOTTOM, isShellSideRailActive } from './TabletNavPolicy';
import { Tokens } from './Tokens';

/**
 * 旗舰液态玻璃悬浮弹簧 Toast 宿主（挂载在 Index 顶层，HitTestMode.None 全透传触控）。
 */
@Component
export struct GlassToastHost {
  @StorageLink('glassToastSeq') @Watch('onToastSeq') toastSeq: number = 0;
  @StorageLink('glassToastText') toastText: string = '';
  @StorageLink('glassToastKind') toastKind: string = 'info';
  @StorageLink('glassToastDur') toastDur: number = 1800;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink(StorageKeys.DOCK_BOTTOM_OFFSET_VP) dockBottomOffsetVp: number = DOCK_BOTTOM_OFFSET_DEFAULT;
  @StorageLink(StorageKeys.TABLET_NAV_MODE) tabletNavMode: string = TABLET_NAV_MODE_BOTTOM;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.GLASS_SHEET_ON) glassSheetOn: boolean = GLASS_SHEET_ON_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;

  @State private shown: boolean = false;
  @State private iconTick: number = 0;
  private hideTimer: number = -1;
  private readonly toastBarModifier: CommonModifier = new CommonModifier().clip(false).hitTestBehavior(HitTestMode.None);

  aboutToDisappear(): void {
    if (this.hideTimer >= 0) {
      clearTimeout(this.hideTimer);
      this.hideTimer = -1;
    }
  }

  private onToastSeq(): void {
    if (this.toastSeq <= 0 || this.toastText === '') {
      if (this.hideTimer >= 0) {
        clearTimeout(this.hideTimer);
        this.hideTimer = -1;
      }
      this.shown = false;
      return;
    }
    if (this.hideTimer >= 0) {
      clearTimeout(this.hideTimer);
      this.hideTimer = -1;
    }
    this.iconTick += 1;
    this.shown = true;
    const dur: number = this.toastDur > 400 ? this.toastDur : 1800;
    this.hideTimer = setTimeout(() => {
      this.hideTimer = -1;
      this.shown = false;
    }, dur);
  }

  private glyphRes(): Resource {
    if (this.toastKind === 'ok') {
      return $r('sys.symbol.checkmark_circle_fill');
    }
    if (this.toastKind === 'err') {
      return $r('sys.symbol.exclamationmark_circle_fill');
    }
    return $r('sys.symbol.info_circle_fill');
  }

  private glyphColor(): string {
    if (this.toastKind === 'ok') {
      return Tokens.ok;
    }
    if (this.toastKind === 'err') {
      return Tokens.err;
    }
    return Tokens.accent;
  }

  private isToastGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassSheetOn);
  }

  @Builder
  toastPillTabBar() {
    Stack({ alignContent: Alignment.Bottom }) {
      Row({ space: 8 }) {
        SymbolGlyph(this.glyphRes())
          .fontSize(17)
          .maxFontScale(1.15)
          .fontColor([this.glyphColor()])
          .flexShrink(0)
          .symbolEffect(Motion.bounceEffect(EffectDirection.UP), this.iconTick)

        Text(this.toastText)
          .fontSize(Tokens.fsBody)
          .maxFontScale(1.22)
          .fontWeight(FontWeight.Medium)
          .fontColor(Mat.floatingFg(this.isToastGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ minWidth: 0 })
          .flexShrink(1)
      }
      .constraintSize({ maxWidth: Math.max(220, Math.min(340, this.winWidthVp - 32)) })
      .padding({ left: 15, right: 17, top: 10, bottom: 10 })
      .borderRadius(Tokens.rPill)
      .backgroundColor(Mat.floatingBg(this.isToastGlassOn(), true, this.themeDark, this.materialQuality))
      .backgroundEffect(Mat.floatingEffect(this.isToastGlassOn(), true, true, this.themeDark, this.materialQuality, this.glassStrength))
      .border(Mat.floatingBorder(this.isToastGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .shadow(Mat.floatingShadow(this.isToastGlassOn(), true, this.themeDark, this.materialQuality))
      .systemMaterial(Mat.capsule(this.isToastGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .alignItems(VerticalAlign.Center)
      .hitTestBehavior(HitTestMode.None)
    }
    .width('100%')
    .height('100%')
    .clip(false)
    .backgroundColor(Color.Transparent)
    .hitTestBehavior(HitTestMode.None)
  }

  build() {
    Column() {
      Blank()
      if (this.shown && this.toastText !== '') {
        Tabs({ barPosition: BarPosition.End, barModifier: this.toastBarModifier }) {
          TabContent() {
            Column()
              .width('100%')
              .height('100%')
              .backgroundColor(Color.Transparent)
              .hitTestBehavior(HitTestMode.None)
          }
          .tabBar(this.toastPillTabBar())
        }
        .vertical(false)
        .scrollable(false)
        .barOverlap(true)
        .barBackgroundColor(Color.Transparent)
        .barBackgroundBlurStyle(BlurStyle.NONE)
        .barWidth('100%')
        .barHeight('100%')
        .divider(null)
        .width('100%')
        .height(84)
        .clip(false)
        .expandSafeArea([], [])
        .backgroundColor(Color.Transparent)
        .hitTestBehavior(HitTestMode.None)
        .margin({
          bottom: isShellSideRailActive(this.tabletNavMode, this.winWidthVp)
            ? (this.bottomInset + 28)
            : (this.bottomInset + 96 + Math.max(0, normalizeDockBottomOffset(this.dockBottomOffsetVp)))
        })
        .transition(
          TransitionEffect.asymmetric(
            TransitionEffect.OPACITY.animation(Motion.fadeOpts(160, this.animationSpeed))
              .combine(TransitionEffect.scale({ x: 0.86, y: 0.86 }).animation(Motion.flagshipSnappy(0, this.animationSpeed)))
              .combine(TransitionEffect.translate({ y: 20 }).animation(Motion.flagshipSnappy(0, this.animationSpeed))),
            TransitionEffect.OPACITY.animation(Motion.fadeOpts(150, this.animationSpeed))
              .combine(TransitionEffect.scale({ x: 0.92, y: 0.92 }).animation(Motion.fadeOpts(150, this.animationSpeed)))
              .combine(TransitionEffect.translate({ y: 12 }).animation(Motion.fadeOpts(150, this.animationSpeed)))
          )
        )
      }
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .hitTestBehavior(HitTestMode.None)
  }
}
