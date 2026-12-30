import { BiliEmoteApi, EmoteSegment } from '../core/api/BiliEmoteApi';
import {
  isBiliShortHostName,
  ParsedBiliLink,
  parseBiliLink,
  unwrapSocialBridgeBiliUrl
} from './BiliLinkParser';
import {
  extractMentionLinksFromContent,
  findMentionMatchesInPlainText,
  MentionPlainMatch
} from './CommentMentionHelper';
import { CommentTimestampPoint, Format } from './Format';
import { VIEW_PICTURE_URL_SCHEME } from './DynamicRichPictureHelper';
import { CommentItem, CommentJumpLink } from './Types';

import {
  COMMENT_WORD_SEARCH_DEFAULT,
  commentWordSearchSubtitle,
  commentWordSearchToastFeedback,
  normalizeCommentWordSearch
} from '../core/comment/CommentWordSearchPolicy';
export {
  COMMENT_WORD_SEARCH_DEFAULT,
  commentWordSearchSubtitle,
  commentWordSearchToastFeedback,
  normalizeCommentWordSearch
};

export interface CommentJumpExtractResult {
  isGoods: boolean;
  jumpLinks: CommentJumpLink[];
}

export interface LinkOpenPlan {
  mode: string; // 'bili' | 'system_browser' | 'view_picture' | 'word_search' | 'unsupported'
  url: string;
  parsed: ParsedBiliLink | null;
  searchKeyword?: string;
}

export interface RichTextSegment {
  segKind: string; // 'text' | 'emote' | 'link_icon' | 'link_text' | 'time_text' | 'mention_text'
  text: string;
  url: string;
  large: boolean;
  linkKind: string;
  linkKey: string;
  linkTitle: string;
  timeSec: number;
  picUrls?: string[];
  picRid?: string;
  searchKeyword?: string;
}

interface RawLinkMatch {
  start: number;
  end: number;
  rawText: string;
  link: CommentJumpLink;
}

const REGISTRY_MAX: number = 600;
const GLOBAL_LINK_REGISTRY: Map<string, CommentJumpLink> = new Map<string, CommentJumpLink>();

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

function asNum(v: Object | undefined | null, fallback: number = 0): number {
  if (typeof v === 'number' && Number.isFinite(v)) {
    return v;
  }
  if (typeof v === 'string' && v.trim() !== '') {
    const n: number = Number(v);
    if (Number.isFinite(n)) {
      return n;
    }
  }
  return fallback;
}

/** 归一化链接索引键：保留路径大小写（BV 号与 b23 短码区分大小写），仅去掉协议头、末尾斜杠并小写域名 */
export function normalizeLinkLookupKey(raw: string): string {
  let s: string = raw.trim();
  if (s === '') {
    return '';
  }
  if (/^https?:\/\//i.test(s)) {
    s = s.replace(/^https?:\/\//i, '');
  } else if (s.startsWith('//')) {
    s = s.substring(2);
  }
  while (s.length > 1 && s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  const slashIdx: number = s.indexOf('/');
  if (slashIdx > 0 && s.indexOf('://') < 0) {
    return s.substring(0, slashIdx).toLowerCase() + s.substring(slashIdx);
  }
  return s;
}

export function isCommercialShortPath(pathPart: string): boolean {
  const low: string = pathPart.trim().toLowerCase();
  return low.startsWith('/mall-') || low.startsWith('/cm-') ||
    low.startsWith('/goods-') || low.startsWith('/shop-') ||
    low.startsWith('mall-') || low.startsWith('cm-') ||
    low.startsWith('goods-') || low.startsWith('shop-');
}

function hostMatchesDomain(host: string, domain: string): boolean {
  return host === domain || host.endsWith('.' + domain);
}

/** 判定 URL / 协议是否为官方商单短链、商业落地页或第三方电商带货链接 */
export function isCommercialUrl(raw: string): boolean {
  const s: string = raw.trim();
  if (s === '') {
    return false;
  }
  const low: string = s.toLowerCase();
  if (low.startsWith('bilibili://mall') ||
    low.startsWith('tbopen://') ||
    low.startsWith('openapp.jdmobile://') ||
    low.startsWith('openjdlite://') ||
    low.startsWith('pddopen://') ||
    low.startsWith('imeituan://')) {
    return true;
  }
  if (/^(?:https?:)?\/\//i.test(s) || /^(?:[0-9A-Za-z-]+\.)+[A-Za-z]{2,}(?:\/|$)/i.test(s)) {
    const noProto: string = s.replace(/^(?:https?:)?\/\//i, '');
    const hostEnd: number = noProto.search(/[/?#]/);
    const host: string = (hostEnd >= 0 ? noProto.substring(0, hostEnd) : noProto).toLowerCase();
    const pathPart: string = hostEnd >= 0 ? noProto.substring(hostEnd) : '';
    if (isBiliShortHostName(host)) {
      return isCommercialShortPath(pathPart);
    }
    if (host === 'gaoneng.bilibili.com' || host === 'cm.bilibili.com' || host === 'mall.bilibili.com') {
      return true;
    }
    if (hostMatchesDomain(host, 'taobao.com') ||
      hostMatchesDomain(host, 'tmall.com') ||
      hostMatchesDomain(host, 'tb.cn') ||
      hostMatchesDomain(host, 'jd.com') ||
      hostMatchesDomain(host, '3.cn') ||
      hostMatchesDomain(host, 'pinduoduo.com') ||
      hostMatchesDomain(host, 'yangkeduo.com')) {
      return true;
    }
  }
  return false;
}

/** 检测纯文本中是否直接出现 B 站官方商单短链或高能商业落地页 */
export function hasCommercialUrlInText(text: string): boolean {
  if (text === '') {
    return false;
  }
  if (/(?:https?:\/\/)?(?:b23\.tv|b22\.top|acg\.tv|bili2233\.cn|bili22\.cn|bili23\.cn|bili33\.cn)\/(?:cm|mall|goods|shop)-[0-9A-Za-z._~-]+/i.test(text)) {
    return true;
  }
  if (/(?:https?:\/\/)?(?:gaoneng|cm)\.bilibili\.com\/tetris\b/i.test(text)) {
    return true;
  }
  return false;
}

/** 判定字符串是否为 B 站站内链接或标准站内资源编号（排除非 B 站外链、商品带货短链与站内搜索/商城页） */
export function isBiliSiteUrlOrId(raw: string): boolean {
  const s: string = raw.trim();
  if (s === '') {
    return false;
  }
  const low: string = s.toLowerCase();
  if (low.startsWith('bilibili://') || low.startsWith('bili://') || low.startsWith('balabala://')) {
    const schemeTail: string = low.replace(/^(?:bilibili|bili|balabala):\/\//, '');
    return schemeTail.indexOf('search') !== 0 && schemeTail.indexOf('mall') !== 0;
  }
  if (/^(?:https?:)?\/\//i.test(s)) {
    const noProto: string = s.replace(/^(?:https?:)?\/\//i, '');
    const hostEnd: number = noProto.search(/[/?#]/);
    const host: string = (hostEnd >= 0 ? noProto.substring(0, hostEnd) : noProto).toLowerCase();
    const pathPart: string = hostEnd >= 0 ? noProto.substring(hostEnd) : '';
    if (isBiliShortHostName(host)) {
      return pathPart.length > 1 && !isCommercialShortPath(pathPart);
    }
    if (host === 'bilibili.com' || host.endsWith('.bilibili.com')) {
      if (host === 'member.bilibili.com') {
        return pathPart.toLowerCase().indexOf('/mall/upower-manage/qa') >= 0;
      }
      if (host === 'search.bilibili.com' || host === 'mall.bilibili.com' ||
        host === 'show.bilibili.com' ||
        host === 'gaoneng.bilibili.com' || host === 'cm.bilibili.com' ||
        host === 'account.bilibili.com') {
        return false;
      }
      return true;
    }
    return false;
  }
  if (/^(?:b23\.tv|b22\.top|acg\.tv|bili2233\.cn|bili22\.cn|bili23\.cn|bili33\.cn)\/[0-9A-Za-z._~-]+/i.test(s)) {
    const slashIdx: number = s.indexOf('/');
    const pathPart: string = slashIdx >= 0 ? s.substring(slashIdx) : '';
    return pathPart.length > 1 && !isCommercialShortPath(pathPart);
  }
  if (/^(?:[0-9A-Za-z-]+\.)*bilibili\.com(?:\/[^\s]*)?$/i.test(s)) {
    const hostEnd: number = s.search(/[/?#]/);
    const host: string = (hostEnd >= 0 ? s.substring(0, hostEnd) : s).toLowerCase();
    const pathPart: string = hostEnd >= 0 ? s.substring(hostEnd) : '';
    if (host === 'member.bilibili.com') {
      return pathPart.toLowerCase().indexOf('/mall/upower-manage/qa') >= 0;
    }
    if (host === 'search.bilibili.com' || host === 'mall.bilibili.com' ||
      host === 'show.bilibili.com' ||
      host === 'gaoneng.bilibili.com' || host === 'cm.bilibili.com' ||
      host === 'account.bilibili.com') {
      return false;
    }
    return pathPart.length > 1;
  }
  if (/^BV1[0-9A-Za-z]{9}$/i.test(s)) {
    return true;
  }
  if (/^(?:av\d{4,12}|ep\d{3,10}|ss\d{3,10}|cv\d{3,10})$/i.test(s)) {
    return true;
  }
  return false;
}

function normalizeHttpScheme(raw: string): string {
  const s: string = raw.trim();
  if (s.startsWith('//')) {
    return 'https:' + s;
  }
  if (/^https:\/\//i.test(s)) {
    return 'https://' + s.substring(8);
  }
  if (/^http:\/\//i.test(s)) {
    return 'http://' + s.substring(7);
  }
  return s;
}

/** 判定字符串是否为可交由系统默认浏览器打开的明文 http/https 网页链接（排除非 http(s) 协议、凭据欺骗与无效主机名） */
export function isPlainHttpWebUrl(raw: string): boolean {
  const s: string = raw.trim();
  if (!/^https?:\/\//i.test(s)) {
    return false;
  }
  const rest: string = s.replace(/^https?:\/\//i, '');
  if (rest === '' || /\s/.test(rest)) {
    return false;
  }
  const hostEnd: number = rest.search(/[/?#]/);
  const authority: string = hostEnd >= 0 ? rest.substring(0, hostEnd) : rest;
  if (authority === '' || authority.indexOf('@') >= 0) {
    return false;
  }
  let host: string = authority;
  const colonIdx: number = authority.lastIndexOf(':');
  if (colonIdx > 0) {
    const portPart: string = authority.substring(colonIdx + 1);
    if (!/^\d{1,5}$/.test(portPart)) {
      return false;
    }
    const portNum: number = Number(portPart);
    if (!Number.isFinite(portNum) || portNum <= 0 || portNum > 65535) {
      return false;
    }
    host = authority.substring(0, colonIdx);
  }
  if (host === '' || host.startsWith('.') || host.endsWith('.') || host.indexOf('..') >= 0) {
    return false;
  }
  if (/^(?:[0-9A-Za-z](?:[0-9A-Za-z-]{0,61}[0-9A-Za-z])?\.)+(?:[A-Za-z]{2,24}|xn--[0-9A-Za-z-]{2,59})$/.test(host)) {
    return true;
  }
  if (/^(?:\d{1,3}\.){3}\d{1,3}$/.test(host)) {
    const parts: string[] = host.split('.');
    for (let i = 0; i < parts.length; i++) {
      const oct: number = Number(parts[i]);
      if (!Number.isFinite(oct) || oct < 0 || oct > 255) {
        return false;
      }
    }
    return true;
  }
  return false;
}

/** 判定 http/https URL 的主机是否属于 B 站域名或 B 站短链域 */
export function isBiliHostOrShortlinkUrl(raw: string): boolean {
  const s: string = normalizeHttpScheme(raw);
  if (!/^https?:\/\//i.test(s)) {
    return false;
  }
  const rest: string = s.replace(/^https?:\/\//i, '');
  const hostEnd: number = rest.search(/[/?#]/);
  const authority: string = hostEnd >= 0 ? rest.substring(0, hostEnd) : rest;
  const colonIdx: number = authority.lastIndexOf(':');
  const host: string = (colonIdx > 0 ? authority.substring(0, colonIdx) : authority).toLowerCase();
  if (host === '') {
    return false;
  }
  return host === 'bilibili.com' ||
    host.endsWith('.bilibili.com') ||
    isBiliShortHostName(host);
}

const STRONG_BARE_WEB_TLDS: Set<string> = new Set<string>([
  'com', 'cn', 'edu', 'gov',
  'com.cn', 'net.cn', 'org.cn', 'edu.cn', 'gov.cn',
  'co.uk', 'co.jp', 'com.hk', 'com.tw'
]);

const PATH_REQUIRED_BARE_WEB_TLDS: Set<string> = new Set<string>([
  'org', 'net', 'io', 'app', 'dev', 'tv', 'me', 'cc',
  'top', 'xyz', 'icu', 'vip', 'gg', 'co', 'ai', 'be',
  'so', 'im', 'nz', 'ly', 'gl', 'info', 'wiki', 'site',
  'tech', 'cloud', 'pro', 'live', 'link', 'wtf',
  'jp', 'uk', 'de', 'fr', 'kr', 'tw', 'hk', 'sg'
]);

const PACKAGE_PREFIX_LABELS: Set<string> = new Set<string>(['com', 'org', 'net', 'io', 'cn']);

const BILI_WEB_WRAPPER_QUERY_KEYS: string[] = [
  'url', 'target', 'uri', 'link', 'h5_url', 'target_url',
  'redirect_url', 'redirect_uri', 'fallback_url', 'preurl', 'jump_url', 'jumpurl'
];

const BLOCKED_PRECEDING_URI_SCHEME_RE: RegExp =
  /(?:^|[^A-Za-z0-9+.-])(?:http|https|ftp|ftps|file|data|javascript|vbscript|mailto|tel|ssh|ws|wss|blob|about|intent|tbopen|weixin|alipays|alipay|bilibili|bili|balabala):$/i;

function safeDecodeUriComponent(raw: string): string {
  try {
    return decodeURIComponent(raw);
  } catch (_e) {
    return raw;
  }
}

/**
 * 判定无协议头的裸域名/裸路径字符串（如 `www.updream.cn`、`pan.quark.cn/s/xxx`、`github.com/a/b`、`youtu.be/xxx`）
 * 是否为可信且低误报的网页链接：
 * - 强网页后缀（`.com`/`.cn`/`.edu.cn` 等）与 `www.` 前缀支持无路径或带路径；
 * - 易与代码/文件名冲突的短后缀（`.io`/`.app`/`.cc`/`.ai`/`.so`/`.net`/`.org` 等）强制要求携带非空 `/path`；
 * - 排除纯数字版本、包名（如 `com.balabala.app`）与商业带货域，并复核 `isPlainHttpWebUrl`。
 */
export function isQualifiedBareWebUrl(raw: string): boolean {
  const s: string = raw.trim();
  if (s === '' || /^(?:https?:)?\/\//i.test(s) || /^[A-Za-z][A-Za-z0-9+.-]*:\/\//i.test(s)) {
    return false;
  }
  const candidate: string = 'https://' + s;
  if (!isPlainHttpWebUrl(candidate) || isCommercialUrl(candidate)) {
    return false;
  }
  const hostEnd: number = s.search(/[/?#]/);
  const authority: string = hostEnd >= 0 ? s.substring(0, hostEnd) : s;
  const suffix: string = hostEnd >= 0 ? s.substring(hostEnd) : '';
  const colonIdx: number = authority.lastIndexOf(':');
  const host: string = (colonIdx > 0 ? authority.substring(0, colonIdx) : authority).toLowerCase();
  if (host === '' || /^(?:\d{1,3}\.){3}\d{1,3}$/.test(host)) {
    return false;
  }
  const labels: string[] = host.split('.');
  if (labels.length < 2) {
    return false;
  }
  const tld: string = labels[labels.length - 1];
  const secondLevelTld: string = labels.length >= 3
    ? (labels[labels.length - 2] + '.' + tld)
    : '';
  const isStrongTld: boolean = STRONG_BARE_WEB_TLDS.has(secondLevelTld) || STRONG_BARE_WEB_TLDS.has(tld);
  const isPathTld: boolean = PATH_REQUIRED_BARE_WEB_TLDS.has(tld);
  if (!isStrongTld && !isPathTld) {
    return false;
  }

  if (host === 'bilibili.com' || host.endsWith('.bilibili.com')) {
    if (host === 'search.bilibili.com') {
      return suffix.startsWith('/') && suffix.length > 1;
    }
    return true;
  }
  if (isBiliShortHostName(host)) {
    return suffix.startsWith('/') && suffix.length > 1 && !isCommercialShortPath(suffix);
  }
  if (labels[0] === 'www' && labels.length >= 3) {
    return true;
  }

  const hasNonEmptyPath: boolean =
    suffix.length >= 2 &&
    ((suffix.charAt(0) === '/' && /[0-9A-Za-z._~%+-]/.test(suffix.charAt(1))) ||
      (suffix.charAt(0) === '?' && /[0-9A-Za-z_]/.test(suffix.charAt(1))));

  if (isStrongTld) {
    if (hasNonEmptyPath) {
      return true;
    }
    if (suffix !== '') {
      return false;
    }
    if (labels.length >= 3 && PACKAGE_PREFIX_LABELS.has(labels[0])) {
      return false;
    }
    const regLabelIdx: number = STRONG_BARE_WEB_TLDS.has(secondLevelTld)
      ? (labels.length - 3)
      : (labels.length - 2);
    if (regLabelIdx < 0 || labels[regLabelIdx].length < 2) {
      return false;
    }
    return true;
  }

  return hasNonEmptyPath;
}

/** 将已验证的无协议头裸链接补全为 `https://...`，不合法或商业广告链接返回空串 */
export function normalizeBareHttpUrl(raw: string): string {
  const s: string = raw.trim();
  if (s === '') {
    return '';
  }
  const direct: string = normalizeHttpScheme(s);
  if (/^https?:\/\//i.test(direct)) {
    return (isPlainHttpWebUrl(direct) && !isCommercialUrl(direct)) ? direct : '';
  }
  if (isQualifiedBareWebUrl(s)) {
    return 'https://' + s;
  }
  return '';
}

/**
 * 从 `bilibili://browser/?url=...` / `bilibili://main/h5awaken?url=...` 等客户端壳协议中解包内层非商业 http(s) 网页地址，
 * 避免评论区 Android gRPC `app_url_schema` 包裹的活动页/专题页/外链被静默丢弃或误判 `unsupported`。
 */
export function unwrapBiliWebWrapperUrl(raw: string): string {
  const s: string = raw.trim();
  if (!/^(?:bilibili|bili|balabala):\/\//i.test(s)) {
    return '';
  }
  const qIdx: number = s.indexOf('?');
  if (qIdx < 0) {
    return '';
  }
  const hashIdx: number = s.indexOf('#', qIdx + 1);
  const qs: string = hashIdx >= 0 ? s.substring(qIdx + 1, hashIdx) : s.substring(qIdx + 1);
  if (qs === '') {
    return '';
  }
  const params: Map<string, string> = new Map<string, string>();
  const pairs: string[] = qs.split('&');
  for (let i = 0; i < pairs.length; i++) {
    const pair: string = pairs[i];
    if (pair === '') {
      continue;
    }
    const eq: number = pair.indexOf('=');
    const k: string = safeDecodeUriComponent(eq >= 0 ? pair.substring(0, eq) : pair).trim().toLowerCase();
    const v: string = eq >= 0 ? pair.substring(eq + 1) : '';
    if (k !== '' && !params.has(k)) {
      params.set(k, v);
    }
  }
  for (let i = 0; i < BILI_WEB_WRAPPER_QUERY_KEYS.length; i++) {
    const rawVal: string | undefined = params.get(BILI_WEB_WRAPPER_QUERY_KEYS[i]);
    if (rawVal === undefined || rawVal === '') {
      continue;
    }
    const once: string = safeDecodeUriComponent(rawVal).trim();
    const twice: string = safeDecodeUriComponent(once).trim();
    const cands: string[] = [];
    if (twice !== '' && twice !== once && /^(?:https?:)?\/\//i.test(twice)) {
      cands.push(twice);
    }
    if (once !== '') {
      cands.push(once);
    }
    if (twice !== '' && twice !== once && cands.indexOf(twice) < 0) {
      cands.push(twice);
    }
    for (let j = 0; j < cands.length; j++) {
      const unwrapped: string = normalizeBareHttpUrl(cands[j]);
      if (unwrapped === '') {
        continue;
      }
      if (unwrapped.toLowerCase().indexOf('search.bilibili.com') >= 0) {
        continue;
      }
      return unwrapped;
    }
  }
  return '';
}

/** 轻量检测纯文本中是否包含可点击无协议头裸域名链接（线性正则 + `.` 快路径预筛，供专栏正文等轻量判断复用） */
export function hasBareWebLinkCandidate(text: string): boolean {
  if (text.length < 4 || text.indexOf('.') < 0) {
    return false;
  }
  const re: RegExp = /(?:[0-9A-Za-z-]+\.)+[A-Za-z]{2,24}(?::\d{1,5})?(?:[/?#][0-9A-Za-z._~:/?#%@!$&()*+,;=\-|]*)?/g;
  let m: RegExpExecArray | null = re.exec(text);
  while (m !== null) {
    const cleaned: string = stripTrailingPunctuation(m[0]);
    if (cleaned.length > 0 &&
      isBareDomainBoundaryBefore(text, m.index) &&
      isBareDomainBoundaryAfter(text, m.index + cleaned.length, cleaned.search(/[/?#]/) >= 0) &&
      isQualifiedBareWebUrl(cleaned)) {
      return true;
    }
    m = re.exec(text);
  }
  return false;
}

function safeDecodeQueryValue(raw: string): string {
  try {
    return decodeURIComponent(raw);
  } catch (_e) {
    return raw;
  }
}

/** 构造评论关键词站内搜索规范化 Scheme 地址 */
export function buildWordSearchSchemeUrl(keyword: string): string {
  const clean: string = keyword.trim();
  if (clean === '') {
    return '';
  }
  return 'bilibili://search?keyword=' + encodeURIComponent(clean);
}

/** 判定 URL 是否属于 B 站评论关键词搜索地址（`bilibili://search?...` 或 `search.bilibili.com/...`） */
export function isBiliWordSearchUrl(raw: string): boolean {
  const s: string = raw.trim();
  if (s === '') {
    return false;
  }
  const low: string = s.toLowerCase();
  if (low.indexOf('bilibili://search') === 0) {
    return true;
  }
  if (/^(?:https?:)?\/\//i.test(s)) {
    const noProto: string = s.replace(/^(?:https?:)?\/\//i, '');
    const hostEnd: number = noProto.search(/[/?#]/);
    const host: string = (hostEnd >= 0 ? noProto.substring(0, hostEnd) : noProto).toLowerCase();
    return host === 'search.bilibili.com';
  }
  return low.indexOf('search.bilibili.com/') === 0;
}

/** 从 `bilibili://search?...` 或 `search.bilibili.com/...` 查询参数中解码搜索关键词（兼容 `keyword` / `word` / `q`） */
export function extractWordSearchKeywordFromUrl(rawUrl: string, fallbackKey: string = ''): string {
  const s: string = rawUrl.trim();
  if (s === '' || !isBiliWordSearchUrl(s)) {
    return '';
  }
  const qIdx: number = s.indexOf('?');
  if (qIdx < 0) {
    return '';
  }
  const hashIdx: number = s.indexOf('#', qIdx + 1);
  const qs: string = hashIdx >= 0 ? s.substring(qIdx + 1, hashIdx) : s.substring(qIdx + 1);
  if (qs === '') {
    return '';
  }
  const pairs: string[] = qs.split('&');
  const found: Record<string, string> = {};
  for (let i = 0; i < pairs.length; i++) {
    const pair: string = pairs[i];
    if (pair === '') {
      continue;
    }
    const eq: number = pair.indexOf('=');
    if (eq <= 0) {
      continue;
    }
    const k: string = safeDecodeQueryValue(pair.substring(0, eq)).trim().toLowerCase();
    const rawV: string = pair.substring(eq + 1);
    if (k !== '' && found[k] === undefined) {
      found[k] = rawV;
    }
  }
  const candidateKeys: string[] = ['keyword', 'word', 'q'];
  for (let i = 0; i < candidateKeys.length; i++) {
    const rawVal: string | undefined = found[candidateKeys[i]];
    if (rawVal === undefined || rawVal === '') {
      continue;
    }
    const prep: string = (rawVal.indexOf('+') >= 0 && fallbackKey.indexOf('+') < 0)
      ? rawVal.replace(/\+/g, ' ')
      : rawVal;
    const decoded: string = safeDecodeQueryValue(prep).trim();
    if (decoded !== '') {
      return decoded;
    }
  }
  return '';
}

/**
 * 统一链接打开目标路由决策：
 * - 评论关键词搜索（`word_search` / `bilibili://search`）直达站内聚合搜索页；
 * - B 站原生支持链接（视频/番剧/直播/UP空间/专栏/图文/动态/充电问答/音乐详情/短链）走站内调度；
 * - 已知 QQ / 微信安全跳转中转链接（c.pc.qq.com / a.app.qq.com / urlsec.qq.com 等）仅在内层确为 B 站目标时解包进站内；
 * - 其余合法 http/https 明文链接、合规无协议头裸域名以及 `bilibili://browser/?url=...` 包装的非原生网页统一交由系统默认浏览器打开；
 * - 非 B 站域名的 http/https 链接绝不直接进入 parseBiliLink，避免路径中的 /ep123 /cv123 /BV... 被误判为站内资源。
 */
export function planLinkOpen(rawUrl: string, linkKind?: string): LinkOpenPlan {
  const normalized: string = normalizeHttpScheme(rawUrl);
  if (linkKind === 'view_picture' || normalized.startsWith(VIEW_PICTURE_URL_SCHEME)) {
    return { mode: 'view_picture', url: normalized, parsed: null };
  }
  if (normalized === '') {
    return { mode: 'unsupported', url: '', parsed: null };
  }
  if (linkKind === 'word_search' || normalized.toLowerCase().indexOf('bilibili://search') === 0) {
    const kw: string = extractWordSearchKeywordFromUrl(normalized);
    if (kw !== '') {
      return { mode: 'word_search', url: buildWordSearchSchemeUrl(kw), parsed: null, searchKeyword: kw };
    }
    if (linkKind === 'word_search') {
      const plainKw: string = !/^(?:https?|bilibili|javascript):/i.test(normalized) ? normalized : '';
      if (plainKw !== '') {
        return { mode: 'word_search', url: buildWordSearchSchemeUrl(plainKw), parsed: null, searchKeyword: plainKw };
      }
      return { mode: 'unsupported', url: '', parsed: null };
    }
  }
  if (linkKind === 'web') {
    const webUrl: string = isPlainHttpWebUrl(normalized)
      ? normalized
      : (isQualifiedBareWebUrl(normalized) ? ('https://' + normalized) : unwrapBiliWebWrapperUrl(normalized));
    if (webUrl !== '' && isPlainHttpWebUrl(webUrl)) {
      return { mode: 'system_browser', url: webUrl, parsed: null };
    }
    return { mode: 'unsupported', url: '', parsed: null };
  }
  if (isPlainHttpWebUrl(normalized) && !isBiliHostOrShortlinkUrl(normalized)) {
    const unwrapped: string = unwrapSocialBridgeBiliUrl(normalized);
    if (unwrapped !== '') {
      const bridgeParsed: ParsedBiliLink | null = parseBiliLink(unwrapped);
      if (bridgeParsed !== null) {
        return { mode: 'bili', url: unwrapped, parsed: bridgeParsed };
      }
    }
    return { mode: 'system_browser', url: normalized, parsed: null };
  }
  const bareQualified: string = (!/^https?:\/\//i.test(normalized) && isQualifiedBareWebUrl(normalized))
    ? ('https://' + normalized)
    : '';
  if (bareQualified !== '' && !isBiliHostOrShortlinkUrl(bareQualified)) {
    return { mode: 'system_browser', url: bareQualified, parsed: null };
  }
  const parsed: ParsedBiliLink | null = parseBiliLink(bareQualified !== '' ? bareQualified : normalized);
  if (parsed !== null) {
    return { mode: 'bili', url: bareQualified !== '' ? bareQualified : normalized, parsed: parsed };
  }
  if (isPlainHttpWebUrl(normalized)) {
    return { mode: 'system_browser', url: normalized, parsed: null };
  }
  if (bareQualified !== '') {
    return { mode: 'system_browser', url: bareQualified, parsed: null };
  }
  const unwrappedBiliWeb: string = unwrapBiliWebWrapperUrl(normalized);
  if (unwrappedBiliWeb !== '') {
    const innerParsed: ParsedBiliLink | null = parseBiliLink(unwrappedBiliWeb);
    if (innerParsed !== null) {
      return { mode: 'bili', url: unwrappedBiliWeb, parsed: innerParsed };
    }
    return { mode: 'system_browser', url: unwrappedBiliWeb, parsed: null };
  }
  return { mode: 'unsupported', url: '', parsed: null };
}

function registerGlobalLink(link: CommentJumpLink): void {
  if (link.kind === 'web' || link.kind === 'mention' || link.kind === 'view_picture' || link.kind === 'lottery' ||
    link.kind === 'word_search' || !isBiliSiteUrlOrId(link.key)) {
    return;
  }
  const normKey: string = normalizeLinkLookupKey(link.key);
  if (normKey === '') {
    return;
  }
  if (GLOBAL_LINK_REGISTRY.size >= REGISTRY_MAX && !GLOBAL_LINK_REGISTRY.has(normKey)) {
    const first = GLOBAL_LINK_REGISTRY.keys().next();
    if (!first.done && first.value !== undefined) {
      GLOBAL_LINK_REGISTRY.delete(first.value);
    }
  }
  GLOBAL_LINK_REGISTRY.set(normKey, link);
}

function lookupGlobalLink(raw: string): CommentJumpLink | null {
  const normKey: string = normalizeLinkLookupKey(raw);
  if (normKey === '') {
    return null;
  }
  const hit: CommentJumpLink | undefined = GLOBAL_LINK_REGISTRY.get(normKey);
  return hit !== undefined ? hit : null;
}

/**
 * 从评论 API 的 `content.jump_url` 中同时完成：
 * 1. 商品/带货评论识别（保留原有过滤能力）；
 * 2. 评论蓝字搜索词（`is_word_search` / `bilibili://search` / `search.bilibili.com`）提取，
 *    保留 `searchKeyword`、`matchOnce` 与 `iconPosition`，供点击直达站内搜索页；
 * 3. 站内链接与合法网页链接提取（保留视频/番剧/直播/空间/动态/专栏/短链及官方标题）。
 */
export function extractCommentJumpMeta(contentObj: Record<string, Object> | null): CommentJumpExtractResult {
  const links: CommentJumpLink[] = [];
  let isGoods: boolean = false;
  if (contentObj === null) {
    return { isGoods: false, jumpLinks: links };
  }
  if (hasCommercialUrlInText(asStr(contentObj['message']))) {
    isGoods = true;
  }
  const jumpUrl: Record<string, Object> | null = asObj(contentObj['jump_url']);
  if (jumpUrl !== null) {
    const jKeys: string[] = Object.keys(jumpUrl);
    for (let i = 0; i < jKeys.length; i++) {
      const rawKey: string = jKeys[i];
      const cleanKey: string = rawKey.trim();
      if (cleanKey === '') {
        continue;
      }
      const entry: Record<string, Object> | null = asObj(jumpUrl[rawKey]);
      const keyLow: string = cleanKey.toLowerCase();
      const pcUrl: string = entry !== null ? asStr(entry['pc_url']).trim() : '';
      const appSchema: string = entry !== null ? asStr(entry['app_url_schema']).trim() : '';
      const entryUrl: string = entry !== null ? asStr(entry['url']).trim() : '';
      let entryGoods: boolean = false;
      if (keyLow.indexOf('taobao') >= 0 || keyLow.indexOf('jd.com') >= 0 ||
        keyLow.indexOf('mall.bilibili') >= 0 || keyLow.indexOf('pinduoduo') >= 0 ||
        isCommercialUrl(cleanKey) || isCommercialUrl(pcUrl) ||
        isCommercialUrl(appSchema) || isCommercialUrl(entryUrl)) {
        entryGoods = true;
      }
      const extra: Record<string, Object> | null = entry !== null ? asObj(entry['extra']) : null;
      if (!entryGoods && entry !== null) {
        if (extra !== null && (asNum(extra['goods_item_id']) > 0 || asNum(extra['goods_cmpt_id']) > 0 ||
          asNum(extra['goods_cm_control']) > 0 || asStr(extra['goods_prefetched_cache']).trim() !== '' ||
          (extra['is_word_search'] === false && asStr(entry['prefix_icon']).indexOf('goods') >= 0))) {
          entryGoods = true;
        } else if (asStr(entry['icon_position']) !== '' && asStr(entry['prefix_icon']).indexOf('shop') >= 0) {
          entryGoods = true;
        }
      }
      if (entryGoods) {
        isGoods = true;
        continue;
      }

      // 提取评论蓝字搜索词（官方风格高亮 + 尾随放大镜，点击直达站内搜索）
      const isWordSearchEntry: boolean =
        (extra !== null && (extra['is_word_search'] === true || asNum(extra['is_word_search']) === 1)) ||
        appSchema.toLowerCase().indexOf('bilibili://search') === 0 ||
        pcUrl.toLowerCase().indexOf('search.bilibili.com') >= 0 ||
        entryUrl.toLowerCase().indexOf('bilibili://search') === 0 ||
        entryUrl.toLowerCase().indexOf('search.bilibili.com') >= 0;
      if (isWordSearchEntry) {
        const kwFromUrl: string =
          extractWordSearchKeywordFromUrl(appSchema, cleanKey) ||
          extractWordSearchKeywordFromUrl(pcUrl, cleanKey) ||
          extractWordSearchKeywordFromUrl(entryUrl, cleanKey);
        const wsApiTitle: string = entry !== null ? asStr(entry['title']).trim() : '';
        const resolvedKw: string = kwFromUrl !== ''
          ? kwFromUrl
          : ((wsApiTitle !== '' && wsApiTitle !== '网页链接' && wsApiTitle !== '搜索') ? wsApiTitle : cleanKey);
        if (resolvedKw !== '') {
          const rawMatchOnce: Object | undefined = entry !== null ? entry['match_once'] : undefined;
          const matchOnce: boolean =
            (rawMatchOnce === false || rawMatchOnce === 0 || rawMatchOnce === '0' || rawMatchOnce === 'false')
              ? false
              : true;
          const rawIconPos: Object | undefined = entry !== null ? entry['icon_position'] : undefined;
          const iconPosStr: string = rawIconPos !== undefined && rawIconPos !== null ? String(rawIconPos).trim() : '';
          const iconPosNum: number = iconPosStr !== '' ? asNum(rawIconPos, 1) : 1;
          links.push({
            key: cleanKey,
            title: cleanKey,
            url: buildWordSearchSchemeUrl(resolvedKw),
            kind: 'word_search',
            searchKeyword: resolvedKw,
            matchOnce: matchOnce,
            iconPosition: iconPosNum === 0 ? 0 : 1
          });
        }
        continue;
      }

      // 从候选地址中选取最直接的可解析 B 站目标（优先直达非短链，其次保留原短链）
      const candidates: string[] = [];
      if (pcUrl !== '') {
        candidates.push(pcUrl);
      }
      if (appSchema !== '') {
        candidates.push(appSchema);
      }
      if (entryUrl !== '') {
        candidates.push(entryUrl);
      }
      candidates.push(cleanKey);

      let chosenUrl: string = '';
      let chosenParsed: ParsedBiliLink | null = null;
      for (let j = 0; j < candidates.length; j++) {
        const cand: string = candidates[j];
        if (!isBiliSiteUrlOrId(cand)) {
          continue;
        }
        const parsed: ParsedBiliLink | null = parseBiliLink(cand);
        if (parsed === null) {
          continue;
        }
        if (parsed.kind !== 'shortlink') {
          chosenUrl = cand;
          chosenParsed = parsed;
          break;
        }
        if (chosenParsed === null) {
          chosenUrl = cand;
          chosenParsed = parsed;
        }
      }
      if (chosenParsed === null || chosenUrl === '') {
        let fallbackWebUrl: string = '';
        for (let j = 0; j < candidates.length; j++) {
          const rawCand: string = candidates[j];
          const candNorm: string = normalizeBareHttpUrl(rawCand);
          if (candNorm !== '') {
            if (candNorm.toLowerCase().indexOf('search.bilibili.com') >= 0) {
              continue;
            }
            fallbackWebUrl = candNorm;
            break;
          }
          const unwrappedWeb: string = unwrapBiliWebWrapperUrl(rawCand);
          if (unwrappedWeb !== '') {
            fallbackWebUrl = unwrappedWeb;
            break;
          }
        }
        if (fallbackWebUrl === '') {
          continue;
        }
        const webApiTitle: string = entry !== null ? asStr(entry['title']).trim() : '';
        const keyLooksLikeUrl: boolean = isPlainHttpWebUrl(normalizeHttpScheme(cleanKey)) || isQualifiedBareWebUrl(cleanKey);
        const webDisplayTitle: string = keyLooksLikeUrl
          ? cleanKey
          : ((webApiTitle !== '' && webApiTitle !== '网页链接') ? webApiTitle : cleanKey);
        links.push({
          key: cleanKey,
          title: webDisplayTitle,
          url: fallbackWebUrl,
          kind: 'web'
        });
        continue;
      }

      const apiTitle: string = entry !== null ? asStr(entry['title']).trim() : '';
      const title: string = friendlyLinkTitle(apiTitle, cleanKey, chosenParsed);
      const item: CommentJumpLink = {
        key: cleanKey,
        title: title,
        url: chosenUrl,
        kind: chosenParsed.kind
      };
      links.push(item);
      registerGlobalLink(item);
    }
  }

  // 合并评论正文中的 @ 提及用户（at_name_to_mid / members），即使 jump_url 为空也完整保留
  const mentionLinks: CommentJumpLink[] = extractMentionLinksFromContent(contentObj);
  if (mentionLinks.length > 0) {
    const existingKeys: Set<string> = new Set<string>();
    for (let i = 0; i < links.length; i++) {
      existingKeys.add(links[i].key);
    }
    for (let i = 0; i < mentionLinks.length; i++) {
      if (!existingKeys.has(mentionLinks[i].key)) {
        existingKeys.add(mentionLinks[i].key);
        links.push(mentionLinks[i]);
      }
    }
  }
  return { isGoods: isGoods, jumpLinks: links };
}

function countCharOccurrences(text: string, target: string): number {
  let count: number = 0;
  for (let i = 0; i < text.length; i++) {
    if (text.charAt(i) === target) {
      count += 1;
    }
  }
  return count;
}

function stripTrailingPunctuation(raw: string): string {
  let end: number = raw.length;
  while (end > 0) {
    const ch: string = raw.charAt(end - 1);
    if (ch === '.' || ch === ',' || ch === '!' || ch === '?' || ch === ';' ||
      ch === ':' || ch === ']' || ch === '}' || ch === '\'' || ch === '"') {
      end -= 1;
    } else if (ch === ')') {
      const sub: string = raw.substring(0, end);
      if (countCharOccurrences(sub, ')') > countCharOccurrences(sub, '(')) {
        end -= 1;
      } else {
        break;
      }
    } else {
      break;
    }
  }
  return raw.substring(0, end);
}

function isHttpUrlBoundaryBefore(text: string, idx: number): boolean {
  if (idx <= 0) {
    return true;
  }
  const prev: string = text.charAt(idx - 1);
  return !/[A-Za-z0-9_]/.test(prev);
}

function isProtocolRelativeBoundaryBefore(text: string, idx: number): boolean {
  if (idx <= 0) {
    return true;
  }
  const prev: string = text.charAt(idx - 1);
  return !/[A-Za-z0-9_:/]/.test(prev);
}

function isBareDomainBoundaryBefore(text: string, idx: number): boolean {
  if (idx <= 0) {
    return true;
  }
  const prev: string = text.charAt(idx - 1);
  if (/[A-Za-z0-9_@/.\\-]/.test(prev)) {
    return false;
  }
  if (prev === ':') {
    const windowStart: number = Math.max(0, idx - 24);
    const prefix: string = text.substring(windowStart, idx);
    return !BLOCKED_PRECEDING_URI_SCHEME_RE.test(prefix);
  }
  return true;
}

function isBareDomainBoundaryAfter(text: string, endIdx: number, hasSuffix: boolean): boolean {
  if (endIdx >= text.length || hasSuffix) {
    return true;
  }
  const next: string = text.charAt(endIdx);
  return !/[A-Za-z0-9_@.-]/.test(next);
}

function isWordBoundaryBefore(text: string, idx: number): boolean {
  if (idx <= 0) {
    return true;
  }
  const prev: string = text.charAt(idx - 1);
  return !/[A-Za-z0-9_./:-]/.test(prev);
}

function isWordBoundaryAfter(text: string, endIdx: number): boolean {
  if (endIdx >= text.length) {
    return true;
  }
  const next: string = text.charAt(endIdx);
  return !/[A-Za-z0-9_]/.test(next);
}

function buildLocalLinkLookup(jumpLinks: CommentJumpLink[]): Map<string, CommentJumpLink> {
  const map: Map<string, CommentJumpLink> = new Map<string, CommentJumpLink>();
  for (let i = 0; i < jumpLinks.length; i++) {
    const item: CommentJumpLink = jumpLinks[i];
    if (item.key !== '' && item.kind !== 'word_search') {
      map.set(item.key, item);
      const norm: string = normalizeLinkLookupKey(item.key);
      if (norm !== '') {
        map.set(norm, item);
      }
    }
  }
  return map;
}

function friendlyLinkTitle(rawTitle: string, fallbackKey: string, parsed: ParsedBiliLink): string {
  const cleanTitle: string = rawTitle.trim();
  const isGenericOrRawUrl: boolean = cleanTitle === '' || cleanTitle === '网页链接' ||
    /^https?:\/\//i.test(cleanTitle) || /^(?:www|m|member)\.bilibili\.com\//i.test(cleanTitle);
  if (parsed.kind === 'lottery' && isGenericOrRawUrl) {
    return '互动抽奖';
  }
  if (parsed.kind === 'upower_qa' && isGenericOrRawUrl) {
    const lowUrl: string = (parsed.webUrl ?? parsed.sourceUri).toLowerCase();
    if ((parsed.qaId !== undefined && parsed.qaId !== '') || lowUrl.indexOf('qa-detail') >= 0) {
      return '充电专属问答详情';
    }
    return '充电专属问答';
  }
  if (parsed.kind === 'upower' && isGenericOrRawUrl) {
    return '充电专属';
  }
  return cleanTitle !== '' ? cleanTitle : fallbackKey;
}

function resolveLinkMeta(rawMatch: string, localMap: Map<string, CommentJumpLink>): CommentJumpLink | null {
  const exact: CommentJumpLink | undefined = localMap.get(rawMatch);
  if (exact !== undefined) {
    return exact;
  }
  const norm: string = normalizeLinkLookupKey(rawMatch);
  if (norm !== '') {
    const normLocal: CommentJumpLink | undefined = localMap.get(norm);
    if (normLocal !== undefined) {
      return normLocal;
    }
  }
  const globalHit: CommentJumpLink | null = lookupGlobalLink(rawMatch);
  if (globalHit !== null) {
    return globalHit;
  }
  if (isCommercialUrl(rawMatch)) {
    return null;
  }
  if (isBiliSiteUrlOrId(rawMatch)) {
    const parsed: ParsedBiliLink | null = parseBiliLink(rawMatch);
    if (parsed !== null) {
      const normalizedMatchUrl: string = normalizeHttpScheme(rawMatch);
      const fallbackUrl: string = /^(?:https?|bilibili|bili|balabala):\/\//i.test(normalizedMatchUrl)
        ? normalizedMatchUrl
        : (/^(?:[0-9A-Za-z-]+\.)*bilibili\.com\//i.test(rawMatch) ||
            /^(?:b23\.tv|b22\.top|acg\.tv|bili2233\.cn|bili22\.cn|bili23\.cn|bili33\.cn)\//i.test(rawMatch)
          ? ('https://' + rawMatch)
          : rawMatch);
      return {
        key: rawMatch,
        title: friendlyLinkTitle('', rawMatch, parsed),
        url: parsed.webUrl !== undefined && parsed.webUrl !== '' ? parsed.webUrl : fallbackUrl,
        kind: parsed.kind
      };
    }
    const unwrappedBiliWeb: string = unwrapBiliWebWrapperUrl(rawMatch);
    if (unwrappedBiliWeb !== '') {
      return {
        key: rawMatch,
        title: rawMatch,
        url: unwrappedBiliWeb,
        kind: 'web'
      };
    }
    const normBiliWeb: string = normalizeBareHttpUrl(rawMatch);
    if (normBiliWeb !== '') {
      return {
        key: rawMatch,
        title: rawMatch,
        url: normBiliWeb,
        kind: 'web'
      };
    }
    return null;
  }
  const normPlainWeb: string = normalizeBareHttpUrl(rawMatch);
  if (normPlainWeb !== '') {
    return {
      key: rawMatch,
      title: rawMatch,
      url: normPlainWeb,
      kind: 'web'
    };
  }
  return null;
}

function pushPlainOrTimeText(
  plainText: string,
  enableTimestamps: boolean,
  maxDurationSec: number,
  out: RichTextSegment[]
): void {
  if (plainText === '') {
    return;
  }
  if (!enableTimestamps || !Format.hasTimestampCandidate(plainText)) {
    out.push({
      segKind: 'text',
      text: plainText,
      url: '',
      large: false,
      linkKind: '',
      linkKey: '',
      linkTitle: '',
      timeSec: -1
    });
    return;
  }
  const pts: CommentTimestampPoint[] = Format.scanTimestamps(plainText, maxDurationSec);
  if (pts.length === 0) {
    out.push({
      segKind: 'text',
      text: plainText,
      url: '',
      large: false,
      linkKind: '',
      linkKey: '',
      linkTitle: '',
      timeSec: -1
    });
    return;
  }
  let cursor: number = 0;
  for (let i = 0; i < pts.length; i++) {
    const pt: CommentTimestampPoint = pts[i];
    if (pt.start < cursor) {
      continue;
    }
    if (pt.start > cursor) {
      out.push({
        segKind: 'text',
        text: plainText.substring(cursor, pt.start),
        url: '',
        large: false,
        linkKind: '',
        linkKey: '',
        linkTitle: '',
        timeSec: -1
      });
    }
    out.push({
      segKind: 'time_text',
      text: pt.rawText,
      url: '',
      large: false,
      linkKind: 'timestamp',
      linkKey: pt.rawText,
      linkTitle: pt.label,
      timeSec: pt.sec
    });
    cursor = pt.end;
  }
  if (cursor < plainText.length) {
    out.push({
      segKind: 'text',
      text: plainText.substring(cursor),
      url: '',
      large: false,
      linkKind: '',
      linkKey: '',
      linkTitle: '',
      timeSec: -1
    });
  }
}

function scanPlainTextLinks(
  plainText: string,
  jumpLinks: CommentJumpLink[],
  localMap: Map<string, CommentJumpLink>,
  enableTimestamps: boolean,
  maxDurationSec: number,
  out: RichTextSegment[],
  occCounters: Map<string, number>,
  enableWordSearch: boolean,
  matchedOnceKeys: Set<string>
): void {
  if (plainText === '') {
    return;
  }
  const matches: RawLinkMatch[] = [];

  // 1. 显式 jump_url 键值子串匹配（支持按出现次序精准绑定内联查看图片节点、评论蓝字搜索词）与边界安全 @ 提及匹配
  const mentionLinks: CommentJumpLink[] = [];
  const occLinksByKey: Map<string, Map<number, CommentJumpLink>> = new Map<string, Map<number, CommentJumpLink>>();
  for (let i = 0; i < jumpLinks.length; i++) {
    const jl: CommentJumpLink = jumpLinks[i];
    if (jl.key === '') {
      continue;
    }
    if (jl.kind === 'mention') {
      mentionLinks.push(jl);
      continue;
    }
    if (jl.kind === 'word_search') {
      if (!enableWordSearch) {
        continue;
      }
      if (jl.matchOnce !== false && matchedOnceKeys.has(jl.key)) {
        continue;
      }
    }
    if (jl.matchOccurrence !== undefined && jl.matchOccurrence >= 0) {
      let byOcc: Map<number, CommentJumpLink> | undefined = occLinksByKey.get(jl.key);
      if (byOcc === undefined) {
        byOcc = new Map<number, CommentJumpLink>();
        occLinksByKey.set(jl.key, byOcc);
      }
      if (!byOcc.has(jl.matchOccurrence)) {
        byOcc.set(jl.matchOccurrence, jl);
      }
      continue;
    }
    let searchFrom: number = 0;
    while (searchFrom < plainText.length) {
      const pos: number = plainText.indexOf(jl.key, searchFrom);
      if (pos < 0) {
        break;
      }
      matches.push({
        start: pos,
        end: pos + jl.key.length,
        rawText: jl.key,
        link: jl
      });
      searchFrom = pos + jl.key.length;
    }
  }
  occLinksByKey.forEach((byOcc: Map<number, CommentJumpLink>, occKey: string) => {
    let curOcc: number = occCounters.get(occKey) ?? 0;
    let searchFrom: number = 0;
    while (searchFrom <= plainText.length - occKey.length) {
      const pos: number = plainText.indexOf(occKey, searchFrom);
      if (pos < 0) {
        break;
      }
      const hit: CommentJumpLink | undefined = byOcc.get(curOcc);
      if (hit !== undefined) {
        matches.push({
          start: pos,
          end: pos + occKey.length,
          rawText: occKey,
          link: hit
        });
      }
      curOcc += 1;
      searchFrom = pos + occKey.length;
    }
    occCounters.set(occKey, curOcc);
  });
  if (mentionLinks.length > 0) {
    const mHits: MentionPlainMatch[] = findMentionMatchesInPlainText(plainText, mentionLinks);
    for (let i = 0; i < mHits.length; i++) {
      matches.push({
        start: mHits[i].start,
        end: mHits[i].end,
        rawText: mHits[i].rawText,
        link: mHits[i].link
      });
    }
  }

  // 2a. 全量明文 http/https 与协议相对（//...）链接扫描（仅采纳合法 ASCII URL 字符，避免吞入紧邻的 Emoji / 省略号 / 破折号等非 ASCII 字符；无 `://` 或 `//` 时 O(1) 跳过）
  const hasSchemeSep: boolean = plainText.indexOf('://') >= 0;
  if (hasSchemeSep) {
    const httpUrlRe: RegExp = /https?:\/\/[0-9A-Za-z._~:/?#%@!$&()*+,;=\-|]+/gi;
    let hm: RegExpExecArray | null = httpUrlRe.exec(plainText);
    while (hm !== null) {
      const cleaned: string = stripTrailingPunctuation(hm[0]);
      if (cleaned.length > 0 && isHttpUrlBoundaryBefore(plainText, hm.index)) {
        const meta: CommentJumpLink | null = resolveLinkMeta(cleaned, localMap);
        if (meta !== null) {
          matches.push({
            start: hm.index,
            end: hm.index + cleaned.length,
            rawText: cleaned,
            link: meta
          });
        }
      }
      hm = httpUrlRe.exec(plainText);
    }

    // 2b. B 站自定义协议链接扫描（bilibili:// / bili:// / balabala://）
    const schemeUrlRe: RegExp = /(?:bilibili|bili|balabala):\/\/[0-9A-Za-z._~:/?#%@!$&()*+,;=\-|]+/gi;
    let sm: RegExpExecArray | null = schemeUrlRe.exec(plainText);
    while (sm !== null) {
      const cleaned: string = stripTrailingPunctuation(sm[0]);
      if (cleaned.length > 0 && isHttpUrlBoundaryBefore(plainText, sm.index)) {
        const meta: CommentJumpLink | null = resolveLinkMeta(cleaned, localMap);
        if (meta !== null) {
          matches.push({
            start: sm.index,
            end: sm.index + cleaned.length,
            rawText: cleaned,
            link: meta
          });
        }
      }
      sm = schemeUrlRe.exec(plainText);
    }
  }

  if (plainText.indexOf('//') >= 0) {
    const protoRelRe: RegExp = /\/\/(?:[0-9A-Za-z-]+\.)+[A-Za-z]{2,24}(?::\d{1,5})?(?:[/?#][0-9A-Za-z._~:/?#%@!$&()*+,;=\-|]*)?/g;
    let prm: RegExpExecArray | null = protoRelRe.exec(plainText);
    while (prm !== null) {
      const cleaned: string = stripTrailingPunctuation(prm[0]);
      if (cleaned.length > 2 && isProtocolRelativeBoundaryBefore(plainText, prm.index)) {
        const meta: CommentJumpLink | null = resolveLinkMeta(cleaned, localMap);
        if (meta !== null) {
          matches.push({
            start: prm.index,
            end: prm.index + cleaned.length,
            rawText: cleaned,
            link: meta
          });
        }
      }
      prm = protoRelRe.exec(plainText);
    }
  }

  // 2c. 全量无协议头合规裸域名与短链扫描（线性无嵌套量词正则 + `.` 快路径预筛 + 严格边界/后缀/RFC1035 防误报）
  if (plainText.indexOf('.') >= 0) {
    const bareRe: RegExp = /(?:[0-9A-Za-z-]+\.)+[A-Za-z]{2,24}(?::\d{1,5})?(?:[/?#][0-9A-Za-z._~:/?#%@!$&()*+,;=\-|]*)?/g;
    let bm: RegExpExecArray | null = bareRe.exec(plainText);
    while (bm !== null) {
      const cleaned: string = stripTrailingPunctuation(bm[0]);
      if (cleaned.length > 0 &&
        isBareDomainBoundaryBefore(plainText, bm.index) &&
        isBareDomainBoundaryAfter(plainText, bm.index + cleaned.length, cleaned.search(/[/?#]/) >= 0) &&
        isQualifiedBareWebUrl(cleaned)) {
        const meta: CommentJumpLink | null = resolveLinkMeta(cleaned, localMap);
        if (meta !== null) {
          matches.push({
            start: bm.index,
            end: bm.index + cleaned.length,
            rawText: cleaned,
            link: meta
          });
        }
      }
      bm = bareRe.exec(plainText);
    }
  }

  // 3. 评论文本内裸 B 站编号扫描（BV1... / av... / ep... / ss... / cv...）
  const idRe: RegExp = /(?:BV1[0-9A-Za-z]{9}|av\d{4,12}|ep\d{3,10}|ss\d{3,10}|cv\d{3,10})/gi;
  let idm: RegExpExecArray | null = idRe.exec(plainText);
  while (idm !== null) {
    const rawId: string = idm[0];
    const startIdx: number = idm.index;
    const endIdx: number = startIdx + rawId.length;
    if (isWordBoundaryBefore(plainText, startIdx) && isWordBoundaryAfter(plainText, endIdx)) {
      const meta: CommentJumpLink | null = resolveLinkMeta(rawId, localMap);
      if (meta !== null) {
        matches.push({
          start: startIdx,
          end: endIdx,
          rawText: rawId,
          link: meta
        });
      }
    }
    idm = idRe.exec(plainText);
  }

  if (matches.length === 0) {
    pushPlainOrTimeText(plainText, enableTimestamps, maxDurationSec, out);
    return;
  }

  // 按起始位置升序、长度降序排序（完整带协议 URL 优先于裸域名与局部 ID，普通链接/提及同位同长优先于搜索词）
  matches.sort((a: RawLinkMatch, b: RawLinkMatch) => {
    if (a.start !== b.start) {
      return a.start - b.start;
    }
    const lenDiff: number = (b.end - b.start) - (a.end - a.start);
    if (lenDiff !== 0) {
      return lenDiff;
    }
    const aWs: number = a.link.kind === 'word_search' ? 1 : 0;
    const bWs: number = b.link.kind === 'word_search' ? 1 : 0;
    return aWs - bWs;
  });

  let cursor: number = 0;
  for (let i = 0; i < matches.length; i++) {
    const cur: RawLinkMatch = matches[i];
    if (cur.start < cursor) {
      continue;
    }
    const isMatchOnce: boolean = cur.link.kind === 'word_search'
      ? cur.link.matchOnce !== false
      : cur.link.matchOnce === true;
    if (isMatchOnce && matchedOnceKeys.has(cur.link.key)) {
      continue;
    }
    if (cur.start > cursor) {
      pushPlainOrTimeText(plainText.substring(cursor, cur.start), enableTimestamps, maxDurationSec, out);
    }
    if (isMatchOnce) {
      matchedOnceKeys.add(cur.link.key);
    }
    if (cur.link.kind === 'mention') {
      out.push({
        segKind: 'mention_text',
        text: cur.rawText,
        url: cur.link.url,
        large: false,
        linkKind: 'mention',
        linkKey: cur.rawText,
        linkTitle: cur.link.title !== '' ? cur.link.title : cur.rawText.replace(/^@+/, ''),
        timeSec: -1
      });
    } else if (cur.link.kind === 'word_search') {
      const searchKw: string = (cur.link.searchKeyword !== undefined && cur.link.searchKeyword !== '')
        ? cur.link.searchKeyword
        : (cur.link.title !== '' ? cur.link.title : cur.rawText);
      const wsUrl: string = cur.link.url !== '' ? cur.link.url : buildWordSearchSchemeUrl(searchKw);
      const iconBefore: boolean = cur.link.iconPosition === 0;
      const textSeg: RichTextSegment = {
        segKind: 'link_text',
        text: cur.rawText,
        url: wsUrl,
        large: false,
        linkKind: 'word_search',
        linkKey: cur.rawText,
        linkTitle: searchKw,
        timeSec: -1,
        searchKeyword: searchKw
      };
      const iconSeg: RichTextSegment = {
        segKind: 'link_icon',
        text: '',
        url: wsUrl,
        large: false,
        linkKind: 'word_search',
        linkKey: cur.rawText,
        linkTitle: searchKw,
        timeSec: -1,
        searchKeyword: searchKw
      };
      if (iconBefore) {
        out.push(iconSeg);
        out.push(textSeg);
      } else {
        out.push(textSeg);
        out.push(iconSeg);
      }
    } else {
      const displayTitle: string = cur.link.title !== '' ? cur.link.title : cur.rawText;
      out.push({
        segKind: 'link_icon',
        text: '',
        url: cur.link.url,
        large: false,
        linkKind: cur.link.kind,
        linkKey: cur.rawText,
        linkTitle: displayTitle,
        timeSec: -1,
        picUrls: cur.link.picUrls,
        picRid: cur.link.picRid
      });
      out.push({
        segKind: 'link_text',
        text: '\u2009' + displayTitle + '\u2009',
        url: cur.link.url,
        large: false,
        linkKind: cur.link.kind,
        linkKey: cur.rawText,
        linkTitle: displayTitle,
        timeSec: -1,
        picUrls: cur.link.picUrls,
        picRid: cur.link.picRid
      });
    }
    cursor = cur.end;
  }

  if (cursor < plainText.length) {
    pushPlainOrTimeText(plainText.substring(cursor), enableTimestamps, maxDurationSec, out);
  }
}

/** 将评论/动态文本拆分为表情、纯文本、可点击时间点与可点击站内链接/搜索词段（每段严格对应单个 ArkUI Text 子节点） */
export function tokenizeRichText(
  raw: string,
  jumpLinks: CommentJumpLink[],
  enableLinks: boolean,
  enableTimestamps: boolean = false,
  maxDurationSec: number = 0,
  enableWordSearch: boolean = COMMENT_WORD_SEARCH_DEFAULT
): RichTextSegment[] {
  const emoteSegs: EmoteSegment[] = BiliEmoteApi.tokenize(raw);
  const out: RichTextSegment[] = [];
  if (!enableLinks) {
    for (let i = 0; i < emoteSegs.length; i++) {
      const es: EmoteSegment = emoteSegs[i];
      if (es.isEmote && es.url !== '') {
        out.push({
          segKind: 'emote',
          text: es.text,
          url: es.url,
          large: es.large,
          linkKind: '',
          linkKey: '',
          linkTitle: '',
          timeSec: -1
        });
      } else {
        pushPlainOrTimeText(es.text, enableTimestamps, maxDurationSec, out);
      }
    }
    return out;
  }

  const localMap: Map<string, CommentJumpLink> = buildLocalLinkLookup(jumpLinks);
  const occCounters: Map<string, number> = new Map<string, number>();
  const matchedOnceKeys: Set<string> = new Set<string>();
  for (let i = 0; i < emoteSegs.length; i++) {
    const es: EmoteSegment = emoteSegs[i];
    if (es.isEmote && es.url !== '') {
      out.push({
        segKind: 'emote',
        text: es.text,
        url: es.url,
        large: es.large,
        linkKind: '',
        linkKey: '',
        linkTitle: '',
        timeSec: -1
      });
    } else {
      scanPlainTextLinks(
        es.text,
        jumpLinks,
        localMap,
        enableTimestamps,
        maxDurationSec,
        out,
        occCounters,
        enableWordSearch,
        matchedOnceKeys
      );
    }
  }
  return out;
}

const RICH_TEXT_CACHE_MAX: number = 256;
const RICH_TEXT_SEG_CACHE: Map<string, RichTextSegment[]> = new Map<string, RichTextSegment[]>();

function buildRichTextCacheKey(
  raw: string,
  jumpLinks: CommentJumpLink[],
  enableLinks: boolean,
  enableTimestamps: boolean,
  maxDurationSec: number,
  emoteRev: number,
  enableWordSearch: boolean
): string {
  let jlSig: string = '';
  if (enableLinks && jumpLinks.length > 0) {
    const parts: string[] = [];
    for (let i = 0; i < jumpLinks.length; i++) {
      const jl: CommentJumpLink = jumpLinks[i];
      const picSig: string = (jl.picUrls !== undefined && jl.picUrls.length > 0) ? ('|p:' + jl.picUrls.join(';')) : '';
      const ridSig: string = (jl.picRid !== undefined && jl.picRid !== '') ? ('|r:' + jl.picRid) : '';
      const occSig: string = (jl.matchOccurrence !== undefined && jl.matchOccurrence >= 0) ? ('|o:' + String(jl.matchOccurrence)) : '';
      const kwSig: string = (jl.searchKeyword !== undefined && jl.searchKeyword !== '') ? ('|k:' + jl.searchKeyword) : '';
      const moSig: string = jl.matchOnce !== undefined ? ('|m:' + (jl.matchOnce ? '1' : '0')) : '';
      const ipSig: string = jl.iconPosition !== undefined ? ('|i:' + String(jl.iconPosition)) : '';
      parts.push(jl.kind + ':' + jl.key + '>' + jl.url + '>' + jl.title + picSig + ridSig + occSig + kwSig + moSig + ipSig);
    }
    jlSig = '|j:' + parts.join(',');
  }
  return String(emoteRev) + '|' + (enableLinks ? '1' : '0') + '|ws:' + (enableWordSearch ? '1' : '0') + '|' +
    (enableTimestamps ? String(maxDurationSec) : '-1') + jlSig + '|' + raw;
}

/** 带容量上限 LRU 缓存的富文本分词入口（供评论区/动态流高频滚屏与节点复用 O(1) 命中，消除每帧重复正则扫描） */
export function tokenizeRichTextCached(
  raw: string,
  jumpLinks: CommentJumpLink[],
  enableLinks: boolean,
  enableTimestamps: boolean = false,
  maxDurationSec: number = 0,
  emoteRev: number = 0,
  enableWordSearch: boolean = COMMENT_WORD_SEARCH_DEFAULT
): RichTextSegment[] {
  const key: string = buildRichTextCacheKey(
    raw,
    jumpLinks,
    enableLinks,
    enableTimestamps,
    maxDurationSec,
    emoteRev,
    enableWordSearch
  );
  const hit: RichTextSegment[] | undefined = RICH_TEXT_SEG_CACHE.get(key);
  if (hit !== undefined) {
    return hit;
  }
  const segs: RichTextSegment[] = tokenizeRichText(
    raw,
    jumpLinks,
    enableLinks,
    enableTimestamps,
    maxDurationSec,
    enableWordSearch
  );
  if (RICH_TEXT_SEG_CACHE.size >= RICH_TEXT_CACHE_MAX) {
    const oldest = RICH_TEXT_SEG_CACHE.keys().next();
    if (!oldest.done && oldest.value !== undefined) {
      RICH_TEXT_SEG_CACHE.delete(oldest.value);
    }
  }
  RICH_TEXT_SEG_CACHE.set(key, segs);
  return segs;
}

export function clearRichTextTokenCacheForTests(): void {
  RICH_TEXT_SEG_CACHE.clear();
}

/** 统计评论列表（含外层楼中楼预览）中已提取的 `word_search` 链接总数（可选跳过置顶评论 `isTop`） */
export function countWordSearchJumpLinks(items: CommentItem[], skipTop: boolean = false): number {
  let total: number = 0;
  for (let i = 0; i < items.length; i++) {
    const item: CommentItem = items[i];
    if (skipTop && item.isTop === true) {
      continue;
    }
    const jl: CommentJumpLink[] | undefined = item.jumpLinks;
    if (jl !== undefined) {
      for (let j = 0; j < jl.length; j++) {
        if (jl[j].kind === 'word_search') {
          total += 1;
        }
      }
    }
    const subs: CommentItem[] = item.subReplies;
    if (subs !== undefined && subs.length > 0) {
      total += countWordSearchJumpLinks(subs, false);
    }
  }
  return total;
}

/**
 * 判定已登录 Web 评论页是否需要通过客户端 gRPC 通道补全 `word_search` 蓝字搜索词：
 * - 实测 B 站已登录 Web 评论接口（`/x/v2/reply/wbi/main` / `/x/v2/reply/main`）对部分登录态会静默剥离
 *   普通主评论（`replies`）中 `content.jump_url` 的 `is_word_search` 蓝字搜索词（即使 `upper.top` 置顶评
 *   偶尔独立缓存了 1 条搜索词，普通主评论仍全部为 0），而官方 App gRPC `MainList` 稳定下发完整搜索词；
 * - 因此当列表含普通（非置顶）主评论时以普通主评论的 `word_search` 数量为判据（为 0 即触发补全）；仅在整页
 *   全为置顶评论时回退统计全列表；
 * - 绝不改动主通道评论排序、点赞/点踩态（`action`）与分页游标。
 */
export function shouldEnrichWordSearchViaGrpc(
  hasLogin: boolean,
  acceptedSource: string,
  wordSearchEnabled: boolean,
  items: CommentItem[]
): boolean {
  if (!wordSearchEnabled || !hasLogin || acceptedSource === 'grpc_main' || items.length === 0) {
    return false;
  }
  let hasNonTop: boolean = false;
  for (let i = 0; i < items.length; i++) {
    if (items[i].isTop !== true) {
      hasNonTop = true;
      break;
    }
  }
  return countWordSearchJumpLinks(items, hasNonTop) === 0;
}

function collectDonorWordSearchMap(
  donorItems: CommentItem[],
  out: Map<string, CommentJumpLink[]>
): void {
  for (let i = 0; i < donorItems.length; i++) {
    const item: CommentItem = donorItems[i];
    if (item.rpid !== '' && item.isGoods !== true && item.jumpLinks !== undefined && item.jumpLinks.length > 0) {
      const wsOnly: CommentJumpLink[] = [];
      for (let j = 0; j < item.jumpLinks.length; j++) {
        if (item.jumpLinks[j].kind === 'word_search') {
          wsOnly.push(item.jumpLinks[j]);
        }
      }
      if (wsOnly.length > 0 && !out.has(item.rpid)) {
        out.set(item.rpid, wsOnly);
      }
    }
    if (item.subReplies !== undefined && item.subReplies.length > 0) {
      collectDonorWordSearchMap(item.subReplies, out);
    }
  }
}

function applyDonorWordSearchToList(
  targetItems: CommentItem[],
  donorMap: Map<string, CommentJumpLink[]>
): number {
  let mergedCount: number = 0;
  for (let i = 0; i < targetItems.length; i++) {
    const item: CommentItem = targetItems[i];
    if (item.isGoods !== true && item.rpid !== '' && item.content !== '') {
      const donorWs: CommentJumpLink[] | undefined = donorMap.get(item.rpid);
      if (donorWs !== undefined && donorWs.length > 0) {
        const base: CommentJumpLink[] = item.jumpLinks !== undefined ? item.jumpLinks.slice() : [];
        const existingKeys: Set<string> = new Set<string>();
        for (let j = 0; j < base.length; j++) {
          existingKeys.add(base[j].key);
        }
        let added: boolean = false;
        for (let j = 0; j < donorWs.length; j++) {
          const cand: CommentJumpLink = donorWs[j];
          if (cand.key !== '' && !existingKeys.has(cand.key) && item.content.indexOf(cand.key) >= 0) {
            existingKeys.add(cand.key);
            base.push(cand);
            mergedCount += 1;
            added = true;
          }
        }
        if (added) {
          item.jumpLinks = base;
        }
      }
    }
    if (item.subReplies !== undefined && item.subReplies.length > 0) {
      mergedCount += applyDonorWordSearchToList(item.subReplies, donorMap);
    }
  }
  return mergedCount;
}

/**
 * 按精确 `rpid` 将 gRPC 补全通道返回的 `word_search` 蓝字搜索词安全合入主通道评论列表（含楼中楼预览）：
 * - 严格跳过带货/商单评论（`isGoods === true`），不污染已有链接/提及、点赞态、排序与分页游标；
 * - 校验关键词确在评论正文中出现并按 `key` 去重。
 */
export function mergeWordSearchLinksByRpid(
  targetItems: CommentItem[],
  donorItems: CommentItem[]
): number {
  if (targetItems.length === 0 || donorItems.length === 0) {
    return 0;
  }
  const donorMap: Map<string, CommentJumpLink[]> = new Map<string, CommentJumpLink[]>();
  collectDonorWordSearchMap(donorItems, donorMap);
  if (donorMap.size === 0) {
    return 0;
  }
  return applyDonorWordSearchToList(targetItems, donorMap);
}

/**
 * 判定富文本内普通站内/网页链接段（`link_text`）是否应绑定点击跳转事件。
 */
export function shouldBindRichTextLinkClick(clickableLinks: boolean, hasLinkHandler: boolean): boolean {
  return clickableLinks && hasLinkHandler;
}

/**
 * 判定富文本内 `@提及` 蓝字段（`mention_text`）是否应绑定点击跳转事件：
 * 与普通链接独立控制，便于外层楼中楼预览（`SubReplyPreviewCard`）在保持 `clickableLinks: false`
 * 防止误触视频/外链的同时，允许蓝色 `@id` 直接点击跳转用户主页。
 */
export function shouldBindRichTextMentionClick(clickableMentions: boolean, hasLinkHandler: boolean): boolean {
  return clickableMentions && hasLinkHandler;
}
