import {
  COMMENT_SEND_IMMERSIVE_DEFAULT,
  CommentSendButtonVisualSpec,
  resolveCommentSendButtonVisualSpec,
  resolveCommentSendGlassActive
} from './CommentSendGlassPolicy';
import { GLASS_COMMENT_ON_DEFAULT, GLASS_STRENGTH_DEFAULT, PLAYER_GLASS_TIER_DEFAULT } from './Mat';
import { ANIM_SPEED_BALANCED, Motion } from './Motion';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { ThemePalette, Tokens } from './Tokens';

/**
 * 全站评论区底部「发送」按钮统一组件（覆盖视频播放页、竖屏连刷、楼中楼、动态、专栏与消息）：
 * - 默认（`commentSendImmersive === false`）100% 沿用既有主题实色胶囊样式；
 * - 开启「评论区发送按钮沉浸光感」且全局/评论区沉浸光感处于激活态时，自动切换为液态玻璃材质：
 *   待输入态呈现晶透玻璃胶囊配高对比主题色文字，输入内容/选图后平滑过渡为主题流光液态玻璃配镜面高光边与高对比白字；
 * - 独立 `@Component` 直读 `@StorageLink` 状态，规避 `@Builder` 按值拷贝不刷新坑，并在经典实色 / 流畅档 / 深浅色 / AMOLED 纯黑下安全兜底。
 */
@Component
export struct CommentSendGlassButton {
  @Prop label: string = '发送';
  @Prop hasContent: boolean = false;
  @Prop padH: number = 14;
  @Prop padV: number = 9;
  @Prop fontSizeVal: number = Tokens.fsFoot;
  @Prop usePlayerGlassTier: boolean = false;
  onSend: () => void = () => {};

  @StorageLink(StorageKeys.HDS_ON) hdsOn: boolean = true;
  @StorageLink(StorageKeys.GLASS_COMMENT_ON) glassCommentOn: boolean = GLASS_COMMENT_ON_DEFAULT;
  @StorageLink(StorageKeys.COMMENT_SEND_IMMERSIVE) commentSendImmersive: boolean = COMMENT_SEND_IMMERSIVE_DEFAULT;
  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.ACCENT_REV) accentRev: number = 0;
  @StorageLink(StorageKeys.MATERIAL_QUALITY) materialQuality: string = 'exquisite';
  @StorageLink(StorageKeys.DOCK_GLASS_STRENGTH) glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: string = PLAYER_GLASS_TIER_DEFAULT;
  @StorageProp(StorageKeys.ANIMATION_SPEED) animationSpeed: string = ANIM_SPEED_BALANCED;

  private resolvedSpec(): CommentSendButtonVisualSpec {
    const _accentDep: number = this.accentRev;
    const glassActive: boolean = resolveCommentSendGlassActive(
      this.hdsOn,
      this.materialQuality,
      this.glassCommentOn,
      this.commentSendImmersive
    );
    const tier: string = this.usePlayerGlassTier ? this.playerGlassTier : PLAYER_GLASS_TIER_DEFAULT;
    if (_accentDep < -1) {
      return resolveCommentSendButtonVisualSpec(false, this.themeDark, this.materialQuality, this.glassStrength, tier, this.hasContent, this.pal.accent, this.pal.accentInk);
    }
    return resolveCommentSendButtonVisualSpec(
      glassActive,
      this.themeDark,
      this.materialQuality,
      this.glassStrength,
      tier,
      this.hasContent,
      this.pal.accent,
      this.pal.accentInk
    );
  }

  private resolvedEffect(spec: CommentSendButtonVisualSpec): BackgroundEffectOptions | undefined {
    if (!spec.useGlass) {
      return undefined;
    }
    const effect: BackgroundEffectOptions = {
      radius: spec.blurRadius,
      saturation: spec.blurSaturation,
      brightness: spec.blurBrightness,
      color: spec.blurTintColor,
      adaptiveColor: AdaptiveColor.DEFAULT,
      policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    };
    return effect;
  }

  private resolvedBorder(spec: CommentSendButtonVisualSpec): BorderOptions {
    const b: BorderOptions = {
      width: spec.borderWidth,
      color: spec.borderColor
    };
    return b;
  }

  private resolvedShadow(spec: CommentSendButtonVisualSpec): ShadowOptions | undefined {
    if (!spec.useGlass || spec.shadowRadius <= 0) {
      return undefined;
    }
    const s: ShadowOptions = {
      radius: spec.shadowRadius,
      color: spec.shadowColor,
      offsetX: 0,
      offsetY: spec.shadowOffsetY
    };
    return s;
  }

  build() {
    Text(this.label)
      .accessibilityText(this.label)
      .fontSize(this.fontSizeVal)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.resolvedSpec().textColor)
      .maxLines(1)
      .padding({ left: this.padH, right: this.padH, top: this.padV, bottom: this.padV })
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.resolvedSpec().bgColor)
      .backgroundEffect(this.resolvedEffect(this.resolvedSpec()))
      .border(this.resolvedBorder(this.resolvedSpec()))
      .shadow(this.resolvedShadow(this.resolvedSpec()))
      .animation(Motion.flagshipSnappy(0, this.animationSpeed))
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.93 })
      .flexShrink(0)
      .onClick(() => {
        this.onSend();
      })
  }
}
