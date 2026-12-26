/**
 * 播放页大屏 / 折叠屏 / 多窗信息区布局自适应策略纯逻辑（零 HarmonyOS SDK 依赖，支持 Node 秒级单测）：
 * - `'auto'`（默认，#718）：按应用当前窗口宽度与纵横比动态三态切换——
 *   宽横屏（`largeScreen && winW >= 820 && winW / winH >= 1.12`，如平板横屏/全屏、PC 宽窗、三折叠全展开、阔折叠横屏）
 *   自动采用「左右分栏」；
 *   中等宽度或近方/竖屏大屏（`winW >= 600` 且未满足左右分栏、高度充裕，如平板 2/3 分屏、平板竖屏、Mate X 展开态、
 *   Pura X Max 竖屏）自动采用「下方双栏（左简介与推荐、右评论区）」；
 *   窄视口（`winW < 600`，如平板 1/3 窄分屏、直板手机、折叠外屏）自动回落「下方单栏」。
 * - `'bottom_dual'`（兼容 #669）：平板、PC 与折叠屏宽视口下优先采用「视频下方双栏」（宽横屏主动让位于下方双栏），
 *   窄视口、极矮窗、竖屏视频与直播间保持安全边界保护。
 * - `'single'`（兼容旧版关闭开关习惯）：宽横屏保持「左右分栏」，其余中等宽度与窄视口保持「下方单栏」，不自动展开下方双栏。
 */
export type PlayerPanelLayoutMode = 'auto' | 'bottom_dual' | 'single';

export type ResolvedPlayerLayoutKind = 'wide_split' | 'bottom_dual' | 'bottom_single';

export const PLAYER_PANEL_LAYOUT_AUTO: PlayerPanelLayoutMode = 'auto';
export const PLAYER_PANEL_LAYOUT_BOTTOM_DUAL: PlayerPanelLayoutMode = 'bottom_dual';
export const PLAYER_PANEL_LAYOUT_SINGLE: PlayerPanelLayoutMode = 'single';
export const PLAYER_PANEL_LAYOUT_DEFAULT: PlayerPanelLayoutMode = PLAYER_PANEL_LAYOUT_AUTO;

/** 大屏横向左右分栏最小窗口宽度（vp） */
export const WIDE_SPLIT_MIN_WIDTH_VP: number = 820;

/**
 * 大屏横向左右分栏最小宽高比（W / H）：
 * - 过滤平板 2/3 分屏或自由多窗近似 1:1 方窗（如 MatePad 12.2"/13.2" 860x850 / 884x887，W/H ≈ 1.00~1.06），
 *   防止 16:9 视频在近方窗左栏被上下巨大黑边压扁，同时完整保留常规宽横屏（840x710 W/H=1.18、PXM 939x664、Mate XT 1061x744、平板全屏 1280x800）。
 */
export const WIDE_SPLIT_MIN_ASPECT_RATIO: number = 1.12;

export function isValidPlayerPanelLayoutMode(raw: string | undefined | null): boolean {
  return raw === PLAYER_PANEL_LAYOUT_AUTO ||
    raw === PLAYER_PANEL_LAYOUT_BOTTOM_DUAL ||
    raw === PLAYER_PANEL_LAYOUT_SINGLE;
}

/**
 * 归一化播放页大屏布局模式（供 PrefsStore / 备份导入 / 设置项消费）：
 * - 显式合法枚举原样保留；
 * - 旧版升级或旧备份缺少 `playerPanelLayoutMode` 时：旧开关 `playerBottomDualColumn === true` 迁移为 `'bottom_dual'`
 *   （100% 保留 #669 老用户选择），旧默认值 `false` 升级为 `'auto'`（按窗口宽度动态三态自适应）。
 */
export function normalizePlayerPanelLayoutMode(
  rawMode: string | undefined | null,
  legacyBottomDual: boolean = false
): PlayerPanelLayoutMode {
  if (rawMode === PLAYER_PANEL_LAYOUT_AUTO) {
    return PLAYER_PANEL_LAYOUT_AUTO;
  }
  if (rawMode === PLAYER_PANEL_LAYOUT_BOTTOM_DUAL) {
    return PLAYER_PANEL_LAYOUT_BOTTOM_DUAL;
  }
  if (rawMode === PLAYER_PANEL_LAYOUT_SINGLE) {
    return PLAYER_PANEL_LAYOUT_SINGLE;
  }
  return legacyBottomDual ? PLAYER_PANEL_LAYOUT_BOTTOM_DUAL : PLAYER_PANEL_LAYOUT_AUTO;
}

/**
 * 解析几何快照（`PlayerViewport` / `PlayerPanelMetricsInput`）最终生效的布局模式：
 * - 若显式传入 `panelLayoutMode`（所有新版业务调用方），直接按三态策略生效；
 * - 若未传入 `panelLayoutMode`（兼容直播间与历史仅传 `dualSettingOn` 的纯函数调用方）：
 *   `legacyDualSettingOn === true -> 'bottom_dual'`，否则 `'single'`，确保既有契约零破坏。
 */
export function resolveViewportPanelLayoutMode(
  panelLayoutMode?: string,
  legacyDualSettingOn?: boolean
): PlayerPanelLayoutMode {
  if (panelLayoutMode === PLAYER_PANEL_LAYOUT_AUTO) {
    return PLAYER_PANEL_LAYOUT_AUTO;
  }
  if (panelLayoutMode === PLAYER_PANEL_LAYOUT_BOTTOM_DUAL) {
    return PLAYER_PANEL_LAYOUT_BOTTOM_DUAL;
  }
  if (panelLayoutMode === PLAYER_PANEL_LAYOUT_SINGLE) {
    return PLAYER_PANEL_LAYOUT_SINGLE;
  }
  return legacyDualSettingOn === true ? PLAYER_PANEL_LAYOUT_BOTTOM_DUAL : PLAYER_PANEL_LAYOUT_SINGLE;
}

/** 与旧版布尔字段 `playerBottomDualColumn` 的派生同步（仅 `'bottom_dual'` 为 `true`） */
export function playerPanelLayoutModeToLegacyBool(mode: PlayerPanelLayoutMode): boolean {
  return mode === PLAYER_PANEL_LAYOUT_BOTTOM_DUAL;
}

/** 将几何计算结果归约为清晰互斥的三态布局标识，便于诊断与回归测试断言 */
export function resolveEffectivePlayerLayoutKind(
  wideSplit: boolean,
  bottomDual: boolean
): ResolvedPlayerLayoutKind {
  if (wideSplit) {
    return 'wide_split';
  }
  if (bottomDual) {
    return 'bottom_dual';
  }
  return 'bottom_single';
}

export function playerPanelLayoutModeShortLabel(mode: PlayerPanelLayoutMode): string {
  if (mode === PLAYER_PANEL_LAYOUT_BOTTOM_DUAL) {
    return '优先下方双栏';
  }
  if (mode === PLAYER_PANEL_LAYOUT_SINGLE) {
    return '仅宽屏分栏';
  }
  return '自动适配';
}

export function playerPanelLayoutModeSubtitle(mode: PlayerPanelLayoutMode): string {
  if (mode === PLAYER_PANEL_LAYOUT_BOTTOM_DUAL) {
    return '平板、PC 与折叠屏宽视口统一优先视频下方双栏（左简介与推荐、右评论区），窄视口、极矮窗与直播间自动回退';
  }
  if (mode === PLAYER_PANEL_LAYOUT_SINGLE) {
    return '宽横屏保持左右分栏，其余中等宽度与窄视口保持下方单栏标签切换，不自动展开下方双栏';
  }
  return '按窗口宽度自动切换：宽横屏左右分栏、中宽或竖屏大屏下方双栏、窄视口下方单栏（默认，极矮窗与直播间自动保护）';
}

export function playerPanelLayoutModeToast(mode: PlayerPanelLayoutMode): string {
  if (mode === PLAYER_PANEL_LAYOUT_BOTTOM_DUAL) {
    return '已切换为「优先下方双栏」布局';
  }
  if (mode === PLAYER_PANEL_LAYOUT_SINGLE) {
    return '已切换为「仅宽屏左右分栏（关闭下方双栏）」';
  }
  return '已切换为「按窗口宽度自动适配」（宽屏左右分栏 / 中宽下方双栏 / 窄屏下方单栏）';
}
