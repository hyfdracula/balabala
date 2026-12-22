/**
 * Story 竖屏连刷「同时在看人数」纯逻辑规则与 LRU+TTL 缓存模块（零鸿蒙 SDK 依赖，可直接在 Node 回归单测中验证）：
 * - 统一规范化与格式化在看人数文案，拦截空串/横杠/零值等占位符；
 * - 依据视口宽度与顶栏实际挂载按钮动态计算「顶栏行内 / 顶栏第二行左」落位，
 *   兼容直板手机、折叠屏外屏（326vp）、折叠屏展开态、平板宽屏、360 全景与纯净沉浸/锁屏态；
 * - 统一计算顶栏原生玻璃宿主高度、弹幕安全顶距与倍速 HUD 顶距，彻底避免任何重叠裁切；
 * - 提供有界 LRU + TTL 内存缓存，回滑上一条 0ms 瞬时恢复且超时自动拉新。
 */

import { normalizeOnlineWatchingText } from '../../core/api/BiliApiJson';

export { normalizeOnlineWatchingText };

export type StoryOnlineWatchingPlacement = 'none' | 'top_inline' | 'top_second_left';

export interface StoryOnlineWatchingPlacementInput {
  showOnlineWatching: boolean;
  onlineText: string;
  pureImmersiveMode: boolean;
  screenLocked: boolean;
  stageW: number;
  hasVrBtn: boolean;
  hasSubtitlePill: boolean;
  hasAudioBtn: boolean;
  hasImmersiveBtn: boolean;
  longPressBoosting?: boolean;
}

export const STORY_ONLINE_CACHE_MAX_ENTRIES: number = 32;
export const STORY_ONLINE_CACHE_TTL_MS: number = 30000;

/** 构造在看人数缓存键（bvid 非空且 cid > 0 时有效，否则返回空串）。 */
export function storyBuildOnlineCacheKey(bvid: string, cid: number): string {
  const cleanBv: string = bvid.trim();
  if (cleanBv === '' || !Number.isFinite(cid) || cid <= 0) {
    return '';
  }
  return cleanBv + '_' + String(Math.floor(cid));
}

/** 将规范化后的在线人数字串格式化为胶囊展示文案（如 `"23人在看"`、`"1000+人在看"`）。 */
export function formatOnlineWatchingPillText(raw: string): string {
  const clean: string = normalizeOnlineWatchingText(raw);
  if (clean === '') {
    return '';
  }
  if (clean.endsWith('人在看') || clean.endsWith('人正在看')) {
    return clean;
  }
  return clean + '人在看';
}

/** 估算在看人数胶囊逻辑宽度（vp），用于顶栏单行不挤压裁切预算。 */
export function estimateStoryOnlinePillWidth(onlineText: string): number {
  const label: string = formatOnlineWatchingPillText(onlineText);
  if (label === '') {
    return 0;
  }
  // 水平内边距(16) + 绿点与间距(10) + 中文与数字混合宽度估算
  let textW: number = 0;
  for (let i = 0; i < label.length; i++) {
    const code: number = label.charCodeAt(i);
    textW += code > 127 ? 11.5 : 7.0;
  }
  return Math.max(76, Math.min(126, Math.ceil(26 + textW)));
}

/**
 * 判断 Story 顶栏第一行在当前视口宽度与按钮组合下是否容纳得下行内「在看人数」胶囊：
 * - 折叠屏展开态 / 平板宽屏 / 按钮较少的直板屏自动收入首行返回键右侧，零额外纵向占位；
 * - 常规手机或外屏（如 326vp~395vp 且叠加字幕/全景/听音乐按钮）自动回落至第二行左对齐，杜绝挤压清晰度与更多键。
 */
export function storyTopBarFitsOnlinePillInline(
  stageW: number,
  hasVrBtn: boolean,
  hasSubtitlePill: boolean,
  hasAudioBtn: boolean,
  hasImmersiveBtn: boolean,
  onlineText: string
): boolean {
  const pillW: number = estimateStoryOnlinePillWidth(onlineText);
  if (pillW <= 0) {
    return false;
  }
  const w: number = Number.isFinite(stageW) && stageW > 0 ? stageW : 390;
  const usableW: number = Math.max(0, w - 28);
  const gap: number = 6;
  const subW: number = w < 350 ? 34 : 42;
  // 返回(34) + 在看胶囊(pillW) + 弹幕双区(64) + 清晰度(68, 覆盖 1080P60/杜比) + 更多(30)
  let itemCount: number = 5;
  let estW: number = 34 + pillW + 64 + 68 + 30;
  if (hasVrBtn) {
    itemCount += 1;
    estW += 46;
  }
  if (hasSubtitlePill) {
    itemCount += 1;
    estW += subW;
  }
  if (hasAudioBtn) {
    itemCount += 1;
    estW += 30;
  }
  if (hasImmersiveBtn) {
    itemCount += 1;
    estW += 30;
  }
  // 额外留出 8vp 呼吸间距，防止胶囊与右侧弹幕按钮紧贴
  const totalNeed: number = estW + (itemCount - 1) * gap + 8;
  return totalNeed <= usableW;
}

/** 解析 Story 竖屏页「同时在看人数」胶囊的最终落位。 */
export function storyResolveOnlineWatchingPlacement(
  input: StoryOnlineWatchingPlacementInput
): StoryOnlineWatchingPlacement {
  if (!input.showOnlineWatching || input.pureImmersiveMode || input.screenLocked) {
    return 'none';
  }
  const clean: string = normalizeOnlineWatchingText(input.onlineText);
  if (clean === '') {
    return 'none';
  }
  if (storyTopBarFitsOnlinePillInline(
    input.stageW,
    input.hasVrBtn,
    input.hasSubtitlePill,
    input.hasAudioBtn,
    input.hasImmersiveBtn,
    clean
  )) {
    return 'top_inline';
  }
  if (input.longPressBoosting === true) {
    return 'none';
  }
  return 'top_second_left';
}

/** 计算 Story 顶栏原生沉浸玻璃 Tabs 宿主高度（vp），同步囊括行二在看胶囊与 360 全景操控条。 */
export function storyComputeTopBarHostHeight(
  hasOnlineSecondRow: boolean,
  hasVrRow: boolean,
  ultraShortViewport: boolean = false
): number {
  const baseH: number = 58;
  const onlineExtra: number = hasOnlineSecondRow ? (ultraShortViewport ? 24 : 28) : 0;
  const vrExtra: number = hasVrRow ? 36 : 0;
  return baseH + onlineExtra + vrExtra;
}

/** 计算 Story 弹幕叠层顶部安全内边距（vp），正常态避让顶栏/第二行在看胶囊/全景栏，纯净沉浸或锁屏隐藏顶栏时仅保留安全区与呼吸边距。 */
export function storyComputeDanmakuTopPad(
  topInset: number,
  hasOnlineSecondRow: boolean,
  hasVrRow: boolean,
  chromeHidden: boolean = false
): number {
  const safeInset: number = Number.isFinite(topInset) && topInset > 0 ? topInset : 0;
  if (chromeHidden) {
    return safeInset + 8;
  }
  const extra: number = (hasOnlineSecondRow ? 26 : 0) + (hasVrRow ? 34 : 0);
  return safeInset + 38 + extra;
}

/** 计算 Story 顶部长按/锁速 HUD 安全顶距（vp），杜绝窄屏下与第二行在看胶囊或全景栏重叠。 */
export function storyComputeSpeedHudTopPad(
  topInset: number,
  hasOnlineSecondRow: boolean,
  hasVrRow: boolean
): number {
  const safeInset: number = Number.isFinite(topInset) && topInset > 0 ? topInset : 0;
  const extra: number = (hasOnlineSecondRow ? 26 : 0) + (hasVrRow ? 34 : 0);
  return safeInset + 44 + extra;
}

interface StoryOnlineCacheEntry {
  text: string;
  savedAtMs: number;
}

/** Story 实时在看人数有界 LRU + TTL 缓存（避免回滑闪烁与过期数据长期滞留）。 */
export class StoryOnlineWatchingCache {
  private readonly maxEntries: number;
  private readonly ttlMs: number;
  private readonly map: Map<string, StoryOnlineCacheEntry> = new Map<string, StoryOnlineCacheEntry>();

  constructor(
    maxEntries: number = STORY_ONLINE_CACHE_MAX_ENTRIES,
    ttlMs: number = STORY_ONLINE_CACHE_TTL_MS
  ) {
    this.maxEntries = Math.max(4, Math.floor(maxEntries));
    this.ttlMs = Math.max(1000, Math.floor(ttlMs));
  }

  get(key: string, nowMs: number = Date.now()): string {
    if (key === '') {
      return '';
    }
    const entry: StoryOnlineCacheEntry | undefined = this.map.get(key);
    if (entry === undefined) {
      return '';
    }
    if ((nowMs - entry.savedAtMs) > this.ttlMs) {
      this.map.delete(key);
      return '';
    }
    // 刷新 LRU 热度顺序
    this.map.delete(key);
    this.map.set(key, entry);
    return entry.text;
  }

  set(key: string, rawText: string, nowMs: number = Date.now()): void {
    const clean: string = normalizeOnlineWatchingText(rawText);
    if (key === '' || clean === '') {
      return;
    }
    if (this.map.has(key)) {
      this.map.delete(key);
    }
    this.map.set(key, { text: clean, savedAtMs: nowMs });
    while (this.map.size > this.maxEntries) {
      const oldestKey: string | undefined = this.map.keys().next().value;
      if (oldestKey === undefined) {
        break;
      }
      this.map.delete(oldestKey);
    }
  }

  size(): number {
    return this.map.size;
  }

  clear(): void {
    this.map.clear();
  }
}
