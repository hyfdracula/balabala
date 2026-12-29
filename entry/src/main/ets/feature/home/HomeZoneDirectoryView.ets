import { resolvePagePad } from '../../common/Adaptive';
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
  HOME_TAB_BANGUMI,
  HOME_TAB_ZONE,
  HOME_TABS_MAX_COUNT,
  HomeTabId,
  OFFICIAL_ZONE_CATALOG,
  OfficialZoneEntry,
  homeTabLabel,
  makePgcTabId,
  parseHomeTabsKey,
  resolveEffectiveHomeTab,
  toggleHomeTab
} from './HomeTabsConfig';
import { HomeTabsCustomSheet, homeTabIcon } from './HomeTabsCustomSheet';

interface ZonePgcTileSpec {
  seasonType: number;
  tabId: HomeTabId;
  label: string;
}

const ZONE_PGC_TILES: ZonePgcTileSpec[] = [
  { seasonType: 1, tabId: HOME_TAB_BANGUMI, label: '番剧' },
  { seasonType: 4, tabId: makePgcTabId(4), label: '国创' },
  { seasonType: 3, tabId: makePgcTabId(3), label: '纪录片' },
  { seasonType: 2, tabId: makePgcTabId(2), label: '电影' },
  { seasonType: 5, tabId: makePgcTabId(5), label: '电视剧' },
  { seasonType: 7, tabId: makePgcTabId(7), label: '综艺' }
];

@Component
struct ZoneGridTile {
  @Prop tabId: HomeTabId = '';
  @Prop label: string = '';
  @Prop pinnedToTopBar: boolean = false;
  @Prop quickPinMode: boolean = false;
  @Prop tileWidthPct: string = '25%';
  @Prop tileTestId: string = '';
  onTap: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  build() {
    Column({ space: 6 }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(homeTabIcon(this.tabId))
            .fontSize(22)
            .maxFontScale(1.15)
            .fontColor([this.pinnedToTopBar ? this.pal.accent : this.pal.fg])
        }
        .width(44)
        .height(44)
        .borderRadius(14)
        .backgroundColor(this.pinnedToTopBar ? this.pal.accentSoft : this.pal.surface2)
        .border({
          width: this.pinnedToTopBar ? 1 : 0.5,
          color: this.pinnedToTopBar ? this.pal.accent : this.pal.line
        })

        if (this.quickPinMode) {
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
        .fontWeight(this.pinnedToTopBar ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.pinnedToTopBar ? this.pal.accent : this.pal.fg)
        .textAlign(TextAlign.Center)
    }
    .id(this.tileTestId)
    .width(this.tileWidthPct)
    .padding({ top: 10, bottom: 10, left: 4, right: 4 })
    .alignItems(HorizontalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.93 })
    .onClick(() => {
      this.onTap();
    })
  }
}

/**
 * 首页「分区」频道总览广场（对齐 B 站官方分区页结构与鸿蒙原生视觉）：
 * - 顶部卡片展示当前首页顶栏已启用标签，并提供「快捷加减」模式与「排序管理」弹窗直达入口；
 * - 「番剧与影视」提供 6 个官方 PGC 分类入口（番剧 / 国创 / 纪录片 / 电影 / 电视剧 / 综艺）；
 * - 「全部分区」完整呈现 31 个官方新版视频分区，普通态点按直达分区视频流，快捷加减态点按一键固定/移出首页顶栏；
 * - 滚动共享 `TopBarScrollTracker`，与首页各频道一致联动顶栏/底栏滚动自动隐藏。
 */
@Component
export struct HomeZoneDirectoryView {
  @Prop isActive: boolean = false;
  onSelectVideoZone: (tid: number) => void = () => {};
  onSelectPgcSeason: (seasonType: number) => void = () => {};
  onBindScrollToTop: (fn: () => void) => void = () => {};

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('shellTab') shellTab: number = 0;
  @StorageLink('topBarAutoHide') topBarAutoHide: boolean = false;
  @StorageLink('dockAutoHide') dockAutoHide: boolean = false;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.HOME_BG_MODE) homeBgMode: string = 'off';
  @StorageLink(StorageKeys.HOME_TABS_KEY) homeTabsKey: string = DEFAULT_HOME_TABS_KEY;

  @State private quickPinMode: boolean = false;
  @State private customSheetOpen: boolean = false;

  private scroller: Scroller = new Scroller();
  private readonly topBarTracker: TopBarScrollTracker = new TopBarScrollTracker();
  private lastScrolled: boolean = false;
  private scrollViewportH: number = 0;
  private scrollContentH: number = 0;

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

  private tileWidthPercent(): string {
    if (this.winWidthVp >= 840) {
      return '16.66%';
    }
    if (this.winWidthVp >= 600) {
      return '20%';
    }
    return '25%';
  }

  private togglePinTab(tabId: HomeTabId): void {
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

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Scroll(this.scroller) {
        Column({ space: 12 }) {
          Blank().height(FloatingBarSpec.contentTopPad(this.topInset, true))

          // 1. 顶部快捷访问 / 顶栏自定义卡片
          Column({ space: 10 }) {
            Row({ space: 8 }) {
              Column({ space: 2 }) {
                Text('首页顶部标签')
                  .fontSize(Tokens.fsBody)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.pal.fg)
                Text(this.quickPinMode
                  ? '点按下方分区即可加入/移出顶栏'
                  : '已启用 ' + String(this.enabledTabs().length) + ' / ' + String(HOME_TABS_MAX_COUNT) + ' 项')
                  .fontSize(11.5)
                  .fontColor(this.quickPinMode ? this.pal.accent : this.pal.dim2)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Text(this.quickPinMode ? '完成加减' : '快捷加减')
                .id('home_zone_quick_pin_btn')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.quickPinMode ? this.pal.accentInk : this.pal.accent)
                .padding({ left: 10, right: 10, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.quickPinMode ? this.pal.accent : this.pal.accentSoft)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  this.quickPinMode = !this.quickPinMode;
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

          // 2. 番剧与影视官方分区
          Column({ space: 6 }) {
            Row() {
              Text('番剧与影视')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.fg)
              Blank()
              Text(this.quickPinMode ? '点按固定到顶栏' : '官方正片索引')
                .fontSize(11)
                .fontColor(this.pal.dim2)
            }
            .width('100%')
            .padding({ left: 4, right: 4 })

            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              ForEach(ZONE_PGC_TILES, (spec: ZonePgcTileSpec) => {
                ZoneGridTile({
                  tabId: spec.tabId,
                  label: spec.label,
                  pinnedToTopBar: this.enabledTabs().indexOf(spec.tabId) >= 0,
                  quickPinMode: this.quickPinMode,
                  tileWidthPct: this.tileWidthPercent(),
                  tileTestId: 'home_zone_pgc_tile_' + String(spec.seasonType),
                  onTap: () => {
                    if (this.quickPinMode) {
                      this.togglePinTab(spec.tabId);
                    } else {
                      Haptics.tap();
                      setTopBarHidden(false);
                      setDockHidden(false);
                      this.onSelectPgcSeason(spec.seasonType);
                    }
                  }
                })
              }, (spec: ZonePgcTileSpec) => 'hz_pgc_' + String(spec.seasonType))
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 12, bottom: 6 })
          .borderRadius(Tokens.rLg)
          .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
          .border(Mat.cardBorder(this.hdsOn, this.pal))

          // 3. 官方全部内容分区（31 个官方新版主分区）
          Column({ space: 6 }) {
            Row() {
              Text('全部分区')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.fg)
              Blank()
              Text(this.quickPinMode ? '点按加入/移出顶栏' : '共 ' + String(OFFICIAL_ZONE_CATALOG.length) + ' 个官方分区')
                .fontSize(11)
                .fontColor(this.pal.dim2)
            }
            .width('100%')
            .padding({ left: 4, right: 4 })

            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              ForEach(OFFICIAL_ZONE_CATALOG, (entry: OfficialZoneEntry) => {
                ZoneGridTile({
                  tabId: entry.id,
                  label: entry.label,
                  pinnedToTopBar: this.enabledTabs().indexOf(entry.id) >= 0,
                  quickPinMode: this.quickPinMode,
                  tileWidthPct: this.tileWidthPercent(),
                  tileTestId: 'home_zone_tile_' + String(entry.tid),
                  onTap: () => {
                    if (this.quickPinMode) {
                      this.togglePinTab(entry.id);
                    } else {
                      Haptics.tap();
                      setTopBarHidden(false);
                      setDockHidden(false);
                      this.onSelectVideoZone(entry.tid);
                    }
                  }
                })
              }, (entry: OfficialZoneEntry) => 'hz_vid_' + String(entry.tid))
            }
            .width('100%')
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 12, bottom: 8 })
          .borderRadius(Tokens.rLg)
          .backgroundColor(Mat.cardBg(this.hdsOn, this.pal))
          .border(Mat.cardBorder(this.hdsOn, this.pal))

          ShellBottomSpacer({ baseExtraVp: 20, winWidthVp: this.winWidthVp })
        }
        .width('100%')
        .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
        .onAreaChange((_oldA: Area, newA: Area) => {
          const ch: number = Number(newA.height);
          if (Number.isFinite(ch) && ch > 0) {
            this.scrollContentH = ch;
          }
        })
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .onAreaChange((_oldA: Area, newA: Area) => {
        const vh: number = Number(newA.height);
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

      // 独立 0x0 锚点挂载顶栏自定义半模态
      Row()
        .width(0)
        .height(0)
        .bindSheet($$this.customSheetOpen, this.customSheetContent(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
          this.customSheetOpen = false;
        }))
    }
    .id('home_zone_directory_root')
    .width('100%')
    .height('100%')
    .backgroundColor(this.homeBgMode !== 'off' ? Color.Transparent : Tokens.bg)
  }
}
