/**
 * 首页推荐单次刷新加载行数与新旧内容隔断策略（纯逻辑、零 HarmonyOS SDK 依赖，可直接由 Node 回归单测覆盖）：
 * - 默认行为：homeRefreshRows = 0（保持既有每次 20 条策略，兼顾大屏多列铺满），homeRefreshDivider = false（不插隔断）；
 * - 自定义行数：按当前实际列数换算为整行视频条数（开启沉浸封面时自动预留顶部轮播位），避免出现孤卡残行；
 * - 新旧内容隔断：提供确定性坐标计算、总高度计算、锚点反推、视窗裁剪与删卡后边界重算，与四态一镜到底布局无缝协作。
 */

export const HOME_REFRESH_ROWS_DEFAULT: number = 0;
export const HOME_REFRESH_MIN_ROWS: number = 2;
export const HOME_REFRESH_MAX_ROWS: number = 10;
export const HOME_REFRESH_DEFAULT_BATCH_SIZE: number = 20;
export const HOME_REFRESH_MAX_BATCH_SIZE: number = 30;
export const HOME_REFRESH_ROW_PRESETS: number[] = [0, 2, 3, 4, 5, 6, 8, 10];

export const HOME_REFRESH_DIVIDER_HEIGHT_VP: number = 52;
export const HOME_REFRESH_DIVIDER_TEXT: string = '刚刚看到这里，点击刷新';

/**
 * 判断「保留上次推荐（keepOld）」合并刷新时是否需要启动全局 morph 位移动画：
 * - 仅当首轮推荐已加载且合并后首屏视窗 `[nextWinStart, nextWinEnd)` 内仍留存至少 1 张上屏旧卡时返回 true；
 * - 若新推荐已完全填满首屏视窗（0 张旧卡留存），不应进入 920ms 全局 morph 态，避免阻塞视窗裁剪并阻断复用卡跨屏飞入。
 */
export function shouldAnimateKeepOldMerge(
  firstRcmdLoaded: boolean,
  prevVisibleGridIds: string[],
  nextGridIds: string[],
  nextWinStart: number,
  nextWinEnd: number
): boolean {
  if (!firstRcmdLoaded || prevVisibleGridIds.length === 0 || nextGridIds.length === 0) {
    return false;
  }
  const safeStart: number = Math.max(0, Math.min(Math.floor(nextWinStart), nextGridIds.length));
  const safeEnd: number = Math.max(safeStart, Math.min(Math.floor(nextWinEnd), nextGridIds.length));
  if (safeEnd <= safeStart) {
    return false;
  }
  const prevSet: Set<string> = new Set<string>();
  for (let i = 0; i < prevVisibleGridIds.length; i++) {
    const id: string = prevVisibleGridIds[i];
    if (id !== '') {
      prevSet.add(id);
    }
  }
  if (prevSet.size === 0) {
    return false;
  }
  for (let i = safeStart; i < safeEnd; i++) {
    if (prevSet.has(nextGridIds[i])) {
      return true;
    }
  }
  return false;
}

/**
 * 计算首页顶屏（scrollY = 0）真实可见区域内的网格卡片上界下标（不含上下 overscan 缓冲带）：
 * - 专供 `applyKeepOldRcmdRefresh` 判定合并刷新后首屏内是否仍有旧卡留存；
 * - 彻底消除高刷大缓冲带（overscanBottom = 1080~1235vp）把屏外旧卡误判为首屏留存、
 *   进而误触发 920ms 全局 morph 导致旧 Row 0 卡片跨整屏下坠覆盖新卡的缺陷（#834）。
 */
export function computeVisibleFirstScreenEndIndex(
  visibleGridH: number,
  gridLen: number,
  cols: number,
  cardH: number,
  gapY: number,
  dividerAfterCount: number = 0
): number {
  const safeLen: number = Math.max(0, Math.floor(gridLen));
  if (safeLen <= 0) {
    return 0;
  }
  const safeCols: number = Math.max(1, Math.floor(cols));
  const safeGapY: number = Number.isFinite(gapY) && gapY > 0 ? gapY : 0;
  const rowStep: number = Math.max(60, (Number.isFinite(cardH) && cardH > 0 ? cardH : 160) + safeGapY);
  const safeH: number = (Number.isFinite(visibleGridH) && visibleGridH > 0) ? visibleGridH : 640;
  const effSplit: number = (dividerAfterCount > 0 && dividerAfterCount < safeLen)
    ? Math.floor(dividerAfterCount)
    : 0;
  if (effSplit <= 0) {
    const visibleRows: number = Math.max(1, Math.ceil(safeH / rowStep));
    return Math.min(safeLen, visibleRows * safeCols);
  }
  const topRows: number = Math.ceil(effSplit / safeCols);
  const bottomStartY: number = Math.max(0, topRows * rowStep - safeGapY) + HOME_REFRESH_DIVIDER_HEIGHT_VP;
  if (safeH <= bottomStartY) {
    const visibleRows: number = Math.max(1, Math.ceil(safeH / rowStep));
    return Math.min(effSplit, visibleRows * safeCols);
  }
  const extraRows: number = Math.max(1, Math.ceil((safeH - bottomStartY) / rowStep));
  return Math.min(safeLen, effSplit + extraRows * safeCols);
}

export { shouldSuppressDuplicateOnRefreshing } from './PullRefreshIndicatorPolicy';

/**
 * 判定当前 morph 窗口是否应保留四态切列专属的临时视觉覆写（不透明底色切换 + 大封面头像预挂）：
 * - 仅在四态切列变形（`morphUniform === false`）期间启用；
 * - 保留上次推荐局部推挤与删卡补位（`morphUniform === true`）严禁闪烁卡片底色或挂载隐藏头像。
 */
export function shouldKeepMorphVisualOverride(morphActive: boolean, morphUniform: boolean): boolean {
  return morphActive && !morphUniform;
}

/**
 * 解析卡片位移动画的错峰顺位：
 * - 四态切列（`morphUniform === false`）保留按可视区顺位的灵动波浪错峰；
 * - 纵向整块推挤/删卡补位（`morphUniform === true`）统一归零延迟，让全部留存旧卡与隔断条同帧同步平移，
 *   消除顶行旧卡滞后 88~220ms 滞留新卡上方及行间追尾重叠的问题（#834）。
 */
export function resolveKeepOldMorphDelayRank(morphUniform: boolean, visibleRank: number): number {
  if (morphUniform) {
    return 0;
  }
  return Number.isFinite(visibleRank) && visibleRank > 0 ? Math.floor(visibleRank) : 0;
}

/**
 * 将刷新/增量插入卡片的序号换算为按行对齐的空间波纹距离（vp）：
 * - 同一行左右/多列卡片共享一致入场延时，消除双列/三列刷新时左卡先出、右卡滞后跳变的非对称观感（#834）。
 */
export function resolveAppendEnterDistVp(appendOrder: number, cols: number, rowStepVp: number): number {
  if (!Number.isFinite(appendOrder) || appendOrder <= 0) {
    return 0;
  }
  const safeCols: number = Number.isFinite(cols) && cols >= 1 ? Math.floor(cols) : 2;
  const safeStep: number = Number.isFinite(rowStepVp) && rowStepVp > 40 ? Math.min(180, Math.round(rowStepVp)) : 140;
  const rowIdx: number = Math.floor(Math.floor(appendOrder) / safeCols);
  return rowIdx * safeStep;
}

/**
 * 判断 `MorphVideoCard` 当前帧是否允许执行一镜到底坐标/尺寸隐式动画：
 * - 从 `@Reusable` 复用池重新绑定新条目后的首帧（`reuseMorphSuppressed === true`）必须强制返回 false，
 *   让 `.position()` / `.width()` / `.height()` 以 `.animation(null)` 瞬间贴位，防止沿上一张回收旧卡的残余坐标跨屏飞行。
 */
export function shouldRunMorphPositionAnim(morphArmed: boolean, reuseMorphSuppressed: boolean): boolean {
  return morphArmed && !reuseMorphSuppressed;
}

export interface GridSlotWithDivider {
  col: number;
  row: number;
  y: number;
  belowDivider: boolean;
}

/** 归一化首页单次刷新行数配置：0 表示保持默认每次 20 条，正数收敛至 [2, 10] 行 */
export function normalizeHomeRefreshRows(raw: number | undefined | null): number {
  if (raw === undefined || raw === null || !Number.isFinite(raw)) {
    return HOME_REFRESH_ROWS_DEFAULT;
  }
  const n: number = Math.floor(raw);
  if (n <= 0) {
    return HOME_REFRESH_ROWS_DEFAULT;
  }
  if (n < HOME_REFRESH_MIN_ROWS) {
    return HOME_REFRESH_MIN_ROWS;
  }
  if (n > HOME_REFRESH_MAX_ROWS) {
    return HOME_REFRESH_MAX_ROWS;
  }
  return n;
}

/**
 * 计算单次下拉刷新应获取的新视频条数：
 * - rowsSetting === 0：保持既有 20 条默认行为；
 * - rowsSetting > 0：按 rows * cols (+ heroReserve) 换算，超上限 30 条时向下对齐到 cols 整数倍，防止新旧分界出现残行。
 */
export function resolveHomeRefreshBatchCount(
  rowsSetting: number,
  cols: number,
  heroReserve: number = 0
): number {
  const rows: number = normalizeHomeRefreshRows(rowsSetting);
  if (rows <= 0) {
    return HOME_REFRESH_DEFAULT_BATCH_SIZE;
  }
  const safeCols: number = Number.isFinite(cols) ? Math.max(1, Math.min(6, Math.floor(cols))) : 2;
  const safeHero: number = Number.isFinite(heroReserve) ? Math.max(0, Math.min(5, Math.floor(heroReserve))) : 0;
  const desiredGrid: number = rows * safeCols;
  const desiredTotal: number = desiredGrid + safeHero;
  if (desiredTotal <= HOME_REFRESH_MAX_BATCH_SIZE) {
    return desiredTotal;
  }
  const availGrid: number = Math.max(safeCols, HOME_REFRESH_MAX_BATCH_SIZE - safeHero);
  const alignedGrid: number = Math.max(safeCols, Math.floor(availGrid / safeCols) * safeCols);
  return Math.min(HOME_REFRESH_MAX_BATCH_SIZE, alignedGrid + safeHero);
}

/**
 * 解析当前网格内实际生效的隔断下标（即上方新推荐的网格卡片数）：
 * 返回 0 表示不显示隔断（未开开关、无旧卡片或新卡片全在沉浸轮播区内）。
 */
export function resolveEffectiveDividerIndex(
  dividerEnabled: boolean,
  rawTopCount: number,
  heroCount: number,
  totalItemsCount: number
): number {
  if (!dividerEnabled || rawTopCount <= 0 || totalItemsCount <= 1) {
    return 0;
  }
  const safeHero: number = Math.max(0, Math.floor(heroCount));
  const gridLen: number = Math.max(0, Math.floor(totalItemsCount) - safeHero);
  const gridSplit: number = Math.floor(rawTopCount) - safeHero;
  if (gridSplit <= 0 || gridSplit >= gridLen) {
    return 0;
  }
  return gridSplit;
}

/** 用户拉黑 UP 主或点「不感兴趣」移除若干卡片后，重算新旧推荐分界计数 */
export function recomputeDividerCountAfterFilter(
  prevIds: string[],
  prevDividerCount: number,
  nextIds: string[]
): number {
  if (prevDividerCount <= 0 || prevIds.length === 0 || nextIds.length <= 1) {
    return 0;
  }
  const limit: number = Math.min(Math.floor(prevDividerCount), prevIds.length);
  const topIds: Set<string> = new Set<string>();
  for (let i = 0; i < limit; i++) {
    topIds.add(prevIds[i]);
  }
  let survivedTop: number = 0;
  for (let i = 0; i < nextIds.length; i++) {
    if (topIds.has(nextIds[i])) {
      survivedTop += 1;
    } else {
      break;
    }
  }
  if (survivedTop <= 0 || survivedTop >= nextIds.length) {
    return 0;
  }
  return survivedTop;
}

/** 计算隔断条在网格 Stack 中的顶部 Y 坐标（dividerAfterCount <= 0 时返回 -1） */
export function computeDividerY(
  dividerAfterCount: number,
  cols: number,
  cardH: number,
  gapY: number
): number {
  const split: number = Math.floor(dividerAfterCount);
  if (split <= 0) {
    return -1;
  }
  const safeCols: number = Math.max(1, Math.floor(cols));
  const topRows: number = Math.ceil(split / safeCols);
  return Math.max(0, topRows * (cardH + gapY) - gapY);
}

/** 计算某下标卡片在可能存在隔断的网格中的列、行与 Y 坐标（下方旧卡片重新从第 0 列对齐排布） */
export function computeGridSlotWithDivider(
  index: number,
  cols: number,
  cardH: number,
  gapY: number,
  dividerAfterCount: number = 0
): GridSlotWithDivider {
  const safeIdx: number = index < 0 ? 0 : Math.floor(index);
  const safeCols: number = Math.max(1, Math.floor(cols));
  const split: number = Math.floor(dividerAfterCount);
  const rowStep: number = cardH + gapY;
  if (split <= 0 || safeIdx < split) {
    const col: number = safeIdx % safeCols;
    const row: number = Math.floor(safeIdx / safeCols);
    return {
      col: col,
      row: row,
      y: row * rowStep,
      belowDivider: false
    };
  }
  const topRows: number = Math.ceil(split / safeCols);
  const bottomStartY: number = Math.max(0, topRows * rowStep - gapY) + HOME_REFRESH_DIVIDER_HEIGHT_VP;
  const localIdx: number = safeIdx - split;
  const col: number = localIdx % safeCols;
  const row: number = Math.floor(localIdx / safeCols);
  return {
    col: col,
    row: row,
    y: bottomStartY + row * rowStep,
    belowDivider: true
  };
}

/** 在包含隔断的网格中，按滚动 Y 坐标反推当前可视区锚点卡片下标 */
export function computeAnchorIndexWithDivider(
  scrollY: number,
  count: number,
  cols: number,
  cardH: number,
  gapY: number,
  dividerAfterCount: number = 0
): number {
  if (count <= 1 || scrollY <= 24) {
    return 0;
  }
  const safeCols: number = Math.max(1, Math.floor(cols));
  const rowStep: number = cardH + gapY;
  if (rowStep <= 0) {
    return 0;
  }
  const effSplit: number = (dividerAfterCount > 0 && dividerAfterCount < count)
    ? Math.floor(dividerAfterCount)
    : 0;
  const probeY: number = scrollY + 20;
  if (effSplit <= 0) {
    const row: number = Math.max(0, Math.floor(probeY / rowStep));
    const idx: number = row * safeCols;
    return idx >= count ? count - 1 : idx;
  }
  const topRows: number = Math.ceil(effSplit / safeCols);
  const bottomStartY: number = Math.max(0, topRows * rowStep - gapY) + HOME_REFRESH_DIVIDER_HEIGHT_VP;
  if (probeY < bottomStartY) {
    const row: number = Math.max(0, Math.floor(probeY / rowStep));
    const idx: number = Math.min(effSplit - 1, row * safeCols);
    return Math.max(0, idx);
  }
  const relY: number = probeY - bottomStartY;
  const row: number = Math.max(0, Math.floor(relY / rowStep));
  const idx: number = effSplit + row * safeCols;
  return idx >= count ? count - 1 : idx;
}

/** 计算包含隔断的网格在给定相对滚动位置下的可视裁剪下标区间 [startIdx, endIdx] */
export function computeWindowBoundsWithDivider(
  relY: number,
  vpH: number,
  overscanTop: number,
  overscanBottom: number,
  gridLen: number,
  cols: number,
  cardH: number,
  gapY: number,
  dividerAfterCount: number = 0
): number[] {
  if (gridLen <= 0) {
    return [0, 24];
  }
  const safeCols: number = Math.max(1, Math.floor(cols));
  const rowStep: number = Math.max(60, cardH + gapY);
  const effSplit: number = (dividerAfterCount > 0 && dividerAfterCount < gridLen)
    ? Math.floor(dividerAfterCount)
    : 0;
  const topBoundY: number = Math.max(0, relY - overscanTop);
  const bottomBoundY: number = Math.max(0, relY + vpH + overscanBottom);

  if (effSplit <= 0) {
    const startRow: number = Math.max(0, Math.floor(topBoundY / rowStep));
    const endRow: number = Math.max(startRow + 4, Math.ceil(bottomBoundY / rowStep));
    const startIdx: number = Math.max(0, Math.min(startRow * safeCols, Math.max(0, gridLen - 1)));
    const endIdx: number = Math.max(startIdx + safeCols * 4, endRow * safeCols);
    return [startIdx, endIdx];
  }

  const topRows: number = Math.ceil(effSplit / safeCols);
  const bottomStartY: number = Math.max(0, topRows * rowStep - gapY) + HOME_REFRESH_DIVIDER_HEIGHT_VP;

  let startIdx: number = 0;
  if (topBoundY < bottomStartY) {
    const startRow: number = Math.max(0, Math.floor(topBoundY / rowStep));
    startIdx = Math.min(effSplit - 1, startRow * safeCols);
  } else {
    const startRow: number = Math.max(0, Math.floor((topBoundY - bottomStartY) / rowStep));
    startIdx = Math.min(gridLen - 1, effSplit + startRow * safeCols);
  }

  let endIdx: number = gridLen;
  if (bottomBoundY <= bottomStartY) {
    const endRow: number = Math.max(1, Math.ceil(bottomBoundY / rowStep));
    endIdx = Math.min(effSplit, endRow * safeCols);
  } else {
    const endRow: number = Math.max(1, Math.ceil((bottomBoundY - bottomStartY) / rowStep));
    endIdx = effSplit + endRow * safeCols;
  }
  startIdx = Math.max(0, Math.min(startIdx, Math.max(0, gridLen - 1)));
  endIdx = Math.max(startIdx + safeCols * 4, endIdx);
  return [startIdx, endIdx];
}

export function homeRefreshRowsShortLabel(rowsSetting: number, cols: number): string {
  const rows: number = normalizeHomeRefreshRows(rowsSetting);
  if (rows <= 0) {
    return '默认（20 条）';
  }
  const cnt: number = resolveHomeRefreshBatchCount(rows, cols, 0);
  return rows + ' 行（' + cnt + ' 条）';
}

export function homeRefreshRowsSubtitle(rowsSetting: number, cols: number): string {
  const rows: number = normalizeHomeRefreshRows(rowsSetting);
  if (rows <= 0) {
    return '默认每次下拉刷新加载 20 条（手机双列 10 行），兼顾大屏多列铺满';
  }
  const safeCols: number = Math.max(1, Math.floor(cols));
  const cnt: number = resolveHomeRefreshBatchCount(rows, safeCols, 0);
  return '每次下拉刷新加载 ' + rows + ' 行（当前 ' + safeCols + ' 列共 ' + cnt + ' 条），便于回找上次看过的位置';
}

export function homeRefreshRowsOptionLabel(presetRows: number): string {
  const rows: number = normalizeHomeRefreshRows(presetRows);
  return rows <= 0 ? '默认（每次 20 条）' : (rows + ' 行');
}

export function homeRefreshRowsOptionDesc(presetRows: number, currentCols: number): string {
  const rows: number = normalizeHomeRefreshRows(presetRows);
  if (rows <= 0) {
    return '保持原有策略，每次加载 20 条（手机双列 10 行，大屏多列自动铺满）';
  }
  const safeCols: number = Math.max(1, Math.floor(currentCols));
  const countNow: number = resolveHomeRefreshBatchCount(rows, safeCols, 0);
  const countDual: number = resolveHomeRefreshBatchCount(rows, 2, 0);
  let tag: string = '均衡适中';
  if (rows <= 2) {
    tag = '极简微刷';
  } else if (rows === 3) {
    tag = '轻刷快看';
  } else if (rows === 4) {
    tag = '紧凑小批';
  } else if (rows === 6) {
    tag = '接近原生客户端';
  } else if (rows === 8) {
    tag = '较充裕';
  } else if (rows >= 10) {
    tag = '整批浏览';
  }
  if (safeCols === 2) {
    return tag + ' · 当前双列每次加载 ' + countNow + ' 条视频';
  }
  return tag + ' · 当前 ' + safeCols + ' 列每次加载 ' + countNow + ' 条（双列 ' + countDual + ' 条）';
}
