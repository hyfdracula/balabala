import { CommentPicStrip } from '../../common/CommentPicHelper';
import { EmoteRichInput, EmoteRichInputController } from '../../common/EmoteRichInput';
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
  @Prop commentDraft: string = '';

  onClose: () => void = () => {};
  onRemovePic: (idx: number) => void = () => {};
  onPickPics: () => void = () => {};
  onToggleEmote: () => void = () => {};
  onPickEmote: (tok: string) => void = () => {};
  onDraftChange: (v: string) => void = () => {};
  onSubmit: () => void = () => {};

  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('commentEnterToSend') commentEnterToSend: boolean = PrefsStore.settings().commentEnterToSend;

  private readonly composeInputCtrl: EmoteRichInputController = new EmoteRichInputController();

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
        .backgroundColor(this.pal.surface2)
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

      if (this.commentEmoteOpen) {
        EmotePickerBar({
          onPick: (tok: string) => {
            this.composeInputCtrl.insertEmote(tok);
          }
        })
      }

      Row({ space: 8 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.face_smiling'))
            .fontSize(19)
            .fontColor([this.commentEmoteOpen ? this.pal.accent : this.pal.dim])
        }
        .id('player_comment_emote_btn')
        .width(38)
        .height(38)
        .borderRadius(19)
        .backgroundColor(this.pal.surface2)
        .onClick(() => {
          if (!this.commentEmoteOpen) {
            this.composeInputCtrl.stopEditing();
          }
          this.onToggleEmote();
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.picture_on_square'))
            .fontSize(18)
            .fontColor([(this.commentPics.length > 0 || this.commentUploading) ? this.pal.accent : this.pal.dim])
        }
        .width(38)
        .height(38)
        .borderRadius(19)
        .backgroundColor(this.commentPics.length > 0 ? this.pal.accentSoft : this.pal.surface2)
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
          borderRadiusVal: 20,
          padLeft: 14,
          padRight: 14,
          padTop: 10,
          padBottom: 10,
          enterKey: this.commentEnterToSend ? EnterKeyType.Send : EnterKeyType.NEW_LINE,
          autoFocus: true,
          inputController: this.composeInputCtrl,
          onDraftChange: (v: string) => {
            this.onDraftChange(v);
          },
          onSubmitInput: (enterKey: EnterKeyType) => {
            if (this.commentEnterToSend && enterKey !== EnterKeyType.NEW_LINE) {
              this.onSubmit();
            }
          }
        })
          .layoutWeight(1)

        Text('发送')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accentInk)
          .padding({ left: 16, right: 16, top: 10, bottom: 10 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accent)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.onSubmit();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 18, bottom: this.bottomInset + 20 })
  }
}
