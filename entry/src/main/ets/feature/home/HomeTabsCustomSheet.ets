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
  HOME_TAB_RANK,
  HOME_TAB_RCMD,
  HOME_TABS_MAX_COUNT,
  HomeTabId,
  homeTabDesc,
  homeTabLabel,
  isDefaultHomeTabs,
  isHomeTabPinned,
  moveHomeTab,
  normalizeHomeTabs,
  orderedHomeTabIdsForEditor,
  parseHomeTabsKey,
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
  return $r('sys.symbol.dot_radiowaves_left_and_right');
}

/**
 * 首页顶部频道标签编辑单行组件（独立 @Component 规避多参 @Builder 按值拷贝不刷新坑）：
 * - 左侧品牌色 VividSpinIcon + 频道标题 + 位次/常驻/已隐藏徽标 + 描述；
 * - 右侧提供 30x30vp 左移/右移圆形箭头钮（全部已启用标签含「推荐」均可调整顺序）与幂等 SettingsSwitch；
 * - 「推荐」常驻保护不可关闭，点击禁用态提示保留说明，其余 4 个频道支持自由开关增删。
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
 * 首页顶部频道标签自定义半模态（复用至「首页与推荐」「外观设置 → 顶栏与底栏」「导航栏自定义」）：
 * - 顶部实时预览胶囊直观呈现从左到右排列结果与数量（1~5 项）；
 * - 列表内可实时开关除「推荐」外的 4 个频道，并对所有已启用频道自由调整左右顺序；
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
    const nextTabs: HomeTabId[] = toggleHomeTab(this.tabs, tabId, enable);
    this.commitTabs(nextTabs, enable ? null : tabId);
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

  build() {
    Scroll() {
      Column({ space: 12 }) {
        // 顶部标题与一键恢复默认
        Row({ space: 8 }) {
          Column({ space: 2 }) {
            Text('首页顶部频道标签')
              .fontSize(Tokens.fsTitle)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
            Text('「推荐」常驻必留，可增删其余频道（1~5 项）并调整左右顺序')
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

        // 实时首页顶栏效果预览卡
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
            Row({ space: 2 }) {
              ForEach(this.tabs, (tabId: HomeTabId) => {
                Text(homeTabLabel(tabId))
                  .fontSize(12)
                  .maxFontScale(1.15)
                  .maxLines(1)
                  .fontWeight(this.previewHighlightedId() === tabId ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.previewHighlightedId() === tabId ? this.pal.accentInk : this.pal.fg)
                  .padding({ left: 11, right: 11, top: 6, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.previewHighlightedId() === tabId ? this.pal.accent : Color.Transparent)
              }, (tabId: HomeTabId) => 'ht_prev_' + tabId)
            }
            .padding(3.5)
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
            .border(Mat.cardBorder(this.hdsOn, this.pal))
            .alignItems(VerticalAlign.Center)

            Blank()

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
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        .id('home_tabs_sheet_preview')
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(Tokens.rLg)
        .backgroundColor(this.pal.surface2)

        // 5 个频道的开关与排序列表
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

        Text('当前启动默认频道：「' + homeTabLabel(this.defaultTabId) + '」（可在「外观设置 → 顶栏与底栏 → 首页默认频道」调整）')
          .fontSize(11)
          .fontColor(this.pal.dim2)
          .lineHeight(16)
          .width('100%')
          .padding({ left: 4, right: 4 })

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
      .padding({
        left: 16,
        right: 16,
        top: 10,
        bottom: Math.max(20, this.bottomInset + 12)
      })
    }
    .width('100%')
    .constraintSize({ maxHeight: Math.max(300, Math.min(640, Math.round(this.winHeightVp * 0.8))) })
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
  }
}
