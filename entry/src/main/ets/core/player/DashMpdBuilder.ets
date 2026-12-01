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
    'mediaPresentationDuration="PT' + durSec.toFixed(3) + 'S" minBufferTime="PT0.8S" ' +
    'profiles="urn:mpeg:dash:profile:isoff-on-demand:2011">\n' +
    '  <Period duration="PT' + durSec.toFixed(3) + 'S">\n' +
    '    <AdaptationSet mimeType="' + xmlEscape(vMime) + '" contentType="video" segmentAlignment="true">\n';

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
      mpd += '        <SegmentBase indexRange="' + xmlEscape(vt.indexRange) + '">\n';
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
  sidxMaxEnd: number;
  sidxData: TrackHeadData | null;
  sidxPending: Promise<TrackHeadData | null> | null;
  maxEnd: number;
  data: TrackHeadData | null;
  pending: Promise<TrackHeadData | null> | null;
}

interface ProxyTrackTarget {
  primaryUrl: string;
  backupUrls: string[];
  mimeType: string;
  head: TrackHeadSlot | null;
}

interface DashProxySession {
  mpdXml: string;
  videoTargets: ProxyTrackTarget[];
  audioTarget: ProxyTrackTarget | null;
}

const TCP_SEND_SLICE: number = 65536;
const SIDX_BURST_END: number = 12287;              // 12KB: 单 RTT 秒回 ftyp + moov + sidx，彻底避免等待整段首帧阻塞 Prepare
const DEFAULT_VIDEO_PREFETCH_END: number = 229375; // 224KB: 与 sidx 并行拉取首个 2~4 秒视频 GOP
const DEFAULT_AUDIO_PREFETCH_END: number = 65535;  // 64KB: 与 sidx 并行拉取首 4~5 秒音频分片
const MAX_HEAD_CACHE_SLOTS: number = 10;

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

  static shared(): LocalMpdServer {
    if (LocalMpdServer.instance === null) {
      LocalMpdServer.instance = new LocalMpdServer();
    }
    return LocalMpdServer.instance;
  }

  /** 应用冷启动或点击卡片瞬间提前拉起本机回环服务与 rcp 连接池 */
  async warmUp(): Promise<void> {
    this.getMediaSession();
    await this.ensureStarted();
  }

  /** 双脉冲并行预热：12KB sidx 极速脉冲（1 RTT 秒回 Prepare）+ 224KB/64KB 首帧 GOP 并行预拉取 */
  prewarmTrackUrl(url: string, defaultMime: string, prefetchEnd: number): TrackHeadSlot | null {
    if (url === '' || prefetchEnd <= 0) {
      return null;
    }
    const existing: TrackHeadSlot | undefined = this.headCache.get(url);
    if (existing !== undefined && existing.maxEnd >= prefetchEnd) {
      return existing;
    }
    const sidxEnd: number = Math.min(SIDX_BURST_END, prefetchEnd);
    const slot: TrackHeadSlot = {
      sidxMaxEnd: sidxEnd,
      sidxData: null,
      sidxPending: null,
      maxEnd: prefetchEnd,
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
    // 脉冲 1：极小 12KB sidx 请求，1 RTT 秒达，保证 HiStreamer Prepare 零等待
    slot.sidxPending = this.fetchTrackHead(url, sidxEnd, defaultMime).then((res: TrackHeadData | null) => {
      slot.sidxData = res;
      slot.sidxPending = null;
      return res;
    });
    // 脉冲 2：完整首段 GOP 同步起飞，Prepare 完毕瞬间 Segment 1 已就绪
    if (prefetchEnd > sidxEnd) {
      slot.pending = this.fetchTrackHead(url, prefetchEnd, defaultMime).then((res: TrackHeadData | null) => {
        slot.data = res;
        slot.pending = null;
        return res;
      });
    } else {
      slot.pending = slot.sidxPending;
    }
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
              connectMs: 7000,
              inactivityMs: 25000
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

  private createPrewarmSlot(
    url: string,
    initRange: string,
    indexRange: string,
    defaultMime: string,
    isAudio: boolean
  ): TrackHeadSlot | null {
    if (url === '') {
      return null;
    }
    const minEnd: number = isAudio ? DEFAULT_AUDIO_PREFETCH_END : DEFAULT_VIDEO_PREFETCH_END;
    const rangeEnd: number = Math.max(parseRangeEnd(initRange), parseRangeEnd(indexRange));
    const targetEnd: number = Math.max(minEnd, rangeEnd);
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
      audioTarget: null
    });
    return prefix + '/stream_' + String(sid) + '.mpd';
  }

  /**
   * 高容错反代模式（仅作直连兜底）：所有分片走无 45s 限时、Connection: close、带 backupUrls 故障转移的本机反代。
   */
  async publishProxyDashSession(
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
    const vOverrides: string[] = [];
    const vTargets: ProxyTrackTarget[] = [];
    for (let i = 0; i < videoTracks.length; i++) {
      const vt: VideoStreamTrack = videoTracks[i];
      vOverrides.push(prefix + '/seg/' + String(sid) + '/v_' + String(i) + '.m4s');
      const mime: string = vt.mimeType !== '' ? vt.mimeType : 'video/mp4';
      // 仅预热起播首轨（最低码率轨），优先直接复用 PlayPreloadCache 已飞出的 RAM 首段
      const head: TrackHeadSlot | null = i === 0
        ? this.createPrewarmSlot(vt.baseUrl, vt.initRange, vt.indexRange, mime, false)
        : null;
      vTargets.push({
        primaryUrl: vt.baseUrl,
        backupUrls: vt.backupUrls,
        mimeType: mime,
        head: head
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
        head: this.createPrewarmSlot(selectedAudio.baseUrl, selectedAudio.initRange, selectedAudio.indexRange, aMime, true)
      };
    }
    const mpdXml: string = buildBiliDashMpdMulti(bundle, videoTracks, selectedAudio, vOverrides, aProxy);
    this.registerSession(sid, {
      mpdXml: mpdXml,
      videoTargets: vTargets,
      audioTarget: aTarget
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
      audioTarget: null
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
    let headData: TrackHeadData | null = null;
    if (parsed.end <= slot.sidxMaxEnd) {
      // 小字节 init/sidx 请求：优先命中已完成的大缓存，否则直等 12KB 极速脉冲（1 RTT 秒回）
      if (slot.data !== null) {
        headData = slot.data;
      } else if (slot.sidxData !== null) {
        headData = slot.sidxData;
      } else if (slot.sidxPending !== null) {
        headData = await slot.sidxPending;
      } else if (slot.pending !== null) {
        headData = await slot.pending;
      }
    } else {
      headData = slot.data;
      if (headData === null && slot.pending !== null) {
        headData = await slot.pending;
      }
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
    target: ProxyTrackTarget,
    rangeHdr: string,
    isConnDead: () => boolean,
    setActiveCancel: (fn: (() => void) | null) => void
  ): Promise<void> {
    const urls: string[] = [target.primaryUrl];
    for (let i = 0; i < target.backupUrls.length && urls.length < 3; i++) {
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
      if (wroteHeaders || isConnDead()) {
        return;
      }
    }
    if (!isConnDead()) {
      try {
        await this.sendSimpleText(conn, '502 Bad Gateway', 'text/plain', 'Upstream failed');
      } catch (_e) {
      }
    }
  }

  /** 返回 true 表示已向客户端写出 HTTP 响应头（无需再尝试备用 URL） */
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
      const bytes: Uint8Array = new Uint8Array(buf);
      sendChain = sendChain.then(async () => {
        if (aborted || isConnDead()) {
          return;
        }
        try {
          await this.sendBytesChunked(conn, bytes);
        } catch (_se) {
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
        if (aborted || isConnDead() || len === 0) {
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
    try {
      const sess: rcp.Session = this.getMediaSession();
      let req: rcp.Request = new rcp.Request(target.primaryUrl, 'HEAD', this.buildUpstreamHeaders(rangeHdr));
      let resp: rcp.Response = await sess.fetch(req);
      let hm: Record<string, string> = this.normalizeHeaderMap(resp.headers);
      let uLen: string = hm['content-length'] ?? '';
      if (resp.statusCode < 200 || resp.statusCode >= 300 || uLen === '') {
        req = new rcp.Request(target.primaryUrl, 'GET', this.buildUpstreamHeaders('bytes=0-0'));
        resp = await sess.fetch(req);
        hm = this.normalizeHeaderMap(resp.headers);
        const cr: string = hm['content-range'] ?? '';
        const sl: number = cr.indexOf('/');
        if (sl > 0) {
          uLen = cr.substring(sl + 1).trim();
        }
      }
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        await this.sendSimpleText(conn, '502 Upstream Error', 'text/plain', '');
        return;
      }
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
    } catch (_he) {
      await this.sendSimpleText(conn, '502 Upstream Error', 'text/plain', '');
    }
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
              return;
            }
          }

          await this.proxySegmentWithFailover(conn, target, rangeHdr, isConnDead, setActiveCancel);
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
    }
  }
}
