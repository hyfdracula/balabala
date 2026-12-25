import { util } from '@kit.ArkTS';
import { BusinessError, zlib } from '@kit.BasicServicesKit';
import { webSocket } from '@kit.NetworkKit';
import { DiagLog } from '../../common/DiagLog';
import { Format } from '../../common/Format';
import { LiveDanmakuEmote, LiveDanmakuMsg, LiveSuperChatMsg } from '../../common/Types';
import { BILI_API_BASE, BILI_LIVE_BASE, BILI_WEB_UA, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import {
  computeLiveWsReconnectDelayMs,
  LIVE_WS_MAX_RETRIES,
  shouldLiveWsRefreshTokenOnReconnect
} from '../danmaku/DanmakuResilienceRules';
import { LiveEmoteApi } from './LiveEmoteApi';
import { parseLiveWsDanmakuPayload, ParsedLiveWsEmoteData, resolveLiveSenderUid } from './LiveEmoteProtocol';

function asObj(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== null && v !== undefined && typeof v === 'object' && !Array.isArray(v)) {
    return v as Record<string, Object>;
  }
  return null;
}

function asStr(v: Object | undefined | null): string {
  if (v === null || v === undefined) {
    return '';
  }
  return String(v);
}

function asNum(v: Object | undefined | null, fallback: number = 0): number {
  if (typeof v === 'number' && Number.isFinite(v)) {
    return v;
  }
  if (typeof v === 'string' && v.trim() !== '') {
    const n: number = Number(v);
    if (Number.isFinite(n)) {
      return n;
    }
  }
  return fallback;
}

// ===================== 纯 ArkTS RFC 1950 / 1951 Zlib 解压兜底 =====================

const CL_ORDER: number[] = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15];
const LEN_BASE: number[] = [
  3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
  35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258
];
const LEN_EXTRA: number[] = [
  0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
  3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0
];
const DIST_BASE: number[] = [
  1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193,
  257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145,
  8193, 12289, 16385, 24577
];
const DIST_EXTRA: number[] = [
  0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
  7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13
];

class HuffTable {
  counts: Int32Array;
  symbols: Int32Array;
  maxBits: number;

  constructor(counts: Int32Array, symbols: Int32Array, maxBits: number) {
    this.counts = counts;
    this.symbols = symbols;
    this.maxBits = maxBits;
  }
}

function buildHuffTable(lengths: Int32Array, count: number): HuffTable | null {
  const counts: Int32Array = new Int32Array(16);
  let maxBits: number = 0;
  for (let i = 0; i < count; i++) {
    const l: number = lengths[i];
    if (l < 0 || l > 15) {
      return null;
    }
    if (l > 0) {
      counts[l] += 1;
      if (l > maxBits) {
        maxBits = l;
      }
    }
  }
  const offsets: Int32Array = new Int32Array(16);
  let sum: number = 0;
  for (let b = 1; b <= 15; b++) {
    offsets[b] = sum;
    sum += counts[b];
  }
  const symbols: Int32Array = new Int32Array(Math.max(1, sum));
  for (let i = 0; i < count; i++) {
    const l: number = lengths[i];
    if (l > 0) {
      symbols[offsets[l]] = i;
      offsets[l] += 1;
    }
  }
  return new HuffTable(counts, symbols, maxBits);
}

class BitReader {
  private src: Uint8Array;
  private bytePos: number;
  private bitBuf: number = 0;
  private bitCnt: number = 0;

  constructor(src: Uint8Array, startOffset: number) {
    this.src = src;
    this.bytePos = startOffset;
  }

  readBits(n: number): number {
    while (this.bitCnt < n) {
      if (this.bytePos >= this.src.byteLength) {
        return -1;
      }
      this.bitBuf |= (this.src[this.bytePos++] << this.bitCnt);
      this.bitCnt += 8;
    }
    const val: number = this.bitBuf & ((1 << n) - 1);
    this.bitBuf >>>= n;
    this.bitCnt -= n;
    return val;
  }

  alignByte(): void {
    const drop: number = this.bitCnt & 7;
    if (drop > 0) {
      this.bitBuf >>>= drop;
      this.bitCnt -= drop;
    }
  }

  readByteAligned(): number {
    if (this.bitCnt >= 8) {
      const v: number = this.bitBuf & 0xff;
      this.bitBuf >>>= 8;
      this.bitCnt -= 8;
      return v;
    }
    if (this.bytePos >= this.src.byteLength) {
      return -1;
    }
    return this.src[this.bytePos++];
  }

  decodeHuff(tbl: HuffTable): number {
    let code: number = 0;
    let first: number = 0;
    let index: number = 0;
    for (let len = 1; len <= tbl.maxBits; len++) {
      const bit: number = this.readBits(1);
      if (bit < 0) {
        return -1;
      }
      code |= bit;
      const cnt: number = tbl.counts[len];
      if (code - cnt < first) {
        return tbl.symbols[index + (code - first)];
      }
      index += cnt;
      first = (first + cnt) << 1;
      code <<= 1;
    }
    return -1;
  }
}

let cachedFixedLitTbl: HuffTable | null = null;
let cachedFixedDistTbl: HuffTable | null = null;

function getFixedLitTable(): HuffTable {
  if (cachedFixedLitTbl === null) {
    const lens: Int32Array = new Int32Array(288);
    for (let i = 0; i <= 143; i++) {
      lens[i] = 8;
    }
    for (let i = 144; i <= 255; i++) {
      lens[i] = 9;
    }
    for (let i = 256; i <= 279; i++) {
      lens[i] = 7;
    }
    for (let i = 280; i <= 287; i++) {
      lens[i] = 8;
    }
    cachedFixedLitTbl = buildHuffTable(lens, 288)!;
  }
  return cachedFixedLitTbl;
}

function getFixedDistTable(): HuffTable {
  if (cachedFixedDistTbl === null) {
    const lens: Int32Array = new Int32Array(32);
    for (let i = 0; i < 32; i++) {
      lens[i] = 5;
    }
    cachedFixedDistTbl = buildHuffTable(lens, 32)!;
  }
  return cachedFixedDistTbl;
}

/** 零依赖纯 ArkTS RFC 1950 (zlib) + RFC 1951 (DEFLATE) 解压实现（作为原生 zlib 失败时的可靠兜底） */
export function inflateZlibPure(srcBuf: ArrayBuffer): ArrayBuffer | null {
  const src: Uint8Array = new Uint8Array(srcBuf);
  if (src.byteLength < 6) {
    return null;
  }
  const cmf: number = src[0];
  const flg: number = src[1];
  if ((cmf & 0x0f) !== 8 || ((cmf * 256 + flg) % 31) !== 0) {
    return null;
  }
  let startOff: number = 2;
  if ((flg & 0x20) !== 0) {
    startOff = 6;
    if (src.byteLength < 10) {
      return null;
    }
  }
  const reader: BitReader = new BitReader(src, startOff);
  let outCap: number = Math.max(4096, src.byteLength * 4);
  let out: Uint8Array = new Uint8Array(outCap);
  let outLen: number = 0;
  const maxOut: number = 4 * 1024 * 1024;

  const ensureCap = (extra: number): boolean => {
    const need: number = outLen + extra;
    if (need > maxOut) {
      return false;
    }
    if (need <= outCap) {
      return true;
    }
    let nextCap: number = outCap;
    while (nextCap < need) {
      nextCap = Math.min(maxOut, nextCap * 2);
    }
    const next: Uint8Array = new Uint8Array(nextCap);
    next.set(out.subarray(0, outLen), 0);
    out = next;
    outCap = nextCap;
    return true;
  };

  let bfinal: number = 0;
  while (bfinal === 0) {
    bfinal = reader.readBits(1);
    const btype: number = reader.readBits(2);
    if (bfinal < 0 || btype < 0 || btype === 3) {
      return null;
    }
    if (btype === 0) {
      reader.alignByte();
      const b0: number = reader.readByteAligned();
      const b1: number = reader.readByteAligned();
      const b2: number = reader.readByteAligned();
      const b3: number = reader.readByteAligned();
      if (b0 < 0 || b1 < 0 || b2 < 0 || b3 < 0) {
        return null;
      }
      const len: number = b0 | (b1 << 8);
      const nlen: number = b2 | (b3 << 8);
      if ((len ^ 0xffff) !== nlen) {
        return null;
      }
      if (!ensureCap(len)) {
        return null;
      }
      for (let i = 0; i < len; i++) {
        const v: number = reader.readByteAligned();
        if (v < 0) {
          return null;
        }
        out[outLen++] = v;
      }
    } else {
      let litTbl: HuffTable | null = null;
      let distTbl: HuffTable | null = null;
      if (btype === 1) {
        litTbl = getFixedLitTable();
        distTbl = getFixedDistTable();
      } else {
        const hlit: number = reader.readBits(5) + 257;
        const hdist: number = reader.readBits(5) + 1;
        const hclen: number = reader.readBits(4) + 4;
        if (hlit > 286 || hdist > 30 || hclen > 19) {
          return null;
        }
        const clLens: Int32Array = new Int32Array(19);
        for (let i = 0; i < hclen; i++) {
          const v: number = reader.readBits(3);
          if (v < 0) {
            return null;
          }
          clLens[CL_ORDER[i]] = v;
        }
        const clTbl: HuffTable | null = buildHuffTable(clLens, 19);
        if (clTbl === null) {
          return null;
        }
        const totalLens: number = hlit + hdist;
        const allLens: Int32Array = new Int32Array(totalLens);
        let idx: number = 0;
        while (idx < totalLens) {
          const sym: number = reader.decodeHuff(clTbl);
          if (sym < 0) {
            return null;
          }
          if (sym < 16) {
            allLens[idx++] = sym;
          } else if (sym === 16) {
            if (idx === 0) {
              return null;
            }
            const rep: number = reader.readBits(2) + 3;
            const prev: number = allLens[idx - 1];
            if (idx + rep > totalLens) {
              return null;
            }
            for (let r = 0; r < rep; r++) {
              allLens[idx++] = prev;
            }
          } else if (sym === 17) {
            const rep: number = reader.readBits(3) + 3;
            if (idx + rep > totalLens) {
              return null;
            }
            for (let r = 0; r < rep; r++) {
              allLens[idx++] = 0;
            }
          } else if (sym === 18) {
            const rep: number = reader.readBits(7) + 11;
            if (idx + rep > totalLens) {
              return null;
            }
            for (let r = 0; r < rep; r++) {
              allLens[idx++] = 0;
            }
          } else {
            return null;
          }
        }
        litTbl = buildHuffTable(allLens, hlit);
        const distSlice: Int32Array = new Int32Array(hdist);
        for (let i = 0; i < hdist; i++) {
          distSlice[i] = allLens[hlit + i];
        }
        distTbl = buildHuffTable(distSlice, hdist);
        if (litTbl === null || distTbl === null) {
          return null;
        }
      }

      while (true) {
        const sym: number = reader.decodeHuff(litTbl);
        if (sym < 0) {
          return null;
        }
        if (sym < 256) {
          if (!ensureCap(1)) {
            return null;
          }
          out[outLen++] = sym;
        } else if (sym === 256) {
          break;
        } else {
          const lenIdx: number = sym - 257;
          if (lenIdx < 0 || lenIdx >= LEN_BASE.length) {
            return null;
          }
          const lenExtraBits: number = LEN_EXTRA[lenIdx];
          const lenExtra: number = lenExtraBits > 0 ? reader.readBits(lenExtraBits) : 0;
          if (lenExtra < 0) {
            return null;
          }
          const copyLen: number = LEN_BASE[lenIdx] + lenExtra;
          const distSym: number = reader.decodeHuff(distTbl);
          if (distSym < 0 || distSym >= DIST_BASE.length) {
            return null;
          }
          const distExtraBits: number = DIST_EXTRA[distSym];
          const distExtra: number = distExtraBits > 0 ? reader.readBits(distExtraBits) : 0;
          if (distExtra < 0) {
            return null;
          }
          const dist: number = DIST_BASE[distSym] + distExtra;
          if (dist <= 0 || dist > outLen) {
            return null;
          }
          if (!ensureCap(copyLen)) {
            return null;
          }
          for (let c = 0; c < copyLen; c++) {
            out[outLen] = out[outLen - dist];
            outLen += 1;
          }
        }
      }
    }
  }
  return out.buffer.slice(0, outLen);
}

// ===================== B 站直播间实时 WebSocket 客户端 =====================

export interface LiveWsCallbacks {
  onDanmaku: (msg: LiveDanmakuMsg) => void;
  onSuperChat: (sc: LiveSuperChatMsg) => void;
  onPopularity: (pop: number) => void;
  onStatus?: (connected: boolean, info: string) => void;
  onRoomResolved?: (realRoomId: number) => void;
}

interface LiveAuthBody {
  uid: number;
  roomid: number;
  protover: number;
  buvid: string;
  platform: string;
  type: number;
  key: string;
}

interface LiveDanmuServerInfo {
  token: string;
  hosts: string[];
  uid: number;
}

/**
 * 哔哩哔哩直播间实时 WebSocket 客户端（对齐 PiliNara 直播协议栈）：
 * - 先通过 `/room/v1/Room/room_init` 解析短号 -> 真实房间号，避免短号进房零弹幕；
 * - 拉取 `/xlive/web-room/v1/index/getDanmuInfo`（带 live Referer 与 WBI 自动刷新重试，登录失效自动降级游客态）；
 * - 关闭系统 WebSocket 默认 30s Ping/Pong 检测（`pingInterval: 0`），改由 B 站协议 op=2 鉴权即刻心跳 + 30s 保活；
 * - 校验 op=8 进房回执并支持多 host 轮询与断线自动重连；
 * - 三级 zlib 解压（原生 uncompress 校验 ReturnStatus -> 原生流式 inflate -> 纯 ArkTS RFC 1950/1951 兜底）；
 * - 实时解析 `DANMU_MSG`、`SUPER_CHAT_MESSAGE`、`WATCHED_CHANGE` / `ONLINE_RANK_COUNT` 与在线人气。
 */
export class LiveWsClient {
  private ws: webSocket.WebSocket | null = null;
  private hbTimer: number = -1;
  private reconnectTimer: number = -1;
  private closed: boolean = false;
  private connectGen: number = 0;
  private realRoomId: number = 0;
  private serverInfo: LiveDanmuServerInfo | null = null;
  private serverInfoFetchedAt: number = 0;
  private hostIdx: number = 0;
  private retryCount: number = 0;
  private authAcked: boolean = false;
  private connecting: boolean = false;
  private guestFallbackTried: boolean = false;
  private cb: LiveWsCallbacks;
  private decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
  private encoder: util.TextEncoder = new util.TextEncoder();
  private nativeZip: zlib.Zip | null = null;
  private seqCounter: number = 0;

  constructor(cb: LiveWsCallbacks) {
    this.cb = cb;
  }

  isConnectedOrConnecting(): boolean {
    if (this.closed) {
      return false;
    }
    return this.connecting || this.reconnectTimer >= 0 || (this.ws !== null && this.authAcked);
  }

  async connect(roomId: number): Promise<void> {
    this.disconnect();
    this.closed = false;
    this.connecting = true;
    this.connectGen += 1;
    const gen: number = this.connectGen;
    this.retryCount = 0;
    this.hostIdx = 0;
    this.guestFallbackTried = false;
    if (roomId <= 0) {
      this.connecting = false;
      return;
    }

    const resolvedId: number = await this.resolveRealRoomId(roomId);
    if (this.closed || gen !== this.connectGen) {
      return;
    }
    this.realRoomId = resolvedId;
    if (this.cb.onRoomResolved !== undefined) {
      this.cb.onRoomResolved(resolvedId);
    }

    const info: LiveDanmuServerInfo | null = await this.fetchDanmuServerInfo(resolvedId, false);
    if (this.closed || gen !== this.connectGen) {
      return;
    }
    if (info === null || info.token === '') {
      this.connecting = false;
      DiagLog.record('LIVE_WS', 'getDanmuInfo failed room=' + String(resolvedId));
      if (this.cb.onStatus !== undefined) {
        this.cb.onStatus(false, '弹幕鉴权失败，点此重试');
      }
      return;
    }
    this.serverInfo = info;
    this.serverInfoFetchedAt = Date.now();
    await this.openSocket(gen);
  }

  private async resolveRealRoomId(rawRoomId: number): Promise<number> {
    try {
      const res: HttpJsonResult = await BiliHttp.getJson(
        BILI_LIVE_BASE + '/room/v1/Room/room_init',
        { 'id': String(rawRoomId) },
        { 'referer': 'https://live.bilibili.com/' + String(rawRoomId) }
      );
      if (res.ok && res.raw !== null) {
        const d: Record<string, Object> | null = asObj(res.raw['data']);
        if (d !== null) {
          const rid: number = asNum(d['room_id']);
          if (rid > 0) {
            return rid;
          }
        }
      }
    } catch (_e) {
    }
    return rawRoomId;
  }

  private async resolveAuthUid(): Promise<number> {
    if (!BiliHttp.hasLoginCookie()) {
      return 0;
    }
    let mid: number = BiliHttp.cookieMid();
    if (mid > 0) {
      return mid;
    }
    try {
      const navRes: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/x/web-interface/nav');
      if (navRes.ok && navRes.raw !== null) {
        const d: Record<string, Object> | null = asObj(navRes.raw['data']);
        if (d !== null && d['isLogin'] === true) {
          const navMid: number = asNum(d['mid']);
          if (navMid > 0) {
            BiliHttp.setCookiePair('DedeUserID', String(Math.floor(navMid)));
            return Math.floor(navMid);
          }
        }
      }
    } catch (_e) {
    }
    return 0;
  }

  private async fetchDanmuServerInfo(roomId: number, forceGuest: boolean): Promise<LiveDanmuServerInfo | null> {
    await BiliHttp.ensureBuvid();
    let uid: number = forceGuest ? 0 : await this.resolveAuthUid();
    const useGuest: boolean = forceGuest || uid <= 0;
    if (useGuest) {
      uid = 0;
    }
    const headers: Record<string, string> = {
      'referer': 'https://live.bilibili.com/' + String(roomId),
      'origin': 'https://live.bilibili.com'
    };
    if (useGuest) {
      headers['__guest__'] = '1';
    }
    let res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_LIVE_BASE + '/xlive/web-room/v1/index/getDanmuInfo',
      { 'id': String(roomId), 'type': '0', 'web_location': '444.8' },
      headers
    );
    // 若带登录态拉取失败（如 SESSDATA 过期导致鉴权异常），自动无缝降级游客态拉取弹幕 token
    if ((!res.ok || res.raw === null) && !useGuest) {
      uid = 0;
      res = await BiliHttp.getWbiJson(
        BILI_LIVE_BASE + '/xlive/web-room/v1/index/getDanmuInfo',
        { 'id': String(roomId), 'type': '0', 'web_location': '444.8' },
        {
          'referer': 'https://live.bilibili.com/' + String(roomId),
          'origin': 'https://live.bilibili.com',
          '__guest__': '1'
        }
      );
    }
    if (!res.ok || res.raw === null) {
      return null;
    }
    const d: Record<string, Object> | null = asObj(res.raw['data']);
    if (d === null) {
      return null;
    }
    const token: string = asStr(d['token']);
    const urls: string[] = [];
    const hosts = d['host_list'];
    if (Array.isArray(hosts)) {
      for (let i = 0; i < hosts.length; i++) {
        const item: Record<string, Object> | null = asObj(hosts[i] as Object);
        if (item !== null) {
          const h: string = asStr(item['host']);
          const port: number = asNum(item['wss_port'], 443);
          if (h !== '') {
            urls.push('wss://' + h + ':' + String(port) + '/sub');
          }
        }
      }
    }
    if (urls.length === 0) {
      urls.push('wss://broadcastlv.chat.bilibili.com:443/sub');
    }
    return { token: token, hosts: urls, uid: uid };
  }

  private async openSocket(gen: number): Promise<void> {
    if (this.closed || gen !== this.connectGen || this.serverInfo === null) {
      return;
    }
    this.closeSocketOnly();
    this.authAcked = false;
    this.connecting = true;
    const info: LiveDanmuServerInfo = this.serverInfo;
    const wssUrl: string = info.hosts[this.hostIdx % info.hosts.length];

    try {
      const sock: webSocket.WebSocket = webSocket.createWebSocket();
      this.ws = sock;

      sock.on('open', () => {
        if (this.closed || gen !== this.connectGen || this.ws !== sock) {
          return;
        }
        const authBody: LiveAuthBody = {
          uid: info.uid,
          roomid: this.realRoomId,
          protover: 2,
          buvid: BiliHttp.buvid3(),
          platform: 'web',
          type: 2,
          key: info.token
        };
        const authBuf: ArrayBuffer = this.encodePacket(7, JSON.stringify(authBody));
        void sock.send(authBuf);
        this.startHeartbeat();
      });

      sock.on('message', (err: BusinessError, val: string | ArrayBuffer) => {
        if (this.closed || gen !== this.connectGen || this.ws !== sock) {
          return;
        }
        if (err !== undefined && err !== null && err.code !== undefined && err.code !== 0) {
          return;
        }
        if (val instanceof ArrayBuffer) {
          void this.handleBinaryBuffer(val, gen);
        }
      });

      sock.on('close', (_err: BusinessError, res: webSocket.CloseResult) => {
        if (this.ws === sock) {
          this.ws = null;
        }
        this.stopHeartbeat();
        if (!this.closed && gen === this.connectGen) {
          const code: number = res !== undefined && res !== null ? res.code : 0;
          DiagLog.record('LIVE_WS', 'close code=' + String(code) + ' acked=' + String(this.authAcked));
          this.scheduleReconnect(gen, !this.authAcked);
        }
      });

      sock.on('error', (err: BusinessError) => {
        if (this.ws === sock) {
          this.ws = null;
        }
        this.stopHeartbeat();
        if (!this.closed && gen === this.connectGen) {
          const code: number = err !== undefined && err !== null ? err.code : -1;
          DiagLog.record('LIVE_WS', 'error code=' + String(code) + ' acked=' + String(this.authAcked));
          this.scheduleReconnect(gen, !this.authAcked);
        }
      });

      const opts: webSocket.WebSocketRequestOptions = {
        header: {
          'User-Agent': BILI_WEB_UA,
          'Origin': 'https://live.bilibili.com'
        },
        pingInterval: 0
      };
      try {
        await sock.connect(wssUrl, opts);
      } catch (_optErr) {
        await sock.connect(wssUrl);
      }
    } catch (e) {
      DiagLog.record('LIVE_WS', 'connect throw=' + String(e));
      this.scheduleReconnect(gen, true);
    }
  }

  private scheduleReconnect(gen: number, authFailed: boolean): void {
    if (this.closed || gen !== this.connectGen) {
      return;
    }
    this.clearReconnectTimer();
    if (this.retryCount >= LIVE_WS_MAX_RETRIES) {
      this.connecting = false;
      if (this.cb.onStatus !== undefined) {
        this.cb.onStatus(false, '弹幕连接断开，点此重连');
      }
      return;
    }
    this.retryCount += 1;
    this.hostIdx += 1;
    this.connecting = true;
    const needGuestFallback: boolean = authFailed && !this.guestFallbackTried &&
      this.serverInfo !== null && this.serverInfo.uid > 0;
    const needRefreshToken: boolean = needGuestFallback ||
      shouldLiveWsRefreshTokenOnReconnect(authFailed, this.retryCount, Date.now() - this.serverInfoFetchedAt);
    if (this.cb.onStatus !== undefined) {
      this.cb.onStatus(false, '正在重连实时弹幕(' + String(this.retryCount) + ')...');
    }
    const delayMs: number = computeLiveWsReconnectDelayMs(this.retryCount);
    this.reconnectTimer = setTimeout(() => {
      this.reconnectTimer = -1;
      if (this.closed || gen !== this.connectGen) {
        return;
      }
      void (async () => {
        if (needRefreshToken) {
          const useGuest: boolean = needGuestFallback || this.guestFallbackTried;
          if (needGuestFallback) {
            this.guestFallbackTried = true;
          }
          const refreshedInfo: LiveDanmuServerInfo | null = await this.fetchDanmuServerInfo(this.realRoomId, useGuest);
          if (this.closed || gen !== this.connectGen) {
            return;
          }
          if (refreshedInfo !== null && refreshedInfo.token !== '') {
            this.serverInfo = refreshedInfo;
            this.serverInfoFetchedAt = Date.now();
            this.hostIdx = 0;
          }
        }
        await this.openSocket(gen);
      })();
    }, delayMs);
  }

  private clearReconnectTimer(): void {
    if (this.reconnectTimer >= 0) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = -1;
    }
  }

  private closeSocketOnly(): void {
    this.stopHeartbeat();
    if (this.ws !== null) {
      const cur: webSocket.WebSocket = this.ws;
      this.ws = null;
      try {
        void cur.close();
      } catch (_e) {
      }
    }
  }

  disconnect(): void {
    this.closed = true;
    this.connecting = false;
    this.authAcked = false;
    this.connectGen += 1;
    this.clearReconnectTimer();
    this.closeSocketOnly();
  }

  private sendHeartbeatNow(): void {
    if (this.closed || this.ws === null) {
      return;
    }
    try {
      const hb: ArrayBuffer = this.encodePacket(2, '[object Object]');
      void this.ws.send(hb);
    } catch (_e) {
    }
  }

  private startHeartbeat(): void {
    this.stopHeartbeat();
    this.hbTimer = setInterval(() => {
      if (this.closed || this.ws === null) {
        this.stopHeartbeat();
        return;
      }
      this.sendHeartbeatNow();
    }, 30000);
  }

  private stopHeartbeat(): void {
    if (this.hbTimer >= 0) {
      clearInterval(this.hbTimer);
      this.hbTimer = -1;
    }
  }

  private encodePacket(op: number, bodyText: string): ArrayBuffer {
    const bodyBytes: Uint8Array = this.encoder.encodeInto(bodyText);
    const totalLen: number = 16 + bodyBytes.byteLength;
    const buf: ArrayBuffer = new ArrayBuffer(totalLen);
    const view: DataView = new DataView(buf);
    view.setUint32(0, totalLen, false);
    view.setUint16(4, 16, false);
    view.setUint16(6, 1, false);
    view.setUint32(8, op, false);
    view.setUint32(12, 1, false);
    const outBytes: Uint8Array = new Uint8Array(buf);
    outBytes.set(bodyBytes, 16);
    return buf;
  }

  private async handleBinaryBuffer(buf: ArrayBuffer, gen: number): Promise<void> {
    if (this.closed || gen !== this.connectGen) {
      return;
    }
    const bytes: Uint8Array = new Uint8Array(buf);
    const view: DataView = new DataView(buf);
    let offset: number = 0;
    while (offset + 16 <= bytes.byteLength) {
      const packetLen: number = view.getUint32(offset, false);
      const headerLen: number = view.getUint16(offset + 4, false);
      const protoVer: number = view.getUint16(offset + 6, false);
      const op: number = view.getUint32(offset + 8, false);
      if (packetLen < 16 || headerLen < 16 || offset + packetLen > bytes.byteLength) {
        break;
      }
      const bodyStart: number = offset + headerLen;
      const bodyEnd: number = offset + packetLen;
      if (op === 8) {
        let authCode: number = 0;
        if (bodyEnd > bodyStart) {
          try {
            const ackText: string = this.decoder.decodeToString(bytes.slice(bodyStart, bodyEnd));
            const ackObj: Record<string, Object> = JSON.parse(ackText) as Record<string, Object>;
            authCode = asNum(ackObj['code'], 0);
          } catch (_e) {
          }
        }
        if (authCode === 0) {
          this.authAcked = true;
          this.connecting = false;
          this.retryCount = 0;
          this.sendHeartbeatNow();
          if (this.cb.onStatus !== undefined) {
            this.cb.onStatus(true, '直播弹幕已连接');
          }
        } else {
          DiagLog.record('LIVE_WS', 'auth rejected code=' + String(authCode));
          this.closeSocketOnly();
          this.scheduleReconnect(gen, true);
          return;
        }
      } else if (op === 3 && bodyEnd - bodyStart >= 4) {
        const pop: number = view.getUint32(bodyStart, false);
        if (pop > 1) {
          this.cb.onPopularity(pop);
        }
      } else if (op === 5 && bodyEnd > bodyStart) {
        if (protoVer === 0) {
          const slice: Uint8Array = bytes.slice(bodyStart, bodyEnd);
          this.parseCommandJson(this.decoder.decodeToString(slice));
        } else if (protoVer === 2) {
          const compressed: ArrayBuffer = buf.slice(bodyStart, bodyEnd);
          const inflated: ArrayBuffer | null = await this.zlibInflate(compressed);
          if (this.closed || gen !== this.connectGen) {
            return;
          }
          if (inflated !== null) {
            await this.handleBinaryBuffer(inflated, gen);
          }
        }
      }
      offset += packetLen;
    }
  }

  private async zlibInflate(src: ArrayBuffer): Promise<ArrayBuffer | null> {
    // 1. 优先复用鸿蒙原生 zlib.Zip 实例执行 uncompress，避免高频直播弹幕帧反复创建底层对象并严格校验 ReturnStatus.OK
    try {
      if (this.nativeZip === null) {
        this.nativeZip = zlib.createZipSync();
      }
      const zipInst: zlib.Zip = this.nativeZip;
      const capacities: number[] = [Math.max(16384, src.byteLength * 10), 131072, 524288];
      for (let i = 0; i < capacities.length; i++) {
        try {
          const dest: ArrayBuffer = new ArrayBuffer(capacities[i]);
          const info: zlib.ZipOutputInfo = await zipInst.uncompress(dest, src, src.byteLength);
          if (info.status === zlib.ReturnStatus.OK && info.destLen > 0 && info.destLen <= dest.byteLength) {
            return dest.slice(0, info.destLen);
          }
        } catch (_e) {
        }
      }
    } catch (_e) {
      this.nativeZip = null;
    }

    // 2. 兜底：原生流式 inflateInit / inflate
    const streamRes: ArrayBuffer | null = await this.zlibStreamInflate(src);
    if (streamRes !== null) {
      return streamRes;
    }

    // 3. 终极兜底：纯 ArkTS RFC 1950/1951 解压，零平台依赖
    return inflateZlibPure(src);
  }

  private async zlibStreamInflate(src: ArrayBuffer): Promise<ArrayBuffer | null> {
    let zip: zlib.Zip | null = null;
    const strm: zlib.ZStream = {};
    try {
      zip = zlib.createZipSync();
      const initRet: zlib.ReturnStatus = await zip.inflateInit(strm);
      if (initRet !== zlib.ReturnStatus.OK) {
        return null;
      }
      strm.nextIn = src;
      strm.availableIn = src.byteLength;
      const chunkLen: number = 16384;
      const chunks: Uint8Array[] = [];
      let totalLen: number = 0;
      let status: zlib.ReturnStatus = zlib.ReturnStatus.OK;
      let guard: number = 0;
      while (status !== zlib.ReturnStatus.STREAM_END && guard < 128) {
        guard += 1;
        const outBuf: ArrayBuffer = new ArrayBuffer(chunkLen);
        strm.nextOut = outBuf;
        strm.availableOut = chunkLen;
        status = await zip.inflate(strm, zlib.CompressFlushMode.NO_FLUSH);
        const cur: zlib.ZStream = await zip.getZStream();
        strm.availableIn = cur.availableIn;
        strm.nextIn = cur.nextIn;
        strm.availableOut = cur.availableOut;
        strm.nextOut = cur.nextOut;
        strm.totalIn = cur.totalIn;
        strm.totalOut = cur.totalOut;
        const availOut: number = strm.availableOut ?? chunkLen;
        const have: number = chunkLen - availOut;
        if (have > 0) {
          chunks.push(new Uint8Array(outBuf.slice(0, have)));
          totalLen += have;
        }
        if (status !== zlib.ReturnStatus.OK && status !== zlib.ReturnStatus.STREAM_END) {
          break;
        }
        if (have === 0 && (strm.availableIn ?? 0) === 0) {
          break;
        }
      }
      if (totalLen > 0) {
        const merged: ArrayBuffer = new ArrayBuffer(totalLen);
        const dst: Uint8Array = new Uint8Array(merged);
        let pos: number = 0;
        for (let i = 0; i < chunks.length; i++) {
          dst.set(chunks[i], pos);
          pos += chunks[i].byteLength;
        }
        return merged;
      }
    } catch (_e) {
    } finally {
      if (zip !== null) {
        try {
          await zip.inflateEnd(strm);
        } catch (_ee) {
        }
      }
    }
    return null;
  }

  private parseCommandJson(rawText: string): void {
    if (rawText === '') {
      return;
    }
    try {
      const obj: Record<string, Object> = JSON.parse(rawText) as Record<string, Object>;
      const cmd: string = asStr(obj['cmd']);
      if (cmd.startsWith('DANMU_MSG')) {
        const infoRaw: Object | undefined = obj['info'];
        if (!Array.isArray(infoRaw) || (infoRaw as Object[]).length < 4) {
          return;
        }
        const info: Object[] = infoRaw as Object[];
        const emoteData: ParsedLiveWsEmoteData = parseLiveWsDanmakuPayload(
          info,
          (unique: string): LiveDanmakuEmote | undefined => LiveEmoteApi.lookupRoomSticker(this.realRoomId, unique)
        );
        let content: string = asStr(info[1]);
        if (content === '' && emoteData.sticker !== undefined) {
          content = emoteData.sticker.emoji;
        }
        if (content === '' && emoteData.sticker === undefined) {
          return;
        }
        let colorHex: string = '#FFFFFF';
        let dmMode: number = 1;
        let dmFontSize: number = 25;
        const metaRaw: Object = info[0];
        if (Array.isArray(metaRaw) && (metaRaw as Object[]).length >= 4) {
          const metaArr: Object[] = metaRaw as Object[];
          const rawMode: number = asNum(metaArr[1], 1);
          if (rawMode === 4 || rawMode === 5) {
            dmMode = rawMode;
          }
          const rawFs: number = asNum(metaArr[2], 25);
          if (rawFs > 0) {
            dmFontSize = rawFs;
          }
          const decColor: number = asNum(metaArr[3], 16777215);
          if (decColor > 0) {
            const hex: string = decColor.toString(16);
            colorHex = '#' + ('000000' + hex).slice(-6).toUpperCase();
          }
        }
        let uid: number = 0;
        let uname: string = '观众';
        const userRaw: Object = info[2];
        if (Array.isArray(userRaw) && (userRaw as Object[]).length >= 2) {
          const userArr: Object[] = userRaw as Object[];
          uid = asNum(userArr[0]);
          const parsedName: string = asStr(userArr[1]);
          if (parsedName !== '') {
            uname = parsedName;
          }
        }
        uid = resolveLiveSenderUid(uid, emoteData.fallbackUid);
        if ((uname === '观众' || uname === '') && emoteData.fallbackUname !== '') {
          uname = emoteData.fallbackUname;
        }
        const faceUrl: string = emoteData.fallbackFace !== '' ? Format.imgUrl(emoteData.fallbackFace, 100) : '';
        let medalLevel: number = 0;
        let medalName: string = '';
        const medalRaw: Object = info[3];
        if (Array.isArray(medalRaw) && (medalRaw as Object[]).length >= 2) {
          const medalArr: Object[] = medalRaw as Object[];
          medalLevel = asNum(medalArr[0]);
          medalName = asStr(medalArr[1]);
        }
        if (medalName === '' && emoteData.fallbackMedalName !== '') {
          medalName = emoteData.fallbackMedalName;
          medalLevel = emoteData.fallbackMedalLevel;
        }
        this.seqCounter += 1;
        const msgId: string = emoteData.idStr !== ''
          ? ('ldm_' + emoteData.idStr)
          : ('ldm_' + Date.now() + '_' + this.seqCounter);
        this.cb.onDanmaku({
          id: msgId,
          uname: uname,
          uid: uid,
          face: faceUrl !== '' ? faceUrl : undefined,
          content: content,
          colorHex: colorHex,
          medalName: medalName,
          medalLevel: medalLevel,
          timeSec: Math.floor(Date.now() / 1000),
          mode: dmMode,
          fontSize: dmFontSize,
          dmType: emoteData.dmType,
          sticker: emoteData.sticker,
          inlineEmotes: emoteData.inlineEmotes,
          dmid: emoteData.idStr !== '' ? emoteData.idStr : undefined,
          replyMid: emoteData.replyMid > 0 ? emoteData.replyMid : undefined,
          replyUname: emoteData.replyUname !== '' ? emoteData.replyUname : undefined,
          replyUnameColor: emoteData.replyUnameColor !== '' ? emoteData.replyUnameColor : undefined,
          showReply: emoteData.showReply ? true : undefined
        });
      } else if (cmd === 'SUPER_CHAT_MESSAGE' || cmd === 'SUPER_CHAT_MESSAGE_JPN') {
        const d: Record<string, Object> | null = asObj(obj['data']);
        if (d === null) {
          return;
        }
        const userInfo: Record<string, Object> | null = asObj(d['user_info']);
        const msg: string = asStr(d['message']);
        if (msg === '') {
          return;
        }
        this.seqCounter += 1;
        const scUid: number = resolveLiveSenderUid(
          asNum(d['uid'], 0),
          userInfo !== null ? asNum(userInfo['uid'], 0) : 0
        );
        this.cb.onSuperChat({
          id: 'sc_' + asStr(d['id'] ?? this.seqCounter),
          uname: userInfo !== null ? asStr(userInfo['uname']) : '老板',
          uid: scUid,
          face: userInfo !== null ? Format.imgUrl(asStr(userInfo['face']), 100) : '',
          price: asNum(d['price'], 30),
          message: msg,
          bgColor: asStr(d['background_price_color'] ?? d['background_bottom_color'] ?? '#2A60B2'),
          timeSec: asNum(d['start_time'], Math.floor(Date.now() / 1000))
        });
      } else if (cmd === 'WATCHED_CHANGE') {
        const d: Record<string, Object> | null = asObj(obj['data']);
        const num: number = d !== null ? asNum(d['num']) : 0;
        if (num > 0) {
          this.cb.onPopularity(num);
        }
      } else if (cmd === 'ONLINE_RANK_COUNT') {
        const d: Record<string, Object> | null = asObj(obj['data']);
        const cnt: number = d !== null ? asNum(d['count']) : 0;
        if (cnt > 0) {
          this.cb.onPopularity(cnt);
        }
      }
    } catch (_e) {
    }
  }
}
