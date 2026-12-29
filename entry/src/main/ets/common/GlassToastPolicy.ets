import { normalizeDockBottomOffset } from './DockConfig';

const TOAST_ANIM_SPEED_ELEGANT: string = 'elegant';
const TOAST_ANIM_SPEED_FAST: string = 'fast';

/**
 * 顶层液态玻璃悬浮 Toast 展示策略与状态机（纯逻辑，零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 通过非聚焦、非触控独立子窗（createSubWindow + setWindowFocusable(false) + setWindowTouchable(false) +
 *   setFollowParentWindowLayoutEnabled(true)）挂载液态玻璃胶囊：
 *   1. 子窗层级在 WindowManager/Rosen 层天然高于主窗口内所有 bindSheet（楼中楼/评论抽屉/分享等）、
 *      bindContentCover（大图/音频/预览）与主窗弹窗；
 *   2. 彻底规避 openCustomDialog(showInSubWindow: true) 在 API 26 下即使 focusable:false 仍由 AceSubWindow
 *      消费 OnBackPressed 返回键、并设置 84vp 全宽触控热区（hot area）的框架限制；
 *   3. 退场动画播完后立刻 destroyWindow 销毁子窗，空闲态零窗口残留，满足 PasteButton 安全控件反遮挡校验；
 * - 严格隔离快速连发、退场动画期间抢占续显、原生销毁在途排队重开、以及 Toast.dismiss() 异步竞态；
 * - 任意环境异常（windowStage 未就绪 / 系统子窗受限）自动降级至主窗口内联兜底渲染，确保提示永不静默丢失。
 */

export const GLASS_TOAST_DEFAULT_DURATION_MS: number = 1800;
export const GLASS_TOAST_MIN_DURATION_MS: number = 400;
export const GLASS_TOAST_EXIT_BASE_MS: number = 150;
export const GLASS_TOAST_EXIT_PAD_MS: number = 90;
export const GLASS_TOAST_SUBWINDOW_ZLEVEL: number = 10000;
export const GLASS_TOAST_CONTAINER_HEIGHT_VP: number = 84;
export const GLASS_TOAST_SIDE_RAIL_BOTTOM_PAD_VP: number = 28;
export const GLASS_TOAST_DOCK_BOTTOM_PAD_VP: number = 96;
export const GLASS_TOAST_KEYBOARD_CLEARANCE_VP: number = 24;
/** 导航/一镜到底转场窗口内延后冷创建顶层 Toast 子窗的最大等待上限（ms），杜绝转场中段 setUIContent 冻结主线程 */
export const GLASS_TOAST_TRANSITION_DEFER_MAX_MS: number = 900;
/** 转场落定后错峰让出 48ms，避开同帧 NavDestination.aboutToDisappear 与 XComponent 销毁竞争 */
export const GLASS_TOAST_POST_SETTLE_YIELD_MS: number = 48;

/**
 * 判定冷启动顶层 Toast 子窗（createSubWindow + setUIContent）是否应等待当前转场落稳后再弹出：
 * - 若当前尚无已存活子窗，且导航/一镜到底高优动画正在进行（例如返回首页自动切后台听视频瞬间弹出提示），
 *   等待动画落位再创建子窗可消除 ~180ms 的子窗前端创建卡顿，同时让提示在首页落定后完整展示。
 */
export function shouldDeferGlassToastSubWindowForTransition(
  transitionPriorityActive: boolean,
  navTransitionInFlight: boolean,
  hasActiveSubWindow: boolean
): boolean {
  if (hasActiveSubWindow) {
    return false;
  }
  return transitionPriorityActive || navTransitionInFlight;
}

export type GlassToastOverlayPhase =
  | 'closed'
  | 'opening'
  | 'open'
  | 'closing_anim'
  | 'closing_native';

export type GlassToastOverlayAction =
  | 'noop'
  | 'open_new'
  | 'refresh_open'
  | 'cancel_exit_and_refresh'
  | 'queue_reopen'
  | 'begin_exit_anim'
  | 'close_native'
  | 'fallback_inline';

export interface GlassToastOverlayState {
  phase: GlassToastOverlayPhase;
  sessionGen: number;
  activeSeq: number;
  reopenPending: boolean;
  fallbackInline: boolean;
}

export function createGlassToastOverlayState(): GlassToastOverlayState {
  return {
    phase: 'closed',
    sessionGen: 0,
    activeSeq: 0,
    reopenPending: false,
    fallbackInline: false
  };
}

export function normalizeGlassToastDurationMs(raw: number | undefined | null): number {
  if (typeof raw === 'number' && Number.isFinite(raw) && raw > GLASS_TOAST_MIN_DURATION_MS) {
    return Math.round(raw);
  }
  return GLASS_TOAST_DEFAULT_DURATION_MS;
}

/** 按全局三档动效速度换算退场落稳等待时长，防止子窗在渐隐尾帧未播完前被提前销毁造成闪切。 */
export function resolveGlassToastExitSettleMs(animationSpeed: string | undefined | null): number {
  let factor: number = 1.0;
  if (animationSpeed === TOAST_ANIM_SPEED_ELEGANT) {
    factor = 1.70;
  } else if (animationSpeed === TOAST_ANIM_SPEED_FAST) {
    factor = 0.52;
  }
  const exitDur: number = Math.max(40, Math.round(GLASS_TOAST_EXIT_BASE_MS * factor));
  return exitDur + GLASS_TOAST_EXIT_PAD_MS;
}

/** 计算与主窗口全屏坐标系一致的底部避让距离（兼容平板侧边导航栏、自定义悬浮底栏偏移与软键盘抬升）。 */
export function resolveGlassToastBottomOffsetVp(
  bottomInset: number,
  dockBottomOffsetVp: number,
  sideRailActive: boolean,
  keyboardHeightVp: number = 0
): number {
  const safeInset: number = Number.isFinite(bottomInset) && bottomInset > 0 ? bottomInset : 0;
  const baseOffset: number = sideRailActive
    ? (safeInset + GLASS_TOAST_SIDE_RAIL_BOTTOM_PAD_VP)
    : (safeInset + GLASS_TOAST_DOCK_BOTTOM_PAD_VP + Math.max(0, normalizeDockBottomOffset(dockBottomOffsetVp)));
  const safeKb: number = Number.isFinite(keyboardHeightVp) && keyboardHeightVp > 0 ? Math.ceil(keyboardHeightVp) : 0;
  if (safeKb > 0) {
    return Math.max(baseOffset, safeKb + GLASS_TOAST_KEYBOARD_CLEARANCE_VP);
  }
  return baseOffset;
}

/** 收到新的 Toast 请求或显式清空（Toast.dismiss）时的状态转移。 */
export function onGlassToastRequest(
  state: GlassToastOverlayState,
  seq: number,
  text: string
): GlassToastOverlayAction {
  const cleanText: string = typeof text === 'string' ? text : '';
  if (seq <= 0 || cleanText === '') {
    state.reopenPending = false;
    state.activeSeq = 0;
    if (state.phase === 'closed') {
      state.fallbackInline = false;
      return 'noop';
    }
    if (state.phase === 'open') {
      state.phase = 'closing_anim';
      return 'begin_exit_anim';
    }
    return 'noop';
  }

  state.activeSeq = seq;
  state.fallbackInline = false;
  if (state.phase === 'closed') {
    state.sessionGen += 1;
    state.phase = 'opening';
    state.reopenPending = false;
    return 'open_new';
  }
  if (state.phase === 'opening' || state.phase === 'open') {
    state.reopenPending = false;
    return 'refresh_open';
  }
  if (state.phase === 'closing_anim') {
    state.phase = 'open';
    state.reopenPending = false;
    return 'cancel_exit_and_refresh';
  }
  state.reopenPending = true;
  return 'queue_reopen';
}

/** 子窗创建并展示完成后的回执处理（覆盖在途被 dismiss 或过期会话的场景）。 */
export function onGlassToastOpenResolved(
  state: GlassToastOverlayState,
  gen: number
): GlassToastOverlayAction {
  if (gen !== state.sessionGen || state.phase !== 'opening') {
    return 'close_native';
  }
  if (state.activeSeq <= 0) {
    state.phase = 'closing_native';
    return 'close_native';
  }
  state.phase = 'open';
  return 'noop';
}

/** 子窗创建/加载失败时的降级回执处理。 */
export function onGlassToastOpenFailed(
  state: GlassToastOverlayState,
  gen: number
): GlassToastOverlayAction {
  if (gen !== state.sessionGen) {
    return 'noop';
  }
  state.phase = 'closed';
  state.reopenPending = false;
  if (state.activeSeq > 0) {
    state.fallbackInline = true;
    return 'fallback_inline';
  }
  return 'noop';
}

/** 展示时长到期回调：仅匹配当前最新 seq 才开始退场，避免旧定时器误关新提示。 */
export function onGlassToastHideTimeout(
  state: GlassToastOverlayState,
  seq: number
): GlassToastOverlayAction {
  if (seq <= 0 || seq !== state.activeSeq) {
    return 'noop';
  }
  state.activeSeq = 0;
  if (state.phase === 'open') {
    state.phase = 'closing_anim';
    return 'begin_exit_anim';
  }
  return 'noop';
}

/** 退场动画落稳后触发原生 destroyWindow 销毁子窗。 */
export function onGlassToastExitAnimFinished(
  state: GlassToastOverlayState,
  gen: number
): GlassToastOverlayAction {
  if (gen !== state.sessionGen || state.phase !== 'closing_anim') {
    return 'noop';
  }
  state.phase = 'closing_native';
  return 'close_native';
}

/** 原生 destroyWindow 完成后的收尾：若销毁期间有新提示排队，则立即重开新会话。 */
export function onGlassToastCloseFinished(
  state: GlassToastOverlayState,
  gen: number
): GlassToastOverlayAction {
  if (gen !== state.sessionGen) {
    return 'noop';
  }
  state.phase = 'closed';
  if (state.reopenPending && state.activeSeq > 0) {
    state.reopenPending = false;
    state.sessionGen += 1;
    state.phase = 'opening';
    return 'open_new';
  }
  state.reopenPending = false;
  return 'noop';
}

/** 宿主或 WindowStage 销毁时复位状态机，推进代次屏蔽全部在途异步回调。 */
export function resetGlassToastOverlayState(state: GlassToastOverlayState): void {
  state.sessionGen += 1;
  state.phase = 'closed';
  state.activeSeq = 0;
  state.reopenPending = false;
  state.fallbackInline = false;
}
