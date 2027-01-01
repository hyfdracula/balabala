import { Want } from '@kit.AbilityKit';
import { avToBv, bvToAv } from '../core/net/Md5';
import { extractMergedUrlParams, isBiliLotteryH5Url, normalizeLotteryH5Url } from './DynamicLotteryJumpHelper';
import { WebRouteParam } from './Types';

export const COURSE_PLAY_BASE: string = 'https://www.bilibili.com/cheese/play/';

export function courseKeyFromUrl(url: string): string {
  const match = stripQueryAndHash(url).toLowerCase().match(
    /^https?:\/\/(?:(?:www|m)\.)?bilibili\.com\/cheese\/play\/((?:ss|ep)[1-9]\d*)\/?$/);
  return match !== null && Number.isSafeInteger(Number(match[1].substring(2))) ? match[1] : '';
}

export interface ParsedBiliLink {
  kind: string; // 'video' | 'bangumi' | 'course' | 'live' | 'space' | 'article' | 'opus' | 'dynamic' | 'lottery' | 'upower_qa' | 'upower' | 'music_detail' | 'shortlink'
  bvid: string;
  aid: number;
  cid: number;
  pageIndex: number;
  startMs: number;
  seasonId: number;
  epId: number;
  roomId: number;
  mid: number;
  articleId: string;
  dynamicId?: string;
  webUrl?: string;
  qaId?: string;
  shortUrl: string;
  sourceUri: string;
}

export interface IncomingLinkPayload {
  seq: number;
  ts: number;
  link: ParsedBiliLink;
}

export interface ShareRecordLike {
  content?: string;
  uri?: string;
  title?: string;
  description?: string;
  extraData?: Record<string, Object>;
}

export const BILI_SHORT_LINK_HOSTS: string[] = [
  'b23.tv',
  'b22.top',
  'acg.tv',
  'bili2233.cn',
  'bili22.cn',
  'bili23.cn',
  'bili33.cn'
];

const SOCIAL_BRIDGE_HOSTS: string[] = [
  'c.pc.qq.com',
  'a.app.qq.com',
  'urlsec.qq.com',
  'ti.qq.com',
  'cgi.connect.qq.com',
  'weixin110.qq.com'
];

const WRAPPER_QUERY_KEYS: string[] = [
  'url',
  'target',
  'uri',
  'link',
  'jump_url',
  'jumpurl',
  'qqdocurl',
  'ark_url',
  'bili_ref',
  'schema',
  'preurl',
  'android_schema',
  'ios_schema',
  'pfurl',
  'rawurl',
  'share_url',
  'origin_url',
  'source_url',
  'targeturl',
  'open_url',
  'fallback_url',
  'redirect',
  'redirect_url',
  'redirect_uri',
  'back_url',
  'backurl',
  'goto',
  'next',
  'h5_url',
  'dest',
  'awaken_url',
  'target_url',
  'from_url',
  '-btarget'
];

function safeDecode(raw: string): string {
  try {
    return decodeURIComponent(raw);
  } catch (_e) {
    return raw;
  }
}

function parsePositiveInt(raw: string | undefined): number {
  if (raw === undefined) {
    return 0;
  }
  const clean: string = raw.trim();
  if (!/^\d+$/.test(clean)) {
    return 0;
  }
  const n: number = Number(clean);
  if (!Number.isFinite(n) || n <= 0) {
    return 0;
  }
  return Math.floor(n);
}

function parseSeekTimeSecToMs(raw: string | undefined): number {
  if (raw === undefined) {
    return 0;
  }
  const clean: string = raw.trim().toLowerCase();
  if (clean === '') {
    return 0;
  }
  if (/^\d+(?:\.\d+)?$/.test(clean)) {
    const sec: number = Number(clean);
    return Number.isFinite(sec) && sec > 0 ? Math.floor(sec * 1000) : 0;
  }
  const hmsMatch: RegExpMatchArray | null = clean.match(/^(?:(\d+)h)?(?:(\d+)m)?(?:(\d+(?:\.\d+)?)s?)?$/);
  if (hmsMatch !== null && (hmsMatch[1] !== undefined || hmsMatch[2] !== undefined || hmsMatch[3] !== undefined)) {
    const h: number = hmsMatch[1] !== undefined ? Number(hmsMatch[1]) : 0;
    const m: number = hmsMatch[2] !== undefined ? Number(hmsMatch[2]) : 0;
    const s: number = hmsMatch[3] !== undefined ? Number(hmsMatch[3]) : 0;
    const totalSec: number = h * 3600 + m * 60 + s;
    return Number.isFinite(totalSec) && totalSec > 0 ? Math.floor(totalSec * 1000) : 0;
  }
  return 0;
}

function parseQueryParams(uri: string): Record<string, string> {
  const out: Record<string, string> = {};
  const qIdx: number = uri.indexOf('?');
  if (qIdx < 0) {
    return out;
  }
  const hashIdx: number = uri.indexOf('#', qIdx + 1);
  const qs: string = hashIdx >= 0 ? uri.substring(qIdx + 1, hashIdx) : uri.substring(qIdx + 1);
  if (qs === '') {
    return out;
  }
  const pairs: string[] = qs.split('&');
  for (let i = 0; i < pairs.length; i++) {
    const pair: string = pairs[i];
    if (pair === '') {
      continue;
    }
    const eq: number = pair.indexOf('=');
    const rawKey: string = eq >= 0 ? pair.substring(0, eq) : pair;
    const rawVal: string = eq >= 0 ? pair.substring(eq + 1) : '';
    const key: string = safeDecode(rawKey).trim().toLowerCase();
    if (key !== '' && out[key] === undefined) {
      out[key] = rawVal;
    }
  }
  return out;
}

function parseHashFragment(uri: string): string {
  const hashIdx: number = uri.indexOf('#');
  if (hashIdx < 0) {
    return '';
  }
  return uri.substring(hashIdx + 1).trim();
}

function stripQueryAndHash(uri: string): string {
  let end: number = uri.length;
  const qIdx: number = uri.indexOf('?');
  if (qIdx >= 0 && qIdx < end) {
    end = qIdx;
  }
  const hIdx: number = uri.indexOf('#');
  if (hIdx >= 0 && hIdx < end) {
    end = hIdx;
  }
  return uri.substring(0, end);
}

function normalizeBvid(raw: string): string {
  const exact: RegExpMatchArray | null = raw.match(/BV1[0-9A-Za-z]{9}/);
  if (exact !== null && exact.length > 0) {
    return exact[0];
  }
  const ci: RegExpMatchArray | null = raw.match(/(?:^|[^0-9A-Za-z])(bv1[0-9A-Za-z]{9})(?:$|[^0-9A-Za-z])/i);
  if (ci !== null && ci.length > 1) {
    return 'BV1' + ci[1].substring(3);
  }
  return '';
}

function makeEmptyLink(kind: string, sourceUri: string): ParsedBiliLink {
  return {
    kind: kind,
    bvid: '',
    aid: 0,
    cid: 0,
    pageIndex: 0,
    startMs: 0,
    seasonId: 0,
    epId: 0,
    roomId: 0,
    mid: 0,
    articleId: '',
    dynamicId: '',
    webUrl: '',
    qaId: '',
    shortUrl: '',
    sourceUri: sourceUri
  };
}

function extractVideoModifiers(uri: string, params: Record<string, string>): number[] {
  const cid: number = parsePositiveInt(params['cid'] !== undefined ? safeDecode(params['cid']) : undefined);
  const pageRaw: string | undefined = params['p'] !== undefined ? params['p'] : params['page'];
  const pageIndex: number = parsePositiveInt(pageRaw !== undefined ? safeDecode(pageRaw) : undefined);

  let startMs: number = 0;
  const spRaw: string | undefined = params['start_progress'] !== undefined
    ? params['start_progress']
    : (params['start_ms'] !== undefined ? params['start_ms'] : params['progress_ms']);
  if (spRaw !== undefined) {
    startMs = parsePositiveInt(safeDecode(spRaw));
  }
  if (startMs <= 0 && params['t'] !== undefined) {
    startMs = parseSeekTimeSecToMs(safeDecode(params['t']));
  }
  if (startMs <= 0) {
    const hash: string = parseHashFragment(uri);
    if (hash !== '') {
      const hm: RegExpMatchArray | null = hash.match(/(?:^|&)t=([^&]+)/i);
      if (hm !== null && hm.length > 1) {
        startMs = parseSeekTimeSecToMs(safeDecode(hm[1]));
      }
    }
  }
  return [cid, pageIndex, startMs];
}

export function isBiliShortHostName(host: string): boolean {
  const low: string = host.trim().toLowerCase();
  for (let i = 0; i < BILI_SHORT_LINK_HOSTS.length; i++) {
    if (low === BILI_SHORT_LINK_HOSTS[i]) {
      return true;
    }
  }
  return false;
}

export function isSocialBridgeHostName(host: string): boolean {
  const low: string = host.trim().toLowerCase();
  for (let i = 0; i < SOCIAL_BRIDGE_HOSTS.length; i++) {
    if (low === SOCIAL_BRIDGE_HOSTS[i]) {
      return true;
    }
  }
  return false;
}

function extractUrlHostLower(raw: string): string {
  const s: string = raw.trim();
  let rest: string = '';
  if (/^https?:\/\//i.test(s)) {
    rest = s.replace(/^https?:\/\//i, '');
  } else if (s.startsWith('//')) {
    rest = s.substring(2);
  } else {
    return '';
  }
  const hostEnd: number = rest.search(/[/?#]/);
  const authority: string = hostEnd >= 0 ? rest.substring(0, hostEnd) : rest;
  if (authority === '' || authority.indexOf('@') >= 0) {
    return '';
  }
  const colonIdx: number = authority.lastIndexOf(':');
  return (colonIdx > 0 ? authority.substring(0, colonIdx) : authority).toLowerCase();
}

function isExactBiliHost(raw: string, requiredHost?: string): boolean {
  const clean: string = raw.trim();
  const host: string = extractUrlHostLower(/^https?:\/\//i.test(clean) ? clean : ('https://' + clean));
  if (host === '') {
    return false;
  }
  if (requiredHost !== undefined && requiredHost !== '') {
    return host === requiredHost;
  }
  return host === 'bilibili.com' || host.endsWith('.bilibili.com');
}

function isBiliScopedTargetUrl(raw: string): boolean {
  const clean: string = raw.trim();
  if (/^(?:bilibili|bili|balabala):\/\//i.test(clean)) {
    return true;
  }
  const host: string = extractUrlHostLower(clean);
  if (host !== '') {
    return host === 'bilibili.com' || host.endsWith('.bilibili.com') || isBiliShortHostName(host);
  }
  return /^(?:(?:www|m|live|space|t|d|mall|music|member)\.)?bilibili\.com\//i.test(clean) ||
    isShortBiliHost(clean);
}

/**
 * 从 QQ / 微信等已知中转跳板域名（如 c.pc.qq.com/middlem.html?pfurl=...、a.app.qq.com/...&android_schema=...）
 * 的查询参数中解包出被包裹的 B 站目标链接；仅当内层目标本身属于 B 站域名/官方短链/自定义协议时返回，
 * 严禁把跳板内包裹的第三方普通网页误判为站内资源。
 */
export function unwrapSocialBridgeBiliUrl(rawUrl: string, depth: number = 0): string {
  if (depth > 3) {
    return '';
  }
  const clean: string = unescapeShareTextUrl(rawUrl.trim());
  const host: string = extractUrlHostLower(clean);
  if (!isSocialBridgeHostName(host)) {
    return '';
  }
  const params: Record<string, string> = parseQueryParams(clean);
  for (let i = 0; i < WRAPPER_QUERY_KEYS.length; i++) {
    const rawVal: string | undefined = params[WRAPPER_QUERY_KEYS[i]];
    if (rawVal === undefined || rawVal === '') {
      continue;
    }
    const candidates: string[] = [];
    const once: string = unescapeShareTextUrl(safeDecode(rawVal).trim());
    const twice: string = unescapeShareTextUrl(safeDecode(once).trim());
    if (twice !== '' && twice !== once && /^(?:https?|bilibili|bili|balabala):\/\//i.test(twice)) {
      candidates.push(twice);
    }
    if (once !== '') {
      candidates.push(once);
    }
    if (twice !== '' && twice !== once && candidates.indexOf(twice) < 0) {
      candidates.push(twice);
    }
    for (let j = 0; j < candidates.length; j++) {
      const cand: string = candidates[j];
      if (isBiliScopedTargetUrl(cand) && parseBiliLink(cand) !== null) {
        return cand;
      }
      const nestedBridge: string = unwrapSocialBridgeBiliUrl(cand, depth + 1);
      if (nestedBridge !== '') {
        return nestedBridge;
      }
    }
  }
  return '';
}

/** 合并外层短链携带的分 P / cid / 空降时间修饰参数到重定向解析后的最终链接 */
export function mergeShortlinkModifiers(resolved: ParsedBiliLink, outer: ParsedBiliLink | null): ParsedBiliLink {
  if (outer === null) {
    return resolved;
  }
  if (resolved.cid <= 0 && outer.cid > 0) {
    resolved.cid = outer.cid;
  }
  if (resolved.pageIndex <= 0 && outer.pageIndex > 0) {
    resolved.pageIndex = outer.pageIndex;
  }
  if (resolved.startMs <= 0 && outer.startMs > 0) {
    resolved.startMs = outer.startMs;
  }
  return resolved;
}

function isShortBiliHost(uri: string): boolean {
  return /^(?:https?:\/\/)?(?:b23\.tv|b22\.top|acg\.tv|bili2233\.cn|bili22\.cn|bili23\.cn|bili33\.cn)\//i.test(uri.trim());
}

function normalizeCustomScheme(raw: string): string {
  if (/^bili:\/\//i.test(raw)) {
    return 'bilibili://' + raw.substring(7);
  }
  if (/^balabala:\/\//i.test(raw)) {
    return 'bilibili://' + raw.substring(11);
  }
  return raw;
}

function trimEmbeddedUrlPunctuation(raw: string): string {
  return raw.replace(/[),.;!?\]}>”’）》」』]+$/, '');
}

function unescapeShareTextUrl(raw: string): string {
  let out: string = raw;
  if (out.indexOf('\\/') >= 0) {
    out = out.replace(/\\\//g, '/');
  }
  if (out.indexOf('\\u002f') >= 0 || out.indexOf('\\u002F') >= 0 || out.indexOf('\\U002F') >= 0) {
    out = out.replace(/\\u002f/gi, '/');
  }
  if (out.indexOf('\\u003f') >= 0 || out.indexOf('\\u003F') >= 0 || out.indexOf('\\U003F') >= 0) {
    out = out.replace(/\\u003f/gi, '?');
  }
  if (out.indexOf('\\u003d') >= 0 || out.indexOf('\\u003D') >= 0 || out.indexOf('\\U003D') >= 0) {
    out = out.replace(/\\u003d/gi, '=');
  }
  if (out.indexOf('\\u0026') >= 0 || out.indexOf('\\u0026'.toUpperCase()) >= 0) {
    out = out.replace(/\\u0026/gi, '&');
  }
  if (out.indexOf('&amp;') >= 0 || out.indexOf('&AMP;') >= 0) {
    out = out.replace(/&amp;/gi, '&');
  }
  return out;
}

function extractEmbeddedUrlCandidates(raw: string): string[] {
  const normalized: string = unescapeShareTextUrl(raw);
  const out: string[] = [];
  const schemeRe: RegExp = /(?:https?|bilibili|bili|balabala):\/\/[^\s"'<>，。；！？、】）》」』”’}]+/gi;
  let m: RegExpExecArray | null = schemeRe.exec(normalized);
  while (m !== null) {
    const cleaned: string = trimEmbeddedUrlPunctuation(m[0]);
    if (cleaned !== '' && out.indexOf(cleaned) < 0) {
      out.push(cleaned);
    }
    m = schemeRe.exec(normalized);
  }
  const bareRe: RegExp = /(?:^|[\s"'<>（(【\[，。；！？、：:])((?:(?:www|m|live|space|t|d|mall)\.)?bilibili\.com\/[^\s"'<>，。；！？、】）》」』”’]+|(?:b23\.tv|b22\.top|acg\.tv|bili2233\.cn|bili22\.cn|bili23\.cn|bili33\.cn)\/[0-9A-Za-z._~-]+(?:\?[^\s"'<>，。；！？、】）》」』”’]+)?)/gi;
  let bm: RegExpExecArray | null = bareRe.exec(normalized);
  while (bm !== null) {
    if (bm.length > 1 && bm[1] !== undefined) {
      const bareClean: string = trimEmbeddedUrlPunctuation(bm[1]);
      if (bareClean !== '') {
        const full: string = 'https://' + bareClean;
        if (out.indexOf(full) < 0) {
          out.push(full);
        }
      }
    }
    bm = bareRe.exec(normalized);
  }
  return out;
}

/**
 * 解析外部唤起链接（QQ/微信分享文案、d.bilibili.com 唤端页、华为浏览器、系统分享、bilibili:///bili:///balabala:// Scheme、b23.tv 短链、H5 唤醒参数等）。
 */
export function parseBiliLink(rawInput: string, depth: number = 0): ParsedBiliLink | null {
  if (depth > 6) {
    return null;
  }
  let clean: string = rawInput.trim();
  if (clean === '') {
    return null;
  }
  if (clean.indexOf('\\/') >= 0 && /(?:https?|bilibili|bili|balabala):\\\/\\\//i.test(clean)) {
    clean = clean.replace(/\\\//g, '/');
  }
  if (clean.indexOf('\\u002f') >= 0 || clean.indexOf('\\u002F') >= 0 || clean.indexOf('\\U002F') >= 0) {
    clean = clean.replace(/\\u002f/gi, '/');
  }
  if (clean.indexOf('\\u003f') >= 0 || clean.indexOf('\\u003F') >= 0 || clean.indexOf('\\U003F') >= 0) {
    clean = clean.replace(/\\u003f/gi, '?');
  }
  if (clean.indexOf('\\u003d') >= 0 || clean.indexOf('\\u003D') >= 0 || clean.indexOf('\\U003D') >= 0) {
    clean = clean.replace(/\\u003d/gi, '=');
  }
  if (clean.indexOf('\\u0026') >= 0 || clean.indexOf('\\U0026') >= 0) {
    clean = clean.replace(/\\u0026/gi, '&');
  }
  if (clean.indexOf('&amp;') >= 0 || clean.indexOf('&AMP;') >= 0) {
    clean = clean.replace(/&amp;/gi, '&');
  }
  if (clean.startsWith('//')) {
    clean = 'https:' + clean;
  }
  // 兼容微信 / QQ 社交分享带中文标题前缀、换行或多个 URL 的富文案（如「【标题】 https://b23.tv/xxx」或含封面图 URL）
  if (!/^(?:https?|bilibili|bili|balabala):\/\//i.test(clean) || /\s/.test(clean)) {
    const embeddedList: string[] = extractEmbeddedUrlCandidates(clean);
    for (let i = 0; i < embeddedList.length; i++) {
      const embedded: string = embeddedList[i];
      if (embedded !== '' && embedded !== clean) {
        const nestedEmbedded: ParsedBiliLink | null = parseBiliLink(embedded, depth + 1);
        if (nestedEmbedded !== null) {
          return nestedEmbedded;
        }
      }
    }
  }
  clean = normalizeCustomScheme(clean);

  const params: Record<string, string> = parseQueryParams(clean);
  const mods: number[] = extractVideoModifiers(clean, params);
  const cid: number = mods[0];
  const pageIndex: number = mods[1];
  const startMs: number = mods[2];
  const basePath: string = stripQueryAndHash(clean);
  const lowerBase: string = basePath.toLowerCase();

  // 课堂和番剧共用 ss/ep，但编号不互通。无效课堂编号也不能回落为番剧。
  if (/^https?:\/\/(?:(?:www|m)\.)?bilibili\.com\/cheese\/play\//.test(lowerBase)) {
    const key = courseKeyFromUrl(basePath);
    if (key === '') {
      return null;
    }
    const course = makeEmptyLink('course', clean);
    course.webUrl = COURSE_PLAY_BASE + key;
    return course;
  }

  // 1. 优先识别路径或参数中的 BV 号（不抢占显式嵌套 URL 中的短链，先匹配外层路径与 bvid 参数）
  const pathBv: string = normalizeBvid(basePath);
  if (pathBv !== '') {
    const out: ParsedBiliLink = makeEmptyLink('video', clean);
    out.bvid = pathBv;
    out.aid = bvToAv(pathBv);
    out.cid = cid;
    out.pageIndex = pageIndex;
    out.startMs = startMs;
    return out;
  }
  if (params['bvid'] !== undefined) {
    const qBv: string = normalizeBvid(safeDecode(params['bvid']));
    if (qBv !== '') {
      const out: ParsedBiliLink = makeEmptyLink('video', clean);
      out.bvid = qBv;
      out.aid = bvToAv(qBv);
      out.cid = cid;
      out.pageIndex = pageIndex;
      out.startMs = startMs;
      return out;
    }
  }

  // 2. 番剧 / PGC 链接（ep / ss），须先于纯数字 aid 匹配避免误判
  const pgcEpMatch: RegExpMatchArray | null =
    basePath.match(/^bilibili:\/\/(?:pgc\/season\/ep|bangumi\/play\/ep|ep)\/(\d+)/i) ??
    basePath.match(/(?:^|\/)ep(\d+)(?:\.html?|\/|$)/i);
  if (pgcEpMatch !== null && pgcEpMatch.length > 1) {
    const eid: number = parsePositiveInt(pgcEpMatch[1]);
    if (eid > 0) {
      const out: ParsedBiliLink = makeEmptyLink('bangumi', clean);
      out.epId = eid;
      out.startMs = startMs;
      return out;
    }
  }
  const pgcSsMatch: RegExpMatchArray | null =
    basePath.match(/^bilibili:\/\/(?:pgc\/season|bangumi\/season|anime)\/(\d+)/i) ??
    basePath.match(/(?:^|\/)ss(\d+)(?:\.html?|\/|$)/i);
  if (pgcSsMatch !== null && pgcSsMatch.length > 1) {
    const sid: number = parsePositiveInt(pgcSsMatch[1]);
    if (sid > 0) {
      const out: ParsedBiliLink = makeEmptyLink('bangumi', clean);
      out.seasonId = sid;
      out.startMs = startMs;
      return out;
    }
  }
  const qEpId: number = parsePositiveInt(params['ep_id'] !== undefined ? safeDecode(params['ep_id']) : undefined);
  const qSeasonId: number = parsePositiveInt(params['season_id'] !== undefined ? safeDecode(params['season_id']) : undefined);
  if (qEpId > 0 || qSeasonId > 0) {
    const out: ParsedBiliLink = makeEmptyLink('bangumi', clean);
    out.epId = qEpId;
    out.seasonId = qSeasonId;
    out.startMs = startMs;
    return out;
  }

  // 3. 直播间链接（bilibili://live/{id} / live.bilibili.com/{id}）
  const liveMatch: RegExpMatchArray | null =
    basePath.match(/^bilibili:\/\/live\/(\d+)/i) ??
    basePath.match(/live\.bilibili\.com\/(?:h5\/|blanc\/)?(\d+)(?:\.html?|\/|$)/i);
  if (liveMatch !== null && liveMatch.length > 1) {
    const rid: number = parsePositiveInt(liveMatch[1]);
    if (rid > 0) {
      const out: ParsedBiliLink = makeEmptyLink('live', clean);
      out.roomId = rid;
      return out;
    }
  }
  if (lowerBase.indexOf('bilibili://live') === 0 || isExactBiliHost(basePath, 'live.bilibili.com')) {
    const qRoom: number = parsePositiveInt(
      params['room_id'] !== undefined ? safeDecode(params['room_id'])
        : (params['roomid'] !== undefined ? safeDecode(params['roomid']) : undefined)
    );
    if (qRoom > 0) {
      const out: ParsedBiliLink = makeEmptyLink('live', clean);
      out.roomId = qRoom;
      return out;
    }
  }

  // 4. 视频 AV / 纯数字 AID（华为浏览器 m.bilibili.com 唤起最常见的 bilibili://video/{aid} / story/{aid} / united_video/{aid} / ugc/video/{aid} 及 av{id}.html）
  const schemeAidMatch: RegExpMatchArray | null =
    basePath.match(/^bilibili:\/\/(?:video|story|united_video|ugc\/video|player|bangumi_video)\/(?:av)?(\d+)(?:\.html?|\/|$)/i) ??
    basePath.match(/bilibili\.com\/(?:s\/)?video\/(?:av)?(\d+)(?:\.html?|\/|$)/i) ??
    basePath.match(/(?:^|\/)av(\d+)(?:\.html?|\/|$)/i);
  if (schemeAidMatch !== null && schemeAidMatch.length > 1) {
    const aidNum: number = parsePositiveInt(schemeAidMatch[1]);
    const bv: string = aidNum > 0 ? avToBv(aidNum) : '';
    if (bv !== '') {
      const out: ParsedBiliLink = makeEmptyLink('video', clean);
      out.bvid = bv;
      out.aid = aidNum;
      out.cid = cid;
      out.pageIndex = pageIndex;
      out.startMs = startMs;
      return out;
    }
  }
  const qAidRaw: string | undefined = params['aid'] !== undefined ? params['aid']
    : (params['avid'] !== undefined ? params['avid'] : undefined);
  const qAid: number = parsePositiveInt(qAidRaw !== undefined ? safeDecode(qAidRaw).replace(/^av/i, '') : undefined);
  if (qAid > 0) {
    const bv: string = avToBv(qAid);
    if (bv !== '') {
      const out: ParsedBiliLink = makeEmptyLink('video', clean);
      out.bvid = bv;
      out.aid = qAid;
      out.cid = cid;
      out.pageIndex = pageIndex;
      out.startMs = startMs;
      return out;
    }
  }
  if (isExactBiliHost(basePath) && lowerBase.indexOf('/medialist/play') >= 0 && params['oid'] !== undefined) {
    const otypeRaw: string = params['otype'] !== undefined ? safeDecode(params['otype']).trim() : '';
    if (otypeRaw === '' || otypeRaw === '2') {
      const oidAid: number = parsePositiveInt(safeDecode(params['oid']));
      const oidBv: string = oidAid > 0 ? avToBv(oidAid) : '';
      if (oidBv !== '') {
        const out: ParsedBiliLink = makeEmptyLink('video', clean);
        out.bvid = oidBv;
        out.aid = oidAid;
        out.cid = cid;
        out.pageIndex = pageIndex;
        out.startMs = startMs;
        return out;
      }
    }
  }

  // 5. UP 主空间
  const spaceMatch: RegExpMatchArray | null =
    basePath.match(/^bilibili:\/\/(?:space|author|user)\/(\d+)(?:\.html?|\/|$)/i) ??
    basePath.match(/(?:space\.bilibili\.com|m\.bilibili\.com\/space)\/(\d+)(?:\.html?|\/|$)/i);
  if (spaceMatch !== null && spaceMatch.length > 1) {
    const mid: number = parsePositiveInt(spaceMatch[1]);
    if (mid > 0) {
      const out: ParsedBiliLink = makeEmptyLink('space', clean);
      out.mid = mid;
      return out;
    }
  }

  // 6. 专栏 / 图文 / 动态（cv / opus / t.bilibili.com / dynamic）
  const cvMatch: RegExpMatchArray | null =
    basePath.match(/^bilibili:\/\/article\/(\d+)(?:\.html?|\/|$)/i) ??
    basePath.match(/(?:^|\/read\/|\/)cv(\d+)(?:\.html?|\/|$)/i) ??
    basePath.match(/bilibili\.com\/read\/mobile\/(\d+)(?:\.html?|\/|$)/i);
  if (cvMatch !== null && cvMatch.length > 1) {
    const out: ParsedBiliLink = makeEmptyLink('article', clean);
    out.articleId = cvMatch[1];
    return out;
  }
  if (isExactBiliHost(basePath) && lowerBase.indexOf('/read/mobile') >= 0) {
    const mobileCvId: number = parsePositiveInt(params['id'] !== undefined ? safeDecode(params['id']) : undefined);
    if (mobileCvId > 0) {
      const out: ParsedBiliLink = makeEmptyLink('article', clean);
      out.articleId = String(mobileCvId);
      return out;
    }
  }
  const opusMatch: RegExpMatchArray | null =
    basePath.match(/^bilibili:\/\/opus\/detail\/(\d+)(?:\.html?|\/|$)/i) ??
    basePath.match(/\/opus\/(\d+)(?:\.html?|\/|$)/i);
  if (opusMatch !== null && opusMatch.length > 1) {
    const out: ParsedBiliLink = makeEmptyLink('opus', clean);
    out.articleId = opusMatch[1];
    return out;
  }
  const dynMatch: RegExpMatchArray | null =
    basePath.match(/^bilibili:\/\/(?:following\/detail|dynamic)\/(\d+)(?:\.html?|\/|$)/i) ??
    basePath.match(/(?:t|m|www)\.bilibili\.com\/h5\/dynamic\/detail\/(\d+)(?:\.html?|\/|$)/i) ??
    basePath.match(/(?:t\.bilibili\.com|(?:m|www)\.bilibili\.com\/dynamic)\/(\d+)(?:\.html?|\/|$)/i);
  if (dynMatch !== null && dynMatch.length > 1) {
    const out: ParsedBiliLink = makeEmptyLink('dynamic', clean);
    out.dynamicId = dynMatch[1];
    return out;
  }

  // 6.45 互动抽奖 / 预约抽奖 / 充电抽奖 H5（/h5/lottery/result、t.bilibili.com/lottery/h5/index/#/result、/opus-lottery/detial|detail、/h5/upower/lottery）
  if (isBiliLotteryH5Url(basePath)) {
    const normLotteryUrl: string = normalizeLotteryH5Url(clean);
    if (normLotteryUrl !== '') {
      const lotParams: Record<string, string> = extractMergedUrlParams(clean);
      const rawBizId: string = lotParams['business_id'] !== undefined && lotParams['business_id'] !== ''
        ? lotParams['business_id']
        : (lotParams['dyn_id'] ?? '');
      const rawBizType: string = lotParams['business_type'] ?? '';
      const out: ParsedBiliLink = makeEmptyLink('lottery', clean);
      out.webUrl = normLotteryUrl;
      if (/^\d+$/.test(rawBizId) && Number(rawBizId) > 0 && (rawBizType === '' || rawBizType === '1')) {
        out.dynamicId = rawBizId;
      }
      return out;
    }
  }

  // 6.5 充电专属问答（/h5/upower/qa-list|qa-detail|qa-publish|qa-set、/charge/h5/qa-*、member 端问答管理页）及充电专属主页
  const upowerQaMatch: RegExpMatchArray | null =
    basePath.match(/(?:^|\/)(?:h5\/upower|charge\/h5)\/(qa-list|qa-detail|qa-publish|qa-set)(?:\/|$)/i) ??
    basePath.match(/member\.bilibili\.com\/mall\/upower-manage\/qa\/(list|detail)(?:\/|$)/i);
  if (upowerQaMatch !== null && isExactBiliHost(basePath)) {
    const qaMid: number = parsePositiveInt(
      params['mid'] !== undefined ? safeDecode(params['mid'])
        : (params['up_mid'] !== undefined ? safeDecode(params['up_mid']) : undefined)
    );
    const rawQaId: string = params['qa_id'] !== undefined ? safeDecode(params['qa_id']).trim()
      : (params['id'] !== undefined ? safeDecode(params['id']).trim() : '');
    const safeQaId: string = /^\d+$/.test(rawQaId) ? rawQaId : '';
    let normalizedUrl: string = clean;
    if (/^http:\/\//i.test(normalizedUrl)) {
      normalizedUrl = 'https://' + normalizedUrl.substring(7);
    } else if (!/^https?:\/\//i.test(normalizedUrl)) {
      normalizedUrl = 'https://' + normalizedUrl;
    }
    const qaKindPath: string = upowerQaMatch.length > 1 ? upowerQaMatch[1].toLowerCase() : '';
    if (isExactBiliHost(basePath, 'member.bilibili.com') && lowerBase.indexOf('/mall/upower-manage/qa') >= 0) {
      if (qaKindPath === 'detail' && safeQaId !== '') {
        normalizedUrl = 'https://www.bilibili.com/h5/upower/qa-detail?qa_id=' + safeQaId + '&navhide=1';
      } else if (qaMid > 0) {
        normalizedUrl = 'https://www.bilibili.com/h5/upower/qa-list?mid=' + String(qaMid) + '&navhide=1';
      }
    }
    const out: ParsedBiliLink = makeEmptyLink('upower_qa', clean);
    out.mid = qaMid;
    out.qaId = safeQaId;
    out.webUrl = normalizedUrl;
    return out;
  }
  const upowerPageMatch: RegExpMatchArray | null =
    basePath.match(/(?:^|\/)(?:h5\/upower|charge\/h5)\/(?:index|rights|detail)(?:\/|$)/i);
  if (upowerPageMatch !== null && isExactBiliHost(basePath)) {
    const upMid: number = parsePositiveInt(
      params['mid'] !== undefined ? safeDecode(params['mid'])
        : (params['up_mid'] !== undefined ? safeDecode(params['up_mid']) : undefined)
    );
    let normalizedUrl: string = clean;
    if (/^http:\/\//i.test(normalizedUrl)) {
      normalizedUrl = 'https://' + normalizedUrl.substring(7);
    } else if (!/^https?:\/\//i.test(normalizedUrl)) {
      normalizedUrl = 'https://' + normalizedUrl;
    }
    const out: ParsedBiliLink = makeEmptyLink('upower', clean);
    out.mid = upMid;
    out.webUrl = normalizedUrl;
    return out;
  }

  // 6.6 发现视频音乐详情页（music.bilibili.com/h5/music-detail?music_id=MA...）
  if (isExactBiliHost(basePath, 'music.bilibili.com') && lowerBase.indexOf('/h5/music-detail') >= 0) {
    let normalizedUrl: string = clean;
    if (/^http:\/\//i.test(normalizedUrl)) {
      normalizedUrl = 'https://' + normalizedUrl.substring(7);
    } else if (!/^https?:\/\//i.test(normalizedUrl)) {
      normalizedUrl = 'https://' + normalizedUrl;
    }
    const out: ParsedBiliLink = makeEmptyLink('music_detail', clean);
    out.webUrl = normalizedUrl;
    return out;
  }

  // 7. 递归解包 H5 唤醒 / 浏览器包装参数（如 bilibili://main/h5awaken?url=... / bilibili://browser/?url=...）
  for (let i = 0; i < WRAPPER_QUERY_KEYS.length; i++) {
    const key: string = WRAPPER_QUERY_KEYS[i];
    const rawVal: string | undefined = params[key];
    if (rawVal === undefined || rawVal === '') {
      continue;
    }
    const candidates: string[] = [];
    const once: string = safeDecode(rawVal).trim();
    const twice: string = safeDecode(once).trim();
    // 若外层参数被二次 URL 编码（once 仍为 https%3A%2F%2F...），优先解析完全解码的 twice，避免丢失 ?p=&t= 等内层查询参数
    if (twice !== '' && twice !== once && /^(?:https?|bilibili|bili|balabala):\/\//i.test(twice)) {
      candidates.push(twice);
    }
    if (once !== '') {
      candidates.push(once);
    }
    if (twice !== '' && twice !== once && candidates.indexOf(twice) < 0) {
      candidates.push(twice);
    }
    for (let j = 0; j < candidates.length; j++) {
      const nested: ParsedBiliLink | null = parseBiliLink(candidates[j], depth + 1);
      if (nested !== null) {
        if (nested.cid <= 0 && cid > 0) {
          nested.cid = cid;
        }
        if (nested.pageIndex <= 0 && pageIndex > 0) {
          nested.pageIndex = pageIndex;
        }
        if (nested.startMs <= 0 && startMs > 0) {
          nested.startMs = startMs;
        }
        return nested;
      }
    }
  }

  // 8. 兜底匹配整串中的 BV 号（如分享文案或带嵌套参数的 URL）
  const fallbackBv: string = normalizeBvid(safeDecode(clean));
  if (fallbackBv !== '') {
    const out: ParsedBiliLink = makeEmptyLink('video', clean);
    out.bvid = fallbackBv;
    out.aid = bvToAv(fallbackBv);
    out.cid = cid;
    out.pageIndex = pageIndex;
    out.startMs = startMs;
    return out;
  }

  // 9. 短链（b23.tv / b22.top / acg.tv / bili2233.cn / bili22.cn / bili23.cn / bili33.cn）交由调用方异步追踪重定向后再解析
  const shortMatch: RegExpMatchArray | null =
    clean.match(/https?:\/\/(?:b23\.tv|b22\.top|acg\.tv|bili2233\.cn|bili22\.cn|bili23\.cn|bili33\.cn)\/[0-9A-Za-z._~-]+/i) ??
    (isShortBiliHost(clean) ? clean.match(/(?:b23\.tv|b22\.top|acg\.tv|bili2233\.cn|bili22\.cn|bili23\.cn|bili33\.cn)\/[0-9A-Za-z._~-]+/i) : null) ??
    clean.match(/(?:^|[\s"'<>（(【\[，。；！？、：:])((?:b23\.tv|b22\.top|acg\.tv|bili2233\.cn|bili22\.cn|bili23\.cn|bili33\.cn)\/[0-9A-Za-z._~-]+)/i);
  if (shortMatch !== null && shortMatch.length > 0) {
    const rawShort: string = (shortMatch.length > 1 && shortMatch[1] !== undefined) ? shortMatch[1] : shortMatch[0];
    const urlStr: string = /^https?:\/\//i.test(rawShort) ? rawShort : ('https://' + rawShort);
    const out: ParsedBiliLink = makeEmptyLink('shortlink', clean);
    out.shortUrl = urlStr;
    out.cid = cid;
    out.pageIndex = pageIndex;
    out.startMs = startMs;
    return out;
  }

  return null;
}

function looksLikeBiliLink(s: string): boolean {
  const low: string = s.toLowerCase();
  return low.indexOf('bilibili://') >= 0 ||
    low.indexOf('bili://') >= 0 ||
    low.indexOf('balabala://') >= 0 ||
    low.indexOf('bilibili.com') >= 0 ||
    low.indexOf('b23.tv') >= 0 ||
    low.indexOf('b22.top') >= 0 ||
    low.indexOf('acg.tv') >= 0 ||
    low.indexOf('bili2233.cn') >= 0 ||
    low.indexOf('bili22.cn') >= 0 ||
    low.indexOf('bili23.cn') >= 0 ||
    low.indexOf('bili33.cn') >= 0 ||
    /BV1[0-9A-Za-z]{9}/.test(s);
}

function scanValueForBiliUri(val: Object | undefined, depth: number, requireParsed: boolean): string {
  if (depth > 3 || val === undefined || val === null) {
    return '';
  }
  if (typeof val === 'string') {
    const clean: string = val.trim();
    if (clean === '') {
      return '';
    }
    if (requireParsed) {
      return parseBiliLink(clean) !== null ? clean : '';
    }
    return looksLikeBiliLink(clean) ? clean : '';
  }
  if (Array.isArray(val)) {
    const arr: Array<Object> = val as Array<Object>;
    for (let i = 0; i < arr.length; i++) {
      const hit: string = scanValueForBiliUri(arr[i], depth + 1, requireParsed);
      if (hit !== '') {
        return hit;
      }
    }
    return '';
  }
  if (typeof val === 'object') {
    const obj: Record<string, Object> = val as Record<string, Object>;
    const keys: string[] = Object.keys(obj);
    for (let i = 0; i < keys.length; i++) {
      const hit: string = scanValueForBiliUri(obj[keys[i]], depth + 1, requireParsed);
      if (hit !== '') {
        return hit;
      }
    }
  }
  return '';
}

/**
 * 从鸿蒙 Want 中提取外部唤起链接：
 * 优先返回可被 parseBiliLink 实际识别的 B 站链接（避免系统分享缩略图 file:// 或空框架 uri 抢占屏蔽 parameters 中的真实链接）。
 */
export function extractIncomingUriFromWant(want: Want): string {
  const rawWantUri: string = (want.uri !== undefined && typeof want.uri === 'string') ? want.uri.trim() : '';
  if (rawWantUri !== '' && parseBiliLink(rawWantUri) !== null) {
    return rawWantUri;
  }
  const paramKeys: string[] = [
    'uri',
    'url',
    'link',
    'deepLink',
    'deeplink',
    'targetUrl',
    'bili_url',
    'h5_url',
    'webUrl',
    'schema',
    'bili_ref',
    'preUrl',
    'preurl',
    'android_schema',
    'ios_schema',
    'shareUrl',
    'share_url',
    'jump_url',
    'jumpUrl',
    'qqdocurl',
    'ark_url',
    'rawUrl',
    'rawurl',
    'content',
    'text',
    'ohos.aafwk.param.uri',
    'ohos.ability.params.uri'
  ];
  let fallbackParamCandidate: string = '';
  if (want.parameters !== undefined) {
    for (let i = 0; i < paramKeys.length; i++) {
      const v: Object | undefined = want.parameters[paramKeys[i]];
      if (typeof v === 'string' && v.trim() !== '') {
        const cleanV: string = v.trim();
        if (parseBiliLink(cleanV) !== null) {
          return cleanV;
        }
        if (fallbackParamCandidate === '' && looksLikeBiliLink(cleanV)) {
          fallbackParamCandidate = cleanV;
        }
      }
    }
    const parsedScan: string = scanValueForBiliUri(want.parameters, 0, true);
    if (parsedScan !== '') {
      return parsedScan;
    }
    const bvidParam: Object | undefined = want.parameters['bvid'];
    if (typeof bvidParam === 'string' && bvidParam.trim() !== '') {
      return 'https://www.bilibili.com/video/' + bvidParam.trim();
    }
    const aidParam: Object | undefined = want.parameters['aid'] ?? want.parameters['avid'];
    if ((typeof aidParam === 'string' || typeof aidParam === 'number') && String(aidParam).trim() !== '') {
      const aidClean: string = String(aidParam).trim().replace(/^av/i, '');
      if (/^\d+$/.test(aidClean)) {
        return 'bilibili://video/' + aidClean;
      }
    }
    if (fallbackParamCandidate !== '') {
      return fallbackParamCandidate;
    }
    const looseScan: string = scanValueForBiliUri(want.parameters, 0, false);
    if (looseScan !== '') {
      return looseScan;
    }
  }
  return rawWantUri;
}

/** 从 ShareKit SharedRecord 列表（含 content/uri/title/description/extraData）中提取首个可识别的 B 站链接或分享文案 */
export function extractBiliUriFromShareRecords(records: Array<ShareRecordLike>): string {
  for (let i = 0; i < records.length; i++) {
    const rec: ShareRecordLike = records[i];
    const candidates: Array<string | undefined> = [rec.content, rec.uri, rec.title, rec.description];
    for (let j = 0; j < candidates.length; j++) {
      const c: string | undefined = candidates[j];
      if (typeof c === 'string' && c.trim() !== '' && parseBiliLink(c) !== null) {
        return c.trim();
      }
    }
    if (rec.extraData !== undefined) {
      const extraHit: string = scanValueForBiliUri(rec.extraData, 0, true);
      if (extraHit !== '') {
        return extraHit;
      }
    }
  }
  return '';
}

/** 当短链/中转页返回 200 HTML（无 Location 头）时，从 meta refresh / canonical / og:url 提取目标地址 */
export function extractRedirectUrlFromHtml(html: string, baseUrl: string): string {
  if (html.trim() === '') {
    return '';
  }
  const metaMatch: RegExpMatchArray | null =
    html.match(/<meta[^>]+http-equiv\s*=\s*["']?refresh["']?[^>]+content\s*=\s*["'][^"']*url\s*=\s*([^"'\s>]+)/i) ??
    html.match(/<meta[^>]+content\s*=\s*["'][^"']*url\s*=\s*([^"'\s>]+)[^>]+http-equiv\s*=\s*["']?refresh["']?/i);
  if (metaMatch !== null && metaMatch.length > 1) {
    const metaUrl: string = metaMatch[1].replace(/&amp;/gi, '&').trim();
    if (metaUrl !== '') {
      if (metaUrl.startsWith('//')) {
        return 'https:' + metaUrl;
      }
      if (metaUrl.startsWith('/')) {
        const originMatch: RegExpMatchArray | null = baseUrl.match(/^(https?:\/\/[^/?#]+)/i);
        return (originMatch !== null && originMatch.length > 1) ? (originMatch[1] + metaUrl) : metaUrl;
      }
      return metaUrl;
    }
  }
  const canonicalMatch: RegExpMatchArray | null =
    html.match(/<link[^>]+rel\s*=\s*["']canonical["'][^>]+href\s*=\s*["']([^"']+)["']/i) ??
    html.match(/<link[^>]+href\s*=\s*["']([^"']+)["'][^>]+rel\s*=\s*["']canonical["']/i);
  if (canonicalMatch !== null && canonicalMatch.length > 1) {
    const canUrl: string = canonicalMatch[1].replace(/&amp;/gi, '&').trim();
    if (canUrl !== '' && parseBiliLink(canUrl) !== null) {
      return canUrl.startsWith('//') ? ('https:' + canUrl) : canUrl;
    }
  }
  const ogUrlMatch: RegExpMatchArray | null =
    html.match(/<meta[^>]+property\s*=\s*["']og:url["'][^>]+content\s*=\s*["']([^"']+)["']/i) ??
    html.match(/<meta[^>]+content\s*=\s*["']([^"']+)["'][^>]+property\s*=\s*["']og:url["']/i);
  if (ogUrlMatch !== null && ogUrlMatch.length > 1) {
    const ogUrl: string = ogUrlMatch[1].replace(/&amp;/gi, '&').trim();
    if (ogUrl !== '' && parseBiliLink(ogUrl) !== null) {
      return ogUrl.startsWith('//') ? ('https:' + ogUrl) : ogUrl;
    }
  }
  const jsRedirectMatch: RegExpMatchArray | null =
    html.match(/(?:window\.|top\.|self\.)?location(?:\.href)?\s*=\s*["']((?:https?:)?\/\/[^"'\s<>]+)["']/i) ??
    html.match(/(?:window\.|top\.|self\.)?location\.(?:replace|assign)\(\s*["']((?:https?:)?\/\/[^"'\s<>]+)["']\s*\)/i);
  if (jsRedirectMatch !== null && jsRedirectMatch.length > 1) {
    const jsUrlRaw: string = jsRedirectMatch[1].replace(/&amp;/gi, '&').trim();
    const jsUrl: string = jsUrlRaw.startsWith('//') ? ('https:' + jsUrlRaw) : jsUrlRaw;
    if (jsUrl !== '' && jsUrl !== baseUrl.trim()) {
      return jsUrl;
    }
  }
  return '';
}

export function isShortLinkHostUrl(url: string): boolean {
  return isShortBiliHost(url);
}

/** 外部唤起、站内点击与网页初始地址共享同一组目标和标题。 */
export function resolveBiliWebRoute(link: ParsedBiliLink, fallbackUrl: string, hint: string = ''): WebRouteParam | null {
  let title: string = '';
  if (link.kind === 'course') {
    title = '课程详情';
  } else if (link.kind === 'music_detail') {
    title = '音乐详情';
  } else if (link.kind === 'lottery') {
    title = '互动抽奖';
  } else if (link.kind === 'upower_qa') {
    title = (link.qaId !== undefined && link.qaId !== '') ? '充电专属问答详情' : '充电专属问答';
  } else if (link.kind === 'upower') {
    title = '充电专属';
  } else {
    return null;
  }
  const url: string = link.webUrl || fallbackUrl;
  if (url === '') {
    return null;
  }
  return {
    url: url,
    title: hint !== '' && hint !== '网页链接' && !/^https?:\/\//i.test(hint) ? hint : title,
    upMid: link.mid > 0 ? Math.floor(link.mid) : undefined,
    qaId: link.qaId || undefined
  };
}
