import { Haptics } from '../../common/Haptics';
import { KeyboardShortcuts } from '../../common/KeyboardShortcuts';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { UnifiedUpKind } from './UpListHelpers';

/**
 * 屏蔽列表与黑名单列表统一行组件（供 SettingsBlacklistPage、LocalBlacklistSheet 与 SettingsHomeFilterPage 共同复用）：
 * - 视觉对齐「B 站账号黑名单」：左侧 34vp 圆形身份徽标 + 中间两行/多行排版（主昵称 + 次行 UID/拉黑时间 + 可选拉黑备注，
 *   彻底解决单行拼接 `(UID ...)` 被右侧操作按钮挤压截断的问题）+ 右侧语义化胶囊按钮（编辑备注 / 同步B站 / 解除 / 移出 / 清除）；
 * - 响应 `StorageKeys.THEME_PALETTE`（深浅色 / AMOLED 纯黑 / 强调色）与 `accountBlacklistTick` / `accountBlacklistSyncRev`，
 *   即使在稳定无下标 key 的 `ForEach` 中也能即时刷新「同步B站 <-> B站已拉黑」状态。
 */
@Component
export struct UnifiedUpRowView {
  @Prop kind: UnifiedUpKind = 'blocked';
  @Prop mid: number = 0;
  @Prop primaryText: string = '';
  @Prop secondaryText: string = '';
  @Prop extraMetaText: string = '';
  @Prop noteText: string = '';
  @Prop canOpenSpace: boolean = false;
  @Prop rowClickable: boolean = false;
  @Prop inSheet: boolean = false;
  @Prop loggedIn: boolean = false;
  @Prop showAccountSync: boolean = false;
  @Prop showEditNote: boolean = false;
  @Prop editNoteBtnId: string = '';
  @Prop showEditRule: boolean = false;
  @Prop isEditingRule: boolean = false;
  @Prop editRuleBtnId: string = '';
  @Prop actionLabel: string = '解除';
  @Prop accentAction: boolean = true;
  @Prop dangerAction: boolean = false;
  @Prop rowId: string = '';
  @Prop syncBtnId: string = '';
  @Prop removeBtnId: string = '';
  checkAccountBlocked: (mid: number) => boolean = (_mid: number) => false;
  onOpenSpace: () => void = () => {};
  onEditNote: () => void = () => {};
  onEditRule: () => void = () => {};
  onSyncAccount: () => void = () => {};
  onRemove: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accountBlacklistTick') accountBlacklistTick: number = 0;
  @StorageLink('accountBlacklistSyncRev') accountBlacklistSyncRev: number = 0;

  private iconSymbol(): Resource {
    if (this.kind === 'whitelist') {
      return $r('sys.symbol.person_badge_checkmark');
    }
    if (this.kind === 'only') {
      return $r('sys.symbol.person_badge_star');
    }
    if (this.kind === 'remark') {
      return $r('sys.symbol.square_and_pencil');
    }
    return $r('sys.symbol.person_badge_nosign');
  }

  private pillBg(): string {
    if (this.inSheet) {
      return this.pal.isDark ? this.pal.surface3 : this.pal.surface;
    }
    return this.pal.surface2;
  }

  private isAccountBlockedNow(): boolean {
    const _tickA: number = this.accountBlacklistTick;
    const _tickB: number = this.accountBlacklistSyncRev;
    if (_tickA < -1 || _tickB < -1 || this.mid <= 0) {
      return false;
    }
    return this.checkAccountBlocked(this.mid);
  }

  private combinedMetaText(): string {
    const a: string = this.secondaryText.trim();
    const b: string = this.extraMetaText.trim();
    if (a !== '' && b !== '') {
      return a + ' · ' + b;
    }
    return a !== '' ? a : b;
  }

  private isMainAreaInteractive(): boolean {
    return this.canOpenSpace || this.rowClickable;
  }

  private actionTextColor(): string {
    if (this.dangerAction) {
      return this.pal.err;
    }
    if (this.accentAction) {
      return this.pal.accent;
    }
    return this.pal.dim;
  }

  private actionBgColor(): string {
    if (this.dangerAction) {
      return this.pillBg();
    }
    if (this.accentAction) {
      return this.pal.accentSoft;
    }
    return this.pillBg();
  }

  build() {
    Row({ space: 10 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(this.iconSymbol())
          .fontSize(15)
          .maxFontScale(1.15)
          .fontColor([(this.kind === 'whitelist' || this.kind === 'remark') ? this.pal.accent : this.pal.dim])
      }
      .width(34)
      .height(34)
      .borderRadius(17)
      .backgroundColor(this.pillBg())
      .flexShrink(0)
      .onClick(() => {
        if (this.isMainAreaInteractive()) {
          this.onOpenSpace();
        }
      })

      Column({ space: 2.5 }) {
        Row({ space: 6 }) {
          Text(this.primaryText)
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ minWidth: 0 })
            .flexShrink(1)
          if (this.showAccountSync && this.loggedIn && this.isAccountBlockedNow()) {
            Text('B站已拉黑')
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.err)
              .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
              .borderRadius(Tokens.rSm)
              .backgroundColor(this.pillBg())
              .flexShrink(0)
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.combinedMetaText() !== '') {
          Text(this.combinedMetaText())
            .fontSize(11)
            .fontColor(this.pal.dim2)
            .lineHeight(15)
            .maxLines(this.extraMetaText !== '' ? 2 : 1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }

        if (this.noteText !== '') {
          Text('备注：' + this.noteText)
            .fontSize(11.5)
            .fontColor(this.pal.accent)
            .lineHeight(16)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .onClick(() => {
              if (this.showEditNote) {
                this.onEditNote();
              }
            })
        }
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .alignItems(HorizontalAlign.Start)
      .clickEffect(this.isMainAreaInteractive() ? { level: ClickEffectLevel.LIGHT, scale: 0.99 } : null)
      .onClick(() => {
        if (this.isMainAreaInteractive()) {
          this.onOpenSpace();
        }
      })

      Row({ space: 6 }) {
        if (this.showEditNote) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.square_and_pencil'))
              .fontSize(13.5)
              .fontColor([this.noteText !== '' ? this.pal.accent : this.pal.dim])
          }
          .id(this.editNoteBtnId)
          .accessibilityText(this.noteText !== '' ? '编辑拉黑备注' : '添加拉黑备注')
          .width(30)
          .height(30)
          .borderRadius(15)
          .backgroundColor(this.noteText !== '' ? this.pal.accentSoft : this.pillBg())
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            this.onEditNote();
          })
        }

        if (this.showAccountSync && this.mid > 0 && this.loggedIn && !this.isAccountBlockedNow()) {
          Text('同步B站')
            .id(this.syncBtnId !== '' ? this.syncBtnId : ('up_row_sync_' + String(this.mid)))
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.err)
            .padding({ left: 9, right: 9, top: 5, bottom: 5 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.pillBg())
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.onSyncAccount();
            })
        }

        if (this.showEditRule) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.square_and_pencil'))
              .fontSize(13.5)
              .fontColor([this.isEditingRule ? this.pal.accent : this.pal.dim])
          }
          .id(this.editRuleBtnId !== '' ? this.editRuleBtnId : ('up_row_edit_' + this.primaryText))
          .accessibilityText('编辑条目')
          .width(30)
          .height(30)
          .borderRadius(15)
          .backgroundColor(this.isEditingRule ? this.pal.accentSoft : this.pillBg())
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            this.onEditRule();
          })
        }

        Text(this.actionLabel)
          .id(this.removeBtnId !== '' ? this.removeBtnId : ('up_row_remove_' + this.primaryText))
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.actionTextColor())
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.actionBgColor())
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.onRemove();
          })
      }
      .flexShrink(0)
      .alignItems(VerticalAlign.Center)
    }
    .id(this.rowId)
    .width('100%')
    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    .backgroundColor(this.isEditingRule ? this.pal.accentSoft : Color.Transparent)
    .alignItems(VerticalAlign.Center)
  }
}

/**
 * 标题/动态/评论/弹幕/大肥鱼关键词、正则、用户名与分区规则统一列表行组件：
 * 替代杂乱的折行胶囊云，支持正则徽标与防误触显式移除按钮，视觉与 UP 黑白名单完全一致。
 */
@Component
export struct UnifiedRuleRowView {
  @Prop text: string = '';
  @Prop isRegex: boolean = false;
  @Prop badgeLabel: string = '';
  @Prop inSheet: boolean = false;
  @Prop showEdit: boolean = false;
  @Prop isEditing: boolean = false;
  @Prop editBtnId: string = '';
  @Prop actionLabel: string = '移除';
  @Prop removeBtnId: string = '';
  onEdit: () => void = () => {};
  onRemove: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  private pillBg(): string {
    if (this.inSheet) {
      return this.pal.isDark ? this.pal.surface3 : this.pal.surface;
    }
    return this.pal.surface2;
  }

  private resolvedBadge(): string {
    if (this.badgeLabel !== '') {
      return this.badgeLabel;
    }
    return this.isRegex ? '正则' : '';
  }

  build() {
    Row({ space: 10 }) {
      Row({ space: 6 }) {
        Text(this.text)
          .fontSize(Tokens.fsBody)
          .fontWeight(this.isEditing ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.isEditing ? this.pal.accent : this.pal.fg)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ minWidth: 0 })
          .flexShrink(1)
        if (this.resolvedBadge() !== '') {
          Text(this.resolvedBadge())
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
            .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
            .borderRadius(Tokens.rSm)
            .backgroundColor(this.pal.accentSoft)
            .flexShrink(0)
        }
      }
      .layoutWeight(1)
      .constraintSize({ minWidth: 0 })
      .alignItems(VerticalAlign.Center)
      .clickEffect(this.showEdit ? { level: ClickEffectLevel.LIGHT, scale: 0.99 } : null)
      .onClick(() => {
        if (this.showEdit) {
          this.onEdit();
        }
      })

      Row({ space: 6 }) {
        if (this.showEdit) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.square_and_pencil'))
              .fontSize(13.5)
              .fontColor([this.isEditing ? this.pal.accent : this.pal.dim])
          }
          .id(this.editBtnId !== '' ? this.editBtnId : ('rule_row_edit_' + this.text))
          .accessibilityText('编辑规则')
          .width(30)
          .height(30)
          .borderRadius(15)
          .backgroundColor(this.isEditing ? this.pal.accentSoft : this.pillBg())
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            this.onEdit();
          })
        }

        Text(this.actionLabel)
          .id(this.removeBtnId)
          .fontSize(Tokens.fsCaption)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.dim)
          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pillBg())
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.onRemove();
          })
      }
      .flexShrink(0)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    .backgroundColor(this.isEditing ? this.pal.accentSoft : Color.Transparent)
    .alignItems(VerticalAlign.Center)
  }
}

/** 统一轻量化内联搜索条（供长名单即时筛选昵称 / UID / 备注 / 关键词） */
@Component
export struct UnifiedListSearchBar {
  @Prop query: string = '';
  @Prop placeholder: string = '搜索昵称或 UID...';
  @Prop inputId: string = '';
  @Prop clearBtnId: string = '';
  onQueryChange: (v: string) => void = () => {};
  onClear: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  private readonly focusToken: string = KeyboardShortcuts.allocId('uplist_search');

  aboutToDisappear(): void {
    KeyboardShortcuts.setTextInputFocused(this.focusToken, false);
  }

  build() {
    Row({ space: 6 }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(13)
        .maxFontScale(1.15)
        .fontColor([this.pal.dim2])
        .flexShrink(0)

      TextInput({ text: this.query, placeholder: this.placeholder })
        .id(this.inputId)
        .layoutWeight(1)
        .height(34)
        .fontSize(Tokens.fsFoot)
        .placeholderFont({ size: Tokens.fsFoot })
        .fontColor(this.pal.fg)
        .placeholderColor(this.pal.dim2)
        .backgroundColor(Color.Transparent)
        .padding({ left: 2, right: 2, top: 0, bottom: 0 })
        .onFocus(() => {
          KeyboardShortcuts.setTextInputFocused(this.focusToken, true);
        })
        .onBlur(() => {
          KeyboardShortcuts.setTextInputFocused(this.focusToken, false);
        })
        .onChange((v: string) => {
          this.onQueryChange(v);
        })

      if (this.query !== '') {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(12)
            .fontColor([this.pal.dim2])
        }
        .id(this.clearBtnId)
        .accessibilityText('清空筛选')
        .width(24)
        .height(24)
        .borderRadius(12)
        .flexShrink(0)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .onClick(() => {
          Haptics.soft();
          this.onClear();
        })
      }
    }
    .width('100%')
    .height(36)
    .padding({ left: 12, right: 8 })
    .borderRadius(Tokens.rPill)
    .backgroundColor(this.pal.surface2)
    .alignItems(VerticalAlign.Center)
  }
}
