import { fileIo } from '@kit.CoreFileKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { DiagLog } from '../../common/DiagLog';
import { AppSettings, PrefsStore } from '../storage/PrefsStore';
import {
  countHealthyDownloadAlternatives,
  detectMidChunkThrottle,
  DownloadHostSpeedTracker,
  DownloadPoolPartition,
  DownloadSpeedVerdict,
  evaluateDownloadChunkSpeed,
  isRejectedDownloadErrorHeaders,
  MEDIA_DL_MAX_WINDOW_RAM_BYTES,
  MediaDownloadPlan,
  parseDownloadContentRange,
  ParsedDownloadRange,
  partitionDownloadPool,
  resolveAdaptiveChunkBytes,
  resolveMediaDownloadPlan,
  resolveProbeChunkBytes,
  shouldAbortSlowDownloadAttempt,
  shouldHedgeTailChunk,
  shouldUseMultiCdnDownload,
  StreamDownloadResult
} from './MediaDownloadRules';
import { NetUtil } from './NetUtil';

export interface MediaDownloadOptions {
  urls: string[];
  fd: number;
  expectedSizeBytes: number;
  userAgent: string;
  referer: string;
  formatError: (err: Object) => string;
  onProgress?: (written: number, total: number) => void;
  shouldCancel?: () => boolean;
  onRegisterCancel?: (cancelFn: (() => void) | null) => void;
  /** 本地沙箱 .part/.m4s 文件支持随机 offset 异步落盘，彻底消除滑动窗口队头阻塞 */
  allowOutOfOrderWrite?: boolean;
  /** 覆盖默认最大并发 worker 数（供并发下载音轨限流，避免抢占主视频轨带宽） */
  maxWorkersOverride?: number;
}

interface RefCountedDownloadSession {
  session: rcp.Session;
  inFlight: number;
  retired: boolean;
}

interface OrderedWriteBatch {
  offset: number;
  chunks: Uint8Array[];
  bytes: number;
}

interface DownloadChunkJob {
  idx: number;
  start: number;
  end: number;
  totalLen: number;
  receivedBytes: number;
  stagingBuf: Uint8Array;
  done: boolean;
  committed: boolean;
  failed: boolean;
  hedged: boolean;
  activeUrl: string;
  activeHost: string;
  activeAttemptStartMs: number;
  cancelCurrent: (() => void) | null;
  cancelHedge: (() => void) | null;
}

interface ProbeOutcome {
  kind: 'done' | 'continue_parallel' | 'continue_serial' | 'cancelled' | 'failed';
  writtenBytes: number;
  totalBytes: number;
  statusCode: number;
  errorMsg: string;
  usedUrl: string;
  rangeUnsupportedUrl: string;
}

const PROGRESS_EMIT_MIN_INTERVAL_MS: number = 140;
const WATCHDOG_INTERVAL_MS: number = 500;
const MAX_ZERO_ROUNDS_PER_CHUNK: number = 4;
const MAX_WRITE_COALESCE_BYTES: number = 640 * 1024;
const MAX_DISK_QUEUE_BACKPRESSURE_BYTES: number = 16 * 1024 * 1024;
const EMPTY_U8: Uint8Array = new Uint8Array(0);

function toExactArrayBuffer(u8: Uint8Array): ArrayBuffer {
  if (u8.byteOffset === 0 && u8.byteLength === u8.buffer.byteLength) {
    return u8.buffer;
  }
  return u8.buffer.slice(u8.byteOffset, u8.byteOffset + u8.byteLength);
}

function normalizeResponseHeaders(raw: rcp.ResponseHeaders | undefined): Record<string, string> {
  const out: Record<string, string> = {};
  if (raw === undefined) {
    return out;
  }
  const keys: string[] = Object.keys(raw);
  for (let i = 0; i < keys.length; i++) {
    const k: string = keys[i];
    const v: Object | undefined = raw[k];
    if (typeof v === 'string') {
      out[k.toLowerCase()] = v;
    } else if (Array.isArray(v) && v.length > 0) {
      out[k.toLowerCase()] = String(v[0]);
    }
  }
  return out;
}

function mergeResponseHeaders(target: Record<string, string>, incoming: Record<string, string>): void {
  const keys: string[] = Object.keys(incoming);
  for (let i = 0; i < keys.length; i++) {
    target[keys[i]] = incoming[keys[i]];
  }
}

function buildMediaHeaders(userAgent: string, referer: string, rangeHeader?: string): rcp.RequestHeaders {
  const headers: rcp.RequestHeaders = {
    'user-agent': userAgent,
    'referer': referer,
    'accept': '*/*',
    'accept-encoding': 'identity'
  };
  if (rangeHeader !== undefined && rangeHeader !== '') {
    headers['range'] = rangeHeader;
  }
  return headers;
}

/**
 * 顺序异步文件写入器：
 * - 将所有并发分片落盘严格串行化并通过异步 fileIo.write 脱离主线程执行，消除主线程 2MB writeSync 卡顿；
 * - 对同一块内的零碎网络包合并至单次大块 syscall，大幅降低 IPC 与系统调用次数；
 * - 兼容沙箱 .part 文件与 DocumentViewPicker 系统文件描述符（零随机稀疏洞），退出前必经 finish() 排空防 fd 竞态关闭。
 */
class OrderedFdWriter {
  private readonly fd: number;
  private queue: OrderedWriteBatch[] = [];
  private flushing: boolean = false;
  private flushPromise: Promise<void> = Promise.resolve();
  private aborted: boolean = false;
  private errored: boolean = false;
  private lastErrorMsg: string = '';
  private pendingBytes: number = 0;
  private backpressureWaiters: Array<() => void> = [];
  public flushedBytes: number = 0;
  public totalWrittenBytes: number = 0;

  constructor(fd: number) {
    this.fd = fd;
  }

  hasError(): boolean {
    return this.errored;
  }

  errorMessage(): string {
    return this.lastErrorMsg;
  }

  queuedBytes(): number {
    return this.pendingBytes;
  }

  private notifyDrainWaiters(): void {
    if (this.backpressureWaiters.length === 0) {
      return;
    }
    const list: Array<() => void> = this.backpressureWaiters;
    this.backpressureWaiters = [];
    for (let i = 0; i < list.length; i++) {
      list[i]();
    }
  }

  waitBelow(limitBytes: number): Promise<void> {
    if (this.aborted || this.errored || this.pendingBytes <= limitBytes) {
      return Promise.resolve();
    }
    return new Promise<void>((resolve: () => void) => {
      this.backpressureWaiters.push(resolve);
    });
  }

  enqueue(offset: number, chunks: Uint8Array[]): void {
    if (this.aborted || this.errored || chunks.length === 0) {
      return;
    }
    let batchBytes: number = 0;
    for (let i = 0; i < chunks.length; i++) {
      batchBytes += chunks[i].byteLength;
    }
    if (batchBytes <= 0) {
      return;
    }
    this.pendingBytes += batchBytes;
    this.queue.push({ offset: offset, chunks: chunks, bytes: batchBytes });
    if (!this.flushing) {
      this.flushing = true;
      this.flushPromise = this.runFlush();
    }
  }

  abort(): void {
    this.aborted = true;
    this.queue = [];
    this.pendingBytes = 0;
    this.notifyDrainWaiters();
  }

  async resetAfterTruncate(): Promise<void> {
    this.abort();
    await this.finish();
    this.aborted = false;
    this.errored = false;
    this.lastErrorMsg = '';
    this.flushedBytes = 0;
    this.totalWrittenBytes = 0;
    this.pendingBytes = 0;
  }

  async finish(): Promise<void> {
    if (this.flushing) {
      await this.flushPromise;
    }
  }

  private async writeBufferAt(offset: number, buf: ArrayBuffer): Promise<void> {
    const total: number = buf.byteLength;
    let pos: number = 0;
    while (pos < total) {
      if (this.aborted) {
        return;
      }
      const sliceBuf: ArrayBuffer = pos === 0 ? buf : buf.slice(pos);
      const written: number = await fileIo.write(this.fd, sliceBuf, { offset: offset + pos });
      if (written <= 0) {
        throw new Error('写入字节数为 0');
      }
      pos += written;
    }
    this.totalWrittenBytes += total;
    const endOffset: number = offset + total;
    if (endOffset > this.flushedBytes) {
      this.flushedBytes = endOffset;
    }
  }

  private async runFlush(): Promise<void> {
    try {
      while (this.queue.length > 0 && !this.aborted && !this.errored) {
        const batch: OrderedWriteBatch = this.queue.shift()!;
        let curOffset: number = batch.offset;
        const chunks: Uint8Array[] = batch.chunks;
        let i: number = 0;
        while (i < chunks.length && !this.aborted && !this.errored) {
          if (chunks[i].byteLength >= MAX_WRITE_COALESCE_BYTES || i + 1 >= chunks.length) {
            const single: Uint8Array = chunks[i];
            i += 1;
            if (single.byteLength > 0) {
              await this.writeBufferAt(curOffset, toExactArrayBuffer(single));
              curOffset += single.byteLength;
            }
            continue;
          }
          let mergedLen: number = 0;
          let j: number = i;
          while (j < chunks.length && (mergedLen === 0 || (mergedLen + chunks[j].byteLength) <= MAX_WRITE_COALESCE_BYTES)) {
            mergedLen += chunks[j].byteLength;
            j += 1;
          }
          if (j === i + 1) {
            const one: Uint8Array = chunks[i];
            i = j;
            if (one.byteLength > 0) {
              await this.writeBufferAt(curOffset, toExactArrayBuffer(one));
              curOffset += one.byteLength;
            }
          } else {
            const mergedBuf: ArrayBuffer = new ArrayBuffer(mergedLen);
            const merged: Uint8Array = new Uint8Array(mergedBuf);
            let pos: number = 0;
            for (let k = i; k < j; k++) {
              merged.set(chunks[k], pos);
              pos += chunks[k].byteLength;
            }
            i = j;
            await this.writeBufferAt(curOffset, mergedBuf);
            curOffset += mergedLen;
          }
        }
        this.pendingBytes = Math.max(0, this.pendingBytes - batch.bytes);
        this.notifyDrainWaiters();
      }
    } catch (e) {
      this.errored = true;
      this.lastErrorMsg = e instanceof Error ? e.message : String(e);
      this.queue = [];
      this.pendingBytes = 0;
      this.notifyDrainWaiters();
    } finally {
      this.flushing = false;
      this.notifyDrainWaiters();
    }
  }
}

/**
 * 离线缓存 / 导出大文件专用多节点并发 Range 流式下载引擎：
 * - 独立引用计数 rcp 连接池（maxConnectionsPerHost=8, maxTotalConnections=24），失败安全轮换不误杀在途流；
 * - 严格隔离国内官方 UPOS 主并发池与 PCDN/海外兜底池，彻底杜绝盲目轮转撞慢节点；
 * - 实时 EWMA 节点速度排行（高速梯队优先 + 双节点分摊防单节点 IP 限流）+ 动态分片自适应（640KB->2MB Wi-Fi / 512KB->1.5MB 蜂窝，中段突发限速自动回落）；
 * - 沙箱文件直写 offset 消除队头阻塞 + 相对速度早停切链 + 尾部慢片竞争对冲 + 单次拷贝缓冲 + 毫秒级即时取消。
 */
export class MediaDownloadEngine {
  private static sessionHolder: RefCountedDownloadSession | null = null;
  private static consecutiveSessionFails: number = 0;
  private static hostTracker: DownloadHostSpeedTracker = new DownloadHostSpeedTracker();
  private static lastNetworkKind: string = '';

  static resetHostSpeedTracker(): void {
    MediaDownloadEngine.hostTracker.reset();
  }

  private static acquireSession(): RefCountedDownloadSession {
    if (MediaDownloadEngine.sessionHolder === null || MediaDownloadEngine.sessionHolder.retired) {
      MediaDownloadEngine.sessionHolder = {
        session: rcp.createSession({
          connectionConfiguration: {
            maxConnectionsPerHost: 8,
            maxTotalConnections: 24
          },
          requestConfiguration: {
            transfer: {
              timeout: {
                connectMs: 4500,
                transferMs: 25000,
                inactivityMs: 9000
              },
              autoRedirect: true,
              maxAutoRedirects: 6
            }
          }
        }),
        inFlight: 0,
        retired: false
      };
    }
    MediaDownloadEngine.sessionHolder.inFlight += 1;
    return MediaDownloadEngine.sessionHolder;
  }

  private static releaseSession(holder: RefCountedDownloadSession): void {
    holder.inFlight = Math.max(0, holder.inFlight - 1);
    if (holder.retired && holder.inFlight <= 0) {
      try {
        holder.session.close();
      } catch (_ce) {
      }
    }
  }

  private static recycleSession(): void {
    MediaDownloadEngine.consecutiveSessionFails = 0;
    const old: RefCountedDownloadSession | null = MediaDownloadEngine.sessionHolder;
    MediaDownloadEngine.sessionHolder = null;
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

  private static recordSessionFailure(): void {
    MediaDownloadEngine.consecutiveSessionFails += 1;
    if (MediaDownloadEngine.consecutiveSessionFails >= 4) {
      MediaDownloadEngine.recycleSession();
    }
  }

  private static buildCandidatePool(cleanUrls: string[], multiCdn: boolean, directCell: boolean): string[] {
    if (!multiCdn) {
      return cleanUrls.slice();
    }
    const expanded: string[] = NetUtil.expandBtrCdnUrls(cleanUrls);
    const pool: string[] = expanded.length > 0 ? expanded.slice() : cleanUrls.slice();
    if (!directCell) {
      for (let i = 0; i < cleanUrls.length; i++) {
        if (pool.indexOf(cleanUrls[i]) < 0) {
          pool.push(cleanUrls[i]);
        }
      }
    }
    return pool;
  }

  private static applySpeedVerdict(
    url: string,
    bytes: number,
    elapsedMs: number,
    isCellular: boolean,
    activeWorkers: number = 1,
    primaryPool: string[] = []
  ): DownloadSpeedVerdict {
    const nowMs: number = Date.now();
    const ewmaKbps: number = MediaDownloadEngine.hostTracker.recordSuccess(url, bytes, elapsedMs, nowMs);
    const verdict: DownloadSpeedVerdict = evaluateDownloadChunkSpeed(bytes, elapsedMs, isCellular, activeWorkers);
    const bestPeerKbps: number = primaryPool.length > 0
      ? MediaDownloadEngine.hostTracker.getBestKbps(primaryPool, nowMs, NetUtil.extractHost(url))
      : 0;
    const isRelativelyThrottled: boolean = bestPeerKbps >= 1000 && ewmaKbps > 0 && ewmaKbps < (bestPeerKbps * 0.25);

    if (verdict === 'fast' && !isRelativelyThrottled) {
      NetUtil.reportHostSuccess(url, true);
    } else if (verdict === 'slow' || isRelativelyThrottled) {
      // 仅当单节点相对其他健康镜像显著限流或并发折算后仍低于绝对慢阈值时才上报全局慢节点，避免中速宽带多路并发误杀全池
      if (isRelativelyThrottled || activeWorkers <= 2 || bestPeerKbps <= 0) {
        NetUtil.reportHostSlow(url);
      }
      const kbps: number = elapsedMs > 0 ? Math.round((bytes / 1024) / (elapsedMs / 1000)) : 0;
      DiagLog.record('CACHE', 'dl_slow_rotate host=' + NetUtil.extractHost(url) + ' kbps=' + String(kbps) +
        ' peerBest=' + String(Math.round(bestPeerKbps)));
    } else {
      NetUtil.reportHostSuccess(url, false);
    }
    return verdict;
  }

  static async downloadMediaToFd(opts: MediaDownloadOptions): Promise<StreamDownloadResult> {
    const cleanUrls: string[] = [];
    for (let i = 0; i < opts.urls.length; i++) {
      const u: string = opts.urls[i].trim();
      if (u !== '' && cleanUrls.indexOf(u) < 0) {
        cleanUrls.push(u);
      }
    }
    if (cleanUrls.length === 0) {
      return {
        ok: false,
        bytesWritten: 0,
        totalBytes: 0,
        statusCode: 0,
        errorMsg: '无可用视频流地址',
        usedUrl: ''
      };
    }

    const dlStartMs: number = Date.now();
    const cfg: AppSettings = PrefsStore.settings();
    const isCell: boolean = NetUtil.isCellular();
    const netKind: string = isCell ? 'cell' : 'wifi';
    if (MediaDownloadEngine.lastNetworkKind !== '' && MediaDownloadEngine.lastNetworkKind !== netKind) {
      MediaDownloadEngine.hostTracker.reset();
    }
    MediaDownloadEngine.lastNetworkKind = netKind;

    const directCell: boolean = cfg.biliDirectTraffic && isCell;
    const multiCdn: boolean = shouldUseMultiCdnDownload(cfg.cdnNode, cfg.biliDirectTraffic, isCell);
    const pool: string[] = MediaDownloadEngine.buildCandidatePool(cleanUrls, multiCdn, directCell);
    const partition: DownloadPoolPartition = multiCdn
      ? partitionDownloadPool(pool)
      : { primary: pool.slice(), fallback: [] };
    const primaryPool: string[] = partition.primary.length > 0 ? partition.primary : pool.slice();
    const fallbackPool: string[] = partition.fallback;
    const allowOutOfOrder: boolean = opts.allowOutOfOrderWrite === true;
    const expectedTotal: number = opts.expectedSizeBytes > 0 ? Math.floor(opts.expectedSizeBytes) : 0;
    const writer: OrderedFdWriter = new OrderedFdWriter(opts.fd);

    let globalCancelled: boolean = false;
    const activeCancels: Set<() => void> = new Set<() => void>();
    let lastProgressEmitAt: number = 0;
    let reportedTotalBytes: number = expectedTotal;

    const isCancelledNow = (): boolean => {
      if (globalCancelled) {
        return true;
      }
      if (opts.shouldCancel !== undefined && opts.shouldCancel()) {
        globalCancelled = true;
        return true;
      }
      return false;
    };

    const triggerCancelAll = (): void => {
      globalCancelled = true;
      writer.abort();
      const fns: Array<() => void> = [];
      activeCancels.forEach((fn: () => void) => {
        fns.push(fn);
      });
      activeCancels.clear();
      for (let i = 0; i < fns.length; i++) {
        try {
          fns[i]();
        } catch (_ce) {
        }
      }
    };

    const emitProgress = (bytesNow: number, totalNow: number, force: boolean): void => {
      if (opts.onProgress === undefined || isCancelledNow()) {
        return;
      }
      const now: number = Date.now();
      if (!force && (now - lastProgressEmitAt) < PROGRESS_EMIT_MIN_INTERVAL_MS) {
        return;
      }
      lastProgressEmitAt = now;
      if (totalNow > 0) {
        reportedTotalBytes = totalNow;
      }
      const clamped: number = reportedTotalBytes > 0 ? Math.min(reportedTotalBytes, Math.max(0, bytesNow)) : Math.max(0, bytesNow);
      opts.onProgress(clamped, reportedTotalBytes);
    };

    if (opts.onRegisterCancel !== undefined) {
      opts.onRegisterCancel(triggerCancelAll);
    }

    DiagLog.record(
      'CACHE',
      'dl_start primary=' + String(primaryPool.length) + ' fallback=' + String(fallbackPool.length) +
        ' multiCdn=' + (multiCdn ? '1' : '0') + ' directWrite=' + (allowOutOfOrder ? '1' : '0') +
        ' expect=' + String(expectedTotal) + ' host0=' + NetUtil.extractHost(primaryPool[0])
    );

    try {
      if (isCancelledNow()) {
        return {
          ok: false,
          bytesWritten: 0,
          totalBytes: expectedTotal,
          statusCode: -2,
          errorMsg: '已取消下载',
          usedUrl: primaryPool[0]
        };
      }

      // 阶段 1：极速首块探测（256KB），校验 Range 支持、获取权威总字节数并即刻出首进度
      const probe: ProbeOutcome = await MediaDownloadEngine.runProbeChunk(
        primaryPool,
        fallbackPool,
        expectedTotal,
        isCell,
        multiCdn,
        writer,
        opts,
        activeCancels,
        isCancelledNow,
        emitProgress
      );

      if (probe.kind === 'cancelled' || isCancelledNow()) {
        triggerCancelAll();
        await writer.finish();
        DiagLog.record('CACHE', 'dl_cancelled stage=probe bytes=' + String(probe.writtenBytes));
        return {
          ok: false,
          bytesWritten: writer.flushedBytes,
          totalBytes: probe.totalBytes,
          statusCode: -2,
          errorMsg: '已取消下载',
          usedUrl: probe.usedUrl
        };
      }

      if (probe.kind === 'done') {
        await writer.finish();
        if (writer.hasError()) {
          return {
            ok: false,
            bytesWritten: writer.flushedBytes,
            totalBytes: probe.totalBytes,
            statusCode: 0,
            errorMsg: writer.errorMessage() !== '' ? writer.errorMessage() : '写入文件失败',
            usedUrl: probe.usedUrl
          };
        }
        emitProgress(writer.flushedBytes, writer.flushedBytes, true);
        const dtMs: number = Math.max(1, Date.now() - dlStartMs);
        const kbps: number = Math.round((writer.flushedBytes / 1024) / (dtMs / 1000));
        DiagLog.record('CACHE', 'dl_done_single bytes=' + String(writer.flushedBytes) + ' ms=' + String(dtMs) +
          ' kbps=' + String(kbps) + ' host=' + NetUtil.extractHost(probe.usedUrl));
        return {
          ok: true,
          bytesWritten: writer.flushedBytes,
          totalBytes: writer.flushedBytes,
          statusCode: probe.statusCode,
          errorMsg: '',
          usedUrl: probe.usedUrl
        };
      }

      if (probe.kind === 'failed') {
        await writer.finish();
        // 兜底：若 0 字节写入且节点不支持 Range，尝试无 Range 异步流式直写
        if (!isCancelledNow() && writer.flushedBytes === 0) {
          const fallbackRes: StreamDownloadResult = await MediaDownloadEngine.runNonRangeStreamFallback(
            probe.rangeUnsupportedUrl !== '' ? [probe.rangeUnsupportedUrl] : pool.slice(0, Math.min(2, pool.length)),
            expectedTotal,
            writer,
            opts,
            activeCancels,
            isCancelledNow,
            emitProgress
          );
          if (fallbackRes.ok || fallbackRes.statusCode === -2) {
            return fallbackRes;
          }
        }
        return {
          ok: false,
          bytesWritten: writer.flushedBytes,
          totalBytes: probe.totalBytes,
          statusCode: probe.statusCode,
          errorMsg: probe.errorMsg !== '' ? probe.errorMsg : '网络异常',
          usedUrl: probe.usedUrl
        };
      }

      // 阶段 2：规划尾段并发多节点自适应 Range 下载（或总大小未知时顺序 Range 续传）
      const totalBytes: number = probe.totalBytes;
      const tailStart: number = probe.writtenBytes;
      const remainBytes: number = totalBytes > tailStart ? (totalBytes - tailStart) : 0;
      const plan: MediaDownloadPlan = resolveMediaDownloadPlan({
        remainingBytes: remainBytes,
        isCellular: isCell,
        directTraffic: cfg.biliDirectTraffic,
        cdnNode: cfg.cdnNode,
        candidateCount: primaryPool.length,
        maxWorkersOverride: opts.maxWorkersOverride
      });

      if (probe.kind === 'continue_parallel' && plan.parallel && totalBytes > tailStart) {
        const tailRes: StreamDownloadResult = await MediaDownloadEngine.runParallelRangeTail(
          primaryPool,
          fallbackPool,
          tailStart,
          totalBytes,
          plan,
          isCell,
          allowOutOfOrder,
          writer,
          opts,
          activeCancels,
          isCancelledNow,
          triggerCancelAll,
          emitProgress,
          dlStartMs
        );
        await writer.finish();
        if (tailRes.ok && writer.hasError()) {
          return {
            ok: false,
            bytesWritten: writer.totalWrittenBytes,
            totalBytes: totalBytes,
            statusCode: 0,
            errorMsg: writer.errorMessage() !== '' ? writer.errorMessage() : '写入文件失败',
            usedUrl: tailRes.usedUrl
          };
        }
        if (tailRes.ok) {
          const finalBytes: number = allowOutOfOrder ? writer.totalWrittenBytes : writer.flushedBytes;
          if (finalBytes < totalBytes || writer.flushedBytes < totalBytes) {
            return {
              ok: false,
              bytesWritten: finalBytes,
              totalBytes: totalBytes,
              statusCode: 0,
              errorMsg: '文件写入不完整',
              usedUrl: tailRes.usedUrl
            };
          }
          emitProgress(totalBytes, totalBytes, true);
          return {
            ok: true,
            bytesWritten: totalBytes,
            totalBytes: totalBytes,
            statusCode: 206,
            errorMsg: '',
            usedUrl: tailRes.usedUrl
          };
        }
        return tailRes;
      }

      // 阶段 2B：剩余不足 2 片或总大小未知 -> 有界顺序 Range 下载（仍享高速节点排行与异步落盘）
      const serialRes: StreamDownloadResult = await MediaDownloadEngine.runSerialRangeTail(
        primaryPool,
        fallbackPool,
        tailStart,
        totalBytes,
        plan.chunkBytes,
        plan.multiCdn,
        isCell,
        writer,
        opts,
        activeCancels,
        isCancelledNow,
        emitProgress,
        dlStartMs
      );
      await writer.finish();
      if (serialRes.ok && writer.hasError()) {
        return {
          ok: false,
          bytesWritten: writer.flushedBytes,
          totalBytes: serialRes.totalBytes,
          statusCode: 0,
          errorMsg: writer.errorMessage() !== '' ? writer.errorMessage() : '写入文件失败',
          usedUrl: serialRes.usedUrl
        };
      }
      if (serialRes.ok) {
        const finalBytes: number = writer.flushedBytes;
        emitProgress(finalBytes, Math.max(serialRes.totalBytes, finalBytes), true);
        return {
          ok: true,
          bytesWritten: finalBytes,
          totalBytes: Math.max(serialRes.totalBytes, finalBytes),
          statusCode: 206,
          errorMsg: '',
          usedUrl: serialRes.usedUrl
        };
      }
      return serialRes;
    } finally {
      triggerCancelAll();
      await writer.finish();
      if (opts.onRegisterCancel !== undefined) {
        opts.onRegisterCancel(null);
      }
    }
  }

  private static async runProbeChunk(
    primaryPool: string[],
    fallbackPool: string[],
    expectedTotal: number,
    isCell: boolean,
    multiCdn: boolean,
    writer: OrderedFdWriter,
    opts: MediaDownloadOptions,
    activeCancels: Set<() => void>,
    isCancelledNow: () => boolean,
    emitProgress: (written: number, total: number, force: boolean) => void
  ): Promise<ProbeOutcome> {
    const probeLen: number = resolveProbeChunkBytes(expectedTotal);
    const probeEnd: number = probeLen - 1;
    const rangeVal: string = 'bytes=0-' + String(probeEnd);
    const ordered: string[] = MediaDownloadEngine.hostTracker.selectOrderedCandidates(
      primaryPool,
      fallbackPool,
      0,
      multiCdn,
      (u: string) => NetUtil.isHostBlacklisted(u),
      (u: string) => NetUtil.isHostSlow(u)
    );
    const maxAttempts: number = Math.max(ordered.length, 2);
    let lastStatus: number = 0;
    let lastErr: string = '';
    let lastUrl: string = ordered.length > 0 ? ordered[0] : primaryPool[0];
    let rangeUnsupportedUrl: string = '';

    for (let attempt = 0; attempt < maxAttempts; attempt++) {
      if (isCancelledNow()) {
        return {
          kind: 'cancelled',
          writtenBytes: 0,
          totalBytes: expectedTotal,
          statusCode: -2,
          errorMsg: '已取消下载',
          usedUrl: lastUrl,
          rangeUnsupportedUrl: rangeUnsupportedUrl
        };
      }
      const targetUrl: string = ordered[attempt % ordered.length];
      lastUrl = targetUrl;
      const holder: RefCountedDownloadSession = MediaDownloadEngine.acquireSession();
      const sess: rcp.Session = holder.session;
      const attemptStartMs: number = Date.now();
      let reqAborted: boolean = false;
      let abortedBySlow: boolean = false;
      let statusCode: number = 0;
      let inRedirect: boolean = false;
      let headersVerified: boolean = false;
      let mode200Stream: boolean = false;
      let expected200Len: number = 0;
      let totalBytes: number = expectedTotal;
      let received: number = 0;
      let streamWriteOffset: number = 0;
      let sawRemoteError: boolean = false;
      let mergedHeaders: Record<string, string> = {};
      let cachedCr: string = '';
      const probeBuffers: Uint8Array[] = [];

      const req: rcp.Request = new rcp.Request(
        targetUrl,
        'GET',
        buildMediaHeaders(opts.userAgent, opts.referer, rangeVal)
      );
      const cancelReqOnly = (): void => {
        if (reqAborted) {
          return;
        }
        reqAborted = true;
        try {
          sess.cancel(req);
        } catch (_ce) {
        }
      };
      activeCancels.add(cancelReqOnly);

      const watchdogId: number = setInterval(() => {
        if (reqAborted || isCancelledNow()) {
          cancelReqOnly();
          return;
        }
        if (mode200Stream) {
          return;
        }
        const nowMs: number = Date.now();
        const elapsed: number = nowMs - attemptStartMs;
        const altHealthy: number = Math.max(
          MediaDownloadEngine.hostTracker.countFasterAlternatives(
            primaryPool,
            targetUrl,
            (u: string) => NetUtil.isHostBlacklisted(u),
            (u: string) => NetUtil.isHostSlow(u),
            nowMs
          ),
          countHealthyDownloadAlternatives(
            primaryPool,
            targetUrl,
            (u: string) => NetUtil.isHostBlacklisted(u),
            (u: string) => NetUtil.isHostSlow(u)
          )
        );
        const refFast: number = MediaDownloadEngine.hostTracker.getBestKbps(
          primaryPool,
          nowMs,
          NetUtil.extractHost(targetUrl)
        );
        if (shouldAbortSlowDownloadAttempt({
          elapsedMs: elapsed,
          receivedBytes: received,
          isCellular: isCell,
          alternativeHealthyCount: altHealthy,
          isHeadOfLine: true,
          referenceFastKbps: refFast
        })) {
          abortedBySlow = true;
          cancelReqOnly();
        }
      }, WATCHDOG_INTERVAL_MS);

      const events: rcp.HttpEventsHandler = {
        onStatusCodeReceive: (code: number) => {
          statusCode = code;
          if (code >= 300 && code < 400) {
            inRedirect = true;
            mergedHeaders = {};
            cachedCr = '';
            return;
          }
          if (code === 206 || code === 200) {
            inRedirect = false;
            return;
          }
          sawRemoteError = true;
          cancelReqOnly();
        },
        onHeaderReceive: (rawHdr: rcp.ResponseHeaders) => {
          if (reqAborted || isCancelledNow() || headersVerified) {
            return;
          }
          if (statusCode >= 400) {
            sawRemoteError = true;
            cancelReqOnly();
            return;
          }
          const hm: Record<string, string> = normalizeResponseHeaders(rawHdr);
          const hasLoc: boolean = (hm['location'] ?? '') !== '';
          const hasCr: boolean = (hm['content-range'] ?? '') !== '';
          if (hasCr) {
            inRedirect = false;
            cachedCr = hm['content-range'];
          }
          if ((inRedirect && !hasCr) || (hasLoc && !hasCr)) {
            mergedHeaders = {};
            return;
          }
          mergeResponseHeaders(mergedHeaders, hm);
        },
        onDataReceive: (incomingData: ArrayBuffer): number => {
          const len: number = incomingData.byteLength;
          if (len === 0 || reqAborted || isCancelledNow() || statusCode >= 400 || writer.hasError()) {
            return len;
          }
          if (!headersVerified) {
            if (isRejectedDownloadErrorHeaders(mergedHeaders, statusCode === 206 ? rangeVal : '')) {
              sawRemoteError = true;
              cancelReqOnly();
              return len;
            }
            if (statusCode === 206) {
              const crStr: string = (mergedHeaders['content-range'] ?? '') !== ''
                ? mergedHeaders['content-range']
                : cachedCr;
              const crBounds: ParsedDownloadRange | null = crStr !== '' ? parseDownloadContentRange(crStr) : null;
              if (crBounds === null || crBounds.start !== 0) {
                sawRemoteError = true;
                cancelReqOnly();
                return len;
              }
              if (crBounds.totalBytes > 0) {
                totalBytes = crBounds.totalBytes;
              }
              headersVerified = true;
              MediaDownloadEngine.consecutiveSessionFails = 0;
            } else if (statusCode === 200) {
              mode200Stream = true;
              const clNum: number = Number(mergedHeaders['content-length'] ?? '0');
              expected200Len = Number.isFinite(clNum) && clNum > 0 ? Math.floor(clNum) : 0;
              if (expected200Len > 0) {
                totalBytes = expected200Len;
              }
              headersVerified = true;
              MediaDownloadEngine.consecutiveSessionFails = 0;
            } else {
              sawRemoteError = true;
              cancelReqOnly();
              return len;
            }
          }

          if (mode200Stream) {
            const copy200: Uint8Array = new Uint8Array(incomingData.slice(0));
            writer.enqueue(streamWriteOffset, [copy200]);
            streamWriteOffset += copy200.byteLength;
            received = streamWriteOffset;
            emitProgress(received, totalBytes, false);
            return len;
          }

          const remainProbe: number = probeLen - received;
          if (remainProbe <= 0) {
            return len;
          }
          const take: number = Math.min(len, remainProbe);
          const copy: Uint8Array = new Uint8Array(incomingData.slice(0, take));
          probeBuffers.push(copy);
          received += take;
          emitProgress(received, totalBytes, false);
          return len;
        }
      };

      req.configuration = {
        transfer: {
          autoRedirect: true,
          maxAutoRedirects: 6,
          timeout: {
            connectMs: 4500,
            transferMs: 25000,
            inactivityMs: 9000
          }
        },
        tracing: {
          httpEventsHandler: events
        }
      };

      try {
        await sess.fetch(req);
      } catch (e) {
        if (!reqAborted && !isCancelledNow()) {
          sawRemoteError = true;
          lastErr = opts.formatError(e as Object);
        }
      } finally {
        clearInterval(watchdogId);
        activeCancels.delete(cancelReqOnly);
        MediaDownloadEngine.releaseSession(holder);
      }

      if (isCancelledNow()) {
        return {
          kind: 'cancelled',
          writtenBytes: received,
          totalBytes: totalBytes,
          statusCode: -2,
          errorMsg: '已取消下载',
          usedUrl: targetUrl,
          rangeUnsupportedUrl: rangeUnsupportedUrl
        };
      }

      lastStatus = statusCode;
      const elapsedMs: number = Math.max(1, Date.now() - attemptStartMs);

      if (mode200Stream) {
        if (!writer.hasError() && received > 0 && (expected200Len <= 0 || received >= expected200Len)) {
          MediaDownloadEngine.applySpeedVerdict(targetUrl, received, elapsedMs, isCell, 1, primaryPool);
          return {
            kind: 'done',
            writtenBytes: received,
            totalBytes: received,
            statusCode: 200,
            errorMsg: '',
            usedUrl: targetUrl,
            rangeUnsupportedUrl: rangeUnsupportedUrl
          };
        }
        // 200 流中断：重置文件截断为 0 再换下一候选
        await writer.resetAfterTruncate();
        try {
          fileIo.truncateSync(opts.fd, 0);
        } catch (_te) {
        }
        if (rangeUnsupportedUrl === '') {
          rangeUnsupportedUrl = targetUrl;
        }
        lastErr = '响应流不完整';
        if (MediaDownloadEngine.hostTracker.recordFailure(targetUrl, received <= 0)) {
          NetUtil.reportHostFailure(targetUrl);
        }
        continue;
      }

      if (statusCode === 206 && headersVerified && received > 0 && !abortedBySlow && !sawRemoteError) {
        writer.enqueue(0, probeBuffers);
        MediaDownloadEngine.applySpeedVerdict(targetUrl, received, elapsedMs, isCell, 1, primaryPool);
        emitProgress(received, totalBytes, true);
        if ((totalBytes > 0 && received >= totalBytes) || (totalBytes <= 0 && received < probeLen)) {
          return {
            kind: 'done',
            writtenBytes: received,
            totalBytes: totalBytes > 0 ? totalBytes : received,
            statusCode: 206,
            errorMsg: '',
            usedUrl: targetUrl,
            rangeUnsupportedUrl: rangeUnsupportedUrl
          };
        }
        return {
          kind: totalBytes > received ? 'continue_parallel' : 'continue_serial',
          writtenBytes: received,
          totalBytes: totalBytes,
          statusCode: 206,
          errorMsg: '',
          usedUrl: targetUrl,
          rangeUnsupportedUrl: rangeUnsupportedUrl
        };
      }

      if (abortedBySlow) {
        MediaDownloadEngine.hostTracker.recordSlowAbort(targetUrl, received, elapsedMs);
        NetUtil.reportHostSlow(targetUrl);
        DiagLog.record('CACHE', 'dl_probe_slow_abort host=' + NetUtil.extractHost(targetUrl) +
          ' bytes=' + String(received) + ' ms=' + String(elapsedMs));
        lastErr = '节点过慢切换';
        continue;
      }

      if (statusCode === 416 && rangeUnsupportedUrl === '') {
        rangeUnsupportedUrl = targetUrl;
      }
      if (statusCode > 0) {
        lastErr = 'HTTP ' + String(statusCode);
      }
      if (MediaDownloadEngine.hostTracker.recordFailure(targetUrl, true)) {
        NetUtil.reportHostFailure(targetUrl);
      }
      MediaDownloadEngine.recordSessionFailure();
      DiagLog.record('CACHE', 'dl_probe_fail http=' + String(statusCode) +
        ' host=' + NetUtil.extractHost(targetUrl) + ' err=' + lastErr.slice(0, 80));
    }

    return {
      kind: 'failed',
      writtenBytes: 0,
      totalBytes: expectedTotal,
      statusCode: lastStatus,
      errorMsg: lastStatus > 0 ? ('HTTP ' + String(lastStatus)) : (lastErr !== '' ? lastErr : '网络异常'),
      usedUrl: lastUrl,
      rangeUnsupportedUrl: rangeUnsupportedUrl
    };
  }

  private static async runParallelRangeTail(
    primaryPool: string[],
    fallbackPool: string[],
    tailStart: number,
    totalBytes: number,
    plan: MediaDownloadPlan,
    isCell: boolean,
    allowOutOfOrder: boolean,
    writer: OrderedFdWriter,
    opts: MediaDownloadOptions,
    activeCancels: Set<() => void>,
    isCancelledNow: () => boolean,
    triggerCancelAll: () => void,
    emitProgress: (written: number, total: number, force: boolean) => void,
    dlStartMs: number
  ): Promise<StreamDownloadResult> {
    const tailEnd: number = totalBytes - 1;
    const tailLen: number = tailEnd - tailStart + 1;
    const jobs: Map<number, DownloadChunkJob> = new Map<number, DownloadChunkJob>();

    let nextOffset: number = tailStart;
    let nextScheduleIdx: number = 0;
    let nextCommitIdx: number = 0;
    let activeWorkers: number = 0;
    let activeHedges: number = 0;
    let bufferedRamBytes: number = 0;
    let completedTailBytes: number = 0;
    let liveReceivedBytes: number = tailStart;
    let curChunkBytes: number = plan.chunkBytes;
    let midChunkThrottled: boolean = false;
    let fatalFailed: boolean = false;
    let lastStatus: number = 206;
    let lastErr: string = '';
    let lastUsedUrl: string = primaryPool[0];
    let wakeupResolve: (() => void) | null = null;
    let tailWakeTimer: number = -1;

    const clearTailWakeTimer = (): void => {
      if (tailWakeTimer >= 0) {
        clearTimeout(tailWakeTimer);
        tailWakeTimer = -1;
      }
    };

    const wakeScheduler = (): void => {
      clearTailWakeTimer();
      if (wakeupResolve !== null) {
        const fn: () => void = wakeupResolve;
        wakeupResolve = null;
        fn();
      }
    };

    const releaseJobBuffer = (job: DownloadChunkJob): Uint8Array => {
      const buf: Uint8Array = job.stagingBuf;
      if (buf.byteLength > 0) {
        job.stagingBuf = EMPTY_U8;
        bufferedRamBytes = Math.max(0, bufferedRamBytes - job.totalLen);
      }
      return buf;
    };

    const commitOrDrain = (completedJob?: DownloadChunkJob): void => {
      if (fatalFailed || isCancelledNow() || writer.hasError()) {
        return;
      }
      if (allowOutOfOrder) {
        if (completedJob !== undefined && completedJob.done && !completedJob.committed) {
          completedJob.committed = true;
          const buf: Uint8Array = releaseJobBuffer(completedJob);
          writer.enqueue(completedJob.start, [buf]);
          jobs.delete(completedJob.idx);
          completedTailBytes += completedJob.totalLen;
        }
        return;
      }
      while (!fatalFailed && !isCancelledNow() && !writer.hasError()) {
        const head: DownloadChunkJob | undefined = jobs.get(nextCommitIdx);
        if (head === undefined || !head.done) {
          break;
        }
        if (!head.committed) {
          head.committed = true;
          const buf: Uint8Array = releaseJobBuffer(head);
          writer.enqueue(head.start, [buf]);
          completedTailBytes += head.totalLen;
        }
        jobs.delete(nextCommitIdx);
        nextCommitIdx += 1;
      }
    };

    const waitShortAbortable = (ms: number): Promise<void> => {
      if (ms <= 0 || fatalFailed || isCancelledNow() || writer.hasError()) {
        return Promise.resolve();
      }
      return new Promise<void>((resolve: () => void) => {
        setTimeout(() => {
          resolve();
        }, ms);
      });
    };

    const runTailHedgeWorker = async (job: DownloadChunkJob, hedgeUrl: string): Promise<void> => {
      if (job.done || job.failed || fatalFailed || isCancelledNow() || writer.hasError()) {
        return;
      }
      const hedgeStart: number = job.start + job.receivedBytes;
      const hedgeLen: number = job.end - hedgeStart + 1;
      if (hedgeLen <= 0) {
        return;
      }
      const rangeVal: string = 'bytes=' + String(hedgeStart) + '-' + String(job.end);
      const hedgeBuf: Uint8Array = new Uint8Array(hedgeLen);
      const holder: RefCountedDownloadSession = MediaDownloadEngine.acquireSession();
      const sess: rcp.Session = holder.session;
      const attemptStartMs: number = Date.now();
      let reqAborted: boolean = false;
      let upstreamStatus: number = 0;
      let inRedirect: boolean = false;
      let rangeVerified: boolean = false;
      let hedgeReceived: number = 0;
      let mergedHeaders: Record<string, string> = {};
      let cachedCr: string = '';

      const req: rcp.Request = new rcp.Request(
        hedgeUrl,
        'GET',
        buildMediaHeaders(opts.userAgent, opts.referer, rangeVal)
      );
      const cancelHedgeReq = (): void => {
        if (reqAborted) {
          return;
        }
        reqAborted = true;
        try {
          sess.cancel(req);
        } catch (_ce) {
        }
      };
      job.cancelHedge = cancelHedgeReq;
      activeCancels.add(cancelHedgeReq);
      activeHedges += 1;

      const events: rcp.HttpEventsHandler = {
        onStatusCodeReceive: (code: number) => {
          upstreamStatus = code;
          if (code >= 300 && code < 400) {
            inRedirect = true;
            mergedHeaders = {};
            cachedCr = '';
            return;
          }
          if (code === 206) {
            inRedirect = false;
            return;
          }
          cancelHedgeReq();
        },
        onHeaderReceive: (rawHdr: rcp.ResponseHeaders) => {
          if (reqAborted || job.done || fatalFailed || isCancelledNow() || rangeVerified) {
            return;
          }
          if (upstreamStatus >= 400 || (upstreamStatus >= 200 && upstreamStatus < 300 && upstreamStatus !== 206)) {
            cancelHedgeReq();
            return;
          }
          const hm: Record<string, string> = normalizeResponseHeaders(rawHdr);
          const hasLoc: boolean = (hm['location'] ?? '') !== '';
          const hasCr: boolean = (hm['content-range'] ?? '') !== '';
          if (hasCr) {
            inRedirect = false;
            cachedCr = hm['content-range'];
          }
          if ((inRedirect && !hasCr) || (hasLoc && !hasCr)) {
            mergedHeaders = {};
            return;
          }
          mergeResponseHeaders(mergedHeaders, hm);
        },
        onDataReceive: (incomingData: ArrayBuffer): number => {
          const len: number = incomingData.byteLength;
          if (len === 0 || reqAborted || job.done || fatalFailed || isCancelledNow() || upstreamStatus >= 400 || writer.hasError()) {
            if (job.done && !reqAborted) {
              cancelHedgeReq();
            }
            return len;
          }
          if (!rangeVerified) {
            if (isRejectedDownloadErrorHeaders(mergedHeaders, rangeVal)) {
              cancelHedgeReq();
              return len;
            }
            const crStr: string = (mergedHeaders['content-range'] ?? '') !== ''
              ? mergedHeaders['content-range']
              : cachedCr;
            const crBounds: ParsedDownloadRange | null = crStr !== '' ? parseDownloadContentRange(crStr) : null;
            if (crBounds === null || crBounds.start !== hedgeStart ||
              (crBounds.totalBytes > 0 && crBounds.totalBytes !== totalBytes)) {
              cancelHedgeReq();
              return len;
            }
            rangeVerified = true;
          }
          const remain: number = hedgeLen - hedgeReceived;
          if (remain <= 0) {
            return len;
          }
          const take: number = Math.min(len, remain);
          hedgeBuf.set(new Uint8Array(incomingData, 0, take), hedgeReceived);
          hedgeReceived += take;
          return len;
        }
      };

      req.configuration = {
        transfer: {
          autoRedirect: true,
          maxAutoRedirects: 6,
          timeout: {
            connectMs: 4000,
            transferMs: 12000,
            inactivityMs: 5000
          }
        },
        tracing: {
          httpEventsHandler: events
        }
      };

      try {
        await sess.fetch(req);
      } catch (_e) {
      } finally {
        activeCancels.delete(cancelHedgeReq);
        if (job.cancelHedge === cancelHedgeReq) {
          job.cancelHedge = null;
        }
        MediaDownloadEngine.releaseSession(holder);
        activeHedges = Math.max(0, activeHedges - 1);
      }

      const elapsedMs: number = Math.max(1, Date.now() - attemptStartMs);
      if (!job.done && !job.failed && !fatalFailed && !isCancelledNow() && !writer.hasError() &&
        upstreamStatus === 206 && rangeVerified && hedgeReceived >= hedgeLen && job.stagingBuf.byteLength >= job.totalLen) {
        const prevReceived: number = job.receivedBytes;
        const relOff: number = hedgeStart - job.start;
        job.stagingBuf.set(hedgeBuf, relOff);
        job.receivedBytes = job.totalLen;
        job.done = true;
        lastUsedUrl = hedgeUrl;
        const delta: number = Math.max(0, job.totalLen - prevReceived);
        liveReceivedBytes += delta;
        emitProgress(liveReceivedBytes, totalBytes, false);
        const slowUrl: string = job.activeUrl;
        const slowElapsed: number = Math.max(1, Date.now() - job.activeAttemptStartMs);
        if (job.cancelCurrent !== null) {
          try {
            job.cancelCurrent();
          } catch (_ce) {
          }
        }
        MediaDownloadEngine.applySpeedVerdict(hedgeUrl, hedgeReceived, elapsedMs, isCell, Math.max(1, activeWorkers), primaryPool);
        if (slowUrl !== '' && NetUtil.extractHost(slowUrl) !== NetUtil.extractHost(hedgeUrl)) {
          MediaDownloadEngine.hostTracker.recordSlowAbort(slowUrl, prevReceived, slowElapsed);
        }
        DiagLog.record('CACHE', 'dl_tail_hedge_win idx=' + String(job.idx) +
          ' winner=' + NetUtil.extractHost(hedgeUrl) + ' loser=' + NetUtil.extractHost(slowUrl) +
          ' ms=' + String(elapsedMs));
        commitOrDrain(job);
      }
      wakeScheduler();
    };

    const tryLaunchTailHedge = (): boolean => {
      if (nextOffset < totalBytes || (activeWorkers + activeHedges) >= plan.workers || jobs.size === 0) {
        return false;
      }
      const nowMs: number = Date.now();
      let candidateJob: DownloadChunkJob | null = null;
      let longestElapsed: number = 0;
      jobs.forEach((j: DownloadChunkJob) => {
        if (j.done || j.failed || j.hedged || j.activeAttemptStartMs <= 0) {
          return;
        }
        const el: number = nowMs - j.activeAttemptStartMs;
        if (el > longestElapsed) {
          longestElapsed = el;
          candidateJob = j;
        }
      });
      if (candidateJob === null) {
        return false;
      }
      const slowJob: DownloadChunkJob = candidateJob;
      const orderedAlt: string[] = MediaDownloadEngine.hostTracker.selectOrderedCandidates(
        primaryPool,
        [],
        nextScheduleIdx + 1,
        plan.multiCdn,
        (u: string) => NetUtil.isHostBlacklisted(u),
        (u: string) => NetUtil.isHostSlow(u),
        nowMs
      );
      let altUrl: string = '';
      for (let i = 0; i < orderedAlt.length; i++) {
        const u: string = orderedAlt[i];
        const h: string = NetUtil.extractHost(u);
        if (h !== '' && h !== slowJob.activeHost && !NetUtil.isHostBlacklisted(u) &&
          !MediaDownloadEngine.hostTracker.isCooled(u, nowMs)) {
          altUrl = u;
          break;
        }
      }
      const refFast: number = MediaDownloadEngine.hostTracker.getBestKbps(primaryPool, nowMs, slowJob.activeHost);
      if (altUrl === '' || !shouldHedgeTailChunk({
        elapsedMs: longestElapsed,
        receivedBytes: slowJob.receivedBytes,
        totalLen: slowJob.totalLen,
        alreadyHedged: slowJob.hedged,
        hasFasterAlternative: altUrl !== '',
        referenceFastKbps: refFast
      })) {
        return false;
      }
      slowJob.hedged = true;
      void runTailHedgeWorker(slowJob, altUrl);
      return true;
    };

    const runChunkWorker = async (job: DownloadChunkJob): Promise<void> => {
      let zeroRounds: number = 0;
      try {
        while (!job.done && job.receivedBytes < job.totalLen && !fatalFailed && !isCancelledNow() && !writer.hasError()) {
          const roundTried: Set<string> = new Set<string>();
          let progressedRound: boolean = false;
          const maxTriesThisRound: number = Math.max(primaryPool.length + fallbackPool.length, 2);

          for (let ui = 0; ui < maxTriesThisRound; ui++) {
            if (job.done || job.receivedBytes >= job.totalLen || fatalFailed || isCancelledNow() || writer.hasError()) {
              break;
            }
            const nowPick: number = Date.now();
            const dynamicCandidates: string[] = MediaDownloadEngine.hostTracker.selectOrderedCandidates(
              primaryPool,
              fallbackPool,
              job.idx + zeroRounds + ui,
              plan.multiCdn,
              (u: string) => NetUtil.isHostBlacklisted(u),
              (u: string) => NetUtil.isHostSlow(u),
              nowPick
            );
            let targetUrl: string = '';
            for (let ci = 0; ci < dynamicCandidates.length; ci++) {
              if (!roundTried.has(dynamicCandidates[ci])) {
                targetUrl = dynamicCandidates[ci];
                break;
              }
            }
            if (targetUrl === '') {
              break;
            }
            roundTried.add(targetUrl);
            lastUsedUrl = targetUrl;
            const expectedStart: number = job.start + job.receivedBytes;
            const rangeVal: string = 'bytes=' + String(expectedStart) + '-' + String(job.end);
            const holder: RefCountedDownloadSession = MediaDownloadEngine.acquireSession();
            const sess: rcp.Session = holder.session;
            const attemptStartMs: number = Date.now();
            job.activeUrl = targetUrl;
            job.activeHost = NetUtil.extractHost(targetUrl);
            job.activeAttemptStartMs = attemptStartMs;
            let reqAborted: boolean = false;
            let abortedBySlow: boolean = false;
            let upstreamStatus: number = 0;
            let inRedirect: boolean = false;
            let rangeVerified: boolean = false;
            let attemptReceived: number = 0;
            let firstPhaseBytes: number = 0;
            let firstPhaseMs: number = 0;
            let sawRemoteError: boolean = false;
            let mergedHeaders: Record<string, string> = {};
            let cachedCr: string = '';

            const req: rcp.Request = new rcp.Request(
              targetUrl,
              'GET',
              buildMediaHeaders(opts.userAgent, opts.referer, rangeVal)
            );
            const cancelReqOnly = (): void => {
              if (reqAborted) {
                return;
              }
              reqAborted = true;
              try {
                sess.cancel(req);
              } catch (_ce) {
              }
            };
            job.cancelCurrent = cancelReqOnly;
            activeCancels.add(cancelReqOnly);

            const watchdogId: number = setInterval(() => {
              if (reqAborted || job.done || fatalFailed || isCancelledNow() || writer.hasError()) {
                cancelReqOnly();
                return;
              }
              const nowWd: number = Date.now();
              const altHealthy: number = Math.max(
                MediaDownloadEngine.hostTracker.countFasterAlternatives(
                  primaryPool,
                  targetUrl,
                  (u: string) => NetUtil.isHostBlacklisted(u),
                  (u: string) => NetUtil.isHostSlow(u),
                  nowWd
                ),
                countHealthyDownloadAlternatives(
                  primaryPool,
                  targetUrl,
                  (u: string) => NetUtil.isHostBlacklisted(u),
                  (u: string) => NetUtil.isHostSlow(u)
                )
              );
              const refFast: number = MediaDownloadEngine.hostTracker.getBestKbps(
                primaryPool,
                nowWd,
                job.activeHost
              );
              const isTailPhase: boolean = nextOffset >= totalBytes;
              const isHol: boolean = allowOutOfOrder
                ? isTailPhase
                : (job.idx === nextCommitIdx && (jobs.size >= plan.workers || isTailPhase));
              if (shouldAbortSlowDownloadAttempt({
                elapsedMs: nowWd - attemptStartMs,
                receivedBytes: attemptReceived,
                isCellular: isCell,
                alternativeHealthyCount: altHealthy,
                isHeadOfLine: isHol,
                referenceFastKbps: refFast
              })) {
                abortedBySlow = true;
                cancelReqOnly();
              }
            }, WATCHDOG_INTERVAL_MS);

            const events: rcp.HttpEventsHandler = {
              onStatusCodeReceive: (code: number) => {
                upstreamStatus = code;
                if (code >= 300 && code < 400) {
                  inRedirect = true;
                  mergedHeaders = {};
                  cachedCr = '';
                  return;
                }
                if (code === 206) {
                  inRedirect = false;
                  return;
                }
                sawRemoteError = true;
                cancelReqOnly();
              },
              onHeaderReceive: (rawHdr: rcp.ResponseHeaders) => {
                if (reqAborted || job.done || fatalFailed || isCancelledNow() || writer.hasError() || rangeVerified) {
                  return;
                }
                if (upstreamStatus >= 400 || (upstreamStatus >= 200 && upstreamStatus < 300 && upstreamStatus !== 206)) {
                  sawRemoteError = true;
                  cancelReqOnly();
                  return;
                }
                const hm: Record<string, string> = normalizeResponseHeaders(rawHdr);
                const hasLoc: boolean = (hm['location'] ?? '') !== '';
                const hasCr: boolean = (hm['content-range'] ?? '') !== '';
                if (hasCr) {
                  inRedirect = false;
                  cachedCr = hm['content-range'];
                }
                if ((inRedirect && !hasCr) || (hasLoc && !hasCr)) {
                  mergedHeaders = {};
                  return;
                }
                mergeResponseHeaders(mergedHeaders, hm);
              },
              onDataReceive: (incomingData: ArrayBuffer): number => {
                const len: number = incomingData.byteLength;
                if (len === 0 || reqAborted || job.done || fatalFailed || isCancelledNow() || upstreamStatus >= 400 || writer.hasError()) {
                  return len;
                }
                if (!rangeVerified) {
                  if (isRejectedDownloadErrorHeaders(mergedHeaders, rangeVal)) {
                    sawRemoteError = true;
                    cancelReqOnly();
                    return len;
                  }
                  const crStr: string = (mergedHeaders['content-range'] ?? '') !== ''
                    ? mergedHeaders['content-range']
                    : cachedCr;
                  const crBounds: ParsedDownloadRange | null = crStr !== '' ? parseDownloadContentRange(crStr) : null;
                  if (crBounds === null || crBounds.start !== expectedStart ||
                    (crBounds.totalBytes > 0 && crBounds.totalBytes !== totalBytes)) {
                    sawRemoteError = true;
                    cancelReqOnly();
                    return len;
                  }
                  rangeVerified = true;
                  MediaDownloadEngine.consecutiveSessionFails = 0;
                }
                const remainInJob: number = job.totalLen - job.receivedBytes;
                if (remainInJob <= 0 || job.stagingBuf.byteLength < job.totalLen) {
                  return len;
                }
                const take: number = Math.min(len, remainInJob);
                job.stagingBuf.set(new Uint8Array(incomingData, 0, take), job.receivedBytes);
                job.receivedBytes += take;
                attemptReceived += take;
                liveReceivedBytes += take;
                if (firstPhaseBytes === 0 && attemptReceived >= 384 * 1024) {
                  firstPhaseBytes = attemptReceived;
                  firstPhaseMs = Math.max(1, Date.now() - attemptStartMs);
                }
                emitProgress(liveReceivedBytes, totalBytes, false);
                return len;
              }
            };

            req.configuration = {
              transfer: {
                autoRedirect: true,
                maxAutoRedirects: 6,
                timeout: {
                  connectMs: 4500,
                  transferMs: 25000,
                  inactivityMs: 9000
                }
              },
              tracing: {
                httpEventsHandler: events
              }
            };

            try {
              await sess.fetch(req);
            } catch (e) {
              if (!reqAborted && !job.done && !fatalFailed && !isCancelledNow()) {
                sawRemoteError = true;
                lastErr = opts.formatError(e as Object);
              }
            } finally {
              clearInterval(watchdogId);
              activeCancels.delete(cancelReqOnly);
              if (job.cancelCurrent === cancelReqOnly) {
                job.cancelCurrent = null;
              }
              MediaDownloadEngine.releaseSession(holder);
            }

            if (job.done) {
              return;
            }
            if (fatalFailed || isCancelledNow() || writer.hasError()) {
              return;
            }
            const elapsedMs: number = Math.max(1, Date.now() - attemptStartMs);
            if (upstreamStatus > 0 && upstreamStatus !== 206) {
              lastStatus = upstreamStatus;
              lastErr = 'HTTP ' + String(upstreamStatus);
            }

            if (job.receivedBytes >= job.totalLen) {
              progressedRound = true;
              job.done = true;
              if (job.cancelHedge !== null) {
                try {
                  job.cancelHedge();
                } catch (_he) {
                }
              }
              if (firstPhaseBytes > 0 && attemptReceived > firstPhaseBytes) {
                const secondBytes: number = attemptReceived - firstPhaseBytes;
                const secondMs: number = Math.max(1, elapsedMs - firstPhaseMs);
                if (detectMidChunkThrottle(firstPhaseBytes, firstPhaseMs, secondBytes, secondMs)) {
                  midChunkThrottled = true;
                  curChunkBytes = plan.chunkBytes;
                  DiagLog.record('CACHE', 'dl_mid_throttle_downshift host=' + job.activeHost +
                    ' slice=' + String(Math.round(curChunkBytes / 1024)) + 'KB');
                }
              }
              MediaDownloadEngine.applySpeedVerdict(
                targetUrl,
                attemptReceived,
                elapsedMs,
                isCell,
                Math.max(1, activeWorkers),
                primaryPool
              );
              commitOrDrain(job);
              return;
            }

            if (abortedBySlow) {
              MediaDownloadEngine.hostTracker.recordSlowAbort(targetUrl, attemptReceived, elapsedMs);
              const bestPeer: number = MediaDownloadEngine.hostTracker.getBestKbps(primaryPool, Date.now(), job.activeHost);
              if (bestPeer >= 800 || attemptReceived <= 0) {
                NetUtil.reportHostSlow(targetUrl);
              }
              DiagLog.record('CACHE', 'dl_chunk_slow_abort idx=' + String(job.idx) +
                ' host=' + job.activeHost + ' bytes=' + String(attemptReceived) + ' ms=' + String(elapsedMs));
              if (attemptReceived > 0) {
                progressedRound = true;
                zeroRounds = 0;
              }
              continue;
            }

            if (attemptReceived > 0) {
              progressedRound = true;
              zeroRounds = 0;
              if (MediaDownloadEngine.hostTracker.recordFailure(targetUrl, false)) {
                NetUtil.reportHostFailure(targetUrl);
              }
              break;
            }

            if (sawRemoteError || upstreamStatus >= 400) {
              if (MediaDownloadEngine.hostTracker.recordFailure(targetUrl, true)) {
                NetUtil.reportHostFailure(targetUrl);
              }
              MediaDownloadEngine.recordSessionFailure();
            }
          }

          if (!progressedRound && !job.done && !fatalFailed && !isCancelledNow() && !writer.hasError()) {
            zeroRounds += 1;
            DiagLog.record('CACHE', 'dl_chunk_zero idx=' + String(job.idx) + ' round=' + String(zeroRounds));
            if (zeroRounds >= MAX_ZERO_ROUNDS_PER_CHUNK) {
              job.failed = true;
              fatalFailed = true;
              triggerCancelAll();
              return;
            }
            MediaDownloadEngine.recycleSession();
            await waitShortAbortable(Math.min(1200, 260 * zeroRounds));
          }
        }
        if (job.receivedBytes >= job.totalLen && !job.committed) {
          job.done = true;
          commitOrDrain(job);
        }
      } finally {
        activeWorkers = Math.max(0, activeWorkers - 1);
        job.cancelCurrent = null;
        if (job.done && job.cancelHedge !== null) {
          try {
            job.cancelHedge();
          } catch (_he2) {
          }
        }
        commitOrDrain(job.done ? job : undefined);
        wakeScheduler();
      }
    };

    DiagLog.record(
      'CACHE',
      'dl_parallel workers=' + String(plan.workers) + ' initSlice=' + String(Math.round(plan.chunkBytes / 1024)) +
        'KB directWrite=' + (allowOutOfOrder ? '1' : '0') + ' primary=' + String(primaryPool.length) +
        ' fallback=' + String(fallbackPool.length)
    );

    try {
      while (completedTailBytes < tailLen && !fatalFailed && !isCancelledNow() && !writer.hasError()) {
        commitOrDrain();
        if (completedTailBytes >= tailLen || fatalFailed || isCancelledNow() || writer.hasError()) {
          break;
        }
        if (writer.queuedBytes() >= MAX_DISK_QUEUE_BACKPRESSURE_BYTES) {
          await writer.waitBelow(MAX_DISK_QUEUE_BACKPRESSURE_BYTES / 2);
          if (fatalFailed || isCancelledNow() || writer.hasError()) {
            break;
          }
        }
        let launched: boolean = false;
        while (
          nextOffset < totalBytes &&
          activeWorkers < plan.workers &&
          !fatalFailed && !isCancelledNow() && !writer.hasError()
        ) {
          const remainTail: number = totalBytes - nextOffset;
          const bestNow: number = MediaDownloadEngine.hostTracker.getBestKbps(primaryPool);
          const nextSlice: number = resolveAdaptiveChunkBytes({
            baseChunkBytes: plan.chunkBytes,
            currentChunkBytes: curChunkBytes,
            isCellular: isCell,
            remainingBytes: remainTail,
            workers: plan.workers,
            bestHostKbps: bestNow,
            midChunkThrottled: midChunkThrottled
          });
          curChunkBytes = Math.max(plan.chunkBytes, nextSlice);
          const cStart: number = nextOffset;
          const cEnd: number = Math.min(tailEnd, cStart + nextSlice - 1);
          const sliceLen: number = cEnd - cStart + 1;
          const ramCap: number = allowOutOfOrder
            ? Math.max(MEDIA_DL_MAX_WINDOW_RAM_BYTES, plan.workers * sliceLen)
            : MEDIA_DL_MAX_WINDOW_RAM_BYTES;
          if (activeWorkers > 0 && (bufferedRamBytes + sliceLen) > ramCap) {
            break;
          }
          const idx: number = nextScheduleIdx;
          nextScheduleIdx += 1;
          nextOffset = cEnd + 1;
          const job: DownloadChunkJob = {
            idx: idx,
            start: cStart,
            end: cEnd,
            totalLen: sliceLen,
            receivedBytes: 0,
            stagingBuf: new Uint8Array(sliceLen),
            done: false,
            committed: false,
            failed: false,
            hedged: false,
            activeUrl: '',
            activeHost: '',
            activeAttemptStartMs: 0,
            cancelCurrent: null,
            cancelHedge: null
          };
          bufferedRamBytes += sliceLen;
          jobs.set(idx, job);
          activeWorkers += 1;
          launched = true;
          void runChunkWorker(job);
        }
        if (launched) {
          continue;
        }
        if (tryLaunchTailHedge()) {
          continue;
        }
        if (activeWorkers === 0 && activeHedges === 0) {
          break;
        }
        await new Promise<void>((resolve: () => void) => {
          wakeupResolve = resolve;
          if (nextOffset >= totalBytes && jobs.size > 0) {
            clearTailWakeTimer();
            tailWakeTimer = setTimeout(() => {
              tailWakeTimer = -1;
              wakeScheduler();
            }, 600);
          }
        });
      }
    } finally {
      clearTailWakeTimer();
      if (fatalFailed || isCancelledNow() || writer.hasError()) {
        triggerCancelAll();
      }
      jobs.forEach((job: DownloadChunkJob) => {
        job.stagingBuf = EMPTY_U8;
      });
      jobs.clear();
    }

    if (isCancelledNow()) {
      DiagLog.record('CACHE', 'dl_cancelled stage=parallel bytes=' + String(liveReceivedBytes));
      return {
        ok: false,
        bytesWritten: writer.totalWrittenBytes,
        totalBytes: totalBytes,
        statusCode: -2,
        errorMsg: '已取消下载',
        usedUrl: lastUsedUrl
      };
    }

    if (writer.hasError()) {
      return {
        ok: false,
        bytesWritten: writer.totalWrittenBytes,
        totalBytes: totalBytes,
        statusCode: 0,
        errorMsg: writer.errorMessage() !== '' ? writer.errorMessage() : '写入文件失败',
        usedUrl: lastUsedUrl
      };
    }

    if (!fatalFailed && completedTailBytes >= tailLen) {
      const elapsedMs: number = Math.max(1, Date.now() - dlStartMs);
      const kbps: number = Math.round((totalBytes / 1024) / (elapsedMs / 1000));
      DiagLog.record(
        'CACHE',
        'dl_parallel_done bytes=' + String(totalBytes) + ' ms=' + String(elapsedMs) +
          ' kbps=' + String(kbps) + ' workers=' + String(plan.workers) +
          ' finalSlice=' + String(Math.round(curChunkBytes / 1024)) + 'KB' +
          ' host=' + NetUtil.extractHost(lastUsedUrl)
      );
      return {
        ok: true,
        bytesWritten: totalBytes,
        totalBytes: totalBytes,
        statusCode: 206,
        errorMsg: '',
        usedUrl: lastUsedUrl
      };
    }

    return {
      ok: false,
      bytesWritten: writer.totalWrittenBytes,
      totalBytes: totalBytes,
      statusCode: lastStatus === 206 ? 0 : lastStatus,
      errorMsg: lastErr !== '' ? lastErr : '分片下载失败',
      usedUrl: lastUsedUrl
    };
  }

  private static async runSerialRangeTail(
    primaryPool: string[],
    fallbackPool: string[],
    tailStart: number,
    initialTotalBytes: number,
    chunkBytes: number,
    multiCdn: boolean,
    isCell: boolean,
    writer: OrderedFdWriter,
    opts: MediaDownloadOptions,
    activeCancels: Set<() => void>,
    isCancelledNow: () => boolean,
    emitProgress: (written: number, total: number, force: boolean) => void,
    dlStartMs: number
  ): Promise<StreamDownloadResult> {
    let offset: number = tailStart;
    let totalBytes: number = initialTotalBytes;
    let chunkSeq: number = 1;
    let consecutiveFailAtOffset: number = 0;
    const maxFails: number = Math.max((primaryPool.length + fallbackPool.length) * 2, 4);
    let lastStatus: number = 206;
    let lastErr: string = '';
    let lastUrl: string = primaryPool[0];

    while (!isCancelledNow() && !writer.hasError()) {
      if (totalBytes > 0 && offset >= totalBytes) {
        const dtMs: number = Math.max(1, Date.now() - dlStartMs);
        const kbps: number = Math.round((offset / 1024) / (dtMs / 1000));
        DiagLog.record('CACHE', 'dl_serial_done bytes=' + String(offset) + ' ms=' + String(dtMs) + ' kbps=' + String(kbps));
        return {
          ok: true,
          bytesWritten: offset,
          totalBytes: totalBytes,
          statusCode: 206,
          errorMsg: '',
          usedUrl: lastUrl
        };
      }

      const ordered: string[] = MediaDownloadEngine.hostTracker.selectOrderedCandidates(
        primaryPool,
        fallbackPool,
        chunkSeq + consecutiveFailAtOffset,
        multiCdn,
        (u: string) => NetUtil.isHostBlacklisted(u),
        (u: string) => NetUtil.isHostSlow(u)
      );
      const targetUrl: string = ordered[0];
      lastUrl = targetUrl;
      const reqEnd: number = totalBytes > 0 ? Math.min(totalBytes - 1, offset + chunkBytes - 1) : (offset + chunkBytes - 1);
      const maxWant: number = reqEnd - offset + 1;
      const rangeVal: string = 'bytes=' + String(offset) + '-' + String(reqEnd);
      const holder: RefCountedDownloadSession = MediaDownloadEngine.acquireSession();
      const sess: rcp.Session = holder.session;
      const attemptStartMs: number = Date.now();
      let reqAborted: boolean = false;
      let abortedBySlow: boolean = false;
      let upstreamStatus: number = 0;
      let inRedirect: boolean = false;
      let rangeVerified: boolean = false;
      let received: number = 0;
      let sawRemoteError: boolean = false;
      let mergedHeaders: Record<string, string> = {};
      let cachedCr: string = '';
      const bufs: Uint8Array[] = [];

      const req: rcp.Request = new rcp.Request(
        targetUrl,
        'GET',
        buildMediaHeaders(opts.userAgent, opts.referer, rangeVal)
      );
      const cancelReqOnly = (): void => {
        if (reqAborted) {
          return;
        }
        reqAborted = true;
        try {
          sess.cancel(req);
        } catch (_ce) {
        }
      };
      activeCancels.add(cancelReqOnly);

      const watchdogId: number = setInterval(() => {
        if (reqAborted || isCancelledNow() || writer.hasError()) {
          cancelReqOnly();
          return;
        }
        const nowWd: number = Date.now();
        const altHealthy: number = Math.max(
          MediaDownloadEngine.hostTracker.countFasterAlternatives(
            primaryPool,
            targetUrl,
            (u: string) => NetUtil.isHostBlacklisted(u),
            (u: string) => NetUtil.isHostSlow(u),
            nowWd
          ),
          countHealthyDownloadAlternatives(
            primaryPool,
            targetUrl,
            (u: string) => NetUtil.isHostBlacklisted(u),
            (u: string) => NetUtil.isHostSlow(u)
          )
        );
        const refFast: number = MediaDownloadEngine.hostTracker.getBestKbps(
          primaryPool,
          nowWd,
          NetUtil.extractHost(targetUrl)
        );
        if (shouldAbortSlowDownloadAttempt({
          elapsedMs: nowWd - attemptStartMs,
          receivedBytes: received,
          isCellular: isCell,
          alternativeHealthyCount: altHealthy,
          isHeadOfLine: true,
          referenceFastKbps: refFast
        })) {
          abortedBySlow = true;
          cancelReqOnly();
        }
      }, WATCHDOG_INTERVAL_MS);

      const events: rcp.HttpEventsHandler = {
        onStatusCodeReceive: (code: number) => {
          upstreamStatus = code;
          if (code >= 300 && code < 400) {
            inRedirect = true;
            mergedHeaders = {};
            cachedCr = '';
            return;
          }
          if (code === 206) {
            inRedirect = false;
            return;
          }
          sawRemoteError = true;
          cancelReqOnly();
        },
        onHeaderReceive: (rawHdr: rcp.ResponseHeaders) => {
          if (reqAborted || isCancelledNow() || rangeVerified) {
            return;
          }
          const hm: Record<string, string> = normalizeResponseHeaders(rawHdr);
          const hasLoc: boolean = (hm['location'] ?? '') !== '';
          const hasCr: boolean = (hm['content-range'] ?? '') !== '';
          if (hasCr) {
            inRedirect = false;
            cachedCr = hm['content-range'];
          }
          if ((inRedirect && !hasCr) || (hasLoc && !hasCr)) {
            mergedHeaders = {};
            return;
          }
          mergeResponseHeaders(mergedHeaders, hm);
        },
        onDataReceive: (incomingData: ArrayBuffer): number => {
          const len: number = incomingData.byteLength;
          if (len === 0 || reqAborted || isCancelledNow() || upstreamStatus >= 400) {
            return len;
          }
          if (!rangeVerified) {
            if (isRejectedDownloadErrorHeaders(mergedHeaders, rangeVal)) {
              sawRemoteError = true;
              cancelReqOnly();
              return len;
            }
            const crStr: string = (mergedHeaders['content-range'] ?? '') !== ''
              ? mergedHeaders['content-range']
              : cachedCr;
            const crBounds: ParsedDownloadRange | null = crStr !== '' ? parseDownloadContentRange(crStr) : null;
            if (crBounds === null || crBounds.start !== offset) {
              sawRemoteError = true;
              cancelReqOnly();
              return len;
            }
            if (crBounds.totalBytes > 0) {
              totalBytes = crBounds.totalBytes;
            }
            rangeVerified = true;
          }
          const remain: number = maxWant - received;
          if (remain <= 0) {
            return len;
          }
          const take: number = Math.min(len, remain);
          bufs.push(new Uint8Array(incomingData.slice(0, take)));
          received += take;
          emitProgress(offset + received, totalBytes, false);
          return len;
        }
      };

      req.configuration = {
        transfer: {
          autoRedirect: true,
          maxAutoRedirects: 6,
          timeout: {
            connectMs: 4500,
            transferMs: 25000,
            inactivityMs: 9000
          }
        },
        tracing: {
          httpEventsHandler: events
        }
      };

      try {
        await sess.fetch(req);
      } catch (e) {
        if (!reqAborted && !isCancelledNow()) {
          sawRemoteError = true;
          lastErr = opts.formatError(e as Object);
        }
      } finally {
        clearInterval(watchdogId);
        activeCancels.delete(cancelReqOnly);
        MediaDownloadEngine.releaseSession(holder);
      }

      if (isCancelledNow()) {
        return {
          ok: false,
          bytesWritten: writer.flushedBytes,
          totalBytes: totalBytes,
          statusCode: -2,
          errorMsg: '已取消下载',
          usedUrl: targetUrl
        };
      }

      const elapsedMs: number = Math.max(1, Date.now() - attemptStartMs);
      if (upstreamStatus === 206 && rangeVerified && received > 0) {
        writer.enqueue(offset, bufs);
        offset += received;
        chunkSeq += 1;
        consecutiveFailAtOffset = 0;
        if (abortedBySlow) {
          MediaDownloadEngine.hostTracker.recordSlowAbort(targetUrl, received, elapsedMs);
          NetUtil.reportHostSlow(targetUrl);
        } else {
          MediaDownloadEngine.applySpeedVerdict(targetUrl, received, elapsedMs, isCell, 1, primaryPool);
        }
        emitProgress(offset, totalBytes, false);
        if (totalBytes <= 0 && !abortedBySlow && !sawRemoteError && received < chunkBytes) {
          return {
            ok: true,
            bytesWritten: offset,
            totalBytes: offset,
            statusCode: 206,
            errorMsg: '',
            usedUrl: targetUrl
          };
        }
        continue;
      }

      if (upstreamStatus === 416 && totalBytes <= 0 && offset > 0) {
        return {
          ok: true,
          bytesWritten: offset,
          totalBytes: offset,
          statusCode: 206,
          errorMsg: '',
          usedUrl: targetUrl
        };
      }

      if (abortedBySlow) {
        MediaDownloadEngine.hostTracker.recordSlowAbort(targetUrl, received, elapsedMs);
        NetUtil.reportHostSlow(targetUrl);
      } else {
        if (MediaDownloadEngine.hostTracker.recordFailure(targetUrl, received <= 0)) {
          NetUtil.reportHostFailure(targetUrl);
        }
        MediaDownloadEngine.recordSessionFailure();
      }
      if (upstreamStatus > 0) {
        lastStatus = upstreamStatus;
        lastErr = 'HTTP ' + String(upstreamStatus);
      }
      consecutiveFailAtOffset += 1;
      if (consecutiveFailAtOffset >= maxFails) {
        break;
      }
    }

    return {
      ok: false,
      bytesWritten: writer.flushedBytes,
      totalBytes: totalBytes,
      statusCode: isCancelledNow() ? -2 : (lastStatus === 206 ? 0 : lastStatus),
      errorMsg: isCancelledNow() ? '已取消下载' : (lastErr !== '' ? lastErr : '网络异常'),
      usedUrl: lastUrl
    };
  }

  private static async runNonRangeStreamFallback(
    targets: string[],
    expectedTotal: number,
    writer: OrderedFdWriter,
    opts: MediaDownloadOptions,
    activeCancels: Set<() => void>,
    isCancelledNow: () => boolean,
    emitProgress: (written: number, total: number, force: boolean) => void
  ): Promise<StreamDownloadResult> {
    let lastStatus: number = 0;
    let lastErr: string = '';
    let lastUrl: string = targets.length > 0 ? targets[0] : '';

    for (let i = 0; i < targets.length; i++) {
      if (isCancelledNow()) {
        return {
          ok: false,
          bytesWritten: 0,
          totalBytes: expectedTotal,
          statusCode: -2,
          errorMsg: '已取消下载',
          usedUrl: lastUrl
        };
      }
      const sUrl: string = targets[i];
      lastUrl = sUrl;
      await writer.resetAfterTruncate();
      try {
        fileIo.truncateSync(opts.fd, 0);
      } catch (_te) {
      }
      const holder: RefCountedDownloadSession = MediaDownloadEngine.acquireSession();
      const sess: rcp.Session = holder.session;
      let reqAborted: boolean = false;
      let statusCode: number = 0;
      let inRedirect: boolean = false;
      let totalBytes: number = expectedTotal;
      let expected200Len: number = 0;
      let received: number = 0;
      let mergedHeaders: Record<string, string> = {};
      let headersVerified: boolean = false;

      const req: rcp.Request = new rcp.Request(
        sUrl,
        'GET',
        buildMediaHeaders(opts.userAgent, opts.referer)
      );
      const cancelReqOnly = (): void => {
        if (reqAborted) {
          return;
        }
        reqAborted = true;
        try {
          sess.cancel(req);
        } catch (_ce) {
        }
      };
      activeCancels.add(cancelReqOnly);

      const events: rcp.HttpEventsHandler = {
        onStatusCodeReceive: (code: number) => {
          statusCode = code;
          if (code >= 300 && code < 400) {
            inRedirect = true;
            mergedHeaders = {};
            return;
          }
          if (code >= 200 && code < 300) {
            inRedirect = false;
            return;
          }
          if (code >= 400) {
            cancelReqOnly();
          }
        },
        onHeaderReceive: (rawHdr: rcp.ResponseHeaders) => {
          if (reqAborted || headersVerified) {
            return;
          }
          const hm: Record<string, string> = normalizeResponseHeaders(rawHdr);
          if (inRedirect || (hm['location'] ?? '') !== '') {
            mergedHeaders = {};
            return;
          }
          mergeResponseHeaders(mergedHeaders, hm);
        },
        onDataReceive: (incomingData: ArrayBuffer): number => {
          const len: number = incomingData.byteLength;
          if (len === 0 || reqAborted || isCancelledNow() || statusCode >= 400 || writer.hasError()) {
            return len;
          }
          if (!headersVerified) {
            if (isRejectedDownloadErrorHeaders(mergedHeaders, '')) {
              cancelReqOnly();
              return len;
            }
            const clNum: number = Number(mergedHeaders['content-length'] ?? '0');
            if (Number.isFinite(clNum) && clNum > 0) {
              expected200Len = Math.floor(clNum);
              totalBytes = expected200Len;
            }
            headersVerified = true;
          }
          const copy: Uint8Array = new Uint8Array(incomingData.slice(0));
          writer.enqueue(received, [copy]);
          received += copy.byteLength;
          emitProgress(received, totalBytes, false);
          return len;
        }
      };

      req.configuration = {
        transfer: {
          autoRedirect: true,
          maxAutoRedirects: 6,
          timeout: {
            connectMs: 12000,
            transferMs: 600000,
            inactivityMs: 25000
          }
        },
        tracing: {
          httpEventsHandler: events
        }
      };

      try {
        await sess.fetch(req);
      } catch (e) {
        if (!reqAborted && !isCancelledNow()) {
          lastErr = opts.formatError(e as Object);
        }
      } finally {
        activeCancels.delete(cancelReqOnly);
        MediaDownloadEngine.releaseSession(holder);
      }

      await writer.finish();
      lastStatus = statusCode;
      if (isCancelledNow()) {
        return {
          ok: false,
          bytesWritten: writer.flushedBytes,
          totalBytes: totalBytes,
          statusCode: -2,
          errorMsg: '已取消下载',
          usedUrl: sUrl
        };
      }
      if (statusCode >= 200 && statusCode < 300 && !writer.hasError() && writer.flushedBytes > 0 &&
        (expected200Len <= 0 || writer.flushedBytes >= expected200Len)) {
        NetUtil.reportHostSuccess(sUrl, false);
        DiagLog.record('CACHE', 'dl_stream_ok bytes=' + String(writer.flushedBytes) + ' host=' + NetUtil.extractHost(sUrl));
        return {
          ok: true,
          bytesWritten: writer.flushedBytes,
          totalBytes: writer.flushedBytes,
          statusCode: statusCode,
          errorMsg: '',
          usedUrl: sUrl
        };
      }
      if (statusCode > 0) {
        lastErr = 'HTTP ' + String(statusCode);
      }
      DiagLog.record('CACHE', 'dl_stream_fail host=' + NetUtil.extractHost(sUrl) + ' err=' + lastErr.slice(0, 80));
    }

    return {
      ok: false,
      bytesWritten: 0,
      totalBytes: expectedTotal,
      statusCode: lastStatus,
      errorMsg: lastStatus > 0 ? ('HTTP ' + String(lastStatus)) : (lastErr !== '' ? lastErr : '网络异常'),
      usedUrl: lastUrl
    };
  }
}
