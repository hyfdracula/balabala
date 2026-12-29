import { ParsedBiliLink, parseBiliLink } from './BiliLinkParser';
import { buildLotteryJumpLink, isLotteryRichNodeType } from './DynamicLotteryJumpHelper';
import { CommentJumpLink } from './Types';

export const VIEW_PICTURE_URL_SCHEME: string = 'bili-view-pic://';

export interface OpusParagraphTextResult {
  text: string;
  jumpLinks: CommentJumpLink[];
  emojiNodes: Record<string, Object>[];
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

/** 规范化富文本图片直链（将 // 或 http:// 统一转为 https://，保持原图路径不附裁剪后缀） */
export function normalizeRichPictureUrl(raw: string): string {
  let s: string = raw.trim();
  if (s === '') {
    return '';
  }
  if (s.startsWith('//')) {
    s = 'https:' + s;
  } else if (/^http:\/\//i.test(s)) {
    s = 'https://' + s.substring(7);
  }
  if (!/^https:\/\//i.test(s) || /\s/.test(s)) {
    return '';
  }
  return s;
}

/** 判断 URL 是否为 B 站官方空壳专栏/图文占位地址（如 //www.bilibili.com/read/cv/） */
export function isPlaceholderArticleUrl(raw: string): boolean {
  const norm: string = normalizeRichPictureUrl(raw);
  if (norm === '') {
    return false;
  }
  return /^https:\/\/(?:www\.|m\.)?bilibili\.com\/(?:read\/cv|opus)\/?(?:[?#].*)?$/i.test(norm);
}

/** 判断 URL 是否为可直接送入大图查看器的静态/动图直链（排除空壳网页地址） */
export function isValidDirectImageUrl(raw: string): boolean {
  const norm: string = normalizeRichPictureUrl(raw);
  if (norm === '' || isPlaceholderArticleUrl(norm)) {
    return false;
  }
  const rest: string = norm.substring(8);
  const hostEnd: number = rest.search(/[/?#]/);
  const host: string = (hostEnd >= 0 ? rest.substring(0, hostEnd) : rest).toLowerCase();
  const pathRaw: string = hostEnd >= 0 ? rest.substring(hostEnd) : '';
  const pathClean: string = pathRaw.split('?')[0].split('#')[0].toLowerCase();
  if (/\.(?:jpg|jpeg|png|webp|gif|bmp|avif)(?:@[^/]*)?$/i.test(pathClean)) {
    return true;
  }
  if ((host === 'hdslb.com' || host.endsWith('.hdslb.com') || host === 'biliimg.com' || host.endsWith('.biliimg.com')) &&
    pathClean.indexOf('/bfs/') >= 0) {
    return true;
  }
  return false;
}

/** 从动态/专栏富文本节点 `pics` 或 `/detail/pic` 响应数组中提取去重后的图片直链列表 */
export function extractViewPictureUrlsFromRaw(rawPics: Object | undefined | null): string[] {
  const out: string[] = [];
  if (!Array.isArray(rawPics) || rawPics.length === 0) {
    return out;
  }
  for (let i = 0; i < rawPics.length && out.length < 36; i++) {
    const item: Object = rawPics[i] as Object;
    let rawUrl: string = '';
    if (typeof item === 'string') {
      rawUrl = item;
    } else {
      const po: Record<string, Object> | null = asObj(item);
      if (po !== null) {
        const s1: string = asStr(po['src']).trim();
        const s2: string = asStr(po['url']).trim();
        const s3: string = asStr(po['img_src']).trim();
        rawUrl = s1 !== '' ? s1 : (s2 !== '' ? s2 : s3);
      }
    }
    const norm: string = normalizeRichPictureUrl(rawUrl);
    if (norm !== '' && out.indexOf(norm) < 0) {
      out.push(norm);
    }
  }
  return out;
}

/** 统计 haystack 中不重叠出现 needle 的次数，与 scanPlainTextLinks 的顺序扫描严格对齐 */
export function countNonOverlappingOccurrences(haystack: string, needle: string): number {
  if (haystack === '' || needle === '') {
    return 0;
  }
  let count: number = 0;
  let from: number = 0;
  while (from <= haystack.length - needle.length) {
    const idx: number = haystack.indexOf(needle, from);
    if (idx < 0) {
      break;
    }
    count += 1;
    from = idx + needle.length;
  }
  return count;
}

/** 当正文前置拼接了标题（如 opus.title + '\n'）时，平移基于出现序号绑定的链接偏移量 */
export function shiftOccurrenceJumpLinksForPrefix(links: CommentJumpLink[], prefix: string): void {
  if (prefix === '' || links.length === 0) {
    return;
  }
  for (let i = 0; i < links.length; i++) {
    const jl: CommentJumpLink = links[i];
    if (jl.matchOccurrence !== undefined && jl.matchOccurrence >= 0 && jl.key !== '') {
      const delta: number = countNonOverlappingOccurrences(prefix, jl.key);
      if (delta > 0) {
        jl.matchOccurrence = jl.matchOccurrence + delta;
      }
    }
  }
}

/** 从 `bili-view-pic://<rid>` 内部协议中解析动态/资源 rid */
export function parseViewPictureRidFromUrl(rawUrl: string): string {
  const s: string = rawUrl.trim();
  if (!s.startsWith(VIEW_PICTURE_URL_SCHEME)) {
    return '';
  }
  const rest: string = s.substring(VIEW_PICTURE_URL_SCHEME.length).trim();
  const endIdx: number = rest.search(/[/?#]/);
  const rid: string = (endIdx >= 0 ? rest.substring(0, endIdx) : rest).trim();
  return /^\d+$/.test(rid) ? rid : '';
}

/** 判断富文本节点类型是否为 B 站「查看图片」节点 */
export function isViewPictureNodeType(nodeType: string): boolean {
  const up: string = nodeType.trim().toUpperCase();
  return up === 'RICH_TEXT_NODE_TYPE_VIEW_PICTURE' || up === 'VIEW_PICTURE';
}

/**
 * 将 B 站 `RICH_TEXT_NODE_TYPE_VIEW_PICTURE` 富文本节点解析为可点击大图画廊链接：
 * - 优先提取节点内联 `pics[]`（同时兼容 `src` / `url` / `img_src` 及 `http://` / `//` 协议）；
 * - 忽略 B 站常附带的空壳占位地址 `//www.bilibili.com/read/cv/`；
 * - 若 `pics` 为空但存在 `rid`（或宿主动态 ID），保留 `picRid` 与 `bili-view-pic://<rid>` 供点击时按需拉取 `/detail/pic` 或 `/detail`；
 * - 记录 `matchOccurrence` 确保正文先出现普通字样「查看图片」或多处「查看图片」节点互不串图。
 */
export function buildViewPictureJumpLink(
  node: Record<string, Object>,
  fallbackDynId: string = '',
  matchOccurrence?: number
): CommentJumpLink | null {
  const origText: string = asStr(node['orig_text']).trim();
  const nodeText: string = asStr(node['text']).trim();
  const key: string = origText !== '' ? origText : (nodeText !== '' ? nodeText : '查看图片');
  const title: string = nodeText !== '' ? nodeText : key;
  const pics: string[] = extractViewPictureUrlsFromRaw(node['pics']);
  const rawJump: string = asStr(node['jump_url']).trim();
  if (pics.length === 0 && isValidDirectImageUrl(rawJump)) {
    const directImg: string = normalizeRichPictureUrl(rawJump);
    if (directImg !== '') {
      pics.push(directImg);
    }
  }
  const nodeRid: string = asStr(node['rid']).trim();
  const cleanFallback: string = fallbackDynId.trim();
  const rid: string = /^\d+$/.test(nodeRid)
    ? nodeRid
    : (/^\d+$/.test(cleanFallback) ? cleanFallback : '');

  if (pics.length === 0 && rid === '') {
    return null;
  }
  const primaryUrl: string = pics.length > 0 ? pics[0] : (VIEW_PICTURE_URL_SCHEME + rid);
  return {
    key: key,
    title: title,
    url: primaryUrl,
    kind: 'view_picture',
    picUrls: pics.length > 0 ? pics : undefined,
    picRid: rid !== '' ? rid : undefined,
    matchOccurrence: (matchOccurrence !== undefined && matchOccurrence >= 0) ? matchOccurrence : undefined
  };
}

/** 解析 `/x/polymer/web-dynamic/v1/detail/pic` 响应中的图片直链数组 */
export function parseDetailPicApiResponse(raw: Record<string, Object> | null): string[] {
  if (raw === null) {
    return [];
  }
  const dataVal: Object | undefined = raw['data'];
  if (Array.isArray(dataVal)) {
    return extractViewPictureUrlsFromRaw(dataVal);
  }
  const dataObj: Record<string, Object> | null = asObj(dataVal);
  if (dataObj === null) {
    return [];
  }
  const fromPics: string[] = extractViewPictureUrlsFromRaw(dataObj['pics']);
  if (fromPics.length > 0) {
    return fromPics;
  }
  return extractViewPictureUrlsFromRaw(dataObj['items']);
}

function appendUniqueUrls(target: string[], incoming: string[]): void {
  for (let i = 0; i < incoming.length && target.length < 36; i++) {
    const u: string = incoming[i];
    if (u !== '' && target.indexOf(u) < 0) {
      target.push(u);
    }
  }
}

function collectViewPicsFromRichNodes(rawNodes: Object | undefined, out: string[]): void {
  if (!Array.isArray(rawNodes) || rawNodes.length === 0) {
    return;
  }
  for (let i = 0; i < rawNodes.length; i++) {
    const node: Record<string, Object> | null = asObj(rawNodes[i] as Object);
    if (node === null) {
      continue;
    }
    if (isViewPictureNodeType(asStr(node['type']))) {
      appendUniqueUrls(out, extractViewPictureUrlsFromRaw(node['pics']));
      const jump: string = asStr(node['jump_url']).trim();
      if (isValidDirectImageUrl(jump)) {
        appendUniqueUrls(out, [normalizeRichPictureUrl(jump)]);
      }
    }
  }
}

/**
 * 兜底从 `/x/polymer/web-dynamic/v1/detail` 的单条动态 JSON 中提取图片列表（游客态或 `/detail/pic` 降级用）：
 * 1. 优先提取 `desc.rich_text_nodes` 与 `major.opus.summary.rich_text_nodes` 中的 `VIEW_PICTURE` 配图；
 * 2. 若仍为空，回退到 `major.opus.pics` / `major.draw.items` / `major.article.covers`。
 */
export function extractAllPicsFromDynamicItemRaw(rawItem: Record<string, Object> | null): string[] {
  if (rawItem === null) {
    return [];
  }
  const modules: Record<string, Object> | null = asObj(rawItem['modules']);
  const dyn: Record<string, Object> | null = modules !== null ? asObj(modules['module_dynamic']) : null;
  if (dyn === null) {
    return [];
  }
  const out: string[] = [];
  const desc: Record<string, Object> | null = asObj(dyn['desc']);
  if (desc !== null) {
    collectViewPicsFromRichNodes(desc['rich_text_nodes'], out);
  }
  const major: Record<string, Object> | null = asObj(dyn['major']);
  const opus: Record<string, Object> | null = major !== null ? asObj(major['opus']) : null;
  const summary: Record<string, Object> | null = opus !== null ? asObj(opus['summary']) : null;
  if (summary !== null) {
    collectViewPicsFromRichNodes(summary['rich_text_nodes'], out);
  }
  if (out.length > 0) {
    return out;
  }
  if (opus !== null) {
    appendUniqueUrls(out, extractViewPictureUrlsFromRaw(opus['pics']));
  }
  const draw: Record<string, Object> | null = major !== null ? asObj(major['draw']) : null;
  if (draw !== null) {
    appendUniqueUrls(out, extractViewPictureUrlsFromRaw(draw['items']));
  }
  const article: Record<string, Object> | null = major !== null ? asObj(major['article']) : null;
  if (article !== null) {
    appendUniqueUrls(out, extractViewPictureUrlsFromRaw(article['covers']));
  }
  return out;
}

export function hasViewPictureJumpLink(links: CommentJumpLink[] | undefined): boolean {
  if (links === undefined || links.length === 0) {
    return false;
  }
  for (let i = 0; i < links.length; i++) {
    if (links[i].kind === 'view_picture') {
      return true;
    }
  }
  return false;
}

function resolveCvFallbackUrl(nodeType: string, node: Record<string, Object>): string {
  const up: string = nodeType.trim().toUpperCase();
  const rid: string = asStr(node['rid']).trim();
  if ((up === 'RICH_TEXT_NODE_TYPE_CV' || up === 'CV') && /^\d+$/.test(rid) && Number(rid) > 0) {
    return 'https://www.bilibili.com/read/cv' + rid;
  }
  if ((up === 'RICH_TEXT_NODE_TYPE_BV' || up === 'BV') && /^BV1[0-9A-Za-z]{9}$/i.test(rid)) {
    return 'https://www.bilibili.com/video/' + rid;
  }
  if ((up === 'RICH_TEXT_NODE_TYPE_AV' || up === 'AV') && /^\d+$/.test(rid) && Number(rid) > 0) {
    return 'https://www.bilibili.com/video/av' + rid;
  }
  if ((up === 'RICH_TEXT_NODE_TYPE_AT' || up === 'AT') && /^\d+$/.test(rid) && Number(rid) > 0) {
    return 'https://space.bilibili.com/' + rid;
  }
  return '';
}

/**
 * 解析 Opus / 专栏正文段落的 `nodes[]`（兼容 `TEXT_NODE_TYPE_WORD` 与 `TEXT_NODE_TYPE_RICH`）：
 * - 完整保留 `RICH_TEXT_NODE_TYPE_VIEW_PICTURE`（含 `pics` 与 `rid` 及精确出现次序）供正文内联点击看大图；
 * - 同时保留段落内 `RICH_TEXT_NODE_TYPE_BV` / `AV` / `CV` / `AT` / `WEB` 等可点击站内链接与内联表情节点。
 */
export function extractOpusParagraphRichLinks(
  rawNodes: Object | undefined,
  fallbackOpusId: string = ''
): OpusParagraphTextResult {
  const jumpLinks: CommentJumpLink[] = [];
  const emojiNodes: Record<string, Object>[] = [];
  if (!Array.isArray(rawNodes) || rawNodes.length === 0) {
    return { text: '', jumpLinks: jumpLinks, emojiNodes: emojiNodes };
  }
  let line: string = '';
  let scanPrior: string = '';
  for (let k = 0; k < rawNodes.length; k++) {
    const no: Record<string, Object> | null = asObj(rawNodes[k] as Object);
    if (no === null) {
      continue;
    }
    const word: Record<string, Object> | null = asObj(no['word']);
    const rich: Record<string, Object> | null = asObj(no['rich']);
    if (word !== null) {
      const w: string = asStr(word['words']);
      line += w;
      scanPrior += w;
      continue;
    }
    if (rich === null) {
      continue;
    }
    const richType: string = asStr(rich['type']).trim().toUpperCase();
    const origText: string = asStr(rich['orig_text']);
    const nodeText: string = asStr(rich['text']);
    const displayPiece: string = nodeText !== '' ? nodeText : origText;
    if (richType === 'RICH_TEXT_NODE_TYPE_EMOJI' || asObj(rich['emoji']) !== null) {
      emojiNodes.push(rich);
      line += displayPiece;
      scanPrior += '\u0000';
      continue;
    }
    if (isViewPictureNodeType(richType)) {
      const key: string = origText.trim() !== '' ? origText.trim() : (nodeText.trim() !== '' ? nodeText.trim() : '查看图片');
      const occ: number = countNonOverlappingOccurrences(scanPrior, key);
      const vpLink: CommentJumpLink | null = buildViewPictureJumpLink(rich, fallbackOpusId, occ);
      if (vpLink !== null) {
        jumpLinks.push(vpLink);
      }
      const piece: string = origText !== '' ? origText : (displayPiece !== '' ? displayPiece : key);
      line += piece;
      scanPrior += piece;
      continue;
    }
    if (isLotteryRichNodeType(richType, rich)) {
      const lotKey: string = origText.trim() !== '' ? origText.trim() : (nodeText.trim() !== '' ? nodeText.trim() : '互动抽奖');
      const occ: number = countNonOverlappingOccurrences(scanPrior, lotKey);
      const lotLink: CommentJumpLink | null = buildLotteryJumpLink(rich, fallbackOpusId, occ);
      if (lotLink !== null) {
        jumpLinks.push(lotLink);
      }
      const piece: string = origText !== '' ? origText : (displayPiece !== '' ? displayPiece : lotKey);
      line += piece;
      scanPrior += piece;
      continue;
    }
    if (richType !== 'RICH_TEXT_NODE_TYPE_GOODS' && asObj(rich['goods']) === null) {
      let rawJump: string = normalizeRichPictureUrl(asStr(rich['jump_url']));
      if (rawJump === '' || isPlaceholderArticleUrl(rawJump)) {
        rawJump = resolveCvFallbackUrl(richType, rich);
      }
      const key: string = displayPiece.trim();
      if (rawJump !== '' && key !== '') {
        const parsed: ParsedBiliLink | null = parseBiliLink(rawJump);
        if (parsed !== null) {
          let dup: boolean = false;
          for (let j = 0; j < jumpLinks.length; j++) {
            if (jumpLinks[j].key === key && jumpLinks[j].kind !== 'view_picture' && jumpLinks[j].kind !== 'lottery') {
              dup = true;
              break;
            }
          }
          if (!dup) {
            jumpLinks.push({
              key: key,
              title: parsed.kind === 'lottery' && (key === '网页链接' || /^https?:\/\//i.test(key)) ? '互动抽奖' : key,
              url: (parsed.webUrl !== undefined && parsed.webUrl !== '') ? parsed.webUrl : rawJump,
              kind: richType === 'RICH_TEXT_NODE_TYPE_AT' ? 'mention' : parsed.kind
            });
          }
        }
      }
    }
    line += displayPiece;
    scanPrior += displayPiece;
  }
  const trimmed: string = line.trim();
  if (trimmed === '') {
    return { text: '', jumpLinks: [], emojiNodes: emojiNodes };
  }
  return { text: trimmed, jumpLinks: jumpLinks, emojiNodes: emojiNodes };
}
