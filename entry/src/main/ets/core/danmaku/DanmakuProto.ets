import { util } from '@kit.ArkTS';
import { DiagLog } from '../../common/DiagLog';
import { DanmakuItem, VideoHighEnergy } from '../../common/Types';
import { BILI_API_BASE, BiliHttp, HttpBytesResult, HttpJsonResult } from '../net/BiliHttp';
import {
  classifyDanmakuSegmentPayload,
  DanmakuPayloadVerdict,
  shouldAttemptGuestDanmakuFallback,
  shouldRetryDanmakuWithWbiRefresh
} from './DanmakuResilienceRules';

/**
 * 零依赖 Protobuf 线协议解码器（供同步直解与单测调用）：
 * 解析 B 站 /x/v2/dm/web/seg.so 的 DmSegMobileReply -> DanmakuElem 列表。
 *
 * DmSegMobileReply:
 *   field 1 (wire 2): repeated DanmakuElem
 * DanmakuElem:
 *   field 1 (varint): id
 *   field 2 (varint): progress (ms)
 *   field 3 (varint): mode (1..3 scroll, 4 bottom, 5 top)
 *   field 4 (varint): fontsize
 *   field 5 (varint): color (uint32 RGB)
 *   field 7 (bytes) : content (UTF-8)
 *   field 9 (varint): weight
 *   field 12 (bytes): idStr
 */
export function decodeDanmakuSegmentSync(buffer: ArrayBuffer): DanmakuItem[] {
  const bytes: Uint8Array = new Uint8Array(buffer);
  const len: number = bytes.length;
  const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
  const out: DanmakuItem[] = [];

  const readVarint = (buf: Uint8Array, startPos: number, limit: number): number[] => {
    let pos: number = startPos;
    let lo: number = 0;
    let hi: number = 0;
    let shift: number = 0;
    while (pos < limit) {
      const b: number = buf[pos++];
      if (shift < 28) {
        lo |= (b & 0x7f) << shift;
      } else if (shift === 28) {
        lo |= (b & 0x0f) << 28;
        hi |= (b & 0x70) >>> 4;
      } else {
        hi |= (b & 0x7f) << (shift - 32);
      }
      if ((b & 0x80) === 0) {
        break;
      }
      shift += 7;
    }
    const val: number = (hi >>> 0) * 4294967296 + (lo >>> 0);
    return [val, pos];
  };

  const skipField = (buf: Uint8Array, posIn: number, wireType: number, limit: number): number => {
    if (wireType === 0) {
      return readVarint(buf, posIn, limit)[1];
    }
    if (wireType === 1) {
      return Math.min(limit, posIn + 8);
    }
    if (wireType === 2) {
      const r: number[] = readVarint(buf, posIn, limit);
      return Math.min(limit, r[1] + r[0]);
    }
    if (wireType === 5) {
      return Math.min(limit, posIn + 4);
    }
    return limit;
  };

  let pos: number = 0;
  let seq: number = 0;
  while (pos < len) {
    const tagRes: number[] = readVarint(bytes, pos, len);
    const tag: number = tagRes[0];
    pos = tagRes[1];
    const fieldNum: number = tag >>> 3;
    const wireType: number = tag & 0x07;

    if (fieldNum === 1 && wireType === 2) {
      const lenRes: number[] = readVarint(bytes, pos, len);
      const msgLen: number = lenRes[0];
      const elemStart: number = lenRes[1];
      const elemEnd: number = Math.min(len, elemStart + msgLen);
      pos = elemEnd;

      let idStr: string = '';
      let progressMs: number = 0;
      let mode: number = 1;
      let fontSize: number = 25;
      let colorNum: number = 0xffffff;
      let senderHash: string = '';
      let content: string = '';
      let weight: number = 1;

      let p: number = elemStart;
      while (p < elemEnd) {
        const fTagRes: number[] = readVarint(bytes, p, elemEnd);
        const fTag: number = fTagRes[0];
        p = fTagRes[1];
        const fNum: number = fTag >>> 3;
        const fWire: number = fTag & 0x07;

        if (fNum === 1 && fWire === 0) {
          const v: number[] = readVarint(bytes, p, elemEnd);
          if (idStr === '') {
            idStr = String(v[0]);
          }
          p = v[1];
        } else if (fNum === 2 && fWire === 0) {
          const v: number[] = readVarint(bytes, p, elemEnd);
          progressMs = v[0];
          p = v[1];
        } else if (fNum === 3 && fWire === 0) {
          const v: number[] = readVarint(bytes, p, elemEnd);
          mode = v[0];
          p = v[1];
        } else if (fNum === 4 && fWire === 0) {
          const v: number[] = readVarint(bytes, p, elemEnd);
          fontSize = v[0];
          p = v[1];
        } else if (fNum === 5 && fWire === 0) {
          const v: number[] = readVarint(bytes, p, elemEnd);
          colorNum = v[0] & 0xffffff;
          p = v[1];
        } else if (fNum === 6 && fWire === 2) {
          const sLen: number[] = readVarint(bytes, p, elemEnd);
          const sStart: number = sLen[1];
          const sEnd: number = Math.min(elemEnd, sStart + sLen[0]);
          senderHash = decoder.decodeToString(bytes.subarray(sStart, sEnd));
          p = sEnd;
        } else if (fNum === 7 && fWire === 2) {
          const sLen: number[] = readVarint(bytes, p, elemEnd);
          const sStart: number = sLen[1];
          const sEnd: number = Math.min(elemEnd, sStart + sLen[0]);
          content = decoder.decodeToString(bytes.subarray(sStart, sEnd));
          p = sEnd;
        } else if (fNum === 9 && fWire === 0) {
          const v: number[] = readVarint(bytes, p, elemEnd);
          weight = v[0];
          p = v[1];
        } else if (fNum === 12 && fWire === 2) {
          const sLen: number[] = readVarint(bytes, p, elemEnd);
          const sStart: number = sLen[1];
          const sEnd: number = Math.min(elemEnd, sStart + sLen[0]);
          idStr = decoder.decodeToString(bytes.subarray(sStart, sEnd));
          p = sEnd;
        } else {
          p = skipField(bytes, p, fWire, elemEnd);
        }
      }

      if (content !== '' && (mode === 1 || mode === 2 || mode === 3 || mode === 4 || mode === 5)) {
        const hexRaw: string = (colorNum & 0xffffff).toString(16);
        const padHex: string = '#' + '000000'.substring(hexRaw.length) + hexRaw;
        out.push({
          id: idStr !== '' ? idStr : ('dm_' + String(progressMs) + '_' + String(++seq)),
          progressMs: progressMs,
          mode: mode,
          fontSize: fontSize > 0 ? fontSize : 25,
          colorHex: padHex,
          content: content,
          weight: weight,
          senderHash: senderHash
        });
      }
    } else {
      pos = skipField(bytes, pos, wireType, len);
    }
  }

  out.sort((a: DanmakuItem, b: DanmakuItem) => a.progressMs - b.progressMs);
  return out;
}

/**
 * 分片让帧式 Protobuf 弹幕异步解码器（零 TaskPool 跨 VM 序列化）：
 * - 彻底消除反复切视频调用 taskpool.execute 跨线程序列化数千条弹幕字符串导致的 ArkTS Shared Heap 膨胀与旧生代 GC 长停顿；
 * - 每处理 160 条弹幕检查一次时间预算（默认 4ms）并让出事件循环，保持 120Hz 动画流畅；
 * - 切视频/退页时通过 shouldAbort() 立即中止剩余解析并丢弃结果，零浪费。
 */
export async function decodeDanmakuSegmentChunked(
  buffer: ArrayBuffer,
  shouldAbort?: () => boolean,
  chunkBudgetMs: number = 4
): Promise<DanmakuItem[]> {
  const bytes: Uint8Array = new Uint8Array(buffer);
  const len: number = bytes.length;
  if (len === 0 || (shouldAbort !== undefined && shouldAbort())) {
    return [];
  }
  const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
  const out: DanmakuItem[] = [];
  const budgetMs: number = chunkBudgetMs > 0 ? chunkBudgetMs : 4;

  const readVarint = (buf: Uint8Array, startPos: number, limit: number): number[] => {
    let pos: number = startPos;
    let lo: number = 0;
    let hi: number = 0;
    let shift: number = 0;
    while (pos < limit) {
      const b: number = buf[pos++];
      if (shift < 28) {
        lo |= (b & 0x7f) << shift;
      } else if (shift === 28) {
        lo |= (b & 0x0f) << 28;
        hi |= (b & 0x70) >>> 4;
      } else {
        hi |= (b & 0x7f) << (shift - 32);
      }
      if ((b & 0x80) === 0) {
        break;
      }
      shift += 7;
    }
    const val: number = (hi >>> 0) * 4294967296 + (lo >>> 0);
    return [val, pos];
  };

  const skipField = (buf: Uint8Array, posIn: number, wireType: number, limit: number): number => {
    if (wireType === 0) {
      return readVarint(buf, posIn, limit)[1];
    }
    if (wireType === 1) {
      return Math.min(limit, posIn + 8);
    }
    if (wireType === 2) {
      const r: number[] = readVarint(buf, posIn, limit);
      return Math.min(limit, r[1] + r[0]);
    }
    if (wireType === 5) {
      return Math.min(limit, posIn + 4);
    }
    return limit;
  };

  let pos: number = 0;
  let seq: number = 0;
  let sliceStartMs: number = Date.now();
  let itemsSinceCheck: number = 0;

  while (pos < len) {
    if (itemsSinceCheck >= 160) {
      itemsSinceCheck = 0;
      if (shouldAbort !== undefined && shouldAbort()) {
        return [];
      }
      if ((Date.now() - sliceStartMs) >= budgetMs) {
        await new Promise<void>((resolve: () => void) => {
          setTimeout(resolve, 0);
        });
        if (shouldAbort !== undefined && shouldAbort()) {
          return [];
        }
        sliceStartMs = Date.now();
      }
    }

    const tagRes: number[] = readVarint(bytes, pos, len);
    const tag: number = tagRes[0];
    pos = tagRes[1];
    const fieldNum: number = tag >>> 3;
    const wireType: number = tag & 0x07;

    if (fieldNum === 1 && wireType === 2) {
      itemsSinceCheck += 1;
      const lenRes: number[] = readVarint(bytes, pos, len);
      const msgLen: number = lenRes[0];
      const elemStart: number = lenRes[1];
      const elemEnd: number = Math.min(len, elemStart + msgLen);
      pos = elemEnd;

      let idStr: string = '';
      let progressMs: number = 0;
      let mode: number = 1;
      let fontSize: number = 25;
      let colorNum: number = 0xffffff;
      let senderHash: string = '';
      let content: string = '';
      let weight: number = 1;

      let p: number = elemStart;
      while (p < elemEnd) {
        const fTagRes: number[] = readVarint(bytes, p, elemEnd);
        const fTag: number = fTagRes[0];
        p = fTagRes[1];
        const fNum: number = fTag >>> 3;
        const fWire: number = fTag & 0x07;

        if (fNum === 1 && fWire === 0) {
          const v: number[] = readVarint(bytes, p, elemEnd);
          if (idStr === '') {
            idStr = String(v[0]);
          }
          p = v[1];
        } else if (fNum === 2 && fWire === 0) {
          const v: number[] = readVarint(bytes, p, elemEnd);
          progressMs = v[0];
          p = v[1];
        } else if (fNum === 3 && fWire === 0) {
          const v: number[] = readVarint(bytes, p, elemEnd);
          mode = v[0];
          p = v[1];
        } else if (fNum === 4 && fWire === 0) {
          const v: number[] = readVarint(bytes, p, elemEnd);
          fontSize = v[0];
          p = v[1];
        } else if (fNum === 5 && fWire === 0) {
          const v: number[] = readVarint(bytes, p, elemEnd);
          colorNum = v[0] & 0xffffff;
          p = v[1];
        } else if (fNum === 6 && fWire === 2) {
          const sLen: number[] = readVarint(bytes, p, elemEnd);
          const sStart: number = sLen[1];
          const sEnd: number = Math.min(elemEnd, sStart + sLen[0]);
          senderHash = decoder.decodeToString(bytes.subarray(sStart, sEnd));
          p = sEnd;
        } else if (fNum === 7 && fWire === 2) {
          const sLen: number[] = readVarint(bytes, p, elemEnd);
          const sStart: number = sLen[1];
          const sEnd: number = Math.min(elemEnd, sStart + sLen[0]);
          content = decoder.decodeToString(bytes.subarray(sStart, sEnd));
          p = sEnd;
        } else if (fNum === 9 && fWire === 0) {
          const v: number[] = readVarint(bytes, p, elemEnd);
          weight = v[0];
          p = v[1];
        } else if (fNum === 12 && fWire === 2) {
          const sLen: number[] = readVarint(bytes, p, elemEnd);
          const sStart: number = sLen[1];
          const sEnd: number = Math.min(elemEnd, sStart + sLen[0]);
          idStr = decoder.decodeToString(bytes.subarray(sStart, sEnd));
          p = sEnd;
        } else {
          p = skipField(bytes, p, fWire, elemEnd);
        }
      }

      if (content !== '' && (mode === 1 || mode === 2 || mode === 3 || mode === 4 || mode === 5)) {
        const hexRaw: string = (colorNum & 0xffffff).toString(16);
        const padHex: string = '#' + '000000'.substring(hexRaw.length) + hexRaw;
        out.push({
          id: idStr !== '' ? idStr : ('dm_' + String(progressMs) + '_' + String(++seq)),
          progressMs: progressMs,
          mode: mode,
          fontSize: fontSize > 0 ? fontSize : 25,
          colorHex: padHex,
          content: content,
          weight: weight,
          senderHash: senderHash
        });
      }
    } else {
      pos = skipField(bytes, pos, wireType, len);
    }
  }

  if (shouldAbort !== undefined && shouldAbort()) {
    return [];
  }
  out.sort((a: DanmakuItem, b: DanmakuItem) => a.progressMs - b.progressMs);
  return out;
}

export interface DanmakuLikeStat {
  likes: number;
  userLike: boolean;
}

export interface DanmakuThumbupResult {
  ok: boolean;
  code: number;
  message: string;
}

export interface DanmakuSendResult {
  ok: boolean;
  dmidStr: string;
}

export interface DanmakuSegmentResult {
  ok: boolean;
  items: DanmakuItem[];
  statusCode: number;
}

interface DanmakuFetchAttempt {
  done: boolean;
  result: DanmakuSegmentResult;
  verdict: DanmakuPayloadVerdict;
  statusCode: number;
}

interface CachedDanmakuSegment {
  items: DanmakuItem[];
  ts: number;
}

export class BiliDanmakuApi {
  private static readonly MAX_SEG_CACHE: number = 4;
  private static readonly SEG_CACHE_TTL_MS: number = 120000;
  private static segCache: Map<string, CachedDanmakuSegment> = new Map<string, CachedDanmakuSegment>();

  /** 退出播放页时清空轻量弹幕分片短期缓存，避免常驻内存 */
  static clearSegmentCache(): void {
    BiliDanmakuApi.segCache.clear();
  }

  private static getCachedSegment(cacheKey: string): DanmakuItem[] | null {
    const entry: CachedDanmakuSegment | undefined = BiliDanmakuApi.segCache.get(cacheKey);
    if (entry === undefined) {
      return null;
    }
    if ((Date.now() - entry.ts) > BiliDanmakuApi.SEG_CACHE_TTL_MS) {
      BiliDanmakuApi.segCache.delete(cacheKey);
      return null;
    }
    BiliDanmakuApi.segCache.delete(cacheKey);
    BiliDanmakuApi.segCache.set(cacheKey, entry);
    return entry.items;
  }

  private static putCachedSegment(cacheKey: string, items: DanmakuItem[]): void {
    BiliDanmakuApi.segCache.delete(cacheKey);
    BiliDanmakuApi.segCache.set(cacheKey, { items: items, ts: Date.now() });
    while (BiliDanmakuApi.segCache.size > BiliDanmakuApi.MAX_SEG_CACHE) {
      const first: IteratorResult<string> = BiliDanmakuApi.segCache.keys().next();
      if (first.done) {
        break;
      }
      BiliDanmakuApi.segCache.delete(first.value);
    }
  }

  /** 判断是否为 B 站真实数值型弹幕 ID（排除本地占位 self_/dm_ 与直播弹幕） */
  static isRealDanmakuId(id: string): boolean {
    const clean: string = id.trim();
    return clean.length >= 6 && /^\d+$/.test(clean);
  }

  private static async decodeSegmentBuffer(
    buffer: ArrayBuffer,
    isStale?: () => boolean
  ): Promise<DanmakuItem[]> {
    if (buffer.byteLength === 0 || (isStale !== undefined && isStale())) {
      return [];
    }
    return decodeDanmakuSegmentChunked(buffer, isStale, 4);
  }

  private static async tryFetchAndDecodeSegment(
    url: string,
    cacheKey: string,
    extraHeaders?: Record<string, string>,
    isStale?: () => boolean
  ): Promise<DanmakuFetchAttempt> {
    const res: HttpBytesResult = await BiliHttp.getBytes(url, extraHeaders);
    if (isStale !== undefined && isStale()) {
      return {
        done: true,
        result: { ok: false, items: [], statusCode: 0 },
        verdict: 'http_error',
        statusCode: 0
      };
    }
    const ct: string = res.headers['content-type'] ?? '';
    const bytes: Uint8Array | null = res.data !== null ? new Uint8Array(res.data) : null;
    const verdict: DanmakuPayloadVerdict = classifyDanmakuSegmentPayload(res.statusCode, ct, bytes);
    if (verdict === 'empty_valid') {
      if (res.statusCode === 304) {
        BiliDanmakuApi.putCachedSegment(cacheKey, []);
      }
      return {
        done: true,
        result: { ok: true, items: [], statusCode: res.statusCode },
        verdict: verdict,
        statusCode: res.statusCode
      };
    }
    if (verdict === 'protobuf' && res.data !== null) {
      const items: DanmakuItem[] = await BiliDanmakuApi.decodeSegmentBuffer(res.data, isStale);
      if (isStale !== undefined && isStale()) {
        return {
          done: true,
          result: { ok: false, items: [], statusCode: 0 },
          verdict: 'http_error',
          statusCode: 0
        };
      }
      BiliDanmakuApi.putCachedSegment(cacheKey, items);
      return {
        done: true,
        result: { ok: true, items: items, statusCode: res.statusCode },
        verdict: verdict,
        statusCode: res.statusCode
      };
    }
    return {
      done: false,
      result: { ok: false, items: [], statusCode: res.statusCode },
      verdict: verdict,
      statusCode: res.statusCode
    };
  }

  /**
   * 拉取指定弹幕分片（每片 6 分钟，segmentIndex 从 1 开始）并返回明确成功/失败状态：
   * - 优先走 WBI 签名 `/x/v2/dm/wbi/web/seg.so`（带 `buvid3` 与 `pid`），校验响应 Content-Type 与 Protobuf 首字段结构，
   *   彻底杜绝 CDN/WAF 返回 200 HTML/JSON 风控页被误解码为空列表并永久缓存；
   * - 当 WBI 触发风控/失效（JSON `-352` / `412` / `403`）时，先强刷 WBI 密钥并真正重试一次 WBI 接口；
   * - 仍失败时依次回退传统 `/x/v2/dm/web/seg.so` 与游客态（仅 `buvid3/buvid4`）WBI 接口保底，最大程度消除登录态风控导致弹幕失灵；
   * - 区分 B 站 304（该分片确无弹幕，记为成功空列表）与网络/风控失败（返回 `ok: false` 允许后续自动重试）。
   */
  static async fetchSegmentResult(
    cid: number,
    segmentIndex: number,
    aid: number = 0,
    isStale?: () => boolean
  ): Promise<DanmakuSegmentResult> {
    if (cid <= 0 || segmentIndex <= 0) {
      return { ok: false, items: [], statusCode: 0 };
    }
    if (isStale !== undefined && isStale()) {
      return { ok: false, items: [], statusCode: 0 };
    }
    const cacheKey: string = String(cid) + '_' + String(segmentIndex);
    const cached: DanmakuItem[] | null = BiliDanmakuApi.getCachedSegment(cacheKey);
    if (cached !== null) {
      return { ok: true, items: cached, statusCode: 200 };
    }
    await BiliHttp.ensureBuvid();
    if (isStale !== undefined && isStale()) {
      return { ok: false, items: [], statusCode: 0 };
    }

    const baseParams: Record<string, string> = {
      'type': '1',
      'oid': String(cid),
      'segment_index': String(segmentIndex),
      'web_location': '1315873'
    };
    if (aid > 0) {
      baseParams['pid'] = String(Math.floor(aid));
    }

    let lastStatus: number = 0;
    let lastVerdict: DanmakuPayloadVerdict = 'http_error';

    // 1. 首选 WBI 签名接口
    try {
      const signed: Record<string, string> = await BiliHttp.signWbiParams(baseParams);
      if (isStale !== undefined && isStale()) {
        return { ok: false, items: [], statusCode: 0 };
      }
      const wbiUrl: string = BILI_API_BASE + '/x/v2/dm/wbi/web/seg.so?' + BiliHttp.buildQuery(signed);
      const attempt1 = await BiliDanmakuApi.tryFetchAndDecodeSegment(wbiUrl, cacheKey, undefined, isStale);
      if (attempt1.done) {
        return attempt1.result;
      }
      lastStatus = attempt1.statusCode > 0 ? attempt1.statusCode : lastStatus;
      lastVerdict = attempt1.verdict;
    } catch (_we) {
    }

    if (isStale !== undefined && isStale()) {
      return { ok: false, items: [], statusCode: 0 };
    }

    // 2. 若命中 WBI 风控/失效，强制刷新 WBI 密钥后真正重试 WBI 接口
    if (shouldRetryDanmakuWithWbiRefresh(lastStatus, lastVerdict)) {
      try {
        await BiliHttp.getWbiMixinKey(true);
        if (isStale !== undefined && isStale()) {
          return { ok: false, items: [], statusCode: 0 };
        }
        const retrySigned: Record<string, string> = await BiliHttp.signWbiParams(baseParams);
        if (isStale !== undefined && isStale()) {
          return { ok: false, items: [], statusCode: 0 };
        }
        const retryWbiUrl: string = BILI_API_BASE + '/x/v2/dm/wbi/web/seg.so?' + BiliHttp.buildQuery(retrySigned);
        const attempt2 = await BiliDanmakuApi.tryFetchAndDecodeSegment(retryWbiUrl, cacheKey, undefined, isStale);
        if (attempt2.done) {
          return attempt2.result;
        }
        lastStatus = attempt2.statusCode > 0 ? attempt2.statusCode : lastStatus;
        lastVerdict = attempt2.verdict;
      } catch (_re) {
      }
    }

    if (isStale !== undefined && isStale()) {
      return { ok: false, items: [], statusCode: 0 };
    }

    // 3. 回退传统 seg.so 接口
    const legacyUrl: string = BILI_API_BASE + '/x/v2/dm/web/seg.so?type=1&oid=' +
      String(cid) + (aid > 0 ? ('&pid=' + String(Math.floor(aid))) : '') +
      '&segment_index=' + String(segmentIndex);
    try {
      const attempt3 = await BiliDanmakuApi.tryFetchAndDecodeSegment(legacyUrl, cacheKey, undefined, isStale);
      if (attempt3.done) {
        return attempt3.result;
      }
      lastStatus = attempt3.statusCode > 0 ? attempt3.statusCode : lastStatus;
      lastVerdict = attempt3.verdict;
    } catch (_le) {
    }

    if (isStale !== undefined && isStale()) {
      return { ok: false, items: [], statusCode: 0 };
    }

    // 4. 登录态风控保底：剥离登录 Cookie，仅以 buvid3/buvid4 游客态走 WBI 拉取一次
    if (shouldAttemptGuestDanmakuFallback(BiliHttp.hasLoginCookie(), lastStatus, lastVerdict)) {
      try {
        const guestSigned: Record<string, string> = await BiliHttp.signWbiParams(baseParams);
        if (isStale !== undefined && isStale()) {
          return { ok: false, items: [], statusCode: 0 };
        }
        const guestWbiUrl: string = BILI_API_BASE + '/x/v2/dm/wbi/web/seg.so?' + BiliHttp.buildQuery(guestSigned);
        const attempt4 = await BiliDanmakuApi.tryFetchAndDecodeSegment(
          guestWbiUrl,
          cacheKey,
          { '__guest__': '1' },
          isStale
        );
        if (attempt4.done) {
          return attempt4.result;
        }
        lastStatus = attempt4.statusCode > 0 ? attempt4.statusCode : lastStatus;
        lastVerdict = attempt4.verdict;
      } catch (_ge) {
      }
    }

    DiagLog.record('DM', 'seg_fail cid=' + String(cid) + ' seg=' + String(segmentIndex) +
      ' http=' + String(lastStatus) + ' verdict=' + lastVerdict);
    return { ok: false, items: [], statusCode: lastStatus };
  }

  /** 拉取指定分片（每片 6 分钟，segmentIndex 从 1 开始）并分片异步解码 */
  static async fetchSegment(cid: number, segmentIndex: number, aid: number = 0): Promise<DanmakuItem[]> {
    const res: DanmakuSegmentResult = await BiliDanmakuApi.fetchSegmentResult(cid, segmentIndex, aid);
    return res.items;
  }

  /** 批量查询弹幕点赞数与当前登录用户是否已点赞（/x/v2/dm/thumbup/stats） */
  static async fetchDanmakuLikeStats(cid: number, dmIds: string[]): Promise<Map<string, DanmakuLikeStat>> {
    const out: Map<string, DanmakuLikeStat> = new Map<string, DanmakuLikeStat>();
    if (cid <= 0 || dmIds.length === 0) {
      return out;
    }
    const validIds: string[] = [];
    const seen: Set<string> = new Set<string>();
    for (let i = 0; i < dmIds.length && validIds.length < 50; i++) {
      const id: string = dmIds[i].trim();
      if (BiliDanmakuApi.isRealDanmakuId(id) && !seen.has(id)) {
        seen.add(id);
        validIds.push(id);
      }
    }
    if (validIds.length === 0) {
      return out;
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/v2/dm/thumbup/stats',
      {
        'oid': String(cid),
        'ids': validIds.join(',')
      }
    );
    if (!res.ok || res.raw === null) {
      return out;
    }
    const dataObj = res.raw['data'] as Record<string, Object> | undefined;
    if (dataObj === undefined || dataObj === null || typeof dataObj !== 'object') {
      return out;
    }
    const keys: string[] = Object.keys(dataObj);
    for (let i = 0; i < keys.length; i++) {
      const k: string = keys[i];
      const entry = dataObj[k] as Record<string, Object> | undefined;
      if (entry === undefined || entry === null || typeof entry !== 'object') {
        continue;
      }
      const likesNum: number = Number(entry['likes'] ?? 0);
      const userLikeNum: number = Number(entry['user_like'] ?? 0);
      const idKey: string = typeof entry['id_str'] === 'string' && String(entry['id_str']) !== ''
        ? String(entry['id_str'])
        : k;
      out.set(idKey, {
        likes: Number.isFinite(likesNum) && likesNum > 0 ? Math.floor(likesNum) : 0,
        userLike: userLikeNum === 1
      });
    }
    return out;
  }

  /** 给视频弹幕点赞或取消点赞（/x/v2/dm/thumbup/add：op=1 点赞，op=2 取消点赞） */
  static async thumbupDanmaku(cid: number, dmId: string, like: boolean): Promise<DanmakuThumbupResult> {
    if (!BiliHttp.hasLoginCookie()) {
      return { ok: false, code: -101, message: '请先登录 B 站账号后再点赞弹幕' };
    }
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return { ok: false, code: -111, message: '登录凭证已失效，请重新登录' };
    }
    const cleanId: string = dmId.trim();
    if (cid <= 0 || !BiliDanmakuApi.isRealDanmakuId(cleanId)) {
      return { ok: false, code: -400, message: '该弹幕暂不支持点赞' };
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v2/dm/thumbup/add',
      {
        'oid': String(cid),
        'dmid': cleanId,
        'op': like ? '1' : '2',
        'platform': 'web_player',
        'csrf': csrf
      }
    );
    if (res.ok || (like && res.code === 65006) || (!like && res.code === 65004)) {
      return { ok: true, code: res.code, message: '' };
    }
    let msg: string = res.message;
    if (res.code === -101) {
      msg = '请先登录 B 站账号后再点赞弹幕';
    } else if (res.code === -111) {
      msg = '登录校验失败，请重新登录';
    } else if (res.code === 36106) {
      msg = '该弹幕已被删除';
    } else if (res.code === 36805) {
      msg = '当前视频暂不支持弹幕点赞';
    } else if (msg === '') {
      msg = like ? '弹幕点赞失败，请稍后重试' : '取消弹幕点赞失败，请稍后重试';
    }
    return { ok: false, code: res.code, message: msg };
  }

  static async sendDanmakuWithId(
    bvid: string,
    cid: number,
    msg: string,
    progressMs: number,
    mode: number = 1,
    color: number = 16777215,
    fontSize: number = 25
  ): Promise<DanmakuSendResult> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || bvid === '' || cid <= 0 || msg.trim() === '') {
      return { ok: false, dmidStr: '' };
    }
    const cleanMode: number = (mode === 4 || mode === 5) ? mode : 1;
    const cleanFont: number = fontSize === 18 ? 18 : 25;
    const cleanColor: number = Number.isFinite(color) && color >= 0 ? (Math.floor(color) & 0xffffff) : 16777215;
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v2/dm/post',
      {
        'type': '1',
        'oid': String(cid),
        'msg': msg.trim(),
        'bvid': bvid,
        'progress': String(Math.max(0, Math.floor(progressMs))),
        'color': String(cleanColor),
        'fontsize': String(cleanFont),
        'mode': String(cleanMode),
        'pool': '0',
        'rnd': String(Date.now() * 1000),
        'csrf': csrf
      }
    );
    let dmidStr: string = '';
    if (res.ok && res.raw !== null) {
      const dataObj = res.raw['data'] as Record<string, Object> | undefined;
      if (dataObj !== undefined && dataObj !== null) {
        const rawStr: string = String(dataObj['dmid_str'] ?? '');
        if (BiliDanmakuApi.isRealDanmakuId(rawStr)) {
          dmidStr = rawStr;
        }
      }
    }
    return { ok: res.ok, dmidStr: dmidStr };
  }

  static async sendDanmaku(
    bvid: string,
    cid: number,
    msg: string,
    progressMs: number,
    mode: number = 1,
    color: number = 16777215,
    fontSize: number = 25
  ): Promise<boolean> {
    const res: DanmakuSendResult = await BiliDanmakuApi.sendDanmakuWithId(
      bvid, cid, msg, progressMs, mode, color, fontSize
    );
    return res.ok;
  }

  /**
   * PiliNara 本地高斯核高能弹幕密度曲线生成器：
   * 当 B 站官方高能进度条接口缺失数据时，按已加载弹幕的时间戳分布做平滑高斯核密度估计。
   */
  static computeGaussianHighEnergy(danmakus: DanmakuItem[], durationSec: number): VideoHighEnergy | null {
    if (danmakus.length < 8 || durationSec <= 5) {
      return null;
    }
    const bins: number = Math.max(32, Math.min(80, Math.round(durationSec / 6)));
    const stepSec: number = durationSec / bins;
    const rawCounts: number[] = [];
    for (let i = 0; i < bins; i++) {
      rawCounts.push(0);
    }
    for (let i = 0; i < danmakus.length; i++) {
      const sec: number = danmakus[i].progressMs / 1000;
      if (sec >= 0 && sec <= durationSec) {
        const idx: number = Math.min(bins - 1, Math.floor(sec / stepSec));
        rawCounts[idx] += 1;
      }
    }
    // 高斯核平滑（sigma = 1.6 bins，半宽 radius = 4）
    const sigma: number = 1.6;
    const radius: number = 4;
    const weights: number[] = [];
    for (let k = -radius; k <= radius; k++) {
      weights.push(Math.exp(-(k * k) / (2 * sigma * sigma)));
    }
    const smoothed: number[] = [];
    let maxVal: number = 0;
    for (let i = 0; i < bins; i++) {
      let acc: number = 0;
      let wSum: number = 0;
      for (let k = -radius; k <= radius; k++) {
        const j: number = i + k;
        if (j >= 0 && j < bins) {
          const w: number = weights[k + radius];
          acc += rawCounts[j] * w;
          wSum += w;
        }
      }
      const v: number = wSum > 0 ? (acc / wSum) : 0;
      smoothed.push(v);
      if (v > maxVal) {
        maxVal = v;
      }
    }
    if (maxVal <= 0) {
      return null;
    }
    const events: number[] = [];
    for (let i = 0; i < smoothed.length; i++) {
      const norm: number = Math.max(0, Math.min(1, smoothed[i] / maxVal));
      events.push(Math.round(norm * 1000) / 1000);
    }
    return { stepSec: stepSec, events: events, source: 'gaussian', durationSec: durationSec };
  }
}
