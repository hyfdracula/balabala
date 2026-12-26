import {
  formatOfficialVerifyLine,
  isOfficialVerified,
  normalizeOfficialVerifyType,
  officialBadgeBgColor,
  OfficialBadgeMetrics,
  officialVerifyA11yLabel,
  resolveOfficialBadgeMetrics
} from './OfficialVerifyRules';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { ThemePalette, Tokens } from './Tokens';

/**
 * B 站官方认证头像角标（黄闪电=个人认证，蓝闪电=机构认证）：
 * - 纯原生矢量 SymbolGlyph 绘制，零外网依赖、支持浅/暗色与视频暗底高对比描边；
 * - 锁定 maxFontScale(1) 避免关怀大字体撑破小圆标。
 */
@Component
export struct OfficialVerifyBadge {
  @Prop verifyType: number = -1;
  @Prop avatarSize: number = 36;
  @Prop badgeId: string = '';
  @Prop onDarkSurface: boolean = false;

  @StorageLink('themeDark') themeDark: boolean = false;

  private resolveBadgeMetrics(): OfficialBadgeMetrics {
    return resolveOfficialBadgeMetrics(this.avatarSize);
  }

  private badgeRingColor(): string {
    if (this.onDarkSurface) {
      return '#F2FFFFFF';
    }
    return this.themeDark ? '#E8FFFFFF' : '#FFFFFF';
  }

  build() {
    if (isOfficialVerified(this.verifyType)) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.bolt_fill'))
          .fontSize(this.resolveBadgeMetrics().glyphSize)
          .maxFontScale(1)
          .fontColor(['#FFFFFF'])
      }
      .id(this.badgeId)
      .accessibilityText(officialVerifyA11yLabel(this.verifyType))
      .width(this.resolveBadgeMetrics().badgeSize)
      .height(this.resolveBadgeMetrics().badgeSize)
      .borderRadius(this.resolveBadgeMetrics().badgeSize / 2)
      .backgroundColor(officialBadgeBgColor(this.verifyType))
      .border({
        width: this.resolveBadgeMetrics().borderWidth,
        color: this.badgeRingColor()
      })
      .offset({ x: this.resolveBadgeMetrics().offsetX, y: this.resolveBadgeMetrics().offsetY })
      .hitTestBehavior(HitTestMode.None)
    }
  }
}

/**
 * 通用圆形网络头像 + 右下角官方认证角标组件：
 * - 无认证时零额外角标节点；有认证时精确叠加在右下角且保持外框尺寸严格等于 avatarSize；
 * - 适配个人空间、视频详情、动态、专栏、搜索、关注/粉丝、我的、直播等所有非 CachedAvatarImage 头像场景。
 */
@Component
export struct VerifiedAvatarView {
  @Prop srcUrl: string = '';
  @Prop avatarSize: number = 36;
  @Prop officialVerify: number = -1;
  @Prop badgeId: string = '';
  @Prop ringWidth: number = 0;
  @Prop ringColor: string = '';
  @Prop onDarkSurface: boolean = false;
  onTap?: () => void = undefined;
  onImgError?: () => void = undefined;

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  private normalizedVerify(): number {
    return normalizeOfficialVerifyType(this.officialVerify);
  }

  @Builder
  private avatarStack() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      if (this.srcUrl !== '') {
        Image(this.srcUrl)
          .width(this.avatarSize)
          .height(this.avatarSize)
          .borderRadius(this.avatarSize / 2)
          .objectFit(ImageFit.Cover)
          .autoResize(true)
          .sourceSize({
            width: Math.min(160, Math.max(96, Math.round(this.avatarSize * 3))),
            height: Math.min(160, Math.max(96, Math.round(this.avatarSize * 3)))
          })
          .backgroundColor(this.onDarkSurface ? '#33FFFFFF' : this.pal.surface2)
          .border(this.ringWidth > 0 ? { width: this.ringWidth, color: this.ringColor !== '' ? this.ringColor : '#CCFFFFFF' } : { width: 0 })
          .onError(() => {
            if (this.onImgError !== undefined) {
              this.onImgError();
            }
          })
      } else {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.person_fill'))
            .fontSize(Math.max(12, Math.round(this.avatarSize * 0.48)))
            .fontColor([this.onDarkSurface ? '#CCFFFFFF' : this.pal.dim2])
        }
        .width(this.avatarSize)
        .height(this.avatarSize)
        .borderRadius(this.avatarSize / 2)
        .backgroundColor(this.onDarkSurface ? '#33FFFFFF' : this.pal.surface2)
        .border(this.ringWidth > 0 ? { width: this.ringWidth, color: this.ringColor !== '' ? this.ringColor : '#CCFFFFFF' } : { width: 0 })
      }

      if (this.normalizedVerify() >= 0) {
        OfficialVerifyBadge({
          verifyType: this.normalizedVerify(),
          avatarSize: this.avatarSize,
          badgeId: this.badgeId,
          onDarkSurface: this.onDarkSurface
        })
      }
    }
    .width(this.avatarSize)
    .height(this.avatarSize)
    .clip(false)
    .flexShrink(0)
  }

  build() {
    if (this.onTap !== undefined) {
      Column() {
        this.avatarStack()
      }
      .width(this.avatarSize)
      .height(this.avatarSize)
      .clip(false)
      .flexShrink(0)
      .onClick(() => {
        if (this.onTap !== undefined) {
          this.onTap();
        }
      })
    } else {
      this.avatarStack()
    }
  }
}

/**
 * UP 主个人空间 / 资料页的官方认证说明行（带圆标小闪电 + 认证头衔文案）。
 */
@Component
export struct OfficialVerifyInlineRow {
  @Prop verifyType: number = -1;
  @Prop title: string = '';
  @Prop desc: string = '';
  @Prop rowId: string = '';

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  private displayText(): string {
    return formatOfficialVerifyLine(this.verifyType, this.title, this.desc);
  }

  build() {
    if (isOfficialVerified(this.verifyType) && this.displayText() !== '') {
      Row({ space: 6 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.bolt_fill'))
            .fontSize(9)
            .maxFontScale(1)
            .fontColor(['#FFFFFF'])
        }
        .width(15)
        .height(15)
        .borderRadius(7.5)
        .backgroundColor(officialBadgeBgColor(this.verifyType))
        .margin({ top: 1.5 })
        .flexShrink(0)

        Text(this.displayText())
          .fontSize(Tokens.fsCaption)
          .maxFontScale(1.2)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.fg)
          .lineHeight(18)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ minWidth: 0 })
          .layoutWeight(1)
      }
      .id(this.rowId)
      .width('100%')
      .alignItems(VerticalAlign.Top)
    }
  }
}
