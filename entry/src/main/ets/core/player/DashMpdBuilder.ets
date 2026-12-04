import { socket } from '@kit.NetworkKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { util } from '@kit.ArkTS';
import { PlayStreamBundle, VideoStreamTrack } from '../../common/Types';
import { BILI_REFERER, BILI_WEB_UA } from '../net/BiliHttp';
import { CDN_PRESET_NODES, NetUtil } from '../net/NetUtil';
import { AppSettings, PrefsStore } from '../storage/PrefsStore';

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

function toExactArrayBuffer(view: Uint8Array): ArrayBuffer {
  if (view.byteOffset === 0 && view.byteLength === view.buffer.byteLength) {
    return view.buffer;
  }
  return view.buffer.slice(view.byteOffset, view.byteOffset + view.byteLength);
}

function canonicalSlotKey(url: string): string {
  const m = url.match(/^https?:\/\/[^\/]+(\/[^?#]*)/i);
  if (m !== null && m.length > 1) {
    const path: string = m[1];
    if (path.length > 16 && (path.indexOf('/upgcxcode/') >= 0 || /\.(m4s|mp4|flv)$/i.test(path))) {
      return path;
    }
  }
  return url;
}

/** 根据清晰度、网络与 sidx 边界计算积极首段预热字节终点（覆盖 init + sidx + 完整首 1~2 个 GOP 分片） */
export function computeVideoPrewarmEnd(track: VideoStreamTrack): number {
  const sidxEnd: number = Math.max(parseRangeEnd(track.initRange), parseRangeEnd(track.indexRange));
  const baseOffset: number = sidxEnd > 0 ? sidxEnd : 0;
  const isCell: boolean = NetUtil.isCellular();
  // Wi-Fi 积极缓存整段首分片：480P=1.5MB, 720P/1080P=2.5MB, 1080P60/4K/HDR=4MB；蜂窝适度收敛防耗流
  const gopBudget: number = isCell
    ? (track.id <= 32 ? 524288 : (track.id <= 80 ? 1048576 : 1572864))
    : (track.id <= 32 ? 1572864 : (track.id <= 80 ? 2621440 : 4194304));
  return Math.min(MAX_PREWARM_END, Math.max(DEFAULT_SIDX_PREFETCH_END, baseOffset + gopBudget - 1));
}

/** 计算音轨首段预热字节终点（完整覆盖 init + sidx + 首 1~2 个完整音频分片，杜绝音频分片二次回源） */
export function computeAudioPrewarmEnd(track: VideoStreamTrack): number {
  const sidxEnd: number = Math.max(parseRangeEnd(track.initRange), parseRangeEnd(track.indexRange));
  const baseOffset: number = sidxEnd > 0 ? sidxEnd : 0;
  const isCell: boolean = NetUtil.isCellular();
  const budget: number = isCell ? 131072 : 262144;
  const cap: number = isCell ? 196607 : 327679;
  return Math.min(cap, Math.max(budget - 1, baseOffset + budget - 1));
}

/** 计算平滑升清高画质轨的轻量 sidx 预热字节终点（仅 init + sidx，用于秒切高画质零卡顿） */
export function computeTrackSidxEnd(track: VideoStreamTrack): number {
  const sidxEnd: number = Math.max(parseRangeEnd(track.initRange), parseRangeEnd(track.indexRange));
  return Math.min(32767, Math.max(DEFAULT_SIDX_PREFETCH_END, sidxEnd > 0 ? sidxEnd : 16383));
}

/**
 * 将多档同编码 B 站 DASH 视频轨 + 音频轨合成为标准 W3C MPEG-DASH .mpd XML：
 * - 多 Representation 共用同一 AdaptationSet，支持鸿蒙 AVPlayer 低清极速出首帧 + selectTrack(SMOOTH) 无缝升清；
 * - minBufferTime 设为 PT0.1S，最大限度压缩 HiStreamer 首帧起播等待。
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
    'mediaPresentationDuration="PT' + durSec.toFixed(3) + 'S" minBufferTime="PT0.1S" ' +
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

interface TrackHeadSlot {
  key: string;
  urls: string[];
  resolvedUrl: string;
  maxEnd: number;
  totalSize: number;
  contentType: string;
  chunks: Uint8Array[];
  receivedBytes: number;
  headerReady: boolean;
  done: boolean;
  failed: boolean;
  pinned: boolean;
  activeReaders: number;
  aborted: boolean;
  cancelFn: (() => void) | null;
  waiters: Array<() => void>;
}

interface ProxyTrackTarget {
  primaryUrl: string;
  backupUrls: string[];
  mimeType: string;
  head: TrackHeadSlot | null;
  redirectSegments: boolean;
}

interface DashProxySession {
  boundPort: number;
  mpdXml: string;
  videoTargets: ProxyTrackTarget[];
  audioTarget: ProxyTrackTarget | null;
  primaryHit: boolean;
  backupHit: boolean;
  ramHits: number;
  upstreamErrors: number;
}

interface SingleUpstreamResult {
  headersSent: boolean;
  completed: boolean;
  rangeStart: number;
  rangeEnd: number;
  sentBytes: number;
  writerErrored: boolean;
  wasBackpressured: boolean;
}

const TCP_SEND_SLICE: number = 262144;         // 256KB 本机回环发送片，减少 4x IPC 往返
const WRITER_HIGH_WATER_BYTES: number = 2 * 1024 * 1024; // 2MB 写队列背压高水位，防止播放器满缓冲停读时内存暴涨
const WRITER_LOW_WATER_BYTES: number = 512 * 1024;       // 512KB 背压恢复低水位
const DEFAULT_SIDX_PREFETCH_END: number = 4095;
const MAX_PREWARM_END: number = 4456447;       // ~4.25MB 单轨积极预缓存上限，完整覆盖 4K/HDR 首分片
const MAX_HEAD_CACHE_SLOTS: number = 8;
const MAX_PROXY_SESSIONS: number = 24;
const MAX_TOTAL_CACHE_BYTES: number = 14 * 1024 * 1024; // 全局 RAM 预热上限 14MB，LRU 自动回收防内存膨胀
const HEALTH_CHECK_INTERVAL_MS: number = 15000;
const PRECONNECT_COOLDOWN_MS: number = 180000;
const MAX_MIDSTREAM_RESUMES: number = 16;

/**
 * 合并写入泵（带背压流控）：
 * - 首包 0ms 立即刷出，保证最低首字节时延；
 * - 若发送期间收到多个 16KB 网络块，自动聚合成单次 <=256KB conn.send，大幅降低 4K/60帧 主线程 IPC 开销；
 * - 当播放器环形缓冲满载暂缓读取回环套接字时，在 2MB 高水位施加异步背压，杜绝内存堆叠与连接异常中断。
 */
class CoalescedTcpWriter {
  private conn: socket.TCPSocketConnection;
  private isDead: () => boolean;
  private onWriteError: () => void;
  private queue: Uint8Array[] = [];
  private queuedBytes: number = 0;
  private flushing: boolean = false;
  private flushTask: Promise<void> = Promise.resolve();
  private errored: boolean = false;
  private drainWaiters: Array<() => void> = [];

  constructor(conn: socket.TCPSocketConnection, isDead: () => boolean, onWriteError: () => void) {
    this.conn = conn;
    this.isDead = isDead;
    this.onWriteError = onWriteError;
  }

  hasError(): boolean {
    return this.errored;
  }

  isBackpressured(): boolean {
    return !this.errored && !this.isDead() && this.queuedBytes > WRITER_HIGH_WATER_BYTES;
  }

  private wakeDrainWaiters(): void {
    if (this.drainWaiters.length === 0) {
      return;
    }
    const list: Array<() => void> = this.drainWaiters;
    this.drainWaiters = [];
    for (let i = 0; i < list.length; i++) {
      list[i]();
    }
  }

  abort(): void {
    this.queue = [];
    this.queuedBytes = 0;
    this.wakeDrainWaiters();
  }

  waitForDrain(): Promise<void> {
    if (this.errored || this.isDead() || this.queuedBytes <= WRITER_LOW_WATER_BYTES) {
      return Promise.resolve();
    }
    return new Promise<void>((resolve: () => void) => {
      let finished: boolean = false;
      const done = (): void => {
        if (finished) {
          return;
        }
        finished = true;
        resolve();
      };
      const check = (): void => {
        if (this.errored || this.isDead() || this.queuedBytes <= WRITER_LOW_WATER_BYTES) {
          done();
        } else if (!finished) {
          this.drainWaiters.push(check);
        }
      };
      this.drainWaiters.push(check);
    });
  }

  enqueue(bytes: Uint8Array): void {
    if (this.errored || this.isDead() || bytes.byteLength === 0) {
      return;
    }
    this.queue.push(bytes);
    this.queuedBytes += bytes.byteLength;
    if (!this.flushing) {
      this.flushing = true;
      this.flushTask = this.runFlush();
    }
  }

  private async runFlush(): Promise<void> {
    try {
      while (this.queue.length > 0 && !this.errored && !this.isDead()) {
        const first: Uint8Array = this.queue[0];
        if (first.byteLength > TCP_SEND_SLICE) {
          this.queue.shift();
          let off: number = 0;
          while (off < first.byteLength && !this.errored && !this.isDead()) {
            const end: number = Math.min(off + TCP_SEND_SLICE, first.byteLength);
            const sliceBuf: ArrayBuffer = first.buffer.slice(first.byteOffset + off, first.byteOffset + end);
            await this.conn.send({ data: sliceBuf });
            this.queuedBytes = Math.max(0, this.queuedBytes - (end - off));
            off = end;
            if (this.queuedBytes <= WRITER_LOW_WATER_BYTES) {
              this.wakeDrainWaiters();
            }
          }
          continue;
        }
        if (this.queue.length === 1) {
          this.queue.shift();
          await this.conn.send({ data: toExactArrayBuffer(first) });
          this.queuedBytes = Math.max(0, this.queuedBytes - first.byteLength);
          if (this.queuedBytes <= WRITER_LOW_WATER_BYTES) {
            this.wakeDrainWaiters();
          }
          continue;
        }
        let batchBytes: number = 0;
        let batchCount: number = 0;
        while (batchCount < this.queue.length && (batchBytes + this.queue[batchCount].byteLength) <= TCP_SEND_SLICE) {
          batchBytes += this.queue[batchCount].byteLength;
          batchCount += 1;
        }
        if (batchCount <= 1) {
          const one: Uint8Array = this.queue.shift()!;
          await this.conn.send({ data: toExactArrayBuffer(one) });
          this.queuedBytes = Math.max(0, this.queuedBytes - one.byteLength);
        } else {
          const merged: Uint8Array = new Uint8Array(batchBytes);
          let pos: number = 0;
          for (let i = 0; i < batchCount; i++) {
            const c: Uint8Array = this.queue.shift()!;
            merged.set(c, pos);
            pos += c.byteLength;
          }
          await this.conn.send({ data: merged.buffer });
          this.queuedBytes = Math.max(0, this.queuedBytes - batchBytes);
        }
        if (this.queuedBytes <= WRITER_LOW_WATER_BYTES) {
          this.wakeDrainWaiters();
        }
      }
    } catch (_se) {
      this.errored = true;
      this.queue = [];
      this.queuedBytes = 0;
      this.wakeDrainWaiters();
      this.onWriteError();
    } finally {
      this.flushing = false;
      if (this.errored || this.isDead() || this.queuedBytes <= WRITER_LOW_WATER_BYTES) {
        this.wakeDrainWaiters();
      }
    }
  }

  async finish(): Promise<void> {
    if (this.flushing) {
      await this.flushTask;
    }
  }
}

/**
 * 旗舰流式 RAM 预热本机 MPD 加速引擎（127.0.0.1）：
 * 1. 点击卡片瞬间（页面转场动画期间）通过 rcp HTTP/2 热连接池并行预拉取「视频首段 256~512KB + 音频首段 64KB」；
 * 2. 流式增量可读（Streaming Head）：首批 4KB 到达瞬间即唤醒 HiStreamer 的 init/sidx 请求（<1ms RAM 命中），无需苦等整段下完；
 * 3. 前缀拼接加速（HTTP 206 Prefix-Splice）：即使播放器请求的 Range 超过预热长度（或开放区间），也立即零延迟吐出 RAM 中已缓存的
 *    前 256~512KB 喂给硬解出首帧，同时无缝衔接后续字节流，彻底根除预热缓存未命中与带宽浪费；
 * 4. 多节点极速故障转移 + 热节点亲和：4xx/5xx/超时在 <1.8s 内自动切备链并记录健康节点，后续分片与视频复用同一 HTTP/2 TLS 连接。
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
  private totalCachedBytes: number = 0;
  private seq: number = 0;
  private started: boolean = false;
  private startPromise: Promise<void> | null = null;
  private lastHealthyCheckMs: number = 0;
  private lastPreconnectMs: number = 0;
  private forceHealthCheck: boolean = false;
  private consecutiveUpstreamFailures: number = 0;

  static shared(): LocalMpdServer {
    if (LocalMpdServer.instance === null) {
      LocalMpdServer.instance = new LocalMpdServer();
    }
    return LocalMpdServer.instance;
  }

  lastSessionId(): number {
    return this.seq;
  }

  /** 判断指定代理会话与本机回环监听是否仍然健康存活（严格校验会话绑定端口与当前监听端口一致） */
  isSessionAlive(sid: number): boolean {
    if (!this.started || this.port <= 0 || this.server === null) {
      return false;
    }
    if (sid <= 0) {
      return true;
    }
    const sess: DashProxySession | undefined = this.sessions.get(sid);
    return sess !== undefined && sess.boundPort === this.port;
  }

  /** 指定代理会话近期是否出现过上游全链路失败（如 URL 签名过期 403 或节点全挂） */
  hasSessionUpstreamError(sid: number): boolean {
    const sess: DashProxySession | undefined = this.sessions.get(sid);
    return sess !== undefined && sess.upstreamErrors > 0;
  }

  /** 主动回收并重置底层 rcp HTTP/2 连接池，打破弱网切换/半开连接导致的卡加载僵局 */
  recycleMediaSession(): void {
    this.consecutiveUpstreamFailures = 0;
    const old: rcp.Session | null = this.mediaSession;
    this.mediaSession = null;
    if (old !== null) {
      try {
        old.close();
      } catch (_ce) {
      }
    }
  }

  private recordUpstreamFailure(): void {
    this.consecutiveUpstreamFailures += 1;
    if (this.consecutiveUpstreamFailures >= 2) {
      this.recycleMediaSession();
    }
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

  /** 返回指定会话在起播阶段命中本机 RAM 预热的次数 */
  getSessionRamHitCount(sid: number): number {
    const sess: DashProxySession | undefined = this.sessions.get(sid);
    return sess !== undefined ? sess.ramHits : 0;
  }

  /** 前台切回时标记需要重检本机回环套接字活性 */
  markNeedsHealthCheck(): void {
    this.forceHealthCheck = true;
  }

  /** 应用冷启动或点击卡片瞬间提前拉起本机回环服务与 rcp 连接池 */
  async warmUp(): Promise<void> {
    this.getMediaSession();
    await this.ensureStarted();
  }

  /** Wi-Fi 空闲期静默预热国内主流 B 站 CDN 的 DNS+TCP+TLS+HTTP/2 热连接，让首条视频点击免去冷握手 */
  preconnectCdn(): void {
    if (NetUtil.isCellular()) {
      return;
    }
    const now: number = Date.now();
    if ((now - this.lastPreconnectMs) < PRECONNECT_COOLDOWN_MS) {
      return;
    }
    this.lastPreconnectMs = now;
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.cdnNode === 'mcdn') {
      return;
    }
    const hosts: string[] = [];
    const addHost = (h: string): void => {
      const clean: string = h.trim().replace(/^https?:\/\//i, '').replace(/\/.*$/, '').toLowerCase();
      if (clean !== '' && hosts.indexOf(clean) < 0) {
        hosts.push(clean);
      }
    };
    const fast: string = NetUtil.getPreferredFastHost();
    if (fast !== '') {
      addHost(fast);
    }
    if (cfg.cdnNode === 'custom' && cfg.customCdnHost.trim() !== '') {
      addHost(cfg.customCdnHost);
    } else if (cfg.cdnNode !== 'auto') {
      for (let i = 0; i < CDN_PRESET_NODES.length; i++) {
        if (CDN_PRESET_NODES[i].id === cfg.cdnNode && CDN_PRESET_NODES[i].host !== '') {
          addHost(CDN_PRESET_NODES[i].host);
          break;
        }
      }
    }
    addHost('upos-sz-mirrorcos.bilivideo.com');
    addHost('upos-sz-mirrorhw.bilivideo.com');
    const sess: rcp.Session = this.getMediaSession();
    const limit: number = Math.min(2, hosts.length);
    for (let i = 0; i < limit; i++) {
      const req: rcp.Request = new rcp.Request('https://' + hosts[i] + '/', 'HEAD', this.buildUpstreamHeaders(''));
      req.configuration = {
        transfer: {
          autoRedirect: false,
          timeout: {
            connectMs: 2200,
            transferMs: 2600
          }
        }
      };
      void sess.fetch(req).catch(() => {});
    }
  }

  /** 检测本机 127.0.0.1 监听套接字是否仍然存活（活跃期 15s 内免重复 IPC 检查，后台切回强制校验） */
  async ensureHealthy(): Promise<void> {
    if (!this.started || this.port <= 0 || this.server === null) {
      await this.ensureStarted();
      return;
    }
    const now: number = Date.now();
    if (!this.forceHealthCheck && (now - this.lastHealthyCheckMs) < HEALTH_CHECK_INTERVAL_MS) {
      return;
    }
    this.forceHealthCheck = false;
    try {
      const st: socket.SocketStateBase = await this.server.getState();
      if (!st.isBound || st.isClose) {
        await this.restart();
      } else {
        this.lastHealthyCheckMs = Date.now();
      }
    } catch (_e) {
      await this.restart();
    }
  }

  /** 强制立即检测本机 127.0.0.1 监听套接字活性（切回前台时调用，返回当前端口是否保持未重启） */
  async checkHealthNow(): Promise<boolean> {
    const prevPort: number = this.port;
    this.forceHealthCheck = true;
    await this.ensureHealthy();
    return this.started && this.port > 0 && prevPort > 0 && this.port === prevPort;
  }

  /** 强制重建本机回环监听套接字（端口变更后旧会话 URL 全部失效，同步清理并回收陈旧上游连接池） */
  async restart(): Promise<void> {
    const oldSrv: socket.TCPSocketServer | null = this.server;
    this.server = null;
    this.started = false;
    this.port = 0;
    this.lastHealthyCheckMs = 0;
    this.sessions.clear();
    this.sessionOrder = [];
    this.recycleMediaSession();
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

  private buildCandidateUrls(primaryUrl: string, backupUrls: string[], resolvedUrl: string = ''): string[] {
    const raw: string[] = [];
    if (resolvedUrl !== '') {
      raw.push(resolvedUrl);
    }
    if (primaryUrl !== '' && raw.indexOf(primaryUrl) < 0) {
      raw.push(primaryUrl);
    }
    for (let i = 0; i < backupUrls.length; i++) {
      const bu: string = backupUrls[i];
      if (bu !== '' && raw.indexOf(bu) < 0) {
        raw.push(bu);
      }
    }
    const healthy: string[] = [];
    const degraded: string[] = [];
    for (let i = 0; i < raw.length; i++) {
      if (NetUtil.isHostBlacklisted(raw[i])) {
        degraded.push(raw[i]);
      } else {
        healthy.push(raw[i]);
      }
    }
    const merged: string[] = healthy.concat(degraded);
    return merged.length > 4 ? merged.slice(0, 4) : merged;
  }

  private wakeSlotWaiters(slot: TrackHeadSlot): void {
    if (slot.waiters.length === 0) {
      return;
    }
    const list: Array<() => void> = slot.waiters;
    slot.waiters = [];
    for (let i = 0; i < list.length; i++) {
      list[i]();
    }
  }

  private waitForSlotProgress(
    slot: TrackHeadSlot,
    minBytes: number,
    needTotalSize: boolean,
    maxWaitMs: number,
    isConnDead: () => boolean
  ): Promise<void> {
    const satisfied = (): boolean => {
      if (isConnDead() || slot.done) {
        return true;
      }
      if (slot.receivedBytes >= minBytes && (!needTotalSize || slot.totalSize > 0)) {
        return true;
      }
      return false;
    };
    if (satisfied()) {
      return Promise.resolve();
    }
    return new Promise<void>((resolve: () => void) => {
      let finished: boolean = false;
      const doneOnce = (): void => {
        if (finished) {
          return;
        }
        finished = true;
        clearTimeout(timer);
        resolve();
      };
      const onTick = (): void => {
        if (satisfied()) {
          doneOnce();
        } else if (!finished) {
          slot.waiters.push(onTick);
        }
      };
      const timer: number = setTimeout(() => {
        doneOnce();
      }, maxWaitMs);
      slot.waiters.push(onTick);
    });
  }

  private copySlotRange(slot: TrackHeadSlot, start: number, end: number): Uint8Array {
    const outLen: number = end - start + 1;
    const out: Uint8Array = new Uint8Array(outLen);
    let cursor: number = 0;
    let outPos: number = 0;
    for (let i = 0; i < slot.chunks.length && outPos < outLen; i++) {
      const c: Uint8Array = slot.chunks[i];
      const cEnd: number = cursor + c.byteLength;
      if (cEnd > start && cursor <= end) {
        const sOff: number = Math.max(0, start - cursor);
        const eOff: number = Math.min(c.byteLength, end - cursor + 1);
        const take: number = eOff - sOff;
        if (take > 0) {
          out.set(c.subarray(sOff, eOff), outPos);
          outPos += take;
        }
      }
      cursor = cEnd;
    }
    return out;
  }

  private removeSlotFromCache(key: string): void {
    const slot: TrackHeadSlot | undefined = this.headCache.get(key);
    if (slot === undefined) {
      return;
    }
    this.headCache.delete(key);
    const ordIdx: number = this.headCacheOrder.indexOf(key);
    if (ordIdx >= 0) {
      this.headCacheOrder.splice(ordIdx, 1);
    }
    if (slot.receivedBytes > 0) {
      this.totalCachedBytes = Math.max(0, this.totalCachedBytes - slot.receivedBytes);
    }
    // 驱逐缓存槽时同步标记失效并清零有效字节数，严禁残留的 target.head 引用读取已被清空的 chunks 而吐出全零损坏帧
    slot.aborted = true;
    slot.done = true;
    if (slot.activeReaders === 0) {
      slot.chunks = [];
      slot.receivedBytes = 0;
    }
  }

  private evictHeadCache(keepKey: string): void {
    // 优先驱逐未固定且无活跃读者的旧槽位，严控 RAM 占用在 14MB 内
    let guard: number = 0;
    while ((this.headCacheOrder.length > MAX_HEAD_CACHE_SLOTS || this.totalCachedBytes > MAX_TOTAL_CACHE_BYTES) && guard < 16) {
      guard += 1;
      let victimKey: string = '';
      for (let i = 0; i < this.headCacheOrder.length; i++) {
        const k: string = this.headCacheOrder[i];
        if (k === keepKey) {
          continue;
        }
        const s: TrackHeadSlot | undefined = this.headCache.get(k);
        if (s !== undefined && !s.pinned && s.activeReaders === 0) {
          victimKey = k;
          break;
        }
      }
      if (victimKey === '') {
        for (let i = 0; i < this.headCacheOrder.length; i++) {
          const k: string = this.headCacheOrder[i];
          if (k === keepKey) {
            continue;
          }
          const s: TrackHeadSlot | undefined = this.headCache.get(k);
          if (s !== undefined && s.activeReaders === 0) {
            victimKey = k;
            break;
          }
        }
      }
      if (victimKey === '') {
        break;
      }
      const victim: TrackHeadSlot | undefined = this.headCache.get(victimKey);
      if (victim !== undefined && !victim.done && victim.cancelFn !== null) {
        victim.aborted = true;
        victim.cancelFn();
      }
      this.removeSlotFromCache(victimKey);
    }
  }

  /** 将用户已点击确认或播放器已挂载的预热槽标记为固定，防止触屏取消误伤 */
  pinSlotByUrl(url: string): void {
    if (url === '') {
      return;
    }
    const key: string = canonicalSlotKey(url);
    const slot: TrackHeadSlot | undefined = this.headCache.get(key);
    if (slot !== undefined) {
      slot.pinned = true;
    }
  }

  /** 当用户手指按下后实际发生列表滑动（非点击）时，立即中止未固定的触屏预热流量并释放内存 */
  cancelUnpinnedSlot(url: string): void {
    if (url === '') {
      return;
    }
    const key: string = canonicalSlotKey(url);
    const slot: TrackHeadSlot | undefined = this.headCache.get(key);
    if (slot === undefined || slot.pinned || slot.activeReaders > 0) {
      return;
    }
    slot.aborted = true;
    slot.done = true;
    slot.failed = true;
    if (slot.cancelFn !== null) {
      slot.cancelFn();
    }
    this.wakeSlotWaiters(slot);
    this.removeSlotFromCache(key);
  }

  /**
   * 积极流式首段预热（带规范路径键、多 CDN 故障转移与实时边下边吐）：
   * - 按规范路径（/upgcxcode/.../*.m4s）索引，CDN 故障切换或热节点重排后 100% 命中同一 RAM 槽；
   * - 首批字节到达瞬间即唤醒 HiStreamer 请求，并持续向 RAM 拉满 1.5~4MB 完整首分片，不中途杀断 HTTP/2 复用连接。
   */
  prewarmTrackUrl(
    url: string,
    defaultMime: string,
    prefetchEnd: number,
    backupUrls: string[] = [],
    pinned: boolean = true
  ): TrackHeadSlot | null {
    if (url === '' || prefetchEnd <= 0) {
      return null;
    }
    const clampedEnd: number = Math.min(MAX_PREWARM_END, Math.max(DEFAULT_SIDX_PREFETCH_END, Math.floor(prefetchEnd)));
    const key: string = canonicalSlotKey(url);
    const existing: TrackHeadSlot | undefined = this.headCache.get(key);
    if (existing !== undefined && !existing.failed && !existing.aborted && existing.maxEnd >= clampedEnd) {
      if (pinned) {
        existing.pinned = true;
      }
      const idx: number = this.headCacheOrder.indexOf(key);
      if (idx >= 0) {
        this.headCacheOrder.splice(idx, 1);
        this.headCacheOrder.push(key);
      }
      return existing;
    }
    if (existing !== undefined) {
      if (existing.activeReaders === 0 && !existing.done && existing.cancelFn !== null) {
        existing.aborted = true;
        existing.cancelFn();
      }
      this.removeSlotFromCache(key);
    }
    const urls: string[] = this.buildCandidateUrls(url, backupUrls);
    const slot: TrackHeadSlot = {
      key: key,
      urls: urls,
      resolvedUrl: '',
      maxEnd: clampedEnd,
      totalSize: -1,
      contentType: defaultMime,
      chunks: [],
      receivedBytes: 0,
      headerReady: false,
      done: false,
      failed: false,
      pinned: pinned,
      activeReaders: 0,
      aborted: false,
      cancelFn: null,
      waiters: []
    };
    this.headCache.set(key, slot);
    this.headCacheOrder.push(key);
    this.evictHeadCache(key);
    void this.runPrewarmSlot(slot, defaultMime);
    return slot;
  }

  private async runPrewarmSlot(slot: TrackHeadSlot, defaultMime: string): Promise<void> {
    const sess: rcp.Session = this.getMediaSession();
    const targetBytes: number = slot.maxEnd + 1;
    const rangeHdr: string = 'bytes=0-' + String(slot.maxEnd);

    for (let ui = 0; ui < slot.urls.length; ui++) {
      if (slot.aborted) {
        slot.done = true;
        slot.failed = true;
        this.wakeSlotWaiters(slot);
        return;
      }
      const candidateUrl: string = slot.urls[ui];
      let aborted: boolean = false;
      let upstreamStatus: number = 0;
      let headerAccepted: boolean = false;
      let receivedContentRange: boolean = false;
      if (slot.receivedBytes > 0) {
        this.totalCachedBytes = Math.max(0, this.totalCachedBytes - slot.receivedBytes);
      }
      slot.chunks = [];
      slot.receivedBytes = 0;
      slot.totalSize = -1;
      slot.resolvedUrl = '';
      slot.headerReady = false;

      const req: rcp.Request = new rcp.Request(candidateUrl, 'GET', this.buildUpstreamHeaders(rangeHdr));
      const cancelReq = (): void => {
        if (aborted) {
          return;
        }
        aborted = true;
        try {
          sess.cancel(req);
        } catch (_ce) {
        }
      };
      slot.cancelFn = cancelReq;

      const events: rcp.HttpEventsHandler = {
        onStatusCodeReceive: (code: number) => {
          upstreamStatus = code;
          if (code >= 400) {
            cancelReq();
          }
        },
        onHeaderReceive: (rawHdr: rcp.ResponseHeaders) => {
          if (aborted || slot.aborted) {
            cancelReq();
            return;
          }
          if (upstreamStatus >= 400) {
            cancelReq();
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
            cancelReq();
            return;
          }
          const cr: string = hm['content-range'] ?? '';
          const sl: number = cr.indexOf('/');
          if (sl > 0) {
            receivedContentRange = true;
            const parsedTotal: number = Number(cr.substring(sl + 1).trim());
            if (Number.isFinite(parsedTotal) && parsedTotal > 0) {
              slot.totalSize = Math.floor(parsedTotal);
            }
          } else if ((upstreamStatus === 0 || upstreamStatus === 200) && hm['content-length'] !== undefined) {
            const parsedLen: number = Number(hm['content-length'].trim());
            if (Number.isFinite(parsedLen) && parsedLen > 0) {
              slot.totalSize = Math.floor(parsedLen);
            }
          }
          slot.contentType = hm['content-type'] ?? defaultMime;
          slot.resolvedUrl = candidateUrl;
          slot.headerReady = true;
          headerAccepted = true;
          NetUtil.reportHostSuccess(candidateUrl);
          this.wakeSlotWaiters(slot);
        },
        onDataReceive: (incomingData: ArrayBuffer): number => {
          const len: number = incomingData.byteLength;
          if (slot.aborted) {
            cancelReq();
            return len;
          }
          if (aborted || upstreamStatus >= 400 || len === 0) {
            return len;
          }
          if (!headerAccepted && upstreamStatus < 400) {
            slot.resolvedUrl = candidateUrl;
            slot.headerReady = true;
            headerAccepted = true;
            NetUtil.reportHostSuccess(candidateUrl);
          }
          const remain: number = targetBytes - slot.receivedBytes;
          if (remain <= 0) {
            // 仅当上游无视 Range 返回整文件 200 时主动中止；206 响应任由自然 EOF 保持 HTTP/2 复用连接活跃
            if (!receivedContentRange) {
              cancelReq();
            }
            return len;
          }
          const take: number = Math.min(len, remain);
          slot.chunks.push(new Uint8Array(incomingData.slice(0, take)));
          slot.receivedBytes += take;
          this.totalCachedBytes += take;
          this.wakeSlotWaiters(slot);
          if (!receivedContentRange && slot.receivedBytes >= targetBytes) {
            cancelReq();
          }
          return len;
        }
      };

      req.configuration = {
        transfer: {
          autoRedirect: true,
          timeout: {
            connectMs: 1800,
            inactivityMs: 4500
          }
        },
        tracing: {
          httpEventsHandler: events
        }
      };

      try {
        await sess.fetch(req);
      } catch (_fe) {
      } finally {
        if (slot.cancelFn === cancelReq) {
          slot.cancelFn = null;
        }
      }
      if (slot.aborted) {
        slot.done = true;
        slot.failed = true;
        this.wakeSlotWaiters(slot);
        return;
      }
      if (slot.receivedBytes > 0) {
        slot.done = true;
        slot.failed = false;
        this.evictHeadCache(slot.key);
        this.wakeSlotWaiters(slot);
        return;
      }
      NetUtil.reportHostFailure(candidateUrl);
    }

    slot.done = true;
    slot.failed = true;
    this.wakeSlotWaiters(slot);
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
              transferMs: 300000,
              inactivityMs: 12000
            }
          }
        }
      });
    }
    return this.mediaSession;
  }

  private buildUpstreamHeaders(rangeHdr: string): rcp.RequestHeaders {
    // B 站 CDN 媒体分片仅校验 URL 签名 + Referer + User-Agent，严禁携带冗长隐私 Cookie 以降低首包开销并避免 CDN WAF 拦截
    const hdrs: rcp.RequestHeaders = {
      'referer': BILI_REFERER,
      'user-agent': BILI_WEB_UA,
      'accept': '*/*'
    };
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

  private createVideoPrewarmSlot(vt: VideoStreamTrack, mime: string): TrackHeadSlot | null {
    if (vt.baseUrl === '') {
      return null;
    }
    return this.prewarmTrackUrl(vt.baseUrl, mime, computeVideoPrewarmEnd(vt), vt.backupUrls);
  }

  private createAudioPrewarmSlot(at: VideoStreamTrack, mime: string): TrackHeadSlot | null {
    if (at.baseUrl === '') {
      return null;
    }
    return this.prewarmTrackUrl(at.baseUrl, mime, computeAudioPrewarmEnd(at), at.backupUrls);
  }

  /**
   * 极速直连模式：MPD 中 <BaseURL> 直接写入 B 站 CDN HTTPS 地址，
   * 供直连兜底或兼容模式使用。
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
      boundPort: this.port,
      mpdXml: mpdXml,
      videoTargets: [],
      audioTarget: null,
      primaryHit: false,
      backupHit: false,
      ramHits: 0,
      upstreamErrors: 0
    });
    return prefix + '/stream_' + String(sid) + '.mpd';
  }

  /** 混合模式（保留兼容接口） */
  async publishHybridDashSession(
    bundle: PlayStreamBundle,
    videoTracks: VideoStreamTrack[],
    selectedAudio: VideoStreamTrack | null
  ): Promise<string> {
    return this.publishLocalMpdSession(bundle, videoTracks, selectedAudio, true);
  }

  /**
   * 旗舰流式 RAM 预热加速代理模式：
   * - 复用 PlayPreloadCache 已在转场期间预热好的 256~512KB 视频 + 64KB 音频 RAM 缓冲；
   * - 支持流式增量唤醒、HTTP 206 前缀无缝拼接、256KB 合并回环写入泵与多 CDN 自动故障转移。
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
    // 新会话发布前解绑旧会话槽位固定标记，允许 LRU 及时回收内存
    this.headCache.forEach((s: TrackHeadSlot) => {
      if (s.activeReaders === 0) {
        s.pinned = false;
      }
    });
    const prefix: string = 'http://127.0.0.1:' + String(this.port);
    const vOverrides: string[] = [];
    const vTargets: ProxyTrackTarget[] = [];
    for (let i = 0; i < videoTracks.length; i++) {
      const vt: VideoStreamTrack = videoTracks[i];
      vOverrides.push(prefix + '/seg/' + String(sid) + '/v_' + String(i) + '.m4s');
      const mime: string = vt.mimeType !== '' ? vt.mimeType : 'video/mp4';
      const head: TrackHeadSlot | null = i === 0
        ? this.createVideoPrewarmSlot(vt, mime)
        : this.prewarmTrackUrl(vt.baseUrl, mime, computeTrackSidxEnd(vt), vt.backupUrls, true);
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
        head: this.createAudioPrewarmSlot(selectedAudio, aMime),
        redirectSegments: redirectSegments
      };
    }
    const mpdXml: string = buildBiliDashMpdMulti(bundle, videoTracks, selectedAudio, vOverrides, aProxy);
    this.registerSession(sid, {
      boundPort: this.port,
      mpdXml: mpdXml,
      videoTargets: vTargets,
      audioTarget: aTarget,
      primaryHit: false,
      backupHit: false,
      ramHits: 0,
      upstreamErrors: 0
    });
    return prefix + '/stream_' + String(sid) + '.mpd';
  }

  /** 首帧渲染后为平滑升清目标高画质轨预热 init+sidx，消除切轨卡顿 */
  prewarmUpgradeTrack(sid: number, trackIdx: number, track: VideoStreamTrack): void {
    const sess: DashProxySession | undefined = this.sessions.get(sid);
    if (sess === undefined || trackIdx < 0 || trackIdx >= sess.videoTargets.length) {
      return;
    }
    const target: ProxyTrackTarget = sess.videoTargets[trackIdx];
    if (target.head !== null && !target.head.failed && !target.head.aborted) {
      return;
    }
    target.head = this.prewarmTrackUrl(
      track.baseUrl,
      target.mimeType,
      computeTrackSidxEnd(track),
      track.backupUrls,
      true
    );
  }

  /** 兼容旧单轨接口 */
  async publishDashSession(
    bundle: PlayStreamBundle,
    selectedVideo: VideoStreamTrack,
    selectedAudio: VideoStreamTrack | null
  ): Promise<string> {
    return this.publishProxyDashSession(bundle, [selectedVideo], selectedAudio);
  }

  async publishMpd(mpdXml: string): Promise<string> {
    await this.ensureStarted();
    if (this.port <= 0) {
      return '';
    }
    const sid: number = ++this.seq;
    this.registerSession(sid, {
      boundPort: this.port,
      mpdXml: mpdXml,
      videoTargets: [],
      audioTarget: null,
      primaryHit: false,
      backupHit: false,
      ramHits: 0,
      upstreamErrors: 0
    });
    return 'http://127.0.0.1:' + String(this.port) + '/stream_' + String(sid) + '.mpd';
  }

  private touchSession(sid: number): void {
    const idx: number = this.sessionOrder.indexOf(sid);
    if (idx >= 0 && idx < this.sessionOrder.length - 1) {
      this.sessionOrder.splice(idx, 1);
      this.sessionOrder.push(sid);
    }
  }

  private registerSession(sid: number, sess: DashProxySession): void {
    this.sessions.set(sid, sess);
    this.sessionOrder.push(sid);
    while (this.sessionOrder.length > MAX_PROXY_SESSIONS) {
      const oldId: number | undefined = this.sessionOrder.shift();
      if (oldId !== undefined) {
        this.sessions.delete(oldId);
      }
    }
  }

  private async sendBytesChunked(conn: socket.TCPSocketConnection, data: Uint8Array): Promise<void> {
    if (data.byteLength <= TCP_SEND_SLICE) {
      await conn.send({ data: toExactArrayBuffer(data) });
      return;
    }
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
    // MPD 文本仅 ~2KB，与响应头合并为单次 TCP 发送，省去一次 loopback syscall
    const combined: Uint8Array = new Uint8Array(hdrBytes.byteLength + bodyBytes.byteLength);
    combined.set(hdrBytes, 0);
    if (bodyBytes.byteLength > 0) {
      combined.set(bodyBytes, hdrBytes.byteLength);
    }
    await this.sendBytesChunked(conn, combined);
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

  private recordSlotHit(sess: DashProxySession | undefined, target: ProxyTrackTarget, slot: TrackHeadSlot): void {
    if (sess === undefined) {
      return;
    }
    sess.ramHits += 1;
    if (slot.resolvedUrl !== '' && slot.resolvedUrl !== target.primaryUrl) {
      sess.backupHit = true;
    } else {
      sess.primaryHit = true;
    }
  }

  /**
   * 统一流式 RAM 命中 + 实时跟流 + HTTP 206 前缀无缝拼接：
   * - 微小元数据请求（init/sidx <= 64KB）：<1ms 合并单包回环吐出；
   * - 常规首分片 / 大范围 / 开放区间请求：响应头就绪瞬间即开始从 RAM 实时边下边吐，零等待整段下完、零重复拉流，
   *   超出预热窗口（1.5~4MB）时再无缝衔接尾段代理续传剩余字节。
   */
  private async tryServeFromHeadCache(
    conn: socket.TCPSocketConnection,
    sess: DashProxySession | undefined,
    target: ProxyTrackTarget,
    rangeHdr: string,
    isConnDead: () => boolean,
    setActiveCancel: (fn: (() => void) | null) => void
  ): Promise<boolean> {
    const slot: TrackHeadSlot | null = target.head;
    if (slot === null || slot.failed || slot.aborted || (slot.receivedBytes > 0 && slot.chunks.length === 0)) {
      return false;
    }
    const isRangeReq: boolean = rangeHdr !== '';
    const parsed: ParsedByteRange | null = isRangeReq
      ? parseHttpRangeHeader(rangeHdr)
      : { start: 0, end: -1 };
    if (parsed === null || parsed.start > slot.maxEnd) {
      return false;
    }

    slot.pinned = true;
    slot.activeReaders += 1;
    setActiveCancel(() => {
      this.wakeSlotWaiters(slot);
    });
    try {
      // 快路径：init / sidx 等 <=64KB 小块元数据，单次合并 syscall 极速返回
      const isTinyMeta: boolean = isRangeReq && parsed.end >= 0 && parsed.end <= slot.maxEnd &&
        (parsed.end - parsed.start + 1) <= 65536;
      if (isTinyMeta) {
        if (slot.receivedBytes <= parsed.end && !slot.done) {
          await this.waitForSlotProgress(slot, parsed.end + 1, false, 2400, isConnDead);
        }
        if (isConnDead()) {
          return true;
        }
        let serveEnd: number = parsed.end;
        if (serveEnd >= slot.receivedBytes) {
          if (slot.done && slot.totalSize > 0 && slot.receivedBytes === slot.totalSize && parsed.start < slot.receivedBytes) {
            serveEnd = slot.receivedBytes - 1;
          } else {
            return false;
          }
        }
        const sliceLen: number = serveEnd - parsed.start + 1;
        const totalStr: string = slot.totalSize > 0 ? String(slot.totalSize) : '*';
        const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
        const respHdr: string =
          'HTTP/1.1 206 Partial Content\r\n' +
          'Content-Type: ' + slot.contentType + '\r\n' +
          'Accept-Ranges: bytes\r\n' +
          'Access-Control-Allow-Origin: *\r\n' +
          'Content-Range: bytes ' + String(parsed.start) + '-' + String(serveEnd) + '/' + totalStr + '\r\n' +
          'Content-Length: ' + String(sliceLen) + '\r\n' +
          'Connection: close\r\n\r\n';
        const hdrBytes: Uint8Array = enc.encodeInto(respHdr);
        const bodySlice: Uint8Array = this.copySlotRange(slot, parsed.start, serveEnd);
        const merged: Uint8Array = new Uint8Array(hdrBytes.byteLength + bodySlice.byteLength);
        merged.set(hdrBytes, 0);
        merged.set(bodySlice, hdrBytes.byteLength);
        await this.sendBytesChunked(conn, merged);
        this.recordSlotHit(sess, target, slot);
        return true;
      }

      // 统一实时跟流路径：仅等待上游响应头（总字节数）就绪，不等待整段下完，立即边下边吐给硬解
      if ((!slot.headerReady || slot.totalSize <= 0) && !slot.done) {
        await this.waitForSlotProgress(slot, 0, true, 2200, isConnDead);
      }
      if (isConnDead()) {
        return true;
      }
      if (slot.failed || slot.aborted || slot.totalSize <= 0 || parsed.start >= slot.totalSize ||
        (slot.receivedBytes > 0 && slot.chunks.length === 0)) {
        return false;
      }
      // 若此时首字节尚未抵达且预热已结束，回退常规代理避免写出空响应头
      if (slot.done && slot.receivedBytes <= parsed.start) {
        return false;
      }

      const actualEnd: number = parsed.end >= 0
        ? Math.min(parsed.end, slot.totalSize - 1)
        : (slot.totalSize - 1);
      if (actualEnd < parsed.start) {
        return false;
      }
      const totalRespLen: number = actualEnd - parsed.start + 1;
      const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
      const statusLine: string = isRangeReq ? '206 Partial Content' : '200 OK';
      let respHdr: string =
        'HTTP/1.1 ' + statusLine + '\r\n' +
        'Content-Type: ' + slot.contentType + '\r\n' +
        'Accept-Ranges: bytes\r\n' +
        'Access-Control-Allow-Origin: *\r\n';
      if (isRangeReq) {
        respHdr += 'Content-Range: bytes ' + String(parsed.start) + '-' + String(actualEnd) + '/' + String(slot.totalSize) + '\r\n';
      }
      respHdr += 'Content-Length: ' + String(totalRespLen) + '\r\n' +
        'Connection: close\r\n\r\n';

      let writerDead: boolean = false;
      const writer: CoalescedTcpWriter = new CoalescedTcpWriter(conn, isConnDead, () => {
        writerDead = true;
        this.wakeSlotWaiters(slot);
      });
      setActiveCancel(() => {
        writer.abort();
        this.wakeSlotWaiters(slot);
      });
      writer.enqueue(enc.encodeInto(respHdr));
      this.recordSlotHit(sess, target, slot);

      let cursor: number = parsed.start;
      const slotCapEnd: number = Math.min(actualEnd, slot.maxEnd);
      while (cursor <= slotCapEnd && !isConnDead() && !writerDead && !writer.hasError()) {
        if (slot.receivedBytes > cursor) {
          if (slot.chunks.length === 0) {
            break;
          }
          const chunkEnd: number = Math.min(slotCapEnd, slot.receivedBytes - 1);
          writer.enqueue(this.copySlotRange(slot, cursor, chunkEnd));
          cursor = chunkEnd + 1;
          if (writer.isBackpressured()) {
            await writer.waitForDrain();
          }
          continue;
        }
        if (slot.done) {
          break;
        }
        const prevBytes: number = slot.receivedBytes;
        await this.waitForSlotProgress(slot, cursor + 1, false, 4500, isConnDead);
        if (!slot.done && slot.receivedBytes === prevBytes) {
          break;
        }
      }
      await writer.finish();

      if (cursor <= actualEnd && !isConnDead() && !writerDead && !writer.hasError()) {
        const urls: string[] = this.buildCandidateUrls(target.primaryUrl, target.backupUrls, slot.resolvedUrl);
        await this.proxyTailBodyWithFailover(
          conn,
          sess,
          target,
          urls,
          cursor,
          actualEnd,
          isConnDead,
          setActiveCancel
        );
      }
      return true;
    } finally {
      setActiveCancel(null);
      slot.activeReaders = Math.max(0, slot.activeReaders - 1);
      if (slot.aborted && slot.activeReaders === 0) {
        slot.chunks = [];
        slot.receivedBytes = 0;
      }
    }
  }

  private clearStaleResolvedUrl(target: ProxyTrackTarget, failedUrl: string): void {
    if (target.head !== null && target.head.resolvedUrl === failedUrl) {
      target.head.resolvedUrl = '';
    }
  }

  /** 在已写出响应头和前半段字节后，无缝续传剩余 [tailStart..tailEnd] 字节（支持中途断链断点续传与备链切换） */
  private async proxyTailBodyWithFailover(
    conn: socket.TCPSocketConnection,
    sess: DashProxySession | undefined,
    target: ProxyTrackTarget,
    urls: string[],
    tailStart: number,
    tailEnd: number,
    isConnDead: () => boolean,
    setActiveCancel: (fn: (() => void) | null) => void
  ): Promise<boolean> {
    if (tailEnd < tailStart || urls.length === 0) {
      return tailEnd < tailStart;
    }
    let curStart: number = tailStart;
    const candidateUrls: string[] = urls.slice();
    let resumes: number = 0;

    while (curStart <= tailEnd && !isConnDead() && resumes <= MAX_MIDSTREAM_RESUMES) {
      let progressed: boolean = false;
      const rcpSess: rcp.Session = this.getMediaSession();

      for (let ui = 0; ui < candidateUrls.length; ui++) {
        if (isConnDead()) {
          return false;
        }
        const targetUrl: string = candidateUrls[ui];
        const remainingLen: number = tailEnd - curStart + 1;
        const tailRange: string = 'bytes=' + String(curStart) + '-' + String(tailEnd);
        const expectedCrPrefix: string = 'bytes ' + String(curStart) + '-';
        let aborted: boolean = false;
        let upstreamStatus: number = 0;
        let rangeVerified: boolean = false;
        let attemptSent: number = 0;
        let sawBackpressure: boolean = false;

        const req: rcp.Request = new rcp.Request(targetUrl, 'GET', this.buildUpstreamHeaders(tailRange));
        let writerRef: CoalescedTcpWriter | null = null;
        const cancelUpstream = (): void => {
          if (aborted) {
            return;
          }
          aborted = true;
          setActiveCancel(null);
          if (writerRef !== null) {
            writerRef.abort();
          }
          try {
            rcpSess.cancel(req);
          } catch (_ce) {
          }
        };
        const writer: CoalescedTcpWriter = new CoalescedTcpWriter(conn, isConnDead, cancelUpstream);
        writerRef = writer;
        setActiveCancel(cancelUpstream);

        const events: rcp.HttpEventsHandler = {
          onStatusCodeReceive: (code: number) => {
            upstreamStatus = code;
            if (code >= 400 || (code >= 200 && code < 300 && code !== 206)) {
              cancelUpstream();
            }
          },
          onHeaderReceive: (rawHdr: rcp.ResponseHeaders) => {
            if (aborted || isConnDead()) {
              return;
            }
            if (upstreamStatus >= 400 || (upstreamStatus >= 200 && upstreamStatus < 300 && upstreamStatus !== 206)) {
              cancelUpstream();
              return;
            }
            const hm: Record<string, string> = this.normalizeHeaderMap(rawHdr);
            const loc: string = hm['location'] ?? '';
            const crLow: string = (hm['content-range'] ?? '').trim().toLowerCase();
            if (loc !== '' && crLow === '') {
              return;
            }
            if (upstreamStatus >= 300 && upstreamStatus < 400 && crLow === '') {
              return;
            }
            if (this.isRejectedErrorHeader(hm, tailRange)) {
              cancelUpstream();
              return;
            }
            // 直接校验 Content-Range 起点（不强依赖 onStatusCodeReceive 回调先后顺序），确保字节严格对齐
            if (!crLow.startsWith(expectedCrPrefix)) {
              cancelUpstream();
              return;
            }
            rangeVerified = true;
            this.consecutiveUpstreamFailures = 0;
            if (sess !== undefined) {
              sess.upstreamErrors = 0;
            }
            NetUtil.reportHostSuccess(targetUrl);
          },
          onDataReceive: (incomingData: ArrayBuffer): number | Promise<void> => {
            const len: number = incomingData.byteLength;
            if (aborted || !rangeVerified || upstreamStatus >= 400 || isConnDead() || writer.hasError() || len === 0) {
              return len;
            }
            const remain: number = remainingLen - attemptSent;
            if (remain <= 0) {
              return len;
            }
            const take: number = Math.min(len, remain);
            writer.enqueue(new Uint8Array(incomingData.slice(0, take)));
            attemptSent += take;
            curStart += take;
            if (writer.isBackpressured()) {
              sawBackpressure = true;
              return writer.waitForDrain();
            }
            return len;
          }
        };

        req.configuration = {
          tracing: {
            httpEventsHandler: events
          }
        };

        try {
          await rcpSess.fetch(req);
        } catch (_re) {
        } finally {
          await writer.finish();
          setActiveCancel(null);
        }

        if (curStart > tailEnd) {
          this.consecutiveUpstreamFailures = 0;
          if (sess !== undefined) {
            sess.upstreamErrors = 0;
          }
          if (target.head !== null && target.head.resolvedUrl === '') {
            target.head.resolvedUrl = targetUrl;
          }
          return true;
        }
        if (isConnDead() || writer.hasError()) {
          return false;
        }
        if (attemptSent > 0) {
          progressed = true;
          resumes += 1;
          await writer.waitForDrain();
          if (isConnDead() || writer.hasError()) {
            return false;
          }
          if (!sawBackpressure) {
            NetUtil.reportHostFailure(targetUrl);
            this.clearStaleResolvedUrl(target, targetUrl);
            if (candidateUrls.length > 1) {
              candidateUrls.splice(ui, 1);
              candidateUrls.push(targetUrl);
            }
          }
          break;
        }
        NetUtil.reportHostFailure(targetUrl);
        this.clearStaleResolvedUrl(target, targetUrl);
      }

      if (!progressed) {
        if (sess !== undefined) {
          sess.upstreamErrors += 1;
        }
        this.recordUpstreamFailure();
        return false;
      }
    }
    if (curStart <= tailEnd && !isConnDead()) {
      if (sess !== undefined) {
        sess.upstreamErrors += 1;
      }
      this.recordUpstreamFailure();
      return false;
    }
    return curStart > tailEnd;
  }

  private async proxySegmentWithFailover(
    conn: socket.TCPSocketConnection,
    sess: DashProxySession,
    target: ProxyTrackTarget,
    rangeHdr: string,
    isConnDead: () => boolean,
    setActiveCancel: (fn: (() => void) | null) => void
  ): Promise<void> {
    const resolved: string = target.head !== null ? target.head.resolvedUrl : '';
    const urls: string[] = this.buildCandidateUrls(target.primaryUrl, target.backupUrls, resolved);
    for (let ui = 0; ui < urls.length; ui++) {
      const res: SingleUpstreamResult = await this.proxySingleUpstream(
        conn,
        urls[ui],
        rangeHdr,
        target.mimeType,
        isConnDead,
        setActiveCancel
      );
      if (res.headersSent) {
        if (res.completed) {
          this.consecutiveUpstreamFailures = 0;
          sess.upstreamErrors = 0;
          NetUtil.reportHostSuccess(urls[ui]);
          if (target.head !== null && target.head.resolvedUrl === '') {
            target.head.resolvedUrl = urls[ui];
          }
          if (urls[ui] === target.primaryUrl) {
            sess.primaryHit = true;
          } else {
            sess.backupHit = true;
          }
          return;
        }
        if (isConnDead() || res.writerErrored) {
          return;
        }
        // 上游在写出响应头后中途断链/超时：绝不误报节点健康，立刻以备链无缝续传剩余字节，避免播放器收到截断 EOF 卡死
        if (!res.wasBackpressured) {
          NetUtil.reportHostFailure(urls[ui]);
          this.clearStaleResolvedUrl(target, urls[ui]);
        }
        const nextStart: number = res.rangeStart >= 0 ? (res.rangeStart + res.sentBytes) : -1;
        if (nextStart >= 0 && res.rangeEnd >= nextStart) {
          const tailUrls: string[] = [];
          if (res.wasBackpressured) {
            tailUrls.push(urls[ui]);
          }
          for (let j = 0; j < urls.length; j++) {
            if (j !== ui) {
              tailUrls.push(urls[j]);
            }
          }
          if (!res.wasBackpressured) {
            tailUrls.push(urls[ui]);
          }
          await this.proxyTailBodyWithFailover(
            conn,
            sess,
            target,
            tailUrls,
            nextStart,
            res.rangeEnd,
            isConnDead,
            setActiveCancel
          );
          return;
        }
        sess.upstreamErrors += 1;
        this.recordUpstreamFailure();
        return;
      }
      if (isConnDead()) {
        return;
      }
      NetUtil.reportHostFailure(urls[ui]);
      this.clearStaleResolvedUrl(target, urls[ui]);
    }
    sess.upstreamErrors += 1;
    this.recordUpstreamFailure();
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

  /** 流式透传单条上游候选链并返回完整状态（含已发字节与范围边界，供中途断链无缝续传） */
  private async proxySingleUpstream(
    conn: socket.TCPSocketConnection,
    targetUrl: string,
    rangeHdr: string,
    defaultMime: string,
    isConnDead: () => boolean,
    setActiveCancel: (fn: (() => void) | null) => void
  ): Promise<SingleUpstreamResult> {
    const sess: rcp.Session = this.getMediaSession();
    let aborted: boolean = false;
    let headersSent: boolean = false;
    let upstreamStatus: number = 0;
    let rangeStart: number = -1;
    let rangeEnd: number = -1;
    let expectedBodyBytes: number = -1;
    let sentBytes: number = 0;
    let fetchFailed: boolean = false;
    let sawBackpressure: boolean = false;
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');

    const req: rcp.Request = new rcp.Request(targetUrl, 'GET', this.buildUpstreamHeaders(rangeHdr));

    let writerRef: CoalescedTcpWriter | null = null;
    const cancelUpstream = (): void => {
      if (aborted) {
        return;
      }
      aborted = true;
      setActiveCancel(null);
      if (writerRef !== null) {
        writerRef.abort();
      }
      try {
        sess.cancel(req);
      } catch (_ce) {
      }
    };
    const writer: CoalescedTcpWriter = new CoalescedTcpWriter(conn, isConnDead, cancelUpstream);
    writerRef = writer;
    setActiveCancel(cancelUpstream);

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
        const hm: Record<string, string> = this.normalizeHeaderMap(rawHdr);
        const loc: string = hm['location'] ?? '';
        const contentRange: string = hm['content-range'] ?? '';
        const ctLow: string = (hm['content-type'] ?? '').toLowerCase();
        const isMediaPayload: boolean = contentRange !== '' || ctLow.startsWith('video/') ||
          ctLow.startsWith('audio/') || ctLow.indexOf('octet-stream') >= 0;
        if (loc !== '' && contentRange === '') {
          return;
        }
        if (upstreamStatus >= 300 && upstreamStatus < 400 && !isMediaPayload) {
          return;
        }
        if (this.isRejectedErrorHeader(hm, rangeHdr)) {
          cancelUpstream();
          return;
        }
        const contentLength: string = hm['content-length'] ?? '';
        const crBounds: ParsedByteRange | null = contentRange !== '' ? parseContentRangeBounds(contentRange) : null;
        if (crBounds !== null) {
          rangeStart = crBounds.start;
          rangeEnd = crBounds.end;
          expectedBodyBytes = crBounds.end - crBounds.start + 1;
        } else if (contentLength !== '') {
          const clNum: number = Number(contentLength.trim());
          if (Number.isFinite(clNum) && clNum > 0) {
            rangeStart = 0;
            rangeEnd = Math.floor(clNum) - 1;
            expectedBodyBytes = Math.floor(clNum);
          }
        }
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
        writer.enqueue(enc.encodeInto(respHdr));
      },
      onDataReceive: (incomingData: ArrayBuffer): number | Promise<void> => {
        const len: number = incomingData.byteLength;
        if (aborted || upstreamStatus >= 400 || isConnDead() || writer.hasError() || len === 0) {
          return len;
        }
        if (!headersSent) {
          // 带 Range 的媒体分片请求若未拿到合法响应头，禁止回退伪造 200 OK 破坏字节偏移，直接中止触发备链重试
          if (rangeHdr !== '') {
            cancelUpstream();
            return len;
          }
          headersSent = true;
          const fallbackHdr: string =
            'HTTP/1.1 200 OK\r\n' +
            'Content-Type: ' + defaultMime + '\r\n' +
            'Accept-Ranges: bytes\r\n' +
            'Connection: close\r\n\r\n';
          writer.enqueue(enc.encodeInto(fallbackHdr));
        }
        let take: number = len;
        if (expectedBodyBytes > 0) {
          const remain: number = expectedBodyBytes - sentBytes;
          if (remain <= 0) {
            return len;
          }
          take = Math.min(len, remain);
        }
        writer.enqueue(new Uint8Array(incomingData.slice(0, take)));
        sentBytes += take;
        if (writer.isBackpressured()) {
          sawBackpressure = true;
          return writer.waitForDrain();
        }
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
    } catch (_re) {
      fetchFailed = true;
    } finally {
      await writer.finish();
      setActiveCancel(null);
    }
    const completed: boolean = headersSent && !writer.hasError() && !isConnDead() &&
      (expectedBodyBytes > 0 ? sentBytes >= expectedBodyBytes : (!fetchFailed && !aborted));
    return {
      headersSent: headersSent,
      completed: completed,
      rangeStart: rangeStart,
      rangeEnd: rangeEnd,
      sentBytes: sentBytes,
      writerErrored: writer.hasError(),
      wasBackpressured: sawBackpressure
    };
  }

  private async handleHeadRequest(
    conn: socket.TCPSocketConnection,
    target: ProxyTrackTarget,
    rangeHdr: string,
    isConnDead: () => boolean
  ): Promise<void> {
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
    if (target.head !== null && !target.head.failed && !target.head.aborted) {
      if (target.head.totalSize <= 0 && !target.head.done) {
        await this.waitForSlotProgress(target.head, 0, true, 1600, isConnDead);
      }
      if (isConnDead()) {
        return;
      }
      if (target.head.totalSize > 0) {
        const hdr: string =
          'HTTP/1.1 200 OK\r\n' +
          'Content-Type: ' + target.head.contentType + '\r\n' +
          'Accept-Ranges: bytes\r\n' +
          'Access-Control-Allow-Origin: *\r\n' +
          'Content-Length: ' + String(target.head.totalSize) + '\r\n' +
          'Connection: close\r\n\r\n';
        await this.sendBytesChunked(conn, enc.encodeInto(hdr));
        return;
      }
    }
    const resolved: string = target.head !== null ? target.head.resolvedUrl : '';
    const urls: string[] = this.buildCandidateUrls(target.primaryUrl, target.backupUrls, resolved);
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
          NetUtil.reportHostSuccess(urls[ui]);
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
            this.touchSession(sid);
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
            await this.handleHeadRequest(conn, target, rangeHdr, isConnDead);
            return;
          }

          const hit: boolean = await this.tryServeFromHeadCache(
            conn,
            sess,
            target,
            rangeHdr,
            isConnDead,
            setActiveCancel
          );
          if (hit) {
            return;
          }

          if (target.redirectSegments) {
            const resolvedUrl: string = (target.head !== null && target.head.resolvedUrl !== '')
              ? target.head.resolvedUrl
              : target.primaryUrl;
            await this.sendRedirect(conn, resolvedUrl);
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
        this.lastHealthyCheckMs = Date.now();
        this.forceHealthCheck = false;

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
