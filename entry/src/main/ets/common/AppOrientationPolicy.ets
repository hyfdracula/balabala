/**
 * 非播放页与竖屏播放页锁定竖屏（禁用自动旋转）纯逻辑策略引擎（零 HarmonyOS SDK 依赖，支持 Node 回归单测）：
 *
 * 根因与架构设计（#832）：
 * 1. `module.json5` 主窗口默认声明 `orientation: "auto_rotation_restricted"`，且 `SafeArea` 此前始终以
 *    `AUTO_ROTATION_UNSPECIFIED` 作为非播放页基线方向；同时 `StoryPage`（竖屏连刷）虽登记了
 *    `playerOrientationTokens`，却从未下发竖屏方向策略，导致系统开启自动旋转时，首页/动态/设置等
 *    非播放页与 Story 竖屏视频播放页均会随手持倾斜自动横屏；
 * 2. 普通播放页/直播间在首帧视频宽高尚未返回（`0x0` / `16x9` 占位尺寸）时调用 `syncPlayerAutoRotatePolicy`，
 *    会误判为横屏视频而提前解除竖屏锁，导致竖屏视频冷启或切换瞬间出现短暂横屏闪烁；
 * 3. 从横屏全屏退出回到首页/UP 空间/设置页等非播放页时，`playerShouldPreserveLandscapeOnPageExit`
 *    与全屏跳转分支此前未感知非播放页锁定竖屏偏好，可能把非播放页滞留在横屏；
 * 4. 本模块统一裁决非播放页与 Story 竖屏页的基线窗口方向（直板机/折叠外屏/窄屏生效，平板/展开大屏/
 *    2in1/车机/悬浮窗/分屏自动豁免保持自由旋转），并提供待元数据占位竖屏保持、退出全屏防滞留横屏
 *    及统一设置文案。默认关闭以严格遵循新旧体验并存原则。
 */

export const LOCK_NON_PLAYER_PORTRAIT_DEFAULT: boolean = false;

export type AppBaselineOrientationKind = 'auto_rotation' | 'portrait';

export interface NonPlayerOrientationInput {
  lockNonPlayerPortrait: boolean;
  isLargeScreen: boolean;
  isMultiWindow: boolean;
}

export function normalizeLockNonPlayerPortrait(raw: Object | boolean | undefined | null): boolean {
  if (typeof raw === 'boolean') {
    return raw;
  }
  return LOCK_NON_PLAYER_PORTRAIT_DEFAULT;
}

/**
 * 裁决非播放页与 Story 竖屏连刷页的窗口方向基线：
 * - 平板、折叠屏展开大屏、2in1、车机大屏及悬浮窗/分屏/自由多窗恒定保持受控自由旋转；
 * - 直板手机与折叠屏外屏/窄屏在开启开关后锁定竖屏（`PORTRAIT`），关闭则恢复默认受控自动旋转。
 */
export function resolveNonPlayerOrientationKind(input: NonPlayerOrientationInput): AppBaselineOrientationKind {
  if (input.isLargeScreen || input.isMultiWindow) {
    return 'auto_rotation';
  }
  return input.lockNonPlayerPortrait ? 'portrait' : 'auto_rotation';
}

/** 判定视频尺寸是否为冷启/切视频占位值（尚未拿到真实宽高，避免把竖屏视频误当 16:9 横屏提前解锁旋转）。 */
export function isVideoDimsPlaceholder(videoW: number, videoH: number): boolean {
  if (!Number.isFinite(videoW) || !Number.isFinite(videoH)) {
    return true;
  }
  return videoW <= 16 || videoH <= 16;
}

/**
 * 判定普通播放页/直播间在同步窗口旋转策略时是否应按「竖屏锁定」处理：
 * - 已明确为竖屏视频/竖屏直播时恒返回 true；
 * - 开启「非播放页与竖屏播放锁定竖屏」且当前非全屏、视频真实宽高尚未落定（0x0 / 16x9 占位）时，
 *   暂保竖屏直至真实尺寸到达，彻底消除从竖屏页进入竖屏视频前的短暂横屏闪烁；
 * - 真实横屏尺寸到达后或已处于横屏全屏切换分集时立即放行横屏旋转自动全屏；
 * - 开关关闭时严格退回原有 `isPortraitVideo` 行为，零副作用。
 */
export function shouldHoldPortraitForPlayerRotationPolicy(
  lockNonPlayerPortrait: boolean,
  isPortraitVideo: boolean,
  isFullscreen: boolean,
  videoW: number,
  videoH: number
): boolean {
  if (isPortraitVideo) {
    return true;
  }
  if (!lockNonPlayerPortrait || isFullscreen) {
    return false;
  }
  return isVideoDimsPlaceholder(videoW, videoH);
}

/**
 * 判定当前窗口是否应由「非播放页 / Story 基线方向策略」托管：
 * 仅当不存在活跃的点播/直播播放页作用域且未处于全屏态时生效，避免覆盖播放页的横屏全屏或重力旋屏策略。
 */
export function shouldReconcileNonPlayerOrientation(
  activeVideoPlayerScopes: number,
  fullscreenActive: boolean
): boolean {
  return activeVideoPlayerScopes <= 0 && !fullscreenActive;
}

/**
 * 判定从全屏退出并跳转非播放页（返回首页/动态/UP 空间/设置/登录/转听音乐）时，
 * 是否允许 `setFullscreenPlayer(false, ...)` 恢复自动旋转方向（`USER_ROTATION_PORTRAIT`）；
 * 若已开启非播放页锁定竖屏，返回 false 使窗口一步到位落回 `PORTRAIT`，杜绝短暂自由旋转或滞留横屏。
 */
export function shouldAllowAutoRotateOnExitToNonPlayer(
  lockNonPlayerPortrait: boolean,
  baseRestoreAutoRotate: boolean
): boolean {
  if (lockNonPlayerPortrait) {
    return false;
  }
  return baseRestoreAutoRotate;
}

/**
 * 判定从 Story 横屏全屏退回 Story 竖屏连刷时，是否允许恢复自动旋转：
 * 开启锁定竖屏后直接落回 `PORTRAIT`，防止退回 Story 瞬间受系统倾斜影响再次横转。
 */
export function shouldAllowAutoRotateOnReturnToStory(
  lockNonPlayerPortrait: boolean,
  autoRotatePlayer: boolean
): boolean {
  if (lockNonPlayerPortrait) {
    return false;
  }
  return autoRotatePlayer;
}

export function formatLockNonPlayerPortraitTitle(): string {
  return '非播放页与竖屏播放锁定竖屏';
}

export function formatLockNonPlayerPortraitSubtitle(compact: boolean): string {
  if (compact) {
    return '开启后首页、动态、设置等非播放页与 Story/竖屏视频播放页不随设备自动旋转（横屏视频仍可旋转或点全屏观看；大屏/多窗不受影响）';
  }
  return '开启后首页、动态、我的、搜索、设置等非播放页，以及 Story 竖屏连刷与竖屏视频播放页保持竖屏不自动旋转；播放横屏视频仍受下方「横屏视频旋转自动全屏」与手动全屏控制（平板、折叠屏展开态、车机与多窗保持自由旋转）';
}

export function formatLockNonPlayerPortraitStatusLabel(enabled: boolean): string {
  return enabled ? '已锁定' : '跟随系统';
}

export function formatLockNonPlayerPortraitToast(enabled: boolean): string {
  return enabled
    ? '已锁定非播放页与竖屏播放页为竖屏（横屏视频仍可全屏观看）'
    : '已恢复非播放页与竖屏播放页跟随系统自动旋转';
}
