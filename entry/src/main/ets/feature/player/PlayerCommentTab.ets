import { AiCommentFoldBar } from '../../common/AiCommentFoldBar';
import { AiCommentTagBadge } from '../../common/AiContentLabel';
import { ArrayDataSource } from '../../common/ArrayDataSource';
import { CachedAvatarImage } from '../../common/CachedAvatarImage';
import { ChargedCommentBadge } from '../../common/ChargedCommentBadge';
import { CommentBottomTriggerBar } from '../../common/CommentBottomTriggerBar';
import { CommentImageStrip } from '../../common/CommentPicHelper';
import { FoldableCommentText } from '../../common/FoldableCommentText';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { CommentTimestampBar, shouldBlockSelectableTextMouseScroll } from '../../common/RichEmoteText';
import { SubReplyPreviewCard } from '../../common/SubReplyPreviewCard';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { CommentItem, CommentJumpLink } from '../../common/Types';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import {
  MAIN_COMMENT_INPUT_DEFAULT,
  resolvePlayerCommentFooterHeightVp,
  shouldShowPlayerCommentBottomBar
} from '../../core/comment/MainCommentInputPolicy';
import {
  PlayerCommentSpacingMetrics,
  resolvePlayerCommentSpacing
} from '../../core/comment/CommentSpacingPolicy';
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
  shouldBlockCommentCardTap,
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
import {
  buildStableCommentRowIds,
  buildSubReplyPreviewStateSig,
  deduplicateRowKeys
} from '../../core/comment/CommentThreadHelpers';
import { AiCommentGuard } from '../../core/filter/AiCommentGuard';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { HomeRcmdCache } from '../../core/storage/HomeRcmdCache';
import {
  PlayerCommentBoxLayout,
  resolveCommentChipRadius,
  resolvePlayerCommentBoxLayout
} from './PlayerInfoBoxStylePolicy';
import { PlayerPanelDataStore } from './PlayerPanelDataStore';
import {
  capturePlayerCommentScrollSnapshot,
  clonePlayerCommentScrollSnapshot,
  computePlayerCommentScrollRefineDeltaVp,
  createPlayerCommentScrollState,
  PlayerCommentScrollRestoreTarget,
  PlayerCommentScrollSnapshot,
  PlayerCommentScrollState,
  resolvePlayerCommentScrollRestoreTarget
} from './PlayerCommentHistoryCache';
import { resolveCommentListCachedCount } from './PlayerHistorySwitchPolicy';

interface PlayerCommentRow {
  item: CommentItem;
  index: number;
  stableId: string;
  key: string;
  aiFolded: boolean;
  isExpanded: boolean;
  isUp: boolean;
  hasUpReplied: boolean;
  canDelete: boolean;
  canBlock: boolean;
  hasTimestamps: boolean;
  timeLocText: string;
}

const EMPTY_PLAYER_COMMENT_ITEM: CommentItem = {
  rpid: '', oid: '', type: 1, mid: 0, uname: '', avatar: '', level: 0,
  content: '', ctime: 0, likeCount: 0, replyCount: 0, isLiked: false,
  isUpOwner: false, isTop: false, location: '', subReplies: []
};

const EMPTY_PLAYER_COMMENT_ROW: PlayerCommentRow = {
  item: EMPTY_PLAYER_COMMENT_ITEM,
  index: 0,
  stableId: '',
  key: '',
  aiFolded: false,
  isExpanded: false,
  isUp: false,
  hasUpReplied: false,
  canDelete: false,
  canBlock: false,
  hasTimestamps: false,
  timeLocText: ''
};

/** 播放页主评论区 AI 折叠行复用组件（@Reusable 消除快滑销毁重建开销） */
@Reusable
@Component
struct PlayerCommentFoldRowCard {
  @Prop row: PlayerCommentRow = EMPTY_PLAYER_COMMENT_ROW;
  @Prop foldBarOuterPadH: number = 0;
  @Prop foldBarOuterPadV: number = 0;
  @Prop showBottomDivider: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  onUnfold: (rpid: string) => void = () => {};
  onBlock: (c: CommentItem) => void = () => {};

  aboutToReuse(params: Record<string, Object>): void {
    const nextRow: PlayerCommentRow | undefined = params['row'] as PlayerCommentRow | undefined;
    if (nextRow !== undefined) {
      this.row = nextRow;
    }
    const nextPadH: number | undefined = params['foldBarOuterPadH'] as number | undefined;
    if (nextPadH !== undefined) {
      this.foldBarOuterPadH = nextPadH;
    }
    const nextPadV: number | undefined = params['foldBarOuterPadV'] as number | undefined;
    if (nextPadV !== undefined) {
      this.foldBarOuterPadV = nextPadV;
    }
    const nextDiv: boolean | undefined = params['showBottomDivider'] as boolean | undefined;
    if (nextDiv !== undefined) {
      this.showBottomDivider = nextDiv;
    }
  }

  build() {
    Row() {
      AiCommentFoldBar({
        reason: this.row.item.aiBotReason ?? '',
        score: this.row.item.aiBotScore ?? 0,
        isRuleHit: this.row.item.aiBotRuleHit === true,
        canBlock: this.row.item.mid > 0,
        onExpand: () => {
          this.onUnfold(this.row.item.rpid);
        },
        onBlock: () => {
          this.onBlock(this.row.item);
        }
      })
    }
    .width('100%')
    .padding({
      left: this.foldBarOuterPadH,
      right: this.foldBarOuterPadH,
      top: this.foldBarOuterPadV,
      bottom: this.foldBarOuterPadV
    })
    .border(this.showBottomDivider
      ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
      : { width: 0, color: Color.Transparent })
  }
}

/**
 * 播放页主评论区单条评论复用组件（@Reusable）：
 * - 配合 LazyForEach + reuseId('pcmt_row') 与稳定无闭包回调，快速上下滑屏时直接复用既有 ArkUI 节点树；
 * - 规避每行重复调用 spacingMetrics / boxLayout / PrefsStore.settings() 与整树销毁重建，稳定 120Hz 评论滑动帧率。
 */
@Reusable
@Component
struct PlayerCommentRowCard {
  @Prop row: PlayerCommentRow = EMPTY_PLAYER_COMMENT_ROW;
  @Prop officialVerify: number = -1;
  @Prop isLive: boolean = false;
  @Prop isCompactSplit: boolean = false;
  @Prop isCompactHeight: boolean = false;
  @Prop isShortPanel: boolean = false;
  @Prop videoDurationSec: number = 0;
  @Prop ownerMid: number = 0;
  @Prop highlightMainRpid: string = '';
  @Prop aiCommentFilterMode: string = 'off';
  @Prop aiCommentThreshold: number = 0;
  @Prop lastJumpedSecForRow: number = -1;
  @Prop swapLikeDislike: boolean = false;
  @Prop boxLayoutVal: PlayerCommentBoxLayout = resolvePlayerCommentBoxLayout('card', 'standard', false, false, Tokens.pagePad);
  @Prop spacingVal: PlayerCommentSpacingMetrics = resolvePlayerCommentSpacing('standard', false, false, Tokens.pagePad);

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink(StorageKeys.COMMENT_COPY_MODE) commentCopyMode: string = PrefsStore.settings().commentCopyMode;
  @State private likeAnimArmed: boolean = false;

  copyTapGuard: CommentTapGuardState = createCommentTapGuardState();
  isUpCommentFn: (c: CommentItem) => boolean = () => false;
  onOpenUpSpace: (c: CommentItem) => void = () => {};
  onOpenCommentLink: (link: CommentJumpLink) => void = () => {};
  onToggleCommentExpanded: (rpid: string) => void = () => {};
  onTriggerTimestampJump: (rpid: string, sec: number, label: string) => void = () => {};
  onLikeComment: (c: CommentItem, cIdx: number) => void = () => {};
  onDislikeComment: (c: CommentItem, cIdx: number) => void = () => {};
  onDeleteComment: (c: CommentItem, cIdx: number) => void = () => {};
  onBlockCommentUser: (c: CommentItem) => void = () => {};
  onOpenSubRepliesRow: (row: PlayerCommentRow, targetSub?: CommentItem) => void = () => {};
  onTapCommentCard: (c: CommentItem) => void = () => {};
  onLongPressCopyComment: (c: CommentItem) => void = () => {};
  onTextSelectionActiveChange: (active: boolean) => void = () => {};

  aboutToReuse(params: Record<string, Object>): void {
    const nextRow: PlayerCommentRow | undefined = params['row'] as PlayerCommentRow | undefined;
    if (nextRow !== undefined) {
      this.row = nextRow;
    }
    const nextVerify: number | undefined = params['officialVerify'] as number | undefined;
    if (nextVerify !== undefined) {
      this.officialVerify = nextVerify;
    }
    const nextOwner: number | undefined = params['ownerMid'] as number | undefined;
    if (nextOwner !== undefined && this.ownerMid !== nextOwner) {
      this.ownerMid = nextOwner;
    }
    const nextHighlight: string | undefined = params['highlightMainRpid'] as string | undefined;
    if (nextHighlight !== undefined && this.highlightMainRpid !== nextHighlight) {
      this.highlightMainRpid = nextHighlight;
    }
    const nextAiMode: string | undefined = params['aiCommentFilterMode'] as string | undefined;
    if (nextAiMode !== undefined && this.aiCommentFilterMode !== nextAiMode) {
      this.aiCommentFilterMode = nextAiMode;
    }
    const nextAiTh: number | undefined = params['aiCommentThreshold'] as number | undefined;
    if (nextAiTh !== undefined && this.aiCommentThreshold !== nextAiTh) {
      this.aiCommentThreshold = nextAiTh;
    }
    const nextJump: number | undefined = params['lastJumpedSecForRow'] as number | undefined;
    if (nextJump !== undefined) {
      this.lastJumpedSecForRow = nextJump;
    }
    const nextSwap: boolean | undefined = params['swapLikeDislike'] as boolean | undefined;
    if (nextSwap !== undefined && this.swapLikeDislike !== nextSwap) {
      this.swapLikeDislike = nextSwap;
    }
    const nextBox: PlayerCommentBoxLayout | undefined = params['boxLayoutVal'] as PlayerCommentBoxLayout | undefined;
    if (nextBox !== undefined && this.boxLayoutVal !== nextBox) {
      this.boxLayoutVal = nextBox;
    }
    const nextSp: PlayerCommentSpacingMetrics | undefined = params['spacingVal'] as PlayerCommentSpacingMetrics | undefined;
    if (nextSp !== undefined && this.spacingVal !== nextSp) {
      this.spacingVal = nextSp;
    }
    if (this.likeAnimArmed) {
      this.likeAnimArmed = false;
    }
  }

  private itemBg(): ResourceColor {
    const highlighted: boolean = this.highlightMainRpid !== '' && this.row.item.rpid === this.highlightMainRpid;
    if (!this.boxLayoutVal.showCardChrome) {
      return highlighted ? this.pal.accentTintCard : Color.Transparent;
    }
    return Mat.cardBg(this.hdsOn, this.pal);
  }

  private itemBorder(): BorderOptions {
    const highlighted: boolean = this.highlightMainRpid !== '' && this.row.item.rpid === this.highlightMainRpid;
    if (!this.boxLayoutVal.showCardChrome) {
      return {
        width: { bottom: 0.5 },
        color: highlighted ? this.pal.accent : this.pal.lineSoft
      };
    }
    return highlighted
      ? { width: 1.2, color: this.pal.accent }
      : Mat.cardBorder(this.hdsOn, this.pal);
  }

  build() {
    Row({ space: this.spacingVal.rowGap }) {
      CachedAvatarImage({
        srcUrl: this.row.item.avatar,
        avatarSize: this.spacingVal.avatarSize,
        officialVerify: this.officialVerify,
        onTap: () => {
          if (this.row.item.mid > 0) {
            Haptics.tap();
            this.onOpenUpSpace(this.row.item);
          }
        }
      })
      Column({ space: this.spacingVal.contentGap }) {
        Row({ space: 6 }) {
          Row() {
            Text(PrefsStore.formatUpName(this.row.item.mid, this.row.item.uname))
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.dim)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .flexShrink(1)
              .onClick(() => {
                if (this.row.item.mid > 0) {
                  Haptics.tap();
                  this.onOpenUpSpace(this.row.item);
                }
              })
            if (this.row.isUp) {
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
            if (this.row.item.level > 0) {
              Text('LV' + this.row.item.level)
                .fontSize(9)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFFFFF')
                .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                .borderRadius(4)
                .backgroundColor(this.pal.levelBg)
                .margin({ left: 5 })
                .flexShrink(0)
            }
            if (this.row.item.isTop) {
              Text('置顶')
                .fontSize(9.5)
                .fontColor(this.pal.accent)
                .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                .borderRadius(4)
                .backgroundColor(this.pal.accentSoft)
                .margin({ left: 5 })
                .flexShrink(0)
            }
            if (this.row.item.upLiked === true) {
              Text('UP赞过')
                .fontSize(9.5)
                .fontColor(this.pal.accent)
                .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                .borderRadius(4)
                .backgroundColor(this.pal.accentSoft)
                .margin({ left: 5 })
                .flexShrink(0)
            }
            if (this.highlightMainRpid !== '' && this.row.item.rpid === this.highlightMainRpid) {
              Text('定位评论')
                .fontSize(9.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                .borderRadius(4)
                .backgroundColor(this.pal.accentSoft)
                .margin({ left: 5 })
                .flexShrink(0)
            }
            if (AiCommentGuard.shouldShowAiTag(this.row.item, this.aiCommentFilterMode, this.aiCommentThreshold)) {
              AiCommentTagBadge({
                reason: this.row.item.aiBotReason ?? '',
                score: this.row.item.aiBotScore ?? 0,
                isRuleHit: this.row.item.aiBotRuleHit === true
              })
            }
          }
          .alignItems(VerticalAlign.Center)
          .layoutWeight(1)
          Text(this.row.timeLocText)
            .fontSize(10.5)
            .fontColor(this.pal.dim2)
            .maxLines(1)
            .flexShrink(0)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (isChargedComment(this.row.item)) {
          ChargedCommentBadge({
            label: resolveChargedCommentBadgeText(this.row.item, false),
            toastHint: resolveChargedCommentToastText(this.row.item),
            badgeId: 'player_comment_charged_badge_' + this.row.item.rpid
          })
        }

        FoldableCommentText({
          content: this.row.item.content,
          fontSizeVal: Tokens.fsBody,
          fontColorVal: this.pal.fg,
          lineHeightVal: 20,
          enableLinks: true,
          jumpLinks: this.row.item.jumpLinks ?? [],
          enableTimestamps: !this.isLive,
          maxTimestampSec: this.videoDurationSec,
          copyable: shouldEnableCommentTextSelection(this.commentCopyMode),
          expanded: this.row.isExpanded,
          sceneKey: 'player_main',
          toggleId: buildCommentExpandToggleId('player_main', this.row.item.rpid),
          compactToggle: this.isCompactSplit || this.isCompactHeight || this.isShortPanel,
          copyTapGuard: this.copyTapGuard,
          onToggleExpanded: () => {
            this.onToggleCommentExpanded(this.row.item.rpid);
          },
          onSelectionActiveChange: (active: boolean) => {
            markCommentTextSelectionChange(this.copyTapGuard, active, Date.now());
            this.onTextSelectionActiveChange(active);
          },
          onCopyText: (_copied: string) => {
            markCommentTextCopied(this.copyTapGuard, Date.now());
            this.onTextSelectionActiveChange(false);
          },
          onLinkClick: (link: CommentJumpLink) => {
            this.onOpenCommentLink(link);
          },
          onTimestampClick: (sec: number, label: string) => {
            if (!this.isLive) {
              this.onTriggerTimestampJump(this.row.item.rpid, sec, label);
            }
          }
        })

        if (this.row.hasTimestamps) {
          CommentTimestampBar({
            content: this.row.item.content,
            maxDurationSec: this.videoDurationSec,
            externalActiveSec: this.lastJumpedSecForRow,
            onJump: (sec: number, label: string) => {
              this.onTriggerTimestampJump(this.row.item.rpid, sec, label);
            }
          })
        }

        if (this.row.item.images !== undefined && this.row.item.images.length > 0) {
          CommentImageStrip({
            images: this.row.item.images,
            thumbSize: 84,
            keyPrefix: 'pcmt_' + this.row.item.rpid
          })
        }

        Row({ space: 2 }) {
          if (this.swapLikeDislike) {
            Row() {
              SymbolGlyph(this.row.item.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                .fontSize(15.5)
                .fontColor([this.row.item.isDisliked === true ? this.pal.accent : this.pal.dim2])
            }
            .id('comment_dislike_btn_' + this.row.item.rpid)
            .accessibilityText(this.row.item.isDisliked === true ? '取消点踩' : '点踩评论')
            .constraintSize({ minWidth: 34, minHeight: this.spacingVal.actionMinHeight })
            .padding({ left: 7, right: 7, top: this.spacingVal.actionPadV, bottom: this.spacingVal.actionPadV })
            .margin({ left: -8 })
            .borderRadius(Tokens.rSm)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => {
              this.onDislikeComment(this.row.item, this.row.index);
            })
          }

          Row({ space: 4 }) {
            SymbolGlyph(this.row.item.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
              .fontSize(15.5)
              .fontColor([this.row.item.isLiked ? this.pal.accent : this.pal.dim2])
            Text(this.row.item.likeCount > 0 ? Format.count(this.row.item.likeCount) : '赞')
              .fontSize(12)
              .fontWeight(this.row.item.isLiked ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.row.item.isLiked ? this.pal.accent : this.pal.dim2)
              .contentTransition(this.likeAnimArmed ? Motion.numTransitionIfPos(this.row.item.likeCount) : undefined)
          }
          .id('comment_like_btn_' + this.row.item.rpid)
          .accessibilityText(this.row.item.isLiked ? '取消点赞' : '点赞评论')
          .constraintSize({ minWidth: 50, minHeight: this.spacingVal.actionMinHeight })
          .padding({ left: 8, right: 10, top: this.spacingVal.actionPadV, bottom: this.spacingVal.actionPadV })
          .margin({ left: this.swapLikeDislike ? 0 : -8 })
          .borderRadius(Tokens.rSm)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            this.likeAnimArmed = true;
            this.onLikeComment(this.row.item, this.row.index);
          })

          if (!this.swapLikeDislike) {
            Row() {
              SymbolGlyph(this.row.item.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                .fontSize(15.5)
                .fontColor([this.row.item.isDisliked === true ? this.pal.accent : this.pal.dim2])
            }
            .id('comment_dislike_btn_' + this.row.item.rpid)
            .accessibilityText(this.row.item.isDisliked === true ? '取消点踩' : '点踩评论')
            .constraintSize({ minWidth: 34, minHeight: this.spacingVal.actionMinHeight })
            .padding({ left: 7, right: 7, top: this.spacingVal.actionPadV, bottom: this.spacingVal.actionPadV })
            .borderRadius(Tokens.rSm)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => {
              this.onDislikeComment(this.row.item, this.row.index);
            })
          }

          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.message'))
              .fontSize(14)
              .fontColor([this.pal.dim2])
            Text('回复')
              .fontSize(12)
              .fontColor(this.pal.dim2)
          }
          .id('comment_reply_btn_' + this.row.item.rpid)
          .accessibilityText('回复该评论')
          .constraintSize({ minWidth: 48, minHeight: this.spacingVal.actionMinHeight })
          .padding({ left: 6, right: 6, top: this.spacingVal.actionPadV, bottom: this.spacingVal.actionPadV })
          .borderRadius(Tokens.rSm)
          .justifyContent(FlexAlign.Center)
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            this.onOpenSubRepliesRow(this.row);
          })

          if (this.row.canBlock || this.row.canDelete) {
            Blank()
          }

          if (this.row.canBlock) {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.nosign'))
                .fontSize(13.5)
                .fontColor([this.pal.dim2])
            }
            .id('comment_block_btn_' + this.row.item.rpid)
            .accessibilityText('拉黑该用户')
            .constraintSize({ minWidth: 28, minHeight: this.spacingVal.actionMinHeight })
            .padding({ left: 5, right: 4, top: this.spacingVal.actionPadV, bottom: this.spacingVal.actionPadV })
            .borderRadius(Tokens.rSm)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => {
              Haptics.tap();
              this.onBlockCommentUser(this.row.item);
            })
          }

          if (this.row.canDelete) {
            Row({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.trash'))
                .fontSize(13)
                .fontColor([this.pal.dim2])
              Text('删除')
                .fontSize(11.5)
                .fontColor(this.pal.dim2)
            }
            .id('comment_delete_btn_' + this.row.item.rpid)
            .constraintSize({ minHeight: this.spacingVal.actionMinHeight })
            .padding({ left: 8, right: 6, top: this.spacingVal.actionPadV, bottom: this.spacingVal.actionPadV })
            .borderRadius(Tokens.rSm)
            .alignItems(VerticalAlign.Center)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
            .onClick(() => {
              this.onDeleteComment(this.row.item, this.row.index);
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        if (this.row.item.replyCount > 0 || this.row.item.subReplies.length > 0) {
          SubReplyPreviewCard({
            rootRpid: this.row.item.rpid,
            subReplies: this.row.item.subReplies,
            replyCount: this.row.item.replyCount,
            upReplied: this.row.hasUpReplied,
            ownerMid: this.ownerMid,
            idPrefix: 'comment',
            compact: this.isCompactSplit || this.isCompactHeight || this.isShortPanel,
            isUpCommentFn: this.isUpCommentFn,
            onOpenSubReplies: (targetSub?: CommentItem) => {
              this.onOpenSubRepliesRow(this.row, targetSub);
            },
            onLinkClick: this.onOpenCommentLink
          })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .alignItems(VerticalAlign.Top)
    .padding({
      left: this.boxLayoutVal.itemPadH,
      right: this.boxLayoutVal.itemPadH,
      top: this.boxLayoutVal.itemPadTop,
      bottom: this.boxLayoutVal.itemPadBottom
    })
    .borderRadius(this.boxLayoutVal.itemRadius)
    .backgroundColor(this.itemBg())
    .border(this.itemBorder())
    .onTouch((ev: TouchEvent) => {
      if (ev.type === TouchType.Down) {
        markCommentCardTouchDown(this.copyTapGuard);
      } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
        markCommentCardTouchFinish(this.copyTapGuard, Date.now());
      }
    })
    .onClick(() => {
      if (shouldBlockCommentCardTap(this.copyTapGuard, Date.now())) {
        return;
      }
      this.onTapCommentCard(this.row.item);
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
          markCommentLongPressStart(this.copyTapGuard, Date.now());
          this.onLongPressCopyComment(this.row.item);
        })
        .onActionCancel(() => {
          markCommentLongPressEnd(this.copyTapGuard, Date.now());
        })
    )
  }
}

/** 播放页评论区排序与快捷操作条（按热度 / 按时间 / 记笔记 / 矮屏写评论） */
@Component
export struct PlayerCommentSortBarView {
  @Prop insideList: boolean = false;
  @Prop isCompactSplit: boolean = false;
  @Prop isCompactHeight: boolean = false;
  @Prop isShortPanel: boolean = false;
  @Prop isLive: boolean = false;
  @Prop commentSortMode: number = 3;
  @Prop videoCollapsed: boolean = false;
  @Prop canToggleVideoCollapse: boolean = false;

  onSelectSort: (mode: number) => void = () => {};
  onOpenNoteSheet: () => void = () => {};
  onOpenCommentCompose: () => void = () => {};
  onToggleVideoCollapse: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.COMMENT_CARD_SPACING) commentCardSpacing: string = PrefsStore.settings().commentCardSpacing;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private sortBarLayout(): PlayerCommentBoxLayout {
    return resolvePlayerCommentBoxLayout(
      this.playerInfoBoxStyle,
      this.commentCardSpacing,
      this.isCompactSplit,
      this.isCompactHeight || this.isShortPanel,
      Tokens.pagePad
    );
  }

  private sortChipRadius(): number {
    return resolveCommentChipRadius(this.playerInfoBoxStyle);
  }

  build() {
    Row({ space: 6 }) {
      Row({ space: this.isCompactSplit ? 4 : 6 }) {
        Text('按热度')
          .fontSize(this.isCompactSplit ? 11 : 11.5)
          .maxFontScale(1.15)
          .maxLines(1)
          .fontWeight(this.commentSortMode === 3 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.commentSortMode === 3 ? this.pal.accent : this.pal.dim2)
          .padding({ left: this.isCompactSplit ? 8 : 10, right: this.isCompactSplit ? 8 : 10, top: 4, bottom: 4 })
          .borderRadius(this.sortChipRadius())
          .backgroundColor(this.commentSortMode === 3 ? this.pal.accentSoft : this.pal.surface2)
          .flexShrink(0)
          .onClick(() => {
            if (this.commentSortMode !== 3) {
              Haptics.tick();
              this.onSelectSort(3);
            }
          })
        Text('按时间')
          .fontSize(this.isCompactSplit ? 11 : 11.5)
          .maxFontScale(1.15)
          .maxLines(1)
          .fontWeight(this.commentSortMode === 2 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.commentSortMode === 2 ? this.pal.accent : this.pal.dim2)
          .padding({ left: this.isCompactSplit ? 8 : 10, right: this.isCompactSplit ? 8 : 10, top: 4, bottom: 4 })
          .borderRadius(this.sortChipRadius())
          .backgroundColor(this.commentSortMode === 2 ? this.pal.accentSoft : this.pal.surface2)
          .flexShrink(0)
          .onClick(() => {
            if (this.commentSortMode !== 2) {
              Haptics.tick();
              this.onSelectSort(2);
            }
          })
      }
      .flexShrink(0)
      .alignItems(VerticalAlign.Center)

      Blank()

      if (!this.isLive || this.isCompactHeight) {
        Row({ space: this.isCompactSplit ? 4 : 6 }) {
          if (!this.isLive && this.canToggleVideoCollapse) {
            Row({ space: 3 }) {
              SymbolGlyph(this.videoCollapsed ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_up'))
                .fontSize(this.isCompactSplit ? 11.5 : 12)
                .maxFontScale(1.15)
                .fontColor([(this.videoCollapsed || this.isShortPanel) ? this.pal.accent : this.pal.dim])
              if (!this.isCompactSplit) {
                Text(this.videoCollapsed ? '展开视频' : '收起视频')
                  .fontSize((this.isCompactHeight || this.isShortPanel) ? 11 : 11.5)
                  .maxFontScale(1.15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor((this.videoCollapsed || this.isShortPanel) ? this.pal.accent : this.pal.dim)
                  .maxLines(1)
              }
            }
            .id('player_comment_toggle_video_btn')
            .width(this.isCompactSplit ? 24 : undefined)
            .height(this.isCompactSplit ? 24 : undefined)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .padding(this.isCompactSplit
              ? 0
              : { left: 8, right: 9, top: 4, bottom: 4 })
            .borderRadius(this.sortChipRadius())
            .backgroundColor((this.videoCollapsed || this.isShortPanel) ? this.pal.accentSoft : this.pal.surface2)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .accessibilityText(this.videoCollapsed ? '展开视频窗口' : '收起视频增大评论区')
            .onClick(() => {
              Haptics.tap();
              this.onToggleVideoCollapse();
            })
          }

          if (!this.isLive) {
            Row({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.square_and_pencil'))
                .fontSize(this.isCompactSplit ? 11.5 : 12)
                .maxFontScale(1.15)
                .fontColor([this.pal.accent])
              if (!this.isCompactSplit) {
                Text('记笔记')
                  .fontSize((this.isCompactHeight || this.isShortPanel) ? 11 : 11.5)
                  .maxFontScale(1.15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accent)
                  .maxLines(1)
              }
            }
            .width(this.isCompactSplit ? 24 : undefined)
            .height(this.isCompactSplit ? 24 : undefined)
            .justifyContent(FlexAlign.Center)
            .alignItems(VerticalAlign.Center)
            .padding(this.isCompactSplit
              ? 0
              : { left: 8, right: 9, top: 4, bottom: 4 })
            .borderRadius(this.sortChipRadius())
            .backgroundColor(this.pal.accentSoft)
            .flexShrink(0)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .accessibilityText('记笔记')
            .onClick(() => {
              Haptics.tap();
              this.onOpenNoteSheet();
            })
          }

          if (this.isCompactHeight) {
            Row({ space: 3 }) {
              SymbolGlyph($r('sys.symbol.square_and_pencil'))
                .fontSize(11.5)
                .maxFontScale(1.15)
                .fontColor([this.pal.accent])
              Text('写评论')
                .fontSize(11)
                .maxFontScale(1.15)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .maxLines(1)
            }
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(this.sortChipRadius())
            .backgroundColor(this.pal.accentSoft)
            .flexShrink(0)
            .alignItems(VerticalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.tap();
              this.onOpenCommentCompose();
            })
          }
        }
        .flexShrink(0)
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding(this.insideList
      ? {
          left: this.sortBarLayout().continuous ? this.sortBarLayout().sortBarPadH : 0,
          right: this.sortBarLayout().continuous ? this.sortBarLayout().sortBarPadH : 0,
          top: this.sortBarLayout().continuous ? 6 : 2,
          bottom: this.sortBarLayout().continuous ? 6 : 2
        }
      : {
          left: this.sortBarLayout().sortBarPadH,
          right: this.sortBarLayout().sortBarPadH,
          top: this.isCompactHeight ? 5 : 8,
          bottom: this.sortBarLayout().sortBarBottomDivider ? 7 : 4
        })
    .border(this.sortBarLayout().sortBarBottomDivider
      ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
      : { width: 0, color: Color.Transparent })
  }
}

/** 播放页主评论区 Tab（排序条、空态/错态/筛选态、AI 折叠、图片评论、时间轴空降、赞踩与楼中楼入口） */
@Component
export struct PlayerCommentTabView {
  @Prop @Watch('syncCommentsSource') isLive: boolean = false;
  @Prop isCompactSplit: boolean = false;
  @Prop isCompactHeight: boolean = false;
  @Prop isShortPanel: boolean = false;
  @Prop scrollableSortBar: boolean = false;
  @Prop isPanelImmersive: boolean = false;
  @Prop videoCollapsed: boolean = false;
  @Prop canToggleVideoCollapse: boolean = false;
  @Prop contentTopPad: number = 0;
  @Prop bottomInset: number = 0;
  @Prop preloadReady: boolean = true;
  @Prop isTabActive: boolean = true;

  @Prop commentOid: string = '';
  @Prop commentSortMode: number = 3;
  @Prop commentsLoading: boolean = false;
  @Prop @Watch('syncCommentsSource') commentsDataRev: number = 0;
  @Prop @Watch('onScrollRestoreSeqChange') scrollRestoreSeq: number = 0;
  @Prop commentClosed: boolean = false;
  @Prop commentLoadError: string = '';
  @Prop commentFilteredOutCount: number = 0;
  @Prop commentHasMore: boolean = true;
  @Prop commentLoadingMore: boolean = false;
  @Prop commentServerTotal: number = 0;
  @Prop detailReplyCount: number = 0;
  @Prop @Watch('syncCommentsSource') highlightMainRpid: string = '';
  @Prop @Watch('syncCommentsSource') aiCommentFilterMode: string = 'off';
  @Prop @Watch('syncCommentsSource') aiCommentThreshold: number = 0;
  @Prop @Watch('syncCommentsSource') ownerMid: number = 0;
  @Prop @Watch('syncCommentsSource') videoDurationSec: number = 0;
  @Prop commentDraft: string = '';
  @Prop commentPicCount: number = 0;
  @Prop bottomBarTranslateY: number = 0;

  panelData: PlayerPanelDataStore = new PlayerPanelDataStore();
  scroller: Scroller = new Scroller();
  scrollState: PlayerCommentScrollState = createPlayerCommentScrollState();
  isUpCommentFn: (c: CommentItem) => boolean = () => false;

  onSelectSort: (mode: number) => void = () => {};
  onOpenNoteSheet: () => void = () => {};
  onOpenCommentCompose: () => void = () => {};
  onOpenCommentEmote: () => void = () => {};
  onOpenCommentPic: () => void = () => {};
  onToggleVideoCollapse: () => void = () => {};
  onReloadComments: () => void = () => {};
  onLoadMoreComments: () => void = () => {};
  onOpenFilterSettings: () => void = () => {};
  onUnfoldAiComment: (rpid: string) => void = () => {};
  onBlockAiCommentUser: (c: CommentItem) => void = () => {};
  onBlockCommentUser: (c: CommentItem) => void = () => {};
  onOpenUpSpace: (c: CommentItem) => void = () => {};
  onOpenCommentLink: (link: CommentJumpLink) => void = () => {};
  onToggleCommentExpanded: (rpid: string) => void = () => {};
  onJumpTimestamp: (sec: number, label?: string) => void = () => {};
  onLikeComment: (c: CommentItem, cIdx: number) => void = () => {};
  onDislikeComment: (c: CommentItem, cIdx: number) => void = () => {};
  onDeleteComment: (c: CommentItem, cIdx: number) => void = () => {};
  onOpenSubReplies: (c: CommentItem, targetSub?: CommentItem) => void = () => {};
  onTapCommentCard: (c: CommentItem) => void = () => {};
  onLongPressCopyComment: (c: CommentItem) => void = () => {};
  onTextSelectionActiveChange: (active: boolean) => void = () => {};
  onListTouch: (ev: TouchEvent) => void = () => {};
  onListWillScroll: (scrollOffset: number, scrollSource: ScrollSource) => void = () => {};
  shouldBlockScrollForStageDrag: (scrollOffset: number, scrollSource: ScrollSource) => boolean = () => false;
  onListReachStart: () => void = () => {};
  onListScrollStop: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink(StorageKeys.COMMENT_CARD_SPACING) commentCardSpacing: string = PrefsStore.settings().commentCardSpacing;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.COMMENT_COPY_MODE) commentCopyMode: string = PrefsStore.settings().commentCopyMode;
  @StorageLink(StorageKeys.MAIN_COMMENT_INPUT_MODE) mainCommentInputMode: string = MAIN_COMMENT_INPUT_DEFAULT;
  @State private lastJumpedRpid: string = '';
  @State private lastJumpedSec: number = -1;
  private commentSource: ArrayDataSource<PlayerCommentRow> = new ArrayDataSource<PlayerCommentRow>();
  private readonly copyTapGuard: CommentTapGuardState = createCommentTapGuardState();
  private disposed: boolean = false;
  private scrollRestoreTimer: number = -1;
  private programmaticRestoreUntilMs: number = 0;
  private cachedBoxStyle: string = '';
  private cachedBoxSpacing: string = '';
  private cachedBoxCompactSplit: boolean = false;
  private cachedBoxCompactOrShort: boolean = false;
  private cachedBoxVal: PlayerCommentBoxLayout | null = null;
  private cachedSpMode: string = '';
  private cachedSpCompactSplit: boolean = false;
  private cachedSpCompactOrShort: boolean = false;
  private cachedSpVal: PlayerCommentSpacingMetrics | null = null;
  private readonly cbTriggerTimestampJump: (rpid: string, sec: number, label: string) => void =
    (rpid: string, sec: number, label: string): void => {
      this.triggerTimestampJump(rpid, sec, label);
    };
  private readonly cbOpenSubRepliesRow: (row: PlayerCommentRow, targetSub?: CommentItem) => void =
    (row: PlayerCommentRow, targetSub?: CommentItem): void => {
      this.onOpenSubReplies(row.item, targetSub);
    };

  private boxLayout(): PlayerCommentBoxLayout {
    const compactOrShort: boolean = this.isCompactHeight || this.isShortPanel;
    if (this.cachedBoxVal !== null &&
      this.cachedBoxStyle === this.playerInfoBoxStyle &&
      this.cachedBoxSpacing === this.commentCardSpacing &&
      this.cachedBoxCompactSplit === this.isCompactSplit &&
      this.cachedBoxCompactOrShort === compactOrShort) {
      return this.cachedBoxVal;
    }
    const next: PlayerCommentBoxLayout = resolvePlayerCommentBoxLayout(
      this.playerInfoBoxStyle,
      this.commentCardSpacing,
      this.isCompactSplit,
      compactOrShort,
      Tokens.pagePad
    );
    this.cachedBoxStyle = this.playerInfoBoxStyle;
    this.cachedBoxSpacing = this.commentCardSpacing;
    this.cachedBoxCompactSplit = this.isCompactSplit;
    this.cachedBoxCompactOrShort = compactOrShort;
    this.cachedBoxVal = next;
    return next;
  }

  private spacingMetrics(): PlayerCommentSpacingMetrics {
    const compactOrShort: boolean = this.isCompactHeight || this.isShortPanel;
    if (this.cachedSpVal !== null &&
      this.cachedSpMode === this.commentCardSpacing &&
      this.cachedSpCompactSplit === this.isCompactSplit &&
      this.cachedSpCompactOrShort === compactOrShort) {
      return this.cachedSpVal;
    }
    const next: PlayerCommentSpacingMetrics = resolvePlayerCommentSpacing(
      this.commentCardSpacing,
      this.isCompactSplit,
      compactOrShort,
      Tokens.pagePad
    );
    this.cachedSpMode = this.commentCardSpacing;
    this.cachedSpCompactSplit = this.isCompactSplit;
    this.cachedSpCompactOrShort = compactOrShort;
    this.cachedSpVal = next;
    return next;
  }

  private commentItemBg(rpid: string): ResourceColor {
    const highlighted: boolean = this.highlightMainRpid !== '' && rpid === this.highlightMainRpid;
    if (!this.boxLayout().showCardChrome) {
      return highlighted ? this.pal.accentTintCard : Color.Transparent;
    }
    return Mat.cardBg(this.hdsOn, this.pal);
  }

  private commentItemBorder(rpid: string): BorderOptions {
    const highlighted: boolean = this.highlightMainRpid !== '' && rpid === this.highlightMainRpid;
    if (!this.boxLayout().showCardChrome) {
      return {
        width: { bottom: 0.5 },
        color: highlighted ? this.pal.accent : this.pal.lineSoft
      };
    }
    return highlighted
      ? { width: 1.2, color: this.pal.accent }
      : Mat.cardBorder(this.hdsOn, this.pal);
  }

  aboutToAppear(): void {
    this.disposed = false;
    resetCommentTapGuard(this.copyTapGuard);
    this.syncCommentsSource();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    HomeRcmdCache.setExternalScrollActive('player_comment_tab', false);
    this.clearScrollRestoreTimer();
    this.scrollState.listViewportH = 0;
    resetCommentTapGuard(this.copyTapGuard);
    this.onTextSelectionActiveChange(false);
  }

  private clearScrollRestoreTimer(): void {
    if (this.scrollRestoreTimer >= 0) {
      clearTimeout(this.scrollRestoreTimer);
      this.scrollRestoreTimer = -1;
    }
  }

  private cancelPendingScrollRestore(): void {
    this.clearScrollRestoreTimer();
    this.scrollState.pendingRestore = null;
  }

  private currentContentStartOffset(): number {
    return this.isPanelImmersive ? this.contentTopPad : 0;
  }

  private currentLeadingItemCount(): number {
    return this.usesScrollableSortBar() ? 1 : 0;
  }

  private resolveScrollRestoreTarget(): PlayerCommentScrollRestoreTarget {
    return resolvePlayerCommentScrollRestoreTarget(
      this.scrollState.pendingRestore,
      this.commentOid,
      this.commentSortMode,
      this.panelData.comments,
      this.currentLeadingItemCount(),
      true
    );
  }

  private resolveInitialListIndex(): number {
    const target: PlayerCommentScrollRestoreTarget = this.resolveScrollRestoreTarget();
    return target.shouldRestore ? target.targetIndex : 0;
  }

  private armProgrammaticRestoreGuard(): void {
    this.programmaticRestoreUntilMs = Date.now() + 220;
  }

  private scheduleScrollRestoreRetry(viewportH: number, attempt: number, delayMs: number = 32): void {
    this.clearScrollRestoreTimer();
    this.scrollRestoreTimer = setTimeout(() => {
      this.scrollRestoreTimer = -1;
      this.tryRestoreScroll(viewportH, attempt);
    }, delayMs);
  }

  private triggerPendingScrollRestoreIfReady(): void {
    if (this.disposed || this.commentsLoading || !this.isTabActive ||
      this.scrollState.pendingRestore === null || this.scrollState.listViewportH <= 0 ||
      this.panelData.comments.length === 0) {
      return;
    }
    this.scheduleScrollRestoreRetry(this.scrollState.listViewportH, 0, 16);
  }

  private onScrollRestoreSeqChange(): void {
    this.triggerPendingScrollRestoreIfReady();
  }

  private tryRestoreScroll(viewportH: number, attempt: number): void {
    if (this.disposed || this.commentsLoading || !this.isTabActive || viewportH <= 0) {
      return;
    }
    const pending: PlayerCommentScrollSnapshot | null = this.scrollState.pendingRestore;
    if (pending === null) {
      return;
    }
    const target: PlayerCommentScrollRestoreTarget = this.resolveScrollRestoreTarget();
    if (!target.shouldRestore) {
      this.scrollState.pendingRestore = null;
      return;
    }
    const startOff: number = this.currentContentStartOffset();
    let hasCurRect: boolean = false;
    let curTopY: number = 0;
    let curHeight: number = 0;
    try {
      const rect: RectResult = this.scroller.getItemRect(target.targetIndex);
      if (rect !== undefined && rect !== null && Number.isFinite(rect.height) && rect.height > 0 && Number.isFinite(rect.y)) {
        hasCurRect = true;
        curTopY = rect.y;
        curHeight = rect.height;
      }
    } catch (_e) {
    }
    const curNormTopY: number = curTopY - startOff;
    const farOffTop: boolean = hasCurRect && target.targetIndex > 0 &&
      (curNormTopY > Math.max(32, curHeight * 0.5) ||
        (target.hasItemTopY && Math.abs(curNormTopY - target.itemTopY) > Math.max(curHeight, viewportH)));
    if (!hasCurRect || farOffTop) {
      if (attempt < 6) {
        this.armProgrammaticRestoreGuard();
        try {
          this.scroller.scrollToIndex(target.targetIndex, false, ScrollAlign.START);
        } catch (_se) {
        }
        this.scheduleScrollRestoreRetry(viewportH, attempt + 1, 32);
      } else {
        this.armProgrammaticRestoreGuard();
        if (target.targetIndex > 0) {
          try {
            this.scroller.scrollToIndex(target.targetIndex, false, ScrollAlign.START);
          } catch (_se) {
          }
        } else if (target.fallbackYOffset > 1) {
          try {
            this.scroller.scrollTo({ xOffset: 0, yOffset: target.fallbackYOffset - startOff, animation: false });
          } catch (_se) {
          }
        }
        this.scrollState.liveStartIndex = target.targetIndex;
        this.scrollState.lastCaptured = clonePlayerCommentScrollSnapshot(pending);
        this.scrollState.pendingRestore = null;
      }
      return;
    }
    if (target.hasItemTopY) {
      const deltaVp: number = computePlayerCommentScrollRefineDeltaVp(curTopY, target.itemTopY, curHeight, viewportH, startOff);
      if (deltaVp !== 0) {
        this.armProgrammaticRestoreGuard();
        try {
          this.scroller.scrollBy(0, deltaVp);
        } catch (_se) {
        }
      }
    } else if (target.targetIndex === 0 && target.fallbackYOffset > 1) {
      this.armProgrammaticRestoreGuard();
      try {
        this.scroller.scrollTo({ xOffset: 0, yOffset: target.fallbackYOffset - startOff, animation: false });
      } catch (_se) {
      }
    }
    this.scrollState.liveStartIndex = target.targetIndex;
    this.scrollState.lastCaptured = clonePlayerCommentScrollSnapshot(pending);
    this.scrollState.pendingRestore = null;
  }

  private refreshLiveCapturedScroll(): void {
    if (this.disposed || this.scrollState.pendingRestore !== null || this.scrollState.listViewportH <= 0) {
      return;
    }
    if (this.commentOid === '' || this.panelData.comments.length === 0) {
      this.scrollState.lastCaptured = null;
      return;
    }
    const startIdx: number = this.scrollState.liveStartIndex;
    const startOff: number = this.currentContentStartOffset();
    let hasItemTopY: boolean = false;
    let rawItemTopY: number = 0;
    let rawYOffset: number = 0;
    try {
      const off = this.scroller.currentOffset();
      if (off !== undefined && off !== null && Number.isFinite(off.yOffset)) {
        rawYOffset = off.yOffset;
      }
    } catch (_e) {
    }
    try {
      const rect: RectResult = this.scroller.getItemRect(startIdx);
      if (rect !== undefined && rect !== null && Number.isFinite(rect.height) && rect.height > 0 && Number.isFinite(rect.y)) {
        hasItemTopY = true;
        rawItemTopY = rect.y;
      }
    } catch (_e) {
    }
    this.scrollState.lastCaptured = capturePlayerCommentScrollSnapshot(
      this.commentOid,
      this.commentSortMode,
      this.panelData.comments,
      this.currentLeadingItemCount(),
      startIdx,
      hasItemTopY,
      rawItemTopY,
      rawYOffset,
      startOff
    );
  }

  private commentsList(): CommentItem[] {
    return this.commentsDataRev >= 0 ? this.panelData.comments : this.panelData.comments;
  }

  private syncCommentsSource(): void {
    const src: CommentItem[] = this.panelData.comments;
    const expandedSet: Set<string> = new Set<string>(this.panelData.expandedCommentIds);
    const unfoldedSet: Set<string> = new Set<string>(this.panelData.unfoldedAiCommentIds);
    const cookieMid: number = BiliHttp.cookieMid();
    const rawKeys: string[] = new Array<string>(src.length);
    const aiFoldedArr: boolean[] = new Array<boolean>(src.length);
    const expandedArr: boolean[] = new Array<boolean>(src.length);
    const isUpArr: boolean[] = new Array<boolean>(src.length);
    const upRepliedArr: boolean[] = new Array<boolean>(src.length);
    const canDeleteArr: boolean[] = new Array<boolean>(src.length);
    const canBlockArr: boolean[] = new Array<boolean>(src.length);
    const hasTsArr: boolean[] = new Array<boolean>(src.length);
    const timeLocArr: string[] = new Array<string>(src.length);
    for (let i = 0; i < src.length; i++) {
      const c: CommentItem = src[i];
      const expanded: boolean = expandedSet.has(c.rpid);
      const isUp: boolean = this.isUpCommentFn(c);
      const upReplied: boolean = this.hasUpReplied(c);
      const aiFolded: boolean = AiCommentGuard.shouldFold(
        c,
        this.aiCommentFilterMode,
        this.aiCommentThreshold,
        unfoldedSet.has(c.rpid)
      );
      const canDelete: boolean = BiliVideoApi.canDeleteComment(c, this.ownerMid);
      const canBlock: boolean = c.mid > 0 && c.mid !== cookieMid;
      const hasTs: boolean = !this.isLive && Format.extractTimestampSec(c.content, this.videoDurationSec) >= 0;
      const locText: string = c.location !== '' ? (' · ' + c.location.replace('IP属地：', '')) : '';
      aiFoldedArr[i] = aiFolded;
      expandedArr[i] = expanded;
      isUpArr[i] = isUp;
      upRepliedArr[i] = upReplied;
      canDeleteArr[i] = canDelete;
      canBlockArr[i] = canBlock;
      hasTsArr[i] = hasTs;
      timeLocArr[i] = Format.relativeTime(c.ctime) + locText;
      rawKeys[i] = c.oid + '_' + c.rpid + '_' +
        (c.isLiked ? '1' : '0') + '_' +
        (c.isDisliked === true ? '1' : '0') + '_' +
        c.likeCount + '_' + c.replyCount + '_' +
        (expanded ? 'e' : 'c') + '_' +
        (isUp ? 'u' : '') + (c.upLiked === true ? 'l' : '') + (upReplied ? 'r' : '') + buildChargedCommentStateSig(c) + '_' +
        (this.highlightMainRpid === c.rpid ? 'hl' : '') + '_' +
        this.aiCommentFilterMode + '_' +
        (aiFolded
          ? ('af' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0) + (c.aiBotReason ?? ''))
          : (AiCommentGuard.shouldShowAiTag(c, this.aiCommentFilterMode, this.aiCommentThreshold)
            ? ('at' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0))
            : 'an')) + '_' +
        this.ownerMid + '_' +
        (canDelete ? 'del' : '') + '_' +
        (hasTs ? 'ts' : '') + '_' +
        buildSubReplyPreviewStateSig(c.subReplies, this.aiCommentFilterMode, this.aiCommentThreshold);
    }
    const stableIds: string[] = buildStableCommentRowIds(src);
    const uniqueKeys: string[] = deduplicateRowKeys(rawKeys);
    const rows: PlayerCommentRow[] = new Array<PlayerCommentRow>(src.length);
    for (let i = 0; i < src.length; i++) {
      rows[i] = {
        item: src[i],
        index: i,
        stableId: stableIds[i],
        key: uniqueKeys[i],
        aiFolded: aiFoldedArr[i],
        isExpanded: expandedArr[i],
        isUp: isUpArr[i],
        hasUpReplied: upRepliedArr[i],
        canDelete: canDeleteArr[i],
        canBlock: canBlockArr[i],
        hasTimestamps: hasTsArr[i],
        timeLocText: timeLocArr[i]
      };
    }
    this.commentSource.sync(
      rows,
      (row: PlayerCommentRow) => row.stableId,
      (a: PlayerCommentRow, b: PlayerCommentRow) =>
        a.key === b.key && a.index === b.index && a.item === b.item && a.hasTimestamps === b.hasTimestamps
    );
    this.triggerPendingScrollRestoreIfReady();
  }

  private triggerTimestampJump(rpid: string, sec: number, label: string): void {
    this.lastJumpedRpid = rpid;
    this.lastJumpedSec = sec;
    this.onJumpTimestamp(sec, label);
  }

  private isExpanded(rpid: string): boolean {
    return this.panelData.expandedCommentIds.indexOf(rpid) >= 0;
  }

  private isAiFolded(c: CommentItem, key: string): boolean {
    return AiCommentGuard.shouldFold(
      c,
      this.aiCommentFilterMode,
      this.aiCommentThreshold,
      this.panelData.unfoldedAiCommentIds.indexOf(key) >= 0
    );
  }

  private usesScrollableSortBar(): boolean {
    return this.scrollableSortBar;
  }

  private hasUpReplied(c: CommentItem): boolean {
    if (c.upReplied === true) {
      return true;
    }
    for (let i = 0; i < c.subReplies.length; i++) {
      if (this.isUpCommentFn(c.subReplies[i])) {
        return true;
      }
    }
    return false;
  }

  build() {
    Column() {
      // 常规屏与折叠屏展开态双栏右栏固定排序栏；极矮屏/单栏短外屏有评论时纳入列表首项随正文滚动；开启沉浸光感时移至悬浮顶栏（大肥鱼净化已收纳至播放工具箱）
      if (!this.isPanelImmersive && (!this.usesScrollableSortBar() || this.commentsLoading || this.commentsList().length === 0)) {
        PlayerCommentSortBarView({
          insideList: false,
          isCompactSplit: this.isCompactSplit,
          isCompactHeight: this.isCompactHeight,
          isShortPanel: this.isShortPanel,
          isLive: this.isLive,
          commentSortMode: this.commentSortMode,
          videoCollapsed: this.videoCollapsed,
          canToggleVideoCollapse: this.canToggleVideoCollapse,
          onSelectSort: (mode: number) => {
            this.onSelectSort(mode);
          },
          onOpenNoteSheet: () => {
            this.onOpenNoteSheet();
          },
          onOpenCommentCompose: () => {
            this.onOpenCommentCompose();
          },
          onToggleVideoCollapse: () => {
            this.onToggleVideoCollapse();
          }
        })
      }

      if (this.commentsLoading) {
        Column() {
          LoadingProgress().width(28).height(28).color(this.pal.accent)
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ top: this.isPanelImmersive ? this.contentTopPad : 0 })
        .justifyContent(FlexAlign.Center)
      } else if (this.commentsList().length === 0) {
        Column({ space: 10 }) {
          if (this.commentClosed) {
            Text('该视频已关闭评论区')
              .fontSize(Tokens.fsFoot)
              .fontColor(this.pal.dim2)
          } else if (this.commentLoadError !== '') {
            Text('评论加载失败：' + this.commentLoadError)
              .fontSize(Tokens.fsFoot)
              .fontColor(this.pal.dim)
              .textAlign(TextAlign.Center)
              .padding({ left: 24, right: 24 })
            Text('重新加载')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accentInk)
              .padding({ left: 16, right: 16, top: 7, bottom: 7 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.pal.accent)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => {
                Haptics.tap();
                this.onReloadComments();
              })
          } else if (this.commentFilteredOutCount > 0) {
            Text('当前页 ' + this.commentFilteredOutCount + ' 条评论已被筛选规则隐藏')
              .fontSize(Tokens.fsFoot)
              .fontColor(this.pal.dim)
              .textAlign(TextAlign.Center)
              .padding({ left: 24, right: 24 })
            Row({ space: 10 }) {
              if (this.commentHasMore) {
                Text(this.commentLoadingMore ? '加载中...' : '加载下一页')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.pal.accentInk)
                  .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.pal.accent)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    Haptics.tap();
                    this.onLoadMoreComments();
                  })
              }
              Text('调整筛选')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  Haptics.tap();
                  this.onOpenFilterSettings();
                })
            }
          } else {
            Text('暂无评论，来抢个沙发')
              .fontSize(Tokens.fsFoot)
              .fontColor(this.pal.dim2)
            if (this.detailReplyCount > 0) {
              Text('刷新评论')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.accent)
                .padding({ left: 14, right: 14, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.pal.accentSoft)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  Haptics.tap();
                  this.onReloadComments();
                })
            }
          }
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ top: this.isPanelImmersive ? this.contentTopPad : 0 })
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      } else {
        List({ space: this.boxLayout().listSpace, initialIndex: this.resolveInitialListIndex(), scroller: this.scroller }) {
          if (this.usesScrollableSortBar()) {
            ListItem() {
              Column({ space: 4 }) {
                PlayerCommentSortBarView({
                  insideList: true,
                  isCompactSplit: this.isCompactSplit,
                  isCompactHeight: this.isCompactHeight,
                  isShortPanel: this.isShortPanel,
                  isLive: this.isLive,
                  commentSortMode: this.commentSortMode,
                  videoCollapsed: this.videoCollapsed,
                  canToggleVideoCollapse: this.canToggleVideoCollapse,
                  onSelectSort: (mode: number) => {
                    this.onSelectSort(mode);
                  },
                  onOpenNoteSheet: () => {
                    this.onOpenNoteSheet();
                  },
                  onOpenCommentCompose: () => {
                    this.onOpenCommentCompose();
                  },
                  onToggleVideoCollapse: () => {
                    this.onToggleVideoCollapse();
                  }
                })
              }
              .width('100%')
            }
          }
          LazyForEach(this.commentSource, (row: PlayerCommentRow) => {
            ListItem() {
              if (row.aiFolded && row.item.rpid !== this.highlightMainRpid) {
                PlayerCommentFoldRowCard({
                  row: row,
                  foldBarOuterPadH: this.boxLayout().foldBarOuterPadH,
                  foldBarOuterPadV: this.boxLayout().foldBarOuterPadV,
                  showBottomDivider: this.boxLayout().showBottomDivider,
                  onUnfold: this.onUnfoldAiComment,
                  onBlock: this.onBlockAiCommentUser
                })
                  .reuseId('pcmt_fold')
              } else {
                PlayerCommentRowCard({
                  row: row,
                  officialVerify: row.item.officialVerify ?? -1,
                  isLive: this.isLive,
                  isCompactSplit: this.isCompactSplit,
                  isCompactHeight: this.isCompactHeight,
                  isShortPanel: this.isShortPanel,
                  videoDurationSec: this.videoDurationSec,
                  ownerMid: this.ownerMid,
                  highlightMainRpid: this.highlightMainRpid,
                  aiCommentFilterMode: this.aiCommentFilterMode,
                  aiCommentThreshold: this.aiCommentThreshold,
                  lastJumpedSecForRow: this.lastJumpedRpid === row.item.rpid ? this.lastJumpedSec : -1,
                  swapLikeDislike: PrefsStore.settings().swapCommentLikeDislike,
                  boxLayoutVal: this.boxLayout(),
                  spacingVal: this.spacingMetrics(),
                  copyTapGuard: this.copyTapGuard,
                  isUpCommentFn: this.isUpCommentFn,
                  onOpenUpSpace: this.onOpenUpSpace,
                  onOpenCommentLink: this.onOpenCommentLink,
                  onToggleCommentExpanded: this.onToggleCommentExpanded,
                  onTriggerTimestampJump: this.cbTriggerTimestampJump,
                  onLikeComment: this.onLikeComment,
                  onDislikeComment: this.onDislikeComment,
                  onDeleteComment: this.onDeleteComment,
                  onBlockCommentUser: this.onBlockCommentUser,
                  onOpenSubRepliesRow: this.cbOpenSubRepliesRow,
                  onTapCommentCard: this.onTapCommentCard,
                  onLongPressCopyComment: this.onLongPressCopyComment,
                  onTextSelectionActiveChange: this.onTextSelectionActiveChange
                })
                  .reuseId('pcmt_row')
              }
            }
          }, (row: PlayerCommentRow) => row.key)
          ListItem() {
            Column({ space: 6 }) {
              if (this.commentLoadingMore) {
                LoadingProgress().width(20).height(20).color(this.pal.accent)
              } else if (!this.commentHasMore && this.commentsList().length > 0) {
                Text(!BiliHttp.hasLoginCookie() && this.commentsList().length <= 5 &&
                  (this.commentServerTotal > this.commentsList().length || this.detailReplyCount > this.commentsList().length)
                  ? '登录后可查看更多评论'
                  : '已加载全部评论')
                  .fontSize(11)
                  .fontColor(this.pal.dim2)
              } else if (this.commentHasMore && this.commentsList().length > 0) {
                Text('上拉或点击加载更多')
                  .fontSize(11)
                  .fontColor(this.pal.dim2)
                  .padding({ left: 12, right: 12, top: 4, bottom: 4 })
                  .onClick(() => {
                    this.onLoadMoreComments();
                  })
              }
            }
            .width('100%')
            .height(resolvePlayerCommentFooterHeightVp(
              this.mainCommentInputMode,
              this.isCompactHeight,
              this.isShortPanel,
              this.bottomInset
            ))
            .padding({ top: 10 })
            .alignItems(HorizontalAlign.Center)
          }
        }
        .id('player_comment_list')
        .layoutWeight(1)
        .width('100%')
        .cachedCount(resolveCommentListCachedCount(8, this.preloadReady, this.isTabActive))
        .contentStartOffset(this.isPanelImmersive ? this.contentTopPad : 0)
        .padding({
          left: this.boxLayout().listPadH,
          right: this.boxLayout().listPadH,
          top: this.isPanelImmersive ? 0 : this.boxLayout().listPadTop,
          bottom: 0
        })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onScrollStart(() => {
          HomeRcmdCache.setExternalScrollActive('player_comment_tab', true);
        })
        .onSizeChange((_oldSize: SizeOptions, newSize: SizeOptions) => {
          const h: number = Number(newSize.height);
          if (Number.isFinite(h) && h > 0) {
            this.scrollState.listViewportH = h;
            if (this.scrollState.pendingRestore !== null && this.isTabActive) {
              this.scheduleScrollRestoreRetry(h, 0, 16);
            }
          }
        })
        .onDisAppear(() => {
          this.clearScrollRestoreTimer();
          this.scrollState.listViewportH = 0;
        })
        .onTouch((ev: TouchEvent) => {
          if (ev.type === TouchType.Down && this.scrollState.pendingRestore !== null) {
            this.cancelPendingScrollRestore();
          }
          this.onListTouch(ev);
        })
        .onWillScroll((scrollOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): ScrollResult | void => {
          if (shouldBlockSelectableTextMouseScroll(scrollSource)) {
            return { offsetRemain: 0 };
          }
          const isProgrammatic: boolean = Date.now() < this.programmaticRestoreUntilMs &&
            scrollSource !== ScrollSource.DRAG &&
            scrollSource !== ScrollSource.FLING &&
            scrollSource !== ScrollSource.OTHER_USER_INPUT &&
            scrollSource !== ScrollSource.SCROLL_BAR &&
            scrollSource !== ScrollSource.SCROLL_BAR_FLING;
          if (isProgrammatic) {
            return undefined;
          }
          if (this.shouldBlockScrollForStageDrag(scrollOffset, scrollSource)) {
            return { offsetRemain: 0 };
          }
          this.onListWillScroll(scrollOffset, scrollSource);
          return undefined;
        })
        .onReachStart(() => {
          this.onListReachStart();
        })
        .onScrollStop(() => {
          HomeRcmdCache.setExternalScrollActive('player_comment_tab', false);
          this.refreshLiveCapturedScroll();
          this.onListScrollStop();
        })
        .onScrollIndex((start: number, end: number) => {
          this.scrollState.liveStartIndex = start;
          const total: number = this.commentsList().length;
          if (this.commentHasMore && !this.commentLoadingMore && total > 0 && end >= total - 3) {
            this.onLoadMoreComments();
          }
        })
        .onReachEnd(() => {
          this.onLoadMoreComments();
        })
      }

      if (shouldShowPlayerCommentBottomBar(
        this.mainCommentInputMode,
        this.isLive,
        this.commentClosed,
        this.isCompactHeight
      )) {
        CommentBottomTriggerBar({
          barId: 'player_comment_bottom_bar_btn',
          emoteBtnId: 'player_comment_bottom_emote_btn',
          picBtnId: 'player_comment_bottom_pic_btn',
          draftText: this.commentDraft,
          picCount: this.commentPicCount,
          bottomInset: this.bottomInset,
          compact: this.isShortPanel,
          compactSplit: this.isCompactSplit,
          onOpenCompose: () => {
            this.onOpenCommentCompose();
          },
          onOpenEmote: () => {
            this.onOpenCommentEmote();
          },
          onOpenPic: () => {
            this.onOpenCommentPic();
          }
        })
          .translate({ y: this.bottomBarTranslateY })
          .zIndex(2)
      }
    }
    .width('100%')
    .height('100%')
  }
}
