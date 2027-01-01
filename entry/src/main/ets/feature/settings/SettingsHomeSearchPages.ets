import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { AppCtx } from '../../common/AppCtx';
import { FloatingBarSpec } from '../../common/Chrome';
import {
  countPlacedPrimaryTabs,
  isDockItemPlacedAnywhere,
  summarizeDockCustom
} from '../../common/DockConfig';
import {
  HOME_REFRESH_ROW_PRESETS,
  homeRefreshRowsOptionDesc,
  homeRefreshRowsOptionLabel,
  homeRefreshRowsShortLabel,
  homeRefreshRowsSubtitle,
  normalizeHomeRefreshRows,
  resolveHomeRefreshBatchCount
} from '../../common/HomeRefreshPolicy';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { Toast } from '../../common/Toast';
import { StorageKeys } from '../../common/StorageKeys';
import { Tokens } from '../../common/Tokens';
import { HomeRcmdCache } from '../../core/storage/HomeRcmdCache';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { HomeLayoutCalc } from '../home/VideoCardLayoutHelper';
import { summarizeHomeBackground } from '../home/HomeBackgroundRules';
import {
  summarizeHomeTabs,
  summarizeHomeTabsCompact
} from '../home/HomeTabsConfig';
import { HomeTabsCustomSheet } from '../home/HomeTabsCustomSheet';
import { summarizeHomeZonePinned } from '../home/HomeZonePinConfig';
import { HomeZonePinnedSheet, LiveAreaManageSheet } from '../home/HomeZonePinnedSheet';
import { summarizeLiveAreaOrder } from '../home/HomeSubChannelRules';
import {
  PlayerInfoBoxStyle,
  isContinuousPlayerInfoBox,
  normalizePlayerInfoBoxStyle,
  playerInfoBoxStyleShortLabel,
  playerInfoBoxStyleToastText
} from '../player/PlayerInfoBoxStylePolicy';
import { PlayerInfoBoxStyleSheet } from './PlayerInfoBoxStyleSheet';
import {
  HomeCoverAspectRatio,
  homeCoverAspectShortLabel,
  homeCoverAspectToastText,
  isCustomHomeCoverAspectRatio,
  normalizeHomeCoverAspectRatio
} from '../home/HomeCoverAspectPolicy';
import { HomeCoverAspectSheet } from './HomeCoverAspectSheet';
import {
  HOME_COVER_MARGIN_DEFAULT_VP,
  homeCoverMarginShortLabel,
  homeCoverMarginSubtitle,
  homeCoverMarginToastText,
  normalizeHomeCoverMarginVp
} from '../home/HomeCoverMarginPolicy';
import { HomeCoverMarginSheet } from './HomeCoverMarginSheet';
import {
  isDefaultSearchLandingOrder,
  summarizeSearchLandingOrder
} from '../search/SearchLandingConfig';
import { summarizeListenPlaylistOrder } from '../listen/ListenPlaylistOrderConfig';
import { ListenPlaylistOrderSheetContent } from '../listen/ListenPlaylistOrderSheet';
import { isSettingNewBadgeActive } from './SettingsNewBadgeCatalog';
import {
  OptionSheetContent,
  PickOption,
  SettingsBottomSpacer,
  SettingsDivider,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkRow,
  SettingsToggleRow,
  settingsCardBorder,
  settingsGroupBg,
  settingsGroupBorder,
  settingsGroupRadius,
  settingsGroupShadow,
  settingsPageOuterPadH
} from './SettingsWidgets';

export { SettingsSearchPage } from './SettingsSearchPage';
export { SettingsMineDisplayPage } from './SettingsMineDisplayPage';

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
  if (isContinuousPlayerInfoBox(cfg.playerInfoBoxStyle)) {
    parts.push('官方接续');
  }
  if (isCustomHomeCoverAspectRatio(cfg.homeCoverAspectRatio)) {
    parts.push('封面' + homeCoverAspectShortLabel(cfg.homeCoverAspectRatio));
  }
  if (cfg.homeCoverMarginEnabled) {
    parts.push('封面边距' + String(normalizeHomeCoverMarginVp(cfg.homeCoverMarginVp)) + 'vp');
  }
  if (!cfg.showCoverViewCount) {
    parts.push('隐藏播放量');
  }
  if (cfg.showCoverPubTime) {
    parts.push('封面时间');
  }
  const rows: number = normalizeHomeRefreshRows(cfg.homeRefreshRows);
  if (rows > 0) {
    parts.push('刷新' + rows + '行');
  }
  if (cfg.keepOldRcmdOnRefresh && cfg.homeRefreshDivider) {
    parts.push('新旧隔断');
  }
  const homeTabsTag: string = summarizeHomeTabsCompact(cfg.homeTabs);
  if (homeTabsTag !== '') {
    parts.push(homeTabsTag);
  }
  if (cfg.listenEntryOn) {
    parts.push('独立听');
  }
  return parts.join(' · ');
}

export function summarizeSearchPrefs(cfg: AppSettings): string {
  const parts: string[] = [];
  if (!isDefaultSearchLandingOrder(cfg.searchLandingOrder)) {
    parts.push(summarizeSearchLandingOrder(cfg.searchLandingOrder));
  }
  if (cfg.hideSearchDiscover) {
    parts.push('关发现');
  }
  if (cfg.hideSearchHot) {
    parts.push('关热搜');
  }
  if (parts.length > 0) {
    return parts.join(' · ');
  }
  return cfg.searchBtnDirect ? '直达搜索' : '默认';
}

export function summarizeMineDisplay(cfg: AppSettings, simpleMode: boolean): string {
  const scCount: number = Array.isArray(cfg.mineShortcuts) ? cfg.mineShortcuts.length : 0;
  const scText: string = scCount > 0 ? ('快捷 ' + scCount + ' 项') : '隐藏快捷';
  const modText: string = cfg.mineModules.length > 0
    ? ('模块 ' + cfg.mineModules.length + ' 项')
    : '隐藏模块';
  if (simpleMode) {
    return scText + ' · ' + modText + ' · 简洁叠加';
  }
  return scText + ' · ' + modText;
}

/**
 * 首页与推荐设置二级页：
 * 收敛原本平铺在一级设置页的首页推荐源、刷新策略、沉浸封面、Story 快捷入口与底部独立「听」音频入口。
 */
@Component
export struct SettingsHomeFeedPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_home_feed');
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private cfg: AppSettings = PrefsStore.settings();
  @State private rcmdSheetOpen: boolean = false;
  @State private refreshRowsSheetOpen: boolean = false;
  @State private infoBoxStyleSheetOpen: boolean = false;
  @State private coverAspectSheetOpen: boolean = false;
  @State private coverMarginSheetOpen: boolean = false;
  @State private homeTabsSheetOpen: boolean = false;
  @State private homeZonePinnedSheetOpen: boolean = false;
  @State private liveAreaManageSheetOpen: boolean = false;
  @State private listenPlaylistOrderSheetOpen: boolean = false;
  @State private entered: boolean = true;
  @State private highlightAnchor: string = '';

  @State private headerScrolled: boolean = false;
  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;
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
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.entered = false;

      this.wave.armEnter(() => {

        this.entered = true;

      });
    } else {
      this.entered = true;
    }
  }

  aboutToDisappear(): void {
    this.wave.cancelEnter();
    this.pageTrans.unbind();
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    if (this.highlightTimer >= 0) {
      clearTimeout(this.highlightTimer);
      this.highlightTimer = -1;
    }
  }

  private useBloom(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  private cardDist(key: string, fallback: number): number {
    return this.wave.distanceOf(key, fallback);
  }

  private cardDelayOf(key: string, fallback: number): number {
    return Motion.bloomDelayByDistance(this.cardDist(key, fallback), Motion.BASE_DELAY_SECONDARY);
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

  private currentHomeCols(): number {
    return HomeLayoutCalc.colsFor(this.cfg.homeLayout, this.winWidthVp);
  }

  private buildRefreshRowsOptions(): PickOption[] {
    const cols: number = this.currentHomeCols();
    const out: PickOption[] = [];
    for (let i = 0; i < HOME_REFRESH_ROW_PRESETS.length; i++) {
      const n: number = HOME_REFRESH_ROW_PRESETS[i];
      out.push({
        id: String(n),
        label: homeRefreshRowsOptionLabel(n),
        desc: homeRefreshRowsOptionDesc(n, cols)
      });
    }
    return out;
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
  refreshRowsSheet() {
    OptionSheetContent({
      title: '首页单次刷新加载行数',
      options: this.buildRefreshRowsOptions(),
      selectedId: String(normalizeHomeRefreshRows(this.cfg.homeRefreshRows)),
      onPick: (id: string) => {
        const nextRows: number = normalizeHomeRefreshRows(Number(id));
        this.save((c: AppSettings) => {
          c.homeRefreshRows = nextRows;
        });
        this.refreshRowsSheetOpen = false;
        const cnt: number = resolveHomeRefreshBatchCount(nextRows, this.currentHomeCols(), 0);
        Toast.info(nextRows === 0
          ? '已恢复默认刷新数量（每次 20 条），首页下拉刷新生效'
          : ('已设为每次刷新加载 ' + nextRows + ' 行（当前布局 ' + cnt + ' 条），首页下拉刷新生效'));
      }
    })
      .id('settings_home_refresh_rows_sheet')
  }

  @Builder
  infoBoxStyleSheet() {
    PlayerInfoBoxStyleSheet({
      selectedStyle: normalizePlayerInfoBoxStyle(this.cfg.playerInfoBoxStyle),
      onSelect: (style: PlayerInfoBoxStyle) => {
        const normalized: PlayerInfoBoxStyle = normalizePlayerInfoBoxStyle(style);
        this.save((c: AppSettings) => { c.playerInfoBoxStyle = normalized; });
        Toast.ok(playerInfoBoxStyleToastText(normalized));
      }
    })
  }

  @Builder
  coverAspectSheet() {
    HomeCoverAspectSheet({
      selectedRatio: normalizeHomeCoverAspectRatio(this.cfg.homeCoverAspectRatio),
      onSelect: (ratio: HomeCoverAspectRatio) => {
        const normalized: HomeCoverAspectRatio = normalizeHomeCoverAspectRatio(ratio);
        this.save((c: AppSettings) => { c.homeCoverAspectRatio = normalized; });
        Toast.ok(homeCoverAspectToastText(normalized));
      }
    })
  }

  @Builder
  coverMarginSheet() {
    HomeCoverMarginSheet({
      customOn: this.cfg.homeCoverMarginEnabled === true,
      marginVp: normalizeHomeCoverMarginVp(this.cfg.homeCoverMarginVp),
      onEnabledChange: (enabled: boolean) => {
        this.save((c: AppSettings) => { c.homeCoverMarginEnabled = enabled; });
        Toast.ok(enabled ? '已开启自定义首页封面左右边距' : '已恢复首页封面默认边距');
      },
      onMarginChange: (vp: number) => {
        const normalized: number = normalizeHomeCoverMarginVp(vp);
        this.save((c: AppSettings) => { c.homeCoverMarginVp = normalized; });
      },
      onReset: () => {
        this.save((c: AppSettings) => {
          c.homeCoverMarginEnabled = false;
          c.homeCoverMarginVp = HOME_COVER_MARGIN_DEFAULT_VP;
        });
        Toast.ok(homeCoverMarginToastText(false, HOME_COVER_MARGIN_DEFAULT_VP));
      }
    })
  }

  @Builder
  homeTabsSheet() {
    HomeTabsCustomSheet({
      bottomInset: this.bottomInset,
      winHeightVp: this.winHeightVp,
      onClose: () => {
        this.homeTabsSheetOpen = false;
      }
    })
  }

  @Builder
  homeZonePinnedSheet() {
    HomeZonePinnedSheet({
      bottomInset: this.bottomInset,
      winHeightVp: this.winHeightVp,
      idPrefix: 'settings_home_zone_pin',
      onClose: () => {
        this.homeZonePinnedSheetOpen = false;
      }
    })
  }

  @Builder
  liveAreaManageSheet() {
    LiveAreaManageSheet({
      bottomInset: this.bottomInset,
      winHeightVp: this.winHeightVp,
      idPrefix: 'settings_live_area',
      onClose: () => {
        this.liveAreaManageSheetOpen = false;
      }
    })
  }

  @Builder
  listenPlaylistOrderSheet() {
    ListenPlaylistOrderSheetContent({
      bottomInset: this.bottomInset,
      idPrefix: 'settings_listen_playlist_order',
      showCounts: false,
      onClose: () => {
        this.listenPlaylistOrderSheetOpen = false;
      }
    })
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '首页与推荐',
      topInset: this.topInset,
      scrolled: this.headerScrolled,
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

              SettingsGroupTitle({
                label: '首页背景',
                entered: this.entered,
                distanceVp: this.cardDist('g_bg', 0)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_bg', n); })
              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.picture_on_square'),
                  title: '首页自定义背景',
                  subtitle: '支持本地图片、纯色或随机网络图片，并可调节显示位置、透明度与遮罩暗化强度，适配深色模式',
                  valueText: summarizeHomeBackground(this.cfg.homeBgMode, this.cfg.homeBgColor),
                  showNewBadge: isSettingNewBadgeActive('home_background', AppCtx.appVersion()),
                  newBadgeId: 'settings_new_badge_home_background',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_bg', 0),
                  onTap: () => {
                    this.stack.pushPathByName('settings_home_background', null);
                  }
                })
                  .id('settings_home_background_row')
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_bg', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_bg')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_bg', 0), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_bg', n); })

              // 1. 推荐源与内容策略
              SettingsGroupTitle({
                label: '推荐源与内容策略',
                entered: this.entered,
                distanceVp: this.cardDist('g_rcmd', 80)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_rcmd', n); })
              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.house'),
                  title: '首页推荐源',
                  subtitle: '支持 Web 端 / App 端 / App+Web 混合三态推荐',
                  valueText: rcmdSourceShortLabel(this.cfg),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_rcmd', 40),
                  onTap: () => { this.rcmdSheetOpen = true; }
                })
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.list_bullet'),
                  title: '卡片与信息区样式',
                  subtitle: '选择圆角卡片式（默认）或全局官方方形接续式（首页、动态、我的、设置与播放页同步生效）',
                  valueText: playerInfoBoxStyleShortLabel(this.cfg.playerInfoBoxStyle),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_rcmd', 40),
                  onTap: () => { this.infoBoxStyleSheetOpen = true; }
                })
                  .id('settings_home_info_box_style_row')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.aspectratio'),
                  title: '首页封面比例',
                  subtitle: '默认自适应列数，支持固定 16:9 宽屏不裁切、16:10 经典或 4:3 官方高画幅',
                  valueText: homeCoverAspectShortLabel(this.cfg.homeCoverAspectRatio),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_rcmd', 40),
                  onTap: () => { this.coverAspectSheetOpen = true; }
                })
                  .id('settings_home_cover_aspect_ratio_row')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.arrow_left_arrow_right'),
                  title: '首页封面左右边距',
                  subtitle: homeCoverMarginSubtitle(this.cfg.homeCoverMarginEnabled, this.cfg.homeCoverMarginVp),
                  valueText: homeCoverMarginShortLabel(this.cfg.homeCoverMarginEnabled, this.cfg.homeCoverMarginVp),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_rcmd', 40),
                  onTap: () => { this.coverMarginSheetOpen = true; }
                })
                  .id('settings_home_cover_margin_row')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.star_fill'),
                  title: '显示视频推荐理由标签',
                  subtitle: '关闭后隐藏卡片封面左上角「已关注/万赞」等推荐角标',
                  isOn: this.cfg.showRcmdReason,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_rcmd', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.showRcmdReason = v; });
                  }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.play_circle'),
                  title: '视频封面显示播放量',
                  subtitle: '开启后在双列、三列、长条与大封面等视频封面左下角显示播放量，关闭可隐藏封面播放量角标',
                  isOn: this.cfg.showCoverViewCount,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_rcmd', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.showCoverViewCount = v; });
                  }
                })
                  .id('settings_home_cover_view_count_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.clock'),
                  title: '视频封面显示发布时间',
                  subtitle: '开启后在视频封面右上角显示发布时间（如「2天前」「11-24」），多列与长 UP 名下也能直观查看',
                  isOn: this.cfg.showCoverPubTime,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_rcmd', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.showCoverPubTime = v; });
                  }
                })
                  .id('settings_home_cover_pub_time_toggle')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.person_2'),
                  title: '游客推荐模式',
                  subtitle: '以未登录态拉取首页推荐，不污染个人推荐算法',
                  isOn: this.cfg.guestRcmdMode,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_rcmd', 40),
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
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_rcmd', 40),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.rcmdUseSearchHistory = v; });
                  }
                })
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'rcmd', this.winWidthVp))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_rcmd', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_rcmd')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_rcmd', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_rcmd', n);
                this.recordAnchor('rcmd', n);
              })

              // 2. 刷新与浏览行为
              SettingsGroupTitle({
                label: '刷新与浏览行为',
                entered: this.entered,
                distanceVp: this.cardDist('g_refresh', 160)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_refresh', n); })
              Column() {
                SettingsToggleRow({
                  icon: $r('sys.symbol.arrow_clockwise'),
                  title: '进入App自动刷新推荐',
                  subtitle: this.cfg.enterAutoRefresh
                    ? '仅在关闭应用重新打开时刷新推荐，切后台返回保留原浏览位置'
                    : '关闭后重启与切后台返回均保留上次推荐，仅手动下拉刷新',
                  isOn: this.cfg.enterAutoRefresh,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_refresh', 200),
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
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_refresh', 200),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => {
                      c.keepOldRcmdOnRefresh = v;
                      if (!v) {
                        c.homeRefreshDivider = false;
                      }
                    });
                  }
                })
                  .id('settings_home_keep_old_rcmd_row')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.rectangle_split_2x1'),
                  title: '刷新新旧内容隔断',
                  subtitle: this.cfg.keepOldRcmdOnRefresh
                    ? '保留旧推荐时，在新旧视频之间显示「刚刚看到这里，点击刷新」分隔条'
                    : '开启后将在新旧推荐之间显示隔断条，并同步开启「下拉刷新保留上次推荐」',
                  isOn: this.cfg.keepOldRcmdOnRefresh && this.cfg.homeRefreshDivider,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_refresh', 200),
                  onChanged: (v: boolean) => {
                    const autoEnabledKeepOld: boolean = v && !this.cfg.keepOldRcmdOnRefresh;
                    this.save((c: AppSettings) => {
                      c.homeRefreshDivider = v;
                      if (v && !c.keepOldRcmdOnRefresh) {
                        c.keepOldRcmdOnRefresh = true;
                      }
                    });
                    if (autoEnabledKeepOld) {
                      Toast.ok('已开启新旧内容隔断，并同步开启「下拉刷新保留上次推荐」');
                    }
                  }
                })
                  .id('settings_home_refresh_divider_row')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.square_grid_2x2'),
                  title: '首页单次刷新加载行数',
                  subtitle: homeRefreshRowsSubtitle(this.cfg.homeRefreshRows, this.currentHomeCols()),
                  valueText: homeRefreshRowsShortLabel(this.cfg.homeRefreshRows, this.currentHomeCols()),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_refresh', 200),
                  onTap: () => { this.refreshRowsSheetOpen = true; }
                })
                  .id('settings_home_refresh_rows_row')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.house'),
                  title: '重复点击主页/动态底栏自动刷新',
                  subtitle: '再次点击当前选中的主页、动态或听底栏时回到顶部并刷新；关闭仅回顶，保持原有交互',
                  isOn: this.cfg.tapCurrentTabRefresh,
                  showNewBadge: isSettingNewBadgeActive('tap_current_tab_refresh', AppCtx.appVersion()),
                  newBadgeId: 'settings_new_badge_tap_current_tab_refresh',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_refresh', 200),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.tapCurrentTabRefresh = v; });
                    Toast.info(v
                      ? '已开启：再次点击主页/动态底栏将回到顶部并刷新'
                      : '已关闭：再次点击底栏仅回到顶部，保持原有交互');
                  }
                })
                  .id('settings_home_tap_current_tab_refresh_row')
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'refresh', this.winWidthVp))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_refresh', 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_refresh')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_refresh', 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_refresh', n);
                this.recordAnchor('refresh', n);
              })

              // 3. 首页交互与底部入口
              SettingsGroupTitle({
                label: '首页交互与底部入口',
                entered: this.entered,
                distanceVp: this.cardDist('g_entries', 360)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_entries', n); })
              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.list_bullet_square'),
                  title: '首页顶部频道标签',
                  subtitle: '自定义顶部频道与官方分区标签（「推荐」必留，1~12 项）与左右顺序',
                  valueText: summarizeHomeTabs(this.cfg.homeTabs),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_entries', 400),
                  onTap: () => {
                    this.homeTabsSheetOpen = true;
                  }
                })
                  .id('settings_home_tabs_row')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.star'),
                  title: '「分区」页常用置顶栏目',
                  subtitle: '将热门、排行、番剧影视或官方分区置顶到分区页最上方与顶部二级条前排（0~12 项）',
                  valueText: summarizeHomeZonePinned(this.cfg.homeZonePinned),
                  showArrow: false,
                  showNewBadge: isSettingNewBadgeActive('home_zone_pinned', AppCtx.appVersion()),
                  newBadgeId: 'settings_new_badge_home_zone_pinned',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_entries', 400),
                  onTap: () => {
                    this.homeZonePinnedSheetOpen = true;
                  }
                })
                  .id('settings_home_zone_pinned_row')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.play_circle'),
                  title: '直播分区自定义与排序',
                  subtitle: '自定义添加特定游戏分区（如英雄联盟、王者荣耀），并上下调整直播分区顺序',
                  valueText: summarizeLiveAreaOrder(this.cfg.liveAreaOrder),
                  showArrow: false,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_entries', 400),
                  onTap: () => {
                    this.liveAreaManageSheetOpen = true;
                  }
                })
                  .id('settings_home_live_area_row')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.rectangle_stack'),
                  title: '首页沉浸封面推荐',
                  subtitle: '首页顶部展示大画幅沉浸推荐轮播卡',
                  isOn: this.cfg.immersiveCoverOn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_entries', 400),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => {
                      c.immersiveCoverOn = v;
                      if (!v) {
                        c.immersiveCoverAutoPlay = false;
                        c.immersiveCoverInterestRandom = false;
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
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_entries', 400),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.immersiveCoverAutoPlay = v; });
                  }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.shuffle'),
                  title: '按兴趣随机轮播封面',
                  subtitle: this.cfg.immersiveCoverOn
                    ? '每次启动、进入或刷新时从个性推荐池按兴趣权重随机挑选轮播内容，避免长期固定重复同几条'
                    : '需先开启上方「首页沉浸封面推荐」',
                  isOn: this.cfg.immersiveCoverOn && this.cfg.immersiveCoverInterestRandom,
                  disabled: !this.cfg.immersiveCoverOn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_entries', 400),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => { c.immersiveCoverInterestRandom = v; });
                  }
                })
                  .id('settings_home_immersive_random_row')
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.play_circle_fill'),
                  title: '首页 Story 快捷入口',
                  subtitle: '在底部导航栏旁显示 Story 快捷圆钮（竖屏自动连刷请在「播放设置」调整）',
                  isOn: this.cfg.storyEntryOn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_entries', 400),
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
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_entries', 400),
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
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_entries', 400),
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
                SettingsToggleRow({
                  icon: $r('sys.symbol.music_fill'),
                  title: '听视频播控改用右侧迷你悬浮球',
                  subtitle: '开启后将独立听/听视频悬浮播控收起至右侧边缘，点击展开播控或上下拖动调位，避免与底栏形成双导航栏（默认保留底部条）',
                  isOn: this.cfg.audioMiniRightMode,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_entries', 400),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => {
                      c.audioMiniRightMode = v;
                    });
                    Toast.ok(v ? '已切换为右侧迷你悬浮播控' : '已恢复底部悬浮播控条');
                  }
                })
                SettingsDivider()
                SettingsToggleRow({
                  icon: $r('sys.symbol.chevron_up_circle'),
                  title: '听视频播控栏展开动效',
                  subtitle: '参考华为音乐样式，开启后支持上滑播控条跟手展开、点选平滑形变展开与全屏下滑收起；关闭后切为轻快直开',
                  isOn: this.cfg.audioMiniExpandAnimOn,
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_entries', 400),
                  onChanged: (v: boolean) => {
                    this.save((c: AppSettings) => {
                      c.audioMiniExpandAnimOn = v;
                    });
                    Toast.ok(v ? '已开启播控栏展开动效' : '已关闭播控栏展开动效');
                  }
                })
                  .id('settings_home_audio_mini_expand_anim_toggle')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.music_note_list'),
                  title: '「听」歌单页板块排序',
                  subtitle: '自定义本地自建歌单、B 站收藏夹与离线音频的上下顺序（可一键自建置顶，收藏夹保持原顺序）',
                  valueText: summarizeListenPlaylistOrder(this.cfg.listenPlaylistOrder),
                  showNewBadge: isSettingNewBadgeActive('listen_playlist_order', AppCtx.appVersion()),
                  newBadgeId: 'settings_new_badge_listen_playlist_order',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_entries', 400),
                  onTap: () => {
                    this.listenPlaylistOrderSheetOpen = true;
                  }
                })
                  .id('settings_home_listen_playlist_order_row')
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.slider_horizontal_2'),
                  title: '导航栏自定义（自由拖拽画布 / 任意增删与编组）',
                  subtitle: '支持可视化拖拽排序、自由添删快捷入口、拆合圆钮/胶囊、插入间隔与仅图标态',
                  valueText: summarizeDockCustom(this.cfg),
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_entries', 400),
                  onTap: () => {
                    this.stack.pushPathByName('settings_dock_custom', null);
                  }
                })
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
              .border(settingsGroupBorder(
                this.playerInfoBoxStyle,
                this.hdsOn,
                this.highlightAnchor === 'entries' || this.highlightAnchor === 'home_tabs' || this.highlightAnchor === 'home_zone_pinned',
                this.winWidthVp
              ))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_entries', 400), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_entries')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_entries', 400), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onAreaChange((_o: Area, n: Area) => {
                this.wave.record('c_entries', n);
                this.recordAnchor('entries', n);
                this.recordAnchor('home_tabs', n);
                this.recordAnchor('home_zone_pinned', n);
              })

              // 4. 关联入口
              SettingsGroupTitle({
                label: '相关设置',
                entered: this.entered,
                distanceVp: this.cardDist('g_related', 560)
              })
                .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_related', n); })
              Column() {
                SettingsLinkRow({
                  icon: $r('sys.symbol.funnel'),
                  title: '全站屏蔽与首页筛选',
                  subtitle: '按播放量、赞率、关键词、分区与充电专属过滤首页推荐',
                  valueText: this.cfg.homeFilter.enabled ? '已开启' : '',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_related', 600),
                  onTap: () => {
                    this.stack.pushPathByName('settings_home_filter', null);
                  }
                })
              }
              .width('100%')
              .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
              .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined))
              .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp))
              .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn))
              .clip(true)
              .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
              .animation(this.useBloom() && this.entered
                ? Motion.bloomOpacityAnimByDist(this.cardDist('c_related', 600), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .scale({
                x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
                centerY: this.wave.scaleCenterY('c_related')
              })
              .animation(this.useBloom() && this.entered
                ? Motion.bloomTransformAnimByDist(this.cardDist('c_related', 600), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                : null)
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_related', n); })

              SettingsBottomSpacer()
            }
            .width('100%')
            .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
            .padding({ left: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), right: settingsPageOuterPadH(this.playerInfoBoxStyle, this.winWidthVp), top: 2 })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .onDidScroll(() => {
          this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
        })
        .onScrollStop(() => {
          this.headerScrolled = FloatingBarSpec.readTitleScrolled(this.scroller, this.headerScrolled);
        })
        .edgeEffect(EdgeEffect.Spring)

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.rcmdSheetOpen, this.rcmdSourceSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.rcmdSheetOpen = false;
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.refreshRowsSheetOpen, this.refreshRowsSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.refreshRowsSheetOpen = false;
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.infoBoxStyleSheetOpen, this.infoBoxStyleSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.infoBoxStyleSheetOpen = false;
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.coverAspectSheetOpen, this.coverAspectSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.coverAspectSheetOpen = false;
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.coverMarginSheetOpen, this.coverMarginSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.coverMarginSheetOpen = false;
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.homeTabsSheetOpen, this.homeTabsSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.homeTabsSheetOpen = false;
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.homeZonePinnedSheetOpen, this.homeZonePinnedSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.homeZonePinnedSheetOpen = false;
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.liveAreaManageSheetOpen, this.liveAreaManageSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.liveAreaManageSheetOpen = false;
          }))

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.listenPlaylistOrderSheetOpen, this.listenPlaylistOrderSheet(), Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.listenPlaylistOrderSheetOpen = false;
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
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .onShown(() => {
      this.syncFromStore();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Tokens.bg)
  }
}
