/**
 * 局域网投屏代理（LanStreamProxy）安全策略纯逻辑模块（#25 H1）：
 * - 零 HarmonyOS SDK 依赖，可直接由 Node v24 原生单元测试全量执行验证；
 * - 彻底阻断以下攻击面：
 *   1. 剥离全部账号 Cookie 与认证头，确保投屏代理永不向任何上游泄露 SESSDATA / bili_jct / DedeUserID；
 *   2. 禁止 query 参数 `?u=` 传递任意上游地址，改为服务端不透明会话令牌 + 子资源注册表；
 *   3. 严格校验上游 URL 与每一跳重定向 Location，拦截非 http(s)、userinfo 混淆、回环/内网/链路本地/元数据地址及数字混淆 IP；
 *   4. 使用不可猜测的随机令牌路由，移除回退到最新流的行为。
 */

export const CAST_MAX_REDIRECTS: number = 5;
export const CAST_MAX_HLS_SUB_URLS: number = 512;
export const CAST_TOKEN_BYTES: number = 12;

const CAST_TOKEN_RE: RegExp = /^[a-f0-9]{16,64}$/;
const CAST_SUB_KEY_RE: RegExp = /^k[1-9]\d{0,8}$/;
const HEX_CHARS: string = '0123456789abcdef';

export interface CastHlsRoute {
  token: string;
  subKey: string;
}

export function bytesToHexToken(bytes: Uint8Array, expectedBytes: number = CAST_TOKEN_BYTES): string {
  if (bytes === null || bytes === undefined || bytes.length < expectedBytes || expectedBytes <= 0) {
    return '';
  }
  let out: string = '';
  for (let i = 0; i < expectedBytes; i++) {
    const v: number = bytes[i] & 0xff;
    out += HEX_CHARS.charAt((v >>> 4) & 0x0f);
    out += HEX_CHARS.charAt(v & 0x0f);
  }
  return out;
}

export function isValidCastToken(token: string): boolean {
  return CAST_TOKEN_RE.test(token);
}

/** 仅接受 `/cast_hls_<token>/<subKey>` 形式，拒绝旧版数字 ID 或 `?u=` 透传路径 */
export function parseCastHlsRoute(path: string): CastHlsRoute | null {
  if (!path.startsWith('/cast_hls_')) {
    return null;
  }
  const rest: string = path.substring(10);
  const slash: number = rest.indexOf('/');
  if (slash <= 0) {
    return null;
  }
  const token: string = rest.substring(0, slash);
  const subKey: string = rest.substring(slash + 1);
  if (!isValidCastToken(token) || !CAST_SUB_KEY_RE.test(subKey)) {
    return null;
  }
  return { token: token, subKey: subKey };
}

/** 仅接受 `/cast_<token>` 或 `/cast_<token>.<ext>` 形式，严禁猜测短整数 ID */
export function parseCastMediaRoute(path: string): string {
  if (!path.startsWith('/cast_') || path.startsWith('/cast_hls_')) {
    return '';
  }
  const rest: string = path.substring(6);
  if (rest.indexOf('/') >= 0) {
    return '';
  }
  const dot: number = rest.lastIndexOf('.');
  const token: string = dot > 0 ? rest.substring(0, dot) : rest;
  return isValidCastToken(token) ? token : '';
}

function isPrivateOrReservedIpv4Octets(a: number, b: number): boolean {
  if (a === 0 || a === 10 || a === 127) {
    return true;
  }
  if (a === 100 && b >= 64 && b <= 127) {
    return true;
  }
  if (a === 169 && b === 254) {
    return true;
  }
  if (a === 172 && b >= 16 && b <= 31) {
    return true;
  }
  if (a === 192 && b === 168) {
    return true;
  }
  if (a >= 224) {
    return true;
  }
  return false;
}

function isDisallowedIpv4Literal(host: string): boolean {
  // 拦截纯十进制 / 十六进制整数 IP 混淆（如 http://2130706433 或 http://0x7f000001）
  if (/^\d+$/.test(host) || /^0x[0-9a-f]+$/i.test(host)) {
    return true;
  }
  const parts: string[] = host.split('.');
  if (parts.length === 4) {
    let allNumericOrHex: boolean = true;
    const nums: number[] = [];
    for (let i = 0; i < 4; i++) {
      const p: string = parts[i];
      if (/^\d+$/.test(p)) {
        // 拒绝前导 0 八进制混淆（如 0177.0.0.1）
        if (p.length > 1 && p.startsWith('0')) {
          return true;
        }
        const n: number = Number(p);
        if (!Number.isFinite(n) || n < 0 || n > 255) {
          return true;
        }
        nums.push(n);
      } else if (/^0x[0-9a-f]+$/i.test(p)) {
        return true;
      } else {
        allNumericOrHex = false;
        break;
      }
    }
    if (allNumericOrHex && nums.length === 4) {
      return isPrivateOrReservedIpv4Octets(nums[0], nums[1]);
    }
  }
  return false;
}

function isDisallowedIpv6Host(inner: string): boolean {
  const low: string = inner.toLowerCase();
  if (low === '' || low === '::' || low === '::1') {
    return true;
  }
  // 拒绝 IPv4-mapped（如 ::ffff:127.0.0.1）、链路本地 fe80-febf、ULA fc00-fdff 与多播 ff00+
  if (low.indexOf('::ffff:') >= 0) {
    return true;
  }
  if (low.startsWith('fe8') || low.startsWith('fe9') || low.startsWith('fea') || low.startsWith('feb')) {
    return true;
  }
  if (low.startsWith('fc') || low.startsWith('fd') || low.startsWith('ff')) {
    return true;
  }
  // 拒绝全零变体 0:0:...:0 / 0:0:...:1
  if (/^0+(:0+)*(:0*1)?$/.test(low)) {
    return true;
  }
  return false;
}

function extractUrlHostStrict(rawUrl: string): string {
  const schemeMatch: RegExpExecArray | null = /^https?:\/\/([^\/?#]+)/i.exec(rawUrl);
  if (schemeMatch === null) {
    return '';
  }
  const authority: string = schemeMatch[1];
  // 严禁 userinfo (`user:pass@host`) 避免 URL 解析器歧义绕过
  if (authority === '' || authority.indexOf('@') >= 0 || authority.indexOf('\\') >= 0) {
    return '';
  }
  if (authority.startsWith('[')) {
    const endBracket: number = authority.indexOf(']');
    if (endBracket <= 1) {
      return '';
    }
    const after: string = authority.substring(endBracket + 1);
    if (after !== '' && !/^:\d{1,5}$/.test(after)) {
      return '';
    }
    return authority.substring(0, endBracket + 1).toLowerCase();
  }
  const colon: number = authority.indexOf(':');
  if (colon >= 0) {
    const portStr: string = authority.substring(colon + 1);
    if (!/^\d{1,5}$/.test(portStr)) {
      return '';
    }
    const portNum: number = Number(portStr);
    if (!Number.isFinite(portNum) || portNum <= 0 || portNum > 65535) {
      return '';
    }
    return authority.substring(0, colon).toLowerCase();
  }
  return authority.toLowerCase();
}

/**
 * 校验上游媒体 URL 是否为安全的公网 http(s) 地址：
 * - 拒绝控制字符、反斜杠、userinfo `@`、非 http/https 协议；
 * - 拒绝 localhost / .local / .internal、回环/私网/CGNAT/链路本地/云元数据/多播与混淆 IP。
 */
export function isSafePublicMediaUrl(rawUrl: string): boolean {
  if (rawUrl === '') {
    return false;
  }
  const clean: string = rawUrl.trim();
  if (clean === '' || clean !== rawUrl) {
    return false;
  }
  if (/[\x00-\x1f\x7f\s]/.test(clean)) {
    return false;
  }
  const host: string = extractUrlHostStrict(clean);
  if (host === '') {
    return false;
  }
  if (host.startsWith('[') && host.endsWith(']')) {
    return !isDisallowedIpv6Host(host.substring(1, host.length - 1));
  }
  if (host === 'localhost' || host.endsWith('.localhost') || host.endsWith('.local') || host.endsWith('.internal')) {
    return false;
  }
  if (host.endsWith('.')) {
    const trimmedDot: string = host.substring(0, host.length - 1);
    if (trimmedDot === '' || trimmedDot === 'localhost' || trimmedDot.endsWith('.local') || trimmedDot.endsWith('.internal')) {
      return false;
    }
    if (isDisallowedIpv4Literal(trimmedDot)) {
      return false;
    }
  }
  if (isDisallowedIpv4Literal(host)) {
    return false;
  }
  // 合法主机名至少包含基本字符
  return /^[a-z0-9.-]+$/.test(host);
}

export function resolveRelativeMediaUrl(baseUrl: string, ref: string): string {
  const clean: string = ref.trim();
  if (clean === '') {
    return '';
  }
  if (/^https?:\/\//i.test(clean)) {
    return clean;
  }
  // 拒绝 file: / ftp: / javascript: / data: 等非 http(s) 显式协议，防止被误当作相对路径拼接
  if (/^[a-z][a-z0-9+.-]*:/i.test(clean)) {
    return '';
  }
  const originMatch: RegExpExecArray | null = /^(https?:\/\/[^\/?#]+)/i.exec(baseUrl);
  const origin: string = originMatch !== null ? originMatch[1] : '';
  if (origin === '') {
    return '';
  }
  if (clean.startsWith('//')) {
    const scheme: string = baseUrl.toLowerCase().startsWith('http://') ? 'http:' : 'https:';
    return scheme + clean;
  }
  if (clean.startsWith('/')) {
    return origin + clean;
  }
  const noQuery: string = baseUrl.split('?')[0].split('#')[0];
  const lastSlash: number = noQuery.lastIndexOf('/');
  const baseDir: string = lastSlash >= origin.length ? noQuery.substring(0, lastSlash + 1) : (origin + '/');
  return baseDir + clean;
}

export function isRedirectStatusCode(code: number): boolean {
  return code === 301 || code === 302 || code === 303 || code === 307 || code === 308;
}

/** 手动处理重定向时解析并校验每一跳 Location，不安全或非法则返回空串拦截 */
export function resolveSafeRedirectUrl(currentUrl: string, location: string): string {
  const cleanLoc: string = location.trim();
  if (cleanLoc === '') {
    return '';
  }
  const resolved: string = resolveRelativeMediaUrl(currentUrl, cleanLoc);
  return isSafePublicMediaUrl(resolved) ? resolved : '';
}

/**
 * 构造投屏代理上游请求头：
 * - 强制剥离 Cookie / Authorization 等凭据头，杜绝任何登录态经投屏代理外泄；
 * - 仅保留 CDN 防盗链所需的 Referer / User-Agent / Accept 与可选 Origin / Range。
 */
export function buildCastUpstreamHeaders(
  referer: string,
  defaultReferer: string,
  origin: string,
  userAgent: string,
  rangeHdr: string
): Record<string, string> {
  const h: Record<string, string> = {
    'referer': referer !== '' ? referer : defaultReferer,
    'user-agent': userAgent,
    'accept': '*/*'
  };
  if (origin !== '') {
    h['origin'] = origin;
  }
  if (rangeHdr !== '') {
    h['range'] = rangeHdr;
  }
  return h;
}
