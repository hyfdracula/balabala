import { BiliEmoteApi } from '../core/api/BiliEmoteApi';
import { EmoteImageCache } from '../core/storage/EmoteImageCache';
import {
  ActiveMentionSpanQuery,
  EditorMentionHighlightRange,
  findActiveMentionAtCaret,
  findEditorMentionHighlightRanges,
  normalizeMentionUname,
  resolveCommentMentionColor
} from './CommentMentionHelper';
import {
  classifyExternalDraftChange,
  computeClampedCaretOffset,
  computeEditorSpansLength,
  EmoteInputPart,
  EmoteInputSpanLike,
  EmoteTextMatch,
  extractAppendedDraftSuffix,
  findInlineEmoteMatchesInText,
  normalizeEmoteSourceKey,
  parseEmoteInputParts,
  resolveEmoteSpanSizeVp,
  serializeEmoteInputSpans
} from './EmoteInputCodec';
import { Format } from './Format';
import { KeyboardShortcuts } from './KeyboardShortcuts';
import { Motion } from './Motion';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { ThemePalette, Tokens } from './Tokens';

interface PendingEmoteInsert {
  token: string;
  explicitUrl: string;
}

/**
 * 富文本表情输入框控制器：
 * - 允许同页面的 `EmotePickerBar` / `LiveEmotePickerBar` 直接在当前光标处插入表情图片 Span；
 * - 组件尚未 `onReady` 或短暂重建时自动缓存待插入队列并在就绪后顺序回放；
 * - 提供 `stopEditing()` 在展开表情面板前平滑收起软键盘，避免 API 26 弹窗视口裁剪底部输入栏。
 */
export class EmoteRichInputController {
  private bindSeq: number = 0;
  private activeBindId: number = 0;
  private insertHandler: ((token: string, explicitUrl: string) => void) | null = null;
  private clearHandler: (() => void) | null = null;
  private stopEditingHandler: (() => void) | null = null;
  private insertMentionHandler: ((uname: string, replaceStart: number, replaceEnd: number) => void) | null = null;
  private insertTextHandler: ((text: string) => void) | null = null;
  private pendingInserts: PendingEmoteInsert[] = [];

  attach(
    onInsert: (token: string, explicitUrl: string) => void,
    onClear: () => void,
    onStopEditing?: () => void,
    onInsertMention?: (uname: string, replaceStart: number, replaceEnd: number) => void,
    onInsertText?: (text: string) => void
  ): number {
    this.bindSeq += 1;
    const id: number = this.bindSeq;
    this.activeBindId = id;
    this.insertHandler = onInsert;
    this.clearHandler = onClear;
    this.stopEditingHandler = onStopEditing ?? null;
    this.insertMentionHandler = onInsertMention ?? null;
    this.insertTextHandler = onInsertText ?? null;
    if (this.pendingInserts.length > 0) {
      const queued: PendingEmoteInsert[] = this.pendingInserts.slice();
      this.pendingInserts = [];
      for (let i = 0; i < queued.length; i++) {
        onInsert(queued[i].token, queued[i].explicitUrl);
      }
    }
    return id;
  }

  detach(bindId: number): void {
    if (this.activeBindId !== bindId) {
      return;
    }
    this.insertHandler = null;
    this.clearHandler = null;
    this.stopEditingHandler = null;
    this.insertMentionHandler = null;
    this.insertTextHandler = null;
  }

  stopEditing(): void {
    if (this.stopEditingHandler !== null) {
      this.stopEditingHandler();
    }
  }

  insertEmote(token: string, explicitUrl: string = ''): void {
    const clean: string = token.trim();
    if (clean === '') {
      return;
    }
    if (this.insertHandler !== null) {
      this.insertHandler(clean, explicitUrl);
    } else if (this.pendingInserts.length < 32) {
      this.pendingInserts.push({ token: clean, explicitUrl: explicitUrl });
    }
  }

  /** 在当前光标处（或替换正在输入的 `@查询词` 区间）插入蓝字高亮的 `@用户名 `。 */
  insertMention(uname: string, replaceStart: number = -1, replaceEnd: number = -1): void {
    const clean: string = normalizeMentionUname(uname);
    if (clean === '') {
      return;
    }
    if (this.insertMentionHandler !== null) {
      this.insertMentionHandler(clean, replaceStart, replaceEnd);
    }
  }

  /** 在当前光标处插入普通文本片段（如点击 `@` 按钮插入 `@` 并立即触发候选联想）。 */
  insertText(text: string): void {
    if (text === '') {
      return;
    }
    if (this.insertTextHandler !== null) {
      this.insertTextHandler(text);
    }
  }

  clear(): void {
    this.pendingInserts = [];
    if (this.clearHandler !== null) {
      this.clearHandler();
    }
  }
}

function isImageSpanResult(span: RichEditorImageSpanResult | RichEditorTextSpanResult): boolean {
  const img: RichEditorImageSpanResult = span as RichEditorImageSpanResult;
  return img.imageStyle !== undefined || img.valueResourceStr !== undefined || img.valuePixelMap !== undefined;
}

function toSpanLike(span: RichEditorImageSpanResult | RichEditorTextSpanResult, clipToOffset: boolean): EmoteInputSpanLike {
  if (isImageSpanResult(span)) {
    const img: RichEditorImageSpanResult = span as RichEditorImageSpanResult;
    const src: string = typeof img.valueResourceStr === 'string' ? img.valueResourceStr : '';
    return { isImage: true, textValue: '', imageSource: src };
  }
  const txt: RichEditorTextSpanResult = span as RichEditorTextSpanResult;
  const fullVal: string = typeof txt.value === 'string' ? txt.value : '';
  if (clipToOffset && txt.offsetInSpan !== undefined && txt.offsetInSpan.length >= 2) {
    const s: number = Math.max(0, Math.min(fullVal.length, txt.offsetInSpan[0]));
    const e: number = Math.max(s, Math.min(fullVal.length, txt.offsetInSpan[1]));
    return { isImage: false, textValue: fullVal.substring(s, e), imageSource: '' };
  }
  return { isImage: false, textValue: fullVal, imageSource: '' };
}

/**
 * 支持 B 站内联表情图片实时渲染的通用富文本输入框（基于 ArkUI `RichEditor`）：
 * - 选择表情面板项或粘贴 `[doge]` 等合法表情码时，输入框内直接渲染表情图片 Span（退格一键整删）；
 * - 实时无损序列化回 B 站标准 `[表情码]` 协议草稿，保障评论 / 楼中楼 / 动态 / 转发 / 专栏 / 私信 / 直播弹幕发送链路准确提交；
 * - 通过 `EmoteImageCache` 本地 `file://` 沙箱图片接入 `addImageSpan`，遵循官方非阻塞铁律，杜绝弱网卡顿；
 * - 内置 `clearEpoch` 异步插图代次守卫，防止冷下载表情在发送清空或草稿切换后倒灌旧表情；
 * - 复制/剪切自动还原为 `[表情码]` 纯文本，完整适配深浅色切换、单/多行、回车发送与键盘快捷键聚焦上报。
 */
@Component
export struct EmoteRichInput {
  @Prop @Watch('onTextPropChange') text: string = '';
  @Prop placeholder: string = '';
  @Prop inputId: string = '';
  @Prop singleLineMode: boolean = false;
  @Prop minHeightVal: number = 38;
  @Prop maxHeightVal: number = 108;
  @Prop fixedHeightVal: number = 0;
  @Prop @Watch('onThemeOrStyleChange') fontSizeVal: number = Tokens.fsBody;
  @Prop @Watch('onThemeOrStyleChange') fontColorVal: ResourceColor = '';
  @Prop placeholderColorVal: ResourceColor = '';
  @Prop bgColorVal: ResourceColor = '';
  @Prop borderRadiusVal: number = 19;
  @Prop borderOpts: BorderOptions = { width: 0, color: Color.Transparent };
  @Prop padLeft: number = 14;
  @Prop padRight: number = 14;
  @Prop padTop: number = 9;
  @Prop padBottom: number = 9;
  @Prop enterKey: EnterKeyType = EnterKeyType.NEW_LINE;
  @Prop autoFocus: boolean = false;
  @Prop enableEmoteImages: boolean = true;
  @Prop enableMentionHighlight: boolean = false;
  @Prop @Watch('onMentionNamesChange') mentionNames: string[] = [];
  @Prop @Watch('onExtraEmotesChange') extraEmoteUrls: Record<string, string> = {};

  inputController?: EmoteRichInputController;
  onDraftChange: (v: string) => void = () => {};
  onSubmitInput: (enterKey: EnterKeyType) => void = () => {};
  onInputFocus?: () => void;
  onInputBlur?: () => void;
  onMentionQueryChange?: (query: ActiveMentionSpanQuery | null) => void;

  @StorageLink('themeDark') @Watch('onThemeOrStyleChange') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) @Watch('onThemeOrStyleChange') pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') @Watch('onThemeOrStyleChange') accentRev: number = 0;
  @StorageLink('emoteMapRev') @Watch('onEmoteMapRevChange') emoteMapRev: number = 0;

  private readonly richCtrl: RichEditorController = new RichEditorController();
  private readonly richOptions: RichEditorOptions = { controller: this.richCtrl };
  private readonly inputFocusToken: string = KeyboardShortcuts.allocId('emote_rich_input');
  private bindId: number = 0;
  private editorReady: boolean = false;
  private disposed: boolean = false;
  private isProgrammaticEdit: boolean = false;
  private lastSyncedText: string = '';
  private lastCaretOffset: number = -1;
  private insertChain: Promise<void> = Promise.resolve();
  private insertQueueDepth: number = 0;
  private renderSeq: number = 0;
  private clearEpoch: number = 0;
  private pendingReadyInserts: PendingEmoteInsert[] = [];
  private lastMentionHighlightSig: string = '';
  private lastEmittedMentionQuerySig: string = '';

  aboutToAppear(): void {
    this.disposed = false;
    if (this.inputController !== undefined) {
      this.bindId = this.inputController.attach(
        (token: string, explicitUrl: string) => {
          this.handleInsertEmote(token, explicitUrl);
        },
        () => {
          this.clearEditorNow();
        },
        () => {
          if (this.editorReady) {
            try {
              this.richCtrl.stopEditing();
            } catch (_e) {
            }
          }
        },
        (uname: string, replaceStart: number, replaceEnd: number) => {
          this.handleInsertMention(uname, replaceStart, replaceEnd);
        },
        (plainText: string) => {
          this.handleInsertPlainText(plainText);
        }
      );
    }
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.editorReady = false;
    this.renderSeq += 1;
    this.clearEpoch += 1;
    this.pendingReadyInserts = [];
    KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
    Motion.endTransitionPriority('rich_input_ime');
    if (this.inputController !== undefined && this.bindId > 0) {
      this.inputController.detach(this.bindId);
    }
  }

  private resolvedFontColor(): ResourceColor {
    return this.fontColorVal !== '' ? this.fontColorVal : this.pal.fg;
  }

  private resolvedPlaceholderColor(): ResourceColor {
    return this.placeholderColorVal !== '' ? this.placeholderColorVal : this.pal.dim2;
  }

  private resolvedBgColor(): ResourceColor {
    return this.bgColorVal !== '' ? this.bgColorVal : this.pal.surface2;
  }

  private resolvedLineHeight(): number {
    return Math.round(Math.max(18, this.fontSizeVal + 6));
  }

  private buildTextStyle(): RichEditorTextStyle {
    return {
      fontColor: this.resolvedFontColor(),
      fontSize: this.fontSizeVal,
      fontWeight: FontWeight.Normal,
      lineHeight: this.resolvedLineHeight(),
      halfLeading: true
    };
  }

  private buildMentionTextStyle(): RichEditorTextStyle {
    return {
      fontColor: resolveCommentMentionColor(this.themeDark, this.pal.accent),
      fontSize: this.fontSizeVal,
      fontWeight: FontWeight.Medium,
      lineHeight: this.resolvedLineHeight(),
      halfLeading: true
    };
  }

  private buildImageStyle(large: boolean): RichEditorImageSpanStyle {
    const sz: number = resolveEmoteSpanSizeVp(this.fontSizeVal, large, this.singleLineMode);
    const dim: Dimension = `${sz}vp`;
    return {
      size: [dim, dim],
      verticalAlign: ImageSpanAlignment.CENTER,
      objectFit: ImageFit.Contain,
      layoutStyle: {
        margin: { left: 1.5, right: 1.5 }
      }
    };
  }

  private lookupEmoteUrl(token: string): string {
    if (!this.enableEmoteImages) {
      return '';
    }
    const extraHit: string | undefined = this.extraEmoteUrls[token];
    if (extraHit !== undefined && extraHit !== '') {
      return normalizeEmoteSourceKey(extraHit);
    }
    return BiliEmoteApi.lookupUrl(token);
  }

  private lookupExtraTokenByUrl(normUrl: string): string {
    if (normUrl === '') {
      return '';
    }
    const keys: string[] = Object.keys(this.extraEmoteUrls);
    for (let i = 0; i < keys.length; i++) {
      const k: string = keys[i];
      if (normalizeEmoteSourceKey(this.extraEmoteUrls[k]) === normUrl) {
        return k;
      }
    }
    return '';
  }

  private resolveTokenFromImageSource(src: string): string {
    return EmoteImageCache.resolveTokenBySource(src, (norm: string): string => {
      const extraTok: string = this.lookupExtraTokenByUrl(norm);
      if (extraTok !== '') {
        return extraTok;
      }
      return BiliEmoteApi.lookupTokenByUrl(norm);
    });
  }

  private applyTypingStyle(): void {
    if (!this.editorReady) {
      return;
    }
    try {
      this.richCtrl.setTypingStyle(this.buildTextStyle());
    } catch (_e) {
    }
  }

  private onThemeOrStyleChange(): void {
    if (!this.editorReady) {
      return;
    }
    this.lastMentionHighlightSig = '';
    this.applyTypingStyle();
    try {
      const spans = this.richCtrl.getSpans();
      if (spans !== undefined && spans.length > 0) {
        this.richCtrl.updateSpanStyle({
          start: 0,
          end: -1,
          textStyle: this.buildTextStyle()
        });
      }
    } catch (_e) {
    }
    if (this.enableMentionHighlight && !this.hasActiveImePreview()) {
      this.syncMentionSpanStyles(true);
    }
  }

  private onMentionNamesChange(): void {
    if (!this.enableMentionHighlight || !this.editorReady || this.disposed) {
      return;
    }
    if (!this.hasActiveImePreview()) {
      this.syncMentionSpanStyles(false);
    }
  }

  private emitMentionQueryIfChanged(caretOverride: number = -1): void {
    if (this.onMentionQueryChange === undefined || !this.editorReady || this.disposed) {
      return;
    }
    let caret: number = caretOverride;
    if (caret < 0) {
      try {
        if (this.richCtrl.isEditing()) {
          caret = this.richCtrl.getCaretOffset();
        } else {
          caret = this.lastCaretOffset;
        }
      } catch (_e) {
        caret = this.lastCaretOffset;
      }
    }
    const q: ActiveMentionSpanQuery | null = findActiveMentionAtCaret(this.readAllSpanLikes(), caret);
    const sig: string = q === null ? '' : (String(q.replaceStart) + ':' + String(q.replaceEnd) + ':' + q.query);
    if (sig !== this.lastEmittedMentionQuerySig) {
      this.lastEmittedMentionQuerySig = sig;
      this.onMentionQueryChange(q);
    }
  }

  private syncMentionSpanStyles(force: boolean = false): void {
    if (!this.enableMentionHighlight || !this.editorReady || this.disposed || this.isProgrammaticEdit) {
      return;
    }
    const spans: EmoteInputSpanLike[] = this.readAllSpanLikes();
    if (spans.length === 0) {
      this.lastMentionHighlightSig = '';
      return;
    }
    const ranges: EditorMentionHighlightRange[] = findEditorMentionHighlightRanges(spans, this.mentionNames);
    let rangeSig: string = '';
    for (let i = 0; i < ranges.length; i++) {
      rangeSig += String(ranges[i].start) + '-' + String(ranges[i].end) + ',';
    }
    const mentionColor: string = resolveCommentMentionColor(this.themeDark, this.pal.accent);
    const sig: string = (this.themeDark ? 'd' : 'l') + '|' + mentionColor + '|' + String(this.fontSizeVal) + '|' +
      String(computeEditorSpansLength(spans)) + '|' + rangeSig;
    if (!force && sig === this.lastMentionHighlightSig) {
      return;
    }
    this.lastMentionHighlightSig = sig;
    this.isProgrammaticEdit = true;
    try {
      this.richCtrl.updateSpanStyle({
        start: 0,
        end: -1,
        textStyle: this.buildTextStyle()
      });
      if (ranges.length > 0) {
        const mentionStyle: RichEditorTextStyle = this.buildMentionTextStyle();
        for (let i = 0; i < ranges.length; i++) {
          this.richCtrl.updateSpanStyle({
            start: ranges[i].start,
            end: ranges[i].end,
            textStyle: mentionStyle
          });
        }
      }
      this.applyTypingStyle();
    } catch (_e) {
    } finally {
      this.isProgrammaticEdit = false;
    }
  }

  private handleInsertMention(rawUname: string, replaceStart: number, replaceEnd: number): void {
    const cleanName: string = normalizeMentionUname(rawUname);
    if (cleanName === '' || this.disposed || !this.editorReady) {
      return;
    }
    const totalLen: number = this.currentTotalLength();
    const mentionToken: string = '@' + cleanName;
    this.isProgrammaticEdit = true;
    try {
      let insertOffset: number;
      if (replaceStart >= 0 && replaceEnd >= replaceStart && replaceEnd <= totalLen) {
        if (replaceEnd > replaceStart) {
          this.richCtrl.deleteSpans({ start: replaceStart, end: replaceEnd });
        }
        insertOffset = replaceStart;
      } else {
        insertOffset = this.resolveInsertOffset();
      }
      this.richCtrl.addTextSpan(mentionToken, {
        offset: insertOffset,
        style: this.enableMentionHighlight ? this.buildMentionTextStyle() : this.buildTextStyle()
      });
      this.richCtrl.addTextSpan(' ', {
        offset: insertOffset + mentionToken.length,
        style: this.buildTextStyle()
      });
      const nextCaret: number = insertOffset + mentionToken.length + 1;
      this.lastCaretOffset = nextCaret;
      if (this.richCtrl.isEditing()) {
        this.richCtrl.setCaretOffset(nextCaret);
      }
      this.applyTypingStyle();
    } catch (_e) {
    } finally {
      this.isProgrammaticEdit = false;
    }
    this.lastMentionHighlightSig = '';
    this.syncDraftFromEditor();
    this.emitMentionQueryIfChanged(this.lastCaretOffset);
  }

  private handleInsertPlainText(rawText: string): void {
    if (rawText === '' || this.disposed || !this.editorReady) {
      return;
    }
    this.isProgrammaticEdit = true;
    try {
      const offset: number = this.resolveInsertOffset();
      this.richCtrl.addTextSpan(rawText, {
        offset: offset,
        style: this.buildTextStyle()
      });
      const nextCaret: number = offset + rawText.length;
      this.lastCaretOffset = nextCaret;
      if (this.richCtrl.isEditing()) {
        this.richCtrl.setCaretOffset(nextCaret);
      }
      this.applyTypingStyle();
    } catch (_e) {
    } finally {
      this.isProgrammaticEdit = false;
    }
    this.syncDraftFromEditor();
    this.emitMentionQueryIfChanged(this.lastCaretOffset);
  }

  private onEmoteMapRevChange(): void {
    if (!this.editorReady || this.disposed) {
      return;
    }
    if (!this.hasActiveImePreview()) {
      this.tryUpgradeInlineEmoteTokens();
    }
  }

  private onExtraEmotesChange(): void {
    if (!this.editorReady || this.disposed || !this.enableEmoteImages) {
      return;
    }
    if (!this.hasActiveImePreview()) {
      this.tryUpgradeInlineEmoteTokens();
    }
  }

  private readAllSpanLikes(): EmoteInputSpanLike[] {
    if (!this.editorReady) {
      return [];
    }
    try {
      const raw = this.richCtrl.getSpans();
      if (raw === undefined || raw.length === 0) {
        return [];
      }
      const out: EmoteInputSpanLike[] = [];
      for (let i = 0; i < raw.length; i++) {
        out.push(toSpanLike(raw[i], false));
      }
      return out;
    } catch (_e) {
      return [];
    }
  }

  private currentTotalLength(): number {
    return computeEditorSpansLength(this.readAllSpanLikes());
  }

  private serializeCurrentEditor(): string {
    const likes: EmoteInputSpanLike[] = this.readAllSpanLikes();
    return serializeEmoteInputSpans(likes, (src: string): string => this.resolveTokenFromImageSource(src));
  }

  private syncDraftFromEditor(): string {
    const serialized: string = this.serializeCurrentEditor();
    if (serialized !== this.lastSyncedText) {
      this.lastSyncedText = serialized;
      this.onDraftChange(serialized);
    }
    return serialized;
  }

  private hasActiveImePreview(): boolean {
    if (!this.editorReady) {
      return false;
    }
    try {
      const pv: PreviewText = this.richCtrl.getPreviewText();
      return pv !== undefined && pv.value !== undefined && pv.value !== '';
    } catch (_e) {
      return false;
    }
  }

  private resolveInsertOffset(): number {
    const totalLen: number = this.currentTotalLength();
    let isEditing: boolean = false;
    let reported: number = -1;
    try {
      isEditing = this.richCtrl.isEditing();
      if (isEditing) {
        const sel: RichEditorSelection = this.richCtrl.getSelection();
        if (sel !== undefined && sel.selection !== undefined && sel.selection.length >= 2) {
          const s: number = sel.selection[0];
          const e: number = sel.selection[1];
          if (s >= 0 && e > s) {
            this.richCtrl.deleteSpans({ start: s, end: e });
            this.lastCaretOffset = s;
            return s;
          }
        }
        reported = this.richCtrl.getCaretOffset();
      }
    } catch (_e) {
    }
    return computeClampedCaretOffset(isEditing, reported, this.lastCaretOffset, totalLen);
  }

  private insertSpanAtCaret(token: string, imageUri: string, large: boolean): void {
    if (this.disposed || !this.editorReady) {
      return;
    }
    this.isProgrammaticEdit = true;
    try {
      const offset: number = this.resolveInsertOffset();
      if (imageUri !== '') {
        this.richCtrl.addImageSpan(imageUri, {
          offset: offset,
          imageStyle: this.buildImageStyle(large)
        });
        const nextCaret: number = offset + 1;
        this.lastCaretOffset = nextCaret;
        if (this.richCtrl.isEditing()) {
          this.richCtrl.setCaretOffset(nextCaret);
        }
      } else {
        this.richCtrl.addTextSpan(token, {
          offset: offset,
          style: this.buildTextStyle()
        });
        const nextCaret: number = offset + token.length;
        this.lastCaretOffset = nextCaret;
        if (this.richCtrl.isEditing()) {
          this.richCtrl.setCaretOffset(nextCaret);
        }
      }
      this.applyTypingStyle();
    } catch (_e) {
    } finally {
      this.isProgrammaticEdit = false;
    }
    this.syncDraftFromEditor();
  }

  private handleInsertEmote(token: string, explicitUrl: string): void {
    if (this.disposed) {
      return;
    }
    this.renderSeq += 1;
    if (!this.editorReady) {
      if (this.pendingReadyInserts.length < 32) {
        this.pendingReadyInserts.push({ token: token, explicitUrl: explicitUrl });
      }
      return;
    }
    if (!this.enableEmoteImages) {
      this.insertSpanAtCaret(token, '', false);
      return;
    }
    const remoteUrl: string = explicitUrl !== '' ? normalizeEmoteSourceKey(explicitUrl) : this.lookupEmoteUrl(token);
    const large: boolean = BiliEmoteApi.isLargeEmote(token);
    if (remoteUrl === '') {
      this.insertSpanAtCaret(token, '', false);
      return;
    }
    const localUri: string = EmoteImageCache.resolveLocal(remoteUrl, token);
    if (localUri !== '' && this.insertQueueDepth === 0) {
      this.insertSpanAtCaret(token, localUri, large);
      return;
    }
    const expectedEpoch: number = this.clearEpoch;
    this.insertQueueDepth += 1;
    this.insertChain = this.insertChain.then(async () => {
      try {
        if (this.disposed || !this.editorReady || expectedEpoch !== this.clearEpoch) {
          return;
        }
        const resolvedUri: string = await EmoteImageCache.ensure(remoteUrl, token);
        if (this.disposed || !this.editorReady || expectedEpoch !== this.clearEpoch) {
          return;
        }
        this.insertSpanAtCaret(token, resolvedUri, large);
      } finally {
        this.insertQueueDepth = Math.max(0, this.insertQueueDepth - 1);
      }
    });
  }

  private clearEditorNow(): void {
    this.renderSeq += 1;
    this.clearEpoch += 1;
    this.pendingReadyInserts = [];
    this.lastSyncedText = '';
    this.lastCaretOffset = 0;
    this.lastMentionHighlightSig = '';
    if (this.lastEmittedMentionQuerySig !== '') {
      this.lastEmittedMentionQuerySig = '';
      if (this.onMentionQueryChange !== undefined) {
        this.onMentionQueryChange(null);
      }
    }
    if (!this.editorReady) {
      return;
    }
    this.isProgrammaticEdit = true;
    try {
      this.richCtrl.deleteSpans();
      this.applyTypingStyle();
    } catch (_e) {
    } finally {
      this.isProgrammaticEdit = false;
    }
  }

  private appendPartsNow(parts: EmoteInputPart[], seq: number, isFullReplace: boolean): void {
    if (this.disposed || !this.editorReady || seq !== this.renderSeq) {
      return;
    }
    const needEnsure: EmoteInputPart[] = [];
    for (let i = 0; i < parts.length; i++) {
      const p: EmoteInputPart = parts[i];
      if (p.isEmote && EmoteImageCache.resolveLocal(p.url, p.text) === '') {
        needEnsure.push(p);
      }
    }
    if (needEnsure.length === 0) {
      this.commitPartsToEditor(parts, isFullReplace);
      return;
    }
    void (async () => {
      for (let i = 0; i < needEnsure.length; i++) {
        if (this.disposed || seq !== this.renderSeq) {
          return;
        }
        await EmoteImageCache.ensure(needEnsure[i].url, needEnsure[i].text);
      }
      if (this.disposed || !this.editorReady || seq !== this.renderSeq) {
        return;
      }
      this.commitPartsToEditor(parts, isFullReplace);
    })();
  }

  private commitPartsToEditor(parts: EmoteInputPart[], isFullReplace: boolean): void {
    if (this.disposed || !this.editorReady) {
      return;
    }
    this.isProgrammaticEdit = true;
    try {
      if (isFullReplace) {
        this.richCtrl.deleteSpans();
      }
      for (let i = 0; i < parts.length; i++) {
        const p: EmoteInputPart = parts[i];
        if (p.isEmote) {
          const localUri: string = EmoteImageCache.resolveLocal(p.url, p.text);
          if (localUri !== '') {
            this.richCtrl.addImageSpan(localUri, {
              imageStyle: this.buildImageStyle(p.large)
            });
          } else {
            this.richCtrl.addTextSpan(p.text, { style: this.buildTextStyle() });
          }
        } else if (p.text !== '') {
          this.richCtrl.addTextSpan(p.text, { style: this.buildTextStyle() });
        }
      }
      const endLen: number = this.currentTotalLength();
      this.lastCaretOffset = endLen;
      if (this.richCtrl.isEditing()) {
        this.richCtrl.setCaretOffset(endLen);
      }
      this.applyTypingStyle();
      this.lastSyncedText = this.serializeCurrentEditor();
    } catch (_e) {
    } finally {
      this.isProgrammaticEdit = false;
    }
    if (this.enableMentionHighlight && !this.hasActiveImePreview()) {
      this.lastMentionHighlightSig = '';
      this.syncMentionSpanStyles(true);
    }
  }

  private onTextPropChange(): void {
    if (!this.editorReady || this.disposed) {
      return;
    }
    const kind = classifyExternalDraftChange(this.text, this.lastSyncedText);
    if (kind === 'noop') {
      return;
    }
    if (kind === 'clear') {
      this.clearEditorNow();
      return;
    }
    if (kind === 'append') {
      const suffix: string = extractAppendedDraftSuffix(this.text, this.lastSyncedText);
      const suffixParts: EmoteInputPart[] = parseEmoteInputParts(
        suffix,
        (tok: string): string => this.lookupEmoteUrl(tok),
        (tok: string): boolean => BiliEmoteApi.isLargeEmote(tok)
      );
      this.renderSeq += 1;
      const seq: number = this.renderSeq;
      this.lastSyncedText = this.text;
      this.appendPartsNow(suffixParts, seq, false);
      return;
    }
    const allParts: EmoteInputPart[] = parseEmoteInputParts(
      this.text,
      (tok: string): string => this.lookupEmoteUrl(tok),
      (tok: string): boolean => BiliEmoteApi.isLargeEmote(tok)
    );
    this.renderSeq += 1;
    this.clearEpoch += 1;
    const seq: number = this.renderSeq;
    this.lastSyncedText = this.text;
    this.appendPartsNow(allParts, seq, true);
  }

  private tryUpgradeInlineEmoteTokens(): void {
    if (!this.enableEmoteImages || this.disposed || !this.editorReady || this.isProgrammaticEdit) {
      return;
    }
    let rawSpans: Array<RichEditorImageSpanResult | RichEditorTextSpanResult> | undefined = undefined;
    try {
      rawSpans = this.richCtrl.getSpans();
    } catch (_e) {
      return;
    }
    if (rawSpans === undefined || rawSpans.length === 0) {
      return;
    }
    const readyReplacements: EmoteTextMatch[] = [];
    const coldDownloads: EmoteTextMatch[] = [];
    for (let i = 0; i < rawSpans.length; i++) {
      const sp = rawSpans[i];
      if (isImageSpanResult(sp)) {
        continue;
      }
      const txt: RichEditorTextSpanResult = sp as RichEditorTextSpanResult;
      const val: string = typeof txt.value === 'string' ? txt.value : '';
      if (val === '' || val.indexOf('[') < 0 || val.indexOf(']') < 0) {
        continue;
      }
      const range = txt.spanPosition !== undefined ? txt.spanPosition.spanRange : undefined;
      if (range === undefined || range.length < 2 || (range[1] - range[0]) !== val.length) {
        continue;
      }
      const found: EmoteTextMatch[] = findInlineEmoteMatchesInText(
        val,
        range[0],
        (tok: string): string => this.lookupEmoteUrl(tok),
        (tok: string): boolean => BiliEmoteApi.isLargeEmote(tok)
      );
      for (let j = 0; j < found.length; j++) {
        const m: EmoteTextMatch = found[j];
        if (EmoteImageCache.resolveLocal(m.url, m.token) !== '') {
          readyReplacements.push(m);
        } else {
          coldDownloads.push(m);
        }
      }
    }
    if (readyReplacements.length > 0) {
      readyReplacements.sort((a: EmoteTextMatch, b: EmoteTextMatch) => b.start - a.start);
      this.isProgrammaticEdit = true;
      try {
        let caret: number = this.richCtrl.isEditing() ? this.richCtrl.getCaretOffset() : this.lastCaretOffset;
        for (let i = 0; i < readyReplacements.length; i++) {
          const m: EmoteTextMatch = readyReplacements[i];
          const localUri: string = EmoteImageCache.resolveLocal(m.url, m.token);
          if (localUri === '') {
            continue;
          }
          this.richCtrl.deleteSpans({ start: m.start, end: m.end });
          this.richCtrl.addImageSpan(localUri, {
            offset: m.start,
            imageStyle: this.buildImageStyle(m.large)
          });
          if (caret >= m.end) {
            caret -= (m.end - m.start - 1);
          } else if (caret > m.start) {
            caret = m.start + 1;
          }
        }
        if (caret >= 0) {
          this.lastCaretOffset = caret;
          if (this.richCtrl.isEditing()) {
            this.richCtrl.setCaretOffset(caret);
          }
        }
        this.applyTypingStyle();
      } catch (_e) {
      } finally {
        this.isProgrammaticEdit = false;
      }
      this.syncDraftFromEditor();
    }
    if (coldDownloads.length > 0) {
      const seq: number = this.renderSeq;
      void (async () => {
        let fetchedAny: boolean = false;
        for (let i = 0; i < coldDownloads.length; i++) {
          if (this.disposed || seq !== this.renderSeq) {
            return;
          }
          const uri: string = await EmoteImageCache.ensure(coldDownloads[i].url, coldDownloads[i].token);
          if (uri !== '') {
            fetchedAny = true;
          }
        }
        if (fetchedAny && !this.disposed && this.editorReady && seq === this.renderSeq && !this.hasActiveImePreview()) {
          this.tryUpgradeInlineEmoteTokens();
        }
      })();
    }
  }

  private handleCopyOrCut(isCut: boolean, preventDefault?: () => void): void {
    if (!this.editorReady) {
      return;
    }
    try {
      const sel: RichEditorSelection = this.richCtrl.getSelection();
      if (sel === undefined || sel.selection === undefined || sel.selection.length < 2) {
        return;
      }
      const s: number = sel.selection[0];
      const e: number = sel.selection[1];
      if (e <= s || sel.spans === undefined || sel.spans.length === 0) {
        return;
      }
      const likes: EmoteInputSpanLike[] = [];
      for (let i = 0; i < sel.spans.length; i++) {
        likes.push(toSpanLike(sel.spans[i], true));
      }
      const plain: string = serializeEmoteInputSpans(likes, (src: string): string => this.resolveTokenFromImageSource(src));
      if (plain === '') {
        return;
      }
      if (preventDefault !== undefined) {
        preventDefault();
      }
      Format.copyText(plain);
      if (isCut) {
        this.isProgrammaticEdit = true;
        try {
          this.richCtrl.deleteSpans({ start: s, end: e });
          this.lastCaretOffset = s;
          this.applyTypingStyle();
        } finally {
          this.isProgrammaticEdit = false;
        }
        this.syncDraftFromEditor();
      }
    } catch (_e) {
    }
  }

  build() {
    RichEditor(this.richOptions)
      .id(this.inputId !== '' ? this.inputId : 'emote_rich_input')
      .width('100%')
      .height(this.fixedHeightVal > 0 ? this.fixedHeightVal : undefined)
      .constraintSize(this.fixedHeightVal > 0 ? {} : { minHeight: this.minHeightVal, maxHeight: this.maxHeightVal })
      .singleLine(this.singleLineMode)
      .barState(BarState.Off)
      .backgroundColor(this.resolvedBgColor())
      .borderRadius(this.borderRadiusVal)
      .border(this.borderOpts)
      .padding({ left: this.padLeft, right: this.padRight, top: this.padTop, bottom: this.padBottom })
      .placeholder(this.placeholder, {
        fontColor: this.resolvedPlaceholderColor(),
        font: { size: this.fontSizeVal }
      })
      .caretColor(this.pal.accent)
      .selectedBackgroundColor(this.pal.accentSoft)
      .enableDataDetector(false)
      .enablePreviewText(true)
      .enterKeyType(this.enterKey)
      .defaultFocus(this.autoFocus)
      .onReady(() => {
        this.editorReady = true;
        this.applyTypingStyle();
        if (this.text !== '') {
          const initParts: EmoteInputPart[] = parseEmoteInputParts(
            this.text,
            (tok: string): string => this.lookupEmoteUrl(tok),
            (tok: string): boolean => BiliEmoteApi.isLargeEmote(tok)
          );
          this.renderSeq += 1;
          this.lastSyncedText = this.text;
          this.appendPartsNow(initParts, this.renderSeq, true);
        }
        if (this.pendingReadyInserts.length > 0) {
          const queued: PendingEmoteInsert[] = this.pendingReadyInserts.slice();
          this.pendingReadyInserts = [];
          for (let i = 0; i < queued.length; i++) {
            this.handleInsertEmote(queued[i].token, queued[i].explicitUrl);
          }
        }
      })
      .onSelectionChange((range: RichEditorRange) => {
        if (!this.isProgrammaticEdit && range !== undefined && range.end !== undefined && range.end >= 0) {
          this.lastCaretOffset = range.end;
          this.emitMentionQueryIfChanged(range.end);
        }
      })
      .onDidChange((_rangeBefore: TextRange, rangeAfter: TextRange) => {
        if (this.isProgrammaticEdit) {
          return;
        }
        this.renderSeq += 1;
        if (rangeAfter !== undefined && rangeAfter.end !== undefined && rangeAfter.end >= 0) {
          this.lastCaretOffset = rangeAfter.end;
        }
        this.syncDraftFromEditor();
        if (this.lastSyncedText === '') {
          this.lastMentionHighlightSig = '';
          this.applyTypingStyle();
        } else if (!this.hasActiveImePreview()) {
          this.tryUpgradeInlineEmoteTokens();
          if (this.enableMentionHighlight) {
            this.syncMentionSpanStyles(false);
          }
        }
        this.emitMentionQueryIfChanged(this.lastCaretOffset);
      })
      .onDeleteComplete(() => {
        if (this.isProgrammaticEdit) {
          return;
        }
        this.renderSeq += 1;
        try {
          if (this.richCtrl.isEditing()) {
            const c: number = this.richCtrl.getCaretOffset();
            if (Number.isFinite(c) && c >= 0) {
              this.lastCaretOffset = c;
            }
          }
        } catch (_e) {
        }
        this.syncDraftFromEditor();
        if (this.lastSyncedText === '') {
          this.lastMentionHighlightSig = '';
          this.applyTypingStyle();
        } else if (this.enableMentionHighlight && !this.hasActiveImePreview()) {
          this.syncMentionSpanStyles(false);
        }
        this.emitMentionQueryIfChanged(this.lastCaretOffset);
      })
      .onCopy((event?: CopyEvent) => {
        this.handleCopyOrCut(false, () => {
          if (event !== undefined && event.preventDefault !== undefined) {
            event.preventDefault();
          }
        });
      })
      .onCut((event?: CutEvent) => {
        this.handleCopyOrCut(true, () => {
          if (event !== undefined && event.preventDefault !== undefined) {
            event.preventDefault();
          }
        });
      })
      .onFocus(() => {
        KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, true);
        Motion.beginTransitionPriority('rich_input_ime', 420);
        this.applyTypingStyle();
        if (this.onInputFocus !== undefined) {
          this.onInputFocus();
        }
      })
      .onBlur(() => {
        KeyboardShortcuts.setTextInputFocused(this.inputFocusToken, false);
        Motion.beginTransitionPriority('rich_input_ime', 320);
        if (this.onInputBlur !== undefined) {
          this.onInputBlur();
        }
      })
      .onSubmit((enterKey: EnterKeyType, _event: SubmitEvent) => {
        this.syncDraftFromEditor();
        this.onSubmitInput(enterKey);
      })
  }
}
