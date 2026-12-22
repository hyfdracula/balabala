import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { SettingsDivider, VividSpinIcon } from '../settings/SettingsWidgets';
import {
  DEFAULT_SEARCH_LANDING_ORDER,
  DEFAULT_SEARCH_LANDING_ORDER_KEY,
  isDefaultSearchLandingOrder,
  moveSearchLandingSection,
  normalizeSearchLandingOrder,
  parseSearchLandingOrderKey,
  SEARCH_SECTION_DISCOVER,
  SEARCH_SECTION_HISTORY,
  SEARCH_SECTION_HOT,
  SearchLandingSectionId,
  searchLandingSectionDesc,
  searchLandingSectionTitle
} from './SearchLandingConfig';

export function searchLandingSectionIcon(id: SearchLandingSectionId): Resource {
  if (id === SEARCH_SECTION_HISTORY) {
    return $r('sys.symbol.clock');
  }
  if (id === SEARCH_SECTION_DISCOVER) {
    return $r('sys.symbol.wand_and_stars');
  }
  return $r('sys.symbol.flame_fill');
}

/**
 * 搜索主页板块排序单行组件（供「搜索与发现」设置页与搜索页内快捷排序半模态共同复用）：
 * - 左侧配备品牌色 VividSpinIcon、标题、位次胶囊与隐藏状态角标；
 * - 右侧提供独立 32x32vp 上移 / 下移圆形热区，并暴露稳定测试 ID 与无障碍朗读标签；
 * - 全量绑定 StorageKeys.THEME_PALETTE 响应式调色板，切换深浅色实时同步不滞留旧色。
 */
@Component
export struct SearchLandingOrderRow {
  @Prop icon: Resource = $r('sys.symbol.clock');
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop rank: number = 1;
  @Prop hiddenTag: boolean = false;
  @Prop canMoveUp: boolean = false;
  @Prop canMoveDown: boolean = false;
  @Prop upBtnId: string = '';
  @Prop downBtnId: string = '';
  @Prop entered: boolean = true;
  @Prop cardDelay: number = 0;

  onMoveUp: () => void = () => {};
  onMoveDown: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  build() {
    Row({ space: 12 }) {
      VividSpinIcon({
        symbol: this.icon,
        entered: this.entered,
        cardDelay: this.cardDelay,
        glyphSize: 22,
        slotSize: 24,
        danger: false
      })

      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(this.title)
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          Text('第 ' + this.rank + ' 位')
            .fontSize(10.5)
            .maxFontScale(1.15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accentSoft)
            .flexShrink(0)

          if (this.hiddenTag) {
            Text('已隐藏')
              .fontSize(10.5)
              .maxFontScale(1.15)
              .fontColor(this.pal.dim2)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface2)
              .flexShrink(0)
          }
        }
        .alignItems(VerticalAlign.Center)

        if (this.subtitle !== '') {
          Text(this.subtitle)
            .fontSize(11.5)
            .fontColor(this.pal.dim2)
            .lineHeight(16)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Row({ space: 6 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.chevron_up'))
            .fontSize(15)
            .maxFontScale(1.15)
            .fontColor([this.canMoveUp ? this.pal.fg : this.pal.dim2])
        }
        .id(this.upBtnId)
        .accessibilityText('上移 ' + this.title)
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor(this.canMoveUp ? this.pal.surface2 : Color.Transparent)
        .opacity(this.canMoveUp ? 1.0 : 0.32)
        .enabled(this.canMoveUp)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
        .onClick(() => {
          if (this.canMoveUp) {
            Haptics.tick();
            this.onMoveUp();
          }
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.chevron_down'))
            .fontSize(15)
            .maxFontScale(1.15)
            .fontColor([this.canMoveDown ? this.pal.fg : this.pal.dim2])
        }
        .id(this.downBtnId)
        .accessibilityText('下移 ' + this.title)
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor(this.canMoveDown ? this.pal.surface2 : Color.Transparent)
        .opacity(this.canMoveDown ? 1.0 : 0.32)
        .enabled(this.canMoveDown)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
        .onClick(() => {
          if (this.canMoveDown) {
            Haptics.tick();
            this.onMoveDown();
          }
        })
      }
      .flexShrink(0)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 11, bottom: 11 })
    .alignItems(VerticalAlign.Center)
  }
}

/**
 * 搜索页内快捷自定义板块排序半模态内容：
 * - 支持实时调整「搜索历史 / 搜索发现 / B 站热搜」上下位置与一键恢复默认，背后搜索主页同步刷新；
 * - 提供直达「设置 → 搜索与发现」入口，统一管理热搜与发现的显隐开关。
 */
@Component
export struct SearchLandingOrderSheetContent {
  @Prop bottomInset: number = 20;
  @Prop historyCount: number = 0;

  onOpenMoreSettings: () => void = () => {};
  onClose: () => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('hideSearchDiscover') hideDiscover: boolean = false;
  @StorageLink('hideSearchHot') hideHot: boolean = false;
  @StorageLink(StorageKeys.SEARCH_LANDING_ORDER_KEY) @Watch('onOrderKeyChanged') orderKey: string =
    DEFAULT_SEARCH_LANDING_ORDER_KEY;

  @State private order: SearchLandingSectionId[] = DEFAULT_SEARCH_LANDING_ORDER.slice();

  aboutToAppear(): void {
    this.order = normalizeSearchLandingOrder(PrefsStore.settings().searchLandingOrder);
  }

  private onOrderKeyChanged(): void {
    this.order = parseSearchLandingOrderKey(this.orderKey);
  }

  private moveSection(secId: SearchLandingSectionId, delta: number): void {
    const next: SearchLandingSectionId[] = moveSearchLandingSection(this.order, secId, delta);
    const cfg: AppSettings = PrefsStore.settings();
    cfg.searchLandingOrder = next;
    PrefsStore.saveSettings(cfg);
    this.order = next;
  }

  private resetDefault(): void {
    Haptics.tick();
    if (isDefaultSearchLandingOrder(this.order)) {
      Toast.info('当前已是默认板块顺序');
      return;
    }
    const next: SearchLandingSectionId[] = DEFAULT_SEARCH_LANDING_ORDER.slice();
    const cfg: AppSettings = PrefsStore.settings();
    cfg.searchLandingOrder = next;
    PrefsStore.saveSettings(cfg);
    this.order = next;
    Toast.ok('已恢复默认板块顺序');
  }

  private isSectionHidden(secId: SearchLandingSectionId): boolean {
    if (secId === SEARCH_SECTION_DISCOVER) {
      return this.hideDiscover;
    }
    if (secId === SEARCH_SECTION_HOT) {
      return this.hideHot;
    }
    return false;
  }

  private rowSubtitle(secId: SearchLandingSectionId): string {
    if (secId === SEARCH_SECTION_HISTORY) {
      return this.historyCount > 0
        ? ('当前 ' + this.historyCount + ' 条搜索记录')
        : '暂无记录，发起搜索后按此位置展示';
    }
    if (secId === SEARCH_SECTION_DISCOVER) {
      return this.hideDiscover
        ? '当前已隐藏，可在「搜索与发现」设置中重新开启'
        : searchLandingSectionDesc(secId);
    }
    return this.hideHot
      ? '当前已隐藏，可在「搜索与发现」设置中重新开启'
      : searchLandingSectionDesc(secId);
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text('搜索页板块排序')
            .fontSize(Tokens.fsTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
          Text('调整历史、发现与热搜的上下位置')
            .fontSize(Tokens.fsCaption)
            .fontColor(this.pal.dim2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('恢复默认')
          .id('search_order_sheet_reset_btn')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accent)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accentSoft)
          .opacity(isDefaultSearchLandingOrder(this.order) ? 0.52 : 1.0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.resetDefault();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Column() {
        ForEach(this.order, (secId: SearchLandingSectionId) => {
          if (this.order.indexOf(secId) > 0) {
            SettingsDivider()
          }
          SearchLandingOrderRow({
            icon: searchLandingSectionIcon(secId),
            title: searchLandingSectionTitle(secId),
            subtitle: this.rowSubtitle(secId),
            rank: this.order.indexOf(secId) + 1,
            hiddenTag: this.isSectionHidden(secId),
            canMoveUp: this.order.indexOf(secId) > 0,
            canMoveDown: this.order.indexOf(secId) >= 0 && this.order.indexOf(secId) < this.order.length - 1,
            upBtnId: 'search_order_sheet_up_' + secId,
            downBtnId: 'search_order_sheet_down_' + secId,
            entered: true,
            cardDelay: 0,
            onMoveUp: () => {
              this.moveSection(secId, -1);
            },
            onMoveDown: () => {
              this.moveSection(secId, 1);
            }
          })
            .id('search_order_sheet_row_' + secId)
        }, (secId: SearchLandingSectionId) => 'slo_sheet_' + secId)
      }
      .width('100%')
      .borderRadius(Tokens.rLg)
      .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
      .border(Mat.cardBorder(this.hdsOn, this.pal))
      .clip(true)

      Row({ space: 6 }) {
        SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
          .fontSize(15)
          .fontColor([this.pal.dim])
        Text('前往「搜索与发现」设置管理显隐与记录')
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.dim)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(13)
          .fontColor([this.pal.dim2])
      }
      .id('search_order_sheet_settings_btn')
      .width('100%')
      .padding({ left: 14, right: 12, top: 12, bottom: 12 })
      .borderRadius(Tokens.rCard)
      .backgroundColor(this.pal.surface2)
      .alignItems(VerticalAlign.Center)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
      .onClick(() => {
        Haptics.tap();
        this.onOpenMoreSettings();
      })

      Text('完成')
        .id('search_order_sheet_done_btn')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.pal.fg)
        .textAlign(TextAlign.Center)
        .width('100%')
        .padding({ top: 12, bottom: 12 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.pal.surface3)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => {
          Haptics.soft();
          this.onClose();
        })
    }
    .id('search_order_sheet_root')
    .width('100%')
    .padding({
      left: 16,
      right: 16,
      top: 10,
      bottom: Math.max(20, this.bottomInset + 12)
    })
  }
}
