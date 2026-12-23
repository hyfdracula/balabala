/**
 * 局域网多设备设置同步纯协议与安全裁决引擎（零平台依赖，供真机传输与单元测试共用）：
 * - 统一规范配对链接（balabala-sync://v1）、6 位数字配对码、局域网地址白名单（防 SSRF）；
 * - 内置 5 分钟会话自动过期、5 次错误自动锁定防暴力枚举，以及不含敏感信息与配对码的 UDP 自动发现信标协议；
 * - 所有配置内容复用 PrefsStore 的 balabala_backup_v1 备份包（绝不含账号 Cookie 与 WebDAV 密码）。
 */

export const LAN_SYNC_PROTOCOL_VERSION: number = 1;
export const LAN_SYNC_URI_SCHEME: string = 'balabala-sync://v1';
export const LAN_SYNC_DISCOVERY_PORT: number = 45678;
export const LAN_SYNC_UDP_MAGIC: string = 'BALABALA_SYNC_V1';
export const LAN_SYNC_SESSION_TTL_MS: number = 5 * 60 * 1000;
export const LAN_SYNC_MAX_FAILED_ATTEMPTS: number = 5;
export const LAN_SYNC_PEER_STALE_MS: number = 15 * 1000;
export const LAN_SYNC_MAX_PAYLOAD_BYTES: number = 5 * 1024 * 1024;

export interface LanSyncSessionMeta {
  sessionId: string;
  deviceName: string;
  ip: string;
  port: number;
  code: string;
  hasEncryptedSecrets: boolean;
  settingCount: number;
  createdAt: number;
  expiresAt: number;
}

export interface LanSyncPeer {
  sessionId: string;
  deviceName: string;
  ip: string;
  port: number;
  hasEncryptedSecrets: boolean;
  settingCount: number;
  expiresAt: number;
  lastSeenAt: number;
}

export interface ParsedLanSyncTarget {
  ok: boolean;
  host: string;
  port: number;
  code: string;
  deviceName: string;
  hasEncryptedSecrets: boolean;
  errorMsg: string;
}

export interface LanSyncHttpRequest {
  valid: boolean;
  method: string;
  path: string;
  query: string;
  codeHeader: string;
}

export interface LanSyncSessionGuardState {
  code: string;
  expiresAt: number;
  failedAttempts: number;
  pullCount: number;
  locked: boolean;
}

export interface LanSyncServerDecision {
  statusCode: number;
  statusText: string;
  body: string;
  contentType: string;
  accepted: boolean;
  lockedOut: boolean;
  expired: boolean;
  failedAttempts: number;
}

export interface LanSyncUdpParseResult {
  valid: boolean;
  type: 'discover' | 'announce' | 'unknown';
  peer: LanSyncPeer | null;
}

function parseIpv4Octets(raw: string): number[] | null {
  const clean: string = raw.trim();
  if (clean === '' || clean.indexOf(':') >= 0) {
    return null;
  }
  const parts: string[] = clean.split('.');
  if (parts.length !== 4) {
    return null;
  }
  const out: number[] = [];
  for (let i = 0; i < 4; i++) {
    const seg: string = parts[i];
    if (!/^\d{1,3}$/.test(seg)) {
      return null;
    }
    if (seg.length > 1 && seg.startsWith('0')) {
      return null;
    }
    const n: number = Number(seg);
    if (!Number.isFinite(n) || n < 0 || n > 255) {
      return null;
    }
    out.push(n);
  }
  return out;
}

/**
 * 严格校验局域网同步允许连接的 IPv4 地址（仅放行私网 LAN / 链路本地 / 组网 / 本机环回，拦截公网 IP 防 SSRF）：
 * - 192.168.0.0/16、10.0.0.0/8、172.16.0.0/12
 * - 169.254.0.0/16（Wi-Fi Direct / 链路本地）
 * - 100.64.0.0/10（虚拟局域网 / 共享子网）
 * - 127.0.0.1（本机环回自检）
 */
export function isValidLanSyncIpv4(raw: string): boolean {
  const oct: number[] | null = parseIpv4Octets(raw);
  if (oct === null) {
    return false;
  }
  const a: number = oct[0];
  const b: number = oct[1];
  const c: number = oct[2];
  const d: number = oct[3];
  if (a === 0 || a >= 224) {
    return false;
  }
  if (a === 127) {
    return b === 0 && c === 0 && d === 1;
  }
  if (a === 192 && b === 168) {
    return true;
  }
  if (a === 10) {
    return true;
  }
  if (a === 172 && b >= 16 && b <= 31) {
    return true;
  }
  if (a === 169 && b === 254) {
    return true;
  }
  if (a === 100 && b >= 64 && b <= 127) {
    return true;
  }
  return false;
}

export function isValidLanSyncPort(port: number): boolean {
  return Number.isFinite(port) && Math.floor(port) === port && port >= 1 && port <= 65535;
}

/** 计算 /24 局域网定向广播地址（如 192.168.1.42 -> 192.168.1.255），绕过部分路由器丢弃 255.255.255.255 的限制 */
export function computeSubnetBroadcastIpv4(ip: string): string {
  const oct: number[] | null = parseIpv4Octets(ip);
  if (oct === null || oct[0] === 127 || !isValidLanSyncIpv4(ip)) {
    return '';
  }
  return String(oct[0]) + '.' + String(oct[1]) + '.' + String(oct[2]) + '.255';
}

export function normalizeLanSyncCode(raw: string): string {
  const digitsOnly: string = raw.replace(/[\s\-_]/g, '');
  if (!/^\d{6}$/.test(digitsOnly)) {
    return '';
  }
  return digitsOnly;
}

export function formatLanSyncCodeDisplay(rawCode: string): string {
  const norm: string = normalizeLanSyncCode(rawCode);
  if (norm === '') {
    return rawCode.trim();
  }
  return norm.substring(0, 3) + ' ' + norm.substring(3, 6);
}

/** 从密码学随机字节生成 6 位数字配对码（纯函数，便于单元测试复现与无偏性核验） */
export function generateSixDigitCodeFromRandomBytes(bytes: Uint8Array): string {
  if (bytes.length < 4) {
    return '000000';
  }
  const n: number = (((bytes[0] & 0xff) << 24) >>> 0) +
    ((bytes[1] & 0xff) << 16) +
    ((bytes[2] & 0xff) << 8) +
    (bytes[3] & 0xff);
  const codeNum: number = n % 1000000;
  let s: string = String(codeNum);
  while (s.length < 6) {
    s = '0' + s;
  }
  return s;
}

export function generateSessionIdFromRandomBytes(bytes: Uint8Array): string {
  const hexChars: string = '0123456789abcdef';
  let out: string = 'ls_';
  const len: number = Math.min(bytes.length, 12);
  for (let i = 0; i < len; i++) {
    const v: number = bytes[i] & 0xff;
    out += hexChars.charAt((v >>> 4) & 0x0f);
    out += hexChars.charAt(v & 0x0f);
  }
  return out;
}

/** 清理设备名称中的控制字符与代理对（严格零 Emoji），确保二维码、UDP 信标与 UI 展示安全 */
export function sanitizeLanDeviceName(raw: string): string {
  let out: string = '';
  for (let i = 0; i < raw.length; i++) {
    const ch: number = raw.charCodeAt(i);
    if (ch < 0x20 || ch === 0x7f || (ch >= 0x2600 && ch <= 0x27bf) || (ch >= 0xd800 && ch <= 0xdfff)) {
      continue;
    }
    out += raw.charAt(i);
    if (out.length >= 32) {
      break;
    }
  }
  const clean: string = out.trim();
  return clean !== '' ? clean : 'BalaBala 设备';
}

export function buildLanSyncUri(
  host: string,
  port: number,
  code: string,
  deviceName: string,
  hasEncryptedSecrets: boolean
): string {
  const cleanHost: string = host.trim();
  const cleanCode: string = normalizeLanSyncCode(code);
  if (!isValidLanSyncIpv4(cleanHost) || !isValidLanSyncPort(port) || cleanCode === '') {
    return '';
  }
  const safeName: string = sanitizeLanDeviceName(deviceName);
  return LAN_SYNC_URI_SCHEME +
    '?h=' + encodeURIComponent(cleanHost) +
    '&p=' + String(port) +
    '&c=' + cleanCode +
    '&n=' + encodeURIComponent(safeName) +
    '&e=' + (hasEncryptedSecrets ? '1' : '0');
}

function extractQueryValue(query: string, targetKey: string): string {
  if (query === '') {
    return '';
  }
  const pairs: string[] = query.split('&');
  for (let i = 0; i < pairs.length; i++) {
    const seg: string = pairs[i];
    const eq: number = seg.indexOf('=');
    const key: string = eq >= 0 ? seg.substring(0, eq).trim() : seg.trim();
    if (key === targetKey) {
      const val: string = eq >= 0 ? seg.substring(eq + 1) : '';
      try {
        return decodeURIComponent(val);
      } catch (_de) {
        return val;
      }
    }
  }
  return '';
}

function invalidTarget(msg: string): ParsedLanSyncTarget {
  return {
    ok: false,
    host: '',
    port: 0,
    code: '',
    deviceName: '',
    hasEncryptedSecrets: false,
    errorMsg: msg
  };
}

/**
 * 解析扫码内容或用户手动输入的同步地址与配对码：
 * 支持：
 * 1) balabala-sync://v1?h=192.168.1.10&p=51234&c=482916&n=...&e=0
 * 2) http://192.168.1.10:51234 或 http://192.168.1.10:51234/sync/pull?code=482916
 * 3) 192.168.1.10:51234（兼容中文全角冒号 192.168.1.10：51234）
 */
export function parseLanSyncInput(rawAddressOrUri: string, rawCodeInput: string = ''): ParsedLanSyncTarget {
  const cleanRaw: string = rawAddressOrUri.trim();
  const explicitCode: string = rawCodeInput.trim();
  if (cleanRaw === '') {
    return invalidTarget('请输入发送端局域网地址（如 192.168.1.10:51234）或扫描二维码');
  }

  // 1. 识别 balabala-sync://v1?... 二维码与分享口令链接
  const uriMatch: RegExpExecArray | null = /balabala-sync:\/\/v\d+\?[^\s]+/i.exec(cleanRaw);
  if (uriMatch !== null) {
    const fullUri: string = uriMatch[0];
    const qIdx: number = fullUri.indexOf('?');
    const query: string = qIdx >= 0 ? fullUri.substring(qIdx + 1) : '';
    const host: string = extractQueryValue(query, 'h').trim();
    const portNum: number = Number(extractQueryValue(query, 'p').trim());
    const uriCode: string = normalizeLanSyncCode(extractQueryValue(query, 'c'));
    const devName: string = sanitizeLanDeviceName(extractQueryValue(query, 'n'));
    const encFlag: boolean = extractQueryValue(query, 'e') === '1';
    if (!isValidLanSyncIpv4(host)) {
      return invalidTarget('同步链接中的地址不是有效的局域网 IPv4 地址');
    }
    if (!isValidLanSyncPort(portNum)) {
      return invalidTarget('同步链接中的端口号无效');
    }
    const finalCode: string = explicitCode !== '' ? normalizeLanSyncCode(explicitCode) : uriCode;
    if (finalCode === '') {
      return invalidTarget('请输入 6 位数字配对码');
    }
    return {
      ok: true,
      host: host,
      port: portNum,
      code: finalCode,
      deviceName: devName,
      hasEncryptedSecrets: encFlag,
      errorMsg: ''
    };
  }

  // 2. 识别 http(s)://ip:port[/...] 或 ip:port（兼容中文全角冒号）
  let normalized: string = cleanRaw.replace(/：/g, ':');
  let embeddedCode: string = '';
  if (/^https?:\/\//i.test(normalized)) {
    const qPos: number = normalized.indexOf('?');
    if (qPos >= 0) {
      embeddedCode = normalizeLanSyncCode(extractQueryValue(normalized.substring(qPos + 1), 'code'));
      normalized = normalized.substring(0, qPos);
    }
    normalized = normalized.replace(/^https?:\/\//i, '');
    const slashPos: number = normalized.indexOf('/');
    if (slashPos >= 0) {
      normalized = normalized.substring(0, slashPos);
    }
  } else {
    const slashPos: number = normalized.indexOf('/');
    if (slashPos >= 0) {
      normalized = normalized.substring(0, slashPos);
    }
  }

  const colonIdx: number = normalized.lastIndexOf(':');
  if (colonIdx <= 0) {
    return invalidTarget('地址格式应为「IP:端口」，例如 192.168.1.10:51234');
  }
  const host: string = normalized.substring(0, colonIdx).trim();
  const portStr: string = normalized.substring(colonIdx + 1).trim();
  if (!/^\d{1,5}$/.test(portStr)) {
    return invalidTarget('端口号必须是 1~65535 之间的数字');
  }
  const portNum: number = Number(portStr);
  if (!isValidLanSyncIpv4(host)) {
    return invalidTarget('仅支持局域网 IPv4 地址（如 192.168.x.x / 10.x.x.x / 172.16.x.x）');
  }
  if (!isValidLanSyncPort(portNum)) {
    return invalidTarget('端口号必须是 1~65535 之间的数字');
  }

  const finalCode: string = explicitCode !== '' ? normalizeLanSyncCode(explicitCode) : embeddedCode;
  if (finalCode === '') {
    return invalidTarget('请输入发送端显示的 6 位数字配对码');
  }

  return {
    ok: true,
    host: host,
    port: portNum,
    code: finalCode,
    deviceName: '',
    hasEncryptedSecrets: false,
    errorMsg: ''
  };
}

export function parseLanSyncHttpHead(rawHead: string): LanSyncHttpRequest {
  const lines: string[] = rawHead.split(/\r?\n/);
  if (lines.length === 0) {
    return { valid: false, method: '', path: '', query: '', codeHeader: '' };
  }
  const firstParts: string[] = lines[0].trim().split(/\s+/);
  if (firstParts.length < 2) {
    return { valid: false, method: '', path: '', query: '', codeHeader: '' };
  }
  const method: string = firstParts[0].toUpperCase();
  let rawTarget: string = firstParts[1];
  if (/^https?:\/\//i.test(rawTarget)) {
    rawTarget = rawTarget.replace(/^https?:\/\/[^\/]+/i, '');
    if (rawTarget === '') {
      rawTarget = '/';
    }
  }
  let path: string = rawTarget;
  let query: string = '';
  const qIdx: number = rawTarget.indexOf('?');
  if (qIdx >= 0) {
    path = rawTarget.substring(0, qIdx);
    query = rawTarget.substring(qIdx + 1);
  }
  let codeHeader: string = '';
  for (let i = 1; i < lines.length; i++) {
    const col: number = lines[i].indexOf(':');
    if (col > 0 && lines[i].substring(0, col).trim().toLowerCase() === 'x-sync-code') {
      codeHeader = lines[i].substring(col + 1).trim();
    }
  }
  return {
    valid: true,
    method: method,
    path: path,
    query: query,
    codeHeader: codeHeader
  };
}

function constantTimeEquals(a: string, b: string): boolean {
  if (a.length !== b.length || a.length === 0) {
    return false;
  }
  let diff: number = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

/**
 * 纯函数路由与安全策略裁决（发送端本地 HTTP 服务端）：
 * - GET /sync/info：仅返回设备名、设置项数与剩余有效期等公开元信息，绝不返回配置正文或配对码；
 * - GET /sync/pull：校验有效期 + 防爆破锁定 + 6 位配对码后返回 balabala_backup_v1 JSON。
 */
export function evaluateLanSyncHttpRequest(
  req: LanSyncHttpRequest,
  state: LanSyncSessionGuardState,
  meta: LanSyncSessionMeta,
  payloadJson: string,
  nowMs: number
): LanSyncServerDecision {
  const jsonCt: string = 'application/json; charset=utf-8';
  if (!req.valid) {
    return {
      statusCode: 400,
      statusText: 'Bad Request',
      body: JSON.stringify({ ok: false, code: 'bad_request', message: '无效请求' }),
      contentType: jsonCt,
      accepted: false,
      lockedOut: state.locked,
      expired: false,
      failedAttempts: state.failedAttempts
    };
  }
  if (req.method !== 'GET' && req.method !== 'HEAD') {
    return {
      statusCode: 405,
      statusText: 'Method Not Allowed',
      body: JSON.stringify({ ok: false, code: 'method_not_allowed', message: '仅支持 GET 请求' }),
      contentType: jsonCt,
      accepted: false,
      lockedOut: state.locked,
      expired: false,
      failedAttempts: state.failedAttempts
    };
  }
  if (nowMs >= state.expiresAt) {
    return {
      statusCode: 410,
      statusText: 'Gone',
      body: JSON.stringify({ ok: false, code: 'expired', message: '本次局域网分享已过期，请在发送端重新开启' }),
      contentType: jsonCt,
      accepted: false,
      lockedOut: state.locked,
      expired: true,
      failedAttempts: state.failedAttempts
    };
  }

  if (req.path === '/sync/info') {
    const remainSec: number = Math.max(0, Math.ceil((state.expiresAt - nowMs) / 1000));
    const infoBody: string = req.method === 'HEAD' ? '' : JSON.stringify({
      ok: true,
      app: 'BalaBala',
      protocolVersion: LAN_SYNC_PROTOCOL_VERSION,
      sessionId: meta.sessionId,
      deviceName: meta.deviceName,
      hasEncryptedSecrets: meta.hasEncryptedSecrets,
      settingCount: meta.settingCount,
      expiresInSec: remainSec
    });
    return {
      statusCode: 200,
      statusText: 'OK',
      body: infoBody,
      contentType: jsonCt,
      accepted: false,
      lockedOut: state.locked,
      expired: false,
      failedAttempts: state.failedAttempts
    };
  }

  if (req.path === '/sync/pull') {
    if (state.locked || state.failedAttempts >= LAN_SYNC_MAX_FAILED_ATTEMPTS) {
      state.locked = true;
      return {
        statusCode: 429,
        statusText: 'Too Many Requests',
        body: JSON.stringify({
          ok: false,
          code: 'locked',
          message: '配对码连续输错次数过多，本次分享已锁定，请在发送端点击刷新配对码'
        }),
        contentType: jsonCt,
        accepted: false,
        lockedOut: true,
        expired: false,
        failedAttempts: state.failedAttempts
      };
    }

    const providedRaw: string = req.codeHeader !== ''
      ? req.codeHeader
      : extractQueryValue(req.query, 'code');
    const provided: string = normalizeLanSyncCode(providedRaw);
    const expected: string = normalizeLanSyncCode(state.code);

    if (provided === '' || expected === '' || !constantTimeEquals(provided, expected)) {
      state.failedAttempts += 1;
      const remain: number = Math.max(0, LAN_SYNC_MAX_FAILED_ATTEMPTS - state.failedAttempts);
      if (state.failedAttempts >= LAN_SYNC_MAX_FAILED_ATTEMPTS) {
        state.locked = true;
        return {
          statusCode: 429,
          statusText: 'Too Many Requests',
          body: JSON.stringify({
            ok: false,
            code: 'locked',
            message: '配对码错误次数已达上限，本次分享已锁定，请在发送端刷新配对码'
          }),
          contentType: jsonCt,
          accepted: false,
          lockedOut: true,
          expired: false,
          failedAttempts: state.failedAttempts
        };
      }
      return {
        statusCode: 403,
        statusText: 'Forbidden',
        body: JSON.stringify({
          ok: false,
          code: 'bad_code',
          message: '配对码不正确，还可尝试 ' + String(remain) + ' 次'
        }),
        contentType: jsonCt,
        accepted: false,
        lockedOut: false,
        expired: false,
        failedAttempts: state.failedAttempts
      };
    }

    state.failedAttempts = 0;
    state.pullCount += 1;
    return {
      statusCode: 200,
      statusText: 'OK',
      body: req.method === 'HEAD' ? '' : payloadJson,
      contentType: jsonCt,
      accepted: true,
      lockedOut: false,
      expired: false,
      failedAttempts: 0
    };
  }

  return {
    statusCode: 404,
    statusText: 'Not Found',
    body: JSON.stringify({ ok: false, code: 'not_found', message: '未找到同步接口' }),
    contentType: jsonCt,
    accepted: false,
    lockedOut: state.locked,
    expired: false,
    failedAttempts: state.failedAttempts
  };
}

export function encodeLanDiscoverProbe(): string {
  return JSON.stringify({
    magic: LAN_SYNC_UDP_MAGIC,
    v: LAN_SYNC_PROTOCOL_VERSION,
    type: 'discover'
  });
}

/**
 * 构造同局域网 UDP 设备发现广播包：
 * 严禁包含 6 位配对码或设置正文，仅公开设备名与连接端点。
 */
export function encodeLanAnnounceBeacon(meta: LanSyncSessionMeta): string {
  return JSON.stringify({
    magic: LAN_SYNC_UDP_MAGIC,
    v: LAN_SYNC_PROTOCOL_VERSION,
    type: 'announce',
    sessionId: meta.sessionId,
    deviceName: sanitizeLanDeviceName(meta.deviceName),
    ip: meta.ip,
    port: meta.port,
    hasEncryptedSecrets: meta.hasEncryptedSecrets,
    settingCount: meta.settingCount,
    expiresAt: meta.expiresAt
  });
}

export function parseLanUdpMessage(raw: string, senderIp: string, nowMs: number): LanSyncUdpParseResult {
  const clean: string = raw.trim();
  if (clean === '' || clean.length > 2048) {
    return { valid: false, type: 'unknown', peer: null };
  }
  try {
    const parsedUnknown: Object = JSON.parse(clean) as Object;
    if (parsedUnknown === null || typeof parsedUnknown !== 'object' || Array.isArray(parsedUnknown)) {
      return { valid: false, type: 'unknown', peer: null };
    }
    const obj = parsedUnknown as Record<string, Object>;
    if (obj['magic'] !== LAN_SYNC_UDP_MAGIC) {
      return { valid: false, type: 'unknown', peer: null };
    }
    const msgType: string = typeof obj['type'] === 'string' ? (obj['type'] as string) : '';
    if (msgType === 'discover') {
      return { valid: true, type: 'discover', peer: null };
    }
    if (msgType !== 'announce') {
      return { valid: false, type: 'unknown', peer: null };
    }
    const sessionId: string = typeof obj['sessionId'] === 'string' ? (obj['sessionId'] as string).trim() : '';
    const declaredIp: string = typeof obj['ip'] === 'string' ? (obj['ip'] as string).trim() : '';
    const resolvedIp: string = isValidLanSyncIpv4(declaredIp) ? declaredIp : senderIp.trim();
    const portNum: number = typeof obj['port'] === 'number' ? Math.floor(obj['port'] as number) : 0;
    const expiresAt: number = typeof obj['expiresAt'] === 'number' ? Math.floor(obj['expiresAt'] as number) : 0;
    if (sessionId === '' || !isValidLanSyncIpv4(resolvedIp) || !isValidLanSyncPort(portNum)) {
      return { valid: false, type: 'unknown', peer: null };
    }
    if (expiresAt > 0 && expiresAt <= nowMs) {
      return { valid: false, type: 'unknown', peer: null };
    }
    const deviceName: string = typeof obj['deviceName'] === 'string'
      ? sanitizeLanDeviceName(obj['deviceName'] as string)
      : 'BalaBala 设备';
    const hasEncryptedSecrets: boolean = obj['hasEncryptedSecrets'] === true;
    const settingCount: number = typeof obj['settingCount'] === 'number' && Number.isFinite(obj['settingCount'] as number)
      ? Math.max(0, Math.floor(obj['settingCount'] as number))
      : 0;
    return {
      valid: true,
      type: 'announce',
      peer: {
        sessionId: sessionId,
        deviceName: deviceName,
        ip: resolvedIp,
        port: portNum,
        hasEncryptedSecrets: hasEncryptedSecrets,
        settingCount: settingCount,
        expiresAt: expiresAt,
        lastSeenAt: nowMs
      }
    };
  } catch (_e) {
    return { valid: false, type: 'unknown', peer: null };
  }
}

export function mergeDiscoveredLanPeers(
  existing: LanSyncPeer[],
  incoming: LanSyncPeer | null,
  localSessionId: string,
  nowMs: number
): LanSyncPeer[] {
  const byKey: Map<string, LanSyncPeer> = new Map<string, LanSyncPeer>();
  const keepIfFresh = (p: LanSyncPeer): void => {
    if (localSessionId !== '' && p.sessionId === localSessionId) {
      return;
    }
    if (p.expiresAt > 0 && p.expiresAt <= nowMs) {
      return;
    }
    if (nowMs - p.lastSeenAt > LAN_SYNC_PEER_STALE_MS) {
      return;
    }
    const key: string = p.ip + ':' + String(p.port);
    byKey.set(key, p);
  };
  for (let i = 0; i < existing.length; i++) {
    keepIfFresh(existing[i]);
  }
  if (incoming !== null) {
    keepIfFresh(incoming);
  }
  const out: LanSyncPeer[] = Array.from(byKey.values());
  out.sort((a: LanSyncPeer, b: LanSyncPeer) => b.lastSeenAt - a.lastSeenAt);
  return out;
}

export function formatLanSyncRemainingLabel(remainingMs: number): string {
  const safeSec: number = Math.max(0, Math.ceil(remainingMs / 1000));
  const m: number = Math.floor(safeSec / 60);
  const s: number = safeSec % 60;
  const mm: string = m < 10 ? ('0' + String(m)) : String(m);
  const ss: string = s < 10 ? ('0' + String(s)) : String(s);
  return mm + ':' + ss;
}

export function extractErrorMessageFromJsonBody(rawBody: string, fallback: string): string {
  const clean: string = rawBody.trim();
  if (clean === '') {
    return fallback;
  }
  try {
    const obj = JSON.parse(clean) as Record<string, Object>;
    if (obj !== null && typeof obj === 'object' && !Array.isArray(obj)) {
      const msg: Object | undefined = obj['message'];
      if (typeof msg === 'string' && (msg as string).trim() !== '') {
        return (msg as string).trim();
      }
    }
  } catch (_e) {
  }
  return fallback;
}
