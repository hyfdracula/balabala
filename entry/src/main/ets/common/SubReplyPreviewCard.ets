import { ChargedCommentBadge } from './ChargedCommentBadge';
import { resolveCommentMentionColor } from './CommentMentionHelper';
import { RichEmoteText } from './RichEmoteText';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { AccentPreset, ThemePalette, Tokens } from './Tokens';
import { CommentItem, CommentJumpLink } from './Types';
import {
  isChargedComment,
  resolveChargedCommentBadgeText
} from '../core/comment/ChargedCommentRules';
import {
  formatSubReplyAiFoldText,
  formatSubReplyPreviewBody,
  isCommentByOwner,
  resolveSubReplyPreviewPlan,
  shouldFoldSubReplyPreview,
  shouldIgnoreSubReplyPreviewOpenAfterLinkTap,
  shouldTagSubReplyPreview,
  SubReplyPreviewPlan
} from '../core/comment/CommentThreadHelpers';
import {
  resolveSubReplyPreviewSpacing,
  SubReplyPreviewSpacingMetrics
} from '../core/comment/CommentSpacingPolicy';
import { PrefsStore } from '../core/storage/PrefsStore';
import {
  SubReplyPreviewBoxStyle,
  resolveSubReplyPreviewRadius,
  resolveSubReplyPreviewStyle
} from '../feature/player/PlayerInfoBoxStylePolicy';

/**
 * 外层评论列表统一楼中楼摘要预览卡片（复用于播放页、Story、动态详情、专栏详情四端）：
 * - 零额外网络请求，直接复用主评论响应附带的 `subReplies` 精选摘要；
 * - 响应全局 `commentSubPreviewCount`（0 关闭仅保留单行入口 / 2 条默认 / 3 条），新旧体验自由切换；
 * - 完整支持 UP 徽章、UP 本地备注昵称、B 站内联表情（外层普通链接保持防误触，蓝色 `@` 提及直达用户空间）、带图 `[图片]` 提示、
 *   大肥鱼 / AI 折叠与仅标标签模式，以及浅色 / 深色 / 纯黑 OLED / Story HDS 玻璃态自适应。
 */
@Component
export struct SubReplyPreviewCard {
  @Prop rootRpid: string = '';
  @Prop subReplies: CommentItem[] = [];
  @Prop replyCount: number = 0;
  @Prop upReplied: boolean = false;
  @Prop ownerMid: number = 0;
  @Prop idPrefix: string = 'comment';
  @Prop compact: boolean = false;
  @Prop forceGlass: boolean = false;
  @Prop glassDark: boolean = false;
  isUpCommentFn?: (c: CommentItem) => boolean;
  onOpenSubReplies: (targetSub?: CommentItem) => void = () => {};
  onLinkClick?: (link: CommentJumpLink) => void;

  private lastLinkTapAt: number = 0;
  private cachedPlanSubsRef: CommentItem[] | null = null;
  private cachedPlanSubsLen: number = -1;
  private cachedPlanReplyCount: number = -1;
  private cachedPlanLimit: number = -1;
  private cachedPlanUpReplied: boolean = false;
  private cachedPlanOwnerMid: number = -1;
  private cachedPlanRootRpid: string = '';
  private cachedPlanVal: SubReplyPreviewPlan | null = null;
  private cachedSpacingMode: string = '';
  private cachedSpacingCompact: boolean = false;
  private cachedSpacingVal: SubReplyPreviewSpacingMetrics | null = null;
  private cachedStyleBox: string = '';
  private cachedStyleGlass: boolean = false;
  private cachedStyleVal: SubReplyPreviewBoxStyle | null = null;

  @StorageLink(StorageKeys.COMMENT_SUB_PREVIEW_COUNT) previewLimit: number = PrefsStore.settings().commentSubPreviewCount;
  @StorageLink(StorageKeys.COMMENT_CARD_SPACING) commentCardSpacing: string = PrefsStore.settings().commentCardSpacing;
  @StorageLink(StorageKeys.PLAYER_INFO_BOX_STYLE) playerInfoBoxStyle: string = PrefsStore.settings().playerInfoBoxStyle;
  @StorageLink(StorageKeys.AI_COMMENT_FILTER_MODE) aiCommentFilterMode: string = PrefsStore.settings().aiCommentFilterMode;
  @StorageLink(StorageKeys.AI_COMMENT_THRESHOLD) aiCommentThreshold: number = PrefsStore.settings().aiCommentThreshold;
  @StorageLink(StorageKeys.UP_REMARK_REV) upRemarkRev: number = 0;
  @StorageLink(StorageKeys.THEME_DARK) themeDark: boolean = false;
  @StorageLink(StorageKeys.PURE_BLACK_DARK) pureBlackDark: boolean = false;
  @StorageLink(StorageKeys.ACCENT_REV) accentRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();

  private isSubUp(sr: CommentItem): boolean {
    if (this.isUpCommentFn !== undefined) {
      return this.isUpCommentFn(sr);
    }
    return isCommentByOwner(sr, this.ownerMid);
  }

  private resolvePlan(): SubReplyPreviewPlan {
    if (this.cachedPlanVal !== null &&
      this.cachedPlanSubsRef === this.subReplies &&
      this.cachedPlanSubsLen === this.subReplies.length &&
      this.cachedPlanReplyCount === this.replyCount &&
      this.cachedPlanLimit === this.previewLimit &&
      this.cachedPlanUpReplied === this.upReplied &&
      this.cachedPlanOwnerMid === this.ownerMid &&
      this.cachedPlanRootRpid === this.rootRpid) {
      return this.cachedPlanVal;
    }
    let anyUp: boolean = this.upReplied;
    if (!anyUp) {
      for (let i = 0; i < this.subReplies.length; i++) {
        if (this.isSubUp(this.subReplies[i])) {
          anyUp = true;
          break;
        }
      }
    }
    const plan: SubReplyPreviewPlan = resolveSubReplyPreviewPlan(
      this.subReplies,
      this.replyCount,
      this.previewLimit,
      anyUp,
      this.ownerMid
    );
    this.cachedPlanSubsRef = this.subReplies;
    this.cachedPlanSubsLen = this.subReplies.length;
    this.cachedPlanReplyCount = this.replyCount;
    this.cachedPlanLimit = this.previewLimit;
    this.cachedPlanUpReplied = this.upReplied;
    this.cachedPlanOwnerMid = this.ownerMid;
    this.cachedPlanRootRpid = this.rootRpid;
    this.cachedPlanVal = plan;
    return plan;
  }

  private formatAuthorPrefix(sr: CommentItem): string {
    const _rev: number = this.upRemarkRev;
    if (_rev < 0) {
      return sr.uname + '：';
    }
    return PrefsStore.formatUpName(sr.mid, sr.uname) + '：';
  }

  private accentColor(): string {
    return this.pal.accent;
  }

  private accentSoftColor(): string {
    return this.pal.accentSoft;
  }

  private resolvedGlassMentionColor(): string {
    const preset: AccentPreset = Tokens.presetOf(this.pal.accentId);
    const themedAccent: string = this.glassDark ? preset.dark : preset.light;
    return resolveCommentMentionColor(this.glassDark, themedAccent);
  }

  private cardBgColor(): ResourceColor {
    if (this.forceGlass) {
      return this.glassDark ? '#1AFFFFFF' : '#85FFFFFF';
    }
    return this.pal.surface2;
  }

  private cardBorderStyle(): BorderOptions {
    if (this.forceGlass) {
      return {
        width: 0.5,
        color: this.glassDark ? '#26FFFFFF' : '#CCFFFFFF'
      };
    }
    if (this.themeDark && this.pureBlackDark) {
      return {
        width: 0.5,
        color: this.pal.line
      };
    }
    return {
      width: 0,
      color: Color.Transparent
    };
  }

  private authorColor(): string {
    if (this.forceGlass) {
      return this.glassDark ? '#D5DCE8' : '#454C59';
    }
    return this.pal.dim;
  }

  private bodyColor(): string {
    if (this.forceGlass) {
      return this.glassDark ? '#F2F4F8' : '#18191C';
    }
    return this.pal.fg;
  }

  private mutedColor(): string {
    if (this.forceGlass) {
      return this.glassDark ? '#B0BCCE' : '#555D6C';
    }
    return this.pal.dim2;
  }

  private warnTagBg(): string {
    return this.themeDark ? '#2BF5B83D' : '#1FE59500';
  }

  private handlePreviewLinkClick(link: CommentJumpLink): void {
    this.lastLinkTapAt = Date.now();
    if (this.onLinkClick !== undefined) {
      this.onLinkClick(link);
    }
  }

  private triggerOpen(targetSub?: CommentItem): void {
    if (shouldIgnoreSubReplyPreviewOpenAfterLinkTap(this.lastLinkTapAt, Date.now())) {
      return;
    }
    this.onOpenSubReplies(targetSub);
  }

  private spacingMetrics(): SubReplyPreviewSpacingMetrics {
    if (this.cachedSpacingVal !== null &&
      this.cachedSpacingMode === this.commentCardSpacing &&
      this.cachedSpacingCompact === this.compact) {
      return this.cachedSpacingVal;
    }
    const next: SubReplyPreviewSpacingMetrics = resolveSubReplyPreviewSpacing(this.commentCardSpacing, this.compact);
    this.cachedSpacingMode = this.commentCardSpacing;
    this.cachedSpacingCompact = this.compact;
    this.cachedSpacingVal = next;
    return next;
  }

  private previewStyle(): SubReplyPreviewBoxStyle {
    if (this.cachedStyleVal !== null &&
      this.cachedStyleBox === this.playerInfoBoxStyle &&
      this.cachedStyleGlass === this.forceGlass) {
      return this.cachedStyleVal;
    }
    const next: SubReplyPreviewBoxStyle = resolveSubReplyPreviewStyle(this.playerInfoBoxStyle, this.forceGlass);
    this.cachedStyleBox = this.playerInfoBoxStyle;
    this.cachedStyleGlass = this.forceGlass;
    this.cachedStyleVal = next;
    return next;
  }

  build() {
    Column() {
      if (this.resolvePlan().visible) {
        if (this.resolvePlan().hasPreviewItems) {
          Column({ space: this.spacingMetrics().itemGap }) {
            ForEach(this.resolvePlan().previewItems, (sr: CommentItem) => {
              if (shouldFoldSubReplyPreview(sr, this.aiCommentFilterMode, this.aiCommentThreshold)) {
                Text(formatSubReplyAiFoldText(sr))
                  .id(this.idPrefix + '_sub_preview_item_' + this.rootRpid + '_' + sr.rpid)
                  .accessibilityText('展开并定位到该回复')
                  .fontSize(this.compact ? 11 : 11.5)
                  .fontColor(this.mutedColor())
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
                  .padding({ top: 1, bottom: 1 })
                  .borderRadius(4)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
                  .onClick(() => {
                    this.triggerOpen(sr);
                  })
              } else {
                Row({ space: 4 }) {
                  if (this.isSubUp(sr) || isChargedComment(sr) || shouldTagSubReplyPreview(sr, this.aiCommentFilterMode, this.aiCommentThreshold)) {
                    Row({ space: 4 }) {
                      if (this.isSubUp(sr)) {
                        Text('UP')
                          .fontSize(8.5)
                          .fontWeight(FontWeight.Bold)
                          .fontColor('#FFFFFF')
                          .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                          .borderRadius(3)
                          .backgroundColor(this.accentColor())
                          .flexShrink(0)
                      }
                      if (isChargedComment(sr)) {
                        ChargedCommentBadge({
                          label: resolveChargedCommentBadgeText(sr, true),
                          compact: true,
                          forceGlass: this.forceGlass,
                          interactive: false,
                          badgeId: this.idPrefix + '_sub_preview_charged_' + this.rootRpid + '_' + sr.rpid
                        })
                      }
                      if (shouldTagSubReplyPreview(sr, this.aiCommentFilterMode, this.aiCommentThreshold)) {
                        Text(sr.aiBotRuleHit === true ? '大肥鱼' : '疑似AI')
                          .fontSize(8.5)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.pal.warn)
                          .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                          .borderRadius(3)
                          .backgroundColor(this.warnTagBg())
                          .flexShrink(0)
                      }
                    }
                    .height(String(this.compact ? 16.5 : 17.5) + 'fp')
                    .alignItems(VerticalAlign.Center)
                    .flexShrink(0)
                  }
                  Column() {
                    RichEmoteText({
                      prefixText: this.formatAuthorPrefix(sr),
                      prefixColorVal: this.authorColor(),
                      prefixBold: true,
                      content: formatSubReplyPreviewBody(sr),
                      fontSizeVal: this.compact ? 11.5 : 12,
                      fontColorVal: this.bodyColor(),
                      lineHeightVal: this.compact ? 16.5 : 17.5,
                      halfLeadingVal: true,
                      maxLinesVal: 2,
                      enableLinks: true,
                      clickableLinks: false,
                      clickableMentions: true,
                      mentionColorVal: this.forceGlass ? this.resolvedGlassMentionColor() : '',
                      jumpLinks: sr.jumpLinks ?? [],
                      onLinkClick: this.onLinkClick !== undefined ? (link: CommentJumpLink) => {
                        this.handlePreviewLinkClick(link);
                      } : undefined
                    })
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .id(this.idPrefix + '_sub_preview_item_' + this.rootRpid + '_' + sr.rpid)
                .accessibilityText('定位到 ' + PrefsStore.formatUpName(sr.mid, sr.uname) + ' 的回复')
                .width('100%')
                .padding({ top: 1, bottom: 1 })
                .borderRadius(4)
                .alignItems(VerticalAlign.Top)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
                .onClick(() => {
                  this.triggerOpen(sr);
                })
              }
            }, (sr: CommentItem) => this.idPrefix + '_sr_' + sr.rpid + '_' +
              (this.isSubUp(sr) ? 'u' : '') + (isChargedComment(sr) ? 'c' : '') + '_' +
              (shouldFoldSubReplyPreview(sr, this.aiCommentFilterMode, this.aiCommentThreshold)
                ? ('f' + (sr.aiBotRuleHit === true ? 'r' : '') + String(Math.round(sr.aiBotScore ?? 0)))
                : (shouldTagSubReplyPreview(sr, this.aiCommentFilterMode, this.aiCommentThreshold)
                  ? ('t' + (sr.aiBotRuleHit === true ? 'r' : '') + String(Math.round(sr.aiBotScore ?? 0)))
                  : 'n')) + '_' +
              String(this.upRemarkRev) + '_' +
              (this.themeDark ? 'd' : 'l') + '_' +
              (this.pureBlackDark ? 'p' : 's') + '_' +
              String(this.accentRev))

            if (this.resolvePlan().showEntryLink) {
              Row({ space: 2 }) {
                Text(this.resolvePlan().entryLabel)
                  .fontSize(11.5)
                  .maxFontScale(1.2)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.accentColor())
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .flexShrink(1)
                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(11)
                  .fontColor([this.accentColor()])
                  .flexShrink(0)
              }
              .id(this.idPrefix + '_sub_entry_' + this.rootRpid)
              .accessibilityText(this.resolvePlan().entryLabel + '，点击从头查看全部楼中楼回复')
              .width('100%')
              .padding({ top: 2, bottom: 1 })
              .borderRadius(4)
              .alignItems(VerticalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
              .onClick(() => {
                this.triggerOpen();
              })
            }
          }
          .id(this.idPrefix + '_sub_preview_' + this.rootRpid)
          .accessibilityText(this.resolvePlan().entryLabel + '，点击查看全部楼中楼回复')
          .width('100%')
          .padding({
            left: this.spacingMetrics().boxPadH,
            right: this.spacingMetrics().boxPadH,
            top: this.spacingMetrics().boxPadV,
            bottom: this.spacingMetrics().boxPadV
          })
          .margin({ top: this.spacingMetrics().topMargin })
          .borderRadius(resolveSubReplyPreviewRadius(this.playerInfoBoxStyle, this.forceGlass))
          .backgroundColor(this.cardBgColor())
          .border(this.cardBorderStyle())
          .alignItems(HorizontalAlign.Start)
          .onClick(() => {
            this.triggerOpen();
          })
        } else {
          Row({ space: 3 }) {
            Text(this.resolvePlan().entryLabel)
              .fontSize(11.5)
              .maxFontScale(1.2)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.accentColor())
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .flexShrink(1)
            SymbolGlyph($r('sys.symbol.chevron_right'))
              .fontSize(11)
              .fontColor([this.accentColor()])
              .flexShrink(0)
          }
          .id(this.idPrefix + '_sub_preview_' + this.rootRpid)
          .accessibilityText(this.resolvePlan().entryLabel + '，点击查看全部楼中楼回复')
          .padding(this.previewStyle().entryFlatLink && !this.resolvePlan().upReplied
            ? {
                left: 0,
                right: 6,
                top: this.spacingMetrics().entryPadV,
                bottom: this.spacingMetrics().entryPadV
              }
            : {
                left: this.spacingMetrics().entryPadLeft,
                right: this.spacingMetrics().entryPadRight,
                top: this.spacingMetrics().entryPadV,
                bottom: this.spacingMetrics().entryPadV
              })
          .margin({ top: this.spacingMetrics().topMargin })
          .borderRadius(this.previewStyle().entryFlatLink && !this.resolvePlan().upReplied
            ? 0
            : this.previewStyle().entryRadius)
          .backgroundColor(this.resolvePlan().upReplied
            ? this.accentSoftColor()
            : (this.previewStyle().entryFlatLink ? Color.Transparent : this.cardBgColor()))
          .border((this.resolvePlan().upReplied || this.previewStyle().entryFlatLink)
            ? { width: 0, color: Color.Transparent }
            : this.cardBorderStyle())
          .alignItems(VerticalAlign.Center)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
          .onClick(() => {
            this.triggerOpen();
          })
        }
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
