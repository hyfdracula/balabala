import { CommonModifier } from '@kit.ArkUI';
import { isCompactHeight, isCompactWidth, isSquareOrWideScreen, resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { AiCommentFoldBar } from '../../common/AiCommentFoldBar';
import { AiCommentTagBadge, AiContentLabel, AiContentNoticeBanner, ContentNoticeKind } from '../../common/AiContentLabel';
import { AppCtx } from '../../common/AppCtx';
import { ArrayDataSource } from '../../common/ArrayDataSource';
import { CachedAvatarImage } from '../../common/CachedAvatarImage';
import { ChargeContentLabel, ChargeCoverBadge, ChargeInlineBadge } from '../../common/ChargeContentLabel';
import { ChargedCommentBadge } from '../../common/ChargedCommentBadge';
import { BiliLinkNavigator } from '../../common/BiliLinkNavigator';
import { DafeiyuCommentBanner } from '../../common/DafeiyuCommentBanner';
import { FloatingBarSpec, SubPageHeader } from '../../common/Chrome';
import {
  ActiveMentionSpanQuery,
  buildLocalMentionCandidates,
  buildMentionAtNameToMidPayload,
  CommentMentionUser,
  resolveCommentMentionColor,
  resolveCommentMentionSoftColor
} from '../../common/CommentMentionHelper';
import { CommentMentionPickerBar, syncDraftMentionNames } from '../../common/CommentMentionPickerBar';
import { CommentBottomTriggerBar } from '../../common/CommentBottomTriggerBar';
import { CommentImageStrip, CommentPicStrip, pickAndUploadCommentPics } from '../../common/CommentPicHelper';
import {
  COMMENT_SEND_IMMERSIVE_DEFAULT,
  CommentComposerFieldSpec,
  resolveCommentComposerFieldSpec,
  resolveCommentSendGlassActive
} from '../../common/CommentSendGlassPolicy';
import { CommentSendGlassButton } from '../../common/CommentSendGlassUi';
import { EmoteRichInput, EmoteRichInputController } from '../../common/EmoteRichInput';
import { FoldableCommentText } from '../../common/FoldableCommentText';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { HeroTransition } from '../../common/HeroTransition';
import { KeyboardShortcuts } from '../../common/KeyboardShortcuts';
import { MainCommentEmptyStateView, MainCommentPaginationFooter } from '../../common/MainCommentStateViews';
import {
  GLASS_COMMENT_ON_DEFAULT,
  GLASS_REGION_COMMENT,
  GLASS_REGION_SHEET,
  GLASS_SHEET_ON_DEFAULT,
  GLASS_STRENGTH_DEFAULT,
  GlassRegion,
  Mat,
  resolveRegionGlassActive
} from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { pushFreshPlayerRoute } from '../../common/NavRouteHelper';
import { VerifiedAvatarView } from '../../common/OfficialVerifyBadge';
import { EmotePickerBar, RichEmoteText, shouldBlockSelectableTextMouseScroll } from '../../common/RichEmoteText';
import { SafeArea } from '../../common/SafeArea';
import { SmartGrip } from '../../common/SmartGrip';
import { SubReplyLoadPrevBar } from '../../common/SubReplyLoadPrevBar';
import { SubReplyPreviewCard } from '../../common/SubReplyPreviewCard';
import { SubReplyRootBlock } from '../../common/SubReplyRootBlock';
import { SubReplySortBar } from '../../common/SubReplySortBar';
import {
  SubReplyComposerBackdrop,
  SubReplyFloatingFab,
  SubReplyPopupBarHeader,
  subReplyFabPosition,
  subReplyPopupCardBg,
  subReplyPopupCardBorder,
  subReplyPopupCardEffect,
  subReplyPopupCardShadow
} from '../../common/SubReplyComposerUi';
import { StorageKeys } from '../../common/StorageKeys';
import {
  resolveSubPageTopBarCollapsed,
  resolveSubPageTopBarScrolled,
  shouldForceRevealTopBarForLayout,
  shouldSubPageTopBarStayVisibleOnStop,
  SUB_PAGE_TOP_BAR_SUPPRESS_MS,
  SubPageTopBarScrollAction,
  SubPageTopBarScrollTracker
} from '../../common/SubPageTopBarPolicy';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { TouchPrewarmGuard } from '../../common/TouchPrewarmGuard';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  ArticleDetailRouteParam,
  CommentItem,
  CommentJumpLink,
  CommentJumpTarget,
  DynamicDetailRouteParam,
  DynamicFeedItem,
  DynamicQaJumpInfo,
  PlayerRouteParam,
  UpSpaceRouteParam,
  UploadedDynPic,
  VideoCardItem
} from '../../common/Types';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { BiliUserApi, DynamicThumbResult } from '../../core/api/BiliUserApi';
import { BiliVideoApi, CommentFetchMeta, CommentThreadResult } from '../../core/api/BiliVideoApi';
import {
  MAIN_COMMENT_INPUT_DEFAULT,
  resolveDetailCommentFooterBlankVp,
  shouldShowDetailCommentBottomBar,
  shouldShowDetailCommentFab
} from '../../core/comment/MainCommentInputPolicy';
import {
  buildChargedCommentStateSig,
  isChargedComment,
  resolveChargedCommentBadgeText,
  resolveChargedCommentToastText
} from '../../core/comment/ChargedCommentRules';
import {
  buildCommentExpandToggleId
} from '../../core/comment/CommentExpandTogglePolicy';
import { CommentAiSyncResult, CommentThreadController } from '../../core/comment/CommentThreadController';
import {
  CardCommentSpacingMetrics,
  FlatCommentSpacingMetrics,
  resolveCardCommentSpacing,
  resolveFlatCommentSpacing
} from '../../core/comment/CommentSpacingPolicy';
import {
  DetailBodyBoxLayout,
  SiblingCommentBoxLayout,
  SubReplySheetBoxLayout,
  SubReplySheetChromePolicy,
  resolveCommentChipRadius,
  resolveDetailBodyBoxLayout,
  resolvePlayerPanelUsesSurfaceBg,
  resolveSiblingCommentBoxLayout,
  resolveSubReplySheetBoxLayout,
  resolveSubReplySheetChrome
} from '../player/PlayerInfoBoxStylePolicy';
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
  shouldBlockCommentCardTap,
  shouldEnableCommentTextSelection,
  shouldEnableWholeCommentLongPress
} from '../../core/comment/CommentCopyPolicy';
import {
  hasSubReplyPendingDraft,
  isSubReplyFabMode,
  resolveDetailCommentFabBottomOffsetVp,
  resolveDetailCommentFabSideOffsetVp,
  resolveDetailCommentFabSizeVp,
  resolveSubReplyBackStep,
  resolveSubReplyEmptyHint,
  resolveSubReplyFabAnchorLeft,
  resolveSubReplyListBottomPadVp,
  shouldInterceptSubReplySheetDismissReason,
  shouldShowSubReplyFab,
  shouldShowSubReplyInlineBar,
  shouldShowSubReplyPopupComposer,
  shouldSpringBackSubReplySheetOnDismiss,
  SubReplyBackStep
} from '../../core/comment/SubReplyInputPolicy';
import {
  resolveSubReplyListTopPadVp,
  shouldShowSubReplyFullEmpty,
  shouldShowSubReplyFullLoading,
  shouldShowSubReplyHeaderLikePill,
  shouldShowSubReplyRoot
} from '../../core/comment/SubReplyRootPolicy';
import {
  adjustCommentReplyCountInList,
  appendUniqueId,
  buildCommentUpSpaceRoute,
  buildStableCommentRowIds,
  buildSubReplyPreviewStateSig,
  cloneCommentWithOwnerFlag,
  cloneCommentWithReplyDelta,
  cloneCommentWithUpdates,
  CommentJumpMatch,
  computeSubReplyScrollDelayMs,
  computeSubReplyTargetListIndex,
  deduplicateRowKeys,
  formatSubReplyContent,
  hasOwnerReplied,
  isLongCommentText,
  MAIN_COMMENT_SCROLL_PRELOAD_VP,
  MainCommentFirstPageState,
  MainCommentFooterKind,
  MainCommentLoadMoreStep,
  prependCommentIfMissing,
  removeCommentByRpid,
  resolveCommentJumpMatch,
  resolveMainCommentFirstPageState,
  resolveMainCommentFooterKind,
  shouldTriggerScrollLoadMore,
  SUB_REPLY_SORT_DEFAULT,
  toggleIdInList
} from '../../core/comment/CommentThreadHelpers';
import { BiliHttp } from '../../core/net/BiliHttp';
import { AiCommentGuard } from '../../core/filter/AiCommentGuard';
import { HomeFilterEngine } from '../../core/filter/HomeFilterEngine';
import { PlayPreloadCache } from '../../core/player/PlayPreloadCache';
import { AvatarCache } from '../../core/storage/AvatarCache';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { VideoCoverMoreButton } from '../home/VideoCardView';
import { VideoDetailPreview } from '../home/VideoDetailPreviewHost';
import { DynamicUpowerQaCard } from './DynamicQaCard';
import { DynamicReserveCard } from './DynamicReserveCard';
import {
  computeDynamicDetailBodyContentWidthVp,
  lookupDynamicImageRatio,
  normalizeDynamicBodyText,
  resolveDynamicSingleImageHeightVp
} from './DynamicDetailLayoutRules';
import { cloneDynamicItemWithStat, computeResolvedLikeCount, DynamicStatStore } from './DynamicStatStore';

const EMPTY_JUMP_LINKS: CommentJumpLink[] = [];

interface DynDetailCommentRow {
  item: CommentItem;
  index: number;
  stableId: string;
  key: string;
  aiFolded: boolean;
  expanded: boolean;
  isUp: boolean;
  upReplied: boolean;
  highlighted: boolean;
  canDelete: boolean;
  canBlock: boolean;
}

const EMPTY_DYN_COMMENT_ITEM: CommentItem = {
  rpid: '', oid: '', type: 17, mid: 0, uname: '', avatar: '', level: 0,
  content: '', ctime: 0, likeCount: 0, replyCount: 0, isLiked: false,
  isUpOwner: false, isTop: false, location: '', subReplies: []
};

const EMPTY_DYN_COMMENT_ROW: DynDetailCommentRow = {
  item: EMPTY_DYN_COMMENT_ITEM,
  index: 0,
  stableId: '',
  key: '',
  aiFolded: false,
  expanded: false,
  isUp: false,
  upReplied: false,
  highlighted: false,
  canDelete: false,
  canBlock: false
};

/** 动态详情页主评论区 AI 折叠行复用组件（@Reusable 消除快滑销毁重建） */
@Reusable
@Component
struct DynDetailCommentFoldRowCard {
  @Prop row: DynDetailCommentRow = EMPTY_DYN_COMMENT_ROW;
  @Prop foldBarPadV: number = 6;
  @Prop showBottomDivider: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  onUnfold: (rpid: string) => void = () => {};
  onBlock: (c: CommentItem) => void = () => {};

  aboutToReuse(params: Record<string, Object>): void {
    const nextRow: DynDetailCommentRow | undefined = params['row'] as DynDetailCommentRow | undefined;
    if (nextRow !== undefined) {
      this.row = nextRow;
    }
    const nextPadV: number | undefined = params['foldBarPadV'] as number | undefined;
    if (nextPadV !== undefined) {
      this.foldBarPadV = nextPadV;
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
      top: this.foldBarPadV,
      bottom: this.foldBarPadV
    })
    .border(this.showBottomDivider
      ? { width: { bottom: 0.5 }, color: this.pal.line }
      : { width: 0, color: Color.Transparent })
  }
}

/**
 * 动态详情页主评论区单条评论复用组件（@Reusable）：
 * - 配合外层 List + LazyForEach + reuseId('dynd_cmt_row') 实现全量虚拟化与节点复用；
 * - 消除原 Scroll + ForEach 一次性挂载全部主评论导致的进页与快滑掉帧。
 */
@Reusable
@Component
struct DynDetailCommentRowCard {
  @Prop row: DynDetailCommentRow = EMPTY_DYN_COMMENT_ROW;
  @Prop ownerMid: number = 0;
  @Prop aiCommentFilterMode: string = 'off';
  @Prop aiCommentThreshold: number = 0;
  @Prop boxLayoutVal: SiblingCommentBoxLayout = resolveSiblingCommentBoxLayout('card', 'standard', 12, 10, 34, 4);
  @Prop spacingVal: CardCommentSpacingMetrics = resolveCardCommentSpacing('standard', 12, 10, 34, 4);
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink(StorageKeys.COMMENT_COPY_MODE) commentCopyMode: string = PrefsStore.settings().commentCopyMode;

  copyTapGuard: CommentTapGuardState = createCommentTapGuardState();
  onOpenAuthor: (c: CommentItem) => void = () => {};
  onOpenCommentLink: (link: CommentJumpLink) => void = () => {};
  onToggleExpanded: (rpid: string) => void = () => {};
  onLike: (c: CommentItem, idx: number) => void = () => {};
  onReply: (c: CommentItem) => void = () => {};
  onBlockUser: (c: CommentItem) => void = () => {};
  onDelete: (c: CommentItem) => void = () => {};
  onOpenSub: (c: CommentItem, targetSub?: CommentItem) => void = () => {};
  shouldIgnoreCardTap: () => boolean = () => false;

  aboutToReuse(params: Record<string, Object>): void {
    const nextRow: DynDetailCommentRow | undefined = params['row'] as DynDetailCommentRow | undefined;
    if (nextRow !== undefined) {
      this.row = nextRow;
    }
    const nextOwner: number | undefined = params['ownerMid'] as number | undefined;
    if (nextOwner !== undefined) {
      this.ownerMid = nextOwner;
    }
    const nextAiMode: string | undefined = params['aiCommentFilterMode'] as string | undefined;
    if (nextAiMode !== undefined) {
      this.aiCommentFilterMode = nextAiMode;
    }
    const nextAiTh: number | undefined = params['aiCommentThreshold'] as number | undefined;
    if (nextAiTh !== undefined) {
      this.aiCommentThreshold = nextAiTh;
    }
    const nextBox: SiblingCommentBoxLayout | undefined = params['boxLayoutVal'] as SiblingCommentBoxLayout | undefined;
    if (nextBox !== undefined && this.boxLayoutVal !== nextBox) {
      this.boxLayoutVal = nextBox;
    }
    const nextSp: CardCommentSpacingMetrics | undefined = params['spacingVal'] as CardCommentSpacingMetrics | undefined;
    if (nextSp !== undefined && this.spacingVal !== nextSp) {
      this.spacingVal = nextSp;
    }
  }

  private itemBg(): ResourceColor {
    if (!this.boxLayoutVal.showCardChrome) {
      return this.row.highlighted ? this.pal.accentTintCard : Color.Transparent;
    }
    return Mat.cardBg(this.hdsOn, this.pal);
  }

  private itemBorder(): BorderOptions {
    if (!this.boxLayoutVal.showCardChrome) {
      return {
        width: { bottom: 0.5 },
        color: this.row.highlighted ? this.pal.accent : this.pal.line
      };
    }
    return this.row.highlighted
      ? { width: 1.2, color: this.pal.accent }
      : Mat.cardBorder(this.hdsOn, this.pal);
  }

  build() {
    Column({ space: 8 }) {
      Row({ space: this.spacingVal.rowGap }) {
        CachedAvatarImage({
          srcUrl: this.row.item.avatar,
          avatarSize: this.spacingVal.avatarSize,
          officialVerify: this.row.item.officialVerify ?? -1,
          onTap: () => {
            this.onOpenAuthor(this.row.item);
          }
        })
          .id('dyn_comment_avatar_' + this.row.item.rpid)
          .accessibilityText('查看 ' + PrefsStore.formatUpName(this.row.item.mid, this.row.item.uname) + ' 的主页')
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
                  this.onOpenAuthor(this.row.item);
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
                  .fontSize(9.5)
                  .fontColor('#FFFFFF')
                  .padding({ left: 5, right: 5, top: 1, bottom: 1 })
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
              if (this.row.highlighted) {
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
            Text(Format.relativeTime(this.row.item.ctime))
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
              badgeId: 'dyn_comment_charged_badge_' + this.row.item.rpid
            })
          }

          FoldableCommentText({
            content: this.row.item.content,
            fontSizeVal: Tokens.fsBody,
            fontColorVal: this.pal.fg,
            lineHeightVal: 20,
            enableLinks: true,
            jumpLinks: this.row.item.jumpLinks ?? EMPTY_JUMP_LINKS,
            copyable: shouldEnableCommentTextSelection(this.commentCopyMode),
            expanded: this.row.expanded,
            sceneKey: 'dyn_main',
            toggleId: buildCommentExpandToggleId('dyn_main', this.row.item.rpid),
            copyTapGuard: this.copyTapGuard,
            onToggleExpanded: () => {
              this.onToggleExpanded(this.row.item.rpid);
            },
            onSelectionActiveChange: (active: boolean) => {
              markCommentTextSelectionChange(this.copyTapGuard, active, Date.now());
            },
            onCopyText: (_copied: string) => {
              markCommentTextCopied(this.copyTapGuard, Date.now());
            },
            onLinkClick: (link: CommentJumpLink) => {
              this.onOpenCommentLink(link);
            }
          })

          if (this.row.item.images !== undefined && this.row.item.images.length > 0) {
            CommentImageStrip({
              images: this.row.item.images,
              thumbSize: 76,
              keyPrefix: 'dynd_ci_' + this.row.item.rpid
            })
          }

          Row({ space: 14 }) {
            Row({ space: 4 }) {
              SymbolGlyph(this.row.item.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                .fontSize(14)
                .fontColor([this.row.item.isLiked ? this.pal.accent : this.pal.dim2])
              Text(Format.count(this.row.item.likeCount))
                .fontSize(11)
                .fontColor(this.row.item.isLiked ? this.pal.accent : this.pal.dim2)
            }
            .onClick(() => {
              this.onLike(this.row.item, this.row.index);
            })

            Text('回复')
              .fontSize(11)
              .fontColor(this.pal.dim2)
              .onClick(() => {
                this.onReply(this.row.item);
              })

            if (this.row.canBlock || this.row.canDelete) {
              Blank()
            }

            if (this.row.canBlock) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.nosign'))
                  .fontSize(13)
                  .fontColor([this.pal.dim2])
              }
              .id('dyn_comment_block_btn_' + this.row.item.rpid)
              .accessibilityText('拉黑该用户')
              .constraintSize({ minWidth: 28, minHeight: 28 })
              .padding({ top: 2, bottom: 2, left: 6, right: 4 })
              .flexShrink(0)
              .onClick(() => {
                Haptics.tap();
                this.onBlockUser(this.row.item);
              })
            }

            if (this.row.canDelete) {
              Row({ space: 2 }) {
                SymbolGlyph($r('sys.symbol.trash'))
                  .fontSize(12)
                  .fontColor([this.pal.dim2])
                Text('删除')
                  .fontSize(11)
                  .fontColor(this.pal.dim2)
              }
              .padding({ top: 2, bottom: 2, left: 6, right: 2 })
              .alignItems(VerticalAlign.Center)
              .onClick(() => {
                this.onDelete(this.row.item);
              })
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .padding({ top: this.spacingVal.actionPadTop })

          if (this.row.item.replyCount > 0 || this.row.item.subReplies.length > 0) {
            SubReplyPreviewCard({
              rootRpid: this.row.item.rpid,
              subReplies: this.row.item.subReplies,
              replyCount: this.row.item.replyCount,
              upReplied: this.row.upReplied,
              ownerMid: this.ownerMid,
              idPrefix: 'dyn_comment',
              onOpenSubReplies: (targetSub?: CommentItem) => {
                this.onOpenSub(this.row.item, targetSub);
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
    }
    .width('100%')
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
      if (this.shouldIgnoreCardTap() || shouldBlockCommentCardTap(this.copyTapGuard, Date.now())) {
        return;
      }
      this.onOpenSub(this.row.item);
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
          if (Format.copyText(this.row.item.content)) {
            Haptics.success();
            Toast.ok(resolveCommentCopyToastText('main'));
          }
        })
        .onActionCancel(() => {
          markCommentLongPressEnd(this.copyTapGuard, Date.now());
        })
    )
  }
}

/**
 * 动态详情页（完整对齐 PiliPlus 动态详情）：
 * - 展示完整未截断动态正文、全部高清图片（一镜到底看大图）、关联视频卡片与转发原动态；
 * - 支持点赞、转发、删除（本人动态）、复制正文与作者空间直达；
 * - 内置完整评论区（按热度 / 按时间切换、评论带图查看、点赞/点踩、楼中楼详情抽屉与发评论）。
 */
@Component
export struct DynamicDetailPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('dynamic_detail');
  @Prop param: DynamicDetailRouteParam = {
    item: {
      id: '', type: '', authorMid: 0, authorName: '', authorFace: '', pubTime: '', pubAction: '',
      text: '', images: [], videoBvid: '', videoAid: 0, videoTitle: '', videoCover: '',
      videoDurationText: '', videoPlayText: '', likeCount: 0, commentCount: 0, forwardCount: 0,
      isLiked: false, commentOid: '', commentType: 17, origAuthorName: '', origText: '',
      origVideoBvid: '', origVideoTitle: '', origVideoCover: ''
    }
  };
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('winHeightVp') winHeightVp: number = 844;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink(StorageKeys.GLASS_COMMENT_ON) glassCommentOn: boolean = GLASS_COMMENT_ON_DEFAULT;
  @StorageLink(StorageKeys.COMMENT_SEND_IMMERSIVE) commentSendImmersive: boolean = COMMENT_SEND_IMMERSIVE_DEFAULT;
  @StorageLink(StorageKeys.GLASS_SHEET_ON) glassSheetOn: boolean = GLASS_SHEET_ON_DEFAULT;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('dockGlassStrength') glassStrength: number = GLASS_STRENGTH_DEFAULT;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('smartGripOn') smartGripOn: boolean = false;
  @StorageLink('smartGripSide') smartGripSide: string = 'right';
  @StorageLink('filterRev') @Watch('onGlobalSettingsRev') filterRev: number = 0;
  @StorageLink('aiCommentFilterMode') @Watch('syncCommentSource') aiCommentFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  @StorageLink('aiCommentThreshold') @Watch('syncCommentSource') aiCommentThreshold: number = PrefsStore.settings().aiCommentThreshold;
  @StorageLink('aiCommentAvatarScan') aiCommentAvatarScan: boolean = PrefsStore.settings().aiCommentAvatarScan;
  @StorageLink('showAiContentLabel') showAiContentLabel: boolean = true;
  @StorageLink('chargeVideoRev') chargeVideoRev: number = 0;
  @StorageLink('commentEnterToSend') commentEnterToSend: boolean = PrefsStore.settings().commentEnterToSend;
  @StorageLink(StorageKeys.COMMENT_CARD_SPACING) commentCardSpacing: string = PrefsStore.settings().commentCardSpacing;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.COMMENT_COPY_MODE) commentCopyMode: string = PrefsStore.settings().commentCopyMode;
  @StorageLink(StorageKeys.MAIN_COMMENT_INPUT_MODE) mainCommentInputMode: string = MAIN_COMMENT_INPUT_DEFAULT;
  @StorageLink(StorageKeys.SUB_REPLY_INPUT_MODE) subReplyInputMode: string = PrefsStore.settings().subReplyInputMode;
  @StorageLink(StorageKeys.SUB_REPLY_SHOW_ROOT) subReplyShowRoot: boolean = PrefsStore.settings().subReplyShowRoot;
  @StorageLink(StorageKeys.DYN_DETAIL_TOP_BAR_AUTO_HIDE) @Watch('onDynDetailTopBarAutoHideChange') dynDetailTopBarAutoHide: boolean = PrefsStore.settings().dynDetailTopBarAutoHide;
  @StorageLink(StorageKeys.DYN_STAT_REV) @Watch('onDynStatRevChange') dynStatRev: number = 0;

  private readonly copyTapGuard: CommentTapGuardState = createCommentTapGuardState();
  private readonly subCopyTapGuard: CommentTapGuardState = createCommentTapGuardState();
  private cachedMainSpacingKey: string = '';
  private cachedMainSpacingVal: CardCommentSpacingMetrics | null = null;
  private cachedMainBoxStyle: string = '';
  private cachedMainBoxSpacing: string = '';
  private cachedMainBoxVal: SiblingCommentBoxLayout | null = null;

  private mainCommentSpacing(): CardCommentSpacingMetrics {
    if (this.cachedMainSpacingVal !== null && this.cachedMainSpacingKey === this.commentCardSpacing) {
      return this.cachedMainSpacingVal;
    }
    const next: CardCommentSpacingMetrics = resolveCardCommentSpacing(this.commentCardSpacing, 12, 10, 34, 4);
    this.cachedMainSpacingKey = this.commentCardSpacing;
    this.cachedMainSpacingVal = next;
    return next;
  }

  private mainCommentBox(): SiblingCommentBoxLayout {
    if (this.cachedMainBoxVal !== null &&
      this.cachedMainBoxStyle === this.playerInfoBoxStyle &&
      this.cachedMainBoxSpacing === this.commentCardSpacing) {
      return this.cachedMainBoxVal;
    }
    const next: SiblingCommentBoxLayout = resolveSiblingCommentBoxLayout(this.playerInfoBoxStyle, this.commentCardSpacing, 12, 10, 34, 4);
    this.cachedMainBoxStyle = this.playerInfoBoxStyle;
    this.cachedMainBoxSpacing = this.commentCardSpacing;
    this.cachedMainBoxVal = next;
    return next;
  }

  private detailBodyBox(): DetailBodyBoxLayout {
    return resolveDetailBodyBoxLayout(
      this.playerInfoBoxStyle,
      this.winWidthVp,
      resolvePagePad(this.winWidthVp),
      resolveReadingMaxWidth(this.winWidthVp)
    );
  }

  private singleImageReservedHeight(
    imgUrl: string,
    maxHeightVp: number,
    inRepost: boolean
  ): number | undefined {
    const ratio: number = lookupDynamicImageRatio(imgUrl);
    if (ratio <= 0) {
      return undefined;
    }
    const contentW: number = computeDynamicDetailBodyContentWidthVp(
      this.winWidthVp,
      resolvePagePad(this.winWidthVp),
      resolveReadingMaxWidth(this.winWidthVp),
      this.detailBodyBox().showCardChrome,
      inRepost
    );
    const h: number = resolveDynamicSingleImageHeightVp(ratio, contentW, maxHeightVp);
    return h > 0 ? h : undefined;
  }

  private pageRootBg(): string {
    return resolvePlayerPanelUsesSurfaceBg(this.playerInfoBoxStyle, this.themeDark) ? this.pal.surface : this.pal.bg;
  }

  private subCommentSpacing(): FlatCommentSpacingMetrics {
    return resolveFlatCommentSpacing(this.commentCardSpacing, 16, 12, 6, 6, 30, 38, 8);
  }

  private subCommentBox(): SubReplySheetBoxLayout {
    return resolveSubReplySheetBoxLayout(this.playerInfoBoxStyle, this.commentCardSpacing, 16, 12, 6, 6, 30, 38, 8);
  }

  @State @Watch('syncCommentSource') private dyn: DynamicFeedItem = this.param.item;
  @State @Watch('syncCommentSource') private comments: CommentItem[] = [];
  @State @Watch('updateEstimatedScrollContentH') private commentsLoading: boolean = true;
  @State private commentLoadingMore: boolean = false;
  @State private commentHasMore: boolean = true;
  @State private commentClosed: boolean = false;
  @State private commentLoadError: string = '';
  @State private commentLoadMoreError: string = '';
  @State private commentFilteredOutCount: number = 0;
  @State private commentServerTotal: number = 0;
  @State private commentSortMode: number = 3; // 3=按热度 2=按时间
  @State private commentDraft: string = '';
  @State private commentPics: UploadedDynPic[] = [];
  @State private commentUploading: boolean = false;
  @State private replyToTarget: CommentItem | null = null;
  @State private commentComposeOpen: boolean = false;
  @State private commentEmoteOpen: boolean = false;
  @State private commentMentionQuery: ActiveMentionSpanQuery | null = null;
  @State private commentMentionDismissedStart: number = -1;
  @State private commentMentionNames: string[] = [];

  // 楼中楼半模态
  @State private subSheetOpen: boolean = false;
  @State private subTarget: CommentItem | null = null;
  @State private subReplies: CommentItem[] = [];
  @State private subLoading: boolean = false;
  @State private subLoadingMore: boolean = false;
  @State private subHasMore: boolean = true;
  @State private subHasPrev: boolean = false;
  @State private subLoadingPrev: boolean = false;
  @State private subSortMode: number = SUB_REPLY_SORT_DEFAULT;
  @State private subReplyTarget: CommentItem | null = null;
  @State private subReplyDraft: string = '';
  @State private subReplyPics: UploadedDynPic[] = [];
  @State private subReplyUploading: boolean = false;
  @State private subEmoteOpen: boolean = false;
  @State private subComposerOpen: boolean = false;
  @State private subMentionQuery: ActiveMentionSpanQuery | null = null;
  @State private subMentionDismissedStart: number = -1;
  @State private subMentionNames: string[] = [];
  @State @Watch('syncCommentSource') private expandedCommentIds: string[] = [];
  @State @Watch('syncCommentSource') private unfoldedAiCommentIds: string[] = [];
  @State private subForceShowRoot: boolean = false;
  @State @Watch('syncCommentSource') private highlightMainRpid: string = '';
  @State private highlightSubRpid: string = '';
  @State private pageScrolled: boolean = false;
  @State private topBarHidden: boolean = false;
  private pendingCommentJump: CommentJumpTarget | null = null;
  private pageScroller: Scroller = new Scroller();
  private readonly commentSource: ArrayDataSource<DynDetailCommentRow> = new ArrayDataSource<DynDetailCommentRow>();
  private readonly topBarTracker: SubPageTopBarScrollTracker = new SubPageTopBarScrollTracker();
  private scrollViewH: number = 0;
  private scrollContentH: number = 0;
  private headerSectionH: number = 0;

  private readonly handleUnfoldAiComment = (rpid: string): void => {
    this.unfoldAiComment(rpid);
  };

  private readonly handleBlockAiFoldUser = (c: CommentItem): void => {
    this.blockDynAiCommentUser(c);
  };

  private readonly handleBlockMainCommentUser = (c: CommentItem): void => {
    this.blockDynAiCommentUser(c, true);
  };

  private readonly handleOpenMainCommentAuthor = (c: CommentItem): void => {
    this.openCommentAuthorSpace(c, false);
  };

  private readonly handleOpenMainCommentLink = (link: CommentJumpLink): void => {
    this.openCommentLink(link, false);
  };

  private readonly handleToggleMainCommentExpanded = (rpid: string): void => {
    this.toggleCommentExpanded(rpid);
  };

  private readonly handleLikeMainComment = (c: CommentItem, idx: number): void => {
    this.toggleCommentLike(c, idx);
  };

  private readonly handleReplyMainComment = (c: CommentItem): void => {
    Haptics.tap();
    this.replyToTarget = c;
    this.commentComposeOpen = true;
  };

  private readonly handleDeleteMainComment = (c: CommentItem): void => {
    this.confirmDeleteMainComment(c);
  };

  private readonly handleOpenMainSubReplies = (c: CommentItem, targetSub?: CommentItem): void => {
    if (this.handleShouldIgnoreCommentCardTap()) {
      return;
    }
    this.openSubReplies(c, false, targetSub);
  };

  private readonly handleShouldIgnoreCommentCardTap = (): boolean => {
    return (Date.now() - this.lastCommentLinkTapAt) < 280;
  };

  private updateEstimatedScrollContentH(): void {
    const commentsEst: number = this.comments.length > 0
      ? (this.comments.length * 108 + 72)
      : (this.commentsLoading ? 120 : 160);
    const estH: number = this.headerSectionH + commentsEst + this.bottomInset + 86;
    this.scrollContentH = estH;
    if (this.topBarHidden && shouldForceRevealTopBarForLayout(this.scrollViewH, estH)) {
      this.topBarHidden = false;
      this.topBarTracker.reset(0);
    }
  }

  private syncCommentSource(): void {
    const list: CommentItem[] = this.comments;
    const myMid: number = BiliHttp.cookieMid();
    const rawKeys: string[] = [];
    const aiFoldedFlags: boolean[] = [];
    const expandedFlags: boolean[] = [];
    const upFlags: boolean[] = [];
    const upRepliedFlags: boolean[] = [];
    const highlightFlags: boolean[] = [];
    for (let i = 0; i < list.length; i++) {
      const c: CommentItem = list[i];
      const expanded: boolean = this.isCommentExpanded(c.rpid);
      const isUp: boolean = this.isDynUpComment(c);
      const upRep: boolean = this.hasDynUpReplied(c);
      const highlighted: boolean = this.highlightMainRpid !== '' && c.rpid === this.highlightMainRpid;
      const aiFolded: boolean = this.isAiFolded(c, c.rpid) && !highlighted;
      aiFoldedFlags.push(aiFolded);
      expandedFlags.push(expanded);
      upFlags.push(isUp);
      upRepliedFlags.push(upRep);
      highlightFlags.push(highlighted);
      const aiSig: string = aiFolded
        ? ('af' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0) + (c.aiBotReason ?? ''))
        : (AiCommentGuard.shouldShowAiTag(c, this.aiCommentFilterMode, this.aiCommentThreshold)
          ? ('at' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0))
          : 'an');
      rawKeys.push(
        c.rpid + '_' + (c.isLiked ? '1' : '0') + '_' + c.likeCount + '_' + c.replyCount + '_' +
        (expanded ? 'e' : 'c') + '_' +
        (isUp ? 'u' : '') + (c.upLiked === true ? 'l' : '') +
        (upRep ? 'r' : '') + buildChargedCommentStateSig(c) + '_' + (highlighted ? 'hl' : '') + '_' + this.aiCommentFilterMode + '_' +
        aiSig + '_' + buildSubReplyPreviewStateSig(c.subReplies, this.aiCommentFilterMode, this.aiCommentThreshold)
      );
    }
    const stableIds: string[] = buildStableCommentRowIds(list);
    const keys: string[] = deduplicateRowKeys(rawKeys);
    const rows: DynDetailCommentRow[] = [];
    for (let i = 0; i < list.length; i++) {
      const c: CommentItem = list[i];
      rows.push({
        item: c,
        index: i,
        stableId: stableIds[i],
        key: keys[i],
        aiFolded: aiFoldedFlags[i],
        expanded: expandedFlags[i],
        isUp: upFlags[i],
        upReplied: upRepliedFlags[i],
        highlighted: highlightFlags[i],
        canDelete: BiliVideoApi.canDeleteComment(c, this.dyn.authorMid),
        canBlock: c.mid > 0 && c.mid !== myMid
      });
    }
    this.commentSource.sync(
      rows,
      (r: DynDetailCommentRow): string => r.stableId,
      (a: DynDetailCommentRow, b: DynDetailCommentRow): boolean =>
        a.key === b.key && a.item === b.item && a.index === b.index
    );
    this.updateEstimatedScrollContentH();
  }
  private subListScroller: Scroller = new Scroller();
  private commentReqSeq: number = 0;
  private pageDisposed: boolean = false;
  private likingDyn: boolean = false;
  private readonly threadCtrl: CommentThreadController = new CommentThreadController('dynd');
  private readonly shortcutId: string = KeyboardShortcuts.allocId('dynd');
  private lastCommentLinkTapAt: number = 0;
  private lastVideoLongPressAt: number = 0;
  private readonly commentFabBarModifier: CommonModifier = new CommonModifier().clip(false);
  private readonly commentInputCtrl: EmoteRichInputController = new EmoteRichInputController();
  private readonly subInputCtrl: EmoteRichInputController = new EmoteRichInputController();
  private readonly repostInputCtrl: EmoteRichInputController = new EmoteRichInputController();
  private commentSelectedMentions: Record<string, number> = {};
  private subSelectedMentions: Record<string, number> = {};
  private subComposerFocusTimer: number = -1;
  private subScrollTimer: number = -1;

  private clearSubComposerFocusTimer(): void {
    if (this.subComposerFocusTimer >= 0) {
      clearTimeout(this.subComposerFocusTimer);
      this.subComposerFocusTimer = -1;
    }
  }

  private clearSubScrollTimer(): void {
    if (this.subScrollTimer >= 0) {
      clearTimeout(this.subScrollTimer);
      this.subScrollTimer = -1;
    }
  }

  private isSubFabAnchoredLeft(): boolean {
    return resolveSubReplyFabAnchorLeft(this.smartGripOn, this.smartGripSide);
  }

  private isSubCompactViewport(): boolean {
    return this.winHeightVp > 100 && this.winHeightVp <= 460;
  }

  private openSubComposerAndFocus(): void {
    if (isSubReplyFabMode(this.subReplyInputMode)) {
      if (!this.subComposerOpen) {
        this.subComposerOpen = true;
      }
      this.clearSubComposerFocusTimer();
      this.subComposerFocusTimer = setTimeout(() => {
        this.subComposerFocusTimer = -1;
        if (!this.pageDisposed && this.subSheetOpen && this.subComposerOpen) {
          try {
            focusControl.requestFocus('dyn_detail_sub_input');
          } catch (_e) {
          }
        }
      }, 60);
      return;
    }
    try {
      focusControl.requestFocus('dyn_detail_sub_input');
    } catch (_e) {
    }
  }

  private collapseSubComposer(): void {
    this.clearSubComposerFocusTimer();
    this.subInputCtrl.stopEditing();
    this.subEmoteOpen = false;
    this.subComposerOpen = false;
  }

  private commentFabSize(): number {
    return resolveDetailCommentFabSizeVp(this.winHeightVp);
  }

  // 转发动态半模态
  @State private repostSheetOpen: boolean = false;
  @State private repostDraft: string = '';
  @State private repostEmoteOpen: boolean = false;
  @State private repostSending: boolean = false;

  private shouldShowDynNoticeBanner(): boolean {
    const k: ContentNoticeKind = AiContentLabel.classify(this.dyn.contentNotice, this.dyn.isAigc === true);
    if (k === 'none') {
      return false;
    }
    if ((k === 'ai_declared' || k === 'ai_suspected') && !this.showAiContentLabel) {
      return false;
    }
    return AiContentLabel.effectiveMessage(this.dyn.contentNotice, this.dyn.isAigc === true) !== '';
  }

  private readonly touchPrewarm: TouchPrewarmGuard = new TouchPrewarmGuard();

  private hasVideoStat(raw: string | undefined): boolean {
    if (raw === undefined) {
      return false;
    }
    const s: string = raw.trim();
    return s !== '' && s !== '-' && s !== '0';
  }

  private dynVideoCard(): VideoCardItem {
    return {
      id: 'dyndet_' + this.dyn.id + '_' + this.dyn.videoBvid,
      bvid: this.dyn.videoBvid,
      aid: this.dyn.videoAid,
      cid: 0,
      title: this.dyn.videoTitle,
      cover: this.dyn.videoCover,
      ownerName: this.dyn.authorName,
      ownerMid: this.dyn.authorMid,
      ownerFace: this.dyn.authorFace,
      viewCount: 0,
      danmakuCount: 0,
      likeCount: 0,
      duration: 0,
      pubdate: 0,
      tname: '',
      badgeText: '',
      isLive: false,
      roomId: 0,
      progressSec: 0,
      isChargeOnly: this.chargeVideoRev >= 0 && ChargeContentLabel.isDynamicChargeOnly(this.dyn) ? true : undefined
    };
  }

  aboutToAppear(): void {
    SafeArea.syncSystemBar(this.pal.isDark, this.pal.bg);
    this.commentSortMode = PrefsStore.settings().defaultCommentSort === 2 ? 2 : 3;
    DynamicStatStore.syncAccountMid(BiliHttp.cookieMid());
    if (this.param.item.id !== '') {
      DynamicStatStore.recordServerItem(this.param.item);
    }
    this.dyn = DynamicStatStore.applyToItem(this.param.item);
    if (this.param.commentJump !== undefined) {
      this.pendingCommentJump = this.param.commentJump;
      this.highlightMainRpid = this.param.commentJump.rootId !== ''
        ? this.param.commentJump.rootId
        : this.param.commentJump.targetRpid;
    }
    this.syncCommentSource();
    void this.loadFullDetailAndComments();
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    this.touchPrewarm.clear();
    this.pageTrans.unbind();
    this.clearSubComposerFocusTimer();
    this.clearSubScrollTimer();
    resetCommentTapGuard(this.copyTapGuard);
    resetCommentTapGuard(this.subCopyTapGuard);
    KeyboardShortcuts.unregisterBackHandler(this.shortcutId);
    this.threadCtrl.dispose();
  }

  private onDynDetailTopBarAutoHideChange(): void {
    if (!this.dynDetailTopBarAutoHide && this.topBarHidden) {
      this.topBarHidden = false;
    }
    this.topBarTracker.reset(this.currentPageScrollY());
  }

  private isTopBarCollapsed(): boolean {
    return resolveSubPageTopBarCollapsed(this.dynDetailTopBarAutoHide, this.topBarHidden);
  }

  private currentPageScrollY(): number {
    try {
      const off = this.pageScroller.currentOffset();
      if (off !== undefined && off !== null && Number.isFinite(off.yOffset)) {
        return off.yOffset;
      }
    } catch (_e) {
    }
    return 0;
  }

  private handlePageDidScroll(scrollState: ScrollState): void {
    const y: number = this.currentPageScrollY();
    const isSc: boolean = resolveSubPageTopBarScrolled(y);
    if (isSc !== this.pageScrolled) {
      this.pageScrolled = isSc;
    }
    if (!this.dynDetailTopBarAutoHide) {
      this.topBarTracker.reset(y);
      if (this.topBarHidden) {
        this.topBarHidden = false;
      }
      return;
    }
    const act: SubPageTopBarScrollAction = this.topBarTracker.onScroll(
      y, this.scrollViewH, this.scrollContentH, scrollState !== ScrollState.Idle
    );
    if (act === 'hide' && !this.topBarHidden) {
      this.topBarHidden = true;
    } else if (act === 'show' && this.topBarHidden) {
      this.topBarHidden = false;
    }
  }

  private handlePageScrollStop(): void {
    const y: number = this.currentPageScrollY();
    const isSc: boolean = resolveSubPageTopBarScrolled(y);
    if (isSc !== this.pageScrolled) {
      this.pageScrolled = isSc;
    }
    this.topBarTracker.resetAccum();
    if (shouldSubPageTopBarStayVisibleOnStop(y) && this.topBarHidden) {
      this.topBarHidden = false;
    }
  }

  private handlePageScrollTopEdge(): void {
    if (this.pageScrolled) {
      this.pageScrolled = false;
    }
    this.topBarTracker.reset(0);
    if (this.topBarHidden) {
      this.topBarHidden = false;
    }
  }

  private onDynStatRevChange(): void {
    if (this.pageDisposed || this.dyn.id === '' || this.likingDyn) {
      return;
    }
    const synced: DynamicFeedItem = DynamicStatStore.applyToDetailItem(this.dyn);
    if (synced !== this.dyn) {
      this.dyn = synced;
    }
  }

  private onGlobalSettingsRev(): void {
    const res: CommentAiSyncResult = this.threadCtrl.syncAiFilterPrefs(
      this.dyn.authorMid, this.comments, this.subReplies, this.commentFilteredOutCount, this.commentLoadError, this.subTarget
    );
    if (!res.changed) {
      return;
    }
    const blockOnly: boolean = res.blockOnlyChanged === true;
    if (!blockOnly) {
      this.unfoldedAiCommentIds = [];
    }
    if (res.subRootBlocked === true) {
      this.subSheetOpen = false;
      this.subTarget = null;
      this.subReplies = [];
      this.threadCtrl.invalidateSubSession();
    }
    if (res.needReload) {
      void this.loadComments();
      if (res.subRootBlocked !== true && this.subSheetOpen && this.subTarget !== null) {
        this.openSubReplies(this.subTarget, true);
      }
      return;
    }
    if (res.nextMain !== null) {
      this.comments = res.nextMain;
      if (!blockOnly) {
        this.scheduleMainAvatarScan(this.comments, true);
      }
    }
    if (res.subRootBlocked !== true && res.nextSub !== null) {
      this.subReplies = res.nextSub;
      if (!blockOnly) {
        this.scheduleSubAvatarScan(this.subReplies, true);
      }
    }
  }

  private isAiUnfolded(key: string): boolean {
    return this.unfoldedAiCommentIds.indexOf(key) >= 0;
  }

  private unfoldAiComment(key: string): void {
    this.unfoldedAiCommentIds = appendUniqueId(this.unfoldedAiCommentIds, key);
  }

  private isAiFolded(c: CommentItem, key: string): boolean {
    return AiCommentGuard.shouldFold(c, this.aiCommentFilterMode, this.aiCommentThreshold, this.isAiUnfolded(key));
  }

  private blockDynAiCommentUser(c: CommentItem, forceAsk: boolean = false): void {
    const oid: string = this.dyn.commentOid !== '' ? this.dyn.commentOid : this.dyn.id;
    const ctype: number = this.dyn.commentType > 0 ? this.dyn.commentType : 17;
    this.threadCtrl.blockAiCommentUser(c, oid, ctype, (mid: number) => {
      this.comments = AiCommentGuard.removeMidFromList(this.comments, mid);
      this.subReplies = AiCommentGuard.removeMidFromList(this.subReplies, mid);
      if (this.subTarget !== null && this.subTarget.mid > 0 && this.subTarget.mid === mid) {
        this.subSheetOpen = false;
        this.subTarget = null;
        this.subReplies = [];
        this.threadCtrl.invalidateSubSession();
      }
    }, forceAsk);
  }

  private batchBlockDynAiMids(mids: number[]): void {
    if (mids.length === 0) {
      return;
    }
    this.comments = AiCommentGuard.removeMidsFromList(this.comments, mids);
    this.subReplies = AiCommentGuard.removeMidsFromList(this.subReplies, mids);
  }

  private scheduleMainAvatarScan(list: CommentItem[], resetScope: boolean): void {
    this.threadCtrl.scheduleMainAvatarScan(
      list, this.dyn.authorMid, () => this.comments, (next: CommentItem[]) => { this.comments = next; }, resetScope
    );
  }

  private scheduleSubAvatarScan(list: CommentItem[], resetScope: boolean): void {
    this.threadCtrl.scheduleSubAvatarScan(
      list, this.dyn.authorMid, () => this.subReplies, (next: CommentItem[]) => { this.subReplies = next; }, resetScope
    );
  }

  private async loadFullDetailAndComments(): Promise<void> {
    if (this.dyn.id !== '') {
      const full: DynamicFeedItem | null = await BiliUserApi.fetchDynamicDetail(this.dyn.id);
      await Motion.awaitTransitionSettle(500);
      if (this.pageDisposed) {
        return;
      }
      if (full !== null) {
        this.dyn = DynamicStatStore.mergeDetailItem(this.dyn, full);
      }
    }
    await this.loadComments();
  }

  private isDynUpComment(c: CommentItem): boolean {
    if (c.isUpOwner) {
      return true;
    }
    return this.dyn.authorMid > 0 && c.mid > 0 && c.mid === this.dyn.authorMid;
  }

  private resolveEffectiveCommentOid(): string {
    return this.dyn.commentOid !== '' ? this.dyn.commentOid : this.dyn.id;
  }

  private resolveEffectiveCommentType(): number {
    return this.dyn.commentType > 0 ? this.dyn.commentType : 17;
  }

  private resolvedCommentDisplayCount(): number {
    return Math.max(this.dyn.commentCount, this.commentServerTotal, this.comments.length);
  }

  private async loadComments(): Promise<void> {
    const oid: string = this.resolveEffectiveCommentOid();
    const ctype: number = this.resolveEffectiveCommentType();
    const reqSeq: number = ++this.commentReqSeq;
    const reqSort: number = this.commentSortMode;
    this.threadCtrl.resetMainPagination();
    this.commentHasMore = true;
    this.commentLoadingMore = false;
    this.commentClosed = false;
    this.commentLoadError = '';
    this.commentLoadMoreError = '';
    this.commentFilteredOutCount = 0;
    this.expandedCommentIds = [];
    this.unfoldedAiCommentIds = [];
    this.threadCtrl.invalidateMainScope();
    if (oid === '') {
      this.comments = [];
      this.commentHasMore = false;
      this.commentsLoading = false;
      if (this.pendingCommentJump !== null) {
        void this.consumePendingCommentJump('', ctype);
      }
      return;
    }
    this.commentsLoading = true;
    const seekRpid: string = this.pendingCommentJump !== null
      ? (this.pendingCommentJump.targetRpid !== '' ? this.pendingCommentJump.targetRpid : this.pendingCommentJump.rootId)
      : '';
    try {
      const list: CommentItem[] = await BiliVideoApi.fetchComments(oid, ctype, 1, reqSort, this.dyn.authorMid, undefined, seekRpid);
      await Motion.awaitTransitionSettle(500);
      if (this.pageDisposed || reqSeq !== this.commentReqSeq || reqSort !== this.commentSortMode) {
        return;
      }
      const cmtMeta: CommentFetchMeta = BiliVideoApi.getLastCommentFetchMeta(oid, ctype, reqSort);
      const firstState: MainCommentFirstPageState = resolveMainCommentFirstPageState(list, cmtMeta);
      this.comments = list;
      this.commentClosed = firstState.closed;
      this.commentLoadError = firstState.loadError;
      this.commentFilteredOutCount = firstState.filteredOutCount;
      this.commentHasMore = firstState.hasMore;
      if (firstState.serverTotalCount > 0) {
        this.commentServerTotal = firstState.serverTotalCount;
        if (this.dyn.id !== '') {
          DynamicStatStore.recordCommentServerTotal(this.dyn.id, firstState.serverTotalCount, this.dyn);
          this.dyn = DynamicStatStore.applyToItem(this.dyn);
        }
      }
      this.commentsLoading = false;
      AvatarCache.prefetchComments(list, 24);
      this.scheduleMainAvatarScan(list, true);
      if (this.pendingCommentJump !== null) {
        void this.consumePendingCommentJump(oid, ctype);
      }
    } catch (_e) {
      if (!this.pageDisposed && reqSeq === this.commentReqSeq) {
        this.commentLoadError = '评论加载异常';
        this.commentHasMore = false;
        this.commentsLoading = false;
      }
    }
  }

  private async loadMoreComments(manual: boolean = false): Promise<void> {
    if (this.commentsLoading || this.commentLoadingMore || !this.commentHasMore || this.commentClosed) {
      return;
    }
    const oid: string = this.resolveEffectiveCommentOid();
    const ctype: number = this.resolveEffectiveCommentType();
    if (oid === '') {
      this.commentHasMore = false;
      return;
    }
    const reqSeq: number = this.commentReqSeq;
    const reqSort: number = this.commentSortMode;
    await this.threadCtrl.loadMoreMainComments({
      oid: oid,
      type: ctype,
      sort: reqSort,
      fallbackUpMid: this.dyn.authorMid,
      manual: manual,
      isStillValid: (): boolean => !this.pageDisposed &&
        reqSeq === this.commentReqSeq &&
        reqSort === this.commentSortMode,
      getCurrentList: (): CommentItem[] => this.comments,
      getFilteredOutCount: (): number => this.commentFilteredOutCount,
      onStart: (): void => {
        this.commentLoadingMore = true;
        this.commentLoadMoreError = '';
      },
      onStepApplied: (step: MainCommentLoadMoreStep, newlyFetched: CommentItem[]): void => {
        this.commentLoadMoreError = '';
        this.comments = step.merged;
        this.commentFilteredOutCount = step.nextFilteredOutCount;
        this.commentHasMore = step.hasMore;
        if (step.serverTotalCount > 0) {
          this.commentServerTotal = step.serverTotalCount;
          if (this.dyn.id !== '') {
            DynamicStatStore.recordCommentServerTotal(this.dyn.id, step.serverTotalCount, this.dyn);
            this.dyn = DynamicStatStore.applyToItem(this.dyn);
          }
        }
        if (newlyFetched.length > 0) {
          this.scheduleMainAvatarScan(newlyFetched, false);
        }
      },
      onError: (errMsg: string): void => {
        this.commentLoadMoreError = errMsg;
        this.commentLoadingMore = false;
      },
      onFinish: (): void => {
        this.commentLoadingMore = false;
      }
    });
  }

  private checkCommentsAutoLoad(forceAtEnd: boolean): void {
    if (this.commentsLoading || this.commentLoadingMore || !this.commentHasMore ||
      this.commentClosed || this.comments.length === 0) {
      return;
    }
    let atEnd: boolean = false;
    let yOffset: number = 0;
    try {
      atEnd = this.pageScroller.isAtEnd();
      const off = this.pageScroller.currentOffset();
      if (off !== undefined && off !== null && Number.isFinite(off.yOffset)) {
        yOffset = off.yOffset;
      }
    } catch (_e) {
    }
    if (shouldTriggerScrollLoadMore(
      forceAtEnd, atEnd, yOffset, this.scrollViewH, this.scrollContentH, MAIN_COMMENT_SCROLL_PRELOAD_VP
    )) {
      void this.loadMoreComments(false);
    }
  }

  private mainCommentFooterKind(): MainCommentFooterKind {
    return resolveMainCommentFooterKind(
      this.commentLoadingMore,
      this.commentLoadMoreError,
      this.commentHasMore,
      this.comments.length,
      this.resolvedCommentDisplayCount(),
      BiliHttp.hasLoginCookie()
    );
  }

  private async consumePendingCommentJump(resolvedOid: string, resolvedType: number): Promise<void> {
    const jump: CommentJumpTarget | null = this.pendingCommentJump;
    if (jump === null) {
      return;
    }
    this.pendingCommentJump = null;
    const oid: string = jump.oid !== '' ? jump.oid : resolvedOid;
    const ctype: number = jump.type > 0 ? jump.type : (resolvedType > 0 ? resolvedType : 17);
    const rootId: string = jump.rootId !== '' ? jump.rootId : jump.targetRpid;
    const targetId: string = jump.targetRpid !== '' ? jump.targetRpid : rootId;
    if (oid === '' || rootId === '') {
      return;
    }
    const thread: CommentThreadResult = await BiliVideoApi.fetchCommentThread(
      oid, ctype, rootId, targetId, this.dyn.authorMid
    );
    if (this.pageDisposed) {
      return;
    }
    if (!thread.ok || thread.root === null) {
      Toast.info(thread.errorMsg !== '' ? thread.errorMsg : '未找到对应评论，可能已被删除');
      return;
    }
    const rootItem: CommentItem = thread.root;
    this.highlightMainRpid = rootItem.rpid;
    this.highlightSubRpid = targetId;
    this.comments = prependCommentIfMissing(this.comments, rootItem);
    this.subForceShowRoot = true;
    this.subTarget = rootItem;
    this.subSortMode = this.threadCtrl.bindExternalSubThread(SUB_REPLY_SORT_DEFAULT, 1);
    this.subReplies = thread.replies;
    this.subHasMore = thread.hasMore;
    this.subHasPrev = thread.hasPrev === true;
    this.subLoadingPrev = false;
    this.subLoadingMore = false;
    this.subLoading = false;
    this.subReplyDraft = '';
    this.subReplyPics = [];
    this.subReplyUploading = false;
    this.subEmoteOpen = false;
    const match: CommentJumpMatch = resolveCommentJumpMatch(thread.replies, rootItem.rpid, targetId);
    const matchedSub: CommentItem | null = match.matchedSub;
    this.subReplyTarget = (matchedSub !== null && jump.autoReply !== false) ? matchedSub : null;
    this.subComposerOpen = this.subReplyTarget !== null && isSubReplyFabMode(this.subReplyInputMode);
    this.subSheetOpen = true;
    const targetListIdx: number = computeSubReplyTargetListIndex(
      thread.replies, rootItem.rpid, targetId, true, this.subHasPrev
    );
    if (targetListIdx >= 0) {
      this.clearSubScrollTimer();
      this.subScrollTimer = setTimeout(() => {
        this.subScrollTimer = -1;
        if (!this.pageDisposed && this.subSheetOpen) {
          try {
            this.subListScroller.scrollToIndex(targetListIdx, false, ScrollAlign.CENTER);
          } catch (_e) {
          }
        }
      }, 150);
    }
  }

  private gridImageCols(total: number): number {
    return (total === 2 || total === 4) ? 2 : 3;
  }

  private gridFlatIndex(total: number, rIdx: number, cIdx: number): number {
    return rIdx * this.gridImageCols(total) + cIdx;
  }

  private chunkImages(imgs: string[]): string[][] {
    const cols: number = this.gridImageCols(imgs.length);
    const rows: string[][] = [];
    for (let i = 0; i < imgs.length; i += cols) {
      rows.push(imgs.slice(i, i + cols));
    }
    return rows;
  }

  private openBigImage(url: string, nodeId: string, radiusVp: number = Tokens.rSm): void {
    Haptics.tap();
    HeroTransition.openBigImage(this.getUIContext(), url, nodeId, radiusVp);
  }

  private openBigImageGallery(imgs: string[], idx: number, radiusVp: number = Tokens.rSm, idPrefix: string = ''): void {
    Haptics.tap();
    const prefix: string = idPrefix !== '' ? idPrefix : ('hl_dynd_img_' + this.dyn.id + '_');
    const ids: string[] = [];
    for (let i = 0; i < imgs.length; i++) {
      ids.push(prefix + String(i));
    }
    HeroTransition.openBigImageGallery(this.getUIContext(), imgs, idx, ids, radiusVp);
  }

  private origTarget(): DynamicFeedItem | null {
    return this.dyn.origItem !== undefined ? this.dyn.origItem : null;
  }

  private canOpenOrigDetail(): boolean {
    const orig: DynamicFeedItem | null = this.origTarget();
    return orig !== null && orig.id !== '' && orig.id !== '0' && orig.type !== 'DYNAMIC_TYPE_NONE';
  }

  private hasPgc(d: DynamicFeedItem): boolean {
    return (d.pgcEpId ?? 0) > 0 || (d.pgcSeasonId ?? 0) > 0;
  }

  private isPgcAuthorDyn(d: DynamicFeedItem): boolean {
    return d.isPgcAuthor === true && this.hasPgc(d);
  }

  private pgcCoverOf(d: DynamicFeedItem): string {
    if (d.pgcCover !== undefined && d.pgcCover !== '') {
      return d.pgcCover;
    }
    if (d.images.length > 0 && d.images[0] !== '') {
      return d.images[0];
    }
    return d.authorFace;
  }

  private pgcTitleOf(d: DynamicFeedItem): string {
    if (d.pgcTitle !== undefined && d.pgcTitle !== '') {
      return d.pgcTitle;
    }
    if (d.text !== '') {
      return d.text;
    }
    return d.authorName !== '' ? d.authorName : '追剧更新';
  }

  private pgcBadgeOf(d: DynamicFeedItem): string {
    return (d.pgcBadge !== undefined && d.pgcBadge !== '') ? d.pgcBadge : '追剧';
  }

  private openBangumi(d: DynamicFeedItem, heroNodeId: string = '', radiusVp: number = Tokens.rMd): void {
    const safeSid: number = (d.pgcSeasonId ?? 0) > 0 ? Math.floor(d.pgcSeasonId ?? 0) : 0;
    const safeEp: number = (d.pgcEpId ?? 0) > 0 ? Math.floor(d.pgcEpId ?? 0) : 0;
    if (safeSid <= 0 && safeEp <= 0) {
      return;
    }
    Haptics.tap();
    if (heroNodeId !== '') {
      HeroTransition.captureForPlayer(
        this.getUIContext(),
        heroNodeId,
        radiusVp,
        HeroTransition.playerMatchKey('', 0, safeSid, safeEp)
      );
    } else {
      HeroTransition.clearPendingPlayerSource();
    }
    PlayPreloadCache.warmBangumi(safeSid, safeEp, false);
    const p: PlayerRouteParam = {
      bvid: '',
      aid: 0,
      cid: 0,
      title: this.pgcTitleOf(d),
      cover: this.pgcCoverOf(d),
      ownerName: d.authorName !== '' ? d.authorName : this.pgcBadgeOf(d),
      ownerMid: 0,
      ownerFace: d.authorFace,
      duration: 0,
      geoId: 'dynd_pgc_' + String(safeEp > 0 ? safeEp : safeSid),
      isLive: false,
      roomId: 0,
      isBangumi: true,
      seasonId: safeSid > 0 ? safeSid : undefined,
      epId: safeEp > 0 ? safeEp : undefined
    };
    pushFreshPlayerRoute(this.stack, p);
  }

  private canOpenOrigAuthor(): boolean {
    const orig: DynamicFeedItem | null = this.origTarget();
    return orig !== null && (orig.authorMid > 0 || this.isPgcAuthorDyn(orig));
  }

  private origAuthorDisplayName(): string {
    const orig: DynamicFeedItem | null = this.origTarget();
    if (orig !== null && orig.authorMid > 0) {
      const name: string = orig.authorName !== '' ? orig.authorName : this.dyn.origAuthorName;
      return PrefsStore.formatUpName(orig.authorMid, name);
    }
    return this.dyn.origAuthorName;
  }

  private openOrigAuthor(): void {
    const orig: DynamicFeedItem | null = this.origTarget();
    if (orig !== null && this.isPgcAuthorDyn(orig)) {
      this.openBangumi(orig);
      return;
    }
    if (orig !== null && orig.authorMid > 0) {
      this.openUp(orig.authorMid, orig.authorName !== '' ? orig.authorName : this.dyn.origAuthorName, orig.authorFace);
      return;
    }
    if (this.canOpenOrigDetail()) {
      this.openOrigDynamic();
    }
  }

  private openOrigDynamic(): void {
    if ((Date.now() - this.lastCommentLinkTapAt) < 280) {
      return;
    }
    const orig: DynamicFeedItem | null = this.origTarget();
    if (orig === null || orig.id === '' || orig.id === '0' || orig.type === 'DYNAMIC_TYPE_NONE') {
      return;
    }
    Haptics.tap();
    if (orig.type === 'DYNAMIC_TYPE_ARTICLE') {
      const ap: ArticleDetailRouteParam = {
        id: orig.id,
        isOpus: true,
        title: orig.videoTitle !== '' ? orig.videoTitle : orig.text.substring(0, 36),
        cover: orig.images.length > 0 ? orig.images[0] : '',
        authorName: orig.authorName,
        authorMid: orig.authorMid
      };
      this.stack.pushPathByName('article_detail', ap);
      return;
    }
    const p: DynamicDetailRouteParam = { item: orig, focusComment: false };
    this.stack.pushPathByName('dynamic_detail', p);
  }

  private openUp(mid: number, name: string, face: string): void {
    if (mid <= 0) {
      return;
    }
    Haptics.tap();
    const p: UpSpaceRouteParam = { mid: mid, name: name, face: face };
    this.stack.pushPathByName('up_space', p);
  }

  private openCommentAuthorSpace(c: CommentItem, closeSubSheet: boolean = false): void {
    const up: UpSpaceRouteParam | null = buildCommentUpSpaceRoute(c);
    if (up === null) {
      return;
    }
    Haptics.tap();
    if (closeSubSheet) {
      this.subSheetOpen = false;
    }
    this.stack.pushPathByName('up_space', up);
  }

  private openVideo(bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string): void {
    if (bvid === '') {
      return;
    }
    Haptics.tap();
    PlayPreloadCache.warmVideo(bvid, 0);
    const p: PlayerRouteParam = {
      bvid: bvid,
      aid: aid,
      cid: 0,
      title: title,
      cover: cover,
      ownerName: upName,
      ownerMid: upMid,
      ownerFace: upFace,
      duration: 0,
      geoId: 'dynd_v_' + bvid
    };
    pushFreshPlayerRoute(this.stack, p);
  }

  private openLiveRoom(roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string): void {
    if (roomId <= 0) {
      return;
    }
    HeroTransition.clearPendingPlayerSource();
    Haptics.tap();
    const p: PlayerRouteParam = {
      bvid: '',
      aid: roomId,
      cid: roomId,
      title: title !== '' ? title : (upName + ' 的直播间'),
      cover: cover !== '' ? cover : upFace,
      ownerName: upName,
      ownerMid: upMid,
      ownerFace: upFace,
      duration: 0,
      isLive: true,
      roomId: roomId
    };
    pushFreshPlayerRoute(this.stack, p);
  }

  private toggleDynLike(): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    if (this.likingDyn || this.dyn.id === '') {
      return;
    }
    const cur: DynamicFeedItem = DynamicStatStore.applyToDetailItem(this.dyn);
    const prevLiked: boolean = cur.isLiked;
    const prevLikeCount: number = cur.likeCount;
    const prevMutAt: number = DynamicStatStore.getLikeMutatedAt(cur.id);
    const nextLiked: boolean = !prevLiked;
    const optimisticCount: number = computeResolvedLikeCount(prevLiked, prevLikeCount, nextLiked, false);
    this.likingDyn = true;
    Haptics.tap();
    DynamicStatStore.recordLikeMutation(
      cur.id,
      nextLiked,
      optimisticCount,
      cur.commentCount,
      cur.forwardCount,
      cur
    );
    this.dyn = cloneDynamicItemWithStat(cur, {
      likeCount: optimisticCount,
      commentCount: cur.commentCount,
      forwardCount: cur.forwardCount,
      isLiked: nextLiked
    });
    void BiliUserApi.thumbDynamicDetailed(cur, nextLiked).then((res: DynamicThumbResult) => {
      this.likingDyn = false;
      if (this.pageDisposed) {
        return;
      }
      if (res.ok) {
        const finalLiked: boolean = res.liked;
        const finalCount: number = computeResolvedLikeCount(prevLiked, prevLikeCount, finalLiked, res.alreadySynced === true);
        DynamicStatStore.recordLikeMutation(
          cur.id,
          finalLiked,
          finalCount,
          cur.commentCount,
          cur.forwardCount,
          cur
        );
        this.dyn = cloneDynamicItemWithStat(this.dyn, {
          likeCount: finalCount,
          commentCount: this.dyn.commentCount,
          forwardCount: this.dyn.forwardCount,
          isLiked: finalLiked
        });
        if (res.alreadySynced === true) {
          Toast.info(finalLiked ? '你已赞过该内容' : '已取消点赞');
        }
      } else {
        DynamicStatStore.revertLikeMutation(cur.id, prevLiked, prevLikeCount, prevMutAt);
        this.dyn = cloneDynamicItemWithStat(this.dyn, {
          likeCount: prevLikeCount,
          commentCount: this.dyn.commentCount,
          forwardCount: this.dyn.forwardCount,
          isLiked: prevLiked
        });
        Toast.err(res.message !== '' ? res.message : '点赞操作失败');
      }
    }).catch(() => {
      this.likingDyn = false;
      if (this.pageDisposed) {
        return;
      }
      DynamicStatStore.revertLikeMutation(cur.id, prevLiked, prevLikeCount, prevMutAt);
      this.dyn = cloneDynamicItemWithStat(this.dyn, {
        likeCount: prevLikeCount,
        commentCount: this.dyn.commentCount,
        forwardCount: this.dyn.forwardCount,
        isLiked: prevLiked
      });
      Toast.err('网络异常，请检查网络后重试');
    });
  }

  private submitRepost(): void {
    if (this.repostSending) {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    this.repostSending = true;
    Haptics.confirm();
    void BiliUserApi.repostDynamic(this.dyn.id, this.repostDraft).then((ok: boolean) => {
      this.repostSending = false;
      if (this.pageDisposed) {
        return;
      }
      if (ok) {
        if (this.dyn.id !== '') {
          DynamicStatStore.recordForwardDelta(this.dyn.id, 1, this.dyn);
          this.dyn = DynamicStatStore.applyToItem(this.dyn);
        }
        this.repostSheetOpen = false;
        this.repostEmoteOpen = false;
        this.repostDraft = '';
        Haptics.success();
        Toast.ok('已转发该条动态');
      } else {
        Toast.err('转发失败');
      }
    }).catch(() => {
      this.repostSending = false;
      if (!this.pageDisposed) {
        Toast.err('转发失败');
      }
    });
  }

  private async pickMainCommentPics(): Promise<void> {
    if (this.commentUploading) {
      return;
    }
    const next: UploadedDynPic[] | null = await pickAndUploadCommentPics(
      this.commentPics,
      9,
      (u: boolean) => { this.commentUploading = u; }
    );
    if (next !== null) {
      this.commentPics = next;
    }
  }

  private async pickSubCommentPics(): Promise<void> {
    if (this.subReplyUploading) {
      return;
    }
    const next: UploadedDynPic[] | null = await pickAndUploadCommentPics(
      this.subReplyPics,
      9,
      (u: boolean) => { this.subReplyUploading = u; }
    );
    if (next !== null) {
      this.subReplyPics = next;
    }
  }

  private submitComment(): void {
    const msg: string = this.commentDraft.trim();
    if (msg === '' && this.commentPics.length === 0) {
      return;
    }
    if (this.commentUploading) {
      Toast.info('图片正在上传，请稍候...');
      return;
    }
    const oid: string = this.dyn.commentOid !== '' ? this.dyn.commentOid : this.dyn.id;
    const ctype: number = this.dyn.commentType > 0 ? this.dyn.commentType : 17;
    const rootId: string = this.replyToTarget !== null ? this.replyToTarget.rpid : '';
    const pics: UploadedDynPic[] = this.commentPics.slice();
    const atMap: Record<string, number> = buildMentionAtNameToMidPayload(msg, this.commentSelectedMentions);
    Haptics.confirm();
    this.threadCtrl.postComment(oid, ctype, msg, rootId, '', pics, (ok: boolean) => {
      if (ok) {
        const rawPosted: CommentItem | null = BiliVideoApi.lastPostedComment;
        const postedIsUp: boolean = rawPosted !== null && this.isDynUpComment(rawPosted);
        const posted: CommentItem | null = (rawPosted !== null && postedIsUp && !rawPosted.isUpOwner)
          ? cloneCommentWithOwnerFlag(rawPosted, true)
          : rawPosted;
        if (this.dyn.id !== '') {
          DynamicStatStore.recordCommentDelta(this.dyn.id, 1, this.dyn);
          this.dyn = DynamicStatStore.applyToItem(this.dyn);
        }
        this.commentDraft = '';
        this.commentPics = [];
        this.replyToTarget = null;
        this.commentComposeOpen = false;
        this.commentMentionQuery = null;
        this.commentMentionDismissedStart = -1;
        this.commentMentionNames = [];
        this.commentSelectedMentions = {};
        if (rootId !== '') {
          // 直接回复某条主评论时原地更新回复计数与外层预览，绝不重载整表跳回第一条
          this.comments = adjustCommentReplyCountInList(this.comments, rootId, 1, '', postedIsUp, posted);
          if (this.subTarget !== null && this.subTarget.rpid === rootId) {
            this.subTarget = cloneCommentWithReplyDelta(this.subTarget, 1, '', postedIsUp, posted);
          }
          if (this.commentServerTotal > 0) {
            this.commentServerTotal = this.commentServerTotal + 1;
          }
        } else {
          void this.loadComments();
        }
      }
    }, Object.keys(atMap).length > 0 ? atMap : undefined);
  }

  private cloneCommentWithLike(cur: CommentItem, nextLiked: boolean): CommentItem {
    const delta: number = (cur.isLiked === nextLiked) ? 0 : (nextLiked ? 1 : -1);
    return cloneCommentWithUpdates(cur, nextLiked, cur.likeCount + delta, nextLiked ? false : cur.isDisliked);
  }

  private syncMainAndSubTargetLike(rpid: string, nextLiked: boolean): void {
    if (this.subTarget !== null && this.subTarget.rpid === rpid) {
      this.subTarget = this.cloneCommentWithLike(this.subTarget, nextLiked);
    }
    let changed: boolean = false;
    const cloned: CommentItem[] = this.comments.slice();
    for (let i = 0; i < cloned.length; i++) {
      if (cloned[i].rpid === rpid) {
        cloned[i] = this.cloneCommentWithLike(cloned[i], nextLiked);
        changed = true;
      }
    }
    if (changed) {
      this.comments = cloned;
    }
  }

  private toggleCommentLike(c: CommentItem, _idx: number): void {
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号');
      return;
    }
    const nextLiked: boolean = !c.isLiked;
    Haptics.tap();
    void BiliVideoApi.likeComment(c.oid, c.type, c.rpid, nextLiked).then((ok: boolean) => {
      if (ok && !this.pageDisposed) {
        this.syncMainAndSubTargetLike(c.rpid, nextLiked);
      } else if (!ok) {
        Toast.err('点赞失败，请稍后重试');
      }
    });
  }

  private toggleSubRootLike(): void {
    if (this.subTarget === null) {
      return;
    }
    this.toggleCommentLike(this.subTarget, -1);
  }

  private hasDynUpReplied(c: CommentItem): boolean {
    return hasOwnerReplied(c, this.dyn.authorMid);
  }

  private isLongCommentText(text: string): boolean {
    return isLongCommentText(text);
  }

  private isCommentExpanded(key: string): boolean {
    return this.expandedCommentIds.indexOf(key) >= 0;
  }

  private toggleCommentExpanded(key: string): void {
    Haptics.tick();
    this.expandedCommentIds = toggleIdInList(this.expandedCommentIds, key);
  }

  private toggleSubReplyLike(c: CommentItem, _idx: number): void {
    this.threadCtrl.toggleLikeInList(c, () => this.subReplies, (next: CommentItem[]) => { this.subReplies = next; });
  }

  private isMainMentionPickerVisible(): boolean {
    return this.commentMentionQuery !== null &&
      this.commentMentionQuery.replaceStart !== this.commentMentionDismissedStart;
  }

  private isSubMentionPickerVisible(): boolean {
    return this.subMentionQuery !== null &&
      this.subMentionQuery.replaceStart !== this.subMentionDismissedStart;
  }

  private localMainMentionCandidates(): CommentMentionUser[] {
    return buildLocalMentionCandidates(this.dyn.authorMid, this.dyn.authorName, this.dyn.authorFace, this.comments, undefined, 12);
  }

  private localSubMentionCandidates(): CommentMentionUser[] {
    const extra: CommentItem[] = [];
    if (this.subTarget !== null) {
      extra.push(this.subTarget);
    }
    if (this.subReplyTarget !== null) {
      extra.push(this.subReplyTarget);
    }
    return buildLocalMentionCandidates(this.dyn.authorMid, this.dyn.authorName, this.dyn.authorFace, this.subReplies, extra, 12);
  }

  private handleMainMentionButtonTap(): void {
    Haptics.tick();
    if (this.isMainMentionPickerVisible()) {
      this.commentMentionDismissedStart = this.commentMentionQuery !== null ? this.commentMentionQuery.replaceStart : -1;
      return;
    }
    if (this.commentEmoteOpen) {
      this.commentEmoteOpen = false;
    }
    if (this.commentMentionQuery !== null) {
      this.commentMentionDismissedStart = -1;
      return;
    }
    this.commentMentionDismissedStart = -1;
    this.commentInputCtrl.insertText('@');
  }

  private handlePickMainMention(u: CommentMentionUser): void {
    const q: ActiveMentionSpanQuery | null = this.commentMentionQuery;
    this.commentSelectedMentions[u.uname] = u.mid;
    this.commentMentionQuery = null;
    this.commentMentionDismissedStart = -1;
    this.commentInputCtrl.insertMention(
      u.uname,
      q !== null ? q.replaceStart : -1,
      q !== null ? q.replaceEnd : -1
    );
  }

  private handleSubMentionButtonTap(): void {
    Haptics.tick();
    if (this.isSubMentionPickerVisible()) {
      this.subMentionDismissedStart = this.subMentionQuery !== null ? this.subMentionQuery.replaceStart : -1;
      return;
    }
    if (this.subEmoteOpen) {
      this.subEmoteOpen = false;
    }
    if (this.subMentionQuery !== null) {
      this.subMentionDismissedStart = -1;
      return;
    }
    this.subMentionDismissedStart = -1;
    this.subInputCtrl.insertText('@');
  }

  private handlePickSubMention(u: CommentMentionUser): void {
    const q: ActiveMentionSpanQuery | null = this.subMentionQuery;
    this.subSelectedMentions[u.uname] = u.mid;
    this.subMentionQuery = null;
    this.subMentionDismissedStart = -1;
    this.subInputCtrl.insertMention(
      u.uname,
      q !== null ? q.replaceStart : -1,
      q !== null ? q.replaceEnd : -1
    );
  }

  private submitSubReplyNow(): void {
    const raw: string = this.subReplyDraft.trim();
    if ((raw === '' && this.subReplyPics.length === 0) || this.subTarget === null) {
      return;
    }
    if (this.subReplyUploading) {
      Toast.info('图片正在上传，请稍候...');
      return;
    }
    const root: CommentItem = this.subTarget;
    const childTarget: CommentItem | null = this.subReplyTarget;
    const textPart: string = raw !== '' ? raw : '[图片]';
    const finalMsg: string = formatSubReplyContent(textPart, childTarget);
    const targetRpid: string = childTarget !== null ? childTarget.rpid : '';
    const parentId: string = childTarget !== null ? childTarget.rpid : root.rpid;
    const pics: UploadedDynPic[] = this.subReplyPics.slice();
    const atMap: Record<string, number> = buildMentionAtNameToMidPayload(raw, this.subSelectedMentions);
    Haptics.confirm();
    this.threadCtrl.postComment(root.oid, root.type, finalMsg, root.rpid, parentId, pics, (ok: boolean) => {
      if (!ok) {
        return;
      }
      if (this.dyn.id !== '') {
        DynamicStatStore.recordCommentDelta(this.dyn.id, 1, this.dyn);
        this.dyn = DynamicStatStore.applyToItem(this.dyn);
      }
      const rawPosted: CommentItem | null = BiliVideoApi.lastPostedComment;
      const postedIsUp: boolean = rawPosted !== null && this.isDynUpComment(rawPosted);
      const posted: CommentItem | null = (rawPosted !== null && postedIsUp && !rawPosted.isUpOwner)
        ? cloneCommentWithOwnerFlag(rawPosted, true)
        : rawPosted;
      this.subReplyDraft = '';
      this.subReplyPics = [];
      this.subReplyTarget = null;
      this.subEmoteOpen = false;
      this.subComposerOpen = false;
      this.subMentionQuery = null;
      this.subMentionDismissedStart = -1;
      this.subMentionNames = [];
      this.subSelectedMentions = {};
      this.clearSubComposerFocusTimer();
      this.subInputCtrl.stopEditing();
      if (this.subTarget !== null && this.subTarget.rpid === root.rpid) {
        this.subTarget = cloneCommentWithReplyDelta(this.subTarget, 1, '', postedIsUp, posted);
      }
      this.comments = adjustCommentReplyCountInList(this.comments, root.rpid, 1, '', postedIsUp, posted);
      if (this.commentServerTotal > 0) {
        this.commentServerTotal = this.commentServerTotal + 1;
      }
      this.threadCtrl.refreshSubRepliesAfterPost({
        root: root,
        posted: posted,
        replyTargetRpid: targetRpid,
        fallbackUpMid: this.dyn.authorMid,
        currentHasPrev: this.subHasPrev,
        currentHasMore: this.subHasMore,
        getActiveRootRpid: (): string => this.subTarget !== null ? this.subTarget.rpid : '',
        getCurrentList: (): CommentItem[] => this.subReplies,
        onResult: (nextList: CommentItem[], hasMore: boolean, preservePosition?: boolean) => {
          if (nextList.length > 0) {
            this.subReplies = nextList;
            this.subHasMore = hasMore;
            if (preservePosition !== true) {
              this.subHasPrev = false;
              this.subLoadingPrev = false;
              this.scheduleSubAvatarScan(nextList, true);
            } else if (posted !== null && posted.rpid !== '') {
              this.scheduleSubAvatarScan([posted], false);
            }
          }
        }
      });
    }, Object.keys(atMap).length > 0 ? atMap : undefined);
  }

  private confirmDeleteMainComment(c: CommentItem): void {
    if (!BiliVideoApi.canDeleteComment(c, this.dyn.authorMid)) {
      return;
    }
    Haptics.tap();
    AppCtx.confirm('删除评论', '确定要删除这条评论吗？删除后无法恢复。', '删除', () => {
      this.threadCtrl.deleteComment(c, this.dyn.commentOid, this.dyn.commentType, () => {
        this.comments = removeCommentByRpid(this.comments, c.rpid);
        if (this.dyn.id !== '') {
          DynamicStatStore.recordCommentDelta(this.dyn.id, -1, this.dyn);
          this.dyn = DynamicStatStore.applyToItem(this.dyn);
        }
        if (this.subTarget !== null && this.subTarget.rpid === c.rpid) {
          this.subSheetOpen = false;
          this.subTarget = null;
          this.subReplies = [];
          this.subReplyTarget = null;
        }
      });
    }, true);
  }

  private confirmDeleteSubReply(c: CommentItem): void {
    if (!BiliVideoApi.canDeleteComment(c, this.dyn.authorMid)) {
      return;
    }
    Haptics.tap();
    AppCtx.confirm('删除回复', '确定要删除这条回复吗？删除后无法恢复。', '删除', () => {
      const root: CommentItem | null = this.subTarget;
      const fallbackOid: string = root !== null ? root.oid : this.dyn.commentOid;
      const fallbackType: number = root !== null && root.type > 0 ? root.type : this.dyn.commentType;
      this.threadCtrl.deleteComment(c, fallbackOid, fallbackType, () => {
        this.subReplies = removeCommentByRpid(this.subReplies, c.rpid);
        if (root !== null) {
          if (this.subTarget !== null && this.subTarget.rpid === root.rpid) {
            this.subTarget = cloneCommentWithReplyDelta(this.subTarget, -1, c.rpid);
          }
          this.comments = adjustCommentReplyCountInList(this.comments, root.rpid, -1, c.rpid);
        }
        if (this.dyn.id !== '') {
          DynamicStatStore.recordCommentDelta(this.dyn.id, -1, this.dyn);
          this.dyn = DynamicStatStore.applyToItem(this.dyn);
        }
        if (this.subReplyTarget !== null && this.subReplyTarget.rpid === c.rpid) {
          this.subReplyTarget = null;
        }
      });
    }, true);
  }

  private openSubReplies(c: CommentItem, preserveSort: boolean = false, targetSub?: CommentItem): void {
    Haptics.tap();
    this.clearSubScrollTimer();
    const anchorRpid: string = (targetSub !== undefined && targetSub.rpid !== '' && targetSub.rpid !== c.rpid)
      ? targetSub.rpid : '';
    this.subForceShowRoot = false;
    this.highlightSubRpid = anchorRpid;
    this.subHasPrev = false;
    this.subLoadingPrev = false;
    this.subTarget = c;
    this.subReplyTarget = null;
    this.subReplyDraft = '';
    this.subReplyPics = [];
    this.subReplyUploading = false;
    this.subEmoteOpen = false;
    this.subComposerOpen = false;
    this.clearSubComposerFocusTimer();
    this.subReplies = HomeFilterEngine.filterLocalBlockedComments(c.subReplies.slice());
    const wasSubSheetOpen: boolean = this.subSheetOpen;
    const openedAtMs: number = Date.now();
    this.subSheetOpen = true;
    if (wasSubSheetOpen) {
      try {
        this.subListScroller.scrollToIndex(0, false);
      } catch (_se) {
      }
    }
    this.threadCtrl.loadSubRepliesFirstPage({
      root: c,
      fallbackUpMid: this.dyn.authorMid,
      preserveSort: preserveSort,
      anchorRpid: anchorRpid,
      getActiveRootRpid: (): string => this.subTarget !== null ? this.subTarget.rpid : '',
      onStart: (effectiveSort: number) => {
        this.subSortMode = effectiveSort;
        this.subHasMore = true;
        this.subHasPrev = false;
        this.subLoadingPrev = false;
        this.subLoadingMore = false;
        this.subLoading = true;
      },
      onResult: (list: CommentItem[], hasMore: boolean, _effectiveSort: number, fetchOk?: boolean, hasPrev?: boolean) => {
        if (list.length > 0 || fetchOk === true) {
          this.subReplies = list;
          if (list.length > 0) {
            this.scheduleSubAvatarScan(list, true);
          }
        }
        this.subHasMore = hasMore;
        this.subHasPrev = hasPrev === true;
        this.subLoading = false;
        if (anchorRpid !== '') {
          const showRoot: boolean = shouldShowSubReplyRoot(true, this.subForceShowRoot, this.subReplyShowRoot);
          const targetIdx: number = computeSubReplyTargetListIndex(
            this.subReplies, c.rpid, anchorRpid, showRoot, this.subHasPrev && this.subReplies.length > 0
          );
          if (targetIdx >= 0) {
            this.clearSubScrollTimer();
            const delayMs: number = computeSubReplyScrollDelayMs(wasSubSheetOpen, openedAtMs, Date.now());
            this.subScrollTimer = setTimeout(() => {
              this.subScrollTimer = -1;
              if (!this.pageDisposed && this.subSheetOpen &&
                this.subTarget !== null && this.subTarget.rpid === c.rpid) {
                try {
                  this.subListScroller.scrollToIndex(targetIdx, false, ScrollAlign.CENTER);
                } catch (_e) {
                }
              }
            }, delayMs);
          } else {
            this.highlightSubRpid = '';
          }
        }
      }
    });
  }

  private switchSubReplySort(mode: number): void {
    if (this.subTarget === null) {
      return;
    }
    this.clearSubScrollTimer();
    this.threadCtrl.switchSubReplySort({
      root: this.subTarget,
      nextMode: mode,
      fallbackUpMid: this.dyn.authorMid,
      getActiveRootRpid: (): string => this.subTarget !== null ? this.subTarget.rpid : '',
      onStart: (effectiveSort: number) => {
        this.highlightSubRpid = '';
        this.subSortMode = effectiveSort;
        this.subHasMore = true;
        this.subHasPrev = false;
        this.subLoadingPrev = false;
        this.subLoadingMore = false;
        this.subLoading = true;
        this.subReplies = [];
      },
      onResult: (list: CommentItem[], hasMore: boolean) => {
        this.subReplies = list;
        if (list.length > 0) {
          this.scheduleSubAvatarScan(list, true);
        }
        this.subHasMore = hasMore;
        this.subLoading = false;
        try {
          this.subListScroller.scrollToIndex(0, false);
        } catch (_se) {
        }
      }
    });
  }

  private loadMoreSubReplies(): void {
    if (this.subTarget === null || this.subLoading || this.subLoadingMore || !this.subHasMore) {
      return;
    }
    void this.threadCtrl.loadMoreSubReplies({
      root: this.subTarget,
      fallbackUpMid: this.dyn.authorMid,
      getActiveRootRpid: (): string => this.subTarget !== null ? this.subTarget.rpid : '',
      getCurrentList: (): CommentItem[] => this.subReplies,
      onStart: () => {
        this.subLoadingMore = true;
      },
      onMerged: (nextList: CommentItem[], newlyFetched: CommentItem[], hasMore: boolean) => {
        this.subReplies = nextList;
        this.subHasMore = hasMore;
        if (newlyFetched.length > 0) {
          this.scheduleSubAvatarScan(newlyFetched, false);
        }
      },
      onFinish: () => {
        this.subLoadingMore = false;
      }
    });
  }

  private loadPrevSubReplies(): void {
    if (this.subTarget === null || this.subLoading || this.subLoadingPrev || !this.subHasPrev) {
      return;
    }
    const activeRootRpid: string = this.subTarget.rpid;
    void this.threadCtrl.loadPrevSubReplies({
      root: this.subTarget,
      fallbackUpMid: this.dyn.authorMid,
      getActiveRootRpid: (): string => this.subTarget !== null ? this.subTarget.rpid : '',
      getCurrentList: (): CommentItem[] => this.subReplies,
      onStart: () => {
        this.subLoadingPrev = true;
      },
      onPrepended: (nextList: CommentItem[], newlyFetched: CommentItem[], addedCount: number, hasPrev: boolean) => {
        this.subReplies = nextList;
        this.subHasPrev = hasPrev;
        if (newlyFetched.length > 0) {
          this.scheduleSubAvatarScan(newlyFetched, false);
        }
        if (addedCount > 0) {
          const showRoot: boolean = shouldShowSubReplyRoot(true, this.subForceShowRoot, this.subReplyShowRoot);
          const leading: number = (showRoot ? 1 : 0) + (hasPrev ? 1 : 0);
          const boundaryIdx: number = leading + addedCount;
          this.clearSubScrollTimer();
          this.subScrollTimer = setTimeout(() => {
            this.subScrollTimer = -1;
            if (!this.pageDisposed && this.subSheetOpen &&
              this.subTarget !== null && this.subTarget.rpid === activeRootRpid) {
              try {
                this.subListScroller.scrollToIndex(boundaryIdx, false, ScrollAlign.CENTER);
              } catch (_e) {
              }
            }
          }, 40);
        }
      },
      onFinish: () => {
        this.subLoadingPrev = false;
      }
    });
  }

  private openCommentLink(link: CommentJumpLink, closeSubSheet: boolean = false): void {
    this.lastCommentLinkTapAt = Date.now();
    void BiliLinkNavigator.open({
      stack: this.stack,
      rawUrl: link.url !== '' ? link.url : link.key,
      titleHint: link.title,
      linkKind: link.kind,
      picUrls: link.picUrls,
      picRid: link.picRid,
      onBeforeNavigate: () => {
        if (closeSubSheet) {
          this.subSheetOpen = false;
        }
      }
    });
  }

  @Builder
  subReplyDrawer() {
    Column({ space: 0 }) {
      // 紧凑顶栏：不重复展示楼主原评，释放全部可视区给楼中楼回复滚动浏览
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(this.subTarget !== null ? ('回复 @' + this.subTarget.uname) : '全部回复')
            .fontSize(Tokens.fsSection)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.subTarget !== null) {
            Text('共 ' + Math.max(this.subTarget.replyCount, this.subReplies.length) + ' 条回复')
              .fontSize(11)
              .fontColor(this.pal.dim2)
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        if (shouldShowSubReplyHeaderLikePill(this.subTarget !== null, false, this.subForceShowRoot, this.subReplyShowRoot) && this.subTarget !== null) {
          Row({ space: 4 }) {
            SymbolGlyph(this.subTarget.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
              .fontSize(14.5)
              .fontColor([this.subTarget.isLiked ? this.pal.accent : this.pal.dim])
            Text(this.subTarget.likeCount > 0 ? Format.count(this.subTarget.likeCount) : '赞楼主')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.subTarget.isLiked ? this.pal.accent : this.pal.dim)
              .maxLines(1)
          }
          .id('dyn_sub_header_root_like_btn')
          .accessibilityText(this.subTarget.isLiked ? '取消点赞楼主评论' : '点赞楼主评论')
          .height(34)
          .padding({ left: 11, right: 12 })
          .borderRadius(this.subCommentBox().chipRadius)
          .backgroundColor(this.subTarget.isLiked ? this.pal.accentSoft : this.pal.surface2)
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
          .onClick(() => {
            this.toggleSubRootLike();
          })
        }

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([this.pal.dim])
        }
        .width(32)
        .height(32)
        .borderRadius(16)
        .backgroundColor(this.pal.surface2)
        .onClick(() => {
          this.subSheetOpen = false;
        })
      }
      .width('100%')
      .padding({
        left: this.subCommentBox().continuous ? this.subCommentBox().padH : 16,
        right: this.subCommentBox().continuous ? this.subCommentBox().padH : 16,
        top: this.subCommentBox().continuous ? 16 : 20,
        bottom: this.subCommentBox().continuous ? 10 : 12
      })
      .border({ width: { bottom: 0.5 }, color: this.pal.lineSoft })

      if (this.subTarget !== null) {
        SubReplySortBar({
          sortMode: this.subSortMode,
          idPrefix: 'dyn',
          horizontalPad: 16,
          onSelectSort: (mode: number) => {
            this.switchSubReplySort(mode);
          }
        })
      }

      Stack({ alignContent: Alignment.TopStart }) {
        Column() {
      if (shouldShowSubReplyFullLoading(this.subLoading, this.subReplies.length, this.subTarget !== null, this.subForceShowRoot, this.subReplyShowRoot)) {
        Column() {
          LoadingProgress().width(26).height(26).color(this.pal.accent)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else if (shouldShowSubReplyFullEmpty(this.subLoading, this.subReplies.length, this.subTarget !== null, this.subForceShowRoot, this.subReplyShowRoot)) {
        Column() {
          Text('暂无回复').fontSize(Tokens.fsFoot).fontColor(this.pal.dim2)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: this.subCommentBox().listSpace, scroller: this.subListScroller }) {
          if (shouldShowSubReplyRoot(this.subTarget !== null, this.subForceShowRoot, this.subReplyShowRoot) && this.subTarget !== null) {
            ListItem() {
              SubReplyRootBlock({
                root: this.subTarget,
                replyCount: Math.max(this.subTarget.replyCount, this.subReplies.length),
                isUpOwner: this.isDynUpComment(this.subTarget),
                isHighlighted: this.highlightSubRpid !== '' && this.highlightSubRpid === this.subTarget.rpid,
                horizontalPad: 16,
                thumbSize: 72,
                keyPrefix: 'dsubr_',
                canDelete: BiliVideoApi.canDeleteComment(this.subTarget, this.dyn.authorMid),
                onOpenUpSpace: (rc: CommentItem) => {
                  this.openCommentAuthorSpace(rc, true);
                },
                onOpenLink: (link: CommentJumpLink) => {
                  this.openCommentLink(link, true);
                },
                onDelete: (rc: CommentItem) => {
                  this.confirmDeleteMainComment(rc);
                },
                onToggleLike: (_rc: CommentItem) => {
                  this.toggleSubRootLike();
                },
                onReplyRoot: (_rc: CommentItem) => {
                  this.subReplyTarget = null;
                  this.openSubComposerAndFocus();
                }
              })
            }
          }
          if (this.subReplies.length === 0 && this.subLoading) {
            ListItem() {
              Column() {
                LoadingProgress().width(24).height(24).color(this.pal.accent)
              }
              .width('100%')
              .padding({ top: 32, bottom: 24 })
              .alignItems(HorizontalAlign.Center)
            }
          } else if (this.subReplies.length === 0 && !this.subLoading) {
            ListItem() {
              Column() {
                Text(resolveSubReplyEmptyHint(this.subReplyInputMode, this.isSubFabAnchoredLeft()))
                  .fontSize(Tokens.fsFoot)
                  .fontColor(this.pal.dim2)
              }
              .width('100%')
              .padding({ top: 32, bottom: 24 })
              .alignItems(HorizontalAlign.Center)
            }
          }
          if (this.subHasPrev && this.subReplies.length > 0) {
            ListItem() {
              SubReplyLoadPrevBar({
                loading: this.subLoadingPrev,
                idPrefix: 'dyn',
                onLoadPrev: () => {
                  this.loadPrevSubReplies();
                }
              })
            }
          }
          ForEach(this.subReplies, (c: CommentItem, sIdx: number) => {
            ListItem() {
              if (this.isAiFolded(c, 'dsub_' + c.rpid) && c.rpid !== this.highlightSubRpid) {
                Row() {
                  AiCommentFoldBar({
                    reason: c.aiBotReason ?? '',
                    score: c.aiBotScore ?? 0,
                    isRuleHit: c.aiBotRuleHit === true,
                    canBlock: c.mid > 0,
                    compact: true,
                    onExpand: () => { this.unfoldAiComment('dsub_' + c.rpid); },
                    onBlock: () => { this.blockDynAiCommentUser(c); }
                  })
                }
                .width('100%')
                .padding({
                  left: this.subCommentBox().padH,
                  right: this.subCommentBox().padH,
                  top: this.subCommentBox().continuous ? 6 : 2,
                  bottom: this.subCommentBox().continuous ? 6 : 2
                })
                .border(this.subCommentBox().showBottomDivider
                  ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
                  : { width: 0, color: Color.Transparent })
              } else {
              Row({ space: this.subCommentBox().rowGap }) {
                VerifiedAvatarView({
                  srcUrl: c.avatar,
                  avatarSize: this.subCommentBox().avatarSize,
                  officialVerify: c.officialVerify ?? -1,
                  onTap: () => {
                    this.openCommentAuthorSpace(c, true);
                  }
                })
                  .id('dyn_sub_avatar_' + c.rpid)
                  .accessibilityText('查看 ' + PrefsStore.formatUpName(c.mid, c.uname) + ' 的主页')
                Column({ space: this.subCommentBox().contentGap }) {
                  Row({ space: 6 }) {
                    Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
                      Text(PrefsStore.formatUpName(c.mid, c.uname))
                        .fontSize(Tokens.fsCaption)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.pal.dim)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .flexShrink(1)
                        .onClick(() => {
                          this.openCommentAuthorSpace(c, true);
                        })
                      if (this.isDynUpComment(c)) {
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
                      if (c.level > 0) {
                        Text('LV' + c.level)
                          .fontSize(9.5)
                          .fontColor('#FFFFFF')
                          .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(this.pal.levelBg)
                          .margin({ left: 5 })
                          .flexShrink(0)
                      }
                      if (c.upLiked === true) {
                        Text('UP赞过')
                          .fontSize(9.5)
                          .fontColor(this.pal.accent)
                          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(this.pal.accentSoft)
                          .margin({ left: 5 })
                          .flexShrink(0)
                      }
                      if (this.highlightSubRpid !== '' && c.rpid === this.highlightSubRpid) {
                        Text('定位回复')
                          .fontSize(9.5)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.pal.accent)
                          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                          .borderRadius(4)
                          .backgroundColor(this.pal.accentSoft)
                          .margin({ left: 5 })
                          .flexShrink(0)
                      }
                      if (AiCommentGuard.shouldShowAiTag(c, this.aiCommentFilterMode, this.aiCommentThreshold)) {
                        AiCommentTagBadge({
                          reason: c.aiBotReason ?? '',
                          score: c.aiBotScore ?? 0,
                          isRuleHit: c.aiBotRuleHit === true
                        })
                      }
                    }
                    .layoutWeight(1)
                    Text(Format.relativeTime(c.ctime))
                      .fontSize(10.5)
                      .fontColor(this.pal.dim2)
                      .maxLines(1)
                      .flexShrink(0)
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                  if (isChargedComment(c)) {
                    ChargedCommentBadge({
                      label: resolveChargedCommentBadgeText(c, false),
                      toastHint: resolveChargedCommentToastText(c),
                      badgeId: 'dyn_sub_charged_badge_' + c.rpid
                    })
                  }
                  FoldableCommentText({
                    content: c.content,
                    fontSizeVal: Tokens.fsBody,
                    fontColorVal: this.pal.fg,
                    lineHeightVal: 20,
                    enableLinks: true,
                    jumpLinks: c.jumpLinks ?? EMPTY_JUMP_LINKS,
                    copyable: shouldEnableCommentTextSelection(this.commentCopyMode),
                    expanded: this.isCommentExpanded('dsub_' + c.rpid),
                    sceneKey: 'dyn_sub',
                    toggleId: buildCommentExpandToggleId('dyn_sub', c.rpid),
                    compactToggle: this.isSubCompactViewport(),
                    copyTapGuard: this.subCopyTapGuard,
                    onToggleExpanded: () => {
                      this.toggleCommentExpanded('dsub_' + c.rpid);
                    },
                    onSelectionActiveChange: (active: boolean) => {
                      markCommentTextSelectionChange(this.subCopyTapGuard, active, Date.now());
                    },
                    onCopyText: (_copied: string) => {
                      markCommentTextCopied(this.subCopyTapGuard, Date.now());
                    },
                    onLinkClick: (link: CommentJumpLink) => {
                      this.openCommentLink(link, true);
                    }
                  })
                  if (c.images !== undefined && c.images.length > 0) {
                    CommentImageStrip({
                      images: c.images,
                      thumbSize: 72,
                      keyPrefix: 'dsub_' + c.rpid
                    })
                  }
                  Row({ space: 4 }) {
                    Row({ space: 4 }) {
                      SymbolGlyph(c.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                        .fontSize(15.5)
                        .fontColor([c.isLiked ? this.pal.accent : this.pal.dim2])
                      Text(c.likeCount > 0 ? Format.count(c.likeCount) : '赞')
                        .fontSize(12)
                        .fontWeight(c.isLiked ? FontWeight.Medium : FontWeight.Normal)
                        .fontColor(c.isLiked ? this.pal.accent : this.pal.dim2)
                    }
                    .constraintSize({ minWidth: 50, minHeight: this.subCommentSpacing().actionMinHeight })
                    .padding({ top: this.subCommentSpacing().actionPadV, bottom: this.subCommentSpacing().actionPadV, left: 8, right: 12 })
                    .margin({ left: -8 })
                    .borderRadius(Tokens.rSm)
                    .alignItems(VerticalAlign.Center)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                    .onClick(() => {
                      this.toggleSubReplyLike(c, sIdx);
                    })

                    Row({ space: 4 }) {
                      SymbolGlyph($r('sys.symbol.message'))
                        .fontSize(14)
                        .fontColor([this.pal.dim2])
                      Text('回复')
                        .fontSize(12)
                        .fontColor(this.pal.dim2)
                    }
                    .constraintSize({ minWidth: 62, minHeight: this.subCommentSpacing().actionMinHeight })
                    .padding({ top: this.subCommentSpacing().actionPadV, bottom: this.subCommentSpacing().actionPadV, left: 10, right: 12 })
                    .borderRadius(Tokens.rSm)
                    .justifyContent(FlexAlign.Center)
                    .alignItems(VerticalAlign.Center)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                    .onClick(() => {
                      Haptics.tap();
                      this.subReplyTarget = c;
                      this.openSubComposerAndFocus();
                    })

                    if ((c.mid > 0 && c.mid !== BiliHttp.cookieMid()) ||
                      BiliVideoApi.canDeleteComment(c, this.dyn.authorMid)) {
                      Blank()
                    }

                    if (c.mid > 0 && c.mid !== BiliHttp.cookieMid()) {
                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r('sys.symbol.nosign'))
                          .fontSize(13.5)
                          .fontColor([this.pal.dim2])
                      }
                      .id('dyn_sub_comment_block_btn_' + c.rpid)
                      .accessibilityText('拉黑该用户')
                      .constraintSize({ minWidth: 30, minHeight: this.subCommentSpacing().secondaryActionMinHeight })
                      .padding({ top: this.subCommentSpacing().secondaryActionPadV, bottom: this.subCommentSpacing().secondaryActionPadV, left: 6, right: 6 })
                      .borderRadius(Tokens.rSm)
                      .flexShrink(0)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        Haptics.tap();
                        this.blockDynAiCommentUser(c, true);
                      })
                    }

                    if (BiliVideoApi.canDeleteComment(c, this.dyn.authorMid)) {
                      Row({ space: 3 }) {
                        SymbolGlyph($r('sys.symbol.trash'))
                          .fontSize(13)
                          .fontColor([this.pal.dim2])
                        Text('删除')
                          .fontSize(11.5)
                          .fontColor(this.pal.dim2)
                      }
                      .constraintSize({ minHeight: this.subCommentSpacing().secondaryActionMinHeight })
                      .padding({ top: this.subCommentSpacing().secondaryActionPadV, bottom: this.subCommentSpacing().secondaryActionPadV, left: 8, right: 6 })
                      .borderRadius(Tokens.rSm)
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        this.confirmDeleteSubReply(c);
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
                left: this.subCommentBox().padH,
                right: this.subCommentBox().padH,
                top: this.subCommentBox().padTop,
                bottom: this.subCommentBox().padBottom
              })
              .backgroundColor(this.highlightSubRpid !== '' && c.rpid === this.highlightSubRpid ? this.pal.accentSoft : Color.Transparent)
              .border(this.subCommentBox().showBottomDivider
                ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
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
                    if (Format.copyText(c.content)) {
                      Haptics.success();
                      Toast.ok(resolveCommentCopyToastText('sub'));
                    }
                  })
                  .onActionCancel(() => {
                    markCommentLongPressEnd(this.subCopyTapGuard, Date.now());
                  })
              )
              }
            }
          }, (c: CommentItem) => c.rpid + '_' + (c.isLiked ? '1' : '0') + '_' + c.likeCount + '_' + (this.isCommentExpanded('dsub_' + c.rpid) ? 'e' : 'c') + '_' + (this.isDynUpComment(c) ? 'u' : '') + (c.upLiked === true ? 'l' : '') + buildChargedCommentStateSig(c) + '_' + (this.highlightSubRpid === c.rpid ? 'hl' : '') + '_' + this.aiCommentFilterMode + '_' + (this.isAiFolded(c, 'dsub_' + c.rpid) ? ('af' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0) + (c.aiBotReason ?? '')) : (AiCommentGuard.shouldShowAiTag(c, this.aiCommentFilterMode, this.aiCommentThreshold) ? ('at' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0)) : 'an')))

          ListItem() {
            Column() {
              Row() {
                if (this.subLoadingMore) {
                  LoadingProgress().width(18).height(18).color(this.pal.accent)
                } else if (!this.subHasMore) {
                  Text('已显示全部回复').fontSize(11).fontColor(this.pal.dim2)
                }
              }
              .width('100%')
              .height(36)
              .justifyContent(FlexAlign.Center)
            }
            .width('100%')
            .padding({ bottom: resolveSubReplyListBottomPadVp(this.subReplyInputMode, this.isSubCompactViewport(), this.bottomInset) })
          }
        }
        .layoutWeight(1)
        .width('100%')
        .padding({
          top: resolveSubReplyListTopPadVp(this.subTarget !== null, this.subForceShowRoot, this.subReplyShowRoot, false),
          bottom: 0
        })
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
          void this.loadMoreSubReplies();
        })
      }
        }
        .width('100%')
        .height('100%')

        if (shouldShowSubReplyFab(this.subReplyInputMode, this.subComposerOpen, this.subTarget !== null)) {
          SubReplyFloatingFab({
            btnId: 'dyn_sub_reply_fab_btn',
            compact: this.isSubCompactViewport(),
            hasDraft: hasSubReplyPendingDraft(this.subReplyDraft, this.subReplyPics.length),
            onOpen: () => {
              this.openSubComposerAndFocus();
            }
          })
            .position(subReplyFabPosition(this.isSubFabAnchoredLeft(), 16, Math.max(18, this.bottomInset + 8)))
        }

        if (shouldShowSubReplyPopupComposer(this.subReplyInputMode, this.subComposerOpen)) {
          Stack({ alignContent: Alignment.Bottom }) {
            SubReplyComposerBackdrop({
              scrimId: 'dyn_sub_reply_scrim',
              onDismiss: () => {
                this.collapseSubComposer();
              }
            })
            this.dynSubReplyComposerBody(true)
          }
          .width('100%')
          .height('100%')
        }
      }
      .layoutWeight(1)
      .width('100%')

      if (shouldShowSubReplyInlineBar(this.subReplyInputMode)) {
        this.dynSubReplyComposerBody(false)
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private dynSubReplyComposerBody(popup: boolean) {
    Column({ space: 6 }) {
      if (popup) {
        SubReplyPopupBarHeader({
          hasReplyTarget: this.subReplyTarget !== null,
          replyTargetName: this.subReplyTarget !== null ? this.subReplyTarget.uname : '',
          rootName: this.subTarget !== null ? this.subTarget.uname : '',
          closeBtnId: 'dyn_sub_composer_close_btn',
          onClearReplyTarget: () => {
            this.subReplyTarget = null;
          },
          onCollapse: () => {
            this.collapseSubComposer();
          }
        })
      } else if (this.subReplyTarget !== null) {
        Row({ space: 8 }) {
          Text('正在回复 @' + this.subReplyTarget.uname)
            .fontSize(11.5)
            .fontColor(this.pal.accent)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text('取消')
            .fontSize(11.5)
            .fontColor(this.pal.dim2)
            .padding({ left: 4, right: 4, top: 2, bottom: 2 })
            .flexShrink(0)
            .onClick(() => { this.subReplyTarget = null; })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      CommentPicStrip({
        pics: this.subReplyPics,
        uploading: this.subReplyUploading,
        onRemove: (idx: number) => {
          const next: UploadedDynPic[] = this.subReplyPics.slice();
          next.splice(idx, 1);
          this.subReplyPics = next;
        },
        onAddMore: () => {
          void this.pickSubCommentPics();
        }
      })
      if (this.isSubMentionPickerVisible()) {
        CommentMentionPickerBar({
          query: this.subMentionQuery !== null ? this.subMentionQuery.query : '',
          localCandidates: this.localSubMentionCandidates(),
          idPrefix: 'dyn_sub_mention',
          onPick: (u: CommentMentionUser) => {
            this.handlePickSubMention(u);
          },
          onDismiss: () => {
            this.subMentionDismissedStart = this.subMentionQuery !== null ? this.subMentionQuery.replaceStart : -1;
          }
        })
      } else if (this.subEmoteOpen) {
        EmotePickerBar({
          onPick: (tok: string) => {
            this.subInputCtrl.insertEmote(tok);
          }
        })
      }
      Row({ space: 6 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.face_smiling'))
            .fontSize(18)
            .fontColor([this.subEmoteOpen ? this.pal.accent : this.pal.dim])
        }
        .id('dyn_detail_sub_emote_btn')
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.commentComposerFieldSpec().bgColor)
        .border(this.commentComposerFieldBorder())
        .onClick(() => {
          Haptics.tick();
          if (this.subMentionQuery !== null) {
            this.subMentionDismissedStart = this.subMentionQuery.replaceStart;
          }
          if (!this.subEmoteOpen) {
            this.subInputCtrl.stopEditing();
          }
          this.subEmoteOpen = !this.subEmoteOpen;
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.at'))
            .fontSize(16.5)
            .fontColor([this.isSubMentionPickerVisible() ? resolveCommentMentionColor(this.themeDark, this.pal.accent) : this.pal.dim])
        }
        .id('dyn_detail_sub_mention_btn')
        .accessibilityText('提及用户')
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.isSubMentionPickerVisible()
          ? resolveCommentMentionSoftColor(this.themeDark, this.pal.accentSoft)
          : this.commentComposerFieldSpec().bgColor)
        .border(this.isSubMentionPickerVisible() ? { width: 0, color: Color.Transparent } : this.commentComposerFieldBorder())
        .onClick(() => {
          this.handleSubMentionButtonTap();
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.picture_on_square'))
            .fontSize(17)
            .fontColor([(this.subReplyPics.length > 0 || this.subReplyUploading) ? this.pal.accent : this.pal.dim])
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.subReplyPics.length > 0 ? this.pal.accentSoft : this.commentComposerFieldSpec().bgColor)
        .border(this.subReplyPics.length > 0 ? { width: 0, color: Color.Transparent } : this.commentComposerFieldBorder())
        .onClick(() => {
          Haptics.tap();
          void this.pickSubCommentPics();
        })

        EmoteRichInput({
          text: this.subReplyDraft,
          placeholder: this.subReplyTarget !== null
            ? ('回复 @' + this.subReplyTarget.uname + '...')
            : (this.subTarget !== null ? ('回复 @' + this.subTarget.uname + '...') : '发表回复...'),
          inputId: 'dyn_detail_sub_input',
          minHeightVal: 36,
          maxHeightVal: 108,
          fontSizeVal: Tokens.fsBody,
          bgColorVal: this.commentComposerFieldSpec().bgColor,
          borderOpts: this.commentComposerFieldBorder(),
          borderRadiusVal: 18,
          padLeft: 12,
          padRight: 12,
          padTop: 8,
          padBottom: 8,
          enterKey: this.commentEnterToSend ? EnterKeyType.Send : EnterKeyType.NEW_LINE,
          autoFocus: popup,
          enableMentionHighlight: true,
          mentionNames: this.subMentionNames,
          inputController: this.subInputCtrl,
          onDraftChange: (v: string) => {
            this.subMentionNames = syncDraftMentionNames(v, this.subSelectedMentions, this.localSubMentionCandidates());
            this.subReplyDraft = v;
          },
          onMentionQueryChange: (q: ActiveMentionSpanQuery | null) => {
            this.subMentionQuery = q;
            if (q === null) {
              this.subMentionDismissedStart = -1;
            } else if (q.replaceStart !== this.subMentionDismissedStart && this.subEmoteOpen) {
              this.subEmoteOpen = false;
            }
          },
          onSubmitInput: (enterKey: EnterKeyType) => {
            if (this.commentEnterToSend && enterKey !== EnterKeyType.NEW_LINE) {
              this.submitSubReplyNow();
            }
          }
        })
          .layoutWeight(1)

        CommentSendGlassButton({
          hasContent: this.subReplyDraft.trim() !== '' || this.subReplyPics.length > 0,
          padH: 14,
          padV: 8,
          onSend: () => {
            this.submitSubReplyNow();
          }
        })
          .id('dyn_detail_sub_send_btn')
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
    }
    .width('100%')
    .padding({
      left: 16,
      right: 16,
      top: popup ? 12 : 8,
      bottom: Math.max(20, this.bottomInset + 10)
    })
    .borderRadius(popup ? {
      topLeft: this.subCommentBox().popupComposerTopRadius,
      topRight: this.subCommentBox().popupComposerTopRadius,
      bottomLeft: 0,
      bottomRight: 0
    } : 0)
    .backgroundColor(popup ? subReplyPopupCardBg(this.isCommentGlassOn(), this.materialQuality, this.pal) : Color.Transparent)
    .backgroundEffect(popup ? subReplyPopupCardEffect(this.isCommentGlassOn(), this.themeDark, this.materialQuality, this.glassStrength) : undefined)
    .border(popup ? subReplyPopupCardBorder(this.isCommentGlassOn(), this.themeDark, this.materialQuality, this.pal) : { width: { top: 0.5 }, color: this.pal.lineSoft })
    .shadow(popup ? subReplyPopupCardShadow(this.themeDark) : undefined)
    .clip(popup)
    .onClick(() => {
    })
  }

  @Builder
  commentComposeDrawer() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Text(this.replyToTarget !== null ? ('回复 @' + this.replyToTarget.uname) : '发表评论')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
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
          this.commentComposeOpen = false;
          this.replyToTarget = null;
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      CommentPicStrip({
        pics: this.commentPics,
        uploading: this.commentUploading,
        onRemove: (idx: number) => {
          const next: UploadedDynPic[] = this.commentPics.slice();
          next.splice(idx, 1);
          this.commentPics = next;
        },
        onAddMore: () => {
          void this.pickMainCommentPics();
        }
      })

      if (this.isMainMentionPickerVisible()) {
        CommentMentionPickerBar({
          query: this.commentMentionQuery !== null ? this.commentMentionQuery.query : '',
          localCandidates: this.localMainMentionCandidates(),
          idPrefix: 'dyn_cmt_mention',
          onPick: (u: CommentMentionUser) => {
            this.handlePickMainMention(u);
          },
          onDismiss: () => {
            this.commentMentionDismissedStart = this.commentMentionQuery !== null ? this.commentMentionQuery.replaceStart : -1;
          }
        })
      } else if (this.commentEmoteOpen) {
        EmotePickerBar({
          onPick: (tok: string) => {
            this.commentInputCtrl.insertEmote(tok);
          }
        })
      }

      Row({ space: 6 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.face_smiling'))
            .fontSize(18)
            .fontColor([this.commentEmoteOpen ? this.pal.accent : this.pal.dim])
        }
        .id('dyn_detail_cmt_emote_btn')
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.commentComposerFieldSpec().bgColor)
        .border(this.commentComposerFieldBorder())
        .onClick(() => {
          Haptics.tick();
          if (this.commentMentionQuery !== null) {
            this.commentMentionDismissedStart = this.commentMentionQuery.replaceStart;
          }
          if (!this.commentEmoteOpen) {
            this.commentInputCtrl.stopEditing();
          }
          this.commentEmoteOpen = !this.commentEmoteOpen;
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.at'))
            .fontSize(16.5)
            .fontColor([this.isMainMentionPickerVisible() ? resolveCommentMentionColor(this.themeDark, this.pal.accent) : this.pal.dim])
        }
        .id('dyn_detail_cmt_mention_btn')
        .accessibilityText('提及用户')
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.isMainMentionPickerVisible()
          ? resolveCommentMentionSoftColor(this.themeDark, this.pal.accentSoft)
          : this.commentComposerFieldSpec().bgColor)
        .border(this.isMainMentionPickerVisible() ? { width: 0, color: Color.Transparent } : this.commentComposerFieldBorder())
        .onClick(() => {
          this.handleMainMentionButtonTap();
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.picture_on_square'))
            .fontSize(17)
            .fontColor([(this.commentPics.length > 0 || this.commentUploading) ? this.pal.accent : this.pal.dim])
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.commentPics.length > 0 ? this.pal.accentSoft : this.commentComposerFieldSpec().bgColor)
        .border(this.commentPics.length > 0 ? { width: 0, color: Color.Transparent } : this.commentComposerFieldBorder())
        .onClick(() => {
          Haptics.tap();
          void this.pickMainCommentPics();
        })

        EmoteRichInput({
          text: this.commentDraft,
          placeholder: this.replyToTarget !== null ? ('回复 @' + this.replyToTarget.uname + '...') : '发一条友善的评论...',
          inputId: 'dyn_detail_cmt_input',
          minHeightVal: 40,
          maxHeightVal: 116,
          fontSizeVal: Tokens.fsBody,
          bgColorVal: this.commentComposerFieldSpec().bgColor,
          borderOpts: this.commentComposerFieldBorder(),
          borderRadiusVal: 20,
          padLeft: 14,
          padRight: 14,
          padTop: 10,
          padBottom: 10,
          enterKey: this.commentEnterToSend ? EnterKeyType.Send : EnterKeyType.NEW_LINE,
          autoFocus: !this.commentEmoteOpen,
          enableMentionHighlight: true,
          mentionNames: this.commentMentionNames,
          inputController: this.commentInputCtrl,
          onDraftChange: (v: string) => {
            this.commentMentionNames = syncDraftMentionNames(v, this.commentSelectedMentions, this.localMainMentionCandidates());
            this.commentDraft = v;
          },
          onMentionQueryChange: (q: ActiveMentionSpanQuery | null) => {
            this.commentMentionQuery = q;
            if (q === null) {
              this.commentMentionDismissedStart = -1;
            } else if (q.replaceStart !== this.commentMentionDismissedStart && this.commentEmoteOpen) {
              this.commentEmoteOpen = false;
            }
          },
          onSubmitInput: (enterKey: EnterKeyType) => {
            if (this.commentEnterToSend && enterKey !== EnterKeyType.NEW_LINE) {
              this.submitComment();
            }
          }
        })
          .layoutWeight(1)

        CommentSendGlassButton({
          hasContent: this.commentDraft.trim() !== '' || this.commentPics.length > 0,
          padH: 16,
          padV: 10,
          onSend: () => {
            this.submitComment();
          }
        })
          .id('dyn_detail_cmt_send_btn')
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 18, bottom: this.bottomInset + 20 })
  }

  @Builder
  repostDrawer() {
    Column({ space: 12 }) {
      Row() {
        Text('转发动态')
          .fontSize(Tokens.fsSection)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
        Blank()
        Text(this.repostSending ? '发送中...' : '发送')
          .fontSize(Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.pal.accentInk)
          .padding({ left: 16, right: 16, top: 7, bottom: 7 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.pal.accent)
          .opacity(this.repostSending ? 0.6 : 1)
          .onClick(() => {
            this.submitRepost();
          })
      }
      .width('100%')

      EmoteRichInput({
        text: this.repostDraft,
        placeholder: '说说你的看法（可选）...',
        inputId: 'dyn_detail_repost_input',
        fixedHeightVal: 120,
        fontSizeVal: Tokens.fsBody,
        borderRadiusVal: Tokens.rMd,
        padLeft: 12,
        padRight: 12,
        padTop: 10,
        padBottom: 10,
        enterKey: EnterKeyType.NEW_LINE,
        inputController: this.repostInputCtrl,
        onDraftChange: (v: string) => {
          this.repostDraft = v;
        }
      })
        .width('100%')

      Row({ space: 10 }) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.face_smiling'))
            .fontSize(15)
            .fontColor([this.repostEmoteOpen ? this.pal.accent : this.pal.dim])
          Text('表情')
            .fontSize(12)
            .fontColor(this.repostEmoteOpen ? this.pal.accent : this.pal.dim)
        }
        .id('dyn_detail_repost_emote_btn')
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.repostEmoteOpen ? this.pal.accentSoft : this.pal.surface2)
        .onClick(() => {
          Haptics.tick();
          if (!this.repostEmoteOpen) {
            this.repostInputCtrl.stopEditing();
          }
          this.repostEmoteOpen = !this.repostEmoteOpen;
        })
      }
      .width('100%')

      if (this.repostEmoteOpen) {
        EmotePickerBar({
          onPick: (tok: string) => {
            this.repostInputCtrl.insertEmote(tok);
          }
        })
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 20, bottom: 26 })
  }

  private isCommentGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassCommentOn);
  }

  private commentComposerFieldSpec(): CommentComposerFieldSpec {
    const active: boolean = resolveCommentSendGlassActive(
      this.hdsOn,
      this.materialQuality,
      this.glassCommentOn,
      this.commentSendImmersive
    );
    return resolveCommentComposerFieldSpec(active, this.themeDark, this.glassStrength, this.pal.surface2);
  }

  private commentComposerFieldBorder(): BorderOptions {
    const spec: CommentComposerFieldSpec = this.commentComposerFieldSpec();
    return { width: spec.borderWidth, color: spec.borderColor };
  }

  @Builder
  commentFabTabBar() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph($r('sys.symbol.square_and_pencil_fill'))
        .fontSize((this.winHeightVp > 100 && this.winHeightVp <= 460) ? 18 : 21)
        .maxFontScale(1.15)
        .fontColor([Mat.floatingIcon(this.isCommentGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength)])
    }
    .width('100%')
    .height('100%')
    .borderRadius(this.commentFabSize() / 2)
    .backgroundColor(Mat.floatingBg(this.isCommentGlassOn(), true, this.themeDark, this.materialQuality))
    .backgroundEffect(Mat.floatingEffect(this.isCommentGlassOn(), true, true, this.themeDark, this.materialQuality, this.glassStrength))
    .border(Mat.floatingBorder(this.isCommentGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
    .shadow(Mat.floatingShadow(this.isCommentGlassOn(), true, this.themeDark, this.materialQuality))
    .systemMaterial(Mat.capsule(this.isCommentGlassOn(), true, this.themeDark, this.materialQuality, this.glassStrength))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .accessibilityText('发表评论')
    .onClick(() => {
      Haptics.tap();
      this.replyToTarget = null;
      this.commentComposeOpen = true;
    })
  }

  @Builder
  pageTopBar() {
    SubPageHeader({
      title: '动态详情',
      subtitle: this.dyn.authorName !== '' ? ('@' + this.dyn.authorName) : '',
      scrolled: this.pageScrolled,
      collapsed: this.isTopBarCollapsed(),
      backBtnId: 'dyn_detail_back_btn',
      titlePillId: 'dyn_detail_title_pill',
      onBack: () => {
        this.stack.pop();
      }
    })
  }

  private buildSheetOpts(height: SheetSize | Length, onDisappear: () => void, region: GlassRegion = GLASS_REGION_SHEET): SheetOptions {
    const _dark: boolean = this.themeDark;
    const _qual: string = this.materialQuality;
    const _regionGuard: boolean = region === GLASS_REGION_COMMENT ? this.glassCommentOn : this.glassSheetOn;
    if (_dark && _qual === '__unused__' && !_regionGuard) {
      return {};
    }
    const glassOn: boolean = region === GLASS_REGION_COMMENT ? this.isCommentGlassOn() : this.hdsOn;
    const opts: SheetOptions = Mat.sheetOpts(glassOn, height, onDisappear, false, true, false, this.glassStrength, this.pal, region);
    if (height === SheetSize.FIT_CONTENT) {
      opts.keyboardAvoidMode = SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE;
    } else if (region === GLASS_REGION_COMMENT) {
      const sheetChrome: SubReplySheetChromePolicy = resolveSubReplySheetChrome(this.playerInfoBoxStyle, false, false);
      if (sheetChrome.overrideRadius) {
        opts.radius = { topLeft: sheetChrome.topRadiusVp, topRight: sheetChrome.topRadiusVp, bottomLeft: 0, bottomRight: 0 };
      }
    }
    return opts;
  }

  private subReplySheetOpts(): SheetOptions {
    const opts: SheetOptions = this.buildSheetOpts('74%', () => {
      this.subSheetOpen = false;
      this.collapseSubComposer();
    }, GLASS_REGION_COMMENT);
    const isSideSheet: boolean = opts.preferType === SheetType.SIDE;
    opts.keyboardAvoidMode = SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE;
    opts.onWillSpringBackWhenDismiss = (springBackAction: SpringBackAction) => {
      if (shouldSpringBackSubReplySheetOnDismiss(
        isSideSheet,
        this.subEmoteOpen,
        this.subComposerOpen,
        this.subReplyInputMode,
        false
      )) {
        springBackAction.springBack();
      }
    };
    opts.onWillDismiss = (action: DismissSheetAction) => {
      if (shouldInterceptSubReplySheetDismissReason(action.reason, DismissReason.PRESS_BACK, DismissReason.SLIDE)) {
        const step: SubReplyBackStep = resolveSubReplyBackStep(
          this.subEmoteOpen,
          this.subComposerOpen,
          this.subReplyInputMode,
          false
        );
        if (step === 'close_emote') {
          Haptics.tick();
          this.subEmoteOpen = false;
          return;
        }
        if (step === 'close_composer') {
          Haptics.tick();
          this.collapseSubComposer();
          return;
        }
      }
      action.dismiss();
    };
    return opts;
  }

  build() {
    NavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Column() {
        List({ space: 0, scroller: this.pageScroller }) {
          ListItem() {
            Column({ space: 12 }) {
              Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))

            // 动态正文主卡片（完整展示不截断）
              Column({ space: 12 }) {
                Row({ space: 10 }) {
                  VerifiedAvatarView({
                    srcUrl: this.dyn.authorFace,
                    avatarSize: 42,
                    officialVerify: this.dyn.authorOfficialVerify ?? -1
                  })
                  Column({ space: 3 }) {
                    Text(PrefsStore.formatUpName(this.dyn.authorMid, this.dyn.authorName))
                      .fontSize(Tokens.fsSub)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.pal.fg)
                    Text((this.dyn.pubTime !== '' && this.dyn.pubAction !== '')
                      ? (this.dyn.pubTime + ' · ' + this.dyn.pubAction)
                      : (this.dyn.pubTime !== '' ? this.dyn.pubTime : this.dyn.pubAction))
                      .fontSize(11.5)
                      .fontColor(this.pal.dim2)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  if (this.chargeVideoRev >= 0 && ChargeContentLabel.isDynamicChargeOnly(this.dyn) &&
                    !(this.dyn.videoBvid !== '' && this.dyn.videoCover !== '')) {
                    ChargeInlineBadge({ compact: false })
                  }
                  if (this.isPgcAuthorDyn(this.dyn)) {
                    Text('影片')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(this.pal.accent)
                      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.pal.accentSoft)
                  } else if (this.dyn.authorMid > 0) {
                    Text('主页')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(this.pal.accent)
                      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.pal.accentSoft)
                  }
                }
                .width('100%')
                .onClick(() => {
                  if (this.isPgcAuthorDyn(this.dyn)) {
                    this.openBangumi(this.dyn);
                  } else {
                    this.openUp(this.dyn.authorMid, this.dyn.authorName, this.dyn.authorFace);
                  }
                })

                if (this.shouldShowDynNoticeBanner()) {
                  AiContentNoticeBanner({
                    message: this.dyn.contentNotice ?? '',
                    link: this.dyn.contentNoticeLink ?? '',
                    isAigc: this.dyn.isAigc === true,
                    onOpenLink: (url: string) => {
                      void BiliLinkNavigator.open({
                        stack: this.stack,
                        rawUrl: url,
                        titleHint: '内容说明'
                      });
                    }
                  })
                }

                if (normalizeDynamicBodyText(this.dyn.text) !== '') {
                  RichEmoteText({
                    content: normalizeDynamicBodyText(this.dyn.text),
                    fontSizeVal: Tokens.fsSub,
                    fontColorVal: this.pal.fg,
                    lineHeightVal: 23,
                    enableLinks: true,
                    jumpLinks: this.dyn.jumpLinks ?? EMPTY_JUMP_LINKS,
                    onLinkClick: (link: CommentJumpLink) => {
                      this.openCommentLink(link, false);
                    }
                  })
                }

                // 关联视频卡片
                if (this.dyn.videoBvid !== '' && this.dyn.videoCover !== '') {
                  Column({ space: 8 }) {
                    Stack({ alignContent: Alignment.BottomStart }) {
                      Image(this.dyn.videoCover)
                        .id('hl_dynd_v_' + this.dyn.id)
                        .width('100%')
                        .aspectRatio(1.77)
                        .borderRadius(Tokens.rMd)
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(this.pal.surface2)

                      if (this.hasVideoStat(this.dyn.videoPlayText) || this.hasVideoStat(this.dyn.videoDanmakuText)) {
                        Row()
                          .width('100%')
                          .height(38)
                          .borderRadius({ bottomLeft: Tokens.rMd, bottomRight: Tokens.rMd })
                          .linearGradient({
                            angle: 180,
                            colors: [['#00000000', 0.0], ['#9E000000', 1.0]]
                          })
                          .hitTestBehavior(HitTestMode.None)
                      }

                      Column() {
                        Row() {
                          if (this.chargeVideoRev >= 0 && ChargeContentLabel.isDynamicChargeOnly(this.dyn)) {
                            ChargeCoverBadge({ compact: false })
                          }
                          Blank()
                        }
                        .width('100%')
                        .alignItems(VerticalAlign.Top)
                        .hitTestBehavior(HitTestMode.Transparent)

                        Blank()

                        if (this.dyn.videoDurationText !== '' ||
                          this.hasVideoStat(this.dyn.videoPlayText) ||
                          this.hasVideoStat(this.dyn.videoDanmakuText)) {
                          Row() {
                            Row({ space: 10 }) {
                              if (this.hasVideoStat(this.dyn.videoPlayText)) {
                                Row({ space: 2.5 }) {
                                  SymbolGlyph($r('sys.symbol.play_circle'))
                                    .fontSize(11.5)
                                    .maxFontScale(1.15)
                                    .fontColor(['#F2FFFFFF'])
                                  Text(this.dyn.videoPlayText)
                                    .fontSize(11)
                                    .maxFontScale(1.15)
                                    .fontColor('#F2FFFFFF')
                                    .maxLines(1)
                                }
                                .alignItems(VerticalAlign.Center)
                                .flexShrink(0)
                              }
                              if (this.hasVideoStat(this.dyn.videoDanmakuText)) {
                                Row({ space: 2.5 }) {
                                  SymbolGlyph($r('sys.symbol.list_bullet_square'))
                                    .fontSize(11.5)
                                    .maxFontScale(1.15)
                                    .fontColor(['#F2FFFFFF'])
                                  Text(this.dyn.videoDanmakuText ?? '')
                                    .fontSize(11)
                                    .maxFontScale(1.15)
                                    .fontColor('#F2FFFFFF')
                                    .maxLines(1)
                                }
                                .alignItems(VerticalAlign.Center)
                                .flexShrink(0)
                              }
                            }
                            .layoutWeight(1)
                            .margin({ right: 6 })
                            .alignItems(VerticalAlign.Center)
                            .clip(true)

                            if (this.dyn.videoDurationText !== '') {
                              Text(this.dyn.videoDurationText)
                                .fontSize(10.5)
                                .maxFontScale(1.15)
                                .fontColor('#FFFFFF')
                                .maxLines(1)
                                .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                                .borderRadius(6)
                                .backgroundColor('#99000000')
                                .flexShrink(0)
                            }
                          }
                          .width('100%')
                          .alignItems(VerticalAlign.Center)
                          .hitTestBehavior(HitTestMode.None)
                        }
                      }
                      .width('100%')
                      .aspectRatio(1.77)
                      .padding(8)
                      .hitTestBehavior(HitTestMode.Transparent)
                    }
                    .width('100%')

                    Row({ space: 6 }) {
                      Text(this.dyn.videoTitle)
                        .fontSize(Tokens.fsBody)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.pal.fg)
                        .layoutWeight(1)

                      VideoCoverMoreButton({
                        item: this.dynVideoCard(),
                        compact: false,
                        inlineTone: true
                      })
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Bottom)
                  }
                  .width('100%')
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .onTouch((ev: TouchEvent) => {
                    if (this.dyn.videoBvid !== '') {
                      this.touchPrewarm.handleVideoTouch(ev, this.dyn.videoBvid, 0);
                    }
                  })
                  .gesture(
                    LongPressGesture({ repeat: false, duration: 420 })
                      .onAction(() => {
                        if (this.dyn.videoBvid === '') {
                          return;
                        }
                        this.lastVideoLongPressAt = Date.now();
                        Haptics.tap();
                        VideoDetailPreview.open({
                          item: this.dynVideoCard(),
                          onPlay: () => {
                            this.openVideo(
                              this.dyn.videoBvid, this.dyn.videoAid, this.dyn.videoTitle, this.dyn.videoCover,
                              this.dyn.authorName, this.dyn.authorMid, this.dyn.authorFace
                            );
                          }
                        });
                      })
                  )
                  .onClick(() => {
                    if ((Date.now() - this.lastVideoLongPressAt) < 600) {
                      return;
                    }
                    HeroTransition.captureForPlayer(
                      this.getUIContext(),
                      'hl_dynd_v_' + this.dyn.id,
                      Tokens.rMd,
                      HeroTransition.playerMatchKey(this.dyn.videoBvid)
                    );
                    this.openVideo(
                      this.dyn.videoBvid, this.dyn.videoAid, this.dyn.videoTitle, this.dyn.videoCover,
                      this.dyn.authorName, this.dyn.authorMid, this.dyn.authorFace
                    );
                  })
                }

                // 追番 / 追剧 PGC 影片卡片
                if (this.dyn.videoBvid === '' && this.hasPgc(this.dyn)) {
                  Column({ space: 8 }) {
                    Stack({ alignContent: Alignment.BottomStart }) {
                      Image(this.pgcCoverOf(this.dyn))
                        .id('hl_dynd_pgc_' + this.dyn.id)
                        .width('100%')
                        .aspectRatio(1.77)
                        .borderRadius(Tokens.rMd)
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(this.pal.surface2)

                      Row()
                        .width('100%')
                        .height(38)
                        .borderRadius({ bottomLeft: Tokens.rMd, bottomRight: Tokens.rMd })
                        .linearGradient({
                          angle: 180,
                          colors: [['#00000000', 0.0], ['#9E000000', 1.0]]
                        })
                        .hitTestBehavior(HitTestMode.None)

                      Column() {
                        Row() {
                          Text(this.pgcBadgeOf(this.dyn))
                            .fontSize(10.5)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(this.pal.accentInk)
                            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor(this.pal.accent)
                          Blank()
                        }
                        .width('100%')
                        .alignItems(VerticalAlign.Top)
                        .hitTestBehavior(HitTestMode.None)

                        Blank()

                        Row() {
                          Row({ space: 10 }) {
                            if (this.hasVideoStat(this.dyn.videoPlayText)) {
                              Row({ space: 2.5 }) {
                                SymbolGlyph($r('sys.symbol.play_circle'))
                                  .fontSize(11.5)
                                  .maxFontScale(1.15)
                                  .fontColor(['#F2FFFFFF'])
                                Text(this.dyn.videoPlayText)
                                  .fontSize(11)
                                  .maxFontScale(1.15)
                                  .fontColor('#F2FFFFFF')
                                  .maxLines(1)
                              }
                              .alignItems(VerticalAlign.Center)
                              .flexShrink(0)
                            }
                            if (this.hasVideoStat(this.dyn.videoDanmakuText)) {
                              Row({ space: 2.5 }) {
                                SymbolGlyph($r('sys.symbol.list_bullet_square'))
                                  .fontSize(11.5)
                                  .maxFontScale(1.15)
                                  .fontColor(['#F2FFFFFF'])
                                Text(this.dyn.videoDanmakuText ?? '')
                                  .fontSize(11)
                                  .maxFontScale(1.15)
                                  .fontColor('#F2FFFFFF')
                                  .maxLines(1)
                              }
                              .alignItems(VerticalAlign.Center)
                              .flexShrink(0)
                            }
                          }
                          .layoutWeight(1)
                          .margin({ right: 6 })
                          .alignItems(VerticalAlign.Center)
                          .clip(true)

                          Row({ space: 4 }) {
                            SymbolGlyph($r('sys.symbol.play_fill'))
                              .fontSize(10.5)
                              .fontColor(['#FFFFFF'])
                            Text('去观看')
                              .fontSize(10.5)
                              .fontWeight(FontWeight.Medium)
                              .fontColor('#FFFFFF')
                          }
                          .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor('#99000000')
                          .flexShrink(0)
                        }
                        .width('100%')
                        .alignItems(VerticalAlign.Center)
                        .hitTestBehavior(HitTestMode.None)
                      }
                      .width('100%')
                      .aspectRatio(1.77)
                      .padding(8)
                      .hitTestBehavior(HitTestMode.Transparent)
                    }
                    .width('100%')

                    Text(this.pgcTitleOf(this.dyn))
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.pal.fg)
                      .width('100%')
                  }
                  .width('100%')
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .onTouch((ev: TouchEvent) => {
                    const sid: number = this.dyn.pgcSeasonId ?? 0;
                    const ep: number = this.dyn.pgcEpId ?? 0;
                    if (sid > 0 || ep > 0) {
                      this.touchPrewarm.handleBangumiTouch(ev, sid, ep);
                    }
                  })
                  .onClick(() => {
                    this.openBangumi(this.dyn, 'hl_dynd_pgc_' + this.dyn.id, Tokens.rMd);
                  })
                }

                // 直播开播动态卡片
                if ((this.dyn.liveRoomId ?? 0) > 0 && this.dyn.videoBvid === '') {
                  Column({ space: 8 }) {
                    Stack({ alignContent: Alignment.TopStart }) {
                      Image((this.dyn.liveCover !== undefined && this.dyn.liveCover !== '') ? this.dyn.liveCover : this.dyn.authorFace)
                        .width('100%')
                        .aspectRatio(1.77)
                        .borderRadius(Tokens.rMd)
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(this.pal.surface2)
                      Row({ space: 6 }) {
                        Text((this.dyn.liveStatus ?? 1) === 1 ? '直播中' : '未开播')
                          .fontSize(10.5)
                          .fontWeight(FontWeight.Bold)
                          .fontColor('#FFFFFF')
                          .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor((this.dyn.liveStatus ?? 1) === 1 ? this.pal.accent : '#99000000')
                        if (this.dyn.liveArea !== undefined && this.dyn.liveArea !== '') {
                          Text(this.dyn.liveArea)
                            .fontSize(10.5)
                            .fontColor('#FFFFFF')
                            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor('#88000000')
                        }
                      }
                      .padding(8)
                    }
                    .width('100%')
                    if (this.dyn.liveTitle !== undefined && this.dyn.liveTitle !== '') {
                      Text(this.dyn.liveTitle)
                        .fontSize(Tokens.fsBody)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.pal.fg)
                        .width('100%')
                    }
                  }
                  .width('100%')
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.98 })
                  .onClick(() => {
                    this.openLiveRoom(
                      this.dyn.liveRoomId ?? 0,
                      this.dyn.liveTitle ?? '',
                      this.dyn.liveCover ?? '',
                      this.dyn.authorName,
                      this.dyn.authorMid,
                      this.dyn.authorFace
                    );
                  })
                }

                // 完整图片画廊
                if (this.dyn.images.length === 1) {
                  Image(this.dyn.images[0])
                    .id('hl_dynd_img_' + this.dyn.id + '_0')
                    .width('100%')
                    .height(this.singleImageReservedHeight(this.dyn.images[0], 360, false))
                    .constraintSize({ maxHeight: 360 })
                    .borderRadius(Tokens.rMd)
                    .objectFit(ImageFit.Cover)
                    .autoResize(true)
                    .backgroundColor(this.pal.surface2)
                    .onClick(() => {
                      this.openBigImage(this.dyn.images[0], 'hl_dynd_img_' + this.dyn.id + '_0', Tokens.rMd);
                    })
                } else if (this.dyn.images.length > 1) {
                  Column({ space: 6 }) {
                    ForEach(this.chunkImages(this.dyn.images), (rowImgs: string[], rIdx: number) => {
                      Row({ space: 6 }) {
                        ForEach(rowImgs, (imgUrl: string, cIdx: number) => {
                          Image(imgUrl)
                            .id('hl_dynd_img_' + this.dyn.id + '_' + this.gridFlatIndex(this.dyn.images.length, rIdx, cIdx))
                            .layoutWeight(1)
                            .aspectRatio(1)
                            .borderRadius(Tokens.rSm)
                            .objectFit(ImageFit.Cover)
                            .autoResize(true)
                            .backgroundColor(this.pal.surface2)
                            .onClick(() => {
                              this.openBigImageGallery(
                                this.dyn.images,
                                this.gridFlatIndex(this.dyn.images.length, rIdx, cIdx),
                                Tokens.rSm
                              );
                            })
                        }, (imgUrl: string, cIdx: number) => 'dimg_r' + rIdx + '_c' + cIdx + '_' + imgUrl)
                        if (rowImgs.length < this.gridImageCols(this.dyn.images.length)) {
                          Blank().layoutWeight(this.gridImageCols(this.dyn.images.length) - rowImgs.length)
                        }
                      }
                      .width('100%')
                    }, (_row: string[], rIdx: number) => 'drow_' + rIdx + '_' + this.dyn.images.length)
                  }
                  .width('100%')
                }

                // 预约 / 预约抽奖活动卡片
                if (this.dyn.reserve !== undefined) {
                  DynamicReserveCard({
                    reserve: this.dyn.reserve,
                    isDetail: true,
                    authorName: this.dyn.authorName,
                    authorMid: this.dyn.authorMid,
                    authorFace: this.dyn.authorFace,
                    onOpenVideo: (bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => {
                      this.openVideo(bvid, aid, title, cover, upName, upMid, upFace);
                    },
                    onOpenLive: (roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => {
                      this.openLiveRoom(roomId, title, cover, upName, upMid, upFace);
                    },
                    onOpenLink: (link: CommentJumpLink) => {
                      this.openCommentLink(link, false);
                    }
                  })
                }

                // 充电专属问答快捷跳转卡片
                if (this.dyn.upowerQa !== undefined) {
                  DynamicUpowerQaCard({
                    qa: this.dyn.upowerQa,
                    isDetail: true,
                    authorName: this.dyn.authorName,
                    onOpen: (qa: DynamicQaJumpInfo) => {
                      this.openCommentLink({
                        key: qa.url,
                        title: qa.title !== '' ? qa.title : '充电专属问答',
                        url: qa.url,
                        kind: 'upower_qa'
                      }, false);
                    }
                  })
                }

                // 转发原动态完整展示（支持点击发布者进主页、点击引用卡片直达原动态详情）
                if (this.dyn.origAuthorName !== '' || this.dyn.origVideoTitle !== '' || this.dyn.origText !== '' ||
                  this.dyn.origReserve !== undefined || this.dyn.origItem !== undefined) {
                  Column({ space: 8 }) {
                    if (this.dyn.origAuthorName !== '' || this.canOpenOrigDetail()) {
                      Row({ space: 6 }) {
                        if (this.dyn.origAuthorName !== '') {
                          Text('@' + this.origAuthorDisplayName())
                            .fontSize(Tokens.fsCaption)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.pal.accent)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                            .constraintSize({ maxWidth: '72%' })
                            .padding({ top: 2, bottom: 2, right: 6 })
                            .clickEffect(this.canOpenOrigAuthor() ? { level: ClickEffectLevel.LIGHT, scale: 0.96 } : null)
                            .onClick(() => {
                              this.openOrigAuthor();
                            })
                        }
                        Blank()
                        if (this.canOpenOrigDetail()) {
                          Row({ space: 2 }) {
                            Text('原动态')
                              .fontSize(11)
                              .fontColor(this.pal.dim2)
                            SymbolGlyph($r('sys.symbol.chevron_right'))
                              .fontSize(11)
                              .fontColor([this.pal.dim2])
                          }
                          .padding({ left: 6, top: 2, bottom: 2 })
                        }
                      }
                      .width('100%')
                      .alignItems(VerticalAlign.Center)
                    }
                    if (normalizeDynamicBodyText(this.dyn.origText) !== '') {
                      RichEmoteText({
                        content: normalizeDynamicBodyText(this.dyn.origText),
                        fontSizeVal: Tokens.fsFoot,
                        fontColorVal: this.pal.dim,
                        lineHeightVal: 20,
                        enableLinks: true,
                        jumpLinks: this.dyn.origItem !== undefined ? (this.dyn.origItem.jumpLinks ?? EMPTY_JUMP_LINKS) : EMPTY_JUMP_LINKS,
                        onLinkClick: (link: CommentJumpLink) => {
                          this.openCommentLink(link, false);
                        }
                      })
                    }
                    if (this.dyn.origVideoBvid !== '' && this.dyn.origVideoCover !== '') {
                      Row({ space: 10 }) {
                        Stack({ alignContent: Alignment.TopStart }) {
                          Image(this.dyn.origVideoCover)
                            .id('hl_dynd_ov_' + this.dyn.id)
                            .width(116)
                            .height(68)
                            .borderRadius(Tokens.rSm)
                            .objectFit(ImageFit.Cover)
                          if (this.chargeVideoRev >= 0 && ChargeContentLabel.isOrigDynamicChargeOnly(this.dyn)) {
                            ChargeCoverBadge({ compact: true })
                              .position({ x: 4, y: 4 })
                          }
                        }
                        .flexShrink(0)
                        Text(this.dyn.origVideoTitle)
                          .fontSize(Tokens.fsFoot)
                          .fontColor(this.pal.fg)
                          .maxLines(3)
                          .layoutWeight(1)
                      }
                      .width('100%')
                      .onTouch((ev: TouchEvent) => {
                        if (this.dyn.origVideoBvid !== '') {
                          this.touchPrewarm.handleVideoTouch(ev, this.dyn.origVideoBvid, 0);
                        }
                      })
                      .onClick(() => {
                        const orig: DynamicFeedItem | null = this.origTarget();
                        HeroTransition.captureForPlayer(
                          this.getUIContext(),
                          'hl_dynd_ov_' + this.dyn.id,
                          Tokens.rSm,
                          HeroTransition.playerMatchKey(this.dyn.origVideoBvid)
                        );
                        this.openVideo(
                          this.dyn.origVideoBvid,
                          orig !== null ? orig.videoAid : 0,
                          this.dyn.origVideoTitle,
                          this.dyn.origVideoCover,
                          this.dyn.origAuthorName,
                          orig !== null ? orig.authorMid : 0,
                          orig !== null ? orig.authorFace : ''
                        );
                      })
                    } else if (this.dyn.origItem !== undefined && this.hasPgc(this.dyn.origItem)) {
                      Row({ space: 10 }) {
                        Stack({ alignContent: Alignment.TopStart }) {
                          Image(this.pgcCoverOf(this.dyn.origItem))
                            .id('hl_dynd_opgc_' + this.dyn.id)
                            .width(116)
                            .height(68)
                            .borderRadius(Tokens.rSm)
                            .objectFit(ImageFit.Cover)
                            .backgroundColor(this.pal.surface3)
                          Text(this.pgcBadgeOf(this.dyn.origItem))
                            .fontSize(9)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(this.pal.accentInk)
                            .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor(this.pal.accent)
                            .margin(4)
                        }
                        .flexShrink(0)
                        Text(this.pgcTitleOf(this.dyn.origItem))
                          .fontSize(Tokens.fsFoot)
                          .fontColor(this.pal.fg)
                          .maxLines(3)
                          .layoutWeight(1)
                      }
                      .width('100%')
                      .onClick(() => {
                        const orig: DynamicFeedItem | null = this.origTarget();
                        if (orig !== null) {
                          this.openBangumi(orig, 'hl_dynd_opgc_' + this.dyn.id, Tokens.rSm);
                        }
                      })
                    } else if (this.dyn.origItem !== undefined && (this.dyn.origItem.liveRoomId ?? 0) > 0) {
                      Row({ space: 10 }) {
                        Image((this.dyn.origItem.liveCover !== undefined && this.dyn.origItem.liveCover !== '')
                          ? this.dyn.origItem.liveCover
                          : this.dyn.origItem.authorFace)
                          .width(104)
                          .height(60)
                          .borderRadius(Tokens.rSm)
                          .objectFit(ImageFit.Cover)
                          .backgroundColor(this.pal.surface3)
                        Column({ space: 4 }) {
                          Text((this.dyn.origItem.liveStatus ?? 1) === 1 ? '直播中' : '未开播')
                            .fontSize(9.5)
                            .fontWeight(FontWeight.Bold)
                            .fontColor('#FFFFFF')
                            .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                            .borderRadius(Tokens.rPill)
                            .backgroundColor((this.dyn.origItem.liveStatus ?? 1) === 1 ? this.pal.accent : '#99000000')
                          Text((this.dyn.origItem.liveTitle !== undefined && this.dyn.origItem.liveTitle !== '')
                            ? this.dyn.origItem.liveTitle
                            : (this.dyn.origAuthorName + ' 的直播间'))
                            .fontSize(Tokens.fsFoot)
                            .fontColor(this.pal.fg)
                            .maxLines(2)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                        }
                        .layoutWeight(1)
                        .alignItems(HorizontalAlign.Start)
                      }
                      .width('100%')
                      .onClick(() => {
                        const orig: DynamicFeedItem | null = this.origTarget();
                        if (orig !== null) {
                          this.openLiveRoom(
                            orig.liveRoomId ?? 0,
                            orig.liveTitle ?? '',
                            orig.liveCover ?? '',
                            orig.authorName !== '' ? orig.authorName : this.dyn.origAuthorName,
                            orig.authorMid,
                            orig.authorFace
                          );
                        }
                      })
                    } else if (this.dyn.origItem !== undefined && this.dyn.origItem.images.length === 1) {
                      Image(this.dyn.origItem.images[0])
                        .id('hl_dynd_oimg_' + this.dyn.id + '_0')
                        .width('100%')
                        .height(this.singleImageReservedHeight(this.dyn.origItem.images[0], 240, true))
                        .constraintSize({ maxHeight: 240 })
                        .borderRadius(Tokens.rSm)
                        .objectFit(ImageFit.Cover)
                        .autoResize(true)
                        .backgroundColor(this.pal.surface3)
                        .onClick(() => {
                          if (this.dyn.origItem !== undefined && this.dyn.origItem.images.length > 0) {
                            this.openBigImage(this.dyn.origItem.images[0], 'hl_dynd_oimg_' + this.dyn.id + '_0', Tokens.rSm);
                          }
                        })
                    } else if (this.dyn.origItem !== undefined && this.dyn.origItem.images.length > 1) {
                      Column({ space: 5 }) {
                        ForEach(this.chunkImages(this.dyn.origItem.images), (rowImgs: string[], rIdx: number) => {
                          Row({ space: 5 }) {
                            ForEach(rowImgs, (imgUrl: string, cIdx: number) => {
                              Image(imgUrl)
                                .id('hl_dynd_oimg_' + this.dyn.id + '_' + this.gridFlatIndex(this.dyn.origItem !== undefined ? this.dyn.origItem.images.length : 0, rIdx, cIdx))
                                .layoutWeight(1)
                                .aspectRatio(1)
                                .borderRadius(Tokens.rSm)
                                .objectFit(ImageFit.Cover)
                                .autoResize(true)
                                .backgroundColor(this.pal.surface3)
                                .onClick(() => {
                                  if (this.dyn.origItem !== undefined && this.dyn.origItem.images.length > 0) {
                                    this.openBigImageGallery(
                                      this.dyn.origItem.images,
                                      this.gridFlatIndex(this.dyn.origItem.images.length, rIdx, cIdx),
                                      Tokens.rSm,
                                      'hl_dynd_oimg_' + this.dyn.id + '_'
                                    );
                                  }
                                })
                            }, (imgUrl: string, cIdx: number) => 'doimg_r' + rIdx + '_c' + cIdx + '_' + imgUrl)
                            if (rowImgs.length < this.gridImageCols(this.dyn.origItem !== undefined ? this.dyn.origItem.images.length : 0)) {
                              Blank().layoutWeight(this.gridImageCols(this.dyn.origItem !== undefined ? this.dyn.origItem.images.length : 0) - rowImgs.length)
                            }
                          }
                          .width('100%')
                        }, (_row: string[], rIdx: number) => 'dorow_' + rIdx + '_' + (this.dyn.origItem !== undefined ? this.dyn.origItem.images.length : 0))
                      }
                      .width('100%')
                    }
                    if (this.dyn.origReserve !== undefined) {
                      DynamicReserveCard({
                        reserve: this.dyn.origReserve,
                        isDetail: true,
                        inRepost: true,
                        authorName: this.dyn.origAuthorName !== '' ? this.dyn.origAuthorName : this.dyn.authorName,
                        authorMid: this.dyn.origReserve.upMid > 0
                          ? this.dyn.origReserve.upMid
                          : (this.dyn.origItem !== undefined ? this.dyn.origItem.authorMid : 0),
                        authorFace: this.dyn.origItem !== undefined ? this.dyn.origItem.authorFace : '',
                        onOpenVideo: (bvid: string, aid: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => {
                          this.openVideo(bvid, aid, title, cover, upName, upMid, upFace);
                        },
                        onOpenLive: (roomId: number, title: string, cover: string, upName: string, upMid: number, upFace: string) => {
                          this.openLiveRoom(roomId, title, cover, upName, upMid, upFace);
                        },
                        onOpenLink: (link: CommentJumpLink) => {
                          this.openCommentLink(link, false);
                        }
                      })
                    }
                    if (this.dyn.origItem !== undefined && this.dyn.origItem.upowerQa !== undefined) {
                      DynamicUpowerQaCard({
                        qa: this.dyn.origItem.upowerQa,
                        isDetail: true,
                        inRepost: true,
                        authorName: this.dyn.origAuthorName !== '' ? this.dyn.origAuthorName : this.dyn.authorName,
                        onOpen: (qa: DynamicQaJumpInfo) => {
                          this.openCommentLink({
                            key: qa.url,
                            title: qa.title !== '' ? qa.title : '充电专属问答',
                            url: qa.url,
                            kind: 'upower_qa'
                          }, false);
                        }
                      })
                    }
                  }
                  .width('100%')
                  .padding(12)
                  .borderRadius(this.detailBodyBox().repostRadius)
                  .backgroundColor(this.pal.surface2)
                  .alignItems(HorizontalAlign.Start)
                  .clickEffect(this.canOpenOrigDetail() && !this.isLongCommentText(this.dyn.origText)
                    ? { level: ClickEffectLevel.LIGHT, scale: 0.985 } : null)
                  .onClick(() => {
                    this.openOrigDynamic();
                  })
                }

                // 互动栏
                Row() {
                  Row({ space: 5 }) {
                    SymbolGlyph(this.dyn.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                      .fontSize(17)
                      .fontColor([this.dyn.isLiked ? this.pal.accent : this.pal.dim2])
                      .symbolEffect(Motion.replaceEffect(), this.dyn.isLiked ? 1 : 0)
                    Text(Format.count(this.dyn.likeCount))
                      .fontSize(Tokens.fsCaption)
                      .fontColor(this.dyn.isLiked ? this.pal.accent : this.pal.dim2)
                      .contentTransition(Motion.numTransitionIfPos(this.dyn.likeCount))
                  }
                  .id('dynd_like_btn')
                  .padding({ right: 22, top: 8, bottom: 6 })
                  .constraintSize({ minHeight: 34 })
                  .alignItems(VerticalAlign.Center)
                  .accessibilityText(this.dyn.isLiked ? '取消点赞动态' : '点赞动态')
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                  .onClick(() => {
                    this.toggleDynLike();
                  })

                  Row({ space: 5 }) {
                    SymbolGlyph($r('sys.symbol.message'))
                      .fontSize(17)
                      .fontColor([this.pal.dim2])
                    Text(Format.count(this.resolvedCommentDisplayCount()))
                      .fontSize(Tokens.fsCaption)
                      .fontColor(this.pal.dim2)
                  }
                  .padding({ right: 22, top: 6, bottom: 2 })

                  Row({ space: 5 }) {
                    SymbolGlyph($r('sys.symbol.arrowshape_turn_up_right'))
                      .fontSize(16)
                      .fontColor([this.pal.dim2])
                    Text(Format.count(this.dyn.forwardCount))
                      .fontSize(Tokens.fsCaption)
                      .fontColor(this.pal.dim2)
                  }
                  .padding({ right: 20, top: 6, bottom: 2 })
                  .onClick(() => {
                    Haptics.tap();
                    this.repostSheetOpen = true;
                  })

                  if (this.dyn.text !== '') {
                    Text('复制文案')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(this.pal.dim2)
                      .padding({ left: 2, right: 8, top: 6, bottom: 2 })
                      .onClick(() => {
                        Format.copyText(this.dyn.text);
                        Haptics.soft();
                        Toast.ok('已复制动态内容');
                      })
                  }

                  Blank()
                }
                .width('100%')
                .border({ width: { top: 0.5 }, color: this.pal.lineSoft })
                .padding({ top: 6 })
              }
              .width('100%')
              .padding(this.detailBodyBox().showCardChrome ? 16 : { left: 0, right: 0, top: 8, bottom: 12 })
              .borderRadius(this.detailBodyBox().bodyRadius)
              .backgroundColor(this.detailBodyBox().showCardChrome ? Mat.cardBg(this.hdsOn, this.pal) : Color.Transparent)
              .border(this.detailBodyBox().showCardChrome
                ? Mat.cardBorder(this.hdsOn, this.pal)
                : { width: { bottom: 0.5 }, color: this.pal.lineSoft })

              // 评论区抬头与按热度/时间排序（紧邻标题左侧排布，避免被右下角悬浮发评论圆钮遮挡）
              Column() {
                Row({ space: 10 }) {
                  Text('评论 ' + Format.count(this.resolvedCommentDisplayCount()))
                    .fontSize(Tokens.fsSection)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.pal.fg)
                  Row({ space: 6 }) {
                    Text('按热度')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(this.commentSortMode === 3 ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(this.commentSortMode === 3 ? this.pal.accent : this.pal.dim2)
                      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                      .borderRadius(resolveCommentChipRadius(this.playerInfoBoxStyle))
                      .backgroundColor(this.commentSortMode === 3 ? this.pal.accentSoft : this.pal.surface2)
                      .onClick(() => {
                        if (this.commentSortMode !== 3) {
                          Haptics.tick();
                          this.topBarTracker.suppress(SUB_PAGE_TOP_BAR_SUPPRESS_MS);
                          this.commentSortMode = 3;
                          void this.loadComments();
                        }
                      })
                    Text('按时间')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(this.commentSortMode === 2 ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(this.commentSortMode === 2 ? this.pal.accent : this.pal.dim2)
                      .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                      .borderRadius(resolveCommentChipRadius(this.playerInfoBoxStyle))
                      .backgroundColor(this.commentSortMode === 2 ? this.pal.accentSoft : this.pal.surface2)
                      .onClick(() => {
                        if (this.commentSortMode !== 2) {
                          Haptics.tick();
                          this.topBarTracker.suppress(SUB_PAGE_TOP_BAR_SUPPRESS_MS);
                          this.commentSortMode = 2;
                          void this.loadComments();
                        }
                      })
                  }
                }
                .width('100%')
                .padding({ top: 4 })

                DafeiyuCommentBanner({
                  oid: this.dyn.commentOid !== '' ? this.dyn.commentOid : this.dyn.id,
                  commentType: this.dyn.commentType > 0 ? this.dyn.commentType : 17,
                  inSheet: false,
                  compact: isCompactWidth(this.winWidthVp) || isCompactHeight(this.winHeightVp) || isSquareOrWideScreen(this.winWidthVp, this.winHeightVp),
                  padTop: 12,
                  onBatchBlock: (mids: number[]) => { this.batchBlockDynAiMids(mids); },
                  onOpenFullSettings: () => { this.stack.pushPathByName('settings_dafeiyu', null); }
                })
              }
              .width('100%')
            }
            .width('100%')
            .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 4, bottom: 12 })
            .onSizeChange((_oldSize: SizeOptions, newSize: SizeOptions) => {
              const h: number = Number(newSize.height);
              if (Number.isFinite(h) && h > 0 && Math.abs(h - this.headerSectionH) > 1) {
                this.headerSectionH = h;
                this.updateEstimatedScrollContentH();
              }
            })
          }
          .width('100%')
          .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})

          if (this.commentsLoading) {
            ListItem() {
              Column() {
                LoadingProgress().width(28).height(28).color(this.pal.accent)
              }
              .width('100%')
              .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp), top: 40, bottom: 40 })
              .alignItems(HorizontalAlign.Center)
            }
            .width('100%')
            .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
          } else if (this.comments.length === 0) {
            ListItem() {
              Column() {
                MainCommentEmptyStateView({
                  commentClosed: this.commentClosed,
                  closedTitle: '该动态已关闭评论区',
                  loadError: this.commentLoadError,
                  filteredOutCount: this.commentFilteredOutCount,
                  hasMore: this.commentHasMore,
                  loadingMore: this.commentLoadingMore,
                  padVertical: 44,
                  reloadBtnId: 'dyn_comments_reload_btn',
                  nextFilteredBtnId: 'dyn_comments_next_filtered_btn',
                  onReload: () => { void this.loadComments(); },
                  onLoadNextFiltered: () => { void this.loadMoreComments(true); }
                })
              }
              .width('100%')
              .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
            }
            .width('100%')
            .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
          } else {
            LazyForEach(this.commentSource, (row: DynDetailCommentRow) => {
              ListItem() {
                Column() {
                  if (row.aiFolded) {
                    DynDetailCommentFoldRowCard({
                      row: row,
                      foldBarPadV: this.mainCommentBox().foldBarPadV,
                      showBottomDivider: this.mainCommentBox().showBottomDivider,
                      onUnfold: this.handleUnfoldAiComment,
                      onBlock: this.handleBlockAiFoldUser
                    })
                      .reuseId('dynd_cmt_fold')
                  } else {
                    DynDetailCommentRowCard({
                      row: row,
                      ownerMid: this.dyn.authorMid,
                      aiCommentFilterMode: this.aiCommentFilterMode,
                      aiCommentThreshold: this.aiCommentThreshold,
                      boxLayoutVal: this.mainCommentBox(),
                      spacingVal: this.mainCommentSpacing(),
                      copyTapGuard: this.copyTapGuard,
                      onOpenAuthor: this.handleOpenMainCommentAuthor,
                      onOpenCommentLink: this.handleOpenMainCommentLink,
                      onToggleExpanded: this.handleToggleMainCommentExpanded,
                      onLike: this.handleLikeMainComment,
                      onReply: this.handleReplyMainComment,
                      onBlockUser: this.handleBlockMainCommentUser,
                      onDelete: this.handleDeleteMainComment,
                      onOpenSub: this.handleOpenMainSubReplies,
                      shouldIgnoreCardTap: this.handleShouldIgnoreCommentCardTap
                    })
                      .reuseId('dynd_cmt_row')
                  }
                }
                .width('100%')
                .padding({
                  left: resolvePagePad(this.winWidthVp),
                  right: resolvePagePad(this.winWidthVp),
                  bottom: this.mainCommentBox().listSpace
                })
              }
              .width('100%')
              .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
            }, (row: DynDetailCommentRow) => row.key)
          }

          ListItem() {
            Column({ space: 12 }) {
              if (!this.commentsLoading && this.comments.length > 0) {
                MainCommentPaginationFooter({
                  footerKind: this.mainCommentFooterKind(),
                  retryBtnId: 'dyn_comments_retry_more_btn',
                  loadMoreBtnId: 'dyn_comments_load_more_btn',
                  onManualLoadMore: () => { void this.loadMoreComments(true); }
                })
              }
              Blank().height(resolveDetailCommentFooterBlankVp(
                this.mainCommentInputMode,
                true,
                this.commentClosed,
                this.bottomInset
              ))
            }
            .width('100%')
            .padding({ left: resolvePagePad(this.winWidthVp), right: resolvePagePad(this.winWidthVp) })
          }
          .width('100%')
          .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
        }
        .width('100%')
        .layoutWeight(1)
        .alignListItem(ListItemAlign.Center)
        .cachedCount(8)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onWillScroll((_scrollOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): ScrollResult | void => {
          if (shouldBlockSelectableTextMouseScroll(scrollSource)) {
            return { offsetRemain: 0 };
          }
          return undefined;
        })
        .onSizeChange((_oldSize: SizeOptions, newSize: SizeOptions) => {
          const h: number = Number(newSize.height);
          if (Number.isFinite(h) && h > 0) {
            if (this.scrollViewH > 0 && Math.abs(h - this.scrollViewH) > 24) {
              this.topBarTracker.suppress(SUB_PAGE_TOP_BAR_SUPPRESS_MS);
            }
            this.scrollViewH = h;
            if (this.topBarHidden && shouldForceRevealTopBarForLayout(h, this.scrollContentH)) {
              this.topBarHidden = false;
              this.topBarTracker.reset(0);
            }
          }
        })
        .onDidScroll((_scrollOffset: number, scrollState: ScrollState) => {
          this.handlePageDidScroll(scrollState);
        })
        .onScrollStop(() => {
          this.handlePageScrollStop();
        })
        .onScrollIndex((_start: number, end: number) => {
          if (!this.commentsLoading && !this.commentLoadingMore && this.commentHasMore &&
            !this.commentClosed && this.comments.length > 0 && end >= this.comments.length - 3) {
            void this.loadMoreComments(false);
          }
        })
        .onReachStart(() => {
          this.handlePageScrollTopEdge();
        })
        .onReachEnd(() => {
          this.checkCommentsAutoLoad(true);
        })

        if (shouldShowDetailCommentBottomBar(this.mainCommentInputMode, true, this.commentClosed)) {
          CommentBottomTriggerBar({
            barId: 'dyn_detail_comment_bottom_bar_btn',
            emoteBtnId: 'dyn_detail_comment_bottom_emote_btn',
            picBtnId: 'dyn_detail_comment_bottom_pic_btn',
            draftText: this.commentDraft,
            picCount: this.commentPics.length,
            bottomInset: this.bottomInset,
            compact: isCompactHeight(this.winHeightVp),
            maxContentWidth: resolveReadingMaxWidth(this.winWidthVp),
            onOpenCompose: () => {
              this.commentEmoteOpen = false;
              this.commentComposeOpen = true;
            },
            onOpenEmote: () => {
              this.commentEmoteOpen = true;
              this.commentComposeOpen = true;
            },
            onOpenPic: () => {
              this.commentEmoteOpen = false;
              this.commentComposeOpen = true;
              void this.pickMainCommentPics();
            }
          })
        }
        }
        .width('100%')
        .height('100%')

        // 悬浮液态玻璃圆形发评论键（横向 Tabs BarPosition.End 作用域激活 API 26 原生 ImmersiveMaterial，随智感握姿左右切换）
        if (shouldShowDetailCommentFab(this.mainCommentInputMode, true, this.commentClosed)) {
        if (SmartGrip.isLeft(this.smartGripOn, this.smartGripSide)) {
          Stack() {
            Tabs({ barPosition: BarPosition.End, barModifier: this.commentFabBarModifier }) {
              TabContent() {
                Column()
                  .width('100%')
                  .height('100%')
                  .backgroundColor(Color.Transparent)
                  .hitTestBehavior(HitTestMode.None)
              }
              .tabBar(this.commentFabTabBar())
            }
            .vertical(false)
            .scrollable(false)
            .barOverlap(true)
            .barBackgroundColor(Color.Transparent)
            .barBackgroundBlurStyle(BlurStyle.NONE)
            .barWidth('100%')
            .barHeight('100%')
            .divider(null)
            .width('100%')
            .height('100%')
            .clip(false)
            .expandSafeArea([], [])
            .backgroundColor(Color.Transparent)
          }
          .id('dyn_detail_cmt_fab_btn_left')
          .width(this.commentFabSize())
          .height(this.commentFabSize())
          .clip(false)
          .backgroundColor(Color.Transparent)
          .position({
            left: resolveDetailCommentFabSideOffsetVp(this.winHeightVp),
            bottom: resolveDetailCommentFabBottomOffsetVp(this.winHeightVp, this.bottomInset)
          })
          .transition(SmartGrip.edgeTransition(true))
        } else {
          Stack() {
            Tabs({ barPosition: BarPosition.End, barModifier: this.commentFabBarModifier }) {
              TabContent() {
                Column()
                  .width('100%')
                  .height('100%')
                  .backgroundColor(Color.Transparent)
                  .hitTestBehavior(HitTestMode.None)
              }
              .tabBar(this.commentFabTabBar())
            }
            .vertical(false)
            .scrollable(false)
            .barOverlap(true)
            .barBackgroundColor(Color.Transparent)
            .barBackgroundBlurStyle(BlurStyle.NONE)
            .barWidth('100%')
            .barHeight('100%')
            .divider(null)
            .width('100%')
            .height('100%')
            .clip(false)
            .expandSafeArea([], [])
            .backgroundColor(Color.Transparent)
          }
          .id('dyn_detail_cmt_fab_btn')
          .width(this.commentFabSize())
          .height(this.commentFabSize())
          .clip(false)
          .backgroundColor(Color.Transparent)
          .position({
            right: resolveDetailCommentFabSideOffsetVp(this.winHeightVp),
            bottom: resolveDetailCommentFabBottomOffsetVp(this.winHeightVp, this.bottomInset)
          })
          .transition(SmartGrip.edgeTransition(false))
        }
        }

        Row().width(0).height(0)
          .bindSheet($$this.subSheetOpen, this.subReplyDrawer(), this.subReplySheetOpts())

        Row().width(0).height(0)
          .bindSheet($$this.repostSheetOpen, this.repostDrawer(), this.buildSheetOpts(SheetSize.FIT_CONTENT, () => {
            this.repostSheetOpen = false;
            this.repostEmoteOpen = false;
          }))

        Row().width(0).height(0)
          .bindSheet($$this.commentComposeOpen, this.commentComposeDrawer(), this.buildSheetOpts(SheetSize.FIT_CONTENT, () => {
            this.commentComposeOpen = false;
            this.commentEmoteOpen = false;
            this.replyToTarget = null;
            this.commentMentionQuery = null;
            this.commentMentionDismissedStart = -1;
          }, GLASS_REGION_COMMENT))
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.pageRootBg())
    }
    .title(
      { builder: () => { this.pageTopBar(); }, height: FloatingBarSpec.titleH(this.topInset, false) },
      FloatingBarSpec.titleOpts()
    )
    .hideTitleBar(this.isTopBarCollapsed(), true)
    .hideBackButton(true)
    .attributeModifier(this.pageTrans)
    .onReady((ctx: NavDestinationContext) => {
      this.pageTrans.bind(ctx);
    })
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .backgroundColor(this.pageRootBg())
    .onShown(() => {
      KeyboardShortcuts.registerBackHandler(this.shortcutId, (): boolean => {
        if (this.commentComposeOpen) {
          this.commentComposeOpen = false;
          this.replyToTarget = null;
          return true;
        }
        if (this.subSheetOpen) {
          const step: SubReplyBackStep = resolveSubReplyBackStep(
            this.subEmoteOpen,
            this.subComposerOpen,
            this.subReplyInputMode,
            false
          );
          if (step === 'close_emote') {
            this.subEmoteOpen = false;
            return true;
          }
          if (step === 'close_composer') {
            this.collapseSubComposer();
            return true;
          }
          this.subSheetOpen = false;
          return true;
        }
        if (this.repostSheetOpen) {
          this.repostSheetOpen = false;
          return true;
        }
        return false;
      });
    })
    .onHidden(() => {
      KeyboardShortcuts.unregisterBackHandler(this.shortcutId);
    })
    .onBackPressed(() => {
      const openImg: string | undefined = AppStorage.get<string>('bigImg');
      if (openImg !== undefined && openImg !== '') {
        AppStorage.setOrCreate('bigImgCloseReq', Date.now());
        return true;
      }
      return false;
    })
  }
}
