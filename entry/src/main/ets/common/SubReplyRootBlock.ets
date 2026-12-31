import { AiCommentGuard } from '../core/filter/AiCommentGuard';
import {
  isChargedComment,
  resolveChargedCommentBadgeText,
  resolveChargedCommentToastText
} from '../core/comment/ChargedCommentRules';
import {
  resolveSubReplyRootSpacing,
  SubReplyRootSpacingMetrics
} from '../core/comment/CommentSpacingPolicy';
import {
  COMMENT_LONG_PRESS_DURATION_MS,
  resolveCommentCopyToastText,
  shouldEnableCommentTextSelection,
  shouldEnableWholeCommentLongPress
} from '../core/comment/CommentCopyPolicy';
import { PrefsStore } from '../core/storage/PrefsStore';
import {
  isContinuousPlayerInfoBox,
  resolveSubReplyHeaderPadH
} from '../feature/player/PlayerInfoBoxStylePolicy';
import { GLASS_COMMENT_ON_DEFAULT, resolveRegionGlassActive } from './GlassRegionPolicy';
import { Mat } from './Mat';
import { StorageKeys } from './StorageKeys';
import { AiCommentTagBadge } from './AiContentLabel';
import { CachedAvatarImage } from './CachedAvatarImage';
import { ChargedCommentBadge } from './ChargedCommentBadge';
import { CommentImageStrip } from './CommentPicHelper';
import { Format } from './Format';
import { Haptics } from './Haptics';
import { CommentTimestampBar, RichEmoteText } from './RichEmoteText';
import { currentThemePalette } from './ThemeAppearance';
import { Toast } from './Toast';
import { ThemePalette, Tokens } from './Tokens';
import { CommentItem, CommentJumpLink } from './Types';

const DEFAULT_EMPTY_ROOT: CommentItem = {
  rpid: '',
  oid: '',
  type: 1,
  mid: 0,
  uname: '',
  avatar: '',
  level: 0,
  content: '',
  likeCount: 0,
  replyCount: 0,
  isLiked: false,
  ctime: 0,
  location: '',
  isTop: false,
  isUpOwner: false,
  subReplies: []
};

/**
 * 评论楼中楼「楼主原评论 + 视觉隔断槽 + 相关回复区标题」统一组件：
 * 清晰区分楼主原评论与下方楼中楼回复列表，适配浅色、深色、纯黑与 HDS 玻璃态半模态。
 */
@Component
export struct SubReplyRootBlock {
  @Prop root: CommentItem = DEFAULT_EMPTY_ROOT;
  @Prop replyCount: number = 0;
  @Prop isUpOwner: boolean = false;
  @Prop isHighlighted: boolean = false;
  @Prop horizontalPad: number = 16;
  @Prop thumbSize: number = 72;
  @Prop keyPrefix: string = 'subr_';
  @Prop forceGlass: boolean = false;
  @Prop overridePadH: number = 0;
  @Prop glassCardRadius: number = 0;
  @Prop canDelete: boolean = false;
  @Prop showDislike: boolean = false;
  @Prop enableTimestamps: boolean = false;
  @Prop maxTimestampSec: number = 0;
  @Prop externalActiveSec: number = -1;

  onOpenUpSpace?: (c: CommentItem) => void;
  onOpenLink?: (link: CommentJumpLink) => void;
  onJumpTimestamp?: (sec: number, label?: string) => void;
  onDelete?: (c: CommentItem) => void;
  onToggleLike?: (c: CommentItem) => void;
  onToggleDislike?: (c: CommentItem) => void;
  onReplyRoot?: (c: CommentItem) => void;

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink(StorageKeys.HDS_ON) hdsOn: boolean = true;
  @StorageLink(StorageKeys.MATERIAL_QUALITY) materialQuality: string = 'exquisite';
  @StorageLink(StorageKeys.GLASS_COMMENT_ON) glassCommentOn: boolean = GLASS_COMMENT_ON_DEFAULT;
  @StorageLink('aiCommentFilterMode') aiCommentFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  @StorageLink('aiCommentThreshold') aiCommentThreshold: number = PrefsStore.settings().aiCommentThreshold;
  @StorageLink(StorageKeys.COMMENT_CARD_SPACING) commentCardSpacing: string = PrefsStore.settings().commentCardSpacing;
  @StorageLink(StorageKeys.COMMENT_COPY_MODE) commentCopyMode: string = PrefsStore.settings().commentCopyMode;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;

  private spacingMetrics(): SubReplyRootSpacingMetrics {
    return resolveSubReplyRootSpacing(this.commentCardSpacing, this.horizontalPad);
  }

  private resolvedPadH(): number {
    if (this.overridePadH > 0) {
      return this.overridePadH;
    }
    if (isContinuousPlayerInfoBox(this.playerInfoBoxStyle)) {
      return resolveSubReplyHeaderPadH(this.playerInfoBoxStyle, this.commentCardSpacing, this.horizontalPad);
    }
    return this.spacingMetrics().padH;
  }

  private accentColor(): string {
    return this.pal.accent;
  }

  private accentSoftColor(): string {
    return this.pal.accentSoft;
  }

  private isGlassSurface(): boolean {
    return this.forceGlass || resolveRegionGlassActive(this.hdsOn, this.materialQuality, this.glassCommentOn);
  }

  private usesGlassCard(): boolean {
    return this.glassCardRadius > 0 && this.isGlassSurface();
  }

  private dividerBandColor(): string {
    if (this.isGlassSurface()) {
      return this.pal.isDark ? '#42000000' : '#140F172A';
    }
    return this.pal.isDark ? this.pal.bg : this.pal.bgEl;
  }

  private dividerHairlineColor(): string {
    if (this.isGlassSurface()) {
      return this.pal.isDark ? '#24FFFFFF' : '#1A0F172A';
    }
    return this.pal.line;
  }

  private sectionSoftLineColor(): string {
    if (this.isGlassSurface()) {
      return this.pal.isDark ? '#1FFFFFFF' : '#140F172A';
    }
    return this.pal.lineSoft;
  }

  build() {
    Column({ space: 0 }) {
      // 1. 楼主原评论区
      Row({ space: this.spacingMetrics().rowGap }) {
        if (this.root.avatar !== '') {
          CachedAvatarImage({
            srcUrl: this.root.avatar,
            avatarSize: this.spacingMetrics().avatarSize,
            officialVerify: this.root.officialVerify ?? -1,
            onTap: () => {
              if (this.root.mid > 0 && this.onOpenUpSpace !== undefined) {
                this.onOpenUpSpace(this.root);
              }
            }
          })
        } else {
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.person_fill'))
              .fontSize(16)
              .fontColor([this.pal.dim2])
          }
          .width(this.spacingMetrics().avatarSize)
          .height(this.spacingMetrics().avatarSize)
          .borderRadius(this.spacingMetrics().avatarSize / 2)
          .backgroundColor(this.pal.surface2)
          .onClick(() => {
            if (this.root.mid > 0 && this.onOpenUpSpace !== undefined) {
              this.onOpenUpSpace(this.root);
            }
          })
        }

        Column({ space: this.spacingMetrics().contentGap }) {
          Row({ space: 6 }) {
            Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
              Text(PrefsStore.formatUpName(this.root.mid, this.root.uname))
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.pal.fg)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .flexShrink(1)
                .onClick(() => {
                  if (this.root.mid > 0 && this.onOpenUpSpace !== undefined) {
                    this.onOpenUpSpace(this.root);
                  }
                })
              Text('楼主')
                .fontSize(9.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.accentColor())
                .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                .borderRadius(4)
                .backgroundColor(this.accentSoftColor())
                .margin({ left: 5 })
                .flexShrink(0)
              if (this.isUpOwner) {
                Text('UP')
                  .fontSize(9.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                  .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                  .borderRadius(4)
                  .backgroundColor(this.accentColor())
                  .margin({ left: 5 })
                  .flexShrink(0)
              }
              if (this.root.level > 0) {
                Text('LV' + this.root.level)
                  .fontSize(9)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                  .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                  .borderRadius(4)
                  .backgroundColor(this.pal.levelBg)
                  .margin({ left: 5 })
                  .flexShrink(0)
              }
              if (this.isHighlighted) {
                Text('定位评论')
                  .fontSize(9.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.accentColor())
                  .padding({ left: 5, right: 5, top: 1.5, bottom: 1.5 })
                  .borderRadius(4)
                  .backgroundColor(this.accentSoftColor())
                  .margin({ left: 5 })
                  .flexShrink(0)
              }
              if (AiCommentGuard.shouldShowAiTag(this.root, this.aiCommentFilterMode, this.aiCommentThreshold)) {
                AiCommentTagBadge({
                  reason: this.root.aiBotReason ?? '',
                  score: this.root.aiBotScore ?? 0,
                  isRuleHit: this.root.aiBotRuleHit === true
                })
              }
            }
            .layoutWeight(1)

            if (this.root.ctime > 0 || this.root.location !== '') {
              Text((this.root.ctime > 0 ? Format.relativeTime(this.root.ctime) : '') +
                (this.root.ctime > 0 && this.root.location !== '' ? ' · ' : '') +
                (this.root.location !== '' ? this.root.location.replace('IP属地：', '') : ''))
                .fontSize(10.5)
                .fontColor(this.pal.dim2)
                .maxLines(1)
                .flexShrink(0)
            }
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)

          if (isChargedComment(this.root)) {
            ChargedCommentBadge({
              label: resolveChargedCommentBadgeText(this.root, false),
              toastHint: resolveChargedCommentToastText(this.root),
              forceGlass: this.isGlassSurface(),
              badgeId: this.keyPrefix + 'charged_badge_' + this.root.rpid
            })
          }

          RichEmoteText({
            content: this.root.content,
            fontSizeVal: Tokens.fsBody,
            fontColorVal: this.pal.fg,
            lineHeightVal: 20,
            maxLinesVal: 0,
            enableLinks: true,
            jumpLinks: this.root.jumpLinks ?? [],
            enableTimestamps: this.enableTimestamps,
            maxTimestampSec: this.maxTimestampSec,
            copyable: shouldEnableCommentTextSelection(this.commentCopyMode),
            onLinkClick: this.onOpenLink,
            onTimestampClick: this.onJumpTimestamp !== undefined ? (sec: number, label: string) => {
              if (this.onJumpTimestamp !== undefined) {
                this.onJumpTimestamp(sec, label);
              }
            } : undefined
          })

          if (this.enableTimestamps && this.onJumpTimestamp !== undefined && Format.extractTimestampSec(this.root.content, this.maxTimestampSec) >= 0) {
            CommentTimestampBar({
              content: this.root.content,
              maxDurationSec: this.maxTimestampSec,
              compact: true,
              externalActiveSec: this.externalActiveSec,
              onJump: (sec: number, label: string) => {
                if (this.onJumpTimestamp !== undefined) {
                  this.onJumpTimestamp(sec, label);
                }
              }
            })
          }

          if (this.root.images !== undefined && this.root.images.length > 0) {
            CommentImageStrip({
              images: this.root.images,
              thumbSize: this.thumbSize,
              keyPrefix: this.keyPrefix + this.root.rpid
            })
          }

          if (this.onToggleLike !== undefined || this.onReplyRoot !== undefined || this.root.likeCount > 0 || this.root.upLiked === true || this.canDelete) {
            Row({ space: 4 }) {
              if (this.showDislike && this.onToggleDislike !== undefined && PrefsStore.settings().swapCommentLikeDislike) {
                Row() {
                  SymbolGlyph(this.root.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                    .fontSize(15.5)
                    .fontColor([this.root.isDisliked === true ? this.accentColor() : this.pal.dim2])
                }
                .id('sub_root_dislike_btn')
                .accessibilityText(this.root.isDisliked === true ? '取消点踩楼主评论' : '点踩楼主评论')
                .constraintSize({ minWidth: 42, minHeight: this.spacingMetrics().actionMinHeight })
                .padding({ left: 10, right: 10, top: this.spacingMetrics().actionPadV, bottom: this.spacingMetrics().actionPadV })
                .margin({ left: -8 })
                .borderRadius(Tokens.rSm)
                .justifyContent(FlexAlign.Center)
                .alignItems(VerticalAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                .onClick(() => {
                  if (this.onToggleDislike !== undefined) {
                    this.onToggleDislike(this.root);
                  }
                })
              }

              if (this.onToggleLike !== undefined) {
                Row({ space: 4 }) {
                  SymbolGlyph(this.root.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                    .fontSize(15.5)
                    .fontColor([this.root.isLiked ? this.accentColor() : this.pal.dim2])
                  Text(this.root.likeCount > 0 ? Format.count(this.root.likeCount) : '赞')
                    .fontSize(12)
                    .fontWeight(this.root.isLiked ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(this.root.isLiked ? this.accentColor() : this.pal.dim2)
                    .maxLines(1)
                }
                .id('sub_root_like_btn')
                .accessibilityText(this.root.isLiked ? '取消点赞楼主评论' : '点赞楼主评论')
                .constraintSize({ minWidth: 50, minHeight: this.spacingMetrics().actionMinHeight })
                .padding({ left: 8, right: 12, top: this.spacingMetrics().actionPadV, bottom: this.spacingMetrics().actionPadV })
                .margin({ left: (this.showDislike && this.onToggleDislike !== undefined && PrefsStore.settings().swapCommentLikeDislike) ? 0 : -8 })
                .borderRadius(Tokens.rSm)
                .alignItems(VerticalAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                .onClick(() => {
                  if (this.onToggleLike !== undefined) {
                    this.onToggleLike(this.root);
                  }
                })
              } else if (this.root.likeCount > 0) {
                Row({ space: 3 }) {
                  SymbolGlyph(this.root.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                    .fontSize(13)
                    .fontColor([this.root.isLiked ? this.accentColor() : this.pal.dim2])
                  Text(Format.count(this.root.likeCount))
                    .fontSize(11.5)
                    .fontColor(this.root.isLiked ? this.accentColor() : this.pal.dim2)
                }
                .alignItems(VerticalAlign.Center)
              }

              if (this.showDislike && this.onToggleDislike !== undefined && !PrefsStore.settings().swapCommentLikeDislike) {
                Row() {
                  SymbolGlyph(this.root.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                    .fontSize(15.5)
                    .fontColor([this.root.isDisliked === true ? this.accentColor() : this.pal.dim2])
                }
                .id('sub_root_dislike_btn')
                .accessibilityText(this.root.isDisliked === true ? '取消点踩楼主评论' : '点踩楼主评论')
                .constraintSize({ minWidth: 42, minHeight: this.spacingMetrics().actionMinHeight })
                .padding({ left: 10, right: 10, top: this.spacingMetrics().actionPadV, bottom: this.spacingMetrics().actionPadV })
                .borderRadius(Tokens.rSm)
                .justifyContent(FlexAlign.Center)
                .alignItems(VerticalAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                .onClick(() => {
                  if (this.onToggleDislike !== undefined) {
                    this.onToggleDislike(this.root);
                  }
                })
              }

              if (this.onReplyRoot !== undefined) {
                Row({ space: 4 }) {
                  SymbolGlyph($r('sys.symbol.message'))
                    .fontSize(14)
                    .fontColor([this.pal.dim2])
                  Text('回复')
                    .fontSize(12)
                    .fontColor(this.pal.dim2)
                }
                .id('sub_root_reply_btn')
                .accessibilityText('回复楼主评论')
                .constraintSize({ minWidth: 62, minHeight: this.spacingMetrics().actionMinHeight })
                .padding({ left: 10, right: 12, top: this.spacingMetrics().actionPadV, bottom: this.spacingMetrics().actionPadV })
                .borderRadius(Tokens.rSm)
                .justifyContent(FlexAlign.Center)
                .alignItems(VerticalAlign.Center)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                .onClick(() => {
                  Haptics.tap();
                  if (this.onReplyRoot !== undefined) {
                    this.onReplyRoot(this.root);
                  }
                })
              }

              if (this.root.upLiked === true) {
                Text('UP赞过')
                  .fontSize(10)
                  .fontColor(this.accentColor())
                  .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                  .borderRadius(4)
                  .backgroundColor(this.accentSoftColor())
                  .margin({ left: 4 })
                  .flexShrink(0)
              }

              if (this.canDelete && this.onDelete !== undefined) {
                Blank()
                Row({ space: 3 }) {
                  SymbolGlyph($r('sys.symbol.trash'))
                    .fontSize(13)
                    .fontColor([this.pal.dim2])
                  Text('删除')
                    .fontSize(11.5)
                    .fontColor(this.pal.dim2)
                }
                .id('sub_root_delete_btn')
                .constraintSize({ minHeight: this.spacingMetrics().deleteMinHeight })
                .padding({ left: 8, right: 6, top: this.spacingMetrics().deletePadV, bottom: this.spacingMetrics().deletePadV })
                .borderRadius(Tokens.rSm)
                .alignItems(VerticalAlign.Center)
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                .onClick(() => {
                  Haptics.tap();
                  if (this.onDelete !== undefined) {
                    this.onDelete(this.root);
                  }
                })
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .padding({
        left: this.resolvedPadH(),
        right: this.resolvedPadH(),
        top: this.spacingMetrics().rootPadTop,
        bottom: this.spacingMetrics().rootPadBottom
      })
      .backgroundColor(this.isHighlighted ? this.accentSoftColor() : Color.Transparent)
      .alignItems(VerticalAlign.Top)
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
            if (Format.copyText(this.root.content)) {
              Haptics.success();
              Toast.ok(resolveCommentCopyToastText('root'));
            }
          })
      )

      // 2. 楼主与楼中楼回复之间的明显隔断槽
      Row()
        .width('100%')
        .height(this.spacingMetrics().dividerHeight)
        .backgroundColor(this.dividerBandColor())
        .border({
          width: { top: 0.5, bottom: 0.5 },
          color: this.dividerHairlineColor()
        })

      // 3. 楼中楼回复列表分组标题栏
      Row({ space: 6 }) {
        Row()
          .width(3)
          .height(12)
          .borderRadius(1.5)
          .backgroundColor(this.accentColor())
        Text(this.replyCount > 0 ? ('相关回复共 ' + this.replyCount + ' 条') : '相关回复')
          .fontSize(12.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.pal.fg)
      }
      .width('100%')
      .padding({
        left: this.resolvedPadH(),
        right: this.resolvedPadH(),
        top: this.spacingMetrics().sectionPadTop,
        bottom: this.spacingMetrics().sectionPadBottom
      })
      .alignItems(VerticalAlign.Center)
      .border({
        width: { bottom: 0.5 },
        color: this.sectionSoftLineColor()
      })
    }
    .id(this.keyPrefix + 'root_block')
    .width('100%')
    .borderRadius(this.usesGlassCard() ? this.glassCardRadius : 0)
    .backgroundColor(this.usesGlassCard() ? Mat.cardBg(true, this.pal) : Color.Transparent)
    .border(this.usesGlassCard() ? Mat.cardBorder(true, this.pal) : { width: 0, color: Color.Transparent })
    .clip(this.usesGlassCard())
  }
}
