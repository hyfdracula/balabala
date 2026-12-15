import { Haptics } from '../../common/Haptics';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';

/**
 * 搜索历史单条管理半模态内容组件：
 * - 默认态展示单条操作菜单：填入搜索框、修改这条历史、复制关键词、批量编辑历史、删除这条历史；
 * - 点击「修改这条历史」在同半模态内原位切至编辑表单（避免双层 bindSheet 冲突），支持回车直接保存；
 * - 完整适配深浅色 / 纯黑 OLED / 8 套主题强调色 / 宽屏居中底栏宽度。
 */
@Component
export struct SearchHistorySheetContent {
  @Prop @Watch('onTargetKeywordChanged') targetKeyword: string = '';
  @Prop isPageEditMode: boolean = false;
  @Prop historyCount: number = 0;
  @Prop bottomInset: number = 20;

  onFillSearch: (kw: string) => void = () => {};
  onSaveRename: (oldKw: string, newKw: string) => void = () => {};
  onCopyKeyword: (kw: string) => void = () => {};
  onEnterBatchEdit: () => void = () => {};
  onDeleteSingle: (kw: string) => void = () => {};
  onClose: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private inRenameMode: boolean = false;
  @State private draft: string = '';
  private renameFocusTimer: number = -1;

  aboutToAppear(): void {
    this.inRenameMode = false;
    this.draft = this.targetKeyword;
  }

  aboutToDisappear(): void {
    this.clearRenameFocusTimer();
  }

  private onTargetKeywordChanged(): void {
    this.clearRenameFocusTimer();
    this.inRenameMode = false;
    this.draft = this.targetKeyword;
  }

  private clearRenameFocusTimer(): void {
    if (this.renameFocusTimer >= 0) {
      clearTimeout(this.renameFocusTimer);
      this.renameFocusTimer = -1;
    }
  }

  private enterRenameMode(): void {
    this.draft = this.targetKeyword;
    this.inRenameMode = true;
    this.clearRenameFocusTimer();
    this.renameFocusTimer = setTimeout(() => {
      this.renameFocusTimer = -1;
      try {
        this.getUIContext().getFocusController().requestFocus('search_history_rename_input');
      } catch (_e) {
      }
    }, 90);
  }

  private submitRename(): void {
    const clean: string = this.draft.trim();
    if (clean === '') {
      Haptics.error();
      Toast.info('关键词不能为空，如需移除请点击删除');
      return;
    }
    this.onSaveRename(this.targetKeyword, clean);
  }

  @Builder
  actionMenuRow(rowId: string, sym: Resource, label: string, ink: string, action: () => void) {
    Row({ space: 12 }) {
      SymbolGlyph(sym)
        .fontSize(17)
        .maxFontScale(1.15)
        .fontColor([ink])
      Text(label)
        .fontSize(Tokens.fsBody)
        .fontWeight(FontWeight.Medium)
        .fontColor(ink)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .id(rowId)
    .width('100%')
    .padding({ left: 14, right: 14, top: 13, bottom: 13 })
    .borderRadius(Tokens.rMd)
    .backgroundColor(this.themeDark ? Tokens.surface2 : Tokens.surface2)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .onClick(() => {
      Haptics.tap();
      action();
    })
  }

  build() {
    Column({ space: 10 }) {
      if (!this.inRenameMode) {
        Row({ space: 10 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.clock'))
              .fontSize(17)
              .fontColor([this.accentRev >= 0 ? Tokens.accent : Tokens.accent])
          }
          .width(36)
          .height(36)
          .borderRadius(18)
          .backgroundColor(this.accentRev >= 0 ? Tokens.accentSoft : Tokens.accentSoft)
          .flexShrink(0)

          Column({ space: 2 }) {
            Text('搜索历史')
              .fontSize(Tokens.fsCaption)
              .fontColor(this.themeDark ? Tokens.dim2 : Tokens.dim2)
              .maxLines(1)
            Text(this.targetKeyword)
              .fontSize(Tokens.fsSub)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.themeDark ? Tokens.fg : Tokens.fg)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .padding({ left: 4, right: 4, top: 2, bottom: 4 })

        Column({ space: 8 }) {
          this.actionMenuRow(
            'search_history_sheet_fill_btn',
            $r('sys.symbol.arrow_up_left'),
            '填入搜索框',
            this.themeDark ? Tokens.fg : Tokens.fg,
            () => {
              this.onFillSearch(this.targetKeyword);
            }
          )

          this.actionMenuRow(
            'search_history_sheet_rename_btn',
            $r('sys.symbol.square_and_pencil'),
            '修改这条历史',
            this.themeDark ? Tokens.fg : Tokens.fg,
            () => {
              this.enterRenameMode();
            }
          )

          this.actionMenuRow(
            'search_history_sheet_copy_btn',
            $r('sys.symbol.doc_plaintext'),
            '复制关键词',
            this.themeDark ? Tokens.fg : Tokens.fg,
            () => {
              this.onCopyKeyword(this.targetKeyword);
            }
          )

          if (!this.isPageEditMode && this.historyCount > 1) {
            this.actionMenuRow(
              'search_history_sheet_batch_btn',
              $r('sys.symbol.list_bullet'),
              '进入批量编辑',
              this.themeDark ? Tokens.fg : Tokens.fg,
              () => {
                this.onEnterBatchEdit();
              }
            )
          }

          this.actionMenuRow(
            'search_history_sheet_delete_btn',
            $r('sys.symbol.trash'),
            '删除这条历史',
            this.themeDark ? Tokens.err : Tokens.err,
            () => {
              this.onDeleteSingle(this.targetKeyword);
            }
          )
        }
        .width('100%')

        Text('取消')
          .id('search_history_sheet_cancel_btn')
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.themeDark ? Tokens.dim : Tokens.dim)
          .textAlign(TextAlign.Center)
          .width('100%')
          .padding({ top: 12, bottom: 12 })
          .margin({ top: 2 })
          .borderRadius(Tokens.rMd)
          .backgroundColor(this.themeDark ? Tokens.surface3 : Tokens.surface3)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
          .onClick(() => {
            Haptics.soft();
            this.onClose();
          })
      } else {
        Row({ space: 8 }) {
          Text('修改搜索历史')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.themeDark ? Tokens.fg : Tokens.fg)
            .layoutWeight(1)

          Row({ space: 4 }) {
            Text('返回')
              .id('search_history_rename_back_btn')
              .fontSize(Tokens.fsFoot)
              .fontColor(this.themeDark ? Tokens.dim : Tokens.dim)
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.soft();
                this.clearRenameFocusTimer();
                this.inRenameMode = false;
              })

            Row()
              .width(0.5)
              .height(10)
              .backgroundColor(this.themeDark ? Tokens.line : Tokens.line)

            Text('取消')
              .id('search_history_rename_cancel_btn')
              .fontSize(Tokens.fsFoot)
              .fontColor(this.themeDark ? Tokens.dim2 : Tokens.dim2)
              .padding({ left: 8, right: 4, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.soft();
                this.clearRenameFocusTimer();
                this.onClose();
              })
          }
          .alignItems(VerticalAlign.Center)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Text('原关键词：' + this.targetKeyword)
          .fontSize(Tokens.fsCaption)
          .fontColor(this.themeDark ? Tokens.dim2 : Tokens.dim2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')

        // 将「保存」与输入框同排并置，确保 SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE 抬起输入法时保存按钮始终位于键盘上方不被遮挡
        Row({ space: 8 }) {
          Row({ space: 6 }) {
            TextInput({ text: this.draft, placeholder: '输入修改后的搜索关键词...' })
              .id('search_history_rename_input')
              .layoutWeight(1)
              .height(42)
              .padding({ left: 2, right: 2, top: 0, bottom: 0 })
              .fontSize(Tokens.fsBody)
              .placeholderFont({ size: Tokens.fsBody })
              .fontColor(this.themeDark ? Tokens.fg : Tokens.fg)
              .placeholderColor(this.themeDark ? Tokens.dim2 : Tokens.dim2)
              .backgroundColor(Color.Transparent)
              .enterKeyType(EnterKeyType.Done)
              .onChange((v: string) => {
                this.draft = v;
              })
              .onSubmit(() => {
                this.submitRename();
              })

            if (this.draft !== '') {
              SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
                .id('search_history_rename_clear_btn')
                .fontSize(16)
                .fontColor([this.themeDark ? Tokens.dim2 : Tokens.dim2])
                .accessibilityText('清空输入')
                .onClick(() => {
                  Haptics.tap();
                  this.draft = '';
                })
            }
          }
          .layoutWeight(1)
          .height(44)
          .padding({ left: 14, right: 10 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.themeDark ? Tokens.surface2 : Tokens.surface2)
          .alignItems(VerticalAlign.Center)

          Text('保存')
            .id('search_history_rename_save_btn')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.accentInk)
            .maxLines(1)
            .height(44)
            .padding({ left: 18, right: 18 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.accentRev >= 0 ? Tokens.accent : Tokens.accent)
            .textAlign(TextAlign.Center)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
            .onClick(() => {
              this.submitRename();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
    }
    .id('search_history_sheet_root')
    .width('100%')
    .padding({
      left: 16,
      right: 16,
      top: 8,
      bottom: Math.max(20, this.bottomInset + 12)
    })
  }
}
