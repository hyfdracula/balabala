/**
 * 首页自定义背景纯逻辑规则（零 HarmonyOS SDK 依赖，支持 Node 纯逻辑单测）：
 * - 背景来源四态：关闭（默认，完全保留原首页外观）/ 本地图片 / 纯色 / 随机网络图片；
 * - 透明度与遮罩暗化统一 0~100 归一化，深色模式自动叠加额外暗化以保障浅色卡片与文字可读性；
 * - 水平/垂直显示位置（0~100，默认 50 居中）支持宽图左右移动与长图上下移动，纯数学结算确保首页与预览 1:1 对齐且边缘零露白；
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
export const HOME_BG_POS_X_DEFAULT: number = 50;
export const HOME_BG_POS_Y_DEFAULT: number = 50;
export const HOME_BG_OVERFLOW_EPS_VP: number = 1.0;
export const HOME_BG_MAX_ASPECT_RATIO: number = 6.0;
export const HOME_BG_DARK_DIM_BOOST: number = 18;
export const HOME_BG_EFFECTIVE_DIM_MAX: number = 90;

export interface HomeBgCoverLayout {
  ready: boolean;
  renderW: number;
  renderH: number;
  overflowX: number;
  overflowY: number;
  canPanX: boolean;
  canPanY: boolean;
  translateX: number;
  translateY: number;
}

export interface HomeBgPreviewFrame {
  frameW: number;
  frameH: number;
}

export interface HomeBgPosPoint {
  posX: number;
  posY: number;
}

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

export function isHomeBgImageMode(raw: string): boolean {
  const mode: HomeBgMode = normalizeHomeBgMode(raw);
  return mode === HOME_BG_MODE_LOCAL || mode === HOME_BG_MODE_RANDOM;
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

export function normalizeHomeBgPosX(raw: number): number {
  return normalizeHomeBgPercent(raw, HOME_BG_POS_X_DEFAULT);
}

export function normalizeHomeBgPosY(raw: number): number {
  return normalizeHomeBgPercent(raw, HOME_BG_POS_Y_DEFAULT);
}

export function homeBgPosXLabel(posX: number): string {
  const n: number = normalizeHomeBgPosX(posX);
  if (n === 0) {
    return '0%（最左）';
  }
  if (n === 50) {
    return '50%（居中）';
  }
  if (n === 100) {
    return '100%（最右）';
  }
  return String(n) + (n < 50 ? '%（偏左）' : '%（偏右）');
}

export function homeBgPosYLabel(posY: number): string {
  const n: number = normalizeHomeBgPosY(posY);
  if (n === 0) {
    return '0%（最顶）';
  }
  if (n === 50) {
    return '50%（居中）';
  }
  if (n === 100) {
    return '100%（最底）';
  }
  return String(n) + (n < 50 ? '%（偏上）' : '%（偏下）');
}

/**
 * 计算 Cover 等比铺满容器时的精确渲染尺寸与基于中心锚点的平移偏移量：
 * - 当图片宽高比大于容器宽高比（宽图）时，高度贴合容器、宽度按比例溢出，支持按 posX（0 最左 ~ 50 居中 ~ 100 最右）左右移动；
 * - 当图片宽高比小于容器宽高比（长竖图或横屏/平板容器）时，宽度贴合容器、高度按比例溢出，支持按 posY（0 最顶 ~ 50 居中 ~ 100 最底）上下移动；
 * - 任意边界值（0 / 100）严格与容器边沿齐平，杜绝露底或变形；宽高比限制在 [1/6, 6] 兼顾超长拼接图显存安全与预览/首页等比一致性。
 */
export function computeHomeBgCoverLayout(
  boxW: number,
  boxH: number,
  imgW: number,
  imgH: number,
  posX: number,
  posY: number
): HomeBgCoverLayout {
  const safeBoxW: number = Number.isFinite(boxW) && boxW > 1 ? boxW : 0;
  const safeBoxH: number = Number.isFinite(boxH) && boxH > 1 ? boxH : 0;
  const safeImgW: number = Number.isFinite(imgW) && imgW > 1 ? imgW : 0;
  const safeImgH: number = Number.isFinite(imgH) && imgH > 1 ? imgH : 0;
  if (safeBoxW <= 0 || safeBoxH <= 0 || safeImgW <= 0 || safeImgH <= 0) {
    return {
      ready: false,
      renderW: safeBoxW,
      renderH: safeBoxH,
      overflowX: 0,
      overflowY: 0,
      canPanX: false,
      canPanY: false,
      translateX: 0,
      translateY: 0
    };
  }
  const minRatio: number = 1 / HOME_BG_MAX_ASPECT_RATIO;
  const rawImgRatio: number = safeImgW / safeImgH;
  const imgRatio: number = Math.max(minRatio, Math.min(HOME_BG_MAX_ASPECT_RATIO, rawImgRatio));
  const boxRatio: number = safeBoxW / safeBoxH;
  let renderW: number = safeBoxW;
  let renderH: number = safeBoxH;
  if (imgRatio > boxRatio) {
    renderH = safeBoxH;
    renderW = Math.max(safeBoxW, safeBoxH * imgRatio);
  } else {
    renderW = safeBoxW;
    renderH = Math.max(safeBoxH, safeBoxW / imgRatio);
  }
  const overflowX: number = Math.max(0, renderW - safeBoxW);
  const overflowY: number = Math.max(0, renderH - safeBoxH);
  const canPanX: boolean = overflowX > HOME_BG_OVERFLOW_EPS_VP;
  const canPanY: boolean = overflowY > HOME_BG_OVERFLOW_EPS_VP;
  const nx: number = normalizeHomeBgPosX(posX);
  const ny: number = normalizeHomeBgPosY(posY);
  const translateX: number = canPanX ? ((50 - nx) / 100) * overflowX : 0;
  const translateY: number = canPanY ? ((50 - ny) / 100) * overflowY : 0;
  return {
    ready: true,
    renderW: renderW,
    renderH: renderH,
    overflowX: overflowX,
    overflowY: overflowY,
    canPanX: canPanX,
    canPanY: canPanY,
    translateX: translateX,
    translateY: translateY
  };
}

/**
 * 计算设置页预览舞台内按当前首页窗口真实比例缩略而成的「首页视口取景框」尺寸：
 * 确保竖屏手机、横屏、折叠屏展开态、平板与自由窗口下的溢出方向与实际首页 100% 一致。
 */
export function computeHomeBgPreviewFrame(
  stageW: number,
  stageH: number,
  homeW: number,
  homeH: number,
  padH: number = 14,
  padV: number = 12
): HomeBgPreviewFrame {
  const safeStageW: number = Number.isFinite(stageW) && stageW > 40 ? stageW : 320;
  const safeStageH: number = Number.isFinite(stageH) && stageH > 60 ? stageH : 220;
  const safeHomeW: number = Number.isFinite(homeW) && homeW > 40 ? homeW : 390;
  const safeHomeH: number = Number.isFinite(homeH) && homeH > 40 ? homeH : 844;
  const availW: number = Math.max(60, safeStageW - Math.max(0, padH) * 2);
  const availH: number = Math.max(80, safeStageH - Math.max(0, padV) * 2);
  const homeRatio: number = Math.max(0.35, Math.min(2.5, safeHomeW / safeHomeH));
  const availRatio: number = availW / availH;
  if (availRatio > homeRatio) {
    return {
      frameW: Math.max(48, Math.round(availH * homeRatio * 10) / 10),
      frameH: Math.round(availH * 10) / 10
    };
  }
  return {
    frameW: Math.round(availW * 10) / 10,
    frameH: Math.max(60, Math.round((availW / homeRatio) * 10) / 10)
  };
}

/**
 * 将预览区跟手拖拽位移（vp）换算为归一化位置百分比（0~100）：
 * 手指向右拖（deltaX > 0）使图片向右滑动、露出图片更左侧区域，因此 posX 减小，1:1 跟手无反向感。
 */
export function applyHomeBgDragDelta(
  startPosX: number,
  startPosY: number,
  deltaX: number,
  deltaY: number,
  overflowX: number,
  overflowY: number
): HomeBgPosPoint {
  const baseX: number = normalizeHomeBgPosX(startPosX);
  const baseY: number = normalizeHomeBgPosY(startPosY);
  let nextX: number = baseX;
  let nextY: number = baseY;
  if (Number.isFinite(overflowX) && overflowX > HOME_BG_OVERFLOW_EPS_VP && Number.isFinite(deltaX)) {
    nextX = normalizeHomeBgPosX(baseX - (deltaX / overflowX) * 100);
  }
  if (Number.isFinite(overflowY) && overflowY > HOME_BG_OVERFLOW_EPS_VP && Number.isFinite(deltaY)) {
    nextY = normalizeHomeBgPosY(baseY - (deltaY / overflowY) * 100);
  }
  return { posX: nextX, posY: nextY };
}

/** 判断 EXIF Orientation 标签/数值是否交换图像宽高轴（90° / 270° 旋转或转置） */
export function shouldSwapHomeBgExifAxes(rawOrientation: string): boolean {
  const norm: string = rawOrientation.trim().toLowerCase();
  return norm === '5' || norm === '6' || norm === '7' || norm === '8' ||
    norm === 'left-top' || norm === 'right-top' || norm === 'right-bottom' || norm === 'left-bottom';
}

export function resolveHomeBgPositionHint(canPanX: boolean, canPanY: boolean, hasImageSize: boolean): string {
  if (!hasImageSize) {
    return '选择图片后，可拖动上方预览或调节下方滑块自由定位展示区域';
  }
  if (canPanX) {
    return '当前图片宽度超出首页屏幕，可拖动预览或滑块左右调整显示位置';
  }
  if (canPanY) {
    return '当前图片高度超出首页屏幕，可拖动预览或滑块上下调整显示位置';
  }
  return '当前图片比例与首页屏幕基本一致，已自动完整适配';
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
