import { VideoStreamTrack } from '../../common/Types';
import { md5Hex } from '../net/Md5';

export const BILI_APP_KEY: string = '1d8b6e7d45233436';

export const BILI_APP_SEC: string = '560c52ccd288fed045859ed18bffd973';

export const BILI_APP_UA: string = 'Mozilla/5.0 BiliDroid/8.43.0 (bbcallen@gmail.com)';

export const VIDEO_APP_UA: string =
  'Mozilla/5.0 BiliDroid/8.43.0 (bbcallen@gmail.com) os/android model/android mobi_app/android build/8430300 channel/master innerVer/8430300 osVer/15 network/2';

export function signBiliAppParams(params: Record<string, string>): Record<string, string> {
  const out: Record<string, string> = {};
  const ks: string[] = Object.keys(params);
  for (let i = 0; i < ks.length; i++) {
    out[ks[i]] = params[ks[i]];
  }
  out['appkey'] = BILI_APP_KEY;
  out['build'] = '8430300';
  out['mobi_app'] = 'android';
  out['platform'] = 'android';
  out['ts'] = String(Math.floor(Date.now() / 1000));
  const sorted: string[] = Object.keys(out).sort();
  const parts: string[] = [];
  for (let i = 0; i < sorted.length; i++) {
    const k: string = sorted[i];
    parts.push(encodeURIComponent(k) + '=' + encodeURIComponent(out[k]));
  }
  out['sign'] = md5Hex(parts.join('&') + BILI_APP_SEC);
  return out;
}

export function asObj(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== undefined && v !== null && typeof v === 'object' && !Array.isArray(v)) {
    return v as Record<string, Object>;
  }
  return null;
}

export function asNum(v: Object | undefined | null, fallback: number = 0): number {
  if (typeof v === 'number' && Number.isFinite(v)) {
    return v;
  }
  if (typeof v === 'string') {
    const n: number = Number(v);
    if (Number.isFinite(n)) {
      return n;
    }
  }
  return fallback;
}

export function asStr(v: Object | undefined | null): string {
  if (v === undefined || v === null) {
    return '';
  }
  return String(v);
}

/**
 * 规范化 B 站 `/x/player/online/total` 返回的在线观看人数文案：
 * - 剔除首尾空白，拦截占位符与无效值（`""`、`"-"`、`"--"`、`"0"`、`"null"`、`"undefined"`、`"NaN"`）；
 * - 保留合法数字及官方简写（如 `"1"`、`"23"`、`"1000+"`、`"1.2万+"`）。
 */
export function normalizeOnlineWatchingText(raw: string): string {
  const s: string = raw.trim();
  if (s === '' || s === '-' || s === '--' || s === '0') {
    return '';
  }
  const low: string = s.toLowerCase();
  if (low === 'null' || low === 'undefined' || low === 'nan') {
    return '';
  }
  return s;
}

/**
 * 从 `/x/player/online/total` 的 `data` 对象中解析最终展示的在线人数：
 * - 优先使用全端汇总 `total`；当 `total` 为空或 `"-"` 时平滑回退网页端 `count`。
 */
export function resolveOnlineTotalFromData(data: Record<string, Object> | null): string {
  if (data === null) {
    return '';
  }
  const totalText: string = normalizeOnlineWatchingText(asStr(data['total']));
  if (totalText !== '') {
    return totalText;
  }
  return normalizeOnlineWatchingText(asStr(data['count']));
}

export function qualityLabelOf(qn: number): string {
  if (qn === 127) {
    return '8K 超高清';
  }
  if (qn === 126) {
    return '杜比视界';
  }
  if (qn === 125) {
    return 'HDR 真彩';
  }
  if (qn === 120) {
    return '4K 超清';
  }
  if (qn === 116) {
    return '1080P 60帧';
  }
  if (qn === 112) {
    return '1080P+ 高码率';
  }
  if (qn === 80) {
    return '1080P 高清';
  }
  if (qn === 74) {
    return '720P 60帧';
  }
  if (qn === 64) {
    return '720P 高清';
  }
  if (qn === 32) {
    return '480P 清晰';
  }
  if (qn === 16) {
    return '360P 流畅';
  }
  if (qn === 30251) {
    return 'Hi-Res 音频';
  }
  if (qn === 30250) {
    return '杜比全景声';
  }
  if (qn === 30280) {
    return '192K 音频';
  }
  if (qn === 30232) {
    return '132K 音频';
  }
  if (qn === 30216) {
    return '64K 音频';
  }
  if (qn >= 30000) {
    return '纯音频';
  }
  return qn + 'P';
}

export function qualityBadgeText(qn: number): string {
  if (qn >= 30000) {
    return '音频';
  }
  if (qn === 127) {
    return '8K';
  }
  if (qn === 126) {
    return '杜比视界';
  }
  if (qn === 125) {
    return 'HDR';
  }
  if (qn === 120) {
    return '4K';
  }
  if (qn === 116) {
    return '1080P60';
  }
  if (qn === 112) {
    return '1080P+';
  }
  if (qn === 80) {
    return '1080P';
  }
  if (qn === 74) {
    return '720P60';
  }
  if (qn === 64) {
    return '720P';
  }
  if (qn === 32) {
    return '480P';
  }
  if (qn === 16) {
    return '360P';
  }
  return qn + 'P';
}

export function isHdrQuality(qn: number): boolean {
  return qn === 125 || qn === 126;
}

export function isDolbyVisionQuality(qn: number): boolean {
  return qn === 126;
}

export function isDolbyVisionCodec(codecs: string): boolean {
  const low: string = codecs.toLowerCase().trim();
  return low.startsWith('dvh1') || low.startsWith('dvhe') ||
    low.startsWith('dav1') || low.startsWith('dvav') || low.startsWith('dva1');
}

export function isDolbyVisionTrack(track: VideoStreamTrack): boolean {
  return isDolbyVisionQuality(track.id) || isDolbyVisionCodec(track.codecs);
}

export function isHdrCodec(codecs: string): boolean {
  const low: string = codecs.toLowerCase().trim();
  if (isDolbyVisionCodec(low)) {
    return true;
  }
  if (low.startsWith('hev1.2.') || low.startsWith('hvc1.2.')) {
    return true;
  }
  if (low.startsWith('av01.')) {
    const parts: string[] = low.split('.');
    if (parts.length >= 4 && (parts[3] === '10' || parts[3] === '12')) {
      return true;
    }
  }
  return false;
}

export function isHdrTrack(track: VideoStreamTrack): boolean {
  // 10 位编码能力不等于 HDR 信号。普通档的 HEVC Main 10、AV1 10-bit SDR
  // 仍可走全彩增强，容器未标明的 HDR 由 AVPlayer 在 prepared 后补充识别。
  if (isHdrQuality(track.id) || isDolbyVisionCodec(track.codecs)) {
    return true;
  }
  const codec: string = track.codecs.trim().toLowerCase();
  if (codec.startsWith('av01.')) {
    // AV1 codec string 的第八段为 transferCharacteristics，16 为 PQ，18 为 HLG。
    const parts: string[] = codec.split('.');
    return parts.length >= 8 && (parts[7] === '16' || parts[7] === '18');
  }
  return false;
}

export function parseDashTrack(raw: Record<string, Object>): VideoStreamTrack | null {
  const baseUrl: string = asStr(raw['baseUrl'] ?? raw['base_url']);
  if (baseUrl === '') {
    return null;
  }
  const backups: string[] = [];
  const rawBack = raw['backupUrl'] ?? raw['backup_url'];
  if (Array.isArray(rawBack)) {
    for (let i = 0; i < rawBack.length; i++) {
      const s: string = asStr(rawBack[i] as Object);
      if (s !== '') {
        backups.push(s);
      }
    }
  }
  const segBase: Record<string, Object> | null = asObj(raw['SegmentBase'] ?? raw['segment_base']);
  const idNum: number = asNum(raw['id']);
  return {
    id: idNum,
    label: qualityLabelOf(idNum),
    baseUrl: baseUrl,
    backupUrls: backups,
    bandwidth: asNum(raw['bandwidth'], 1000000),
    mimeType: asStr(raw['mimeType'] ?? raw['mime_type']),
    codecs: asStr(raw['codecs']),
    width: asNum(raw['width']),
    height: asNum(raw['height']),
    frameRate: asStr(raw['frameRate'] ?? raw['frame_rate']),
    initRange: segBase !== null ? asStr(segBase['Initialization'] ?? segBase['initialization']) : '',
    indexRange: segBase !== null ? asStr(segBase['indexRange'] ?? segBase['index_range']) : ''
  };
}

/** 解析 B 站 playurl `support_formats` 中的每档清晰度编码声明列表（如 126 -> ['hvc1.2.4.L153.90'] / ['dvh1.05.07']） */
export function parseSupportFormatCodecs(rawSupportFormats: Object | undefined | null): Record<number, string[]> | undefined {
  if (!Array.isArray(rawSupportFormats) || rawSupportFormats.length === 0) {
    return undefined;
  }
  const map: Record<number, string[]> = {};
  let hasAny: boolean = false;
  for (let i = 0; i < rawSupportFormats.length; i++) {
    const item: Record<string, Object> | null = asObj(rawSupportFormats[i] as Object);
    if (item === null) {
      continue;
    }
    const qn: number = asNum(item['quality']);
    if (qn <= 0) {
      continue;
    }
    const rawCodecs = item['codecs'];
    if (!Array.isArray(rawCodecs) || rawCodecs.length === 0) {
      continue;
    }
    const list: string[] = [];
    for (let j = 0; j < rawCodecs.length; j++) {
      const c: string = asStr(rawCodecs[j] as Object).trim();
      if (c !== '' && list.indexOf(c) < 0) {
        list.push(c);
      }
    }
    if (list.length > 0) {
      map[qn] = list;
      hasAny = true;
    }
  }
  return hasAny ? map : undefined;
}
