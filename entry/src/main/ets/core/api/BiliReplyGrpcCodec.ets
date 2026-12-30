/**
 * 零依赖纯 ArkTS B 站评论区 gRPC 线协议编解码与 RFC 1952/1951 解压引擎：
 * - 零 HarmonyOS SDK 导入，可在 HarmonyOS 运行期与 Node 单元测试中完全一致执行；
 * - 覆盖 `bilibili.main.community.reply.v1.Reply` 的 `MainList` / `DetailList` / `DialogList`；
 * - 完整处理 64 位 bigint 编号（动态大 oid / rpid / mid）、有符号 int64（officialVerify / Status.code）、
 *   5 字节 gRPC 帧头、RFC 1952 GZIP 解压与 `grpc-status-details-bin` 业务错误码还原。
 */

export const BILI_GRPC_BASE: string = 'https://grpc.biliapi.net';
export const BILI_GRPC_REPLY_MAIN_LIST: string = '/bilibili.main.community.reply.v1.Reply/MainList';
export const BILI_GRPC_REPLY_DETAIL_LIST: string = '/bilibili.main.community.reply.v1.Reply/DetailList';
export const BILI_GRPC_REPLY_DIALOG_LIST: string = '/bilibili.main.community.reply.v1.Reply/DialogList';

// 匿名游客态评论 gRPC 使用粉版 Android 7.55.0（build 7550300, app_id=1）：
// 实测 B 站服务端对 android_hd（全版本）及 android <= 7.48 不下发 ReplyControl.charged_desc (field 31)，
// 对 android >= 7.58 触发未登录 3 条评论截断；7.50~7.55 区间同时满足全量分页（20 条/页 + DetailList/DialogList）与充电评论字段下发。
const GRPC_APP_ID: number = 1;
const GRPC_MOBI_APP: string = 'android';
const GRPC_DEVICE: string = 'android';
const GRPC_CHANNEL: string = 'master';
const GRPC_BUILD: number = 7550300;
const GRPC_VERSION_NAME: string = '7.55.0';
const GRPC_USER_AGENT: string =
  'Mozilla/5.0 BiliDroid/7.55.0 (bbcallen@gmail.com) os/android model/android mobi_app/android build/7550300 channel/master innerVer/7550300 osVer/15 network/2';

// 与 BiliAuthApi.ensureAppAccessKey() 签发端（783bbb7264451d82 粉版 android / app_id=1）严格一致的已登录 App gRPC 身份，
// 防止跨端（android access_key + android_hd/app_id=5 头）触发 B 站 gRPC 网关 -663 鉴权失败。
const AUTH_GRPC_APP_ID: number = 1;
const AUTH_GRPC_MOBI_APP: string = 'android';
const AUTH_GRPC_BUILD: number = 8430300;
const AUTH_GRPC_VERSION_NAME: string = '8.43.0';
const AUTH_GRPC_USER_AGENT: string =
  'Mozilla/5.0 BiliDroid/8.43.0 (bbcallen@gmail.com) os/android model/android mobi_app/android build/8430300 channel/master innerVer/8430300 osVer/15 network/2';

const BASE64_CHARS: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

export interface GrpcEmoteRaw {
  key: string;
  text: string;
  url: string;
  gifUrl: string;
  size: number;
}

export interface GrpcUrlRaw {
  key: string;
  title: string;
  prefixIcon: string;
  appUrlSchema: string;
  pcUrl: string;
  iconPosition: number;
  goodsItemId: number;
  goodsPrefetchedCache: string;
  isWordSearch: boolean;
  goodsCmControl: number;
  matchOnce?: boolean;
}

export interface GrpcMentionRaw {
  name: string;
  mid: number;
}

export interface GrpcReplyRaw {
  rpid: string;
  oid: string;
  type: number;
  mid: number;
  midStr: string;
  rootRpid: string;
  parentRpid: string;
  dialogRpid: string;
  likeCount: number;
  ctime: number;
  replyCount: number;
  message: string;
  uname: string;
  avatar: string;
  level: number;
  vipStatus: number;
  officialVerify: number;
  action: number;
  upLiked: boolean;
  upReplied: boolean;
  isTop: boolean;
  location: string;
  subReplyEntryText: string;
  cardLabelTexts: string[];
  chargedDesc: string;
  pictures: string[];
  emotes: GrpcEmoteRaw[];
  urls: GrpcUrlRaw[];
  atMentions: GrpcMentionRaw[];
  subReplies: GrpcReplyRaw[];
}

export interface GrpcMainListDecoded {
  replies: GrpcReplyRaw[];
  topReplies: GrpcReplyRaw[];
  upMid: number;
  upMidStr: string;
  serverTotal: number;
  isEnd: boolean;
  nextCursor: number;
  nextOffset: string;
}

export interface GrpcDetailListDecoded {
  root: GrpcReplyRaw | null;
  replies: GrpcReplyRaw[];
  upMid: number;
  upMidStr: string;
  isEnd: boolean;
  isBegin: boolean;
  nextCursor: number;
  prevCursor: number;
  nextOffset: string;
  prevOffset: string;
  mode: number;
}

export interface GrpcDialogListDecoded {
  replies: GrpcReplyRaw[];
  upMid: number;
  upMidStr: string;
  isEnd: boolean;
  nextCursor: number;
  nextOffset: string;
}

export interface GrpcStatusDecoded {
  grpcStatus: number;
  bizCode: number;
  message: string;
}

export interface GrpcUnframeResult {
  ok: boolean;
  compressed: boolean;
  payload: Uint8Array | null;
  errorMsg: string;
}

export interface VarintReadResult {
  val: bigint;
  nextPos: number;
  ok: boolean;
}

export interface ByteSliceResult {
  start: number;
  end: number;
  nextPos: number;
  ok: boolean;
}

interface MemberDecoded {
  mid: number;
  midStr: string;
  name: string;
  face: string;
  level: number;
  vipStatus: number;
  hasOfficial: boolean;
  officialVerify: number;
}

interface ContentDecoded {
  message: string;
  pictures: string[];
  emotes: GrpcEmoteRaw[];
  urls: GrpcUrlRaw[];
  atMentions: GrpcMentionRaw[];
}

interface ReplyControlDecoded {
  action: number;
  upLike: boolean;
  upReply: boolean;
  isTop: boolean;
  location: string;
  subReplyEntryText: string;
  cardLabelTexts: string[];
  chargedDesc: string;
}

interface CursorDecoded {
  next: number;
  prev: number;
  isBegin: boolean;
  isEnd: boolean;
}

interface FeedPaginationDecoded {
  nextOffset: string;
  prevOffset: string;
}

interface SubjectControlDecoded {
  upMid: number;
  upMidStr: string;
  count: number;
}

// ===================== 纯 ArkTS UTF-8 & Base64 =====================

export function encodeUtf8Pure(str: string): Uint8Array {
  const bytes: number[] = [];
  const len: number = str.length;
  for (let i = 0; i < len; i++) {
    let cp: number = str.charCodeAt(i);
    if (cp >= 0xd800 && cp <= 0xdbff && i + 1 < len) {
      const lo: number = str.charCodeAt(i + 1);
      if (lo >= 0xdc00 && lo <= 0xdfff) {
        cp = 0x10000 + ((cp - 0xd800) << 10) + (lo - 0xdc00);
        i += 1;
      }
    }
    if (cp < 0x80) {
      bytes.push(cp);
    } else if (cp < 0x800) {
      bytes.push(0xc0 | (cp >> 6));
      bytes.push(0x80 | (cp & 0x3f));
    } else if (cp < 0x10000) {
      bytes.push(0xe0 | (cp >> 12));
      bytes.push(0x80 | ((cp >> 6) & 0x3f));
      bytes.push(0x80 | (cp & 0x3f));
    } else {
      bytes.push(0xf0 | (cp >> 18));
      bytes.push(0x80 | ((cp >> 12) & 0x3f));
      bytes.push(0x80 | ((cp >> 6) & 0x3f));
      bytes.push(0x80 | (cp & 0x3f));
    }
  }
  return new Uint8Array(bytes);
}

export function decodeUtf8Pure(buf: Uint8Array, start: number = 0, end: number = buf.byteLength): string {
  const limit: number = Math.min(buf.byteLength, end);
  if (start >= limit) {
    return '';
  }
  const chunks: string[] = [];
  let cur: string = '';
  let i: number = Math.max(0, start);
  while (i < limit) {
    const b0: number = buf[i++];
    if (b0 < 0x80) {
      cur += String.fromCharCode(b0);
    } else if ((b0 & 0xe0) === 0xc0 && i < limit) {
      const b1: number = buf[i++];
      if ((b1 & 0xc0) === 0x80) {
        cur += String.fromCharCode(((b0 & 0x1f) << 6) | (b1 & 0x3f));
      } else {
        cur += '\ufffd';
      }
    } else if ((b0 & 0xf0) === 0xe0 && i + 1 < limit) {
      const b1: number = buf[i++];
      const b2: number = buf[i++];
      if ((b1 & 0xc0) === 0x80 && (b2 & 0xc0) === 0x80) {
        cur += String.fromCharCode(((b0 & 0x0f) << 12) | ((b1 & 0x3f) << 6) | (b2 & 0x3f));
      } else {
        cur += '\ufffd';
      }
    } else if ((b0 & 0xf8) === 0xf0 && i + 2 < limit) {
      const b1: number = buf[i++];
      const b2: number = buf[i++];
      const b3: number = buf[i++];
      if ((b1 & 0xc0) === 0x80 && (b2 & 0xc0) === 0x80 && (b3 & 0xc0) === 0x80) {
        const cp: number = ((b0 & 0x07) << 18) | ((b1 & 0x3f) << 12) | ((b2 & 0x3f) << 6) | (b3 & 0x3f);
        if (cp >= 0x10000 && cp <= 0x10ffff) {
          const adj: number = cp - 0x10000;
          cur += String.fromCharCode(0xd800 | (adj >> 10), 0xdc00 | (adj & 0x3ff));
        } else {
          cur += '\ufffd';
        }
      } else {
        cur += '\ufffd';
      }
    } else {
      cur += '\ufffd';
    }
    if (cur.length >= 1024) {
      chunks.push(cur);
      cur = '';
    }
  }
  if (cur.length > 0) {
    chunks.push(cur);
  }
  return chunks.join('');
}

export function encodeBase64Pure(bytes: Uint8Array, withPadding: boolean = true): string {
  const len: number = bytes.byteLength;
  let out: string = '';
  for (let i = 0; i < len; i += 3) {
    const b0: number = bytes[i];
    const has1: boolean = i + 1 < len;
    const has2: boolean = i + 2 < len;
    const b1: number = has1 ? bytes[i + 1] : 0;
    const b2: number = has2 ? bytes[i + 2] : 0;
    const trip: number = (b0 << 16) | (b1 << 8) | b2;
    out += BASE64_CHARS.charAt((trip >> 18) & 0x3f);
    out += BASE64_CHARS.charAt((trip >> 12) & 0x3f);
    if (has1) {
      out += BASE64_CHARS.charAt((trip >> 6) & 0x3f);
    } else if (withPadding) {
      out += '=';
    }
    if (has2) {
      out += BASE64_CHARS.charAt(trip & 0x3f);
    } else if (withPadding) {
      out += '=';
    }
  }
  return out;
}

export function decodeBase64Pure(raw: string): Uint8Array {
  const clean: string = raw.trim().replace(/[\r\n\s]/g, '').replace(/-/g, '+').replace(/_/g, '/');
  if (clean === '') {
    return new Uint8Array(0);
  }
  const out: number[] = [];
  let buf: number = 0;
  let bits: number = 0;
  for (let i = 0; i < clean.length; i++) {
    const ch: string = clean.charAt(i);
    if (ch === '=') {
      break;
    }
    const idx: number = BASE64_CHARS.indexOf(ch);
    if (idx < 0) {
      continue;
    }
    buf = (buf << 6) | idx;
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      out.push((buf >>> bits) & 0xff);
    }
  }
  return new Uint8Array(out);
}

// ===================== 纯 ArkTS RFC 1952 (GZIP) + RFC 1951 (DEFLATE) =====================

const GZ_CL_ORDER: number[] = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15];
const GZ_LEN_BASE: number[] = [
  3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31,
  35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258
];
const GZ_LEN_EXTRA: number[] = [
  0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2,
  3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0
];
const GZ_DIST_BASE: number[] = [
  1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193,
  257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145,
  8193, 12289, 16385, 24577
];
const GZ_DIST_EXTRA: number[] = [
  0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6,
  7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13
];

class GzHuffTable {
  counts: Int32Array;
  symbols: Int32Array;
  maxBits: number;

  constructor(counts: Int32Array, symbols: Int32Array, maxBits: number) {
    this.counts = counts;
    this.symbols = symbols;
    this.maxBits = maxBits;
  }
}

function gzBuildHuffTable(lengths: Int32Array, count: number): GzHuffTable | null {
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
  return new GzHuffTable(counts, symbols, maxBits);
}

class GzBitReader {
  private src: Uint8Array;
  private bytePos: number;
  private limit: number;
  private bitBuf: number = 0;
  private bitCnt: number = 0;

  constructor(src: Uint8Array, startOffset: number, limit: number) {
    this.src = src;
    this.bytePos = startOffset;
    this.limit = limit;
  }

  readBits(n: number): number {
    while (this.bitCnt < n) {
      if (this.bytePos >= this.limit) {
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
    if (this.bytePos >= this.limit) {
      return -1;
    }
    return this.src[this.bytePos++];
  }

  decodeHuff(tbl: GzHuffTable): number {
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

let gzFixedLitTbl: GzHuffTable | null = null;
let gzFixedDistTbl: GzHuffTable | null = null;

function getGzFixedLitTable(): GzHuffTable {
  if (gzFixedLitTbl === null) {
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
    gzFixedLitTbl = gzBuildHuffTable(lens, 288)!;
  }
  return gzFixedLitTbl;
}

function getGzFixedDistTable(): GzHuffTable {
  if (gzFixedDistTbl === null) {
    const lens: Int32Array = new Int32Array(32);
    for (let i = 0; i < 32; i++) {
      lens[i] = 5;
    }
    gzFixedDistTbl = gzBuildHuffTable(lens, 32)!;
  }
  return gzFixedDistTbl;
}

function inflateRawDeflate(src: Uint8Array, startOff: number, limit: number): Uint8Array | null {
  if (startOff < 0 || startOff >= limit || limit > src.byteLength) {
    return null;
  }
  const reader: GzBitReader = new GzBitReader(src, startOff, limit);
  let outCap: number = Math.max(4096, (limit - startOff) * 4);
  let out: Uint8Array = new Uint8Array(outCap);
  let outLen: number = 0;
  const maxOut: number = 8 * 1024 * 1024;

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
      let litTbl: GzHuffTable | null = null;
      let distTbl: GzHuffTable | null = null;
      if (btype === 1) {
        litTbl = getGzFixedLitTable();
        distTbl = getGzFixedDistTable();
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
          clLens[GZ_CL_ORDER[i]] = v;
        }
        const clTbl: GzHuffTable | null = gzBuildHuffTable(clLens, 19);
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
        litTbl = gzBuildHuffTable(allLens, hlit);
        const distSlice: Int32Array = new Int32Array(hdist);
        for (let i = 0; i < hdist; i++) {
          distSlice[i] = allLens[hlit + i];
        }
        distTbl = gzBuildHuffTable(distSlice, hdist);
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
          if (lenIdx < 0 || lenIdx >= GZ_LEN_BASE.length) {
            return null;
          }
          const lenExtraBits: number = GZ_LEN_EXTRA[lenIdx];
          const lenExtra: number = lenExtraBits > 0 ? reader.readBits(lenExtraBits) : 0;
          if (lenExtra < 0) {
            return null;
          }
          const copyLen: number = GZ_LEN_BASE[lenIdx] + lenExtra;
          const distSym: number = reader.decodeHuff(distTbl);
          if (distSym < 0 || distSym >= GZ_DIST_BASE.length) {
            return null;
          }
          const distExtraBits: number = GZ_DIST_EXTRA[distSym];
          const distExtra: number = distExtraBits > 0 ? reader.readBits(distExtraBits) : 0;
          if (distExtra < 0) {
            return null;
          }
          const dist: number = GZ_DIST_BASE[distSym] + distExtra;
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
  return out.subarray(0, outLen);
}

/** 零依赖纯 ArkTS RFC 1952 GZIP 解压实现（供 gRPC gzip 压缩帧解码复用） */
export function gunzipPure(src: Uint8Array): Uint8Array | null {
  if (src.byteLength < 18) {
    return null;
  }
  if (src[0] !== 0x1f || src[1] !== 0x8b || src[2] !== 0x08) {
    return null;
  }
  const flg: number = src[3];
  let pos: number = 10;
  const bodyLimit: number = src.byteLength - 8;
  if ((flg & 0x04) !== 0) {
    if (pos + 2 > bodyLimit) {
      return null;
    }
    const xlen: number = src[pos] | (src[pos + 1] << 8);
    pos += 2 + xlen;
  }
  if ((flg & 0x08) !== 0) {
    while (pos < bodyLimit && src[pos] !== 0) {
      pos += 1;
    }
    pos += 1;
  }
  if ((flg & 0x10) !== 0) {
    while (pos < bodyLimit && src[pos] !== 0) {
      pos += 1;
    }
    pos += 1;
  }
  if ((flg & 0x02) !== 0) {
    pos += 2;
  }
  if (pos >= bodyLimit) {
    return null;
  }
  return inflateRawDeflate(src, pos, bodyLimit);
}

// ===================== Protobuf 线协议编码器 =====================

const U64_MASK: bigint = 0xffffffffffffffffn;
const U64_SIGN_BIT: bigint = 0x8000000000000000n;
const U64_MOD: bigint = 0x10000000000000000n;

function parseUnsignedBigIntStr(raw: string): bigint | null {
  const clean: string = raw.trim();
  if (clean === '' || !/^\d+$/.test(clean)) {
    return null;
  }
  try {
    const v: bigint = BigInt(clean);
    return v >= 0n ? v : null;
  } catch (_e) {
    return null;
  }
}

function appendVarintBigInt(out: number[], rawVal: bigint): void {
  let v: bigint = rawVal < 0n ? ((rawVal + U64_MOD) & U64_MASK) : (rawVal & U64_MASK);
  while (v > 0x7fn) {
    out.push(Number((v & 0x7fn) | 0x80n));
    v = v >> 7n;
  }
  out.push(Number(v));
}

function appendTag(out: number[], fieldNum: number, wireType: number): void {
  appendVarintBigInt(out, BigInt((fieldNum << 3) | wireType));
}

export function appendVarintField(out: number[], fieldNum: number, val: bigint): void {
  appendTag(out, fieldNum, 0);
  appendVarintBigInt(out, val);
}

export function appendIntField(out: number[], fieldNum: number, val: number): void {
  appendVarintField(out, fieldNum, BigInt(Math.floor(val)));
}

export function appendBytesField(out: number[], fieldNum: number, bytes: Uint8Array): void {
  appendTag(out, fieldNum, 2);
  appendVarintBigInt(out, BigInt(bytes.byteLength));
  for (let i = 0; i < bytes.byteLength; i++) {
    out.push(bytes[i]);
  }
}

export function appendStringField(out: number[], fieldNum: number, val: string): void {
  const utf8: Uint8Array = encodeUtf8Pure(val);
  appendBytesField(out, fieldNum, utf8);
}

// ===================== Protobuf 线协议解码器 =====================

export function readVarint(buf: Uint8Array, startPos: number, limit: number): VarintReadResult {
  let pos: number = startPos;
  let result: bigint = 0n;
  let shift: bigint = 0n;
  while (pos < limit) {
    const b: number = buf[pos++];
    result = result | (BigInt(b & 0x7f) << shift);
    if ((b & 0x80) === 0) {
      return { val: result, nextPos: pos, ok: true };
    }
    shift += 7n;
    if (shift > 70n) {
      return { val: 0n, nextPos: limit, ok: false };
    }
  }
  return { val: 0n, nextPos: limit, ok: false };
}

function toSignedInt64(u: bigint): bigint {
  const masked: bigint = u & U64_MASK;
  if ((masked & U64_SIGN_BIT) !== 0n) {
    return masked - U64_MOD;
  }
  return masked;
}

export function toSafeNumber(u: bigint): number {
  const signed: bigint = toSignedInt64(u);
  return Number(signed);
}

export function readLengthDelimited(buf: Uint8Array, pos: number, limit: number): ByteSliceResult {
  const lenRes: VarintReadResult = readVarint(buf, pos, limit);
  if (!lenRes.ok) {
    return { start: limit, end: limit, nextPos: limit, ok: false };
  }
  const byteLen: number = Number(lenRes.val);
  if (!Number.isFinite(byteLen) || byteLen < 0 || lenRes.nextPos + byteLen > limit) {
    return { start: limit, end: limit, nextPos: limit, ok: false };
  }
  const endPos: number = lenRes.nextPos + byteLen;
  return { start: lenRes.nextPos, end: endPos, nextPos: endPos, ok: true };
}

export function skipWireField(buf: Uint8Array, pos: number, wireType: number, limit: number): number {
  if (wireType === 0) {
    return readVarint(buf, pos, limit).nextPos;
  }
  if (wireType === 1) {
    return Math.min(limit, pos + 8);
  }
  if (wireType === 2) {
    return readLengthDelimited(buf, pos, limit).nextPos;
  }
  if (wireType === 5) {
    return Math.min(limit, pos + 4);
  }
  return limit;
}

// ===================== gRPC 帧与请求头构造 =====================

/** 为原始 Protobuf 字节加上 5 字节 gRPC 长度前缀帧头（未压缩 flag=0） */
export function frameGrpcPayload(protoBytes: Uint8Array): ArrayBuffer {
  const len: number = protoBytes.byteLength;
  const outBuf: ArrayBuffer = new ArrayBuffer(5 + len);
  const out: Uint8Array = new Uint8Array(outBuf);
  out[0] = 0;
  out[1] = (len >>> 24) & 0xff;
  out[2] = (len >>> 16) & 0xff;
  out[3] = (len >>> 8) & 0xff;
  out[4] = len & 0xff;
  out.set(protoBytes, 5);
  return outBuf;
}

/** 解包 5 字节 gRPC 帧头，自动处理未压缩（flag=0）与 GZIP 压缩（flag=1）消息体 */
export function unframeGrpcPayload(rawBuf: ArrayBuffer | Uint8Array): GrpcUnframeResult {
  const raw: Uint8Array = rawBuf instanceof Uint8Array ? rawBuf : new Uint8Array(rawBuf);
  if (raw.byteLength < 5) {
    return { ok: false, compressed: false, payload: null, errorMsg: 'gRPC 响应帧为空或不完整' };
  }
  const compFlag: number = raw[0];
  const frameLen: number = ((raw[1] << 24) >>> 0) + (raw[2] << 16) + (raw[3] << 8) + raw[4];
  if (compFlag !== 0 && compFlag !== 1) {
    return { ok: false, compressed: false, payload: null, errorMsg: 'gRPC 压缩标记异常' };
  }
  if (5 + frameLen > raw.byteLength) {
    return { ok: false, compressed: compFlag === 1, payload: null, errorMsg: 'gRPC 响应帧截断' };
  }
  const body: Uint8Array = raw.subarray(5, 5 + frameLen);
  if (compFlag === 0) {
    return { ok: true, compressed: false, payload: body, errorMsg: '' };
  }
  const inflated: Uint8Array | null = gunzipPure(body);
  if (inflated === null) {
    return { ok: false, compressed: true, payload: null, errorMsg: 'gRPC GZIP 解压失败' };
  }
  return { ok: true, compressed: true, payload: inflated, errorMsg: '' };
}

function randomHexLower(len: number): string {
  const hex: string = '0123456789abcdef';
  let out: string = '';
  for (let i = 0; i < len; i++) {
    out += hex.charAt(Math.floor(Math.random() * 16));
  }
  return out;
}

/** 生成符合 B 站 gRPC 网关规范的 x-bili-trace-id（32 位 hex : 后 16 位 hex : 0 : 0） */
export function buildGrpcTraceId(nowMs: number = Date.now()): string {
  const tsVal: number = (Math.floor(nowMs / 1000) >>> 8) & 0xffffff;
  const tsHexRaw: string = tsVal.toString(16);
  const tsHex: string = '000000'.substring(tsHexRaw.length) + tsHexRaw;
  const trace32: string = randomHexLower(24) + tsHex + randomHexLower(2);
  return trace32 + ':' + trace32.substring(16, 32) + ':0:0';
}

function encodeMetadataHeader(
  buvid: string,
  accessKey: string = '',
  mobiApp: string = GRPC_MOBI_APP,
  buildNum: number = GRPC_BUILD
): string {
  const out: number[] = [];
  if (accessKey !== '') {
    appendStringField(out, 1, accessKey);
  }
  appendStringField(out, 2, mobiApp);
  appendStringField(out, 3, GRPC_DEVICE);
  appendIntField(out, 4, buildNum);
  appendStringField(out, 5, GRPC_CHANNEL);
  if (buvid !== '') {
    appendStringField(out, 6, buvid);
  }
  appendStringField(out, 7, GRPC_DEVICE);
  return encodeBase64Pure(new Uint8Array(out), true);
}

function encodeDeviceHeader(
  buvid: string,
  appId: number = GRPC_APP_ID,
  mobiApp: string = GRPC_MOBI_APP,
  buildNum: number = GRPC_BUILD,
  versionName: string = GRPC_VERSION_NAME
): string {
  const out: number[] = [];
  appendIntField(out, 1, appId);
  appendIntField(out, 2, buildNum);
  if (buvid !== '') {
    appendStringField(out, 3, buvid);
  }
  appendStringField(out, 4, mobiApp);
  appendStringField(out, 5, GRPC_DEVICE);
  appendStringField(out, 7, GRPC_CHANNEL);
  appendStringField(out, 8, GRPC_DEVICE);
  appendStringField(out, 9, GRPC_DEVICE);
  appendStringField(out, 10, '15');
  appendStringField(out, 13, versionName);
  return encodeBase64Pure(new Uint8Array(out), true);
}

function encodeFawkesHeader(appKeyTag: string = GRPC_MOBI_APP): string {
  const out: number[] = [];
  appendStringField(out, 1, appKeyTag);
  appendStringField(out, 2, 'prod');
  appendStringField(out, 3, randomHexLower(8));
  return encodeBase64Pure(new Uint8Array(out), true);
}

function encodeNetworkHeader(): string {
  const out: number[] = [];
  appendIntField(out, 1, 1); // NetworkType.WIFI = 1
  return encodeBase64Pure(new Uint8Array(out), true);
}

function encodeLocaleHeader(): string {
  const ids: number[] = [];
  appendStringField(ids, 1, 'zh');
  appendStringField(ids, 2, 'Hans');
  appendStringField(ids, 3, 'CN');
  const idsBytes: Uint8Array = new Uint8Array(ids);
  const out: number[] = [];
  appendBytesField(out, 1, idsBytes);
  appendBytesField(out, 2, idsBytes);
  appendStringField(out, 4, 'Asia/Shanghai');
  return encodeBase64Pure(new Uint8Array(out), true);
}

/** 构造未登录游客态 B 站 gRPC 请求头（对齐客户端匿名协议，不附带登录 Cookie / access_key） */
export function buildReplyGrpcHeaders(buvid: string): Record<string, string> {
  const cleanBuvid: string = buvid.trim();
  const headers: Record<string, string> = {
    'content-type': 'application/grpc',
    'grpc-encoding': 'gzip',
    'grpc-accept-encoding': 'gzip,identity',
    'accept-encoding': 'identity',
    'user-agent': GRPC_USER_AGENT,
    'bili-http-engine': 'cronet',
    'x-bili-trace-id': buildGrpcTraceId(),
    'x-bili-metadata-bin': encodeMetadataHeader(cleanBuvid),
    'x-bili-device-bin': encodeDeviceHeader(cleanBuvid),
    'x-bili-fawkes-req-bin': encodeFawkesHeader(),
    'x-bili-network-bin': encodeNetworkHeader(),
    'x-bili-locale-bin': encodeLocaleHeader()
  };
  if (cleanBuvid !== '') {
    headers['buvid'] = cleanBuvid;
  }
  return headers;
}

/** 构造已登录 App 态 B 站 gRPC 请求头（对齐粉版 android / app_id=1，含 identify_v1 与 Metadata.access_key，供私信 IM gRPC 复用） */
export function buildAppGrpcHeaders(
  buvid: string,
  accessKey: string,
  mid: number = 0,
  auroraEid: string = ''
): Record<string, string> {
  const cleanBuvid: string = buvid.trim();
  const cleanKey: string = accessKey.trim();
  const headers: Record<string, string> = {
    'content-type': 'application/grpc',
    'grpc-encoding': 'gzip',
    'grpc-accept-encoding': 'gzip,identity',
    'accept-encoding': 'identity',
    'user-agent': AUTH_GRPC_USER_AGENT,
    'bili-http-engine': 'cronet',
    'env': 'prod',
    'app-key': 'android64',
    'x-bili-gaia-vtoken': '',
    'x-bili-aurora-zone': 'sh001',
    'x-bili-exps-bin': '',
    'x-bili-trace-id': buildGrpcTraceId(),
    'x-bili-metadata-bin': encodeMetadataHeader(cleanBuvid, cleanKey, AUTH_GRPC_MOBI_APP, AUTH_GRPC_BUILD),
    'x-bili-device-bin': encodeDeviceHeader(cleanBuvid, AUTH_GRPC_APP_ID, AUTH_GRPC_MOBI_APP, AUTH_GRPC_BUILD, AUTH_GRPC_VERSION_NAME),
    'x-bili-fawkes-req-bin': encodeFawkesHeader(AUTH_GRPC_MOBI_APP),
    'x-bili-network-bin': encodeNetworkHeader(),
    'x-bili-locale-bin': encodeLocaleHeader()
  };
  if (cleanKey !== '') {
    headers['authorization'] = 'identify_v1 ' + cleanKey;
  }
  if (cleanBuvid !== '') {
    headers['buvid'] = cleanBuvid;
  }
  if (Number.isFinite(mid) && mid > 0) {
    headers['x-bili-mid'] = String(Math.floor(mid));
  }
  const cleanEid: string = auroraEid.trim();
  if (cleanEid !== '') {
    headers['x-bili-aurora-eid'] = cleanEid;
  }
  return headers;
}

// ===================== 请求消息编码 =====================

function encodeFeedPagination(offset: string): Uint8Array {
  const out: number[] = [];
  if (offset !== '') {
    appendStringField(out, 2, offset);
  }
  return new Uint8Array(out);
}

function encodeCursorReq(nextVal: number, mode: number): Uint8Array {
  const out: number[] = [];
  if (nextVal > 0) {
    appendIntField(out, 1, nextVal);
  }
  if (mode > 0) {
    appendIntField(out, 4, mode);
  }
  return new Uint8Array(out);
}

/** 编码 `MainListReq`（主评论列表分页、热度/时间排序与 seek_rpid 定位） */
export function encodeMainListReq(
  oidStr: string,
  type: number,
  mode: number,
  paginationOffset: string = '',
  seekRpid: string = '',
  cursorNext: number = 0
): Uint8Array | null {
  const oidBi: bigint | null = parseUnsignedBigIntStr(oidStr);
  if (oidBi === null || oidBi <= 0n || type <= 0) {
    return null;
  }
  const out: number[] = [];
  appendVarintField(out, 1, oidBi);
  appendIntField(out, 2, type);
  const cleanOffset: string = paginationOffset.trim();
  if (cleanOffset === '' && cursorNext > 0) {
    appendBytesField(out, 3, encodeCursorReq(cursorNext, mode));
  }
  const seekBi: bigint | null = seekRpid.trim() !== '' ? parseUnsignedBigIntStr(seekRpid) : null;
  if (seekBi !== null && seekBi > 0n) {
    appendVarintField(out, 6, seekBi);
    appendVarintField(out, 7, seekBi);
  }
  const effectiveMode: number = mode === 2 ? 2 : 3;
  appendIntField(out, 9, effectiveMode);
  if (cleanOffset !== '') {
    appendBytesField(out, 10, encodeFeedPagination(cleanOffset));
  }
  return new Uint8Array(out);
}

/** 编码 `DetailListReq`（楼中楼子回复分页与锚点定位） */
export function encodeDetailListReq(
  oidStr: string,
  type: number,
  rootRpid: string,
  mode: number = 2,
  paginationOffset: string = '',
  anchorRpid: string = '',
  scene: number = 0
): Uint8Array | null {
  const oidBi: bigint | null = parseUnsignedBigIntStr(oidStr);
  const rootBi: bigint | null = parseUnsignedBigIntStr(rootRpid);
  if (oidBi === null || oidBi <= 0n || rootBi === null || rootBi <= 0n || type <= 0) {
    return null;
  }
  const out: number[] = [];
  appendVarintField(out, 1, oidBi);
  appendIntField(out, 2, type);
  appendVarintField(out, 3, rootBi);
  const anchorBi: bigint | null = anchorRpid.trim() !== '' ? parseUnsignedBigIntStr(anchorRpid) : null;
  if (anchorBi !== null && anchorBi > 0n) {
    appendVarintField(out, 4, anchorBi);
  }
  if (scene > 0) {
    appendIntField(out, 6, scene);
  }
  if (mode > 0) {
    appendIntField(out, 7, mode);
  }
  const cleanOffset: string = paginationOffset.trim();
  if (cleanOffset !== '') {
    appendBytesField(out, 8, encodeFeedPagination(cleanOffset));
  }
  return new Uint8Array(out);
}

/** 编码 `DialogListReq`（楼中楼对话链分页） */
export function encodeDialogListReq(
  oidStr: string,
  type: number,
  rootRpid: string,
  dialogRpid: string,
  paginationOffset: string = ''
): Uint8Array | null {
  const oidBi: bigint | null = parseUnsignedBigIntStr(oidStr);
  const rootBi: bigint | null = parseUnsignedBigIntStr(rootRpid);
  const dlgBi: bigint | null = parseUnsignedBigIntStr(dialogRpid);
  if (oidBi === null || oidBi <= 0n || rootBi === null || rootBi <= 0n ||
    dlgBi === null || dlgBi <= 0n || type <= 0) {
    return null;
  }
  const out: number[] = [];
  appendVarintField(out, 1, oidBi);
  appendIntField(out, 2, type);
  appendVarintField(out, 3, rootBi);
  appendVarintField(out, 4, dlgBi);
  const cleanOffset: string = paginationOffset.trim();
  if (cleanOffset !== '') {
    appendBytesField(out, 6, encodeFeedPagination(cleanOffset));
  }
  return new Uint8Array(out);
}

// ===================== 响应消息解码 =====================

function decodeCursorReply(buf: Uint8Array, start: number, end: number): CursorDecoded {
  let next: number = 0;
  let prev: number = 0;
  let isBegin: boolean = false;
  let hasIsBeginField: boolean = false;
  let isEnd: boolean = false;
  let pos: number = start;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      next = Math.max(0, toSafeNumber(v.val));
      pos = v.nextPos;
    } else if (fnum === 2 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      prev = Math.max(0, toSafeNumber(v.val));
      pos = v.nextPos;
    } else if (fnum === 3 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      isBegin = v.val !== 0n;
      hasIsBeginField = true;
      pos = v.nextPos;
    } else if (fnum === 4 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      isEnd = v.val !== 0n;
      pos = v.nextPos;
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  const effectiveIsBegin: boolean = hasIsBeginField ? isBegin : (prev <= 0);
  return { next: next, prev: prev, isBegin: effectiveIsBegin, isEnd: isEnd };
}

function decodeFeedPaginationFull(buf: Uint8Array, start: number, end: number): FeedPaginationDecoded {
  let nextOffset: string = '';
  let prevOffset: string = '';
  let pos: number = start;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        nextOffset = decodeUtf8Pure(buf, sl.start, sl.end);
      }
      pos = sl.nextPos;
    } else if (fnum === 2 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        prevOffset = decodeUtf8Pure(buf, sl.start, sl.end);
      }
      pos = sl.nextPos;
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  return { nextOffset: nextOffset, prevOffset: prevOffset };
}

function decodeFeedPaginationReply(buf: Uint8Array, start: number, end: number): string {
  return decodeFeedPaginationFull(buf, start, end).nextOffset;
}

function decodeSubjectControl(buf: Uint8Array, start: number, end: number): SubjectControlDecoded {
  let upMid: number = 0;
  let upMidStr: string = '';
  let count: number = 0;
  let pos: number = start;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      if (v.val > 0n) {
        upMidStr = v.val.toString();
        upMid = Number(v.val);
      }
      pos = v.nextPos;
    } else if (fnum === 16 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      count = Math.max(0, toSafeNumber(v.val));
      pos = v.nextPos;
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  return { upMid: upMid, upMidStr: upMidStr, count: count };
}

function decodeMemberV1(buf: Uint8Array, start: number, end: number): MemberDecoded {
  let mid: number = 0;
  let midStr: string = '';
  let name: string = '';
  let face: string = '';
  let level: number = 0;
  let vipStatus: number = 0;
  let hasOfficial: boolean = false;
  let officialVerify: number = -1;
  let pos: number = start;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      if (v.val > 0n) {
        midStr = v.val.toString();
        mid = Number(v.val);
      }
      pos = v.nextPos;
    } else if (fnum === 2 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        name = decodeUtf8Pure(buf, sl.start, sl.end);
      }
      pos = sl.nextPos;
    } else if (fnum === 4 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        face = decodeUtf8Pure(buf, sl.start, sl.end);
      }
      pos = sl.nextPos;
    } else if (fnum === 5 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      level = Math.max(0, toSafeNumber(v.val));
      pos = v.nextPos;
    } else if (fnum === 6 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      hasOfficial = true;
      officialVerify = toSafeNumber(v.val);
      pos = v.nextPos;
    } else if (fnum === 8 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      vipStatus = Math.max(0, toSafeNumber(v.val));
      pos = v.nextPos;
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  return {
    mid: mid,
    midStr: midStr,
    name: name,
    face: face,
    level: level,
    vipStatus: vipStatus,
    hasOfficial: hasOfficial,
    officialVerify: officialVerify
  };
}

function decodeMemberV2(buf: Uint8Array, start: number, end: number): MemberDecoded {
  let mid: number = 0;
  let midStr: string = '';
  let name: string = '';
  let face: string = '';
  let level: number = 0;
  let vipStatus: number = 0;
  let hasOfficial: boolean = false;
  let officialVerify: number = -1;
  let pos: number = start;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 2) {
      // MemberV2.Basic
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        let bp: number = sl.start;
        while (bp < sl.end) {
          const bTag: VarintReadResult = readVarint(buf, bp, sl.end);
          if (!bTag.ok) {
            break;
          }
          bp = bTag.nextPos;
          const bf: number = Number(bTag.val >> 3n);
          const bw: number = Number(bTag.val & 7n);
          if (bf === 1 && bw === 0) {
            const v: VarintReadResult = readVarint(buf, bp, sl.end);
            if (v.val > 0n) {
              midStr = v.val.toString();
              mid = Number(v.val);
            }
            bp = v.nextPos;
          } else if (bf === 2 && bw === 2) {
            const s: ByteSliceResult = readLengthDelimited(buf, bp, sl.end);
            if (s.ok) {
              name = decodeUtf8Pure(buf, s.start, s.end);
            }
            bp = s.nextPos;
          } else if (bf === 4 && bw === 2) {
            const s: ByteSliceResult = readLengthDelimited(buf, bp, sl.end);
            if (s.ok) {
              face = decodeUtf8Pure(buf, s.start, s.end);
            }
            bp = s.nextPos;
          } else if (bf === 5 && bw === 0) {
            const v: VarintReadResult = readVarint(buf, bp, sl.end);
            level = Math.max(0, toSafeNumber(v.val));
            bp = v.nextPos;
          } else {
            bp = skipWireField(buf, bp, bw, sl.end);
          }
        }
      }
    } else if (fnum === 2 && wire === 2) {
      // MemberV2.Official (proto3: 若消息体存在但 field 1 省略，表示 verify_type = 0 个人认证)
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        hasOfficial = true;
        officialVerify = 0;
        let op: number = sl.start;
        while (op < sl.end) {
          const oTag: VarintReadResult = readVarint(buf, op, sl.end);
          if (!oTag.ok) {
            break;
          }
          op = oTag.nextPos;
          const of: number = Number(oTag.val >> 3n);
          const ow: number = Number(oTag.val & 7n);
          if (of === 1 && ow === 0) {
            const v: VarintReadResult = readVarint(buf, op, sl.end);
            officialVerify = toSafeNumber(v.val);
            op = v.nextPos;
          } else {
            op = skipWireField(buf, op, ow, sl.end);
          }
        }
      }
    } else if (fnum === 3 && wire === 2) {
      // MemberV2.Vip
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        let vp: number = sl.start;
        while (vp < sl.end) {
          const vTag: VarintReadResult = readVarint(buf, vp, sl.end);
          if (!vTag.ok) {
            break;
          }
          vp = vTag.nextPos;
          const vf: number = Number(vTag.val >> 3n);
          const vw: number = Number(vTag.val & 7n);
          if (vf === 2 && vw === 0) {
            const v: VarintReadResult = readVarint(buf, vp, sl.end);
            vipStatus = Math.max(0, toSafeNumber(v.val));
            vp = v.nextPos;
          } else {
            vp = skipWireField(buf, vp, vw, sl.end);
          }
        }
      }
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  return {
    mid: mid,
    midStr: midStr,
    name: name,
    face: face,
    level: level,
    vipStatus: vipStatus,
    hasOfficial: hasOfficial,
    officialVerify: officialVerify
  };
}

function decodeEmoteMapEntry(buf: Uint8Array, start: number, end: number): GrpcEmoteRaw | null {
  let key: string = '';
  let text: string = '';
  let url: string = '';
  let gifUrl: string = '';
  let size: number = 1;
  let pos: number = start;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        key = decodeUtf8Pure(buf, sl.start, sl.end);
      }
      pos = sl.nextPos;
    } else if (fnum === 2 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        let ep: number = sl.start;
        while (ep < sl.end) {
          const eTag: VarintReadResult = readVarint(buf, ep, sl.end);
          if (!eTag.ok) {
            break;
          }
          ep = eTag.nextPos;
          const ef: number = Number(eTag.val >> 3n);
          const ew: number = Number(eTag.val & 7n);
          if (ef === 1 && ew === 0) {
            const v: VarintReadResult = readVarint(buf, ep, sl.end);
            size = Math.max(1, toSafeNumber(v.val));
            ep = v.nextPos;
          } else if (ef === 2 && ew === 2) {
            const s: ByteSliceResult = readLengthDelimited(buf, ep, sl.end);
            if (s.ok) {
              url = decodeUtf8Pure(buf, s.start, s.end);
            }
            ep = s.nextPos;
          } else if (ef === 7 && ew === 2) {
            const s: ByteSliceResult = readLengthDelimited(buf, ep, sl.end);
            if (s.ok) {
              gifUrl = decodeUtf8Pure(buf, s.start, s.end);
            }
            ep = s.nextPos;
          } else if (ef === 8 && ew === 2) {
            const s: ByteSliceResult = readLengthDelimited(buf, ep, sl.end);
            if (s.ok) {
              text = decodeUtf8Pure(buf, s.start, s.end);
            }
            ep = s.nextPos;
          } else {
            ep = skipWireField(buf, ep, ew, sl.end);
          }
        }
      }
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  const token: string = text !== '' ? text : key;
  if (token === '' || (url === '' && gifUrl === '')) {
    return null;
  }
  return { key: key, text: token, url: url, gifUrl: gifUrl, size: size };
}

function decodeUrlMapEntry(buf: Uint8Array, start: number, end: number): GrpcUrlRaw | null {
  let key: string = '';
  let title: string = '';
  let prefixIcon: string = '';
  let appUrlSchema: string = '';
  let pcUrl: string = '';
  let iconPosition: number = 0;
  let goodsItemId: number = 0;
  let goodsPrefetchedCache: string = '';
  let isWordSearch: boolean = false;
  let goodsCmControl: number = 0;
  let hasMatchOnce: boolean = false;
  let matchOnce: boolean = false;
  let pos: number = start;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        key = decodeUtf8Pure(buf, sl.start, sl.end);
      }
      pos = sl.nextPos;
    } else if (fnum === 2 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        let up: number = sl.start;
        while (up < sl.end) {
          const uTag: VarintReadResult = readVarint(buf, up, sl.end);
          if (!uTag.ok) {
            break;
          }
          up = uTag.nextPos;
          const uf: number = Number(uTag.val >> 3n);
          const uw: number = Number(uTag.val & 7n);
          if (uf === 1 && uw === 2) {
            const s: ByteSliceResult = readLengthDelimited(buf, up, sl.end);
            if (s.ok) {
              title = decodeUtf8Pure(buf, s.start, s.end);
            }
            up = s.nextPos;
          } else if (uf === 3 && uw === 2) {
            const s: ByteSliceResult = readLengthDelimited(buf, up, sl.end);
            if (s.ok) {
              prefixIcon = decodeUtf8Pure(buf, s.start, s.end);
            }
            up = s.nextPos;
          } else if (uf === 4 && uw === 2) {
            const s: ByteSliceResult = readLengthDelimited(buf, up, sl.end);
            if (s.ok) {
              appUrlSchema = decodeUtf8Pure(buf, s.start, s.end);
            }
            up = s.nextPos;
          } else if (uf === 10 && uw === 2) {
            const exSl: ByteSliceResult = readLengthDelimited(buf, up, sl.end);
            up = exSl.nextPos;
            if (exSl.ok) {
              let xp: number = exSl.start;
              while (xp < exSl.end) {
                const xTag: VarintReadResult = readVarint(buf, xp, exSl.end);
                if (!xTag.ok) {
                  break;
                }
                xp = xTag.nextPos;
                const xf: number = Number(xTag.val >> 3n);
                const xw: number = Number(xTag.val & 7n);
                if (xf === 1 && xw === 0) {
                  const v: VarintReadResult = readVarint(buf, xp, exSl.end);
                  goodsItemId = Math.max(0, toSafeNumber(v.val));
                  xp = v.nextPos;
                } else if (xf === 2 && xw === 2) {
                  const s: ByteSliceResult = readLengthDelimited(buf, xp, exSl.end);
                  if (s.ok) {
                    goodsPrefetchedCache = decodeUtf8Pure(buf, s.start, s.end);
                  }
                  xp = s.nextPos;
                } else if (xf === 4 && xw === 0) {
                  const v: VarintReadResult = readVarint(buf, xp, exSl.end);
                  isWordSearch = v.val !== 0n;
                  xp = v.nextPos;
                } else if (xf === 5 && xw === 0) {
                  const v: VarintReadResult = readVarint(buf, xp, exSl.end);
                  goodsCmControl = toSafeNumber(v.val);
                  xp = v.nextPos;
                } else {
                  xp = skipWireField(buf, xp, xw, exSl.end);
                }
              }
            }
          } else if (uf === 12 && uw === 0) {
            const v: VarintReadResult = readVarint(buf, up, sl.end);
            hasMatchOnce = true;
            matchOnce = v.val !== 0n;
            up = v.nextPos;
          } else if (uf === 13 && uw === 2) {
            const s: ByteSliceResult = readLengthDelimited(buf, up, sl.end);
            if (s.ok) {
              pcUrl = decodeUtf8Pure(buf, s.start, s.end);
            }
            up = s.nextPos;
          } else if (uf === 14 && uw === 0) {
            const v: VarintReadResult = readVarint(buf, up, sl.end);
            iconPosition = toSafeNumber(v.val);
            up = v.nextPos;
          } else {
            up = skipWireField(buf, up, uw, sl.end);
          }
        }
      }
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  if (key.trim() === '') {
    return null;
  }
  const out: GrpcUrlRaw = {
    key: key,
    title: title,
    prefixIcon: prefixIcon,
    appUrlSchema: appUrlSchema,
    pcUrl: pcUrl,
    iconPosition: iconPosition,
    goodsItemId: goodsItemId,
    goodsPrefetchedCache: goodsPrefetchedCache,
    isWordSearch: isWordSearch,
    goodsCmControl: goodsCmControl
  };
  if (hasMatchOnce) {
    out.matchOnce = matchOnce;
  }
  return out;
}

function decodePictureSrc(buf: Uint8Array, start: number, end: number): string {
  let pos: number = start;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        return decodeUtf8Pure(buf, sl.start, sl.end);
      }
      pos = sl.nextPos;
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  return '';
}

function decodeContentMemberMapEntry(buf: Uint8Array, start: number, end: number): GrpcMentionRaw | null {
  let mapKey: string = '';
  let member: MemberDecoded | null = null;
  let pos: number = start;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        mapKey = decodeUtf8Pure(buf, sl.start, sl.end);
      }
      pos = sl.nextPos;
    } else if (fnum === 2 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        member = decodeMemberV1(buf, sl.start, sl.end);
      }
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  if (member === null || member.mid <= 0) {
    return null;
  }
  const cleanName: string = member.name.trim() !== ''
    ? member.name.trim()
    : ((mapKey.trim() !== '' && !/^\d+$/.test(mapKey.trim())) ? mapKey.trim() : '');
  if (cleanName === '') {
    return null;
  }
  return { name: cleanName, mid: member.mid };
}

function decodeAtNameToMidMapEntry(buf: Uint8Array, start: number, end: number): GrpcMentionRaw | null {
  let name: string = '';
  let mid: number = 0;
  let pos: number = start;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        name = decodeUtf8Pure(buf, sl.start, sl.end).trim();
      }
      pos = sl.nextPos;
    } else if (fnum === 2 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      if (v.val > 0n) {
        mid = Number(v.val);
      }
      pos = v.nextPos;
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  if (name === '' || mid <= 0) {
    return null;
  }
  return { name: name, mid: mid };
}

function decodeContent(buf: Uint8Array, start: number, end: number): ContentDecoded {
  let message: string = '';
  const pictures: string[] = [];
  const emotes: GrpcEmoteRaw[] = [];
  const urls: GrpcUrlRaw[] = [];
  const atMentions: GrpcMentionRaw[] = [];
  const seenMentionNames: Set<string> = new Set<string>();
  const pushMention = (m: GrpcMentionRaw | null): void => {
    if (m === null || m.name === '' || m.mid <= 0) {
      return;
    }
    if (!seenMentionNames.has(m.name)) {
      seenMentionNames.add(m.name);
      atMentions.push(m);
    }
  };
  let pos: number = start;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        message = decodeUtf8Pure(buf, sl.start, sl.end);
      }
      pos = sl.nextPos;
    } else if (fnum === 2 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        pushMention(decodeContentMemberMapEntry(buf, sl.start, sl.end));
      }
    } else if (fnum === 3 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        const em: GrpcEmoteRaw | null = decodeEmoteMapEntry(buf, sl.start, sl.end);
        if (em !== null) {
          emotes.push(em);
        }
      }
    } else if (fnum === 5 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        const u: GrpcUrlRaw | null = decodeUrlMapEntry(buf, sl.start, sl.end);
        if (u !== null) {
          urls.push(u);
        }
      }
    } else if (fnum === 7 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        pushMention(decodeAtNameToMidMapEntry(buf, sl.start, sl.end));
      }
    } else if (fnum === 9 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok && pictures.length < 9) {
        const src: string = decodePictureSrc(buf, sl.start, sl.end);
        if (src !== '') {
          pictures.push(src);
        }
      }
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  return { message: message, pictures: pictures, emotes: emotes, urls: urls, atMentions: atMentions };
}

function decodeCardLabelText(buf: Uint8Array, start: number, end: number): string {
  let pos: number = start;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        return decodeUtf8Pure(buf, sl.start, sl.end);
      }
      pos = sl.nextPos;
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  return '';
}

function decodeReplyControl(buf: Uint8Array, start: number, end: number): ReplyControlDecoded {
  let action: number = 0;
  let upLike: boolean = false;
  let upReply: boolean = false;
  let isTop: boolean = false;
  let location: string = '';
  let subReplyEntryText: string = '';
  const cardLabelTexts: string[] = [];
  let chargedDesc: string = '';
  let pos: number = start;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      action = toSafeNumber(v.val);
      pos = v.nextPos;
    } else if (fnum === 2 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      upLike = v.val !== 0n;
      pos = v.nextPos;
    } else if (fnum === 3 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      upReply = v.val !== 0n;
      pos = v.nextPos;
    } else if ((fnum === 12 || fnum === 13 || fnum === 14) && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      if (v.val !== 0n) {
        isTop = true;
      }
      pos = v.nextPos;
    } else if (fnum === 19 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        const txt: string = decodeCardLabelText(buf, sl.start, sl.end);
        if (txt !== '') {
          cardLabelTexts.push(txt);
        }
      }
    } else if (fnum === 20 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        subReplyEntryText = decodeUtf8Pure(buf, sl.start, sl.end);
      }
      pos = sl.nextPos;
    } else if (fnum === 25 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        location = decodeUtf8Pure(buf, sl.start, sl.end);
      }
      pos = sl.nextPos;
    } else if (fnum === 31 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        chargedDesc = decodeUtf8Pure(buf, sl.start, sl.end);
      }
      pos = sl.nextPos;
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }
  return {
    action: action,
    upLike: upLike,
    upReply: upReply,
    isTop: isTop,
    location: location,
    subReplyEntryText: subReplyEntryText,
    cardLabelTexts: cardLabelTexts,
    chargedDesc: chargedDesc
  };
}

function decodeReplyInfo(
  buf: Uint8Array,
  start: number,
  end: number,
  maxSubReplies: number
): GrpcReplyRaw | null {
  const subs: GrpcReplyRaw[] = [];
  let rpid: string = '';
  let oid: string = '';
  let type: number = 0;
  let rawMid: number = 0;
  let rawMidStr: string = '';
  let rootRpid: string = '';
  let parentRpid: string = '';
  let dialogRpid: string = '';
  let likeCount: number = 0;
  let ctime: number = 0;
  let replyCount: number = 0;
  let content: ContentDecoded | null = null;
  let memberV1: MemberDecoded | null = null;
  let memberV2: MemberDecoded | null = null;
  let ctrl: ReplyControlDecoded | null = null;

  let pos: number = start;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok && (maxSubReplies < 0 || subs.length < maxSubReplies)) {
        const sub: GrpcReplyRaw | null = decodeReplyInfo(buf, sl.start, sl.end, 0);
        if (sub !== null) {
          subs.push(sub);
        }
      }
    } else if (fnum === 2 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      if (v.val > 0n) {
        rpid = v.val.toString();
      }
      pos = v.nextPos;
    } else if (fnum === 3 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      if (v.val > 0n) {
        oid = v.val.toString();
      }
      pos = v.nextPos;
    } else if (fnum === 4 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      type = Math.max(0, toSafeNumber(v.val));
      pos = v.nextPos;
    } else if (fnum === 5 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      if (v.val > 0n) {
        rawMidStr = v.val.toString();
        rawMid = Number(v.val);
      }
      pos = v.nextPos;
    } else if (fnum === 6 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      if (v.val > 0n) {
        rootRpid = v.val.toString();
      }
      pos = v.nextPos;
    } else if (fnum === 7 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      if (v.val > 0n) {
        parentRpid = v.val.toString();
      }
      pos = v.nextPos;
    } else if (fnum === 8 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      if (v.val > 0n) {
        dialogRpid = v.val.toString();
      }
      pos = v.nextPos;
    } else if (fnum === 9 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      likeCount = Math.max(0, toSafeNumber(v.val));
      pos = v.nextPos;
    } else if (fnum === 10 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      ctime = Math.max(0, toSafeNumber(v.val));
      pos = v.nextPos;
    } else if (fnum === 11 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      replyCount = Math.max(0, toSafeNumber(v.val));
      pos = v.nextPos;
    } else if (fnum === 12 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        content = decodeContent(buf, sl.start, sl.end);
      }
    } else if (fnum === 13 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        memberV1 = decodeMemberV1(buf, sl.start, sl.end);
      }
    } else if (fnum === 14 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        ctrl = decodeReplyControl(buf, sl.start, sl.end);
      }
    } else if (fnum === 15 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        memberV2 = decodeMemberV2(buf, sl.start, sl.end);
      }
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }

  if (rpid === '') {
    return null;
  }

  const midStr: string = (memberV2 !== null && memberV2.midStr !== '')
    ? memberV2.midStr
    : ((memberV1 !== null && memberV1.midStr !== '') ? memberV1.midStr : rawMidStr);
  const mid: number = (memberV2 !== null && memberV2.mid > 0)
    ? memberV2.mid
    : ((memberV1 !== null && memberV1.mid > 0) ? memberV1.mid : rawMid);
  const uname: string = (memberV2 !== null && memberV2.name !== '')
    ? memberV2.name
    : ((memberV1 !== null && memberV1.name !== '') ? memberV1.name : '用户');
  const avatar: string = (memberV2 !== null && memberV2.face !== '')
    ? memberV2.face
    : (memberV1 !== null ? memberV1.face : '');
  const level: number = (memberV2 !== null && memberV2.level > 0)
    ? memberV2.level
    : (memberV1 !== null ? memberV1.level : 0);
  const vipStatus: number = (memberV2 !== null && memberV2.vipStatus > 0)
    ? memberV2.vipStatus
    : (memberV1 !== null ? memberV1.vipStatus : 0);
  let officialVerify: number = -1;
  if (memberV2 !== null && memberV2.hasOfficial) {
    officialVerify = memberV2.officialVerify;
  } else if (memberV1 !== null && memberV1.hasOfficial) {
    officialVerify = memberV1.officialVerify;
  }

  return {
    rpid: rpid,
    oid: oid,
    type: type,
    mid: mid,
    midStr: midStr,
    rootRpid: rootRpid,
    parentRpid: parentRpid,
    dialogRpid: dialogRpid,
    likeCount: likeCount,
    ctime: ctime,
    replyCount: replyCount,
    message: content !== null ? content.message : '',
    uname: uname,
    avatar: avatar,
    level: level,
    vipStatus: vipStatus,
    officialVerify: officialVerify,
    action: ctrl !== null ? ctrl.action : 0,
    upLiked: ctrl !== null && ctrl.upLike,
    upReplied: ctrl !== null && ctrl.upReply,
    isTop: ctrl !== null && ctrl.isTop,
    location: ctrl !== null ? ctrl.location : '',
    subReplyEntryText: ctrl !== null ? ctrl.subReplyEntryText : '',
    cardLabelTexts: ctrl !== null ? ctrl.cardLabelTexts : [],
    chargedDesc: ctrl !== null ? ctrl.chargedDesc : '',
    pictures: content !== null ? content.pictures : [],
    emotes: content !== null ? content.emotes : [],
    urls: content !== null ? content.urls : [],
    atMentions: content !== null ? content.atMentions : [],
    subReplies: subs
  };
}

/** 解码 `MainListReply` */
export function decodeMainListReply(buf: Uint8Array): GrpcMainListDecoded {
  const replies: GrpcReplyRaw[] = [];
  const topReplies: GrpcReplyRaw[] = [];
  let cursor: CursorDecoded = { next: 0, prev: 0, isBegin: true, isEnd: false };
  let subj: SubjectControlDecoded = { upMid: 0, upMidStr: '', count: 0 };
  let nextOffset: string = '';

  let pos: number = 0;
  const end: number = buf.byteLength;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        cursor = decodeCursorReply(buf, sl.start, sl.end);
      }
    } else if (fnum === 2 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        const rep: GrpcReplyRaw | null = decodeReplyInfo(buf, sl.start, sl.end, 3);
        if (rep !== null) {
          replies.push(rep);
        }
      }
    } else if (fnum === 3 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        subj = decodeSubjectControl(buf, sl.start, sl.end);
      }
    } else if ((fnum === 4 || fnum === 5 || fnum === 6 || fnum === 14) && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        const topRep: GrpcReplyRaw | null = decodeReplyInfo(buf, sl.start, sl.end, 3);
        if (topRep !== null) {
          topRep.isTop = true;
          topReplies.push(topRep);
        }
      }
    } else if (fnum === 20 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        nextOffset = decodeFeedPaginationReply(buf, sl.start, sl.end);
      }
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }

  return {
    replies: replies,
    topReplies: topReplies,
    upMid: subj.upMid,
    upMidStr: subj.upMidStr,
    serverTotal: subj.count,
    isEnd: cursor.isEnd,
    nextCursor: cursor.next,
    nextOffset: nextOffset
  };
}

/** 解码 `DetailListReply`（楼中楼子回复列表与根评论） */
export function decodeDetailListReply(buf: Uint8Array): GrpcDetailListDecoded {
  let cursor: CursorDecoded = { next: 0, prev: 0, isBegin: true, isEnd: false };
  let subj: SubjectControlDecoded = { upMid: 0, upMidStr: '', count: 0 };
  let root: GrpcReplyRaw | null = null;
  let nextOffset: string = '';
  let prevOffset: string = '';
  let mode: number = 0;

  let pos: number = 0;
  const end: number = buf.byteLength;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        cursor = decodeCursorReply(buf, sl.start, sl.end);
      }
    } else if (fnum === 2 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        subj = decodeSubjectControl(buf, sl.start, sl.end);
      }
    } else if (fnum === 3 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        // DetailList 的楼中楼子评论全量挂在 root.replies（field 1），不限 3 条
        root = decodeReplyInfo(buf, sl.start, sl.end, -1);
      }
    } else if (fnum === 6 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      mode = Math.max(0, toSafeNumber(v.val));
      pos = v.nextPos;
    } else if (fnum === 8 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        const pag: FeedPaginationDecoded = decodeFeedPaginationFull(buf, sl.start, sl.end);
        nextOffset = pag.nextOffset;
        prevOffset = pag.prevOffset;
      }
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }

  return {
    root: root,
    replies: root !== null ? root.subReplies : [],
    upMid: subj.upMid,
    upMidStr: subj.upMidStr,
    isEnd: cursor.isEnd,
    isBegin: cursor.isBegin,
    nextCursor: cursor.next,
    prevCursor: cursor.prev,
    nextOffset: nextOffset,
    prevOffset: prevOffset,
    mode: mode
  };
}

/** 解码 `DialogListReply`（楼中楼对话链） */
export function decodeDialogListReply(buf: Uint8Array): GrpcDialogListDecoded {
  const replies: GrpcReplyRaw[] = [];
  let cursor: CursorDecoded = { next: 0, prev: 0, isBegin: true, isEnd: false };
  let subj: SubjectControlDecoded = { upMid: 0, upMidStr: '', count: 0 };
  let nextOffset: string = '';

  let pos: number = 0;
  const end: number = buf.byteLength;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        cursor = decodeCursorReply(buf, sl.start, sl.end);
      }
    } else if (fnum === 2 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        subj = decodeSubjectControl(buf, sl.start, sl.end);
      }
    } else if (fnum === 3 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        const rep: GrpcReplyRaw | null = decodeReplyInfo(buf, sl.start, sl.end, 0);
        if (rep !== null) {
          replies.push(rep);
        }
      }
    } else if (fnum === 5 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = sl.nextPos;
      if (sl.ok) {
        nextOffset = decodeFeedPaginationReply(buf, sl.start, sl.end);
      }
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }

  return {
    replies: replies,
    upMid: subj.upMid,
    upMidStr: subj.upMidStr,
    isEnd: cursor.isEnd,
    nextCursor: cursor.next,
    nextOffset: nextOffset
  };
}

function decodeRpcStatusProto(buf: Uint8Array, start: number, end: number): GrpcStatusDecoded {
  let code: number = 0;
  let message: string = '';
  let detailCode: number = 0;
  let detailMsg: string = '';
  let hasDetailCode: boolean = false;

  let pos: number = start;
  while (pos < end) {
    const tagRes: VarintReadResult = readVarint(buf, pos, end);
    if (!tagRes.ok) {
      break;
    }
    pos = tagRes.nextPos;
    const fnum: number = Number(tagRes.val >> 3n);
    const wire: number = Number(tagRes.val & 7n);
    if (fnum === 1 && wire === 0) {
      const v: VarintReadResult = readVarint(buf, pos, end);
      code = toSafeNumber(v.val);
      pos = v.nextPos;
    } else if (fnum === 2 && wire === 2) {
      const sl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      if (sl.ok) {
        message = decodeUtf8Pure(buf, sl.start, sl.end);
      }
      pos = sl.nextPos;
    } else if (fnum === 3 && wire === 2) {
      // google.protobuf.Any { 1: type_url, 2: value (embedded Status) }
      const anySl: ByteSliceResult = readLengthDelimited(buf, pos, end);
      pos = anySl.nextPos;
      if (anySl.ok) {
        let ap: number = anySl.start;
        while (ap < anySl.end) {
          const aTag: VarintReadResult = readVarint(buf, ap, anySl.end);
          if (!aTag.ok) {
            break;
          }
          ap = aTag.nextPos;
          const af: number = Number(aTag.val >> 3n);
          const aw: number = Number(aTag.val & 7n);
          if (af === 2 && aw === 2) {
            const valSl: ByteSliceResult = readLengthDelimited(buf, ap, anySl.end);
            ap = valSl.nextPos;
            if (valSl.ok) {
              const inner: GrpcStatusDecoded = decodeRpcStatusProto(buf, valSl.start, valSl.end);
              if (inner.bizCode !== 0 && !hasDetailCode) {
                detailCode = inner.bizCode;
                hasDetailCode = true;
              }
              if (inner.message !== '' && detailMsg === '') {
                detailMsg = inner.message;
              }
            }
          } else {
            ap = skipWireField(buf, ap, aw, anySl.end);
          }
        }
      }
    } else {
      pos = skipWireField(buf, pos, wire, end);
    }
  }

  let parsedMsgCode: number = 0;
  if (!hasDetailCode && /^-?\d+$/.test(message.trim())) {
    const n: number = Number(message.trim());
    if (Number.isFinite(n)) {
      parsedMsgCode = Math.floor(n);
    }
  }
  const bizCode: number = hasDetailCode ? detailCode : (parsedMsgCode !== 0 ? parsedMsgCode : code);
  const finalMsg: string = detailMsg !== '' ? detailMsg : message;
  return { grpcStatus: code, bizCode: bizCode, message: finalMsg };
}

/** 解析 gRPC 响应头中的 `grpc-status` / `grpc-message` / `grpc-status-details-bin` */
export function decodeGrpcStatusFromHeaders(headers: Record<string, string>): GrpcStatusDecoded {
  const statusRaw: string = (headers['grpc-status'] ?? '').trim();
  const grpcStatus: number = statusRaw !== '' && /^-?\d+$/.test(statusRaw) ? Number(statusRaw) : -1;
  const detailsBin: string = (headers['grpc-status-details-bin'] ?? '').trim();
  const rawMsg: string = (headers['grpc-message'] ?? '').trim();
  if (detailsBin !== '') {
    const bytes: Uint8Array = decodeBase64Pure(detailsBin);
    if (bytes.byteLength > 0) {
      const parsed: GrpcStatusDecoded = decodeRpcStatusProto(bytes, 0, bytes.byteLength);
      return {
        grpcStatus: grpcStatus >= 0 ? grpcStatus : parsed.grpcStatus,
        bizCode: parsed.bizCode,
        message: parsed.message !== '' ? parsed.message : rawMsg
      };
    }
  }
  return {
    grpcStatus: grpcStatus,
    bizCode: grpcStatus > 0 ? grpcStatus : 0,
    message: rawMsg
  };
}

/** 判定当前评论读请求是否应优先走未登录 gRPC 通道（未登录且开启「未登录查看全部评论」） */
export function shouldUseGuestReplyGrpc(hasLoginCookie: boolean, guestFullCommentsEnabled: boolean): boolean {
  return !hasLoginCookie && guestFullCommentsEnabled;
}

/**
 * 评论游标缓存的 3 态通道标识（彻底隔离已登录 Web `'1'` / 游客 gRPC `'g'` / 游客 Web `'0'`，
 * 避免登录状态切换或中途在设置开关「未登录查看全部评论」时游标串台）。
 */
export function replyCursorChannelTag(hasLoginCookie: boolean, guestFullCommentsEnabled: boolean): string {
  if (hasLoginCookie) {
    return '1';
  }
  return guestFullCommentsEnabled ? 'g' : '0';
}
