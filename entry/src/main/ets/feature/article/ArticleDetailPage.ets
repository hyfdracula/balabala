import { CommonModifier } from '@kit.ArkUI';
import { isCompactHeight, isCompactWidth, isSquareOrWideScreen, resolvePagePad, resolveReadingMaxWidth } from '../../common/Adaptive';
import { AiCommentFoldBar } from '../../common/AiCommentFoldBar';
import { AiCommentTagBadge, AiContentLabel, AiContentNoticeBanner, ContentNoticeInfo, ContentNoticeKind } from '../../common/AiContentLabel';
import { ChargedCommentBadge } from '../../common/ChargedCommentBadge';
import { AppCtx } from '../../common/AppCtx';
import { ArrayDataSource } from '../../common/ArrayDataSource';
import { BiliLinkNavigator } from '../../common/BiliLinkNavigator';
import {
  extractOpusParagraphRichLinks,
  OpusParagraphTextResult,
  shiftOccurrenceJumpLinksForPrefix
} from '../../common/DynamicRichPictureHelper';
import { DafeiyuCommentBanner } from '../../common/DafeiyuCommentBanner';
import { EmptyStateView, FloatingBarSpec, SubPageHeader } from '../../common/Chrome';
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
import { CachedAvatarImage } from '../../common/CachedAvatarImage';
import { VerifiedAvatarView } from '../../common/OfficialVerifyBadge';
import { extractOfficialVerifyFromUserRaw } from '../../common/OfficialVerifyRules';
import { EmotePickerBar, RichEmoteText, shouldBlockSelectableTextMouseScroll } from '../../common/RichEmoteText';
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
import { currentThemePalette } from '../../common/ThemeAppearance';
import { Toast } from '../../common/Toast';
import { ThemePalette, Tokens } from '../../common/Tokens';
import {
  ArticleDetailRouteParam,
  CommentItem,
  CommentJumpLink,
  CommentJumpTarget,
  UpSpaceRouteParam,
  UploadedDynPic
} from '../../common/Types';
import { NavPageTransitionHost } from '../../common/PageTransitionEngine';
import { BiliEmoteApi } from '../../core/api/BiliEmoteApi';
import { BiliUserApi } from '../../core/api/BiliUserApi';
import { BiliVideoApi, CommentFetchMeta, CommentThreadResult } from '../../core/api/BiliVideoApi';
import {
  buildChargedCommentStateSig,
  isChargedComment,
  resolveChargedCommentBadgeText,
  resolveChargedCommentToastText
} from '../../core/comment/ChargedCommentRules';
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
  INTRO_TITLE_LONG_PRESS_DURATION_MS,
  resolveArticleTitleCopyToast,
  resolveIntroTitleCopyText,
  shouldEnableIntroTitleCopy
} from '../player/PlayerIntroDescCopyRules';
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
  MAIN_COMMENT_INPUT_DEFAULT,
  resolveDetailCommentFooterBlankVp,
  shouldShowDetailCommentBottomBar,
  shouldShowDetailCommentFab
} from '../../core/comment/MainCommentInputPolicy';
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
  isPostedCommentByOwner,
  MainCommentFirstPageState,
  MainCommentFooterKind,
  MainCommentLoadMoreStep,
  prependCommentIfMissing,
  removeCommentByRpid,
  resolveCommentJumpMatch,
  resolveMainCommentFirstPageState,
  resolveMainCommentFooterKind,
  SUB_REPLY_SORT_DEFAULT,
  toggleIdInList
} from '../../core/comment/CommentThreadHelpers';
import { BILI_API_BASE, BiliHttp, HttpJsonResult } from '../../core/net/BiliHttp';
import { AiCommentGuard } from '../../core/filter/AiCommentGuard';
import { HomeFilterEngine } from '../../core/filter/HomeFilterEngine';
import { AvatarCache } from '../../core/storage/AvatarCache';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  ArticleBlock,
  ArticleBlockRow,
  ArticleImageDimensions,
  buildArticleBlockRows,
  extractHtmlImgDimensions,
  shouldTriggerArticleListPreload
} from './ArticleRenderRules';

const EMPTY_JUMP_LINKS: CommentJumpLink[] = [];

interface ArticleCommentRow {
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

const EMPTY_ARTICLE_COMMENT_ITEM: CommentItem = {
  rpid: '', oid: '', type: 12, mid: 0, uname: '', avatar: '', level: 0,
  content: '', ctime: 0, likeCount: 0, replyCount: 0, isLiked: false,
  isUpOwner: false, isTop: false, location: '', subReplies: []
};

const EMPTY_ARTICLE_COMMENT_ROW: ArticleCommentRow = {
  item: EMPTY_ARTICLE_COMMENT_ITEM,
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

/** 专栏正文纯文本段落轻量复用组件（@Reusable：零 RichEmoteText/TextController/正则扫描开销） */
@Reusable
@Component
struct ArticleDetailTextBlockCard {
  @Prop text: string = '';
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  aboutToReuse(params: Record<string, Object>): void {
    const nextText: string | undefined = params['text'] as string | undefined;
    if (nextText !== undefined) {
      this.text = nextText;
    }
  }

  build() {
    Text(this.text)
      .fontSize(15)
      .fontColor(this.pal.fg)
      .lineHeight(25)
      .wordBreak(WordBreak.BREAK_WORD)
      .width('100%')
  }
}

/** 专栏正文小标题轻量复用组件（@Reusable） */
@Reusable
@Component
struct ArticleDetailHeadingBlockCard {
  @Prop text: string = '';
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  aboutToReuse(params: Record<string, Object>): void {
    const nextText: string | undefined = params['text'] as string | undefined;
    if (nextText !== undefined) {
      this.text = nextText;
    }
  }

  build() {
    Text(this.text)
      .fontSize(17)
      .fontWeight(FontWeight.Bold)
      .fontColor(this.pal.fg)
      .lineHeight(25)
      .wordBreak(WordBreak.BREAK_WORD)
      .width('100%')
      .padding({ top: 6 })
  }
}

/** 专栏正文含表情/站内链接/内联查看图片富文本段落复用组件（@Reusable，仅对含标记段落按需挂载） */
@Reusable
@Component
struct ArticleDetailRichBlockCard {
  @Prop text: string = '';
  @Prop jumpLinks: CommentJumpLink[] = EMPTY_JUMP_LINKS;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  onOpenLink: (link: CommentJumpLink) => void = () => {};

  aboutToReuse(params: Record<string, Object>): void {
    const nextText: string | undefined = params['text'] as string | undefined;
    if (nextText !== undefined) {
      this.text = nextText;
    }
    const nextLinks: CommentJumpLink[] | undefined = params['jumpLinks'] as CommentJumpLink[] | undefined;
    this.jumpLinks = nextLinks !== undefined ? nextLinks : EMPTY_JUMP_LINKS;
  }

  build() {
    RichEmoteText({
      content: this.text,
      fontSizeVal: 15,
      fontColorVal: this.pal.fg,
      lineHeightVal: 25,
      enableLinks: true,
      jumpLinks: this.jumpLinks,
      onLinkClick: this.onOpenLink
    })
  }
}

/**
 * 专栏正文插图复用组件（@Reusable）：
 * - 已知原图宽高比时按 `aspectRatio` 首帧锁定几何高度，杜绝滑动中异步解码引发的整页跳动重排；
 * - 统一开启 `autoResize(true)` + `syncLoad(false)` 异步降采样解码并配合 `List + LazyForEach` 离屏回收显存。
 */
@Reusable
@Component
struct ArticleDetailImageBlockCard {
  @Prop imageUrl: string = '';
  @Prop imageNodeId: string = '';
  @Prop blockIndex: number = 0;
  @Prop aspectRatioVal: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  onOpenGallery: (idx: number) => void = () => {};

  aboutToReuse(params: Record<string, Object>): void {
    const nextUrl: string | undefined = params['imageUrl'] as string | undefined;
    if (nextUrl !== undefined) {
      this.imageUrl = nextUrl;
    }
    const nextId: string | undefined = params['imageNodeId'] as string | undefined;
    if (nextId !== undefined) {
      this.imageNodeId = nextId;
    }
    const nextIdx: number | undefined = params['blockIndex'] as number | undefined;
    if (nextIdx !== undefined) {
      this.blockIndex = nextIdx;
    }
    const nextRatio: number | undefined = params['aspectRatioVal'] as number | undefined;
    if (nextRatio !== undefined) {
      this.aspectRatioVal = nextRatio;
    }
  }

  build() {
    if (this.aspectRatioVal > 0) {
      Image(this.imageUrl)
        .id(this.imageNodeId)
        .width('100%')
        .aspectRatio(this.aspectRatioVal)
        .borderRadius(Tokens.rMd)
        .objectFit(ImageFit.Contain)
        .autoResize(true)
        .syncLoad(false)
        .backgroundColor(this.pal.surface2)
        .onClick(() => {
          this.onOpenGallery(this.blockIndex);
        })
    } else {
      Image(this.imageUrl)
        .id(this.imageNodeId)
        .width('100%')
        .borderRadius(Tokens.rMd)
        .objectFit(ImageFit.Contain)
        .autoResize(true)
        .syncLoad(false)
        .backgroundColor(this.pal.surface2)
        .onClick(() => {
          this.onOpenGallery(this.blockIndex);
        })
    }
  }
}

/** 专栏详情页主评论区 AI 折叠行复用组件（@Reusable 消除滑动销毁重建） */
@Reusable
@Component
struct ArticleDetailCommentFoldRowCard {
  @Prop row: ArticleCommentRow = EMPTY_ARTICLE_COMMENT_ROW;
  @Prop foldBarPadV: number = 6;
  @Prop showBottomDivider: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  onUnfold: (rpid: string) => void = () => {};
  onBlock: (c: CommentItem) => void = () => {};

  aboutToReuse(params: Record<string, Object>): void {
    const nextRow: ArticleCommentRow | undefined = params['row'] as ArticleCommentRow | undefined;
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
 * 专栏详情页主评论区单条评论复用组件（@Reusable）：
 * - 配合外层 List + LazyForEach + reuseId('art_cmt_row') 实现全量原生虚拟化与节点复用；
 * - 彻底消除原 Scroll + 手写 @State commentWindow + ForEach 在滑动中高频重建评论树导致的卡顿掉帧。
 */
@Reusable
@Component
struct ArticleDetailCommentRowCard {
  @Prop row: ArticleCommentRow = EMPTY_ARTICLE_COMMENT_ROW;
  @Prop ownerMid: number = 0;
  @Prop aiCommentFilterMode: string = 'off';
  @Prop aiCommentThreshold: number = 0;
  @Prop boxLayoutVal: SiblingCommentBoxLayout = resolveSiblingCommentBoxLayout('card', 'standard', 10, 10, 32, 4);
  @Prop spacingVal: CardCommentSpacingMetrics = resolveCardCommentSpacing('standard', 10, 10, 32, 4);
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
    const nextRow: ArticleCommentRow | undefined = params['row'] as ArticleCommentRow | undefined;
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
    Row({ space: this.spacingVal.rowGap }) {
      CachedAvatarImage({
        srcUrl: this.row.item.avatar,
        avatarSize: this.spacingVal.avatarSize,
        officialVerify: this.row.item.officialVerify ?? -1,
        onTap: () => {
          this.onOpenAuthor(this.row.item);
        }
      })
        .id('article_comment_avatar_' + this.row.item.rpid)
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
            badgeId: 'article_comment_charged_badge_' + this.row.item.rpid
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
          sceneKey: 'article_main',
          toggleId: 'article_comment_fold_btn_' + this.row.item.rpid,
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
            keyPrefix: 'art_ci_' + this.row.item.rpid
          })
        }

        Row({ space: 14 }) {
          Row({ space: 4 }) {
            SymbolGlyph(this.row.item.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
              .fontSize(14)
              .fontColor([this.row.item.isLiked ? this.pal.accent : this.pal.dim2])
            Text(this.row.item.likeCount > 0 ? Format.count(this.row.item.likeCount) : '赞')
              .fontSize(11)
              .fontColor(this.row.item.isLiked ? this.pal.accent : this.pal.dim2)
          }
          .padding({ top: 4, bottom: 2, right: 4 })
          .onClick(() => {
            this.onLike(this.row.item, this.row.index);
          })

          Text('回复')
            .fontSize(11)
            .fontColor(this.pal.dim2)
            .padding({ top: 4, bottom: 2, left: 2, right: 4 })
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
            .id('article_comment_block_btn_' + this.row.item.rpid)
            .accessibilityText('拉黑该用户')
            .constraintSize({ minWidth: 28, minHeight: 28 })
            .padding({ top: 4, bottom: 2, left: 6, right: 4 })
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
            .padding({ top: 4, bottom: 2, left: 6, right: 2 })
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              this.onDelete(this.row.item);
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
            upReplied: this.row.upReplied,
            ownerMid: this.ownerMid,
            idPrefix: 'article_comment',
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
    .padding({
      left: this.boxLayoutVal.itemPadH,
      right: this.boxLayoutVal.itemPadH,
      top: this.boxLayoutVal.itemPadTop,
      bottom: this.boxLayoutVal.itemPadBottom
    })
    .borderRadius(this.boxLayoutVal.itemRadius)
    .backgroundColor(this.itemBg())
    .border(this.itemBorder())
    .alignItems(VerticalAlign.Top)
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

function asObj(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== null && v !== undefined && typeof v === 'object') {
    return v as Record<string, Object>;
  }
  return null;
}

function asStr(v: Object | undefined | null): string {
  if (v === null || v === undefined) {
    return '';
  }
  return String(v);
}

function asNum(v: Object | undefined | null, fallback: number = 0): number {
  if (typeof v === 'number' && Number.isFinite(v)) {
    return v;
  }
  if (typeof v === 'string' && v.trim() !== '') {
    const n: number = Number(v);
    if (Number.isFinite(n)) {
      return n;
    }
  }
  return fallback;
}

function decodeHtmlText(raw: string): string {
  return raw
    .replace(/<[^>]+>/g, '')
    .replace(/&nbsp;/g, ' ')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .trim();
}

/**
 * 原生 B 站专栏 / Opus 图文阅读页（对齐 PiliNara 专栏阅读器）：
 * - 同时支持 `cv` 传统专栏与新版 `opus` 富文本图文动态；
 * - 原生排版段落、小标题、高清插图（点击一镜到底查看大图）；
 * - 内置作者关注栏、点赞、全文评论区与带 B 站表情的评论发布。
 */
@Component
export struct ArticleDetailPage {
  @Consume('stack') stack: NavPathStack;
  private readonly pageTrans: NavPageTransitionHost = new NavPageTransitionHost('article_detail');
  @Prop param: ArticleDetailRouteParam = { id: '' };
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
  @StorageLink('filterRev') @Watch('onGlobalSettingsRev') filterRev: number = 0;
  @StorageLink('aiCommentFilterMode') @Watch('syncCommentSource') aiCommentFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  @StorageLink('aiCommentThreshold') @Watch('syncCommentSource') aiCommentThreshold: number = PrefsStore.settings().aiCommentThreshold;
  @StorageLink('aiCommentAvatarScan') aiCommentAvatarScan: boolean = PrefsStore.settings().aiCommentAvatarScan;
  @StorageLink('showAiContentLabel') showAiContentLabel: boolean = true;
  @StorageLink('commentEnterToSend') commentEnterToSend: boolean = PrefsStore.settings().commentEnterToSend;
  @StorageLink(StorageKeys.COMMENT_CARD_SPACING) commentCardSpacing: string = PrefsStore.settings().commentCardSpacing;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.COMMENT_COPY_MODE) commentCopyMode: string = PrefsStore.settings().commentCopyMode;
  @StorageLink(StorageKeys.MAIN_COMMENT_INPUT_MODE) mainCommentInputMode: string = MAIN_COMMENT_INPUT_DEFAULT;
  @StorageLink(StorageKeys.SUB_REPLY_INPUT_MODE) subReplyInputMode: string = PrefsStore.settings().subReplyInputMode;
  @StorageLink(StorageKeys.SUB_REPLY_SHOW_ROOT) subReplyShowRoot: boolean = PrefsStore.settings().subReplyShowRoot;
  @StorageLink(StorageKeys.SMART_GRIP_ON) smartGripOn: boolean = false;
  @StorageLink(StorageKeys.SMART_GRIP_SIDE) smartGripSide: string = 'right';

  private readonly copyTapGuard: CommentTapGuardState = createCommentTapGuardState();
  private readonly subCopyTapGuard: CommentTapGuardState = createCommentTapGuardState();
  private cachedMainSpacingKey: string = '';
  private cachedMainSpacing: CardCommentSpacingMetrics =
    resolveCardCommentSpacing(PrefsStore.settings().commentCardSpacing, 10, 10, 32, 4);
  private cachedMainBoxKey: string = '';
  private cachedMainBox: SiblingCommentBoxLayout = resolveSiblingCommentBoxLayout(
    PrefsStore.settings().playerInfoBoxStyle,
    PrefsStore.settings().commentCardSpacing,
    10, 10, 32, 4
  );

  private mainCommentSpacing(): CardCommentSpacingMetrics {
    const key: string = this.commentCardSpacing;
    if (key !== this.cachedMainSpacingKey) {
      this.cachedMainSpacingKey = key;
      this.cachedMainSpacing = resolveCardCommentSpacing(key, 10, 10, 32, 4);
    }
    return this.cachedMainSpacing;
  }

  private mainCommentBox(): SiblingCommentBoxLayout {
    const key: string = this.playerInfoBoxStyle + '|' + this.commentCardSpacing;
    if (key !== this.cachedMainBoxKey) {
      this.cachedMainBoxKey = key;
      this.cachedMainBox = resolveSiblingCommentBoxLayout(this.playerInfoBoxStyle, this.commentCardSpacing, 10, 10, 32, 4);
    }
    return this.cachedMainBox;
  }

  private detailBodyBox(): DetailBodyBoxLayout {
    return resolveDetailBodyBoxLayout(
      this.playerInfoBoxStyle,
      this.winWidthVp,
      resolvePagePad(this.winWidthVp),
      resolveReadingMaxWidth(this.winWidthVp)
    );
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

  @State private title: string = '';
  @State private cover: string = '';
  @State private authorName: string = '';
  @State @Watch('syncCommentSource') private authorMid: number = 0;
  @State private authorFace: string = '';
  @State private authorOfficialVerify: number = -1;
  @State private pubTimeText: string = '';
  @State private likeCount: number = 0;
  @State private liked: boolean = false;
  @State private contentNotice: string = '';
  @State private contentNoticeLink: string = '';
  @State private isAigc: boolean = false;
  @State @Watch('syncBlockSource') private blocks: ArticleBlock[] = [];
  @State private loading: boolean = true;
  @State private errorMsg: string = '';
  @State private commentOid: string = '';
  @State private commentType: number = 12; // 12=专栏 11=图文 17=动态
  @State private commentSortMode: number = 3; // 3=按热度 2=按时间
  @State private commentsLoading: boolean = false;
  @State private commentLoadingMore: boolean = false;
  @State private commentHasMore: boolean = true;
  @State private commentClosed: boolean = false;
  @State private commentLoadError: string = '';
  @State private commentLoadMoreError: string = '';
  @State private commentFilteredOutCount: number = 0;
  @State private commentServerTotal: number = 0;
  @State @Watch('syncCommentSource') private comments: CommentItem[] = [];
  @State private commentDraft: string = '';
  @State private commentPics: UploadedDynPic[] = [];
  @State private commentUploading: boolean = false;
  @State private commentComposeOpen: boolean = false;
  @State private emoteOpen: boolean = false;
  @State private commentMentionQuery: ActiveMentionSpanQuery | null = null;
  @State private commentMentionDismissedStart: number = -1;
  @State private commentMentionNames: string[] = [];
  @State @Watch('syncCommentSource') private expandedCommentIds: string[] = [];
  @State @Watch('syncCommentSource') private unfoldedAiCommentIds: string[] = [];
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
  @State private subForceShowRoot: boolean = false;
  @State @Watch('syncCommentSource') private highlightMainRpid: string = '';
  @State private highlightSubRpid: string = '';
  private pendingCommentJump: CommentJumpTarget | null = null;
  private pageScroller: Scroller = new Scroller();
  private readonly blockSource: ArrayDataSource<ArticleBlockRow> = new ArrayDataSource<ArticleBlockRow>();
  private readonly commentSource: ArrayDataSource<ArticleCommentRow> = new ArrayDataSource<ArticleCommentRow>();
  private subListScroller: Scroller = new Scroller();
  private pageDisposed: boolean = false;
  private commentReqSeq: number = 0;
  private readonly threadCtrl: CommentThreadController = new CommentThreadController('article');
  private readonly shortcutId: string = KeyboardShortcuts.allocId('art');
  private readonly commentFabBarModifier: CommonModifier = new CommonModifier().clip(false);
  private readonly commentInputCtrl: EmoteRichInputController = new EmoteRichInputController();
  private readonly subInputCtrl: EmoteRichInputController = new EmoteRichInputController();
  private commentSelectedMentions: Record<string, number> = {};
  private subSelectedMentions: Record<string, number> = {};
  private lastCommentLinkTapAt: number = 0;
  private lastCommentFoldTapAt: number = 0;
  private subComposerFocusTimer: number = -1;
  private subScrollTimer: number = -1;

  private readonly handleOpenArticleGallery = (idx: number): void => {
    Haptics.tap();
    this.openArticleImageGallery(idx);
  };

  private readonly handleUnfoldAiComment = (rpid: string): void => {
    this.unfoldAiComment(rpid);
  };

  private readonly handleBlockAiFoldUser = (c: CommentItem): void => {
    this.blockArticleAiCommentUser(c);
  };

  private readonly handleBlockMainCommentUser = (c: CommentItem): void => {
    this.blockArticleAiCommentUser(c, true);
  };

  private readonly handleOpenMainCommentAuthor = (c: CommentItem): void => {
    this.openCommentAuthorSpace(c, false);
  };

  private readonly handleOpenMainCommentLink = (link: CommentJumpLink): void => {
    this.openCommentLink(link, false);
  };

  private readonly handleToggleMainCommentExpanded = (rpid: string): void => {
    this.lastCommentFoldTapAt = Date.now();
    this.toggleCommentExpanded('art_' + rpid);
  };

  private readonly handleLikeMainComment = (c: CommentItem, idx: number): void => {
    this.toggleCommentLike(c, idx);
  };

  private readonly handleReplyMainComment = (c: CommentItem): void => {
    this.openSubReplies(c);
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
    return (Date.now() - this.lastCommentLinkTapAt) < 280 ||
      (Date.now() - this.lastCommentFoldTapAt) < 280;
  };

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
            focusControl.requestFocus('article_sub_input');
          } catch (_e) {
          }
        }
      }, 60);
      return;
    }
    try {
      focusControl.requestFocus('article_sub_input');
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

  private isCommentGlassOn(): boolean {
    return resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassCommentOn);
  }

  private composeFieldSpec(): CommentComposerFieldSpec {
    const active: boolean = resolveCommentSendGlassActive(
      this.hdsOn,
      this.materialQuality,
      this.glassCommentOn,
      this.commentSendImmersive
    );
    return resolveCommentComposerFieldSpec(active, this.themeDark, this.glassStrength, this.pal.surface2);
  }

  private composeFieldBorder(): BorderOptions {
    const spec: CommentComposerFieldSpec = this.composeFieldSpec();
    return { width: spec.borderWidth, color: spec.borderColor };
  }

  private subComposeFieldBg(): ResourceColor {
    const spec: CommentComposerFieldSpec = this.composeFieldSpec();
    return spec.useGlass ? spec.bgColor : this.commentInputFieldBg();
  }

  private commentInputFieldBg(): ResourceColor {
    if (this.isCommentGlassOn()) {
      return this.themeDark ? '#24FFFFFF' : '#12000000';
    }
    return this.pal.surface2;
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
      this.commentComposeOpen = true;
    })
  }

  @Builder
  commentComposeDrawer() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Text('发表评论')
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
        .id('article_cmt_compose_close_btn')
        .accessibilityText('关闭评论输入栏')
        .width(30)
        .height(30)
        .borderRadius(15)
        .backgroundColor(this.pal.surface2)
        .onClick(() => {
          this.commentInputCtrl.stopEditing();
          this.emoteOpen = false;
          this.commentComposeOpen = false;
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
          void this.pickArticleCommentPics();
        }
      })

      if (this.isMainMentionPickerVisible()) {
        CommentMentionPickerBar({
          query: this.commentMentionQuery !== null ? this.commentMentionQuery.query : '',
          localCandidates: this.localMainMentionCandidates(),
          idPrefix: 'article_cmt_mention',
          onPick: (u: CommentMentionUser) => {
            this.handlePickMainMention(u);
          },
          onDismiss: () => {
            this.commentMentionDismissedStart = this.commentMentionQuery !== null ? this.commentMentionQuery.replaceStart : -1;
          }
        })
      } else if (this.emoteOpen) {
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
            .fontColor([this.emoteOpen ? this.pal.accent : this.pal.dim])
        }
        .id('article_cmt_emote_btn')
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.composeFieldSpec().bgColor)
        .border(this.composeFieldBorder())
        .onClick(() => {
          Haptics.tick();
          if (this.commentMentionQuery !== null) {
            this.commentMentionDismissedStart = this.commentMentionQuery.replaceStart;
          }
          if (!this.emoteOpen) {
            this.commentInputCtrl.stopEditing();
          }
          this.emoteOpen = !this.emoteOpen;
        })

        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.at'))
            .fontSize(16.5)
            .fontColor([this.isMainMentionPickerVisible() ? resolveCommentMentionColor(this.themeDark, this.pal.accent) : this.pal.dim])
        }
        .id('article_cmt_mention_btn')
        .accessibilityText('提及用户')
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.isMainMentionPickerVisible()
          ? resolveCommentMentionSoftColor(this.themeDark, this.pal.accentSoft)
          : this.composeFieldSpec().bgColor)
        .border(this.isMainMentionPickerVisible() ? { width: 0, color: Color.Transparent } : this.composeFieldBorder())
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
        .backgroundColor(this.commentPics.length > 0 ? this.pal.accentSoft : this.composeFieldSpec().bgColor)
        .border(this.commentPics.length > 0 ? { width: 0, color: Color.Transparent } : this.composeFieldBorder())
        .onClick(() => {
          Haptics.tap();
          void this.pickArticleCommentPics();
        })

        EmoteRichInput({
          text: this.commentDraft,
          placeholder: '发表友善专栏评论...',
          inputId: 'article_cmt_input',
          minHeightVal: 40,
          maxHeightVal: 116,
          fontSizeVal: Tokens.fsBody,
          bgColorVal: this.composeFieldSpec().bgColor,
          borderOpts: this.composeFieldBorder(),
          borderRadiusVal: 20,
          padLeft: 14,
          padRight: 14,
          padTop: 10,
          padBottom: 10,
          enterKey: this.commentEnterToSend ? EnterKeyType.Send : EnterKeyType.NEW_LINE,
          autoFocus: !this.emoteOpen,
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
            } else if (q.replaceStart !== this.commentMentionDismissedStart && this.emoteOpen) {
              this.emoteOpen = false;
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
          padH: 14,
          padV: 10,
          onSend: () => {
            this.submitComment();
          }
        })
          .id('article_cmt_send_btn')
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 18, bottom: this.bottomInset + 20 })
  }

  aboutToAppear(): void {
    this.title = this.param.title ?? '';
    this.cover = this.param.cover ?? '';
    this.authorName = this.param.authorName ?? '';
    this.authorMid = this.param.authorMid ?? 0;
    this.commentSortMode = PrefsStore.settings().defaultCommentSort === 2 ? 2 : 3;
    if (this.param.commentJump !== undefined) {
      this.pendingCommentJump = this.param.commentJump;
      this.highlightMainRpid = this.param.commentJump.rootId !== ''
        ? this.param.commentJump.rootId
        : this.param.commentJump.targetRpid;
    }
    void this.loadArticle();
  }

  aboutToDisappear(): void {
    this.pageDisposed = true;
    this.pageTrans.unbind();
    this.clearSubComposerFocusTimer();
    this.clearSubScrollTimer();
    resetCommentTapGuard(this.copyTapGuard);
    resetCommentTapGuard(this.subCopyTapGuard);
    KeyboardShortcuts.unregisterBackHandler(this.shortcutId);
    this.threadCtrl.dispose();
  }

  private onGlobalSettingsRev(): void {
    const res: CommentAiSyncResult = this.threadCtrl.syncAiFilterPrefs(
      this.authorMid, this.comments, this.subReplies, this.commentFilteredOutCount, this.commentLoadError, this.subTarget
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
    if (res.needReload && this.commentOid !== '') {
      void this.loadArticleComments(this.commentSortMode);
      if (res.subRootBlocked !== true && this.subSheetOpen && this.subTarget !== null) {
        this.openSubReplies(this.subTarget, true);
      }
      return;
    }
    if (res.nextMain !== null) {
      this.comments = res.nextMain;
      if (!blockOnly) {
        this.scheduleArticleAvatarScan(this.comments, true);
      }
    }
    if (res.subRootBlocked !== true && res.nextSub !== null) {
      this.subReplies = res.nextSub;
    }
  }

  private resolvedArticleCommentDisplayCount(): number {
    return Math.max(this.commentServerTotal, this.comments.length);
  }

  private async loadArticleComments(mode?: number): Promise<void> {
    const targetOid: string = this.commentOid.trim();
    const targetType: number = this.commentType;
    const targetSort: number = mode !== undefined ? (mode === 2 ? 2 : 3) : this.commentSortMode;
    const reqSeq: number = ++this.commentReqSeq;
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
    if (targetOid === '' || targetOid === '0') {
      this.comments = [];
      this.commentHasMore = false;
      this.commentsLoading = false;
      return;
    }
    this.commentsLoading = true;
    const seekRpid: string = this.pendingCommentJump !== null
      ? (this.pendingCommentJump.targetRpid !== '' ? this.pendingCommentJump.targetRpid : this.pendingCommentJump.rootId)
      : '';
    try {
      const list: CommentItem[] = await BiliVideoApi.fetchComments(
        targetOid,
        targetType,
        1,
        targetSort,
        this.authorMid,
        undefined,
        seekRpid
      );
      await Motion.awaitTransitionSettle(500);
      if (this.pageDisposed || reqSeq !== this.commentReqSeq || this.commentOid.trim() !== targetOid) {
        return;
      }
      const cmtMeta: CommentFetchMeta = BiliVideoApi.getLastCommentFetchMeta(targetOid, targetType, targetSort);
      const firstState: MainCommentFirstPageState = resolveMainCommentFirstPageState(list, cmtMeta);
      this.comments = list;
      this.commentClosed = firstState.closed;
      this.commentLoadError = firstState.loadError;
      this.commentFilteredOutCount = firstState.filteredOutCount;
      this.commentHasMore = firstState.hasMore;
      if (firstState.serverTotalCount > 0) {
        this.commentServerTotal = firstState.serverTotalCount;
      }
      this.commentsLoading = false;
      AvatarCache.prefetchComments(list, 24);
      this.scheduleArticleAvatarScan(list, true);
      if (this.pendingCommentJump !== null) {
        void this.consumePendingCommentJump(targetOid, targetType);
      }
    } catch (_e) {
      if (!this.pageDisposed && reqSeq === this.commentReqSeq) {
        this.commentLoadError = '评论加载异常';
        this.commentHasMore = false;
        this.commentsLoading = false;
      }
    }
  }

  private async loadMoreArticleComments(manual: boolean = false): Promise<void> {
    if (this.commentsLoading || this.commentLoadingMore || !this.commentHasMore || this.commentClosed) {
      return;
    }
    const targetOid: string = this.commentOid.trim();
    const targetType: number = this.commentType;
    if (targetOid === '' || targetOid === '0') {
      this.commentHasMore = false;
      return;
    }
    const reqSeq: number = this.commentReqSeq;
    const reqSort: number = this.commentSortMode;
    await this.threadCtrl.loadMoreMainComments({
      oid: targetOid,
      type: targetType,
      sort: reqSort,
      fallbackUpMid: this.authorMid,
      manual: manual,
      isStillValid: (): boolean => !this.pageDisposed &&
        reqSeq === this.commentReqSeq &&
        reqSort === this.commentSortMode &&
        this.commentOid.trim() === targetOid,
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
        }
        if (newlyFetched.length > 0) {
          this.scheduleArticleAvatarScan(newlyFetched, false);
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

  private syncBlockSource(): void {
    const rows: ArticleBlockRow[] = buildArticleBlockRows(this.param.id, this.blocks);
    this.blockSource.sync(
      rows,
      (r: ArticleBlockRow): string => r.key,
      (a: ArticleBlockRow, b: ArticleBlockRow): boolean =>
        a.key === b.key &&
        a.index === b.index &&
        a.block === b.block &&
        a.needsRichText === b.needsRichText &&
        a.aspectRatio === b.aspectRatio
    );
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
      const expanded: boolean = this.isCommentExpanded('art_' + c.rpid);
      const isUp: boolean = c.isUpOwner || (this.authorMid > 0 && c.mid > 0 && c.mid === this.authorMid);
      const upRep: boolean = this.hasArticleUpReplied(c);
      const highlighted: boolean = this.highlightMainRpid !== '' && c.rpid === this.highlightMainRpid;
      const aiFolded: boolean = this.isAiFolded(c) && !highlighted;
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
        'ac_' + c.rpid + '_' + (c.isLiked ? '1' : '0') + '_' + c.likeCount + '_' + c.replyCount + '_' +
        (expanded ? 'e' : 'c') + '_' +
        (isUp ? 'u' : '') + (c.upLiked === true ? 'l' : '') +
        (upRep ? 'r' : '') + buildChargedCommentStateSig(c) + '_' + (highlighted ? 'hl' : '') + '_' +
        this.aiCommentFilterMode + '_' + aiSig + '_' +
        buildSubReplyPreviewStateSig(c.subReplies, this.aiCommentFilterMode, this.aiCommentThreshold)
      );
    }
    const stableIds: string[] = buildStableCommentRowIds(list);
    const keys: string[] = deduplicateRowKeys(rawKeys);
    const rows: ArticleCommentRow[] = [];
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
        canDelete: BiliVideoApi.canDeleteComment(c, this.authorMid),
        canBlock: c.mid > 0 && c.mid !== myMid
      });
    }
    this.commentSource.sync(
      rows,
      (r: ArticleCommentRow): string => r.stableId,
      (a: ArticleCommentRow, b: ArticleCommentRow): boolean =>
        a.key === b.key && a.item === b.item && a.index === b.index
    );
  }

  private checkArticleCommentsReachEnd(): void {
    if (this.commentOid.trim() === '' || this.commentsLoading || this.commentLoadingMore ||
      !this.commentHasMore || this.commentClosed || this.comments.length === 0) {
      return;
    }
    void this.loadMoreArticleComments(false);
  }

  private articleCommentFooterKind(): MainCommentFooterKind {
    return resolveMainCommentFooterKind(
      this.commentLoadingMore,
      this.commentLoadMoreError,
      this.commentHasMore,
      this.comments.length,
      this.resolvedArticleCommentDisplayCount(),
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
    const ctype: number = jump.type > 0 ? jump.type : (resolvedType > 0 ? resolvedType : 12);
    const rootId: string = jump.rootId !== '' ? jump.rootId : jump.targetRpid;
    const targetId: string = jump.targetRpid !== '' ? jump.targetRpid : rootId;
    if (oid === '' || rootId === '') {
      return;
    }
    const thread: CommentThreadResult = await BiliVideoApi.fetchCommentThread(
      oid, ctype, rootId, targetId, this.authorMid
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

  private shouldShowArticleNotice(): boolean {
    const k: ContentNoticeKind = AiContentLabel.classify(this.contentNotice, this.isAigc);
    if (k === 'none') {
      return false;
    }
    if ((k === 'ai_declared' || k === 'ai_suspected') && !this.showAiContentLabel) {
      return false;
    }
    return AiContentLabel.effectiveMessage(this.contentNotice, this.isAigc) !== '';
  }

  private switchCommentSort(mode: number): void {
    const nextMode: number = mode === 2 ? 2 : 3;
    if (this.commentSortMode === nextMode) {
      return;
    }
    Haptics.tick();
    this.commentSortMode = nextMode;
    void this.loadArticleComments(nextMode);
  }

  private isAiUnfolded(rpid: string): boolean {
    return this.unfoldedAiCommentIds.indexOf(rpid) >= 0;
  }

  private unfoldAiComment(rpid: string): void {
    this.unfoldedAiCommentIds = appendUniqueId(this.unfoldedAiCommentIds, rpid);
  }

  private isAiFolded(c: CommentItem): boolean {
    return AiCommentGuard.shouldFold(c, this.aiCommentFilterMode, this.aiCommentThreshold, this.isAiUnfolded(c.rpid));
  }

  private blockArticleAiCommentUser(c: CommentItem, forceAsk: boolean = false): void {
    this.threadCtrl.blockAiCommentUser(c, this.commentOid, this.commentType, (mid: number) => {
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

  private batchBlockArticleAiMids(mids: number[]): void {
    if (mids.length === 0) {
      return;
    }
    this.comments = AiCommentGuard.removeMidsFromList(this.comments, mids);
    this.subReplies = AiCommentGuard.removeMidsFromList(this.subReplies, mids);
  }

  private scheduleArticleAvatarScan(list: CommentItem[], resetScope: boolean): void {
    this.threadCtrl.scheduleMainAvatarScan(
      list, this.authorMid, () => this.comments, (next: CommentItem[]) => { this.comments = next; }, resetScope
    );
  }

  private async loadArticle(): Promise<void> {
    this.loading = true;
    this.errorMsg = '';
    const cleanId: string = this.param.id.replace(/^cv/i, '').trim();
    if (cleanId === '') {
      this.errorMsg = '无效的专栏或图文 ID';
      this.loading = false;
      return;
    }

    let ok: boolean = false;
    if (this.param.isOpus === true || cleanId.length >= 12) {
      ok = await this.loadOpusDetail(cleanId);
    }
    if (!ok && !this.pageDisposed) {
      ok = await this.loadCvArticle(cleanId);
    }
    await Motion.awaitTransitionSettle(500);
    if (this.pageDisposed) {
      return;
    }
    if (!ok && this.blocks.length === 0) {
      this.errorMsg = '未能解析专栏正文（可能需要登录或专栏已删除）';
    }
    this.loading = false;

    if (this.commentOid === '' && this.pendingCommentJump !== null && this.pendingCommentJump.oid !== '') {
      this.commentOid = this.pendingCommentJump.oid;
      if (this.pendingCommentJump.type > 0) {
        this.commentType = this.pendingCommentJump.type;
      }
    }
    if (this.commentOid !== '') {
      await this.loadArticleComments(this.commentSortMode);
    }
  }

  private async loadOpusDetail(opusId: string): Promise<boolean> {
    const res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/polymer/web-dynamic/v1/opus/detail',
      { 'id': opusId, 'timezone_offset': '-480', 'features': 'itemOpusStyle,opusBigCover' }
    );
    if (this.pageDisposed || !res.ok || res.raw === null) {
      return false;
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const item: Record<string, Object> | null = data !== null ? asObj(data['item']) : null;
    if (item === null) {
      return false;
    }
    const basic: Record<string, Object> | null = asObj(item['basic']);
    let opusAigc: boolean = false;
    if (basic !== null) {
      this.commentOid = asStr(basic['comment_id_str']);
      this.commentType = asNum(basic['comment_type'], 11);
      if (this.title === '') {
        this.title = asStr(basic['title']);
      }
      opusAigc = basic['aigc'] === true || asNum(basic['aigc']) === 1;
    }
    let opusDispute: Record<string, Object> | null = null;
    const modules = item['modules'];
    const parsed: ArticleBlock[] = [];
    if (Array.isArray(modules)) {
      for (let i = 0; i < modules.length; i++) {
        const mod: Record<string, Object> | null = asObj(modules[i] as Object);
        if (mod === null) {
          continue;
        }
        const mType: string = asStr(mod['module_type']);
        if (mType === 'MODULE_TYPE_TITLE') {
          const mt: Record<string, Object> | null = asObj(mod['module_title']);
          if (mt !== null && asStr(mt['text']) !== '') {
            this.title = asStr(mt['text']);
          }
        } else if (mType === 'MODULE_TYPE_AUTHOR') {
          const ma: Record<string, Object> | null = asObj(mod['module_author']);
          if (ma !== null) {
            this.authorName = asStr(ma['name']);
            this.authorMid = asNum(ma['mid']);
            this.authorFace = Format.imgUrl(asStr(ma['face']), 120);
            this.authorOfficialVerify = extractOfficialVerifyFromUserRaw(ma).type;
            this.pubTimeText = asStr(ma['pub_time']);
          }
        } else if (mType === 'MODULE_TYPE_TOP') {
          const mtop: Record<string, Object> | null = asObj(mod['module_top']);
          const disp: Record<string, Object> | null = mtop !== null ? asObj(mtop['display']) : null;
          const album: Record<string, Object> | null = disp !== null ? asObj(disp['album']) : null;
          const pics = album !== null ? album['pics'] : undefined;
          if (Array.isArray(pics)) {
            for (let pi = 0; pi < pics.length; pi++) {
              const po: Record<string, Object> | null = asObj(pics[pi] as Object);
              const rawU: string = po !== null
                ? (asStr(po['url']) !== '' ? asStr(po['url']) : asStr(po['src']))
                : '';
              const u: string = Format.imgUrl(rawU, 960);
              const pw: number = po !== null ? asNum(po['width']) : 0;
              const ph: number = po !== null ? asNum(po['height']) : 0;
              if (u !== '') {
                if (this.cover === '') {
                  this.cover = u;
                }
                parsed.push({ kind: 'image', text: '', imageUrl: u, imgWidth: pw, imgHeight: ph });
              }
            }
          }
        } else if (mType === 'MODULE_TYPE_CONTENT') {
          const mc: Record<string, Object> | null = asObj(mod['module_content']);
          const paras = mc !== null ? mc['paragraphs'] : undefined;
          if (Array.isArray(paras)) {
            const contentBlocks: ArticleBlock[] = this.parseOpusParagraphBlocks(paras as Object[], opusId);
            for (let bi = 0; bi < contentBlocks.length && parsed.length < 220; bi++) {
              parsed.push(contentBlocks[bi]);
            }
          }
        } else if (mType === 'MODULE_TYPE_DISPUTE') {
          opusDispute = asObj(mod['module_dispute']);
        } else if (mType === 'MODULE_TYPE_STAT') {
          const ms: Record<string, Object> | null = asObj(mod['module_stat']);
          const lk: Record<string, Object> | null = ms !== null ? asObj(ms['like']) : null;
          if (lk !== null) {
            this.likeCount = asNum(lk['count']);
            this.liked = lk['status'] === true;
          }
        }
      }
    }
    const opusNotice: ContentNoticeInfo = AiContentLabel.extractFromDynamicDispute(opusDispute, opusAigc);
    this.contentNotice = opusNotice.msg;
    this.contentNoticeLink = opusNotice.link;
    this.isAigc = opusAigc || AiContentLabel.isAiNotice(opusNotice.msg);
    this.blocks = parsed;
    return parsed.length > 0 || this.title !== '';
  }

  private parseOpusParagraphBlocks(paras: Object[], fallbackOpusId: string = ''): ArticleBlock[] {
    const parsed: ArticleBlock[] = [];
    for (let pi = 0; pi < paras.length && parsed.length < 220; pi++) {
      const pObj: Record<string, Object> | null = asObj(paras[pi]);
      if (pObj === null) {
        continue;
      }
      const paraType: number = asNum(pObj['para_type'], 1);
      if (paraType === 2) {
        const picObj: Record<string, Object> | null = asObj(pObj['pic']);
        const pics = picObj !== null ? picObj['pics'] : undefined;
        if (Array.isArray(pics)) {
          for (let k = 0; k < pics.length; k++) {
            const po: Record<string, Object> | null = asObj(pics[k] as Object);
            const rawU: string = po !== null
              ? (asStr(po['url']) !== '' ? asStr(po['url']) : asStr(po['src']))
              : '';
            const u: string = Format.imgUrl(rawU, 960);
            const pw: number = po !== null ? asNum(po['width']) : 0;
            const ph: number = po !== null ? asNum(po['height']) : 0;
            if (u !== '') {
              parsed.push({ kind: 'image', text: '', imageUrl: u, imgWidth: pw, imgHeight: ph });
            }
          }
        }
      } else {
        const txtObj: Record<string, Object> | null = asObj(pObj['text']);
        const paraRes: OpusParagraphTextResult = extractOpusParagraphRichLinks(
          txtObj !== null ? txtObj['nodes'] : undefined,
          fallbackOpusId
        );
        if (paraRes.emojiNodes.length > 0) {
          BiliEmoteApi.registerFromRichNodes(paraRes.emojiNodes);
        }
        if (paraRes.text !== '') {
          parsed.push({
            kind: (paraType === 3 || paraType === 8 || paraType === 9) ? 'heading' : 'text',
            text: paraRes.text,
            imageUrl: '',
            imgWidth: 0,
            imgHeight: 0,
            jumpLinks: paraRes.jumpLinks.length > 0 ? paraRes.jumpLinks : undefined
          });
        } else if (paraType === 5) {
          const listObj: Record<string, Object> | null = asObj(pObj['list']);
          const listItems = listObj !== null ? listObj['items'] : undefined;
          if (Array.isArray(listItems)) {
            for (let li = 0; li < listItems.length; li++) {
              const liObj: Record<string, Object> | null = asObj(listItems[li] as Object);
              const liRes: OpusParagraphTextResult = extractOpusParagraphRichLinks(
                liObj !== null ? liObj['nodes'] : undefined,
                fallbackOpusId
              );
              if (liRes.emojiNodes.length > 0) {
                BiliEmoteApi.registerFromRichNodes(liRes.emojiNodes);
              }
              if (liRes.text !== '') {
                const bulletPrefix: string = '\u2022 ';
                if (liRes.jumpLinks.length > 0) {
                  shiftOccurrenceJumpLinksForPrefix(liRes.jumpLinks, bulletPrefix);
                }
                parsed.push({
                  kind: 'text',
                  text: bulletPrefix + liRes.text,
                  imageUrl: '',
                  imgWidth: 0,
                  imgHeight: 0,
                  jumpLinks: liRes.jumpLinks.length > 0 ? liRes.jumpLinks : undefined
                });
              }
            }
          }
        }
      }
    }
    return parsed;
  }

  private parseArticleHtmlBlocks(html: string): ArticleBlock[] {
    const parsed: ArticleBlock[] = [];
    const tokenRe: RegExp = /<(h[1-3]|p|figure)[^>]*>([\s\S]*?)<\/\1>|<img[^>]+(?:data-src|src)=["']([^"']+)["'][^>]*>/gi;
    let m: RegExpExecArray | null = tokenRe.exec(html);
    while (m !== null && parsed.length < 180) {
      if (m[3] !== undefined && m[3] !== '') {
        const imgUrl: string = Format.imgUrl(m[3], 960);
        if (imgUrl.indexOf('hdslb.com') >= 0 && imgUrl.indexOf('face') < 0) {
          const dims: ArticleImageDimensions = extractHtmlImgDimensions(m[0]);
          parsed.push({ kind: 'image', text: '', imageUrl: imgUrl, imgWidth: dims.width, imgHeight: dims.height });
        }
      } else if (m[1] !== undefined) {
        const tag: string = m[1].toLowerCase();
        const inner: string = m[2] ?? '';
        const imgTagMatch = inner.match(/<img[^>]+(?:data-src|src)=["']([^"']+)["'][^>]*>/i);
        if (imgTagMatch !== null && imgTagMatch.length > 1) {
          const imgUrl: string = Format.imgUrl(imgTagMatch[1], 960);
          if (imgUrl.indexOf('hdslb.com') >= 0) {
            const dims: ArticleImageDimensions = extractHtmlImgDimensions(imgTagMatch[0]);
            parsed.push({ kind: 'image', text: '', imageUrl: imgUrl, imgWidth: dims.width, imgHeight: dims.height });
          }
        } else {
          const imgIn = inner.match(/(?:data-src|src)=["']([^"']+)["']/i);
          if (imgIn !== null && imgIn.length > 1) {
            const imgUrl: string = Format.imgUrl(imgIn[1], 960);
            if (imgUrl.indexOf('hdslb.com') >= 0) {
              parsed.push({ kind: 'image', text: '', imageUrl: imgUrl, imgWidth: 0, imgHeight: 0 });
            }
          }
        }
        const plain: string = decodeHtmlText(inner);
        if (plain.length >= 2) {
          parsed.push({
            kind: tag.startsWith('h') ? 'heading' : 'text',
            text: plain,
            imageUrl: '',
            imgWidth: 0,
            imgHeight: 0
          });
        }
      }
      m = tokenRe.exec(html);
    }
    return parsed;
  }

  private async loadCvArticle(cvId: string): Promise<boolean> {
    // 优先走 App 签名 /x/article/view 结构化接口（零 412/验证码，同时兼容新版 opus 段落与经典 HTML 正文）
    const viewData: Record<string, Object> | null = await BiliUserApi.fetchArticleViewRaw(cvId);
    if (this.pageDisposed) {
      return false;
    }
    if (viewData !== null) {
      const vt: string = Format.stripHtml(asStr(viewData['title'])).trim();
      if (vt !== '') {
        this.title = vt;
      }
      const auth: Record<string, Object> | null = asObj(viewData['author']);
      if (auth !== null) {
        const an: string = asStr(auth['name']).trim();
        if (an !== '') {
          this.authorName = an;
        }
        const am: number = asNum(auth['mid']);
        if (am > 0) {
          this.authorMid = am;
        }
        const af: string = Format.imgUrl(asStr(auth['face']), 120);
        if (af !== '') {
          this.authorFace = af;
        }
        const ov: number = extractOfficialVerifyFromUserRaw(auth).type;
        if (ov >= 0) {
          this.authorOfficialVerify = ov;
        }
      }
      const pubSec: number = asNum(viewData['publish_time']) || asNum(viewData['ctime']);
      if (pubSec > 0 && this.pubTimeText === '') {
        this.pubTimeText = Format.relativeTime(pubSec);
      }
      let covRaw: string = asStr(viewData['banner_url']).trim();
      if (covRaw === '') {
        const imgUrls = viewData['image_urls'];
        if (Array.isArray(imgUrls) && imgUrls.length > 0) {
          covRaw = asStr(imgUrls[0] as Object).trim();
        }
      }
      const cov: string = Format.imgUrl(covRaw, 960);
      if (cov !== '') {
        this.cover = cov;
      }
      const stats: Record<string, Object> | null = asObj(viewData['stats']);
      if (stats !== null) {
        this.likeCount = asNum(stats['like']);
      }
      this.commentOid = cvId;
      this.commentType = 12;

      const dynIdStrForOpus: string = asStr(viewData['dyn_id_str']).trim();
      const opusObj: Record<string, Object> | null = asObj(viewData['opus']);
      const opusContent: Record<string, Object> | null = opusObj !== null ? asObj(opusObj['content']) : null;
      const opusParas = opusContent !== null ? opusContent['paragraphs'] : undefined;
      if (Array.isArray(opusParas) && opusParas.length > 0) {
        const parsedOpus: ArticleBlock[] = this.parseOpusParagraphBlocks(opusParas as Object[], dynIdStrForOpus);
        if (parsedOpus.length > 0) {
          this.blocks = parsedOpus;
          return true;
        }
      }
      const contentHtml: string = asStr(viewData['content']);
      if (contentHtml !== '') {
        const parsedHtml: ArticleBlock[] = this.parseArticleHtmlBlocks(contentHtml);
        if (parsedHtml.length > 0) {
          this.blocks = parsedHtml;
          return true;
        }
      }
      if (dynIdStrForOpus !== '' && dynIdStrForOpus.length >= 12) {
        const opOk: boolean = await this.loadOpusDetail(dynIdStrForOpus);
        if (opOk && this.blocks.length > 0) {
          return true;
        }
      }
      const sumText: string = Format.stripHtml(asStr(viewData['summary'])).replace(/\[图片\]/g, '').trim();
      if (sumText !== '') {
        this.blocks = [{ kind: 'text', text: sumText, imageUrl: '', imgWidth: 0, imgHeight: 0 }];
        return true;
      }
    }

    const infoRes: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/article/viewinfo',
      { 'id': cvId }
    );
    if (this.pageDisposed) {
      return false;
    }
    if (infoRes.ok && infoRes.raw !== null) {
      const d: Record<string, Object> | null = asObj(infoRes.raw['data']);
      if (d !== null) {
        this.title = asStr(d['title']) !== '' ? asStr(d['title']) : this.title;
        this.authorName = asStr(d['author_name']);
        this.authorMid = asNum(d['mid']);
        const cov: string = Format.imgUrl(asStr(d['banner_url']), 960);
        if (cov !== '') {
          this.cover = cov;
        }
        const stats: Record<string, Object> | null = asObj(d['stats']);
        if (stats !== null) {
          this.likeCount = asNum(stats['like']);
        }
        this.commentOid = cvId;
        this.commentType = 12;
      }
    }

    // 拉取专栏 HTML 正文并轻量解析段落与图片
    const html: string = await BiliHttp.getText('https://www.bilibili.com/read/cv' + cvId);
    if (this.pageDisposed) {
      return false;
    }
    if (html !== '') {
      const parsed: ArticleBlock[] = this.parseArticleHtmlBlocks(html);
      if (parsed.length > 0) {
        this.blocks = parsed;
        return true;
      }
    }
    return this.title !== '';
  }

  private async pickArticleCommentPics(): Promise<void> {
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

  private submitComment(): void {
    const txt: string = this.commentDraft.trim();
    if ((txt === '' && this.commentPics.length === 0) || this.commentOid === '') {
      return;
    }
    if (!BiliHttp.hasLoginCookie()) {
      Toast.info('请先登录 B 站账号后再评论');
      return;
    }
    if (this.commentUploading) {
      Toast.info('图片正在上传，请稍候...');
      return;
    }
    const pics: UploadedDynPic[] = this.commentPics.slice();
    const atMap: Record<string, number> = buildMentionAtNameToMidPayload(txt, this.commentSelectedMentions);
    Haptics.confirm();
    void BiliVideoApi.postComment(
      this.commentOid, this.commentType, txt, '', '', pics, Object.keys(atMap).length > 0 ? atMap : undefined
    ).then((ok: boolean) => {
      if (this.pageDisposed) {
        return;
      }
      if (ok) {
        this.commentInputCtrl.stopEditing();
        this.commentDraft = '';
        this.commentPics = [];
        this.emoteOpen = false;
        this.commentComposeOpen = false;
        this.commentMentionQuery = null;
        this.commentMentionDismissedStart = -1;
        this.commentMentionNames = [];
        this.commentSelectedMentions = {};
        Haptics.success();
        Toast.ok(pics.length > 0 ? '带图评论已发表' : '评论已发表');
        this.commentSortMode = 2;
        void this.loadArticleComments(2);
      } else {
        Toast.err(BiliVideoApi.lastCommentError !== '' ? BiliVideoApi.lastCommentError : '发表评论失败');
      }
    });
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
      Toast.info('请先登录 B 站账号后再点赞');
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

  private hasArticleUpReplied(c: CommentItem): boolean {
    return hasOwnerReplied(c, this.authorMid);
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

  private async pickArticleSubCommentPics(): Promise<void> {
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
      fallbackUpMid: this.authorMid,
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
      fallbackUpMid: this.authorMid,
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
      fallbackUpMid: this.authorMid,
      getActiveRootRpid: (): string => this.subTarget !== null ? this.subTarget.rpid : '',
      getCurrentList: (): CommentItem[] => this.subReplies,
      onStart: () => {
        this.subLoadingMore = true;
      },
      onMerged: (nextList: CommentItem[], _newlyFetched: CommentItem[], hasMore: boolean) => {
        this.subReplies = nextList;
        this.subHasMore = hasMore;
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
      fallbackUpMid: this.authorMid,
      getActiveRootRpid: (): string => this.subTarget !== null ? this.subTarget.rpid : '',
      getCurrentList: (): CommentItem[] => this.subReplies,
      onStart: () => {
        this.subLoadingPrev = true;
      },
      onPrepended: (nextList: CommentItem[], _newlyFetched: CommentItem[], addedCount: number, hasPrev: boolean) => {
        this.subReplies = nextList;
        this.subHasPrev = hasPrev;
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

  private isMainMentionPickerVisible(): boolean {
    return this.commentMentionQuery !== null &&
      this.commentMentionQuery.replaceStart !== this.commentMentionDismissedStart;
  }

  private isSubMentionPickerVisible(): boolean {
    return this.subMentionQuery !== null &&
      this.subMentionQuery.replaceStart !== this.subMentionDismissedStart;
  }

  private localMainMentionCandidates(): CommentMentionUser[] {
    return buildLocalMentionCandidates(this.authorMid, this.authorName, this.authorFace, this.comments, undefined, 12);
  }

  private localSubMentionCandidates(): CommentMentionUser[] {
    const extra: CommentItem[] = [];
    if (this.subTarget !== null) {
      extra.push(this.subTarget);
    }
    if (this.subReplyTarget !== null) {
      extra.push(this.subReplyTarget);
    }
    return buildLocalMentionCandidates(this.authorMid, this.authorName, this.authorFace, this.subReplies, extra, 12);
  }

  private handleMainMentionButtonTap(): void {
    Haptics.tick();
    if (this.isMainMentionPickerVisible()) {
      this.commentMentionDismissedStart = this.commentMentionQuery !== null ? this.commentMentionQuery.replaceStart : -1;
      return;
    }
    if (this.emoteOpen) {
      this.emoteOpen = false;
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
      const rawPosted: CommentItem | null = BiliVideoApi.lastPostedComment;
      const postedIsUp: boolean = isPostedCommentByOwner(rawPosted, this.authorMid);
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
        fallbackUpMid: this.authorMid,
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
            }
          }
        }
      });
    }, Object.keys(atMap).length > 0 ? atMap : undefined);
  }

  private confirmDeleteMainComment(c: CommentItem): void {
    if (!BiliVideoApi.canDeleteComment(c, this.authorMid)) {
      return;
    }
    Haptics.tap();
    AppCtx.confirm('删除评论', '确定要删除这条评论吗？删除后无法恢复。', '删除', () => {
      this.threadCtrl.deleteComment(c, this.commentOid, this.commentType, () => {
        this.comments = removeCommentByRpid(this.comments, c.rpid);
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
    if (!BiliVideoApi.canDeleteComment(c, this.authorMid)) {
      return;
    }
    Haptics.tap();
    AppCtx.confirm('删除回复', '确定要删除这条回复吗？删除后无法恢复。', '删除', () => {
      const root: CommentItem | null = this.subTarget;
      const fallbackOid: string = root !== null ? root.oid : this.commentOid;
      const fallbackType: number = root !== null && root.type > 0 ? root.type : this.commentType;
      this.threadCtrl.deleteComment(c, fallbackOid, fallbackType, () => {
        this.subReplies = removeCommentByRpid(this.subReplies, c.rpid);
        if (root !== null) {
          if (this.subTarget !== null && this.subTarget.rpid === root.rpid) {
            this.subTarget = cloneCommentWithReplyDelta(this.subTarget, -1, c.rpid);
          }
          this.comments = adjustCommentReplyCountInList(this.comments, root.rpid, -1, c.rpid);
        }
        if (this.subReplyTarget !== null && this.subReplyTarget.rpid === c.rpid) {
          this.subReplyTarget = null;
        }
      });
    }, true);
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

  private openArticleImageGallery(targetBlockIdx: number): void {
    const urls: string[] = [];
    const nodeIds: string[] = [];
    let mappedIdx: number = 0;
    for (let i = 0; i < this.blocks.length; i++) {
      const b: ArticleBlock = this.blocks[i];
      if (b.kind === 'image' && b.imageUrl !== '') {
        if (i === targetBlockIdx) {
          mappedIdx = urls.length;
        }
        urls.push(b.imageUrl);
        nodeIds.push('hl_art_img_' + this.param.id + '_' + i);
      }
    }
    if (urls.length === 0) {
      return;
    }
    if (urls.length === 1) {
      HeroTransition.openBigImage(this.getUIContext(), urls[0], nodeIds[0], Tokens.rMd);
      return;
    }
    HeroTransition.openBigImageGallery(this.getUIContext(), urls, mappedIdx, nodeIds, Tokens.rMd);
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

  @Builder
  subReplyDrawer() {
    Column({ space: 0 }) {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Text(this.subTarget !== null ? ('回复 @' + PrefsStore.formatUpName(this.subTarget.mid, this.subTarget.uname)) : '全部回复')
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
          .id('article_sub_header_root_like_btn')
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
          idPrefix: 'article',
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
                isUpOwner: this.subTarget.isUpOwner || (this.authorMid > 0 && this.subTarget.mid > 0 && this.subTarget.mid === this.authorMid),
                isHighlighted: this.highlightSubRpid !== '' && this.highlightSubRpid === this.subTarget.rpid,
                horizontalPad: 16,
                thumbSize: 72,
                keyPrefix: 'asubr_',
                onOpenUpSpace: (rc: CommentItem) => {
                  this.openCommentAuthorSpace(rc, true);
                },
                onOpenLink: (link: CommentJumpLink) => {
                  this.openCommentLink(link, true);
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
                idPrefix: 'article',
                onLoadPrev: () => {
                  this.loadPrevSubReplies();
                }
              })
            }
          }
          ForEach(this.subReplies, (c: CommentItem, sIdx: number) => {
            ListItem() {
              Row({ space: this.subCommentBox().rowGap }) {
                VerifiedAvatarView({
                  srcUrl: c.avatar,
                  avatarSize: this.subCommentBox().avatarSize,
                  officialVerify: c.officialVerify ?? -1,
                  onTap: () => {
                    this.openCommentAuthorSpace(c, true);
                  }
                })
                  .id('article_sub_avatar_' + c.rpid)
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
                  if (isChargedComment(c)) {
                    ChargedCommentBadge({
                      label: resolveChargedCommentBadgeText(c, false),
                      toastHint: resolveChargedCommentToastText(c),
                      badgeId: 'article_sub_charged_badge_' + c.rpid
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
                    expanded: this.isCommentExpanded('asub_' + c.rpid),
                    sceneKey: 'article_sub',
                    toggleId: 'article_sub_comment_fold_btn_' + c.rpid,
                    compactToggle: this.isSubCompactViewport(),
                    copyTapGuard: this.subCopyTapGuard,
                    onToggleExpanded: () => {
                      this.toggleCommentExpanded('asub_' + c.rpid);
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
                      keyPrefix: 'asub_' + c.rpid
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
                      BiliVideoApi.canDeleteComment(c, this.authorMid)) {
                      Blank()
                    }

                    if (c.mid > 0 && c.mid !== BiliHttp.cookieMid()) {
                      Stack({ alignContent: Alignment.Center }) {
                        SymbolGlyph($r('sys.symbol.nosign'))
                          .fontSize(13.5)
                          .fontColor([this.pal.dim2])
                      }
                      .id('article_sub_comment_block_btn_' + c.rpid)
                      .accessibilityText('拉黑该用户')
                      .constraintSize({ minWidth: 30, minHeight: this.subCommentSpacing().secondaryActionMinHeight })
                      .padding({ top: this.subCommentSpacing().secondaryActionPadV, bottom: this.subCommentSpacing().secondaryActionPadV, left: 6, right: 6 })
                      .borderRadius(Tokens.rSm)
                      .flexShrink(0)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        Haptics.tap();
                        this.blockArticleAiCommentUser(c, true);
                      })
                    }

                    if (BiliVideoApi.canDeleteComment(c, this.authorMid)) {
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
          }, (c: CommentItem) => c.rpid + '_' + (c.isLiked ? '1' : '0') + '_' + c.likeCount + buildChargedCommentStateSig(c) + '_' + (this.isCommentExpanded('asub_' + c.rpid) ? 'e' : 'c') + '_' + (this.highlightSubRpid === c.rpid ? 'hl' : '') + '_' + this.aiCommentFilterMode + '_' + (AiCommentGuard.shouldShowAiTag(c, this.aiCommentFilterMode, this.aiCommentThreshold) ? ('at' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0)) : 'an'))

          if (this.subReplies.length > 0) {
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
          } else {
            ListItem() {
              Column()
                .width('100%')
                .height(resolveSubReplyListBottomPadVp(this.subReplyInputMode, this.isSubCompactViewport(), this.bottomInset))
            }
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
            btnId: 'article_sub_reply_fab_btn',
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
              scrimId: 'article_sub_reply_scrim',
              onDismiss: () => {
                this.collapseSubComposer();
              }
            })
            this.articleSubReplyComposerBody(true)
          }
          .width('100%')
          .height('100%')
        }
      }
      .layoutWeight(1)
      .width('100%')

      if (shouldShowSubReplyInlineBar(this.subReplyInputMode)) {
        this.articleSubReplyComposerBody(false)
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  private articleSubReplyComposerBody(popup: boolean) {
    Column({ space: 6 }) {
      if (popup) {
        SubReplyPopupBarHeader({
          hasReplyTarget: this.subReplyTarget !== null,
          replyTargetName: this.subReplyTarget !== null
            ? PrefsStore.formatUpName(this.subReplyTarget.mid, this.subReplyTarget.uname)
            : '',
          rootName: this.subTarget !== null
            ? PrefsStore.formatUpName(this.subTarget.mid, this.subTarget.uname)
            : '',
          closeBtnId: 'article_sub_composer_close_btn',
          onClearReplyTarget: () => {
            this.subReplyTarget = null;
          },
          onCollapse: () => {
            this.collapseSubComposer();
          }
        })
      } else if (this.subReplyTarget !== null) {
        Row({ space: 8 }) {
          Text('正在回复 @' + PrefsStore.formatUpName(this.subReplyTarget.mid, this.subReplyTarget.uname))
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
          void this.pickArticleSubCommentPics();
        }
      })
      if (this.isSubMentionPickerVisible()) {
        CommentMentionPickerBar({
          query: this.subMentionQuery !== null ? this.subMentionQuery.query : '',
          localCandidates: this.localSubMentionCandidates(),
          idPrefix: 'article_sub_mention',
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
        .id('article_sub_emote_btn')
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.subComposeFieldBg())
        .border(this.composeFieldBorder())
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
        .id('article_sub_mention_btn')
        .accessibilityText('提及用户')
        .width(34)
        .height(34)
        .borderRadius(17)
        .backgroundColor(this.isSubMentionPickerVisible()
          ? resolveCommentMentionSoftColor(this.themeDark, this.pal.accentSoft)
          : this.subComposeFieldBg())
        .border(this.isSubMentionPickerVisible() ? { width: 0, color: Color.Transparent } : this.composeFieldBorder())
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
        .backgroundColor(this.subReplyPics.length > 0 ? this.pal.accentSoft : this.subComposeFieldBg())
        .border(this.subReplyPics.length > 0 ? { width: 0, color: Color.Transparent } : this.composeFieldBorder())
        .onClick(() => {
          Haptics.tap();
          void this.pickArticleSubCommentPics();
        })

        EmoteRichInput({
          text: this.subReplyDraft,
          placeholder: this.subReplyTarget !== null
            ? ('回复 @' + PrefsStore.formatUpName(this.subReplyTarget.mid, this.subReplyTarget.uname) + '...')
            : (this.subTarget !== null ? ('回复 @' + PrefsStore.formatUpName(this.subTarget.mid, this.subTarget.uname) + '...') : '发表友善回复...'),
          inputId: 'article_sub_input',
          minHeightVal: 36,
          maxHeightVal: 108,
          fontSizeVal: Tokens.fsBody,
          bgColorVal: this.subComposeFieldBg(),
          borderOpts: this.composeFieldBorder(),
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
          fontSizeVal: Tokens.fsCaption,
          onSend: () => {
            this.submitSubReplyNow();
          }
        })
          .id('article_sub_send_btn')
      }
      .width('100%')
      .alignItems(VerticalAlign.Bottom)
    }
    .width('100%')
    .padding({
      left: 16,
      right: 16,
      top: popup ? 12 : 8,
      bottom: this.bottomInset + 14
    })
    .borderRadius(popup ? {
      topLeft: this.subCommentBox().popupComposerTopRadius,
      topRight: this.subCommentBox().popupComposerTopRadius,
      bottomLeft: 0,
      bottomRight: 0
    } : 0)
    .backgroundColor(popup
      ? subReplyPopupCardBg(this.isCommentGlassOn(), this.materialQuality, this.pal)
      : (!this.isCommentGlassOn() ? this.pal.bg : Color.Transparent))
    .backgroundEffect(popup ? subReplyPopupCardEffect(this.isCommentGlassOn(), this.themeDark, this.materialQuality, this.glassStrength) : undefined)
    .border(popup ? subReplyPopupCardBorder(this.isCommentGlassOn(), this.themeDark, this.materialQuality, this.pal) : { width: { top: 0.5 }, color: this.pal.lineSoft })
    .shadow(popup ? subReplyPopupCardShadow(this.themeDark) : undefined)
    .clip(popup)
    .onClick(() => {
    })
  }

  @Builder
  pageTopBar() {
    SubPageHeader({
      title: '专栏',
      subtitle: '',
      onBack: () => { this.stack.pop(); }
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
      Column() {
        if (this.loading) {
          Column({ space: 10 }) {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))
            LoadingProgress().width(32).height(32).color(this.pal.accent)
            Text('正在排版专栏正文...').fontSize(Tokens.fsCaption).fontColor(this.pal.dim2)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else if (this.errorMsg !== '' && this.blocks.length === 0) {
          Column() {
            Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))
            EmptyStateView({
              symbol: $r('sys.symbol.doc_plaintext'),
              title: this.errorMsg,
              actionLabel: '重新加载',
              onAction: () => { void this.loadArticle(); }
            })
          }
          .layoutWeight(1)
          .width('100%')
        } else {
          Stack({ alignContent: Alignment.Top }) {
            Column() {
            List({ space: 0, scroller: this.pageScroller }) {
              ListItem() {
                Column({ space: 14 }) {
                  Blank().height(FloatingBarSpec.contentTopPad(this.topInset, false))
                  if (this.title !== '') {
                    Text(this.title)
                      .id('article_detail_title_text')
                      .fontSize(21)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.pal.fg)
                      .lineHeight(30)
                      .width('100%')
                      .parallelGesture(
                        LongPressGesture({ repeat: false, duration: INTRO_TITLE_LONG_PRESS_DURATION_MS })
                          .onAction(() => {
                            if (!shouldEnableIntroTitleCopy(this.title)) {
                              return;
                            }
                            const cleanTitle: string = resolveIntroTitleCopyText(this.title);
                            if (cleanTitle !== '' && Format.copyText(cleanTitle)) {
                              Haptics.success();
                              Toast.ok(resolveArticleTitleCopyToast());
                            }
                          })
                      )
                  }

                  // 作者信息条
                  if (this.authorName !== '') {
                    Row({ space: 10 }) {
                      if (this.authorFace !== '') {
                        VerifiedAvatarView({
                          srcUrl: this.authorFace,
                          avatarSize: 36,
                          officialVerify: this.authorOfficialVerify
                        })
                      }
                      Column({ space: 2 }) {
                        Text(PrefsStore.formatUpName(this.authorMid, this.authorName))
                          .fontSize(Tokens.fsBody)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(this.pal.fg)
                        if (this.pubTimeText !== '' || this.likeCount > 0) {
                          Text(this.pubTimeText + (this.likeCount > 0 ? (' · ' + Format.count(this.likeCount) + ' 赞') : ''))
                            .fontSize(11.5)
                            .fontColor(this.pal.dim2)
                        }
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      if (this.authorMid > 0) {
                        Text('看主页')
                          .fontSize(Tokens.fsCaption)
                          .fontColor(this.pal.accent)
                          .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor(this.pal.accentSoft)
                          .onClick(() => {
                            Haptics.tap();
                            const up: UpSpaceRouteParam = { mid: this.authorMid, name: this.authorName, face: this.authorFace };
                            this.stack.pushPathByName('up_space', up);
                          })
                      }
                    }
                    .width('100%')
                    .padding(this.detailBodyBox().showCardChrome ? 10 : { left: 0, right: 0, top: 6, bottom: 10 })
                    .borderRadius(this.detailBodyBox().bodyRadius)
                    .backgroundColor(this.detailBodyBox().showCardChrome ? Mat.cardBg(this.hdsOn, this.pal) : Color.Transparent)
                    .border(this.detailBodyBox().showCardChrome
                      ? Mat.cardBorder(this.hdsOn, this.pal)
                      : { width: { bottom: 0.5 }, color: this.pal.lineSoft })
                  }

                  if (this.shouldShowArticleNotice()) {
                    AiContentNoticeBanner({
                      message: this.contentNotice,
                      link: this.contentNoticeLink,
                      isAigc: this.isAigc,
                      onOpenLink: (url: string) => {
                        void BiliLinkNavigator.open({
                          stack: this.stack,
                          rawUrl: url,
                          titleHint: '内容说明'
                        });
                      }
                    })
                  }

                  if (this.cover !== '' && this.blocks.length === 0) {
                    Image(this.cover)
                      .id('hl_art_cover_' + this.param.id)
                      .width('100%')
                      .borderRadius(this.detailBodyBox().continuous ? this.detailBodyBox().mediaRadius : Tokens.rCard)
                      .objectFit(ImageFit.Cover)
                      .autoResize(true)
                      .syncLoad(false)
                      .onClick(() => {
                        Haptics.tap();
                        HeroTransition.openBigImage(
                          this.getUIContext(),
                          this.cover,
                          'hl_art_cover_' + this.param.id,
                          this.detailBodyBox().continuous ? this.detailBodyBox().mediaRadius : Tokens.rCard
                        );
                      })
                  }
                }
                .width('100%')
                .padding({
                  left: resolvePagePad(this.winWidthVp),
                  right: resolvePagePad(this.winWidthVp),
                  top: 6,
                  bottom: 14
                })
              }
              .width('100%')
              .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})

              // 正文块原生虚拟化渲染（LazyForEach + @Reusable：纯文本直走原生 Text，仅含表情/链接/内联查看图片段落按需挂载 RichEmoteText，插图首帧锁宽高比 + 异步降采样）
              if (this.blocks.length > 0) {
                LazyForEach(this.blockSource, (row: ArticleBlockRow) => {
                  ListItem() {
                    Column() {
                      if (row.block.kind === 'image' && row.block.imageUrl !== '' && row.aspectRatio > 0) {
                        ArticleDetailImageBlockCard({
                          imageUrl: row.block.imageUrl,
                          imageNodeId: 'hl_art_img_' + this.param.id + '_' + row.index,
                          blockIndex: row.index,
                          aspectRatioVal: row.aspectRatio,
                          onOpenGallery: this.handleOpenArticleGallery
                        })
                          .reuseId('art_blk_img_r')
                      } else if (row.block.kind === 'image' && row.block.imageUrl !== '') {
                        ArticleDetailImageBlockCard({
                          imageUrl: row.block.imageUrl,
                          imageNodeId: 'hl_art_img_' + this.param.id + '_' + row.index,
                          blockIndex: row.index,
                          aspectRatioVal: 0,
                          onOpenGallery: this.handleOpenArticleGallery
                        })
                          .reuseId('art_blk_img_a')
                      } else if (row.block.kind === 'heading') {
                        ArticleDetailHeadingBlockCard({ text: row.block.text })
                          .reuseId('art_blk_head')
                      } else if (row.needsRichText) {
                        ArticleDetailRichBlockCard({
                          text: row.block.text,
                          jumpLinks: row.block.jumpLinks ?? EMPTY_JUMP_LINKS,
                          onOpenLink: this.handleOpenMainCommentLink
                        })
                          .reuseId('art_blk_rich')
                      } else {
                        ArticleDetailTextBlockCard({ text: row.block.text })
                          .reuseId('art_blk_text')
                      }
                    }
                    .width('100%')
                    .padding({
                      left: resolvePagePad(this.winWidthVp),
                      right: resolvePagePad(this.winWidthVp),
                      bottom: 14
                    })
                  }
                  .width('100%')
                  .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
                }, (row: ArticleBlockRow) => row.key)
              }

              // 评论区抬头与排序栏
              if (this.commentOid !== '') {
                ListItem() {
                  Column() {
                    Row({ space: 8 }) {
                      Row({ space: 6 }) {
                        Text(this.commentsLoading && this.resolvedArticleCommentDisplayCount() === 0
                          ? '评论'
                          : ('评论 ' + Format.count(this.resolvedArticleCommentDisplayCount())))
                          .fontSize(Tokens.fsSub)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(this.pal.fg)
                          .maxLines(1)
                        if (this.commentsLoading && this.comments.length > 0) {
                          LoadingProgress()
                            .width(14)
                            .height(14)
                            .color(this.pal.accent)
                        }
                      }
                      .alignItems(VerticalAlign.Center)
                      Blank()
                      Row({ space: 6 }) {
                        Text('按热度')
                          .fontSize(11.5)
                          .fontWeight(this.commentSortMode === 3 ? FontWeight.Bold : FontWeight.Normal)
                          .fontColor(this.commentSortMode === 3
                            ? this.pal.accent
                            : this.pal.dim2)
                          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                          .borderRadius(resolveCommentChipRadius(this.playerInfoBoxStyle))
                          .backgroundColor(this.commentSortMode === 3
                            ? this.pal.accentSoft
                            : this.pal.surface2)
                          .onClick(() => { this.switchCommentSort(3); })
                        Text('按时间')
                          .fontSize(11.5)
                          .fontWeight(this.commentSortMode === 2 ? FontWeight.Bold : FontWeight.Normal)
                          .fontColor(this.commentSortMode === 2
                            ? this.pal.accent
                            : this.pal.dim2)
                          .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                          .borderRadius(resolveCommentChipRadius(this.playerInfoBoxStyle))
                          .backgroundColor(this.commentSortMode === 2
                            ? this.pal.accentSoft
                            : this.pal.surface2)
                          .onClick(() => { this.switchCommentSort(2); })
                      }
                      .flexShrink(0)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)
                    .padding({ top: 8 })

                    DafeiyuCommentBanner({
                      oid: this.commentOid,
                      commentType: this.commentType,
                      inSheet: false,
                      compact: isCompactWidth(this.winWidthVp) || isCompactHeight(this.winHeightVp) || isSquareOrWideScreen(this.winWidthVp, this.winHeightVp),
                      padTop: isCompactHeight(this.winHeightVp) || isSquareOrWideScreen(this.winWidthVp, this.winHeightVp) ? 6 : 10,
                      onBatchBlock: (mids: number[]) => { this.batchBlockArticleAiMids(mids); },
                      onOpenFullSettings: () => { this.stack.pushPathByName('settings_dafeiyu', null); }
                    })
                  }
                  .id('article_comment_section')
                  .width('100%')
                  .padding({
                    left: resolvePagePad(this.winWidthVp),
                    right: resolvePagePad(this.winWidthVp),
                    bottom: 10
                  })
                }
                .width('100%')
                .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})

                if (this.commentsLoading && this.comments.length === 0) {
                  ListItem() {
                    Column() {
                      LoadingProgress().width(28).height(28).color(this.pal.accent)
                    }
                    .width('100%')
                    .padding({
                      left: resolvePagePad(this.winWidthVp),
                      right: resolvePagePad(this.winWidthVp),
                      top: 32,
                      bottom: 32
                    })
                    .alignItems(HorizontalAlign.Center)
                  }
                  .width('100%')
                  .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
                } else if (this.comments.length === 0) {
                  ListItem() {
                    Column() {
                      MainCommentEmptyStateView({
                        commentClosed: this.commentClosed,
                        closedTitle: '该专栏已关闭评论区',
                        loadError: this.commentLoadError,
                        filteredOutCount: this.commentFilteredOutCount,
                        hasMore: this.commentHasMore,
                        loadingMore: this.commentLoadingMore,
                        padVertical: 36,
                        reloadBtnId: 'article_comments_reload_btn',
                        nextFilteredBtnId: 'article_comments_next_filtered_btn',
                        onReload: () => { void this.loadArticleComments(this.commentSortMode); },
                        onLoadNextFiltered: () => { void this.loadMoreArticleComments(true); }
                      })
                    }
                    .width('100%')
                    .padding({
                      left: resolvePagePad(this.winWidthVp),
                      right: resolvePagePad(this.winWidthVp)
                    })
                  }
                  .width('100%')
                  .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
                } else {
                  LazyForEach(this.commentSource, (row: ArticleCommentRow) => {
                    ListItem() {
                      Column() {
                        if (row.aiFolded) {
                          ArticleDetailCommentFoldRowCard({
                            row: row,
                            foldBarPadV: this.mainCommentBox().foldBarPadV,
                            showBottomDivider: this.mainCommentBox().showBottomDivider,
                            onUnfold: this.handleUnfoldAiComment,
                            onBlock: this.handleBlockAiFoldUser
                          })
                            .reuseId('art_cmt_fold')
                        } else {
                          ArticleDetailCommentRowCard({
                            row: row,
                            ownerMid: this.authorMid,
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
                            .reuseId('art_cmt_row')
                        }
                      }
                      .width('100%')
                      .padding({
                        left: resolvePagePad(this.winWidthVp),
                        right: resolvePagePad(this.winWidthVp),
                        bottom: this.mainCommentBox().listSpace
                      })
                      .opacity(this.commentsLoading ? 0.45 : 1)
                    }
                    .width('100%')
                    .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
                  }, (row: ArticleCommentRow) => row.key)
                }
              }

              ListItem() {
                Column({ space: 10 }) {
                  if (this.commentOid !== '' && this.comments.length > 0) {
                    MainCommentPaginationFooter({
                      footerKind: this.articleCommentFooterKind(),
                      retryBtnId: 'article_comments_retry_more_btn',
                      loadMoreBtnId: 'article_comments_load_more_btn',
                      onManualLoadMore: () => { void this.loadMoreArticleComments(true); }
                    })
                  }
                  Blank().height(resolveDetailCommentFooterBlankVp(
                    this.mainCommentInputMode,
                    this.commentOid !== '',
                    this.commentClosed,
                    this.bottomInset
                  ))
                }
                .width('100%')
                .padding({
                  left: resolvePagePad(this.winWidthVp),
                  right: resolvePagePad(this.winWidthVp)
                })
              }
              .width('100%')
              .constraintSize(resolveReadingMaxWidth(this.winWidthVp) > 0 ? { maxWidth: resolveReadingMaxWidth(this.winWidthVp) } : {})
            }
            .id('article_detail_list')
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
            .onScrollIndex((_start: number, end: number) => {
              if (shouldTriggerArticleListPreload(
                end,
                this.blocks.length,
                this.comments.length,
                this.commentsLoading,
                this.commentLoadingMore,
                this.commentHasMore,
                this.commentClosed
              )) {
                void this.loadMoreArticleComments(false);
              }
            })
            .onReachEnd(() => {
              this.checkArticleCommentsReachEnd();
            })

            if (shouldShowDetailCommentBottomBar(this.mainCommentInputMode, this.commentOid !== '', this.commentClosed)) {
              CommentBottomTriggerBar({
                barId: 'article_comment_bottom_bar_btn',
                emoteBtnId: 'article_comment_bottom_emote_btn',
                picBtnId: 'article_comment_bottom_pic_btn',
                draftText: this.commentDraft,
                picCount: this.commentPics.length,
                bottomInset: this.bottomInset,
                compact: isCompactHeight(this.winHeightVp),
                maxContentWidth: resolveReadingMaxWidth(this.winWidthVp),
                onOpenCompose: () => {
                  this.emoteOpen = false;
                  this.commentComposeOpen = true;
                },
                onOpenEmote: () => {
                  this.emoteOpen = true;
                  this.commentComposeOpen = true;
                },
                onOpenPic: () => {
                  this.emoteOpen = false;
                  this.commentComposeOpen = true;
                  void this.pickArticleCommentPics();
                }
              })
            }
            }
            .width('100%')
            .height('100%')

          // 统一对齐动态详情页：悬浮液态玻璃圆形发评论键（横向 Tabs BarPosition.End 激活 API 26 原生 ImmersiveMaterial，随智感握姿左右切换）
          if (shouldShowDetailCommentFab(this.mainCommentInputMode, this.commentOid !== '', this.commentClosed)) {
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
              .id('article_cmt_fab_btn_left')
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
              .id('article_cmt_fab_btn')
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
          }
          .layoutWeight(1)
          .width('100%')
        }
        Row().width(0).height(0)
          .bindSheet($$this.subSheetOpen, this.subReplyDrawer(), this.subReplySheetOpts())
        Row().width(0).height(0)
          .bindSheet($$this.commentComposeOpen, this.commentComposeDrawer(), this.buildSheetOpts(SheetSize.FIT_CONTENT, () => {
            this.commentComposeOpen = false;
            this.emoteOpen = false;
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
          if (this.emoteOpen) {
            this.emoteOpen = false;
            return true;
          }
          this.commentComposeOpen = false;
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
