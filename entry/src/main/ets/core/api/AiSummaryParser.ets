import { extractFirstTimestampSec, parseTimestampToSec } from '../../common/MarkdownText';
import { AiOutlinePart, AiOutlinePoint, AiSummaryItem } from '../../common/Types';

const FALLBACK_OUTLINE_ONLY_SUMMARY: string = '已完成本视频 AI 章节提炼';
const FALLBACK_CORRUPTED_SUMMARY: string = '该条 AI 总结格式异常，请点击「重新总结」重试';

const SUMMARY_JSON_KEY_RE: RegExp =
  /(?:\\?"|'|“)(?:summary|conclusion|core_summary|one_sentence_summary|abstract|overview|outline|chapters|part_outline|sections|timeline|parts)(?:\\?"|'|”)\s*[:：]/i;
const UNQUOTED_SUMMARY_KEY_RE: RegExp =
  /\{\s*(?:summary|conclusion|core_summary|outline|chapters|part_outline|sections)\s*[:：]/i;
const OUTLINE_ARRAY_RE: RegExp =
  /\[\s*\{\s*(?:\\?"|'|“)(?:title|heading|name|timestamp|points|content)(?:\\?"|'|”)\s*[:：]/i;

const KNOWN_JSON_KEYS: Set<string> = new Set<string>([
  'summary', 'conclusion', 'core_summary', 'one_sentence_summary', 'abstract', 'overview',
  'outline', 'chapters', 'sections', 'part_outline', 'timeline', 'parts',
  'title', 'heading', 'name', 'timestamp', 'time', 'sec', 'start', 'start_time',
  'points', 'items', 'bullets', 'key_points', 'details', 'content', 'text', 'desc',
  'model_result', 'result', 'data', 'response', 'output'
]);

interface CandidateParseOutcome {
  item: AiSummaryItem;
  isStrict: boolean;
  score: number;
}

function asObj(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== null && v !== undefined && typeof v === 'object' && !Array.isArray(v)) {
    return v as Record<string, Object>;
  }
  return null;
}

function asStr(v: Object | undefined | null, fallback: string = ''): string {
  if (typeof v === 'string') {
    return v;
  }
  return fallback;
}

function cleanSingleLineText(raw: string): string {
  return raw.replace(/[\r\n\t]+/g, '').replace(/\s{2,}/g, ' ').trim();
}

function cleanSummaryParagraph(raw: string): string {
  return raw.replace(/\r\n/g, '\n').replace(/\r/g, '\n').replace(/\n{3,}/g, '\n\n').trim();
}

function isWsChar(c: string): boolean {
  return c === ' ' || c === '\t' || c === '\r' || c === '\n';
}

function skipWs(src: string, start: number): number {
  let i: number = start;
  const len: number = src.length;
  while (i < len && isWsChar(src.charAt(i))) {
    i += 1;
  }
  return i;
}

function isHexDigit(c: string): boolean {
  return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
}

function hasFourHexDigits(src: string, start: number): boolean {
  if (start + 4 > src.length) {
    return false;
  }
  return isHexDigit(src.charAt(start)) &&
    isHexDigit(src.charAt(start + 1)) &&
    isHexDigit(src.charAt(start + 2)) &&
    isHexDigit(src.charAt(start + 3));
}

function isJsonValueStartChar(c: string): boolean {
  return c === '"' || c === '“' || c === '”' || c === '{' || c === '[' || c === '-' ||
    (c >= '0' && c <= '9') || c === 't' || c === 'f' || c === 'n';
}

function isJsonAfterContainerCloseChar(c: string): boolean {
  return c === ',' || c === '，' || c === '}' || c === ']';
}

function parseFlexibleTimestamp(rawVal: Object | undefined): number {
  if (typeof rawVal === 'number' && Number.isFinite(rawVal) && rawVal >= 0) {
    return Math.floor(rawVal);
  }
  if (typeof rawVal === 'string') {
    const cleaned: string = rawVal.trim();
    if (cleaned !== '') {
      const parsed: number = parseTimestampToSec(cleaned);
      if (parsed >= 0) {
        return parsed;
      }
      const num: number = Number(cleaned);
      if (Number.isFinite(num) && num >= 0) {
        return Math.floor(num);
      }
    }
  }
  return -1;
}

/** 单遍安全反转义 JSON 字符串转义序列（避免链式 replace 误把 `\\t` 破坏成 `\ `） */
export function unescapeLooseJsonStr(raw: string): string {
  if (raw.indexOf('\\') < 0) {
    return raw;
  }
  let out: string = '';
  const len: number = raw.length;
  for (let i = 0; i < len; i++) {
    const ch: string = raw.charAt(i);
    if (ch !== '\\' || i + 1 >= len) {
      out += ch;
      continue;
    }
    const next: string = raw.charAt(i + 1);
    if (next === '"') {
      out += '"';
      i += 1;
    } else if (next === '\\') {
      out += '\\';
      i += 1;
    } else if (next === '/') {
      out += '/';
      i += 1;
    } else if (next === "'") {
      out += "'";
      i += 1;
    } else if (next === 'n') {
      out += '\n';
      i += 1;
    } else if (next === 'r') {
      i += 1;
    } else if (next === 't') {
      out += ' ';
      i += 1;
    } else if (next === 'b') {
      i += 1;
    } else if (next === 'f') {
      i += 1;
    } else if (next === 'u' && hasFourHexDigits(raw, i + 2)) {
      const code: number = parseInt(raw.substring(i + 2, i + 6), 16);
      if (Number.isFinite(code)) {
        out += String.fromCharCode(code);
        i += 5;
      } else {
        out += ch;
      }
    } else {
      out += ch;
    }
  }
  return out;
}

/** 判定文本是否疑似未解析的 AI 总结 JSON 载荷（覆盖多行/带前缀/双编码/单引号/纯章节数组/全角冒号形态） */
export function looksLikeAiSummaryJson(raw: string): boolean {
  const s: string = raw.trim();
  if (s === '') {
    return false;
  }
  if (OUTLINE_ARRAY_RE.test(s)) {
    return true;
  }
  if (UNQUOTED_SUMMARY_KEY_RE.test(s)) {
    return true;
  }
  if (SUMMARY_JSON_KEY_RE.test(s)) {
    if (s.indexOf('{') >= 0 || s.startsWith('```') || s.startsWith('"') || s.startsWith("'")) {
      return true;
    }
  }
  if (s.startsWith('{') || s.startsWith('```')) {
    return s.indexOf('"summary"') >= 0 || s.indexOf('"outline"') >= 0 ||
      s.indexOf('"chapters"') >= 0 || s.indexOf('"part_outline"') >= 0 ||
      s.indexOf('"sections"') >= 0 || s.indexOf('"conclusion"') >= 0 ||
      s.indexOf('\\"summary\\"') >= 0 || s.indexOf("'summary'") >= 0;
  }
  return false;
}

/**
 * 检验 `quoteStartIdx` 位置开始的引号串是否符合 JSON 对象键 `"key": <jsonValue>` 形态：
 * 既匹配合法属性键，又能准确排除正文内如 `"B200": 性能领先5倍` 或 `"B200"的差距` 的误判。
 */
function looksLikeJsonKeyAt(src: string, quoteStartIdx: number, requireKnownKey: boolean): boolean {
  const len: number = src.length;
  if (quoteStartIdx < 0 || quoteStartIdx >= len) {
    return false;
  }
  const openQ: string = src.charAt(quoteStartIdx);
  if (openQ !== '"' && openQ !== '“') {
    return false;
  }
  let endQ: number = -1;
  const maxKeyEnd: number = Math.min(len, quoteStartIdx + 52);
  for (let i = quoteStartIdx + 1; i < maxKeyEnd; i++) {
    const ch: string = src.charAt(i);
    if (ch === '\r' || ch === '\n' || ch === '\\') {
      return false;
    }
    if (ch === '"' || (openQ === '“' && ch === '”')) {
      endQ = i;
      break;
    }
  }
  if (endQ <= quoteStartIdx + 1) {
    return false;
  }
  const keyName: string = src.substring(quoteStartIdx + 1, endQ).trim();
  if (keyName === '' || keyName.length > 48) {
    return false;
  }
  if (/[。！？，；、]/.test(keyName)) {
    return false;
  }
  if (requireKnownKey && !KNOWN_JSON_KEYS.has(keyName.toLowerCase())) {
    return false;
  }
  const colonPos: number = skipWs(src, endQ + 1);
  if (colonPos >= len) {
    return false;
  }
  const colonCh: string = src.charAt(colonPos);
  if (colonCh !== ':' && colonCh !== '：') {
    return false;
  }
  const valPos: number = skipWs(src, colonPos + 1);
  if (valPos >= len) {
    return true;
  }
  return isJsonValueStartChar(src.charAt(valPos));
}

/** 检验数组元素内 `afterComma` 处的 `"` 是否真正开启了一个独立的新数组字符串元素（而非句内 `"A", "B"两项`） */
function looksLikeNextArrayStringAt(src: string, quoteStartIdx: number): boolean {
  const len: number = src.length;
  if (quoteStartIdx < 0 || quoteStartIdx >= len || src.charAt(quoteStartIdx) !== '"') {
    return false;
  }
  let esc: boolean = false;
  for (let i = quoteStartIdx + 1; i < len; i++) {
    const ch: string = src.charAt(i);
    if (esc) {
      esc = false;
      continue;
    }
    if (ch === '\\') {
      esc = true;
      continue;
    }
    if (ch === '"') {
      const afterPos: number = skipWs(src, i + 1);
      if (afterPos >= len) {
        return true;
      }
      const nextCh: string = src.charAt(afterPos);
      return nextCh === ',' || nextCh === '，' || nextCh === ']';
    }
  }
  // 若被截断在后续数组元素内部，视为合法下一个数组元素
  return true;
}

/**
 * 基于当前 JSON 语法角色（对象键 `key` / 对象值 `obj_val` / 数组项 `arr_val` / 顶层 `root`）
 * 精确判断字符串内遇到的双引号是否为闭合引号，彻底消除正文内 `"B200": ...`、`对比"A", "B"`、
 * `提出"降本", 2025年`、`[1, "a"]`、`{k: "v"}结构` 等导致的提前截断。
 */
function isLikelyClosingQuote(src: string, quoteIdx: number, strRole: string): boolean {
  const len: number = src.length;
  const j: number = skipWs(src, quoteIdx + 1);
  if (j >= len) {
    return true;
  }
  const next: string = src.charAt(j);
  const hadNewline: boolean = src.substring(quoteIdx + 1, j).indexOf('\n') >= 0 ||
    src.substring(quoteIdx + 1, j).indexOf('\r') >= 0;

  if (strRole === 'key') {
    return next === ':' || next === '：';
  }

  if (strRole === 'obj_val') {
    if (next === '}') {
      const afterClose: number = skipWs(src, j + 1);
      if (afterClose >= len || isJsonAfterContainerCloseChar(src.charAt(afterClose))) {
        return true;
      }
      // 兼容数组对象之间漏写逗号：`{"timestamp":10,"content":"要点1"}\n{"timestamp":20,...}`
      if (src.charAt(afterClose) === '{') {
        const innerKeyPos: number = skipWs(src, afterClose + 1);
        if (innerKeyPos < len && looksLikeJsonKeyAt(src, innerKeyPos, false)) {
          return true;
        }
      }
      // 兼容对象之后直接跟下一个对象属性（漏逗号）
      if ((src.charAt(afterClose) === '"' || src.charAt(afterClose) === '“') &&
        looksLikeJsonKeyAt(src, afterClose, false)) {
        return true;
      }
      return false;
    }
    if (next === ',' || next === '，') {
      const k: number = skipWs(src, j + 1);
      if (k >= len) {
        return true;
      }
      const afterComma: string = src.charAt(k);
      if (afterComma === '}') {
        return true;
      }
      if (afterComma === '"' || afterComma === '“') {
        return looksLikeJsonKeyAt(src, k, false);
      }
      return false;
    }
    // 兼容漏逗号的对象字段：`"summary":"核心总结"\n"outline":[...]` 或紧跟已知 schema 键
    if (next === '"' || next === '“') {
      if (hadNewline && looksLikeJsonKeyAt(src, j, false)) {
        return true;
      }
      if (j > quoteIdx + 1 && looksLikeJsonKeyAt(src, j, true)) {
        return true;
      }
    }
    return false;
  }

  if (strRole === 'arr_val') {
    if (next === ']') {
      const afterClose: number = skipWs(src, j + 1);
      if (afterClose >= len || isJsonAfterContainerCloseChar(src.charAt(afterClose))) {
        return true;
      }
      if ((src.charAt(afterClose) === '"' || src.charAt(afterClose) === '“') &&
        looksLikeJsonKeyAt(src, afterClose, false)) {
        return true;
      }
      return false;
    }
    if (next === ',' || next === '，') {
      const k: number = skipWs(src, j + 1);
      if (k >= len) {
        return true;
      }
      const afterComma: string = src.charAt(k);
      if (afterComma === ']' || afterComma === '{' || afterComma === '[' ||
        afterComma === '-' || (afterComma >= '0' && afterComma <= '9') ||
        afterComma === 't' || afterComma === 'f' || afterComma === 'n') {
        return true;
      }
      if (afterComma === '"') {
        return looksLikeNextArrayStringAt(src, k);
      }
      return false;
    }
    // 兼容数组字符串漏逗号：`"要点1"\n"要点2"`
    if (hadNewline && next === '"' && looksLikeNextArrayStringAt(src, j)) {
      return true;
    }
    return false;
  }

  // 兜底（root 级别）
  if (next === ':' || next === '：' || next === '}' || next === ']') {
    return true;
  }
  if (next === ',' || next === '，') {
    const k: number = skipWs(src, j + 1);
    return k >= len || isJsonValueStartChar(src.charAt(k)) || src.charAt(k) === '}' || src.charAt(k) === ']';
  }
  return false;
}

function stripIncompleteTrailingTokens(raw: string): string {
  let cleaned: string = raw.trimEnd();
  let guard: number = 0;
  while (guard < 12 && cleaned.length > 0) {
    guard += 1;
    const before: string = cleaned;
    // 移除悬空尾随逗号
    cleaned = cleaned.replace(/,\s*$/, '');
    // 移除尾部截断在数字小数点/负号/科学计数法或残缺字面量（tru/fals/nul）处的半截值
    cleaned = cleaned.replace(/([:\[,]\s*)(?:-|(?:\d+(?:\.\d*)?[eE][+-]?)|(?:\d+\.)|t(?:r(?:u)?)?|f(?:a(?:l(?:s)?)?)?|n(?:u(?:l)?)?)\s*$/, '$1');
    // 截断在 `"key":` 处时移除该不完整键值项
    cleaned = cleaned.replace(/(?:,\s*)?"(?:[^"\\]|\\.)*"\s*:\s*$/, '');
    // 截断在对象中孤立 `"key"` 处时（前导 `,` 或 `{` 且无冒号）移除该残缺键
    cleaned = cleaned.replace(/,\s*"(?:[^"\\]|\\.)*"\s*$/, '');
    cleaned = cleaned.replace(/(\{\s*)"(?:[^"\\]|\\.)*"\s*$/, '$1');
    cleaned = cleaned.trimEnd();
    if (cleaned === before) {
      break;
    }
  }
  return cleaned;
}

/**
 * 确定性 JSON 语法感知清洗与自修复引擎：
 * 1) 结合容器栈与键/值角色精确区分字符串闭合引号与正文内嵌英文双引号，自动转义未转义双引号；
 * 2) 自动转义字符串内原始换行（\r/\n）、制表符（\t）、非法反斜杠与非法/截断的 \u 转义；
 * 3) 自动归一化字符串外全角标点（：/，）与结构引号，并自动补齐漏写的属性/数组逗号；
 * 4) 自动移除尾随逗号与截断残留半截键/值/数字/字面量，并按栈逆序补全闭合引号与 `]`/`}`。
 */
export function repairMalformedJson(raw: string): string {
  const src: string = raw.replace(/^\uFEFF/, '').replace(/[\u200B-\u200D\uFEFF]/g, '').trim();
  if (src === '') {
    return '';
  }
  let out: string = '';
  let inStr: boolean = false;
  let strRole: string = 'root'; // 'key' | 'obj_val' | 'arr_val' | 'root'
  let strOpenQuote: string = '"';
  let escaped: boolean = false;
  const stack: string[] = [];
  // expect: 'value' | 'obj_key_or_end' | 'colon' | 'comma_or_end'
  let expect: string = 'value';
  const len: number = src.length;

  const maybeInsertMissingComma = (): void => {
    if (expect !== 'comma_or_end' || stack.length === 0) {
      return;
    }
    out += ',';
    const top: string = stack[stack.length - 1];
    expect = top === '{' ? 'obj_key_or_end' : 'value';
  };

  for (let i = 0; i < len; i++) {
    const ch: string = src.charAt(i);
    const code: number = src.charCodeAt(i);

    if (inStr) {
      if (escaped) {
        if (ch === 'u') {
          if (hasFourHexDigits(src, i + 1)) {
            out += '\\u';
          } else if (i + 1 >= len || (len - (i + 1) < 4 && /^[0-9a-fA-F]*$/.test(src.substring(i + 1)))) {
            // 截断在 \uXXXX 中途（如末尾 `\u4e`），丢弃残缺尾部避免 JSON.parse 抛异常
            escaped = false;
            i = len;
            break;
          } else {
            // 正文中的非 Unicode 转义（如 Windows 路径 `C:\users`），转义反斜杠
            out += '\\\\u';
          }
        } else if (ch === '"' || ch === '\\' || ch === '/' || ch === 'b' || ch === 'f' ||
          ch === 'n' || ch === 'r' || ch === 't') {
          out += '\\' + ch;
        } else if (ch === "'") {
          out += "'";
        } else if (ch === '\n' || ch === '\r') {
          out += '\\n';
        } else {
          out += '\\\\' + ch;
        }
        escaped = false;
        continue;
      }
      if (ch === '\\') {
        escaped = true;
        continue;
      }
      if (ch === '"' || (strOpenQuote === '“' && ch === '”')) {
        if (isLikelyClosingQuote(src, i, strRole)) {
          inStr = false;
          out += '"';
          expect = strRole === 'key' ? 'colon' : 'comma_or_end';
        } else {
          out += ch === '"' ? '\\"' : ch;
        }
        continue;
      }
      if (ch === '\n') {
        out += '\\n';
        continue;
      }
      if (ch === '\r') {
        if (i + 1 < len && src.charAt(i + 1) === '\n') {
          i += 1;
        }
        out += '\\n';
        continue;
      }
      if (ch === '\t') {
        out += '\\t';
        continue;
      }
      if (code < 0x20) {
        continue;
      }
      out += ch;
      continue;
    }

    // 字符串外空白
    if (isWsChar(ch)) {
      out += ch;
      continue;
    }

    // 字符串外全角标点归一化
    const normCh: string = ch === '：' ? ':' : (ch === '，' ? ',' : ch);

    if (normCh === '"' || normCh === '“') {
      maybeInsertMissingComma();
      inStr = true;
      strOpenQuote = normCh;
      if (stack.length > 0 && stack[stack.length - 1] === '{') {
        strRole = expect === 'obj_key_or_end' ? 'key' : 'obj_val';
      } else if (stack.length > 0 && stack[stack.length - 1] === '[') {
        strRole = 'arr_val';
      } else {
        strRole = 'root';
      }
      out += '"';
      continue;
    }

    if (normCh === '{' || normCh === '[') {
      maybeInsertMissingComma();
      stack.push(normCh);
      out += normCh;
      expect = normCh === '{' ? 'obj_key_or_end' : 'value';
      continue;
    }

    if (normCh === '}' || normCh === ']') {
      // 移除闭合括号前的悬空尾随逗号
      let trimEnd: number = out.length;
      while (trimEnd > 0 && isWsChar(out.charAt(trimEnd - 1))) {
        trimEnd -= 1;
      }
      if (trimEnd > 0 && out.charAt(trimEnd - 1) === ',') {
        out = out.substring(0, trimEnd - 1);
      }
      if (stack.length > 0) {
        const top: string = stack[stack.length - 1];
        if ((normCh === '}' && top === '{') || (normCh === ']' && top === '[')) {
          stack.pop();
        }
      }
      out += normCh;
      expect = 'comma_or_end';
      continue;
    }

    if (normCh === ':') {
      out += ':';
      expect = 'value';
      continue;
    }

    if (normCh === ',') {
      out += ',';
      if (stack.length > 0 && stack[stack.length - 1] === '{') {
        expect = 'obj_key_or_end';
      } else {
        expect = 'value';
      }
      continue;
    }

    // 处理原始字面量（数字 / true / false / null）
    maybeInsertMissingComma();
    let endLit: number = i + 1;
    while (endLit < len) {
      const lc: string = src.charAt(endLit);
      if ((lc >= '0' && lc <= '9') || (lc >= 'a' && lc <= 'z') || (lc >= 'A' && lc <= 'Z') ||
        lc === '.' || lc === '+' || lc === '-') {
        endLit += 1;
      } else {
        break;
      }
    }
    const token: string = src.substring(i, endLit);
    if (token === 'True') {
      out += 'true';
    } else if (token === 'False') {
      out += 'false';
    } else if (token === 'None') {
      out += 'null';
    } else {
      out += token;
    }
    i = endLit - 1;
    expect = 'comma_or_end';
  }

  // 若字符串在尾部被截断，先闭合未完成字符串
  if (inStr) {
    if (escaped) {
      escaped = false;
    }
    out += '"';
  }

  let cleaned: string = stripIncompleteTrailingTokens(out);

  // 重新统计最终未闭合括号并按逆序补齐
  const openBrackets: string[] = [];
  let scanInStr: boolean = false;
  let scanEsc: boolean = false;
  for (let i = 0; i < cleaned.length; i++) {
    const c: string = cleaned.charAt(i);
    if (scanInStr) {
      if (scanEsc) {
        scanEsc = false;
      } else if (c === '\\') {
        scanEsc = true;
      } else if (c === '"') {
        scanInStr = false;
      }
      continue;
    }
    if (c === '"') {
      scanInStr = true;
    } else if (c === '{' || c === '[') {
      openBrackets.push(c);
    } else if (c === '}' && openBrackets.length > 0 && openBrackets[openBrackets.length - 1] === '{') {
      openBrackets.pop();
    } else if (c === ']' && openBrackets.length > 0 && openBrackets[openBrackets.length - 1] === '[') {
      openBrackets.pop();
    }
  }
  for (let i = openBrackets.length - 1; i >= 0; i--) {
    cleaned += openBrackets[i] === '{' ? '}' : ']';
  }
  return cleaned;
}

/** 将 Python dict / JS 单引号对象（如 `{'summary': '...', 'outline': [...]}`）转换为双引号 JSON */
function convertSingleQuotedJson(raw: string): string {
  const src: string = raw.trim();
  if (src === '' || src.indexOf("'") < 0) {
    return '';
  }
  let out: string = '';
  let quoteMode: string = ''; // '' | "'" | '"'
  let esc: boolean = false;
  const len: number = src.length;

  for (let i = 0; i < len; i++) {
    const ch: string = src.charAt(i);
    if (quoteMode === "'") {
      if (esc) {
        if (ch === "'") {
          out += "'";
        } else if (ch === '"') {
          out += '\\"';
        } else {
          out += '\\' + ch;
        }
        esc = false;
        continue;
      }
      if (ch === '\\') {
        esc = true;
        continue;
      }
      if (ch === '"') {
        out += '\\"';
        continue;
      }
      if (ch === "'") {
        // 避免英文缩写 `It's` 中间单引号被误判为闭合
        const prevIsAlpha: boolean = i > 0 && /[a-zA-Z]/.test(src.charAt(i - 1));
        const nextIsAlpha: boolean = i + 1 < len && /[a-zA-Z]/.test(src.charAt(i + 1));
        if (prevIsAlpha && nextIsAlpha) {
          out += "'";
        } else {
          quoteMode = '';
          out += '"';
        }
        continue;
      }
      if (ch === '\n') {
        out += '\\n';
        continue;
      }
      if (ch === '\r') {
        continue;
      }
      out += ch;
      continue;
    }

    if (quoteMode === '"') {
      if (esc) {
        out += '\\' + ch;
        esc = false;
        continue;
      }
      if (ch === '\\') {
        esc = true;
        continue;
      }
      if (ch === '"') {
        quoteMode = '';
      }
      out += ch;
      continue;
    }

    if (ch === "'") {
      quoteMode = "'";
      out += '"';
      continue;
    }
    if (ch === '"') {
      quoteMode = '"';
      out += '"';
      continue;
    }
    if ((ch === 'T' || ch === 'F' || ch === 'N') && (i === 0 || !/[a-zA-Z0-9_]/.test(src.charAt(i - 1)))) {
      if (src.startsWith('True', i) && (i + 4 >= len || !/[a-zA-Z0-9_]/.test(src.charAt(i + 4)))) {
        out += 'true';
        i += 3;
        continue;
      }
      if (src.startsWith('False', i) && (i + 5 >= len || !/[a-zA-Z0-9_]/.test(src.charAt(i + 5)))) {
        out += 'false';
        i += 4;
        continue;
      }
      if (src.startsWith('None', i) && (i + 4 >= len || !/[a-zA-Z0-9_]/.test(src.charAt(i + 4)))) {
        out += 'null';
        i += 3;
        continue;
      }
    }
    out += ch;
  }
  if (quoteMode !== '') {
    out += '"';
  }
  return out;
}

/** 剥离模型推理标签残留（包括预填充 `<think>` 后仅输出 `</think>` 的孤立闭合标签） */
function stripInlineThinkPrefixForParser(raw: string): string {
  let s: string = raw.trim();
  const closeTags: string[] = ['</think>', '</thinking>', '</thought>'];
  for (let i = 0; i < closeTags.length; i++) {
    const tag: string = closeTags[i];
    const low: string = s.toLowerCase();
    const openTag: string = '<' + tag.substring(2);
    const closeIdx: number = low.lastIndexOf(tag);
    if (closeIdx >= 0) {
      const openIdx: number = low.indexOf(openTag);
      if (openIdx < 0 || openIdx > closeIdx) {
        const after: string = s.substring(closeIdx + tag.length).trim();
        if (after !== '') {
          s = after;
        }
      } else {
        const cleaned: string = (s.substring(0, openIdx) + s.substring(closeIdx + tag.length)).trim();
        if (cleaned !== '') {
          s = cleaned;
        }
      }
    }
  }
  return s;
}

/** 扫描平衡顶级容器（`{...}` 或 `[...]`），采用语法感知引号判断防止内嵌引号打乱深度计数 */
function scanBalancedTopContainers(base: string, openChar: string, closeChar: string): string[] {
  const out: string[] = [];
  let depth: number = 0;
  let inStr: boolean = false;
  let esc: boolean = false;
  let strRole: string = 'root';
  let expect: string = 'value';
  const stack: string[] = [];
  let startIdx: number = -1;

  for (let i = 0; i < base.length; i++) {
    const ch: string = base.charAt(i);
    if (inStr) {
      if (esc) {
        esc = false;
      } else if (ch === '\\') {
        esc = true;
      } else if (ch === '"' && isLikelyClosingQuote(base, i, strRole)) {
        inStr = false;
        expect = strRole === 'key' ? 'colon' : 'comma_or_end';
      }
      continue;
    }
    if (isWsChar(ch)) {
      continue;
    }
    if (ch === '"') {
      inStr = true;
      if (stack.length > 0 && stack[stack.length - 1] === '{') {
        strRole = expect === 'obj_key_or_end' ? 'key' : 'obj_val';
      } else if (stack.length > 0 && stack[stack.length - 1] === '[') {
        strRole = 'arr_val';
      } else {
        strRole = 'root';
      }
      continue;
    }
    if (ch === '{' || ch === '[') {
      if (depth === 0 && ch === openChar) {
        startIdx = i;
        depth = 1;
      } else if (depth > 0) {
        if (ch === openChar) {
          depth += 1;
        }
      }
      stack.push(ch);
      expect = ch === '{' ? 'obj_key_or_end' : 'value';
      continue;
    }
    if (ch === '}' || ch === ']') {
      if (stack.length > 0) {
        const top: string = stack[stack.length - 1];
        if ((ch === '}' && top === '{') || (ch === ']' && top === '[')) {
          stack.pop();
        }
      }
      expect = 'comma_or_end';
      if (depth > 0 && ch === closeChar) {
        depth -= 1;
        if (depth === 0 && startIdx >= 0) {
          out.push(base.substring(startIdx, i + 1));
          startIdx = -1;
        }
      }
      continue;
    }
    if (ch === ':' || ch === '：') {
      expect = 'value';
    } else if (ch === ',' || ch === '，') {
      expect = (stack.length > 0 && stack[stack.length - 1] === '{') ? 'obj_key_or_end' : 'value';
    } else {
      expect = 'comma_or_end';
    }
  }
  return out;
}

/** 扫描并提取文本中的全部候选 JSON 片段（围栏块 / 反转义双编码 / 平衡容器 / 完整尾部截断块 / 纯数组） */
function extractJsonCandidates(raw: string): string[] {
  const candidates: string[] = [];
  const seen: Set<string> = new Set<string>();
  const pushUnique = (s: string): void => {
    const trimmed: string = s.replace(/^\uFEFF/, '').trim();
    if (trimmed.length >= 2 && !seen.has(trimmed)) {
      seen.add(trimmed);
      candidates.push(trimmed);
    }
  };

  let base: string = stripInlineThinkPrefixForParser(raw.replace(/^\uFEFF/, '').trim());
  if (base === '') {
    return candidates;
  }

  // 0. 兼容二次编码或被反斜杠转义的 JSON（含在 600 字处截断的双编码 JSON 与无外层引号的 `{\"summary\":...}`）
  if (base.startsWith('"')) {
    let unwrappedOk: boolean = false;
    if (base.endsWith('"') && base.length >= 4) {
      try {
        const unwrapped: Object = JSON.parse(base) as Object;
        if (typeof unwrapped === 'string' && (unwrapped.indexOf('{') >= 0 || unwrapped.indexOf('[') >= 0)) {
          pushUnique(unwrapped);
          base = unwrapped.trim();
          unwrappedOk = true;
        }
      } catch (_e) {
      }
    }
    if (!unwrappedOk && base.indexOf('\\"') >= 0) {
      let stripped: string = base.substring(1);
      if (stripped.endsWith('"') && !stripped.endsWith('\\"')) {
        stripped = stripped.substring(0, stripped.length - 1);
      }
      const unescaped: string = unescapeLooseJsonStr(stripped).trim();
      if (unescaped.indexOf('{') >= 0 || unescaped.indexOf('[') >= 0) {
        pushUnique(unescaped);
        if (base.indexOf('{"') < 0) {
          base = unescaped;
        }
      }
    }
  } else if (base.indexOf('\\"') >= 0 && (base.indexOf('{\\"') >= 0 || base.indexOf('\\"summary\\"') >= 0 || base.indexOf('\\"outline\\"') >= 0)) {
    const unescaped: string = unescapeLooseJsonStr(base).trim();
    if (unescaped !== base && (unescaped.indexOf('{') >= 0 || unescaped.indexOf('[') >= 0)) {
      pushUnique(unescaped);
    }
  }

  // 1. 优先提取 Markdown 围栏代码块（支持 ```json / ```json5 / ```jsonc 及未闭合截断围栏）
  const fenceRe: RegExp = /```[a-zA-Z0-9_-]*\s*([\s\S]*?)```/g;
  let fm: RegExpExecArray | null = fenceRe.exec(base);
  while (fm !== null) {
    if (fm[1] !== undefined) {
      const inner: string = fm[1].trim();
      if (inner.indexOf('{') >= 0 || inner.indexOf('[') >= 0) {
        pushUnique(inner);
      }
    }
    fm = fenceRe.exec(base);
  }
  const openFenceIdx: number = base.indexOf('```');
  if (openFenceIdx >= 0) {
    const afterFence: string = base
      .substring(openFenceIdx)
      .replace(/^```[a-zA-Z0-9_-]*\s*/, '')
      .replace(/\s*```[\s\S]*$/, '')
      .trim();
    if (afterFence.indexOf('{') >= 0 || afterFence.indexOf('[') >= 0) {
      pushUnique(afterFence);
    }
  }

  // 2. 扫描平衡顶级 JSON 对象
  const balancedObjs: string[] = scanBalancedTopContainers(base, '{', '}');
  for (let i = 0; i < balancedObjs.length; i++) {
    pushUnique(balancedObjs[i]);
  }

  // 3. 兜底提取首个 `{` 至完整末尾（保留截断后的最后章节）与首个 `{` 至末尾 `}`
  const firstBrace: number = base.indexOf('{');
  if (firstBrace >= 0) {
    pushUnique(base.substring(firstBrace));
    const lastBrace: number = base.lastIndexOf('}');
    if (lastBrace > firstBrace) {
      pushUnique(base.substring(firstBrace, lastBrace + 1));
    }
  }

  // 4. 兼容模型直接返回章节数组 `[{"title":...,"points":[...]}]`
  const firstBracket: number = base.indexOf('[');
  if (firstBracket >= 0 && (firstBrace < 0 || firstBracket < firstBrace)) {
    const balancedArrs: string[] = scanBalancedTopContainers(base, '[', ']');
    for (let i = 0; i < balancedArrs.length; i++) {
      if (balancedArrs[i].indexOf('{') >= 0) {
        pushUnique(balancedArrs[i]);
      }
    }
    pushUnique(base.substring(firstBracket));
    const lastBracket: number = base.lastIndexOf(']');
    if (lastBracket > firstBracket) {
      pushUnique(base.substring(firstBracket, lastBracket + 1));
    }
  }

  return candidates;
}

function resolvePayloadRootObject(rawObj: Record<string, Object>): Record<string, Object> {
  const hasCoreKeys = (o: Record<string, Object>): boolean =>
    o['summary'] !== undefined || o['outline'] !== undefined ||
    o['chapters'] !== undefined || o['part_outline'] !== undefined ||
    o['sections'] !== undefined || o['conclusion'] !== undefined ||
    o['core_summary'] !== undefined || o['one_sentence_summary'] !== undefined ||
    o['abstract'] !== undefined || o['overview'] !== undefined ||
    o['timeline'] !== undefined || o['parts'] !== undefined;

  if (hasCoreKeys(rawObj)) {
    return rawObj;
  }
  const wrapperKeys: string[] = ['model_result', 'result', 'data', 'response', 'output'];
  for (let i = 0; i < wrapperKeys.length; i++) {
    const nested: Record<string, Object> | null = asObj(rawObj[wrapperKeys[i]]);
    if (nested !== null) {
      if (hasCoreKeys(nested)) {
        return nested;
      }
      const deeper: Record<string, Object> | null = asObj(nested['model_result'] ?? nested['result']);
      if (deeper !== null && hasCoreKeys(deeper)) {
        return deeper;
      }
    }
  }
  return rawObj;
}

function buildSummaryItemFromObject(
  rawObj: Record<string, Object>,
  bvid: string,
  title: string,
  cover: string,
  source: 'official' | 'custom',
  depth: number = 0
): AiSummaryItem | null {
  const obj: Record<string, Object> = resolvePayloadRootObject(rawObj);
  const summaryRaw: string =
    asStr(obj['summary']) ||
    asStr(obj['conclusion']) ||
    asStr(obj['core_summary']) ||
    asStr(obj['one_sentence_summary']) ||
    asStr(obj['abstract']) ||
    asStr(obj['overview']);
  let summary: string = cleanSummaryParagraph(summaryRaw);

  let outline: AiOutlinePart[] = [];
  const rawOutline: Object | undefined =
    obj['outline'] ?? obj['chapters'] ?? obj['sections'] ?? obj['part_outline'] ?? obj['timeline'] ?? obj['parts'];

  if (Array.isArray(rawOutline)) {
    for (let i = 0; i < rawOutline.length; i++) {
      const p: Record<string, Object> | null = asObj(rawOutline[i] as Object);
      if (p === null) {
        continue;
      }
      const pts: string[] = [];
      const ptItems: AiOutlinePoint[] = [];
      const rawPts: Object | undefined =
        p['points'] ?? p['part_outline'] ?? p['items'] ?? p['bullets'] ?? p['key_points'] ?? p['details'];
      if (Array.isArray(rawPts)) {
        for (let j = 0; j < rawPts.length; j++) {
          const itemRaw: Object = rawPts[j] as Object;
          const pObj: Record<string, Object> | null = asObj(itemRaw);
          if (pObj !== null) {
            const rawTxt: string =
              asStr(pObj['content']) || asStr(pObj['text']) || asStr(pObj['desc']) ||
              asStr(pObj['summary']) || asStr(pObj['title']);
            const txt: string = cleanSingleLineText(rawTxt);
            if (txt !== '') {
              pts.push(txt);
              const rawTsObj: Object | undefined =
                pObj['timestamp'] ?? pObj['time'] ?? pObj['sec'] ?? pObj['start'] ?? pObj['start_time'];
              let ptSec: number = parseFlexibleTimestamp(rawTsObj);
              if (ptSec < 0) {
                ptSec = extractFirstTimestampSec(txt);
              }
              ptItems.push(ptSec >= 0 ? { content: txt, timestamp: ptSec } : { content: txt });
            }
          } else {
            const s: string = cleanSingleLineText(String(itemRaw ?? ''));
            if (s !== '') {
              pts.push(s);
              const ptSec: number = extractFirstTimestampSec(s);
              ptItems.push(ptSec >= 0 ? { content: s, timestamp: ptSec } : { content: s });
            }
          }
        }
      }
      const partTsRaw: Object | undefined =
        p['timestamp'] ?? p['time'] ?? p['sec'] ?? p['start'] ?? p['start_time'];
      let partSec: number = parseFlexibleTimestamp(partTsRaw);
      if (partSec < 0 && ptItems.length > 0 && ptItems[0].timestamp !== undefined && ptItems[0].timestamp >= 0) {
        partSec = ptItems[0].timestamp;
      }
      if (partSec < 0) {
        partSec = 0;
      }
      const partTitleRaw: string = asStr(p['title']) || asStr(p['heading']) || asStr(p['name']);
      const partTitle: string = cleanSingleLineText(partTitleRaw);
      if (partTitle !== '' || pts.length > 0) {
        outline.push({
          title: partTitle !== '' ? partTitle : ('要点 ' + (outline.length + 1)),
          timestamp: partSec,
          points: pts,
          pointItems: ptItems
        });
      }
    }
  }

  // 若 summary 字段内部再次嵌套了一层 JSON 字符串（如 `{"summary":"{\"summary\":...}"}`），递归解包
  if (depth < 2 && summary !== '' && looksLikeAiSummaryJson(summary)) {
    const unwrapped: AiSummaryItem | null = parseAiSummaryPayloadInternal(summary, bvid, title, cover, source, depth + 1);
    if (unwrapped !== null && !looksLikeAiSummaryJson(unwrapped.summary)) {
      summary = unwrapped.summary;
      if (outline.length === 0 && unwrapped.outline.length > 0) {
        outline = unwrapped.outline;
      }
    } else if (outline.length > 0) {
      summary = '';
    }
  }

  if (summary === '' && outline.length === 0) {
    return null;
  }
  return {
    bvid: bvid,
    title: title,
    cover: cover,
    summary: summary !== '' ? summary : FALLBACK_OUTLINE_ONLY_SUMMARY,
    outline: outline,
    updatedAt: Date.now(),
    source: source
  };
}

function buildSummaryFromParsedValue(
  parsed: Object,
  bvid: string,
  title: string,
  cover: string,
  source: 'official' | 'custom',
  depth: number
): AiSummaryItem | null {
  if (Array.isArray(parsed)) {
    const wrapped: Record<string, Object> = {};
    wrapped['outline'] = parsed as Object;
    return buildSummaryItemFromObject(wrapped, bvid, title, cover, source, depth);
  }
  const obj: Record<string, Object> | null = asObj(parsed);
  if (obj === null) {
    return null;
  }
  return buildSummaryItemFromObject(obj, bvid, title, cover, source, depth);
}

/** 从指定引号起按语法感知规则读取完整 JSON 字符串值（兼容内嵌未转义引号与尾部截断） */
function readLooseJsonStringAt(src: string, openQuoteIdx: number, strRole: string): string {
  const len: number = src.length;
  if (openQuoteIdx < 0 || openQuoteIdx >= len || src.charAt(openQuoteIdx) !== '"') {
    return '';
  }
  let rawInner: string = '';
  let esc: boolean = false;
  for (let i = openQuoteIdx + 1; i < len; i++) {
    const ch: string = src.charAt(i);
    if (esc) {
      rawInner += '\\' + ch;
      esc = false;
      continue;
    }
    if (ch === '\\') {
      esc = true;
      continue;
    }
    if (ch === '"' && isLikelyClosingQuote(src, i, strRole)) {
      break;
    }
    rawInner += ch;
  }
  return unescapeLooseJsonStr(rawInner);
}

/** 极端容错兜底：当 JSON 严重损坏或深度截断仍无法 JSON.parse 时，采用语法感知扫描抽取核心结论与章节要点 */
function salvageSummaryFromBrokenJson(
  raw: string,
  bvid: string,
  title: string,
  cover: string,
  source: 'official' | 'custom'
): AiSummaryItem | null {
  let s: string = stripInlineThinkPrefixForParser(raw.trim());
  if (!looksLikeAiSummaryJson(s)) {
    return null;
  }
  if (s.indexOf('\\"') >= 0 && s.indexOf('"summary"') < 0) {
    s = unescapeLooseJsonStr(s);
  }

  let summary: string = '';
  const sumKeyRe: RegExp = /"(?:summary|conclusion|core_summary|one_sentence_summary|abstract|overview)"\s*[:：]\s*"/i;
  const sumKeyMatch: RegExpExecArray | null = sumKeyRe.exec(s);
  if (sumKeyMatch !== null) {
    const openQ: number = sumKeyMatch.index + sumKeyMatch[0].length - 1;
    summary = cleanSummaryParagraph(readLooseJsonStringAt(s, openQ, 'obj_val'));
  }

  const outline: AiOutlinePart[] = [];
  const outlineIdx: number = s.search(/"(?:outline|chapters|sections|part_outline|timeline|parts)"\s*[:：]/i);
  const slice: string = outlineIdx >= 0 ? s.substring(outlineIdx) : s;
  const chapterKeyRe: RegExp = /"(?:title|heading|name)"\s*[:：]\s*"/gi;
  const chapterStarts: number[] = [];
  const chapterTitles: string[] = [];
  let cm: RegExpExecArray | null = chapterKeyRe.exec(slice);
  while (cm !== null) {
    const openQ: number = cm.index + cm[0].length - 1;
    chapterStarts.push(cm.index);
    chapterTitles.push(cleanSingleLineText(readLooseJsonStringAt(slice, openQ, 'obj_val')));
    cm = chapterKeyRe.exec(slice);
  }

  for (let i = 0; i < chapterStarts.length; i++) {
    const segStart: number = chapterStarts[i];
    const segEnd: number = (i + 1 < chapterStarts.length) ? chapterStarts[i + 1] : slice.length;
    const seg: string = slice.substring(segStart, segEnd);
    let partTs: number = 0;
    const partTsMatch: RegExpMatchArray | null = seg.match(/"(?:timestamp|time|sec|start)"\s*[:：]\s*(?:"([^"]*)"|(\d+(?:\.\d+)?))/i);
    if (partTsMatch !== null) {
      const tsStr: string = partTsMatch[1] ?? partTsMatch[2] ?? '';
      const parsed: number = parseFlexibleTimestamp(tsStr);
      if (parsed >= 0) {
        partTs = parsed;
      }
    }
    const pts: string[] = [];
    const ptItems: AiOutlinePoint[] = [];
    const ptsIdx: number = seg.search(/"(?:points|part_outline|items|bullets|key_points|details)"\s*[:：]/i);
    const ptsSlice: string = ptsIdx >= 0 ? seg.substring(ptsIdx) : seg;
    const contentKeyRe: RegExp = /"(?:content|text|desc)"\s*[:：]\s*"/gi;
    let pm: RegExpExecArray | null = contentKeyRe.exec(ptsSlice);
    while (pm !== null) {
      const openQ: number = pm.index + pm[0].length - 1;
      const txt: string = cleanSingleLineText(readLooseJsonStringAt(ptsSlice, openQ, 'obj_val'));
      if (txt !== '') {
        let ptSec: number = -1;
        const lookBackStart: number = Math.max(0, pm.index - 64);
        const lookAheadEnd: number = Math.min(ptsSlice.length, openQ + txt.length + 64);
        const around: string = ptsSlice.substring(lookBackStart, lookAheadEnd);
        const tsM: RegExpMatchArray | null = around.match(/"(?:timestamp|time|sec|start)"\s*[:：]\s*(?:"([^"]*)"|(\d+(?:\.\d+)?))/i);
        if (tsM !== null) {
          ptSec = parseFlexibleTimestamp(tsM[1] ?? tsM[2] ?? '');
        }
        if (ptSec < 0) {
          ptSec = extractFirstTimestampSec(txt);
        }
        pts.push(txt);
        ptItems.push(ptSec >= 0 ? { content: txt, timestamp: ptSec } : { content: txt });
      }
      pm = contentKeyRe.exec(ptsSlice);
    }
    const chTitle: string = chapterTitles[i];
    if (chTitle !== '' || pts.length > 0) {
      outline.push({
        title: chTitle !== '' ? chTitle : ('要点 ' + (outline.length + 1)),
        timestamp: partTs,
        points: pts,
        pointItems: ptItems
      });
    }
  }

  if (summary !== '' && looksLikeAiSummaryJson(summary)) {
    summary = '';
  }
  if (summary === '' && outline.length === 0) {
    return null;
  }
  return {
    bvid: bvid,
    title: title,
    cover: cover,
    summary: summary !== '' ? summary : FALLBACK_OUTLINE_ONLY_SUMMARY,
    outline: outline,
    updatedAt: Date.now(),
    source: source
  };
}

function scoreParsedSummary(item: AiSummaryItem, isStrict: boolean): number {
  if (looksLikeAiSummaryJson(item.summary)) {
    return -1;
  }
  let totalPoints: number = 0;
  for (let i = 0; i < item.outline.length; i++) {
    totalPoints += item.outline[i].points.length;
  }
  const hasRealSummary: boolean = item.summary !== '' && item.summary !== FALLBACK_OUTLINE_ONLY_SUMMARY;
  let score: number = item.outline.length * 1000 + totalPoints * 120;
  if (hasRealSummary) {
    score += 500 + Math.min(200, item.summary.length);
  }
  if (isStrict) {
    score += 50;
  }
  return score;
}

function parseAiSummaryPayloadInternal(
  raw: string,
  bvid: string,
  title: string,
  cover: string,
  source: 'official' | 'custom',
  depth: number
): AiSummaryItem | null {
  const candidates: string[] = extractJsonCandidates(raw);
  let best: CandidateParseOutcome | null = null;

  const consider = (built: AiSummaryItem | null, isStrict: boolean): void => {
    if (built === null) {
      return;
    }
    const sc: number = scoreParsedSummary(built, isStrict);
    if (sc < 0) {
      return;
    }
    if (best === null || sc > best.score) {
      best = { item: built, isStrict: isStrict, score: sc };
    }
  };

  for (let i = 0; i < candidates.length; i++) {
    const cand: string = candidates[i];
    let strictOk: boolean = false;
    // 1. 优先严格解析
    try {
      const parsedVal: Object = JSON.parse(cand) as Object;
      const built: AiSummaryItem | null = buildSummaryFromParsedValue(parsedVal, bvid, title, cover, source, depth);
      if (built !== null) {
        consider(built, true);
        strictOk = true;
      }
    } catch (_strictErr) {
    }

    if (strictOk) {
      continue;
    }

    // 2. 语法感知清洗 / 修复畸形、内嵌引号、漏逗号、全角标点与截断 JSON
    let repairOk: boolean = false;
    try {
      const repaired: string = repairMalformedJson(cand);
      if (repaired !== '' && repaired !== cand) {
        const parsedVal: Object = JSON.parse(repaired) as Object;
        const built: AiSummaryItem | null = buildSummaryFromParsedValue(parsedVal, bvid, title, cover, source, depth);
        if (built !== null) {
          consider(built, false);
          repairOk = true;
        }
      }
    } catch (_repairErr) {
    }

    // 3. 兼容 Python dict / JS 单引号对象形态
    if (!repairOk && cand.indexOf("'") >= 0) {
      try {
        const dblQuoted: string = convertSingleQuotedJson(cand);
        if (dblQuoted !== '') {
          const repairedSq: string = repairMalformedJson(dblQuoted);
          if (repairedSq !== '') {
            const parsedVal: Object = JSON.parse(repairedSq) as Object;
            const built: AiSummaryItem | null = buildSummaryFromParsedValue(parsedVal, bvid, title, cover, source, depth);
            consider(built, false);
          }
        }
      } catch (_sqErr) {
      }
    }
  }

  if (best !== null) {
    return (best as CandidateParseOutcome).item;
  }

  // 4. 终极容错抽取
  return salvageSummaryFromBrokenJson(raw, bvid, title, cover, source);
}

/**
 * 解析自定义模型或兜底文本中的 AI 结构化总结 JSON：
 * 依次评估全部候选片段（严格 JSON.parse -> 语法感知修复 -> 单引号转换 -> 容错字段抽取）并择优返回最完整结构，
 * 彻底杜绝前端直接展示原始 JSON 代码或丢失已输出章节。
 */
export function parseAiSummaryPayload(
  raw: string,
  bvid: string,
  title: string,
  cover: string,
  source: 'official' | 'custom' = 'custom'
): AiSummaryItem | null {
  return parseAiSummaryPayloadInternal(raw, bvid, title, cover, source, 0);
}

/**
 * 归一化历史缓存或展示态中的 AI 总结条目：
 * - 无论 outline 是否为空，只要 summary 字段疑似包含未解析 JSON，一律无损解析修复并保留更完整的章节时间轴；
 * - 若历史损坏记录彻底无法还原，降级为友好中文提示，严禁向界面裸露原始 JSON 代码。
 */
export function normalizeAiSummaryItem(item: AiSummaryItem): AiSummaryItem {
  const safeSummary: string = typeof item.summary === 'string' ? item.summary : '';
  const safeOutline: AiOutlinePart[] = Array.isArray(item.outline) ? item.outline : [];
  if (!looksLikeAiSummaryJson(safeSummary)) {
    if (safeSummary !== item.summary || safeOutline !== item.outline) {
      return {
        bvid: item.bvid,
        title: item.title,
        cover: item.cover,
        summary: safeSummary,
        outline: safeOutline,
        updatedAt: item.updatedAt,
        source: item.source
      };
    }
    return item;
  }
  const srcKind: 'official' | 'custom' = item.source === 'official' ? 'official' : 'custom';
  const recovered: AiSummaryItem | null = parseAiSummaryPayload(
    safeSummary,
    item.bvid,
    item.title,
    item.cover,
    srcKind
  );
  if (recovered !== null && !looksLikeAiSummaryJson(recovered.summary)) {
    const mergedOutline: AiOutlinePart[] = recovered.outline.length >= safeOutline.length
      ? recovered.outline
      : safeOutline;
    return {
      bvid: recovered.bvid,
      title: recovered.title,
      cover: recovered.cover,
      summary: recovered.summary,
      outline: mergedOutline,
      updatedAt: item.updatedAt > 0 ? item.updatedAt : recovered.updatedAt,
      source: srcKind
    };
  }
  return {
    bvid: item.bvid,
    title: item.title,
    cover: item.cover,
    summary: safeOutline.length > 0 ? FALLBACK_OUTLINE_ONLY_SUMMARY : FALLBACK_CORRUPTED_SUMMARY,
    outline: safeOutline,
    updatedAt: item.updatedAt,
    source: srcKind
  };
}
