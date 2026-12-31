import { AiCommentFoldBar } from '../../common/AiCommentFoldBar';
import { AiCommentTagBadge } from '../../common/AiContentLabel';
import { CachedAvatarImage } from '../../common/CachedAvatarImage';
import { ChargedCommentBadge } from '../../common/ChargedCommentBadge';
import { CommentImageStrip } from '../../common/CommentPicHelper';
import { resolveCommentMentionColor } from '../../common/CommentMentionHelper';
import { FoldableCommentText } from '../../common/FoldableCommentText';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { CommentTimestampBar, shouldBlockSelectableTextMouseScroll } from '../../common/RichEmoteText';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { CommentItem, CommentJumpLink } from '../../common/Types';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import {
  COMMENT_LONG_PRESS_DURATION_MS,
  CommentTapGuardState,
  createCommentTapGuardState,
  markCommentCardTouchDown,
  markCommentCardTouchFinish,
  markCommentLongPressEnd,
  markCommentLongPressStart,
  markCommentTextCopied,
  markCommentTextSelectionChange,
  resetCommentTapGuard,
  resolveCommentCopyToastText,
  shouldEnableCommentTextSelection,
  shouldEnableWholeCommentLongPress
} from '../../core/comment/CommentCopyPolicy';
import {
  buildChargedCommentStateSig,
  isChargedComment,
  resolveChargedCommentBadgeText,
  resolveChargedCommentToastText
} from '../../core/comment/ChargedCommentRules';
import {
  buildCommentExpandToggleId
} from '../../core/comment/CommentExpandTogglePolicy';
import { resolveSubReplyListBottomPadVp } from '../../core/comment/SubReplyInputPolicy';
import {
  FlatCommentSpacingMetrics,
  resolveFlatCommentSpacing
} from '../../core/comment/CommentSpacingPolicy';
import { isCommentByOwner } from '../../core/comment/CommentThreadHelpers';
import { AiCommentGuard } from '../../core/filter/AiCommentGuard';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  SubReplySheetBoxLayout,
  resolveSubReplySheetBoxLayout
} from '../player/PlayerInfoBoxStylePolicy';

/**
 * Story 竖屏评论区「查看对话」时间线视图：
 * - 对齐播放页 `PlayerSubReplySheetView` 对话链语义（所属楼层条、头像时间线竖杠、楼主/UP/LV/UP赞过/AI/当前徽章、
 *   锚点高亮、时间点空降、多图预览、遵循全局 CommentCopyPolicy 的三档长按/自由选字复制、赞/回复/拉黑/删除与分页加载）；
 * - 完整适配 Story 液态玻璃（HDS 深/浅色半透校色）、紧凑小屏与四档评论间距配置。
 */
@Component
export struct StorySubDialogView {
  @Prop hasSubRoot: boolean = false;
  @Prop subRootMid: number = 0;
  @Prop subRootUname: string = '';
  @Prop oid: string = '';
  @Prop ownerMid: number = 0;
  @Prop maxTimestampSec: number = 0;
  @Prop compact: boolean = false;
  @Prop hdsOn: boolean = false;
  @Prop themeDark: boolean = true;
  @Prop subDialogAnchorRpid: string = '';
  @Prop subDialogReplies: CommentItem[] = [];
  @Prop subDialogLoading: boolean = false;
  @Prop subDialogLoadingMore: boolean = false;
  @Prop subDialogHasMore: boolean = false;
  @Prop expandedCommentIds: string[] = [];
  @Prop unfoldedAiCommentIds: string[] = [];
  @Prop lastJumpedKey: string = '';
  @Prop lastJumpedSec: number = -1;

  scroller: Scroller = new Scroller();
  onOpenAuthorSpace: (c: CommentItem) => void = () => {};
  onOpenLink: (link: CommentJumpLink) => void = () => {};
  onTriggerTimestampJump: (key: string, sec: number, label: string) => void = () => {};
  onToggleExpanded: (key: string) => void = () => {};
  onUnfoldAi: (key: string) => void = () => {};
  onBlockAiUser: (c: CommentItem, forceAsk: boolean) => void = () => {};
  onToggleLike: (c: CommentItem, idx: number) => void = () => {};
  onToggleDislike: (c: CommentItem, idx: number) => void = () => {};
  onSelectReplyTarget: (c: CommentItem) => void = () => {};
  onConfirmDelete: (c: CommentItem) => void = () => {};
  onLoadMore: () => void = () => {};

  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('aiCommentFilterMode') aiCommentFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  @StorageLink('aiCommentThreshold') aiCommentThreshold: number = PrefsStore.settings().aiCommentThreshold;
  @StorageLink(StorageKeys.COMMENT_CARD_SPACING) commentCardSpacing: string = PrefsStore.settings().commentCardSpacing;
  @StorageLink(StorageKeys.COMMENT_COPY_MODE) commentCopyMode: string = PrefsStore.settings().commentCopyMode;
  @StorageLink(StorageKeys.SUB_REPLY_INPUT_MODE) subReplyInputMode: string = PrefsStore.settings().subReplyInputMode;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.BOTTOM_INSET) bottomInset: number = 20;

  private readonly subCopyTapGuard: CommentTapGuardState = createCommentTapGuardState();

  aboutToAppear(): void {
    resetCommentTapGuard(this.subCopyTapGuard);
  }

  aboutToDisappear(): void {
    resetCommentTapGuard(this.subCopyTapGuard);
  }

  private dialogSpacing(): FlatCommentSpacingMetrics {
    return resolveFlatCommentSpacing(this.commentCardSpacing, 16, 10, 4, 4, 30, 36, 7);
  }

  private dialogBox(): SubReplySheetBoxLayout {
    return resolveSubReplySheetBoxLayout(this.playerInfoBoxStyle, this.commentCardSpacing, 16, 10, 4, 4, 30, 36, 7);
  }

  private dimColor(): string {
    if (!this.hdsOn) {
      return this.pal.dim;
    }
    return this.themeDark ? '#C8D0DE' : '#454C59';
  }

  private dim2Color(): string {
    if (!this.hdsOn) {
      return this.pal.dim2;
    }
    return this.themeDark ? '#B0BCCE' : '#555D6C';
  }

  private ctrlBg(): ResourceColor {
    if (!this.hdsOn) {
      return this.pal.surface2;
    }
    return this.themeDark ? '#24FFFFFF' : '#9EFFFFFF';
  }

  private dividerColor(): ResourceColor {
    if (!this.hdsOn) {
      return this.pal.lineSoft;
    }
    return this.themeDark ? '#26FFFFFF' : '#240F172A';
  }

  private glassBorder(): BorderOptions {
    if (!this.hdsOn) {
      const none: BorderOptions = { width: 0, color: Color.Transparent };
      return none;
    }
    const rim: BorderOptions = {
      width: 0.5,
      color: this.themeDark ? '#26FFFFFF' : '#CCFFFFFF'
    };
    return rim;
  }

  private isExpanded(key: string): boolean {
    return this.expandedCommentIds.indexOf(key) >= 0;
  }

  private isAiUnfolded(key: string): boolean {
    return this.unfoldedAiCommentIds.indexOf(key) >= 0;
  }

  private isAiFolded(c: CommentItem, key: string): boolean {
    return AiCommentGuard.shouldFold(c, this.aiCommentFilterMode, this.aiCommentThreshold, this.isAiUnfolded(key));
  }

  private shouldShowAiTag(c: CommentItem, key: string): boolean {
    if (this.isAiFolded(c, key) && c.rpid !== this.subDialogAnchorRpid) {
      return false;
    }
    return AiCommentGuard.shouldShowAiTag(c, this.aiCommentFilterMode, this.aiCommentThreshold);
  }

  private isUpComment(c: CommentItem): boolean {
    return isCommentByOwner(c, this.ownerMid);
  }

  build() {
    Column() {
      if (this.subDialogLoading && this.subDialogReplies.length === 0) {
        Column() {
          LoadingProgress().width(28).height(28).color(this.pal.accent)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.subDialogReplies.length === 0) {
        Column({ space: 8 }) {
          Text('暂未找到相关对话')
            .fontSize(Tokens.fsFoot)
            .fontColor(this.dim2Color())
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: this.dialogBox().listSpace, scroller: this.scroller }) {
          if (this.hasSubRoot) {
            ListItem() {
              Row() {
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.message'))
                    .fontSize(12)
                    .fontColor([this.pal.accent])
                  Text('所属楼层：@' + PrefsStore.formatUpName(this.subRootMid, this.subRootUname))
                    .fontSize(11.5)
                    .fontColor(this.dimColor())
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  if (this.subDialogLoading) {
                    LoadingProgress().width(14).height(14).color(this.pal.accent)
                  }
                }
                .width('100%')
                .padding(this.dialogBox().bannerFullBleed
                  ? { left: this.dialogBox().padH, right: this.dialogBox().padH, top: 8, bottom: 8 }
                  : { left: 12, right: 12, top: 8, bottom: 8 })
                .borderRadius(this.dialogBox().bannerFullBleed ? 0 : Tokens.rMd)
                .backgroundColor(this.ctrlBg())
                .border(this.dialogBox().bannerFullBleed
                  ? { width: { bottom: 0.5 }, color: this.dividerColor() }
                  : this.glassBorder())
                .alignItems(VerticalAlign.Center)
              }
              .width('100%')
              .padding(this.dialogBox().bannerFullBleed
                ? { left: 0, right: 0, top: 0, bottom: 0 }
                : { left: this.compact ? 14 : 16, right: this.compact ? 14 : 16, top: 8, bottom: 2 })
            }
          }

          ForEach(this.subDialogReplies, (dc: CommentItem, dIdx: number) => {
            ListItem() {
              if (this.isAiFolded(dc, 'sdlg_' + dc.rpid) && dc.rpid !== this.subDialogAnchorRpid) {
                Row() {
                  AiCommentFoldBar({
                    reason: dc.aiBotReason ?? '',
                    score: dc.aiBotScore ?? 0,
                    isRuleHit: dc.aiBotRuleHit === true,
                    canBlock: dc.mid > 0,
                    compact: true,
                    onExpand: () => { this.onUnfoldAi('sdlg_' + dc.rpid); },
                    onBlock: () => { this.onBlockAiUser(dc, false); }
                  })
                }
                .width('100%')
                .padding({
                  left: this.dialogBox().padH,
                  right: this.dialogBox().padH,
                  top: this.dialogBox().continuous ? 6 : 2,
                  bottom: this.dialogBox().continuous ? 6 : 2
                })
                .border(this.dialogBox().showBottomDivider
                  ? { width: { bottom: 0.5 }, color: this.dividerColor() }
                  : { width: 0, color: Color.Transparent })
              } else {
                Row({ space: this.dialogBox().rowGap }) {
                  Column({ space: 4 }) {
                    CachedAvatarImage({
                      srcUrl: dc.avatar,
                      avatarSize: this.dialogBox().avatarSize,
                      officialVerify: dc.officialVerify ?? -1,
                      onTap: () => {
                        this.onOpenAuthorSpace(dc);
                      }
                    })
                    if (dIdx < this.subDialogReplies.length - 1) {
                      Row()
                        .width(2)
                        .height(22)
                        .borderRadius(1)
                        .backgroundColor(this.dividerColor())
                    }
                  }
                  .alignItems(HorizontalAlign.Center)

                  Column({ space: this.dialogBox().contentGap }) {
                    Row({ space: 6 }) {
                      Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
                        Text(PrefsStore.formatUpName(dc.mid, dc.uname))
                          .fontSize(Tokens.fsCaption)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.dimColor())
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .flexShrink(1)
                          .onClick(() => {
                            this.onOpenAuthorSpace(dc);
                          })
                        if (this.hasSubRoot && dc.mid > 0 && dc.mid === this.subRootMid) {
                          Text('楼主')
                            .fontSize(9.5)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(this.pal.accent)
                            .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                            .borderRadius(4)
                            .backgroundColor(this.pal.accentSoft)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (this.isUpComment(dc)) {
                          Text('UP')
                            .fontSize(9.5)
                            .fontWeight(FontWeight.Bold)
                            .fontColor('#FFFFFF')
                            .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                            .borderRadius(4)
                            .backgroundColor(this.pal.accent)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (dc.level > 0) {
                          Text('LV' + dc.level)
                            .fontSize(9.5)
                            .fontColor('#FFFFFF')
                            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(this.pal.levelBg)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (dc.upLiked === true) {
                          Text('UP赞过')
                            .fontSize(9.5)
                            .fontColor(this.pal.accent)
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(this.pal.accentSoft)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (this.shouldShowAiTag(dc, 'sdlg_' + dc.rpid)) {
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
                            .fontColor(this.pal.accent)
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(this.pal.accentSoft)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                      }
                      .layoutWeight(1)
                      Text(Format.relativeTime(dc.ctime) + (dc.location !== '' ? (' · ' + dc.location.replace('IP属地：', '')) : ''))
                        .fontSize(10.5)
                        .fontColor(this.dim2Color())
                        .maxLines(1)
                        .flexShrink(0)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    if (isChargedComment(dc)) {
                      ChargedCommentBadge({
                        label: resolveChargedCommentBadgeText(dc, false),
                        toastHint: resolveChargedCommentToastText(dc),
                        forceGlass: this.hdsOn,
                        badgeId: 'story_dlg_charged_badge_' + dc.rpid
                      })
                    }

                    FoldableCommentText({
                      content: dc.content,
                      fontSizeVal: Tokens.fsBody,
                      fontColorVal: this.pal.fg,
                      lineHeightVal: 20,
                      enableLinks: true,
                      mentionColorVal: resolveCommentMentionColor(this.themeDark, this.pal.accent),
                      jumpLinks: dc.jumpLinks ?? [],
                      enableTimestamps: true,
                      maxTimestampSec: this.maxTimestampSec,
                      copyable: shouldEnableCommentTextSelection(this.commentCopyMode),
                      expanded: this.isExpanded('sdlg_' + dc.rpid),
                      sceneKey: 'story_dlg',
                      toggleId: buildCommentExpandToggleId('story_dlg', dc.rpid),
                      compactToggle: this.compact,
                      copyTapGuard: this.subCopyTapGuard,
                      onToggleExpanded: () => {
                        this.onToggleExpanded('sdlg_' + dc.rpid);
                      },
                      onSelectionActiveChange: (active: boolean) => {
                        markCommentTextSelectionChange(this.subCopyTapGuard, active, Date.now());
                      },
                      onCopyText: (_copied: string) => {
                        markCommentTextCopied(this.subCopyTapGuard, Date.now());
                      },
                      onLinkClick: (link: CommentJumpLink) => {
                        this.onOpenLink(link);
                      },
                      onTimestampClick: (sec: number, label: string) => {
                        this.onTriggerTimestampJump(this.oid + '_dlg_' + dc.rpid, sec, label);
                      }
                    })

                    if (Format.extractTimestampSec(dc.content, this.maxTimestampSec) >= 0) {
                      CommentTimestampBar({
                        content: dc.content,
                        maxDurationSec: this.maxTimestampSec,
                        compact: true,
                        externalActiveSec: this.lastJumpedKey === (this.oid + '_dlg_' + dc.rpid) ? this.lastJumpedSec : -1,
                        onJump: (sec: number, label: string) => {
                          this.onTriggerTimestampJump(this.oid + '_dlg_' + dc.rpid, sec, label);
                        }
                      })
                    }

                    if (dc.images !== undefined && dc.images.length > 0) {
                      CommentImageStrip({
                        images: dc.images,
                        thumbSize: 70,
                        keyPrefix: 'sdlgimg_' + dc.rpid
                      })
                    }

                    Row({ space: 4 }) {
                      if (PrefsStore.settings().swapCommentLikeDislike) {
                        Row() {
                          SymbolGlyph(dc.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                            .fontSize(15.5)
                            .fontColor([dc.isDisliked === true ? this.pal.accent : this.dim2Color()])
                        }
                        .id('story_dlg_dislike_btn_' + dc.rpid)
                        .accessibilityText(dc.isDisliked === true ? '取消点踩' : '点踩对话')
                        .constraintSize({ minWidth: 40, minHeight: this.dialogSpacing().actionMinHeight })
                        .padding({ top: this.dialogSpacing().actionPadV, bottom: this.dialogSpacing().actionPadV, left: 9, right: 9 })
                        .margin({ left: -8 })
                        .borderRadius(Tokens.rSm)
                        .justifyContent(FlexAlign.Center)
                        .alignItems(VerticalAlign.Center)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          this.onToggleDislike(dc, dIdx);
                        })
                      }

                      Row({ space: 4 }) {
                        SymbolGlyph(dc.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                          .fontSize(15.5)
                          .fontColor([dc.isLiked ? this.pal.accent : this.dim2Color()])
                        Text(dc.likeCount > 0 ? Format.count(dc.likeCount) : '赞')
                          .fontSize(12)
                          .fontWeight(dc.isLiked ? FontWeight.Medium : FontWeight.Normal)
                          .fontColor(dc.isLiked ? this.pal.accent : this.dim2Color())
                      }
                      .id('story_dlg_like_btn_' + dc.rpid)
                      .accessibilityText(dc.isLiked ? '取消点赞' : '点赞对话')
                      .constraintSize({ minWidth: 50, minHeight: this.dialogSpacing().actionMinHeight })
                      .padding({ top: this.dialogSpacing().actionPadV, bottom: this.dialogSpacing().actionPadV, left: 8, right: 12 })
                      .margin({ left: PrefsStore.settings().swapCommentLikeDislike ? 0 : -8 })
                      .borderRadius(Tokens.rSm)
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        this.onToggleLike(dc, dIdx);
                      })

                      if (!PrefsStore.settings().swapCommentLikeDislike) {
                        Row() {
                          SymbolGlyph(dc.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                            .fontSize(15.5)
                            .fontColor([dc.isDisliked === true ? this.pal.accent : this.dim2Color()])
                        }
                        .id('story_dlg_dislike_btn_' + dc.rpid)
                        .accessibilityText(dc.isDisliked === true ? '取消点踩' : '点踩对话')
                        .constraintSize({ minWidth: 40, minHeight: this.dialogSpacing().actionMinHeight })
                        .padding({ top: this.dialogSpacing().actionPadV, bottom: this.dialogSpacing().actionPadV, left: 9, right: 9 })
                        .borderRadius(Tokens.rSm)
                        .justifyContent(FlexAlign.Center)
                        .alignItems(VerticalAlign.Center)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          this.onToggleDislike(dc, dIdx);
                        })
                      }

                      Row({ space: 4 }) {
                        SymbolGlyph($r('sys.symbol.message'))
                          .fontSize(14)
                          .fontColor([this.dim2Color()])
                        Text('回复')
                          .fontSize(12)
                          .fontColor(this.dim2Color())
                      }
                      .id('story_dlg_reply_btn_' + dc.rpid)
                      .accessibilityText('回复该对话')
                      .constraintSize({ minWidth: 60, minHeight: this.dialogSpacing().actionMinHeight })
                      .padding({ top: this.dialogSpacing().actionPadV, bottom: this.dialogSpacing().actionPadV, left: 10, right: 12 })
                      .borderRadius(Tokens.rSm)
                      .justifyContent(FlexAlign.Center)
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        Haptics.tap();
                        this.onSelectReplyTarget(dc);
                      })

                      if ((dc.mid > 0 && dc.mid !== BiliHttp.cookieMid()) ||
                        BiliVideoApi.canDeleteComment(dc, this.ownerMid)) {
                        Blank()
                      }

                      if (dc.mid > 0 && dc.mid !== BiliHttp.cookieMid()) {
                        Stack({ alignContent: Alignment.Center }) {
                          SymbolGlyph($r('sys.symbol.nosign'))
                            .fontSize(13)
                            .fontColor([this.dim2Color()])
                        }
                        .id('story_dlg_block_btn_' + dc.rpid)
                        .accessibilityText('拉黑该用户')
                        .constraintSize({ minWidth: 30, minHeight: this.dialogSpacing().secondaryActionMinHeight })
                        .padding({ top: this.dialogSpacing().secondaryActionPadV, bottom: this.dialogSpacing().secondaryActionPadV, left: 6, right: 6 })
                        .borderRadius(Tokens.rSm)
                        .flexShrink(0)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          Haptics.tap();
                          this.onBlockAiUser(dc, true);
                        })
                      }

                      if (BiliVideoApi.canDeleteComment(dc, this.ownerMid)) {
                        Row({ space: 2 }) {
                          SymbolGlyph($r('sys.symbol.trash'))
                            .fontSize(12.5)
                            .fontColor([this.dim2Color()])
                          Text('删除')
                            .fontSize(11.5)
                            .fontColor(this.dim2Color())
                        }
                        .id('story_dlg_delete_btn_' + dc.rpid)
                        .constraintSize({ minHeight: this.dialogSpacing().secondaryActionMinHeight })
                        .padding({ top: this.dialogSpacing().secondaryActionPadV, bottom: this.dialogSpacing().secondaryActionPadV, left: 8, right: 6 })
                        .borderRadius(Tokens.rSm)
                        .alignItems(VerticalAlign.Center)
                        .flexShrink(0)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          this.onConfirmDelete(dc);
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
                .padding({
                  left: this.dialogBox().padH,
                  right: this.dialogBox().padH,
                  top: this.dialogBox().padTop,
                  bottom: this.dialogBox().padBottom
                })
                .backgroundColor(this.subDialogAnchorRpid !== '' && dc.rpid === this.subDialogAnchorRpid ? this.pal.accentSoft : Color.Transparent)
                .border(this.dialogBox().showBottomDivider
                  ? { width: { bottom: 0.5 }, color: this.dividerColor() }
                  : { width: 0, color: Color.Transparent })
                .alignItems(VerticalAlign.Top)
                .onTouch((ev: TouchEvent) => {
                  if (ev.type === TouchType.Down) {
                    markCommentCardTouchDown(this.subCopyTapGuard);
                  } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
                    markCommentCardTouchFinish(this.subCopyTapGuard, Date.now());
                  }
                })
                .onGestureRecognizerJudgeBegin((_ev: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult => {
                  if (!current.isBuiltIn() && current.getType() === GestureControl.GestureType.LONG_PRESS_GESTURE) {
                    return shouldEnableWholeCommentLongPress(this.commentCopyMode)
                      ? GestureJudgeResult.CONTINUE
                      : GestureJudgeResult.REJECT;
                  }
                  return GestureJudgeResult.CONTINUE;
                })
                .parallelGesture(
                  LongPressGesture({ repeat: false, duration: COMMENT_LONG_PRESS_DURATION_MS })
                    .onAction(() => {
                      if (!shouldEnableWholeCommentLongPress(this.commentCopyMode)) {
                        return;
                      }
                      markCommentLongPressStart(this.subCopyTapGuard, Date.now());
                      if (Format.copyText(dc.content)) {
                        Haptics.success();
                        Toast.ok(resolveCommentCopyToastText('dialog'));
                      }
                    })
                    .onActionCancel(() => {
                      markCommentLongPressEnd(this.subCopyTapGuard, Date.now());
                    })
                )
              }
            }
          }, (dc: CommentItem) => 'sdlg_' + dc.rpid + '_' + (dc.isLiked ? '1' : '0') + '_' + (dc.isDisliked === true ? '1' : '0') + '_' + dc.likeCount + '_' + (this.isExpanded('sdlg_' + dc.rpid) ? 'e' : 'c') + '_' + (this.isUpComment(dc) ? 'u' : '') + (dc.upLiked === true ? 'l' : '') + buildChargedCommentStateSig(dc) + '_' + (this.subDialogAnchorRpid === dc.rpid ? 'anc' : '') + '_' + (this.subDialogReplies.length > 0 && this.subDialogReplies[this.subDialogReplies.length - 1].rpid === dc.rpid ? 'end' : 'ln') + '_' + this.aiCommentFilterMode + '_' + (this.isAiUnfolded('sdlg_' + dc.rpid) ? 'ua' : '') + '_' + (this.isAiFolded(dc, 'sdlg_' + dc.rpid) ? ('af' + (dc.aiBotRuleHit === true ? 'r' : '') + (dc.aiBotScore ?? 0) + (dc.aiBotReason ?? '')) : (this.shouldShowAiTag(dc, 'sdlg_' + dc.rpid) ? ('at' + (dc.aiBotRuleHit === true ? 'r' : '') + (dc.aiBotScore ?? 0)) : 'an')) + '_' + (BiliVideoApi.canDeleteComment(dc, this.ownerMid) ? 'del' : ''))

          ListItem() {
            Column() {
              Row() {
                if (this.subDialogLoadingMore) {
                  LoadingProgress().width(18).height(18).color(this.pal.accent)
                } else if (!this.subDialogHasMore) {
                  Text(!BiliHttp.hasLoginCookie() && !PrefsStore.settings().guestFullComments && this.subDialogReplies.length >= 20
                    ? '登录后可加载更多历史对话'
                    : '已显示全部对话')
                    .fontSize(11)
                    .fontColor(this.dim2Color())
                } else {
                  Text('上滑加载更多对话')
                    .fontSize(11)
                    .fontColor(this.dim2Color())
                }
              }
              .width('100%')
              .height(36)
              .justifyContent(FlexAlign.Center)
            }
            .width('100%')
            .padding({ bottom: resolveSubReplyListBottomPadVp(this.subReplyInputMode, this.compact, this.bottomInset) })
          }
        }
        .id('story_sub_dialog_list')
        .layoutWeight(1)
        .width('100%')
        .cachedCount(6)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .nestedScroll({
          scrollForward: NestedScrollMode.SELF_FIRST,
          scrollBackward: NestedScrollMode.SELF_FIRST
        })
        .onWillScroll((_scrollOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): ScrollResult | void => {
          if (shouldBlockSelectableTextMouseScroll(scrollSource)) {
            return { offsetRemain: 0 };
          }
          return undefined;
        })
        .onReachEnd(() => {
          this.onLoadMore();
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
