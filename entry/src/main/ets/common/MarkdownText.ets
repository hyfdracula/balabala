import { Haptics } from './Haptics';
import { StorageKeys } from './StorageKeys';
import { currentThemePalette } from './ThemeAppearance';
import { ThemePalette, Tokens } from './Tokens';
import {
  allocateAppMouseTextSelectionOwnerId,
  markAppMouseTextSelectionPress
} from '../core/comment/CommentCopyPolicy';

export interface MdInlineSpan {
  kind: string; // 'text' | 'bold' | 'italic' | 'bold_italic' | 'strike' | 'code' | 'link' | 'timestamp'
  text: string;
  sec: number;
}

export interface MdBlock {
  kind: string; // 'heading' | 'paragraph' | 'ul' | 'ol' | 'quote' | 'code' | 'hr' | 'table'
  level: number; // heading 1..4 | list indent 0..2
  marker: string; // ordered list number label or code language
  text: string;
  spans: MdInlineSpan[];
  tableHeaders: string[];
  tableRows: string[][];
}

export function parseTimestampToSec(raw: string): number {
  const s: string = raw.trim().replace(/^[\[【(（]/, '').replace(/[\]】)）]$/, '').trim();
  if (s === '') {
    return -1;
  }
  if (/^\d+(?:\.\d+)?$/.test(s)) {
    const n: number = Math.floor(Number(s));
    return Number.isFinite(n) && n >= 0 ? n : -1;
  }
  const m: RegExpMatchArray | null = s.match(/^(?:(\d{1,2})[:：])?(\d{1,2})[:：](\d{2})$/);
  if (m === null) {
    return -1;
  }
  const h: number = m[1] !== undefined && m[1] !== '' ? Number(m[1]) : 0;
  const min: number = Number(m[2]);
  const sec: number = Number(m[3]);
  if (!Number.isFinite(h) || !Number.isFinite(min) || !Number.isFinite(sec) || sec >= 60 || (m[1] !== undefined && min >= 60)) {
    return -1;
  }
  return h * 3600 + min * 60 + sec;
}

export function extractFirstTimestampSec(text: string): number {
  const re: RegExp = /(?:\[|【|\(|（)?(?:(\d{1,2})[:：])?(\d{1,2})[:：](\d{2})(?:\]|】|\)|）)?/;
  const m: RegExpMatchArray | null = text.match(re);
  if (m === null) {
    return -1;
  }
  const h: number = m[1] !== undefined && m[1] !== '' ? Number(m[1]) : 0;
  const min: number = Number(m[2]);
  const sec: number = Number(m[3]);
  if (!Number.isFinite(h) || !Number.isFinite(min) || !Number.isFinite(sec) || sec >= 60 || (m[1] !== undefined && min >= 60)) {
    return -1;
  }
  return h * 3600 + min * 60 + sec;
}

export function stripLeadingTimestamp(text: string): string {
  const cleaned: string = text.trim().replace(/^(?:\[|【|\(|（)?(?:\d{1,2}[:：])?\d{1,2}[:：]\d{2}(?:\]|】|\)|）)?\s*[-–—:：·]?\s*/, '');
  return cleaned !== '' ? cleaned : text.trim();
}

function unescapeMd(raw: string): string {
  return raw.replace(/\\([\\`*_{}\[\]()#+\-.!~|])/g, '$1');
}

function pushTextWithTimestamps(out: MdInlineSpan[], raw: string, enableTs: boolean, fallbackKind: string = 'text'): void {
  const clean: string = unescapeMd(raw);
  if (clean === '') {
    return;
  }
  if (!enableTs) {
    out.push({ kind: fallbackKind, text: clean, sec: -1 });
    return;
  }
  const re: RegExp = /(\[|【)?(?:(\d{1,2})[:：])?(\d{1,2})[:：](\d{2})(\]|】)?/g;
  let lastIdx: number = 0;
  let m: RegExpExecArray | null = re.exec(clean);
  while (m !== null) {
    const matchIdx: number = m.index;
    const prevCh: string = matchIdx > 0 ? clean.charAt(matchIdx - 1) : '';
    const nextIdx: number = matchIdx + m[0].length;
    const nextCh: string = nextIdx < clean.length ? clean.charAt(nextIdx) : '';
    // 避免把日期/版本号/连续数字误判为时间戳
    const boundaryOk: boolean = !/\d/.test(prevCh) && !/\d/.test(nextCh);
    const h: number = m[2] !== undefined && m[2] !== '' ? Number(m[2]) : 0;
    const min: number = Number(m[3]);
    const sec: number = Number(m[4]);
    const validTime: boolean = boundaryOk && Number.isFinite(h) && Number.isFinite(min) && Number.isFinite(sec) &&
      sec < 60 && (m[2] !== undefined ? min < 60 : min < 300);
    if (validTime) {
      if (matchIdx > lastIdx) {
        out.push({ kind: fallbackKind, text: clean.substring(lastIdx, matchIdx), sec: -1 });
      }
      const totalSec: number = h * 3600 + min * 60 + sec;
      out.push({ kind: 'timestamp', text: m[0], sec: totalSec });
      lastIdx = nextIdx;
    }
    m = re.exec(clean);
  }
  if (lastIdx < clean.length) {
    out.push({ kind: fallbackKind, text: clean.substring(lastIdx), sec: -1 });
  }
}

export function parseMarkdownInlines(src: string, enableTs: boolean = true): MdInlineSpan[] {
  const out: MdInlineSpan[] = [];
  if (src === '') {
    return out;
  }
  const len: number = src.length;
  let i: number = 0;
  let plainBuf: string = '';

  const flushPlain = (): void => {
    if (plainBuf !== '') {
      pushTextWithTimestamps(out, plainBuf, enableTs);
      plainBuf = '';
    }
  };

  while (i < len) {
    const ch: string = src.charAt(i);

    // 转义符
    if (ch === '\\' && i + 1 < len) {
      plainBuf += src.charAt(i + 1);
      i += 2;
      continue;
    }

    // 行内代码 `code`
    if (ch === '`') {
      const end: number = src.indexOf('`', i + 1);
      if (end > i + 1) {
        flushPlain();
        const codeStr: string = src.substring(i + 1, end);
        const tsSec: number = enableTs ? parseTimestampToSec(codeStr) : -1;
        if (tsSec >= 0) {
          out.push({ kind: 'timestamp', text: codeStr, sec: tsSec });
        } else {
          out.push({ kind: 'code', text: codeStr, sec: -1 });
        }
        i = end + 1;
        continue;
      }
      // 流式输出中尚未闭合的反引号直接吞掉避免闪烁
      i += 1;
      continue;
    }

    // Markdown 链接 [label](url) 或图片 ![alt](url)
    if (ch === '[' || (ch === '!' && i + 1 < len && src.charAt(i + 1) === '[')) {
      const bracketStart: number = ch === '!' ? i + 1 : i;
      const closeBracket: number = src.indexOf(']', bracketStart + 1);
      if (closeBracket > bracketStart + 1 && closeBracket + 1 < len && src.charAt(closeBracket + 1) === '(') {
        const closeParen: number = src.indexOf(')', closeBracket + 2);
        if (closeParen > closeBracket + 2) {
          const label: string = src.substring(bracketStart + 1, closeBracket).trim();
          flushPlain();
          if (label !== '') {
            out.push({ kind: 'link', text: unescapeMd(label), sec: -1 });
          }
          i = closeParen + 1;
          continue;
        }
      }
    }

    // 粗斜体 ***text***
    if (src.startsWith('***', i)) {
      const end: number = src.indexOf('***', i + 3);
      if (end > i + 3) {
        flushPlain();
        out.push({ kind: 'bold_italic', text: unescapeMd(src.substring(i + 3, end)), sec: -1 });
        i = end + 3;
        continue;
      }
    }

    // 粗体 **text**
    if (src.startsWith('**', i)) {
      const end: number = src.indexOf('**', i + 2);
      if (end > i + 2) {
        flushPlain();
        const inner: string = src.substring(i + 2, end);
        pushTextWithTimestamps(out, inner, enableTs, 'bold');
        i = end + 2;
        continue;
      }
      // 流式未闭合 ** 暂不显示原始星号
      i += 2;
      continue;
    }

    // 粗体 __text__
    if (src.startsWith('__', i)) {
      const end: number = src.indexOf('__', i + 2);
      if (end > i + 2) {
        flushPlain();
        pushTextWithTimestamps(out, src.substring(i + 2, end), enableTs, 'bold');
        i = end + 2;
        continue;
      }
    }

    // 删除线 ~~text~~
    if (src.startsWith('~~', i)) {
      const end: number = src.indexOf('~~', i + 2);
      if (end > i + 2) {
        flushPlain();
        out.push({ kind: 'strike', text: unescapeMd(src.substring(i + 2, end)), sec: -1 });
        i = end + 2;
        continue;
      }
    }

    // 斜体 *text*（确保首尾不为空白）
    if (ch === '*' && i + 1 < len && src.charAt(i + 1) !== ' ' && src.charAt(i + 1) !== '*') {
      const end: number = src.indexOf('*', i + 1);
      if (end > i + 1 && src.charAt(end - 1) !== ' ') {
        flushPlain();
        out.push({ kind: 'italic', text: unescapeMd(src.substring(i + 1, end)), sec: -1 });
        i = end + 1;
        continue;
      }
    }

    plainBuf += ch;
    i += 1;
  }

  flushPlain();
  return out;
}

function isTableSeparatorLine(line: string): boolean {
  const t: string = line.trim();
  if (t.indexOf('|') < 0 || t.indexOf('-') < 0) {
    return false;
  }
  return /^\|?[\s:\-|]+\|?$/.test(t);
}

function splitTableRow(line: string): string[] {
  let t: string = line.trim();
  if (t.startsWith('|')) {
    t = t.substring(1);
  }
  if (t.endsWith('|')) {
    t = t.substring(0, t.length - 1);
  }
  const rawCells: string[] = t.split('|');
  const out: string[] = [];
  for (let i = 0; i < rawCells.length; i++) {
    out.push(stripMarkdownToPlain(rawCells[i].trim()));
  }
  return out;
}

export function stripMarkdownToPlain(raw: string): string {
  const spans: MdInlineSpan[] = parseMarkdownInlines(raw, false);
  let res: string = '';
  for (let i = 0; i < spans.length; i++) {
    res += spans[i].text;
  }
  return res;
}

export function parseMarkdownBlocks(raw: string, enableTs: boolean = true): MdBlock[] {
  const blocks: MdBlock[] = [];
  if (raw.trim() === '') {
    return blocks;
  }
  const normalized: string = raw.replace(/\r\n/g, '\n').replace(/\r/g, '\n');
  const lines: string[] = normalized.split('\n');
  let i: number = 0;

  while (i < lines.length) {
    const line: string = lines[i];
    const trimmed: string = line.trim();

    if (trimmed === '') {
      i += 1;
      continue;
    }

    // 围栏代码块 ```lang ... ```
    if (trimmed.startsWith('```')) {
      const lang: string = trimmed.substring(3).trim();
      const codeLines: string[] = [];
      i += 1;
      while (i < lines.length && !lines[i].trim().startsWith('```')) {
        codeLines.push(lines[i]);
        i += 1;
      }
      if (i < lines.length && lines[i].trim().startsWith('```')) {
        i += 1;
      }
      blocks.push({
        kind: 'code',
        level: 0,
        marker: lang,
        text: codeLines.join('\n'),
        spans: [],
        tableHeaders: [],
        tableRows: []
      });
      continue;
    }

    // 分割线 --- / *** / ___
    if (/^(?:---+|\*\*\*+|___+)$/.test(trimmed)) {
      blocks.push({
        kind: 'hr',
        level: 0,
        marker: '',
        text: '',
        spans: [],
        tableHeaders: [],
        tableRows: []
      });
      i += 1;
      continue;
    }

    // 标题 # ~ ####
    const headMatch: RegExpMatchArray | null = trimmed.match(/^(#{1,4})\s+(.+)$/);
    if (headMatch !== null) {
      const hText: string = headMatch[2].trim().replace(/\s+#+$/, '');
      blocks.push({
        kind: 'heading',
        level: headMatch[1].length,
        marker: '',
        text: hText,
        spans: parseMarkdownInlines(hText, enableTs),
        tableHeaders: [],
        tableRows: []
      });
      i += 1;
      continue;
    }

    // 表格 | a | b | + | --- | --- |
    if (trimmed.indexOf('|') >= 0 && i + 1 < lines.length && isTableSeparatorLine(lines[i + 1])) {
      const headers: string[] = splitTableRow(trimmed);
      const rows: string[][] = [];
      i += 2;
      while (i < lines.length && lines[i].trim() !== '' && lines[i].trim().indexOf('|') >= 0) {
        rows.push(splitTableRow(lines[i]));
        i += 1;
      }
      blocks.push({
        kind: 'table',
        level: 0,
        marker: '',
        text: '',
        spans: [],
        tableHeaders: headers,
        tableRows: rows
      });
      continue;
    }

    // 引用块 > ...
    if (trimmed.startsWith('>')) {
      const qLines: string[] = [];
      while (i < lines.length && lines[i].trim().startsWith('>')) {
        qLines.push(lines[i].trim().replace(/^>\s?/, ''));
        i += 1;
      }
      const qText: string = qLines.join('\n').trim();
      if (qText !== '') {
        blocks.push({
          kind: 'quote',
          level: 0,
          marker: '',
          text: qText,
          spans: parseMarkdownInlines(qText, enableTs),
          tableHeaders: [],
          tableRows: []
        });
      }
      continue;
    }

    // 无序列表 - / * / + / •
    const ulMatch: RegExpMatchArray | null = line.match(/^(\s*)(?:[-*+•])\s+(.+)$/);
    if (ulMatch !== null) {
      const indentLevel: number = Math.min(2, Math.floor(ulMatch[1].length / 2));
      const itemText: string = ulMatch[2].trim();
      blocks.push({
        kind: 'ul',
        level: indentLevel,
        marker: '•',
        text: itemText,
        spans: parseMarkdownInlines(itemText, enableTs),
        tableHeaders: [],
        tableRows: []
      });
      i += 1;
      continue;
    }

    // 有序列表 1. / 2) / 1、
    const olMatch: RegExpMatchArray | null = line.match(/^(\s*)(\d+)[.)、]\s+(.+)$/);
    if (olMatch !== null) {
      const indentLevel: number = Math.min(2, Math.floor(olMatch[1].length / 2));
      const numLabel: string = olMatch[2] + '.';
      const itemText: string = olMatch[3].trim();
      blocks.push({
        kind: 'ol',
        level: indentLevel,
        marker: numLabel,
        text: itemText,
        spans: parseMarkdownInlines(itemText, enableTs),
        tableHeaders: [],
        tableRows: []
      });
      i += 1;
      continue;
    }

    // 普通段落（合并连续非特殊行）
    const pLines: string[] = [trimmed];
    i += 1;
    while (i < lines.length) {
      const nextRaw: string = lines[i];
      const nextTrim: string = nextRaw.trim();
      if (nextTrim === '' ||
        nextTrim.startsWith('```') ||
        nextTrim.startsWith('>') ||
        /^(#{1,4})\s+/.test(nextTrim) ||
        /^(?:---+|\*\*\*+|___+)$/.test(nextTrim) ||
        /^(\s*)(?:[-*+•])\s+/.test(nextRaw) ||
        /^(\s*)\d+[.)、]\s+/.test(nextRaw) ||
        (nextTrim.indexOf('|') >= 0 && i + 1 < lines.length && isTableSeparatorLine(lines[i + 1]))) {
        break;
      }
      pLines.push(nextTrim);
      i += 1;
    }
    const pText: string = pLines.join('\n');
    blocks.push({
      kind: 'paragraph',
      level: 0,
      marker: '',
      text: pText,
      spans: parseMarkdownInlines(pText, enableTs),
      tableHeaders: [],
      tableRows: []
    });
  }

  return blocks;
}

/**
 * 原生 ArkUI Markdown 渲染组件：
 * - 完整支持标题、加粗、斜体、删除线、行内代码、代码块、无序/有序列表、引用块、分割线、表格、链接与可点击 [mm:ss] 时间戳；
 * - 流式输出未闭合标记安全降级，无原始 `**` / `- ` / `###` 残留。
 */
@Component
export struct MarkdownTextView {
  @Prop content: string = '';
  @Prop fontSize: number = Tokens.fsBody;
  @Prop lineHeight: number = 22;
  @Prop textColor: ResourceColor = Tokens.fg;
  @Prop enableTimestamps: boolean = true;
  @Prop copyable: boolean = true;
  onTimestampClick: (sec: number) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink(StorageKeys.THEME_PALETTE) pal: ThemePalette = currentThemePalette();
  @StorageLink('accentRev') accentRev: number = 0;
  private readonly mouseSelectionOwnerId: number = allocateAppMouseTextSelectionOwnerId();
  private mouseSelectionPressed: boolean = false;

  aboutToDisappear(): void {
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

  @Builder
  renderSpans(spans: MdInlineSpan[], baseSize: number, baseLineHeight: number, forceBold: boolean, baseColor: ResourceColor) {
    Text() {
      ForEach(spans, (sp: MdInlineSpan) => {
        if (sp.kind === 'timestamp') {
          Span(sp.text)
            .fontSize(baseSize)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.accent)
            .decoration({ type: TextDecorationType.Underline, color: this.pal.accent })
            .onClick(() => {
              if (sp.sec >= 0) {
                Haptics.tick();
                this.onTimestampClick(sp.sec);
              }
            })
        } else if (sp.kind === 'bold_italic') {
          Span(sp.text)
            .fontSize(baseSize)
            .fontWeight(FontWeight.Bold)
            .fontStyle(FontStyle.Italic)
            .fontColor(this.pal.fg)
        } else if (sp.kind === 'bold') {
          Span(sp.text)
            .fontSize(baseSize)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.pal.fg)
        } else if (sp.kind === 'italic') {
          Span(sp.text)
            .fontSize(baseSize)
            .fontStyle(FontStyle.Italic)
            .fontColor(baseColor)
        } else if (sp.kind === 'strike') {
          Span(sp.text)
            .fontSize(baseSize)
            .fontColor(this.pal.dim2)
            .decoration({ type: TextDecorationType.LineThrough, color: this.pal.dim2 })
        } else if (sp.kind === 'code') {
          Span(' ' + sp.text + ' ')
            .fontSize(Math.max(11, baseSize - 1))
            .fontWeight(FontWeight.Medium)
            .fontColor(this.pal.accent)
        } else if (sp.kind === 'link') {
          Span(sp.text)
            .fontSize(baseSize)
            .fontColor(this.pal.accent)
            .decoration({ type: TextDecorationType.Underline, color: this.pal.accent })
        } else {
          Span(sp.text)
            .fontSize(baseSize)
            .fontWeight(forceBold ? FontWeight.Bold : FontWeight.Normal)
            .fontColor(baseColor)
        }
      }, (sp: MdInlineSpan, idx: number) => idx + '_' + sp.kind + '_' + sp.text.length + '_' + sp.sec)
    }
    .lineHeight(baseLineHeight)
    .width('100%')
    .copyOption(this.copyable ? CopyOptions.LocalDevice : CopyOptions.None)
    .onTouch((ev: TouchEvent) => {
      this.handleSelectableMouseTouch(ev);
    })
    .onMouse((ev: MouseEvent) => {
      this.handleSelectableMouseEvent(ev);
    })
  }

  private headingFontSize(level: number): number {
    if (level <= 1) {
      return this.fontSize + 3;
    }
    if (level === 2) {
      return this.fontSize + 2;
    }
    if (level === 3) {
      return this.fontSize + 1;
    }
    return this.fontSize;
  }

  build() {
    Column({ space: 7 }) {
      ForEach(parseMarkdownBlocks(this.content, this.enableTimestamps), (blk: MdBlock, bIdx: number) => {
        if (blk.kind === 'heading') {
          Column() {
            this.renderSpans(blk.spans, this.headingFontSize(blk.level), this.lineHeight + 3, true, this.pal.fg)
          }
          .width('100%')
          .padding({ top: bIdx > 0 ? 4 : 0 })
        } else if (blk.kind === 'hr') {
          Row()
            .width('100%')
            .height(0.5)
            .backgroundColor(this.pal.lineSoft)
            .margin({ top: 3, bottom: 3 })
        } else if (blk.kind === 'code') {
          Column({ space: 4 }) {
            if (blk.marker !== '') {
              Text(blk.marker)
                .fontSize(10.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.pal.dim2)
            }
            Text(blk.text)
              .fontSize(Math.max(11.5, this.fontSize - 1.5))
              .fontColor(this.pal.fg)
              .lineHeight(18)
              .width('100%')
              .copyOption(this.copyable ? CopyOptions.LocalDevice : CopyOptions.None)
              .onTouch((ev: TouchEvent) => {
                this.handleSelectableMouseTouch(ev);
              })
              .onMouse((ev: MouseEvent) => {
                this.handleSelectableMouseEvent(ev);
              })
          }
          .width('100%')
          .padding({ left: 10, right: 10, top: 8, bottom: 8 })
          .borderRadius(Tokens.rSm)
          .backgroundColor(this.pal.surface2)
          .border({ width: 0.5, color: this.pal.lineSoft })
          .alignItems(HorizontalAlign.Start)
        } else if (blk.kind === 'quote') {
          Row({ space: 8 }) {
            Row()
              .width(3)
              .borderRadius(1.5)
              .backgroundColor(this.pal.accent)
              .alignSelf(ItemAlign.Stretch)
            Column() {
              this.renderSpans(blk.spans, Math.max(12, this.fontSize - 0.5), this.lineHeight - 1, false, this.pal.dim)
            }
            .layoutWeight(1)
          }
          .width('100%')
          .padding({ left: 6, right: 8, top: 5, bottom: 5 })
          .borderRadius(Tokens.rSm)
          .backgroundColor(this.pal.surface2)
          .alignItems(VerticalAlign.Top)
        } else if (blk.kind === 'ul') {
          Row({ space: 7 }) {
            Row()
              .width(5)
              .height(5)
              .borderRadius(2.5)
              .backgroundColor(blk.level === 0 ? this.pal.accent : this.pal.dim2)
              .margin({ top: Math.round(this.lineHeight / 2 - 2.5) })
              .flexShrink(0)
            Column() {
              this.renderSpans(blk.spans, this.fontSize, this.lineHeight, false, this.textColor)
            }
            .layoutWeight(1)
          }
          .width('100%')
          .padding({ left: blk.level * 14 })
          .alignItems(VerticalAlign.Top)
        } else if (blk.kind === 'ol') {
          Row({ space: 6 }) {
            Text(blk.marker)
              .fontSize(this.fontSize)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.pal.accent)
              .lineHeight(this.lineHeight)
              .flexShrink(0)
            Column() {
              this.renderSpans(blk.spans, this.fontSize, this.lineHeight, false, this.textColor)
            }
            .layoutWeight(1)
          }
          .width('100%')
          .padding({ left: blk.level * 14 })
          .alignItems(VerticalAlign.Top)
        } else if (blk.kind === 'table') {
          Column({ space: 0 }) {
            if (blk.tableHeaders.length > 0) {
              Row() {
                ForEach(blk.tableHeaders, (cell: string, cIdx: number) => {
                  Text(cell)
                    .fontSize(Math.max(11.5, this.fontSize - 1.5))
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.pal.fg)
                    .layoutWeight(1)
                    .padding({ left: 6, right: 6, top: 6, bottom: 6 })
                }, (cell: string, cIdx: number) => 'th_' + bIdx + '_' + cIdx)
              }
              .width('100%')
              .backgroundColor(this.pal.surface2)
            }
            ForEach(blk.tableRows, (row: string[], rIdx: number) => {
              Column() {
                Row().width('100%').height(0.5).backgroundColor(this.pal.lineSoft)
                Row() {
                  ForEach(row, (cell: string, cIdx: number) => {
                    Text(cell)
                      .fontSize(Math.max(11.5, this.fontSize - 1.5))
                      .fontColor(this.textColor)
                      .layoutWeight(1)
                      .padding({ left: 6, right: 6, top: 6, bottom: 6 })
                  }, (cell: string, cIdx: number) => 'td_' + bIdx + '_' + rIdx + '_' + cIdx)
                }
                .width('100%')
              }
              .width('100%')
            }, (_row: string[], rIdx: number) => 'tr_' + bIdx + '_' + rIdx)
          }
          .width('100%')
          .borderRadius(Tokens.rSm)
          .border({ width: 0.5, color: this.pal.lineSoft })
          .clip(true)
        } else {
          this.renderSpans(blk.spans, this.fontSize, this.lineHeight, false, this.textColor)
        }
      }, (blk: MdBlock, idx: number) => idx + '_' + blk.kind + '_' + blk.text.length + '_' + blk.spans.length)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }
}
