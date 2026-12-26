import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { FloatingBarSpec } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { UpSpaceRouteParam } from '../../common/Types';
import { COMMON_BILI_ZONES, HomeFilterEngine } from '../../core/filter/HomeFilterEngine';
import { countUniqueLocalBlockedUps } from '../../core/filter/LocalBlacklistHelper';
import {
  AppSettings,
  BlockedUpEntry,
  HomeFilterConfig,
  HomeFilterProfile,
  PrefsStore,
  defaultHomeFilterConfig
} from '../../core/storage/PrefsStore';
import { BlockedUpsManageSheet } from './LocalBlacklistSheet';
import { SettingsAiSummaryPage, SettingsAsrPage } from './SettingsAiSummaryPage';
import { SettingsBlacklistPage } from './SettingsBlacklistPage';
import { SettingsDynCommentPage } from './SettingsDynCommentPage';
import { SettingsRouteParam } from './SettingsRegistry';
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
import {
  UnifiedRuleRowItem,
  UnifiedUpKind,
  UnifiedUpRowItem,
  buildUnifiedOnlyUpRows,
  buildUnifiedRuleRows,
  buildUnifiedWhitelistUpRows,
  filterUnifiedRuleRows,
  filterUnifiedUpRows,
  formatListCountLabel,
  hasDuplicateUpEntry,
  parseUpRuleInput,
  resolveListSheetMaxHeightVp,
  shouldShowListSearchToggle
} from './UpListHelpers';
import {
  UnifiedListSearchBar,
  UnifiedRuleRowView,
  UnifiedUpRowView
} from './UpListWidgets';

export {
  SettingsAiSummaryPage,
  SettingsAsrPage,
  SettingsBlacklistPage,
  SettingsDynCommentPage
};

const TIER_OPTS: PickOption[] = [
  { id: 'off', label: '不限', desc: '不设播放量与赞率下限' },
  { id: 'light', label: '轻度', desc: '≥ 500 播放 · ≥ 1% 赞率' },
  { id: 'sift', label: '淘沙', desc: '≥ 1000 播放 · ≥ 2% 赞率（过滤低质引流视频）' },
  { id: 'strict', label: '严选', desc: '≥ 1 万播放 · ≥ 4% 赞率（只看高口碑精品）' }
];

const MIN_VIEW_OPTS: PickOption[] = [
  { id: '0', label: '不限' },
  { id: '500', label: '≥ 500' },
  { id: '1000', label: '≥ 1000' },
  { id: '5000', label: '≥ 5000' },
  { id: '10000', label: '≥ 1 万' },
  { id: '50000', label: '≥ 5 万' }
];

const LIKE_RATE_OPTS: PickOption[] = [
  { id: '0', label: '不限' },
  { id: '1', label: '≥ 1%' },
  { id: '2', label: '≥ 2%' },
  { id: '3', label: '≥ 3%' },
  { id: '5', label: '≥ 5%' },
  { id: '8', label: '≥ 8%' }
];

const MIN_DUR_OPTS: PickOption[] = [
  { id: '0', label: '不限' },
  { id: '30', label: '≥ 30 秒' },
  { id: '60', label: '≥ 1 分钟' },
  { id: '180', label: '≥ 3 分钟' },
  { id: '300', label: '≥ 5 分钟' },
  { id: '600', label: '≥ 10 分钟' }
];

const MAX_DUR_OPTS: PickOption[] = [
  { id: '0', label: '不限' },
  { id: '300', label: '≤ 5 分钟' },
  { id: '900', label: '≤ 15 分钟' },
  { id: '1800', label: '≤ 30 分钟' },
  { id: '3600', label: '≤ 1 小时' }
];

const PUB_AGE_OPTS: PickOption[] = [
  { id: '0', label: '不限' },
  { id: '1', label: '24 小时内' },
  { id: '7', label: '7 天内' },
  { id: '30', label: '30 天内' },
  { id: '365', label: '1 年内' }
];

function findOpt(opts: PickOption[], id: string): string {
  for (let i = 0; i < opts.length; i++) {
    if (opts[i].id === id) {
      return opts[i].label;
    }
  }
  return '不限';
}

/**
 * 首页筛选二级页：总开关/严格模式/恢复默认 + 质量档位与 5 大阈值 + UP/标题/分区黑白名单 + 筛选方案管理。
 */
@Component
export struct SettingsHomeFilterPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('settings_home_filter');
  @Prop anchorId: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('dislikedVideosTick') @Watch('onDislikedTick') dislikedVideosTick: number = 0;
  @StorageLink('settingsRev') @Watch('onSettingsRev') settingsRev: number = 0;

  @State private filter: HomeFilterConfig = HomeFilterEngine.cloneConfig(PrefsStore.settings().homeFilter);
  @State private blockedMids: number[] = PrefsStore.loadBlockedMids();
  @State private whitelistUpRows: UnifiedUpRowItem[] = [];
  @State private onlyUpRows: UnifiedUpRowItem[] = [];
  @State private blockedKwRows: UnifiedRuleRowItem[] = [];
  @State private onlyKwRows: UnifiedRuleRowItem[] = [];
  @State private blockedZoneRows: UnifiedRuleRowItem[] = [];
  @State private onlyZoneRows: UnifiedRuleRowItem[] = [];
  @State private dislikedCount: number = PrefsStore.dislikedVideoCount();
  @State private sheetKind: string = '';
  @State private sheetOpen: boolean = false;
  @State private sheetSearchOpen: boolean = false;
  @State private sheetSearchQuery: string = '';
  @State private tagDraft: string = '';
  @State private profileNameDraft: string = '';
  @State private entered: boolean = true;
  @State private highlightAnchor: string = '';

  private scroller: Scroller = new Scroller();
  private wave: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;
  private anchorScrolled: boolean = false;
  private highlightTimer: number = -1;
  private lastRev: number = -1;
  private cachedSheetOpts: SheetOptions | null = null;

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
    this.filter = HomeFilterEngine.cloneConfig(PrefsStore.settings().homeFilter);
    this.blockedMids = PrefsStore.loadBlockedMids();
    this.rebuildUnifiedRows();
    this.dislikedCount = PrefsStore.dislikedVideoCount();
    this.lastRev = this.settingsRev;
  }

  private rebuildUnifiedRows(): void {
    this.whitelistUpRows = buildUnifiedWhitelistUpRows(this.filter.whitelistUps);
    this.onlyUpRows = buildUnifiedOnlyUpRows(this.filter.onlyUps);
    this.blockedKwRows = buildUnifiedRuleRows(this.filter.blockedKeywords, 'blocked_kw');
    this.onlyKwRows = buildUnifiedRuleRows(this.filter.onlyKeywords, 'only_kw');
    this.blockedZoneRows = buildUnifiedRuleRows(this.filter.blockedZones, 'blocked_zone');
    this.onlyZoneRows = buildUnifiedRuleRows(this.filter.onlyZones, 'only_zone');
  }

  private blockedUpTotalCount(): number {
    return countUniqueLocalBlockedUps(this.filter.blockedUps, this.blockedMids);
  }

  private filterSheetOpts(): SheetOptions {
    if (!this.sheetOpen && this.cachedSheetOpts !== null) {
      return this.cachedSheetOpts;
    }
    const opts: SheetOptions = Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
      this.sheetOpen = false;
      this.sheetSearchOpen = false;
      this.sheetSearchQuery = '';
    });
    opts.preferType = SheetType.BOTTOM;
    opts.keyboardAvoidMode = SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE;
    this.cachedSheetOpts = opts;
    return opts;
  }

  private onSettingsRev(): void {
    if (this.settingsRev === this.lastRev) {
      return;
    }
    this.syncFromStore();
  }

  private onDislikedTick(): void {
    this.dislikedCount = PrefsStore.dislikedVideoCount();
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

  private commit(next: HomeFilterConfig): void {
    const s: AppSettings = PrefsStore.settings();
    s.homeFilter = HomeFilterEngine.cloneConfig(next);
    PrefsStore.saveSettings(s);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    this.filter = HomeFilterEngine.cloneConfig(s.homeFilter);
    this.rebuildUnifiedRows();
  }

  private openSheet(k: string): void {
    this.sheetKind = k;
    this.tagDraft = '';
    this.sheetSearchOpen = false;
    this.sheetSearchQuery = '';
    this.profileNameDraft = '';
    this.sheetOpen = true;
  }

  private isUpListSheet(): boolean {
    return this.sheetKind === 'whitelistUps' || this.sheetKind === 'onlyUps';
  }

  private activeUpKind(): UnifiedUpKind {
    return this.sheetKind === 'whitelistUps' ? 'whitelist' : 'only';
  }

  private activeUpRowsAll(): UnifiedUpRowItem[] {
    if (this.sheetKind === 'whitelistUps') {
      return this.whitelistUpRows;
    }
    if (this.sheetKind === 'onlyUps') {
      return this.onlyUpRows;
    }
    return [];
  }

  private activeUpRowsFiltered(): UnifiedUpRowItem[] {
    return filterUnifiedUpRows(this.activeUpRowsAll(), this.sheetSearchQuery);
  }

  private activeRuleRowsAll(): UnifiedRuleRowItem[] {
    if (this.sheetKind === 'blockedKws') {
      return this.blockedKwRows;
    }
    if (this.sheetKind === 'onlyKws') {
      return this.onlyKwRows;
    }
    if (this.sheetKind === 'blockedZones') {
      return this.blockedZoneRows;
    }
    if (this.sheetKind === 'onlyZones') {
      return this.onlyZoneRows;
    }
    return [];
  }

  private activeRuleRowsFiltered(): UnifiedRuleRowItem[] {
    return filterUnifiedRuleRows(this.activeRuleRowsAll(), this.sheetSearchQuery);
  }

  private hasActiveZone(z: string): boolean {
    const list: string[] = this.sheetKind === 'blockedZones' ? this.filter.blockedZones : this.filter.onlyZones;
    return list.indexOf(z) >= 0;
  }

  private toggleZoneQuick(z: string): void {
    if (this.hasActiveZone(z)) {
      this.removeRuleByText(z);
    } else {
      this.addTag(z);
    }
  }

  private listSheetInputPlaceholder(): string {
    if (this.sheetKind === 'whitelistUps') {
      return '输入 UP 的 UID 或昵称...';
    }
    if (this.sheetKind === 'onlyUps') {
      return '输入仅看 UP 的昵称或 UID...';
    }
    if (this.sheetKind === 'blockedKws' || this.sheetKind === 'onlyKws') {
      return '输入关键词或 /正则表达式/...';
    }
    return '输入分区名称，或点击下方常用分区...';
  }

  private listSheetCardIcon(): Resource {
    if (this.sheetKind === 'whitelistUps') {
      return $r('sys.symbol.person_badge_checkmark');
    }
    if (this.sheetKind === 'onlyUps') {
      return $r('sys.symbol.person_badge_star');
    }
    if (this.sheetKind === 'blockedKws') {
      return $r('sys.symbol.doc_text_badge_nosign');
    }
    if (this.sheetKind === 'onlyKws') {
      return $r('sys.symbol.doc_text_badge_checkmark');
    }
    if (this.sheetKind === 'blockedZones') {
      return $r('sys.symbol.nosign');
    }
    return $r('sys.symbol.square_grid_2x2');
  }

  private listSheetCardLabel(): string {
    if (this.sheetKind === 'whitelistUps') {
      return '豁免白名单 UP 主';
    }
    if (this.sheetKind === 'onlyUps') {
      return '仅看 UP 主';
    }
    if (this.sheetKind === 'blockedKws') {
      return '已添加屏蔽词 / 正则';
    }
    if (this.sheetKind === 'onlyKws') {
      return '已添加仅看关键词';
    }
    if (this.sheetKind === 'blockedZones') {
      return '已屏蔽分区';
    }
    return '已选仅看分区';
  }

  private openUpSpaceFromSheet(mid: number, name: string): void {
    if (mid <= 0) {
      return;
    }
    Haptics.tap();
    this.sheetOpen = false;
    const p: UpSpaceRouteParam = { mid: mid, name: name, face: '' };
    this.stack.pushPathByName('up_space', p);
  }

  private openBlacklistPageFromSheet(): void {
    Haptics.tap();
    this.sheetOpen = false;
    const p: SettingsRouteParam = { anchorId: this.sheetKind === 'whitelistUps' ? 'bl_whitelist' : 'bl_ups' };
    this.stack.pushPathByName('settings_blacklist', p);
  }

  private addTag(raw: string): void {
    const val: string = raw.trim();
    if (val === '') {
      return;
    }
    const next: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
    if (this.sheetKind === 'whitelistUps') {
      const parsed = parseUpRuleInput(val);
      if (parsed === null) {
        return;
      }
      if (hasDuplicateUpEntry(next.whitelistUps, parsed)) {
        this.tagDraft = '';
        Toast.info('该 UP 已在共享白名单中');
        return;
      }
      next.whitelistUps.push({ mid: parsed.mid, name: parsed.name });
    } else if (this.sheetKind === 'onlyUps') {
      const lowerVal: string = val.toLowerCase();
      const dup: boolean = next.onlyUps.some((s: string) => s.trim().toLowerCase() === lowerVal);
      if (!dup) {
        next.onlyUps.push(val);
      }
    } else if (this.sheetKind === 'blockedKws' && next.blockedKeywords.indexOf(val) < 0) {
      next.blockedKeywords.push(val);
    } else if (this.sheetKind === 'onlyKws' && next.onlyKeywords.indexOf(val) < 0) {
      next.onlyKeywords.push(val);
    } else if (this.sheetKind === 'blockedZones' && next.blockedZones.indexOf(val) < 0) {
      next.blockedZones.push(val);
    } else if (this.sheetKind === 'onlyZones' && next.onlyZones.indexOf(val) < 0) {
      next.onlyZones.push(val);
    }
    this.tagDraft = '';
    this.commit(next);
    Haptics.tick();
  }

  private removeUpRow(row: UnifiedUpRowItem): void {
    const next: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
    if (this.sheetKind === 'whitelistUps') {
      const lowerTarget: string = row.name.trim().toLowerCase();
      next.whitelistUps = next.whitelistUps.filter((b: BlockedUpEntry) => {
        if (row.mid > 0) {
          return b.mid !== row.mid;
        }
        return !(b.mid <= 0 && (b.name ?? '').trim().toLowerCase() === lowerTarget);
      });
    } else if (this.sheetKind === 'onlyUps') {
      const lowerTarget: string = row.rawValue.trim().toLowerCase();
      next.onlyUps = next.onlyUps.filter((s: string) => {
        if (row.mid > 0) {
          const parsed = parseUpRuleInput(s);
          if (parsed !== null && parsed.mid === row.mid) {
            return false;
          }
        }
        return s.trim().toLowerCase() !== lowerTarget;
      });
    }
    this.commit(next);
    Haptics.soft();
  }

  private removeRuleByText(text: string): void {
    const next: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
    if (this.sheetKind === 'blockedKws') {
      next.blockedKeywords = next.blockedKeywords.filter((k: string) => k.trim() !== text);
    } else if (this.sheetKind === 'onlyKws') {
      next.onlyKeywords = next.onlyKeywords.filter((k: string) => k.trim() !== text);
    } else if (this.sheetKind === 'blockedZones') {
      next.blockedZones = next.blockedZones.filter((k: string) => k.trim() !== text);
    } else if (this.sheetKind === 'onlyZones') {
      next.onlyZones = next.onlyZones.filter((k: string) => k.trim() !== text);
    }
    this.commit(next);
    Haptics.soft();
  }

  @Builder
  sheetCardDivider() {
    Row()
      .width('100%')
      .height(0.5)
      .backgroundColor(this.pal.line)
      .margin({ left: 14 })
  }

  private listSheetTitle(): string {
    if (this.sheetKind === 'blockedUps') {
      return '屏蔽 UP（UID 或昵称）';
    }
    if (this.sheetKind === 'whitelistUps') {
      return '共享 UP 白名单（免受关键词/阈值过滤）';
    }
    if (this.sheetKind === 'onlyUps') {
      return '仅看 UP';
    }
    if (this.sheetKind === 'blockedKws') {
      return '屏蔽标题词（支持 /正则/）';
    }
    if (this.sheetKind === 'onlyKws') {
      return '仅看标题词（支持 /正则/）';
    }
    if (this.sheetKind === 'blockedZones') {
      return '屏蔽分区';
    }
    return '仅看分区';
  }

  private activeProfileLabel(): string {
    if (this.filter.activeProfileId === '') {
      return '未启用';
    }
    for (let i = 0; i < this.filter.savedProfiles.length; i++) {
      if (this.filter.savedProfiles[i].id === this.filter.activeProfileId) {
        return this.filter.savedProfiles[i].name;
      }
    }
    return '未启用';
  }

  private saveNewProfile(): void {
    const name: string = this.profileNameDraft.trim();
    if (name === '') {
      Toast.info('请输入方案名称');
      return;
    }
    const next: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
    const prof: HomeFilterProfile = {
      id: 'fp_' + Date.now(),
      name: name,
      strictMode: next.strictMode,
      presetTier: next.presetTier,
      minViews: next.minViews,
      minLikeRatePct: next.minLikeRatePct,
      minDurationSec: next.minDurationSec,
      maxDurationSec: next.maxDurationSec,
      maxPubAgeDays: next.maxPubAgeDays,
      onlyUps: next.onlyUps.slice(),
      blockedKeywords: next.blockedKeywords.slice(),
      onlyKeywords: next.onlyKeywords.slice(),
      blockedZones: next.blockedZones.slice(),
      onlyZones: next.onlyZones.slice()
    };
    next.savedProfiles.push(prof);
    next.activeProfileId = prof.id;
    this.commit(next);
    this.sheetOpen = false;
    Haptics.success();
    Toast.ok('已保存筛选方案「' + name + '」');
  }

  @Builder
  filterSheet() {
    if (this.sheetKind === 'tier') {
      OptionSheetContent({
        title: '质量档位',
        options: TIER_OPTS,
        selectedId: this.filter.presetTier,
        onPick: (id: string) => {
          this.commit(HomeFilterEngine.applyTierPreset(this.filter, id));
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'minViews') {
      OptionSheetContent({
        title: '最少播放数',
        options: MIN_VIEW_OPTS,
        selectedId: String(this.filter.minViews),
        onPick: (id: string) => {
          const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
          n.minViews = Number(id);
          n.presetTier = 'custom';
          this.commit(n);
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'likeRate') {
      OptionSheetContent({
        title: '赞率下限',
        options: LIKE_RATE_OPTS,
        selectedId: String(this.filter.minLikeRatePct),
        onPick: (id: string) => {
          const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
          n.minLikeRatePct = Number(id);
          n.presetTier = 'custom';
          this.commit(n);
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'minDur') {
      OptionSheetContent({
        title: '最短时长',
        options: MIN_DUR_OPTS,
        selectedId: String(this.filter.minDurationSec),
        onPick: (id: string) => {
          const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
          n.minDurationSec = Number(id);
          this.commit(n);
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'maxDur') {
      OptionSheetContent({
        title: '最长时长',
        options: MAX_DUR_OPTS,
        selectedId: String(this.filter.maxDurationSec),
        onPick: (id: string) => {
          const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
          n.maxDurationSec = Number(id);
          this.commit(n);
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'pubAge') {
      OptionSheetContent({
        title: '发布时间窗',
        options: PUB_AGE_OPTS,
        selectedId: String(this.filter.maxPubAgeDays),
        onPick: (id: string) => {
          const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
          n.maxPubAgeDays = Number(id);
          this.commit(n);
          this.sheetOpen = false;
        }
      })
    } else if (this.sheetKind === 'newProfile') {
      Column({ space: 12 }) {
        Text('新建筛选方案')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .width('100%')
        Text('将当前阈值、关键词与分区规则保存为一个可随时一键切换的方案：')
          .fontSize(Tokens.fsCaption)
          .fontColor(Tokens.dim2)
          .width('100%')
        TextInput({ text: this.profileNameDraft, placeholder: '例如：下饭长视频 / 科技严选' })
          .width('100%')
          .height(42)
          .borderRadius(Tokens.rMd)
          .backgroundColor(Tokens.surface2)
          .fontColor(Tokens.fg)
          .placeholderColor(Tokens.dim2)
          .padding({ left: 12, right: 12 })
          .onChange((v: string) => { this.profileNameDraft = v; })
        Text('保存方案')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.accentInk)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: 11, bottom: 11 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .onClick(() => { this.saveNewProfile(); })
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    } else if (this.sheetKind === 'pickProfile') {
      Column({ space: 10 }) {
        Text('启用方案')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .width('100%')

        if (this.filter.savedProfiles.length === 0) {
          Text('暂未保存筛选方案，可先配置规则后点击「新建方案」保存。')
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.dim2)
            .padding({ top: 14, bottom: 14 })
        } else {
          ForEach(this.filter.savedProfiles, (p: HomeFilterProfile, idx: number) => {
            Row({ space: 10 }) {
              Column({ space: 2 }) {
                Text(p.name)
                  .fontSize(Tokens.fsBody)
                  .fontWeight(this.filter.activeProfileId === p.id ? FontWeight.Bold : FontWeight.Normal)
                  .fontColor(this.filter.activeProfileId === p.id ? Tokens.accent : Tokens.fg)
                Text('档位：' + HomeFilterEngine.tierLabel(p.presetTier) + ' · 关键词 ' + (p.blockedKeywords.length + p.onlyKeywords.length) + ' 条')
                  .fontSize(11)
                  .fontColor(Tokens.dim2)
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              SymbolGlyph($r('sys.symbol.trash'))
                .fontSize(15)
                .fontColor([Tokens.dim2])
                .padding(6)
                .onClick(() => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.savedProfiles.splice(idx, 1);
                  if (n.activeProfileId === p.id) {
                    n.activeProfileId = '';
                  }
                  this.commit(n);
                })
            }
            .width('100%')
            .padding({ left: 14, right: 10, top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.filter.activeProfileId === p.id ? Tokens.accentSoft : Tokens.surface2)
            .onClick(() => {
              this.commit(HomeFilterEngine.applyProfile(this.filter, p));
              this.sheetOpen = false;
              Toast.ok('已启用筛选方案「' + p.name + '」');
            })
          }, (p: HomeFilterProfile) => p.id)
        }
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    } else if (this.sheetKind === 'blockedUps') {
      BlockedUpsManageSheet({
        onChanged: () => {
          this.syncFromStore();
        },
        onOpenFullPage: () => {
          this.sheetOpen = false;
          const p: SettingsRouteParam = { anchorId: 'bl_ups' };
          this.stack.pushPathByName('settings_blacklist', p);
        }
      })
    } else {
      // 统一列表编辑抽屉（共享白名单 / 仅看 UP / 关键词 / 分区，与黑白名单页同款圆角卡片与两行条目视觉）
      Column({ space: 12 }) {
        Row({ space: 8 }) {
          Text(this.listSheetTitle())
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          if (shouldShowListSearchToggle(
            this.isUpListSheet() ? this.activeUpRowsAll().length : this.activeRuleRowsAll().length,
            this.sheetSearchOpen
          )) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(13)
                .fontColor([this.sheetSearchOpen ? this.pal.accent : this.pal.dim])
            }
            .id('home_filter_sheet_search_toggle')
            .accessibilityText('搜索列表条目')
            .width(30)
            .height(30)
            .borderRadius(15)
            .backgroundColor(this.sheetSearchOpen ? this.pal.accentSoft : this.pal.surface2)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => {
              Haptics.tick();
              this.sheetSearchOpen = !this.sheetSearchOpen;
              if (!this.sheetSearchOpen) {
                this.sheetSearchQuery = '';
              }
            })
          }

          if (this.sheetKind === 'whitelistUps') {
            Row({ space: 3 }) {
              Text('黑白名单')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(10)
                .fontColor([this.pal.accent])
            }
            .id('home_filter_open_blacklist_btn')
            .padding({ left: 10, right: 8, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accentSoft)
            .alignItems(VerticalAlign.Center)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.openBlacklistPageFromSheet();
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.sheetSearchOpen) {
          UnifiedListSearchBar({
            query: this.sheetSearchQuery,
            placeholder: this.isUpListSheet() ? '搜索昵称或 UID...' : '搜索已添加的规则...',
            inputId: 'home_filter_sheet_search_input',
            onQueryChange: (v: string) => { this.sheetSearchQuery = v; },
            onClear: () => { this.sheetSearchQuery = ''; }
          })
        } else {
          Row({ space: 8 }) {
            TextInput({ text: this.tagDraft, placeholder: this.listSheetInputPlaceholder() })
              .id('home_filter_sheet_add_input')
              .layoutWeight(1)
              .height(40)
              .fontSize(Tokens.fsFoot)
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface2)
              .fontColor(this.pal.fg)
              .placeholderColor(this.pal.dim2)
              .padding({ left: 14, right: 14 })
              .onChange((v: string) => { this.tagDraft = v; })
              .onSubmit(() => { this.addTag(this.tagDraft); })

            Text('添加')
              .id('home_filter_sheet_add_btn')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.accentInk)
              .padding({ left: 16, right: 16, top: 10, bottom: 10 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accent)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => { this.addTag(this.tagDraft); })
          }
          .width('100%')
        }

        if (this.sheetKind === 'blockedZones' || this.sheetKind === 'onlyZones') {
          Text('常用分区快捷点选')
            .fontSize(11.5)
            .fontColor(this.pal.dim2)
            .width('100%')
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(COMMON_BILI_ZONES, (z: string) => {
              Row({ space: 4 }) {
                SymbolGlyph(this.hasActiveZone(z) ? $r('sys.symbol.checkmark') : $r('sys.symbol.plus'))
                  .fontSize(10.5)
                  .fontColor([this.hasActiveZone(z) ? this.pal.accent : this.pal.dim])
                Text(z)
                  .fontSize(12)
                  .fontWeight(this.hasActiveZone(z) ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.hasActiveZone(z) ? this.pal.accent : this.pal.dim)
              }
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.hasActiveZone(z) ? this.pal.accentSoft : this.pal.surface2)
              .margin({ right: 6, bottom: 6 })
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => { this.toggleZoneQuick(z); })
            }, (z: string) => z)
          }
          .width('100%')
        }

        Column() {
          Row({ space: 8 }) {
            SymbolGlyph(this.listSheetCardIcon())
              .fontSize(17)
              .fontColor([this.pal.accent])
              .flexShrink(0)
            Text(this.listSheetCardLabel())
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.fg)
              .layoutWeight(1)
            Text(formatListCountLabel(
              this.isUpListSheet() ? this.activeUpRowsFiltered().length : this.activeRuleRowsFiltered().length,
              this.isUpListSheet() ? this.activeUpRowsAll().length : this.activeRuleRowsAll().length,
              this.isUpListSheet() ? '人' : '条',
              this.sheetSearchQuery
            ))
              .fontSize(Tokens.fsCaption)
              .fontColor(this.pal.dim2)
              .flexShrink(0)
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .alignItems(VerticalAlign.Center)

          if (this.isUpListSheet()) {
            if (this.activeUpRowsAll().length === 0) {
              this.sheetCardDivider()
              Text(this.sheetKind === 'whitelistUps'
                ? '暂无白名单 UP，加入后全站免受关键词与质量阈值过滤'
                : '暂无仅看 UP，开启首页质量筛选后仅展示所列 UP 内容')
                .fontSize(Tokens.fsCaption)
                .fontColor(this.pal.dim2)
                .lineHeight(18)
                .width('100%')
                .padding(14)
            } else if (this.activeUpRowsFiltered().length === 0) {
              this.sheetCardDivider()
              Text('未找到匹配「' + this.sheetSearchQuery.trim() + '」的 UP')
                .fontSize(Tokens.fsCaption)
                .fontColor(this.pal.dim2)
                .width('100%')
                .padding(14)
            } else {
              Scroll() {
                Column() {
                  ForEach(this.activeUpRowsFiltered(), (row: UnifiedUpRowItem) => {
                    Column() {
                      this.sheetCardDivider()
                      UnifiedUpRowView({
                        kind: this.activeUpKind(),
                        mid: row.mid,
                        primaryText: row.primaryText,
                        secondaryText: row.secondaryText,
                        canOpenSpace: row.canOpenSpace,
                        inSheet: true,
                        loggedIn: false,
                        showAccountSync: false,
                        actionLabel: '移出',
                        accentAction: false,
                        rowId: 'home_filter_up_row_' + row.stableKey,
                        removeBtnId: 'home_filter_remove_' + row.stableKey,
                        onOpenSpace: () => {
                          this.openUpSpaceFromSheet(row.mid, row.name);
                        },
                        onRemove: () => {
                          this.removeUpRow(row);
                        }
                      })
                    }
                    .width('100%')
                  }, (row: UnifiedUpRowItem) => row.stableKey)
                }
                .width('100%')
              }
              .width('100%')
              .constraintSize({
                maxHeight: resolveListSheetMaxHeightVp(this.winHeightVp, false, this.sheetSearchOpen)
              })
              .align(Alignment.Top)
              .scrollBar(BarState.Off)
              .edgeEffect(EdgeEffect.Spring)
            }
          } else {
            if (this.activeRuleRowsAll().length === 0) {
              this.sheetCardDivider()
              Text(this.sheetKind === 'blockedZones' || this.sheetKind === 'onlyZones'
                ? '暂未添加分区规则，可在上方输入或直接点选常用分区'
                : '暂无关键词规则，支持普通子串与 /广告|推广/i 格式正则表达式')
                .fontSize(Tokens.fsCaption)
                .fontColor(this.pal.dim2)
                .lineHeight(18)
                .width('100%')
                .padding(14)
            } else if (this.activeRuleRowsFiltered().length === 0) {
              this.sheetCardDivider()
              Text('未找到匹配「' + this.sheetSearchQuery.trim() + '」的规则')
                .fontSize(Tokens.fsCaption)
                .fontColor(this.pal.dim2)
                .width('100%')
                .padding(14)
            } else {
              Scroll() {
                Column() {
                  ForEach(this.activeRuleRowsFiltered(), (row: UnifiedRuleRowItem) => {
                    Column() {
                      this.sheetCardDivider()
                      UnifiedRuleRowView({
                        text: row.text,
                        isRegex: row.isRegex,
                        inSheet: true,
                        actionLabel: '移除',
                        removeBtnId: 'home_filter_rule_remove_' + row.text,
                        onRemove: () => {
                          this.removeRuleByText(row.text);
                        }
                      })
                    }
                    .width('100%')
                  }, (row: UnifiedRuleRowItem) => row.stableKey)
                }
                .width('100%')
              }
              .width('100%')
              .constraintSize({
                maxHeight: resolveListSheetMaxHeightVp(
                  this.winHeightVp,
                  this.sheetKind === 'blockedZones' || this.sheetKind === 'onlyZones',
                  this.sheetSearchOpen
                )
              })
              .align(Alignment.Top)
              .scrollBar(BarState.Off)
              .edgeEffect(EdgeEffect.Spring)
            }
          }
        }
        .id('home_filter_unified_list_card')
        .width('100%')
        .borderRadius(Tokens.rLg)
        .backgroundColor(this.pal.surface2)
        .border({ width: 0.5, color: this.pal.line })
        .clip(true)
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 8, bottom: 26 })
    }
  }

  @Builder
  pageTopBar() {
    SettingsHeader({
      title: '首页筛选',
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

            SettingsGroupTitle({
              label: '质量筛选总开关',
              entered: this.entered,
              distanceVp: this.cardDist('g_master', 0)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_master', n); })
            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.funnel'),
                title: '启用首页质量筛选',
                subtitle: '开启后启用严格模式、质量档位/阈值与「仅看」规则；拉黑 UP、充电专属、屏蔽关键词与屏蔽分区始终生效',
                isOn: this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_master', 40),
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.enabled = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.checkmark_shield'),
                title: '严格模式',
                subtitle: this.filter.enabled
                  ? '缺少播放量/赞率/分区字段的卡片也将按严格规则过滤'
                  : '需先开启上方「启用首页质量筛选」',
                isOn: this.filter.strictMode,
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_master', 40),
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.strictMode = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.arrow_counterclockwise'),
                title: '恢复默认',
                valueText: '清空全部规则',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_master', 40),
                onTap: () => {
                  this.commit(defaultHomeFilterConfig());
                  PrefsStore.clearDislikedVideos();
                  this.dislikedCount = 0;
                  Toast.ok('已清空全部首页筛选规则');
                }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'filter_master', this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_master', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_master')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_master', 40), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_master', n);
              this.recordAnchor('filter_master', n);
            })

            SettingsGroupTitle({
              label: '质量档位与阈值',
              entered: this.entered,
              distanceVp: this.cardDist('g_quality', 160)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_quality', n); })
            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.star_trophy'),
                title: '质量档位',
                valueText: HomeFilterEngine.tierLabel(this.filter.presetTier),
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 200),
                onTap: () => { this.openSheet('tier'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.play_circle'),
                title: '最少播放数',
                valueText: findOpt(MIN_VIEW_OPTS, String(this.filter.minViews)),
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 200),
                onTap: () => { this.openSheet('minViews'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.hand_thumbsup'),
                title: '赞率下限',
                valueText: findOpt(LIKE_RATE_OPTS, String(this.filter.minLikeRatePct)),
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 200),
                onTap: () => { this.openSheet('likeRate'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.timer'),
                title: '最短时长',
                valueText: findOpt(MIN_DUR_OPTS, String(this.filter.minDurationSec)),
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 200),
                onTap: () => { this.openSheet('minDur'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.hourglass'),
                title: '最长时长',
                valueText: findOpt(MAX_DUR_OPTS, String(this.filter.maxDurationSec)),
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 200),
                onTap: () => { this.openSheet('maxDur'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.calendar'),
                title: '发布时间窗',
                valueText: findOpt(PUB_AGE_OPTS, String(this.filter.maxPubAgeDays)),
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 200),
                onTap: () => { this.openSheet('pubAge'); }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, this.highlightAnchor === 'filter_quality', this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_quality', 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_quality')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_quality', 200), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onAreaChange((_o: Area, n: Area) => {
              this.wave.record('c_quality', n);
              this.recordAnchor('filter_quality', n);
            })

            SettingsGroupTitle({
              label: '全局生效范围',
              entered: this.entered,
              distanceVp: this.cardDist('g_scope', 360)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_scope', n); })
            Column() {
              SettingsToggleRow({
                icon: $r('sys.symbol.flame'),
                title: '应用到热门频道',
                subtitle: '综合热门、每周必看、入站必刷均生效',
                isOn: this.filter.applyToHot,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_scope', 400),
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.applyToHot = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.crown'),
                title: '应用到排行榜',
                isOn: this.filter.applyToRank,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_scope', 400),
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.applyToRank = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.play_square'),
                title: '应用到播放页相关推荐',
                isOn: this.filter.applyToRelated,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_scope', 400),
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.applyToRelated = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.magnifyingglass'),
                title: '应用到搜索结果',
                subtitle: '搜索视频时自动屏蔽命中标题关键词/正则与充电专属视频',
                isOn: this.filter.applyToSearch,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_scope', 400),
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.applyToSearch = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.bolt_shield'),
                title: '屏蔽充电专属视频',
                subtitle: '自动隐藏标记为充电专属的付费视频',
                isOn: this.filter.blockChargeOnly,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_scope', 400),
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.blockChargeOnly = v;
                  this.commit(n);
                }
              })
              SettingsDivider()
              SettingsToggleRow({
                icon: $r('sys.symbol.person_badge_heart'),
                title: '豁免已关注 UP 主',
                subtitle: '已关注的 UP 主免受关键词、播放量与赞率过滤',
                isOn: this.filter.exemptFollowedUps,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_scope', 400),
                onChanged: (v: boolean) => {
                  const n: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
                  n.exemptFollowedUps = v;
                  this.commit(n);
                }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_scope', 400), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_scope')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_scope', 400), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_scope', n); })

            SettingsGroupTitle({
              label: 'UP 名单',
              entered: this.entered,
              distanceVp: this.cardDist('g_ups', 560)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_ups', n); })
            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.person_badge_nosign'),
                title: '屏蔽 UP',
                subtitle: '支持查看拉黑时间、填写拉黑备注与切换排序',
                valueText: this.blockedUpTotalCount() > 0 ? (this.blockedUpTotalCount() + ' 人') : '',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_ups', 600),
                onTap: () => { this.openSheet('blockedUps'); }
              })
              .id('home_filter_blocked_ups_row')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.person_badge_checkmark'),
                title: '共享 UP 白名单',
                subtitle: '白名单 UP 在全站免受关键词与质量阈值过滤',
                valueText: this.whitelistUpRows.length > 0 ? (this.whitelistUpRows.length + ' 人') : '',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_ups', 600),
                onTap: () => { this.openSheet('whitelistUps'); }
              })
              .id('home_filter_whitelist_ups_row')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.person_badge_star'),
                title: '仅看 UP',
                subtitle: this.filter.enabled ? '' : '需先开启上方「启用首页质量筛选」',
                valueText: this.onlyUpRows.length > 0 ? (this.onlyUpRows.length + ' 人') : '',
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_ups', 600),
                onTap: () => { this.openSheet('onlyUps'); }
              })
              .id('home_filter_only_ups_row')
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_ups', 600), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_ups')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_ups', 600), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_ups', n); })

            SettingsGroupTitle({
              label: '标题与分区',
              entered: this.entered,
              distanceVp: this.cardDist('g_kw_zone', 720)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_kw_zone', n); })
            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.doc_text_badge_nosign'),
                title: '屏蔽标题关键词',
                valueText: this.blockedKwRows.length > 0 ? (this.blockedKwRows.length + ' 条') : '',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_kw_zone', 760),
                onTap: () => { this.openSheet('blockedKws'); }
              })
              .id('home_filter_blocked_kws_row')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.doc_text_badge_checkmark'),
                title: '仅看标题关键词',
                subtitle: this.filter.enabled ? '' : '需先开启上方「启用首页质量筛选」',
                valueText: this.onlyKwRows.length > 0 ? (this.onlyKwRows.length + ' 条') : '',
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_kw_zone', 760),
                onTap: () => { this.openSheet('onlyKws'); }
              })
              .id('home_filter_only_kws_row')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.nosign'),
                title: '屏蔽分区',
                valueText: this.blockedZoneRows.length > 0 ? (this.blockedZoneRows.length + ' 项') : '',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_kw_zone', 760),
                onTap: () => { this.openSheet('blockedZones'); }
              })
              .id('home_filter_blocked_zones_row')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.square_grid_2x2'),
                title: '仅看分区',
                subtitle: this.filter.enabled ? '' : '需先开启上方「启用首页质量筛选」',
                valueText: this.onlyZoneRows.length > 0 ? (this.onlyZoneRows.length + ' 项') : '',
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_kw_zone', 760),
                onTap: () => { this.openSheet('onlyZones'); }
              })
              .id('home_filter_only_zones_row')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.eye_slash'),
                title: '已隐藏不感兴趣内容',
                subtitle: '清空后已隐藏视频将重新允许推荐',
                valueText: this.dislikedCount > 0 ? (this.dislikedCount + ' 条 · 清空') : '0 条',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_kw_zone', 760),
                onTap: () => {
                  if (this.dislikedCount <= 0) {
                    Toast.info('当前暂无已标记不感兴趣的内容');
                    return;
                  }
                  PrefsStore.clearDislikedVideos();
                  this.dislikedCount = 0;
                  Haptics.success();
                  Toast.ok('已清空不感兴趣隐藏记录');
                }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_kw_zone', 760), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_kw_zone')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_kw_zone', 760), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_kw_zone', n); })

            SettingsGroupTitle({
              label: '筛选方案',
              entered: this.entered,
              distanceVp: this.cardDist('g_profile', 900)
            })
              .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('g_profile', n); })
            Column() {
              SettingsLinkRow({
                icon: $r('sys.symbol.bookmark'),
                title: '启用方案',
                valueText: this.activeProfileLabel(),
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_profile', 940),
                onTap: () => { this.openSheet('pickProfile'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.plus_bookmark'),
                title: '新建方案',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_profile', 940),
                onTap: () => { this.openSheet('newProfile'); }
              })
            }
            .width('100%')
            .borderRadius(settingsGroupRadius(this.playerInfoBoxStyle, this.winWidthVp))
            .backgroundColor(settingsGroupBg(this.playerInfoBoxStyle, this.hdsOn, this.themeDark, undefined, this.pal))
            .border(settingsGroupBorder(this.playerInfoBoxStyle, this.hdsOn, false, this.winWidthVp, this.pal))
            .shadow(settingsGroupShadow(this.playerInfoBoxStyle, this.hdsOn, this.pal))
            .clip(true)
            .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
            .animation(this.useBloom() && this.entered
              ? Motion.bloomOpacityAnimByDist(this.cardDist('c_profile', 940), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .scale({
              x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
              centerY: this.wave.scaleCenterY('c_profile')
            })
            .animation(this.useBloom() && this.entered
              ? Motion.bloomTransformAnimByDist(this.cardDist('c_profile', 940), this.motionMode, Motion.BASE_DELAY_SECONDARY)
              : null)
            .onSizeChange((_o: SizeOptions, n: SizeOptions) => { this.wave.recordSize('c_profile', n); })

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
      .edgeEffect(EdgeEffect.Spring)

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.sheetOpen, this.filterSheet(), this.filterSheetOpts())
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
      this.syncFromStore();
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(Color.Transparent)
  }
}
