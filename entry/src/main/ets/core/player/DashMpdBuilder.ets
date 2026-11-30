import { socket } from '@kit.NetworkKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { util } from '@kit.ArkTS';
import { PlayStreamBundle, VideoStreamTrack } from '../../common/Types';
import { BILI_REFERER, BILI_WEB_UA, BiliHttp } from '../net/BiliHttp';

function xmlEscape(s: string): string {
  return s.replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&apos;');
}

function parseRangeEnd(rangeStr: string): number {
  if (rangeStr === '') {
    return -1;
  }
  const dashIdx: number = rangeStr.indexOf('-');
  if (dashIdx < 0) {
    return -1;
  }
  const endVal: number = Number(rangeStr.substring(dashIdx + 1).trim());
  return Number.isFinite(endVal) && endVal >= 0 ? Math.floor(endVal) : -1;
}

interface ParsedByteRange {
  start: number;
  end: number;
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

/**
 * 将 B 站 playurl 返回的音视频分离 DASH 轨道合成为标准 W3C MPEG-DASH .mpd XML，
 * 供鸿蒙原生 AVPlayer（HiStreamer）直接硬解 1080P/4K/60 帧音画同步流。
 */
export function buildBiliDashMpd(
  bundle: PlayStreamBundle,
  selectedVideo: VideoStreamTrack,
  selectedAudio: VideoStreamTrack | null,
  videoBaseUrlOverride: string = '',
  audioBaseUrlOverride: string = ''
): string {
  const durSec: number = Math.max(1, bundle.durationMs / 1000);
  const vMime: string = selectedVideo.mimeType !== '' ? selectedVideo.mimeType : 'video/mp4';
  const vCodecs: string = selectedVideo.codecs !== '' ? selectedVideo.codecs : 'avc1.640028';
  const vFps: string = selectedVideo.frameRate !== '' ? selectedVideo.frameRate : '30';
  const vW: number = selectedVideo.width > 0 ? selectedVideo.width : 1920;
  const vH: number = selectedVideo.height > 0 ? selectedVideo.height : 1080;
  const vBase: string = videoBaseUrlOverride !== '' ? videoBaseUrlOverride : selectedVideo.baseUrl;

  let mpd: string = '<?xml version="1.0" encoding="UTF-8"?>\n' +
    '<MPD xmlns="urn:mpeg:dash:schema:mpd:2011" type="static" ' +
    'mediaPresentationDuration="PT' + durSec.toFixed(3) + 'S" minBufferTime="PT1.5S" ' +
    'profiles="urn:mpeg:dash:profile:isoff-on-demand:2011">\n' +
    '  <Period duration="PT' + durSec.toFixed(3) + 'S">\n' +
    '    <AdaptationSet mimeType="' + xmlEscape(vMime) + '" contentType="video" segmentAlignment="true">\n' +
    '      <Representation id="v_' + selectedVideo.id + '" bandwidth="' + selectedVideo.bandwidth + '" ' +
    'width="' + vW + '" height="' + vH + '" frameRate="' + xmlEscape(vFps) + '" ' +
    'codecs="' + xmlEscape(vCodecs) + '">\n' +
    '        <BaseURL>' + xmlEscape(vBase) + '</BaseURL>\n';
  if (selectedVideo.indexRange !== '') {
    mpd += '        <SegmentBase indexRange="' + xmlEscape(selectedVideo.indexRange) + '">\n';
    if (selectedVideo.initRange !== '') {
      mpd += '          <Initialization range="' + xmlEscape(selectedVideo.initRange) + '"/>\n';
    }
    mpd += '        </SegmentBase>\n';
  }
  mpd += '      </Representation>\n    </AdaptationSet>\n';

  if (selectedAudio !== null && selectedAudio.baseUrl !== '') {
    const aMime: string = selectedAudio.mimeType !== '' ? selectedAudio.mimeType : 'audio/mp4';
    const aCodecs: string = selectedAudio.codecs !== '' ? selectedAudio.codecs : 'mp4a.40.2';
    const aBase: string = audioBaseUrlOverride !== '' ? audioBaseUrlOverride : selectedAudio.baseUrl;
    mpd += '    <AdaptationSet mimeType="' + xmlEscape(aMime) + '" contentType="audio" segmentAlignment="true">\n' +
      '      <Representation id="a_' + selectedAudio.id + '" bandwidth="' + selectedAudio.bandwidth + '" ' +
      'codecs="' + xmlEscape(aCodecs) + '">\n' +
      '        <BaseURL>' + xmlEscape(aBase) + '</BaseURL>\n';
    if (selectedAudio.indexRange !== '') {
      mpd += '        <SegmentBase indexRange="' + xmlEscape(selectedAudio.indexRange) + '">\n';
      if (selectedAudio.initRange !== '') {
        mpd += '          <Initialization range="' + xmlEscape(selectedAudio.initRange) + '"/>\n';
      }
      mpd += '        </SegmentBase>\n';
    }
    mpd += '      </Representation>\n    </AdaptationSet>\n';
  }

  mpd += '  </Period>\n</MPD>';
  return mpd;
}

interface TrackHeadData {
  bytes: Uint8Array;
  totalSize: string;
  contentType: string;
}

interface TrackHeadSlot {
  maxEnd: number;
  data: TrackHeadData | null;
  pending: Promise<TrackHeadData | null> | null;
}

interface DashProxySession {
  mpdXml: string;
  videoUrl: string;
  audioUrl: string;
  videoHead: TrackHeadSlot | null;
  audioHead: TrackHeadSlot | null;
}

const TCP_SEND_SLICE: number = 65536;
const MAX_HEAD_PREFETCH_END: number = 131071;

/**
 * 高速连接池 + 预热头缓存 + 零缓冲流式 Keep-Alive 本机回环 MPD + DASH 反代服务器（127.0.0.1）：
 * 1. 独立 rcp.Session 连接池（HTTP/2 + TLS 会话复用）：彻底消除每个 .m4s 分片重复 TCP+TLS 握手开销；
 * 2. 并行预热 initRange + indexRange 内存缓存（仅 1-12 KB）：在 AVPlayer 解析 MPD 期间同步预热音视频双轨道
 *    TLS 连接，并将 HiStreamer 起播阶段的 4 次串行头/索引请求（v init/index + a init/index）降至 < 0.2ms 内存命中；
 * 3. HTTP/1.1 Connection: keep-alive 长连接复用：避免反复 accept 触发鸿蒙 TCPSocketServer 丢包竞态；
 * 4. 媒体分片通过 rcp.HttpEventsHandler.onDataReceive 零缓冲实时透传 Referer/UA/Cookie，断连立刻 cancel 上游。
 */
export class LocalMpdServer {
  private static instance: LocalMpdServer | null = null;
  private server: socket.TCPSocketServer | null = null;
  private mediaSession: rcp.Session | null = null;
  private port: number = 0;
  private sessions: Map<number, DashProxySession> = new Map<number, DashProxySession>();
  private sessionOrder: number[] = [];
  private seq: number = 0;
  private started: boolean = false;

  static shared(): LocalMpdServer {
    if (LocalMpdServer.instance === null) {
      LocalMpdServer.instance = new LocalMpdServer();
    }
    return LocalMpdServer.instance;
  }

  private getMediaSession(): rcp.Session {
    if (this.mediaSession === null) {
      this.mediaSession = rcp.createSession({
        connectionConfiguration: {
          maxConnectionsPerHost: 12,
          maxTotalConnections: 24
        },
        requestConfiguration: {
          transfer: {
            autoRedirect: true,
            timeout: {
              connectMs: 8000,
              transferMs: 45000
            }
          }
        }
      });
    }
    return this.mediaSession;
  }

  private buildUpstreamHeaders(rangeHdr: string): rcp.RequestHeaders {
    const hdrs: rcp.RequestHeaders = {
      'referer': BILI_REFERER,
      'user-agent': BILI_WEB_UA,
      'accept': '*/*'
    };
    const ck: string = BiliHttp.cookieHeader();
    if (ck !== '') {
      hdrs['cookie'] = ck;
    }
    if (rangeHdr !== '') {
      hdrs['range'] = rangeHdr;
    }
    return hdrs;
  }

  private normalizeHeaderMap(raw: rcp.ResponseHeaders | Object): Record<string, string> {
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

  private createPrewarmSlot(url: string, initRange: string, indexRange: string, defaultMime: string): TrackHeadSlot | null {
    if (url === '') {
      return null;
    }
    const maxEnd: number = Math.max(parseRangeEnd(initRange), parseRangeEnd(indexRange));
    if (maxEnd <= 0 || maxEnd > MAX_HEAD_PREFETCH_END) {
      return null;
    }
    const slot: TrackHeadSlot = {
      maxEnd: maxEnd,
      data: null,
      pending: null
    };
    slot.pending = this.fetchTrackHead(url, maxEnd, defaultMime).then((res: TrackHeadData | null) => {
      slot.data = res;
      slot.pending = null;
      return res;
    });
    return slot;
  }

  private async fetchTrackHead(url: string, maxEnd: number, defaultMime: string): Promise<TrackHeadData | null> {
    try {
      const sess: rcp.Session = this.getMediaSession();
      const req: rcp.Request = new rcp.Request(
        url,
        'GET',
        this.buildUpstreamHeaders('bytes=0-' + String(maxEnd))
      );
      const resp: rcp.Response = await sess.fetch(req);
      if ((resp.statusCode === 200 || resp.statusCode === 206) && resp.body !== undefined) {
        const hm: Record<string, string> = this.normalizeHeaderMap(resp.headers);
        const cr: string = hm['content-range'] ?? '';
        let totalSize: string = '';
        const sl: number = cr.indexOf('/');
        if (sl > 0) {
          totalSize = cr.substring(sl + 1).trim();
        } else if (resp.statusCode === 200 && hm['content-length'] !== undefined) {
          totalSize = hm['content-length'];
        }
        return {
          bytes: new Uint8Array(resp.body.slice(0)),
          totalSize: totalSize,
          contentType: hm['content-type'] ?? defaultMime
        };
      }
      return null;
    } catch (_e) {
      return null;
    }
  }

  async publishDashSession(
    bundle: PlayStreamBundle,
    selectedVideo: VideoStreamTrack,
    selectedAudio: VideoStreamTrack | null
  ): Promise<string> {
    await this.ensureStarted();
    if (this.port <= 0) {
      return '';
    }
    const sid: number = ++this.seq;
    const prefix: string = 'http://127.0.0.1:' + String(this.port);
    const vProxy: string = prefix + '/seg/' + String(sid) + '/v.m4s';
    const aProxy: string = (selectedAudio !== null && selectedAudio.baseUrl !== '')
      ? (prefix + '/seg/' + String(sid) + '/a.m4s')
      : '';
    const mpdXml: string = buildBiliDashMpd(bundle, selectedVideo, selectedAudio, vProxy, aProxy);
    const vHead: TrackHeadSlot | null = this.createPrewarmSlot(
      selectedVideo.baseUrl,
      selectedVideo.initRange,
      selectedVideo.indexRange,
      selectedVideo.mimeType !== '' ? selectedVideo.mimeType : 'video/mp4'
    );
    const aHead: TrackHeadSlot | null = selectedAudio !== null
      ? this.createPrewarmSlot(
        selectedAudio.baseUrl,
        selectedAudio.initRange,
        selectedAudio.indexRange,
        selectedAudio.mimeType !== '' ? selectedAudio.mimeType : 'audio/mp4'
      )
      : null;
    this.registerSession(sid, {
      mpdXml: mpdXml,
      videoUrl: selectedVideo.baseUrl,
      audioUrl: selectedAudio !== null ? selectedAudio.baseUrl : '',
      videoHead: vHead,
      audioHead: aHead
    });
    return prefix + '/stream_' + String(sid) + '.mpd';
  }

  async publishMpd(mpdXml: string): Promise<string> {
    await this.ensureStarted();
    if (this.port <= 0) {
      return '';
    }
    const sid: number = ++this.seq;
    this.registerSession(sid, {
      mpdXml: mpdXml,
      videoUrl: '',
      audioUrl: '',
      videoHead: null,
      audioHead: null
    });
    return 'http://127.0.0.1:' + String(this.port) + '/stream_' + String(sid) + '.mpd';
  }

  private registerSession(sid: number, sess: DashProxySession): void {
    this.sessions.set(sid, sess);
    this.sessionOrder.push(sid);
    while (this.sessionOrder.length > 6) {
      const oldId: number | undefined = this.sessionOrder.shift();
      if (oldId !== undefined) {
        this.sessions.delete(oldId);
      }
    }
  }

  private async sendBytesChunked(conn: socket.TCPSocketConnection, data: Uint8Array): Promise<void> {
    let off: number = 0;
    const total: number = data.byteLength;
    while (off < total) {
      const end: number = Math.min(off + TCP_SEND_SLICE, total);
      const sliceBuf: ArrayBuffer = data.buffer.slice(data.byteOffset + off, data.byteOffset + end);
      await conn.send({ data: sliceBuf });
      off = end;
    }
  }

  private async sendSimpleText(
    conn: socket.TCPSocketConnection,
    statusLine: string,
    contentType: string,
    bodyText: string,
    keepAlive: boolean
  ): Promise<boolean> {
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
    const bodyBytes: Uint8Array = enc.encodeInto(bodyText);
    const connHdr: string = keepAlive ? 'Connection: keep-alive\r\nKeep-Alive: timeout=30, max=200\r\n' : 'Connection: close\r\n';
    const headerStr: string =
      'HTTP/1.1 ' + statusLine + '\r\n' +
      'Content-Type: ' + contentType + '\r\n' +
      'Content-Length: ' + String(bodyBytes.byteLength) + '\r\n' +
      'Access-Control-Allow-Origin: *\r\n' +
      connHdr + '\r\n';
    const hdrBytes: Uint8Array = enc.encodeInto(headerStr);
    await this.sendBytesChunked(conn, hdrBytes);
    if (bodyBytes.byteLength > 0) {
      await this.sendBytesChunked(conn, bodyBytes);
    }
    return keepAlive;
  }

  private async tryServeFromHeadCache(
    conn: socket.TCPSocketConnection,
    slot: TrackHeadSlot | null,
    rangeHdr: string,
    wantKeepAlive: boolean,
    isConnDead: () => boolean
  ): Promise<number> {
    // 返回值：1=命中且保持长连接，0=命中但关闭连接，-1=未命中（继续走实时流代理）
    if (slot === null) {
      return -1;
    }
    const parsed: ParsedByteRange | null = parseHttpRangeHeader(rangeHdr);
    if (parsed === null || parsed.end < 0 || parsed.end > slot.maxEnd) {
      return -1;
    }
    let headData: TrackHeadData | null = slot.data;
    if (headData === null && slot.pending !== null) {
      headData = await slot.pending;
    }
    if (isConnDead() || headData === null || parsed.end >= headData.bytes.byteLength) {
      return -1;
    }
    const sliceLen: number = parsed.end - parsed.start + 1;
    const totalStr: string = headData.totalSize !== '' ? headData.totalSize : '*';
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
    const connHdr: string = wantKeepAlive
      ? 'Connection: keep-alive\r\nKeep-Alive: timeout=30, max=200\r\n'
      : 'Connection: close\r\n';
    const respHdr: string =
      'HTTP/1.1 206 Partial Content\r\n' +
      'Content-Type: ' + headData.contentType + '\r\n' +
      'Accept-Ranges: bytes\r\n' +
      'Access-Control-Allow-Origin: *\r\n' +
      'Content-Range: bytes ' + String(parsed.start) + '-' + String(parsed.end) + '/' + totalStr + '\r\n' +
      'Content-Length: ' + String(sliceLen) + '\r\n' +
      connHdr + '\r\n';
    await this.sendBytesChunked(conn, enc.encodeInto(respHdr));
    const sliceView: Uint8Array = headData.bytes.subarray(parsed.start, parsed.end + 1);
    await this.sendBytesChunked(conn, sliceView);
    return wantKeepAlive ? 1 : 0;
  }

  private async proxySegmentStream(
    conn: socket.TCPSocketConnection,
    targetUrl: string,
    rangeHdr: string,
    defaultMime: string,
    wantKeepAlive: boolean,
    isConnDead: () => boolean,
    setActiveCancel: (fn: (() => void) | null) => void
  ): Promise<boolean> {
    const sess: rcp.Session = this.getMediaSession();
    let aborted: boolean = false;
    let headersSent: boolean = false;
    let canKeepAlive: boolean = false;
    let sendChain: Promise<void> = Promise.resolve();
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');

    const req: rcp.Request = new rcp.Request(targetUrl, 'GET', this.buildUpstreamHeaders(rangeHdr));

    const cancelUpstream = (): void => {
      if (aborted) {
        return;
      }
      aborted = true;
      setActiveCancel(null);
      try {
        sess.cancel(req);
      } catch (_ce) {
      }
    };
    setActiveCancel(cancelUpstream);

    const queueSend = (buf: ArrayBuffer): void => {
      if (aborted || isConnDead() || buf.byteLength === 0) {
        return;
      }
      sendChain = sendChain.then(async () => {
        if (aborted || isConnDead()) {
          return;
        }
        try {
          await conn.send({ data: buf });
        } catch (_se) {
          canKeepAlive = false;
          cancelUpstream();
        }
      });
    };

    const events: rcp.HttpEventsHandler = {
      onHeaderReceive: (rawHdr: rcp.ResponseHeaders) => {
        if (aborted || isConnDead() || headersSent) {
          return;
        }
        const hm: Record<string, string> = this.normalizeHeaderMap(rawHdr);
        if (hm['location'] !== undefined && hm['location'] !== '' && hm['content-range'] === undefined) {
          return;
        }
        headersSent = true;
        const contentRange: string = hm['content-range'] ?? '';
        const contentLength: string = hm['content-length'] ?? '';
        const contentType: string = hm['content-type'] ?? defaultMime;
        const statusLine: string = contentRange !== '' ? '206 Partial Content' : '200 OK';
        canKeepAlive = wantKeepAlive && contentLength !== '';
        let respHdr: string =
          'HTTP/1.1 ' + statusLine + '\r\n' +
          'Content-Type: ' + contentType + '\r\n' +
          'Accept-Ranges: bytes\r\n' +
          'Access-Control-Allow-Origin: *\r\n';
        if (contentRange !== '') {
          respHdr += 'Content-Range: ' + contentRange + '\r\n';
        }
        if (contentLength !== '') {
          respHdr += 'Content-Length: ' + contentLength + '\r\n';
        }
        respHdr += canKeepAlive
          ? 'Connection: keep-alive\r\nKeep-Alive: timeout=30, max=200\r\n\r\n'
          : 'Connection: close\r\n\r\n';
        const hdrBytes: Uint8Array = enc.encodeInto(respHdr);
        queueSend(hdrBytes.buffer.slice(hdrBytes.byteOffset, hdrBytes.byteOffset + hdrBytes.byteLength));
      },
      onDataReceive: (incomingData: ArrayBuffer): number => {
        const len: number = incomingData.byteLength;
        if (aborted || isConnDead() || len === 0) {
          return len;
        }
        if (!headersSent) {
          headersSent = true;
          canKeepAlive = false;
          const fallbackHdr: string =
            'HTTP/1.1 200 OK\r\n' +
            'Content-Type: ' + defaultMime + '\r\n' +
            'Accept-Ranges: bytes\r\n' +
            'Connection: close\r\n\r\n';
          const fbBytes: Uint8Array = enc.encodeInto(fallbackHdr);
          queueSend(fbBytes.buffer.slice(fbBytes.byteOffset, fbBytes.byteOffset + fbBytes.byteLength));
        }
        // 复制数据切片防止底层缓冲区被 RCP 立即复用
        queueSend(incomingData.slice(0));
        return len;
      }
    };

    req.configuration = {
      tracing: {
        httpEventsHandler: events
      }
    };

    try {
      const resp: rcp.Response = await sess.fetch(req);
      if (!aborted && !isConnDead() && !headersSent) {
        const st: number = resp.statusCode > 0 ? resp.statusCode : 502;
        await this.sendSimpleText(conn, String(st) + ' Upstream Error', 'text/plain', '', false);
        return false;
      }
      await sendChain;
      return canKeepAlive && !aborted && !isConnDead();
    } catch (_re) {
      if (!aborted && !isConnDead() && !headersSent) {
        try {
          await this.sendSimpleText(conn, '502 Bad Gateway', 'text/plain', '', false);
        } catch (_e2) {
        }
      }
      return false;
    } finally {
      setActiveCancel(null);
    }
  }

  private async handleHeadRequest(
    conn: socket.TCPSocketConnection,
    targetUrl: string,
    headSlot: TrackHeadSlot | null,
    rangeHdr: string,
    defaultMime: string,
    wantKeepAlive: boolean
  ): Promise<boolean> {
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
    // 优先复用预热头缓存中的总长度，0ms 响应 HEAD
    if (headSlot !== null) {
      let headData: TrackHeadData | null = headSlot.data;
      if (headData === null && headSlot.pending !== null) {
        headData = await headSlot.pending;
      }
      if (headData !== null && headData.totalSize !== '') {
        const ka: boolean = wantKeepAlive;
        let hdr: string =
          'HTTP/1.1 200 OK\r\n' +
          'Content-Type: ' + headData.contentType + '\r\n' +
          'Accept-Ranges: bytes\r\n' +
          'Access-Control-Allow-Origin: *\r\n' +
          'Content-Length: ' + headData.totalSize + '\r\n';
        hdr += ka
          ? 'Connection: keep-alive\r\nKeep-Alive: timeout=30, max=200\r\n\r\n'
          : 'Connection: close\r\n\r\n';
        await this.sendBytesChunked(conn, enc.encodeInto(hdr));
        return ka;
      }
    }
    try {
      const sess: rcp.Session = this.getMediaSession();
      let req: rcp.Request = new rcp.Request(targetUrl, 'HEAD', this.buildUpstreamHeaders(rangeHdr));
      let resp: rcp.Response = await sess.fetch(req);
      let hm: Record<string, string> = this.normalizeHeaderMap(resp.headers);
      let uLen: string = hm['content-length'] ?? '';
      if (resp.statusCode < 200 || resp.statusCode >= 300 || uLen === '') {
        req = new rcp.Request(targetUrl, 'GET', this.buildUpstreamHeaders('bytes=0-0'));
        resp = await sess.fetch(req);
        hm = this.normalizeHeaderMap(resp.headers);
        const cr: string = hm['content-range'] ?? '';
        const sl: number = cr.indexOf('/');
        if (sl > 0) {
          uLen = cr.substring(sl + 1).trim();
        }
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return await this.sendSimpleText(conn, '502 Upstream Error', 'text/plain', '', false);
      }
      const ka: boolean = wantKeepAlive && uLen !== '';
      let hdr: string =
        'HTTP/1.1 200 OK\r\n' +
        'Content-Type: ' + (hm['content-type'] ?? defaultMime) + '\r\n' +
        'Accept-Ranges: bytes\r\n' +
        'Access-Control-Allow-Origin: *\r\n';
      if (uLen !== '') {
        hdr += 'Content-Length: ' + uLen + '\r\n';
      }
      hdr += ka
        ? 'Connection: keep-alive\r\nKeep-Alive: timeout=30, max=200\r\n\r\n'
        : 'Connection: close\r\n\r\n';
      await this.sendBytesChunked(conn, enc.encodeInto(hdr));
      return ka;
    } catch (_he) {
      return await this.sendSimpleText(conn, '502 Upstream Error', 'text/plain', '', false);
    }
  }

  private async handleSingleRequest(
    conn: socket.TCPSocketConnection,
    reqText: string,
    isConnDead: () => boolean,
    setActiveCancel: (fn: (() => void) | null) => void
  ): Promise<boolean> {
    try {
      const lines: string[] = reqText.split('\r\n');
      if (lines.length === 0) {
        return false;
      }
      const reqParts: string[] = lines[0].trim().split(' ');
      if (reqParts.length < 2) {
        return false;
      }
      const method: string = reqParts[0].toUpperCase();
      let path: string = reqParts[1];
      const qIdx: number = path.indexOf('?');
      if (qIdx >= 0) {
        path = path.substring(0, qIdx);
      }

      let rangeHdr: string = '';
      let clientClose: boolean = false;
      for (let i = 1; i < lines.length; i++) {
        const ln: string = lines[i];
        const col: number = ln.indexOf(':');
        if (col > 0) {
          const hk: string = ln.substring(0, col).trim().toLowerCase();
          const hv: string = ln.substring(col + 1).trim();
          if (hk === 'range') {
            rangeHdr = hv;
          } else if (hk === 'connection' && hv.toLowerCase().indexOf('close') >= 0) {
            clientClose = true;
          }
        }
      }
      const wantKeepAlive: boolean = !clientClose;

      if (path.startsWith('/stream_') && path.endsWith('.mpd')) {
        const idStr: string = path.substring(8, path.length - 4);
        const sid: number = Number(idStr);
        let sess: DashProxySession | undefined = Number.isFinite(sid) ? this.sessions.get(sid) : undefined;
        if (sess === undefined && this.sessionOrder.length > 0) {
          sess = this.sessions.get(this.sessionOrder[this.sessionOrder.length - 1]);
        }
        if (sess !== undefined && sess.mpdXml !== '') {
          return await this.sendSimpleText(conn, '200 OK', 'application/dash+xml; charset=utf-8', sess.mpdXml, wantKeepAlive);
        }
        return await this.sendSimpleText(conn, '404 Not Found', 'text/plain', 'MPD not found', false);
      }

      if (path.startsWith('/seg/')) {
        const segParts: string[] = path.substring(5).split('/');
        if (segParts.length >= 2) {
          const sid: number = Number(segParts[0]);
          const kind: string = segParts[1];
          const sess: DashProxySession | undefined = Number.isFinite(sid) ? this.sessions.get(sid) : undefined;
          const isAudio: boolean = kind === 'a.m4s';
          const targetUrl: string = sess !== undefined
            ? (isAudio ? sess.audioUrl : sess.videoUrl)
            : '';
          if (targetUrl === '') {
            return await this.sendSimpleText(conn, '404 Not Found', 'text/plain', 'Stream expired', false);
          }
          const defaultMime: string = isAudio ? 'audio/mp4' : 'video/mp4';
          const headSlot: TrackHeadSlot | null = sess !== undefined
            ? (isAudio ? sess.audioHead : sess.videoHead)
            : null;

          if (method === 'HEAD') {
            return await this.handleHeadRequest(conn, targetUrl, headSlot, rangeHdr, defaultMime, wantKeepAlive);
          }

          if (rangeHdr !== '') {
            const hit: number = await this.tryServeFromHeadCache(conn, headSlot, rangeHdr, wantKeepAlive, isConnDead);
            if (hit >= 0) {
              return hit === 1;
            }
          }

          return await this.proxySegmentStream(conn, targetUrl, rangeHdr, defaultMime, wantKeepAlive, isConnDead, setActiveCancel);
        }
      }

      return await this.sendSimpleText(conn, '404 Not Found', 'text/plain', 'Not Found', false);
    } catch (_e) {
      return false;
    }
  }

  private async ensureStarted(): Promise<void> {
    if (this.started && this.port > 0) {
      return;
    }
    try {
      const srv: socket.TCPSocketServer = socket.constructTCPSocketServerInstance();
      await srv.listen({ address: '127.0.0.1', port: 0, family: 1 });
      const addr: socket.NetAddress = await srv.getLocalAddress();
      this.server = srv;
      this.port = addr.port !== undefined ? addr.port : 0;
      this.started = this.port > 0;

      srv.on('connect', (conn: socket.TCPSocketConnection) => {
        let connDead: boolean = false;
        let reqBuf: string = '';
        let reqChain: Promise<void> = Promise.resolve();
        let activeCancel: (() => void) | null = null;
        const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');

        const markDead = (): void => {
          connDead = true;
          if (activeCancel !== null) {
            const fn: () => void = activeCancel;
            activeCancel = null;
            try {
              fn();
            } catch (_e) {
            }
          }
        };

        conn.on('close', () => {
          markDead();
        });
        conn.on('error', () => {
          markDead();
        });

        conn.on('message', (info: socket.SocketMessageInfo) => {
          if (connDead) {
            return;
          }
          try {
            reqBuf += decoder.decodeToString(new Uint8Array(info.message));
          } catch (_de) {
            return;
          }
          let sepIdx: number = reqBuf.indexOf('\r\n\r\n');
          while (sepIdx >= 0) {
            const oneReq: string = reqBuf.substring(0, sepIdx);
            reqBuf = reqBuf.substring(sepIdx + 4);
            sepIdx = reqBuf.indexOf('\r\n\r\n');
            reqChain = reqChain.then(async () => {
              if (connDead) {
                return;
              }
              const keep: boolean = await this.handleSingleRequest(
                conn,
                oneReq,
                () => connDead,
                (fn: (() => void) | null) => {
                  activeCancel = fn;
                }
              );
              if (!keep && !connDead) {
                markDead();
                try {
                  await conn.close();
                } catch (_ce) {
                }
              }
            });
          }
          if (reqBuf.length > 16384) {
            reqBuf = '';
          }
        });
      });
    } catch (_e) {
      this.started = false;
      this.port = 0;
    }
  }
}
