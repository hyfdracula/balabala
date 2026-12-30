import {
  COMMENT_SEND_IMMERSIVE_DEFAULT,
  CommentComposerFieldSpec,
  resolveCommentComposerFieldSpec,
  resolveCommentSendGlassActive
} from './CommentSendGlassPolicy';
import { Haptics } from './Haptics';
import { GLASS_COMMENT_ON_DEFAULT, GLASS_STRENGTH_DEFAULT } from './Mat';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { ThemePalette, Tokens } from './Tokens';
import {
  hasMainCommentPendingDraft,
  resolveMainCommentTriggerText
} from '../core/comment/MainCommentInputPolicy';

/**
 * 全站主评论区底部常驻发评触发栏（覆盖视频播放页、动态详情与专栏详情）：
 * - 位于父级 `Column` 底部且严格在 `List.layoutWeight(1)` 之外，彻底杜绝悬浮圆钮遮挡评论正文与楼中楼摘要文字；
 * - 触发胶囊与表情/图片快捷圆钮复用既有评论编辑半模态，零重复输入状态与键盘适配开销；
 * - 完整适配浅色、深色、AMOLED 纯黑、圆角卡片式 / 官方接续式、紧凑分栏与「评论区发送按钮沉浸光感」。
 */
@Component
export struct CommentBottomTriggerBar {
  @Prop barId: string = 'comment_bottom_trigger_btn';
  @Prop emoteBtnId: string = 'comment_bottom_emote_btn';
  @Prop picBtnId: string = 'comment_bottom_pic_btn';
  @Prop draftText: string = '';
  @Prop picCount: number = 0;
  @Prop bottomInset: number = 0;
  @Prop compact: boolean = false;
  @Prop compactSplit: boolean = false;
  @Prop maxContentWidth: number = 0;
  @Prop showEmoteBtn: boolean = true;
  @Prop showPicBtn: boolean = true;

  onOpenCompose: () => void = () => {};
  onOpenEmote: () => void = () => {};
  onOpenPic: () => void = () => {};

  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink(StorageKeys.ACCENT_REV) accentRev: number = 0;
  @StorageLink(StorageKeys.HDS_ON) hdsOn: boolean = true;
  @StorageLink(StorageKeys.MATERIAL_QUALITY) materialQuality: string = 'exquisite';
  @StorageLink(StorageKeys.DOCK_GLASS_STRENGTH) glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.GLASS_COMMENT_ON) glassCommentOn: boolean = GLASS_COMMENT_ON_DEFAULT;
  @StorageLink(StorageKeys.COMMENT_SEND_IMMERSIVE) commentSendImmersive: boolean = COMMENT_SEND_IMMERSIVE_DEFAULT;

  private barBg(): ResourceColor {
    if (this.themeDark && this.pal.pureBlackDark) {
      return this.pal.bg;
    }
    return this.pal.surface;
  }

  private fieldSpec(): CommentComposerFieldSpec {
    const active: boolean = resolveCommentSendGlassActive(
      this.hdsOn,
      this.materialQuality,
      this.glassCommentOn,
      this.commentSendImmersive
    );
    return resolveCommentComposerFieldSpec(active, this.themeDark, this.glassStrength, this.pal.surface2);
  }

  private fieldBorder(): BorderOptions {
    const spec: CommentComposerFieldSpec = this.fieldSpec();
    return { width: spec.borderWidth, color: spec.borderColor };
  }

  private hasDraft(): boolean {
    return hasMainCommentPendingDraft(this.draftText, this.picCount);
  }

  private triggerText(): string {
    return resolveMainCommentTriggerText(this.draftText, this.picCount);
  }

  private padH(): number {
    return this.compactSplit ? 10 : Tokens.pagePad;
  }

  private pillHeight(): number {
    return this.compact ? 34 : 38;
  }

  private iconBtnSize(): number {
    return this.compact ? 32 : 34;
  }

  private safeBottomPad(): number {
    const safeInset: number = Number.isFinite(this.bottomInset) && this.bottomInset > 0
      ? Math.round(this.bottomInset)
      : 0;
    return Math.max(this.compact ? 8 : 10, safeInset + (this.compact ? 2 : 4));
  }

  build() {
    Column() {
      Row({ space: this.compactSplit ? 6 : 8 }) {
        Row({ space: 7 }) {
          SymbolGlyph($r('sys.symbol.square_and_pencil'))
            .fontSize(this.compact ? 14 : 15)
            .maxFontScale(1.15)
            .fontColor([this.hasDraft() ? this.pal.accent : this.pal.dim2])
            .flexShrink(0)
          Text(this.triggerText())
            .fontSize(this.compact ? 12.5 : 13.5)
            .maxFontScale(1.15)
            .fontColor(this.hasDraft() ? this.pal.fg : this.pal.dim2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
            .constraintSize({ minWidth: 0 })
          if (this.hasDraft()) {
            Row()
              .width(7)
              .height(7)
              .borderRadius(3.5)
              .backgroundColor(this.pal.accent)
              .flexShrink(0)
          }
        }
        .id(this.barId)
        .accessibilityText(this.hasDraft() ? '继续编辑评论草稿' : '发表评论')
        .layoutWeight(1)
        .constraintSize({ minWidth: 0 })
        .height(this.pillHeight())
        .padding({ left: 12, right: 12 })
        .borderRadius(this.pillHeight() / 2)
        .backgroundColor(this.fieldSpec().bgColor)
        .border(this.fieldBorder())
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
        .onClick(() => {
          Haptics.tap();
          this.onOpenCompose();
        })

        if (this.showEmoteBtn) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.face_smiling'))
              .fontSize(this.compact ? 16.5 : 18)
              .maxFontScale(1.15)
              .fontColor([this.pal.dim])
          }
          .id(this.emoteBtnId)
          .accessibilityText('选择表情并发表评论')
          .width(this.iconBtnSize())
          .height(this.iconBtnSize())
          .borderRadius(this.iconBtnSize() / 2)
          .backgroundColor(this.fieldSpec().bgColor)
          .border(this.fieldBorder())
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            Haptics.tap();
            this.onOpenEmote();
          })
        }

        if (this.showPicBtn && !this.compactSplit) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.picture_on_square'))
              .fontSize(this.compact ? 15.5 : 17)
              .maxFontScale(1.15)
              .fontColor([this.picCount > 0 ? this.pal.accent : this.pal.dim])
          }
          .id(this.picBtnId)
          .accessibilityText('选择图片并发表评论')
          .width(this.iconBtnSize())
          .height(this.iconBtnSize())
          .borderRadius(this.iconBtnSize() / 2)
          .backgroundColor(this.picCount > 0 ? this.pal.accentSoft : this.fieldSpec().bgColor)
          .border(this.picCount > 0 ? { width: 0, color: Color.Transparent } : this.fieldBorder())
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            Haptics.tap();
            this.onOpenPic();
          })
        }
      }
      .width('100%')
      .constraintSize(this.maxContentWidth > 0 ? { maxWidth: this.maxContentWidth } : {})
      .padding({
        left: this.padH(),
        right: this.padH(),
        top: this.compact ? 6 : 8,
        bottom: this.safeBottomPad()
      })
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor(this.barBg())
    .border({ width: { top: 0.5 }, color: this.pal.lineSoft })
    .onClick(() => {
      // 吞掉底部发评栏空白区点击，避免误触底层手势或卡片
    })
  }
}
