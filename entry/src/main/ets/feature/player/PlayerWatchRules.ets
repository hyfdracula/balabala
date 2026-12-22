import { Format } from '../../common/Format';
import { SegmentOption } from '../../common/SlidingSegment';

/**
 * 播放页 `@Watch` 联动规则纯函数集合：
 * `@Watch` 只负责“某个值变了就重新计算”，真正决定界面结果的判断统一收口在这里并由单测锁死，
 * 避免多个字段连锁触发时各处判断互相打架。
 */

export interface CommentCountInput {
  commentClosed: boolean;
  /** 当前已加载评论所属视频 oid（'' 表示尚未加载） */
  loadedCommentOid: string;
  currentAid: number;
  commentServerTotal: number;
  detailAid: number;
  detailReplyCount: number;
  commentsLoading: boolean;
  loadedCommentCount: number;
}

export interface PanelTabDisplayResult {
  display: SegmentOption[];
  dualRight: SegmentOption[];
}

export interface KeepScreenOnInput {
  /** 设置开关「播放时保持屏幕常亮」；缺省按 true 兼容历史调用与单测，业务端显式传入 `keepScreenOn`。 */
  keepScreenOnEnabled?: boolean;
  pageDisposed: boolean;
  pageActive: boolean;
  appBackgrounded: boolean;
  popCommitted: boolean;
  enteringPip: boolean;
  openingInAppPip: boolean;
  audioOnlyMode: boolean;
  playError: string;
  dataSaverHold: boolean;
  cellularConfirmHold: boolean;
  isPlaying: boolean;
  isBuffering: boolean;
  isFullscreen: boolean;
}

export interface LiveKeepScreenOnInput {
  keepScreenOnEnabled?: boolean;
  pageDisposed: boolean;
  pageActive: boolean;
  appBackgrounded: boolean;
  audioOnlyMode: boolean;
  isPlaying: boolean;
  isBuffering: boolean;
  isFullscreen: boolean;
}

export interface BottomFabInput {
  bottomDualColumn: boolean;
  dualRightTab: string;
  activeTab: string;
  isLive: boolean;
  compactPanelHeight: boolean;
  smartGripOn: boolean;
  introScrolled: boolean;
}

export type BottomFabKind = 'compose' | 'quick' | 'none';

export interface PanelSwipeDisableInput {
  subSheetOpen: boolean;
  anySheetOpen: boolean;
}

export interface PanelSwipeGestureRejectInput {
  subSheetOpen: boolean;
  subSheetDismissing: boolean;
  anySheetOpen: boolean;
  commentTextSelecting?: boolean;
}

export interface InfoPanelHitTestBlockInput {
  subSheetOpen: boolean;
  isFullscreen: boolean;
}

export interface SplitResizeHandleVisibleInput {
  isFullscreen: boolean;
  isWideSplit: boolean;
  heroActive: boolean;
  screenLocked: boolean;
  windowRotating: boolean;
  orientationTransitioning: boolean;
  subSheetOpen: boolean;
  /** 设置开关「左右滑动调节评论区大小」；缺省按 true 兼容单测，业务端显式传入 `playerSplitDragResizeOn`。 */
  dragResizeEnabled?: boolean;
}

export interface DualSplitResizeHandleVisibleInput {
  isFullscreen: boolean;
  isWideSplit: boolean;
  isBottomDual: boolean;
  dragResizeEnabled: boolean;
  heroActive: boolean;
  screenLocked: boolean;
  windowRotating: boolean;
  orientationTransitioning: boolean;
  subSheetOpen: boolean;
}

/**
 * 评论页签数字：只信任“属于当前视频”的数据源，切视频后绝不残留上一个视频的评论数。
 * 优先级：已加载且属于当前视频的服务端总数 > 当前视频详情里的回复数 > 当前视频已加载条数。
 */
export function playerCommentTabCount(input: CommentCountInput): number {
  if (input.commentClosed) {
    return 0;
  }
  const loadedMatchesCurrent: boolean = input.loadedCommentOid !== '' &&
    (input.currentAid <= 0 || input.loadedCommentOid === String(input.currentAid));
  if (loadedMatchesCurrent && input.commentServerTotal > 0) {
    return input.commentServerTotal;
  }
  if (input.detailAid > 0 && input.detailAid === input.currentAid && input.detailReplyCount > 0) {
    return input.detailReplyCount;
  }
  if (loadedMatchesCurrent && !input.commentsLoading && input.loadedCommentCount > 0) {
    return input.loadedCommentCount;
  }
  return 0;
}

export function playerCommentTabLabel(input: CommentCountInput): string {
  const count: number = playerCommentTabCount(input);
  return count > 0 ? ('评论 ' + Format.count(count)) : '评论';
}

/** 根据原始页签生成展示页签（评论页签带数字）与双栏右侧页签（去掉「简介」）。 */
export function playerBuildPanelTabDisplay(panelTabs: SegmentOption[], commentLabel: string): PanelTabDisplayResult {
  const display: SegmentOption[] = [];
  const dualRight: SegmentOption[] = [];
  for (let i = 0; i < panelTabs.length; i++) {
    const t: SegmentOption = panelTabs[i];
    const item: SegmentOption = t.id === 'comments' ? { id: t.id, label: commentLabel } : t;
    display.push(item);
    if (item.id !== 'intro') {
      dualRight.push(item);
    }
  }
  return { display: display, dualRight: dualRight };
}

/** 展示页签是否需要更新（只在 id 或文案真的变化时才写回，避免无意义重绘打断页签滑块动画）。 */
export function playerPanelTabDisplayChanged(
  panelTabs: SegmentOption[],
  display: SegmentOption[],
  dualRight: SegmentOption[],
  commentLabel: string
): boolean {
  let expectedDualRight: number = 0;
  for (let i = 0; i < panelTabs.length; i++) {
    if (panelTabs[i].id !== 'intro') {
      expectedDualRight += 1;
    }
  }
  if (display.length !== panelTabs.length || dualRight.length !== expectedDualRight) {
    return true;
  }
  for (let i = 0; i < panelTabs.length; i++) {
    const expectedLabel: string = panelTabs[i].id === 'comments' ? commentLabel : panelTabs[i].label;
    if (display[i].id !== panelTabs[i].id || display[i].label !== expectedLabel) {
      return true;
    }
  }
  return false;
}

/** 双栏右侧当前页签：失效时优先回落「评论」，其次第一个可用页签。 */
export function playerEffectiveDualRightTab(dualRight: SegmentOption[], current: string): string {
  for (let i = 0; i < dualRight.length; i++) {
    if (dualRight[i].id === current) {
      return current;
    }
  }
  for (let i = 0; i < dualRight.length; i++) {
    if (dualRight[i].id === 'comments') {
      return 'comments';
    }
  }
  return dualRight.length > 0 ? dualRight[0].id : 'comments';
}

export function playerTabIndexOf(tabs: SegmentOption[], id: string): number {
  for (let i = 0; i < tabs.length; i++) {
    if (tabs[i].id === id) {
      return i;
    }
  }
  return 0;
}

/**
 * 屏幕常亮：仅在用户开启常亮、页面前台可见且真正在看视频时保持；
 * 关闭常亮开关、听视频、出错、省流/流量确认拦截、退后台、进画中画、正在退出页面时一律释放，避免息屏失效耗电。
 */
export function playerShouldKeepScreenOn(input: KeepScreenOnInput): boolean {
  if (input.keepScreenOnEnabled === false) {
    return false;
  }
  if (input.pageDisposed || !input.pageActive || input.appBackgrounded || input.popCommitted ||
    input.enteringPip || input.openingInAppPip) {
    return false;
  }
  if (input.audioOnlyMode || input.playError !== '' || input.dataSaverHold || input.cellularConfirmHold) {
    return false;
  }
  return input.isPlaying || input.isBuffering || input.isFullscreen;
}

/**
 * 直播间屏幕常亮：与点播共用同一设置开关，并在切至「听直播」纯音频或退后台时自动释放常亮省电。
 */
export function liveShouldKeepScreenOn(input: LiveKeepScreenOnInput): boolean {
  if (input.keepScreenOnEnabled === false || input.pageDisposed || !input.pageActive ||
    input.appBackgrounded || input.audioOnlyMode) {
    return false;
  }
  return input.isPlaying || input.isBuffering || input.isFullscreen;
}

/**
 * 右下悬浮按钮：评论页显示「写评论」，智感握姿单手模式下简介页下滑后显示「快速去评论」；
 * 直播、面板高度局促（小外屏/半高分屏）时不显示，双栏模式不显示快速去评论。
 */
export function playerBottomFabKind(input: BottomFabInput): BottomFabKind {
  const commentsVisible: boolean = input.bottomDualColumn
    ? input.dualRightTab === 'comments'
    : input.activeTab === 'comments';
  if (commentsVisible && !input.isLive && !input.compactPanelHeight) {
    return 'compose';
  }
  if (!input.bottomDualColumn && input.activeTab !== 'comments' && !input.isLive &&
    !input.compactPanelHeight && input.smartGripOn && input.introScrolled) {
    return 'quick';
  }
  return 'none';
}

/**
 * 信息区主/双栏 Swiper 是否通过响应式 `.disableSwipe(...)` 禁用左右滑动切页：
 * 仅依赖 `@State` 布尔开关（严禁混入非 `@State` 退场标记，避免退场结束后未触发重绘而永久锁死滑切）。
 */
export function playerShouldDisablePanelSwipe(input: PanelSwipeDisableInput): boolean {
  return input.subSheetOpen || input.anySheetOpen;
}

/**
 * 信息区 Swiper 手势裁判回调（`onGestureRecognizerJudgeBegin`）是否拒绝内置横向拖动手势：
 * 实时回调在每次触摸触发，可安全叠加非 `@State` 的 `subSheetDismissing`，覆盖楼中楼退场过渡帧。
 */
export function playerShouldRejectPanelSwipeGesture(input: PanelSwipeGestureRejectInput): boolean {
  return input.subSheetOpen || input.subSheetDismissing || input.anySheetOpen || input.commentTextSelecting === true;
}

/**
 * 信息区整棵子树是否应设置 `HitTestMode.BLOCK_DESCENDANTS` 屏蔽穿透触控：
 * 非全屏楼中楼半模态启用 `enableOutsideInteractive = true` 以保留上方/左侧视频交互，
 * 鸿蒙 API 26 下 `SheetWrapper` 为 `HitTestMode.Transparent`，会将楼中楼区域内的未消费手势透传至底层信息区；
 * 仅依赖 `@State` 开关阻断信息区后代触控，可彻底杜绝横向 Swiper 与底层评论列表穿透，同时保留同级视频舞台完整可操作。
 */
export function playerShouldBlockInfoPanelHitTest(input: InfoPanelHitTestBlockInput): boolean {
  if (input.isFullscreen) {
    return false;
  }
  return input.subSheetOpen;
}

/**
 * 大屏左右分栏分隔手柄是否应渲染（统一供点播与直播复用）：
 * - 受设置开关 `dragResizeEnabled` 控制（关闭时回退原有静态 0.5vp 分割线）；
 * - 仅在非全屏宽屏分栏、非转场/非锁屏/非旋转期显示；
 * - 宽屏打开楼中楼侧边抽屉（`subSheetOpen`）时自动让位，避免 28vp 跨缝热区与 `SheetType.SIDE` 左缘重叠冲突。
 */
export function playerShouldShowSplitResizeHandle(input: SplitResizeHandleVisibleInput): boolean {
  if (input.dragResizeEnabled === false) {
    return false;
  }
  return !input.isFullscreen &&
    input.isWideSplit &&
    !input.heroActive &&
    !input.screenLocked &&
    !input.windowRotating &&
    !input.orientationTransitioning &&
    !input.subSheetOpen;
}

/**
 * 折叠屏/大屏下方双栏（左简介/右评论）分隔手柄是否应渲染：
 * - 严格受设置开关 `dragResizeEnabled` 控制（默认关闭保持原有静态分栏）；
 * - 与左右分栏互斥（`!isWideSplit && isBottomDual`），转场/锁屏/旋转/楼中楼打开期间自动让位。
 */
export function playerShouldShowDualSplitResizeHandle(input: DualSplitResizeHandleVisibleInput): boolean {
  return input.dragResizeEnabled &&
    !input.isFullscreen &&
    !input.isWideSplit &&
    input.isBottomDual &&
    !input.heroActive &&
    !input.screenLocked &&
    !input.windowRotating &&
    !input.orientationTransitioning &&
    !input.subSheetOpen;
}

/**
 * 楼中楼半模态退场兜底超时（ms）：
 * 实测 HarmonyOS API 26 bindSheet 弹簧退场拖尾至 onDisappear 可达 650~1050ms，
 * 1400ms 既能在极端系统漏发 onDisappear 时自动解锁，又绝不抢跑撞车导致新旧弹窗代次冲突。
 */
export const PLAYER_SUB_SHEET_DISMISS_FALLBACK_MS: number = 1400;

/** 评论区单次触控位移超过该阈值（vp）即判定为滑动/拖拽，拦截 Swiper 拒滑后退化触发的 .onClick() */
export const PLAYER_COMMENT_TAP_SLOP_VP: number = 12;

/** 单次触控 Up -> .onClick() 的异步派发拦截窗（ms，实测 2~10ms；下一次 Down 立即清零不拖慢正常连点） */
export const PLAYER_COMMENT_TOUCH_GUARD_MS: number = 180;

/** 评论区触控与楼中楼退场防误触守卫状态（纯数据对象，零 SDK 依赖，可单测） */
export interface PlayerCommentSubReplyTapGuard {
  startX: number;
  startY: number;
  moved: boolean;
  startedWhileSubActiveOrDismissing: boolean;
  lastDragUpAt: number;
  lastSubDismissTouchUpAt: number;
}

export function createPlayerCommentSubReplyTapGuard(): PlayerCommentSubReplyTapGuard {
  return {
    startX: 0,
    startY: 0,
    moved: false,
    startedWhileSubActiveOrDismissing: false,
    lastDragUpAt: 0,
    lastSubDismissTouchUpAt: 0
  };
}

export function resetPlayerCommentSubReplyTapGuard(guard: PlayerCommentSubReplyTapGuard): void {
  guard.startX = 0;
  guard.startY = 0;
  guard.moved = false;
  guard.startedWhileSubActiveOrDismissing = false;
  guard.lastDragUpAt = 0;
  guard.lastSubDismissTouchUpAt = 0;
}

export function playerIsCommentTouchDrag(startX: number, startY: number, x: number, y: number): boolean {
  const dx: number = Math.abs(x - startX);
  const dy: number = Math.abs(y - startY);
  return dx >= PLAYER_COMMENT_TAP_SLOP_VP || dy >= PLAYER_COMMENT_TAP_SLOP_VP;
}

export function recordPlayerCommentTouchDown(
  guard: PlayerCommentSubReplyTapGuard,
  x: number,
  y: number,
  subSheetOpenOrDismissing: boolean
): void {
  guard.startX = x;
  guard.startY = y;
  guard.moved = false;
  guard.startedWhileSubActiveOrDismissing = subSheetOpenOrDismissing;
  guard.lastDragUpAt = 0;
  guard.lastSubDismissTouchUpAt = 0;
}

export function recordPlayerCommentTouchMove(
  guard: PlayerCommentSubReplyTapGuard,
  x: number,
  y: number
): void {
  if (!guard.moved && playerIsCommentTouchDrag(guard.startX, guard.startY, x, y)) {
    guard.moved = true;
  }
}

export function recordPlayerCommentTouchEnd(
  guard: PlayerCommentSubReplyTapGuard,
  x: number,
  y: number,
  nowMs: number
): void {
  const dragged: boolean = guard.moved || playerIsCommentTouchDrag(guard.startX, guard.startY, x, y);
  if (dragged) {
    guard.lastDragUpAt = nowMs;
  }
  if (guard.startedWhileSubActiveOrDismissing) {
    guard.lastSubDismissTouchUpAt = nowMs;
  }
  guard.moved = false;
  guard.startedWhileSubActiveOrDismissing = false;
}

/**
 * 评论区卡片/回复入口点击是否应忽略拉起楼中楼：
 * - 楼中楼退场动画未结束（`subSheetDismissing`）期间直接忽略，绝不排队滞后重弹；
 * - 触控起点落在楼中楼仍打开/退场阶段、抬手恰好跨过 `onDisappear` 时同样忽略，杜绝尾帧竞态；
 * - 本次触控发生明显位移（>=12vp）时忽略，彻底防止横滑被 Swiper 拒绝后退化为底层 `.onClick()` 误弹详情。
 */
export function playerShouldIgnoreCommentSubReplyOpen(
  guard: PlayerCommentSubReplyTapGuard,
  subSheetDismissing: boolean,
  nowMs: number
): boolean {
  if (subSheetDismissing) {
    return true;
  }
  if (guard.startedWhileSubActiveOrDismissing || guard.moved) {
    return true;
  }
  if (guard.lastSubDismissTouchUpAt > 0 && (nowMs - guard.lastSubDismissTouchUpAt) < PLAYER_COMMENT_TOUCH_GUARD_MS) {
    return true;
  }
  if (guard.lastDragUpAt > 0 && (nowMs - guard.lastDragUpAt) < PLAYER_COMMENT_TOUCH_GUARD_MS) {
    return true;
  }
  return false;
}
