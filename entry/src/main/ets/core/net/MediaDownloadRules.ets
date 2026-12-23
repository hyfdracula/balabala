/**
 * 离线缓存 / 媒体大文件并发分片下载纯逻辑规则模块（零 HarmonyOS SDK 依赖，可直接在 Node 回归单测中验证）：
 * 1. 基于 B 站 UPOS 单请求高速突发窗（~750KB 限速墙），规划 256KB 极速探测首块 + 640KB(Wi-Fi)/512KB(蜂窝) 并发 Range 分片与有界滑动窗口；
 * 2. 修复单流 MP4 候选列表排序：严格保留健康国内官方 UPOS 镜像优先，杜绝 PCDN/MCDN 原始主链反向插队；
 * 3. 提供多节点轮转、实测速率评估、慢节点/卡死早停门控、Content-Range 严谨解析及平滑实时速率估算。
 */

export interface StreamDownloadResult {
  ok: boolean;
  bytesWritten: number;
  totalBytes: number;
  statusCode: number;
  errorMsg: string;
  usedUrl: string;
}

export interface MediaDownloadPlanInput {
  remainingBytes: number;
  isCellular: boolean;
  directTraffic: boolean;
  cdnNode: string;
  candidateCount: number;
}

export interface MediaDownloadPlan {
  parallel: boolean;
  workers: number;
  chunkBytes: number;
  maxWindowSlots: number;
  multiCdn: boolean;
}

export interface ParsedDownloadRange {
  start: number;
  end: number;
  totalBytes: number;
}

export type DownloadSpeedVerdict = 'fast' | 'normal' | 'slow';

export interface SlowAttemptCheckInput {
  elapsedMs: number;
  receivedBytes: number;
  isCellular: boolean;
  alternativeHealthyCount: number;
  isHeadOfLine: boolean;
}

export const MEDIA_DL_PROBE_CHUNK_BYTES: number = 256 * 1024;
export const MEDIA_DL_WIFI_CHUNK_BYTES: number = 640 * 1024;
export const MEDIA_DL_CELL_CHUNK_BYTES: number = 512 * 1024;
export const MEDIA_DL_WIFI_WORKERS: number = 6;
export const MEDIA_DL_CELL_WORKERS: number = 3;
export const MEDIA_DL_MAX_WINDOW_RAM_BYTES: number = 10 * 1024 * 1024;

export const MEDIA_DL_SPEED_SAMPLE_MIN_BYTES: number = 192 * 1024;
export const MEDIA_DL_WIFI_FAST_KBPS: number = 1024;
export const MEDIA_DL_WIFI_SLOW_KBPS: number = 350;
export const MEDIA_DL_CELL_FAST_KBPS: number = 450;
export const MEDIA_DL_CELL_SLOW_KBPS: number = 120;

export const MEDIA_DL_STALL_ZERO_MS: number = 5000;
export const MEDIA_DL_STALL_TRICKLE_MS: number = 4500;
export const MEDIA_DL_STALL_HOL_MS: number = 3000;
export const MEDIA_DL_STALL_WIFI_MIN_KBPS: number = 180;
export const MEDIA_DL_STALL_HOL_WIFI_MIN_KBPS: number = 240;
export const MEDIA_DL_STALL_CELL_MIN_KBPS: number = 70;

/**
 * 计算首段探测 Range 长度：
 * - 已知小文件（<=256KB）直接一次拉完；
 * - 常规视频采用 256KB 首块快速校验 206 Range 支持、获取权威总字节数并即刻出进度，随后迅速切入多路并发尾段。
 */
export function resolveProbeChunkBytes(expectedSizeBytes: number): number {
  if (Number.isFinite(expectedSizeBytes) && expectedSizeBytes > 0 && expectedSizeBytes <= MEDIA_DL_PROBE_CHUNK_BYTES) {
    return Math.floor(expectedSizeBytes);
  }
  return MEDIA_DL_PROBE_CHUNK_BYTES;
}

/**
 * 判定离线下载是否启用多 CDN 并发轮转：
 * - 自动调度（auto）或蜂窝定向流量免流模式下开启多官方镜像并发轮转；
 * - 用户显式指定单节点（如 ali/tx/custom/mcdn/akamai）时尊重其首选节点，并发连接集中打向首选并仅在故障/限速时切备链。
 */
export function shouldUseMultiCdnDownload(cdnNode: string, directTraffic: boolean, isCellular: boolean): boolean {
  if (directTraffic && isCellular) {
    return true;
  }
  return cdnNode === '' || cdnNode === 'auto';
}

/**
 * 规划媒体文件尾段并发分片下载方案：
 * - Wi-Fi：640KB 分片（落在 B 站 UPOS 单请求 ~750KB 突发窗内，绕过单请求限速墙）+ 最高 6 路并发 + 有界 RAM 滑窗（<=10MB）；
 * - 蜂窝：512KB 分片 + 最高 3 路并发，兼顾移动网络速率与电量/内存控制；
 * - 总大小未知或剩余不足 2 片时自动收敛为单流分片模式。
 */
export function resolveMediaDownloadPlan(input: MediaDownloadPlanInput): MediaDownloadPlan {
  const chunkBytes: number = input.isCellular ? MEDIA_DL_CELL_CHUNK_BYTES : MEDIA_DL_WIFI_CHUNK_BYTES;
  const multiCdn: boolean = shouldUseMultiCdnDownload(input.cdnNode, input.directTraffic, input.isCellular);
  const remain: number = Number.isFinite(input.remainingBytes) ? Math.floor(input.remainingBytes) : 0;
  if (remain <= chunkBytes || input.candidateCount <= 0) {
    return {
      parallel: false,
      workers: 1,
      chunkBytes: chunkBytes,
      maxWindowSlots: 1,
      multiCdn: multiCdn
    };
  }
  const baseWorkers: number = input.isCellular ? MEDIA_DL_CELL_WORKERS : MEDIA_DL_WIFI_WORKERS;
  const totalSlices: number = Math.ceil(remain / chunkBytes);
  const ramSlotsCap: number = Math.max(2, Math.floor(MEDIA_DL_MAX_WINDOW_RAM_BYTES / chunkBytes));
  const maxWindowSlots: number = Math.max(2, Math.min(baseWorkers + 3, ramSlotsCap));
  const workers: number = Math.min(baseWorkers, totalSlices, maxWindowSlots);
  if (workers < 2) {
    return {
      parallel: false,
      workers: 1,
      chunkBytes: chunkBytes,
      maxWindowSlots: 1,
      multiCdn: multiCdn
    };
  }
  return {
    parallel: true,
    workers: workers,
    chunkBytes: chunkBytes,
    maxWindowSlots: maxWindowSlots,
    multiCdn: multiCdn
  };
}

/**
 * 合并单流 MP4 候选列表（供离线缓存与投屏共用）：
 * - 严格保留 NetUtil.buildOrderedCdnUrls 产出的健康度排序（优先国内官方 UPOS 镜像），
 *   绝不将可能为慢速 PCDN/MCDN 的 primary/backups 反向插队到健康官方镜像前面；
 * - 非蜂窝免流模式下，若原始签名主备链因长度截断尚未收录，仍保底保留在队尾作 403/特殊签名容灾兜底。
 */
export function mergeCastPlayCdnOrder(
  ordered: string[],
  primary: string,
  backups: string[],
  directCell: boolean,
  maxCount: number = 8
): string[] {
  const limit: number = Math.max(1, Math.floor(maxCount));
  const out: string[] = [];
  const pushUnique = (u: string): void => {
    const clean: string = u.trim();
    if (clean !== '' && out.indexOf(clean) < 0) {
      out.push(clean);
    }
  };

  if (directCell) {
    for (let i = 0; i < ordered.length && out.length < limit; i++) {
      pushUnique(ordered[i]);
    }
    return out;
  }

  const fallbackOriginals: string[] = [];
  const cleanPrimary: string = primary.trim();
  if (cleanPrimary !== '') {
    fallbackOriginals.push(cleanPrimary);
  }
  for (let i = 0; i < backups.length; i++) {
    const cleanB: string = backups[i].trim();
    if (cleanB !== '' && fallbackOriginals.indexOf(cleanB) < 0) {
      fallbackOriginals.push(cleanB);
    }
  }

  // 先按 ordered 健康排序收录前段，给未出现的原始主链预留最多 1 个尾部兜底位（若 ordered 已包含则不占额外位）
  const orderedContainsPrimary: boolean = cleanPrimary === '' || ordered.slice(0, limit).indexOf(cleanPrimary) >= 0;
  const frontLimit: number = orderedContainsPrimary ? limit : Math.max(1, limit - 1);
  for (let i = 0; i < ordered.length && out.length < frontLimit; i++) {
    pushUnique(ordered[i]);
  }
  for (let i = 0; i < fallbackOriginals.length && out.length < limit; i++) {
    pushUnique(fallbackOriginals[i]);
  }
  for (let i = 0; i < ordered.length && out.length < limit; i++) {
    pushUnique(ordered[i]);
  }
  return out;
}

/**
 * 提取链接主机名（小写，纯逻辑零依赖）。
 */
export function extractUrlHost(url: string): string {
  const m: RegExpMatchArray | null = url.match(/^https?:\/\/([^\/]+)/i);
  return m !== null && m.length > 1 ? m[1].toLowerCase() : '';
}

/**
 * 为指定分片选择按健康度分级、跨多节点轮转的候选链接序列：
 * - 始终按 [健康节点 -> 软降权限速节点 -> 黑名单故障节点] 分层；
 * - 开启 multiCdn 且存在多个健康节点时，按 chunkIdx 轮转起始节点，使各并发 worker 均匀分散到不同 CDN 镜像。
 */
export function selectDownloadChunkCandidates(
  pool: string[],
  chunkIdx: number,
  multiCdn: boolean,
  isBlacklisted: (url: string) => boolean,
  isSlow: (url: string) => boolean
): string[] {
  const healthy: string[] = [];
  const slow: string[] = [];
  const degraded: string[] = [];
  for (let i = 0; i < pool.length; i++) {
    const u: string = pool[i];
    if (u === '') {
      continue;
    }
    if (isBlacklisted(u)) {
      degraded.push(u);
    } else if (isSlow(u)) {
      slow.push(u);
    } else {
      healthy.push(u);
    }
  }
  if (multiCdn && healthy.length > 1) {
    const safeIdx: number = Math.max(0, Math.floor(chunkIdx));
    const shift: number = safeIdx % healthy.length;
    if (shift > 0) {
      const rotated: string[] = healthy.slice(shift).concat(healthy.slice(0, shift));
      return rotated.concat(slow).concat(degraded);
    }
  }
  return healthy.concat(slow).concat(degraded);
}

/**
 * 统计除当前主机外，池中仍可用的其他健康独立 CDN 主机数（用于保护真弱网用户，无更健康备链时绝不强杀在途请求）。
 */
export function countHealthyDownloadAlternatives(
  pool: string[],
  currentUrl: string,
  isBlacklisted: (url: string) => boolean,
  isSlow: (url: string) => boolean
): number {
  const curHost: string = extractUrlHost(currentUrl);
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < pool.length; i++) {
    const u: string = pool[i];
    if (u === '' || isBlacklisted(u) || isSlow(u)) {
      continue;
    }
    const h: string = extractUrlHost(u);
    if (h !== '' && h !== curHost) {
      seen.add(h);
    }
  }
  return seen.size;
}

/**
 * 解析 HTTP 206 Content-Range（兼容 bytes start-end/total 与 bytes start-end/*）。
 */
export function parseDownloadContentRange(cr: string): ParsedDownloadRange | null {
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
  let totalBytes: number = 0;
  if (slash > 0) {
    const tail: string = rest.substring(slash + 1).trim();
    if (tail !== '' && tail !== '*') {
      const parsedTotal: number = Number(tail);
      if (Number.isFinite(parsedTotal) && parsedTotal > 0) {
        totalBytes = Math.floor(parsedTotal);
      }
    }
  }
  return {
    start: Math.floor(start),
    end: Math.floor(end),
    totalBytes: totalBytes
  };
}

/**
 * 拦截伪装为 200/206 的 HTML/JSON/XML 鉴权错误页或空响应，防止错误正文写入 MP4 文件造成损坏。
 */
export function isRejectedDownloadErrorHeaders(headers: Record<string, string>, rangeHeader: string): boolean {
  const ct: string = (headers['content-type'] ?? '').toLowerCase();
  if (ct.startsWith('text/') || ct.indexOf('html') >= 0 || ct.indexOf('json') >= 0 || ct.indexOf('xml') >= 0) {
    return true;
  }
  const cr: string = headers['content-range'] ?? '';
  const cl: string = headers['content-length'] ?? '';
  if (rangeHeader !== '' && cr === '') {
    if (cl === '0') {
      return true;
    }
    const clNum: number = Number(cl !== '' ? cl : '0');
    if (Number.isFinite(clNum) && clNum > 0 && clNum < 4096 &&
      !ct.startsWith('video/') && !ct.startsWith('audio/') && ct.indexOf('octet-stream') < 0) {
      return true;
    }
  }
  return false;
}

/**
 * 评估已完成的单分片实测下载速率：
 * - Wi-Fi: >= 1024 KB/s 晋升热节点，< 350 KB/s 软降权切走限速镜像；
 * - 蜂窝: >= 450 KB/s 晋升热节点，< 120 KB/s 软降权。
 */
export function evaluateDownloadChunkSpeed(
  bytes: number,
  elapsedMs: number,
  isCellular: boolean
): DownloadSpeedVerdict {
  if (!Number.isFinite(bytes) || !Number.isFinite(elapsedMs) ||
    bytes < MEDIA_DL_SPEED_SAMPLE_MIN_BYTES || elapsedMs < 150) {
    return 'normal';
  }
  const kbps: number = (bytes / 1024) / (elapsedMs / 1000);
  if (isCellular) {
    if (kbps >= MEDIA_DL_CELL_FAST_KBPS) {
      return 'fast';
    }
    return kbps < MEDIA_DL_CELL_SLOW_KBPS ? 'slow' : 'normal';
  }
  if (kbps >= MEDIA_DL_WIFI_FAST_KBPS) {
    return 'fast';
  }
  return kbps < MEDIA_DL_WIFI_SLOW_KBPS ? 'slow' : 'normal';
}

/**
 * 在途分片慢节点 / 卡死早停判定：
 * - 仅当池中存在其他健康备选 CDN 主机（alternativeHealthyCount > 0）时生效，绝不误杀弱网唯一可用链路；
 * - 超过 5s 仍 0 字节（TTFB 假死）立即早停切节点；
 * - 队头阻塞分片超过 3s 且 Wi-Fi 速率 < 240 KB/s，或普通分片超过 4.5s 且低于最低速率阈值时早停并降权该慢节点。
 */
export function shouldAbortSlowDownloadAttempt(input: SlowAttemptCheckInput): boolean {
  if (input.alternativeHealthyCount <= 0) {
    return false;
  }
  if (input.receivedBytes <= 0) {
    return input.elapsedMs >= MEDIA_DL_STALL_ZERO_MS;
  }
  if (input.isCellular) {
    if (input.elapsedMs < MEDIA_DL_STALL_TRICKLE_MS) {
      return false;
    }
    const cellKbps: number = (input.receivedBytes / 1024) / (input.elapsedMs / 1000);
    return cellKbps < MEDIA_DL_STALL_CELL_MIN_KBPS;
  }
  if (input.isHeadOfLine && input.elapsedMs >= MEDIA_DL_STALL_HOL_MS) {
    const holKbps: number = (input.receivedBytes / 1024) / (input.elapsedMs / 1000);
    if (holKbps < MEDIA_DL_STALL_HOL_WIFI_MIN_KBPS) {
      return true;
    }
  }
  if (input.elapsedMs < MEDIA_DL_STALL_TRICKLE_MS) {
    return false;
  }
  const kbps: number = (input.receivedBytes / 1024) / (input.elapsedMs / 1000);
  return kbps < MEDIA_DL_STALL_WIFI_MIN_KBPS;
}

/**
 * 格式化实时传输速率文案（例如 12.4 MB/s、680 KB/s；<=0 返回空串）。
 */
export function formatTransferSpeed(bytesPerSec: number): string {
  if (!Number.isFinite(bytesPerSec) || bytesPerSec <= 0) {
    return '';
  }
  if (bytesPerSec >= 1048576) {
    return (bytesPerSec / 1048576).toFixed(1) + ' MB/s';
  }
  if (bytesPerSec >= 1024) {
    return String(Math.round(bytesPerSec / 1024)) + ' KB/s';
  }
  return String(Math.floor(bytesPerSec)) + ' B/s';
}

interface SpeedSamplePoint {
  ts: number;
  bytes: number;
}

/**
 * 滑动时间窗 + 轻度 EWMA 平滑下载速率估算器（避免并发分片批量到达时数值剧烈跳动）。
 */
export class DownloadSpeedEstimator {
  private readonly windowMs: number;
  private samples: SpeedSamplePoint[] = [];
  private smoothedBps: number = 0;

  constructor(windowMs: number = 2200) {
    this.windowMs = Math.max(500, Math.floor(windowMs));
  }

  reset(): void {
    this.samples = [];
    this.smoothedBps = 0;
  }

  currentBytesPerSec(): number {
    return Math.max(0, Math.round(this.smoothedBps));
  }

  sample(nowMs: number, totalBytes: number): number {
    const safeBytes: number = Number.isFinite(totalBytes) && totalBytes > 0 ? Math.floor(totalBytes) : 0;
    if (this.samples.length === 0) {
      this.samples.push({ ts: nowMs, bytes: safeBytes });
      return 0;
    }
    const last: SpeedSamplePoint = this.samples[this.samples.length - 1];
    if (safeBytes < last.bytes) {
      this.samples = [{ ts: nowMs, bytes: safeBytes }];
      this.smoothedBps = 0;
      return 0;
    }
    if (nowMs <= last.ts) {
      return this.currentBytesPerSec();
    }
    this.samples.push({ ts: nowMs, bytes: safeBytes });
    const cutoff: number = nowMs - this.windowMs;
    while (this.samples.length > 2 && this.samples[1].ts <= cutoff) {
      this.samples.shift();
    }
    const anchor: SpeedSamplePoint = this.samples[0];
    const dtMs: number = nowMs - anchor.ts;
    if (dtMs < 180) {
      return this.currentBytesPerSec();
    }
    const deltaBytes: number = Math.max(0, safeBytes - anchor.bytes);
    const instantBps: number = (deltaBytes * 1000) / dtMs;
    if (this.smoothedBps <= 0) {
      this.smoothedBps = instantBps;
    } else {
      this.smoothedBps = this.smoothedBps * 0.35 + instantBps * 0.65;
    }
    return this.currentBytesPerSec();
  }
}
