import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { SettingsDivider, VividSpinIcon } from '../settings/SettingsWidgets';
import {
  HOME_TAB_HOT,
  HomeTabId,
  OFFICIAL_ZONE_CATALOG,
  OfficialZoneEntry,
  homeTabLabel
} from './HomeTabsConfig';
import { homeTabIcon } from './HomeTabsCustomSheet';
import {
  DEFAULT_HOME_ZONE_PINNED,
  DEFAULT_HOME_ZONE_PINNED_KEY,
  HOME_ZONE_PINNED_MAX_COUNT,
  ZONE_FEATURED_TILES,
  ZONE_PGC_TILES,
  ZoneFeaturedTileSpec,
  ZonePgcTileSpec,
  moveHomeZonePinned,
  normalizeHomeZonePinned,
  parseHomeZonePinnedKey,
  toggleHomeZonePinned
} from './HomeZonePinConfig';

/**
 * 常用分区已置顶顺序单行组件（独立 @Component 规避多参 @Builder 按值拷贝不刷新坑）：
 * 支持上移、下移调整常用置顶顺序以及一键移出常用栏目。
 */
@Component
struct ZonePinnedOrderRow {
  @Prop idPrefix: string = 'home_zone_pin';
  @Prop tabId: HomeTabId = HOME_TAB_HOT;
  @Prop rank: number = 1;
  @Prop canMoveUp: boolean = false;
  @Prop canMoveDown: boolean = false;
  onMoveUp: () => void = () => {};
  onMoveDown: () => void = () => {};
  onRemove: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  build() {
    Row({ space: 10 }) {
      VividSpinIcon({
        symbol: homeTabIcon(this.tabId),
        entered: true,
        cardDelay: 0,
        glyphSize: 20,
        slotSize: 24,
        danger: false
      })

      Row({ space: 6 }) {
        Text(homeTabLabel(this.tabId))
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text('第 ' + String(this.rank) + ' 位')
          .fontSize(10.5)
          .maxFontScale(1.15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accent)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accentSoft)
          .flexShrink(0)
      }
      .layoutWeight(1)
      .alignItems(VerticalAlign.Center)

      Row({ space: 5 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.chevron_up'))
            .fontSize(14)
            .maxFontScale(1.15)
            .fontColor([this.canMoveUp ? this.pal.fg : this.pal.dim2])
        }
        .id(this.idPrefix + '_up_' + this.tabId)
        .accessibilityText('前移 ' + homeTabLabel(this.tabId))
        .width(30)
        .height(30)
        .borderRadius(15)
        .backgroundColor(this.canMoveUp ? this.pal.surface2 : Color.Transparent)
        .opacity(this.canMoveUp ? 1.0 : 0.3)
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
            .fontSize(14)
            .maxFontScale(1.15)
            .fontColor([this.canMoveDown ? this.pal.fg : this.pal.dim2])
        }
        .id(this.idPrefix + '_down_' + this.tabId)
        .accessibilityText('后移 ' + homeTabLabel(this.tabId))
        .width(30)
        .height(30)
        .borderRadius(15)
        .backgroundColor(this.canMoveDown ? this.pal.surface2 : Color.Transparent)
        .opacity(this.canMoveDown ? 1.0 : 0.3)
        .enabled(this.canMoveDown)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
        .onClick(() => {
          if (this.canMoveDown) {
            Haptics.tick();
            this.onMoveDown();
          }
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(12)
            .maxFontScale(1.15)
            .fontColor([this.pal.dim])
        }
        .id(this.idPrefix + '_remove_' + this.tabId)
        .accessibilityText('移出常用 ' + homeTabLabel(this.tabId))
        .width(30)
        .height(30)
        .borderRadius(15)
        .backgroundColor(this.pal.surface2)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
        .onClick(() => {
          Haptics.tick();
          this.onRemove();
        })
      }
      .flexShrink(0)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: 14, right: 12, top: 9, bottom: 9 })
    .alignItems(VerticalAlign.Center)
  }
}

/**
 * 常用分区弹窗点选胶囊组件（独立 @Component 避免多参 @Builder 按值拷贝不刷新）
 */
@Component
struct ZonePinPickerChip {
  @Prop idPrefix: string = 'home_zone_pin';
  @Prop tabId: HomeTabId = '';
  @Prop label: string = '';
  @Prop selected: boolean = false;
  onTap: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  build() {
    Row({ space: 5 }) {
      SymbolGlyph(homeTabIcon(this.tabId))
        .fontSize(13)
        .maxFontScale(1.15)
        .fontColor([this.selected ? this.pal.accent : this.pal.dim])

      Text(this.label)
        .fontSize(12.5)
        .maxFontScale(1.15)
        .maxLines(1)
        .fontWeight(this.selected ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.selected ? this.pal.accent : this.pal.fg)

      SymbolGlyph(this.selected ? $r('sys.symbol.checkmark') : $r('sys.symbol.plus'))
        .fontSize(11)
        .maxFontScale(1.15)
        .fontColor([this.selected ? this.pal.accent : this.pal.dim2])
    }
    .id(this.idPrefix + '_chip_' + this.tabId)
    .padding({ left: 10, right: 9, top: 7, bottom: 7 })
    .margin({ right: 7, bottom: 7 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(this.selected ? this.pal.accentSoft : this.pal.surface2)
    .border({
      width: this.selected ? 1 : 0.6,
      color: this.selected ? this.pal.accent : this.pal.line
    })
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      this.onTap();
    })
  }
}

/**
 * 分区页「常用」置顶栏目管理半模态（供 HomeZoneDirectoryView 与 SettingsHomeFeedPage 复用，通过 idPrefix 隔离全局唯一 ID）：
 * - 顶部显示已置顶计数与一键清空操作；
 * - 中部单层受控 Scroll 展示已置顶顺序调整列表与「热门与排行 / 番剧与影视 / 官方内容分区」三组快捷点选墙；
 * - 改动即时写入 PrefsStore 并同步分区页与顶部二级条，无需二次保存。
 */
@Component
export struct HomeZonePinnedSheet {
  @Prop bottomInset: number = 20;
  @Prop winHeightVp: number = 844;
  @Prop idPrefix: string = 'home_zone_pin';
  onClose: () => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.HOME_ZONE_PINNED_KEY) @Watch('onPinnedKeyChange') homeZonePinnedKey: string =
    DEFAULT_HOME_ZONE_PINNED_KEY;

  @State private pinned: HomeTabId[] = DEFAULT_HOME_ZONE_PINNED.slice();

  aboutToAppear(): void {
    this.pinned = normalizeHomeZonePinned(PrefsStore.settings().homeZonePinned);
  }

  private onPinnedKeyChange(): void {
    this.pinned = parseHomeZonePinnedKey(this.homeZonePinnedKey);
  }

  private commitPinned(nextPinned: HomeTabId[]): void {
    const cfg: AppSettings = PrefsStore.settings();
    cfg.homeZonePinned = nextPinned;
    PrefsStore.saveSettings(cfg);
    this.pinned = normalizeHomeZonePinned(PrefsStore.settings().homeZonePinned);
  }

  private handleToggle(tabId: HomeTabId): void {
    const currentlyPinned: boolean = this.pinned.indexOf(tabId) >= 0;
    if (!currentlyPinned && this.pinned.length >= HOME_ZONE_PINNED_MAX_COUNT) {
      Haptics.soft();
      Toast.info('常用栏目最多置顶 ' + String(HOME_ZONE_PINNED_MAX_COUNT) + ' 项，请先移出部分分区');
      return;
    }
    Haptics.tick();
    const nextPinned: HomeTabId[] = toggleHomeZonePinned(this.pinned, tabId, !currentlyPinned);
    this.commitPinned(nextPinned);
  }

  private handleMove(tabId: HomeTabId, delta: number): void {
    const nextPinned: HomeTabId[] = moveHomeZonePinned(this.pinned, tabId, delta);
    this.commitPinned(nextPinned);
  }

  private handleClear(): void {
    if (this.pinned.length === 0) {
      Toast.info('当前常用栏目已为空');
      return;
    }
    Haptics.tick();
    this.commitPinned([]);
    Toast.ok('已清空常用分区');
  }

  private shouldShowPinnedRowDivider(tabId: HomeTabId): boolean {
    return this.pinned.indexOf(tabId) > 0;
  }

  private isDefaultPrefix(): boolean {
    return this.idPrefix === 'home_zone_pin';
  }

  private sheetRootId(): string {
    return this.isDefaultPrefix() ? 'home_zone_pin_sheet_root' : (this.idPrefix + '_sheet_root');
  }

  private sheetClearBtnId(): string {
    return this.isDefaultPrefix() ? 'home_zone_pin_sheet_clear_btn' : (this.idPrefix + '_sheet_clear_btn');
  }

  private sheetDoneBtnId(): string {
    return this.isDefaultPrefix() ? 'home_zone_pin_sheet_done_btn' : (this.idPrefix + '_sheet_done_btn');
  }

  private sheetCountLabelId(): string {
    return this.isDefaultPrefix() ? 'home_zone_pin_sheet_count_label' : (this.idPrefix + '_sheet_count_label');
  }

  private sheetTargetHeightVp(): number {
    const safeH: number = Number.isFinite(this.winHeightVp) && this.winHeightVp > 400 ? this.winHeightVp : 844;
    return Math.max(420, Math.min(680, Math.round(safeH * 0.84)));
  }

  build() {
    Column({ space: 10 }) {
      // 固定顶部标题栏
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text('管理常用分区')
            .fontSize(Tokens.fsTitle)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
          Text('置顶到分区页最上方与二级条前排（已置顶 ' + String(this.pinned.length) + ' / ' + String(HOME_ZONE_PINNED_MAX_COUNT) + ' 项）')
            .id(this.sheetCountLabelId())
            .fontSize(Tokens.fsCaption)
            .fontColor(this.pal.dim2)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('清空')
          .id(this.sheetClearBtnId())
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accent)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accentSoft)
          .opacity(this.pinned.length > 0 ? 1.0 : 0.45)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.handleClear();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // 中部单层可滚动编辑区（父容器具有显式受控高度 sheetTargetHeightVp，不与系统 SheetScroll 抢滑）
      Scroll() {
        Column({ space: 12 }) {
          if (this.pinned.length > 0) {
            Column() {
              ForEach(this.pinned, (tabId: HomeTabId) => {
                if (this.shouldShowPinnedRowDivider(tabId)) {
                  SettingsDivider()
                }
                ZonePinnedOrderRow({
                  idPrefix: this.idPrefix,
                  tabId: tabId,
                  rank: this.pinned.indexOf(tabId) + 1,
                  canMoveUp: this.pinned.indexOf(tabId) > 0,
                  canMoveDown: this.pinned.indexOf(tabId) >= 0 && this.pinned.indexOf(tabId) < this.pinned.length - 1,
                  onMoveUp: () => {
                    this.handleMove(tabId, -1);
                  },
                  onMoveDown: () => {
                    this.handleMove(tabId, 1);
                  },
                  onRemove: () => {
                    this.handleToggle(tabId);
                  }
                })
                  .id(this.idPrefix + '_row_' + tabId)
              }, (tabId: HomeTabId) => 'hzp_row_' + tabId)
            }
            .id(this.idPrefix + '_order_list')
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
            .border(Mat.cardBorder(this.hdsOn, this.pal))
            .clip(true)
          }

          // 1. 热门与排行
          Column({ space: 8 }) {
            Row({ space: 6 }) {
              Text('热门与排行')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
              Text('点按置顶或移出常用')
                .fontSize(11)
                .fontColor(this.pal.dim2)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              ForEach(ZONE_FEATURED_TILES, (spec: ZoneFeaturedTileSpec) => {
                ZonePinPickerChip({
                  idPrefix: this.idPrefix,
                  tabId: spec.id,
                  label: spec.label,
                  selected: this.pinned.indexOf(spec.id) >= 0,
                  onTap: () => {
                    this.handleToggle(spec.id);
                  }
                })
              }, (spec: ZoneFeaturedTileSpec) => 'hzp_feat_' + spec.id)
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: 12, right: 5, top: 12, bottom: 5 })
          .borderRadius(Tokens.rLg)
          .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
          .border(Mat.cardBorder(this.hdsOn, this.pal))

          // 2. 番剧与影视
          Column({ space: 8 }) {
            Row({ space: 6 }) {
              Text('番剧与影视')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
              Text('官方正片分类')
                .fontSize(11)
                .fontColor(this.pal.dim2)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              ForEach(ZONE_PGC_TILES, (spec: ZonePgcTileSpec) => {
                ZonePinPickerChip({
                  idPrefix: this.idPrefix,
                  tabId: spec.tabId,
                  label: spec.label,
                  selected: this.pinned.indexOf(spec.tabId) >= 0,
                  onTap: () => {
                    this.handleToggle(spec.tabId);
                  }
                })
              }, (spec: ZonePgcTileSpec) => 'hzp_pgc_' + spec.tabId)
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: 12, right: 5, top: 12, bottom: 5 })
          .borderRadius(Tokens.rLg)
          .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
          .border(Mat.cardBorder(this.hdsOn, this.pal))

          // 3. 官方内容分区（31 项）
          Column({ space: 8 }) {
            Row({ space: 6 }) {
              Text('官方内容分区')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
              Text('共 ' + String(OFFICIAL_ZONE_CATALOG.length) + ' 个分区')
                .fontSize(11)
                .fontColor(this.pal.dim2)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              ForEach(OFFICIAL_ZONE_CATALOG, (entry: OfficialZoneEntry) => {
                ZonePinPickerChip({
                  idPrefix: this.idPrefix,
                  tabId: entry.id,
                  label: entry.label,
                  selected: this.pinned.indexOf(entry.id) >= 0,
                  onTap: () => {
                    this.handleToggle(entry.id);
                  }
                })
              }, (entry: OfficialZoneEntry) => 'hzp_zone_' + entry.id)
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: 12, right: 5, top: 12, bottom: 5 })
          .borderRadius(Tokens.rLg)
          .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
          .border(Mat.cardBorder(this.hdsOn, this.pal))
        }
        .width('100%')
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      // 固定底部完成按钮
      Text('完成')
        .id(this.sheetDoneBtnId())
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
    .id(this.sheetRootId())
    .width('100%')
    .height(this.sheetTargetHeightVp())
    .padding({
      left: 16,
      right: 16,
      top: 10,
      bottom: Math.max(16, this.bottomInset + 8)
    })
  }
}
