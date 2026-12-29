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
  cloneHomeFilterProfile,
  cloneHomeFilterProfiles,
  formatHomeFilterProfilePreview,
  formatHomeFilterProfileStatsLine,
  formatHomeFilterProfileThresholdLine,
  HOME_FILTER_PROFILE_NAME_MAX_LEN,
  HOME_FILTER_PROFILE_TIERS,
  homeFilterTierLabel,
  HomeFilterProfile,
  HomeFilterProfileTierOption,
  parseProfileQuickRuleInputs,
  ProfileRuleMutationResult,
  removeRuleItemFromProfileList,
  resolveProfileSheetScrollMaxHeightVp,
  summarizeHomeFilterProfile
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
  @Prop initialMode: string = 'pick'; // 'pick' | 'create'
  @Prop @Watch('onOpenSeqChanged') openSeq: number = 0;

  onCommitFilter: (next: HomeFilterConfig) => void = () => {};
  onClose: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.WIN_HEIGHT_VP) winHeightVp: number = 844;
  @StorageLink(StorageKeys.BOTTOM_INSET) bottomInset: number = 20;
  @StorageLink('settingsRev') @Watch('onStoreChanged') settingsRev: number = 0;

  @State private viewMode: string = 'pick'; // 'pick' | 'create' | 'edit'
  @State private profiles: HomeFilterProfile[] = [];
  @State private activeProfileId: string = '';
  @State private filterEnabled: boolean = false;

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
  @State private draftBlockedZones: string[] = [];
  @State private draftOnlyZones: string[] = [];

  @State private onlyKwRows: UnifiedRuleRowItem[] = [];
  @State private blockedKwRows: UnifiedRuleRowItem[] = [];
  @State private onlyUpRows: UnifiedUpRowItem[] = [];
  @State private blockedZoneRows: UnifiedRuleRowItem[] = [];
  @State private onlyZoneRows: UnifiedRuleRowItem[] = [];

  @State private editRuleDraft: string = '';
  @State private editInputFocused: boolean = false;
  @State private editSearchOpen: boolean = false;
  @State private editSearchQuery: string = '';
  @State private zonePickerOpen: boolean = false;
  @State private zonePickerTarget: string = 'blocked'; // 'blocked' | 'only'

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
    this.createNameDraft = '';
    this.editRuleDraft = '';
    this.editInputFocused = false;
    this.editSearchOpen = false;
    this.editSearchQuery = '';
    this.zonePickerOpen = false;
    this.zonePickerTarget = 'blocked';
    this.editingId = '';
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

  private deleteProfileById(id: string): void {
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

  private deactivateCurrentProfile(): void {
    const hf: HomeFilterConfig = HomeFilterEngine.cloneConfig(PrefsStore.settings().homeFilter);
    this.commitNext(HomeFilterEngine.deactivateProfile(hf));
    Haptics.soft();
    Toast.ok('已停用当前方案，保留现有筛选规则');
  }

  private enterCreateMode(): void {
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
    this.draftBlockedZones = clean.blockedZones.slice();
    this.draftOnlyZones = clean.onlyZones.slice();
    this.editRuleDraft = '';
    this.editInputFocused = false;
    this.editSearchOpen = false;
    this.editSearchQuery = '';
    this.zonePickerOpen = false;
    this.zonePickerTarget = 'blocked';
    this.rebuildDraftRows();
  }

  private rebuildDraftRows(): void {
    this.onlyKwRows = buildUnifiedRuleRows(this.draftOnlyKeywords, 'only_kw');
    this.blockedKwRows = buildUnifiedRuleRows(this.draftBlockedKeywords, 'blocked_kw');
    this.onlyUpRows = buildUnifiedOnlyUpRows(this.draftOnlyUps);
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
      blockedZones: this.draftBlockedZones.slice(),
      onlyZones: this.draftOnlyZones.slice()
    };
  }

  private draftTotalRuleCount(): number {
    return this.onlyKwRows.length +
      this.blockedKwRows.length +
      this.onlyUpRows.length +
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

  private addDraftRuleTo(target: string): void {
    const inputs: string[] = parseProfileQuickRuleInputs(this.editRuleDraft);
    if (inputs.length === 0) {
      Haptics.error();
      Toast.info('请先输入要添加的关键词或 UP');
      return;
    }
    let res: ProfileRuleMutationResult;
    if (target === 'only_kw') {
      res = addRuleItemsToProfileList(this.draftOnlyKeywords, inputs, false);
      this.draftOnlyKeywords = res.next;
    } else if (target === 'blocked_kw') {
      res = addRuleItemsToProfileList(this.draftBlockedKeywords, inputs, false);
      this.draftBlockedKeywords = res.next;
    } else {
      res = addRuleItemsToProfileList(this.draftOnlyUps, inputs, true);
      this.draftOnlyUps = res.next;
    }
    this.editRuleDraft = '';
    this.rebuildDraftRows();
    if (res.addedCount > 0) {
      Haptics.tick();
      if (res.duplicateCount > 0) {
        Toast.ok('已添加 ' + String(res.addedCount) + ' 项（跳过 ' + String(res.duplicateCount) + ' 项重复）');
      }
    } else {
      Toast.info('该条目已存在于对应列表中');
    }
  }

  private removeDraftOnlyKw(text: string): void {
    this.draftOnlyKeywords = removeRuleItemFromProfileList(this.draftOnlyKeywords, text, false);
    this.rebuildDraftRows();
    Haptics.soft();
  }

  private removeDraftBlockedKw(text: string): void {
    this.draftBlockedKeywords = removeRuleItemFromProfileList(this.draftBlockedKeywords, text, false);
    this.rebuildDraftRows();
    Haptics.soft();
  }

  private removeDraftOnlyUp(row: UnifiedUpRowItem): void {
    this.draftOnlyUps = removeRuleItemFromProfileList(this.draftOnlyUps, row.rawValue, true);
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
        this.draftBlockedZones = removeRuleItemFromProfileList(this.draftBlockedZones, z, false);
      } else {
        this.draftBlockedZones = addRuleItemsToProfileList(this.draftBlockedZones, [z], false).next;
      }
    } else {
      if (this.draftOnlyZones.indexOf(z) >= 0) {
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
      this.draftBlockedZones = removeRuleItemFromProfileList(this.draftBlockedZones, z, false);
    } else {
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
            Text('当前尚未添加关键词、仅看 UP 或分区，输入名称后点右上角「保存并编辑」即可配置')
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
              this.saveEditedProfile(this.needsSaveAndEnableChoice());
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.editSearchOpen) {
          UnifiedListSearchBar({
            query: this.editSearchQuery,
            placeholder: '搜索方案内的关键词、UP 或分区...',
            inputId: 'home_filter_profile_edit_search_input',
            onQueryChange: (v: string) => {
              this.editSearchQuery = v;
            },
            onClear: () => {
              this.editSearchQuery = '';
            }
          })
        }

        // 顶部常驻快捷输入与分组追加栏（置于滚动区上方，软键盘弹起时输入框与三枚按钮始终完整可见）
        Column({ space: 7 }) {
          TextInput({ text: this.editRuleDraft, placeholder: '输入关键词、/正则/ 或 UP 昵称/UID，再点下方列表添加' })
            .id('home_filter_profile_edit_rule_input')
            .width('100%')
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
        }
        .width('100%')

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
                      actionLabel: '移除',
                      removeBtnId: 'home_filter_profile_rm_only_kw_' + row.text,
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
                      actionLabel: '移除',
                      removeBtnId: 'home_filter_profile_rm_blk_kw_' + row.text,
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
                      canOpenSpace: false,
                      inSheet: true,
                      loggedIn: false,
                      showAccountSync: false,
                      actionLabel: '移除',
                      accentAction: false,
                      rowId: 'home_filter_profile_up_row_' + row.stableKey,
                      removeBtnId: 'home_filter_profile_rm_only_up_' + row.stableKey,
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
                      actionLabel: '移除',
                      removeBtnId: 'home_filter_profile_rm_blk_zone_' + row.text,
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
                      actionLabel: '移除',
                      removeBtnId: 'home_filter_profile_rm_only_zone_' + row.text,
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

            // 6. 质量档位与严格模式卡片
            Column({ space: 8 }) {
              Row() {
                Text('质量档位')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.dim)
                  .layoutWeight(1)
                Text(homeFilterTierLabel(this.draftPresetTier))
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accent)
              }
              .width('100%')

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

            // 7. 删除此方案
            Row({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.trash'))
                .fontSize(14)
                .fontColor([this.pal.err])
              Text('删除此方案')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.err)
            }
            .id('home_filter_profile_edit_delete_btn')
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: 10, bottom: 10 })
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.pal.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              if (this.editingId !== '') {
                this.deleteProfileById(this.editingId);
              }
            })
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
            Text('暂未保存筛选方案，可先配置规则或直接新建方案后再编辑关键词、UP 与分区。')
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
          Text('点击方案卡片可一键启用；点右侧「编辑」可修改方案名称、关键词、UP 与分区。')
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
                        this.deleteProfileById(p.id);
                      })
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
