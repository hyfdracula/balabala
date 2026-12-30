import {
  CommentTapGuardState,
  shouldBlockCommentCardTap
} from '../core/comment/CommentCopyPolicy';
import {
  shouldTriggerCommentExpandToggle
} from '../core/comment/CommentExpandTogglePolicy';
import {
  buildCommentOverflowSceneHintKey,
  buildJumpLinksOverflowSig,
  commentOverflowCache,
  normalizeCommentFoldLines,
  resolveCommentOverflowCheckLines,
  resolveCommentRichTextMaxLines,
  resolveInitialCommentOverflowHint,
  shouldShowCommentFoldToggle
} from '../core/comment/CommentFoldPolicy';
import { PrefsStore } from '../core/storage/PrefsStore';
import { CommentExpandToggleBar } from './CommentExpandToggleBar';
import { RichEmoteText } from './RichEmoteText';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { ThemePalette, Tokens } from './Tokens';
import { CommentJumpLink } from './Types';

/**
 * 全站 8 端评论区统一可折叠富文本组件（播放页主评/楼中楼/对话、Story 主评/楼中楼/对话、动态详情主评/楼中楼、
 * 专栏主评/楼中楼、动态列表快速评论抽屉、消息中心回复抽屉共享）：
 * - 直接订阅 `StorageKeys.COMMENT_FOLD_LINES`，用户修改折叠行数或切换「不折叠」实时生效；
 * - 溢出态 `isOverflowing` 完全隔离在单条评论局部 `@State` 内，绝不触发父级评论列表重排或滚动掉帧；
 * - 兼容 `@Reusable` 列表行复用：`content` / `commentFoldLines` 变更时按 `resolveInitialCommentOverflowHint`
 *   重置初值，杜绝从长评复用到短评时闪现 1 帧虚假「展开全文」；
 * - 透传 `mentionColorVal`，默认与全站评论区同步跟随主题强调色并兼容 Story 液态玻璃浮层。
 */
@Component
export struct FoldableCommentText {
  @Prop @Watch('onContentOrFoldChange') content: string = '';
  @Prop fontSizeVal: number = Tokens.fsBody;
  @Prop fontColorVal: string = '';
  @Prop lineHeightVal: number = 20;
  @Prop enableLinks: boolean = true;
  @Prop mentionColorVal: string = '';
  @Prop jumpLinks: CommentJumpLink[] = [];
  @Prop enableTimestamps: boolean = false;
  @Prop maxTimestampSec: number = 0;
  @Prop copyable: boolean = false;
  @Prop @Watch('onExpandedChange') expanded: boolean = false;
  @Prop sceneKey: string = '';
  @Prop toggleId: string = '';
  @Prop compactToggle: boolean = false;

  copyTapGuard?: CommentTapGuardState;
  shouldBlockToggle?: () => boolean;
  onToggleExpanded?: () => void;
  onSelectionActiveChange?: (active: boolean) => void;
  onCopyText?: (copied: string) => void;
  onLinkClick?: (link: CommentJumpLink) => void;
  onTimestampClick?: (sec: number, label: string) => void;

  @StorageLink(StorageKeys.COMMENT_FOLD_LINES) @Watch('onContentOrFoldChange') commentFoldLines: number =
    PrefsStore.settings().commentFoldLines;
  @StorageLink(StorageKeys.COMMENT_WORD_SEARCH) @Watch('onContentOrFoldChange') commentWordSearch: boolean =
    PrefsStore.settings().commentWordSearch;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('emoteMapRev') emoteMapRev: number = 0;
  @StorageLink(StorageKeys.EFFECTIVE_FONT_SCALE) effectiveFontScale: number = 1.0;
  @StorageLink(StorageKeys.EFFECTIVE_UI_SCALE) effectiveUiScale: number = 1.0;
  @StorageLink(StorageKeys.WIN_WIDTH_VP) winWidthVp: number = 0;

  @State private isOverflowing: boolean = false;

  aboutToAppear(): void {
    this.syncInitialOverflowFromHint();
  }

  private currentSceneHintKey(): string {
    const first: CommentJumpLink | null = this.jumpLinks.length > 0 ? this.jumpLinks[0] : null;
    const linksSig: string = first !== null
      ? (buildJumpLinksOverflowSig(this.jumpLinks.length, first.key, first.title) +
        (this.commentWordSearch ? ':ws1' : ':ws0'))
      : '0';
    return buildCommentOverflowSceneHintKey({
      sceneKey: this.sceneKey,
      winWidthVp: this.winWidthVp,
      foldLines: this.commentFoldLines,
      fontSizeVal: this.fontSizeVal,
      fontScale: this.effectiveFontScale,
      uiScale: this.effectiveUiScale,
      emoteMapRev: this.emoteMapRev,
      enableLinks: this.enableLinks,
      enableTimestamps: this.enableTimestamps,
      hasMaxTimestamp: this.maxTimestampSec > 0,
      prefixText: '',
      jumpLinksSig: linksSig,
      content: this.content
    });
  }

  private syncInitialOverflowFromHint(): void {
    const normFold: number = normalizeCommentFoldLines(this.commentFoldLines);
    if (normFold <= 0) {
      this.isOverflowing = false;
      return;
    }
    const hintKey: string = this.currentSceneHintKey();
    const cached: boolean | undefined = commentOverflowCache.getSceneHint(hintKey);
    this.isOverflowing = resolveInitialCommentOverflowHint(normFold, this.expanded, cached);
  }

  private onContentOrFoldChange(): void {
    const normFold: number = normalizeCommentFoldLines(this.commentFoldLines);
    if (normFold <= 0) {
      if (this.isOverflowing) {
        this.isOverflowing = false;
      }
      return;
    }
    const hintKey: string = this.currentSceneHintKey();
    const cached: boolean | undefined = commentOverflowCache.getSceneHint(hintKey);
    const nextHint: boolean = resolveInitialCommentOverflowHint(normFold, this.expanded, cached);
    if (this.isOverflowing !== nextHint) {
      this.isOverflowing = nextHint;
    }
  }

  private onExpandedChange(): void {
    const normFold: number = normalizeCommentFoldLines(this.commentFoldLines);
    if (normFold <= 0) {
      if (this.isOverflowing) {
        this.isOverflowing = false;
      }
      return;
    }
    const hintKey: string = this.currentSceneHintKey();
    const cached: boolean | undefined = commentOverflowCache.getSceneHint(hintKey);
    if (cached !== undefined && this.isOverflowing !== cached) {
      this.isOverflowing = cached;
    }
  }

  build() {
    Column({ space: 0 }) {
      RichEmoteText({
        content: this.content,
        fontSizeVal: this.fontSizeVal,
        fontColorVal: this.fontColorVal !== '' ? this.fontColorVal : this.pal.fg,
        lineHeightVal: this.lineHeightVal,
        maxLinesVal: resolveCommentRichTextMaxLines(this.commentFoldLines, this.expanded),
        overflowCheckLines: resolveCommentOverflowCheckLines(this.commentFoldLines),
        overflowSceneKey: this.sceneKey,
        enableLinks: this.enableLinks,
        mentionColorVal: this.mentionColorVal,
        jumpLinks: this.jumpLinks,
        enableTimestamps: this.enableTimestamps,
        maxTimestampSec: this.maxTimestampSec,
        copyable: this.copyable,
        onSelectionActiveChange: this.onSelectionActiveChange,
        onCopyText: this.onCopyText,
        onLinkClick: this.onLinkClick,
        onTimestampClick: this.onTimestampClick,
        onOverflowChange: (overflowing: boolean) => {
          if (this.isOverflowing !== overflowing) {
            this.isOverflowing = overflowing;
          }
        }
      })

      if (shouldShowCommentFoldToggle(this.commentFoldLines, this.isOverflowing, this.expanded)) {
        CommentExpandToggleBar({
          expanded: this.expanded,
          toggleId: this.toggleId,
          compact: this.compactToggle,
          onToggle: () => {
            const swipeBlocked: boolean = this.shouldBlockToggle !== undefined && this.shouldBlockToggle();
            const tapGuardBlocked: boolean = this.copyTapGuard !== undefined &&
              shouldBlockCommentCardTap(this.copyTapGuard, Date.now());
            if (!shouldTriggerCommentExpandToggle(swipeBlocked, tapGuardBlocked)) {
              return;
            }
            if (this.onToggleExpanded !== undefined) {
              this.onToggleExpanded();
            }
          }
        })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
