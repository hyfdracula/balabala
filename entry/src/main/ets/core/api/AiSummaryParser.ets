import { extractFirstTimestampSec, parseTimestampToSec } from '../../common/MarkdownText';
import { AiOutlinePart, AiOutlinePoint, AiSummaryItem } from '../../common/Types';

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

/** 判定文本是否疑似未解析的 AI 总结 JSON 载荷 */
export function looksLikeAiSummaryJson(raw: string): boolean {
  const s: string = raw.trim();
  if (s === '') {
    return false;
  }
  const hasJsonLead: boolean = s.startsWith('{') || s.startsWith('```') || s.indexOf('{"summary"') >= 0 ||
    s.indexOf('{ "summary"') >= 0 || s.indexOf('"outline"') >= 0;
  if (!hasJsonLead) {
    return false;
  }
  return s.indexOf('"summary"') >= 0 || s.indexOf('"outline"') >= 0 ||
    s.indexOf('"chapters"') >= 0 || s.indexOf('"part_outline"') >= 0 ||
    s.indexOf('"sections"') >= 0;
}

/**
 * 判断处于 JSON 字符串内部遇到的双引号是否更可能是合法字符串闭合引号：
 * 向后跳过空白字符后，若紧跟结构分隔符（`}`、`]`、`:`、`,` 或文本结束），且在 `,` 场景下其后符合对象键/数组项起始特征，则视为闭合引号。
 */
function isLikelyClosingQuote(src: string, quoteIdx: number): boolean {
  const len: number = src.length;
  let j: number = quoteIdx + 1;
  while (j < len) {
    const c: string = src.charAt(j);
    if (c === ' ' || c === '\t' || c === '\r' || c === '\n') {
      j += 1;
      continue;
    }
    break;
  }
  if (j >= len) {
    return true;
  }
  const next: string = src.charAt(j);
  if (next === ':' || next === '}' || next === ']') {
    return true;
  }
  if (next === ',') {
    let k: number = j + 1;
    while (k < len) {
      const c2: string = src.charAt(k);
      if (c2 === ' ' || c2 === '\t' || c2 === '\r' || c2 === '\n') {
        k += 1;
        continue;
      }
      break;
    }
    if (k >= len) {
      return true;
    }
    const afterComma: string = src.charAt(k);
    return afterComma === '"' || afterComma === '{' || afterComma === '[' ||
      afterComma === '}' || afterComma === ']' || afterComma === '-' ||
      (afterComma >= '0' && afterComma <= '9') ||
      afterComma === 't' || afterComma === 'f' || afterComma === 'n';
  }
  return false;
}

/**
 * 确定性 JSON 清洗与自修复引擎：
 * 1) 自动转义字符串字面量内的原始换行符（\r/\n）、制表符（\t）及控制字符；
 * 2) 自动修复字符串内非法反斜杠转义（如 \'）与未转义的英文双引号；
 * 3) 自动移除对象/数组末尾多余逗号；
 * 4) 若模型因 max_tokens 触发截断导致括号/引号未闭合，自动裁除尾部悬空残片并按栈逆序补全闭合引号与 `]`/`}`。
 */
export function repairMalformedJson(raw: string): string {
  const src: string = raw.replace(/^\uFEFF/, '').replace(/[\u200B-\u200D\uFEFF]/g, '').trim();
  if (src === '') {
    return '';
  }
  let out: string = '';
  let inStr: boolean = false;
  let escaped: boolean = false;
  const stack: string[] = [];
  const len: number = src.length;

  for (let i = 0; i < len; i++) {
    const ch: string = src.charAt(i);
    const code: number = src.charCodeAt(i);
    if (inStr) {
      if (escaped) {
        if (ch === '"' || ch === '\\' || ch === '/' || ch === 'b' || ch === 'f' ||
          ch === 'n' || ch === 'r' || ch === 't' || ch === 'u') {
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
      if (ch === '"') {
        if (isLikelyClosingQuote(src, i)) {
          inStr = false;
          out += '"';
        } else {
          out += '\\"';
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

    if (ch === '"') {
      inStr = true;
      out += '"';
      continue;
    }
    if (ch === '{' || ch === '[') {
      stack.push(ch);
      out += ch;
      continue;
    }
    if (ch === '}' || ch === ']') {
      // 移除闭合括号前的悬空尾随逗号
      let trimEnd: number = out.length;
      while (trimEnd > 0) {
        const prev: string = out.charAt(trimEnd - 1);
        if (prev === ' ' || prev === '\t' || prev === '\r' || prev === '\n') {
          trimEnd -= 1;
        } else {
          break;
        }
      }
      if (trimEnd > 0 && out.charAt(trimEnd - 1) === ',') {
        out = out.substring(0, trimEnd - 1);
      }
      if (stack.length > 0) {
        const top: string = stack[stack.length - 1];
        if ((ch === '}' && top === '{') || (ch === ']' && top === '[')) {
          stack.pop();
        }
      }
      out += ch;
      continue;
    }
    out += ch;
  }

  // 若字符串在尾部被截断，先闭合未完成字符串
  if (inStr) {
    if (escaped) {
      // 丢弃孤立尾部反斜杠
      escaped = false;
    }
    out += '"';
  }

  // 清理截断留下的悬空逗号、冒号或未配对对象键名
  let cleaned: string = out.trimEnd();
  let guard: number = 0;
  while (guard < 8 && cleaned.length > 0) {
    guard += 1;
    const before: string = cleaned;
    cleaned = cleaned.replace(/,\s*$/, '');
    // 截断在 `"key":` 处时移除该不完整键值项
    cleaned = cleaned.replace(/(?:,\s*)?"(?:[^"\\]|\\.)*"\s*:\s*$/, '');
    // 截断在对象中孤立 `"key"` 处时（前导 `{` 或 `,` 且无冒号）移除该残缺键
    if (stack.length > 0 && stack[stack.length - 1] === '{') {
      cleaned = cleaned.replace(/,\s*"(?:[^"\\]|\\.)*"\s*$/, '');
    }
    cleaned = cleaned.trimEnd();
    if (cleaned === before) {
      break;
    }
  }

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

/** 扫描并提取文本中的全部候选 JSON 片段（优先围栏代码块 -> 平衡大括号块 -> 首 `{` 至尾 `}` / 截断末尾） */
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

  let base: string = raw.replace(/^\uFEFF/, '').trim();
  if (base === '') {
    return candidates;
  }

  // 兼容二次编码的 JSON 字符串（如 `"{\"summary\":...}"`）
  if (base.startsWith('"') && base.endsWith('"')) {
    try {
      const unwrapped: Object = JSON.parse(base) as Object;
      if (typeof unwrapped === 'string' && unwrapped.indexOf('{') >= 0) {
        pushUnique(unwrapped);
        base = unwrapped.trim();
      }
    } catch (_e) {
    }
  }

  // 1. 优先提取 Markdown 围栏代码块 ```json ... ```
  const fenceRe: RegExp = /```(?:json|JSON)?\s*([\s\S]*?)```/g;
  let fm: RegExpExecArray | null = fenceRe.exec(base);
  while (fm !== null) {
    if (fm[1] !== undefined) {
      const inner: string = fm[1].trim();
      if (inner.indexOf('{') >= 0) {
        pushUnique(inner);
      }
    }
    fm = fenceRe.exec(base);
  }
  // 兼容未闭合的围栏代码块（如 ```json\n{"summary":... 被截断）
  const openFenceIdx: number = base.indexOf('```');
  if (openFenceIdx >= 0) {
    const afterFence: string = base.substring(openFenceIdx).replace(/^```[a-zA-Z]*\s*/, '').replace(/\s*```[\s\S]*$/, '').trim();
    if (afterFence.indexOf('{') >= 0) {
      pushUnique(afterFence);
    }
  }

  // 2. 扫描包含 summary/outline 的平衡顶级 JSON 对象
  let depth: number = 0;
  let inStr: boolean = false;
  let esc: boolean = false;
  let objStart: number = -1;
  for (let i = 0; i < base.length; i++) {
    const ch: string = base.charAt(i);
    if (inStr) {
      if (esc) {
        esc = false;
      } else if (ch === '\\') {
        esc = true;
      } else if (ch === '"' && isLikelyClosingQuote(base, i)) {
        inStr = false;
      }
      continue;
    }
    if (ch === '"') {
      inStr = true;
      continue;
    }
    if (ch === '{') {
      if (depth === 0) {
        objStart = i;
      }
      depth += 1;
    } else if (ch === '}') {
      if (depth > 0) {
        depth -= 1;
        if (depth === 0 && objStart >= 0) {
          pushUnique(base.substring(objStart, i + 1));
          objStart = -1;
        }
      }
    }
  }

  // 3. 兜底提取首个 `{` 至末尾 `}` 以及首个 `{` 至完整末尾（覆盖截断 JSON）
  const firstBrace: number = base.indexOf('{');
  if (firstBrace >= 0) {
    const lastBrace: number = base.lastIndexOf('}');
    if (lastBrace > firstBrace) {
      pushUnique(base.substring(firstBrace, lastBrace + 1));
    }
    pushUnique(base.substring(firstBrace));
  }
  return candidates;
}

function resolvePayloadRootObject(rawObj: Record<string, Object>): Record<string, Object> {
  const hasCoreKeys = (o: Record<string, Object>): boolean =>
    o['summary'] !== undefined || o['outline'] !== undefined ||
    o['chapters'] !== undefined || o['part_outline'] !== undefined ||
    o['sections'] !== undefined || o['conclusion'] !== undefined;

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
  source: 'official' | 'custom'
): AiSummaryItem | null {
  const obj: Record<string, Object> = resolvePayloadRootObject(rawObj);
  const summaryRaw: string =
    asStr(obj['summary']) ||
    asStr(obj['conclusion']) ||
    asStr(obj['core_summary']) ||
    asStr(obj['one_sentence_summary']) ||
    asStr(obj['abstract']) ||
    asStr(obj['overview']);
  const summary: string = cleanSummaryParagraph(summaryRaw);

  const outline: AiOutlinePart[] = [];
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

  if (summary === '' && outline.length === 0) {
    return null;
  }
  return {
    bvid: bvid,
    title: title,
    cover: cover,
    summary: summary !== '' ? summary : '已完成本视频 AI 章节提炼',
    outline: outline,
    updatedAt: Date.now(),
    source: source
  };
}

function unescapeLooseJsonStr(raw: string): string {
  return raw
    .replace(/\\"/g, '"')
    .replace(/\\n/g, '\n')
    .replace(/\\r/g, '')
    .replace(/\\t/g, ' ')
    .replace(/\\\\/g, '\\');
}

/** 极端容错兜底：当 JSON 严重损坏或深度截断仍无法 JSON.parse 时，直接按字段边界抽取核心结论与章节要点 */
function salvageSummaryFromBrokenJson(
  raw: string,
  bvid: string,
  title: string,
  cover: string,
  source: 'official' | 'custom'
): AiSummaryItem | null {
  const s: string = raw.trim();
  if (!looksLikeAiSummaryJson(s)) {
    return null;
  }
  let summary: string = '';
  const sumMatch: RegExpMatchArray | null = s.match(/"(?:summary|conclusion|core_summary)"\s*:\s*"([\s\S]*?)"(?=\s*[,}])/);
  if (sumMatch !== null && sumMatch[1] !== undefined) {
    summary = cleanSummaryParagraph(unescapeLooseJsonStr(sumMatch[1]));
  }

  const outline: AiOutlinePart[] = [];
  const outlineIdx: number = s.indexOf('"outline"');
  const slice: string = outlineIdx >= 0 ? s.substring(outlineIdx) : s;
  const chapterRe: RegExp = /"title"\s*:\s*"([\s\S]*?)"(?=\s*[,}])/g;
  const chapterStarts: number[] = [];
  const chapterTitles: string[] = [];
  let cm: RegExpExecArray | null = chapterRe.exec(slice);
  while (cm !== null) {
    chapterStarts.push(cm.index);
    chapterTitles.push(cleanSingleLineText(unescapeLooseJsonStr(cm[1] ?? '')));
    cm = chapterRe.exec(slice);
  }

  for (let i = 0; i < chapterStarts.length; i++) {
    const segStart: number = chapterStarts[i];
    const segEnd: number = (i + 1 < chapterStarts.length) ? chapterStarts[i + 1] : slice.length;
    const seg: string = slice.substring(segStart, segEnd);
    let partTs: number = 0;
    const partTsMatch: RegExpMatchArray | null = seg.match(/"timestamp"\s*:\s*(?:"([^"]*)"|(\d+(?:\.\d+)?))/);
    if (partTsMatch !== null) {
      const tsStr: string = partTsMatch[1] ?? partTsMatch[2] ?? '';
      const parsed: number = parseFlexibleTimestamp(tsStr);
      if (parsed >= 0) {
        partTs = parsed;
      }
    }
    const pts: string[] = [];
    const ptItems: AiOutlinePoint[] = [];
    const ptsIdx: number = seg.indexOf('"points"');
    const ptsSlice: string = ptsIdx >= 0 ? seg.substring(ptsIdx) : seg;
    const ptObjRe: RegExp = /\{[^{}]*"content"\s*:\s*"([\s\S]*?)"[^{}]*\}/g;
    let pm: RegExpExecArray | null = ptObjRe.exec(ptsSlice);
    while (pm !== null) {
      const rawBlock: string = pm[0];
      const txt: string = cleanSingleLineText(unescapeLooseJsonStr(pm[1] ?? ''));
      if (txt !== '') {
        let ptSec: number = -1;
        const tsM: RegExpMatchArray | null = rawBlock.match(/"timestamp"\s*:\s*(?:"([^"]*)"|(\d+(?:\.\d+)?))/);
        if (tsM !== null) {
          ptSec = parseFlexibleTimestamp(tsM[1] ?? tsM[2] ?? '');
        }
        if (ptSec < 0) {
          ptSec = extractFirstTimestampSec(txt);
        }
        pts.push(txt);
        ptItems.push(ptSec >= 0 ? { content: txt, timestamp: ptSec } : { content: txt });
      }
      pm = ptObjRe.exec(ptsSlice);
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

  if (summary === '' && outline.length === 0) {
    return null;
  }
  return {
    bvid: bvid,
    title: title,
    cover: cover,
    summary: summary !== '' ? summary : '已完成本视频 AI 章节提炼',
    outline: outline,
    updatedAt: Date.now(),
    source: source
  };
}

/**
 * 解析自定义模型或兜底文本中的 AI 结构化总结 JSON：
 * 依次尝试严格 JSON.parse -> 确定性 JSON 修复（转义换行/内嵌引号/去尾逗号/截断自动闭合）-> 容错字段抽取，
 * 彻底杜绝前端直接展示原始 JSON 代码。
 */
export function parseAiSummaryPayload(
  raw: string,
  bvid: string,
  title: string,
  cover: string,
  source: 'official' | 'custom' = 'custom'
): AiSummaryItem | null {
  const candidates: string[] = extractJsonCandidates(raw);
  let bestPartial: AiSummaryItem | null = null;
  for (let i = 0; i < candidates.length; i++) {
    const cand: string = candidates[i];
    // 1. 优先严格解析
    try {
      const parsedObj = asObj(JSON.parse(cand) as Object);
      if (parsedObj !== null) {
        const built: AiSummaryItem | null = buildSummaryItemFromObject(parsedObj, bvid, title, cover, source);
        if (built !== null) {
          if (built.outline.length > 0) {
            return built;
          }
          if (bestPartial === null) {
            bestPartial = built;
          }
        }
      }
    } catch (_strictErr) {
    }

    // 2. 修复畸形 / 含原始换行 / 截断 JSON 后再解析
    try {
      const repaired: string = repairMalformedJson(cand);
      if (repaired !== '' && repaired !== cand) {
        const parsedObj = asObj(JSON.parse(repaired) as Object);
        if (parsedObj !== null) {
          const built: AiSummaryItem | null = buildSummaryItemFromObject(parsedObj, bvid, title, cover, source);
          if (built !== null) {
            if (built.outline.length > 0) {
              return built;
            }
            if (bestPartial === null) {
              bestPartial = built;
            }
          }
        }
      }
    } catch (_repairErr) {
    }
  }

  if (bestPartial !== null) {
    return bestPartial;
  }

  // 3. 终极容错抽取
  return salvageSummaryFromBrokenJson(raw, bvid, title, cover, source);
}

/** 归一化历史缓存或展示态中的 AI 总结条目：若旧版本将原始 JSON 误存入 summary 字段，读取/渲染时自动无损修复 */
export function normalizeAiSummaryItem(item: AiSummaryItem): AiSummaryItem {
  if (item.outline.length === 0 && looksLikeAiSummaryJson(item.summary)) {
    const recovered: AiSummaryItem | null = parseAiSummaryPayload(
      item.summary,
      item.bvid,
      item.title,
      item.cover,
      item.source === 'official' ? 'official' : 'custom'
    );
    if (recovered !== null) {
      recovered.updatedAt = item.updatedAt > 0 ? item.updatedAt : recovered.updatedAt;
      return recovered;
    }
  }
  return item;
}
