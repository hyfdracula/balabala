import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { ArrayDataSource } from '../../common/ArrayDataSource';
import { AppCtx } from '../../common/AppCtx';
import { AppIconCatalog } from '../../common/AppIconCatalog';
import { BiliLinkNavigator } from '../../common/BiliLinkNavigator';
import { ClipboardAuthorizedReadResult, ClipboardLinkDetector } from '../../common/ClipboardLinkDetector';
import {
  CLIPBOARD_LINK_PROMPT_SCOPE_ALL_WEB,
  CLIPBOARD_LINK_PROMPT_SCOPE_STRICT,
  ClipboardLinkPromptScope,
  normalizeClipboardLinkPromptScope
} from '../../common/ClipboardLinkRules';
import { FloatingBarSpec } from '../../common/Chrome';
import {
  EXIT_CONFIRM_DIALOG,
  EXIT_CONFIRM_DIRECT,
  EXIT_CONFIRM_DOUBLE_BACK,
  ExitConfirmMode,
  exitConfirmModeShortLabel,
  exitConfirmModeSubtitle,
  exitConfirmModeToastFeedback,
  normalizeExitConfirmMode
} from '../../common/ExitConfirmPolicy';
import {
  IMAGE_SAVE_LOCATION_ASK_FOLDER,
  IMAGE_SAVE_LOCATION_DOWNLOAD_DIR,
  IMAGE_SAVE_LOCATION_GALLERY,
  ImageSaveLocationMode,
  imageSaveLocationShortLabel,
  imageSaveLocationSubtitle,
  imageSaveLocationToastFeedback,
  normalizeImageSaveLocationMode
} from '../../common/ImageSaveRules';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { KeyboardShortcuts } from '../../common/KeyboardShortcuts';
import { LegalDocKind } from '../../common/LegalDocs';
import { LegalSheet } from '../../common/LegalSheet';
import { Mat } from '../../common/Mat';
import { ANIM_SPEED_BALANCED, BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import {
  formatWechatSettingsStatusText,
  resolveEffectiveWechatShareConfig
} from '../../common/WechatShareProtocol';
import { Toast } from '../../common/Toast';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { BiliAuthApi } from '../../core/api/BiliAuthApi';
import { PrefsTelemetryClient } from '../../core/api/PrefsTelemetryClient';
import { XiaoXingRouteParam } from '../../core/api/XiaoXingHelpers';
import { DafeiyuRuleEngine } from '../../core/filter/DafeiyuRuleEngine';
import { BiliHttp } from '../../core/net/BiliHttp';
import { NetUtil } from '../../core/net/NetUtil';
import {
  ALL_SIMPLE_SETTINGS_ITEMS,
  AppSettings,
  formatResetModifiedBadge,
  gesturePresetDisplayName,
  PrefsStore
} from '../../core/storage/PrefsStore';
import { formatDanmakuPositionSummary } from '../../core/danmaku/DanmakuTopAvoidRules';
import {
  formatDefaultCacheQualitySettingValue,
  normalizeDefaultCacheQuality,
  OFFLINE_CACHE_SETTING_OPTIONS,
  OfflineCacheSettingOption
} from '../../core/storage/OfflineCacheQualityRules';
import { OfflineCacheManager } from '../../core/storage/OfflineCacheManager';
import {
  formatBgOfflineDownloadSubtitle,
  formatBgOfflineDownloadToast
} from '../../core/storage/OfflineDownloadBgRules';
import { normalizeWidgetDataSource, widgetDataSourceBadge } from '../../widget/WidgetProtocol';
import { isContinuousPlayerInfoBox } from '../player/PlayerInfoBoxStylePolicy';
import {
  formatOfflinePlayExpandListSubtitle,
  formatOfflinePlayExpandListToast
} from '../player/PlayerOfflineListPolicy';
import { summarizeAdvancedVisual } from './SettingsAppearancePages';
import { SettingsModeSwitcherCard } from './SettingsModeSwitcherCard';
import {
  formatUpdateCheckRowSubtitle,
  formatUpdateCheckRowTitle
} from '../../core/update/QuietStartUpdateRules';
import { QuietStartUpdateService } from '../../core/update/QuietStartUpdateService';
import {
  summarizeHomeFeed,
  summarizeMineDisplay,
  summarizeSearchPrefs
} from './SettingsHomeSearchPages';
import {
  displaySearchItemTitle,
  makeSettingsAnchorParam,
  matchSettingsSearchRank,
  normalizeSettingsSearchText,
  SearchableSettingItem,
  SETTINGS_SEARCH_INDEX
} from './SettingsRegistry';
import {
  formatCenterSwipeFsShortLabel,
  isStoryAutoModeActive,
  resolveInlineSearchScrolledOut,
  resolveSettingsMainSectionIds,
  resolveSettingsMainSectionScrollIndex,
  resolveSettingsPageBackAction,
  resolveSettingsSearchCloseBtnAction,
  resolveSettingsSearchHitPlan,
  resolveSettingsSearchViewMode,
  resolveStoryAutoModeToggleUpdate,
  SETTINGS_QUICK_GUIDE_CHIPS,
  SettingsMainSectionId,
  SettingsMainSectionTarget,
  SettingsPageBackAction,
  SettingsSearchHitPlan,
  shouldConsumeSettingsPageBackAction,
  shouldShowSettingsHeaderSearchBtn,
  StoryAutoModeToggleUpdate
} from './SettingsSearchRules';
import { SettingsResetSheet } from './SettingsResetSheet';
import {
  hasUnseenNewBadgeForParent,
  isSearchItemNewBadgeActive,
  isSettingNewBadgeActive
} from './SettingsNewBadgeCatalog';
import {
  OptionSheetContent,
  PickOption,
  qualityShortName,
  SettingsBottomSpacer,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsSplitToggleRow,
  SettingsToggleRow,
  settingsFootnotePadH,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupGap,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsInsetRowPadH,
  settingsPageOuterPadH
} from './SettingsWidgets';

const CACHE_QUALITY_OPTIONS: PickOption[] = OFFLINE_CACHE_SETTING_OPTIONS.map((opt: OfflineCacheSettingOption): PickOption => ({
  id: opt.id,
  label: opt.label,
  desc: opt.desc
}));

const EXIT_CONFIRM_OPTIONS: PickOption[] = [
  {
    id: EXIT_CONFIRM_DIALOG,
    label: '确认弹框（默认）',
    desc: '在主页侧滑或按返回弹出「退出应用」确认弹框，保留原有交互'
  },
  {
    id: EXIT_CONFIRM_DOUBLE_BACK,
    label: '连续两次侧滑退出',
    desc: '首次侧滑或按返回底部轻提示，2 秒内再次侧滑直接退出'
  },
  {
    id: EXIT_CONFIRM_DIRECT,
    label: '直接退出',
    desc: '在主页侧滑或按返回不提示，直接退出至后台'
  }
];

const IMAGE_SAVE_LOCATION_OPTIONS: PickOption[] = [
  {
    id: IMAGE_SAVE_LOCATION_GALLERY,
    label: '系统相册（默认）',
    desc: '一键保存至系统图库，长按大图也可随时点「另存位置」自选文件夹'
  },
  {
    id: IMAGE_SAVE_LOCATION_ASK_FOLDER,
    label: '每次选择保存位置',
    desc: '保存图片与无弹幕截图时调用系统文件选择器自选文件夹与文件名（不显示在系统图库）'
  },
  {
    id: IMAGE_SAVE_LOCATION_DOWNLOAD_DIR,
    label: '下载目录直存',
    desc: '免重复选目录直接存入文件管理 Download 应用专属目录（不显示在系统图库）'
  }
];

/**
 * 设置主页面（7 大清晰信息分组 + 底部显示模式）：
 * - 外观与显示 / 播放与手势 / 首页与动态 / AI 与效率 / 过滤与屏蔽 / 同步与通用 / 关于；
 * - 搜索索引与简洁模式清单统一源自 SettingsRegistry，搜索命中支持直达二级页并自动滚动高亮目标设置区块；
 * - 零裸 Toggle，通过 settingsRev 与 onShown 双保险实时同步跨页设置变更。
 */
@Component
export struct SettingsPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings');
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PURE_BLACK_DARK) pureBlackDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageProp('animationSpeed') animationSpeed: string = ANIM_SPEED_BALANCED;
  @StorageLink('simpleSettingsMode') @Watch('onSimpleModeStorageChanged') simpleSettingsMode: boolean = false;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;
  @StorageLink(StorageKeys.SETTINGS_NEW_BADGE_REV) settingsNewBadgeRev: number = 0;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.UPDATE_CHECKING) updateChecking: boolean = false;
  @StorageLink(StorageKeys.UPDATE_AVAILABLE_VER) updateAvailableVer: string = '';

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private isLoggedIn: boolean = false;
  @State private cacheSizeText: string = '计算中...';
  @State private searchOpen: boolean = false;
  @State private searchQuery: string = '';
  @State private searchAutoFocus: boolean = false;
  @State private inlineSearchScrolledOut: boolean = false;
  @State private headerScrolled: boolean = false;
  @State private cacheSheetOpen: boolean = false;
  @State private imageSaveLocSheetOpen: boolean = false;
  @State private exitConfirmSheetOpen: boolean = false;
  @State private aboutSheetOpen: boolean = false;
  @State private linkGuideSheetOpen: boolean = false;
  @State private legalSheetOpen: boolean = false;
  @State private legalKind: LegalDocKind = 'privacy';
  @State private prefsTelemetryEnabled: boolean = PrefsStore.isPrefsTelemetryEnabled();
  @State private resetSheetOpen: boolean = false;
  @State private modifiedSettingsCount: number = 0;
  @State private entered: boolean = true;
  @State private bloomSettled: boolean = true;

  private wave: BloomWaveTracker = new BloomWaveTracker();
  private scroller: Scroller = new Scroller();
  private searchScroller: Scroller = new Scroller();
  private readonly sectionSource: ArrayDataSource<SettingsMainSectionId> = new ArrayDataSource<SettingsMainSectionId>();
  private sectionIds: SettingsMainSectionId[] = [];
  private searchInputCtrl: TextInputController = new TextInputController();
  private readonly shortcutId: string = KeyboardShortcuts.allocId('settings_home');
  private enterTimer: number = -1;
  private bloomSettleTimer: number = -1;
  private scrollTimer: number = -1;
  private lastRev: number = -1;
  private pageDisposed: boolean = false;
  private cacheMeasureSeq: number = 0;

  private clearBloomSettleTimer(): void {
    if (this.bloomSettleTimer >= 0) {
      clearTimeout(this.bloomSettleTimer);
      this.bloomSettleTimer = -1;
    }
  }

  private settleBloomImmediately(): void {
    this.clearBloomSettleTimer();
    this.wave.markSettled();
    if (!this.entered) {
      this.entered = true;
    }
    if (!this.bloomSettled) {
      this.bloomSettled = true;
    }
  }

  aboutToAppear(): void {
    this.syncFromStore();
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.entered = false;
      this.bloomSettled = false;
      this.wave.armEnter(() => {
        this.entered = true;
        this.clearBloomSettleTimer();
        this.bloomSettleTimer = setTimeout(() => {
          this.bloomSettleTimer = -1;
          if (!this.pageDisposed) {
            this.wave.markSettled();
            this.bloomSettled = true;
          }
        }, Motion.scaleDuration(860, this.animationSpeed, 400));
      });
    } else {
      this.entered = true;
      this.bloomSettled = true;
      this.wave.markSettled();
    }
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    this.wave.cancelEnter();
    this.clearBloomSettleTimer();
    this.pageTrans.unbind();
    this.unregisterShortcutHandlers();
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    if (this.scrollTimer >= 0) {
      clearTimeout(this.scrollTimer);
      this.scrollTimer = -1;
    }
  }

  private registerShortcutHandlers(): void {
    KeyboardShortcuts.registerBackHandler(this.shortcutId, (): boolean => {
      return this.tryConsumeInPageBack();
    });
    KeyboardShortcuts.registerSearchFocusHandler(this.shortcutId, (): boolean => {
      this.focusOrOpenSearchBar();
      return true;
    });
  }

  private unregisterShortcutHandlers(): void {
    KeyboardShortcuts.unregisterBackHandler(this.shortcutId);
    KeyboardShortcuts.unregisterSearchFocusHandler(this.shortcutId);
  }

  private hasAnyOpenSheet(): boolean {
    return this.cacheSheetOpen ||
      this.imageSaveLocSheetOpen ||
      this.exitConfirmSheetOpen ||
      this.aboutSheetOpen ||
      this.linkGuideSheetOpen ||
      this.legalSheetOpen ||
      this.resetSheetOpen;
  }

  private closeAllSheets(): void {
    this.cacheSheetOpen = false;
    this.imageSaveLocSheetOpen = false;
    this.exitConfirmSheetOpen = false;
    this.aboutSheetOpen = false;
    this.linkGuideSheetOpen = false;
    this.legalSheetOpen = false;
    this.resetSheetOpen = false;
  }

  private tryConsumeInPageBack(): boolean {
    const action: SettingsPageBackAction = resolveSettingsPageBackAction({
      hasOpenSheet: this.hasAnyOpenSheet(),
      searchOpen: this.searchOpen
    });
    if (!shouldConsumeSettingsPageBackAction(action)) {
      return false;
    }
    if (action === 'close_sheet') {
      this.closeAllSheets();
      return true;
    }
    this.closeSearchBar(true);
    return true;
  }

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
  }

  private onSimpleModeStorageChanged(): void {
    this.syncMainSections();
  }

  private syncMainSections(): void {
    const next: SettingsMainSectionId[] = resolveSettingsMainSectionIds(
      this.simpleSettingsMode,
      this.cfg.simpleSettingsVisibleIds
    );
    this.sectionIds = next;
    this.sectionSource.sync(next, (secId: SettingsMainSectionId): string => secId);
  }

  private syncFromStore(): void {
    this.cfg = PrefsStore.settings();
    this.syncMainSections();
    this.modifiedSettingsCount = PrefsStore.inspectResetDefaults().totalModified;
    this.lastRev = this.settingsRev;
    this.isLoggedIn = BiliHttp.hasLoginCookie();
    const cachedBytes: number = NetUtil.peekCachedCacheBytes();
    if (cachedBytes >= 0) {
      this.cacheSizeText = Format.bytes(cachedBytes);
    }
    void this.refreshCacheSizeAsync(false);
  }

  private async refreshCacheSizeAsync(forceRefresh: boolean): Promise<void> {
    const seq: number = ++this.cacheMeasureSeq;
    await Motion.awaitTransitionSettle(520);
    if (this.pageDisposed || seq !== this.cacheMeasureSeq) {
      return;
    }
    const bytes: number = await NetUtil.measureCacheBytesAsync(forceRefresh);
    if (this.pageDisposed || seq !== this.cacheMeasureSeq) {
      return;
    }
    this.cacheSizeText = Format.bytes(bytes);
  }

  private save(mutator: (c: AppSettings) => void): void {
    const s: AppSettings = PrefsStore.settings();
    mutator(s);
    PrefsStore.saveSettings(s);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    this.cfg = PrefsStore.settings();
    this.syncMainSections();
    this.modifiedSettingsCount = PrefsStore.inspectResetDefaults().totalModified;
  }

  private useBloom(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private bloomAnimActive(): boolean {
    return this.useBloom() && this.entered && !this.bloomSettled;
  }

  private cardDist(key: string, fallback: number): number {
    return this.wave.distanceOf(key, fallback);
  }

  private cardDelayOf(key: string, fallback: number): number {
    return Motion.bloomDelayByDistance(this.cardDist(key, fallback), Motion.BASE_DELAY_SECONDARY, this.animationSpeed);
  }

  private stopSearchEditing(): void {
    try {
      this.searchInputCtrl.stopEditing();
    } catch (_e) {
    }
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch (_e) {
    }
  }

  private syncInlineSearchScrollState(): void {
    if (this.pageDisposed) {
      return;
    }
    let y: number = 0;
    try {
      const off = (this.searchOpen ? this.searchScroller : this.scroller).currentOffset();
      if (off !== undefined && off !== null && Number.isFinite(off.yOffset)) {
        y = off.yOffset;
      }
    } catch (_e) {
      return;
    }
    const nextHeaderScrolled: boolean = FloatingBarSpec.titleScrolledAt(y, this.headerScrolled);
    if (nextHeaderScrolled !== this.headerScrolled) {
      this.headerScrolled = nextHeaderScrolled;
    }
    if (this.searchOpen) {
      return;
    }
    const next: boolean = resolveInlineSearchScrolledOut(y, this.inlineSearchScrolledOut);
    if (next !== this.inlineSearchScrolledOut) {
      this.getUIContext().animateTo(Motion.flagshipSnappy(0, this.animationSpeed), () => {
        this.inlineSearchScrolledOut = next;
      });
    }
  }

  private openSearchBar(): void {
    this.searchAutoFocus = true;
    this.getUIContext().animateTo(Motion.flagshipSnappy(0, this.animationSpeed), () => {
      this.searchOpen = true;
      this.inlineSearchScrolledOut = false;
      this.headerScrolled = false;
    });
    try {
      this.searchScroller.scrollTo({ xOffset: 0, yOffset: 0 });
    } catch (_e) {
    }
  }

  private openSearchWithQuery(query: string): void {
    Haptics.tap();
    this.searchAutoFocus = false;
    this.stopSearchEditing();
    this.getUIContext().animateTo(Motion.flagshipSnappy(0, this.animationSpeed), () => {
      this.searchOpen = true;
      this.searchQuery = query;
      this.inlineSearchScrolledOut = false;
      this.headerScrolled = false;
    });
    try {
      this.searchScroller.scrollTo({ xOffset: 0, yOffset: 0 });
    } catch (_e) {
    }
  }

  private toggleStoryAutoModeQuick(nextEnabled: boolean): void {
    const upd: StoryAutoModeToggleUpdate = resolveStoryAutoModeToggleUpdate(
      this.cfg.storyAutoVertical,
      this.cfg.storyAutoAllVideos,
      nextEnabled
    );
    this.save((c: AppSettings) => {
      c.storyAutoVertical = upd.storyAutoVertical;
      c.storyAutoAllVideos = upd.storyAutoAllVideos;
    });
    Toast.ok(upd.toastText);
  }

  private storyAutoModeStatusSubtitle(): string {
    if (this.cfg.storyAutoAllVideos) {
      return '当前所有视频默认进竖屏模式 · 关闭右侧开关恢复普通播放页';
    }
    if (this.cfg.storyAutoVertical) {
      return '当前竖屏视频自动进 Story · 关闭右侧开关恢复普通播放页';
    }
    return '已关闭自动竖屏模式 · 打开视频将保持普通播放页（点击定位设置）';
  }

  private closeSearchBar(animated: boolean = true): void {
    this.searchAutoFocus = false;
    this.stopSearchEditing();
    if (animated) {
      this.getUIContext().animateTo(Motion.flagshipSnappy(0, this.animationSpeed), () => {
        this.searchOpen = false;
        this.searchQuery = '';
        this.inlineSearchScrolledOut = false;
        this.headerScrolled = false;
      });
    } else {
      this.searchOpen = false;
      this.searchQuery = '';
      this.inlineSearchScrolledOut = false;
      this.headerScrolled = false;
    }
    try {
      this.scroller.scrollTo({ xOffset: 0, yOffset: 0 });
    } catch (_e) {
    }
  }

  private focusOrOpenSearchBar(): void {
    if (!this.searchOpen) {
      this.openSearchBar();
      return;
    }
    try {
      this.getUIContext().getFocusController().requestFocus('settings_search_bar_input');
    } catch (_e) {
    }
  }

  private accentShortLabel(): string {
    const map: Record<string, string> = {
      'pink': '粉',
      'blue': '蓝',
      'green': '绿',
      'amber': '琥',
      'purple': '紫',
      'red': '红',
      'cyan': '青',
      'slate': '墨'
    };
    const v: string | undefined = map[this.cfg.accentId];
    return v !== undefined ? v : '粉';
  }

  private themeShortLabel(): string {
    if (this.cfg.themeMode === 'dark') {
      return '深色';
    }
    if (this.cfg.themeMode === 'light') {
      return '浅色';
    }
    return '跟随系统';
  }

  private gesturePresetLabel(): string {
    return gesturePresetDisplayName(this.cfg.gesturePreset);
  }

  private aiSummaryStatusLabel(): string {
    if (!this.cfg.aiSummaryOn) {
      return this.cfg.asrEnabled ? '仅转写开' : '已关闭';
    }
    const base: string = this.cfg.aiApiKey.trim() !== ''
      ? (this.cfg.aiPreferOfficial ? '官方优先' : '自定义模型')
      : 'B站官方';
    const tabHidden: boolean = this.cfg.infoPanelTabs.indexOf('ai') < 0;
    if (tabHidden) {
      return base + ' · 标签已隐藏';
    }
    return this.cfg.asrEnabled ? (base + ' · 转写开') : base;
  }

  private isRowVis(id: string): boolean {
    if (!this.simpleSettingsMode) {
      return true;
    }
    return this.cfg.simpleSettingsVisibleIds.indexOf(id) >= 0;
  }

  private hasParentNewBadge(parentId: string): boolean {
    if (this.settingsNewBadgeRev < 0) {
      return false;
    }
    return hasUnseenNewBadgeForParent(parentId, AppCtx.appVersion(), PrefsStore.getSeenSettingNewBadgeIds());
  }

  private isSearchHitNewBadge(searchId: string): boolean {
    return isSearchItemNewBadgeActive(searchId, AppCtx.appVersion());
  }

  private anyRowVis(ids: string[]): boolean {
    if (!this.simpleSettingsMode) {
      return true;
    }
    for (let i = 0; i < ids.length; i++) {
      if (this.cfg.simpleSettingsVisibleIds.indexOf(ids[i]) >= 0) {
        return true;
      }
    }
    return false;
  }

  private isSearchItemVisible(it: SearchableSettingItem): boolean {
    if (!this.simpleSettingsMode) {
      return true;
    }
    if (it.simpleId !== undefined && it.simpleId !== '') {
      return this.cfg.simpleSettingsVisibleIds.indexOf(it.simpleId) >= 0;
    }
    return it.basic;
  }

  private setSimpleSettingsMode(v: boolean, showToast: boolean = true): void {
    if (v === this.simpleSettingsMode) {
      return;
    }
    this.cacheSheetOpen = false;
    this.imageSaveLocSheetOpen = false;
    this.aboutSheetOpen = false;
    this.linkGuideSheetOpen = false;
    this.resetSheetOpen = false;
    this.getUIContext().animateTo(Motion.readingOpts(this.animationSpeed), () => {
      this.simpleSettingsMode = v;
    });
    this.save((c: AppSettings) => {
      c.simpleSettingsMode = v;
    });
    if (showToast) {
      Toast.ok(v ? '已切换至简洁模式（已配参数继续生效）' : '已切换至完整模式，展开全部设置项');
    }
  }

  private filteredSearchItems(): SearchableSettingItem[] {
    const prefixHits: SearchableSettingItem[] = [];
    const exactHits: SearchableSettingItem[] = [];
    const titleHits: SearchableSettingItem[] = [];
    const kwHits: SearchableSettingItem[] = [];
    for (let i = 0; i < SETTINGS_SEARCH_INDEX.length; i++) {
      const it: SearchableSettingItem = SETTINGS_SEARCH_INDEX[i];
      if (!this.isSearchItemVisible(it)) {
        continue;
      }
      const rank: number = matchSettingsSearchRank(it, this.searchQuery, this.simpleSettingsMode, true);
      if (rank >= 4) {
        prefixHits.push(it);
      } else if (rank === 3) {
        exactHits.push(it);
      } else if (rank === 2) {
        titleHits.push(it);
      } else if (rank === 1) {
        kwHits.push(it);
      }
    }
    return prefixHits.concat(exactHits).concat(titleHits).concat(kwHits);
  }

  private hasHiddenAdvancedSearchMatches(): boolean {
    if (!this.simpleSettingsMode) {
      return false;
    }
    if (normalizeSettingsSearchText(this.searchQuery) === '') {
      return false;
    }
    for (let i = 0; i < SETTINGS_SEARCH_INDEX.length; i++) {
      const it: SearchableSettingItem = SETTINGS_SEARCH_INDEX[i];
      if (!this.isSearchItemVisible(it) && matchSettingsSearchRank(it, this.searchQuery, false, false) > 0) {
        return true;
      }
    }
    return false;
  }

  private scrollToMainSection(target: SettingsMainSectionTarget): void {
    if (this.scrollTimer >= 0) {
      clearTimeout(this.scrollTimer);
    }
    this.scrollTimer = setTimeout(() => {
      this.scrollTimer = -1;
      if (this.pageDisposed) {
        return;
      }
      try {
        if (target === 'top') {
          this.scroller.scrollEdge(Edge.Top);
          return;
        }
        if (target === 'bottom') {
          this.scroller.scrollEdge(Edge.Bottom);
          return;
        }
        const idx: number = resolveSettingsMainSectionScrollIndex(this.sectionIds, target);
        if (idx >= 0) {
          this.scroller.scrollToIndex(idx, true, ScrollAlign.START);
        }
      } catch (_e) {
      }
    }, 60);
  }

  private openSearchHit(it: SearchableSettingItem): void {
    const plan: SettingsSearchHitPlan = resolveSettingsSearchHitPlan(it.route);
    this.searchAutoFocus = plan.nextAutoFocus;
    if (plan.shouldDismissKeyboard) {
      this.stopSearchEditing();
    }
    if (!plan.keepSearchOpen) {
      this.searchOpen = false;
      this.inlineSearchScrolledOut = false;
    }
    if (plan.clearSearchQuery) {
      this.searchQuery = '';
    }
    if (plan.kind === 'push_route') {
      if (plan.pushRoute !== '') {
        this.stack.pushPathByName(plan.pushRoute, makeSettingsAnchorParam(it.anchorId));
      }
      return;
    }
    if (plan.kind === 'open_sheet') {
      if (plan.sheetTarget === 'exit_confirm') {
        this.exitConfirmSheetOpen = true;
      } else if (plan.sheetTarget === 'image_save_location') {
        this.imageSaveLocSheetOpen = true;
      } else if (plan.sheetTarget === 'about') {
        this.aboutSheetOpen = true;
      } else if (plan.sheetTarget === 'check_update') {
        void QuietStartUpdateService.checkManual();
      } else if (plan.sheetTarget === 'privacy') {
        this.legalKind = 'privacy';
        this.legalSheetOpen = true;
      } else if (plan.sheetTarget === 'link_guide') {
        this.linkGuideSheetOpen = true;
      } else if (plan.sheetTarget === 'reset_defaults') {
        this.resetSheetOpen = true;
      }
      return;
    }
    if (plan.mainSectionTarget !== 'none') {
      this.scrollToMainSection(plan.mainSectionTarget);
    }
  }

  @Builder
  cacheQualitySheet() {
    OptionSheetContent({
      title: '默认缓存清晰度',
      options: CACHE_QUALITY_OPTIONS,
      selectedId: String(normalizeDefaultCacheQuality(this.cfg.defaultCacheQuality)),
      onPick: (id: string) => {
        const qn: number = Number(id);
        this.save((c: AppSettings) => {
          c.defaultCacheQuality = normalizeDefaultCacheQuality(qn);
        });
        this.cacheSheetOpen = false;
      }
    })
      .id('settings_cache_quality_sheet')
  }

  private activeImageSaveLocation(): ImageSaveLocationMode {
    return normalizeImageSaveLocationMode(this.cfg.imageSaveLocation);
  }

  @Builder
  imageSaveLocationSheet() {
    OptionSheetContent({
      title: '图片保存位置',
      options: IMAGE_SAVE_LOCATION_OPTIONS,
      selectedId: this.activeImageSaveLocation(),
      onPick: (id: string) => {
        const nextMode: ImageSaveLocationMode = normalizeImageSaveLocationMode(id);
        this.save((c: AppSettings) => {
          c.imageSaveLocation = nextMode;
        });
        this.imageSaveLocSheetOpen = false;
        Toast.info(imageSaveLocationToastFeedback(nextMode));
      }
    })
      .id('settings_image_save_location_sheet')
  }

  private activeExitConfirmMode(): ExitConfirmMode {
    return normalizeExitConfirmMode(this.cfg.exitConfirmMode, this.cfg.exitConfirmDialog);
  }

  @Builder
  exitConfirmSheet() {
    OptionSheetContent({
      title: '退出应用二次确认',
      options: EXIT_CONFIRM_OPTIONS,
      selectedId: this.activeExitConfirmMode(),
      onPick: (id: string) => {
        const nextMode: ExitConfirmMode = normalizeExitConfirmMode(id, true);
        this.save((c: AppSettings) => {
          c.exitConfirmMode = nextMode;
          c.exitConfirmDialog = nextMode === EXIT_CONFIRM_DIALOG;
        });
        this.exitConfirmSheetOpen = false;
        Toast.info(exitConfirmModeToastFeedback(nextMode));
      }
    })
      .id('settings_exit_confirm_sheet')
  }

  private async openClipboardBiliLink(result: PasteButtonOnClickResult): Promise<void> {
    if (result !== PasteButtonOnClickResult.SUCCESS) {
      Toast.info('未能读取剪贴板，请重试');
      return;
    }
    try {
      const readRes: ClipboardAuthorizedReadResult = await ClipboardLinkDetector.readAuthorizedMatch();
      if (!readRes.hasContent) {
        Toast.info('剪贴板为空，请先复制 B 站链接或 BV/av 号');
        return;
      }
      if (readRes.match === null) {
        Toast.info('未在剪贴板中识别到 B 站链接（支持 BV/av/b23.tv/bili2233.cn/bilibili.com）');
        return;
      }
      this.linkGuideSheetOpen = false;
      Haptics.success();
      void BiliLinkNavigator.open({
        stack: this.stack,
        rawUrl: readRes.match.candidate
      });
    } catch (_e) {
      Toast.err('读取剪贴板失败，请重试');
    }
  }

  @Builder
  linkGuideStepRow(num: string, title: string, desc: string) {
    Row({ space: 10 }) {
      Text(num)
        .fontSize(11.5)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.pal.accentInk)
        .width(22)
        .height(22)
        .textAlign(TextAlign.Center)
        .borderRadius(11)
        .backgroundColor(this.pal.accent)
      Column({ space: 2 }) {
        Text(title)
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.fg)
          .width('100%')
        Text(desc)
          .fontSize(Tokens.fsCaption)
          .fontColor(this.pal.dim)
          .lineHeight(17)
          .width('100%')
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
  }

  @Builder
  linkGuideSheet() {
    Column({ space: 11 }) {
      Text('微信、QQ 与外部 B 站链接唤起引导')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.pal.fg)
        .width('100%')

      Text('BalaBala 已注册 bilibili://、bili:// 与鸿蒙系统分享接收通道。纯血鸿蒙的「默认应用」仅覆盖浏览器、视频文件等系统类别，且 b23.tv / bili2233.cn / bilibili.com 网页直达（App Linking）受 B 站官网域名校验限制仅授予官方客户端，因此系统「BalaBala 应用信息页」中不会显示「默认应用 / 默认打开」选项；同时 QQ 内直接点击 B 站链接或在 QQ 内置网页点「打开 App」也仅走官方 App Linking（不触发 bilibili://）。从 QQ / 微信打开请使用以下方式：')
        .fontSize(Tokens.fsCaption)
        .fontColor(this.pal.dim)
        .lineHeight(18)
        .width('100%')

      Column({ space: 10 }) {
        this.linkGuideStepRow(
          '1',
          'QQ / 微信内点开 B 站卡片或链接',
          '在内置页面点右上角「···」选「系统分享 / 分享到其他应用」→「BalaBala」；或选「在浏览器打开」转到华为浏览器后，再点网页「打开 App」通过 bilibili:// 协议拉起 BalaBala。'
        )
        this.linkGuideStepRow(
          '2',
          '复制分享链接或文案一键直达',
          '在官方哔哩哔哩复制链接切回首页将自动弹出快捷粘贴条；从 QQ / 微信 / 浏览器复制的链接可点下方安全「粘贴」或在搜索框直接粘贴（也可按需开启兼容所有网页链接）。'
        )
        this.linkGuideStepRow(
          '3',
          '若本机同时安装了官方哔哩哔哩',
          '官方版通过 B 站域名校验会优先接管网页卡片；如需在浏览器点「打开 App」直接进 BalaBala，可在系统「应用和元服务」中停用或卸载官方版，或改用系统分享与粘贴直达。'
        )
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 11, bottom: 11 })
      .borderRadius(Tokens.rCard)
      .backgroundColor(this.pal.surface2)

      Column({ space: 8 }) {
        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text('切回首页自动提示剪贴板链接')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
              .width('100%')
            Text(
              !this.cfg.clipboardLinkPrompt
                ? '已关闭自动弹窗，仍可随时点击下方安全「粘贴」直达 B 站链接'
                : (normalizeClipboardLinkPromptScope(this.cfg.clipboardLinkPromptScope) === CLIPBOARD_LINK_PROMPT_SCOPE_ALL_WEB
                  ? '兼容微信 / QQ / 浏览器链接；鸿蒙零权限无法预读域名，普通网页链接也会单次提示'
                  : '精准防误弹：零权限下绝不对普通非 B 站网页弹窗，仅本地已授权校验或官方哔哩哔哩来源时提示')
            )
              .fontSize(11)
              .fontColor(this.pal.dim)
              .lineHeight(15)
              .width('100%')
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Toggle({ type: ToggleType.Switch, isOn: this.cfg.clipboardLinkPrompt })
            .id('settings_clipboard_link_prompt_toggle')
            .selectedColor(this.pal.accent)
            .onChange((v: boolean) => {
              if (v !== this.cfg.clipboardLinkPrompt) {
                this.save((c: AppSettings) => { c.clipboardLinkPrompt = v; });
                Toast.info(v ? '已开启首页剪贴板链接快捷提示' : '已关闭首页剪贴板链接快捷提示');
              }
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.cfg.clipboardLinkPrompt) {
          Row({ space: 8 }) {
            Row() {
              Text('精准防误弹（推荐）')
                .fontSize(11.5)
                .fontWeight(
                  normalizeClipboardLinkPromptScope(this.cfg.clipboardLinkPromptScope) === CLIPBOARD_LINK_PROMPT_SCOPE_STRICT
                    ? FontWeight.Medium
                    : FontWeight.Regular
                )
                .fontColor(
                  normalizeClipboardLinkPromptScope(this.cfg.clipboardLinkPromptScope) === CLIPBOARD_LINK_PROMPT_SCOPE_STRICT
                    ? this.pal.accentInk
                    : this.pal.fg
                )
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .id('settings_clipboard_scope_strict')
            .layoutWeight(1)
            .height(32)
            .padding({ left: 8, right: 8 })
            .borderRadius(Tokens.rPill)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .backgroundColor(
              normalizeClipboardLinkPromptScope(this.cfg.clipboardLinkPromptScope) === CLIPBOARD_LINK_PROMPT_SCOPE_STRICT
                ? this.pal.accent
                : this.pal.surface
            )
            .border({
              width: 0.75,
              color: normalizeClipboardLinkPromptScope(this.cfg.clipboardLinkPromptScope) === CLIPBOARD_LINK_PROMPT_SCOPE_STRICT
                ? this.pal.accent
                : this.pal.line
            })
            .onClick(() => {
              const cur: ClipboardLinkPromptScope = normalizeClipboardLinkPromptScope(this.cfg.clipboardLinkPromptScope);
              if (cur !== CLIPBOARD_LINK_PROMPT_SCOPE_STRICT) {
                Haptics.tap();
                this.save((c: AppSettings) => {
                  c.clipboardLinkPromptScope = CLIPBOARD_LINK_PROMPT_SCOPE_STRICT;
                });
                Toast.info('已切换为精准防误弹，非 B 站普通网页链接不再弹窗');
              }
            })

            Row() {
              Text('兼容微信 / QQ 网页')
                .fontSize(11.5)
                .fontWeight(
                  normalizeClipboardLinkPromptScope(this.cfg.clipboardLinkPromptScope) === CLIPBOARD_LINK_PROMPT_SCOPE_ALL_WEB
                    ? FontWeight.Medium
                    : FontWeight.Regular
                )
                .fontColor(
                  normalizeClipboardLinkPromptScope(this.cfg.clipboardLinkPromptScope) === CLIPBOARD_LINK_PROMPT_SCOPE_ALL_WEB
                    ? this.pal.accentInk
                    : this.pal.fg
                )
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .id('settings_clipboard_scope_all_web')
            .layoutWeight(1)
            .height(32)
            .padding({ left: 8, right: 8 })
            .borderRadius(Tokens.rPill)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .backgroundColor(
              normalizeClipboardLinkPromptScope(this.cfg.clipboardLinkPromptScope) === CLIPBOARD_LINK_PROMPT_SCOPE_ALL_WEB
                ? this.pal.accent
                : this.pal.surface
            )
            .border({
              width: 0.75,
              color: normalizeClipboardLinkPromptScope(this.cfg.clipboardLinkPromptScope) === CLIPBOARD_LINK_PROMPT_SCOPE_ALL_WEB
                ? this.pal.accent
                : this.pal.line
            })
            .onClick(() => {
              const cur: ClipboardLinkPromptScope = normalizeClipboardLinkPromptScope(this.cfg.clipboardLinkPromptScope);
              if (cur !== CLIPBOARD_LINK_PROMPT_SCOPE_ALL_WEB) {
                Haptics.tap();
                this.save((c: AppSettings) => {
                  c.clipboardLinkPromptScope = CLIPBOARD_LINK_PROMPT_SCOPE_ALL_WEB;
                });
                Toast.info('已切换为兼容所有网页链接（零权限无法预读域名，普通外链会提示一次）');
              }
            })
          }
          .width('100%')
        }
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 9, bottom: 10 })
      .borderRadius(Tokens.rCard)
      .backgroundColor(this.pal.surface2)

      Row({ space: 10 }) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.gearshape'))
            .fontSize(15)
            .fontColor([this.pal.fg])
          Text('应用和元服务')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.fg)
            .maxLines(1)
        }
        .id('settings_link_guide_apps_btn')
        .height(40)
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.pal.surface2)
        .border({ width: 0.75, color: this.pal.line })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => {
          Haptics.tap();
          void AppCtx.openSystemAppsSettings().then((ok: boolean) => {
            if (!ok) {
              Toast.info('请在系统「设置 → 应用和元服务」中管理已安装应用');
            }
          });
        })

        PasteButton({
          icon: PasteIconStyle.LINES,
          text: PasteDescription.PASTE,
          buttonType: ButtonType.Capsule
        })
          .id('settings_link_guide_paste_btn')
          .height(40)
          .iconSize(15)
          .fontSize(13.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accentInk)
          .iconColor(this.pal.accentInk)
          .backgroundColor(this.pal.accent)
          .textIconSpace(6)
          .padding({ left: 18, right: 18, top: 8, bottom: 8 })
          .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
            void this.openClipboardBiliLink(result);
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 28 })
    .id('settings_link_guide_sheet')
  }

  @Builder
  aboutSheet() {
    Column({ space: 12 }) {
      Text('关于 BalaBala')
        .fontSize(Tokens.fsSection)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.pal.fg)
        .width('100%')

      Text('BalaBala v1.8.23')
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.pal.fg)
        .width('100%')

      Text('开源的鸿蒙原生哔哩哔哩第三方客户端，遵循 GPL-3.0 协议。')
        .fontSize(Tokens.fsFoot)
        .fontColor(this.pal.dim)
        .lineHeight(20)
        .width('100%')

      Row({ space: 10 }) {
        SymbolGlyph($r('sys.symbol.person_2'))
          .fontSize(17)
          .fontColor([this.pal.accent])
        Column({ space: 2 }) {
          Text('QQ 交流群')
            .fontSize(Tokens.fsCaption)
            .fontColor(this.pal.dim2)
          Text('1131519744')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text('复制群号')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accent)
          .padding({ left: 12, right: 12, top: 6, bottom: 6 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accentSoft)
      }
      .width('100%')
      .padding({ left: 14, right: 12, top: 10, bottom: 10 })
      .borderRadius(Tokens.rCard)
      .backgroundColor(this.pal.surface2)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
      .onClick(() => {
        if (Format.copyText('1131519744')) {
          Haptics.success();
          Toast.ok('已复制 QQ 群号：1131519744');
        }
      })

      Text('协议参考与致谢：PiliPlus、小电视空降助手（bsbsb.top）。所有账号凭据、筛选规则与 API 密钥均仅保存在当前设备本地，绝不上传至任何第三方服务器。')
        .fontSize(Tokens.fsCaption)
        .fontColor(this.pal.dim2)
        .lineHeight(18)
        .width('100%')

      Row({ space: 8 }) {
        Text('检查更新')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.accentInk)
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accent)
          .id('settings_about_sheet_check_update_btn')
          .onClick(() => {
            Haptics.tap();
            this.aboutSheetOpen = false;
            void QuietStartUpdateService.checkManual();
          })
        Text('隐私政策')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accent)
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accentSoft)
          .onClick(() => {
            Haptics.tap();
            this.aboutSheetOpen = false;
            this.legalKind = 'privacy';
            this.legalSheetOpen = true;
          })
        Text('用户协议')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accent)
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accentSoft)
          .onClick(() => {
            Haptics.tap();
            this.aboutSheetOpen = false;
            this.legalKind = 'terms';
            this.legalSheetOpen = true;
          })
        Text('开源许可')
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accent)
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accentSoft)
          .onClick(() => {
            Haptics.tap();
            this.aboutSheetOpen = false;
            this.legalKind = 'licenses';
            this.legalSheetOpen = true;
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 28 })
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

  @Builder
  resetDefaultsSheet() {
    SettingsResetSheet({
      showBackupShortcut: true,
      onOpenBackup: () => {
        this.stack.pushPathByName('settings_webdav', null);
      },
      onResetDone: () => {
        this.syncFromStore();
      },
      onClose: () => {
        this.resetSheetOpen = false;
      }
    })
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '设置',
      topInset: this.topInset,
      scrolled: this.headerScrolled,
      showSearch: shouldShowSettingsHeaderSearchBtn(this.searchOpen, this.inlineSearchScrolledOut),
      searchOpen: this.searchOpen,
      searchQuery: this.searchQuery,
      searchAutoFocus: this.searchAutoFocus,
      searchInputCtrl: this.searchInputCtrl,
      searchGeoId: 'settings_search_bar',
      onBack: () => {
        if (!this.tryConsumeInPageBack()) {
          this.stack.pop();
        }
      },
      onSearchTap: () => {
        this.openSearchBar();
      },
      onSearchChange: (v: string) => {
        this.searchQuery = v;
      },
      onSearchClose: () => {
        if (resolveSettingsSearchCloseBtnAction(this.searchQuery) === 'clear_query') {
          this.searchQuery = '';
        } else {
          this.closeSearchBar(true);
        }
      }
    })
  }

  @Builder
  rowDivider() {
    Row()
      .width('100%')
      .height(0.5)
      .backgroundColor(this.pal.lineSoft)
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        if (resolveSettingsSearchViewMode(this.searchOpen, this.searchQuery) !== 'main') {
          Scroll(this.searchScroller) {
            if (resolveSettingsSearchViewMode(this.searchOpen, this.searchQuery) === 'results') {
            Column({ space: 8 }) {
              Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

              if (this.filteredSearchItems().length > 0) {
                Column() {
                  ForEach(this.filteredSearchItems(), (it: SearchableSettingItem, idx: number) => {
                    if (idx > 0) {
                      this.rowDivider()
                    }
                    if (it.id === 'sr_story_auto_vertical') {
                      SettingsSplitToggleRow({
                        icon: $r('sys.symbol.rectangle_portrait_on_rectangle_portrait'),
                        title: displaySearchItemTitle(it, this.simpleSettingsMode),
                        subtitle: this.storyAutoModeStatusSubtitle(),
                        isOn: isStoryAutoModeActive(this.cfg.storyAutoVertical, this.cfg.storyAutoAllVideos),
                        showNewBadge: this.isSearchHitNewBadge(it.id),
                        newBadgeId: 'settings_new_badge_search_' + it.id,
                        onTap: () => {
                          this.openSearchHit(it);
                        },
                        onChanged: (v: boolean) => {
                          this.toggleStoryAutoModeQuick(v);
                        }
                      })
                        .id('settings_search_hit_' + it.id)
                    } else if (it.id === 'sr_center_swipe_fullscreen') {
                      SettingsLinkRow({
                        icon: $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
                        title: displaySearchItemTitle(it, this.simpleSettingsMode),
                        subtitle: it.subtitle ?? ('分组：' + it.group),
                        valueText: formatCenterSwipeFsShortLabel(this.cfg.centerSwipeFullscreen),
                        showNewBadge: this.isSearchHitNewBadge(it.id),
                        newBadgeId: 'settings_new_badge_search_' + it.id,
                        onTap: () => {
                          this.openSearchHit(it);
                        }
                      })
                        .id('settings_search_hit_' + it.id)
                    } else if (it.route === '__ai_content_label__') {
                      SettingsSplitToggleRow({
                        icon: $r('sys.symbol.wand_and_stars'),
                        title: '显示 AI 内容辨识标签',
                        subtitle: it.subtitle ?? ('分组：' + it.group),
                        isOn: this.cfg.showAiContentLabel,
                        showNewBadge: this.isSearchHitNewBadge(it.id),
                        newBadgeId: 'settings_new_badge_search_' + it.id,
                        onTap: () => {
                          this.openSearchHit(it);
                        },
                        onChanged: (v: boolean) => {
                          this.save((c: AppSettings) => { c.showAiContentLabel = v; });
                          Toast.info(v ? '已开启 AI 内容辨识标签' : '已关闭 AI 内容辨识标签');
                        }
                      })
                        .id('settings_search_hit_' + it.id)
                    } else if (it.route === '__incognito__') {
                      SettingsSplitToggleRow({
                        icon: $r('sys.symbol.eye_slash'),
                        title: '无痕观看模式',
                        subtitle: it.subtitle ?? ('分组：' + it.group),
                        isOn: this.cfg.incognitoMode,
                        showNewBadge: this.isSearchHitNewBadge(it.id),
                        newBadgeId: 'settings_new_badge_search_' + it.id,
                        onTap: () => {
                          this.openSearchHit(it);
                        },
                        onChanged: (v: boolean) => {
                          this.save((c: AppSettings) => { c.incognitoMode = v; });
                          Toast.info(v ? '已开启无痕模式' : '已恢复观看历史记录');
                        }
                      })
                        .id('settings_search_hit_' + it.id)
                    } else if (it.route === '__link_guide__') {
                      SettingsSplitToggleRow({
                        icon: $r('sys.symbol.link'),
                        title: '用 BalaBala 打开哔哩哔哩链接',
                        subtitle: '支持微信 / QQ / 浏览器 / 系统分享唤起 · 点击查看引导与粘贴直达',
                        isOn: this.cfg.openBiliLinks,
                        showNewBadge: this.isSearchHitNewBadge(it.id),
                        newBadgeId: 'settings_new_badge_search_' + it.id,
                        onTap: () => {
                          this.openSearchHit(it);
                        },
                        onChanged: (v: boolean) => {
                          this.save((c: AppSettings) => { c.openBiliLinks = v; });
                          Toast.info(v ? '已开启外部 B 站链接自动跳转' : '已关闭外部链接自动跳转（点击此项仍可查看引导）');
                        }
                      })
                        .id('settings_search_hit_' + it.id)
                    } else if (it.id === 'sr_bg_offline_download') {
                      SettingsSplitToggleRow({
                        icon: $r('sys.symbol.cloud_and_arrow_down'),
                        title: '后台离线缓存',
                        subtitle: formatBgOfflineDownloadSubtitle(this.cfg.bgOfflineDownload),
                        isOn: this.cfg.bgOfflineDownload,
                        showNewBadge: this.isSearchHitNewBadge(it.id),
                        newBadgeId: 'settings_new_badge_search_' + it.id,
                        onTap: () => {
                          this.openSearchHit(it);
                        },
                        onChanged: (v: boolean) => {
                          this.save((c: AppSettings) => { c.bgOfflineDownload = v; });
                          OfflineCacheManager.syncBackgroundDownloadSetting(v);
                          Toast.info(formatBgOfflineDownloadToast(v));
                        }
                      })
                        .id('settings_search_hit_' + it.id)
                    } else if (it.id === 'sr_cache_save_gallery') {
                      SettingsSplitToggleRow({
                        icon: $r('sys.symbol.picture_on_square'),
                        title: '缓存后自动保存到图库',
                        subtitle: it.subtitle ?? ('分组：' + it.group),
                        isOn: this.cfg.autoSaveCacheToGallery,
                        showNewBadge: this.isSearchHitNewBadge(it.id),
                        newBadgeId: 'settings_new_badge_search_' + it.id,
                        onTap: () => {
                          this.openSearchHit(it);
                        },
                        onChanged: (v: boolean) => {
                          this.save((c: AppSettings) => { c.autoSaveCacheToGallery = v; });
                          Toast.info(v
                            ? '已开启：离线缓存完成后将自动保存至系统图库'
                            : '已关闭自动保存至图库（仍可在离线缓存页手动保存）');
                        }
                      })
                        .id('settings_search_hit_' + it.id)
                    } else if (it.id === 'sr_offline_play_expand_list') {
                      SettingsSplitToggleRow({
                        icon: $r('sys.symbol.list_bullet'),
                        title: '离线播放下方展开全部离线视频',
                        subtitle: formatOfflinePlayExpandListSubtitle(true),
                        isOn: this.cfg.offlinePlayExpandList,
                        showNewBadge: this.isSearchHitNewBadge(it.id),
                        newBadgeId: 'settings_new_badge_search_' + it.id,
                        onTap: () => {
                          this.openSearchHit(it);
                        },
                        onChanged: (v: boolean) => {
                          this.save((c: AppSettings) => { c.offlinePlayExpandList = v; });
                          Toast.ok(formatOfflinePlayExpandListToast(v));
                        }
                      })
                        .id('settings_search_hit_' + it.id)
                    } else if (it.route === '__image_save_location__') {
                      SettingsLinkRow({
                        icon: $r('sys.symbol.folder'),
                        title: '图片保存位置',
                        subtitle: imageSaveLocationSubtitle(this.activeImageSaveLocation()),
                        valueText: imageSaveLocationShortLabel(this.activeImageSaveLocation()),
                        showArrow: true,
                        showNewBadge: this.isSearchHitNewBadge(it.id),
                        newBadgeId: 'settings_new_badge_search_' + it.id,
                        onTap: () => {
                          this.openSearchHit(it);
                        }
                      })
                        .id('settings_search_image_save_location_row')
                    } else if (it.route === '__exit_confirm__') {
                      SettingsLinkRow({
                        icon: $r('sys.symbol.exclamationmark_circle_fill'),
                        title: '退出应用二次确认',
                        subtitle: exitConfirmModeSubtitle(this.activeExitConfirmMode()),
                        valueText: exitConfirmModeShortLabel(this.activeExitConfirmMode()),
                        showArrow: true,
                        showNewBadge: this.isSearchHitNewBadge(it.id),
                        newBadgeId: 'settings_new_badge_search_' + it.id,
                        onTap: () => {
                          this.openSearchHit(it);
                        }
                      })
                        .id('settings_search_exit_confirm_row')
                    } else if (it.route === '__reset_defaults__') {
                      SettingsLinkRow({
                        icon: $r('sys.symbol.arrow_counterclockwise'),
                        title: '恢复默认设置',
                        subtitle: '一键重置全部偏好为出厂默认（可选保留屏蔽规则与密钥，不退出账号）',
                        valueText: formatResetModifiedBadge(this.modifiedSettingsCount),
                        danger: true,
                        showArrow: true,
                        showNewBadge: this.isSearchHitNewBadge(it.id),
                        newBadgeId: 'settings_new_badge_search_' + it.id,
                        onTap: () => {
                          this.openSearchHit(it);
                        }
                      })
                        .id('settings_search_reset_defaults_row')
                    } else {
                      SettingsLinkRow({
                        icon: $r('sys.symbol.magnifyingglass'),
                        title: displaySearchItemTitle(it, this.simpleSettingsMode),
                        subtitle: it.subtitle !== undefined && it.subtitle !== '' ? it.subtitle : ('分组：' + it.group),
                        showNewBadge: this.isSearchHitNewBadge(it.id),
                        newBadgeId: 'settings_new_badge_search_' + it.id,
                        onTap: () => {
                          this.openSearchHit(it);
                        }
                      })
                        .id('settings_search_hit_' + it.id)
                    }
                  }, (it: SearchableSettingItem) => it.id + '_' + (this.simpleSettingsMode ? '1' : '0'))
                }
                .width('100%')
                .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
                .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
                .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
                .clip(true)
              } else if (this.hasHiddenAdvancedSearchMatches()) {
                Column({ space: 10 }) {
                  Text('「' + this.searchQuery.trim() + '」位于完整模式，当前简洁模式已隐藏')
                    .fontSize(Tokens.fsFoot)
                    .fontColor(this.pal.dim)
                    .lineHeight(20)
                    .textAlign(TextAlign.Center)
                    .width('100%')
                  Text('切换至完整模式并查看')
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.accentInk)
                    .padding({ left: 18, right: 18, top: 9, bottom: 9 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.pal.accent)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                    .id('settings_search_switch_full_mode_btn')
                    .onClick(() => {
                      Haptics.tap();
                      this.setSimpleSettingsMode(false, true);
                    })
                }
                .width('100%')
                .padding({ left: 18, right: 18, top: 20, bottom: 20 })
                .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
                .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
                .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
                .alignItems(HorizontalAlign.Center)
              } else {
                Column({ space: 12 }) {
                  Text('未找到匹配的设置项')
                    .fontSize(Tokens.fsFoot)
                    .fontColor(this.pal.dim2)
                    .textAlign(TextAlign.Center)
                    .width('100%')
                  Row({ space: 6 }) {
                    SymbolGlyph($r('sys.symbol.AI_message'))
                      .fontSize(15)
                      .fontColor([this.pal.accentInk])
                    Text('问问小行「' + this.searchQuery.trim().slice(0, 14) + '」')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accentInk)
                      .maxLines(1)
                  }
                  .padding({ left: 16, right: 16, top: 9, bottom: 9 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accent)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .id('settings_search_ask_xiaoxing_btn')
                  .onClick(() => {
                    Haptics.tap();
                    const q: string = this.searchQuery.trim();
                    const param: XiaoXingRouteParam = { initialQuestion: q };
                    this.stack.pushPathByName('xiaoxing_assistant', param);
                  })
                }
                .width('100%')
                .padding({ top: 24, bottom: 24 })
                .alignItems(HorizontalAlign.Center)
              }

              SettingsBottomSpacer()
            }
            .width('100%')
            .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
            .padding({
              left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp),
              right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp)
            })
          } else if (resolveSettingsSearchViewMode(this.searchOpen, this.searchQuery) === 'guide') {
            Column({ space: 10 }) {
              Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

              SettingsGroupTitle({ label: '大家常搜' })

              Flex({ wrap: FlexWrap.Wrap }) {
                ForEach(SETTINGS_QUICK_GUIDE_CHIPS, (chip: string, idx: number) => {
                  Text(chip)
                    .id('settings_search_guide_chip_' + idx)
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.fg)
                    .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                    .margin({ right: 8, bottom: 8 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
                    .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                    .onClick(() => {
                      this.openSearchWithQuery(chip);
                    })
                }, (chip: string) => 'sgc_' + chip)
              }
              .width('100%')
              .padding({
                left: settingsFootnotePadH(this.playerInfoBoxStyle, this.winWidthVp),
                right: settingsFootnotePadH(this.playerInfoBoxStyle, this.winWidthVp)
              })

              SettingsGroupTitle({ label: '新手高频直达' })

              Column() {
                SettingsSplitToggleRow({
                  icon: $r('sys.symbol.rectangle_portrait_on_rectangle_portrait'),
                  title: '自动竖屏模式（关闭即用普通播放页）',
                  subtitle: this.storyAutoModeStatusSubtitle(),
                  isOn: isStoryAutoModeActive(this.cfg.storyAutoVertical, this.cfg.storyAutoAllVideos),
                  onTap: () => {
                    this.searchAutoFocus = false;
                    this.stopSearchEditing();
                    this.stack.pushPathByName('settings_player', makeSettingsAnchorParam('story_auto_vertical'));
                  },
                  onChanged: (v: boolean) => {
                    this.toggleStoryAutoModeQuick(v);
                  }
                })
                  .id('settings_guide_story_auto_row')
                this.rowDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.arrow_up_left_and_arrow_down_right'),
                  title: '下拉 / 上滑全屏（中区竖滑进退全屏）',
                  subtitle: '可切下滑进入全屏、上滑进入全屏或关闭中区竖滑手势',
                  valueText: formatCenterSwipeFsShortLabel(this.cfg.centerSwipeFullscreen),
                  onTap: () => {
                    this.searchAutoFocus = false;
                    this.stopSearchEditing();
                    this.stack.pushPathByName('settings_gesture', makeSettingsAnchorParam('center_swipe_fs'));
                  }
                })
                  .id('settings_guide_center_swipe_fs_row')
                this.rowDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.hand_tap'),
                  title: '手势方案（含 PiliPlus 下拉全屏等 9 套预设）',
                  subtitle: '一键切换主流手势方案，无需逐项调整',
                  valueText: this.gesturePresetLabel(),
                  onTap: () => {
                    this.searchAutoFocus = false;
                    this.stopSearchEditing();
                    this.stack.pushPathByName('settings_gesture', makeSettingsAnchorParam('preset'));
                  }
                })
                  .id('settings_guide_gesture_preset_row')
                this.rowDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.play_video'),
                  title: '默认画质与音质',
                  subtitle: 'Wi-Fi / 流量默认分辨率、HDR 与编码格式',
                  valueText: qualityShortName(this.cfg.wifiQuality),
                  onTap: () => {
                    this.searchAutoFocus = false;
                    this.stopSearchEditing();
                    this.stack.pushPathByName('settings_player', makeSettingsAnchorParam('quality'));
                  }
                })
                  .id('settings_guide_quality_row')
                this.rowDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.message_fill'),
                  title: '弹幕显示位置与样式设置',
                  subtitle: '调节弹幕显示区域、顶部边距、是否避让顶栏、字号与屏蔽词',
                  valueText: formatDanmakuPositionSummary(this.cfg.danmakuOn, this.cfg.danmakuArea, this.cfg.danmakuAvoidTopControls),
                  onTap: () => {
                    this.searchAutoFocus = false;
                    this.stopSearchEditing();
                    this.stack.pushPathByName('settings_danmaku', makeSettingsAnchorParam('dm_display'));
                  }
                })
                  .id('settings_guide_danmaku_row')
                this.rowDivider()
                SettingsSplitToggleRow({
                  icon: $r('sys.symbol.slider_horizontal_2'),
                  title: '简洁模式（精简设置项）',
                  subtitle: this.simpleSettingsMode
                    ? '已隐藏进阶设置入口，原有参数继续生效 · 点击自定义'
                    : '觉得设置项繁杂？一键精简入口，不影响已配置参数',
                  isOn: this.simpleSettingsMode,
                  onTap: () => {
                    this.searchAutoFocus = false;
                    this.stopSearchEditing();
                    this.stack.pushPathByName('settings_simple_mode', null);
                  },
                  onChanged: (v: boolean) => {
                    this.setSimpleSettingsMode(v, true);
                  }
                })
                  .id('settings_guide_simple_mode_row')
              }
              .id('settings_search_guide_card')
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clip(true)

              Text('支持直接输入口语关键词（如「如何关闭竖屏模式」「怎么设置下拉全屏」），点击上方标签可直接定位。')
                .fontSize(11.5)
                .fontColor(this.pal.dim2)
                .lineHeight(17)
                .width('100%')
                .padding({
                  left: settingsFootnotePadH(this.playerInfoBoxStyle, this.winWidthVp),
                  right: settingsFootnotePadH(this.playerInfoBoxStyle, this.winWidthVp),
                  top: 2
                })

              SettingsBottomSpacer()
            }
            .width('100%')
            .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
            .padding({
              left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp),
              right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp),
              top: 2
            })
          }
          }
          .width('100%')
          .height('100%')
          .align(Alignment.Top)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .onDidScroll(() => { this.syncInlineSearchScrollState(); })
          .onScrollStop(() => { this.syncInlineSearchScrollState(); })
        } else {
          List({ space: settingsGroupGap(this.playerInfoBoxStyle, 9), scroller: this.scroller }) {
            LazyForEach(this.sectionSource, (secId: SettingsMainSectionId) => {
              ListItem() {
                Column() {
                  Column({ space: settingsGroupGap(this.playerInfoBoxStyle, 9) }) {
                    if (secId === 'sec_top') {
              Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

              // 0.0 精简单一搜索入口（#690）：页顶仅展示一枚清爽搜索胶囊（移除框内冗余「搜索」按钮及主列表重复「常用」条），
              // 顶部栏搜索圆钮仅在向下滚动使本条离屏后接力显现；点按本条即进入搜索并展示完整「大家常搜」与「新手高频直达」。
              Row() {
                Row({ space: 8 }) {
                  SymbolGlyph($r('sys.symbol.magnifyingglass'))
                    .fontSize(15)
                    .maxFontScale(1.15)
                    .fontColor([this.pal.dim2])
                    .flexShrink(0)
                  Text('搜索设置，如 关闭竖屏模式、下拉全屏、画质...')
                    .fontSize(Tokens.fsFoot)
                    .fontColor(this.pal.dim2)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                }
                .id('settings_inline_search_bar')
                .accessibilityText('搜索设置')
                .width('100%')
                .height(40)
                .padding({ left: 14, right: 14 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(isContinuousPlayerInfoBox(this.playerInfoBoxStyle)
                  ? this.pal.surface2
                  : Mat.cardBg(this.hdsOn, this.pal))
                .border(isContinuousPlayerInfoBox(this.playerInfoBoxStyle)
                  ? { width: 0.75, color: this.pal.line }
                  : Mat.cardBorder(this.hdsOn, this.pal))
                .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
                .alignItems(VerticalAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
                .onClick(() => {
                  Haptics.tap();
                  this.openSearchBar();
                })
              }
              .width('100%')
              .padding({
                left: settingsInsetRowPadH(this.playerInfoBoxStyle, this.winWidthVp),
                right: settingsInsetRowPadH(this.playerInfoBoxStyle, this.winWidthVp)
              })
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.bloomAnimActive()
                ? Motion.bloomOpacityAnimByDist(this.cardDist('sg_search_guide', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('sg_search_guide')
              })
              .animation(this.bloomAnimActive()
                ? Motion.bloomTransformAnimByDist(this.cardDist('sg_search_guide', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                : null)
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('sg_search_guide', n); })

              // 0. 置顶醒目入口：问小行 AI 助手（实时查设置入口 / 故障排查 / 修单进度）
              Row({ space: 12 }) {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.AI_message'))
                    .fontSize(21)
                    .fontColor([this.pal.accentInk])
                }
                .width(40)
                .height(40)
                .borderRadius(12)
                .backgroundColor(this.pal.accent)

                Column({ space: 2 }) {
                  Row({ space: 6 }) {
                    Text('问小行 · AI 助手')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.pal.fg)
                      .maxLines(1)
                    Text('免费')
                      .fontSize(10.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accent)
                      .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.pal.accentSoft)
                  }
                  Text('查设置入口、排查播放卡顿、查已知问题修复进度')
                    .fontSize(Tokens.fsFoot)
                    .fontColor(this.pal.dim)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Row({ space: 3 }) {
                  Text('提问')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.accent)
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(13)
                    .fontColor([this.pal.accent])
                }
                .padding({ left: 10, right: 8, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
              }
              .width('100%')
              .padding({ left: 14, right: 12, top: 13, bottom: 13 })
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, true, this.winWidthVp, this.pal))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
              .id('settings_top_xiaoxing_card')
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.bloomAnimActive()
                ? Motion.bloomOpacityAnimByDist(this.cardDist('sg_xiaoxing', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('sg_xiaoxing')
              })
              .animation(this.bloomAnimActive()
                ? Motion.bloomTransformAnimByDist(this.cardDist('sg_xiaoxing', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                : null)
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('sg_xiaoxing', n); })
              .onClick(() => {
                Haptics.tap();
                this.stack.pushPathByName('xiaoxing_assistant', null);
              })
                    } else if (secId === 'sec_appear') {
              // 1. 外观与显示
              if (this.anyRowVis(['appearance', 'advanced_visual', 'app_icon', 'desktop_widget'])) {
                SettingsGroupTitle({
                  label: '外观与显示',
                  entered: this.entered,
                  distanceVp: this.bloomSettled ? -1 : this.cardDist('sg_appear', 0)
                })
                  .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('sg_appear', n); })

                Column() {
                  if (this.isRowVis('appearance')) {
                    SettingsLinkRow({
                      icon: $r('sys.symbol.paintpalette'),
                      title: '外观设置',
                      subtitle: this.simpleSettingsMode
                        ? '主题、纯黑护眼、主题色、字体缩放、导航栏自定义与动态更新数量'
                        : '主题、主题色、字体与界面缩放、条目与卡片样式、顶栏与底栏、动态更新数量',
                      valueText: this.themeShortLabel() + ' · ' + this.accentShortLabel(),
                      showNewBadge: this.hasParentNewBadge('appearance'),
                      newBadgeId: 'settings_new_badge_parent_appearance',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_appear', 36),
                      onTap: () => {
                        this.stack.pushPathByName('settings_appearance', null);
                      }
                    })
                  }
                  if (this.isRowVis('advanced_visual')) {
                    if (this.anyRowVis(['appearance'])) {
                      this.rowDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.sun_max'),
                      title: '高级视觉与光感',
                      subtitle: '光感皮肤、材质档位、顶部遮罩样式、搜索与播放页光感、动效（功耗相关）',
                      valueText: summarizeAdvancedVisual(this.cfg, this.hdsOn),
                      showNewBadge: this.hasParentNewBadge('advanced_visual'),
                      newBadgeId: 'settings_new_badge_parent_advanced_visual',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_appear', 36),
                      onTap: () => {
                        this.stack.pushPathByName('settings_advanced_visual', null);
                      }
                    })
                  }
                  if (this.isRowVis('app_icon')) {
                    if (this.anyRowVis(['appearance', 'advanced_visual'])) {
                      this.rowDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.paintbrush'),
                      title: '应用图标',
                      subtitle: '精选预设与 ' + AppIconCatalog.TOTAL_COMBINATIONS + ' 款样式配色自由定制' + ' · 冷启动画面设置',
                      valueText: AppIconCatalog.shortValueLabelOf(this.cfg.appIcon),
                      showNewBadge: this.hasParentNewBadge('app_icon'),
                      newBadgeId: 'settings_new_badge_parent_app_icon',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_appear', 36),
                      onTap: () => {
                        this.stack.pushPathByName('settings_icon', null);
                      }
                    })
                  }
                  if (this.isRowVis('desktop_widget')) {
                    if (this.anyRowVis(['appearance', 'advanced_visual', 'app_icon'])) {
                      this.rowDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.square_grid_2x2'),
                      title: '桌面小卡片',
                      subtitle: '添加哔哩推荐（2×2/2×4/4×4）与快捷直达卡片到鸿蒙桌面',
                      valueText: widgetDataSourceBadge(normalizeWidgetDataSource(this.cfg.widgetDataSource)),
                      showNewBadge: this.hasParentNewBadge('desktop_widget'),
                      newBadgeId: 'settings_new_badge_parent_desktop_widget',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_appear', 36),
                      onTap: () => {
                        this.stack.pushPathByName('settings_desktop_widget', null);
                      }
                    })
                      .id('settings_desktop_widget_row')
                  }
                }
                .width('100%')
                .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
                .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
                .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
                .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
                .clip(true)
                .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
                .animation(this.bloomAnimActive()
                  ? Motion.bloomOpacityAnimByDist(this.cardDist('sc_appear', 36), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                  : null)
                .scale({
                  x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  centerY: this.wave.scaleCenterY('sc_appear')
                })
                .animation(this.bloomAnimActive()
                  ? Motion.bloomTransformAnimByDist(this.cardDist('sc_appear', 36), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                  : null)
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('sc_appear', n); })
              }
                    } else if (secId === 'sec_play') {
              // 2. 播放与手势
              if (this.anyRowVis(['play_settings', 'danmaku', 'gesture', 'sponsor'])) {
                SettingsGroupTitle({
                  label: this.isRowVis('gesture') ? '播放与手势' : '播放',
                  entered: this.entered,
                  distanceVp: this.bloomSettled ? -1 : this.cardDist('sg_play', 200)
                })
                  .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('sg_play', n); })

                Column() {
                  if (this.isRowVis('play_settings')) {
                    SettingsLinkRow({
                      icon: $r('sys.symbol.play_fill'),
                      title: '播放设置',
                      subtitle: this.simpleSettingsMode
                        ? '竖屏模式开关、后台播放、仅音频/听音乐、自动播放、进度条、小窗与清晰度'
                        : '竖屏模式（Story 连刷）、后台播放、仅音频/听音乐、进度条、全屏、小窗与画质',
                      valueText: qualityShortName(this.cfg.wifiQuality),
                      showNewBadge: this.hasParentNewBadge('play_settings'),
                      newBadgeId: 'settings_new_badge_parent_play_settings',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_play', 240),
                      onTap: () => {
                        this.stack.pushPathByName('settings_player', null);
                      }
                    })
                  }
                  if (this.isRowVis('danmaku')) {
                    if (this.anyRowVis(['play_settings'])) {
                      this.rowDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.message_fill'),
                      title: '弹幕与字幕',
                      subtitle: this.simpleSettingsMode
                        ? '弹幕开关、显示位置与区域、避让顶栏、字号与字幕基础样式'
                        : '弹幕显示位置与区域、避让顶栏、样式、高能进度条、Pakku 与双语字幕',
                      valueText: this.cfg.danmakuOn ? '弹幕开' : '弹幕关',
                      showNewBadge: this.hasParentNewBadge('danmaku'),
                      newBadgeId: 'settings_new_badge_parent_danmaku',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_play', 240),
                      onTap: () => {
                        this.stack.pushPathByName('settings_danmaku', null);
                      }
                    })
                  }
                  if (this.isRowVis('gesture')) {
                    if (this.anyRowVis(['play_settings', 'danmaku'])) {
                      this.rowDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.hand_tap'),
                      title: '手势操控',
                      subtitle: '9 套预设、下拉/上滑全屏、双击/滑动/长按调速、Story 单击纯净、双指缩放与智感握姿',
                      valueText: this.gesturePresetLabel(),
                      showNewBadge: this.hasParentNewBadge('gesture'),
                      newBadgeId: 'settings_new_badge_parent_gesture',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_play', 240),
                      onTap: () => {
                        this.stack.pushPathByName('settings_gesture', null);
                      }
                    })
                  }
                  if (this.isRowVis('sponsor')) {
                    if (this.anyRowVis(['play_settings', 'danmaku', 'gesture'])) {
                      this.rowDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.paperplane_fill'),
                      title: '空降助手',
                      subtitle: '9 大类别跳过策略、自主提交与服务器状态',
                      valueText: this.cfg.sponsorBlockOn ? '已开启' : '已关闭',
                      showNewBadge: this.hasParentNewBadge('sponsor'),
                      newBadgeId: 'settings_new_badge_parent_sponsor',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_play', 240),
                      onTap: () => {
                        this.stack.pushPathByName('settings_sponsor', null);
                      }
                    })
                  }
                }
                .width('100%')
                .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
                .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
                .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
                .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
                .clip(true)
                .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
                .animation(this.bloomAnimActive()
                  ? Motion.bloomOpacityAnimByDist(this.cardDist('sc_play', 240), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                  : null)
                .scale({
                  x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  centerY: this.wave.scaleCenterY('sc_play')
                })
                .animation(this.bloomAnimActive()
                  ? Motion.bloomTransformAnimByDist(this.cardDist('sc_play', 240), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                  : null)
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('sc_play', n); })
              }
                    } else if (secId === 'sec_home') {
              // 3. 首页与动态（收敛原一级页平铺的 17 项首页/搜索杂项，层级均衡）
              if (this.anyRowVis(['home_feed', 'dyn_comment', 'search_prefs'])) {
                SettingsGroupTitle({
                  label: '首页与动态',
                  entered: this.entered,
                  distanceVp: this.bloomSettled ? -1 : this.cardDist('sg_home', 440)
                })
                  .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('sg_home', n); })

                Column() {
                  if (this.isRowVis('home_feed')) {
                    SettingsLinkRow({
                      icon: $r('sys.symbol.house'),
                      title: '首页与推荐',
                      subtitle: '首页自定义背景、推荐源、卡片与信息区样式、封面比例、播放量与发布时间、刷新策略、沉浸封面、Story 快捷键与底部独立「听」入口',
                      valueText: summarizeHomeFeed(this.cfg),
                      showNewBadge: this.hasParentNewBadge('home_feed'),
                      newBadgeId: 'settings_new_badge_parent_home_feed',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_home', 480),
                      onTap: () => {
                        this.stack.pushPathByName('settings_home_feed', null);
                      }
                    })
                  }
                  if (this.isRowVis('dyn_comment')) {
                    if (this.anyRowVis(['home_feed'])) {
                      this.rowDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.message_fill'),
                      title: '动态与评论',
                      subtitle: '动态左右滑切 UP（含卡片跟手）、动态详情页上滑隐藏顶栏、带货与口令软广过滤、隐藏直播通知、屏蔽抽奖通知、评论长按复制、评论信息框间距、楼中楼预览、评论详情楼主原评论、回复栏样式与排序、评论折叠与通用豁免',
                      valueText: this.cfg.defaultCommentSort === 2 ? '按时间' : '按热度',
                      showNewBadge: this.hasParentNewBadge('dyn_comment'),
                      newBadgeId: 'settings_new_badge_parent_dyn_comment',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_home', 480),
                      onTap: () => {
                        this.stack.pushPathByName('settings_dyn_comment', null);
                      }
                    })
                  }
                  if (this.isRowVis('search_prefs')) {
                    if (this.anyRowVis(['home_feed', 'dyn_comment'])) {
                      this.rowDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.magnifyingglass'),
                      title: '搜索与发现',
                      subtitle: '热搜/发现/历史板块排序、关闭搜索发现或热搜、直达搜索页、历史与联想建议',
                      valueText: summarizeSearchPrefs(this.cfg),
                      showNewBadge: this.hasParentNewBadge('search_prefs'),
                      newBadgeId: 'settings_new_badge_parent_search_prefs',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_home', 480),
                      onTap: () => {
                        this.stack.pushPathByName('settings_search', null);
                      }
                    })
                  }
                }
                .width('100%')
                .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
                .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
                .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
                .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
                .clip(true)
                .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
                .animation(this.bloomAnimActive()
                  ? Motion.bloomOpacityAnimByDist(this.cardDist('sc_home', 480), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                  : null)
                .scale({
                  x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  centerY: this.wave.scaleCenterY('sc_home')
                })
                .animation(this.bloomAnimActive()
                  ? Motion.bloomTransformAnimByDist(this.cardDist('sc_home', 480), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                  : null)
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('sc_home', n); })
              }
                    } else if (secId === 'sec_ai') {
              // 4. AI 与效率（将原分散在「搜索与过滤」的 AI 总结与转写模型合二为一并归入直觉分组）
              if (this.anyRowVis(['ai_summary', 'ai_content_label'])) {
                SettingsGroupTitle({
                  label: 'AI 与效率',
                  entered: this.entered,
                  distanceVp: this.bloomSettled ? -1 : this.cardDist('sg_ai', 620)
                })
                  .onSizeChange((_o: SizeOptions, n: SizeOptions) => {
                    this.wave.recordSize('sg_ai', n);
                  })

                Column() {
                  if (this.isRowVis('ai_summary')) {
                    SettingsLinkRow({
                      icon: $r('sys.symbol.wand_and_stars'),
                      title: 'AI 总结与语音转写',
                      subtitle: 'AI 总结总开关、播放页标签联动、模型接口与无字幕语音转写兜底',
                      valueText: this.aiSummaryStatusLabel(),
                      showNewBadge: this.hasParentNewBadge('ai_summary'),
                      newBadgeId: 'settings_new_badge_parent_ai_summary',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_ai', 660),
                      onTap: () => {
                        this.stack.pushPathByName('settings_ai', null);
                      }
                    })
                  }
                  if (this.isRowVis('ai_content_label')) {
                    if (this.anyRowVis(['ai_summary'])) {
                      this.rowDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.bolt_fill'),
                      title: '显示 AI 内容辨识标签',
                      subtitle: '在播放页、竖屏连刷、动态与卡片展示 B 站官方含 AI 生成标识',
                      isOn: this.cfg.showAiContentLabel,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_ai', 660),
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.showAiContentLabel = v; });
                      }
                    })
                  }
                }
                .width('100%')
                .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
                .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
                .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
                .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
                .clip(true)
                .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
                .animation(this.bloomAnimActive()
                  ? Motion.bloomOpacityAnimByDist(this.cardDist('sc_ai', 660), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                  : null)
                .scale({
                  x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  centerY: this.wave.scaleCenterY('sc_ai')
                })
                .animation(this.bloomAnimActive()
                  ? Motion.bloomTransformAnimByDist(this.cardDist('sc_ai', 660), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                  : null)
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('sc_ai', n); })
              }
                    } else if (secId === 'sec_filter') {
              // 5. 过滤与屏蔽（首页筛选 / 大肥鱼 Pro / 黑白名单与备注，单一真相源）
              if (this.anyRowVis(['home_filter', 'dafeiyu', 'blacklist'])) {
                SettingsGroupTitle({
                  label: '过滤与屏蔽',
                  entered: this.entered,
                  distanceVp: this.bloomSettled ? -1 : this.cardDist('sg_filter', 800)
                })
                  .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('sg_filter', n); })

                Column() {
                  if (this.isRowVis('home_filter')) {
                    SettingsLinkRow({
                      icon: $r('sys.symbol.funnel'),
                      title: '全站屏蔽与首页筛选',
                      subtitle: '质量档位、播放量/赞率阈值、充电专属屏蔽与方案管理',
                      valueText: this.cfg.homeFilter.enabled ? '已开启' : '',
                      showNewBadge: this.hasParentNewBadge('home_filter'),
                      newBadgeId: 'settings_new_badge_parent_home_filter',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_filter', 840),
                      onTap: () => {
                        this.stack.pushPathByName('settings_home_filter', null);
                      }
                    })
                  }
                  if (this.isRowVis('dafeiyu')) {
                    if (this.anyRowVis(['home_filter'])) {
                      this.rowDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.lock_shield_fill'),
                      title: '打击大肥鱼 Pro',
                      subtitle: '可选智能评分 / 大肥鱼四档规则（小杯·标准·杀戮）/ 双引擎评论净化',
                      valueText: DafeiyuRuleEngine.shortStatusLabel(this.cfg),
                      showNewBadge: this.hasParentNewBadge('dafeiyu'),
                      newBadgeId: 'settings_new_badge_parent_dafeiyu',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_filter', 840),
                      onTap: () => {
                        this.stack.pushPathByName('settings_dafeiyu', null);
                      }
                    })
                  }
                  if (this.isRowVis('blacklist')) {
                    if (this.anyRowVis(['home_filter', 'dafeiyu'])) {
                      this.rowDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.nosign'),
                      title: '黑白名单与 UP 备注',
                      subtitle: '本地无限拉黑、B 站账号黑名单同步、共享白名单与 UP 备注',
                      showNewBadge: this.hasParentNewBadge('blacklist'),
                      newBadgeId: 'settings_new_badge_parent_blacklist',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_filter', 840),
                      onTap: () => {
                        this.stack.pushPathByName('settings_blacklist', null);
                      }
                    })
                  }
                }
                .width('100%')
                .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
                .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
                .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
                .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
                .clip(true)
                .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
                .animation(this.bloomAnimActive()
                  ? Motion.bloomOpacityAnimByDist(this.cardDist('sc_filter', 840), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                  : null)
                .scale({
                  x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  centerY: this.wave.scaleCenterY('sc_filter')
                })
                .animation(this.bloomAnimActive()
                  ? Motion.bloomTransformAnimByDist(this.cardDist('sc_filter', 840), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                  : null)
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('sc_filter', n); })
              }
                    } else if (secId === 'sec_general') {
              // 6. 同步与通用
              if (this.anyRowVis([
                'webdav', 'mine_modules', 'incognito', 'open_bili_links', 'wechat_share_card',
                'wifi_download', 'bg_offline_download', 'cache_quality', 'cache_save_gallery', 'offline_play_list', 'image_save_location', 'quick_fav', 'exit_confirm', 'clear_cache', 'reset_defaults'
              ])) {
                SettingsGroupTitle({
                  label: '同步与通用',
                  entered: this.entered,
                  distanceVp: this.bloomSettled ? -1 : this.cardDist('sg_general', 1000)
                })
                  .onSizeChange((_o: SizeOptions, n: SizeOptions) => {
                    this.wave.recordSize('sg_general', n);
                  })

                Column() {
                  if (this.isRowVis('webdav')) {
                    SettingsLinkRow({
                      icon: $r('sys.symbol.arrow_left_arrow_right'),
                      title: '设置导入导出与多设备同步',
                      subtitle: '导出/导入 JSON 文件、局域网直连同步与 WebDAV 云备份',
                      valueText: this.cfg.webDavUrl !== '' ? 'WebDAV 已配置' : '文件 · 局域网',
                      showNewBadge: this.hasParentNewBadge('webdav'),
                      newBadgeId: 'settings_new_badge_parent_webdav',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_general', 1040),
                      onTap: () => {
                        this.stack.pushPathByName('settings_webdav', null);
                      }
                    })
                      .id('settings_webdav_row')
                  }
                  if (this.isRowVis('mine_modules')) {
                    if (this.anyRowVis(['webdav'])) {
                      this.rowDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.slider_horizontal_2'),
                      title: '我的页显示设置',
                      subtitle: '自定义顶部快捷按钮与排序、底部模块排序、稍后再看预览、消息中心与大会员徽标',
                      valueText: summarizeMineDisplay(this.cfg, this.simpleSettingsMode),
                      showNewBadge: this.hasParentNewBadge('mine_modules'),
                      newBadgeId: 'settings_new_badge_parent_mine_modules',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_general', 1040),
                      onTap: () => {
                        this.stack.pushPathByName('settings_mine_display', null);
                      }
                    })
                  }
                  if (this.isRowVis('incognito')) {
                    if (this.anyRowVis(['webdav', 'mine_modules'])) {
                      this.rowDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.eye_slash'),
                      title: '无痕观看模式',
                      subtitle: '不记录本机观看历史，不上报 B 站云端播放进度',
                      isOn: this.cfg.incognitoMode,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_general', 1040),
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.incognitoMode = v; });
                        Toast.info(v ? '已开启无痕模式' : '已恢复观看历史记录');
                      }
                    })
                  }
                  if (this.isRowVis('open_bili_links')) {
                    if (this.anyRowVis(['webdav', 'mine_modules', 'incognito'])) {
                      this.rowDivider()
                    }
                    SettingsSplitToggleRow({
                      icon: $r('sys.symbol.link'),
                      title: '用 BalaBala 打开哔哩哔哩链接',
                      subtitle: 'QQ / 微信 / 浏览器 / 系统分享与剪贴板直达 · 点击查看鸿蒙唤起引导',
                      isOn: this.cfg.openBiliLinks,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_general', 1040),
                      onTap: () => {
                        this.linkGuideSheetOpen = true;
                      },
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.openBiliLinks = v; });
                        Toast.info(v ? '已开启外部 B 站链接自动跳转' : '已关闭外部链接自动跳转（点击此项仍可查看引导）');
                      }
                    })
                      .id('settings_open_bili_links_row')
                  }
                  if (this.isRowVis('wechat_share_card')) {
                    if (this.anyRowVis(['webdav', 'mine_modules', 'incognito', 'open_bili_links'])) {
                      this.rowDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.message_on_message'),
                      title: '微信链接分享卡片',
                      subtitle: '配置微信开放平台 AppID、缩略图链接卡片与系统分享限制说明',
                      valueText: formatWechatSettingsStatusText(
                        resolveEffectiveWechatShareConfig(
                          this.cfg.wechatShareAppId,
                          this.cfg.wechatShareStyle,
                          this.cfg.wechatShareScene
                        )
                      ),
                      showNewBadge: this.hasParentNewBadge('wechat_share_card'),
                      newBadgeId: 'settings_new_badge_parent_wechat_share_card',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_general', 1040),
                      onTap: () => {
                        this.stack.pushPathByName('settings_wechat_share', null);
                      }
                    })
                      .id('settings_wechat_share_row')
                  }
                  if (this.isRowVis('wifi_download')) {
                    if (this.anyRowVis(['webdav', 'mine_modules', 'incognito', 'open_bili_links', 'wechat_share_card'])) {
                      this.rowDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.arrow_down_circle'),
                      title: '仅 Wi-Fi 下载',
                      isOn: this.cfg.wifiOnlyDownload,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_general', 1040),
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.wifiOnlyDownload = v; });
                      }
                    })
                  }
                  if (this.isRowVis('bg_offline_download')) {
                    if (this.anyRowVis(['webdav', 'mine_modules', 'incognito', 'open_bili_links', 'wechat_share_card', 'wifi_download'])) {
                      this.rowDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.cloud_and_arrow_down'),
                      title: '后台离线缓存',
                      subtitle: formatBgOfflineDownloadSubtitle(this.cfg.bgOfflineDownload),
                      isOn: this.cfg.bgOfflineDownload,
                      showNewBadge: isSettingNewBadgeActive('bg_offline_download', AppCtx.appVersion()),
                      newBadgeId: 'settings_new_badge_bg_offline_download',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_general', 1040),
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.bgOfflineDownload = v; });
                        OfflineCacheManager.syncBackgroundDownloadSetting(v);
                        Toast.info(formatBgOfflineDownloadToast(v));
                      }
                    })
                      .id('settings_bg_offline_download_row')
                  }
                  if (this.isRowVis('cache_quality')) {
                    if (this.anyRowVis(['webdav', 'mine_modules', 'incognito', 'open_bili_links', 'wechat_share_card', 'wifi_download', 'bg_offline_download'])) {
                      this.rowDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.play_square'),
                      title: '默认缓存清晰度',
                      subtitle: '默认跟随当前播放清晰度，支持缓存最高 4K / HDR / 8K 无损 MP4',
                      valueText: formatDefaultCacheQualitySettingValue(this.cfg.defaultCacheQuality),
                      showArrow: false,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_general', 1040),
                      onTap: () => {
                        this.cacheSheetOpen = true;
                      }
                    })
                      .id('settings_cache_quality_row')
                  }
                  if (this.isRowVis('cache_save_gallery')) {
                    if (this.anyRowVis(['webdav', 'mine_modules', 'incognito', 'open_bili_links', 'wechat_share_card', 'wifi_download', 'bg_offline_download', 'cache_quality'])) {
                      this.rowDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.picture_on_square'),
                      title: '缓存后自动保存到图库',
                      subtitle: '离线缓存视频完成后同步保存至系统图库，方便在其他应用中直接发送和分享',
                      isOn: this.cfg.autoSaveCacheToGallery,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_general', 1040),
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.autoSaveCacheToGallery = v; });
                        Toast.info(v
                          ? '已开启：离线缓存完成后将自动保存至系统图库'
                          : '已关闭自动保存至图库（仍可在离线缓存页手动保存）');
                      }
                    })
                      .id('settings_cache_save_gallery_row')
                  }
                  if (this.isRowVis('offline_play_list')) {
                    if (this.anyRowVis(['webdav', 'mine_modules', 'incognito', 'open_bili_links', 'wechat_share_card', 'wifi_download', 'bg_offline_download', 'cache_quality', 'cache_save_gallery'])) {
                      this.rowDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.list_bullet'),
                      title: '离线播放下方展开全部离线视频',
                      subtitle: formatOfflinePlayExpandListSubtitle(true),
                      isOn: this.cfg.offlinePlayExpandList,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_general', 1040),
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.offlinePlayExpandList = v; });
                        Toast.ok(formatOfflinePlayExpandListToast(v));
                      }
                    })
                      .id('settings_offline_play_expand_list_row')
                  }
                  if (this.isRowVis('image_save_location')) {
                    if (this.anyRowVis(['webdav', 'mine_modules', 'incognito', 'open_bili_links', 'wechat_share_card', 'wifi_download', 'bg_offline_download', 'cache_quality', 'cache_save_gallery', 'offline_play_list'])) {
                      this.rowDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.folder'),
                      title: '图片保存位置',
                      subtitle: imageSaveLocationSubtitle(this.activeImageSaveLocation()),
                      valueText: imageSaveLocationShortLabel(this.activeImageSaveLocation()),
                      showArrow: true,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_general', 1040),
                      onTap: () => {
                        this.imageSaveLocSheetOpen = true;
                      }
                    })
                      .id('settings_image_save_location_row')
                  }
                  if (this.isRowVis('quick_fav')) {
                    if (this.anyRowVis(['webdav', 'mine_modules', 'incognito', 'open_bili_links', 'wechat_share_card', 'wifi_download', 'bg_offline_download', 'cache_quality', 'cache_save_gallery', 'offline_play_list', 'image_save_location'])) {
                      this.rowDivider()
                    }
                    SettingsToggleRow({
                      icon: $r('sys.symbol.star_fill'),
                      title: '点按快速收藏至默认收藏夹',
                      subtitle: '播放页与竖屏连刷轻点收藏直接加入/移出默认收藏夹（长按收藏键可手动选择收藏夹）',
                      isOn: this.cfg.quickFavDefault,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_general', 1040),
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.quickFavDefault = v; });
                      }
                    })
                  }
                  if (this.isRowVis('exit_confirm')) {
                    if (this.anyRowVis(['webdav', 'mine_modules', 'incognito', 'open_bili_links', 'wechat_share_card', 'wifi_download', 'bg_offline_download', 'cache_quality', 'cache_save_gallery', 'offline_play_list', 'image_save_location', 'quick_fav'])) {
                      this.rowDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.exclamationmark_circle_fill'),
                      title: '退出应用二次确认',
                      subtitle: exitConfirmModeSubtitle(this.activeExitConfirmMode()),
                      valueText: exitConfirmModeShortLabel(this.activeExitConfirmMode()),
                      showArrow: true,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_general', 1040),
                      onTap: () => {
                        this.exitConfirmSheetOpen = true;
                      }
                    })
                      .id('settings_exit_confirm_row')
                  }
                  if (this.isRowVis('clear_cache')) {
                    if (this.anyRowVis(['webdav', 'mine_modules', 'incognito', 'open_bili_links', 'wechat_share_card', 'wifi_download', 'bg_offline_download', 'cache_quality', 'cache_save_gallery', 'offline_play_list', 'image_save_location', 'quick_fav', 'exit_confirm'])) {
                      this.rowDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.trash'),
                      title: '清除缓存',
                      valueText: this.cacheSizeText,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_general', 1040),
                      onTap: () => {
                        NetUtil.clearAppCache();
                        this.cacheSizeText = '计算中...';
                        void this.refreshCacheSizeAsync(true);
                        Haptics.success();
                        Toast.ok('已清理应用缓存与临时快照');
                      }
                    })
                  }
                  if (this.isRowVis('reset_defaults')) {
                    if (this.anyRowVis(['webdav', 'mine_modules', 'incognito', 'open_bili_links', 'wechat_share_card', 'wifi_download', 'bg_offline_download', 'cache_quality', 'cache_save_gallery', 'offline_play_list', 'image_save_location', 'quick_fav', 'exit_confirm', 'clear_cache'])) {
                      this.rowDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.arrow_counterclockwise'),
                      title: '恢复默认设置',
                      subtitle: '一键重置全部偏好为出厂默认（不退出账号、不删历史与缓存）',
                      valueText: formatResetModifiedBadge(this.modifiedSettingsCount),
                      danger: true,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_general', 1040),
                      onTap: () => {
                        this.resetSheetOpen = true;
                      }
                    })
                      .id('settings_reset_defaults_row')
                  }
                }
                .width('100%')
                .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
                .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
                .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
                .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
                .clip(true)
                .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
                .animation(this.bloomAnimActive()
                  ? Motion.bloomOpacityAnimByDist(this.cardDist('sc_general', 1040), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                  : null)
                .scale({
                  x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  centerY: this.wave.scaleCenterY('sc_general')
                })
                .animation(this.bloomAnimActive()
                  ? Motion.bloomTransformAnimByDist(this.cardDist('sc_general', 1040), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                  : null)
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('sc_general', n); })
              }
                    } else if (secId === 'sec_about') {
              // 7. 关于
              if (this.anyRowVis(['about', 'privacy', 'feedback', 'qq_group'])) {
                SettingsGroupTitle({
                  label: '关于',
                  entered: this.entered,
                  distanceVp: this.bloomSettled ? -1 : this.cardDist('sg_about', 1320)
                })
                  .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('sg_about', n); })

                Column() {
                  if (this.isRowVis('about')) {
                    SettingsLinkRow({
                      icon: $r('sys.symbol.info_circle'),
                      title: '关于项目',
                      valueText: 'v1.8.23',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_about', 1360),
                      onTap: () => {
                        this.aboutSheetOpen = true;
                      }
                    })
                    this.rowDivider()
                    SettingsSplitToggleRow({
                      icon: $r('sys.symbol.arrow_down_circle'),
                      title: formatUpdateCheckRowTitle(
                        this.updateChecking,
                        this.updateAvailableVer
                      ),
                      subtitle: formatUpdateCheckRowSubtitle(
                        this.cfg.autoCheckUpdate,
                        this.updateChecking,
                        this.updateAvailableVer
                      ),
                      isOn: this.cfg.autoCheckUpdate,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_about', 1360),
                      onTap: () => {
                        void QuietStartUpdateService.checkManual();
                      },
                      onChanged: (v: boolean) => {
                        this.save((c: AppSettings) => { c.autoCheckUpdate = v; });
                        Toast.info(v ? '已开启启动时自动检查更新' : '已关闭启动时自动检查更新（点击此行仍可手动检查）');
                      }
                    })
                      .id('settings_check_update_row')
                  }
                  if (this.isRowVis('privacy')) {
                    if (this.anyRowVis(['about'])) {
                      this.rowDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.lock_shield_fill'),
                      title: '隐私政策与用户协议',
                      subtitle: '查看隐私保护说明、权限用途与数据权利',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_about', 1360),
                      onTap: () => {
                        this.legalKind = 'privacy';
                        this.legalSheetOpen = true;
                      }
                    })
                    this.rowDivider()
                    SettingsToggleRow({
                      icon: $r('sys.symbol.slider_horizontal_2'),
                      title: '匿名使用偏好统计',
                      subtitle: '默认关闭；仅上传脱敏设置档位帮助优化简洁模式默认值，不含 Cookie、密钥与文本',
                      isOn: this.prefsTelemetryEnabled,
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_about', 1360),
                      onChanged: (v: boolean) => {
                        PrefsStore.setPrefsTelemetryEnabled(v);
                        this.prefsTelemetryEnabled = v;
                        if (v && PrefsStore.isPrivacyAccepted()) {
                          PrefsTelemetryClient.scheduleAfterSettingsMutated();
                        }
                        Toast.info(v ? '已开启匿名使用偏好统计' : '已关闭匿名使用偏好统计');
                      }
                    })
                      .id('settings_prefs_telemetry_toggle')
                  }
                  if (this.isRowVis('feedback')) {
                    if (this.anyRowVis(['about', 'privacy'])) {
                      this.rowDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.message_fill'),
                      title: '问题反馈与建议',
                      subtitle: '提交 Bug、功能建议、附带截图/录屏与脱敏运行日志',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_about', 1360),
                      onTap: () => {
                        this.stack.pushPathByName('settings_feedback', null);
                      }
                    })
                  }
                  if (this.isRowVis('qq_group')) {
                    if (this.anyRowVis(['about', 'privacy', 'feedback'])) {
                      this.rowDivider()
                    }
                    SettingsLinkRow({
                      icon: $r('sys.symbol.person_2'),
                      title: 'QQ 交流群',
                      valueText: '1131519744',
                      entered: this.entered,
                      cardDelay: this.cardDelayOf('sc_about', 1360),
                      onTap: () => {
                        if (Format.copyText('1131519744')) {
                          Haptics.success();
                          Toast.ok('已复制 QQ 群号：1131519744');
                        }
                      }
                    })
                  }
                }
                .width('100%')
                .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
                .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, this.pureBlackDark, this.pal))
                .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
                .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
                .clip(true)
                .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
                .animation(this.bloomAnimActive()
                  ? Motion.bloomOpacityAnimByDist(this.cardDist('sc_about', 1360), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                  : null)
                .scale({
                  x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  centerY: this.wave.scaleCenterY('sc_about')
                })
                .animation(this.bloomAnimActive()
                  ? Motion.bloomTransformAnimByDist(this.cardDist('sc_about', 1360), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                  : null)
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('sc_about', n); })
              }
                    } else if (secId === 'sec_footer') {
              // 8. 显示模式（底部固定入口：简洁模式 | 完整模式显眼双态分段切换 + 自定义显示项）
              SettingsGroupTitle({
                label: '显示模式',
                entered: this.entered,
                distanceVp: this.bloomSettled ? -1 : this.cardDist('sg_mode', 1520)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('sg_mode', n); })

              SettingsModeSwitcherCard({
                simpleMode: this.simpleSettingsMode,
                visibleSettingsCount: this.cfg.simpleSettingsVisibleIds.length,
                totalSettingsCount: ALL_SIMPLE_SETTINGS_ITEMS.length,
                hdsOn: this.hdsOn,
                themeDark: this.themeDark,
                pureBlackDark: this.pureBlackDark,
                playerInfoBoxStyle: this.playerInfoBoxStyle,
                winWidthVp: this.winWidthVp,
                pal: this.pal,
                onSelectMode: (simple: boolean) => {
                  this.setSimpleSettingsMode(simple, true);
                },
                onOpenCustomize: () => {
                  this.stack.pushPathByName('settings_simple_mode', null);
                }
              })
                .id('settings_bottom_mode_switcher_card')
                .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
                .animation(this.bloomAnimActive()
                  ? Motion.bloomOpacityAnimByDist(this.cardDist('sc_mode', 1560), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                  : null)
                .scale({
                  x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                  centerY: this.wave.scaleCenterY('sc_mode')
                })
                .animation(this.bloomAnimActive()
                  ? Motion.bloomTransformAnimByDist(this.cardDist('sc_mode', 1560), this.motionMode, Motion.BASE_DELAY_SECONDARY, this.animationSpeed)
                  : null)
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('sc_mode', n); })

              Text('纯血鸿蒙应用信息页无「默认应用」链接开关，从 QQ / 微信打开请点「用 BalaBala 打开哔哩哔哩链接」查看分享与粘贴直达引导。')
                .fontSize(11.5)
                .fontColor(this.pal.dim2)
                .lineHeight(17)
                .width('100%')
                .padding({
                  left: settingsFootnotePadH(this.playerInfoBoxStyle, this.winWidthVp),
                  right: settingsFootnotePadH(this.playerInfoBoxStyle, this.winWidthVp),
                  top: 2
                })

              if (this.isLoggedIn) {
                Text('退出登录')
                  .fontSize(Tokens.fsBody)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.err)
                  .textAlign(TextAlign.Center)
                  .width('100%')
                  .padding({ top: 14, bottom: 10 })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    Haptics.warn();
                    void BiliAuthApi.logout().then(() => {
                      this.isLoggedIn = false;
                      Toast.ok('已退出当前账号');
                      AppStorage.setOrCreate('authRefreshTick', Date.now());
                    });
                  })
              }

              Text('数据仅存本机')
                .fontSize(11.5)
                .fontColor(this.pal.dim2)
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: 4, bottom: 6 })

              SettingsBottomSpacer()
                    }
                  }
                  .width('100%')
                  .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
                  .padding({
                    left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp),
                    right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp),
                    top: secId === 'sec_top' ? 2 : 0
                  })
                }
                .width('100%')
                .alignItems(HorizontalAlign.Center)
              }
            }, (secId: SettingsMainSectionId): string => secId)
          }
          .width('100%')
          .height('100%')
          .cachedCount(1)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring)
          .onScrollStart(() => {
            if (!this.bloomSettled) {
              this.settleBloomImmediately();
            }
          })
          .onDidScroll(() => {
            this.syncInlineSearchScrollState();
          })
          .onScrollStop(() => {
            this.syncInlineSearchScrollState();
          })
        }

        // 独立 0x0 锚点隔离挂载多个 bindSheet，杜绝同节点互相覆盖
        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.cacheSheetOpen, this.cacheQualitySheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.cacheSheetOpen = false;
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.imageSaveLocSheetOpen, this.imageSaveLocationSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.imageSaveLocSheetOpen = false;
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.exitConfirmSheetOpen, this.exitConfirmSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.exitConfirmSheetOpen = false;
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.aboutSheetOpen, this.aboutSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.aboutSheetOpen = false;
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.linkGuideSheetOpen, this.linkGuideSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.linkGuideSheetOpen = false;
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.legalSheetOpen, this.legalDocSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.LARGE, () => {
            this.legalSheetOpen = false;
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.resetSheetOpen, this.resetDefaultsSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.resetSheetOpen = false;
          }, false, true, false, undefined, this.pal))
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.pal.bg)
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideBackButton(true)
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .onShown(() => {
      if (this.settingsRev !== this.lastRev || BiliHttp.hasLoginCookie() !== this.isLoggedIn) {
        this.syncFromStore();
      }
      this.registerShortcutHandlers();
    })
    .onHidden(() => {
      this.unregisterShortcutHandlers();
      if (this.searchOpen) {
        this.searchAutoFocus = false;
        this.stopSearchEditing();
      }
    })
    .onWillDisappear(() => {
      this.wave.cancelEnter();
      this.clearBloomSettleTimer();
      this.unregisterShortcutHandlers();
    })
    .onBackPressed(() => {
      return this.tryConsumeInPageBack();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Color.Transparent)
  }
}
