import { EmoteInputSpanLike } from './EmoteInputCodec';
import { CommentItem, CommentJumpLink } from './Types';

/**
 * 评论区 @ 提及纯逻辑引擎（零 HarmonyOS SDK 依赖，支持 Node 单测 100% 回归）：
 * - 优先跟随全局主题强调色（及浅色/深色/纯黑 OLED 对应色值），并保留深浅色高对比度兜底令牌；
 * - 从 REST `content.at_name_to_mid` / `content.members` 与 gRPC `Content.at_name_to_mid` / `menber`
 *   抽取规范化 `CommentJumpLink(kind='mention')`；
 * - 边界安全扫描正文 `@用户名`（自动排除邮箱地址，优先精确边界匹配防前缀误伤，兼容紧凑中文无空格）；
 * - 支持 `EmoteRichInput` 输入期实时捕获光标处 `@查询词`、计算主题色高亮 Span 区间、
 *   以及提交前过滤与收集 `at_name_to_mid` 载荷。
 */

export const COMMENT_MENTION_COLOR_LIGHT: string = '#0078C8';
export const COMMENT_MENTION_COLOR_DARK: string = '#4DB6FF';
export const COMMENT_MENTION_SOFT_LIGHT: string = '#1A0078C8';
export const COMMENT_MENTION_SOFT_DARK: string = '#264DB6FF';
export const COMMENT_MENTION_MAX_SEND: number = 10;

export interface CommentMentionUser {
  mid: number;
  uname: string;
  face: string;
  sign?: string;
  officialVerify?: number;
  sourceTag?: string;
}

export interface CommentMentionPair {
  uname: string;
  mid: number;
}

export interface MentionPlainMatch {
  start: number;
  end: number;
  rawText: string;
  link: CommentJumpLink;
}

export interface ActiveMentionSpanQuery {
  replaceStart: number;
  replaceEnd: number;
  query: string;
}

export interface EditorMentionHighlightRange {
  start: number;
  end: number;
  uname: string;
}

function asObj(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== null && v !== undefined && typeof v === 'object' && !Array.isArray(v)) {
    return v as Record<string, Object>;
  }
  return null;
}

function asStr(v: Object | undefined | null): string {
  if (v === null || v === undefined) {
    return '';
  }
  return String(v);
}

function asPosInt(v: Object | undefined | null): number {
  if (typeof v === 'number' && Number.isFinite(v) && v > 0) {
    return Math.floor(v);
  }
  if (typeof v === 'string') {
    const clean: string = v.trim();
    if (/^\d+$/.test(clean)) {
      const n: number = Number(clean);
      if (Number.isFinite(n) && n > 0) {
        return Math.floor(n);
      }
    }
  }
  return 0;
}

/**
 * 返回评论区 `@id` 提及文字颜色：
 * - 优先跟随当前主题强调色（`accentColor`，与评论区链接、时间戳及全站 8 套主题色保持一致）；
 * - 缺省或空串时回退至深浅色高对比度兜底色。
 */
export function resolveCommentMentionColor(isDark: boolean, accentColor?: string): string {
  if (accentColor !== undefined) {
    const clean: string = accentColor.trim();
    if (clean !== '') {
      return clean;
    }
  }
  return isDark ? COMMENT_MENTION_COLOR_DARK : COMMENT_MENTION_COLOR_LIGHT;
}

/**
 * 返回评论区 `@` 提及辅助高亮浅底色（用于 `@` 按钮激活态与候选人标签底色）：
 * - 优先跟随当前主题强调色浅底（`accentSoftColor`，即 `pal.accentSoft`）；
 * - 缺省或空串时回退至深浅色兜底浅底。
 */
export function resolveCommentMentionSoftColor(isDark: boolean, accentSoftColor?: string): string {
  if (accentSoftColor !== undefined) {
    const clean: string = accentSoftColor.trim();
    if (clean !== '') {
      return clean;
    }
  }
  return isDark ? COMMENT_MENTION_SOFT_DARK : COMMENT_MENTION_SOFT_LIGHT;
}

/** 规范化被 @ 用户名（去除首尾空白与可能冗余的前导 `@`）。 */
export function normalizeMentionUname(raw: string): string {
  let clean: string = raw.trim();
  while (clean.startsWith('@')) {
    clean = clean.substring(1).trim();
  }
  return clean;
}

/** 将 `(uname, mid)` 组装为站内空间跳转型 `CommentJumpLink(kind='mention')`。 */
export function buildMentionJumpLink(rawUname: string, mid: number): CommentJumpLink | null {
  const uname: string = normalizeMentionUname(rawUname);
  const safeMid: number = Number.isFinite(mid) && mid > 0 ? Math.floor(mid) : 0;
  if (uname === '' || safeMid <= 0) {
    return null;
  }
  return {
    key: '@' + uname,
    title: uname,
    url: 'https://space.bilibili.com/' + String(safeMid),
    kind: 'mention'
  };
}

/** 将结构化 `(uname, mid)` 数组去重转换为 `CommentJumpLink[]`。 */
export function extractMentionLinksFromPairs(pairs: CommentMentionPair[]): CommentJumpLink[] {
  const out: CommentJumpLink[] = [];
  const seenKeys: Set<string> = new Set<string>();
  for (let i = 0; i < pairs.length; i++) {
    const item: CommentJumpLink | null = buildMentionJumpLink(pairs[i].uname, pairs[i].mid);
    if (item !== null && !seenKeys.has(item.key)) {
      seenKeys.add(item.key);
      out.push(item);
    }
  }
  return out;
}

/**
 * 从 B 站评论 `content` 对象同时提取 `at_name_to_mid` 映射与 `members` 成员数组中的 @ 提及信息。
 */
export function extractMentionLinksFromContent(contentObj: Record<string, Object> | null): CommentJumpLink[] {
  if (contentObj === null) {
    return [];
  }
  const pairs: CommentMentionPair[] = [];
  // REST 评论同时下发数值表 `at_name_to_mid` 与字符串表 `at_name_to_mid_str`，
  // 部分精简回包/缓存路径可能只带其中一个，双表兜底避免 @ 提及退化为不可点纯文本。
  const atMapKeys: string[] = ['at_name_to_mid', 'at_name_to_mid_str'];
  for (let m = 0; m < atMapKeys.length; m++) {
    const atMapObj: Record<string, Object> | null = asObj(contentObj[atMapKeys[m]]);
    if (atMapObj === null) {
      continue;
    }
    const keys: string[] = Object.keys(atMapObj);
    for (let i = 0; i < keys.length; i++) {
      const k: string = keys[i];
      const mid: number = asPosInt(atMapObj[k]);
      if (mid > 0) {
        pairs.push({ uname: k, mid: mid });
      }
    }
  }
  const rawMembers = contentObj['members'];
  if (Array.isArray(rawMembers)) {
    for (let i = 0; i < rawMembers.length; i++) {
      const mObj: Record<string, Object> | null = asObj(rawMembers[i] as Object);
      if (mObj === null) {
        continue;
      }
      const mid: number = asPosInt(mObj['mid'] ?? mObj['uid']);
      const uname: string = asStr(mObj['uname']).trim() !== ''
        ? asStr(mObj['uname']).trim()
        : asStr(mObj['name']).trim();
      if (mid > 0 && uname !== '') {
        pairs.push({ uname: uname, mid: mid });
      }
    }
  }
  return extractMentionLinksFromPairs(pairs);
}

/**
 * 将本地已知的 `at_name_to_mid` 兜底合入已发评论的 `jumpLinks`，
 * 确保 `/x/v2/reply/add` 即时回包即便漏带 `members` 也能立刻显蓝可点。
 */
export function mergeMentionLinksIntoJumpLinks(
  baseLinks: CommentJumpLink[] | undefined,
  mentionMap: Record<string, number> | undefined,
  message: string
): CommentJumpLink[] | undefined {
  if (mentionMap === undefined) {
    return baseLinks;
  }
  const keys: string[] = Object.keys(mentionMap);
  if (keys.length === 0) {
    return baseLinks;
  }
  const out: CommentJumpLink[] = baseLinks !== undefined ? baseLinks.slice() : [];
  const seenKeys: Set<string> = new Set<string>();
  for (let i = 0; i < out.length; i++) {
    if (out[i].key !== '') {
      seenKeys.add(out[i].key);
    }
  }
  for (let i = 0; i < keys.length; i++) {
    const rawName: string = keys[i];
    const link: CommentJumpLink | null = buildMentionJumpLink(rawName, mentionMap[rawName]);
    if (link === null || seenKeys.has(link.key)) {
      continue;
    }
    if (message === '' || message.indexOf(link.key) >= 0) {
      seenKeys.add(link.key);
      out.push(link);
    }
  }
  return out.length > 0 ? out : undefined;
}

const RE_REPLY_PREFIX_CAPTURE: RegExp = /^回复\s*@([^:：\r\n]{1,40}?)\s*[:：]/;

/**
 * 提取楼中楼前导 `回复 @用户名 :` 中的目标昵称（不匹配普通正文中的 `@`）。
 */
export function extractReplyPrefixMentionName(content: string): string {
  if (content === '' || content.indexOf('@') < 0) {
    return '';
  }
  const m: RegExpMatchArray | null = content.match(RE_REPLY_PREFIX_CAPTURE);
  if (m === null || m.length < 2) {
    return '';
  }
  return normalizeMentionUname(m[1]);
}

/**
 * 兜底补齐楼中楼前导 `回复 @用户名 :` 缺失的提及跳转信息：
 * B 站接口在「自回复（回复自己）」或部分历史楼中楼回包中会省略 `content.members` / `at_name_to_mid`，
 * 通过作者自身 `(selfMid, selfUname)` 或同帖/缓存已见作者 `fallbackMid` 精确回填 `kind='mention'`。
 */
export function enrichReplyPrefixMentionLink(
  baseLinks: CommentJumpLink[] | undefined,
  content: string,
  selfMid: number,
  selfUname: string,
  fallbackMid: number
): CommentJumpLink[] | undefined {
  const targetName: string = extractReplyPrefixMentionName(content);
  if (targetName === '') {
    return baseLinks;
  }
  const targetKey: string = '@' + targetName;
  if (baseLinks !== undefined) {
    for (let i = 0; i < baseLinks.length; i++) {
      if (baseLinks[i].kind === 'mention' && baseLinks[i].key === targetKey) {
        return baseLinks;
      }
    }
  }
  let resolvedMid: number = 0;
  if (selfMid > 0 && normalizeMentionUname(selfUname) === targetName) {
    resolvedMid = Math.floor(selfMid);
  } else if (fallbackMid > 0) {
    resolvedMid = Math.floor(fallbackMid);
  }
  const extraLink: CommentJumpLink | null = buildMentionJumpLink(targetName, resolvedMid);
  if (extraLink === null) {
    return baseLinks;
  }
  const out: CommentJumpLink[] = baseLinks !== undefined ? baseLinks.slice() : [];
  out.push(extraLink);
  return out;
}

/**
 * 同批评论交叉补齐缺失的 `回复 @用户名 :` 跳转映射（解决倒序/按热排序时被回复者出现在列表后方的问题）。
 */
export function enrichCommentListReplyMentions(
  items: CommentItem[],
  extraAuthors?: CommentItem[]
): void {
  if (items.length === 0) {
    return;
  }
  const nameToMid: Map<string, number> = new Map<string, number>();
  const registerAuthor = (c: CommentItem): void => {
    const clean: string = normalizeMentionUname(c.uname);
    if (clean !== '' && clean !== '用户' && c.mid > 0) {
      nameToMid.set(clean, Math.floor(c.mid));
    }
  };
  if (extraAuthors !== undefined) {
    for (let i = 0; i < extraAuthors.length; i++) {
      registerAuthor(extraAuthors[i]);
    }
  }
  for (let i = 0; i < items.length; i++) {
    const c: CommentItem = items[i];
    registerAuthor(c);
    for (let j = 0; j < c.subReplies.length; j++) {
      registerAuthor(c.subReplies[j]);
    }
  }
  const enrichOne = (c: CommentItem): void => {
    const targetName: string = extractReplyPrefixMentionName(c.content);
    if (targetName === '') {
      return;
    }
    const batchMid: number = nameToMid.get(targetName) ?? 0;
    const nextLinks: CommentJumpLink[] | undefined = enrichReplyPrefixMentionLink(
      c.jumpLinks,
      c.content,
      c.mid,
      c.uname,
      batchMid
    );
    if (nextLinks !== c.jumpLinks) {
      c.jumpLinks = nextLinks;
    }
  };
  for (let i = 0; i < items.length; i++) {
    const c: CommentItem = items[i];
    enrichOne(c);
    for (let j = 0; j < c.subReplies.length; j++) {
      enrichOne(c.subReplies[j]);
    }
  }
}

/** 判定 `@` 前一个字符是否合法（屏蔽邮箱本地部分 `abc@qq.com`，允许行首、空白、标点及中文紧贴如 `回复@张三`）。 */
export function isMentionBoundaryBefore(text: string, atIndex: number): boolean {
  if (atIndex <= 0) {
    return true;
  }
  const prev: string = text.charAt(atIndex - 1);
  return !/[A-Za-z0-9._+-]/.test(prev);
}

/** 判定 `@用户名` 末尾后一个字符是否为自然分隔边界（避免 `@张三` 误截 `@张三丰` 或邮箱域名）。 */
export function isMentionBoundaryAfter(text: string, endIndex: number): boolean {
  if (endIndex >= text.length) {
    return true;
  }
  const next: string = text.charAt(endIndex);
  if (next === '.' && (endIndex + 1) < text.length && /[A-Za-z]/.test(text.charAt(endIndex + 1))) {
    return false;
  }
  return !/[A-Za-z0-9_\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af-]/.test(next);
}

/** 判定指定 `@` 片段是否明显属于邮箱地址（如 `foo@qq.com`）。 */
export function isEmailAddressAt(text: string, atIndex: number, endIndex: number): boolean {
  if (atIndex > 0 && /[A-Za-z0-9._+-]/.test(text.charAt(atIndex - 1))) {
    if (endIndex < text.length && text.charAt(endIndex) === '.' &&
      (endIndex + 1) < text.length && /[A-Za-z]/.test(text.charAt(endIndex + 1))) {
      return true;
    }
    return true;
  }
  return false;
}

/**
 * 在纯文本中按边界安全两阶段策略匹配服务端已确认的 `@用户名` 提及：
 * - 第一阶段优先匹配前/后边界均干净的精确出现位（防止 `回复 @张三 :我觉得@张三丰` 误染 `@张三丰` 前缀）；
 * - 仅当该已知提及全句无标准边界命中时，降级匹配非邮箱的紧凑出现位（兼容 `@张三你好` 无空格手写）。
 */
export function findMentionMatchesInPlainText(
  plainText: string,
  mentionLinks: CommentJumpLink[]
): MentionPlainMatch[] {
  if (plainText === '' || mentionLinks.length === 0 || plainText.indexOf('@') < 0) {
    return [];
  }
  const out: MentionPlainMatch[] = [];
  for (let i = 0; i < mentionLinks.length; i++) {
    const jl: CommentJumpLink = mentionLinks[i];
    if (jl.kind !== 'mention' || jl.key.length < 2 || !jl.key.startsWith('@')) {
      continue;
    }
    const strictHits: MentionPlainMatch[] = [];
    const fallbackHits: MentionPlainMatch[] = [];
    let searchFrom: number = 0;
    while (searchFrom < plainText.length) {
      const pos: number = plainText.indexOf(jl.key, searchFrom);
      if (pos < 0) {
        break;
      }
      const endPos: number = pos + jl.key.length;
      if (isMentionBoundaryBefore(plainText, pos) && isMentionBoundaryAfter(plainText, endPos)) {
        strictHits.push({
          start: pos,
          end: endPos,
          rawText: jl.key,
          link: jl
        });
      } else if (!isEmailAddressAt(plainText, pos, endPos)) {
        fallbackHits.push({
          start: pos,
          end: endPos,
          rawText: jl.key,
          link: jl
        });
      }
      searchFrom = endPos;
    }
    const chosen: MentionPlainMatch[] = strictHits.length > 0 ? strictHits : fallbackHits;
    for (let j = 0; j < chosen.length; j++) {
      out.push(chosen[j]);
    }
  }
  return out;
}

/**
 * 基于 `RichEditor` 当前图文 Span 序列与光标偏移，检测光标是否正处于活跃的 `@查询词` 输入态。
 * 遇到空白、换行、冒号或邮箱前缀时自动退出，返回精确的编辑器替换起止偏移（含图片 Span 占 1 位换算）。
 */
export function findActiveMentionAtCaret(
  spans: EmoteInputSpanLike[],
  caretOffset: number
): ActiveMentionSpanQuery | null {
  if (spans.length === 0 || !Number.isFinite(caretOffset) || caretOffset <= 0) {
    return null;
  }
  const targetCaret: number = Math.floor(caretOffset);
  let editorPos: number = 0;
  for (let i = 0; i < spans.length; i++) {
    const sp: EmoteInputSpanLike = spans[i];
    const spanLen: number = sp.isImage ? 1 : sp.textValue.length;
    const spanEnd: number = editorPos + spanLen;
    if (!sp.isImage && targetCaret > editorPos && targetCaret <= spanEnd) {
      const localCaret: number = targetCaret - editorPos;
      const text: string = sp.textValue;
      const scanFloor: number = Math.max(0, localCaret - 33);
      for (let p = localCaret - 1; p >= scanFloor; p--) {
        const ch: string = text.charAt(p);
        if (ch === ' ' || ch === '\n' || ch === '\r' || ch === '\t' || ch === ':' || ch === '：') {
          return null;
        }
        if (ch === '@') {
          if (!isMentionBoundaryBefore(text, p)) {
            return null;
          }
          const query: string = text.substring(p + 1, localCaret);
          if (query.length > 30) {
            return null;
          }
          return {
            replaceStart: editorPos + p,
            replaceEnd: targetCaret,
            query: query
          };
        }
      }
      return null;
    }
    editorPos = spanEnd;
    if (editorPos > targetCaret) {
      break;
    }
  }
  return null;
}

/**
 * 计算 `RichEditor` 输入框中应渲染为蓝色的 `@用户名` 偏移区间（与表情 `ImageSpan` 共存零错位）。
 */
export function findEditorMentionHighlightRanges(
  spans: EmoteInputSpanLike[],
  mentionNames: string[]
): EditorMentionHighlightRange[] {
  if (spans.length === 0 || mentionNames.length === 0) {
    return [];
  }
  const cleanNames: string[] = [];
  const seenNames: Set<string> = new Set<string>();
  for (let i = 0; i < mentionNames.length; i++) {
    const nm: string = normalizeMentionUname(mentionNames[i]);
    if (nm !== '' && !seenNames.has(nm)) {
      seenNames.add(nm);
      cleanNames.push(nm);
    }
  }
  if (cleanNames.length === 0) {
    return [];
  }
  // 长昵称优先，防止前缀冲突
  cleanNames.sort((a: string, b: string) => b.length - a.length);
  const pseudoLinks: CommentJumpLink[] = [];
  for (let i = 0; i < cleanNames.length; i++) {
    pseudoLinks.push({
      key: '@' + cleanNames[i],
      title: cleanNames[i],
      url: '',
      kind: 'mention'
    });
  }

  const out: EditorMentionHighlightRange[] = [];
  let editorPos: number = 0;
  for (let i = 0; i < spans.length; i++) {
    const sp: EmoteInputSpanLike = spans[i];
    const spanLen: number = sp.isImage ? 1 : sp.textValue.length;
    if (!sp.isImage && sp.textValue.indexOf('@') >= 0) {
      const hits: MentionPlainMatch[] = findMentionMatchesInPlainText(sp.textValue, pseudoLinks);
      if (hits.length > 0) {
        hits.sort((a: MentionPlainMatch, b: MentionPlainMatch) => {
          if (a.start !== b.start) {
            return a.start - b.start;
          }
          return (b.end - b.start) - (a.end - a.start);
        });
        let cursor: number = 0;
        for (let j = 0; j < hits.length; j++) {
          const h: MentionPlainMatch = hits[j];
          if (h.start < cursor) {
            continue;
          }
          out.push({
            start: editorPos + h.start,
            end: editorPos + h.end,
            uname: h.link.title
          });
          cursor = h.end;
        }
      }
    }
    editorPos += spanLen;
  }
  return out;
}

/**
 * 按正文实际内容过滤 `at_name_to_mid` 提交字典（剔除用户已删改掉的失效 @，限制上限防止接口拒收）。
 */
export function buildMentionAtNameToMidPayload(
  message: string,
  selectedMap: Record<string, number> | undefined,
  maxCount: number = COMMENT_MENTION_MAX_SEND
): Record<string, number> {
  const out: Record<string, number> = {};
  if (selectedMap === undefined || message === '' || message.indexOf('@') < 0) {
    return out;
  }
  const cap: number = Math.max(1, Math.floor(maxCount));
  const keys: string[] = Object.keys(selectedMap);
  let count: number = 0;
  for (let i = 0; i < keys.length && count < cap; i++) {
    const uname: string = normalizeMentionUname(keys[i]);
    const mid: number = asPosInt(selectedMap[keys[i]]);
    if (uname === '' || mid <= 0 || out[uname] !== undefined) {
      continue;
    }
    const token: string = '@' + uname;
    if (message.indexOf(token) >= 0) {
      out[uname] = mid;
      count += 1;
    }
  }
  return out;
}

const RE_REPLY_PREFIX: RegExp = /^回复\s*@[\s\S]{1,40}?\s*[:：]\s*/;

/**
 * 扫描评论草稿中尚未绑定 `mid` 的手动输入 `@用户名`（自动剥离楼中楼 `回复 @xxx :` 前缀与邮箱地址）。
 */
export function extractUnresolvedAtNamesFromDraft(
  message: string,
  resolvedMap: Record<string, number>,
  replyPrefixTargetName: string = ''
): string[] {
  if (message === '' || message.indexOf('@') < 0) {
    return [];
  }
  const stripped: string = message.replace(RE_REPLY_PREFIX, '');
  if (stripped.indexOf('@') < 0) {
    return [];
  }
  const skipReplyTarget: string = normalizeMentionUname(replyPrefixTargetName);
  const out: string[] = [];
  const seen: Set<string> = new Set<string>();
  const re: RegExp = /@([A-Za-z0-9_\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af-]{1,30})/g;
  let m: RegExpExecArray | null = re.exec(stripped);
  while (m !== null) {
    const atIdx: number = m.index;
    const rawName: string = m[1];
    const endIdx: number = atIdx + 1 + rawName.length;
    if (isMentionBoundaryBefore(stripped, atIdx) && !isEmailAddressAt(stripped, atIdx, endIdx)) {
      const clean: string = normalizeMentionUname(rawName);
      const existingMid: number | undefined = resolvedMap[clean];
      if (clean !== '' && (existingMid === undefined || existingMid <= 0) && !seen.has(clean)) {
        if (skipReplyTarget === '' || clean !== skipReplyTarget || stripped.indexOf('@' + clean) >= 0) {
          seen.add(clean);
          out.push(clean);
        }
      }
    }
    m = re.exec(stripped);
  }
  return out;
}

/**
 * 从当前视频/动态/专栏上下文与已加载评论构建零延迟本地可 @ 候选人（UP 主优先 + 楼主/评论作者去重）。
 */
export function buildLocalMentionCandidates(
  ownerMid: number,
  ownerName: string,
  ownerFace: string,
  comments: CommentItem[],
  extraComments?: CommentItem[],
  maxCount: number = 12
): CommentMentionUser[] {
  const out: CommentMentionUser[] = [];
  const seenMids: Set<number> = new Set<number>();
  const pushUser = (mid: number, uname: string, face: string, officialVerify: number, sourceTag: string): void => {
    if (out.length >= maxCount) {
      return;
    }
    const safeMid: number = asPosInt(mid);
    const cleanName: string = normalizeMentionUname(uname);
    if (safeMid <= 0 || cleanName === '' || seenMids.has(safeMid)) {
      return;
    }
    seenMids.add(safeMid);
    out.push({
      mid: safeMid,
      uname: cleanName,
      face: face,
      officialVerify: officialVerify,
      sourceTag: sourceTag
    });
  };
  if (ownerMid > 0 && ownerName.trim() !== '') {
    pushUser(ownerMid, ownerName, ownerFace, -1, 'UP主');
  }
  if (extraComments !== undefined) {
    for (let i = 0; i < extraComments.length && out.length < maxCount; i++) {
      const c: CommentItem = extraComments[i];
      pushUser(c.mid, c.uname, c.avatar, c.officialVerify ?? -1, c.isUpOwner ? 'UP主' : '本帖');
    }
  }
  for (let i = 0; i < comments.length && out.length < maxCount; i++) {
    const c: CommentItem = comments[i];
    pushUser(c.mid, c.uname, c.avatar, c.officialVerify ?? -1, c.isUpOwner ? 'UP主' : '本帖');
  }
  return out;
}

/**
 * 合并并按查询词相关性过滤本地线程候选人与服务端联想结果（按 `mid` 去重，精确/前缀命中置顶）。
 */
export function mergeAndFilterMentionCandidates(
  localUsers: CommentMentionUser[],
  remoteUsers: CommentMentionUser[],
  query: string,
  limit: number = 20
): CommentMentionUser[] {
  const q: string = query.trim().toLowerCase();
  const seenMids: Set<number> = new Set<number>();
  const combined: CommentMentionUser[] = [];
  const addIfMatch = (u: CommentMentionUser, requireMatch: boolean): void => {
    if (u.mid <= 0 || u.uname.trim() === '' || seenMids.has(u.mid)) {
      return;
    }
    if (requireMatch && q !== '' && u.uname.toLowerCase().indexOf(q) < 0 && String(u.mid) !== q) {
      return;
    }
    seenMids.add(u.mid);
    combined.push(u);
  };
  for (let i = 0; i < localUsers.length; i++) {
    addIfMatch(localUsers[i], true);
  }
  for (let i = 0; i < remoteUsers.length; i++) {
    addIfMatch(remoteUsers[i], false);
  }
  if (q !== '' && combined.length > 1) {
    const scoreOf = (u: CommentMentionUser): number => {
      const low: string = u.uname.toLowerCase();
      if (low === q) {
        return 3;
      }
      if (low.startsWith(q)) {
        return 2;
      }
      if (low.indexOf(q) >= 0) {
        return 1;
      }
      return 0;
    };
    combined.sort((a: CommentMentionUser, b: CommentMentionUser) => scoreOf(b) - scoreOf(a));
  }
  const safeLimit: number = Math.max(1, Math.floor(limit));
  return combined.length > safeLimit ? combined.slice(0, safeLimit) : combined;
}

/**
 * 解析 B 站 `/x/polymer/web-dynamic/v1/mention/search` 响应结构（兼容 `data.groups[].items[]` 与平铺 `data.items[]`）。
 */
export function parseMentionSearchResponse(dataObj: Record<string, Object> | null): CommentMentionUser[] {
  if (dataObj === null) {
    return [];
  }
  const out: CommentMentionUser[] = [];
  const seenMids: Set<number> = new Set<number>();
  const pushRawItem = (itemObj: Record<string, Object> | null, groupTag: string): void => {
    if (itemObj === null) {
      return;
    }
    const mid: number = asPosInt(itemObj['uid'] ?? itemObj['mid']);
    const uname: string = normalizeMentionUname(
      asStr(itemObj['name']).trim() !== '' ? asStr(itemObj['name']) : asStr(itemObj['uname'])
    );
    if (mid <= 0 || uname === '' || seenMids.has(mid)) {
      return;
    }
    seenMids.add(mid);
    let face: string = asStr(itemObj['face']).trim();
    if (face.startsWith('//')) {
      face = 'https:' + face;
    } else if (face.startsWith('http://')) {
      face = 'https://' + face.substring(7);
    }
    const fans: number = asPosInt(itemObj['fans']);
    const sign: string = fans > 0 ? ('粉丝 ' + String(fans)) : asStr(itemObj['sign']).trim();
    let tag: string = groupTag;
    if (tag === '' && (itemObj['is_following'] === true || asPosInt(itemObj['is_following']) === 1)) {
      tag = '关注';
    }
    out.push({
      mid: mid,
      uname: uname,
      face: face,
      sign: sign !== '' ? sign : undefined,
      sourceTag: tag !== '' ? tag : undefined
    });
  };

  const groups = dataObj['groups'];
  if (Array.isArray(groups)) {
    for (let i = 0; i < groups.length; i++) {
      const grp: Record<string, Object> | null = asObj(groups[i] as Object);
      if (grp === null) {
        continue;
      }
      const rawGrpName: string = asStr(grp['group_name']).trim();
      const shortTag: string = rawGrpName.indexOf('关注') >= 0
        ? '关注'
        : (rawGrpName.indexOf('常') >= 0 ? '常联系' : '');
      const items = grp['items'];
      if (Array.isArray(items)) {
        for (let j = 0; j < items.length; j++) {
          pushRawItem(asObj(items[j] as Object), shortTag);
        }
      }
    }
  }
  const flatItems = dataObj['items'];
  if (Array.isArray(flatItems)) {
    for (let i = 0; i < flatItems.length; i++) {
      pushRawItem(asObj(flatItems[i] as Object), '');
    }
  }
  return out;
}
