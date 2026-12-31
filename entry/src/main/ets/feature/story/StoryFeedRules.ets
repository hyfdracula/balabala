import { VideoCardItem } from '../../common/Types';
import {
  resolveInitialResumeDecision,
  WatchProgressRecord
} from '../../core/storage/WatchProgressHelper';

/**
 * Story 竖屏连刷推荐流与观看历史规则纯函数（规范化视频键、去重、跨重进游标延续、入口锚点释放、空批重试、到底补拉、冷却兜底、历史双轨写入判定），由单测锁死，
 * 防止“刷到重复视频 / 刷到底循环复播 / 重进回到首页游标 / 本地历史绕过冷却 / 一直困在入口视频的小推荐池 / 竖向流漏写观看历史”回归。
 */

/** Story 正常观看计入历史记录的最小播放时长（毫秒）。 */
export const STORY_HISTORY_MIN_WATCH_MS: number = 1000;
/** Story 播中周期性上报云端心跳的间隔（秒，与普通播放页保持一致）。 */
export const STORY_PERIODIC_HEARTBEAT_INTERVAL_SEC: number = 12;
/** 退场与 onHidden 连发时的云端心跳防重发窗口（毫秒）。 */
export const STORY_HEARTBEAT_DEDUP_WINDOW_MS: number = 5000;

export interface StoryEntryResumeInput {
  /** 路由显式携带的精确续播毫秒位置（播放页无缝移交 / 横屏全屏返回；>= 1000 生效） */
  explicitResumeMs?: number;
  /** 卡片内嵌历史进度秒数（历史/稍后再看等入口），< 0 表示已看完 */
  embeddedProgressSec?: number;
  /** 卡片角标是否标记已看完 */
  cardCompleted?: boolean;
  /** 卡片/详情提供的视频时长（秒），0 表示未知 */
  durationSec?: number;
  local?: WatchProgressRecord | null;
  cloud?: WatchProgressRecord | null;
}

/**
 * 解析 Story 竖屏首条视频的起播续播位置（毫秒，0 表示从头播放）：
 * - 路由显式传入的移交位置最高优先，避免被旧断点覆盖；
 * - 卡片已看完/内嵌进度 < 0 时一律从头重播；
 * - 其余情况复用全站断点仲裁（卡片内嵌自动续播点 + 本地与云端记录按时间戳胜出），
 *   与普通播放页 PlayerPage 的自动续播规则保持完全一致。
 */
export function resolveStoryEntryResumeMs(input: StoryEntryResumeInput): number {
  const explicitRaw: number | undefined = input.explicitResumeMs;
  if (explicitRaw !== undefined && Number.isFinite(explicitRaw) && explicitRaw >= 0) {
    return explicitRaw >= 1000 ? Math.floor(explicitRaw) : 0;
  }
  const durSec: number = input.durationSec !== undefined && Number.isFinite(input.durationSec) && input.durationSec > 0
    ? Math.floor(input.durationSec)
    : 0;
  const embRaw: number = input.embeddedProgressSec !== undefined && Number.isFinite(input.embeddedProgressSec)
    ? Math.floor(input.embeddedProgressSec)
    : 0;
  if (input.cardCompleted === true || embRaw < 0) {
    return 0;
  }
  const embMs: number = embRaw > 0 ? embRaw * 1000 : 0;
  const decision = resolveInitialResumeDecision({
    explicitStartMs: embMs > 0 ? embMs : undefined,
    explicitIsAutoResume: embMs > 0 ? true : undefined,
    local: input.local ?? null,
    cloud: input.cloud ?? null,
    durationMs: durSec * 1000
  });
  return decision.resumeMs;
}

/** 单次加载最多自动重试的轮数（空批或全被去重时）。 */
export const STORY_FEED_MAX_RETRY: number = 2;
/** 本批有效新条少于该数量且已接近末尾时自动补拉一轮。 */
export const STORY_FEED_TOP_UP_THRESHOLD: number = 3;
/** 同账号短时退出并重进 Story 时延续服务端 display_id 游标的最大闲置窗口（15 分钟）。 */
export const STORY_CURSOR_IDLE_RESET_MS: number = 15 * 60 * 1000;
/** 触发提前预拉下一页的距尾阈值。 */
export const STORY_FEED_PREFETCH_WINDOW: number = 4;

/**
 * 规范化视频去重键：
 * - 去除首尾空白；
 * - 统一 B 站 BV 前缀大小写（bv1.../Bv1.../bV1... -> BV1...，保持后续 Base58 载荷大小写不变），
 *   避免外链或跨页来源传入小写 bv1 前缀导致与推荐流 BV1 漏重。
 */
export function storyNormalizeVideoKey(rawKey: string): string {
  const clean: string = rawKey.trim();
  if (clean.length >= 3) {
    const p0: string = clean.charAt(0);
    const p1: string = clean.charAt(1);
    const p2: string = clean.charAt(2);
    if ((p0 === 'b' || p0 === 'B') && (p1 === 'v' || p1 === 'V') && p2 === '1') {
      return 'BV1' + clean.substring(3);
    }
  }
  return clean;
}

/**
 * 判断进入 Story 会话时是否应重置服务端 session_id 与 display_id 游标：
 * - 首次冷启（prevSeq <= 0 或 lastFetchAtMs <= 0）、时钟回拨、闲置超 15 分钟或游标触顶（>=9999）时重置；
 * - 短时退出重进保持原 session_id 并单调递增 display_id（pull='0'），避免每次重进都回到第 1 页重复拉取同一批头部视频。
 */
export function storyShouldResetCursorSession(
  lastFetchAtMs: number,
  nowMs: number,
  prevSeq: number,
  maxIdleMs: number = STORY_CURSOR_IDLE_RESET_MS
): boolean {
  if (prevSeq <= 0 || prevSeq >= 9999 || lastFetchAtMs <= 0) {
    return true;
  }
  if (nowMs < lastFetchAtMs) {
    return true;
  }
  return (nowMs - lastFetchAtMs) >= maxIdleMs;
}

/**
 * 按规范化 key 从本批结果中挑出真正的新条目（与已有列表去重，同批内部也去重）。
 * 返回值保持接口返回顺序。
 */
export function storyPickFreshItems<T>(existing: T[], incoming: T[], keyOf: (item: T) => string): T[] {
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < existing.length; i++) {
    const ek: string = storyNormalizeVideoKey(keyOf(existing[i]));
    if (ek !== '') {
      seen.add(ek);
    }
  }
  const added: T[] = [];
  for (let i = 0; i < incoming.length; i++) {
    const k: string = storyNormalizeVideoKey(keyOf(incoming[i]));
    if (k !== '' && !seen.has(k)) {
      seen.add(k);
      added.push(incoming[i]);
    }
  }
  return added;
}

export interface StoryDedupInitialResult<T> {
  items: T[];
  startIdx: number;
}

/** 对外部传入 Story 的 initialItems 去重并重新定位起播下标，保证目标起点不丢且无重复条目。 */
export function storyDeduplicateInitialItems<T>(
  rawItems: T[],
  rawStartIdx: number | undefined,
  keyOf: (item: T) => string
): StoryDedupInitialResult<T> {
  if (rawItems.length === 0) {
    return { items: [], startIdx: 0 };
  }
  const clampedStart: number = rawStartIdx !== undefined
    ? Math.max(0, Math.min(rawItems.length - 1, Math.floor(rawStartIdx)))
    : 0;
  const targetStartKey: string = storyNormalizeVideoKey(keyOf(rawItems[clampedStart]));
  const items: T[] = storyPickFreshItems<T>([], rawItems, keyOf);
  let startIdx: number = 0;
  for (let i = 0; i < items.length; i++) {
    if (storyNormalizeVideoKey(keyOf(items[i])) === targetStartKey) {
      startIdx = i;
      break;
    }
  }
  return { items: items, startIdx: startIdx };
}

/**
 * 入口锚点（从某个视频点进连刷时以它为种子拉相关推荐）何时释放：
 * 首批拿到新条后立即释放，或接口反馈的新鲜条目不足 3 条时提前释放，避免后续翻页长期锁死在单视频小池。
 */
export function storyShouldReleaseEntryAnchor(
  anchorAid: number,
  reqPage: number,
  addedCount: number,
  freshCount: number
): boolean {
  return anchorAid > 0 && ((reqPage >= 1 && addedCount > 0) || freshCount < 3);
}

/**
 * 接口返回空批时是否自动重试：
 * - 带入口锚点时改为无锚点重试（最多 STORY_FEED_MAX_RETRY 轮）；
 * - 无锚点但已逼近队尾（nearQueueEnd === true）时允许额外补试 1 轮，防止刷到底无新条陷入原地循环复播。
 */
export function storyShouldRetryOnEmptyResponse(
  anchorAid: number,
  retryCount: number,
  pageActive: boolean,
  nearQueueEnd: boolean = false
): boolean {
  if (!pageActive) {
    return false;
  }
  if (anchorAid > 0) {
    return retryCount < STORY_FEED_MAX_RETRY;
  }
  return nearQueueEnd && retryCount < 1;
}

/** 本批全部被去重过滤掉时：改为常规流重试（最多 2 次）。 */
export function storyShouldRetryOnAllDuplicates(retryCount: number, pageActive: boolean): boolean {
  return retryCount < STORY_FEED_MAX_RETRY && pageActive;
}

/** 本批有效新条偏少且已接近列表末尾时，自动补拉一轮常规流，避免滑到底断流（每次加载最多补一轮）。 */
export function storyShouldTopUpFeed(
  pageActive: boolean,
  addedCount: number,
  currentIndex: number,
  totalCount: number,
  retryCount: number
): boolean {
  return pageActive &&
    addedCount < STORY_FEED_TOP_UP_THRESHOLD &&
    currentIndex >= totalCount - STORY_FEED_TOP_UP_THRESHOLD &&
    retryCount < 1;
}

/** 上一轮翻页加载在途期间若用户继续滑近队尾并登记了补拉请求，加载落定后仍接近队尾则立即消化该延迟请求。 */
export function storyShouldDrainDeferredLoadMore(
  pageActive: boolean,
  deferredRequested: boolean,
  currentIndex: number,
  totalCount: number,
  prefetchWindow: number = STORY_FEED_PREFETCH_WINDOW
): boolean {
  return pageActive && deferredRequested && currentIndex >= totalCount - prefetchWindow;
}

/** Story 竖屏连刷播完行为设置值：跟随播放设置 / 自动连播下一条 / 单集循环 / 播完暂停。 */
export type StoryCompleteMode = 'follow' | 'next' | 'single' | 'pause';
export type StoryEffectiveCompleteAction = 'next' | 'single' | 'pause';
export type StoryOnCompletedDecision = 'advance' | 'load_and_loop' | 'replay' | 'pause';

export const STORY_COMPLETE_MODE_FOLLOW: StoryCompleteMode = 'follow';
export const STORY_COMPLETE_MODE_NEXT: StoryCompleteMode = 'next';
export const STORY_COMPLETE_MODE_SINGLE: StoryCompleteMode = 'single';
export const STORY_COMPLETE_MODE_PAUSE: StoryCompleteMode = 'pause';
export const STORY_COMPLETE_MODE_DEFAULT: StoryCompleteMode = STORY_COMPLETE_MODE_FOLLOW;
export const STORY_COMPLETE_MODES: StoryCompleteMode[] = [
  STORY_COMPLETE_MODE_FOLLOW,
  STORY_COMPLETE_MODE_NEXT,
  STORY_COMPLETE_MODE_SINGLE,
  STORY_COMPLETE_MODE_PAUSE
];

export function normalizeStoryCompleteMode(raw: string | undefined | null): StoryCompleteMode {
  if (raw === STORY_COMPLETE_MODE_NEXT ||
    raw === STORY_COMPLETE_MODE_SINGLE ||
    raw === STORY_COMPLETE_MODE_PAUSE ||
    raw === STORY_COMPLETE_MODE_FOLLOW) {
    return raw;
  }
  return STORY_COMPLETE_MODE_DEFAULT;
}

/**
 * 切换「竖屏全屏播完不自动连播推荐」开关时对 Story 播完模式的联动收敛：
 * - 开启本开关时，若 Story 此前被单独设为强制 `'next'`（自动连播下一条），则收敛回 `'follow'` 使其立即在 Story 生效停播；
 * - 其余模式（`'follow'` / `'single'` / `'pause'`）及关闭本开关时原样保留，不误伤单集循环或显式播完暂停。
 */
export function storyResolveModeForPortraitFsNoAutoNextToggle(
  currentMode: string | undefined | null,
  noAutoNextEnabled: boolean
): StoryCompleteMode {
  const norm: StoryCompleteMode = normalizeStoryCompleteMode(currentMode);
  if (noAutoNextEnabled && norm === STORY_COMPLETE_MODE_NEXT) {
    return STORY_COMPLETE_MODE_FOLLOW;
  }
  return norm;
}

/**
 * 解析 Story 当前实际生效的播完策略（与 PlayerPage / InAppPip 的 playLoopMode + autoPlayNext 契约保持一致）：
 * - 显式设为 next / single / pause 时优先按 Story 独立模式执行；
 * - 默认 follow（跟随播放设置）：
 *   - playLoopMode === 'single' -> 单集循环（'single'）；
 *   - playLoopMode === 'pause' -> 播完暂停（'pause'）；
 *   - portraitFsNoAutoNextRelated === true -> 播完暂停（'pause'，不自动播放其他推荐视频）；
 *   - 其余模式（list / list_loop / reverse / random）下受 autoPlayNext 开关控制：关闭时播完暂停，开启时自动连播下一条。
 */
export function storyResolveEffectiveCompleteAction(
  storyCompleteMode: string | undefined | null,
  playLoopMode: string | undefined | null,
  autoPlayNext: boolean | undefined | null,
  portraitFsNoAutoNextRelated: boolean = false
): StoryEffectiveCompleteAction {
  const mode: StoryCompleteMode = normalizeStoryCompleteMode(storyCompleteMode);
  if (mode === STORY_COMPLETE_MODE_NEXT) {
    return 'next';
  }
  if (mode === STORY_COMPLETE_MODE_SINGLE) {
    return 'single';
  }
  if (mode === STORY_COMPLETE_MODE_PAUSE) {
    return 'pause';
  }
  if (playLoopMode === 'single') {
    return 'single';
  }
  if (playLoopMode === 'pause') {
    return 'pause';
  }
  if (portraitFsNoAutoNextRelated) {
    return 'pause';
  }
  return autoPlayNext === false ? 'pause' : 'next';
}

export function storyCompleteModeLabel(mode: string | undefined | null): string {
  const norm: StoryCompleteMode = normalizeStoryCompleteMode(mode);
  if (norm === STORY_COMPLETE_MODE_NEXT) {
    return '自动连播';
  }
  if (norm === STORY_COMPLETE_MODE_SINGLE) {
    return '单集循环';
  }
  if (norm === STORY_COMPLETE_MODE_PAUSE) {
    return '播完暂停';
  }
  return '跟随设置';
}

export function storyEffectiveCompleteActionLabel(action: StoryEffectiveCompleteAction): string {
  if (action === 'single') {
    return '单集循环';
  }
  if (action === 'pause') {
    return '播完暂停';
  }
  return '自动连播';
}

export function storyCompleteModeSummary(
  storyCompleteMode: string | undefined | null,
  playLoopMode: string | undefined | null,
  autoPlayNext: boolean | undefined | null,
  portraitFsNoAutoNextRelated: boolean = false
): string {
  const norm: StoryCompleteMode = normalizeStoryCompleteMode(storyCompleteMode);
  const eff: StoryEffectiveCompleteAction = storyResolveEffectiveCompleteAction(
    norm,
    playLoopMode,
    autoPlayNext,
    portraitFsNoAutoNextRelated
  );
  if (norm === STORY_COMPLETE_MODE_FOLLOW) {
    const shortEff: string = eff === 'single' ? '循环' : (eff === 'pause' ? '暂停' : '连播');
    return '跟随 · ' + shortEff;
  }
  return storyEffectiveCompleteActionLabel(eff);
}

/**
 * 单条视频播完回调决策：
 * - 生效策略为 single 时原地重播（'replay'）；
 * - 生效策略为 pause 时停在末尾（'pause'），不切下一条也不触发自动补拉连播；
 * - 生效策略为 next 时：若正在阅读评论抽屉且开启看评论暂缓连播（commentReadingBlocked=true），
 *   停在当前条（'pause'）避免切走销毁评论区；否则有下一条直接切下一条（'advance'），
 *   已在队尾则触发补拉并等待新条抵达后前进（'load_and_loop'）。
 */
export function storyDecideOnCompleted(
  currentIndex: number,
  totalCount: number,
  storyCompleteMode: string = STORY_COMPLETE_MODE_FOLLOW,
  playLoopMode: string = 'list',
  autoPlayNext: boolean = true,
  commentReadingBlocked: boolean = false,
  portraitFsNoAutoNextRelated: boolean = false
): StoryOnCompletedDecision {
  const eff: StoryEffectiveCompleteAction = storyResolveEffectiveCompleteAction(
    storyCompleteMode,
    playLoopMode,
    autoPlayNext,
    portraitFsNoAutoNextRelated
  );
  if (eff === 'single') {
    return 'replay';
  }
  if (eff === 'pause') {
    return 'pause';
  }
  if (commentReadingBlocked) {
    return 'pause';
  }
  return (currentIndex + 1 < totalCount) ? 'advance' : 'load_and_loop';
}

/** 追加新条后是否需要立即为下一条启动预加载（当前正停在旧批末尾时）。 */
export function storyNeedsPreloadAfterAppend(currentIndex: number, prevLen: number): boolean {
  return currentIndex + 1 >= prevLen;
}

/**
 * 全源 0 新条时的冷却兜底挑选器（纯函数）：
 * - 严格剔除 excludeKeys（当前会话已有条目）并去重；
 * - 若条目位于 localHistoryKeys（本地观看历史）且 recentSeen 无时间戳（ts === 0），
 *   绝不把 ts === 0 当作“未看过/已冷却”直接放行，而是按当前时刻处理，杜绝刚看过的视频绕过 6h 冷却立刻回推；
 * - 仅首次冷进空列表（excludeKeys 为空）且无任何已冷却条目时，按最旧曝光优先释放至多 4 条托底防白屏。
 */
export function storySelectStaleFallback<T>(
  candidates: T[],
  keyOf: (item: T) => string,
  seenTsOf: (key: string) => number,
  localHistoryKeys: Set<string>,
  excludeKeys: Set<string> | undefined,
  nowSec: number,
  cooldownSec: number,
  maxCount: number
): T[] {
  if (candidates.length === 0 || maxCount <= 0) {
    return [];
  }
  const effectiveTs = (k: string): number => {
    const rawTs: number = seenTsOf(k);
    if (rawTs > 0) {
      return rawTs;
    }
    return localHistoryKeys.has(k) ? nowSec : 0;
  };
  const deduped: T[] = [];
  const seenKeys: Set<string> = new Set<string>();
  for (let i = 0; i < candidates.length; i++) {
    const it: T = candidates[i];
    const k: string = storyNormalizeVideoKey(keyOf(it));
    if (k === '' || seenKeys.has(k) || (excludeKeys !== undefined && excludeKeys.has(k))) {
      continue;
    }
    seenKeys.add(k);
    deduped.push(it);
  }
  if (deduped.length === 0) {
    return [];
  }
  deduped.sort((a: T, b: T) => {
    const ka: string = storyNormalizeVideoKey(keyOf(a));
    const kb: string = storyNormalizeVideoKey(keyOf(b));
    return effectiveTs(ka) - effectiveTs(kb);
  });
  const cooled: T[] = [];
  for (let i = 0; i < deduped.length && cooled.length < maxCount; i++) {
    const it: T = deduped[i];
    const k: string = storyNormalizeVideoKey(keyOf(it));
    const ts: number = effectiveTs(k);
    if (ts === 0 || (nowSec - ts) >= cooldownSec) {
      cooled.push(it);
    }
  }
  if (cooled.length > 0) {
    return cooled;
  }
  const isColdEmptyEntry: boolean = excludeKeys === undefined || excludeKeys.size === 0;
  if (!isColdEmptyEntry) {
    return [];
  }
  const emergency: T[] = [];
  const cap: number = Math.min(4, maxCount);
  for (let i = 0; i < deduped.length && emergency.length < cap; i++) {
    emergency.push(deduped[i]);
  }
  return emergency;
}

export interface StoryHistoryReportInput {
  incognitoMode: boolean;
  hasLoginCookie: boolean;
  storyReportQuickSwipe: boolean;
  handedOffToDetail: boolean;
  bvid: string;
  cid: number;
  posMs: number;
  durationMs: number;
  completed: boolean;
  alreadyCompletedReported: boolean;
  isPeriodicTick: boolean;
  reportKey: string;
  lastCloudReportKey: string;
  lastCloudReportSec: number;
  lastCloudReportTsMs: number;
  nowMs: number;
}

export interface StoryHistoryReportDecision {
  cleanBvid: string;
  shouldMarkWatched: boolean;
  persistWatched: boolean;
  shouldRecordProgress: boolean;
  progressSec: number;
  progressCompleted: boolean;
  shouldPushLocalHistory: boolean;
  localProgressSec: number;
  localCompleted: boolean;
  shouldReportCloud: boolean;
  cloudPlayedSec: number;
  durationSec: number;
  markCompletedId: boolean;
}

/** 判断 Story 播中是否到达 12 秒周期性心跳触发点（与 PlayerPage 12s 周期一致）。 */
export function storyShouldTriggerPeriodicHeartbeat(
  posMs: number,
  lastPeriodicSec: number,
  intervalSec: number = STORY_PERIODIC_HEARTBEAT_INTERVAL_SEC
): boolean {
  if (!Number.isFinite(posMs) || posMs < intervalSec * 1000) {
    return false;
  }
  const curSec: number = Math.floor(posMs / 1000);
  const safeLast: number = Number.isFinite(lastPeriodicSec) && lastPeriodicSec > 0 ? Math.floor(lastPeriodicSec) : 0;
  return Math.abs(curSec - safeLast) >= intervalSec;
}

/**
 * 统一裁决 Story 竖向流单条视频的本地历史写入、断点保存与 B 站云端心跳上报：
 * - 正常观看满 1 秒或播完（且未开无痕）：始终写入本地历史，登录且有有效 cid 时同步上报云端进度；
 * - 1 秒内快划（且未开无痕）：仅在用户显式开启 storyReportQuickSwipe 时写入本地历史并上报 1 秒轻量进度；
 * - 无痕模式：永不写本地历史、永不存断点、永不上报云端，仅保留内存态当次防重；
 * - 已移交详情页/横屏全屏/听音乐的条目：禁止用移交前旧 posMs 覆盖下游进度；
 * - onHidden 与 aboutToDisappear 紧邻触发时自动去重，避免重复发出相同云端 POST。
 */
export function storyResolveHistoryReport(input: StoryHistoryReportInput): StoryHistoryReportDecision {
  const cleanBvid: string = storyNormalizeVideoKey(input.bvid);
  const safePosMs: number = Number.isFinite(input.posMs) && input.posMs > 0 ? Math.floor(input.posMs) : 0;
  const safeDurMs: number = Number.isFinite(input.durationMs) && input.durationMs > 0 ? Math.floor(input.durationMs) : 0;
  const durationSec: number = safeDurMs > 0 ? Math.floor(safeDurMs / 1000) : 0;
  const posSec: number = Math.floor(safePosMs / 1000);

  const empty: StoryHistoryReportDecision = {
    cleanBvid: cleanBvid,
    shouldMarkWatched: false,
    persistWatched: false,
    shouldRecordProgress: false,
    progressSec: 0,
    progressCompleted: false,
    shouldPushLocalHistory: false,
    localProgressSec: 0,
    localCompleted: false,
    shouldReportCloud: false,
    cloudPlayedSec: 0,
    durationSec: durationSec,
    markCompletedId: false
  };

  if (cleanBvid === '') {
    return empty;
  }
  if (!input.completed && input.handedOffToDetail) {
    return empty;
  }
  if (input.alreadyCompletedReported) {
    return empty;
  }

  const watchedEnough: boolean = input.completed || safePosMs >= STORY_HISTORY_MIN_WATCH_MS;
  const quickSwipeAllowed: boolean = !input.isPeriodicTick &&
    input.storyReportQuickSwipe &&
    !input.alreadyCompletedReported;
  const qualifiesForHistory: boolean = !input.incognitoMode && (watchedEnough || quickSwipeAllowed);

  const shouldMarkWatched: boolean = watchedEnough;
  const persistWatched: boolean = watchedEnough && !input.incognitoMode;
  const shouldRecordProgress: boolean = !input.incognitoMode && (input.completed || safePosMs >= 2000);
  const progressSec: number = input.completed
    ? (durationSec > 0 ? durationSec : Math.max(1, posSec))
    : posSec;

  const shouldPushLocalHistory: boolean = qualifiesForHistory;
  const localCompleted: boolean = input.completed;
  const localProgressSec: number = input.completed
    ? (durationSec > 0 ? durationSec : Math.max(1, posSec))
    : (safePosMs >= STORY_HISTORY_MIN_WATCH_MS ? Math.max(1, posSec) : 1);

  let shouldReportCloud: boolean = false;
  let cloudPlayedSec: number = 0;
  const markCompletedId: boolean = input.completed && qualifiesForHistory;

  if (qualifiesForHistory && input.hasLoginCookie && input.cid > 0) {
    if (input.completed) {
      shouldReportCloud = true;
      cloudPlayedSec = -1;
    } else {
      const targetSec: number = safePosMs >= STORY_HISTORY_MIN_WATCH_MS ? Math.max(1, posSec) : 1;
      const sameKey: boolean = input.reportKey !== '' && input.lastCloudReportKey === input.reportKey;
      const withinDedupWindow: boolean = sameKey &&
        input.lastCloudReportTsMs > 0 &&
        input.nowMs >= input.lastCloudReportTsMs &&
        (input.nowMs - input.lastCloudReportTsMs) < STORY_HEARTBEAT_DEDUP_WINDOW_MS &&
        Math.abs(targetSec - input.lastCloudReportSec) < 2;
      if (!withinDedupWindow) {
        shouldReportCloud = true;
        cloudPlayedSec = targetSec;
      }
    }
  }

  return {
    cleanBvid: cleanBvid,
    shouldMarkWatched: shouldMarkWatched,
    persistWatched: persistWatched,
    shouldRecordProgress: shouldRecordProgress,
    progressSec: progressSec,
    progressCompleted: input.completed,
    shouldPushLocalHistory: shouldPushLocalHistory,
    localProgressSec: localProgressSec,
    localCompleted: localCompleted,
    shouldReportCloud: shouldReportCloud,
    cloudPlayedSec: cloudPlayedSec,
    durationSec: durationSec,
    markCompletedId: markCompletedId
  };
}

export interface StoryLocalHistoryBuildInput {
  item: VideoCardItem;
  bvid: string;
  aid: number;
  cid: number;
  ownerFace: string;
  viewCount: number;
  durationSec: number;
  progressSec: number;
  completed: boolean;
  nowSec: number;
  width?: number;
  height?: number;
  argueMsg?: string;
}

/** 构造 Story 本地观看历史条目（采用真实观看时间戳 view_at，清理 Story 角标避免在历史页显示异常）。 */
export function storyBuildLocalHistoryItem(input: StoryLocalHistoryBuildInput): VideoCardItem {
  const src: VideoCardItem = input.item;
  const cleanBv: string = storyNormalizeVideoKey(input.bvid);
  const resolvedAid: number = input.aid > 0 ? Math.floor(input.aid) : src.aid;
  const resolvedCid: number = input.cid > 0 ? Math.floor(input.cid) : src.cid;
  const resolvedDur: number = input.durationSec > 0 ? Math.floor(input.durationSec) : src.duration;
  const resolvedProg: number = input.completed && resolvedDur > 0
    ? resolvedDur
    : Math.max(0, Math.floor(input.progressSec));
  const watchTs: number = Number.isFinite(input.nowSec) && input.nowSec > 0 ? Math.floor(input.nowSec) : 0;
  const effW: number | undefined = (input.width !== undefined && input.width > 0) ? input.width : src.width;
  const effH: number | undefined = (input.height !== undefined && input.height > 0) ? input.height : src.height;
  const effArgue: string | undefined = (input.argueMsg !== undefined && input.argueMsg !== '')
    ? input.argueMsg
    : src.argueMsg;
  return {
    id: 'lh_story_' + cleanBv,
    bvid: cleanBv,
    aid: resolvedAid,
    cid: resolvedCid,
    title: src.title,
    cover: src.cover,
    ownerName: src.ownerName,
    ownerMid: src.ownerMid,
    ownerFace: input.ownerFace !== '' ? input.ownerFace : src.ownerFace,
    viewCount: input.viewCount > 0 ? input.viewCount : src.viewCount,
    danmakuCount: src.danmakuCount,
    likeCount: src.likeCount,
    duration: resolvedDur,
    pubdate: watchTs,
    localWatchedAtSec: watchTs,
    tname: src.tname,
    badgeText: input.completed ? '已看完' : '',
    isLive: false,
    roomId: 0,
    progressSec: resolvedProg,
    width: effW,
    height: effH,
    isChargeOnly: src.isChargeOnly,
    historyBusiness: 'archive',
    tid: src.tid,
    argueMsg: effArgue,
    argueLink: src.argueLink,
    isAigc: src.isAigc
  };
}
