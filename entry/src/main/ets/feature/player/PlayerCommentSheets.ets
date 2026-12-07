import { AiCommentFoldBar } from '../../common/AiCommentFoldBar';
import { CommentImageStrip, CommentPicStrip } from '../../common/CommentPicHelper';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { EmotePickerBar, RichEmoteText } from '../../common/RichEmoteText';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { CommentItem, UploadedDynPic } from '../../common/Types';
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

  build() {
    Column({ space: 12 }) {
      Row() {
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

        TextInput({ text: this.commentDraft, placeholder: '发一条友善的评论...' })
          .layoutWeight(1)
          .height(42)
          .fontSize(Tokens.fsBody)
          .fontColor(Tokens.fg)
          .placeholderColor(Tokens.dim2)
          .backgroundColor(Tokens.surface2)
          .borderRadius(Tokens.rPill)
          .padding({ left: 14, right: 14 })
          .defaultFocus(true)
          .onChange((v: string) => {
            this.onDraftChange(v);
          })
          .onSubmit(() => {
            this.onSubmit();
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
      .alignItems(VerticalAlign.Center)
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

  scroller: Scroller = new Scroller();
  isUpCommentFn: (c: CommentItem) => boolean = () => false;
  isAiFoldedFn: (c: CommentItem, key: string) => boolean = () => false;

  onClose: () => void = () => {};
  onUnfoldAi: (key: string) => void = () => {};
  onBlockAiUser: (c: CommentItem) => void = () => {};
  onOpenUpSpace: (c: CommentItem) => void = () => {};
  onToggleExpanded: (key: string) => void = () => {};
  onToggleLike: (c: CommentItem, idx: number) => void = () => {};
  onToggleDislike: (c: CommentItem, idx: number) => void = () => {};
  onSelectReplyTarget: (c: CommentItem) => void = () => {};
  onClearReplyTarget: () => void = () => {};
  onLoadMore: () => void = () => {};
  onRemovePic: (idx: number) => void = () => {};
  onPickPics: () => void = () => {};
  onToggleEmote: () => void = () => {};
  onPickEmote: (tok: string) => void = () => {};
  onDraftChange: (v: string) => void = () => {};
  onSubmit: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  private isExpanded(key: string): boolean {
    return this.expandedCommentIds.indexOf(key) >= 0;
  }

  build() {
    Column({ space: 0 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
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
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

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
      .padding({ left: 18, right: 16, top: 20, bottom: 12 })
      .alignItems(VerticalAlign.Center)
      .border({ width: { bottom: 0.5 }, color: Tokens.lineSoft })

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
        List({ space: 12, scroller: this.scroller }) {
          if ((this.subForceShowRoot || PrefsStore.settings().subReplyShowRoot) && this.hasSubRoot) {
            ListItem() {
              Row({ space: 10 }) {
                Image(this.subRoot.avatar)
                  .width(34).height(34).borderRadius(17).objectFit(ImageFit.Cover).backgroundColor(Tokens.surface2)
                Column({ space: 4 }) {
                  Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
                    Text(PrefsStore.formatUpName(this.subRoot.mid, this.subRoot.uname) + '（楼主）')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .flexShrink(1)
                    if (this.isUpCommentFn(this.subRoot)) {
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
                    if (this.highlightSubRpid !== '' && this.highlightSubRpid === this.subRoot.rpid) {
                      Text('定位评论')
                        .fontSize(9.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.accent)
                        .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                        .borderRadius(4)
                        .backgroundColor(Tokens.accentSoft)
                        .margin({ left: 5 })
                        .flexShrink(0)
                    }
                  }
                  .width('100%')
                  RichEmoteText({
                    content: this.subRoot.content,
                    fontSizeVal: Tokens.fsBody,
                    fontColorVal: Tokens.fg,
                    lineHeightVal: 20
                  })
                  if (this.subRoot.images !== undefined && this.subRoot.images.length > 0) {
                    CommentImageStrip({
                      images: this.subRoot.images,
                      thumbSize: 72,
                      keyPrefix: 'psubr_' + this.subRoot.rpid
                    })
                  }
                }
                .layoutWeight(1).alignItems(HorizontalAlign.Start)
              }
              .width('100%')
              .padding({ left: 18, right: 18, top: 10, bottom: 12 })
              .backgroundColor(this.highlightSubRpid !== '' && this.highlightSubRpid === this.subRoot.rpid ? Tokens.accentSoft : Tokens.surface2)
              .alignItems(VerticalAlign.Top)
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
                      Text(Format.relativeTime(c.ctime))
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
                        ? PrefsStore.settings().commentFoldLines : 0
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

                    if (c.images !== undefined && c.images.length > 0) {
                      CommentImageStrip({
                        images: c.images,
                        thumbSize: 72,
                        keyPrefix: 'psub_' + c.rpid
                      })
                    }

                    Row({ space: 14 }) {
                      if (PrefsStore.settings().swapCommentLikeDislike) {
                        Row() {
                          SymbolGlyph(c.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                            .fontSize(13.5)
                            .fontColor([c.isDisliked === true ? Tokens.accent : Tokens.dim2])
                        }
                        .padding({ top: 4, bottom: 4, left: 2, right: 6 })
                        .onClick(() => {
                          this.onToggleDislike(c, sIdx);
                        })
                      }

                      Row({ space: 4 }) {
                        SymbolGlyph(c.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                          .fontSize(13.5)
                          .fontColor([c.isLiked ? Tokens.accent : Tokens.dim2])
                        Text(c.likeCount > 0 ? Format.count(c.likeCount) : '赞')
                          .fontSize(11)
                          .fontColor(c.isLiked ? Tokens.accent : Tokens.dim2)
                      }
                      .padding({ top: 4, bottom: 4, right: 6 })
                      .onClick(() => {
                        this.onToggleLike(c, sIdx);
                      })

                      if (!PrefsStore.settings().swapCommentLikeDislike) {
                        Row() {
                          SymbolGlyph(c.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                            .fontSize(13.5)
                            .fontColor([c.isDisliked === true ? Tokens.accent : Tokens.dim2])
                        }
                        .padding({ top: 4, bottom: 4, left: 2, right: 6 })
                        .onClick(() => {
                          this.onToggleDislike(c, sIdx);
                        })
                      }

                      Text('回复')
                        .fontSize(11)
                        .fontColor(Tokens.dim2)
                        .padding({ top: 4, bottom: 4, left: 2, right: 6 })
                        .onClick(() => {
                          Haptics.tap();
                          this.onSelectReplyTarget(c);
                        })

                      if (c.location !== '') {
                        Text(c.location.replace('IP属地：', ''))
                          .fontSize(10.5)
                          .fontColor(Tokens.dim2)
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .padding({ left: 18, right: 18, top: 6, bottom: 6 })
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
          }, (c: CommentItem) => c.rpid + '_' + (c.isLiked ? '1' : '0') + '_' + (c.isDisliked === true ? '1' : '0') + '_' + c.likeCount + '_' + (this.isExpanded('sub_' + c.rpid) ? 'e' : 'c') + '_' + (this.isUpCommentFn(c) ? 'u' : '') + (c.upLiked === true ? 'l' : '') + '_' + (this.highlightSubRpid === c.rpid ? 'hl' : '') + '_' + (this.unfoldedAiCommentIds.indexOf('sub_' + c.rpid) >= 0 ? 'ua' : '') + '_' + (this.isAiFoldedFn(c, 'sub_' + c.rpid) ? ('af' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0) + (c.aiBotReason ?? '')) : 'an'))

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
        .padding({ top: 10, bottom: 8 })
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

      Column({ space: 6 }) {
        if (this.hasReplyTarget) {
          Row({ space: 6 }) {
            Text('正在回复 @' + PrefsStore.formatUpName(this.subReplyTarget.mid, this.subReplyTarget.uname))
              .fontSize(11.5)
              .fontColor(Tokens.accent)
            Blank()
            Text('取消')
              .fontSize(11.5)
              .fontColor(Tokens.dim2)
              .onClick(() => {
                this.onClearReplyTarget();
              })
          }
          .width('100%')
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

          TextInput({
            text: this.subReplyDraft,
            placeholder: this.hasReplyTarget
              ? ('回复 @' + this.subReplyTarget.uname + '...')
              : (this.hasSubRoot ? ('回复 @' + this.subRoot.uname + '...') : '发表回复...')
          })
            .layoutWeight(1)
            .height(38)
            .fontSize(Tokens.fsBody)
            .fontColor(Tokens.fg)
            .placeholderColor(Tokens.dim2)
            .backgroundColor(Tokens.surface2)
            .borderRadius(Tokens.rPill)
            .padding({ left: 14, right: 14 })
            .onChange((v: string) => {
              this.onDraftChange(v);
            })
            .onSubmit(() => {
              this.onSubmit();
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
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 20 })
      .border({ width: { top: 0.5 }, color: Tokens.lineSoft })
    }
    .width('100%')
    .height('100%')
  }
}
