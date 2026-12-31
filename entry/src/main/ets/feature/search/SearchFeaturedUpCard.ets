import { Format } from '../../common/Format';
import { VerifiedAvatarView } from '../../common/OfficialVerifyBadge';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { SearchUpItem } from '../../common/Types';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { isContinuousPlayerInfoBox } from '../player/PlayerInfoBoxStylePolicy';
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
  @Prop canWhisper: boolean = false;
  onOpenUp?: () => void = undefined;
  onToggleFollow?: () => void = undefined;
  onOpenWhisper?: () => void = undefined;
  onOpenLive?: () => void = undefined;
  onOpenAllUps?: () => void = undefined;

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('upRemarkRev') upRemarkRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private isContinuous(): boolean {
    return isContinuousPlayerInfoBox(this.playerInfoBoxStyle);
  }

  private accentColor(): string {
    return this.pal.accent;
  }

  private accentSoftColor(): string {
    return this.pal.accentSoft;
  }

  private cardBgColor(): string {
    return this.pal.accentTintCard;
  }

  private cardBorderColor(): string {
    return this.pal.accentTintBorder;
  }

  private fgColor(): string {
    return this.pal.fg;
  }

  private dimColor(): string {
    return this.pal.dim;
  }

  private dim2Color(): string {
    return this.pal.dim2;
  }

  private surface2Color(): string {
    return this.pal.surface2;
  }

  private lineSoftColor(): string {
    return this.pal.lineSoft;
  }

  private displayUpName(): string {
    return this.upRemarkRev >= 0 ? PrefsStore.formatUpName(this.up.mid, this.up.uname) : this.up.uname;
  }

  private isLiveNow(): boolean {
    return this.up.isLive === true && (this.up.roomId ?? 0) > 0;
  }

  private resolvedOfficialVerify(): number {
    if (this.up.officialVerify !== undefined && (this.up.officialVerify === 0 || this.up.officialVerify === 1)) {
      return this.up.officialVerify;
    }
    const vt: number | undefined = this.up.officialVerifyType;
    return (vt === 0 || vt === 1) ? vt : -1;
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
          VerifiedAvatarView({
            srcUrl: this.up.face,
            avatarSize: 52,
            officialVerify: this.resolvedOfficialVerify(),
            ringWidth: this.isLiveNow() ? 1.5 : 0.5,
            ringColor: this.isLiveNow() ? this.accentColor() : this.lineSoftColor()
          })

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

          Column({ space: 6 }) {
            if (this.canFollow) {
              Text(this.isFollowed ? '已关注' : '+ 关注')
                .id('search_featured_up_follow_btn')
                .fontSize(Tokens.fsCaption)
                .maxFontScale(1.15)
                .maxLines(1)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.isFollowed ? this.dimColor() : this.pal.accentInk)
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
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
              .padding({ left: 10, right: 8, top: 5.5, bottom: 5.5 })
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

            if (this.canWhisper) {
              Row({ space: 3 }) {
                SymbolGlyph($r('sys.symbol.message'))
                  .fontSize(11.5)
                  .fontColor([this.accentColor()])
                  .flexShrink(0)
                Text('私信')
                  .fontSize(Tokens.fsCaption)
                  .maxFontScale(1.15)
                  .maxLines(1)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.accentColor())
              }
              .id('search_featured_up_whisper_btn')
              .accessibilityText('发私信')
              .padding({ left: 10, right: 10, top: 5.5, bottom: 5.5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.accentSoftColor())
              .alignItems(VerticalAlign.Center)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                if (this.onOpenWhisper !== undefined) {
                  this.onOpenWhisper();
                }
              })
            }
          }
          .alignItems(HorizontalAlign.End)
          .flexShrink(0)
        }
        .id('search_featured_up_card')
        .width('100%')
        .padding(this.isContinuous() ? { left: 0, right: 0, top: 8, bottom: 12 } : 12)
        .borderRadius(this.isContinuous() ? 0 : Tokens.rCard)
        .backgroundColor(this.isContinuous() ? Color.Transparent : this.cardBgColor())
        .border(this.isContinuous()
          ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
          : { width: 1, color: this.cardBorderColor() })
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
