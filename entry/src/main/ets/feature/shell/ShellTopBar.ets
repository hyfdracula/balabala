import { BREAKPOINT_MD_END, resolveEffectiveDynLayout, resolvePagePad } from '../../common/Adaptive';
import { pushFreshStoryRoute } from '../../common/NavRouteHelper';
import {
  FloatingBarSpec,
  FloatingTextPill,
  FloatingTitlePill,
  GlassSymbolButton,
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
import {
  isBottomAudioMiniBarOccupying,
  isShellDockAutoCollapsed,
  resolveShellViewportBottomInsetVp
} from '../../common/SafeAreaReservePolicy';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { StorageKeys } from '../../common/StorageKeys';
import { buildTabReselectTick } from '../../common/TabReselectRefreshPolicy';
import {
  shouldForceRevealTopBarForLayout,
  SUB_PAGE_TOP_BAR_SUPPRESS_MS,
  SubPageTopBarScrollAction,
  SubPageTopBarScrollTracker
} from '../../common/SubPageTopBarPolicy';
import { isShellSideRailActive, TABLET_NAV_MODE_BOTTOM } from '../../common/TabletNavPolicy';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette } from '../../common/Tokens';
import { StoryRouteParam } from '../../common/Types';
import { DynamicUnreadCoordinator } from '../dynamic/DynamicUnreadCoordinator';
import {
  DynamicTopBarLayout,
  ListenTopBarLayout,
  MineTopBarLayout,
  resolveDynamicTopBarLayout,
  resolveListenTopBarLayout,
  resolveMineTopBarLayout
} from './ShellTopBarLayoutPolicy';
import {
  DEFAULT_HOME_TABS_KEY,
  HOME_TAB_ZONE,
  HomeTabId,
  HomeTopCapsuleLayout,
  homeTabHasSubBar,
  homeTabLabel,
  isBangumiStyleHomeTab,
  parseHomeTabsKey,
  resolveEffectiveHomeTab,
  resolveHomeTopCapsuleLayout
} from '../home/HomeTabsConfig';
import {
  BANGUMI_SUB_SPECS,
  DEFAULT_LIVE_AREA_ORDER_KEY,
  HOT_SUB_SPECS,
  HomeSubSpec,
  parseLiveAreaOrderKey,
  RANK_SUB_SPECS,
  liveSubSpecsFor
} from '../home/HomeSubChannelRules';
import {
  DEFAULT_HOME_ZONE_PINNED_KEY,
  buildZoneSubBarOptions,
  parseHomeZonePinnedKey,
  zoneTidSupportsLayoutSwitch
} from '../home/HomeZonePinConfig';

function subSpecsToSegments(specs: HomeSubSpec[]): SegmentOption[] {
  const out: SegmentOption[] = [];
  for (let i = 0; i < specs.length; i++) {
    out.push({ id: specs[i].key, label: specs[i].label });
  }
  return out;
}

const HOT_SUB_TABS: SegmentOption[] = subSpecsToSegments(HOT_SUB_SPECS);
const BANGUMI_SUB_TABS: SegmentOption[] = subSpecsToSegments(BANGUMI_SUB_SPECS);
const RANK_PARTITIONS: SegmentOption[] = subSpecsToSegments(RANK_SUB_SPECS);

const DYN_FILTER_TABS: SegmentOption[] = [
  { id: 'all', label: '全部' },
  { id: 'video', label: '视频' },
  { id: 'article', label: '专栏' }
];

const LISTEN_SUB_TABS: SegmentOption[] = [
  { id: 'music', label: '发现' },
  { id: 'playlist', label: '歌单' },
  { id: 'queue', label: '听单' },
  { id: 'radio', label: '电台' },
  { id: 'sources', label: '来源' }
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

  /** 收起底栏会扩展视口。若扩展后马上命中短页强制显露条件，保持原布局，避免来回跳动。 */
  private wouldRevealAfterCollapse(viewportH: number, contentH: number): boolean {
    const winH: number = AppStorage.get<number>(StorageKeys.WIN_HEIGHT_VP) ?? 0;
    if (winH <= viewportH || !shouldForceRevealTopBarForLayout(winH, contentH) ||
      AppStorage.get<boolean>(StorageKeys.DOCK_HIDDEN) === true) {
      return false;
    }
    const canCollapse: boolean = isShellDockAutoCollapsed(
      AppStorage.get<boolean>(StorageKeys.DOCK_AUTO_HIDE) === true,
      AppStorage.get<boolean>(StorageKeys.DOCK_ALWAYS_SHOW) === true,
      true,
      AppStorage.get<number>(StorageKeys.SHELL_TAB) ?? 0
    );
    if (!canCollapse || isShellSideRailActive(
      AppStorage.get<string>(StorageKeys.TABLET_NAV_MODE) ?? TABLET_NAV_MODE_BOTTOM,
      AppStorage.get<number>(StorageKeys.WIN_WIDTH_VP) ?? 390
    )) {
      return false;
    }
    const audio: boolean = isBottomAudioMiniBarOccupying(
      AppStorage.get<boolean>(StorageKeys.AUDIO_ACTIVE) === true,
      AppStorage.get<boolean>(StorageKeys.AUDIO_PLAYER_SHEET_OPEN) === true,
      AppStorage.get<boolean>(StorageKeys.AUDIO_MINI_RIGHT_MODE) === true
    );
    const remaining: number = resolveShellViewportBottomInsetVp(
      AppStorage.get<number>(StorageKeys.BOTTOM_INSET) ?? 20, 0, 0, true, false, audio, 0,
      AppStorage.get<string>(StorageKeys.BOTTOM_BAR_MASK_STYLE) ?? 'none'
    );
    return winH - remaining > viewportH && shouldForceRevealTopBarForLayout(winH - remaining, contentH);
  }

  /** 返回值：1 = 隐藏悬浮栏，-1 = 恢复悬浮栏，0 = 保持不变 */
  onScroll(y: number, viewportH: number, contentH: number, scrollState: ScrollState, shellTailVp: number = 0): number {
    // 同时扣除列表末尾的避让量，滚动范围不变，短页判断仍按无遮挡的视口与内容高度计算。
    const visibleH: number = Math.max(0, viewportH - shellTailVp);
    const bodyH: number = Math.max(0, contentH - shellTailVp);
    const act: SubPageTopBarScrollAction = this.inner.onScroll(y, visibleH, bodyH, scrollState !== ScrollState.Idle);
    if (act === 'hide') {
      return this.wouldRevealAfterCollapse(visibleH, bodyH) ? 0 : 1;
    }
    if (act === 'show') {
      return -1;
    }
    return 0;
  }
}

/**
 * 主外壳四页签悬浮顶栏（挂载于根 Navigation.title(..., BarStyle.STACK) 作用域内）：
 * - 默认在滚过标题起点后淡入主题色底衬，其他遮罩样式沿用各自的材质策略；
 * - 所有悬浮胶囊与圆形操作钮均处于 Navigation 标题栏原生作用域，100% 生效 API 26 硬件 ImmersiveMaterial 液态玻璃折射。
 */
@Component
export struct ShellTopBar {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink(StorageKeys.TITLE_BTN_RIGHT_RESERVE_VP) titleBtnRightReserveVp: number = 0;
  @StorageLink(StorageKeys.EFFECTIVE_FONT_SCALE) effectiveFontScale: number = 1.0;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('pureBlackDark') pureBlackDark: boolean = false;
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
  @StorageLink(StorageKeys.HOME_ZONE_PINNED_KEY) homeZonePinnedKey: string = DEFAULT_HOME_ZONE_PINNED_KEY;
  @StorageLink(StorageKeys.HOME_LIVE_AREA_ORDER_KEY) homeLiveAreaOrderKey: string = DEFAULT_LIVE_AREA_ORDER_KEY;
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
  private liveAreaOptionsCacheKey: string = '';
  private liveAreaOptionsCache: SegmentOption[] = [];
  private sweepTimer: number = -1;
  private deferredPushTimer: number = -1;
  private readonly topSearchNodeId: string = HeroTransition.allocId('top_search');
  private readonly dynTopScroller: Scroller = new Scroller();
  private readonly mineTopScroller: Scroller = new Scroller();
  private readonly listenTopScroller: Scroller = new Scroller();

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
    if (tabTag === 3) {
      return this.listenTopBtnSize();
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
    if (tabTag === 3) {
      return this.listenTopIconSize();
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
      winWidthVp: Math.max(240, this.winWidthVp - this.titleBtnRightReserveVp),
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
    return buildZoneSubBarOptions(parseHomeZonePinnedKey(this.homeZonePinnedKey), this.homeZoneTid);
  }

  private liveAreaOptions(): SegmentOption[] {
    if (this.liveAreaOptionsCacheKey === this.homeLiveAreaOrderKey) {
      return this.liveAreaOptionsCache;
    }
    const specs: HomeSubSpec[] = liveSubSpecsFor(parseLiveAreaOrderKey(this.homeLiveAreaOrderKey));
    const out: SegmentOption[] = [];
    for (let i = 0; i < specs.length; i++) {
      // 直播分区以数字 numId 作为选中标识（含自定义子分区），避免 "g_86" 等本地 key 无法被 Number 解析导致点击失效
      out.push({ id: String(specs[i].numId), label: specs[i].label });
    }
    this.liveAreaOptionsCacheKey = this.homeLiveAreaOrderKey;
    this.liveAreaOptionsCache = out;
    return out;
  }

  private shouldShowHomeLayoutSwitch(): boolean {
    if (isBangumiStyleHomeTab(this.homeActiveTab)) {
      return false;
    }
    if (this.homeActiveTab === HOME_TAB_ZONE && !zoneTidSupportsLayoutSwitch(this.homeZoneTid)) {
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

  private listenLayoutSpec(): ListenTopBarLayout {
    return resolveListenTopBarLayout({
      winWidthVp: Math.max(240, this.winWidthVp - this.titleBtnRightReserveVp),
      pagePadVp: resolvePagePad(this.winWidthVp),
      topBarWidth: this.normalizedTopBarWidth(),
      audioActive: this.audioActive,
      extraBtnCount: this.topBarCustomItemsForTab(3).length,
      mdBreakpointVp: BREAKPOINT_MD_END,
      tabCount: LISTEN_SUB_TABS.length
    });
  }

  private listenTopCapsuleWidth(): number {
    return this.listenLayoutSpec().capsuleWidthVp;
  }

  private listenTopCapsuleScrollable(): boolean {
    return this.listenLayoutSpec().scrollable;
  }

  private listenTopCapsuleEqualWidth(): boolean {
    return this.listenLayoutSpec().equalWidth;
  }

  private listenTopSizePreset(): string {
    return this.listenLayoutSpec().sizePreset;
  }

  private listenTopBtnSize(): number {
    return this.listenLayoutSpec().btnSizeVp;
  }

  private listenTopIconSize(): number {
    return this.listenLayoutSpec().iconSizeVp;
  }

  private listenTopGap(): number {
    return this.listenLayoutSpec().gapVp;
  }

  private listenBarScrollable(): boolean {
    return this.listenLayoutSpec().barScrollable;
  }

  private dynLayoutSpec(): DynamicTopBarLayout {
    return resolveDynamicTopBarLayout({
      winWidthVp: Math.max(240, this.winWidthVp - this.titleBtnRightReserveVp),
      pagePadVp: resolvePagePad(this.winWidthVp),
      topBarWidth: this.normalizedTopBarWidth(),
      loggedIn: this.dynLoggedIn,
      selectedUp: this.dynSelectedMid > 0,
      extraBtnCount: this.topBarCustomItemsForTab(1).length,
      fontScale: this.effectiveFontScale
    });
  }

  private dynTopBtnSize(): number {
    return this.dynLayoutSpec().btnSizeVp;
  }

  private dynTopIconSize(): number {
    return this.dynLayoutSpec().iconSizeVp;
  }

  private dynTopGap(): number {
    return this.dynLayoutSpec().gapVp;
  }

  private dynTitleMaxWidth(): number {
    return this.dynLayoutSpec().titleMaxWidthVp;
  }

  private dynTitleHPad(): number {
    return this.dynLayoutSpec().titleHPadVp;
  }

  private dynTitleFontSize(): number {
    return this.dynLayoutSpec().titleFontSizeVp;
  }

  private dynTitleHeight(): number {
    return this.dynLayoutSpec().titleHeightVp;
  }

  private dynSegmentSizePreset(): string {
    return this.dynLayoutSpec().segmentSizePreset;
  }

  private dynSegmentMaxWidth(): number {
    return this.dynLayoutSpec().segmentMaxWidthVp;
  }

  private dynSegmentScrollable(): boolean {
    return this.dynLayoutSpec().segmentScrollable;
  }

  private dynTextPillHPad(): number {
    return this.dynLayoutSpec().textPillHPadVp;
  }

  private dynTextPillHeight(): number {
    return this.dynLayoutSpec().textPillHeightVp;
  }

  private dynBarScrollable(): boolean {
    return this.dynLayoutSpec().barScrollable;
  }

  private mineNativeMsgVisible(): boolean {
    return !this.hideMessageEntry && (!this.simpleSettingsMode || this.simpleMineShowMessage);
  }

  private mineLayoutSpec(): MineTopBarLayout {
    return resolveMineTopBarLayout({
      winWidthVp: Math.max(240, this.winWidthVp - this.titleBtnRightReserveVp),
      pagePadVp: resolvePagePad(this.winWidthVp),
      extraBtnCount: this.topBarCustomItemsForTab(2).length,
      hasNativeMsg: this.mineNativeMsgVisible(),
      fontScale: this.effectiveFontScale
    });
  }

  private mineTopBtnSize(): number {
    return this.mineLayoutSpec().btnSizeVp;
  }

  private mineTopIconSize(): number {
    return this.mineLayoutSpec().iconSizeVp;
  }

  private mineTopGap(): number {
    return this.mineLayoutSpec().gapVp;
  }

  private mineTitleMaxWidth(): number {
    return this.mineLayoutSpec().titleMaxWidthVp;
  }

  private mineTitleHPad(): number {
    return this.mineLayoutSpec().titleHPadVp;
  }

  private mineTitleFontSize(): number {
    return this.mineLayoutSpec().titleFontSizeVp;
  }

  private mineTitleHeight(): number {
    return this.mineLayoutSpec().titleHeightVp;
  }

  private mineXiaoxingHPad(): number {
    return this.mineLayoutSpec().xiaoxingHPadVp;
  }

  private mineXiaoxingHeight(): number {
    return this.mineLayoutSpec().xiaoxingHeightVp;
  }

  private mineBarScrollable(): boolean {
    return this.mineLayoutSpec().barScrollable;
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
      .padding({ right: this.titleBtnRightReserveVp })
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
          Row({ space: 8 }) {
            Row() {
              SlidingSegment({
                options: this.liveAreaOptions(),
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
            .layoutWeight(1)
            .constraintSize({ maxWidth: '100%' })

            Row() {
              GlassSymbolButton({
                symbol: $r('sys.symbol.slider_horizontal_2'),
                label: '管理直播分区',
                btnSize: 32,
                iconSize: 15,
                inMaterialScope: true,
                onTap: () => {
                  AppStorage.setOrCreate('liveAreaManageTick', Date.now());
                }
              })
            }
            .id('home_live_area_manage_btn')
            .width(32)
            .height(32)
            .flexShrink(0)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .hitTestBehavior(HitTestMode.Transparent)
          .transition(TransitionEffect.OPACITY.animation(Motion.fadeOpts(160, this.animationSpeed)))
        }
        if (this.homeActiveTab === HOME_TAB_ZONE) {
          Row() {
            ForEach([this.homeZonePinnedKey], (_pinKey: string) => {
              SlidingSegment({
                options: this.zoneSubOptions(),
                selected: String(this.homeZoneTid),
                compact: true,
                floatingGlass: true,
                scrollable: true,
                sizePreset: this.subBarSizePreset(),
                onSelect: (id: string) => {
                  const nextNum: number = Number(id);
                  if (Number.isFinite(nextNum) && this.homeZoneTid !== nextNum) {
                    this.homeZoneTid = nextNum;
                  }
                }
              })
            }, (pinKey: string) => 'zone_sub_seg_' + pinKey)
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
  dynamicTopBarRow() {
    Row() {
      // 左侧悬浮标题胶囊（选中特定 UP 主时显示名称并支持一键回到全部关注）
      Row() {
        FloatingTitlePill({
          title: this.dynSelectedMid > 0 && this.dynSelectedUpName !== '' ? this.dynSelectedUpName : '动态',
          subtitle: this.dynSelectedMid > 0 ? '返回全部' : '',
          dotColor: this.dynLoggedIn ? this.pal.accent : this.pal.dim2,
          maxWidthVp: this.dynTitleMaxWidth(),
          hPadVp: this.dynTitleHPad(),
          titleFontSizeVp: this.dynTitleFontSize(),
          pillHeightVp: this.dynTitleHeight(),
          clickable: this.dynSelectedMid > 0,
          onTap: () => {
            if (this.dynSelectedMid > 0) {
              const prevTick: number = AppStorage.get<number>('dynResetUpTick') ?? 0;
              AppStorage.setOrCreate('dynResetUpTick', Math.max(Date.now(), prevTick + 1));
            }
          }
        })
      }
      .id('shell_dyn_title_pill')
      .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
      .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_LEFT_DELAY, this.motionMode, this.animationSpeed) : null)
      .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_LEFT_X : 0 })
      .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_LEFT_DELAY, this.motionMode, this.animationSpeed) : null)

      if (!this.dynBarScrollable()) {
        Blank(0)
          .hitTestBehavior(HitTestMode.None)
      }

      if (this.dynSelectedMid === 0 && this.dynLoggedIn) {
        Row({ space: this.dynTopGap() }) {
          Row() {
            SlidingSegment({
              options: DYN_FILTER_TABS,
              selected: this.dynFilterType,
              compact: true,
              floatingGlass: true,
              scrollable: this.dynSegmentScrollable(),
              capsuleWidth: this.dynSegmentScrollable() ? this.dynSegmentMaxWidth() : 0,
              sizePreset: this.dynSegmentSizePreset(),
              onSelect: (id: string) => {
                this.dynFilterType = id;
              }
            })
          }
          .id('shell_dyn_filter_capsule')
          .constraintSize(this.dynSegmentMaxWidth() > 0 ? { maxWidth: this.dynSegmentMaxWidth() } : {})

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
        .margin({ left: this.dynTopGap() })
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
            hPadVp: this.dynTextPillHPad(),
            pillHeightVp: this.dynTextPillHeight(),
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
        .margin({ left: this.dynTopGap() })
        .alignItems(VerticalAlign.Center)
      } else if (this.topBarCustomItemsForTab(1).length > 0) {
        Row({ space: this.dynTopGap() }) {
          this.customTopBarActions(1)
        }
        .margin({ left: this.dynTopGap() })
        .alignItems(VerticalAlign.Center)
      }
    }
    .width(this.dynBarScrollable() ? undefined : '100%')
    .constraintSize(this.dynBarScrollable() ? { minWidth: '100%' } : {})
    .padding(this.dynBarScrollable()
      ? { right: 2 + this.titleBtnRightReserveVp }
      : { right: this.titleBtnRightReserveVp })
    .hitTestBehavior(HitTestMode.Transparent)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  dynamicTopBar() {
    if (this.dynBarScrollable()) {
      Scroll(this.dynTopScroller) {
        this.dynamicTopBarRow()
      }
      .id('shell_dyn_top_scroll')
      .align(Alignment.Start)
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .width('100%')
      .padding({ top: 6, bottom: 6 })
      .margin({ top: -6, bottom: -6 })
      .hitTestBehavior(HitTestMode.Transparent)
    } else {
      this.dynamicTopBarRow()
    }
  }

  @Builder
  mineTopBarRow() {
    Row() {
      // 左侧悬浮标题胶囊（带登录/等级状态圆点）
      Row() {
        FloatingTitlePill({
          title: '我的',
          subtitle: '',
          dotColor: this.mineLoggedIn ? '#10B981' : this.pal.dim2,
          maxWidthVp: this.mineTitleMaxWidth(),
          hPadVp: this.mineTitleHPad(),
          titleFontSizeVp: this.mineTitleFontSize(),
          pillHeightVp: this.mineTitleHeight(),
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

      if (!this.mineBarScrollable()) {
        Blank(0)
          .hitTestBehavior(HitTestMode.None)
      }

      Row({ space: this.mineTopGap() }) {
        if (this.topBarCustomItemsForTab(2).length > 0) {
          Row({ space: this.mineTopGap() }) {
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
            hPadVp: this.mineXiaoxingHPad(),
            pillHeightVp: this.mineXiaoxingHeight(),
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

        if (this.mineNativeMsgVisible()) {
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
      .margin({ left: this.mineTopGap() })
      .alignItems(VerticalAlign.Center)
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width(this.mineBarScrollable() ? undefined : '100%')
    .constraintSize(this.mineBarScrollable() ? { minWidth: '100%' } : {})
    .padding(this.mineBarScrollable()
      ? { right: 2 + this.titleBtnRightReserveVp }
      : { right: this.titleBtnRightReserveVp })
    .hitTestBehavior(HitTestMode.Transparent)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  mineTopBar() {
    if (this.mineBarScrollable()) {
      Scroll(this.mineTopScroller) {
        this.mineTopBarRow()
      }
      .id('shell_mine_top_scroll')
      .align(Alignment.Start)
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .width('100%')
      .padding({ top: 6, bottom: 6 })
      .margin({ top: -6, bottom: -6 })
      .hitTestBehavior(HitTestMode.Transparent)
    } else {
      this.mineTopBarRow()
    }
  }

  @Builder
  listenTopBarRow() {
    Row() {
      Row() {
        SlidingSegment({
          options: LISTEN_SUB_TABS,
          selected: this.listenActiveSub,
          compact: true,
          floatingGlass: true,
          scrollable: this.listenTopCapsuleScrollable(),
          capsuleWidth: this.listenTopCapsuleWidth(),
          equalWidth: this.listenTopCapsuleEqualWidth(),
          sizePreset: this.listenTopSizePreset(),
          onSelect: (id: string) => {
            this.listenActiveSub = id;
          }
        })
      }
      .id('listen_top_tabs_capsule')
      .constraintSize({ maxWidth: this.listenTopCapsuleWidth() })

      if (!this.listenBarScrollable()) {
        Blank(0)
          .hitTestBehavior(HitTestMode.None)
      }

      Row({ space: this.listenTopGap() }) {
        if (this.audioActive) {
          GlassSymbolButton({
            symbol: this.audioPlaying ? $r('sys.symbol.music_fill') : $r('sys.symbol.headphones'),
            label: '打开全屏音乐台',
            btnSize: this.listenTopBtnSize(),
            iconSize: this.listenTopIconSize(),
            onTap: () => {
              AppStorage.setOrCreate('audioPlayerSheetOpen', true);
            }
          })
        }
        GlassSymbolButton({
          symbol: $r('sys.symbol.magnifyingglass'),
          label: '搜歌与播客',
          btnSize: this.listenTopBtnSize(),
          iconSize: this.listenTopIconSize(),
          onTap: () => {
            AppStorage.setOrCreate('listenSearchFocusTick', Date.now());
          }
        })
        if (this.topBarCustomItemsForTab(3).length > 0) {
          this.customTopBarActions(3)
        }
      }
      .margin({ left: this.listenTopGap() })
      .alignItems(VerticalAlign.Center)
    }
    .width(this.listenBarScrollable() ? undefined : '100%')
    .constraintSize(this.listenBarScrollable() ? { minWidth: '100%' } : {})
    .padding(this.listenBarScrollable()
      ? { right: 2 + this.titleBtnRightReserveVp }
      : { right: this.titleBtnRightReserveVp })
    .hitTestBehavior(HitTestMode.Transparent)
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  listenTopBar() {
    if (this.listenBarScrollable()) {
      Scroll(this.listenTopScroller) {
        this.listenTopBarRow()
      }
      .id('shell_listen_top_scroll')
      .align(Alignment.Start)
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .width('100%')
      .padding({ top: 6, bottom: 6 })
      .margin({ top: -6, bottom: -6 })
      .hitTestBehavior(HitTestMode.Transparent)
    } else {
      this.listenTopBarRow()
    }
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
      TopGradientBlurBackdrop({
        maskHeightVp: FloatingBarSpec.topMaskHeightVp(this.topInset, this.hasActiveSubRow()),
        titleContentTopVp: FloatingBarSpec.contentTopPad(this.topInset, this.hasActiveSubRow()),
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
