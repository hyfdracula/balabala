import { fileIo } from '@kit.CoreFileKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { DiagLog } from '../../common/DiagLog';
import { AppSettings, PrefsStore } from '../storage/PrefsStore';
import {
  countHealthyDownloadAlternatives,
  DownloadSpeedVerdict,
  evaluateDownloadChunkSpeed,
  isRejectedDownloadErrorHeaders,
  MediaDownloadPlan,
  parseDownloadContentRange,
  ParsedDownloadRange,
  resolveMediaDownloadPlan,
  resolveProbeChunkBytes,
  selectDownloadChunkCandidates,
  shouldAbortSlowDownloadAttempt,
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
}

interface RefCountedDownloadSession {
  session: rcp.Session;
  inFlight: number;
  retired: boolean;
}

interface OrderedWriteBatch {
  offset: number;
  chunks: Uint8Array[];
}

interface DownloadChunkJob {
  idx: number;
  start: number;
  end: number;
  totalLen: number;
  receivedBytes: number;
  buffers: Uint8Array[];
  done: boolean;
  failed: boolean;
  cancelCurrent: (() => void) | null;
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
const WATCHDOG_INTERVAL_MS: number = 900;
const MAX_ZERO_ROUNDS_PER_CHUNK: number = 4;
const MAX_WRITE_COALESCE_BYTES: number = 640 * 1024;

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
  public flushedBytes: number = 0;

  constructor(fd: number) {
    this.fd = fd;
  }

  hasError(): boolean {
    return this.errored;
  }

  errorMessage(): string {
    return this.lastErrorMsg;
  }

  enqueue(offset: number, chunks: Uint8Array[]): void {
    if (this.aborted || this.errored || chunks.length === 0) {
      return;
    }
    this.queue.push({ offset: offset, chunks: chunks });
    if (!this.flushing) {
      this.flushing = true;
      this.flushPromise = this.runFlush();
    }
  }

  abort(): void {
    this.aborted = true;
    this.queue = [];
  }

  async resetAfterTruncate(): Promise<void> {
    this.abort();
    await this.finish();
    this.aborted = false;
    this.errored = false;
    this.lastErrorMsg = '';
    this.flushedBytes = 0;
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
      }
    } catch (e) {
      this.errored = true;
      this.lastErrorMsg = e instanceof Error ? e.message : String(e);
      this.queue = [];
    } finally {
      this.flushing = false;
    }
  }
}

/**
 * 离线缓存 / 导出大文件专用多节点并发 Range 流式下载引擎：
 * - 独立引用计数 rcp 连接池（maxConnectionsPerHost=8, maxTotalConnections=24），失败安全轮换不误杀在途流；
 * - 256KB 首探测快启 + Wi-Fi 6 路 640KB / 蜂窝 3 路 512KB 跨多官方 UPOS 镜像并发拉取（规避 B 站 >750KB 单请求限速墙）；
 * - 实时速率监测 + 慢节点自动软降权与早停切链 + 异步顺序落盘 + 毫秒级即时取消。
 */
export class MediaDownloadEngine {
  private static sessionHolder: RefCountedDownloadSession | null = null;
  private static consecutiveSessionFails: number = 0;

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

  private static applySpeedVerdict(url: string, bytes: number, elapsedMs: number, isCellular: boolean): DownloadSpeedVerdict {
    const verdict: DownloadSpeedVerdict = evaluateDownloadChunkSpeed(bytes, elapsedMs, isCellular);
    if (verdict === 'fast') {
      NetUtil.reportHostSuccess(url, true);
    } else if (verdict === 'slow') {
      NetUtil.reportHostSlow(url);
      const kbps: number = elapsedMs > 0 ? Math.round((bytes / 1024) / (elapsedMs / 1000)) : 0;
      DiagLog.record('CACHE', 'dl_slow_rotate host=' + NetUtil.extractHost(url) + ' kbps=' + String(kbps));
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
    const directCell: boolean = cfg.biliDirectTraffic && isCell;
    const multiCdn: boolean = shouldUseMultiCdnDownload(cfg.cdnNode, cfg.biliDirectTraffic, isCell);
    const pool: string[] = MediaDownloadEngine.buildCandidatePool(cleanUrls, multiCdn, directCell);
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
      'dl_start pool=' + String(pool.length) + ' multiCdn=' + (multiCdn ? '1' : '0') +
        ' expect=' + String(expectedTotal) + ' host0=' + NetUtil.extractHost(pool[0])
    );

    try {
      if (isCancelledNow()) {
        return {
          ok: false,
          bytesWritten: 0,
          totalBytes: expectedTotal,
          statusCode: -2,
          errorMsg: '已取消下载',
          usedUrl: pool[0]
        };
      }

      // 阶段 1：极速首块探测（256KB），校验 Range 支持、获取权威总字节数并即刻出首进度
      const probe: ProbeOutcome = await MediaDownloadEngine.runProbeChunk(
        pool,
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

      // 阶段 2：规划尾段并发多节点 Range 下载（或总大小未知时顺序 640KB Range 续传）
      const totalBytes: number = probe.totalBytes;
      const tailStart: number = probe.writtenBytes;
      const remainBytes: number = totalBytes > tailStart ? (totalBytes - tailStart) : 0;
      const plan: MediaDownloadPlan = resolveMediaDownloadPlan({
        remainingBytes: remainBytes,
        isCellular: isCell,
        directTraffic: cfg.biliDirectTraffic,
        cdnNode: cfg.cdnNode,
        candidateCount: pool.length
      });

      if (probe.kind === 'continue_parallel' && plan.parallel && totalBytes > tailStart) {
        const tailRes: StreamDownloadResult = await MediaDownloadEngine.runParallelRangeTail(
          pool,
          tailStart,
          totalBytes,
          plan,
          isCell,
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
            bytesWritten: writer.flushedBytes,
            totalBytes: totalBytes,
            statusCode: 0,
            errorMsg: writer.errorMessage() !== '' ? writer.errorMessage() : '写入文件失败',
            usedUrl: tailRes.usedUrl
          };
        }
        if (tailRes.ok) {
          const finalBytes: number = writer.flushedBytes;
          if (finalBytes < totalBytes) {
            return {
              ok: false,
              bytesWritten: finalBytes,
              totalBytes: totalBytes,
              statusCode: 0,
              errorMsg: '文件写入不完整',
              usedUrl: tailRes.usedUrl
            };
          }
          emitProgress(finalBytes, totalBytes, true);
          return {
            ok: true,
            bytesWritten: finalBytes,
            totalBytes: totalBytes,
            statusCode: 206,
            errorMsg: '',
            usedUrl: tailRes.usedUrl
          };
        }
        return tailRes;
      }

      // 阶段 2B：剩余不足 2 片或总大小未知 -> 有界 640KB/512KB 顺序 Range 下载（仍享慢节点切换与异步落盘）
      const serialRes: StreamDownloadResult = await MediaDownloadEngine.runSerialRangeTail(
        pool,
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
    pool: string[],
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
    const ordered: string[] = selectDownloadChunkCandidates(
      pool,
      0,
      multiCdn,
      (u: string) => NetUtil.isHostBlacklisted(u),
      (u: string) => NetUtil.isHostSlow(u)
    );
    const maxAttempts: number = Math.max(ordered.length, 2);
    let lastStatus: number = 0;
    let lastErr: string = '';
    let lastUrl: string = ordered.length > 0 ? ordered[0] : pool[0];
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

      const altHealthy: number = countHealthyDownloadAlternatives(
        pool,
        targetUrl,
        (u: string) => NetUtil.isHostBlacklisted(u),
        (u: string) => NetUtil.isHostSlow(u)
      );
      const watchdogId: number = setInterval(() => {
        if (reqAborted || isCancelledNow()) {
          cancelReqOnly();
          return;
        }
        if (mode200Stream) {
          return;
        }
        const elapsed: number = Date.now() - attemptStartMs;
        if (shouldAbortSlowDownloadAttempt({
          elapsedMs: elapsed,
          receivedBytes: received,
          isCellular: isCell,
          alternativeHealthyCount: altHealthy,
          isHeadOfLine: true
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
          MediaDownloadEngine.applySpeedVerdict(targetUrl, received, elapsedMs, isCell);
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
        NetUtil.reportHostFailure(targetUrl);
        continue;
      }

      if (statusCode === 206 && headersVerified && received > 0 && !abortedBySlow && !sawRemoteError) {
        writer.enqueue(0, probeBuffers);
        MediaDownloadEngine.applySpeedVerdict(targetUrl, received, elapsedMs, isCell);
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
      NetUtil.reportHostFailure(targetUrl);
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
    pool: string[],
    tailStart: number,
    totalBytes: number,
    plan: MediaDownloadPlan,
    isCell: boolean,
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
    const totalChunks: number = Math.ceil(tailLen / plan.chunkBytes);
    const jobs: Map<number, DownloadChunkJob> = new Map<number, DownloadChunkJob>();

    let nextScheduleIdx: number = 0;
    let nextCommitIdx: number = 0;
    let activeWorkers: number = 0;
    let liveReceivedBytes: number = tailStart;
    let fatalFailed: boolean = false;
    let lastStatus: number = 206;
    let lastErr: string = '';
    let lastUsedUrl: string = pool[0];
    let wakeupResolve: (() => void) | null = null;

    const wakeScheduler = (): void => {
      if (wakeupResolve !== null) {
        const fn: () => void = wakeupResolve;
        wakeupResolve = null;
        fn();
      }
    };

    const drainCommitted = (): void => {
      while (!fatalFailed && !isCancelledNow() && !writer.hasError() && nextCommitIdx < totalChunks) {
        const head: DownloadChunkJob | undefined = jobs.get(nextCommitIdx);
        if (head === undefined || !head.done) {
          break;
        }
        const bufs: Uint8Array[] = head.buffers;
        head.buffers = [];
        writer.enqueue(head.start, bufs);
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

    const runChunkWorker = async (job: DownloadChunkJob): Promise<void> => {
      let zeroRounds: number = 0;
      try {
        while (job.receivedBytes < job.totalLen && !fatalFailed && !isCancelledNow() && !writer.hasError()) {
          const orderedUrls: string[] = selectDownloadChunkCandidates(
            pool,
            job.idx + zeroRounds,
            plan.multiCdn,
            (u: string) => NetUtil.isHostBlacklisted(u),
            (u: string) => NetUtil.isHostSlow(u)
          );
          let progressedRound: boolean = false;

          for (let ui = 0; ui < orderedUrls.length; ui++) {
            if (job.receivedBytes >= job.totalLen || fatalFailed || isCancelledNow() || writer.hasError()) {
              break;
            }
            const targetUrl: string = orderedUrls[ui];
            lastUsedUrl = targetUrl;
            const expectedStart: number = job.start + job.receivedBytes;
            const rangeVal: string = 'bytes=' + String(expectedStart) + '-' + String(job.end);
            const holder: RefCountedDownloadSession = MediaDownloadEngine.acquireSession();
            const sess: rcp.Session = holder.session;
            const attemptStartMs: number = Date.now();
            let reqAborted: boolean = false;
            let abortedBySlow: boolean = false;
            let upstreamStatus: number = 0;
            let inRedirect: boolean = false;
            let rangeVerified: boolean = false;
            let attemptReceived: number = 0;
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
              if (reqAborted || fatalFailed || isCancelledNow() || writer.hasError()) {
                cancelReqOnly();
                return;
              }
              const altHealthy: number = countHealthyDownloadAlternatives(
                pool,
                targetUrl,
                (u: string) => NetUtil.isHostBlacklisted(u),
                (u: string) => NetUtil.isHostSlow(u)
              );
              const isHol: boolean = job.idx === nextCommitIdx && (nextScheduleIdx - nextCommitIdx) >= plan.workers;
              if (shouldAbortSlowDownloadAttempt({
                elapsedMs: Date.now() - attemptStartMs,
                receivedBytes: attemptReceived,
                isCellular: isCell,
                alternativeHealthyCount: altHealthy,
                isHeadOfLine: isHol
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
                if (reqAborted || fatalFailed || isCancelledNow() || writer.hasError() || rangeVerified) {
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
                if (len === 0 || reqAborted || fatalFailed || isCancelledNow() || upstreamStatus >= 400 || writer.hasError()) {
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
                if (remainInJob <= 0) {
                  return len;
                }
                const take: number = Math.min(len, remainInJob);
                const copy: Uint8Array = new Uint8Array(incomingData.slice(0, take));
                job.buffers.push(copy);
                job.receivedBytes += take;
                attemptReceived += take;
                liveReceivedBytes += take;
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
              if (!reqAborted && !fatalFailed && !isCancelledNow()) {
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
              MediaDownloadEngine.applySpeedVerdict(targetUrl, attemptReceived, elapsedMs, isCell);
              job.done = true;
              drainCommitted();
              return;
            }

            if (abortedBySlow) {
              NetUtil.reportHostSlow(targetUrl);
              DiagLog.record('CACHE', 'dl_chunk_slow_abort idx=' + String(job.idx) +
                ' host=' + NetUtil.extractHost(targetUrl) + ' bytes=' + String(attemptReceived) + ' ms=' + String(elapsedMs));
              if (attemptReceived > 0) {
                progressedRound = true;
                zeroRounds = 0;
              }
              continue;
            }

            if (attemptReceived > 0) {
              progressedRound = true;
              zeroRounds = 0;
              NetUtil.reportHostFailure(targetUrl);
              break;
            }

            if (sawRemoteError || upstreamStatus >= 400) {
              NetUtil.reportHostFailure(targetUrl);
              MediaDownloadEngine.recordSessionFailure();
            }
          }

          if (!progressedRound && !fatalFailed && !isCancelledNow() && !writer.hasError()) {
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
        if (job.receivedBytes >= job.totalLen) {
          job.done = true;
          drainCommitted();
        }
      } finally {
        activeWorkers = Math.max(0, activeWorkers - 1);
        job.cancelCurrent = null;
        drainCommitted();
        wakeScheduler();
      }
    };

    DiagLog.record(
      'CACHE',
      'dl_parallel workers=' + String(plan.workers) + ' slice=' + String(Math.round(plan.chunkBytes / 1024)) +
        'KB slots=' + String(plan.maxWindowSlots) + ' chunks=' + String(totalChunks) + ' hosts=' + String(pool.length)
    );

    try {
      while (nextCommitIdx < totalChunks && !fatalFailed && !isCancelledNow() && !writer.hasError()) {
        drainCommitted();
        if (nextCommitIdx >= totalChunks || fatalFailed || isCancelledNow() || writer.hasError()) {
          break;
        }
        let launched: boolean = false;
        while (
          nextScheduleIdx < totalChunks &&
          activeWorkers < plan.workers &&
          (nextScheduleIdx - nextCommitIdx) < plan.maxWindowSlots &&
          !fatalFailed && !isCancelledNow() && !writer.hasError()
        ) {
          const idx: number = nextScheduleIdx;
          nextScheduleIdx += 1;
          const cStart: number = tailStart + idx * plan.chunkBytes;
          const cEnd: number = Math.min(tailEnd, cStart + plan.chunkBytes - 1);
          const job: DownloadChunkJob = {
            idx: idx,
            start: cStart,
            end: cEnd,
            totalLen: cEnd - cStart + 1,
            receivedBytes: 0,
            buffers: [],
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
        if (activeWorkers === 0) {
          break;
        }
        await new Promise<void>((resolve: () => void) => {
          wakeupResolve = resolve;
        });
      }
    } finally {
      if (fatalFailed || isCancelledNow() || writer.hasError()) {
        triggerCancelAll();
      }
      jobs.forEach((job: DownloadChunkJob) => {
        job.buffers = [];
      });
      jobs.clear();
    }

    if (isCancelledNow()) {
      DiagLog.record('CACHE', 'dl_cancelled stage=parallel bytes=' + String(liveReceivedBytes));
      return {
        ok: false,
        bytesWritten: writer.flushedBytes,
        totalBytes: totalBytes,
        statusCode: -2,
        errorMsg: '已取消下载',
        usedUrl: lastUsedUrl
      };
    }

    if (writer.hasError()) {
      return {
        ok: false,
        bytesWritten: writer.flushedBytes,
        totalBytes: totalBytes,
        statusCode: 0,
        errorMsg: writer.errorMessage() !== '' ? writer.errorMessage() : '写入文件失败',
        usedUrl: lastUsedUrl
      };
    }

    if (!fatalFailed && nextCommitIdx >= totalChunks) {
      const elapsedMs: number = Math.max(1, Date.now() - dlStartMs);
      const kbps: number = Math.round((totalBytes / 1024) / (elapsedMs / 1000));
      DiagLog.record(
        'CACHE',
        'dl_parallel_done bytes=' + String(totalBytes) + ' ms=' + String(elapsedMs) +
          ' kbps=' + String(kbps) + ' workers=' + String(plan.workers) + ' host=' + NetUtil.extractHost(lastUsedUrl)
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
      bytesWritten: writer.flushedBytes,
      totalBytes: totalBytes,
      statusCode: lastStatus === 206 ? 0 : lastStatus,
      errorMsg: lastErr !== '' ? lastErr : '分片下载失败',
      usedUrl: lastUsedUrl
    };
  }

  private static async runSerialRangeTail(
    pool: string[],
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
    const maxFails: number = Math.max(pool.length * 2, 4);
    let lastStatus: number = 206;
    let lastErr: string = '';
    let lastUrl: string = pool[0];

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

      const ordered: string[] = selectDownloadChunkCandidates(
        pool,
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
        const altHealthy: number = countHealthyDownloadAlternatives(
          pool,
          targetUrl,
          (u: string) => NetUtil.isHostBlacklisted(u),
          (u: string) => NetUtil.isHostSlow(u)
        );
        if (shouldAbortSlowDownloadAttempt({
          elapsedMs: Date.now() - attemptStartMs,
          receivedBytes: received,
          isCellular: isCell,
          alternativeHealthyCount: altHealthy,
          isHeadOfLine: true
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
          NetUtil.reportHostSlow(targetUrl);
        } else {
          MediaDownloadEngine.applySpeedVerdict(targetUrl, received, elapsedMs, isCell);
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
        NetUtil.reportHostSlow(targetUrl);
      } else {
        NetUtil.reportHostFailure(targetUrl);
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
