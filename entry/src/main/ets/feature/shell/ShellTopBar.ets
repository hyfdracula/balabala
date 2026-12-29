import { BREAKPOINT_MD_END, resolveEffectiveDynLayout, resolvePagePad } from '../../common/Adaptive';
import { pushFreshStoryRoute } from '../../common/NavRouteHelper';
import {
  FloatingBarSpec,
  FloatingTextPill,
  FloatingTitlePill,
  GlassSymbolButton,
  TOP_BAR_MASK_DEFAULT,
  TopBarMaskStyle,
  TopGradientBlurBackdrop
} from '../../common/Chrome';
import {
  DOCK_SEARCH_POS_DEFAULT,
  dockItemRouteName,
  dockItemSymbol,
  dockItemTitle,
  dockTabIdToIndex,
  isDockPrimaryId,
  needsFallbackTopSettings,
  resolveCustomTopBarItems,
  shouldAccentDockItemIcon
} from '../../common/DockConfig';
import {
  DOCK_DYNAMIC_BADGE_DEFAULT,
  DynamicBadgeRenderState,
  resolveDynamicBadgeRenderState
} from '../../common/DynamicUnreadPolicy';
import { HeroTransition } from '../../common/HeroTransition';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from '../../common/Motion';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { StorageKeys } from '../../common/StorageKeys';
import { buildTabReselectTick } from '../../common/TabReselectRefreshPolicy';
import {
  SUB_PAGE_TOP_BAR_SUPPRESS_MS,
  SubPageTopBarScrollAction,
  SubPageTopBarScrollTracker
} from '../../common/SubPageTopBarPolicy';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { StoryRouteParam } from '../../common/Types';
import { DynamicUnreadCoordinator } from '../dynamic/DynamicUnreadCoordinator';
import {
  DEFAULT_HOME_TABS_KEY,
  HOME_TAB_ZONE,
  HomeTabId,
  HomeTopCapsuleLayout,
  OFFICIAL_ZONE_CATALOG,
  homeTabHasSubBar,
  homeTabLabel,
  isBangumiStyleHomeTab,
  parseHomeTabsKey,
  pgcSeasonLabel,
  resolveEffectiveHomeTab,
  resolveHomeTopCapsuleLayout
} from '../home/HomeTabsConfig';

const HOT_SUB_TABS: SegmentOption[] = [
  { id: 'popular', label: '综合热门' },
  { id: 'weekly', label: '每周必看' },
  { id: 'precious', label: '入站必刷' }
];

const BANGUMI_SUB_TABS: SegmentOption[] = [
  { id: '1', label: '番剧' },
  { id: '4', label: '国创' },
  { id: '3', label: '纪录片' },
  { id: '2', label: '电影' },
  { id: '5', label: '电视剧' }
];

const RANK_PARTITIONS: SegmentOption[] = [
  { id: '0', label: '全站' },
  { id: '1', label: '动画' },
  { id: '3', label: '音乐' },
  { id: '4', label: '游戏' },
  { id: '36', label: '知识' },
  { id: '188', label: '科技' },
  { id: '234', label: '运动' },
  { id: '223', label: '汽车' },
  { id: '160', label: '生活' },
  { id: '211', label: '美食' },
  { id: '119', label: '鬼畜' },
  { id: '181', label: '影视' }
];

const LIVE_AREAS: SegmentOption[] = [
  { id: '0', label: '推荐' },
  { id: '-1', label: '关注' },
  { id: '2', label: '网游' },
  { id: '3', label: '手游' },
  { id: '6', label: '单机' },
  { id: '1', label: '娱乐' },
  { id: '9', label: '虚拟' },
  { id: '5', label: '电台' }
];

function buildZoneSubTabs(): SegmentOption[] {
  const out: SegmentOption[] = [{ id: '0', label: '全部分区' }];
  for (let i = 0; i < OFFICIAL_ZONE_CATALOG.length; i++) {
    out.push({
      id: String(OFFICIAL_ZONE_CATALOG[i].tid),
      label: OFFICIAL_ZONE_CATALOG[i].label
    });
  }
  return out;
}

const ZONE_SUB_TABS: SegmentOption[] = buildZoneSubTabs();

const DYN_FILTER_TABS: SegmentOption[] = [
  { id: 'all', label: '全部' },
  { id: 'video', label: '视频' },
  { id: 'article', label: '专栏' }
];

const LISTEN_SUB_TABS: SegmentOption[] = [
  { id: 'music', label: '发现' },
  { id: 'playlist', label: '歌单' },
  { id: 'queue', label: '听单' },
  { id: 'radio', label: '电台' }
];

export function setTopBarHidden(hidden: boolean): void {
  const cur: boolean | undefined = AppStorage.get<boolean>('topBarHidden');
  if (cur !== hidden) {
    AppStorage.setOrCreate('topBarHidden', hidden);
  }
}

export function setDockHidden(hidden: boolean): void {
  const cur: boolean | undefined = AppStorage.get<boolean>('dockHidden');
  if (cur !== hidden) {
    AppStorage.setOrCreate('dockHidden', hidden);
  }
}

const shellScrollFlags: Map<string, boolean> = new Map<string, boolean>();
let activeShellScrollKey: string = '0:rcmd';

function applyActiveShellScrollKey(key: string): void {
  activeShellScrollKey = key;
  const scrolled: boolean = shellScrollFlags.get(key) === true;
  if (AppStorage.get<boolean>('shellTopBarScrolled') !== scrolled) {
    AppStorage.setOrCreate('shellTopBarScrolled', scrolled);
  }
}

export function setShellTabScrolled(tabKey: string, scrolled: boolean): void {
  const prev: boolean = shellScrollFlags.get(tabKey) === true;
  if (prev !== scrolled) {
    shellScrollFlags.set(tabKey, scrolled);
  }
  if (tabKey === activeShellScrollKey) {
    if (AppStorage.get<boolean>('shellTopBarScrolled') !== scrolled) {
      AppStorage.setOrCreate('shellTopBarScrolled', scrolled);
    }
  }
}

export function syncActiveShellScrollKey(shellTab: number, homeActiveTab: string = 'rcmd'): void {
  const key: string = shellTab === 0
    ? ('0:' + (homeActiveTab !== '' ? homeActiveTab : 'rcmd'))
    : String(shellTab);
  applyActiveShellScrollKey(key);
}

/**
 * 顶栏/底栏共用滚动显隐状态追踪器（供首页各频道、动态与听页共用，底层复用纯逻辑 SubPageTopBarScrollTracker）：
 * - 按连续同向累计位移判定显隐，兼容 60/120Hz 高刷屏慢速拖拽与惯性甩滑；
 * - 靠近顶部自动显露，不足一屏短列表与触底回弹区防误触发；
 * - 布局切换/窗口尺寸变化触发的程序化定位滚动自动静默，避免误隐藏。
 */
export class TopBarScrollTracker {
  private readonly inner: SubPageTopBarScrollTracker = new SubPageTopBarScrollTracker();

  reset(currentY: number = 0): void {
    this.inner.reset(currentY);
  }

  resetAccum(): void {
    this.inner.resetAccum();
  }

  suppress(durationMs: number = SUB_PAGE_TOP_BAR_SUPPRESS_MS): void {
    this.inner.suppress(durationMs);
  }

  /** 返回值：1 = 隐藏悬浮栏，-1 = 恢复悬浮栏，0 = 保持不变 */
  onScroll(y: number, viewportH: number, contentH: number, scrollState: ScrollState): number {
    const act: SubPageTopBarScrollAction = this.inner.onScroll(y, viewportH, contentH, scrollState !== ScrollState.Idle);
    if (act === 'hide') {
      return 1;
    }
    if (act === 'show') {
      return -1;
    }
    return 0;
  }
}

/**
 * 主外壳三页签完全悬浮顶栏（挂载于根 Navigation.title(..., BarStyle.STACK) 作用域内）：
 * - 彻底零顶部遮罩/模糊条/底边线，首页/动态/我的列表内容直接滚动穿透悬浮胶囊与状态栏下方；
 * - 所有悬浮胶囊与圆形操作钮均处于 Navigation 标题栏原生作用域，100% 生效 API 26 硬件 ImmersiveMaterial 液态玻璃折射。
 */
@Component
export struct ShellTopBar {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
  @StorageLink('topBarMaskStyle') topBarMaskStyle: TopBarMaskStyle = TOP_BAR_MASK_DEFAULT;
  @StorageLink('shellTopBarScrolled') shellTopBarScrolled: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('topBarWidth') topBarWidth: string = 'standard';
  @StorageLink('topBarAutoHide') topBarAutoHide: boolean = false;
  @StorageLink('topBarHidden') topBarHidden: boolean = false;
  @StorageLink('dockCustomOn') dockCustomOn: boolean = false;
  @StorageLink('dockSearchPos') dockSearchPos: string = DOCK_SEARCH_POS_DEFAULT;
  @StorageLink('dockCapsuleItemsKey') dockCapsuleItemsKey: string = 'home,dynamic,listen,mine';
  @StorageLink('dockBottomSlotsKey') dockBottomSlotsKey: string = 'capsule,orb:search';
  @StorageLink('dockTopItemsKey') dockTopItemsKey: string = '';
  @StorageLink('shellTab') @Watch('onTabSwitch') shellTab: number = 0;

  // 首页状态同步
  @StorageLink(StorageKeys.HOME_TABS_KEY) @Watch('onHomeTabsKeyChange') homeTabsKey: string = DEFAULT_HOME_TABS_KEY;
  @StorageLink('homeActiveTab') @Watch('onHomeTabSwitch') homeActiveTab: string = 'rcmd';
  @StorageLink('homeTabDragProgress') homeTabDragProgress: number = -1;
  @StorageLink('homeHotSub') homeHotSub: string = 'popular';
  @StorageLink('homeBangumiType') homeBangumiType: number = 1;
  @StorageLink('homeRankRid') homeRankRid: number = 0;
  @StorageLink('homeLiveAreaId') homeLiveAreaId: number = 0;
  @StorageLink('homeZoneTid') homeZoneTid: number = 0;
  @StorageLink('homeLayout') homeLayout: string = 'grid2';

  // 动态状态同步
  @StorageLink('dynLoggedIn') dynLoggedIn: boolean = false;
  @StorageLink('dynSelectedMid') dynSelectedMid: number = 0;
  @StorageLink('dynSelectedUpName') dynSelectedUpName: string = '';
  @StorageLink('dynFilterType') dynFilterType: string = 'all';
  @StorageLink('dynLayout') dynLayout: string = '';
  @StorageLink(StorageKeys.DYN_UNREAD_COUNT) dynUnreadCount: number = 0;
  @StorageLink(StorageKeys.DYN_UNREAD_DOT) dynUnreadDot: boolean = false;
  @StorageLink(StorageKeys.DOCK_DYNAMIC_BADGE_MODE) dockDynamicBadgeMode: string = DOCK_DYNAMIC_BADGE_DEFAULT;

  // 我的状态同步
  @StorageLink('mineLoggedIn') mineLoggedIn: boolean = false;
  @StorageLink('mineStatusSub') mineStatusSub: string = '点击登录账号';
  @StorageLink('mineUnreadMsg') mineUnreadMsg: number = 0;
  @StorageLink('hideMessageEntry') hideMessageEntry: boolean = false;
  @StorageLink('simpleSettingsMode') simpleSettingsMode: boolean = false;
  @StorageLink('simpleMineShowMessage') simpleMineShowMessage: boolean = true;

  // 独立「听」状态同步
  @StorageLink('listenActiveSub') listenActiveSub: string = 'music';
  @StorageLink('audioActive') audioActive: boolean = false;
  @StorageLink('audioPlaying') audioPlaying: boolean = false;

  @State private hdrEntered: boolean = true;
  @State private layoutSpinAngle: number = 0;
  @State private layoutIconTick: number = -1;
  @State private dynLayoutSpinAngle: number = 0;
  @State private dynLayoutIconTick: number = -1;
  @State private visitedHomeBar: boolean = false;
  @State private visitedDynBar: boolean = false;
  @State private visitedMineBar: boolean = false;
  @State private visitedListenBar: boolean = false;
  private sweepTimer: number = -1;
  private deferredPushTimer: number = -1;
  private readonly topSearchNodeId: string = HeroTransition.allocId('top_search');

  private markTopBarVisited(tab: number): void {
    if (tab === 0) {
      this.visitedHomeBar = true;
    } else if (tab === 1) {
      this.visitedDynBar = true;
    } else if (tab === 3) {
      this.visitedListenBar = true;
    } else {
      this.visitedMineBar = true;
    }
  }

  aboutToAppear(): void {
    this.markTopBarVisited(this.shellTab);
    syncActiveShellScrollKey(this.shellTab, this.homeActiveTab);
    this.triggerSweep();
  }

  aboutToDisappear(): void {
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
    if (this.deferredPushTimer >= 0) {
      clearTimeout(this.deferredPushTimer);
      this.deferredPushTimer = -1;
    }
  }

  private needFallbackSettings(): boolean {
    return needsFallbackTopSettings(
      this.dockCustomOn,
      this.dockCapsuleItemsKey,
      this.dockBottomSlotsKey,
      this.dockTopItemsKey
    );
  }

  private topBarCustomItemsForTab(tab: number): string[] {
    if (!this.dockCustomOn) {
      return [];
    }
    const raw: string[] = resolveCustomTopBarItems(this.dockCustomOn, this.dockTopItemsKey, this.dockSearchPos);
    const out: string[] = [];
    const mineNativeMsgVisible: boolean = !this.hideMessageEntry && (!this.simpleSettingsMode || this.simpleMineShowMessage);
    for (let i = 0; i < raw.length; i++) {
      const id: string = raw[i];
      if (tab === 2 && id === 'settings') {
        continue;
      }
      if (tab === 2 && id === 'message' && mineNativeMsgVisible) {
        continue;
      }
      if (tab === 3 && id === 'search') {
        continue;
      }
      if (out.indexOf(id) < 0) {
        out.push(id);
      }
    }
    if (tab !== 2 && this.needFallbackSettings() && out.indexOf('settings') < 0) {
      out.push('settings');
    }
    return out;
  }

  private openTopSearch(btnSize: number, nodeId: string = ''): void {
    try {
      const names: string[] = this.stack.getAllPathName();
      if (names.length > 0 && names[names.length - 1] === 'search') {
        return;
      }
    } catch (_e) {
    }
    const targetNodeId: string = nodeId !== '' ? nodeId : this.topSearchNodeId;
    if (!this.isTopBarCollapsed()) {
      HeroTransition.captureForSearch(this.getUIContext(), targetNodeId, btnSize / 2);
    } else {
      HeroTransition.clearPendingSearchSource();
    }
    if (this.deferredPushTimer >= 0) {
      clearTimeout(this.deferredPushTimer);
      this.deferredPushTimer = -1;
    }
    if (HeroTransition.flushActiveNavTransition()) {
      this.deferredPushTimer = setTimeout(() => {
        this.deferredPushTimer = -1;
        this.stack.pushPathByName('search', null);
      }, 24);
    } else {
      this.stack.pushPathByName('search', null);
    }
  }

  private openTopAction(id: string, btnSize: number, searchNodeId: string = ''): void {
    if (isDockPrimaryId(id)) {
      const targetIdx: number = dockTabIdToIndex(id);
      if (targetIdx === this.shellTab) {
        AppStorage.setOrCreate('tabReselectTick', buildTabReselectTick(targetIdx, Date.now()));
      } else if (targetIdx >= 0) {
        if (targetIdx === 1) {
          DynamicUnreadCoordinator.onEnterDynamicTab();
        }
        this.shellTab = targetIdx;
        setTopBarHidden(false);
        setDockHidden(false);
      }
      return;
    }
    if (id === 'search') {
      this.openTopSearch(btnSize, searchNodeId);
      return;
    }
    const route: string = dockItemRouteName(id);
    if (route === '') {
      return;
    }
    try {
      const names: string[] = this.stack.getAllPathName();
      if (names.length > 0 && names[names.length - 1] === route) {
        return;
      }
    } catch (_e) {
    }
    if (route === 'story') {
      const param: StoryRouteParam = {};
      pushFreshStoryRoute(this.stack, param);
      return;
    }
    this.stack.pushPathByName(route, null);
  }

  private topBtnSizeForTab(tabTag: number): number {
    if (tabTag === 1) {
      return this.dynTopBtnSize();
    }
    if (tabTag === 2) {
      return this.mineTopBtnSize();
    }
    return this.homeTopBtnSize();
  }

  private topIconSizeForTab(tabTag: number): number {
    if (tabTag === 1) {
      return this.dynTopIconSize();
    }
    if (tabTag === 2) {
      return this.mineTopIconSize();
    }
    return this.homeTopIconSize();
  }

  private dynamicTopBadgeState(): DynamicBadgeRenderState {
    return resolveDynamicBadgeRenderState(
      this.dockDynamicBadgeMode,
      this.dynUnreadCount,
      this.dynUnreadDot,
      this.shellTab === 1
    );
  }

  /**
   * 仅传入静态编译期页签索引 tabTag，所有动态数组与尺寸均在内部直接读取 this.* 响应式状态，
   * 避免 ArkUI 多参 @Builder 按值拷贝导致自定义顶栏增删或宽度切换后按钮滞留冻结。
   */
  @Builder
  customTopBarActions(tabTag: number) {
    ForEach(this.topBarCustomItemsForTab(tabTag), (id: string) => {
      if (id === 'search') {
        Row() {
          GlassSymbolButton({
            symbol: $r('sys.symbol.magnifyingglass'),
            label: '搜索',
            btnSize: this.topBtnSizeForTab(tabTag),
            iconSize: this.topIconSizeForTab(tabTag),
            onTap: () => {
              this.openTopSearch(this.topBtnSizeForTab(tabTag), this.topSearchNodeId + '_' + String(tabTag));
            }
          })
        }
        .id(this.topSearchNodeId + '_' + String(tabTag))
      } else {
        GlassSymbolButton({
          symbol: dockItemSymbol(id, isDockPrimaryId(id) && dockTabIdToIndex(id) === this.shellTab),
          label: dockItemTitle(id),
          btnSize: this.topBtnSizeForTab(tabTag),
          iconSize: this.topIconSizeForTab(tabTag),
          badgeCount: id === 'message'
            ? this.mineUnreadMsg
            : (id === 'dynamic' ? this.dynamicTopBadgeState().numericCount : 0),
          badgeDotOnly: id === 'dynamic' &&
            this.dynamicTopBadgeState().visible &&
            this.dynamicTopBadgeState().dotOnly,
          badgeTestId: id === 'dynamic' ? ('top_bar_dynamic_badge_' + String(tabTag)) : '',
          accentTint: shouldAccentDockItemIcon(id, isDockPrimaryId(id) && dockTabIdToIndex(id) === this.shellTab),
          onTap: () => {
            this.openTopAction(id, this.topBtnSizeForTab(tabTag), this.topSearchNodeId + '_' + String(tabTag));
          }
        })
      }
    }, (id: string) => 'top_custom_' + String(tabTag) + '_' + id)
  }

  private onTabSwitch(): void {
    this.markTopBarVisited(this.shellTab);
    setTopBarHidden(false);
    setDockHidden(false);
    syncActiveShellScrollKey(this.shellTab, this.homeActiveTab);
    if (!this.hdrEntered) {
      this.hdrEntered = true;
    }
  }

  private onHomeTabSwitch(): void {
    if (this.shellTab === 0) {
      syncActiveShellScrollKey(0, this.homeActiveTab);
    }
  }

  private enabledHomeTabIds(): HomeTabId[] {
    return parseHomeTabsKey(this.homeTabsKey);
  }

  private homeTabOptions(): SegmentOption[] {
    const ids: HomeTabId[] = this.enabledHomeTabIds();
    const out: SegmentOption[] = [];
    for (let i = 0; i < ids.length; i++) {
      out.push({ id: ids[i], label: homeTabLabel(ids[i]) });
    }
    return out;
  }

  private onHomeTabsKeyChange(): void {
    const safeTab: HomeTabId = resolveEffectiveHomeTab(this.homeActiveTab, this.enabledHomeTabIds());
    if (safeTab !== this.homeActiveTab) {
      this.homeActiveTab = safeTab;
    }
  }

  private triggerSweep(): void {
    if (!Motion.isFlagship(this.motionMode) || Motion.isEnterSuppressed()) {
      this.hdrEntered = true;
      return;
    }
    this.hdrEntered = false;
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
    }
    this.sweepTimer = setTimeout(() => {
      this.sweepTimer = -1;
      this.hdrEntered = true;
    }, 24);
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private colIconRes(): Resource {
    if (this.homeLayout === 'list') {
      return $r('sys.symbol.list_bullet');
    }
    if (this.homeLayout === 'grid3') {
      return $r('sys.symbol.square_grid_2x2');
    }
    if (this.homeLayout === 'large') {
      return $r('sys.symbol.rectangle_stack');
    }
    return $r('sys.symbol.rectangle_split_2x1');
  }

  private dynColIconRes(): Resource {
    const eff: string = resolveEffectiveDynLayout(this.dynLayout, this.winWidthVp);
    if (eff === 'list') {
      return $r('sys.symbol.list_bullet');
    }
    if (eff === 'grid3') {
      return $r('sys.symbol.square_grid_2x2');
    }
    if (eff === 'large') {
      return $r('sys.symbol.rectangle_stack');
    }
    return $r('sys.symbol.rectangle_split_2x1');
  }

  private normalizedTopBarWidth(): string {
    if (this.topBarWidth === 'fill' || this.topBarWidth === 'compact' || this.topBarWidth === 'mini') {
      return this.topBarWidth;
    }
    return 'standard';
  }

  private subBarSizePreset(): string {
    const mode: string = this.normalizedTopBarWidth();
    if (mode === 'mini' || (this.winWidthVp > 100 && this.winWidthVp < 340)) {
      return 'mini';
    }
    if (mode === 'compact' || (this.winWidthVp > 100 && this.winWidthVp < 360)) {
      return 'compact';
    }
    return '';
  }

  private homeTopBtnSize(): number {
    const mode: string = this.normalizedTopBarWidth();
    const extraBtns: number = this.topBarCustomItemsForTab(0).length;
    if (extraBtns >= 3 && this.winWidthVp < 420) {
      return 34;
    }
    if (mode === 'mini') {
      return 36;
    }
    if (extraBtns >= 2 && this.winWidthVp < 395) {
      return 36;
    }
    if (extraBtns >= 1 && this.winWidthVp < 370) {
      return 36;
    }
    if (mode === 'compact') {
      return 38;
    }
    return 40;
  }

  private homeTopIconSize(): number {
    const sz: number = this.homeTopBtnSize();
    if (sz <= 34) {
      return 15;
    }
    if (sz <= 36) {
      return 16;
    }
    if (sz <= 38) {
      return 17;
    }
    return 18;
  }

  private homeTopBtnGap(): number {
    const extraBtns: number = this.topBarCustomItemsForTab(0).length;
    if (extraBtns === 0) {
      return 10;
    }
    if (extraBtns >= 3 && this.winWidthVp < 420) {
      return 5;
    }
    return this.winWidthVp < 380 ? 6 : 8;
  }

  private homeTopCapsuleLayout(): HomeTopCapsuleLayout {
    const ids: HomeTabId[] = this.enabledHomeTabIds();
    const labels: string[] = [];
    for (let i = 0; i < ids.length; i++) {
      labels.push(homeTabLabel(ids[i]));
    }
    return resolveHomeTopCapsuleLayout({
      winWidthVp: this.winWidthVp,
      pagePadVp: resolvePagePad(this.winWidthVp),
      topBarWidth: this.normalizedTopBarWidth(),
      btnSizeVp: this.homeTopBtnSize(),
      btnGapVp: this.homeTopBtnGap(),
      extraBtnCount: this.topBarCustomItemsForTab(0).length,
      tabCount: ids.length,
      mdBreakpointVp: BREAKPOINT_MD_END,
      tabLabels: labels
    });
  }

  private zoneSubOptions(): SegmentOption[] {
    if (this.homeZoneTid < 0) {
      const out: SegmentOption[] = [
        ZONE_SUB_TABS[0],
        { id: String(this.homeZoneTid), label: pgcSeasonLabel(-this.homeZoneTid) }
      ];
      for (let i = 1; i < ZONE_SUB_TABS.length; i++) {
        out.push(ZONE_SUB_TABS[i]);
      }
      return out;
    }
    return ZONE_SUB_TABS;
  }

  private shouldShowHomeLayoutSwitch(): boolean {
    if (isBangumiStyleHomeTab(this.homeActiveTab)) {
      return false;
    }
    if (this.homeActiveTab === HOME_TAB_ZONE && this.homeZoneTid <= 0) {
      return false;
    }
    return true;
  }

  private homeTopCapsuleWidth(): number {
    return this.homeTopCapsuleLayout().capsuleWidthVp;
  }

  private homeTopCapsuleScrollable(): boolean {
    return this.homeTopCapsuleLayout().scrollable;
  }

  private homeTopCapsuleEqualWidth(): boolean {
    return this.homeTopCapsuleLayout().equalWidth;
  }

  private homeTopSizePreset(): string {
    return this.homeTopCapsuleLayout().sizePreset;
  }

  private listenTopCapsuleWidth(): number {
    const pad: number = resolvePagePad(this.winWidthVp);
    const btnSize: number = this.homeTopBtnSize();
    const extraBtns: number = this.topBarCustomItemsForTab(3).length;
    const rightBtns: number = 1 + (this.audioActive ? 1 : 0) + extraBtns;
    const gap: number = extraBtns >= 2 ? 6 : 8;
    const avail: number = Math.max(138, Math.floor(this.winWidthVp - pad * 2 - rightBtns * btnSize - rightBtns * gap));
    const mode: string = this.normalizedTopBarWidth();
    if (mode === 'fill') {
      return this.winWidthVp >= BREAKPOINT_MD_END ? Math.min(avail, 680) : avail;
    }
    if (mode === 'compact') {
      return Math.min(avail, 212);
    }
    if (mode === 'mini') {
      return Math.min(avail, 182);
    }
    return Math.min(avail, 248);
  }

  private dynTopBtnSize(): number {
    const extraBtns: number = this.topBarCustomItemsForTab(1).length;
    if (extraBtns >= 3 && this.winWidthVp < 420) {
      return 34;
    }
    if (this.winWidthVp < 390 && extraBtns > 0 && this.dynLoggedIn && this.dynSelectedMid === 0) {
      return 34;
    }
    if (this.winWidthVp < 360) {
      return 36;
    }
    const mode: string = this.normalizedTopBarWidth();
    if (mode === 'mini') {
      return 36;
    }
    if (mode === 'compact') {
      return 38;
    }
    return 40;
  }

  private dynTopIconSize(): number {
    const sz: number = this.dynTopBtnSize();
    if (sz <= 34) {
      return 15;
    }
    if (sz <= 36) {
      return 16;
    }
    if (sz <= 38) {
      return 17;
    }
    return 18;
  }

  private dynTopGap(): number {
    const extraBtns: number = this.topBarCustomItemsForTab(1).length;
    if (extraBtns >= 2 && this.winWidthVp < 420) {
      return 5;
    }
    if (extraBtns > 0 && this.winWidthVp < 400) {
      return 5;
    }
    return this.winWidthVp < 360 ? 5 : (this.winWidthVp < 400 ? 6 : 8);
  }

  private dynTitleMaxWidth(): number {
    const extraBtns: number = this.topBarCustomItemsForTab(1).length;
    const extraW: number = extraBtns * (this.dynTopBtnSize() + this.dynTopGap());
    if (this.dynSelectedMid > 0) {
      return Math.max(76, Math.min(210, this.winWidthVp - Tokens.pagePad * 2 - 172 - extraW));
    }
    if (extraBtns > 0 && this.dynLoggedIn && this.winWidthVp < 420) {
      return extraBtns >= 2 ? 66 : 74;
    }
    return this.winWidthVp < 360 ? 86 : 120;
  }

  private mineTopBtnSize(): number {
    const extraBtns: number = this.topBarCustomItemsForTab(2).length;
    if (extraBtns >= 2 && this.winWidthVp < 400) {
      return 36;
    }
    return 40;
  }

  private mineTopIconSize(): number {
    return this.mineTopBtnSize() <= 36 ? 17 : 19;
  }

  private triggerDynLayoutCycle(): void {
    this.dynLayoutIconTick = this.dynLayoutIconTick < 0 ? 1 : (this.dynLayoutIconTick + 1);
    if (Motion.isFlagship(this.motionMode)) {
      this.dynLayoutSpinAngle += 180;
    }
    AppStorage.setOrCreate('dynCycleLayoutTick', Date.now());
  }

  @Builder
  homeTopBar() {
    Column({ space: 8 }) {
      Row() {
        // 左侧悬浮液态玻璃频道分段胶囊（支持自定义 1~5 个标签与顺序，以及铺满/标准/紧凑/迷你四档宽度，窄屏且顶栏扩展多钮时自动横滑防挤压）
        Row() {
          ForEach([this.homeTabsKey], (_tabKey: string) => {
            SlidingSegment({
              options: this.homeTabOptions(),
              selected: resolveEffectiveHomeTab(this.homeActiveTab, this.enabledHomeTabIds()),
              dragProgress: this.homeTabDragProgress,
              compact: true,
              floatingGlass: true,
              scrollable: this.homeTopCapsuleScrollable(),
              capsuleWidth: this.homeTopCapsuleWidth(),
              equalWidth: this.homeTopCapsuleEqualWidth(),
              sizePreset: this.homeTopSizePreset(),
              onSelect: (id: string) => {
                this.homeActiveTab = id;
              }
            })
          }, (tabKey: string) => 'home_seg_' + tabKey)
        }
        .id('shell_home_tabs_capsule')
        .constraintSize({ maxWidth: this.homeTopCapsuleWidth() })

        Blank(0)
          .hitTestBehavior(HitTestMode.None)

        // 右上角独立悬浮操作组（切列按钮 + 顶栏自定义扩展入口 + 隐藏「我的」时的兜底设置按钮）
        Row({ space: this.homeTopBtnGap() }) {
          Stack({ alignContent: Alignment.Center }) {
            if (this.shouldShowHomeLayoutSwitch()) {
              GlassSymbolButton({
                symbol: this.colIconRes(),
                label: '切换列数',
                btnSize: this.homeTopBtnSize(),
                iconSize: this.homeTopIconSize(),
                spinAngle: this.layoutSpinAngle,
                replaceTrigger: this.layoutIconTick,
                onTap: () => {
                  this.layoutIconTick = this.layoutIconTick < 0 ? 1 : (this.layoutIconTick + 1);
                  if (Motion.isFlagship(this.motionMode)) {
                    this.layoutSpinAngle += 180;
                  }
                  AppStorage.setOrCreate('homeCycleLayoutTick', Date.now());
                }
              })
                .transition(
                  TransitionEffect.OPACITY.animation(Motion.fadeOpts(160, this.animationSpeed))
                    .combine(TransitionEffect.scale({ x: 0.88, y: 0.88 }).animation(Motion.flagshipSnappy(0, this.animationSpeed)))
                )
            }
          }
          .width(this.homeTopBtnSize())
          .height(this.homeTopBtnSize())
          .hitTestBehavior(HitTestMode.Transparent)

          if (this.topBarCustomItemsForTab(0).length > 0) {
            this.customTopBarActions(0)
          }
        }
        .margin({ left: this.homeTopBtnGap() })
        .alignItems(VerticalAlign.Center)
        .hitTestBehavior(HitTestMode.Transparent)
      }
      .width('100%')
      .hitTestBehavior(HitTestMode.Transparent)
      .alignItems(VerticalAlign.Center)

      // 二级子分区独立悬浮玻璃条（Stack 同位淡入淡出，切频道时零垂直抖动，全内联响应式渲染）
      Stack({ alignContent: Alignment.TopStart }) {
        if (this.homeActiveTab === 'hot') {
          Row() {
            SlidingSegment({
              options: HOT_SUB_TABS,
              selected: this.homeHotSub,
              compact: true,
              floatingGlass: true,
              sizePreset: this.subBarSizePreset(),
              onSelect: (id: string) => {
                this.homeHotSub = id;
              }
            })
          }
          .width('100%')
          .hitTestBehavior(HitTestMode.Transparent)
          .transition(TransitionEffect.OPACITY.animation(Motion.fadeOpts(160, this.animationSpeed)))
        }
        if (this.homeActiveTab === 'bangumi') {
          Row() {
            SlidingSegment({
              options: BANGUMI_SUB_TABS,
              selected: String(this.homeBangumiType),
              compact: true,
              floatingGlass: true,
              scrollable: true,
              onSelect: (id: string) => {
                const nextNum: number = Number(id);
                if (Number.isFinite(nextNum) && this.homeBangumiType !== nextNum) {
                  this.homeBangumiType = nextNum;
                }
              }
            })
          }
          .width('100%')
          .hitTestBehavior(HitTestMode.Transparent)
          .transition(TransitionEffect.OPACITY.animation(Motion.fadeOpts(160, this.animationSpeed)))
        }
        if (this.homeActiveTab === 'rank') {
          Row() {
            SlidingSegment({
              options: RANK_PARTITIONS,
              selected: String(this.homeRankRid),
              compact: true,
              floatingGlass: true,
              scrollable: true,
              onSelect: (id: string) => {
                const nextNum: number = Number(id);
                if (Number.isFinite(nextNum) && this.homeRankRid !== nextNum) {
                  this.homeRankRid = nextNum;
                }
              }
            })
          }
          .width('100%')
          .hitTestBehavior(HitTestMode.Transparent)
          .transition(TransitionEffect.OPACITY.animation(Motion.fadeOpts(160, this.animationSpeed)))
        }
        if (this.homeActiveTab === 'live') {
          Row() {
            SlidingSegment({
              options: LIVE_AREAS,
              selected: String(this.homeLiveAreaId),
              compact: true,
              floatingGlass: true,
              scrollable: true,
              onSelect: (id: string) => {
                const nextNum: number = Number(id);
                if (Number.isFinite(nextNum) && this.homeLiveAreaId !== nextNum) {
                  this.homeLiveAreaId = nextNum;
                }
              }
            })
          }
          .width('100%')
          .hitTestBehavior(HitTestMode.Transparent)
          .transition(TransitionEffect.OPACITY.animation(Motion.fadeOpts(160, this.animationSpeed)))
        }
        if (this.homeActiveTab === HOME_TAB_ZONE) {
          Row() {
            SlidingSegment({
              options: this.zoneSubOptions(),
              selected: String(this.homeZoneTid),
              compact: true,
              floatingGlass: true,
              scrollable: true,
              onSelect: (id: string) => {
                const nextNum: number = Number(id);
                if (Number.isFinite(nextNum) && this.homeZoneTid !== nextNum) {
                  this.homeZoneTid = nextNum;
                }
              }
            })
          }
          .id('shell_home_zone_sub_bar')
          .width('100%')
          .hitTestBehavior(HitTestMode.Transparent)
          .transition(TransitionEffect.OPACITY.animation(Motion.fadeOpts(160, this.animationSpeed)))
        }
      }
      .width('100%')
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .hitTestBehavior(HitTestMode.Transparent)
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  dynamicTopBar() {
    Row({ space: this.dynTopGap() }) {
      // 左侧悬浮标题胶囊（选中特定 UP 主时显示名称并支持一键回到全部关注）
      Row() {
        FloatingTitlePill({
          title: this.dynSelectedMid > 0 && this.dynSelectedUpName !== '' ? this.dynSelectedUpName : '动态',
          subtitle: this.dynSelectedMid > 0 ? '返回全部' : '',
          dotColor: this.dynLoggedIn ? this.pal.accent : this.pal.dim2,
          maxWidthVp: this.dynTitleMaxWidth(),
          clickable: this.dynSelectedMid > 0,
          onTap: () => {
            if (this.dynSelectedMid > 0) {
              const prevTick: number = AppStorage.get<number>('dynResetUpTick') ?? 0;
              AppStorage.setOrCreate('dynResetUpTick', Math.max(Date.now(), prevTick + 1));
            }
          }
        })
      }
      .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
      .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_LEFT_DELAY, this.motionMode, this.animationSpeed) : null)
      .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_LEFT_X : 0 })
      .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_LEFT_DELAY, this.motionMode, this.animationSpeed) : null)

      Blank()
        .hitTestBehavior(HitTestMode.None)

      if (this.dynSelectedMid === 0 && this.dynLoggedIn) {
        Row({ space: this.dynTopGap() }) {
          SlidingSegment({
            options: DYN_FILTER_TABS,
            selected: this.dynFilterType,
            compact: true,
            floatingGlass: true,
            sizePreset: this.subBarSizePreset(),
            onSelect: (id: string) => {
              this.dynFilterType = id;
            }
          })
          GlassSymbolButton({
            symbol: $r('sys.symbol.plus'),
            label: '发动态',
            btnSize: this.dynTopBtnSize(),
            iconSize: this.dynTopIconSize(),
            onTap: () => {
              AppStorage.setOrCreate('dynComposeTick', Date.now());
            }
          })
          GlassSymbolButton({
            symbol: this.dynColIconRes(),
            label: '切换动态布局',
            btnSize: this.dynTopBtnSize(),
            iconSize: this.dynTopIconSize(),
            spinAngle: this.dynLayoutSpinAngle,
            replaceTrigger: this.dynLayoutIconTick,
            onTap: () => {
              this.triggerDynLayoutCycle();
            }
          })
          if (this.topBarCustomItemsForTab(1).length > 0) {
            this.customTopBarActions(1)
          }
        }
        .alignItems(VerticalAlign.Center)
        .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_RIGHT_OUTER_DELAY, this.motionMode, this.animationSpeed) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_RIGHT_OUTER_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_RIGHT_OUTER_DELAY, this.motionMode, this.animationSpeed) : null)
      } else if (this.dynSelectedMid > 0) {
        Row({ space: this.dynTopGap() }) {
          FloatingTextPill({
            label: '全部动态',
            leadingSymbol: $r('sys.symbol.chevron_left'),
            accentText: true,
            onTap: () => {
              const prevTick: number = AppStorage.get<number>('dynResetUpTick') ?? 0;
              AppStorage.setOrCreate('dynResetUpTick', Math.max(Date.now(), prevTick + 1));
            }
          })
          GlassSymbolButton({
            symbol: this.dynColIconRes(),
            label: '切换动态布局',
            btnSize: this.dynTopBtnSize(),
            iconSize: this.dynTopIconSize(),
            spinAngle: this.dynLayoutSpinAngle,
            replaceTrigger: this.dynLayoutIconTick,
            onTap: () => {
              this.triggerDynLayoutCycle();
            }
          })
          if (this.topBarCustomItemsForTab(1).length > 0) {
            this.customTopBarActions(1)
          }
        }
        .alignItems(VerticalAlign.Center)
      } else if (this.topBarCustomItemsForTab(1).length > 0) {
        Row({ space: this.dynTopGap() }) {
          this.customTopBarActions(1)
        }
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .hitTestBehavior(HitTestMode.Transparent)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  mineTopBar() {
    Row({ space: 10 }) {
      // 左侧悬浮标题胶囊（带登录/等级状态圆点）
      Row() {
        FloatingTitlePill({
          title: '我的',
          subtitle: '',
          dotColor: this.mineLoggedIn ? '#10B981' : this.pal.dim2,
          maxWidthVp: 112,
          clickable: true,
          onTap: () => {
            AppStorage.setOrCreate('mineProfileTapTick', Date.now());
          }
        })
      }
      .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
      .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_LEFT_DELAY, this.motionMode, this.animationSpeed) : null)
      .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_LEFT_X : 0 })
      .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_LEFT_DELAY, this.motionMode, this.animationSpeed) : null)

      Blank()
        .hitTestBehavior(HitTestMode.None)

      if (this.topBarCustomItemsForTab(2).length > 0) {
        Row({ space: this.topBarCustomItemsForTab(2).length >= 2 ? 6 : 8 }) {
          this.customTopBarActions(2)
        }
        .alignItems(VerticalAlign.Center)
        .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_RIGHT_INNER_DELAY, this.motionMode, this.animationSpeed) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_RIGHT_INNER_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_RIGHT_INNER_DELAY, this.motionMode, this.animationSpeed) : null)
      }

      Row() {
        FloatingTextPill({
          label: '问小行',
          leadingSymbol: $r('sys.symbol.AI_message'),
          accentText: true,
          onTap: () => {
            this.stack.pushPathByName('xiaoxing_assistant', null);
          }
        })
      }
      .id('shell_mine_xiaoxing_btn')
      .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
      .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_RIGHT_INNER_DELAY, this.motionMode, this.animationSpeed) : null)
      .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_RIGHT_INNER_X : 0 })
      .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_RIGHT_INNER_DELAY, this.motionMode, this.animationSpeed) : null)

      if (!this.hideMessageEntry && (!this.simpleSettingsMode || this.simpleMineShowMessage)) {
        Row() {
          GlassSymbolButton({
            symbol: $r('sys.symbol.bell'),
            label: '消息中心',
            btnSize: this.mineTopBtnSize(),
            iconSize: this.mineTopIconSize(),
            badgeCount: this.mineUnreadMsg,
            onTap: () => {
              this.stack.pushPathByName('messages', null);
            }
          })
        }
        .id('shell_mine_msg_btn')
        .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_RIGHT_INNER_DELAY, this.motionMode, this.animationSpeed) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_RIGHT_INNER_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_RIGHT_INNER_DELAY, this.motionMode, this.animationSpeed) : null)
      }

      Row() {
        GlassSymbolButton({
          symbol: $r('sys.symbol.gearshape'),
          label: '设置',
          btnSize: this.mineTopBtnSize(),
          iconSize: this.mineTopIconSize(),
          onTap: () => {
            this.stack.pushPathByName('settings', null);
          }
        })
      }
      .id('shell_mine_settings_btn')
      .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
      .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_RIGHT_OUTER_DELAY, this.motionMode, this.animationSpeed) : null)
      .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_RIGHT_OUTER_X : 0 })
      .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_RIGHT_OUTER_DELAY, this.motionMode, this.animationSpeed) : null)
    }
    .width('100%')
    .hitTestBehavior(HitTestMode.Transparent)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  listenTopBar() {
    Row({ space: 10 }) {
      Row() {
        SlidingSegment({
          options: LISTEN_SUB_TABS,
          selected: this.listenActiveSub,
          compact: true,
          floatingGlass: true,
          scrollable: this.listenTopCapsuleWidth() < 176,
          capsuleWidth: this.listenTopCapsuleWidth(),
          equalWidth: this.listenTopCapsuleWidth() >= 176,
          sizePreset: this.listenTopCapsuleWidth() < 194 ? 'mini' : this.normalizedTopBarWidth(),
          onSelect: (id: string) => {
            this.listenActiveSub = id;
          }
        })
      }
      .constraintSize({ maxWidth: this.listenTopCapsuleWidth() })

      Blank(0)
        .hitTestBehavior(HitTestMode.None)

      Row({ space: this.topBarCustomItemsForTab(3).length >= 2 ? 6 : 8 }) {
        if (this.audioActive) {
          GlassSymbolButton({
            symbol: this.audioPlaying ? $r('sys.symbol.music_fill') : $r('sys.symbol.headphones'),
            label: '打开全屏音乐台',
            btnSize: this.homeTopBtnSize(),
            iconSize: this.homeTopIconSize(),
            onTap: () => {
              AppStorage.setOrCreate('audioPlayerSheetOpen', true);
            }
          })
        }
        GlassSymbolButton({
          symbol: $r('sys.symbol.magnifyingglass'),
          label: '搜歌与播客',
          btnSize: this.homeTopBtnSize(),
          iconSize: this.homeTopIconSize(),
          onTap: () => {
            AppStorage.setOrCreate('listenSearchFocusTick', Date.now());
          }
        })
        if (this.topBarCustomItemsForTab(3).length > 0) {
          this.customTopBarActions(3)
        }
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .hitTestBehavior(HitTestMode.Transparent)
    .alignItems(VerticalAlign.Center)
  }

  private hasActiveSubRow(): boolean {
    return this.shellTab === 0 && homeTabHasSubBar(this.homeActiveTab);
  }

  private isTopBarCollapsed(): boolean {
    return (this.shellTab === 0 || this.shellTab === 1 || this.shellTab === 3) && this.topBarAutoHide && this.topBarHidden;
  }

  private topBarHideAnim(): AnimateParam {
    if (this.isTopBarCollapsed()) {
      return Motion.isFlagship(this.motionMode)
        ? Motion.flagshipSpring(0, this.animationSpeed)
        : Motion.readingOpts(this.animationSpeed);
    }
    return Motion.isFlagship(this.motionMode)
      ? Motion.baseElastic(0, this.animationSpeed)
      : Motion.flagshipSnappy(0, this.animationSpeed);
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (this.topBarMaskStyle !== 'none') {
        TopGradientBlurBackdrop({
          maskHeightVp: FloatingBarSpec.topMaskHeightVp(this.topInset, this.hasActiveSubRow()),
          topInset: this.topInset,
          doubleRow: this.hasActiveSubRow(),
          immersive: false,
          stickyScrolled: this.shellTopBarScrolled
        })
          .zIndex(0)
          .animation(null)
          .opacity(this.isTopBarCollapsed() ? 0 : 1)
          .animation(this.topBarHideAnim())
          .hitTestBehavior(HitTestMode.None)
      }

      // 各主标签顶栏首次访问后保活显隐，彻底消除切页销毁/重建原生 ImmersiveMaterial 玻璃胶囊引发的卡顿
      Stack({ alignContent: Alignment.TopStart }) {
        if (this.visitedHomeBar || this.shellTab === 0) {
          Column() {
            this.homeTopBar()
          }
          .width('100%')
          .hitTestBehavior(HitTestMode.Transparent)
          .visibility(this.shellTab === 0 ? Visibility.Visible : Visibility.None)
        }
        if (this.visitedDynBar || this.shellTab === 1) {
          Column() {
            this.dynamicTopBar()
          }
          .width('100%')
          .hitTestBehavior(HitTestMode.Transparent)
          .visibility(this.shellTab === 1 ? Visibility.Visible : Visibility.None)
        }
        if (this.visitedListenBar || this.shellTab === 3) {
          Column() {
            this.listenTopBar()
          }
          .width('100%')
          .hitTestBehavior(HitTestMode.Transparent)
          .visibility(this.shellTab === 3 ? Visibility.Visible : Visibility.None)
        }
        if (this.visitedMineBar || (this.shellTab !== 0 && this.shellTab !== 1 && this.shellTab !== 3)) {
          Column() {
            this.mineTopBar()
          }
          .width('100%')
          .hitTestBehavior(HitTestMode.Transparent)
          .visibility((this.shellTab !== 0 && this.shellTab !== 1 && this.shellTab !== 3) ? Visibility.Visible : Visibility.None)
        }
      }
      .width('100%')
      .padding({
        left: resolvePagePad(this.winWidthVp),
        right: resolvePagePad(this.winWidthVp),
        top: FloatingBarSpec.titleTopPad(this.topInset),
        bottom: 8
      })
      .backgroundColor(Color.Transparent)
      .zIndex(1)
      .hitTestBehavior(HitTestMode.Transparent)
      .animation(null)
      .translate({ y: this.isTopBarCollapsed() ? -20 : 0 })
      .opacity(this.isTopBarCollapsed() ? 0 : 1)
      .animation(this.topBarHideAnim())
    }
    .width('100%')
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
