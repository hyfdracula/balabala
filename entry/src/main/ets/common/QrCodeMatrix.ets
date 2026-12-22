/**
 * 零依赖纯 ArkTS ISO/IEC 18004 QR Code 矩阵编码器（Byte 模式，纠错等级 M，支持 Version 1-10，最高 213 UTF-8 字节）：
 * - 覆盖全部 B 站视频 / 番剧 / 直播分享链接；
 * - 解决模拟器及部分无 ScanKit 硬件能力设备上 generateBarcode 失败问题，同时可在 OffscreenCanvas 上按整数像素锐利矢量绘制，避免位图缩放发虚。
 */

export interface QrMatrix {
  version: number;
  size: number;
  /** 按行优先存储 size * size 模块，1 为深色模块，0 为浅色模块 */
  modules: Uint8Array;
}

interface QrVersionSpec {
  version: number;
  maxBytes: number;
  dataCodewords: number;
  ecPerBlock: number;
  g1Blocks: number;
  g1Data: number;
  g2Blocks: number;
  g2Data: number;
  alignCenters: number[];
}

const VERSION_SPECS: QrVersionSpec[] = [
  { version: 1, maxBytes: 14, dataCodewords: 16, ecPerBlock: 10, g1Blocks: 1, g1Data: 16, g2Blocks: 0, g2Data: 0, alignCenters: [] },
  { version: 2, maxBytes: 26, dataCodewords: 28, ecPerBlock: 16, g1Blocks: 1, g1Data: 28, g2Blocks: 0, g2Data: 0, alignCenters: [6, 18] },
  { version: 3, maxBytes: 42, dataCodewords: 44, ecPerBlock: 26, g1Blocks: 1, g1Data: 44, g2Blocks: 0, g2Data: 0, alignCenters: [6, 22] },
  { version: 4, maxBytes: 62, dataCodewords: 64, ecPerBlock: 18, g1Blocks: 2, g1Data: 32, g2Blocks: 0, g2Data: 0, alignCenters: [6, 26] },
  { version: 5, maxBytes: 84, dataCodewords: 86, ecPerBlock: 24, g1Blocks: 2, g1Data: 43, g2Blocks: 0, g2Data: 0, alignCenters: [6, 30] },
  { version: 6, maxBytes: 106, dataCodewords: 108, ecPerBlock: 16, g1Blocks: 4, g1Data: 27, g2Blocks: 0, g2Data: 0, alignCenters: [6, 34] },
  { version: 7, maxBytes: 122, dataCodewords: 124, ecPerBlock: 18, g1Blocks: 4, g1Data: 31, g2Blocks: 0, g2Data: 0, alignCenters: [6, 22, 38] },
  { version: 8, maxBytes: 152, dataCodewords: 154, ecPerBlock: 22, g1Blocks: 2, g1Data: 38, g2Blocks: 2, g2Data: 39, alignCenters: [6, 24, 42] },
  { version: 9, maxBytes: 180, dataCodewords: 182, ecPerBlock: 22, g1Blocks: 3, g1Data: 36, g2Blocks: 2, g2Data: 37, alignCenters: [6, 26, 46] },
  { version: 10, maxBytes: 213, dataCodewords: 216, ecPerBlock: 26, g1Blocks: 4, g1Data: 43, g2Blocks: 1, g2Data: 44, alignCenters: [6, 28, 50] }
];

function encodeUtf8Bytes(text: string): number[] {
  const out: number[] = [];
  for (let i = 0; i < text.length; i++) {
    let cp: number = text.charCodeAt(i);
    if (cp >= 0xd800 && cp <= 0xdbff && i + 1 < text.length) {
      const next: number = text.charCodeAt(i + 1);
      if (next >= 0xdc00 && next <= 0xdfff) {
        cp = ((cp - 0xd800) << 10) + (next - 0xdc00) + 0x10000;
        i++;
      }
    }
    if (cp < 0x80) {
      out.push(cp);
    } else if (cp < 0x800) {
      out.push(0xc0 | (cp >> 6), 0x80 | (cp & 0x3f));
    } else if (cp < 0x10000) {
      out.push(0xe0 | (cp >> 12), 0x80 | ((cp >> 6) & 0x3f), 0x80 | (cp & 0x3f));
    } else {
      out.push(
        0xf0 | (cp >> 18),
        0x80 | ((cp >> 12) & 0x3f),
        0x80 | ((cp >> 6) & 0x3f),
        0x80 | (cp & 0x3f)
      );
    }
  }
  return out;
}

function gfMul(a: number, b: number): number {
  let res: number = 0;
  let aa: number = a;
  let bb: number = b;
  for (let i = 0; i < 8; i++) {
    if ((bb & 1) !== 0) {
      res ^= aa;
    }
    const hi: boolean = (aa & 0x80) !== 0;
    aa = (aa << 1) & 0xff;
    if (hi) {
      aa ^= 0x1d;
    }
    bb >>= 1;
  }
  return res;
}

function rsGeneratorPoly(degree: number): number[] {
  let poly: number[] = [1];
  let root: number = 1;
  for (let i = 0; i < degree; i++) {
    const next: number[] = new Array<number>(poly.length + 1).fill(0);
    for (let j = 0; j < poly.length; j++) {
      next[j] ^= poly[j];
      next[j + 1] ^= gfMul(poly[j], root);
    }
    poly = next;
    root = gfMul(root, 2);
  }
  return poly;
}

function rsComputeEc(data: number[], ecLen: number): number[] {
  const gen: number[] = rsGeneratorPoly(ecLen);
  const rem: number[] = new Array<number>(ecLen).fill(0);
  for (let i = 0; i < data.length; i++) {
    const factor: number = data[i] ^ rem[0];
    for (let j = 0; j < ecLen - 1; j++) {
      rem[j] = rem[j + 1] ^ gfMul(gen[j + 1], factor);
    }
    rem[ecLen - 1] = gfMul(gen[ecLen], factor);
  }
  return rem;
}

function appendBits(bits: number[], val: number, count: number): void {
  for (let i = count - 1; i >= 0; i--) {
    bits.push((val >> i) & 1);
  }
}

function buildFinalCodewords(spec: QrVersionSpec, payload: number[]): number[] {
  const bits: number[] = [];
  // Byte mode indicator (0100)
  appendBits(bits, 0x4, 4);
  const countBits: number = spec.version >= 10 ? 16 : 8;
  appendBits(bits, payload.length, countBits);
  for (let i = 0; i < payload.length; i++) {
    appendBits(bits, payload[i], 8);
  }
  const capacityBits: number = spec.dataCodewords * 8;
  const termLen: number = Math.min(4, capacityBits - bits.length);
  appendBits(bits, 0, termLen);
  while ((bits.length % 8) !== 0) {
    bits.push(0);
  }
  const dataBytes: number[] = [];
  for (let i = 0; i < bits.length; i += 8) {
    let b: number = 0;
    for (let k = 0; k < 8; k++) {
      b = (b << 1) | bits[i + k];
    }
    dataBytes.push(b);
  }
  const padBytes: number[] = [0xec, 0x11];
  let padIdx: number = 0;
  while (dataBytes.length < spec.dataCodewords) {
    dataBytes.push(padBytes[padIdx % 2]);
    padIdx++;
  }

  const dataBlocks: number[][] = [];
  const ecBlocks: number[][] = [];
  let offset: number = 0;
  for (let b = 0; b < spec.g1Blocks; b++) {
    const block: number[] = dataBytes.slice(offset, offset + spec.g1Data);
    offset += spec.g1Data;
    dataBlocks.push(block);
    ecBlocks.push(rsComputeEc(block, spec.ecPerBlock));
  }
  for (let b = 0; b < spec.g2Blocks; b++) {
    const block: number[] = dataBytes.slice(offset, offset + spec.g2Data);
    offset += spec.g2Data;
    dataBlocks.push(block);
    ecBlocks.push(rsComputeEc(block, spec.ecPerBlock));
  }

  const interleaved: number[] = [];
  const maxDataLen: number = Math.max(spec.g1Data, spec.g2Data);
  for (let i = 0; i < maxDataLen; i++) {
    for (let b = 0; b < dataBlocks.length; b++) {
      if (i < dataBlocks[b].length) {
        interleaved.push(dataBlocks[b][i]);
      }
    }
  }
  for (let i = 0; i < spec.ecPerBlock; i++) {
    for (let b = 0; b < ecBlocks.length; b++) {
      interleaved.push(ecBlocks[b][i]);
    }
  }
  return interleaved;
}

function setFuncModule(
  modules: Uint8Array,
  isFunc: Uint8Array,
  size: number,
  row: number,
  col: number,
  dark: boolean
): void {
  if (row < 0 || row >= size || col < 0 || col >= size) {
    return;
  }
  const idx: number = row * size + col;
  modules[idx] = dark ? 1 : 0;
  isFunc[idx] = 1;
}

function drawFinder(modules: Uint8Array, isFunc: Uint8Array, size: number, top: number, left: number): void {
  for (let dr = -1; dr <= 7; dr++) {
    for (let dc = -1; dc <= 7; dc++) {
      const r: number = top + dr;
      const c: number = left + dc;
      if (r < 0 || r >= size || c < 0 || c >= size) {
        continue;
      }
      const inOuter: boolean = dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6;
      const dist: number = Math.max(Math.abs(dr - 3), Math.abs(dc - 3));
      const dark: boolean = inOuter && dist !== 2;
      setFuncModule(modules, isFunc, size, r, c, dark);
    }
  }
}

function drawAlignment(modules: Uint8Array, isFunc: Uint8Array, size: number, cr: number, cc: number): void {
  for (let dr = -2; dr <= 2; dr++) {
    for (let dc = -2; dc <= 2; dc++) {
      const dist: number = Math.max(Math.abs(dr), Math.abs(dc));
      setFuncModule(modules, isFunc, size, cr + dr, cc + dc, dist !== 1);
    }
  }
}

function computeFormatBitsM(mask: number): number {
  // Error Correction Level M -> 00
  const data: number = mask & 7;
  let rem: number = data;
  for (let i = 0; i < 10; i++) {
    rem = (rem << 1) ^ (((rem >> 9) & 1) * 0x537);
  }
  const bits: number = ((data << 10) | rem) ^ 0x5412;
  return bits;
}

function drawFormatBits(modules: Uint8Array, isFunc: Uint8Array, size: number, mask: number): void {
  const bits: number = computeFormatBitsM(mask);
  const bitAt = (pos: number): boolean => ((bits >> pos) & 1) !== 0;

  // Top-left horizontal (row 8) & vertical (col 8)
  for (let i = 0; i <= 5; i++) {
    setFuncModule(modules, isFunc, size, 8, i, bitAt(14 - i));
  }
  setFuncModule(modules, isFunc, size, 8, 7, bitAt(8));
  setFuncModule(modules, isFunc, size, 8, 8, bitAt(7));
  setFuncModule(modules, isFunc, size, 7, 8, bitAt(6));
  for (let i = 0; i <= 5; i++) {
    setFuncModule(modules, isFunc, size, 5 - i, 8, bitAt(5 - i));
  }

  // Bottom-left vertical (col 8) & top-right horizontal (row 8)
  for (let i = 0; i <= 6; i++) {
    setFuncModule(modules, isFunc, size, size - 1 - i, 8, bitAt(14 - i));
  }
  setFuncModule(modules, isFunc, size, size - 8, 8, true); // Dark module
  for (let i = 0; i <= 7; i++) {
    setFuncModule(modules, isFunc, size, 8, size - 8 + i, bitAt(7 - i));
  }
}

function drawVersionBits(modules: Uint8Array, isFunc: Uint8Array, size: number, version: number): void {
  if (version < 7) {
    return;
  }
  let rem: number = version;
  for (let i = 0; i < 12; i++) {
    rem = (rem << 1) ^ (((rem >> 11) & 1) * 0x1f25);
  }
  const bits: number = (version << 12) | rem;
  for (let i = 0; i < 18; i++) {
    const dark: boolean = ((bits >> i) & 1) !== 0;
    const a: number = Math.floor(i / 3);
    const b: number = size - 11 + (i % 3);
    setFuncModule(modules, isFunc, size, a, b, dark);
    setFuncModule(modules, isFunc, size, b, a, dark);
  }
}

function maskCondition(mask: number, r: number, c: number): boolean {
  if (mask === 0) { return ((r + c) % 2) === 0; }
  if (mask === 1) { return (r % 2) === 0; }
  if (mask === 2) { return (c % 3) === 0; }
  if (mask === 3) { return ((r + c) % 3) === 0; }
  if (mask === 4) { return ((Math.floor(r / 2) + Math.floor(c / 3)) % 2) === 0; }
  if (mask === 5) { return (((r * c) % 2) + ((r * c) % 3)) === 0; }
  if (mask === 6) { return ((((r * c) % 2) + ((r * c) % 3)) % 2) === 0; }
  return ((((r + c) % 2) + ((r * c) % 3)) % 2) === 0;
}

function computePenalty(modules: Uint8Array, size: number): number {
  let penalty: number = 0;
  // Rule 1: adjacent runs >= 5 in rows & cols
  for (let r = 0; r < size; r++) {
    let runColor: number = modules[r * size];
    let runLen: number = 1;
    for (let c = 1; c < size; c++) {
      const v: number = modules[r * size + c];
      if (v === runColor) {
        runLen++;
      } else {
        if (runLen >= 5) { penalty += 3 + (runLen - 5); }
        runColor = v;
        runLen = 1;
      }
    }
    if (runLen >= 5) { penalty += 3 + (runLen - 5); }
  }
  for (let c = 0; c < size; c++) {
    let runColor: number = modules[c];
    let runLen: number = 1;
    for (let r = 1; r < size; r++) {
      const v: number = modules[r * size + c];
      if (v === runColor) {
        runLen++;
      } else {
        if (runLen >= 5) { penalty += 3 + (runLen - 5); }
        runColor = v;
        runLen = 1;
      }
    }
    if (runLen >= 5) { penalty += 3 + (runLen - 5); }
  }
  // Rule 2: 2x2 uniform blocks
  for (let r = 0; r < size - 1; r++) {
    for (let c = 0; c < size - 1; c++) {
      const v: number = modules[r * size + c];
      if (v === modules[r * size + c + 1] &&
        v === modules[(r + 1) * size + c] &&
        v === modules[(r + 1) * size + c + 1]) {
        penalty += 3;
      }
    }
  }
  // Rule 4: dark/light balance
  let darkCount: number = 0;
  for (let i = 0; i < modules.length; i++) {
    darkCount += modules[i];
  }
  const total: number = size * size;
  const k: number = Math.floor(Math.abs(darkCount * 20 - total * 10) / total);
  penalty += k * 10;
  return penalty;
}

/** 将 URL 或文本编码为 ISO/IEC 18004 Level-M 二维码矩阵（超长或空文本返回 null） */
export function encodeQrMatrix(content: string): QrMatrix | null {
  const clean: string = content.trim();
  if (clean === '') {
    return null;
  }
  const bytes: number[] = encodeUtf8Bytes(clean);
  let spec: QrVersionSpec | null = null;
  for (let i = 0; i < VERSION_SPECS.length; i++) {
    if (bytes.length <= VERSION_SPECS[i].maxBytes) {
      spec = VERSION_SPECS[i];
      break;
    }
  }
  if (spec === null) {
    return null;
  }

  const size: number = 17 + 4 * spec.version;
  const baseModules: Uint8Array = new Uint8Array(size * size);
  const isFunc: Uint8Array = new Uint8Array(size * size);

  // 1. Timing patterns
  for (let i = 0; i < size; i++) {
    setFuncModule(baseModules, isFunc, size, 6, i, (i % 2) === 0);
    setFuncModule(baseModules, isFunc, size, i, 6, (i % 2) === 0);
  }
  // 2. Three finder patterns + separators
  drawFinder(baseModules, isFunc, size, 0, 0);
  drawFinder(baseModules, isFunc, size, 0, size - 7);
  drawFinder(baseModules, isFunc, size, size - 7, 0);
  // 3. Alignment patterns
  const centers: number[] = spec.alignCenters;
  for (let i = 0; i < centers.length; i++) {
    for (let j = 0; j < centers.length; j++) {
      const isCorner: boolean =
        (i === 0 && j === 0) ||
        (i === 0 && j === centers.length - 1) ||
        (i === centers.length - 1 && j === 0);
      if (!isCorner) {
        drawAlignment(baseModules, isFunc, size, centers[i], centers[j]);
      }
    }
  }
  // 4. Reserve format & version areas
  drawFormatBits(baseModules, isFunc, size, 0);
  drawVersionBits(baseModules, isFunc, size, spec.version);

  // 5. Place interleaved data + EC codewords in zigzag column pairs
  const codewords: number[] = buildFinalCodewords(spec, bytes);
  let bitIdx: number = 0;
  const totalBits: number = codewords.length * 8;
  let upward: boolean = true;
  for (let right = size - 1; right >= 1; right -= 2) {
    if (right === 6) {
      right = 5;
    }
    for (let step = 0; step < size; step++) {
      const r: number = upward ? (size - 1 - step) : step;
      for (let dx = 0; dx < 2; dx++) {
        const c: number = right - dx;
        const idx: number = r * size + c;
        if (isFunc[idx] === 0) {
          let dark: number = 0;
          if (bitIdx < totalBits) {
            dark = (codewords[bitIdx >> 3] >> (7 - (bitIdx & 7))) & 1;
            bitIdx++;
          }
          baseModules[idx] = dark;
        }
      }
    }
    upward = !upward;
  }

  // 6. Evaluate all 8 masks and pick minimum penalty
  let bestMask: number = 0;
  let bestPenalty: number = Number.MAX_SAFE_INTEGER;
  let bestModules: Uint8Array = baseModules;
  for (let m = 0; m < 8; m++) {
    const trial: Uint8Array = new Uint8Array(baseModules);
    for (let r = 0; r < size; r++) {
      for (let c = 0; c < size; c++) {
        const idx: number = r * size + c;
        if (isFunc[idx] === 0 && maskCondition(m, r, c)) {
          trial[idx] ^= 1;
        }
      }
    }
    drawFormatBits(trial, isFunc, size, m);
    const p: number = computePenalty(trial, size);
    if (p < bestPenalty) {
      bestPenalty = p;
      bestMask = m;
      bestModules = trial;
    }
  }
  // Ensure bestMask format bits are written (already done on bestModules)
  if (bestMask < 0) {
    return null;
  }
  return {
    version: spec.version,
    size: size,
    modules: bestModules
  };
}
