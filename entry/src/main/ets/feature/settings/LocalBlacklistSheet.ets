import { Haptics } from '../../common/Haptics';
import { KeyboardShortcuts } from '../../common/KeyboardShortcuts';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { parseBlockedUpInput } from '../../core/filter/HomeFilterEngine';
import {
  appendQuickNoteTag,
  buildLocalBlacklistDisplayItems,
  DEFAULT_LOCAL_BLACKLIST_SORT,
  formatLocalBlacklistTime,
  formatLocalBlacklistTimeCompact,
  LOCAL_BLACKLIST_NOTE_MAX_LEN,
  LOCAL_BLACKLIST_QUICK_NOTES,
  LOCAL_BLACKLIST_SORT_OPTIONS,
  LocalBlacklistDisplayItem,
  LocalBlacklistSortMode,
  LocalBlacklistSortOption,
  localBlacklistSortSummary,
  normalizeLocalBlacklistSort,
  resolveBlockedUpDisplayTitle,
  resolveBlockedUpMetaLine,
  resolveBlockedUpPrimaryMeta,
  sanitizeBlockedUpNote
} from '../../core/filter/LocalBlacklistHelper';
import { AppSettings, BlockedUpEntry, PrefsStore } from '../../core/storage/PrefsStore';
import {
  formatListCountLabel,
  resolveListSheetMaxHeightVp,
  shouldShowListSearchToggle
} from './UpListHelpers';
import {
  UnifiedListSearchBar,
  UnifiedUpRowView
} from './UpListWidgets';

/**
 * 本地黑名单条目「编辑拉黑备注 / 手动添加」半模态内容组件：
 * - `mode === 'edit'`：展示 UP 昵称、完整 UID、精确拉黑时间，支持编辑/清空拉黑备注与常用原因一键点选，并可跳转 UP 空间；
 * - `mode === 'add'`：支持输入 UID（如 `123456` / `UID:123456`）或 UP 昵称及可选拉黑备注，写入时自动记录拉黑时间；
 * - 完整绑定响应式 `StorageKeys.THEME_PALETTE`，适配浅/深/纯黑与横屏/窄屏滚动安全区。
 */
@Component
export struct LocalBlacklistEditorSheet {
  @Prop mode: string = 'edit'; // 'edit' | 'add'
  @Prop targetMid: number = 0;
  @Prop targetName: string = '';
  @Prop targetBlockedAt: number = 0;
  @Prop targetNote: string = '';
  @Prop @Watch('syncDrafts') openSeq: number = 0;

  onSubmitAdd: (rawTarget: string, note: string) => void = () => {};
  onSubmitNote: (mid: number, name: string, note: string) => void = () => {};
  onOpenUpSpace: (mid: number, name: string) => void = () => {};
  onClose: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.HDS_ON) hdsOn: boolean = true;
  @StorageLink(StorageKeys.WIN_HEIGHT_VP) winHeightVp: number = 844;
  @StorageLink(StorageKeys.BOTTOM_INSET) bottomInset: number = 20;

  @State private targetDraft: string = '';
  @State private noteDraft: string = '';
  private readonly inputFocusToken: string = KeyboardShortcuts.allocId('local_bl_editor');

  aboutToAppear(): void {
    this.syncDrafts();
  }

  aboutToDisappear(): void {
    KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
  }

  private syncDrafts(): void {
    this.targetDraft = '';
    this.noteDraft = this.mode === 'edit' ? sanitizeBlockedUpNote(this.targetNote) : '';
  }

  private isAddMode(): boolean {
    return this.mode === 'add';
  }

  private displayTitle(): string {
    return resolveBlockedUpDisplayTitle(this.targetMid, this.targetName);
  }

  private submit(): void {
    if (this.isAddMode()) {
      const cleanTarget: string = this.targetDraft.trim();
      if (cleanTarget === '') {
        Haptics.error();
        Toast.info('请输入 UP 主的 UID 或昵称');
        return;
      }
      this.onSubmitAdd(cleanTarget, sanitizeBlockedUpNote(this.noteDraft));
      return;
    }
    this.onSubmitNote(this.targetMid, this.targetName, sanitizeBlockedUpNote(this.noteDraft));
  }

  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        Text(this.isAddMode() ? '添加本地黑名单' : '拉黑详情与备注')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (!this.isAddMode() && this.targetMid > 0) {
          Row({ space: 4 }) {
            Text('查看主页')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(12)
              .fontColor([this.pal.accent])
          }
          .id('blacklist_sheet_open_space_btn')
          .padding({ left: 10, right: 8, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accentSoft)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tap();
            this.onOpenUpSpace(this.targetMid, this.targetName);
          })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Scroll() {
        Column({ space: 10 }) {
          if (!this.isAddMode()) {
            Column({ space: 6 }) {
              Text(this.displayTitle())
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.fg)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')

              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.clock'))
                  .fontSize(12)
                  .fontColor([this.pal.dim2])
                Text('拉黑时间：' + formatLocalBlacklistTime(this.targetBlockedAt))
                  .fontSize(12)
                  .fontColor(this.pal.dim)
                  .layoutWeight(1)
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Text(this.targetMid > 0
                ? ('UID：' + String(this.targetMid) + ' · 本地无限屏蔽（仅在本地黑名单展示备注，不改全站昵称）')
                : '按昵称关键词匹配屏蔽 · 仅在本地黑名单展示备注')
                .fontSize(11)
                .fontColor(this.pal.dim2)
                .lineHeight(16)
                .width('100%')
            }
            .width('100%')
            .padding(11)
            .borderRadius(Tokens.rMd)
            .backgroundColor(this.pal.surface2)
          } else {
            Column({ space: 5 }) {
              Text('UP 主 UID 或昵称')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.dim)
                .width('100%')
              TextInput({ text: this.targetDraft, placeholder: '输入数字 UID（如 123456）或昵称...' })
                .id('blacklist_sheet_target_input')
                .width('100%')
                .height(40)
                .borderRadius(Tokens.rMd)
                .backgroundColor(this.pal.surface2)
                .fontColor(this.pal.fg)
                .placeholderColor(this.pal.dim2)
                .padding({ left: 12, right: 12 })
                .onFocus(() => {
                  KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, true);
                })
                .onBlur(() => {
                  KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
                })
                .onChange((v: string) => {
                  this.targetDraft = v;
                })
                .onSubmit(() => {
                  this.submit();
                })
            }
            .width('100%')
          }

          Column({ space: 5 }) {
            Row() {
              Text('拉黑备注（选填）')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.dim)
                .layoutWeight(1)
              Text(String(this.noteDraft.length) + '/' + String(LOCAL_BLACKLIST_NOTE_MAX_LEN))
                .fontSize(11)
                .fontColor(this.pal.dim2)
            }
            .width('100%')

            TextInput({ text: this.noteDraft, placeholder: '记录拉黑原因，如营销号、引战、搬运...' })
              .id('blacklist_sheet_note_input')
              .width('100%')
              .height(40)
              .maxLength(LOCAL_BLACKLIST_NOTE_MAX_LEN)
              .borderRadius(Tokens.rMd)
              .backgroundColor(this.pal.surface2)
              .fontColor(this.pal.fg)
              .placeholderColor(this.pal.dim2)
              .padding({ left: 12, right: 12 })
              .onFocus(() => {
                KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, true);
              })
              .onBlur(() => {
                KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
              })
              .onChange((v: string) => {
                this.noteDraft = v;
              })
              .onSubmit(() => {
                this.submit();
              })

            Text('快捷填充原因')
              .fontSize(11)
              .fontColor(this.pal.dim2)
              .width('100%')
              .padding({ top: 2 })

            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(LOCAL_BLACKLIST_QUICK_NOTES, (tag: string, idx: number) => {
                Text('+ ' + tag)
                  .id('blacklist_sheet_preset_' + String(idx))
                  .fontSize(11.5)
                  .fontColor(this.noteDraft.indexOf(tag) >= 0 ? this.pal.accent : this.pal.dim)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.noteDraft.indexOf(tag) >= 0 ? this.pal.accentSoft : this.pal.surface2)
                  .margin({ right: 6, bottom: 6 })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    Haptics.tick();
                    this.noteDraft = appendQuickNoteTag(this.noteDraft, tag);
                  })
              }, (tag: string) => tag)
            }
            .width('100%')
          }
          .width('100%')
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: Math.max(180, Math.round(this.winHeightVp * 0.52)) })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      Row({ space: 10 }) {
        if (!this.isAddMode() && this.noteDraft.trim() !== '') {
          Text('清空备注')
            .id('blacklist_sheet_clear_note_btn')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.dim)
            .textAlign(TextAlign.Center)
            .padding({ left: 16, right: 16, top: 10, bottom: 10 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.surface2)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .onClick(() => {
              Haptics.soft();
              this.noteDraft = '';
            })
        }

        Text(this.isAddMode() ? '加入本地黑名单' : '保存备注')
          .id('blacklist_sheet_save_btn')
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
            this.submit();
          })
      }
      .width('100%')

      Blank().height(Math.max(8, this.bottomInset))
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 6 })
  }
}

/**
 * 首页筛选「屏蔽 UP（UID 或昵称）」专用半模态管理视图：
 * - 与「黑白名单与 UP 备注」页共享同一份数据与排序偏好（最近拉黑 / 最早拉黑 / 按名称），显式展示拉黑时间与拉黑备注；
 * - 添加支持可选备注并自动写入拉黑时间；列表支持独立编辑备注与明确点击移除（彻底消除旧版误点胶囊即删除的问题）；
 * - 点击编辑备注在当前半模态内原位切至编辑态，彻底规避双层 bindSheet 冲突；右上角提供「完整管理 >」直达黑名单页。
 */
@Component
export struct BlockedUpsManageSheet {
  onChanged: () => void = () => {};
  onOpenFullPage: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.HDS_ON) hdsOn: boolean = true;
  @StorageLink(StorageKeys.WIN_HEIGHT_VP) winHeightVp: number = 844;
  @StorageLink(StorageKeys.BOTTOM_INSET) bottomInset: number = 20;
  @StorageLink(StorageKeys.FILTER_REV) @Watch('onFilterRev') filterRev: number = 0;

  @State private sortMode: LocalBlacklistSortMode = DEFAULT_LOCAL_BLACKLIST_SORT;
  @State private items: LocalBlacklistDisplayItem[] = [];
  @State private totalCount: number = 0;
  @State private searchOpen: boolean = false;
  @State private searchQuery: string = '';
  @State private targetDraft: string = '';
  @State private addNoteDraft: string = '';
  @State private editingItem: LocalBlacklistDisplayItem | null = null;
  @State private editNoteDraft: string = '';

  private readonly inputFocusToken: string = KeyboardShortcuts.allocId('filter_bl_sheet');

  aboutToAppear(): void {
    this.reload();
  }

  aboutToDisappear(): void {
    KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
  }

  private onFilterRev(): void {
    this.reload();
  }

  private reload(): void {
    const cfg: AppSettings = PrefsStore.settings();
    const legacyMids: number[] = PrefsStore.loadBlockedMids();
    this.sortMode = normalizeLocalBlacklistSort(cfg.localBlacklistSort);
    const allItems: LocalBlacklistDisplayItem[] = buildLocalBlacklistDisplayItems(
      cfg.homeFilter.blockedUps,
      legacyMids,
      this.sortMode,
      ''
    );
    this.totalCount = allItems.length;
    if (this.totalCount === 0) {
      this.searchOpen = false;
      this.searchQuery = '';
    }
    this.items = this.searchQuery.trim() === ''
      ? allItems
      : buildLocalBlacklistDisplayItems(
        cfg.homeFilter.blockedUps,
        legacyMids,
        this.sortMode,
        this.searchQuery
      );
  }

  private isFirstVisibleKey(key: string): boolean {
    return this.items.length > 0 && this.items[0].key === key;
  }

  @Builder
  sheetCardDivider() {
    Row()
      .width('100%')
      .height(0.5)
      .backgroundColor(this.pal.line)
      .margin({ left: 14 })
  }

  private setSortMode(mode: LocalBlacklistSortMode): void {
    const norm: LocalBlacklistSortMode = normalizeLocalBlacklistSort(mode);
    if (norm === this.sortMode) {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    cfg.localBlacklistSort = norm;
    PrefsStore.saveSettings(cfg);
    this.sortMode = norm;
    this.reload();
    this.onChanged();
    Haptics.tick();
  }

  private addEntry(): void {
    const val: string = this.targetDraft.trim();
    if (val === '') {
      return;
    }
    const parsed: BlockedUpEntry | null = parseBlockedUpInput(val);
    if (parsed === null) {
      Toast.info('请输入有效的 UP 主 UID 或昵称');
      return;
    }
    PrefsStore.addLocalBlockedUp(parsed.mid, parsed.name, sanitizeBlockedUpNote(this.addNoteDraft), Date.now());
    this.targetDraft = '';
    this.addNoteDraft = '';
    this.reload();
    this.onChanged();
    Haptics.tick();
    Toast.ok('已加入本地黑名单');
  }

  private removeEntry(item: LocalBlacklistDisplayItem): void {
    PrefsStore.removeLocalBlockedUpEntry(item.mid, item.name);
    this.reload();
    this.onChanged();
    Haptics.soft();
    Toast.ok('已解除对该 UP 主的屏蔽');
  }

  private findItemByKey(key: string): LocalBlacklistDisplayItem | null {
    const list: LocalBlacklistDisplayItem[] = this.items;
    for (let i = 0; i < list.length; i++) {
      if (list[i].key === key) {
        return list[i];
      }
    }
    return null;
  }

  private itemTitleOf(key: string, fallback: LocalBlacklistDisplayItem): string {
    const cur: LocalBlacklistDisplayItem = this.findItemByKey(key) ?? fallback;
    return resolveBlockedUpDisplayTitle(cur.mid, cur.name);
  }

  private itemPrimaryMetaOf(key: string, fallback: LocalBlacklistDisplayItem): string {
    const cur: LocalBlacklistDisplayItem = this.findItemByKey(key) ?? fallback;
    return resolveBlockedUpPrimaryMeta(cur.mid, cur.name);
  }

  private itemTimeMetaOf(key: string, fallback: LocalBlacklistDisplayItem): string {
    const cur: LocalBlacklistDisplayItem = this.findItemByKey(key) ?? fallback;
    return formatLocalBlacklistTimeCompact(cur.blockedAt);
  }

  private itemNoteOf(key: string, fallback: LocalBlacklistDisplayItem): string {
    const cur: LocalBlacklistDisplayItem = this.findItemByKey(key) ?? fallback;
    return cur.note;
  }

  private beginEditNoteByKey(key: string, fallback: LocalBlacklistDisplayItem): void {
    const cur: LocalBlacklistDisplayItem = this.findItemByKey(key) ?? fallback;
    this.beginEditNote(cur);
  }

  private removeEntryByKey(key: string, fallback: LocalBlacklistDisplayItem): void {
    const cur: LocalBlacklistDisplayItem = this.findItemByKey(key) ?? fallback;
    this.removeEntry(cur);
  }

  private beginEditNote(item: LocalBlacklistDisplayItem): void {
    this.editingItem = item;
    this.editNoteDraft = item.note;
    Haptics.tap();
  }

  private saveEditNote(): void {
    const target: LocalBlacklistDisplayItem | null = this.editingItem;
    if (target === null) {
      return;
    }
    PrefsStore.updateLocalBlockedUpNote(target.mid, target.name, sanitizeBlockedUpNote(this.editNoteDraft));
    this.editingItem = null;
    this.editNoteDraft = '';
    this.reload();
    this.onChanged();
    Haptics.success();
    Toast.ok('已保存拉黑备注');
  }

  build() {
    Column({ space: 10 }) {
      if (this.editingItem !== null) {
        // 原位编辑拉黑备注视图（避免嵌套第二层 bindSheet）
        Row({ space: 8 }) {
          Text('编辑拉黑备注')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .layoutWeight(1)
          Text('返回列表')
            .id('filter_blocked_ups_edit_cancel_btn')
            .fontSize(Tokens.fsCaption)
            .fontColor(this.pal.dim)
            .padding({ left: 10, right: 10, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.surface2)
            .onClick(() => {
              Haptics.soft();
              this.editingItem = null;
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Column({ space: 4 }) {
          Text(resolveBlockedUpDisplayTitle(this.editingItem.mid, this.editingItem.name))
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
          Text(resolveBlockedUpMetaLine(this.editingItem.mid, this.editingItem.name, this.editingItem.blockedAt))
            .fontSize(11.5)
            .fontColor(this.pal.dim2)
            .width('100%')
        }
        .width('100%')
        .padding(11)
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.pal.surface2)

        TextInput({ text: this.editNoteDraft, placeholder: '记录拉黑原因（留空即清空备注）...' })
          .id('filter_blocked_ups_edit_note_input')
          .width('100%')
          .height(42)
          .maxLength(LOCAL_BLACKLIST_NOTE_MAX_LEN)
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.pal.surface2)
          .fontColor(this.pal.fg)
          .placeholderColor(this.pal.dim2)
          .padding({ left: 12, right: 12 })
          .onFocus(() => {
            KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, true);
          })
          .onBlur(() => {
            KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
          })
          .onChange((v: string) => {
            this.editNoteDraft = v;
          })
          .onSubmit(() => {
            this.saveEditNote();
          })

        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(LOCAL_BLACKLIST_QUICK_NOTES, (tag: string) => {
            Text('+ ' + tag)
              .fontSize(11.5)
              .fontColor(this.editNoteDraft.indexOf(tag) >= 0 ? this.pal.accent : this.pal.dim)
              .padding({ left: 9, right: 9, top: 5, bottom: 5 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.editNoteDraft.indexOf(tag) >= 0 ? this.pal.accentSoft : this.pal.surface2)
              .margin({ right: 6, bottom: 6 })
              .onClick(() => {
                Haptics.tick();
                this.editNoteDraft = appendQuickNoteTag(this.editNoteDraft, tag);
              })
          }, (tag: string) => tag)
        }
        .width('100%')

        Text('保存备注')
          .id('filter_blocked_ups_edit_save_btn')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.accentInk)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: 11, bottom: 11 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accent)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
          .onClick(() => {
            this.saveEditNote();
          })
      } else {
        // 主列表与快速添加视图
        Row({ space: 8 }) {
          Text('屏蔽 UP（' + formatListCountLabel(this.items.length, this.totalCount, '人', this.searchQuery) + '）')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)

          if (shouldShowListSearchToggle(this.totalCount, this.searchOpen)) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(13)
                .fontColor([this.searchOpen ? this.pal.accent : this.pal.dim])
            }
            .id('filter_blocked_ups_search_toggle')
            .accessibilityText('搜索已屏蔽 UP')
            .width(30)
            .height(30)
            .borderRadius(15)
            .backgroundColor(this.searchOpen ? this.pal.accentSoft : this.pal.surface2)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => {
              Haptics.tick();
              this.searchOpen = !this.searchOpen;
              if (!this.searchOpen && this.searchQuery !== '') {
                this.searchQuery = '';
                this.reload();
              }
            })
          }

          Row({ space: 3 }) {
            Text('完整管理')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(12)
              .fontColor([this.pal.accent])
          }
          .id('filter_blocked_ups_manage_btn')
          .padding({ left: 10, right: 8, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accentSoft)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tap();
            this.onOpenFullPage();
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.searchOpen) {
          UnifiedListSearchBar({
            query: this.searchQuery,
            placeholder: '搜索 UP 昵称、UID 或拉黑备注...',
            inputId: 'filter_blocked_ups_search_input',
            onQueryChange: (v: string) => {
              this.searchQuery = v;
              this.reload();
            },
            onClear: () => {
              this.searchQuery = '';
              this.reload();
            }
          })
        }

        Row({ space: 8 }) {
          TextInput({ text: this.targetDraft, placeholder: '输入 UID 或昵称...' })
            .id('filter_blocked_ups_target_input')
            .layoutWeight(1)
            .height(38)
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
              this.targetDraft = v;
            })
            .onSubmit(() => {
              this.addEntry();
            })

          Text('添加')
            .id('filter_blocked_ups_add_btn')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.accentInk)
            .padding({ left: 16, right: 16, top: 9, bottom: 9 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pal.accent)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.addEntry();
            })
        }
        .width('100%')

        TextInput({ text: this.addNoteDraft, placeholder: '拉黑备注（选填，如营销号、引战）...' })
          .id('filter_blocked_ups_note_input')
          .width('100%')
          .height(36)
          .maxLength(LOCAL_BLACKLIST_NOTE_MAX_LEN)
          .fontSize(Tokens.fsFoot)
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.pal.surface2)
          .fontColor(this.pal.fg)
          .placeholderColor(this.pal.dim2)
          .padding({ left: 12, right: 12 })
          .onFocus(() => {
            KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, true);
          })
          .onBlur(() => {
            KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
          })
          .onChange((v: string) => {
            this.addNoteDraft = v;
          })
          .onSubmit(() => {
            this.addEntry();
          })

        // 排序切换栏与规则说明
        Column({ space: 4 }) {
          Row({ space: 6 }) {
            Text('排序')
              .fontSize(11.5)
              .fontColor(this.pal.dim2)
              .flexShrink(0)
            ForEach(LOCAL_BLACKLIST_SORT_OPTIONS, (opt: LocalBlacklistSortOption) => {
              Text(opt.label)
                .id('filter_blocked_ups_sort_' + opt.id)
                .fontSize(11.5)
                .fontWeight(this.sortMode === opt.id ? FontWeight.Medium : FontWeight.Normal)
                .fontColor(this.sortMode === opt.id ? this.pal.accent : this.pal.dim)
                .padding({ left: 10, right: 10, top: 4.5, bottom: 4.5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.sortMode === opt.id ? this.pal.accentSoft : this.pal.surface2)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.setSortMode(opt.id);
                })
            }, (opt: LocalBlacklistSortOption) => opt.id)
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          Text(localBlacklistSortSummary(this.sortMode))
            .fontSize(11)
            .fontColor(this.pal.dim2)
            .width('100%')
        }
        .width('100%')

        // 统一圆角卡片容器（与「黑白名单与 UP 备注」保持一致的 34vp 圆形徽标、分隔线与操作按钮节奏）
        Column() {
          if (this.totalCount === 0) {
            Text('暂无已屏蔽的 UP 主，可在上方输入 UID / 昵称添加，或在卡片、评论与空间一键屏蔽')
              .fontSize(Tokens.fsCaption)
              .fontColor(this.pal.dim2)
              .lineHeight(18)
              .padding(14)
              .width('100%')
          } else if (this.items.length === 0) {
            Text('未找到匹配「' + this.searchQuery.trim() + '」的屏蔽 UP')
              .fontSize(Tokens.fsCaption)
              .fontColor(this.pal.dim2)
              .padding(14)
              .width('100%')
          } else {
            Scroll() {
              Column() {
                ForEach(this.items, (item: LocalBlacklistDisplayItem) => {
                  Column() {
                    if (!this.isFirstVisibleKey(item.key)) {
                      this.sheetCardDivider()
                    }
                    UnifiedUpRowView({
                      kind: 'blocked',
                      mid: item.mid,
                      primaryText: this.itemTitleOf(item.key, item),
                      secondaryText: this.itemPrimaryMetaOf(item.key, item),
                      extraMetaText: this.itemTimeMetaOf(item.key, item),
                      noteText: this.itemNoteOf(item.key, item),
                      canOpenSpace: false,
                      rowClickable: true,
                      inSheet: true,
                      loggedIn: false,
                      showAccountSync: false,
                      showEditNote: true,
                      editNoteBtnId: 'filter_blocked_ups_note_' + item.key,
                      actionLabel: '解除',
                      accentAction: true,
                      rowId: 'filter_blocked_ups_row_' + item.key,
                      removeBtnId: 'filter_blocked_ups_remove_' + item.key,
                      onOpenSpace: () => {
                        this.beginEditNoteByKey(item.key, item);
                      },
                      onEditNote: () => {
                        this.beginEditNoteByKey(item.key, item);
                      },
                      onRemove: () => {
                        this.removeEntryByKey(item.key, item);
                      }
                    })
                  }
                  .width('100%')
                }, (item: LocalBlacklistDisplayItem) => item.key)
              }
              .width('100%')
            }
            .width('100%')
            .constraintSize({
              maxHeight: resolveListSheetMaxHeightVp(this.winHeightVp, false, this.searchOpen)
            })
            .align(Alignment.Top)
            .scrollBar(BarState.Auto)
            .edgeEffect(EdgeEffect.Spring)
          }
        }
        .id('filter_blocked_ups_unified_card')
        .width('100%')
        .borderRadius(Tokens.rLg)
        .backgroundColor(this.pal.surface2)
        .border({ width: 0.5, color: this.pal.line })
        .clip(true)
      }

      Blank().height(Math.max(10, this.bottomInset))
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 8 })
  }
}
