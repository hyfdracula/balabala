import { ClipboardLinkDetector } from './ClipboardLinkDetector';
import {
  RichTextSegment,
  shouldBindRichTextLinkClick,
  shouldBindRichTextMentionClick,
  tokenizeRichTextCached
} from './CommentLinkHelper';
import { resolveCommentMentionColor } from './CommentMentionHelper';
import { CommentTimestampPoint, Format } from './Format';
import { Haptics } from './Haptics';
import { measureRichTextExceedsMaxLines } from './RichTextOverflowMeasure';
import {
  resolveRichTextRenderMode,
  RichTextRenderMode,
  shouldAttachRichTextEditMenu
} from './ScrollPerfRules';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { ThemePalette, Tokens } from './Tokens';
import { CommentJumpLink, EmoteItem, EmotePackage } from './Types';
import { BiliEmoteApi } from '../core/api/BiliEmoteApi';
import {
  buildCommentOverflowCacheKey,
  buildCommentOverflowSceneHintKey,
  buildJumpLinksOverflowSig,
  canCommentContentPossiblyExceedLines,
  classifyLayoutLineCountOverflow,
  CommentLayoutOverflowVerdict,
  commentOverflowCache,
  shouldRetryOverflowBeforeParagraphMeasure
} from '../core/comment/CommentFoldPolicy';
import {
  allocateAppMouseTextSelectionOwnerId,
  markAppMouseTextSelectionPress,
  shouldBlockScrollForAppMouseTextSelection
} from '../core/comment/CommentCopyPolicy';
import { EmoteImageCache } from '../core/storage/EmoteImageCache';
import { PrefsStore } from '../core/storage/PrefsStore';

const NOOP_EDIT_MENU_OPTIONS: EditMenuOptions = {
  onCreateMenu: (menuItems: Array<TextMenuItem>): Array<TextMenuItem> => menuItems,
  onMenuItemClick: (_menuItem: TextMenuItem, _range: TextRange): boolean => false
};

/**
 * 统一判断可选字富文本上的鼠标左键拖选是否应阻断所属 List/Scroll 的用户滚动：
 * - 仅用户输入源（拖动/惯性/边缘/滚轮/滚动条）拦截，程序化滚动照常放行；
 * - 松手/取消/组件卸载即解除，避免选区仍高亮时滚动被永久锁死。
 */
export function shouldBlockSelectableTextMouseScroll(scrollSource: ScrollSource): boolean {
  const isUserScrollSource: boolean = scrollSource === ScrollSource.DRAG ||
    scrollSource === ScrollSource.FLING ||
    scrollSource === ScrollSource.EDGE_EFFECT ||
    scrollSource === ScrollSource.OTHER_USER_INPUT ||
    scrollSource === ScrollSource.SCROLL_BAR ||
    scrollSource === ScrollSource.SCROLL_BAR_FLING;
  return shouldBlockScrollForAppMouseTextSelection(isUserScrollSource);
}

/**
 * B 站表情与站内链接富文本组件（支持全量官方、装扮、UP 专属内联表情及 B 站站内链接高亮直达）：
 * 使用 ArkUI 原生 Text + ImageSpan / SymbolSpan / Span 实现零重排混排。
 */
@Component
export struct RichEmoteText {
  @Prop @Watch('onOverflowDepsChange') content: string = '';
  @Prop prefixText: string = '';
  @Prop prefixColorVal: string = '';
  @Prop prefixBold: boolean = false;
  @Prop prefixStrongBold: boolean = false;
  @Prop @Watch('onOverflowDepsChange') fontSizeVal: number = Tokens.fsBody;
  @Prop fontColorVal: string = '';
  @Prop lineHeightVal: number = 21;
  @Prop halfLeadingVal: boolean = false;
  @Prop @Watch('onOverflowDepsChange') maxLinesVal: number = 0;
  @Prop @Watch('onOverflowDepsChange') overflowCheckLines: number = 0;
  @Prop overflowSceneKey: string = '';
  @Prop fillWidth: boolean = true;
  @Prop maxWidthVal: number = 0;
  @Prop @Watch('onOverflowDepsChange') enableLinks: boolean = false;
  @Prop clickableLinks: boolean = true;
  @Prop clickableMentions: boolean = true;
  @Prop linkColorVal: string = '';
  @Prop mentionColorVal: string = '';
  @Prop underlineLinks: boolean = false;
  @Prop @Watch('onOverflowDepsChange') jumpLinks: CommentJumpLink[] = [];
  @Prop @Watch('onOverflowDepsChange') enableTimestamps: boolean = false;
  @Prop @Watch('onOverflowDepsChange') maxTimestampSec: number = 0;
  @Prop copyable: boolean = false;
  @Prop copyAllMenuLabel: string = '';
  @Prop copyAllMenuId: string = 'balabala_rich_copy_all';
  @Prop @Watch('onCloseSelectionRevChange') closeSelectionRev: number = 0;
  onLinkClick?: (link: CommentJumpLink) => void;
  onTimestampClick?: (sec: number, label: string) => void;
  onSelectionActiveChange?: (active: boolean) => void;
  onCopyText?: (copied: string) => void;
  onCopyAllText?: () => void;
  onOverflowChange?: (overflowing: boolean) => void;
  @StorageLink('emoteMapRev') @Watch('onOverflowDepsChange') emoteMapRev: number = 0;
  @StorageLink(StorageKeys.COMMENT_WORD_SEARCH) @Watch('onOverflowDepsChange') commentWordSearch: boolean =
    PrefsStore.settings().commentWordSearch;
  @StorageLink(StorageKeys.EFFECTIVE_FONT_SCALE) @Watch('onOverflowDepsChange') effectiveFontScale: number = 1.0;
  @StorageLink(StorageKeys.EFFECTIVE_UI_SCALE) @Watch('onOverflowDepsChange') effectiveUiScale: number = 1.0;
  @StorageLink(StorageKeys.WIN_WIDTH_VP) winWidthVp: number = 0;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  private readonly textController: TextController = new TextController();
  private lastMeasuredWidthVp: number = 0;
  private lastMeasuredHeightVp: number = 0;
  private lastEmittedOverflow: number = -1;
  private overflowCheckTimer: number = -1;
  private readonly mouseSelectionOwnerId: number = allocateAppMouseTextSelectionOwnerId();
  private mouseSelectionPressed: boolean = false;
  private overflowZeroLineRetried: boolean = false;
  private customEditMenuOptions: EditMenuOptions | null = null;
  private cachedSegContent: string = '';
  private cachedSegRev: number = -2;
  private cachedSegLinksRef: CommentJumpLink[] | null = null;
  private cachedSegLinksLen: number = -1;
  private cachedSegEnableLinks: boolean = false;
  private cachedSegEnableWordSearch: boolean = true;
  private cachedSegEnableTs: boolean = false;
  private cachedSegMaxTs: number = -1;
  private cachedSegResult: RichTextSegment[] = [];

  private get copyEditMenuOptions(): EditMenuOptions {
    if (!shouldAttachRichTextEditMenu(this.copyable, this.copyAllMenuLabel, this.onCopyAllText !== undefined)) {
      return NOOP_EDIT_MENU_OPTIONS;
    }
    if (this.customEditMenuOptions === null) {
      this.customEditMenuOptions = {
        onCreateMenu: (menuItems: Array<TextMenuItem>): Array<TextMenuItem> => {
          if (!this.copyable || this.copyAllMenuLabel === '' || this.onCopyAllText === undefined) {
            return menuItems;
          }
          const copyAllId: TextMenuItemId = TextMenuItemId.of(
            this.copyAllMenuId !== '' ? this.copyAllMenuId : 'balabala_rich_copy_all'
          );
          const out: Array<TextMenuItem> = [];
          let inserted: boolean = false;
          for (let i = 0; i < menuItems.length; i++) {
            const item: TextMenuItem = menuItems[i];
            out.push(item);
            if (!inserted && item.id.equals(TextMenuItemId.COPY)) {
              out.push({
                content: this.copyAllMenuLabel,
                id: copyAllId
              });
              inserted = true;
            }
          }
          if (!inserted) {
            out.push({
              content: this.copyAllMenuLabel,
              id: copyAllId
            });
          }
          return out;
        },
        onMenuItemClick: (menuItem: TextMenuItem, _range: TextRange): boolean => {
          if (!this.copyable || this.onCopyAllText === undefined) {
            return false;
          }
          const copyAllId: TextMenuItemId = TextMenuItemId.of(
            this.copyAllMenuId !== '' ? this.copyAllMenuId : 'balabala_rich_copy_all'
          );
          if (menuItem.id.equals(copyAllId)) {
            this.clearSelectionAndMenu();
            this.onCopyAllText();
            return true;
          }
          return false;
        }
      };
    }
    return this.customEditMenuOptions;
  }

  aboutToAppear(): void {
    if (!BiliEmoteApi.isRemoteLoaded()) {
      void BiliEmoteApi.ensureRemoteLoaded();
    }
  }

  aboutToDisappear(): void {
    this.clearOverflowCheckTimer();
    this.releaseMouseSelectionPress();
  }

  private pressMouseSelection(): void {
    if (!this.copyable) {
      return;
    }
    this.mouseSelectionPressed = true;
    markAppMouseTextSelectionPress(this.mouseSelectionOwnerId, true);
  }

  private releaseMouseSelectionPress(): void {
    if (!this.mouseSelectionPressed) {
      return;
    }
    this.mouseSelectionPressed = false;
    markAppMouseTextSelectionPress(this.mouseSelectionOwnerId, false);
  }

  private handleSelectableMouseTouch(ev: TouchEvent): void {
    if (!this.copyable || ev.source !== SourceType.Mouse) {
      return;
    }
    if (ev.type === TouchType.Down) {
      this.pressMouseSelection();
    } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
      this.releaseMouseSelectionPress();
    }
  }

  private handleSelectableMouseEvent(ev: MouseEvent): void {
    if (!this.copyable) {
      return;
    }
    if (ev.action === MouseAction.Press) {
      if (ev.button === MouseButton.Left) {
        this.pressMouseSelection();
      }
    } else if (ev.action === MouseAction.Release || ev.action === MouseAction.CANCEL) {
      this.releaseMouseSelectionPress();
    }
  }

  private clearOverflowCheckTimer(): void {
    if (this.overflowCheckTimer >= 0) {
      clearTimeout(this.overflowCheckTimer);
      this.overflowCheckTimer = -1;
    }
  }

  private canPossiblyOverflow(widthVp: number): boolean {
    return canCommentContentPossiblyExceedLines({
      foldLines: this.overflowCheckLines,
      widthVp: widthVp,
      fontSizeVal: this.fontSizeVal,
      fontScale: this.effectiveFontScale,
      uiScale: this.effectiveUiScale,
      prefixText: this.prefixText,
      content: this.content,
      jumpLinksCount: this.jumpLinks.length
    });
  }

  private onOverflowDepsChange(): void {
    this.overflowZeroLineRetried = false;
    if (this.overflowCheckLines <= 0) {
      this.clearOverflowCheckTimer();
      this.emitOverflowState(false);
      return;
    }
    this.lastEmittedOverflow = -1;
    if (this.onOverflowChange === undefined || this.lastMeasuredWidthVp <= 1) {
      return;
    }
    if (!this.canPossiblyOverflow(this.lastMeasuredWidthVp)) {
      this.clearOverflowCheckTimer();
      this.emitOverflowState(false);
      return;
    }
    this.scheduleOverflowCheck(24);
  }

  private scheduleOverflowCheck(delayMs: number): void {
    if (this.overflowCheckLines <= 0 || this.onOverflowChange === undefined) {
      this.clearOverflowCheckTimer();
      this.emitOverflowState(false);
      return;
    }
    if (this.lastMeasuredWidthVp <= 1) {
      return;
    }
    this.clearOverflowCheckTimer();
    this.overflowCheckTimer = setTimeout(() => {
      this.overflowCheckTimer = -1;
      this.evaluateOverflowNow();
    }, delayMs);
  }

  private emitOverflowState(overflowing: boolean): void {
    const nextCode: number = overflowing ? 1 : 0;
    if (this.lastEmittedOverflow === nextCode) {
      return;
    }
    this.lastEmittedOverflow = nextCode;
    if (this.onOverflowChange !== undefined) {
      this.onOverflowChange(overflowing);
    }
  }

  private jumpLinksOverflowSig(): string {
    if (this.jumpLinks.length <= 0) {
      return '0';
    }
    const first: CommentJumpLink = this.jumpLinks[0];
    return buildJumpLinksOverflowSig(this.jumpLinks.length, first.key, first.title) +
      (this.commentWordSearch ? ':ws1' : ':ws0');
  }

  private evaluateOverflowNow(): void {
    if (this.overflowCheckLines <= 0 || this.onOverflowChange === undefined) {
      this.emitOverflowState(false);
      return;
    }
    const foldLines: number = Math.floor(this.overflowCheckLines);
    const widthVp: number = this.lastMeasuredWidthVp;
    if (foldLines <= 0 || !Number.isFinite(widthVp) || widthVp <= 1) {
      return;
    }
    if (!this.canPossiblyOverflow(widthVp)) {
      this.emitOverflowState(false);
      return;
    }

    let renderedLines: number = 0;
    try {
      const lm: LayoutManager = this.textController.getLayoutManager();
      renderedLines = lm.getLineCount();
    } catch (_e) {
      renderedLines = 0;
    }
    if (shouldRetryOverflowBeforeParagraphMeasure(renderedLines, this.overflowZeroLineRetried)) {
      this.overflowZeroLineRetried = true;
      this.scheduleOverflowCheck(16);
      return;
    }

    const linksSig: string = this.jumpLinksOverflowSig();
    const exactKey: string = buildCommentOverflowCacheKey({
      foldLines: foldLines,
      widthVp: widthVp,
      fontSizeVal: this.fontSizeVal,
      fontScale: this.effectiveFontScale,
      uiScale: this.effectiveUiScale,
      emoteMapRev: this.emoteMapRev,
      enableLinks: this.enableLinks,
      enableTimestamps: this.enableTimestamps,
      hasMaxTimestamp: this.maxTimestampSec > 0,
      prefixText: this.prefixText,
      jumpLinksSig: linksSig,
      content: this.content
    });
    const sceneHintKey: string = buildCommentOverflowSceneHintKey({
      sceneKey: this.overflowSceneKey,
      winWidthVp: this.winWidthVp,
      foldLines: foldLines,
      fontSizeVal: this.fontSizeVal,
      fontScale: this.effectiveFontScale,
      uiScale: this.effectiveUiScale,
      emoteMapRev: this.emoteMapRev,
      enableLinks: this.enableLinks,
      enableTimestamps: this.enableTimestamps,
      hasMaxTimestamp: this.maxTimestampSec > 0,
      prefixText: this.prefixText,
      jumpLinksSig: linksSig,
      content: this.content
    });

    const verdict: CommentLayoutOverflowVerdict = classifyLayoutLineCountOverflow(
      renderedLines,
      this.maxLinesVal,
      foldLines
    );
    let overflowing: boolean = false;
    if (verdict === 'fit') {
      overflowing = false;
    } else if (verdict === 'overflow') {
      overflowing = true;
    } else {
      const cached: boolean | undefined = commentOverflowCache.getExact(exactKey);
      if (cached !== undefined) {
        overflowing = cached;
      } else {
        overflowing = measureRichTextExceedsMaxLines({
          uiContext: this.getUIContext(),
          segments: this.segments(),
          prefixText: this.prefixText,
          prefixBold: this.prefixBold,
          prefixStrongBold: this.prefixStrongBold,
          fontSizeVal: this.fontSizeVal,
          halfLeadingVal: this.halfLeadingVal,
          widthVp: widthVp,
          foldLines: foldLines
        });
      }
    }
    commentOverflowCache.setExact(exactKey, overflowing);
    if (sceneHintKey !== '') {
      commentOverflowCache.setSceneHint(sceneHintKey, overflowing);
    }
    this.emitOverflowState(overflowing);
  }

  private clearSelectionAndMenu(): void {
    try {
      this.textController.setTextSelection(-1, -1);
    } catch (_e) {
    }
    try {
      this.textController.closeSelectionMenu();
    } catch (_e) {
    }
  }

  private onCloseSelectionRevChange(): void {
    if (this.closeSelectionRev <= 0) {
      return;
    }
    this.clearSelectionAndMenu();
  }

  private segments(): RichTextSegment[] {
    const rev: number = this.emoteMapRev;
    if (rev < 0) {
      return [];
    }
    const jl: CommentJumpLink[] = this.jumpLinks;
    if (this.cachedSegRev === rev &&
      this.cachedSegContent === this.content &&
      this.cachedSegLinksRef === jl &&
      this.cachedSegLinksLen === jl.length &&
      this.cachedSegEnableLinks === this.enableLinks &&
      this.cachedSegEnableWordSearch === this.commentWordSearch &&
      this.cachedSegEnableTs === this.enableTimestamps &&
      this.cachedSegMaxTs === this.maxTimestampSec) {
      return this.cachedSegResult;
    }
    const segs: RichTextSegment[] = tokenizeRichTextCached(
      this.content,
      jl,
      this.enableLinks,
      this.enableTimestamps,
      this.maxTimestampSec,
      rev,
      this.commentWordSearch
    );
    this.cachedSegContent = this.content;
    this.cachedSegRev = rev;
    this.cachedSegLinksRef = jl;
    this.cachedSegLinksLen = jl.length;
    this.cachedSegEnableLinks = this.enableLinks;
    this.cachedSegEnableWordSearch = this.commentWordSearch;
    this.cachedSegEnableTs = this.enableTimestamps;
    this.cachedSegMaxTs = this.maxTimestampSec;
    this.cachedSegResult = segs;
    return segs;
  }

  private renderMode(): RichTextRenderMode {
    return resolveRichTextRenderMode(this.prefixText, this.segments());
  }

  private plainBodyText(): string {
    const segs: RichTextSegment[] = this.segments();
    return segs.length > 0 ? segs[0].text : '';
  }

  private handleTextSizeChange(newVal: SizeOptions): void {
    if (this.overflowCheckLines <= 0 || this.onOverflowChange === undefined) {
      return;
    }
    const w: number = Number(newVal.width);
    const h: number = Number(newVal.height);
    if (!Number.isFinite(w) || w <= 1) {
      return;
    }
    const nextH: number = Number.isFinite(h) && h >= 0 ? h : 0;
    const sizeChanged: boolean =
      Math.abs(w - this.lastMeasuredWidthVp) > 0.4 ||
      Math.abs(nextH - this.lastMeasuredHeightVp) > 0.4;
    this.lastMeasuredWidthVp = w;
    this.lastMeasuredHeightVp = nextH;
    if (sizeChanged || this.lastEmittedOverflow < 0) {
      if (!this.canPossiblyOverflow(w)) {
        this.clearOverflowCheckTimer();
        this.emitOverflowState(false);
        return;
      }
      this.overflowZeroLineRetried = false;
      this.scheduleOverflowCheck(0);
    }
  }

  private handleTextSelectionChange(selectionStart: number, selectionEnd: number): void {
    if (!this.copyable) {
      return;
    }
    const active: boolean = selectionStart >= 0 && selectionEnd > selectionStart;
    if (this.onSelectionActiveChange !== undefined) {
      this.onSelectionActiveChange(active);
    }
  }

  private handleTextCopy(copied: string): void {
    if (!this.copyable) {
      return;
    }
    ClipboardLinkDetector.markSelfCopied();
    Haptics.soft();
    this.clearSelectionAndMenu();
    if (this.onCopyText !== undefined) {
      this.onCopyText(copied);
    }
  }

  private resolvedTextColor(): string {
    return this.fontColorVal !== '' ? this.fontColorVal : this.pal.fg;
  }

  private linkAccentColor(): string {
    if (this.linkColorVal !== '') {
      return this.linkColorVal;
    }
    return this.pal.accent;
  }

  private resolvedMentionColor(): string {
    if (this.mentionColorVal !== '') {
      return this.mentionColorVal;
    }
    if (this.linkColorVal !== '') {
      return this.linkColorVal;
    }
    return resolveCommentMentionColor(this.themeDark, this.pal.accent);
  }

  private wordSearchColor(): string {
    if (this.linkColorVal !== '') {
      return this.linkColorVal;
    }
    if (this.mentionColorVal !== '') {
      return this.mentionColorVal;
    }
    return this.pal.accent;
  }

  private linkSymbolOf(kind: string): Resource {
    if (kind === 'word_search') {
      return $r('sys.symbol.magnifyingglass');
    }
    if (kind === 'view_picture') {
      return $r('sys.symbol.picture_on_square');
    }
    if (kind === 'lottery') {
      return $r('sys.symbol.gift');
    }
    if (kind === 'video' || kind === 'bangumi' || kind === 'course') {
      return $r('sys.symbol.play_circle');
    }
    if (kind === 'live') {
      return $r('sys.symbol.play_video');
    }
    if (kind === 'space') {
      return $r('sys.symbol.person');
    }
    if (kind === 'article' || kind === 'opus' || kind === 'dynamic') {
      return $r('sys.symbol.doc_plaintext');
    }
    if (kind === 'upower_qa' || kind === 'upower') {
      return $r('sys.symbol.bolt_fill');
    }
    if (kind === 'music_detail') {
      return $r('sys.symbol.music_fill');
    }
    return $r('sys.symbol.link');
  }

  private triggerLinkClick(seg: RichTextSegment): void {
    const hasViewPicTarget: boolean = seg.linkKind === 'view_picture' &&
      ((seg.picUrls !== undefined && seg.picUrls.length > 0) || (seg.picRid !== undefined && seg.picRid !== ''));
    if (this.onLinkClick === undefined || (seg.url === '' && !hasViewPicTarget)) {
      return;
    }
    const item: CommentJumpLink = {
      key: seg.linkKey,
      title: seg.linkTitle,
      url: seg.url,
      kind: seg.linkKind,
      picUrls: seg.picUrls,
      picRid: seg.picRid,
      searchKeyword: seg.searchKeyword
    };
    this.onLinkClick(item);
  }

  @Builder
  private buildPlainText() {
    Text(this.plainBodyText(), { controller: this.textController })
    .fontSize(this.fontSizeVal)
    .lineHeight(this.lineHeightVal)
    .fontColor(this.resolvedTextColor())
    .halfLeading(this.halfLeadingVal)
    .maxLines(this.maxLinesVal > 0 ? this.maxLinesVal : 999)
    .textOverflow({ overflow: TextOverflow.Ellipsis })
    .wordBreak(WordBreak.BREAK_WORD)
    .width(this.fillWidth ? '100%' : undefined)
    .constraintSize(this.maxWidthVal > 0 ? { maxWidth: this.maxWidthVal } : {})
    .copyOption(this.copyable ? CopyOptions.LocalDevice : CopyOptions.None)
    .textSelectable(this.copyable ? TextSelectableMode.SELECTABLE_UNFOCUSABLE : TextSelectableMode.UNSELECTABLE)
    .caretColor(this.pal.accent)
    .selectedBackgroundColor(this.pal.accentGlow)
    .editMenuOptions(this.copyEditMenuOptions)
    .draggable(false)
    .onSizeChange((_oldVal: SizeOptions, newVal: SizeOptions) => {
      this.handleTextSizeChange(newVal);
    })
    .onTextSelectionChange((selectionStart: number, selectionEnd: number) => {
      this.handleTextSelectionChange(selectionStart, selectionEnd);
    })
    .onCopy((copied: string) => {
      this.handleTextCopy(copied);
    })
    .onTouch((ev: TouchEvent) => {
      this.handleSelectableMouseTouch(ev);
    })
    .onMouse((ev: MouseEvent) => {
      this.handleSelectableMouseEvent(ev);
    })
  }

  @Builder
  private buildRichText() {
    Text('', { controller: this.textController }) {
      if (this.prefixText !== '') {
        Span(this.prefixText)
          .fontSize(this.fontSizeVal)
          .fontWeight(this.prefixStrongBold ? FontWeight.Bold : (this.prefixBold ? FontWeight.Medium : FontWeight.Normal))
          .fontColor(this.prefixColorVal !== '' ? this.prefixColorVal : this.resolvedTextColor())
      }
      if (this.renderMode() === 'prefix_plain') {
        if (this.plainBodyText() !== '') {
          Span(this.plainBodyText())
            .fontSize(this.fontSizeVal)
            .fontColor(this.resolvedTextColor())
        }
      } else {
        ForEach(this.segments(), (seg: RichTextSegment) => {
          if (seg.segKind === 'emote' && seg.url !== '') {
            ImageSpan(seg.url)
              .width(seg.large ? (this.fontSizeVal + 14) : (this.fontSizeVal + 6))
              .height(seg.large ? (this.fontSizeVal + 14) : (this.fontSizeVal + 6))
              .objectFit(ImageFit.Contain)
              .verticalAlign(ImageSpanAlignment.CENTER)
              .margin({ left: 1.5, right: 1.5 })
          } else if (seg.segKind === 'link_icon') {
            SymbolSpan(this.linkSymbolOf(seg.linkKind))
              .fontSize(seg.linkKind === 'word_search' ? Math.max(10.5, this.fontSizeVal - 2) : Math.max(12, this.fontSizeVal - 0.5))
              .fontColor([seg.linkKind === 'word_search' ? this.wordSearchColor() : this.linkAccentColor()])
          } else if (seg.segKind === 'link_text' && shouldBindRichTextLinkClick(this.clickableLinks, this.onLinkClick !== undefined)) {
            Span(seg.text)
              .fontSize(this.fontSizeVal)
              .fontWeight(FontWeight.Medium)
              .fontColor(seg.linkKind === 'word_search' ? this.wordSearchColor() : this.linkAccentColor())
              .decoration((this.underlineLinks && seg.linkKind !== 'word_search')
                ? { type: TextDecorationType.Underline, color: this.linkAccentColor() }
                : { type: TextDecorationType.None })
              .onClick(() => {
                this.triggerLinkClick(seg);
              })
          } else if (seg.segKind === 'link_text') {
            Span(seg.text)
              .fontSize(this.fontSizeVal)
              .fontWeight(FontWeight.Medium)
              .fontColor(seg.linkKind === 'word_search' ? this.wordSearchColor() : this.linkAccentColor())
              .decoration((this.underlineLinks && seg.linkKind !== 'word_search')
                ? { type: TextDecorationType.Underline, color: this.linkAccentColor() }
                : { type: TextDecorationType.None })
          } else if (seg.segKind === 'mention_text' && shouldBindRichTextMentionClick(this.clickableMentions, this.onLinkClick !== undefined)) {
            Span(seg.text)
              .fontSize(this.fontSizeVal)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.resolvedMentionColor())
              .onClick(() => {
                this.triggerLinkClick(seg);
              })
          } else if (seg.segKind === 'mention_text') {
            Span(seg.text)
              .fontSize(this.fontSizeVal)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.resolvedMentionColor())
          } else if (seg.segKind === 'time_text' && this.onTimestampClick !== undefined && seg.timeSec >= 0) {
            Span(seg.text)
              .fontSize(this.fontSizeVal)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.linkAccentColor())
              .decoration({ type: TextDecorationType.Underline, color: this.linkAccentColor() })
              .onClick(() => {
                if (this.onTimestampClick !== undefined) {
                  this.onTimestampClick(seg.timeSec, seg.linkTitle);
                }
              })
          } else if (seg.segKind === 'time_text') {
            Span(seg.text)
              .fontSize(this.fontSizeVal)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.linkAccentColor())
          } else {
            Span(seg.text)
              .fontSize(this.fontSizeVal)
              .fontColor(this.resolvedTextColor())
          }
        }, (seg: RichTextSegment, idx: number) => idx + '_' + seg.segKind + '_' + seg.linkKind + '_' + seg.timeSec + '_' + seg.text + '_' + seg.url + '_' + (this.themeDark ? 'd' : 'l') + '_' + this.accentRev + '_' + this.resolvedMentionColor() + '_' + (this.clickableLinks ? '1' : '0') + (this.clickableMentions ? '1' : '0'))
      }
    }
    .fontSize(this.fontSizeVal)
    .lineHeight(this.lineHeightVal)
    .halfLeading(this.halfLeadingVal)
    .maxLines(this.maxLinesVal > 0 ? this.maxLinesVal : 999)
    .textOverflow({ overflow: TextOverflow.Ellipsis })
    .wordBreak(WordBreak.BREAK_WORD)
    .width(this.fillWidth ? '100%' : undefined)
    .constraintSize(this.maxWidthVal > 0 ? { maxWidth: this.maxWidthVal } : {})
    .copyOption(this.copyable ? CopyOptions.LocalDevice : CopyOptions.None)
    .textSelectable(this.copyable ? TextSelectableMode.SELECTABLE_UNFOCUSABLE : TextSelectableMode.UNSELECTABLE)
    .caretColor(this.pal.accent)
    .selectedBackgroundColor(this.pal.accentGlow)
    .editMenuOptions(this.copyEditMenuOptions)
    .draggable(false)
    .onSizeChange((_oldVal: SizeOptions, newVal: SizeOptions) => {
      this.handleTextSizeChange(newVal);
    })
    .onTextSelectionChange((selectionStart: number, selectionEnd: number) => {
      this.handleTextSelectionChange(selectionStart, selectionEnd);
    })
    .onCopy((copied: string) => {
      this.handleTextCopy(copied);
    })
    .onTouch((ev: TouchEvent) => {
      this.handleSelectableMouseTouch(ev);
    })
    .onMouse((ev: MouseEvent) => {
      this.handleSelectableMouseEvent(ev);
    })
  }

  build() {
    if (this.renderMode() === 'plain') {
      this.buildPlainText()
    } else {
      this.buildRichText()
    }
  }
}

/**
 * 可嵌入评论 / 动态 / 直播 / 私信输入区的 B 站表情快捷选择面板。
 */
@Component
export struct EmotePickerBar {
  onPick: (token: string) => void = () => {};
  @StorageLink('emoteMapRev') @Watch('onEmoteRevChange') emoteMapRev: number = 0;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @State private packages: EmotePackage[] = BiliEmoteApi.getPackages();
  @State private activePkgIdx: number = 0;

  aboutToAppear(): void {
    EmoteImageCache.prefetchEmotes(this.activeEmotes());
    void BiliEmoteApi.ensureRemoteLoaded().then((pkgs: EmotePackage[]) => {
      if (pkgs.length > 0) {
        this.packages = pkgs;
        EmoteImageCache.prefetchEmotes(this.activeEmotes());
      }
    });
  }

  private onEmoteRevChange(): void {
    const pkgs: EmotePackage[] = BiliEmoteApi.getPackages();
    if (pkgs.length > 0) {
      this.packages = pkgs;
      EmoteImageCache.prefetchEmotes(this.activeEmotes());
    }
  }

  private activeEmotes(): EmoteItem[] {
    const idx: number = Math.max(0, Math.min(this.packages.length - 1, this.activePkgIdx));
    return this.packages.length > 0 ? this.packages[idx].emotes : [];
  }

  private activePkgId(): number {
    const idx: number = Math.max(0, Math.min(this.packages.length - 1, this.activePkgIdx));
    return this.packages.length > 0 ? this.packages[idx].id : 0;
  }

  build() {
    Column({ space: 8 }) {
      // 表情包分组切换
      Scroll() {
        Row({ space: 6 }) {
          ForEach(this.packages, (pkg: EmotePackage, idx: number) => {
            Text(pkg.name)
              .fontSize(11)
              .fontWeight(this.activePkgIdx === idx ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.activePkgIdx === idx ? this.pal.accentInk : this.pal.dim)
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.activePkgIdx === idx ? this.pal.accent : this.pal.surface2)
              .onClick(() => {
                Haptics.tick();
                this.activePkgIdx = idx;
                EmoteImageCache.prefetchEmotes(this.activeEmotes());
              })
          }, (pkg: EmotePackage, idx: number) => pkg.id + '_' + idx)
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')

      // 表情网格（紧凑横滑/多行）
      Scroll() {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.activeEmotes(), (em: EmoteItem) => {
            Column({ space: 2 }) {
              Image(em.url)
                .width(28)
                .height(28)
                .objectFit(ImageFit.Contain)
            }
            .width(42)
            .height(40)
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            .borderRadius(8)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.90 })
            .onClick(() => {
              Haptics.tick();
              this.onPick(em.text);
            })
          }, (em: EmoteItem) => String(this.activePkgId()) + '_' + em.text)
        }
        .width('100%')
      }
      .width('100%')
      .constraintSize({ maxHeight: 132 })
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .padding(10)
    .borderRadius(Tokens.rMd)
    .backgroundColor(this.pal.surface2)
  }
}

/**
 * 评论多空降时间点快捷跳转栏：
 * - 单时间点展示简洁「空降至 mm:ss」胶囊；
 * - 多时间点（如 0:00-2:03 概览、2:03-3:40 头皮检测 等章节列表）展示可横滑胶囊列表，支持标签摘要与当前已跳中状态高亮。
 */
@Component
export struct CommentTimestampBar {
  @Prop content: string = '';
  @Prop maxDurationSec: number = 0;
  @Prop compact: boolean = false;
  @Prop @Watch('onExternalActiveChange') externalActiveSec: number = -1;
  onJump: (sec: number, label: string) => void = () => {};

  @State private lastJumpedSec: number = -1;
  @State private barViewportW: number = 0;
  @State private barContentW: number = 0;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  private readonly barScroller: Scroller = new Scroller();
  private cachedPointsKey: string = '';
  private cachedPoints: CommentTimestampPoint[] = [];

  aboutToAppear(): void {
    if (this.externalActiveSec >= 0) {
      this.lastJumpedSec = this.externalActiveSec;
    }
  }

  private onExternalActiveChange(): void {
    this.lastJumpedSec = this.externalActiveSec;
  }

  private points(): CommentTimestampPoint[] {
    const key: string = String(this.maxDurationSec) + '|' + this.content;
    if (this.cachedPointsKey === key) {
      return this.cachedPoints;
    }
    this.cachedPointsKey = key;
    this.cachedPoints = Format.extractTimestamps(this.content, this.maxDurationSec);
    return this.cachedPoints;
  }

  private canScrollHoriz(): boolean {
    if (this.barViewportW > 1 && this.barContentW > 1) {
      return this.barContentW > (this.barViewportW + 2);
    }
    return this.points().length > 2;
  }

  private judgeBarPan(event: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult {
    if (!current.isBuiltIn() || current.getType() !== GestureControl.GestureType.PAN_GESTURE) {
      return GestureJudgeResult.CONTINUE;
    }
    if (!this.canScrollHoriz()) {
      return GestureJudgeResult.REJECT;
    }
    const panEvt: PanGestureEvent = event as PanGestureEvent;
    const dx: number = Number.isFinite(panEvt.offsetX) ? panEvt.offsetX : 0;
    const dy: number = Number.isFinite(panEvt.offsetY) ? panEvt.offsetY : 0;
    const vx: number = Number.isFinite(panEvt.velocityX) ? panEvt.velocityX : 0;
    const vy: number = Number.isFinite(panEvt.velocityY) ? panEvt.velocityY : 0;
    const absX: number = Math.abs(dx);
    const absY: number = Math.abs(dy);
    if (absY > 0 && absX < absY * 1.15) {
      return GestureJudgeResult.REJECT;
    }
    if (absX === 0 && absY === 0 && Math.abs(vy) > 0 && Math.abs(vx) < Math.abs(vy) * 1.15) {
      return GestureJudgeResult.REJECT;
    }
    let atStart: boolean = false;
    let atEnd: boolean = false;
    const targetInfo: EventTargetInfo = current.getEventTargetInfo();
    if (targetInfo instanceof ScrollableTargetInfo) {
      atStart = targetInfo.isBegin();
      atEnd = targetInfo.isEnd();
    } else {
      try {
        const curX: number = this.barScroller.currentOffset().xOffset;
        atStart = !Number.isFinite(curX) || curX <= 1;
        atEnd = this.barScroller.isAtEnd();
      } catch (_e) {
        atStart = true;
      }
    }
    if (atStart && atEnd) {
      return GestureJudgeResult.REJECT;
    }
    const dirX: number = absX > 0.5 ? dx : vx;
    if (atStart && dirX > 0) {
      return GestureJudgeResult.REJECT;
    }
    if (atEnd && dirX < 0) {
      return GestureJudgeResult.REJECT;
    }
    return GestureJudgeResult.CONTINUE;
  }

  private accentColor(): string {
    return this.pal.accent;
  }

  private accentSoftColor(): string {
    return this.pal.accentSoft;
  }

  build() {
    Column() {
      if (this.points().length === 1) {
        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.play_circle'))
            .fontSize(this.compact ? 11 : 12)
            .fontColor([this.lastJumpedSec === this.points()[0].sec ? this.pal.accentInk : this.accentColor()])
          Text('空降至 ' + Format.duration(this.points()[0].sec))
            .fontSize(this.compact ? 10.5 : 11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.lastJumpedSec === this.points()[0].sec ? this.pal.accentInk : this.accentColor())
        }
        .id('comment_ts_single_pill')
        .padding({ left: 8, right: 9, top: 3.5, bottom: 3.5 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.lastJumpedSec === this.points()[0].sec ? this.accentColor() : this.accentSoftColor())
        .alignItems(VerticalAlign.Center)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .onClick(() => {
          const pt: CommentTimestampPoint = this.points()[0];
          this.lastJumpedSec = pt.sec;
          this.onJump(pt.sec, pt.label);
        })
      } else if (this.points().length > 1) {
        Row({ space: 6 }) {
          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.play_circle'))
              .fontSize(this.compact ? 10.5 : 11.5)
              .fontColor([this.accentColor()])
            Text('空降 ' + this.points().length)
              .fontSize(this.compact ? 10 : 10.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.dim)
              .maxLines(1)
          }
          .alignItems(VerticalAlign.Center)
          .flexShrink(0)

          Scroll(this.barScroller) {
            Row({ space: 6 }) {
              ForEach(this.points(), (pt: CommentTimestampPoint, idx: number) => {
                Row({ space: 3 }) {
                  Text(Format.duration(pt.sec))
                    .fontSize(this.compact ? 10.5 : 11)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.lastJumpedSec === pt.sec ? this.pal.accentInk : this.accentColor())
                    .maxLines(1)
                  if (pt.label !== '') {
                    Text(pt.label)
                      .fontSize(this.compact ? 10 : 10.5)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.lastJumpedSec === pt.sec ? this.pal.accentInk : this.pal.fg)
                      .opacity(this.lastJumpedSec === pt.sec ? 0.96 : 0.85)
                      .maxLines(1)
                  }
                }
                .id('comment_ts_pill_' + idx)
                .padding({ left: 8, right: 8, top: 3.5, bottom: 3.5 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.lastJumpedSec === pt.sec ? this.accentColor() : this.accentSoftColor())
                .alignItems(VerticalAlign.Center)
                .flexShrink(0)
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                .onClick(() => {
                  this.lastJumpedSec = pt.sec;
                  this.onJump(pt.sec, pt.label);
                })
              }, (pt: CommentTimestampPoint, idx: number) => idx + '_' + pt.sec + '_' + pt.label + '_' + (this.lastJumpedSec === pt.sec ? '1' : '0') + '_' + (this.themeDark ? 'd' : 'l') + '_' + this.accentRev)
            }
            .alignItems(VerticalAlign.Center)
            .onSizeChange((_oldVal: SizeOptions, newVal: SizeOptions) => {
              const w: number = Number(newVal.width ?? 0);
              if (Number.isFinite(w) && w > 1 && Math.abs(w - this.barContentW) > 0.5) {
                this.barContentW = w;
              }
            })
          }
          .scrollable(this.canScrollHoriz() ? ScrollDirection.Horizontal : ScrollDirection.None)
          .enableScrollInteraction(this.canScrollHoriz())
          .align(Alignment.Start)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.None)
          .nestedScroll({
            scrollForward: NestedScrollMode.SELF_FIRST,
            scrollBackward: NestedScrollMode.SELF_FIRST
          })
          .onSizeChange((_oldVal: SizeOptions, newVal: SizeOptions) => {
            const w: number = Number(newVal.width ?? 0);
            if (Number.isFinite(w) && w > 1 && Math.abs(w - this.barViewportW) > 0.5) {
              this.barViewportW = w;
            }
          })
          .onGestureRecognizerJudgeBegin((event: BaseGestureEvent, current: GestureRecognizer): GestureJudgeResult => {
            return this.judgeBarPan(event, current);
          })
          .layoutWeight(1)
        }
        .id('comment_ts_multi_bar')
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
