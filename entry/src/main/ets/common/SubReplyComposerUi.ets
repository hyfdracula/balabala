import {
  COMMENT_SEND_IMMERSIVE_DEFAULT,
  SubReplyFabGlassSpec,
  resolveSubReplyFabGlassSpec
} from './CommentSendGlassPolicy';
import { Haptics } from './Haptics';
import { GLASS_COMMENT_ON_DEFAULT, Mat, resolveRegionGlassActive } from './Mat';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { ThemePalette, Tokens } from './Tokens';
import { resolveSubReplyFabSizeVp } from '../core/comment/SubReplyInputPolicy';

/**
 * 楼中楼悬浮按钮弹出回复栏时的底部浮层容器底色：
 * - 沉浸光感模式（非流畅档）由 Rosen 浓磨砂玻璃承接，保持透明防叠色；
 * - 经典实色或流畅档采用主题 surface 实底，在深浅色与纯黑模式下均保持清晰层次分离。
 */
export function subReplyPopupCardBg(hdsOn: boolean, materialQuality: string, pal?: ThemePalette): ResourceColor {
  if (hdsOn && materialQuality !== 'smooth') {
    return Color.Transparent;
  }
  return pal !== undefined ? pal.surface : Tokens.surface;
}

/** 楼中楼弹出回复栏的浓磨砂玻璃背底效果（仅沉浸光感非流畅档启用） */
export function subReplyPopupCardEffect(
  hdsOn: boolean,
  themeDark: boolean,
  materialQuality: string,
  glassStrength: number
): BackgroundEffectOptions | undefined {
  if (!hdsOn || materialQuality === 'smooth') {
    return undefined;
  }
  return Mat.glassEffect(true, true, themeDark, materialQuality, glassStrength);
}

/** 楼中楼弹出回复栏顶部高光边线 */
export function subReplyPopupCardBorder(
  hdsOn: boolean,
  themeDark: boolean,
  materialQuality: string,
  pal?: ThemePalette
): BorderOptions {
  if (hdsOn && materialQuality !== 'smooth') {
    return {
      width: { top: 0.75 },
      color: themeDark ? '#2EFFFFFF' : '#80FFFFFF'
    };
  }
  return {
    width: { top: 0.5 },
    color: pal !== undefined ? pal.lineSoft : Tokens.lineSoft
  };
}

/** 楼中楼弹出回复栏向上轻投影 */
export function subReplyPopupCardShadow(themeDark: boolean): ShadowOptions {
  return {
    radius: 20,
    color: themeDark ? '#66000000' : '#22000000',
    offsetX: 0,
    offsetY: -4
  };
}

/** 计算楼中楼悬浮回复圆钮在父级 Stack 内的角落锚定位置（供调用方 .position(...) 直接挂载） */
export function subReplyFabPosition(
  anchorLeft: boolean,
  sideOffsetVp: number = 16,
  bottomOffsetVp: number = 18
): Edges {
  if (anchorLeft) {
    return { left: sideOffsetVp, bottom: bottomOffsetVp };
  }
  return { right: sideOffsetVp, bottom: bottomOffsetVp };
}

/**
 * 楼中楼悬浮回复圆钮（对齐主评论区右下/左下角悬浮发布按钮视觉与智感握持习惯）：
 * - 仅在用户开启「楼中楼回复栏样式 -> 悬浮按钮弹出回复栏」且回复栏处于收起态时展示；
 * - 鸿蒙 API 26 实测：`systemMaterial(ImmersiveMaterial)` 仅对 `bindSheet` 宿主本身生效，不会在半模态内部普通子 `Stack` 上绘制玻璃圆盘；
 *   若误传 `inScope=true` 会屏蔽 Rosen GPU 模糊与描边导致圆钮底盘隐身只剩裸图标。
 *   因此本组件统一走 `inScope=false` 路径，在沉浸光感下采用独立 Rosen 实时背景模糊 + 提亮深/浅色光感玻璃底衬 + 高光描边 + 轻悬浮投影，
 *   并在经典实色 / 流畅档与深浅色主题下保持清晰圆形轮廓与高对比图标；
 * - 存在未发送草稿或已选配图时，在右上角展示主题色微圆点提示。
 */
@Component
export struct SubReplyFloatingFab {
  @Prop btnId: string = 'sub_reply_fab_btn';
  @Prop compact: boolean = false;
  @Prop hasDraft: boolean = false;
  @Prop usePlayerGlassTier: boolean = false;

  onOpen: () => void = () => {};

  @StorageLink(StorageKeys.HDS_ON) hdsOn: boolean = true;
  @StorageLink(StorageKeys.GLASS_COMMENT_ON) glassCommentOn: boolean = GLASS_COMMENT_ON_DEFAULT;
  @StorageLink(StorageKeys.COMMENT_SEND_IMMERSIVE) commentSendImmersive: boolean = COMMENT_SEND_IMMERSIVE_DEFAULT;
  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.ACCENT_REV) accentRev: number = 0;
  @StorageLink(StorageKeys.MATERIAL_QUALITY) materialQuality: string = 'exquisite';
  @StorageLink(StorageKeys.DOCK_GLASS_STRENGTH) glassStrength: number = 80;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: string = 'balanced';

  private isFabGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassCommentOn);
  }

  private enhancedFabSpec(): SubReplyFabGlassSpec {
    return resolveSubReplyFabGlassSpec(
      this.commentSendImmersive,
      this.isFabGlassOn(),
      this.themeDark,
      this.materialQuality,
      this.glassStrength,
      this.usePlayerGlassTier ? this.playerGlassTier : 'stable'
    );
  }

  private orbSize(): number {
    return resolveSubReplyFabSizeVp(this.compact);
  }

  private orbBg(): ResourceColor {
    if (this.isFabGlassOn()) {
      return Color.Transparent;
    }
    if (this.hdsOn && this.glassCommentOn && this.materialQuality === 'smooth') {
      return this.themeDark ? '#E6222938' : '#F2FFFFFF';
    }
    return this.themeDark ? '#FF222836' : '#FFFFFFFF';
  }

  private orbEffect(): BackgroundEffectOptions | undefined {
    if (!this.isFabGlassOn()) {
      return undefined;
    }
    const spec: SubReplyFabGlassSpec = this.enhancedFabSpec();
    if (spec.enhanced) {
      return {
        radius: spec.blurRadius,
        saturation: spec.blurSaturation,
        brightness: spec.blurBrightness,
        color: spec.blurTintColor,
        adaptiveColor: AdaptiveColor.DEFAULT,
        policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
      };
    }
    const isSoft: boolean = this.materialQuality === 'soft';
    const base: BackgroundEffectOptions = Mat.glassEffect(
      true,
      true,
      this.themeDark,
      this.materialQuality,
      this.glassStrength
    );
    return {
      radius: base.radius,
      saturation: base.saturation,
      brightness: this.themeDark ? 1.06 : 1.02,
      color: this.themeDark
        ? (isSoft ? '#CC242C3D' : '#B8242C3D')
        : (isSoft ? '#E6FFFFFF' : '#D6FFFFFF'),
      adaptiveColor: AdaptiveColor.DEFAULT,
      policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    };
  }

  private orbBorder(): BorderOptions {
    if (this.isFabGlassOn()) {
      const spec: SubReplyFabGlassSpec = this.enhancedFabSpec();
      if (spec.enhanced) {
        return {
          width: spec.borderWidth,
          color: spec.borderColor
        };
      }
      return {
        width: 1,
        color: this.themeDark ? '#4DFFFFFF' : '#D9FFFFFF'
      };
    }
    return {
      width: 0.85,
      color: this.themeDark ? '#33FFFFFF' : '#DDE3EE'
    };
  }

  private orbShadow(): ShadowOptions {
    const spec: SubReplyFabGlassSpec = this.enhancedFabSpec();
    if (spec.enhanced) {
      return {
        radius: spec.shadowRadius,
        color: spec.shadowColor,
        offsetX: 0,
        offsetY: spec.shadowOffsetY
      };
    }
    return {
      radius: 18,
      color: this.themeDark ? '#66000000' : '#261C2C4D',
      offsetX: 0,
      offsetY: 5
    };
  }

  private orbIconColor(): ResourceColor {
    return Mat.floatingIcon(
      this.isFabGlassOn(),
      false,
      this.themeDark,
      this.materialQuality,
      this.glassStrength,
      true,
      this.usePlayerGlassTier ? this.playerGlassTier : undefined
    );
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.square_and_pencil_fill'))
          .fontSize(this.compact ? 18 : 20)
          .maxFontScale(1.15)
          .fontColor([this.orbIconColor()])
      }
      .width(this.orbSize())
      .height(this.orbSize())
      .borderRadius(this.orbSize() / 2)
      .backgroundColor(this.orbBg())
      .backgroundEffect(this.orbEffect())
      .border(this.orbBorder())
      .shadow(this.orbShadow())

      if (this.hasDraft) {
        Row()
          .width(10)
          .height(10)
          .borderRadius(5)
          .backgroundColor(this.pal.accent)
          .border({ width: 1.5, color: this.themeDark ? '#FF171B24' : '#FFFFFFFF' })
          .margin({ top: 3, right: 3 })
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .width(this.orbSize())
    .height(this.orbSize())
    .id(this.btnId)
    .accessibilityText(this.hasDraft ? '展开回复栏（有未发送草稿）' : '展开回复栏')
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
    .onClick(() => {
      Haptics.tap();
      this.onOpen();
    })
  }
}

/**
 * 楼中楼弹出回复栏的轻量背景遮罩：
 * 点击回复栏以外的列表区域即可一键收起回复栏与键盘，恢复完整阅读视野。
 */
@Component
export struct SubReplyComposerBackdrop {
  @Prop scrimId: string = 'sub_reply_composer_scrim';
  onDismiss: () => void = () => {};

  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;

  build() {
    Column()
      .width('100%')
      .height('100%')
      .backgroundColor(this.themeDark ? '#47000000' : '#22000000')
      .id(this.scrimId)
      .accessibilityText('点击收起回复栏')
      .onClick(() => {
        Haptics.tick();
        this.onDismiss();
      })
  }
}

/**
 * 楼中楼弹出回复栏顶部上下文与收起操作行：
 * - 展示当前回复对象（楼主或指定子回复，带快捷取消指定对象按钮）；
 * - 右侧提供独立收起圆钮（chevron_down），与遮罩点击、返回键形成三重直觉收起路径。
 */
@Component
export struct SubReplyPopupBarHeader {
  @Prop hasReplyTarget: boolean = false;
  @Prop replyTargetName: string = '';
  @Prop rootName: string = '';
  @Prop closeBtnId: string = 'sub_reply_composer_close_btn';
  @Prop forceGlassCtrl: boolean = false;

  onClearReplyTarget: () => void = () => {};
  onCollapse: () => void = () => {};

  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.ACCENT_REV) accentRev: number = 0;

  private ctrlBg(): ResourceColor {
    if (this.forceGlassCtrl) {
      return this.themeDark ? '#24FFFFFF' : '#18000000';
    }
    return this.pal.surface2;
  }

  private dimColor(): ResourceColor {
    if (this.forceGlassCtrl) {
      return this.themeDark ? '#C8D0DC' : '#4E535B';
    }
    return this.pal.dim;
  }

  private dim2Color(): ResourceColor {
    if (this.forceGlassCtrl) {
      return this.themeDark ? '#9BA4B4' : '#6B7280';
    }
    return this.pal.dim2;
  }

  build() {
    Row({ space: 8 }) {
      if (this.hasReplyTarget) {
        Text('正在回复 @' + this.replyTargetName)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accent)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text('取消')
          .fontSize(11.5)
          .fontColor(this.dim2Color())
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.ctrlBg())
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tick();
            this.onClearReplyTarget();
          })
      } else {
        Text(this.rootName !== '' ? ('回复 @' + this.rootName) : '发表回复')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.dimColor())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }

      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.chevron_down'))
          .fontSize(14)
          .fontColor([this.dimColor()])
      }
      .width(28)
      .height(28)
      .borderRadius(14)
      .backgroundColor(this.ctrlBg())
      .flexShrink(0)
      .id(this.closeBtnId)
      .accessibilityText('收起回复栏')
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
      .onClick(() => {
        Haptics.tick();
        this.onCollapse();
      })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }
}
