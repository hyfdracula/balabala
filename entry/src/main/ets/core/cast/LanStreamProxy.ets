import { connection, socket } from '@kit.NetworkKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { BILI_REFERER, BILI_WEB_UA, BiliHttp } from '../net/BiliHttp';

interface CastMediaEntry {
  url: string;
  backupUrls: string[];
  mimeType: string;
  isHls: boolean;
  isLiveStream: boolean;
  referer: string;
  origin: string;
}

interface ParsedByteRange {
  start: number;
  end: number;
}

interface LanNetCandidate {
  ip: string;
  handle: connection.NetHandle;
}

interface BoundedChunkResult {
  headersSent: boolean;
  completed: boolean;
  totalSize: number;
  actualEnd: number;
  bytesWritten: number;
  whole200Passthrough: boolean;
}

interface NextChunkResult {
  ok: boolean;
  bytesWritten: number;
}

interface NetInspectResult {
  ip: string;
  isLan: boolean;
  isVpn: boolean;
  isCell: boolean;
}

interface HeadProbeResult {
  ok: boolean;
  totalLen: string;
  contentRange: string;
  contentType: string;
  isPartial: boolean;
}

interface ResolvedEntry {
  id: number;
  entry: CastMediaEntry | undefined;
}

const LAN_SEND_CHUNK: number = 65536;
const UPSTREAM_FIRST_WINDOW_BYTES: number = 1024 * 1024;
const UPSTREAM_WINDOW_BYTES: number = 4 * 1024 * 1024;
const DLNA_ORG_FEATURES: string = 'DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000';

function formatBizErr(e: Object): string {
  if (e === null || e === undefined) {
    return 'unknown';
  }
  const be: BusinessError = e as BusinessError;
  const code: string = be.code !== undefined ? String(be.code) : '';
  const msg: string = be.message !== undefined ? String(be.message) : '';
  if (code !== '' || msg !== '') {
    return (code !== '' ? ('code=' + code + ' ') : '') + msg;
  }
  try {
    const js: string = JSON.stringify(e);
    if (js !== undefined && js !== '{}' && js !== '') {
      return js;
    }
  } catch (_je) {
  }
  return String(e);
}

function isPrivateLanIpv4(ip: string): boolean {
  if (ip === '' || ip.indexOf(':') >= 0 || ip === '127.0.0.1' || ip === '0.0.0.0') {
    return false;
  }
  return ip.startsWith('192.168.') || ip.startsWith('10.') ||
    ip.startsWith('172.16.') || ip.startsWith('172.17.') || ip.startsWith('172.18.') ||
    ip.startsWith('172.19.') || ip.startsWith('172.2') || ip.startsWith('172.30.') ||
    ip.startsWith('172.31.');
}

function isUsableIpv4(ip: string): boolean {
  if (ip === '' || ip.indexOf(':') >= 0 || ip === '127.0.0.1' || ip === '0.0.0.0') {
    return false;
  }
  if (ip.startsWith('169.254.')) {
    return false;
  }
  return /^\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}$/.test(ip);
}

function parseHttpRangeHeader(rangeHdr: string): ParsedByteRange | null {
  const low: string = rangeHdr.trim().toLowerCase();
  if (!low.startsWith('bytes=')) {
    return null;
  }
  const body: string = low.substring(6).trim();
  if (body.indexOf(',') >= 0) {
    return null;
  }
  const dash: number = body.indexOf('-');
  if (dash <= 0) {
    return null;
  }
  const startStr: string = body.substring(0, dash).trim();
  const endStr: string = body.substring(dash + 1).trim();
  const start: number = Number(startStr);
  if (!Number.isFinite(start) || start < 0) {
    return null;
  }
  if (endStr === '') {
    return { start: Math.floor(start), end: -1 };
  }
  const end: number = Number(endStr);
  if (!Number.isFinite(end) || end < start) {
    return null;
  }
  return { start: Math.floor(start), end: Math.floor(end) };
}

function parseContentRangeBounds(cr: string): ParsedByteRange | null {
  const low: string = cr.trim().toLowerCase();
  if (!low.startsWith('bytes ')) {
    return null;
  }
  const rest: string = low.substring(6).trim();
  const slash: number = rest.indexOf('/');
  const span: string = slash > 0 ? rest.substring(0, slash).trim() : rest;
  const dash: number = span.indexOf('-');
  if (dash <= 0) {
    return null;
  }
  const start: number = Number(span.substring(0, dash).trim());
  const end: number = Number(span.substring(dash + 1).trim());
  if (!Number.isFinite(start) || !Number.isFinite(end) || start < 0 || end < start) {
    return null;
  }
  return { start: Math.floor(start), end: Math.floor(end) };
}

function parseContentRangeTotal(cr: string): number {
  const slash: number = cr.indexOf('/');
  if (slash <= 0) {
    return -1;
  }
  const tail: string = cr.substring(slash + 1).trim();
  if (tail === '' || tail === '*') {
    return -1;
  }
  const totalVal: number = Number(tail);
  return Number.isFinite(totalVal) && totalVal > 0 ? Math.floor(totalVal) : -1;
}

function resolveRelativeUrl(baseUrl: string, ref: string): string {
  const clean: string = ref.trim();
  if (clean === '') {
    return '';
  }
  if (/^https?:\/\//i.test(clean)) {
    return clean;
  }
  const originMatch: RegExpExecArray | null = /^(https?:\/\/[^\/]+)/i.exec(baseUrl);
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

function isErrorContentType(ct: string, expectedMime: string): boolean {
  const lowCt: string = ct.toLowerCase();
  if (lowCt === '') {
    return false;
  }
  const expectMedia: boolean = expectedMime.startsWith('video/') || expectedMime.startsWith('audio/');
  if (!expectMedia) {
    return false;
  }
  return lowCt.indexOf('text/html') >= 0 || lowCt.indexOf('application/json') >= 0 ||
    lowCt.indexOf('text/plain') >= 0 || lowCt.indexOf('application/xml') >= 0;
}

/** 归一化上游 Content-Type，防止部分 CDN 返回 application/octet-stream 触发电视/华为 Cast+ 6612003/6613001 拒播 */
function resolveSafeMediaContentType(upstreamCt: string, fallbackMime: string): string {
  const clean: string = upstreamCt.trim();
  const low: string = clean.toLowerCase();
  if (fallbackMime === 'video/mp4') {
    if (low === '' || low.indexOf('octet-stream') >= 0 || !low.startsWith('video/')) {
      return 'video/mp4';
    }
    return clean;
  }
  if (fallbackMime === 'video/x-flv') {
    if (low === '' || low.indexOf('octet-stream') >= 0) {
      return 'video/x-flv';
    }
    return clean;
  }
  return clean !== '' ? clean : fallbackMime;
}

/** 校验首包字节是否为 HTML/XML/JSON 错误响应（防止上游返回无错误 MIME 的 403 页面误当作 MP4 推给电视） */
function looksLikeTextErrorBody(buf: ArrayBuffer, expectedMime: string): boolean {
  if (expectedMime !== 'video/mp4' || buf.byteLength < 4) {
    return false;
  }
  const u8: Uint8Array = new Uint8Array(buf);
  let i: number = 0;
  while (i < u8.length && i < 16 && (u8[i] === 0x20 || u8[i] === 0x09 || u8[i] === 0x0d || u8[i] === 0x0a)) {
    i++;
  }
  if (i >= u8.length) {
    return false;
  }
  const ch: number = u8[i];
  // '<' (0x3c: HTML/XML) 或 '{' (0x7b: JSON) 不可能是合法 MP4 box 首字节（MP4 前 4 字节为大端 box size，如 0x00 0x00 0x00 0x20）
  return ch === 0x3c || ch === 0x7b;
}

function extractQueryParam(query: string, key: string): string {
  if (query === '') {
    return '';
  }
  const parts: string[] = query.split('&');
  for (let i = 0; i < parts.length; i++) {
    const eq: number = parts[i].indexOf('=');
    const k: string = eq >= 0 ? parts[i].substring(0, eq) : parts[i];
    if (k === key) {
      const rawVal: string = eq >= 0 ? parts[i].substring(eq + 1) : '';
      try {
        return decodeURIComponent(rawVal);
      } catch (_de) {
        return rawVal;
      }
    }
  }
  return '';
}

/**
 * 局域网防 403 投屏流媒体代理服务器：
 * - 优先绑定并解析真实 Wi-Fi / 以太网局域网 IPv4（严格排除 VPN / 蜂窝网络 IP）；
 * - 跨 rcp onHeaderReceive 回调合并响应头并延迟至首个正文块统一校验后输出精确 206/200 与 Content-Length / Content-Range；
 * - 对点播 MP4 采用 4MB 有界分片回源，天然提供背压且彻底规避 rcp 默认 60s transferMs 断流，并支持主/备 CDN 自动故障转移；
 * - 对直播 HLS (.m3u8) 自动重写分片 URI 经本机代理补齐 Referer；
 * - 持有活跃客户端 TCPSocketConnection 引用防 GC 误回收导致收不到 HTTP 请求。
 */
export class LanStreamProxy {
  private static inst: LanStreamProxy | null = null;
  private server: socket.TCPSocketServer | null = null;
  private session: rcp.Session | null = null;
  private port: number = 0;
  private started: boolean = false;
  private startPromise: Promise<void> | null = null;
  private lastError: string = '';
  private seq: number = 0;
  private entries: Map<number, CastMediaEntry> = new Map<number, CastMediaEntry>();
  private order: number[] = [];
  private activeConns: Set<socket.TCPSocketConnection> = new Set<socket.TCPSocketConnection>();

  static shared(): LanStreamProxy {
    if (LanStreamProxy.inst === null) {
      LanStreamProxy.inst = new LanStreamProxy();
    }
    return LanStreamProxy.inst;
  }

  getLastError(): string {
    return this.lastError;
  }

  getListeningPort(): number {
    return this.started ? this.port : 0;
  }

  private static resolveLanCandidate(): LanNetCandidate | null {
    const pickBestIp = (props: connection.ConnectionProperties): string => {
      const addrs = props.linkAddresses;
      if (addrs === undefined || addrs.length === 0) {
        return '';
      }
      for (let i = 0; i < addrs.length; i++) {
        const ip: string = addrs[i].address.address;
        if (isUsableIpv4(ip) && ip.startsWith('192.168.')) {
          return ip;
        }
      }
      for (let i = 0; i < addrs.length; i++) {
        const ip: string = addrs[i].address.address;
        if (isUsableIpv4(ip) && isPrivateLanIpv4(ip)) {
          return ip;
        }
      }
      for (let i = 0; i < addrs.length; i++) {
        const ip: string = addrs[i].address.address;
        if (isUsableIpv4(ip)) {
          return ip;
        }
      }
      return '';
    };

    const inspectNet = (net: connection.NetHandle): NetInspectResult => {
      let isLan: boolean = false;
      let isVpn: boolean = false;
      let isCell: boolean = false;
      try {
        const cap: connection.NetCapabilities = connection.getNetCapabilitiesSync(net);
        const types: connection.NetBearType[] = cap.bearerTypes;
        for (let i = 0; i < types.length; i++) {
          if (types[i] === connection.NetBearType.BEARER_VPN) {
            isVpn = true;
          } else if (types[i] === connection.NetBearType.BEARER_WIFI ||
            types[i] === connection.NetBearType.BEARER_ETHERNET) {
            isLan = true;
          } else if (types[i] === connection.NetBearType.BEARER_CELLULAR) {
            isCell = true;
          }
        }
      } catch (_ce) {
      }
      let ip: string = '';
      try {
        const props: connection.ConnectionProperties = connection.getConnectionPropertiesSync(net);
        ip = pickBestIp(props);
      } catch (_pe) {
      }
      return { ip: ip, isLan: isLan, isVpn: isVpn, isCell: isCell };
    };

    // 1. 优先遍历所有网络，精准选择 Wi-Fi / 以太网（严格跳过 VPN 和蜂窝网络）
    let wifiPrivateFallback: LanNetCandidate | null = null;
    let wifiAnyFallback: LanNetCandidate | null = null;
    let nonCellPrivateFallback: LanNetCandidate | null = null;
    try {
      const allNets: connection.NetHandle[] = connection.getAllNetsSync();
      for (let n = 0; n < allNets.length; n++) {
        const net: connection.NetHandle = allNets[n];
        if (net.netId === 0) {
          continue;
        }
        const info: NetInspectResult = inspectNet(net);
        if (info.isVpn || info.ip === '') {
          continue;
        }
        if (info.isLan) {
          if (info.ip.startsWith('192.168.')) {
            return { ip: info.ip, handle: net };
          }
          if (isPrivateLanIpv4(info.ip) && wifiPrivateFallback === null) {
            wifiPrivateFallback = { ip: info.ip, handle: net };
          } else if (wifiAnyFallback === null) {
            wifiAnyFallback = { ip: info.ip, handle: net };
          }
        } else if (!info.isCell && isPrivateLanIpv4(info.ip) && nonCellPrivateFallback === null) {
          nonCellPrivateFallback = { ip: info.ip, handle: net };
        }
      }
    } catch (_ae) {
    }
    if (wifiPrivateFallback !== null) {
      return wifiPrivateFallback;
    }
    if (wifiAnyFallback !== null) {
      return wifiAnyFallback;
    }
    if (nonCellPrivateFallback !== null) {
      return nonCellPrivateFallback;
    }

    // 2. 回退检查系统默认网络（仍严格排除 VPN 与纯蜂窝网络，避免把蜂窝 CGNAT 10.x IP 发给电视）
    try {
      const defNet: connection.NetHandle = connection.getDefaultNetSync();
      if (defNet.netId !== 0) {
        const info: NetInspectResult = inspectNet(defNet);
        if (!info.isVpn && !info.isCell && info.ip !== '') {
          return { ip: info.ip, handle: defNet };
        }
      }
    } catch (_de) {
    }
    return null;
  }

  /** 获取当前手机 Wi-Fi / 以太网局域网 IPv4 地址 */
  static resolveLanIpv4(): string {
    const c: LanNetCandidate | null = LanStreamProxy.resolveLanCandidate();
    return c !== null ? c.ip : '';
  }

  /** 获取当前 Wi-Fi / 以太网 NetHandle，供 SSDP 组播显式绑网使用 */
  static resolveLanNetHandle(): connection.NetHandle | null {
    const c: LanNetCandidate | null = LanStreamProxy.resolveLanCandidate();
    return c !== null ? c.handle : null;
  }

  private getSession(): rcp.Session {
    if (this.session === null) {
      this.session = rcp.createSession({
        connectionConfiguration: {
          maxConnectionsPerHost: 8,
          maxTotalConnections: 16
        },
        requestConfiguration: {
          transfer: {
            autoRedirect: true,
            timeout: {
              connectMs: 8000,
              transferMs: 45000,
              inactivityMs: 20000
            }
          }
        }
      });
    }
    return this.session;
  }

  private buildHeaders(entry: CastMediaEntry, rangeHdr: string): rcp.RequestHeaders {
    const h: rcp.RequestHeaders = {
      'referer': entry.referer !== '' ? entry.referer : BILI_REFERER,
      'user-agent': BILI_WEB_UA,
      'accept': '*/*'
    };
    if (entry.origin !== '') {
      h['origin'] = entry.origin;
    }
    const ck: string = BiliHttp.cookieHeader();
    if (ck !== '') {
      h['cookie'] = ck;
    }
    if (rangeHdr !== '') {
      h['range'] = rangeHdr;
    }
    return h;
  }

  private normalizeHeaders(raw: rcp.ResponseHeaders | Object): Record<string, string> {
    const out: Record<string, string> = {};
    if (raw === null || raw === undefined || typeof raw !== 'object') {
      return out;
    }
    const rec: Record<string, Object> = raw as Record<string, Object>;
    const ks: string[] = Object.keys(rec);
    for (let i = 0; i < ks.length; i++) {
      const k: string = ks[i];
      const v: Object | undefined = rec[k];
      if (typeof v === 'string') {
        out[k.toLowerCase()] = v;
      } else if (Array.isArray(v) && v.length > 0) {
        out[k.toLowerCase()] = String(v[0]);
      } else if (v !== undefined && v !== null) {
        out[k.toLowerCase()] = String(v);
      }
    }
    return out;
  }

  private mergeHeaderMap(dst: Record<string, string>, src: Record<string, string>): void {
    const ks: string[] = Object.keys(src);
    for (let i = 0; i < ks.length; i++) {
      const k: string = ks[i];
      if (src[k] !== '') {
        dst[k] = src[k];
      }
    }
  }

  /** 注册一个可被电视局域网拉取的防 403 代理地址 */
  async publishMediaUrl(
    upstreamUrl: string,
    backupUrls: string[] = [],
    isHls: boolean = false,
    referer: string = BILI_REFERER,
    origin: string = '',
    isLiveStream: boolean = false
  ): Promise<string> {
    if (upstreamUrl === '') {
      this.lastError = '上游视频流地址为空';
      return '';
    }
    const lanIp: string = LanStreamProxy.resolveLanIpv4();
    if (lanIp === '') {
      this.lastError = '未检测到 Wi-Fi 局域网 IP';
      return '';
    }
    await this.ensureStarted();
    if (!this.started || this.port <= 0) {
      if (this.lastError === '') {
        this.lastError = '局域网代理端口监听失败';
      }
      return '';
    }
    const id: number = ++this.seq;
    const isFlv: boolean = !isHls && upstreamUrl.toLowerCase().indexOf('.flv') >= 0;
    const mimeType: string = isHls
      ? 'application/vnd.apple.mpegurl'
      : (isFlv ? 'video/x-flv' : 'video/mp4');
    this.entries.set(id, {
      url: upstreamUrl,
      backupUrls: backupUrls.slice(),
      mimeType: mimeType,
      isHls: isHls,
      isLiveStream: isLiveStream || isFlv,
      referer: referer !== '' ? referer : BILI_REFERER,
      origin: origin
    });
    this.order.push(id);
    while (this.order.length > 6) {
      const oldId: number | undefined = this.order.shift();
      if (oldId !== undefined) {
        this.entries.delete(oldId);
      }
    }
    const ext: string = isHls ? '.m3u8' : (isFlv ? '.flv' : '.mp4');
    return 'http://' + lanIp + ':' + String(this.port) + '/cast_' + String(id) + ext;
  }

  private async sendChunked(conn: socket.TCPSocketConnection, bytes: Uint8Array): Promise<void> {
    let off: number = 0;
    const total: number = bytes.byteLength;
    while (off < total) {
      const end: number = Math.min(off + LAN_SEND_CHUNK, total);
      const slice: ArrayBuffer = bytes.buffer.slice(bytes.byteOffset + off, bytes.byteOffset + end);
      await conn.send({ data: slice });
      off = end;
    }
  }

  private async sendText(
    conn: socket.TCPSocketConnection,
    status: string,
    body: string,
    contentType: string = 'text/plain; charset=utf-8'
  ): Promise<void> {
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
    const b: Uint8Array = enc.encodeInto(body);
    const hdr: string =
      'HTTP/1.1 ' + status + '\r\n' +
      'Content-Type: ' + contentType + '\r\n' +
      'Content-Length: ' + String(b.byteLength) + '\r\n' +
      'Access-Control-Allow-Origin: *\r\n' +
      'Connection: close\r\n\r\n';
    await this.sendChunked(conn, enc.encodeInto(hdr));
    if (b.byteLength > 0) {
      await this.sendChunked(conn, b);
    }
  }

  private collectCandidateUrls(entry: CastMediaEntry): string[] {
    const urls: string[] = [entry.url];
    for (let i = 0; i < entry.backupUrls.length && urls.length < 6; i++) {
      if (entry.backupUrls[i] !== '' && urls.indexOf(entry.backupUrls[i]) < 0) {
        urls.push(entry.backupUrls[i]);
      }
    }
    return urls;
  }

  private async probeHeadSingle(
    targetUrl: string,
    entry: CastMediaEntry,
    reqRangeHdr: string
  ): Promise<HeadProbeResult> {
    const sess: rcp.Session = this.getSession();
    const upstreamRange: string = reqRangeHdr !== '' ? reqRangeHdr : 'bytes=0-0';
    const req: rcp.Request = new rcp.Request(targetUrl, 'GET', this.buildHeaders(entry, upstreamRange));
    let upstreamStatus: number = 0;
    let inRedirect: boolean = false;
    let merged: Record<string, string> = {};
    let receivedBytes: number = 0;
    let cancelled: boolean = false;

    const cancelNow = (): void => {
      if (cancelled) {
        return;
      }
      cancelled = true;
      try {
        sess.cancel(req);
      } catch (_ce) {
      }
    };

    const handler: rcp.HttpEventsHandler = {
      onStatusCodeReceive: (code: number) => {
        upstreamStatus = code;
        if (code >= 300 && code < 400) {
          inRedirect = true;
          merged = {};
          return;
        }
        if (code >= 200 && code < 300) {
          inRedirect = false;
          return;
        }
        if (code >= 400) {
          cancelNow();
        }
      },
      onHeaderReceive: (rawHdr: rcp.ResponseHeaders) => {
        if (cancelled || upstreamStatus >= 400) {
          return;
        }
        const hm: Record<string, string> = this.normalizeHeaders(rawHdr);
        const hasCr: boolean = (hm['content-range'] ?? '') !== '';
        const hasLoc: boolean = (hm['location'] ?? '') !== '';
        if (hasCr) {
          inRedirect = false;
        }
        if ((inRedirect && !hasCr) || (hasLoc && !hasCr)) {
          merged = {};
          return;
        }
        this.mergeHeaderMap(merged, hm);
      },
      onDataReceive: (data: ArrayBuffer): number => {
        receivedBytes += data.byteLength;
        // bytes=0-0 仅回传 1 字节可自然结束；仅当上游忽略 Range 回传大块 200 正文时才中止防耗内存
        if (receivedBytes >= 4096) {
          cancelNow();
        }
        return data.byteLength;
      }
    };

    req.configuration = {
      transfer: {
        autoRedirect: true,
        timeout: {
          connectMs: 6000,
          transferMs: 8000,
          inactivityMs: 6000
        }
      },
      tracing: { httpEventsHandler: handler }
    };

    try {
      const resp: rcp.Response = await sess.fetch(req);
      if (upstreamStatus === 0 && resp.statusCode > 0) {
        upstreamStatus = resp.statusCode;
      }
      this.mergeHeaderMap(merged, this.normalizeHeaders(resp.headers));
    } catch (_e) {
    }

    if (upstreamStatus >= 400 || (upstreamStatus === 0 && Object.keys(merged).length === 0)) {
      return { ok: false, totalLen: '', contentRange: '', contentType: entry.mimeType, isPartial: false };
    }
    const rawCt: string = merged['content-type'] ?? '';
    if (isErrorContentType(rawCt, entry.mimeType)) {
      return { ok: false, totalLen: '', contentRange: '', contentType: entry.mimeType, isPartial: false };
    }
    const ct: string = resolveSafeMediaContentType(rawCt, entry.mimeType);
    const cr: string = merged['content-range'] ?? '';
    const totalNum: number = parseContentRangeTotal(cr);
    let len: string = totalNum > 0 ? String(totalNum) : (merged['content-length'] ?? '');
    if (reqRangeHdr !== '' && cr !== '') {
      const bounds: ParsedByteRange | null = parseContentRangeBounds(cr);
      if (bounds !== null) {
        len = String(bounds.end - bounds.start + 1);
      }
      return { ok: true, totalLen: len, contentRange: cr, contentType: ct, isPartial: true };
    }
    return { ok: true, totalLen: len, contentRange: '', contentType: ct, isPartial: false };
  }

  private async handleHead(conn: socket.TCPSocketConnection, entry: CastMediaEntry, rangeHdr: string): Promise<void> {
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
    if (entry.isHls) {
      const hlsHdr: string =
        'HTTP/1.1 200 OK\r\n' +
        'Content-Type: application/vnd.apple.mpegurl\r\n' +
        'Accept-Ranges: none\r\n' +
        'Access-Control-Allow-Origin: *\r\n' +
        'transferMode.dlna.org: Streaming\r\n' +
        'Connection: close\r\n\r\n';
      await this.sendChunked(conn, enc.encodeInto(hlsHdr));
      return;
    }
    const urls: string[] = this.collectCandidateUrls(entry);
    for (let i = 0; i < urls.length; i++) {
      const probed: HeadProbeResult = await this.probeHeadSingle(urls[i], entry, rangeHdr);
      if (probed.ok) {
        const status: string = probed.isPartial ? '206 Partial Content' : '200 OK';
        let hdr: string =
          'HTTP/1.1 ' + status + '\r\n' +
          'Content-Type: ' + probed.contentType + '\r\n' +
          'Accept-Ranges: bytes\r\n' +
          'Access-Control-Allow-Origin: *\r\n' +
          'transferMode.dlna.org: Streaming\r\n' +
          'contentFeatures.dlna.org: ' + DLNA_ORG_FEATURES + '\r\n';
        if (probed.contentRange !== '') {
          hdr += 'Content-Range: ' + probed.contentRange + '\r\n';
        }
        if (probed.totalLen !== '') {
          hdr += 'Content-Length: ' + probed.totalLen + '\r\n';
        }
        hdr += 'Connection: close\r\n\r\n';
        await this.sendChunked(conn, enc.encodeInto(hdr));
        return;
      }
    }
    await this.sendText(conn, '502 Bad Gateway', 'Upstream error');
  }

  private rewriteHlsPlaylist(rawM3u8: string, baseUrl: string, entryId: number, lanBase: string): string {
    const lines: string[] = rawM3u8.split(/\r?\n/);
    const out: string[] = [];
    const wrapUrl = (ref: string): string => {
      const abs: string = resolveRelativeUrl(baseUrl, ref);
      if (abs === '') {
        return ref;
      }
      return lanBase + '/cast_hls_' + String(entryId) + '?u=' + encodeURIComponent(abs);
    };
    for (let i = 0; i < lines.length; i++) {
      const line: string = lines[i];
      const trimmed: string = line.trim();
      if (trimmed === '') {
        out.push('');
        continue;
      }
      if (trimmed.startsWith('#')) {
        if (trimmed.indexOf('URI="') >= 0) {
          out.push(line.replace(/URI="([^"]+)"/g, (_m: string, p1: string) => 'URI="' + wrapUrl(p1) + '"'));
        } else {
          out.push(line);
        }
      } else {
        out.push(wrapUrl(trimmed));
      }
    }
    return out.join('\n');
  }

  private async handleHlsPlaylist(
    conn: socket.TCPSocketConnection,
    entryId: number,
    entry: CastMediaEntry,
    overrideUrl: string = ''
  ): Promise<void> {
    const lanIp: string = LanStreamProxy.resolveLanIpv4();
    const lanBase: string = 'http://' + (lanIp !== '' ? lanIp : '127.0.0.1') + ':' + String(this.port);
    const urls: string[] = overrideUrl !== '' ? [overrideUrl] : this.collectCandidateUrls(entry);
    const sess: rcp.Session = this.getSession();

    for (let i = 0; i < urls.length; i++) {
      try {
        const req: rcp.Request = new rcp.Request(urls[i], 'GET', this.buildHeaders(entry, ''));
        req.configuration = {
          transfer: {
            autoRedirect: true,
            timeout: { connectMs: 6000, transferMs: 10000, inactivityMs: 6000 }
          }
        };
        const resp: rcp.Response = await sess.fetch(req);
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          const text: string = resp.toString() ?? '';
          if (text.indexOf('#EXTM3U') >= 0) {
            const effUrl: string = resp.effectiveUrl !== undefined && String(resp.effectiveUrl) !== ''
              ? String(resp.effectiveUrl)
              : urls[i];
            const rewritten: string = this.rewriteHlsPlaylist(text, effUrl, entryId, lanBase);
            await this.sendText(conn, '200 OK', rewritten, 'application/vnd.apple.mpegurl');
            return;
          }
        }
      } catch (_e) {
      }
    }
    await this.sendText(conn, '502 Bad Gateway', 'HLS upstream failed');
  }

  /**
   * 有界首分片拉取（点播 MP4）：
   * - 跨 onHeaderReceive 合并全部响应头，延迟到首个正文字节统一发出精确 206/200 响应头（含完整 Content-Length 与 Content-Range）；
   * - 单次上游窗口上限 4MB，防止 rcp 默认 60s transferMs 断流与内存堆积。
   */
  private async fetchVodFirstChunk(
    conn: socket.TCPSocketConnection,
    targetUrl: string,
    entry: CastMediaEntry,
    isRangeReq: boolean,
    reqStart: number,
    reqEnd: number,
    isDead: () => boolean,
    setCancel: (fn: (() => void) | null) => void
  ): Promise<BoundedChunkResult> {
    const sess: rcp.Session = this.getSession();
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
    const firstEnd: number = reqEnd >= 0
      ? Math.min(reqEnd, reqStart + UPSTREAM_FIRST_WINDOW_BYTES - 1)
      : (reqStart + UPSTREAM_FIRST_WINDOW_BYTES - 1);
    const upstreamRange: string = 'bytes=' + String(reqStart) + '-' + String(firstEnd);

    let aborted: boolean = false;
    let headersSent: boolean = false;
    let upstreamStatus: number = 0;
    let inRedirect: boolean = false;
    let merged: Record<string, string> = {};
    let totalSize: number = -1;
    let actualEnd: number = -1;
    let chunkExpectedBytes: number = -1;
    let bytesWritten: number = 0;
    let whole200Passthrough: boolean = false;
    let writeFailed: boolean = false;
    let sendChain: Promise<void> = Promise.resolve();

    const req: rcp.Request = new rcp.Request(targetUrl, 'GET', this.buildHeaders(entry, upstreamRange));
    const cancelNow = (): void => {
      if (aborted) {
        return;
      }
      aborted = true;
      try {
        sess.cancel(req);
      } catch (_ce) {
      }
    };
    setCancel(cancelNow);

    const enqueue = (buf: ArrayBuffer): void => {
      if (aborted || writeFailed || isDead() || buf.byteLength === 0) {
        return;
      }
      const u8: Uint8Array = new Uint8Array(buf);
      sendChain = sendChain.then(async () => {
        if (aborted || writeFailed || isDead()) {
          return;
        }
        try {
          await this.sendChunked(conn, u8);
        } catch (_se) {
          writeFailed = true;
          cancelNow();
        }
      });
    };

    const handler: rcp.HttpEventsHandler = {
      onStatusCodeReceive: (code: number) => {
        upstreamStatus = code;
        if (code >= 300 && code < 400) {
          inRedirect = true;
          merged = {};
          return;
        }
        if (code >= 200 && code < 300) {
          inRedirect = false;
          return;
        }
        if (code >= 400) {
          cancelNow();
        }
      },
      onHeaderReceive: (rawHdr: rcp.ResponseHeaders) => {
        if (aborted || writeFailed || isDead() || headersSent) {
          return;
        }
        if (upstreamStatus >= 400) {
          cancelNow();
          return;
        }
        const hm: Record<string, string> = this.normalizeHeaders(rawHdr);
        const hasCr: boolean = (hm['content-range'] ?? '') !== '';
        const hasLoc: boolean = (hm['location'] ?? '') !== '';
        if (hasCr) {
          inRedirect = false;
        }
        if ((inRedirect && !hasCr) || (hasLoc && !hasCr)) {
          merged = {};
          return;
        }
        this.mergeHeaderMap(merged, hm);
      },
      onDataReceive: (data: ArrayBuffer): number => {
        const len: number = data.byteLength;
        if (aborted || writeFailed || upstreamStatus >= 400 || isDead() || len === 0) {
          return len;
        }
        if (!headersSent) {
          const rawCt: string = merged['content-type'] ?? '';
          if (isErrorContentType(rawCt, entry.mimeType) || (reqStart === 0 && looksLikeTextErrorBody(data, entry.mimeType))) {
            cancelNow();
            return len;
          }
          const ct: string = resolveSafeMediaContentType(rawCt, entry.mimeType);
          const cr: string = merged['content-range'] ?? '';
          const cl: string = merged['content-length'] ?? '';
          const crBounds: ParsedByteRange | null = cr !== '' ? parseContentRangeBounds(cr) : null;
          const crTotal: number = cr !== '' ? parseContentRangeTotal(cr) : -1;

          if (crBounds !== null && crTotal > 0) {
            if (crBounds.start !== reqStart) {
              cancelNow();
              return len;
            }
            totalSize = crTotal;
            actualEnd = reqEnd >= 0 ? Math.min(reqEnd, totalSize - 1) : (totalSize - 1);
            if (actualEnd < reqStart) {
              cancelNow();
              return len;
            }
            const downstreamTotalLen: number = actualEnd - reqStart + 1;
            const upstreamSliceEnd: number = Math.min(crBounds.end, actualEnd);
            chunkExpectedBytes = upstreamSliceEnd - reqStart + 1;
            const statusLine: string = isRangeReq ? '206 Partial Content' : '200 OK';
            let respHdr: string =
              'HTTP/1.1 ' + statusLine + '\r\n' +
              'Content-Type: ' + ct + '\r\n' +
              'Accept-Ranges: bytes\r\n' +
              'Access-Control-Allow-Origin: *\r\n' +
              'transferMode.dlna.org: Streaming\r\n' +
              'contentFeatures.dlna.org: ' + DLNA_ORG_FEATURES + '\r\n';
            if (isRangeReq) {
              respHdr += 'Content-Range: bytes ' + String(reqStart) + '-' + String(actualEnd) + '/' + String(totalSize) + '\r\n';
            }
            respHdr += 'Content-Length: ' + String(downstreamTotalLen) + '\r\n' +
              'Connection: close\r\n\r\n';
            headersSent = true;
            const hb: Uint8Array = enc.encodeInto(respHdr);
            enqueue(hb.buffer.slice(hb.byteOffset, hb.byteOffset + hb.byteLength));
          } else {
            if (reqStart > 0 || upstreamStatus >= 300) {
              cancelNow();
              return len;
            }
            whole200Passthrough = true;
            const clNum: number = cl !== '' ? Number(cl.trim()) : -1;
            if (Number.isFinite(clNum) && clNum > 0) {
              totalSize = Math.floor(clNum);
              actualEnd = reqEnd >= 0 ? Math.min(reqEnd, totalSize - 1) : (totalSize - 1);
              chunkExpectedBytes = actualEnd - reqStart + 1;
            }
            const statusLine: string = (isRangeReq && totalSize > 0) ? '206 Partial Content' : '200 OK';
            let respHdr: string =
              'HTTP/1.1 ' + statusLine + '\r\n' +
              'Content-Type: ' + ct + '\r\n' +
              'Accept-Ranges: bytes\r\n' +
              'Access-Control-Allow-Origin: *\r\n' +
              'transferMode.dlna.org: Streaming\r\n' +
              'contentFeatures.dlna.org: ' + DLNA_ORG_FEATURES + '\r\n';
            if (isRangeReq && totalSize > 0) {
              respHdr += 'Content-Range: bytes 0-' + String(actualEnd) + '/' + String(totalSize) + '\r\n';
            }
            if (chunkExpectedBytes > 0) {
              respHdr += 'Content-Length: ' + String(chunkExpectedBytes) + '\r\n';
            }
            respHdr += 'Connection: close\r\n\r\n';
            headersSent = true;
            const hb: Uint8Array = enc.encodeInto(respHdr);
            enqueue(hb.buffer.slice(hb.byteOffset, hb.byteOffset + hb.byteLength));
          }
        }
        let take: number = len;
        if (chunkExpectedBytes > 0) {
          const remain: number = chunkExpectedBytes - bytesWritten;
          if (remain <= 0) {
            if (whole200Passthrough) {
              cancelNow();
            }
            return len;
          }
          take = Math.min(len, remain);
        }
        enqueue(data.slice(0, take));
        bytesWritten += take;
        if (whole200Passthrough && chunkExpectedBytes > 0 && bytesWritten >= chunkExpectedBytes) {
          cancelNow();
        }
        return len;
      }
    };

    req.configuration = {
      transfer: {
        autoRedirect: true,
        timeout: {
          connectMs: 8000,
          transferMs: 40000,
          inactivityMs: 15000
        }
      },
      tracing: { httpEventsHandler: handler }
    };

    try {
      const resp: rcp.Response = await sess.fetch(req);
      if (upstreamStatus === 0 && resp.statusCode > 0) {
        upstreamStatus = resp.statusCode;
      }
    } catch (_e) {
    } finally {
      setCancel(null);
    }
    await sendChain;
    const completed: boolean = headersSent && !writeFailed && !isDead() &&
      (actualEnd >= reqStart ? (reqStart + bytesWritten) > actualEnd : whole200Passthrough);
    return {
      headersSent: headersSent,
      completed: completed,
      totalSize: totalSize,
      actualEnd: actualEnd,
      bytesWritten: bytesWritten,
      whole200Passthrough: whole200Passthrough
    };
  }

  /** 拉取点播 MP4 的后续 4MB 有界分片（仅在首片头已发送且下游 TCP 排空后触发） */
  private async fetchVodNextChunk(
    conn: socket.TCPSocketConnection,
    targetUrl: string,
    entry: CastMediaEntry,
    chunkStart: number,
    chunkEnd: number,
    isDead: () => boolean,
    setCancel: (fn: (() => void) | null) => void
  ): Promise<NextChunkResult> {
    const sess: rcp.Session = this.getSession();
    const expectedBytes: number = chunkEnd - chunkStart + 1;
    const upstreamRange: string = 'bytes=' + String(chunkStart) + '-' + String(chunkEnd);

    let aborted: boolean = false;
    let upstreamStatus: number = 0;
    let inRedirect: boolean = false;
    let merged: Record<string, string> = {};
    let verified: boolean = false;
    let bytesWritten: number = 0;
    let writeFailed: boolean = false;
    let sendChain: Promise<void> = Promise.resolve();

    const req: rcp.Request = new rcp.Request(targetUrl, 'GET', this.buildHeaders(entry, upstreamRange));
    const cancelNow = (): void => {
      if (aborted) {
        return;
      }
      aborted = true;
      try {
        sess.cancel(req);
      } catch (_ce) {
      }
    };
    setCancel(cancelNow);

    const enqueue = (buf: ArrayBuffer): void => {
      if (aborted || writeFailed || isDead() || buf.byteLength === 0) {
        return;
      }
      const u8: Uint8Array = new Uint8Array(buf);
      sendChain = sendChain.then(async () => {
        if (aborted || writeFailed || isDead()) {
          return;
        }
        try {
          await this.sendChunked(conn, u8);
        } catch (_se) {
          writeFailed = true;
          cancelNow();
        }
      });
    };

    const handler: rcp.HttpEventsHandler = {
      onStatusCodeReceive: (code: number) => {
        upstreamStatus = code;
        if (code >= 300 && code < 400) {
          inRedirect = true;
          merged = {};
          return;
        }
        if (code >= 200 && code < 300) {
          inRedirect = false;
          return;
        }
        if (code >= 400) {
          cancelNow();
        }
      },
      onHeaderReceive: (rawHdr: rcp.ResponseHeaders) => {
        if (aborted || writeFailed || isDead() || verified) {
          return;
        }
        const hm: Record<string, string> = this.normalizeHeaders(rawHdr);
        const hasCr: boolean = (hm['content-range'] ?? '') !== '';
        const hasLoc: boolean = (hm['location'] ?? '') !== '';
        if (hasCr) {
          inRedirect = false;
        }
        if ((inRedirect && !hasCr) || (hasLoc && !hasCr)) {
          merged = {};
          return;
        }
        this.mergeHeaderMap(merged, hm);
      },
      onDataReceive: (data: ArrayBuffer): number => {
        const len: number = data.byteLength;
        if (aborted || writeFailed || upstreamStatus >= 400 || isDead() || len === 0) {
          return len;
        }
        if (!verified) {
          const cr: string = merged['content-range'] ?? '';
          const bounds: ParsedByteRange | null = cr !== '' ? parseContentRangeBounds(cr) : null;
          if (bounds === null || bounds.start !== chunkStart) {
            cancelNow();
            return len;
          }
          verified = true;
        }
        const remain: number = expectedBytes - bytesWritten;
        if (remain <= 0) {
          return len;
        }
        const take: number = Math.min(len, remain);
        enqueue(data.slice(0, take));
        bytesWritten += take;
        return len;
      }
    };

    req.configuration = {
      transfer: {
        autoRedirect: true,
        timeout: {
          connectMs: 8000,
          transferMs: 40000,
          inactivityMs: 15000
        }
      },
      tracing: { httpEventsHandler: handler }
    };

    try {
      await sess.fetch(req);
    } catch (_e) {
    } finally {
      setCancel(null);
    }
    await sendChain;
    return {
      ok: verified && !writeFailed && !isDead() && bytesWritten > 0,
      bytesWritten: bytesWritten
    };
  }

  /** 点播 MP4 完整分段流式转发（支持自动主备 CDN 切换与无超时长片投屏） */
  private async streamVodMedia(
    conn: socket.TCPSocketConnection,
    entry: CastMediaEntry,
    rangeHdr: string,
    isDead: () => boolean,
    setCancel: (fn: (() => void) | null) => void
  ): Promise<boolean> {
    const urls: string[] = this.collectCandidateUrls(entry);
    const parsedRange: ParsedByteRange | null = rangeHdr !== '' ? parseHttpRangeHeader(rangeHdr) : null;
    const isRangeReq: boolean = parsedRange !== null;
    const reqStart: number = parsedRange !== null ? parsedRange.start : 0;
    const reqEnd: number = parsedRange !== null ? parsedRange.end : -1;

    let activeIdx: number = -1;
    let firstRes: BoundedChunkResult | null = null;
    for (let i = 0; i < urls.length; i++) {
      if (isDead()) {
        return true;
      }
      const res: BoundedChunkResult = await this.fetchVodFirstChunk(
        conn,
        urls[i],
        entry,
        isRangeReq,
        reqStart,
        reqEnd,
        isDead,
        setCancel
      );
      if (res.headersSent) {
        activeIdx = i;
        firstRes = res;
        break;
      }
    }
    if (firstRes === null || activeIdx < 0) {
      return false;
    }
    if (firstRes.completed || firstRes.whole200Passthrough || firstRes.actualEnd < reqStart || isDead()) {
      return true;
    }

    let cursor: number = reqStart + firstRes.bytesWritten;
    const finalEnd: number = firstRes.actualEnd;
    while (cursor <= finalEnd && !isDead()) {
      const nextEnd: number = Math.min(finalEnd, cursor + UPSTREAM_WINDOW_BYTES - 1);
      let advanced: boolean = false;
      for (let attempt = 0; attempt < urls.length && !isDead(); attempt++) {
        const idx: number = (activeIdx + attempt) % urls.length;
        const r: NextChunkResult = await this.fetchVodNextChunk(
          conn,
          urls[idx],
          entry,
          cursor,
          nextEnd,
          isDead,
          setCancel
        );
        if (r.ok && r.bytesWritten > 0) {
          activeIdx = idx;
          cursor += r.bytesWritten;
          advanced = true;
          break;
        }
      }
      if (!advanced) {
        break;
      }
    }
    return true;
  }

  /** 通用单连接流式透传（用于 HLS 分片 / 直播 FLV / 非标准 Range 请求） */
  private async streamPassthrough(
    conn: socket.TCPSocketConnection,
    targetUrl: string,
    entry: CastMediaEntry,
    rangeHdr: string,
    defaultMime: string,
    isDead: () => boolean,
    setCancel: (fn: (() => void) | null) => void
  ): Promise<boolean> {
    const sess: rcp.Session = this.getSession();
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
    let aborted: boolean = false;
    let headersSent: boolean = false;
    let upstreamStatus: number = 0;
    let inRedirect: boolean = false;
    let merged: Record<string, string> = {};
    let writeFailed: boolean = false;
    let sendChain: Promise<void> = Promise.resolve();
    const req: rcp.Request = new rcp.Request(targetUrl, 'GET', this.buildHeaders(entry, rangeHdr));

    const cancelNow = (): void => {
      if (aborted) {
        return;
      }
      aborted = true;
      try {
        sess.cancel(req);
      } catch (_ce) {
      }
    };
    setCancel(cancelNow);

    const enqueue = (buf: ArrayBuffer): void => {
      if (aborted || writeFailed || isDead() || buf.byteLength === 0) {
        return;
      }
      const u8: Uint8Array = new Uint8Array(buf);
      sendChain = sendChain.then(async () => {
        if (aborted || writeFailed || isDead()) {
          return;
        }
        try {
          await this.sendChunked(conn, u8);
        } catch (_se) {
          writeFailed = true;
          cancelNow();
        }
      });
    };

    const handler: rcp.HttpEventsHandler = {
      onStatusCodeReceive: (code: number) => {
        upstreamStatus = code;
        if (code >= 300 && code < 400) {
          inRedirect = true;
          merged = {};
          return;
        }
        if (code >= 200 && code < 300) {
          inRedirect = false;
          return;
        }
        if (code >= 400) {
          cancelNow();
        }
      },
      onHeaderReceive: (rawHdr: rcp.ResponseHeaders) => {
        if (aborted || writeFailed || isDead() || headersSent) {
          return;
        }
        if (upstreamStatus >= 400) {
          cancelNow();
          return;
        }
        const hm: Record<string, string> = this.normalizeHeaders(rawHdr);
        const hasCr: boolean = (hm['content-range'] ?? '') !== '';
        const hasLoc: boolean = (hm['location'] ?? '') !== '';
        if (hasCr) {
          inRedirect = false;
        }
        if ((inRedirect && !hasCr) || (hasLoc && !hasCr)) {
          merged = {};
          return;
        }
        this.mergeHeaderMap(merged, hm);
      },
      onDataReceive: (data: ArrayBuffer): number => {
        const len: number = data.byteLength;
        if (aborted || writeFailed || upstreamStatus >= 400 || isDead() || len === 0) {
          return len;
        }
        if (!headersSent) {
          const rawCt: string = merged['content-type'] ?? '';
          if (isErrorContentType(rawCt, defaultMime)) {
            cancelNow();
            return len;
          }
          const ct: string = resolveSafeMediaContentType(rawCt, defaultMime);
          headersSent = true;
          const cr: string = merged['content-range'] ?? '';
          const cl: string = merged['content-length'] ?? '';
          const status: string = cr !== '' ? '206 Partial Content' : '200 OK';
          let resp: string =
            'HTTP/1.1 ' + status + '\r\n' +
            'Content-Type: ' + ct + '\r\n' +
            'Accept-Ranges: bytes\r\n' +
            'Access-Control-Allow-Origin: *\r\n' +
            'transferMode.dlna.org: Streaming\r\n';
          if (cr !== '') {
            resp += 'Content-Range: ' + cr + '\r\n';
          }
          if (cl !== '') {
            resp += 'Content-Length: ' + cl + '\r\n';
          }
          resp += 'Connection: close\r\n\r\n';
          const hb: Uint8Array = enc.encodeInto(resp);
          enqueue(hb.buffer.slice(hb.byteOffset, hb.byteOffset + hb.byteLength));
        }
        enqueue(data.slice(0));
        return len;
      }
    };

    req.configuration = {
      transfer: {
        autoRedirect: true,
        timeout: {
          connectMs: 8000,
          transferMs: entry.isLiveStream ? 1800000 : 60000,
          inactivityMs: 25000
        }
      },
      tracing: { httpEventsHandler: handler }
    };
    try {
      await sess.fetch(req);
      await sendChain;
      return headersSent;
    } catch (_e) {
      await sendChain;
      return headersSent;
    } finally {
      setCancel(null);
    }
  }

  private resolveEntryById(idStr: string): ResolvedEntry {
    const id: number = Number(idStr);
    let entry: CastMediaEntry | undefined = Number.isFinite(id) ? this.entries.get(id) : undefined;
    let actualId: number = id;
    if (entry === undefined && this.order.length > 0) {
      actualId = this.order[this.order.length - 1];
      entry = this.entries.get(actualId);
    }
    return { id: actualId, entry: entry };
  }

  private async handleRequest(
    conn: socket.TCPSocketConnection,
    reqText: string,
    isDead: () => boolean,
    setCancel: (fn: (() => void) | null) => void
  ): Promise<void> {
    try {
      const lines: string[] = reqText.split(/\r?\n/);
      if (lines.length === 0) {
        await this.sendText(conn, '400 Bad Request', '');
        return;
      }
      const parts: string[] = lines[0].trim().split(/\s+/);
      if (parts.length < 2) {
        await this.sendText(conn, '400 Bad Request', '');
        return;
      }
      const method: string = parts[0].toUpperCase();
      let rawTarget: string = parts[1];
      if (/^https?:\/\//i.test(rawTarget)) {
        rawTarget = rawTarget.replace(/^https?:\/\/[^\/]+/i, '');
        if (rawTarget === '') {
          rawTarget = '/';
        }
      }
      let path: string = rawTarget;
      let query: string = '';
      const q: number = rawTarget.indexOf('?');
      if (q >= 0) {
        path = rawTarget.substring(0, q);
        query = rawTarget.substring(q + 1);
      }
      let rangeHdr: string = '';
      for (let i = 1; i < lines.length; i++) {
        const col: number = lines[i].indexOf(':');
        if (col > 0 && lines[i].substring(0, col).trim().toLowerCase() === 'range') {
          rangeHdr = lines[i].substring(col + 1).trim();
        }
      }

      // 1. HLS 直播子清单或分片代理：/cast_hls_<id>?u=<encodedUpstreamUrl>
      if (path.startsWith('/cast_hls_')) {
        const idStr: string = path.substring(10);
        const resolved: ResolvedEntry = this.resolveEntryById(idStr);
        const targetUrl: string = extractQueryParam(query, 'u');
        if (resolved.entry === undefined || !/^https?:\/\//i.test(targetUrl)) {
          await this.sendText(conn, '404 Not Found', 'Invalid HLS segment');
          return;
        }
        if (targetUrl.toLowerCase().indexOf('.m3u8') >= 0) {
          await this.handleHlsPlaylist(conn, resolved.id, resolved.entry, targetUrl);
          return;
        }
        const segMime: string = targetUrl.toLowerCase().indexOf('.m4s') >= 0 ? 'video/mp4' : 'video/mp2t';
        const ok: boolean = await this.streamPassthrough(conn, targetUrl, resolved.entry, rangeHdr, segMime, isDead, setCancel);
        if (!ok && !isDead()) {
          await this.sendText(conn, '502 Bad Gateway', 'HLS segment failed');
        }
        return;
      }

      // 2. 主媒体代理入口：/cast_<id>.mp4 / .m3u8 / .flv
      if (path.startsWith('/cast_')) {
        const dot: number = path.lastIndexOf('.');
        const idStr: string = dot > 6 ? path.substring(6, dot) : path.substring(6);
        const resolved: ResolvedEntry = this.resolveEntryById(idStr);
        if (resolved.entry === undefined) {
          await this.sendText(conn, '404 Not Found', 'Cast stream expired');
          return;
        }
        const entry: CastMediaEntry = resolved.entry;
        if (method === 'OPTIONS') {
          const encOpt: util.TextEncoder = util.TextEncoder.create('utf-8');
          const optHdr: string =
            'HTTP/1.1 200 OK\r\n' +
            'Allow: GET, HEAD, OPTIONS\r\n' +
            'Accept-Ranges: bytes\r\n' +
            'Access-Control-Allow-Origin: *\r\n' +
            'Access-Control-Allow-Methods: GET, HEAD, OPTIONS\r\n' +
            'Access-Control-Allow-Headers: Range, Content-Type\r\n' +
            'Content-Length: 0\r\n' +
            'Connection: close\r\n\r\n';
          await this.sendChunked(conn, encOpt.encodeInto(optHdr));
          return;
        }
        if (method === 'HEAD') {
          await this.handleHead(conn, entry, rangeHdr);
          return;
        }
        if (entry.isHls) {
          await this.handleHlsPlaylist(conn, resolved.id, entry);
          return;
        }
        if (!entry.isLiveStream && (rangeHdr === '' || parseHttpRangeHeader(rangeHdr) !== null)) {
          const ok: boolean = await this.streamVodMedia(conn, entry, rangeHdr, isDead, setCancel);
          if (!ok && !isDead()) {
            await this.sendText(conn, '502 Bad Gateway', 'Upstream failed');
          }
          return;
        }
        const urls: string[] = this.collectCandidateUrls(entry);
        for (let i = 0; i < urls.length; i++) {
          const ok: boolean = await this.streamPassthrough(conn, urls[i], entry, rangeHdr, entry.mimeType, isDead, setCancel);
          if (ok || isDead()) {
            return;
          }
        }
        if (!isDead()) {
          await this.sendText(conn, '502 Bad Gateway', 'Upstream failed');
        }
        return;
      }
      await this.sendText(conn, '404 Not Found', 'Not Found');
    } catch (_e) {
    }
  }

  private async ensureStarted(): Promise<void> {
    if (this.started && this.port > 0 && this.server !== null) {
      return;
    }
    if (this.startPromise !== null) {
      await this.startPromise;
      return;
    }
    this.startPromise = (async () => {
      try {
        const srv: socket.TCPSocketServer = socket.constructTCPSocketServerInstance();
        await srv.listen({ address: '0.0.0.0', port: 0, family: 1 });
        const addr: socket.NetAddress = await srv.getLocalAddress();
        this.server = srv;
        this.port = addr.port !== undefined ? addr.port : 0;
        this.started = this.port > 0;
        this.lastError = this.started ? '' : '获取代理监听端口失败';

        srv.on('error', (err: BusinessError) => {
          this.lastError = '代理监听异常: ' + formatBizErr(err);
          if (this.server === srv) {
            this.started = false;
            this.port = 0;
            this.server = null;
          }
          try {
            void srv.close().catch(() => {});
          } catch (_ce) {
          }
        });

        srv.on('connect', (conn: socket.TCPSocketConnection) => {
          // 强引用活跃连接，防止鸿蒙 ArkTS GC 提前回收导致收不到 on('message')
          this.activeConns.add(conn);
          let dead: boolean = false;
          let handled: boolean = false;
          let reqBuf: string = '';
          let cancelFn: (() => void) | null = null;
          const dec: util.TextDecoder = util.TextDecoder.create('utf-8');

          const markDead = (): void => {
            dead = true;
            this.activeConns.delete(conn);
            if (cancelFn !== null) {
              const f: () => void = cancelFn;
              cancelFn = null;
              try {
                f();
              } catch (_e) {
              }
            }
          };

          conn.on('close', () => { markDead(); });
          conn.on('error', () => { markDead(); });
          conn.on('message', (info: socket.SocketMessageInfo) => {
            if (dead || handled) {
              return;
            }
            try {
              reqBuf += dec.decodeToString(new Uint8Array(info.message));
            } catch (_de) {
              return;
            }
            const sepCrlf: number = reqBuf.indexOf('\r\n\r\n');
            const sepLf: number = sepCrlf < 0 ? reqBuf.indexOf('\n\n') : -1;
            const sep: number = sepCrlf >= 0 ? sepCrlf : sepLf;
            if (sep >= 0) {
              handled = true;
              const head: string = reqBuf.substring(0, sep);
              reqBuf = '';
              void this.handleRequest(
                conn,
                head,
                () => dead,
                (fn: (() => void) | null) => { cancelFn = fn; }
              ).finally(() => {
                if (!dead) {
                  markDead();
                  try {
                    void conn.close().catch(() => {});
                  } catch (_ce) {
                  }
                }
              });
            } else if (reqBuf.length > 32768) {
              handled = true;
              markDead();
              try {
                void conn.close().catch(() => {});
              } catch (_ce) {
              }
            }
          });
        });
      } catch (e) {
        this.lastError = '代理启动失败: ' + formatBizErr(e);
        this.started = false;
        this.port = 0;
        this.server = null;
      } finally {
        this.startPromise = null;
      }
    })();
    await this.startPromise;
  }
}
