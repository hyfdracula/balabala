import { AiCommentFoldBar } from '../../common/AiCommentFoldBar';
import { AiCommentTagBadge } from '../../common/AiContentLabel';
import { CommentImageStrip } from '../../common/CommentPicHelper';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { CommentTimestampBar, RichEmoteText } from '../../common/RichEmoteText';
import { Tokens } from '../../common/Tokens';
import { CommentItem, CommentJumpLink } from '../../common/Types';
import { BiliVideoApi } from '../../core/api/BiliVideoApi';
import { AiCommentGuard } from '../../core/filter/AiCommentGuard';
import { BiliHttp } from '../../core/net/BiliHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';
import { isLongCommentText } from './PlayerModels';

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
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Row({ space: 6 }) {
      Row({ space: this.isCompactSplit ? 4 : 6 }) {
        Text('按热度')
          .fontSize(this.isCompactSplit ? 11 : 11.5)
          .maxFontScale(1.15)
          .maxLines(1)
          .fontWeight(this.commentSortMode === 3 ? FontWeight.Bold : FontWeight.Normal)
          .fontColor(this.commentSortMode === 3 ? Tokens.accent : Tokens.dim2)
          .padding({ left: this.isCompactSplit ? 8 : 10, right: this.isCompactSplit ? 8 : 10, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.commentSortMode === 3 ? Tokens.accentSoft : Tokens.surface2)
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
          .fontColor(this.commentSortMode === 2 ? Tokens.accent : Tokens.dim2)
          .padding({ left: this.isCompactSplit ? 8 : 10, right: this.isCompactSplit ? 8 : 10, top: 4, bottom: 4 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.commentSortMode === 2 ? Tokens.accentSoft : Tokens.surface2)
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
                .fontColor([(this.videoCollapsed || this.isShortPanel) ? Tokens.accent : Tokens.dim])
              if (!this.isCompactSplit) {
                Text(this.videoCollapsed ? '展开视频' : '收起视频')
                  .fontSize((this.isCompactHeight || this.isShortPanel) ? 11 : 11.5)
                  .maxFontScale(1.15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor((this.videoCollapsed || this.isShortPanel) ? Tokens.accent : Tokens.dim)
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
            .backgroundColor((this.videoCollapsed || this.isShortPanel) ? Tokens.accentSoft : Tokens.surface2)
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
                .fontColor([Tokens.accent])
              if (!this.isCompactSplit) {
                Text('记笔记')
                  .fontSize((this.isCompactHeight || this.isShortPanel) ? 11 : 11.5)
                  .maxFontScale(1.15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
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
            .backgroundColor(Tokens.accentSoft)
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
                .fontColor([Tokens.accent])
              Text('写评论')
                .fontSize(11)
                .maxFontScale(1.15)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accent)
                .maxLines(1)
            }
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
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
      ? { left: 0, right: 0, top: 2, bottom: 2 }
      : {
          left: this.isCompactSplit ? 10 : Tokens.pagePad,
          right: this.isCompactSplit ? 10 : Tokens.pagePad,
          top: this.isCompactHeight ? 5 : 8,
          bottom: 4
        })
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
  @Prop comments: CommentItem[] = [];
  @Prop commentClosed: boolean = false;
  @Prop commentLoadError: string = '';
  @Prop commentFilteredOutCount: number = 0;
  @Prop commentHasMore: boolean = true;
  @Prop commentLoadingMore: boolean = false;
  @Prop commentServerTotal: number = 0;
  @Prop detailReplyCount: number = 0;
  @Prop highlightMainRpid: string = '';
  @Prop expandedCommentIds: string[] = [];
  @Prop unfoldedAiCommentIds: string[] = [];
  @Prop aiCommentFilterMode: string = 'off';
  @Prop aiCommentThreshold: number = 0;
  @Prop ownerMid: number = 0;
  @Prop videoDurationSec: number = 0;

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
  onOpenUpSpace: (c: CommentItem) => void = () => {};
  onOpenCommentLink: (link: CommentJumpLink) => void = () => {};
  onToggleCommentExpanded: (rpid: string) => void = () => {};
  onJumpTimestamp: (sec: number, label?: string) => void = () => {};
  onLikeComment: (c: CommentItem, cIdx: number) => void = () => {};
  onDislikeComment: (c: CommentItem, cIdx: number) => void = () => {};
  onDeleteComment: (c: CommentItem, cIdx: number) => void = () => {};
  onOpenSubReplies: (c: CommentItem) => void = () => {};
  onTapCommentCard: (c: CommentItem) => void = () => {};
  onLongPressCopyComment: (c: CommentItem) => void = () => {};
  onListTouch: (ev: TouchEvent) => void = () => {};
  onListWillScroll: (scrollOffset: number, scrollSource: ScrollSource) => void = () => {};
  onListReachStart: () => void = () => {};
  onListScrollStop: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @State private lastJumpedRpid: string = '';
  @State private lastJumpedSec: number = -1;

  private triggerTimestampJump(rpid: string, sec: number, label: string): void {
    this.lastJumpedRpid = rpid;
    this.lastJumpedSec = sec;
    this.onJumpTimestamp(sec, label);
  }

  private isExpanded(rpid: string): boolean {
    return this.expandedCommentIds.indexOf(rpid) >= 0;
  }

  private isAiFolded(c: CommentItem, key: string): boolean {
    return AiCommentGuard.shouldFold(
      c,
      this.aiCommentFilterMode,
      this.aiCommentThreshold,
      this.unfoldedAiCommentIds.indexOf(key) >= 0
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

  private upRepliedEntryLabel(count: number): string {
    return count > 1 ? ('UP主等人共 ' + count + ' 条回复') : 'UP主共 1 条回复';
  }

  build() {
    Column() {
      // 常规屏与折叠屏展开态双栏右栏固定排序栏；极矮屏/单栏短外屏有评论时纳入列表首项随正文滚动；开启沉浸光感时移至悬浮顶栏（大肥鱼净化已收纳至播放工具箱）
      if (!this.isPanelImmersive && (!this.usesScrollableSortBar() || this.commentsLoading || this.comments.length === 0)) {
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
          LoadingProgress().width(28).height(28).color(Tokens.accent)
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ top: this.isPanelImmersive ? this.contentTopPad : 0 })
        .justifyContent(FlexAlign.Center)
      } else if (this.comments.length === 0) {
        Column({ space: 10 }) {
          if (this.commentClosed) {
            Text('该视频已关闭评论区')
              .fontSize(Tokens.fsFoot)
              .fontColor(Tokens.dim2)
          } else if (this.commentLoadError !== '') {
            Text('评论加载失败：' + this.commentLoadError)
              .fontSize(Tokens.fsFoot)
              .fontColor(Tokens.dim)
              .textAlign(TextAlign.Center)
              .padding({ left: 24, right: 24 })
            Text('重新加载')
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(Tokens.accentInk)
              .padding({ left: 16, right: 16, top: 7, bottom: 7 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => {
                Haptics.tap();
                this.onReloadComments();
              })
          } else if (this.commentFilteredOutCount > 0) {
            Text('当前页 ' + this.commentFilteredOutCount + ' 条评论已被筛选规则隐藏')
              .fontSize(Tokens.fsFoot)
              .fontColor(Tokens.dim)
              .textAlign(TextAlign.Center)
              .padding({ left: 24, right: 24 })
            Row({ space: 10 }) {
              if (this.commentHasMore) {
                Text(this.commentLoadingMore ? '加载中...' : '加载下一页')
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accentInk)
                  .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accent)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    Haptics.tap();
                    this.onLoadMoreComments();
                  })
              }
              Text('调整筛选')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accent)
                .padding({ left: 14, right: 14, top: 7, bottom: 7 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accentSoft)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  Haptics.tap();
                  this.onOpenFilterSettings();
                })
            }
          } else {
            Text('暂无评论，来抢个沙发')
              .fontSize(Tokens.fsFoot)
              .fontColor(Tokens.dim2)
            if (this.detailReplyCount > 0) {
              Text('刷新评论')
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.accent)
                .padding({ left: 14, right: 14, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accentSoft)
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
        List({ space: (this.isCompactHeight || this.isShortPanel) ? 7 : 10, scroller: this.scroller }) {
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
          ForEach(this.comments, (c: CommentItem, cIdx: number) => {
            ListItem() {
              if (this.isAiFolded(c, c.rpid) && c.rpid !== this.highlightMainRpid) {
                AiCommentFoldBar({
                  reason: c.aiBotReason ?? '',
                  score: c.aiBotScore ?? 0,
                  isRuleHit: c.aiBotRuleHit === true,
                  canBlock: c.mid > 0,
                  onExpand: () => {
                    this.onUnfoldAiComment(c.rpid);
                  },
                  onBlock: () => {
                    this.onBlockAiCommentUser(c);
                  }
                })
              } else {
                Row({ space: (this.isCompactHeight || this.isShortPanel) ? 8 : 10 }) {
                  Image(c.avatar)
                    .width((this.isCompactHeight || this.isShortPanel) ? 30 : 34)
                    .height((this.isCompactHeight || this.isShortPanel) ? 30 : 34)
                    .borderRadius((this.isCompactHeight || this.isShortPanel) ? 15 : 17)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(Tokens.surface2)
                    .onClick(() => {
                      if (c.mid > 0) {
                        Haptics.tap();
                        this.onOpenUpSpace(c);
                      }
                    })
                  Column({ space: (this.isCompactHeight || this.isShortPanel) ? 4 : 5 }) {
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
                            .fontSize(9)
                            .fontWeight(FontWeight.Bold)
                            .fontColor('#FFFFFF')
                            .padding({ left: 4, right: 4, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(Tokens.levelBg)
                            .margin({ left: 5 })
                            .flexShrink(0)
                        }
                        if (c.isTop) {
                          Text('置顶')
                            .fontSize(9.5)
                            .fontColor(Tokens.accent)
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(Tokens.accentSoft)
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
                        if (this.highlightMainRpid !== '' && c.rpid === this.highlightMainRpid) {
                          Text('定位评论')
                            .fontSize(9.5)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(Tokens.accent)
                            .padding({ left: 5, right: 5, top: 1, bottom: 1 })
                            .borderRadius(4)
                            .backgroundColor(Tokens.accentSoft)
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
                      maxLinesVal: PrefsStore.settings().commentFoldLines > 0 && isLongCommentText(c.content) && !this.isExpanded(c.rpid)
                        ? PrefsStore.settings().commentFoldLines : 0,
                      enableLinks: true,
                      jumpLinks: c.jumpLinks ?? [],
                      enableTimestamps: !this.isLive,
                      maxTimestampSec: this.videoDurationSec,
                      onLinkClick: (link: CommentJumpLink) => {
                        this.onOpenCommentLink(link);
                      },
                      onTimestampClick: (sec: number, label: string) => {
                        if (!this.isLive) {
                          this.triggerTimestampJump(c.rpid, sec, label);
                        }
                      }
                    })

                    if (PrefsStore.settings().commentFoldLines > 0 && isLongCommentText(c.content)) {
                      Text(this.isExpanded(c.rpid) ? '收起' : '展开全文')
                        .fontSize(11.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.accent)
                        .padding({ top: 2, bottom: 2 })
                        .onClick(() => {
                          this.onToggleCommentExpanded(c.rpid);
                        })
                    }

                    // 评论内单个/多个时间点快捷空降跳转栏（支持半角/全角冒号与多章节横滑切换）
                    if (!this.isLive && Format.extractTimestampSec(c.content, this.videoDurationSec) >= 0) {
                      CommentTimestampBar({
                        content: c.content,
                        maxDurationSec: this.videoDurationSec,
                        externalActiveSec: this.lastJumpedRpid === c.rpid ? this.lastJumpedSec : -1,
                        onJump: (sec: number, label: string) => {
                          this.triggerTimestampJump(c.rpid, sec, label);
                        }
                      })
                    }

                    // 带图评论图片预览（复用全站多图画廊，支持左右滑动切换与一镜到底归位）
                    if (c.images !== undefined && c.images.length > 0) {
                      CommentImageStrip({
                        images: c.images,
                        thumbSize: 84,
                        keyPrefix: 'pcmt_' + c.rpid
                      })
                    }

                    Row({ space: 4 }) {
                      if (PrefsStore.settings().swapCommentLikeDislike) {
                        Row() {
                          SymbolGlyph(c.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                            .fontSize(15.5)
                            .fontColor([c.isDisliked === true ? Tokens.accent : Tokens.dim2])
                        }
                        .id('comment_dislike_btn_' + c.rpid)
                        .accessibilityText(c.isDisliked === true ? '取消点踩' : '点踩评论')
                        .constraintSize({ minWidth: 40, minHeight: 36 })
                        .padding({ left: 9, right: 9, top: 7, bottom: 7 })
                        .margin({ left: -8 })
                        .borderRadius(Tokens.rSm)
                        .justifyContent(FlexAlign.Center)
                        .alignItems(VerticalAlign.Center)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          this.onDislikeComment(c, cIdx);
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
                          .contentTransition(Motion.numTransitionIfPos(c.likeCount))
                      }
                      .id('comment_like_btn_' + c.rpid)
                      .accessibilityText(c.isLiked ? '取消点赞' : '点赞评论')
                      .constraintSize({ minWidth: 50, minHeight: 36 })
                      .padding({ left: 8, right: 10, top: 7, bottom: 7 })
                      .margin({ left: PrefsStore.settings().swapCommentLikeDislike ? 0 : -8 })
                      .borderRadius(Tokens.rSm)
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        this.onLikeComment(c, cIdx);
                      })

                      if (!PrefsStore.settings().swapCommentLikeDislike) {
                        Row() {
                          SymbolGlyph(c.isDisliked === true ? $r('sys.symbol.hand_thumbsdown_fill') : $r('sys.symbol.hand_thumbsdown'))
                            .fontSize(15.5)
                            .fontColor([c.isDisliked === true ? Tokens.accent : Tokens.dim2])
                        }
                        .id('comment_dislike_btn_' + c.rpid)
                        .accessibilityText(c.isDisliked === true ? '取消点踩' : '点踩评论')
                        .constraintSize({ minWidth: 40, minHeight: 36 })
                        .padding({ left: 9, right: 9, top: 7, bottom: 7 })
                        .borderRadius(Tokens.rSm)
                        .justifyContent(FlexAlign.Center)
                        .alignItems(VerticalAlign.Center)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          this.onDislikeComment(c, cIdx);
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
                      .id('comment_reply_btn_' + c.rpid)
                      .accessibilityText('回复该评论')
                      .constraintSize({ minWidth: 58, minHeight: 36 })
                      .padding({ left: 8, right: 10, top: 7, bottom: 7 })
                      .borderRadius(Tokens.rSm)
                      .justifyContent(FlexAlign.Center)
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                      .onClick(() => {
                        this.onOpenSubReplies(c);
                      })

                      if (c.replyCount > 0 && !this.hasUpReplied(c)) {
                        Text('共 ' + c.replyCount + ' 条回复 >')
                          .fontSize(11.5)
                          .fontColor(Tokens.accent)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .flexShrink(1)
                          .constraintSize({ minHeight: 36 })
                          .padding({ left: 6, right: 8, top: 8, bottom: 8 })
                          .borderRadius(Tokens.rSm)
                          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                          .onClick(() => {
                            this.onOpenSubReplies(c);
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
                        .id('comment_delete_btn_' + c.rpid)
                        .constraintSize({ minHeight: 36 })
                        .padding({ left: 8, right: 6, top: 7, bottom: 7 })
                        .borderRadius(Tokens.rSm)
                        .alignItems(VerticalAlign.Center)
                        .flexShrink(0)
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                        .onClick(() => {
                          this.onDeleteComment(c, cIdx);
                        })
                      }
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    if (c.replyCount > 0 && this.hasUpReplied(c)) {
                      Row({ space: 4 }) {
                        Text(this.upRepliedEntryLabel(c.replyCount))
                          .fontSize(11.5)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.accent)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .flexShrink(1)
                        SymbolGlyph($r('sys.symbol.chevron_right'))
                          .fontSize(11)
                          .fontColor([Tokens.accent])
                          .flexShrink(0)
                      }
                      .id('comment_up_replied_entry_' + c.rpid)
                      .padding({ left: 9, right: 8, top: 5, bottom: 5 })
                      .borderRadius(Tokens.rSm)
                      .backgroundColor(Tokens.accentSoft)
                      .alignItems(VerticalAlign.Center)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                      .onClick(() => {
                        this.onOpenSubReplies(c);
                      })
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .alignItems(VerticalAlign.Top)
                .padding((this.isCompactHeight || this.isShortPanel)
                  ? { left: 10, right: 10, top: 9, bottom: 8 }
                  : 12)
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(this.highlightMainRpid !== '' && c.rpid === this.highlightMainRpid
                  ? { width: 1.2, color: Tokens.accent }
                  : Mat.cardBorder(this.hdsOn))
                .onClick(() => {
                  this.onTapCommentCard(c);
                })
                .parallelGesture(
                  LongPressGesture({ repeat: false, duration: 420 })
                    .onAction(() => {
                      this.onLongPressCopyComment(c);
                    })
                )
              }
            }
          }, (c: CommentItem) => c.oid + '_' + c.rpid + '_' + (c.isLiked ? '1' : '0') + '_' + (c.isDisliked === true ? '1' : '0') + '_' + c.likeCount + '_' + c.replyCount + '_' + (this.isExpanded(c.rpid) ? 'e' : 'c') + '_' + (this.isUpCommentFn(c) ? 'u' : '') + (c.upLiked === true ? 'l' : '') + (this.hasUpReplied(c) ? 'r' : '') + '_' + (this.highlightMainRpid === c.rpid ? 'hl' : '') + '_' + this.aiCommentFilterMode + '_' + (this.isAiFolded(c, c.rpid) ? ('af' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0) + (c.aiBotReason ?? '')) : (AiCommentGuard.shouldShowAiTag(c, this.aiCommentFilterMode, this.aiCommentThreshold) ? ('at' + (c.aiBotRuleHit === true ? 'r' : '') + (c.aiBotScore ?? 0)) : 'an')) + '_' + this.ownerMid + '_' + (BiliVideoApi.canDeleteComment(c, this.ownerMid) ? 'del' : ''))
          ListItem() {
            Column({ space: 6 }) {
              if (this.commentLoadingMore) {
                LoadingProgress().width(20).height(20).color(Tokens.accent)
              } else if (!this.commentHasMore && this.comments.length > 0) {
                Text(!BiliHttp.hasLoginCookie() && this.comments.length <= 5 &&
                  (this.commentServerTotal > this.comments.length || this.detailReplyCount > this.comments.length)
                  ? '登录后可查看更多评论'
                  : '已加载全部评论')
                  .fontSize(11)
                  .fontColor(Tokens.dim2)
              } else if (this.commentHasMore && this.comments.length > 0) {
                Text('上拉或点击加载更多')
                  .fontSize(11)
                  .fontColor(Tokens.dim2)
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
        .layoutWeight(1)
        .width('100%')
        .contentStartOffset(this.isPanelImmersive ? this.contentTopPad : 0)
        .padding({
          left: this.isCompactSplit ? 10 : Tokens.pagePad,
          right: this.isCompactSplit ? 10 : Tokens.pagePad,
          top: this.isPanelImmersive ? 0 : ((this.isCompactHeight || this.isShortPanel) ? 4 : 8),
          bottom: 0
        })
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .onTouch((ev: TouchEvent) => {
          this.onListTouch(ev);
        })
        .onWillScroll((scrollOffset: number, _scrollState: ScrollState, scrollSource: ScrollSource) => {
          this.onListWillScroll(scrollOffset, scrollSource);
        })
        .onReachStart(() => {
          this.onListReachStart();
        })
        .onScrollStop(() => {
          this.onListScrollStop();
        })
        .onScrollIndex((_start: number, end: number) => {
          if (this.commentHasMore && !this.commentLoadingMore && this.comments.length > 0 && end >= this.comments.length - 3) {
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
