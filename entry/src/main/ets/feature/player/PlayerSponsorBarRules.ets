import { SponsorSegment } from '../../common/Types';

/** 与 SponsorBlockApi.SPONSOR_CATEGORIES 一一对应的 9 大分类默认策略（避免引入 SponsorBlockApi -> BiliHttp -> PrefsStore 循环依赖） */
const SPONSOR_DEFAULT_ACTIONS_MAP: Record<string, string> = {
  'sponsor': 'auto',
  'selfpromo': 'manual',
  'interaction': 'manual',
  'intro': 'manual',
  'outro': 'manual',
  'preview': 'bar',
  'music_offtopic': 'auto',
  'filler': 'auto',
  'tangents': 'off'
};

/** 零循环依赖版本的空降类别策略解析（与 SponsorBlockApi.resolveSponsorAction 语义完全一致，含 filler/tangents 兼容） */
export function resolveSponsorBarAction(actions: Record<string, string> | undefined, category: string): string {
  if (actions !== undefined) {
    const direct: string | undefined = actions[category];
    if (direct !== undefined && direct !== 'off') {
      return direct;
    }
    if (category === 'filler') {
      const tangentAct: string | undefined = actions['tangents'];
      if (tangentAct !== undefined && tangentAct !== 'off') {
        return tangentAct;
      }
    }
    if (direct !== undefined) {
      return direct;
    }
  }
  const fallback: string | undefined = SPONSOR_DEFAULT_ACTIONS_MAP[category];
  return fallback !== undefined ? fallback : 'manual';
}

/** 归一化后的进度条空降彩色区段（零 SDK 依赖，供主进度条 Canvas、底部细进度线与小窗共用） */
export interface SponsorBarRenderSegment {
  uuid: string;
  category: string;
  label: string;
  color: string;
  startRatio: number;
  endRatio: number;
  action: string;
}

/** 进度条 Canvas 实际绘制的水平像素区段（已完成最小宽度保底与滑块避让切分） */
export interface SponsorBarPixelSpan {
  x: number;
  w: number;
  color: string;
  category: string;
  roundLeft: boolean;
  roundRight: boolean;
}

/** 极细进度线百分比定位描述 */
export interface SponsorBarPctRange {
  startPct: string;
  widthPct: string;
}

/**
 * 判断某一空降策略在当前设置下是否应在进度条上渲染彩色区段：
 * - 'off'：不启用，始终不展示；
 * - 'bar'：用户显式选择「进度条展示」，始终在进度条标注；
 * - 'auto' / 'manual'：跟随总开关 showSkipSegmentsOnBar（默认 true），让自动/手动跳过片段也默认在进度条一眼可见。
 */
export function shouldShowSponsorSegmentOnBar(action: string, showSkipSegmentsOnBar: boolean): boolean {
  if (action === 'bar') {
    return true;
  }
  if (action === 'auto' || action === 'manual') {
    return showSkipSegmentsOnBar;
  }
  return false;
}

function sponsorCategoryPriority(category: string): number {
  if (category === 'sponsor') {
    return 3;
  }
  if (category === 'selfpromo') {
    return 2;
  }
  if (category === 'interaction') {
    return 1;
  }
  return 0;
}

/**
 * 过滤并归一化当前视频应显示在进度条上的空降彩色区段：
 * - 严格尊重 sponsorBlockOn、9 类独立策略与 showSkipSegmentsOnBar 开关；
 * - 对超出总时长或起止倒置的脏数据做安全钳位与过滤；
 * - 按“长段在下、短段在上；长度相近时赞助/自我推广置顶”排序，防止关键恰饭段被其他长片段淹没。
 */
export function buildSponsorBarSegments(
  segments: SponsorSegment[],
  durationMs: number,
  actions: Record<string, string> | undefined,
  showSkipSegmentsOnBar: boolean,
  sponsorBlockOn: boolean
): SponsorBarRenderSegment[] {
  if (!sponsorBlockOn || !Number.isFinite(durationMs) || durationMs <= 0 || segments.length === 0) {
    return [];
  }
  const durSec: number = durationMs / 1000;
  const out: SponsorBarRenderSegment[] = [];
  for (let i = 0; i < segments.length; i++) {
    const seg: SponsorSegment = segments[i];
    const act: string = resolveSponsorBarAction(actions, seg.category);
    if (!shouldShowSponsorSegmentOnBar(act, showSkipSegmentsOnBar)) {
      continue;
    }
    if (!Number.isFinite(seg.startSec) || !Number.isFinite(seg.endSec) || seg.endSec <= seg.startSec) {
      continue;
    }
    const clampedStart: number = Math.max(0, Math.min(durSec, seg.startSec));
    const clampedEnd: number = Math.max(0, Math.min(durSec, seg.endSec));
    if (clampedEnd <= clampedStart) {
      continue;
    }
    const cleanColor: string = seg.color.trim() !== '' ? seg.color.trim() : '#8B5CF6';
    out.push({
      uuid: seg.uuid,
      category: seg.category,
      label: seg.label,
      color: cleanColor,
      startRatio: clampedStart / durSec,
      endRatio: clampedEnd / durSec,
      action: act
    });
  }
  out.sort((a: SponsorBarRenderSegment, b: SponsorBarRenderSegment) => {
    const lenA: number = a.endRatio - a.startRatio;
    const lenB: number = b.endRatio - b.startRatio;
    if (Math.abs(lenA - lenB) >= 0.02) {
      return lenB - lenA;
    }
    const priA: number = sponsorCategoryPriority(a.category);
    const priB: number = sponsorCategoryPriority(b.category);
    if (priA !== priB) {
      return priA - priB;
    }
    return a.startRatio - b.startRatio;
  });
  return out;
}

/**
 * 计算 Canvas 进度条上各空降彩色区段的最终像素跨度：
 * - 为长视频中的极短片段提供最小视觉宽度保底（居中扩宽并严守 [0, trackWidthVp] 边界）；
 * - 在 Slider 白色滑块圆点半径内自动将相交色段切分为左右两段，防止色带压在滑块上方穿模。
 */
export function buildSponsorCanvasSpans(
  segments: SponsorBarRenderSegment[],
  trackWidthVp: number,
  thumbCenterX: number,
  thumbAvoidRadiusVp: number,
  minWidthVp: number = 4.0
): SponsorBarPixelSpan[] {
  if (!Number.isFinite(trackWidthVp) || trackWidthVp <= 4 || segments.length === 0) {
    return [];
  }
  const safeMinW: number = Math.max(1.0, Math.min(trackWidthVp, Number.isFinite(minWidthVp) ? minWidthVp : 4.0));
  const hasAvoid: boolean = Number.isFinite(thumbCenterX) && Number.isFinite(thumbAvoidRadiusVp) && thumbAvoidRadiusVp > 0;
  const cutLeft: number = hasAvoid ? (thumbCenterX - thumbAvoidRadiusVp) : -9999;
  const cutRight: number = hasAvoid ? (thumbCenterX + thumbAvoidRadiusVp) : -9999;

  const spans: SponsorBarPixelSpan[] = [];
  for (let i = 0; i < segments.length; i++) {
    const seg: SponsorBarRenderSegment = segments[i];
    const rawStart: number = Math.max(0, Math.min(trackWidthVp, seg.startRatio * trackWidthVp));
    const rawEnd: number = Math.max(rawStart, Math.min(trackWidthVp, seg.endRatio * trackWidthVp));
    const rawW: number = rawEnd - rawStart;
    let left: number = rawStart;
    let right: number = rawEnd;
    if (rawW < safeMinW) {
      const mid: number = (rawStart + rawEnd) * 0.5;
      left = Math.max(0, Math.min(trackWidthVp - safeMinW, mid - safeMinW * 0.5));
      right = Math.min(trackWidthVp, left + safeMinW);
    }
    if (right - left < 0.6) {
      continue;
    }
    if (!hasAvoid || right <= cutLeft || left >= cutRight) {
      spans.push({
        x: left,
        w: right - left,
        color: seg.color,
        category: seg.category,
        roundLeft: true,
        roundRight: true
      });
      continue;
    }
    if (cutLeft - left >= 0.8) {
      spans.push({
        x: left,
        w: cutLeft - left,
        color: seg.color,
        category: seg.category,
        roundLeft: true,
        roundRight: false
      });
    }
    if (right - cutRight >= 0.8) {
      spans.push({
        x: cutRight,
        w: right - cutRight,
        color: seg.color,
        category: seg.category,
        roundLeft: false,
        roundRight: true
      });
    }
  }
  return spans;
}

/** 计算底部极细进度线 / 小窗极细进度条的百分比位置（含短片段保底与 100% 边界防溢出） */
export function sponsorBarPercentRange(seg: SponsorBarRenderSegment, minPct: number = 0.8): SponsorBarPctRange {
  const safeMin: number = Math.max(0.4, Math.min(6.0, Number.isFinite(minPct) ? minPct : 0.8));
  const rawStart: number = Math.max(0, Math.min(100, seg.startRatio * 100));
  const rawEnd: number = Math.max(rawStart, Math.min(100, seg.endRatio * 100));
  const rawW: number = rawEnd - rawStart;
  let left: number = rawStart;
  let width: number = rawW;
  if (rawW < safeMin) {
    const mid: number = (rawStart + rawEnd) * 0.5;
    left = Math.max(0, Math.min(100 - safeMin, mid - safeMin * 0.5));
    width = Math.min(100 - left, safeMin);
  }
  return {
    startPct: left.toFixed(2) + '%',
    widthPct: width.toFixed(2) + '%'
  };
}

/** 查找拖动预览时间点命中的可见空降片段（重叠时优先返回更短或赞助/推广高优片段） */
export function findSponsorSegmentAtMs(
  segments: SponsorSegment[],
  ms: number,
  actions: Record<string, string> | undefined,
  showSkipSegmentsOnBar: boolean,
  sponsorBlockOn: boolean
): SponsorSegment | null {
  if (!sponsorBlockOn || !Number.isFinite(ms) || ms < 0 || segments.length === 0) {
    return null;
  }
  const sec: number = ms / 1000;
  let best: SponsorSegment | null = null;
  let bestPri: number = -1;
  let bestLen: number = Number.MAX_VALUE;
  for (let i = 0; i < segments.length; i++) {
    const seg: SponsorSegment = segments[i];
    const act: string = resolveSponsorBarAction(actions, seg.category);
    if (!shouldShowSponsorSegmentOnBar(act, showSkipSegmentsOnBar)) {
      continue;
    }
    if (!Number.isFinite(seg.startSec) || !Number.isFinite(seg.endSec) || seg.endSec <= seg.startSec) {
      continue;
    }
    if (sec >= seg.startSec && sec <= seg.endSec) {
      const pri: number = sponsorCategoryPriority(seg.category);
      const len: number = seg.endSec - seg.startSec;
      if (best === null || pri > bestPri || (pri === bestPri && len < bestLen)) {
        best = seg;
        bestPri = pri;
        bestLen = len;
      }
    }
  }
  return best;
}

/** 格式化拖动进度条 HUD 中的空降片段标签文案（如「赞助/恰饭 · 自动跳过」） */
export function formatDragSponsorBadgeText(
  seg: SponsorSegment | null,
  actions: Record<string, string> | undefined
): string {
  if (seg === null) {
    return '';
  }
  const act: string = resolveSponsorBarAction(actions, seg.category);
  let suffix: string = '';
  if (act === 'auto') {
    suffix = ' · 自动跳过';
  } else if (act === 'manual') {
    suffix = ' · 手动跳过';
  } else if (act === 'bar') {
    suffix = ' · 进度标注';
  }
  return seg.label + suffix;
}

/** 生成用于 Canvas 增量脏检测的轻量签名 */
export function sponsorBarSegmentsSignature(segments: SponsorBarRenderSegment[]): string {
  if (segments.length === 0) {
    return '';
  }
  let sig: string = '';
  for (let i = 0; i < segments.length; i++) {
    const s: SponsorBarRenderSegment = segments[i];
    if (i > 0) {
      sig += '|';
    }
    sig += s.uuid + ':' + s.startRatio.toFixed(4) + ':' + s.endRatio.toFixed(4) + ':' + s.color;
  }
  return sig;
}
