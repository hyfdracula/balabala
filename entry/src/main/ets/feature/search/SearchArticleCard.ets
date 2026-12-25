import { Format } from '../../common/Format';
import { Mat } from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { SearchArticleItem } from '../../common/Types';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { isContinuousPlayerInfoBox } from '../player/PlayerInfoBoxStylePolicy';
import { formatSearchArticleStatsLine } from './SearchArticleRules';

const EMPTY_SEARCH_ARTICLE: SearchArticleItem = {
  id: '',
  isOpus: false,
  title: '',
  summary: '',
  cover: '',
  categoryId: 0,
  categoryName: '',
  authorMid: 0,
  authorName: '',
  viewCount: 0,
  likeCount: 0,
  replyCount: 0,
  pubTime: 0
};

/**
 * 搜索结果页专栏（文章）卡片（独立 `@Component` 避免多参 `@Builder` 按值拷贝不刷新）：
 * - 对齐 UP 空间专栏卡与搜索结果页统一视觉语言，绑定原子 `ThemePalette` 保障浅暗/纯黑主题无撕裂；
 * - 底部信息拆为「分区标签 + 作者 + 发布时间」与「阅读 · 赞 · 评」两行，兼容窄屏直板机与多列折叠屏/平板不挤压溢出。
 */
@Component
export struct SearchArticleCard {
  @Prop item: SearchArticleItem = EMPTY_SEARCH_ARTICLE;
  @Prop flatContinuous: boolean = false;
  @Prop flatPadH: number = Tokens.pagePad;
  onOpen?: (item: SearchArticleItem) => void = undefined;

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('upRemarkRev') upRemarkRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private useFlat(): boolean {
    return this.flatContinuous || isContinuousPlayerInfoBox(this.playerInfoBoxStyle);
  }

  private displayAuthorName(): string {
    if (this.item.authorName === '' && this.item.authorMid <= 0) {
      return '';
    }
    if (this.item.authorMid > 0) {
      return this.upRemarkRev >= 0
        ? PrefsStore.formatUpName(this.item.authorMid, this.item.authorName)
        : this.item.authorName;
    }
    return this.item.authorName;
  }

  private displayPubTime(): string {
    return this.item.pubTime > 0 ? Format.relativeTime(this.item.pubTime) : '';
  }

  private displayStatsLine(): string {
    return formatSearchArticleStatsLine(
      this.item.viewCount,
      this.item.likeCount,
      this.item.replyCount,
      (n: number) => Format.count(n)
    );
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: 12 }) {
        Column({ space: 6 }) {
          Text(this.item.title)
            .fontSize(Tokens.fsSub)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .lineHeight(21)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          if (this.item.summary !== '') {
            Text(this.item.summary)
              .fontSize(Tokens.fsFoot)
              .fontColor(this.pal.dim)
              .lineHeight(18)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          }
        }
        .layoutWeight(1)
        .constraintSize({ minWidth: 0 })
        .alignItems(HorizontalAlign.Start)

        if (this.item.cover !== '') {
          Image(this.item.cover)
            .width(106)
            .height(68)
            .borderRadius(this.useFlat() ? 6 : Tokens.rMd)
            .objectFit(ImageFit.Cover)
            .backgroundColor(this.pal.surface2)
            .flexShrink(0)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)

      Row({ space: 6 }) {
        if (this.item.categoryName !== '') {
          Text(this.item.categoryName)
            .fontSize(10.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
            .maxLines(1)
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accentSoft)
            .flexShrink(0)
        }

        if (this.displayAuthorName() !== '') {
          Text(this.displayAuthorName())
            .fontSize(11)
            .fontColor(this.pal.dim)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
            .constraintSize({ minWidth: 0 })
        } else {
          Blank()
        }

        if (this.displayPubTime() !== '') {
          Text(this.displayPubTime())
            .fontSize(11)
            .fontColor(this.pal.dim2)
            .maxLines(1)
            .flexShrink(0)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.displayStatsLine() !== '') {
        Text(this.displayStatsLine())
          .fontSize(11)
          .fontColor(this.pal.dim2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
      }
    }
    .id('search_article_card_' + this.item.id)
    .width('100%')
    .padding(this.useFlat() ? { left: this.flatPadH, right: this.flatPadH, top: 12, bottom: 12 } : 13)
    .borderRadius(this.useFlat() ? 0 : Tokens.rCard)
    .backgroundColor(this.useFlat()
      ? (!this.themeDark ? this.pal.surface : Color.Transparent)
      : Mat.cardBg(this.hdsOn, this.pal))
    .border(this.useFlat()
      ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
      : Mat.cardBorder(this.hdsOn, this.pal))
    .alignItems(HorizontalAlign.Start)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
    .onClick(() => {
      if (this.onOpen !== undefined) {
        this.onOpen(this.item);
      }
    })
  }
}
