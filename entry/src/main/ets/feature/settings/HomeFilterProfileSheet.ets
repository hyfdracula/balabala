import { Haptics } from '../../common/Haptics';
import { KeyboardShortcuts } from '../../common/KeyboardShortcuts';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { COMMON_BILI_ZONES, HomeFilterEngine } from '../../core/filter/HomeFilterEngine';
import {
  addRuleItemsToProfileList,
  applyTierPresetToProfile,
  buildDuplicatedProfileName,
  cloneHomeFilterProfile,
  cloneHomeFilterProfiles,
  extractSlashPackedKeywordsFromName,
  formatHomeFilterProfilePreview,
  formatHomeFilterProfileStatsLine,
  formatHomeFilterProfileThresholdLine,
  HOME_FILTER_LIKE_RATE_OPTIONS,
  HOME_FILTER_MAX_DUR_OPTIONS,
  HOME_FILTER_MIN_DUR_OPTIONS,
  HOME_FILTER_MIN_VIEW_OPTIONS,
  HOME_FILTER_PROFILE_NAME_MAX_LEN,
  HOME_FILTER_PROFILE_TIERS,
  HOME_FILTER_PUB_AGE_OPTIONS,
  homeFilterTierLabel,
  HomeFilterProfile,
  HomeFilterProfileTierOption,
  HomeFilterThresholdField,
  HomeFilterThresholdOption,
  parseProfileBatchRuleInputs,
  parseProfileQuickRuleInputs,
  ProfileRuleMutationResult,
  ProfileRuleReplaceResult,
  removeRuleItemFromProfileList,
  replaceRuleItemInProfileList,
  resolveProfileSheetScrollMaxHeightVp,
  summarizeHomeFilterProfile,
  updateProfileThreshold
} from '../../core/filter/HomeFilterProfileRules';
import { HomeFilterConfig, PrefsStore } from '../../core/storage/PrefsStore';
import { SettingsSwitch } from './SettingsWidgets';
import {
  buildUnifiedOnlyUpRows,
  buildUnifiedRuleRows,
  filterUnifiedRuleRows,
  filterUnifiedUpRows,
  formatListCountLabel,
  shouldShowListSearchToggle,
  UnifiedRuleRowItem,
  UnifiedUpRowItem
} from './UpListHelpers';
import {
  UnifiedListSearchBar,
  UnifiedRuleRowView,
  UnifiedUpRowView
} from './UpListWidgets';

/**
 * 首页筛选「启用方案 / 新建方案 / 编辑方案」一体化底部半模态管理组件：
 * - 单层 `bindSheet` 内原位切换「方案列表（pick）」「新建方案（create）」「编辑方案（edit）」，
 *   彻底规避双层 `bindSheet` 冲突与嵌套滚动抢滑；
 * - 方案卡片保留点击一键启用旧习惯，同时补充准确分项统计（仅看词/屏蔽词/仅看UP/分区）、规则预览、
 *   独立「编辑」按钮与按 ID 安全删除（杜绝 `ForEach` 闭包索引漂移误删）；
 * - 编辑器支持改名、档位与严格模式调整、分组增删（仅看词 / 屏蔽词 / 仅看UP / 分区）与快捷单框多目标追加，
 *   保存时写回 `savedProfiles`，并在编辑已启用方案或点「保存并启用」时即时同步生效配置。
 */
@Component
export struct HomeFilterProfileSheet {
  @Prop initialMode: string = 'pick'; // 'pick' | 'create' | 'edit'
  @Prop initialEditProfileId: string = '';
  @Prop @Watch('onOpenSeqChanged') openSeq: number = 0;

  onCommitFilter: (next: HomeFilterConfig) => void = () => {};
  onOpenUpSpace: (mid: number, name: string) => void = () => {};
  onClose: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.WIN_HEIGHT_VP) winHeightVp: number = 844;
  @StorageLink(StorageKeys.BOTTOM_INSET) bottomInset: number = 20;
  @StorageLink('settingsRev') @Watch('onStoreChanged') settingsRev: number = 0;

  @State private viewMode: string = 'pick'; // 'pick' | 'create' | 'edit'
  @State private profiles: HomeFilterProfile[] = [];
  @State private activeProfileId: string = '';
  @State private filterEnabled: boolean = false;
  @State private confirmDeleteId: string = '';

  // 新建方案草稿
  @State private createNameDraft: string = '';
  @State private createPreviewStats: string = '';
  @State private createPreviewRules: string = '';

  // 编辑方案草稿
  @State private editingId: string = '';
  @State private draftName: string = '';
  @State private draftStrictMode: boolean = false;
  @State private draftPresetTier: string = 'off';
  @State private draftMinViews: number = 0;
  @State private draftMinLikeRatePct: number = 0;
  @State private draftMinDurationSec: number = 0;
  @State private draftMaxDurationSec: number = 0;
  @State private draftMaxPubAgeDays: number = 0;
  @State private draftOnlyKeywords: string[] = [];
  @State private draftBlockedKeywords: string[] = [];
  @State private draftOnlyUps: string[] = [];
  @State private draftBlockedTags: string[] = [];
  @State private draftOnlyTags: string[] = [];
  @State private draftBlockedZones: string[] = [];
  @State private draftOnlyZones: string[] = [];

  @State private onlyKwRows: UnifiedRuleRowItem[] = [];
  @State private blockedKwRows: UnifiedRuleRowItem[] = [];
  @State private onlyUpRows: UnifiedUpRowItem[] = [];
  @State private blockedTagRows: UnifiedRuleRowItem[] = [];
  @State private onlyTagRows: UnifiedRuleRowItem[] = [];
  @State private blockedZoneRows: UnifiedRuleRowItem[] = [];
  @State private onlyZoneRows: UnifiedRuleRowItem[] = [];

  @State private editRuleDraft: string = '';
  @State private editInputFocused: boolean = false;
  @State private batchInputOpen: boolean = false;
  @State private editingRuleTarget: string = ''; // '' | 'only_kw' | 'blocked_kw' | 'only_tag' | 'blocked_tag' | 'only_up' | 'blocked_zone' | 'only_zone'
  @State private editingRuleOriginal: string = '';
  @State private editSearchOpen: boolean = false;
  @State private editSearchQuery: string = '';
  @State private zonePickerOpen: boolean = false;
  @State private zonePickerTarget: string = 'blocked'; // 'blocked' | 'only'
  @State private zoneCustomDraft: string = '';
  @State private thresholdExpanded: boolean = false;

  private readonly inputFocusToken: string = KeyboardShortcuts.allocId('home_filter_profile_sheet');
  private lastOpenSeq: number = -1;

  aboutToAppear(): void {
    this.resetForOpen();
  }

  aboutToDisappear(): void {
    KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
  }

  private onOpenSeqChanged(): void {
    if (this.openSeq === this.lastOpenSeq) {
      return;
    }
    this.resetForOpen();
  }

  private onStoreChanged(): void {
    this.syncListFromStore();
  }

  private resetForOpen(): void {
    this.lastOpenSeq = this.openSeq;
    KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
    this.syncListFromStore();
    this.confirmDeleteId = '';
    this.createNameDraft = '';
    this.editRuleDraft = '';
    this.editInputFocused = false;
    this.batchInputOpen = false;
    this.editingRuleTarget = '';
    this.editingRuleOriginal = '';
    this.editSearchOpen = false;
    this.editSearchQuery = '';
    this.zonePickerOpen = false;
    this.zonePickerTarget = 'blocked';
    this.zoneCustomDraft = '';
    this.thresholdExpanded = false;
    this.editingId = '';
    if (this.initialMode === 'edit' && this.initialEditProfileId !== '') {
      for (let i = 0; i < this.profiles.length; i++) {
        if (this.profiles[i].id === this.initialEditProfileId) {
          this.loadProfileIntoEditor(this.profiles[i]);
          this.viewMode = 'edit';
          return;
        }
      }
    }
    this.viewMode = this.initialMode === 'create' ? 'create' : 'pick';
  }

  private syncListFromStore(): void {
    const hf: HomeFilterConfig = HomeFilterEngine.cloneConfig(PrefsStore.settings().homeFilter);
    this.profiles = cloneHomeFilterProfiles(hf.savedProfiles);
    this.activeProfileId = hf.activeProfileId;
    this.filterEnabled = hf.enabled;
    const snap: HomeFilterProfile = HomeFilterEngine.createProfileFromConfig(hf, '__preview__', '当前规则');
    this.createPreviewStats = formatHomeFilterProfileStatsLine(snap);
    this.createPreviewRules = formatHomeFilterProfilePreview(snap, 4);
  }

  private commitNext(next: HomeFilterConfig): void {
    this.onCommitFilter(next);
    this.syncListFromStore();
  }

  private liveProfileOf(id: string, fallback: HomeFilterProfile): HomeFilterProfile {
    for (let i = 0; i < this.profiles.length; i++) {
      if (this.profiles[i].id === id) {
        return this.profiles[i];
      }
    }
    return fallback;
  }

  private profileNameOf(id: string, fallback: HomeFilterProfile): string {
    return this.liveProfileOf(id, fallback).name;
  }

  private profileStatsOf(id: string, fallback: HomeFilterProfile): string {
    return formatHomeFilterProfileStatsLine(this.liveProfileOf(id, fallback));
  }

  private profilePreviewOf(id: string, fallback: HomeFilterProfile): string {
    return formatHomeFilterProfilePreview(this.liveProfileOf(id, fallback), 4);
  }

  private profileRuleTotalOf(id: string, fallback: HomeFilterProfile): number {
    return summarizeHomeFilterProfile(this.liveProfileOf(id, fallback)).totalRuleCount;
  }

  private applyProfileById(id: string): void {
    this.clearConfirmDelete();
    const hf: HomeFilterConfig = HomeFilterEngine.cloneConfig(PrefsStore.settings().homeFilter);
    let target: HomeFilterProfile | null = null;
    for (let i = 0; i < hf.savedProfiles.length; i++) {
      if (hf.savedProfiles[i].id === id) {
        target = hf.savedProfiles[i];
        break;
      }
    }
    if (target === null) {
      return;
    }
    this.commitNext(HomeFilterEngine.applyProfile(hf, target));
    Haptics.success();
    Toast.ok('已启用筛选方案「' + target.name + '」');
    this.onClose();
  }

  private requestDeleteProfileById(id: string): void {
    if (id === '') {
      return;
    }
    if (this.confirmDeleteId !== id) {
      this.confirmDeleteId = id;
      this.profiles = this.profiles.slice();
      Haptics.tick();
      Toast.info('再次点击确认删除该筛选方案');
      return;
    }
    this.deleteProfileById(id);
  }

  private clearConfirmDelete(): void {
    if (this.confirmDeleteId !== '') {
      this.confirmDeleteId = '';
      this.profiles = this.profiles.slice();
    }
  }

  private deleteProfileById(id: string): void {
    this.confirmDeleteId = '';
    const hf: HomeFilterConfig = HomeFilterEngine.cloneConfig(PrefsStore.settings().homeFilter);
    let removedName: string = '';
    for (let i = 0; i < hf.savedProfiles.length; i++) {
      if (hf.savedProfiles[i].id === id) {
        removedName = hf.savedProfiles[i].name;
        break;
      }
    }
    this.commitNext(HomeFilterEngine.deleteProfile(hf, id));
    Haptics.soft();
    if (removedName !== '') {
      Toast.ok('已删除筛选方案「' + removedName + '」');
    }
    if (this.viewMode === 'edit' && this.editingId === id) {
      this.editingId = '';
      this.viewMode = 'pick';
    }
  }

  private duplicateProfileById(id: string): void {
    this.clearConfirmDelete();
    const hf: HomeFilterConfig = HomeFilterEngine.cloneConfig(PrefsStore.settings().homeFilter);
    const newId: string = this.allocUniqueProfileId(hf.savedProfiles);
    const next: HomeFilterConfig = HomeFilterEngine.duplicateProfile(hf, id, newId);
    let created: HomeFilterProfile | null = null;
    for (let i = 0; i < next.savedProfiles.length; i++) {
      if (next.savedProfiles[i].id === newId) {
        created = next.savedProfiles[i];
        break;
      }
    }
    if (created === null) {
      return;
    }
    this.commitNext(next);
    this.loadProfileIntoEditor(created);
    this.viewMode = 'edit';
    Haptics.success();
    Toast.ok('已复制为新方案「' + created.name + '」，可直接修改');
  }

  private saveDraftAsCopy(): void {
    const cleanName: string = this.draftName.trim() !== '' ? this.draftName.trim() : '未命名方案';
    const hf: HomeFilterConfig = HomeFilterEngine.cloneConfig(PrefsStore.settings().homeFilter);
    const newId: string = this.allocUniqueProfileId(hf.savedProfiles);
    const finalProf: HomeFilterProfile = cloneHomeFilterProfile(this.buildDraftProfile());
    finalProf.id = newId;
    finalProf.name = buildDuplicatedProfileName(cleanName, hf.savedProfiles);
    const next: HomeFilterConfig = HomeFilterEngine.upsertProfile(hf, finalProf, false);
    this.commitNext(next);
    this.loadProfileIntoEditor(finalProf);
    this.viewMode = 'edit';
    Haptics.success();
    Toast.ok('已另存为副本「' + finalProf.name + '」');
  }

  private deactivateCurrentProfile(): void {
    this.clearConfirmDelete();
    const hf: HomeFilterConfig = HomeFilterEngine.cloneConfig(PrefsStore.settings().homeFilter);
    this.commitNext(HomeFilterEngine.deactivateProfile(hf));
    Haptics.soft();
    Toast.ok('已停用当前方案，保留现有筛选规则');
  }

  private enterCreateMode(): void {
    this.clearConfirmDelete();
    KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
    this.syncListFromStore();
    this.createNameDraft = '';
    this.viewMode = 'create';
    Haptics.tap();
  }

  private allocUniqueProfileId(existing: HomeFilterProfile[]): string {
    const base: string = 'fp_' + String(Date.now());
    let candidate: string = base;
    let seq: number = 1;
    while (existing.some((p: HomeFilterProfile) => p.id === candidate)) {
      seq += 1;
      candidate = base + '_' + String(seq);
    }
    return candidate;
  }

  private saveNewProfile(openEditorAfter: boolean): void {
    const name: string = this.createNameDraft.trim();
    if (name === '') {
      Haptics.error();
      Toast.info('请输入方案名称');
      return;
    }
    const hf: HomeFilterConfig = HomeFilterEngine.cloneConfig(PrefsStore.settings().homeFilter);
    const id: string = this.allocUniqueProfileId(hf.savedProfiles);
    const prof: HomeFilterProfile = HomeFilterEngine.createProfileFromConfig(hf, id, name);
    const next: HomeFilterConfig = HomeFilterEngine.cloneConfig(hf);
    next.savedProfiles.push(prof);
    next.activeProfileId = prof.id;
    this.commitNext(next);
    this.createNameDraft = '';
    Haptics.success();
    if (openEditorAfter) {
      this.loadProfileIntoEditor(prof);
      this.viewMode = 'edit';
      Toast.ok('已创建方案「' + prof.name + '」，可继续编辑规则');
      return;
    }
    Toast.ok('已保存筛选方案「' + prof.name + '」');
    this.onClose();
  }

  private beginEditProfileById(id: string): void {
    for (let i = 0; i < this.profiles.length; i++) {
      if (this.profiles[i].id === id) {
        this.loadProfileIntoEditor(this.profiles[i]);
        this.viewMode = 'edit';
        Haptics.tap();
        return;
      }
    }
  }

  private loadProfileIntoEditor(src: HomeFilterProfile): void {
    this.confirmDeleteId = '';
    KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
    const clean: HomeFilterProfile = cloneHomeFilterProfile(src);
    this.editingId = clean.id;
    this.draftName = clean.name;
    this.draftStrictMode = clean.strictMode;
    this.draftPresetTier = clean.presetTier;
    this.draftMinViews = clean.minViews;
    this.draftMinLikeRatePct = clean.minLikeRatePct;
    this.draftMinDurationSec = clean.minDurationSec;
    this.draftMaxDurationSec = clean.maxDurationSec;
    this.draftMaxPubAgeDays = clean.maxPubAgeDays;
    this.draftOnlyKeywords = clean.onlyKeywords.slice();
    this.draftBlockedKeywords = clean.blockedKeywords.slice();
    this.draftOnlyUps = clean.onlyUps.slice();
    this.draftBlockedTags = clean.blockedTags.slice();
    this.draftOnlyTags = clean.onlyTags.slice();
    this.draftBlockedZones = clean.blockedZones.slice();
    this.draftOnlyZones = clean.onlyZones.slice();
    this.editRuleDraft = '';
    this.editInputFocused = false;
    this.batchInputOpen = false;
    this.editingRuleTarget = '';
    this.editingRuleOriginal = '';
    this.editSearchOpen = false;
    this.editSearchQuery = '';
    this.zonePickerOpen = false;
    this.zonePickerTarget = 'blocked';
    this.zoneCustomDraft = '';
    this.thresholdExpanded = clean.presetTier === 'custom' ||
      clean.minDurationSec > 0 ||
      clean.maxDurationSec > 0 ||
      clean.maxPubAgeDays > 0;
    this.rebuildDraftRows();
  }

  private rebuildDraftRows(): void {
    this.onlyKwRows = buildUnifiedRuleRows(this.draftOnlyKeywords, 'only_kw');
    this.blockedKwRows = buildUnifiedRuleRows(this.draftBlockedKeywords, 'blocked_kw');
    this.onlyUpRows = buildUnifiedOnlyUpRows(this.draftOnlyUps);
    this.blockedTagRows = buildUnifiedRuleRows(this.draftBlockedTags, 'blocked_tag');
    this.onlyTagRows = buildUnifiedRuleRows(this.draftOnlyTags, 'only_tag');
    this.blockedZoneRows = buildUnifiedRuleRows(this.draftBlockedZones, 'blocked_zone');
    this.onlyZoneRows = buildUnifiedRuleRows(this.draftOnlyZones, 'only_zone');
  }

  private buildDraftProfile(): HomeFilterProfile {
    return {
      id: this.editingId,
      name: this.draftName.trim(),
      strictMode: this.draftStrictMode,
      presetTier: this.draftPresetTier,
      minViews: this.draftMinViews,
      minLikeRatePct: this.draftMinLikeRatePct,
      minDurationSec: this.draftMinDurationSec,
      maxDurationSec: this.draftMaxDurationSec,
      maxPubAgeDays: this.draftMaxPubAgeDays,
      onlyUps: this.draftOnlyUps.slice(),
      blockedKeywords: this.draftBlockedKeywords.slice(),
      onlyKeywords: this.draftOnlyKeywords.slice(),
      blockedTags: this.draftBlockedTags.slice(),
      onlyTags: this.draftOnlyTags.slice(),
      blockedZones: this.draftBlockedZones.slice(),
      onlyZones: this.draftOnlyZones.slice()
    };
  }

  private draftTotalRuleCount(): number {
    return this.onlyKwRows.length +
      this.blockedKwRows.length +
      this.onlyUpRows.length +
      this.blockedTagRows.length +
      this.onlyTagRows.length +
      this.blockedZoneRows.length +
      this.onlyZoneRows.length;
  }

  private filteredOnlyKwRows(): UnifiedRuleRowItem[] {
    return filterUnifiedRuleRows(this.onlyKwRows, this.editSearchQuery);
  }

  private filteredBlockedKwRows(): UnifiedRuleRowItem[] {
    return filterUnifiedRuleRows(this.blockedKwRows, this.editSearchQuery);
  }

  private filteredOnlyUpRows(): UnifiedUpRowItem[] {
    return filterUnifiedUpRows(this.onlyUpRows, this.editSearchQuery);
  }

  private filteredBlockedTagRows(): UnifiedRuleRowItem[] {
    return filterUnifiedRuleRows(this.blockedTagRows, this.editSearchQuery);
  }

  private filteredOnlyTagRows(): UnifiedRuleRowItem[] {
    return filterUnifiedRuleRows(this.onlyTagRows, this.editSearchQuery);
  }

  private filteredBlockedZoneRows(): UnifiedRuleRowItem[] {
    return filterUnifiedRuleRows(this.blockedZoneRows, this.editSearchQuery);
  }

  private filteredOnlyZoneRows(): UnifiedRuleRowItem[] {
    return filterUnifiedRuleRows(this.onlyZoneRows, this.editSearchQuery);
  }

  private applyDraftTier(tierId: string): void {
    const next: HomeFilterProfile = applyTierPresetToProfile(this.buildDraftProfile(), tierId);
    this.draftPresetTier = next.presetTier;
    this.draftMinViews = next.minViews;
    this.draftMinLikeRatePct = next.minLikeRatePct;
    Haptics.tick();
  }

  private applyDraftThreshold(field: HomeFilterThresholdField, value: number): void {
    const next: HomeFilterProfile = updateProfileThreshold(this.buildDraftProfile(), field, value);
    this.draftPresetTier = next.presetTier;
    this.draftMinViews = next.minViews;
    this.draftMinLikeRatePct = next.minLikeRatePct;
    this.draftMinDurationSec = next.minDurationSec;
    this.draftMaxDurationSec = next.maxDurationSec;
    this.draftMaxPubAgeDays = next.maxPubAgeDays;
    Haptics.tick();
  }

  private slashRescueCandidates(): string[] {
    return extractSlashPackedKeywordsFromName(
      this.draftName,
      this.draftOnlyKeywords.length,
      this.draftBlockedKeywords.length
    );
  }

  private rescueSlashPackedNameTo(target: string): void {
    const items: string[] = this.slashRescueCandidates();
    if (items.length === 0) {
      return;
    }
    let res: ProfileRuleMutationResult;
    if (target === 'only_kw') {
      res = addRuleItemsToProfileList(this.draftOnlyKeywords, items, false);
      this.draftOnlyKeywords = res.next;
    } else {
      res = addRuleItemsToProfileList(this.draftBlockedKeywords, items, false);
      this.draftBlockedKeywords = res.next;
    }
    this.rebuildDraftRows();
    Haptics.success();
    Toast.ok('已将 ' + String(res.addedCount) + ' 个词拆入' + (target === 'only_kw' ? '仅看关键词' : '屏蔽关键词') + '，可按需修改方案名');
  }

  private editingRuleLabel(): string {
    if (this.editingRuleTarget === 'only_kw') {
      return '仅看词';
    }
    if (this.editingRuleTarget === 'blocked_kw') {
      return '屏蔽词';
    }
    if (this.editingRuleTarget === 'only_up') {
      return '仅看 UP';
    }
    if (this.editingRuleTarget === 'blocked_tag') {
      return '屏蔽标签';
    }
    if (this.editingRuleTarget === 'only_tag') {
      return '仅看标签';
    }
    if (this.editingRuleTarget === 'blocked_zone') {
      return '屏蔽分区';
    }
    if (this.editingRuleTarget === 'only_zone') {
      return '仅看分区';
    }
    return '条目';
  }

  private isEditingRuleRow(target: string, rawVal: string): boolean {
    return this.editingRuleTarget === target && this.editingRuleOriginal === rawVal;
  }

  private beginEditRule(target: string, original: string): void {
    this.batchInputOpen = false;
    this.editingRuleTarget = target;
    this.editingRuleOriginal = original;
    this.editRuleDraft = original;
    this.rebuildDraftRows();
    Haptics.tap();
  }

  private cancelRuleEdit(): void {
    this.editingRuleTarget = '';
    this.editingRuleOriginal = '';
    this.editRuleDraft = '';
    this.rebuildDraftRows();
    Haptics.soft();
  }

  private commitRuleEdit(): void {
    if (this.editingRuleTarget === '' || this.editingRuleOriginal === '') {
      return;
    }
    let res: ProfileRuleReplaceResult;
    if (this.editingRuleTarget === 'only_kw') {
      res = replaceRuleItemInProfileList(this.draftOnlyKeywords, this.editingRuleOriginal, this.editRuleDraft, false);
      if (res.status === 'updated') {
        this.draftOnlyKeywords = res.next;
      }
    } else if (this.editingRuleTarget === 'blocked_kw') {
      res = replaceRuleItemInProfileList(this.draftBlockedKeywords, this.editingRuleOriginal, this.editRuleDraft, false);
      if (res.status === 'updated') {
        this.draftBlockedKeywords = res.next;
      }
    } else if (this.editingRuleTarget === 'only_up') {
      res = replaceRuleItemInProfileList(this.draftOnlyUps, this.editingRuleOriginal, this.editRuleDraft, true);
      if (res.status === 'updated') {
        this.draftOnlyUps = res.next;
      }
    } else if (this.editingRuleTarget === 'blocked_tag') {
      res = replaceRuleItemInProfileList(this.draftBlockedTags, this.editingRuleOriginal, this.editRuleDraft, true);
      if (res.status === 'updated') {
        this.draftBlockedTags = res.next;
      }
    } else if (this.editingRuleTarget === 'only_tag') {
      res = replaceRuleItemInProfileList(this.draftOnlyTags, this.editingRuleOriginal, this.editRuleDraft, true);
      if (res.status === 'updated') {
        this.draftOnlyTags = res.next;
      }
    } else if (this.editingRuleTarget === 'blocked_zone') {
      res = replaceRuleItemInProfileList(this.draftBlockedZones, this.editingRuleOriginal, this.editRuleDraft, false);
      if (res.status === 'updated') {
        this.draftBlockedZones = res.next;
      }
    } else {
      res = replaceRuleItemInProfileList(this.draftOnlyZones, this.editingRuleOriginal, this.editRuleDraft, false);
      if (res.status === 'updated') {
        this.draftOnlyZones = res.next;
      }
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
    this.editingRuleTarget = '';
    this.editingRuleOriginal = '';
    this.editRuleDraft = '';
    this.rebuildDraftRows();
    if (res.status === 'updated') {
      Haptics.success();
      Toast.ok('已更新该条规则');
    }
  }

  private addDraftRuleTo(target: string): void {
    const inputs: string[] = this.batchInputOpen
      ? parseProfileBatchRuleInputs(this.editRuleDraft)
      : parseProfileQuickRuleInputs(this.editRuleDraft);
    if (inputs.length === 0) {
      Haptics.error();
      Toast.info('请先输入要添加的关键词、标签或 UP');
      return;
    }
    let res: ProfileRuleMutationResult;
    if (target === 'only_kw') {
      res = addRuleItemsToProfileList(this.draftOnlyKeywords, inputs, false);
      this.draftOnlyKeywords = res.next;
    } else if (target === 'blocked_kw') {
      res = addRuleItemsToProfileList(this.draftBlockedKeywords, inputs, false);
      this.draftBlockedKeywords = res.next;
    } else if (target === 'only_up') {
      res = addRuleItemsToProfileList(this.draftOnlyUps, inputs, true);
      this.draftOnlyUps = res.next;
    } else if (target === 'blocked_tag') {
      res = addRuleItemsToProfileList(this.draftBlockedTags, inputs, true);
      this.draftBlockedTags = res.next;
    } else {
      res = addRuleItemsToProfileList(this.draftOnlyTags, inputs, true);
      this.draftOnlyTags = res.next;
    }
    this.editRuleDraft = '';
    this.rebuildDraftRows();
    if (res.addedCount > 0) {
      Haptics.tick();
      if (res.duplicateCount > 0) {
        Toast.ok('已添加 ' + String(res.addedCount) + ' 项（跳过 ' + String(res.duplicateCount) + ' 项重复）');
      } else if (res.addedCount > 1) {
        Toast.ok('已批量添加 ' + String(res.addedCount) + ' 项');
      }
    } else {
      Toast.info('该条目已存在于对应列表中');
    }
  }

  private addCustomDraftZone(): void {
    const inputs: string[] = parseProfileBatchRuleInputs(this.zoneCustomDraft);
    if (inputs.length === 0) {
      Haptics.error();
      Toast.info('请输入自定义分区名称');
      return;
    }
    let res: ProfileRuleMutationResult;
    if (this.zonePickerTarget === 'blocked') {
      res = addRuleItemsToProfileList(this.draftBlockedZones, inputs, false);
      this.draftBlockedZones = res.next;
    } else {
      res = addRuleItemsToProfileList(this.draftOnlyZones, inputs, false);
      this.draftOnlyZones = res.next;
    }
    this.zoneCustomDraft = '';
    this.rebuildDraftRows();
    if (res.addedCount > 0) {
      Haptics.tick();
    } else {
      Toast.info('该分区已在对应列表中');
    }
  }

  private clearEditingIfMatches(target: string, rawVal: string): void {
    if (this.editingRuleTarget === target && this.editingRuleOriginal === rawVal) {
      this.editingRuleTarget = '';
      this.editingRuleOriginal = '';
      this.editRuleDraft = '';
    }
  }

  private removeDraftOnlyKw(text: string): void {
    this.clearEditingIfMatches('only_kw', text);
    this.draftOnlyKeywords = removeRuleItemFromProfileList(this.draftOnlyKeywords, text, false);
    this.rebuildDraftRows();
    Haptics.soft();
  }

  private removeDraftBlockedKw(text: string): void {
    this.clearEditingIfMatches('blocked_kw', text);
    this.draftBlockedKeywords = removeRuleItemFromProfileList(this.draftBlockedKeywords, text, false);
    this.rebuildDraftRows();
    Haptics.soft();
  }

  private removeDraftOnlyUp(row: UnifiedUpRowItem): void {
    this.clearEditingIfMatches('only_up', row.rawValue);
    this.draftOnlyUps = removeRuleItemFromProfileList(this.draftOnlyUps, row.rawValue, true);
    this.rebuildDraftRows();
    Haptics.soft();
  }

  private removeDraftTag(kind: string, text: string): void {
    if (kind === 'blocked') {
      this.clearEditingIfMatches('blocked_tag', text);
      this.draftBlockedTags = removeRuleItemFromProfileList(this.draftBlockedTags, text, true);
    } else {
      this.clearEditingIfMatches('only_tag', text);
      this.draftOnlyTags = removeRuleItemFromProfileList(this.draftOnlyTags, text, true);
    }
    this.rebuildDraftRows();
    Haptics.soft();
  }

  private hasDraftZone(z: string): boolean {
    const list: string[] = this.zonePickerTarget === 'blocked' ? this.draftBlockedZones : this.draftOnlyZones;
    return list.indexOf(z) >= 0;
  }

  private toggleDraftZone(z: string): void {
    if (this.zonePickerTarget === 'blocked') {
      if (this.draftBlockedZones.indexOf(z) >= 0) {
        this.clearEditingIfMatches('blocked_zone', z);
        this.draftBlockedZones = removeRuleItemFromProfileList(this.draftBlockedZones, z, false);
      } else {
        this.draftBlockedZones = addRuleItemsToProfileList(this.draftBlockedZones, [z], false).next;
      }
    } else {
      if (this.draftOnlyZones.indexOf(z) >= 0) {
        this.clearEditingIfMatches('only_zone', z);
        this.draftOnlyZones = removeRuleItemFromProfileList(this.draftOnlyZones, z, false);
      } else {
        this.draftOnlyZones = addRuleItemsToProfileList(this.draftOnlyZones, [z], false).next;
      }
    }
    this.rebuildDraftRows();
    Haptics.tick();
  }

  private removeDraftZone(kind: string, z: string): void {
    if (kind === 'blocked') {
      this.clearEditingIfMatches('blocked_zone', z);
      this.draftBlockedZones = removeRuleItemFromProfileList(this.draftBlockedZones, z, false);
    } else {
      this.clearEditingIfMatches('only_zone', z);
      this.draftOnlyZones = removeRuleItemFromProfileList(this.draftOnlyZones, z, false);
    }
    this.rebuildDraftRows();
    Haptics.soft();
  }

  private needsSaveAndEnableChoice(): boolean {
    return this.editingId !== '' && (this.editingId !== this.activeProfileId || !this.filterEnabled);
  }

  private primarySaveButtonLabel(): string {
    if (this.editingId !== '' && this.editingId !== this.activeProfileId) {
      return '保存并启用';
    }
    if (!this.filterEnabled) {
      return '保存并开启筛选';
    }
    return '保存并同步生效';
  }

  private saveEditedProfile(activate: boolean): void {
    this.confirmDeleteId = '';
    const cleanName: string = this.draftName.trim();
    if (cleanName === '') {
      Haptics.error();
      Toast.info('方案名称不能为空');
      return;
    }
    const updated: HomeFilterProfile = this.buildDraftProfile();
    updated.name = cleanName;
    const hf: HomeFilterConfig = HomeFilterEngine.cloneConfig(PrefsStore.settings().homeFilter);
    const wasActive: boolean = hf.activeProfileId === updated.id;
    const next: HomeFilterConfig = HomeFilterEngine.upsertProfile(hf, updated, activate);
    this.commitNext(next);
    this.editInputFocused = false;
    KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
    Haptics.success();
    if (activate) {
      Toast.ok('已保存并启用方案「' + cleanName + '」');
      this.onClose();
      return;
    }
    Toast.ok(wasActive ? ('已保存并同步方案「' + cleanName + '」') : ('已保存方案「' + cleanName + '」'));
    this.editingId = '';
    this.viewMode = 'pick';
  }

  @Builder
  cardDivider() {
    Row()
      .width('100%')
      .height(0.5)
      .backgroundColor(this.pal.line)
      .margin({ left: 14 })
  }

  build() {
    Column({ space: 10 }) {
      if (this.viewMode === 'create') {
        // 新建方案视图（关键操作按钮置于输入行同行或上方，彻底避免鸿蒙软键盘 Translate 遮挡）
        Row({ space: 8 }) {
          Text('新建筛选方案')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          Text('保存并编辑')
            .id('home_filter_new_profile_save_edit_btn')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.accent)
            .padding({ left: 11, right: 11, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accentSoft)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.saveNewProfile(true);
            })

          if (this.profiles.length > 0) {
            Text('返回')
              .id('home_filter_new_profile_back_btn')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.dim)
              .padding({ left: 10, right: 10, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface2)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.soft();
                KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
                this.viewMode = 'pick';
              })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Column({ space: 4 }) {
          Text('当前将保存的规则快照')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.dim2)
            .width('100%')
          Text(this.createPreviewStats)
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.fg)
            .width('100%')
          if (this.createPreviewRules !== '') {
            Text(this.createPreviewRules)
              .fontSize(11.5)
              .fontColor(this.pal.dim)
              .lineHeight(16)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .width('100%')
          } else {
            Text('当前尚未添加关键词、标签、仅看 UP 或分区，输入名称后点右上角「保存并编辑」即可配置')
              .fontSize(11.5)
              .fontColor(this.pal.dim2)
              .lineHeight(16)
              .width('100%')
          }
        }
        .width('100%')
        .padding(12)
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.pal.surface2)
        .border({ width: 0.5, color: this.pal.line })

        Row({ space: 8 }) {
          TextInput({ text: this.createNameDraft, placeholder: '输入方案名称，例如：影视解说' })
            .id('home_filter_new_profile_name_input')
            .layoutWeight(1)
            .height(42)
            .maxLength(HOME_FILTER_PROFILE_NAME_MAX_LEN)
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.surface2)
            .fontColor(this.pal.fg)
            .placeholderColor(this.pal.dim2)
            .padding({ left: 14, right: 14 })
            .onFocus(() => {
              KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, true);
            })
            .onBlur(() => {
              KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
            })
            .onChange((v: string) => {
              this.createNameDraft = v;
            })
            .onSubmit(() => {
              this.saveNewProfile(false);
            })

          Text('保存方案')
            .id('home_filter_new_profile_save_btn')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.accentInk)
            .padding({ left: 16, right: 16, top: 11, bottom: 11 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accent)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => {
              this.saveNewProfile(false);
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      } else if (this.viewMode === 'edit') {
        // 编辑方案视图（顶栏常驻保存 + 顶部快捷加词栏位于滚动列表之上，软键盘弹起时零遮挡）
        Row({ space: 8 }) {
          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(12)
              .fontColor([this.pal.dim])
            Text('返回')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.dim)
          }
          .id('home_filter_profile_edit_back_btn')
          .padding({ left: 8, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.surface2)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.soft();
            this.editInputFocused = false;
            KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
            this.editingId = '';
            this.viewMode = 'pick';
          })

          Row({ space: 6 }) {
            Text('编辑方案')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .flexShrink(1)
            if (this.editingId !== '' && this.editingId === this.activeProfileId) {
              Text('已启用')
                .fontSize(10)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                .borderRadius(Tokens.rSm)
                .backgroundColor(this.pal.accentSoft)
                .flexShrink(0)
            }
          }
          .layoutWeight(1)
          .alignItems(VerticalAlign.Center)

          if (shouldShowListSearchToggle(this.draftTotalRuleCount(), this.editSearchOpen)) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(13)
                .fontColor([this.editSearchOpen ? this.pal.accent : this.pal.dim])
            }
            .id('home_filter_profile_edit_search_toggle')
            .accessibilityText('筛选方案内规则')
            .width(30)
            .height(30)
            .borderRadius(15)
            .backgroundColor(this.editSearchOpen ? this.pal.accentSoft : this.pal.surface2)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => {
              Haptics.tick();
              this.editSearchOpen = !this.editSearchOpen;
              if (!this.editSearchOpen) {
                this.editSearchQuery = '';
              }
            })
          }

          Text('保存')
            .id('home_filter_profile_edit_top_save_btn')
            .fontSize(Tokens.fsCaption)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.accentInk)
            .padding({ left: 13, right: 13, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accent)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.saveEditedProfile(false);
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.editSearchOpen) {
          UnifiedListSearchBar({
            query: this.editSearchQuery,
            placeholder: '搜索方案内的关键词、标签、UP 或分区...',
            inputId: 'home_filter_profile_edit_search_input',
            onQueryChange: (v: string) => {
              this.editSearchQuery = v;
            },
            onClear: () => {
              this.editSearchQuery = '';
            }
          })
        }

        // 顶部常驻快捷输入栏：支持单条原位修改、单行快捷追加与多行批量导入（位于滚动区上方，软键盘弹起时零遮挡）
        if (this.editingRuleTarget !== '') {
          Column({ space: 7 }) {
            Row({ space: 6 }) {
              Text('正在修改「' + this.editingRuleLabel() + '」')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .layoutWeight(1)
              Text('取消')
                .id('home_filter_profile_cancel_rule_edit_btn')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.dim)
                .padding({ left: 9, right: 9, top: 3, bottom: 3 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.cancelRuleEdit();
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row({ space: 8 }) {
              TextInput({ text: this.editRuleDraft, placeholder: '修改规则内容...' })
                .id('home_filter_profile_modify_rule_input')
                .layoutWeight(1)
                .height(38)
                .fontSize(Tokens.fsFoot)
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.isDark ? this.pal.surface3 : this.pal.surface)
                .fontColor(this.pal.fg)
                .placeholderColor(this.pal.dim2)
                .padding({ left: 14, right: 14 })
                .onFocus(() => {
                  this.editInputFocused = true;
                  KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, true);
                })
                .onBlur(() => {
                  this.editInputFocused = false;
                  KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
                })
                .onChange((v: string) => {
                  this.editRuleDraft = v;
                })
                .onSubmit(() => {
                  this.commitRuleEdit();
                })

              Text('更新')
                .id('home_filter_profile_apply_rule_edit_btn')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.accentInk)
                .padding({ left: 15, right: 15, top: 9, bottom: 9 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accent)
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.commitRuleEdit();
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          .width('100%')
          .padding(10)
          .borderRadius(Tokens.rLg)
          .backgroundColor(this.pal.accentSoft)
          .border({ width: 0.8, color: this.pal.accent })
        } else {
          Column({ space: 7 }) {
            Row({ space: 6 }) {
              if (this.batchInputOpen) {
                TextArea({ text: this.editRuleDraft, placeholder: '每行一条，或用「、」「；」批量分隔多词（/正则/ 整行保留）' })
                  .id('home_filter_profile_batch_input')
                  .layoutWeight(1)
                  .height(74)
                  .fontSize(Tokens.fsFoot)
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(this.pal.surface2)
                  .fontColor(this.pal.fg)
                  .placeholderColor(this.pal.dim2)
                  .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                  .onFocus(() => {
                    this.editInputFocused = true;
                    KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, true);
                  })
                  .onBlur(() => {
                    this.editInputFocused = false;
                    KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
                  })
                  .onChange((v: string) => {
                    this.editRuleDraft = v;
                  })
              } else {
                TextInput({ text: this.editRuleDraft, placeholder: '输入关键词、/正则/、视频标签或 UP 昵称/UID，再点下方列表添加' })
                  .id('home_filter_profile_edit_rule_input')
                  .layoutWeight(1)
                  .height(38)
                  .fontSize(Tokens.fsFoot)
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.surface2)
                  .fontColor(this.pal.fg)
                  .placeholderColor(this.pal.dim2)
                  .padding({ left: 14, right: 14 })
                  .onFocus(() => {
                    this.editInputFocused = true;
                    KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, true);
                  })
                  .onBlur(() => {
                    this.editInputFocused = false;
                    KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
                  })
                  .onChange((v: string) => {
                    this.editRuleDraft = v;
                  })
                  .onSubmit(() => {
                    this.addDraftRuleTo('only_kw');
                  })
              }

              Text(this.batchInputOpen ? '单行' : '批量')
                .id('home_filter_profile_batch_toggle_btn')
                .fontSize(11.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.batchInputOpen ? this.pal.accent : this.pal.dim)
                .padding({ left: 10, right: 10, top: 9, bottom: 9 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.batchInputOpen ? this.pal.accentSoft : this.pal.surface2)
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  Haptics.tick();
                  this.batchInputOpen = !this.batchInputOpen;
                })
            }
            .width('100%')
            .alignItems(this.batchInputOpen ? VerticalAlign.Top : VerticalAlign.Center)

            Row({ space: 8 }) {
              Text(this.onlyKwRows.length > 0 ? ('+ 仅看词 (' + String(this.onlyKwRows.length) + ')') : '+ 仅看词')
                .id('home_filter_profile_add_only_kw_btn')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.accent)
                .maxLines(1)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .padding({ top: 7.5, bottom: 7.5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  this.addDraftRuleTo('only_kw');
                })

              Text(this.blockedKwRows.length > 0 ? ('+ 屏蔽词 (' + String(this.blockedKwRows.length) + ')') : '+ 屏蔽词')
                .id('home_filter_profile_add_blk_kw_btn')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .maxLines(1)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .padding({ top: 7.5, bottom: 7.5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  this.addDraftRuleTo('blocked_kw');
                })

              Text(this.onlyUpRows.length > 0 ? ('+ 仅看UP (' + String(this.onlyUpRows.length) + ')') : '+ 仅看UP')
                .id('home_filter_profile_add_only_up_btn')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .maxLines(1)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .padding({ top: 7.5, bottom: 7.5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  this.addDraftRuleTo('only_up');
                })
            }
            .width('100%')

            Row({ space: 8 }) {
              Text(this.onlyTagRows.length > 0 ? ('+ 仅看标签 (' + String(this.onlyTagRows.length) + ')') : '+ 仅看标签')
                .id('home_filter_profile_add_only_tag_btn')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .maxLines(1)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .padding({ top: 7.5, bottom: 7.5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  this.addDraftRuleTo('only_tag');
                })

              Text(this.blockedTagRows.length > 0 ? ('+ 屏蔽标签 (' + String(this.blockedTagRows.length) + ')') : '+ 屏蔽标签')
                .id('home_filter_profile_add_blocked_tag_btn')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.fg)
                .maxLines(1)
                .textAlign(TextAlign.Center)
                .layoutWeight(1)
                .padding({ top: 7.5, bottom: 7.5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                .onClick(() => {
                  this.addDraftRuleTo('blocked_tag');
                })
            }
            .width('100%')
          }
          .width('100%')
        }

        Scroll() {
          Column({ space: 10 }) {
            // 1. 方案名称卡片（精简单行，让下方关键词列表首屏可见）
            Column({ space: 5 }) {
              Row() {
                Text('方案名称')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.dim)
                  .layoutWeight(1)
                Text(String(this.draftName.length) + '/' + String(HOME_FILTER_PROFILE_NAME_MAX_LEN))
                  .fontSize(11)
                  .fontColor(this.pal.dim2)
              }
              .width('100%')

              TextInput({ text: this.draftName, placeholder: '输入简短易辨识的方案名称...' })
                .id('home_filter_profile_edit_name_input')
                .width('100%')
                .height(36)
                .maxLength(HOME_FILTER_PROFILE_NAME_MAX_LEN)
                .fontSize(Tokens.fsFoot)
                .borderRadius(Tokens.rMd)
                .backgroundColor(this.pal.isDark ? this.pal.surface3 : this.pal.surface)
                .fontColor(this.pal.fg)
                .placeholderColor(this.pal.dim2)
                .padding({ left: 12, right: 12 })
                .onFocus(() => {
                  this.editInputFocused = true;
                  KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, true);
                })
                .onBlur(() => {
                  this.editInputFocused = false;
                  KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
                })
                .onChange((v: string) => {
                  this.draftName = v;
                })

              if (this.slashRescueCandidates().length >= 3) {
                Column({ space: 6 }) {
                  Text('检测到方案名包含 ' + String(this.slashRescueCandidates().length) + ' 个「/」分隔词且当前关键词为空，可一键拆入规则列表')
                    .fontSize(11)
                    .fontColor(this.pal.accent)
                    .lineHeight(16)
                    .width('100%')
                  Row({ space: 8 }) {
                    Text('拆入仅看词')
                      .id('home_filter_profile_rescue_only_kw_btn')
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.pal.accentInk)
                      .padding({ left: 11, right: 11, top: 5, bottom: 5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.pal.accent)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .onClick(() => {
                        this.rescueSlashPackedNameTo('only_kw');
                      })
                    Text('拆入屏蔽词')
                      .id('home_filter_profile_rescue_blk_kw_btn')
                      .fontSize(11.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.accent)
                      .padding({ left: 11, right: 11, top: 5, bottom: 5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.pal.isDark ? this.pal.surface3 : this.pal.surface)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .onClick(() => {
                        this.rescueSlashPackedNameTo('blocked_kw');
                      })
                  }
                  .width('100%')
                }
                .id('home_filter_profile_slash_rescue_banner')
                .width('100%')
                .padding(9)
                .margin({ top: 3 })
                .borderRadius(Tokens.rMd)
                .backgroundColor(this.pal.accentSoft)
              }
            }
            .width('100%')
            .padding(11)
            .borderRadius(Tokens.rLg)
            .backgroundColor(this.pal.surface2)
            .border({ width: 0.5, color: this.pal.line })

            // 2. 仅看关键词（包含词）
            Column() {
              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.doc_text_badge_checkmark'))
                  .fontSize(16)
                  .fontColor([this.pal.accent])
                  .flexShrink(0)
                Column({ space: 1 }) {
                  Text('仅看关键词（包含词）')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.fg)
                  Text('包含词圈定想看的标题（支持 /正则/，开启首页质量筛选生效）')
                    .fontSize(10.5)
                    .fontColor(this.pal.dim2)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                Text(formatListCountLabel(
                  this.filteredOnlyKwRows().length,
                  this.onlyKwRows.length,
                  '条',
                  this.editSearchQuery
                ))
                  .fontSize(Tokens.fsCaption)
                  .fontColor(this.pal.dim2)
                  .flexShrink(0)
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              .alignItems(VerticalAlign.Center)

              if (this.onlyKwRows.length === 0) {
                this.cardDivider()
                Text('暂无包含词，可在上方输入后点「+ 仅看词」添加')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(this.pal.dim2)
                  .padding({ left: 14, right: 14, top: 10, bottom: 12 })
                  .width('100%')
              } else if (this.filteredOnlyKwRows().length === 0) {
                this.cardDivider()
                Text('未找到匹配的包含词')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(this.pal.dim2)
                  .padding({ left: 14, right: 14, top: 10, bottom: 12 })
                  .width('100%')
              } else {
                ForEach(this.filteredOnlyKwRows(), (row: UnifiedRuleRowItem) => {
                  Column() {
                    this.cardDivider()
                    UnifiedRuleRowView({
                      text: row.text,
                      isRegex: row.isRegex,
                      inSheet: true,
                      showEdit: true,
                      isEditing: this.isEditingRuleRow('only_kw', row.text),
                      editBtnId: 'home_filter_profile_edit_only_kw_' + row.text,
                      actionLabel: '移除',
                      removeBtnId: 'home_filter_profile_rm_only_kw_' + row.text,
                      onEdit: () => {
                        this.beginEditRule('only_kw', row.text);
                      },
                      onRemove: () => {
                        this.removeDraftOnlyKw(row.text);
                      }
                    })
                  }
                  .width('100%')
                }, (row: UnifiedRuleRowItem) => row.stableKey)
              }
            }
            .id('home_filter_profile_only_kw_card')
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(this.pal.surface2)
            .border({ width: 0.5, color: this.pal.line })
            .clip(true)

            // 3. 屏蔽关键词（排除词）
            Column() {
              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.doc_text_badge_nosign'))
                  .fontSize(16)
                  .fontColor([this.pal.accent])
                  .flexShrink(0)
                Column({ space: 1 }) {
                  Text('屏蔽关键词（排除词）')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.fg)
                  Text('标题命中任一排除词即过滤（支持 /正则/）')
                    .fontSize(10.5)
                    .fontColor(this.pal.dim2)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                Text(formatListCountLabel(
                  this.filteredBlockedKwRows().length,
                  this.blockedKwRows.length,
                  '条',
                  this.editSearchQuery
                ))
                  .fontSize(Tokens.fsCaption)
                  .fontColor(this.pal.dim2)
                  .flexShrink(0)
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              .alignItems(VerticalAlign.Center)

              if (this.blockedKwRows.length === 0) {
                this.cardDivider()
                Text('暂无排除词，可在上方输入后点「+ 屏蔽词」添加')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(this.pal.dim2)
                  .padding({ left: 14, right: 14, top: 10, bottom: 12 })
                  .width('100%')
              } else if (this.filteredBlockedKwRows().length === 0) {
                this.cardDivider()
                Text('未找到匹配的排除词')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(this.pal.dim2)
                  .padding({ left: 14, right: 14, top: 10, bottom: 12 })
                  .width('100%')
              } else {
                ForEach(this.filteredBlockedKwRows(), (row: UnifiedRuleRowItem) => {
                  Column() {
                    this.cardDivider()
                    UnifiedRuleRowView({
                      text: row.text,
                      isRegex: row.isRegex,
                      inSheet: true,
                      showEdit: true,
                      isEditing: this.isEditingRuleRow('blocked_kw', row.text),
                      editBtnId: 'home_filter_profile_edit_blk_kw_' + row.text,
                      actionLabel: '移除',
                      removeBtnId: 'home_filter_profile_rm_blk_kw_' + row.text,
                      onEdit: () => {
                        this.beginEditRule('blocked_kw', row.text);
                      },
                      onRemove: () => {
                        this.removeDraftBlockedKw(row.text);
                      }
                    })
                  }
                  .width('100%')
                }, (row: UnifiedRuleRowItem) => row.stableKey)
              }
            }
            .id('home_filter_profile_blk_kw_card')
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(this.pal.surface2)
            .border({ width: 0.5, color: this.pal.line })
            .clip(true)

            // 3.5 视频标签规则（屏蔽标签 + 仅看标签，仅作用于首页推荐流）
            Column() {
              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.bookmark'))
                  .fontSize(16)
                  .fontColor([this.pal.accent])
                  .flexShrink(0)
                Column({ space: 1 }) {
                  Text('视频标签规则（' + String(this.blockedTagRows.length + this.onlyTagRows.length) + ' 个）')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.fg)
                  Text('按视频标签（非标题）筛选，支持 /正则/，仅作用于首页推荐流')
                    .fontSize(10.5)
                    .fontColor(this.pal.dim2)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              .alignItems(VerticalAlign.Center)

              if (this.blockedTagRows.length === 0 && this.onlyTagRows.length === 0) {
                this.cardDivider()
                Text('暂无标签规则，可在上方输入视频标签名后点「+ 仅看标签」或「+ 屏蔽标签」添加')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(this.pal.dim2)
                  .padding({ left: 14, right: 14, top: 10, bottom: 12 })
                  .width('100%')
              } else if (this.filteredBlockedTagRows().length === 0 && this.filteredOnlyTagRows().length === 0) {
                this.cardDivider()
                Text('未找到匹配的标签规则')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(this.pal.dim2)
                  .padding({ left: 14, right: 14, top: 10, bottom: 12 })
                  .width('100%')
              } else {
                ForEach(this.filteredBlockedTagRows(), (row: UnifiedRuleRowItem) => {
                  Column() {
                    this.cardDivider()
                    UnifiedRuleRowView({
                      text: row.text,
                      isRegex: row.isRegex,
                      badgeLabel: '屏蔽标签',
                      inSheet: true,
                      showEdit: true,
                      isEditing: this.isEditingRuleRow('blocked_tag', row.text),
                      editBtnId: 'home_filter_profile_edit_blk_tag_' + row.text,
                      actionLabel: '移除',
                      removeBtnId: 'home_filter_profile_rm_blk_tag_' + row.text,
                      onEdit: () => {
                        this.beginEditRule('blocked_tag', row.text);
                      },
                      onRemove: () => {
                        this.removeDraftTag('blocked', row.text);
                      }
                    })
                  }
                  .width('100%')
                }, (row: UnifiedRuleRowItem) => row.stableKey)

                ForEach(this.filteredOnlyTagRows(), (row: UnifiedRuleRowItem) => {
                  Column() {
                    this.cardDivider()
                    UnifiedRuleRowView({
                      text: row.text,
                      isRegex: row.isRegex,
                      badgeLabel: '仅看标签',
                      inSheet: true,
                      showEdit: true,
                      isEditing: this.isEditingRuleRow('only_tag', row.text),
                      editBtnId: 'home_filter_profile_edit_only_tag_' + row.text,
                      actionLabel: '移除',
                      removeBtnId: 'home_filter_profile_rm_only_tag_' + row.text,
                      onEdit: () => {
                        this.beginEditRule('only_tag', row.text);
                      },
                      onRemove: () => {
                        this.removeDraftTag('only', row.text);
                      }
                    })
                  }
                  .width('100%')
                }, (row: UnifiedRuleRowItem) => row.stableKey)
              }
            }
            .id('home_filter_profile_tag_card')
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(this.pal.surface2)
            .border({ width: 0.5, color: this.pal.line })
            .clip(true)

            // 4. 仅看 UP
            Column() {
              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.person_badge_star'))
                  .fontSize(16)
                  .fontColor([this.pal.accent])
                  .flexShrink(0)
                Column({ space: 1 }) {
                  Text('仅看 UP')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.fg)
                  Text('仅保留所列 UP 推荐（全站拉黑/白名单跨方案共享）')
                    .fontSize(10.5)
                    .fontColor(this.pal.dim2)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)
                Text(formatListCountLabel(
                  this.filteredOnlyUpRows().length,
                  this.onlyUpRows.length,
                  '人',
                  this.editSearchQuery
                ))
                  .fontSize(Tokens.fsCaption)
                  .fontColor(this.pal.dim2)
                  .flexShrink(0)
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              .alignItems(VerticalAlign.Center)

              if (this.onlyUpRows.length === 0) {
                this.cardDivider()
                Text('暂无仅看 UP，可在上方输入昵称或 UID 后点「+ 仅看UP」添加')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(this.pal.dim2)
                  .padding({ left: 14, right: 14, top: 10, bottom: 12 })
                  .width('100%')
              } else if (this.filteredOnlyUpRows().length === 0) {
                this.cardDivider()
                Text('未找到匹配的仅看 UP')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(this.pal.dim2)
                  .padding({ left: 14, right: 14, top: 10, bottom: 12 })
                  .width('100%')
              } else {
                ForEach(this.filteredOnlyUpRows(), (row: UnifiedUpRowItem) => {
                  Column() {
                    this.cardDivider()
                    UnifiedUpRowView({
                      kind: 'only',
                      mid: row.mid,
                      primaryText: row.primaryText,
                      secondaryText: row.secondaryText,
                      canOpenSpace: row.canOpenSpace,
                      rowClickable: !row.canOpenSpace,
                      inSheet: true,
                      loggedIn: false,
                      showAccountSync: false,
                      showEditRule: true,
                      isEditingRule: this.isEditingRuleRow('only_up', row.rawValue),
                      editRuleBtnId: 'home_filter_profile_edit_only_up_' + row.stableKey,
                      actionLabel: '移除',
                      accentAction: false,
                      rowId: 'home_filter_profile_up_row_' + row.stableKey,
                      removeBtnId: 'home_filter_profile_rm_only_up_' + row.stableKey,
                      onOpenSpace: () => {
                        if (row.canOpenSpace) {
                          this.onOpenUpSpace(row.mid, row.name);
                        } else {
                          this.beginEditRule('only_up', row.rawValue);
                        }
                      },
                      onEditRule: () => {
                        this.beginEditRule('only_up', row.rawValue);
                      },
                      onRemove: () => {
                        this.removeDraftOnlyUp(row);
                      }
                    })
                  }
                  .width('100%')
                }, (row: UnifiedUpRowItem) => row.stableKey)
              }
            }
            .id('home_filter_profile_only_up_card')
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(this.pal.surface2)
            .border({ width: 0.5, color: this.pal.line })
            .clip(true)

            // 5. 分区规则（屏蔽分区 + 仅看分区）
            Column() {
              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.square_grid_2x2'))
                  .fontSize(16)
                  .fontColor([this.pal.accent])
                  .flexShrink(0)
                Text('分区规则（' + String(this.blockedZoneRows.length + this.onlyZoneRows.length) + ' 项）')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.fg)
                  .layoutWeight(1)

                Text(this.zonePickerOpen ? '收起选区' : '选区配置')
                  .id('home_filter_profile_zones_toggle_btn')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accent)
                  .padding({ left: 10, right: 10, top: 4.5, bottom: 4.5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accentSoft)
                  .flexShrink(0)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    Haptics.tick();
                    this.zonePickerOpen = !this.zonePickerOpen;
                  })
              }
              .width('100%')
              .padding({ left: 14, right: 14, top: 10, bottom: 10 })
              .alignItems(VerticalAlign.Center)

              if (this.zonePickerOpen) {
                this.cardDivider()
                Column({ space: 8 }) {
                  Row({ space: 6 }) {
                    Text('点选加入：')
                      .fontSize(11.5)
                      .fontColor(this.pal.dim2)
                    Text('屏蔽分区')
                      .id('home_filter_profile_zone_mode_blocked')
                      .fontSize(11.5)
                      .fontWeight(this.zonePickerTarget === 'blocked' ? FontWeight.Bold : FontWeight.Normal)
                      .fontColor(this.zonePickerTarget === 'blocked' ? this.pal.accent : this.pal.dim)
                      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.zonePickerTarget === 'blocked'
                        ? this.pal.accentSoft
                        : (this.pal.isDark ? this.pal.surface3 : this.pal.surface))
                      .onClick(() => {
                        Haptics.tick();
                        this.zonePickerTarget = 'blocked';
                      })
                    Text('仅看分区')
                      .id('home_filter_profile_zone_mode_only')
                      .fontSize(11.5)
                      .fontWeight(this.zonePickerTarget === 'only' ? FontWeight.Bold : FontWeight.Normal)
                      .fontColor(this.zonePickerTarget === 'only' ? this.pal.accent : this.pal.dim)
                      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.zonePickerTarget === 'only'
                        ? this.pal.accentSoft
                        : (this.pal.isDark ? this.pal.surface3 : this.pal.surface))
                      .onClick(() => {
                        Haptics.tick();
                        this.zonePickerTarget = 'only';
                      })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Row({ space: 8 }) {
                    TextInput({
                      text: this.zoneCustomDraft,
                      placeholder: this.zonePickerTarget === 'blocked'
                        ? '输入自定义屏蔽分区（如 单机游戏）...'
                        : '输入自定义仅看分区（如 人文历史）...'
                    })
                      .id('home_filter_profile_custom_zone_input')
                      .layoutWeight(1)
                      .height(34)
                      .fontSize(Tokens.fsCaption)
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.pal.isDark ? this.pal.surface3 : this.pal.surface)
                      .fontColor(this.pal.fg)
                      .placeholderColor(this.pal.dim2)
                      .padding({ left: 12, right: 12 })
                      .onFocus(() => {
                        this.editInputFocused = true;
                        KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, true);
                      })
                      .onBlur(() => {
                        this.editInputFocused = false;
                        KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
                      })
                      .onChange((v: string) => {
                        this.zoneCustomDraft = v;
                      })
                      .onSubmit(() => {
                        this.addCustomDraftZone();
                      })

                    Text('添加')
                      .id('home_filter_profile_custom_zone_add_btn')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.pal.accentInk)
                      .padding({ left: 12, right: 12, top: 7.5, bottom: 7.5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.pal.accent)
                      .flexShrink(0)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .onClick(() => {
                        this.addCustomDraftZone();
                      })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  Flex({ wrap: FlexWrap.Wrap }) {
                    ForEach(COMMON_BILI_ZONES, (z: string) => {
                      Row({ space: 4 }) {
                        SymbolGlyph(this.hasDraftZone(z) ? $r('sys.symbol.checkmark') : $r('sys.symbol.plus'))
                          .fontSize(10.5)
                          .fontColor([this.hasDraftZone(z) ? this.pal.accent : this.pal.dim])
                        Text(z)
                          .fontSize(12)
                          .fontWeight(this.hasDraftZone(z) ? FontWeight.Medium : FontWeight.Normal)
                          .fontColor(this.hasDraftZone(z) ? this.pal.accent : this.pal.dim)
                      }
                      .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.hasDraftZone(z)
                        ? this.pal.accentSoft
                        : (this.pal.isDark ? this.pal.surface3 : this.pal.surface))
                      .margin({ right: 6, bottom: 6 })
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .onClick(() => {
                        this.toggleDraftZone(z);
                      })
                    }, (z: string) => z)
                  }
                  .width('100%')
                }
                .width('100%')
                .padding({ left: 14, right: 14, top: 10, bottom: 6 })
              }

              if (this.blockedZoneRows.length === 0 && this.onlyZoneRows.length === 0) {
                if (!this.zonePickerOpen) {
                  this.cardDivider()
                  Text('暂未配置屏蔽分区或仅看分区，可点右上角「选区配置」点选')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(this.pal.dim2)
                    .padding({ left: 14, right: 14, top: 10, bottom: 12 })
                    .width('100%')
                }
              } else {
                ForEach(this.filteredBlockedZoneRows(), (row: UnifiedRuleRowItem) => {
                  Column() {
                    this.cardDivider()
                    UnifiedRuleRowView({
                      text: row.text,
                      badgeLabel: '屏蔽分区',
                      inSheet: true,
                      showEdit: true,
                      isEditing: this.isEditingRuleRow('blocked_zone', row.text),
                      editBtnId: 'home_filter_profile_edit_blk_zone_' + row.text,
                      actionLabel: '移除',
                      removeBtnId: 'home_filter_profile_rm_blk_zone_' + row.text,
                      onEdit: () => {
                        this.beginEditRule('blocked_zone', row.text);
                      },
                      onRemove: () => {
                        this.removeDraftZone('blocked', row.text);
                      }
                    })
                  }
                  .width('100%')
                }, (row: UnifiedRuleRowItem) => row.stableKey)

                ForEach(this.filteredOnlyZoneRows(), (row: UnifiedRuleRowItem) => {
                  Column() {
                    this.cardDivider()
                    UnifiedRuleRowView({
                      text: row.text,
                      badgeLabel: '仅看分区',
                      inSheet: true,
                      showEdit: true,
                      isEditing: this.isEditingRuleRow('only_zone', row.text),
                      editBtnId: 'home_filter_profile_edit_only_zone_' + row.text,
                      actionLabel: '移除',
                      removeBtnId: 'home_filter_profile_rm_only_zone_' + row.text,
                      onEdit: () => {
                        this.beginEditRule('only_zone', row.text);
                      },
                      onRemove: () => {
                        this.removeDraftZone('only', row.text);
                      }
                    })
                  }
                  .width('100%')
                }, (row: UnifiedRuleRowItem) => row.stableKey)
              }
            }
            .id('home_filter_profile_zones_card')
            .width('100%')
            .borderRadius(Tokens.rLg)
            .backgroundColor(this.pal.surface2)
            .border({ width: 0.5, color: this.pal.line })
            .clip(true)

            // 6. 质量档位、精细数值阈值与严格模式卡片
            Column({ space: 8 }) {
              Row({ space: 8 }) {
                Text('质量档位与阈值')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.dim)
                  .layoutWeight(1)
                Text(homeFilterTierLabel(this.draftPresetTier))
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accent)
                Text(this.thresholdExpanded ? '收起阈值' : '精细阈值')
                  .id('home_filter_profile_thresholds_toggle_btn')
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accent)
                  .padding({ left: 9, right: 9, top: 3.5, bottom: 3.5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accentSoft)
                  .flexShrink(0)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    Haptics.tick();
                    this.thresholdExpanded = !this.thresholdExpanded;
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Row({ space: 6 }) {
                ForEach(HOME_FILTER_PROFILE_TIERS, (opt: HomeFilterProfileTierOption) => {
                  Text(opt.label)
                    .id('home_filter_profile_tier_' + opt.id)
                    .fontSize(12)
                    .fontWeight(this.draftPresetTier === opt.id ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(this.draftPresetTier === opt.id ? this.pal.accent : this.pal.dim)
                    .textAlign(TextAlign.Center)
                    .layoutWeight(1)
                    .padding({ top: 6, bottom: 6 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.draftPresetTier === opt.id
                      ? this.pal.accentSoft
                      : (this.pal.isDark ? this.pal.surface3 : this.pal.surface))
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      this.applyDraftTier(opt.id);
                    })
                }, (opt: HomeFilterProfileTierOption) => opt.id)
              }
              .width('100%')

              Text(formatHomeFilterProfileThresholdLine(this.buildDraftProfile()))
                .fontSize(11)
                .fontColor(this.pal.dim2)
                .width('100%')

              if (this.thresholdExpanded) {
                Column({ space: 8 }) {
                  Row()
                    .width('100%')
                    .height(0.5)
                    .backgroundColor(this.pal.line)

                  Text('最少播放数')
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.dim)
                    .width('100%')
                  Flex({ wrap: FlexWrap.Wrap }) {
                    ForEach(HOME_FILTER_MIN_VIEW_OPTIONS, (opt: HomeFilterThresholdOption) => {
                      Text(opt.label)
                        .id('home_filter_profile_min_views_' + String(opt.value))
                        .fontSize(11.5)
                        .fontWeight(this.draftMinViews === opt.value ? FontWeight.Bold : FontWeight.Normal)
                        .fontColor(this.draftMinViews === opt.value ? this.pal.accent : this.pal.dim)
                        .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.draftMinViews === opt.value
                          ? this.pal.accentSoft
                          : (this.pal.isDark ? this.pal.surface3 : this.pal.surface))
                        .margin({ right: 6, bottom: 6 })
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                        .onClick(() => {
                          this.applyDraftThreshold('minViews', opt.value);
                        })
                    }, (opt: HomeFilterThresholdOption) => String(opt.value))
                  }
                  .width('100%')

                  Text('赞率下限')
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.dim)
                    .width('100%')
                  Flex({ wrap: FlexWrap.Wrap }) {
                    ForEach(HOME_FILTER_LIKE_RATE_OPTIONS, (opt: HomeFilterThresholdOption) => {
                      Text(opt.label)
                        .id('home_filter_profile_like_rate_' + String(opt.value))
                        .fontSize(11.5)
                        .fontWeight(this.draftMinLikeRatePct === opt.value ? FontWeight.Bold : FontWeight.Normal)
                        .fontColor(this.draftMinLikeRatePct === opt.value ? this.pal.accent : this.pal.dim)
                        .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.draftMinLikeRatePct === opt.value
                          ? this.pal.accentSoft
                          : (this.pal.isDark ? this.pal.surface3 : this.pal.surface))
                        .margin({ right: 6, bottom: 6 })
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                        .onClick(() => {
                          this.applyDraftThreshold('minLikeRatePct', opt.value);
                        })
                    }, (opt: HomeFilterThresholdOption) => String(opt.value))
                  }
                  .width('100%')

                  Text('最短时长')
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.dim)
                    .width('100%')
                  Flex({ wrap: FlexWrap.Wrap }) {
                    ForEach(HOME_FILTER_MIN_DUR_OPTIONS, (opt: HomeFilterThresholdOption) => {
                      Text(opt.label)
                        .id('home_filter_profile_min_dur_' + String(opt.value))
                        .fontSize(11.5)
                        .fontWeight(this.draftMinDurationSec === opt.value ? FontWeight.Bold : FontWeight.Normal)
                        .fontColor(this.draftMinDurationSec === opt.value ? this.pal.accent : this.pal.dim)
                        .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.draftMinDurationSec === opt.value
                          ? this.pal.accentSoft
                          : (this.pal.isDark ? this.pal.surface3 : this.pal.surface))
                        .margin({ right: 6, bottom: 6 })
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                        .onClick(() => {
                          this.applyDraftThreshold('minDurationSec', opt.value);
                        })
                    }, (opt: HomeFilterThresholdOption) => String(opt.value))
                  }
                  .width('100%')

                  Text('最长时长')
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.dim)
                    .width('100%')
                  Flex({ wrap: FlexWrap.Wrap }) {
                    ForEach(HOME_FILTER_MAX_DUR_OPTIONS, (opt: HomeFilterThresholdOption) => {
                      Text(opt.label)
                        .id('home_filter_profile_max_dur_' + String(opt.value))
                        .fontSize(11.5)
                        .fontWeight(this.draftMaxDurationSec === opt.value ? FontWeight.Bold : FontWeight.Normal)
                        .fontColor(this.draftMaxDurationSec === opt.value ? this.pal.accent : this.pal.dim)
                        .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.draftMaxDurationSec === opt.value
                          ? this.pal.accentSoft
                          : (this.pal.isDark ? this.pal.surface3 : this.pal.surface))
                        .margin({ right: 6, bottom: 6 })
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                        .onClick(() => {
                          this.applyDraftThreshold('maxDurationSec', opt.value);
                        })
                    }, (opt: HomeFilterThresholdOption) => String(opt.value))
                  }
                  .width('100%')

                  Text('发布时间窗')
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.dim)
                    .width('100%')
                  Flex({ wrap: FlexWrap.Wrap }) {
                    ForEach(HOME_FILTER_PUB_AGE_OPTIONS, (opt: HomeFilterThresholdOption) => {
                      Text(opt.label)
                        .id('home_filter_profile_pub_age_' + String(opt.value))
                        .fontSize(11.5)
                        .fontWeight(this.draftMaxPubAgeDays === opt.value ? FontWeight.Bold : FontWeight.Normal)
                        .fontColor(this.draftMaxPubAgeDays === opt.value ? this.pal.accent : this.pal.dim)
                        .padding({ left: 9, right: 9, top: 4.5, bottom: 4.5 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(this.draftMaxPubAgeDays === opt.value
                          ? this.pal.accentSoft
                          : (this.pal.isDark ? this.pal.surface3 : this.pal.surface))
                        .margin({ right: 6, bottom: 6 })
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                        .onClick(() => {
                          this.applyDraftThreshold('maxPubAgeDays', opt.value);
                        })
                    }, (opt: HomeFilterThresholdOption) => String(opt.value))
                  }
                  .width('100%')
                }
                .id('home_filter_profile_thresholds_panel')
                .width('100%')
              }

              Row()
                .width('100%')
                .height(0.5)
                .backgroundColor(this.pal.line)

              Row({ space: 10 }) {
                Column({ space: 2 }) {
                  Text('严格模式')
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.pal.fg)
                  Text('缺少播放量/赞率/分区字段的卡片也按规则过滤')
                    .fontSize(11)
                    .fontColor(this.pal.dim2)
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                SettingsSwitch({
                  isOn: this.draftStrictMode,
                  onChanged: (v: boolean) => {
                    this.draftStrictMode = v;
                  }
                })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')
            .padding(12)
            .borderRadius(Tokens.rLg)
            .backgroundColor(this.pal.surface2)
            .border({ width: 0.5, color: this.pal.line })

            // 7. 另存副本与删除此方案（删除带二次点击防误触确认）
            Row({ space: 8 }) {
              Row({ space: 5 }) {
                SymbolGlyph($r('sys.symbol.plus_bookmark'))
                  .fontSize(13.5)
                  .fontColor([this.pal.dim])
                Text('另存副本')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.fg)
              }
              .id('home_filter_profile_edit_duplicate_btn')
              .layoutWeight(1)
              .justifyContent(FlexAlign.Center)
              .padding({ top: 10, bottom: 10 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(this.pal.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => {
                this.saveDraftAsCopy();
              })

              Row({ space: 5 }) {
                SymbolGlyph($r('sys.symbol.trash'))
                  .fontSize(13.5)
                  .fontColor([this.pal.err])
                Text(this.confirmDeleteId === this.editingId ? '再次点确认删除' : '删除此方案')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.err)
              }
              .id('home_filter_profile_edit_delete_btn')
              .layoutWeight(1)
              .justifyContent(FlexAlign.Center)
              .padding({ top: 10, bottom: 10 })
              .borderRadius(Tokens.rMd)
              .backgroundColor(this.pal.surface2)
              .border({
                width: this.confirmDeleteId === this.editingId ? 0.8 : 0,
                color: this.pal.err
              })
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
              .onClick(() => {
                if (this.editingId !== '') {
                  this.requestDeleteProfileById(this.editingId);
                }
              })
            }
            .width('100%')
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({
          maxHeight: resolveProfileSheetScrollMaxHeightVp(this.winHeightVp, 'edit', this.editInputFocused)
        })
        .align(Alignment.Top)
        .scrollBar(BarState.Auto)
        .edgeEffect(EdgeEffect.Spring)

        // 底部保存操作栏（键盘收起时提供完整双态按钮；键盘弹起时也可直接点顶栏「保存」）
        Row({ space: 10 }) {
          if (this.needsSaveAndEnableChoice()) {
            Text('仅保存')
              .id('home_filter_profile_edit_save_only_btn')
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.dim)
              .textAlign(TextAlign.Center)
              .padding({ left: 20, right: 20, top: 10, bottom: 10 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface2)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => {
                this.saveEditedProfile(false);
              })
          }

          Text(this.primarySaveButtonLabel())
            .id('home_filter_profile_edit_save_apply_btn')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.accentInk)
            .textAlign(TextAlign.Center)
            .layoutWeight(1)
            .padding({ top: 10, bottom: 10 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accent)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .onClick(() => {
              this.saveEditedProfile(this.needsSaveAndEnableChoice());
            })
        }
        .width('100%')
        .padding({ top: 2 })
      } else {
        // 方案列表视图（启用方案）
        Row({ space: 8 }) {
          Text(this.profiles.length > 0
            ? ('启用方案（' + String(this.profiles.length) + '）')
            : '启用方案')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          if (this.activeProfileId !== '') {
            Text('停用当前')
              .id('home_filter_profile_deactivate_btn')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.dim)
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.surface2)
              .flexShrink(0)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                this.deactivateCurrentProfile();
              })
          }

          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.plus'))
              .fontSize(11)
              .fontColor([this.pal.accent])
            Text('新建')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
          }
          .id('home_filter_profile_create_btn')
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accentSoft)
          .flexShrink(0)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.enterCreateMode();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.profiles.length === 0) {
          Column({ space: 10 }) {
            Text('暂未保存筛选方案，可先配置规则或直接新建方案后再编辑关键词、标签、UP 与分区。')
              .fontSize(Tokens.fsFoot)
              .fontColor(this.pal.dim2)
              .lineHeight(20)
              .width('100%')
            Text('新建筛选方案')
              .id('home_filter_profile_empty_create_btn')
              .fontSize(Tokens.fsBody)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.pal.accentInk)
              .textAlign(TextAlign.Center)
              .width('100%')
              .padding({ top: 10, bottom: 10 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accent)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => {
                this.enterCreateMode();
              })
          }
          .width('100%')
          .padding({ top: 8, bottom: 8 })
        } else {
          Text('点击方案卡片可一键启用；点右侧「编辑」可修改方案名称、关键词、标签、UP 与分区。')
            .fontSize(11.5)
            .fontColor(this.pal.dim2)
            .width('100%')

          Scroll() {
            Column({ space: 8 }) {
              ForEach(this.profiles, (p: HomeFilterProfile) => {
                Column({ space: 6 }) {
                  Row({ space: 8 }) {
                    Column({ space: 3 }) {
                      Row({ space: 6 }) {
                        Text(this.profileNameOf(p.id, p))
                          .fontSize(Tokens.fsBody)
                          .fontWeight(this.activeProfileId === p.id ? FontWeight.Bold : FontWeight.Medium)
                          .fontColor(this.activeProfileId === p.id ? this.pal.accent : this.pal.fg)
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .constraintSize({ minWidth: 0 })
                          .flexShrink(1)
                        if (this.activeProfileId === p.id) {
                          Text('已启用')
                            .fontSize(10)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.pal.accentInk)
                            .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                            .borderRadius(Tokens.rSm)
                            .backgroundColor(this.pal.accent)
                            .flexShrink(0)
                        }
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)

                      Text(this.profileStatsOf(p.id, p))
                        .fontSize(11.5)
                        .fontColor(this.pal.dim)
                        .width('100%')
                    }
                    .layoutWeight(1)
                    .constraintSize({ minWidth: 0 })
                    .alignItems(HorizontalAlign.Start)

                    Row({ space: 6 }) {
                      Row({ space: 3 }) {
                        SymbolGlyph($r('sys.symbol.square_and_pencil'))
                          .fontSize(12)
                          .fontColor([this.pal.accent])
                        Text('编辑')
                          .fontSize(12)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.pal.accent)
                      }
                      .id('home_filter_profile_edit_' + p.id)
                      .padding({ left: 9, right: 10, top: 6, bottom: 6 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.activeProfileId === p.id
                        ? (this.pal.isDark ? this.pal.surface3 : this.pal.surface)
                        : this.pal.accentSoft)
                      .flexShrink(0)
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        this.beginEditProfileById(p.id);
                      })

                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r('sys.symbol.plus_bookmark'))
                          .fontSize(13.5)
                          .fontColor([this.pal.dim])
                      }
                      .id('home_filter_profile_copy_' + p.id)
                      .accessibilityText('复制方案')
                      .width(30)
                      .height(30)
                      .borderRadius(15)
                      .backgroundColor(this.pal.isDark ? this.pal.surface3 : this.pal.surface)
                      .flexShrink(0)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        this.duplicateProfileById(p.id);
                      })

                      if (this.confirmDeleteId === p.id) {
                        Text('确认删')
                          .id('home_filter_profile_delete_' + p.id)
                          .accessibilityText('确认删除方案')
                          .fontSize(11)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(this.pal.err)
                          .padding({ left: 8, right: 8, top: 6, bottom: 6 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor(this.pal.isDark ? this.pal.surface3 : this.pal.surface)
                          .border({ width: 0.8, color: this.pal.err })
                          .flexShrink(0)
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                          .onClick(() => {
                            this.requestDeleteProfileById(p.id);
                          })
                      } else {
                        Stack({ alignContent: Alignment.Center }) {
                          SymbolGlyph($r('sys.symbol.trash'))
                            .fontSize(14)
                            .fontColor([this.pal.dim2])
                        }
                        .id('home_filter_profile_delete_' + p.id)
                        .accessibilityText('删除方案')
                        .width(30)
                        .height(30)
                        .borderRadius(15)
                        .backgroundColor(this.pal.isDark ? this.pal.surface3 : this.pal.surface)
                        .flexShrink(0)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          this.requestDeleteProfileById(p.id);
                        })
                      }
                    }
                    .flexShrink(0)
                    .alignItems(VerticalAlign.Center)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  if (this.profilePreviewOf(p.id, p) !== '') {
                    Text(this.profilePreviewOf(p.id, p))
                      .fontSize(11.5)
                      .fontColor(this.pal.dim2)
                      .lineHeight(16)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                  } else if (this.profileRuleTotalOf(p.id, p) === 0) {
                    Text('暂未配置关键词、仅看 UP 或分区规则，点右侧「编辑」添加')
                      .fontSize(11)
                      .fontColor(this.pal.dim2)
                      .width('100%')
                  }
                }
                .id('home_filter_profile_card_' + p.id)
                .width('100%')
                .padding({ left: 14, right: 12, top: 11, bottom: 11 })
                .borderRadius(Tokens.rLg)
                .backgroundColor(this.activeProfileId === p.id ? this.pal.accentSoft : this.pal.surface2)
                .border({
                  width: 0.5,
                  color: this.activeProfileId === p.id ? this.pal.accent : this.pal.line
                })
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
                .onClick(() => {
                  this.applyProfileById(p.id);
                })
              }, (p: HomeFilterProfile) => p.id)
            }
            .width('100%')
          }
          .width('100%')
          .constraintSize({
            maxHeight: resolveProfileSheetScrollMaxHeightVp(this.winHeightVp, 'pick')
          })
          .align(Alignment.Top)
          .scrollBar(BarState.Auto)
          .edgeEffect(EdgeEffect.Spring)
        }
      }

      Blank().height(this.editInputFocused ? 6 : Math.max(8, this.bottomInset))
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 6 })
  }
}
