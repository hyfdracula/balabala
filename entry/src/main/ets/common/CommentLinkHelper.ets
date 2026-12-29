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
import { CommentJumpLink } from './Types';

export interface CommentJumpExtractResult {
  isGoods: boolean;
  jumpLinks: CommentJumpLink[];
}

export interface LinkOpenPlan {
  mode: string; // 'bili' | 'system_browser' | 'view_picture' | 'unsupported'
  url: string;
  parsed: ParsedBiliLink | null;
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
  if (low.startsWith('bilibili://')) {
    return low.indexOf('bilibili://search') !== 0 && low.indexOf('bilibili://mall') !== 0;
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
  if (/^(?:(?:www|m|space|live|t|bangumi|member)\.)?bilibili\.com\/\S+/i.test(s)) {
    return true;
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

/**
 * 统一链接打开目标路由决策：
 * - B 站原生支持链接（视频/番剧/直播/UP空间/专栏/图文/动态/充电问答/音乐详情/短链）走站内调度；
 * - 已知 QQ / 微信安全跳转中转链接（c.pc.qq.com / a.app.qq.com / urlsec.qq.com 等）仅在内层确为 B 站目标时解包进站内；
 * - 其余合法 http/https 明文链接（含 bilibili.com/toy 等非原生网页与第三方外链）统一交由系统默认浏览器打开；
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
  if (linkKind === 'web') {
    if (isPlainHttpWebUrl(normalized)) {
      return { mode: 'system_browser', url: normalized, parsed: null };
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
  const parsed: ParsedBiliLink | null = parseBiliLink(normalized);
  if (parsed !== null) {
    return { mode: 'bili', url: normalized, parsed: parsed };
  }
  if (isPlainHttpWebUrl(normalized)) {
    return { mode: 'system_browser', url: normalized, parsed: null };
  }
  return { mode: 'unsupported', url: '', parsed: null };
}

function registerGlobalLink(link: CommentJumpLink): void {
  if (link.kind === 'web' || link.kind === 'mention' || link.kind === 'view_picture' || link.kind === 'lottery' ||
    !isBiliSiteUrlOrId(link.key)) {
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
 * 2. 站内链接提取（过滤掉蓝字搜索词 is_word_search 与商品外链，保留视频/番剧/直播/空间/动态/专栏/短链及官方标题）。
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

      // 跳过评论蓝字搜索词（非站内链接）
      if (extra !== null && (extra['is_word_search'] === true || asNum(extra['is_word_search']) === 1)) {
        continue;
      }
      if (pcUrl.toLowerCase().indexOf('search.bilibili.com') >= 0 ||
        appSchema.toLowerCase().indexOf('bilibili://search') === 0) {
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
          const candNorm: string = normalizeHttpScheme(candidates[j]);
          if (candNorm === '' || isCommercialUrl(candNorm)) {
            continue;
          }
          if (candNorm.toLowerCase().indexOf('search.bilibili.com') >= 0) {
            continue;
          }
          if (isPlainHttpWebUrl(candNorm)) {
            fallbackWebUrl = candNorm;
            break;
          }
        }
        if (fallbackWebUrl === '') {
          continue;
        }
        const webApiTitle: string = entry !== null ? asStr(entry['title']).trim() : '';
        const webDisplayTitle: string = isPlainHttpWebUrl(normalizeHttpScheme(cleanKey))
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
    if (item.key !== '') {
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
      return {
        key: rawMatch,
        title: friendlyLinkTitle('', rawMatch, parsed),
        url: parsed.webUrl !== undefined && parsed.webUrl !== '' ? parsed.webUrl : rawMatch,
        kind: parsed.kind
      };
    }
    const normBiliWeb: string = /^https?:\/\//i.test(rawMatch)
      ? normalizeHttpScheme(rawMatch)
      : (/^(?:(?:www|m|space|live|t|bangumi|member)\.)?bilibili\.com\/\S+/i.test(rawMatch)
        ? ('https://' + rawMatch)
        : '');
    if (normBiliWeb !== '' && isPlainHttpWebUrl(normBiliWeb)) {
      return {
        key: rawMatch,
        title: rawMatch,
        url: normBiliWeb,
        kind: 'web'
      };
    }
    return null;
  }
  const normPlainWeb: string = normalizeHttpScheme(rawMatch);
  if (isPlainHttpWebUrl(normPlainWeb)) {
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
  occCounters: Map<string, number>
): void {
  if (plainText === '') {
    return;
  }
  const matches: RawLinkMatch[] = [];

  // 1. 显式 jump_url 键值子串匹配（支持按出现次序精准绑定内联查看图片节点）与边界安全 @ 提及匹配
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

  // 2a. 全量明文 http/https 链接扫描（含 B 站非原生网页如 /toy/ 与第三方外部网页，统一走系统默认浏览器或原生站内跳转）
  const httpUrlRe: RegExp = /https?:\/\/[^\s\u4e00-\u9fff\u3000-\u303f\uff00-\uffef\u2018-\u201f<>'"`[\]{}]+/gi;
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

  // 2b. B 站自定义协议与无协议头裸域名链接扫描（bilibili:// / bilibili.com/... / b23.tv/... / bili2233.cn/...）
  const urlRe: RegExp = /(?:bilibili:\/\/[^\s\u4e00-\u9fff\u3000-\u303f\uff00-\uffef\u2018-\u201f<>'"`()[\]{}]+|(?:(?:www|m|space|live|t|bangumi|member)\.)?bilibili\.com\/[^\s\u4e00-\u9fff\u3000-\u303f\uff00-\uffef\u2018-\u201f<>'"`()[\]{}]+|(?:b23\.tv|b22\.top|acg\.tv|bili2233\.cn|bili22\.cn|bili23\.cn|bili33\.cn)\/[0-9A-Za-z._~/?#&=%+-]+)/gi;
  let m: RegExpExecArray | null = urlRe.exec(plainText);
  while (m !== null) {
    const cleaned: string = stripTrailingPunctuation(m[0]);
    if (cleaned.length > 0 && isWordBoundaryBefore(plainText, m.index)) {
      const meta: CommentJumpLink | null = resolveLinkMeta(cleaned, localMap);
      if (meta !== null) {
        matches.push({
          start: m.index,
          end: m.index + cleaned.length,
          rawText: cleaned,
          link: meta
        });
      }
    }
    m = urlRe.exec(plainText);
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

  // 按起始位置升序、长度降序排序（完整带协议 URL 优先于裸域名与局部 ID，杜绝残留 https://）
  matches.sort((a: RawLinkMatch, b: RawLinkMatch) => {
    if (a.start !== b.start) {
      return a.start - b.start;
    }
    return (b.end - b.start) - (a.end - a.start);
  });

  let cursor: number = 0;
  for (let i = 0; i < matches.length; i++) {
    const cur: RawLinkMatch = matches[i];
    if (cur.start < cursor) {
      continue;
    }
    if (cur.start > cursor) {
      pushPlainOrTimeText(plainText.substring(cursor, cur.start), enableTimestamps, maxDurationSec, out);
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

/** 将评论/动态文本拆分为表情、纯文本、可点击时间点与可点击站内链接段（每段严格对应单个 ArkUI Text 子节点） */
export function tokenizeRichText(
  raw: string,
  jumpLinks: CommentJumpLink[],
  enableLinks: boolean,
  enableTimestamps: boolean = false,
  maxDurationSec: number = 0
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
      scanPlainTextLinks(es.text, jumpLinks, localMap, enableTimestamps, maxDurationSec, out, occCounters);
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
  emoteRev: number
): string {
  let jlSig: string = '';
  if (enableLinks && jumpLinks.length > 0) {
    const parts: string[] = [];
    for (let i = 0; i < jumpLinks.length; i++) {
      const jl: CommentJumpLink = jumpLinks[i];
      const picSig: string = (jl.picUrls !== undefined && jl.picUrls.length > 0) ? ('|p:' + jl.picUrls.join(';')) : '';
      const ridSig: string = (jl.picRid !== undefined && jl.picRid !== '') ? ('|r:' + jl.picRid) : '';
      const occSig: string = (jl.matchOccurrence !== undefined && jl.matchOccurrence >= 0) ? ('|o:' + String(jl.matchOccurrence)) : '';
      parts.push(jl.kind + ':' + jl.key + '>' + jl.url + '>' + jl.title + picSig + ridSig + occSig);
    }
    jlSig = '|j:' + parts.join(',');
  }
  return String(emoteRev) + '|' + (enableLinks ? '1' : '0') + '|' +
    (enableTimestamps ? String(maxDurationSec) : '-1') + jlSig + '|' + raw;
}

/** 带容量上限 LRU 缓存的富文本分词入口（供评论区/动态流高频滚屏与节点复用 O(1) 命中，消除每帧重复正则扫描） */
export function tokenizeRichTextCached(
  raw: string,
  jumpLinks: CommentJumpLink[],
  enableLinks: boolean,
  enableTimestamps: boolean = false,
  maxDurationSec: number = 0,
  emoteRev: number = 0
): RichTextSegment[] {
  const key: string = buildRichTextCacheKey(raw, jumpLinks, enableLinks, enableTimestamps, maxDurationSec, emoteRev);
  const hit: RichTextSegment[] | undefined = RICH_TEXT_SEG_CACHE.get(key);
  if (hit !== undefined) {
    return hit;
  }
  const segs: RichTextSegment[] = tokenizeRichText(raw, jumpLinks, enableLinks, enableTimestamps, maxDurationSec);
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
