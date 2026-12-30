import {
  ActiveMentionSpanQuery,
  buildMentionAtNameToMidPayload,
  CommentMentionUser,
  resolveCommentMentionColor,
  resolveCommentMentionSoftColor
} from '../../common/CommentMentionHelper';
import { CommentMentionPickerBar, syncDraftMentionNames } from '../../common/CommentMentionPickerBar';
import { CommentPicStrip } from '../../common/CommentPicHelper';
import {
  COMMENT_SEND_IMMERSIVE_DEFAULT,
  CommentComposerFieldSpec,
  resolveCommentComposerFieldSpec,
  resolveCommentSendGlassActive
} from '../../common/CommentSendGlassPolicy';
import { CommentSendGlassButton } from '../../common/CommentSendGlassUi';
import { EmoteRichInput, EmoteRichInputController } from '../../common/EmoteRichInput';
import { Haptics } from '../../common/Haptics';
import { GLASS_COMMENT_ON_DEFAULT, GLASS_STRENGTH_DEFAULT } from '../../common/Mat';
import { EmotePickerBar } from '../../common/RichEmoteText';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { UploadedDynPic } from '../../common/Types';
import { PrefsStore } from '../../core/storage/PrefsStore';

export { PlayerSubReplySheetView } from './PlayerSubReplySheet';

@Component
export struct PlayerCommentComposeSheetView {
  @Prop commentPics: UploadedDynPic[] = [];
  @Prop commentUploading: boolean = false;
  @Prop commentEmoteOpen: boolean = false;
  @Prop @Watch('onCommentDraftPropChange') commentDraft: string = '';
  @Prop localMentionCandidates: CommentMentionUser[] = [];

  onClose: () => void = () => {};
  onRemovePic: (idx: number) => void = () => {};
  onPickPics: () => void = () => {};
  onToggleEmote: () => void = () => {};
  onPickEmote: (tok: string) => void = () => {};
  onDraftChange: (v: string) => void = () => {};
  onSubmit: (atNameToMid?: Record<string, number>) => void = () => {};

  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.HDS_ON) hdsOn: boolean = true;
  @StorageLink(StorageKeys.MATERIAL_QUALITY) materialQuality: string = 'exquisite';
  @StorageLink(StorageKeys.DOCK_GLASS_STRENGTH) glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink(StorageKeys.GLASS_COMMENT_ON) glassCommentOn: boolean = GLASS_COMMENT_ON_DEFAULT;
  @StorageLink(StorageKeys.COMMENT_SEND_IMMERSIVE) commentSendImmersive: boolean = COMMENT_SEND_IMMERSIVE_DEFAULT;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('commentEnterToSend') commentEnterToSend: boolean = PrefsStore.settings().commentEnterToSend;

  @State private activeMentionQuery: ActiveMentionSpanQuery | null = null;
  @State private mentionDismissedStart: number = -1;
  @State private mentionHighlightNames: string[] = [];

  private readonly composeInputCtrl: EmoteRichInputController = new EmoteRichInputController();
  private selectedMentions: Record<string, number> = {};

  private isMentionPickerVisible(): boolean {
    return this.activeMentionQuery !== null &&
      this.activeMentionQuery.replaceStart !== this.mentionDismissedStart;
  }

  private onCommentDraftPropChange(): void {
    if (this.commentDraft === '') {
      this.selectedMentions = {};
      this.mentionHighlightNames = [];
      this.activeMentionQuery = null;
      this.mentionDismissedStart = -1;
    }
  }

  private handleMentionButtonTap(): void {
    Haptics.tick();
    if (this.isMentionPickerVisible()) {
      this.mentionDismissedStart = this.activeMentionQuery !== null ? this.activeMentionQuery.replaceStart : -1;
      return;
    }
    if (this.commentEmoteOpen) {
      this.onToggleEmote();
    }
    if (this.activeMentionQuery !== null) {
      this.mentionDismissedStart = -1;
      return;
    }
    this.mentionDismissedStart = -1;
    this.composeInputCtrl.insertText('@');
  }

  private handlePickMention(user: CommentMentionUser): void {
    const q: ActiveMentionSpanQuery | null = this.activeMentionQuery;
    this.selectedMentions[user.uname] = user.mid;
    this.activeMentionQuery = null;
    this.mentionDismissedStart = -1;
    this.composeInputCtrl.insertMention(
      user.uname,
      q !== null ? q.replaceStart : -1,
      q !== null ? q.replaceEnd : -1
    );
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

  private handleSubmitNow(): void {
    const atMap: Record<string, number> = buildMentionAtNameToMidPayload(this.commentDraft, this.selectedMentions);
    this.onSubmit(Object.keys(atMap).length > 0 ? atMap : undefined);
  }

  build() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Text('发表评论')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
        Blank()
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([this.pal.dim])
        }
        .width(30)
        .height(30)
        .borderRadius(15)
        .backgroundColor(this.fieldSpec().bgColor)
        .border(this.fieldBorder())
        .onClick(() => {
          this.onClose();
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      CommentPicStrip({
        pics: this.commentPics,
        uploading: this.commentUploading,
        onRemove: (idx: number) => {
          this.onRemovePic(idx);
        },
        onAddMore: () => {
          this.onPickPics();
        }
      })

      if (this.isMentionPickerVisible()) {
        CommentMentionPickerBar({
          query: this.activeMentionQuery !== null ? this.activeMentionQuery.query : '',
          localCandidates: this.localMentionCandidates,
          idPrefix: 'player_cmt_mention',
          onPick: (u: CommentMentionUser) => {
            this.handlePickMention(u);
          },
          onDismiss: () => {
            this.mentionDismissedStart = this.activeMentionQuery !== null ? this.activeMentionQuery.replaceStart : -1;
          }
        })
      } else if (this.commentEmoteOpen) {
        EmotePickerBar({
          onPick: (tok: string) => {
            this.composeInputCtrl.insertEmote(tok);
          }
        })
      }

      Row({ space: 6 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.face_smiling'))
            .fontSize(18)
            .fontColor([this.commentEmoteOpen ? this.pal.accent : this.pal.dim])
        }
        .id('player_comment_emote_btn')
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.fieldSpec().bgColor)
        .border(this.fieldBorder())
        .onClick(() => {
          if (this.activeMentionQuery !== null) {
            this.mentionDismissedStart = this.activeMentionQuery.replaceStart;
          }
          if (!this.commentEmoteOpen) {
            this.composeInputCtrl.stopEditing();
          }
          this.onToggleEmote();
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.at'))
            .fontSize(17)
            .fontColor([this.isMentionPickerVisible() ? resolveCommentMentionColor(this.themeDark, this.pal.accent) : this.pal.dim])
        }
        .id('player_comment_mention_btn')
        .accessibilityText('提及用户')
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.isMentionPickerVisible()
          ? resolveCommentMentionSoftColor(this.themeDark, this.pal.accentSoft)
          : this.fieldSpec().bgColor)
        .border(this.isMentionPickerVisible() ? { width: 0, color: Color.Transparent } : this.fieldBorder())
        .onClick(() => {
          this.handleMentionButtonTap();
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.picture_on_square'))
            .fontSize(17)
            .fontColor([(this.commentPics.length > 0 || this.commentUploading) ? this.pal.accent : this.pal.dim])
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.commentPics.length > 0 ? this.pal.accentSoft : this.fieldSpec().bgColor)
        .border(this.commentPics.length > 0 ? { width: 0, color: Color.Transparent } : this.fieldBorder())
        .onClick(() => {
          this.onPickPics();
        })

        EmoteRichInput({
          text: this.commentDraft,
          placeholder: '发一条友善的评论...',
          inputId: 'player_comment_compose_input',
          minHeightVal: 40,
          maxHeightVal: 116,
          fontSizeVal: Tokens.fsBody,
          bgColorVal: this.fieldSpec().bgColor,
          borderOpts: this.fieldBorder(),
          borderRadiusVal: 20,
          padLeft: 14,
          padRight: 14,
          padTop: 10,
          padBottom: 10,
          enterKey: this.commentEnterToSend ? EnterKeyType.Send : EnterKeyType.NEW_LINE,
          autoFocus: !this.commentEmoteOpen,
          enableMentionHighlight: true,
          mentionNames: this.mentionHighlightNames,
          inputController: this.composeInputCtrl,
          onDraftChange: (v: string) => {
            this.mentionHighlightNames = syncDraftMentionNames(v, this.selectedMentions, this.localMentionCandidates);
            this.onDraftChange(v);
          },
          onMentionQueryChange: (q: ActiveMentionSpanQuery | null) => {
            this.activeMentionQuery = q;
            if (q === null) {
              this.mentionDismissedStart = -1;
            } else if (q.replaceStart !== this.mentionDismissedStart && this.commentEmoteOpen) {
              this.onToggleEmote();
            }
          },
          onSubmitInput: (enterKey: EnterKeyType) => {
            if (this.commentEnterToSend && enterKey !== EnterKeyType.NEW_LINE) {
              this.handleSubmitNow();
            }
          }
        })
          .layoutWeight(1)

        CommentSendGlassButton({
          hasContent: this.commentDraft.trim() !== '' || this.commentPics.length > 0,
          padH: 14,
          padV: 10,
          usePlayerGlassTier: true,
          onSend: () => {
            this.handleSubmitNow();
          }
        })
          .id('player_cmt_compose_send_btn')
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 18, bottom: this.bottomInset + 20 })
  }
}
