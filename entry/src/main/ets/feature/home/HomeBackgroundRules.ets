/**
 * 首页自定义背景纯逻辑规则（零 HarmonyOS SDK 依赖，支持 Node 纯逻辑单测）：
 * - 背景来源四态：关闭（默认，完全保留原首页外观）/ 本地图片 / 纯色 / 随机网络图片；
 * - 透明度与遮罩暗化统一 0~100 归一化，深色模式自动叠加额外暗化以保障浅色卡片与文字可读性；
 * - 本地图片相对路径做穿越过滤，随机网络封面 URL 做协议归一化与去重。
 */

export const HOME_BG_MODE_OFF: string = 'off';
export const HOME_BG_MODE_LOCAL: string = 'local';
export const HOME_BG_MODE_COLOR: string = 'color';
export const HOME_BG_MODE_RANDOM: string = 'random';

export type HomeBgMode = 'off' | 'local' | 'color' | 'random';

export const HOME_BG_MODE_DEFAULT: string = HOME_BG_MODE_OFF;
export const HOME_BG_COLOR_DEFAULT: string = '#FB7299';
export const HOME_BG_OPACITY_DEFAULT: number = 100;
export const HOME_BG_DIM_DEFAULT: number = 35;
export const HOME_BG_DARK_DIM_BOOST: number = 18;
export const HOME_BG_EFFECTIVE_DIM_MAX: number = 90;

export interface HomeBgColorPreset {
  id: string;
  name: string;
  hex: string;
}

export const HOME_BG_COLOR_PRESETS: HomeBgColorPreset[] = [
  { id: 'pink', name: '珊瑚粉', hex: '#FB7299' },
  { id: 'blue', name: '晴空蓝', hex: '#2F6BFF' },
  { id: 'emerald', name: '翠玉绿', hex: '#10B981' },
  { id: 'amber', name: '琥珀金', hex: '#F59E0B' },
  { id: 'violet', name: '紫罗兰', hex: '#8B5CF6' },
  { id: 'slate', name: '石墨灰', hex: '#475569' },
  { id: 'ink', name: '深空墨', hex: '#1F2937' },
  { id: 'paper', name: '暖纸白', hex: '#F3E9DC' }
];

export function normalizeHomeBgMode(raw: string): HomeBgMode {
  if (raw === HOME_BG_MODE_LOCAL || raw === HOME_BG_MODE_COLOR || raw === HOME_BG_MODE_RANDOM) {
    return raw as HomeBgMode;
  }
  return 'off';
}

export function isHomeBgActive(raw: string): boolean {
  return normalizeHomeBgMode(raw) !== HOME_BG_MODE_OFF;
}

export function normalizeHomeBgColor(raw: string): string {
  const clean: string = raw.trim().toUpperCase();
  if (/^#[0-9A-F]{6}$/.test(clean)) {
    return clean;
  }
  if (/^#[0-9A-F]{3}$/.test(clean)) {
    return '#' + clean.charAt(1) + clean.charAt(1) + clean.charAt(2) + clean.charAt(2) +
      clean.charAt(3) + clean.charAt(3);
  }
  return HOME_BG_COLOR_DEFAULT;
}

export function normalizeHomeBgPercent(raw: number, fallback: number): number {
  if (!Number.isFinite(raw)) {
    return fallback;
  }
  return Math.max(0, Math.min(100, Math.round(raw)));
}

export function normalizeHomeBgOpacity(raw: number): number {
  return normalizeHomeBgPercent(raw, HOME_BG_OPACITY_DEFAULT);
}

export function normalizeHomeBgDim(raw: number): number {
  return normalizeHomeBgPercent(raw, HOME_BG_DIM_DEFAULT);
}

/** 有效遮罩暗化强度：深色模式自动追加基础暗化，避免浅色图片在夜间刺眼与卡片对比度不足 */
export function resolveHomeBgEffectiveDim(dim: number, dark: boolean): number {
  const base: number = normalizeHomeBgDim(dim);
  const boosted: number = dark ? base + HOME_BG_DARK_DIM_BOOST : base;
  return Math.max(0, Math.min(HOME_BG_EFFECTIVE_DIM_MAX, Math.round(boosted)));
}

export function homeBgModeLabel(mode: string): string {
  const normalized: HomeBgMode = normalizeHomeBgMode(mode);
  if (normalized === HOME_BG_MODE_LOCAL) {
    return '本地图片';
  }
  if (normalized === HOME_BG_MODE_COLOR) {
    return '纯色';
  }
  if (normalized === HOME_BG_MODE_RANDOM) {
    return '随机网络图';
  }
  return '关闭';
}

export function homeBgColorName(hex: string): string {
  const normalized: string = normalizeHomeBgColor(hex);
  for (let i = 0; i < HOME_BG_COLOR_PRESETS.length; i++) {
    if (HOME_BG_COLOR_PRESETS[i].hex === normalized) {
      return HOME_BG_COLOR_PRESETS[i].name;
    }
  }
  return normalized;
}

export function summarizeHomeBackground(mode: string, color: string): string {
  const normalized: HomeBgMode = normalizeHomeBgMode(mode);
  if (normalized === HOME_BG_MODE_COLOR) {
    return '纯色 · ' + homeBgColorName(color);
  }
  return homeBgModeLabel(normalized);
}

export function resolveHomeBgColorPresetId(hex: string): string {
  const normalized: string = normalizeHomeBgColor(hex);
  for (let i = 0; i < HOME_BG_COLOR_PRESETS.length; i++) {
    if (HOME_BG_COLOR_PRESETS[i].hex === normalized) {
      return HOME_BG_COLOR_PRESETS[i].id;
    }
  }
  return '';
}

/** 归一化随机壁纸远程 URL：相对协议补 https，明文 http 升级 https，非 http(s) 直接丢弃 */
export function normalizeHomeBgImageUrl(raw: string): string {
  const clean: string = raw.trim();
  if (clean === '') {
    return '';
  }
  if (clean.startsWith('//')) {
    return 'https:' + clean;
  }
  if (clean.startsWith('http://')) {
    return 'https://' + clean.substring(7);
  }
  if (clean.startsWith('https://') && clean.length > 12) {
    return clean;
  }
  return '';
}

/** 从 B 站热门/排行榜接口原始 JSON 中提取候选封面 URL（纯逻辑，无网络依赖） */
export function parseRandomHomeBgUrls(raw: Record<string, Object> | null): string[] {
  if (raw === null) {
    return [];
  }
  const dataVal: Object | undefined = raw['data'];
  if (dataVal === undefined || dataVal === null || typeof dataVal !== 'object') {
    return [];
  }
  const dataRec: Record<string, Object> = dataVal as Record<string, Object>;
  const listVal: Object | undefined = dataRec['list'];
  if (!Array.isArray(listVal)) {
    return [];
  }
  const list: Object[] = listVal as Object[];
  const out: string[] = [];
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < list.length; i++) {
    const item: Object = list[i];
    if (item === null || item === undefined || typeof item !== 'object') {
      continue;
    }
    const rec: Record<string, Object> = item as Record<string, Object>;
    const picVal: Object | undefined = rec['pic'];
    if (typeof picVal !== 'string') {
      continue;
    }
    const url: string = normalizeHomeBgImageUrl(picVal as string);
    if (url !== '' && !seen.has(url)) {
      seen.add(url);
      out.push(url);
    }
  }
  return out;
}

/** 从已解析的视频卡片封面列表中提取可用的随机背景候选 URL（归一化协议并去重） */
export function collectHomeBgUrls(covers: string[]): string[] {
  const out: string[] = [];
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < covers.length; i++) {
    const url: string = normalizeHomeBgImageUrl(covers[i]);
    if (url !== '' && !seen.has(url)) {
      seen.add(url);
      out.push(url);
    }
  }
  return out;
}

/** 在当前候选集中随机挑选一张，优先避开上一张同款；rng 可注入便于单测确定性验证 */
export function pickRandomHomeBgUrl(urls: string[], avoidUrl: string, rng?: () => number): string {
  if (urls.length === 0) {
    return '';
  }
  const candidates: string[] = [];
  for (let i = 0; i < urls.length; i++) {
    if (urls[i] !== '' && urls[i] !== avoidUrl) {
      candidates.push(urls[i]);
    }
  }
  const pool: string[] = candidates.length > 0 ? candidates : urls;
  if (pool.length === 0) {
    return '';
  }
  const randomFn: () => number = rng !== undefined ? rng : Math.random;
  let v: number = randomFn();
  if (!Number.isFinite(v)) {
    v = 0;
  }
  const fraction: number = Math.abs(v) % 1;
  const idx: number = Math.min(pool.length - 1, Math.floor(fraction * pool.length));
  return pool[idx];
}

/** 校验并归一化 filesDir 相对路径，拒绝绝对路径、盘符与上跳目录 */
export function normalizeHomeBgRelativePath(raw: string): string {
  const clean: string = raw.trim();
  if (clean === '') {
    return '';
  }
  if (clean.startsWith('/') || clean.startsWith('\\') || clean.indexOf('\\') >= 0 ||
    clean.indexOf('..') >= 0 || clean.indexOf(':') >= 0) {
    return '';
  }
  return clean;
}

/** 依据图片魔数识别扩展名（用于验证所选/下载图片确为可解码位图并决定落盘后缀） */
export function detectHomeBgImageExt(bytes: Uint8Array, contentType: string = ''): string {
  if (bytes === undefined || bytes === null || bytes.length < 4) {
    return '';
  }
  const b0: number = bytes[0];
  const b1: number = bytes[1];
  const b2: number = bytes[2];
  const b3: number = bytes[3];
  if (b0 === 0xFF && b1 === 0xD8 && b2 === 0xFF) {
    return '.jpg';
  }
  if (b0 === 0x89 && b1 === 0x50 && b2 === 0x4E && b3 === 0x47) {
    return '.png';
  }
  if (b0 === 0x47 && b1 === 0x49 && b2 === 0x46 && b3 === 0x38) {
    return '.gif';
  }
  if (b0 === 0x42 && b1 === 0x4D) {
    return '.bmp';
  }
  if (bytes.length >= 12 && b0 === 0x52 && b1 === 0x49 && b2 === 0x46 && b3 === 0x46 &&
    bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50) {
    return '.webp';
  }
  if (bytes.length >= 12 &&
    bytes[4] === 0x66 && bytes[5] === 0x74 && bytes[6] === 0x79 && bytes[7] === 0x70) {
    const brand: string = String.fromCharCode(bytes[8]) + String.fromCharCode(bytes[9]) +
      String.fromCharCode(bytes[10]) + String.fromCharCode(bytes[11]);
    if (brand === 'heic' || brand === 'heix' || brand === 'hevc' || brand === 'hevx' || brand === 'mif1') {
      return '.heic';
    }
    if (brand === 'avif' || brand === 'avis') {
      return '.avif';
    }
  }
  const lowerCt: string = contentType.toLowerCase();
  if (lowerCt.indexOf('image/jpeg') >= 0 || lowerCt.indexOf('image/jpg') >= 0) {
    return '.jpg';
  }
  if (lowerCt.indexOf('image/png') >= 0) {
    return '.png';
  }
  if (lowerCt.indexOf('image/webp') >= 0) {
    return '.webp';
  }
  if (lowerCt.indexOf('image/gif') >= 0) {
    return '.gif';
  }
  return '';
}
