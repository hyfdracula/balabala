import { EmptyStateView } from './Chrome';
import { Haptics } from './Haptics';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { ThemePalette, Tokens } from './Tokens';
import { MainCommentFooterKind } from '../core/comment/CommentThreadHelpers';

/**
 * 共享主评论区空态视图（统一供 DynamicDetailPage / ArticleDetailPage 复用）：
 * 区分评论区关闭、首屏加载失败重试、当前页全被本地规则筛选隐藏（支持直拉下一页）及常规暂无评论。
 */
@Component
export struct MainCommentEmptyStateView {
  @Prop commentClosed: boolean = false;
  @Prop closedTitle: string = '已关闭评论区';
  @Prop loadError: string = '';
  @Prop filteredOutCount: number = 0;
  @Prop hasMore: boolean = false;
  @Prop loadingMore: boolean = false;
  @Prop padVertical: number = 40;
  @Prop reloadBtnId: string = '';
  @Prop nextFilteredBtnId: string = '';
  @Prop emptyTitle: string = '暂无评论';
  @Prop emptyDesc: string = '发一条友善的评论吧';

  onReload: () => void = () => {};
  onLoadNextFiltered: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    if (this.commentClosed) {
      EmptyStateView({
        symbol: $r('sys.symbol.message'),
        title: this.closedTitle,
        desc: ''
      })
    } else if (this.loadError !== '') {
      Column({ space: 10 }) {
        Text('评论加载失败：' + this.loadError)
          .fontSize(Tokens.fsFoot)
          .fontColor(this.pal.dim)
          .textAlign(TextAlign.Center)
          .padding({ left: 24, right: 24 })
        Text('重新加载')
          .id(this.reloadBtnId !== '' ? this.reloadBtnId : 'main_comments_reload_btn')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accentInk)
          .padding({ left: 16, right: 16, top: 7, bottom: 7 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accent)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => {
            Haptics.tap();
            this.onReload();
          })
      }
      .width('100%')
      .padding({ top: this.padVertical, bottom: this.padVertical })
      .alignItems(HorizontalAlign.Center)
    } else if (this.filteredOutCount > 0) {
      Column({ space: 10 }) {
        Text('当前页 ' + this.filteredOutCount + ' 条评论已被筛选规则隐藏')
          .fontSize(Tokens.fsFoot)
          .fontColor(this.pal.dim)
          .textAlign(TextAlign.Center)
          .padding({ left: 24, right: 24 })
        if (this.hasMore) {
          Text(this.loadingMore ? '加载中...' : '加载下一页')
            .id(this.nextFilteredBtnId !== '' ? this.nextFilteredBtnId : 'main_comments_next_filtered_btn')
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accentInk)
            .padding({ left: 14, right: 14, top: 7, bottom: 7 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accent)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .onClick(() => {
              Haptics.tap();
              this.onLoadNextFiltered();
            })
        }
      }
      .width('100%')
      .padding({ top: this.padVertical, bottom: this.padVertical })
      .alignItems(HorizontalAlign.Center)
    } else {
      EmptyStateView({
        symbol: $r('sys.symbol.message'),
        title: this.emptyTitle,
        desc: this.emptyDesc
      })
    }
  }
}

/**
 * 共享主评论列表分页底部状态条（自动上拉触底加载 + 手动点击兜底、弱网重试与游客登录提示）。
 */
@Component
export struct MainCommentPaginationFooter {
  @Prop footerKind: MainCommentFooterKind = 'none';
  @Prop retryBtnId: string = '';
  @Prop loadMoreBtnId: string = '';

  onManualLoadMore: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Row({ space: 8 }) {
      if (this.footerKind === 'loading_more') {
        LoadingProgress()
          .width(18)
          .height(18)
          .color(this.pal.accent)
        Text('正在加载更多评论...')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.dim2)
      } else if (this.footerKind === 'error') {
        Text('加载失败，点击重试')
          .id(this.retryBtnId !== '' ? this.retryBtnId : 'main_comments_retry_more_btn')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.accent)
          .padding({ left: 16, right: 16, top: 7, bottom: 7 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accentSoft)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => {
            Haptics.tap();
            this.onManualLoadMore();
          })
      } else if (this.footerKind === 'load_more') {
        Text('上拉或点击加载更多')
          .id(this.loadMoreBtnId !== '' ? this.loadMoreBtnId : 'main_comments_load_more_btn')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.dim)
          .padding({ left: 16, right: 16, top: 7, bottom: 7 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.surface2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => {
            Haptics.tap();
            this.onManualLoadMore();
          })
      } else if (this.footerKind === 'login_for_more') {
        Text('登录后可查看更多评论')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.dim2)
      } else if (this.footerKind === 'end') {
        Text('已加载全部评论')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.dim2)
      }
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(VerticalAlign.Center)
    .padding({ top: 10, bottom: 8 })
  }
}
