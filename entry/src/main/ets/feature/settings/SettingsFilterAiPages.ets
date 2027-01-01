import { resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { AppCtx } from '../../common/AppCtx';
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
import {
  HOME_FILTER_LIKE_RATE_OPTIONS,
  HOME_FILTER_MAX_DUR_OPTIONS,
  HOME_FILTER_MIN_DUR_OPTIONS,
  HOME_FILTER_MIN_VIEW_OPTIONS,
  HOME_FILTER_PUB_AGE_OPTIONS,
  HomeFilterProfile,
  HomeFilterThresholdOption,
  ProfileRuleReplaceResult,
  formatHomeFilterProfileStatsLine,
  formatThresholdOptionLabel,
  replaceRuleItemInProfileList,
  resolveTierForThresholds
} from '../../core/filter/HomeFilterProfileRules';
import { countUniqueLocalBlockedUps } from '../../core/filter/LocalBlacklistHelper';
import {
  AppSettings,
  BlockedUpEntry,
  HomeFilterConfig,
  PrefsStore,
  defaultHomeFilterConfig
} from '../../core/storage/PrefsStore';
import { HomeFilterProfileSheet } from './HomeFilterProfileSheet';
import { BlockedUpsManageSheet } from './LocalBlacklistSheet';
import { SettingsAiSummaryPage, SettingsAsrPage } from './SettingsAiSummaryPage';
import { SettingsBlacklistPage } from './SettingsBlacklistPage';
import { SettingsDynCommentPage } from './SettingsDynCommentPage';
import { isSettingNewBadgeActive } from './SettingsNewBadgeCatalog';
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

function toThresholdPickOptions(opts: HomeFilterThresholdOption[]): PickOption[] {
  const out: PickOption[] = [];
  for (let i = 0; i < opts.length; i++) {
    out.push({ id: String(opts[i].value), label: opts[i].label });
  }
  return out;
}

const MIN_VIEW_OPTS: PickOption[] = toThresholdPickOptions(HOME_FILTER_MIN_VIEW_OPTIONS);
const LIKE_RATE_OPTS: PickOption[] = toThresholdPickOptions(HOME_FILTER_LIKE_RATE_OPTIONS);
const MIN_DUR_OPTS: PickOption[] = toThresholdPickOptions(HOME_FILTER_MIN_DUR_OPTIONS);
const MAX_DUR_OPTS: PickOption[] = toThresholdPickOptions(HOME_FILTER_MAX_DUR_OPTIONS);
const PUB_AGE_OPTS: PickOption[] = toThresholdPickOptions(HOME_FILTER_PUB_AGE_OPTIONS);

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
  @State private blockedTagRows: UnifiedRuleRowItem[] = [];
  @State private onlyTagRows: UnifiedRuleRowItem[] = [];
  @State private blockedZoneRows: UnifiedRuleRowItem[] = [];
  @State private onlyZoneRows: UnifiedRuleRowItem[] = [];
  @State private dislikedCount: number = PrefsStore.dislikedVideoCount();
  @State private sheetKind: string = '';
  @State private sheetOpen: boolean = false;
  @State private sheetSearchOpen: boolean = false;
  @State private sheetSearchQuery: string = '';
  @State private tagDraft: string = '';
  @State private editingSheetRule: string = '';
  @State private profileSheetOpenSeq: number = 0;
  @State private entered: boolean = true;
  @State private highlightAnchor: string = '';

  @State private headerScrolled: boolean = false;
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
    this.blockedTagRows = buildUnifiedRuleRows(this.filter.blockedTags, 'blocked_tag');
    this.onlyTagRows = buildUnifiedRuleRows(this.filter.onlyTags, 'only_tag');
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
      this.editingSheetRule = '';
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

  private commit(next: HomeFilterConfig, syncActiveProfile: boolean = true): void {
    const s: AppSettings = PrefsStore.settings();
    s.homeFilter = syncActiveProfile
      ? HomeFilterEngine.syncActiveProfile(next)
      : HomeFilterEngine.cloneConfig(next);
    PrefsStore.saveSettings(s);
    this.lastRev = AppStorage.get<number>('settingsRev') ?? this.settingsRev;
    this.filter = HomeFilterEngine.cloneConfig(s.homeFilter);
    this.rebuildUnifiedRows();
  }

  private openSheet(k: string): void {
    this.sheetKind = k;
    this.tagDraft = '';
    this.editingSheetRule = '';
    this.sheetSearchOpen = false;
    this.sheetSearchQuery = '';
    if (k === 'pickProfile' || k === 'newProfile' || k === 'editActiveProfile') {
      this.profileSheetOpenSeq += 1;
    }
    this.sheetOpen = true;
  }

  private beginEditSheetRule(original: string): void {
    this.sheetSearchOpen = false;
    this.sheetSearchQuery = '';
    this.editingSheetRule = original;
    this.tagDraft = original;
    this.rebuildUnifiedRows();
    Haptics.tap();
  }

  private cancelEditSheetRule(): void {
    this.editingSheetRule = '';
    this.tagDraft = '';
    this.rebuildUnifiedRows();
    Haptics.soft();
  }

  private commitEditSheetRule(): void {
    if (this.editingSheetRule === '') {
      return;
    }
    const next: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
    let res: ProfileRuleReplaceResult;
    if (this.sheetKind === 'onlyUps') {
      res = replaceRuleItemInProfileList(next.onlyUps, this.editingSheetRule, this.tagDraft, true);
      if (res.status === 'updated') {
        next.onlyUps = res.next;
      }
    } else if (this.sheetKind === 'blockedKws') {
      res = replaceRuleItemInProfileList(next.blockedKeywords, this.editingSheetRule, this.tagDraft, false);
      if (res.status === 'updated') {
        next.blockedKeywords = res.next;
      }
    } else if (this.sheetKind === 'onlyKws') {
      res = replaceRuleItemInProfileList(next.onlyKeywords, this.editingSheetRule, this.tagDraft, false);
      if (res.status === 'updated') {
        next.onlyKeywords = res.next;
      }
    } else if (this.sheetKind === 'blockedTags') {
      res = replaceRuleItemInProfileList(next.blockedTags, this.editingSheetRule, this.tagDraft, true);
      if (res.status === 'updated') {
        next.blockedTags = res.next;
      }
    } else if (this.sheetKind === 'onlyTags') {
      res = replaceRuleItemInProfileList(next.onlyTags, this.editingSheetRule, this.tagDraft, true);
      if (res.status === 'updated') {
        next.onlyTags = res.next;
      }
    } else if (this.sheetKind === 'blockedZones') {
      res = replaceRuleItemInProfileList(next.blockedZones, this.editingSheetRule, this.tagDraft, false);
      if (res.status === 'updated') {
        next.blockedZones = res.next;
      }
    } else if (this.sheetKind === 'onlyZones') {
      res = replaceRuleItemInProfileList(next.onlyZones, this.editingSheetRule, this.tagDraft, false);
      if (res.status === 'updated') {
        next.onlyZones = res.next;
      }
    } else {
      this.cancelEditSheetRule();
      return;
    }
    if (res.status === 'empty') {
      Haptics.error();
      Toast.info('修改内容不能为空，若要删除请点「移除」');
      return;
    }
    if (res.status === 'duplicate') {
      Haptics.error();
      Toast.info('修改后的条目与列表中已有规则重复');
      return;
    }
    this.editingSheetRule = '';
    this.tagDraft = '';
    if (res.status === 'updated') {
      this.commit(next);
      Haptics.success();
      Toast.ok('已更新规则并同步当前方案');
    } else {
      this.rebuildUnifiedRows();
    }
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
    if (this.sheetKind === 'blockedTags') {
      return this.blockedTagRows;
    }
    if (this.sheetKind === 'onlyTags') {
      return this.onlyTagRows;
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
    if (this.sheetKind === 'blockedTags' || this.sheetKind === 'onlyTags') {
      return '输入视频标签名称或 /正则表达式/...';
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
    if (this.sheetKind === 'blockedTags' || this.sheetKind === 'onlyTags') {
      return $r('sys.symbol.bookmark');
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
    if (this.sheetKind === 'blockedTags') {
      return '已屏蔽视频标签';
    }
    if (this.sheetKind === 'onlyTags') {
      return '已添加仅看视频标签';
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
    if (this.sheetKind === 'blockedKws') {
      const updated = HomeFilterEngine.addBlockedKeyword(this.filter, val);
      this.tagDraft = '';
      if (updated !== null) {
        this.commit(updated, false);
        Haptics.tick();
      }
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
    } else if (this.sheetKind === 'onlyKws' && next.onlyKeywords.indexOf(val) < 0) {
      next.onlyKeywords.push(val);
    } else if (this.sheetKind === 'blockedTags') {
      const low: string = val.toLowerCase();
      const dup: boolean = next.blockedTags.some((t: string) => t.trim().toLowerCase() === low);
      if (!dup) {
        next.blockedTags.push(val);
      }
    } else if (this.sheetKind === 'onlyTags') {
      const low: string = val.toLowerCase();
      const dup: boolean = next.onlyTags.some((t: string) => t.trim().toLowerCase() === low);
      if (!dup) {
        next.onlyTags.push(val);
      }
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
    if (this.sheetKind === 'onlyUps' && this.editingSheetRule === row.rawValue) {
      this.editingSheetRule = '';
      this.tagDraft = '';
    }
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
    if (this.editingSheetRule === text) {
      this.editingSheetRule = '';
      this.tagDraft = '';
    }
    const next: HomeFilterConfig = HomeFilterEngine.cloneConfig(this.filter);
    if (this.sheetKind === 'blockedKws') {
      next.blockedKeywords = next.blockedKeywords.filter((k: string) => k.trim() !== text);
    } else if (this.sheetKind === 'onlyKws') {
      next.onlyKeywords = next.onlyKeywords.filter((k: string) => k.trim() !== text);
    } else if (this.sheetKind === 'blockedTags') {
      const low: string = text.trim().toLowerCase();
      next.blockedTags = next.blockedTags.filter((k: string) => k.trim().toLowerCase() !== low);
    } else if (this.sheetKind === 'onlyTags') {
      const low: string = text.trim().toLowerCase();
      next.onlyTags = next.onlyTags.filter((k: string) => k.trim().toLowerCase() !== low);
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
    if (this.sheetKind === 'blockedTags') {
      return '屏蔽视频标签（仅首页推荐）';
    }
    if (this.sheetKind === 'onlyTags') {
      return '仅看视频标签（仅首页推荐）';
    }
    if (this.sheetKind === 'blockedZones') {
      return '屏蔽分区';
    }
    return '仅看分区';
  }

  private activeProfileItem(): HomeFilterProfile | null {
    if (this.filter.activeProfileId === '') {
      return null;
    }
    for (let i = 0; i < this.filter.savedProfiles.length; i++) {
      if (this.filter.savedProfiles[i].id === this.filter.activeProfileId) {
        return this.filter.savedProfiles[i];
      }
    }
    return null;
  }

  private activeProfileLabel(): string {
    const cur: HomeFilterProfile | null = this.activeProfileItem();
    return cur !== null ? cur.name : '未启用';
  }

  private activeProfileStatsSummary(): string {
    const cur: HomeFilterProfile | null = this.activeProfileItem();
    if (cur === null) {
      return '';
    }
    return formatHomeFilterProfileStatsLine(cur);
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
          n.presetTier = resolveTierForThresholds(n.minViews, n.minLikeRatePct);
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
          n.presetTier = resolveTierForThresholds(n.minViews, n.minLikeRatePct);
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
    } else if (this.sheetKind === 'newProfile' || this.sheetKind === 'pickProfile' || this.sheetKind === 'editActiveProfile') {
      HomeFilterProfileSheet({
        initialMode: this.sheetKind === 'newProfile'
          ? 'create'
          : (this.sheetKind === 'editActiveProfile' ? 'edit' : 'pick'),
        initialEditProfileId: this.sheetKind === 'editActiveProfile' ? this.filter.activeProfileId : '',
        openSeq: this.profileSheetOpenSeq,
        onCommitFilter: (next: HomeFilterConfig) => {
          this.commit(next, false);
        },
        onOpenUpSpace: (mid: number, name: string) => {
          this.openUpSpaceFromSheet(mid, name);
        },
        onClose: () => {
          this.sheetOpen = false;
        }
      })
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
        } else if (this.editingSheetRule !== '') {
          Column({ space: 6 }) {
            Row({ space: 6 }) {
              Text('正在修改：' + this.editingSheetRule)
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              Text('取消')
                .id('home_filter_sheet_cancel_edit_btn')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.dim)
                .padding({ left: 9, right: 9, top: 3, bottom: 3 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => { this.cancelEditSheetRule(); })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row({ space: 8 }) {
              TextInput({ text: this.tagDraft, placeholder: this.listSheetInputPlaceholder() })
                .id('home_filter_sheet_edit_input')
                .layoutWeight(1)
                .height(40)
                .fontSize(Tokens.fsFoot)
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.isDark ? this.pal.surface3 : this.pal.surface)
                .fontColor(this.pal.fg)
                .placeholderColor(this.pal.dim2)
                .padding({ left: 14, right: 14 })
                .onChange((v: string) => { this.tagDraft = v; })
                .onSubmit(() => { this.commitEditSheetRule(); })

              Text('更新')
                .id('home_filter_sheet_save_edit_btn')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.accentInk)
                .padding({ left: 16, right: 16, top: 10, bottom: 10 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accent)
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => { this.commitEditSheetRule(); })
            }
            .width('100%')
          }
          .width('100%')
          .padding(10)
          .borderRadius(Tokens.rLg)
          .backgroundColor(this.pal.accentSoft)
          .border({ width: 0.8, color: this.pal.accent })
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
              this.isUpListSheet() ? '人' : ((this.sheetKind === 'blockedTags' || this.sheetKind === 'onlyTags') ? '个' : '条'),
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
                        rowClickable: this.sheetKind === 'onlyUps' && !row.canOpenSpace,
                        inSheet: true,
                        loggedIn: false,
                        showAccountSync: false,
                        showEditRule: this.sheetKind === 'onlyUps',
                        isEditingRule: this.sheetKind === 'onlyUps' && this.editingSheetRule === row.rawValue,
                        editRuleBtnId: 'home_filter_edit_' + row.stableKey,
                        actionLabel: '移出',
                        accentAction: false,
                        rowId: 'home_filter_up_row_' + row.stableKey,
                        removeBtnId: 'home_filter_remove_' + row.stableKey,
                        onOpenSpace: () => {
                          if (row.canOpenSpace) {
                            this.openUpSpaceFromSheet(row.mid, row.name);
                          } else if (this.sheetKind === 'onlyUps') {
                            this.beginEditSheetRule(row.rawValue);
                          }
                        },
                        onEditRule: () => {
                          this.beginEditSheetRule(row.rawValue);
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
                : (this.sheetKind === 'blockedTags' || this.sheetKind === 'onlyTags'
                  ? '暂未添加视频标签规则，支持普通词与 /正则/；标签补全后对首页推荐生效'
                  : '暂无关键词规则，支持普通子串与 /广告|推广/i 格式正则表达式'))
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
                        showEdit: true,
                        isEditing: this.editingSheetRule === row.text,
                        editBtnId: 'home_filter_rule_edit_' + row.text,
                        actionLabel: '移除',
                        removeBtnId: 'home_filter_rule_remove_' + row.text,
                        onEdit: () => {
                          this.beginEditSheetRule(row.text);
                        },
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
                valueText: formatThresholdOptionLabel(HOME_FILTER_MIN_VIEW_OPTIONS, this.filter.minViews, '\u2265 ', ''),
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 200),
                onTap: () => { this.openSheet('minViews'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.hand_thumbsup'),
                title: '赞率下限',
                valueText: formatThresholdOptionLabel(HOME_FILTER_LIKE_RATE_OPTIONS, this.filter.minLikeRatePct, '\u2265 ', '%'),
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 200),
                onTap: () => { this.openSheet('likeRate'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.timer'),
                title: '最短时长',
                valueText: formatThresholdOptionLabel(HOME_FILTER_MIN_DUR_OPTIONS, this.filter.minDurationSec, '\u2265 ', ' 秒'),
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 200),
                onTap: () => { this.openSheet('minDur'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.hourglass'),
                title: '最长时长',
                valueText: formatThresholdOptionLabel(HOME_FILTER_MAX_DUR_OPTIONS, this.filter.maxDurationSec, '\u2264 ', ' 秒'),
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_quality', 200),
                onTap: () => { this.openSheet('maxDur'); }
              })
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.calendar'),
                title: '发布时间窗',
                valueText: formatThresholdOptionLabel(HOME_FILTER_PUB_AGE_OPTIONS, this.filter.maxPubAgeDays, '', ' 天内'),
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
              label: '标题、分区与标签',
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
                icon: $r('sys.symbol.bookmark'),
                title: '屏蔽视频标签',
                subtitle: '按视频标签过滤，仅作用于首页推荐流',
                valueText: this.blockedTagRows.length > 0 ? (this.blockedTagRows.length + ' 个') : '',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_kw_zone', 760),
                onTap: () => { this.openSheet('blockedTags'); }
              })
              .id('home_filter_blocked_tags_row')
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.bookmark'),
                title: '仅看视频标签',
                subtitle: this.filter.enabled ? '按视频标签仅保留匹配内容，仅作用于首页推荐流' : '需先开启上方「启用首页质量筛选」',
                valueText: this.onlyTagRows.length > 0 ? (this.onlyTagRows.length + ' 个') : '',
                disabled: !this.filter.enabled,
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_kw_zone', 760),
                onTap: () => { this.openSheet('onlyTags'); }
              })
              .id('home_filter_only_tags_row')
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
                subtitle: '支持一键切换、编辑方案规则、复制副本与管理已保存方案',
                valueText: this.activeProfileLabel(),
                showNewBadge: isSettingNewBadgeActive('home_filter_profiles', AppCtx.appVersion()),
                newBadgeId: 'settings_new_badge_home_filter_profiles',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_profile', 940),
                onTap: () => { this.openSheet('pickProfile'); }
              })
              .id('home_filter_pick_profile_row')
              if (this.activeProfileItem() !== null) {
                SettingsDivider()
                SettingsLinkRow({
                  icon: $r('sys.symbol.square_and_pencil'),
                  title: '编辑当前方案',
                  subtitle: this.activeProfileStatsSummary(),
                  valueText: '改名 / 规则 / 阈值',
                  entered: this.entered,
                  cardDelay: this.cardDelayOf('c_profile', 940),
                  onTap: () => { this.openSheet('editActiveProfile'); }
                })
                .id('home_filter_edit_active_profile_row')
              }
              SettingsDivider()
              SettingsLinkRow({
                icon: $r('sys.symbol.plus_bookmark'),
                title: '新建方案',
                entered: this.entered,
                cardDelay: this.cardDelayOf('c_profile', 940),
                onTap: () => { this.openSheet('newProfile'); }
              })
              .id('home_filter_new_profile_row')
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
