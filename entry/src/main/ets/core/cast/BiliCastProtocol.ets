/**
 * B 站电视端「云视听小电视」（NirvanaControl UPnP 扩展 + NVA/1.0 哔哩必连二进制协议）纯逻辑编解码器：
 * - 零 HarmonyOS SDK 依赖，支持在 Node.js 回归单测与鸿蒙运行时直接同源执行；
 * - 严格按官方云视听小电视（com.xiaodianshi.tv.yst 1.8.9/1.9.0+）与开源接收端（Macast / NeoBV / DanmuTV）协议实现：
 *   1) NirvanaControl DIDL upnp:longDescription 编码：UTF-8 JSON -> RFC 1951 Raw DEFLATE -> AES-128-CBC/PKCS7 -> 无填充 base64url；
 *   2) _nva_ext_= URI 标记附加/剥离（保留原直链与代理查询参数，零账号凭据外泄）；
 *   3) NVA/1.0 握手头（SETUP/RESTORE）与二进制长连接帧（0xE0 指令 / 0xC0 回复 / 0xE4 心跳）编解码及增量流解析；
 *   4) UPnP 设备描述 XML 解析（识别 NirvanaControl:3、同主机安全校验、ottVersion、真实端口与乐播旧 _urn 相对路径）；
 *   5) 投屏通道智能分流决策（云视听小电视官方通道 / Macast NVA / 手动 IP NVA / 普通 DLNA）。
 */

export const BILI_NIRVANA_URN_V3: string = 'urn:app-bilibili-com:service:NirvanaControl:3';
export const BILI_NIRVANA_LEGACY_URN_V3: string = 'urn:schemas-upnp-org:service:NirvanaControl:3';
export const NVA_PROJECTION_PATH: string = '/nva/projection';
export const NVA_LEGACY_PROJECTION_PATH: string = '/projection';
export const NVA_DEFAULT_PORT: number = 9958;
export const NVA_PROTOCOL_MOBILE_VERSION: number = 6240000;

export const NVA_FRAME_CMD: number = 0xE0;
export const NVA_FRAME_REPLY: number = 0xC0;
export const NVA_FRAME_PING: number = 0xE4;

const NVA_MAX_BODY_BYTES: number = 128 * 1024;
const NVA_EXT_PROTO_KEY: string = '1pzhA828t4i.6Oq@';
const NVA_USER_AGENT: string = 'Linux/3.0.0 UPnP/1.0 Platinum/1.0.5.13';
const DEFAULT_AVT_URN: string = 'urn:schemas-upnp-org:service:AVTransport:1';
const DEFAULT_RC_URN: string = 'urn:schemas-upnp-org:service:RenderingControl:1';

const B64URL_ALPHABET: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';

// =========================================================================
// 1. 纯 ArkTS UTF-8 & Base64URL 编解码
// =========================================================================

export function utf8EncodeBytes(text: string): Uint8Array {
  const out: number[] = [];
  for (let i = 0; i < text.length; i++) {
    let cp: number = text.charCodeAt(i);
    if (cp >= 0xD800 && cp <= 0xDBFF && i + 1 < text.length) {
      const lo: number = text.charCodeAt(i + 1);
      if (lo >= 0xDC00 && lo <= 0xDFFF) {
        cp = ((cp - 0xD800) << 10) + (lo - 0xDC00) + 0x10000;
        i++;
      }
    }
    if (cp < 0x80) {
      out.push(cp);
    } else if (cp < 0x800) {
      out.push(0xC0 | (cp >> 6), 0x80 | (cp & 0x3F));
    } else if (cp < 0x10000) {
      out.push(0xE0 | (cp >> 12), 0x80 | ((cp >> 6) & 0x3F), 0x80 | (cp & 0x3F));
    } else {
      out.push(
        0xF0 | (cp >> 18),
        0x80 | ((cp >> 12) & 0x3F),
        0x80 | ((cp >> 6) & 0x3F),
        0x80 | (cp & 0x3F)
      );
    }
  }
  const arr: Uint8Array = new Uint8Array(out.length);
  for (let i = 0; i < out.length; i++) {
    arr[i] = out[i];
  }
  return arr;
}

export function utf8DecodeBytes(bytes: Uint8Array, start: number = 0, end: number = -1): string {
  const limit: number = end < 0 || end > bytes.length ? bytes.length : end;
  let i: number = Math.max(0, start);
  let out: string = '';
  while (i < limit) {
    const b0: number = bytes[i++];
    if (b0 < 0x80) {
      out += String.fromCharCode(b0);
    } else if ((b0 & 0xE0) === 0xC0 && i < limit) {
      const b1: number = bytes[i++];
      out += String.fromCharCode(((b0 & 0x1F) << 6) | (b1 & 0x3F));
    } else if ((b0 & 0xF0) === 0xE0 && i + 1 < limit) {
      const b1: number = bytes[i++];
      const b2: number = bytes[i++];
      out += String.fromCharCode(((b0 & 0x0F) << 12) | ((b1 & 0x3F) << 6) | (b2 & 0x3F));
    } else if ((b0 & 0xF8) === 0xF0 && i + 2 < limit) {
      const b1: number = bytes[i++];
      const b2: number = bytes[i++];
      const b3: number = bytes[i++];
      let cp: number = ((b0 & 0x07) << 18) | ((b1 & 0x3F) << 12) | ((b2 & 0x3F) << 6) | (b3 & 0x3F);
      cp -= 0x10000;
      out += String.fromCharCode(0xD800 + (cp >> 10), 0xDC00 + (cp & 0x3FF));
    } else {
      out += '\uFFFD';
    }
  }
  return out;
}

export function base64UrlEncodeNoPad(bytes: Uint8Array): string {
  let out: string = '';
  const len: number = bytes.length;
  for (let i = 0; i < len; i += 3) {
    const b0: number = bytes[i];
    const has1: boolean = i + 1 < len;
    const has2: boolean = i + 2 < len;
    const b1: number = has1 ? bytes[i + 1] : 0;
    const b2: number = has2 ? bytes[i + 2] : 0;
    out += B64URL_ALPHABET.charAt(b0 >> 2);
    out += B64URL_ALPHABET.charAt(((b0 & 0x03) << 4) | (b1 >> 4));
    if (has1) {
      out += B64URL_ALPHABET.charAt(((b1 & 0x0F) << 2) | (b2 >> 6));
    }
    if (has2) {
      out += B64URL_ALPHABET.charAt(b2 & 0x3F);
    }
  }
  return out;
}

export function base64UrlDecode(text: string): Uint8Array | null {
  const clean: string = text.replace(/\s+/g, '').replace(/=+$/, '');
  if (clean.length === 0 || (clean.length % 4) === 1) {
    return null;
  }
  const vals: number[] = [];
  for (let i = 0; i < clean.length; i++) {
    const ch: string = clean.charAt(i);
    let idx: number = B64URL_ALPHABET.indexOf(ch);
    if (idx < 0) {
      if (ch === '+') {
        idx = 62;
      } else if (ch === '/') {
        idx = 63;
      } else {
        return null;
      }
    }
    vals.push(idx);
  }
  const byteLen: number = Math.floor((vals.length * 3) / 4);
  const out: Uint8Array = new Uint8Array(byteLen);
  let oi: number = 0;
  for (let i = 0; i < vals.length; i += 4) {
    const v0: number = vals[i];
    const v1: number = i + 1 < vals.length ? vals[i + 1] : 0;
    const v2: number = i + 2 < vals.length ? vals[i + 2] : 0;
    const v3: number = i + 3 < vals.length ? vals[i + 3] : 0;
    if (oi < byteLen) {
      out[oi++] = ((v0 << 2) | (v1 >> 4)) & 0xFF;
    }
    if (oi < byteLen) {
      out[oi++] = (((v1 & 0x0F) << 4) | (v2 >> 2)) & 0xFF;
    }
    if (oi < byteLen) {
      out[oi++] = (((v2 & 0x03) << 6) | v3) & 0xFF;
    }
  }
  return out;
}

// =========================================================================
// 2. 纯 ArkTS RFC 1951 Raw DEFLATE 封装（标准非压缩存储块 BTYPE=00）
// =========================================================================

/**
 * 生成 RFC 1951 Section 3.2.4 兼容的 Raw DEFLATE 字节流：
 * - 不含 zlib 2 字节头与 Adler-32 尾，100% 兼容 Java Inflater(true) / zlib inflateInit2(-15) / Node inflateRawSync。
 */
export function deflateRawStored(input: Uint8Array): Uint8Array {
  const maxBlock: number = 65535;
  const blockCount: number = input.length === 0 ? 1 : Math.ceil(input.length / maxBlock);
  const out: Uint8Array = new Uint8Array(input.length + blockCount * 5);
  let inOff: number = 0;
  let outOff: number = 0;
  for (let b = 0; b < blockCount; b++) {
    const remain: number = input.length - inOff;
    const len: number = remain > maxBlock ? maxBlock : remain;
    const isFinal: boolean = b === blockCount - 1;
    const nlen: number = (~len) & 0xFFFF;
    out[outOff++] = isFinal ? 0x01 : 0x00;
    out[outOff++] = len & 0xFF;
    out[outOff++] = (len >> 8) & 0xFF;
    out[outOff++] = nlen & 0xFF;
    out[outOff++] = (nlen >> 8) & 0xFF;
    for (let i = 0; i < len; i++) {
      out[outOff++] = input[inOff++];
    }
  }
  return out;
}

// =========================================================================
// 3. 纯 ArkTS FIPS 197 AES-128-CBC / PKCS#7（用于 B 站 UPnP 扩展元数据兼容编码）
// =========================================================================

const AES_SBOX: number[] = [
  0x63, 0x7c, 0x77, 0x7b, 0xf2, 0x6b, 0x6f, 0xc5, 0x30, 0x01, 0x67, 0x2b, 0xfe, 0xd7, 0xab, 0x76,
  0xca, 0x82, 0xc9, 0x7d, 0xfa, 0x59, 0x47, 0xf0, 0xad, 0xd4, 0xa2, 0xaf, 0x9c, 0xa4, 0x72, 0xc0,
  0xb7, 0xfd, 0x93, 0x26, 0x36, 0x3f, 0xf7, 0xcc, 0x34, 0xa5, 0xe5, 0xf1, 0x71, 0xd8, 0x31, 0x15,
  0x04, 0xc7, 0x23, 0xc3, 0x18, 0x96, 0x05, 0x9a, 0x07, 0x12, 0x80, 0xe2, 0xeb, 0x27, 0xb2, 0x75,
  0x09, 0x83, 0x2c, 0x1a, 0x1b, 0x6e, 0x5a, 0xa0, 0x52, 0x3b, 0xd6, 0xb3, 0x29, 0xe3, 0x2f, 0x84,
  0x53, 0xd1, 0x00, 0xed, 0x20, 0xfc, 0xb1, 0x5b, 0x6a, 0xcb, 0xbe, 0x39, 0x4a, 0x4c, 0x58, 0xcf,
  0xd0, 0xef, 0xaa, 0xfb, 0x43, 0x4d, 0x33, 0x85, 0x45, 0xf9, 0x02, 0x7f, 0x50, 0x3c, 0x9f, 0xa8,
  0x51, 0xa3, 0x40, 0x8f, 0x92, 0x9d, 0x38, 0xf5, 0xbc, 0xb6, 0xda, 0x21, 0x10, 0xff, 0xf3, 0xd2,
  0xcd, 0x0c, 0x13, 0xec, 0x5f, 0x97, 0x44, 0x17, 0xc4, 0xa7, 0x7e, 0x3d, 0x64, 0x5d, 0x19, 0x73,
  0x60, 0x81, 0x4f, 0xdc, 0x22, 0x2a, 0x90, 0x88, 0x46, 0xee, 0xb8, 0x14, 0xde, 0x5e, 0x0b, 0xdb,
  0xe0, 0x32, 0x3a, 0x0a, 0x49, 0x06, 0x24, 0x5c, 0xc2, 0xd3, 0xac, 0x62, 0x91, 0x95, 0xe4, 0x79,
  0xe7, 0xc8, 0x37, 0x6d, 0x8d, 0xd5, 0x4e, 0xa9, 0x6c, 0x56, 0xf4, 0xea, 0x65, 0x7a, 0xae, 0x08,
  0xba, 0x78, 0x25, 0x2e, 0x1c, 0xa6, 0xb4, 0xc6, 0xe8, 0xdd, 0x74, 0x1f, 0x4b, 0xbd, 0x8b, 0x8a,
  0x70, 0x3e, 0xb5, 0x66, 0x48, 0x03, 0xf6, 0x0e, 0x61, 0x35, 0x57, 0xb9, 0x86, 0xc1, 0x1d, 0x9e,
  0xe1, 0xf8, 0x98, 0x11, 0x69, 0xd9, 0x8e, 0x94, 0x9b, 0x1e, 0x87, 0xe9, 0xce, 0x55, 0x28, 0xdf,
  0x8c, 0xa1, 0x89, 0x0d, 0xbf, 0xe6, 0x42, 0x68, 0x41, 0x99, 0x2d, 0x0f, 0xb0, 0x54, 0xbb, 0x16
];

const AES_INV_SBOX: number[] = [
  0x52, 0x09, 0x6a, 0xd5, 0x30, 0x36, 0xa5, 0x38, 0xbf, 0x40, 0xa3, 0x9e, 0x81, 0xf3, 0xd7, 0xfb,
  0x7c, 0xe3, 0x39, 0x82, 0x9b, 0x2f, 0xff, 0x87, 0x34, 0x8e, 0x43, 0x44, 0xc4, 0xde, 0xe9, 0xcb,
  0x54, 0x7b, 0x94, 0x32, 0xa6, 0xc2, 0x23, 0x3d, 0xee, 0x4c, 0x95, 0x0b, 0x42, 0xfa, 0xc3, 0x4e,
  0x08, 0x2e, 0xa1, 0x66, 0x28, 0xd9, 0x24, 0xb2, 0x76, 0x5b, 0xa2, 0x49, 0x6d, 0x8b, 0xd1, 0x25,
  0x72, 0xf8, 0xf6, 0x64, 0x86, 0x68, 0x98, 0x16, 0xd4, 0xa4, 0x5c, 0xcc, 0x5d, 0x65, 0xb6, 0x92,
  0x6c, 0x70, 0x48, 0x50, 0xfd, 0xed, 0xb9, 0xda, 0x5e, 0x15, 0x46, 0x57, 0xa7, 0x8d, 0x9d, 0x84,
  0x90, 0xd8, 0xab, 0x00, 0x8c, 0xbc, 0xd3, 0x0a, 0xf7, 0xe4, 0x58, 0x05, 0xb8, 0xb3, 0x45, 0x06,
  0xd0, 0x2c, 0x1e, 0x8f, 0xca, 0x3f, 0x0f, 0x02, 0xc1, 0xaf, 0xbd, 0x03, 0x01, 0x13, 0x8a, 0x6b,
  0x3a, 0x91, 0x11, 0x41, 0x4f, 0x67, 0xdc, 0xea, 0x97, 0xf2, 0xcf, 0xce, 0xf0, 0xb4, 0xe6, 0x73,
  0x96, 0xac, 0x74, 0x22, 0xe7, 0xad, 0x35, 0x85, 0xe2, 0xf9, 0x37, 0xe8, 0x1c, 0x75, 0xdf, 0x6e,
  0x47, 0xf1, 0x1a, 0x71, 0x1d, 0x29, 0xc5, 0x89, 0x6f, 0xb7, 0x62, 0x0e, 0xaa, 0x18, 0xbe, 0x1b,
  0xfc, 0x56, 0x3e, 0x4b, 0xc6, 0xd2, 0x79, 0x20, 0x9a, 0xdb, 0xc0, 0xfe, 0x78, 0xcd, 0x5a, 0xf4,
  0x1f, 0xdd, 0xa8, 0x33, 0x88, 0x07, 0xc7, 0x31, 0xb1, 0x12, 0x10, 0x59, 0x27, 0x80, 0xec, 0x5f,
  0x60, 0x51, 0x7f, 0xa9, 0x19, 0xb5, 0x4a, 0x0d, 0x2d, 0xe5, 0x7a, 0x9f, 0x93, 0xc9, 0x9c, 0xef,
  0xa0, 0xe0, 0x3b, 0x4d, 0xae, 0x2a, 0xf5, 0xb0, 0xc8, 0xeb, 0xbb, 0x3c, 0x83, 0x53, 0x99, 0x61,
  0x17, 0x2b, 0x04, 0x7e, 0xba, 0x77, 0xd6, 0x26, 0xe1, 0x69, 0x14, 0x63, 0x55, 0x21, 0x0c, 0x7d
];

const AES_RCON: number[] = [0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40, 0x80, 0x1B, 0x36];

function aesXtime(a: number): number {
  return ((a << 1) ^ ((a & 0x80) !== 0 ? 0x1B : 0)) & 0xFF;
}

function aesMul(a: number, b: number): number {
  let res: number = 0;
  let aa: number = a & 0xFF;
  let bb: number = b & 0xFF;
  for (let i = 0; i < 8; i++) {
    if ((bb & 1) !== 0) {
      res ^= aa;
    }
    aa = aesXtime(aa);
    bb >>= 1;
  }
  return res;
}

function aes128ExpandKey(key: Uint8Array): Uint8Array {
  const rk: Uint8Array = new Uint8Array(176);
  for (let i = 0; i < 16; i++) {
    rk[i] = key[i];
  }
  let bytesGen: number = 16;
  let rconIdx: number = 0;
  while (bytesGen < 176) {
    let t0: number = rk[bytesGen - 4];
    let t1: number = rk[bytesGen - 3];
    let t2: number = rk[bytesGen - 2];
    let t3: number = rk[bytesGen - 1];
    if ((bytesGen % 16) === 0) {
      const tmp: number = t0;
      t0 = AES_SBOX[t1] ^ AES_RCON[rconIdx++];
      t1 = AES_SBOX[t2];
      t2 = AES_SBOX[t3];
      t3 = AES_SBOX[tmp];
    }
    rk[bytesGen] = rk[bytesGen - 16] ^ t0;
    rk[bytesGen + 1] = rk[bytesGen - 15] ^ t1;
    rk[bytesGen + 2] = rk[bytesGen - 14] ^ t2;
    rk[bytesGen + 3] = rk[bytesGen - 13] ^ t3;
    bytesGen += 4;
  }
  return rk;
}

function aesAddRoundKey(st: Uint8Array, rk: Uint8Array, roundOff: number): void {
  for (let i = 0; i < 16; i++) {
    st[i] ^= rk[roundOff + i];
  }
}

function aesEncryptBlock(block: Uint8Array, rk: Uint8Array): void {
  aesAddRoundKey(block, rk, 0);
  for (let r = 1; r <= 10; r++) {
    for (let i = 0; i < 16; i++) {
      block[i] = AES_SBOX[block[i]];
    }
    // ShiftRows (column-major state)
    let tmp: number = block[1];
    block[1] = block[5];
    block[5] = block[9];
    block[9] = block[13];
    block[13] = tmp;

    tmp = block[2];
    block[2] = block[10];
    block[10] = tmp;
    tmp = block[6];
    block[6] = block[14];
    block[14] = tmp;

    tmp = block[15];
    block[15] = block[11];
    block[11] = block[7];
    block[7] = block[3];
    block[3] = tmp;

    if (r < 10) {
      for (let c = 0; c < 4; c++) {
        const idx: number = c * 4;
        const a0: number = block[idx];
        const a1: number = block[idx + 1];
        const a2: number = block[idx + 2];
        const a3: number = block[idx + 3];
        const t: number = a0 ^ a1 ^ a2 ^ a3;
        block[idx] = a0 ^ t ^ aesXtime(a0 ^ a1);
        block[idx + 1] = a1 ^ t ^ aesXtime(a1 ^ a2);
        block[idx + 2] = a2 ^ t ^ aesXtime(a2 ^ a3);
        block[idx + 3] = a3 ^ t ^ aesXtime(a3 ^ a0);
      }
    }
    aesAddRoundKey(block, rk, r * 16);
  }
}

function aesDecryptBlock(block: Uint8Array, rk: Uint8Array): void {
  aesAddRoundKey(block, rk, 160);
  for (let r = 9; r >= 0; r--) {
    // InvShiftRows
    let tmp: number = block[13];
    block[13] = block[9];
    block[9] = block[5];
    block[5] = block[1];
    block[1] = tmp;

    tmp = block[2];
    block[2] = block[10];
    block[10] = tmp;
    tmp = block[6];
    block[6] = block[14];
    block[14] = tmp;

    tmp = block[3];
    block[3] = block[7];
    block[7] = block[11];
    block[11] = block[15];
    block[15] = tmp;

    for (let i = 0; i < 16; i++) {
      block[i] = AES_INV_SBOX[block[i]];
    }
    aesAddRoundKey(block, rk, r * 16);
    if (r > 0) {
      for (let c = 0; c < 4; c++) {
        const idx: number = c * 4;
        const a0: number = block[idx];
        const a1: number = block[idx + 1];
        const a2: number = block[idx + 2];
        const a3: number = block[idx + 3];
        block[idx] = aesMul(a0, 14) ^ aesMul(a1, 11) ^ aesMul(a2, 13) ^ aesMul(a3, 9);
        block[idx + 1] = aesMul(a0, 9) ^ aesMul(a1, 14) ^ aesMul(a2, 11) ^ aesMul(a3, 13);
        block[idx + 2] = aesMul(a0, 13) ^ aesMul(a1, 9) ^ aesMul(a2, 14) ^ aesMul(a3, 11);
        block[idx + 3] = aesMul(a0, 11) ^ aesMul(a1, 13) ^ aesMul(a2, 9) ^ aesMul(a3, 14);
      }
    }
  }
}

export function aes128CbcEncryptPkcs7(plain: Uint8Array, key: Uint8Array, iv: Uint8Array): Uint8Array {
  const padLen: number = 16 - (plain.length % 16);
  const totalLen: number = plain.length + padLen;
  const rk: Uint8Array = aes128ExpandKey(key);
  const out: Uint8Array = new Uint8Array(totalLen);
  const prev: Uint8Array = new Uint8Array(16);
  for (let i = 0; i < 16; i++) {
    prev[i] = iv[i];
  }
  const block: Uint8Array = new Uint8Array(16);
  for (let off = 0; off < totalLen; off += 16) {
    for (let i = 0; i < 16; i++) {
      const pByte: number = off + i < plain.length ? plain[off + i] : padLen;
      block[i] = pByte ^ prev[i];
    }
    aesEncryptBlock(block, rk);
    for (let i = 0; i < 16; i++) {
      out[off + i] = block[i];
      prev[i] = block[i];
    }
  }
  return out;
}

export function aes128CbcDecryptPkcs7(cipher: Uint8Array, key: Uint8Array, iv: Uint8Array): Uint8Array | null {
  if (cipher.length === 0 || (cipher.length % 16) !== 0) {
    return null;
  }
  const rk: Uint8Array = aes128ExpandKey(key);
  const out: Uint8Array = new Uint8Array(cipher.length);
  const prev: Uint8Array = new Uint8Array(16);
  for (let i = 0; i < 16; i++) {
    prev[i] = iv[i];
  }
  const block: Uint8Array = new Uint8Array(16);
  for (let off = 0; off < cipher.length; off += 16) {
    for (let i = 0; i < 16; i++) {
      block[i] = cipher[off + i];
    }
    aesDecryptBlock(block, rk);
    for (let i = 0; i < 16; i++) {
      out[off + i] = block[i] ^ prev[i];
      prev[i] = cipher[off + i];
    }
  }
  const padLen: number = out[out.length - 1];
  if (padLen < 1 || padLen > 16 || padLen > out.length) {
    return null;
  }
  for (let i = out.length - padLen; i < out.length; i++) {
    if (out[i] !== padLen) {
      return null;
    }
  }
  return out.subarray(0, out.length - padLen);
}

// =========================================================================
// 4. B 站官方 NirvanaControl 投影元数据编解码（DIDL upnp:longDescription + _nva_ext_=）
// =========================================================================

export interface BiliProjectionPayloadInput {
  aid: number;
  cid: number;
  epId: number;
  seasonId: number;
  roomId: number;
  isLive: boolean;
  startSec: number;
  qn: number;
  danmaku: boolean;
  speed: number;
  autoNext?: boolean;
}

/**
 * 组装云视听小电视 NirvanaControl 官方投屏元数据对象（零账号凭据，仅含视频/直播身份与弹幕/进度偏好）：
 * - an=false 保留发送端直链/防403代理流播放，同时触发电视端按 aid/cid/roomId 自动拉取并渲染原生弹幕；
 * - io 控制起播初始弹幕开关，danmakuSwitchSave 保存弹幕开关偏好；
 * - mv=6240000 声明 seekTs/sk 采用秒为单位，避免被旧版本分支误按毫秒缩小 1000 倍。
 */
export function buildBiliProjectionJsonObject(input: BiliProjectionPayloadInput): Record<string, Object> | null {
  const aid: number = Math.max(0, Math.floor(input.aid));
  const cid: number = Math.max(0, Math.floor(input.cid));
  const epId: number = Math.max(0, Math.floor(input.epId));
  // 仅 PGC 番剧/影视（epId > 0）携带 seasonId/sid，避免 UGC 合集 season_id 被电视端误判为番剧季 ID
  const seasonId: number = epId > 0 ? Math.max(0, Math.floor(input.seasonId)) : 0;
  const roomId: number = Math.max(0, Math.floor(input.roomId));
  if (input.isLive) {
    if (roomId <= 0) {
      return null;
    }
  } else {
    if (cid <= 0 || (epId <= 0 && aid <= 0)) {
      return null;
    }
  }
  const contentType: number = input.isLive ? 3 : (epId > 0 ? 1 : 0);
  const posSec: number = input.isLive ? 0 : Math.max(0, Math.floor(input.startSec));
  const safeQn: number = Math.max(0, Math.floor(input.qn));
  const rawSpd: number = Number.isFinite(input.speed) && input.speed > 0 ? input.speed : 1;
  const safeSpeed: number = Math.max(0.5, Math.min(2.0, Math.round(rawSpd * 100) / 100));
  const oid: number = input.isLive ? roomId : (epId > 0 ? epId : aid);

  const payload: Record<string, Object> = {};
  payload['aid'] = input.isLive ? 0 : aid;
  payload['cid'] = input.isLive ? 0 : cid;
  payload['oid'] = oid;
  payload['eid'] = input.isLive ? 0 : epId;
  payload['sid'] = input.isLive ? 0 : seasonId;
  payload['ct'] = contentType;
  payload['epId'] = input.isLive ? 0 : epId;
  payload['seasonId'] = input.isLive ? 0 : seasonId;
  if (input.isLive) {
    payload['roomId'] = roomId;
  }
  payload['an'] = input.autoNext === true;
  payload['io'] = input.danmaku;
  payload['mv'] = NVA_PROTOCOL_MOBILE_VERSION;
  payload['sk'] = String(posSec);
  payload['seekTs'] = posSec;
  payload['qn'] = safeQn;
  payload['userDesireQn'] = safeQn;
  payload['userDesireSpeed'] = safeSpeed;
  payload['danmakuSwitchSave'] = input.danmaku;
  payload['proj_type'] = 1;
  return payload;
}

/**
 * 将官方投屏元数据编码为 DIDL `<upnp:longDescription>` 密文：
 * UTF-8 JSON -> Raw DEFLATE -> AES-128-CBC/PKCS7(protocol key/IV) -> 无填充 base64url。
 */
export function encodeBiliProjectionExt(input: BiliProjectionPayloadInput): string {
  const obj: Record<string, Object> | null = buildBiliProjectionJsonObject(input);
  if (obj === null) {
    return '';
  }
  const rawJson: Uint8Array = utf8EncodeBytes(JSON.stringify(obj));
  const compressed: Uint8Array = deflateRawStored(rawJson);
  const keyBytes: Uint8Array = utf8EncodeBytes(NVA_EXT_PROTO_KEY);
  const encrypted: Uint8Array = aes128CbcEncryptPkcs7(compressed, keyBytes, keyBytes);
  return base64UrlEncodeNoPad(encrypted);
}

/** 为直链/代理流 URI 附加空 `_nva_ext_=` 标识（云视听小电视据此识别官方扩展并由 NirvanaUtil 剥离后再拉流） */
export function appendNirvanaUriMarker(mediaUrl: string): string {
  const clean: string = mediaUrl.trim();
  if (clean === '') {
    return '';
  }
  const qIdx: number = clean.indexOf('?');
  if (qIdx >= 0) {
    const query: string = clean.substring(qIdx + 1);
    if (/(?:^|&)_nva_ext_(?:=|&|$)/.test(query)) {
      return clean;
    }
    return query === '' ? (clean + '_nva_ext_=') : (clean + '&_nva_ext_=');
  }
  return clean + '?_nva_ext_=';
}

export function stripNirvanaUriMarker(mediaUrl: string): string {
  const clean: string = mediaUrl.trim();
  if (clean.endsWith('?_nva_ext_=')) {
    return clean.substring(0, clean.length - '?_nva_ext_='.length);
  }
  if (clean.endsWith('&_nva_ext_=')) {
    return clean.substring(0, clean.length - '&_nva_ext_='.length);
  }
  return clean;
}

// =========================================================================
// 5. NVA/1.0 哔哩必连 TCP 握手与二进制帧（0xE0 / 0xC0 / 0xE4）编解码
// =========================================================================

export interface NvaHandshakeParseResult {
  complete: boolean;
  ok: boolean;
  statusLine: string;
  session: string;
  uuid: string;
  nvaVersion: string;
  contentLength: string;
  remaining: Uint8Array;
}

export interface NvaParsedFrame {
  kind: 'ping' | 'command' | 'reply';
  counter: number;
  method: string;
  params: Record<string, Object> | null;
  rawJson: string;
}

export function generateNvaClientUuid(): string {
  const alphabet: string = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  let out: string = 'Y';
  for (let i = 0; i < 35; i++) {
    const idx: number = Math.floor(Math.random() * alphabet.length);
    out += alphabet.charAt(idx);
  }
  return out;
}

export function generateNvaSessionId(): string {
  const hex: string = '0123456789abcdef';
  const gen = (n: number): string => {
    let s: string = '';
    for (let i = 0; i < n; i++) {
      s += hex.charAt(Math.floor(Math.random() * 16));
    }
    return s;
  };
  const variant: string = hex.charAt(8 + Math.floor(Math.random() * 4));
  return gen(8) + '-' + gen(4) + '-4' + gen(3) + '-' + variant + gen(3) + '-' + gen(12);
}

export function normalizeNvaDeviceUuid(raw: string): string {
  const low: string = raw.trim().toLowerCase();
  const bare: string = low.startsWith('uuid:') ? low.substring(5) : low;
  return /^[a-z0-9_-]+$/.test(bare) ? bare : '';
}

export function buildNvaHandshakeRequest(
  method: 'SETUP' | 'RESTORE',
  path: string,
  host: string,
  port: number,
  sessionId: string,
  clientUuid: string
): string {
  const safePath: string = path.startsWith('/') ? path : ('/' + path);
  const safePort: number = port > 0 ? Math.floor(port) : NVA_DEFAULT_PORT;
  return (
    method + ' ' + safePath + ' NVA/1.0\r\n' +
    'Session: ' + sessionId + '\r\n' +
    'NvaVersion: 1\r\n' +
    'Connection: Keep-Alive\r\n' +
    'UUID: ' + clientUuid + '\r\n' +
    'User-Agent: ' + NVA_USER_AGENT + '\r\n' +
    'Host: ' + host + ':' + String(safePort) + '\r\n\r\n'
  );
}

export function parseNvaHandshakeResponse(rawBytes: Uint8Array): NvaHandshakeParseResult {
  let sepIdx: number = -1;
  for (let i = 0; i + 3 < rawBytes.length; i++) {
    if (rawBytes[i] === 0x0D && rawBytes[i + 1] === 0x0A &&
      rawBytes[i + 2] === 0x0D && rawBytes[i + 3] === 0x0A) {
      sepIdx = i;
      break;
    }
  }
  if (sepIdx < 0) {
    return {
      complete: false,
      ok: false,
      statusLine: '',
      session: '',
      uuid: '',
      nvaVersion: '',
      contentLength: '',
      remaining: new Uint8Array(0)
    };
  }
  const headText: string = utf8DecodeBytes(rawBytes, 0, sepIdx);
  const remaining: Uint8Array = rawBytes.subarray(sepIdx + 4);
  const lines: string[] = headText.split('\r\n');
  const statusLine: string = lines.length > 0 ? lines[0].trim() : '';
  const headers: Record<string, string> = {};
  for (let i = 1; i < lines.length; i++) {
    const ln: string = lines[i];
    const col: number = ln.indexOf(':');
    if (col > 0) {
      headers[ln.substring(0, col).trim().toLowerCase()] = ln.substring(col + 1).trim();
    }
  }
  const statusOk: boolean = /^NVA\/1\.0\s+20[01](?:\s|$)/i.test(statusLine);
  return {
    complete: true,
    ok: statusOk,
    statusLine: statusLine,
    session: headers['session'] ?? '',
    uuid: headers['uuid'] ?? '',
    nvaVersion: headers['nvaversion'] ?? '',
    contentLength: headers['content-length'] ?? '0',
    remaining: remaining
  };
}

function writeUint32BE(buf: Uint8Array, offset: number, value: number): void {
  const v: number = value >>> 0;
  buf[offset] = (v >>> 24) & 0xFF;
  buf[offset + 1] = (v >>> 16) & 0xFF;
  buf[offset + 2] = (v >>> 8) & 0xFF;
  buf[offset + 3] = v & 0xFF;
}

function readUint32BE(buf: Uint8Array, offset: number): number {
  return (
    ((buf[offset] << 24) >>> 0) +
    ((buf[offset + 1] << 16) >>> 0) +
    ((buf[offset + 2] << 8) >>> 0) +
    (buf[offset + 3] >>> 0)
  );
}

/** 编码 NVA/1.0 二进制指令帧（0xE0） */
export function encodeNvaCommandFrame(
  counter: number,
  method: string,
  params?: Record<string, Object> | null
): Uint8Array {
  const cmdBytes: Uint8Array = utf8EncodeBytes(method);
  const hasParams: boolean = params !== undefined && params !== null;
  const jsonBytes: Uint8Array = hasParams ? utf8EncodeBytes(JSON.stringify(params)) : new Uint8Array(0);
  const totalLen: number = 16 + cmdBytes.length + (hasParams ? (4 + jsonBytes.length) : 0);
  const out: Uint8Array = new Uint8Array(totalLen);
  out[0] = NVA_FRAME_CMD;
  out[1] = hasParams ? 3 : 2;
  writeUint32BE(out, 2, counter);
  out[6] = 0x01;
  out[7] = 0x07;
  // "Command"
  out[8] = 0x43;
  out[9] = 0x6F;
  out[10] = 0x6D;
  out[11] = 0x6D;
  out[12] = 0x61;
  out[13] = 0x6E;
  out[14] = 0x64;
  out[15] = cmdBytes.length & 0xFF;
  for (let i = 0; i < cmdBytes.length; i++) {
    out[16 + i] = cmdBytes[i];
  }
  if (hasParams) {
    const bodyOff: number = 16 + cmdBytes.length;
    writeUint32BE(out, bodyOff, jsonBytes.length);
    for (let i = 0; i < jsonBytes.length; i++) {
      out[bodyOff + 4 + i] = jsonBytes[i];
    }
  }
  return out;
}

/** 编码 NVA/1.0 二进制回复帧（0xC0） */
export function encodeNvaReplyFrame(
  counter: number,
  params?: Record<string, Object> | null
): Uint8Array {
  const hasParams: boolean = params !== undefined && params !== null;
  if (!hasParams) {
    const out: Uint8Array = new Uint8Array(6);
    out[0] = NVA_FRAME_REPLY;
    out[1] = 0;
    writeUint32BE(out, 2, counter);
    return out;
  }
  const jsonBytes: Uint8Array = utf8EncodeBytes(JSON.stringify(params));
  const out: Uint8Array = new Uint8Array(10 + jsonBytes.length);
  out[0] = NVA_FRAME_REPLY;
  out[1] = 1;
  writeUint32BE(out, 2, counter);
  writeUint32BE(out, 6, jsonBytes.length);
  for (let i = 0; i < jsonBytes.length; i++) {
    out[10 + i] = jsonBytes[i];
  }
  return out;
}

/** 编码 NVA/1.0 心跳帧（0xE4） */
export function encodeNvaPingFrame(counter: number): Uint8Array {
  const out: Uint8Array = new Uint8Array(6);
  out[0] = NVA_FRAME_PING;
  out[1] = 0;
  writeUint32BE(out, 2, counter);
  return out;
}

function tryParseJsonRecord(raw: string): Record<string, Object> | null {
  const trimmed: string = raw.trim();
  if (trimmed === '') {
    return null;
  }
  try {
    const parsed: Object = JSON.parse(trimmed) as Object;
    if (parsed !== null && typeof parsed === 'object' && !Array.isArray(parsed)) {
      return parsed as Record<string, Object>;
    }
  } catch (_e) {
  }
  return null;
}

/** NVA/1.0 增量二进制帧流解析器（兼容拆包/粘包与任意 1..8 属性对） */
export class NvaFrameStreamParser {
  private cache: Uint8Array = new Uint8Array(0);

  reset(): void {
    this.cache = new Uint8Array(0);
  }

  push(chunk: Uint8Array): NvaParsedFrame[] {
    if (chunk.length > 0) {
      const merged: Uint8Array = new Uint8Array(this.cache.length + chunk.length);
      merged.set(this.cache, 0);
      merged.set(chunk, this.cache.length);
      this.cache = merged;
    }
    const out: NvaParsedFrame[] = [];
    const data: Uint8Array = this.cache;
    const len: number = data.length;
    let idx: number = 0;

    while (idx < len) {
      if (len - idx < 6) {
        break;
      }
      const marker: number = data[idx];
      if (marker !== NVA_FRAME_CMD && marker !== NVA_FRAME_REPLY && marker !== NVA_FRAME_PING) {
        idx += 1;
        continue;
      }
      const argc: number = data[idx + 1];
      const counter: number = readUint32BE(data, idx + 2);

      if (marker === NVA_FRAME_PING) {
        if (argc !== 0) {
          idx += 1;
          continue;
        }
        out.push({ kind: 'ping', counter: counter, method: '', params: null, rawJson: '' });
        idx += 6;
        continue;
      }

      if (marker === NVA_FRAME_CMD) {
        if (argc !== 2 && argc !== 3) {
          idx += 1;
          continue;
        }
        if (len - idx < 7) {
          break;
        }
        const attrCount: number = data[idx + 6];
        if (attrCount < 1 || attrCount > 8) {
          idx += 1;
          continue;
        }
        let cursor: number = idx + 7;
        let incomplete: boolean = false;
        let cmdMethod: string = '';
        for (let a = 0; a < attrCount; a++) {
          if (cursor >= len) {
            incomplete = true;
            break;
          }
          const kLen: number = data[cursor++];
          if (cursor + kLen >= len) {
            incomplete = true;
            break;
          }
          const keyStr: string = utf8DecodeBytes(data, cursor, cursor + kLen);
          cursor += kLen;
          const vLen: number = data[cursor++];
          if (cursor + vLen > len) {
            incomplete = true;
            break;
          }
          const valStr: string = utf8DecodeBytes(data, cursor, cursor + vLen);
          cursor += vLen;
          if (keyStr === 'Command') {
            cmdMethod = valStr;
          }
        }
        if (incomplete) {
          break;
        }
        if (cmdMethod === '') {
          idx += 1;
          continue;
        }
        if (argc === 2) {
          out.push({ kind: 'command', counter: counter, method: cmdMethod, params: null, rawJson: '' });
          idx = cursor;
          continue;
        }
        if (len - cursor < 4) {
          break;
        }
        const bodyLen: number = readUint32BE(data, cursor);
        if (bodyLen > NVA_MAX_BODY_BYTES) {
          idx += 1;
          continue;
        }
        if (len - cursor - 4 < bodyLen) {
          break;
        }
        const rawJson: string = utf8DecodeBytes(data, cursor + 4, cursor + 4 + bodyLen);
        out.push({
          kind: 'command',
          counter: counter,
          method: cmdMethod,
          params: tryParseJsonRecord(rawJson),
          rawJson: rawJson
        });
        idx = cursor + 4 + bodyLen;
        continue;
      }

      // NVA_FRAME_REPLY (0xC0)
      if (argc !== 0 && argc !== 1) {
        idx += 1;
        continue;
      }
      if (argc === 0) {
        out.push({ kind: 'reply', counter: counter, method: '', params: null, rawJson: '' });
        idx += 6;
        continue;
      }
      if (len - idx < 10) {
        break;
      }
      const replyLen: number = readUint32BE(data, idx + 6);
      if (replyLen > NVA_MAX_BODY_BYTES) {
        idx += 1;
        continue;
      }
      if (len - idx - 10 < replyLen) {
        break;
      }
      const rawJson: string = utf8DecodeBytes(data, idx + 10, idx + 10 + replyLen);
      out.push({
        kind: 'reply',
        counter: counter,
        method: '',
        params: tryParseJsonRecord(rawJson),
        rawJson: rawJson
      });
      idx += 10 + replyLen;
    }

    this.cache = idx < len ? data.slice(idx) : new Uint8Array(0);
    return out;
  }
}

/** 构造 NVA/1.0 Play / PlayUrl 的 content 载荷（同时兼容下划线与驼峰字段，适配小电视与 Macast） */
export function buildNvaContentParams(input: BiliProjectionPayloadInput): Record<string, Object> {
  const aid: number = Math.max(0, Math.floor(input.aid));
  const cid: number = Math.max(0, Math.floor(input.cid));
  const epId: number = Math.max(0, Math.floor(input.epId));
  const seasonId: number = epId > 0 ? Math.max(0, Math.floor(input.seasonId)) : 0;
  const oid: number = epId > 0 ? epId : aid;
  const posSec: number = Math.max(0, Math.floor(input.startSec));
  const safeQn: number = Math.max(0, Math.floor(input.qn));
  const rawSpd: number = Number.isFinite(input.speed) && input.speed > 0 ? input.speed : 1;
  const safeSpeed: number = Math.max(0.5, Math.min(2.0, Math.round(rawSpd * 100) / 100));

  const content: Record<string, Object> = {};
  content['aid'] = String(aid);
  content['cid'] = String(cid);
  content['oid'] = String(oid);
  content['epId'] = String(epId);
  content['epid'] = String(epId);
  content['seasonId'] = String(seasonId);
  content['season_id'] = String(seasonId);
  content['contentType'] = epId > 0 ? 1 : 0;
  content['content_type'] = epId > 0 ? 1 : 0;
  content['seekTs'] = posSec;
  content['sk'] = String(posSec);
  content['mv'] = NVA_PROTOCOL_MOBILE_VERSION;
  content['current_qn'] = safeQn;
  content['desire_qn'] = safeQn;
  content['userDesireQn'] = safeQn;
  content['isOpen'] = input.danmaku;
  content['io'] = input.danmaku;
  content['danmakuSwitchSave'] = input.danmaku;
  content['userDesireSpeed'] = safeSpeed;
  content['build'] = '106400100';
  return content;
}

export function buildNvaPlayUrlPayload(
  mediaUrl: string,
  title: string,
  input: BiliProjectionPayloadInput
): Record<string, Object> {
  const extObj: Record<string, Object> = {};
  extObj['ver'] = 2;
  extObj['content'] = buildNvaContentParams(input);
  const sep: string = mediaUrl.indexOf('?') >= 0 ? '&' : '?';
  const fullUrl: string = mediaUrl + sep + 'nva_ext=' + encodeURIComponent(JSON.stringify(extObj));
  const out: Record<string, Object> = {};
  out['url'] = fullUrl;
  out['title'] = title;
  return out;
}

// =========================================================================
// 6. UPnP 设备描述 XML 解析、NirvanaControl GetPlayInfo 解析与通道分流规则
// =========================================================================

export interface ParsedUpnpDevice {
  id: string;
  udn: string;
  name: string;
  host: string;
  location: string;
  modelName: string;
  avTransportUrl: string;
  renderingControlUrl: string;
  avTransportServiceType: string;
  renderingControlServiceType: string;
  nirvanaControlUrl: string;
  nirvanaServiceType: string;
  ottVersion: number;
  hasNirvanaService: boolean;
  isMacastNva: boolean;
  supportsNvaTcp: boolean;
  isBiliTv: boolean;
  nvaPort: number;
  serverHeader: string;
}

export interface NirvanaPlayInfo {
  playerStatus: number; // 2/3=loading, 4=playing, 5=paused, 6=ended, 7=stopped, 8=error
  positionSec: number;
  durationSec: number;
  danmakuOn: boolean | null;
  aid: number;
  cid: number;
  epId: number;
  seasonId: number;
  roomId: number;
}

export type CastChannelMode = 'nirvana_soap' | 'nva_tcp' | 'dlna_plain';

export interface CastChannelPlan {
  primary: CastChannelMode;
  fallback: CastChannelMode | 'none';
  useNvaControlForSeek: boolean;
}

export interface CastChannelDeviceCaps {
  avTransportUrl: string;
  hasNirvanaService: boolean;
  isMacastNva: boolean;
  supportsNvaTcp: boolean;
  isBiliTv: boolean;
}

export interface CastChannelMediaSummary {
  aid: number;
  cid: number;
  epId: number;
  roomId: number;
  isLive: boolean;
}

function xmlUnescapeSimple(s: string): string {
  return s.replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, "'");
}

function extractXmlTagSimple(xml: string, tag: string): string {
  const re: RegExp = new RegExp('<(?:[\\w-]+:)?' + tag + '(?:\\s[^>]*)?>([\\s\\S]*?)<\\/(?:[\\w-]+:)?' + tag + '>', 'i');
  const m: RegExpExecArray | null = re.exec(xml);
  return m !== null && m.length > 1 ? xmlUnescapeSimple(m[1].trim()) : '';
}

export function extractHostFromHttpUrl(url: string): string {
  const m: RegExpExecArray | null = /^https?:\/\/(?:\[([^\]]+)\]|([^:\/]+))/i.exec(url.trim());
  if (m === null) {
    return '';
  }
  const host: string = (m[1] !== undefined && m[1] !== '' ? m[1] : (m[2] ?? '')).trim();
  return host.toLowerCase();
}

export function parsePortFromHttpUrl(url: string, fallbackPort: number = NVA_DEFAULT_PORT): number {
  const clean: string = url.trim();
  const m: RegExpExecArray | null = /^https?:\/\/(?:\[[^\]]+\]|[^:\/]+):(\d+)/i.exec(clean);
  if (m !== null && m.length > 1) {
    const p: number = Number(m[1]);
    if (Number.isFinite(p) && p > 0 && p <= 65535) {
      return Math.floor(p);
    }
  }
  if (/^https:\/\//i.test(clean)) {
    return 443;
  }
  if (/^http:\/\//i.test(clean)) {
    return 80;
  }
  return fallbackPort;
}

export function isSameDlnaHost(urlA: string, urlB: string): boolean {
  const hA: string = extractHostFromHttpUrl(urlA);
  const hB: string = extractHostFromHttpUrl(urlB);
  return hA !== '' && hA === hB;
}

export function resolveDlnaControlUrl(baseLocation: string, controlPath: string): string {
  let cleanPath: string = controlPath.trim();
  if (cleanPath === '') {
    return '';
  }
  // 兼容旧版乐播等设备声明的 `_urn:schemas-upnp-org:service:...` 相对控制路径
  if (cleanPath.startsWith('_urn:schemas-upnp-org:service:')) {
    cleanPath = './' + cleanPath;
  }
  if (/^https?:\/\//i.test(cleanPath)) {
    return cleanPath;
  }
  const m: RegExpExecArray | null = /^(https?:\/\/[^\/]+)/i.exec(baseLocation.trim());
  const origin: string = m !== null ? m[1] : '';
  if (origin === '') {
    return '';
  }
  if (cleanPath.startsWith('/')) {
    return origin + cleanPath;
  }
  if (cleanPath.startsWith('./')) {
    cleanPath = cleanPath.substring(2);
  }
  const noQuery: string = baseLocation.trim().split('?')[0].split('#')[0];
  if (noQuery.endsWith('/')) {
    return noQuery + cleanPath;
  }
  const lastSlash: number = noQuery.lastIndexOf('/');
  const baseDir: string = lastSlash >= origin.length ? noQuery.substring(0, lastSlash + 1) : (origin + '/');
  return baseDir + cleanPath;
}

/** 解析 UPnP 设备描述 XML，精准识别 AVTransport / RenderingControl / 云视听小电视 NirvanaControl */
export function parseUpnpDeviceDescriptionXml(
  xml: string,
  location: string,
  serverHeader: string = ''
): ParsedUpnpDevice | null {
  if (xml.trim() === '') {
    return null;
  }
  const urlBase: string = extractXmlTagSimple(xml, 'URLBase');
  const resolveBase: string = urlBase !== '' ? urlBase : location;
  const friendlyName: string = extractXmlTagSimple(xml, 'friendlyName');
  const modelName: string = extractXmlTagSimple(xml, 'modelName');
  const udn: string = extractXmlTagSimple(xml, 'UDN');
  const ottStr: string = extractXmlTagSimple(xml, 'ottVersion');
  const ottParsed: number = /^\d+$/.test(ottStr) ? Math.floor(Number(ottStr)) : 0;
  const host: string = extractHostFromHttpUrl(location);
  const lowXml: string = xml.toLowerCase();
  const lowSrv: string = serverHeader.toLowerCase();

  let avTransportUrl: string = '';
  let avTransportUrn: string = '';
  let renderingUrl: string = '';
  let renderingUrn: string = '';
  let nirvanaUrl: string = '';
  let nirvanaUrn: string = '';

  const svcRe: RegExp = /<(?:[\w-]+:)?service(?:\s[^>]*)?>([\s\S]*?)<\/(?:[\w-]+:)?service>/gi;
  let sm: RegExpExecArray | null = svcRe.exec(xml);
  while (sm !== null) {
    const block: string = sm[1];
    const sType: string = extractXmlTagSimple(block, 'serviceType');
    const ctrl: string = extractXmlTagSimple(block, 'controlURL');
    const lowType: string = sType.toLowerCase();
    if (/^urn:schemas-upnp-org:service:avtransport:[1-9][0-9]*$/i.test(sType) && avTransportUrl === '') {
      const resolved: string = resolveDlnaControlUrl(resolveBase, ctrl);
      if (resolved !== '' && isSameDlnaHost(resolved, location)) {
        avTransportUrl = resolved;
        avTransportUrn = sType;
      }
    } else if (lowType.indexOf('avtransport') >= 0 && avTransportUrl === '') {
      const resolved: string = resolveDlnaControlUrl(resolveBase, ctrl);
      if (resolved !== '' && isSameDlnaHost(resolved, location)) {
        avTransportUrl = resolved;
        avTransportUrn = sType !== '' ? sType : DEFAULT_AVT_URN;
      }
    } else if (lowType.indexOf('renderingcontrol') >= 0 && renderingUrl === '') {
      const resolved: string = resolveDlnaControlUrl(resolveBase, ctrl);
      if (resolved !== '' && isSameDlnaHost(resolved, location)) {
        renderingUrl = resolved;
        renderingUrn = sType !== '' ? sType : DEFAULT_RC_URN;
      }
    } else if (/^urn:(?:app-bilibili-com|schemas-upnp-org):service:nirvanacontrol:[1-9][0-9]*$/i.test(sType) && nirvanaUrl === '') {
      const resolved: string = resolveDlnaControlUrl(resolveBase, ctrl);
      if (resolved !== '' && isSameDlnaHost(resolved, location)) {
        nirvanaUrl = resolved;
        nirvanaUrn = sType;
      }
    }
    sm = svcRe.exec(xml);
  }

  const hasNirvanaService: boolean = nirvanaUrl !== '';
  const hasBiliBrandHint: boolean =
    lowXml.indexOf('nirvanacontrol') >= 0 ||
    lowXml.indexOf('bilibili') >= 0 ||
    lowXml.indexOf('云视听') >= 0 ||
    lowXml.indexOf('小电视') >= 0 ||
    lowSrv.indexOf('bilibili') >= 0 ||
    lowSrv.indexOf('nirvana') >= 0;
  const isBiliTv: boolean = hasNirvanaService || hasBiliBrandHint;

  if (avTransportUrl === '' && !isBiliTv) {
    return null;
  }

  const isMacastNva: boolean = hasNirvanaService &&
    (lowXml.indexOf('macast') >= 0 || lowSrv.indexOf('macast') >= 0);
  const udnLower: string = udn.trim().toLowerCase();
  const supportsNvaTcp: boolean = isBiliTv &&
    !udnLower.endsWith('_sdk') &&
    (ottParsed === 0 || ottParsed >= 104001);
  const nvaPort: number = parsePortFromHttpUrl(resolveBase, NVA_DEFAULT_PORT);
  const displayName: string = friendlyName !== '' ? friendlyName : (modelName !== '' ? modelName : host);

  return {
    id: udn !== '' ? udn : location,
    udn: udn,
    name: displayName,
    host: host,
    location: location,
    modelName: modelName,
    avTransportUrl: avTransportUrl,
    renderingControlUrl: renderingUrl,
    avTransportServiceType: avTransportUrn !== '' ? avTransportUrn : DEFAULT_AVT_URN,
    renderingControlServiceType: renderingUrn !== '' ? renderingUrn : DEFAULT_RC_URN,
    nirvanaControlUrl: nirvanaUrl,
    nirvanaServiceType: nirvanaUrn !== '' ? nirvanaUrn : BILI_NIRVANA_URN_V3,
    ottVersion: ottParsed,
    hasNirvanaService: hasNirvanaService,
    isMacastNva: isMacastNva,
    supportsNvaTcp: supportsNvaTcp,
    isBiliTv: isBiliTv,
    nvaPort: nvaPort,
    serverHeader: serverHeader
  };
}

function parseNonNegIntField(val: Object | undefined): number {
  if (typeof val === 'number') {
    return Number.isFinite(val) && val >= 0 ? Math.floor(val) : -1;
  }
  if (typeof val === 'string') {
    const clean: string = val.trim();
    if (/^\d+$/.test(clean)) {
      const n: number = Number(clean);
      return Number.isFinite(n) && n >= 0 ? Math.floor(n) : -1;
    }
  }
  return -1;
}

/**
 * 解析云视听小电视 NirvanaControl#GetPlayInfo 返回的 JSON Content：
 * - 兼容 TV 1.9.0（整型 position 为毫秒，duration 为毫秒）与旧版（字符串 position 为秒）。
 */
export function parseNirvanaPlayInfoContent(contentJson: string): NirvanaPlayInfo | null {
  const rec: Record<string, Object> | null = tryParseJsonRecord(contentJson);
  if (rec === null) {
    return null;
  }
  const rawStatus: number = parseNonNegIntField(rec['playerStatus']);
  const fallbackStatus: number = rawStatus >= 0 ? rawStatus : parseNonNegIntField(rec['playState']);
  const rawDurMs: number = parseNonNegIntField(rec['duration']);
  const durationSec: number = rawDurMs > 0 ? Math.floor(rawDurMs / 1000) : 0;

  let positionSec: number = -1;
  const rawPos: Object | undefined = rec['position'];
  if (typeof rawPos === 'number' && Number.isFinite(rawPos) && rawPos >= 0) {
    positionSec = Math.floor(rawPos / 1000);
  } else if (typeof rawPos === 'string' && /^\d+$/.test(rawPos.trim())) {
    positionSec = Math.floor(Number(rawPos.trim()));
  }

  let danmakuOn: boolean | null = null;
  const dmStatus: number = parseNonNegIntField(rec['danmakuStatus']);
  if (dmStatus === 1) {
    danmakuOn = true;
  } else if (dmStatus === 0) {
    danmakuOn = false;
  } else if (typeof rec['danmakuState'] === 'boolean') {
    danmakuOn = rec['danmakuState'] as boolean;
  }

  const itemRaw: Object | undefined = rec['playItem'];
  const identity: Record<string, Object> = (itemRaw !== undefined && itemRaw !== null &&
    typeof itemRaw === 'object' && !Array.isArray(itemRaw))
    ? (itemRaw as Record<string, Object>)
    : rec;

  const aid: number = Math.max(0, parseNonNegIntField(identity['aid']) >= 0
    ? parseNonNegIntField(identity['aid'])
    : parseNonNegIntField(rec['aid']));
  const cid: number = Math.max(0, parseNonNegIntField(identity['cid']) >= 0
    ? parseNonNegIntField(identity['cid'])
    : parseNonNegIntField(rec['cid']));
  const epId: number = Math.max(0, parseNonNegIntField(identity['epId']) >= 0
    ? parseNonNegIntField(identity['epId'])
    : parseNonNegIntField(rec['epId']));
  const seasonId: number = Math.max(0, parseNonNegIntField(identity['seasonId']) >= 0
    ? parseNonNegIntField(identity['seasonId'])
    : parseNonNegIntField(rec['seasonId']));
  const roomId: number = Math.max(0, parseNonNegIntField(identity['roomId']) >= 0
    ? parseNonNegIntField(identity['roomId'])
    : parseNonNegIntField(rec['roomId']));

  return {
    playerStatus: fallbackStatus >= 0 ? fallbackStatus : 0,
    positionSec: positionSec >= 0 ? positionSec : 0,
    durationSec: durationSec,
    danmakuOn: danmakuOn,
    aid: aid,
    cid: cid,
    epId: epId,
    seasonId: seasonId,
    roomId: roomId
  };
}

/**
 * 投屏通道分流决策（纯函数）：
 * - 云视听小电视 / NeoBV / DanmuTV（声明同主机 NirvanaControl + AVTransport）：优先走官方 NirvanaControl 扩展通道
 *   （支持点播/番剧/直播原生电视弹幕），并在点播进度/播控上结合 NVA/1.0 二进制控制规避 1.8.9 SOAP Seek 失效；
 * - Macast NVA 插件：优先走 NVA/1.0 二进制长连接 PlayUrl（Macast 仅在 NVA 通道下加载弹幕）；
 * - 仅手动 IP（无 AVTransport XML）：直连 NVA/1.0 二进制长连接；
 * - 普通 DLNA 设备：保持纯净标准 DLNA，不注入任何私有字段。
 */
export function decideCastChannelPlan(
  dev: CastChannelDeviceCaps,
  media: CastChannelMediaSummary
): CastChannelPlan {
  const hasVodId: boolean = !media.isLive && media.cid > 0 && (media.aid > 0 || media.epId > 0);
  const hasLiveId: boolean = media.isLive && media.roomId > 0;
  const hasBiliIdentity: boolean = hasVodId || hasLiveId;

  if (dev.isMacastNva && dev.supportsNvaTcp && hasVodId) {
    return {
      primary: 'nva_tcp',
      fallback: dev.avTransportUrl !== '' ? 'dlna_plain' : 'none',
      useNvaControlForSeek: false
    };
  }

  if (dev.hasNirvanaService && dev.avTransportUrl !== '' && hasBiliIdentity) {
    return {
      primary: 'nirvana_soap',
      fallback: (hasVodId && dev.supportsNvaTcp) ? 'nva_tcp' : 'dlna_plain',
      useNvaControlForSeek: hasVodId && dev.supportsNvaTcp
    };
  }

  if (dev.isBiliTv && dev.avTransportUrl === '' && hasVodId) {
    return {
      primary: 'nva_tcp',
      fallback: 'none',
      useNvaControlForSeek: false
    };
  }

  if (dev.isBiliTv && !dev.hasNirvanaService && dev.supportsNvaTcp && hasVodId) {
    return {
      primary: 'nva_tcp',
      fallback: dev.avTransportUrl !== '' ? 'dlna_plain' : 'none',
      useNvaControlForSeek: false
    };
  }

  return {
    primary: 'dlna_plain',
    fallback: 'none',
    useNvaControlForSeek: false
  };
}
