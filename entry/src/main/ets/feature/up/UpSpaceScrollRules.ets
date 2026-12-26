/**
 * UP 主空间页滚动归顶与吸顶状态纯逻辑规则（零 SDK 依赖，供 UpSpacePage 与 Node 回归单测共用）。
 *
 * 背景与鸿蒙 ArkUI 边界契约：
 * - UpSpacePage 的 4 个分栏 List（视频 / 动态 / 专栏 / 合集·系列）均通过 `contentStartOffset`
 *   预留顶部空间（开启主页光感效果时约 147vp，用于避让资料卡底部与悬浮分栏条；关闭时为 2vp）。
 * - 在 HarmonyOS ArkUI 中，带正数 `contentStartOffset` 的 `List` 调用
 *   `scroller.scrollTo({ xOffset: 0, yOffset: 0 })` 会将目标偏移钳制到 >= 0（对齐 List 视口 y=0
 *   而非 `contentStartOffset`），从而把列表内容向上推进一个 `contentStartOffset` 距离，
 *   表现为“未滑动却已下滑一截、首卡钻入资料卡与分栏条背后”。
 * - 归顶必须统一使用 `scroller.scrollEdge(Edge.Top)`，回正到包含 `contentStartOffset` 的真实顶部边界。
 */

export const UP_SPACE_DEFAULT_PROFILE_H_VP: number = 160;
export const UP_SPACE_DEFAULT_TAB_BAR_H_VP: number = 47;
export const UP_SPACE_NON_IMMERSIVE_TOP_PAD_VP: number = 2;
export const UP_SPACE_IMMERSIVE_TAB_GAP_VP: number = 2;
export const UP_SPACE_DOCK_HYSTERESIS_VP: number = 2;
export const UP_SPACE_RESET_HYSTERESIS_VP: number = 6;

export type UpSpaceTopResetApi = 'scrollEdgeTop';

export interface UpSpaceDockTransition {
  docked: boolean;
  shouldResetInactiveTabs: boolean;
  effectiveProfileH: number;
}

export function resolveUpSpaceEffectiveProfileH(profileCardH: number): number {
  if (Number.isFinite(profileCardH) && profileCardH > 40) {
    return Math.round(profileCardH);
  }
  return UP_SPACE_DEFAULT_PROFILE_H_VP;
}

export function resolveUpSpaceMainTabBarH(mainTabBarH: number): number {
  if (Number.isFinite(mainTabBarH) && mainTabBarH > 28) {
    return Math.round(mainTabBarH);
  }
  return UP_SPACE_DEFAULT_TAB_BAR_H_VP;
}

export function resolveUpSpaceTabContentStartOffset(
  immersiveActive: boolean,
  contentTopPadVp: number,
  mainTabBarH: number
): number {
  if (!immersiveActive) {
    return UP_SPACE_NON_IMMERSIVE_TOP_PAD_VP;
  }
  const safeTopPad: number = (Number.isFinite(contentTopPadVp) && contentTopPadVp > 0) ? contentTopPadVp : 0;
  return safeTopPad + resolveUpSpaceMainTabBarH(mainTabBarH) + UP_SPACE_IMMERSIVE_TAB_GAP_VP;
}

export function shouldResetUpSpaceTabOnSwitch(immersiveActive: boolean, mainTabsDocked: boolean): boolean {
  return immersiveActive && !mainTabsDocked;
}

export function resolveUpSpaceTopResetApi(contentStartOffsetVp: number): UpSpaceTopResetApi {
  // 无论 contentStartOffset 是否为 0，List 归顶统一走 scrollEdge(Edge.Top)，严禁退化为 scrollTo({ yOffset: 0 })
  if (Number.isFinite(contentStartOffsetVp) && contentStartOffsetVp > 0) {
    return 'scrollEdgeTop';
  }
  return 'scrollEdgeTop';
}

export function evaluateUpSpaceDockTransition(
  immersiveActive: boolean,
  outerY: number,
  lastOuterY: number,
  profileCardH: number
): UpSpaceDockTransition {
  const effP: number = resolveUpSpaceEffectiveProfileH(profileCardH);
  if (!immersiveActive) {
    return {
      docked: false,
      shouldResetInactiveTabs: false,
      effectiveProfileH: effP
    };
  }
  const safeY: number = Number.isFinite(outerY) ? outerY : 0;
  const safeLastY: number = Number.isFinite(lastOuterY) ? lastOuterY : 0;
  const dockThreshold: number = Math.max(1, effP - UP_SPACE_DOCK_HYSTERESIS_VP);
  const resetThreshold: number = Math.max(0, effP - UP_SPACE_RESET_HYSTERESIS_VP);
  const docked: boolean = safeY >= dockThreshold;
  const shouldResetInactiveTabs: boolean = safeY < resetThreshold && safeLastY >= resetThreshold;
  return {
    docked: docked,
    shouldResetInactiveTabs: shouldResetInactiveTabs,
    effectiveProfileH: effP
  };
}

export function listInactiveUpSpaceTabIds(allTabIds: readonly string[], activeTabId: string): string[] {
  const inactive: string[] = [];
  for (let i = 0; i < allTabIds.length; i++) {
    if (allTabIds[i] !== activeTabId) {
      inactive.push(allTabIds[i]);
    }
  }
  return inactive;
}
