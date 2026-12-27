import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { SettingsDivider, SettingsSwitch, VividSpinIcon } from '../settings/SettingsWidgets';
import {
  DEFAULT_HOME_TABS,
  DEFAULT_HOME_TABS_KEY,
  HOME_TAB_BANGUMI,
  HOME_TAB_HOT,
  HOME_TAB_LIVE,
  HOME_TAB_RANK,
  HOME_TAB_RCMD,
  HOME_TAB_ZONE,
  HOME_TABS_MAX_COUNT,
  HomeTabId,
  OFFICIAL_PGC_CATALOG,
  OFFICIAL_ZONE_CATALOG,
  OfficialPgcEntry,
  OfficialZoneEntry,
  homeTabCategory,
  homeTabDesc,
  homeTabLabel,
  isDefaultHomeTabs,
  isHomeTabPinned,
  moveHomeTab,
  normalizeHomeTabs,
  orderedHomeTabIdsForEditor,
  parseHomeTabsKey,
  parsePgcSeasonType,
  parseZoneTabTid,
  resolveEffectiveHomeTab,
  toggleHomeTab
} from './HomeTabsConfig';

export function homeTabIcon(id: HomeTabId): Resource {
  if (id === HOME_TAB_RCMD) {
    return $r('sys.symbol.house');
  }
  if (id === HOME_TAB_HOT) {
    return $r('sys.symbol.flame_fill');
  }
  if (id === HOME_TAB_BANGUMI) {
    return $r('sys.symbol.film');
  }
  if (id === HOME_TAB_RANK) {
    return $r('sys.symbol.star_trophy');
  }
  if (id === HOME_TAB_LIVE) {
    return $r('sys.symbol.dot_radiowaves_left_and_right');
  }
  if (id === HOME_TAB_ZONE) {
    return $r('sys.symbol.square_grid_2x2');
  }
  const pgcSt: number = parsePgcSeasonType(id);
  if (pgcSt > 0) {
    if (pgcSt === 4) { return $r('sys.symbol.TV_tv'); }
    if (pgcSt === 3) { return $r('sys.symbol.camera'); }
    if (pgcSt === 2) { return $r('sys.symbol.film'); }
    if (pgcSt === 5) { return $r('sys.symbol.play_square'); }
    if (pgcSt === 7) { return $r('sys.symbol.mic'); }
    return $r('sys.symbol.film');
  }
  const tid: number = parseZoneTabTid(id);
  if (tid === 1005) { return $r('sys.symbol.play_round_rectangle'); }
  if (tid === 1008) { return $r('sys.symbol.bolt_fill'); }
  if (tid === 1012) { return $r('sys.symbol.bolt_circle'); }
  if (tid === 1010) { return $r('sys.symbol.bookmark'); }
  if (tid === 1011) { return $r('sys.symbol.AI_wand_stars_and_cloud'); }
  if (tid === 1003) { return $r('sys.symbol.music_fill'); }
  if (tid === 1004) { return $r('sys.symbol.music_note_radiowaves_left_and_right'); }
  if (tid === 1001) { return $r('sys.symbol.play_video'); }
  if (tid === 1002) { return $r('sys.symbol.star_fill'); }
  if (tid === 1007) { return $r('sys.symbol.bolt_2_fill'); }
  if (tid === 1020) { return $r('sys.symbol.flame'); }
  if (tid === 1013) { return $r('sys.symbol.gauge_with_dots_needle_33percent'); }
  if (tid === 1014) { return $r('sys.symbol.wand_and_stars'); }
  if (tid === 1018) { return $r('sys.symbol.star_trophy'); }
  if (tid === 1024) { return $r('sys.symbol.heart_fill'); }
  if (tid === 1009) { return $r('sys.symbol.doc_plaintext'); }
  if (tid === 1006) { return $r('sys.symbol.paintpalette'); }
  if (tid === 1021) { return $r('sys.symbol.rectangle_stack'); }
  if (tid === 1016) { return $r('sys.symbol.local'); }
  if (tid === 1017) { return $r('sys.symbol.a_4d_vibration'); }
  if (tid === 1019) { return $r('sys.symbol.paintbrush_pointed'); }
  if (tid === 1015) { return $r('sys.symbol.house_fill'); }
  if (tid === 1022) { return $r('sys.symbol.paperplane_fill'); }
  if (tid === 1023) { return $r('sys.symbol.sun_max'); }
  if (tid === 1025) { return $r('sys.symbol.person_2'); }
  if (tid === 1026) { return $r('sys.symbol.checkmark_shield'); }
  if (tid === 1027) { return $r('sys.symbol.message_fill'); }
  if (tid === 1029) { return $r('sys.symbol.camera'); }
  if (tid === 1030) { return $r('sys.symbol.star'); }
  if (tid === 1031) { return $r('sys.symbol.info_circle_fill'); }
  if (tid === 1028) { return $r('sys.symbol.moon_fill'); }
  return $r('sys.symbol.square_grid_2x2');
}

/**
 * 首页顶部频道标签编辑单行组件（独立 @Component 规避多参 @Builder 按值拷贝不刷新坑）：
 * - 左侧品牌色 VividSpinIcon + 频道标题 + 位次/官方分区/已隐藏徽标 + 描述；
 * - 右侧提供 30x30vp 左移/右移圆形箭头钮（全部已启用标签含「推荐」与官方分区均可调序）与幂等 SettingsSwitch；
 * - 「推荐」常驻保护不可关闭，点击禁用态提示保留说明，其余频道与官方分区均可自由开关增删。
 */
@Component
struct HomeTabEditorRow {
  @Prop tabId: HomeTabId = HOME_TAB_RCMD;
  @Prop enabledTab: boolean = true;
  @Prop pinned: boolean = false;
  @Prop rank: number = 1;
  @Prop showMoveArrows: boolean = false;
  @Prop canMoveLeft: boolean = false;
  @Prop canMoveRight: boolean = false;

  onMoveLeft: () => void = () => {};
  onMoveRight: () => void = () => {};
  onToggle: (enable: boolean) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  private isOfficialExtended(): boolean {
    return homeTabCategory(this.tabId) !== 'core';
  }

  build() {
    Row({ space: 10 }) {
      VividSpinIcon({
        symbol: homeTabIcon(this.tabId),
        entered: true,
        cardDelay: 0,
        glyphSize: 22,
        slotSize: 24,
        danger: false
      })
        .opacity(this.enabledTab ? 1.0 : 0.48)

      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(homeTabLabel(this.tabId))
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.enabledTab ? this.pal.fg : this.pal.dim)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })

          if (this.enabledTab) {
            Text('第 ' + this.rank + ' 位')
              .fontSize(10.5)
              .maxFontScale(1.15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accentSoft)
              .flexShrink(0)
          } else {
            Text('已隐藏')
              .fontSize(10.5)
              .maxFontScale(1.15)
              .fontColor(this.pal.dim2)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface2)
              .flexShrink(0)
          }

          if (this.enabledTab && this.isOfficialExtended()) {
            Text('分区')
              .fontSize(10)
              .maxFontScale(1.15)
              .fontColor(this.pal.dim)
              .padding({ left: 5, right: 5, top: 2, bottom: 2 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface2)
              .flexShrink(0)
          }
        }
        .alignItems(VerticalAlign.Center)

        Text(homeTabDesc(this.tabId))
          .fontSize(11.5)
          .fontColor(this.pal.dim2)
          .lineHeight(16)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Row({ space: 5 }) {
        if (this.showMoveArrows) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.chevron_up'))
              .fontSize(14)
              .maxFontScale(1.15)
              .fontColor([this.canMoveLeft ? this.pal.fg : this.pal.dim2])
          }
          .id('home_tab_up_' + this.tabId)
          .accessibilityText('前移 ' + homeTabLabel(this.tabId))
          .width(30)
          .height(30)
          .borderRadius(15)
          .backgroundColor(this.canMoveLeft ? this.pal.surface2 : Color.Transparent)
          .opacity(this.canMoveLeft ? 1.0 : 0.3)
          .enabled(this.canMoveLeft)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
          .onClick(() => {
            if (this.canMoveLeft) {
              Haptics.tick();
              this.onMoveLeft();
            }
          })

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.chevron_down'))
              .fontSize(14)
              .maxFontScale(1.15)
              .fontColor([this.canMoveRight ? this.pal.fg : this.pal.dim2])
          }
          .id('home_tab_down_' + this.tabId)
          .accessibilityText('后移 ' + homeTabLabel(this.tabId))
          .width(30)
          .height(30)
          .borderRadius(15)
          .backgroundColor(this.canMoveRight ? this.pal.surface2 : Color.Transparent)
          .opacity(this.canMoveRight ? 1.0 : 0.3)
          .enabled(this.canMoveRight)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
          .onClick(() => {
            if (this.canMoveRight) {
              Haptics.tick();
              this.onMoveRight();
            }
          })
        }

        if (this.pinned) {
          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.lock_fill'))
              .fontSize(11)
              .maxFontScale(1.1)
              .fontColor([this.pal.accent])
            Text('必留')
              .fontSize(11)
              .maxFontScale(1.1)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
          }
          .id('home_tab_toggle_' + this.tabId)
          .accessibilityText('推荐为首页常驻频道，不可隐藏')
          .width(46)
          .height(26)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accentSoft)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.soft();
            this.onToggle(false);
          })
        } else {
          Row() {
            SettingsSwitch({
              isOn: this.enabledTab,
              disabled: false,
              onChanged: (val: boolean) => {
                this.onToggle(val);
              }
            })
          }
          .id('home_tab_toggle_' + this.tabId)
        }
      }
      .flexShrink(0)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: 14, right: 12, top: 10, bottom: 10 })
    .alignItems(VerticalAlign.Center)
  }
}

/**
 * 官方分区标签点选胶囊组件（独立 @Component 规避多参 @Builder 按值拷贝不刷新坑）：
 * - 已加入顶栏时高亮品牌主色 + 勾选图标；未加入时呈现柔和底色 + 加号图标；
 * - 点按立即增删并实时同步顶部预览胶囊。
 */
@Component
struct OfficialTabPickerChip {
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
    .id('home_tab_chip_' + this.tabId)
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
 * 首页顶部频道标签自定义半模态（复用至「首页与推荐」「外观设置 → 顶栏与底栏」「导航栏自定义」「首页分区页」）：
 * - 顶部固定标题、一键恢复默认与可横滑实时预览胶囊（1~12 项直观呈现从左到右排列结果）；
 * - 中部滚动区包含：1) 已启用标签（含已添加的官方分区）排序与基础 6 频道开关列表；2) 官方 31 个内容分区与 5 个追番影视标签点选墙；
 * - 若关闭的频道恰好为「首页默认频道」，自动回落至「推荐」并轻提示同步说明。
 */
@Component
export struct HomeTabsCustomSheet {
  @Prop bottomInset: number = 20;
  @Prop winHeightVp: number = 844;
  onClose: () => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.HOME_TABS_KEY) @Watch('onHomeTabsKeyChanged') homeTabsKey: string = DEFAULT_HOME_TABS_KEY;
  @StorageLink('homeActiveTab') homeActiveTab: string = HOME_TAB_RCMD;

  @State private tabs: HomeTabId[] = DEFAULT_HOME_TABS.slice();
  @State private defaultTabId: HomeTabId = HOME_TAB_RCMD;

  private previewScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.syncFromPrefs();
  }

  private syncFromPrefs(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.tabs = normalizeHomeTabs(cfg.homeTabs);
    this.defaultTabId = resolveEffectiveHomeTab(cfg.defaultHomeTab, this.tabs);
  }

  private onHomeTabsKeyChanged(): void {
    this.tabs = parseHomeTabsKey(this.homeTabsKey);
    this.defaultTabId = resolveEffectiveHomeTab(PrefsStore.settings().defaultHomeTab, this.tabs);
  }

  private commitTabs(nextTabs: HomeTabId[], disabledTabId: HomeTabId | null = null): void {
    const cfg: AppSettings = PrefsStore.settings();
    const prevDefault: string = cfg.defaultHomeTab;
    cfg.homeTabs = nextTabs;
    const nextDefault: HomeTabId = resolveEffectiveHomeTab(prevDefault, nextTabs);
    const defaultReset: boolean = disabledTabId !== null && prevDefault === disabledTabId && nextDefault !== prevDefault;
    cfg.defaultHomeTab = nextDefault;
    PrefsStore.saveSettings(cfg);
    this.tabs = normalizeHomeTabs(PrefsStore.settings().homeTabs);
    this.defaultTabId = nextDefault;
    if (defaultReset && disabledTabId !== null) {
      Toast.info('已隐藏「' + homeTabLabel(disabledTabId) + '」，首页默认频道已自动切回「推荐」');
    }
  }

  private handleToggle(tabId: HomeTabId, enable: boolean): void {
    if (isHomeTabPinned(tabId) && !enable) {
      Toast.info('「推荐」为首页常驻频道，不可隐藏');
      return;
    }
    if (enable && this.tabs.indexOf(tabId) < 0 && this.tabs.length >= HOME_TABS_MAX_COUNT) {
      Haptics.soft();
      Toast.info('首页顶部标签最多启用 ' + String(HOME_TABS_MAX_COUNT) + ' 项，请先关闭部分标签后再添加');
      return;
    }
    const nextTabs: HomeTabId[] = toggleHomeTab(this.tabs, tabId, enable);
    this.commitTabs(nextTabs, enable ? null : tabId);
  }

  private handleChipTap(tabId: HomeTabId): void {
    const currentlyEnabled: boolean = this.tabs.indexOf(tabId) >= 0;
    if (!currentlyEnabled && this.tabs.length >= HOME_TABS_MAX_COUNT) {
      Haptics.soft();
      Toast.info('首页顶部标签最多启用 ' + String(HOME_TABS_MAX_COUNT) + ' 项，请先关闭部分标签后再添加');
      return;
    }
    Haptics.tick();
    this.handleToggle(tabId, !currentlyEnabled);
  }

  private handleMove(tabId: HomeTabId, delta: number): void {
    const nextTabs: HomeTabId[] = moveHomeTab(this.tabs, tabId, delta);
    this.commitTabs(nextTabs, null);
  }

  private handleReset(): void {
    Haptics.tick();
    if (isDefaultHomeTabs(this.tabs)) {
      Toast.info('当前已是默认首页频道标签');
      return;
    }
    this.commitTabs(DEFAULT_HOME_TABS.slice(), null);
    Toast.ok('已恢复默认首页频道标签（推荐 / 热门 / 番剧 / 排行 / 直播）');
  }

  private previewHighlightedId(): HomeTabId {
    return resolveEffectiveHomeTab(this.homeActiveTab, this.tabs);
  }

  private orderedIds(): HomeTabId[] {
    return orderedHomeTabIdsForEditor(this.tabs);
  }

  private shouldShowRowDivider(tabId: HomeTabId): boolean {
    const list: HomeTabId[] = this.orderedIds();
    return list.indexOf(tabId) > 0;
  }

  private sheetTargetHeightVp(): number {
    const safeH: number = Number.isFinite(this.winHeightVp) && this.winHeightVp > 400 ? this.winHeightVp : 844;
    return Math.max(420, Math.min(680, Math.round(safeH * 0.84)));
  }

  build() {
    Column({ space: 10 }) {
      // 固定顶部：标题、恢复默认与可横滑实时预览卡
      Column({ space: 10 }) {
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text('首页顶部频道标签')
              .fontSize(Tokens.fsTitle)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
            Text('「推荐」常驻必留，可增删官方分区与频道（1~' + String(HOME_TABS_MAX_COUNT) + ' 项）并调整左右顺序')
              .fontSize(Tokens.fsCaption)
              .fontColor(this.pal.dim2)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Text('恢复默认')
            .id('home_tabs_sheet_reset_btn')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accentSoft)
            .opacity(isDefaultHomeTabs(this.tabs) ? 0.52 : 1.0)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.handleReset();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        // 实时首页顶栏效果预览卡（超过 5 项或含长标签自动支持横向滚动预览）
        Column({ space: 8 }) {
          Row() {
            Text('首页顶栏实时预览（从左到右）')
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.dim2)
            Blank()
            Text('已启用 ' + String(this.tabs.length) + ' / ' + String(HOME_TABS_MAX_COUNT))
              .id('home_tabs_sheet_count_label')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
              .padding({ left: 8, right: 8, top: 2.5, bottom: 2.5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accentSoft)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Row({ space: 8 }) {
            Scroll(this.previewScroller) {
              Row({ space: 2 }) {
                ForEach(this.tabs, (tabId: HomeTabId) => {
                  Text(homeTabLabel(tabId))
                    .fontSize(12)
                    .maxFontScale(1.15)
                    .maxLines(1)
                    .fontWeight(this.previewHighlightedId() === tabId ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(this.previewHighlightedId() === tabId ? this.pal.accentInk : this.pal.fg)
                    .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.previewHighlightedId() === tabId ? this.pal.accent : Color.Transparent)
                }, (tabId: HomeTabId) => 'ht_prev_' + tabId)
              }
              .padding(3.5)
              .alignItems(VerticalAlign.Center)
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring)
            .align(Alignment.Start)
            .layoutWeight(1)
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
            .border(Mat.cardBorder(this.hdsOn, this.pal))

            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.rectangle_split_2x1'))
                .fontSize(14)
                .fontColor([this.pal.dim2])
            }
            .width(34)
            .height(34)
            .borderRadius(17)
            .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
            .border(Mat.cardBorder(this.hdsOn, this.pal))
            .opacity(0.75)
            .flexShrink(0)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .id('home_tabs_sheet_preview')
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(Tokens.rLg)
        .backgroundColor(this.pal.surface2)
      }
      .width('100%')

      // 中部可滚动自定义区：已启用/基础频道排序列表 + 官方分区与影视标签墙
      Scroll() {
        Column({ space: 12 }) {
          // 1. 已启用频道（含已添加官方分区）与核心频道开关列表
          Column() {
            ForEach(this.orderedIds(), (tabId: HomeTabId) => {
              if (this.shouldShowRowDivider(tabId)) {
                SettingsDivider()
              }
              HomeTabEditorRow({
                tabId: tabId,
                enabledTab: this.tabs.indexOf(tabId) >= 0,
                pinned: isHomeTabPinned(tabId),
                rank: this.tabs.indexOf(tabId) + 1,
                showMoveArrows: this.tabs.indexOf(tabId) >= 0 && this.tabs.length > 1,
                canMoveLeft: this.tabs.indexOf(tabId) > 0,
                canMoveRight: this.tabs.indexOf(tabId) >= 0 && this.tabs.indexOf(tabId) < this.tabs.length - 1,
                onMoveLeft: () => {
                  this.handleMove(tabId, -1);
                },
                onMoveRight: () => {
                  this.handleMove(tabId, 1);
                },
                onToggle: (enable: boolean) => {
                  this.handleToggle(tabId, enable);
                }
              })
                .id('home_tab_row_' + tabId)
            }, (tabId: HomeTabId) => 'home_tab_edit_' + tabId)
          }
          .width('100%')
          .borderRadius(Tokens.rLg)
          .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
          .border(Mat.cardBorder(this.hdsOn, this.pal))
          .clip(true)

          // 2. B 站官方内容分区点选墙（31 个官方新版分区，点按直接增删到首页顶栏）
          Column({ space: 8 }) {
            Row({ space: 6 }) {
              Text('添加官方内容分区')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
              Text('点按直接加入或移出顶栏')
                .fontSize(11)
                .fontColor(this.pal.dim2)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              ForEach(OFFICIAL_ZONE_CATALOG, (entry: OfficialZoneEntry) => {
                OfficialTabPickerChip({
                  tabId: entry.id,
                  label: entry.label,
                  selected: this.tabs.indexOf(entry.id) >= 0,
                  onTap: () => {
                    this.handleChipTap(entry.id);
                  }
                })
              }, (entry: OfficialZoneEntry) => 'ht_zone_chip_' + entry.id)
            }
            .width('100%')
          }
          .id('home_tabs_official_zone_section')
          .width('100%')
          .padding({ left: 12, right: 5, top: 12, bottom: 5 })
          .borderRadius(Tokens.rLg)
          .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
          .border(Mat.cardBorder(this.hdsOn, this.pal))

          // 3. B 站官方追番与影视直达频道点选墙（国创 / 纪录片 / 电影 / 电视剧 / 综艺）
          Column({ space: 8 }) {
            Row({ space: 6 }) {
              Text('添加官方追番与影视')
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
              Text('也可开启上方「分区」总览全部')
                .fontSize(11)
                .fontColor(this.pal.dim2)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              ForEach(OFFICIAL_PGC_CATALOG, (entry: OfficialPgcEntry) => {
                OfficialTabPickerChip({
                  tabId: entry.id,
                  label: entry.label,
                  selected: this.tabs.indexOf(entry.id) >= 0,
                  onTap: () => {
                    this.handleChipTap(entry.id);
                  }
                })
              }, (entry: OfficialPgcEntry) => 'ht_pgc_chip_' + entry.id)
            }
            .width('100%')
          }
          .id('home_tabs_official_pgc_section')
          .width('100%')
          .padding({ left: 12, right: 5, top: 12, bottom: 5 })
          .borderRadius(Tokens.rLg)
          .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
          .border(Mat.cardBorder(this.hdsOn, this.pal))

          Text('当前启动默认频道：「' + homeTabLabel(this.defaultTabId) + '」（可在「外观设置 → 顶栏与底栏 → 首页默认频道」调整）')
            .fontSize(11)
            .fontColor(this.pal.dim2)
            .lineHeight(16)
            .width('100%')
            .padding({ left: 4, right: 4, bottom: 4 })
        }
        .width('100%')
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      // 固定底部完成按钮
      Text('完成')
        .id('home_tabs_sheet_done_btn')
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
    .id('home_tabs_sheet_root')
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
