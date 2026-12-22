import { Format } from '../../common/Format';
import { Tokens } from '../../common/Tokens';
import { SearchUpItem } from '../../common/Types';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { resolveFeaturedUpSubtitle } from './SearchFeaturedUpRules';

const EMPTY_SEARCH_UP: SearchUpItem = {
  mid: 0,
  uname: '',
  face: '',
  sign: '',
  fans: 0,
  videos: 0
};

/**
 * 搜索结果页顶部「精确匹配 UP 主」直达卡片（独立 `@Component` 避免多参 `@Builder` 按值拷贝不刷新）：
 * - 对齐 `featuredBangumiHeader` 视觉层级（顶部小标题 + 全部 UP 主入口 + 主题色微光高光卡片）；
 * - 支持头像/卡片直达 UP 空间、直播中徽章直达直播间、登录态一键关注/已关注实时联动。
 */
@Component
export struct SearchFeaturedUpCard {
  @Prop up: SearchUpItem = EMPTY_SEARCH_UP;
  @Prop totalUpCount: number = 0;
  @Prop isFollowed: boolean = false;
  @Prop followBusy: boolean = false;
  @Prop canFollow: boolean = false;
  onOpenUp?: () => void = undefined;
  onToggleFollow?: () => void = undefined;
  onOpenLive?: () => void = undefined;
  onOpenAllUps?: () => void = undefined;

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('upRemarkRev') upRemarkRev: number = 0;

  private accentColor(): string {
    return (this.themeDark || this.accentRev >= 0) ? Tokens.accent : Tokens.accent;
  }

  private accentSoftColor(): string {
    return (this.themeDark || this.accentRev >= 0) ? Tokens.accentSoft : Tokens.accentSoft;
  }

  private cardBgColor(): string {
    return (this.themeDark || this.pureBlackDark || this.accentRev >= 0)
      ? Tokens.accentTintCard
      : Tokens.accentTintCard;
  }

  private cardBorderColor(): string {
    return (this.themeDark || this.accentRev >= 0) ? Tokens.accentTintBorder : Tokens.accentTintBorder;
  }

  private fgColor(): string {
    return (this.themeDark || this.pureBlackDark) ? Tokens.fg : Tokens.fg;
  }

  private dimColor(): string {
    return (this.themeDark || this.pureBlackDark) ? Tokens.dim : Tokens.dim;
  }

  private dim2Color(): string {
    return (this.themeDark || this.pureBlackDark) ? Tokens.dim2 : Tokens.dim2;
  }

  private surface2Color(): string {
    return (this.themeDark || this.pureBlackDark) ? Tokens.surface2 : Tokens.surface2;
  }

  private lineSoftColor(): string {
    return (this.themeDark || this.pureBlackDark) ? Tokens.lineSoft : Tokens.lineSoft;
  }

  private displayUpName(): string {
    return this.upRemarkRev >= 0 ? PrefsStore.formatUpName(this.up.mid, this.up.uname) : this.up.uname;
  }

  private isLiveNow(): boolean {
    return this.up.isLive === true && (this.up.roomId ?? 0) > 0;
  }

  private isOfficialVerified(): boolean {
    const vt: number | undefined = this.up.officialVerifyType;
    return vt !== undefined && (vt === 0 || vt === 1);
  }

  private verifyIconColor(): string {
    if (this.up.officialVerifyType === 1) {
      return this.themeDark ? '#60A5FA' : '#2F80ED';
    }
    return this.themeDark ? Tokens.gold : Tokens.gold;
  }

  build() {
    if (this.up.mid > 0) {
      Column({ space: 8 }) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.person_fill'))
            .fontSize(13)
            .fontColor([this.accentColor()])
          Text('相关 UP 主')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.fgColor())
          Blank()
          if (this.totalUpCount > 1) {
            Row({ space: 2 }) {
              Text('全部 ' + String(this.totalUpCount) + ' 位')
                .fontSize(11.5)
                .fontColor(this.accentColor())
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(11.5)
                .fontColor([this.accentColor()])
            }
            .id('search_featured_up_all_btn')
            .padding({ left: 8, right: 6, top: 3, bottom: 3 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.accentSoftColor())
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              if (this.onOpenAllUps !== undefined) {
                this.onOpenAllUps();
              }
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: 12 }) {
          Image(this.up.face)
            .width(52)
            .height(52)
            .borderRadius(26)
            .objectFit(ImageFit.Cover)
            .backgroundColor(this.surface2Color())
            .border(this.isLiveNow()
              ? { width: 1.5, color: this.accentColor() }
              : { width: 0.5, color: this.lineSoftColor() })
            .flexShrink(0)

          Column({ space: 4 }) {
            Row({ space: 5 }) {
              Text(this.displayUpName())
                .fontSize(Tokens.fsSub)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.fgColor())
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .flexShrink(1)
                .constraintSize({ minWidth: 0 })

              if (this.isOfficialVerified()) {
                SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
                  .fontSize(13.5)
                  .fontColor([this.verifyIconColor()])
                  .flexShrink(0)
              }

              if (this.isLiveNow()) {
                Row({ space: 3 }) {
                  Row()
                    .width(5)
                    .height(5)
                    .borderRadius(2.5)
                    .backgroundColor(this.accentColor())
                  Text('直播中')
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.accentColor())
                    .maxLines(1)
                }
                .id('search_featured_up_live_btn')
                .padding({ left: 6, right: 7, top: 2, bottom: 2 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.accentSoftColor())
                .alignItems(VerticalAlign.Center)
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  if (this.onOpenLive !== undefined) {
                    this.onOpenLive();
                  }
                })
              }
            }
            .width('100%')
            .constraintSize({ minWidth: 0 })
            .alignItems(VerticalAlign.Center)

            Text('粉丝 ' + Format.count(this.up.fans) + ' · 投稿 ' + Format.count(this.up.videos))
              .fontSize(Tokens.fsCaption)
              .fontColor(this.dim2Color())
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')

            if (resolveFeaturedUpSubtitle(this.up) !== '') {
              Text(resolveFeaturedUpSubtitle(this.up))
                .fontSize(Tokens.fsCaption)
                .fontColor(this.dimColor())
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
            }
          }
          .layoutWeight(1)
          .constraintSize({ minWidth: 0 })
          .alignItems(HorizontalAlign.Start)

          if (this.canFollow) {
            Text(this.isFollowed ? '已关注' : '+ 关注')
              .id('search_featured_up_follow_btn')
              .fontSize(Tokens.fsCaption)
              .maxFontScale(1.15)
              .maxLines(1)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.isFollowed ? this.dimColor() : Tokens.accentInk)
              .padding({ left: 12, right: 12, top: 6.5, bottom: 6.5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.isFollowed ? this.surface2Color() : this.accentColor())
              .opacity(this.followBusy ? 0.65 : 1)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                if (!this.followBusy && this.onToggleFollow !== undefined) {
                  this.onToggleFollow();
                }
              })
          } else {
            Row({ space: 2 }) {
              Text('主页')
                .fontSize(Tokens.fsCaption)
                .maxFontScale(1.15)
                .maxLines(1)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.accentColor())
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(12)
                .fontColor([this.accentColor()])
            }
            .id('search_featured_up_space_btn')
            .padding({ left: 10, right: 8, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.accentSoftColor())
            .flexShrink(0)
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              if (this.onOpenUp !== undefined) {
                this.onOpenUp();
              }
            })
          }
        }
        .id('search_featured_up_card')
        .width('100%')
        .padding(12)
        .borderRadius(Tokens.rCard)
        .backgroundColor(this.cardBgColor())
        .border({ width: 1, color: this.cardBorderColor() })
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .onClick(() => {
          if (this.onOpenUp !== undefined) {
            this.onOpenUp();
          }
        })
      }
      .id('search_featured_up_section')
      .width('100%')
      .padding({ bottom: 10 })
    }
  }
}
