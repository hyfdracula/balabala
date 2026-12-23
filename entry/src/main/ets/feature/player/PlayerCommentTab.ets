import { AiCommentFoldBar } from '../../common/AiCommentFoldBar';
import { AiCommentTagBadge } from '../../common/AiContentLabel';
import { ArrayDataSource } from '../../common/ArrayDataSource';
import { CachedAvatarImage } from '../../common/CachedAvatarImage';
import { CommentImageStrip } from '../../common/CommentPicHelper';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { CommentTimestampBar, RichEmoteText } from '../../common/RichEmoteText';
import { SubReplyPreviewCard } from '../../common/SubReplyPreviewCard';
import { StorageKeys } from '../../common/StorageKeys';
import { currentThemePalette } from '../../common/ThemeAppearance';
import { ThemePalette, Tokens } from '../../common/Tokens';
import { CommentItem, CommentJumpLink } from '../../common/Types';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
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
import { buildSubReplyPreviewStateSig, deduplicateRowKeys } from '../../core/comment/CommentThreadHelpers';
import { AiCommentGuard } from '../../core/filter/AiCommentGuard';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';
import {
  PlayerCommentBoxLayout,
  resolvePlayerCommentBoxLayout
} from './PlayerInfoBoxStylePolicy';
import { isLongCommentText } from './PlayerModels';
import { PlayerPanelDataStore } from './PlayerPanelDataStore';

interface PlayerCommentRow {
  item: CommentItem;
  index: number;
  key: string;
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
          .borderRadius(Tokens.rPill)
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
          .borderRadius(Tokens.rPill)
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
            .borderRadius(Tokens.rPill)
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
            .borderRadius(Tokens.rPill)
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
            .borderRadius(Tokens.rPill)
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
  @Prop isLive: boolean = false;
  @Prop isCompactSplit: boolean = false;
  @Prop isCompactHeight: boolean = false;
  @Prop isShortPanel: boolean = false;
  @Prop scrollableSortBar: boolean = false;
  @Prop isPanelImmersive: boolean = false;
  @Prop videoCollapsed: boolean = false;
  @Prop canToggleVideoCollapse: boolean = false;
  @Prop contentTopPad: number = 0;
  @Prop bottomInset: number = 0;

  @Prop commentSortMode: number = 3;
  @Prop commentsLoading: boolean = false;
  @Prop @Watch('syncCommentsSource') commentsDataRev: number = 0;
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
  @Prop videoDurationSec: number = 0;

  panelData: PlayerPanelDataStore = new PlayerPanelDataStore();
  scroller: Scroller = new Scroller();
  isUpCommentFn: (c: CommentItem) => boolean = () => false;

  onSelectSort: (mode: number) => void = () => {};
  onOpenNoteSheet: () => void = () => {};
  onOpenCommentCompose: () => void = () => {};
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
  @State private lastJumpedRpid: string = '';
  @State private lastJumpedSec: number = -1;
  private commentSource: ArrayDataSource<PlayerCommentRow> = new ArrayDataSource<PlayerCommentRow>();
  private readonly copyTapGuard: CommentTapGuardState = createCommentTapGuardState();

  private boxLayout(): PlayerCommentBoxLayout {
    return resolvePlayerCommentBoxLayout(
      this.playerInfoBoxStyle,
      this.commentCardSpacing,
      this.isCompactSplit,
      this.isCompactHeight || this.isShortPanel,
      Tokens.pagePad
    );
  }

  private spacingMetrics(): PlayerCommentSpacingMetrics {
    return resolvePlayerCommentSpacing(
      this.commentCardSpacing,
      this.isCompactSplit,
      this.isCompactHeight || this.isShortPanel,
      Tokens.pagePad
    );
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
    resetCommentTapGuard(this.copyTapGuard);
    this.syncCommentsSource();
  }

  aboutToDisappear(): void {
    resetCommentTapGuard(this.copyTapGuard);
    this.onTextSelectionActiveChange(false);
  }

  private commentsList(): CommentItem[] {
    return this.commentsDataRev >= 0 ? this.panelData.comments : this.panelData.comments;
  }

  private buildCommentRowKey(c: CommentItem): string {
    return c.oid + '_' + c.rpid + '_' +
      (c.isLiked ? '1' : '0') + '_' +
      (c.isDisliked === true ? '1' : '0') + '_' +
      c.likeCount + '_' + c.replyCount + '_' +
      (this.isExpanded(c.rpid) ? 'e' : 'c') + '_' +
      (this.isUpCommentFn(c) ? 'u' : '') + (c.upLiked === true ? 'l' : '') + (this.hasUpReplied(c) ? 'r' : '') + '_' +
      (this.highlightMainRpid === c.rpid ? 'hl' : '') + '_' +
      this.aiCommentFilterMode + '_' +
      (this.isAiFolded(c, c.rpid)
        ? ('af' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0) + (c.aiBotReason ?? ''))
        : (AiCommentGuard.shouldShowAiTag(c, this.aiCommentFilterMode, this.aiCommentThreshold)
          ? ('at' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0))
          : 'an')) + '_' +
      this.ownerMid + '_' +
      (BiliVideoApi.canDeleteComment(c, this.ownerMid) ? 'del' : '') + '_' +
      buildSubReplyPreviewStateSig(c.subReplies, this.aiCommentFilterMode, this.aiCommentThreshold);
  }

  private syncCommentsSource(): void {
    const src: CommentItem[] = this.panelData.comments;
    const rawKeys: string[] = new Array<string>(src.length);
    for (let i = 0; i < src.length; i++) {
      rawKeys[i] = this.buildCommentRowKey(src[i]);
    }
    const uniqueKeys: string[] = deduplicateRowKeys(rawKeys);
    const rows: PlayerCommentRow[] = [];
    for (let i = 0; i < src.length; i++) {
      rows.push({
        item: src[i],
        index: i,
        key: uniqueKeys[i]
      });
    }
    this.commentSource.sync(
      rows,
      (row: PlayerCommentRow) => row.key,
      (a: PlayerCommentRow, b: PlayerCommentRow) => a.key === b.key && a.index === b.index && a.item === b.item
    );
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
        List({ space: this.boxLayout().listSpace, scroller: this.scroller }) {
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
              if (this.isAiFolded(row.item, row.item.rpid) && row.item.rpid !== this.highlightMainRpid) {
                Row() {
                  AiCommentFoldBar({
                    reason: row.item.aiBotReason ?? '',
                    score: row.item.aiBotScore ?? 0,
                    isRuleHit: row.item.aiBotRuleHit === true,
                    canBlock: row.item.mid > 0,
                    onExpand: () => {
                      this.onUnfoldAiComment(row.item.rpid);
                    },
                    onBlock: () => {
                      this.onBlockAiCommentUser(row.item);
                    }
                  })
                }
                .width('100%')
                .padding({
                  left: this.boxLayout().foldBarOuterPadH,
                  right: this.boxLayout().foldBarOuterPadH,
                  top: this.boxLayout().foldBarOuterPadV,
                  bottom: this.boxLayout().foldBarOuterPadV
                })
                .border(this.boxLayout().showBottomDivider
                  ? { width: { bottom: 0.5 }, color: this.pal.lineSoft }
                  : { width: 0, color: Color.Transparent })
              } else {
                Row({ space: this.spacingMetrics().rowGap }) {
                  CachedAvatarImage({
                    srcUrl: row.item.avatar,
                    avatarSize: this.spacingMetrics().avatarSize,
                    officialVerify: row.item.officialVerify ?? -1,
                    onTap: () => {
                      if (row.item.mid > 0) {
                        Haptics.tap();
                        this.onOpenUpSpace(row.item);
                      }
                    }
                  })
                  Column({ space: this.spacingMetrics().contentGap }) {
                    Row({ space: 6 }) {
                      Flex({ direction: FlexDirection.Row, wrap: FlexWrap.NoWrap, alignItems: ItemAlign.Center }) {
                        Text(PrefsStore.formatUpName(row.item.mid, row.item.uname))
                          .fontSize(Tokens.fsCaption)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.pal.dim)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .flexShrink(1)
                          .onClick(() => {
                            if (row.item.mid > 0) {
                              Haptics.tap();
                              this.onOpenUpSpace(row.item);
                            }
                          })
                        if (this.isUpCommentFn(row.item)) {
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
                        if (row.item.level > 0) {
                          Text('LV' + row.item.level)
                            .fontSize(9)
                            .fontWeight(FontWeight.Bold)
                            .fontColor('#FFFFFF')
                            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(this.pal.levelBg)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (row.item.isTop) {
                          Text('置顶')
                            .fontSize(9.5)
                            .fontColor(this.pal.accent)
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(this.pal.accentSoft)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (row.item.upLiked === true) {
                          Text('UP赞过')
                            .fontSize(9.5)
                            .fontColor(this.pal.accent)
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(this.pal.accentSoft)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (this.highlightMainRpid !== '' && row.item.rpid === this.highlightMainRpid) {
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
                        if (AiCommentGuard.shouldShowAiTag(row.item, this.aiCommentFilterMode, this.aiCommentThreshold)) {
                          AiCommentTagBadge({
                            reason: row.item.aiBotReason ?? '',
                            score: row.item.aiBotScore ?? 0,
                            isRuleHit: row.item.aiBotRuleHit === true
                          })
                        }
                      }
                      .layoutWeight(1)
                      Text(Format.relativeTime(row.item.ctime) + (row.item.location !== '' ? (' · ' + row.item.location.replace('IP属地：', '')) : ''))
                        .fontSize(10.5)
                        .fontColor(this.pal.dim2)
                        .maxLines(1)
                        .flexShrink(0)
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    RichEmoteText({
                      content: row.item.content,
                      fontSizeVal: Tokens.fsBody,
                      fontColorVal: this.pal.fg,
                      lineHeightVal: 20,
                      maxLinesVal: PrefsStore.settings().commentFoldLines > 0 && isLongCommentText(row.item.content) && !this.isExpanded(row.item.rpid)
                        ? PrefsStore.settings().commentFoldLines : 0,
                      enableLinks: true,
                      jumpLinks: row.item.jumpLinks ?? [],
                      enableTimestamps: !this.isLive,
                      maxTimestampSec: this.videoDurationSec,
                      copyable: shouldEnableCommentTextSelection(this.commentCopyMode),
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
                          this.triggerTimestampJump(row.item.rpid, sec, label);
                        }
                      }
                    })

                    if (PrefsStore.settings().commentFoldLines > 0 && isLongCommentText(row.item.content)) {
                      Text(this.isExpanded(row.item.rpid) ? '收起' : '展开全文')
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.pal.accent)
                        .padding({ top: 2, bottom: 2 })
                        .onClick(() => {
                          this.onToggleCommentExpanded(row.item.rpid);
                        })
                    }

                    // 评论内单个/多个时间点快捷空降跳转栏（支持半角/全角冒号与多章节横滑切换）
                    if (!this.isLive && Format.extractTimestampSec(row.item.content, this.videoDurationSec) >= 0) {
                      CommentTimestampBar({
                        content: row.item.content,
                        maxDurationSec: this.videoDurationSec,
                        externalActiveSec: this.lastJumpedRpid === row.item.rpid ? this.lastJumpedSec : -1,
                        onJump: (sec: number, label: string) => {
                          this.triggerTimestampJump(row.item.rpid, sec, label);
                        }
                      })
                    }

                    // 带图评论图片预览（复用全站多图画廊，支持左右滑动切换与一镜到底归位）
                    if (row.item.images !== undefined && row.item.images.length > 0) {
                      CommentImageStrip({
                        images: row.item.images,
                        thumbSize: 84,
                        keyPrefix: 'pcmt_' + row.item.rpid
                      })
                    }

                    Row({ space: 2 }) {
                      if (PrefsStore.settings().swapCommentLikeDislike) {
                        Row() {
                          SymbolGlyph(row.item.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                            .fontSize(15.5)
                            .fontColor([row.item.isDisliked === true ? this.pal.accent : this.pal.dim2])
                        }
                        .id('comment_dislike_btn_' + row.item.rpid)
                        .accessibilityText(row.item.isDisliked === true ? '取消点踩' : '点踩评论')
                        .constraintSize({ minWidth: 34, minHeight: this.spacingMetrics().actionMinHeight })
                        .padding({ left: 7, right: 7, top: this.spacingMetrics().actionPadV, bottom: this.spacingMetrics().actionPadV })
                        .margin({ left: -8 })
                        .borderRadius(Tokens.rSm)
                        .justifyContent(FlexAlign.Center)
                        .alignItems(VerticalAlign.Center)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          this.onDislikeComment(row.item, row.index);
                        })
                      }

                      Row({ space: 4 }) {
                        SymbolGlyph(row.item.isLiked ? $r('sys.symbol.hand_thumbsup_fill') : $r('sys.symbol.hand_thumbsup'))
                          .fontSize(15.5)
                          .fontColor([row.item.isLiked ? this.pal.accent : this.pal.dim2])
                        Text(row.item.likeCount > 0 ? Format.count(row.item.likeCount) : '赞')
                          .fontSize(12)
                          .fontWeight(row.item.isLiked ? FontWeight.Medium : FontWeight.Normal)
                          .fontColor(row.item.isLiked ? this.pal.accent : this.pal.dim2)
                          .contentTransition(Motion.numTransitionIfPos(row.item.likeCount))
                      }
                      .id('comment_like_btn_' + row.item.rpid)
                      .accessibilityText(row.item.isLiked ? '取消点赞' : '点赞评论')
                      .constraintSize({ minWidth: 50, minHeight: this.spacingMetrics().actionMinHeight })
                      .padding({ left: 8, right: 10, top: this.spacingMetrics().actionPadV, bottom: this.spacingMetrics().actionPadV })
                      .margin({ left: PrefsStore.settings().swapCommentLikeDislike ? 0 : -8 })
                      .borderRadius(Tokens.rSm)
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        this.onLikeComment(row.item, row.index);
                      })

                      if (!PrefsStore.settings().swapCommentLikeDislike) {
                        Row() {
                          SymbolGlyph(row.item.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                            .fontSize(15.5)
                            .fontColor([row.item.isDisliked === true ? this.pal.accent : this.pal.dim2])
                        }
                        .id('comment_dislike_btn_' + row.item.rpid)
                        .accessibilityText(row.item.isDisliked === true ? '取消点踩' : '点踩评论')
                        .constraintSize({ minWidth: 34, minHeight: this.spacingMetrics().actionMinHeight })
                        .padding({ left: 7, right: 7, top: this.spacingMetrics().actionPadV, bottom: this.spacingMetrics().actionPadV })
                        .borderRadius(Tokens.rSm)
                        .justifyContent(FlexAlign.Center)
                        .alignItems(VerticalAlign.Center)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          this.onDislikeComment(row.item, row.index);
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
                      .id('comment_reply_btn_' + row.item.rpid)
                      .accessibilityText('回复该评论')
                      .constraintSize({ minWidth: 48, minHeight: this.spacingMetrics().actionMinHeight })
                      .padding({ left: 6, right: 6, top: this.spacingMetrics().actionPadV, bottom: this.spacingMetrics().actionPadV })
                      .borderRadius(Tokens.rSm)
                      .justifyContent(FlexAlign.Center)
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        this.onOpenSubReplies(row.item);
                      })

                      if ((row.item.mid > 0 && row.item.mid !== BiliHttp.cookieMid()) ||
                        BiliVideoApi.canDeleteComment(row.item, this.ownerMid)) {
                        Blank()
                      }

                      if (row.item.mid > 0 && row.item.mid !== BiliHttp.cookieMid()) {
                        Stack({ alignContent: Alignment.Center }) {
                          SymbolGlyph($r('sys.symbol.nosign'))
                            .fontSize(13.5)
                            .fontColor([this.pal.dim2])
                        }
                        .id('comment_block_btn_' + row.item.rpid)
                        .accessibilityText('拉黑该用户')
                        .constraintSize({ minWidth: 28, minHeight: this.spacingMetrics().actionMinHeight })
                        .padding({ left: 5, right: 4, top: this.spacingMetrics().actionPadV, bottom: this.spacingMetrics().actionPadV })
                        .borderRadius(Tokens.rSm)
                        .flexShrink(0)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          Haptics.tap();
                          this.onBlockCommentUser(row.item);
                        })
                      }

                      if (BiliVideoApi.canDeleteComment(row.item, this.ownerMid)) {
                        Row({ space: 3 }) {
                          SymbolGlyph($r('sys.symbol.trash'))
                            .fontSize(13)
                            .fontColor([this.pal.dim2])
                          Text('删除')
                            .fontSize(11.5)
                            .fontColor(this.pal.dim2)
                        }
                        .id('comment_delete_btn_' + row.item.rpid)
                        .constraintSize({ minHeight: this.spacingMetrics().actionMinHeight })
                        .padding({ left: 8, right: 6, top: this.spacingMetrics().actionPadV, bottom: this.spacingMetrics().actionPadV })
                        .borderRadius(Tokens.rSm)
                        .alignItems(VerticalAlign.Center)
                        .flexShrink(0)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          this.onDeleteComment(row.item, row.index);
                        })
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    if (row.item.replyCount > 0 || row.item.subReplies.length > 0) {
                      SubReplyPreviewCard({
                        rootRpid: row.item.rpid,
                        subReplies: row.item.subReplies,
                        replyCount: row.item.replyCount,
                        upReplied: this.hasUpReplied(row.item),
                        ownerMid: this.ownerMid,
                        idPrefix: 'comment',
                        compact: this.isCompactSplit || this.isCompactHeight || this.isShortPanel,
                        isUpCommentFn: this.isUpCommentFn,
                        onOpenSubReplies: (targetSub?: CommentItem) => {
                          this.onOpenSubReplies(row.item, targetSub);
                        }
                      })
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)
                .padding({
                  left: this.boxLayout().itemPadH,
                  right: this.boxLayout().itemPadH,
                  top: this.boxLayout().itemPadTop,
                  bottom: this.boxLayout().itemPadBottom
                })
                .borderRadius(this.boxLayout().itemRadius)
                .backgroundColor(this.commentItemBg(row.item.rpid))
                .border(this.commentItemBorder(row.item.rpid))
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
                  this.onTapCommentCard(row.item);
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
                      this.onLongPressCopyComment(row.item);
                    })
                    .onActionCancel(() => {
                      markCommentLongPressEnd(this.copyTapGuard, Date.now());
                    })
                )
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
            .height(this.isCompactHeight
              ? Math.max(16, this.bottomInset + 12)
              : (this.isShortPanel ? (this.bottomInset + 64) : (this.bottomInset + 86)))
            .padding({ top: 10 })
            .alignItems(HorizontalAlign.Center)
          }
        }
        .id('player_comment_list')
        .layoutWeight(1)
        .width('100%')
        .cachedCount(6)
        .contentStartOffset(this.isPanelImmersive ? this.contentTopPad : 0)
        .padding({
          left: this.boxLayout().listPadH,
          right: this.boxLayout().listPadH,
          top: this.isPanelImmersive ? 0 : this.boxLayout().listPadTop,
          bottom: 0
        })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onTouch((ev: TouchEvent) => {
          this.onListTouch(ev);
        })
        .onWillScroll((scrollOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource): ScrollResult | void => {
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
          this.onListScrollStop();
        })
        .onScrollIndex((_start: number, end: number) => {
          const total: number = this.commentsList().length;
          if (this.commentHasMore && !this.commentLoadingMore && total > 0 && end >= total - 3) {
            this.onLoadMoreComments();
          }
        })
        .onReachEnd(() => {
          this.onLoadMoreComments();
        })
      }
    }
    .width('100%')
    .height('100%')
  }
}
