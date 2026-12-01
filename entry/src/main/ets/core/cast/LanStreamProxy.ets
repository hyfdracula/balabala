import { connection, socket } from '@kit.NetworkKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { util } from '@kit.ArkTS';
import { BILI_REFERER, BILI_WEB_UA, BiliHttp } from '../net/BiliHttp';

interface CastMediaEntry {
  url: string;
  backupUrls: string[];
  mimeType: string;
}

const LAN_SEND_CHUNK: number = 65536;

function isPrivateLanIpv4(ip: string): boolean {
  if (ip === '' || ip.indexOf(':') >= 0 || ip === '127.0.0.1' || ip === '0.0.0.0') {
    return false;
  }
  return ip.startsWith('192.168.') || ip.startsWith('10.') ||
    ip.startsWith('172.16.') || ip.startsWith('172.17.') || ip.startsWith('172.18.') ||
    ip.startsWith('172.19.') || ip.startsWith('172.2') || ip.startsWith('172.30.') ||
    ip.startsWith('172.31.');
}

/**
 * 局域网防 403 投屏流媒体代理服务器：
 * - 监听 0.0.0.0 供同 Wi-Fi 下的电视 / 投影仪 / 智慧屏访问 `http://<手机局域网IP>:<port>/cast_X.mp4`；
 * - 转发 B 站 CDN 时自动附加 Referer、User-Agent 与 Cookie，完整透传 HTTP Range (206 Partial Content)，彻底解决电视端直连 B 站 403 问题。
 */
export class LanStreamProxy {
  private static inst: LanStreamProxy | null = null;
  private server: socket.TCPSocketServer | null = null;
  private session: rcp.Session | null = null;
  private port: number = 0;
  private started: boolean = false;
  private seq: number = 0;
  private entries: Map<number, CastMediaEntry> = new Map<number, CastMediaEntry>();
  private order: number[] = [];

  static shared(): LanStreamProxy {
    if (LanStreamProxy.inst === null) {
      LanStreamProxy.inst = new LanStreamProxy();
    }
    return LanStreamProxy.inst;
  }

  /** 获取当前手机 Wi-Fi / 以太网局域网 IPv4 地址 */
  static resolveLanIpv4(): string {
    try {
      const defNet: connection.NetHandle = connection.getDefaultNetSync();
      const props: connection.ConnectionProperties = connection.getConnectionPropertiesSync(defNet);
      const addrs = props.linkAddresses;
      if (addrs !== undefined) {
        for (let i = 0; i < addrs.length; i++) {
          const ip: string = addrs[i].address.address;
          if (isPrivateLanIpv4(ip)) {
            return ip;
          }
        }
        for (let i = 0; i < addrs.length; i++) {
          const ip: string = addrs[i].address.address;
          if (ip !== '' && ip.indexOf(':') < 0 && ip !== '127.0.0.1') {
            return ip;
          }
        }
      }
    } catch (_e) {
    }
    try {
      const allNets: connection.NetHandle[] = connection.getAllNetsSync();
      for (let n = 0; n < allNets.length; n++) {
        const props: connection.ConnectionProperties = connection.getConnectionPropertiesSync(allNets[n]);
        const addrs = props.linkAddresses;
        if (addrs !== undefined) {
          for (let i = 0; i < addrs.length; i++) {
            const ip: string = addrs[i].address.address;
            if (isPrivateLanIpv4(ip)) {
              return ip;
            }
          }
        }
      }
    } catch (_e2) {
    }
    return '';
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
              inactivityMs: 30000
            }
          }
        }
      });
    }
    return this.session;
  }

  private buildHeaders(rangeHdr: string): rcp.RequestHeaders {
    const h: rcp.RequestHeaders = {
      'referer': BILI_REFERER,
      'user-agent': BILI_WEB_UA,
      'accept': '*/*'
    };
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

  /** 注册一个可被电视局域网拉取的防 403 代理地址 */
  async publishMediaUrl(upstreamUrl: string, backupUrls: string[] = [], isHls: boolean = false): Promise<string> {
    if (upstreamUrl === '') {
      return '';
    }
    const lanIp: string = LanStreamProxy.resolveLanIpv4();
    if (lanIp === '') {
      return '';
    }
    await this.ensureStarted();
    if (this.port <= 0) {
      return '';
    }
    const id: number = ++this.seq;
    this.entries.set(id, {
      url: upstreamUrl,
      backupUrls: backupUrls,
      mimeType: isHls ? 'application/vnd.apple.mpegurl' : 'video/mp4'
    });
    this.order.push(id);
    while (this.order.length > 6) {
      const oldId: number | undefined = this.order.shift();
      if (oldId !== undefined) {
        this.entries.delete(oldId);
      }
    }
    const ext: string = isHls ? '.m3u8' : '.mp4';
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

  private async sendText(conn: socket.TCPSocketConnection, status: string, body: string): Promise<void> {
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
    const b: Uint8Array = enc.encodeInto(body);
    const hdr: string =
      'HTTP/1.1 ' + status + '\r\n' +
      'Content-Type: text/plain\r\n' +
      'Content-Length: ' + String(b.byteLength) + '\r\n' +
      'Connection: close\r\n\r\n';
    await this.sendChunked(conn, enc.encodeInto(hdr));
    if (b.byteLength > 0) {
      await this.sendChunked(conn, b);
    }
  }

  private async handleHead(conn: socket.TCPSocketConnection, entry: CastMediaEntry, rangeHdr: string): Promise<void> {
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
    try {
      const sess: rcp.Session = this.getSession();
      const req: rcp.Request = new rcp.Request(entry.url, 'GET', this.buildHeaders(rangeHdr !== '' ? rangeHdr : 'bytes=0-0'));
      const resp: rcp.Response = await sess.fetch(req);
      const hm: Record<string, string> = this.normalizeHeaders(resp.headers);
      let len: string = hm['content-length'] ?? '';
      const cr: string = hm['content-range'] ?? '';
      const sl: number = cr.indexOf('/');
      if (sl > 0) {
        len = cr.substring(sl + 1).trim();
      }
      let hdr: string =
        'HTTP/1.1 200 OK\r\n' +
        'Content-Type: ' + (hm['content-type'] ?? entry.mimeType) + '\r\n' +
        'Accept-Ranges: bytes\r\n' +
        'transferMode.dlna.org: Streaming\r\n' +
        'contentFeatures.dlna.org: DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000\r\n';
      if (len !== '') {
        hdr += 'Content-Length: ' + len + '\r\n';
      }
      hdr += 'Connection: close\r\n\r\n';
      await this.sendChunked(conn, enc.encodeInto(hdr));
    } catch (_e) {
      await this.sendText(conn, '502 Bad Gateway', 'Upstream error');
    }
  }

  private async streamUpstream(
    conn: socket.TCPSocketConnection,
    targetUrl: string,
    rangeHdr: string,
    defaultMime: string,
    isDead: () => boolean,
    setCancel: (fn: (() => void) | null) => void
  ): Promise<boolean> {
    const sess: rcp.Session = this.getSession();
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
    let aborted: boolean = false;
    let headersSent: boolean = false;
    let sendChain: Promise<void> = Promise.resolve();
    const req: rcp.Request = new rcp.Request(targetUrl, 'GET', this.buildHeaders(rangeHdr));

    const cancelNow = (): void => {
      if (aborted) {
        return;
      }
      aborted = true;
      setCancel(null);
      try {
        sess.cancel(req);
      } catch (_ce) {
      }
    };
    setCancel(cancelNow);

    const enqueue = (buf: ArrayBuffer): void => {
      if (aborted || isDead() || buf.byteLength === 0) {
        return;
      }
      const u8: Uint8Array = new Uint8Array(buf);
      sendChain = sendChain.then(async () => {
        if (aborted || isDead()) {
          return;
        }
        try {
          await this.sendChunked(conn, u8);
        } catch (_se) {
          cancelNow();
        }
      });
    };

    const handler: rcp.HttpEventsHandler = {
      onHeaderReceive: (rawHdr: rcp.ResponseHeaders) => {
        if (aborted || isDead() || headersSent) {
          return;
        }
        const hm: Record<string, string> = this.normalizeHeaders(rawHdr);
        if (hm['location'] !== undefined && hm['location'] !== '' && hm['content-range'] === undefined) {
          return;
        }
        headersSent = true;
        const cr: string = hm['content-range'] ?? '';
        const cl: string = hm['content-length'] ?? '';
        const ct: string = hm['content-type'] ?? defaultMime;
        const status: string = cr !== '' ? '206 Partial Content' : '200 OK';
        let resp: string =
          'HTTP/1.1 ' + status + '\r\n' +
          'Content-Type: ' + ct + '\r\n' +
          'Accept-Ranges: bytes\r\n' +
          'transferMode.dlna.org: Streaming\r\n' +
          'contentFeatures.dlna.org: DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000\r\n';
        if (cr !== '') {
          resp += 'Content-Range: ' + cr + '\r\n';
        }
        if (cl !== '') {
          resp += 'Content-Length: ' + cl + '\r\n';
        }
        resp += 'Connection: close\r\n\r\n';
        const hb: Uint8Array = enc.encodeInto(resp);
        enqueue(hb.buffer.slice(hb.byteOffset, hb.byteOffset + hb.byteLength));
      },
      onDataReceive: (data: ArrayBuffer): number => {
        const len: number = data.byteLength;
        if (aborted || isDead() || len === 0) {
          return len;
        }
        if (!headersSent) {
          headersSent = true;
          const fb: Uint8Array = enc.encodeInto(
            'HTTP/1.1 200 OK\r\nContent-Type: ' + defaultMime + '\r\nAccept-Ranges: bytes\r\nConnection: close\r\n\r\n'
          );
          enqueue(fb.buffer.slice(fb.byteOffset, fb.byteOffset + fb.byteLength));
        }
        enqueue(data.slice(0));
        return len;
      }
    };

    req.configuration = { tracing: { httpEventsHandler: handler } };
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

  private async handleRequest(
    conn: socket.TCPSocketConnection,
    reqText: string,
    isDead: () => boolean,
    setCancel: (fn: (() => void) | null) => void
  ): Promise<void> {
    try {
      const lines: string[] = reqText.split('\r\n');
      if (lines.length === 0) {
        await this.sendText(conn, '400 Bad Request', '');
        return;
      }
      const parts: string[] = lines[0].trim().split(' ');
      if (parts.length < 2) {
        await this.sendText(conn, '400 Bad Request', '');
        return;
      }
      const method: string = parts[0].toUpperCase();
      let path: string = parts[1];
      const q: number = path.indexOf('?');
      if (q >= 0) {
        path = path.substring(0, q);
      }
      let rangeHdr: string = '';
      for (let i = 1; i < lines.length; i++) {
        const col: number = lines[i].indexOf(':');
        if (col > 0 && lines[i].substring(0, col).trim().toLowerCase() === 'range') {
          rangeHdr = lines[i].substring(col + 1).trim();
        }
      }
      if (path.startsWith('/cast_')) {
        const dot: number = path.lastIndexOf('.');
        const idStr: string = dot > 6 ? path.substring(6, dot) : path.substring(6);
        const id: number = Number(idStr);
        let entry: CastMediaEntry | undefined = Number.isFinite(id) ? this.entries.get(id) : undefined;
        if (entry === undefined && this.order.length > 0) {
          entry = this.entries.get(this.order[this.order.length - 1]);
        }
        if (entry === undefined) {
          await this.sendText(conn, '404 Not Found', 'Cast stream expired');
          return;
        }
        if (method === 'HEAD') {
          await this.handleHead(conn, entry, rangeHdr);
          return;
        }
        const urls: string[] = [entry.url];
        for (let i = 0; i < entry.backupUrls.length && urls.length < 3; i++) {
          if (entry.backupUrls[i] !== '' && urls.indexOf(entry.backupUrls[i]) < 0) {
            urls.push(entry.backupUrls[i]);
          }
        }
        for (let i = 0; i < urls.length; i++) {
          const ok: boolean = await this.streamUpstream(conn, urls[i], rangeHdr, entry.mimeType, isDead, setCancel);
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
    if (this.started && this.port > 0) {
      return;
    }
    try {
      const srv: socket.TCPSocketServer = socket.constructTCPSocketServerInstance();
      await srv.listen({ address: '0.0.0.0', port: 0, family: 1 });
      const addr: socket.NetAddress = await srv.getLocalAddress();
      this.server = srv;
      this.port = addr.port !== undefined ? addr.port : 0;
      this.started = this.port > 0;

      srv.on('connect', (conn: socket.TCPSocketConnection) => {
        let dead: boolean = false;
        let handled: boolean = false;
        let reqBuf: string = '';
        let cancelFn: (() => void) | null = null;
        const dec: util.TextDecoder = util.TextDecoder.create('utf-8');

        const markDead = (): void => {
          dead = true;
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
          const sep: number = reqBuf.indexOf('\r\n\r\n');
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
    } catch (_e) {
      this.started = false;
      this.port = 0;
    }
  }
}
