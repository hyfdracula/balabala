/**
 * Story 竖屏连刷空降助手（广告跳伞 / SponsorBlock）纯逻辑规则与缓存模块（零鸿蒙 SDK 依赖，可直接在 Node 回归单测中验证）：
 * - 统一收口 Story 播放期 9 大分类四态（auto / manual / bar / off）命中仲裁（含前台手动跳过胶囊与后台自动跳过）；
 * - 统一收口 Story 进度条拖拽与横滑手势落入自动跳过片段时的直接跳转计算；
 * - 统一收口多端多形态（直板手机 / 智感握姿左右侧 / 折叠外屏 / Pura X 超短外屏 / 平板展开 / 横屏视频「全屏播放」避让 / 纯净沉浸）
 *   跳过胶囊安全定位，杜绝遮挡互动栏、底栏作者标题、全屏按钮与顶部控件；
 * - 提供有界 LRU 片段缓存（返回深拷贝并复位 skipped 态），回滑已看视频 0ms 恢复且绝不污染缓存样本。
 */

import { SponsorSegment } from '../../common/Types';
import { resolveSponsorBarAction } from '../player/PlayerSponsorBarRules';

export type StorySponsorHitKind = 'none' | 'auto_skip' | 'manual_prompt';

export interface StorySponsorPlaybackHit {
  kind: StorySponsorHitKind;
  segment: SponsorSegment | null;
  targetMs: number;
  toastText: string;
}

export interface StorySponsorSeekJumpResult {
  jumped: boolean;
  segment: SponsorSegment | null;
  targetMs: number;
  toastText: string;
}

export interface StorySponsorPillPlacementInput {
  stageW: number;
  stageH: number;
  topInset: number;
  bottomInset: number;
  pureImmersiveMode: boolean;
  compactViewport: boolean;
  ultraShortViewport: boolean;
  hasBottomNotice: boolean;
  vrActive: boolean;
  actionRailWidthVp: number;
  actionRailLeftSide: boolean;
  landscapeFsBtnTopY: number;
  pureProgressBarReserveVp?: number;
}

export interface StorySponsorPillPlacement {
  bottomVp: number;
  leftPadVp: number;
  rightPadVp: number;
  alignRight: boolean;
  maxWidthVp: number;
}

export const STORY_SPONSOR_PILL_EST_HEIGHT_VP: number = 36;
const LANDSCAPE_FS_PILL_HEIGHT_VP: number = 34;

function clampFinite(val: number, fallback: number, minVal: number, maxVal: number): number {
  const safe: number = Number.isFinite(val) ? val : fallback;
  return Math.max(minVal, Math.min(maxVal, safe));
}

/** 构造与 PlayerPureHelpers.playerBuildSponsorConfigSig 语义一致的配置签名（零 PrefsStore 依赖） */
export function storyBuildSponsorConfigSig(
  sponsorBlockOn: boolean,
  sponsorBlockServer: string,
  sponsorActions: Record<string, string> | undefined
): string {
  if (!sponsorBlockOn) {
    return 'off';
  }
  const srv: string = sponsorBlockServer.trim();
  const keys: string[] = sponsorActions !== undefined ? Object.keys(sponsorActions).sort() : [];
  let actSig: string = '';
  for (let i = 0; i < keys.length; i++) {
    const k: string = keys[i];
    if (i > 0) {
      actSig += ',';
    }
    actSig += k + '=' + String(sponsorActions !== undefined ? sponsorActions[k] : '');
  }
  return srv + '|' + actSig;
}

/** 与 SponsorBlockApi.isSponsorSegmentHit 语义一致的纯逻辑命中判断（兼容 1 秒短片段，避免贴近尾端重复触发） */
export function storyIsSponsorSegmentHit(sec: number, seg: SponsorSegment): boolean {
  if (!Number.isFinite(sec) || !Number.isFinite(seg.startSec) || !Number.isFinite(seg.endSec)) {
    return false;
  }
  if (seg.endSec <= seg.startSec) {
    return false;
  }
  const upperBound: number = Math.max(seg.startSec + 0.25, seg.endSec - 0.35);
  return sec >= seg.startSec && sec < upperBound && seg.endSec > sec + 0.15;
}

/** 安全钳位跳转毫秒数至 [0, durationMs]（当 durationMs 未知时仅防负值） */
export function storyClampSponsorSeekMs(targetMs: number, durationMs: number): number {
  const safeTarget: number = Number.isFinite(targetMs) ? Math.max(0, Math.round(targetMs)) : 0;
  if (Number.isFinite(durationMs) && durationMs > 0) {
    return Math.min(Math.round(durationMs), safeTarget);
  }
  return safeTarget;
}

/** 深拷贝片段列表并重置 skipped 态，确保缓存复用或循环重播不残留旧跳过标记 */
export function storyCloneSponsorSegmentsFresh(segments: SponsorSegment[]): SponsorSegment[] {
  const out: SponsorSegment[] = [];
  for (let i = 0; i < segments.length; i++) {
    const s: SponsorSegment = segments[i];
    out.push({
      uuid: s.uuid,
      startSec: s.startSec,
      endSec: s.endSec,
      category: s.category,
      label: s.label,
      color: s.color,
      skipped: false
    });
  }
  return out;
}

/**
 * 仲裁当前播放进度命中的空降片段：
 * - 跳过已标记 skipped 的片段，防止重叠片段被已跳过的外层片段遮蔽；
 * - 'auto' 片段在前景与后台续播（backgroundOnly=true）均触发自动跳过；
 * - 'manual' 片段仅在前景返回 manual_prompt 供悬浮一键跳过胶囊展示；
 * - 'bar' / 'off' 片段仅做进度条展示或忽略，不中断播放。
 */
export function storyEvaluateSponsorPlaybackHit(
  segments: SponsorSegment[],
  ms: number,
  durationMs: number,
  sponsorBlockOn: boolean,
  actions: Record<string, string> | undefined,
  backgroundOnly: boolean = false
): StorySponsorPlaybackHit {
  if (!sponsorBlockOn || !Number.isFinite(ms) || ms < 0 || segments.length === 0) {
    return { kind: 'none', segment: null, targetMs: 0, toastText: '' };
  }
  const sec: number = ms / 1000;
  let manualCandidate: SponsorSegment | null = null;
  for (let i = 0; i < segments.length; i++) {
    const s: SponsorSegment = segments[i];
    if (s.skipped) {
      continue;
    }
    const act: string = resolveSponsorBarAction(actions, s.category);
    if (act === 'off' || act === 'bar') {
      continue;
    }
    if (!storyIsSponsorSegmentHit(sec, s)) {
      continue;
    }
    if (act === 'auto') {
      return {
        kind: 'auto_skip',
        segment: s,
        targetMs: storyClampSponsorSeekMs(s.endSec * 1000, durationMs),
        toastText: '空降助手已跳过：' + s.label
      };
    }
    if (!backgroundOnly && act === 'manual' && manualCandidate === null) {
      manualCandidate = s;
    }
  }
  if (manualCandidate !== null) {
    return {
      kind: 'manual_prompt',
      segment: manualCandidate,
      targetMs: storyClampSponsorSeekMs(manualCandidate.endSec * 1000, durationMs),
      toastText: ''
    };
  }
  return { kind: 'none', segment: null, targetMs: 0, toastText: '' };
}

/**
 * 解析用户在 Story 进度条拖动或横滑松手落点是否命中「自动跳过」空降片段：
 * - 仅在 sponsorBlockOn && sponsorSeekAutoSkip 开启且命中 act === 'auto' 时直接跳至片段结尾；
 * - 兼容此前已跳过一次但用户再次主动拖入的场景（与 PlayerPage.seekAndSync 行为保持一致）。
 */
export function storyResolveUserSeekSponsorJump(
  segments: SponsorSegment[],
  rawTargetMs: number,
  durationMs: number,
  sponsorBlockOn: boolean,
  sponsorSeekAutoSkip: boolean,
  actions: Record<string, string> | undefined
): StorySponsorSeekJumpResult {
  const clampedRaw: number = storyClampSponsorSeekMs(rawTargetMs, durationMs);
  if (!sponsorBlockOn || !sponsorSeekAutoSkip || segments.length === 0) {
    return { jumped: false, segment: null, targetMs: clampedRaw, toastText: '' };
  }
  const targetSec: number = clampedRaw / 1000;
  for (let i = 0; i < segments.length; i++) {
    const s: SponsorSegment = segments[i];
    const act: string = resolveSponsorBarAction(actions, s.category);
    if (act === 'auto' && storyIsSponsorSegmentHit(targetSec, s)) {
      return {
        jumped: true,
        segment: s,
        targetMs: storyClampSponsorSeekMs(s.endSec * 1000, durationMs),
        toastText: '拖入空降片段，已自动跳过：' + s.label
      };
    }
  }
  return { jumped: false, segment: null, targetMs: clampedRaw, toastText: '' };
}

/**
 * 计算 Story 模式空降悬浮胶囊（一键跳过胶囊 / 打点进行中胶囊）的安全落位：
 * - 水平方向默认置于互动栏对侧（常规右侧互动栏 -> 胶囊居左；智感握姿左侧互动栏 -> 胶囊居右），并严格预留互动栏宽度；
 * - 纵向锚定在底部作者/标题/进度条安全区上方 8vp；纯净沉浸模式下底栏隐藏，平滑回落至底部安全区上方；
 * - 若当前为横屏视频且居中展示了「全屏播放」胶囊，窄屏自动检测纵向重叠并优先避让，杜绝与全屏按钮相撞；
 * - 始终受顶部状态栏 + 顶栏安全高度上限夹紧，适配 Pura X 外屏、折叠内外屏与平板。
 */
export function storyComputeSponsorPillPlacement(
  input: StorySponsorPillPlacementInput
): StorySponsorPillPlacement {
  const stageW: number = Number.isFinite(input.stageW) && input.stageW > 100 ? input.stageW : 390;
  const stageH: number = Number.isFinite(input.stageH) && input.stageH > 100 ? input.stageH : 844;
  const topInset: number = clampFinite(input.topInset, 0, 0, 120);
  const bottomInset: number = clampFinite(input.bottomInset, 0, 0, 100);
  const railW: number = clampFinite(input.actionRailWidthVp, 58, 36, 120);
  const edgePad: number = input.ultraShortViewport ? 12 : 14;
  const alignRight: boolean = input.actionRailLeftSide;
  const railReserve: number = input.pureImmersiveMode || input.actionRailWidthVp === 0 ? edgePad : Math.max(edgePad, Math.round(railW + 12));
  const leftPadVp: number = alignRight ? railReserve : edgePad;
  const rightPadVp: number = alignRight ? edgePad : railReserve;
  const maxWidthVp: number = Math.max(120, Math.floor(stageW - leftPadVp - rightPadVp));

  const topSafe: number = topInset + (input.vrActive ? 96 : 56);
  const maxBottom: number = Math.max(20, Math.floor(stageH - topSafe - STORY_SPONSOR_PILL_EST_HEIGHT_VP - 8));

  if (input.pureImmersiveMode) {
    const pureBarFloor: number = (input.pureProgressBarReserveVp !== undefined &&
      Number.isFinite(input.pureProgressBarReserveVp) && input.pureProgressBarReserveVp > 0)
      ? Math.round(input.pureProgressBarReserveVp + 8)
      : 0;
    const immBottom: number = Math.round(Math.max(20, bottomInset + 24, pureBarFloor));
    return {
      bottomVp: Math.min(maxBottom, immBottom),
      leftPadVp: leftPadVp,
      rightPadVp: rightPadVp,
      alignRight: alignRight,
      maxWidthVp: maxWidthVp
    };
  }

  const padBottom: number = input.compactViewport ? Math.max(6, bottomInset + 4) : (bottomInset + 8);
  const colSpace: number = input.ultraShortViewport ? 4 : 6;
  const metaBand: number = input.ultraShortViewport ? 72 : (input.compactViewport ? 94 : 118);
  const noticeExtra: number = input.hasBottomNotice ? 24 : 0;
  const bottomChromeFloor: number = Math.round(padBottom + 32 + colSpace + metaBand + noticeExtra);
  let bottomVp: number = bottomChromeFloor + 8;

  // 若横屏视频展示了居中「全屏播放」胶囊，窄屏检测纵向冲突并优先向上/向下错开
  if (Number.isFinite(input.landscapeFsBtnTopY) && input.landscapeFsBtnTopY >= 0 && stageW < 520) {
    const fsBottomFromStageBottom: number = Math.round(stageH - (input.landscapeFsBtnTopY + LANDSCAPE_FS_PILL_HEIGHT_VP));
    const fsTopFromStageBottom: number = Math.round(stageH - input.landscapeFsBtnTopY);
    const pillTop: number = bottomVp + STORY_SPONSOR_PILL_EST_HEIGHT_VP;
    const overlapsFs: boolean = pillTop > (fsBottomFromStageBottom - 6) && bottomVp < (fsTopFromStageBottom + 6);
    if (overlapsFs) {
      const belowCandidate: number = fsBottomFromStageBottom - STORY_SPONSOR_PILL_EST_HEIGHT_VP - 8;
      const aboveCandidate: number = fsTopFromStageBottom + 10;
      if (belowCandidate >= bottomChromeFloor) {
        bottomVp = belowCandidate;
      } else if (aboveCandidate <= maxBottom) {
        bottomVp = aboveCandidate;
      }
    }
  }

  return {
    bottomVp: Math.min(maxBottom, Math.max(20, bottomVp)),
    leftPadVp: leftPadVp,
    rightPadVp: rightPadVp,
    alignRight: alignRight,
    maxWidthVp: maxWidthVp
  };
}

/** 格式化 Story「更多操作」抽屉内空降助手副标题文案 */
export function storyFormatSponsorMoreSummary(
  sponsorBlockOn: boolean,
  segmentsCount: number,
  draftStartSec: number
): string {
  if (draftStartSec >= 0) {
    const secInt: number = Math.floor(draftStartSec);
    const mm: string = String(Math.floor(secInt / 60)).padStart(2, '0');
    const ss: string = String(secInt % 60).padStart(2, '0');
    return '已标记起点 ' + mm + ':' + ss + ' · 点击继续标记终点并提交';
  }
  if (!sponsorBlockOn) {
    return '已关闭 · 点击打开空降助手面板或前往设置开启';
  }
  if (segmentsCount > 0) {
    return '当前视频发现 ' + String(segmentsCount) + ' 段空降片段 · 支持跳转、投票与提交';
  }
  return '已开启自动/手动广告跳过 · 支持自主标记片段与策略设置';
}

/** 格式化 Story「更多操作」抽屉内空降助手右侧状态胶囊文案 */
export function storyFormatSponsorMoreBadge(
  sponsorBlockOn: boolean,
  segmentsCount: number,
  draftStartSec: number
): string {
  if (draftStartSec >= 0) {
    return '标记中';
  }
  if (!sponsorBlockOn) {
    return '已关闭';
  }
  if (segmentsCount > 0) {
    return String(segmentsCount) + ' 段片段';
  }
  return '管理/提交';
}

/**
 * Story 有界 LRU 空降片段缓存：
 * - 回滑已看视频 0ms 瞬时恢复片段列表，不重复请求第三方空降节点；
 * - get() 始终返回 skipped=false 的全新克隆，杜绝某次跳过污染缓存样本。
 */
export class StorySponsorCache {
  private readonly maxEntries: number;
  private map: Map<string, SponsorSegment[]> = new Map<string, SponsorSegment[]>();

  constructor(maxEntries: number = 32) {
    this.maxEntries = Math.max(4, Math.floor(maxEntries));
  }

  get(key: string): SponsorSegment[] | null {
    const hit: SponsorSegment[] | undefined = this.map.get(key);
    if (hit === undefined) {
      return null;
    }
    this.map.delete(key);
    this.map.set(key, hit);
    return storyCloneSponsorSegmentsFresh(hit);
  }

  set(key: string, segments: SponsorSegment[]): void {
    if (key === '') {
      return;
    }
    if (this.map.has(key)) {
      this.map.delete(key);
    }
    this.map.set(key, storyCloneSponsorSegmentsFresh(segments));
    while (this.map.size > this.maxEntries) {
      const oldestKey: string | undefined = this.map.keys().next().value;
      if (oldestKey === undefined) {
        break;
      }
      this.map.delete(oldestKey);
    }
  }

  deleteByPrefix(prefix: string): void {
    if (prefix === '') {
      return;
    }
    const toRemove: string[] = [];
    this.map.forEach((_v: SponsorSegment[], k: string) => {
      if (k.startsWith(prefix)) {
        toRemove.push(k);
      }
    });
    for (let i = 0; i < toRemove.length; i++) {
      this.map.delete(toRemove[i]);
    }
  }

  size(): number {
    return this.map.size;
  }

  clear(): void {
    this.map.clear();
  }
}
