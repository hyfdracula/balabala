import { promptAction } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { common, Configuration } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import ConfigurationConstant from '@ohos.app.ability.ConfigurationConstant';
import { Adaptive } from '../common/Adaptive';
import { AppCtx } from '../common/AppCtx';
import { LOCK_NON_PLAYER_PORTRAIT_DEFAULT } from '../common/AppOrientationPolicy';
import { CarDisplayMonitor } from '../common/CarDisplayMonitor';
import { DisplayScale } from '../common/DisplayScale';
import { AppIconCatalog, ParsedIconCombo } from '../common/AppIconCatalog';
import {
  consumeColdLaunchSplash,
  PreparedLaunchSplashIcon,
  releaseLaunchSplashIcon,
  resolveLaunchSplashIconSync
} from '../common/LaunchIconResolver';
import { LaunchCoverChoreoCoordinator } from '../common/LaunchCoverChoreoCoordinator';
import { ActiveAppIconView, LaunchIconSplashOverlay } from '../common/LaunchIconSplashOverlay';
import { BigImageSizeEntry, shouldRetargetHeroImageBox } from '../common/BigImageSizeRules';
import {
  BigImageChromeLayout,
  BigImageDisappearStateSnapshot,
  BigImageOpenMountAction,
  BigImageWillDismissAction,
  decideBigImageWillDismiss,
  resolveBigImageChromeLayout,
  resolveBigImageOpenMountAction,
  resolveBigImageSingleThumbUrl,
  shouldHandleBigImageOpenTick,
  shouldScheduleBigImageDisappearCleanup
} from '../common/BigImageViewerRules';
import { BigImageZoomPane } from '../common/BigImageZoomPane';
import { BiliLinkNavigator } from '../common/BiliLinkNavigator';
import { IncomingLinkPayload, ParsedBiliLink } from '../common/BiliLinkParser';
import { ClipboardLinkBanner } from '../common/ClipboardLinkBanner';
import { QuietStartUpdateService } from '../core/update/QuietStartUpdateService';
import { QuietStartUpdateHost } from '../feature/settings/QuietStartUpdateSheet';
import { ClipboardLinkDetector, ClipboardProbeResult } from '../common/ClipboardLinkDetector';
import {
  CLIPBOARD_BANNER_AUTO_HIDE_MS,
  CLIPBOARD_LINK_PROMPT_DEFAULT,
  CLIPBOARD_LINK_PROMPT_SCOPE_DEFAULT,
  CLIPBOARD_LINK_PROMPT_SCOPE_STRICT,
  normalizeClipboardLinkPromptScope,
  shouldShowClipboardLinkPrompt
} from '../common/ClipboardLinkRules';
import { FloatingBarSpec } from '../common/Chrome';
import {
  resolveFirstVisiblePrimaryTab,
  resolveVisiblePrimaryTabIndices
} from '../common/DockConfig';
import { DiagLog } from '../common/DiagLog';
import {
  DOUBLE_BACK_EXIT_TOAST_TEXT,
  DOUBLE_BACK_EXIT_WINDOW_MS,
  ExitConfirmMode,
  RootExitDecision,
  RootSubViewBackAction,
  evaluateRootBackExit,
  normalizeExitConfirmMode,
  resolveRootSubViewBackAction
} from '../common/ExitConfirmPolicy';
import { Format } from '../common/Format';
import { GlassToastHost } from '../common/GlassToastHost';
import { Haptics } from '../common/Haptics';
import { BigImageOpenSnapshot, HeroPlayerHandler, HeroRectVp, HeroTransition, HeroUnderlaySurface } from '../common/HeroTransition';
import {
  ImageBatchSaveProgress,
  ImageBatchSaveResult,
  ImageSaveHelper,
  ImageSaveResult
} from '../common/ImageSaveHelper';
import {
  bigImagePrimarySaveBtnLabel,
  formatBatchImageProgressText,
  IMAGE_SAVE_LOCATION_ASK_FOLDER,
  IMAGE_SAVE_LOCATION_DOWNLOAD_DIR,
  IMAGE_SAVE_LOCATION_GALLERY,
  IMAGE_SAVE_LONG_PRESS_DURATION_MS,
  ImageSaveLocationMode,
  isImageSaveAuthWindowValid,
  normalizeBatchImageUrls,
  normalizeImageSaveLocationMode,
  shouldSuppressSaveButtonClick
} from '../common/ImageSaveRules';
import {
  ImageShareHelper,
  ImageShareProgress,
  ImageShareResult
} from '../common/ImageShareHelper';
import {
  canTriggerBigImageShare,
  formatShareImageProgressText,
  IMAGE_SHARE_LONG_PRESS_DURATION_MS,
  shouldSuppressShareButtonClick
} from '../common/ImageShareRules';
import { InAppPipManager, InAppPipOverlay } from '../common/InAppPip';
import { resolvePipExpandStackAction } from '../feature/player/PlayerSubRoutePlayPolicy';
import { KeyboardShortcuts } from '../common/KeyboardShortcuts';
import { LegalDocKind } from '../common/LegalDocs';
import { LegalSheet } from '../common/LegalSheet';
import {
  GLASS_STORY_RAIL_ON_DEFAULT,
  GLASS_STRENGTH_DEFAULT,
  Mat,
  PLAYER_GLASS_TIER_DEFAULT,
  PlayerGlassTier,
  resolveRegionGlassActive
} from '../common/Mat';
import { ANIM_SPEED_BALANCED, Motion, MOTION_VIVID } from '../common/Motion';
import { pushFreshPlayerRoute } from '../common/NavRouteHelper';
import { NavBarTransitionHost, PageTransitionEngine } from '../common/PageTransitionEngine';
import { resolveNavInterceptDidShowHoldMs } from '../common/PageTransitionPolicy';
import { SafeArea } from '../common/SafeArea';
import { SmartGrip } from '../common/SmartGrip';
import { StorageKeys } from '../common/StorageKeys';
import { homeTabHasSubBar } from '../feature/home/HomeTabsConfig';
import { resolveHomeCoverMarginOverride } from '../feature/home/HomeCoverMarginPolicy';
import { applyTheme, bumpThemeRevNow, markThemeTransition, normalizeThemeMode, resolveDark, THEME_AUTO } from '../common/Theme';
import { decideThemeSwitchAction, shouldFlushDeferredThemeRev, ThemeSwitchAction } from '../common/ThemeAppearance';
import { Toast } from '../common/Toast';
import { Tokens } from '../common/Tokens';
import {
  ArticleDetailRouteParam,
  DynamicDetailRouteParam,
  FavDetailRouteParam,
  LoginRouteParam,
  OfflineHubRouteParam,
  PlayerRouteParam,
  RelationsRouteParam,
  SearchRouteParam,
  StoryRouteParam,
  UpSpaceRouteParam,
  WebRouteParam,
  WhisperChatRouteParam
} from '../common/Types';
import { BiliHttp } from '../core/net/BiliHttp';
import { PrefsTelemetryClient } from '../core/api/PrefsTelemetryClient';
import { AvPlayerController } from '../core/player/AvPlayerController';
import { LocalMpdServer } from '../core/player/DashMpdBuilder';
import { PlayPreloadCache } from '../core/player/PlayPreloadCache';
import { HomeRcmdCache } from '../core/storage/HomeRcmdCache';
import { AppSettings, PrefsStore } from '../core/storage/PrefsStore';
import { ArticleDetailPage } from '../feature/article/ArticleDetailPage';
import { DynamicDetailPage } from '../feature/dynamic/DynamicDetailPage';
import { LoginPage } from '../feature/mine/LoginPage';
import {
  FavDetailPage,
  FavoritesPage,
  HistoryPage,
  MessagesPage,
  PersonalHubPage,
  RelationsPage,
  WatchLaterPage
} from '../feature/mine/MineSubPages';
import { WhisperChatPage } from '../feature/mine/WhisperChatPage';
import { LivePlayerPage } from '../feature/live/LivePlayerPage';
import { PlayerPage } from '../feature/player/PlayerPage';
import { SearchPage } from '../feature/search/SearchPage';
import {
  SettingsAdvancedVisualPage,
  SettingsAppIconPage,
  SettingsAppearancePage
} from '../feature/settings/SettingsAppearancePages';
import { SettingsDesktopWidgetPage } from '../feature/settings/SettingsDesktopWidgetPage';
import {
  WIDGET_ACTION_FAVORITES,
  WIDGET_ACTION_HISTORY,
  WIDGET_ACTION_SEARCH,
  WIDGET_ACTION_TAB_DYNAMIC,
  WIDGET_ACTION_TAB_HOME,
  WIDGET_ACTION_VIDEO,
  WIDGET_ACTION_WATCH_LATER,
  WidgetRouterAction
} from '../widget/WidgetProtocol';
import { SettingsDafeiyuPage } from '../feature/settings/SettingsDafeiyuPage';
import { SettingsDockCustomPage } from '../feature/settings/SettingsDockCustomPage';
import { SettingsHomeBackgroundPage } from '../feature/settings/SettingsHomeBackgroundPage';
import { SettingsPlayerLayoutPage } from '../feature/settings/SettingsPlayerLayoutPage';
import {
  SettingsAiSummaryPage,
  SettingsAsrPage,
  SettingsBlacklistPage,
  SettingsDynCommentPage,
  SettingsHomeFilterPage
} from '../feature/settings/SettingsFilterAiPages';
import { SettingsWebDavPage } from '../feature/settings/SettingsWebDavPage';
import { SettingsWechatSharePage } from '../feature/settings/SettingsWechatSharePage';
import { SettingsFeedbackPage } from '../feature/settings/SettingsFeedbackPage';
import { XiaoXingAssistantPage } from '../feature/settings/XiaoXingAssistantPage';
import {
  extractFeedbackDraftBody,
  extractFeedbackDraftKind,
  extractXiaoXingInitialQuestion
} from '../core/api/XiaoXingHelpers';
import { SettingsSimpleModePage } from '../feature/settings/SettingsSimpleModePage';
import { SettingsPage } from '../feature/settings/SettingsPage';
import {
  SettingsHomeFeedPage,
  SettingsMineDisplayPage,
  SettingsSearchPage
} from '../feature/settings/SettingsHomeSearchPages';
import {
  extractSettingsAnchor,
  extractSettingsInitialTab
} from '../feature/settings/SettingsRegistry';
import {
  SettingsGesturePage,
  SettingsPlayerPage,
  SettingsSponsorPage
} from '../feature/settings/SettingsPlayerPages';
import { SettingsDanmakuPage } from '../feature/settings/SettingsDanmakuPage';
import { ShellPage } from '../feature/shell/ShellPage';
import { ShellTopBar } from '../feature/shell/ShellTopBar';
import { AudioMiniBar } from '../feature/listen/AudioMiniBar';
import {
  AUDIO_MINI_BAR_HEIGHT_STANDARD_VP,
  AUDIO_MINI_EXPAND_ANIM_DEFAULT,
  AudioPlayerExpandPose,
  computeAudioPlayerExpandPose
} from '../feature/listen/AudioMiniBarRules';
import { AudioPlayerPage } from '../feature/listen/AudioPlayerPage';
import { VideoDetailPreview, VideoDetailPreviewModal } from '../feature/home/VideoDetailPreviewHost';
import { StoryPage } from '../feature/story/StoryPage';
import { UpSpacePage } from '../feature/up/UpSpacePage';
import { BiliWebPage } from '../feature/web/BiliWebPage';

interface BigImgNaturalSize {
  width: number;
  height: number;
}

/**
 * 应用根页面：
 * - 承载 Navigation 栈与全站路由映射；
 * - 复刻 Agent Mobile 的 4 帧 GPU 快照深浅主题无缝溶解幕布（彻底根除切换闪烁与材质错位）；
 * - 挂载顶层全透传液态玻璃 Toast 宿主与全屏 geometryTransition 一镜到底大图浏览器。
 */
@Entry
@Component
struct Index {
  @Provide('stack') stack: NavPathStack = new NavPathStack();
  @StorageLink('themeBg') themeBg: string = Tokens.bg;
  @StorageLink('playerFullscreenActive') playerFullscreenActive: boolean = false;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.GLASS_STORY_RAIL_ON) glassStoryRailOn: boolean = GLASS_STORY_RAIL_ON_DEFAULT;
  @StorageLink(StorageKeys.PLAYER_GLASS_TIER) playerGlassTier: PlayerGlassTier = PLAYER_GLASS_TIER_DEFAULT;
  @StorageLink('themeRev') themeRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink(StorageKeys.CUTOUT_BOUNDS_VP) cutoutBoundsVp: string = SafeArea.getCutoutBoundsVp();
  @StorageLink('winWidthVp') @Watch('onBigImgViewportChange') winWidthVp: number = 390;
  @StorageLink('winHeightVp') @Watch('onBigImgViewportChange') winHeightVp: number = 844;
  @StorageLink('shellTab') shellTab: number = 0;
  @StorageLink('homeActiveTab') homeActiveTab: string = 'rcmd';
  @StorageLink('topBarAutoHide') topBarAutoHide: boolean = false;
  @StorageLink('topBarHidden') topBarHidden: boolean = false;
  @StorageLink('bigImg') @Watch('onBigImgChange') bigImg: string = '';
  @StorageLink('bigImgGeoId') bigImgGeoId: string = '';
  @StorageLink('bigImgOpenTick') @Watch('onBigImgOpenTick') bigImgOpenTick: number = 0;
  @StorageLink('bigImgCloseReq') @Watch('onBigImgCloseReq') bigImgCloseReq: number = 0;
  @StorageLink('sysConfigTick') @Watch('onSysConfigTick') sysConfigTick: number = 0;
  @StorageLink('appForegroundResumeTick') @Watch('onAppForegroundResumeTick') appForegroundResumeTick: number = 0;
  @StorageLink('themeReq') @Watch('onThemeReq') themeReq: string = '';
  @StorageLink('incomingLinkReq') @Watch('onIncomingLink') incomingLinkReq: string = '';
  @StorageLink(StorageKeys.WIDGET_NAV_REQ) @Watch('onWidgetNavReq') widgetNavReq: string = '';
  @StorageLink(StorageKeys.OFFLINE_HUB_NAV_REQ) @Watch('onOfflineHubNavReq') offlineHubNavReq: string = '';
  @StorageLink('audioPlayerSheetOpen') @Watch('onAudioPlayerSheetOpenChanged') audioPlayerSheetOpen: boolean = false;
  @StorageLink(StorageKeys.AUDIO_MINI_EXPAND_ANIM_ON) audioMiniExpandAnimOn: boolean = AUDIO_MINI_EXPAND_ANIM_DEFAULT;
  @StorageLink(StorageKeys.AUDIO_PLAYER_EXPAND_PROGRESS) @Watch('onAudioExpandDragProgressChanged') audioExpandDragProgress: number = 0;
  @StorageLink(StorageKeys.AUDIO_PLAYER_EXPAND_DRAGGING) @Watch('onAudioExpandDraggingChanged') audioExpandDragging: boolean = false;
  @StorageLink(StorageKeys.AUDIO_PLAYER_MINI_ANCHOR_BOTTOM) audioMiniAnchorBottom: number = 88;
  @StorageLink(StorageKeys.AUDIO_PLAYER_MINI_ANCHOR_HEIGHT) audioMiniAnchorHeight: number = AUDIO_MINI_BAR_HEIGHT_STANDARD_VP;
  @StorageLink('listenEntryOn') listenEntryOn: boolean = true;
  @StorageLink('dockCustomOn') dockCustomOn: boolean = false;
  @StorageLink('dockCapsuleItemsKey') dockCapsuleItemsKey: string = 'home,dynamic,listen,mine';
  @StorageLink('dockBottomSlotsKey') dockBottomSlotsKey: string = 'capsule,orb:search';
  @StorageLink('dockTopItemsKey') dockTopItemsKey: string = '';
  @StorageLink('videoPreviewOpenTick') @Watch('onVideoPreviewOpenTick') videoPreviewOpenTick: number = 0;
  @StorageLink('videoPreviewCloseTick') @Watch('onVideoPreviewCloseTick') videoPreviewCloseTick: number = 0;
  @StorageLink(StorageKeys.LAUNCH_SPLASH_PREVIEW_TICK) @Watch('onLaunchSplashPreviewTick') launchSplashPreviewTick: number = 0;
  @StorageProp(StorageKeys.CLIPBOARD_LINK_PROMPT) @Watch('onClipboardLinkPromptChanged') clipboardLinkPromptOn: boolean = CLIPBOARD_LINK_PROMPT_DEFAULT;
  @StorageProp(StorageKeys.CLIPBOARD_LINK_PROMPT_SCOPE) @Watch('onClipboardLinkPromptChanged') clipboardLinkPromptScope: string = CLIPBOARD_LINK_PROMPT_SCOPE_DEFAULT;
  @StorageProp(StorageKeys.IMAGE_SAVE_LOCATION) imageSaveLocation: ImageSaveLocationMode = IMAGE_SAVE_LOCATION_GALLERY;
  @StorageLink(StorageKeys.LOCK_NON_PLAYER_PORTRAIT) @Watch('onLockNonPlayerPortraitChange') lockNonPlayerPortrait: boolean = LOCK_NON_PLAYER_PORTRAIT_DEFAULT;

  @State private themeMode: string = THEME_AUTO;
  @State private privacyAccepted: boolean = PrefsStore.isPrivacyAccepted();
  @State private launchSplashActive: boolean = false;
  @State private launchSplashForceDismissTick: number = 0;
  @State private legalKind: LegalDocKind = 'privacy';
  @State private legalSheetOpen: boolean = false;
  @State private videoPreviewOpen: boolean = false;
  @State private audioCoverMounted: boolean = false;
  @State private audioExpandVisualProgress: number = 0;
  @State private clipboardBannerChangeCount: number = 0;
  @State private clipboardBannerCandidate: string = '';
  @State private clipboardBannerKindLabel: string = '';
  @State private clipboardBannerPreview: string = '';
  @State private clipboardBannerFromBiliOfficial: boolean = false;
  @State private themeVeilOn: boolean = false;
  @State private themeVeilOpacity: number = 0;
  @State private themeVeilSnap: image.PixelMap | null = null;
  @State private themeVeilBg: string = Tokens.bg;
  @State private bigImgOpen: boolean = false;
  @State private viewerImgUrl: string = '';
  @State private savingBigImg: boolean = false;
  @State private savingBigImgText: string = '正在保存原图...';
  @State private sharingBigImg: boolean = false;
  @State private sharingBigImgText: string = '正在准备分享原图...';
  @State private bigImgSaveMenuOpen: boolean = false;
  // 大图一镜到底 / 默认缩放淡入双模式状态
  @State private bigImgHeroMode: boolean = false;
  @State private bigImgBgOpacity: number = 0;
  @State private bigImgChromeOpacity: number = 0;
  @State private bigImgBoxX: number = 0;
  @State private bigImgBoxY: number = 0;
  @State private bigImgBoxW: number = 390;
  @State private bigImgBoxH: number = 844;
  @State private bigImgBoxRadius: number = 0;
  @State private bigImgFadeScale: number = 1;
  @State private bigImgFadeAlpha: number = 1;
  @State private bigImgDragX: number = 0;
  @State private bigImgDragY: number = 0;
  @State private bigImgDragScale: number = 1;
  // 多图左右滑动、清晰度与手势缩放浏览状态
  @State private bigImgUrls: string[] = [];
  @State private bigImgIndex: number = 0;
  @State private bigImgDisplayIndex: number = 0;
  @State private bigImgSessionId: number = 0;
  @State private bigImgHeroStage: boolean = false;
  @State private bigImgContentVisible: boolean = false;
  @State private bigImgClosing: boolean = false;
  @State private bigImgDragging: boolean = false;
  @State private bigImgQuality: string = PrefsStore.loadBigImgQuality();
  @State private bigImgQualityMenuOpen: boolean = false;
  @State private bigImgZoomed: boolean = false;
  @State private bigImgPinching: boolean = false;
  @State private bigImgPanning: boolean = false;
  @State private bigImgVertPanned: boolean = false;
  @State private bigImgCurScale: number = 1;
  @State private bigImgZoomResetSeq: number = 0;
  @State private bigImgChromeHidden: boolean = false;
  @State private bigImgLoadingHd: boolean = false;

  private themeSwapSeq: number = 0;
  private themeSwapTimers: number[] = [];
  private themeSwapPending: boolean = false;
  private themeSwapTargetMode: string = '';
  private themeSwapTargetDark: boolean = false;
  private themeSwapRevPending: boolean = false;
  private bigImgSource: BigImageOpenSnapshot | null = null;
  private bigImgSwiperCtrl: SwiperController = new SwiperController();
  private bigImgNatSizes: Map<number, BigImgNaturalSize> = new Map<number, BigImgNaturalSize>();
  private bigImgNatW: number = 0;
  private bigImgNatH: number = 0;
  private bigImgCurPanY: number = 0;
  private bigImgAnimSeq: number = 0;
  private bigImgHeroOpenStarted: boolean = false;
  private bigImgSwiping: boolean = false;
  private bigImgSwipeAnimating: boolean = false;
  private bigImgLastDragEndAt: number = 0;
  private bigImgLastSwipeEndAt: number = 0;
  private bigImgLastPanEndAt: number = 0;
  private bigImgSaveSeq: number = 0;
  private bigImgLastSaveGrantAt: number = 0;
  private bigImgSaveLongPressAt: number = 0;
  private bigImgShareSeq: number = 0;
  private bigImgShareLongPressAt: number = 0;
  private bigImgTimers: number[] = [];
  private bigImgHandoffTimer: number = -1;
  private bigImgSwipeGuardTimer: number = -1;
  private bigImgPresentWatchdogTimer: number = -1;
  private bigImgDisappearCleanupTimer: number = -1;
  private bigImgCoverVisible: boolean = false;
  private bigImgCoverAppearSeq: number = 0;
  private bigImgOpenPendingCover: boolean = false;
  private bigImgLastHandledOpenTick: number = 0;
  private bigImgDarkSurfaceActive: boolean = false;
  private bigImgPresentRetried: boolean = false;
  private navMounted: boolean = false;
  private incomingConsumeTimer: number = -1;
  private incomingPushTimer: number = -1;
  private widgetConsumeTimer: number = -1;
  private audioExpandAnimSeq: number = 0;
  private audioExpandFrameTimer: number = -1;
  private audioExpandFallbackTimer: number = -1;
  private audioSkipNextCloseAnim: boolean = false;
  private clipboardProbeTimer: number = -1;
  private clipboardHideTimer: number = -1;
  private clipboardProbeSeq: number = 0;
  private prevNavStackDepth: number = 0;
  private pageDisposed: boolean = false;
  private launchSplashIcon: PreparedLaunchSplashIcon | null = null;
  private lastLaunchSplashPreviewTick: number = 0;
  private exitConfirmOpen: boolean = false;
  private lastRootBackAt: number = 0;
  private lastRootBackTab: number = -1;
  private lastRootBackHomeTab: string = '';
  private readonly bigImgDarkToken: string = SafeArea.newDarkToken('big_img');
  private readonly navBarTrans: NavBarTransitionHost = new NavBarTransitionHost();

  private onLockNonPlayerPortraitChange(): void {
    SafeArea.reconcileNonPlayerOrientation(true);
  }

  private resetDoubleBackExitState(): void {
    this.lastRootBackAt = 0;
    this.lastRootBackTab = -1;
    this.lastRootBackHomeTab = '';
  }

  private syncNavRouteState(): void {
    this.resetDoubleBackExitState();
    try {
      const names: string[] = this.stack.getAllPathName();
      const prevDepth: number = this.prevNavStackDepth;
      this.prevNavStackDepth = names.length;
      const topRoute: string = names.length > 0 ? names[names.length - 1] : '';
      AppStorage.setOrCreate('navStackDepth', names.length);
      AppStorage.setOrCreate('navTopRoute', topRoute);
      if (topRoute.startsWith('settings_')) {
        PrefsStore.markSettingNewBadgesSeenForRoute(topRoute, AppCtx.appVersion());
      }
      if (names.length > 0 && this.clipboardBannerChangeCount > 0) {
        this.dismissClipboardBanner();
      } else if (prevDepth > 0 && names.length === 0) {
        // 用户在播放页/设置页等子页切去 QQ 复制链接再退回首页时补探剪贴板，避免漏弹安全粘贴条
        this.scheduleClipboardLinkProbe(220);
      }
    } catch (_e) {
      this.prevNavStackDepth = 0;
      AppStorage.setOrCreate('navStackDepth', 0);
      AppStorage.setOrCreate('navTopRoute', '');
    }
  }

  aboutToAppear(): void {
    const uiBusyChecker: () => boolean = (): boolean => {
      return HomeRcmdCache.isUserScrolling() ||
        Motion.isTransitionPriorityActive() ||
        HeroTransition.isNavTransitionInFlight() ||
        PageTransitionEngine.isTransitionInFlight();
    };
    PrefsStore.setFlushBusyChecker(uiBusyChecker);
    SafeArea.setPersistBusyChecker(uiBusyChecker);
    AvPlayerController.setWarmPoolBusyChecker(uiBusyChecker);
    LocalMpdServer.setUiBusyChecker(uiBusyChecker);
    const cfg = PrefsStore.settings();
    this.themeMode = cfg.themeMode;
    this.privacyAccepted = PrefsStore.isPrivacyAccepted();
    const coldSplash: PreparedLaunchSplashIcon | null = consumeColdLaunchSplash();
    if (coldSplash !== null && this.privacyAccepted && this.incomingLinkReq === '' && this.widgetNavReq === '') {
      if (cfg.launchSplashCoverChoreo && AppStorage.get<boolean>('reduceMotion') !== true && cfg.motionMode !== 'off' &&
        (AppStorage.get<number>(StorageKeys.SHELL_TAB) ?? 0) === 0) {
        const winW: number = AppStorage.get<number>(StorageKeys.WIN_WIDTH_VP) ?? 390;
        const winH: number = AppStorage.get<number>(StorageKeys.WIN_HEIGHT_VP) ?? 844;
        const topIn: number = AppStorage.get<number>(StorageKeys.TOP_INSET) ?? 38;
        LaunchCoverChoreoCoordinator.armColdStartSession(
          winW,
          winH,
          topIn,
          cfg.homeLayout,
          cfg.playerInfoBoxStyle,
          cfg.homeCoverAspectRatio,
          AppStorage.get<number>(StorageKeys.EFFECTIVE_FONT_SCALE) ?? 1.0,
          cfg.immersiveCoverOn,
          resolveHomeCoverMarginOverride(cfg.homeCoverMarginEnabled, cfg.homeCoverMarginVp)
        );
      }
      this.launchSplashIcon = coldSplash;
      this.launchSplashActive = true;
    } else {
      LaunchCoverChoreoCoordinator.revealAllAndReset();
      releaseLaunchSplashIcon(coldSplash);
    }
    if (this.privacyAccepted) {
      SmartGrip.init(cfg.smartGripOn);
      QuietStartUpdateService.scheduleStartupSilentCheck();
    }
    this.syncNavRouteState();
    try {
      this.stack.setInterception({
        willShow: (_from, _to, _operation, isAnimated: boolean) => {
          if (isAnimated) {
            Motion.beginTransitionPriority('nav_intercept', Motion.scaleDuration(520, undefined, 240));
          }
        },
        didShow: (_from, _to, _operation, isAnimated: boolean) => {
          const bridgeHoldMs: number = resolveNavInterceptDidShowHoldMs(isAnimated);
          if (bridgeHoldMs > 0) {
            Motion.beginTransitionPriority('nav_intercept', bridgeHoldMs);
          } else {
            Motion.endTransitionPriority('nav_intercept');
          }
          this.syncNavRouteState();
        }
      });
    } catch (_ie) {
    }
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    PrefsStore.setFlushBusyChecker(null);
    SafeArea.setPersistBusyChecker(null);
    AvPlayerController.setWarmPoolBusyChecker(null);
    LocalMpdServer.setUiBusyChecker(null);
    this.bigImgShareSeq += 1;
    this.finishLaunchSplash();
    QuietStartUpdateService.cancelPendingStartupCheck();
    this.clearClipboardTimers();
    this.exitConfirmOpen = false;
    this.resetDoubleBackExitState();
    PageTransitionEngine.flushActiveTransition();
    this.navBarTrans.unbind();
    Motion.endTransitionPriority('nav_intercept');
    SmartGrip.dispose();
    this.bigImgDarkSurfaceActive = false;
    SafeArea.leaveDarkSurface(this.bigImgDarkToken, Tokens.isDark, Tokens.bg);
    this.clearBigImgTimers();
    this.clearAudioExpandTimers();
    this.clearThemeSwapTimers();
    this.releaseThemeSnap();
    if (this.incomingConsumeTimer >= 0) {
      clearTimeout(this.incomingConsumeTimer);
      this.incomingConsumeTimer = -1;
    }
    if (this.incomingPushTimer >= 0) {
      clearTimeout(this.incomingPushTimer);
      this.incomingPushTimer = -1;
    }
    if (this.widgetConsumeTimer >= 0) {
      clearTimeout(this.widgetConsumeTimer);
      this.widgetConsumeTimer = -1;
    }
  }

  onPageShow(): void {
    this.resetDoubleBackExitState();
    this.reconcileSystemTheme();
    if (this.navMounted && this.incomingLinkReq !== '') {
      this.scheduleConsumeIncomingLink(0);
    }
    if (this.navMounted && this.widgetNavReq !== '') {
      this.scheduleConsumeWidgetNav(0);
    }
    if (this.navMounted && this.offlineHubNavReq !== '') {
      this.consumeOfflineHubNav();
    }
    this.scheduleClipboardLinkProbe(280);
    if (SafeArea.isInDarkSurface()) {
      SafeArea.syncSystemBar(true, '#000000', true);
    } else {
      SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg, true);
    }
  }

  private showExitConfirmDialog(): void {
    if (this.exitConfirmOpen) {
      return;
    }
    this.exitConfirmOpen = true;
    Haptics.soft();
    try {
      const opts: promptAction.ShowDialogOptions = {
        title: '退出应用',
        message: '确定要退出 BalaBala 吗？',
        buttons: [
          { text: '取消', color: Tokens.dim },
          { text: '退出', color: Tokens.accent }
        ]
      };
      this.getUIContext().getPromptAction().showDialog(opts).then((res: promptAction.ShowDialogSuccessResponse) => {
        this.exitConfirmOpen = false;
        if (res.index === 1) {
          this.performConfirmedExit();
        }
      }).catch((_e: BusinessError) => {
        this.exitConfirmOpen = false;
      });
    } catch (_err) {
      this.exitConfirmOpen = false;
      this.performConfirmedExit();
    }
  }

  private performConfirmedExit(): void {
    const ability: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ability === null) {
      return;
    }
    try {
      ability.moveAbilityToBackground().catch(() => {
        try {
          void ability.terminateSelf();
        } catch (_te) {
        }
      });
    } catch (_e) {
      try {
        void ability.terminateSelf();
      } catch (_te) {
      }
    }
  }

  private onVideoPreviewOpenTick(): void {
    if (this.videoPreviewOpenTick > 0 && VideoDetailPreview.current() !== null) {
      this.videoPreviewOpen = true;
    }
  }

  private onVideoPreviewCloseTick(): void {
    if (this.videoPreviewOpen) {
      this.videoPreviewOpen = false;
      VideoDetailPreview.clear();
    }
  }

  @Builder
  videoDetailPreviewCover() {
    VideoDetailPreviewModal({
      reqSeq: this.videoPreviewOpenTick,
      onDismiss: () => {
        this.videoPreviewOpen = false;
      }
    })
  }

  onBackPress(): boolean {
    if (!this.privacyAccepted) {
      this.resetDoubleBackExitState();
      if (this.legalSheetOpen) {
        this.legalSheetOpen = false;
        return true;
      }
      return false;
    }
    if (this.bigImgOpen || this.bigImg !== '') {
      this.resetDoubleBackExitState();
      this.closeBigImg();
      return true;
    }
    if (this.videoPreviewOpen) {
      this.resetDoubleBackExitState();
      this.videoPreviewOpen = false;
      VideoDetailPreview.clear();
      return true;
    }
    if (this.audioPlayerSheetOpen) {
      this.resetDoubleBackExitState();
      this.audioPlayerSheetOpen = false;
      return true;
    }
    if (this.stack.size() > 0) {
      this.resetDoubleBackExitState();
      return false;
    }
    const homeFallback: number = resolveFirstVisiblePrimaryTab(
      this.dockCustomOn, this.dockCapsuleItemsKey, this.listenEntryOn, this.dockBottomSlotsKey, this.dockTopItemsKey
    );
    const curTab: number = AppStorage.get<number>('shellTab') ?? homeFallback;
    if (this.tryConsumeRootSubViewBack(curTab)) {
      this.resetDoubleBackExitState();
      return true;
    }
    const cfg: AppSettings = PrefsStore.settings();
    // 对齐 PiliNara「返回时直接退出」：关闭时在非首项页签按返回先回到首个可见主页签
    if (!cfg.backExitDirect) {
      if (curTab !== homeFallback) {
        this.resetDoubleBackExitState();
        Haptics.soft();
        AppStorage.setOrCreate('shellTab', homeFallback);
        return true;
      }
    }
    // 首页（或开启「返回时直接退出」的根页）按返回/侧滑：按设置支持「确认弹框（默认）/ 连续两次侧滑退出 / 直接退出」三档
    const exitMode: ExitConfirmMode = normalizeExitConfirmMode(cfg.exitConfirmMode, cfg.exitConfirmDialog);
    const sameRootContext: boolean = curTab === this.lastRootBackTab && this.homeActiveTab === this.lastRootBackHomeTab;
    const decision: RootExitDecision = evaluateRootBackExit(
      exitMode,
      Date.now(),
      sameRootContext ? this.lastRootBackAt : 0,
      DOUBLE_BACK_EXIT_WINDOW_MS
    );
    if (decision.action === 'dialog') {
      this.resetDoubleBackExitState();
      this.showExitConfirmDialog();
      return true;
    }
    if (decision.action === 'toast_warn') {
      this.lastRootBackAt = decision.nextLastBackAt;
      this.lastRootBackTab = curTab;
      this.lastRootBackHomeTab = this.homeActiveTab;
      Haptics.soft();
      Toast.show(DOUBLE_BACK_EXIT_TOAST_TEXT, DOUBLE_BACK_EXIT_WINDOW_MS);
      return true;
    }
    this.resetDoubleBackExitState();
    Toast.dismiss();
    return false;
  }

  private handleShortcutBack(fromAltLeft: boolean): void {
    this.resetDoubleBackExitState();
    if (this.bigImgOpen || this.bigImg !== '') {
      this.closeBigImg();
      return;
    }
    if (this.audioPlayerSheetOpen) {
      this.audioPlayerSheetOpen = false;
      return;
    }
    if (KeyboardShortcuts.dispatchBack()) {
      return;
    }
    if (this.stack.size() > 0) {
      Haptics.soft();
      this.stack.pop();
      return;
    }
    const homeFallback: number = resolveFirstVisiblePrimaryTab(
      this.dockCustomOn, this.dockCapsuleItemsKey, this.listenEntryOn, this.dockBottomSlotsKey, this.dockTopItemsKey
    );
    const curTab: number = AppStorage.get<number>('shellTab') ?? homeFallback;
    if (this.tryConsumeRootSubViewBack(curTab)) {
      return;
    }
    if (!fromAltLeft) {
      if (curTab !== homeFallback) {
        Haptics.soft();
        AppStorage.setOrCreate('shellTab', homeFallback);
      }
    }
  }

  private tryConsumeRootSubViewBack(curTab: number): boolean {
    const subAction: RootSubViewBackAction = resolveRootSubViewBackAction({
      curTab: curTab,
      homeActiveTab: this.homeActiveTab,
      homeZoneTid: AppStorage.get<number>('homeZoneTid') ?? 0,
      dynSelectedMid: AppStorage.get<number>('dynSelectedMid') ?? 0,
      listenActiveSub: AppStorage.get<string>('listenActiveSub') ?? '',
      listenPlaylistDetailOpen: AppStorage.get<boolean>(StorageKeys.LISTEN_PLAYLIST_DETAIL_OPEN) ?? false,
      listenSourceDetailOpen: AppStorage.get<boolean>(StorageKeys.LISTEN_SOURCE_DETAIL_OPEN) ?? false
    });
    if (subAction === 'reset_home_zone') {
      Haptics.soft();
      AppStorage.setOrCreate('homeZoneTid', 0);
      return true;
    }
    if (subAction === 'reset_dyn_up') {
      const prevTick: number = AppStorage.get<number>('dynResetUpTick') ?? 0;
      AppStorage.setOrCreate('dynResetUpTick', Math.max(Date.now(), prevTick + 1));
      return true;
    }
    if (subAction === 'reset_listen_playlist_detail') {
      const prevTick: number = AppStorage.get<number>(StorageKeys.LISTEN_RESET_PLAYLIST_DETAIL_TICK) ?? 0;
      AppStorage.setOrCreate(StorageKeys.LISTEN_RESET_PLAYLIST_DETAIL_TICK, Math.max(Date.now(), prevTick + 1));
      return true;
    }
    if (subAction === 'reset_listen_source_detail') {
      const prevTick: number = AppStorage.get<number>(StorageKeys.LISTEN_RESET_SOURCE_DETAIL_TICK) ?? 0;
      AppStorage.setOrCreate(StorageKeys.LISTEN_RESET_SOURCE_DETAIL_TICK, Math.max(Date.now(), prevTick + 1));
      return true;
    }
    return false;
  }

  private handleShortcutSearch(): void {
    if (this.bigImgOpen || this.bigImg !== '') {
      return;
    }
    if (KeyboardShortcuts.dispatchSearchFocus()) {
      return;
    }
    HeroTransition.clearPendingSearchSource();
    Haptics.tap();
    const p: SearchRouteParam = { initialKeyword: '' };
    this.stack.pushPathByName('search', p);
  }

  private handleShortcutSettings(): void {
    if (this.bigImgOpen || this.bigImg !== '') {
      return;
    }
    try {
      const names: string[] = this.stack.getAllPathName();
      if (names.length > 0 && names[names.length - 1] === 'settings') {
        return;
      }
    } catch (_e) {
    }
    Haptics.tap();
    this.stack.pushPathByName('settings', null);
  }

  private handleShortcutTab(tabIdx: number): void {
    if (this.bigImgOpen || this.bigImg !== '') {
      this.closeBigImg();
    }
    if (this.stack.size() > 0) {
      try {
        const names: string[] = this.stack.getAllPathName();
        const topName: string = names.length > 0 ? names[names.length - 1] : '';
        if (topName === 'player' || topName === 'story') {
          return;
        }
      } catch (_e) {
      }
      this.stack.clear(true);
    }
    if (this.shellTab !== tabIdx) {
      Haptics.tick();
      AppStorage.setOrCreate('shellTab', tabIdx);
    }
  }

  private handleShortcutRefresh(): void {
    if (this.bigImgOpen || this.bigImg !== '') {
      return;
    }
    if (KeyboardShortcuts.dispatchRefresh()) {
      return;
    }
    if (this.stack.size() === 0 && this.shellTab === 0) {
      Haptics.soft();
      AppStorage.setOrCreate('appForegroundTick', Date.now());
    }
  }

  private handleBigImgStep(delta: number): void {
    if (!this.bigImgOpen || this.bigImgClosing || this.bigImgUrls.length <= 1) {
      return;
    }
    if (delta < 0) {
      if (this.bigImgIndex > 0) {
        Haptics.tick();
        this.bigImgSwiperCtrl.showPrevious();
      }
    } else if (delta > 0) {
      if (this.bigImgIndex < this.bigImgUrls.length - 1) {
        Haptics.tick();
        this.bigImgSwiperCtrl.showNext();
      }
    }
  }

  private clearBigImgPresentWatchdog(): void {
    if (this.bigImgPresentWatchdogTimer >= 0) {
      clearTimeout(this.bigImgPresentWatchdogTimer);
      this.bigImgPresentWatchdogTimer = -1;
    }
  }

  private clearBigImgTimers(): void {
    for (let i = 0; i < this.bigImgTimers.length; i++) {
      clearTimeout(this.bigImgTimers[i]);
    }
    this.bigImgTimers = [];
    if (this.bigImgHandoffTimer >= 0) {
      clearTimeout(this.bigImgHandoffTimer);
      this.bigImgHandoffTimer = -1;
    }
    if (this.bigImgSwipeGuardTimer >= 0) {
      clearTimeout(this.bigImgSwipeGuardTimer);
      this.bigImgSwipeGuardTimer = -1;
    }
    this.clearBigImgPresentWatchdog();
    if (this.bigImgDisappearCleanupTimer >= 0) {
      clearTimeout(this.bigImgDisappearCleanupTimer);
      this.bigImgDisappearCleanupTimer = -1;
    }
  }

  private armBigImgPresentWatchdog(seq: number): void {
    this.clearBigImgPresentWatchdog();
    if (this.bigImgCoverVisible) {
      return;
    }
    this.bigImgPresentWatchdogTimer = setTimeout(() => {
      this.bigImgPresentWatchdogTimer = -1;
      if (seq !== this.bigImgAnimSeq || !this.bigImgOpen || this.bigImgClosing || this.bigImgCoverVisible) {
        return;
      }
      if (!this.bigImgPresentRetried) {
        this.bigImgPresentRetried = true;
        DiagLog.record('HERO', 'big_img_cover_watchdog retry seq=' + String(seq));
        this.bigImgOpen = false;
        this.scheduleBigImgTimer(() => {
          if (seq !== this.bigImgAnimSeq || this.bigImgClosing || this.bigImg === '') {
            return;
          }
          this.bigImgOpenPendingCover = true;
          this.bigImgOpen = true;
          this.armBigImgPresentWatchdog(seq);
        }, 16);
        return;
      }
      DiagLog.record('HERO', 'big_img_cover_watchdog abort seq=' + String(seq));
      this.finalizeBigImgClosed(seq);
    }, 520);
  }

  private presentBigImgCoverAndStartAnim(
    seq: number,
    mountAction: BigImageOpenMountAction,
    startAnim: () => void
  ): void {
    if (mountAction === 'cycle_desynced') {
      DiagLog.record('HERO', 'big_img_cover_cycle_desynced seq=' + String(seq));
      this.bigImgOpenPendingCover = true;
      this.bigImgOpen = false;
      this.scheduleBigImgTimer(() => {
        if (seq !== this.bigImgAnimSeq || this.bigImgClosing) {
          return;
        }
        this.bigImgOpen = true;
        this.armBigImgPresentWatchdog(seq);
        this.scheduleBigImgTimer(() => {
          if (seq !== this.bigImgAnimSeq || this.bigImgClosing) {
            return;
          }
          startAnim();
        }, 16);
      }, 16);
      return;
    }
    this.bigImgOpenPendingCover = !this.bigImgCoverVisible;
    this.bigImgOpen = true;
    if (!this.bigImgCoverVisible) {
      this.armBigImgPresentWatchdog(seq);
    }
    this.scheduleBigImgTimer(() => {
      if (seq !== this.bigImgAnimSeq || this.bigImgClosing) {
        return;
      }
      startAnim();
    }, 16);
  }

  private scheduleBigImgTimer(fn: () => void, ms: number): void {
    const id: number = setTimeout(() => {
      const idx: number = this.bigImgTimers.indexOf(id);
      if (idx >= 0) {
        this.bigImgTimers.splice(idx, 1);
      }
      fn();
    }, ms);
    this.bigImgTimers.push(id);
  }

  private scheduleHeroToContentHandoff(seq: number, delayMs: number): void {
    if (this.bigImgHandoffTimer >= 0) {
      clearTimeout(this.bigImgHandoffTimer);
      this.bigImgHandoffTimer = -1;
    }
    this.bigImgHandoffTimer = setTimeout(() => {
      this.bigImgHandoffTimer = -1;
      if (seq !== this.bigImgAnimSeq || this.bigImgClosing || !this.bigImgOpen) {
        return;
      }
      if (!this.bigImgHeroStage) {
        return;
      }
      if (this.bigImgDragging) {
        this.scheduleHeroToContentHandoff(seq, 120);
        return;
      }
      this.bigImgContentVisible = true;
      this.scheduleBigImgTimer(() => {
        if (seq !== this.bigImgAnimSeq || this.bigImgClosing || !this.bigImgOpen || this.bigImgDragging) {
          return;
        }
        this.bigImgHeroStage = false;
      }, 16);
    }, delayMs);
  }

  private scheduleBigImgSwipeGuard(delayMs: number = 90, forceClearAnimating: boolean = false): void {
    if (this.bigImgSwipeGuardTimer >= 0) {
      clearTimeout(this.bigImgSwipeGuardTimer);
      this.bigImgSwipeGuardTimer = -1;
    }
    if (!this.bigImgSwiping) {
      return;
    }
    const seq: number = this.bigImgAnimSeq;
    this.bigImgSwipeGuardTimer = setTimeout(() => {
      this.bigImgSwipeGuardTimer = -1;
      if (seq !== this.bigImgAnimSeq) {
        return;
      }
      if (this.bigImgSwiping && (forceClearAnimating || !this.bigImgSwipeAnimating)) {
        this.bigImgSwipeAnimating = false;
        this.bigImgSwiping = false;
        this.bigImgLastSwipeEndAt = Date.now();
      }
    }, delayMs);
  }

  private resetBigImgDragImmediate(): void {
    this.bigImgDragging = false;
    this.bigImgDragX = 0;
    this.bigImgDragY = 0;
    this.bigImgDragScale = 1;
    this.bigImgBgOpacity = 1;
    this.bigImgChromeOpacity = 1;
  }

  private canTapCloseBigImg(): boolean {
    if (this.bigImgDragging || this.bigImgSwiping || this.bigImgClosing ||
      this.bigImgPinching || this.bigImgPanning || this.bigImgZoomed) {
      return false;
    }
    const now: number = Date.now();
    if ((now - this.bigImgLastDragEndAt) < 420 ||
      (now - this.bigImgLastSwipeEndAt) < 420 ||
      (now - this.bigImgLastPanEndAt) < 520) {
      return false;
    }
    return true;
  }

  private effectiveBigImgW(): number {
    return this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
  }

  private effectiveBigImgH(): number {
    return this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
  }

  private effectiveBigImgTopChromeInset(): number {
    return this.topInset + 56;
  }

  private bigImgChromeLayout(): BigImageChromeLayout {
    return resolveBigImageChromeLayout({
      winW: this.effectiveBigImgW(),
      winH: this.effectiveBigImgH(),
      bottomInset: this.bottomInset,
      cutoutBoundsRaw: this.cutoutBoundsVp,
      imageCount: this.bigImgUrls.length,
      batchCount: this.bigImgBatchCount(),
      canSwitchQuality: this.canSwitchCurBigImgQuality(),
      saving: this.savingBigImg,
      sharing: this.sharingBigImg,
      loadingHd: this.bigImgLoadingHd,
      saveMenuOpen: this.bigImgSaveMenuOpen,
      qualityMenuOpen: this.bigImgQualityMenuOpen,
      hasShareBtn: true
    });
  }

  private effectiveBigImgBottomChromeInset(): number {
    return this.bigImgChromeLayout().bottomChromeInset;
  }

  private bigImgBatchCount(): number {
    return normalizeBatchImageUrls(this.bigImgUrls).length;
  }

  private effectiveBigImgChromeOpacity(): number {
    return this.bigImgChromeHidden ? 0 : this.bigImgChromeOpacity;
  }

  private curBigImgRawUrl(): string {
    if (this.bigImgDisplayIndex >= 0 && this.bigImgDisplayIndex < this.bigImgUrls.length) {
      return this.bigImgUrls[this.bigImgDisplayIndex];
    }
    return this.viewerImgUrl !== '' ? this.viewerImgUrl : this.bigImg;
  }

  private canSwitchCurBigImgQuality(): boolean {
    return Format.canSwitchBigImgQuality(this.curBigImgRawUrl());
  }

  private isCurBigImgGif(): boolean {
    return Format.isGifImg(this.curBigImgRawUrl());
  }

  private bigImgQualityLabel(q: string): string {
    if (q === 'std') {
      return '省流';
    }
    if (q === 'hd') {
      return this.isCurBigImgGif() ? '原图' : '高清';
    }
    return '原图';
  }

  private bigImgLoadingHintText(): string {
    if (this.bigImgQuality === 'hd' && !this.isCurBigImgGif()) {
      return '正在加载高清图...';
    }
    return '正在加载原图...';
  }

  private selectBigImgQuality(nextQ: string): void {
    Haptics.tick();
    this.bigImgQualityMenuOpen = false;
    if (this.bigImgQuality === nextQ) {
      return;
    }
    this.bigImgQuality = nextQ;
    PrefsStore.saveBigImgQuality(nextQ);
    this.showViewerToast('已切换为' + this.bigImgQualityLabel(nextQ) + '预览', false);
  }

  private handleBigImgZoomChange(idx: number, zoomed: boolean, scale: number): void {
    if (idx !== this.bigImgDisplayIndex) {
      return;
    }
    this.bigImgZoomed = zoomed;
    this.bigImgCurScale = scale;
    if (zoomed && this.bigImgQualityMenuOpen) {
      this.bigImgQualityMenuOpen = false;
    }
    if (zoomed && this.bigImgSaveMenuOpen) {
      this.bigImgSaveMenuOpen = false;
    }
    if (!zoomed && this.bigImgChromeHidden) {
      this.bigImgChromeHidden = false;
    }
  }

  private handleBigImgPinchState(idx: number, pinching: boolean): void {
    if (idx !== this.bigImgDisplayIndex && pinching) {
      return;
    }
    this.bigImgPinching = pinching;
    if (pinching) {
      this.bigImgQualityMenuOpen = false;
      this.bigImgSaveMenuOpen = false;
      if (this.bigImgDragging) {
        this.resetBigImgDragImmediate();
      }
    }
  }

  private handleBigImgPanState(idx: number, panning: boolean, panY: number, vertPanned: boolean): void {
    if (idx !== this.bigImgDisplayIndex) {
      return;
    }
    if (this.bigImgPanning && !panning) {
      this.bigImgLastPanEndAt = Date.now();
    }
    this.bigImgPanning = panning;
    this.bigImgVertPanned = vertPanned;
    this.bigImgCurPanY = panY;
    if (panning) {
      this.bigImgQualityMenuOpen = false;
      this.bigImgSaveMenuOpen = false;
      if (this.bigImgDragging) {
        this.resetBigImgDragImmediate();
      }
    }
  }

  private handleBigImgLoadingState(idx: number, loading: boolean, _degraded: boolean): void {
    if (idx !== this.bigImgDisplayIndex) {
      return;
    }
    this.bigImgLoadingHd = loading;
  }

  private handleBigImgSingleTap(): void {
    if (this.bigImgClosing) {
      return;
    }
    if (this.bigImgQualityMenuOpen || this.bigImgSaveMenuOpen) {
      this.bigImgQualityMenuOpen = false;
      this.bigImgSaveMenuOpen = false;
      return;
    }
    if (this.bigImgZoomed || this.bigImgCurScale > 1.02) {
      this.bigImgChromeHidden = !this.bigImgChromeHidden;
      return;
    }
    if (this.canTapCloseBigImg()) {
      this.closeBigImg();
    }
  }

  private handleBigImgCanvasLongPress(): void {
    if (!this.bigImgOpen || this.bigImgClosing || this.bigImgDragging ||
      this.bigImgSwiping || this.bigImgHeroStage || this.savingBigImg || this.sharingBigImg) {
      return;
    }
    Haptics.long();
    this.bigImgChromeHidden = false;
    this.bigImgQualityMenuOpen = false;
    this.bigImgSaveMenuOpen = true;
  }

  private updateBigImgSelection(nextIdx: number): void {
    if (nextIdx < 0 || nextIdx >= this.bigImgUrls.length) {
      return;
    }
    if (nextIdx !== this.bigImgDisplayIndex) {
      this.bigImgDisplayIndex = nextIdx;
      this.bigImgZoomed = false;
      this.bigImgPinching = false;
      this.bigImgPanning = false;
      this.bigImgVertPanned = false;
      this.bigImgCurPanY = 0;
      this.bigImgCurScale = 1;
      this.bigImgChromeHidden = false;
      this.bigImgQualityMenuOpen = false;
      this.bigImgSaveMenuOpen = false;
      this.bigImgLoadingHd = false;
      Haptics.tick();
    }
    const nextUrl: string = this.bigImgUrls[nextIdx];
    if (nextUrl !== '' && nextUrl !== this.viewerImgUrl) {
      this.viewerImgUrl = nextUrl;
    }
    const known: BigImgNaturalSize | undefined = this.bigImgNatSizes.get(nextIdx);
    if (known !== undefined) {
      this.bigImgNatW = known.width;
      this.bigImgNatH = known.height;
    } else {
      this.bigImgNatW = 0;
      this.bigImgNatH = 0;
    }
  }

  private recordBigImgSize(idx: number, natW: number, natH: number): void {
    if (!Number.isFinite(natW) || !Number.isFinite(natH) || natW <= 0 || natH <= 0) {
      return;
    }
    const sz: BigImgNaturalSize = { width: natW, height: natH };
    this.bigImgNatSizes.set(idx, sz);
    if (idx >= 0 && idx < this.bigImgUrls.length && this.bigImgUrls[idx] !== '') {
      HeroTransition.recordImageNaturalSize(this.bigImgUrls[idx], natW, natH);
    }
    if (idx === this.bigImgDisplayIndex) {
      this.handleBigImgDecoded(natW, natH);
    }
  }

  private onBigImgViewportChange(): void {
    if (!this.bigImgOpen || this.bigImgClosing || !this.bigImgHeroMode || !this.bigImgHeroStage) {
      return;
    }
    const winW: number = this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
    const winH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
    const wRef: number = this.bigImgNatW > 0 ? this.bigImgNatW : this.bigImgBoxW;
    const hRef: number = this.bigImgNatH > 0 ? this.bigImgNatH : this.bigImgBoxH;
    const target: HeroRectVp = HeroTransition.computeImageTargetRect(wRef, hRef, winW, winH);
    this.bigImgBoxX = target.left;
    this.bigImgBoxY = target.top;
    this.bigImgBoxW = target.width;
    this.bigImgBoxH = target.height;
  }

  private onBigImgOpenTick(): void {
    if (shouldHandleBigImageOpenTick(
      this.bigImg,
      this.bigImgOpenTick,
      this.bigImgLastHandledOpenTick,
      this.bigImgOpen,
      this.bigImgClosing,
      this.bigImgCoverVisible,
      this.bigImgOpenPendingCover
    )) {
      this.bigImgLastHandledOpenTick = this.bigImgOpenTick;
      this.openBigImgViewer(this.bigImg);
    }
  }

  private onBigImgChange(): void {
    if (this.bigImg !== '') {
      this.openBigImgViewer(this.bigImg);
    } else if (!this.bigImgClosing && (this.bigImgOpen || this.bigImgCoverVisible)) {
      this.finalizeBigImgClosed(this.bigImgAnimSeq);
    }
  }

  private openBigImgViewer(url: string): void {
    const mountAction: BigImageOpenMountAction = resolveBigImageOpenMountAction(
      this.bigImgOpen,
      this.bigImgCoverVisible,
      this.bigImgOpenPendingCover
    );
    this.clearBigImgTimers();
    this.bigImgAnimSeq += 1;
    const seq: number = this.bigImgAnimSeq;
    this.bigImgPresentRetried = false;
    this.bigImgClosing = false;
    this.bigImgDragging = false;
    this.bigImgSwiping = false;
    this.bigImgSwipeAnimating = false;
    this.bigImgZoomed = false;
    this.bigImgPinching = false;
    this.bigImgPanning = false;
    this.bigImgVertPanned = false;
    this.bigImgCurPanY = 0;
    this.bigImgCurScale = 1;
    this.bigImgChromeHidden = false;
    this.bigImgQualityMenuOpen = false;
    this.bigImgSaveMenuOpen = false;
    this.bigImgLoadingHd = false;
    this.bigImgShareSeq += 1;
    this.sharingBigImg = false;
    this.sharingBigImgText = '正在准备分享原图...';
    this.bigImgQuality = PrefsStore.loadBigImgQuality();
    this.bigImgDragX = 0;
    this.bigImgDragY = 0;
    this.bigImgDragScale = 1;
    this.bigImgNatW = 0;
    this.bigImgNatH = 0;
    this.bigImgNatSizes.clear();
    this.bigImgHeroOpenStarted = false;

    const winW: number = this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
    const winH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
    const snap: BigImageOpenSnapshot | null = HeroTransition.consumePendingBigImage(url);
    if (snap !== null && snap.openTick !== undefined && snap.openTick > 0) {
      this.bigImgLastHandledOpenTick = snap.openTick;
    }
    this.bigImgSource = snap;

    const urls: string[] = (snap !== null && snap.urls.length > 0) ? snap.urls.slice() : [url];
    const startIdx: number = (snap !== null && snap.initialIndex >= 0 && snap.initialIndex < urls.length)
      ? snap.initialIndex
      : 0;
    this.bigImgSessionId = seq;
    this.bigImgUrls = urls;
    this.bigImgIndex = startIdx;
    this.bigImgDisplayIndex = startIdx;
    this.viewerImgUrl = urls[startIdx];
    const cachedStartSz: BigImageSizeEntry | null = HeroTransition.getCachedImageNaturalSize(urls[startIdx]);
    if (cachedStartSz !== null) {
      this.bigImgNatW = cachedStartSz.width;
      this.bigImgNatH = cachedStartSz.height;
      this.bigImgNatSizes.set(startIdx, { width: cachedStartSz.width, height: cachedStartSz.height });
    }

    const useHero: boolean = HeroTransition.isEnabled() && snap !== null && snap.rect !== null;
    this.bigImgHeroMode = useHero;
    this.bigImgHeroStage = useHero;
    this.bigImgContentVisible = !useHero;
    this.bigImgDarkSurfaceActive = true;
    SafeArea.enterDarkSurface(this.bigImgDarkToken);

    if (useHero && snap !== null && snap.rect !== null) {
      const r: HeroRectVp = snap.rect;
      this.bigImgBoxX = r.left;
      this.bigImgBoxY = r.top;
      this.bigImgBoxW = r.width;
      this.bigImgBoxH = r.height;
      this.bigImgBoxRadius = snap.radiusVp;
      this.bigImgBgOpacity = 0;
      this.bigImgChromeOpacity = 0;
      this.bigImgFadeScale = 1;
      this.bigImgFadeAlpha = 1;

      const initTarget: HeroRectVp = (this.bigImgNatW > 0 && this.bigImgNatH > 0)
        ? HeroTransition.computeImageTargetRect(this.bigImgNatW, this.bigImgNatH, winW, winH)
        : HeroTransition.computeImageTargetRect(r.width, r.height, winW, winH);
      this.presentBigImgCoverAndStartAnim(seq, mountAction, () => {
        this.bigImgHeroOpenStarted = true;
        const finalTarget: HeroRectVp = (this.bigImgNatW > 0 && this.bigImgNatH > 0)
          ? HeroTransition.computeImageTargetRect(this.bigImgNatW, this.bigImgNatH, winW, winH)
          : initTarget;
        try {
          Motion.beginTransitionPriority('big_img', Motion.scaleDuration(420, undefined, 200));
          this.getUIContext().animateTo({
            curve: HeroTransition.imageOpenSpringFor(),
            expectedFrameRateRange: Motion.highPriorityFrameRate()
          }, () => {
            this.bigImgBoxX = finalTarget.left;
            this.bigImgBoxY = finalTarget.top;
            this.bigImgBoxW = finalTarget.width;
            this.bigImgBoxH = finalTarget.height;
            this.bigImgBoxRadius = 0;
          });
          this.getUIContext().animateTo({
            duration: Motion.scaleDuration(220, undefined, 85),
            curve: Motion.smoothDecelFor(),
            expectedFrameRateRange: Motion.highPriorityFrameRate()
          }, () => {
            this.bigImgBgOpacity = 1;
          });
          this.getUIContext().animateTo({
            duration: Motion.scaleDuration(200, undefined, 75),
            delay: Motion.scaleDelay(85),
            curve: Motion.std
          }, () => {
            this.bigImgChromeOpacity = 1;
          });
        } catch (_e) {
          Motion.endTransitionPriority('big_img');
          this.bigImgBoxX = finalTarget.left;
          this.bigImgBoxY = finalTarget.top;
          this.bigImgBoxW = finalTarget.width;
          this.bigImgBoxH = finalTarget.height;
          this.bigImgBoxRadius = 0;
          this.bigImgBgOpacity = 1;
          this.bigImgChromeOpacity = 1;
        }
        this.scheduleHeroToContentHandoff(seq, Motion.scaleDuration(290, undefined, 130));
      });
    } else {
      this.bigImgBoxX = 0;
      this.bigImgBoxY = 0;
      this.bigImgBoxW = winW;
      this.bigImgBoxH = winH;
      this.bigImgBoxRadius = 0;
      this.bigImgBgOpacity = 0;
      this.bigImgChromeOpacity = 0;
      this.bigImgFadeScale = 0.94;
      this.bigImgFadeAlpha = 0;

      this.presentBigImgCoverAndStartAnim(seq, mountAction, () => {
        try {
          this.getUIContext().animateTo({
            duration: Motion.scaleDuration(210, undefined, 80),
            curve: Motion.smoothDecelFor(),
            expectedFrameRateRange: Motion.highPriorityFrameRate()
          }, () => {
            this.bigImgBgOpacity = 1;
            this.bigImgChromeOpacity = 1;
            this.bigImgFadeScale = 1;
            this.bigImgFadeAlpha = 1;
          });
        } catch (_e) {
          this.bigImgBgOpacity = 1;
          this.bigImgChromeOpacity = 1;
          this.bigImgFadeScale = 1;
          this.bigImgFadeAlpha = 1;
        }
      });
    }
  }

  private handleBigImgDecoded(natW: number, natH: number): void {
    if (!Number.isFinite(natW) || !Number.isFinite(natH) || natW <= 0 || natH <= 0) {
      return;
    }
    const sz: BigImgNaturalSize = { width: natW, height: natH };
    this.bigImgNatSizes.set(this.bigImgDisplayIndex, sz);
    if (this.bigImgNatW === natW && this.bigImgNatH === natH) {
      return;
    }
    this.bigImgNatW = natW;
    this.bigImgNatH = natH;
    const curRawUrl: string = this.curBigImgRawUrl();
    if (curRawUrl !== '') {
      HeroTransition.recordImageNaturalSize(curRawUrl, natW, natH);
    }
    if (!this.bigImgHeroMode || !this.bigImgHeroStage || !this.bigImgHeroOpenStarted ||
      this.bigImgClosing || this.bigImgDragging || !this.bigImgOpen) {
      return;
    }
    const seq: number = this.bigImgAnimSeq;
    // 异步延后一拍更新状态，避免命中缓存时在 onComplete 同步构建期修改 @State
    this.scheduleBigImgTimer(() => {
      if (seq !== this.bigImgAnimSeq || !this.bigImgHeroStage || !this.bigImgHeroOpenStarted ||
        this.bigImgClosing || this.bigImgDragging || !this.bigImgOpen) {
        return;
      }
      const winW: number = this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
      const winH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
      const target: HeroRectVp = HeroTransition.computeImageTargetRect(natW, natH, winW, winH);
      if (!shouldRetargetHeroImageBox(
        this.bigImgBoxX,
        this.bigImgBoxY,
        this.bigImgBoxW,
        this.bigImgBoxH,
        this.bigImgBoxRadius,
        target.left,
        target.top,
        target.width,
        target.height,
        this.bigImgHeroOpenStarted
      )) {
        return;
      }
      try {
        this.getUIContext().animateTo({
          curve: HeroTransition.imageOpenSpringFor(),
          expectedFrameRateRange: Motion.highPriorityFrameRate()
        }, () => {
          this.bigImgBoxX = target.left;
          this.bigImgBoxY = target.top;
          this.bigImgBoxW = target.width;
          this.bigImgBoxH = target.height;
          this.bigImgBoxRadius = 0;
        });
      } catch (_e) {
        this.bigImgBoxX = target.left;
        this.bigImgBoxY = target.top;
        this.bigImgBoxW = target.width;
        this.bigImgBoxH = target.height;
      }
      if (this.bigImgHandoffTimer >= 0) {
        this.scheduleHeroToContentHandoff(seq, 240);
      }
    }, 0);
  }

  private finalizeBigImgClosed(seq: number): void {
    if (seq !== this.bigImgAnimSeq) {
      return;
    }
    Motion.endTransitionPriority('big_img');
    this.clearBigImgTimers();
    this.bigImgOpenPendingCover = false;
    this.bigImgPresentRetried = false;
    this.bigImgClosing = false;
    this.bigImgDragging = false;
    this.bigImgSwiping = false;
    this.bigImgSwipeAnimating = false;
    this.bigImgOpen = false;
    this.bigImg = '';
    this.bigImgGeoId = '';
    this.viewerImgUrl = '';
    if (this.bigImgUrls.length > 0) {
      this.bigImgUrls = [];
    }
    this.bigImgIndex = 0;
    this.bigImgDisplayIndex = 0;
    this.bigImgHeroStage = false;
    this.bigImgContentVisible = false;
    this.bigImgZoomed = false;
    this.bigImgPinching = false;
    this.bigImgPanning = false;
    this.bigImgVertPanned = false;
    this.bigImgCurPanY = 0;
    this.bigImgCurScale = 1;
    this.bigImgChromeHidden = false;
    this.bigImgQualityMenuOpen = false;
    this.bigImgSaveMenuOpen = false;
    this.bigImgLoadingHd = false;
    this.bigImgShareSeq += 1;
    this.sharingBigImg = false;
    this.sharingBigImgText = '正在准备分享原图...';
    this.bigImgSource = null;
    this.bigImgNatW = 0;
    this.bigImgNatH = 0;
    this.bigImgNatSizes.clear();
    this.bigImgHeroOpenStarted = false;
    this.bigImgDragX = 0;
    this.bigImgDragY = 0;
    this.bigImgDragScale = 1;
    this.bigImgDarkSurfaceActive = false;
    SafeArea.leaveDarkSurface(this.bigImgDarkToken, Tokens.isDark, Tokens.bg);
  }

  private onBigImgCloseReq(): void {
    if (this.bigImgOpen || this.bigImg !== '') {
      this.closeBigImg();
    }
  }

  private systemDark(): boolean {
    return AppStorage.get<boolean>('sysDark') === true;
  }

  private clearThemeSwapTimers(): void {
    for (let i = 0; i < this.themeSwapTimers.length; i++) {
      clearTimeout(this.themeSwapTimers[i]);
    }
    this.themeSwapTimers = [];
    this.themeSwapPending = false;
    this.themeSwapTargetMode = '';
  }

  private releaseThemeSnap(): void {
    if (this.themeVeilSnap !== null) {
      const old: image.PixelMap = this.themeVeilSnap;
      this.themeVeilSnap = null;
      try {
        void old.release();
      } catch (_e) {
      }
    }
  }

  /** Agent Mobile 同款 4 帧 GPU 快照深浅主题平滑溶解切换 */
  private performThemeSwitch(mode: string, sysDark: boolean, trustSysDark: boolean): void {
    this.themeMode = mode;
    const prevDark: boolean = Tokens.isDark;
    const prevBg: string = Tokens.bg;
    const nextDark: boolean = resolveDark(mode, sysDark);
    const inBackground: boolean = AppStorage.get<boolean>(StorageKeys.APP_IN_BACKGROUND) === true;
    const action: ThemeSwitchAction = decideThemeSwitchAction(
      prevDark,
      nextDark,
      inBackground,
      this.themeSwapPending,
      this.themeSwapTargetMode,
      this.themeSwapTargetDark,
      mode
    );
    if (action === 'skip_inflight') {
      return;
    }
    if (action === 'noop_apply' || action === 'apply_immediate') {
      const hadPendingRev: boolean = this.themeSwapRevPending;
      this.themeSwapRevPending = false;
      if (this.themeSwapPending || this.themeVeilOn || this.themeSwapTimers.length > 0) {
        this.themeSwapSeq += 1;
        this.clearThemeSwapTimers();
        this.themeSwapPending = false;
        this.themeVeilOn = false;
        this.themeVeilOpacity = 0;
        this.releaseThemeSnap();
      }
      const changed: boolean = applyTheme(mode, sysDark, trustSysDark, false);
      if (shouldFlushDeferredThemeRev(hadPendingRev, changed)) {
        bumpThemeRevNow();
        SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg, true);
      }
      return;
    }
    this.themeSwapSeq += 1;
    const seq: number = this.themeSwapSeq;
    this.clearThemeSwapTimers();
    this.releaseThemeSnap();
    this.themeSwapRevPending = false;
    this.themeSwapPending = true;
    this.themeSwapTargetMode = mode;
    this.themeSwapTargetDark = nextDark;
    this.themeVeilBg = prevBg;
    try {
      this.themeVeilSnap = this.getUIContext().getComponentSnapshot().getSync('balabala_theme_root', {
        waitUntilRenderFinished: false
      });
    } catch (_e) {
      this.themeVeilSnap = null;
    }
    this.themeVeilOpacity = 1;
    this.themeVeilOn = true;
    markThemeTransition(1100);

    const t1: number = setTimeout(() => {
      if (seq !== this.themeSwapSeq) {
        return;
      }
      if (applyTheme(mode, sysDark, trustSysDark, true)) {
        this.themeSwapRevPending = true;
      }
    }, 16);
    this.themeSwapTimers.push(t1);

    const t2: number = setTimeout(() => {
      if (seq !== this.themeSwapSeq) {
        return;
      }
      this.themeSwapRevPending = false;
      bumpThemeRevNow();
      SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg, true);
    }, 76);
    this.themeSwapTimers.push(t2);

    const t3: number = setTimeout(() => {
      if (seq !== this.themeSwapSeq) {
        return;
      }
      try {
        this.getUIContext().animateTo({ duration: 260, curve: Curve.EaseInOut }, () => {
          this.themeVeilOpacity = 0;
        });
      } catch (_e) {
        this.themeVeilOpacity = 0;
      }
    }, 140);
    this.themeSwapTimers.push(t3);

    const t4: number = setTimeout(() => {
      if (seq !== this.themeSwapSeq) {
        return;
      }
      this.themeSwapPending = false;
      this.themeSwapTargetMode = '';
      this.themeVeilOn = false;
      this.themeVeilOpacity = 0;
      this.releaseThemeSnap();
      SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg, true);
    }, 430);
    this.themeSwapTimers.push(t4);
  }

  private onSysConfigTick(): void {
    const curMode: string = normalizeThemeMode(AppStorage.get<string>('themeMode') ?? this.themeMode);
    if (this.themeMode !== curMode) {
      this.themeMode = curMode;
    }
    const sysDarkNow: boolean = this.systemDark();
    if (curMode !== THEME_AUTO) {
      return;
    }
    if (resolveDark(curMode, sysDarkNow) !== Tokens.isDark || this.themeSwapPending) {
      this.performThemeSwitch(curMode, sysDarkNow, true);
    }
  }

  private clearClipboardTimers(): void {
    if (this.clipboardProbeTimer >= 0) {
      clearTimeout(this.clipboardProbeTimer);
      this.clipboardProbeTimer = -1;
    }
    if (this.clipboardHideTimer >= 0) {
      clearTimeout(this.clipboardHideTimer);
      this.clipboardHideTimer = -1;
    }
  }

  private dismissClipboardBanner(): void {
    if (this.clipboardHideTimer >= 0) {
      clearTimeout(this.clipboardHideTimer);
      this.clipboardHideTimer = -1;
    }
    if (this.clipboardBannerChangeCount > 0) {
      ClipboardLinkDetector.markChangeCountHandled(this.clipboardBannerChangeCount);
    }
    if (this.clipboardBannerChangeCount !== 0) {
      this.clipboardBannerChangeCount = 0;
    }
    if (this.clipboardBannerCandidate !== '') {
      this.clipboardBannerCandidate = '';
    }
    if (this.clipboardBannerKindLabel !== '') {
      this.clipboardBannerKindLabel = '';
    }
    if (this.clipboardBannerPreview !== '') {
      this.clipboardBannerPreview = '';
    }
    if (this.clipboardBannerFromBiliOfficial) {
      this.clipboardBannerFromBiliOfficial = false;
    }
  }

  private onClipboardLinkPromptChanged(): void {
    if (!this.clipboardLinkPromptOn) {
      this.dismissClipboardBanner();
      return;
    }
    if (normalizeClipboardLinkPromptScope(this.clipboardLinkPromptScope) === CLIPBOARD_LINK_PROMPT_SCOPE_STRICT &&
      this.clipboardBannerChangeCount > 0 && this.clipboardBannerCandidate === '' && !this.clipboardBannerFromBiliOfficial) {
      this.dismissClipboardBanner();
    }
  }

  private scheduleClipboardLinkProbe(delayMs: number): void {
    if (this.pageDisposed || !this.privacyAccepted) {
      return;
    }
    if (this.clipboardProbeTimer >= 0) {
      clearTimeout(this.clipboardProbeTimer);
      this.clipboardProbeTimer = -1;
    }
    const seq: number = ++this.clipboardProbeSeq;
    this.clipboardProbeTimer = setTimeout(() => {
      this.clipboardProbeTimer = -1;
      void this.runClipboardLinkProbe(seq);
    }, delayMs);
  }

  private async runClipboardLinkProbe(seq: number): Promise<void> {
    await Motion.awaitTransitionSettle(960);
    if (PageTransitionEngine.isTransitionInFlight()) {
      await new Promise<void>((resolve) => {
        setTimeout(() => {
          resolve();
        }, 320);
      });
    }
    if (this.pageDisposed || seq !== this.clipboardProbeSeq || !this.privacyAccepted) {
      return;
    }
    const cfg = PrefsStore.settings();
    const preDepth: number = AppStorage.get<number>('navStackDepth') ?? 0;
    const prePlayerActive: boolean = AppStorage.get<boolean>('playerRouteActive') === true;
    if (!cfg.openBiliLinks || !cfg.clipboardLinkPrompt || preDepth > 0 || prePlayerActive ||
      this.bigImgOpen || this.audioPlayerSheetOpen || this.videoPreviewOpen) {
      return;
    }
    const probe: ClipboardProbeResult = await ClipboardLinkDetector.probeClipboardPrompt(
      normalizeClipboardLinkPromptScope(cfg.clipboardLinkPromptScope)
    );
    const foundCount: number = probe.changeCount;
    if (this.pageDisposed || seq !== this.clipboardProbeSeq || foundCount <= 0) {
      return;
    }
    const curCfg = PrefsStore.settings();
    const curDepth: number = AppStorage.get<number>('navStackDepth') ?? 0;
    const curPlayerActive: boolean = AppStorage.get<boolean>('playerRouteActive') === true;
    const shouldShow: boolean = shouldShowClipboardLinkPrompt({
      openBiliLinks: curCfg.openBiliLinks,
      clipboardLinkPrompt: curCfg.clipboardLinkPrompt,
      hasData: true,
      hasUrlPattern: true,
      changeCount: foundCount,
      lastHandledChangeCount: ClipboardLinkDetector.getLastHandledChangeCount(),
      navStackDepth: curDepth,
      playerRouteActive: curPlayerActive,
      bigImgOpen: this.bigImgOpen,
      audioPlayerSheetOpen: this.audioPlayerSheetOpen,
      videoPreviewOpen: this.videoPreviewOpen
    });
    if (!shouldShow) {
      return;
    }
    // 展示即消费并持久化 changeCount，避免超时自动收起、进出子页或冷重启后对同一条链接反复弹窗
    ClipboardLinkDetector.markChangeCountHandled(foundCount);
    this.clipboardBannerCandidate = probe.verifiedMatch !== null ? probe.verifiedMatch.candidate : '';
    this.clipboardBannerKindLabel = probe.verifiedMatch !== null ? probe.verifiedMatch.kindLabel : '';
    this.clipboardBannerPreview = probe.verifiedMatch !== null ? probe.verifiedMatch.preview : '';
    this.clipboardBannerFromBiliOfficial = probe.fromBiliOfficial === true;
    this.clipboardBannerChangeCount = foundCount;
    if (this.clipboardHideTimer >= 0) {
      clearTimeout(this.clipboardHideTimer);
      this.clipboardHideTimer = -1;
    }
    this.clipboardHideTimer = setTimeout(() => {
      this.clipboardHideTimer = -1;
      this.dismissClipboardBanner();
    }, CLIPBOARD_BANNER_AUTO_HIDE_MS);
  }

  private onAppForegroundResumeTick(): void {
    this.reconcileSystemTheme();
    this.scheduleClipboardLinkProbe(280);
  }

  private reconcileSystemTheme(): void {
    const curMode: string = normalizeThemeMode(AppStorage.get<string>('themeMode') ?? this.themeMode);
    if (this.themeMode !== curMode) {
      this.themeMode = curMode;
    }
    if (curMode !== THEME_AUTO) {
      return;
    }
    try {
      const cfg: Configuration = AppCtx.ability().config;
      if (cfg.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK ||
        cfg.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) {
        const isDark: boolean = cfg.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
        AppStorage.setOrCreate('sysDark', isDark);
        if (isDark !== Tokens.isDark || this.themeSwapPending) {
          this.performThemeSwitch(curMode, isDark, true);
        }
      }
    } catch (_e) {
    }
  }

  private onThemeReq(): void {
    const raw: string = this.themeReq;
    if (raw === '') {
      return;
    }
    const bar: number = raw.indexOf('|');
    const mode: string = bar > 0 ? raw.substring(0, bar) : raw;
    if (mode !== '') {
      this.performThemeSwitch(mode, this.systemDark(), false);
    }
  }

  private finishLaunchSplash(): void {
    LaunchCoverChoreoCoordinator.revealAllAndReset();
    this.launchSplashActive = false;
    releaseLaunchSplashIcon(this.launchSplashIcon);
    this.launchSplashIcon = null;
  }

  private dismissLaunchSplashImmediately(): void {
    if (this.launchSplashActive) {
      this.launchSplashForceDismissTick += 1;
      this.finishLaunchSplash();
    }
  }

  private onLaunchSplashPreviewTick(): void {
    if (this.launchSplashPreviewTick <= 0 || this.launchSplashPreviewTick === this.lastLaunchSplashPreviewTick) {
      return;
    }
    this.lastLaunchSplashPreviewTick = this.launchSplashPreviewTick;
    if (this.launchSplashActive) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    const prepared: PreparedLaunchSplashIcon | null = resolveLaunchSplashIconSync(
      AppCtx.abilityOrNull(),
      cfg.launchSplashIconMode,
      cfg.appIcon,
      112,
      true,
      this.themeDark
    );
    if (prepared === null) {
      return;
    }
    releaseLaunchSplashIcon(this.launchSplashIcon);
    this.launchSplashIcon = prepared;
    this.launchSplashActive = true;
  }

  private onIncomingLink(): void {
    if (this.incomingLinkReq !== '') {
      this.dismissLaunchSplashImmediately();
    }
    if (this.navMounted && this.incomingLinkReq !== '') {
      this.scheduleConsumeIncomingLink(0);
    }
  }

  private onWidgetNavReq(): void {
    if (this.widgetNavReq !== '') {
      this.dismissLaunchSplashImmediately();
    }
    if (this.navMounted && this.widgetNavReq !== '') {
      this.scheduleConsumeWidgetNav(0);
    }
  }

  private onOfflineHubNavReq(): void {
    if (this.offlineHubNavReq !== '') {
      this.dismissLaunchSplashImmediately();
    }
    if (this.navMounted && this.offlineHubNavReq !== '') {
      this.consumeOfflineHubNav();
    }
  }

  private consumeOfflineHubNav(): void {
    if (!this.navMounted || this.offlineHubNavReq === '') {
      return;
    }
    this.offlineHubNavReq = '';
    if (this.bigImgOpen || this.bigImg !== '') {
      this.closeBigImg();
    }
    HeroTransition.clearPendingPlayerSource();
    this.pushWidgetSubRoute('hub_offline', null);
  }

  private scheduleConsumeWidgetNav(delayMs: number): void {
    if (this.widgetConsumeTimer >= 0) {
      clearTimeout(this.widgetConsumeTimer);
      this.widgetConsumeTimer = -1;
    }
    this.widgetConsumeTimer = setTimeout(() => {
      this.widgetConsumeTimer = -1;
      this.consumeWidgetNav();
    }, delayMs);
  }

  private pushWidgetSubRoute(routeName: string, param: Object | null): void {
    const names: string[] = this.stack.getAllPathName();
    const topName: string = names.length > 0 ? names[names.length - 1] : '';
    if (topName === routeName) {
      if (routeName === 'search') {
        this.stack.pop(false);
        this.stack.pushPathByName(routeName, param);
      }
      return;
    }
    this.stack.pushPathByName(routeName, param);
  }

  private consumeWidgetNav(): void {
    if (!this.navMounted) {
      return;
    }
    const raw: string = this.widgetNavReq;
    if (raw === '') {
      return;
    }
    this.widgetNavReq = '';
    let act: WidgetRouterAction | null = null;
    try {
      act = JSON.parse(raw) as WidgetRouterAction;
    } catch (_e) {
      DiagLog.record('WIDGET', 'parse widgetNavReq failed');
      return;
    }
    if (act === null || typeof act.action !== 'string' || act.action === '') {
      return;
    }
    if (this.bigImgOpen || this.bigImg !== '') {
      this.closeBigImg();
    }
    if (this.audioPlayerSheetOpen || this.audioCoverMounted) {
      this.closeAudioPlayerImmediate();
    }
    if (InAppPipManager.isActive()) {
      InAppPipManager.close();
    }
    HeroTransition.clearPendingPlayerSource();

    if (act.action === WIDGET_ACTION_VIDEO && act.bvid !== '') {
      const safeCid: number = Number.isFinite(act.cid) && act.cid > 0 ? Math.floor(act.cid) : 0;
      PlayPreloadCache.warmVideo(act.bvid, safeCid);
      const p: PlayerRouteParam = {
        bvid: act.bvid,
        aid: act.aid > 0 ? Math.floor(act.aid) : 0,
        cid: safeCid,
        title: act.title !== '' ? act.title : act.bvid,
        cover: '',
        ownerName: act.ownerName,
        ownerMid: 0,
        ownerFace: '',
        duration: 0
      };
      this.pushIncomingPlayerRoute(p);
      return;
    }
    if (act.action === WIDGET_ACTION_SEARCH) {
      const searchParam: SearchRouteParam = { initialKeyword: act.keyword };
      this.pushWidgetSubRoute('search', searchParam);
      return;
    }
    if (act.action === WIDGET_ACTION_TAB_DYNAMIC) {
      this.stack.clear(false);
      this.shellTab = 1;
      return;
    }
    if (act.action === WIDGET_ACTION_TAB_HOME) {
      this.stack.clear(false);
      this.shellTab = 0;
      return;
    }
    if (act.action === WIDGET_ACTION_WATCH_LATER) {
      this.pushWidgetSubRoute('watch_later', null);
      return;
    }
    if (act.action === WIDGET_ACTION_HISTORY) {
      this.pushWidgetSubRoute('history', null);
      return;
    }
    if (act.action === WIDGET_ACTION_FAVORITES) {
      this.pushWidgetSubRoute('favorites', null);
    }
  }

  private scheduleConsumeIncomingLink(delayMs: number): void {
    if (this.incomingConsumeTimer >= 0) {
      clearTimeout(this.incomingConsumeTimer);
      this.incomingConsumeTimer = -1;
    }
    this.incomingConsumeTimer = setTimeout(() => {
      this.incomingConsumeTimer = -1;
      this.consumeIncomingLink();
    }, delayMs);
  }

  private pushIncomingPlayerRoute(p: PlayerRouteParam): void {
    if (this.incomingPushTimer >= 0) {
      clearTimeout(this.incomingPushTimer);
      this.incomingPushTimer = -1;
    }
    const allNames: string[] = this.stack.getAllPathName();
    const topName: string = allNames.length > 0 ? allNames[allNames.length - 1] : '';
    if (topName === 'player' || topName === 'story') {
      // 热启动连续唤起新视频时先平滑卸载旧播放页，避免旧页 aboutToDisappear 覆盖新页屏幕常亮与旋转状态
      this.stack.pop(false);
      this.incomingPushTimer = setTimeout(() => {
        this.incomingPushTimer = -1;
        pushFreshPlayerRoute(this.stack, p);
      }, 32);
    } else {
      pushFreshPlayerRoute(this.stack, p);
    }
  }

  private consumeIncomingLink(): void {
    if (!this.navMounted) {
      return;
    }
    const raw: string = this.incomingLinkReq;
    if (raw === '') {
      return;
    }
    this.incomingLinkReq = '';
    let payload: IncomingLinkPayload | null = null;
    try {
      payload = JSON.parse(raw) as IncomingLinkPayload;
    } catch (_e) {
      DiagLog.record('LINK', 'parse incomingLinkReq failed');
      return;
    }
    if (payload === null || payload.link === undefined || payload.link === null) {
      return;
    }
    const link: ParsedBiliLink = payload.link;
    if (this.bigImgOpen || this.bigImg !== '') {
      this.closeBigImg();
    }
    if (InAppPipManager.isActive()) {
      InAppPipManager.close();
    }
    HeroTransition.clearPendingPlayerSource();

    if (link.kind === 'video' && link.bvid !== '') {
      const safeCid: number = Number.isFinite(link.cid) && link.cid > 0 ? Math.floor(link.cid) : 0;
      const safePage: number = Number.isFinite(link.pageIndex) && link.pageIndex > 1 ? Math.floor(link.pageIndex) : 0;
      const safeStart: number = Number.isFinite(link.startMs) && link.startMs > 0 ? Math.floor(link.startMs) : 0;
      if (safeCid > 0 || safePage <= 1) {
        PlayPreloadCache.warmVideo(link.bvid, safeCid);
      }
      const p: PlayerRouteParam = {
        bvid: link.bvid,
        aid: link.aid > 0 ? link.aid : 0,
        cid: safeCid,
        title: link.bvid,
        cover: '',
        ownerName: '',
        ownerMid: 0,
        ownerFace: '',
        duration: 0,
        startMs: safeStart > 0 ? safeStart : undefined,
        pageIndex: safePage > 1 ? safePage : undefined
      };
      this.pushIncomingPlayerRoute(p);
    } else if (link.kind === 'bangumi' && (link.epId > 0 || link.seasonId > 0)) {
      const safeSid: number = link.seasonId > 0 ? Math.floor(link.seasonId) : 0;
      const safeEp: number = link.epId > 0 ? Math.floor(link.epId) : 0;
      const safeStart: number = Number.isFinite(link.startMs) && link.startMs > 0 ? Math.floor(link.startMs) : 0;
      PlayPreloadCache.warmBangumi(safeSid, safeEp, false);
      const p: PlayerRouteParam = {
        bvid: '',
        aid: 0,
        cid: 0,
        title: safeEp > 0 ? ('番剧 ep' + safeEp) : ('番剧 ss' + safeSid),
        cover: '',
        ownerName: '',
        ownerMid: 0,
        ownerFace: '',
        duration: 0,
        startMs: safeStart > 0 ? safeStart : undefined,
        isBangumi: true,
        seasonId: safeSid > 0 ? safeSid : undefined,
        epId: safeEp > 0 ? safeEp : undefined
      };
      this.pushIncomingPlayerRoute(p);
    } else if (link.kind === 'live' && link.roomId > 0) {
      const rid: number = Math.floor(link.roomId);
      const p: PlayerRouteParam = {
        bvid: '',
        aid: rid,
        cid: rid,
        title: '直播间 ' + rid,
        cover: '',
        ownerName: '',
        ownerMid: 0,
        ownerFace: '',
        duration: 0,
        isLive: true,
        roomId: rid
      };
      this.pushIncomingPlayerRoute(p);
    } else if (link.kind === 'space' && link.mid > 0) {
      const upParam: UpSpaceRouteParam = {
        mid: Math.floor(link.mid),
        name: 'UID ' + Math.floor(link.mid),
        face: ''
      };
      this.stack.pushPathByName('up_space', upParam);
    } else if ((link.kind === 'article' || link.kind === 'opus') && link.articleId !== '') {
      const artParam: ArticleDetailRouteParam = {
        id: link.articleId,
        isOpus: link.kind === 'opus'
      };
      this.stack.pushPathByName('article_detail', artParam);
    } else if (link.kind === 'dynamic' && (link.dynamicId ?? '') !== '') {
      const dynParam: DynamicDetailRouteParam = {
        item: BiliLinkNavigator.buildSeedDynamic(link.dynamicId ?? '', '')
      };
      this.stack.pushPathByName('dynamic_detail', dynParam);
    } else if (link.kind === 'lottery' || link.kind === 'upower_qa' || link.kind === 'upower' ||
      link.kind === 'music_detail') {
      const targetUrl: string = (link.webUrl !== undefined && link.webUrl !== '') ? link.webUrl : link.sourceUri;
      if (targetUrl !== '') {
        const webTitle: string = link.kind === 'lottery'
          ? '互动抽奖'
          : (link.kind === 'music_detail'
            ? '音乐详情'
            : (link.kind === 'upower_qa'
              ? ((link.qaId !== undefined && link.qaId !== '') ? '充电专属问答详情' : '充电专属问答')
              : '充电专属'));
        const webParam: WebRouteParam = {
          url: targetUrl,
          title: webTitle,
          upMid: link.mid > 0 ? Math.floor(link.mid) : undefined,
          qaId: (link.qaId !== undefined && link.qaId !== '') ? link.qaId : undefined
        };
        this.stack.pushPathByName('web_view', webParam);
      }
    }
  }

  private resolveBigImgReturnRect(): HeroRectVp | null {
    const snap: BigImageOpenSnapshot | null = this.bigImgSource;
    if (!this.bigImgHeroMode || !HeroTransition.isEnabled() || snap === null || snap.rect === null) {
      return null;
    }
    const curW: number = this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
    const curH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
    if (Math.abs(curW - snap.winW) > 6 || Math.abs(curH - snap.winH) > 6) {
      return null;
    }
    const curIdx: number = this.bigImgDisplayIndex;
    let targetNodeId: string = '';
    if (curIdx >= 0 && curIdx < snap.nodeIds.length) {
      targetNodeId = snap.nodeIds[curIdx];
    } else if (curIdx === snap.initialIndex) {
      targetNodeId = snap.nodeId;
    }
    if (targetNodeId !== '') {
      const live: HeroRectVp | null = HeroTransition.measureRectById(this.getUIContext(), targetNodeId);
      if (live !== null) {
        if (snap.clipNodeId !== undefined && snap.clipNodeId !== '') {
          const clipRect: HeroRectVp | null = HeroTransition.measureRectById(this.getUIContext(), snap.clipNodeId);
          if (clipRect !== null) {
            const tol: number = 6;
            const outOfClip: boolean =
              live.left < clipRect.left - tol ||
              live.left + live.width > clipRect.left + clipRect.width + tol ||
              live.top < clipRect.top - tol ||
              live.top + live.height > clipRect.top + clipRect.height + tol;
            if (outOfClip) {
              return null;
            }
          }
        }
        return live;
      }
    }
    if (curIdx === snap.initialIndex) {
      return snap.rect;
    }
    return null;
  }

  private runHeroCloseAnim(seq: number, retRect: HeroRectVp, retRadius: number): void {
    if (seq !== this.bigImgAnimSeq) {
      return;
    }
    this.bigImgContentVisible = false;
    const closeDur: number = Motion.scaleDuration(250, undefined, 95);
    Motion.beginTransitionPriority('big_img', closeDur + 120);
    try {
      this.getUIContext().animateTo({
        duration: closeDur,
        curve: HeroTransition.playerCloseCurveFor(),
        expectedFrameRateRange: Motion.highPriorityFrameRate(),
        onFinish: () => {
          this.finalizeBigImgClosed(seq);
        }
      }, () => {
        this.bigImgBoxX = retRect.left;
        this.bigImgBoxY = retRect.top;
        this.bigImgBoxW = retRect.width;
        this.bigImgBoxH = retRect.height;
        this.bigImgBoxRadius = retRadius;
        this.bigImgDragX = 0;
        this.bigImgDragY = 0;
        this.bigImgDragScale = 1;
        this.bigImgBgOpacity = 0;
        this.bigImgChromeOpacity = 0;
      });
    } catch (_e) {
      this.finalizeBigImgClosed(seq);
    }
  }

  private closeBigImg(): void {
    if (!this.bigImgOpen && this.bigImg === '') {
      return;
    }
    if (this.bigImgClosing) {
      // 再次触发关闭时立即落地，防止动画被打断导致卡住
      this.finalizeBigImgClosed(this.bigImgAnimSeq);
      return;
    }
    Haptics.soft();
    this.bigImgClosing = true;
    this.bigImgDragging = false;
    this.bigImgPanning = false;
    this.bigImgSwiping = false;
    this.bigImgSwipeAnimating = false;
    this.bigImgQualityMenuOpen = false;
    this.bigImgSaveMenuOpen = false;
    this.bigImgLoadingHd = false;
    this.bigImgShareSeq += 1;
    this.sharingBigImg = false;
    this.sharingBigImgText = '正在准备分享原图...';
    this.clearBigImgTimers();
    const seq: number = this.bigImgAnimSeq;
    const isZoomedNow: boolean = this.bigImgZoomed || this.bigImgCurScale > 1.02;
    const retRect: HeroRectVp | null = isZoomedNow ? null : this.resolveBigImgReturnRect();
    const curNat: BigImgNaturalSize | undefined = this.bigImgNatSizes.get(this.bigImgDisplayIndex);
    const hasCurNat: boolean = (curNat !== undefined && curNat.width > 0 && curNat.height > 0)
      || (this.bigImgNatW > 0 && this.bigImgNatH > 0);
    const canHeroClose: boolean = !isZoomedNow && retRect !== null && this.bigImgSource !== null && (this.bigImgHeroStage || hasCurNat);

    // 兜底定时器，确保即使切后台打断 animateTo 也能安全关闭模态层
    this.scheduleBigImgTimer(() => {
      this.finalizeBigImgClosed(seq);
    }, Motion.scaleDuration(400, undefined, 220));

    if (canHeroClose && retRect !== null && this.bigImgSource !== null) {
      const retRadius: number = this.bigImgSource.radiusVp;
      if (this.bigImgHeroStage) {
        this.runHeroCloseAnim(seq, retRect, retRadius);
      } else {
        const curW: number = this.winWidthVp > 100 ? this.winWidthVp : HeroTransition.currentWinW();
        const curH: number = this.winHeightVp > 100 ? this.winHeightVp : HeroTransition.currentWinH();
        const wRef: number = (curNat !== undefined && curNat.width > 0) ? curNat.width : this.bigImgNatW;
        const hRef: number = (curNat !== undefined && curNat.height > 0) ? curNat.height : this.bigImgNatH;
        const startRect: HeroRectVp = HeroTransition.computeImageTargetRect(wRef, hRef, curW, curH);
        const curUrl: string = (this.bigImgDisplayIndex >= 0 && this.bigImgDisplayIndex < this.bigImgUrls.length)
          ? this.bigImgUrls[this.bigImgDisplayIndex]
          : this.viewerImgUrl;
        this.viewerImgUrl = curUrl;
        this.bigImgBoxX = startRect.left;
        this.bigImgBoxY = startRect.top + this.bigImgCurPanY;
        this.bigImgBoxW = startRect.width;
        this.bigImgBoxH = startRect.height;
        this.bigImgBoxRadius = 0;
        this.bigImgHeroStage = true;
        this.scheduleBigImgTimer(() => {
          this.runHeroCloseAnim(seq, retRect, retRadius);
        }, 16);
      }
    } else {
      try {
        this.getUIContext().animateTo({
          duration: Motion.scaleDuration(185, undefined, 75),
          curve: Motion.smoothDecelFor(),
          expectedFrameRateRange: Motion.highPriorityFrameRate(),
          onFinish: () => {
            this.finalizeBigImgClosed(seq);
          }
        }, () => {
          this.bigImgBgOpacity = 0;
          this.bigImgChromeOpacity = 0;
          this.bigImgFadeScale = 0.92;
          this.bigImgFadeAlpha = 0;
          this.bigImgDragY = this.bigImgDragY > 0 ? this.bigImgDragY + 36 : 0;
        });
      } catch (_e) {
        this.finalizeBigImgClosed(seq);
      }
    }
  }

  private showViewerToast(msg: string, isErr: boolean = false): void {
    if (isErr) {
      Haptics.error();
    }
    if (this.bigImgOpen) {
      AppCtx.showToast(msg, isErr ? 2400 : 1800);
    } else if (isErr) {
      Toast.err(msg);
    } else {
      Toast.ok(msg);
    }
  }

  private async onSaveBigImgClick(result: SaveButtonOnClickResult, error?: BusinessError<void>): Promise<void> {
    if (shouldSuppressSaveButtonClick(this.bigImgSaveLongPressAt, Date.now(), this.savingBigImg || this.sharingBigImg)) {
      return;
    }
    const targetUrl: string = this.viewerImgUrl !== '' ? this.viewerImgUrl : this.bigImg;
    if (targetUrl === '') {
      return;
    }
    if (result === SaveButtonOnClickResult.CANCELED_BY_USER) {
      this.showViewerToast('已取消保存', false);
      return;
    }
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      this.showViewerToast('保存环境未就绪，请重试', true);
      return;
    }
    if (result === SaveButtonOnClickResult.SUCCESS) {
      this.bigImgLastSaveGrantAt = Date.now();
    }
    Haptics.tap();
    this.bigImgSaveSeq += 1;
    const seq: number = this.bigImgSaveSeq;
    this.savingBigImgText = '正在保存原图...';
    this.savingBigImg = true;
    let res: ImageSaveResult;
    try {
      if (result === SaveButtonOnClickResult.SUCCESS) {
        res = await ImageSaveHelper.saveAfterSecurityClick(ctx, targetUrl);
        if (!res.ok && res.authFailed === true) {
          res = await ImageSaveHelper.saveWithCreationDialog(ctx, targetUrl);
        }
      } else {
        DiagLog.record(
          'APP',
          'IMG_SAVE SaveButton fallback result=' + String(result) +
            ' code=' + String(error !== undefined ? error.code : '') +
            ' msg=' + String(error !== undefined ? error.message : '')
        );
        res = await ImageSaveHelper.saveWithCreationDialog(ctx, targetUrl);
      }
    } catch (e) {
      DiagLog.record('APP', 'IMG_SAVE unexpected err=' + String(e));
      res = { ok: false, message: '保存图片失败，请重试' };
    }
    if (seq === this.bigImgSaveSeq) {
      this.savingBigImg = false;
      this.savingBigImgText = '正在保存原图...';
    }
    if (res.ok) {
      Haptics.success();
      this.showViewerToast(res.message, false);
    } else if (res.canceled === true) {
      this.showViewerToast(res.message, false);
    } else {
      this.showViewerToast(res.message, true);
    }
  }

  private activeImageSaveLocation(): ImageSaveLocationMode {
    return normalizeImageSaveLocationMode(this.imageSaveLocation);
  }

  private async onSaveBigImgToCustomLocation(
    mode: ImageSaveLocationMode,
    fromPrimaryBtn: boolean = false
  ): Promise<void> {
    if (fromPrimaryBtn) {
      if (shouldSuppressSaveButtonClick(this.bigImgSaveLongPressAt, Date.now(), this.savingBigImg || this.sharingBigImg)) {
        return;
      }
    } else if (this.savingBigImg || this.sharingBigImg) {
      return;
    }
    const targetUrl: string = this.viewerImgUrl !== '' ? this.viewerImgUrl : this.bigImg;
    if (targetUrl === '') {
      return;
    }
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      this.showViewerToast('保存环境未就绪，请重试', true);
      return;
    }
    Haptics.tap();
    this.bigImgSaveSeq += 1;
    const seq: number = this.bigImgSaveSeq;
    this.savingBigImgText = mode === IMAGE_SAVE_LOCATION_ASK_FOLDER ? '正在下载原图...' : '正在保存至下载目录...';
    this.savingBigImg = true;
    let res: ImageSaveResult;
    try {
      if (mode === IMAGE_SAVE_LOCATION_DOWNLOAD_DIR) {
        res = await ImageSaveHelper.saveToDownloadDir(ctx, targetUrl);
      } else {
        res = await ImageSaveHelper.saveToDocumentPicker(ctx, targetUrl);
      }
    } catch (e) {
      DiagLog.record('APP', 'IMG_SAVE custom location unexpected err=' + String(e));
      res = { ok: false, message: '保存图片失败，请重试' };
    }
    if (seq === this.bigImgSaveSeq) {
      this.savingBigImg = false;
      this.savingBigImgText = '正在保存原图...';
    }
    if (res.ok) {
      Haptics.success();
      this.showViewerToast(res.message, false);
    } else if (res.canceled === true) {
      this.showViewerToast(res.message, false);
    } else {
      this.showViewerToast(res.message, true);
    }
  }

  private async runBatchSaveBigImgsToLocation(
    rawUrls: string[],
    mode: ImageSaveLocationMode
  ): Promise<void> {
    if (this.savingBigImg || this.sharingBigImg) {
      return;
    }
    const urls: string[] = normalizeBatchImageUrls(rawUrls);
    if (urls.length === 0) {
      this.showViewerToast('图片地址无效', true);
      return;
    }
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      this.showViewerToast('保存环境未就绪，请重试', true);
      return;
    }
    this.bigImgSaveSeq += 1;
    const seq: number = this.bigImgSaveSeq;
    this.savingBigImgText = formatBatchImageProgressText('download', 0, urls.length);
    this.savingBigImg = true;

    const onProgress = (p: ImageBatchSaveProgress): void => {
      if (seq === this.bigImgSaveSeq) {
        this.savingBigImgText = formatBatchImageProgressText(p.phase, p.completed, p.total);
      }
    };

    let res: ImageBatchSaveResult;
    try {
      if (mode === IMAGE_SAVE_LOCATION_DOWNLOAD_DIR) {
        res = await ImageSaveHelper.saveBatchToDownloadDir(ctx, urls, onProgress);
      } else {
        res = await ImageSaveHelper.saveBatchToDocumentPicker(ctx, urls, onProgress);
      }
    } catch (e) {
      DiagLog.record('APP', 'IMG_SAVE batch custom location unexpected err=' + String(e));
      res = {
        ok: false,
        canceled: false,
        savedCount: 0,
        failedCount: urls.length,
        totalCount: urls.length,
        message: '保存原图失败，请重试'
      };
    }

    if (seq === this.bigImgSaveSeq) {
      this.savingBigImg = false;
      this.savingBigImgText = '正在保存原图...';
    }
    if (res.ok) {
      Haptics.success();
      this.showViewerToast(res.message, false);
    } else if (res.canceled) {
      this.showViewerToast(res.message, false);
    } else {
      this.showViewerToast(res.message, true);
    }
  }

  private onLongPressSaveAllBigImgs(): void {
    if (this.savingBigImg || this.sharingBigImg || this.bigImgClosing || this.bigImgBatchCount() <= 1) {
      return;
    }
    const now: number = Date.now();
    this.bigImgSaveLongPressAt = now;
    this.bigImgQualityMenuOpen = false;
    this.bigImgSaveMenuOpen = false;
    Haptics.long();
    const saveLoc: ImageSaveLocationMode = this.activeImageSaveLocation();
    if (saveLoc === IMAGE_SAVE_LOCATION_ASK_FOLDER || saveLoc === IMAGE_SAVE_LOCATION_DOWNLOAD_DIR) {
      void this.runBatchSaveBigImgsToLocation(this.bigImgUrls.slice(), saveLoc);
      return;
    }
    const useSecAuth: boolean = isImageSaveAuthWindowValid(this.bigImgLastSaveGrantAt, now);
    void this.runBatchSaveBigImgs(this.bigImgUrls.slice(), useSecAuth);
  }

  private async onSaveAllBigImgsFromSaveButton(
    result: SaveButtonOnClickResult,
    error?: BusinessError<void>
  ): Promise<void> {
    if (this.savingBigImg || this.sharingBigImg || this.bigImgBatchCount() <= 1) {
      return;
    }
    if (result === SaveButtonOnClickResult.CANCELED_BY_USER) {
      this.showViewerToast('已取消保存', false);
      return;
    }
    Haptics.tap();
    if (result === SaveButtonOnClickResult.SUCCESS) {
      this.bigImgLastSaveGrantAt = Date.now();
      await this.runBatchSaveBigImgs(this.bigImgUrls.slice(), true);
      return;
    }
    DiagLog.record(
      'APP',
      'IMG_SAVE batch SaveButton fallback result=' + String(result) +
        ' code=' + String(error !== undefined ? error.code : '') +
        ' msg=' + String(error !== undefined ? error.message : '')
    );
    await this.runBatchSaveBigImgs(this.bigImgUrls.slice(), false);
  }

  private async runBatchSaveBigImgs(rawUrls: string[], useSecurityAuth: boolean): Promise<void> {
    if (this.savingBigImg || this.sharingBigImg) {
      return;
    }
    const urls: string[] = normalizeBatchImageUrls(rawUrls);
    if (urls.length === 0) {
      this.showViewerToast('图片地址无效', true);
      return;
    }
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      this.showViewerToast('保存环境未就绪，请重试', true);
      return;
    }
    this.bigImgSaveSeq += 1;
    const seq: number = this.bigImgSaveSeq;
    this.savingBigImgText = formatBatchImageProgressText('download', 0, urls.length);
    this.savingBigImg = true;

    const onProgress = (p: ImageBatchSaveProgress): void => {
      if (seq === this.bigImgSaveSeq) {
        this.savingBigImgText = formatBatchImageProgressText(p.phase, p.completed, p.total);
      }
    };

    let res: ImageBatchSaveResult;
    try {
      if (useSecurityAuth) {
        res = await ImageSaveHelper.saveBatchAfterSecurityClick(ctx, urls, onProgress);
      } else {
        res = await ImageSaveHelper.saveBatchWithCreationDialog(ctx, urls, onProgress);
      }
    } catch (e) {
      DiagLog.record('APP', 'IMG_SAVE batch unexpected err=' + String(e));
      res = {
        ok: false,
        canceled: false,
        savedCount: 0,
        failedCount: urls.length,
        totalCount: urls.length,
        message: '保存原图失败，请重试'
      };
    }

    if (seq === this.bigImgSaveSeq) {
      this.savingBigImg = false;
      this.savingBigImgText = '正在保存原图...';
    }
    if (res.ok) {
      Haptics.success();
      this.showViewerToast(res.message, false);
    } else if (res.canceled) {
      this.showViewerToast(res.message, false);
    } else {
      this.showViewerToast(res.message, true);
    }
  }

  private onShareBigImgClick(): void {
    if (shouldSuppressShareButtonClick(this.bigImgShareLongPressAt, Date.now(), this.savingBigImg || this.sharingBigImg)) {
      return;
    }
    this.bigImgQualityMenuOpen = false;
    this.bigImgSaveMenuOpen = false;
    void this.runShareCurrentBigImg();
  }

  private onLongPressShareAllBigImgs(): void {
    if (!canTriggerBigImageShare(this.bigImgClosing, this.savingBigImg, this.sharingBigImg) ||
      this.bigImgBatchCount() <= 1) {
      return;
    }
    this.bigImgShareLongPressAt = Date.now();
    this.bigImgQualityMenuOpen = false;
    this.bigImgSaveMenuOpen = false;
    Haptics.long();
    void this.runShareBatchBigImgs(this.bigImgUrls.slice());
  }

  private async runShareCurrentBigImg(): Promise<void> {
    if (!canTriggerBigImageShare(this.bigImgClosing, this.savingBigImg, this.sharingBigImg)) {
      return;
    }
    const targetUrl: string = this.viewerImgUrl !== '' ? this.viewerImgUrl : this.bigImg;
    if (targetUrl === '') {
      this.showViewerToast('图片地址无效', true);
      return;
    }
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      this.showViewerToast('分享环境未就绪，请重试', true);
      return;
    }
    Haptics.tap();
    this.bigImgShareSeq += 1;
    const seq: number = this.bigImgShareSeq;
    this.sharingBigImgText = formatShareImageProgressText('download', 0, 1);
    this.sharingBigImg = true;

    let res: ImageShareResult;
    try {
      res = await ImageShareHelper.shareSingleImage(
        ctx,
        targetUrl,
        (): boolean => this.pageDisposed || seq !== this.bigImgShareSeq || this.bigImgClosing || !this.bigImgOpen
      );
    } catch (e) {
      DiagLog.record('SHARE', 'IMG_SHARE single unexpected err=' + String(e));
      res = {
        ok: false,
        sharedCount: 0,
        failedCount: 1,
        totalCount: 1,
        truncatedCount: 0,
        message: '拉起系统分享失败，请稍后重试'
      };
    }

    if (seq === this.bigImgShareSeq) {
      this.sharingBigImg = false;
      this.sharingBigImgText = '正在准备分享原图...';
    }
    if (res.canceled === true) {
      if (res.message !== '') {
        this.showViewerToast(res.message, false);
      }
      return;
    }
    if (res.ok) {
      if (res.message !== '') {
        this.showViewerToast(res.message, false);
      }
    } else if (res.message !== '') {
      this.showViewerToast(res.message, true);
    }
  }

  private async runShareBatchBigImgs(rawUrls: string[]): Promise<void> {
    if (!canTriggerBigImageShare(this.bigImgClosing, this.savingBigImg, this.sharingBigImg)) {
      return;
    }
    const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
    if (ctx === null) {
      this.showViewerToast('分享环境未就绪，请重试', true);
      return;
    }
    const urls: string[] = normalizeBatchImageUrls(rawUrls);
    if (urls.length === 0) {
      this.showViewerToast('图片地址无效', true);
      return;
    }
    this.bigImgShareSeq += 1;
    const seq: number = this.bigImgShareSeq;
    this.sharingBigImgText = formatShareImageProgressText('download', 0, urls.length);
    this.sharingBigImg = true;

    const onProgress = (p: ImageShareProgress): void => {
      if (seq === this.bigImgShareSeq) {
        this.sharingBigImgText = formatShareImageProgressText(p.phase, p.completed, p.total);
      }
    };

    let res: ImageShareResult;
    try {
      res = await ImageShareHelper.shareBatchImages(
        ctx,
        urls,
        onProgress,
        (): boolean => this.pageDisposed || seq !== this.bigImgShareSeq || this.bigImgClosing || !this.bigImgOpen
      );
    } catch (e) {
      DiagLog.record('SHARE', 'IMG_SHARE batch unexpected err=' + String(e));
      res = {
        ok: false,
        sharedCount: 0,
        failedCount: urls.length,
        totalCount: urls.length,
        truncatedCount: 0,
        message: '拉起系统分享失败，请稍后重试'
      };
    }

    if (seq === this.bigImgShareSeq) {
      this.sharingBigImg = false;
      this.sharingBigImgText = '正在准备分享原图...';
    }
    if (res.canceled === true) {
      if (res.message !== '') {
        this.showViewerToast(res.message, false);
      }
      return;
    }
    if (res.ok) {
      if (res.message !== '') {
        this.showViewerToast(res.message, false);
      }
    } else if (res.message !== '') {
      this.showViewerToast(res.message, true);
    }
  }

  private isBigImgGlassActive(): boolean {
    return this.glassStrength >= 0 && this.playerGlassTier.length > 0 &&
      resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassStoryRailOn);
  }

  private useNativeBigImgGlass(): boolean {
    return this.isBigImgGlassActive() && Mat.useNativeGlass(this.hdsOn, true, this.materialQuality);
  }

  private bigImgSaveBtnBg(inScope: boolean): ResourceColor {
    if (!this.isBigImgGlassActive()) {
      return '#E6242936';
    }
    if (Mat.floatingUsesColorInvert(true, inScope, this.materialQuality, this.glassStrength)) {
      return '#1E141A26';
    }
    return '#52141A26';
  }

  private bigImgBottomHostHeight(): number {
    return this.bigImgChromeLayout().bottomHostHeight;
  }

  @Builder
  bigImgTopBarInner(inScope: boolean) {
    Stack({ alignContent: Alignment.Center }) {
      // 多图顶部页码指示胶囊（居中，与关闭钮同一基准线）
      if (this.bigImgUrls.length > 1) {
        Text((this.bigImgDisplayIndex + 1) + ' / ' + this.bigImgUrls.length)
          .id('big_img_page_pill')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(Mat.videoCtrlFg(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality,
            '#FFFFFF',
            this.glassStrength
          ))
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Mat.videoCtrlBg(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality,
            '#73000000'
          ))
          .backgroundEffect(Mat.videoCtrlEffect(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality,
            this.glassStrength
          ))
          .border(Mat.videoCtrlBorder(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality,
            { width: 0.5, color: '#33FFFFFF' },
            this.glassStrength
          ))
          .shadow(Mat.videoCtrlShadow(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality
          ))
          .systemMaterial(Mat.videoCtrl(
            this.isBigImgGlassActive(),
            false,
            inScope,
            this.themeDark,
            this.materialQuality,
            this.glassStrength
          ))
          .hitTestBehavior(HitTestMode.None)
      }

      Row() {
        // 放大倍率提示胶囊（左上角，仅放大时显现，点击一键还原 1.0x）
        if (this.bigImgCurScale > 1.02) {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(12)
              .fontColor([Mat.videoCtrlSubIcon(
                this.isBigImgGlassActive(),
                inScope,
                this.materialQuality,
                '#CCFFFFFF',
                this.glassStrength
              )])
            Text(this.bigImgCurScale.toFixed(1) + '×')
              .fontSize(12.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(Mat.videoCtrlFg(
                this.isBigImgGlassActive(),
                inScope,
                this.materialQuality,
                '#FFFFFF',
                this.glassStrength
              ))
          }
          .id('big_img_zoom_pill')
          .height(36)
          .padding({ left: 12, right: 12 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Mat.videoCtrlBg(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality,
            '#73000000'
          ))
          .backgroundEffect(Mat.videoCtrlEffect(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality,
            this.glassStrength
          ))
          .border(Mat.videoCtrlBorder(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality,
            { width: 0.5, color: '#33FFFFFF' },
            this.glassStrength
          ))
          .shadow(Mat.videoCtrlShadow(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality
          ))
          .systemMaterial(Mat.videoCtrl(
            this.isBigImgGlassActive(),
            true,
            inScope,
            this.themeDark,
            this.materialQuality,
            this.glassStrength
          ))
          .alignItems(VerticalAlign.Center)
          .onClick(() => {
            Haptics.tick();
            this.bigImgZoomResetSeq += 1;
          })
        }

        Blank()

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(17)
            .fontColor([Mat.videoCtrlIcon(
              this.isBigImgGlassActive(),
              inScope,
              this.materialQuality,
              '#FFFFFF',
              this.glassStrength
            )])
        }
        .id('big_img_close_btn')
        .accessibilityText('关闭大图预览')
        .width(36)
        .height(36)
        .borderRadius(18)
        .backgroundColor(Mat.videoCtrlBg(
          this.isBigImgGlassActive(),
          inScope,
          this.materialQuality,
          '#73000000'
        ))
        .backgroundEffect(Mat.videoCtrlEffect(
          this.isBigImgGlassActive(),
          inScope,
          this.materialQuality,
          this.glassStrength
        ))
        .border(Mat.videoCtrlBorder(
          this.isBigImgGlassActive(),
          inScope,
          this.materialQuality,
          { width: 0.5, color: '#33FFFFFF' },
          this.glassStrength
        ))
        .shadow(Mat.videoCtrlShadow(
          this.isBigImgGlassActive(),
          inScope,
          this.materialQuality
        ))
        .systemMaterial(Mat.videoCtrl(
          this.isBigImgGlassActive(),
          true,
          inScope,
          this.themeDark,
          this.materialQuality,
          this.glassStrength
        ))
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .onClick(() => {
          this.closeBigImg();
        })
      }
      .width('100%')
      .height(36)
      .padding({ left: this.bigImgChromeLayout().leftPad, right: this.bigImgChromeLayout().rightPad })
      .alignItems(VerticalAlign.Center)
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .height(36)
    .padding({ top: 0, bottom: 0 })
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  bigImgTopBarTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Column() {
        this.bigImgTopBarInner(true)
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
      .clip(false)
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  @Builder
  bigImgMenuSaveFolderOneBtn(bright: boolean) {
    Row({ space: 5 }) {
      SymbolGlyph($r('sys.symbol.folder'))
        .fontSize(15)
        .fontColor([bright ? '#FF111318' : '#FFFFFFFF'])
      Text('另存位置')
        .fontSize(13.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(bright ? '#FF111318' : '#FFFFFFFF')
        .maxLines(1)
        .maxFontScale(1.15)
    }
    .id('big_img_menu_save_folder_one_btn')
    .accessibilityText('选择保存位置保存当前图片')
    .height(38)
    .padding({ left: 16, right: 18 })
    .backgroundColor(bright ? '#FFF2F4F8' : '#FF2A3040')
    .border({
      width: bright ? 0 : 1,
      color: bright ? Color.Transparent : '#4DFFFFFF',
      radius: Tokens.rPill
    })
    .borderRadius(Tokens.rPill)
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      this.bigImgSaveMenuOpen = false;
      this.bigImgQualityMenuOpen = false;
      void this.onSaveBigImgToCustomLocation(IMAGE_SAVE_LOCATION_ASK_FOLDER, false);
    })
  }

  @Builder
  bigImgMenuShareOneBtn(bright: boolean) {
    Row({ space: 5 }) {
      SymbolGlyph($r('sys.symbol.arrowshape_turn_up_right'))
        .fontSize(15)
        .fontColor([bright ? '#FF111318' : '#FFFFFFFF'])
      Text('分享图片')
        .fontSize(13.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(bright ? '#FF111318' : '#FFFFFFFF')
        .maxLines(1)
        .maxFontScale(1.15)
    }
    .id('big_img_menu_share_one_btn')
    .accessibilityText('分享当前图片')
    .height(38)
    .padding({ left: 16, right: 18 })
    .backgroundColor(bright ? '#FFF2F4F8' : '#FF2A3040')
    .border({
      width: bright ? 0 : 1,
      color: bright ? Color.Transparent : '#4DFFFFFF',
      radius: Tokens.rPill
    })
    .borderRadius(Tokens.rPill)
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      this.bigImgSaveMenuOpen = false;
      this.bigImgQualityMenuOpen = false;
      void this.runShareCurrentBigImg();
    })
  }

  @Builder
  bigImgDotsPill(inScope: boolean) {
    Row({ space: 6 }) {
      ForEach(this.bigImgUrls, (_imgUrl: string, dotIdx: number) => {
        Row()
          .width(this.bigImgDisplayIndex === dotIdx ? 16 : 6)
          .height(6)
          .borderRadius(3)
          .backgroundColor(this.bigImgDisplayIndex === dotIdx
            ? (Mat.floatingUsesColorInvert(this.isBigImgGlassActive(), inScope, this.materialQuality, this.glassStrength)
              ? Tokens.accent
              : '#FFFFFF')
            : (Mat.floatingUsesColorInvert(this.isBigImgGlassActive(), inScope, this.materialQuality, this.glassStrength)
              ? '#8C95A6'
              : '#66FFFFFF'))
          .animation(Motion.flagshipSnappy(0, this.animationSpeed))
      }, (_imgUrl: string, dotIdx: number) => 'dot_' + this.bigImgSessionId + '_' + dotIdx)
    }
    .padding({ left: 10, right: 10, top: 5, bottom: 5 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(Mat.videoCtrlBg(
      this.isBigImgGlassActive(),
      inScope,
      this.materialQuality,
      '#52000000'
    ))
    .backgroundEffect(Mat.videoCtrlEffect(
      this.isBigImgGlassActive(),
      inScope,
      this.materialQuality,
      this.glassStrength
    ))
    .border(Mat.videoCtrlBorder(
      this.isBigImgGlassActive(),
      inScope,
      this.materialQuality,
      undefined,
      this.glassStrength
    ))
    .shadow(Mat.videoCtrlShadow(
      this.isBigImgGlassActive(),
      inScope,
      this.materialQuality
    ))
    .systemMaterial(Mat.videoCtrl(
      this.isBigImgGlassActive(),
      false,
      inScope,
      this.themeDark,
      this.materialQuality,
      this.glassStrength
    ))
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  bigImgBottomBarInner(inScope: boolean) {
    Column({ space: 8 }) {
      if (this.bigImgChromeLayout().showDots && !this.bigImgChromeLayout().dotsInline) {
        this.bigImgDotsPill(inScope)
      }

      if (this.savingBigImg || this.sharingBigImg || this.bigImgLoadingHd) {
        Row() {
          if (this.bigImgChromeLayout().statusAlignRight) {
            Blank()
          }
          Row({ space: 6 }) {
            LoadingProgress()
              .width(14)
              .height(14)
              .color(Mat.floatingUsesColorInvert(this.isBigImgGlassActive(), inScope, this.materialQuality, this.glassStrength)
                ? Tokens.accent
                : '#FFFFFF')
            Text(this.savingBigImg
              ? this.savingBigImgText
              : (this.sharingBigImg ? this.sharingBigImgText : this.bigImgLoadingHintText()))
              .id('big_img_status_text')
              .fontSize(12.5)
              .fontColor(Mat.videoCtrlFg(
                this.isBigImgGlassActive(),
                inScope,
                this.materialQuality,
                '#FFFFFF',
                this.glassStrength
              ))
          }
          .padding({ left: 13, right: 13, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Mat.videoCtrlBg(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality,
            '#B3000000'
          ))
          .backgroundEffect(Mat.videoCtrlEffect(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality,
            this.glassStrength
          ))
          .border(Mat.videoCtrlBorder(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality,
            undefined,
            this.glassStrength
          ))
          .shadow(Mat.videoCtrlShadow(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality
          ))
          .systemMaterial(Mat.videoCtrl(
            this.isBigImgGlassActive(),
            false,
            inScope,
            this.themeDark,
            this.materialQuality,
            this.glassStrength
          ))
          .hitTestBehavior(HitTestMode.None)
          if (!this.bigImgChromeLayout().statusAlignRight) {
            Blank()
          }
        }
        .width('100%')
        .padding({ left: this.bigImgChromeLayout().leftPad, right: this.bigImgChromeLayout().rightPad })
        .hitTestBehavior(HitTestMode.Transparent)
      }

      if (this.bigImgSaveMenuOpen && !this.savingBigImg && !this.sharingBigImg) {
        Row() {
          Blank()
          Column({ space: 8 }) {
            Text(this.bigImgBatchCount() > 1
              ? ('图片操作 · 共 ' + String(this.bigImgBatchCount()) + ' 张原图')
              : '图片操作')
              .id('big_img_save_menu_title')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(Mat.videoCtrlFg(
                this.isBigImgGlassActive(),
                inScope,
                this.materialQuality,
                '#CCFFFFFF',
                this.glassStrength
              ))
            Row({ space: 8 }) {
              SaveButton({
                icon: SaveIconStyle.FULL_FILLED,
                text: SaveDescription.SAVE_IMAGE,
                buttonType: ButtonType.Capsule
              })
                .id('big_img_menu_save_one_btn')
                .height(38)
                .iconSize(15)
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .fontColor('#FFFFFFFF')
                .iconColor('#FFFFFFFF')
                .backgroundColor('#FF2A3040')
                .borderWidth(1)
                .borderStyle(BorderStyle.Solid)
                .borderColor('#4DFFFFFF')
                .textIconSpace(5)
                .padding({ left: 16, right: 18, top: 8, bottom: 8 })
                .userCancelEvent(true)
                .enabled(!this.savingBigImg && !this.sharingBigImg)
                .onClick((_event: ClickEvent, result: SaveButtonOnClickResult, error?: BusinessError<void>) => {
                  this.bigImgSaveMenuOpen = false;
                  this.bigImgQualityMenuOpen = false;
                  void this.onSaveBigImgClick(result, error);
                })

              if (this.bigImgBatchCount() > 1) {
                SaveButton({
                  icon: SaveIconStyle.FULL_FILLED,
                  text: SaveDescription.SAVE_ALL,
                  buttonType: ButtonType.Capsule
                })
                  .id('big_img_menu_save_all_btn')
                  .height(38)
                  .iconSize(15)
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#FF111318')
                  .iconColor('#FF111318')
                  .backgroundColor('#FFF2F4F8')
                  .textIconSpace(5)
                  .padding({ left: 16, right: 18, top: 8, bottom: 8 })
                  .userCancelEvent(true)
                  .enabled(!this.savingBigImg && !this.sharingBigImg)
                  .onClick((_event: ClickEvent, result: SaveButtonOnClickResult, error?: BusinessError<void>) => {
                    this.bigImgSaveMenuOpen = false;
                    this.bigImgQualityMenuOpen = false;
                    void this.onSaveAllBigImgsFromSaveButton(result, error);
                  })
              } else {
                this.bigImgMenuSaveFolderOneBtn(true)
              }
            }
            .alignItems(VerticalAlign.Center)

            if (this.bigImgBatchCount() > 1) {
              Row({ space: 8 }) {
                this.bigImgMenuSaveFolderOneBtn(false)

                Row({ space: 5 }) {
                  SymbolGlyph($r('sys.symbol.folder'))
                    .fontSize(15)
                    .fontColor(['#FF111318'])
                  Text('全部另存')
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FF111318')
                    .maxLines(1)
                    .maxFontScale(1.15)
                }
                .id('big_img_menu_save_folder_all_btn')
                .accessibilityText('自选文件夹保存全部图片')
                .height(38)
                .padding({ left: 16, right: 18 })
                .borderRadius(Tokens.rPill)
                .backgroundColor('#FFF2F4F8')
                .alignItems(VerticalAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.bigImgSaveMenuOpen = false;
                  this.bigImgQualityMenuOpen = false;
                  Haptics.tap();
                  void this.runBatchSaveBigImgsToLocation(this.bigImgUrls.slice(), IMAGE_SAVE_LOCATION_ASK_FOLDER);
                })
              }
              .alignItems(VerticalAlign.Center)

              Row({ space: 8 }) {
                this.bigImgMenuShareOneBtn(false)

                Row({ space: 5 }) {
                  SymbolGlyph($r('sys.symbol.arrowshape_turn_up_right'))
                    .fontSize(15)
                    .fontColor(['#FF111318'])
                  Text('分享全部')
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FF111318')
                    .maxLines(1)
                    .maxFontScale(1.15)
                }
                .id('big_img_menu_share_all_btn')
                .accessibilityText('分享全部图片')
                .height(38)
                .padding({ left: 16, right: 18 })
                .borderRadius(Tokens.rPill)
                .backgroundColor('#FFF2F4F8')
                .alignItems(VerticalAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.bigImgSaveMenuOpen = false;
                  this.bigImgQualityMenuOpen = false;
                  Haptics.tap();
                  void this.runShareBatchBigImgs(this.bigImgUrls.slice());
                })
              }
              .alignItems(VerticalAlign.Center)
            } else {
              Row({ space: 8 }) {
                Row({ space: 5 }) {
                  SymbolGlyph($r('sys.symbol.arrow_down_circle'))
                    .fontSize(15)
                    .fontColor(['#FFFFFFFF'])
                  Text('存至下载')
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFFFF')
                    .maxLines(1)
                    .maxFontScale(1.15)
                }
                .id('big_img_menu_save_download_one_btn')
                .accessibilityText('保存当前图片至下载目录')
                .height(38)
                .padding({ left: 16, right: 18 })
                .borderRadius(Tokens.rPill)
                .backgroundColor('#FF2A3040')
                .border({ width: 1, color: '#4DFFFFFF', radius: Tokens.rPill })
                .alignItems(VerticalAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.bigImgSaveMenuOpen = false;
                  this.bigImgQualityMenuOpen = false;
                  void this.onSaveBigImgToCustomLocation(IMAGE_SAVE_LOCATION_DOWNLOAD_DIR, false);
                })

                this.bigImgMenuShareOneBtn(true)
              }
              .alignItems(VerticalAlign.Center)
            }
          }
          .id('big_img_save_menu')
          .padding({ left: 14, right: 14, top: 10, bottom: 12 })
          .borderRadius(20)
          .backgroundColor(Mat.videoCtrlBg(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality,
            '#E61E222D'
          ))
          .backgroundEffect(Mat.videoCtrlEffect(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality,
            this.glassStrength
          ))
          .border(Mat.videoCtrlBorder(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality,
            { width: 0.5, color: '#4DFFFFFF' },
            this.glassStrength
          ))
          .shadow(Mat.videoCtrlShadow(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality
          ))
          .systemMaterial(Mat.videoCtrl(
            this.isBigImgGlassActive(),
            true,
            inScope,
            this.themeDark,
            this.materialQuality,
            this.glassStrength
          ))
          .transition(Motion.pillFloatTransition(this.animationSpeed))
        }
        .width('100%')
        .padding({ left: this.bigImgChromeLayout().leftPad, right: this.bigImgChromeLayout().rightPad })
        .hitTestBehavior(HitTestMode.Transparent)
      } else if (this.bigImgQualityMenuOpen && this.canSwitchCurBigImgQuality()) {
        Row() {
          Row({ space: 4 }) {
            ForEach(
              this.isCurBigImgGif() ? ['std', 'orig'] : ['std', 'hd', 'orig'],
              (q: string) => {
                Row({ space: 4 }) {
                  if ((q === 'orig' && (this.bigImgQuality === 'orig' || (this.bigImgQuality === 'hd' && this.isCurBigImgGif()))) ||
                    (q !== 'orig' && this.bigImgQuality === q)) {
                    SymbolGlyph($r('sys.symbol.checkmark'))
                      .fontSize(11)
                      .fontColor(['#FFFFFF'])
                  }
                  Text(q === 'std' ? '省流' : (q === 'hd' ? '高清' : '原图'))
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(
                      ((q === 'orig' && (this.bigImgQuality === 'orig' || (this.bigImgQuality === 'hd' && this.isCurBigImgGif()))) ||
                        (q !== 'orig' && this.bigImgQuality === q))
                        ? '#FFFFFF'
                        : Mat.videoCtrlFg(
                          this.isBigImgGlassActive(),
                          inScope,
                          this.materialQuality,
                          '#FFFFFF',
                          this.glassStrength
                        )
                    )
                }
                .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(
                  ((q === 'orig' && (this.bigImgQuality === 'orig' || (this.bigImgQuality === 'hd' && this.isCurBigImgGif()))) ||
                    (q !== 'orig' && this.bigImgQuality === q))
                    ? Tokens.accent
                    : Color.Transparent
                )
                .onClick(() => {
                  this.selectBigImgQuality(q);
                })
              },
              (q: string) => 'biq_' + q
            )
          }
          .id('big_img_quality_menu')
          .padding(4)
          .borderRadius(Tokens.rPill)
          .backgroundColor(Mat.videoCtrlBg(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality,
            '#E61E222D'
          ))
          .backgroundEffect(Mat.videoCtrlEffect(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality,
            this.glassStrength
          ))
          .border(Mat.videoCtrlBorder(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality,
            { width: 0.5, color: '#4DFFFFFF' },
            this.glassStrength
          ))
          .shadow(Mat.videoCtrlShadow(
            this.isBigImgGlassActive(),
            inScope,
            this.materialQuality
          ))
          .systemMaterial(Mat.videoCtrl(
            this.isBigImgGlassActive(),
            true,
            inScope,
            this.themeDark,
            this.materialQuality,
            this.glassStrength
          ))
          .transition(Motion.pillFloatTransition(this.animationSpeed))
          Blank()
        }
        .width('100%')
        .padding({ left: this.bigImgChromeLayout().leftPad, right: this.bigImgChromeLayout().rightPad })
        .hitTestBehavior(HitTestMode.Transparent)
      }

      if (this.bigImgChromeLayout().showBatchHint) {
        Row() {
          Blank()
          Text('长按图片可保存或分享全部 ' + String(this.bigImgBatchCount()) + ' 张原图')
            .id('big_img_batch_hint')
            .fontSize(11)
            .fontColor('#D9FFFFFF')
            .padding({ left: 9, right: 9, top: 3, bottom: 3 })
            .borderRadius(Tokens.rPill)
            .backgroundColor('#66000000')
            .hitTestBehavior(HitTestMode.None)
        }
        .width('100%')
        .padding({ left: this.bigImgChromeLayout().leftPad, right: this.bigImgChromeLayout().rightPad })
        .hitTestBehavior(HitTestMode.Transparent)
      }

      // 底部贴角主操作栏：左下角画质切换、右下角保存与分享，中间留空减少遮挡（宽余时多图指示点内联居中）
      Stack({ alignContent: Alignment.Center }) {
        if (this.bigImgChromeLayout().showDots && this.bigImgChromeLayout().dotsInline) {
          this.bigImgDotsPill(inScope)
        }

        Row() {
          if (this.canSwitchCurBigImgQuality()) {
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.picture_on_square'))
                .fontSize(14)
                .fontColor([Mat.videoCtrlIcon(
                  this.isBigImgGlassActive(),
                  inScope,
                  this.materialQuality,
                  '#FFFFFF',
                  this.glassStrength
                )])
              Text(this.bigImgQualityLabel(this.bigImgQuality))
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .maxLines(1)
                .maxFontScale(1.15)
                .fontColor(Mat.videoCtrlFg(
                  this.isBigImgGlassActive(),
                  inScope,
                  this.materialQuality,
                  '#FFFFFF',
                  this.glassStrength
                ))
              SymbolGlyph(this.bigImgQualityMenuOpen ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_up'))
                .fontSize(10.5)
                .fontColor([Mat.videoCtrlSubIcon(
                  this.isBigImgGlassActive(),
                  inScope,
                  this.materialQuality,
                  '#B3FFFFFF',
                  this.glassStrength
                )])
            }
            .id('big_img_quality_btn')
            .height(this.bigImgChromeLayout().actionBtnHeight)
            .padding({ left: 13, right: 11 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.videoCtrlBg(
              this.isBigImgGlassActive(),
              inScope,
              this.materialQuality,
              '#E6242936'
            ))
            .backgroundEffect(Mat.videoCtrlEffect(
              this.isBigImgGlassActive(),
              inScope,
              this.materialQuality,
              this.glassStrength
            ))
            .border(this.bigImgQualityMenuOpen
              ? { width: 1, color: Tokens.accent }
              : Mat.videoCtrlBorder(
                this.isBigImgGlassActive(),
                inScope,
                this.materialQuality,
                { width: 1, color: '#4DFFFFFF' },
                this.glassStrength
              ))
            .shadow(Mat.videoCtrlShadow(
              this.isBigImgGlassActive(),
              inScope,
              this.materialQuality
            ))
            .systemMaterial(Mat.videoCtrl(
              this.isBigImgGlassActive(),
              true,
              inScope,
              this.themeDark,
              this.materialQuality,
              this.glassStrength
            ))
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              Haptics.tick();
              this.bigImgSaveMenuOpen = false;
              this.bigImgQualityMenuOpen = !this.bigImgQualityMenuOpen;
            })
          }

          Blank()

          Row({ space: 6 }) {
            Stack({ alignContent: Alignment.Center }) {
              if (this.activeImageSaveLocation() === IMAGE_SAVE_LOCATION_GALLERY) {
                SaveButton({
                  icon: SaveIconStyle.FULL_FILLED,
                  text: SaveDescription.SAVE_IMAGE,
                  buttonType: ButtonType.Capsule
                })
                  .id('big_img_save_btn')
                  .height(this.bigImgChromeLayout().actionBtnHeight)
                  .iconSize(15)
                  .fontSize(13.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Mat.videoCtrlFg(
                    this.isBigImgGlassActive(),
                    inScope,
                    this.materialQuality,
                    '#FFFFFF',
                    this.glassStrength
                  ))
                  .iconColor(Mat.videoCtrlIcon(
                    this.isBigImgGlassActive(),
                    inScope,
                    this.materialQuality,
                    '#FFFFFF',
                    this.glassStrength
                  ))
                  .backgroundColor(this.bigImgSaveBtnBg(inScope))
                  .borderWidth(this.isBigImgGlassActive() ? 0 : 1)
                  .borderStyle(BorderStyle.Solid)
                  .borderColor('#4DFFFFFF')
                  .textIconSpace(5)
                  .padding({ left: 15, right: 17, top: 8, bottom: 8 })
                  .userCancelEvent(true)
                  .enabled(!this.savingBigImg && !this.sharingBigImg)
                  .onClick((_event: ClickEvent, result: SaveButtonOnClickResult, error?: BusinessError<void>) => {
                    this.bigImgQualityMenuOpen = false;
                    this.bigImgSaveMenuOpen = false;
                    void this.onSaveBigImgClick(result, error);
                  })
              } else {
                Row({ space: 5 }) {
                  SymbolGlyph(this.activeImageSaveLocation() === IMAGE_SAVE_LOCATION_DOWNLOAD_DIR
                    ? $r('sys.symbol.arrow_down_circle')
                    : $r('sys.symbol.folder'))
                    .fontSize(14.5)
                    .fontColor([Mat.videoCtrlIcon(
                      this.isBigImgGlassActive(),
                      inScope,
                      this.materialQuality,
                      '#FFFFFF',
                      this.glassStrength
                    )])
                  Text(bigImagePrimarySaveBtnLabel(this.activeImageSaveLocation()))
                    .fontSize(13.5)
                    .fontWeight(FontWeight.Medium)
                    .maxLines(1)
                    .maxFontScale(1.15)
                    .fontColor(Mat.videoCtrlFg(
                      this.isBigImgGlassActive(),
                      inScope,
                      this.materialQuality,
                      '#FFFFFF',
                      this.glassStrength
                    ))
                }
                .id('big_img_save_custom_btn')
                .accessibilityText(this.activeImageSaveLocation() === IMAGE_SAVE_LOCATION_DOWNLOAD_DIR
                  ? '保存图片至下载目录'
                  : '选择保存位置保存图片')
                .height(this.bigImgChromeLayout().actionBtnHeight)
                .padding({ left: 15, right: 17 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.isBigImgGlassActive() ? Color.Transparent : '#E6242936')
                .border(this.isBigImgGlassActive()
                  ? undefined
                  : { width: 1, color: '#4DFFFFFF' })
                .alignItems(VerticalAlign.Center)
                .opacity((this.savingBigImg || this.sharingBigImg) ? 0.55 : 1)
                .enabled(!this.savingBigImg && !this.sharingBigImg)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.bigImgQualityMenuOpen = false;
                  this.bigImgSaveMenuOpen = false;
                  void this.onSaveBigImgToCustomLocation(this.activeImageSaveLocation(), true);
                })
              }
            }
            .id('big_img_save_wrap')
            .height(this.bigImgChromeLayout().actionBtnHeight)
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.videoCtrlBg(
              this.isBigImgGlassActive(),
              inScope,
              this.materialQuality,
              '#00000000'
            ))
            .backgroundEffect(Mat.videoCtrlEffect(
              this.isBigImgGlassActive(),
              inScope,
              this.materialQuality,
              this.glassStrength
            ))
            .border(Mat.videoCtrlBorder(
              this.isBigImgGlassActive(),
              inScope,
              this.materialQuality,
              undefined,
              this.glassStrength
            ))
            .shadow(Mat.videoCtrlShadow(
              this.isBigImgGlassActive(),
              inScope,
              this.materialQuality
            ))
            .systemMaterial(Mat.videoCtrl(
              this.isBigImgGlassActive(),
              true,
              inScope,
              this.themeDark,
              this.materialQuality,
              this.glassStrength
            ))
            .priorityGesture(
              LongPressGesture({ repeat: false, duration: IMAGE_SAVE_LONG_PRESS_DURATION_MS })
                .onAction(() => {
                  this.onLongPressSaveAllBigImgs();
                })
            )

            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.arrowshape_turn_up_right'))
                .fontSize(14)
                .fontColor([Mat.videoCtrlIcon(
                  this.isBigImgGlassActive(),
                  inScope,
                  this.materialQuality,
                  '#FFFFFF',
                  this.glassStrength
                )])
              Text('分享')
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .maxLines(1)
                .maxFontScale(1.15)
                .fontColor(Mat.videoCtrlFg(
                  this.isBigImgGlassActive(),
                  inScope,
                  this.materialQuality,
                  '#FFFFFF',
                  this.glassStrength
                ))
            }
            .id('big_img_share_btn')
            .accessibilityText('分享图片')
            .height(this.bigImgChromeLayout().actionBtnHeight)
            .padding({ left: 13, right: 14 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Mat.videoCtrlBg(
              this.isBigImgGlassActive(),
              inScope,
              this.materialQuality,
              '#E6242936'
            ))
            .backgroundEffect(Mat.videoCtrlEffect(
              this.isBigImgGlassActive(),
              inScope,
              this.materialQuality,
              this.glassStrength
            ))
            .border(Mat.videoCtrlBorder(
              this.isBigImgGlassActive(),
              inScope,
              this.materialQuality,
              { width: 1, color: '#4DFFFFFF' },
              this.glassStrength
            ))
            .shadow(Mat.videoCtrlShadow(
              this.isBigImgGlassActive(),
              inScope,
              this.materialQuality
            ))
            .systemMaterial(Mat.videoCtrl(
              this.isBigImgGlassActive(),
              true,
              inScope,
              this.themeDark,
              this.materialQuality,
              this.glassStrength
            ))
            .alignItems(VerticalAlign.Center)
            .opacity((this.savingBigImg || this.sharingBigImg) ? 0.55 : 1)
            .enabled(!this.savingBigImg && !this.sharingBigImg)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .priorityGesture(
              LongPressGesture({ repeat: false, duration: IMAGE_SHARE_LONG_PRESS_DURATION_MS })
                .onAction(() => {
                  this.onLongPressShareAllBigImgs();
                })
            )
            .onClick(() => {
              this.onShareBigImgClick();
            })
          }
          .alignItems(VerticalAlign.Center)
        }
        .id('big_img_action_bar')
        .width('100%')
        .height(this.bigImgChromeLayout().actionBtnHeight)
        .padding({ left: this.bigImgChromeLayout().leftPad, right: this.bigImgChromeLayout().rightPad })
        .alignItems(VerticalAlign.Center)
        .hitTestBehavior(HitTestMode.Transparent)
      }
      .width('100%')
      .height(this.bigImgChromeLayout().actionBtnHeight)
      .hitTestBehavior(HitTestMode.Transparent)
    }
    .width('100%')
    .padding({ top: this.bigImgChromeLayout().innerTopPad, bottom: this.bigImgChromeLayout().innerBottomPad })
    .alignItems(HorizontalAlign.Center)
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  bigImgBottomBarTabBar() {
    WithTheme({ colorMode: ThemeColorMode.DARK }) {
      Column() {
        this.bigImgBottomBarInner(true)
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.End)
      .clip(false)
      .backgroundColor(Color.Transparent)
      .hitTestBehavior(HitTestMode.Transparent)
    }
  }

  @Builder
  bigImgViewerCover() {
    Stack({ alignContent: Alignment.TopStart }) {
      // 背景暗幕（随展开/下拉跟手/归位平滑渐变）
      Row()
        .width('100%')
        .height('100%')
        .backgroundColor('#F2000000')
        .opacity(this.bigImgBgOpacity)
        .onClick(() => {
          this.handleBigImgSingleTap();
        })

      // 多图横向滑动画廊（原生 Swiper 跟手翻页 + 每页高清原图与双指/双击缩放平移）
      if (this.bigImgUrls.length > 1) {
        Swiper(this.bigImgSwiperCtrl) {
          ForEach(this.bigImgUrls, (imgUrl: string, idx: number) => {
            BigImageZoomPane({
              thumbUrl: imgUrl,
              quality: this.bigImgQuality,
              slideIndex: idx,
              activeIndex: this.bigImgDisplayIndex,
              viewW: this.effectiveBigImgW(),
              viewH: this.effectiveBigImgH(),
              topChromeInset: this.effectiveBigImgTopChromeInset(),
              bottomChromeInset: this.effectiveBigImgBottomChromeInset(),
              resetSeq: this.bigImgZoomResetSeq,
              disabled: this.bigImgClosing || this.bigImgHeroStage || !this.bigImgContentVisible,
              onDecodedSize: (i: number, w: number, h: number) => {
                this.recordBigImgSize(i, w, h);
              },
              onZoomChange: (i: number, zoomed: boolean, scale: number) => {
                this.handleBigImgZoomChange(i, zoomed, scale);
              },
              onPinchStateChange: (i: number, pinching: boolean) => {
                this.handleBigImgPinchState(i, pinching);
              },
              onPanStateChange: (i: number, panning: boolean, panY: number, vertPanned: boolean) => {
                this.handleBigImgPanState(i, panning, panY, vertPanned);
              },
              onLoadingStateChange: (i: number, loading: boolean, degraded: boolean) => {
                this.handleBigImgLoadingState(i, loading, degraded);
              },
              onSingleTap: () => {
                this.handleBigImgSingleTap();
              },
              onLongPress: () => {
                this.handleBigImgCanvasLongPress();
              }
            })
          }, (imgUrl: string, idx: number) => this.bigImgSessionId + '_' + idx + '_' + imgUrl)
        }
        .width('100%')
        .height('100%')
        .index(this.bigImgIndex)
        .autoPlay(false)
        .loop(false)
        .indicator(false)
        .itemSpace(16)
        .cachedCount(1)
        .effectMode(EdgeEffect.Spring)
        .disableSwipe(this.bigImgDragging || this.bigImgClosing || this.bigImgHeroStage || this.bigImgZoomed || this.bigImgPinching)
        .onGestureRecognizerJudgeBegin((event: BaseGestureEvent, current: GestureRecognizer) => {
          if (current.isBuiltIn() && current.getType() === GestureControl.GestureType.PAN_GESTURE) {
            if (this.bigImgZoomed || this.bigImgPinching || this.bigImgDragging || this.bigImgPanning || event.fingerList.length >= 2) {
              return GestureJudgeResult.REJECT;
            }
          }
          return GestureJudgeResult.CONTINUE;
        })
        .scale({
          x: this.bigImgFadeScale * this.bigImgDragScale,
          y: this.bigImgFadeScale * this.bigImgDragScale
        })
        .translate({ x: this.bigImgDragX, y: this.bigImgDragY })
        .opacity(this.bigImgContentVisible ? this.bigImgFadeAlpha : 0)
        .hitTestBehavior(this.bigImgContentVisible ? HitTestMode.Default : HitTestMode.None)
        .onGestureSwipe((_idx: number, _extra: SwiperAnimationEvent) => {
          this.bigImgSwiping = true;
          this.bigImgSwipeAnimating = false;
          this.bigImgQualityMenuOpen = false;
          this.bigImgSaveMenuOpen = false;
          if (this.bigImgDragging) {
            this.resetBigImgDragImmediate();
          }
          this.scheduleBigImgSwipeGuard(900, true);
        })
        .onAnimationStart((_idx: number, targetIdx: number, _extra: SwiperAnimationEvent) => {
          this.bigImgSwiping = true;
          this.bigImgSwipeAnimating = true;
          this.updateBigImgSelection(targetIdx);
          this.scheduleBigImgSwipeGuard(650, true);
        })
        .onAnimationEnd((idx: number, _extra: SwiperAnimationEvent) => {
          if (this.bigImgSwipeGuardTimer >= 0) {
            clearTimeout(this.bigImgSwipeGuardTimer);
            this.bigImgSwipeGuardTimer = -1;
          }
          this.bigImgSwipeAnimating = false;
          this.bigImgSwiping = false;
          this.bigImgLastSwipeEndAt = Date.now();
          this.updateBigImgSelection(idx);
        })
        .onChange((idx: number) => {
          if (this.bigImgIndex !== idx) {
            this.bigImgIndex = idx;
          }
          this.updateBigImgSelection(idx);
        })
        .onTouch((ev: TouchEvent) => {
          if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
            this.scheduleBigImgSwipeGuard(90, false);
          }
        })
      } else if (this.bigImgUrls.length === 1) {
        // 单图高清可缩放画布（一镜到底期间在底层静默预载原图，落定后零闪烁接管交互）
        Stack({ alignContent: Alignment.Center }) {
          BigImageZoomPane({
            thumbUrl: resolveBigImageSingleThumbUrl(this.bigImgUrls),
            quality: this.bigImgQuality,
            slideIndex: 0,
            activeIndex: 0,
            viewW: this.effectiveBigImgW(),
            viewH: this.effectiveBigImgH(),
            topChromeInset: this.effectiveBigImgTopChromeInset(),
            bottomChromeInset: this.effectiveBigImgBottomChromeInset(),
            resetSeq: this.bigImgZoomResetSeq,
            disabled: this.bigImgClosing || this.bigImgHeroStage || !this.bigImgContentVisible,
            onDecodedSize: (i: number, w: number, h: number) => {
              this.recordBigImgSize(i, w, h);
            },
            onZoomChange: (i: number, zoomed: boolean, scale: number) => {
              this.handleBigImgZoomChange(i, zoomed, scale);
            },
            onPinchStateChange: (i: number, pinching: boolean) => {
              this.handleBigImgPinchState(i, pinching);
            },
            onPanStateChange: (i: number, panning: boolean, panY: number, vertPanned: boolean) => {
              this.handleBigImgPanState(i, panning, panY, vertPanned);
            },
            onLoadingStateChange: (i: number, loading: boolean, degraded: boolean) => {
              this.handleBigImgLoadingState(i, loading, degraded);
            },
            onSingleTap: () => {
              this.handleBigImgSingleTap();
            },
            onLongPress: () => {
              this.handleBigImgCanvasLongPress();
            }
          })
        }
        .width('100%')
        .height('100%')
        .scale({ x: this.bigImgFadeScale * this.bigImgDragScale, y: this.bigImgFadeScale * this.bigImgDragScale })
        .translate({ x: this.bigImgDragX, y: this.bigImgDragY })
        .opacity(this.bigImgContentVisible ? this.bigImgFadeAlpha : 0)
        .hitTestBehavior(this.bigImgContentVisible ? HitTestMode.Default : HitTestMode.None)
      }

      if (this.bigImgHeroMode && this.bigImgHeroStage) {
        // 一镜到底共享几何容器：从缩略图原始位置/圆角无缝飞出并按真实原图比例展开，关闭时精确归位至当前图缩略图
        Stack({ alignContent: Alignment.Center }) {
          Image(this.viewerImgUrl)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
            .orientation(Format.imageOrientation(this.viewerImgUrl))
            .draggable(false)
            .syncLoad(this.bigImgClosing)
            .onComplete((ev) => {
              if (ev !== undefined && ev.width > 0 && ev.height > 0) {
                this.handleBigImgDecoded(ev.width, ev.height);
              }
            })
        }
        .position({ x: this.bigImgBoxX, y: this.bigImgBoxY })
        .width(this.bigImgBoxW)
        .height(this.bigImgBoxH)
        .borderRadius(this.bigImgBoxRadius)
        .clip(true)
        .scale({
          x: this.bigImgDragScale * this.bigImgFadeScale,
          y: this.bigImgDragScale * this.bigImgFadeScale
        })
        .translate({ x: this.bigImgDragX, y: this.bigImgDragY })
        .opacity(this.bigImgFadeAlpha)
        .onClick(() => {
          if (this.canTapCloseBigImg()) {
            this.closeBigImg();
          }
        })
      }

      // 顶部悬浮操作栏（放大倍率复位 / 多图页码 / 关闭圆钮，沉浸光感皮肤接入原生 Mat.videoCtrl）
      Column() {
        if (this.useNativeBigImgGlass()) {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            Tabs({ barPosition: BarPosition.End }) {
              TabContent() {
                Column()
                  .width('100%')
                  .height('100%')
                  .backgroundColor(Color.Transparent)
                  .hitTestBehavior(HitTestMode.None)
              }
              .tabBar(this.bigImgTopBarTabBar())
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
            .height(56)
            .clip(false)
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.Transparent)
          }
        } else {
          Column() {
            this.bigImgTopBarInner(false)
          }
          .width('100%')
          .padding({ top: 10, bottom: 10 })
          .hitTestBehavior(HitTestMode.Transparent)
        }
      }
      .width('100%')
      .position({ left: 0, right: 0, top: this.topInset })
      .opacity(this.effectiveBigImgChromeOpacity())
      .animation(Motion.fadeOpts(160, this.animationSpeed))
      .hitTestBehavior(this.bigImgChromeHidden ? HitTestMode.None : HitTestMode.Transparent)

      // 底部悬浮操作栏（指示点 / 加载提示 / 清晰度切换 / 保存图片，沉浸光感皮肤接入原生 Mat.videoCtrl）
      Column() {
        if (this.useNativeBigImgGlass()) {
          WithTheme({ colorMode: ThemeColorMode.DARK }) {
            Tabs({ barPosition: BarPosition.End }) {
              TabContent() {
                Column()
                  .width('100%')
                  .height('100%')
                  .backgroundColor(Color.Transparent)
                  .hitTestBehavior(HitTestMode.None)
              }
              .tabBar(this.bigImgBottomBarTabBar())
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
            .height(this.bigImgBottomHostHeight())
            .clip(false)
            .backgroundColor(Color.Transparent)
            .hitTestBehavior(HitTestMode.Transparent)
          }
        } else {
          this.bigImgBottomBarInner(false)
        }
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
      .position({ left: 0, right: 0, bottom: this.bigImgChromeLayout().bottomOffset })
      .opacity(this.effectiveBigImgChromeOpacity())
      .animation(Motion.fadeOpts(160, this.animationSpeed))
      .hitTestBehavior(this.bigImgChromeHidden ? HitTestMode.None : HitTestMode.Transparent)
    }
    .width('100%')
    .height('100%')
    .parallelGesture(
      PanGesture({ direction: PanDirection.Down, distance: 12 })
        .onActionStart((ev: GestureEvent) => {
          if (this.bigImgClosing || this.savingBigImg || this.sharingBigImg || this.bigImgSwiping ||
            this.bigImgZoomed || this.bigImgPinching || this.bigImgPanning || this.bigImgVertPanned ||
            ev.fingerList.length >= 2) {
            return;
          }
          if (this.bigImgUrls.length > 1 && Math.abs(ev.offsetX) > Math.abs(ev.offsetY)) {
            return;
          }
          this.bigImgQualityMenuOpen = false;
          this.bigImgSaveMenuOpen = false;
          this.bigImgDragging = true;
        })
        .onActionUpdate((ev: GestureEvent) => {
          if (!this.bigImgDragging || this.bigImgClosing || this.bigImgSwiping ||
            this.bigImgZoomed || this.bigImgPinching || this.bigImgPanning || this.bigImgVertPanned ||
            ev.fingerList.length >= 2) {
            if (this.bigImgDragging && (this.bigImgZoomed || this.bigImgPinching || this.bigImgPanning || this.bigImgVertPanned || ev.fingerList.length >= 2)) {
              this.resetBigImgDragImmediate();
            }
            return;
          }
          const dy: number = Math.max(0, ev.offsetY);
          const dx: number = ev.offsetX * 0.65;
          const prog: number = Math.min(1, dy / 340);
          this.bigImgDragX = dx;
          this.bigImgDragY = dy;
          this.bigImgDragScale = Math.max(0.68, 1 - prog * 0.28);
          this.bigImgBgOpacity = Math.max(0.18, 1 - prog * 0.82);
          this.bigImgChromeOpacity = Math.max(0, 1 - prog * 2.5);
        })
        .onActionEnd((ev: GestureEvent) => {
          if (!this.bigImgDragging || this.bigImgClosing) {
            return;
          }
          this.bigImgDragging = false;
          this.bigImgLastDragEndAt = Date.now();
          if (ev.offsetY > 92 || ev.velocityY > 620) {
            this.closeBigImg();
          } else {
            try {
              this.getUIContext().animateTo(Motion.flagshipFollow(), () => {
                this.bigImgDragX = 0;
                this.bigImgDragY = 0;
                this.bigImgDragScale = 1;
                this.bigImgBgOpacity = 1;
                this.bigImgChromeOpacity = 1;
              });
            } catch (_e) {
              this.bigImgDragX = 0;
              this.bigImgDragY = 0;
              this.bigImgDragScale = 1;
              this.bigImgBgOpacity = 1;
              this.bigImgChromeOpacity = 1;
            }
          }
        })
        .onActionCancel(() => {
          if (!this.bigImgDragging || this.bigImgClosing) {
            return;
          }
          this.bigImgDragging = false;
          this.bigImgLastDragEndAt = Date.now();
          this.bigImgDragX = 0;
          this.bigImgDragY = 0;
          this.bigImgDragScale = 1;
          this.bigImgBgOpacity = 1;
          this.bigImgChromeOpacity = 1;
        })
    )
  }

  @Builder
  pageMap(name: string, param: Object) {
    if (name === 'player') {
      if ((param as PlayerRouteParam).isLive === true) {
        LivePlayerPage({ param: param as PlayerRouteParam })
      } else {
        PlayerPage({ param: param as PlayerRouteParam })
      }
    } else if (name === 'search') {
      SearchPage({ initialKeyword: param !== null && param !== undefined ? ((param as SearchRouteParam).initialKeyword ?? '') : '' })
    } else if (name === 'login') {
      LoginPage({
        initialQrMode: param !== null && param !== undefined ? ((param as LoginRouteParam).preferQrMode ?? '') : ''
      })
    } else if (name === 'settings') {
      SettingsPage()
    } else if (name === 'settings_appearance') {
      SettingsAppearancePage({ anchorId: extractSettingsAnchor(param) })
    } else if (name === 'settings_dock_custom') {
      SettingsDockCustomPage({ anchorId: extractSettingsAnchor(param) })
    } else if (name === 'settings_advanced_visual') {
      SettingsAdvancedVisualPage({ anchorId: extractSettingsAnchor(param) })
    } else if (name === 'settings_icon') {
      SettingsAppIconPage({ anchorId: extractSettingsAnchor(param) })
    } else if (name === 'settings_desktop_widget') {
      SettingsDesktopWidgetPage({ anchorId: extractSettingsAnchor(param) })
    } else if (name === 'settings_player') {
      SettingsPlayerPage({ anchorId: extractSettingsAnchor(param) })
    } else if (name === 'settings_player_layout') {
      SettingsPlayerLayoutPage({ anchorId: extractSettingsAnchor(param) })
    } else if (name === 'settings_danmaku') {
      SettingsDanmakuPage({ anchorId: extractSettingsAnchor(param) })
    } else if (name === 'settings_gesture') {
      SettingsGesturePage({ anchorId: extractSettingsAnchor(param) })
    } else if (name === 'settings_sponsor') {
      SettingsSponsorPage({ anchorId: extractSettingsAnchor(param) })
    } else if (name === 'settings_home_feed') {
      SettingsHomeFeedPage({ anchorId: extractSettingsAnchor(param) })
    } else if (name === 'settings_home_background') {
      SettingsHomeBackgroundPage()
    } else if (name === 'settings_search') {
      SettingsSearchPage({ anchorId: extractSettingsAnchor(param) })
    } else if (name === 'settings_mine_display') {
      SettingsMineDisplayPage({ anchorId: extractSettingsAnchor(param) })
    } else if (name === 'settings_home_filter') {
      SettingsHomeFilterPage({ anchorId: extractSettingsAnchor(param) })
    } else if (name === 'settings_dyn_comment') {
      SettingsDynCommentPage({ anchorId: extractSettingsAnchor(param) })
    } else if (name === 'settings_dafeiyu') {
      SettingsDafeiyuPage({ anchorId: extractSettingsAnchor(param) })
    } else if (name === 'settings_ai') {
      SettingsAiSummaryPage({ anchorId: extractSettingsAnchor(param) })
    } else if (name === 'settings_asr') {
      SettingsAsrPage()
    } else if (name === 'settings_blacklist') {
      SettingsBlacklistPage({ anchorId: extractSettingsAnchor(param) })
    } else if (name === 'settings_webdav') {
      SettingsWebDavPage({ anchorId: extractSettingsAnchor(param) })
    } else if (name === 'settings_wechat_share') {
      SettingsWechatSharePage({ anchorId: extractSettingsAnchor(param) })
    } else if (name === 'settings_feedback') {
      SettingsFeedbackPage({
        draftKind: extractFeedbackDraftKind(param),
        draftBody: extractFeedbackDraftBody(param)
      })
    } else if (name === 'xiaoxing_assistant') {
      XiaoXingAssistantPage({ initialQuestion: extractXiaoXingInitialQuestion(param) })
    } else if (name === 'settings_simple_mode') {
      SettingsSimpleModePage({ initialTab: extractSettingsInitialTab(param) })
    } else if (name === 'story') {
      StoryPage({ param: param !== null && param !== undefined ? (param as StoryRouteParam) : {} })
    } else if (name === 'watch_later') {
      WatchLaterPage()
    } else if (name === 'history') {
      HistoryPage()
    } else if (name === 'favorites') {
      FavoritesPage({ initialTab: 'folder' })
    } else if (name === 'favorites_bangumi') {
      FavoritesPage({ initialTab: 'bangumi' })
    } else if (name === 'fav_detail') {
      FavDetailPage({ param: param as FavDetailRouteParam })
    } else if (name === 'messages') {
      MessagesPage()
    } else if (name === 'hub_ai') {
      PersonalHubPage({ mode: 'ai' })
    } else if (name === 'hub_notes') {
      PersonalHubPage({ mode: 'notes' })
    } else if (name === 'hub_offline') {
      PersonalHubPage({
        mode: 'offline',
        offlineParam: param !== null && param !== undefined ? (param as OfflineHubRouteParam) : undefined
      })
    } else if (name === 'up_space') {
      UpSpacePage({ param: param as UpSpaceRouteParam })
    } else if (name === 'relations') {
      RelationsPage({ param: param as RelationsRouteParam })
    } else if (name === 'dynamic_detail') {
      DynamicDetailPage({ param: param as DynamicDetailRouteParam })
    } else if (name === 'article_detail') {
      ArticleDetailPage({ param: param as ArticleDetailRouteParam })
    } else if (name === 'whisper_chat') {
      WhisperChatPage({ param: param as WhisperChatRouteParam })
    } else if (name === 'web_view') {
      BiliWebPage({ param: param as WebRouteParam })
    }
  }

  private clearAudioExpandTimers(): void {
    if (this.audioExpandFrameTimer >= 0) {
      clearTimeout(this.audioExpandFrameTimer);
      this.audioExpandFrameTimer = -1;
    }
    if (this.audioExpandFallbackTimer >= 0) {
      clearTimeout(this.audioExpandFallbackTimer);
      this.audioExpandFallbackTimer = -1;
    }
  }

  private closeAudioPlayerImmediate(): void {
    this.audioExpandAnimSeq += 1;
    this.clearAudioExpandTimers();
    this.audioSkipNextCloseAnim = true;
    this.audioExpandDragging = false;
    this.audioPlayerSheetOpen = false;
    this.audioExpandVisualProgress = 0;
    this.audioCoverMounted = false;
    AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_EXPAND_PROGRESS, 0);
  }

  private animateAudioExpandTo(target: number, unmountOnFinish: boolean): void {
    const seq: number = ++this.audioExpandAnimSeq;
    this.clearAudioExpandTimers();
    const clampedTarget: number = target >= 0.5 ? 1 : 0;
    const finishWork = (): void => {
      if (this.pageDisposed || seq !== this.audioExpandAnimSeq) {
        return;
      }
      this.clearAudioExpandTimers();
      this.audioExpandVisualProgress = clampedTarget;
      AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_EXPAND_PROGRESS, clampedTarget);
      if (unmountOnFinish && clampedTarget === 0 && !this.audioPlayerSheetOpen && !this.audioExpandDragging) {
        this.audioCoverMounted = false;
      }
    };
    const anim: AnimateParam = clampedTarget === 1
      ? Motion.sheetOpenAnim(this.motionMode, this.animationSpeed, finishWork)
      : Motion.sheetCloseAnim(this.motionMode, this.animationSpeed, finishWork);
    // 展开途中让播控条先保持在 0.98 同步交叉淡出，待动画落定 finishWork 再写入 1.0 卸载播控条，杜绝首帧闪断
    const midMiniProgress: number = clampedTarget === 1 ? 0.98 : 0;
    try {
      this.getUIContext().animateTo(anim, () => {
        this.audioExpandVisualProgress = clampedTarget;
        AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_EXPAND_PROGRESS, midMiniProgress);
      });
    } catch (_e) {
      finishWork();
      return;
    }
    if (unmountOnFinish && clampedTarget === 0) {
      const fallbackMs: number = Motion.subPanelCloseFallbackMs(this.motionMode, this.animationSpeed);
      this.audioExpandFallbackTimer = setTimeout(() => {
        this.audioExpandFallbackTimer = -1;
        finishWork();
      }, fallbackMs);
    } else if (clampedTarget === 1) {
      const settleMs: number = Motion.scaleDuration(480, this.animationSpeed, 220);
      this.audioExpandFallbackTimer = setTimeout(() => {
        this.audioExpandFallbackTimer = -1;
        finishWork();
      }, settleMs);
    }
  }

  private onAudioExpandDraggingChanged(): void {
    if (this.audioExpandDragging) {
      this.audioExpandAnimSeq += 1;
      this.clearAudioExpandTimers();
      if (!this.audioCoverMounted) {
        this.audioCoverMounted = true;
      }
      this.audioExpandVisualProgress = this.audioExpandDragProgress;
      return;
    }
    if (!this.audioCoverMounted) {
      return;
    }
    if (this.audioPlayerSheetOpen) {
      if (!this.audioMiniExpandAnimOn) {
        this.audioExpandVisualProgress = 1;
        AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_EXPAND_PROGRESS, 1);
      } else {
        this.animateAudioExpandTo(1, false);
      }
    } else {
      if (!this.audioMiniExpandAnimOn) {
        this.audioExpandVisualProgress = 0;
        this.audioCoverMounted = false;
        AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_EXPAND_PROGRESS, 0);
      } else {
        this.animateAudioExpandTo(0, true);
      }
    }
  }

  private onAudioExpandDragProgressChanged(): void {
    if (!this.audioExpandDragging) {
      return;
    }
    if (!this.audioCoverMounted) {
      this.audioCoverMounted = true;
    }
    this.audioExpandVisualProgress = this.audioExpandDragProgress;
  }

  private onAudioPlayerSheetOpenChanged(): void {
    if (this.audioExpandDragging) {
      return;
    }
    if (this.audioPlayerSheetOpen) {
      this.audioSkipNextCloseAnim = false;
      if (!this.audioMiniExpandAnimOn) {
        this.audioExpandAnimSeq += 1;
        this.clearAudioExpandTimers();
        this.audioExpandVisualProgress = 1;
        this.audioCoverMounted = true;
        AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_EXPAND_PROGRESS, 1);
        return;
      }
      if (!this.audioCoverMounted) {
        const seq: number = ++this.audioExpandAnimSeq;
        this.clearAudioExpandTimers();
        this.audioExpandVisualProgress = 0;
        AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_EXPAND_PROGRESS, 0);
        this.audioCoverMounted = true;
        // 延后 1 帧启动展开弹簧，确保首帧自播控条锚点零闪烁起跳
        this.audioExpandFrameTimer = setTimeout(() => {
          this.audioExpandFrameTimer = -1;
          if (this.pageDisposed || seq !== this.audioExpandAnimSeq || !this.audioPlayerSheetOpen || this.audioExpandDragging) {
            return;
          }
          this.animateAudioExpandTo(1, false);
        }, 16);
      } else {
        this.animateAudioExpandTo(1, false);
      }
      return;
    }

    const skipAnim: boolean = this.audioSkipNextCloseAnim || !this.audioMiniExpandAnimOn;
    this.audioSkipNextCloseAnim = false;
    if (skipAnim || !this.audioCoverMounted) {
      this.audioExpandAnimSeq += 1;
      this.clearAudioExpandTimers();
      this.audioExpandVisualProgress = 0;
      this.audioCoverMounted = false;
      AppStorage.setOrCreate(StorageKeys.AUDIO_PLAYER_EXPAND_PROGRESS, 0);
      return;
    }
    this.animateAudioExpandTo(0, true);
  }

  private currentAudioExpandPose(): AudioPlayerExpandPose {
    return computeAudioPlayerExpandPose(
      this.audioExpandVisualProgress,
      this.winHeightVp,
      this.audioMiniAnchorBottom,
      this.audioMiniAnchorHeight,
      this.audioMiniExpandAnimOn,
      Motion.isFlagship(this.motionMode)
    );
  }

  @Builder
  audioPlayerExpandLayer() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#000000')
        .opacity(this.currentAudioExpandPose().backdropOpacity)
        .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END])
        .hitTestBehavior(HitTestMode.None)

      Stack() {
        this.audioPlayerCover()
      }
      .id('audio_player_expand_shell')
      .width('100%')
      .height('100%')
      .borderRadius(this.currentAudioExpandPose().sheetBorderRadius)
      .clip(true)
      .translate({ x: 0, y: this.currentAudioExpandPose().sheetTranslateY })
      .scale({
        x: this.currentAudioExpandPose().sheetScaleX,
        y: this.currentAudioExpandPose().sheetScaleY,
        centerX: '50%',
        centerY: '100%'
      })
      .opacity(this.currentAudioExpandPose().sheetOpacity)
      .shadow({
        radius: this.currentAudioExpandPose().sheetBorderRadius > 0.5 ? 28 : 0,
        color: this.currentAudioExpandPose().sheetBorderRadius > 0.5 ? '#45000000' : Color.Transparent,
        offsetX: 0,
        offsetY: this.currentAudioExpandPose().sheetBorderRadius > 0.5 ? -6 : 0
      })
      .ignoreLayoutSafeArea(
        [LayoutSafeAreaType.SYSTEM],
        [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM, LayoutSafeAreaEdge.START, LayoutSafeAreaEdge.END]
      )
      .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END])
    }
    .width('100%')
    .height('100%')
    .ignoreLayoutSafeArea(
      [LayoutSafeAreaType.SYSTEM],
      [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM, LayoutSafeAreaEdge.START, LayoutSafeAreaEdge.END]
    )
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END])
    .hitTestBehavior((this.audioExpandDragging && !this.audioPlayerSheetOpen) ? HitTestMode.None : HitTestMode.Default)
  }

  @Builder
  audioPlayerCover() {
    AudioPlayerPage({
      onClose: () => {
        this.audioPlayerSheetOpen = false;
      },
      onOpenVideo: (p: PlayerRouteParam) => {
        this.closeAudioPlayerImmediate();
        HeroTransition.clearPendingPlayerSource();
        if (p.isBangumi === true && ((p.seasonId ?? 0) > 0 || (p.epId ?? 0) > 0)) {
          PlayPreloadCache.warmBangumi(p.seasonId ?? 0, p.epId ?? 0, false);
        } else if (p.isLive !== true && p.bvid !== '') {
          PlayPreloadCache.warmVideo(p.bvid, p.cid);
        }
        p.forcePlayerPage = true;
        p.forceVideoMode = true;
        pushFreshPlayerRoute(this.stack, p);
      },
      onOpenUpSpace: (up: UpSpaceRouteParam) => {
        this.closeAudioPlayerImmediate();
        this.stack.pushPathByName('up_space', up);
      }
    })
  }

  @Builder
  shellTitleBar() {
    ShellTopBar()
  }

  private isShellDoubleTopBar(): boolean {
    // 仅在首页非推荐频道（热门/番剧/排行/直播，存在二级子分区胶囊）时使用双行高度；
    // 推荐页仅单行顶栏，避免 Navigation 原生 TitleBar 下沿多出 ~40vp 透明热区拦截首行卡片顶部点击
    return this.shellTab === 0 && homeTabHasSubBar(this.homeActiveTab);
  }

  private isShellTopBarCollapsed(): boolean {
    return (this.shellTab === 0 || this.shellTab === 1 || this.shellTab === 3) && this.topBarAutoHide && this.topBarHidden;
  }

  private acceptPrivacy(): void {
    Haptics.success();
    PrefsStore.setPrivacyAccepted(true);
    this.privacyAccepted = true;
    const cfg: AppSettings = PrefsStore.settings();
    SmartGrip.init(cfg.smartGripOn);
    const ab = AppCtx.abilityOrNull();
    if (ab !== null) {
      CarDisplayMonitor.init(ab, () => {
        SafeArea.refreshCarDisplayState(true);
        DisplayScale.onDisplayOrFoldChanged();
        Adaptive.refreshFromWindow(!SafeArea.shouldHideSystemBars() && !SafeArea.isRotationInProgress(), true);
      });
    }
    void BiliHttp.ensureBuvid();
    void BiliHttp.getWbiMixinKey(false);
    HomeRcmdCache.scheduleRefillIfLow();
    QuietStartUpdateService.scheduleStartupSilentCheck();
    if (PrefsStore.isPrefsTelemetryEnabled()) {
      PrefsTelemetryClient.scheduleBootCheck();
    }
  }

  @Builder
  legalDocSheet() {
    LegalSheet({
      kind: this.legalKind,
      onClose: () => {
        this.legalSheetOpen = false;
      }
    })
  }

  private privacyGateIconCombo(): ParsedIconCombo {
    return AppIconCatalog.parseIconName(PrefsStore.settings().appIcon);
  }

  @Builder
  privacyGateView() {
    Stack({ alignContent: Alignment.Center }) {
      Column() {
        Column({ space: 14 }) {
          ActiveAppIconView({
            fallbackStyleId: this.privacyGateIconCombo().styleId,
            fallbackBgId: this.privacyGateIconCombo().bgId,
            isLightBg: this.privacyGateIconCombo().bgId === 'white',
            sizeVp: 64,
            radiusVp: 16,
            isDarkSurface: this.themeDark
          })
          Text('欢迎使用 BalaBala')
            .fontSize(21)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
          Text('BalaBala 是一款开源的 HarmonyOS 原生第三方视频浏览客户端。在您同意本隐私政策前，应用不会发起任何网络请求，也不会采集设备或个人信息。')
            .fontSize(Tokens.fsBody)
            .fontColor(Tokens.dim)
            .lineHeight(21)
            .textAlign(TextAlign.Start)
            .width('100%')
          Text('您的登录凭据、偏好设置、过滤规则与离线缓存仅保存在本机应用沙箱内；网络访问、网络状态、后台音频、触感振动与可选握姿/方向感应均仅在同意后按需使用。')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
            .lineHeight(19)
            .width('100%')
          Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
            Text('继续前请阅读并同意：')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.dim2)
            Text('《隐私政策》')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.accent)
              .fontWeight(FontWeight.Medium)
              .margin({ right: 6 })
              .onClick(() => {
                Haptics.tap();
                this.legalKind = 'privacy';
                this.legalSheetOpen = true;
              })
            Text('《用户协议》')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.accent)
              .fontWeight(FontWeight.Medium)
              .onClick(() => {
                Haptics.tap();
                this.legalKind = 'terms';
                this.legalSheetOpen = true;
              })
          }
          .width('100%')

          Row({ space: 10 }) {
            Text('暂不使用')
              .fontSize(Tokens.fsBody)
              .fontColor(Tokens.dim)
              .textAlign(TextAlign.Center)
              .layoutWeight(1)
              .padding({ top: 12, bottom: 12 })
              .backgroundColor(Tokens.surface2)
              .borderRadius(Tokens.rCard)
              .onClick(() => {
                Haptics.tap();
                try {
                  const ab = AppCtx.abilityOrNull();
                  if (ab !== null) {
                    void ab.terminateSelf();
                  }
                } catch (_e) {
                }
              })
            Text('同意并继续')
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
              .textAlign(TextAlign.Center)
              .layoutWeight(1.4)
              .padding({ top: 12, bottom: 12 })
              .backgroundColor(Tokens.accent)
              .borderRadius(Tokens.rCard)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
              .onClick(() => {
                this.acceptPrivacy();
              })
          }
          .width('100%')
          .margin({ top: 6 })
        }
        .width('100%')
        .constraintSize({ maxWidth: 440 })
        .padding(22)
        .backgroundColor(Tokens.surface)
        .borderRadius(Tokens.rLg)
        .border({ width: 1, color: Tokens.line })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: this.topInset + 16, bottom: this.bottomInset + 16 })
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Tokens.bg)
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (!this.privacyAccepted) {
        this.privacyGateView()
      } else {
        Navigation(this.stack) {
        Stack() {
          ForEach([this.themeRev], (_rev: number) => {
            ShellPage()
          }, (rev: number) => 'shell_' + rev)
        }
        .attributeModifier(this.navBarTrans)
        .width('100%')
        .height('100%')
      }
      .id('balabala_nav_root')
      .navDestination(this.pageMap)
      .mode(NavigationMode.Stack)
      .onAppear(() => {
        this.navMounted = true;
        if (this.incomingLinkReq !== '') {
          this.scheduleConsumeIncomingLink(0);
        }
        if (this.widgetNavReq !== '') {
          this.scheduleConsumeWidgetNav(0);
        }
        if (this.offlineHubNavReq !== '') {
          this.consumeOfflineHubNav();
        }
      })
      .customNavContentTransition((from: NavContentInfo, to: NavContentInfo, operation: NavigationOperation): NavigationAnimatedTransition | undefined => {
        if (from.mode === NavDestinationMode.DIALOG || to.mode === NavDestinationMode.DIALOG) {
          return undefined;
        }
        if (HeroTransition.isEnabled()) {
          if (operation === NavigationOperation.PUSH && to.name === 'player') {
            const handler: HeroPlayerHandler | undefined = HeroTransition.getPlayerHandler(to.navDestinationId, true);
            if (handler !== undefined && handler.canPush()) {
              PageTransitionEngine.flushActiveTransition();
              const underlay: HeroUnderlaySurface | null = PageTransitionEngine.resolveHeroUnderlaySurface(from);
              const anim: NavigationAnimatedTransition = {
                timeout: Motion.navTransitionTimeoutMs(),
                transition: (proxy: NavigationTransitionProxy) => {
                  HeroTransition.setActiveUnderlay(underlay);
                  handler.runPush(proxy);
                },
                onTransitionEnd: (_ok: boolean) => {
                  HeroTransition.resetActiveUnderlay();
                  HeroTransition.clearHiddenSourceNode();
                  handler.onPushEnded();
                }
              };
              return anim;
            }
          }
          if (operation === NavigationOperation.POP && from.name === 'player') {
            const handler: HeroPlayerHandler | undefined = HeroTransition.getPlayerHandler(from.navDestinationId, false);
            if (handler !== undefined && handler.canPop()) {
              PageTransitionEngine.flushActiveTransition();
              const underlay: HeroUnderlaySurface | null = PageTransitionEngine.resolveHeroUnderlaySurface(to);
              const anim: NavigationAnimatedTransition = {
                timeout: Motion.navTransitionTimeoutMs(),
                transition: (proxy: NavigationTransitionProxy) => {
                  HeroTransition.setActiveUnderlay(underlay);
                  handler.runPop(proxy);
                },
                onTransitionEnd: (ok: boolean) => {
                  HeroTransition.resetActiveUnderlay();
                  HeroTransition.clearHiddenSourceNode();
                  handler.onPopEnded(ok);
                }
              };
              return anim;
            }
          }
          if (operation === NavigationOperation.PUSH && to.name === 'search') {
            const handler: HeroPlayerHandler | undefined = HeroTransition.getSearchHandler(to.navDestinationId, true);
            if (handler !== undefined && handler.canPush()) {
              PageTransitionEngine.flushActiveTransition();
              const anim: NavigationAnimatedTransition = {
                timeout: Motion.navTransitionTimeoutMs(),
                transition: (proxy: NavigationTransitionProxy) => {
                  handler.runPush(proxy);
                },
                onTransitionEnd: (_ok: boolean) => {
                  handler.onPushEnded();
                }
              };
              return anim;
            }
          }
          if (operation === NavigationOperation.POP && from.name === 'search') {
            const handler: HeroPlayerHandler | undefined = HeroTransition.getSearchHandler(from.navDestinationId, false);
            if (handler !== undefined && handler.canPop()) {
              PageTransitionEngine.flushActiveTransition();
              const anim: NavigationAnimatedTransition = {
                timeout: Motion.navTransitionTimeoutMs(),
                transition: (proxy: NavigationTransitionProxy) => {
                  handler.runPop(proxy);
                },
                onTransitionEnd: (_ok: boolean) => {
                  handler.onPopEnded();
                }
              };
              return anim;
            }
          }
          if (operation === NavigationOperation.PUSH && to.name === 'story') {
            const handler: HeroPlayerHandler | undefined = HeroTransition.getStoryHandler(to.navDestinationId, true);
            if (handler !== undefined && handler.canPush()) {
              PageTransitionEngine.flushActiveTransition();
              const underlay: HeroUnderlaySurface | null = PageTransitionEngine.resolveHeroUnderlaySurface(from);
              const anim: NavigationAnimatedTransition = {
                timeout: Motion.navTransitionTimeoutMs(),
                transition: (proxy: NavigationTransitionProxy) => {
                  HeroTransition.setActiveUnderlay(underlay);
                  handler.runPush(proxy);
                },
                onTransitionEnd: (_ok: boolean) => {
                  HeroTransition.resetActiveUnderlay();
                  HeroTransition.clearHiddenSourceNode();
                  handler.onPushEnded();
                }
              };
              return anim;
            }
          }
          if (operation === NavigationOperation.POP && from.name === 'story') {
            const handler: HeroPlayerHandler | undefined = HeroTransition.getStoryHandler(from.navDestinationId, false);
            if (handler !== undefined && handler.canPop()) {
              PageTransitionEngine.flushActiveTransition();
              const underlay: HeroUnderlaySurface | null = PageTransitionEngine.resolveHeroUnderlaySurface(to);
              const anim: NavigationAnimatedTransition = {
                timeout: Motion.navTransitionTimeoutMs(),
                transition: (proxy: NavigationTransitionProxy) => {
                  HeroTransition.setActiveUnderlay(underlay);
                  handler.runPop(proxy);
                },
                onTransitionEnd: (ok: boolean) => {
                  HeroTransition.resetActiveUnderlay();
                  HeroTransition.clearHiddenSourceNode();
                  handler.onPopEnded(ok);
                }
              };
              return anim;
            }
          }
        }
        // 非 Hero 场景统一交由 PageTransitionEngine 驱动全站物理回弹转场（零重绘 AttributeUpdater + 120Hz 弹簧）
        return PageTransitionEngine.buildTransition(this.getUIContext(), from, to, operation);
      })
      .title(
        {
          builder: () => {
            this.shellTitleBar();
          },
          height: FloatingBarSpec.titleH(this.topInset, this.isShellDoubleTopBar())
        },
        FloatingBarSpec.titleOpts()
      )
      .hideTitleBar(this.isShellTopBarCollapsed(), true)
      .hideBackButton(true)
      .hideToolBar(true)
      .ignoreLayoutSafeArea(
        [LayoutSafeAreaType.SYSTEM],
        [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM, LayoutSafeAreaEdge.START, LayoutSafeAreaEdge.END]
      )
      .backgroundColor(this.playerFullscreenActive ? '#000000' : this.themeBg)
      .width('100%')
      .height('100%')
      }

      // 独立 0x0 锚点挂载隐私政策 / 用户协议阅读半屏与轻启商店应用内更新半屏
      Row()
        .width(0)
        .height(0)
        .bindSheet($$this.legalSheetOpen, this.legalDocSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.LARGE, () => {
          this.legalSheetOpen = false;
        }))

      QuietStartUpdateHost()

      // 深浅主题 4 帧 GPU 快照无缝溶解幕布
      if (this.themeVeilOn) {
        Stack() {
          if (this.themeVeilSnap !== null) {
            Image(this.themeVeilSnap)
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Fill)
              .syncLoad(true)
          } else {
            Row()
              .width('100%')
              .height('100%')
              .backgroundColor(this.themeVeilBg)
          }
        }
        .width('100%')
        .height('100%')
        .opacity(this.themeVeilOpacity)
        .hitTestBehavior(HitTestMode.None)
      }

      // 应用内可拖曳缩放悬浮视频/直播小窗（对齐 PiliNara）
      InAppPipOverlay({
        onExpand: (p: PlayerRouteParam) => {
          HeroTransition.clearPendingPlayerSource();
          const expandKey: string = InAppPipManager.makeMediaKey(p.bvid, p.cid, p.roomId ?? 0, p.epId ?? 0);
          const sameHostMedia: boolean = p.coverHostMediaKey !== undefined &&
            p.coverHostMediaKey !== '' &&
            p.coverHostMediaKey === expandKey;
          if (resolvePipExpandStackAction(this.stack.getAllPathName(), p.coverHostStackIndex, sameHostMedia) === 'pop_to_host' &&
            p.coverHostStackIndex !== undefined) {
            this.stack.popToIndex(Math.floor(p.coverHostStackIndex), true);
            return;
          }
          if (!InAppPipManager.hasExpandHandoff()) {
            if (p.isBangumi === true && ((p.seasonId ?? 0) > 0 || (p.epId ?? 0) > 0)) {
              PlayPreloadCache.warmBangumi(p.seasonId ?? 0, p.epId ?? 0, false);
            } else if (p.isLive !== true && p.bvid !== '') {
              PlayPreloadCache.warmVideo(p.bvid, p.cid);
            }
          }
          p.forcePlayerPage = true;
          pushFreshPlayerRoute(this.stack, p);
        }
      })

      // 全局悬浮迷你音频播放条（独立「听」模式跨页常驻；视频后台听模式下点击直返详情页恢复画面）
      AudioMiniBar({
        onOpenVideo: (p: PlayerRouteParam) => {
          HeroTransition.clearPendingPlayerSource();
          if (p.isBangumi === true && ((p.seasonId ?? 0) > 0 || (p.epId ?? 0) > 0)) {
            PlayPreloadCache.warmBangumi(p.seasonId ?? 0, p.epId ?? 0, false);
          } else if (p.isLive !== true && p.bvid !== '') {
            PlayPreloadCache.warmVideo(p.bvid, p.cid);
          }
          p.forcePlayerPage = true;
          p.forceVideoMode = true;
          pushFreshPlayerRoute(this.stack, p);
        }
      })

      // 全屏沉浸式音频播放器（华为音乐风格跟手滑动展开与点选形变展开宿主，置于播控条之上、Toast 之下）
      if (this.audioCoverMounted) {
        this.audioPlayerExpandLayer()
      }

      // 冷启动与设置页启动预览：居中展示与桌面一致的应用图标并柔和融出（不阻塞首页渲染）
      if (this.launchSplashActive && this.launchSplashIcon !== null) {
        LaunchIconSplashOverlay({
          splashIcon: this.launchSplashIcon,
          forceDismissTick: this.launchSplashForceDismissTick,
          onFinished: () => {
            this.finishLaunchSplash();
          }
        })
      }

      // 顶层液态玻璃弹簧 Toast 宿主（预览模态打开时隐身，由 bindContentCover 内顶层 GlassToastHost 接管，避免双阴影与被卡片遮挡）
      Row() {
        GlassToastHost()
      }
      .width('100%')
      .height('100%')
      .opacity(this.videoPreviewOpen ? 0 : 1)
      .hitTestBehavior(HitTestMode.None)

      // 首页零权限外部剪贴板链接快捷直达悬浮条：必须置于全屏 GlassToastHost 之后，避免鸿蒙 AceSecurityComponent 判定 PasteButton 被上层透明容器覆盖
      if (this.clipboardBannerChangeCount > 0 && this.privacyAccepted && !this.launchSplashActive && !this.bigImgOpen &&
        !this.audioPlayerSheetOpen && !this.videoPreviewOpen) {
        ClipboardLinkBanner({
          changeCount: this.clipboardBannerChangeCount,
          verifiedCandidate: this.clipboardBannerCandidate,
          verifiedKindLabel: this.clipboardBannerKindLabel,
          verifiedPreview: this.clipboardBannerPreview,
          fromBiliOfficial: this.clipboardBannerFromBiliOfficial,
          onDismiss: () => {
            this.dismissClipboardBanner();
          }
        })
      }

      // 独立 0x0 锚点挂载全屏模态视频长按详情大卡片（覆盖底栏/顶栏与任意页面，零列表开销）
      Row()
        .width(0)
        .height(0)
        .bindContentCover($$this.videoPreviewOpen, this.videoDetailPreviewCover(), {
          modalTransition: ModalTransition.NONE,
          backgroundColor: Color.Transparent,
          onWillDismiss: (action: DismissContentCoverAction) => {
            this.videoPreviewOpen = false;
            VideoDetailPreview.clear();
            action.dismiss();
          },
          onDisappear: () => {
            this.videoPreviewOpen = false;
            VideoDetailPreview.clear();
          }
        })

      // 独立 0x0 锚点挂载全屏模态大图查看器（覆盖半模态评论抽屉，支持一镜到底与默认平滑淡入双态 + SaveButton 保存原图）
      Row()
        .width(0)
        .height(0)
        .bindContentCover($$this.bigImgOpen, this.bigImgViewerCover(), {
          modalTransition: ModalTransition.NONE,
          backgroundColor: Color.Transparent,
          onAppear: () => {
            this.bigImgCoverVisible = true;
            this.bigImgCoverAppearSeq = this.bigImgAnimSeq;
            this.bigImgOpenPendingCover = false;
            this.bigImgPresentRetried = false;
            this.clearBigImgPresentWatchdog();
          },
          onWillDismiss: (action: DismissContentCoverAction) => {
            const decision: BigImageWillDismissAction = decideBigImageWillDismiss(
              this.bigImgOpen,
              this.bigImgClosing,
              this.bigImg
            );
            if (decision === 'force_dismiss') {
              this.finalizeBigImgClosed(this.bigImgAnimSeq);
              action.dismiss();
              return;
            }
            this.closeBigImg();
          },
          onDisappear: () => {
            const appearSeq: number = this.bigImgCoverAppearSeq;
            const curSeq: number = this.bigImgAnimSeq;
            this.bigImgCoverVisible = false;
            this.bigImgOpenPendingCover = false;
            this.clearBigImgPresentWatchdog();
            const snapState: BigImageDisappearStateSnapshot = {
              bigImgOpen: this.bigImgOpen,
              bigImg: this.bigImg,
              bigImgClosing: this.bigImgClosing,
              bigImgUrlsLength: this.bigImgUrls.length,
              viewerImgUrl: this.viewerImgUrl,
              bigImgHeroStage: this.bigImgHeroStage,
              bigImgContentVisible: this.bigImgContentVisible,
              bigImgDarkSurfaceActive: this.bigImgDarkSurfaceActive,
              bigImgSaveMenuOpen: this.bigImgSaveMenuOpen
            };
            if (!shouldScheduleBigImageDisappearCleanup(snapState, appearSeq, curSeq)) {
              return;
            }
            // 延后至下一宏任务补齐清理，严禁在 ModalTransition.NONE 同步 onDisappear（仍处于 Index.rerender 内）改写 @State
            if (this.bigImgDisappearCleanupTimer >= 0) {
              clearTimeout(this.bigImgDisappearCleanupTimer);
              this.bigImgDisappearCleanupTimer = -1;
            }
            this.bigImgDisappearCleanupTimer = setTimeout(() => {
              this.bigImgDisappearCleanupTimer = -1;
              if (this.bigImgAnimSeq !== curSeq || this.bigImgCoverVisible) {
                return;
              }
              this.finalizeBigImgClosed(curSeq);
            }, 0);
          }
        })
      // 大图查看器左右方向键切图锚点（仅在多图大图打开时动态挂载，避免在浅层节点拦截播放页方向键与常规输入框方向键）
      if (this.bigImgOpen && this.bigImgUrls.length > 1) {
        Row()
          .width(0)
          .height(0)
          .hitTestBehavior(HitTestMode.None)
          .keyboardShortcut(FunctionKey.DPAD_LEFT, [], () => {
            this.handleBigImgStep(-1);
          })
          .keyboardShortcut(FunctionKey.DPAD_RIGHT, [], () => {
            this.handleBigImgStep(1);
          })
      }
    }
    .id('balabala_theme_root')
    .width('100%')
    .height('100%')
    .onKeyPreIme((ev: KeyEvent): boolean => {
      return KeyboardShortcuts.dispatchPreImeKeyEvent(ev);
    })
    .onKeyEvent((ev: KeyEvent): boolean => {
      return KeyboardShortcuts.dispatchKeyEvent(ev);
    })
    .backgroundColor(this.playerFullscreenActive ? '#000000' : this.themeBg)
    .expandSafeArea([SafeAreaType.SYSTEM, SafeAreaType.CUTOUT], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM, SafeAreaEdge.START, SafeAreaEdge.END])
    .keyboardShortcut(FunctionKey.ESC, [], () => {
      this.handleShortcutBack(false);
    })
    .keyboardShortcut(FunctionKey.DPAD_LEFT, [ModifierKey.ALT], () => {
      this.handleShortcutBack(true);
    })
    .keyboardShortcut('k', [ModifierKey.CTRL], () => {
      this.handleShortcutSearch();
    })
    .keyboardShortcut('f', [ModifierKey.CTRL], () => {
      this.handleShortcutSearch();
    })
    .keyboardShortcut(',', [ModifierKey.CTRL], () => {
      this.handleShortcutSettings();
    })
    .keyboardShortcut('1', [ModifierKey.CTRL], () => {
      const vis: number[] = resolveVisiblePrimaryTabIndices(
        this.dockCustomOn, this.dockCapsuleItemsKey, this.listenEntryOn, this.dockBottomSlotsKey, this.dockTopItemsKey
      );
      if (vis.length > 0) {
        this.handleShortcutTab(this.dockCustomOn ? vis[0] : 0);
      }
    })
    .keyboardShortcut('2', [ModifierKey.CTRL], () => {
      const vis: number[] = resolveVisiblePrimaryTabIndices(
        this.dockCustomOn, this.dockCapsuleItemsKey, this.listenEntryOn, this.dockBottomSlotsKey, this.dockTopItemsKey
      );
      if (this.dockCustomOn) {
        if (vis.length > 1) {
          this.handleShortcutTab(vis[1]);
        }
      } else {
        this.handleShortcutTab(1);
      }
    })
    .keyboardShortcut('3', [ModifierKey.CTRL], () => {
      const vis: number[] = resolveVisiblePrimaryTabIndices(
        this.dockCustomOn, this.dockCapsuleItemsKey, this.listenEntryOn, this.dockBottomSlotsKey, this.dockTopItemsKey
      );
      if (this.dockCustomOn) {
        if (vis.length > 2) {
          this.handleShortcutTab(vis[2]);
        }
      } else {
        this.handleShortcutTab(2);
      }
    })
    .keyboardShortcut('4', [ModifierKey.CTRL], () => {
      const vis: number[] = resolveVisiblePrimaryTabIndices(
        this.dockCustomOn, this.dockCapsuleItemsKey, this.listenEntryOn, this.dockBottomSlotsKey, this.dockTopItemsKey
      );
      if (this.dockCustomOn) {
        if (vis.length > 3) {
          this.handleShortcutTab(vis[3]);
        }
      } else if (this.listenEntryOn) {
        this.handleShortcutTab(3);
      }
    })
    .keyboardShortcut(FunctionKey.F11, [], () => {
      KeyboardShortcuts.dispatchPlayerAction('fullscreen');
    })
    .keyboardShortcut(FunctionKey.F5, [], () => {
      this.handleShortcutRefresh();
    })
    .keyboardShortcut('r', [ModifierKey.CTRL], () => {
      this.handleShortcutRefresh();
    })
    .keyboardShortcut('m', [ModifierKey.CTRL], () => {
      KeyboardShortcuts.dispatchPlayerAction('mute');
    })
    .keyboardShortcut('d', [ModifierKey.CTRL], () => {
      KeyboardShortcuts.dispatchPlayerAction('danmaku');
    })
  }
}
