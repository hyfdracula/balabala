/**
 * 站外系统分享卡片纯逻辑规则模块（无鸿蒙 SDK 运行时依赖，供 ShareHelper / ShareCardRenderer 与单测复用）：
 * - 封面地址规范化与多级候选缩略图构造（修复 @960w.webp 未剥离导致 32KB 缩略图压缩失败与 file:// 忽略问题）；
 * - 缩略图等比降采样尺寸与海报 16:9 居中裁切矩形计算；
 * - 统一标题/简介/时长标签/BV 号/QQ 富文案拼装与多行截断排版。
 */

export const SHARE_THUMB_MAX_BYTES: number = 28672;
export const SHARE_THUMB_PRIMARY_MAX_EDGE: number = 280;
export const SHARE_THUMB_FALLBACK_MAX_EDGE: number = 160;
export const SHARE_SQUARE_THUMB_PRIMARY_EDGE: number = 240;
export const SHARE_SQUARE_THUMB_FALLBACK_EDGE: number = 160;
export const SHARE_SQUARE_THUMB_URI_MAX_EDGE: number = 400;
export const SHARE_POSTER_COVER_MAX_EDGE: number = 760;
export const SHARE_POSTER_WIDTH: number = 760;
export const SHARE_POSTER_HEIGHT: number = 740;
export const SHARE_POSTER_COVER_HEIGHT: number = 428;
export const SHARE_POSTER_SAFE_PAD_X: number = 38;
export const SHARE_POSTER_QR_BOX_SIZE: number = 192;
export const SHARE_POSTER_FOOTER_CHIP_HEIGHT: number = 34;
export const SHARE_POSTER_FOOTER_CHIP_GAP: number = 10;
export const SHARE_POSTER_BADGE_MAX_TEXT_W: number = 128;
export const SHARE_POSTER_META_MAX_TEXT_W: number = 220;
export const SHARE_POSTER_DURATION_MAX_TEXT_W: number = 160;
export const SHARE_CACHE_MAX_FILES: number = 12;
export const SHARE_THUMB_QUALITIES: number[] = [72, 52, 34, 20];
export const SHARE_THUMB_FALLBACK_QUALITIES: number[] = [45, 25];
export const SHARE_SQUARE_THUMB_QUALITIES: number[] = [82, 68, 52, 36, 22];
export const SHARE_SQUARE_THUMB_FALLBACK_QUALITIES: number[] = [50, 32, 20];

export interface ShareVideoPayload {
  title: string;
  ownerName: string;
  url: string;
  coverUrl: string;
  durationSec?: number;
  bvid?: string;
  isBangumi?: boolean;
  isLive?: boolean;
}

export interface ShareCoverSource {
  kind: 'file' | 'network' | 'none';
  localUri: string;
  candidates: string[];
}

export interface SharePixelSize {
  width: number;
  height: number;
}

export interface ShareCropRect {
  sx: number;
  sy: number;
  sw: number;
  sh: number;
}

export interface ShareSquareThumbPlan {
  crop: ShareCropRect;
  targetEdge: number;
}

export interface SharePosterRect {
  x: number;
  y: number;
  w: number;
  h: number;
}

export interface SharePosterLayoutInput {
  titleLineCount: number;
  badgeTextWidth: number;
  hasBadge: boolean;
  metaCodeTextWidth: number;
  hasMetaCode: boolean;
  durationTextWidth: number;
  hasDuration: boolean;
  hasRealQr: boolean;
}

export interface SharePosterLayout {
  cardWidth: number;
  cardHeight: number;
  coverRect: SharePosterRect;
  scrimRect: SharePosterRect | null;
  durationRect: SharePosterRect | null;
  dividerY: number;
  qrBoxRect: SharePosterRect;
  qrCaptionCenterX: number;
  qrCaptionCenterY: number;
  qrCaptionText: string;
  leftX: number;
  leftMaxW: number;
  titleTop: number;
  titleLineStep: number;
  ownerY: number;
  footerY: number;
  footerChipH: number;
  badgeRect: SharePosterRect | null;
  badgeMaxTextW: number;
  metaCodeRect: SharePosterRect | null;
  metaCodeMaxTextW: number;
}

export interface ShareCardCopyModel {
  cleanUrl: string;
  cleanTitle: string;
  ownerLine: string;
  description: string;
  badgeLabel: string;
  durationBadge: string;
  metaCode: string;
  richTextShareContent: string;
  hyperlinkLabel: string;
  posterLabel: string;
  textLabel: string;
  cacheKey: string;
}

function isBiliBfsHost(url: string): boolean {
  const lower: string = url.toLowerCase();
  return lower.indexOf('hdslb.com') >= 0 || lower.indexOf('biliimg.com') >= 0;
}

/** 剥离 B 站 BFS 图床 @... 缩略图后缀，保留原图直链 */
export function stripBiliCoverSuffix(rawUrl: string): string {
  const u: string = rawUrl.trim();
  if (u === '' || !isBiliBfsHost(u)) {
    return u;
  }
  const atIdx: number = u.lastIndexOf('@');
  const slashIdx: number = u.lastIndexOf('/');
  if (atIdx > slashIdx) {
    return u.substring(0, atIdx);
  }
  return u;
}

/**
 * 解析封面来源并生成按优先级排序的下载候选列表：
 * - file:// 或本地绝对路径：直接走本地沙箱读取；
 * - B 站图床（含已带 @960w.webp/@480w.webp 后缀）：先剥离旧后缀，再依次请求 640x400 JPG -> 360x225 JPG -> 原图；
 * - 其余普通网络图或带查询参数签名图：补齐 https 后原样请求，避免破坏签名参数。
 */
export function resolveShareCoverSource(rawCover: string): ShareCoverSource {
  const trimmed: string = rawCover.trim();
  if (trimmed === '') {
    return { kind: 'none', localUri: '', candidates: [] };
  }
  if (trimmed.startsWith('file://') || (trimmed.startsWith('/') && !trimmed.startsWith('//'))) {
    return { kind: 'file', localUri: trimmed, candidates: [] };
  }
  let normalized: string = trimmed;
  if (normalized.startsWith('//')) {
    normalized = 'https:' + normalized;
  } else if (normalized.startsWith('http://')) {
    normalized = 'https://' + normalized.substring(7);
  }
  if (!normalized.startsWith('https://')) {
    return { kind: 'none', localUri: '', candidates: [] };
  }
  const hasQueryOrHash: boolean = normalized.indexOf('?') >= 0 || normalized.indexOf('#') >= 0;
  if (isBiliBfsHost(normalized) && !hasQueryOrHash) {
    const orig: string = stripBiliCoverSuffix(normalized);
    const lowerOrig: string = orig.toLowerCase();
    const isGif: boolean = lowerOrig.endsWith('.gif');
    if (orig !== '' && !isGif) {
      const list: string[] = [
        orig + '@640w_400h_1c.jpg',
        orig + '@360w_225h_1c.jpg',
        orig
      ];
      return { kind: 'network', localUri: '', candidates: list };
    }
  }
  return { kind: 'network', localUri: '', candidates: [normalized] };
}

/** 计算等比约束在 maxLongEdge 内的目标像素尺寸，确保降采样后体积稳定落入 ShareKit 32KB 上限内 */
export function computeBoundedImageSize(srcW: number, srcH: number, maxLongEdge: number): SharePixelSize {
  const safeMax: number = Math.max(32, Math.floor(maxLongEdge));
  if (!Number.isFinite(srcW) || !Number.isFinite(srcH) || srcW <= 0 || srcH <= 0) {
    return { width: safeMax, height: Math.max(32, Math.round(safeMax * 0.625)) };
  }
  const longEdge: number = Math.max(srcW, srcH);
  if (longEdge <= safeMax) {
    return {
      width: Math.max(16, Math.round(srcW)),
      height: Math.max(16, Math.round(srcH))
    };
  }
  const scale: number = safeMax / longEdge;
  return {
    width: Math.max(16, Math.round(srcW * scale)),
    height: Math.max(16, Math.round(srcH * scale))
  };
}

/** 计算 Cover-Fit（等比居中裁切铺满）源图矩形，兼容 16:9 / 16:10 / 4:3 / 竖版番剧封面 */
export function computeCenterCropRect(
  srcW: number,
  srcH: number,
  dstW: number,
  dstH: number
): ShareCropRect {
  if (!Number.isFinite(srcW) || !Number.isFinite(srcH) || srcW <= 0 || srcH <= 0 ||
    !Number.isFinite(dstW) || !Number.isFinite(dstH) || dstW <= 0 || dstH <= 0) {
    return { sx: 0, sy: 0, sw: Math.max(1, srcW), sh: Math.max(1, srcH) };
  }
  const srcRatio: number = srcW / srcH;
  const dstRatio: number = dstW / dstH;
  if (Math.abs(srcRatio - dstRatio) < 0.005) {
    return { sx: 0, sy: 0, sw: srcW, sh: srcH };
  }
  if (srcRatio > dstRatio) {
    const cropW: number = srcH * dstRatio;
    return {
      sx: Math.max(0, (srcW - cropW) * 0.5),
      sy: 0,
      sw: cropW,
      sh: srcH
    };
  }
  const cropH: number = srcW / dstRatio;
  return {
    sx: 0,
    sy: Math.max(0, (srcH - cropH) * 0.5),
    sw: srcW,
    sh: cropH
  };
}

/**
 * 计算 1:1 方形视频封面缩略图的居中裁切区与输出边长：
 * - 对齐 HarmonyOS ShareKit 链接模板推荐 1:1 缩略图比例与微信/QQ 卡片方形缩略图槽位；
 * - 兼容 16:9 / 16:10 / 4:3 / 竖屏 9:16 封面，小图不强行放大失真。
 */
export function computeSquareThumbnailPlan(
  srcW: number,
  srcH: number,
  maxEdge: number
): ShareSquareThumbPlan {
  const safeMax: number = Math.max(64, Math.floor(maxEdge));
  if (!Number.isFinite(srcW) || !Number.isFinite(srcH) || srcW <= 0 || srcH <= 0) {
    return {
      crop: { sx: 0, sy: 0, sw: 1, sh: 1 },
      targetEdge: safeMax
    };
  }
  const crop: ShareCropRect = computeCenterCropRect(srcW, srcH, 1, 1);
  const shortEdge: number = Math.min(crop.sw, crop.sh);
  const targetEdge: number = Math.max(64, Math.min(safeMax, Math.round(shortEdge)));
  return {
    crop: crop,
    targetEdge: targetEdge
  };
}

/** 解析系统分享临时文件根目录：优先使用官方 ShareKit 推荐的持久化 filesDir，缺失时回退 cacheDir */
export function resolveShareStorageBaseDir(filesDir: string, cacheDir: string): string {
  const f: string = filesDir.trim();
  if (f !== '') {
    return f;
  }
  return cacheDir.trim();
}

/** 构造 1:1 方形缩略图缓存文件名（与历史非方形 thumb_*.jpg 隔离，避免旧缓存串用） */
export function buildShareThumbFilename(cacheKey: string): string {
  const cleanKey: string = cacheKey.trim() !== '' ? cacheKey.trim() : 'default';
  return 'thumb_sq_' + cleanKey + '.jpg';
}

/** 构造封面图卡海报缓存文件名（与旧版左上角压图角标 card_*.jpg 隔离，避免系统/三方预览缓存串用） */
export function buildSharePosterFilename(cacheKey: string): string {
  const cleanKey: string = cacheKey.trim() !== '' ? cacheKey.trim() : 'default';
  return 'card_v2_' + cleanKey + '.jpg';
}

function clampNonNegativeFinite(val: number): number {
  if (!Number.isFinite(val) || val < 0) {
    return 0;
  }
  return val;
}

/**
 * 计算 760x740 分享封面图卡纯几何布局：
 * - 顶部 16:9 封面区域严格禁止叠加左上角品牌角标（哔哩哔哩 / 番剧 / 直播），避免遮挡 UP 主封面内置标题与关键画面；
 * - 品牌/分区标签下移至底部白色信息栏左下方，与 BV/ep/房间号胶囊并排并与右侧「长按扫码观看」垂直中线对齐；
 * - 仅在存在视频时长时于封面右下角绘制轻量暗底渐层与时长胶囊，直播等无时长场景保持 100% 洁净封面。
 */
export function computeSharePosterLayout(input: SharePosterLayoutInput): SharePosterLayout {
  const cardW: number = SHARE_POSTER_WIDTH;
  const cardH: number = SHARE_POSTER_HEIGHT;
  const coverH: number = SHARE_POSTER_COVER_HEIGHT;
  const padX: number = SHARE_POSTER_SAFE_PAD_X;
  const qrSize: number = SHARE_POSTER_QR_BOX_SIZE;
  const chipH: number = SHARE_POSTER_FOOTER_CHIP_HEIGHT;
  const chipGap: number = SHARE_POSTER_FOOTER_CHIP_GAP;

  const coverRect: SharePosterRect = { x: 0, y: 0, w: cardW, h: coverH };

  let scrimRect: SharePosterRect | null = null;
  let durationRect: SharePosterRect | null = null;
  if (input.hasDuration) {
    const scrimH: number = 88;
    scrimRect = { x: 0, y: coverH - scrimH, w: cardW, h: scrimH };
    const durTextW: number = Math.min(
      SHARE_POSTER_DURATION_MAX_TEXT_W,
      clampNonNegativeFinite(input.durationTextWidth)
    );
    const durW: number = Math.ceil(durTextW) + 24;
    const durH: number = 34;
    durationRect = {
      x: cardW - padX - durW,
      y: coverH - 22 - durH,
      w: durW,
      h: durH
    };
  }

  const qrBoxX: number = cardW - padX - qrSize;
  const qrBoxY: number = coverH + 34;
  const qrBoxRect: SharePosterRect = { x: qrBoxX, y: qrBoxY, w: qrSize, h: qrSize };

  const leftX: number = padX;
  const leftMaxW: number = qrBoxX - leftX - 24;
  const titleTop: number = coverH + 38;
  const titleLineStep: number = 42;
  const ownerY: number = input.titleLineCount > 1 ? (coverH + 142) : (coverH + 104);

  const footerY: number = cardH - 74;
  const qrCaptionCenterX: number = qrBoxX + qrSize * 0.5;
  const qrCaptionCenterY: number = footerY + Math.floor(chipH * 0.5);
  const qrCaptionText: string = input.hasRealQr ? '长按扫码观看' : '打开 B 站搜索观看';

  let badgeRect: SharePosterRect | null = null;
  if (input.hasBadge) {
    const badgeTextW: number = Math.min(
      SHARE_POSTER_BADGE_MAX_TEXT_W,
      clampNonNegativeFinite(input.badgeTextWidth)
    );
    const badgeW: number = Math.ceil(badgeTextW) + 24;
    badgeRect = {
      x: leftX,
      y: footerY,
      w: badgeW,
      h: chipH
    };
  }

  const metaStartX: number = badgeRect !== null ? (badgeRect.x + badgeRect.w + chipGap) : leftX;
  const metaAvailW: number = Math.max(0, leftX + leftMaxW - metaStartX);
  const metaCodeMaxTextW: number = Math.max(0, Math.min(SHARE_POSTER_META_MAX_TEXT_W, metaAvailW - 24));
  let metaCodeRect: SharePosterRect | null = null;
  if (input.hasMetaCode && metaCodeMaxTextW >= 32) {
    const codeTextW: number = Math.min(
      metaCodeMaxTextW,
      clampNonNegativeFinite(input.metaCodeTextWidth)
    );
    const codeW: number = Math.ceil(codeTextW) + 24;
    metaCodeRect = {
      x: metaStartX,
      y: footerY,
      w: codeW,
      h: chipH
    };
  }

  return {
    cardWidth: cardW,
    cardHeight: cardH,
    coverRect: coverRect,
    scrimRect: scrimRect,
    durationRect: durationRect,
    dividerY: coverH,
    qrBoxRect: qrBoxRect,
    qrCaptionCenterX: qrCaptionCenterX,
    qrCaptionCenterY: qrCaptionCenterY,
    qrCaptionText: qrCaptionText,
    leftX: leftX,
    leftMaxW: leftMaxW,
    titleTop: titleTop,
    titleLineStep: titleLineStep,
    ownerY: ownerY,
    footerY: footerY,
    footerChipH: chipH,
    badgeRect: badgeRect,
    badgeMaxTextW: SHARE_POSTER_BADGE_MAX_TEXT_W,
    metaCodeRect: metaCodeRect,
    metaCodeMaxTextW: metaCodeMaxTextW
  };
}

/** 格式化视频时长为 mm:ss 或 h:mm:ss */
export function formatShareDuration(durationSec: number): string {
  if (!Number.isFinite(durationSec) || durationSec <= 0) {
    return '';
  }
  const total: number = Math.floor(durationSec);
  const h: number = Math.floor(total / 3600);
  const m: number = Math.floor((total % 3600) / 60);
  const s: number = total % 60;
  const pad = (n: number): string => (n < 10 ? ('0' + String(n)) : String(n));
  if (h > 0) {
    return String(h) + ':' + pad(m) + ':' + pad(s);
  }
  return pad(m) + ':' + pad(s);
}

/** 从 BV 号或分享 URL 中提取简洁短标（BVxxx / ep123 / 房间 123） */
export function extractShareMetaCode(bvid: string, url: string, isLive: boolean): string {
  const cleanBv: string = bvid.trim();
  if (!isLive && cleanBv !== '') {
    return cleanBv;
  }
  const epMatch: RegExpMatchArray | null = url.match(/\/bangumi\/play\/(ep\d+|ss\d+)/i);
  if (epMatch !== null && epMatch[1] !== undefined) {
    return epMatch[1];
  }
  const bvMatch: RegExpMatchArray | null = url.match(/\/video\/(BV[0-9A-Za-z]+)/i);
  if (bvMatch !== null && bvMatch[1] !== undefined) {
    return bvMatch[1];
  }
  if (isLive) {
    const liveMatch: RegExpMatchArray | null = url.match(/live\.bilibili\.com\/(\d+)/i);
    if (liveMatch !== null && liveMatch[1] !== undefined) {
      return '房间 ' + liveMatch[1];
    }
  }
  return 'bilibili.com';
}

function fnv1aHex(input: string): string {
  let h: number = 0x811c9dc5;
  for (let i = 0; i < input.length; i++) {
    h ^= input.charCodeAt(i);
    h = Math.imul(h, 0x01000193);
  }
  return (h >>> 0).toString(16).padStart(8, '0');
}

/** 构造统一分享文案、标签与缓存键 */
export function buildShareCardCopy(payload: ShareVideoPayload): ShareCardCopyModel {
  const cleanUrl: string = payload.url.trim();
  const cleanTitle: string = payload.title.trim() !== '' ? payload.title.trim() : cleanUrl;
  const cleanOwner: string = payload.ownerName.trim();
  const isBangumi: boolean = payload.isBangumi === true;
  const isLive: boolean = payload.isLive === true;
  const durationSec: number = payload.durationSec !== undefined ? payload.durationSec : 0;
  const bvid: string = payload.bvid !== undefined ? payload.bvid.trim() : '';

  const badgeLabel: string = isLive ? '直播' : (isBangumi ? '番剧' : '哔哩哔哩');
  const ownerPrefix: string = isLive ? '主播：' : 'UP主：';
  const ownerLine: string = cleanOwner !== ''
    ? (ownerPrefix + cleanOwner)
    : (isLive ? '哔哩哔哩直播' : (isBangumi ? '哔哩哔哩番剧' : '哔哩哔哩视频'));
  const description: string = cleanOwner !== ''
    ? (ownerPrefix + cleanOwner + ' \u00B7 ' + (isLive ? '哔哩哔哩直播' : (isBangumi ? '哔哩哔哩番剧' : '哔哩哔哩')))
    : (isLive ? '哔哩哔哩直播' : (isBangumi ? '哔哩哔哩番剧' : '哔哩哔哩视频'));
  const durationBadge: string = isLive ? '' : formatShareDuration(durationSec);
  const metaCode: string = extractShareMetaCode(bvid, cleanUrl, isLive);

  // 为 QQ 等仅读取纯文本/URL 的接收端提供带标题与作者的富文案（而非裸链接）
  const richLines: string[] = ['\u3010' + cleanTitle + '\u3011'];
  if (cleanOwner !== '') {
    richLines.push(ownerLine);
  }
  if (cleanUrl !== '') {
    richLines.push(cleanUrl);
  }
  const richTextShareContent: string = richLines.join('\n');

  const cacheSeed: string = cleanUrl + '|' + cleanTitle + '|' + cleanOwner + '|' +
    payload.coverUrl.trim() + '|' + String(Math.floor(durationSec)) + '|' + metaCode;
  const cacheKey: string = fnv1aHex(cacheSeed);

  return {
    cleanUrl: cleanUrl,
    cleanTitle: cleanTitle,
    ownerLine: ownerLine,
    description: description,
    badgeLabel: badgeLabel,
    durationBadge: durationBadge,
    metaCode: metaCode,
    richTextShareContent: richTextShareContent,
    hyperlinkLabel: '链接卡片',
    posterLabel: '封面图卡',
    textLabel: '标题文案',
    cacheKey: cacheKey
  };
}

function charDisplayUnits(ch: string): number {
  const code: number = ch.charCodeAt(0);
  if (code <= 0x7f) {
    return 1;
  }
  return 2;
}

/** CJK 感知多行标题折行与末尾省略号截断（纯逻辑兜底 + 单元测试覆盖） */
export function wrapCardTitleLines(
  rawTitle: string,
  maxUnitsPerLine: number,
  maxLines: number
): string[] {
  const text: string = rawTitle.replace(/[\r\n\t]+/g, ' ').trim();
  if (text === '') {
    return [];
  }
  const limit: number = Math.max(6, Math.floor(maxUnitsPerLine));
  const linesLimit: number = Math.max(1, Math.floor(maxLines));
  const lines: string[] = [];
  let cur: string = '';
  let curUnits: number = 0;

  for (let i = 0; i < text.length; i++) {
    const ch: string = text.charAt(i);
    const u: number = charDisplayUnits(ch);
    if (curUnits + u > limit && cur !== '') {
      if (lines.length + 1 >= linesLimit) {
        let trimmed: string = cur;
        let used: number = curUnits;
        while (trimmed.length > 0 && used + 2 > limit) {
          const last: string = trimmed.charAt(trimmed.length - 1);
          used -= charDisplayUnits(last);
          trimmed = trimmed.substring(0, trimmed.length - 1);
        }
        lines.push(trimmed.trimEnd() + '...');
        return lines;
      }
      lines.push(cur.trimEnd());
      cur = ch === ' ' ? '' : ch;
      curUnits = ch === ' ' ? 0 : u;
    } else {
      cur += ch;
      curUnits += u;
    }
  }
  if (cur !== '') {
    lines.push(cur.trimEnd());
  }
  return lines;
}

export type ShareActionCardTone = 'neutral' | 'selected';

export interface ShareActionCardStyleTokens {
  tone: ShareActionCardTone;
  cardBgToken: 'surface2' | 'accentTintCard';
  cardBorderToken: 'line' | 'accentTintBorder';
  cardBorderWidth: number;
  iconBgToken: 'surface3' | 'accentSoft';
}

/**
 * 分享面板动作卡片视觉语义规则：
 * - 仅当动作项属于可选状态项且处于选中态时才使用选中态令牌（accentTintCard / accentTintBorder / accentSoft）；
 * - 站外「系统分享」「封面图卡」均为无状态即时触发动作，必须统一使用中性动作卡片令牌，避免误示为已选中。
 */
export function resolveShareActionCardStyle(
  selectable: boolean,
  selected: boolean
): ShareActionCardStyleTokens {
  if (selectable && selected) {
    return {
      tone: 'selected',
      cardBgToken: 'accentTintCard',
      cardBorderToken: 'accentTintBorder',
      cardBorderWidth: 0.8,
      iconBgToken: 'accentSoft'
    };
  }
  return {
    tone: 'neutral',
    cardBgToken: 'surface2',
    cardBorderToken: 'line',
    cardBorderWidth: 0.5,
    iconBgToken: 'surface3'
  };
}
