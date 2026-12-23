/**
 * 杜比视界（Dolby Vision，qn=126）分级识别、解锁策略与 Profile 8 兼容层规范化纯逻辑引擎（零鸿蒙 SDK 依赖，可直接由 Node 回归单测覆盖）：
 * - 区分 B 站 qn=126 的三类实际码流：
 *   1. 兼容基础层标准 HEVC（如 B 站主流 Profile 8.4 HLG / 8.1 HDR10 标为 hvc1.2.* / hev1.2.*）：鸿蒙原生 AVPlayer 可直接硬解 HDR，色彩准确；
 *   2. 兼容基础层 DV FourCC（如 dvh1.08.* / dvhe.08.* / dvh1.04.* / dvh1.07.* / dva1.09.* / dvav.09.*）：携带 HLG / HDR10 / SDR 标准基础层，
 *      经 MPD 编码声明与 fMP4 stsd 四字符（dvh1->hvc1 / dvhe->hev1，且校验 dvvC/dvcC bl_signal_compatibility_id 非 0）无损归一化即可原生硬解；
 *   3. 无兼容基础层 Profile 5（dvh1.05.* / dvhe.05.*，专有 IPTPQc2 色域，bl_signal_compatibility_id=0）：鸿蒙 AVPlayer 无重塑管线，直出会紫绿偏色。
 * - 提供三档用户策略（compat 默认智能解锁 / unlock_all 强制解锁全部对齐 PiliPlus / downgrade 始终降级兼容旧行为），
 *   并在需降级或解码失败时严格遵守 126 -> 125 (HDR 真彩) -> 120 (4K SDR) 顺延契约。
 */

import { PlayStreamBundle, VideoStreamTrack } from '../../common/Types';
import {
  isDolbyVisionCodec,
  isDolbyVisionQuality,
  isDolbyVisionTrack,
  qualityLabelOf
} from '../api/BiliApiJson';

export const DOLBY_VISION_MODE_COMPAT: string = 'compat';
export const DOLBY_VISION_MODE_UNLOCK_ALL: string = 'unlock_all';
export const DOLBY_VISION_MODE_DOWNGRADE: string = 'downgrade';

export type DolbyVisionCodecKind =
  | 'not_dv'
  | 'dv_compat_hevc'
  | 'dv_compat_avc'
  | 'dv_profile5'
  | 'dv_unknown';

export type BundleDolbyVisionStatus =
  | 'none'
  | 'playable_native'
  | 'playable_compat'
  | 'playable_forced'
  | 'downgrade_p5'
  | 'downgrade_user'
  | 'vip_locked';

export interface Mp4DvInitInspectResult {
  foundVideoEntry: boolean;
  sampleEntryFourCc: string;
  hasDvBox: boolean;
  dvBoxType: string;
  dvProfile: number;
  dvLevel: number;
  blCompatId: number;
  hasHvcC: boolean;
  hasAvcC: boolean;
  isProfile5: boolean;
  hasCompatBaseLayer: boolean;
  patched: boolean;
  patchedToFourCc: string;
}

export function normalizeDolbyVisionMode(raw: string): string {
  if (raw === DOLBY_VISION_MODE_UNLOCK_ALL || raw === DOLBY_VISION_MODE_DOWNGRADE) {
    return raw;
  }
  return DOLBY_VISION_MODE_COMPAT;
}

export function dolbyVisionModeShortLabel(mode: string): string {
  const m: string = normalizeDolbyVisionMode(mode);
  if (m === DOLBY_VISION_MODE_UNLOCK_ALL) {
    return '全部解锁';
  }
  if (m === DOLBY_VISION_MODE_DOWNGRADE) {
    return '始终降级';
  }
  return '智能解锁（推荐）';
}

export function dolbyVisionModeSummarySubtitle(mode: string, dvNativeSupported: boolean): string {
  if (dvNativeSupported) {
    return '当前设备支持原生杜比视界，所有杜比视界视频均可直出播放';
  }
  const m: string = normalizeDolbyVisionMode(mode);
  if (m === DOLBY_VISION_MODE_UNLOCK_ALL) {
    return '已开启「全部解锁」：对齐 PiliPlus，Profile 8 与 Profile 5 杜比视界均直接解锁播放（少数无兼容层 Profile 5 片源在未授权设备上可能偏色，报错自动兜底）';
  }
  if (m === DOLBY_VISION_MODE_DOWNGRADE) {
    return '已设为「始终降级」：保留旧版策略，所有杜比视界片源均自动降级至 HDR 真彩 / 4K SDR';
  }
  return '已开启「智能解锁」：自动解锁 Profile 8 (HLG / HDR10) 杜比视界直出播放，不再降级 4K；仅对无兼容层 Profile 5 安全降级 HDR 真彩 / 4K 防紫绿偏色';
}

/** 解析编解码字符串中的杜比视界 Profile 编号（如 dvh1.08.09 -> 8、dvh1.05.06 -> 5；无则返回 -1） */
export function parseDolbyVisionProfileFromCodec(codecs: string): number {
  const low: string = codecs.toLowerCase().trim();
  if (!isDolbyVisionCodec(low)) {
    return -1;
  }
  const parts: string[] = low.split('.');
  if (parts.length < 2) {
    return -1;
  }
  const pStr: string = parts[1].trim();
  if (pStr === '' || !/^\d+$/.test(pStr)) {
    return -1;
  }
  const n: number = Number(pStr);
  return Number.isFinite(n) && n >= 0 ? Math.floor(n) : -1;
}

/** 精确分类单个 codec 字符串的杜比视界兼容类型 */
export function classifyDolbyVisionCodec(codecs: string): DolbyVisionCodecKind {
  const low: string = codecs.toLowerCase().trim();
  if (!isDolbyVisionCodec(low)) {
    return 'not_dv';
  }
  const profile: number = parseDolbyVisionProfileFromCodec(low);
  if (low.startsWith('dvh1') || low.startsWith('dvhe')) {
    if (profile === 5) {
      return 'dv_profile5';
    }
    if (profile === 8 || profile === 4 || profile === 7) {
      return 'dv_compat_hevc';
    }
    return 'dv_unknown';
  }
  if (low.startsWith('dva1') || low.startsWith('dvav')) {
    if (profile === 9) {
      return 'dv_compat_avc';
    }
    return 'dv_unknown';
  }
  return 'dv_unknown';
}

/** 判断指定 codec 是否属于可安全按标准 HDR/SDR 基础层解码的杜比视界编码 */
export function isCodecBaseLayerCompatibleDolbyVision(codecs: string): boolean {
  const low: string = codecs.toLowerCase().trim();
  if (low === '') {
    return false;
  }
  const kind: DolbyVisionCodecKind = classifyDolbyVisionCodec(low);
  if (kind === 'dv_compat_hevc' || kind === 'dv_compat_avc') {
    return true;
  }
  if (kind === 'not_dv') {
    // B 站大量杜比视界 Profile 8.4 (HLG) / 8.1 (HDR10) 轨在 API 中直接标为 hvc1.2.* / hev1.2.* / avc1.* / av01.*
    return low.startsWith('hvc1') || low.startsWith('hev1') ||
      low.startsWith('avc1') || low.startsWith('avc3') || low.startsWith('av01');
  }
  return false;
}

/** 判断一条轨道是否为具备标准兼容基础层（HLG / HDR10 / SDR）的杜比视界轨 */
export function isTrackBaseLayerCompatibleDolbyVision(track: VideoStreamTrack): boolean {
  if (!isDolbyVisionTrack(track)) {
    return false;
  }
  return isCodecBaseLayerCompatibleDolbyVision(track.codecs);
}

/** 判断一条轨道是否为无兼容基础层的杜比视界 Profile 5（IPTPQc2） */
export function isTrackProfile5DolbyVision(track: VideoStreamTrack): boolean {
  return classifyDolbyVisionCodec(track.codecs) === 'dv_profile5';
}

/** 判断该 codec 是否需要在本地代理层执行 Profile 8 兼容基础层归一化（dvh1->hvc1 / dvhe->hev1 / dva1->avc1） */
export function needsDolbyVisionBaseLayerNormalize(codecs: string): boolean {
  const kind: DolbyVisionCodecKind = classifyDolbyVisionCodec(codecs);
  return kind === 'dv_compat_hevc' || kind === 'dv_compat_avc';
}

/**
 * 为本地 DASH MPD 规范化杜比视界编码声明：
 * - 设备原生支持杜比视界时原样透传；
 * - 非原生支持设备上遇到兼容基础层 Profile 8/4/7/9（dvh1.08.* / dvhe.08.* / dva1.09.*）时，
 *   规范化为鸿蒙 AVPlayer 原生识别的标准 HEVC Main10 / AVC 编码声明，避免 MPD 解析层拒播。
 */
export function normalizeMpdCodecForDolbyVision(
  codecs: string,
  dvSupported: boolean,
  dvMode: string = DOLBY_VISION_MODE_COMPAT
): string {
  if (dvSupported || codecs.trim() === '') {
    return codecs;
  }
  const mode: string = normalizeDolbyVisionMode(dvMode);
  if (mode === DOLBY_VISION_MODE_DOWNGRADE) {
    return codecs;
  }
  const low: string = codecs.toLowerCase().trim();
  const kind: DolbyVisionCodecKind = classifyDolbyVisionCodec(low);
  if (kind === 'dv_compat_hevc') {
    return low.startsWith('dvhe') ? 'hev1.2.4.L153.90' : 'hvc1.2.4.L153.90';
  }
  if (kind === 'dv_compat_avc') {
    return 'avc1.640032';
  }
  return codecs;
}

/**
 * 判断一条视频轨在当前设备能力与用户杜比视界策略下是否可直接播放（无需前置过滤降级）：
 * - 非杜比视界轨恒返回 true；
 * - 设备原生支持杜比视界恒返回 true；
 * - downgrade：所有杜比轨均返回 false（严格保持旧版 126 -> 125 -> 120 降级）；
 * - unlock_all：全部杜比轨均返回 true（对齐 PiliPlus，含 Profile 5）；
 * - compat（默认）：仅放行带标准兼容基础层的杜比轨（hvc1/hev1/dvh1.08/dvhe.08 等），安全拦截 Profile 5 (dvh1.05) 避免紫绿偏色。
 */
export function isDolbyVisionTrackPlayable(
  track: VideoStreamTrack,
  dvSupported: boolean,
  dvMode: string = DOLBY_VISION_MODE_COMPAT
): boolean {
  if (!isDolbyVisionTrack(track)) {
    return true;
  }
  if (dvSupported) {
    return true;
  }
  const mode: string = normalizeDolbyVisionMode(dvMode);
  if (mode === DOLBY_VISION_MODE_DOWNGRADE) {
    return false;
  }
  if (mode === DOLBY_VISION_MODE_UNLOCK_ALL) {
    return true;
  }
  return isTrackBaseLayerCompatibleDolbyVision(track);
}

/** 收集 PlayStreamBundle 中关于 qn=126 的全部已知编码声明（优先真实 dashVideos，其次 support_formats.codecs） */
export function collectBundleDolbyCodecs(bundle: PlayStreamBundle | null): string[] {
  const out: string[] = [];
  if (bundle === null) {
    return out;
  }
  for (let i = 0; i < bundle.dashVideos.length; i++) {
    const t: VideoStreamTrack = bundle.dashVideos[i];
    if (isDolbyVisionTrack(t) && t.codecs !== '' && out.indexOf(t.codecs) < 0) {
      out.push(t.codecs);
    }
  }
  if (out.length === 0 && bundle.formatCodecs !== undefined) {
    const fmtList: string[] | undefined = bundle.formatCodecs[126];
    if (Array.isArray(fmtList)) {
      for (let i = 0; i < fmtList.length; i++) {
        const c: string = fmtList[i];
        if (c !== '' && out.indexOf(c) < 0) {
          out.push(c);
        }
      }
    }
  }
  return out;
}

/** 判断当前片源的 qn=126 杜比视界状态（驱动画质面板徽章、切画质提示、全屏切换规划与 HDR 显示态） */
export function evaluateBundleDolbyVisionStatus(
  bundle: PlayStreamBundle | null,
  dvSupported: boolean,
  dvMode: string = DOLBY_VISION_MODE_COMPAT
): BundleDolbyVisionStatus {
  if (bundle === null) {
    return 'none';
  }
  const hasAccept126: boolean = bundle.acceptQuality.indexOf(126) >= 0;
  let hasDash126: boolean = false;
  let hasPlayableDash126: boolean = false;
  let hasCompatDash126: boolean = false;
  for (let i = 0; i < bundle.dashVideos.length; i++) {
    const t: VideoStreamTrack = bundle.dashVideos[i];
    if (t.id === 126) {
      hasDash126 = true;
      if (isTrackBaseLayerCompatibleDolbyVision(t)) {
        hasCompatDash126 = true;
      }
      if (isDolbyVisionTrackPlayable(t, dvSupported, dvMode)) {
        hasPlayableDash126 = true;
      }
    }
  }
  if (!hasAccept126 && !hasDash126) {
    return 'none';
  }
  const mode: string = normalizeDolbyVisionMode(dvMode);
  if (!hasDash126) {
    // 用户无 126 实际轨道（通常未开通大会员），仍结合 support_formats 识别是否为 P5
    if (bundle.dashVideos.length > 0) {
      return 'vip_locked';
    }
    if (dvSupported) {
      return 'playable_native';
    }
    if (mode === DOLBY_VISION_MODE_DOWNGRADE) {
      return 'downgrade_user';
    }
    if (mode === DOLBY_VISION_MODE_UNLOCK_ALL) {
      return 'playable_forced';
    }
    const fmtCodecs: string[] = collectBundleDolbyCodecs(bundle);
    if (fmtCodecs.length > 0) {
      for (let i = 0; i < fmtCodecs.length; i++) {
        if (isCodecBaseLayerCompatibleDolbyVision(fmtCodecs[i])) {
          return 'playable_compat';
        }
      }
      return 'downgrade_p5';
    }
    return 'downgrade_p5';
  }
  if (dvSupported) {
    return 'playable_native';
  }
  if (mode === DOLBY_VISION_MODE_DOWNGRADE) {
    return 'downgrade_user';
  }
  if (hasPlayableDash126) {
    return hasCompatDash126 ? 'playable_compat' : 'playable_forced';
  }
  return 'downgrade_p5';
}

/** 快捷判断当前 bundle 下的 qn=126 是否可以直接播放而无需前置降级 */
export function canBundlePlayDolbyVision(
  bundle: PlayStreamBundle | null,
  dvSupported: boolean,
  dvMode: string = DOLBY_VISION_MODE_COMPAT
): boolean {
  const status: BundleDolbyVisionStatus = evaluateBundleDolbyVisionStatus(bundle, dvSupported, dvMode);
  return status === 'playable_native' || status === 'playable_compat' || status === 'playable_forced';
}

/** 为画质选择列表（半模态 / 全屏浮层 / Story）生成杜比视界行的状态徽章文案（空字符串表示不展示额外降级徽章） */
export function dolbyVisionQualityBadgeText(
  status: BundleDolbyVisionStatus,
  hdrDisplaySupported: boolean,
  compact: boolean = false
): string {
  if (status === 'playable_native') {
    return '';
  }
  if (status === 'playable_compat') {
    return hdrDisplaySupported ? '' : (compact ? 'SDR' : 'SDR映射');
  }
  if (status === 'playable_forced') {
    return compact ? '解锁' : '强制解锁';
  }
  if (status === 'downgrade_p5') {
    return compact ? 'P5降级' : 'P5降级';
  }
  if (status === 'downgrade_user') {
    return compact ? '降级' : '自动降级';
  }
  return '';
}

/** 统一构造杜比视界降级时的轻提示文案（精确区分 Profile 5 无兼容层与用户策略降级） */
export function formatDolbyVisionDowngradeToast(
  status: BundleDolbyVisionStatus,
  resolvedQn: number,
  hasTrack126: boolean,
  hasTrack125: boolean,
  hdrEnabled: boolean,
  hdrDisplaySupported: boolean,
  alreadyOnTarget: boolean
): string {
  const targetLabel: string = qualityLabelOf(resolvedQn);
  const verb: string = alreadyOnTarget ? '当前为 ' : '已降级至 ';
  if (!hasTrack126) {
    return '当前账号或片源暂不支持杜比视界，' + (alreadyOnTarget ? '当前为 ' : '已播放 ') + targetLabel;
  }
  if (status === 'downgrade_user') {
    return '已按「始终降级」策略处理杜比视界，' + verb + targetLabel;
  }
  const no125: boolean = resolvedQn !== 125 && hdrEnabled && hdrDisplaySupported && !hasTrack125;
  if (no125) {
    return 'Profile 5 无兼容层且无 HDR 轨，' + verb + targetLabel + '（播放设置可全部解锁）';
  }
  return '杜比视界 Profile 5 无兼容层，' + verb + targetLabel + '（播放设置可全部解锁）';
}

/** 统一构造成功切至杜比视界 (126) 时的轻提示文案 */
export function formatDolbyVisionSwitchSuccessToast(
  status: BundleDolbyVisionStatus,
  hdrDisplaySupported: boolean
): string {
  if (status === 'playable_forced') {
    return '已强制解锁杜比视界（偏色可在播放设置切回智能解锁）';
  }
  if (!hdrDisplaySupported) {
    return '已切换至杜比视界（兼容层 · 当前屏幕 SDR 映射）';
  }
  return '已切换至杜比视界';
}

function readUint32BE(buf: Uint8Array, offset: number): number {
  return (((buf[offset] << 24) >>> 0) + (buf[offset + 1] << 16) + (buf[offset + 2] << 8) + buf[offset + 3]) >>> 0;
}

function readFourCc(buf: Uint8Array, offset: number): string {
  return String.fromCharCode(buf[offset], buf[offset + 1], buf[offset + 2], buf[offset + 3]);
}

function writeFourCc(buf: Uint8Array, offset: number, code: string): void {
  if (code.length !== 4 || offset < 0 || offset + 4 > buf.byteLength) {
    return;
  }
  buf[offset] = code.charCodeAt(0) & 0xFF;
  buf[offset + 1] = code.charCodeAt(1) & 0xFF;
  buf[offset + 2] = code.charCodeAt(2) & 0xFF;
  buf[offset + 3] = code.charCodeAt(3) & 0xFF;
}

function isContainerBoxType(boxType: string): boolean {
  return boxType === 'moov' || boxType === 'trak' || boxType === 'mdia' ||
    boxType === 'minf' || boxType === 'stbl';
}

function isVideoSampleEntryType(boxType: string): boolean {
  return boxType === 'dvh1' || boxType === 'dvhe' ||
    boxType === 'hvc1' || boxType === 'hev1' ||
    boxType === 'dva1' || boxType === 'dvav' ||
    boxType === 'avc1' || boxType === 'avc3';
}

function inspectStsdBox(
  bytes: Uint8Array,
  stsdDataStart: number,
  stsdEnd: number,
  allowPatchCompatBaseLayer: boolean,
  out: Mp4DvInitInspectResult
): void {
  // stsd FullBox: 4B version/flags + 4B entry_count
  if (stsdDataStart + 8 > stsdEnd) {
    return;
  }
  const entryCount: number = readUint32BE(bytes, stsdDataStart + 4);
  let pos: number = stsdDataStart + 8;
  const maxEntries: number = Math.min(entryCount, 16);
  for (let ei = 0; ei < maxEntries && pos + 8 <= stsdEnd; ei++) {
    let entrySize: number = readUint32BE(bytes, pos);
    const entryType: string = readFourCc(bytes, pos + 4);
    let headerLen: number = 8;
    if (entrySize === 1) {
      if (pos + 16 > stsdEnd) {
        break;
      }
      const hi: number = readUint32BE(bytes, pos + 8);
      const lo: number = readUint32BE(bytes, pos + 12);
      if (hi > 0) {
        break;
      }
      entrySize = lo;
      headerLen = 16;
    } else if (entrySize === 0) {
      entrySize = stsdEnd - pos;
    }
    if (entrySize < headerLen || pos + entrySize > stsdEnd) {
      break;
    }
    const entryEnd: number = pos + entrySize;
    if (isVideoSampleEntryType(entryType)) {
      out.foundVideoEntry = true;
      out.sampleEntryFourCc = entryType;
      // VisualSampleEntry 固定 78 字节头，后续均为子盒（hvcC / avcC / dvcC / dvvC / dvwC / colr / pasp 等）
      let childPos: number = pos + headerLen + 78;
      while (childPos + 8 <= entryEnd) {
        let childSize: number = readUint32BE(bytes, childPos);
        const childType: string = readFourCc(bytes, childPos + 4);
        let childHdr: number = 8;
        if (childSize === 1) {
          if (childPos + 16 > entryEnd) {
            break;
          }
          const chi: number = readUint32BE(bytes, childPos + 8);
          const clo: number = readUint32BE(bytes, childPos + 12);
          if (chi > 0) {
            break;
          }
          childSize = clo;
          childHdr = 16;
        } else if (childSize === 0) {
          childSize = entryEnd - childPos;
        }
        if (childSize < childHdr || childPos + childSize > entryEnd) {
          break;
        }
        const payloadStart: number = childPos + childHdr;
        const payloadLen: number = childSize - childHdr;
        if (childType === 'hvcC') {
          out.hasHvcC = true;
        } else if (childType === 'avcC') {
          out.hasAvcC = true;
        } else if ((childType === 'dvcC' || childType === 'dvvC' || childType === 'dvwC') && payloadLen >= 5) {
          const b2: number = bytes[payloadStart + 2];
          const b3: number = bytes[payloadStart + 3];
          const b4: number = bytes[payloadStart + 4];
          out.hasDvBox = true;
          out.dvBoxType = childType;
          out.dvProfile = (b2 >> 1) & 0x7F;
          out.dvLevel = ((b2 & 0x01) << 5) | ((b3 >> 3) & 0x1F);
          out.blCompatId = (b4 >> 4) & 0x0F;
        }
        childPos += childSize;
      }

      out.isProfile5 = out.hasDvBox && (out.dvProfile === 5 || out.blCompatId === 0);
      out.hasCompatBaseLayer = out.hasDvBox && out.dvProfile !== 5 &&
        (out.blCompatId === 1 || out.blCompatId === 2 || out.blCompatId === 4 || out.blCompatId === 6);

      // 仅对已通过 dvvC/dvcC 二进制验证存在标准兼容基础层（HLG/HDR10/SDR）的 dvh1/dvhe/dva1/dvav 原地改写 4 字节 FourCC，
      // 严禁把无兼容层的 Profile 5 (blCompatId=0) 冒充普通 HEVC 引发紫绿花屏！
      if (allowPatchCompatBaseLayer && out.hasCompatBaseLayer && headerLen === 8) {
        if (entryType === 'dvh1' && out.hasHvcC) {
          writeFourCc(bytes, pos + 4, 'hvc1');
          out.patched = true;
          out.patchedToFourCc = 'hvc1';
        } else if (entryType === 'dvhe' && out.hasHvcC) {
          writeFourCc(bytes, pos + 4, 'hev1');
          out.patched = true;
          out.patchedToFourCc = 'hev1';
        } else if ((entryType === 'dva1' || entryType === 'dvav') && out.hasAvcC) {
          writeFourCc(bytes, pos + 4, 'avc1');
          out.patched = true;
          out.patchedToFourCc = 'avc1';
        }
      }
      return;
    }
    pos = entryEnd;
  }
}

function walkMp4BoxesForStsd(
  bytes: Uint8Array,
  start: number,
  end: number,
  depth: number,
  allowPatchCompatBaseLayer: boolean,
  out: Mp4DvInitInspectResult
): void {
  if (depth > 8 || out.foundVideoEntry) {
    return;
  }
  let pos: number = start;
  while (pos + 8 <= end && !out.foundVideoEntry) {
    let boxSize: number = readUint32BE(bytes, pos);
    const boxType: string = readFourCc(bytes, pos + 4);
    let hdrLen: number = 8;
    if (boxSize === 1) {
      if (pos + 16 > end) {
        break;
      }
      const hi: number = readUint32BE(bytes, pos + 8);
      const lo: number = readUint32BE(bytes, pos + 12);
      if (hi > 0) {
        break;
      }
      boxSize = lo;
      hdrLen = 16;
    } else if (boxSize === 0) {
      boxSize = end - pos;
    }
    if (boxSize < hdrLen || pos + boxSize > end) {
      break;
    }
    const boxEnd: number = pos + boxSize;
    if (boxType === 'stsd') {
      inspectStsdBox(bytes, pos + hdrLen, boxEnd, allowPatchCompatBaseLayer, out);
    } else if (isContainerBoxType(boxType)) {
      walkMp4BoxesForStsd(bytes, pos + hdrLen, boxEnd, depth + 1, allowPatchCompatBaseLayer, out);
    }
    pos = boxEnd;
  }
}

/**
 * 解析 fMP4 初始化段（moov/trak/mdia/minf/stbl/stsd）中的杜比视界配置盒（dvcC/dvvC/dvwC），
 * 并在 allowPatchCompatBaseLayer=true 且二进制确认存在标准 HDR10/HLG/SDR 兼容基础层时，
 * 原地将 dvh1/dvhe/dva1/dvav 四字符无损规范化为 hvc1/hev1/avc1（零字节长度偏移，不破坏 sidx 索引）。
 */
export function inspectAndPatchMp4InitDolbyVision(
  initBytes: Uint8Array,
  allowPatchCompatBaseLayer: boolean
): Mp4DvInitInspectResult {
  const out: Mp4DvInitInspectResult = {
    foundVideoEntry: false,
    sampleEntryFourCc: '',
    hasDvBox: false,
    dvBoxType: '',
    dvProfile: -1,
    dvLevel: -1,
    blCompatId: -1,
    hasHvcC: false,
    hasAvcC: false,
    isProfile5: false,
    hasCompatBaseLayer: false,
    patched: false,
    patchedToFourCc: ''
  };
  if (initBytes.byteLength < 64) {
    return out;
  }
  walkMp4BoxesForStsd(initBytes, 0, initBytes.byteLength, 0, allowPatchCompatBaseLayer, out);
  return out;
}
