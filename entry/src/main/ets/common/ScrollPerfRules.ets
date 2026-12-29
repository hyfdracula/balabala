import { ViewportWindowSlice } from './ArrayDataSource';
import { RichTextSegment } from './CommentLinkHelper';

/**
 * 全站高频滚动流畅度策略与纯计算规则（零 HarmonyOS SDK / ArkUI 依赖，支持 Node 秒级单测）：
 * - 统一规范评论缩略图、首页/推荐视频封面与动态流多形态图片的解码尺寸上限（sourceSize），消除超大位图同步/高频解码开销；
 * - 提供富文本纯文本快路径分类，跳过无表情/无链接/无时间轴条目的 ForEach + Span + 11 段键值拼接；
 * - 提供动态页瀑布流可视窗渐进单步推进算法，避免甩滑单帧连续构造 4~5 张重型动态卡引发掉帧；
 * - 提供首页滚动中快照落盘延后判定与播放页简介滚动通知节流规则。
 */

export interface ImageDecodeSize {
  width: number;
  height: number;
}

export type RichTextRenderMode = 'empty' | 'plain' | 'prefix_plain' | 'rich';

export type DynamicMediaDecodeKind =
  'avatar_strip' |
  'list_thumb' |
  'compact_cell' |
  'grid_cell' |
  'single_dense' |
  'single_card' |
  'single_large' |
  'video_cover' |
  'video_large';

export function resolveCommentThumbSourceSize(thumbSizeVp: number): ImageDecodeSize {
  const safeVp: number = Number.isFinite(thumbSizeVp) && thumbSizeVp > 0 ? thumbSizeVp : 76;
  const px: number = Math.max(192, Math.min(320, Math.round(safeVp * 3)));
  return { width: px, height: px };
}

export function resolveFeedCoverSourceSize(
  layoutMode: string,
  columns: number,
  largeCover: boolean,
  compactList: boolean
): ImageDecodeSize {
  if (largeCover || layoutMode === 'large') {
    return { width: 720, height: 420 };
  }
  if (layoutMode === 'list' || columns === 1) {
    return compactList ? { width: 324, height: 204 } : { width: 444, height: 276 };
  }
  if (layoutMode === 'grid3' || columns >= 3) {
    return { width: 360, height: 240 };
  }
  return { width: 520, height: 320 };
}

export function resolveDynamicMediaSourceSize(kind: DynamicMediaDecodeKind): ImageDecodeSize {
  if (kind === 'avatar_strip') {
    return { width: 128, height: 128 };
  }
  if (kind === 'list_thumb') {
    return { width: 320, height: 220 };
  }
  if (kind === 'compact_cell') {
    return { width: 300, height: 300 };
  }
  if (kind === 'grid_cell') {
    return { width: 360, height: 360 };
  }
  if (kind === 'single_dense') {
    return { width: 380, height: 320 };
  }
  if (kind === 'single_card') {
    return { width: 540, height: 420 };
  }
  if (kind === 'single_large') {
    return { width: 720, height: 540 };
  }
  if (kind === 'video_large') {
    return { width: 720, height: 420 };
  }
  return { width: 540, height: 320 };
}

/**
 * 分类富文本渲染路径：
 * - `plain`：无前缀且仅单段纯文本，直接渲染单叶节点 `Text(seg.text)`，零 `ForEach` / `Span` / 键值拼接；
 * - `prefix_plain`：有前缀（如楼中楼预览「用户名：正文」）且正文仅单段纯文本，直出 2 个 `Span`，零 `ForEach`；
 * - `rich`：含内联表情、站内链接、@提及或可点时间点，走完整 `ForEach` 混排分支。
 */
export function resolveRichTextRenderMode(prefixText: string, segs: RichTextSegment[]): RichTextRenderMode {
  const hasPrefix: boolean = prefixText !== '';
  if (segs.length === 0) {
    return hasPrefix ? 'prefix_plain' : 'empty';
  }
  if (segs.length === 1 && segs[0].segKind === 'text') {
    return hasPrefix ? 'prefix_plain' : 'plain';
  }
  return 'rich';
}

/** 仅当确实启用复制且配置了「复制全文」自定义菜单回调时才挂载 `editMenuOptions`，避免列表项无谓构造菜单闭包对象。 */
export function shouldAttachRichTextEditMenu(
  copyable: boolean,
  copyAllMenuLabel: string,
  hasCopyAllHandler: boolean
): boolean {
  return copyable && copyAllMenuLabel !== '' && hasCopyAllHandler;
}

/** 首页滚动或高优转场期间延迟同步 `saveHomeSnapshot` 序列化落盘，防止主线程阻塞丢帧。 */
export function shouldDeferHomeSnapshotDuringScroll(
  scrollActive: boolean,
  cacheScrolling: boolean,
  transitionBusy: boolean
): boolean {
  return scrollActive || cacheScrolling || transitionBusy;
}

/**
 * 播放页简介/相关推荐列表滚动回调节流判定：
 * 仅当跨过 `introScrolled` 阈值、存在待收敛入场绽放动画或回顶边界时才通知大宿主 `PlayerPage`，
 * 避免每帧 120Hz 回调穿越大宿主触发冗余逻辑。
 */
export function shouldNotifyPlayerIntroScroll(
  prevY: number,
  nextY: number,
  bloomActive: boolean,
  introScrolledThreshold: number = 140
): boolean {
  const safePrev: number = Number.isFinite(prevY) && prevY > 0 ? prevY : 0;
  const safeNext: number = Number.isFinite(nextY) && nextY > 0 ? nextY : 0;
  if (bloomActive && safeNext > 12) {
    return true;
  }
  const prevPast: boolean = safePrev > introScrolledThreshold;
  const nextPast: boolean = safeNext > introScrolledThreshold;
  if (prevPast !== nextPast) {
    return true;
  }
  if ((safePrev > 2 && safeNext <= 2) || (safePrev <= 2 && safeNext > 2)) {
    return true;
  }
  return Math.abs(safeNext - safePrev) >= 96;
}

function sliceBoundsSpanVp(
  heights: number[],
  rowGap: number,
  startIdx: number,
  endIdx: number
): [number, number, number, number] {
  const n: number = heights.length;
  const gap: number = rowGap > 0 ? rowGap : 0;
  let y: number = 0;
  let startY: number = 0;
  let endY: number = 0;
  for (let i = 0; i < n; i++) {
    const raw: number = heights[i];
    const h: number = (Number.isFinite(raw) && raw > 0) ? raw : 120;
    const itemBottom: number = y + h;
    if (i === startIdx) {
      startY = y;
    }
    if (i === endIdx - 1) {
      endY = itemBottom;
    }
    y = itemBottom + (i + 1 < n ? gap : 0);
  }
  const totalH: number = y;
  const topSpacerVp: number = startIdx > 0 && startY > gap ? Math.round(startY - gap) : 0;
  const tailRem: number = totalH - endY;
  const bottomSpacerVp: number = endIdx < n && tailRem > gap ? Math.round(tailRem - gap) : 0;
  return [startY, endY, topSpacerVp, bottomSpacerVp];
}

/**
 * 动态页瀑布流可视窗渐进推进：
 * - 当旧视窗 `prev` 仍完整覆盖当前可见区域 `[localY, localY + viewportH]` 时，每次滚动推进最多增减 `maxStepItems`（默认 1 张/列），
 *   把单帧突发创建 4~5 张重型动态卡的尖峰平摊到多个滚动步进中；
 * - 若超快甩滑已越过旧视窗覆盖边界（或初始/强刷态），立即对齐 `target` 保证零白屏缺口。
 */
export function stepDynamicWindowGradually(
  prev: ViewportWindowSlice | undefined,
  target: ViewportWindowSlice,
  heights: number[],
  rowGap: number,
  localY: number,
  viewportH: number,
  maxStepItems: number = 1
): ViewportWindowSlice {
  const n: number = heights.length;
  if (prev === undefined || n <= 0) {
    return target;
  }
  if (prev.startIdx < 0 || prev.endIdx <= prev.startIdx || prev.endIdx > n) {
    return target;
  }
  if (prev.startIdx === target.startIdx && prev.endIdx === target.endIdx) {
    return target;
  }
  const step: number = Math.max(1, Math.floor(maxStepItems));
  const safeY: number = Number.isFinite(localY) && localY > 0 ? localY : 0;
  const safeVh: number = Number.isFinite(viewportH) && viewportH > 120 ? viewportH : 844;
  const prevSpan: [number, number, number, number] = sliceBoundsSpanVp(heights, rowGap, prev.startIdx, prev.endIdx);
  const prevCoveredTop: boolean = prev.startIdx === 0 || prevSpan[0] <= safeY;
  const prevCoveredBottom: boolean = prev.endIdx >= n || prevSpan[1] >= (safeY + safeVh);
  if (!prevCoveredTop || !prevCoveredBottom) {
    return target;
  }

  let nextStart: number = prev.startIdx;
  if (target.startIdx > prev.startIdx) {
    nextStart = Math.min(target.startIdx, prev.startIdx + step);
  } else if (target.startIdx < prev.startIdx) {
    nextStart = Math.max(target.startIdx, prev.startIdx - step);
  }

  let nextEnd: number = prev.endIdx;
  if (target.endIdx > prev.endIdx) {
    nextEnd = Math.min(target.endIdx, prev.endIdx + step);
  } else if (target.endIdx < prev.endIdx) {
    nextEnd = Math.max(target.endIdx, prev.endIdx - step);
  }

  if (nextEnd <= nextStart) {
    return target;
  }
  const nextSpan: [number, number, number, number] = sliceBoundsSpanVp(heights, rowGap, nextStart, nextEnd);
  return {
    startIdx: nextStart,
    endIdx: nextEnd,
    topSpacerVp: nextSpan[2],
    bottomSpacerVp: nextSpan[3]
  };
}

/** 触屏预热点击意图确认窗口（ms）：避开滑屏首帧误发 playurl/detail 与 AVPlayer 热池创建，真点击在 56ms 或抬手时立即预热 */
export const TOUCH_PREWARM_CONFIRM_DELAY_MS: number = 56;
/** 活跃滚动或转场窗口期间延迟 Preferences 后台落盘的步长与上限次数 */
export const PREFS_FLUSH_BUSY_DEFER_MS: number = 450;
export const PREFS_FLUSH_MAX_BUSY_DEFERS: number = 5;
/** 首页可变形画布视窗裁剪最小位移步长（vp），抑制 120Hz 每帧重复重算可视窗 */
export const HOME_WINDOW_SYNC_MIN_DELTA_VP: number = 48;

export interface HomeWindowOverscanSpec {
  topVp: number;
  bottomVp: number;
}

/**
 * 判定手指按下（TouchType.Down）时是否应装填延迟点击预热定时器：
 * - 若卡片被显式屏蔽、用户正处于滚动/甩滑中或页面转场高优动画在途，直接跳过零开销，杜绝滑屏风暴。
 */
export function shouldArmTouchPrewarmOnDown(
  blocked: boolean,
  userScrolling: boolean,
  transitionBusy: boolean
): boolean {
  return !blocked && !userScrolling && !transitionBusy;
}

/**
 * 判定手指抬起（TouchType.Up）时是否应将尚未触发的待确认点击预热立刻提交：
 * - 覆盖 <56ms 的极速轻点（无位移且未在滚屏/转场中），在 onClick 与页面构建前抢先起飞网络预热。
 */
export function shouldFlushTouchPrewarmOnUp(
  hasPending: boolean,
  userScrolling: boolean,
  transitionBusy: boolean
): boolean {
  return hasPending && !userScrolling && !transitionBusy;
}

/** 判定后台 Preferences XML 落盘是否应让位于当前活跃滚动或页面转场（带上限防无限推迟）。 */
export function shouldDeferPrefsFlushForBusyUi(isBusy: boolean, deferCount: number): boolean {
  if (!isBusy) {
    return false;
  }
  const safeCount: number = Number.isFinite(deferCount) && deferCount > 0 ? Math.floor(deferCount) : 0;
  return safeCount < PREFS_FLUSH_MAX_BUSY_DEFERS;
}

/**
 * 计算首页可变形画布（HomeFeedCanvas）上下预留视窗缓冲区：
 * - 适度加宽上下缓冲带，常规 20~36 条首屏信息流在连续甩滑时减少 ForEach 频繁卸载/新建 MorphVideoCard 的次数。
 */
export function resolveHomeWindowOverscanVp(viewportH: number): HomeWindowOverscanSpec {
  const safeVpH: number = Number.isFinite(viewportH) && viewportH > 160 ? viewportH : 780;
  return {
    topVp: Math.max(760, Math.round(safeVpH * 0.95)),
    bottomVp: Math.max(1080, Math.round(safeVpH * 1.35))
  };
}

/** 判定首页 onDidScroll 位移是否足够大以重新评估视窗裁剪边界。 */
export function shouldRunHomeWindowSyncOnScroll(prevSyncY: number, nextY: number): boolean {
  if (!Number.isFinite(prevSyncY) || prevSyncY < 0) {
    return true;
  }
  const safeNext: number = Number.isFinite(nextY) && nextY > 0 ? nextY : 0;
  if (safeNext <= 2 && prevSyncY > 2) {
    return true;
  }
  return Math.abs(safeNext - prevSyncY) >= HOME_WINDOW_SYNC_MIN_DELTA_VP;
}
