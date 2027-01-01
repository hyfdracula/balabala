import { resolvePagePad } from '../../common/Adaptive';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from '../../common/Motion';
import { SafeArea } from '../../common/SafeArea';
import { HOME_NEIGHBOR_PREWARM_DELAY_MS } from '../../common/ScrollPerfRules';
import { StorageKeys } from '../../common/StorageKeys';
import { resolveTabReselectDecision } from '../../common/TabReselectRefreshPolicy';
import { Toast } from '../../common/Toast';
import { BangumiCardItem, VideoCardItem } from '../../common/Types';
import { HomeRcmdCache } from '../../core/storage/HomeRcmdCache';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { setDockHidden, setTopBarHidden } from '../shell/ShellTopBar';
import { resolveHomeFeedOuterPadH } from '../player/PlayerInfoBoxStylePolicy';
import { HomeLayoutCalc, MorphVideoCard } from './VideoCardView';
import { HomePaneBridge, HomeChannelPane } from './HomeFeedCanvas';
import {
  HOME_COVER_MARGIN_CUSTOM_DEFAULT,
  HOME_COVER_MARGIN_DEFAULT_VP,
  resolveHomeCoverMarginOverride
} from './HomeCoverMarginPolicy';
import {
  DEFAULT_LIVE_AREA_ORDER_KEY,
  isLiveAreaNumAvailable,
  parseLiveAreaOrderKey,
  shouldPrewarmHomeChannelPane
} from './HomeSubChannelRules';
import { LiveAreaManageSheet } from './HomeZonePinnedSheet';
import {
  DEFAULT_HOME_TABS,
  DEFAULT_HOME_TABS_KEY,
  HomeTabId,
  normalizeHomeTabs,
  parseHomeTabsKey,
  resolveEffectiveHomeTab,
  serializeHomeTabs
} from './HomeTabsConfig';


/**
 * 首页主视图：
 * - 五大内容流（推荐 / 热门 / 番剧 / 排行 / 直播）以原生 Swiper 同屏承接，支持实时跟手左右滑动切换与顶部点击平滑滑移，
 *   并与顶栏液态玻璃分段胶囊 1:1 进度联动；
 * - 右上角四态布局切换（长条 / 双列卡 / 三列卡 / 大封面）在当前激活频道执行确定性坐标 + 单树 MorphVideoCard
 *   一镜到底物理弹簧编排，同时非激活频道静默同步至新布局；
 * - 首屏冷启动快照秒开 + 真实空间距离波纹轻绽放，各频道独立保留滚动阅读位置。
 */
@Component
export struct HomeTabPage {
  @Prop shellTailVp: number = 0;
  @Consume('stack') stack: NavPathStack;
  @StorageLink('winWidthVp') @Watch('onWinWidthChange') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink(StorageKeys.APP_IN_BACKGROUND) @Watch('onHomeVisibilityDepChange') appInBackground: boolean = false;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('playerRouteActive') @Watch('onHomeVisibilityDepChange') playerRouteActive: boolean = false;
  @StorageLink('navStackDepth') @Watch('onHomeVisibilityDepChange') navStackDepth: number = 0;
  @StorageLink('homeColumns') homeColumns: number = 2;
  @StorageLink('homeLayout') @Watch('onExternalLayoutChange') homeLayout: string = 'grid2';
  @StorageLink('homeSwipeMode') homeSwipeMode: string = 'anti';
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('itemEnterAnim') itemEnterAnim: string = 'scale';
  @StorageLink('shellTab') @Watch('onShellTabChange') shellTab: number = 0;
  @StorageLink('homeEnterAnimPreviewTick') @Watch('onEnterAnimPreviewTick') homeEnterAnimPreviewTick: number = 0;
  @StorageLink('authRefreshTick') @Watch('onAuthRefresh') authRefreshTick: number = 0;
  @StorageLink('tabReselectTick') @Watch('onTabReselect') tabReselectTick: string = '';
  @StorageLink(StorageKeys.HOME_TABS_KEY) @Watch('onHomeTabsKeyChange') homeTabsKey: string = DEFAULT_HOME_TABS_KEY;
  @StorageLink('homeActiveTab') @Watch('onExternalHomeTab') syncedHomeTab: string = 'rcmd';
  @StorageLink('homeHotSub') @Watch('onExternalHotSub') syncedHotSub: string = 'popular';
  @StorageLink('homeBangumiType') @Watch('onExternalBangumiType') syncedBangumiType: number = 1;
  @StorageLink('homeRankRid') @Watch('onExternalRankRid') syncedRankRid: number = 0;
  @StorageLink('homeLiveAreaId') @Watch('onExternalLiveArea') syncedLiveAreaId: number = 0;
  @StorageLink(StorageKeys.HOME_LIVE_AREA_ORDER_KEY) @Watch('onLiveAreaOrderKeyChange')
  homeLiveAreaOrderKey: string = DEFAULT_LIVE_AREA_ORDER_KEY;
  @StorageLink('liveAreaManageTick') @Watch('onLiveAreaManageTick') liveAreaManageTick: number = 0;
  @StorageLink('homeZoneTid') @Watch('onExternalZoneTid') syncedZoneTid: number = 0;
  @StorageLink('homeCycleLayoutTick') @Watch('onCycleLayoutTick') homeCycleLayoutTick: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) @Watch('onInfoBoxStyleChange') playerInfoBoxStyle: string =
    PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.HOME_COVER_MARGIN_ENABLED) @Watch('onHomeCoverMarginChange')
  homeCoverMarginEnabled: boolean = HOME_COVER_MARGIN_CUSTOM_DEFAULT;
  @StorageLink(StorageKeys.HOME_COVER_MARGIN_VP) @Watch('onHomeCoverMarginChange')
  homeCoverMarginVp: number = HOME_COVER_MARGIN_DEFAULT_VP;

  // 通过 @Provide 向各频道根画布广播全局布局与容器几何参数（非激活子画布按需懒同步；属性名与子画布 @Provide 错开避免 ArkUI 140114 冲突）
  @Provide('homeLayoutMode') layoutMode: string = 'grid2';
  @Provide('homeRootFeedWidth') rootFeedWidthVp: number = 362;
  @Provide('homeRootWinWidth') rootWinWidthVp: number = 390;

  @State private activeTab: string = 'rcmd';
  @State private homeTabs: HomeTabId[] = DEFAULT_HOME_TABS.slice();
  @State private swiperEpochKey: string = DEFAULT_HOME_TABS_KEY;
  @State private neighborPrewarmReady: boolean = false;
  @State private liveAreaSheetOpen: boolean = false;

  private tabSwiperCtrl: SwiperController = new SwiperController();
  private tabSwiperInitIdx: number = 0;
  private paneBridges: Map<string, HomePaneBridge> = new Map<string, HomePaneBridge>();
  private tabItemsCache: Map<string, VideoCardItem[]> = new Map<string, VideoCardItem[]>();
  private bangumiCache: Map<number, BangumiCardItem[]> = new Map<number, BangumiCardItem[]>();
  private heroTouchActive: boolean = false;
  private lastHeroTouchAt: number = 0;
  private swiperDragging: boolean = false;
  private gestureSwipeActive: boolean = false;
  private lastSwipeEndAt: number = 0;
  private lastDragProg: number = -1;
  private programmaticTargetIdx: number = -1;
  private programmaticTimer: number = -1;
  private dragGuardTimer: number = -1;
  private layoutArmTimer: number = -1;
  private enterPreviewTimer: number = -1;
  private neighborPrewarmTimer: number = -1;
  private pendingEnterPreview: boolean = false;
  private pendingWinWidthSync: boolean = false;

  private calcFeedWidthVp(winW: number, layout: string): number {
    const basePad: number = resolvePagePad(winW);
    const listCols: number = layout === 'list' ? HomeLayoutCalc.colsFor('list', winW) : 1;
    const marginOverride: number = resolveHomeCoverMarginOverride(this.homeCoverMarginEnabled, this.homeCoverMarginVp);
    const outerPad: number = resolveHomeFeedOuterPadH(
      this.playerInfoBoxStyle,
      layout,
      winW,
      basePad,
      listCols,
      marginOverride
    );
    return Math.max(240, winW - outerPad * 2);
  }

  private onInfoBoxStyleChange(): void {
    const nextFeedW: number = this.calcFeedWidthVp(this.rootWinWidthVp, this.layoutMode);
    if (Math.abs(nextFeedW - this.rootFeedWidthVp) > 1) {
      this.rootFeedWidthVp = nextFeedW;
    }
  }

  private onHomeCoverMarginChange(): void {
    this.onInfoBoxStyleChange();
  }

  aboutToAppear(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.layoutMode = this.homeLayout;
    this.rootWinWidthVp = this.winWidthVp;
    this.rootFeedWidthVp = this.calcFeedWidthVp(this.winWidthVp, this.layoutMode);
    this.homeSwipeMode = cfg.homeSwipeMode;

    this.homeTabs = normalizeHomeTabs(cfg.homeTabs);
    this.swiperEpochKey = serializeHomeTabs(this.homeTabs);
    for (let i = 0; i < this.homeTabs.length; i++) {
      this.ensurePaneBridge(this.homeTabs[i]);
    }

    this.activeTab = resolveEffectiveHomeTab(cfg.defaultHomeTab, this.homeTabs);
    this.tabSwiperInitIdx = this.tabIndexOf(this.activeTab);
    this.syncedHomeTab = this.activeTab;
    this.resetDragProgress();
    this.scheduleNeighborPrewarm();
  }

  private clearNeighborPrewarmTimer(): void {
    if (this.neighborPrewarmTimer >= 0) {
      clearTimeout(this.neighborPrewarmTimer);
      this.neighborPrewarmTimer = -1;
    }
  }

  private scheduleNeighborPrewarm(): void {
    this.clearNeighborPrewarmTimer();
    this.neighborPrewarmReady = false;
    this.neighborPrewarmTimer = setTimeout(() => {
      this.neighborPrewarmTimer = -1;
      this.neighborPrewarmReady = true;
    }, HOME_NEIGHBOR_PREWARM_DELAY_MS);
  }

  aboutToDisappear(): void {
    this.resetDragProgress();
    this.clearProgrammaticTimer();
    this.clearDragGuardTimer();
    this.clearNeighborPrewarmTimer();
    if (this.layoutArmTimer >= 0) {
      clearTimeout(this.layoutArmTimer);
      this.layoutArmTimer = -1;
    }
    if (this.enterPreviewTimer >= 0) {
      clearTimeout(this.enterPreviewTimer);
      this.enterPreviewTimer = -1;
    }
  }

  private ensurePaneBridge(tabId: string): HomePaneBridge {
    const existing: HomePaneBridge | undefined = this.paneBridges.get(tabId);
    if (existing !== undefined) {
      return existing;
    }
    const created: HomePaneBridge = new HomePaneBridge();
    this.paneBridges.set(tabId, created);
    return created;
  }

  private tabIndexOf(id: string): number {
    for (let i = 0; i < this.homeTabs.length; i++) {
      if (this.homeTabs[i] === id) {
        return i;
      }
    }
    return 0;
  }

  private ensureTabLoadedByIndex(idx: number, triggerBloom: boolean): void {
    if (idx < 0 || idx >= this.homeTabs.length) {
      return;
    }
    const bridge: HomePaneBridge | undefined = this.paneBridges.get(this.homeTabs[idx]);
    if (bridge !== undefined) {
      bridge.ensureLoaded(triggerBloom);
    }
  }

  private onHomeTabsKeyChange(): void {
    const nextTabs: HomeTabId[] = parseHomeTabsKey(this.homeTabsKey);
    const nextKey: string = serializeHomeTabs(nextTabs);
    if (nextKey === this.swiperEpochKey) {
      return;
    }
    this.resetDragProgress();
    this.clearProgrammaticTimer();
    this.clearDragGuardTimer();
    this.programmaticTargetIdx = -1;
    this.swiperDragging = false;
    this.gestureSwipeActive = false;

    const nextActive: HomeTabId = resolveEffectiveHomeTab(this.activeTab, nextTabs);
    const nextIdx: number = Math.max(0, nextTabs.indexOf(nextActive));

    // 重建桥接表与 SwiperController，防止旧 Swiper 卸载时的 aboutToDisappear 反解新挂载频道的子分区桥接
    this.tabSwiperCtrl = new SwiperController();
    this.paneBridges = new Map<string, HomePaneBridge>();
    for (let i = 0; i < nextTabs.length; i++) {
      this.ensurePaneBridge(nextTabs[i]);
    }

    this.homeTabs = nextTabs;
    this.activeTab = nextActive;
    this.tabSwiperInitIdx = nextIdx;
    if (this.syncedHomeTab !== nextActive) {
      this.syncedHomeTab = nextActive;
    }
    this.swiperEpochKey = nextKey;
    this.scheduleNeighborPrewarm();
  }

  private resetDragProgress(): void {
    if (this.lastDragProg >= 0) {
      this.lastDragProg = -1;
      AppStorage.setOrCreate('homeTabDragProgress', -1);
    } else {
      const stored: number | undefined = AppStorage.get<number>('homeTabDragProgress');
      if (stored === undefined || stored >= 0) {
        AppStorage.setOrCreate('homeTabDragProgress', -1);
      }
    }
  }

  private clearProgrammaticTimer(): void {
    if (this.programmaticTimer >= 0) {
      clearTimeout(this.programmaticTimer);
      this.programmaticTimer = -1;
    }
  }

  private clearDragGuardTimer(): void {
    if (this.dragGuardTimer >= 0) {
      clearTimeout(this.dragGuardTimer);
      this.dragGuardTimer = -1;
    }
  }

  private scheduleDragResetGuard(): void {
    this.clearDragGuardTimer();
    if (!this.swiperDragging && this.lastDragProg < 0) {
      return;
    }
    this.dragGuardTimer = setTimeout(() => {
      this.dragGuardTimer = -1;
      if (this.swiperDragging || this.lastDragProg >= 0) {
        this.swiperDragging = false;
        this.gestureSwipeActive = false;
        this.resetDragProgress();
      }
    }, 90);
  }

  private isSwipeClickBlocked(): boolean {
    return this.swiperDragging || (Date.now() - this.lastSwipeEndAt) < 200;
  }

  private commitSwiperTarget(targetIdx: number, playHaptic: boolean): void {
    if (targetIdx < 0 || targetIdx >= this.homeTabs.length) {
      return;
    }
    this.tabSwiperInitIdx = targetIdx;
    const nextId: string = this.homeTabs[targetIdx];
    const changed: boolean = this.activeTab !== nextId;
    if (changed) {
      if (playHaptic) {
        Haptics.tick();
      }
      this.activeTab = nextId;
      if (this.syncedHomeTab !== nextId) {
        this.syncedHomeTab = nextId;
      }
      setDockHidden(false);
      setTopBarHidden(false);
    }
    this.ensureTabLoadedByIndex(targetIdx, false);
  }

  private selectTabProgrammatically(nextId: string, animate: boolean): void {
    const safeId: HomeTabId = resolveEffectiveHomeTab(nextId, this.homeTabs);
    const targetIdx: number = this.tabIndexOf(safeId);
    const resolvedId: string = this.homeTabs[targetIdx];
    const curIdx: number = this.tabIndexOf(this.activeTab);

    if (this.activeTab === resolvedId) {
      if (this.syncedHomeTab !== resolvedId) {
        this.syncedHomeTab = resolvedId;
      }
      const activeBridge: HomePaneBridge | undefined = this.paneBridges.get(resolvedId);
      if (activeBridge !== undefined) {
        activeBridge.scrollToTop(false);
      }
      return;
    }

    this.resetDragProgress();
    this.swiperDragging = false;
    this.gestureSwipeActive = false;
    this.activeTab = resolvedId;
    this.tabSwiperInitIdx = targetIdx;
    if (this.syncedHomeTab !== resolvedId) {
      this.syncedHomeTab = resolvedId;
    }
    setDockHidden(false);
    setTopBarHidden(false);
    this.ensureTabLoadedByIndex(targetIdx, false);

    this.clearProgrammaticTimer();
    if (animate) {
      this.programmaticTargetIdx = targetIdx;
      const swiperDur: number = Motion.swiperDuration(330, this.animationSpeed);
      this.programmaticTimer = setTimeout(() => {
        this.programmaticTimer = -1;
        this.programmaticTargetIdx = -1;
      }, swiperDur + 260);
    } else {
      this.programmaticTargetIdx = -1;
    }

    try {
      const animMode: SwiperAnimationMode = !animate
        ? SwiperAnimationMode.NO_ANIMATION
        : (Math.abs(targetIdx - curIdx) > 1
          ? SwiperAnimationMode.FAST_ANIMATION
          : SwiperAnimationMode.DEFAULT_ANIMATION);
      this.tabSwiperCtrl.changeIndex(targetIdx, animMode);
    } catch (_e) {
    }
  }

  private isHomeForegroundVisible(): boolean {
    return !this.appInBackground && !this.playerRouteActive && this.navStackDepth === 0 && this.shellTab === 0;
  }

  private onHomeVisibilityDepChange(): void {
    if (this.isHomeForegroundVisible() && this.pendingWinWidthSync) {
      this.pendingWinWidthSync = false;
      if (Math.abs(this.winWidthVp - this.rootWinWidthVp) > 1) {
        this.onWinWidthChange();
      }
    }
  }

  private onWinWidthChange(): void {
    // 首页非当前可见（位于后台页签或被播放页/Story/设置等二级页覆盖）时暂缓重排，回显后再对齐，彻底消除横竖屏旋转掉帧
    if (!this.isHomeForegroundVisible()) {
      this.pendingWinWidthSync = true;
      return;
    }
    this.pendingWinWidthSync = false;
    const prevWinW: number = this.rootWinWidthVp;
    const prevFeedW: number = this.rootFeedWidthVp;
    const nextWinW: number = this.winWidthVp;
    const nextFeedW: number = this.calcFeedWidthVp(nextWinW, this.layoutMode);

    const activeBridge: HomePaneBridge | undefined = this.paneBridges.get(this.activeTab);
    if (activeBridge !== undefined) {
      activeBridge.captureWinWidthAnchor(prevWinW, prevFeedW, nextWinW);
    }
    this.paneBridges.forEach((b: HomePaneBridge) => {
      b.disarmMorph();
    });

    this.rootWinWidthVp = nextWinW;
    if (Math.abs(nextFeedW - this.rootFeedWidthVp) > 1) {
      this.rootFeedWidthVp = nextFeedW;
    }

    if (activeBridge !== undefined) {
      activeBridge.restoreWinWidthAnchor();
    }
  }

  private onExternalLayoutChange(): void {
    if (this.layoutMode !== this.homeLayout) {
      this.applyLayoutTransition(this.homeLayout, false);
    }
  }

  private onEnterAnimPreviewTick(): void {
    if (this.homeEnterAnimPreviewTick > 0) {
      this.pendingEnterPreview = true;
    }
  }

  private consumePendingEnterPreview(): void {
    if (!this.pendingEnterPreview || this.shellTab !== 0) {
      return;
    }
    this.pendingEnterPreview = false;
    if (this.enterPreviewTimer >= 0) {
      clearTimeout(this.enterPreviewTimer);
      this.enterPreviewTimer = -1;
    }
    this.enterPreviewTimer = setTimeout(() => {
      this.enterPreviewTimer = -1;
      const activeBridge: HomePaneBridge | undefined = this.paneBridges.get(this.activeTab);
      if (activeBridge !== undefined) {
        activeBridge.replayEnterAnim();
      }
    }, 240);
  }

  private onShellTabChange(): void {
    if (this.shellTab === 0) {
      this.onHomeVisibilityDepChange();
      this.consumePendingEnterPreview();
    }
  }

  private onAuthRefresh(): void {
    HomeRcmdCache.onContextChanged();
    this.tabItemsCache.delete('live_-1');
    this.paneBridges.forEach((b: HomePaneBridge) => {
      b.onAuthRefresh();
    });
  }

  private onTabReselect(): void {
    const decision = resolveTabReselectDecision(
      this.tabReselectTick,
      0,
      PrefsStore.settings().tapCurrentTabRefresh,
      true
    );
    if (!decision.matched) {
      return;
    }
    const activeBridge: HomePaneBridge | undefined = this.paneBridges.get(this.activeTab);
    if (activeBridge !== undefined) {
      activeBridge.scrollToTop(decision.refresh);
    }
    setDockHidden(false);
    setTopBarHidden(false);
  }

  private onExternalHomeTab(): void {
    if (this.syncedHomeTab !== '' && this.syncedHomeTab !== this.activeTab) {
      this.selectTabProgrammatically(this.syncedHomeTab, this.shellTab === 0);
    }
  }

  private onExternalHotSub(): void {
    const hotBridge: HomePaneBridge | undefined = this.paneBridges.get('hot');
    if (hotBridge !== undefined) {
      hotBridge.switchSubStr(this.syncedHotSub);
    }
  }

  private onExternalBangumiType(): void {
    const bgmBridge: HomePaneBridge | undefined = this.paneBridges.get('bangumi');
    if (bgmBridge !== undefined) {
      bgmBridge.switchSubNum(this.syncedBangumiType);
    }
  }

  private onExternalRankRid(): void {
    const rankBridge: HomePaneBridge | undefined = this.paneBridges.get('rank');
    if (rankBridge !== undefined) {
      rankBridge.switchSubNum(this.syncedRankRid);
    }
  }

  private onExternalLiveArea(): void {
    const liveBridge: HomePaneBridge | undefined = this.paneBridges.get('live');
    if (liveBridge !== undefined) {
      liveBridge.switchSubNum(this.syncedLiveAreaId);
    }
  }

  private onLiveAreaOrderKeyChange(): void {
    if (this.syncedLiveAreaId === 0) {
      return;
    }
    const tokens: string[] = parseLiveAreaOrderKey(this.homeLiveAreaOrderKey);
    if (!isLiveAreaNumAvailable(tokens, this.syncedLiveAreaId)) {
      this.syncedLiveAreaId = 0;
    }
  }

  private onLiveAreaManageTick(): void {
    if (this.liveAreaManageTick > 0) {
      this.liveAreaSheetOpen = true;
    }
  }

  @Builder
  liveAreaManageSheet() {
    LiveAreaManageSheet({
      bottomInset: this.bottomInset,
      winHeightVp: this.winHeightVp,
      idPrefix: 'home_live_area',
      onClose: () => {
        this.liveAreaSheetOpen = false;
      }
    })
  }

  private onExternalZoneTid(): void {
    const zoneBridge: HomePaneBridge | undefined = this.paneBridges.get('zone');
    if (zoneBridge !== undefined) {
      zoneBridge.switchSubNum(this.syncedZoneTid);
    }
  }

  private onCycleLayoutTick(): void {
    if (this.homeCycleLayoutTick > 0) {
      this.cycleColumnsQuick();
    }
  }

  private applyLayoutTransition(nextLayout: string, showToast: boolean): void {
    const activeId: string = this.activeTab;
    this.paneBridges.forEach((b: HomePaneBridge, id: string) => {
      if (id !== activeId) {
        b.disarmMorph();
      }
    });
    const activeBridge: HomePaneBridge | undefined = this.paneBridges.get(activeId);
    if (activeBridge !== undefined) {
      activeBridge.prepareLayoutMorph(nextLayout);
    }
    this.layoutMode = nextLayout;
    const nextFeedW: number = this.calcFeedWidthVp(this.rootWinWidthVp, nextLayout);
    if (Math.abs(nextFeedW - this.rootFeedWidthVp) > 1) {
      this.rootFeedWidthVp = nextFeedW;
    }
    if (activeBridge !== undefined) {
      activeBridge.syncAfterLayoutMorph();
    }

    if (showToast) {
      const label: string = nextLayout === 'list'
        ? '长条'
        : (nextLayout === 'grid2' ? '双列卡' : (nextLayout === 'grid3' ? '三列卡' : '大封面'));
      const actualCols: number = HomeLayoutCalc.colsFor(nextLayout, this.winWidthVp);
      const showColsSuffix: boolean = (nextLayout === 'list' && actualCols > 1)
        || (nextLayout === 'grid2' && actualCols > 2)
        || (nextLayout === 'grid3' && actualCols > 3);
      Toast.info('已切换为「' + (showColsSuffix ? (label + ' · ' + actualCols + '列') : label) + '」');
    }
  }

  private cycleColumnsQuick(): void {
    const nextLayout: string = this.layoutMode === 'list'
      ? 'grid2'
      : (this.layoutMode === 'grid2' ? 'grid3' : (this.layoutMode === 'grid3' ? 'large' : 'list'));
    const nextCols: number = nextLayout === 'grid3' ? 3 : (nextLayout === 'grid2' ? 2 : 1);

    const activeBridge: HomePaneBridge | undefined = this.paneBridges.get(this.activeTab);
    if (activeBridge !== undefined && !activeBridge.isMorphArmed()) {
      activeBridge.armMorphPreFrame();
      if (this.layoutArmTimer >= 0) {
        clearTimeout(this.layoutArmTimer);
      }
      this.layoutArmTimer = setTimeout(() => {
        this.layoutArmTimer = -1;
        this.applyLayoutTransition(nextLayout, true);
        this.homeLayout = nextLayout;
        this.homeColumns = nextCols;
      }, 16);
    } else {
      this.applyLayoutTransition(nextLayout, true);
      this.homeLayout = nextLayout;
      this.homeColumns = nextCols;
    }

    const cfg: AppSettings = PrefsStore.settings();
    cfg.homeLayout = nextLayout;
    cfg.homeColumns = nextCols;
    PrefsStore.saveSettings(cfg);
    Haptics.tick();
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      ForEach([this.swiperEpochKey], (_epoch: string) => {
        Swiper(this.tabSwiperCtrl) {
          ForEach(this.homeTabs, (tabId: HomeTabId, tabIdx: number) => {
            HomeChannelPane({
              shellTailVp: this.shellTailVp,
              tabId: tabId,
              isActive: this.activeTab === tabId,
              isNearActive: shouldPrewarmHomeChannelPane(
                this.neighborPrewarmReady,
                tabIdx,
                this.tabIndexOf(this.activeTab)
              ),
              selectedSubStr: tabId === 'hot' ? this.syncedHotSub : 'popular',
              selectedSubNum: tabId === 'bangumi'
                ? this.syncedBangumiType
                : (tabId === 'rank'
                  ? this.syncedRankRid
                  : (tabId === 'live' ? this.syncedLiveAreaId : (tabId === 'zone' ? this.syncedZoneTid : 0))),
              bridge: this.ensurePaneBridge(tabId),
              sharedItemsCache: this.tabItemsCache,
              sharedBangumiCache: this.bangumiCache,
              isSwipeClickBlocked: () => this.isSwipeClickBlocked(),
              onHeroTouchChange: (active: boolean, at: number) => {
                this.heroTouchActive = active;
                this.lastHeroTouchAt = at;
              },
              onFeedWidthMeasure: (w: number) => {
                if (!this.isHomeForegroundVisible() || SafeArea.isRotationInProgress()) {
                  this.pendingWinWidthSync = true;
                  return;
                }
                if (Number.isFinite(w) && w > 180 && Math.abs(w - this.rootFeedWidthVp) > 2) {
                  this.rootFeedWidthVp = w;
                }
              }
            })
          }, (tabId: HomeTabId) => 'home_pane_' + tabId)
        }
        .index(this.tabSwiperInitIdx)
        .loop(false)
        .indicator(false)
        .cachedCount(1)
        .effectMode(EdgeEffect.Spring)
        .duration(Motion.swiperDuration(330, this.animationSpeed))
        .curve(Motion.swiperSpringFor(this.animationSpeed, this.motionMode))
        .disableSwipe(this.homeSwipeMode === 'off' || this.homeTabs.length <= 1)
        .onGestureRecognizerJudgeBegin((event: BaseGestureEvent, current: GestureRecognizer) => {
          if (current.isBuiltIn() && current.getType() === GestureControl.GestureType.PAN_GESTURE) {
            if (this.homeSwipeMode === 'off' || this.homeTabs.length <= 1) {
              return GestureJudgeResult.REJECT;
            }
            const nowTs: number = Date.now();
            if (this.heroTouchActive && (nowTs - this.lastHeroTouchAt) > 900) {
              this.heroTouchActive = false;
            }
            if (this.heroTouchActive || (nowTs - this.lastHeroTouchAt) < 350) {
              return GestureJudgeResult.REJECT;
            }
            if (event.fingerList !== undefined && event.fingerList.length > 0 && event.fingerList[0] !== undefined) {
              const startX: number = event.fingerList[0].globalX;
              if (startX < 24 || startX > (this.winWidthVp - 24)) {
                return GestureJudgeResult.REJECT;
              }
            }
            const panEvt: PanGestureEvent = event as PanGestureEvent;
            const absX: number = Math.abs(panEvt.offsetX);
            const absY: number = Math.abs(panEvt.offsetY);
            if (absX > 0 || absY > 0) {
              if (this.homeSwipeMode === 'strong' && absX < absY * 2.1) {
                return GestureJudgeResult.REJECT;
              }
              if (this.homeSwipeMode === 'anti' && absX < absY * 1.4) {
                return GestureJudgeResult.REJECT;
              }
            }
          }
          return GestureJudgeResult.CONTINUE;
        })
        .onGestureSwipe((index: number, extraInfo: SwiperAnimationEvent) => {
          if (this.homeTabs.length <= 1) {
            return;
          }
          this.programmaticTargetIdx = -1;
          this.clearProgrammaticTimer();
          this.clearDragGuardTimer();
          this.swiperDragging = true;
          this.gestureSwipeActive = true;
          const off: number = extraInfo.currentOffset;
          const width: number = this.winWidthVp > 100 ? this.winWidthVp : 390;
          const rawProg: number = index - (off / width);
          const clampedProg: number = Math.max(0, Math.min(this.homeTabs.length - 1, rawProg));
          if (Math.abs(clampedProg - this.lastDragProg) > 0.004) {
            this.lastDragProg = clampedProg;
            AppStorage.setOrCreate('homeTabDragProgress', clampedProg);
          }
          if (off < -6 && (index + 1) < this.homeTabs.length) {
            this.ensureTabLoadedByIndex(index + 1, false);
          } else if (off > 6 && (index - 1) >= 0) {
            this.ensureTabLoadedByIndex(index - 1, false);
          }
        })
        .onAnimationStart((_fromIdx: number, targetIdx: number) => {
          Motion.beginTransitionPriority('home_swiper', Motion.swiperPriorityHoldMs(this.animationSpeed));
          this.clearDragGuardTimer();
          this.swiperDragging = false;
          if (this.gestureSwipeActive) {
            this.lastSwipeEndAt = Date.now();
          }
          if (this.programmaticTargetIdx >= 0 && targetIdx !== this.programmaticTargetIdx) {
            this.resetDragProgress();
            return;
          }
          this.commitSwiperTarget(targetIdx, true);
          this.resetDragProgress();
        })
        .onAnimationEnd((idx: number) => {
          Motion.endTransitionPriority('home_swiper');
          this.clearDragGuardTimer();
          this.swiperDragging = false;
          if (this.gestureSwipeActive) {
            this.lastSwipeEndAt = Date.now();
            this.gestureSwipeActive = false;
          }
          this.resetDragProgress();
          if (this.programmaticTargetIdx >= 0) {
            if (idx !== this.programmaticTargetIdx) {
              return;
            }
            this.programmaticTargetIdx = -1;
            this.clearProgrammaticTimer();
          }
          this.commitSwiperTarget(idx, false);
        })
        .onChange((idx: number) => {
          if (this.programmaticTargetIdx >= 0 && idx !== this.programmaticTargetIdx) {
            return;
          }
          if (idx === this.programmaticTargetIdx) {
            this.programmaticTargetIdx = -1;
            this.clearProgrammaticTimer();
          }
          this.commitSwiperTarget(idx, true);
        })
        .onTouch((ev: TouchEvent) => {
          if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
            this.heroTouchActive = false;
            this.scheduleDragResetGuard();
          }
        })
        .width('100%')
        .height('100%')
      }, (epoch: string) => 'home_swiper_' + epoch)

      Row()
        .width(0)
        .height(0)
        .bindSheet($$this.liveAreaSheetOpen, this.liveAreaManageSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
          this.liveAreaSheetOpen = false;
        }))
    }
    .width('100%')
    .height('100%')
    .onVisibleAreaChange([0.0, 0.5], (isExpanding: boolean, currentRatio: number) => {
      if (isExpanding && currentRatio >= 0.5) {
        this.consumePendingEnterPreview();
      }
    })
  }
}
