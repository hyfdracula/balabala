/**
 * 播放页隐藏顶部状态栏策略与系统栏分层显隐规则（纯逻辑模块，零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 默认关闭（`false`），100% 保持老用户既有顶部黑色状态栏占位与正常系统状态栏展示；
 * - 开启后在点播与直播播放页非全屏前台态下，仅隐藏顶部系统状态栏（`status`）、保留底部导航手势条（`navigationIndicator`），
 *   将视频舞台顶格贴边以释放 `topInset`（通常 36~40vp）给下方评论区，在短屏与折叠屏上显示更多评论；
 * - 进入全屏或 Story 纯净沉浸时自动升级为双栏全藏，退出播放页 / 切后台 / 转小窗 / 弹子页覆盖时自动恢复系统状态栏。
 */

export const PLAYER_HIDE_STATUS_BAR_DEFAULT: boolean = false;

/** 非全屏隐藏顶部状态栏时顶部控制栏的安全内边距（vp，避让屏幕左上/右上物理大圆角防裁切） */
export const PLAYER_HIDDEN_BAR_TOP_CTRL_PAD_VP: number = 12;

export interface SystemBarVisibilityState {
  hideStatusBar: boolean;
  hideNavigationIndicator: boolean;
  anyBarHidden: boolean;
}

export interface SafeTopInsetInput {
  statusBarHidden: boolean;
  sysTopVp: number;
  cutoutTopVp: number;
  prevTopInset?: number;
  prevSysStatusBarVp?: number;
  isMultiWindow?: boolean;
}

export interface SafeTopInsetResult {
  topInsetVp: number;
  sysStatusBarVp: number;
  /** 本次是否采到了真实有效的系统顶部状态栏避让高度（sysTopVp > 0），用于区分实测更新与恢复过渡态保底 */
  hasValidSysTop: boolean;
}

export interface PlayerStatusBarScopeInput {
  settingEnabled: boolean;
  pageActive: boolean;
  pageDisposed: boolean;
  popCommitted: boolean;
  appBackgrounded: boolean;
  enteringPip: boolean;
  openingInAppPip: boolean;
  exitingToMiniWindow: boolean;
}

/**
 * 解析当前窗口双层系统栏（顶部状态栏 vs 底部手势导航指示条）显隐状态：
 * - `fullscreenActive` 或 `immersiveTokenCount > 0`：全屏播放或 Story 纯净沉浸，同时隐藏顶部状态栏与底部手势条；
 * - 仅 `statusBarOnlyTokenCount > 0`：播放页非全屏「隐藏顶部状态栏」，仅隐藏顶部状态栏，保留底部手势条；
 * - 全部未激活：双栏均正常显示。
 */
export function resolveSystemBarVisibility(
  fullscreenActive: boolean,
  immersiveTokenCount: number,
  statusBarOnlyTokenCount: number
): SystemBarVisibilityState {
  const fullOrImmersive: boolean = fullscreenActive === true ||
    (Number.isFinite(immersiveTokenCount) && immersiveTokenCount > 0);
  const statusOnly: boolean = Number.isFinite(statusBarOnlyTokenCount) && statusBarOnlyTokenCount > 0;
  const hideStatusBar: boolean = fullOrImmersive || statusOnly;
  const hideNavigationIndicator: boolean = fullOrImmersive;
  return {
    hideStatusBar: hideStatusBar,
    hideNavigationIndicator: hideNavigationIndicator,
    anyBarHidden: hideStatusBar || hideNavigationIndicator
  };
}

/**
 * 解析窗口系统栏恢复瞬间的顶部安全区高度（vp）：
 * - 当顶部状态栏仍处于隐藏态或原始读数无效时沿用 `safePrevTopVp`；
 * - 退出全屏/纯净沉浸/播放页隐藏状态栏瞬间，系统 `TYPE_SYSTEM` 状态栏避让高度可能短暂仍为 0，
 *   而挖孔 `TYPE_CUTOUT` 上沿高度（如 36vp）低于真实状态栏高度（如 44~48vp）；
 *   非多窗下若 `sysTopPx <= 0 && cutTopPx > 0`，保留 `Math.max(safePrevTopVp, clampedRaw)`，
 *   彻底消除退纯净/恢复状态栏瞬间 `topInset` 先缩后弹导致的顶栏与画面上下抖动。
 */
export function resolveRestoredTopInsetVp(
  statusHiddenNow: boolean,
  sysTopPx: number,
  cutTopPx: number,
  rawTopVp: number,
  safePrevTopVp: number,
  isMultiWindow: boolean
): number {
  const safePrev: number = Number.isFinite(safePrevTopVp) && safePrevTopVp >= 20 && safePrevTopVp <= 76
    ? Math.ceil(safePrevTopVp)
    : 40;
  if (statusHiddenNow || !Number.isFinite(rawTopVp) || rawTopVp <= 0) {
    return safePrev;
  }
  const clampedRaw: number = Math.min(76, Math.max(20, Math.ceil(rawTopVp)));
  if (!isMultiWindow && (!Number.isFinite(sysTopPx) || sysTopPx <= 0) && Number.isFinite(cutTopPx) && cutTopPx > 0) {
    return Math.max(safePrev, clampedRaw);
  }
  return clampedRaw;
}

/**
 * 依据当前窗口系统状态栏避让高度（TYPE_SYSTEM）与物理挖孔高度（TYPE_CUTOUT）解析稳定的顶部安全区：
 * - 状态栏主动隐藏期间：严格沿用上一次有效值，不响应 0 高度或挖孔回退；
 * - 退出隐藏状态栏 / 全屏 / 纯净沉浸后的异步恢复窗口内：HarmonyOS 的 `setSpecificSystemBarEnabled('status', true)`
 *   Promise 会早于 SceneBoard 推送恢复后的 `TYPE_SYSTEM` 避让区返回，此时 `sysTopVp === 0` 但物理摄像头挖孔
 *   `cutoutTopVp > 0`（且通常比完整状态栏矮 2~8vp）。若此时直接用 `max(0, cutoutTopVp)` 写回 `topInset`，
 *   会导致首页顶栏与卡片列表先上移数 vp，待 `avoidAreaChange(TYPE_SYSTEM)` 抵达后又跳回原位，产生肉眼可见的上下抖动。
 * - 仅当 `sysTopVp > 0` 时才采信 `max(sysTopVp, cutoutTopVp)` 并允许向下收敛与持久化；
 *   当 `sysTopVp <= 0` 时绝不因裸挖孔高度拉低 `topInset`，仅在新屏幕挖孔确实高于既往值时向上兜底避让。
 */
export function resolveSafeTopInsets(input: SafeTopInsetInput): SafeTopInsetResult {
  const hasPrevTop: boolean = input.prevTopInset !== undefined &&
    Number.isFinite(input.prevTopInset) &&
    input.prevTopInset >= 20 &&
    input.prevTopInset <= 76;
  const safePrevTop: number = hasPrevTop ? Math.ceil(input.prevTopInset as number) : 40;

  const hasPrevSysBar: boolean = input.prevSysStatusBarVp !== undefined &&
    Number.isFinite(input.prevSysStatusBarVp) &&
    input.prevSysStatusBarVp >= 24 &&
    input.prevSysStatusBarVp <= 56;
  const safePrevSysBar: number = hasPrevSysBar
    ? Math.ceil(input.prevSysStatusBarVp as number)
    : Math.min(54, Math.max(24, safePrevTop));

  if (input.statusBarHidden === true) {
    return {
      topInsetVp: safePrevTop,
      sysStatusBarVp: safePrevSysBar,
      hasValidSysTop: false
    };
  }

  const safeSysTop: number = Number.isFinite(input.sysTopVp) && input.sysTopVp > 0
    ? Math.ceil(input.sysTopVp)
    : 0;
  const safeCutTop: number = Number.isFinite(input.cutoutTopVp) && input.cutoutTopVp > 0
    ? Math.ceil(input.cutoutTopVp)
    : 0;

  if (safeSysTop > 0) {
    const topVp: number = Math.min(76, Math.max(20, Math.max(safeSysTop, safeCutTop)));
    const sysBarVp: number = Math.min(56, Math.max(24, safeSysTop));
    return {
      topInsetVp: topVp,
      sysStatusBarVp: sysBarVp,
      hasValidSysTop: true
    };
  }

  const guardedTop: number = resolveRestoredTopInsetVp(
    false,
    safeSysTop,
    safeCutTop,
    Math.max(safeSysTop, safeCutTop),
    safePrevTop,
    input.isMultiWindow === true
  );
  return {
    topInsetVp: guardedTop,
    sysStatusBarVp: safePrevSysBar,
    hasValidSysTop: false
  };
}

/**
 * 判定播放页（点播 / 直播）当前生命周期是否应持有「仅隐藏顶部状态栏」作用域令牌：
 * 仅在开关已开启、页面处于活跃栈顶前台、且未处于退场/销毁/转画中画/转应用内小窗时返回 `true`。
 */
export function shouldHidePlayerStatusBarScope(input: PlayerStatusBarScopeInput): boolean {
  return input.settingEnabled === true &&
    input.pageActive === true &&
    !input.pageDisposed &&
    !input.popCommitted &&
    !input.appBackgrounded &&
    !input.enteringPip &&
    !input.openingInAppPip &&
    !input.exitingToMiniWindow;
}

export function formatPlayerHideStatusBarStatusLabel(enabled: boolean): string {
  return enabled ? '已开启' : '关闭（默认）';
}

export function formatPlayerHideStatusBarSubtitle(simpleMode: boolean): string {
  if (simpleMode) {
    return '非全屏看视频与直播时隐藏顶部状态栏（保留底部手势条），腾出高度显示更多评论（默认关闭）';
  }
  return '非全屏播放视频与直播时隐藏顶部状态栏并将画面顶格上移，保留底部手势条，在短屏与折叠屏显示更多评论（默认关闭）';
}

export function formatPlayerHideStatusBarToast(nextOn: boolean, immediate: boolean): string {
  if (nextOn) {
    return immediate
      ? '已隐藏播放页顶部状态栏，评论区可显示更多内容'
      : '已开启播放页隐藏顶部状态栏，进入播放页后评论区将显示更多内容';
  }
  return immediate
    ? '已恢复播放页顶部状态栏'
    : '已关闭播放页隐藏顶部状态栏，恢复默认顶部状态栏展示';
}
