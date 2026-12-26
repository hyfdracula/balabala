import { Haptics } from './Haptics';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { ThemePalette, Tokens } from './Tokens';
import {
  SUB_REPLY_SORT_DEFAULT,
  SUB_REPLY_SORT_HOT,
  SUB_REPLY_SORT_TIME_ASC,
  SUB_REPLY_SORT_TIME_DESC,
  subReplySortStatusLabel,
  toggleSubReplyTimeSort
} from '../core/comment/CommentThreadHelpers';
import { resolveSubReplyRootSpacing } from '../core/comment/CommentSpacingPolicy';
import { PrefsStore } from '../core/storage/PrefsStore';
import {
  isContinuousPlayerInfoBox,
  resolveCommentChipRadius,
  resolveSubReplyHeaderPadH
} from '../feature/player/PlayerInfoBoxStylePolicy';

/**
 * 评论楼中楼统一排序工具条（复用于播放页、Story、动态详情、专栏详情、消息快捷回复）：
 * - 提供「默认 / 按热度 / 按时间」三枚紧凑切换胶囊；
 * - 点击「按时间」首次按设置项 `subReplyTimeAsc` 决定默认方向（关闭=最新降序，开启=最早升序），
 *   再次点击即可在「最早（升序）」与「最新（降序）」间即时翻转；
 * - 兼容 326vp 窄外屏、大字号上限（maxFontScale 1.2）、浅深色 / 纯黑 OLED 与 Story HDS 玻璃态。
 */
@Component
export struct SubReplySortBar {
  @Prop sortMode: number = SUB_REPLY_SORT_DEFAULT;
  @Prop idPrefix: string = 'sub';
  @Prop horizontalPad: number = 16;
  @Prop forceGlass: boolean = false;
  @Prop glassDark: boolean = false;
  onSelectSort: (nextMode: number) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.SUB_REPLY_TIME_ASC) subReplyTimeAsc: boolean = PrefsStore.settings().subReplyTimeAsc;
  @StorageLink(StorageKeys.COMMENT_CARD_SPACING) commentCardSpacing: string = PrefsStore.settings().commentCardSpacing;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private resolvedPadH(): number {
    if (isContinuousPlayerInfoBox(this.playerInfoBoxStyle)) {
      return resolveSubReplyHeaderPadH(this.playerInfoBoxStyle, this.commentCardSpacing, this.horizontalPad);
    }
    return resolveSubReplyRootSpacing(this.commentCardSpacing, this.horizontalPad).padH;
  }

  private chipRadius(): number {
    return resolveCommentChipRadius(this.playerInfoBoxStyle);
  }

  private isTimeMode(): boolean {
    return this.sortMode === SUB_REPLY_SORT_TIME_ASC || this.sortMode === SUB_REPLY_SORT_TIME_DESC;
  }

  private isTimeAscVisual(): boolean {
    if (this.sortMode === SUB_REPLY_SORT_TIME_ASC) {
      return true;
    }
    if (this.sortMode === SUB_REPLY_SORT_TIME_DESC) {
      return false;
    }
    return this.subReplyTimeAsc;
  }

  private timePillLabel(): string {
    if (this.sortMode === SUB_REPLY_SORT_TIME_ASC) {
      return '最早';
    }
    if (this.sortMode === SUB_REPLY_SORT_TIME_DESC) {
      return '最新';
    }
    return '按时间';
  }

  private timePillA11y(): string {
    if (this.sortMode === SUB_REPLY_SORT_TIME_ASC) {
      return '当前按时间升序（最早回复置顶），点击切换为最新在前';
    }
    if (this.sortMode === SUB_REPLY_SORT_TIME_DESC) {
      return '当前按时间降序（最新回复在前），点击切换为最早置顶';
    }
    return this.subReplyTimeAsc ? '按时间升序排序（最早回复置顶）' : '按时间降序排序（最新回复在前）';
  }

  private chipInactiveBg(): ResourceColor {
    if (this.forceGlass) {
      return this.glassDark ? '#24FFFFFF' : '#9EFFFFFF';
    }
    return this.pal.surface2;
  }

  private chipInactiveFg(): string {
    if (this.forceGlass) {
      return this.glassDark ? '#C8D0DE' : '#454C59';
    }
    return this.pal.dim;
  }

  private statusFg(): string {
    if (this.forceGlass) {
      return this.glassDark ? '#B0BCCE' : '#555D6C';
    }
    return this.pal.dim2;
  }

  private bottomDividerColor(): ResourceColor {
    if (this.forceGlass) {
      return this.glassDark ? '#26FFFFFF' : '#240F172A';
    }
    return this.pal.lineSoft;
  }

  build() {
    Row({ space: 6 }) {
      Text(subReplySortStatusLabel(this.sortMode))
        .id(this.idPrefix + '_sub_sort_status')
        .fontSize(11.5)
        .maxFontScale(1.2)
        .fontColor(this.statusFg())
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      Row({ space: 6 }) {
        Text('默认')
          .id(this.idPrefix + '_sub_sort_default')
          .accessibilityText('楼中楼默认排序')
          .fontSize(11.5)
          .maxFontScale(1.2)
          .fontWeight(this.sortMode === SUB_REPLY_SORT_DEFAULT ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.sortMode === SUB_REPLY_SORT_DEFAULT ? this.pal.accent : this.chipInactiveFg())
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(this.chipRadius())
          .backgroundColor(this.sortMode === SUB_REPLY_SORT_DEFAULT ? this.pal.accentSoft : this.chipInactiveBg())
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            if (this.sortMode !== SUB_REPLY_SORT_DEFAULT) {
              Haptics.tick();
              this.onSelectSort(SUB_REPLY_SORT_DEFAULT);
            }
          })

        Text('按热度')
          .id(this.idPrefix + '_sub_sort_hot')
          .accessibilityText('楼中楼按热度排序')
          .fontSize(11.5)
          .maxFontScale(1.2)
          .fontWeight(this.sortMode === SUB_REPLY_SORT_HOT ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.sortMode === SUB_REPLY_SORT_HOT ? this.pal.accent : this.chipInactiveFg())
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(this.chipRadius())
          .backgroundColor(this.sortMode === SUB_REPLY_SORT_HOT ? this.pal.accentSoft : this.chipInactiveBg())
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            if (this.sortMode !== SUB_REPLY_SORT_HOT) {
              Haptics.tick();
              this.onSelectSort(SUB_REPLY_SORT_HOT);
            }
          })

        Row({ space: 3 }) {
          Text(this.timePillLabel())
            .fontSize(11.5)
            .maxFontScale(1.2)
            .fontWeight(this.isTimeMode() ? FontWeight.Bold : FontWeight.Medium)
            .fontColor(this.isTimeMode() ? this.pal.accent : this.chipInactiveFg())
            .maxLines(1)
          SymbolGlyph(this.isTimeAscVisual() ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'))
            .fontSize(11)
            .maxFontScale(1.15)
            .fontColor([this.isTimeMode() ? this.pal.accent : this.chipInactiveFg()])
        }
        .id(this.idPrefix + '_sub_sort_time')
        .accessibilityText(this.timePillA11y())
        .padding({ left: 10, right: 9, top: 5, bottom: 5 })
        .borderRadius(this.chipRadius())
        .backgroundColor(this.isTimeMode() ? this.pal.accentSoft : this.chipInactiveBg())
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .onClick(() => {
          Haptics.tick();
          const nextMode: number = toggleSubReplyTimeSort(this.sortMode, this.subReplyTimeAsc);
          this.onSelectSort(nextMode);
        })
      }
      .alignItems(VerticalAlign.Center)
      .flexShrink(0)
    }
    .id(this.idPrefix + '_sub_sort_bar')
    .width('100%')
    .padding({ left: this.resolvedPadH(), right: this.resolvedPadH(), top: 7, bottom: 7 })
    .alignItems(VerticalAlign.Center)
    .border({ width: { bottom: 0.5 }, color: this.bottomDividerColor() })
  }
}
