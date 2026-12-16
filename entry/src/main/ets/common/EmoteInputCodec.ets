/**
 * 评论 / 回复 / 动态 / 私信 / 直播间富文本表情输入编解码与状态机纯逻辑：
 * - 将协议文本（含 `[doge]`、`[tv_doge]`、装扮/UP 专属/直播行内表情码）拆分为纯文本段与表情图片段；
 * - 将 `RichEditor` 的图文 Span 序列无损序列化回 B 站接口标准协议文本，保障发送链路准确提交原表情码；
 * - 维护 `imageSource (file:// URI 或 remote URL) <-> emoteToken` 双向映射，支持撤回/重做/剪贴复制不串位；
 * - 提供光标钳制、外部草稿变更分类、已输入/粘贴表情码扫描与内联表情尺寸纯计算。
 */

export interface EmoteInputPart {
  isEmote: boolean;
  text: string;
  url: string;
  large: boolean;
}

export interface EmoteInputSpanLike {
  isImage: boolean;
  textValue: string;
  imageSource: string;
}

export interface EmoteTextMatch {
  start: number;
  end: number;
  token: string;
  url: string;
  large: boolean;
}

export type ExternalDraftSyncKind = 'noop' | 'clear' | 'append' | 'replace';

const EMOTE_TOKEN_RE_SRC: string = '\\[[^\\[\\]\\r\\n]{1,64}\\]';

export function normalizeEmoteSourceKey(raw: string): string {
  const s: string = raw.trim();
  if (s === '') {
    return '';
  }
  if (s.startsWith('//')) {
    return 'https:' + s;
  }
  if (s.startsWith('http://')) {
    return 'https://' + s.substring(7);
  }
  return s;
}

/**
 * 将含 `[表情码]` 的协议文本拆分为有序图文段；
 * 仅对 `resolveUrl(token)` 非空的已知表情输出 `isEmote = true`，未知 `[xxx]` 原样合并为纯文本不丢字。
 */
export function parseEmoteInputParts(
  raw: string,
  resolveUrl: (token: string) => string,
  isLarge?: (token: string) => boolean
): EmoteInputPart[] {
  if (raw === '') {
    return [];
  }
  if (raw.indexOf('[') < 0) {
    return [{ isEmote: false, text: raw, url: '', large: false }];
  }
  const out: EmoteInputPart[] = [];
  const re: RegExp = new RegExp(EMOTE_TOKEN_RE_SRC, 'g');
  let last: number = 0;
  let m: RegExpExecArray | null = re.exec(raw);
  while (m !== null) {
    const token: string = m[0];
    const url: string = normalizeEmoteSourceKey(resolveUrl(token));
    if (url !== '') {
      if (m.index > last) {
        out.push({
          isEmote: false,
          text: raw.substring(last, m.index),
          url: '',
          large: false
        });
      }
      out.push({
        isEmote: true,
        text: token,
        url: url,
        large: isLarge !== undefined ? isLarge(token) : false
      });
      last = m.index + token.length;
    }
    m = re.exec(raw);
  }
  if (last < raw.length) {
    out.push({
      isEmote: false,
      text: raw.substring(last),
      url: '',
      large: false
    });
  }
  if (out.length === 0) {
    out.push({ isEmote: false, text: raw, url: '', large: false });
  }
  return out;
}

/**
 * 将 `RichEditor` 导出的图文 Span 序列序列化为 B 站评论/私信/弹幕协议文本。
 * - 文本 Span 剔除可能混入的对象占位符 `\uFFFC`，原样保留换行与空格；
 * - 图片 Span 经 `resolveToken` 还原为完整 `[表情码]`（例如 `[doge]`）。
 */
export function serializeEmoteInputSpans(
  spans: EmoteInputSpanLike[],
  resolveToken: (imageSource: string) => string
): string {
  if (spans.length === 0) {
    return '';
  }
  let out: string = '';
  for (let i = 0; i < spans.length; i++) {
    const sp: EmoteInputSpanLike = spans[i];
    if (sp.isImage) {
      const tok: string = resolveToken(sp.imageSource);
      if (tok !== '') {
        out += tok;
      }
    } else if (sp.textValue !== '') {
      if (sp.textValue.indexOf('\uFFFC') >= 0) {
        out += sp.textValue.replace(/\uFFFC/g, '');
      } else {
        out += sp.textValue;
      }
    }
  }
  return out;
}

/**
 * 扫描单个纯文本 Span 内可替换为内联表情图片的 `[表情码]` 区间（返回全局编辑器偏移）。
 */
export function findInlineEmoteMatchesInText(
  text: string,
  spanStartOffset: number,
  resolveUrl: (token: string) => string,
  isLarge?: (token: string) => boolean
): EmoteTextMatch[] {
  if (text === '' || text.indexOf('[') < 0 || text.indexOf(']') < 0) {
    return [];
  }
  const matches: EmoteTextMatch[] = [];
  const re: RegExp = new RegExp(EMOTE_TOKEN_RE_SRC, 'g');
  let m: RegExpExecArray | null = re.exec(text);
  while (m !== null) {
    const token: string = m[0];
    const url: string = normalizeEmoteSourceKey(resolveUrl(token));
    if (url !== '') {
      matches.push({
        start: spanStartOffset + m.index,
        end: spanStartOffset + m.index + token.length,
        token: token,
        url: url,
        large: isLarge !== undefined ? isLarge(token) : false
      });
    }
    m = re.exec(text);
  }
  return matches;
}

/**
 * 双向映射注册表：`imageSource (file:// 本地缓存 URI 或 remote URL) -> emoteToken`。
 * 若两个不同表情码偶发复用同一远端 URL，独立本地文件路径仍可 1:1 精确还原。
 */
export class EmoteTokenSourceRegistry {
  private sourceToToken: Map<string, string> = new Map<string, string>();
  private tokenToPrimarySource: Map<string, string> = new Map<string, string>();

  register(token: string, primarySource: string, remoteUrl?: string): void {
    const cleanToken: string = token.trim();
    const cleanPrimary: string = primarySource.trim();
    if (cleanToken === '' || cleanPrimary === '') {
      return;
    }
    this.sourceToToken.set(cleanPrimary, cleanToken);
    const normPrimary: string = normalizeEmoteSourceKey(cleanPrimary);
    if (normPrimary !== '' && normPrimary !== cleanPrimary) {
      this.sourceToToken.set(normPrimary, cleanToken);
    }
    this.tokenToPrimarySource.set(cleanToken, cleanPrimary);
    if (remoteUrl !== undefined) {
      const normRemote: string = normalizeEmoteSourceKey(remoteUrl);
      if (normRemote !== '' && !this.sourceToToken.has(normRemote)) {
        this.sourceToToken.set(normRemote, cleanToken);
      }
    }
  }

  hasDifferentTokenForSource(source: string, token: string): boolean {
    const cleanSource: string = source.trim();
    const cleanToken: string = token.trim();
    if (cleanSource === '' || cleanToken === '') {
      return false;
    }
    const existing: string | undefined = this.sourceToToken.get(cleanSource);
    return existing !== undefined && existing !== cleanToken;
  }

  resolveToken(imageSource: string, fallback?: (src: string) => string): string {
    const raw: string = imageSource.trim();
    if (raw === '') {
      return '';
    }
    const direct: string | undefined = this.sourceToToken.get(raw);
    if (direct !== undefined) {
      return direct;
    }
    const norm: string = normalizeEmoteSourceKey(raw);
    if (norm !== '') {
      const byNorm: string | undefined = this.sourceToToken.get(norm);
      if (byNorm !== undefined) {
        return byNorm;
      }
    }
    if (fallback !== undefined) {
      const fb: string = fallback(norm !== '' ? norm : raw);
      if (fb !== '') {
        return fb;
      }
    }
    return '';
  }

  primarySourceOf(token: string): string {
    const hit: string | undefined = this.tokenToPrimarySource.get(token.trim());
    return hit !== undefined ? hit : '';
  }

  clear(): void {
    this.sourceToToken.clear();
    this.tokenToPrimarySource.clear();
  }
}

/** 计算输入框内联表情尺寸（vp），兼顾单行胶囊高度不撑爆与多行图文清晰度 */
export function resolveEmoteSpanSizeVp(fontSizeFp: number, large: boolean, singleLine: boolean): number {
  const base: number = Number.isFinite(fontSizeFp) && fontSizeFp > 0 ? fontSizeFp : 14;
  if (singleLine) {
    return Math.round(Math.max(16, Math.min(20, base + 5)));
  }
  const delta: number = large ? 8 : 6;
  return Math.round(Math.max(17, Math.min(24, base + delta)));
}

/** 计算插入表情时的安全光标位置（未获焦时优先沿用上次光标，否则追加到末尾） */
export function computeClampedCaretOffset(
  isEditing: boolean,
  reportedCaret: number,
  lastCaret: number,
  totalLength: number
): number {
  const safeTotal: number = Math.max(0, Math.floor(Number.isFinite(totalLength) ? totalLength : 0));
  if (isEditing && Number.isFinite(reportedCaret) && reportedCaret >= 0) {
    return Math.min(safeTotal, Math.floor(reportedCaret));
  }
  if (Number.isFinite(lastCaret) && lastCaret >= 0) {
    return Math.min(safeTotal, Math.floor(lastCaret));
  }
  return safeTotal;
}

/** 判定外部 `@Prop text` 变更应采取的同步动作，杜绝循环重建与光标跳动 */
export function classifyExternalDraftChange(incomingText: string, lastSyncedText: string): ExternalDraftSyncKind {
  if (incomingText === lastSyncedText) {
    return 'noop';
  }
  if (incomingText === '') {
    return 'clear';
  }
  if (lastSyncedText !== '' && incomingText.startsWith(lastSyncedText) && incomingText.length > lastSyncedText.length) {
    return 'append';
  }
  return 'replace';
}

export function extractAppendedDraftSuffix(incomingText: string, lastSyncedText: string): string {
  if (lastSyncedText !== '' && incomingText.startsWith(lastSyncedText)) {
    return incomingText.substring(lastSyncedText.length);
  }
  return incomingText;
}

/** 判断编辑器总长度（文本按 UTF-16 长度计，图片按 1 计） */
export function computeEditorSpansLength(spans: EmoteInputSpanLike[]): number {
  let len: number = 0;
  for (let i = 0; i < spans.length; i++) {
    len += spans[i].isImage ? 1 : spans[i].textValue.length;
  }
  return len;
}
