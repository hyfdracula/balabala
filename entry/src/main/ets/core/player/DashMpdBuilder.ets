import { socket } from '@kit.NetworkKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { DiagLog } from '../../common/DiagLog';
import { SafeArea } from '../../common/SafeArea';
import {
  resolveTcpWriterYieldBudgetSlices,
  shouldPaceRollingReadAheadForUiBusy
} from '../../common/ScrollPerfRules';
import { PlayStreamBundle, VideoStreamTrack } from '../../common/Types';
import { BILI_REFERER, BILI_WEB_UA } from '../net/BiliHttp';
import { DownloadPoolPartition, partitionDownloadPool } from '../net/MediaDownloadRules';
import { CDN_PRESET_NODES, NetUtil } from '../net/NetUtil';
import { AppSettings, PrefsStore } from '../storage/PrefsStore';
import {
  DOLBY_VISION_MODE_COMPAT,
  DOLBY_VISION_MODE_DOWNGRADE,
  inspectAndPatchMp4InitDolbyVision,
  Mp4DvInitInspectResult,
  needsDolbyVisionBaseLayerNormalize,
  normalizeDolbyVisionMode,
  normalizeMpdCodecForDolbyVision
} from './DolbyVisionPolicy';
import {
  ByteSpan,
  canEvictGlobalRollingTier,
  ChunkSpeedVerdict,
  computeMissingReadAheadSpans,
  evaluateChunkThroughput,
  findCoveringBlockIndex,
  GLOBAL_ROLLING_CACHE_CELL_BYTES,
  GLOBAL_ROLLING_CACHE_WIFI_BYTES,
  isUltraHighResDashTrack,
  MAX_ROLLING_DEMAND_BYTES,
  MPD_MIN_BUFFER_TIME_TAG,
  pickRoundRobinCandidates,
  planReadAheadSpans,
  resolveGlobalRollingEvictionTier,
  resolveRollingCachePlan,
  RollingBlockMeta,
  RollingCachePlan,
  selectEvictionBlockIndexes,
  shouldAbortDistantBlock,
  shouldAllowRollingReadAhead,
  shouldBreakSlowPrewarmWait,
  shouldBypassRollingCacheForSidecarAudio,
  shouldProactivelyPumpVideoReadAheadOnSpeedChange,
  shouldPromoteRollingForegroundSession
} from './DashStreamCachePolicy';
import { shouldResumeSerialAfterBtrYield } from './PlaybackTransport';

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

function parseTrackFps(frameRate: string): number {
  const raw: string = frameRate.trim();
  if (raw === '') {
    return 0;
  }
  const slash: number = raw.indexOf('/');
  if (slash > 0) {
    const num: number = Number(raw.substring(0, slash).trim());
    const den: number = Number(raw.substring(slash + 1).trim());
    if (Number.isFinite(num) && Number.isFinite(den) && num > 0 && den > 0) {
      return num / den;
    }
    return 0;
  }
  const val: number = Number(raw);
  return Number.isFinite(val) && val > 0 ? val : 0;
}

/** 判断两条视频轨帧率档位是否兼容平滑切轨（避免 30fps 与 60fps 跨帧率 SwitchMode.SMOOTH 导致解码器/解复用器停帧） */
export function isFpsCompatibleForSmoothSwitch(a: VideoStreamTrack, b: VideoStreamTrack): boolean {
  const fpsA: number = parseTrackFps(a.frameRate);
  const fpsB: number = parseTrackFps(b.frameRate);
  if (fpsA <= 0 || fpsB <= 0) {
    const highA: boolean = a.id === 116 || a.id === 120 || a.id === 127;
    const highB: boolean = b.id === 116 || b.id === 120 || b.id === 127;
    return highA === highB;
  }
  return (fpsA > 45) === (fpsB > 45);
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
  const cfg: AppSettings = PrefsStore.settings();
  // 开启 BTR 或 Wi-Fi 4K/高码率自适应多节点加速时，单连接首段预热收敛至首 GOP（Wi-Fi 512KB / 蜂窝 256KB），避免慢单连接拖慢后续多节点并发接管
  const autoUhdBtr: boolean = !isCell &&
    isUltraHighResDashTrack(track.id, track.width, track.height, track.bandwidth);
  if ((cfg.btrEnabled || autoUhdBtr) && cfg.smoothPriority !== 'on' && !(isCell && cfg.dataSaverReadMode)) {
    const btrHeadBudget: number = isCell ? BTR_PREWARM_CELL_BYTES : BTR_PREWARM_WIFI_BYTES;
    return Math.min(MAX_PREWARM_END, Math.max(DEFAULT_SIDX_PREFETCH_END, baseOffset + btrHeadBudget - 1));
  }
  // Wi-Fi 积极缓存整段首分片：480P=1.5MB, 720P/1080P=2.5MB, 1080P60/4K/HDR=4MB；蜂窝适度收敛防耗流
  const gopBudget: number = isCell
    ? (track.id <= 32 ? 524288 : (track.id <= 80 ? 1048576 : 1572864))
    : (track.id <= 32 ? 1572864 : (track.id <= 80 ? 2621440 : 4194304));
  return Math.min(MAX_PREWARM_END, Math.max(DEFAULT_SIDX_PREFETCH_END, baseOffset + gopBudget - 1));
}

/** 计算音轨首段预热字节终点（完整覆盖 init + sidx + 首段完整音频分片，Wi-Fi 提升至 512KB 避免播后 0.1s 立刻触发尾段回源） */
export function computeAudioPrewarmEnd(track: VideoStreamTrack): number {
  const sidxEnd: number = Math.max(parseRangeEnd(track.initRange), parseRangeEnd(track.indexRange));
  const baseOffset: number = sidxEnd > 0 ? sidxEnd : 0;
  const isCell: boolean = NetUtil.isCellular();
  const budget: number = isCell ? 196608 : 524288;
  const cap: number = isCell ? 262143 : 589823;
  return Math.min(cap, Math.max(budget - 1, baseOffset + budget - 1));
}

/** 计算平滑升清高画质轨的轻量 sidx 预热字节终点（仅 init + sidx，覆盖长视频大 sidx 盒防截断） */
export function computeTrackSidxEnd(track: VideoStreamTrack): number {
  const sidxEnd: number = Math.max(parseRangeEnd(track.initRange), parseRangeEnd(track.indexRange));
  return Math.min(65535, Math.max(DEFAULT_SIDX_PREFETCH_END, sidxEnd > 0 ? sidxEnd : 16383));
}

/**
 * 将多档同编码 B 站 DASH 视频轨 + 音频轨合成为标准 W3C MPEG-DASH .mpd XML：
 * - 多 Representation 共用同一 AdaptationSet，支持鸿蒙 AVPlayer 低清极速出首帧 + selectTrack(SMOOTH) 无缝升清；
 * - minBufferTime 设为 PT0.5S，配合 AVPlayer 显式复播水线压缩首帧与拖动进度条后的重缓冲等待。
 */
export function buildBiliDashMpdMulti(
  bundle: PlayStreamBundle,
  videoTracks: VideoStreamTrack[],
  selectedAudio: VideoStreamTrack | null,
  videoUrlOverrides: string[] = [],
  audioBaseUrlOverride: string = '',
  dvSupported: boolean = false,
  dvMode: string = DOLBY_VISION_MODE_COMPAT
): string {
  const durSec: number = Math.max(1, bundle.durationMs / 1000);
  const firstV: VideoStreamTrack = videoTracks[0];
  const vMime: string = firstV.mimeType !== '' ? firstV.mimeType : 'video/mp4';

  let mpd: string = '<?xml version="1.0" encoding="UTF-8"?>\n' +
    '<MPD xmlns="urn:mpeg:dash:schema:mpd:2011" type="static" ' +
    'mediaPresentationDuration="PT' + durSec.toFixed(3) + 'S" minBufferTime="' + MPD_MIN_BUFFER_TIME_TAG + '" ' +
    'profiles="urn:mpeg:dash:profile:isoff-on-demand:2011">\n' +
    '  <Period duration="PT' + durSec.toFixed(3) + 'S">\n' +
    '    <AdaptationSet mimeType="' + xmlEscape(vMime) + '" contentType="video" segmentAlignment="true" startWithSAP="1">\n';

  for (let i = 0; i < videoTracks.length; i++) {
    const vt: VideoStreamTrack = videoTracks[i];
    const rawCodecs: string = vt.codecs !== '' ? vt.codecs : 'avc1.640028';
    const vCodecs: string = normalizeMpdCodecForDolbyVision(rawCodecs, dvSupported, dvMode);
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
  activeUrl: string;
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

interface RollingCacheBlock extends RollingBlockMeta {
  chunks: Uint8Array[];
  accountedBytes: number;
  activeUrl: string;
  resolvedUrl: string;
  contentType: string;
  totalSize: number;
  headerReady: boolean;
  priorityDemand: boolean;
  cancelAttemptFn: (() => void) | null;
  cancelWorkerFn: (() => void) | null;
  waiters: Array<() => void>;
}

interface RollingAttemptOutcome {
  receivedBytes: number;
  upstreamStatus: number;
  sawRemoteError: boolean;
  abortedExternally: boolean;
  completedBlock: boolean;
  elapsedMs: number;
}

interface RollingHedgeState {
  winnerId: number;
  cancelPrimary: (() => void) | null;
  cancelBackup: (() => void) | null;
  p0Done: boolean;
  hedgeTimer: number;
  backupPromise: Promise<RollingAttemptOutcome> | null;
}

interface ProxyTrackTarget {
  primaryUrl: string;
  backupUrls: string[];
  mimeType: string;
  head: TrackHeadSlot | null;
  redirectSegments: boolean;
  isAudio: boolean;
  patchCompatDvInit: boolean;
  bandwidth: number;
  qualityId: number;
  width: number;
  height: number;
  totalSize: number;
  contentType: string;
  rollingBlocks: RollingCacheBlock[];
  rollingSeq: number;
  lastReadOffset: number;
  readAheadAnchor: number;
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
  lastVideoUrl: string;
  lastAudioUrl: string;
  playbackSpeed: number;
  compactBufferMode: boolean;
  // 仅用于 Story。未设置表示预备中，0 表示已暂停，正值为本次实际起播时间。
  playingSinceMs?: number;
  isStandaloneAudio: boolean;
  lastDeliveryMs: number;
  activeUpstreamFetches: number;
}

interface BtrTailOutcome {
  completed: boolean;
  nextStart: number;
  yielded: boolean;
}

interface BoundedChunkResult {
  headersSent: boolean;
  completedRequested: boolean;
  totalSize: number;
  actualEnd: number;
  sentBytes: number;
  writerErrored: boolean;
  upstreamStatus: number;
  elapsedMs: number;
}

interface BtrPlan {
  enabled: boolean;
  workers: number;
  sliceBytes: number;
  maxWindowSlots: number;
  multiCdn: boolean;
  adaptiveAuto: boolean;
}

interface BtrChunkJob {
  idx: number;
  start: number;
  end: number;
  totalLen: number;
  writtenToDownstream: number;
  bufChunks: Uint8Array[];
  bufferedBytes: number;
  done: boolean;
  failed: boolean;
  cancelCurrent: (() => void) | null;
}

const BTR_MAX_INFLIGHT_RAM_BYTES: number = 14 * 1024 * 1024; // BTR 乱序预读窗口内存硬上限 14MB，兼顾 4K 并发吞吐与防 OOM
const BTR_MIN_TAIL_BYTES: number = 384 * 1024;               // 剩余尾段 >=384KB 才拉起 BTR 并发管线
const BTR_FIRST_CHUNK_CAP: number = 384 * 1024;              // 开启 BTR 时首探测块收敛至 384KB，极速出头并切换多路并发
const BTR_UHD_FIRST_CHUNK_CAP: number = 256 * 1024;          // 4K/超高码率短 sidx 分段首探测进一步收敛至 256KB，尽早切入多节点并发
const BTR_PREWARM_WIFI_BYTES: number = 512 * 1024;           // BTR 模式下 Wi-Fi 单连接预热首 GOP 512KB
const BTR_PREWARM_CELL_BYTES: number = 256 * 1024;           // BTR 模式下蜂窝单连接预热首 GOP 256KB

const VIDEO_TCP_SEND_SLICE: number = 65536;                // 64KB 常规视频回环发送片：兼顾低 IPC 与避免 256KB 单次写超时
const HIGHRES_VIDEO_TCP_SEND_SLICE: number = 131072;       // 128KB 高分辨率视频回环发送片：倍速高码率下减半主线程 IPC 与拷贝次数
const UHD_VIDEO_TCP_SEND_SLICE: number = 196608;           // 192KB 4K/8K/高码率回环发送片：进一步降低超高码率下的主线程发送开销
const AUDIO_TCP_SEND_SLICE: number = 32768;                // 32KB 音频回环发送片：防低码率音频满缓冲触发 netstack 20s 写超时
const VIDEO_WRITER_HIGH_WATER: number = 1536 * 1024;       // 1.5MB 常规视频写队列背压高水位
const VIDEO_WRITER_LOW_WATER: number = 512 * 1024;         // 512KB 常规视频背压恢复低水位
const HIGHRES_VIDEO_WRITER_HIGH_WATER: number = 3 * 1024 * 1024; // 3MB 高分辨率视频写队列背压高水位（大于 2MB 上游块，消除块间气泡）
const HIGHRES_VIDEO_WRITER_LOW_WATER: number = 1024 * 1024;      // 1MB 高分辨率视频背压恢复低水位
const UHD_VIDEO_WRITER_HIGH_WATER: number = 4 * 1024 * 1024;     // 4MB 4K/8K 视频写队列背压高水位，吸收多节点乱序到达尖峰
const UHD_VIDEO_WRITER_LOW_WATER: number = 1536 * 1024;          // 1.5MB 4K/8K 视频背压恢复低水位
const AUDIO_WRITER_HIGH_WATER: number = 256 * 1024;        // 256KB 音频写队列背压高水位
const AUDIO_WRITER_LOW_WATER: number = 64 * 1024;          // 64KB 音频背压恢复低水位
const UPSTREAM_VIDEO_CHUNK_BYTES: number = 2 * 1024 * 1024; // 2MB 视频有界分段拉取窗口，彻底杜绝长连接背压触发 12s inactivity/CDN 断链
const UPSTREAM_HIGHRES_BOOST_CHUNK_BYTES: number = 3 * 1024 * 1024; // 高清倍速单连接兜底时放大单块至 3MB，减少串行往返空档
const UPSTREAM_AUDIO_CHUNK_BYTES: number = 512 * 1024;      // 512KB 音频有界分段拉取窗口
const VIDEO_SPEED_SAMPLE_MIN_BYTES: number = 256 * 1024;    // >=256KB 视频分片即评估节点真实吞吐，及时识别限速节点
const VIDEO_FAST_HOST_KBPS: number = 450;                   // >=450KB/s (~3.6Mbps) 才认定为 1080P 热节点
const VIDEO_SLOW_HOST_WIFI_KBPS: number = 220;              // Wi-Fi 实测 <220KB/s 视为限速节点，触发多 CDN 轮转
const VIDEO_SLOW_HOST_CELL_KBPS: number = 140;              // 蜂窝实测 <140KB/s 视为限速节点
const MAX_CONSECUTIVE_CHUNK_FAILS: number = 5;
const DEFAULT_SIDX_PREFETCH_END: number = 4095;
const STORY_CELL_DWELL_MS: number = 1200;
const STORY_CELL_VIDEO_HEAD_BYTES: number = 256 * 1024;
// 典型 132 kbps 的 4 秒音频分片略超 64 KiB，留少量余量以免再发一次极短的尾段请求。
const STORY_CELL_AUDIO_HEAD_BYTES: number = 80 * 1024;
const MAX_PREWARM_END: number = 4456447;       // ~4.25MB 单轨积极预缓存上限，完整覆盖 4K/HDR 首分片
const MAX_HEAD_CACHE_SLOTS: number = 8;
const MAX_PROXY_SESSIONS: number = 24;
const MAX_TOTAL_CACHE_BYTES: number = 14 * 1024 * 1024; // 全局 RAM 预热上限 14MB，LRU 自动回收防内存膨胀
const HEALTH_CHECK_INTERVAL_MS: number = 15000;
const PRECONNECT_COOLDOWN_MS: number = 180000;

/**
 * 合并写入泵（带分级水位背压流控）：
 * - 首包 0ms 立即刷出，保证最低首字节时延；
 * - 按音/视频分轨控制回环写片大小（视频 64KB / 音频 32KB）与高低水位，避免 256KB 大片堵塞或触发 netstack 20s PollSendData 超时；
 * - 供有界拉流引擎在“两个上游短分片之间”安全等待背压排空，严禁在上游 rcp onDataReceive 内长久挂起。
 */
class CoalescedTcpWriter {
  private conn: socket.TCPSocketConnection;
  private isDead: () => boolean;
  private onWriteError: () => void;
  private sendSliceBytes: number;
  private highWaterBytes: number;
  private lowWaterBytes: number;
  private queue: Uint8Array[] = [];
  private queuedBytes: number = 0;
  private flushing: boolean = false;
  private flushTask: Promise<void> = Promise.resolve();
  private errored: boolean = false;
  private drainWaiters: Array<() => void> = [];

  constructor(
    conn: socket.TCPSocketConnection,
    isDead: () => boolean,
    onWriteError: () => void,
    sendSliceBytes: number = VIDEO_TCP_SEND_SLICE,
    highWaterBytes: number = VIDEO_WRITER_HIGH_WATER,
    lowWaterBytes: number = VIDEO_WRITER_LOW_WATER
  ) {
    this.conn = conn;
    this.isDead = isDead;
    this.onWriteError = onWriteError;
    this.sendSliceBytes = sendSliceBytes;
    this.highWaterBytes = highWaterBytes;
    this.lowWaterBytes = lowWaterBytes;
  }

  setOnWriteError(cb: () => void): void {
    this.onWriteError = cb;
  }

  hasError(): boolean {
    return this.errored;
  }

  isBackpressured(): boolean {
    return !this.errored && !this.isDead() && this.queuedBytes > this.highWaterBytes;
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
    if (this.errored || this.isDead() || this.queuedBytes <= this.lowWaterBytes) {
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
        if (this.errored || this.isDead() || this.queuedBytes <= this.lowWaterBytes) {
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
      let slicesSinceYield: number = 0;
      const maybeYieldToUi = async (hasMoreWork: boolean): Promise<void> => {
        if (!hasMoreWork || this.errored || this.isDead()) {
          return;
        }
        slicesSinceYield += 1;
        const budget: number = resolveTcpWriterYieldBudgetSlices(LocalMpdServer.isUiBusy());
        if (slicesSinceYield >= budget) {
          slicesSinceYield = 0;
          await new Promise<void>((resolve: () => void) => {
            setTimeout(resolve, 0);
          });
        }
      };
      while (this.queue.length > 0 && !this.errored && !this.isDead()) {
        const first: Uint8Array = this.queue[0];
        if (first.byteLength > this.sendSliceBytes) {
          this.queue.shift();
          let off: number = 0;
          while (off < first.byteLength && !this.errored && !this.isDead()) {
            const end: number = Math.min(off + this.sendSliceBytes, first.byteLength);
            const sliceBuf: ArrayBuffer = first.buffer.slice(first.byteOffset + off, first.byteOffset + end);
            await this.conn.send({ data: sliceBuf });
            this.queuedBytes = Math.max(0, this.queuedBytes - (end - off));
            off = end;
            if (this.queuedBytes <= this.lowWaterBytes) {
              this.wakeDrainWaiters();
            }
            await maybeYieldToUi(off < first.byteLength || this.queue.length > 0);
          }
          continue;
        }
        if (this.queue.length === 1) {
          this.queue.shift();
          await this.conn.send({ data: toExactArrayBuffer(first) });
          this.queuedBytes = Math.max(0, this.queuedBytes - first.byteLength);
          if (this.queuedBytes <= this.lowWaterBytes) {
            this.wakeDrainWaiters();
          }
          await maybeYieldToUi(this.queue.length > 0);
          continue;
        }
        let batchBytes: number = 0;
        let batchCount: number = 0;
        while (batchCount < this.queue.length && (batchBytes + this.queue[batchCount].byteLength) <= this.sendSliceBytes) {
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
        if (this.queuedBytes <= this.lowWaterBytes) {
          this.wakeDrainWaiters();
        }
        await maybeYieldToUi(this.queue.length > 0);
      }
    } catch (se) {
      this.errored = true;
      this.queue = [];
      this.queuedBytes = 0;
      this.wakeDrainWaiters();
      if (!this.isDead()) {
        const err: BusinessError = se as BusinessError;
        const errCode: number = typeof err.code === 'number' ? err.code : 0;
        // 2303207 (Socket not connected) / 2301032 (EPIPE) / 2301104 (ECONNRESET) 属于对端先关闭回环连接的正常竞态
        if (errCode !== 2303207 && errCode !== 2301032 && errCode !== 2301104) {
          DiagLog.record('PROXY', 'tcp-send err code=' + String(err.code ?? '') + ' msg=' + String(err.message ?? se));
        }
      }
      this.onWriteError();
    } finally {
      this.flushing = false;
      if (this.errored || this.isDead() || this.queuedBytes <= this.lowWaterBytes) {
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
interface RefCountedRcpSession {
  session: rcp.Session;
  inFlight: number;
  retired: boolean;
}

interface ActiveLoopbackConn {
  sid: number;
  abort: () => void;
}

export class LocalMpdServer {
  private static instance: LocalMpdServer | null = null;
  private static uiBusyChecker: (() => boolean) | null = null;
  private server: socket.TCPSocketServer | null = null;
  private mediaSessionHolder: RefCountedRcpSession | null = null;
  private port: number = 0;
  private sessions: Map<number, DashProxySession> = new Map<number, DashProxySession>();
  private sessionOrder: number[] = [];
  private activeConns: Set<ActiveLoopbackConn> = new Set<ActiveLoopbackConn>();
  private headCache: Map<string, TrackHeadSlot> = new Map<string, TrackHeadSlot>();
  private headCacheOrder: string[] = [];
  private totalCachedBytes: number = 0;
  private totalRollingBytes: number = 0;
  private rollingBlockIdSeq: number = 0;
  private activeForegroundSid: number = 0;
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

  static setUiBusyChecker(checker: (() => boolean) | null): void {
    LocalMpdServer.uiBusyChecker = checker;
  }

  static isUiBusy(): boolean {
    if (LocalMpdServer.uiBusyChecker === null) {
      return false;
    }
    try {
      return LocalMpdServer.uiBusyChecker();
    } catch (_e) {
      return false;
    }
  }

  lastSessionId(): number {
    return this.seq;
  }

  /** 动态同步指定代理会话的实时播放倍速（供高分辨率倍速期自动触发并发拉流与按需吞吐判定） */
  setSessionPlaybackSpeed(sid: number, speed: number): void {
    if (sid <= 0) {
      return;
    }
    const sess: DashProxySession | undefined = this.sessions.get(sid);
    if (sess === undefined) {
      return;
    }
    const prevSpeed: number = sess.playbackSpeed;
    const nextSpeed: number = Number.isFinite(speed) && speed > 0 ? speed : 1.0;
    sess.playbackSpeed = nextSpeed;
    // 进入 1.5x+ 高倍速瞬间立即为当前活跃视频轨扩容预读（6MB/2 worker -> 8MB/3 worker），消除进入长按后的首段缓冲缺口
    if (shouldProactivelyPumpVideoReadAheadOnSpeedChange(prevSpeed, nextSpeed, sess.isStandaloneAudio) &&
      sess.videoTargets.length > 0) {
      let activeVideo: ProxyTrackTarget | null = null;
      for (let i = 0; i < sess.videoTargets.length; i++) {
        const vt: ProxyTrackTarget = sess.videoTargets[i];
        if (vt.totalSize > 0 && vt.readAheadAnchor > 0 && vt.readAheadAnchor < vt.totalSize) {
          if (activeVideo === null || vt.lastReadOffset >= activeVideo.lastReadOffset) {
            activeVideo = vt;
          }
        }
      }
      if (activeVideo !== null) {
        this.pumpRollingReadAhead(sid, sess, activeVideo, activeVideo.readAheadAnchor);
      }
    }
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

  /** 返回指定代理会话距离最近一次向播放器写出字节的毫秒数（尚未写出过则返回 -1） */
  getSessionLastDeliveryAgeMs(sid: number): number {
    const sess: DashProxySession | undefined = this.sessions.get(sid);
    if (sess === undefined || sess.lastDeliveryMs <= 0) {
      return -1;
    }
    return Math.max(0, Date.now() - sess.lastDeliveryMs);
  }

  /** 返回指定代理会话当前在途的上游媒体拉取请求数量 */
  getSessionActiveFetchCount(sid: number): number {
    const sess: DashProxySession | undefined = this.sessions.get(sid);
    return sess !== undefined ? Math.max(0, sess.activeUpstreamFetches) : 0;
  }

  /** 返回指定代理会话近期实际使用的上游音视频 URL，供卡顿自愈精准降权故障节点 */
  getSessionActiveUrls(sid: number): string[] {
    const out: string[] = [];
    const sess: DashProxySession | undefined = this.sessions.get(sid);
    if (sess === undefined) {
      return out;
    }
    const pushUrl = (u: string): void => {
      if (u !== '' && out.indexOf(u) < 0) {
        out.push(u);
      }
    };
    pushUrl(sess.lastVideoUrl);
    pushUrl(sess.lastAudioUrl);
    for (let i = 0; i < sess.videoTargets.length; i++) {
      const vt: ProxyTrackTarget = sess.videoTargets[i];
      if (vt.head !== null) {
        pushUrl(vt.head.resolvedUrl);
        pushUrl(vt.head.activeUrl);
      }
      if (out.length === 0) {
        pushUrl(vt.primaryUrl);
      }
    }
    if (sess.audioTarget !== null && sess.audioTarget.head !== null) {
      pushUrl(sess.audioTarget.head.resolvedUrl);
      pushUrl(sess.audioTarget.head.activeUrl);
    }
    return out;
  }

  private isSlotReferencedByOtherSession(slotKey: string, excludeSid: number): boolean {
    let referenced: boolean = false;
    this.sessions.forEach((sess: DashProxySession, sid: number) => {
      if (referenced || sid === excludeSid) {
        return;
      }
      for (let i = 0; i < sess.videoTargets.length; i++) {
        const h: TrackHeadSlot | null = sess.videoTargets[i].head;
        if (h !== null && h.key === slotKey) {
          referenced = true;
          return;
        }
      }
      if (sess.audioTarget !== null && sess.audioTarget.head !== null && sess.audioTarget.head.key === slotKey) {
        referenced = true;
      }
    });
    return referenced;
  }

  private abortConnectionsForSession(sid: number): void {
    if (sid <= 0 || this.activeConns.size === 0) {
      return;
    }
    const victims: ActiveLoopbackConn[] = [];
    this.activeConns.forEach((rec: ActiveLoopbackConn) => {
      if (rec.sid === sid) {
        victims.push(rec);
      }
    });
    for (let i = 0; i < victims.length; i++) {
      try {
        victims[i].abort();
      } catch (_ae) {
      }
    }
  }

  /**
   * 主动中止指定代理会话的全部回环连接、上游并发拉流与未共享首段预热：
   * - 供切推荐视频、返回历史视频或销毁播放器时 0ms 释放旧流带宽、TCP 套接字与预热 RAM 缓冲。
   */
  cancelSession(sid: number): void {
    if (sid <= 0) {
      return;
    }
    this.abortConnectionsForSession(sid);
    const sess: DashProxySession | undefined = this.sessions.get(sid);
    this.sessions.delete(sid);
    const ordIdx: number = this.sessionOrder.indexOf(sid);
    if (ordIdx >= 0) {
      this.sessionOrder.splice(ordIdx, 1);
    }
    if (this.activeForegroundSid === sid) {
      this.activeForegroundSid = 0;
    }
    if (sess === undefined) {
      return;
    }
    const releaseTarget = (target: ProxyTrackTarget | null): void => {
      if (target === null) {
        return;
      }
      this.clearTargetRollingBlocks(target);
      if (target.head === null) {
        return;
      }
      const slot: TrackHeadSlot = target.head;
      target.head = null;
      if (this.isSlotReferencedByOtherSession(slot.key, sid)) {
        return;
      }
      slot.pinned = false;
      if (!slot.done && slot.cancelFn !== null) {
        slot.aborted = true;
        slot.done = true;
        slot.failed = true;
        slot.cancelFn();
      }
      this.wakeSlotWaiters(slot);
      this.removeSlotFromCache(slot.key);
    };
    for (let i = 0; i < sess.videoTargets.length; i++) {
      releaseTarget(sess.videoTargets[i]);
    }
    releaseTarget(sess.audioTarget);
  }

  /**
   * 主动中止并释放未绑定到任何活跃代理会话的孤儿首段预热槽（典型于连续点击推荐或连按返回时，
   * 上一视频刚触发 `PlayPreloadCache.prewarmBundle` 尚未进入 `loadDashSession` 即被中止的场景），
   * 防止 `pinned` 预热槽与上游 RCP 缓冲在原生堆累积触发 `Native reach limit` 掉帧/OOM。
   */
  cancelOrphanPrewarmSlots(keepKeys?: Set<string>): void {
    if (this.headCache.size === 0) {
      return;
    }
    const staleKeys: string[] = [];
    this.headCache.forEach((slot: TrackHeadSlot, key: string) => {
      if (slot.activeReaders > 0) {
        return;
      }
      if (keepKeys !== undefined && keepKeys.has(key)) {
        return;
      }
      if (this.isSlotReferencedByOtherSession(key, 0)) {
        return;
      }
      slot.pinned = false;
      if (!slot.done && slot.cancelFn !== null) {
        slot.aborted = true;
        slot.done = true;
        slot.failed = true;
        slot.cancelFn();
      }
      this.wakeSlotWaiters(slot);
      staleKeys.push(key);
    });
    for (let i = 0; i < staleKeys.length; i++) {
      this.removeSlotFromCache(staleKeys[i]);
    }
    if (this.headCache.size === 0) {
      this.totalCachedBytes = 0;
    }
  }

  /**
   * 当全部播放器已退出且无任何活跃会话/连接时，回收常驻 RAM 首段缓存（最高 14MB）与空闲 rcp 连接池，
   * 避免返回首页后长期滞留大块 ArrayBuffer 与数十条空闲 TLS/HTTP2 上游连接。
   */
  releaseIdleResources(): void {
    if (this.activeConns.size > 0 || this.sessions.size > 0) {
      return;
    }
    const keys: string[] = [];
    this.headCache.forEach((slot: TrackHeadSlot, key: string) => {
      if (slot.activeReaders === 0) {
        slot.pinned = false;
        if (!slot.done && slot.cancelFn !== null) {
          slot.aborted = true;
          slot.done = true;
          slot.failed = true;
          slot.cancelFn();
        }
        this.wakeSlotWaiters(slot);
        keys.push(key);
      }
    });
    for (let i = 0; i < keys.length; i++) {
      this.removeSlotFromCache(keys[i]);
    }
    if (this.headCache.size === 0) {
      this.totalCachedBytes = 0;
    }
    this.totalRollingBytes = 0;
    this.activeForegroundSid = 0;
    this.recycleMediaSession();
  }

  /** 卡顿原位重建前驱逐该会话关联的预热 RAM 槽与滑动预读块，防止复用到半拉/失速节点的旧缓冲 */
  clearSessionHeadSlots(sid: number): void {
    const sess: DashProxySession | undefined = this.sessions.get(sid);
    if (sess === undefined) {
      return;
    }
    const evictTarget = (target: ProxyTrackTarget | null): void => {
      if (target === null) {
        return;
      }
      this.clearTargetRollingBlocks(target);
      if (target.head === null) {
        return;
      }
      const slot: TrackHeadSlot = target.head;
      target.head = null;
      slot.resolvedUrl = '';
      if (!slot.done && slot.cancelFn !== null) {
        slot.aborted = true;
        slot.cancelFn();
      }
      this.wakeSlotWaiters(slot);
      this.removeSlotFromCache(slot.key);
    };
    for (let i = 0; i < sess.videoTargets.length; i++) {
      evictTarget(sess.videoTargets[i]);
    }
    evictTarget(sess.audioTarget);
  }

  private recordSessionActiveUrl(sess: DashProxySession | undefined, target: ProxyTrackTarget, url: string): void {
    if (sess === undefined || url === '') {
      return;
    }
    if (target.isAudio) {
      sess.lastAudioUrl = url;
    } else {
      sess.lastVideoUrl = url;
    }
  }

  private reportUpstreamErrorUrl(url: string, status: number): void {
    if (url === '') {
      return;
    }
    // 403 可能是单条跨厂商改写签名不匹配或即将刷新签名，做软降权避免误伤该云节点对其他视频的可用性；超时/5xx/断链直接黑名单降权
    if (status === 403) {
      NetUtil.reportHostSlow(url);
    } else if (status !== 416) {
      NetUtil.reportHostFailure(url);
    }
  }

  /** 安全轮换底层 rcp HTTP/2 连接池：仅将旧池标记为 retired 供在途并发流自然完结后延迟释放，绝不中途误杀正在传输的音视频轨 */
  recycleMediaSession(): void {
    this.consecutiveUpstreamFailures = 0;
    const old: RefCountedRcpSession | null = this.mediaSessionHolder;
    this.mediaSessionHolder = null;
    if (old !== null) {
      old.retired = true;
      if (old.inFlight <= 0) {
        try {
          old.session.close();
        } catch (_ce) {
        }
      }
    }
  }

  private acquireMediaSession(): RefCountedRcpSession {
    if (this.mediaSessionHolder === null || this.mediaSessionHolder.retired) {
      this.mediaSessionHolder = {
        session: rcp.createSession({
          connectionConfiguration: {
            maxConnectionsPerHost: 16,
            maxTotalConnections: 48
          },
          requestConfiguration: {
            transfer: {
              autoRedirect: true,
              timeout: {
                connectMs: 4000,
                transferMs: 30000
              }
            }
          }
        }),
        inFlight: 0,
        retired: false
      };
    }
    this.mediaSessionHolder.inFlight += 1;
    return this.mediaSessionHolder;
  }

  private releaseMediaSession(holder: RefCountedRcpSession): void {
    holder.inFlight = Math.max(0, holder.inFlight - 1);
    if (holder.retired && holder.inFlight <= 0) {
      try {
        holder.session.close();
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
    const limit: number = Math.min(2, hosts.length);
    for (let i = 0; i < limit; i++) {
      const holder: RefCountedRcpSession = this.acquireMediaSession();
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
      void holder.session.fetch(req).catch(() => {}).finally(() => {
        this.releaseMediaSession(holder);
      });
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
    this.sessions.forEach((sess: DashProxySession) => {
      for (let i = 0; i < sess.videoTargets.length; i++) {
        this.clearTargetRollingBlocks(sess.videoTargets[i]);
      }
      if (sess.audioTarget !== null) {
        this.clearTargetRollingBlocks(sess.audioTarget);
      }
    });
    this.sessions.clear();
    this.sessionOrder = [];
    this.totalRollingBytes = 0;
    this.activeForegroundSid = 0;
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
    const slow: string[] = [];
    const degraded: string[] = [];
    for (let i = 0; i < raw.length; i++) {
      if (NetUtil.isHostBlacklisted(raw[i])) {
        degraded.push(raw[i]);
      } else if (NetUtil.isHostSlow(raw[i])) {
        slow.push(raw[i]);
      } else {
        healthy.push(raw[i]);
      }
    }
    const merged: string[] = healthy.concat(slow).concat(degraded);
    return merged.length > 8 ? merged.slice(0, 8) : merged;
  }

  private isHighResVideoTarget(target: ProxyTrackTarget): boolean {
    if (target.isAudio) {
      return false;
    }
    return target.qualityId >= 112 || target.height >= 1440 || target.width >= 2560 || target.bandwidth >= 4500000;
  }

  private isUltraHighResTarget(target: ProxyTrackTarget): boolean {
    if (target.isAudio) {
      return false;
    }
    return isUltraHighResDashTrack(target.qualityId, target.width, target.height, target.bandwidth);
  }

  private isSpeedBoostAccelTarget(target: ProxyTrackTarget): boolean {
    if (target.isAudio) {
      return false;
    }
    return target.qualityId >= 80 || target.height >= 1080 || target.width >= 1920 || target.bandwidth >= 2500000;
  }

  private estimateDemandKbps(sess: DashProxySession | undefined, target?: ProxyTrackTarget): number {
    const speed: number = sess !== undefined && sess.playbackSpeed > 1.0 ? sess.playbackSpeed : 1.0;
    if (target === undefined || target.isAudio) {
      return 0;
    }
    let trackKbps: number = 0;
    if (target.bandwidth > 0) {
      trackKbps = target.bandwidth / 8192;
    } else if (target.qualityId >= 127) {
      trackKbps = 3500;
    } else if (target.qualityId >= 120) {
      trackKbps = 1800;
    } else if (target.qualityId >= 112) {
      trackKbps = 850;
    } else if (target.qualityId >= 80) {
      trackKbps = 400;
    }
    return trackKbps * speed;
  }

  /** 根据实测视频大块吞吐与当前码率x倍速需求判定节点快慢：高速晋升热节点，限速软降权，避免慢节点锁死高清/倍速播放 */
  private evaluateVideoChunkSpeed(
    url: string,
    bytes: number,
    elapsedMs: number,
    sess?: DashProxySession,
    target?: ProxyTrackTarget,
    workerCount: number = 1
  ): boolean {
    if (bytes < VIDEO_SPEED_SAMPLE_MIN_BYTES || elapsedMs < 150) {
      return false;
    }
    const isCell: boolean = NetUtil.isCellular();
    const totalDemandKbps: number = this.estimateDemandKbps(sess, target);
    const safeWorkers: number = Math.max(1, Math.floor(workerCount));
    const verdict: ChunkSpeedVerdict = evaluateChunkThroughput({
      bytes: bytes,
      elapsedMs: elapsedMs,
      isCellular: isCell,
      demandKbps: totalDemandKbps,
      workerCount: safeWorkers
    });
    if (verdict === 'fast') {
      NetUtil.reportHostSuccess(url, true);
      return false;
    }
    if (verdict === 'slow') {
      const kbps: number = (bytes / 1024) / (elapsedMs / 1000);
      NetUtil.reportHostSlow(url);
      DiagLog.record('PROXY', 'slow-cdn rotate host=' + NetUtil.extractHost(url) + ' kbps=' + String(Math.round(kbps)) +
        (safeWorkers > 1 ? (' w=' + String(safeWorkers)) : ''));
      return true;
    }
    return false;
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
    if (existing !== undefined && !existing.failed && !existing.aborted &&
      (existing.maxEnd >= clampedEnd || existing.activeReaders > 0)) {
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
      activeUrl: '',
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
    const targetBytes: number = slot.maxEnd + 1;
    const rangeHdr: string = 'bytes=0-' + String(slot.maxEnd);

    for (let ui = 0; ui < slot.urls.length; ui++) {
      if (slot.aborted) {
        slot.done = true;
        slot.failed = true;
        this.wakeSlotWaiters(slot);
        return;
      }
      const holder: RefCountedRcpSession = this.acquireMediaSession();
      const sess: rcp.Session = holder.session;
      const candidateUrl: string = slot.urls[ui];
      slot.activeUrl = candidateUrl;
      let aborted: boolean = false;
      let upstreamStatus: number = 0;
      let inRedirectResponse: boolean = false;
      let headerAccepted: boolean = false;
      let receivedContentRange: boolean = false;
      let mergedHeaders: Record<string, string> = {};
      let sawRemoteError: boolean = false;
      const fetchStartMs: number = Date.now();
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

      const tryApplyPrewarmHeaders = (allowPlain200Fallback: boolean): boolean => {
        if (this.isRejectedErrorHeader(mergedHeaders, rangeHdr)) {
          sawRemoteError = true;
          return false;
        }
        const cr: string = mergedHeaders['content-range'] ?? '';
        if (cr !== '') {
          const crBounds: ParsedByteRange | null = parseContentRangeBounds(cr);
          const totalFromCr: number = parseContentRangeTotal(cr);
          if (crBounds !== null && crBounds.start !== 0) {
            sawRemoteError = true;
            return false;
          }
          if (crBounds !== null && totalFromCr > 0) {
            receivedContentRange = true;
            slot.totalSize = totalFromCr;
          }
        } else if (allowPlain200Fallback && upstreamStatus === 200 && mergedHeaders['content-length'] !== undefined) {
          // 严禁在 upstreamStatus===0 或 206 尚未收到 Content-Range 时误把单块 Content-Length 当成整文件 totalSize（否则音轨被截断静音）
          const parsedLen: number = Number(mergedHeaders['content-length'].trim());
          if (Number.isFinite(parsedLen) && parsedLen > 0) {
            slot.totalSize = Math.floor(parsedLen);
          }
        }
        if (mergedHeaders['content-type'] !== undefined && mergedHeaders['content-type'] !== '') {
          slot.contentType = mergedHeaders['content-type'];
        }
        if (slot.totalSize > 0) {
          slot.resolvedUrl = candidateUrl;
          slot.headerReady = true;
          headerAccepted = true;
          NetUtil.reportHostSuccess(candidateUrl, false);
          this.wakeSlotWaiters(slot);
        }
        return true;
      };

      const events: rcp.HttpEventsHandler = {
        onStatusCodeReceive: (code: number) => {
          upstreamStatus = code;
          if (code >= 300 && code < 400) {
            inRedirectResponse = true;
            mergedHeaders = {};
            return;
          }
          if (code >= 200 && code < 300) {
            // 绝不在 200/206 时清空 mergedHeaders，避免 API 20+ onStatusCodeReceive 晚于 onHeaderReceive 触发把 Content-Range 擦空
            inRedirectResponse = false;
            return;
          }
          if (code >= 400) {
            sawRemoteError = true;
            cancelReq();
          }
        },
        onHeaderReceive: (rawHdr: rcp.ResponseHeaders) => {
          if (aborted || slot.aborted) {
            cancelReq();
            return;
          }
          if (upstreamStatus >= 400) {
            sawRemoteError = true;
            cancelReq();
            return;
          }
          const hm: Record<string, string> = this.normalizeHeaderMap(rawHdr);
          const hasLocation: boolean = (hm['location'] ?? '') !== '';
          const hasCr: boolean = (hm['content-range'] ?? '') !== '';
          if (hasCr) {
            inRedirectResponse = false;
          }
          if ((inRedirectResponse && !hasCr) || (hasLocation && !hasCr)) {
            mergedHeaders = {};
            return;
          }
          this.mergeNormalizedHeaders(mergedHeaders, hm);
          if (!tryApplyPrewarmHeaders(false)) {
            cancelReq();
          }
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
          if (!headerAccepted) {
            if (!tryApplyPrewarmHeaders(true) || slot.totalSize <= 0) {
              sawRemoteError = true;
              cancelReq();
              return len;
            }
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
            connectMs: 2500,
            transferMs: 10000,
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
        if (!slot.aborted && !aborted) {
          sawRemoteError = true;
        }
      } finally {
        if (slot.cancelFn === cancelReq) {
          slot.cancelFn = null;
        }
        this.releaseMediaSession(holder);
      }
      if (slot.aborted) {
        slot.done = true;
        slot.failed = true;
        this.wakeSlotWaiters(slot);
        return;
      }
      if (slot.receivedBytes > 0 && slot.totalSize > 0) {
        const expectedPrewarmBytes: number = Math.min(targetBytes, slot.totalSize);
        const partialFail: boolean = sawRemoteError || (slot.receivedBytes < expectedPrewarmBytes && !aborted);
        if (partialFail) {
          // 预热中途断链/超时时绝不可继续锁定该故障节点，立即降权并清空 resolvedUrl 让后续分片切至健康镜像
          this.reportUpstreamErrorUrl(candidateUrl, upstreamStatus);
          if (slot.resolvedUrl === candidateUrl) {
            slot.resolvedUrl = '';
          }
        } else {
          const isAudioPrewarm: boolean = slot.contentType.toLowerCase().indexOf('audio') >= 0 ||
            defaultMime.toLowerCase().indexOf('audio') >= 0;
          if (!isAudioPrewarm && slot.receivedBytes >= VIDEO_SPEED_SAMPLE_MIN_BYTES) {
            const isSlow: boolean = this.evaluateVideoChunkSpeed(candidateUrl, slot.receivedBytes, Date.now() - fetchStartMs);
            if (isSlow && slot.urls.length > 1) {
              slot.resolvedUrl = '';
            }
          }
        }
        slot.done = true;
        slot.failed = false;
        this.evictHeadCache(slot.key);
        this.wakeSlotWaiters(slot);
        return;
      }
      if (sawRemoteError || upstreamStatus >= 400) {
        this.reportUpstreamErrorUrl(candidateUrl, upstreamStatus);
      }
    }

    slot.done = true;
    slot.failed = true;
    this.wakeSlotWaiters(slot);
  }

  private getMediaSession(): rcp.Session {
    if (this.mediaSessionHolder === null || this.mediaSessionHolder.retired) {
      this.mediaSessionHolder = {
        session: rcp.createSession({
          connectionConfiguration: {
            maxConnectionsPerHost: 16,
            maxTotalConnections: 48
          },
          requestConfiguration: {
            transfer: {
              autoRedirect: true,
              timeout: {
                connectMs: 4000,
                transferMs: 30000
              }
            }
          }
        }),
        inFlight: 0,
        retired: false
      };
    }
    return this.mediaSessionHolder.session;
  }

  private mergeNormalizedHeaders(target: Record<string, string>, incoming: Record<string, string>): void {
    const ks: string[] = Object.keys(incoming);
    for (let i = 0; i < ks.length; i++) {
      const k: string = ks[i];
      target[k] = incoming[k];
    }
  }

  private createWriterForTarget(
    conn: socket.TCPSocketConnection,
    target: ProxyTrackTarget,
    isConnDead: () => boolean,
    onWriteError: () => void
  ): CoalescedTcpWriter {
    if (target.isAudio) {
      return new CoalescedTcpWriter(
        conn,
        isConnDead,
        onWriteError,
        AUDIO_TCP_SEND_SLICE,
        AUDIO_WRITER_HIGH_WATER,
        AUDIO_WRITER_LOW_WATER
      );
    }
    if (this.isUltraHighResTarget(target)) {
      return new CoalescedTcpWriter(
        conn,
        isConnDead,
        onWriteError,
        UHD_VIDEO_TCP_SEND_SLICE,
        UHD_VIDEO_WRITER_HIGH_WATER,
        UHD_VIDEO_WRITER_LOW_WATER
      );
    }
    if (this.isHighResVideoTarget(target)) {
      return new CoalescedTcpWriter(
        conn,
        isConnDead,
        onWriteError,
        HIGHRES_VIDEO_TCP_SEND_SLICE,
        HIGHRES_VIDEO_WRITER_HIGH_WATER,
        HIGHRES_VIDEO_WRITER_LOW_WATER
      );
    }
    return new CoalescedTcpWriter(
      conn,
      isConnDead,
      onWriteError,
      VIDEO_TCP_SEND_SLICE,
      VIDEO_WRITER_HIGH_WATER,
      VIDEO_WRITER_LOW_WATER
    );
  }

  private sleepAbortable(
    ms: number,
    isConnDead: () => boolean,
    setActiveCancel: (fn: (() => void) | null) => void,
    writer: CoalescedTcpWriter
  ): Promise<void> {
    if (ms <= 0 || isConnDead() || writer.hasError()) {
      return Promise.resolve();
    }
    return new Promise<void>((resolve: () => void) => {
      let finished: boolean = false;
      const done = (): void => {
        if (finished) {
          return;
        }
        finished = true;
        clearTimeout(timer);
        setActiveCancel(() => {
          writer.abort();
        });
        resolve();
      };
      const timer: number = setTimeout(done, ms);
      setActiveCancel(() => {
        writer.abort();
        done();
      });
    });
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

  private createVideoPrewarmSlot(vt: VideoStreamTrack, mime: string, compactCell: boolean): TrackHeadSlot | null {
    if (vt.baseUrl === '') {
      return null;
    }
    const end: number = compactCell ? computeTrackSidxEnd(vt) + STORY_CELL_VIDEO_HEAD_BYTES : computeVideoPrewarmEnd(vt);
    return this.prewarmTrackUrl(vt.baseUrl, mime, end, vt.backupUrls);
  }

  private createAudioPrewarmSlot(at: VideoStreamTrack, mime: string, compactCell: boolean): TrackHeadSlot | null {
    if (at.baseUrl === '') {
      return null;
    }
    const end: number = compactCell ? computeTrackSidxEnd(at) + STORY_CELL_AUDIO_HEAD_BYTES : computeAudioPrewarmEnd(at);
    return this.prewarmTrackUrl(at.baseUrl, mime, end, at.backupUrls);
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
    const dvSupported: boolean = SafeArea.isDisplayDolbyVisionSupported();
    const dvMode: string = normalizeDolbyVisionMode(PrefsStore.settings().dolbyVisionMode);
    const mpdXml: string = buildBiliDashMpdMulti(bundle, videoTracks, selectedAudio, [], '', dvSupported, dvMode);
    let aTarget: ProxyTrackTarget | null = null;
    if (selectedAudio !== null && selectedAudio.baseUrl !== '') {
      const aMime: string = selectedAudio.mimeType !== '' ? selectedAudio.mimeType : 'audio/mp4';
      aTarget = {
        primaryUrl: selectedAudio.baseUrl,
        backupUrls: selectedAudio.backupUrls,
        mimeType: aMime,
        head: null,
        redirectSegments: false,
        isAudio: true,
        patchCompatDvInit: false,
        bandwidth: selectedAudio.bandwidth,
        qualityId: selectedAudio.id,
        width: 0,
        height: 0,
        totalSize: -1,
        contentType: aMime,
        rollingBlocks: [],
        rollingSeq: 0,
        lastReadOffset: 0,
        readAheadAnchor: 0
      };
    }
    this.registerSession(sid, {
      boundPort: this.port,
      mpdXml: mpdXml,
      videoTargets: [],
      audioTarget: aTarget,
      primaryHit: false,
      backupHit: false,
      ramHits: 0,
      upstreamErrors: 0,
      lastVideoUrl: '',
      lastAudioUrl: '',
      playbackSpeed: 1.0,
      compactBufferMode: false,
      isStandaloneAudio: false,
      lastDeliveryMs: 0,
      activeUpstreamFetches: 0
    });
    return prefix + '/stream_' + String(sid) + '.mpd';
  }

  /** 返回指定会话的非重定向本机音频代理 URL，供原生保调音频侧路引擎直接读取（自动注入 Referer/UA 与多 CDN 容灾） */
  getSessionAudioProxyUrl(sid: number): string {
    if (!this.started || this.port <= 0 || sid <= 0) {
      return '';
    }
    const sess: DashProxySession | undefined = this.sessions.get(sid);
    if (sess === undefined || sess.boundPort !== this.port ||
      sess.audioTarget === null || sess.audioTarget.primaryUrl === '') {
      return '';
    }
    return 'http://127.0.0.1:' + String(this.port) + '/seg/' + String(sid) + '/a_proxy.m4s';
  }

  /** 为直链 MP4 或纯音频流发布独立本机音频代理会话，供原生保调侧路引擎以普通 HTTP Range 读取 */
  async publishStandaloneAudioProxy(
    primaryUrl: string,
    backupUrls: string[] = [],
    mimeType: string = 'audio/mp4'
  ): Promise<number> {
    if (primaryUrl === '') {
      return 0;
    }
    await this.ensureHealthy();
    if (!this.started || this.port <= 0) {
      return 0;
    }
    const sid: number = ++this.seq;
    const cleanMime: string = mimeType !== '' ? mimeType : 'audio/mp4';
    const aTarget: ProxyTrackTarget = {
      primaryUrl: primaryUrl,
      backupUrls: backupUrls,
      mimeType: cleanMime,
      head: null,
      redirectSegments: false,
      isAudio: true,
      patchCompatDvInit: false,
      bandwidth: 0,
      qualityId: 0,
      width: 0,
      height: 0,
      totalSize: -1,
      contentType: cleanMime,
      rollingBlocks: [],
      rollingSeq: 0,
      lastReadOffset: 0,
      readAheadAnchor: 0
    };
    this.registerSession(sid, {
      boundPort: this.port,
      mpdXml: '',
      videoTargets: [],
      audioTarget: aTarget,
      primaryHit: false,
      backupHit: false,
      ramHits: 0,
      upstreamErrors: 0,
      lastVideoUrl: '',
      lastAudioUrl: '',
      playbackSpeed: 1.0,
      compactBufferMode: false,
      isStandaloneAudio: true,
      lastDeliveryMs: 0,
      activeUpstreamFetches: 0
    });
    return sid;
  }

  /** 混合模式（保留兼容接口） */
  async publishHybridDashSession(
    bundle: PlayStreamBundle,
    videoTracks: VideoStreamTrack[],
    selectedAudio: VideoStreamTrack | null,
    initialSpeed: number = 1.0,
    compactBufferMode: boolean = false
  ): Promise<string> {
    return this.publishLocalMpdSession(bundle, videoTracks, selectedAudio, true, false, initialSpeed, compactBufferMode);
  }

  /**
   * 旗舰流式 RAM 预热 + 滑动预读加速代理模式：
   * - 复用 PlayPreloadCache 已在转场期间预热好的首段 RAM 缓冲，并无缝衔接多镜像 640KB 视频 / 1MB 音频滑动预读；
   * - 支持流式增量唤醒、HTTP 206 前缀无缝拼接、冷跳双镜像对冲、合并回环写入泵与多 CDN 自动故障转移。
   */
  async publishProxyDashSession(
    bundle: PlayStreamBundle,
    videoTracks: VideoStreamTrack[],
    selectedAudio: VideoStreamTrack | null,
    seekStart: boolean = false,
    initialSpeed: number = 1.0,
    compactBufferMode: boolean = false
  ): Promise<string> {
    return this.publishLocalMpdSession(bundle, videoTracks, selectedAudio, false, seekStart, initialSpeed, compactBufferMode);
  }

  private async publishLocalMpdSession(
    bundle: PlayStreamBundle,
    videoTracks: VideoStreamTrack[],
    selectedAudio: VideoStreamTrack | null,
    redirectSegments: boolean,
    seekStart: boolean = false,
    initialSpeed: number = 1.0,
    compactBufferMode: boolean = false
  ): Promise<string> {
    if (videoTracks.length === 0) {
      return '';
    }
    await this.ensureStarted();
    if (this.port <= 0) {
      return '';
    }
    const sid: number = ++this.seq;
    const neededKeys: Set<string> = new Set<string>();
    for (let i = 0; i < videoTracks.length; i++) {
      if (videoTracks[i].baseUrl !== '') {
        neededKeys.add(canonicalSlotKey(videoTracks[i].baseUrl));
      }
    }
    if (selectedAudio !== null && selectedAudio.baseUrl !== '') {
      neededKeys.add(canonicalSlotKey(selectedAudio.baseUrl));
    }
    // 新会话发布前解绑旧会话槽位并立即中止/回收不再使用的非引用预热缓冲，避免连续切视频/连返时旧 2.5~4MB 槽滞留原生堆
    const staleKeys: string[] = [];
    this.headCache.forEach((s: TrackHeadSlot, k: string) => {
      if (s.activeReaders === 0) {
        if (!neededKeys.has(k) && !this.isSlotReferencedByOtherSession(k, 0)) {
          s.pinned = false;
          if (!s.done && s.cancelFn !== null) {
            s.aborted = true;
            s.done = true;
            s.failed = true;
            s.cancelFn();
          }
          this.wakeSlotWaiters(s);
          staleKeys.push(k);
        } else {
          s.pinned = false;
        }
      }
    });
    for (let i = 0; i < staleKeys.length; i++) {
      this.removeSlotFromCache(staleKeys[i]);
    }
    const prefix: string = 'http://127.0.0.1:' + String(this.port);
    const dvSupported: boolean = SafeArea.isDisplayDolbyVisionSupported();
    const dvMode: string = normalizeDolbyVisionMode(PrefsStore.settings().dolbyVisionMode);
    const vOverrides: string[] = [];
    const vTargets: ProxyTrackTarget[] = [];
    const compactCell: boolean = compactBufferMode && NetUtil.isCellular();
    for (let i = 0; i < videoTracks.length; i++) {
      const vt: VideoStreamTrack = videoTracks[i];
      vOverrides.push(prefix + '/seg/' + String(sid) + '/v_' + String(i) + '.m4s');
      const mime: string = vt.mimeType !== '' ? vt.mimeType : 'video/mp4';
      const patchDvInit: boolean = !dvSupported && dvMode !== DOLBY_VISION_MODE_DOWNGRADE &&
        needsDolbyVisionBaseLayerNormalize(vt.codecs);
      // 播中切换清晰度 / 断点续播（seekStart=true）仅预热 init+sidx，严禁拉取无用的 0:00 2.5MB 首段挤占跳转分片带宽
      const head: TrackHeadSlot | null = (i === 0 && !seekStart)
        ? this.createVideoPrewarmSlot(vt, mime, compactCell)
        : this.prewarmTrackUrl(vt.baseUrl, mime, computeTrackSidxEnd(vt), vt.backupUrls, true);
      vTargets.push({
        primaryUrl: vt.baseUrl,
        backupUrls: vt.backupUrls,
        mimeType: mime,
        head: head,
        redirectSegments: redirectSegments,
        isAudio: false,
        patchCompatDvInit: patchDvInit,
        bandwidth: vt.bandwidth,
        qualityId: vt.id,
        width: vt.width,
        height: vt.height,
        totalSize: head !== null && head.totalSize > 0 ? head.totalSize : -1,
        contentType: mime,
        rollingBlocks: [],
        rollingSeq: 0,
        lastReadOffset: 0,
        readAheadAnchor: 0
      });
    }
    let aProxy: string = '';
    let aTarget: ProxyTrackTarget | null = null;
    if (selectedAudio !== null && selectedAudio.baseUrl !== '') {
      aProxy = prefix + '/seg/' + String(sid) + '/a.m4s';
      const aMime: string = selectedAudio.mimeType !== '' ? selectedAudio.mimeType : 'audio/mp4';
      const aHead: TrackHeadSlot | null = seekStart
        ? this.prewarmTrackUrl(selectedAudio.baseUrl, aMime, computeTrackSidxEnd(selectedAudio), selectedAudio.backupUrls, true)
        : this.createAudioPrewarmSlot(selectedAudio, aMime, compactCell);
      aTarget = {
        primaryUrl: selectedAudio.baseUrl,
        backupUrls: selectedAudio.backupUrls,
        mimeType: aMime,
        head: aHead,
        redirectSegments: redirectSegments,
        isAudio: true,
        patchCompatDvInit: false,
        bandwidth: selectedAudio.bandwidth,
        qualityId: selectedAudio.id,
        width: 0,
        height: 0,
        totalSize: aHead !== null && aHead.totalSize > 0 ? aHead.totalSize : -1,
        contentType: aMime,
        rollingBlocks: [],
        rollingSeq: 0,
        lastReadOffset: 0,
        readAheadAnchor: 0
      };
    }
    const mpdXml: string = buildBiliDashMpdMulti(bundle, videoTracks, selectedAudio, vOverrides, aProxy, dvSupported, dvMode);
    const cleanInitSpeed: number = Number.isFinite(initialSpeed) && initialSpeed > 0 ? initialSpeed : 1.0;
    this.registerSession(sid, {
      boundPort: this.port,
      mpdXml: mpdXml,
      videoTargets: vTargets,
      audioTarget: aTarget,
      primaryHit: false,
      backupHit: false,
      ramHits: 0,
      upstreamErrors: 0,
      lastVideoUrl: '',
      lastAudioUrl: '',
      playbackSpeed: cleanInitSpeed,
      compactBufferMode: compactBufferMode,
      isStandaloneAudio: false,
      lastDeliveryMs: 0,
      activeUpstreamFetches: 0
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
      upstreamErrors: 0,
      lastVideoUrl: '',
      lastAudioUrl: '',
      playbackSpeed: 1.0,
      compactBufferMode: false,
      isStandaloneAudio: false,
      lastDeliveryMs: 0,
      activeUpstreamFetches: 0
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

  private resolveActiveRollingSessionId(): number {
    if (this.activeForegroundSid > 0) {
      const cur: DashProxySession | undefined = this.sessions.get(this.activeForegroundSid);
      if (cur !== undefined && !cur.isStandaloneAudio && cur.playingSinceMs !== 0) {
        return this.activeForegroundSid;
      }
      this.activeForegroundSid = 0;
    }
    for (let i = this.sessionOrder.length - 1; i >= 0; i--) {
      const candId: number = this.sessionOrder[i];
      const cand: DashProxySession | undefined = this.sessions.get(candId);
      if (cand !== undefined && !cand.isStandaloneAudio && cand.playingSinceMs !== 0) {
        this.activeForegroundSid = candId;
        return candId;
      }
    }
    return 0;
  }

  /** 暂停立即让出预读权；仅停止无人消费的后台块，保留已完成缓存和前台 Range。 */
  setCompactPlaybackActive(sid: number, active: boolean): void {
    const sess: DashProxySession | undefined = this.sessions.get(sid);
    if (sess === undefined || !sess.compactBufferMode) {
      return;
    }
    if (active) {
      if (sess.playingSinceMs === undefined || sess.playingSinceMs === 0) {
        sess.playingSinceMs = Date.now();
      }
      if (sid !== this.activeForegroundSid) {
        this.promoteRollingForegroundSession(sid);
      }
    } else {
      sess.playingSinceMs = 0;
      this.abortInFlightBackgroundBlocksForSession(sess, true);
      if (sid === this.activeForegroundSid) {
        this.activeForegroundSid = 0;
      }
    }
  }

  private promoteRollingForegroundSession(sid: number): void {
    this.sessions.forEach((oldSess: DashProxySession, oldSid: number) => {
      if (oldSid !== sid && !oldSess.isStandaloneAudio) {
        this.abortInFlightBackgroundBlocksForSession(oldSess);
      }
    });
    this.activeForegroundSid = sid;
  }

  private abortInFlightBackgroundBlocksForSession(sess: DashProxySession, speculativeOnly: boolean = false): void {
    const abortTrack = (target: ProxyTrackTarget | null): void => {
      if (target === null || target.rollingBlocks.length === 0) {
        return;
      }
      for (let i = target.rollingBlocks.length - 1; i >= 0; i--) {
        const b: RollingCacheBlock = target.rollingBlocks[i];
        if (!b.done && b.activeReaders === 0 && (!speculativeOnly || !b.priorityDemand)) {
          b.aborted = true;
          b.done = true;
          if (b.cancelWorkerFn !== null) {
            try {
              b.cancelWorkerFn();
            } catch (_cw) {
            }
          }
          if (b.cancelAttemptFn !== null) {
            try {
              b.cancelAttemptFn();
            } catch (_ca) {
            }
          }
          this.wakeRollingBlockWaiters(b);
          this.releaseRollingBlockBytes(b);
          target.rollingBlocks.splice(i, 1);
        }
      }
    };
    for (let i = 0; i < sess.videoTargets.length; i++) {
      abortTrack(sess.videoTargets[i]);
    }
    abortTrack(sess.audioTarget);
  }

  private registerSession(sid: number, sess: DashProxySession): void {
    const curFgSid: number = this.resolveActiveRollingSessionId();
    const curFgAgeMs: number = curFgSid > 0 ? this.getSessionLastDeliveryAgeMs(curFgSid) : -1;
    const promoteFg: boolean = shouldPromoteRollingForegroundSession(
      sess.isStandaloneAudio,
      sess.compactBufferMode,
      curFgSid,
      curFgAgeMs
    );
    if (promoteFg) {
      // 新前台播放会话注册时，立即中止旧后台会话（如退居栈底的 StoryPage）仍在运行的后台滑动预读，避免抢占当前视频带宽
      this.promoteRollingForegroundSession(sid);
    }
    this.sessions.set(sid, sess);
    this.sessionOrder.push(sid);
    while (this.sessionOrder.length > MAX_PROXY_SESSIONS) {
      const oldId: number | undefined = this.sessionOrder.shift();
      if (oldId !== undefined) {
        this.abortConnectionsForSession(oldId);
        const evicted: DashProxySession | undefined = this.sessions.get(oldId);
        if (evicted !== undefined) {
          for (let i = 0; i < evicted.videoTargets.length; i++) {
            this.clearTargetRollingBlocks(evicted.videoTargets[i]);
          }
          if (evicted.audioTarget !== null) {
            this.clearTargetRollingBlocks(evicted.audioTarget);
          }
        }
        this.sessions.delete(oldId);
        if (this.activeForegroundSid === oldId) {
          this.activeForegroundSid = 0;
        }
      }
    }
  }

  private async sendBytesChunked(conn: socket.TCPSocketConnection, data: Uint8Array): Promise<void> {
    if (data.byteLength <= VIDEO_TCP_SEND_SLICE) {
      await conn.send({ data: toExactArrayBuffer(data) });
      return;
    }
    let off: number = 0;
    const total: number = data.byteLength;
    while (off < total) {
      const end: number = Math.min(off + VIDEO_TCP_SEND_SLICE, total);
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
    this.recordSessionActiveUrl(sess, target, slot.resolvedUrl !== '' ? slot.resolvedUrl : slot.activeUrl);
  }

  /**
   * 统一流式 RAM 命中 + 实时跟流 + HTTP 206 前缀无缝拼接：
   * - 微小元数据请求（init/sidx <= 64KB）：<1ms 合并单包回环吐出；
   * - 常规首分片 / 大范围 / 开放区间请求：响应头就绪瞬间即开始从 RAM 实时边下边吐，零等待整段下完、零重复拉流，
   *   超出预热窗口（1.5~4MB）时再无缝衔接尾段代理续传剩余字节。
   */
  private async tryServeFromHeadCache(
    conn: socket.TCPSocketConnection,
    sid: number,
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
      // 快路径：init / sidx 等 <=64KB 小块元数据，必须确保已知完整 totalSize 才直出（绝不输出 Content-Range: bytes S-E/* 破坏 HiStreamer 解析）
      const isTinyMeta: boolean = isRangeReq && parsed.end >= 0 && parsed.end <= slot.maxEnd &&
        (parsed.end - parsed.start + 1) <= 65536;
      if (isTinyMeta) {
        if ((slot.receivedBytes <= parsed.end || slot.totalSize <= 0) && !slot.done) {
          await this.waitForSlotProgress(slot, parsed.end + 1, true, 2400, isConnDead);
        }
        if (isConnDead()) {
          return true;
        }
        if (slot.failed || slot.aborted || slot.totalSize <= 0 || slot.chunks.length === 0) {
          if (!slot.done && slot.totalSize <= 0 && slot.activeUrl !== '') {
            NetUtil.reportHostSlow(slot.activeUrl);
            slot.resolvedUrl = '';
          }
          return false;
        }
        if (target.totalSize <= 0) {
          target.totalSize = slot.totalSize;
        }
        if (slot.contentType !== '') {
          target.contentType = slot.contentType;
        }
        let serveEnd: number = parsed.end;
        if (serveEnd >= slot.receivedBytes) {
          if (slot.done && slot.receivedBytes === slot.totalSize && parsed.start < slot.receivedBytes) {
            serveEnd = slot.receivedBytes - 1;
          } else {
            return false;
          }
        }
        const sliceLen: number = serveEnd - parsed.start + 1;
        const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
        const respHdr: string =
          'HTTP/1.1 206 Partial Content\r\n' +
          'Content-Type: ' + slot.contentType + '\r\n' +
          'Accept-Ranges: bytes\r\n' +
          'Access-Control-Allow-Origin: *\r\n' +
          'Content-Range: bytes ' + String(parsed.start) + '-' + String(serveEnd) + '/' + String(slot.totalSize) + '\r\n' +
          'Content-Length: ' + String(sliceLen) + '\r\n' +
          'Connection: close\r\n\r\n';
        const hdrBytes: Uint8Array = enc.encodeInto(respHdr);
        const bodySlice: Uint8Array = this.copySlotRange(slot, parsed.start, serveEnd);
        if (parsed.start === 0 && target.patchCompatDvInit && bodySlice.byteLength >= 64) {
          const dvRes: Mp4DvInitInspectResult = inspectAndPatchMp4InitDolbyVision(bodySlice, true);
          if (dvRes.patched) {
            DiagLog.record('PROXY', 'dv-init-patch ' + dvRes.sampleEntryFourCc + '->' + dvRes.patchedToFourCc +
              ' p=' + String(dvRes.dvProfile) + ' ccid=' + String(dvRes.blCompatId));
          }
        }
        const merged: Uint8Array = new Uint8Array(hdrBytes.byteLength + bodySlice.byteLength);
        merged.set(hdrBytes, 0);
        merged.set(bodySlice, hdrBytes.byteLength);
        await this.sendBytesChunked(conn, merged);
        if (sess !== undefined) {
          sess.lastDeliveryMs = Date.now();
        }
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
        if (!slot.done && slot.totalSize <= 0 && slot.activeUrl !== '') {
          NetUtil.reportHostSlow(slot.activeUrl);
          slot.resolvedUrl = '';
        }
        return false;
      }
      // 若此时首字节尚未抵达且预热已结束，回退常规代理避免写出空响应头
      if (slot.done && slot.receivedBytes <= parsed.start) {
        return false;
      }

      if (target.totalSize <= 0) {
        target.totalSize = slot.totalSize;
      }
      if (slot.contentType !== '') {
        target.contentType = slot.contentType;
      }
      const actualEnd: number = parsed.end >= 0
        ? Math.min(parsed.end, slot.totalSize - 1)
        : (slot.totalSize - 1);
      if (actualEnd < parsed.start) {
        return false;
      }
      target.lastReadOffset = parsed.start;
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
      const writer: CoalescedTcpWriter = this.createWriterForTarget(conn, target, isConnDead, () => {
        writerDead = true;
        this.wakeSlotWaiters(slot);
      });
      setActiveCancel(() => {
        writer.abort();
        this.wakeSlotWaiters(slot);
      });
      try {
        writer.enqueue(enc.encodeInto(respHdr));
        if (sess !== undefined) {
          sess.lastDeliveryMs = Date.now();
        }
        this.recordSlotHit(sess, target, slot);

        let cursor: number = parsed.start;
        const slotCapEnd: number = Math.min(actualEnd, slot.maxEnd);
        let rateWinStartMs: number = Date.now();
        let rateWinStartBytes: number = cursor;
        while (cursor <= slotCapEnd && !isConnDead() && !writerDead && !writer.hasError()) {
          if (slot.receivedBytes > cursor) {
            if (slot.chunks.length === 0) {
              break;
            }
            // 若该轨需对 fMP4 init 盒做 Profile 8 兼容层 FourCC 归一化，首块从 0 起读时确保完整覆盖 moov/stsd（<=8KB）再写出
            if (cursor === 0 && target.patchCompatDvInit && !slot.done &&
              slot.receivedBytes < Math.min(slotCapEnd + 1, 8192)) {
              await this.waitForSlotProgress(slot, Math.min(slotCapEnd + 1, 8192), false, 1200, isConnDead);
              if (slot.chunks.length === 0 || isConnDead() || writerDead || writer.hasError()) {
                break;
              }
            }
            const chunkEnd: number = Math.min(slotCapEnd, slot.receivedBytes - 1);
            const sliceBytes: Uint8Array = this.copySlotRange(slot, cursor, chunkEnd);
            if (cursor === 0 && target.patchCompatDvInit && sliceBytes.byteLength >= 64) {
              const dvRes: Mp4DvInitInspectResult = inspectAndPatchMp4InitDolbyVision(sliceBytes, true);
              if (dvRes.patched) {
                DiagLog.record('PROXY', 'dv-init-stream-patch ' + dvRes.sampleEntryFourCc + '->' + dvRes.patchedToFourCc +
                  ' p=' + String(dvRes.dvProfile) + ' ccid=' + String(dvRes.blCompatId));
              }
            }
            writer.enqueue(sliceBytes);
            if (sess !== undefined) {
              sess.lastDeliveryMs = Date.now();
            }
            cursor = chunkEnd + 1;
            const nowWin: number = Date.now();
            if ((nowWin - rateWinStartMs) >= 1200) {
              if (!slot.done && shouldBreakSlowPrewarmWait(cursor - rateWinStartBytes, nowWin - rateWinStartMs, NetUtil.isCellular())) {
                const stalledUrl: string = slot.resolvedUrl !== '' ? slot.resolvedUrl : slot.activeUrl;
                if (stalledUrl !== '') {
                  NetUtil.reportHostSlow(stalledUrl);
                }
                slot.resolvedUrl = '';
                break;
              }
              rateWinStartMs = nowWin;
              rateWinStartBytes = cursor;
            }
            if (writer.isBackpressured()) {
              await writer.waitForDrain();
            }
            continue;
          }
          if (slot.done) {
            break;
          }
          const prevBytes: number = slot.receivedBytes;
          const waitStartMs: number = Date.now();
          const isCellNow: boolean = NetUtil.isCellular();
          const cfgNow: AppSettings = PrefsStore.settings();
          const btrFastBreak: boolean = !target.isAudio &&
            (cfgNow.btrEnabled || (!isCellNow && cfgNow.smoothPriority !== 'on' && this.isUltraHighResTarget(target)));
          const waitBudgetMs: number = btrFastBreak ? 900 : (isCellNow ? 2200 : 1400);
          await this.waitForSlotProgress(slot, cursor + 1, false, waitBudgetMs, isConnDead);
          const nowAfterWait: number = Date.now();
          const deltaBytes: number = slot.receivedBytes - prevBytes;
          const waitElapsedMs: number = nowAfterWait - waitStartMs;
          const winElapsedMs: number = nowAfterWait - rateWinStartMs;
          const winDeltaBytes: number = Math.max(0, slot.receivedBytes - rateWinStartBytes);
          const zeroProgress: boolean = deltaBytes <= 0;
          const windowTrickle: boolean = winElapsedMs >= 1200 &&
            shouldBreakSlowPrewarmWait(winDeltaBytes, winElapsedMs, isCellNow);
          if (!slot.done && (zeroProgress || shouldBreakSlowPrewarmWait(deltaBytes, waitElapsedMs, isCellNow) || windowTrickle)) {
            // 预热槽零推进或 Wi-Fi 滑动窗口滴流（<64KB/s）：立刻软降权并清掉 resolvedUrl，杜绝单慢节点锁死 9~10 秒
            const stalledUrl: string = slot.resolvedUrl !== '' ? slot.resolvedUrl : slot.activeUrl;
            if (stalledUrl !== '') {
              NetUtil.reportHostSlow(stalledUrl);
            }
            slot.resolvedUrl = '';
            break;
          }
        }

        if (cursor <= actualEnd && !isConnDead() && !writerDead && !writer.hasError()) {
          const urls: string[] = this.buildCandidateUrls(target.primaryUrl, target.backupUrls, slot.resolvedUrl);
          await this.streamBoundedTailWithFailover(
            writer,
            sess,
            target,
            urls,
            cursor,
            actualEnd,
            isConnDead,
            setActiveCancel
          );
        }
      } finally {
        if (!isConnDead() && !writer.hasError()) {
          await writer.finish();
        }
      }
      if (sess !== undefined && !target.redirectSegments && !isConnDead() && !writer.hasError() && target.totalSize > 0) {
        const nextAnchor: number = Math.max(actualEnd + 1, slot.maxEnd + 1);
        target.readAheadAnchor = nextAnchor;
        this.pumpRollingReadAhead(sid, sess, target, nextAnchor);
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

  private toRollingMetas(blocks: RollingCacheBlock[]): RollingBlockMeta[] {
    const out: RollingBlockMeta[] = [];
    for (let i = 0; i < blocks.length; i++) {
      const b: RollingCacheBlock = blocks[i];
      out.push({
        id: b.id,
        start: b.start,
        end: b.end,
        receivedBytes: b.receivedBytes,
        done: b.done,
        failed: b.failed,
        aborted: b.aborted,
        activeReaders: b.activeReaders,
        lastAccessTs: b.lastAccessTs
      });
    }
    return out;
  }

  private wakeRollingBlockWaiters(block: RollingCacheBlock): void {
    if (block.waiters.length === 0) {
      return;
    }
    const list: Array<() => void> = block.waiters;
    block.waiters = [];
    for (let i = 0; i < list.length; i++) {
      list[i]();
    }
  }

  private waitForRollingBlockProgress(
    block: RollingCacheBlock,
    minBytes: number,
    needTotalSize: boolean,
    maxWaitMs: number,
    isConnDead: () => boolean
  ): Promise<void> {
    const satisfied = (): boolean => {
      if (isConnDead() || block.done || block.failed || block.aborted) {
        return true;
      }
      if (block.receivedBytes >= minBytes && (!needTotalSize || block.totalSize > 0)) {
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
          block.waiters.push(onTick);
        }
      };
      const timer: number = setTimeout(() => {
        doneOnce();
      }, maxWaitMs);
      block.waiters.push(onTick);
    });
  }

  private copyRollingBlockRange(block: RollingCacheBlock, startOffset: number, endOffset: number): Uint8Array {
    const relStart: number = startOffset - block.start;
    const relEnd: number = endOffset - block.start;
    const outLen: number = relEnd - relStart + 1;
    const out: Uint8Array = new Uint8Array(outLen);
    let cursor: number = 0;
    let outPos: number = 0;
    for (let i = 0; i < block.chunks.length && outPos < outLen; i++) {
      const c: Uint8Array = block.chunks[i];
      const cEnd: number = cursor + c.byteLength;
      if (cEnd > relStart && cursor <= relEnd) {
        const sOff: number = Math.max(0, relStart - cursor);
        const eOff: number = Math.min(c.byteLength, relEnd - cursor + 1);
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

  private releaseRollingBlockBytes(block: RollingCacheBlock): void {
    if (block.accountedBytes > 0) {
      this.totalRollingBytes = Math.max(0, this.totalRollingBytes - block.accountedBytes);
      block.accountedBytes = 0;
    }
    if (block.activeReaders === 0) {
      block.chunks = [];
      block.receivedBytes = 0;
    }
  }

  private clearTargetRollingBlocks(target: ProxyTrackTarget): void {
    if (target.rollingBlocks.length === 0) {
      return;
    }
    const blocks: RollingCacheBlock[] = target.rollingBlocks;
    target.rollingBlocks = [];
    for (let i = 0; i < blocks.length; i++) {
      const b: RollingCacheBlock = blocks[i];
      b.aborted = true;
      b.done = true;
      if (b.cancelWorkerFn !== null) {
        try {
          b.cancelWorkerFn();
        } catch (_cw) {
        }
      }
      if (b.cancelAttemptFn !== null) {
        try {
          b.cancelAttemptFn();
        } catch (_ca) {
        }
      }
      this.wakeRollingBlockWaiters(b);
      this.releaseRollingBlockBytes(b);
    }
  }

  private abortDistantRollingBlocks(target: ProxyTrackTarget, demandStart: number, plan: RollingCachePlan): void {
    if (target.rollingBlocks.length === 0) {
      return;
    }
    for (let i = target.rollingBlocks.length - 1; i >= 0; i--) {
      const b: RollingCacheBlock = target.rollingBlocks[i];
      if (b.activeReaders > 0) {
        continue;
      }
      const isDead: boolean = b.failed || b.aborted;
      const isDistantInFlight: boolean = !b.done &&
        shouldAbortDistantBlock(b.start, b.end, demandStart, plan.keepBehindBytes, plan.readAheadBytes);
      if (isDead || isDistantInFlight) {
        b.aborted = true;
        b.done = true;
        if (b.cancelWorkerFn !== null) {
          try {
            b.cancelWorkerFn();
          } catch (_cw) {
          }
        }
        if (b.cancelAttemptFn !== null) {
          try {
            b.cancelAttemptFn();
          } catch (_ca) {
          }
        }
        this.wakeRollingBlockWaiters(b);
        this.releaseRollingBlockBytes(b);
        target.rollingBlocks.splice(i, 1);
      }
    }
  }

  private evictRollingCache(target: ProxyTrackTarget, plan: RollingCachePlan): boolean {
    let evictedOnCurrentTarget: boolean = false;
    if (target.rollingBlocks.length > 0 && plan.maxTrackBytes > 0) {
      // 同时保护 [lastReadOffset - keepBehind .. readAheadAnchor + readAheadBytes] 完整窗口，
      // 严禁把刚预读完的活跃预读块误判为 outside 立即淘汰导致「淘汰 -> 重拉 -> 淘汰」死循环
      const protectAnchor: number = Math.max(target.lastReadOffset, target.readAheadAnchor);
      const effectiveKeepBehind: number = plan.keepBehindBytes + Math.max(0, protectAnchor - target.lastReadOffset);
      const victims: number[] = selectEvictionBlockIndexes(
        this.toRollingMetas(target.rollingBlocks),
        protectAnchor,
        effectiveKeepBehind,
        plan.readAheadBytes,
        plan.maxTrackBytes
      );
      if (victims.length > 0) {
        victims.sort((a: number, b: number) => b - a);
        for (let i = 0; i < victims.length; i++) {
          const idx: number = victims[i];
          if (idx >= 0 && idx < target.rollingBlocks.length) {
            const b: RollingCacheBlock = target.rollingBlocks[idx];
            if (b.activeReaders > 0) {
              continue;
            }
            b.aborted = true;
            b.done = true;
            if (b.cancelWorkerFn !== null) {
              try {
                b.cancelWorkerFn();
              } catch (_ce) {
              }
            }
            this.wakeRollingBlockWaiters(b);
            this.releaseRollingBlockBytes(b);
            target.rollingBlocks.splice(idx, 1);
            evictedOnCurrentTarget = true;
          }
        }
      }
    }

    const globalCap: number = NetUtil.isCellular() ? GLOBAL_ROLLING_CACHE_CELL_BYTES : GLOBAL_ROLLING_CACHE_WIFI_BYTES;
    const fgSid: number = this.resolveActiveRollingSessionId();
    let guard: number = 0;
    while (this.totalRollingBytes > globalCap && guard < 32) {
      guard += 1;
      let victimTarget: ProxyTrackTarget | null = null;
      let victimIdx: number = -1;
      let bestTier: number = Number.MAX_SAFE_INTEGER;
      let oldestTs: number = Number.MAX_SAFE_INTEGER;
      const scanTarget = (t: ProxyTrackTarget, isFgSession: boolean): void => {
        const tier: number = resolveGlobalRollingEvictionTier(isFgSession, t.isAudio, t === target);
        if (!canEvictGlobalRollingTier(target.isAudio, tier)) {
          return;
        }
        for (let i = 0; i < t.rollingBlocks.length; i++) {
          const b: RollingCacheBlock = t.rollingBlocks[i];
          if (b.activeReaders > 0 || (!b.done && !b.failed && !b.aborted)) {
            continue;
          }
          if (tier < bestTier || (tier === bestTier && b.lastAccessTs < oldestTs)) {
            bestTier = tier;
            oldestTs = b.lastAccessTs;
            victimTarget = t;
            victimIdx = i;
          }
        }
      };
      this.sessions.forEach((s: DashProxySession, sId: number) => {
        const isFgSession: boolean = fgSid > 0 && sId === fgSid;
        for (let i = 0; i < s.videoTargets.length; i++) {
          scanTarget(s.videoTargets[i], isFgSession);
        }
        if (s.audioTarget !== null) {
          scanTarget(s.audioTarget, isFgSession);
        }
      });
      if (victimTarget === null || victimIdx < 0) {
        break;
      }
      const chosenTarget: ProxyTrackTarget = victimTarget;
      const victimBlock: RollingCacheBlock = chosenTarget.rollingBlocks[victimIdx];
      victimBlock.aborted = true;
      victimBlock.done = true;
      this.wakeRollingBlockWaiters(victimBlock);
      this.releaseRollingBlockBytes(victimBlock);
      chosenTarget.rollingBlocks.splice(victimIdx, 1);
      if (chosenTarget === target) {
        evictedOnCurrentTarget = true;
      }
    }
    return evictedOnCurrentTarget;
  }

  private buildRollingCachePlan(sess: DashProxySession, target: ProxyTrackTarget, isCell: boolean): RollingCachePlan {
    const cfg: AppSettings = PrefsStore.settings();
    return resolveRollingCachePlan({
      isAudio: target.isAudio,
      isCellular: isCell,
      smoothPriority: cfg.smoothPriority,
      dataSaverReadMode: cfg.dataSaverReadMode,
      compactBufferMode: sess.compactBufferMode,
      qualityId: target.qualityId,
      width: target.width,
      height: target.height,
      bandwidth: target.bandwidth,
      playbackSpeed: sess.playbackSpeed,
      btrEnabled: cfg.btrEnabled
    });
  }

  private buildRollingCandidateUrls(target: ProxyTrackTarget, plan: RollingCachePlan, blockSeq: number): string[] {
    const resolved: string = target.head !== null ? target.head.resolvedUrl : '';
    const baseUrls: string[] = this.buildCandidateUrls(target.primaryUrl, target.backupUrls, resolved);
    const expanded: string[] = plan.rotateMultiCdn ? NetUtil.expandBtrCdnUrls(baseUrls) : baseUrls;
    const pool: string[] = expanded.length > 0 ? expanded : baseUrls;
    const part: DownloadPoolPartition = plan.rotateMultiCdn
      ? partitionDownloadPool(pool)
      : { primary: pool, fallback: [] };
    const healthy: string[] = [];
    const slow: string[] = [];
    const fallbackHealthy: string[] = [];
    const degraded: string[] = [];
    for (let i = 0; i < part.primary.length; i++) {
      const u: string = part.primary[i];
      if (NetUtil.isHostBlacklisted(u)) {
        degraded.push(u);
      } else if (NetUtil.isHostSlow(u)) {
        slow.push(u);
      } else {
        healthy.push(u);
      }
    }
    for (let i = 0; i < part.fallback.length; i++) {
      const u: string = part.fallback[i];
      if (NetUtil.isHostBlacklisted(u)) {
        degraded.push(u);
      } else if (NetUtil.isHostSlow(u)) {
        slow.push(u);
      } else {
        fallbackHealthy.push(u);
      }
    }
    const ordered: string[] = pickRoundRobinCandidates(
      healthy,
      slow.concat(fallbackHealthy),
      degraded,
      blockSeq,
      plan.rotateMultiCdn
    );
    return ordered.length > 8 ? ordered.slice(0, 8) : ordered;
  }

  private countActiveRollingWorkers(target: ProxyTrackTarget): number {
    let count: number = 0;
    for (let i = 0; i < target.rollingBlocks.length; i++) {
      const b: RollingCacheBlock = target.rollingBlocks[i];
      if (!b.done && !b.failed && !b.aborted) {
        count += 1;
      }
    }
    return count;
  }

  private spawnRollingBlock(
    sid: number,
    sess: DashProxySession,
    target: ProxyTrackTarget,
    start: number,
    end: number,
    priorityDemand: boolean,
    plan: RollingCachePlan
  ): RollingCacheBlock {
    const blockSeq: number = target.rollingSeq++;
    const block: RollingCacheBlock = {
      id: ++this.rollingBlockIdSeq,
      start: start,
      end: end,
      receivedBytes: 0,
      done: false,
      failed: false,
      aborted: false,
      activeReaders: 0,
      lastAccessTs: Date.now(),
      chunks: [],
      accountedBytes: 0,
      activeUrl: '',
      resolvedUrl: '',
      contentType: target.contentType !== '' ? target.contentType : target.mimeType,
      totalSize: target.totalSize,
      headerReady: target.totalSize > 0,
      priorityDemand: priorityDemand,
      cancelAttemptFn: null,
      cancelWorkerFn: null,
      waiters: []
    };
    target.rollingBlocks.push(block);
    void this.runRollingBlockWorker(sid, sess, target, block, plan, blockSeq);
    return block;
  }

  private async fetchRollingBlockAttempt(
    sess: DashProxySession,
    target: ProxyTrackTarget,
    block: RollingCacheBlock,
    targetUrl: string,
    expectedStart: number,
    claimGate: (() => boolean) | null,
    registerCancel: (fn: (() => void) | null) => void
  ): Promise<RollingAttemptOutcome> {
    const holder: RefCountedRcpSession = this.acquireMediaSession();
    const rcpSess: rcp.Session = holder.session;
    sess.activeUpstreamFetches += 1;
    const rangeHdr: string = 'bytes=' + String(expectedStart) + '-' + String(block.end);
    const attemptStartMs: number = Date.now();
    let reqAborted: boolean = false;
    let abortedExternally: boolean = false;
    let upstreamStatus: number = 0;
    let inRedirectResponse: boolean = false;
    let rangeVerified: boolean = false;
    let attemptReceived: number = 0;
    let mergedHeaders: Record<string, string> = {};
    let cachedContentRange: string = '';
    let cachedContentType: string = '';
    let sawRemoteError: boolean = false;

    const req: rcp.Request = new rcp.Request(targetUrl, 'GET', this.buildUpstreamHeaders(rangeHdr));
    const cancelReqInternal = (external: boolean): void => {
      if (external) {
        abortedExternally = true;
      }
      if (reqAborted) {
        return;
      }
      reqAborted = true;
      try {
        rcpSess.cancel(req);
      } catch (_ce) {
      }
    };
    registerCancel(() => {
      cancelReqInternal(true);
    });

    const events: rcp.HttpEventsHandler = {
      onStatusCodeReceive: (code: number) => {
        upstreamStatus = code;
        if (code >= 300 && code < 400) {
          inRedirectResponse = true;
          mergedHeaders = {};
          cachedContentRange = '';
          cachedContentType = '';
          return;
        }
        if (code === 206) {
          inRedirectResponse = false;
          return;
        }
        if (code >= 400 || (code >= 200 && code < 300 && code !== 206)) {
          sawRemoteError = true;
          cancelReqInternal(false);
        }
      },
      onHeaderReceive: (rawHdr: rcp.ResponseHeaders) => {
        if (reqAborted || block.aborted || rangeVerified) {
          return;
        }
        if (upstreamStatus >= 400 || (upstreamStatus >= 200 && upstreamStatus < 300 && upstreamStatus !== 206)) {
          sawRemoteError = true;
          cancelReqInternal(false);
          return;
        }
        const hm: Record<string, string> = this.normalizeHeaderMap(rawHdr);
        const hasLocation: boolean = (hm['location'] ?? '') !== '';
        const hasCr: boolean = (hm['content-range'] ?? '') !== '';
        if (hasCr) {
          inRedirectResponse = false;
          cachedContentRange = hm['content-range'];
        }
        if ((hm['content-type'] ?? '') !== '') {
          cachedContentType = hm['content-type'];
        }
        if ((inRedirectResponse && !hasCr) || (hasLocation && !hasCr)) {
          mergedHeaders = {};
          return;
        }
        this.mergeNormalizedHeaders(mergedHeaders, hm);
      },
      onDataReceive: (incomingData: ArrayBuffer): number => {
        const len: number = incomingData.byteLength;
        if (reqAborted || block.aborted || block.done || upstreamStatus >= 400 || len === 0) {
          if (block.aborted && !reqAborted) {
            cancelReqInternal(true);
          }
          return len;
        }
        if (!rangeVerified) {
          if (this.isRejectedErrorHeader(mergedHeaders, rangeHdr)) {
            sawRemoteError = true;
            cancelReqInternal(false);
            return len;
          }
          const crStr: string = (mergedHeaders['content-range'] ?? '') !== ''
            ? mergedHeaders['content-range']
            : cachedContentRange;
          const crBounds: ParsedByteRange | null = crStr !== '' ? parseContentRangeBounds(crStr) : null;
          const crTotal: number = crStr !== '' ? parseContentRangeTotal(crStr) : -1;
          if (crBounds === null || crBounds.start !== expectedStart || crTotal <= 0) {
            sawRemoteError = true;
            cancelReqInternal(false);
            return len;
          }
          if (claimGate !== null && !claimGate()) {
            cancelReqInternal(true);
            return len;
          }
          rangeVerified = true;
          block.totalSize = crTotal;
          if (target.totalSize <= 0) {
            target.totalSize = crTotal;
          }
          if (crBounds.end < block.end) {
            block.end = crBounds.end;
          }
          const ct: string = (mergedHeaders['content-type'] ?? '') !== ''
            ? mergedHeaders['content-type']
            : cachedContentType;
          if (ct !== '') {
            block.contentType = ct;
            target.contentType = ct;
          }
          block.headerReady = true;
          block.activeUrl = targetUrl;
          this.recordSessionActiveUrl(sess, target, targetUrl);
        }
        const expectedBlockLen: number = block.end - block.start + 1;
        const remain: number = expectedBlockLen - block.receivedBytes;
        if (remain <= 0) {
          block.done = true;
          block.failed = false;
          this.wakeRollingBlockWaiters(block);
          return len;
        }
        const take: number = Math.min(len, remain);
        block.chunks.push(new Uint8Array(incomingData.slice(0, take)));
        block.receivedBytes += take;
        block.accountedBytes += take;
        this.totalRollingBytes += take;
        attemptReceived += take;
        if (block.receivedBytes >= expectedBlockLen) {
          block.done = true;
          block.failed = false;
        }
        this.wakeRollingBlockWaiters(block);
        return len;
      }
    };

    req.configuration = {
      transfer: {
        autoRedirect: true,
        timeout: {
          connectMs: 2800,
          transferMs: target.isAudio ? 8500 : 11000,
          inactivityMs: 4500
        }
      },
      tracing: {
        httpEventsHandler: events
      }
    };

    try {
      const resp: rcp.Response = await rcpSess.fetch(req);
      if (upstreamStatus === 0 && resp.statusCode > 0) {
        upstreamStatus = resp.statusCode;
      }
    } catch (_re) {
      if (!block.aborted && !reqAborted) {
        sawRemoteError = true;
      }
    } finally {
      registerCancel(null);
      sess.activeUpstreamFetches = Math.max(0, sess.activeUpstreamFetches - 1);
      this.releaseMediaSession(holder);
    }

    const expectedBlockLen: number = block.end - block.start + 1;
    const completedBlock: boolean = !block.aborted && block.receivedBytes >= expectedBlockLen && expectedBlockLen > 0;
    return {
      receivedBytes: attemptReceived,
      upstreamStatus: upstreamStatus,
      sawRemoteError: sawRemoteError,
      abortedExternally: abortedExternally,
      completedBlock: completedBlock,
      elapsedMs: Date.now() - attemptStartMs
    };
  }

  private async runRollingBlockWorker(
    sid: number,
    sess: DashProxySession,
    target: ProxyTrackTarget,
    block: RollingCacheBlock,
    plan: RollingCachePlan,
    blockSeq: number
  ): Promise<void> {
    let finishedOk: boolean = false;
    let lastWinUrl: string = '';
    try {
      for (let round = 0; round < 2 && !block.aborted && !block.done; round++) {
        if (this.sessions.get(sid) !== sess) {
          block.aborted = true;
          break;
        }
        const candidates: string[] = this.buildRollingCandidateUrls(target, plan, blockSeq + round);
        if (candidates.length === 0) {
          break;
        }
        for (let ui = 0; ui < candidates.length && !block.aborted && !block.done; ui++) {
          if (this.sessions.get(sid) !== sess) {
            block.aborted = true;
            break;
          }
          const expectedStart: number = block.start + block.receivedBytes;
          if (expectedStart > block.end) {
            finishedOk = true;
            break;
          }

          // 冷跳首需求块启用双镜像对冲：主节点 800ms 未出首字节立即并发打向第二健康镜像，谁先出字节谁接管
          const useHedge: boolean = round === 0 &&
            ui === 0 &&
            block.priorityDemand &&
            block.receivedBytes === 0 &&
            candidates.length > 1 &&
            plan.hedgeDelayMs > 0;
          if (useHedge) {
            const hedge: RollingHedgeState = {
              winnerId: -1,
              cancelPrimary: null,
              cancelBackup: null,
              p0Done: false,
              hedgeTimer: -1,
              backupPromise: null
            };

            const cancelBoth = (): void => {
              if (hedge.hedgeTimer >= 0) {
                clearTimeout(hedge.hedgeTimer);
                hedge.hedgeTimer = -1;
              }
              if (hedge.cancelPrimary !== null) {
                hedge.cancelPrimary();
              }
              if (hedge.cancelBackup !== null) {
                hedge.cancelBackup();
              }
            };
            block.cancelWorkerFn = cancelBoth;
            block.cancelAttemptFn = () => {
              if (hedge.winnerId === 1 && hedge.cancelBackup !== null) {
                hedge.cancelBackup();
              } else if (hedge.cancelPrimary !== null) {
                hedge.cancelPrimary();
              }
            };

            const claimPrimary = (): boolean => {
              if (block.aborted) {
                return false;
              }
              if (hedge.winnerId === -1) {
                hedge.winnerId = 0;
                if (hedge.hedgeTimer >= 0) {
                  clearTimeout(hedge.hedgeTimer);
                  hedge.hedgeTimer = -1;
                }
                if (hedge.cancelBackup !== null) {
                  hedge.cancelBackup();
                }
                return true;
              }
              return hedge.winnerId === 0;
            };
            const claimBackup = (): boolean => {
              if (block.aborted) {
                return false;
              }
              if (hedge.winnerId === -1) {
                hedge.winnerId = 1;
                if (hedge.cancelPrimary !== null) {
                  hedge.cancelPrimary();
                }
                return true;
              }
              return hedge.winnerId === 1;
            };

            const p0: Promise<RollingAttemptOutcome> = this.fetchRollingBlockAttempt(
              sess,
              target,
              block,
              candidates[0],
              expectedStart,
              claimPrimary,
              (fn: (() => void) | null) => {
                hedge.cancelPrimary = fn;
              }
            ).finally(() => {
              hedge.p0Done = true;
            });

            hedge.hedgeTimer = setTimeout(() => {
              hedge.hedgeTimer = -1;
              if (hedge.winnerId < 0 && !hedge.p0Done && !block.aborted && !block.done && this.sessions.get(sid) === sess) {
                hedge.backupPromise = this.fetchRollingBlockAttempt(
                  sess,
                  target,
                  block,
                  candidates[1],
                  expectedStart,
                  claimBackup,
                  (fn: (() => void) | null) => {
                    hedge.cancelBackup = fn;
                  }
                );
              }
            }, plan.hedgeDelayMs);

            const r0: RollingAttemptOutcome = await p0;
            if (hedge.hedgeTimer >= 0) {
              clearTimeout(hedge.hedgeTimer);
              hedge.hedgeTimer = -1;
            }
            const r1: RollingAttemptOutcome | null = hedge.backupPromise !== null ? await hedge.backupPromise : null;
            block.cancelAttemptFn = null;
            if (block.aborted) {
              break;
            }

            if (hedge.winnerId === 0 || hedge.winnerId === 1) {
              const winUrl: string = hedge.winnerId === 1 ? candidates[1] : candidates[0];
              const winRes: RollingAttemptOutcome = (hedge.winnerId === 1 && r1 !== null) ? r1 : r0;
              if (hedge.winnerId === 1) {
                NetUtil.reportHostSlow(candidates[0]);
                this.clearStaleResolvedUrl(target, candidates[0]);
              }
              if (winRes.completedBlock || block.done) {
                finishedOk = true;
                lastWinUrl = winUrl;
                let isSlowWin: boolean = false;
                if (!target.isAudio && winRes.receivedBytes >= VIDEO_SPEED_SAMPLE_MIN_BYTES) {
                  isSlowWin = this.evaluateVideoChunkSpeed(
                    winUrl,
                    winRes.receivedBytes,
                    winRes.elapsedMs,
                    sess,
                    target,
                    Math.max(1, plan.maxConcurrentWorkers)
                  );
                }
                if (isSlowWin) {
                  this.clearStaleResolvedUrl(target, winUrl);
                } else {
                  NetUtil.reportHostSuccess(winUrl, false);
                  if (target.head !== null && target.head.resolvedUrl === '' && !NetUtil.isHostSlow(winUrl)) {
                    target.head.resolvedUrl = winUrl;
                  }
                }
                break;
              }
              if (!winRes.abortedExternally && (winRes.sawRemoteError || winRes.upstreamStatus >= 400)) {
                this.reportUpstreamErrorUrl(winUrl, winRes.upstreamStatus);
                this.clearStaleResolvedUrl(target, winUrl);
              }
            } else {
              if (r0.sawRemoteError || r0.upstreamStatus >= 400) {
                this.reportUpstreamErrorUrl(candidates[0], r0.upstreamStatus);
                this.clearStaleResolvedUrl(target, candidates[0]);
              }
              if (r1 !== null && (r1.sawRemoteError || r1.upstreamStatus >= 400)) {
                this.reportUpstreamErrorUrl(candidates[1], r1.upstreamStatus);
                this.clearStaleResolvedUrl(target, candidates[1]);
              }
            }
            if (r1 !== null) {
              ui = 1;
            }
            continue;
          }

          const url: string = candidates[ui];
          let cancelSingle: (() => void) | null = null;
          block.cancelWorkerFn = () => {
            if (cancelSingle !== null) {
              cancelSingle();
            }
          };
          block.cancelAttemptFn = () => {
            if (cancelSingle !== null) {
              cancelSingle();
            }
          };
          const res: RollingAttemptOutcome = await this.fetchRollingBlockAttempt(
            sess,
            target,
            block,
            url,
            expectedStart,
            null,
            (fn: (() => void) | null) => {
              cancelSingle = fn;
            }
          );
          block.cancelAttemptFn = null;
          if (block.aborted) {
            break;
          }
          if (res.completedBlock || block.done) {
            finishedOk = true;
            lastWinUrl = url;
            let isSlowNode: boolean = false;
            if (!target.isAudio && res.receivedBytes >= VIDEO_SPEED_SAMPLE_MIN_BYTES) {
              isSlowNode = this.evaluateVideoChunkSpeed(
                url,
                res.receivedBytes,
                res.elapsedMs,
                sess,
                target,
                Math.max(1, plan.maxConcurrentWorkers)
              );
            }
            if (isSlowNode) {
              this.clearStaleResolvedUrl(target, url);
            } else {
              NetUtil.reportHostSuccess(url, false);
              if (target.head !== null && target.head.resolvedUrl === '' && !NetUtil.isHostSlow(url)) {
                target.head.resolvedUrl = url;
              }
            }
            break;
          }
          if (!res.abortedExternally && (res.sawRemoteError || res.upstreamStatus >= 400)) {
            this.reportUpstreamErrorUrl(url, res.upstreamStatus);
            this.clearStaleResolvedUrl(target, url);
          }
        }
      }

      if (finishedOk && !block.aborted) {
        block.done = true;
        block.failed = false;
        block.resolvedUrl = lastWinUrl;
        this.consecutiveUpstreamFailures = 0;
        sess.upstreamErrors = 0;
        if (lastWinUrl !== '') {
          if (lastWinUrl === target.primaryUrl) {
            sess.primaryHit = true;
          } else {
            sess.backupHit = true;
          }
        }
        this.wakeRollingBlockWaiters(block);
        if (this.sessions.get(sid) === sess) {
          const evictedCurrent: boolean = this.evictRollingCache(target, plan);
          const topSid: number = this.resolveActiveRollingSessionId();
          const ageMs: number = sess.lastDeliveryMs > 0 ? Math.max(0, Date.now() - sess.lastDeliveryMs) : -1;
          if (shouldAllowRollingReadAhead(sid, topSid, ageMs, evictedCurrent) &&
            target.readAheadAnchor > 0 && target.totalSize > 0 && target.readAheadAnchor < target.totalSize) {
            this.pumpRollingReadAhead(sid, sess, target, target.readAheadAnchor);
          }
        }
        return;
      }
    } finally {
      block.cancelAttemptFn = null;
      block.cancelWorkerFn = null;
      if (!block.done) {
        block.done = true;
        block.failed = true;
      }
      this.wakeRollingBlockWaiters(block);
    }
  }

  private pumpRollingReadAhead(
    sid: number,
    sess: DashProxySession,
    target: ProxyTrackTarget,
    anchorOffset: number
  ): void {
    if (this.sessions.get(sid) !== sess || target.totalSize <= 0 || anchorOffset < 0 || anchorOffset >= target.totalSize) {
      return;
    }
    if (sess.playingSinceMs === 0) {
      return;
    }
    const topSid: number = this.resolveActiveRollingSessionId();
    const ageMs: number = sess.lastDeliveryMs > 0 ? Math.max(0, Date.now() - sess.lastDeliveryMs) : -1;
    if (!shouldAllowRollingReadAhead(sid, topSid, ageMs, false)) {
      return;
    }
    const isCell: boolean = NetUtil.isCellular();
    // 只延后预测下载。播放器当前需要的 Range 不等待计时器，稳定播放后的下一次读自然恢复预读。
    if (sess.compactBufferMode && isCell &&
      (sess.playingSinceMs === undefined || Date.now() - sess.playingSinceMs < STORY_CELL_DWELL_MS)) {
      return;
    }
    const plan: RollingCachePlan = this.buildRollingCachePlan(sess, target, isCell);
    if (!plan.enabled || plan.chunkBytes <= 0 || plan.readAheadBytes <= 0 || plan.maxConcurrentWorkers <= 0) {
      return;
    }
    const activeCount: number = this.countActiveRollingWorkers(target);
    const slotsLeft: number = plan.maxConcurrentWorkers - activeCount;
    if (slotsLeft <= 0) {
      return;
    }
    if (LocalMpdServer.isUiBusy()) {
      let readyAheadBytes: number = 0;
      for (let i = 0; i < target.rollingBlocks.length; i++) {
        const b: RollingCacheBlock = target.rollingBlocks[i];
        if (!b.failed && !b.aborted && b.receivedBytes > 0) {
          const blockAvailEnd: number = b.start + b.receivedBytes;
          if (blockAvailEnd > anchorOffset) {
            readyAheadBytes += Math.max(0, blockAvailEnd - Math.max(anchorOffset, b.start));
          }
        }
      }
      if (shouldPaceRollingReadAheadForUiBusy(true, readyAheadBytes, plan.chunkBytes)) {
        setTimeout(() => {
          if (this.sessions.get(sid) === sess && target.totalSize > 0 && target.readAheadAnchor > 0 &&
            target.readAheadAnchor < target.totalSize) {
            this.pumpRollingReadAhead(sid, sess, target, target.readAheadAnchor);
          }
        }, 240);
        return;
      }
    }
    const spans: ByteSpan[] = planReadAheadSpans(
      this.toRollingMetas(target.rollingBlocks),
      anchorOffset,
      target.totalSize,
      plan.chunkBytes,
      plan.readAheadBytes,
      slotsLeft
    );
    if (spans.length === 0) {
      return;
    }
    this.evictRollingCache(target, plan);
    for (let i = 0; i < spans.length; i++) {
      this.spawnRollingBlock(sid, sess, target, spans[i].start, spans[i].end, false, plan);
    }
  }

  /**
   * 有界滑动预读与冷跳双镜像对冲服务引擎：
   * - 针对 HiStreamer 逐 sidx 分片串行 Range 请求，将后续 6~8MB 视频（640KB 块多镜像并发）与 1MB 音频提前读入有界 RAM；
   * - 命中预读块时 <1ms 回环直出，彻底消除播中分片间网络抖动与音频高频小包往返；
   * - 拖动进度条冷跳时 0ms 中止远距旧预读、并行并发拉取目标分片并启用 800ms 双镜像对冲，大幅缩短拖动加载时长；
   * - 开放区间或超大分片优先直出已缓存前缀再无缝衔接尾段代理，兼容原生保调侧路与 BTR。
   */
  private async tryServeViaRollingCache(
    conn: socket.TCPSocketConnection,
    sid: number,
    sess: DashProxySession,
    target: ProxyTrackTarget,
    rangeHdr: string,
    isConnDead: () => boolean,
    setActiveCancel: (fn: (() => void) | null) => void
  ): Promise<boolean> {
    const isCell: boolean = NetUtil.isCellular();
    const exactDemand: boolean = sess.compactBufferMode && isCell;
    const plan: RollingCachePlan = this.buildRollingCachePlan(sess, target, isCell);
    if (!plan.enabled || plan.chunkBytes <= 0) {
      return false;
    }
    const isRangeReq: boolean = rangeHdr !== '';
    const parsed: ParsedByteRange | null = isRangeReq
      ? parseHttpRangeHeader(rangeHdr)
      : { start: 0, end: -1 };
    if (parsed === null) {
      return false;
    }
    if (target.totalSize <= 0 && target.head !== null && target.head.totalSize > 0) {
      target.totalSize = target.head.totalSize;
    }
    if (target.totalSize > 0 && parsed.start >= target.totalSize) {
      return false;
    }

    const reqStart: number = parsed.start;
    const reqEnd: number = parsed.end;
    const isDemandManaged: boolean = reqEnd >= reqStart && (reqEnd - reqStart + 1) <= MAX_ROLLING_DEMAND_BYTES;
    if (!isDemandManaged) {
      if (target.totalSize <= 0) {
        return false;
      }
      const existingIdx: number = findCoveringBlockIndex(this.toRollingMetas(target.rollingBlocks), reqStart);
      if (existingIdx < 0) {
        return false;
      }
    }

    if (!sess.isStandaloneAudio && sess.playingSinceMs !== 0 && !target.isAudio && this.activeForegroundSid !== sid) {
      this.promoteRollingForegroundSession(sid);
    }

    target.lastReadOffset = reqStart;
    this.abortDistantRollingBlocks(target, reqStart, plan);

    let demandEnd: number = reqEnd >= reqStart
      ? (target.totalSize > 0 ? Math.min(reqEnd, target.totalSize - 1) : reqEnd)
      : (target.totalSize > 0 ? Math.min(target.totalSize - 1, reqStart + plan.chunkBytes - 1) : (reqStart + plan.chunkBytes - 1));
    if (demandEnd < reqStart) {
      return false;
    }

    let firstBlockIdx: number = findCoveringBlockIndex(this.toRollingMetas(target.rollingBlocks), reqStart);
    const wasImmediateRamHit: boolean = firstBlockIdx >= 0 &&
      target.rollingBlocks[firstBlockIdx].receivedBytes > (reqStart - target.rollingBlocks[firstBlockIdx].start);

    if (isDemandManaged) {
      const metasNow: RollingBlockMeta[] = this.toRollingMetas(target.rollingBlocks);
      const uncoveredDemand: ByteSpan[] = computeMissingReadAheadSpans(
        metasNow,
        reqStart,
        demandEnd,
        plan.chunkBytes,
        target.isAudio ? 1 : 3
      );
      if (uncoveredDemand.length > 0) {
        let launchWindowEnd: number = demandEnd;
        if (target.totalSize > 0) {
          const spanLen: number = demandEnd - reqStart + 1;
          const alignedLen: number = exactDemand ? spanLen : Math.ceil(spanLen / plan.chunkBytes) * plan.chunkBytes;
          launchWindowEnd = Math.min(target.totalSize - 1, reqStart + alignedLen - 1);
        } else {
          launchWindowEnd = Math.min(demandEnd, reqStart + plan.chunkBytes - 1);
        }
        const maxDemandSpans: number = target.isAudio ? 1 : Math.min(3, Math.max(plan.maxConcurrentWorkers, 2));
        const missingSpans: ByteSpan[] = computeMissingReadAheadSpans(
          metasNow,
          reqStart,
          launchWindowEnd,
          plan.chunkBytes,
          maxDemandSpans
        );
        if (missingSpans.length > 0) {
          this.evictRollingCache(target, plan);
          for (let i = 0; i < missingSpans.length; i++) {
            this.spawnRollingBlock(sid, sess, target, missingSpans[i].start, missingSpans[i].end, true, plan);
          }
        }
      }
      firstBlockIdx = findCoveringBlockIndex(this.toRollingMetas(target.rollingBlocks), reqStart);
    }

    if (firstBlockIdx < 0) {
      return false;
    }
    const firstBlock: RollingCacheBlock = target.rollingBlocks[firstBlockIdx];
    firstBlock.lastAccessTs = Date.now();
    firstBlock.activeReaders += 1;
    let firstReady: boolean = false;
    setActiveCancel(() => {
      this.wakeRollingBlockWaiters(firstBlock);
    });
    try {
      const needRelBytes: number = (reqStart - firstBlock.start) + 1;
      const isCellNow: boolean = NetUtil.isCellular();
      const maxInitialWaitMs: number = isCellNow ? 5200 : 3800;
      const waitDeadline: number = Date.now() + maxInitialWaitMs;
      while (
        !isConnDead() &&
        !firstBlock.failed &&
        !firstBlock.aborted &&
        (firstBlock.receivedBytes < needRelBytes || target.totalSize <= 0)
      ) {
        if (firstBlock.done) {
          break;
        }
        const leftMs: number = waitDeadline - Date.now();
        if (leftMs <= 0) {
          break;
        }
        await this.waitForRollingBlockProgress(firstBlock, needRelBytes, true, Math.min(1200, leftMs), isConnDead);
        if (firstBlock.totalSize > 0 && target.totalSize <= 0) {
          target.totalSize = firstBlock.totalSize;
        }
      }
      if (firstBlock.totalSize > 0 && target.totalSize <= 0) {
        target.totalSize = firstBlock.totalSize;
      }
      if (isConnDead()) {
        return true;
      }
      firstReady = !firstBlock.failed &&
        !firstBlock.aborted &&
        target.totalSize > 0 &&
        firstBlock.receivedBytes >= needRelBytes;
    } finally {
      firstBlock.activeReaders = Math.max(0, firstBlock.activeReaders - 1);
      setActiveCancel(null);
    }

    if (!firstReady) {
      return false;
    }

    const actualEnd: number = reqEnd >= 0
      ? Math.min(reqEnd, target.totalSize - 1)
      : (target.totalSize - 1);
    if (actualEnd < reqStart) {
      return false;
    }

    if (isDemandManaged && target.totalSize > 0) {
      // 仅当当前请求区间 [reqStart..actualEnd] 仍有未覆盖字节时才补发需求块，严禁全量 RAM 命中时向尾部派生零碎小块
      const metasAfterFirst: RollingBlockMeta[] = this.toRollingMetas(target.rollingBlocks);
      const stillMissingDemand: ByteSpan[] = computeMissingReadAheadSpans(
        metasAfterFirst,
        reqStart,
        actualEnd,
        plan.chunkBytes,
        target.isAudio ? 1 : 3
      );
      if (stillMissingDemand.length > 0) {
        const spanLen: number = actualEnd - reqStart + 1;
        const alignedLen: number = exactDemand ? spanLen : Math.ceil(spanLen / plan.chunkBytes) * plan.chunkBytes;
        const alignedWindowEnd: number = Math.min(target.totalSize - 1, reqStart + alignedLen - 1);
        const remainSpans: ByteSpan[] = computeMissingReadAheadSpans(
          metasAfterFirst,
          reqStart,
          alignedWindowEnd,
          plan.chunkBytes,
          target.isAudio ? 1 : 3
        );
        for (let i = 0; i < remainSpans.length; i++) {
          this.spawnRollingBlock(sid, sess, target, remainSpans[i].start, remainSpans[i].end, true, plan);
        }
      }
    }

    const totalRespLen: number = actualEnd - reqStart + 1;
    const contentType: string = target.contentType !== '' ? target.contentType : target.mimeType;
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
    const statusLine: string = isRangeReq ? '206 Partial Content' : '200 OK';
    let respHdr: string =
      'HTTP/1.1 ' + statusLine + '\r\n' +
      'Content-Type: ' + contentType + '\r\n' +
      'Accept-Ranges: bytes\r\n' +
      'Access-Control-Allow-Origin: *\r\n';
    if (isRangeReq) {
      respHdr += 'Content-Range: bytes ' + String(reqStart) + '-' + String(actualEnd) + '/' + String(target.totalSize) + '\r\n';
    }
    respHdr += 'Content-Length: ' + String(totalRespLen) + '\r\n' +
      'Connection: close\r\n\r\n';

    let writerDead: boolean = false;
    let watchedBlock: RollingCacheBlock | null = null;
    const writer: CoalescedTcpWriter = this.createWriterForTarget(conn, target, isConnDead, () => {
      writerDead = true;
      if (watchedBlock !== null) {
        this.wakeRollingBlockWaiters(watchedBlock);
      }
    });
    setActiveCancel(() => {
      writer.abort();
      if (watchedBlock !== null) {
        this.wakeRollingBlockWaiters(watchedBlock);
      }
    });

    try {
      writer.enqueue(enc.encodeInto(respHdr));
      sess.lastDeliveryMs = Date.now();
      if (wasImmediateRamHit) {
        sess.ramHits += 1;
      }

      let cursor: number = reqStart;
      let spawnGuardCursor: number = -1;
      let spawnGuardCount: number = 0;
      while (cursor <= actualEnd && !isConnDead() && !writerDead && !writer.hasError()) {
        let bIdx: number = findCoveringBlockIndex(this.toRollingMetas(target.rollingBlocks), cursor);
        if (bIdx < 0) {
          if (!isDemandManaged) {
            break;
          }
          if (spawnGuardCursor === cursor) {
            spawnGuardCount += 1;
          } else {
            spawnGuardCursor = cursor;
            spawnGuardCount = 1;
          }
          if (spawnGuardCount > 2) {
            break;
          }
          const spanEnd: number = Math.min(exactDemand ? actualEnd : target.totalSize - 1, cursor + plan.chunkBytes - 1);
          this.evictRollingCache(target, plan);
          this.spawnRollingBlock(sid, sess, target, cursor, spanEnd, true, plan);
          bIdx = findCoveringBlockIndex(this.toRollingMetas(target.rollingBlocks), cursor);
          if (bIdx < 0) {
            break;
          }
        }

        const block: RollingCacheBlock = target.rollingBlocks[bIdx];
        block.lastAccessTs = Date.now();
        block.activeReaders += 1;
        watchedBlock = block;
        let fellBackFromBlock: boolean = false;
        let stallBreaks: number = 0;
        let rateWinStartMs: number = Date.now();
        let rateWinStartBytes: number = cursor;
        try {
          const blockCapEnd: number = Math.min(actualEnd, block.end);
          while (cursor <= blockCapEnd && !isConnDead() && !writerDead && !writer.hasError()) {
            const availEnd: number = block.start + block.receivedBytes - 1;
            if (availEnd >= cursor && block.chunks.length > 0) {
              const sendEnd: number = Math.min(blockCapEnd, availEnd);
              writer.enqueue(this.copyRollingBlockRange(block, cursor, sendEnd));
              sess.lastDeliveryMs = Date.now();
              cursor = sendEnd + 1;
              const nowWin: number = Date.now();
              const winElapsed: number = nowWin - rateWinStartMs;
              if (winElapsed >= 1200) {
                const winBytes: number = cursor - rateWinStartBytes;
                if (!block.done && !block.failed && !block.aborted &&
                  shouldBreakSlowPrewarmWait(winBytes, winElapsed, NetUtil.isCellular())) {
                  stallBreaks += 1;
                  const slowUrl: string = block.activeUrl !== '' ? block.activeUrl : block.resolvedUrl;
                  if (slowUrl !== '') {
                    NetUtil.reportHostSlow(slowUrl);
                    this.clearStaleResolvedUrl(target, slowUrl);
                  }
                  if (block.cancelAttemptFn !== null) {
                    block.cancelAttemptFn();
                  }
                  rateWinStartMs = nowWin;
                  rateWinStartBytes = cursor;
                  if (stallBreaks >= 2) {
                    fellBackFromBlock = true;
                    break;
                  }
                } else {
                  stallBreaks = 0;
                  rateWinStartMs = nowWin;
                  rateWinStartBytes = cursor;
                }
              }
              if (writer.isBackpressured()) {
                await writer.waitForDrain();
              }
              continue;
            }
            if (block.done || block.failed || block.aborted) {
              fellBackFromBlock = true;
              break;
            }
            const prevBytes: number = block.receivedBytes;
            const waitStartMs: number = Date.now();
            const isCellNow: boolean = NetUtil.isCellular();
            const waitSliceMs: number = isCellNow ? 2200 : 1200;
            const needBytesInBlock: number = (cursor - block.start) + 1;
            await this.waitForRollingBlockProgress(block, needBytesInBlock, false, waitSliceMs, isConnDead);
            const nowAfterWait: number = Date.now();
            const deltaBytes: number = block.receivedBytes - prevBytes;
            const waitElapsedMs: number = nowAfterWait - waitStartMs;
            const winElapsedMs: number = nowAfterWait - rateWinStartMs;
            const winDeltaBytes: number = Math.max(0, (block.start + block.receivedBytes) - rateWinStartBytes);
            const windowTrickle: boolean = winElapsedMs >= 1200 &&
              shouldBreakSlowPrewarmWait(winDeltaBytes, winElapsedMs, isCellNow);
            if (!block.done && !block.failed && !block.aborted &&
              (shouldBreakSlowPrewarmWait(deltaBytes, waitElapsedMs, isCellNow) || windowTrickle)) {
              stallBreaks += 1;
              const slowUrl: string = block.activeUrl !== '' ? block.activeUrl : block.resolvedUrl;
              if (slowUrl !== '') {
                NetUtil.reportHostSlow(slowUrl);
                this.clearStaleResolvedUrl(target, slowUrl);
              }
              if (block.cancelAttemptFn !== null) {
                block.cancelAttemptFn();
              }
              rateWinStartMs = nowAfterWait;
              rateWinStartBytes = Math.max(cursor, block.start + block.receivedBytes);
              if (stallBreaks >= 2) {
                fellBackFromBlock = true;
                break;
              }
            }
          }
        } finally {
          block.activeReaders = Math.max(0, block.activeReaders - 1);
          watchedBlock = null;
        }
        if (fellBackFromBlock && cursor <= actualEnd) {
          break;
        }
      }

      if (cursor <= actualEnd && !isConnDead() && !writerDead && !writer.hasError()) {
        const resolved: string = target.head !== null ? target.head.resolvedUrl : '';
        const urls: string[] = this.buildCandidateUrls(target.primaryUrl, target.backupUrls, resolved);
        await this.streamBoundedTailWithFailover(
          writer,
          sess,
          target,
          urls,
          cursor,
          actualEnd,
          isConnDead,
          setActiveCancel
        );
      }
    } finally {
      if (!isConnDead() && !writer.hasError()) {
        await writer.finish();
      }
      setActiveCancel(null);
    }

    this.evictRollingCache(target, plan);
    if (!isConnDead() && !writer.hasError() && target.totalSize > 0 && actualEnd + 1 < target.totalSize) {
      target.readAheadAnchor = actualEnd + 1;
      this.pumpRollingReadAhead(sid, sess, target, actualEnd + 1);
    }
    return true;
  }

  private clearStaleResolvedUrl(target: ProxyTrackTarget, failedUrl: string): void {
    if (target.head !== null && target.head.resolvedUrl === failedUrl) {
      target.head.resolvedUrl = '';
    }
  }

  private resolveBtrPlan(
    sess: DashProxySession | undefined,
    target: ProxyTrackTarget,
    remainingBytes: number
  ): BtrPlan {
    const off: BtrPlan = {
      enabled: false,
      workers: 1,
      sliceBytes: UPSTREAM_VIDEO_CHUNK_BYTES,
      maxWindowSlots: 1,
      multiCdn: false,
      adaptiveAuto: false
    };
    if (target.isAudio || remainingBytes < BTR_MIN_TAIL_BYTES) {
      return off;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.smoothPriority === 'on') {
      return off;
    }
    const isCell: boolean = NetUtil.isCellular();
    if (isCell && cfg.dataSaverReadMode) {
      return off;
    }
    const speedNow: number = sess !== undefined ? sess.playbackSpeed : 1.0;
    // 未手动开启 BTR 时，Wi-Fi 下 4K/HDR/8K/超高码率视频（即便原速 1.0x）以及高清倍速（>=1.5x）自动启用多节点并发预取，突破单节点限速并消除块间往返气泡
    const adaptiveUhdBoost: boolean = !cfg.btrEnabled && !isCell && this.isUltraHighResTarget(target);
    const adaptiveSpeedBoost: boolean = !cfg.btrEnabled && !isCell &&
      speedNow >= 1.5 && this.isSpeedBoostAccelTarget(target);
    const adaptiveBoost: boolean = adaptiveUhdBoost || adaptiveSpeedBoost;
    if (!cfg.btrEnabled && !adaptiveBoost) {
      return off;
    }
    const sliceKb: number = adaptiveBoost
      ? (remainingBytes <= 2560 * 1024 ? 512 : 1024)
      : (cfg.btrChunkSizeKb <= 512 ? 512 : (cfg.btrChunkSizeKb >= 2048 ? 2048 : 1024));
    const sliceBytes: number = sliceKb * 1024;
    let workers: number = adaptiveBoost
      ? ((speedNow >= 1.5 && this.isHighResVideoTarget(target)) ? 4 : 3)
      : cfg.btrThreads;
    if (workers <= 0) {
      workers = isCell ? 2 : (remainingBytes >= 24 * 1024 * 1024 ? 6 : 4);
    } else {
      workers = Math.max(2, Math.min(8, Math.floor(workers)));
      if (isCell) {
        workers = Math.min(4, workers);
      }
    }
    const totalSlices: number = Math.ceil(remainingBytes / sliceBytes);
    if (totalSlices <= 1) {
      return off;
    }
    workers = Math.min(workers, totalSlices);
    const maxWindowSlots: number = Math.max(
      2,
      Math.min(workers + ((speedNow >= 1.5 || adaptiveUhdBoost) ? 2 : 1), Math.floor(BTR_MAX_INFLIGHT_RAM_BYTES / sliceBytes))
    );
    workers = Math.min(workers, maxWindowSlots);
    if (workers < 2) {
      return off;
    }
    return {
      enabled: true,
      workers: workers,
      sliceBytes: sliceBytes,
      maxWindowSlots: maxWindowSlots,
      multiCdn: adaptiveBoost ? true : cfg.btrMultiCdn,
      adaptiveAuto: adaptiveBoost
    };
  }

  private buildBtrChunkCandidates(pool: string[], chunkIdx: number, multiCdn: boolean): string[] {
    const part: DownloadPoolPartition = multiCdn
      ? partitionDownloadPool(pool)
      : { primary: pool, fallback: [] };
    const healthy: string[] = [];
    const slow: string[] = [];
    const fallbackHealthy: string[] = [];
    const degraded: string[] = [];
    for (let i = 0; i < part.primary.length; i++) {
      const u: string = part.primary[i];
      if (NetUtil.isHostBlacklisted(u)) {
        degraded.push(u);
      } else if (NetUtil.isHostSlow(u)) {
        slow.push(u);
      } else {
        healthy.push(u);
      }
    }
    for (let i = 0; i < part.fallback.length; i++) {
      const u: string = part.fallback[i];
      if (NetUtil.isHostBlacklisted(u)) {
        degraded.push(u);
      } else if (NetUtil.isHostSlow(u)) {
        slow.push(u);
      } else {
        fallbackHealthy.push(u);
      }
    }
    const secondary: string[] = slow.concat(fallbackHealthy);
    if (multiCdn && healthy.length > 1) {
      const shift: number = chunkIdx % healthy.length;
      if (shift > 0) {
        const rotated: string[] = healthy.slice(shift).concat(healthy.slice(0, shift));
        return rotated.concat(secondary).concat(degraded);
      }
    }
    return healthy.concat(secondary).concat(degraded);
  }

  /**
   * BTR 多线程多节点并发滑动窗口拉流引擎（参考 Bilibili-Thread-Ripper）：
   * - 将 [tailStart..tailEnd] 切分为固定大小的顺序 Range 分片，由 N 路并发 worker 轮转跨多健康 CDN 节点并行拉取；
   * - 队头分片（idx === nextCommitIdx）边收边直推下游 writer 实现零组装延迟，后续分片并行预读到有界 RAM 窗口；
   * - 严格按序提交并支持断点精确续传（单路失败/截断自动切换健康节点从精确字节偏移补齐），背压暂停派发防 OOM 与浪费流量；
   * - 播放器关闭或拖动进度时瞬时取消全部在途 worker 并释放所有预读缓冲。
   */
  private async streamBtrParallelTail(
    writer: CoalescedTcpWriter,
    sess: DashProxySession | undefined,
    target: ProxyTrackTarget,
    urls: string[],
    tailStart: number,
    tailEnd: number,
    plan: BtrPlan,
    isConnDead: () => boolean,
    setActiveCancel: (fn: (() => void) | null) => void
  ): Promise<BtrTailOutcome> {
    const rawPool: string[] = plan.multiCdn ? NetUtil.expandBtrCdnUrls(urls) : urls.slice();
    const pool: string[] = rawPool.length > 0 ? rawPool : urls.slice();
    if (pool.length === 0 || tailEnd < tailStart) {
      return { completed: tailEnd < tailStart, nextStart: tailEnd < tailStart ? (tailEnd + 1) : -1, yielded: false };
    }

    const totalBytes: number = tailEnd - tailStart + 1;
    const totalChunks: number = Math.ceil(totalBytes / plan.sliceBytes);
    let nextCommitIdx: number = 0;
    let nextScheduleIdx: number = 0;
    let activeWorkers: number = 0;
    let fatalFailed: boolean = false;
    let abortedAll: boolean = false;
    let totalBytesDelivered: number = 0;
    const btrStartMs: number = Date.now();
    const jobs: Map<number, BtrChunkJob> = new Map<number, BtrChunkJob>();
    let wakeupResolve: (() => void) | null = null;

    const wakeScheduler = (): void => {
      if (wakeupResolve !== null) {
        const fn: () => void = wakeupResolve;
        wakeupResolve = null;
        fn();
      }
    };

    const cancelAllWorkers = (): void => {
      if (abortedAll) {
        return;
      }
      abortedAll = true;
      writer.abort();
      jobs.forEach((job: BtrChunkJob) => {
        job.bufChunks = [];
        job.bufferedBytes = 0;
        if (job.cancelCurrent !== null) {
          const fn: () => void = job.cancelCurrent;
          job.cancelCurrent = null;
          try {
            fn();
          } catch (_ce) {
          }
        }
      });
      wakeScheduler();
    };

    const flushJobBufferToWriter = (job: BtrChunkJob): void => {
      if (abortedAll || isConnDead() || writer.hasError() || job.bufChunks.length === 0) {
        return;
      }
      for (let i = 0; i < job.bufChunks.length; i++) {
        const c: Uint8Array = job.bufChunks[i];
        writer.enqueue(c);
        job.writtenToDownstream += c.byteLength;
        totalBytesDelivered += c.byteLength;
      }
      job.bufChunks = [];
      job.bufferedBytes = 0;
    };

    const drainCommittedJobs = (): void => {
      while (!abortedAll && !isConnDead() && !writer.hasError() && nextCommitIdx < totalChunks) {
        const head: BtrChunkJob | undefined = jobs.get(nextCommitIdx);
        if (head === undefined) {
          break;
        }
        flushJobBufferToWriter(head);
        if (head.done) {
          jobs.delete(nextCommitIdx);
          nextCommitIdx += 1;
        } else {
          break;
        }
      }
    };

    const waitShortAbortable = (ms: number): Promise<void> => {
      if (ms <= 0 || abortedAll || isConnDead() || writer.hasError()) {
        return Promise.resolve();
      }
      return new Promise<void>((resolve: () => void) => {
        setTimeout(() => {
          resolve();
        }, ms);
      });
    };

    const runChunkWorker = async (job: BtrChunkJob): Promise<void> => {
      let zeroRounds: number = 0;
      try {
        while (
          (job.writtenToDownstream + job.bufferedBytes) < job.totalLen &&
          !fatalFailed && !abortedAll && !isConnDead() && !writer.hasError()
        ) {
          const orderedUrls: string[] = this.buildBtrChunkCandidates(pool, job.idx, plan.multiCdn);
          let progressedRound: boolean = false;

          for (let ui = 0; ui < orderedUrls.length; ui++) {
            const receivedSoFar: number = job.writtenToDownstream + job.bufferedBytes;
            if (receivedSoFar >= job.totalLen || fatalFailed || abortedAll || isConnDead() || writer.hasError()) {
              break;
            }
            const holder: RefCountedRcpSession = this.acquireMediaSession();
            const rcpSess: rcp.Session = holder.session;
            const targetUrl: string = orderedUrls[ui];
            const expectedStart: number = job.start + receivedSoFar;
            const chunkRange: string = 'bytes=' + String(expectedStart) + '-' + String(job.end);
            const attemptStartMs: number = Date.now();
            let reqAborted: boolean = false;
            let upstreamStatus: number = 0;
            let inRedirectResponse: boolean = false;
            let rangeVerified: boolean = false;
            let attemptReceived: number = 0;
            let mergedHeaders: Record<string, string> = {};
            let cachedContentRange: string = '';
            let sawRemoteError: boolean = false;

            const req: rcp.Request = new rcp.Request(targetUrl, 'GET', this.buildUpstreamHeaders(chunkRange));
            const cancelReqOnly = (): void => {
              if (reqAborted) {
                return;
              }
              reqAborted = true;
              try {
                rcpSess.cancel(req);
              } catch (_ce) {
              }
            };
            job.cancelCurrent = cancelReqOnly;

            const events: rcp.HttpEventsHandler = {
              onStatusCodeReceive: (code: number) => {
                upstreamStatus = code;
                if (code >= 300 && code < 400) {
                  inRedirectResponse = true;
                  mergedHeaders = {};
                  cachedContentRange = '';
                  return;
                }
                if (code === 206) {
                  inRedirectResponse = false;
                  return;
                }
                if (code >= 400 || (code >= 200 && code < 300 && code !== 206)) {
                  sawRemoteError = true;
                  cancelReqOnly();
                }
              },
              onHeaderReceive: (rawHdr: rcp.ResponseHeaders) => {
                if (reqAborted || abortedAll || isConnDead() || writer.hasError() || rangeVerified) {
                  return;
                }
                if (upstreamStatus >= 400 || (upstreamStatus >= 200 && upstreamStatus < 300 && upstreamStatus !== 206)) {
                  sawRemoteError = true;
                  cancelReqOnly();
                  return;
                }
                const hm: Record<string, string> = this.normalizeHeaderMap(rawHdr);
                const hasLocation: boolean = (hm['location'] ?? '') !== '';
                const hasCr: boolean = (hm['content-range'] ?? '') !== '';
                if (hasCr) {
                  inRedirectResponse = false;
                  cachedContentRange = hm['content-range'];
                }
                if ((inRedirectResponse && !hasCr) || (hasLocation && !hasCr)) {
                  mergedHeaders = {};
                  return;
                }
                this.mergeNormalizedHeaders(mergedHeaders, hm);
              },
              onDataReceive: (incomingData: ArrayBuffer): number => {
                const len: number = incomingData.byteLength;
                if (reqAborted || abortedAll || upstreamStatus >= 400 || isConnDead() || writer.hasError() || len === 0) {
                  return len;
                }
                if (!rangeVerified) {
                  if (this.isRejectedErrorHeader(mergedHeaders, chunkRange)) {
                    sawRemoteError = true;
                    cancelReqOnly();
                    return len;
                  }
                  const crStr: string = (mergedHeaders['content-range'] ?? '') !== ''
                    ? mergedHeaders['content-range']
                    : cachedContentRange;
                  const crBounds: ParsedByteRange | null = crStr !== '' ? parseContentRangeBounds(crStr) : null;
                  if (crBounds === null || crBounds.start !== expectedStart) {
                    sawRemoteError = true;
                    cancelReqOnly();
                    return len;
                  }
                  rangeVerified = true;
                  this.consecutiveUpstreamFailures = 0;
                  if (sess !== undefined) {
                    sess.upstreamErrors = 0;
                  }
                  NetUtil.reportHostSuccess(targetUrl, false);
                }
                const curRemain: number = job.totalLen - (job.writtenToDownstream + job.bufferedBytes);
                if (curRemain <= 0) {
                  return len;
                }
                const take: number = Math.min(len, curRemain);
                const copy: Uint8Array = new Uint8Array(incomingData.slice(0, take));
                attemptReceived += take;
                if (job.idx === nextCommitIdx) {
                  flushJobBufferToWriter(job);
                  writer.enqueue(copy);
                  if (sess !== undefined) {
                    sess.lastDeliveryMs = Date.now();
                  }
                  job.writtenToDownstream += take;
                  totalBytesDelivered += take;
                } else {
                  job.bufChunks.push(copy);
                  job.bufferedBytes += take;
                }
                return len;
              }
            };

            req.configuration = {
              transfer: {
                autoRedirect: true,
                timeout: {
                  connectMs: 3200,
                  transferMs: 22000,
                  inactivityMs: 9000
                }
              },
              tracing: {
                httpEventsHandler: events
              }
            };

            try {
              await rcpSess.fetch(req);
            } catch (_re) {
              if (!abortedAll && !isConnDead() && !writer.hasError() && !reqAborted) {
                sawRemoteError = true;
              }
            } finally {
              if (job.cancelCurrent === cancelReqOnly) {
                job.cancelCurrent = null;
              }
              this.releaseMediaSession(holder);
            }

            if (abortedAll || isConnDead() || writer.hasError()) {
              return;
            }
            const elapsedMs: number = Date.now() - attemptStartMs;
            const nowReceived: number = job.writtenToDownstream + job.bufferedBytes;
            if (nowReceived >= job.totalLen) {
              progressedRound = true;
              if (attemptReceived >= VIDEO_SPEED_SAMPLE_MIN_BYTES) {
                const isSlow: boolean = this.evaluateVideoChunkSpeed(targetUrl, attemptReceived, elapsedMs, sess, target, plan.workers);
                if (isSlow) {
                  this.clearStaleResolvedUrl(target, targetUrl);
                }
              }
              if (sess !== undefined) {
                sess.upstreamErrors = 0;
                if (targetUrl === target.primaryUrl) {
                  sess.primaryHit = true;
                } else {
                  sess.backupHit = true;
                }
              }
              if (target.head !== null && target.head.resolvedUrl === '' && !NetUtil.isHostSlow(targetUrl)) {
                target.head.resolvedUrl = targetUrl;
              }
              job.done = true;
              drainCommittedJobs();
              return;
            }
            if (attemptReceived > 0) {
              progressedRound = true;
              zeroRounds = 0;
              NetUtil.reportHostFailure(targetUrl);
              this.clearStaleResolvedUrl(target, targetUrl);
              break;
            }
            if (sawRemoteError || upstreamStatus >= 400) {
              NetUtil.reportHostFailure(targetUrl);
            }
            this.clearStaleResolvedUrl(target, targetUrl);
          }

          if (!progressedRound && !abortedAll && !isConnDead() && !writer.hasError()) {
            zeroRounds += 1;
            DiagLog.record('BTR', 'chunk zero idx=' + String(job.idx) + ' round=' + String(zeroRounds));
            if (zeroRounds >= MAX_CONSECUTIVE_CHUNK_FAILS) {
              job.failed = true;
              fatalFailed = true;
              cancelAllWorkers();
              return;
            }
            this.recycleMediaSession();
            await waitShortAbortable(Math.min(1200, 250 * zeroRounds));
          }
        }
        if ((job.writtenToDownstream + job.bufferedBytes) >= job.totalLen) {
          job.done = true;
          drainCommittedJobs();
        }
      } finally {
        activeWorkers = Math.max(0, activeWorkers - 1);
        job.cancelCurrent = null;
        drainCommittedJobs();
        wakeScheduler();
      }
    };

    writer.setOnWriteError(cancelAllWorkers);
    setActiveCancel(cancelAllWorkers);
    DiagLog.record(
      'BTR',
      'start' + (plan.adaptiveAuto ? '(auto-boost)' : '') +
        ' workers=' + String(plan.workers) + ' slice=' + String(Math.round(plan.sliceBytes / 1024)) +
        'KB hosts=' + String(pool.length) + ' multiCdn=' + (plan.multiCdn ? '1' : '0') + ' bytes=' + String(totalBytes)
    );

    let yieldedToSerial: boolean = false;
    try {
      while (nextCommitIdx < totalChunks && !fatalFailed && !abortedAll && !isConnDead() && !writer.hasError()) {
        drainCommittedJobs();
        if (nextCommitIdx >= totalChunks || fatalFailed || abortedAll || isConnDead() || writer.hasError()) {
          break;
        }
        // 自适应倍速并发在松手恢复原速后不再派发新分片，等在途分片按序落盘后无损交还单连接模式（4K/超高码率在 Wi-Fi 下持续保持并发防卡顿）
        const stopForSpeedRestore: boolean = plan.adaptiveAuto &&
          !PrefsStore.settings().btrEnabled &&
          !(this.isUltraHighResTarget(target) && !NetUtil.isCellular()) &&
          (sess === undefined || sess.playbackSpeed < 1.5);
        if (stopForSpeedRestore && activeWorkers === 0 && nextCommitIdx >= nextScheduleIdx) {
          yieldedToSerial = true;
          break;
        }
        if (writer.isBackpressured()) {
          await writer.waitForDrain();
          continue;
        }
        let launched: boolean = false;
        while (
          !stopForSpeedRestore &&
          nextScheduleIdx < totalChunks &&
          activeWorkers < plan.workers &&
          (nextScheduleIdx - nextCommitIdx) < plan.maxWindowSlots &&
          !writer.isBackpressured() &&
          !fatalFailed && !abortedAll && !isConnDead() && !writer.hasError()
        ) {
          const idx: number = nextScheduleIdx;
          nextScheduleIdx += 1;
          const cStart: number = tailStart + idx * plan.sliceBytes;
          const cEnd: number = Math.min(tailEnd, cStart + plan.sliceBytes - 1);
          const job: BtrChunkJob = {
            idx: idx,
            start: cStart,
            end: cEnd,
            totalLen: cEnd - cStart + 1,
            writtenToDownstream: 0,
            bufChunks: [],
            bufferedBytes: 0,
            done: false,
            failed: false,
            cancelCurrent: null
          };
          jobs.set(idx, job);
          activeWorkers += 1;
          launched = true;
          void runChunkWorker(job);
        }
        if (launched) {
          continue;
        }
        if (writer.isBackpressured()) {
          await writer.waitForDrain();
          continue;
        }
        if (activeWorkers === 0) {
          if (stopForSpeedRestore && nextCommitIdx >= nextScheduleIdx && nextCommitIdx < totalChunks) {
            yieldedToSerial = true;
          }
          break;
        }
        await new Promise<void>((resolve: () => void) => {
          wakeupResolve = resolve;
        });
      }
    } finally {
      if (fatalFailed || isConnDead() || writer.hasError()) {
        cancelAllWorkers();
      }
      writer.setOnWriteError(() => {});
      setActiveCancel(() => {
        writer.abort();
      });
      jobs.forEach((job: BtrChunkJob) => {
        job.bufChunks = [];
        job.bufferedBytes = 0;
      });
      jobs.clear();
    }

    if (fatalFailed) {
      if (sess !== undefined) {
        sess.upstreamErrors += 1;
      }
      this.recordUpstreamFailure();
      return { completed: false, nextStart: -1, yielded: false };
    }
    const elapsedTotalMs: number = Math.max(1, Date.now() - btrStartMs);
    if (totalBytesDelivered >= VIDEO_SPEED_SAMPLE_MIN_BYTES) {
      const kbps: number = Math.round((totalBytesDelivered / 1024) / (elapsedTotalMs / 1000));
      DiagLog.record('BTR', (yieldedToSerial ? 'yield' : 'done') + ' bytes=' + String(totalBytesDelivered) +
        ' ms=' + String(elapsedTotalMs) + ' kbps=' + String(kbps));
    }
    if (nextCommitIdx >= totalChunks) {
      return { completed: true, nextStart: tailEnd + 1, yielded: false };
    }
    if (yieldedToSerial && !abortedAll && !isConnDead() && !writer.hasError()) {
      const resumedStart: number = Math.min(tailEnd + 1, tailStart + nextCommitIdx * plan.sliceBytes);
      return { completed: resumedStart > tailEnd, nextStart: resumedStart, yielded: true };
    }
    return { completed: false, nextStart: -1, yielded: false };
  }

  /**
   * 有界分段拉流续传（核心防卡顿引擎，开启 BTR 或高分辨率倍速期自动无缝切换多线程多节点并发引擎）：
   * - 将剩余 [tailStart..tailEnd] 拆分为有界短分片（视频 2~3MB / 音频 512KB）顺序拉取并写入共享 writer；
   * - 播中触发长按倍速时可在同一 TCP 连接内就地升档为并发分片窗口，松手后按序无损交还单连接模式；
   * - onDataReceive 永远同步返回 len，绝不挂起上游 rcp；下游满缓冲时在两个短分片之间无上游连接状态下等待 writer.waitForDrain()，
   *   彻底消除 12s inactivityMs 误杀、CDN 空闲断链与长视频 16 次续传上限；
   * - 跨回调合并响应头并延迟至首个正文块校验 Content-Range，彻底根除 RCP 分段回调/302 重定向误杀。
   */
  private async streamBoundedTailWithFailover(
    writer: CoalescedTcpWriter,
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
    let consecutiveZeroRounds: number = 0;

    while (curStart <= tailEnd && !isConnDead() && !writer.hasError()) {
      if (writer.isBackpressured()) {
        setActiveCancel(() => {
          writer.abort();
        });
        await writer.waitForDrain();
        if (isConnDead() || writer.hasError()) {
          return false;
        }
      }

      const btrPlan: BtrPlan = this.resolveBtrPlan(sess, target, tailEnd - curStart + 1);
      if (btrPlan.enabled) {
        const btrOutcome: BtrTailOutcome = await this.streamBtrParallelTail(
          writer,
          sess,
          target,
          candidateUrls,
          curStart,
          tailEnd,
          btrPlan,
          isConnDead,
          setActiveCancel
        );
        if (btrOutcome.completed) {
          return true;
        }
        if (shouldResumeSerialAfterBtrYield(btrOutcome.yielded, btrOutcome.nextStart, curStart, tailEnd) &&
          !isConnDead() && !writer.hasError()) {
          curStart = btrOutcome.nextStart;
          continue;
        }
        return false;
      }

      const speedNow: number = sess !== undefined ? sess.playbackSpeed : 1.0;
      const chunkBytes: number = target.isAudio
        ? UPSTREAM_AUDIO_CHUNK_BYTES
        : ((speedNow >= 1.5 && this.isHighResVideoTarget(target))
          ? UPSTREAM_HIGHRES_BOOST_CHUNK_BYTES
          : UPSTREAM_VIDEO_CHUNK_BYTES);

      let progressed: boolean = false;

      for (let ui = 0; ui < candidateUrls.length; ui++) {
        if (isConnDead() || writer.hasError()) {
          return false;
        }
        const holder: RefCountedRcpSession = this.acquireMediaSession();
        const rcpSess: rcp.Session = holder.session;
        const targetUrl: string = candidateUrls[ui];
        this.recordSessionActiveUrl(sess, target, targetUrl);
        const chunkEnd: number = Math.min(tailEnd, curStart + chunkBytes - 1);
        const chunkLen: number = chunkEnd - curStart + 1;
        const chunkRange: string = 'bytes=' + String(curStart) + '-' + String(chunkEnd);
        const expectedStart: number = curStart;
        const chunkStartMs: number = Date.now();
        let aborted: boolean = false;
        let upstreamStatus: number = 0;
        let inRedirectResponse: boolean = false;
        let rangeVerified: boolean = false;
        let attemptSent: number = 0;
        let mergedHeaders: Record<string, string> = {};
        let cachedContentRange: string = '';
        let sawRemoteError: boolean = false;

        const req: rcp.Request = new rcp.Request(targetUrl, 'GET', this.buildUpstreamHeaders(chunkRange));
        const cancelReqOnly = (): void => {
          if (aborted) {
            return;
          }
          aborted = true;
          try {
            rcpSess.cancel(req);
          } catch (_ce) {
          }
        };
        const cancelAll = (): void => {
          writer.abort();
          cancelReqOnly();
        };
        writer.setOnWriteError(cancelAll);
        setActiveCancel(cancelAll);

        const events: rcp.HttpEventsHandler = {
          onStatusCodeReceive: (code: number) => {
            upstreamStatus = code;
            if (code >= 300 && code < 400) {
              inRedirectResponse = true;
              mergedHeaders = {};
              cachedContentRange = '';
              return;
            }
            if (code === 206) {
              // 绝不清空已收到的响应头，彻底修复 API 20+ 回调乱序擦除 Content-Range 导致 502 与 tail-chunk zero
              inRedirectResponse = false;
              return;
            }
            if (code >= 400 || (code >= 200 && code < 300 && code !== 206)) {
              sawRemoteError = true;
              cancelReqOnly();
            }
          },
          onHeaderReceive: (rawHdr: rcp.ResponseHeaders) => {
            if (aborted || isConnDead() || writer.hasError() || rangeVerified) {
              return;
            }
            if (upstreamStatus >= 400 || (upstreamStatus >= 200 && upstreamStatus < 300 && upstreamStatus !== 206)) {
              sawRemoteError = true;
              cancelReqOnly();
              return;
            }
            const hm: Record<string, string> = this.normalizeHeaderMap(rawHdr);
            const hasLocation: boolean = (hm['location'] ?? '') !== '';
            const hasCr: boolean = (hm['content-range'] ?? '') !== '';
            if (hasCr) {
              inRedirectResponse = false;
              cachedContentRange = hm['content-range'];
            }
            if ((inRedirectResponse && !hasCr) || (hasLocation && !hasCr)) {
              mergedHeaders = {};
              return;
            }
            this.mergeNormalizedHeaders(mergedHeaders, hm);
          },
          onDataReceive: (incomingData: ArrayBuffer): number => {
            const len: number = incomingData.byteLength;
            if (aborted || upstreamStatus >= 400 || isConnDead() || writer.hasError() || len === 0) {
              return len;
            }
            if (!rangeVerified) {
              if (this.isRejectedErrorHeader(mergedHeaders, chunkRange)) {
                sawRemoteError = true;
                cancelReqOnly();
                return len;
              }
              const crStr: string = (mergedHeaders['content-range'] ?? '') !== ''
                ? mergedHeaders['content-range']
                : cachedContentRange;
              const crBounds: ParsedByteRange | null = crStr !== '' ? parseContentRangeBounds(crStr) : null;
              if (crBounds === null || crBounds.start !== expectedStart) {
                sawRemoteError = true;
                cancelReqOnly();
                return len;
              }
              rangeVerified = true;
              this.consecutiveUpstreamFailures = 0;
              if (sess !== undefined) {
                sess.upstreamErrors = 0;
              }
              NetUtil.reportHostSuccess(targetUrl, false);
            }
            const remain: number = chunkLen - attemptSent;
            if (remain <= 0) {
              return len;
            }
            const take: number = Math.min(len, remain);
            writer.enqueue(new Uint8Array(incomingData.slice(0, take)));
            if (sess !== undefined) {
              sess.lastDeliveryMs = Date.now();
            }
            attemptSent += take;
            curStart += take;
            return len;
          }
        };

        req.configuration = {
          transfer: {
            autoRedirect: true,
            timeout: {
              connectMs: 3000,
              transferMs: target.isAudio ? 9000 : 14000,
              inactivityMs: target.isAudio ? 5000 : 5500
            }
          },
          tracing: {
            httpEventsHandler: events
          }
        };

        if (sess !== undefined) {
          sess.activeUpstreamFetches += 1;
        }
        try {
          await rcpSess.fetch(req);
        } catch (_re) {
          if (!isConnDead() && !writer.hasError() && !aborted) {
            sawRemoteError = true;
          }
        } finally {
          if (sess !== undefined) {
            sess.activeUpstreamFetches = Math.max(0, sess.activeUpstreamFetches - 1);
          }
          writer.setOnWriteError(() => {});
          setActiveCancel(() => {
            writer.abort();
          });
          this.releaseMediaSession(holder);
        }

        const chunkElapsedMs: number = Date.now() - chunkStartMs;
        if (curStart > tailEnd) {
          this.consecutiveUpstreamFailures = 0;
          if (!target.isAudio && attemptSent >= VIDEO_SPEED_SAMPLE_MIN_BYTES) {
            const slowNode: boolean = this.evaluateVideoChunkSpeed(targetUrl, attemptSent, chunkElapsedMs, sess, target);
            if (slowNode && candidateUrls.length > 1) {
              this.clearStaleResolvedUrl(target, targetUrl);
            }
          }
          if (sess !== undefined) {
            sess.upstreamErrors = 0;
            if (targetUrl === target.primaryUrl) {
              sess.primaryHit = true;
            } else {
              sess.backupHit = true;
            }
          }
          if (target.head !== null && target.head.resolvedUrl === '' && !NetUtil.isHostSlow(targetUrl)) {
            target.head.resolvedUrl = targetUrl;
          }
          return true;
        }
        if (isConnDead() || writer.hasError()) {
          return false;
        }
        if (attemptSent >= chunkLen) {
          progressed = true;
          consecutiveZeroRounds = 0;
          const slowNode: boolean = !target.isAudio && attemptSent >= VIDEO_SPEED_SAMPLE_MIN_BYTES &&
            this.evaluateVideoChunkSpeed(targetUrl, attemptSent, chunkElapsedMs, sess, target);
          if (sess !== undefined) {
            if (targetUrl === target.primaryUrl) {
              sess.primaryHit = true;
            } else {
              sess.backupHit = true;
            }
          }
          if (slowNode && candidateUrls.length > 1) {
            this.clearStaleResolvedUrl(target, targetUrl);
            candidateUrls.splice(ui, 1);
            candidateUrls.push(targetUrl);
          } else {
            if (target.head !== null && target.head.resolvedUrl === '') {
              target.head.resolvedUrl = targetUrl;
            }
            if (ui > 0) {
              candidateUrls.splice(ui, 1);
              candidateUrls.unshift(targetUrl);
            }
          }
          break;
        }
        if (attemptSent > 0) {
          progressed = true;
          consecutiveZeroRounds = 0;
          this.reportUpstreamErrorUrl(targetUrl, upstreamStatus);
          this.clearStaleResolvedUrl(target, targetUrl);
          if (candidateUrls.length > 1) {
            candidateUrls.splice(ui, 1);
            candidateUrls.push(targetUrl);
          }
          break;
        }
        if (sawRemoteError || upstreamStatus >= 400) {
          this.reportUpstreamErrorUrl(targetUrl, upstreamStatus);
        }
        this.clearStaleResolvedUrl(target, targetUrl);
      }

      if (!progressed) {
        consecutiveZeroRounds += 1;
        DiagLog.record('PROXY', 'tail-chunk zero round=' + String(consecutiveZeroRounds) +
          ' pos=' + String(curStart) + '/' + String(tailEnd));
        if (consecutiveZeroRounds >= MAX_CONSECUTIVE_CHUNK_FAILS) {
          if (sess !== undefined) {
            sess.upstreamErrors += 1;
          }
          this.recordUpstreamFailure();
          return false;
        }
        this.recycleMediaSession();
        await this.sleepAbortable(Math.min(1500, 300 * consecutiveZeroRounds), isConnDead, setActiveCancel, writer);
      }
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
    const isRangeReq: boolean = rangeHdr !== '';
    const parsed: ParsedByteRange | null = isRangeReq
      ? parseHttpRangeHeader(rangeHdr)
      : { start: 0, end: -1 };
    if (isRangeReq && parsed === null) {
      if (!isConnDead()) {
        try {
          await this.sendSimpleText(conn, '416 Range Not Satisfiable', 'text/plain', '');
        } catch (_re416) {
        }
      }
      return;
    }
    const reqStart: number = parsed !== null ? parsed.start : 0;
    const reqEnd: number = parsed !== null ? parsed.end : -1;
    const cfgBtr: AppSettings = PrefsStore.settings();
    const adaptiveBoostFirst: boolean = !target.isAudio && !NetUtil.isCellular() &&
      (this.isUltraHighResTarget(target) || (sess.playbackSpeed >= 1.5 && this.isSpeedBoostAccelTarget(target)));
    const useCompactBtrFirst: boolean = !target.isAudio && (cfgBtr.btrEnabled || adaptiveBoostFirst) &&
      cfgBtr.smoothPriority !== 'on' &&
      !(NetUtil.isCellular() && cfgBtr.dataSaverReadMode);
    const isBoundedShortUhd: boolean = !target.isAudio && this.isUltraHighResTarget(target) &&
      reqEnd >= reqStart && (reqEnd - reqStart + 1) <= 4 * 1024 * 1024;
    const chunkWindowBytes: number = target.isAudio
      ? UPSTREAM_AUDIO_CHUNK_BYTES
      : (useCompactBtrFirst
        ? (isBoundedShortUhd ? BTR_UHD_FIRST_CHUNK_CAP : BTR_FIRST_CHUNK_CAP)
        : UPSTREAM_VIDEO_CHUNK_BYTES);
    const resolved: string = target.head !== null ? target.head.resolvedUrl : '';
    const urls: string[] = this.buildCandidateUrls(target.primaryUrl, target.backupUrls, resolved);
    const writer: CoalescedTcpWriter = this.createWriterForTarget(conn, target, isConnDead, () => {});
    let saw416: boolean = false;

    try {
      for (let retryRound = 0; retryRound < 2; retryRound++) {
        if (retryRound > 0) {
          if (saw416 || isConnDead() || writer.hasError()) {
            break;
          }
          this.recycleMediaSession();
          await this.sleepAbortable(350, isConnDead, setActiveCancel, writer);
          if (isConnDead() || writer.hasError()) {
            return;
          }
        }
        for (let ui = 0; ui < urls.length; ui++) {
          this.recordSessionActiveUrl(sess, target, urls[ui]);
          sess.activeUpstreamFetches += 1;
          let res: BoundedChunkResult;
          try {
            res = await this.fetchBoundedFirstChunk(
              writer,
              urls[ui],
              isRangeReq,
              reqStart,
              reqEnd,
              chunkWindowBytes,
              target.mimeType,
              target.isAudio,
              isConnDead,
              setActiveCancel,
              target.patchCompatDvInit
            );
          } finally {
            sess.activeUpstreamFetches = Math.max(0, sess.activeUpstreamFetches - 1);
          }
          if (res.headersSent) {
            sess.lastDeliveryMs = Date.now();
            if (res.totalSize > 0 && target.totalSize <= 0) {
              target.totalSize = res.totalSize;
            }
            const firstChunkTargetLen: number = res.actualEnd >= reqStart
              ? (Math.min(res.actualEnd, reqStart + chunkWindowBytes - 1) - reqStart + 1)
              : -1;
            const firstChunkHealthy: boolean = res.completedRequested ||
              (firstChunkTargetLen > 0 && res.sentBytes >= firstChunkTargetLen);
            let firstChunkSlow: boolean = false;
            if (firstChunkHealthy) {
              this.consecutiveUpstreamFailures = 0;
              sess.upstreamErrors = 0;
              if (!target.isAudio && res.sentBytes >= VIDEO_SPEED_SAMPLE_MIN_BYTES) {
                firstChunkSlow = this.evaluateVideoChunkSpeed(urls[ui], res.sentBytes, res.elapsedMs, sess, target);
              }
              if (!firstChunkSlow) {
                NetUtil.reportHostSuccess(urls[ui], false);
              }
              if (firstChunkSlow && urls.length > 1) {
                this.clearStaleResolvedUrl(target, urls[ui]);
              } else if (!firstChunkSlow && target.head !== null && target.head.resolvedUrl === '' && !NetUtil.isHostSlow(urls[ui])) {
                target.head.resolvedUrl = urls[ui];
              }
              if (urls[ui] === target.primaryUrl) {
                sess.primaryHit = true;
              } else {
                sess.backupHit = true;
              }
            } else if (!isConnDead() && !res.writerErrored) {
              NetUtil.reportHostFailure(urls[ui]);
              this.clearStaleResolvedUrl(target, urls[ui]);
            }
            if (res.completedRequested || isConnDead() || res.writerErrored) {
              return;
            }
            const nextStart: number = reqStart + res.sentBytes;
            if (res.actualEnd >= nextStart) {
              const tailUrls: string[] = [];
              const keepFirstHead: boolean = firstChunkHealthy && !firstChunkSlow;
              if (keepFirstHead) {
                tailUrls.push(urls[ui]);
              }
              for (let j = 0; j < urls.length; j++) {
                if (j !== ui) {
                  tailUrls.push(urls[j]);
                }
              }
              if (!keepFirstHead) {
                tailUrls.push(urls[ui]);
              }
              await this.streamBoundedTailWithFailover(
                writer,
                sess,
                target,
                tailUrls,
                nextStart,
                res.actualEnd,
                isConnDead,
                setActiveCancel
              );
              return;
            }
            sess.upstreamErrors += 1;
            this.recordUpstreamFailure();
            return;
          }
          if (isConnDead() || res.writerErrored) {
            return;
          }
          if (res.upstreamStatus === 416) {
            saw416 = true;
          }
          this.reportUpstreamErrorUrl(urls[ui], res.upstreamStatus);
          this.clearStaleResolvedUrl(target, urls[ui]);
        }
      }
    } finally {
      if (!isConnDead() && !writer.hasError()) {
        await writer.finish();
      }
      setActiveCancel(null);
    }

    if (saw416) {
      if (!isConnDead()) {
        try {
          await this.sendSimpleText(conn, '416 Range Not Satisfiable', 'text/plain', '');
        } catch (_e416) {
        }
      }
      return;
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

  /**
   * 有界首分片上游拉取：
   * - 无论客户端请求多大的范围或开放区间，上游均只拉取首段有界窗口（视频 2MB / 音频 512KB）；
   * - 跨 onHeaderReceive 回调合并响应头并延迟至首个正文块统一校验并输出精确下游 206/200 响应头（含准确 Content-Range 与总 Content-Length）；
   * - onDataReceive 永远同步返回 len，彻底杜绝背压挂起导致的 12s inactivityMs 超时与分段头错乱。
   */
  private async fetchBoundedFirstChunk(
    writer: CoalescedTcpWriter,
    targetUrl: string,
    isRangeReq: boolean,
    reqStart: number,
    reqEnd: number,
    chunkWindowBytes: number,
    defaultMime: string,
    isAudio: boolean,
    isConnDead: () => boolean,
    setActiveCancel: (fn: (() => void) | null) => void,
    patchCompatDvInit: boolean = false
  ): Promise<BoundedChunkResult> {
    const holder: RefCountedRcpSession = this.acquireMediaSession();
    const sess: rcp.Session = holder.session;
    const firstChunkEnd: number = reqEnd >= 0
      ? Math.min(reqEnd, reqStart + chunkWindowBytes - 1)
      : (reqStart + chunkWindowBytes - 1);
    const upstreamRangeHdr: string = 'bytes=' + String(reqStart) + '-' + String(firstChunkEnd);

    let aborted: boolean = false;
    let headersSent: boolean = false;
    let upstreamStatus: number = 0;
    let inRedirectResponse: boolean = false;
    let totalSize: number = -1;
    let actualEnd: number = -1;
    let chunkExpectedBytes: number = -1;
    let sentBytes: number = 0;
    let fetchFailed: boolean = false;
    let isWhole200Passthrough: boolean = false;
    let mergedHeaders: Record<string, string> = {};
    let cachedContentRange: string = '';
    let cachedContentLength: string = '';
    let cachedContentType: string = '';
    const fetchStartMs: number = Date.now();
    const enc: util.TextEncoder = util.TextEncoder.create('utf-8');
    const bufferTinyDvInit: boolean = patchCompatDvInit && isRangeReq && reqStart === 0 && reqEnd >= 64 && reqEnd <= 65535;
    const tinyDvInitChunks: Uint8Array[] = [];
    let tinyDvInitFlushed: boolean = false;
    const flushTinyDvInitIfNeeded = (): void => {
      if (!bufferTinyDvInit || tinyDvInitFlushed || tinyDvInitChunks.length === 0) {
        return;
      }
      tinyDvInitFlushed = true;
      let totalLen: number = 0;
      for (let i = 0; i < tinyDvInitChunks.length; i++) {
        totalLen += tinyDvInitChunks[i].byteLength;
      }
      const combined: Uint8Array = new Uint8Array(totalLen);
      let off: number = 0;
      for (let i = 0; i < tinyDvInitChunks.length; i++) {
        combined.set(tinyDvInitChunks[i], off);
        off += tinyDvInitChunks[i].byteLength;
      }
      if (combined.byteLength >= 64) {
        const dvRes: Mp4DvInitInspectResult = inspectAndPatchMp4InitDolbyVision(combined, true);
        if (dvRes.patched) {
          DiagLog.record('PROXY', 'dv-init-tail-patch ' + dvRes.sampleEntryFourCc + '->' + dvRes.patchedToFourCc +
            ' p=' + String(dvRes.dvProfile) + ' ccid=' + String(dvRes.blCompatId));
        }
      }
      writer.enqueue(combined);
    };

    const req: rcp.Request = new rcp.Request(targetUrl, 'GET', this.buildUpstreamHeaders(upstreamRangeHdr));
    const cancelReqOnly = (): void => {
      if (aborted) {
        return;
      }
      aborted = true;
      try {
        sess.cancel(req);
      } catch (_ce) {
      }
    };
    const cancelAll = (): void => {
      writer.abort();
      cancelReqOnly();
    };
    writer.setOnWriteError(cancelAll);
    setActiveCancel(cancelAll);

    const events: rcp.HttpEventsHandler = {
      onStatusCodeReceive: (code: number) => {
        upstreamStatus = code;
        if (code >= 300 && code < 400) {
          inRedirectResponse = true;
          mergedHeaders = {};
          cachedContentRange = '';
          cachedContentLength = '';
          cachedContentType = '';
          return;
        }
        if (code >= 200 && code < 300) {
          // 绝不清空已收集的 200/206 响应头，避免 API 20+ 状态码晚于 Header 回调把 Content-Range 抹空触发 502
          inRedirectResponse = false;
          return;
        }
        if (code >= 400) {
          cancelReqOnly();
        }
      },
      onHeaderReceive: (rawHdr: rcp.ResponseHeaders) => {
        if (aborted || isConnDead() || writer.hasError() || headersSent) {
          return;
        }
        if (upstreamStatus >= 400) {
          cancelReqOnly();
          return;
        }
        const hm: Record<string, string> = this.normalizeHeaderMap(rawHdr);
        const hasLocation: boolean = (hm['location'] ?? '') !== '';
        const hasCr: boolean = (hm['content-range'] ?? '') !== '';
        if (hasCr) {
          inRedirectResponse = false;
          cachedContentRange = hm['content-range'];
        }
        if ((hm['content-length'] ?? '') !== '') {
          cachedContentLength = hm['content-length'];
        }
        if ((hm['content-type'] ?? '') !== '') {
          cachedContentType = hm['content-type'];
        }
        if ((inRedirectResponse && !hasCr) || (hasLocation && !hasCr)) {
          mergedHeaders = {};
          return;
        }
        this.mergeNormalizedHeaders(mergedHeaders, hm);
      },
      onDataReceive: (incomingData: ArrayBuffer): number => {
        const len: number = incomingData.byteLength;
        if (aborted || upstreamStatus >= 400 || isConnDead() || writer.hasError() || len === 0) {
          return len;
        }
        if (!headersSent) {
          if (this.isRejectedErrorHeader(mergedHeaders, upstreamRangeHdr)) {
            cancelReqOnly();
            return len;
          }
          const contentRange: string = (mergedHeaders['content-range'] ?? '') !== ''
            ? mergedHeaders['content-range']
            : cachedContentRange;
          const contentLength: string = (mergedHeaders['content-length'] ?? '') !== ''
            ? mergedHeaders['content-length']
            : cachedContentLength;
          const contentType: string = (mergedHeaders['content-type'] ?? '') !== ''
            ? mergedHeaders['content-type']
            : (cachedContentType !== '' ? cachedContentType : defaultMime);
          const crBounds: ParsedByteRange | null = contentRange !== '' ? parseContentRangeBounds(contentRange) : null;
          const crTotal: number = contentRange !== '' ? parseContentRangeTotal(contentRange) : -1;

          if (crBounds !== null) {
            if (crBounds.start !== reqStart || crTotal <= 0) {
              cancelReqOnly();
              return len;
            }
            totalSize = crTotal;
            actualEnd = reqEnd >= 0 ? Math.min(reqEnd, totalSize - 1) : (totalSize - 1);
            if (actualEnd < reqStart) {
              cancelReqOnly();
              return len;
            }
            const downstreamTotalLen: number = actualEnd - reqStart + 1;
            const upstreamSliceEnd: number = Math.min(crBounds.end, actualEnd);
            chunkExpectedBytes = upstreamSliceEnd - reqStart + 1;
            const statusLine: string = isRangeReq ? '206 Partial Content' : '200 OK';
            let respHdr: string =
              'HTTP/1.1 ' + statusLine + '\r\n' +
              'Content-Type: ' + contentType + '\r\n' +
              'Accept-Ranges: bytes\r\n' +
              'Access-Control-Allow-Origin: *\r\n';
            if (isRangeReq) {
              respHdr += 'Content-Range: bytes ' + String(reqStart) + '-' + String(actualEnd) + '/' + String(totalSize) + '\r\n';
            }
            respHdr += 'Content-Length: ' + String(downstreamTotalLen) + '\r\n' +
              'Connection: close\r\n\r\n';
            headersSent = true;
            writer.enqueue(enc.encodeInto(respHdr));
          } else {
            // 上游未返回 Content-Range（例如返回整文件 200 OK）：仅当请求起点为 0 时允许透传，否则严禁破坏字节偏移
            if (reqStart > 0 || upstreamStatus >= 300) {
              cancelReqOnly();
              return len;
            }
            const clNum: number = contentLength !== '' ? Number(contentLength.trim()) : -1;
            if (Number.isFinite(clNum) && clNum > 0) {
              totalSize = Math.floor(clNum);
              actualEnd = reqEnd >= 0 ? Math.min(reqEnd, totalSize - 1) : (totalSize - 1);
              if (actualEnd < reqStart) {
                cancelReqOnly();
                return len;
              }
              const downstreamTotalLen: number = actualEnd - reqStart + 1;
              chunkExpectedBytes = downstreamTotalLen;
              isWhole200Passthrough = true;
              const statusLine: string = isRangeReq ? '206 Partial Content' : '200 OK';
              let respHdr: string =
                'HTTP/1.1 ' + statusLine + '\r\n' +
                'Content-Type: ' + contentType + '\r\n' +
                'Accept-Ranges: bytes\r\n' +
                'Access-Control-Allow-Origin: *\r\n';
              if (isRangeReq) {
                respHdr += 'Content-Range: bytes 0-' + String(actualEnd) + '/' + String(totalSize) + '\r\n';
              }
              respHdr += 'Content-Length: ' + String(downstreamTotalLen) + '\r\n' +
                'Connection: close\r\n\r\n';
              headersSent = true;
              writer.enqueue(enc.encodeInto(respHdr));
            } else {
              if (isRangeReq) {
                cancelReqOnly();
                return len;
              }
              isWhole200Passthrough = true;
              headersSent = true;
              const fallbackHdr: string =
                'HTTP/1.1 200 OK\r\n' +
                'Content-Type: ' + contentType + '\r\n' +
                'Accept-Ranges: bytes\r\n' +
                'Access-Control-Allow-Origin: *\r\n' +
                'Connection: close\r\n\r\n';
              writer.enqueue(enc.encodeInto(fallbackHdr));
            }
          }
        }
        let take: number = len;
        if (chunkExpectedBytes > 0) {
          const remain: number = chunkExpectedBytes - sentBytes;
          if (remain <= 0) {
            if (isWhole200Passthrough) {
              cancelReqOnly();
            }
            return len;
          }
          take = Math.min(len, remain);
        }
        const copySlice: Uint8Array = new Uint8Array(incomingData.slice(0, take));
        if (bufferTinyDvInit) {
          tinyDvInitChunks.push(copySlice);
        } else {
          writer.enqueue(copySlice);
        }
        sentBytes += take;
        if (bufferTinyDvInit && chunkExpectedBytes > 0 && sentBytes >= chunkExpectedBytes) {
          flushTinyDvInitIfNeeded();
        }
        if (isWhole200Passthrough && chunkExpectedBytes > 0 && sentBytes >= chunkExpectedBytes) {
          cancelReqOnly();
        }
        return len;
      }
    };

    req.configuration = {
      transfer: {
        autoRedirect: true,
        timeout: {
          connectMs: 3000,
          transferMs: isAudio ? 9000 : 14000,
          inactivityMs: isAudio ? 5000 : 5500
        }
      },
      tracing: {
        httpEventsHandler: events
      }
    };

    try {
      const resp: rcp.Response = await sess.fetch(req);
      if (upstreamStatus === 0 && resp.statusCode > 0) {
        upstreamStatus = resp.statusCode;
      }
      if (!isConnDead() && !writer.hasError()) {
        flushTinyDvInitIfNeeded();
      }
    } catch (_re) {
      fetchFailed = true;
    } finally {
      writer.setOnWriteError(() => {});
      setActiveCancel(() => {
        writer.abort();
      });
      this.releaseMediaSession(holder);
    }

    const completedRequested: boolean = headersSent && !writer.hasError() && !isConnDead() &&
      (actualEnd >= reqStart ? (reqStart + sentBytes) > actualEnd : (!fetchFailed && !aborted));
    return {
      headersSent: headersSent,
      completedRequested: completedRequested,
      totalSize: totalSize,
      actualEnd: actualEnd,
      sentBytes: sentBytes,
      writerErrored: writer.hasError(),
      upstreamStatus: upstreamStatus,
      elapsedMs: Date.now() - fetchStartMs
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
    for (let ui = 0; ui < urls.length; ui++) {
      const holder: RefCountedRcpSession = this.acquireMediaSession();
      const sess: rcp.Session = holder.session;
      try {
        let req: rcp.Request = new rcp.Request(urls[ui], 'HEAD', this.buildUpstreamHeaders(rangeHdr));
        req.configuration = {
          transfer: {
            autoRedirect: true,
            timeout: {
              connectMs: 3000,
              transferMs: 6000
            }
          }
        };
        let resp: rcp.Response = await sess.fetch(req);
        let hm: Record<string, string> = this.normalizeHeaderMap(resp.headers);
        let uLen: string = hm['content-length'] ?? '';
        if (resp.statusCode < 200 || resp.statusCode >= 300 || uLen === '') {
          req = new rcp.Request(urls[ui], 'GET', this.buildUpstreamHeaders('bytes=0-0'));
          req.configuration = {
            transfer: {
              autoRedirect: true,
              timeout: {
                connectMs: 3000,
                transferMs: 6000
              }
            }
          };
          resp = await sess.fetch(req);
          hm = this.normalizeHeaderMap(resp.headers);
          const crTotal: number = parseContentRangeTotal(hm['content-range'] ?? '');
          if (crTotal > 0) {
            uLen = String(crTotal);
          }
        }
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          NetUtil.reportHostSuccess(urls[ui], false);
          const uLenNum: number = uLen !== '' ? Number(uLen) : -1;
          if (Number.isFinite(uLenNum) && uLenNum > 0 && target.totalSize <= 0) {
            target.totalSize = Math.floor(uLenNum);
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
          if (!isConnDead()) {
            await this.sendBytesChunked(conn, enc.encodeInto(hdr));
          }
          return;
        }
      } catch (_he) {
      } finally {
        this.releaseMediaSession(holder);
      }
    }
    await this.sendSimpleText(conn, '502 Upstream Error', 'text/plain', '');
  }

  private async handleSingleRequest(
    conn: socket.TCPSocketConnection,
    reqText: string,
    isConnDead: () => boolean,
    setActiveCancel: (fn: (() => void) | null) => void,
    bindSessionId: (sid: number) => void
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
        if (Number.isFinite(sid) && sid > 0) {
          bindSessionId(sid);
        }
        let sess: DashProxySession | undefined = Number.isFinite(sid) ? this.sessions.get(sid) : undefined;
        if (sess === undefined && (!Number.isFinite(sid) || sid <= 0) && this.sessionOrder.length > 0) {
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
          if (Number.isFinite(sid) && sid > 0) {
            bindSessionId(sid);
          }
          const kind: string = segParts[1];
          const sess: DashProxySession | undefined = Number.isFinite(sid) ? this.sessions.get(sid) : undefined;
          let target: ProxyTrackTarget | null = null;
          let forceNoRedirect: boolean = false;
          if (sess !== undefined) {
            this.touchSession(sid);
            if (kind === 'a.m4s') {
              target = sess.audioTarget;
            } else if (kind === 'a_proxy.m4s') {
              target = sess.audioTarget;
              forceNoRedirect = true;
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
            sid,
            sess,
            target,
            rangeHdr,
            isConnDead,
            setActiveCancel
          );
          if (hit) {
            return;
          }

          if (target.redirectSegments && !forceNoRedirect) {
            const resolvedUrl: string = (target.head !== null && target.head.resolvedUrl !== '')
              ? target.head.resolvedUrl
              : target.primaryUrl;
            await this.sendRedirect(conn, resolvedUrl);
            return;
          }

          if (sess !== undefined) {
            const bypassRollingForSidecarAudio: boolean = shouldBypassRollingCacheForSidecarAudio(kind === 'a_proxy.m4s');
            if (!bypassRollingForSidecarAudio) {
              const rollingHit: boolean = await this.tryServeViaRollingCache(
                conn,
                sid,
                sess,
                target,
                rangeHdr,
                isConnDead,
                setActiveCancel
              );
              if (rollingHit) {
                return;
              }
            }
            if (!sess.isStandaloneAudio && sess.playingSinceMs !== 0 && !target.isAudio && this.activeForegroundSid !== sid) {
              this.promoteRollingForegroundSession(sid);
            }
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
          let peerClosed: boolean = false;
          let closeInvoked: boolean = false;
          let listenersDetached: boolean = false;
          let handled: boolean = false;
          let reqBuf: string = '';
          let activeCancel: (() => void) | null = null;
          let idleTimer: number = -1;
          const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');

          const detachConnListeners = (): void => {
            if (listenersDetached) {
              return;
            }
            listenersDetached = true;
            try {
              conn.off('message');
            } catch (_om) {
            }
            try {
              conn.off('close');
            } catch (_oc) {
            }
            try {
              conn.off('error');
            } catch (_oe) {
            }
          };

          const clearIdleTimer = (): void => {
            if (idleTimer >= 0) {
              clearTimeout(idleTimer);
              idleTimer = -1;
            }
          };

          const markDead = (): void => {
            connDead = true;
            clearIdleTimer();
            if (activeCancel !== null) {
              const fn: () => void = activeCancel;
              activeCancel = null;
              try {
                fn();
              } catch (_e) {
              }
            }
          };

          const closeIfNeeded = (): void => {
            detachConnListeners();
            if (closeInvoked || peerClosed) {
              return;
            }
            closeInvoked = true;
            try {
              void conn.close().catch(() => {});
            } catch (_ce) {
            }
          };

          const connRec: ActiveLoopbackConn = {
            sid: 0,
            abort: (): void => {
              this.activeConns.delete(connRec);
              markDead();
              closeIfNeeded();
            }
          };
          this.activeConns.add(connRec);

          idleTimer = setTimeout(() => {
            idleTimer = -1;
            if (!handled && !connDead) {
              connRec.abort();
            }
          }, 15000);

          conn.on('close', () => {
            peerClosed = true;
            this.activeConns.delete(connRec);
            markDead();
            detachConnListeners();
          });
          conn.on('error', () => {
            this.activeConns.delete(connRec);
            markDead();
            closeIfNeeded();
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
              clearIdleTimer();
              const oneReq: string = reqBuf.substring(0, sepIdx);
              reqBuf = '';
              void this.handleSingleRequest(
                conn,
                oneReq,
                () => connDead,
                (fn: (() => void) | null) => {
                  activeCancel = fn;
                },
                (boundSid: number) => {
                  connRec.sid = boundSid;
                }
              ).finally(() => {
                this.activeConns.delete(connRec);
                markDead();
                closeIfNeeded();
              });
            } else if (reqBuf.length > 32768) {
              handled = true;
              connRec.abort();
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
