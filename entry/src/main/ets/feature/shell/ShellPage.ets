import { CommonModifier, curves } from '@kit.ArkUI';
import { BREAKPOINT_SM_END, resolvePagePad } from '../../common/Adaptive';
import {
  BOTTOM_BAR_MASK_DEFAULT,
  BottomBarBackdrop,
  BottomBarMaskStyle,
  ShellBottomSpacer
} from '../../common/Chrome';
import {
  isBottomAudioMiniBarOccupying,
  isShellDockAutoCollapsed,
  resolveShellBottomLayout,
  resolveShellBottomMaskHeightVp,
  ShellBottomLayout,
  resolveShellTabBottomReserveVp,
  resolveShellViewportBottomInsetVp
} from '../../common/SafeAreaReservePolicy';
import {
  DOCK_ACTIVE_BG_DEFAULT,
  DOCK_ALIGN_DEFAULT,
  DOCK_BOTTOM_OFFSET_DEFAULT,
  DOCK_FOLLOW_SYSTEM_SCALE_DEFAULT,
  DOCK_FOLLOW_SYSTEM_HEIGHT_DEFAULT,
  DOCK_LABEL_MODE_DEFAULT,
  DOCK_LABEL_MODE_ICON_ONLY,
  DOCK_MAX_CAPSULE_ITEMS,
  DOCK_SEARCH_POS_DEFAULT,
  DOCK_STORY_POS_DEFAULT,
  DockGeometryMetrics,
  countDockBottomOrbs,
  countDockSpacers,
  dockButtonLabel,
  dockIndexToTabId,
  dockItemRouteName,
  dockItemSymbol,
  dockItemTitle,
  dockOrbItemId,
  dockTabIdToIndex,
  hasDockSpacer,
  isDockOrbToken,
  isDockPrimaryId,
  isDockSpacerToken,
  isDockValidItemId,
  parseDockKeyList,
  resolveDockBaseOrbSizeVp,
  resolveDockBottomMarginVp,
  resolveDockCollapseTranslateYVp,
  resolveDockGeometry,
  resolveEffectiveBottomSlotsV2,
  resolveEffectiveDockAlign,
  resolveFirstVisiblePrimaryTab,
  resolveVisiblePrimaryTabIndices,
  shouldAccentDockItemIcon,
  shouldShowDockActiveBg
} from '../../common/DockConfig';
import {
  DOCK_DYNAMIC_BADGE_DEFAULT,
  DOCK_DYNAMIC_BADGE_OFF,
  DYN_UNREAD_POLL_PERIOD_MS,
  DynamicBadgeRenderState,
  formatDynamicUnreadBadgeText,
  normalizeDockDynamicBadgeMode,
  resolveDynamicBadgeRenderState
} from '../../common/DynamicUnreadPolicy';
import { StorageKeys } from '../../common/StorageKeys';
import { buildTabReselectTick } from '../../common/TabReselectRefreshPolicy';
import {
  TABLET_NAV_MODE_BOTTOM,
  TabletNavMode,
  resolveEffectiveShellNavMode,
  resolveSideRailItems
} from '../../common/TabletNavPolicy';
import { Haptics } from '../../common/Haptics';
import { LaunchCoverChoreoCoordinator } from '../../common/LaunchCoverChoreoCoordinator';
import { HeroTransition } from '../../common/HeroTransition';
import {
  DOCK_GLASS_STRENGTH_DEFAULT,
  FLOATING_GLASS_INVERT_DEFAULT,
  FloatingGlassInvertMode,
  GLASS_DOCK_ON_DEFAULT,
  Mat,
  resolveRegionGlassActive
} from '../../common/Mat';
import { ANIM_SPEED_BALANCED, ANIM_SPEED_ELEGANT, ANIM_SPEED_FAST, Motion, MOTION_VIVID } from '../../common/Motion';
import { ShellTabChoreographySpec, resolveShellTabChoreography } from '../../common/PageTransitionPolicy';
import { pushFreshStoryRoute } from '../../common/NavRouteHelper';
import { SmartGrip } from '../../common/SmartGrip';
import { Tokens } from '../../common/Tokens';
import { StoryRouteParam } from '../../common/Types';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { AudioPlayerManager } from '../../core/player/AudioPlayerManager';
import { DynamicTabPage } from '../dynamic/DynamicTabPage';
import { DynamicUnreadCoordinator } from '../dynamic/DynamicUnreadCoordinator';
import { HomeBackgroundView } from '../home/HomeBackgroundView';
import { HomeTabPage } from '../home/HomeTabPage';
import { ListenTabPage } from '../listen/ListenTabPage';
import { MineTabPage } from '../mine/MineTabPage';
import { ShellSideNavRail } from './ShellSideNavRail';
import { setDockHidden, setTopBarHidden } from './ShellTopBar';

const DOCK_SWAP_ORB_SPRING: ICurve = curves.springMotion(0.46, 0.78);
const DOCK_SWAP_ORB_ELEGANT: ICurve = curves.springMotion(0.78, 0.80);
const DOCK_SWAP_ORB_FAST: ICurve = curves.springMotion(0.24, 0.88);
const DOCK_SWAP_STORY_SPRING: ICurve = curves.springMotion(0.48, 0.80);
const DOCK_SWAP_STORY_ELEGANT: ICurve = curves.springMotion(0.82, 0.82);
const DOCK_SWAP_STORY_FAST: ICurve = curves.springMotion(0.25, 0.88);
const DOCK_SWAP_CAPSULE_SPRING: ICurve = curves.springMotion(0.50, 0.84);
const DOCK_SWAP_CAPSULE_ELEGANT: ICurve = curves.springMotion(0.84, 0.86);
const DOCK_SWAP_CAPSULE_FAST: ICurve = curves.springMotion(0.26, 0.90);
const DOCK_SWAP_CLASSIC_SPRING: ICurve = curves.springMotion(0.36, 0.86);
const DOCK_SWAP_CLASSIC_ELEGANT: ICurve = curves.springMotion(0.62, 0.86);
const DOCK_SWAP_CLASSIC_FAST: ICurve = curves.springMotion(0.19, 0.92);
const DOCK_SWAP_ICON_SPRING: ICurve = curves.springMotion(0.36, 0.72);
const DOCK_SWAP_ICON_ELEGANT: ICurve = curves.springMotion(0.62, 0.74);
const DOCK_SWAP_ICON_FAST: ICurve = curves.springMotion(0.20, 0.82);

/**
 * 自定义独立悬浮圆钮：
 * 每个独立圆钮拥有专属 Tabs(BarPosition.End) + CommonModifier 作用域，
 * 完整启用 API 26 原生 ImmersiveMaterial 液态玻璃折射，兼容经典实色与深浅色。
 */
@Component
struct CustomDockOrb {
  @Prop itemId: string = 'search';
  @Prop active: boolean = false;
  @Prop orbSize: number = 58;
  @Prop unreadCount: number = 0;
  @Prop badgeDotOnly: boolean = false;
  @Prop heroNodeId: string = '';
  onTap: () => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') dockGlassStrength: number = DOCK_GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.FLOATING_GLASS_INVERT_MODE) floatingGlassInvertMode: FloatingGlassInvertMode = FLOATING_GLASS_INVERT_DEFAULT;
  @StorageLink(StorageKeys.GLASS_DOCK_ON) glassDockOn: boolean = GLASS_DOCK_ON_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.DOCK_ACTIVE_BG) dockActiveBg: boolean = DOCK_ACTIVE_BG_DEFAULT;

  private readonly barModifier: CommonModifier = new CommonModifier().clip(false);

  private isDockGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassDockOn);
  }

  private iconSizeVp(): number {
    if (this.orbSize <= 46) {
      return 18;
    }
    if (this.orbSize <= 52) {
      return 19;
    }
    return this.itemId === 'story' ? 22 : 21;
  }

  private badgeText(): string {
    return formatDynamicUnreadBadgeText(this.unreadCount);
  }

  @Builder
  orbSurface() {
    Stack({ alignContent: Alignment.Center }) {
      if (shouldShowDockActiveBg(this.active, this.dockActiveBg)) {
        Row()
          .width(this.orbSize - 10)
          .height(this.orbSize - 10)
          .borderRadius((this.orbSize - 10) / 2)
          .backgroundColor(this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
      }
      SymbolGlyph(dockItemSymbol(this.itemId, this.active))
        .fontSize(this.iconSizeVp())
        .maxFontScale(1.15)
        .fontColor([
          shouldAccentDockItemIcon(this.itemId, this.active)
            ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            : Mat.dockIcon(this.themeDark, this.isDockGlassOn(), this.materialQuality, this.dockGlassStrength, this.floatingGlassInvertMode)
        ])
    }
    .id(this.heroNodeId !== '' ? this.heroNodeId : ('dock_orb_' + this.itemId))
    .width('100%')
    .height('100%')
    .borderRadius(this.orbSize / 2)
    .backgroundColor(Mat.floatingBg(this.isDockGlassOn(), true, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.dockEffect(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.dockGlassStrength))
    .border(Mat.floatingBorder(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.dockGlassStrength))
    .shadow(Mat.floatingShadow(this.isDockGlassOn(), true, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.dockCapsule(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.dockGlassStrength, this.floatingGlassInvertMode))
    .accessibilityText(dockItemTitle(this.itemId))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      this.onTap();
    })
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Tabs({ barPosition: BarPosition.End, barModifier: this.barModifier }) {
        TabContent() {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.None)
        }
        .tabBar(this.orbSurface())
      }
      .vertical(false)
      .scrollable(false)
      .barOverlap(true)
      .barBackgroundColor(Color.Transparent)
      .barBackgroundBlurStyle(BlurStyle.NONE)
      .barWidth('100%')
      .barHeight('100%')
      .divider(null)
      .width('100%')
      .height('100%')
      .clip(false)
      .expandSafeArea([], [])
      .backgroundColor(Color.Transparent)

      if ((this.itemId === 'message' || this.itemId === 'dynamic') && (this.badgeDotOnly || this.unreadCount > 0)) {
        Stack() {
          if (this.badgeDotOnly) {
            Row()
              .width(9)
              .height(9)
              .borderRadius(4.5)
              .backgroundColor('#EF4444')
              .offset({ x: 1, y: -1 })
          } else {
            Text(this.badgeText())
              .fontSize(9)
              .maxFontScale(1.1)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .padding({ left: 4.5, right: 4.5, top: 1, bottom: 1 })
              .borderRadius(Tokens.rPill)
              .backgroundColor('#EF4444')
              .contentTransition(this.unreadCount <= 99 ? Motion.numTransitionIfPos(this.unreadCount) : undefined)
              .offset({ x: 2, y: -2 })
          }
        }
        .id('dock_orb_' + this.itemId + '_badge')
        .clip(false)
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
    .clip(false)
    .backgroundColor(Color.Transparent)
  }
}

/**
 * 主外壳（首页 / 动态 / 我的 + 独立悬浮圆形搜索键 + 可选 Story 竖屏连刷入口）：
 * - 页签图标使用原生 ReplaceSymbolEffect 矢量形变，拒绝双重按压过缩；
 * - 底部悬浮胶囊与圆钮采用单树常驻定位 + 智感握姿左右手错层交叉弹簧互换动效，切换握持手时圆钮轻盈跃过主胶囊完成互换；
 * - 悬浮层统一使用 Rosen GPU .backgroundEffect，完整兼容沉浸光感与经典实色双皮肤。
 */
@Component
export struct ShellPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('windowRotating') @Watch('onWindowRotatingChanged') windowRotating: boolean = false;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') dockGlassStrength: number = DOCK_GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.FLOATING_GLASS_INVERT_MODE) floatingGlassInvertMode: FloatingGlassInvertMode = FLOATING_GLASS_INVERT_DEFAULT;
  @StorageLink(StorageKeys.GLASS_DOCK_ON) glassDockOn: boolean = GLASS_DOCK_ON_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('themeBg') themeBg: string = Tokens.bg;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('dockWidth') dockWidth: string = 'auto';
  @StorageLink('dockLayout') @Watch('onDockSlotsChanged') dockLayout: string = 'center';
  @StorageLink(StorageKeys.DOCK_AUTO_HIDE) dockAutoHide: boolean = false;
  @StorageLink(StorageKeys.DOCK_ALWAYS_SHOW) dockAlwaysShow: boolean = false;
  @StorageLink(StorageKeys.DOCK_HIDDEN) dockHidden: boolean = false;
  @StorageLink(StorageKeys.DOCK_ACTIVE_BG) dockActiveBg: boolean = DOCK_ACTIVE_BG_DEFAULT;
  @StorageLink(StorageKeys.DOCK_BOTTOM_OFFSET_VP) dockBottomOffsetVp: number = DOCK_BOTTOM_OFFSET_DEFAULT;
  @StorageLink(StorageKeys.DOCK_FOLLOW_SYSTEM_SCALE) dockFollowSystemScale: boolean = DOCK_FOLLOW_SYSTEM_SCALE_DEFAULT;
  @StorageLink(StorageKeys.DOCK_FOLLOW_SYSTEM_HEIGHT) dockFollowSystemHeight: boolean = DOCK_FOLLOW_SYSTEM_HEIGHT_DEFAULT;
  @StorageLink(StorageKeys.EFFECTIVE_UI_SCALE) effectiveUiScale: number = 1.0;
  @StorageLink('displayScaleRev') @Watch('onDisplayScaleRevChanged') displayScaleRev: number = 0;
  @StorageLink(StorageKeys.DOCK_DYNAMIC_BADGE_MODE) @Watch('onDockDynamicBadgeModeChanged')
  dockDynamicBadgeMode: string = DOCK_DYNAMIC_BADGE_DEFAULT;
  @StorageLink(StorageKeys.TABLET_NAV_MODE) tabletNavMode: string = TABLET_NAV_MODE_BOTTOM;
  @StorageLink(StorageKeys.TABLET_NAV_COLLAPSED) tabletNavCollapsed: boolean = false;
  @StorageLink(StorageKeys.DYN_UNREAD_COUNT) dynUnreadCount: number = 0;
  @StorageLink(StorageKeys.DYN_UNREAD_DOT) dynUnreadDot: boolean = false;
  @StorageLink('appForegroundResumeTick') @Watch('onAppForegroundResume') appForegroundResumeTick: number = 0;
  @StorageLink('authRefreshTick') @Watch('onAuthRefreshTick') authRefreshTick: number = 0;
  @StorageLink('playerRouteActive') playerRouteActive: boolean = false;
  @StorageLink('dockCustomOn') @Watch('onDockConfigChanged') dockCustomOn: boolean = false;
  @StorageLink('dockSearchPos') @Watch('onDockSlotsChanged') dockSearchPos: string = DOCK_SEARCH_POS_DEFAULT;
  @StorageLink('dockStoryPos') @Watch('onDockSlotsChanged') dockStoryPos: string = DOCK_STORY_POS_DEFAULT;
  @StorageLink('dockBarAlign') @Watch('onDockSlotsChanged') dockBarAlign: string = DOCK_ALIGN_DEFAULT;
  @StorageLink('dockCapsuleItemsKey') @Watch('onDockConfigChanged') dockCapsuleItemsKey: string = 'home,dynamic,listen,mine';
  @StorageLink('dockSlotOrderKey') @Watch('onDockSlotsChanged') dockSlotOrderKey: string = 'capsule,story,search';
  @StorageLink('dockBottomSlotsKey') @Watch('onDockConfigChanged') dockBottomSlotsKey: string = 'capsule,orb:search';
  @StorageLink('dockTopItemsKey') @Watch('onDockConfigChanged') dockTopItemsKey: string = '';
  @StorageLink('dockLabelMode') dockLabelMode: string = DOCK_LABEL_MODE_DEFAULT;
  @StorageLink('dockCustomSmartGrip') @Watch('onDockSlotsChanged') dockCustomSmartGrip: boolean = false;
  @StorageLink('storyEntryOn') @Watch('onDockSlotsChanged') storyEntryOn: boolean = false;
  @StorageLink('swapSearchStoryBtn') @Watch('onDockSlotsChanged') swapSearchStoryBtn: boolean = false;
  @StorageLink('listenEntryOn') @Watch('onListenEntryChanged') listenEntryOn: boolean = true;
  @StorageLink('mineUnreadMsg') mineUnreadMsg: number = 0;
  @StorageLink(StorageKeys.AUDIO_ACTIVE) audioActive: boolean = false;
  @StorageLink(StorageKeys.AUDIO_PLAYER_SHEET_OPEN) audioPlayerSheetOpen: boolean = false;
  @StorageLink(StorageKeys.AUDIO_MINI_RIGHT_MODE) audioMiniRightMode: boolean = false;
  @StorageLink(StorageKeys.BOTTOM_BAR_MASK_STYLE) bottomBarMaskStyle: BottomBarMaskStyle = BOTTOM_BAR_MASK_DEFAULT;
  @StorageLink('audioPlaying') audioPlaying: boolean = false;
  @StorageLink('smartGripOn') @Watch('onDockSlotsChanged') smartGripOn: boolean = false;
  @StorageLink('smartGripSide') @Watch('onDockSlotsChanged') smartGripSide: string = 'right';

  @StorageLink('shellTab') @Watch('onExternalShellTab') externalShellTab: number = -1;

  @State private tabIdx: number = 0;
  @State private tabSwitchTick: number = -1;
  @State private tabContentOpacity: number = 1;
  @State private tabContentShiftX: number = 0;
  @State private tabContentScale: number = 1;
  @State private tabAnimSeq: number = 0;
  private tabAnimTimer: number = -1;
  @State private visitedHome: boolean = false;
  @State private visitedDynamic: boolean = false;
  @State private visitedMine: boolean = false;
  @State private visitedListen: boolean = false;
  @State private dockHostWidthVp: number = 0;
  @State private dockLayoutReady: boolean = false;
  @State private dockSwapElevated: boolean = false;
  @State private dockSwapSearchLiftY: number = 0;
  @State private dockSwapSearchScale: number = 1;
  @State private dockSwapSearchTilt: number = 0;
  @State private dockSwapStoryLiftY: number = 0;
  @State private dockSwapStoryScale: number = 1;
  @State private dockSwapStoryTilt: number = 0;
  @State private dockSwapCapLiftY: number = 0;
  @State private dockSwapCapScale: number = 1;
  private readonly searchOrbNodeId: string = HeroTransition.allocId('search_orb');
  private readonly storyOrbNodeId: string = HeroTransition.allocId('story_orb');
  private readonly searchTabNodeId: string = HeroTransition.allocId('search_tab');
  private readonly storyTabNodeId: string = HeroTransition.allocId('story_tab');
  private readonly capsuleBarModifier: CommonModifier = new CommonModifier().clip(false);
  private readonly searchBarModifier: CommonModifier = new CommonModifier().clip(false);
  private readonly storyBarModifier: CommonModifier = new CommonModifier().clip(false);
  private deferredPushTimer: number = -1;
  private dockReadyTimer: number = -1;
  private dockSwapMidTimer: number = -1;
  private dockSwapEndTimer: number = -1;
  private dynUnreadInitTimer: number = -1;
  private dynUnreadPollTimer: number = -1;
  private shellDisappeared: boolean = false;
  private lastDockSlotSig: string = '';

  aboutToDisappear(): void {
    this.shellDisappeared = true;
    if (this.deferredPushTimer >= 0) {
      clearTimeout(this.deferredPushTimer);
      this.deferredPushTimer = -1;
    }
    if (this.dockReadyTimer >= 0) {
      clearTimeout(this.dockReadyTimer);
      this.dockReadyTimer = -1;
    }
    if (this.tabAnimTimer >= 0) {
      clearTimeout(this.tabAnimTimer);
      this.tabAnimTimer = -1;
      Motion.endTransitionPriority('shell_tab');
    }
    this.clearDockSwapTimers();
    this.clearDynamicUnreadTimers();
  }

  private clearDynamicUnreadTimers(): void {
    if (this.dynUnreadInitTimer >= 0) {
      clearTimeout(this.dynUnreadInitTimer);
      this.dynUnreadInitTimer = -1;
    }
    if (this.dynUnreadPollTimer >= 0) {
      clearInterval(this.dynUnreadPollTimer);
      this.dynUnreadPollTimer = -1;
    }
  }

  private armDynamicUnreadPolling(): void {
    if (normalizeDockDynamicBadgeMode(this.dockDynamicBadgeMode) === DOCK_DYNAMIC_BADGE_OFF) {
      if (this.dynUnreadPollTimer >= 0) {
        clearInterval(this.dynUnreadPollTimer);
        this.dynUnreadPollTimer = -1;
      }
      return;
    }
    if (this.dynUnreadPollTimer >= 0) {
      return;
    }
    this.dynUnreadPollTimer = setInterval(() => {
      if (!this.shellDisappeared && this.tabIdx !== 1 && !this.playerRouteActive) {
        void DynamicUnreadCoordinator.refreshIfNeeded('poll', false);
      }
    }, DYN_UNREAD_POLL_PERIOD_MS);
  }

  private onDockDynamicBadgeModeChanged(): void {
    this.armDynamicUnreadPolling();
    DynamicUnreadCoordinator.onBadgeModeChanged(this.dockDynamicBadgeMode);
  }

  private onAppForegroundResume(): void {
    if (
      !this.shellDisappeared &&
      this.appForegroundResumeTick > 0 &&
      this.tabIdx !== 1 &&
      !this.playerRouteActive &&
      normalizeDockDynamicBadgeMode(this.dockDynamicBadgeMode) !== DOCK_DYNAMIC_BADGE_OFF
    ) {
      void DynamicUnreadCoordinator.refreshIfNeeded('foreground', false);
    }
  }

  private onAuthRefreshTick(): void {
    if (!this.shellDisappeared && this.authRefreshTick > 0) {
      DynamicUnreadCoordinator.onAuthChanged();
    }
  }

  private dynamicBadgeRenderState(): DynamicBadgeRenderState {
    return resolveDynamicBadgeRenderState(
      this.dockDynamicBadgeMode,
      this.dynUnreadCount,
      this.dynUnreadDot,
      this.tabIdx === 1
    );
  }

  private dynamicBadgeOffsetX(text: string): number {
    if (text.length >= 3) {
      return 11;
    }
    if (text.length === 2) {
      return 9;
    }
    return 7;
  }

  private markTabVisited(i: number): void {
    if (i === 0 && !this.visitedHome) {
      this.visitedHome = true;
    } else if (i === 1 && !this.visitedDynamic) {
      this.visitedDynamic = true;
    } else if (i === 2 && !this.visitedMine) {
      this.visitedMine = true;
    } else if (i === 3 && !this.visitedListen) {
      this.visitedListen = true;
    }
  }

  aboutToAppear(): void {
    AudioPlayerManager.shared().initFromStorage();
    const visibleTabs: number[] = resolveVisiblePrimaryTabIndices(
      this.dockCustomOn, this.dockCapsuleItemsKey, this.listenEntryOn, this.dockBottomSlotsKey, this.dockTopItemsKey
    );
    const saved: number | undefined = AppStorage.get<number>('shellTab');
    if (saved !== undefined && visibleTabs.indexOf(saved) >= 0) {
      this.tabIdx = saved;
    } else {
      const defTabRaw: number = PrefsStore.settings().defaultStartTab;
      const defTab: number = visibleTabs.indexOf(defTabRaw) >= 0
        ? defTabRaw
        : resolveFirstVisiblePrimaryTab(
          this.dockCustomOn, this.dockCapsuleItemsKey, this.listenEntryOn, this.dockBottomSlotsKey, this.dockTopItemsKey
        );
      this.tabIdx = defTab;
      AppStorage.setOrCreate('shellTab', defTab);
    }
    this.shellDisappeared = false;
    this.markTabVisited(this.tabIdx);
    if (this.tabIdx === 0 && LaunchCoverChoreoCoordinator.isAwaitingColdStartFeed()) {
      LaunchCoverChoreoCoordinator.setColdStartBottomInset(this.viewportBottomInsetVp());
    }
    this.lastDockSlotSig = this.resolvedDockSlots().join(',');
    this.armDockPositionAnimSoon();
    this.armDynamicUnreadPolling();
    if (this.tabIdx === 1) {
      DynamicUnreadCoordinator.onEnterDynamicTab();
    } else if (normalizeDockDynamicBadgeMode(this.dockDynamicBadgeMode) !== DOCK_DYNAMIC_BADGE_OFF) {
      // 开启角标模式时冷启动延后拉取关注动态未读数，避免与首页首屏推荐流抢占网络与主线程
      this.dynUnreadInitTimer = setTimeout(() => {
        this.dynUnreadInitTimer = -1;
        if (!this.shellDisappeared && this.tabIdx !== 1 && !this.playerRouteActive) {
          void DynamicUnreadCoordinator.refreshIfNeeded('cold_start', false);
        }
      }, 1800);
    }
  }

  private ensureCurrentTabVisible(): void {
    const visibleTabs: number[] = resolveVisiblePrimaryTabIndices(
      this.dockCustomOn, this.dockCapsuleItemsKey, this.listenEntryOn, this.dockBottomSlotsKey, this.dockTopItemsKey
    );
    if (visibleTabs.indexOf(this.tabIdx) < 0) {
      const fallback: number = visibleTabs.length > 0 ? visibleTabs[0] : 0;
      this.tabIdx = fallback;
      this.markTabVisited(fallback);
      AppStorage.setOrCreate('shellTab', fallback);
      setDockHidden(false);
      setTopBarHidden(false);
    }
  }

  private clearDockSwapTimers(): void {
    if (this.dockSwapMidTimer >= 0) {
      clearTimeout(this.dockSwapMidTimer);
      this.dockSwapMidTimer = -1;
    }
    if (this.dockSwapEndTimer >= 0) {
      clearTimeout(this.dockSwapEndTimer);
      this.dockSwapEndTimer = -1;
    }
  }

  private resetDockSwapPulse(clearElevation: boolean): void {
    if (this.dockSwapMidTimer >= 0) {
      clearTimeout(this.dockSwapMidTimer);
      this.dockSwapMidTimer = -1;
    }
    if (clearElevation) {
      if (this.dockSwapEndTimer >= 0) {
        clearTimeout(this.dockSwapEndTimer);
        this.dockSwapEndTimer = -1;
      }
      this.dockSwapElevated = false;
    }
    this.dockSwapSearchLiftY = 0;
    this.dockSwapSearchScale = 1;
    this.dockSwapSearchTilt = 0;
    this.dockSwapStoryLiftY = 0;
    this.dockSwapStoryScale = 1;
    this.dockSwapStoryTilt = 0;
    this.dockSwapCapLiftY = 0;
    this.dockSwapCapScale = 1;
  }

  private armDockPositionAnimSoon(): void {
    if (this.dockLayoutReady) {
      return;
    }
    if (this.dockReadyTimer >= 0) {
      clearTimeout(this.dockReadyTimer);
    }
    this.dockReadyTimer = setTimeout(() => {
      this.dockReadyTimer = -1;
      this.dockLayoutReady = true;
    }, 80);
  }

  private onWindowRotatingChanged(): void {
    if (this.windowRotating) {
      this.resetDockSwapPulse(true);
    }
  }

  private onDockConfigChanged(): void {
    this.ensureCurrentTabVisible();
    this.onDockSlotsChanged();
  }

  private didSlotCrossAny(slotId: string, prev: string[], next: string[]): boolean {
    const pIdx: number = prev.indexOf(slotId);
    const nIdx: number = next.indexOf(slotId);
    if (pIdx < 0 || nIdx < 0) {
      return false;
    }
    for (let i = 0; i < prev.length; i++) {
      const other: string = prev[i];
      if (other === slotId) {
        continue;
      }
      const on: number = next.indexOf(other);
      if (on >= 0 && ((pIdx < i && nIdx > on) || (pIdx > i && nIdx < on))) {
        return true;
      }
    }
    return false;
  }

  private didSlotsSwapOrder(prev: string[], next: string[]): boolean {
    if (prev.length < 2 || next.length < 2) {
      return false;
    }
    for (let i = 0; i < prev.length; i++) {
      const na: number = next.indexOf(prev[i]);
      if (na < 0) {
        continue;
      }
      for (let j = i + 1; j < prev.length; j++) {
        const nb: number = next.indexOf(prev[j]);
        if (nb >= 0 && na > nb) {
          return true;
        }
      }
    }
    return false;
  }

  private slotMoveDirection(slotId: string, prev: string[], next: string[]): number {
    const pIdx: number = prev.indexOf(slotId);
    const nIdx: number = next.indexOf(slotId);
    if (pIdx < 0 || nIdx < 0 || pIdx === nIdx) {
      return 0;
    }
    return nIdx > pIdx ? 1 : -1;
  }

  private onDockSlotsChanged(): void {
    const nextSlots: string[] = this.resolvedDockSlots();
    const nextSig: string = nextSlots.join(',');
    if (nextSig === this.lastDockSlotSig) {
      return;
    }
    const prevSlots: string[] = this.lastDockSlotSig !== '' ? this.lastDockSlotSig.split(',') : [];
    this.lastDockSlotSig = nextSig;
    if (!this.dockLayoutReady || this.windowRotating || this.isDockCollapsed()) {
      return;
    }
    if (!this.didSlotsSwapOrder(prevSlots, nextSlots)) {
      return;
    }
    this.triggerDockSwapPulse(prevSlots, nextSlots);
  }

  /** 智感握姿左右手切换 / 底栏浮岛互换时的二段式错层交错动效（搜索圆钮轻盈跃过主胶囊，主胶囊微幅让位承接） */
  private triggerDockSwapPulse(prevSlots: string[], nextSlots: string[]): void {
    this.clearDockSwapTimers();
    const vivid: boolean = Motion.isFlagship(this.motionMode);
    const capCrossed: boolean = this.didSlotCrossAny('capsule', prevSlots, nextSlots);
    const searchCrossed: boolean = this.didSlotCrossAny('search', prevSlots, nextSlots);
    const storyCrossed: boolean = this.didSlotCrossAny('story', prevSlots, nextSlots);
    const searchDir: number = this.slotMoveDirection('search', prevSlots, nextSlots);
    const storyDir: number = this.slotMoveDirection('story', prevSlots, nextSlots);

    this.dockSwapElevated = searchCrossed || storyCrossed;

    if (searchCrossed) {
      this.dockSwapSearchLiftY = vivid ? -10 : -6;
      this.dockSwapSearchScale = vivid ? 1.10 : 1.06;
      this.dockSwapSearchTilt = searchDir * (vivid ? 22 : 12);
    } else {
      this.dockSwapSearchLiftY = 0;
      this.dockSwapSearchScale = 1;
      this.dockSwapSearchTilt = 0;
    }

    if (storyCrossed) {
      if (!capCrossed && searchCrossed) {
        this.dockSwapStoryLiftY = vivid ? 5 : 3;
        this.dockSwapStoryScale = vivid ? 0.94 : 0.97;
      } else {
        this.dockSwapStoryLiftY = vivid ? -7 : -4;
        this.dockSwapStoryScale = vivid ? 1.07 : 1.04;
      }
      this.dockSwapStoryTilt = storyDir * (vivid ? 16 : 10);
    } else {
      this.dockSwapStoryLiftY = 0;
      this.dockSwapStoryScale = 1;
      this.dockSwapStoryTilt = 0;
    }

    if (capCrossed) {
      this.dockSwapCapLiftY = vivid ? 3 : 1.5;
      this.dockSwapCapScale = vivid ? 0.95 : 0.975;
    } else {
      this.dockSwapCapLiftY = 0;
      this.dockSwapCapScale = 1;
    }

    this.dockSwapMidTimer = setTimeout(() => {
      this.dockSwapMidTimer = -1;
      this.dockSwapSearchLiftY = 0;
      this.dockSwapSearchScale = 1;
      this.dockSwapSearchTilt = 0;
      this.dockSwapStoryLiftY = 0;
      this.dockSwapStoryScale = 1;
      this.dockSwapStoryTilt = 0;
      this.dockSwapCapLiftY = 0;
      this.dockSwapCapScale = 1;
    }, Motion.scaleDuration(vivid ? 140 : 115, this.animationSpeed, 55));

    this.dockSwapEndTimer = setTimeout(() => {
      this.dockSwapEndTimer = -1;
      this.dockSwapElevated = false;
    }, Motion.scaleDuration(vivid ? 520 : 400, this.animationSpeed, 220));
  }

  private onListenEntryChanged(): void {
    this.ensureCurrentTabVisible();
  }

  private animateTabTransition(prevIdx: number, nextIdx: number): void {
    if (this.tabAnimTimer >= 0) {
      clearTimeout(this.tabAnimTimer);
      this.tabAnimTimer = -1;
    }
    if (this.windowRotating) {
      this.tabContentOpacity = 1;
      this.tabContentShiftX = 0;
      this.tabContentScale = 1;
      Motion.endTransitionPriority('shell_tab');
      return;
    }
    const visualOrder = (idx: number): number => {
      if (idx === 0) { return 0; }
      if (idx === 1) { return 1; }
      if (idx === 3) { return 2; }
      return 3;
    };
    const dir: number = visualOrder(nextIdx) >= visualOrder(prevIdx) ? 1 : -1;
    const seq: number = ++this.tabAnimSeq;
    const spec: ShellTabChoreographySpec = resolveShellTabChoreography(this.animationSpeed, this.motionMode);
    const animOpts: AnimateParam = Motion.tabSwitchAnim(this.animationSpeed, this.motionMode);
    const durMs: number = animOpts.duration !== undefined ? animOpts.duration : spec.spring.nominalMs;
    Motion.beginTransitionPriority('shell_tab', spec.priorityHoldMs);
    try {
      this.getUIContext().animateToImmediately({ duration: 0 }, () => {
        this.tabContentOpacity = 0.01;
        this.tabContentShiftX = dir * spec.shiftVp;
        this.tabContentScale = spec.startScale;
      });
      if (spec.spring.useSpring) {
        this.getUIContext().animateTo({
          curve: animOpts.curve,
          expectedFrameRateRange: Motion.highPriorityFrameRate(),
          onFinish: () => {
            if (seq === this.tabAnimSeq) {
              Motion.endTransitionPriority('shell_tab');
            }
          }
        }, () => {
          this.tabContentShiftX = 0;
          this.tabContentScale = 1;
        });
        this.getUIContext().animateTo({
          duration: spec.fadeInMs,
          curve: Motion.smoothDecelFor(this.animationSpeed),
          expectedFrameRateRange: Motion.highPriorityFrameRate()
        }, () => {
          this.tabContentOpacity = 1;
        });
      } else {
        this.getUIContext().animateTo({
          duration: durMs,
          curve: animOpts.curve,
          expectedFrameRateRange: Motion.highPriorityFrameRate(),
          onFinish: () => {
            if (seq === this.tabAnimSeq) {
              Motion.endTransitionPriority('shell_tab');
            }
          }
        }, () => {
          this.tabContentOpacity = 1;
          this.tabContentShiftX = 0;
          this.tabContentScale = 1;
        });
      }
    } catch (_e) {
      this.tabContentOpacity = 1;
      this.tabContentShiftX = 0;
      this.tabContentScale = 1;
      Motion.endTransitionPriority('shell_tab');
    }
    this.tabAnimTimer = setTimeout(() => {
      this.tabAnimTimer = -1;
      if (seq === this.tabAnimSeq) {
        this.tabContentOpacity = 1;
        this.tabContentShiftX = 0;
        this.tabContentScale = 1;
        Motion.endTransitionPriority('shell_tab');
      }
    }, spec.spring.fallbackMs);
  }

  private onExternalShellTab(): void {
    const visibleTabs: number[] = resolveVisiblePrimaryTabIndices(
      this.dockCustomOn, this.dockCapsuleItemsKey, this.listenEntryOn, this.dockBottomSlotsKey, this.dockTopItemsKey
    );
    if (visibleTabs.indexOf(this.externalShellTab) >= 0 && this.externalShellTab !== this.tabIdx) {
      const prev: number = this.tabIdx;
      if (this.externalShellTab === 1) {
        DynamicUnreadCoordinator.onEnterDynamicTab();
      }
      this.markTabVisited(this.externalShellTab);
      this.tabIdx = this.externalShellTab;
      this.animateTabTransition(prev, this.externalShellTab);
      setDockHidden(false);
      setTopBarHidden(false);
    }
  }

  private switchTab(i: number): void {
    if (this.tabIdx === i) {
      Haptics.soft();
      AppStorage.setOrCreate('tabReselectTick', buildTabReselectTick(i, Date.now()));
      return;
    }
    Haptics.tap();
    const prev: number = this.tabIdx;
    if (i === 1) {
      DynamicUnreadCoordinator.onEnterDynamicTab();
    }
    this.markTabVisited(i);
    this.tabIdx = i;
    this.tabSwitchTick = this.tabSwitchTick < 0 ? 1 : (this.tabSwitchTick + 1);
    this.animateTabTransition(prev, i);
    AppStorage.setOrCreate('shellTab', i);
    setDockHidden(false);
    setTopBarHidden(false);
  }

  private onDisplayScaleRevChanged(): void {
    // 密度或界面缩放变更瞬间清零旧宿主宽度缓存，使底栏立即可基于最新 winWidthVp 重算并在下次 onAreaChange 精确落位
    this.dockHostWidthVp = 0;
  }

  private dockGeometry(): DockGeometryMetrics {
    const winW: number = this.dockViewportWidth();
    const customSlots: string[] = this.dockCustomOn ? this.customBottomSlots() : [];
    const customCaps: string[] = this.dockCustomOn ? this.customCapsuleItems() : [];
    return resolveDockGeometry({
      winWidthVp: winW,
      winHeightVp: this.winHeightVp,
      bottomInset: this.bottomInset,
      pagePadVp: resolvePagePad(winW),
      dockWidth: this.dockWidth,
      dockLayout: this.dockLayout,
      dockCustomOn: this.dockCustomOn,
      listenEntryOn: this.listenEntryOn,
      storyEntryOn: this.storyEntryOn,
      dockBottomOffsetVp: this.dockBottomOffsetVp,
      effectiveUiScale: this.effectiveUiScale,
      dockFollowSystemScale: this.dockFollowSystemScale,
      dockFollowSystemHeight: this.dockFollowSystemHeight,
      customCapsuleCount: customCaps.length,
      customOrbCount: this.dockCustomOn ? countDockBottomOrbs(customSlots) : 0,
      customHasCapsule: this.dockCustomOn && customSlots.indexOf('capsule') >= 0 && customCaps.length > 0,
      customSpacerCount: this.dockCustomOn ? countDockSpacers(customSlots) : 0,
      customAlign: this.effectiveDockAlign(),
      hideCapsuleLabel: this.shouldHideCapsuleLabel()
    });
  }

  private isCompactViewport(): boolean {
    return this.dockGeometry().compactViewport;
  }

  private dockGap(): number {
    return this.dockGeometry().gapVp;
  }

  private dockBottomMargin(): number {
    return resolveDockBottomMarginVp(this.bottomInset, this.isCompactViewport(), this.dockBottomOffsetVp);
  }

  private dockCollapseTranslateY(): number {
    return resolveDockCollapseTranslateYVp(
      this.bottomInset,
      this.isCompactViewport(),
      this.orbSize(),
      this.dockBottomOffsetVp
    );
  }

  private shouldHideCapsuleLabel(): boolean {
    if (this.dockWidth === 'mini') {
      return true;
    }
    return this.dockCustomOn && this.dockLabelMode === DOCK_LABEL_MODE_ICON_ONLY;
  }

  private customCapsuleItems(): string[] {
    const raw: string[] = parseDockKeyList(this.dockCapsuleItemsKey);
    const out: string[] = [];
    for (let i = 0; i < raw.length; i++) {
      if (isDockValidItemId(raw[i]) && out.indexOf(raw[i]) < 0 && out.length < DOCK_MAX_CAPSULE_ITEMS) {
        out.push(raw[i]);
      }
    }
    return out;
  }

  private customBottomSlots(): string[] {
    return resolveEffectiveBottomSlotsV2(
      this.dockBottomSlotsKey,
      this.dockCapsuleItemsKey,
      this.smartGripOn,
      this.smartGripSide,
      this.dockCustomSmartGrip
    );
  }

  private hasCustomCapsule(): boolean {
    return this.customBottomSlots().indexOf('capsule') >= 0 && this.customCapsuleItems().length > 0;
  }

  private customOrbSlotTokens(): string[] {
    const slots: string[] = this.customBottomSlots();
    const out: string[] = [];
    for (let i = 0; i < slots.length; i++) {
      if (isDockOrbToken(slots[i])) {
        out.push(slots[i]);
      }
    }
    return out;
  }

  private effectiveDockAlign(): string {
    return resolveEffectiveDockAlign(
      this.dockCustomOn,
      this.dockBarAlign,
      this.dockLayout,
      this.smartGripOn,
      this.smartGripSide,
      this.dockCustomSmartGrip
    );
  }

  private dockViewportWidth(): number {
    if (this.dockHostWidthVp > 100) {
      return this.dockHostWidthVp;
    }
    return this.winWidthVp > 100 ? this.winWidthVp : 390;
  }

  private resolvedDockSlots(): string[] {
    if (this.dockCustomOn) {
      return this.customBottomSlots();
    }
    if (SmartGrip.isLeft(this.smartGripOn, this.smartGripSide)) {
      if (this.storyEntryOn) {
        return this.swapSearchStoryBtn
          ? ['story', 'search', 'capsule']
          : ['search', 'story', 'capsule'];
      }
      return ['search', 'capsule'];
    }
    if (this.storyEntryOn) {
      if (this.swapSearchStoryBtn) {
        return this.dockLayout === 'center'
          ? ['search', 'capsule', 'story']
          : ['capsule', 'search', 'story'];
      }
      return ['capsule', 'story', 'search'];
    }
    return ['capsule', 'search'];
  }

  private resolvedVisualDockSlots(): string[] {
    const raw: string[] = this.resolvedDockSlots();
    const out: string[] = [];
    for (let i = 0; i < raw.length; i++) {
      if (!isDockSpacerToken(raw[i])) {
        out.push(raw[i]);
      }
    }
    return out;
  }

  private hasDockSlot(slotId: string): boolean {
    return this.resolvedDockSlots().indexOf(slotId) >= 0;
  }

  private dockSlotOrderOf(slotId: string): number {
    const idx: number = this.resolvedVisualDockSlots().indexOf(slotId);
    return idx >= 0 ? idx : 0;
  }

  private shouldAnimateDockPosition(): boolean {
    return this.dockLayoutReady && !this.windowRotating;
  }

  private dockSwapAnim(slotId: string): AnimateParam {
    const s: string = Motion.normalizeAnimSpeed(this.animationSpeed);
    if (!Motion.isFlagship(this.motionMode)) {
      const classicCurve: ICurve = s === ANIM_SPEED_ELEGANT
        ? DOCK_SWAP_CLASSIC_ELEGANT
        : (s === ANIM_SPEED_FAST ? DOCK_SWAP_CLASSIC_FAST : DOCK_SWAP_CLASSIC_SPRING);
      const classicOpts: AnimateParam = { curve: classicCurve };
      return classicOpts;
    }
    if (slotId === 'search') {
      const orbCurve: ICurve = s === ANIM_SPEED_ELEGANT
        ? DOCK_SWAP_ORB_ELEGANT
        : (s === ANIM_SPEED_FAST ? DOCK_SWAP_ORB_FAST : DOCK_SWAP_ORB_SPRING);
      const searchOpts: AnimateParam = { curve: orbCurve };
      return searchOpts;
    }
    if (slotId === 'story') {
      const storyCurve: ICurve = s === ANIM_SPEED_ELEGANT
        ? DOCK_SWAP_STORY_ELEGANT
        : (s === ANIM_SPEED_FAST ? DOCK_SWAP_STORY_FAST : DOCK_SWAP_STORY_SPRING);
      const storyOpts: AnimateParam = { delay: Motion.scaleDelay(14, s), curve: storyCurve };
      return storyOpts;
    }
    const capCurve: ICurve = s === ANIM_SPEED_ELEGANT
      ? DOCK_SWAP_CAPSULE_ELEGANT
      : (s === ANIM_SPEED_FAST ? DOCK_SWAP_CAPSULE_FAST : DOCK_SWAP_CAPSULE_SPRING);
    const capOpts: AnimateParam = { delay: Motion.scaleDelay(16, s), curve: capCurve };
    return capOpts;
  }

  private dockSwapIconAnim(): AnimateParam {
    const s: string = Motion.normalizeAnimSpeed(this.animationSpeed);
    if (Motion.isFlagship(this.motionMode)) {
      const iconCurve: ICurve = s === ANIM_SPEED_ELEGANT
        ? DOCK_SWAP_ICON_ELEGANT
        : (s === ANIM_SPEED_FAST ? DOCK_SWAP_ICON_FAST : DOCK_SWAP_ICON_SPRING);
      const opts: AnimateParam = { curve: iconCurve };
      return opts;
    }
    return Motion.flagshipSnappy(0, s);
  }

  private dockSlotLeftVp(slotId: string): number {
    const slots: string[] = this.resolvedDockSlots();
    const idx: number = slots.indexOf(slotId);
    if (idx < 0) {
      return 0;
    }
    const winW: number = this.dockViewportWidth();
    const gap: number = this.dockGap();
    const align: string = this.effectiveDockAlign();
    const capW: number = this.resolvedCapsuleWidth();
    const orbW: number = this.orbSize();

    // 自定义模式且包含弹性 spacer：按 spacer 均分剩余宽度，支持任意编组与非对称留白
    if (this.dockCustomOn && hasDockSpacer(slots)) {
      const sidePad: number = resolvePagePad(winW);
      const containerW: number = winW >= BREAKPOINT_SM_END ? Math.min(winW, 680) : winW;
      const containerLeft: number = (winW - containerW) * 0.5;
      const innerLeft: number = containerLeft + sidePad;
      const innerRight: number = containerLeft + containerW - sidePad;
      const innerW: number = Math.max(0, innerRight - innerLeft);
      let fixedW: number = 0;
      const spCount: number = Math.max(1, countDockSpacers(slots));
      for (let i = 0; i < slots.length; i++) {
        const s: string = slots[i];
        if (isDockSpacerToken(s)) {
          continue;
        }
        if (i > 0 && !isDockSpacerToken(slots[i - 1])) {
          fixedW += gap;
        }
        fixedW += s === 'capsule' ? capW : orbW;
      }
      const spacerW: number = Math.max(4, (innerW - fixedW) / spCount);
      let cursor: number = innerLeft;
      for (let i = 0; i < slots.length; i++) {
        const s: string = slots[i];
        if (isDockSpacerToken(s)) {
          cursor += spacerW;
          continue;
        }
        if (i > 0 && !isDockSpacerToken(slots[i - 1])) {
          cursor += gap;
        }
        if (i === idx) {
          return cursor;
        }
        cursor += s === 'capsule' ? capW : orbW;
      }
      return innerLeft;
    }

    const widths: number[] = [];
    let totalContentW: number = 0;
    for (let i = 0; i < slots.length; i++) {
      const w: number = slots[i] === 'capsule' ? capW : orbW;
      widths.push(w);
      totalContentW += w;
    }
    if (slots.length > 1) {
      totalContentW += (slots.length - 1) * gap;
    }

    if (align === 'center' || (align === 'split' && slots.length < 2)) {
      let cursor: number = Math.max(0, (winW - totalContentW) * 0.5);
      for (let i = 0; i < idx; i++) {
        cursor += widths[i] + gap;
      }
      return cursor;
    }

    const sidePad: number = resolvePagePad(winW);
    const containerW: number = (align === 'split' && winW >= BREAKPOINT_SM_END) ? Math.min(winW, 680) : winW;
    const containerLeft: number = (winW - containerW) * 0.5;
    const innerLeft: number = containerLeft + sidePad;
    const innerRight: number = containerLeft + containerW - sidePad;
    const innerW: number = Math.max(0, innerRight - innerLeft);

    if (align === 'left') {
      let cursor: number = innerLeft;
      for (let i = 0; i < idx; i++) {
        cursor += widths[i] + gap;
      }
      return cursor;
    }
    if (align === 'right') {
      let cursor: number = Math.max(innerLeft, innerRight - totalContentW);
      for (let i = 0; i < idx; i++) {
        cursor += widths[i] + gap;
      }
      return cursor;
    }

    if (slots.length === 2) {
      if (idx === 0) {
        return innerLeft;
      }
      return Math.max(innerLeft + widths[0] + gap, innerRight - widths[1]);
    }

    if (slots[0] === 'capsule') {
      if (idx === 0) {
        return innerLeft;
      }
      let rightGroupW: number = 0;
      for (let i = 1; i < slots.length; i++) {
        rightGroupW += widths[i];
        if (i > 1) {
          rightGroupW += gap;
        }
      }
      let rightCursor: number = Math.max(innerLeft + widths[0] + gap, innerRight - rightGroupW);
      for (let i = 1; i < idx; i++) {
        rightCursor += widths[i] + gap;
      }
      return rightCursor;
    }
    if (slots[slots.length - 1] === 'capsule') {
      if (idx === slots.length - 1) {
        let leftGroupW: number = 0;
        for (let i = 0; i < slots.length - 1; i++) {
          leftGroupW += widths[i] + gap;
        }
        return Math.max(innerLeft + leftGroupW, innerRight - widths[idx]);
      }
      let cursor: number = innerLeft;
      for (let i = 0; i < idx; i++) {
        cursor += widths[i] + gap;
      }
      return cursor;
    }

    let sumW: number = 0;
    for (let i = 0; i < widths.length; i++) {
      sumW += widths[i];
    }
    const splitStep: number = Math.max(gap, (innerW - sumW) / Math.max(1, slots.length - 1));
    let cursor: number = innerLeft;
    for (let i = 0; i < idx; i++) {
      cursor += widths[i] + splitStep;
    }
    return cursor;
  }

  private resolvedCapsuleWidth(): number {
    return this.dockGeometry().capsuleWidthVp;
  }

  private orbSize(): number {
    return this.dockGeometry().orbSizeVp;
  }

  private tabSymbol(i: number, active: boolean): Resource {
    if (i === 0) {
      return active ? $r('sys.symbol.house_fill') : $r('sys.symbol.house');
    }
    if (i === 1) {
      return active ? $r('sys.symbol.bolt_fill') : $r('sys.symbol.bolt');
    }
    if (i === 3) {
      return active ? $r('sys.symbol.headphones_fill') : $r('sys.symbol.headphones');
    }
    return active ? $r('sys.symbol.person_fill') : $r('sys.symbol.person');
  }

  private pushAfterCleanNav(route: string, param: Object | null): void {
    if (this.deferredPushTimer >= 0) {
      clearTimeout(this.deferredPushTimer);
      this.deferredPushTimer = -1;
    }
    const doPush = (): void => {
      if (route === 'story') {
        const storyParam: StoryRouteParam = param !== null ? (param as StoryRouteParam) : {};
        pushFreshStoryRoute(this.stack, storyParam);
      } else {
        this.stack.pushPathByName(route, param);
      }
    };
    const flushed: boolean = HeroTransition.flushActiveNavTransition();
    if (flushed) {
      this.deferredPushTimer = setTimeout(() => {
        this.deferredPushTimer = -1;
        doPush();
      }, 24);
    } else {
      doPush();
    }
  }

  private openSearchFromNode(nodeId: string, radiusVp: number): void {
    const names: string[] = this.stack.getAllPathName();
    if (names.length > 0 && names[names.length - 1] === 'search') {
      return;
    }
    Haptics.tap();
    if (!this.isDockCollapsed()) {
      HeroTransition.captureForSearch(this.getUIContext(), nodeId, radiusVp);
    } else {
      HeroTransition.clearPendingSearchSource();
    }
    this.pushAfterCleanNav('search', null);
  }

  private openSearch(): void {
    this.openSearchFromNode(this.searchOrbNodeId, this.orbSize() / 2);
  }

  private openStoryFromNode(nodeId: string, radiusVp: number): void {
    const names: string[] = this.stack.getAllPathName();
    if (names.length > 0 && names[names.length - 1] === 'story') {
      return;
    }
    Haptics.tap();
    if (!this.isDockCollapsed()) {
      HeroTransition.captureForStory(this.getUIContext(), nodeId, radiusVp);
    } else {
      HeroTransition.clearPendingStorySource();
    }
    const p: StoryRouteParam = {};
    this.pushAfterCleanNav('story', p);
  }

  private openStory(): void {
    this.openStoryFromNode(this.storyOrbNodeId, this.orbSize() / 2);
  }

  private triggerDockItem(id: string, sourceNodeId: string): void {
    if (isDockPrimaryId(id)) {
      this.switchTab(dockTabIdToIndex(id));
      return;
    }
    if (id === 'search') {
      this.openSearchFromNode(sourceNodeId, this.orbSize() / 2);
      return;
    }
    if (id === 'story') {
      this.openStoryFromNode(sourceNodeId, this.orbSize() / 2);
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
    Haptics.tap();
    this.pushAfterCleanNav(route, null);
  }

  private isDockCollapsed(): boolean {
    return isShellDockAutoCollapsed(this.dockAutoHide, this.dockAlwaysShow, this.dockHidden, this.tabIdx);
  }

  private bottomAudioOccupiesViewport(): boolean {
    return isBottomAudioMiniBarOccupying(this.audioActive, this.audioPlayerSheetOpen, this.audioMiniRightMode);
  }

  private reservedOrbSizeVp(): number {
    const geo: DockGeometryMetrics = this.dockGeometry();
    // 自定义多槽位会压缩圆钮，但 AudioMiniBar 仍以基础高度定位。
    return this.bottomAudioOccupiesViewport()
      ? Math.max(geo.orbSizeVp, resolveDockBaseOrbSizeVp(this.dockWidth, geo.compactViewport, this.dockFollowSystemHeight))
      : geo.orbSizeVp;
  }

  private bottomLayout(): ShellBottomLayout {
    return resolveShellBottomLayout(this.viewportBottomInsetVp(), this.bottomBarMaskStyle);
  }

  /** 列表末项与冷启动飞入封面共用同一条无遮挡底边。 */
  private viewportBottomInsetVp(): number {
    const sideRail: boolean = this.isSideRailActive();
    const audio: boolean = this.bottomAudioOccupiesViewport();
    const sideReserve: number = sideRail
      ? resolveShellTabBottomReserveVp(this.bottomInset, Tokens.dockReserve, this.tabIdx === 2 ? 22 : 18, 0, true, audio)
      : 0;
    return resolveShellViewportBottomInsetVp(
      this.bottomInset, this.dockBottomMargin(), this.reservedOrbSizeVp(), this.isDockCollapsed(),
      sideRail, audio, sideReserve, this.bottomBarMaskStyle
    );
  }

  private effectiveShellNavMode(): TabletNavMode {
    return resolveEffectiveShellNavMode(this.tabletNavMode, this.dockViewportWidth());
  }

  private isSideRailActive(): boolean {
    return this.effectiveShellNavMode() !== TABLET_NAV_MODE_BOTTOM;
  }

  private resolvedSideRailItems(): string[] {
    return resolveSideRailItems(
      this.dockCustomOn,
      this.dockCapsuleItemsKey,
      this.dockBottomSlotsKey,
      this.listenEntryOn,
      this.storyEntryOn
    );
  }

  private setSideRailCollapsed(nextCollapsed: boolean): void {
    this.tabletNavCollapsed = nextCollapsed;
    AppStorage.setOrCreate(StorageKeys.TABLET_NAV_COLLAPSED, nextCollapsed);
  }

  /** 方向感知阶梯延时：隐藏时右侧浮岛先退，恢复时左侧浮岛先回 */
  private dockPartAnim(orderFromLeft: number): AnimateParam {
    const hiding: boolean = this.isDockCollapsed();
    const totalParts: number = Math.max(1, this.resolvedVisualDockSlots().length);
    const maxRank: number = Math.max(0, totalParts - 1);
    const rank: number = hiding ? Math.max(0, maxRank - orderFromLeft) : orderFromLeft;
    return Motion.oneByOneAnim(rank, this.motionMode, 34, 8, this.animationSpeed);
  }

  private dockTabLabelFontSize(): number {
    return this.dockGeometry().tabLabelFontSize;
  }

  private dockTabIconFontSize(): number {
    return this.dockGeometry().tabIconFontSize;
  }

  private dockTabItemSpace(): number {
    return this.dockGeometry().tabItemSpaceVp;
  }

  private isDockGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassDockOn);
  }

  @Builder
  dockTabButton(i: number, label: string) {
    Column({ space: this.dockTabItemSpace() }) {
      Stack({ alignContent: Alignment.TopEnd }) {
        SymbolGlyph(this.tabSymbol(i, this.tabIdx === i))
          .fontSize(this.dockTabIconFontSize())
          .maxFontScale(1.15)
          .fontColor([this.tabIdx === i
            ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            : Mat.dockTabIcon(this.themeDark, this.isDockGlassOn(), this.materialQuality, this.dockGlassStrength, this.floatingGlassInvertMode)])
          .symbolEffect(Motion.replaceEffect(), this.tabSwitchTick)

        if (i === 1 && this.dynamicBadgeRenderState().visible) {
          Stack() {
            if (this.dynamicBadgeRenderState().dotOnly) {
              Row()
                .width(7.5)
                .height(7.5)
                .borderRadius(4)
                .backgroundColor('#EF4444')
                .offset({ x: 3.5, y: -2 })
            } else {
              Text(this.dynamicBadgeRenderState().text)
                .fontSize(8.5)
                .maxFontScale(1.1)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFFFFF')
                .textAlign(TextAlign.Center)
                .constraintSize({ minWidth: 14 })
                .padding({ left: 3.5, right: 3.5, top: 0.5, bottom: 0.5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor('#EF4444')
                .contentTransition(this.dynamicBadgeRenderState().allowNumericTransition
                  ? Motion.numTransitionIfPos(this.dynamicBadgeRenderState().numericCount)
                  : undefined)
                .offset({ x: this.dynamicBadgeOffsetX(this.dynamicBadgeRenderState().text), y: -5 })
            }
          }
          .id('dock_tab_dynamic_badge')
          .clip(false)
          .hitTestBehavior(HitTestMode.None)
        }
      }
      .clip(false)
      if (!this.shouldHideCapsuleLabel()) {
        Text(label)
          .fontSize(this.dockTabLabelFontSize())
          .maxFontScale(1.15)
          .maxLines(1)
          .fontWeight(this.tabIdx === i ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(this.tabIdx === i
            ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            : Mat.dockTabFg(this.themeDark, this.isDockGlassOn(), this.materialQuality, this.dockGlassStrength, this.floatingGlassInvertMode))
      }
    }
    .id('dock_tab_' + dockIndexToTabId(i))
    .layoutWeight(1)
    .height('100%')
    .clip(false)
    .borderRadius(Tokens.rPill)
    .backgroundColor(shouldShowDockActiveBg(this.tabIdx === i, this.dockActiveBg)
      ? (this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
      : Color.Transparent)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .accessibilityText(
      i === 1 && this.dynamicBadgeRenderState().visible
        ? (this.dynamicBadgeRenderState().dotOnly
          ? (label + '，有新动态')
          : (label + '，' + this.dynamicBadgeRenderState().text + '条新动态'))
        : label
    )
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      this.switchTab(i);
    })
  }

  @Builder
  dockActionTabButton(id: string) {
    Stack({ alignContent: Alignment.TopEnd }) {
      Column({ space: this.dockTabItemSpace() }) {
        SymbolGlyph(dockItemSymbol(id, false))
          .fontSize(this.dockTabIconFontSize())
          .maxFontScale(1.15)
          .fontColor([shouldAccentDockItemIcon(id, false)
            ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            : Mat.dockTabIcon(this.themeDark, this.isDockGlassOn(), this.materialQuality, this.dockGlassStrength, this.floatingGlassInvertMode)])
        if (!this.shouldHideCapsuleLabel()) {
          Text(dockButtonLabel(id))
            .fontSize(this.dockTabLabelFontSize())
            .maxFontScale(1.15)
            .maxLines(1)
            .fontWeight(FontWeight.Medium)
            .fontColor(Mat.dockTabFg(this.themeDark, this.isDockGlassOn(), this.materialQuality, this.dockGlassStrength, this.floatingGlassInvertMode))
        }
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(HorizontalAlign.Center)

      if (id === 'message' && this.mineUnreadMsg > 0) {
        Text(this.mineUnreadMsg > 99 ? '99+' : String(this.mineUnreadMsg))
          .fontSize(8.5)
          .maxFontScale(1.1)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .padding({ left: 4, right: 4, top: 0.5, bottom: 0.5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor('#EF4444')
          .margin({ top: 3, right: 4 })
          .hitTestBehavior(HitTestMode.None)
      }
    }
    .id(id === 'story' ? this.storyTabNodeId : (id === 'search' ? this.searchTabNodeId : ('dock_tab_' + id)))
    .layoutWeight(1)
    .height('100%')
    .borderRadius(Tokens.rPill)
    .backgroundColor(Color.Transparent)
    .accessibilityText(dockItemTitle(id))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      const nodeId: string = id === 'story' ? this.storyTabNodeId : (id === 'search' ? this.searchTabNodeId : '');
      this.triggerDockItem(id, nodeId);
    })
  }

  @Builder
  dockMainCapsuleBar() {
    Row() {
      if (!this.dockCustomOn) {
        this.dockTabButton(0, '首页')
        this.dockTabButton(1, '动态')
        if (this.listenEntryOn) {
          this.dockTabButton(3, '听')
        }
        this.dockTabButton(2, '我的')
      } else {
        ForEach(this.customCapsuleItems(), (id: string) => {
          if (isDockPrimaryId(id)) {
            this.dockTabButton(dockTabIdToIndex(id), dockButtonLabel(id))
          } else {
            this.dockActionTabButton(id)
          }
        }, (id: string) => 'cap_' + id)
      }
    }
    .width('100%')
    .height('100%')
    .padding({ left: 5, right: 5, top: 4, bottom: 4 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.floatingBg(this.isDockGlassOn(), true, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.dockEffect(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.dockGlassStrength))
    .border(Mat.floatingBorder(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.dockGlassStrength))
    .shadow(Mat.floatingShadow(this.isDockGlassOn(), true, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.dockCapsule(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.dockGlassStrength, this.floatingGlassInvertMode))
  }

  /** 紧贴主导航胶囊尺寸的横向 Tabs BarPosition.End 承载宿主：保留原生 ImmersiveMaterial 作用域且热区严格限定于胶囊自身 */
  @Builder
  dockMainCapsule() {
    Stack() {
      Tabs({ barPosition: BarPosition.End, barModifier: this.capsuleBarModifier }) {
        TabContent() {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.None)
        }
        .tabBar(this.dockMainCapsuleBar())
      }
      .vertical(false)
      .scrollable(false)
      .barOverlap(true)
      .barBackgroundColor(Color.Transparent)
      .barBackgroundBlurStyle(BlurStyle.NONE)
      .barWidth('100%')
      .barHeight('100%')
      .divider(null)
      .width('100%')
      .height('100%')
      .clip(false)
      .expandSafeArea([], [])
      .backgroundColor(Color.Transparent)
    }
    .clip(false)
    .backgroundColor(Color.Transparent)
    .translate({ y: this.isDockCollapsed() ? this.dockCollapseTranslateY() : 0 })
    .opacity(this.isDockCollapsed() ? 0 : 1)
    .animation(this.windowRotating ? null : this.dockPartAnim(this.dockSlotOrderOf('capsule')))
    .width(this.resolvedCapsuleWidth())
    .height(this.orbSize())
    .position({ x: this.dockSlotLeftVp('capsule'), y: this.dockSwapCapLiftY })
    .scale({ x: this.dockSwapCapScale, y: this.dockSwapCapScale })
    .animation(this.shouldAnimateDockPosition() ? this.dockSwapAnim('capsule') : null)
    .zIndex(this.dockSwapElevated ? 2 : 1)
    .hitTestBehavior(this.isDockCollapsed() ? HitTestMode.BLOCK_DESCENDANTS : HitTestMode.Default)
    .enabled(!this.isDockCollapsed())
  }

  @Builder
  searchOrbBar() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(21)
        .maxFontScale(1.15)
        .fontColor([Mat.dockIcon(this.themeDark, this.isDockGlassOn(), this.materialQuality, this.dockGlassStrength, this.floatingGlassInvertMode)])
        .rotate({ angle: this.dockSwapSearchTilt })
        .animation(this.shouldAnimateDockPosition() ? this.dockSwapIconAnim() : null)
    }
    .id(this.searchOrbNodeId)
    .width('100%')
    .height('100%')
    .borderRadius(this.orbSize() / 2)
    .backgroundColor(Mat.floatingBg(this.isDockGlassOn(), true, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.dockEffect(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.dockGlassStrength))
    .border(Mat.floatingBorder(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.dockGlassStrength))
    .shadow(Mat.floatingShadow(this.isDockGlassOn(), true, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.dockCapsule(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.dockGlassStrength, this.floatingGlassInvertMode))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      this.openSearch();
    })
  }

  @Builder
  searchOrb() {
    Stack() {
      Tabs({ barPosition: BarPosition.End, barModifier: this.searchBarModifier }) {
        TabContent() {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.None)
        }
        .tabBar(this.searchOrbBar())
      }
      .vertical(false)
      .scrollable(false)
      .barOverlap(true)
      .barBackgroundColor(Color.Transparent)
      .barBackgroundBlurStyle(BlurStyle.NONE)
      .barWidth('100%')
      .barHeight('100%')
      .divider(null)
      .width('100%')
      .height('100%')
      .clip(false)
      .expandSafeArea([], [])
      .backgroundColor(Color.Transparent)
    }
    .clip(false)
    .backgroundColor(Color.Transparent)
    .translate({ y: this.isDockCollapsed() ? this.dockCollapseTranslateY() : 0 })
    .opacity(this.isDockCollapsed() ? 0 : 1)
    .animation(this.windowRotating ? null : this.dockPartAnim(this.dockSlotOrderOf('search')))
    .width(this.orbSize())
    .height(this.orbSize())
    .position({ x: this.dockSlotLeftVp('search'), y: this.dockSwapSearchLiftY })
    .scale({ x: this.dockSwapSearchScale, y: this.dockSwapSearchScale })
    .animation(this.shouldAnimateDockPosition() ? this.dockSwapAnim('search') : null)
    .zIndex(this.dockSwapElevated ? 5 : 2)
    .hitTestBehavior(this.isDockCollapsed() ? HitTestMode.BLOCK_DESCENDANTS : HitTestMode.Default)
    .enabled(!this.isDockCollapsed())
  }

  @Builder
  storyOrbBar() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph(dockItemSymbol('story', false))
        .fontSize(22)
        .maxFontScale(1.15)
        .fontColor([shouldAccentDockItemIcon('story', false)
          ? (this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
          : Mat.dockIcon(this.themeDark, this.isDockGlassOn(), this.materialQuality, this.dockGlassStrength, this.floatingGlassInvertMode)])
        .rotate({ angle: this.dockSwapStoryTilt })
        .animation(this.shouldAnimateDockPosition() ? this.dockSwapIconAnim() : null)
    }
    .id(this.storyOrbNodeId)
    .width('100%')
    .height('100%')
    .borderRadius(this.orbSize() / 2)
    .backgroundColor(Mat.floatingBg(this.isDockGlassOn(), true, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.dockEffect(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.dockGlassStrength))
    .border(Mat.floatingBorder(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.dockGlassStrength))
    .shadow(Mat.floatingShadow(this.isDockGlassOn(), true, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.dockCapsule(this.isDockGlassOn(), true, this.themeDark, this.materialQuality, this.dockGlassStrength, this.floatingGlassInvertMode))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      this.openStory();
    })
  }

  @Builder
  storyOrb() {
    Stack() {
      Tabs({ barPosition: BarPosition.End, barModifier: this.storyBarModifier }) {
        TabContent() {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.None)
        }
        .tabBar(this.storyOrbBar())
      }
      .vertical(false)
      .scrollable(false)
      .barOverlap(true)
      .barBackgroundColor(Color.Transparent)
      .barBackgroundBlurStyle(BlurStyle.NONE)
      .barWidth('100%')
      .barHeight('100%')
      .divider(null)
      .width('100%')
      .height('100%')
      .clip(false)
      .expandSafeArea([], [])
      .backgroundColor(Color.Transparent)
    }
    .clip(false)
    .backgroundColor(Color.Transparent)
    .translate({ y: this.isDockCollapsed() ? this.dockCollapseTranslateY() : 0 })
    .opacity(this.isDockCollapsed() ? 0 : 1)
    .animation(this.windowRotating ? null : this.dockPartAnim(this.dockSlotOrderOf('story')))
    .width(this.orbSize())
    .height(this.orbSize())
    .position({ x: this.dockSlotLeftVp('story'), y: this.dockSwapStoryLiftY })
    .scale({ x: this.dockSwapStoryScale, y: this.dockSwapStoryScale })
    .animation(this.shouldAnimateDockPosition() ? this.dockSwapAnim('story') : null)
    .zIndex(this.dockSwapElevated ? 4 : 2)
    .hitTestBehavior(this.isDockCollapsed() ? HitTestMode.BLOCK_DESCENDANTS : HitTestMode.Default)
    .enabled(!this.isDockCollapsed())
  }

  /** 底部悬浮液态玻璃导航栏浮岛层：单树常驻定位（零销毁重建），默认模式保持零改动，自定义模式支持任意胶囊/圆钮/弹性间隔自由编排 */
  @Builder
  floatingDockBar() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (!this.dockCustomOn) {
        this.dockMainCapsule()
        if (this.hasDockSlot('story')) {
          this.storyOrb()
        }
        if (this.hasDockSlot('search')) {
          this.searchOrb()
        }
      } else {
        if (this.hasCustomCapsule()) {
          this.dockMainCapsule()
        }
        ForEach(this.customOrbSlotTokens(), (slotToken: string) => {
          Stack() {
            CustomDockOrb({
              itemId: dockOrbItemId(slotToken),
              active: isDockPrimaryId(dockOrbItemId(slotToken)) && dockTabIdToIndex(dockOrbItemId(slotToken)) === this.tabIdx,
              orbSize: this.orbSize(),
              unreadCount: dockOrbItemId(slotToken) === 'message'
                ? this.mineUnreadMsg
                : (dockOrbItemId(slotToken) === 'dynamic' ? this.dynamicBadgeRenderState().numericCount : 0),
              badgeDotOnly: dockOrbItemId(slotToken) === 'dynamic' &&
                this.dynamicBadgeRenderState().visible &&
                this.dynamicBadgeRenderState().dotOnly,
              heroNodeId: dockOrbItemId(slotToken) === 'search'
                ? this.searchOrbNodeId
                : (dockOrbItemId(slotToken) === 'story' ? this.storyOrbNodeId : ''),
              onTap: () => {
                const itemId: string = dockOrbItemId(slotToken);
                const nodeId: string = itemId === 'search'
                  ? this.searchOrbNodeId
                  : (itemId === 'story' ? this.storyOrbNodeId : '');
                this.triggerDockItem(itemId, nodeId);
              }
            })
          }
          .clip(false)
          .backgroundColor(Color.Transparent)
          .translate({ y: this.isDockCollapsed() ? this.dockCollapseTranslateY() : 0 })
          .opacity(this.isDockCollapsed() ? 0 : 1)
          .animation(this.windowRotating ? null : this.dockPartAnim(this.dockSlotOrderOf(slotToken)))
          .width(this.orbSize())
          .height(this.orbSize())
          .position({ x: this.dockSlotLeftVp(slotToken), y: 0 })
          .animation(this.shouldAnimateDockPosition() ? this.dockSwapAnim(dockOrbItemId(slotToken)) : null)
          .zIndex(2)
          .hitTestBehavior(this.isDockCollapsed() ? HitTestMode.BLOCK_DESCENDANTS : HitTestMode.Default)
          .enabled(!this.isDockCollapsed())
        }, (slotToken: string) => slotToken)
      }
    }
    .id('shell_floating_dock_bar')
    .width('100%')
    .height(this.orbSize())
    .margin({ bottom: this.dockBottomMargin() })
    .clip(false)
    .hitTestBehavior(this.isDockCollapsed() ? HitTestMode.BLOCK_DESCENDANTS : HitTestMode.None)
    .onAreaChange((_o: Area, n: Area) => {
      const w: number = Number(n.width);
      if (Number.isFinite(w) && w > 100 && Math.abs(w - this.dockHostWidthVp) > 0.5) {
        const firstMeasure: boolean = this.dockHostWidthVp <= 0;
        this.dockHostWidthVp = w;
        if (firstMeasure && !this.dockLayoutReady) {
          this.armDockPositionAnimSoon();
        }
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 背景始终按全屏裁剪，底栏显隐只调整滚动内容，避免壁纸二次缩放。
      if (this.visitedHome || this.tabIdx === 0) {
        HomeBackgroundView()
          .visibility(this.tabIdx === 0 ? Visibility.Visible : Visibility.None)
          .hitTestBehavior(HitTestMode.None)
      }

      // 透明与渐隐底栏下保持完整视口。纯色安全区统一在外层避让，不再给列表重复留白。
      Column() {
        // 主内容区（页签按需懒挂载 + 保活切换，冷启动首帧仅构建当前落地页签，彻底脱离整宽 Tabs TabBar 触控拦截）
        Stack() {
          if (this.visitedHome || this.tabIdx === 0) {
            Column() {
              HomeTabPage({ shellTailVp: this.bottomLayout().scrollEndVp })
            }
            .width('100%')
            .height('100%')
            .visibility(this.tabIdx === 0 ? Visibility.Visible : Visibility.None)
          }

          if (this.visitedDynamic || this.tabIdx === 1) {
            Column() {
              DynamicTabPage({ shellTailVp: this.bottomLayout().scrollEndVp })
            }
            .width('100%')
            .height('100%')
            .visibility(this.tabIdx === 1 ? Visibility.Visible : Visibility.None)
          }

          if (this.visitedMine || this.tabIdx === 2) {
            Column() {
              MineTabPage({ shellTailVp: this.bottomLayout().scrollEndVp })
            }
            .width('100%')
            .height('100%')
            .visibility(this.tabIdx === 2 ? Visibility.Visible : Visibility.None)
          }

          if (this.listenEntryOn && (this.visitedListen || this.tabIdx === 3)) {
            Column() {
              ListenTabPage({ shellTailVp: this.bottomLayout().scrollEndVp })
            }
            .width('100%')
            .height('100%')
            .visibility(this.tabIdx === 3 ? Visibility.Visible : Visibility.None)
          }
        }
        .width('100%')
        .layoutWeight(1)
        .clip(true)
        .opacity(this.tabContentOpacity)
        .translate({ x: this.tabContentShiftX })
        .scale({ x: this.tabContentScale, y: this.tabContentScale })

        ShellBottomSpacer({ insetVp: this.bottomLayout().fixedInsetVp })
          .hitTestBehavior(HitTestMode.None)
      }
      .width('100%')
      .height('100%')

      // 底部栏与安全区遮罩（位于主内容之上、悬浮底栏与音频条之下，HitTestMode.None 零触控拦截）
      if (this.bottomBarMaskStyle !== 'none') {
        BottomBarBackdrop({
          maskHeightVp: resolveShellBottomMaskHeightVp(
            this.bottomBarMaskStyle,
            this.bottomInset,
            this.dockBottomMargin(),
            this.reservedOrbSizeVp(),
            this.isDockCollapsed(),
            this.isSideRailActive(),
            this.bottomAudioOccupiesViewport()
          )
        })
          .id('shell_bottom_bar_backdrop')
          .zIndex(0)
      }

      // 独立悬浮导航层（默认全端底部悬浮，宽屏按需切换可收起左/右侧悬浮栏）
      if (this.isSideRailActive()) {
        ShellSideNavRail({
          side: this.effectiveShellNavMode(),
          tabIdx: this.tabIdx,
          tabSwitchTick: this.tabSwitchTick,
          collapsed: this.tabletNavCollapsed,
          autoHidden: this.isDockCollapsed(),
          items: this.resolvedSideRailItems(),
          searchHeroNodeId: this.searchOrbNodeId,
          storyHeroNodeId: this.storyOrbNodeId,
          dynBadgeVisible: this.dynamicBadgeRenderState().visible,
          dynBadgeDotOnly: this.dynamicBadgeRenderState().dotOnly,
          dynBadgeText: this.dynamicBadgeRenderState().text,
          dynBadgeNumeric: this.dynamicBadgeRenderState().numericCount,
          dynBadgeAllowNumericAnim: this.dynamicBadgeRenderState().allowNumericTransition,
          mineUnreadMsg: this.mineUnreadMsg,
          iconOnly: this.shouldHideCapsuleLabel(),
          onSelectItem: (itemId: string, sourceNodeId: string) => {
            this.triggerDockItem(itemId, sourceNodeId);
          },
          onToggleCollapsed: (nextCollapsed: boolean) => {
            this.setSideRailCollapsed(nextCollapsed);
          }
        })
      } else {
        this.floatingDockBar()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.themeBg)
    .onAreaChange((_o: Area, n: Area) => {
      const w: number = Number(n.width);
      if (Number.isFinite(w) && w > 100 && Math.abs(w - this.dockHostWidthVp) > 0.5) {
        const firstMeasure: boolean = this.dockHostWidthVp <= 0;
        this.dockHostWidthVp = w;
        if (firstMeasure && !this.dockLayoutReady) {
          this.armDockPositionAnimSoon();
        }
      }
    })
  }
}
