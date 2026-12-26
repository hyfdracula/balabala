/**
 * 动态页左右滑动切换 UP 主策略与手势物理纯逻辑（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * - direct（默认，延续 #271 既有默认行为）：去阻尼 1:1 轻滑过阈值即刻切换，边界保留提示；
 * - damped（原版阻尼预览）：保留弹性阻尼与边缘「上一位 / 下一位」液态玻璃图标浮标，松手切换、拉回取消；
 * - follow（#351/#465 卡片跟手平滑接续）：当前与相邻 UP 动态页左右紧贴接续、1:1 随手指连续平移，
 *   双槽原地晋升零闪烁、去除震感反馈、去除边界橡皮筋回弹与弹簧过冲；
 * - swiper（#680 原生无阻滑屏）：采用与首页「推荐 / 热门」一致的原生 Swiper + cachedCount(1) 独立分页容器，
 *   零自定义 PanGesture 起手死区、C++ 渲染线程 120Hz 跟手与初速度继承弹簧物理、保留各 UP 独立滚动位置。
 */
export type DynamicSwipeMode = 'direct' | 'damped' | 'follow' | 'swiper';

export type FollowCommitCacheAction = 'use_cache' | 'use_stale_and_refresh' | 'keep_empty' | 'fetch_loading';
export type DynamicSlotViewPhase = 'skeleton' | 'spinner' | 'empty' | 'list';

export const DYN_SWIPE_DIRECT: DynamicSwipeMode = 'direct';
export const DYN_SWIPE_DAMPED: DynamicSwipeMode = 'damped';
export const DYN_SWIPE_FOLLOW: DynamicSwipeMode = 'follow';
export const DYN_SWIPE_SWIPER: DynamicSwipeMode = 'swiper';
export const DYN_FOLLOW_SKELETON_MAX_MS: number = 1800;
export const DYN_FOLLOW_LOADING_WATCHDOG_MS: number = 8000;
export const DYN_EMPTY_CACHE_TTL_MS: number = 20000;
export const DYN_DRAG_PREWARM_CANCEL_SLOP_VP: number = 10;
export const DYN_SWIPER_EDGE_GUARD_VP: number = 24;
export const DYN_SWIPER_DIR_RATIO: number = 1.2;
export const DYN_SWIPER_PREFETCH_OFFSET_VP: number = 6;
export const DYN_SWIPER_CLICK_GUARD_MS: number = 200;
export const DYN_SWIPER_LOAD_MORE_LOOKAHEAD: number = 3;

export interface DynamicWindowSliceMetrics {
  startIdx: number;
  endIdx: number;
  bottomSpacerVp: number;
}

export interface DynamicViewportWindowPolicy {
  overscanVp: number;
  minVirtualizeCount: number;
}

export interface DynamicSwipeDragEval {
  dragOffsetX: number;
  dragDirection: number; // 1 = 左滑切下一位 UP, -1 = 右滑切上一位 UP, 0 = 中性
  targetIdx: number; // -1 表示边界不可切或中性
  armed: boolean; // 仅 damped 模式在达到松手切换阈值时置 true
  shouldCommitImmediately: boolean; // 仅 direct 模式滑过阈值立即切页
  commitFromDragX: number;
  showNeighborPane: boolean; // 仅 follow 模式且存在相邻 UP 时置 true
  neighborOffsetX: number;
  showEdgeOverlay: boolean; // damped 模式有效拖拽，或 direct/damped 处于边界时显示
  paneOpacity: number;
  shouldLoadMoreUps: boolean;
  shouldPrefetchTarget: boolean;
}

export interface DynamicSwipeReleaseDecision {
  commit: boolean;
  targetIdx: number;
  dir: number;
  finalDragOffsetX: number;
  snapDurationMs: number;
  legacyFromDragX: number;
  playHaptic: boolean;
}

/**
 * 卡片跟手模式不触发线性马达震感（避免与去阻尼直接切换/阻尼预览的刻度触感混淆）；
 * 去阻尼直接切换与阻尼预览保留原有震感反馈。
 */
export function shouldPlayDynamicSwipeHaptic(mode: DynamicSwipeMode): boolean {
  return mode !== DYN_SWIPE_FOLLOW;
}

/** 双槽 ping-pong 互换：在 0 / 1 之间切换非活跃槽位索引 */
export function resolveOtherFollowSlot(activeSlot: number): number {
  return activeSlot === 0 ? 1 : 0;
}

/**
 * 卡片跟手滑入到位后的缓存与加载态承接策略（防切页瞬间清空画面或骨架屏切转圈导致的闪烁）：
 * - 命中有效缓存：直接原地晋升，不发请求；
 * - 命中过期缓存（拖拽期已展示该批卡片）：保持已展示卡片原地晋升并后台静默刷新，严禁清空为 loading；
 * - 拖拽期预取已完成且确认 0 条动态：直接保持空态，避免重复拉取造成二次闪烁；
 * - 尚未拉回数据：延续同一骨架屏占位直至预取完成。
 */
export function resolveFollowCommitCacheAction(
  hasCachedItems: boolean,
  cacheFresh: boolean,
  neighborAlreadyLoadedEmpty: boolean
): FollowCommitCacheAction {
  if (hasCachedItems) {
    return cacheFresh ? 'use_cache' : 'use_stale_and_refresh';
  }
  return neighborAlreadyLoadedEmpty ? 'keep_empty' : 'fetch_loading';
}

/**
 * 归一化动态左右滑切换模式，向后兼容旧版布尔开关 `dynSwipeDirectSwitch`：
 * - 显式合法枚举优先保留；
 * - 缺省或非法值时，旧版 `true -> direct`、`false -> damped`，绝不重置老用户既有偏好。
 */
export function normalizeDynamicSwipeMode(
  rawMode: string | undefined | null,
  legacyDirectSwitch: boolean = true
): DynamicSwipeMode {
  if (
    rawMode === DYN_SWIPE_DIRECT ||
    rawMode === DYN_SWIPE_DAMPED ||
    rawMode === DYN_SWIPE_FOLLOW ||
    rawMode === DYN_SWIPE_SWIPER
  ) {
    return rawMode;
  }
  return legacyDirectSwitch ? DYN_SWIPE_DIRECT : DYN_SWIPE_DAMPED;
}

export function isDynamicNativeSwiperMode(mode: DynamicSwipeMode): boolean {
  return mode === DYN_SWIPE_SWIPER;
}

export function dynamicSwipeModeShortLabel(mode: DynamicSwipeMode): string {
  if (mode === DYN_SWIPE_SWIPER) {
    return '无阻滑屏';
  }
  if (mode === DYN_SWIPE_FOLLOW) {
    return '卡片跟手';
  }
  if (mode === DYN_SWIPE_DAMPED) {
    return '阻尼预览';
  }
  return '直接切换';
}

export function dynamicSwipeModeSubtitle(mode: DynamicSwipeMode): string {
  if (mode === DYN_SWIPE_SWIPER) {
    return '采用同首页推荐/热门的原生滑屏分页，完全无阻顺滑切 UP 并保留各自滚动位置';
  }
  if (mode === DYN_SWIPE_FOLLOW) {
    return '相邻 UP 动态卡片左右紧贴接续，1:1 随手指平滑切换，无震感与回弹';
  }
  if (mode === DYN_SWIPE_DAMPED) {
    return '保留阻尼手感与边缘「上一位/下一位」预览浮标，松手切换、拉回可取消';
  }
  return '去阻尼轻滑过阈值即刻切换至相邻 UP，无需松手确认';
}

export function dynamicSwipeModeToastFeedback(mode: DynamicSwipeMode): string {
  if (mode === DYN_SWIPE_SWIPER) {
    return '已切换为「原生无阻滑屏（同首页手感）」';
  }
  if (mode === DYN_SWIPE_FOLLOW) {
    return '已切换为「卡片跟手平滑滑动」';
  }
  if (mode === DYN_SWIPE_DAMPED) {
    return '已切换为「阻尼预览与松手切换」';
  }
  return '已切换为「去阻尼直接切换」';
}

/**
 * 原生 Swiper 模式的横向手势仲裁（对齐 HomeTabPage / FavoritesTabSwipeHelper）：
 * - 弹层打开或起手在横向直播条内时拒绝，避免抢占内部横滑；
 * - 屏幕左右 24vp 留给系统侧滑返回手势；
 * - 仅当纵向位移明显占优（absX < absY * 1.2）时让位于竖向滚动，横向起手零额外死区。
 */
export function shouldRejectDynamicSwiperPan(
  startX: number | null,
  winWidthVp: number,
  offsetX: number,
  offsetY: number,
  overlayBlocked: boolean,
  horizBarBlocked: boolean
): boolean {
  if (overlayBlocked || horizBarBlocked) {
    return true;
  }
  const safeWidth: number = (Number.isFinite(winWidthVp) && winWidthVp > 100) ? winWidthVp : 390;
  if (startX !== null && Number.isFinite(startX)) {
    if (startX < DYN_SWIPER_EDGE_GUARD_VP || startX > (safeWidth - DYN_SWIPER_EDGE_GUARD_VP)) {
      return true;
    }
  }
  const absX: number = Number.isFinite(offsetX) ? Math.abs(offsetX) : 0;
  const absY: number = Number.isFinite(offsetY) ? Math.abs(offsetY) : 0;
  if ((absX > 0 || absY > 0) && absX < absY * DYN_SWIPER_DIR_RATIO) {
    return true;
  }
  return false;
}

/** 根据 Swiper 实时拖拽偏移解析待预取的相邻页索引（-1 表示未达阈值或已在边界） */
export function resolveDynamicSwiperPrefetchTarget(
  currentIdx: number,
  currentOffset: number,
  totalPages: number
): number {
  if (!Number.isFinite(currentIdx) || !Number.isFinite(currentOffset) || !Number.isFinite(totalPages)) {
    return -1;
  }
  const safeTotal: number = Math.floor(totalPages);
  if (safeTotal <= 1) {
    return -1;
  }
  const safeIdx: number = Math.max(0, Math.min(safeTotal - 1, Math.floor(currentIdx)));
  if (currentOffset < -DYN_SWIPER_PREFETCH_OFFSET_VP && (safeIdx + 1) < safeTotal) {
    return safeIdx + 1;
  }
  if (currentOffset > DYN_SWIPER_PREFETCH_OFFSET_VP && (safeIdx - 1) >= 0) {
    return safeIdx - 1;
  }
  return -1;
}

/** 编程跨页切换期间屏蔽 Swiper 中间页回调，避免顶部 UP 选中高亮闪跳 */
export function shouldAcceptDynamicSwiperTarget(programmaticTargetIdx: number, candidateIdx: number): boolean {
  if (programmaticTargetIdx < 0) {
    return true;
  }
  return candidateIdx === programmaticTargetIdx;
}

/** 跨 2 页及以上编程切 UP 时启用 SwiperAnimationMode.FAST_ANIMATION */
export function shouldUseFastDynamicSwiperAnimation(fromIdx: number, targetIdx: number): boolean {
  if (!Number.isFinite(fromIdx) || !Number.isFinite(targetIdx)) {
    return false;
  }
  return Math.abs(targetIdx - fromIdx) > 1;
}

/** 拖拽中或滑屏结束 200ms 内阻断卡片误触点击 */
export function isDynamicSwiperClickBlocked(swiperDragging: boolean, lastSwipeEndAt: number, nowMs: number): boolean {
  if (swiperDragging) {
    return true;
  }
  if (!Number.isFinite(lastSwipeEndAt) || !Number.isFinite(nowMs) || lastSwipeEndAt <= 0 || nowMs < lastSwipeEndAt) {
    return false;
  }
  return (nowMs - lastSwipeEndAt) < DYN_SWIPER_CLICK_GUARD_MS;
}

/** 根据当前选中的 mid 在更新后的 UP 列表中定位新的 Swiper 页索引（0 = 全部动态） */
export function resolveDynamicSwiperSyncIndex(selectedMid: number, upMids: number[]): number {
  if (!Number.isFinite(selectedMid) || selectedMid <= 0) {
    return 0;
  }
  for (let i = 0; i < upMids.length; i++) {
    if (upMids[i] === selectedMid) {
      return i + 1;
    }
  }
  return 0;
}

/** 滑至 UP 列表尾段（距末位 3 位以内）时提前续拉更多关注 UP */
export function shouldLoadMoreUpsForSwiperIndex(
  targetIdx: number,
  upCount: number,
  upHasMore: boolean,
  loadingMoreUps: boolean
): boolean {
  if (!upHasMore || loadingMoreUps || !Number.isFinite(upCount) || upCount <= 0 || !Number.isFinite(targetIdx)) {
    return false;
  }
  return Math.floor(targetIdx) >= Math.max(1, Math.floor(upCount) - DYN_SWIPER_LOAD_MORE_LOOKAHEAD);
}

export function resolveDynamicSwipeTarget(selectedUpIdx: number, upCount: number, dir: number): number {
  const safeCount: number = upCount > 0 ? Math.floor(upCount) : 0;
  const safeIdx: number = Math.max(0, Math.min(safeCount, Math.floor(selectedUpIdx)));
  if (dir > 0) {
    return safeIdx < safeCount ? (safeIdx + 1) : -1;
  }
  if (dir < 0) {
    return safeIdx > 0 ? (safeIdx - 1) : -1;
  }
  return -1;
}

export function resolveFollowPageStrideVp(measuredStackW: number, winWidthVp: number): number {
  if (Number.isFinite(measuredStackW) && measuredStackW > 120) {
    return measuredStackW;
  }
  if (Number.isFinite(winWidthVp) && winWidthVp > 120) {
    return winWidthVp;
  }
  return 390;
}

export function dampedSwipeCommitThresholdVp(strideVp: number): number {
  const safeW: number = resolveFollowPageStrideVp(strideVp, 390);
  return Math.min(82, Math.max(54, safeW * 0.17));
}

export function directSwipeCommitThresholdVp(strideVp: number): number {
  const safeW: number = resolveFollowPageStrideVp(strideVp, 390);
  return Math.min(54, Math.max(34, safeW * 0.11));
}

export function followSwipeCommitThresholdVp(strideVp: number): number {
  const safeW: number = resolveFollowPageStrideVp(strideVp, 390);
  return Math.min(108, Math.max(54, safeW * 0.16));
}

export function computeFollowNeighborOffsetX(dragOffsetX: number, dir: number, strideVp: number): number {
  const safeStride: number = resolveFollowPageStrideVp(strideVp, 390);
  if (dir > 0) {
    return dragOffsetX + safeStride;
  }
  if (dir < 0) {
    return dragOffsetX - safeStride;
  }
  return safeStride;
}

export function computeFollowNeighborTopY(
  scrollY: number,
  contentTopPadVp: number,
  feedStackTopY: number
): number {
  const safeScrollY: number = Number.isFinite(scrollY) && scrollY > 0 ? scrollY : 0;
  if (safeScrollY <= 8) {
    return 0;
  }
  const safeTopPad: number = Number.isFinite(contentTopPadVp) && contentTopPadVp > 0 ? contentTopPadVp : 0;
  const safeStackY: number = Number.isFinite(feedStackTopY) && feedStackTopY > 0 ? feedStackTopY : 0;
  return Math.max(0, safeScrollY + safeTopPad - safeStackY);
}

export function computeFollowPreviewItemLimit(resolvedCols: number): number {
  const safeCols: number = resolvedCols > 1 ? Math.floor(resolvedCols) : 1;
  if (safeCols <= 1) {
    return 5;
  }
  return Math.min(12, safeCols * 3);
}

/**
 * 动态流视窗虚拟化策略（解决首屏与多列模式大量动态卡片全量同步挂载导致的进出详情与滑屏掉帧）：
 * - 相邻跟手预览槽位严格按当前一屏可见条数裁剪（单列 2 张 / 双列 4 张），避免拖拽期主线程突增构建开销；
 * - 活跃槽位从第 1 页即启用视窗虚拟化，多列模式（grid2 / grid3）按列数收敛单列预加载 overscanVp，
 *   防止多列并发挂载 12~20 张卡片拖垮转场与滚动帧率。
 */
export function resolveDynamicViewportWindowPolicy(
  resolvedCols: number,
  isNeighborPreview: boolean,
  viewportH: number
): DynamicViewportWindowPolicy {
  const safeCols: number = resolvedCols > 1 ? Math.floor(resolvedCols) : 1;
  const safeVh: number = Number.isFinite(viewportH) && viewportH > 120 ? viewportH : 844;
  if (isNeighborPreview) {
    return {
      overscanVp: Math.max(80, Math.round(safeVh * 0.12)),
      minVirtualizeCount: Math.max(2, Math.min(8, safeCols * 2))
    };
  }
  const activeOverscanVp: number = safeCols >= 2
    ? Math.max(180, Math.round(safeVh * 0.24))
    : Math.max(420, Math.round(safeVh * 0.65));
  return {
    overscanVp: activeOverscanVp,
    minVirtualizeCount: Math.max(4, Math.min(10, safeCols * 3))
  };
}

/**
 * 将跨全列的总虚拟化起算阈值换算为单列（per-column）阈值，供 `computeVariableViewportWindow` 按列调用：
 * - 修复多列瀑布流将总阈值直接传入每一列导致实际阈值按 cols^2 膨胀（2 列变 12 张、3 列变 27 张全量不虚拟化）的根因。
 */
export function resolveDynamicPerColumnMinVirtualize(totalMinVirtualize: number, cols: number): number {
  const safeTotal: number = Number.isFinite(totalMinVirtualize) && totalMinVirtualize > 0
    ? Math.floor(totalMinVirtualize)
    : 4;
  const safeCols: number = Number.isFinite(cols) && cols > 1 ? Math.floor(cols) : 1;
  if (safeCols <= 1) {
    return safeTotal;
  }
  return Math.max(2, Math.min(safeTotal, Math.ceil(safeTotal / safeCols)));
}

/**
 * 计算瀑布流卡片区在当前滚动位下真实可见的视口高度：
 * - 当 `scrollY < headerOffsetVp`（页面停留在顶部，顶栏 + UP 头像栏 + 直播横幅占据屏幕上半部）时，
 *   扣除尚未滚出屏幕的头部高度，避免在顶部多挂载 1~2 屏屏外双列/三列卡片与阴影节点；
 * - 滚过头部后自动恢复完整视口高度 `viewportH`。
 */
export function resolveDynamicEffectiveViewportHeight(
  viewportH: number,
  scrollY: number,
  headerOffsetVp: number
): number {
  const safeVh: number = Number.isFinite(viewportH) && viewportH > 120 ? viewportH : 844;
  const safeScrollY: number = Number.isFinite(scrollY) && scrollY > 0 ? scrollY : 0;
  const safeHeader: number = Number.isFinite(headerOffsetVp) && headerOffsetVp > 0 ? headerOffsetVp : 0;
  const visibleHeader: number = safeScrollY < safeHeader ? (safeHeader - safeScrollY) : 0;
  return Math.max(240, Math.round(safeVh - visibleHeader));
}

/**
 * 判断相邻预取回包时是否应延后挂载预览卡片：
 * - 松手收尾平滑滑入动画（100~140ms）进行中若立刻构建新卡片，会抢占主线程造成 150ms+ 动画停顿，
 *   此时仅落盘缓存与状态，待滑入落地 commitFollowSwitch 一次性承接；
 * - 手指仍在跟手拖拽时允许立即渲染轻量预览。
 */
export function shouldDeferFollowNeighborUiUpdate(followSnapping: boolean, dragActive: boolean): boolean {
  return followSnapping && !dragActive;
}

/**
 * 判断拖拽过程 `onActionUpdate` 是否可复用已准备好的相邻槽位状态，禁止对同一空动态/失败 UP 在每帧重复发请求。
 */
export function shouldReusePreparedFollowNeighbor(
  sameNeighbor: boolean,
  fetchedReady: boolean,
  hasInFlight: boolean,
  hasFreshCache: boolean
): boolean {
  if (!sameNeighbor) {
    return false;
  }
  return fetchedReady || hasInFlight || hasFreshCache;
}

/**
 * 统一解析双槽面板当前渲染阶段（无短路读取活跃态与相邻态，确保 ArkUI ViewPU 首次渲染即完整订阅双槽依赖，
 * 杜绝 slot1 晋升为活跃槽位后因未订阅 loading/items 而卡死在两张空白骨架卡的问题）。
 */
export function resolveDynamicSlotViewPhase(
  isActive: boolean,
  activeLoading: boolean,
  activeLen: number,
  neighborLoading: boolean,
  neighborLen: number,
  followLoadingSkeletonOn: boolean
): DynamicSlotViewPhase {
  const loadingNow: boolean = isActive ? activeLoading : neighborLoading;
  const countNow: number = isActive ? activeLen : neighborLen;
  if (loadingNow && countNow === 0) {
    return (!isActive || followLoadingSkeletonOn) ? 'skeleton' : 'spinner';
  }
  if (countNow === 0) {
    return 'empty';
  }
  return 'list';
}

/**
 * 识别 B 站明确限流错误（-509 / -799 / HTTP 429）：
 * 命中后立即终止后续多级串行兜底重试，避免在两张骨架卡状态长时间阻塞并进一步触发风控。
 */
export function shouldSkipDynamicFeedFallbackOnError(code: number, statusCode: number): boolean {
  return code === -509 || code === -799 || statusCode === 429;
}

/**
 * 识别底层网络断连/超时等传输层失败（statusCode === 0 && code === -1）：
 * 命中后直接返回错误并展示重试入口，禁止继续串行触发多轮超时兜底请求导致骨架屏长时间卡死。
 */
export function shouldSkipDynamicFeedFallbackOnTransportError(
  ok: boolean,
  code: number,
  statusCode: number
): boolean {
  return !ok && statusCode === 0 && code === -1;
}

/**
 * 识别主动态接口已命中 Web WBI 风控（-352 / -412 / HTTP 412）：
 * 降级到单 UP 空间流时跳过同样依赖 WBI 的 feed/space 重复重试，直达无风控 opus 空间动态。
 */
export function shouldSkipWbiSpaceFallbackOnRiskControl(code: number, statusCode: number): boolean {
  return code === -352 || code === -412 || statusCode === 412;
}

/**
 * 在 portal 刷新重排 upList 后按稳定 mid 校准跟手目标索引（0 = 全部动态，1..N = upList[i]），
 * 防止滑入动画期间 upList 变化导致提交错位、触发早退并遗留孤立骨架屏。
 */
export function reconcileDynamicUpIndexByMid(
  upMids: ReadonlyArray<number>,
  targetMid: number,
  fallbackIdx: number
): number {
  if (targetMid === 0) {
    return 0;
  }
  if (targetMid > 0) {
    for (let i = 0; i < upMids.length; i++) {
      if (upMids[i] === targetMid) {
        return i + 1;
      }
    }
    return -1;
  }
  if (fallbackIdx >= 0 && fallbackIdx <= upMids.length) {
    return fallbackIdx;
  }
  return -1;
}

/**
 * 判断切回动态页前台时是否残留了无看门狗且无在途请求的孤立骨架屏加载态，命中则立即恢复拉取。
 */
export function shouldRecoverStrandedFollowSkeleton(
  loggedIn: boolean,
  loading: boolean,
  itemsLen: number,
  followLoadingSkeletonOn: boolean,
  hasWatchdog: boolean,
  hasInFlightForActiveKey: boolean
): boolean {
  return loggedIn && loading && itemsLen === 0 && followLoadingSkeletonOn && !hasWatchdog && !hasInFlightForActiveKey;
}

/**
 * 判断从相邻预览槽位晋升过来的视窗切片是否可直接复用：
 * 若某列仍有未挂载卡片但 bottomSpacerVp 为 0（预览态零底撑），禁止直接复用以免取消手势后永久截断为 2 张卡片。
 */
export function shouldReuseAdoptedNeighborWindows(
  bucketLens: ReadonlyArray<number>,
  windows: ReadonlyArray<DynamicWindowSliceMetrics>
): boolean {
  if (bucketLens.length === 0 || windows.length !== bucketLens.length) {
    return false;
  }
  for (let c = 0; c < bucketLens.length; c++) {
    const total: number = bucketLens[c];
    const w: DynamicWindowSliceMetrics = windows[c];
    if (w.startIdx < 0 || w.endIdx < w.startIdx || w.endIdx > total) {
      return false;
    }
    if (w.endIdx < total && w.bottomSpacerVp <= 0) {
      return false;
    }
  }
  return true;
}

/**
 * 判断当前活跃列视窗是否仍停留在紧凑首屏切片（未展开完整 overscan），供取消拖拽或复位后补触发视窗展开。
 */
export function needsActiveWindowExpansion(
  bucketLens: ReadonlyArray<number>,
  windows: ReadonlyArray<DynamicWindowSliceMetrics>
): boolean {
  if (bucketLens.length === 0) {
    return false;
  }
  if (windows.length !== bucketLens.length) {
    return true;
  }
  for (let c = 0; c < bucketLens.length; c++) {
    const total: number = bucketLens[c];
    if (total <= 0) {
      continue;
    }
    const w: DynamicWindowSliceMetrics = windows[c];
    if (w.endIdx < total && w.bottomSpacerVp <= 0) {
      return true;
    }
    if (w.startIdx === 0 && w.endIdx < total && w.endIdx <= 3) {
      return true;
    }
  }
  return false;
}

/**
 * 判定已确认的空动态缓存是否仍在短效保护窗口内（避免反复横滑经过无动态 UP 时每帧重拉）。
 */
export function isDynamicEmptyCacheFresh(
  confirmedEmpty: boolean | undefined,
  savedAt: number,
  nowMs: number
): boolean {
  if (confirmedEmpty !== true) {
    return false;
  }
  if (!Number.isFinite(savedAt) || !Number.isFinite(nowMs) || nowMs < savedAt) {
    return false;
  }
  return (nowMs - savedAt) < DYN_EMPTY_CACHE_TTL_MS;
}

/**
 * 判定手指在卡片上移动位移是否已超过点击容差，应立即中止投机性视频预热下载。
 */
export function shouldCancelTouchPrewarmByMove(
  downX: number,
  downY: number,
  curX: number,
  curY: number
): boolean {
  if (!Number.isFinite(downX) || !Number.isFinite(downY) || !Number.isFinite(curX) || !Number.isFinite(curY)) {
    return false;
  }
  return Math.abs(curX - downX) > DYN_DRAG_PREWARM_CANCEL_SLOP_VP ||
    Math.abs(curY - downY) > DYN_DRAG_PREWARM_CANCEL_SLOP_VP;
}

/**
 * 评估拖拽过程中的实时位移、相邻页坐标、浮标显隐、预加载与直接切换触发时机。
 */
export function evaluateDynamicSwipeDrag(
  mode: DynamicSwipeMode,
  rawX: number,
  selectedUpIdx: number,
  upCount: number,
  strideVp: number,
  upHasMore: boolean,
  loadingMoreUps: boolean
): DynamicSwipeDragEval {
  const safeX: number = Number.isFinite(rawX) ? rawX : 0;
  const safeStride: number = resolveFollowPageStrideVp(strideVp, 390);
  const absX: number = Math.abs(safeX);
  if (mode === DYN_SWIPE_SWIPER || absX < 3) {
    return {
      dragOffsetX: 0,
      dragDirection: 0,
      targetIdx: -1,
      armed: false,
      shouldCommitImmediately: false,
      commitFromDragX: 0,
      showNeighborPane: false,
      neighborOffsetX: safeStride,
      showEdgeOverlay: false,
      paneOpacity: 1,
      shouldLoadMoreUps: false,
      shouldPrefetchTarget: false
    };
  }

  const dir: number = safeX < 0 ? 1 : -1;
  const targetIdx: number = resolveDynamicSwipeTarget(selectedUpIdx, upCount, dir);
  const nearEndLoadMore: boolean = dir > 0 && upHasMore && !loadingMoreUps &&
    (targetIdx < 0 || targetIdx >= Math.max(1, upCount - 3));

  if (targetIdx < 0) {
    if (mode === DYN_SWIPE_FOLLOW) {
      return {
        dragOffsetX: 0,
        dragDirection: dir,
        targetIdx: -1,
        armed: false,
        shouldCommitImmediately: false,
        commitFromDragX: 0,
        showNeighborPane: false,
        neighborOffsetX: dir > 0 ? safeStride : -safeStride,
        showEdgeOverlay: false,
        paneOpacity: 1,
        shouldLoadMoreUps: nearEndLoadMore,
        shouldPrefetchTarget: false
      };
    }
    const rubberMax: number = mode === DYN_SWIPE_DIRECT ? 28 : 34;
    const rubberGain: number = 0.22;
    const rubber: number = Math.min(rubberMax, absX * rubberGain);
    const signedRubber: number = safeX < 0 ? -rubber : rubber;
    return {
      dragOffsetX: signedRubber,
      dragDirection: dir,
      targetIdx: -1,
      armed: false,
      shouldCommitImmediately: false,
      commitFromDragX: 0,
      showNeighborPane: false,
      neighborOffsetX: dir > 0 ? safeStride : -safeStride,
      showEdgeOverlay: Math.abs(signedRubber) >= 12,
      paneOpacity: 1,
      shouldLoadMoreUps: nearEndLoadMore,
      shouldPrefetchTarget: false
    };
  }

  if (mode === DYN_SWIPE_DIRECT) {
    const hit: boolean = absX >= directSwipeCommitThresholdVp(safeStride);
    return {
      dragOffsetX: safeX,
      dragDirection: dir,
      targetIdx: targetIdx,
      armed: false,
      shouldCommitImmediately: hit,
      commitFromDragX: Math.max(-96, Math.min(96, safeX)),
      showNeighborPane: false,
      neighborOffsetX: computeFollowNeighborOffsetX(safeX, dir, safeStride),
      showEdgeOverlay: false,
      paneOpacity: 1,
      shouldLoadMoreUps: nearEndLoadMore,
      shouldPrefetchTarget: false
    };
  }

  if (mode === DYN_SWIPE_FOLLOW) {
    const clampedAbs: number = Math.min(safeStride, absX);
    const dragX: number = safeX < 0 ? -clampedAbs : clampedAbs;
    return {
      dragOffsetX: dragX,
      dragDirection: dir,
      targetIdx: targetIdx,
      armed: false,
      shouldCommitImmediately: false,
      commitFromDragX: 0,
      showNeighborPane: true,
      neighborOffsetX: computeFollowNeighborOffsetX(dragX, dir, safeStride),
      showEdgeOverlay: false,
      paneOpacity: 1,
      shouldLoadMoreUps: nearEndLoadMore,
      shouldPrefetchTarget: true
    };
  }

  // DYN_SWIPE_DAMPED：保留原版弹性阻尼与边缘液态玻璃预览浮标
  const damped: number = absX <= 120
    ? (absX * 0.78)
    : (93.6 + Math.min(64, (absX - 120) * 0.34));
  const dragX: number = safeX < 0 ? -damped : damped;
  return {
    dragOffsetX: dragX,
    dragDirection: dir,
    targetIdx: targetIdx,
    armed: absX >= dampedSwipeCommitThresholdVp(safeStride),
    shouldCommitImmediately: false,
    commitFromDragX: 0,
    showNeighborPane: false,
    neighborOffsetX: computeFollowNeighborOffsetX(dragX, dir, safeStride),
    showEdgeOverlay: Math.abs(dragX) >= 12,
    paneOpacity: Math.max(0.74, 1 - Math.abs(dragX) / 480),
    shouldLoadMoreUps: nearEndLoadMore,
    shouldPrefetchTarget: false
  };
}

/**
 * 评估松手（或手势取消）时的切换 / 复位决策与平滑过渡时长。
 */
export function evaluateDynamicSwipeRelease(
  mode: DynamicSwipeMode,
  rawX: number,
  velocityX: number,
  curDragX: number,
  prevDir: number,
  selectedUpIdx: number,
  upCount: number,
  strideVp: number,
  cancelled: boolean
): DynamicSwipeReleaseDecision {
  const safeX: number = Number.isFinite(rawX) ? rawX : 0;
  const safeVx: number = Number.isFinite(velocityX) ? velocityX : 0;
  const safeCurDrag: number = Number.isFinite(curDragX) ? curDragX : 0;
  const safeStride: number = resolveFollowPageStrideVp(strideVp, 390);
  if (mode === DYN_SWIPE_SWIPER) {
    return {
      commit: false,
      targetIdx: -1,
      dir: 0,
      finalDragOffsetX: 0,
      snapDurationMs: 0,
      legacyFromDragX: 0,
      playHaptic: false
    };
  }
  const dir: number = safeX < -4 ? 1 : (safeX > 4 ? -1 : prevDir);
  const targetIdx: number = resolveDynamicSwipeTarget(selectedUpIdx, upCount, dir);
  const revThreshold: number = mode === DYN_SWIPE_FOLLOW ? 220 : 260;
  const reversedFlick: boolean = (dir > 0 && safeVx > revThreshold) || (dir < 0 && safeVx < -revThreshold);

  let commitDist: number = dampedSwipeCommitThresholdVp(safeStride);
  let minFlickVx: number = 300;
  let minFlickDist: number = 20;
  if (mode === DYN_SWIPE_DIRECT) {
    commitDist = directSwipeCommitThresholdVp(safeStride);
    minFlickVx = 260;
    minFlickDist = 16;
  } else if (mode === DYN_SWIPE_FOLLOW) {
    commitDist = followSwipeCommitThresholdVp(safeStride);
    minFlickVx = 160;
    minFlickDist = 12;
  }

  const distHit: boolean = Math.abs(safeX) >= commitDist && !reversedFlick;
  const sameDirFlick: boolean = (dir > 0 && safeVx <= -minFlickVx && safeX <= -minFlickDist) ||
    (dir < 0 && safeVx >= minFlickVx && safeX >= minFlickDist);
  const commit: boolean = !cancelled && targetIdx >= 0 && (distHit || sameDirFlick);

  const finalDragOffsetX: number = (mode === DYN_SWIPE_FOLLOW && commit)
    ? (dir > 0 ? -safeStride : safeStride)
    : 0;

  const remainingVp: number = Math.abs(finalDragOffsetX - safeCurDrag);
  const remFrac: number = Math.min(1, remainingVp / Math.max(120, safeStride));
  const velBoost: number = Math.min(85, Math.abs(safeVx) / 22);
  let snapDurationMs: number = 0;
  if (mode === DYN_SWIPE_FOLLOW) {
    snapDurationMs = remainingVp < 1
      ? 0
      : Math.round(Math.max(95, Math.min(200, 105 + remFrac * 95 - velBoost)));
  } else {
    snapDurationMs = Math.round(Math.max(140, Math.min(290, 155 + remFrac * 135 - velBoost)));
  }

  return {
    commit: commit,
    targetIdx: commit ? targetIdx : -1,
    dir: dir,
    finalDragOffsetX: finalDragOffsetX,
    snapDurationMs: snapDurationMs,
    legacyFromDragX: Math.max(-96, Math.min(96, safeCurDrag)),
    playHaptic: commit && shouldPlayDynamicSwipeHaptic(mode)
  };
}
