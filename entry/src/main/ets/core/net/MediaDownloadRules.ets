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
  maxWorkersOverride?: number;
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
  referenceFastKbps?: number;
}

export interface DownloadPoolPartition {
  primary: string[];
  fallback: string[];
}

export interface AdaptiveChunkInput {
  baseChunkBytes: number;
  currentChunkBytes: number;
  isCellular: boolean;
  remainingBytes: number;
  workers: number;
  bestHostKbps: number;
  midChunkThrottled: boolean;
}

export interface TailHedgeCheckInput {
  elapsedMs: number;
  receivedBytes: number;
  totalLen: number;
  alreadyHedged: boolean;
  hasFasterAlternative: boolean;
  referenceFastKbps: number;
}

export interface DownloadHostStat {
  ewmaKbps: number;
  samples: number;
  lastUpdatedAt: number;
  slowUntil: number;
  consecutiveFails: number;
  throttleCount: number;
}

export const MEDIA_DL_PROBE_CHUNK_BYTES: number = 256 * 1024;
export const MEDIA_DL_WIFI_CHUNK_BYTES: number = 640 * 1024;
export const MEDIA_DL_CELL_CHUNK_BYTES: number = 512 * 1024;
export const MEDIA_DL_WIFI_MAX_CHUNK_BYTES: number = 2048 * 1024;
export const MEDIA_DL_CELL_MAX_CHUNK_BYTES: number = 1536 * 1024;
export const MEDIA_DL_CHUNK_STEP_BYTES: number = 512 * 1024;
export const MEDIA_DL_WIFI_WORKERS: number = 6;
export const MEDIA_DL_CELL_WORKERS: number = 5;
export const MEDIA_DL_MAX_WINDOW_RAM_BYTES: number = 10 * 1024 * 1024;

export const MEDIA_DL_SPEED_SAMPLE_MIN_BYTES: number = 192 * 1024;
export const MEDIA_DL_WIFI_FAST_KBPS: number = 1024;
export const MEDIA_DL_WIFI_SLOW_KBPS: number = 350;
export const MEDIA_DL_CELL_FAST_KBPS: number = 450;
export const MEDIA_DL_CELL_SLOW_KBPS: number = 120;

export const MEDIA_DL_STALL_ZERO_MS: number = 5000;
export const MEDIA_DL_STALL_FAST_ZERO_MS: number = 2500;
export const MEDIA_DL_STALL_TRICKLE_MS: number = 4500;
export const MEDIA_DL_STALL_HOL_MS: number = 3000;
export const MEDIA_DL_STALL_REL_WIFI_MS: number = 1800;
export const MEDIA_DL_STALL_REL_CELL_MS: number = 2200;
export const MEDIA_DL_STALL_WIFI_MIN_KBPS: number = 180;
export const MEDIA_DL_STALL_HOL_WIFI_MIN_KBPS: number = 240;
export const MEDIA_DL_STALL_CELL_MIN_KBPS: number = 70;
export const MEDIA_DL_STALL_REL_RATIO: number = 0.22;

export const MEDIA_DL_HOST_COOLDOWN_MS: number = 25000;
export const MEDIA_DL_HOST_SAMPLE_TTL_MS: number = 45000;
export const MEDIA_DL_FAST_TIER_RATIO: number = 0.45;
export const MEDIA_DL_SECOND_HOST_MIN_RATIO: number = 0.30;
export const MEDIA_DL_SECOND_HOST_MIN_KBPS: number = 600;
export const MEDIA_DL_REPROBE_INTERVAL_CHUNKS: number = 16;
export const MEDIA_DL_TAIL_HEDGE_DELAY_MS: number = 1200;
export const MEDIA_DL_TAIL_HEDGE_MIN_REMAIN_BYTES: number = 128 * 1024;

const DOMESTIC_OFFICIAL_MIRROR_HOSTS: string[] = [
  'upos-sz-mirrorcos.bilivideo.com',
  'upos-sz-mirrorhw.bilivideo.com',
  'upos-sz-mirrorbd.bilivideo.com',
  'upos-sz-mirrorali.bilivideo.com'
];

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
  let baseWorkers: number = input.isCellular ? MEDIA_DL_CELL_WORKERS : MEDIA_DL_WIFI_WORKERS;
  if (input.maxWorkersOverride !== undefined && Number.isFinite(input.maxWorkersOverride) && input.maxWorkersOverride >= 1) {
    baseWorkers = Math.min(baseWorkers, Math.floor(input.maxWorkersOverride));
  }
  const totalSlices: number = Math.ceil(remain / chunkBytes);
  const ramSlotsCap: number = Math.max(2, Math.floor(MEDIA_DL_MAX_WINDOW_RAM_BYTES / chunkBytes));
  const maxWindowSlots: number = Math.max(2, Math.min(baseWorkers + 6, ramSlotsCap));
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
 * 判断链接是否属于应仅作容灾兜底的慢速/非国内官方节点（PCDN / MCDN / 裸 IP / 海外 / 跨境 estg）：
 * 严禁在存在健康国内官方 UPOS 镜像时把此类兜底链混入多线程并发轮转主池。
 */
export function isFallbackOnlyCdnUrl(url: string): boolean {
  const host: string = extractUrlHost(url);
  if (host === '') {
    return false;
  }
  if (host.indexOf('mcdn.bilivideo') >= 0 || host.indexOf('.mcdn.') >= 0 ||
    host.indexOf('pcdn') >= 0 || host.indexOf('szbdyd.com') >= 0 ||
    host.indexOf('mountaintoys.cn') >= 0 || host.indexOf('smtcdns.net') >= 0 ||
    host.indexOf('ppio.') >= 0 || host.indexOf('302ppio') >= 0) {
    return true;
  }
  if (/^upos-[a-z0-9]+-302/i.test(host)) {
    return true;
  }
  if (/^(?:\d+\.\d+\.\d+\.\d+|\[)/i.test(host)) {
    return true;
  }
  if (/^xy\d+x\d+/i.test(host)) {
    return true;
  }
  if (/\.bilivideo\.cn(?::\d+)?$/i.test(host) && host.indexOf('upos-') < 0) {
    return true;
  }
  if (host.indexOf('akamaized.net') >= 0 || host.indexOf('mirrorakam') >= 0 ||
    host.indexOf('bstar') >= 0 || host.startsWith('cn-hk-') ||
    host.indexOf('ov-gotcha') >= 0 || host.indexOf('-ov.') >= 0 ||
    host.indexOf('mirroraliov') >= 0 || host.indexOf('mirrorcosov') >= 0 ||
    host.indexOf('mirrorhwov') >= 0 || host.indexOf('mirrorbdov') >= 0 ||
    host.indexOf('mirrorcf') >= 0 || host.indexOf('-estg') >= 0) {
    return true;
  }
  const lowUrl: string = url.toLowerCase();
  if (lowUrl.indexOf('os=mcdn') >= 0 && /[?&]os=mcdn(?:&|$)/.test(lowUrl) &&
    DOMESTIC_OFFICIAL_MIRROR_HOSTS.indexOf(host) < 0) {
    return true;
  }
  return false;
}

/**
 * 将候选池严格拆分为主并发池（primary）与容灾兜底池（fallback）：
 * - 当存在国内官方 UPOS / 常规直连节点时，所有 PCDN / MCDN / 海外 / estg 链严格隔离至 fallback，
 *   仅在主并发池全部失效时才回退，彻底杜绝并发分片被盲目轮转到慢速家宽或跨境节点；
 * - 若全池仅有 PCDN/海外节点（例如用户显式指定 mcdn / akamai 或纯海外片源），则整体晋升为 primary。
 */
export function partitionDownloadPool(pool: string[]): DownloadPoolPartition {
  const primary: string[] = [];
  const fallback: string[] = [];
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < pool.length; i++) {
    const u: string = pool[i].trim();
    if (u === '' || seen.has(u)) {
      continue;
    }
    seen.add(u);
    if (isFallbackOnlyCdnUrl(u)) {
      fallback.push(u);
    } else {
      primary.push(u);
    }
  }
  if (primary.length === 0) {
    return { primary: fallback, fallback: [] };
  }
  return { primary: primary, fallback: fallback };
}

/**
 * 评估已完成的单分片实测下载速率：
 * - 单连接基线（activeWorkers <= 1）：Wi-Fi >= 1024 KB/s 晋升热节点、< 350 KB/s 软降权；蜂窝 >= 450 KB/s / < 120 KB/s；
 * - 多连接并发共享带宽时（activeWorkers > 1）：按并发度柔和下调绝对慢阈值，防止 5~6 路并发跑满 2MB/s 中速宽带时把全部健康镜像误判限速。
 */
export function evaluateDownloadChunkSpeed(
  bytes: number,
  elapsedMs: number,
  isCellular: boolean,
  activeWorkers: number = 1
): DownloadSpeedVerdict {
  if (!Number.isFinite(bytes) || !Number.isFinite(elapsedMs) ||
    bytes < MEDIA_DL_SPEED_SAMPLE_MIN_BYTES || elapsedMs < 150) {
    return 'normal';
  }
  const kbps: number = (bytes / 1024) / (elapsedMs / 1000);
  const safeW: number = Number.isFinite(activeWorkers) && activeWorkers > 1 ? Math.floor(activeWorkers) : 1;
  const concDivisor: number = safeW > 1 ? Math.min(2.2, 1 + (safeW - 1) * 0.25) : 1;
  if (isCellular) {
    if (kbps >= MEDIA_DL_CELL_FAST_KBPS) {
      return 'fast';
    }
    const slowCell: number = safeW > 1 ? Math.max(70, Math.round(MEDIA_DL_CELL_SLOW_KBPS / concDivisor)) : MEDIA_DL_CELL_SLOW_KBPS;
    return kbps < slowCell ? 'slow' : 'normal';
  }
  if (kbps >= MEDIA_DL_WIFI_FAST_KBPS) {
    return 'fast';
  }
  const slowWifi: number = safeW > 1 ? Math.max(180, Math.round(MEDIA_DL_WIFI_SLOW_KBPS / concDivisor)) : MEDIA_DL_WIFI_SLOW_KBPS;
  return kbps < slowWifi ? 'slow' : 'normal';
}

/**
 * 在途分片慢节点 / 卡死早停判定：
 * - 仅当池中存在其他健康备选 CDN 主机（alternativeHealthyCount > 0）时生效，绝不误杀弱网唯一可用链路；
 * - 已知池中存在高速节点（referenceFastKbps >= 600）时：
 *   1. 0 字节 TTFB 卡顿提前至 2.5s 早停切链（避免陷入单节点限流 tarpit 死等 5s）；
 *   2. 运行满 1.8s(Wi-Fi)/2.2s(蜂窝) 且当前分片吞吐不足高速参考值的 22% 时提前早停切走慢节点；
 * - 未获得高速参考时维持保守兜底门槛（5s 0 字节 / 3s 队头阻塞 / 4.5s 滴流）。
 */
export function shouldAbortSlowDownloadAttempt(input: SlowAttemptCheckInput): boolean {
  if (input.alternativeHealthyCount <= 0) {
    return false;
  }
  const refKbps: number = input.referenceFastKbps !== undefined && Number.isFinite(input.referenceFastKbps)
    ? Math.max(0, input.referenceFastKbps)
    : 0;
  if (input.receivedBytes <= 0) {
    const zeroLimit: number = refKbps >= 600 ? MEDIA_DL_STALL_FAST_ZERO_MS : MEDIA_DL_STALL_ZERO_MS;
    return input.elapsedMs >= zeroLimit;
  }
  const kbps: number = (input.receivedBytes / 1024) / (input.elapsedMs / 1000);
  if (refKbps >= 600) {
    const relDelay: number = input.isCellular ? MEDIA_DL_STALL_REL_CELL_MS : MEDIA_DL_STALL_REL_WIFI_MS;
    if (input.elapsedMs >= relDelay) {
      const floorKbps: number = input.isCellular ? MEDIA_DL_CELL_SLOW_KBPS : MEDIA_DL_STALL_HOL_WIFI_MIN_KBPS;
      const relThreshold: number = Math.max(floorKbps, Math.round(refKbps * MEDIA_DL_STALL_REL_RATIO));
      if (kbps < relThreshold) {
        return true;
      }
    }
  }
  if (input.isCellular) {
    if (input.elapsedMs < MEDIA_DL_STALL_TRICKLE_MS) {
      return false;
    }
    return kbps < MEDIA_DL_STALL_CELL_MIN_KBPS;
  }
  if (input.isHeadOfLine && input.elapsedMs >= MEDIA_DL_STALL_HOL_MS) {
    if (kbps < MEDIA_DL_STALL_HOL_WIFI_MIN_KBPS) {
      return true;
    }
  }
  if (input.elapsedMs < MEDIA_DL_STALL_TRICKLE_MS) {
    return false;
  }
  return kbps < MEDIA_DL_STALL_WIFI_MIN_KBPS;
}

/**
 * 探测单次大 Range 请求是否撞到 B 站 UPOS 突发窗后阶梯限速（前半段高速突发 -> 后半段断崖降速）：
 * 若检测到后半段速率低于 450 KB/s 且不足前半段突发速率的 45%，触发分片尺寸回落以稳居高速突发窗内。
 */
export function detectMidChunkThrottle(
  firstPhaseBytes: number,
  firstPhaseMs: number,
  secondPhaseBytes: number,
  secondPhaseMs: number
): boolean {
  if (!Number.isFinite(firstPhaseBytes) || !Number.isFinite(firstPhaseMs) ||
    !Number.isFinite(secondPhaseBytes) || !Number.isFinite(secondPhaseMs)) {
    return false;
  }
  if (firstPhaseBytes < 384 * 1024 || firstPhaseMs < 80 || secondPhaseBytes < 256 * 1024 || secondPhaseMs < 250) {
    return false;
  }
  const firstKbps: number = (firstPhaseBytes / 1024) / (firstPhaseMs / 1000);
  const secondKbps: number = (secondPhaseBytes / 1024) / (secondPhaseMs / 1000);
  return firstKbps >= 700 && secondKbps < 450 && secondKbps < (firstKbps * 0.45);
}

/**
 * 动态自适应分片尺寸规划：
 * - 起步保持基础分片（640KB Wi-Fi / 512KB 蜂窝）完成首秒多镜像探测与突发窗检测；
 * - 未触发单请求突发限速且主池存在高速节点时，平滑放大分片至 2MB(Wi-Fi)/1.5MB(蜂窝)，大幅削减 HTTP Range 往返与 302 损耗；
 * - 一旦检测到单请求中段断崖限速（midChunkThrottled），立即回落至基础分片规避限速墙；
 * - 临近文件尾部时按活跃 worker 数均分剩余字节，避免单个大尾片拖慢整体收尾。
 */
export function resolveAdaptiveChunkBytes(input: AdaptiveChunkInput): number {
  const baseChunk: number = Math.max(256 * 1024, Math.floor(input.baseChunkBytes));
  const maxChunk: number = input.isCellular ? MEDIA_DL_CELL_MAX_CHUNK_BYTES : MEDIA_DL_WIFI_MAX_CHUNK_BYTES;
  const safeCur: number = Math.max(baseChunk, Math.min(maxChunk, Math.floor(input.currentChunkBytes)));
  const safeWorkers: number = Math.max(1, Math.floor(input.workers));
  let nextChunk: number = safeCur;

  if (input.midChunkThrottled) {
    nextChunk = baseChunk;
  } else {
    const scaleUpMinKbps: number = input.isCellular ? 600 : 1200;
    if (input.bestHostKbps >= scaleUpMinKbps && safeCur < maxChunk) {
      nextChunk = Math.min(maxChunk, safeCur + MEDIA_DL_CHUNK_STEP_BYTES);
    }
  }

  const remain: number = Number.isFinite(input.remainingBytes) ? Math.floor(input.remainingBytes) : 0;
  if (remain > 0 && remain < nextChunk * safeWorkers) {
    const splitRaw: number = Math.ceil(remain / safeWorkers);
    const aligned: number = Math.ceil(splitRaw / (64 * 1024)) * (64 * 1024);
    const tailMin: number = Math.min(baseChunk, 256 * 1024);
    nextChunk = Math.max(tailMin, Math.min(nextChunk, aligned));
  }
  return nextChunk;
}

/**
 * 判定尾部空闲 worker 是否应对慢速在途分片发起竞争对冲（Speculative Tail Hedging）：
 * - 当剩余未调度分片已清空，某在途分片已耗时 >= 1.2s、尚余 >= 128KB 未收完且池中有更快节点时，立即发起竞速补拉。
 */
export function shouldHedgeTailChunk(input: TailHedgeCheckInput): boolean {
  if (input.alreadyHedged || !input.hasFasterAlternative || input.elapsedMs < MEDIA_DL_TAIL_HEDGE_DELAY_MS) {
    return false;
  }
  const remain: number = input.totalLen - input.receivedBytes;
  if (remain < MEDIA_DL_TAIL_HEDGE_MIN_REMAIN_BYTES) {
    return false;
  }
  if (input.receivedBytes <= 0) {
    return true;
  }
  const curKbps: number = (input.receivedBytes / 1024) / (input.elapsedMs / 1000);
  if (input.referenceFastKbps >= 500) {
    return curKbps < (input.referenceFastKbps * 0.45);
  }
  return curKbps < 350;
}

interface ScoredHostCandidate {
  url: string;
  host: string;
  kbps: number;
  lastUpdatedAt: number;
  cooled: boolean;
}

/**
 * 下载引擎专用实时节点吞吐跟踪与自适应调度器（纯逻辑，零 SDK 依赖）：
 * - 实时维护每个 CDN 主机的 EWMA 吞吐（0.35 旧值 + 0.65 最新实测），25s 短冷却自动恢复，避免 120s/180s 全局误杀；
 * - 探索阶段把首批分片均匀散射到未测速的国内官方镜像，首秒内摸清全部镜像真实速度；
 * - 稳态阶段将并发流量集中到高速梯队（>= 最快节点 45%，并尽量保留至少 2 个高速镜像分散单节点 IP 限流风险），
 *   慢速/限流镜像自动退居备选，每隔 16 片轻探一次冷却期满的镜像以支持动态恢复；
 * - 跨视频/音频轨与连续选集复用热榜，彻底消除音轨起跑撞慢节点与连缓存后降速问题。
 */
export class DownloadHostSpeedTracker {
  private stats: Map<string, DownloadHostStat> = new Map<string, DownloadHostStat>();

  reset(): void {
    this.stats.clear();
  }

  getStat(url: string): DownloadHostStat | null {
    const host: string = extractUrlHost(url);
    if (host === '') {
      return null;
    }
    const s: DownloadHostStat | undefined = this.stats.get(host);
    return s !== undefined ? s : null;
  }

  getFreshKbps(url: string, nowMs: number = Date.now()): number {
    const s: DownloadHostStat | null = this.getStat(url);
    if (s === null || s.samples <= 0) {
      return 0;
    }
    if ((nowMs - s.lastUpdatedAt) > MEDIA_DL_HOST_SAMPLE_TTL_MS) {
      return 0;
    }
    return s.ewmaKbps;
  }

  isCooled(url: string, nowMs: number = Date.now()): boolean {
    const s: DownloadHostStat | null = this.getStat(url);
    return s !== null && s.slowUntil > nowMs;
  }

  recordSuccess(url: string, bytes: number, elapsedMs: number, nowMs: number = Date.now()): number {
    const host: string = extractUrlHost(url);
    if (host === '' || !Number.isFinite(bytes) || !Number.isFinite(elapsedMs) ||
      bytes < 64 * 1024 || elapsedMs < 20) {
      return 0;
    }
    const instantKbps: number = (bytes / 1024) / (elapsedMs / 1000);
    const prev: DownloadHostStat | undefined = this.stats.get(host);
    if (prev === undefined || (nowMs - prev.lastUpdatedAt) > MEDIA_DL_HOST_SAMPLE_TTL_MS) {
      const fresh: DownloadHostStat = {
        ewmaKbps: instantKbps,
        samples: 1,
        lastUpdatedAt: nowMs,
        slowUntil: 0,
        consecutiveFails: 0,
        throttleCount: 0
      };
      this.stats.set(host, fresh);
      return instantKbps;
    }
    prev.ewmaKbps = prev.samples === 0 ? instantKbps : (prev.ewmaKbps * 0.35 + instantKbps * 0.65);
    prev.samples += 1;
    prev.lastUpdatedAt = nowMs;
    prev.consecutiveFails = 0;
    if (instantKbps >= MEDIA_DL_CELL_FAST_KBPS) {
      prev.slowUntil = 0;
    }
    return prev.ewmaKbps;
  }

  recordSlowAbort(url: string, bytes: number, elapsedMs: number, nowMs: number = Date.now()): void {
    const host: string = extractUrlHost(url);
    if (host === '') {
      return;
    }
    const instantKbps: number = (Number.isFinite(bytes) && Number.isFinite(elapsedMs) && elapsedMs > 0)
      ? Math.max(0, (bytes / 1024) / (elapsedMs / 1000))
      : 0;
    const prev: DownloadHostStat | undefined = this.stats.get(host);
    if (prev === undefined) {
      this.stats.set(host, {
        ewmaKbps: instantKbps,
        samples: 1,
        lastUpdatedAt: nowMs,
        slowUntil: nowMs + MEDIA_DL_HOST_COOLDOWN_MS,
        consecutiveFails: 0,
        throttleCount: 1
      });
      return;
    }
    prev.ewmaKbps = prev.samples === 0 ? instantKbps : Math.min(prev.ewmaKbps * 0.4, instantKbps);
    prev.samples += 1;
    prev.lastUpdatedAt = nowMs;
    prev.slowUntil = nowMs + MEDIA_DL_HOST_COOLDOWN_MS;
    prev.throttleCount += 1;
  }

  /**
   * 记录节点失败并返回是否应同步上报全局 NetUtil.reportHostFailure：
   * - 硬错误（0 字节 / 4xx / 5xx）立即返回 true；
   * - 偶发半途断流（hardError=false）仅连续失败 >= 2 次才返回 true，防止单个 Keep-Alive 断连将高速镜像拉黑 3 分钟。
   */
  recordFailure(url: string, hardError: boolean, nowMs: number = Date.now()): boolean {
    const host: string = extractUrlHost(url);
    if (host === '') {
      return hardError;
    }
    let prev: DownloadHostStat | undefined = this.stats.get(host);
    if (prev === undefined) {
      prev = {
        ewmaKbps: 0,
        samples: 0,
        lastUpdatedAt: nowMs,
        slowUntil: 0,
        consecutiveFails: 0,
        throttleCount: 0
      };
      this.stats.set(host, prev);
    }
    prev.consecutiveFails += 1;
    prev.lastUpdatedAt = nowMs;
    if (hardError) {
      prev.slowUntil = nowMs + MEDIA_DL_HOST_COOLDOWN_MS;
      return true;
    }
    if (prev.consecutiveFails >= 2) {
      prev.slowUntil = nowMs + MEDIA_DL_HOST_COOLDOWN_MS;
      return true;
    }
    return false;
  }

  getBestKbps(pool: string[], nowMs: number = Date.now(), excludeHost: string = ''): number {
    let best: number = 0;
    const excl: string = excludeHost.toLowerCase();
    for (let i = 0; i < pool.length; i++) {
      const u: string = pool[i];
      if (u === '') {
        continue;
      }
      const h: string = extractUrlHost(u);
      if (h === '' || (excl !== '' && h === excl)) {
        continue;
      }
      const s: DownloadHostStat | undefined = this.stats.get(h);
      if (s === undefined || s.samples <= 0) {
        continue;
      }
      if ((nowMs - s.lastUpdatedAt) > MEDIA_DL_HOST_SAMPLE_TTL_MS || s.slowUntil > nowMs) {
        continue;
      }
      if (s.ewmaKbps > best) {
        best = s.ewmaKbps;
      }
    }
    return best;
  }

  countFasterAlternatives(
    primaryPool: string[],
    currentUrl: string,
    isBlacklisted: (url: string) => boolean,
    isGlobalSlow: (url: string) => boolean,
    nowMs: number = Date.now()
  ): number {
    const curHost: string = extractUrlHost(currentUrl);
    const curKbps: number = this.getFreshKbps(currentUrl, nowMs);
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < primaryPool.length; i++) {
      const u: string = primaryPool[i];
      if (u === '' || isBlacklisted(u)) {
        continue;
      }
      const h: string = extractUrlHost(u);
      if (h === '' || h === curHost || seen.has(h)) {
        continue;
      }
      if (this.isCooled(u, nowMs)) {
        continue;
      }
      const kbps: number = this.getFreshKbps(u, nowMs);
      // 未测速的非慢节点，或实测明显快于当前节点（或当前尚未测速）的主池节点均计为可用健康备选
      if (kbps <= 0) {
        if (!isGlobalSlow(u)) {
          seen.add(h);
        }
      } else if (curKbps <= 0 || kbps >= Math.max(curKbps * 1.15, MEDIA_DL_CELL_FAST_KBPS)) {
        seen.add(h);
      }
    }
    return seen.size;
  }

  selectOrderedCandidates(
    primaryPool: string[],
    fallbackPool: string[],
    chunkIdx: number,
    multiCdn: boolean,
    isBlacklisted: (url: string) => boolean,
    isGlobalSlow: (url: string) => boolean,
    nowMs: number = Date.now()
  ): string[] {
    const safeIdx: number = Math.max(0, Math.floor(chunkIdx));
    const activePrimary: string[] = [];
    const badPrimary: string[] = [];
    for (let i = 0; i < primaryPool.length; i++) {
      const u: string = primaryPool[i];
      if (u === '') {
        continue;
      }
      if (isBlacklisted(u)) {
        badPrimary.push(u);
      } else {
        activePrimary.push(u);
      }
    }

    const healthyFallback: string[] = [];
    const badFallback: string[] = [];
    for (let i = 0; i < fallbackPool.length; i++) {
      const u: string = fallbackPool[i];
      if (u === '') {
        continue;
      }
      if (isBlacklisted(u)) {
        badFallback.push(u);
      } else {
        healthyFallback.push(u);
      }
    }

    if (!multiCdn) {
      const pref: string[] = [];
      const demoted: string[] = [];
      for (let i = 0; i < activePrimary.length; i++) {
        const u: string = activePrimary[i];
        if (this.isCooled(u, nowMs) || isGlobalSlow(u)) {
          demoted.push(u);
        } else {
          pref.push(u);
        }
      }
      return pref.concat(demoted).concat(healthyFallback).concat(badPrimary).concat(badFallback);
    }

    const unprobed: string[] = [];
    const scored: ScoredHostCandidate[] = [];
    const cooled: ScoredHostCandidate[] = [];
    for (let i = 0; i < activePrimary.length; i++) {
      const u: string = activePrimary[i];
      const h: string = extractUrlHost(u);
      const s: DownloadHostStat | undefined = this.stats.get(h);
      const isFresh: boolean = s !== undefined && s.samples > 0 && (nowMs - s.lastUpdatedAt) <= MEDIA_DL_HOST_SAMPLE_TTL_MS;
      const isLocallyCooled: boolean = s !== undefined && s.slowUntil > nowMs;
      if (isLocallyCooled) {
        cooled.push({ url: u, host: h, kbps: s!.ewmaKbps, lastUpdatedAt: s!.lastUpdatedAt, cooled: true });
      } else if (!isFresh) {
        if (isGlobalSlow(u)) {
          cooled.push({ url: u, host: h, kbps: s !== undefined ? s.ewmaKbps : 0, lastUpdatedAt: s !== undefined ? s.lastUpdatedAt : 0, cooled: true });
        } else {
          unprobed.push(u);
        }
      } else {
        scored.push({ url: u, host: h, kbps: s!.ewmaKbps, lastUpdatedAt: s!.lastUpdatedAt, cooled: false });
      }
    }

    scored.sort((a: ScoredHostCandidate, b: ScoredHostCandidate) => b.kbps - a.kbps);
    cooled.sort((a: ScoredHostCandidate, b: ScoredHostCandidate) => b.kbps - a.kbps);

    const bestKbps: number = scored.length > 0 ? scored[0].kbps : 0;
    const fastTier: string[] = [];
    const slowTier: string[] = [];
    for (let i = 0; i < scored.length; i++) {
      const item: ScoredHostCandidate = scored[i];
      if (bestKbps <= 0 || item.kbps >= bestKbps * MEDIA_DL_FAST_TIER_RATIO) {
        fastTier.push(item.url);
      } else {
        slowTier.push(item.url);
      }
    }
    // 防单节点 IP 突发限流（tarpit）：当仅有 1 个主节点进高速梯队、但次快节点本身不慢时纳入双节点分摊
    if (fastTier.length === 1 && scored.length >= 2) {
      const second: ScoredHostCandidate = scored[1];
      if (second.kbps >= Math.max(MEDIA_DL_SECOND_HOST_MIN_KBPS, bestKbps * MEDIA_DL_SECOND_HOST_MIN_RATIO)) {
        fastTier.push(second.url);
        slowTier.shift();
      }
    }

    const rotatedFast: string[] = fastTier.length > 1
      ? fastTier.slice(safeIdx % fastTier.length).concat(fastTier.slice(0, safeIdx % fastTier.length))
      : fastTier;
    const rotatedUnprobed: string[] = unprobed.length > 1
      ? unprobed.slice(safeIdx % unprobed.length).concat(unprobed.slice(0, safeIdx % unprobed.length))
      : unprobed;
    const cooledUrls: string[] = [];
    for (let i = 0; i < cooled.length; i++) {
      cooledUrls.push(cooled[i].url);
    }

    // 探索阶段：存在尚未测速的主池官方镜像时，优先均匀探索以在首秒内建立全镜像实测速度排行
    if (rotatedUnprobed.length > 0) {
      return rotatedUnprobed
        .concat(rotatedFast)
        .concat(slowTier)
        .concat(cooledUrls)
        .concat(healthyFallback)
        .concat(badPrimary)
        .concat(badFallback);
    }

    // 稳态周期复探：每 16 片轻探一次非冷却慢节点的排头，避免因瞬时波动错失已恢复的高速镜像
    if (safeIdx > 0 && safeIdx % MEDIA_DL_REPROBE_INTERVAL_CHUNKS === 0 && slowTier.length > 0) {
      const reprobe: string = slowTier[0];
      const restSlow: string[] = slowTier.slice(1);
      return [reprobe]
        .concat(rotatedFast)
        .concat(restSlow)
        .concat(cooledUrls)
        .concat(healthyFallback)
        .concat(badPrimary)
        .concat(badFallback);
    }

    return rotatedFast
      .concat(slowTier)
      .concat(cooledUrls)
      .concat(healthyFallback)
      .concat(badPrimary)
      .concat(badFallback);
  }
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
