import { ArrayDataSource } from '../../common/ArrayDataSource';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion } from '../../common/Motion';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  formatSearchHotHeat,
  resolveSearchHotSheetColumns,
  sameSearchHotItem,
  SearchHotItem
} from './SearchHotRules';

const EMPTY_HOT_ITEM: SearchHotItem = {
  id: '',
  rank: 1,
  showName: '',
  keyword: '',
  icon: '',
  heatScore: 0,
  wordType: 0
};

/**
 * 单条 B 站热搜行组件（供搜索主页 14 条预览卡片与完整热搜榜半模态共同复用）：
 * - 采用独立 @Component + @Prop 承载单条数据，规避 ArkUI 多参 @Builder 按值快照不刷新问题；
 * - 统一呈现名次（Top 3 品牌色加粗）、展示标题（单行省略且可收缩）、官方热词角标图（不挤压溢出）、
 *   可选实时热度值与右箭头；全量绑定响应式 ThemePalette，深浅色/纯黑 OLED/8 主题强调色实时同步。
 */
@Component
export struct SearchHotItemRow {
  @Prop item: SearchHotItem = EMPTY_HOT_ITEM;
  @Prop showHeat: boolean = false;
  @Prop showChevron: boolean = false;
  @Prop compact: boolean = false;
  @Prop cardStyle: boolean = false;

  onTap: (item: SearchHotItem) => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  private heatLabel(): string {
    return this.showHeat ? formatSearchHotHeat(this.item.heatScore) : '';
  }

  build() {
    Row({ space: 10 }) {
      Text(String(this.item.rank))
        .fontSize(this.item.rank <= 3 ? Tokens.fsBody : Tokens.fsFoot)
        .fontWeight(this.item.rank <= 3 ? FontWeight.Bold : FontWeight.Medium)
        .fontColor(this.item.rank <= 3 ? this.pal.accent : this.pal.dim2)
        .maxFontScale(1.15)
        .maxLines(1)
        .width(24)
        .textAlign(TextAlign.Center)
        .flexShrink(0)

      Row({ space: 5 }) {
        Text(this.item.showName)
          .fontSize(Tokens.fsBody)
          .fontWeight(!this.compact && this.item.rank <= 3 ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.pal.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .flexShrink(1)

        if (this.item.icon !== '') {
          Image(this.item.icon)
            .width(this.compact ? 15 : 16)
            .height(this.compact ? 15 : 16)
            .objectFit(ImageFit.Contain)
            .flexShrink(0)
            .draggable(false)
        }
      }
      .layoutWeight(1)
      .alignItems(VerticalAlign.Center)

      if (this.heatLabel() !== '') {
        Text(this.heatLabel())
          .fontSize(11.5)
          .maxFontScale(1.15)
          .maxLines(1)
          .fontColor(this.pal.dim2)
          .flexShrink(0)
      }

      if (this.showChevron) {
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(13)
          .fontColor([this.pal.dim2])
          .opacity(0.65)
          .flexShrink(0)
      }
    }
    .width('100%')
    .padding(this.cardStyle
      ? { left: 12, right: 12, top: 12, bottom: 12 }
      : (this.compact
        ? { left: 12, right: 12, top: 10.5, bottom: 10.5 }
        : { left: 12, right: 10, top: 13, bottom: 13 }))
    .borderRadius(Tokens.rMd)
    .backgroundColor(this.cardStyle ? Mat.cardBg(this.hdsOn, this.pal) : Color.Transparent)
    .border(this.cardStyle ? Mat.cardBorder(this.hdsOn, this.pal) : { width: 0, color: Color.Transparent })
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
    .onClick(() => {
      Haptics.tap();
      this.onTap(this.item);
    })
  }
}

/**
 * 「B 站热搜」完整榜单半模态内容组件：
 * - 使用 ArrayDataSource + LazyForEach 虚拟化承载完整 50 条实时热搜，避免大列表全量重建；
 * - 通过实测半模态容器宽度（onAreaChange）自适应单列 / 双列布局，避免在平板或折叠屏宽窗下误用全局 winWidthVp；
 * - 顶部固定标题栏提供条目总数徽标、手动刷新与快捷关闭按钮，点击任意词条立即关闭榜单并发起搜索。
 */
@Component
export struct SearchHotRankingSheetContent {
  @Prop @Watch('onItemsChanged') items: SearchHotItem[] = [];
  @Prop refreshing: boolean = false;
  @Prop spinAngle: number = 0;
  @Prop bottomInset: number = 20;

  onSelectItem: (item: SearchHotItem) => void = () => {};
  onRefresh: () => void = () => {};
  onClose: () => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;

  @State private sheetWidthVp: number = 390;
  private readonly listDataSource: ArrayDataSource<SearchHotItem> = new ArrayDataSource<SearchHotItem>();

  aboutToAppear(): void {
    this.syncListDataSource();
  }

  private onItemsChanged(): void {
    this.syncListDataSource();
  }

  private syncListDataSource(): void {
    this.listDataSource.sync(this.items, (it: SearchHotItem) => it.id, sameSearchHotItem);
  }

  private laneCount(): number {
    return resolveSearchHotSheetColumns(this.sheetWidthVp);
  }

  @Builder
  sheetFooter() {
    Text('已展示全部 ' + this.items.length + ' 条实时热搜')
      .id('search_hot_sheet_footer_note')
      .fontSize(Tokens.fsCaption)
      .fontColor(this.pal.dim2)
      .textAlign(TextAlign.Center)
      .width('100%')
      .padding({ top: 14, bottom: 6 })
  }

  build() {
    Column({ space: 0 }) {
      Row({ space: 8 }) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.flame_fill'))
            .fontSize(18)
            .fontColor([this.pal.accent])
          Text('B 站热搜榜')
            .fontSize(Tokens.fsTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxLines(1)
          if (this.items.length > 0) {
            Text('共 ' + this.items.length + ' 条')
              .id('search_hot_sheet_count_badge')
              .fontSize(11)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
              .padding({ left: 7, right: 7, top: 2.5, bottom: 2.5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accentSoft)
              .maxLines(1)
              .flexShrink(0)
          }
        }
        .alignItems(VerticalAlign.Center)
        .layoutWeight(1)

        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
            .fontSize(13)
            .fontColor([this.refreshing ? this.pal.accent : this.pal.dim])
            .rotate({ angle: this.spinAngle })
            .animation({ duration: Motion.scaleDuration(420, this.animationSpeed, 160), curve: Curve.EaseOut })
          Text(this.refreshing ? '刷新中' : '刷新')
            .fontSize(Tokens.fsCaption)
            .maxFontScale(1.15)
            .maxLines(1)
            .fontColor(this.refreshing ? this.pal.accent : this.pal.dim)
        }
        .id('search_hot_sheet_refresh_btn')
        .accessibilityText('刷新 B 站完整热搜榜')
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.pal.surface2)
        .enabled(!this.refreshing)
        .opacity(this.refreshing ? 0.78 : 1)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .onClick(() => {
          Haptics.tick();
          this.onRefresh();
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(14)
            .fontColor([this.pal.dim])
        }
        .id('search_hot_sheet_close_btn')
        .accessibilityText('关闭完整热搜榜')
        .width(30)
        .height(30)
        .borderRadius(15)
        .backgroundColor(this.pal.surface2)
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .onClick(() => {
          Haptics.soft();
          this.onClose();
        })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 6, bottom: 12 })
      .alignItems(VerticalAlign.Center)

      if (this.refreshing && this.items.length === 0) {
        Column({ space: 12 }) {
          LoadingProgress()
            .width(32)
            .height(32)
            .color(this.pal.accent)
          Text('正在加载完整热搜榜...')
            .fontSize(Tokens.fsFoot)
            .fontColor(this.pal.dim2)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else if (this.items.length === 0) {
        Column({ space: 12 }) {
          SymbolGlyph($r('sys.symbol.flame_fill'))
            .fontSize(28)
            .fontColor([this.pal.dim2])
          Text('暂未获取到热搜数据')
            .fontSize(Tokens.fsBody)
            .fontColor(this.pal.dim)
          Text('重新加载')
            .id('search_hot_sheet_retry_btn')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accentInk)
            .padding({ left: 18, right: 18, top: 8, bottom: 8 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accent)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => {
              Haptics.tap();
              this.onRefresh();
            })
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        List({ space: this.laneCount() > 1 ? 8 : 0 }) {
          ListItemGroup({
            space: this.laneCount() > 1 ? 8 : 0,
            footer: () => { this.sheetFooter(); }
          }) {
            LazyForEach(this.listDataSource, (item: SearchHotItem) => {
              ListItem() {
                SearchHotItemRow({
                  item: item,
                  showHeat: this.laneCount() === 1 || this.sheetWidthVp >= 720,
                  showChevron: true,
                  compact: false,
                  cardStyle: this.laneCount() > 1,
                  onTap: (picked: SearchHotItem) => {
                    this.onSelectItem(picked);
                  }
                })
                  .id('search_hot_sheet_item_' + (item.rank - 1))
              }
            }, (item: SearchHotItem) => item.id)
          }
          .divider(this.laneCount() > 1 ? null : {
            strokeWidth: 0.5,
            color: this.pal.line,
            startMargin: 44,
            endMargin: 12
          })
        }
        .id('search_hot_ranking_list')
        .cachedCount(8)
        .lanes(this.laneCount(), this.laneCount() > 1 ? 8 : 0)
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 12, right: 12 })
        .contentEndOffset(this.bottomInset + 20)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
      }
    }
    .id('search_hot_ranking_sheet')
    .width('100%')
    .height('100%')
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = Number(newArea.width);
      if (Number.isFinite(w) && w > 120) {
        this.sheetWidthVp = w;
      }
    })
  }
}
