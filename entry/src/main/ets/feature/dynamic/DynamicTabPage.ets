import { CommonModifier, ComponentContent } from '@kit.ArkUI';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import {
  dynLayoutLabel,
  nextDynLayout,
  resolveDynamicColumns,
  resolveEffectiveDynLayout,
  resolvePagePad
} from '../../common/Adaptive';
import { AiCommentFoldBar } from '../../common/AiCommentFoldBar';
import { ArrayDataSource, computeVariableViewportWindow, ViewportWindowSlice } from '../../common/ArrayDataSource';
import { AiCommentTagBadge } from '../../common/AiContentLabel';
import { ChargedCommentBadge } from '../../common/ChargedCommentBadge';
import { AppCtx } from '../../common/AppCtx';
import { BiliLinkNavigator } from '../../common/BiliLinkNavigator';
import {
  DynamicPostComposeAction,
  resolveDynamicPostComposeAction,
  resolveRepostPreviewText
} from '../../common/DynamicLotteryJumpHelper';
import { DafeiyuCommentBanner } from '../../common/DafeiyuCommentBanner';
import { EmptyStateView, FloatingBarSpec, ShellBottomSpacer } from '../../common/Chrome';
import {
  FloatingRefreshController,
  FloatingRefreshTopSpacer,
  createHiddenRefreshContent,
  disposeHiddenRefreshContent
} from '../../common/FloatingRefreshIndicator';
import {
  PULL_REFRESH_TRIGGER_OFFSET_VP,
  shouldSuppressDuplicateOnRefreshing
} from '../../common/PullRefreshIndicatorPolicy';
import { DOCK_BOTTOM_OFFSET_DEFAULT, resolveDockContentReserveVp } from '../../common/DockConfig';
import {
  TABLET_NAV_MODE_BOTTOM,
  isShellSideRailActive,
  resolveSideRailContentBottomReserveVp
} from '../../common/TabletNavPolicy';
import { CommentImageStrip, CommentPicStrip, pickAndUploadCommentPics } from '../../common/CommentPicHelper';
import {
  COMMENT_SEND_IMMERSIVE_DEFAULT,
  CommentComposerFieldSpec,
  resolveCommentComposerFieldSpec,
  resolveCommentSendGlassActive
} from '../../common/CommentSendGlassPolicy';
import { CommentSendGlassButton } from '../../common/CommentSendGlassUi';
import { EmoteRichInput, EmoteRichInputController } from '../../common/EmoteRichInput';
import { HomeRcmdCache } from '../../core/storage/HomeRcmdCache';
import { FoldableCommentText } from '../../common/FoldableCommentText';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { pushFreshPlayerRoute } from '../../common/NavRouteHelper';
import { resolveDynamicMediaSourceSize, stepDynamicWindowGradually } from '../../common/ScrollPerfRules';
import {
  FLOATING_GLASS_INVERT_DEFAULT,
  FloatingGlassInvertMode,
  GLASS_COMMENT_ON_DEFAULT,
  GLASS_REGION_COMMENT,
  GLASS_REGION_SHEET,
  GLASS_SHEET_ON_DEFAULT,
  GLASS_STRENGTH_DEFAULT,
  Mat,
  resolveRegionGlassActive
} from '../../common/Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from '../../common/Motion';
import { VerifiedAvatarView } from '../../common/OfficialVerifyBadge';
import { EmotePickerBar, shouldBlockSelectableTextMouseScroll } from '../../common/RichEmoteText';
import { StorageKeys } from '../../common/StorageKeys';
import { resolveTabReselectDecision } from '../../common/TabReselectRefreshPolicy';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  ArticleDetailRouteParam,
  CommentItem,
  CommentJumpLink,
  DynamicDetailRouteParam,
  DynamicFeedItem,
  DynamicLiveUpItem,
  DynamicUpItem,
  PlayerRouteParam,
  UploadedDynPic,
  UpSpaceRouteParam
} from '../../common/Types';
import { BiliUserApi, DynamicFeedPage, DynamicPortalResult, DynamicThumbResult, DynamicUpListMoreResult } from '../../core/api/BiliUserApi';
import { HOME_TAB_LIVE, isHomeTabEnabled } from '../home/HomeTabsConfig';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import {
  buildChargedCommentStateSig,
  isChargedComment,
  resolveChargedCommentBadgeText,
  resolveChargedCommentToastText
} from '../../core/comment/ChargedCommentRules';
import {
  normalizeCommentCardSpacing
} from '../../core/comment/CommentSpacingPolicy';
import {
  COMMENT_LONG_PRESS_DURATION_MS,
  CommentTapGuardState,
  createCommentTapGuardState,
  markCommentCardTouchDown,
  markCommentCardTouchFinish,
  markCommentLongPressEnd,
  markCommentLongPressStart,
  markCommentTextCopied,
  markCommentTextSelectionChange,
  resetCommentTapGuard,
  resolveCommentCopyToastText,
  shouldEnableCommentTextSelection,
  shouldEnableWholeCommentLongPress
} from '../../core/comment/CommentCopyPolicy';
import {
  buildCommentUpSpaceRoute,
  buildLocalBlocklistSnapshot,
  diffLocalBlocklistSnapshots,
  LocalBlocklistDiff,
  LocalBlocklistSnapshot,
  toggleIdInList
} from '../../core/comment/CommentThreadHelpers';
import { BiliHttp } from '../../core/net/BiliHttp';
import { AiCommentGuard } from '../../core/filter/AiCommentGuard';
import { computeDynamicFilterSignature, HomeFilterEngine } from '../../core/filter/HomeFilterEngine';
import { BlockUserCoordinator } from '../../core/filter/BlockUserCoordinator';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { setDockHidden, setShellTabScrolled, setTopBarHidden, TopBarScrollTracker } from '../shell/ShellTopBar';
import {
  HOME_LOAD_MORE_ERROR_COOLDOWN_MS,
  isLoadMoreAutoCooldownActive,
  shouldTriggerBottomLoadMore,
  shouldTriggerFrameBeginLoadMore
} from '../home/HomeFeedLoadMoreRules';
import { DynBucketEntry, DynamicFeedCard, DynamicLayoutCalc, DynMasonryLayout } from './DynamicCardView';
import {
  DynamicFeedBoxLayout,
  SubReplySheetBoxLayout,
  SubReplySheetChromePolicy,
  resolveDynamicFeedBoxLayout,
  resolvePlayerPanelUsesSurfaceBg,
  resolveSubReplySheetBoxLayout,
  resolveSubReplySheetChrome
} from '../player/PlayerInfoBoxStylePolicy';
import { cloneDynamicItemWithStat, computeResolvedLikeCount, DynamicStatStore } from './DynamicStatStore';
import { DynamicUnreadCoordinator } from './DynamicUnreadCoordinator';
import {
  computeFollowNeighborOffsetX,
  computeFollowNeighborTopY,
  DYN_FOLLOW_LOADING_WATCHDOG_MS,
  DYN_FOLLOW_SKELETON_MAX_MS,
  DYN_SWIPE_DAMPED,
  DYN_SWIPE_DIRECT,
  DYN_SWIPE_FOLLOW,
  DynamicSlotViewPhase,
  DynamicSwipeDragEval,
  DynamicSwipeMode,
  DynamicSwipeReleaseDecision,
  DynamicViewportWindowPolicy,
  evaluateDynamicSwipeDrag,
  evaluateDynamicSwipeRelease,
  FollowCommitCacheAction,
  isDynamicEmptyCacheFresh,
  isDynamicNativeSwiperMode,
  isDynamicSwiperClickBlocked,
  needsActiveWindowExpansion,
  normalizeDynamicSwipeMode,
  reconcileDynamicUpIndexByMid,
  resolveDynamicEffectiveViewportHeight,
  resolveDynamicPerColumnMinVirtualize,
  resolveDynamicSlotViewPhase,
  resolveDynamicSwiperPrefetchTarget,
  resolveDynamicSwiperSyncIndex,
  resolveDynamicSwipeTarget,
  resolveDynamicViewportWindowPolicy,
  resolveFollowCommitCacheAction,
  resolveFollowPageStrideVp,
  resolveOtherFollowSlot,
  shouldAcceptDynamicSwiperTarget,
  shouldDeferFollowNeighborUiUpdate,
  shouldLoadMoreUpsForSwiperIndex,
  shouldRecoverStrandedFollowSkeleton,
  shouldRejectDynamicSwiperPan,
  shouldReuseAdoptedNeighborWindows,
  shouldReusePreparedFollowNeighbor,
  shouldUseFastDynamicSwiperAnimation
} from './DynamicSwipePolicy';
import {
  DynamicUpFeedHostCallbacks,
  DynamicUpFeedPane,
  DynamicUpPaneBridge,
  DynFeedCacheEntry,
  DynSwiperPageEntry
} from './DynamicUpFeedPane';

/**
 * 动态页主视图：
 * - 顶部关注 UP 主横滑头像栏（带未读圆点与高亮选中环）；
 * - 支持在动态内容区左右跟手滑屏切换 UP 主（带边界弹性阻尼、边缘液态玻璃目标预览与会话内缓存秒切），采用 Motion.horizontalSlide 方向性弹簧视差过渡；
 * - 图片支持全屏 geometryTransition 一镜到底查看，评论支持液态玻璃高帧率半模态。
 */
interface DynUpEntry {
  up: DynamicUpItem;
  index: number;
}

interface DynSlotCardCallbacks {
  lookupItem: (id: string) => DynamicFeedItem | null;
  lookupIndex: (id: string) => number;
  onOpenDetail: (d: DynamicFeedItem, focusComment: boolean) => void;
  onOpenAuthor: (d: DynamicFeedItem) => void;
  onOpenVideo: (
    bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string
  ) => void;
  onOpenBangumi: (
    seasonId: number, epId: number, title: string, cover: string, badge: string, showName: string, showFace: string
  ) => void;
  onOpenLive: (
    roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string
  ) => void;
  onOpenImage: (url: string, geoId: string) => void;
  onOpenLink: (link: CommentJumpLink) => void;
  onToggleLike: (d: DynamicFeedItem, idx: number) => void;
  onOpenRepost: (d: DynamicFeedItem) => void;
  onDelete: (d: DynamicFeedItem) => void;
  isSwipeClickBlocked: () => boolean;
}

@Component
export struct DynamicTabPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') @Watch('onWinWidthChange') winWidthVp: number = 390;
  @StorageLink('effectiveFontScale') effectiveFontScale: number = 1.0;
  @StorageLink('playerRouteActive') @Watch('onDynVisibilityDepChange') playerRouteActive: boolean = false;
  @StorageLink('navStackDepth') @Watch('onDynVisibilityDepChange') navStackDepth: number = 0;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink(StorageKeys.GLASS_SHEET_ON) glassSheetOn: boolean = GLASS_SHEET_ON_DEFAULT;
  @StorageLink(StorageKeys.GLASS_COMMENT_ON) glassCommentOn: boolean = GLASS_COMMENT_ON_DEFAULT;
  @StorageLink(StorageKeys.COMMENT_SEND_IMMERSIVE) commentSendImmersive: boolean = COMMENT_SEND_IMMERSIVE_DEFAULT;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.FLOATING_GLASS_INVERT_MODE) floatingGlassInvertMode: FloatingGlassInvertMode = FLOATING_GLASS_INVERT_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('dynLayout') @Watch('onExternalDynLayout') dynLayout: string = '';
  @StorageLink('dynShowUpBar') @Watch('onDynShowUpBarChange') dynShowUpBar: boolean = true;
  @StorageLink('dynSwipeDirectSwitch') dynSwipeDirectSwitch: boolean = PrefsStore.settings().dynSwipeDirectSwitch;
  @StorageLink(StorageKeys.DYN_SWIPE_MODE) @Watch('onDynSwipeModeChange') dynSwipeMode: string = PrefsStore.settings().dynSwipeMode;
  @StorageLink('topBarAutoHide') topBarAutoHide: boolean = false;
  @StorageLink('topBarHidden') topBarHidden: boolean = false;
  @StorageLink('dockAutoHide') dockAutoHide: boolean = false;
  @StorageLink(StorageKeys.DOCK_BOTTOM_OFFSET_VP) dockBottomOffsetVp: number = DOCK_BOTTOM_OFFSET_DEFAULT;
  @StorageLink(StorageKeys.TABLET_NAV_MODE) tabletNavMode: string = TABLET_NAV_MODE_BOTTOM;
  @StorageLink('upRemarkRev') upRemarkRev: number = 0;
  @StorageLink('shellTab') @Watch('onShellTabChange') shellTab: number = 0;
  @StorageLink('tabReselectTick') @Watch('onTabReselect') tabReselectTick: string = '';
  @StorageLink('authRefreshTick') @Watch('onAuthRefresh') authRefreshTick: number = 0;
  @StorageLink('dynFilterType') @Watch('onExternalFilterType') syncedFilterType: string = 'all';
  @StorageLink('dynComposeTick') @Watch('onExternalCompose') dynComposeTick: number = 0;
  @StorageLink('dynResetUpTick') @Watch('onExternalResetUp') dynResetUpTick: number = 0;
  @StorageLink('dynCycleLayoutTick') @Watch('onCycleLayoutTick') dynCycleLayoutTick: number = 0;
  @StorageLink('filterRev') @Watch('onGlobalSettingsRev') filterRev: number = 0;
  @StorageLink('aiCommentFilterMode') aiCommentFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  @StorageLink('commentEnterToSend') commentEnterToSend: boolean = PrefsStore.settings().commentEnterToSend;
  @StorageLink('aiCommentThreshold') aiCommentThreshold: number = PrefsStore.settings().aiCommentThreshold;
  @StorageLink('aiCommentAvatarScan') aiCommentAvatarScan: boolean = PrefsStore.settings().aiCommentAvatarScan;
  @StorageLink(StorageKeys.COMMENT_CARD_SPACING) commentCardSpacing: string = PrefsStore.settings().commentCardSpacing;
  @StorageLink(StorageKeys.COMMENT_COPY_MODE) commentCopyMode: string = PrefsStore.settings().commentCopyMode;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) @Watch('onInfoBoxStyleChange') playerInfoBoxStyle: string =
    PrefsStore.settings().playerInfoBoxStyle;

  private cachedBoxStyle: string = '';
  private cachedBoxLayoutMode: string = '';
  private cachedBoxWinW: number = -1;
  private cachedBoxCols: number = -1;
  private cachedBoxCardW: number = -1;
  private cachedBoxVal: DynamicFeedBoxLayout | undefined = undefined;

  private dynBoxLayout(): DynamicFeedBoxLayout {
    const style: string = this.playerInfoBoxStyle;
    const mode: string = this.layoutMode;
    const winW: number = this.winWidthVp;
    const cols: number = this.resolvedCols;
    const cardW: number = this.cardWidthVp;
    if (
      this.cachedBoxVal !== undefined &&
      this.cachedBoxStyle === style &&
      this.cachedBoxLayoutMode === mode &&
      this.cachedBoxWinW === winW &&
      this.cachedBoxCols === cols &&
      this.cachedBoxCardW === cardW
    ) {
      return this.cachedBoxVal;
    }
    const next: DynamicFeedBoxLayout = resolveDynamicFeedBoxLayout(
      style,
      mode,
      winW,
      resolvePagePad(winW),
      cols,
      cardW
    );
    this.cachedBoxStyle = style;
    this.cachedBoxLayoutMode = mode;
    this.cachedBoxWinW = winW;
    this.cachedBoxCols = cols;
    this.cachedBoxCardW = cardW;
    this.cachedBoxVal = next;
    return next;
  }

  private dynPageBg(): string {
    if (this.dynBoxLayout().usesSurfaceBg && resolvePlayerPanelUsesSurfaceBg(this.playerInfoBoxStyle, this.themeDark)) {
      return this.pal.surface;
    }
    return this.pal.bg;
  }

  private onInfoBoxStyleChange(): void {
    this.recomputeLayout(true, false);
  }

  @Provide('dynLayoutMode') layoutMode: string = 'large';
  @Provide('dynCardWidthVp') cardWidthVp: number = 362;
  @Provide('dynItemRev') dynItemRev: number = 0;
  @Provide('dynResolvedCols') resolvedCols: number = 1;
  @Provide('dynLayoutRev') layoutRev: number = 0;
  @Provide('dynActiveMid') activeSwiperMid: number = 0;
  @Provide('dynSwiperHasPinnedUpBar') swiperHasPinnedUpBar: boolean = false;
  @Provide('dynLiveUpsRev') liveUpsRev: number = 0;

  @State private loggedIn: boolean = false;
  @State private liveUps: DynamicLiveUpItem[] = [];
  @State @Watch('syncUpListDs') private upList: DynamicUpItem[] = [];
  @State private readUpMids: number[] = [];
  @State private loadingMoreUps: boolean = false;
  @State private selectedUpIdx: number = 0; // 0 = 全部关注, 1..N = upList[idx-1]
  @State private selectedMid: number = 0;
  @State private filterType: string = 'all';
  @State private items: DynamicFeedItem[] = [];
  @State private columnBuckets: DynBucketEntry[][] = [[]];
  @State private colWindows: ViewportWindowSlice[] = [];
  @State private loading: boolean = false;
  @State private refreshing: boolean = false;
  @State private loadingMore: boolean = false;
  @State private errorMsg: string = '';
  @State private scrolled: boolean = false;
  @State private slideForward: boolean = true;
  @State private activeSlot: number = 0; // 0 | 1 双槽原地晋升，杜绝跟手切 UP 时卡片重建与图片闪烁
  @State private slot0Mounted: boolean = true;
  @State private slot1Mounted: boolean = false;
  @State private slot0X: number = 0;
  @State private slot1X: number = 0;
  @State private slot0Y: number = 0;
  @State private slot1Y: number = 0;
  @State private slot0PaneKey: string = 'dyn_0_all';
  @State private slot1PaneKey: string = 'dyn_s1_init';
  @State private paneSlideTransitionOn: boolean = false;
  @State private followLoadingSkeletonOn: boolean = false;
  @State private hdrEntered: boolean = true;
  @State private dragOffsetX: number = 0;
  @State private exitingDragX: number = 0;
  @State private dragActive: boolean = false;
  @State private dragDirection: number = 0; // 1 = 左滑切下一位 UP，-1 = 右滑切上一位 UP
  @State private dragArmed: boolean = false;
  @State private followNeighborIdx: number = -1;
  @State private followNeighborDir: number = 0; // 1 = 右侧相邻 UP（下一位），-1 = 左侧相邻 UP（上一位）
  @State private followNeighborMid: number = -1;
  @State private followNeighborTopY: number = 0;
  @State private followNeighborLoading: boolean = false;
  @State private followNeighborError: string = '';
  @State private followNeighborItems: DynamicFeedItem[] = [];
  @State private followNeighborBuckets: DynBucketEntry[][] = [];
  @State private followNeighborWindows: ViewportWindowSlice[] = [];
  @State private followNeighborHasMore: boolean = false;
  @State private followSnapping: boolean = false;

  // 动态评论浮层
  @State private commentSheetOpen: boolean = false;
  @State private commentTarget: DynamicFeedItem | null = null;
  @State @Watch('syncCommentsDs') private comments: CommentItem[] = [];
  @State private commentsLoading: boolean = false;
  @State private commentSortMode: number = 3; // 3=热度 2=时间
  @State private commentDraft: string = '';
  @State private commentPics: UploadedDynPic[] = [];
  @State private commentUploading: boolean = false;
  @State @Watch('syncCommentsDs') private expandedCommentIds: string[] = [];
  @State @Watch('syncCommentsDs') private unfoldedAiCommentIds: string[] = [];
  private commentReqSeq: number = 0;
  private pageDisposed: boolean = false;
  private lastAiFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  private lastAiConfigSig: string = AiCommentGuard.configSignature(PrefsStore.settings());
  private lastDropFilterSig: string = AiCommentGuard.dropFilterSignature(PrefsStore.settings());
  private lastBlocklistSnap: LocalBlocklistSnapshot = buildLocalBlocklistSnapshot(
    PrefsStore.settings().homeFilter.blockedUps, PrefsStore.loadBlockedMids()
  );
  private lastDynFilterSig: string = '';
  private readonly aiCmtScopeKey: string = 'dyntab_cmt_' + String(Date.now());
  private readonly quickCommentCopyTapGuard: CommentTapGuardState = createCommentTapGuardState();
  private readonly composeInputCtrl: EmoteRichInputController = new EmoteRichInputController();

  // 发动态 / 转发动态半模态（支持多图 BFS 上传 + B 站表情选择，对齐 PiliNara）
  @State private composeSheetOpen: boolean = false;
  @State private composeRepostTarget: DynamicFeedItem | null = null;
  @State private composeDraft: string = '';
  @State private composeSending: boolean = false;
  @State private composePics: UploadedDynPic[] = [];
  @State private composeUploading: boolean = false;
  @State private composeEmoteOpen: boolean = false;

  private scroller: Scroller = new Scroller();
  private pullRefreshCtrl: FloatingRefreshController = new FloatingRefreshController();
  private hiddenRefreshContent: ComponentContent<Object> | undefined = undefined;
  private refreshInFlight: boolean = false;
  private upListScroller: ListScroller = new ListScroller();
  private topBarTracker: TopBarScrollTracker = new TopBarScrollTracker();
  private scrollViewportH: number = 0;
  private scrollContentH: number = 0;
  private lastExternalScrollActive: boolean = false;
  private itemById: Map<string, DynamicFeedItem> = new Map<string, DynamicFeedItem>();
  private indexById: Map<string, number> = new Map<string, number>();
  private feedCache: Map<string, DynFeedCacheEntry> = new Map<string, DynFeedCacheEntry>();
  private horizBarTouchActive: boolean = false;
  private lastHorizBarTouchAt: number = 0;
  private lastHorizSwipeEndAt: number = 0;
  private lastRawDragX: number = 0;
  private curDragOffsetX: number = 0;
  private curDragDirection: number = 0;
  private dragCommittedInGesture: boolean = false;
  private estMaxColH: number = 0;
  private nextOffset: string = '';
  private hasMore: boolean = false;
  private loadMoreAutoCooldownUntil: number = 0;
  private pageNum: number = 1;
  private upHasMore: boolean = false;
  private upOffset: string = '';
  private portalLoading: boolean = false;
  private feedReqSeq: number = 0;
  private hdrTimer: number = -1;
  private layoutScrollTimer: number = -1;
  private upCenterTimer: number = -1;
  private followSnapTimer: number = -1;
  private followSkeletonDemoteTimer: number = -1;
  private followLoadingWatchdogTimer: number = -1;
  private postCommitExpandTimer: number = -1;
  private postCommitExpandRetries: number = 0;
  private followAnimGen: number = 0;
  private followSnapTargetIdx: number = -1;
  private followSnapTargetMid: number = -1;
  private followCenteredTargetIdx: number = -1;
  private followNeighborItemById: Map<string, DynamicFeedItem> = new Map<string, DynamicFeedItem>();
  private followNeighborIndexById: Map<string, number> = new Map<string, number>();
  private followNeighborEstMaxColH: number = 0;
  private followNeighborFetchedReady: boolean = false;
  private followNeighborOffset: string = '';
  private followNeighborPageNum: number = 1;
  private feedStackWidthVp: number = 0;
  private feedStackTopY: number = 0;
  private prefetchEpoch: number = 0;
  private prefetchInFlight: Map<string, Promise<DynamicFeedPage | null>> = new Map<string, Promise<DynamicFeedPage | null>>();
  private lastAppliedWinW: number = 390;
  private pendingWinWidthSync: boolean = false;
  private readonly swipePreviewBarModifier: CommonModifier = new CommonModifier().clip(false).hitTestBehavior(HitTestMode.None);
  private readonly upListDs: ArrayDataSource<DynUpEntry> = new ArrayDataSource<DynUpEntry>();
  private readonly upSwiperDs: ArrayDataSource<DynSwiperPageEntry> = new ArrayDataSource<DynSwiperPageEntry>();
  private readonly upSwiperCtrl: SwiperController = new SwiperController();
  private readonly swiperPaneBridges: Map<number, DynamicUpPaneBridge> = new Map<number, DynamicUpPaneBridge>();
  private readonly commentsDs: ArrayDataSource<CommentItem> = new ArrayDataSource<CommentItem>();
  private readonly measuredCardH: Map<string, number> = new Map<string, number>();
  private readonly likingDynIds: Set<string> = new Set<string>();
  private lastWindowScrollY: number = 0;
  private upSwiperInitIdx: number = 0;
  private swiperDragging: boolean = false;
  private swiperGestureActive: boolean = false;
  private swiperPrewarmCancelledInDrag: boolean = false;
  private lastSwiperEndAt: number = 0;
  private swiperProgrammaticTargetIdx: number = -1;
  private swiperProgrammaticTimer: number = -1;
  private swiperDragGuardTimer: number = -1;
  private prevNativeSwiperMode: boolean = false;
  private readonly slot0CardCbs: DynSlotCardCallbacks = this.createSlotCardCallbacks(0);
  private readonly slot1CardCbs: DynSlotCardCallbacks = this.createSlotCardCallbacks(1);

  private createSlotCardCallbacks(slotId: number): DynSlotCardCallbacks {
    return {
      lookupItem: (id: string): DynamicFeedItem | null => this.lookupSlotItemById(slotId, id),
      lookupIndex: (id: string): number => this.lookupSlotIndexById(slotId, id),
      onOpenDetail: (d: DynamicFeedItem, focusComment: boolean): void => {
        if (!this.isSlotActive(slotId)) {
          return;
        }
        this.openDynamicDetail(d, focusComment);
      },
      onOpenAuthor: (d: DynamicFeedItem): void => {
        if (!this.isSlotActive(slotId)) {
          return;
        }
        this.openAuthorSpace(d);
      },
      onOpenVideo: (
        bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string
      ): void => {
        if (!this.isSlotActive(slotId)) {
          return;
        }
        this.openVideoCard(bvid, aid, title, cover, upName, upMid, upFace);
      },
      onOpenBangumi: (
        seasonId: number, epId: number, title: string, cover: string, badge: string, showName: string, showFace: string
      ): void => {
        if (!this.isSlotActive(slotId)) {
          return;
        }
        this.openBangumiCard(seasonId, epId, title, cover, badge, showName, showFace);
      },
      onOpenLive: (
        roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string
      ): void => {
        if (!this.isSlotActive(slotId)) {
          return;
        }
        this.openLiveRoom(roomId, title, cover, upName, upMid, upFace);
      },
      onOpenImage: (url: string, geoId: string): void => {
        if (!this.isSlotActive(slotId)) {
          return;
        }
        this.openBigImage(url, geoId);
      },
      onOpenLink: (link: CommentJumpLink): void => {
        if (!this.isSlotActive(slotId) || this.isSwipeClickBlocked()) {
          return;
        }
        void BiliLinkNavigator.open({
          stack: this.stack,
          rawUrl: link.url !== '' ? link.url : link.key,
          titleHint: link.title,
          linkKind: link.kind,
          picUrls: link.picUrls,
          picRid: link.picRid
        });
      },
      onToggleLike: (d: DynamicFeedItem, idx: number): void => {
        if (!this.isSlotActive(slotId)) {
          return;
        }
        this.toggleLike(d, idx);
      },
      onOpenRepost: (d: DynamicFeedItem): void => {
        if (!this.isSlotActive(slotId)) {
          return;
        }
        this.openComposeSheet(d);
      },
      onDelete: (d: DynamicFeedItem): void => {
        if (!this.isSlotActive(slotId)) {
          return;
        }
        this.handleDeleteDynamic(d);
      },
      isSwipeClickBlocked: (): boolean => !this.isSlotActive(slotId) || this.isSwipeClickBlocked()
    };
  }

  private slotCardCbs(slotId: number): DynSlotCardCallbacks {
    return slotId === 0 ? this.slot0CardCbs : this.slot1CardCbs;
  }

  private readonly swiperHostCallbacks: DynamicUpFeedHostCallbacks = {
    getLiveUps: (): DynamicLiveUpItem[] => this.liveUps,
    getFilterType: (): string => this.filterType,
    isSwipeClickBlocked: (): boolean => this.isSwipeClickBlocked(),
    onHorizBarTouch: (ev: TouchEvent): void => { this.markHorizBarTouch(ev); },
    onScrolledChange: (mid: number, sc: boolean): void => {
      if (this.selectedMid === mid && this.scrolled !== sc) {
        this.scrolled = sc;
      }
    },
    onRefreshPortal: async (): Promise<void> => {
      await this.refreshPortalOnlyForSwiper();
    },
    onSeedUpsFromFeed: (feedItems: DynamicFeedItem[]): void => {
      this.seedUpsFromFeedIfEmpty(feedItems);
    },
    onOpenDetail: (d: DynamicFeedItem, focusComment: boolean): void => {
      this.openDynamicDetail(d, focusComment);
    },
    onOpenAuthor: (d: DynamicFeedItem): void => {
      this.openAuthorSpace(d);
    },
    onOpenVideo: (bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string): void => {
      this.openVideoCard(bvid, aid, title, cover, upName, upMid, upFace);
    },
    onOpenBangumi: (seasonId: number, epId: number, title: string, cover: string, badge: string, showName: string, showFace: string): void => {
      this.openBangumiCard(seasonId, epId, title, cover, badge, showName, showFace);
    },
    onOpenLive: (roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string): void => {
      this.openLiveRoom(roomId, title, cover, upName, upMid, upFace);
    },
    onOpenImage: (url: string, geoId: string): void => {
      this.openBigImage(url, geoId);
    },
    onOpenLink: (link: CommentJumpLink): void => {
      void BiliLinkNavigator.open({
        stack: this.stack,
        rawUrl: link.url !== '' ? link.url : link.key,
        titleHint: link.title,
        linkKind: link.kind,
        picUrls: link.picUrls,
        picRid: link.picRid
      });
    },
    onToggleLike: (d: DynamicFeedItem, idx: number): void => {
      this.toggleLike(d, idx);
    },
    onOpenRepost: (d: DynamicFeedItem): void => {
      this.openComposeSheet(d);
    },
    onDelete: (d: DynamicFeedItem): void => {
      this.handleDeleteDynamic(d);
    },
    onOpenAllFollowLive: (): void => {
      Haptics.tap();
      if (!isHomeTabEnabled(PrefsStore.settings().homeTabs, HOME_TAB_LIVE)) {
        Toast.info('首页已隐藏「直播」频道，可在「首页与推荐 → 首页顶部频道标签」中恢复');
        return;
      }
      AppStorage.setOrCreate('homeLiveAreaId', -1);
      AppStorage.setOrCreate('homeActiveTab', 'live');
      this.shellTab = 0;
    }
  };

  private syncPinnedUpBarFlag(): void {
    const next: boolean = this.dynShowUpBar && this.upList.length > 0;
    if (this.swiperHasPinnedUpBar !== next) {
      this.swiperHasPinnedUpBar = next;
    }
  }

  private onDynShowUpBarChange(): void {
    this.syncPinnedUpBarFlag();
  }

  private syncUpSwiperDs(): void {
    const pages: DynSwiperPageEntry[] = [{
      key: 'dyn_page_all',
      mid: 0,
      uname: '全部动态',
      face: '',
      isLive: false,
      roomId: 0,
      liveTitle: ''
    }];
    for (let i = 0; i < this.upList.length; i++) {
      const u: DynamicUpItem = this.upList[i];
      pages.push({
        key: 'dyn_page_up_' + String(u.mid),
        mid: u.mid,
        uname: u.uname,
        face: u.face,
        isLive: u.isLive === true,
        roomId: u.roomId ?? 0,
        liveTitle: u.liveTitle ?? ''
      });
    }
    this.upSwiperDs.sync(
      pages,
      (p: DynSwiperPageEntry) => p.key,
      (a: DynSwiperPageEntry, b: DynSwiperPageEntry) =>
        a.mid === b.mid &&
        a.uname === b.uname &&
        a.face === b.face &&
        a.isLive === b.isLive &&
        a.roomId === b.roomId &&
        a.liveTitle === b.liveTitle
    );
    this.syncPinnedUpBarFlag();
  }

  private syncUpListDs(): void {
    const entries: DynUpEntry[] = [];
    for (let i = 0; i < this.upList.length; i++) {
      entries.push({ up: this.upList[i], index: i });
    }
    this.upListDs.sync(entries, (e: DynUpEntry) => String(e.up.mid));
    this.syncUpSwiperDs();
  }

  private syncCommentsDs(): void {
    this.commentsDs.sync(
      this.comments,
      (c: CommentItem) => c.rpid + '_' + (this.isDynTabCommentExpanded(c.rpid) ? 'e' : 'c') + '_' +
        (this.isDynTabUpComment(c) ? 'u' : '') + (c.upLiked === true ? 'l' : '') + '_' +
        (this.isAiFolded(c) ? ('af' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0) + (c.aiBotReason ?? '')) : 'an')
    );
  }

  private cardMeasureKey(itemId: string): string {
    return this.layoutMode + ':' + String(Math.round(this.cardWidthVp)) + ':' + itemId;
  }

  private buildMasonryWindowsForBuckets(
    buckets: DynBucketEntry[][],
    scrollY: number,
    previewTightOverscan: boolean,
    zeroBottomSpacer: boolean = previewTightOverscan,
    gradual: boolean = false
  ): ViewportWindowSlice[] {
    const cols: number = buckets.length;
    const vh: number = this.scrollViewportH > 120 ? this.scrollViewportH : 844;
    const headerOff: number = previewTightOverscan ? 0 : this.estimateHeaderOffsetVp();
    const effectiveScrollY: number = previewTightOverscan ? 0 : scrollY;
    const effectiveVh: number = resolveDynamicEffectiveViewportHeight(vh, effectiveScrollY, headerOff);
    const policy: DynamicViewportWindowPolicy = resolveDynamicViewportWindowPolicy(cols, previewTightOverscan, vh);
    const overscan: number = policy.overscanVp;
    const localY: number = previewTightOverscan ? 0 : Math.max(0, scrollY - headerOff);
    const rowGap: number = DynamicLayoutCalc.rowGap(
      this.layoutMode,
      this.cardWidthVp,
      this.playerInfoBoxStyle,
      this.winWidthVp,
      cols
    );
    const minVirtualize: number = resolveDynamicPerColumnMinVirtualize(policy.minVirtualizeCount, cols);
    const nextWins: ViewportWindowSlice[] = [];
    for (let c = 0; c < cols; c++) {
      const bucket: DynBucketEntry[] = buckets[c];
      const hs: number[] = new Array<number>(bucket.length);
      for (let i = 0; i < bucket.length; i++) {
        const it: DynamicFeedItem = bucket[i].item;
        const measured: number | undefined = this.measuredCardH.get(this.cardMeasureKey(it.id));
        hs[i] = measured !== undefined ? measured : DynamicLayoutCalc.estimateCardHeight(it, this.layoutMode, this.cardWidthVp);
      }
      const rawSlice: ViewportWindowSlice = computeVariableViewportWindow(hs, rowGap, localY, effectiveVh, overscan, minVirtualize);
      const prevSlice: ViewportWindowSlice | undefined = (!zeroBottomSpacer && !previewTightOverscan && c < this.colWindows.length)
        ? this.colWindows[c]
        : undefined;
      const slice: ViewportWindowSlice = (gradual && prevSlice !== undefined)
        ? stepDynamicWindowGradually(prevSlice, rawSlice, hs, rowGap, localY, effectiveVh, 1)
        : rawSlice;
      if (zeroBottomSpacer && slice.bottomSpacerVp > 0) {
        nextWins.push({
          startIdx: slice.startIdx,
          endIdx: slice.endIdx,
          topSpacerVp: slice.topSpacerVp,
          bottomSpacerVp: 0
        });
      } else {
        nextWins.push(slice);
      }
    }
    return nextWins;
  }

  private syncMasonryWindows(scrollY: number, force: boolean): void {
    const stepThreshold: number = this.resolvedCols >= 2 ? 96 : 140;
    if (!force && Math.abs(scrollY - this.lastWindowScrollY) < stepThreshold) {
      return;
    }
    this.lastWindowScrollY = scrollY;
    const nextWins: ViewportWindowSlice[] = this.buildMasonryWindowsForBuckets(
      this.columnBuckets,
      scrollY,
      false,
      false,
      !force
    );
    let changed: boolean = nextWins.length !== this.colWindows.length;
    for (let c = 0; !changed && c < nextWins.length; c++) {
      const prev: ViewportWindowSlice = this.colWindows[c];
      const slice: ViewportWindowSlice = nextWins[c];
      if (prev.startIdx !== slice.startIdx || prev.endIdx !== slice.endIdx ||
        Math.abs(prev.topSpacerVp - slice.topSpacerVp) >= 2 ||
        Math.abs(prev.bottomSpacerVp - slice.bottomSpacerVp) >= 2) {
        changed = true;
      }
    }
    if (force || changed || nextWins.length !== this.colWindows.length) {
      this.colWindows = nextWins;
    }
  }

  private isSlotActive(slotId: number): boolean {
    return this.activeSlot === slotId;
  }

  private isSlotMounted(slotId: number): boolean {
    return slotId === 0 ? this.slot0Mounted : this.slot1Mounted;
  }

  private setSlotMounted(slotId: number, mounted: boolean): void {
    if (slotId === 0) {
      this.slot0Mounted = mounted;
    } else {
      this.slot1Mounted = mounted;
    }
  }

  private slotXOf(slotId: number): number {
    return slotId === 0 ? this.slot0X : this.slot1X;
  }

  private setSlotX(slotId: number, x: number): void {
    if (slotId === 0) {
      this.slot0X = x;
    } else {
      this.slot1X = x;
    }
  }

  private slotYOf(slotId: number): number {
    return slotId === 0 ? this.slot0Y : this.slot1Y;
  }

  private setSlotY(slotId: number, y: number): void {
    if (slotId === 0) {
      this.slot0Y = y;
    } else {
      this.slot1Y = y;
    }
  }

  private slotPaneKeyOf(slotId: number): string {
    return slotId === 0 ? this.slot0PaneKey : this.slot1PaneKey;
  }

  private setSlotPaneKey(slotId: number, key: string): void {
    if (slotId === 0) {
      this.slot0PaneKey = key;
    } else {
      this.slot1PaneKey = key;
    }
  }

  private slotUpIdx(slotId: number): number {
    const activeVal: number = this.selectedUpIdx;
    const neighborVal: number = this.followNeighborIdx;
    return this.isSlotActive(slotId) ? activeVal : neighborVal;
  }

  private slotMid(slotId: number): number {
    const activeVal: number = this.selectedMid;
    const neighborVal: number = this.followNeighborMid;
    return this.isSlotActive(slotId) ? activeVal : neighborVal;
  }

  private slotItemsLen(slotId: number): number {
    const activeLen: number = this.items.length;
    const neighborLen: number = this.followNeighborItems.length;
    return this.isSlotActive(slotId) ? activeLen : neighborLen;
  }

  private slotLoading(slotId: number): boolean {
    const activeVal: boolean = this.loading;
    const neighborVal: boolean = this.followNeighborLoading;
    return this.isSlotActive(slotId) ? activeVal : neighborVal;
  }

  private slotViewPhase(slotId: number): DynamicSlotViewPhase {
    return resolveDynamicSlotViewPhase(
      this.isSlotActive(slotId),
      this.loading,
      this.items.length,
      this.followNeighborLoading,
      this.followNeighborItems.length,
      this.followLoadingSkeletonOn
    );
  }

  private slotError(slotId: number): string {
    const activeVal: string = this.errorMsg;
    const neighborVal: string = this.followNeighborError;
    return this.isSlotActive(slotId) ? activeVal : neighborVal;
  }

  private slotHasMore(slotId: number): boolean {
    const activeVal: boolean = this.hasMore;
    const neighborVal: boolean = this.followNeighborHasMore;
    return this.isSlotActive(slotId) ? activeVal : neighborVal;
  }

  private slotBucketsOf(slotId: number): DynBucketEntry[][] {
    const activeVal: DynBucketEntry[][] = this.columnBuckets;
    const neighborVal: DynBucketEntry[][] = this.followNeighborBuckets;
    return this.isSlotActive(slotId) ? activeVal : neighborVal;
  }

  private slotWindowsOf(slotId: number): ViewportWindowSlice[] {
    const activeVal: ViewportWindowSlice[] = this.colWindows;
    const neighborVal: ViewportWindowSlice[] = this.followNeighborWindows;
    return this.isSlotActive(slotId) ? activeVal : neighborVal;
  }

  private lookupSlotItemById(slotId: number, id: string): DynamicFeedItem | null {
    const map: Map<string, DynamicFeedItem> = this.isSlotActive(slotId) ? this.itemById : this.followNeighborItemById;
    const found: DynamicFeedItem | undefined = map.get(id);
    return found !== undefined ? found : null;
  }

  private lookupSlotIndexById(slotId: number, id: string): number {
    const map: Map<string, number> = this.isSlotActive(slotId) ? this.indexById : this.followNeighborIndexById;
    const idx: number | undefined = map.get(id);
    return idx !== undefined ? idx : 0;
  }

  private resolveSlotColumnWindow(slotId: number, colIdx: number, total: number): ViewportWindowSlice {
    const wins: ViewportWindowSlice[] = this.slotWindowsOf(slotId);
    if (colIdx < wins.length) {
      const w: ViewportWindowSlice = wins[colIdx];
      if (w.endIdx <= total && w.startIdx <= w.endIdx) {
        return w;
      }
    }
    return { startIdx: 0, endIdx: total, topSpacerVp: 0, bottomSpacerVp: 0 };
  }

  private visibleSlotColumnEntries(slotId: number, colIdx: number): DynBucketEntry[] {
    const buckets: DynBucketEntry[][] = this.slotBucketsOf(slotId);
    const bucket: DynBucketEntry[] = buckets.length > colIdx ? buckets[colIdx] : [];
    const w: ViewportWindowSlice = this.resolveSlotColumnWindow(slotId, colIdx, bucket.length);
    if (w.startIdx === 0 && w.endIdx === bucket.length) {
      return bucket;
    }
    return bucket.slice(w.startIdx, w.endIdx);
  }

  private flushImmediate(fn: () => void): void {
    try {
      this.getUIContext().animateToImmediately({ duration: 0 }, fn);
    } catch (_e) {
      fn();
    }
  }

  aboutToAppear(): void {
    this.hiddenRefreshContent = createHiddenRefreshContent(this.getUIContext());
    this.loggedIn = BiliHttp.hasLoginCookie();
    DynamicStatStore.syncAccountMid(BiliHttp.cookieMid());
    this.lastDynFilterSig = this.computeDynFilterSig(PrefsStore.settings());
    this.lastAppliedWinW = this.winWidthVp;
    this.prevNativeSwiperMode = this.isNativeSwiperMode();
    this.activeSwiperMid = this.selectedMid;
    this.upSwiperInitIdx = this.selectedUpIdx;
    this.syncUpSwiperDs();
    this.recomputeLayout(false, false);
    this.syncTopBarState();
    if (this.shellTab === 1) {
      DynamicUnreadCoordinator.onEnterDynamicTab();
      DynamicUnreadCoordinator.consumePendingAutoRefresh();
    }
    void this.initLoad();
    if (this.shellTab === 1) {
      this.onDynVisibilityDepChange();
      this.triggerHeaderSweep();
    }
  }

  private computeDynFilterSig(cfg: AppSettings): string {
    return computeDynamicFilterSignature(cfg);
  }

  private selectedUpItem(): DynamicUpItem | null {
    if (this.selectedUpIdx > 0 && (this.selectedUpIdx - 1) < this.upList.length) {
      return this.upList[this.selectedUpIdx - 1];
    }
    if (this.selectedMid > 0) {
      for (let i = 0; i < this.upList.length; i++) {
        if (this.upList[i].mid === this.selectedMid) {
          return this.upList[i];
        }
      }
    }
    return null;
  }

  private upBarEndOffsetVp(): number {
    const halfSpan: number = Math.floor((this.winWidthVp - 64) / 2);
    return Math.max(Tokens.pagePad, halfSpan);
  }

  /** 将当前选中的 UP 主平滑滚动至顶部横排正中央（选中「全部」时顺滑回到最左端） */
  private centerSelectedUp(targetIdx: number, smooth: boolean, delayMs: number = 0): void {
    const run = (): void => {
      if (this.pageDisposed || !this.dynShowUpBar || this.upList.length === 0) {
        return;
      }
      const safeIdx: number = Math.max(0, Math.min(this.upList.length, targetIdx));
      try {
        if (safeIdx === 0) {
          this.upListScroller.scrollToIndex(0, smooth, ScrollAlign.START);
        } else {
          this.upListScroller.scrollToIndex(safeIdx, smooth, ScrollAlign.CENTER);
        }
      } catch (_e) {
      }
    };
    if (this.upCenterTimer >= 0) {
      clearTimeout(this.upCenterTimer);
      this.upCenterTimer = -1;
    }
    if (delayMs > 0) {
      this.upCenterTimer = setTimeout(() => {
        this.upCenterTimer = -1;
        run();
      }, delayMs);
    } else {
      run();
    }
  }

  private applyPortalResult(portal: DynamicPortalResult, keepPrevUpsIfEmpty: boolean): void {
    const prevSelected: DynamicUpItem | null = this.selectedUpItem();
    this.liveUps = portal.liveUps;
    this.liveUpsRev += 1;
    if (portal.ups.length > 0 || !keepPrevUpsIfEmpty) {
      const nextUps: DynamicUpItem[] = portal.ups.slice();
      this.upHasMore = portal.upHasMore === true;
      this.upOffset = portal.upOffset ?? '';
      if (this.selectedMid > 0) {
        const nextMids: number[] = [];
        for (let i = 0; i < nextUps.length; i++) {
          nextMids.push(nextUps[i].mid);
        }
        let matchedIdx: number = resolveDynamicSwiperSyncIndex(this.selectedMid, nextMids);
        if (matchedIdx === 0 && prevSelected !== null && prevSelected.mid === this.selectedMid) {
          nextUps.unshift(prevSelected);
          matchedIdx = 1;
        }
        const prevIdx: number = this.selectedUpIdx;
        this.upList = nextUps;
        if (matchedIdx > 0) {
          this.selectedUpIdx = matchedIdx;
          this.activeSwiperMid = this.selectedMid;
          this.upSwiperInitIdx = matchedIdx;
          if (this.isNativeSwiperMode() && matchedIdx !== prevIdx) {
            try {
              this.upSwiperCtrl.changeIndex(matchedIdx, SwiperAnimationMode.NO_ANIMATION);
            } catch (_e) {
            }
          }
          this.centerSelectedUp(matchedIdx, false, 32);
        } else {
          this.selectedUpIdx = 0;
          this.selectedMid = 0;
          this.activeSwiperMid = 0;
          this.upSwiperInitIdx = 0;
          if (this.isNativeSwiperMode()) {
            try {
              this.upSwiperCtrl.changeIndex(0, SwiperAnimationMode.NO_ANIMATION);
            } catch (_e) {
            }
            this.ensureSwiperPaneLoaded(0);
          } else {
            this.clearFollowLoadingWatchdog();
            if (this.loading || this.followLoadingSkeletonOn) {
              this.loading = false;
              this.followLoadingSkeletonOn = false;
              if (this.items.length === 0 && this.loggedIn) {
                void this.loadFeed(true);
              }
            }
          }
        }
      } else {
        this.upList = nextUps;
      }
      this.reconcileFollowTargetsAfterUpListUpdate();
    }
  }

  private currentUpMids(): number[] {
    const mids: number[] = [];
    for (let i = 0; i < this.upList.length; i++) {
      mids.push(this.upList[i].mid);
    }
    return mids;
  }

  private reconcileFollowTargetsAfterUpListUpdate(): void {
    const mids: number[] = this.currentUpMids();
    if (this.followNeighborIdx >= 0 && this.followNeighborMid >= 0) {
      const nextNbrIdx: number = reconcileDynamicUpIndexByMid(mids, this.followNeighborMid, this.followNeighborIdx);
      if (nextNbrIdx >= 0) {
        this.followNeighborIdx = nextNbrIdx;
      } else if (!this.followSnapping && !this.dragActive) {
        this.clearFollowNeighborState();
      }
    }
    if (this.followSnapping && this.followSnapTargetIdx >= 0 && this.followSnapTargetMid >= 0) {
      this.followSnapTargetIdx = reconcileDynamicUpIndexByMid(mids, this.followSnapTargetMid, this.followSnapTargetIdx);
    }
  }

  private seedUpsFromFeedIfEmpty(feedItems: DynamicFeedItem[]): void {
    if (this.upList.length > 0 || feedItems.length === 0) {
      return;
    }
    const seen: Set<number> = new Set<number>();
    const liveByMid: Map<number, DynamicLiveUpItem> = new Map<number, DynamicLiveUpItem>();
    for (let i = 0; i < this.liveUps.length; i++) {
      if (this.liveUps[i].mid > 0) {
        liveByMid.set(this.liveUps[i].mid, this.liveUps[i]);
      }
    }
    const seeded: DynamicUpItem[] = [];
    for (let i = 0; i < feedItems.length; i++) {
      const d: DynamicFeedItem = feedItems[i];
      if (d.authorMid <= 0 || d.authorName === '' || seen.has(d.authorMid)) {
        continue;
      }
      seen.add(d.authorMid);
      const liveHit: DynamicLiveUpItem | undefined = liveByMid.get(d.authorMid);
      seeded.push({
        mid: d.authorMid,
        uname: d.authorName,
        face: d.authorFace,
        hasUpdate: false,
        isLive: liveHit !== undefined,
        roomId: liveHit !== undefined ? liveHit.roomId : 0,
        liveTitle: liveHit !== undefined ? liveHit.title : ''
      });
    }
    if (seeded.length > 0) {
      this.upList = seeded;
    }
  }

  private async loadMoreUps(): Promise<void> {
    if (this.loadingMoreUps || !this.upHasMore || this.upOffset === '' || !this.loggedIn) {
      return;
    }
    this.loadingMoreUps = true;
    try {
      const more: DynamicUpListMoreResult = await BiliUserApi.fetchDynamicUpListMore(this.upOffset, this.liveUps);
      if (this.pageDisposed) {
        return;
      }
      this.upHasMore = more.hasMore;
      this.upOffset = more.offset;
      if (more.ups.length > 0) {
        const seen: Set<number> = new Set<number>();
        for (let i = 0; i < this.upList.length; i++) {
          seen.add(this.upList[i].mid);
        }
        const merged: DynamicUpItem[] = this.upList.slice();
        for (let i = 0; i < more.ups.length; i++) {
          if (!seen.has(more.ups[i].mid)) {
            seen.add(more.ups[i].mid);
            merged.push(more.ups[i]);
          }
        }
        this.upList = merged;
      }
    } finally {
      if (!this.pageDisposed) {
        this.loadingMoreUps = false;
      }
    }
  }

  private estimateHeaderOffsetVp(): number {
    let h: number = FloatingBarSpec.contentTopPad(this.topInset, false);
    if (this.dynShowUpBar && this.upList.length > 0) {
      h += 98;
    }
    if (this.dynShowUpBar && this.selectedUpIdx === 0 && this.liveUps.length > 0) {
      h += 96;
    }
    return h;
  }

  private setDynamicItems(
    next: DynamicFeedItem[],
    forceScrollZero: boolean = false,
    compactInitialWindow: boolean = false
  ): void {
    this.clearPostCommitExpandTimer();
    this.itemById.clear();
    this.indexById.clear();
    for (let i = 0; i < next.length; i++) {
      this.itemById.set(next[i].id, next[i]);
      this.indexById.set(next[i].id, i);
    }
    this.items = next;
    const masonry: DynMasonryLayout = DynamicLayoutCalc.distribute(
      next,
      this.resolvedCols,
      this.layoutMode,
      this.cardWidthVp,
      this.playerInfoBoxStyle,
      this.winWidthVp
    );
    this.columnBuckets = masonry.buckets;
    this.estMaxColH = masonry.maxColHeight;
    this.dynItemRev += 1;
    let curY: number = 0;
    if (!forceScrollZero) {
      try {
        const off = this.scroller.currentOffset();
        curY = off !== undefined ? off.yOffset : 0;
      } catch (_e) {
      }
    }
    if (compactInitialWindow && next.length > 0) {
      this.lastWindowScrollY = 0;
      this.colWindows = this.buildMasonryWindowsForBuckets(this.columnBuckets, 0, true, false);
    } else {
      this.syncMasonryWindows(curY, true);
    }
  }

  private recomputeLayout(preserveScroll: boolean, animateSwitch: boolean, layoutOverride?: string): void {
    const effLayout: string = layoutOverride !== undefined
      ? layoutOverride
      : resolveEffectiveDynLayout(this.dynLayout, this.winWidthVp);
    const nextCols: number = resolveDynamicColumns(this.winWidthVp, effLayout);
    const feedW: number = DynamicLayoutCalc.effectiveFeedWidth(this.winWidthVp, effLayout, this.playerInfoBoxStyle, nextCols);
    const nextCardW: number = DynamicLayoutCalc.cardWidthOf(feedW, nextCols, effLayout, this.playerInfoBoxStyle, this.winWidthVp);
    const masonry: DynMasonryLayout = DynamicLayoutCalc.distribute(this.items, nextCols, effLayout, nextCardW, this.playerInfoBoxStyle, this.winWidthVp);

    let targetScrollY: number = -1;
    if (preserveScroll && this.estMaxColH > 120 && masonry.maxColHeight > 0 && this.items.length > 0) {
      try {
        const off = this.scroller.currentOffset();
        const curY: number = off !== undefined ? off.yOffset : 0;
        const hdrOff: number = this.estimateHeaderOffsetVp();
        if (curY > hdrOff + 24) {
          const ratio: number = (curY - hdrOff) / Math.max(1, this.estMaxColH);
          targetScrollY = Math.max(0, hdrOff + ratio * masonry.maxColHeight);
        }
      } catch (_e) {
      }
    }

    const apply = (): void => {
      if (this.layoutMode !== effLayout || Math.abs(this.cardWidthVp - nextCardW) >= 2) {
        this.measuredCardH.clear();
      }
      this.layoutMode = effLayout;
      this.resolvedCols = nextCols;
      this.cardWidthVp = nextCardW;
      this.layoutRev += 1;
      this.columnBuckets = masonry.buckets;
      this.estMaxColH = masonry.maxColHeight;
      this.syncMasonryWindows(targetScrollY >= 0 ? targetScrollY : this.lastWindowScrollY, true);
    };

    if (animateSwitch) {
      try {
        this.getUIContext().animateTo(Motion.flagshipSpring(), () => {
          apply();
        });
      } catch (_e) {
        apply();
      }
    } else {
      apply();
    }

    if (targetScrollY >= 0) {
      if (this.layoutScrollTimer >= 0) {
        clearTimeout(this.layoutScrollTimer);
      }
      const scrollTarget: number = targetScrollY;
      this.topBarTracker.suppress(520);
      this.layoutScrollTimer = setTimeout(() => {
        this.layoutScrollTimer = -1;
        try {
          this.topBarTracker.suppress(520);
          this.scroller.scrollTo({
            xOffset: 0,
            yOffset: scrollTarget,
            animation: animateSwitch ? { curve: Motion.layoutMorphScroll } : false
          });
        } catch (_e) {
        }
      }, 24);
    }
  }

  private isDynForegroundVisible(): boolean {
    return !this.playerRouteActive && this.navStackDepth === 0 && this.shellTab === 1;
  }

  private onDynVisibilityDepChange(): void {
    if (!this.isDynForegroundVisible()) {
      if (this.dragActive || this.followSnapping || this.followNeighborIdx >= 0) {
        this.resetDragVisualState();
      }
      this.resetSwiperTransientState();
      return;
    }
    if (this.pendingWinWidthSync) {
      this.pendingWinWidthSync = false;
      if (Math.abs(this.winWidthVp - this.lastAppliedWinW) > 1) {
        this.onWinWidthChange();
      }
    }
    this.recoverStrandedFollowSkeletonIfNeeded();
  }

  private onWinWidthChange(): void {
    // 非当前前台可见（非动态页签或栈顶覆盖播放页/Story/二级页）时跳过后台动态瀑布流重排分桶，返回后再按需对齐
    if (!this.isDynForegroundVisible()) {
      this.pendingWinWidthSync = true;
      return;
    }
    this.pendingWinWidthSync = false;
    this.lastAppliedWinW = this.winWidthVp;
    this.resetDragVisualState();
    this.recomputeLayout(true, false);
    if (this.selectedUpIdx > 0) {
      this.centerSelectedUp(this.selectedUpIdx, false, 36);
    }
  }

  private onExternalDynLayout(): void {
    const eff: string = resolveEffectiveDynLayout(this.dynLayout, this.winWidthVp);
    const cols: number = resolveDynamicColumns(this.winWidthVp, eff);
    if (eff !== this.layoutMode || cols !== this.resolvedCols) {
      this.resetDragVisualState();
      this.recomputeLayout(true, true);
    }
  }

  private clearSwiperProgrammaticTimer(): void {
    if (this.swiperProgrammaticTimer >= 0) {
      clearTimeout(this.swiperProgrammaticTimer);
      this.swiperProgrammaticTimer = -1;
    }
  }

  private clearSwiperDragGuardTimer(): void {
    if (this.swiperDragGuardTimer >= 0) {
      clearTimeout(this.swiperDragGuardTimer);
      this.swiperDragGuardTimer = -1;
    }
  }

  private resetSwiperTransientState(): void {
    this.clearSwiperProgrammaticTimer();
    this.clearSwiperDragGuardTimer();
    this.swiperProgrammaticTargetIdx = -1;
    this.swiperDragging = false;
    this.swiperGestureActive = false;
    this.swiperPrewarmCancelledInDrag = false;
  }

  private scheduleSwiperDragResetGuard(): void {
    this.clearSwiperDragGuardTimer();
    if (!this.swiperDragging) {
      return;
    }
    this.swiperDragGuardTimer = setTimeout(() => {
      this.swiperDragGuardTimer = -1;
      if (this.swiperDragging) {
        this.swiperDragging = false;
        this.swiperGestureActive = false;
        this.swiperPrewarmCancelledInDrag = false;
      }
    }, 100);
  }

  private isNativeSwiperMode(): boolean {
    return isDynamicNativeSwiperMode(this.activeDynSwipeMode());
  }

  private ensureSwiperPaneLoaded(idx: number): void {
    const total: number = this.upSwiperDs.totalCount();
    if (idx < 0 || idx >= total) {
      return;
    }
    const entry: DynSwiperPageEntry = this.upSwiperDs.getData(idx);
    const bridge: DynamicUpPaneBridge | undefined = this.swiperPaneBridges.get(entry.mid);
    if (bridge !== undefined) {
      bridge.ensureLoaded();
    }
  }

  private commitSwiperTarget(targetIdx: number, playHaptic: boolean): void {
    const total: number = this.upSwiperDs.totalCount();
    if (targetIdx < 0 || targetIdx >= total) {
      return;
    }
    const entry: DynSwiperPageEntry = this.upSwiperDs.getData(targetIdx);
    this.upSwiperInitIdx = targetIdx;
    const changed: boolean = this.selectedUpIdx !== targetIdx || this.selectedMid !== entry.mid;
    if (changed) {
      if (playHaptic) {
        Haptics.tick();
      }
      this.selectedUpIdx = targetIdx;
      this.selectedMid = entry.mid;
      this.activeSwiperMid = entry.mid;
      if (targetIdx > 0 && (targetIdx - 1) < this.upList.length &&
        this.upList[targetIdx - 1].hasUpdate && this.readUpMids.indexOf(entry.mid) < 0) {
        this.readUpMids = this.readUpMids.concat([entry.mid]);
      }
      this.centerSelectedUp(targetIdx, true);
      this.syncTopBarState();
      setTopBarHidden(false);
      setDockHidden(false);
      const activeBridge: DynamicUpPaneBridge | undefined = this.swiperPaneBridges.get(entry.mid);
      const curY: number = activeBridge !== undefined ? activeBridge.getScrollY() : 0;
      const isSc: boolean = curY > 10;
      if (this.scrolled !== isSc) {
        this.scrolled = isSc;
      }
      setShellTabScrolled('1', isSc);
    }
    this.ensureSwiperPaneLoaded(targetIdx);
    if (shouldLoadMoreUpsForSwiperIndex(targetIdx, this.upList.length, this.upHasMore, this.loadingMoreUps)) {
      void this.loadMoreUps();
    }
  }

  private selectSwiperUpIndex(nextIdx: number, animate: boolean): void {
    const total: number = this.upSwiperDs.totalCount();
    if (nextIdx < 0 || nextIdx >= total) {
      return;
    }
    if (nextIdx === this.selectedUpIdx) {
      Haptics.soft();
      this.centerSelectedUp(nextIdx, true);
      const curBridge: DynamicUpPaneBridge | undefined = this.swiperPaneBridges.get(this.selectedMid);
      if (curBridge !== undefined) {
        curBridge.scrollToTop(false);
      }
      return;
    }
    const curIdx: number = this.selectedUpIdx;
    const entry: DynSwiperPageEntry = this.upSwiperDs.getData(nextIdx);
    this.clearSwiperDragGuardTimer();
    this.swiperDragging = false;
    this.swiperGestureActive = false;
    this.swiperPrewarmCancelledInDrag = false;
    Haptics.tick();
    this.selectedUpIdx = nextIdx;
    this.selectedMid = entry.mid;
    this.activeSwiperMid = entry.mid;
    this.upSwiperInitIdx = nextIdx;
    if (nextIdx > 0 && (nextIdx - 1) < this.upList.length &&
      this.upList[nextIdx - 1].hasUpdate && this.readUpMids.indexOf(entry.mid) < 0) {
      this.readUpMids = this.readUpMids.concat([entry.mid]);
    }
    this.centerSelectedUp(nextIdx, true);
    this.syncTopBarState();
    setTopBarHidden(false);
    setDockHidden(false);
    this.ensureSwiperPaneLoaded(nextIdx);
    if (shouldLoadMoreUpsForSwiperIndex(nextIdx, this.upList.length, this.upHasMore, this.loadingMoreUps)) {
      void this.loadMoreUps();
    }

    this.clearSwiperProgrammaticTimer();
    if (animate) {
      this.swiperProgrammaticTargetIdx = nextIdx;
      const swiperDur: number = Motion.swiperDuration(330, this.animationSpeed);
      this.swiperProgrammaticTimer = setTimeout(() => {
        this.swiperProgrammaticTimer = -1;
        this.swiperProgrammaticTargetIdx = -1;
      }, swiperDur + 260);
    } else {
      this.swiperProgrammaticTargetIdx = -1;
    }

    try {
      const animMode: SwiperAnimationMode = !animate
        ? SwiperAnimationMode.NO_ANIMATION
        : (shouldUseFastDynamicSwiperAnimation(curIdx, nextIdx)
          ? SwiperAnimationMode.FAST_ANIMATION
          : SwiperAnimationMode.DEFAULT_ANIMATION);
      this.upSwiperCtrl.changeIndex(nextIdx, animMode);
    } catch (_e) {
      this.clearSwiperProgrammaticTimer();
      this.swiperProgrammaticTargetIdx = -1;
    }
  }

  private hydrateLegacyFeedFromCache(): void {
    const key: string = this.feedCacheKey(this.selectedMid, this.selectedMid > 0 ? 'all' : this.filterType);
    const cached: DynFeedCacheEntry | undefined = this.feedCache.get(key);
    const nowMs: number = Date.now();
    if (cached !== undefined && cached.items.length > 0) {
      this.loading = false;
      this.followLoadingSkeletonOn = false;
      this.refreshing = false;
      this.loadingMore = false;
      this.errorMsg = '';
      this.nextOffset = cached.offset;
      this.hasMore = cached.hasMore;
      this.pageNum = cached.pageNum;
      this.setDynamicItems(cached.items.slice(), true, true);
      this.schedulePostCommitWindowExpand(this.feedReqSeq);
      return;
    }
    if (cached !== undefined && isDynamicEmptyCacheFresh(cached.confirmedEmpty, cached.savedAt, nowMs)) {
      this.loading = false;
      this.followLoadingSkeletonOn = false;
      this.errorMsg = cached.emptyHint ?? '';
      this.nextOffset = cached.offset;
      this.hasMore = cached.hasMore;
      this.pageNum = cached.pageNum;
      this.setDynamicItems([], true);
      return;
    }
    if (this.loggedIn) {
      void this.loadFeed(true);
    }
  }

  private onDynSwipeModeChange(): void {
    const nowSwiper: boolean = this.isNativeSwiperMode();
    const wasSwiper: boolean = this.prevNativeSwiperMode;
    this.prevNativeSwiperMode = nowSwiper;
    if (nowSwiper && !wasSwiper) {
      HomeRcmdCache.setExternalScrollActive('dynamic_tab', false);
      this.pullRefreshCtrl.reset();
      this.saveCurrentFeedToCache();
      this.resetDragVisualState();
      this.resetSwiperTransientState();
      this.syncUpSwiperDs();
      const maxIdx: number = Math.max(0, this.upSwiperDs.totalCount() - 1);
      const clampedIdx: number = Math.max(0, Math.min(maxIdx, this.selectedUpIdx));
      this.selectedUpIdx = clampedIdx;
      this.upSwiperInitIdx = clampedIdx;
      this.activeSwiperMid = this.selectedMid;
      return;
    }
    if (!nowSwiper && wasSwiper) {
      Motion.endTransitionPriority('dyn_swiper');
      this.pullRefreshCtrl.reset();
      this.resetSwiperTransientState();
      this.resetDragVisualState();
      this.hydrateLegacyFeedFromCache();
      return;
    }
    this.resetDragVisualState();
  }

  private activeDynSwipeMode(): DynamicSwipeMode {
    return normalizeDynamicSwipeMode(this.dynSwipeMode, this.dynSwipeDirectSwitch);
  }

  private followPageStrideVp(): number {
    return resolveFollowPageStrideVp(this.feedStackWidthVp, this.winWidthVp);
  }

  private followStackMinHeightVp(): number {
    const vh: number = this.scrollViewportH > 160 ? this.scrollViewportH : 760;
    const stackTop: number = this.feedStackTopY > 0 ? this.feedStackTopY : this.estimateHeaderOffsetVp();
    const bottomReserve: number = isShellSideRailActive(this.tabletNavMode, this.winWidthVp)
      ? resolveSideRailContentBottomReserveVp(this.bottomInset, 28)
      : resolveDockContentReserveVp(
        this.bottomInset,
        Tokens.dockReserve,
        28,
        this.dockBottomOffsetVp
      );
    const baseMinH: number = Math.max(320, vh - stackTop - bottomReserve);
    if (this.followNeighborTopY > 0) {
      const contentTop: number = FloatingBarSpec.contentTopPad(this.topInset, false);
      const viewportBodyH: number = Math.max(320, vh - contentTop - bottomReserve);
      return Math.max(baseMinH, this.followNeighborTopY + viewportBodyH);
    }
    return baseMinH;
  }

  private onCycleLayoutTick(): void {
    if (this.dynCycleLayoutTick > 0) {
      this.cycleLayoutQuick();
    }
  }

  private cycleLayoutQuick(): void {
    this.resetDragVisualState();
    const curEff: string = resolveEffectiveDynLayout(this.dynLayout, this.winWidthVp);
    const nextLayout: string = nextDynLayout(curEff);
    // 先完成本页布局切换与滚动锚定，再回写 AppStorage/持久化，避免 @Watch 重复触发
    this.recomputeLayout(true, true, nextLayout);
    this.dynLayout = nextLayout;
    const cfg: AppSettings = PrefsStore.settings();
    cfg.dynLayout = nextLayout;
    PrefsStore.saveSettings(cfg);
    Haptics.tick();

    const baseLabel: string = dynLayoutLabel(nextLayout);
    const cols: number = this.resolvedCols;
    const showColsSuffix: boolean = (nextLayout === 'list' && cols > 1)
      || (nextLayout === 'grid2' && cols > 2)
      || (nextLayout === 'grid3' && cols > 3);
    Toast.info('已切换为「' + (showColsSuffix ? (baseLabel + ' · ' + cols + '列') : baseLabel) + '」');
  }

  private syncTopBarState(): void {
    AppStorage.setOrCreate('dynLoggedIn', this.loggedIn);
    AppStorage.setOrCreate('dynSelectedMid', this.selectedMid);
    const upName: string = this.selectedUpIdx > 0 && (this.selectedUpIdx - 1) < this.upList.length
      ? PrefsStore.formatUpName(this.upList[this.selectedUpIdx - 1].mid, this.upList[this.selectedUpIdx - 1].uname)
      : '';
    AppStorage.setOrCreate('dynSelectedUpName', upName);
    this.syncedFilterType = this.filterType;
  }

  private feedCacheKey(mid: number, fType: string): string {
    return mid > 0 ? (String(mid) + '_all') : ('0_' + fType);
  }

  private saveFeedToCache(
    mid: number,
    fType: string,
    list: DynamicFeedItem[],
    offset: string,
    hasMore: boolean,
    pageNum: number,
    confirmedEmpty: boolean = false,
    emptyHint: string = ''
  ): void {
    const key: string = this.feedCacheKey(mid, fType);
    if (list.length === 0 && !confirmedEmpty) {
      this.feedCache.delete(key);
      return;
    }
    if (!this.feedCache.has(key) && this.feedCache.size >= 24) {
      let oldestKey: string = '';
      let oldestAt: number = Number.MAX_SAFE_INTEGER;
      this.feedCache.forEach((v: DynFeedCacheEntry, k: string) => {
        if (v.savedAt < oldestAt) {
          oldestAt = v.savedAt;
          oldestKey = k;
        }
      });
      if (oldestKey !== '') {
        this.feedCache.delete(oldestKey);
      }
    }
    this.feedCache.set(key, {
      items: list.slice(),
      offset: offset,
      hasMore: hasMore,
      pageNum: pageNum,
      savedAt: Date.now(),
      confirmedEmpty: list.length === 0 ? true : undefined,
      emptyHint: list.length === 0 && emptyHint !== '' ? emptyHint : undefined
    });
  }

  private saveCurrentFeedToCache(): void {
    if (this.loading || this.items.length === 0) {
      return;
    }
    this.saveFeedToCache(
      this.selectedMid,
      this.selectedMid > 0 ? 'all' : this.filterType,
      this.items,
      this.nextOffset,
      this.hasMore,
      this.pageNum
    );
  }

  private clearFeedCache(): void {
    this.feedCache.clear();
    this.prefetchInFlight.clear();
    this.prefetchEpoch += 1;
  }

  private invalidateFeedCacheByMid(mid: number): void {
    const prefix: string = String(mid) + '_';
    const staleKeys: string[] = [];
    this.feedCache.forEach((_v: DynFeedCacheEntry, k: string) => {
      if (k.startsWith(prefix)) {
        staleKeys.push(k);
      }
    });
    for (let i = 0; i < staleKeys.length; i++) {
      this.feedCache.delete(staleKeys[i]);
      this.prefetchInFlight.delete(staleKeys[i]);
    }
    this.prefetchEpoch += 1;
  }

  private clearFollowSnapTimer(): void {
    if (this.followSnapTimer >= 0) {
      clearTimeout(this.followSnapTimer);
      this.followSnapTimer = -1;
    }
  }

  private clearFollowLoadingWatchdog(): void {
    if (this.followSkeletonDemoteTimer >= 0) {
      clearTimeout(this.followSkeletonDemoteTimer);
      this.followSkeletonDemoteTimer = -1;
    }
    if (this.followLoadingWatchdogTimer >= 0) {
      clearTimeout(this.followLoadingWatchdogTimer);
      this.followLoadingWatchdogTimer = -1;
    }
  }

  private clearPostCommitExpandTimer(): void {
    if (this.postCommitExpandTimer >= 0) {
      clearTimeout(this.postCommitExpandTimer);
      this.postCommitExpandTimer = -1;
    }
    this.postCommitExpandRetries = 0;
  }

  private activeBucketLengths(): number[] {
    const lens: number[] = [];
    for (let c = 0; c < this.columnBuckets.length; c++) {
      lens.push(this.columnBuckets[c].length);
    }
    return lens;
  }

  private recoverStrandedFollowSkeletonIfNeeded(): void {
    const activeType: string = this.selectedMid > 0 ? 'all' : this.filterType;
    const activeKey: string = this.feedCacheKey(this.selectedMid, activeType);
    const hasWatchdog: boolean = this.followLoadingWatchdogTimer >= 0 || this.followSkeletonDemoteTimer >= 0;
    if (shouldRecoverStrandedFollowSkeleton(
      this.loggedIn,
      this.loading,
      this.items.length,
      this.followLoadingSkeletonOn,
      hasWatchdog,
      this.prefetchInFlight.has(activeKey)
    )) {
      this.loading = false;
      this.followLoadingSkeletonOn = false;
      void this.loadFeed(true);
    }
  }

  private armFollowLoadingWatchdog(reqSeq: number, targetMid: number, targetType: string): void {
    this.clearFollowLoadingWatchdog();
    if (this.followLoadingSkeletonOn) {
      this.followSkeletonDemoteTimer = setTimeout(() => {
        this.followSkeletonDemoteTimer = -1;
        if (this.pageDisposed || reqSeq !== this.feedReqSeq || this.selectedMid !== targetMid ||
          (targetMid === 0 && this.filterType !== targetType)) {
          return;
        }
        if (this.loading && this.items.length === 0 && this.followLoadingSkeletonOn) {
          this.followLoadingSkeletonOn = false;
        }
      }, DYN_FOLLOW_SKELETON_MAX_MS);
    }
    this.followLoadingWatchdogTimer = setTimeout(() => {
      this.followLoadingWatchdogTimer = -1;
      if (this.pageDisposed || reqSeq !== this.feedReqSeq || this.selectedMid !== targetMid ||
        (targetMid === 0 && this.filterType !== targetType)) {
        return;
      }
      if (this.loading && this.items.length === 0) {
        this.loading = false;
        this.followLoadingSkeletonOn = false;
        this.refreshing = false;
        this.loadingMore = false;
        if (this.errorMsg === '') {
          this.errorMsg = '加载超时，请点击重新加载';
        }
      }
    }, DYN_FOLLOW_LOADING_WATCHDOG_MS);
  }

  private schedulePostCommitWindowExpand(reqSeq: number, retryCount: number = 0): void {
    this.clearPostCommitExpandTimer();
    this.postCommitExpandRetries = retryCount;
    const delayMs: number = retryCount > 0 ? 96 : 64;
    this.postCommitExpandTimer = setTimeout(() => {
      this.postCommitExpandTimer = -1;
      if (this.pageDisposed || reqSeq !== this.feedReqSeq) {
        return;
      }
      if (this.dragActive || this.followSnapping) {
        if (this.postCommitExpandRetries < 6) {
          this.schedulePostCommitWindowExpand(reqSeq, this.postCommitExpandRetries + 1);
        }
        return;
      }
      if (this.items.length > 0) {
        this.syncMasonryWindows(this.lastWindowScrollY, true);
      }
    }, delayMs);
  }

  private ensureActiveWindowExpandedIfNeeded(): void {
    if (this.items.length > 0 && needsActiveWindowExpansion(this.activeBucketLengths(), this.colWindows)) {
      this.schedulePostCommitWindowExpand(this.feedReqSeq);
    }
  }

  private clearFollowNeighborState(): void {
    this.clearFollowSnapTimer();
    const inactiveSlot: number = resolveOtherFollowSlot(this.activeSlot);
    this.setSlotMounted(inactiveSlot, false);
    this.setSlotX(inactiveSlot, 0);
    this.setSlotY(inactiveSlot, 0);
    this.followSnapping = false;
    this.followSnapTargetIdx = -1;
    this.followSnapTargetMid = -1;
    this.followCenteredTargetIdx = -1;
    this.followNeighborIdx = -1;
    this.followNeighborDir = 0;
    this.followNeighborMid = -1;
    this.followNeighborTopY = 0;
    this.followNeighborLoading = false;
    this.followNeighborError = '';
    this.followNeighborItems = [];
    this.followNeighborBuckets = [];
    this.followNeighborWindows = [];
    this.followNeighborItemById = new Map<string, DynamicFeedItem>();
    this.followNeighborIndexById = new Map<string, number>();
    this.followNeighborEstMaxColH = 0;
    this.followNeighborFetchedReady = false;
    this.followNeighborOffset = '';
    this.followNeighborHasMore = false;
    this.followNeighborPageNum = 1;
  }

  private resetDragVisualState(): void {
    this.followAnimGen += 1;
    this.clearPostCommitExpandTimer();
    this.clearFollowNeighborState();
    this.setSlotMounted(this.activeSlot, true);
    this.setSlotX(this.activeSlot, 0);
    this.setSlotY(this.activeSlot, 0);
    this.paneSlideTransitionOn = false;
    this.dragActive = false;
    this.dragArmed = false;
    this.dragCommittedInGesture = false;
    this.dragDirection = 0;
    this.curDragDirection = 0;
    this.dragOffsetX = 0;
    this.curDragOffsetX = 0;
    this.exitingDragX = 0;
    this.horizBarTouchActive = false;
    this.ensureActiveWindowExpandedIfNeeded();
  }

  private isSwipeClickBlocked(): boolean {
    if (this.isNativeSwiperMode()) {
      return isDynamicSwiperClickBlocked(this.swiperDragging, this.lastSwiperEndAt, Date.now());
    }
    return this.dragActive || this.followSnapping || this.dragCommittedInGesture || (Date.now() - this.lastHorizSwipeEndAt) < 220;
  }

  private markHorizBarTouch(ev: TouchEvent): void {
    const now: number = Date.now();
    if (ev.type === TouchType.Down || ev.type === TouchType.Move) {
      this.horizBarTouchActive = true;
      this.lastHorizBarTouchAt = now;
    } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
      this.horizBarTouchActive = false;
      this.lastHorizBarTouchAt = now;
    }
  }

  private targetIndexForDragDir(dir: number): number {
    return resolveDynamicSwipeTarget(this.selectedUpIdx, this.upList.length, dir);
  }

  private dragPaneOpacity(): number {
    if (!this.dragActive || this.activeDynSwipeMode() !== DYN_SWIPE_DAMPED) {
      return 1;
    }
    const targetIdx: number = this.targetIndexForDragDir(this.dragDirection);
    if (targetIdx < 0) {
      return 1;
    }
    return Math.max(0.74, 1 - Math.abs(this.dragOffsetX) / 480);
  }

  private setFollowNeighborPreviewItems(
    items: DynamicFeedItem[],
    offset: string = '',
    hasMore: boolean = false,
    pageNum: number = 1
  ): void {
    const next: DynamicFeedItem[] = items.slice();
    const itemMap: Map<string, DynamicFeedItem> = new Map<string, DynamicFeedItem>();
    const idxMap: Map<string, number> = new Map<string, number>();
    for (let i = 0; i < next.length; i++) {
      itemMap.set(next[i].id, next[i]);
      idxMap.set(next[i].id, i);
    }
    this.followNeighborItemById = itemMap;
    this.followNeighborIndexById = idxMap;
    this.followNeighborItems = next;
    this.followNeighborOffset = offset;
    this.followNeighborHasMore = hasMore;
    this.followNeighborPageNum = pageNum;
    if (next.length === 0) {
      this.followNeighborBuckets = [];
      this.followNeighborWindows = [];
      this.followNeighborEstMaxColH = 0;
      return;
    }
    const masonry: DynMasonryLayout = DynamicLayoutCalc.distribute(
      next,
      this.resolvedCols,
      this.layoutMode,
      this.cardWidthVp,
      this.playerInfoBoxStyle,
      this.winWidthVp
    );
    this.followNeighborBuckets = masonry.buckets;
    this.followNeighborEstMaxColH = masonry.maxColHeight;
    this.followNeighborWindows = this.buildMasonryWindowsForBuckets(masonry.buckets, 0, true);
  }

  private prefetchUpFeedForKey(
    targetIdx: number,
    targetMid: number,
    targetType: string
  ): Promise<DynamicFeedPage | null> {
    const cacheKey: string = this.feedCacheKey(targetMid, targetType);
    const existing: Promise<DynamicFeedPage | null> | undefined = this.prefetchInFlight.get(cacheKey);
    if (existing !== undefined) {
      return existing;
    }
    const epoch: number = this.prefetchEpoch;
    const targetUp: DynamicUpItem | null = targetIdx > 0 && (targetIdx - 1) < this.upList.length
      ? this.upList[targetIdx - 1]
      : null;
    const task: Promise<DynamicFeedPage | null> = BiliUserApi.fetchDynamicFeed(
      targetMid,
      targetType,
      '',
      1,
      targetUp !== null ? targetUp.uname : '',
      targetUp !== null ? targetUp.face : ''
    ).then((page: DynamicFeedPage) => {
      if (this.pageDisposed) {
        return null;
      }
      const matchesNeighbor: boolean = this.followNeighborMid === targetMid &&
        (targetMid > 0 || this.followNeighborIdx === 0);
      if (epoch !== this.prefetchEpoch) {
        if (matchesNeighbor && !shouldDeferFollowNeighborUiUpdate(this.followSnapping, this.dragActive)) {
          this.followNeighborLoading = false;
        }
        return null;
      }
      const resolvedPageNum: number = (page.pageNum !== undefined && page.pageNum >= 1) ? page.pageNum : 1;
      if (page.items.length > 0) {
        DynamicStatStore.recordServerItems(page.items);
      }
      if (page.error === '' || page.filteredAll === true) {
        this.saveFeedToCache(
          targetMid,
          targetType,
          page.items,
          page.offset,
          page.hasMore,
          resolvedPageNum,
          page.items.length === 0,
          page.filteredAll === true ? '' : page.error
        );
      }
      if (matchesNeighbor) {
        this.followNeighborFetchedReady = true;
        this.followNeighborError = page.filteredAll === true ? '' : page.error;
        this.followNeighborOffset = page.offset;
        this.followNeighborHasMore = page.hasMore;
        this.followNeighborPageNum = resolvedPageNum;
        if (!shouldDeferFollowNeighborUiUpdate(this.followSnapping, this.dragActive)) {
          this.followNeighborLoading = false;
          this.setFollowNeighborPreviewItems(page.items, page.offset, page.hasMore, resolvedPageNum);
        }
      }
      return page;
    }).catch(() => {
      const matchesNeighbor: boolean = !this.pageDisposed &&
        epoch === this.prefetchEpoch &&
        this.followNeighborMid === targetMid &&
        (targetMid > 0 || this.followNeighborIdx === 0);
      if (matchesNeighbor) {
        this.followNeighborError = '网络异常，请稍后重试';
        this.followNeighborFetchedReady = false;
        if (!shouldDeferFollowNeighborUiUpdate(this.followSnapping, this.dragActive)) {
          this.followNeighborLoading = false;
        }
      }
      return null;
    }).finally(() => {
      if (this.prefetchInFlight.get(cacheKey) === task) {
        this.prefetchInFlight.delete(cacheKey);
      }
    });
    this.prefetchInFlight.set(cacheKey, task);
    return task;
  }

  private prepareFollowNeighbor(targetIdx: number, dir: number, shouldPrefetch: boolean): void {
    const targetMid: number = targetIdx === 0
      ? 0
      : ((targetIdx - 1) < this.upList.length ? this.upList[targetIdx - 1].mid : -1);
    if (targetMid < 0) {
      return;
    }
    const targetType: string = targetMid > 0 ? 'all' : this.filterType;
    const cacheKey: string = this.feedCacheKey(targetMid, targetType);
    const cached: DynFeedCacheEntry | undefined = this.feedCache.get(cacheKey);
    const nowMs: number = Date.now();
    const hasCachedItems: boolean = cached !== undefined && cached.items.length > 0;
    const cacheFresh: boolean = hasCachedItems && cached !== undefined && (nowMs - cached.savedAt) < 120000;
    const emptyCacheFresh: boolean = cached !== undefined &&
      isDynamicEmptyCacheFresh(cached.confirmedEmpty, cached.savedAt, nowMs);
    const hasInFlight: boolean = this.prefetchInFlight.has(cacheKey);
    const sameNeighbor: boolean = this.followNeighborIdx === targetIdx &&
      this.followNeighborDir === dir &&
      this.followNeighborMid === targetMid;

    if (shouldReusePreparedFollowNeighbor(
      sameNeighbor,
      this.followNeighborFetchedReady,
      hasInFlight,
      cacheFresh || emptyCacheFresh
    )) {
      return;
    }

    if (!sameNeighbor) {
      this.followNeighborIdx = targetIdx;
      this.followNeighborDir = dir;
      this.followNeighborMid = targetMid;
      this.followNeighborError = '';
      this.followNeighborFetchedReady = false;
      if (hasCachedItems && cached !== undefined) {
        this.followNeighborLoading = false;
        this.setFollowNeighborPreviewItems(cached.items, cached.offset, cached.hasMore, cached.pageNum);
      } else if (emptyCacheFresh && cached !== undefined) {
        this.followNeighborItemById = new Map<string, DynamicFeedItem>();
        this.followNeighborIndexById = new Map<string, number>();
        this.followNeighborItems = [];
        this.followNeighborBuckets = [];
        this.followNeighborWindows = [];
        this.followNeighborEstMaxColH = 0;
        this.followNeighborOffset = cached.offset;
        this.followNeighborHasMore = cached.hasMore;
        this.followNeighborPageNum = cached.pageNum;
        this.followNeighborError = cached.emptyHint ?? '';
        this.followNeighborFetchedReady = true;
        this.followNeighborLoading = false;
      } else {
        this.followNeighborItemById = new Map<string, DynamicFeedItem>();
        this.followNeighborIndexById = new Map<string, number>();
        this.followNeighborItems = [];
        this.followNeighborBuckets = [];
        this.followNeighborWindows = [];
        this.followNeighborEstMaxColH = 0;
        this.followNeighborOffset = '';
        this.followNeighborHasMore = false;
        this.followNeighborPageNum = 1;
        this.followNeighborLoading = true;
      }
    }

    if (shouldPrefetch && !cacheFresh && !emptyCacheFresh && !this.followNeighborFetchedReady && BiliHttp.hasLoginCookie()) {
      void this.prefetchUpFeedForKey(targetIdx, targetMid, targetType);
    }
  }

  private applyDeferredFollowPage(
    page: DynamicFeedPage | null,
    reqSeq: number,
    nextMid: number,
    nextType: string,
    keepExistingOnNull: boolean
  ): void {
    if (this.pageDisposed || reqSeq !== this.feedReqSeq || this.selectedMid !== nextMid ||
      (nextMid === 0 && this.filterType !== nextType)) {
      return;
    }
    this.clearFollowLoadingWatchdog();
    if (page !== null) {
      this.loading = false;
      this.followLoadingSkeletonOn = false;
      this.refreshing = false;
      this.loadingMore = false;
      const resolvedPageNum: number = (page.pageNum !== undefined && page.pageNum >= 1) ? page.pageNum : 1;
      this.nextOffset = page.offset;
      this.hasMore = page.hasMore;
      this.pageNum = resolvedPageNum;
      this.errorMsg = page.filteredAll === true ? '' : page.error;
      this.setDynamicItems(page.items, true, true);
      this.schedulePostCommitWindowExpand(reqSeq);
    } else if (!keepExistingOnNull) {
      this.followLoadingSkeletonOn = false;
      void this.loadFeed(true);
    }
  }

  private commitFollowSwitch(nextIdx: number, forceSyncPos: boolean = false): void {
    const total: number = this.upList.length + 1;
    if (nextIdx < 0 || nextIdx >= total || nextIdx === this.selectedUpIdx) {
      this.dragOffsetX = 0;
      this.curDragOffsetX = 0;
      this.dragDirection = 0;
      this.curDragDirection = 0;
      this.setSlotX(this.activeSlot, 0);
      this.setSlotY(this.activeSlot, 0);
      this.clearFollowNeighborState();
      this.ensureActiveWindowExpandedIfNeeded();
      this.recoverStrandedFollowSkeletonIfNeeded();
      return;
    }
    this.clearFollowLoadingWatchdog();
    this.clearPostCommitExpandTimer();
    this.saveCurrentFeedToCache();
    const nextMid: number = nextIdx === 0 ? 0 : this.upList[nextIdx - 1].mid;
    if (nextIdx > 0 && this.upList[nextIdx - 1].hasUpdate && this.readUpMids.indexOf(nextMid) < 0) {
      this.readUpMids = this.readUpMids.concat([nextMid]);
    }
    const nextType: string = nextMid > 0 ? 'all' : this.filterType;
    const cacheKey: string = this.feedCacheKey(nextMid, nextType);
    const cached: DynFeedCacheEntry | undefined = this.feedCache.get(cacheKey);
    const nowMs: number = Date.now();
    const hasCachedItems: boolean = cached !== undefined && cached.items.length > 0;
    const cacheFresh: boolean = hasCachedItems && cached !== undefined && (nowMs - cached.savedAt) < 120000;
    const emptyCacheFresh: boolean = cached !== undefined &&
      isDynamicEmptyCacheFresh(cached.confirmedEmpty, cached.savedAt, nowMs);
    const reqSeq: number = ++this.feedReqSeq;

    const oldSlot: number = this.activeSlot;
    const promotedSlot: number = resolveOtherFollowSlot(oldSlot);
    const sameNeighborSlot: boolean = this.isSlotMounted(promotedSlot) &&
      this.followNeighborMid === nextMid &&
      (nextMid > 0 || this.followNeighborIdx === 0);

    // 抢在 clearFollowNeighborState 之前捕获已渲染的相邻槽位数据，供原地晋升零重建复用
    const prevNeighborItems: DynamicFeedItem[] = this.followNeighborItems;
    const prevNeighborBuckets: DynBucketEntry[][] = this.followNeighborBuckets;
    const prevNeighborWindows: ViewportWindowSlice[] = this.followNeighborWindows;
    const prevNeighborItemMap: Map<string, DynamicFeedItem> = this.followNeighborItemById;
    const prevNeighborIdxMap: Map<string, number> = this.followNeighborIndexById;
    const prevNeighborMaxH: number = this.followNeighborEstMaxColH;
    const prevNeighborReady: boolean = sameNeighborSlot && this.followNeighborFetchedReady;
    const prevNeighborError: string = this.followNeighborError;
    const prevNeighborOffset: string = this.followNeighborOffset;
    const prevNeighborHasMore: boolean = this.followNeighborHasMore;
    const prevNeighborPageNum: number = this.followNeighborPageNum;
    const prevNeighborHasItems: boolean = sameNeighborSlot && prevNeighborItems.length > 0;
    const alreadyCenteredTarget: boolean = this.followCenteredTargetIdx === nextIdx;

    const cacheAction: FollowCommitCacheAction = resolveFollowCommitCacheAction(
      hasCachedItems || prevNeighborHasItems,
      cacheFresh || (!hasCachedItems && prevNeighborHasItems),
      (prevNeighborReady && prevNeighborItems.length === 0) || emptyCacheFresh
    );

    // 双槽原地晋升：滑入到位的相邻槽位直接成为活跃槽位，旧槽位已在屏外静默卸载，卡片与图片零重建零闪烁
    this.paneSlideTransitionOn = false;
    this.dragActive = false;
    this.dragArmed = false;
    this.dragDirection = 0;
    this.curDragDirection = 0;
    this.dragOffsetX = 0;
    this.curDragOffsetX = 0;
    this.exitingDragX = 0;

    if (sameNeighborSlot) {
      this.activeSlot = promotedSlot;
      if (forceSyncPos || Math.abs(this.slotXOf(promotedSlot)) > 0.5) {
        this.setSlotX(promotedSlot, 0);
      }
      if (this.slotYOf(promotedSlot) !== 0) {
        this.setSlotY(promotedSlot, 0);
      }
    } else {
      this.setSlotX(this.activeSlot, 0);
      this.setSlotY(this.activeSlot, 0);
    }

    this.selectedUpIdx = nextIdx;
    this.selectedMid = nextMid;
    this.errorMsg = '';
    this.refreshing = false;
    this.loadingMore = false;
    this.lastWindowScrollY = 0;

    if (cacheAction === 'use_cache' || cacheAction === 'use_stale_and_refresh') {
      const adoptedItems: DynamicFeedItem[] = (cached !== undefined && cached.items.length > 0)
        ? cached.items
        : prevNeighborItems;
      this.loading = false;
      this.followLoadingSkeletonOn = false;
      this.nextOffset = cached !== undefined ? cached.offset : prevNeighborOffset;
      this.hasMore = cached !== undefined ? cached.hasMore : prevNeighborHasMore;
      this.pageNum = cached !== undefined ? cached.pageNum : prevNeighborPageNum;
      const canAdoptBuckets: boolean = sameNeighborSlot &&
        prevNeighborBuckets.length === this.resolvedCols &&
        prevNeighborItems.length === adoptedItems.length &&
        prevNeighborItems.length > 0 &&
        prevNeighborItems[0].id === adoptedItems[0].id;
      if (canAdoptBuckets) {
        this.itemById = prevNeighborItemMap;
        this.indexById = prevNeighborIdxMap;
        this.items = prevNeighborItems;
        this.columnBuckets = prevNeighborBuckets;
        this.estMaxColH = prevNeighborMaxH;
        const canReusePrevWins: boolean = prevNeighborWindows.length === this.resolvedCols &&
          shouldReuseAdoptedNeighborWindows(this.activeBucketLengths(), prevNeighborWindows);
        this.colWindows = canReusePrevWins
          ? prevNeighborWindows
          : this.buildMasonryWindowsForBuckets(this.columnBuckets, 0, true, false);
        this.schedulePostCommitWindowExpand(reqSeq);
      } else {
        this.setDynamicItems(adoptedItems.slice(), true, true);
        this.schedulePostCommitWindowExpand(reqSeq);
      }
    } else if (cacheAction === 'keep_empty') {
      this.loading = false;
      this.followLoadingSkeletonOn = false;
      this.nextOffset = cached !== undefined ? cached.offset : prevNeighborOffset;
      this.hasMore = cached !== undefined ? cached.hasMore : prevNeighborHasMore;
      this.pageNum = cached !== undefined ? cached.pageNum : prevNeighborPageNum;
      this.errorMsg = prevNeighborError !== '' ? prevNeighborError : (cached?.emptyHint ?? '');
      this.setDynamicItems([], true);
    } else {
      this.loading = true;
      this.followLoadingSkeletonOn = sameNeighborSlot;
      this.nextOffset = '';
      this.hasMore = false;
      this.pageNum = 1;
      this.setDynamicItems([], true);
    }

    // clearFollowNeighborState 会卸载非活跃槽位（即刚才移出屏外的 oldSlot）并重置临时状态
    this.clearFollowNeighborState();

    if (!alreadyCenteredTarget) {
      this.centerSelectedUp(nextIdx, true);
    }
    this.syncTopBarState();
    this.topBarTracker.reset(0);
    setTopBarHidden(false);
    setDockHidden(false);

    let curScrollY: number = 0;
    try {
      const off = this.scroller.currentOffset();
      curScrollY = off !== undefined && Number.isFinite(off.yOffset) ? off.yOffset : 0;
    } catch (_e) {
    }
    if (curScrollY > 1) {
      try {
        this.scroller.scrollTo({ xOffset: 0, yOffset: 0, animation: false });
      } catch (_e) {
        this.scroller.scrollEdge(Edge.Top);
      }
    }

    if (this.upHasMore && !this.loadingMoreUps && nextIdx >= Math.max(1, this.upList.length - 3)) {
      void this.loadMoreUps();
    }

    if (cacheAction === 'fetch_loading') {
      this.armFollowLoadingWatchdog(reqSeq, nextMid, nextType);
      const inflight: Promise<DynamicFeedPage | null> | undefined = this.prefetchInFlight.get(cacheKey);
      if (inflight !== undefined) {
        void inflight.then((page: DynamicFeedPage | null) => {
          this.applyDeferredFollowPage(page, reqSeq, nextMid, nextType, false);
        });
      } else {
        void this.loadFeed(true);
      }
    } else if (cacheAction === 'use_stale_and_refresh' && BiliHttp.hasLoginCookie()) {
      // 过期缓存保持当前已渲染卡片零清空，后台静默拉取最新动态后平滑覆盖
      const bgTask: Promise<DynamicFeedPage | null> = this.prefetchUpFeedForKey(nextIdx, nextMid, nextType);
      void bgTask.then((page: DynamicFeedPage | null) => {
        this.applyDeferredFollowPage(page, reqSeq, nextMid, nextType, true);
      });
    }
  }

  private runFollowSnapAnimation(
    targetOffsetX: number,
    commitTargetIdx: number,
    baseSnapDurMs: number,
    swipeDir: number = 0
  ): void {
    this.clearFollowSnapTimer();
    const gen: number = ++this.followAnimGen;
    let settled: boolean = false;
    this.followSnapping = true;
    this.followSnapTargetIdx = commitTargetIdx;
    this.followSnapTargetMid = commitTargetIdx === 0
      ? 0
      : ((commitTargetIdx > 0 && (commitTargetIdx - 1) < this.upList.length)
        ? this.upList[commitTargetIdx - 1].mid
        : -1);
    const activeS: number = this.activeSlot;
    const neighborS: number = resolveOtherFollowSlot(activeS);
    const stride: number = this.followPageStrideVp();
    const dir: number = swipeDir !== 0 ? swipeDir : this.followNeighborDir;
    const neighborTargetX: number = commitTargetIdx >= 0 ? 0 : (dir > 0 ? stride : -stride);

    if (commitTargetIdx >= 0) {
      // 卡片跟手模式去除震感反馈（#465），仅同步顶部 UP 栏平滑居中
      this.followCenteredTargetIdx = commitTargetIdx;
      this.centerSelectedUp(commitTargetIdx, true);
    }

    const finalize = (forceFlush: boolean): void => {
      if (settled || this.pageDisposed || gen !== this.followAnimGen) {
        return;
      }
      settled = true;
      this.followAnimGen += 1;
      this.clearFollowSnapTimer();
      const resolvedCommitIdx: number = commitTargetIdx >= 0 ? this.followSnapTargetIdx : -1;
      if (resolvedCommitIdx >= 0) {
        if (forceFlush) {
          this.flushImmediate(() => {
            this.commitFollowSwitch(resolvedCommitIdx, true);
          });
        } else {
          this.commitFollowSwitch(resolvedCommitIdx, false);
        }
      } else {
        const applyCancel = (): void => {
          this.dragOffsetX = 0;
          this.curDragOffsetX = 0;
          this.dragDirection = 0;
          this.curDragDirection = 0;
          this.setSlotX(activeS, 0);
          this.setSlotY(activeS, 0);
          this.clearFollowNeighborState();
          this.ensureActiveWindowExpandedIfNeeded();
        };
        if (forceFlush) {
          this.flushImmediate(applyCancel);
        } else {
          applyCancel();
        }
      }
    };

    const curActiveX: number = this.slotXOf(activeS);
    if (baseSnapDurMs <= 0 || Math.abs(curActiveX - targetOffsetX) < 0.5) {
      this.curDragOffsetX = targetOffsetX;
      this.setSlotX(activeS, targetOffsetX);
      if (this.isSlotMounted(neighborS)) {
        this.setSlotX(neighborS, neighborTargetX);
      }
      finalize(false);
      return;
    }

    const scaledDur: number = Motion.scaleDuration(baseSnapDurMs, this.animationSpeed, 60);
    try {
      this.getUIContext().animateTo({
        duration: scaledDur,
        curve: Motion.smoothDecelFor(this.animationSpeed),
        expectedFrameRateRange: Motion.highPriorityFrameRate(),
        onFinish: () => {
          finalize(false);
        }
      }, () => {
        this.curDragOffsetX = targetOffsetX;
        this.setSlotX(activeS, targetOffsetX);
        if (this.isSlotMounted(neighborS)) {
          this.setSlotX(neighborS, neighborTargetX);
        }
      });
    } catch (_e) {
      finalize(true);
      return;
    }
    this.followSnapTimer = setTimeout(() => {
      this.followSnapTimer = -1;
      finalize(true);
    }, scaledDur + 140);
  }

  private canJudgeHorizUpSwipe(event: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult {
    if (!current.isBuiltIn() && current.getType() === GestureControl.GestureType.PAN_GESTURE) {
      if (!this.loggedIn || this.upList.length === 0 || this.commentSheetOpen || this.composeSheetOpen || this.refreshing) {
        return GestureJudgeResult.REJECT;
      }
      const nowTs: number = Date.now();
      if (this.horizBarTouchActive && (nowTs - this.lastHorizBarTouchAt) > 900) {
        this.horizBarTouchActive = false;
      }
      if (this.horizBarTouchActive || (nowTs - this.lastHorizBarTouchAt) < 60) {
        return GestureJudgeResult.REJECT;
      }
      if (event.fingerList !== undefined && event.fingerList.length > 0 && event.fingerList[0] !== undefined) {
        const startX: number = event.fingerList[0].globalX;
        if (Number.isFinite(startX) && (startX < 24 || startX > (this.winWidthVp - 24))) {
          return GestureJudgeResult.REJECT;
        }
      }
      const panEvt: PanGestureEvent = event as PanGestureEvent;
      const absX: number = Math.abs(panEvt.offsetX);
      const absY: number = Math.abs(panEvt.offsetY);
      if ((absX > 0 || absY > 0) && absX < absY * 1.25) {
        return GestureJudgeResult.REJECT;
      }
    }
    return GestureJudgeResult.CONTINUE;
  }

  private handleHorizSwipeStart(ev: GestureEvent): void {
    if (!this.loggedIn || this.upList.length === 0 || this.horizBarTouchActive || this.commentSheetOpen || this.composeSheetOpen) {
      return;
    }
    PlayPreloadCache.cancelAllUnconfirmedTouchPrewarms();
    this.clearPostCommitExpandTimer();
    if (this.followSnapping) {
      // 连续快滑中断上一轮平滑滑入：立即 0ms 落盘目标槽位，确保连滑不丢手势且零跳闪
      const pendingTarget: number = this.followSnapTargetIdx;
      this.followAnimGen += 1;
      this.clearFollowSnapTimer();
      this.flushImmediate(() => {
        if (pendingTarget >= 0 && pendingTarget !== this.selectedUpIdx) {
          this.commitFollowSwitch(pendingTarget, true);
        } else {
          this.dragOffsetX = 0;
          this.curDragOffsetX = 0;
          this.dragDirection = 0;
          this.curDragDirection = 0;
          this.setSlotX(this.activeSlot, 0);
          this.setSlotY(this.activeSlot, 0);
          this.clearFollowNeighborState();
        }
      });
    } else {
      // 无条件推进动画代次，拦截上一轮已由定时器兜底落盘的晚到 onFinish 回调
      this.followAnimGen += 1;
    }
    this.paneSlideTransitionOn = false;
    this.dragCommittedInGesture = false;
    this.dragActive = true;
    this.dragArmed = false;
    this.curDragOffsetX = 0;
    this.curDragDirection = 0;
    if (this.activeDynSwipeMode() === DYN_SWIPE_FOLLOW) {
      let curScrollY: number = 0;
      try {
        const off = this.scroller.currentOffset();
        curScrollY = off !== undefined && Number.isFinite(off.yOffset) ? off.yOffset : 0;
      } catch (_e) {
      }
      const stackY: number = this.feedStackTopY > 0 ? this.feedStackTopY : this.estimateHeaderOffsetVp();
      this.followNeighborTopY = computeFollowNeighborTopY(
        curScrollY,
        FloatingBarSpec.contentTopPad(this.topInset, false),
        stackY
      );
    }
    this.lastRawDragX = Number.isFinite(ev.offsetX) ? ev.offsetX : 0;
    this.updateHorizSwipeDrag(this.lastRawDragX);
  }

  private updateHorizSwipeDrag(rawX: number): void {
    if (!this.dragActive || this.dragCommittedInGesture) {
      return;
    }
    const safeX: number = Number.isFinite(rawX) ? rawX : 0;
    this.lastRawDragX = safeX;
    const mode: DynamicSwipeMode = this.activeDynSwipeMode();
    const evalRes: DynamicSwipeDragEval = evaluateDynamicSwipeDrag(
      mode,
      safeX,
      this.selectedUpIdx,
      this.upList.length,
      this.followPageStrideVp(),
      this.upHasMore,
      this.loadingMoreUps
    );
    if (evalRes.shouldLoadMoreUps) {
      void this.loadMoreUps();
    }
    this.curDragDirection = evalRes.dragDirection;
    this.curDragOffsetX = evalRes.dragOffsetX;
    if (Math.abs(this.slotXOf(this.activeSlot) - evalRes.dragOffsetX) >= 0.25) {
      this.setSlotX(this.activeSlot, evalRes.dragOffsetX);
    }

    if (mode === DYN_SWIPE_FOLLOW) {
      const neighborSlot: number = resolveOtherFollowSlot(this.activeSlot);
      if (evalRes.showNeighborPane && evalRes.targetIdx >= 0 && evalRes.dragDirection !== 0) {
        this.prepareFollowNeighbor(evalRes.targetIdx, evalRes.dragDirection, evalRes.shouldPrefetchTarget);
        if (this.slotYOf(neighborSlot) !== this.followNeighborTopY) {
          this.setSlotY(neighborSlot, this.followNeighborTopY);
        }
        if (Math.abs(this.slotXOf(neighborSlot) - evalRes.neighborOffsetX) >= 0.25) {
          this.setSlotX(neighborSlot, evalRes.neighborOffsetX);
        }
        if (!this.isSlotMounted(neighborSlot)) {
          this.setSlotMounted(neighborSlot, true);
        }
      } else if (this.followNeighborIdx >= 0 || this.isSlotMounted(neighborSlot)) {
        this.clearFollowNeighborState();
      }
      return;
    }

    if (this.dragDirection !== evalRes.dragDirection) {
      this.dragDirection = evalRes.dragDirection;
    }
    if (Math.abs(this.dragOffsetX - evalRes.dragOffsetX) >= 0.25) {
      this.dragOffsetX = evalRes.dragOffsetX;
    }

    if (evalRes.shouldCommitImmediately && evalRes.targetIdx >= 0) {
      this.dragArmed = false;
      this.dragCommittedInGesture = true;
      this.dragActive = false;
      this.dragDirection = 0;
      this.curDragDirection = 0;
      this.lastHorizSwipeEndAt = Date.now();
      this.selectUpIndex(evalRes.targetIdx, evalRes.commitFromDragX);
      return;
    }

    if (evalRes.armed !== this.dragArmed) {
      this.dragArmed = evalRes.armed;
      if (evalRes.armed) {
        Haptics.soft();
      }
    }
  }

  private handleHorizSwipeEnd(ev: GestureEvent | null): void {
    if (this.dragCommittedInGesture) {
      this.dragCommittedInGesture = false;
      this.lastHorizSwipeEndAt = Date.now();
      return;
    }
    if (!this.dragActive) {
      return;
    }
    const rawX: number = ev !== null && Number.isFinite(ev.offsetX) ? ev.offsetX : this.lastRawDragX;
    const vx: number = ev !== null && Number.isFinite(ev.velocityX) ? ev.velocityX : 0;
    const mode: DynamicSwipeMode = this.activeDynSwipeMode();
    const curDragX: number = mode === DYN_SWIPE_FOLLOW ? this.curDragOffsetX : this.dragOffsetX;
    const prevDir: number = mode === DYN_SWIPE_FOLLOW ? this.curDragDirection : this.dragDirection;
    this.dragActive = false;
    this.dragArmed = false;
    this.lastHorizSwipeEndAt = Date.now();

    const decision: DynamicSwipeReleaseDecision = evaluateDynamicSwipeRelease(
      mode,
      rawX,
      vx,
      curDragX,
      prevDir,
      this.selectedUpIdx,
      this.upList.length,
      this.followPageStrideVp(),
      ev === null
    );

    if (mode === DYN_SWIPE_FOLLOW) {
      if (decision.commit && decision.targetIdx >= 0) {
        const neighborSlot: number = resolveOtherFollowSlot(this.activeSlot);
        const prevNeighborDir: number = this.followNeighborDir;
        this.prepareFollowNeighbor(decision.targetIdx, decision.dir, true);
        if (!this.isSlotMounted(neighborSlot) || prevNeighborDir !== decision.dir) {
          this.setSlotY(neighborSlot, this.followNeighborTopY);
          this.setSlotX(
            neighborSlot,
            computeFollowNeighborOffsetX(this.slotXOf(this.activeSlot), decision.dir, this.followPageStrideVp())
          );
          this.setSlotMounted(neighborSlot, true);
        }
        this.runFollowSnapAnimation(decision.finalDragOffsetX, decision.targetIdx, decision.snapDurationMs, decision.dir);
      } else {
        this.runFollowSnapAnimation(0, -1, decision.snapDurationMs, decision.dir);
      }
      return;
    }

    if (decision.commit && decision.targetIdx >= 0) {
      this.dragDirection = 0;
      this.curDragDirection = 0;
      this.selectUpIndex(decision.targetIdx, decision.legacyFromDragX);
      return;
    }

    try {
      this.getUIContext().animateTo(Motion.flagshipSpring(), () => {
        this.dragOffsetX = 0;
        this.curDragOffsetX = 0;
        this.setSlotX(this.activeSlot, 0);
        this.dragDirection = 0;
        this.curDragDirection = 0;
      });
    } catch (_e) {
      this.dragOffsetX = 0;
      this.curDragOffsetX = 0;
      this.setSlotX(this.activeSlot, 0);
      this.dragDirection = 0;
      this.curDragDirection = 0;
    }
  }

  private onExternalFilterType(): void {
    if (this.syncedFilterType !== '' && this.syncedFilterType !== this.filterType) {
      if (this.isNativeSwiperMode()) {
        this.filterType = this.syncedFilterType;
        const allBridge: DynamicUpPaneBridge | undefined = this.swiperPaneBridges.get(0);
        if (allBridge !== undefined) {
          allBridge.onFilterTypeChanged(this.filterType);
        }
        return;
      }
      this.resetDragVisualState();
      this.saveCurrentFeedToCache();
      this.filterType = this.syncedFilterType;
      this.topBarTracker.reset(0);
      setTopBarHidden(false);
      setDockHidden(false);
      const nextKey: string = this.feedCacheKey(this.selectedMid, this.filterType);
      const cached: DynFeedCacheEntry | undefined = this.feedCache.get(nextKey);
      const cacheFresh: boolean = cached !== undefined && cached.items.length > 0 && (Date.now() - cached.savedAt) < 120000;
      this.feedReqSeq += 1;
      this.clearFollowLoadingWatchdog();
      this.followLoadingSkeletonOn = false;
      if (cacheFresh && cached !== undefined) {
        this.loading = false;
        this.refreshing = false;
        this.loadingMore = false;
        this.errorMsg = '';
        this.nextOffset = cached.offset;
        this.hasMore = cached.hasMore;
        this.pageNum = cached.pageNum;
        this.setDynamicItems(cached.items.slice(), true, true);
        this.schedulePostCommitWindowExpand(this.feedReqSeq);
      } else {
        this.setDynamicItems([], true);
      }
      this.exitingDragX = 0;
      this.dragOffsetX = 0;
      this.setSlotX(this.activeSlot, 0);
      this.setSlotPaneKey(this.activeSlot, 'dyn_' + this.selectedMid + '_' + this.filterType + '_' + Date.now());
      if (!cacheFresh) {
        void this.loadFeed(true);
      }
    }
  }

  private onExternalCompose(): void {
    if (this.dynComposeTick > 0 && this.loggedIn) {
      this.openComposeSheet(null);
    }
  }

  private onExternalResetUp(): void {
    if (this.dynResetUpTick > 0 && (this.selectedMid > 0 || this.selectedUpIdx > 0)) {
      this.selectUpIndex(0);
    }
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    HomeRcmdCache.setExternalScrollActive('dynamic_tab', false);
    this.likingDynIds.clear();
    Motion.endTransitionPriority('dyn_swiper');
    this.resetSwiperTransientState();
    this.clearFollowLoadingWatchdog();
    this.clearPostCommitExpandTimer();
    this.pullRefreshCtrl.reset();
    disposeHiddenRefreshContent(this.hiddenRefreshContent);
    this.hiddenRefreshContent = undefined;
    this.resetDragVisualState();
    resetCommentTapGuard(this.quickCommentCopyTapGuard);
    AiCommentGuard.invalidateScope(this.aiCmtScopeKey);
    if (this.hdrTimer >= 0) {
      clearTimeout(this.hdrTimer);
      this.hdrTimer = -1;
    }
    if (this.layoutScrollTimer >= 0) {
      clearTimeout(this.layoutScrollTimer);
      this.layoutScrollTimer = -1;
    }
    if (this.upCenterTimer >= 0) {
      clearTimeout(this.upCenterTimer);
      this.upCenterTimer = -1;
    }
  }

  private onTabReselect(): void {
    const nowLogged: boolean = BiliHttp.hasLoginCookie();
    if (nowLogged !== this.loggedIn) {
      this.loggedIn = nowLogged;
    }
    const decision = resolveTabReselectDecision(
      this.tabReselectTick,
      1,
      PrefsStore.settings().tapCurrentTabRefresh,
      nowLogged
    );
    if (!decision.matched) {
      return;
    }
    this.topBarTracker.reset(0);
    setTopBarHidden(false);
    setDockHidden(false);
    if (this.isNativeSwiperMode()) {
      const activeBridge: DynamicUpPaneBridge | undefined = this.swiperPaneBridges.get(this.selectedMid);
      if (activeBridge !== undefined) {
        activeBridge.scrollToTop(decision.refresh);
      }
      return;
    }
    this.scroller.scrollTo({
      xOffset: 0,
      yOffset: 0,
      animation: { curve: Motion.unifiedElasticScroll }
    });
    if (decision.refresh && !this.refreshing) {
      this.refreshing = true;
      void this.refreshPortalAndFeed();
    }
  }

  private onShellTabChange(): void {
    if (this.shellTab !== 1) {
      this.resetDragVisualState();
      this.resetSwiperTransientState();
      return;
    }
    if (this.shellTab === 1) {
      DynamicUnreadCoordinator.onEnterDynamicTab();
      const shouldAutoRefreshOnUnread: boolean = DynamicUnreadCoordinator.consumePendingAutoRefresh();
      this.onDynVisibilityDepChange();
      this.triggerHeaderSweep();
      const nowLogged: boolean = BiliHttp.hasLoginCookie();
      const authChanged: boolean = nowLogged !== this.loggedIn;
      this.loggedIn = nowLogged;
      if (this.isNativeSwiperMode()) {
        if (nowLogged && authChanged) {
          void this.initLoad();
        } else if (nowLogged && shouldAutoRefreshOnUnread && this.selectedMid === 0 && !this.scrolled) {
          const allBridge: DynamicUpPaneBridge | undefined = this.swiperPaneBridges.get(0);
          if (allBridge !== undefined) {
            allBridge.refresh();
          }
        } else if (nowLogged && this.upList.length === 0 && !this.portalLoading) {
          void this.reloadPortalOnly();
          this.ensureSwiperPaneLoaded(this.selectedUpIdx);
        } else if (nowLogged) {
          this.ensureSwiperPaneLoaded(this.selectedUpIdx);
          if (this.selectedUpIdx > 0) {
            this.centerSelectedUp(this.selectedUpIdx, false, 24);
          }
        }
        return;
      }
      this.recoverStrandedFollowSkeletonIfNeeded();
      if (nowLogged && (authChanged || (this.items.length === 0 && !this.loading))) {
        void this.initLoad();
      } else if (nowLogged && shouldAutoRefreshOnUnread && !this.loading && !this.refreshing && this.selectedMid === 0 && !this.scrolled) {
        this.refreshing = true;
        void this.refreshPortalAndFeed();
      } else if (nowLogged && this.upList.length === 0 && !this.portalLoading) {
        void this.reloadPortalOnly();
      } else if (nowLogged && this.selectedUpIdx > 0) {
        this.centerSelectedUp(this.selectedUpIdx, false, 24);
      }
    }
  }

  private async reloadPortalOnly(): Promise<void> {
    if (this.portalLoading || !BiliHttp.hasLoginCookie()) {
      return;
    }
    this.portalLoading = true;
    try {
      const portal: DynamicPortalResult = await BiliUserApi.fetchDynamicPortal();
      if (this.pageDisposed) {
        return;
      }
      this.applyPortalResult(portal, true);
      if (this.upList.length === 0 && this.items.length > 0 && this.selectedMid === 0) {
        this.seedUpsFromFeedIfEmpty(this.items);
      }
      this.syncTopBarState();
    } finally {
      this.portalLoading = false;
    }
  }

  private triggerHeaderSweep(): void {
    if (!Motion.isFlagship(this.motionMode) || Motion.isEnterSuppressed()) {
      this.hdrEntered = true;
      return;
    }
    this.hdrEntered = false;
    if (this.hdrTimer >= 0) {
      clearTimeout(this.hdrTimer);
    }
    this.hdrTimer = setTimeout(() => {
      this.hdrTimer = -1;
      this.hdrEntered = true;
    }, 24);
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private onAuthRefresh(): void {
    this.clearFeedCache();
    this.resetDragVisualState();
    this.resetSwiperTransientState();
    this.swiperPaneBridges.forEach((b: DynamicUpPaneBridge) => {
      b.onInvalidateCache(false);
    });
    this.loggedIn = BiliHttp.hasLoginCookie();
    DynamicStatStore.syncAccountMid(BiliHttp.cookieMid());
    void this.initLoad();
  }

  private async refreshPortalOnlyForSwiper(): Promise<void> {
    if (!BiliHttp.hasLoginCookie()) {
      return;
    }
    DynamicStatStore.syncAccountMid(BiliHttp.cookieMid());
    this.clearFeedCache();
    this.swiperPaneBridges.forEach((b: DynamicUpPaneBridge, mid: number) => {
      if (mid !== 0) {
        b.onInvalidateCache(false);
      }
    });
    this.portalLoading = true;
    try {
      const portal: DynamicPortalResult = await BiliUserApi.fetchDynamicPortal();
      if (this.pageDisposed) {
        return;
      }
      this.applyPortalResult(portal, true);
      this.syncTopBarState();
    } finally {
      this.portalLoading = false;
    }
  }

  private async initLoad(): Promise<void> {
    this.loggedIn = BiliHttp.hasLoginCookie();
    DynamicStatStore.syncAccountMid(BiliHttp.cookieMid());
    this.syncTopBarState();
    if (!this.loggedIn) {
      this.topBarTracker.reset(0);
      setTopBarHidden(false);
      setDockHidden(false);
      this.clearFeedCache();
      this.resetDragVisualState();
      this.resetSwiperTransientState();
      this.feedReqSeq += 1;
      this.liveUps = [];
      this.liveUpsRev += 1;
      this.upList = [];
      this.readUpMids = [];
      this.upHasMore = false;
      this.upOffset = '';
      this.selectedUpIdx = 0;
      this.selectedMid = 0;
      this.activeSwiperMid = 0;
      this.upSwiperInitIdx = 0;
      this.syncTopBarState();
      this.errorMsg = '';
      this.setDynamicItems([]);
      this.loading = false;
      this.followLoadingSkeletonOn = false;
      this.refreshing = false;
      this.loadingMore = false;
      return;
    }
    if (this.isNativeSwiperMode()) {
      this.portalLoading = true;
      try {
        const portal: DynamicPortalResult = await BiliUserApi.fetchDynamicPortal();
        if (this.pageDisposed) {
          return;
        }
        this.applyPortalResult(portal, false);
        this.syncTopBarState();
        this.ensureSwiperPaneLoaded(this.selectedUpIdx);
      } finally {
        this.portalLoading = false;
      }
      return;
    }
    if (this.items.length === 0) {
      this.loading = true;
    }
    this.portalLoading = true;
    try {
      const pair = await Promise.all([
        BiliUserApi.fetchDynamicPortal(),
        this.loadFeed(true)
      ]);
      if (this.pageDisposed) {
        return;
      }
      this.applyPortalResult(pair[0], false);
      if (this.upList.length === 0 && this.items.length > 0 && this.selectedMid === 0) {
        this.seedUpsFromFeedIfEmpty(this.items);
      }
      this.syncTopBarState();
    } finally {
      this.portalLoading = false;
    }
  }

  private async refreshPortalAndFeed(): Promise<void> {
    if (!BiliHttp.hasLoginCookie()) {
      this.refreshing = false;
      this.refreshInFlight = false;
      return;
    }
    this.refreshInFlight = true;
    DynamicStatStore.syncAccountMid(BiliHttp.cookieMid());
    this.clearFeedCache();
    this.portalLoading = true;
    try {
      const pair = await Promise.all([
        BiliUserApi.fetchDynamicPortal(),
        this.loadFeed(true)
      ]);
      if (this.pageDisposed) {
        return;
      }
      this.applyPortalResult(pair[0], true);
      if (this.upList.length === 0 && this.items.length > 0 && this.selectedMid === 0) {
        this.seedUpsFromFeedIfEmpty(this.items);
      }
      this.syncTopBarState();
    } finally {
      this.portalLoading = false;
      this.refreshInFlight = false;
      if (!this.pageDisposed) {
        this.refreshing = false;
      }
    }
  }

  private openLiveRoom(roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string): void {
    if (this.isSwipeClickBlocked() || roomId <= 0) {
      return;
    }
    Haptics.tap();
    const p: PlayerRouteParam = {
      bvid: '',
      aid: roomId,
      cid: roomId,
      title: title !== '' ? title : (upName + ' 的直播间'),
      cover: cover !== '' ? cover : upFace,
      ownerName: upName,
      ownerMid: upMid,
      ownerFace: upFace,
      duration: 0,
      isLive: true,
      roomId: roomId
    };
    pushFreshPlayerRoute(this.stack, p);
  }

  private async loadFeed(reset: boolean): Promise<void> {
    if (!BiliHttp.hasLoginCookie()) {
      this.loading = false;
      this.followLoadingSkeletonOn = false;
      this.refreshing = false;
      this.loadingMore = false;
      return;
    }
    let reqSeq: number = this.feedReqSeq;
    let reqPage: number = this.pageNum;
    if (reset) {
      reqSeq = ++this.feedReqSeq;
      this.nextOffset = '';
      this.pageNum = 1;
      reqPage = 1;
      this.errorMsg = '';
      this.loadMoreAutoCooldownUntil = 0;
      this.loadingMore = false;
      if (this.items.length === 0) {
        this.loading = true;
      } else {
        this.refreshing = true;
      }
    } else {
      if (this.loadingMore || this.loading || !this.hasMore) {
        return;
      }
      reqPage = this.pageNum + 1;
      this.loadingMore = true;
    }
    const targetMid: number = this.selectedMid;
    const targetType: string = targetMid > 0 ? 'all' : this.filterType;
    const curUp: DynamicUpItem | null = targetMid > 0 ? this.selectedUpItem() : null;
    if (reset && this.loading) {
      this.armFollowLoadingWatchdog(reqSeq, targetMid, targetType);
    }
    try {
      const page: DynamicFeedPage = await BiliUserApi.fetchDynamicFeed(
        targetMid,
        targetType,
        reset ? '' : this.nextOffset,
        reqPage,
        curUp !== null ? curUp.uname : '',
        curUp !== null ? curUp.face : ''
      );
      if (this.pageDisposed || reqSeq !== this.feedReqSeq || this.selectedMid !== targetMid || (targetMid === 0 && this.filterType !== targetType)) {
        return;
      }
      const resolvedPageNum: number = (page.pageNum !== undefined && page.pageNum >= reqPage) ? page.pageNum : reqPage;
      if (reset || page.error === '' || page.filteredAll === true) {
        this.nextOffset = page.offset;
        this.hasMore = page.hasMore;
        this.pageNum = resolvedPageNum;
      }
      this.errorMsg = reset ? page.error : (page.filteredAll === true ? '' : page.error);
      if (!reset && page.error !== '') {
        this.loadMoreAutoCooldownUntil = Date.now() + HOME_LOAD_MORE_ERROR_COOLDOWN_MS;
      } else {
        this.loadMoreAutoCooldownUntil = 0;
      }
      if (page.items.length > 0) {
        DynamicStatStore.recordServerItems(page.items);
      }
      if (reset) {
        this.setDynamicItems(page.items, true, true);
        this.schedulePostCommitWindowExpand(reqSeq);
        if (page.error === '' || page.filteredAll === true) {
          this.saveFeedToCache(
            targetMid,
            targetType,
            page.items,
            this.nextOffset,
            this.hasMore,
            this.pageNum,
            page.items.length === 0,
            page.filteredAll === true ? '' : page.error
          );
        }
        if (targetMid === 0 && targetType === 'all' && (page.error === '' || page.filteredAll === true)) {
          const topBaseline: string = (page.updateBaseline !== undefined && page.updateBaseline !== '')
            ? page.updateBaseline
            : (page.items.length > 0 ? page.items[0].id : '');
          DynamicUnreadCoordinator.recordFeedTopBaseline(topBaseline);
        }
        if (targetMid === 0 && this.upList.length === 0 && page.items.length > 0) {
          this.seedUpsFromFeedIfEmpty(page.items);
        }
      } else {
        const merged: DynamicFeedItem[] = this.items.slice();
        for (let i = 0; i < page.items.length; i++) {
          if (!this.itemById.has(page.items[i].id)) {
            merged.push(page.items[i]);
          }
        }
        if (merged.length !== this.items.length) {
          this.setDynamicItems(merged);
        }
        if (page.error === '' || page.filteredAll === true) {
          this.saveFeedToCache(targetMid, targetType, merged, this.nextOffset, this.hasMore, this.pageNum);
        }
      }
    } finally {
      if (!this.pageDisposed && reqSeq === this.feedReqSeq && this.selectedMid === targetMid && (targetMid !== 0 || this.filterType === targetType)) {
        this.clearFollowLoadingWatchdog();
        this.loading = false;
        this.followLoadingSkeletonOn = false;
        this.refreshing = false;
        this.loadingMore = false;
      }
    }
  }

  private selectUpByMid(mid: number): void {
    if (mid <= 0) {
      this.selectUpIndex(0);
      return;
    }
    for (let i = 0; i < this.upList.length; i++) {
      if (this.upList[i].mid === mid) {
        this.selectUpIndex(i + 1);
        return;
      }
    }
  }

  /** 带方向性弹簧视差过渡、会话内缓存秒切与顶部选中自动居中的 UP 主切换 */
  private selectUpIndex(nextIdx: number, fromDragX: number = 0): void {
    if (this.isNativeSwiperMode()) {
      this.selectSwiperUpIndex(nextIdx, true);
      return;
    }
    const total: number = this.upList.length + 1;
    if (nextIdx < 0 || nextIdx >= total) {
      return;
    }
    if (nextIdx === this.selectedUpIdx) {
      // 再次点击当前已选 UP：将其重新居中并平滑回顶
      Haptics.soft();
      this.topBarTracker.reset(0);
      setTopBarHidden(false);
      setDockHidden(false);
      this.centerSelectedUp(nextIdx, true);
      this.scroller.scrollTo({
        xOffset: 0,
        yOffset: 0,
        animation: { curve: Motion.unifiedElasticScroll }
      });
      return;
    }
    this.saveCurrentFeedToCache();
    const forward: boolean = nextIdx > this.selectedUpIdx;
    Haptics.tick();
    const nextMid: number = nextIdx === 0 ? 0 : this.upList[nextIdx - 1].mid;
    // 切换并立即消除未读小红点（不重建 ListItem，保持头像与居中动画顺滑零闪烁）
    if (nextIdx > 0 && this.upList[nextIdx - 1].hasUpdate && this.readUpMids.indexOf(nextMid) < 0) {
      this.readUpMids = this.readUpMids.concat([nextMid]);
    }

    const nextType: string = nextMid > 0 ? 'all' : this.filterType;
    const cacheKey: string = this.feedCacheKey(nextMid, nextType);
    const cached: DynFeedCacheEntry | undefined = this.feedCache.get(cacheKey);
    const nowMs: number = Date.now();
    const cacheFresh: boolean = cached !== undefined && cached.items.length > 0 && (nowMs - cached.savedAt) < 120000;
    const emptyCacheFresh: boolean = cached !== undefined &&
      isDynamicEmptyCacheFresh(cached.confirmedEmpty, cached.savedAt, nowMs);

    this.followAnimGen += 1;
    this.clearFollowLoadingWatchdog();
    this.clearPostCommitExpandTimer();
    this.clearFollowNeighborState();
    this.paneSlideTransitionOn = true;
    this.followLoadingSkeletonOn = false;
    this.dragActive = false;
    this.dragArmed = false;
    this.dragDirection = 0;
    this.curDragDirection = 0;
    this.exitingDragX = fromDragX;
    const switchSeq: number = ++this.feedReqSeq;

    const applySwitch = (): void => {
      this.dragOffsetX = 0;
      this.curDragOffsetX = 0;
      this.setSlotX(this.activeSlot, 0);
      this.setSlotY(this.activeSlot, 0);
      this.slideForward = forward;
      this.selectedUpIdx = nextIdx;
      this.selectedMid = nextMid;
      this.errorMsg = '';
      this.refreshing = false;
      this.loadingMore = false;
      this.lastWindowScrollY = 0;
      if (cacheFresh && cached !== undefined) {
        this.loading = false;
        this.nextOffset = cached.offset;
        this.hasMore = cached.hasMore;
        this.pageNum = cached.pageNum;
        this.setDynamicItems(cached.items.slice(), true, true);
        this.schedulePostCommitWindowExpand(switchSeq);
      } else if (emptyCacheFresh && cached !== undefined) {
        this.loading = false;
        this.nextOffset = cached.offset;
        this.hasMore = cached.hasMore;
        this.pageNum = cached.pageNum;
        this.errorMsg = cached.emptyHint ?? '';
        this.setDynamicItems([], true);
      } else {
        this.loading = true;
        this.nextOffset = '';
        this.hasMore = false;
        this.pageNum = 1;
        this.setDynamicItems([], true);
      }
      this.setSlotPaneKey(this.activeSlot, 'dyn_' + nextMid + '_' + nextType + '_' + Date.now());
    };

    try {
      this.getUIContext().animateTo(Motion.flagshipParallax(), () => {
        applySwitch();
      });
    } catch (_e) {
      applySwitch();
    }
    this.centerSelectedUp(nextIdx, true);
    this.syncTopBarState();
    this.topBarTracker.reset(0);
    setTopBarHidden(false);
    setDockHidden(false);
    this.scroller.scrollEdge(Edge.Top);
    if (this.upHasMore && !this.loadingMoreUps && nextIdx >= Math.max(1, this.upList.length - 3)) {
      void this.loadMoreUps();
    }
    if (!cacheFresh && !emptyCacheFresh) {
      void this.loadFeed(true);
    }
  }

  private openVideoCard(bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string): void {
    if (this.isSwipeClickBlocked() || bvid === '') {
      return;
    }
    PlayPreloadCache.warmVideo(bvid, 0);
    const p: PlayerRouteParam = {
      bvid: bvid,
      aid: aid,
      cid: 0,
      title: title,
      cover: cover,
      ownerName: upName,
      ownerMid: upMid,
      ownerFace: upFace,
      duration: 0,
      geoId: 'dyn_v_' + bvid
    };
    pushFreshPlayerRoute(this.stack, p);
  }

  private openBangumiCard(
    seasonId: number,
    epId: number,
    title: string,
    cover: string,
    badge: string,
    showName: string,
    showFace: string
  ): void {
    if (this.isSwipeClickBlocked() || (seasonId <= 0 && epId <= 0)) {
      return;
    }
    const safeSid: number = seasonId > 0 ? Math.floor(seasonId) : 0;
    const safeEp: number = epId > 0 ? Math.floor(epId) : 0;
    PlayPreloadCache.warmBangumi(safeSid, safeEp, false);
    const p: PlayerRouteParam = {
      bvid: '',
      aid: 0,
      cid: 0,
      title: title !== '' ? title : (showName !== '' ? showName : (safeEp > 0 ? ('番剧 ep' + safeEp) : ('番剧 ss' + safeSid))),
      cover: cover !== '' ? cover : showFace,
      ownerName: showName !== '' ? showName : (badge !== '' ? badge : '追剧'),
      ownerMid: 0,
      ownerFace: showFace,
      duration: 0,
      geoId: 'dyn_pgc_' + String(safeEp > 0 ? safeEp : safeSid),
      isLive: false,
      roomId: 0,
      isBangumi: true,
      seasonId: safeSid > 0 ? safeSid : undefined,
      epId: safeEp > 0 ? safeEp : undefined
    };
    pushFreshPlayerRoute(this.stack, p);
  }

  private openBigImage(url: string, geoId: string): void {
    if (this.isSwipeClickBlocked()) {
      return;
    }
    Haptics.tap();
    HeroTransition.openBigImage(this.getUIContext(), url, geoId, Tokens.rSm);
  }

  private applyLocalStatPatchById(
    dynId: string,
    likeCount: number,
    isLiked: boolean,
    commentCount: number,
    forwardCount: number
  ): void {
    if (this.isNativeSwiperMode()) {
      this.swiperPaneBridges.forEach((b: DynamicUpPaneBridge) => {
        b.patchItemStat(dynId, likeCount, isLiked, commentCount, forwardCount);
      });
    }
    const idx: number | undefined = this.indexById.get(dynId);
    if (idx === undefined || idx < 0 || idx >= this.items.length) {
      return;
    }
    const cur: DynamicFeedItem = this.items[idx];
    if (cur.id !== dynId) {
      return;
    }
    const updated: DynamicFeedItem = cloneDynamicItemWithStat(cur, {
      likeCount: likeCount,
      commentCount: commentCount,
      forwardCount: forwardCount,
      isLiked: isLiked
    });
    const cloned: DynamicFeedItem[] = this.items.slice();
    cloned[idx] = updated;
    this.items = cloned;
    this.itemById.set(updated.id, updated);
    this.dynItemRev += 1;
    this.saveCurrentFeedToCache();
  }

  private toggleLike(item: DynamicFeedItem, _idx: number): void {
    if (this.isSwipeClickBlocked()) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    const dynId: string = item.id;
    if (dynId === '' || this.likingDynIds.has(dynId)) {
      return;
    }
    const latestBase: DynamicFeedItem = this.itemById.get(dynId) ?? item;
    const resolvedCur: DynamicFeedItem = DynamicStatStore.applyToItem(latestBase);
    const prevLiked: boolean = resolvedCur.isLiked;
    const prevLikeCount: number = resolvedCur.likeCount;
    const prevMutAt: number = DynamicStatStore.getLikeMutatedAt(dynId);
    const nextLiked: boolean = !prevLiked;
    const optimisticCount: number = computeResolvedLikeCount(prevLiked, prevLikeCount, nextLiked, false);
    this.likingDynIds.add(dynId);
    Haptics.tap();
    // 先行乐观更新本地状态与共享注册表，消除网络往返等待造成的「点击无响应」观感，失败时精准回滚
    DynamicStatStore.recordLikeMutation(
      dynId,
      nextLiked,
      optimisticCount,
      resolvedCur.commentCount,
      resolvedCur.forwardCount,
      resolvedCur
    );
    this.applyLocalStatPatchById(
      dynId,
      optimisticCount,
      nextLiked,
      resolvedCur.commentCount,
      resolvedCur.forwardCount
    );
    void BiliUserApi.thumbDynamicDetailed(resolvedCur, nextLiked).then((res: DynamicThumbResult) => {
      this.likingDynIds.delete(dynId);
      if (this.pageDisposed) {
        return;
      }
      if (res.ok) {
        const finalLiked: boolean = res.liked;
        const finalCount: number = computeResolvedLikeCount(prevLiked, prevLikeCount, finalLiked, res.alreadySynced === true);
        DynamicStatStore.recordLikeMutation(
          dynId,
          finalLiked,
          finalCount,
          resolvedCur.commentCount,
          resolvedCur.forwardCount,
          resolvedCur
        );
        this.applyLocalStatPatchById(
          dynId,
          finalCount,
          finalLiked,
          resolvedCur.commentCount,
          resolvedCur.forwardCount
        );
        if (res.alreadySynced === true) {
          Toast.info(finalLiked ? '你已赞过该内容' : '已取消点赞');
        }
      } else {
        DynamicStatStore.revertLikeMutation(dynId, prevLiked, prevLikeCount, prevMutAt);
        this.applyLocalStatPatchById(
          dynId,
          prevLikeCount,
          prevLiked,
          resolvedCur.commentCount,
          resolvedCur.forwardCount
        );
        Toast.err(res.message !== '' ? res.message : '点赞操作失败');
      }
    }).catch(() => {
      this.likingDynIds.delete(dynId);
      if (this.pageDisposed) {
        return;
      }
      DynamicStatStore.revertLikeMutation(dynId, prevLiked, prevLikeCount, prevMutAt);
      this.applyLocalStatPatchById(
        dynId,
        prevLikeCount,
        prevLiked,
        resolvedCur.commentCount,
        resolvedCur.forwardCount
      );
      Toast.err('网络异常，请检查网络后重试');
    });
  }

  private openDynamicDetail(item: DynamicFeedItem, focusComment: boolean = false): void {
    if (this.isSwipeClickBlocked()) {
      return;
    }
    const freshItem: DynamicFeedItem = DynamicStatStore.applyToItem(item);
    Haptics.tap();
    if (!focusComment && freshItem.type === 'DYNAMIC_TYPE_ARTICLE' && freshItem.id !== '') {
      const ap: ArticleDetailRouteParam = {
        id: freshItem.id,
        isOpus: true,
        title: freshItem.videoTitle !== '' ? freshItem.videoTitle : freshItem.text.substring(0, 36),
        cover: freshItem.images.length > 0 ? freshItem.images[0] : '',
        authorName: freshItem.authorName,
        authorMid: freshItem.authorMid
      };
      this.stack.pushPathByName('article_detail', ap);
      return;
    }
    const p: DynamicDetailRouteParam = { item: freshItem, focusComment: focusComment };
    this.stack.pushPathByName('dynamic_detail', p);
  }

  private openCommentSheetAuthorSpace(c: CommentItem): void {
    const up: UpSpaceRouteParam | null = buildCommentUpSpaceRoute(c);
    if (up === null) {
      return;
    }
    Haptics.tap();
    this.commentSheetOpen = false;
    this.stack.pushPathByName('up_space', up);
  }

  private openCommentDrawer(item: DynamicFeedItem): void {
    this.openDynamicDetail(item, true);
  }

  private isDynTabUpComment(c: CommentItem): boolean {
    if (c.isUpOwner) {
      return true;
    }
    return this.commentTarget !== null && this.commentTarget.authorMid > 0 && c.mid > 0 && c.mid === this.commentTarget.authorMid;
  }

  private onGlobalSettingsRev(): void {
    const cfg: AppSettings = PrefsStore.settings();
    const nextDynSig: string = this.computeDynFilterSig(cfg);
    if (nextDynSig !== this.lastDynFilterSig) {
      this.lastDynFilterSig = nextDynSig;
      this.clearFeedCache();
      if (!this.dragActive && !this.followSnapping) {
        this.clearFollowNeighborState();
      }
      if (this.loggedIn) {
        if (this.isNativeSwiperMode()) {
          this.swiperPaneBridges.forEach((b: DynamicUpPaneBridge) => {
            b.onInvalidateCache(true);
          });
        } else {
          void this.loadFeed(true);
        }
      }
    }
    const prevMode: string = this.lastAiFilterMode;
    const prevAiSig: string = this.lastAiConfigSig;
    const prevDropSig: string = this.lastDropFilterSig;
    const nextSig: string = AiCommentGuard.configSignature(cfg);
    const nextDropSig: string = AiCommentGuard.dropFilterSignature(cfg);
    const nextBlockSnap: LocalBlocklistSnapshot = buildLocalBlocklistSnapshot(
      cfg.homeFilter.blockedUps, PrefsStore.loadBlockedMids()
    );
    const blockDiff: LocalBlocklistDiff = diffLocalBlocklistSnapshots(this.lastBlocklistSnap, nextBlockSnap);
    if (nextSig === prevAiSig && nextDropSig === prevDropSig && blockDiff === 'unchanged') {
      return;
    }
    this.lastAiFilterMode = cfg.aiCommentFilterMode;
    this.lastAiConfigSig = nextSig;
    this.lastDropFilterSig = nextDropSig;
    this.lastBlocklistSnap = nextBlockSnap;
    const aiOrDropChanged: boolean = nextSig !== prevAiSig || nextDropSig !== prevDropSig;
    if (!aiOrDropChanged && blockDiff === 'added_only') {
      if (this.comments.length > 0) {
        this.comments = HomeFilterEngine.filterLocalBlockedComments(this.comments);
      }
      return;
    }
    this.unfoldedAiCommentIds = [];
    if (((aiOrDropChanged && (prevMode === 'hide' || prevDropSig !== nextDropSig)) || blockDiff === 'removed') &&
      this.commentTarget !== null) {
      this.reloadDynComments(this.commentTarget);
      return;
    }
    if (this.comments.length > 0) {
      const upMid: number = this.commentTarget !== null ? this.commentTarget.authorMid : 0;
      this.comments = HomeFilterEngine.reapplyCommentFilter(this.comments, upMid, false);
      this.scheduleDynTabAvatarScan(this.comments, upMid, true);
    }
  }

  private isDynTabCommentExpanded(rpid: string): boolean {
    return this.expandedCommentIds.indexOf(rpid) >= 0;
  }

  private toggleDynTabCommentExpanded(rpid: string): void {
    Haptics.tick();
    this.expandedCommentIds = toggleIdInList(this.expandedCommentIds, rpid);
  }

  private isAiUnfolded(rpid: string): boolean {
    return this.unfoldedAiCommentIds.indexOf(rpid) >= 0;
  }

  private unfoldAiComment(rpid: string): void {
    if (this.unfoldedAiCommentIds.indexOf(rpid) < 0) {
      this.unfoldedAiCommentIds = this.unfoldedAiCommentIds.concat([rpid]);
    }
  }

  private isAiFolded(c: CommentItem): boolean {
    return AiCommentGuard.shouldFold(c, this.aiCommentFilterMode, this.aiCommentThreshold, this.isAiUnfolded(c.rpid));
  }

  private blockDynTabAiCommentUser(c: CommentItem, forceAsk: boolean = false): void {
    if (c.mid <= 0) {
      return;
    }
    BlockUserCoordinator.requestBlockUser({
      mid: c.mid,
      uname: c.uname,
      reSrc: 15,
      forceAsk: forceAsk,
      localSuccessToast: '已拉黑该用户并移除评论',
      onLocalApplied: () => {
        if (this.commentTarget !== null) {
          const oid: string = this.commentTarget.commentOid !== '' ? this.commentTarget.commentOid : this.commentTarget.id;
          const ctype: number = this.commentTarget.commentType > 0 ? this.commentTarget.commentType : 17;
          AiCommentGuard.notifyBlockedMidsInScope(oid, ctype, [c.mid]);
        }
        this.comments = AiCommentGuard.removeMidFromList(this.comments, c.mid);
      }
    });
  }

  private batchBlockDynTabAiMids(mids: number[]): void {
    if (mids.length === 0) {
      return;
    }
    this.comments = AiCommentGuard.removeMidsFromList(this.comments, mids);
  }

  private scheduleDynTabAvatarScan(list: CommentItem[], upMid: number, resetScope: boolean): void {
    AiCommentGuard.scheduleGreyZoneScan(
      this.aiCmtScopeKey,
      list,
      upMid,
      (rpid: string, newScore: number, newReason: string, mode: string) => {
        if (this.pageDisposed) {
          return;
        }
        const next: CommentItem[] | null = AiCommentGuard.applyAvatarHitToList(
          this.comments, rpid, newScore, newReason, mode
        );
        if (next !== null) {
          this.comments = next;
        }
      },
      resetScope
    );
  }

  private reloadDynComments(item: DynamicFeedItem): void {
    const reqSeq: number = ++this.commentReqSeq;
    const reqSort: number = this.commentSortMode;
    this.commentsLoading = true;
    this.expandedCommentIds = [];
    this.unfoldedAiCommentIds = [];
    AiCommentGuard.invalidateScope(this.aiCmtScopeKey);
    void BiliVideoApi.fetchComments(item.commentOid, item.commentType, 1, reqSort, item.authorMid).then((list: CommentItem[]) => {
      if (this.pageDisposed || reqSeq !== this.commentReqSeq || reqSort !== this.commentSortMode) {
        return;
      }
      this.comments = list;
      this.commentsLoading = false;
      this.scheduleDynTabAvatarScan(list, item.authorMid, true);
    });
  }

  private openComposeSheet(repostTarget: DynamicFeedItem | null): void {
    if (repostTarget !== null && this.isSwipeClickBlocked()) {
      return;
    }
    Haptics.tap();
    this.composeRepostTarget = repostTarget;
    this.composeDraft = '';
    this.composePics = [];
    this.composeUploading = false;
    this.composeEmoteOpen = false;
    this.composeSending = false;
    this.composeSheetOpen = true;
  }

  private async pickComposeImages(): Promise<void> {
    if (this.composeUploading || this.composePics.length >= 9) {
      return;
    }
    try {
      const opts: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
      opts.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      opts.maxSelectNumber = Math.max(1, 9 - this.composePics.length);
      const picker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
      const res: photoAccessHelper.PhotoSelectResult = await picker.select(opts);
      if (res.photoUris === undefined || res.photoUris.length === 0) {
        return;
      }
      this.composeUploading = true;
      const next: UploadedDynPic[] = this.composePics.slice();
      for (let i = 0; i < res.photoUris.length; i++) {
        const up: UploadedDynPic | null = await BiliUserApi.uploadDynamicImage(res.photoUris[i]);
        if (up !== null) {
          next.push(up);
        }
      }
      this.composePics = next;
      this.composeUploading = false;
      if (next.length > 0) {
        Haptics.success();
        Toast.ok('图片已上传（' + next.length + '/9）');
      } else {
        Toast.err('图片上传失败，请检查登录态或网络');
      }
    } catch (_e) {
      this.composeUploading = false;
    }
  }

  private submitCompose(): void {
    if (this.composeSending || this.composeUploading) {
      return;
    }
    const text: string = this.composeDraft.trim();
    if (this.composeRepostTarget === null && text === '' && this.composePics.length === 0) {
      Toast.info('请先输入动态内容或选择图片');
      return;
    }
    this.composeSending = true;
    Haptics.confirm();
    const repostTarget: DynamicFeedItem | null = this.composeRepostTarget;
    const task: Promise<boolean> = repostTarget !== null
      ? BiliUserApi.repostDynamic(repostTarget.id, text)
      : (this.composePics.length > 0
        ? BiliUserApi.createRichDynamic(text, this.composePics)
        : BiliUserApi.createTextDynamic(text));
    void task.then((ok: boolean) => {
      this.composeSending = false;
      if (ok) {
        if (repostTarget !== null && repostTarget.id !== '') {
          const curTarget: DynamicFeedItem = DynamicStatStore.applyToItem(this.itemById.get(repostTarget.id) ?? repostTarget);
          const nextForward: number = DynamicStatStore.recordForwardDelta(repostTarget.id, 1, curTarget);
          this.applyLocalStatPatchById(
            repostTarget.id,
            curTarget.likeCount,
            curTarget.isLiked,
            curTarget.commentCount,
            nextForward
          );
        }
        Haptics.success();
        const isRepost: boolean = repostTarget !== null;
        Toast.ok(isRepost ? '转发成功' : '动态已发布');
        this.composeSheetOpen = false;
        this.composeDraft = '';
        this.composePics = [];
        this.composeEmoteOpen = false;
        this.composeRepostTarget = null;
        const selfMid: number = BiliHttp.cookieMid();
        const postAction: DynamicPostComposeAction = resolveDynamicPostComposeAction(
          isRepost,
          this.selectedMid,
          selfMid
        );
        if (postAction.invalidateAllFeedCache) {
          this.invalidateFeedCacheByMid(0);
          if (this.isNativeSwiperMode()) {
            const allBridge: DynamicUpPaneBridge | undefined = this.swiperPaneBridges.get(0);
            if (allBridge !== undefined) {
              allBridge.onInvalidateCache(postAction.reloadActiveFeed && this.selectedMid === 0);
            }
          }
        }
        if (postAction.invalidateSelfFeedCache && selfMid > 0) {
          this.invalidateFeedCacheByMid(selfMid);
          if (this.isNativeSwiperMode()) {
            const selfBridge: DynamicUpPaneBridge | undefined = this.swiperPaneBridges.get(selfMid);
            if (selfBridge !== undefined) {
              selfBridge.onInvalidateCache(postAction.reloadActiveFeed && this.selectedMid === selfMid);
            }
          }
        }
        if (postAction.reloadActiveFeed && !this.isNativeSwiperMode()) {
          void this.loadFeed(true);
        }
      } else {
        Toast.err(repostTarget !== null ? '转发失败，请检查登录状态' : '发布失败，请检查登录状态');
      }
    });
  }

  private handleDeleteDynamic(item: DynamicFeedItem): void {
    Haptics.warn();
    void BiliUserApi.deleteDynamic(item.id).then((ok: boolean) => {
      if (ok) {
        if (this.isNativeSwiperMode()) {
          this.swiperPaneBridges.forEach((b: DynamicUpPaneBridge) => {
            b.removeItemById(item.id);
          });
          this.feedCache.forEach((entry: DynFeedCacheEntry, key: string) => {
            const nextList: DynamicFeedItem[] = entry.items.filter((d: DynamicFeedItem) => d.id !== item.id);
            if (nextList.length !== entry.items.length) {
              this.feedCache.set(key, {
                items: nextList,
                offset: entry.offset,
                hasMore: entry.hasMore,
                pageNum: entry.pageNum,
                savedAt: entry.savedAt,
                confirmedEmpty: nextList.length === 0 ? true : undefined,
                emptyHint: entry.emptyHint
              });
            }
          });
        } else {
          this.setDynamicItems(this.items.filter((d: DynamicFeedItem) => d.id !== item.id));
          this.saveFeedToCache(
            this.selectedMid,
            this.selectedMid > 0 ? 'all' : this.filterType,
            this.items,
            this.nextOffset,
            this.hasMore,
            this.pageNum
          );
        }
        Toast.ok('已删除该条动态');
      } else {
        Toast.err('删除失败');
      }
    });
  }

  private async pickDynCommentPics(): Promise<void> {
    if (this.commentUploading) {
      return;
    }
    const next: UploadedDynPic[] | null = await pickAndUploadCommentPics(
      this.commentPics,
      9,
      (u: boolean) => { this.commentUploading = u; }
    );
    if (next !== null) {
      this.commentPics = next;
    }
  }

  private submitDynComment(): void {
    if (this.commentTarget === null) {
      return;
    }
    const msg: string = this.commentDraft.trim();
    if (msg === '' && this.commentPics.length === 0) {
      return;
    }
    if (this.commentUploading) {
      Toast.info('图片正在上传，请稍候...');
      return;
    }
    const target: DynamicFeedItem = this.commentTarget;
    const pics: UploadedDynPic[] = this.commentPics.slice();
    Haptics.confirm();
    void BiliVideoApi.postComment(target.commentOid, target.commentType, msg, '', '', pics).then((ok: boolean) => {
      if (ok) {
        if (target.id !== '') {
          const curTarget: DynamicFeedItem = DynamicStatStore.applyToItem(this.itemById.get(target.id) ?? target);
          const nextComment: number = DynamicStatStore.recordCommentDelta(target.id, 1, curTarget);
          this.applyLocalStatPatchById(
            target.id,
            curTarget.likeCount,
            curTarget.isLiked,
            nextComment,
            curTarget.forwardCount
          );
        }
        this.commentDraft = '';
        this.commentPics = [];
        Toast.ok(pics.length > 0 ? '带图评论已发送' : '评论已发送');
        this.reloadDynComments(target);
      } else {
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '发送评论失败');
      }
    });
  }

  @Builder
  composeSheetBuilder() {
    Column({ space: 12 }) {
      Row() {
        Text(this.composeRepostTarget !== null ? '转发动态' : '发布新动态')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
        Blank()
        Text(this.composeSending ? '发送中...' : '发布')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accentInk)
          .padding({ left: 16, right: 16, top: 7, bottom: 7 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accent)
          .opacity(this.composeSending ? 0.6 : 1)
          .onClick(() => {
            this.submitCompose();
          })
      }
      .width('100%')

      if (this.composeRepostTarget !== null) {
        Column({ space: 4 }) {
          Text('@' + this.composeRepostTarget.authorName)
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
          Text(resolveRepostPreviewText(
            this.composeRepostTarget.text,
            this.composeRepostTarget.videoTitle,
            this.composeRepostTarget.origText,
            this.composeRepostTarget.origVideoTitle
          ))
            .fontSize(Tokens.fsFoot)
            .fontColor(this.pal.dim)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .width('100%')
        .padding(10)
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.pal.surface2)
        .alignItems(HorizontalAlign.Start)
      }

      EmoteRichInput({
        text: this.composeDraft,
        placeholder: this.composeRepostTarget !== null ? '说说你的看法（可选）...' : '分享此刻的想法、图片或日常...',
        inputId: 'dyn_tab_compose_input',
        fixedHeightVal: 120,
        fontSizeVal: Tokens.fsBody,
        borderRadiusVal: Tokens.rMd,
        padLeft: 12,
        padRight: 12,
        padTop: 10,
        padBottom: 10,
        enterKey: EnterKeyType.NEW_LINE,
        inputController: this.composeInputCtrl,
        onDraftChange: (v: string) => {
          this.composeDraft = v;
        }
      })
        .width('100%')

      // 已上传图片预览条（支持点击移除）
      if (this.composeRepostTarget === null && this.composePics.length > 0) {
        Scroll() {
          Row({ space: 8 }) {
            ForEach(this.composePics, (pic: UploadedDynPic, idx: number) => {
              Stack({ alignContent: Alignment.TopEnd }) {
                Image(pic.imgSrc)
                  .width(68)
                  .height(68)
                  .borderRadius(8)
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(this.pal.surface2)
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.xmark')).fontSize(10).fontColor(['#FFFFFF'])
                }
                .width(18)
                .height(18)
                .borderRadius(9)
                .backgroundColor('#99000000')
                .margin({ top: 3, right: 3 })
                .onClick(() => {
                  Haptics.soft();
                  const next: UploadedDynPic[] = this.composePics.slice();
                  next.splice(idx, 1);
                  this.composePics = next;
                })
              }
            }, (pic: UploadedDynPic, idx: number) => pic.imgSrc + '_' + idx)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .scrollBar(BarState.Off)
        .width('100%')
      }

      // 工具栏：选择图片上传 + B 站表情面板
      Row({ space: 10 }) {
        if (this.composeRepostTarget === null) {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.picture_on_square'))
              .fontSize(15)
              .fontColor([this.pal.accent])
            Text(this.composeUploading ? '上传中...' : ('加图片 (' + this.composePics.length + '/9)'))
              .fontSize(12)
              .fontColor(this.pal.accent)
          }
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accentSoft)
          .onClick(() => { void this.pickComposeImages(); })
        }

        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.face_smiling'))
            .fontSize(15)
            .fontColor([this.composeEmoteOpen ? this.pal.accent : this.pal.dim])
          Text('表情')
            .fontSize(12)
            .fontColor(this.composeEmoteOpen ? this.pal.accent : this.pal.dim)
        }
        .id('dyn_tab_compose_emote_btn')
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.composeEmoteOpen ? this.pal.accentSoft : this.pal.surface2)
        .onClick(() => {
          Haptics.tick();
          if (!this.composeEmoteOpen) {
            this.composeInputCtrl.stopEditing();
          }
          this.composeEmoteOpen = !this.composeEmoteOpen;
        })
      }
      .width('100%')

      if (this.composeEmoteOpen) {
        EmotePickerBar({
          onPick: (tok: string) => {
            this.composeInputCtrl.insertEmote(tok);
          }
        })
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: 26 })
  }

  @Builder
  commentSheetBuilder() {
    Column({ space: this.commentSheetBox().continuous ? 0 : 10 }) {
      Row({ space: 8 }) {
        Text('动态评论')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
        Blank()
        Row({ space: 6 }) {
          Text('按热度')
            .fontSize(Tokens.fsCaption)
            .fontWeight(this.commentSortMode === 3 ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.commentSortMode === 3 ? this.pal.accent : this.pal.dim2)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(this.commentSheetBox().chipRadius)
            .backgroundColor(this.commentSortMode === 3 ? this.pal.accentSoft : this.pal.surface2)
            .onClick(() => {
              if (this.commentSortMode !== 3 && this.commentTarget !== null) {
                Haptics.tick();
                this.commentSortMode = 3;
                this.reloadDynComments(this.commentTarget);
              }
            })
          Text('按时间')
            .fontSize(Tokens.fsCaption)
            .fontWeight(this.commentSortMode === 2 ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.commentSortMode === 2 ? this.pal.accent : this.pal.dim2)
            .padding({ left: 10, right: 10, top: 4, bottom: 4 })
            .borderRadius(this.commentSheetBox().chipRadius)
            .backgroundColor(this.commentSortMode === 2 ? this.pal.accentSoft : this.pal.surface2)
            .onClick(() => {
              if (this.commentSortMode !== 2 && this.commentTarget !== null) {
                Haptics.tick();
                this.commentSortMode = 2;
                this.reloadDynComments(this.commentTarget);
              }
            })
        }
      }
      .width('100%')
      .padding({
        left: this.commentSheetBox().continuous ? this.commentSheetBox().padH : 16,
        right: this.commentSheetBox().continuous ? this.commentSheetBox().padH : 16,
        top: 6,
        bottom: this.commentSheetBox().continuous ? 10 : 0
      })
      .border(this.commentSheetBox().showBottomDivider
        ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
        : { width: 0, color: Color.Transparent })

      if (this.commentTarget !== null) {
        DafeiyuCommentBanner({
          oid: this.commentTarget.commentOid !== '' ? this.commentTarget.commentOid : this.commentTarget.id,
          commentType: this.commentTarget.commentType > 0 ? this.commentTarget.commentType : 17,
          inSheet: true,
          compact: true,
          padH: 16,
          padTop: 4,
          padBottom: 2,
          onBatchBlock: (mids: number[]) => { this.batchBlockDynTabAiMids(mids); },
          onOpenFullSettings: () => {
            this.commentSheetOpen = false;
            this.stack.pushPathByName('settings_dafeiyu', null);
          }
        })
      }

      if (this.commentsLoading) {
        Column() {
          LoadingProgress().width(28).height(28).color(this.pal.accent)
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else if (this.comments.length === 0) {
        Column() {
          Text('暂无评论，来抢个沙发')
            .fontSize(Tokens.fsFoot)
            .fontColor(this.pal.dim2)
        }
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: this.commentSheetBox().listSpace }) {
          LazyForEach(this.commentsDs, (c: CommentItem) => {
            ListItem() {
              if (this.isAiFolded(c)) {
                Row() {
                  AiCommentFoldBar({
                    reason: c.aiBotReason ?? '',
                    score: c.aiBotScore ?? 0,
                    isRuleHit: c.aiBotRuleHit === true,
                    canBlock: c.mid > 0,
                    onExpand: () => { this.unfoldAiComment(c.rpid); },
                    onBlock: () => { this.blockDynTabAiCommentUser(c); }
                  })
                }
                .width('100%')
                .padding({
                  left: this.commentSheetBox().padH,
                  right: this.commentSheetBox().padH,
                  top: this.commentSheetBox().continuous ? 6 : 2,
                  bottom: this.commentSheetBox().continuous ? 6 : 2
                })
                .border(this.commentSheetBox().showBottomDivider
                  ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
                  : { width: 0, color: Color.Transparent })
              } else {
              Row({ space: this.commentSheetBox().rowGap }) {
                VerifiedAvatarView({
                  srcUrl: c.avatar,
                  avatarSize: this.commentSheetBox().avatarSize,
                  officialVerify: c.officialVerify ?? -1,
                  onTap: () => {
                    this.openCommentSheetAuthorSpace(c);
                  }
                })
                  .id('dyntab_comment_avatar_' + c.rpid)
                  .accessibilityText('查看 ' + PrefsStore.formatUpName(c.mid, c.uname) + ' 的主页')
                Column({ space: this.commentSheetBox().contentGap }) {
                  Row({ space: 6 }) {
                    Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
                      Text(PrefsStore.formatUpName(c.mid, c.uname))
                        .fontSize(Tokens.fsCaption)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.pal.dim)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .flexShrink(1)
                        .onClick(() => {
                          this.openCommentSheetAuthorSpace(c);
                        })
                      if (this.isDynTabUpComment(c)) {
                        Text('UP')
                          .fontSize(9.5)
                          .fontWeight(FontWeight.Bold)
                          .fontColor('#FFFFFF')
                          .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                          .borderRadius(4)
                          .backgroundColor(this.pal.accent)
                          .margin({ left: 5 })
                          .flexShrink(0)
                      }
                      if (c.level > 0) {
                        Text('LV' + c.level)
                          .fontSize(9)
                          .fontWeight(FontWeight.Bold)
                          .fontColor('#FFFFFF')
                          .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(this.pal.levelBg)
                          .margin({ left: 5 })
                          .flexShrink(0)
                      }
                      if (c.isTop) {
                        Text('置顶')
                          .fontSize(9.5)
                          .fontColor(this.pal.accent)
                          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(this.pal.accentSoft)
                          .margin({ left: 5 })
                          .flexShrink(0)
                      }
                      if (c.upLiked === true) {
                        Text('UP赞过')
                          .fontSize(9.5)
                          .fontColor(this.pal.accent)
                          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(this.pal.accentSoft)
                          .margin({ left: 5 })
                          .flexShrink(0)
                      }
                      if (AiCommentGuard.shouldShowAiTag(c, this.aiCommentFilterMode, this.aiCommentThreshold)) {
                        AiCommentTagBadge({
                          reason: c.aiBotReason ?? '',
                          score: c.aiBotScore ?? 0,
                          isRuleHit: c.aiBotRuleHit === true
                        })
                      }
                    }
                    .layoutWeight(1)
                    Text(Format.relativeTime(c.ctime))
                      .fontSize(11)
                      .fontColor(this.pal.dim2)
                      .maxLines(1)
                      .flexShrink(0)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                  if (isChargedComment(c)) {
                    ChargedCommentBadge({
                      label: resolveChargedCommentBadgeText(c, false),
                      toastHint: resolveChargedCommentToastText(c),
                      badgeId: 'dyntab_comment_charged_badge_' + c.rpid
                    })
                  }
                  FoldableCommentText({
                    content: c.content,
                    fontSizeVal: Tokens.fsBody,
                    fontColorVal: this.pal.fg,
                    lineHeightVal: 20,
                    enableLinks: true,
                    jumpLinks: c.jumpLinks ?? [],
                    copyable: shouldEnableCommentTextSelection(this.commentCopyMode),
                    expanded: this.isDynTabCommentExpanded(c.rpid),
                    sceneKey: 'dyntab_main',
                    toggleId: 'dyntab_comment_fold_btn_' + c.rpid,
                    copyTapGuard: this.quickCommentCopyTapGuard,
                    onToggleExpanded: () => {
                      this.toggleDynTabCommentExpanded(c.rpid);
                    },
                    onSelectionActiveChange: (active: boolean) => {
                      markCommentTextSelectionChange(this.quickCommentCopyTapGuard, active, Date.now());
                    },
                    onCopyText: (_copied: string) => {
                      markCommentTextCopied(this.quickCommentCopyTapGuard, Date.now());
                    },
                    onLinkClick: (link: CommentJumpLink) => {
                      void BiliLinkNavigator.open({
                        stack: this.stack,
                        rawUrl: link.url !== '' ? link.url : link.key,
                        titleHint: link.title,
                        linkKind: link.kind,
                        picUrls: link.picUrls,
                        picRid: link.picRid,
                        onBeforeNavigate: () => {
                          this.commentSheetOpen = false;
                        }
                      });
                    }
                  })
                  if (c.images !== undefined && c.images.length > 0) {
                    CommentImageStrip({
                      images: c.images,
                      thumbSize: 72,
                      keyPrefix: 'dtab_ci_' + c.rpid
                    })
                  }
                  if ((c.mid > 0 && c.mid !== BiliHttp.cookieMid()) ||
                    BiliVideoApi.canDeleteComment(c, this.commentTarget !== null ? this.commentTarget.authorMid : 0)) {
                    Row({ space: 6 }) {
                      Blank()
                      if (c.mid > 0 && c.mid !== BiliHttp.cookieMid()) {
                        Row({ space: 2 }) {
                          SymbolGlyph($r('sys.symbol.nosign'))
                            .fontSize(12)
                            .fontColor([this.pal.dim2])
                          Text('拉黑')
                            .fontSize(11)
                            .fontColor(this.pal.dim2)
                        }
                        .id('dyntab_comment_block_btn_' + c.rpid)
                        .padding({ top: 3, bottom: 2, left: 6, right: 2 })
                        .alignItems(VerticalAlign.Center)
                        .onClick(() => {
                          Haptics.tap();
                          this.blockDynTabAiCommentUser(c, true);
                        })
                      }
                      if (BiliVideoApi.canDeleteComment(c, this.commentTarget !== null ? this.commentTarget.authorMid : 0)) {
                        Row({ space: 2 }) {
                          SymbolGlyph($r('sys.symbol.trash'))
                            .fontSize(12)
                            .fontColor([this.pal.dim2])
                          Text('删除')
                            .fontSize(11)
                            .fontColor(this.pal.dim2)
                        }
                        .padding({ top: 3, bottom: 2, left: 6, right: 2 })
                        .alignItems(VerticalAlign.Center)
                        .onClick(() => {
                          Haptics.tap();
                          AppCtx.confirm('删除评论', '确定要删除这条评论吗？删除后无法恢复。', '删除', () => {
                            const oid: string = c.oid !== '' ? c.oid : (this.commentTarget !== null ? this.commentTarget.commentOid : '');
                            const ctype: number = c.type > 0 ? c.type : (this.commentTarget !== null ? this.commentTarget.commentType : 17);
                            void BiliVideoApi.deleteComment(oid, ctype, c.rpid).then((ok: boolean) => {
                              if (ok) {
                                this.comments = this.comments.filter((it: CommentItem) => it.rpid !== c.rpid);
                                Haptics.success();
                                Toast.ok('已删除评论');
                              } else {
                                Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '删除评论失败');
                              }
                            });
                          }, true);
                        })
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .alignItems(VerticalAlign.Top)
              .padding({
                left: this.commentSheetBox().padH,
                right: this.commentSheetBox().padH,
                top: this.commentSheetBox().padTop,
                bottom: this.commentSheetBox().padBottom
              })
              .border(this.commentSheetBox().showBottomDivider
                ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
                : { width: 0, color: Color.Transparent })
              .onTouch((ev: TouchEvent) => {
                if (ev.type === TouchType.Down) {
                  markCommentCardTouchDown(this.quickCommentCopyTapGuard);
                } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
                  markCommentCardTouchFinish(this.quickCommentCopyTapGuard, Date.now());
                }
              })
              .onGestureRecognizerJudgeBegin((_ev: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult => {
                if (!current.isBuiltIn() && current.getType() === GestureControl.GestureType.LONG_PRESS_GESTURE) {
                  return shouldEnableWholeCommentLongPress(this.commentCopyMode)
                    ? GestureJudgeResult.CONTINUE
                    : GestureJudgeResult.REJECT;
                }
                return GestureJudgeResult.CONTINUE;
              })
              .parallelGesture(
                LongPressGesture({ repeat: false, duration: COMMENT_LONG_PRESS_DURATION_MS })
                  .onAction(() => {
                    if (!shouldEnableWholeCommentLongPress(this.commentCopyMode)) {
                      return;
                    }
                    markCommentLongPressStart(this.quickCommentCopyTapGuard, Date.now());
                    if (Format.copyText(c.content)) {
                      Haptics.success();
                      Toast.ok(resolveCommentCopyToastText('main'));
                    }
                  })
                  .onActionCancel(() => {
                    markCommentLongPressEnd(this.quickCommentCopyTapGuard, Date.now());
                  })
              )
              }
            }
          }, (c: CommentItem) => c.rpid + '_' + (this.isDynTabCommentExpanded(c.rpid) ? 'e' : 'c') + '_' + (this.isDynTabUpComment(c) ? 'u' : '') + (c.upLiked === true ? 'l' : '') + buildChargedCommentStateSig(c) + '_' + (this.isAiFolded(c) ? ('af' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0) + (c.aiBotReason ?? '')) : 'an'))
        }
        .cachedCount(6)
        .layoutWeight(1)
        .width('100%')
        .scrollBar(BarState.Off)
        .onWillScroll((_scrollOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): ScrollResult | void => {
          if (shouldBlockSelectableTextMouseScroll(scrollSource)) {
            return { offsetRemain: 0 };
          }
          return undefined;
        })
      }

      Column({ space: 6 }) {
        CommentPicStrip({
          pics: this.commentPics,
          uploading: this.commentUploading,
          onRemove: (idx: number) => {
            const next: UploadedDynPic[] = this.commentPics.slice();
            next.splice(idx, 1);
            this.commentPics = next;
          },
          onAddMore: () => {
            void this.pickDynCommentPics();
          }
        })
        Row({ space: 8 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.picture_on_square'))
              .fontSize(17)
              .fontColor([(this.commentPics.length > 0 || this.commentUploading) ? this.pal.accent : this.pal.dim])
          }
          .width(36)
          .height(36)
          .borderRadius(18)
          .backgroundColor(this.commentPics.length > 0 ? this.pal.accentSoft : this.dynCommentFieldSpec().bgColor)
          .border(this.commentPics.length > 0 ? { width: 0, color: Color.Transparent } : this.dynCommentFieldBorder())
          .onClick(() => {
            Haptics.tap();
            void this.pickDynCommentPics();
          })

          TextArea({ text: this.commentDraft, placeholder: '发一条友善的评论...' })
            .layoutWeight(1)
            .constraintSize({ minHeight: 38, maxHeight: 108 })
            .fontSize(Tokens.fsBody)
            .fontColor(this.pal.fg)
            .placeholderColor(this.pal.dim2)
            .placeholderFont({ size: Tokens.fsBody })
            .backgroundColor(this.dynCommentFieldSpec().bgColor)
            .border(this.dynCommentFieldBorder())
            .borderRadius(19)
            .padding({ left: 14, right: 14, top: 9, bottom: 9 })
            .enterKeyType(this.commentEnterToSend ? EnterKeyType.Send : EnterKeyType.NEW_LINE)
            .onChange((v: string) => {
              this.commentDraft = v;
            })
            .onSubmit((enterKey: EnterKeyType) => {
              if (this.commentEnterToSend && enterKey !== EnterKeyType.NEW_LINE) {
                this.submitDynComment();
              }
            })

          CommentSendGlassButton({
            hasContent: this.commentDraft.trim() !== '' || this.commentPics.length > 0,
            padH: 14,
            padV: 9,
            onSend: () => {
              this.submitDynComment();
            }
          })
            .id('dyn_tab_cmt_send_btn')
        }
        .width('100%')
        .alignItems(VerticalAlign.Bottom)
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: 6, bottom: 16 })
    }
    .width('100%')
    .height('100%')
  }

  private openAuthorSpace(item: DynamicFeedItem): void {
    if (this.isSwipeClickBlocked()) {
      return;
    }
    if (item.isPgcAuthor === true && ((item.pgcEpId ?? 0) > 0 || (item.pgcSeasonId ?? 0) > 0)) {
      HeroTransition.clearPendingPlayerSource();
      Haptics.tap();
      this.openBangumiCard(
        item.pgcSeasonId ?? 0,
        item.pgcEpId ?? 0,
        (item.pgcTitle !== undefined && item.pgcTitle !== '') ? item.pgcTitle : item.authorName,
        (item.pgcCover !== undefined && item.pgcCover !== '') ? item.pgcCover : item.authorFace,
        item.pgcBadge ?? '追剧',
        item.authorName,
        item.authorFace
      );
      return;
    }
    if (item.authorMid > 0) {
      Haptics.tap();
      const p: UpSpaceRouteParam = { mid: item.authorMid, name: item.authorName, face: item.authorFace };
      this.stack.pushPathByName('up_space', p);
    }
  }

  private slotColLen(slotId: number, colIdx: number): number {
    const buckets: DynBucketEntry[][] = this.slotBucketsOf(slotId);
    return buckets.length > colIdx ? buckets[colIdx].length : 0;
  }

  private upBarHighlightAnim(): AnimateParam {
    if (this.activeDynSwipeMode() === DYN_SWIPE_FOLLOW) {
      return Motion.fadeOpts(150, this.animationSpeed);
    }
    return Motion.flagshipSnappy(0, this.animationSpeed);
  }

  @Builder
  slotMasonryColumn(slotId: number, colIdx: number) {
    Column({ space: this.dynBoxLayout().rowGap }) {
      if (this.resolveSlotColumnWindow(slotId, colIdx, this.slotColLen(slotId, colIdx)).topSpacerVp > 0) {
        Blank()
          .height(this.resolveSlotColumnWindow(slotId, colIdx, this.slotColLen(slotId, colIdx)).topSpacerVp)
      }
      ForEach(
        this.visibleSlotColumnEntries(slotId, colIdx),
        (entry: DynBucketEntry) => {
          Column() {
            DynamicFeedCard({
              itemId: entry.item.id,
              seedItem: entry.item,
              lookupItem: this.slotCardCbs(slotId).lookupItem,
              lookupIndex: this.slotCardCbs(slotId).lookupIndex,
              onOpenDetail: this.slotCardCbs(slotId).onOpenDetail,
              onOpenAuthor: this.slotCardCbs(slotId).onOpenAuthor,
              onOpenVideo: this.slotCardCbs(slotId).onOpenVideo,
              onOpenBangumi: this.slotCardCbs(slotId).onOpenBangumi,
              onOpenLive: this.slotCardCbs(slotId).onOpenLive,
              onOpenImage: this.slotCardCbs(slotId).onOpenImage,
              onOpenLink: this.slotCardCbs(slotId).onOpenLink,
              onToggleLike: this.slotCardCbs(slotId).onToggleLike,
              onOpenRepost: this.slotCardCbs(slotId).onOpenRepost,
              onDelete: this.slotCardCbs(slotId).onDelete,
              isSwipeClickBlocked: this.slotCardCbs(slotId).isSwipeClickBlocked
            })
          }
          .width('100%')
          .onSizeChange((_o: SizeOptions, n: SizeOptions) => {
            const h: number = Number(n.height);
            if (Number.isFinite(h) && h > 20) {
              this.measuredCardH.set(this.cardMeasureKey(entry.item.id), h);
            }
          })
        },
        (entry: DynBucketEntry) => entry.item.id
      )
      if (this.resolveSlotColumnWindow(slotId, colIdx, this.slotColLen(slotId, colIdx)).bottomSpacerVp > 0) {
        Blank()
          .height(this.resolveSlotColumnWindow(slotId, colIdx, this.slotColLen(slotId, colIdx)).bottomSpacerVp)
      }
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
  }

  private commentSheetBox(): SubReplySheetBoxLayout {
    return resolveSubReplySheetBoxLayout(
      this.playerInfoBoxStyle,
      normalizeCommentCardSpacing(this.commentCardSpacing),
      16,
      10,
      4,
      4,
      34,
      34,
      6
    );
  }

  private liveBannerUpForSlot(slotId: number): DynamicUpItem | null {
    const upIdx: number = this.slotUpIdx(slotId);
    if (upIdx <= 0 || (upIdx - 1) >= this.upList.length) {
      return null;
    }
    const up: DynamicUpItem = this.upList[upIdx - 1];
    if (up.isLive === true && (up.roomId ?? 0) > 0) {
      return up;
    }
    return null;
  }

  private liveBannerTitleForSlot(slotId: number): string {
    const up: DynamicUpItem | null = this.liveBannerUpForSlot(slotId);
    if (up === null) {
      return '';
    }
    return (up.liveTitle ?? '') !== '' ? (up.liveTitle ?? '') : (up.uname + ' 的直播间');
  }

  @Builder
  upLiveBannerFor(slotId: number) {
    if (this.liveBannerUpForSlot(slotId) !== null) {
      Row({ space: 8 }) {
        Row()
          .width(7)
          .height(7)
          .borderRadius(3.5)
          .backgroundColor(this.pal.accent)
        Text('正在直播')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.accent)
        Text(this.liveBannerTitleForSlot(slotId))
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text('进入 >')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accent)
      }
      .width('100%')
      .padding(this.dynBoxLayout().liveBannerFlat
        ? { left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 9, bottom: 9 }
        : { left: 12, right: 12, top: 9, bottom: 9 })
      .borderRadius(this.dynBoxLayout().liveBannerFlat ? 0 : (this.dynBoxLayout().continuous ? 6 : Tokens.rMd))
      .backgroundColor(this.dynBoxLayout().liveBannerFlat
        ? (!this.themeDark ? this.pal.surface : Color.Transparent)
        : (this.dynBoxLayout().continuous ? this.pal.surface : Mat.cardBg(this.hdsOn, this.pal)))
      .border(this.dynBoxLayout().liveBannerFlat
        ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
        : (this.dynBoxLayout().continuous ? { width: 0.5, color: this.pal.lineSoft } : Mat.cardBorder(this.hdsOn, this.pal)))
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
      .onClick(() => {
        if (!this.isSlotActive(slotId) || this.isSwipeClickBlocked()) {
          return;
        }
        const up: DynamicUpItem | null = this.liveBannerUpForSlot(slotId);
        if (up === null) {
          return;
        }
        const rid: number = up.roomId ?? 0;
        const ltitle: string = up.liveTitle ?? '';
        HeroTransition.clearPendingPlayerSource();
        this.openLiveRoom(rid, ltitle, up.face, up.uname, up.mid, up.face);
      })
    }
  }

  @Builder
  liveUpsStripView(slotId: number) {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Row()
          .width(7)
          .height(7)
          .borderRadius(3.5)
          .backgroundColor(this.pal.accent)
        Text('正在直播 (' + this.liveUps.length + ')')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
        Blank()
        Text('全部关注直播 >')
          .fontSize(11.5)
          .fontColor(this.pal.accent)
          .onClick(() => {
            if (!this.isSlotActive(slotId) || this.isSwipeClickBlocked()) {
              return;
            }
            Haptics.tap();
            if (!isHomeTabEnabled(PrefsStore.settings().homeTabs, HOME_TAB_LIVE)) {
              Toast.info('首页已隐藏「直播」频道，可在「首页与推荐 → 首页顶部频道标签」中恢复');
              return;
            }
            AppStorage.setOrCreate('homeLiveAreaId', -1);
            AppStorage.setOrCreate('homeActiveTab', 'live');
            this.shellTab = 0;
          })
      }
      .width('100%')
      .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })

      Scroll() {
        Row({ space: 10 }) {
          ForEach(this.isSlotActive(slotId) ? this.liveUps : this.liveUps.slice(0, 6), (lu: DynamicLiveUpItem) => {
            Row({ space: 9 }) {
              Stack({ alignContent: Alignment.Bottom }) {
                Image(lu.face)
                  .width(42)
                  .height(42)
                  .borderRadius(21)
                  .objectFit(ImageFit.Cover)
                  .autoResize(true)
                  .sourceSize(resolveDynamicMediaSourceSize('avatar_strip'))
                  .backgroundColor(this.pal.surface2)
                  .border({ width: 2, color: this.pal.accent })
                Text('直播')
                  .fontSize(8.5)
                  .maxFontScale(1.15)
                  .maxLines(1)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accent)
                  .offset({ y: 3 })
              }
              .width(42)
              .height(46)

              Column({ space: 2 }) {
                Text(this.upRemarkRev >= 0 ? PrefsStore.formatUpName(lu.mid, lu.uname) : lu.uname)
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.pal.fg)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                if (lu.title !== '') {
                  Text(lu.title)
                    .fontSize(11)
                    .fontColor(this.pal.dim)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
              }
              .alignItems(HorizontalAlign.Start)
              .constraintSize({ maxWidth: 132 })
            }
            .padding({ left: 10, right: 12, top: 7, bottom: 7 })
            .borderRadius(this.dynBoxLayout().liveStripCardRadius)
            .backgroundColor(this.dynBoxLayout().continuous ? this.pal.surface2 : Mat.cardBg(this.hdsOn, this.pal))
            .border(this.dynBoxLayout().continuous ? { width: 0.5, color: this.pal.lineSoft } : Mat.cardBorder(this.hdsOn, this.pal))
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .onClick(() => {
              if (!this.isSlotActive(slotId) || this.isSwipeClickBlocked()) {
                return;
              }
              HeroTransition.clearPendingPlayerSource();
              this.openLiveRoom(lu.roomId, lu.title, lu.cover, lu.uname, lu.mid, lu.face);
            })
          }, (lu: DynamicLiveUpItem) => 'dlive_' + lu.roomId)
        }
        .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 2, bottom: 2 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .align(Alignment.Start)
      .scrollBar(BarState.Off)
      .width('100%')
      .onTouch((ev: TouchEvent) => {
        if (this.isSlotActive(slotId)) {
          this.markHorizBarTouch(ev);
        }
      })
    }
    .width('100%')
  }

  @Builder
  followNeighborSkeletonCard() {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        Row()
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor(this.pal.surface2)
        Column({ space: 6 }) {
          Row()
            .width('42%')
            .height(12)
            .borderRadius(6)
            .backgroundColor(this.pal.surface2)
          Row()
            .width('26%')
            .height(9)
            .borderRadius(4.5)
            .backgroundColor(this.pal.surface2)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row()
        .width('92%')
        .height(12)
        .borderRadius(6)
        .backgroundColor(this.pal.surface2)
      Row()
        .width('68%')
        .height(12)
        .borderRadius(6)
        .backgroundColor(this.pal.surface2)
      Row()
        .width('100%')
        .aspectRatio(1.77)
        .borderRadius(this.dynBoxLayout().continuous ? this.dynBoxLayout().mediaRadius : Tokens.rMd)
        .backgroundColor(this.pal.surface2)
    }
    .width('100%')
    .padding(this.dynBoxLayout().continuous && !this.dynBoxLayout().showCardChrome ? resolvePagePad(this.winWidthVp) : 12)
    .borderRadius(this.dynBoxLayout().continuous ? this.dynBoxLayout().cardRadius : Tokens.rLg)
    .backgroundColor(this.dynBoxLayout().continuous
      ? (this.dynBoxLayout().showCardChrome ? this.pal.surface : (!this.themeDark ? this.pal.surface : Color.Transparent))
      : Mat.cardBg(this.hdsOn, this.pal))
    .border(this.dynBoxLayout().continuous
      ? (this.dynBoxLayout().showCardChrome
        ? { width: 0.5, color: this.pal.lineSoft }
        : { width: { bottom: 0.5 }, color: this.pal.lineSoft })
      : Mat.cardBorder(this.hdsOn, this.pal))
  }

  @Builder
  followNeighborSkeleton(slotId: number) {
    Column({ space: 10 }) {
      Row({ space: 10 }) {
        if (this.slotUpIdx(slotId) === 0) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.wand_and_stars'))
              .fontSize(16)
              .fontColor([this.pal.accent])
          }
          .width(34)
          .height(34)
          .borderRadius(17)
          .backgroundColor(this.pal.accentSoft)
        } else if (this.slotUpIdx(slotId) > 0 && (this.slotUpIdx(slotId) - 1) < this.upList.length) {
          Image(this.upList[this.slotUpIdx(slotId) - 1].face)
            .width(34)
            .height(34)
            .borderRadius(17)
            .objectFit(ImageFit.Cover)
            .autoResize(true)
            .sourceSize(resolveDynamicMediaSourceSize('avatar_strip'))
            .backgroundColor(this.pal.surface2)
        }

        Column({ space: 2 }) {
          Text(this.slotUpIdx(slotId) === 0
            ? '全部动态'
            : ((this.slotUpIdx(slotId) > 0 && (this.slotUpIdx(slotId) - 1) < this.upList.length)
              ? (this.upRemarkRev >= 0
                ? PrefsStore.formatUpName(
                  this.upList[this.slotUpIdx(slotId) - 1].mid,
                  this.upList[this.slotUpIdx(slotId) - 1].uname
                )
                : this.upList[this.slotUpIdx(slotId) - 1].uname)
              : '动态'))
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text('正在加载动态...')
            .fontSize(11)
            .fontColor(this.pal.dim2)
            .maxLines(1)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        LoadingProgress()
          .width(18)
          .height(18)
          .color(this.pal.accent)
      }
      .width('100%')
      .padding({
        left: this.dynBoxLayout().continuous && !this.dynBoxLayout().showCardChrome ? resolvePagePad(this.winWidthVp) : 12,
        right: this.dynBoxLayout().continuous && !this.dynBoxLayout().showCardChrome ? resolvePagePad(this.winWidthVp) : 12,
        top: 10,
        bottom: 10
      })
      .borderRadius(this.dynBoxLayout().continuous ? this.dynBoxLayout().cardRadius : Tokens.rLg)
      .backgroundColor(this.dynBoxLayout().continuous
        ? (this.dynBoxLayout().showCardChrome ? this.pal.surface : (!this.themeDark ? this.pal.surface : Color.Transparent))
        : Mat.cardBg(this.hdsOn, this.pal))
      .border(this.dynBoxLayout().continuous
        ? (this.dynBoxLayout().showCardChrome
          ? { width: 0.5, color: this.pal.lineSoft }
          : { width: { bottom: 0.5 }, color: this.pal.lineSoft })
        : Mat.cardBorder(this.hdsOn, this.pal))
      .alignItems(VerticalAlign.Center)
      .onClick(() => {
        if (!this.isSlotActive(slotId) || this.isSwipeClickBlocked()) {
          return;
        }
        void this.loadFeed(true);
      })

      if (this.resolvedCols >= 2) {
        Row({ space: this.dynBoxLayout().colGap }) {
          Column({ space: 10 }) {
            this.followNeighborSkeletonCard()
          }
          .layoutWeight(1)
          Column({ space: 10 }) {
            this.followNeighborSkeletonCard()
          }
          .layoutWeight(1)
          if (this.resolvedCols >= 3) {
            Column({ space: 10 }) {
              this.followNeighborSkeletonCard()
            }
            .layoutWeight(1)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Top)
      } else {
        this.followNeighborSkeletonCard()
        this.followNeighborSkeletonCard()
      }
    }
    .width('100%')
    .constraintSize(
      this.layoutMode === 'large' && DynamicLayoutCalc.largeReadingMaxWidth(this.winWidthVp) > 0
        ? { maxWidth: DynamicLayoutCalc.largeReadingMaxWidth(this.winWidthVp) }
        : {}
    )
  }

  /** 双槽 ping-pong 动态内容面板：卡片跟手切换时直接原地晋升，杜绝重建 DynamicFeedCard 与图片闪烁 */
  @Builder
  feedSlotPane(slotId: number) {
    if (this.isSlotMounted(slotId)) {
      Column() {
        ForEach([this.slotPaneKeyOf(slotId)], (paneKey: string) => {
          Column({ space: 10 }) {
            // 正在直播横滑栏随「全部」动态页一同平移，消除切到单个 UP 时的纵向跳变
            if (this.dynShowUpBar && this.slotUpIdx(slotId) === 0 && this.liveUps.length > 0) {
              this.liveUpsStripView(slotId)
            }

            Column({ space: this.dynBoxLayout().continuous && !this.dynBoxLayout().showCardChrome ? 0 : 10 }) {
              this.upLiveBannerFor(slotId)

              if (this.slotViewPhase(slotId) === 'skeleton') {
                this.followNeighborSkeleton(slotId)
              } else if (this.slotViewPhase(slotId) === 'spinner') {
                Column({ space: 10 }) {
                  LoadingProgress().width(30).height(30).color(this.pal.accent)
                  Text('正在加载动态...').fontSize(Tokens.fsCaption).fontColor(this.pal.dim2)
                }
                .width('100%')
                .padding({ top: 80, bottom: 80 })
                .alignItems(HorizontalAlign.Center)
              } else if (this.slotViewPhase(slotId) === 'empty') {
                EmptyStateView({
                  symbol: $r('sys.symbol.bolt'),
                  title: this.slotMid(slotId) > 0 ? '该 UP 主暂时没有动态' : '暂时没有动态',
                  desc: this.slotError(slotId),
                  actionLabel: '重新加载',
                  onAction: () => {
                    if (!this.isSlotActive(slotId) || this.isSwipeClickBlocked()) {
                      return;
                    }
                    void this.loadFeed(true);
                  }
                })
              } else {
                Column() {
                  Row({ space: this.dynBoxLayout().colGap }) {
                    this.slotMasonryColumn(slotId, 0)
                    if (this.resolvedCols >= 2) {
                      this.slotMasonryColumn(slotId, 1)
                    }
                    if (this.resolvedCols >= 3) {
                      this.slotMasonryColumn(slotId, 2)
                    }
                    if (this.resolvedCols >= 4) {
                      this.slotMasonryColumn(slotId, 3)
                    }
                    if (this.resolvedCols >= 5) {
                      this.slotMasonryColumn(slotId, 4)
                    }
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Top)
                }
                .width('100%')
                .constraintSize(
                  this.layoutMode === 'large' && DynamicLayoutCalc.largeReadingMaxWidth(this.winWidthVp) > 0
                    ? { maxWidth: DynamicLayoutCalc.largeReadingMaxWidth(this.winWidthVp) }
                    : {}
                )

                if (this.slotHasMore(slotId)) {
                  Row({ space: 8 }) {
                    if (this.isSlotActive(slotId) && this.loadingMore) {
                      LoadingProgress().width(18).height(18).color(this.pal.accent)
                      Text('正在加载更多...').fontSize(Tokens.fsCaption).fontColor(this.pal.dim2)
                    } else {
                      Text('加载更多动态')
                        .fontSize(Tokens.fsCaption)
                        .fontColor(this.pal.dim2)
                        .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.pal.surface2)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                        .onClick(() => {
                          if (!this.isSlotActive(slotId) || this.isSwipeClickBlocked()) {
                            return;
                          }
                          Haptics.tap();
                          void this.loadFeed(false);
                        })
                    }
                  }
                  .width('100%')
                  .justifyContent(FlexAlign.Center)
                  .padding({ top: this.dynBoxLayout().continuous ? 12 : 6, bottom: this.dynBoxLayout().continuous ? 6 : 0 })
                }
              }
            }
            .width('100%')
            .alignItems(HorizontalAlign.Center)
            .padding({ left: this.dynBoxLayout().outerPadH, right: this.dynBoxLayout().outerPadH })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
          .translate({ x: paneKey === this.slotPaneKeyOf(slotId) ? 0 : this.exitingDragX })
          .opacity(this.isSlotActive(slotId) && paneKey === this.slotPaneKeyOf(slotId) ? this.dragPaneOpacity() : 1)
          .transition(this.paneSlideTransitionOn && this.isSlotActive(slotId)
            ? Motion.horizontalSlide(this.slideForward, this.motionMode, this.animationSpeed)
            : TransitionEffect.IDENTITY)
        }, (k: string) => k)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .translate({ x: this.slotXOf(slotId), y: this.slotYOf(slotId) })
      .hitTestBehavior(this.isSlotActive(slotId) ? HitTestMode.Default : HitTestMode.None)
    }
  }

  @Builder
  swipePreviewTabBar() {
    Row() {
      Row({ space: 8 }) {
        if (this.dragDirection < 0) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(13)
            .fontColor([this.dragArmed
              ? this.pal.accent
              : Mat.floatingSubIcon(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode)])
        }

        if (this.targetIndexForDragDir(this.dragDirection) === 0) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.wand_and_stars'))
              .fontSize(14)
              .fontColor([this.dragArmed ? this.pal.accentInk : this.pal.accent])
          }
          .width(30)
          .height(30)
          .borderRadius(15)
          .backgroundColor(this.dragArmed
            ? this.pal.accent
            : this.pal.accentSoft)

          Column({ space: 1 }) {
            Text('全部动态')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Bold)
              .fontColor(Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode))
              .maxLines(1)
            Text(this.dragArmed ? '松手切换' : '继续右滑')
              .fontSize(10)
              .fontColor(this.dragArmed
                ? this.pal.accent
                : Mat.floatingSubFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode))
              .maxLines(1)
          }
          .alignItems(HorizontalAlign.Start)
        } else if (this.targetIndexForDragDir(this.dragDirection) > 0 &&
          (this.targetIndexForDragDir(this.dragDirection) - 1) < this.upList.length) {
          Image(this.upList[this.targetIndexForDragDir(this.dragDirection) - 1].face)
            .width(30)
            .height(30)
            .borderRadius(15)
            .objectFit(ImageFit.Cover)
            .backgroundColor(this.pal.surface2)
            .border({
              width: this.dragArmed ? 1.5 : 1,
              color: this.dragArmed
                ? this.pal.accent
                : this.pal.lineSoft
            })

          Column({ space: 1 }) {
            Text(this.upRemarkRev >= 0
              ? PrefsStore.formatUpName(
                this.upList[this.targetIndexForDragDir(this.dragDirection) - 1].mid,
                this.upList[this.targetIndexForDragDir(this.dragDirection) - 1].uname
              )
              : this.upList[this.targetIndexForDragDir(this.dragDirection) - 1].uname)
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Bold)
              .fontColor(Mat.floatingFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: 124 })
            Text(this.dragArmed ? '松手切换' : (this.dragDirection > 0 ? '下一位 UP' : '上一位 UP'))
              .fontSize(10)
              .fontColor(this.dragArmed
                ? this.pal.accent
                : Mat.floatingSubFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode))
              .maxLines(1)
          }
          .alignItems(HorizontalAlign.Start)
        } else {
          Text(this.dragDirection < 0
            ? '已在全部动态'
            : ((this.upHasMore || this.loadingMoreUps) ? '正在加载更多 UP...' : '已是最后一位 UP'))
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Medium)
            .fontColor(Mat.floatingSubFg(this.hdsOn, true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode))
            .maxLines(1)
        }

        if (this.dragDirection > 0) {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(13)
            .fontColor([this.dragArmed
              ? this.pal.accent
              : Mat.floatingSubIcon(this.isSheetGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode)])
        }
      }
      .padding({ left: 10, right: 12, top: 8, bottom: 8 })
      .borderRadius(Tokens.rPill)
      .backgroundColor(Mat.floatingBg(this.isSheetGlassOn(), true, this.themeDark, this.materialQuality))
      .backgroundEffect(Mat.floatingEffect(this.isSheetGlassOn(), true, true, this.themeDark, this.materialQuality, this.glassStrength))
      .border(this.dragArmed
        ? { width: 1.5, color: this.pal.accent }
        : Mat.floatingBorder(this.isSheetGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
      .shadow(Mat.floatingShadow(this.isSheetGlassOn(), true, this.themeDark, this.materialQuality))
      .systemMaterial(Mat.capsule(this.isSheetGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength, false, undefined, this.floatingGlassInvertMode))
      .alignItems(VerticalAlign.Center)
      .scale({
        x: this.dragArmed ? 1.03 : (0.94 + Math.min(0.06, Math.abs(this.dragOffsetX) / 900)),
        y: this.dragArmed ? 1.03 : (0.94 + Math.min(0.06, Math.abs(this.dragOffsetX) / 900))
      })
      .opacity(Math.min(1, Math.max(0.2, (Math.abs(this.dragOffsetX) - 10) / 30)))
      .hitTestBehavior(HitTestMode.None)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 14, right: 14 })
    .justifyContent(this.dragDirection > 0 ? FlexAlign.End : FlexAlign.Start)
    .alignItems(VerticalAlign.Center)
    .clip(false)
    .backgroundColor(Color.Transparent)
    .hitTestBehavior(HitTestMode.None)
  }

  /** 跟手左右滑屏时的边缘液态玻璃目标预览浮标（横向 Tabs BarPosition.End 作用域激活 API 26 原生 ImmersiveMaterial） */
  @Builder
  swipePreviewOverlay() {
    if (this.activeDynSwipeMode() !== DYN_SWIPE_FOLLOW && this.dragActive && this.dragDirection !== 0 && Math.abs(this.dragOffsetX) >= 12 &&
      (this.activeDynSwipeMode() === DYN_SWIPE_DAMPED || this.targetIndexForDragDir(this.dragDirection) < 0)) {
      Tabs({ barPosition: BarPosition.End, barModifier: this.swipePreviewBarModifier }) {
        TabContent() {
          Column()
            .width('100%')
            .height('100%')
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.None)
        }
        .tabBar(this.swipePreviewTabBar())
      }
      .id('dyn_swipe_preview_overlay')
      .vertical(false)
      .scrollable(false)
      .barOverlap(true)
      .barBackgroundColor(Color.Transparent)
      .barBackgroundBlurStyle(BlurStyle.NONE)
      .barWidth('100%')
      .barHeight('100%')
      .divider(null)
      .width('100%')
      .height(72)
      .clip(false)
      .expandSafeArea([], [])
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.None)
    }
  }

  @Builder
  upAvatarBarList() {
    List({ space: 6, scroller: this.upListScroller }) {
      // 索引 0：全部关注动态
      ListItem() {
        Column({ space: 4 }) {
          Stack({ alignContent: Alignment.Center }) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.wand_and_stars'))
                .fontSize(20)
                .fontColor([this.selectedUpIdx === 0
                  ? this.pal.accentInk
                  : this.pal.accent])
            }
            .width(46)
            .height(46)
            .borderRadius(23)
            .backgroundColor(this.selectedUpIdx === 0
              ? this.pal.accent
              : this.pal.accentSoft)
          }
          .width(54)
          .height(54)
          .borderRadius(27)
          .border({
            width: this.selectedUpIdx === 0 ? 2 : 0,
            color: this.pal.accent
          })
          .scale({
            x: this.selectedUpIdx === 0 ? 1.04 : 1,
            y: this.selectedUpIdx === 0 ? 1.04 : 1
          })
          .animation(this.upBarHighlightAnim())

          Text('全部')
            .fontSize(11.5)
            .fontWeight(this.selectedUpIdx === 0 ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(this.selectedUpIdx === 0
              ? this.pal.accent
              : this.pal.dim)
            .maxLines(1)
            .width(60)
            .textAlign(TextAlign.Center)

          Row()
            .width(this.selectedUpIdx === 0 ? 16 : 0)
            .height(3)
            .borderRadius(1.5)
            .backgroundColor(this.pal.accent)
            .animation(this.upBarHighlightAnim())
        }
        .width(64)
        .padding({ top: 3, bottom: 3 })
        .alignItems(HorizontalAlign.Center)
        .opacity(this.selectedUpIdx > 0 ? 0.72 : 1)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .onClick(() => {
          this.selectUpIndex(0);
        })
      }

      // 索引 1..N：关注的 UP 主头像（LazyForEach 按需构建；选中态按稳定 mid 判定，避免 seed -> portal 重排后闭包内旧 index 失配）
      LazyForEach(this.upListDs, (upEntry: DynUpEntry) => {
        ListItem() {
          Column({ space: 4 }) {
            Stack({ alignContent: Alignment.Center }) {
              Stack({ alignContent: Alignment.Center }) {
                Image(upEntry.up.face)
                  .width(46)
                  .height(46)
                  .borderRadius(23)
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(this.pal.surface2)
                  .border({
                    width: this.selectedMid === upEntry.up.mid ? 0 : 1,
                    color: this.pal.lineSoft
                  })
              }
              .width(54)
              .height(54)
              .borderRadius(27)
              .border({
                width: this.selectedMid === upEntry.up.mid ? 2.2 : 0,
                color: this.pal.accent
              })
              .scale({
                x: this.selectedMid === upEntry.up.mid ? 1.04 : 1,
                y: this.selectedMid === upEntry.up.mid ? 1.04 : 1
              })
              .animation(this.upBarHighlightAnim())

              if (upEntry.up.isLive) {
                Row() {
                  Text('直播')
                    .fontSize(8)
                    .maxFontScale(1.15)
                    .maxLines(1)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#FFFFFF')
                    .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.pal.accent)
                    .border({ width: 1.2, color: this.pal.bg })
                }
                .width('100%')
                .height('100%')
                .justifyContent(FlexAlign.Center)
                .alignItems(VerticalAlign.Bottom)
                .hitTestBehavior(HitTestMode.None)
              } else if (upEntry.up.hasUpdate && this.selectedMid !== upEntry.up.mid && this.readUpMids.indexOf(upEntry.up.mid) < 0) {
                Row() {
                  Row()
                    .width(9.5)
                    .height(9.5)
                    .borderRadius(5)
                    .backgroundColor(this.pal.accent)
                    .border({ width: 1.5, color: this.pal.bg })
                }
                .width('100%')
                .height('100%')
                .padding({ top: 3, right: 3 })
                .justifyContent(FlexAlign.End)
                .alignItems(VerticalAlign.Top)
                .hitTestBehavior(HitTestMode.None)
              }
            }
            .width(54)
            .height(54)

            Text(this.upRemarkRev >= 0 ? PrefsStore.formatUpName(upEntry.up.mid, upEntry.up.uname) : upEntry.up.uname)
              .fontSize(11.5)
              .fontWeight(this.selectedMid === upEntry.up.mid ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.selectedMid === upEntry.up.mid
                ? this.pal.accent
                : this.pal.dim)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width(60)
              .textAlign(TextAlign.Center)

            Row()
              .width(this.selectedMid === upEntry.up.mid ? 16 : 0)
              .height(3)
              .borderRadius(1.5)
              .backgroundColor(this.pal.accent)
              .animation(this.upBarHighlightAnim())
          }
          .width(64)
          .padding({ top: 3, bottom: 3 })
          .alignItems(HorizontalAlign.Center)
          .opacity(this.selectedMid > 0 && this.selectedMid !== upEntry.up.mid ? 0.72 : 1)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            this.selectUpByMid(upEntry.up.mid);
          })
        }
      }, (upEntry: DynUpEntry) => String(upEntry.up.mid))

      if (this.loadingMoreUps) {
        ListItem() {
          Stack({ alignContent: Alignment.Center }) {
            LoadingProgress().width(20).height(20).color(this.pal.accent)
          }
          .width(40)
          .height(54)
        }
      }
    }
    .cachedCount(8)
    .listDirection(Axis.Horizontal)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring)
    .contentStartOffset(resolvePagePad(this.winWidthVp))
    .contentEndOffset(this.upBarEndOffsetVp())
    .alignListItem(ListItemAlign.Center)
    .width('100%')
    .height(Math.round(94 + Math.max(0, Math.min(1.75, this.effectiveFontScale) - 1.0) * 20))
    .border(this.dynBoxLayout().continuous && this.dynBoxLayout().usesSurfaceBg
      ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
      : { width: 0, color: Color.Transparent })
    .onTouch((ev: TouchEvent) => {
      this.markHorizBarTouch(ev);
    })
    .onReachEnd(() => {
      void this.loadMoreUps();
    })
  }

  private isSheetGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassSheetOn);
  }

  private dynCommentFieldSpec(): CommentComposerFieldSpec {
    const active: boolean = resolveCommentSendGlassActive(
      this.hdsOn,
      this.materialQuality,
      this.glassCommentOn,
      this.commentSendImmersive
    );
    return resolveCommentComposerFieldSpec(active, this.themeDark, this.glassStrength, this.pal.surface2);
  }

  private dynCommentFieldBorder(): BorderOptions {
    const spec: CommentComposerFieldSpec = this.dynCommentFieldSpec();
    return { width: spec.borderWidth, color: spec.borderColor };
  }

  private buildSheetOpts(height: SheetSize | Length, onDisappear: () => void, isCommentSheet: boolean = false): SheetOptions {
    const _dark: boolean = this.themeDark;
    const _qual: string = this.materialQuality;
    const _sheet: boolean = isCommentSheet ? this.glassCommentOn : this.glassSheetOn;
    if (_dark && _qual === '__unused__' && !_sheet) {
      return {};
    }
    const opts: SheetOptions = Mat.sheetOpts(
      this.hdsOn,
      height,
      onDisappear,
      false,
      true,
      false,
      this.glassStrength,
      this.pal,
      isCommentSheet ? GLASS_REGION_COMMENT : GLASS_REGION_SHEET
    );
    if (isCommentSheet) {
      const sheetChrome: SubReplySheetChromePolicy = resolveSubReplySheetChrome(this.playerInfoBoxStyle, false, false);
      if (sheetChrome.overrideRadius) {
        opts.radius = { topLeft: sheetChrome.topRadiusVp, topRight: sheetChrome.topRadiusVp, bottomLeft: 0, bottomRight: 0 };
      }
    }
    return opts;
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      if (!this.loggedIn) {
        Column() {
          Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false) + 12)
          EmptyStateView({
            symbol: $r('sys.symbol.bolt_fill'),
            title: '登录后查看动态',
            desc: '',
            actionLabel: '去登录',
            onAction: () => {
              this.stack.pushPathByName('login', null);
            }
          })
        }
        .width('100%')
        .height('100%')
      } else if (this.isNativeSwiperMode()) {
        Column() {
          if (this.dynShowUpBar && this.upList.length > 0) {
            Column() {
              Blank()
                .height((this.topBarAutoHide && this.topBarHidden)
                  ? (this.topInset + 4)
                  : FloatingBarSpec.contentTopPad(this.topInset, false))
                .animation(Motion.fadeOpts(180, this.animationSpeed))
              this.upAvatarBarList()
            }
            .width('100%')
            .backgroundColor(this.dynPageBg())
            .border({
              width: {
                bottom: (this.scrolled && !(this.dynBoxLayout().continuous && this.dynBoxLayout().usesSurfaceBg)) ? 0.5 : 0
              },
              color: this.pal.lineSoft
            })
          }

          Swiper(this.upSwiperCtrl) {
            LazyForEach(this.upSwiperDs, (pageEntry: DynSwiperPageEntry) => {
              DynamicUpFeedPane({
                upMid: pageEntry.mid,
                upName: pageEntry.uname,
                upFace: pageEntry.face,
                isLive: pageEntry.isLive,
                liveRoomId: pageEntry.roomId,
                liveTitle: pageEntry.liveTitle,
                sharedFeedCache: this.feedCache,
                sharedPrefetchInFlight: this.prefetchInFlight,
                sharedMeasuredCardH: this.measuredCardH,
                sharedPaneBridges: this.swiperPaneBridges,
                callbacks: this.swiperHostCallbacks
              })
            }, (pageEntry: DynSwiperPageEntry) => pageEntry.key)
          }
          .id('dyn_up_swiper')
          .index(this.upSwiperInitIdx)
          .loop(false)
          .indicator(false)
          .cachedCount(1)
          .effectMode(EdgeEffect.Spring)
          .duration(Motion.swiperDuration(330, this.animationSpeed))
          .curve(Motion.swiperSpringFor(this.animationSpeed, this.motionMode))
          .onGestureRecognizerJudgeBegin((event: BaseGestureEvent, current: GestureRecognizer) => {
            if (current.isBuiltIn() && current.getType() === GestureControl.GestureType.PAN_GESTURE) {
              if (this.upList.length === 0) {
                return GestureJudgeResult.REJECT;
              }
              const nowTs: number = Date.now();
              if (this.horizBarTouchActive && (nowTs - this.lastHorizBarTouchAt) > 900) {
                this.horizBarTouchActive = false;
              }
              const horizBlocked: boolean = this.horizBarTouchActive || (nowTs - this.lastHorizBarTouchAt) < 60;
              const startX: number | null = (event.fingerList !== undefined && event.fingerList.length > 0 && event.fingerList[0] !== undefined)
                ? event.fingerList[0].globalX
                : null;
              const panEvt: PanGestureEvent = event as PanGestureEvent;
              if (shouldRejectDynamicSwiperPan(
                startX,
                this.winWidthVp,
                panEvt.offsetX,
                panEvt.offsetY,
                this.commentSheetOpen || this.composeSheetOpen,
                horizBlocked
              )) {
                return GestureJudgeResult.REJECT;
              }
            }
            return GestureJudgeResult.CONTINUE;
          })
          .onGestureSwipe((index: number, extraInfo: SwiperAnimationEvent) => {
            this.swiperProgrammaticTargetIdx = -1;
            this.clearSwiperProgrammaticTimer();
            this.clearSwiperDragGuardTimer();
            this.swiperDragging = true;
            this.swiperGestureActive = true;
            if (!this.swiperPrewarmCancelledInDrag) {
              this.swiperPrewarmCancelledInDrag = true;
              PlayPreloadCache.cancelAllUnconfirmedTouchPrewarms();
            }
            const prefetchIdx: number = resolveDynamicSwiperPrefetchTarget(
              index,
              extraInfo.currentOffset,
              this.upSwiperDs.totalCount()
            );
            if (prefetchIdx >= 0) {
              this.ensureSwiperPaneLoaded(prefetchIdx);
            }
          })
          .onAnimationStart((_fromIdx: number, targetIdx: number) => {
            Motion.beginTransitionPriority('dyn_swiper', Motion.swiperPriorityHoldMs(this.animationSpeed));
            this.clearSwiperDragGuardTimer();
            this.swiperDragging = false;
            this.swiperPrewarmCancelledInDrag = false;
            if (this.swiperGestureActive) {
              this.lastSwiperEndAt = Date.now();
            }
            if (!shouldAcceptDynamicSwiperTarget(this.swiperProgrammaticTargetIdx, targetIdx)) {
              return;
            }
            this.commitSwiperTarget(targetIdx, this.swiperGestureActive);
          })
          .onAnimationEnd((idx: number) => {
            Motion.endTransitionPriority('dyn_swiper');
            this.clearSwiperDragGuardTimer();
            this.swiperDragging = false;
            this.swiperPrewarmCancelledInDrag = false;
            if (this.swiperGestureActive) {
              this.lastSwiperEndAt = Date.now();
              this.swiperGestureActive = false;
            }
            if (this.swiperProgrammaticTargetIdx >= 0) {
              if (idx !== this.swiperProgrammaticTargetIdx) {
                return;
              }
              this.swiperProgrammaticTargetIdx = -1;
              this.clearSwiperProgrammaticTimer();
            }
            this.commitSwiperTarget(idx, false);
          })
          .onChange((idx: number) => {
            if (!shouldAcceptDynamicSwiperTarget(this.swiperProgrammaticTargetIdx, idx)) {
              return;
            }
            if (idx === this.swiperProgrammaticTargetIdx) {
              this.swiperProgrammaticTargetIdx = -1;
              this.clearSwiperProgrammaticTimer();
            }
            this.commitSwiperTarget(idx, this.swiperGestureActive);
          })
          .onTouch((ev: TouchEvent) => {
            if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
              this.scheduleSwiperDragResetGuard();
            }
          })
          .width('100%')
          .layoutWeight(1)
        }
        .width('100%')
        .height('100%')
      } else {
        Stack({ alignContent: Alignment.Center }) {
          Refresh({ refreshing: $$this.refreshing, refreshingContent: this.hiddenRefreshContent }) {
          Scroll(this.scroller) {
            Column({ space: 10 }) {
              FloatingRefreshTopSpacer({
                topPadVp: FloatingBarSpec.contentTopPad(this.topInset, false),
                refreshing: this.refreshing,
                triggerOffsetVp: PULL_REFRESH_TRIGGER_OFFSET_VP,
                indicatorId: 'dynamic_pull_refresh_indicator',
                controller: this.pullRefreshCtrl
              })

              // 顶部关注 UP 主横滑筛选栏（置于最顶层，点击任意 UP 自动平滑居中并在下方展示其动态）
              if (this.dynShowUpBar && this.upList.length > 0) {
                this.upAvatarBarList()
              }

              // 双槽 ping-pong 动态流主体：卡片跟手切 UP 原地晋升零闪烁；direct/damped 保留原有视差过渡
              Stack({ alignContent: Alignment.Top }) {
                this.feedSlotPane(0)
                this.feedSlotPane(1)
                if (this.followNeighborIdx >= 0 && this.followNeighborDir !== 0) {
                  Row()
                    .id('dyn_follow_neighbor_pane')
                    .width(0)
                    .height(0)
                    .hitTestBehavior(HitTestMode.None)
                }
              }
              .id('dyn_feed_swipe_stage')
              .width('100%')
              .constraintSize(this.followNeighborIdx >= 0 ? { minHeight: this.followStackMinHeightVp() } : {})
              .clip(true)
              .onAreaChange((_o: Area, n: Area) => {
                const w: number = Number(n.width);
                if (Number.isFinite(w) && w > 120) {
                  this.feedStackWidthVp = w;
                }
                const y: number = Number(n.position.y);
                if (Number.isFinite(y) && y >= 0) {
                  this.feedStackTopY = y;
                }
              })

              ShellBottomSpacer({
                baseReserveVp: isShellSideRailActive(this.tabletNavMode, this.winWidthVp)
                  ? resolveSideRailContentBottomReserveVp(this.bottomInset, 18)
                  : resolveDockContentReserveVp(this.bottomInset, Tokens.dockReserve, 18, this.dockBottomOffsetVp),
                baseExtraVp: 18,
                winWidthVp: this.winWidthVp
              })
            }
            .width('100%')
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => {
              const h: number = Number(n.height);
              if (Number.isFinite(h) && h > 0) {
                this.scrollContentH = h;
              }
            })
          }
          .width('100%')
          .height('100%')
          .align(Alignment.Top)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .onSizeChange((_o: SizeOptions, n: SizeOptions) => {
            const h: number = Number(n.height);
            if (Number.isFinite(h) && h > 160) {
              this.scrollViewportH = h;
              this.syncMasonryWindows(this.lastWindowScrollY, false);
            }
          })
          .onDidScroll((_xOffset: number, _yOffset: number, scrollState: ScrollState) => {
            const scrollBusy: boolean = scrollState !== ScrollState.Idle;
            if (scrollBusy !== this.lastExternalScrollActive) {
              this.lastExternalScrollActive = scrollBusy;
              HomeRcmdCache.setExternalScrollActive('dynamic_tab', scrollBusy);
            }
            const y: number = this.scroller.currentOffset().yOffset;
            this.syncMasonryWindows(y, false);
            const isSc: boolean = y > 10;
            if (isSc !== this.scrolled) {
              this.scrolled = isSc;
              setShellTabScrolled('1', isSc);
            }
            const autoHideActive: boolean = this.shellTab === 1 && (this.topBarAutoHide || this.dockAutoHide);
            if (autoHideActive) {
              if (this.items.length === 0) {
                this.topBarTracker.reset(0);
                if (this.topBarAutoHide) {
                  setTopBarHidden(false);
                }
                if (this.dockAutoHide) {
                  setDockHidden(false);
                }
              } else {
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
            } else {
              this.topBarTracker.reset(y);
            }
          })
          .onScrollFrameBegin((offset: number, _state: ScrollState): OnScrollFrameBeginHandlerResult => {
            if (this.hasMore && !this.loading && !this.loadingMore && this.items.length > 0 &&
              !isLoadMoreAutoCooldownActive(Date.now(), this.loadMoreAutoCooldownUntil, false) &&
              shouldTriggerFrameBeginLoadMore(offset, this.lastWindowScrollY, this.scrollViewportH, this.scrollContentH)) {
              void this.loadFeed(false);
            }
            return { offsetRemain: offset };
          })
          .onScrollStop(() => {
            if (this.lastExternalScrollActive) {
              this.lastExternalScrollActive = false;
            }
            HomeRcmdCache.setExternalScrollActive('dynamic_tab', false);
            const y: number = this.scroller.currentOffset().yOffset;
            this.syncMasonryWindows(y, true);
            const isSc: boolean = y > 10;
            if (isSc !== this.scrolled) {
              this.scrolled = isSc;
            }
            setShellTabScrolled('1', isSc);
            this.topBarTracker.resetAccum();
            if (this.shellTab === 1 && y <= 20) {
              setTopBarHidden(false);
              setDockHidden(false);
            }
            if (this.hasMore && !this.loading && !this.loadingMore && this.items.length > 0 &&
              !isLoadMoreAutoCooldownActive(Date.now(), this.loadMoreAutoCooldownUntil, false) &&
              shouldTriggerBottomLoadMore(y, this.scrollViewportH, this.scrollContentH, false)) {
              void this.loadFeed(false);
            }
          })
          .onScrollEdge((edge: Edge) => {
            if (edge === Edge.Top && this.shellTab === 1) {
              this.topBarTracker.reset(0);
              setTopBarHidden(false);
              setDockHidden(false);
              setShellTabScrolled('1', false);
              return;
            }
            if (edge === Edge.Bottom && this.hasMore && !this.loading && !this.loadingMore && this.items.length > 0 &&
              !isLoadMoreAutoCooldownActive(Date.now(), this.loadMoreAutoCooldownUntil, false)) {
              void this.loadFeed(false);
            }
          })
        }
        .refreshOffset(PULL_REFRESH_TRIGGER_OFFSET_VP)
        .pullToRefresh(true)
        .onOffsetChange((offset: number) => {
          this.pullRefreshCtrl.notifyOffset(offset, PULL_REFRESH_TRIGGER_OFFSET_VP);
        })
        .onStateChange((state: RefreshStatus) => {
          this.pullRefreshCtrl.notifyState(state);
        })
        .onRefreshing(() => {
          if (shouldSuppressDuplicateOnRefreshing(this.refreshInFlight, false)) {
            return;
          }
          Haptics.soft();
          this.topBarTracker.reset(0);
          setTopBarHidden(false);
          setDockHidden(false);
          setShellTabScrolled('1', false);
          void this.refreshPortalAndFeed();
        })
        .width('100%')
        .height('100%')

          this.swipePreviewOverlay()
        }
        .width('100%')
        .height('100%')
        .clip(true)
        .onGestureRecognizerJudgeBegin((event: BaseGestureEvent, current: GestureRecognizer) => {
          return this.canJudgeHorizUpSwipe(event, current);
        })
        .gesture(
          PanGesture({ fingers: 1, direction: PanDirection.Horizontal, distance: 10 })
            .onActionStart((ev: GestureEvent) => {
              this.handleHorizSwipeStart(ev);
            })
            .onActionUpdate((ev: GestureEvent) => {
              this.updateHorizSwipeDrag(ev.offsetX);
            })
            .onActionEnd((ev: GestureEvent) => {
              this.handleHorizSwipeEnd(ev);
            })
            .onActionCancel(() => {
              this.handleHorizSwipeEnd(null);
            })
        )
      }

      // 独立 0x0 锚点挂载动态评论半模态
      Row()
        .width(0)
        .height(0)
        .bindSheet(
          $$this.commentSheetOpen,
          this.commentSheetBuilder(),
          this.buildSheetOpts('68%', () => {
            this.commentSheetOpen = false;
          }, true)
        )

      // 独立 0x0 锚点挂载发动态 / 转发半模态
      Row()
        .width(0)
        .height(0)
        .bindSheet(
          $$this.composeSheetOpen,
          this.composeSheetBuilder(),
          this.buildSheetOpts(SheetSize.FIT_CONTENT, () => {
            this.composeSheetOpen = false;
          })
        )
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.dynPageBg())
  }
}
