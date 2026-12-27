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
