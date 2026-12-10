import { AiCommentFoldBar } from '../../common/AiCommentFoldBar';
import { AiCommentTagBadge } from '../../common/AiContentLabel';
import { CommentImageStrip, CommentPicStrip } from '../../common/CommentPicHelper';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { CommentTimestampBar, EmotePickerBar, RichEmoteText } from '../../common/RichEmoteText';
import { SubReplyRootBlock } from '../../common/SubReplyRootBlock';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { CommentItem, CommentJumpLink, UploadedDynPic } from '../../common/Types';
import { BiliVideoApi, canViewSubDialog } from '../../core/api/BiliVideoApi';
import { AiCommentGuard } from '../../core/filter/AiCommentGuard';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { EMPTY_COMMENT_ITEM, isLongCommentText } from './PlayerModels';

/** 播放页主评论发表浮层（支持九宫格带图评论与 B 站表情选择栏） */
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
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('commentEnterToSend') commentEnterToSend: boolean = PrefsStore.settings().commentEnterToSend;

  build() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Text('发表评论')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
        Blank()
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([Tokens.dim])
        }
        .width(30)
        .height(30)
        .borderRadius(15)
        .backgroundColor(Tokens.surface2)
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
            this.onPickEmote(tok);
          }
        })
      }

      Row({ space: 8 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.face_smiling'))
            .fontSize(19)
            .fontColor([this.commentEmoteOpen ? Tokens.accent : Tokens.dim])
        }
        .width(38)
        .height(38)
        .borderRadius(19)
        .backgroundColor(Tokens.surface2)
        .onClick(() => {
          this.onToggleEmote();
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.picture_on_square'))
            .fontSize(18)
            .fontColor([(this.commentPics.length > 0 || this.commentUploading) ? Tokens.accent : Tokens.dim])
        }
        .width(38)
        .height(38)
        .borderRadius(19)
        .backgroundColor(this.commentPics.length > 0 ? Tokens.accentSoft : Tokens.surface2)
        .onClick(() => {
          this.onPickPics();
        })

        TextArea({ text: this.commentDraft, placeholder: '发一条友善的评论...' })
          .id('player_comment_compose_input')
          .layoutWeight(1)
          .constraintSize({ minHeight: 40, maxHeight: 116 })
          .fontSize(Tokens.fsBody)
          .fontColor(Tokens.fg)
          .placeholderColor(Tokens.dim2)
          .placeholderFont({ size: Tokens.fsBody })
          .backgroundColor(Tokens.surface2)
          .borderRadius(20)
          .padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .enterKeyType(this.commentEnterToSend ? EnterKeyType.Send : EnterKeyType.NEW_LINE)
          .defaultFocus(true)
          .onChange((v: string) => {
            this.onDraftChange(v);
          })
          .onSubmit((enterKey: EnterKeyType) => {
            if (this.commentEnterToSend && enterKey !== EnterKeyType.NEW_LINE) {
              this.onSubmit();
            }
          })

        Text('发送')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 16, right: 16, top: 10, bottom: 10 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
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

/** 播放页评论楼中楼子回复浮层（支持楼主展示、AI 水军折叠、长按复制、点赞点踩与指定用户回复） */
@Component
export struct PlayerSubReplySheetView {
  @Prop hasSubRoot: boolean = false;
  @Prop subRoot: CommentItem = EMPTY_COMMENT_ITEM;
  @Prop hasReplyTarget: boolean = false;
  @Prop subReplyTarget: CommentItem = EMPTY_COMMENT_ITEM;
  @Prop subReplies: CommentItem[] = [];
  @Prop subLoading: boolean = false;
  @Prop subLoadingMore: boolean = false;
  @Prop subHasMore: boolean = true;
  @Prop subForceShowRoot: boolean = false;
  @Prop highlightSubRpid: string = '';
  @Prop subReplyDraft: string = '';
  @Prop subReplyPics: UploadedDynPic[] = [];
  @Prop subReplyUploading: boolean = false;
  @Prop subEmoteOpen: boolean = false;
  @Prop expandedCommentIds: string[] = [];
  @Prop unfoldedAiCommentIds: string[] = [];
  @Prop subDialogOpen: boolean = false;
  @Prop subDialogAnchorRpid: string = '';
  @Prop subDialogReplies: CommentItem[] = [];
  @Prop subDialogLoading: boolean = false;
  @Prop subDialogLoadingMore: boolean = false;
  @Prop subDialogHasMore: boolean = false;
  @Prop ownerMid: number = 0;
  @Prop enableTimestamps: boolean = false;
  @Prop videoDurationSec: number = 0;

  scroller: Scroller = new Scroller();
  dialogScroller: Scroller = new Scroller();
  isUpCommentFn: (c: CommentItem) => boolean = () => false;
  isAiFoldedFn: (c: CommentItem, key: string) => boolean = () => false;

  onClose: () => void = () => {};
  onUnfoldAi: (key: string) => void = () => {};
  onBlockAiUser: (c: CommentItem) => void = () => {};
  onOpenUpSpace: (c: CommentItem) => void = () => {};
  onOpenLink: (link: CommentJumpLink) => void = () => {};
  onJumpTimestamp?: (sec: number, label?: string) => void;
  onToggleExpanded: (key: string) => void = () => {};
  onToggleRootLike: () => void = () => {};
  onToggleRootDislike: () => void = () => {};
  onReplyRoot: () => void = () => {};
  onToggleLike: (c: CommentItem, idx: number) => void = () => {};
  onToggleDislike: (c: CommentItem, idx: number) => void = () => {};
  onDeleteRoot: (c: CommentItem) => void = () => {};
  onDeleteSubReply: (c: CommentItem, idx: number) => void = () => {};
  onDeleteDialogReply: (c: CommentItem, idx: number) => void = () => {};
  onSelectReplyTarget: (c: CommentItem) => void = () => {};
  onClearReplyTarget: () => void = () => {};
  onLoadMore: () => void = () => {};
  onOpenDialog: (c: CommentItem) => void = () => {};
  onCloseDialog: () => void = () => {};
  onLoadMoreDialog: () => void = () => {};
  onToggleDialogLike: (c: CommentItem, idx: number) => void = () => {};
  onToggleDialogDislike: (c: CommentItem, idx: number) => void = () => {};
  onRemovePic: (idx: number) => void = () => {};
  onPickPics: () => void = () => {};
  onToggleEmote: () => void = () => {};
  onPickEmote: (tok: string) => void = () => {};
  onDraftChange: (v: string) => void = () => {};
  onSubmit: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('aiCommentFilterMode') aiCommentFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  @StorageLink('aiCommentThreshold') aiCommentThreshold: number = PrefsStore.settings().aiCommentThreshold;
  @StorageLink('commentEnterToSend') commentEnterToSend: boolean = PrefsStore.settings().commentEnterToSend;

  private shouldShowAiTag(c: CommentItem, foldKey: string): boolean {
    if (this.isAiFoldedFn(c, foldKey)) {
      return false;
    }
    return AiCommentGuard.shouldShowAiTag(c, this.aiCommentFilterMode, this.aiCommentThreshold);
  }

  private isExpanded(key: string): boolean {
    return this.expandedCommentIds.indexOf(key) >= 0;
  }

  private focusReplyInput(): void {
    try {
      focusControl.requestFocus('player_sub_reply_input');
    } catch (_e) {
    }
  }

  build() {
    Column({ space: 0 }) {
      Row({ space: 8 }) {
        if (this.subDialogOpen) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(17)
              .fontColor([Tokens.fg])
          }
          .id('sub_dialog_back_btn')
          .accessibilityText('返回楼中楼')
          .width(32)
          .height(32)
          .borderRadius(16)
          .backgroundColor(Tokens.surface2)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            Haptics.tap();
            this.onCloseDialog();
          })
        }

        Column({ space: 2 }) {
          if (this.subDialogOpen) {
            Text('查看对话')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
              .maxLines(1)
              .onClick(() => {
                Haptics.tap();
                this.onCloseDialog();
              })
            Text(this.subDialogReplies.length > 0
              ? ('共 ' + this.subDialogReplies.length + (this.subDialogHasMore ? '+' : '') + ' 条对话 · 按时间正序')
              : '楼中楼完整对话')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
          } else {
            Text(this.hasSubRoot ? ('回复 @' + PrefsStore.formatUpName(this.subRoot.mid, this.subRoot.uname)) : '全部回复')
              .fontSize(Tokens.fsSection)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.fg)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            if (this.hasSubRoot) {
              Text('共 ' + Math.max(this.subRoot.replyCount, this.subReplies.length) + ' 条回复')
                .fontSize(11.5)
                .fontColor(Tokens.dim2)
            }
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (!this.subDialogOpen && this.hasSubRoot && !(this.subForceShowRoot || PrefsStore.settings().subReplyShowRoot)) {
          Row({ space: 4 }) {
            SymbolGlyph(this.subRoot.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
              .fontSize(14.5)
              .fontColor([this.subRoot.isLiked ? Tokens.accent : Tokens.dim])
            Text(this.subRoot.likeCount > 0 ? Format.count(this.subRoot.likeCount) : '赞楼主')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.subRoot.isLiked ? Tokens.accent : Tokens.dim)
              .maxLines(1)
          }
          .id('sub_header_root_like_btn')
          .accessibilityText(this.subRoot.isLiked ? '取消点赞楼主评论' : '点赞楼主评论')
          .height(34)
          .padding({ left: 11, right: 12 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.subRoot.isLiked ? Tokens.accentSoft : Tokens.surface2)
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            this.onToggleRootLike();
          })
        }

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([Tokens.dim])
        }
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor(Tokens.surface2)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .onClick(() => {
          this.onClose();
        })
      }
      .width('100%')
      .padding({ left: this.subDialogOpen ? 14 : 18, right: 16, top: 20, bottom: 12 })
      .alignItems(VerticalAlign.Center)
      .border({ width: { bottom: 0.5 }, color: Tokens.lineSoft })

      Stack({ alignContent: Alignment.TopStart }) {
        Column() {
      if (this.subLoading && this.subReplies.length === 0 && !this.subForceShowRoot) {
        Column() {
          LoadingProgress().width(28).height(28).color(Tokens.accent)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.subReplies.length === 0 && !(this.hasSubRoot && (this.subForceShowRoot || PrefsStore.settings().subReplyShowRoot))) {
        Column() {
          Text('暂无回复，快来抢沙发吧')
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.dim2)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 8, scroller: this.scroller }) {
          if ((this.subForceShowRoot || PrefsStore.settings().subReplyShowRoot) && this.hasSubRoot) {
            ListItem() {
              SubReplyRootBlock({
                root: this.subRoot,
                replyCount: Math.max(this.subRoot.replyCount, this.subReplies.length),
                isUpOwner: this.isUpCommentFn(this.subRoot),
                isHighlighted: this.highlightSubRpid !== '' && this.highlightSubRpid === this.subRoot.rpid,
                horizontalPad: 18,
                thumbSize: 72,
                keyPrefix: 'psubr_',
                canDelete: BiliVideoApi.canDeleteComment(this.subRoot, this.ownerMid),
                showDislike: true,
                enableTimestamps: this.enableTimestamps,
                maxTimestampSec: this.videoDurationSec,
                onOpenUpSpace: (c: CommentItem) => {
                  this.onOpenUpSpace(c);
                },
                onOpenLink: (link: CommentJumpLink) => {
                  this.onOpenLink(link);
                },
                onJumpTimestamp: this.onJumpTimestamp,
                onDelete: (c: CommentItem) => {
                  this.onDeleteRoot(c);
                },
                onToggleLike: (_c: CommentItem) => {
                  this.onToggleRootLike();
                },
                onToggleDislike: (_c: CommentItem) => {
                  this.onToggleRootDislike();
                },
                onReplyRoot: (_c: CommentItem) => {
                  this.onReplyRoot();
                  this.focusReplyInput();
                }
              })
            }
          }
          if (this.subReplies.length === 0 && !this.subLoading) {
            ListItem() {
              Column() {
                Text('暂无其他回复，在下方直接回复该评论')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.dim2)
              }
              .width('100%')
              .padding({ top: 32, bottom: 24 })
              .alignItems(HorizontalAlign.Center)
            }
          }
          ForEach(this.subReplies, (c: CommentItem, sIdx: number) => {
            ListItem() {
              if (this.isAiFoldedFn(c, 'sub_' + c.rpid) && c.rpid !== this.highlightSubRpid) {
                Row() {
                  AiCommentFoldBar({
                    reason: c.aiBotReason ?? '',
                    score: c.aiBotScore ?? 0,
                    isRuleHit: c.aiBotRuleHit === true,
                    canBlock: c.mid > 0,
                    compact: true,
                    onExpand: () => { this.onUnfoldAi('sub_' + c.rpid); },
                    onBlock: () => { this.onBlockAiUser(c); }
                  })
                }
                .width('100%')
                .padding({ left: 18, right: 18, top: 2, bottom: 2 })
              } else {
                Row({ space: 10 }) {
                  Image(c.avatar)
                    .width(32)
                    .height(32)
                    .borderRadius(16)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(Tokens.surface2)
                    .onClick(() => {
                      this.onOpenUpSpace(c);
                    })
                  Column({ space: 4 }) {
                    Row({ space: 6 }) {
                      Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
                        Text(PrefsStore.formatUpName(c.mid, c.uname))
                          .fontSize(Tokens.fsCaption)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.dim)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .flexShrink(1)
                          .onClick(() => {
                            if (c.mid > 0) {
                              this.onOpenUpSpace(c);
                            }
                          })
                        if (this.isUpCommentFn(c)) {
                          Text('UP')
                            .fontSize(9.5)
                            .fontWeight(FontWeight.Bold)
                            .fontColor('#FFFFFF')
                            .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                            .borderRadius(4)
                            .backgroundColor(Tokens.accent)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (c.level > 0) {
                          Text('LV' + c.level)
                            .fontSize(9.5)
                            .fontColor('#FFFFFF')
                            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(Tokens.levelBg)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (c.upLiked === true) {
                          Text('UP赞过')
                            .fontSize(9.5)
                            .fontColor(Tokens.accent)
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(Tokens.accentSoft)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (this.shouldShowAiTag(c, 'sub_' + c.rpid)) {
                          AiCommentTagBadge({
                            reason: c.aiBotReason ?? '',
                            score: c.aiBotScore ?? 0,
                            isRuleHit: c.aiBotRuleHit === true
                          })
                        }
                        if (this.highlightSubRpid !== '' && c.rpid === this.highlightSubRpid) {
                          Text('定位回复')
                            .fontSize(9.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(Tokens.accent)
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(Tokens.accentSoft)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                      }
                      .layoutWeight(1)
                      Text(Format.relativeTime(c.ctime) + (c.location !== '' ? (' · ' + c.location.replace('IP属地：', '')) : ''))
                        .fontSize(10.5)
                        .fontColor(Tokens.dim2)
                        .maxLines(1)
                        .flexShrink(0)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    RichEmoteText({
                      content: c.content,
                      fontSizeVal: Tokens.fsBody,
                      fontColorVal: Tokens.fg,
                      lineHeightVal: 20,
                      maxLinesVal: PrefsStore.settings().commentFoldLines > 0 && isLongCommentText(c.content) && !this.isExpanded('sub_' + c.rpid)
                        ? PrefsStore.settings().commentFoldLines : 0,
                      enableLinks: true,
                      jumpLinks: c.jumpLinks ?? [],
                      enableTimestamps: this.enableTimestamps,
                      maxTimestampSec: this.videoDurationSec,
                      onLinkClick: (link: CommentJumpLink) => {
                        this.onOpenLink(link);
                      },
                      onTimestampClick: this.onJumpTimestamp !== undefined ? (sec: number, label: string) => {
                        if (this.onJumpTimestamp !== undefined) {
                          this.onJumpTimestamp(sec, label);
                        }
                      } : undefined
                    })

                    if (PrefsStore.settings().commentFoldLines > 0 && isLongCommentText(c.content)) {
                      Text(this.isExpanded('sub_' + c.rpid) ? '收起' : '展开全文')
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.accent)
                        .padding({ top: 2, bottom: 2 })
                        .onClick(() => {
                          this.onToggleExpanded('sub_' + c.rpid);
                        })
                    }

                    if (this.enableTimestamps && this.onJumpTimestamp !== undefined && Format.extractTimestampSec(c.content, this.videoDurationSec) >= 0) {
                      CommentTimestampBar({
                        content: c.content,
                        maxDurationSec: this.videoDurationSec,
                        compact: true,
                        onJump: (sec: number, label: string) => {
                          if (this.onJumpTimestamp !== undefined) {
                            this.onJumpTimestamp(sec, label);
                          }
                        }
                      })
                    }

                    if (c.images !== undefined && c.images.length > 0) {
                      CommentImageStrip({
                        images: c.images,
                        thumbSize: 72,
                        keyPrefix: 'psub_' + c.rpid
                      })
                    }

                    Row({ space: 4 }) {
                      if (PrefsStore.settings().swapCommentLikeDislike) {
                        Row() {
                          SymbolGlyph(c.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                            .fontSize(15.5)
                            .fontColor([c.isDisliked === true ? Tokens.accent : Tokens.dim2])
                        }
                        .id('sub_dislike_btn_' + c.rpid)
                        .accessibilityText(c.isDisliked === true ? '取消点踩' : '点踩回复')
                        .constraintSize({ minWidth: 42, minHeight: 38 })
                        .padding({ top: 8, bottom: 8, left: 10, right: 10 })
                        .margin({ left: -8 })
                        .borderRadius(Tokens.rSm)
                        .justifyContent(FlexAlign.Center)
                        .alignItems(VerticalAlign.Center)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          this.onToggleDislike(c, sIdx);
                        })
                      }

                      Row({ space: 4 }) {
                        SymbolGlyph(c.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                          .fontSize(15.5)
                          .fontColor([c.isLiked ? Tokens.accent : Tokens.dim2])
                        Text(c.likeCount > 0 ? Format.count(c.likeCount) : '赞')
                          .fontSize(12)
                          .fontWeight(c.isLiked ? FontWeight.Medium : FontWeight.Normal)
                          .fontColor(c.isLiked ? Tokens.accent : Tokens.dim2)
                      }
                      .id('sub_like_btn_' + c.rpid)
                      .accessibilityText(c.isLiked ? '取消点赞' : '点赞回复')
                      .constraintSize({ minWidth: 50, minHeight: 38 })
                      .padding({ top: 8, bottom: 8, left: 8, right: 12 })
                      .margin({ left: PrefsStore.settings().swapCommentLikeDislike ? 0 : -8 })
                      .borderRadius(Tokens.rSm)
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        this.onToggleLike(c, sIdx);
                      })

                      if (!PrefsStore.settings().swapCommentLikeDislike) {
                        Row() {
                          SymbolGlyph(c.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                            .fontSize(15.5)
                            .fontColor([c.isDisliked === true ? Tokens.accent : Tokens.dim2])
                        }
                        .id('sub_dislike_btn_' + c.rpid)
                        .accessibilityText(c.isDisliked === true ? '取消点踩' : '点踩回复')
                        .constraintSize({ minWidth: 42, minHeight: 38 })
                        .padding({ top: 8, bottom: 8, left: 10, right: 10 })
                        .borderRadius(Tokens.rSm)
                        .justifyContent(FlexAlign.Center)
                        .alignItems(VerticalAlign.Center)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          this.onToggleDislike(c, sIdx);
                        })
                      }

                      Row({ space: 4 }) {
                        SymbolGlyph($r('sys.symbol.message'))
                          .fontSize(14)
                          .fontColor([Tokens.dim2])
                        Text('回复')
                          .fontSize(12)
                          .fontColor(Tokens.dim2)
                      }
                      .id('sub_reply_btn_' + c.rpid)
                      .accessibilityText('回复该评论')
                      .constraintSize({ minWidth: 62, minHeight: 38 })
                      .padding({ top: 8, bottom: 8, left: 10, right: 12 })
                      .borderRadius(Tokens.rSm)
                      .justifyContent(FlexAlign.Center)
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        Haptics.tap();
                        this.onSelectReplyTarget(c);
                        this.focusReplyInput();
                      })

                      if (this.hasSubRoot && canViewSubDialog(c, this.subRoot.rpid, this.subReplies)) {
                        Row({ space: 3 }) {
                          SymbolGlyph($r('sys.symbol.message'))
                            .fontSize(12)
                            .fontColor([Tokens.accent])
                          Text('查看对话')
                            .fontSize(11.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(Tokens.accent)
                        }
                        .id('sub_view_dialog_btn_' + c.rpid)
                        .constraintSize({ minHeight: 32 })
                        .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Tokens.accentSoft)
                        .alignItems(VerticalAlign.Center)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                        .onClick(() => {
                          Haptics.tap();
                          this.onOpenDialog(c);
                        })
                      }

                      if (BiliVideoApi.canDeleteComment(c, this.ownerMid)) {
                        Blank()
                        Row({ space: 3 }) {
                          SymbolGlyph($r('sys.symbol.trash'))
                            .fontSize(13)
                            .fontColor([Tokens.dim2])
                          Text('删除')
                            .fontSize(11.5)
                            .fontColor(Tokens.dim2)
                        }
                        .id('sub_comment_delete_btn_' + c.rpid)
                        .constraintSize({ minHeight: 36 })
                        .padding({ top: 7, bottom: 7, left: 8, right: 6 })
                        .borderRadius(Tokens.rSm)
                        .alignItems(VerticalAlign.Center)
                        .flexShrink(0)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          Haptics.tap();
                          this.onDeleteSubReply(c, sIdx);
                        })
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .padding({ left: 18, right: 18, top: 6, bottom: 4 })
                .backgroundColor(this.highlightSubRpid !== '' && c.rpid === this.highlightSubRpid ? Tokens.accentSoft : Color.Transparent)
                .alignItems(VerticalAlign.Top)
                .parallelGesture(
                  LongPressGesture({ repeat: false, duration: 420 })
                    .onAction(() => {
                      if (Format.copyText(c.content)) {
                        Haptics.success();
                        Toast.ok('已复制回复内容');
                      }
                    })
                )
              }
            }
          }, (c: CommentItem) => c.rpid + '_' + (c.isLiked ? '1' : '0') + '_' + (c.isDisliked === true ? '1' : '0') + '_' + c.likeCount + '_' + (this.isExpanded('sub_' + c.rpid) ? 'e' : 'c') + '_' + (this.isUpCommentFn(c) ? 'u' : '') + (c.upLiked === true ? 'l' : '') + '_' + (this.highlightSubRpid === c.rpid ? 'hl' : '') + '_' + this.aiCommentFilterMode + '_' + (this.unfoldedAiCommentIds.indexOf('sub_' + c.rpid) >= 0 ? 'ua' : '') + '_' + (this.isAiFoldedFn(c, 'sub_' + c.rpid) ? ('af' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0) + (c.aiBotReason ?? '')) : (this.shouldShowAiTag(c, 'sub_' + c.rpid) ? ('at' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0)) : 'an')) + '_' + (BiliVideoApi.canDeleteComment(c, this.ownerMid) ? 'del' : ''))

          ListItem() {
            Row() {
              if (this.subLoadingMore) {
                LoadingProgress().width(18).height(18).color(Tokens.accent)
              } else if (!this.subHasMore) {
                Text('已显示全部回复').fontSize(11).fontColor(Tokens.dim2)
              }
            }
            .width('100%')
            .height(36)
            .justifyContent(FlexAlign.Center)
          }
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ top: ((this.subForceShowRoot || PrefsStore.settings().subReplyShowRoot) && this.hasSubRoot) ? 0 : 10, bottom: 8 })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.None)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
        .onReachEnd(() => {
          this.onLoadMore();
        })
      }
        }
        .width('100%')
        .height('100%')
        .visibility(this.subDialogOpen ? Visibility.None : Visibility.Visible)

        if (this.subDialogOpen) {
          Column() {
            if (this.subDialogLoading && this.subDialogReplies.length === 0) {
              Column() {
                LoadingProgress().width(28).height(28).color(Tokens.accent)
              }
              .layoutWeight(1)
              .width('100%')
              .justifyContent(FlexAlign.Center)
            } else if (this.subDialogReplies.length === 0) {
              Column({ space: 8 }) {
                Text('暂未找到相关对话')
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.dim2)
              }
              .layoutWeight(1)
              .width('100%')
              .justifyContent(FlexAlign.Center)
            } else {
              List({ space: 10, scroller: this.dialogScroller }) {
                if (this.hasSubRoot) {
                  ListItem() {
                    Row() {
                      Row({ space: 6 }) {
                        SymbolGlyph($r('sys.symbol.message'))
                          .fontSize(12)
                          .fontColor([Tokens.accent])
                        Text('所属楼层：@' + PrefsStore.formatUpName(this.subRoot.mid, this.subRoot.uname))
                          .fontSize(11.5)
                          .fontColor(Tokens.dim)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .layoutWeight(1)
                        if (this.subDialogLoading) {
                          LoadingProgress().width(14).height(14).color(Tokens.accent)
                        }
                      }
                      .width('100%')
                      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                      .borderRadius(Tokens.rMd)
                      .backgroundColor(Tokens.surface2)
                      .alignItems(VerticalAlign.Center)
                    }
                    .width('100%')
                    .padding({ left: 16, right: 16, top: 8, bottom: 2 })
                  }
                }

                ForEach(this.subDialogReplies, (dc: CommentItem, dIdx: number) => {
                  ListItem() {
                    if (this.isAiFoldedFn(dc, 'dlg_' + dc.rpid) && dc.rpid !== this.subDialogAnchorRpid) {
                      Row() {
                        AiCommentFoldBar({
                          reason: dc.aiBotReason ?? '',
                          score: dc.aiBotScore ?? 0,
                          isRuleHit: dc.aiBotRuleHit === true,
                          canBlock: dc.mid > 0,
                          compact: true,
                          onExpand: () => { this.onUnfoldAi('dlg_' + dc.rpid); },
                          onBlock: () => { this.onBlockAiUser(dc); }
                        })
                      }
                      .width('100%')
                      .padding({ left: 18, right: 18, top: 2, bottom: 2 })
                    } else {
                      Row({ space: 10 }) {
                        Column({ space: 4 }) {
                          Image(dc.avatar)
                            .width(32)
                            .height(32)
                            .borderRadius(16)
                            .objectFit(ImageFit.Cover)
                            .backgroundColor(Tokens.surface2)
                            .onClick(() => {
                              this.onOpenUpSpace(dc);
                            })
                          if (dIdx < this.subDialogReplies.length - 1) {
                            Row()
                              .width(2)
                              .height(22)
                              .borderRadius(1)
                              .backgroundColor(Tokens.lineSoft)
                          }
                        }
                        .alignItems(HorizontalAlign.Center)

                        Column({ space: 4 }) {
                          Row({ space: 6 }) {
                            Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
                              Text(PrefsStore.formatUpName(dc.mid, dc.uname))
                                .fontSize(Tokens.fsCaption)
                                .fontWeight(FontWeight.Medium)
                                .fontColor(Tokens.dim)
                                .maxLines(1)
                                .textOverflow({ overflow: TextOverflow.Ellipsis })
                                .flexShrink(1)
                                .onClick(() => {
                                  if (dc.mid > 0) {
                                    this.onOpenUpSpace(dc);
                                  }
                                })
                              if (this.hasSubRoot && dc.mid > 0 && dc.mid === this.subRoot.mid) {
                                Text('楼主')
                                  .fontSize(9.5)
                                  .fontWeight(FontWeight.Bold)
                                  .fontColor(Tokens.accent)
                                  .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                                  .borderRadius(4)
                                  .backgroundColor(Tokens.accentSoft)
                                  .margin({ left: 5 })
                                  .flexShrink(0)
                              }
                              if (this.isUpCommentFn(dc)) {
                                Text('UP')
                                  .fontSize(9.5)
                                  .fontWeight(FontWeight.Bold)
                                  .fontColor('#FFFFFF')
                                  .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                                  .borderRadius(4)
                                  .backgroundColor(Tokens.accent)
                                  .margin({ left: 5 })
                                  .flexShrink(0)
                              }
                              if (dc.level > 0) {
                                Text('LV' + dc.level)
                                  .fontSize(9.5)
                                  .fontColor('#FFFFFF')
                                  .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                                  .borderRadius(4)
                                  .backgroundColor(Tokens.levelBg)
                                  .margin({ left: 5 })
                                  .flexShrink(0)
                              }
                              if (dc.upLiked === true) {
                                Text('UP赞过')
                                  .fontSize(9.5)
                                  .fontColor(Tokens.accent)
                                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                                  .borderRadius(4)
                                  .backgroundColor(Tokens.accentSoft)
                                  .margin({ left: 5 })
                                  .flexShrink(0)
                              }
                              if (this.shouldShowAiTag(dc, 'dlg_' + dc.rpid)) {
                                AiCommentTagBadge({
                                  reason: dc.aiBotReason ?? '',
                                  score: dc.aiBotScore ?? 0,
                                  isRuleHit: dc.aiBotRuleHit === true
                                })
                              }
                              if (this.subDialogAnchorRpid !== '' && dc.rpid === this.subDialogAnchorRpid) {
                                Text('当前')
                                  .fontSize(9.5)
                                  .fontWeight(FontWeight.Medium)
                                  .fontColor(Tokens.accent)
                                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                                  .borderRadius(4)
                                  .backgroundColor(Tokens.accentSoft)
                                  .margin({ left: 5 })
                                  .flexShrink(0)
                              }
                            }
                            .layoutWeight(1)
                            Text(Format.relativeTime(dc.ctime) + (dc.location !== '' ? (' · ' + dc.location.replace('IP属地：', '')) : ''))
                              .fontSize(10.5)
                              .fontColor(Tokens.dim2)
                              .maxLines(1)
                              .flexShrink(0)
                          }
                          .width('100%')
                          .alignItems(VerticalAlign.Center)

                          RichEmoteText({
                            content: dc.content,
                            fontSizeVal: Tokens.fsBody,
                            fontColorVal: Tokens.fg,
                            lineHeightVal: 20,
                            maxLinesVal: PrefsStore.settings().commentFoldLines > 0 && isLongCommentText(dc.content) && !this.isExpanded('dlg_' + dc.rpid)
                              ? PrefsStore.settings().commentFoldLines : 0,
                            enableLinks: true,
                            jumpLinks: dc.jumpLinks ?? [],
                            enableTimestamps: this.enableTimestamps,
                            maxTimestampSec: this.videoDurationSec,
                            onLinkClick: (link: CommentJumpLink) => {
                              this.onOpenLink(link);
                            },
                            onTimestampClick: this.onJumpTimestamp !== undefined ? (sec: number, label: string) => {
                              if (this.onJumpTimestamp !== undefined) {
                                this.onJumpTimestamp(sec, label);
                              }
                            } : undefined
                          })

                          if (this.enableTimestamps && this.onJumpTimestamp !== undefined && Format.extractTimestampSec(dc.content, this.videoDurationSec) >= 0) {
                            CommentTimestampBar({
                              content: dc.content,
                              maxDurationSec: this.videoDurationSec,
                              compact: true,
                              onJump: (sec: number, label: string) => {
                                if (this.onJumpTimestamp !== undefined) {
                                  this.onJumpTimestamp(sec, label);
                                }
                              }
                            })
                          }

                          if (PrefsStore.settings().commentFoldLines > 0 && isLongCommentText(dc.content)) {
                            Text(this.isExpanded('dlg_' + dc.rpid) ? '收起' : '展开全文')
                              .fontSize(11.5)
                              .fontWeight(FontWeight.Medium)
                              .fontColor(Tokens.accent)
                              .padding({ top: 2, bottom: 2 })
                              .onClick(() => {
                                this.onToggleExpanded('dlg_' + dc.rpid);
                              })
                          }

                          if (dc.images !== undefined && dc.images.length > 0) {
                            CommentImageStrip({
                              images: dc.images,
                              thumbSize: 72,
                              keyPrefix: 'pdlg_' + dc.rpid
                            })
                          }

                          Row({ space: 4 }) {
                            if (PrefsStore.settings().swapCommentLikeDislike) {
                              Row() {
                                SymbolGlyph(dc.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                                  .fontSize(15.5)
                                  .fontColor([dc.isDisliked === true ? Tokens.accent : Tokens.dim2])
                              }
                              .id('dlg_dislike_btn_' + dc.rpid)
                              .accessibilityText(dc.isDisliked === true ? '取消点踩' : '点踩对话')
                              .constraintSize({ minWidth: 42, minHeight: 38 })
                              .padding({ top: 8, bottom: 8, left: 10, right: 10 })
                              .margin({ left: -8 })
                              .borderRadius(Tokens.rSm)
                              .justifyContent(FlexAlign.Center)
                              .alignItems(VerticalAlign.Center)
                              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                              .onClick(() => {
                                this.onToggleDialogDislike(dc, dIdx);
                              })
                            }

                            Row({ space: 4 }) {
                              SymbolGlyph(dc.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                                .fontSize(15.5)
                                .fontColor([dc.isLiked ? Tokens.accent : Tokens.dim2])
                              Text(dc.likeCount > 0 ? Format.count(dc.likeCount) : '赞')
                                .fontSize(12)
                                .fontWeight(dc.isLiked ? FontWeight.Medium : FontWeight.Normal)
                                .fontColor(dc.isLiked ? Tokens.accent : Tokens.dim2)
                            }
                            .id('dlg_like_btn_' + dc.rpid)
                            .accessibilityText(dc.isLiked ? '取消点赞' : '点赞对话')
                            .constraintSize({ minWidth: 50, minHeight: 38 })
                            .padding({ top: 8, bottom: 8, left: 8, right: 12 })
                            .margin({ left: PrefsStore.settings().swapCommentLikeDislike ? 0 : -8 })
                            .borderRadius(Tokens.rSm)
                            .alignItems(VerticalAlign.Center)
                            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                            .onClick(() => {
                              this.onToggleDialogLike(dc, dIdx);
                            })

                            if (!PrefsStore.settings().swapCommentLikeDislike) {
                              Row() {
                                SymbolGlyph(dc.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                                  .fontSize(15.5)
                                  .fontColor([dc.isDisliked === true ? Tokens.accent : Tokens.dim2])
                              }
                              .id('dlg_dislike_btn_' + dc.rpid)
                              .accessibilityText(dc.isDisliked === true ? '取消点踩' : '点踩对话')
                              .constraintSize({ minWidth: 42, minHeight: 38 })
                              .padding({ top: 8, bottom: 8, left: 10, right: 10 })
                              .borderRadius(Tokens.rSm)
                              .justifyContent(FlexAlign.Center)
                              .alignItems(VerticalAlign.Center)
                              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                              .onClick(() => {
                                this.onToggleDialogDislike(dc, dIdx);
                              })
                            }

                            Row({ space: 4 }) {
                              SymbolGlyph($r('sys.symbol.message'))
                                .fontSize(14)
                                .fontColor([Tokens.dim2])
                              Text('回复')
                                .fontSize(12)
                                .fontColor(Tokens.dim2)
                            }
                            .id('dlg_reply_btn_' + dc.rpid)
                            .accessibilityText('回复该对话')
                            .constraintSize({ minWidth: 62, minHeight: 38 })
                            .padding({ top: 8, bottom: 8, left: 10, right: 12 })
                            .borderRadius(Tokens.rSm)
                            .justifyContent(FlexAlign.Center)
                            .alignItems(VerticalAlign.Center)
                            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                            .onClick(() => {
                              Haptics.tap();
                              this.onSelectReplyTarget(dc);
                              this.focusReplyInput();
                            })

                            if (BiliVideoApi.canDeleteComment(dc, this.ownerMid)) {
                              Blank()
                              Row({ space: 3 }) {
                                SymbolGlyph($r('sys.symbol.trash'))
                                  .fontSize(13)
                                  .fontColor([Tokens.dim2])
                                Text('删除')
                                  .fontSize(11.5)
                                  .fontColor(Tokens.dim2)
                              }
                              .id('dlg_comment_delete_btn_' + dc.rpid)
                              .constraintSize({ minHeight: 36 })
                              .padding({ top: 7, bottom: 7, left: 8, right: 6 })
                              .borderRadius(Tokens.rSm)
                              .alignItems(VerticalAlign.Center)
                              .flexShrink(0)
                              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                              .onClick(() => {
                                Haptics.tap();
                                this.onDeleteDialogReply(dc, dIdx);
                              })
                            }
                          }
                          .width('100%')
                          .alignItems(VerticalAlign.Center)
                        }
                        .layoutWeight(1)
                        .alignItems(HorizontalAlign.Start)
                      }
                      .width('100%')
                      .padding({ left: 18, right: 18, top: 6, bottom: 4 })
                      .backgroundColor(this.subDialogAnchorRpid !== '' && dc.rpid === this.subDialogAnchorRpid ? Tokens.accentSoft : Color.Transparent)
                      .alignItems(VerticalAlign.Top)
                      .parallelGesture(
                        LongPressGesture({ repeat: false, duration: 420 })
                          .onAction(() => {
                            if (Format.copyText(dc.content)) {
                              Haptics.success();
                              Toast.ok('已复制对话内容');
                            }
                          })
                      )
                    }
                  }
                }, (dc: CommentItem) => 'dlg_' + dc.rpid + '_' + (dc.isLiked ? '1' : '0') + '_' + (dc.isDisliked === true ? '1' : '0') + '_' + dc.likeCount + '_' + (this.isExpanded('dlg_' + dc.rpid) ? 'e' : 'c') + '_' + (this.isUpCommentFn(dc) ? 'u' : '') + (dc.upLiked === true ? 'l' : '') + '_' + (this.subDialogAnchorRpid === dc.rpid ? 'anc' : '') + '_' + this.aiCommentFilterMode + '_' + (this.unfoldedAiCommentIds.indexOf('dlg_' + dc.rpid) >= 0 ? 'ua' : '') + '_' + (this.isAiFoldedFn(dc, 'dlg_' + dc.rpid) ? ('af' + (dc.aiBotRuleHit === true ? 'r' : '') + (dc.aiBotScore ?? 0) + (dc.aiBotReason ?? '')) : (this.shouldShowAiTag(dc, 'dlg_' + dc.rpid) ? ('at' + (dc.aiBotRuleHit === true ? 'r' : '') + (dc.aiBotScore ?? 0)) : 'an')) + '_' + (BiliVideoApi.canDeleteComment(dc, this.ownerMid) ? 'del' : ''))

                ListItem() {
                  Row() {
                    if (this.subDialogLoadingMore) {
                      LoadingProgress().width(18).height(18).color(Tokens.accent)
                    } else if (!this.subDialogHasMore) {
                      Text(!BiliHttp.hasLoginCookie() && this.subDialogReplies.length >= 20 ? '登录后可加载更多历史对话' : '已显示全部对话')
                        .fontSize(11)
                        .fontColor(Tokens.dim2)
                    }
                  }
                  .width('100%')
                  .height(36)
                  .justifyContent(FlexAlign.Center)
                }
              }
              .layoutWeight(1)
              .width('100%')
              .padding({ bottom: 8 })
              .scrollBar(BarState.Off)
              .edgeEffect(EdgeEffect.None)
              .nestedScroll({
                scrollForward: NestedScrollMode.SELF_FIRST,
                scrollBackward: NestedScrollMode.SELF_FIRST
              })
              .onReachEnd(() => {
                this.onLoadMoreDialog();
              })
            }
          }
          .width('100%')
          .height('100%')
        }
      }
      .layoutWeight(1)
      .width('100%')

      Column({ space: 6 }) {
        if (this.hasReplyTarget) {
          Row({ space: 8 }) {
            Text('正在回复 @' + PrefsStore.formatUpName(this.subReplyTarget.mid, this.subReplyTarget.uname))
              .fontSize(11.5)
              .fontColor(Tokens.accent)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            Text('取消')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
              .padding({ left: 4, right: 4, top: 2, bottom: 2 })
              .flexShrink(0)
              .onClick(() => {
                this.onClearReplyTarget();
              })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
        }
        CommentPicStrip({
          pics: this.subReplyPics,
          uploading: this.subReplyUploading,
          onRemove: (idx: number) => {
            this.onRemovePic(idx);
          },
          onAddMore: () => {
            this.onPickPics();
          }
        })
        if (this.subEmoteOpen) {
          EmotePickerBar({
            onPick: (tok: string) => {
              this.onPickEmote(tok);
            }
          })
        }
        Row({ space: 8 }) {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.face_smiling'))
              .fontSize(18)
              .fontColor([this.subEmoteOpen ? Tokens.accent : Tokens.dim])
          }
          .width(36)
          .height(36)
          .borderRadius(18)
          .backgroundColor(Tokens.surface2)
          .onClick(() => {
            this.onToggleEmote();
          })

          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.picture_on_square'))
              .fontSize(17)
              .fontColor([(this.subReplyPics.length > 0 || this.subReplyUploading) ? Tokens.accent : Tokens.dim])
          }
          .width(36)
          .height(36)
          .borderRadius(18)
          .backgroundColor(this.subReplyPics.length > 0 ? Tokens.accentSoft : Tokens.surface2)
          .onClick(() => {
            this.onPickPics();
          })

          TextArea({
            text: this.subReplyDraft,
            placeholder: this.hasReplyTarget
              ? ('回复 @' + this.subReplyTarget.uname + '...')
              : (this.hasSubRoot ? ('回复 @' + this.subRoot.uname + '...') : '发表回复...')
          })
            .id('player_sub_reply_input')
            .layoutWeight(1)
            .constraintSize({ minHeight: 38, maxHeight: 108 })
            .fontSize(Tokens.fsBody)
            .fontColor(Tokens.fg)
            .placeholderColor(Tokens.dim2)
            .placeholderFont({ size: Tokens.fsBody })
            .backgroundColor(Tokens.surface2)
            .borderRadius(19)
            .padding({ left: 14, right: 14, top: 9, bottom: 9 })
            .enterKeyType(this.commentEnterToSend ? EnterKeyType.Send : EnterKeyType.NEW_LINE)
            .onChange((v: string) => {
              this.onDraftChange(v);
            })
            .onSubmit((enterKey: EnterKeyType) => {
              if (this.commentEnterToSend && enterKey !== EnterKeyType.NEW_LINE) {
                this.onSubmit();
              }
            })

          Text('发送')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accentInk)
            .padding({ left: 14, right: 14, top: 9, bottom: 9 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accent)
            .onClick(() => {
              this.onSubmit();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Bottom)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 20 })
      .border({ width: { top: 0.5 }, color: Tokens.lineSoft })
    }
    .width('100%')
    .height('100%')
  }
}
