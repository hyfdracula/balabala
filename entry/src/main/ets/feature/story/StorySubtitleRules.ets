/**
 * Story 竖屏连刷 CC / AI 字幕纯逻辑规则与缓存模块（零鸿蒙 SDK 依赖，可直接在 Node 回归单测中验证）：
 * - 统一收口多端多比例（9:16 竖屏 / 16:9 横屏 / 1:1 方屏 / 铺满拉伸 / 纯净沉浸 / Pura X 外屏 / 折叠屏 / 平板）
 *   字幕安全定位计算，彻底规避底部作者标题进度区、右侧（或智感握姿左侧）互动栏与「全屏播放」胶囊遮挡；
 * - 统一收口 Story 顶栏字幕胶囊显示条件、窄屏防溢出预算与点击/长按仲裁；
 * - 提供有界 LRU 轨道与时间轴缓存，回滑上一条或重复开关 0ms 瞬时恢复。
 */

import { formatSubtitleTrackPlainLabel } from '../../common/SubtitleTrackRules';
import { SubtitleCue, SubtitleTrackMeta } from '../../common/Types';
import {
  normalizeSubtitleBtnMode,
  playerResolveSubtitleBtnAction,
  SubtitleBtnActionResult,
  SubtitleCtrlBtnMode
} from '../player/PlayerSubtitleRules';

export interface StorySubtitlePlacementInput {
  stageW: number;
  stageH: number;
  renderW: number;
  renderH: number;
  shiftUpVp: number;
  topInset: number;
  bottomInset: number;
  aspectMode: string;
  vrActive: boolean;
  pureImmersiveMode: boolean;
  compactViewport: boolean;
  ultraShortViewport: boolean;
  hasBottomNotice: boolean;
  actionRailBottomVp: number;
  actionRailHeightVp: number;
  actionRailWidthVp: number;
  actionRailLeftSide: boolean;
  subtitleBottomOffset: number;
  subtitleBottomOffsetFs: number;
  pureProgressBarReserveVp?: number;
}

export interface StorySubtitlePlacement {
  bottomPadVp: number;
  leftPadVp: number;
  rightPadVp: number;
  fontBoostVp: number;
  anchoredToVideoFrame: boolean;
}

function clampFinite(val: number, fallback: number, minVal: number, maxVal: number): number {
  const safe: number = Number.isFinite(val) ? val : fallback;
  return Math.max(minVal, Math.min(maxVal, safe));
}

/**
 * 计算 Story 单条视频上 CC / AI 字幕叠层的精确内边距与字号增量：
 * 1. 非纯净模式下：
 *    - 16:9 / 4:3 / 1:1 等居中黑边视频底边已高于底部信息栏时，字幕自然锚定在视频画面下沿内侧
 *      （位于下方「全屏播放」按钮与互动栏之上），并按用户距底百分比在画面内平滑上下调节；
 *    - 9:16 满高视频、铺满/拉伸或 VR 模式下，字幕抬升至底部作者/标题/进度条安全区之上，
 *      并按用户距底百分比继续向上微调，不侵入顶部安全区；
 *    - 若字幕纵向高度落在互动栏垂直区间内，手机端单侧避让互动栏（自动跟随智感握姿左右侧），
 *      平板/折叠大屏（>=600vp）采用左右对称避让保持居中观感。
 * 2. 纯净沉浸模式下：底栏与互动栏隐藏，字幕平滑回落至画面底部并恢复对称全宽。
 */
export function storyComputeSubtitlePlacement(input: StorySubtitlePlacementInput): StorySubtitlePlacement {
  const stageW: number = Number.isFinite(input.stageW) && input.stageW > 100 ? input.stageW : 390;
  const stageH: number = Number.isFinite(input.stageH) && input.stageH > 100 ? input.stageH : 844;
  const topInset: number = clampFinite(input.topInset, 0, 0, 120);
  const bottomInset: number = clampFinite(input.bottomInset, 0, 0, 100);
  const renderH: number = Number.isFinite(input.renderH) && input.renderH > 0 ? input.renderH : 0;
  const shiftUp: number = Number.isFinite(input.shiftUpVp) && input.shiftUpVp > 0 ? input.shiftUpVp : 0;
  const isWideLandscape: boolean = stageW >= 600 && stageW > stageH;
  const pct: number = isWideLandscape
    ? clampFinite(input.subtitleBottomOffsetFs, 9, 2, 45)
    : clampFinite(input.subtitleBottomOffset, 6, 2, 35);

  const fullHeightMode: boolean =
    input.aspectMode === 'fill' || input.aspectMode === 'stretch' || input.vrActive;
  const videoBottomGap: number = (!fullHeightMode && renderH > 0 && (stageH - renderH) > 2)
    ? Math.max(0, (stageH - renderH) * 0.5 + shiftUp)
    : 0;

  const topSafe: number = topInset + (input.vrActive ? 92 : 52);
  const maxBottom: number = Math.max(40, Math.floor(stageH - topSafe - 56));

  let bottomPadVp: number = 0;
  let anchoredToVideoFrame: boolean = false;

  if (input.pureImmersiveMode) {
    const hasLetterboxBottom: boolean = !fullHeightMode && renderH > 60 && videoBottomGap > 2;
    const pureBarFloor: number = (input.pureProgressBarReserveVp !== undefined &&
      Number.isFinite(input.pureProgressBarReserveVp) && input.pureProgressBarReserveVp > 0)
      ? Math.round(input.pureProgressBarReserveVp + 8)
      : 0;
    const baseFloor: number = Math.max(Math.round(bottomInset + 16), pureBarFloor);
    const immFloor: number = hasLetterboxBottom
      ? Math.max(baseFloor, Math.round(videoBottomGap + 6))
      : baseFloor;
    const refH: number = hasLetterboxBottom ? renderH : stageH;
    const base: number = hasLetterboxBottom ? videoBottomGap : 0;
    const rawBottom: number = Math.round(base + refH * pct / 100);
    bottomPadVp = Math.min(maxBottom, Math.max(immFloor, rawBottom));
    anchoredToVideoFrame = hasLetterboxBottom;
  } else {
    const padBottom: number = input.compactViewport ? Math.max(6, bottomInset + 4) : (bottomInset + 8);
    const colSpace: number = input.ultraShortViewport ? 4 : 6;
    const metaBand: number = input.ultraShortViewport ? 72 : (input.compactViewport ? 94 : 118);
    const noticeExtra: number = input.hasBottomNotice ? 24 : 0;
    const bottomChromeFloor: number = Math.round(padBottom + 32 + colSpace + metaBand + noticeExtra);

    const canAnchorInVideoFrame: boolean =
      !fullHeightMode && renderH > 60 && videoBottomGap >= (bottomChromeFloor - 8);

    if (canAnchorInVideoFrame) {
      const rawBottom: number = Math.round(videoBottomGap + renderH * pct / 100);
      bottomPadVp = Math.min(maxBottom, Math.max(bottomChromeFloor, rawBottom));
      anchoredToVideoFrame = true;
    } else {
      const defaultPct: number = isWideLandscape ? 9 : 6;
      const availSpan: number = Math.max(120, maxBottom - bottomChromeFloor);
      const extraLift: number = pct > defaultPct
        ? Math.round(availSpan * Math.min(1, (pct - defaultPct) / 30))
        : 0;
      const nudgeDown: number = pct < defaultPct
        ? Math.round((defaultPct - pct) * 2.0)
        : 0;
      const minSafeFloor: number = Math.max(Math.round(bottomInset + 96), bottomChromeFloor - 10);
      const videoFrameFloor: number = (!fullHeightMode && videoBottomGap > 2) ? Math.round(videoBottomGap + 8) : 0;
      const rawBottom: number = Math.max(
        videoFrameFloor,
        Math.max(minSafeFloor, bottomChromeFloor - nudgeDown) + extraLift
      );
      bottomPadVp = Math.min(maxBottom, rawBottom);
      anchoredToVideoFrame = false;
    }
  }

  const sideBase: number = isWideLandscape ? 24 : 12;
  let leftPadVp: number = sideBase;
  let rightPadVp: number = sideBase;

  if (!input.pureImmersiveMode && input.actionRailWidthVp !== 0 && input.actionRailHeightVp !== 0) {
    const railBottom: number = clampFinite(input.actionRailBottomVp, 90, 0, stageH);
    const railH: number = clampFinite(input.actionRailHeightVp, 264, 0, stageH);
    const railW: number = clampFinite(input.actionRailWidthVp, 58, 36, 120);
    const estSubHeight: number = 44;
    const overlapsRail: boolean =
      (bottomPadVp + estSubHeight) > railBottom &&
      bottomPadVp < (railBottom + railH + 6);
    if (overlapsRail) {
      const railSafe: number = Math.max(sideBase, Math.round(railW + 6));
      if (stageW >= 600) {
        leftPadVp = railSafe;
        rightPadVp = railSafe;
      } else if (input.actionRailLeftSide) {
        leftPadVp = railSafe;
        rightPadVp = sideBase;
      } else {
        leftPadVp = sideBase;
        rightPadVp = railSafe;
      }
    }
  }

  return {
    bottomPadVp: bottomPadVp,
    leftPadVp: leftPadVp,
    rightPadVp: rightPadVp,
    fontBoostVp: isWideLandscape ? 2 : 0,
    anchoredToVideoFrame: anchoredToVideoFrame
  };
}

/**
 * 估算 Story 顶栏在当前视口宽度与附加按钮组合下是否容纳得下独立字幕胶囊：
 * 极窄外屏（如 326vp）同时叠加 360° 与听音乐圆钮时自动让位给「更多」抽屉，杜绝挤出最右侧按钮。
 */
export function storyTopBarFitsSubtitlePill(
  stageW: number,
  hasVrBtn: boolean,
  hasAudioBtn: boolean,
  hasImmersiveBtn: boolean
): boolean {
  const w: number = Number.isFinite(stageW) && stageW > 0 ? stageW : 390;
  const usableW: number = Math.max(0, w - 28);
  const gap: number = 6;
  const subW: number = w < 350 ? 34 : 42;
  let itemCount: number = 5; // 返回(34) + 弹幕双区(64) + 清晰度(64) + 字幕(subW) + 更多(30)
  let estW: number = 34 + 64 + 64 + subW + 30;
  if (hasVrBtn) {
    itemCount += 1;
    estW += 46;
  }
  if (hasAudioBtn) {
    itemCount += 1;
    estW += 30;
  }
  if (hasImmersiveBtn) {
    itemCount += 1;
    estW += 30;
  }
  const totalNeed: number = estW + (itemCount - 1) * gap;
  return totalNeed <= usableW;
}

export function storyShouldShowTopSubtitlePill(
  mode: string,
  hasSubOrAsr: boolean,
  stageW: number,
  hasVrBtn: boolean,
  hasAudioBtn: boolean,
  hasImmersiveBtn: boolean
): boolean {
  const m: SubtitleCtrlBtnMode = normalizeSubtitleBtnMode(mode);
  if (m === 'off') {
    return false;
  }
  if (m === 'has_sub' && !hasSubOrAsr) {
    return false;
  }
  return storyTopBarFitsSubtitlePill(stageW, hasVrBtn, hasAudioBtn, hasImmersiveBtn);
}

export function storyTopSubtitlePillLabel(asrLoading: boolean, stageW: number): string {
  if (asrLoading) {
    return '转写中';
  }
  const w: number = Number.isFinite(stageW) && stageW > 0 ? stageW : 390;
  return w < 350 ? 'CC' : '字幕';
}

export function storyResolveSubtitleBtnAction(
  trigger: 'tap' | 'long_press',
  tapMode: string,
  asrLoading: boolean,
  subtitleOn: boolean,
  activeSubIdx: number,
  tracks: SubtitleTrackMeta[],
  subtitlePref: string,
  lastManualIdx: number,
  asrConfigured: boolean
): SubtitleBtnActionResult {
  return playerResolveSubtitleBtnAction(
    trigger,
    tapMode,
    false,
    false,
    asrLoading,
    subtitleOn,
    activeSubIdx,
    tracks,
    subtitlePref,
    lastManualIdx,
    asrConfigured
  );
}

export function storySubtitleStatusText(
  asrLoading: boolean,
  asrHint: string,
  subtitleOn: boolean,
  activeSubIdx: number,
  tracks: SubtitleTrackMeta[],
  storySubtitlePrefOn: boolean
): string {
  if (asrLoading) {
    return asrHint !== '' ? asrHint : '正在语音转写生成字幕...';
  }
  if (subtitleOn && activeSubIdx >= 0 && activeSubIdx < tracks.length) {
    return '已开启 · ' + formatSubtitleTrackPlainLabel(tracks[activeSubIdx]);
  }
  if (tracks.length > 0) {
    return '已关闭 · 发现 ' + String(tracks.length) + ' 条字幕轨';
  }
  if (storySubtitlePrefOn) {
    return '当前视频暂无官方字幕 · 可 AI 转写或调样式';
  }
  return '已关闭 · 可开启默认字幕、AI 转写或调样式';
}

export interface StorySubtitleMetaEntry {
  tracks: SubtitleTrackMeta[];
  is360: boolean;
}

/**
 * Story 有界 LRU 字幕元数据与时间轴缓存：
 * - 回滑已看视频或开关字幕 0ms 瞬时恢复，不重复请求网络；
 * - 离页调用 clear() 彻底释放内存。
 */
export class StorySubtitleCache {
  private readonly maxMetaEntries: number;
  private readonly maxCueEntries: number;
  private metaMap: Map<string, StorySubtitleMetaEntry> = new Map<string, StorySubtitleMetaEntry>();
  private cueMap: Map<string, SubtitleCue[]> = new Map<string, SubtitleCue[]>();

  constructor(maxMetaEntries: number = 24, maxCueEntries: number = 16) {
    this.maxMetaEntries = Math.max(4, Math.floor(maxMetaEntries));
    this.maxCueEntries = Math.max(4, Math.floor(maxCueEntries));
  }

  getMeta(key: string): StorySubtitleMetaEntry | null {
    const hit: StorySubtitleMetaEntry | undefined = this.metaMap.get(key);
    if (hit === undefined) {
      return null;
    }
    this.metaMap.delete(key);
    this.metaMap.set(key, hit);
    return hit;
  }

  setMeta(key: string, entry: StorySubtitleMetaEntry): void {
    if (key === '') {
      return;
    }
    if (this.metaMap.has(key)) {
      this.metaMap.delete(key);
    }
    this.metaMap.set(key, {
      tracks: entry.tracks.slice(),
      is360: entry.is360
    });
    while (this.metaMap.size > this.maxMetaEntries) {
      const oldestKey: string | undefined = this.metaMap.keys().next().value;
      if (oldestKey === undefined) {
        break;
      }
      this.metaMap.delete(oldestKey);
    }
  }

  getCues(url: string): SubtitleCue[] | null {
    const hit: SubtitleCue[] | undefined = this.cueMap.get(url);
    if (hit === undefined) {
      return null;
    }
    this.cueMap.delete(url);
    this.cueMap.set(url, hit);
    return hit;
  }

  setCues(url: string, cues: SubtitleCue[]): void {
    if (url === '' || cues.length === 0) {
      return;
    }
    if (this.cueMap.has(url)) {
      this.cueMap.delete(url);
    }
    this.cueMap.set(url, cues.slice());
    while (this.cueMap.size > this.maxCueEntries) {
      const oldestUrl: string | undefined = this.cueMap.keys().next().value;
      if (oldestUrl === undefined) {
        break;
      }
      this.cueMap.delete(oldestUrl);
    }
  }

  metaSize(): number {
    return this.metaMap.size;
  }

  cueSize(): number {
    return this.cueMap.size;
  }

  clear(): void {
    this.metaMap.clear();
    this.cueMap.clear();
  }
}
