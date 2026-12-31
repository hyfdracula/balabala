import { columnsTemplateOf, resolvePagePad } from '../../common/Adaptive';
import { FloatingBarSpec, ShellBottomSpacer } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { setDockHidden, setShellTabScrolled, setTopBarHidden, TopBarScrollTracker } from '../shell/ShellTopBar';
import {
  DEFAULT_HOME_TABS_KEY,
  HOME_TAB_ZONE,
  HOME_TABS_MAX_COUNT,
  HomeTabId,
  OFFICIAL_ZONE_CATALOG,
  OfficialZoneEntry,
  homeTabLabel,
  parseHomeTabsKey,
  resolveEffectiveHomeTab,
  toggleHomeTab
} from './HomeTabsConfig';
import { HomeTabsCustomSheet, homeTabIcon } from './HomeTabsCustomSheet';
import {
  DEFAULT_HOME_ZONE_PINNED_KEY,
  HOME_ZONE_PINNED_MAX_COUNT,
  ZONE_FEATURED_TILES,
  ZONE_PGC_TILES,
  ZoneFeaturedTileSpec,
  ZonePgcTileSpec,
  parseHomeZonePinnedKey,
  resolveZoneDirEditMode,
  toggleHomeZonePinned
} from './HomeZonePinConfig';
import { HomeZonePinnedSheet } from './HomeZonePinnedSheet';

const EDIT_MODE_NONE: string = 'none';
const EDIT_MODE_ZONE_PIN: string = 'zone_pin';
const EDIT_MODE_TOP_BAR: string = 'top_bar';

@Component
struct ZoneGridTile {
  @Prop tabId: HomeTabId = '';
  @Prop label: string = '';
  @Prop pinnedToTopBar: boolean = false;
  @Prop pinnedToZone: boolean = false;
  @Prop inPinnedSection: boolean = false;
  @Prop editMode: string = EDIT_MODE_NONE;
  @Prop tileTestId: string = '';
  onTap: () => void = () => {};
  onLongPressPin: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  private lastLongPressAt: number = 0;

  private isAccentActive(): boolean {
    if (this.editMode === EDIT_MODE_TOP_BAR) {
      return this.pinnedToTopBar;
    }
    if (this.editMode === EDIT_MODE_ZONE_PIN) {
      return this.inPinnedSection || this.pinnedToZone;
    }
    return this.pinnedToTopBar;
  }

  build() {
    Column({ space: 6 }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(homeTabIcon(this.tabId))
            .fontSize(22)
            .maxFontScale(1.15)
            .fontColor([this.isAccentActive() ? this.pal.accent : this.pal.fg])
        }
        .width(44)
        .height(44)
        .borderRadius(14)
        .backgroundColor(this.isAccentActive() ? this.pal.accentSoft : this.pal.surface2)
        .border({
          width: this.isAccentActive() ? 1 : 0.5,
          color: this.isAccentActive() ? this.pal.accent : this.pal.line
        })

        if (this.editMode === EDIT_MODE_TOP_BAR) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph(this.pinnedToTopBar ? $r('sys.symbol.checkmark') : $r('sys.symbol.plus'))
              .fontSize(9.5)
              .fontColor([this.pinnedToTopBar ? this.pal.accentInk : this.pal.fg])
          }
          .width(16)
          .height(16)
          .borderRadius(8)
          .backgroundColor(this.pinnedToTopBar ? this.pal.accent : this.pal.surface3)
          .offset({ x: 3, y: -3 })
        } else if (this.editMode === EDIT_MODE_ZONE_PIN) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph(this.inPinnedSection
              ? $r('sys.symbol.xmark')
              : (this.pinnedToZone ? $r('sys.symbol.checkmark') : $r('sys.symbol.plus')))
              .fontSize(9.5)
              .fontColor([this.inPinnedSection
                ? this.pal.fg
                : (this.pinnedToZone ? this.pal.accentInk : this.pal.fg)])
          }
          .width(16)
          .height(16)
          .borderRadius(8)
          .backgroundColor(this.inPinnedSection
            ? this.pal.surface3
            : (this.pinnedToZone ? this.pal.accent : this.pal.surface3))
          .border({ width: this.inPinnedSection ? 0.5 : 0, color: this.pal.line })
          .offset({ x: 3, y: -3 })
        } else if (!this.inPinnedSection && this.pinnedToZone) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.star_fill'))
              .fontSize(8.5)
              .fontColor([this.pal.accent])
          }
          .width(15)
          .height(15)
          .borderRadius(7.5)
          .backgroundColor(this.pal.accentSoft)
          .border({ width: 0.5, color: this.pal.accent })
          .offset({ x: 3, y: -3 })
        } else if (this.pinnedToTopBar) {
          Row()
            .width(7)
            .height(7)
            .borderRadius(3.5)
            .backgroundColor(this.pal.accent)
            .offset({ x: 1, y: -1 })
        }
      }
      .width(44)
      .height(44)

      Text(this.label)
        .fontSize(12)
        .maxFontScale(1.15)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .fontWeight(this.isAccentActive() ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.isAccentActive() ? this.pal.accent : this.pal.fg)
        .textAlign(TextAlign.Center)
    }
    .id(this.tileTestId)
    .width('100%')
    .padding({ top: 10, bottom: 10, left: 4, right: 4 })
    .alignItems(HorizontalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.93 })
    .gesture(
      LongPressGesture({ repeat: false, duration: 420 })
        .onAction(() => {
          if (this.editMode === EDIT_MODE_NONE) {
            this.lastLongPressAt = Date.now();
            this.onLongPressPin();
          }
        })
    )
    .onClick(() => {
      if ((Date.now() - this.lastLongPressAt) < 550) {
        return;
      }
      this.onTap();
    })
  }
}

@Component
struct ZoneFeaturedCard {
  @Prop tabId: HomeTabId = '';
  @Prop label: string = '';
  @Prop subtitle: string = '';
  @Prop pinnedToTopBar: boolean = false;
  @Prop pinnedToZone: boolean = false;
  @Prop editMode: string = EDIT_MODE_NONE;
  @Prop cardTestId: string = '';
  onTap: () => void = () => {};
  onLongPressPin: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  private lastLongPressAt: number = 0;

  private isAccentActive(): boolean {
    if (this.editMode === EDIT_MODE_TOP_BAR) {
      return this.pinnedToTopBar;
    }
    if (this.editMode === EDIT_MODE_ZONE_PIN) {
      return this.pinnedToZone;
    }
    return this.pinnedToTopBar;
  }

  build() {
    Row({ space: 10 }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(homeTabIcon(this.tabId))
            .fontSize(20)
            .maxFontScale(1.15)
            .fontColor([this.isAccentActive() ? this.pal.accent : this.pal.fg])
        }
        .width(40)
        .height(40)
        .borderRadius(12)
        .backgroundColor(this.isAccentActive() ? this.pal.accentSoft : this.pal.surface3)
        .border({
          width: this.isAccentActive() ? 1 : 0.5,
          color: this.isAccentActive() ? this.pal.accent : this.pal.line
        })

        if (this.editMode === EDIT_MODE_TOP_BAR) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph(this.pinnedToTopBar ? $r('sys.symbol.checkmark') : $r('sys.symbol.plus'))
              .fontSize(9)
              .fontColor([this.pinnedToTopBar ? this.pal.accentInk : this.pal.fg])
          }
          .width(15)
          .height(15)
          .borderRadius(7.5)
          .backgroundColor(this.pinnedToTopBar ? this.pal.accent : this.pal.surface3)
          .offset({ x: 3, y: -3 })
        } else if (this.editMode === EDIT_MODE_ZONE_PIN) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph(this.pinnedToZone ? $r('sys.symbol.checkmark') : $r('sys.symbol.plus'))
              .fontSize(9)
              .fontColor([this.pinnedToZone ? this.pal.accentInk : this.pal.fg])
          }
          .width(15)
          .height(15)
          .borderRadius(7.5)
          .backgroundColor(this.pinnedToZone ? this.pal.accent : this.pal.surface3)
          .offset({ x: 3, y: -3 })
        } else if (this.pinnedToZone) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.star_fill'))
              .fontSize(8)
              .fontColor([this.pal.accent])
          }
          .width(14)
          .height(14)
          .borderRadius(7)
          .backgroundColor(this.pal.accentSoft)
          .border({ width: 0.5, color: this.pal.accent })
          .offset({ x: 3, y: -3 })
        } else if (this.pinnedToTopBar) {
          Row()
            .width(7)
            .height(7)
            .borderRadius(3.5)
            .backgroundColor(this.pal.accent)
            .offset({ x: 1, y: -1 })
        }
      }
      .width(40)
      .height(40)
      .flexShrink(0)

      Column({ space: 2 }) {
        Text(this.label)
          .fontSize(13.5)
          .maxFontScale(1.15)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.isAccentActive() ? this.pal.accent : this.pal.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.subtitle)
          .fontSize(11)
          .maxFontScale(1.15)
          .fontColor(this.pal.dim2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .alignItems(HorizontalAlign.Start)

      if (this.editMode === EDIT_MODE_NONE) {
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(12)
          .maxFontScale(1.1)
          .fontColor([this.pal.dim2])
          .flexShrink(0)
      }
    }
    .id(this.cardTestId)
    .layoutWeight(1)
    .constraintSize({ minWidth: 0 })
    .padding({ left: 10, right: 10, top: 10, bottom: 10 })
    .borderRadius(Tokens.rMd)
    .backgroundColor(this.isAccentActive() ? this.pal.accentSoft : this.pal.surface2)
    .border({
      width: this.isAccentActive() ? 1 : 0.5,
      color: this.isAccentActive() ? this.pal.accent : this.pal.line
    })
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    .gesture(
      LongPressGesture({ repeat: false, duration: 420 })
        .onAction(() => {
          if (this.editMode === EDIT_MODE_NONE) {
            this.lastLongPressAt = Date.now();
            this.onLongPressPin();
          }
        })
    )
    .onClick(() => {
      if ((Date.now() - this.lastLongPressAt) < 550) {
        return;
      }
      this.onTap();
    })
  }
}

/**
 * 首页「分区」频道总览广场（对齐 B 站官方分区页结构与鸿蒙原生视觉）：
 * - 最上方新增「常用」置顶栏目，支持将热门 / 排行 / 番剧影视 / 31 个官方分区一键置顶并自定义排序，同步提升分区二级条前排顺序；
 * - 「热门与排行」提供双等宽横卡入口，顶栏已启用时切顶栏频道，顶栏已隐藏时自动在分区内无缝承接并支持子分类切换；
 * - 「首页顶部标签」卡片保留快捷加减与排序管理弹窗入口，与「管理常用」编辑态互斥不打架；
 * - 「番剧与影视」与「全部分区」完整呈现官方正片与 31 个新版视频分区，滚动共享 `TopBarScrollTracker` 联动顶底栏自动隐藏。
 */
@Component
export struct HomeZoneDirectoryView {
  @Prop @Watch('onZoneDirLifecycleChange') isActive: boolean = false;
  onSelectVideoZone: (tid: number) => void = () => {};
  onSelectPgcSeason: (seasonType: number) => void = () => {};
  onSelectZoneEntry: (tabId: HomeTabId) => void = () => {};
  onBindScrollToTop: (fn: () => void) => void = () => {};

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('shellTab') @Watch('onZoneDirLifecycleChange') shellTab: number = 0;
  @StorageLink('topBarAutoHide') topBarAutoHide: boolean = false;
  @StorageLink('dockAutoHide') dockAutoHide: boolean = false;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.HOME_BG_MODE) homeBgMode: string = 'off';
  @StorageLink(StorageKeys.HOME_TABS_KEY) homeTabsKey: string = DEFAULT_HOME_TABS_KEY;
  @StorageLink(StorageKeys.HOME_ZONE_PINNED_KEY) homeZonePinnedKey: string = DEFAULT_HOME_ZONE_PINNED_KEY;

  @State private editMode: string = EDIT_MODE_NONE;
  @State private customSheetOpen: boolean = false;
  @State private pinnedSheetOpen: boolean = false;

  private scroller: Scroller = new Scroller();
  private readonly topBarTracker: TopBarScrollTracker = new TopBarScrollTracker();
  private lastScrolled: boolean = false;
  private scrollViewportH: number = 0;
  private scrollContentH: number = 0;

  /**
   * 离开分区总览（切顶栏频道或底部 Tab）时收口编辑态与弹窗，重新进入默认浏览态；
   * 防止组件在首页 Swiper 保活时把上次未点击「完成编辑」的状态带回下一次入口。
   */
  private onZoneDirLifecycleChange(): void {
    const keepEdit: boolean = resolveZoneDirEditMode(
      this.editMode !== EDIT_MODE_NONE,
      this.isActive,
      this.shellTab
    );
    if (keepEdit) {
      return;
    }
    this.editMode = EDIT_MODE_NONE;
    this.customSheetOpen = false;
    this.pinnedSheetOpen = false;
  }

  aboutToAppear(): void {
    this.onBindScrollToTop(() => {
      this.topBarTracker.reset(0);
      setTopBarHidden(false);
      setDockHidden(false);
      try {
        this.scroller.scrollEdge(Edge.Top);
      } catch (_e) {
      }
      this.lastScrolled = false;
      setShellTabScrolled('0:' + HOME_TAB_ZONE, false);
    });
    if (this.isActive) {
      this.topBarTracker.reset(0);
      setShellTabScrolled('0:' + HOME_TAB_ZONE, false);
    }
  }

  private enabledTabs(): HomeTabId[] {
    return parseHomeTabsKey(this.homeTabsKey);
  }

  private pinnedZones(): HomeTabId[] {
    return parseHomeZonePinnedKey(this.homeZonePinnedKey);
  }

  private isTopBarEditMode(): boolean {
    return this.editMode === EDIT_MODE_TOP_BAR;
  }

  private isZonePinEditMode(): boolean {
    return this.editMode === EDIT_MODE_ZONE_PIN;
  }

  private zoneGridCols(): number {
    if (this.winWidthVp >= 840) {
      return 6;
    }
    if (this.winWidthVp >= 600) {
      return 5;
    }
    return 4;
  }

  private togglePinToTopBar(tabId: HomeTabId): void {
    const cur: HomeTabId[] = this.enabledTabs();
    const isEnabled: boolean = cur.indexOf(tabId) >= 0;
    if (!isEnabled && cur.length >= HOME_TABS_MAX_COUNT) {
      Haptics.soft();
      Toast.info('首页顶部标签最多启用 ' + String(HOME_TABS_MAX_COUNT) + ' 项，请先移出部分标签');
      return;
    }
    Haptics.tick();
    const nextTabs: HomeTabId[] = toggleHomeTab(cur, tabId, !isEnabled);
    const cfg: AppSettings = PrefsStore.settings();
    cfg.homeTabs = nextTabs;
    cfg.defaultHomeTab = resolveEffectiveHomeTab(cfg.defaultHomeTab, nextTabs);
    PrefsStore.saveSettings(cfg);
    Toast.info((isEnabled ? '已从首页顶栏移出「' : '已添加到首页顶栏：「') + homeTabLabel(tabId) + '」');
  }

  private togglePinToZone(tabId: HomeTabId): void {
    const cur: HomeTabId[] = this.pinnedZones();
    const isPinned: boolean = cur.indexOf(tabId) >= 0;
    if (!isPinned && cur.length >= HOME_ZONE_PINNED_MAX_COUNT) {
      Haptics.soft();
      Toast.info('常用栏目最多置顶 ' + String(HOME_ZONE_PINNED_MAX_COUNT) + ' 项，请先移出部分分区');
      return;
    }
    Haptics.tick();
    const nextPinned: HomeTabId[] = toggleHomeZonePinned(cur, tabId, !isPinned);
    const cfg: AppSettings = PrefsStore.settings();
    cfg.homeZonePinned = nextPinned;
    PrefsStore.saveSettings(cfg);
    Toast.info((isPinned ? '已从常用栏目移出「' : '已置顶到常用栏目：「') + homeTabLabel(tabId) + '」');
  }

  private handleEntryTap(tabId: HomeTabId, fallbackVideoTid: number = 0, fallbackPgcSeason: number = 0): void {
    if (this.isTopBarEditMode()) {
      this.togglePinToTopBar(tabId);
      return;
    }
    if (this.isZonePinEditMode()) {
      this.togglePinToZone(tabId);
      return;
    }
    Haptics.tap();
    setTopBarHidden(false);
    setDockHidden(false);
    if (fallbackVideoTid > 0) {
      this.onSelectVideoZone(fallbackVideoTid);
      return;
    }
    if (fallbackPgcSeason > 0) {
      this.onSelectPgcSeason(fallbackPgcSeason);
      return;
    }
    this.onSelectZoneEntry(tabId);
  }

  private sectionHint(defaultHint: string): string {
    if (this.isZonePinEditMode()) {
      return '点按置顶/移出常用';
    }
    if (this.isTopBarEditMode()) {
      return '点按加入/移出顶栏';
    }
    return defaultHint;
  }

  @Builder
  customSheetContent() {
    HomeTabsCustomSheet({
      bottomInset: this.bottomInset,
      winHeightVp: this.winHeightVp,
      onClose: () => {
        this.customSheetOpen = false;
      }
    })
  }

  @Builder
  pinnedSheetContent() {
    HomeZonePinnedSheet({
      bottomInset: this.bottomInset,
      winHeightVp: this.winHeightVp,
      onClose: () => {
        this.pinnedSheetOpen = false;
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Scroll(this.scroller) {
        Column({ space: 12 }) {
          Blank().height(FloatingBarSpec.contentTopPad(this.topInset, true))

          // 1. 「常用」置顶栏目（固定在分区页最上方，一键直达高频分区与榜单）
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              Column({ space: 2 }) {
                Text('常用')
                  .fontSize(Tokens.fsBody)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.pal.fg)
                Text(this.isZonePinEditMode()
                  ? '点下方置顶，点此移出'
                  : (this.pinnedZones().length > 0
                    ? ('已置顶 ' + String(this.pinnedZones().length) + ' / ' + String(HOME_ZONE_PINNED_MAX_COUNT) + ' 项')
                    : '置顶常看分区与榜单'))
                  .fontSize(11.5)
                  .fontColor(this.isZonePinEditMode() ? this.pal.accent : this.pal.dim2)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Text(this.isZonePinEditMode() ? '完成编辑' : (this.pinnedZones().length > 0 ? '快捷增删' : '添加常用'))
                .id('home_zone_pin_edit_btn')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.isZonePinEditMode() ? this.pal.accentInk : this.pal.accent)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.isZonePinEditMode() ? this.pal.accent : this.pal.accentSoft)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  this.editMode = this.isZonePinEditMode() ? EDIT_MODE_NONE : EDIT_MODE_ZONE_PIN;
                })

              if (this.pinnedZones().length > 0) {
                Text('排序管理')
                  .id('home_zone_pin_sheet_btn')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.fg)
                  .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    Haptics.tap();
                    this.editMode = EDIT_MODE_NONE;
                    this.pinnedSheetOpen = true;
                  })
              }
            }
            .width('100%')
            .padding({ left: 4, right: 4 })
            .alignItems(VerticalAlign.Center)

            if (this.pinnedZones().length > 0) {
              Grid() {
                ForEach(this.pinnedZones(), (tabId: HomeTabId) => {
                  GridItem() {
                    ZoneGridTile({
                      tabId: tabId,
                      label: homeTabLabel(tabId),
                      pinnedToTopBar: this.enabledTabs().indexOf(tabId) >= 0,
                      pinnedToZone: true,
                      inPinnedSection: true,
                      editMode: this.editMode,
                      tileTestId: 'home_zone_pinned_tile_' + tabId,
                      onTap: () => {
                        this.handleEntryTap(tabId);
                      },
                      onLongPressPin: () => {
                        this.togglePinToZone(tabId);
                      }
                    })
                  }
                  .align(Alignment.TopStart)
                }, (tabId: HomeTabId) => 'hz_pin_' + tabId)
              }
              .columnsTemplate(columnsTemplateOf(this.zoneGridCols()))
              .columnsGap(0)
              .rowsGap(0)
              .enableScrollInteraction(false)
              .scrollBar(BarState.Off)
              .clip(false)
              .width('100%')
            } else {
              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.star'))
                  .fontSize(15)
                  .fontColor([this.pal.accent])
                  .flexShrink(0)
                Text('点「添加常用」或长按下方热门、排行与分区，即可置顶到此处')
                  .fontSize(12)
                  .fontColor(this.pal.dim)
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
              }
              .id('home_zone_pinned_empty_hint')
              .width('100%')
              .padding({ left: 10, right: 10, top: 10, bottom: 10 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(this.pal.surface2)
              .alignItems(VerticalAlign.Center)
            }
          }
          .id('home_zone_pinned_section')
          .width('100%')
          .padding({ left: 10, right: 10, top: 12, bottom: this.pinnedZones().length > 0 ? 6 : 10 })
          .borderRadius(Tokens.rLg)
          .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
          .border(Mat.cardBorder(this.hdsOn, this.pal))

          // 2. 「热门与排行」精选榜单入口（双等宽横卡，顶栏隐藏时亦可在分区内无缝直达）
          Column({ space: 8 }) {
            Row() {
              Text('热门与排行')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.fg)
              Blank()
              Text(this.sectionHint('综合热门与全站榜单'))
                .fontSize(11)
                .fontColor(this.editMode !== EDIT_MODE_NONE ? this.pal.accent : this.pal.dim2)
            }
            .width('100%')
            .padding({ left: 4, right: 4 })

            Row({ space: 10 }) {
              ForEach(ZONE_FEATURED_TILES, (spec: ZoneFeaturedTileSpec) => {
                ZoneFeaturedCard({
                  tabId: spec.id,
                  label: spec.label,
                  subtitle: spec.subtitle,
                  pinnedToTopBar: this.enabledTabs().indexOf(spec.id) >= 0,
                  pinnedToZone: this.pinnedZones().indexOf(spec.id) >= 0,
                  editMode: this.editMode,
                  cardTestId: 'home_zone_featured_' + spec.id,
                  onTap: () => {
                    this.handleEntryTap(spec.id);
                  },
                  onLongPressPin: () => {
                    this.togglePinToZone(spec.id);
                  }
                })
              }, (spec: ZoneFeaturedTileSpec) => 'hz_feat_' + spec.id)
            }
            .width('100%')
          }
          .id('home_zone_featured_section')
          .width('100%')
          .padding({ left: 10, right: 10, top: 12, bottom: 10 })
          .borderRadius(Tokens.rLg)
          .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
          .border(Mat.cardBorder(this.hdsOn, this.pal))

          // 3. 首页顶部标签快捷访问 / 自定义卡片
          Column({ space: 10 }) {
            Row({ space: 8 }) {
              Column({ space: 2 }) {
                Text('首页顶部标签')
                  .fontSize(Tokens.fsBody)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.pal.fg)
                Text(this.isTopBarEditMode()
                  ? '点按任意分区或榜单即可加入/移出顶栏'
                  : '已启用 ' + String(this.enabledTabs().length) + ' / ' + String(HOME_TABS_MAX_COUNT) + ' 项')
                  .fontSize(11.5)
                  .fontColor(this.isTopBarEditMode() ? this.pal.accent : this.pal.dim2)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Text(this.isTopBarEditMode() ? '完成加减' : '快捷加减')
                .id('home_zone_quick_pin_btn')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.isTopBarEditMode() ? this.pal.accentInk : this.pal.accent)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.isTopBarEditMode() ? this.pal.accent : this.pal.accentSoft)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  this.editMode = this.isTopBarEditMode() ? EDIT_MODE_NONE : EDIT_MODE_TOP_BAR;
                })

              Text('排序管理')
                .id('home_zone_open_custom_btn')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tap();
                  this.editMode = EDIT_MODE_NONE;
                  this.customSheetOpen = true;
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              ForEach(this.enabledTabs(), (tabId: HomeTabId) => {
                Text(homeTabLabel(tabId))
                  .fontSize(11.5)
                  .maxFontScale(1.15)
                  .fontColor(tabId === HOME_TAB_ZONE ? this.pal.accent : this.pal.fg)
                  .fontWeight(tabId === HOME_TAB_ZONE ? FontWeight.Medium : FontWeight.Normal)
                  .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
                  .margin({ right: 6, bottom: 6 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(tabId === HOME_TAB_ZONE ? this.pal.accentSoft : this.pal.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    if (tabId !== HOME_TAB_ZONE) {
                      Haptics.tick();
                      AppStorage.setOrCreate('homeActiveTab', tabId);
                    }
                  })
              }, (tabId: HomeTabId) => 'hz_cur_tab_' + tabId)
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 12, bottom: 8 })
          .borderRadius(Tokens.rLg)
          .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
          .border(Mat.cardBorder(this.hdsOn, this.pal))

          // 4. 番剧与影视官方分区
          Column({ space: 6 }) {
            Row() {
              Text('番剧与影视')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.fg)
              Blank()
              Text(this.sectionHint('官方正片索引'))
                .fontSize(11)
                .fontColor(this.editMode !== EDIT_MODE_NONE ? this.pal.accent : this.pal.dim2)
            }
            .width('100%')
            .padding({ left: 4, right: 4 })

            Grid() {
              ForEach(ZONE_PGC_TILES, (spec: ZonePgcTileSpec) => {
                GridItem() {
                  ZoneGridTile({
                    tabId: spec.tabId,
                    label: spec.label,
                    pinnedToTopBar: this.enabledTabs().indexOf(spec.tabId) >= 0,
                    pinnedToZone: this.pinnedZones().indexOf(spec.tabId) >= 0,
                    inPinnedSection: false,
                    editMode: this.editMode,
                    tileTestId: 'home_zone_pgc_tile_' + String(spec.seasonType),
                    onTap: () => {
                      this.handleEntryTap(spec.tabId, 0, spec.seasonType);
                    },
                    onLongPressPin: () => {
                      this.togglePinToZone(spec.tabId);
                    }
                  })
                }
                .align(Alignment.TopStart)
              }, (spec: ZonePgcTileSpec) => 'hz_pgc_' + String(spec.seasonType))
            }
            .columnsTemplate(columnsTemplateOf(this.zoneGridCols()))
            .columnsGap(0)
            .rowsGap(0)
            .enableScrollInteraction(false)
            .scrollBar(BarState.Off)
            .clip(false)
            .width('100%')
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 12, bottom: 6 })
          .borderRadius(Tokens.rLg)
          .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
          .border(Mat.cardBorder(this.hdsOn, this.pal))

          // 5. 官方全部内容分区（31 个官方新版主分区）
          Column({ space: 6 }) {
            Row() {
              Text('全部分区')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.fg)
              Blank()
              Text(this.sectionHint('共 ' + String(OFFICIAL_ZONE_CATALOG.length) + ' 个官方分区'))
                .fontSize(11)
                .fontColor(this.editMode !== EDIT_MODE_NONE ? this.pal.accent : this.pal.dim2)
            }
            .width('100%')
            .padding({ left: 4, right: 4 })

            Grid() {
              ForEach(OFFICIAL_ZONE_CATALOG, (entry: OfficialZoneEntry) => {
                GridItem() {
                  ZoneGridTile({
                    tabId: entry.id,
                    label: entry.label,
                    pinnedToTopBar: this.enabledTabs().indexOf(entry.id) >= 0,
                    pinnedToZone: this.pinnedZones().indexOf(entry.id) >= 0,
                    inPinnedSection: false,
                    editMode: this.editMode,
                    tileTestId: 'home_zone_tile_' + String(entry.tid),
                    onTap: () => {
                      this.handleEntryTap(entry.id, entry.tid, 0);
                    },
                    onLongPressPin: () => {
                      this.togglePinToZone(entry.id);
                    }
                  })
                }
                .align(Alignment.TopStart)
              }, (entry: OfficialZoneEntry) => 'hz_vid_' + String(entry.tid))
            }
            .columnsTemplate(columnsTemplateOf(this.zoneGridCols()))
            .columnsGap(0)
            .rowsGap(0)
            .enableScrollInteraction(false)
            .scrollBar(BarState.Off)
            .clip(false)
            .width('100%')
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 12, bottom: 8 })
          .borderRadius(Tokens.rLg)
          .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
          .border(Mat.cardBorder(this.hdsOn, this.pal))

          // 留足底部悬浮导航、手势安全区与迷你音频播控避让高度，确保末行分区完整露在底栏上方
          ShellBottomSpacer({ baseExtraVp: 20, winWidthVp: this.winWidthVp })
        }
        .width('100%')
        .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
        .onSizeChange((_oldS: SizeOptions, newS: SizeOptions) => {
          const ch: number = Number(newS.height ?? 0);
          if (Number.isFinite(ch) && ch > 0) {
            this.scrollContentH = ch;
          }
        })
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .onSizeChange((_oldS: SizeOptions, newS: SizeOptions) => {
        const vh: number = Number(newS.height ?? 0);
        if (Number.isFinite(vh) && vh > 0) {
          this.scrollViewportH = vh;
        }
      })
      .onDidScroll((_xOffset: number, _yOffset: number, scrollState: ScrollState) => {
        let y: number = 0;
        try {
          const off = this.scroller.currentOffset();
          if (off !== undefined && off !== null && Number.isFinite(off.yOffset)) {
            y = off.yOffset;
          }
        } catch (_e) {
        }
        const isSc: boolean = y > 12;
        if (isSc !== this.lastScrolled) {
          this.lastScrolled = isSc;
          setShellTabScrolled('0:' + HOME_TAB_ZONE, isSc);
        }
        if (this.isActive && this.shellTab === 0 && (this.topBarAutoHide || this.dockAutoHide)) {
          const act: number = this.topBarTracker.onScroll(y, this.scrollViewportH, this.scrollContentH, scrollState);
          if (act > 0) {
            if (this.topBarAutoHide) {
              setTopBarHidden(true);
            }
            if (this.dockAutoHide) {
              setDockHidden(true);
            }
          } else if (act < 0) {
            if (this.topBarAutoHide) {
              setTopBarHidden(false);
            }
            if (this.dockAutoHide) {
              setDockHidden(false);
            }
          }
        }
      })

      // 独立 0x0 锚点 1：顶栏自定义半模态
      Row()
        .width(0)
        .height(0)
        .bindSheet($$this.customSheetOpen, this.customSheetContent(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
          this.customSheetOpen = false;
        }))

      // 独立 0x0 锚点 2：常用分区置顶排序管理半模态
      Row()
        .width(0)
        .height(0)
        .bindSheet($$this.pinnedSheetOpen, this.pinnedSheetContent(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
          this.pinnedSheetOpen = false;
        }))
    }
    .id('home_zone_directory_root')
    .width('100%')
    .height('100%')
    .backgroundColor(this.homeBgMode !== 'off' ? Color.Transparent : Tokens.bg)
  }
}
