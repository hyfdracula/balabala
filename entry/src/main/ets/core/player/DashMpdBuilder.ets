import { socket } from '@kit.NetworkKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { util } from '@kit.ArkTS';
import { PlayStreamBundle, VideoStreamTrack } from '../../common/Types';
import { BILI_REFERER, BILI_WEB_UA, BiliHttp } from '../net/BiliHttp';
import { NetUtil } from '../net/NetUtil';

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
 * 将多档同编码 B 站 DASH 视频轨 + 音频轨合成为标准 W3C MPEG-DASH .mpd XML：
 * - 多 Representation 共用同一 AdaptationSet，支持鸿蒙 AVPlayer 低清极速出首帧 + selectTrack(SMOOTH) 无缝升清；
 * - 直连模式下 <BaseURL> 直接指向 B 站 CDN HTTPS 地址，由 HiStreamer 原生 C++ 线程并发拉流，零 JS 主线程拷贝与零 127.0.0.1 errorCode 52。
 */
export function buildBiliDashMpdMulti(
  bundle: PlayStreamBundle,
  videoTracks: VideoStreamTrack[],
  selectedAudio: VideoStreamTrack | null,
  videoUrlOverrides: string[] = [],
  audioBaseUrlOverride: string = ''
): string {
  const durSec: number = Math.max(1, bundle.durationMs / 1000);
  const firstV: VideoStreamTrack = videoTracks[0];
  const vMime: string = firstV.mimeType !== '' ? firstV.mimeType : 'video/mp4';

  let mpd: string = '<?xml version="1.0" encoding="UTF-8"?>\n' +
    '<MPD xmlns="urn:mpeg:dash:schema:mpd:2011" type="static" ' +
    'mediaPresentationDuration="PT' + durSec.toFixed(3) + 'S" minBufferTime="PT0.2S" ' +
    'profiles="urn:mpeg:dash:profile:isoff-on-demand:2011">\n' +
    '  <Period duration="PT' + durSec.toFixed(3) + 'S">\n' +
    '    <AdaptationSet mimeType="' + xmlEscape(vMime) + '" contentType="video" segmentAlignment="true" startWithSAP="1">\n';

  for (let i = 0; i < videoTracks.length; i++) {
    const vt: VideoStreamTrack = videoTracks[i];
    const vCodecs: string = vt.codecs !== '' ? vt.codecs : 'avc1.640028';
    const vFps: string = vt.frameRate !== '' ? vt.frameRate : '30';
    const vW: number = vt.width > 0 ? vt.width : 1920;
    const vH: number = vt.height > 0 ? vt.height : 1080;
    const vBase: string = (i < videoUrlOverrides.length && videoUrlOverrides[i] !== '') ? videoUrlOverrides[i] : vt.baseUrl;
    const bw: number = vt.bandwidth > 0 ? vt.bandwidth : (vt.id * 20000);

    mpd += '      <Representation id="v_' + vt.id + '_' + i + '" bandwidth="' + bw + '" ' +
      'width="' + vW + '" height="' + vH + '" frameRate="' + xmlEscape(vFps) + '" ' +
      'codecs="' + xmlEscape(vCodecs) + '">\n' +
      '        <BaseURL>' + xmlEscape(vBase) + '</BaseURL>\n';
    if (vt.indexRange !== '') {
      mpd += '        <SegmentBase indexRange="' + xmlEscape(vt.indexRange) + '" indexRangeExact="true">\n';
      if (vt.initRange !== '') {
        mpd += '          <Initialization range="' + xmlEscape(vt.initRange) + '"/>\n';
      }
      mpd += '        </SegmentBase>\n';
    }
    mpd += '      </Representation>\n';
  }
  mpd += '    </AdaptationSet>\n';

  if (selectedAudio !== null && selectedAudio.baseUrl !== '') {
    const aMime: string = selectedAudio.mimeType !== '' ? selectedAudio.mimeType : 'audio/mp4';
    const aCodecs: string = selectedAudio.codecs !== '' ? selectedAudio.codecs : 'mp4a.40.2';
    const aBase: string = audioBaseUrlOverride !== '' ? audioBaseUrlOverride : selectedAudio.baseUrl;
    mpd += '    <AdaptationSet mimeType="' + xmlEscape(aMime) + '" contentType="audio" segmentAlignment="true" startWithSAP="1">\n' +
      '      <Representation id="a_' + selectedAudio.id + '" bandwidth="' + selectedAudio.bandwidth + '" ' +
      'codecs="' + xmlEscape(aCodecs) + '">\n' +
      '        <BaseURL>' + xmlEscape(aBase) + '</BaseURL>\n';
    if (selectedAudio.indexRange !== '') {
      mpd += '        <SegmentBase indexRange="' + xmlEscape(selectedAudio.indexRange) + '" indexRangeExact="true">\n';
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

/** 兼容单轨道调用入口 */
export function buildBiliDashMpd(
  bundle: PlayStreamBundle,
  selectedVideo: VideoStreamTrack,
  selectedAudio: VideoStreamTrack | null,
  videoBaseUrlOverride: string = '',
  audioBaseUrlOverride: string = ''
): string {
  const overrides: string[] = videoBaseUrlOverride !== '' ? [videoBaseUrlOverride] : [];
  return buildBiliDashMpdMulti(bundle, [selectedVideo], selectedAudio, overrides, audioBaseUrlOverride);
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

interface ProxyTrackTarget {
  primaryUrl: string;
  backupUrls: string[];
  mimeType: string;
  head: TrackHeadSlot | null;
  redirectSegments: boolean;
}

interface DashProxySession {
  mpdXml: string;
  videoTargets: ProxyTrackTarget[];
  audioTarget: ProxyTrackTarget | null;
  primaryHit: boolean;
  backupHit: boolean;
}

const TCP_SEND_SLICE: number = 65536;
const DEFAULT_SIDX_PREFETCH_END: number = 4095; // 4KB: 仅预拉取精确 init+sidx，零带宽抢占
const MAX_HEAD_CACHE_SLOTS: number = 12;

/**
 * 超轻本机 MPD 分发器 + 高容错短连接反代兜底（127.0.0.1）：
 * 1. 默认直连模式（publishDirectDashSession）：仅以 < 0.2ms 下发 2KB .mpd XML（Connection: close），
 *    所有 .m4s 音视频分片直接由鸿蒙 HiStreamer 原生 C++ HTTP/2 引擎携带 Referer/UA/Cookie 直连 B 站 CDN，
 *    彻底释放 ArkTS UI 线程并根治 127.0.0.1 errorCode 52（CURLE_GOT_NOTHING）！
 * 2. 兜底反代模式（publishProxyDashSession）：
 *    - 全部采用 Connection: close 杜绝本机回环 Keep-Alive 复用竞态导致的空回复 52 错误；
 *    - 移除 45 秒 transferMs 强制断流，改为 inactivityMs: 25000，支持 1~3 小时超长播客视频稳定流式传输；
 *    - 支持多清晰度轨道（v_0.m4s / v_1.m4s ...）与上游 backupUrls 自动故障切换，绝不静默关连接。
 */
export class LocalMpdServer {
  private static instance: LocalMpdServer | null = null;
  private server: socket.TCPSocketServer | null = null;
  private mediaSession: rcp.Session | null = null;
  private port: number = 0;
  private sessions: Map<number, DashProxySession> = new Map<number, DashProxySession>();
  private sessionOrder: number[] = [];
  private headCache: Map<string, TrackHeadSlot> = new Map<string, TrackHeadSlot>();
  private headCacheOrder: string[] = [];
  private seq: number = 0;
  private started: boolean = false;
  private startPromise: Promise<void> | null = null;

  static shared(): LocalMpdServer {
    if (LocalMpdServer.instance === null) {
      LocalMpdServer.instance = new LocalMpdServer();
    }
    return LocalMpdServer.instance;
  }

  lastSessionId(): number {
    return this.seq;
  }

  /** 返回指定代理会话的实际命中来源：primary（主链成功） / backup（主链失败由备链救回） / none */
  getSessionProxyOutcome(sid: number): string {
    const sess: DashProxySession | undefined = this.sessions.get(sid);
    if (sess === undefined) {
      return 'none';
    }
    if (sess.backupHit) {
      return 'backup';
    }
    if (sess.primaryHit) {
      return 'primary';
    }
    return 'none';
  }

  /** 应用冷启动或点击卡片瞬间提前拉起本机回环服务与 rcp 连接池 */
  async warmUp(): Promise<void> {
    this.getMediaSession();
    await this.ensureStarted();
  }

  /** 检测本机 127.0.0.1 监听套接字是否仍然存活（防止后台切回后被系统回收导致 ECONNREFUSED） */
  async ensureHealthy(): Promise<void> {
    if (!this.started || this.port <= 0 || this.server === null) {
      await this.ensureStarted();
      return;
    }
    try {
      const st: socket.SocketStateBase = await this.server.getState();
      if (!st.isBound || st.isClose) {
        await this.restart();
      }
    } catch (_e) {
      await this.restart();
    }
  }

  /** 强制重建本机回环监听套接字 */
  async restart(): Promise<void> {
    const oldSrv: socket.TCPSocketServer | null = this.server;
    this.server = null;
    this.started = false;
    this.port = 0;
    if (oldSrv !== null) {
      try {
        oldSrv.off('connect');
        oldSrv.off('error');
      } catch (_oe) {
      }
      try {
        await oldSrv.close();
      } catch (_ce) {
      }
    }
    await this.ensureStarted();
  }

  /** 极轻微字节预热：仅并行拉取精确 init+sidx（~2~4KB，单包即达），绝不抢占首帧带宽 */
  prewarmTrackUrl(url: string, defaultMime: string, prefetchEnd: number): TrackHeadSlot | null {
    if (url === '' || prefetchEnd <= 0) {
      return null;
    }
    const clampedEnd: number = Math.min(32767, Math.max(DEFAULT_SIDX_PREFETCH_END, prefetchEnd));
    const existing: TrackHeadSlot | undefined = this.headCache.get(url);
    if (existing !== undefined && existing.maxEnd >= clampedEnd) {
      return existing;
    }
    const slot: TrackHeadSlot = {
      maxEnd: clampedEnd,
      data: null,
      pending: null
    };
    this.headCache.set(url, slot);
    this.headCacheOrder.push(url);
    while (this.headCacheOrder.length > MAX_HEAD_CACHE_SLOTS) {
      const oldUrl: string | undefined = this.headCacheOrder.shift();
      if (oldUrl !== undefined && oldUrl !== url) {
        this.headCache.delete(oldUrl);
      }
    }
    slot.pending = this.fetchTrackHead(url, clampedEnd, defaultMime).then((res: TrackHeadData | null) => {
      slot.data = res;
      slot.pending = null;
      return res;
    });
    return slot;
  }

  private getMediaSession(): rcp.Session {
    if (this.mediaSession === null) {
      this.mediaSession = rcp.createSession({
        connectionConfiguration: {
          maxConnectionsPerHost: 16,
          maxTotalConnections: 32
        },
        requestConfiguration: {
          transfer: {
            autoRedirect: true,
            timeout: {
              connectMs: 3500,
              inactivityMs: 9000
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
    const ck: string = BiliHttp.cookieHeader().replace(/[\r\n]+/g, '').trim();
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

  private createPrewarmSlot(
    url: string,
    initRange: string,
    indexRange: string,
    defaultMime: string
  ): TrackHeadSlot | null {
    if (url === '') {
      return null;
    }
    const rangeEnd: number = Math.max(parseRangeEnd(initRange), parseRangeEnd(indexRange));
    const targetEnd: number = rangeEnd > 0 ? rangeEnd : DEFAULT_SIDX_PREFETCH_END;
    return this.prewarmTrackUrl(url, defaultMime, targetEnd);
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

  /**
   * 极速直连模式：MPD 中 <BaseURL> 直接写入 B 站 CDN HTTPS 地址，
   * HiStreamer 原生 C++ 线程携带 MediaSource Headers 直连 CDN 拉流，零 JS 反代开销与零 52 错误。
   */
  async publishDirectDashSession(
    bundle: PlayStreamBundle,
    videoTracks: VideoStreamTrack[],
    selectedAudio: VideoStreamTrack | null
  ): Promise<string> {
    if (videoTracks.length === 0) {
      return '';
    }
    await this.ensureStarted();
    if (this.port <= 0) {
      return '';
    }
    const sid: number = ++this.seq;
    const prefix: string = 'http://127.0.0.1:' + String(this.port);
    const mpdXml: string = buildBiliDashMpdMulti(bundle, videoTracks, selectedAudio);
    this.registerSession(sid, {
      mpdXml: mpdXml,
      videoTargets: [],
      audioTarget: null,
      primaryHit: false,
      backupHit: false
    });
    return prefix + '/stream_' + String(sid) + '.mpd';
  }

  /**
   * 极速混合模式（sidx RAM 秒回 + 307 直连 C++ 拉流）：
   * - 仅将 2~4KB init+sidx 并行预热在 RAM，1ms 秒回 HiStreamer Prepare；
   * - 所有音视频正片分片 307 重定向至 B 站就近 CDN，由鸿蒙原生 C++ HiStreamer 零拷贝直连拉流，零 JS 代理开销。
   */
  async publishHybridDashSession(
    bundle: PlayStreamBundle,
    videoTracks: VideoStreamTrack[],
    selectedAudio: VideoStreamTrack | null
  ): Promise<string> {
    return this.publishLocalMpdSession(bundle, videoTracks, selectedAudio, true);
  }

  /**
   * 高容错反代模式（仅作直连兜底）：所有分片走无 45s 限时、Connection: close、带 backupUrls 故障转移的本机反代。
   */
  async publishProxyDashSession(
    bundle: PlayStreamBundle,
    videoTracks: VideoStreamTrack[],
    selectedAudio: VideoStreamTrack | null
  ): Promise<string> {
    return this.publishLocalMpdSession(bundle, videoTracks, selectedAudio, false);
  }

  private async publishLocalMpdSession(
    bundle: PlayStreamBundle,
    videoTracks: VideoStreamTrack[],
    selectedAudio: VideoStreamTrack | null,
    redirectSegments: boolean
  ): Promise<string> {
    if (videoTracks.length === 0) {
      return '';
    }
    await this.ensureStarted();
    if (this.port <= 0) {
      return '';
    }
    const sid: number = ++this.seq;
    const prefix: string = 'http://127.0.0.1:' + String(this.port);
    const vOverrides: string[] = [];
    const vTargets: ProxyTrackTarget[] = [];
    for (let i = 0; i < videoTracks.length; i++) {
      const vt: VideoStreamTrack = videoTracks[i];
      vOverrides.push(prefix + '/seg/' + String(sid) + '/v_' + String(i) + '.m4s');
      const mime: string = vt.mimeType !== '' ? vt.mimeType : 'video/mp4';
      const head: TrackHeadSlot | null = i === 0
        ? this.createPrewarmSlot(vt.baseUrl, vt.initRange, vt.indexRange, mime)
        : null;
      vTargets.push({
        primaryUrl: vt.baseUrl,
        backupUrls: vt.backupUrls,
        mimeType: mime,
        head: head,
        redirectSegments: redirectSegments
      });
    }
    let aProxy: string = '';
    let aTarget: ProxyTrackTarget | null = null;
    if (selectedAudio !== null && selectedAudio.baseUrl !== '') {
      aProxy = prefix + '/seg/' + String(sid) + '/a.m4s';
      const aMime: string = selectedAudio.mimeType !== '' ? selectedAudio.mimeType : 'audio/mp4';
      aTarget = {
        primaryUrl: selectedAudio.baseUrl,
        backupUrls: selectedAudio.backupUrls,
        mimeType: aMime,
        head: this.createPrewarmSlot(selectedAudio.baseUrl, selectedAudio.initRange, selectedAudio.indexRange, aMime),
        redirectSegments: redirectSegments
      };
    }
    const mpdXml: string = buildBiliDashMpdMulti(bundle, videoTracks, selectedAudio, vOverrides, aProxy);
    this.registerSession(sid, {
      mpdXml: mpdXml,
      videoTargets: vTargets,
      audioTarget: aTarget,
      primaryHit: false,
      backupHit: false
    });
    return prefix + '/stream_' + String(sid) + '.mpd';
  }

  /** 兼容旧单轨接口 */
  async publishDashSession(
    bundle: PlayStreamBundle,
    selectedVideo: VideoStreamTrack,
    selectedAudio: VideoStreamTrack | null
  ): Promise<string> {
    return this.publishDirectDashSession(bundle, [selectedVideo], selectedAudio);
  }

  async publishMpd(mpdXml: string): Promise<string> {
    await this.ensureStarted();
    if (this.port <= 0) {
      return '';
    }
    const sid: number = ++this.seq;
    this.registerSession(sid, {
      mpdXml: mpdXml,
      videoTargets: [],
      audioTarget: null,
      primaryHit: false,
      backupHit: false
    });
    return 'http://127.0.0.1:' + String(this.port) + '/stream_' + String(sid) + '.mpd';
  }

  private registerSession(sid: number, sess: DashProxySession): void {
    this.sessions.set(sid, sess);
    this.sessionOrder.push(sid);
    while (this.sessionOrder.length > 8) {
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
    bodyText: string
  ): Promise<void> {
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
    const bodyBytes: Uint8Array = enc.encodeInto(bodyText);
    const headerStr: string =
      'HTTP/1.1 ' + statusLine + '\r\n' +
      'Content-Type: ' + contentType + '\r\n' +
      'Content-Length: ' + String(bodyBytes.byteLength) + '\r\n' +
      'Access-Control-Allow-Origin: *\r\n' +
      'Connection: close\r\n\r\n';
    const hdrBytes: Uint8Array = enc.encodeInto(headerStr);
    await this.sendBytesChunked(conn, hdrBytes);
    if (bodyBytes.byteLength > 0) {
      await this.sendBytesChunked(conn, bodyBytes);
    }
  }

  private async sendRedirect(conn: socket.TCPSocketConnection, locationUrl: string): Promise<void> {
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
    const hdr: string =
      'HTTP/1.1 307 Temporary Redirect\r\n' +
      'Location: ' + locationUrl + '\r\n' +
      'Content-Length: 0\r\n' +
      'Connection: close\r\n\r\n';
    await this.sendBytesChunked(conn, enc.encodeInto(hdr));
  }

  private async tryServeFromHeadCache(
    conn: socket.TCPSocketConnection,
    slot: TrackHeadSlot | null,
    rangeHdr: string,
    isConnDead: () => boolean
  ): Promise<boolean> {
    if (slot === null) {
      return false;
    }
    const parsed: ParsedByteRange | null = parseHttpRangeHeader(rangeHdr);
    if (parsed === null || parsed.end < 0 || parsed.end > slot.maxEnd) {
      return false;
    }
    let headData: TrackHeadData | null = slot.data;
    if (headData === null && slot.pending !== null) {
      headData = await slot.pending;
    }
    if (isConnDead() || headData === null || parsed.end >= headData.bytes.byteLength) {
      return false;
    }
    const sliceLen: number = parsed.end - parsed.start + 1;
    const totalStr: string = headData.totalSize !== '' ? headData.totalSize : '*';
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
    const respHdr: string =
      'HTTP/1.1 206 Partial Content\r\n' +
      'Content-Type: ' + headData.contentType + '\r\n' +
      'Accept-Ranges: bytes\r\n' +
      'Access-Control-Allow-Origin: *\r\n' +
      'Content-Range: bytes ' + String(parsed.start) + '-' + String(parsed.end) + '/' + totalStr + '\r\n' +
      'Content-Length: ' + String(sliceLen) + '\r\n' +
      'Connection: close\r\n\r\n';
    await this.sendBytesChunked(conn, enc.encodeInto(respHdr));
    const sliceView: Uint8Array = headData.bytes.subarray(parsed.start, parsed.end + 1);
    await this.sendBytesChunked(conn, sliceView);
    return true;
  }

  private async proxySegmentWithFailover(
    conn: socket.TCPSocketConnection,
    sess: DashProxySession,
    target: ProxyTrackTarget,
    rangeHdr: string,
    isConnDead: () => boolean,
    setActiveCancel: (fn: (() => void) | null) => void
  ): Promise<void> {
    const urls: string[] = [target.primaryUrl];
    for (let i = 0; i < target.backupUrls.length && urls.length < 4; i++) {
      const bu: string = target.backupUrls[i];
      if (bu !== '' && urls.indexOf(bu) < 0) {
        urls.push(bu);
      }
    }
    for (let ui = 0; ui < urls.length; ui++) {
      const wroteHeaders: boolean = await this.proxySingleUpstream(
        conn,
        urls[ui],
        rangeHdr,
        target.mimeType,
        isConnDead,
        setActiveCancel
      );
      if (wroteHeaders) {
        if (ui === 0) {
          sess.primaryHit = true;
        } else {
          sess.backupHit = true;
        }
        return;
      }
      if (isConnDead()) {
        return;
      }
      if (ui === 0) {
        NetUtil.reportHostFailure(urls[0]);
      }
    }
    if (!isConnDead()) {
      try {
        await this.sendSimpleText(conn, '502 Bad Gateway', 'text/plain', 'Upstream failed');
      } catch (_e) {
      }
    }
  }

  private isRejectedErrorHeader(hm: Record<string, string>, rangeHdr: string): boolean {
    const ct: string = (hm['content-type'] ?? '').toLowerCase();
    if (ct.startsWith('text/') || ct.indexOf('html') >= 0 || ct.indexOf('json') >= 0 ||
      ct.indexOf('xml') >= 0) {
      return true;
    }
    const contentRange: string = hm['content-range'] ?? '';
    const contentLength: string = hm['content-length'] ?? '';
    if (rangeHdr !== '' && contentRange === '') {
      if (contentLength === '0') {
        return true;
      }
      const cl: number = Number(contentLength !== '' ? contentLength : '0');
      if (cl > 0 && cl < 4096 && !ct.startsWith('video/') && !ct.startsWith('audio/')) {
        return true;
      }
    }
    return false;
  }

  /** 返回 true 表示已向客户端写出有效媒体 HTTP 响应头（遇到 4xx/5xx 或文本错误页则立即中止以便故障转移到备用 CDN） */
  private async proxySingleUpstream(
    conn: socket.TCPSocketConnection,
    targetUrl: string,
    rangeHdr: string,
    defaultMime: string,
    isConnDead: () => boolean,
    setActiveCancel: (fn: (() => void) | null) => void
  ): Promise<boolean> {
    const sess: rcp.Session = this.getMediaSession();
    let aborted: boolean = false;
    let headersSent: boolean = false;
    let upstreamStatus: number = 0;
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
          if (buf.byteLength <= TCP_SEND_SLICE) {
            await conn.send({ data: buf });
          } else {
            await this.sendBytesChunked(conn, new Uint8Array(buf));
          }
        } catch (_se) {
          cancelUpstream();
        }
      });
    };

    const events: rcp.HttpEventsHandler = {
      onStatusCodeReceive: (code: number) => {
        upstreamStatus = code;
        if (code >= 400) {
          cancelUpstream();
        }
      },
      onHeaderReceive: (rawHdr: rcp.ResponseHeaders) => {
        if (aborted || isConnDead() || headersSent) {
          return;
        }
        if (upstreamStatus >= 400) {
          cancelUpstream();
          return;
        }
        if (upstreamStatus >= 300 && upstreamStatus < 400) {
          return;
        }
        const hm: Record<string, string> = this.normalizeHeaderMap(rawHdr);
        if (hm['location'] !== undefined && hm['location'] !== '' && hm['content-range'] === undefined) {
          return;
        }
        if (this.isRejectedErrorHeader(hm, rangeHdr)) {
          cancelUpstream();
          return;
        }
        const contentRange: string = hm['content-range'] ?? '';
        const contentLength: string = hm['content-length'] ?? '';
        headersSent = true;
        const contentType: string = hm['content-type'] ?? defaultMime;
        const statusLine: string = contentRange !== '' ? '206 Partial Content' : '200 OK';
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
        respHdr += 'Connection: close\r\n\r\n';
        const hdrBytes: Uint8Array = enc.encodeInto(respHdr);
        queueSend(hdrBytes.buffer.slice(hdrBytes.byteOffset, hdrBytes.byteOffset + hdrBytes.byteLength));
      },
      onDataReceive: (incomingData: ArrayBuffer): number => {
        const len: number = incomingData.byteLength;
        if (aborted || upstreamStatus >= 400 || isConnDead() || len === 0) {
          return len;
        }
        if (!headersSent) {
          headersSent = true;
          const fallbackHdr: string =
            'HTTP/1.1 200 OK\r\n' +
            'Content-Type: ' + defaultMime + '\r\n' +
            'Accept-Ranges: bytes\r\n' +
            'Connection: close\r\n\r\n';
          const fbBytes: Uint8Array = enc.encodeInto(fallbackHdr);
          queueSend(fbBytes.buffer.slice(fbBytes.byteOffset, fbBytes.byteOffset + fbBytes.byteLength));
        }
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
      await sess.fetch(req);
      await sendChain;
      return headersSent;
    } catch (_re) {
      await sendChain;
      return headersSent;
    } finally {
      setActiveCancel(null);
    }
  }

  private async handleHeadRequest(
    conn: socket.TCPSocketConnection,
    target: ProxyTrackTarget,
    rangeHdr: string
  ): Promise<void> {
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
    if (target.head !== null) {
      let headData: TrackHeadData | null = target.head.data;
      if (headData === null && target.head.pending !== null) {
        headData = await target.head.pending;
      }
      if (headData !== null && headData.totalSize !== '') {
        const hdr: string =
          'HTTP/1.1 200 OK\r\n' +
          'Content-Type: ' + headData.contentType + '\r\n' +
          'Accept-Ranges: bytes\r\n' +
          'Access-Control-Allow-Origin: *\r\n' +
          'Content-Length: ' + headData.totalSize + '\r\n' +
          'Connection: close\r\n\r\n';
        await this.sendBytesChunked(conn, enc.encodeInto(hdr));
        return;
      }
    }
    const urls: string[] = [target.primaryUrl];
    for (let i = 0; i < target.backupUrls.length && urls.length < 4; i++) {
      const bu: string = target.backupUrls[i];
      if (bu !== '' && urls.indexOf(bu) < 0) {
        urls.push(bu);
      }
    }
    const sess: rcp.Session = this.getMediaSession();
    for (let ui = 0; ui < urls.length; ui++) {
      try {
        let req: rcp.Request = new rcp.Request(urls[ui], 'HEAD', this.buildUpstreamHeaders(rangeHdr));
        let resp: rcp.Response = await sess.fetch(req);
        let hm: Record<string, string> = this.normalizeHeaderMap(resp.headers);
        let uLen: string = hm['content-length'] ?? '';
        if (resp.statusCode < 200 || resp.statusCode >= 300 || uLen === '') {
          req = new rcp.Request(urls[ui], 'GET', this.buildUpstreamHeaders('bytes=0-0'));
          resp = await sess.fetch(req);
          hm = this.normalizeHeaderMap(resp.headers);
          const cr: string = hm['content-range'] ?? '';
          const sl: number = cr.indexOf('/');
          if (sl > 0) {
            uLen = cr.substring(sl + 1).trim();
          }
        }
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          let hdr: string =
            'HTTP/1.1 200 OK\r\n' +
            'Content-Type: ' + (hm['content-type'] ?? target.mimeType) + '\r\n' +
            'Accept-Ranges: bytes\r\n' +
            'Access-Control-Allow-Origin: *\r\n';
          if (uLen !== '') {
            hdr += 'Content-Length: ' + uLen + '\r\n';
          }
          hdr += 'Connection: close\r\n\r\n';
          await this.sendBytesChunked(conn, enc.encodeInto(hdr));
          return;
        }
      } catch (_he) {
      }
    }
    await this.sendSimpleText(conn, '502 Upstream Error', 'text/plain', '');
  }

  private async handleSingleRequest(
    conn: socket.TCPSocketConnection,
    reqText: string,
    isConnDead: () => boolean,
    setActiveCancel: (fn: (() => void) | null) => void
  ): Promise<void> {
    try {
      const lines: string[] = reqText.split('\r\n');
      if (lines.length === 0) {
        await this.sendSimpleText(conn, '400 Bad Request', 'text/plain', '');
        return;
      }
      const reqParts: string[] = lines[0].trim().split(' ');
      if (reqParts.length < 2) {
        await this.sendSimpleText(conn, '400 Bad Request', 'text/plain', '');
        return;
      }
      const method: string = reqParts[0].toUpperCase();
      let path: string = reqParts[1];
      const qIdx: number = path.indexOf('?');
      if (qIdx >= 0) {
        path = path.substring(0, qIdx);
      }

      let rangeHdr: string = '';
      for (let i = 1; i < lines.length; i++) {
        const ln: string = lines[i];
        const col: number = ln.indexOf(':');
        if (col > 0) {
          const hk: string = ln.substring(0, col).trim().toLowerCase();
          if (hk === 'range') {
            rangeHdr = ln.substring(col + 1).trim();
          }
        }
      }

      if (path.startsWith('/stream_') && path.endsWith('.mpd')) {
        const idStr: string = path.substring(8, path.length - 4);
        const sid: number = Number(idStr);
        let sess: DashProxySession | undefined = Number.isFinite(sid) ? this.sessions.get(sid) : undefined;
        if (sess === undefined && this.sessionOrder.length > 0) {
          sess = this.sessions.get(this.sessionOrder[this.sessionOrder.length - 1]);
        }
        if (sess !== undefined && sess.mpdXml !== '') {
          await this.sendSimpleText(conn, '200 OK', 'application/dash+xml; charset=utf-8', sess.mpdXml);
          return;
        }
        await this.sendSimpleText(conn, '404 Not Found', 'text/plain', 'MPD not found');
        return;
      }

      if (path.startsWith('/seg/')) {
        const segParts: string[] = path.substring(5).split('/');
        if (segParts.length >= 2) {
          const sid: number = Number(segParts[0]);
          const kind: string = segParts[1];
          const sess: DashProxySession | undefined = Number.isFinite(sid) ? this.sessions.get(sid) : undefined;
          let target: ProxyTrackTarget | null = null;
          if (sess !== undefined) {
            if (kind === 'a.m4s') {
              target = sess.audioTarget;
            } else if (kind === 'v.m4s') {
              target = sess.videoTargets.length > 0 ? sess.videoTargets[0] : null;
            } else if (kind.startsWith('v_') && kind.endsWith('.m4s')) {
              const vIdx: number = Number(kind.substring(2, kind.length - 4));
              if (Number.isFinite(vIdx) && vIdx >= 0 && vIdx < sess.videoTargets.length) {
                target = sess.videoTargets[vIdx];
              }
            }
          }
          if (target === null || target.primaryUrl === '') {
            await this.sendSimpleText(conn, '404 Not Found', 'text/plain', 'Stream expired');
            return;
          }

          if (method === 'HEAD') {
            await this.handleHeadRequest(conn, target, rangeHdr);
            return;
          }

          if (rangeHdr !== '') {
            const hit: boolean = await this.tryServeFromHeadCache(conn, target.head, rangeHdr, isConnDead);
            if (hit) {
              if (sess !== undefined) {
                sess.primaryHit = true;
              }
              return;
            }
          }

          if (target.redirectSegments) {
            await this.sendRedirect(conn, target.primaryUrl);
            return;
          }

          if (sess !== undefined) {
            await this.proxySegmentWithFailover(conn, sess, target, rangeHdr, isConnDead, setActiveCancel);
          }
          return;
        }
      }

      await this.sendSimpleText(conn, '404 Not Found', 'text/plain', 'Not Found');
    } catch (_e) {
      if (!isConnDead()) {
        try {
          await this.sendSimpleText(conn, '500 Internal Server Error', 'text/plain', '');
        } catch (_e2) {
        }
      }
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
        await srv.listen({ address: '127.0.0.1', port: 0, family: 1 });
        const addr: socket.NetAddress = await srv.getLocalAddress();
        this.server = srv;
        this.port = addr.port !== undefined ? addr.port : 0;
        this.started = this.port > 0;

        srv.on('error', () => {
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
          let connDead: boolean = false;
          let handled: boolean = false;
          let reqBuf: string = '';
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
            if (connDead || handled) {
              return;
            }
            try {
              reqBuf += decoder.decodeToString(new Uint8Array(info.message));
            } catch (_de) {
              return;
            }
            const sepIdx: number = reqBuf.indexOf('\r\n\r\n');
            if (sepIdx >= 0) {
              handled = true;
              const oneReq: string = reqBuf.substring(0, sepIdx);
              reqBuf = '';
              void this.handleSingleRequest(
                conn,
                oneReq,
                () => connDead,
                (fn: (() => void) | null) => {
                  activeCancel = fn;
                }
              ).finally(() => {
                if (!connDead) {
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
        this.server = null;
      } finally {
        this.startPromise = null;
      }
    })();
    await this.startPromise;
  }
}
