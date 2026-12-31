import { util } from '@kit.ArkTS';
import { rcp } from '@kit.RemoteCommunicationKit';
import { extractRedirectUrlFromHtml, isShortLinkHostUrl } from '../../common/BiliLinkParser';
import { DiagLog } from '../../common/DiagLog';
import { FollowedUpLabel } from '../../common/FollowedUpLabel';
import { sharedSeasonSubscribeCache } from '../api/SeasonSubscribeHelper';
import { isWbiRefreshableError } from '../api/PlayUrlResilienceRules';
import { PrefsStore } from '../storage/PrefsStore';
import { sharedWatchProgressIndex } from '../storage/WatchProgressHelper';
import { md5Hex } from './Md5';
import { MediaDownloadEngine } from './MediaDownloadEngine';
import { StreamDownloadResult } from './MediaDownloadRules';

export { StreamDownloadResult } from './MediaDownloadRules';

export const BILI_API_BASE: string = 'https://api.bilibili.com';
export const BILI_PASS_BASE: string = 'https://passport.bilibili.com';
export const BILI_LIVE_BASE: string = 'https://api.live.bilibili.com';
export const BILI_VC_BASE: string = 'https://api.vc.bilibili.com';
export const BILI_WEB_UA: string =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
export const BILI_REFERER: string = 'https://www.bilibili.com/';

const WBI_MIXIN_TAB: number[] = [
  46, 47, 18, 2, 53, 8, 23, 32, 15, 50, 10, 31, 58, 3, 45, 35,
  27, 43, 5, 49, 33, 9, 42, 19, 29, 28, 14, 39, 12, 38, 41, 13
];

export interface HttpCookieEntry {
  name: string;
  value: string;
}

export interface HttpJsonResult {
  ok: boolean;
  statusCode: number;
  code: number;
  message: string;
  raw: Record<string, Object> | null;
}

export interface HttpBytesResult {
  ok: boolean;
  statusCode: number;
  data: ArrayBuffer | null;
  headers: Record<string, string>;
}

/**
 * 鸿蒙原生 RemoteCommunicationKit (rcp) B 站网络引擎：
 * - 内置持久化 CookieJar（自动注入 Cookie 并捕获服务端 Set-Cookie）
 * - 自动初始化 buvid3 / buvid4 防止 412 风控拦截
 * - 完整实现 WBI 签名（每日自动拉取 img_key / sub_key 并按 32 位表重排）
 * - 支持二进制流与 Range 分片下载（供弹幕 seg.so 与 AVPlayer DASH Loader 复用）
 */
/**
 * 安全解析 HTTP JSON 响应体：
 * - 当服务端返回 HTML 错误页（如 404/412/502）或非 JSON 文本时，保留真实 HTTP statusCode，
 *   返回可读的中文错误提示，避免外层 catch 把 statusCode 抹零并透传底层 `SyntaxError` 到界面；
 * - 当 HTTP >= 400 且 JSON 缺少有效错误文案时，自动补齐可读 HTTP 状态提示，避免透传误导性 `code 0`。
 */
export function parseHttpJsonBody(txt: string, statusCode: number): HttpJsonResult {
  if (txt === '') {
    return { ok: false, statusCode: statusCode, code: -1, message: '空响应', raw: null };
  }
  const httpFallbackMsg = (code: number, fallback: string): string => {
    if (code === 412) {
      return '请求触发风控拦截（HTTP 412）';
    }
    if (code >= 400) {
      return '服务响应异常（HTTP ' + String(code) + '）';
    }
    return fallback;
  };
  try {
    const parsedRaw: Object | null = JSON.parse(txt) as Object | null;
    if (parsedRaw === null || typeof parsedRaw !== 'object' || Array.isArray(parsedRaw)) {
      return {
        ok: false,
        statusCode: statusCode,
        code: -1,
        message: httpFallbackMsg(statusCode, '响应格式异常，请稍后重试'),
        raw: null
      };
    }
    const parsed: Record<string, Object> = parsedRaw as Record<string, Object>;
    const codeNum: number = typeof parsed['code'] === 'number' ? (parsed['code'] as number) : 0;
    let msg: string = String(parsed['message'] ?? parsed['msg'] ?? '');
    const ok: boolean = statusCode >= 200 && statusCode < 300 && codeNum === 0;
    if (!ok && statusCode >= 400 && (msg.trim() === '' || msg.trim() === '0')) {
      msg = httpFallbackMsg(statusCode, '服务响应异常，请稍后重试');
    }
    return {
      ok: ok,
      statusCode: statusCode,
      code: codeNum,
      message: msg,
      raw: parsed
    };
  } catch (_parseErr) {
    return {
      ok: false,
      statusCode: statusCode,
      code: -1,
      message: httpFallbackMsg(statusCode, '响应解析失败，请稍后重试'),
      raw: null
    };
  }
}

/** 将 rcp 网络层抛出的异常归一化为可读文案（避免向用户展示 `[object Object]` 或底层 `SyntaxError`） */
export function formatHttpCatchError(err: Object): string {
  let raw: string = '';
  if (err instanceof Error) {
    raw = err.message !== '' ? err.message : err.name;
  } else if (typeof err === 'object' && err !== null) {
    const rec: Record<string, Object> = err as Record<string, Object>;
    const msgVal: Object | undefined = rec['message'];
    const codeVal: Object | undefined = rec['code'];
    if (typeof msgVal === 'string' && msgVal.trim() !== '') {
      raw = msgVal.trim();
    } else if (typeof codeVal === 'number' || typeof codeVal === 'string') {
      raw = '网络错误（code ' + String(codeVal) + '）';
    }
  } else {
    raw = String(err);
  }
  const low: string = raw.toLowerCase();
  if (low.indexOf('syntaxerror') >= 0 || low.indexOf('unexpected text in json') >= 0) {
    return '响应解析失败，请稍后重试';
  }
  if (low.indexOf('timeout') >= 0 || low.indexOf('timed out') >= 0) {
    return '网络请求超时，请稍后重试';
  }
  if (low.indexOf('resolve host') >= 0 || low.indexOf('could not connect') >= 0 || low.indexOf('network') >= 0) {
    return '网络连接异常，请检查网络后重试';
  }
  if (raw === '' || raw === '[object Object]') {
    return '网络请求失败，请稍后重试';
  }
  return raw;
}

export class BiliHttp {
  private static session: rcp.Session | null = null;
  private static shortSession: rcp.Session | null = null;
  private static cookies: Map<string, string> = new Map<string, string>();
  private static cookiesLoaded: boolean = false;
  private static wbiMixin: string = '';
  private static wbiMixinDay: string = '';
  private static wbiFetchedAt: number = 0;
  private static wbiPending: Promise<string> | null = null;
  private static buvidBootstrapped: boolean = false;
  private static buvidPending: Promise<void> | null = null;
  private static cachedAppBuvid: string = '';

  private static ensureSession(): rcp.Session {
    if (BiliHttp.session === null) {
      BiliHttp.session = rcp.createSession({
        connectionConfiguration: {
          maxConnectionsPerHost: 12,
          maxTotalConnections: 32
        },
        requestConfiguration: {
          transfer: {
            timeout: {
              connectMs: 10000,
              transferMs: 20000
            }
          }
        }
      });
    }
    return BiliHttp.session;
  }

  private static ensureShortSession(): rcp.Session | null {
    if (BiliHttp.shortSession === null) {
      try {
        BiliHttp.shortSession = rcp.createSession({
          connectionConfiguration: {
            maxConnectionsPerHost: 2,
            maxTotalConnections: 4
          },
          requestConfiguration: {
            transfer: {
              timeout: {
                connectMs: 3000,
                transferMs: 3000
              }
            }
          }
        });
      } catch (_e) {
        return null;
      }
    }
    return BiliHttp.shortSession;
  }

  static initCookies(): void {
    if (BiliHttp.cookiesLoaded) {
      return;
    }
    if (!PrefsStore.isInitialized()) {
      return;
    }
    BiliHttp.cookies = PrefsStore.loadCookiesMap();
    BiliHttp.wbiMixin = PrefsStore.loadWbiKey();
    // 磁盘持久化 WBI 密钥仅作为弱网兜底，冷启动时不伪造当日时间戳，确保首次 WBI 请求自动经 /nav 刷新当日密钥并同步 DedeUserID
    BiliHttp.wbiMixinDay = '';
    BiliHttp.wbiFetchedAt = 0;
    BiliHttp.cookiesLoaded = true;
  }

  private static isAuthCookieKey(name: string): boolean {
    return name === 'SESSDATA' || name === 'bili_jct' || name === 'DedeUserID' || name === 'DedeUserID__ckMd5';
  }

  private static normalizeCookieVal(name: string, val: string): string {
    let clean: string = val.trim();
    if (clean.length >= 2 &&
      ((clean.startsWith('"') && clean.endsWith('"')) || (clean.startsWith("'") && clean.endsWith("'")))) {
      clean = clean.substring(1, clean.length - 1).trim();
    }
    if (name === 'SESSDATA' && clean.indexOf(',') >= 0) {
      clean = clean.replace(/,/g, '%2C');
    }
    return clean;
  }

  private static isInvalidOrDeletedCookie(name: string, val: string): boolean {
    const clean: string = BiliHttp.normalizeCookieVal(name, val);
    if (clean === '') {
      return true;
    }
    const low: string = clean.toLowerCase();
    if (low === 'deleted' || low === 'null' || low === 'undefined') {
      return true;
    }
    if (name === 'DedeUserID') {
      const n: number = Number(clean);
      if (!Number.isFinite(n) || n <= 0) {
        return true;
      }
    }
    return false;
  }

  private static isPassportAuthUrl(url: string): boolean {
    const low: string = url.toLowerCase();
    return low.startsWith('https://passport.bilibili.com/') || low.startsWith('https://passport.biligame.com/');
  }

  static hasLoginCookie(): boolean {
    BiliHttp.initCookies();
    const sess: string | undefined = BiliHttp.cookies.get('SESSDATA');
    return sess !== undefined && !BiliHttp.isInvalidOrDeletedCookie('SESSDATA', sess);
  }

  static getCookie(name: string): string {
    BiliHttp.initCookies();
    return BiliHttp.cookies.get(name) ?? '';
  }

  static csrfToken(): string {
    BiliHttp.initCookies();
    return BiliHttp.cookies.get('bili_jct') ?? '';
  }

  static cookieMid(): number {
    BiliHttp.initCookies();
    const raw: string = BiliHttp.cookies.get('DedeUserID') ?? '';
    const n: number = Number(raw);
    return Number.isFinite(n) && n > 0 ? Math.floor(n) : 0;
  }

  /** 账号身份指纹（用于隔离本地缓存与推荐去重记录，避免多账号串味） */
  static authIdentityTag(): string {
    const mid: number = BiliHttp.cookieMid();
    if (mid > 0) {
      return 'u_' + String(mid);
    }
    if (BiliHttp.hasLoginCookie()) {
      const sess: string = BiliHttp.getCookie('SESSDATA');
      return 's_' + md5Hex(sess).substring(0, 8);
    }
    return 'guest';
  }

  static buvid3(): string {
    BiliHttp.initCookies();
    return BiliHttp.cookies.get('buvid3') ?? '';
  }

  /** 生成或读取持久化的 App 端设备标识（XY + 3位校验 + 32位大写十六进制，共37字符） */
  static appBuvid(): string {
    if (BiliHttp.cachedAppBuvid !== '') {
      return BiliHttp.cachedAppBuvid;
    }
    if (PrefsStore.isInitialized()) {
      const saved: string = PrefsStore.loadAppBuvid();
      if (saved.length === 37 && saved.startsWith('XY')) {
        BiliHttp.cachedAppBuvid = saved;
        return saved;
      }
    }
    const seed: string = String(Date.now()) + '_' + String(Math.random()) + '_' + String(Math.random());
    const h: string = md5Hex(seed).toUpperCase();
    const generated: string = 'XY' + h.charAt(2) + h.charAt(12) + h.charAt(22) + h;
    BiliHttp.cachedAppBuvid = generated;
    if (PrefsStore.isInitialized()) {
      PrefsStore.saveAppBuvid(generated);
    }
    return generated;
  }

  /** 按 B 站 App 网关规则计算登录态 x-bili-aurora-eid（mid ASCII 异或密钥后无填充 Base64） */
  static auroraEid(mid: number): string {
    if (!Number.isFinite(mid) || mid <= 0) {
      return '';
    }
    const midStr: string = String(Math.floor(mid));
    const key: string = 'ad1va46a7lza';
    const bytes: number[] = [];
    for (let i = 0; i < midStr.length; i++) {
      bytes.push((midStr.charCodeAt(i) ^ key.charCodeAt(i % key.length)) & 0xFF);
    }
    const alpha: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    let out: string = '';
    for (let i = 0; i < bytes.length; i += 3) {
      const b0: number = bytes[i];
      const hasB1: boolean = i + 1 < bytes.length;
      const hasB2: boolean = i + 2 < bytes.length;
      const b1: number = hasB1 ? bytes[i + 1] : 0;
      const b2: number = hasB2 ? bytes[i + 2] : 0;
      const trip: number = (b0 << 16) | (b1 << 8) | b2;
      out += alpha.charAt((trip >> 18) & 0x3F);
      out += alpha.charAt((trip >> 12) & 0x3F);
      if (hasB1) {
        out += alpha.charAt((trip >> 6) & 0x3F);
      }
      if (hasB2) {
        out += alpha.charAt(trip & 0x3F);
      }
    }
    return out;
  }

  static cookieHeader(): string {
    BiliHttp.initCookies();
    const parts: string[] = [];
    BiliHttp.cookies.forEach((v: string, k: string) => {
      if (v !== '') {
        const outV: string = k === 'SESSDATA' ? v.replace(/,/g, '%2C') : v;
        parts.push(k + '=' + outV);
      }
    });
    return parts.join('; ');
  }

  static cookieEntries(): HttpCookieEntry[] {
    BiliHttp.initCookies();
    const out: HttpCookieEntry[] = [];
    BiliHttp.cookies.forEach((v: string, k: string) => {
      if (k !== '' && !BiliHttp.isInvalidOrDeletedCookie(k, v)) {
        const outV: string = k === 'SESSDATA' ? v.replace(/,/g, '%2C') : v;
        out.push({ name: k, value: outV });
      }
    });
    return out;
  }

  static setCookiePair(name: string, value: string): void {
    BiliHttp.initCookies();
    const k: string = name.trim();
    const v: string = BiliHttp.normalizeCookieVal(k, value);
    if (k === '' || BiliHttp.isInvalidOrDeletedCookie(k, v)) {
      return;
    }
    if (BiliHttp.cookies.get(k) === v) {
      return;
    }
    BiliHttp.cookies.set(k, v);
    if (k === 'SESSDATA') {
      PrefsStore.markExplicitLogout(false);
    }
    PrefsStore.saveCookiesMap(BiliHttp.cookies);
  }

  static setCookiePairs(pairs: Record<string, string>, overwriteExisting: boolean = true): boolean {
    BiliHttp.initCookies();
    const keys: string[] = Object.keys(pairs);
    let dirty: boolean = false;
    let updatedSess: boolean = false;
    for (let i = 0; i < keys.length; i++) {
      const k: string = keys[i].trim();
      const v: string = BiliHttp.normalizeCookieVal(k, pairs[keys[i]]);
      if (k === '' || BiliHttp.isInvalidOrDeletedCookie(k, v)) {
        continue;
      }
      const prev: string | undefined = BiliHttp.cookies.get(k);
      if (!overwriteExisting && prev !== undefined && !BiliHttp.isInvalidOrDeletedCookie(k, prev)) {
        continue;
      }
      if (prev !== v) {
        BiliHttp.cookies.set(k, v);
        dirty = true;
        if (k === 'SESSDATA') {
          updatedSess = true;
        }
      }
    }
    if (updatedSess) {
      PrefsStore.markExplicitLogout(false);
    }
    if (dirty) {
      PrefsStore.saveCookiesMap(BiliHttp.cookies);
    }
    return dirty;
  }

  static hasValidSessionInRawString(raw: string): boolean {
    const parts: string[] = raw.split(';');
    for (let i = 0; i < parts.length; i++) {
      const p: string = parts[i].trim();
      const eq: number = p.indexOf('=');
      if (eq > 0) {
        const k: string = p.substring(0, eq).trim();
        const v: string = p.substring(eq + 1).trim();
        if (k === 'SESSDATA' && !BiliHttp.isInvalidOrDeletedCookie(k, v)) {
          return true;
        }
      }
    }
    return false;
  }

  static importRawCookieString(raw: string): boolean {
    BiliHttp.initCookies();
    const parsed: Map<string, string> = new Map<string, string>();
    const parts: string[] = raw.split(';');
    let foundSess: boolean = false;
    for (let i = 0; i < parts.length; i++) {
      const p: string = parts[i].trim();
      const eq: number = p.indexOf('=');
      if (eq > 0) {
        const k: string = p.substring(0, eq).trim();
        const v: string = BiliHttp.normalizeCookieVal(k, p.substring(eq + 1));
        if (k !== '' && !BiliHttp.isInvalidOrDeletedCookie(k, v)) {
          parsed.set(k, v);
          if (k === 'SESSDATA') {
            foundSess = true;
          }
        }
      }
    }
    if (!foundSess) {
      return false;
    }
    parsed.forEach((v: string, k: string) => {
      BiliHttp.cookies.set(k, v);
    });
    PrefsStore.markExplicitLogout(false);
    PrefsStore.saveCookiesMap(BiliHttp.cookies);
    return true;
  }

  static clearAuthCookies(explicitLogout: boolean = false): void {
    BiliHttp.initCookies();
    BiliHttp.cookies.delete('SESSDATA');
    BiliHttp.cookies.delete('bili_jct');
    BiliHttp.cookies.delete('DedeUserID');
    BiliHttp.cookies.delete('DedeUserID__ckMd5');
    BiliHttp.cookies.delete('sid');
    PrefsStore.clearCachedProfile();
    PrefsStore.clearAppAccessKey();
    PrefsStore.clearFollowedMids();
    FollowedUpLabel.clearAll();
    sharedSeasonSubscribeCache.clear();
    sharedWatchProgressIndex.clearAll();
    PrefsStore.bumpWatchProgressRev();
    if (explicitLogout) {
      PrefsStore.markExplicitLogout(true);
    }
    PrefsStore.saveCookiesMap(BiliHttp.cookies);
  }

  private static tryApplyResponseCookie(name: string, rawValue: string, allowAuthWrite: boolean): boolean {
    const k: string = name.trim();
    if (k === '') {
      return false;
    }
    const v: string = BiliHttp.normalizeCookieVal(k, rawValue);
    if (BiliHttp.isInvalidOrDeletedCookie(k, v)) {
      return false;
    }
    if (BiliHttp.isAuthCookieKey(k)) {
      // 非登录/认证域（如 api/live/app 接口）严禁覆盖现有登录态 Cookie，防止风控/跨子域响应误写掉登录
      if (!allowAuthWrite) {
        return false;
      }
    }
    if (BiliHttp.cookies.get(k) === v) {
      return false;
    }
    BiliHttp.cookies.set(k, v);
    return true;
  }

  private static isExpiredSetCookieAttrs(line: string): boolean {
    const semi: number = line.indexOf(';');
    if (semi < 0) {
      return false;
    }
    const attrs: string[] = line.substring(semi + 1).split(';');
    for (let i = 0; i < attrs.length; i++) {
      const part: string = attrs[i].trim();
      const eq: number = part.indexOf('=');
      if (eq <= 0) {
        continue;
      }
      const ak: string = part.substring(0, eq).trim().toLowerCase();
      const av: string = part.substring(eq + 1).trim();
      if (ak === 'max-age') {
        const sec: number = Number(av);
        if (Number.isFinite(sec) && sec <= 0) {
          return true;
        }
      } else if (ak === 'expires') {
        if (av.indexOf('1970') >= 0) {
          return true;
        }
        const ts: number = Date.parse(av);
        if (Number.isFinite(ts) && ts <= Date.now()) {
          return true;
        }
      }
    }
    return false;
  }

  private static captureResponseCookies(res: rcp.Response, requestUrl: string): void {
    const allowAuthWrite: boolean = BiliHttp.isPassportAuthUrl(requestUrl);
    let dirty: boolean = false;
    if (res.cookies !== undefined && res.cookies.length > 0) {
      for (let i = 0; i < res.cookies.length; i++) {
        const c = res.cookies[i];
        if (c.name !== undefined && c.name !== '' && c.value !== undefined && c.value !== '') {
          if (c.maxAge !== undefined && c.maxAge <= 0) {
            continue;
          }
          if (c.expires !== undefined && c.expires !== '') {
            if (c.expires.indexOf('1970') >= 0) {
              continue;
            }
            const expTs: number = Date.parse(c.expires);
            if (Number.isFinite(expTs) && expTs <= Date.now()) {
              continue;
            }
          }
          dirty = BiliHttp.tryApplyResponseCookie(c.name, c.value, allowAuthWrite) || dirty;
        }
      }
    }
    if (res.headers !== undefined) {
      const hdrKeys: string[] = Object.keys(res.headers);
      for (let hk = 0; hk < hdrKeys.length; hk++) {
        if (hdrKeys[hk].toLowerCase() !== 'set-cookie') {
          continue;
        }
        const sc: Object | undefined = res.headers[hdrKeys[hk]];
        if (typeof sc === 'string') {
          const lines: string[] = BiliHttp.splitSetCookieHeader(sc);
          for (let i = 0; i < lines.length; i++) {
            dirty = BiliHttp.parseSetCookieLine(lines[i], allowAuthWrite) || dirty;
          }
        } else if (Array.isArray(sc)) {
          const arr: string[] = sc as string[];
          for (let i = 0; i < arr.length; i++) {
            if (typeof arr[i] === 'string') {
              const lines: string[] = BiliHttp.splitSetCookieHeader(arr[i]);
              for (let j = 0; j < lines.length; j++) {
                dirty = BiliHttp.parseSetCookieLine(lines[j], allowAuthWrite) || dirty;
              }
            }
          }
        }
      }
    }
    if (dirty) {
      PrefsStore.saveCookiesMap(BiliHttp.cookies);
    }
  }

  /** 兼容多条 Set-Cookie 按换行或逗号拼接（避开 Expires=Wed, 21 Oct ... 中的日期逗号） */
  private static splitSetCookieHeader(raw: string): string[] {
    const out: string[] = [];
    const byLine: string[] = raw.split(/\r?\n/);
    for (let i = 0; i < byLine.length; i++) {
      const line: string = byLine[i].trim();
      if (line === '') {
        continue;
      }
      const parts: string[] = line.split(/,\s*(?=[A-Za-z0-9_.-]+=)/);
      for (let j = 0; j < parts.length; j++) {
        const p: string = parts[j].trim();
        if (p !== '') {
          out.push(p);
        }
      }
    }
    return out;
  }

  private static parseSetCookieLine(line: string, allowAuthWrite: boolean): boolean {
    if (line.trim() === '' || BiliHttp.isExpiredSetCookieAttrs(line)) {
      return false;
    }
    const semi: number = line.indexOf(';');
    const pair: string = semi > 0 ? line.substring(0, semi) : line;
    const eq: number = pair.indexOf('=');
    if (eq <= 0) {
      return false;
    }
    const k: string = pair.substring(0, eq).trim();
    const v: string = pair.substring(eq + 1).trim();
    return BiliHttp.tryApplyResponseCookie(k, v, allowAuthWrite);
  }

  private static decodeResponseText(res: rcp.Response): string {
    const raw: string | null = res.toString();
    if (raw !== null && raw !== '') {
      return raw;
    }
    if (res.body !== undefined && res.body.byteLength > 0) {
      try {
        const dec: util.TextDecoder = util.TextDecoder.create('utf-8');
        return dec.decodeToString(new Uint8Array(res.body));
      } catch (_e) {
      }
    }
    return '';
  }

  static async ensureBuvid(): Promise<void> {
    BiliHttp.initCookies();
    if (BiliHttp.buvidBootstrapped && BiliHttp.cookies.has('buvid3') && BiliHttp.cookies.has('buvid4')) {
      if (!BiliHttp.cookies.has('b_nut')) {
        BiliHttp.cookies.set('b_nut', String(Math.floor(Date.now() / 1000)));
        PrefsStore.saveCookiesMap(BiliHttp.cookies);
      }
      return;
    }
    if (BiliHttp.cookies.has('buvid3') && BiliHttp.cookies.has('buvid4')) {
      BiliHttp.buvidBootstrapped = true;
      if (!BiliHttp.cookies.has('b_nut')) {
        BiliHttp.cookies.set('b_nut', String(Math.floor(Date.now() / 1000)));
        PrefsStore.saveCookiesMap(BiliHttp.cookies);
      }
      return;
    }
    if (BiliHttp.buvidPending !== null) {
      return BiliHttp.buvidPending;
    }
    BiliHttp.buvidPending = (async (): Promise<void> => {
      try {
        const res: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/x/frontend/finger/spi', {});
        if (res.ok && res.raw !== null) {
          const data = res.raw['data'] as Record<string, Object> | undefined;
          if (data !== undefined) {
            const b3: string = String(data['b_3'] ?? '');
            const b4: string = String(data['b_4'] ?? '');
            if (b3 !== '') {
              BiliHttp.cookies.set('buvid3', b3);
            }
            if (b4 !== '') {
              BiliHttp.cookies.set('buvid4', b4);
            }
            if (!BiliHttp.cookies.has('b_nut')) {
              BiliHttp.cookies.set('b_nut', String(Math.floor(Date.now() / 1000)));
            }
            if (BiliHttp.cookies.has('buvid3')) {
              BiliHttp.buvidBootstrapped = true;
              PrefsStore.saveCookiesMap(BiliHttp.cookies);
            }
          }
        }
      } catch (_e) {
      } finally {
        BiliHttp.buvidPending = null;
      }
    })();
    return BiliHttp.buvidPending;
  }

  static buildQuery(params: Record<string, string>): string {
    const keys: string[] = Object.keys(params);
    if (keys.length === 0) {
      return '';
    }
    const parts: string[] = [];
    for (let i = 0; i < keys.length; i++) {
      const k: string = keys[i];
      parts.push(encodeURIComponent(k) + '=' + encodeURIComponent(params[k]));
    }
    return parts.join('&');
  }

  private static extractStem(url: string): string {
    const slash: number = url.lastIndexOf('/');
    const file: string = slash >= 0 ? url.substring(slash + 1) : url;
    const dot: number = file.lastIndexOf('.');
    return dot > 0 ? file.substring(0, dot) : file;
  }

  private static computeMixinKey(orig: string): string {
    let out: string = '';
    for (let i = 0; i < WBI_MIXIN_TAB.length; i++) {
      const idx: number = WBI_MIXIN_TAB[i];
      if (idx < orig.length) {
        out += orig.charAt(idx);
      }
    }
    return out;
  }

  static async getWbiMixinKey(forceRefresh: boolean = false): Promise<string> {
    BiliHttp.initCookies();
    const today: string = new Date().toDateString();
    const freshInMem: boolean = BiliHttp.wbiMixin !== '' &&
      BiliHttp.wbiMixinDay === today &&
      (Date.now() - BiliHttp.wbiFetchedAt) < 6 * 60 * 60 * 1000;
    if (!forceRefresh && freshInMem) {
      return BiliHttp.wbiMixin;
    }
    if (BiliHttp.wbiPending !== null) {
      // 并发风控（-352/-412）触发的强制刷新合并到同一在途 /nav 请求，避免多路 playurl 同时打爆密钥刷新接口
      return BiliHttp.wbiPending;
    }
    BiliHttp.wbiPending = (async (): Promise<string> => {
      try {
        const res: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/x/web-interface/nav', {});
        if (res.raw !== null) {
          const data = res.raw['data'] as Record<string, Object> | undefined;
          if (data !== undefined) {
            if (data['isLogin'] === true) {
              const navMid: number = Number(data['mid'] ?? 0);
              if (Number.isFinite(navMid) && navMid > 0 && BiliHttp.cookieMid() !== Math.floor(navMid)) {
                BiliHttp.setCookiePair('DedeUserID', String(Math.floor(navMid)));
              }
            }
            const wbi = data['wbi_img'] as Record<string, Object> | undefined;
            if (wbi !== undefined) {
              const imgUrl: string = String(wbi['img_url'] ?? '');
              const subUrl: string = String(wbi['sub_url'] ?? '');
              if (imgUrl !== '' && subUrl !== '') {
                const orig: string = BiliHttp.extractStem(imgUrl) + BiliHttp.extractStem(subUrl);
                const mixin: string = BiliHttp.computeMixinKey(orig);
                if (mixin.length === 32) {
                  BiliHttp.wbiMixin = mixin;
                  BiliHttp.wbiMixinDay = new Date().toDateString();
                  BiliHttp.wbiFetchedAt = Date.now();
                  PrefsStore.saveWbiKey(mixin);
                  return mixin;
                }
              }
            }
          }
        }
      } catch (_e) {
      } finally {
        BiliHttp.wbiPending = null;
      }
      return BiliHttp.wbiMixin;
    })();
    return BiliHttp.wbiPending;
  }

  static async signWbiParams(rawParams: Record<string, string>): Promise<Record<string, string>> {
    const mixin: string = await BiliHttp.getWbiMixinKey(false);
    const out: Record<string, string> = {};
    const rawKeys: string[] = Object.keys(rawParams);
    for (let i = 0; i < rawKeys.length; i++) {
      out[rawKeys[i]] = rawParams[rawKeys[i]];
    }
    out['wts'] = String(Math.floor(Date.now() / 1000));
    if (mixin === '') {
      return out;
    }
    const keys: string[] = Object.keys(out).sort();
    const sortedOut: Record<string, string> = {};
    const parts: string[] = [];
    for (let i = 0; i < keys.length; i++) {
      const k: string = keys[i];
      const cleaned: string = out[k].replace(/[!'()*]/g, '');
      sortedOut[k] = cleaned;
      parts.push(encodeURIComponent(k) + '=' + encodeURIComponent(cleaned));
    }
    sortedOut['w_rid'] = md5Hex(parts.join('&') + mixin);
    return sortedOut;
  }

  private static guestCookieHeader(): string {
    BiliHttp.initCookies();
    const parts: string[] = [];
    const b3: string | undefined = BiliHttp.cookies.get('buvid3');
    const b4: string | undefined = BiliHttp.cookies.get('buvid4');
    if (b3 !== undefined && b3 !== '') {
      parts.push('buvid3=' + b3);
    }
    if (b4 !== undefined && b4 !== '') {
      parts.push('buvid4=' + b4);
    }
    return parts.join('; ');
  }

  private static buildHeaders(
    extra?: Record<string, string>,
    guestMode: boolean = false,
    noCookie: boolean = false
  ): rcp.RequestHeaders {
    const stripCookie: boolean = noCookie || (extra !== undefined && extra['__no_cookie__'] === '1');
    const headers: rcp.RequestHeaders = stripCookie
      ? {
          'user-agent': BILI_WEB_UA,
          'accept': 'application/json, text/plain, */*',
          'accept-language': 'zh-CN,zh;q=0.9'
        }
      : {
          'user-agent': BILI_WEB_UA,
          'referer': BILI_REFERER,
          'accept': 'application/json, text/plain, */*',
          'accept-language': 'zh-CN,zh;q=0.9'
        };
    if (!stripCookie) {
      const ck: string = guestMode ? BiliHttp.guestCookieHeader() : BiliHttp.cookieHeader();
      if (ck !== '') {
        headers['cookie'] = ck;
      }
    }
    if (extra !== undefined) {
      const keys: string[] = Object.keys(extra);
      for (let i = 0; i < keys.length; i++) {
        if (keys[i] !== '__guest__' && keys[i] !== '__no_cookie__') {
          headers[keys[i].toLowerCase()] = extra[keys[i]];
        }
      }
    }
    return headers;
  }

  private static fullUrl(urlOrPath: string, params?: Record<string, string>): string {
    const base: string = urlOrPath.startsWith('http://') || urlOrPath.startsWith('https://')
      ? urlOrPath
      : BILI_API_BASE + urlOrPath;
    if (params === undefined) {
      return base;
    }
    const q: string = BiliHttp.buildQuery(params);
    if (q === '') {
      return base;
    }
    return base.indexOf('?') >= 0 ? (base + '&' + q) : (base + '?' + q);
  }

  /** 将 JSON 中超出 JS 安全整数范围（>=16位）的纯数字字面量转为字符串，避免动态 ID / 评论 rpid 精度丢失 */
  private static quoteUnsafeJsonInts(raw: string): string {
    const len: number = raw.length;
    let out: string = '';
    let i: number = 0;
    let inStr: boolean = false;
    let escaped: boolean = false;
    let segStart: number = 0;
    while (i < len) {
      const ch: number = raw.charCodeAt(i);
      if (inStr) {
        if (escaped) {
          escaped = false;
        } else if (ch === 92) { // '\\'
          escaped = true;
        } else if (ch === 34) { // '"'
          inStr = false;
        }
        i += 1;
        continue;
      }
      if (ch === 34) {
        inStr = true;
        i += 1;
        continue;
      }
      if (ch >= 48 && ch <= 57) {
        let j: number = i + 1;
        while (j < len) {
          const c2: number = raw.charCodeAt(j);
          if (c2 >= 48 && c2 <= 57) {
            j += 1;
          } else {
            break;
          }
        }
        const nextCh: number = j < len ? raw.charCodeAt(j) : 0;
        const prevCh: number = i > 0 ? raw.charCodeAt(i - 1) : 0;
        const isFloatOrExp: boolean = nextCh === 46 || nextCh === 101 || nextCh === 69; // . e E
        const isNeg: boolean = prevCh === 45; // -
        if (!isFloatOrExp && !isNeg && (j - i) >= 16) {
          out += raw.substring(segStart, i) + '"' + raw.substring(i, j) + '"';
          segStart = j;
        }
        i = j;
        continue;
      }
      i += 1;
    }
    if (segStart === 0) {
      return raw;
    }
    return out + raw.substring(segStart);
  }

  private static finalizeJsonResponse(
    methodTag: string,
    url: string,
    res: rcp.Response,
    preserveBigInt: boolean = false
  ): HttpJsonResult {
    const txt: string = BiliHttp.decodeResponseText(res);
    const safeTxt: string = (preserveBigInt && txt !== '') ? BiliHttp.quoteUnsafeJsonInts(txt) : txt;
    const out: HttpJsonResult = parseHttpJsonBody(safeTxt, res.statusCode);
    if (out.raw === null) {
      const tag: string = txt === '' ? 'empty' : 'non_json';
      DiagLog.record('NET', methodTag + ' ' + DiagLog.cleanUrl(url) + ' http=' + String(res.statusCode) + ' ' + tag);
    } else if (!out.ok) {
      DiagLog.record('NET', methodTag + ' ' + DiagLog.cleanUrl(url) + ' http=' + String(res.statusCode) +
        ' code=' + String(out.code) + ' ' + out.message);
    }
    return out;
  }

  private static handleJsonCatch(methodTag: string, url: string, err: Object): HttpJsonResult {
    const msg: string = formatHttpCatchError(err);
    DiagLog.record('NET', methodTag + ' ' + DiagLog.cleanUrl(url) + ' err=' + msg);
    return { ok: false, statusCode: 0, code: -1, message: msg, raw: null };
  }

  static async getJson(
    urlOrPath: string,
    params?: Record<string, string>,
    extraHeaders?: Record<string, string>,
    preserveBigInt: boolean = false
  ): Promise<HttpJsonResult> {
    BiliHttp.initCookies();
    const guestMode: boolean = extraHeaders !== undefined && extraHeaders['__guest__'] === '1';
    const noCookie: boolean = extraHeaders !== undefined && extraHeaders['__no_cookie__'] === '1';
    const url: string = BiliHttp.fullUrl(urlOrPath, params);
    try {
      const req: rcp.Request = new rcp.Request(url, 'GET', BiliHttp.buildHeaders(extraHeaders, guestMode, noCookie));
      const res: rcp.Response = await BiliHttp.ensureSession().fetch(req);
      if (!guestMode && !noCookie) {
        BiliHttp.captureResponseCookies(res, url);
      }
      return BiliHttp.finalizeJsonResponse('GET', url, res, preserveBigInt);
    } catch (e) {
      return BiliHttp.handleJsonCatch('GET', url, e as Object);
    }
  }

  static async getWbiJson(
    urlOrPath: string,
    params: Record<string, string>,
    extraHeaders?: Record<string, string>
  ): Promise<HttpJsonResult> {
    await BiliHttp.ensureBuvid();
    const signed: Record<string, string> = await BiliHttp.signWbiParams(params);
    const res: HttpJsonResult = await BiliHttp.getJson(urlOrPath, signed, extraHeaders);
    if (!res.ok && (isWbiRefreshableError(res.code, res.statusCode) || res.statusCode === 412)) {
      await BiliHttp.getWbiMixinKey(true);
      const retrySigned: Record<string, string> = await BiliHttp.signWbiParams(params);
      return BiliHttp.getJson(urlOrPath, retrySigned, extraHeaders);
    }
    return res;
  }

  static async postFormJson(
    urlOrPath: string,
    formParams: Record<string, string>,
    queryParams?: Record<string, string>,
    extraHeaders?: Record<string, string>
  ): Promise<HttpJsonResult> {
    BiliHttp.initCookies();
    const noCookie: boolean = extraHeaders !== undefined && extraHeaders['__no_cookie__'] === '1';
    const url: string = BiliHttp.fullUrl(urlOrPath, queryParams);
    const body: string = BiliHttp.buildQuery(formParams);
    const merged: Record<string, string> = {
      'content-type': 'application/x-www-form-urlencoded; charset=utf-8'
    };
    if (extraHeaders !== undefined) {
      const ks: string[] = Object.keys(extraHeaders);
      for (let i = 0; i < ks.length; i++) {
        merged[ks[i]] = extraHeaders[ks[i]];
      }
    }
    try {
      const req: rcp.Request = new rcp.Request(url, 'POST', BiliHttp.buildHeaders(merged, false, noCookie), body);
      const res: rcp.Response = await BiliHttp.ensureSession().fetch(req);
      if (!noCookie) {
        BiliHttp.captureResponseCookies(res, url);
      }
      return BiliHttp.finalizeJsonResponse('POST(form)', url, res);
    } catch (e) {
      return BiliHttp.handleJsonCatch('POST(form)', url, e as Object);
    }
  }

  static async postJson(
    urlOrPath: string,
    jsonBody: Object,
    queryParams?: Record<string, string>,
    extraHeaders?: Record<string, string>
  ): Promise<HttpJsonResult> {
    BiliHttp.initCookies();
    const url: string = BiliHttp.fullUrl(urlOrPath, queryParams);
    const body: string = JSON.stringify(jsonBody);
    const merged: Record<string, string> = {
      'content-type': 'application/json; charset=utf-8'
    };
    if (extraHeaders !== undefined) {
      const ks: string[] = Object.keys(extraHeaders);
      for (let i = 0; i < ks.length; i++) {
        merged[ks[i]] = extraHeaders[ks[i]];
      }
    }
    try {
      const req: rcp.Request = new rcp.Request(url, 'POST', BiliHttp.buildHeaders(merged), body);
      const res: rcp.Response = await BiliHttp.ensureSession().fetch(req);
      BiliHttp.captureResponseCookies(res, url);
      return BiliHttp.finalizeJsonResponse('POST(json)', url, res);
    } catch (e) {
      return BiliHttp.handleJsonCatch('POST(json)', url, e as Object);
    }
  }

  /** 发送原始 JSON POST 并返回 HTTP 状态码与原始响应体（供 SponsorBlock 等非 B 站标准协议复用） */
  static async postRawJson(
    urlOrPath: string,
    jsonBody: Object,
    extraHeaders?: Record<string, string>
  ): Promise<HttpBytesResult> {
    BiliHttp.initCookies();
    const noCookie: boolean = extraHeaders !== undefined && extraHeaders['__no_cookie__'] === '1';
    const guestMode: boolean = extraHeaders !== undefined && extraHeaders['__guest__'] === '1';
    const url: string = BiliHttp.fullUrl(urlOrPath);
    const body: string = typeof jsonBody === 'string' ? (jsonBody as string) : JSON.stringify(jsonBody);
    const merged: Record<string, string> = {
      'content-type': 'application/json; charset=utf-8',
      'accept': 'application/json, text/plain, */*'
    };
    if (extraHeaders !== undefined) {
      const ks: string[] = Object.keys(extraHeaders);
      for (let i = 0; i < ks.length; i++) {
        merged[ks[i]] = extraHeaders[ks[i]];
      }
    }
    try {
      const req: rcp.Request = new rcp.Request(url, 'POST', BiliHttp.buildHeaders(merged, guestMode, noCookie), body);
      const res: rcp.Response = await BiliHttp.ensureSession().fetch(req);
      const outHeaders: Record<string, string> = {};
      if (res.headers !== undefined) {
        const keys: string[] = Object.keys(res.headers);
        for (let i = 0; i < keys.length; i++) {
          const k: string = keys[i];
          const val: Object | undefined = res.headers[k];
          if (typeof val === 'string') {
            outHeaders[k.toLowerCase()] = val;
          } else if (Array.isArray(val) && val.length > 0) {
            outHeaders[k.toLowerCase()] = String(val[0]);
          }
        }
      }
      const isOk: boolean = res.statusCode >= 200 && res.statusCode < 300;
      return {
        ok: isOk,
        statusCode: res.statusCode,
        data: res.body !== undefined ? res.body : null,
        headers: outHeaders
      };
    } catch (_e) {
      return { ok: false, statusCode: 0, data: null, headers: {} };
    }
  }

  /** 发送原始二进制 POST（不注入 Web Cookie/UA/Referer，供 B 站 gRPC 通道复用） */
  static async postRawBytes(
    urlOrPath: string,
    body: ArrayBuffer,
    rawHeaders: Record<string, string>
  ): Promise<HttpBytesResult> {
    const url: string = BiliHttp.fullUrl(urlOrPath);
    const reqHeaders: rcp.RequestHeaders = {};
    const hKeys: string[] = Object.keys(rawHeaders);
    for (let i = 0; i < hKeys.length; i++) {
      const k: string = hKeys[i];
      reqHeaders[k.toLowerCase()] = rawHeaders[k];
    }
    try {
      const req: rcp.Request = new rcp.Request(url, 'POST', reqHeaders, body);
      const res: rcp.Response = await BiliHttp.ensureSession().fetch(req);
      const outHeaders: Record<string, string> = {};
      if (res.headers !== undefined) {
        const keys: string[] = Object.keys(res.headers);
        for (let i = 0; i < keys.length; i++) {
          const k: string = keys[i];
          const val: Object | undefined = res.headers[k];
          if (typeof val === 'string') {
            outHeaders[k.toLowerCase()] = val;
          } else if (Array.isArray(val) && val.length > 0) {
            outHeaders[k.toLowerCase()] = String(val[0]);
          }
        }
      }
      const isOk: boolean = res.statusCode >= 200 && res.statusCode < 300;
      return {
        ok: isOk,
        statusCode: res.statusCode,
        data: res.body !== undefined ? res.body : null,
        headers: outHeaders
      };
    } catch (e) {
      DiagLog.record('NET', 'POST(bin) ' + DiagLog.cleanUrl(url) + ' err=' + formatHttpCatchError(e as Object));
      return { ok: false, statusCode: 0, data: null, headers: {} };
    }
  }

  /**
   * 离线缓存/另存专用大文件多节点并发流式分片下载引擎（委托 MediaDownloadEngine）：
   * - 彻底剥离 B 站 Cookie，仅携带合规 Referer / User-Agent / identity 头访问 CDN；
   * - 256KB 首探测快启 + Wi-Fi 6 路 640KB / 蜂窝 3 路 512KB 多 CDN 并发滑动窗口拉取（规避 UPOS >750KB 单请求限速墙）；
   * - 实测速率动态淘汰限速节点、异步顺序落盘不阻塞主线程、支持毫秒级即时取消与无 Range 镜像流式兜底。
   */
  static async downloadMediaToFd(
    urls: string[],
    fd: number,
    expectedSizeBytes: number = 0,
    onProgress?: (written: number, total: number) => void,
    shouldCancel?: () => boolean,
    onRegisterCancel?: (cancelFn: (() => void) | null) => void,
    allowOutOfOrderWrite: boolean = false,
    maxWorkersOverride?: number
  ): Promise<StreamDownloadResult> {
    return await MediaDownloadEngine.downloadMediaToFd({
      urls: urls,
      fd: fd,
      expectedSizeBytes: expectedSizeBytes,
      userAgent: BILI_WEB_UA,
      referer: BILI_REFERER,
      formatError: formatHttpCatchError,
      onProgress: onProgress,
      shouldCancel: shouldCancel,
      onRegisterCancel: onRegisterCancel,
      allowOutOfOrderWrite: allowOutOfOrderWrite,
      maxWorkersOverride: maxWorkersOverride
    });
  }

  /** 拉取二进制数据（弹幕 seg.so / DASH .m4s 分片） */
  static async getBytes(
    urlOrPath: string,
    extraHeaders?: Record<string, string>,
    method: string = 'GET'
  ): Promise<HttpBytesResult> {
    BiliHttp.initCookies();
    const guestMode: boolean = extraHeaders !== undefined && extraHeaders['__guest__'] === '1';
    const url: string = BiliHttp.fullUrl(urlOrPath);
    const merged: Record<string, string> = {
      'accept': '*/*'
    };
    if (extraHeaders !== undefined) {
      const eks: string[] = Object.keys(extraHeaders);
      for (let i = 0; i < eks.length; i++) {
        if (eks[i] !== '__guest__') {
          merged[eks[i]] = extraHeaders[eks[i]];
        }
      }
    }
    try {
      const req: rcp.Request = new rcp.Request(url, method, BiliHttp.buildHeaders(merged, guestMode));
      const res: rcp.Response = await BiliHttp.ensureSession().fetch(req);
      const outHeaders: Record<string, string> = {};
      if (res.headers !== undefined) {
        const keys: string[] = Object.keys(res.headers);
        for (let i = 0; i < keys.length; i++) {
          const k: string = keys[i];
          const val: Object | undefined = res.headers[k];
          if (typeof val === 'string') {
            outHeaders[k.toLowerCase()] = val;
          } else if (Array.isArray(val) && val.length > 0) {
            outHeaders[k.toLowerCase()] = String(val[0]);
          }
        }
      }
      const isOk: boolean = res.statusCode >= 200 && res.statusCode < 300 && (method === 'HEAD' || res.body !== undefined);
      return {
        ok: isOk,
        statusCode: res.statusCode,
        data: res.body !== undefined ? res.body : null,
        headers: outHeaders
      };
    } catch (_e) {
      return { ok: false, statusCode: 0, data: null, headers: {} };
    }
  }

  /** 轻量短超时二进制拉取（3000ms，用于灰区评论头像后台采样，失败静默返回 null） */
  static async getBytesShort(url: string): Promise<ArrayBuffer | null> {
    const clean: string = url.trim();
    if (clean === '') {
      return null;
    }
    try {
      const sess: rcp.Session | null = BiliHttp.ensureShortSession();
      if (sess === null) {
        return null;
      }
      const req: rcp.Request = new rcp.Request(clean, 'GET', {
        'user-agent': BILI_WEB_UA,
        'referer': BILI_REFERER,
        'accept': 'image/webp,image/png,image/jpeg,image/*;q=0.8'
      });
      const res: rcp.Response = await sess.fetch(req);
      if (res.statusCode >= 200 && res.statusCode < 300 && res.body !== undefined && res.body.byteLength > 0) {
        return res.body;
      }
      return null;
    } catch (_e) {
      return null;
    }
  }

  /** 拉取纯文本 / HTML 页面（专栏 CV 正文解析等） */
  static async getText(url: string, extraHeaders?: Record<string, string>): Promise<string> {
    BiliHttp.initCookies();
    try {
      const req: rcp.Request = new rcp.Request(url, 'GET', BiliHttp.buildHeaders(extraHeaders));
      const res: rcp.Response = await BiliHttp.ensureSession().fetch(req);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return res.toString() ?? '';
      }
      return '';
    } catch (_e) {
      return '';
    }
  }

  /** 以 multipart/form-data 上传单个二进制文件（用于动态图片 BFS 上传） */
  static async postMultipartBytes(
    urlOrPath: string,
    fileField: string,
    fileName: string,
    mimeType: string,
    fileBytes: Uint8Array,
    formFields: Record<string, string>,
    extraHeaders?: Record<string, string>
  ): Promise<HttpJsonResult> {
    BiliHttp.initCookies();
    const url: string = BiliHttp.fullUrl(urlOrPath);
    const boundary: string = '----BalaBalaBoundary' + String(Date.now());
    const enc: util.TextEncoder = new util.TextEncoder();
    const chunks: Uint8Array[] = [];
    const keys: string[] = Object.keys(formFields);
    for (let i = 0; i < keys.length; i++) {
      const k: string = keys[i];
      const part: string = '--' + boundary + '\r\nContent-Disposition: form-data; name="' + k + '"\r\n\r\n' + formFields[k] + '\r\n';
      chunks.push(enc.encodeInto(part));
    }
    const fileHead: string = '--' + boundary + '\r\nContent-Disposition: form-data; name="' + fileField +
      '"; filename="' + fileName + '"\r\nContent-Type: ' + mimeType + '\r\n\r\n';
    chunks.push(enc.encodeInto(fileHead));
    chunks.push(fileBytes);
    chunks.push(enc.encodeInto('\r\n--' + boundary + '--\r\n'));

    let totalLen: number = 0;
    for (let i = 0; i < chunks.length; i++) {
      totalLen += chunks[i].byteLength;
    }
    const mergedBuf: ArrayBuffer = new ArrayBuffer(totalLen);
    const mergedView: Uint8Array = new Uint8Array(mergedBuf);
    let offset: number = 0;
    for (let i = 0; i < chunks.length; i++) {
      mergedView.set(chunks[i], offset);
      offset += chunks[i].byteLength;
    }

    const hdrs: Record<string, string> = {
      'content-type': 'multipart/form-data; boundary=' + boundary
    };
    if (extraHeaders !== undefined) {
      const eks: string[] = Object.keys(extraHeaders);
      for (let i = 0; i < eks.length; i++) {
        hdrs[eks[i]] = extraHeaders[eks[i]];
      }
    }
    try {
      const req: rcp.Request = new rcp.Request(url, 'POST', BiliHttp.buildHeaders(hdrs), mergedBuf);
      const res: rcp.Response = await BiliHttp.ensureSession().fetch(req);
      BiliHttp.captureResponseCookies(res, url);
      return BiliHttp.finalizeJsonResponse('POST(mp)', url, res);
    } catch (e) {
      return BiliHttp.handleJsonCatch('POST(mp)', url, e as Object);
    }
  }

  /** 解析短链重定向（如 https://b23.tv/xxxxx -> 真实 bilibili.com 链接，最多追踪 5 跳，兼容大小写 Location 与 200 HTML 中转） */
  static async resolveRedirectUrl(shortUrl: string): Promise<string> {
    let curUrl: string = shortUrl.trim();
    if (curUrl === '') {
      return '';
    }
    if (curUrl.startsWith('//')) {
      curUrl = 'https:' + curUrl;
    }
    let noRedirectSession: rcp.Session | null = null;
    try {
      noRedirectSession = rcp.createSession({
        requestConfiguration: {
          transfer: {
            autoRedirect: false,
            timeout: {
              connectMs: 8000,
              transferMs: 10000
            }
          }
        }
      });
      let resolved: string = '';
      for (let hop = 0; hop < 5; hop++) {
        const req: rcp.Request = new rcp.Request(curUrl, 'GET', {
          'user-agent': BILI_WEB_UA,
          'accept': 'text/html,*/*'
        });
        const res: rcp.Response = await noRedirectSession.fetch(req);
        let nextLoc: string = '';
        if (res.headers !== undefined) {
          let loc: Object | undefined = res.headers['location'] ?? res.headers['Location'];
          if (loc === undefined) {
            const hKeys: string[] = Object.keys(res.headers);
            for (let hi = 0; hi < hKeys.length; hi++) {
              if (hKeys[hi].toLowerCase() === 'location') {
                loc = res.headers[hKeys[hi]];
                break;
              }
            }
          }
          if (typeof loc === 'string' && loc.trim() !== '') {
            nextLoc = loc.trim();
          } else if (Array.isArray(loc) && loc.length > 0) {
            nextLoc = String(loc[0]).trim();
          }
        }
        if (nextLoc === '' && res.statusCode >= 200 && res.statusCode < 300) {
          const htmlBody: string = res.toString() ?? '';
          if (htmlBody !== '') {
            nextLoc = extractRedirectUrlFromHtml(htmlBody, curUrl);
          }
        }
        if (nextLoc === '') {
          break;
        }
        if (nextLoc.startsWith('//')) {
          nextLoc = 'https:' + nextLoc;
        } else if (nextLoc.startsWith('/')) {
          const originMatch: RegExpMatchArray | null = curUrl.match(/^(https?:\/\/[^/?#]+)/i);
          if (originMatch !== null && originMatch.length > 1) {
            nextLoc = originMatch[1] + nextLoc;
          }
        }
        resolved = nextLoc;
        if (!isShortLinkHostUrl(nextLoc)) {
          break;
        }
        curUrl = nextLoc;
      }
      return resolved;
    } catch (_e) {
      return '';
    } finally {
      if (noRedirectSession !== null) {
        try {
          noRedirectSession.close();
        } catch (_e) {
        }
      }
    }
  }
}
