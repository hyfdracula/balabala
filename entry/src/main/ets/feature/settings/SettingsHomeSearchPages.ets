import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import {
  countPlacedPrimaryTabs,
  isDockItemPlacedAnywhere,
  summarizeDockCustom
} from '../../common/DockConfig';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { HomeRcmdCache } from '../../core/storage/HomeRcmdCache';
import {
  ALL_MINE_MODULES,
  AppSettings,
  DEFAULT_MINE_MODULES,
  PrefsStore
} from '../../core/storage/PrefsStore';
import { makeSettingsAnchorParam } from './SettingsRegistry';
import {
  OptionSheetContent,
  PickOption,
  SettingsBannerCard,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsReorderToggleRow,
  SettingsToggleRow,
  settingsCardBorder
} from './SettingsWidgets';

const RCMD_SOURCE_OPTIONS: PickOption[] = [
  { id: 'web', label: 'Web 端推荐', desc: '网页端推荐流' },
  { id: 'app', label: 'App 端推荐', desc: '移动端推荐流，支持竖屏卡片' },
  { id: 'merge', label: '混合推荐', desc: '并发拉取双端推荐去重呈现' }
];

export function rcmdSourceShortLabel(cfg: AppSettings): string {
  const mode: string = cfg.rcmdSourceMode !== '' ? cfg.rcmdSourceMode : (cfg.useAppRcmd ? 'app' : 'web');
  if (mode === 'app') {
    return 'App 端';
  }
  if (mode === 'merge') {
    return 'App+Web 混合';
  }
  return 'Web 端';
}

export function summarizeHomeFeed(cfg: AppSettings): string {
  const parts: string[] = [rcmdSourceShortLabel(cfg)];
  if (cfg.guestRcmdMode) {
    parts.push('游客态');
  }
  if (cfg.listenEntryOn) {
    parts.push('独立听');
  }
  return parts.join(' · ');
}

export function summarizeSearchPrefs(cfg: AppSettings): string {
  const hidden: string[] = [];
  if (cfg.hideSearchDiscover) {
    hidden.push('关发现');
  }
  if (cfg.hideSearchHot) {
    hidden.push('关热搜');
  }
  if (hidden.length > 0) {
    return hidden.join(' · ');
  }
  return cfg.searchBtnDirect ? '直达搜索' : '默认';
}

export function summarizeMineDisplay(cfg: AppSettings, simpleMode: boolean): string {
  const modText: string = cfg.mineModules.length > 0
    ? ('已选 ' + cfg.mineModules.length + ' 模块')
    : '已隐藏全部模块';
  if (simpleMode) {
    return modText + ' · 简洁叠加';
  }
  return modText;
}

/**
 * 首页与推荐设置二级页：
 * 收敛原本平铺在一级设置页的首页推荐源、刷新策略、沉浸封面、Story 快捷入口与底部独立「听」音频入口。
 */
@Component
export struct SettingsHomeFeedPage {
  @Consume('stack') stack: NavPathStack;
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private rcmdSheetOpen: boolean = false;
  @State private highlightAnchor: string = '';

  private scroller: Scroller = new Scroller();
  private anchorYMap: Map<string, number> = new Map<string, number>();
  private anchorScrolled: boolean = false;
  private highlightTimer: number = -1;
  private lastRev: number = -1;

  aboutToAppear(): void {
    this.syncFromStore();
    if (this.anchorId !== '') {
      this.highlightAnchor = this.anchorId;
      this.scheduleHighlightClear();
    }
  }

  aboutToDisappear(): void {
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
      this.highlightTimer = -1;
    }
  }

  private syncFromStore(): void {
    this.cfg = PrefsStore.settings();
    this.lastRev = this.settingsRev;
  }

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    this.cfg = PrefsStore.settings();
  }

  private scheduleHighlightClear(): void {
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
    }
    this.highlightTimer = setTimeout(() => {
      this.highlightTimer = -1;
      this.highlightAnchor = '';
    }, 2400);
  }

  private recordAnchor(id: string, area: Area): void {
    const y: number = Number(area.position.y);
    if (Number.isFinite(y) && y >= 0) {
      this.anchorYMap.set(id, y);
      if (!this.anchorScrolled && this.anchorId === id) {
        this.anchorScrolled = true;
        const targetY: number = Math.max(0, y - FloatingBarSpec.contentTopPad(this.topInset, false) - 12);
        this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
      }
    }
  }

  @Builder
  rcmdSourceSheet() {
    OptionSheetContent({
      title: '首页推荐源',
      options: RCMD_SOURCE_OPTIONS,
      selectedId: this.cfg.rcmdSourceMode !== '' ? this.cfg.rcmdSourceMode : (this.cfg.useAppRcmd ? 'app' : 'web'),
      onPick: (id: string) => {
        this.save((c: AppSettings) => {
          c.rcmdSourceMode = id;
          c.useAppRcmd = id === 'app';
        });
        HomeRcmdCache.onContextChanged();
        this.rcmdSheetOpen = false;
        Toast.info('已切换为「' + rcmdSourceShortLabel(this.cfg) + '」，首页下拉刷新生效');
      }
    })
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '首页与推荐',
      topInset: this.topInset,
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll(this.scroller) {
          Column() {
            Column({ space: 10 }) {
              Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

              // 1. 推荐源与内容策略
              SettingsGroupTitle({ label: '推荐源与内容策略' })
              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.house'),
                  title: '首页推荐源',
                  subtitle: '支持 Web 端 / App 端 / App+Web 混合三态推荐',
                  valueText: rcmdSourceShortLabel(this.cfg),
                  showArrow: false,
                  onTap: () => { this.rcmdSheetOpen = true; }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.star_fill'),
                  title: '显示视频推荐理由标签',
                  subtitle: '关闭后隐藏卡片封面左上角「已关注/万赞」等推荐角标',
                  isOn: this.cfg.showRcmdReason,
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.showRcmdReason = v; });
                  }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.person_2'),
                  title: '游客推荐模式',
                  subtitle: '以未登录态拉取首页推荐，不污染个人推荐算法',
                  isOn: this.cfg.guestRcmdMode,
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.guestRcmdMode = v; });
                    HomeRcmdCache.onContextChanged();
                    Toast.info(v ? '已开启游客推荐，首页下拉刷新生效' : '已恢复登录态个性化推荐');
                  }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.magnifyingglass'),
                  title: '推荐参考搜索历史',
                  subtitle: '根据本机近期搜索词微调首页推荐排序权重',
                  isOn: this.cfg.rcmdUseSearchHistory,
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.rcmdUseSearchHistory = v; });
                  }
                })
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'rcmd'))
              .clip(true)
              .onAreaChange((_o: Area, n: Area) => { this.recordAnchor('rcmd', n); })

              // 2. 刷新与浏览行为
              SettingsGroupTitle({ label: '刷新与浏览行为' })
              Column() {
                SettingsToggleRow({
                  icon: $r('sys.symbol.arrow_clockwise'),
                  title: '进入App自动刷新推荐',
                  subtitle: this.cfg.enterAutoRefresh
                    ? '仅在关闭应用重新打开时刷新推荐，切后台返回保留原浏览位置'
                    : '关闭后重启与切后台返回均保留上次推荐，仅手动下拉刷新',
                  isOn: this.cfg.enterAutoRefresh,
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.enterAutoRefresh = v; });
                  }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.rectangle_stack'),
                  title: '下拉刷新保留上次推荐',
                  subtitle: '刷新时新推荐插在顶部，保留旧卡片方便回翻',
                  isOn: this.cfg.keepOldRcmdOnRefresh,
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.keepOldRcmdOnRefresh = v; });
                  }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.house'),
                  title: '重复点击底栏回顶并刷新',
                  subtitle: '再次点击当前选中的首页底栏时自动回到顶部并刷新列表',
                  isOn: this.cfg.tapCurrentTabRefresh,
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.tapCurrentTabRefresh = v; });
                  }
                })
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'refresh'))
              .clip(true)
              .onAreaChange((_o: Area, n: Area) => { this.recordAnchor('refresh', n); })

              // 3. 首页交互与底部入口
              SettingsGroupTitle({ label: '首页交互与底部入口' })
              Column() {
                SettingsToggleRow({
                  icon: $r('sys.symbol.rectangle_stack'),
                  title: '首页沉浸封面推荐',
                  subtitle: '首页顶部展示大画幅沉浸推荐轮播卡',
                  isOn: this.cfg.immersiveCoverOn,
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => {
                      c.immersiveCoverOn = v;
                      if (!v) {
                        c.immersiveCoverAutoPlay = false;
                      }
                    });
                  }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.play_square'),
                  title: '沉浸封面自动轮播',
                  subtitle: this.cfg.immersiveCoverOn
                    ? '自动按间隔轮播切换顶部沉浸推荐封面'
                    : '需先开启上方「首页沉浸封面推荐」',
                  isOn: this.cfg.immersiveCoverOn && this.cfg.immersiveCoverAutoPlay,
                  disabled: !this.cfg.immersiveCoverOn,
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.immersiveCoverAutoPlay = v; });
                  }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.play_circle_fill'),
                  title: '首页 Story 快捷入口',
                  subtitle: '在底部导航栏旁显示 Story 快捷圆钮（竖屏自动连刷请在「播放设置」调整）',
                  isOn: this.cfg.storyEntryOn,
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => {
                      c.storyEntryOn = v;
                      if (!v) {
                        c.swapSearchStoryBtn = false;
                        c.dockCapsuleItems = c.dockCapsuleItems.filter((x: string) => x !== 'story');
                        c.dockBottomSlots = c.dockBottomSlots.filter((x: string) => x !== 'orb:story');
                        c.dockTopItems = c.dockTopItems.filter((x: string) => x !== 'story');
                      } else if (!isDockItemPlacedAnywhere('story', c.dockCapsuleItems, c.dockBottomSlots, c.dockTopItems)) {
                        const nextSlots: string[] = c.dockBottomSlots.slice();
                        const sIdx: number = nextSlots.indexOf('orb:search');
                        if (sIdx >= 0) {
                          nextSlots.splice(sIdx, 0, 'orb:story');
                        } else {
                          nextSlots.push('orb:story');
                        }
                        c.dockBottomSlots = nextSlots;
                      }
                    });
                  }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.arrow_left_arrow_right'),
                  title: '搜索与 Story 按钮互换',
                  subtitle: this.cfg.storyEntryOn
                    ? '交换底部悬浮搜索键与 Story 快捷圆钮的位置'
                    : '需先开启上方「首页 Story 快捷入口」',
                  isOn: this.cfg.storyEntryOn && this.cfg.swapSearchStoryBtn,
                  disabled: !this.cfg.storyEntryOn,
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => {
                      c.swapSearchStoryBtn = v;
                      const slots: string[] = c.dockBottomSlots.slice();
                      const sIdx: number = slots.indexOf('orb:search');
                      const tIdx: number = slots.indexOf('orb:story');
                      if (sIdx >= 0 && tIdx >= 0) {
                        const tmp: string = slots[sIdx];
                        slots[sIdx] = slots[tIdx];
                        slots[tIdx] = tmp;
                        c.dockBottomSlots = slots;
                      }
                    });
                  }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.headphones'),
                  title: '底部独立「听」音频入口',
                  subtitle: '在底部导航栏显示独立「听」页签，融合 BiliMusic 歌单、纯音频连播与后台锁屏切歌',
                  isOn: this.cfg.listenEntryOn,
                  onChanged: (v: boolean) => {
                    if (!v && this.cfg.dockCustomOn) {
                      const remCap: string[] = this.cfg.dockCapsuleItems.filter((x: string) => x !== 'listen');
                      const remSlots: string[] = this.cfg.dockBottomSlots.filter((x: string) => x !== 'orb:listen');
                      const remTop: string[] = this.cfg.dockTopItems.filter((x: string) => x !== 'listen');
                      if (countPlacedPrimaryTabs(remCap, remSlots, remTop) === 0) {
                        Toast.info('当前仅剩「听」页签，无法关闭，请在「导航栏自定义」先启用其他页签');
                        return;
                      }
                    }
                    this.save((c: AppSettings) => {
                      c.listenEntryOn = v;
                      const nextCaps: string[] = c.dockCapsuleItems.filter((x: string) => x !== 'listen');
                      const nextSlots: string[] = c.dockBottomSlots.filter((x: string) => x !== 'orb:listen');
                      const nextTop: string[] = c.dockTopItems.filter((x: string) => x !== 'listen');
                      if (v) {
                        const mineIdx: number = nextCaps.indexOf('mine');
                        if (mineIdx >= 0) {
                          nextCaps.splice(mineIdx, 0, 'listen');
                        } else {
                          nextCaps.push('listen');
                        }
                        if (nextSlots.indexOf('capsule') < 0) {
                          nextSlots.unshift('capsule');
                        }
                      }
                      c.dockCapsuleItems = nextCaps;
                      c.dockBottomSlots = nextSlots;
                      c.dockTopItems = nextTop;
                    });
                    Toast.ok(v ? '已开启独立「听」音频入口' : '已隐藏底部「听」入口');
                  }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.slider_horizontal_2'),
                  title: '导航栏自定义（自由拖拽画布 / 任意增删与编组）',
                  subtitle: '支持可视化拖拽排序、自由添删快捷入口、拆合圆钮/胶囊、插入间隔与仅图标态',
                  valueText: summarizeDockCustom(this.cfg),
                  onTap: () => {
                    this.stack.pushPathByName('settings_dock_custom', null);
                  }
                })
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'entries'))
              .clip(true)
              .onAreaChange((_o: Area, n: Area) => { this.recordAnchor('entries', n); })

              // 4. 关联入口
              SettingsGroupTitle({ label: '相关设置' })
              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.funnel'),
                  title: '全站屏蔽与首页筛选',
                  subtitle: '按播放量、赞率、关键词、分区与充电专属过滤首页推荐',
                  valueText: this.cfg.homeFilter.enabled ? '已开启' : '',
                  onTap: () => {
                    this.stack.pushPathByName('settings_home_filter', null);
                  }
                })
              }
              .width('100%')
              .borderRadius(Tokens.rLg)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .clip(true)

              Blank().height(this.bottomInset + 24)
            }
            .width('100%')
            .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
            .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 2 })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.rcmdSheetOpen, this.rcmdSourceSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.rcmdSheetOpen = false;
          }))
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .onShown(() => {
      this.syncFromStore();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}

/**
 * 搜索与发现设置二级页：
 * 收敛原本平铺在一级设置页的搜索主页净化、直达搜索、历史与联想建议开关。
 */
@Component
export struct SettingsSearchPage {
  @Consume('stack') stack: NavPathStack;
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private highlightAnchor: string = '';

  private scroller: Scroller = new Scroller();
  private anchorScrolled: boolean = false;
  private highlightTimer: number = -1;
  private lastRev: number = -1;

  aboutToAppear(): void {
    this.syncFromStore();
    if (this.anchorId !== '') {
      this.highlightAnchor = this.anchorId;
      this.scheduleHighlightClear();
    }
  }

  aboutToDisappear(): void {
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
      this.highlightTimer = -1;
    }
  }

  private syncFromStore(): void {
    this.cfg = PrefsStore.settings();
    this.lastRev = this.settingsRev;
  }

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    this.cfg = PrefsStore.settings();
  }

  private scheduleHighlightClear(): void {
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
    }
    this.highlightTimer = setTimeout(() => {
      this.highlightTimer = -1;
      this.highlightAnchor = '';
    }, 2400);
  }

  private recordAnchor(id: string, area: Area): void {
    const y: number = Number(area.position.y);
    if (Number.isFinite(y) && y >= 0 && !this.anchorScrolled && this.anchorId === id) {
      this.anchorScrolled = true;
      const targetY: number = Math.max(0, y - FloatingBarSpec.contentTopPad(this.topInset, false) - 12);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
    }
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '搜索与发现',
      topInset: this.topInset,
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Scroll(this.scroller) {
        Column() {
          Column({ space: 10 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            SettingsGroupTitle({ label: '搜索主页净化' })
            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.eye_slash'),
                title: '关闭搜索「搜索发现」',
                subtitle: '开启后搜索主页不再展示「搜索发现」推荐词',
                isOn: this.cfg.hideSearchDiscover,
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.hideSearchDiscover = v; });
                  Toast.ok(v ? '已关闭搜索发现' : '已开启搜索发现');
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.flame_fill'),
                title: '关闭搜索「B 站热搜」',
                subtitle: '开启后搜索主页不再展示「B 站热搜」榜单',
                isOn: this.cfg.hideSearchHot,
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.hideSearchHot = v; });
                  Toast.ok(v ? '已关闭 B 站热搜' : '已开启 B 站热搜');
                }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'search_display'))
            .clip(true)
            .onAreaChange((_o: Area, n: Area) => { this.recordAnchor('search_display', n); })

            SettingsGroupTitle({ label: '搜索交互与记录' })
            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.magnifyingglass'),
                title: '搜索按钮直达搜索页',
                subtitle: '点击底部悬浮搜索钮时直接跳转独立搜索页',
                isOn: this.cfg.searchBtnDirect,
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.searchBtnDirect = v; });
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.clock'),
                title: '记录搜索历史',
                subtitle: '关闭后执行搜索不再将关键词写入本机搜索记录',
                isOn: this.cfg.recordSearchHistory,
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.recordSearchHistory = v; });
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.magnifyingglass'),
                title: '显示搜索建议',
                subtitle: '输入关键词时实时展示 B 站联想词补全列表',
                isOn: this.cfg.showSearchSuggest,
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.showSearchSuggest = v; });
                }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'search_behavior'))
            .clip(true)
            .onAreaChange((_o: Area, n: Area) => { this.recordAnchor('search_behavior', n); })

            SettingsGroupTitle({ label: '相关设置' })
            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.sun_max'),
                title: '搜索结果页沉浸效果',
                subtitle: '功耗相关视觉选项已统一收纳至「高级视觉与光感」',
                valueText: this.cfg.searchResultImmersive ? '已开启' : '已关闭',
                onTap: () => {
                  this.stack.pushPathByName('settings_advanced_visual', makeSettingsAnchorParam('blur'));
                }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clip(true)

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
          .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 2 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .backgroundColor(Tokens.bg)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .onShown(() => {
      this.syncFromStore();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}

/**
 * 我的页显示设置二级页：
 * - 统一管理底部模块增删与排序（零裸 Toggle + 稳定 ForEach key）、稍后再看预览、消息中心入口与大会员徽标；
 * - 透明展示与「简洁模式 → 我的页项目」的叠加优先级，并在开启模块或显示消息入口时双向联动同步，杜绝“开了却不显示”。
 */
@Component
export struct SettingsMineDisplayPage {
  @Consume('stack') stack: NavPathStack;
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('simpleSettingsMode') simpleSettingsMode: boolean = false;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private highlightAnchor: string = '';

  private scroller: Scroller = new Scroller();
  private anchorScrolled: boolean = false;
  private highlightTimer: number = -1;
  private lastRev: number = -1;

  aboutToAppear(): void {
    this.syncFromStore();
    if (this.anchorId !== '') {
      this.highlightAnchor = this.anchorId;
      this.scheduleHighlightClear();
    }
  }

  aboutToDisappear(): void {
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
      this.highlightTimer = -1;
    }
  }

  private syncFromStore(): void {
    this.cfg = PrefsStore.settings();
    this.lastRev = this.settingsRev;
  }

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    this.cfg = PrefsStore.settings();
  }

  private scheduleHighlightClear(): void {
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
    }
    this.highlightTimer = setTimeout(() => {
      this.highlightTimer = -1;
      this.highlightAnchor = '';
    }, 2400);
  }

  private recordAnchor(id: string, area: Area): void {
    const y: number = Number(area.position.y);
    if (Number.isFinite(y) && y >= 0 && !this.anchorScrolled && this.anchorId === id) {
      this.anchorScrolled = true;
      const targetY: number = Math.max(0, y - FloatingBarSpec.contentTopPad(this.topInset, false) - 12);
      this.scroller.scrollTo({ xOffset: 0, yOffset: targetY, animation: { curve: Motion.unifiedElasticScroll } });
    }
  }

  private mineModuleName(id: string): string {
    if (id === 'watch_later') { return '稍后再看'; }
    if (id === 'favorites') { return '我的收藏'; }
    if (id === 'history') { return '历史记录'; }
    if (id === 'bangumi') { return '追番 · 影视'; }
    if (id === 'offline') { return '离线缓存'; }
    if (id === 'ai_summary') { return 'AI 总结'; }
    if (id === 'notes') { return '视频笔记'; }
    return id;
  }

  private mineModuleSubtitle(id: string): string {
    if (!this.simpleSettingsMode) {
      return '';
    }
    const enabled: boolean = this.cfg.mineModules.indexOf(id) >= 0;
    if (!enabled) {
      return '';
    }
    if (id === 'watch_later' && this.cfg.simpleMineVisibleIds.indexOf('mine_watch_later') < 0) {
      return '已被「简洁模式 → 我的页项目」隐藏，重新开启或放行简洁项后显示';
    }
    if (id === 'favorites' && this.cfg.simpleMineVisibleIds.indexOf('mine_favorites') < 0) {
      return '已被「简洁模式 → 我的页项目」隐藏，重新开启或放行简洁项后显示';
    }
    return '';
  }

  private orderedMineModuleIds(): string[] {
    const out: string[] = [];
    for (let i = 0; i < this.cfg.mineModules.length; i++) {
      const id: string = this.cfg.mineModules[i];
      if (ALL_MINE_MODULES.indexOf(id) >= 0 && out.indexOf(id) < 0) {
        out.push(id);
      }
    }
    for (let i = 0; i < ALL_MINE_MODULES.length; i++) {
      const id: string = ALL_MINE_MODULES[i];
      if (out.indexOf(id) < 0) {
        out.push(id);
      }
    }
    return out;
  }

  private setMineModuleEnabled(modId: string, enable: boolean): void {
    let syncedSimple: boolean = false;
    this.save((c: AppSettings) => {
      const next: string[] = c.mineModules.filter((x: string) => x !== modId);
      if (enable) {
        next.push(modId);
        if (c.simpleSettingsMode) {
          if (modId === 'watch_later' && c.simpleMineVisibleIds.indexOf('mine_watch_later') < 0) {
            c.simpleMineVisibleIds = c.simpleMineVisibleIds.concat(['mine_watch_later']);
            syncedSimple = true;
          } else if (modId === 'favorites' && c.simpleMineVisibleIds.indexOf('mine_favorites') < 0) {
            c.simpleMineVisibleIds = c.simpleMineVisibleIds.concat(['mine_favorites']);
            syncedSimple = true;
          }
        }
      }
      c.mineModules = next;
    });
    if (syncedSimple) {
      Toast.ok('已开启「' + this.mineModuleName(modId) + '」并同步放行简洁模式显示');
    }
  }

  private moveMineModule(modId: string, delta: number): void {
    this.save((c: AppSettings) => {
      const next: string[] = c.mineModules.slice();
      const idx: number = next.indexOf(modId);
      const target: number = idx + delta;
      if (idx >= 0 && target >= 0 && target < next.length) {
        const tmp: string = next[idx];
        next[idx] = next[target];
        next[target] = tmp;
        c.mineModules = next;
      }
    });
  }

  private isWatchLaterEnabled(): boolean {
    return this.cfg.mineModules.indexOf('watch_later') >= 0;
  }

  private isMessageHiddenBySimple(): boolean {
    return this.simpleSettingsMode && this.cfg.simpleMineVisibleIds.indexOf('mine_message') < 0;
  }

  private isProfileHiddenBySimple(): boolean {
    return this.simpleSettingsMode && this.cfg.simpleMineVisibleIds.indexOf('mine_profile') < 0;
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '我的页显示设置',
      topInset: this.topInset,
      onBack: () => { this.stack.pop(); }
    })
  }

  build() {
    NavDestination() {
      Scroll(this.scroller) {
        Column() {
          Column({ space: 10 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            if (this.simpleSettingsMode) {
              SettingsBannerCard({
                icon: $r('sys.symbol.slider_horizontal_2'),
                title: '简洁模式叠加规则生效中',
                subtitle: '当前已开启简洁模式：「我的」页顶栏消息、资料卡与「稍后再看 / 我的收藏」模块需同时在本页与「简洁模式 → 我的页项目」中放行；在本页开启对应项会自动同步放行。',
                actionLabel: '调整简洁项',
                onAction: () => {
                  this.stack.pushPathByName('settings_simple_mode', makeSettingsAnchorParam('', 'mine'));
                }
              })
            }

            // 1. 底部展示模块与排序
            Row() {
              SettingsGroupTitle({ label: '底部展示模块与顺序' })
                .layoutWeight(1)
              Text('恢复默认')
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.accent)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accentSoft)
                .onClick(() => {
                  Haptics.tick();
                  this.save((c: AppSettings) => {
                    c.mineModules = DEFAULT_MINE_MODULES.slice();
                    if (c.simpleSettingsMode) {
                      if (c.simpleMineVisibleIds.indexOf('mine_watch_later') < 0) {
                        c.simpleMineVisibleIds = c.simpleMineVisibleIds.concat(['mine_watch_later']);
                      }
                      if (c.simpleMineVisibleIds.indexOf('mine_favorites') < 0) {
                        c.simpleMineVisibleIds = c.simpleMineVisibleIds.concat(['mine_favorites']);
                      }
                    }
                  });
                  Toast.info('已恢复默认模块');
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Column() {
              ForEach(this.orderedMineModuleIds(), (modId: string, idx: number) => {
                if (idx > 0) {
                  SettingsDivider()
                }
                SettingsReorderToggleRow({
                  title: this.mineModuleName(modId),
                  subtitle: this.mineModuleSubtitle(modId),
                  isOn: this.cfg.mineModules.indexOf(modId) >= 0,
                  showMoveArrows: this.cfg.mineModules.indexOf(modId) >= 0 && this.cfg.mineModules.length > 1,
                  canMoveUp: this.cfg.mineModules.indexOf(modId) > 0,
                  canMoveDown: this.cfg.mineModules.indexOf(modId) >= 0 &&
                    this.cfg.mineModules.indexOf(modId) < this.cfg.mineModules.length - 1,
                  onMoveUp: () => { this.moveMineModule(modId, -1); },
                  onMoveDown: () => { this.moveMineModule(modId, 1); },
                  onChanged: (v: boolean) => { this.setMineModuleEnabled(modId, v); }
                })
              }, (modId: string) => 'smm_stable_' + modId)
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'mine_modules'))
            .clip(true)
            .onAreaChange((_o: Area, n: Area) => { this.recordAnchor('mine_modules', n); })

            // 2. 模块细节与顶栏元素
            SettingsGroupTitle({ label: '模块细节与顶栏元素' })
            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.clock'),
                title: '我的页显示稍后再看预览',
                subtitle: !this.isWatchLaterEnabled()
                  ? '需先在上方开启「稍后再看」模块'
                  : (this.simpleSettingsMode && this.cfg.simpleMineVisibleIds.indexOf('mine_watch_later') < 0
                    ? '当前被简洁模式隐藏，放行「稍后再看」后生效'
                    : '在稍后再看模块内横向展示最近待看视频封面'),
                isOn: this.cfg.mineShowWatchLaterPreview,
                disabled: !this.isWatchLaterEnabled(),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.mineShowWatchLaterPreview = v; });
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.eye_slash'),
                title: '隐藏消息中心入口',
                subtitle: !this.cfg.hideMessageEntry && this.isMessageHiddenBySimple()
                  ? '当前未隐藏，但被「简洁模式 → 我的页项目」隐藏；可点上方按钮放行'
                  : '隐藏「我的」页顶部的通知消息中心按钮，减少社交干扰',
                isOn: this.cfg.hideMessageEntry,
                onChanged: (v: boolean) => {
                  let syncedSimpleMsg: boolean = false;
                  this.save((c: AppSettings) => {
                    c.hideMessageEntry = v;
                    if (!v && c.simpleSettingsMode && c.simpleMineVisibleIds.indexOf('mine_message') < 0) {
                      c.simpleMineVisibleIds = c.simpleMineVisibleIds.concat(['mine_message']);
                      syncedSimpleMsg = true;
                    }
                  });
                  if (syncedSimpleMsg) {
                    Toast.ok('已恢复消息中心入口（已同步放行简洁模式）');
                  }
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.crown'),
                title: '显示年度大会员徽标',
                subtitle: this.isProfileHiddenBySimple()
                  ? '当前个人资料卡已被简洁模式隐藏，放行资料卡后生效'
                  : '在「我的」页个人资料卡片中展示大会员身份徽标',
                isOn: this.cfg.showVipBadge,
                disabled: this.isProfileHiddenBySimple(),
                onChanged: (v: boolean) => {
                  this.save((c: AppSettings) => { c.showVipBadge = v; });
                }
              })
            }
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(settingsCardBorder(this.hdsOn, this.highlightAnchor === 'mine_detail'))
            .clip(true)
            .onAreaChange((_o: Area, n: Area) => { this.recordAnchor('mine_detail', n); })

            Blank().height(this.bottomInset + 24)
          }
          .width('100%')
          .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
          .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 2 })
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .backgroundColor(Tokens.bg)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .onShown(() => {
      this.syncFromStore();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
