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

/** 首页可变形卡片布局模式对应的真实逻辑列数，确保 grid2 / grid3 精确命中各自封面解码尺寸上限。 */
export function resolveHomeLayoutColumns(layoutMode: string): number {
  if (layoutMode === 'grid3') {
    return 3;
  }
  if (layoutMode === 'grid2') {
    return 2;
  }
  return 1;
}

export interface HomeViewportWindowStepInput {
  relY: number;
  viewportH: number;
  rowStep: number;
  cols: number;
  gridLen: number;
  curStart: number;
  curEnd: number;
  targetStart: number;
  targetEnd: number;
  dividerAfterIdx: number;
  dividerHeightVp: number;
  gapY: number;
}

export interface HomeViewportWindowStepResult {
  changed: boolean;
  start: number;
  end: number;
}

function indexToVisualRow(idx: number, cols: number, dividerAfterIdx: number): number {
  const safeCols: number = Math.max(1, Math.floor(cols));
  const split: number = dividerAfterIdx > 0 ? Math.floor(dividerAfterIdx) : 0;
  if (split <= 0 || idx < split) {
    return Math.floor(Math.max(0, idx) / safeCols);
  }
  const topRows: number = Math.ceil(split / safeCols);
  return topRows + Math.floor((idx - split) / safeCols);
}

function visualRowToStartIndex(visualRow: number, cols: number, gridLen: number, dividerAfterIdx: number): number {
  const safeCols: number = Math.max(1, Math.floor(cols));
  const safeRow: number = Math.max(0, Math.floor(visualRow));
  const split: number = (dividerAfterIdx > 0 && dividerAfterIdx < gridLen) ? Math.floor(dividerAfterIdx) : 0;
  if (split <= 0) {
    return Math.max(0, Math.min(safeRow * safeCols, Math.max(0, gridLen - 1)));
  }
  const topRows: number = Math.ceil(split / safeCols);
  if (safeRow < topRows) {
    return Math.max(0, Math.min(safeRow * safeCols, Math.max(0, split - 1)));
  }
  const idx: number = split + (safeRow - topRows) * safeCols;
  return Math.max(0, Math.min(idx, Math.max(0, gridLen - 1)));
}

function visualRowToEndIndex(visualRow: number, cols: number, gridLen: number, dividerAfterIdx: number): number {
  const safeCols: number = Math.max(1, Math.floor(cols));
  const safeRow: number = Math.max(0, Math.floor(visualRow));
  const split: number = (dividerAfterIdx > 0 && dividerAfterIdx < gridLen) ? Math.floor(dividerAfterIdx) : 0;
  if (split <= 0) {
    return Math.min(gridLen, Math.max(0, safeRow * safeCols));
  }
  const topRows: number = Math.ceil(split / safeCols);
  if (safeRow <= topRows) {
    return Math.min(split, Math.max(0, safeRow * safeCols));
  }
  return Math.min(gridLen, split + (safeRow - topRows) * safeCols);
}

function offsetToVisualRowFloor(
  yVp: number,
  rowStep: number,
  cols: number,
  gridLen: number,
  dividerAfterIdx: number,
  dividerHeightVp: number,
  gapY: number
): number {
  const safeY: number = Math.max(0, yVp);
  const split: number = (dividerAfterIdx > 0 && dividerAfterIdx < gridLen) ? Math.floor(dividerAfterIdx) : 0;
  if (split <= 0) {
    return Math.max(0, Math.floor(safeY / rowStep));
  }
  const topRows: number = Math.ceil(split / Math.max(1, Math.floor(cols)));
  const dividerTopY: number = Math.max(0, topRows * rowStep - gapY);
  const bottomStartY: number = dividerTopY + dividerHeightVp;
  if (safeY < dividerTopY) {
    return Math.max(0, Math.floor(safeY / rowStep));
  }
  if (safeY < bottomStartY) {
    return topRows;
  }
  return topRows + Math.max(0, Math.floor((safeY - bottomStartY) / rowStep));
}

function offsetToVisualRowCeil(
  yVp: number,
  rowStep: number,
  cols: number,
  gridLen: number,
  dividerAfterIdx: number,
  dividerHeightVp: number,
  gapY: number
): number {
  const safeY: number = Math.max(0, yVp);
  const split: number = (dividerAfterIdx > 0 && dividerAfterIdx < gridLen) ? Math.floor(dividerAfterIdx) : 0;
  if (split <= 0) {
    return Math.max(0, Math.ceil(safeY / rowStep));
  }
  const topRows: number = Math.ceil(split / Math.max(1, Math.floor(cols)));
  const dividerTopY: number = Math.max(0, topRows * rowStep - gapY);
  const bottomStartY: number = dividerTopY + dividerHeightVp;
  if (safeY <= dividerTopY) {
    return Math.min(topRows, Math.max(0, Math.ceil(safeY / rowStep)));
  }
  if (safeY <= bottomStartY) {
    return topRows;
  }
  return topRows + Math.max(0, Math.ceil((safeY - bottomStartY) / rowStep));
}

/**
 * 首页可变形画布统一渐进可视窗推进（同时支持无隔断与「刚刚看到这里」刷新隔断）：
 * - 修复下拉保留旧推荐产生隔断（dividerAfterIdx > 0）后滞回与单行步进全部失效的问题；
 * - 可视区域仍在当前缓存窗内时按 1 行平滑推进，极端高速甩滑越界时直接对齐目标窗防白屏。
 */
export function stepHomeViewportWindow(input: HomeViewportWindowStepInput): HomeViewportWindowStepResult {
  const gridLen: number = Math.max(0, Math.floor(input.gridLen));
  if (gridLen <= 0) {
    return { changed: input.curStart !== 0 || input.curEnd !== 24, start: 0, end: 24 };
  }
  const cols: number = Math.max(1, Math.floor(input.cols));
  const rowStep: number = input.rowStep > 1 ? input.rowStep : 120;
  const vpH: number = input.viewportH > 160 ? input.viewportH : 780;
  const relY: number = Number.isFinite(input.relY) && input.relY > 0 ? input.relY : 0;
  const split: number = (input.dividerAfterIdx > 0 && input.dividerAfterIdx < gridLen)
    ? Math.floor(input.dividerAfterIdx)
    : 0;
  const divH: number = input.dividerHeightVp > 0 ? input.dividerHeightVp : 0;
  const gapY: number = input.gapY > 0 ? input.gapY : 0;

  const visibleStartRow: number = offsetToVisualRowFloor(relY, rowStep, cols, gridLen, split, divH, gapY);
  const visibleEndRow: number = offsetToVisualRowCeil(relY + vpH, rowStep, cols, gridLen, split, divH, gapY);
  const curStartRow: number = indexToVisualRow(input.curStart, cols, split);
  const curEndRow: number = input.curEnd >= gridLen
    ? (indexToVisualRow(gridLen - 1, cols, split) + 1)
    : (split > 0 && input.curEnd === split
      ? Math.ceil(split / cols)
      : (input.curEnd > 0 ? (indexToVisualRow(input.curEnd - 1, cols, split) + 1) : 0));

  const needShiftUp: boolean = input.curStart > 0 && visibleStartRow < (curStartRow + 1);
  const needShiftDown: boolean = input.curEnd < gridLen && visibleEndRow > (curEndRow - 2);
  if (!needShiftUp && !needShiftDown) {
    return { changed: false, start: input.curStart, end: input.curEnd };
  }

  const viewportCovered: boolean = visibleStartRow >= curStartRow && visibleEndRow <= curEndRow;
  if (viewportCovered) {
    const targetStartRow: number = indexToVisualRow(input.targetStart, cols, split);
    const targetEndRow: number = input.targetEnd >= gridLen
      ? (indexToVisualRow(gridLen - 1, cols, split) + 1)
      : (split > 0 && input.targetEnd === split
        ? Math.ceil(split / cols)
        : (input.targetEnd > 0 ? (indexToVisualRow(input.targetEnd - 1, cols, split) + 1) : 0));
    let nextStartRow: number = curStartRow;
    let nextEndRow: number = curEndRow;
    if (targetStartRow > curStartRow) {
      nextStartRow = Math.min(targetStartRow, curStartRow + 1);
    } else if (targetStartRow < curStartRow) {
      nextStartRow = Math.max(targetStartRow, curStartRow - 1);
    }
    if (targetEndRow > curEndRow) {
      nextEndRow = Math.min(targetEndRow, curEndRow + 1);
    } else if (targetEndRow < curEndRow) {
      nextEndRow = Math.max(targetEndRow, curEndRow - 1);
    }
    const nextStartIdx: number = visualRowToStartIndex(nextStartRow, cols, gridLen, split);
    const rawEndIdx: number = visualRowToEndIndex(nextEndRow, cols, gridLen, split);
    const nextEndIdx: number = Math.min(gridLen, Math.max(nextStartIdx + cols * 4, rawEndIdx));
    return {
      changed: nextStartIdx !== input.curStart || nextEndIdx !== input.curEnd,
      start: nextStartIdx,
      end: nextEndIdx
    };
  }

  const clampedStart: number = Math.max(0, Math.min(Math.floor(input.targetStart), Math.max(0, gridLen - 1)));
  const clampedEnd: number = Math.max(clampedStart, Math.min(gridLen, Math.floor(input.targetEnd)));
  return {
    changed: clampedStart !== input.curStart || clampedEnd !== input.curEnd,
    start: clampedStart,
    end: clampedEnd
  };
}

/** 空闲 AVPlayer 热池延后补齐重检间隔（ms）与最大延后次数，防止滚动/转场期间在 UI 线程冷建 OS_AVPlayerNapi 线程。 */
export const AVPLAYER_WARM_POOL_RETRY_MS: number = 450;
export const AVPLAYER_WARM_POOL_MAX_DEFERS: number = 6;

export function shouldDeferAvPlayerWarmPool(uiBusy: boolean, deferCount: number): boolean {
  if (!uiBusy) {
    return false;
  }
  const safeCount: number = Number.isFinite(deferCount) && deferCount > 0 ? Math.floor(deferCount) : 0;
  return safeCount < AVPLAYER_WARM_POOL_MAX_DEFERS;
}

/**
 * 判定推测性触屏按下预热（fromTouch === true）是否应顺带冷建空闲 AVPlayer：
 * - 手指慢速起步滑动时可能在 56ms 确认窗内尚未越过 10vp 阈值，此时只允许发轻量异步 HTTP playurl 预热，
 *   严禁同步触发 `media.createAVPlayer()` 在 UI 主线程启动 OS_AVPlayerNapi 线程造成 ~41ms 拖拽起步卡顿；
 * - 真正点击确认（fromTouch === false）后才触发热池补齐（且同样受滚动/转场忙闲门控）。
 */
export function shouldWarmAvPlayerDuringTouchPrewarm(fromTouch: boolean): boolean {
  return !fromTouch;
}

/**
 * 判定播放页推入首帧是否应错峰 32ms 创建原生 AVPlayer（同时覆盖一镜到底推入与常规滑动推入）：
 * - 非一镜到底推入（关闭一镜到底或 Hero 未命中）同样处于 Navigation 推页动画首帧，
 *   错峰 32ms 避开 aboutToAppear 建树阶段可避免 AVPlayerNapi 11 路回调阻塞转场起步。
 */
export function shouldDeferAvPlayerCreateOnPush(
  heroActive: boolean,
  navPushTransitionActive: boolean,
  adoptedFromHandoff: boolean
): boolean {
  return (heroActive || navPushTransitionActive) && !adoptedFromHandoff;
}

/** 本机回环 TCP 写入泵在单轮微任务连写后让出事件循环的切片预算：滚屏/转场期每 3 片让出 VSync，空闲期每 8 片让出。 */
export function resolveTcpWriterYieldBudgetSlices(uiBusy: boolean): number {
  return uiBusy ? 3 : 8;
}

/** 活跃滚屏或转场期间，若音视频轨前方已备好至少一个完整预读块，暂缓派生额外纯推测型后台滑动预读 worker，防抢占 UI 线程。 */
export function shouldPaceRollingReadAheadForUiBusy(
  uiBusy: boolean,
  readyAheadBytes: number,
  minBufferedBytes: number
): boolean {
  if (!uiBusy) {
    return false;
  }
  const safeReady: number = Number.isFinite(readyAheadBytes) && readyAheadBytes > 0 ? readyAheadBytes : 0;
  const safeMin: number = Number.isFinite(minBufferedBytes) && minBufferedBytes > 0 ? minBufferedBytes : 0;
  return safeMin > 0 && safeReady >= safeMin;
}

/** 冷启动首帧渐进水合参数：首帧仅挂载铺满首屏所需卡片，随后按批补齐超屏缓冲与邻页预热，杜绝 ArkUIRunPageUrl 超 3s 触发 APPFREEZE_WARNING。 */
export const HOME_COLD_START_EXPAND_DELAY_MS: number = 48;
export const HOME_COLD_START_STEP_ROWS: number = 3;
export const HOME_NEIGHBOR_PREWARM_DELAY_MS: number = 220;
export const COLD_START_BG_WARM_DELAY_MS: number = 500;

/**
 * 计算首页推荐流冷启动首帧初始可视窗上界：
 * - 首帧精确铺满当前可视首屏（单屏零留白），将首帧同步构建的 MorphVideoCard 数量由全超屏 24~34 张降至首屏 6~16 张；
 * - 剩余屏外缓冲卡在首帧提交后的宏任务中渐进补齐，兼顾首屏秒开与随后 120Hz 丝滑跟手。
 */
export function resolveInitialColdStartWindowEnd(
  layoutMode: string,
  cols: number,
  viewportH: number,
  rowStep: number,
  gridLen: number
): number {
  const safeLen: number = Math.max(0, Math.floor(gridLen));
  if (safeLen <= 0) {
    return 0;
  }
  const safeCols: number = Math.max(1, Math.floor(cols));
  const safeRowStep: number = Number.isFinite(rowStep) && rowStep > 40 ? rowStep : 195;
  const effectiveVpH: number = Math.max(820, (Number.isFinite(viewportH) && viewportH > 160) ? viewportH : 820);
  const visibleGridH: number = Math.max(320, effectiveVpH - 140);
  const minRows: number = layoutMode === 'large' ? 3 : (layoutMode === 'list' ? 6 : 4);
  const visibleRows: number = Math.max(minRows, Math.ceil(visibleGridH / safeRowStep));
  const maxInitialRows: number = layoutMode === 'list' ? 8 : (layoutMode === 'large' ? 4 : 5);
  const targetRows: number = Math.min(maxInitialRows, visibleRows);
  return Math.min(safeLen, Math.max(safeCols * minRows, targetRows * safeCols));
}

/** 判定首页外层 Swiper 中某个一级频道容器是否已需挂载重型画布（冷启动首帧仅挂载当前激活频道，220ms 后仅预热直接邻页）。 */
export function shouldMountHomeChannelPane(
  isActive: boolean,
  hasMounted: boolean,
  neighborPrewarmReady: boolean,
  tabIdx: number,
  activeTabIdx: number
): boolean {
  if (isActive || hasMounted) {
    return true;
  }
  if (!neighborPrewarmReady) {
    return false;
  }
  return Math.abs(Math.floor(tabIdx) - Math.floor(activeTabIdx)) === 1;
}

/** 记录二级子频道（热门/番剧/排行/直播）已访问位掩码，避免首次切入或冷启动时一次性建树全部 3~12 个子画布。 */
export function markHomeSubVisitedMask(prevMask: number, subIdx: number): number {
  const safePrev: number = Number.isFinite(prevMask) ? Math.floor(prevMask) : 0;
  const safeIdx: number = Math.floor(subIdx);
  if (safeIdx < 0 || safeIdx >= 30) {
    return safePrev;
  }
  return safePrev | (1 << safeIdx);
}

/** 判定二级子频道 Swiper 的指定下标是否应挂载 HomeFeedCanvas（仅当前激活子分区及历史已访问子分区保活挂载）。 */
export function shouldMountHomeSubCanvas(subIdx: number, activeSubIdx: number, visitedMask: number): boolean {
  const safeIdx: number = Math.floor(subIdx);
  if (safeIdx === Math.floor(activeSubIdx)) {
    return true;
  }
  if (safeIdx < 0 || safeIdx >= 30) {
    return true;
  }
  const safeMask: number = Number.isFinite(visitedMask) ? Math.floor(visitedMask) : 0;
  return (safeMask & (1 << safeIdx)) !== 0;
}

/**
 * 首页信息流卡片封面禁止在主线程强制 syncLoad 同步解码：
 * - 与 CachedAvatarImage 对齐，杜绝冷启动首帧在 ArkUIRunPageUrl 内同步阻塞解码多张本地 JPEG；
 * - 本地 file:// 封面已由 syncLatchedMedia 直接以满不透明直出，异步解码无淡入拖影。
 */
export function shouldSyncLoadFeedCardCover(): boolean {
  return false;
}
