/**
 * 纯 ArkTS 同步 MD5（RFC 1321）与 B 站 BV/AV 互转工具。
 * 专供 WBI 签名与 App 参数签名使用，零异步等待开销。
 */
function utf8Encode(str: string): number[] {
  const out: number[] = [];
  for (let i = 0; i < str.length; i++) {
    let c: number = str.charCodeAt(i);
    if (c < 0x80) {
      out.push(c);
    } else if (c < 0x800) {
      out.push(0xc0 | (c >> 6));
      out.push(0x80 | (c & 0x3f));
    } else if (c >= 0xd800 && c <= 0xdbff && i + 1 < str.length) {
      const c2: number = str.charCodeAt(++i);
      const cp: number = 0x10000 + (((c & 0x3ff) << 10) | (c2 & 0x3ff));
      out.push(0xf0 | (cp >> 18));
      out.push(0x80 | ((cp >> 12) & 0x3f));
      out.push(0x80 | ((cp >> 6) & 0x3f));
      out.push(0x80 | (cp & 0x3f));
    } else {
      out.push(0xe0 | (c >> 12));
      out.push(0x80 | ((c >> 6) & 0x3f));
      out.push(0x80 | (c & 0x3f));
    }
  }
  return out;
}

function add32(a: number, b: number): number {
  return (a + b) | 0;
}

function rotl(x: number, n: number): number {
  return (x << n) | (x >>> (32 - n));
}

function cmn(q: number, a: number, b: number, x: number, s: number, t: number): number {
  return add32(rotl(add32(add32(a, q), add32(x, t)), s), b);
}

function ff(a: number, b: number, c: number, d: number, x: number, s: number, t: number): number {
  return cmn((b & c) | ((~b) & d), a, b, x, s, t);
}

function gg(a: number, b: number, c: number, d: number, x: number, s: number, t: number): number {
  return cmn((b & d) | (c & (~d)), a, b, x, s, t);
}

function hh(a: number, b: number, c: number, d: number, x: number, s: number, t: number): number {
  return cmn(b ^ c ^ d, a, b, x, s, t);
}

function ii(a: number, b: number, c: number, d: number, x: number, s: number, t: number): number {
  return cmn(c ^ (b | (~d)), a, b, x, s, t);
}

function toHexLE(word: number): string {
  const hex: string = '0123456789abcdef';
  let out: string = '';
  for (let i = 0; i < 4; i++) {
    const b: number = (word >>> (i * 8)) & 0xff;
    out += hex.charAt((b >>> 4) & 0x0f) + hex.charAt(b & 0x0f);
  }
  return out;
}

export function md5Hex(input: string): string {
  const bytes: number[] = utf8Encode(input);
  const bitLen: number = bytes.length * 8;
  bytes.push(0x80);
  while ((bytes.length % 64) !== 56) {
    bytes.push(0);
  }
  const lowBits: number = bitLen >>> 0;
  const highBits: number = Math.floor(bitLen / 4294967296) >>> 0;
  for (let i = 0; i < 4; i++) {
    bytes.push((lowBits >>> (i * 8)) & 0xff);
  }
  for (let i = 0; i < 4; i++) {
    bytes.push((highBits >>> (i * 8)) & 0xff);
  }

  let a: number = 0x67452301;
  let b: number = 0xefcdab89 | 0;
  let c: number = 0x98badcfe | 0;
  let d: number = 0x10325476;

  const m: number[] = new Array<number>(16);
  for (let offset = 0; offset < bytes.length; offset += 64) {
    for (let j = 0; j < 16; j++) {
      const idx: number = offset + j * 4;
      m[j] = (bytes[idx]) | (bytes[idx + 1] << 8) | (bytes[idx + 2] << 16) | (bytes[idx + 3] << 24);
    }
    const oa: number = a;
    const ob: number = b;
    const oc: number = c;
    const od: number = d;

    a = ff(a, b, c, d, m[0], 7, -680876936);
    d = ff(d, a, b, c, m[1], 12, -389564586);
    c = ff(c, d, a, b, m[2], 17, 606105819);
    b = ff(b, c, d, a, m[3], 22, -1044525330);
    a = ff(a, b, c, d, m[4], 7, -176418897);
    d = ff(d, a, b, c, m[5], 12, 1200080426);
    c = ff(c, d, a, b, m[6], 17, -1473231341);
    b = ff(b, c, d, a, m[7], 22, -45705983);
    a = ff(a, b, c, d, m[8], 7, 1770035416);
    d = ff(d, a, b, c, m[9], 12, -1958414417);
    c = ff(c, d, a, b, m[10], 17, -42063);
    b = ff(b, c, d, a, m[11], 22, -1990404162);
    a = ff(a, b, c, d, m[12], 7, 1804603682);
    d = ff(d, a, b, c, m[13], 12, -40341101);
    c = ff(c, d, a, b, m[14], 17, -1502002290);
    b = ff(b, c, d, a, m[15], 22, 1236535329);

    a = gg(a, b, c, d, m[1], 5, -165796510);
    d = gg(d, a, b, c, m[6], 9, -1069501632);
    c = gg(c, d, a, b, m[11], 14, 643717713);
    b = gg(b, c, d, a, m[0], 20, -373897302);
    a = gg(a, b, c, d, m[5], 5, -701558691);
    d = gg(d, a, b, c, m[10], 9, 38016083);
    c = gg(c, d, a, b, m[15], 14, -660478335);
    b = gg(b, c, d, a, m[4], 20, -405537848);
    a = gg(a, b, c, d, m[9], 5, 568446438);
    d = gg(d, a, b, c, m[14], 9, -1019803690);
    c = gg(c, d, a, b, m[3], 14, -187363961);
    b = gg(b, c, d, a, m[8], 20, 1163531501);
    a = gg(a, b, c, d, m[13], 5, -1444681467);
    d = gg(d, a, b, c, m[2], 9, -51403784);
    c = gg(c, d, a, b, m[7], 14, 1735328473);
    b = gg(b, c, d, a, m[12], 20, -1926607734);

    a = hh(a, b, c, d, m[5], 4, -378558);
    d = hh(d, a, b, c, m[8], 11, -2022574463);
    c = hh(c, d, a, b, m[11], 16, 1839030562);
    b = hh(b, c, d, a, m[14], 23, -35309556);
    a = hh(a, b, c, d, m[1], 4, -1530992060);
    d = hh(d, a, b, c, m[4], 11, 1272893353);
    c = hh(c, d, a, b, m[7], 16, -155497632);
    b = hh(b, c, d, a, m[10], 23, -1094730640);
    a = hh(a, b, c, d, m[13], 4, 681279174);
    d = hh(d, a, b, c, m[0], 11, -358537222);
    c = hh(c, d, a, b, m[3], 16, -722521979);
    b = hh(b, c, d, a, m[6], 23, 76029189);
    a = hh(a, b, c, d, m[9], 4, -640364487);
    d = hh(d, a, b, c, m[12], 11, -421815835);
    c = hh(c, d, a, b, m[15], 16, 530742520);
    b = hh(b, c, d, a, m[2], 23, -995338651);

    a = ii(a, b, c, d, m[0], 6, -198630844);
    d = ii(d, a, b, c, m[7], 10, 1126891415);
    c = ii(c, d, a, b, m[14], 15, -1416354905);
    b = ii(b, c, d, a, m[5], 21, -57434055);
    a = ii(a, b, c, d, m[12], 6, 1700485571);
    d = ii(d, a, b, c, m[3], 10, -1894986606);
    c = ii(c, d, a, b, m[10], 15, -1051523);
    b = ii(b, c, d, a, m[1], 21, -2054922799);
    a = ii(a, b, c, d, m[8], 6, 1873313359);
    d = ii(d, a, b, c, m[15], 10, -30611744);
    c = ii(c, d, a, b, m[6], 15, -1560198380);
    b = ii(b, c, d, a, m[13], 21, 1309151649);
    a = ii(a, b, c, d, m[4], 6, -145523070);
    d = ii(d, a, b, c, m[11], 10, -1120210379);
    c = ii(c, d, a, b, m[2], 15, 718787259);
    b = ii(b, c, d, a, m[9], 21, -343485551);

    a = add32(a, oa);
    b = add32(b, ob);
    c = add32(c, oc);
    d = add32(d, od);
  }
  return toHexLE(a) + toHexLE(b) + toHexLE(c) + toHexLE(d);
}

/**
 * B 站 BV <-> AV 互转（2024+ 新版 58 进制算法）。
 */
const BV_ALPHABET: string = 'FcwAPNKTMug3GV5Lj7EJnHpWsx4tb8haYeviqBz6rkCy12mUSDQX9RdoZf';
const BV_XOR: bigint = 23442827791579n;
const BV_MASK: bigint = 2251799813685247n;
const BV_MAX_AID: bigint = 2251799813685248n;
const BV_BASE: bigint = 58n;

export function avToBv(aid: number): string {
  if (!Number.isFinite(aid) || aid <= 0) {
    return '';
  }
  const chars: string[] = ['B', 'V', '1', '0', '0', '0', '0', '0', '0', '0', '0', '0'];
  let tmp: bigint = (BV_MAX_AID | BigInt(Math.floor(aid))) ^ BV_XOR;
  for (let i = 11; i >= 3; i--) {
    chars[i] = BV_ALPHABET.charAt(Number(tmp % BV_BASE));
    tmp = tmp / BV_BASE;
  }
  const tmp1: string = chars[3];
  chars[3] = chars[9];
  chars[9] = tmp1;
  const tmp2: string = chars[4];
  chars[4] = chars[7];
  chars[7] = tmp2;
  return chars.join('');
}

export function bvToAv(bvid: string): number {
  if (bvid.length < 12 || !bvid.startsWith('BV1')) {
    return 0;
  }
  const chars: string[] = bvid.split('');
  const tmp1: string = chars[3];
  chars[3] = chars[9];
  chars[9] = tmp1;
  const tmp2: string = chars[4];
  chars[4] = chars[7];
  chars[7] = tmp2;

  let acc: bigint = 0n;
  for (let i = 3; i < 12; i++) {
    const idx: number = BV_ALPHABET.indexOf(chars[i]);
    if (idx < 0) {
      return 0;
    }
    acc = acc * BV_BASE + BigInt(idx);
  }
  const aid: bigint = (acc & BV_MASK) ^ BV_XOR;
  return Number(aid);
}
