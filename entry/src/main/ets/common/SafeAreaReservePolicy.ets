import {
  DOCK_BOTTOM_OFFSET_DEFAULT,
  DOCK_FOLLOW_SYSTEM_HEIGHT_DEFAULT,
  resolveDockBaseOrbSizeVp,
  resolveDockBottomMarginVp,
  resolveDockContentReserveVp
} from './DockConfig';
import { resolveSideRailContentBottomReserveVp } from './TabletNavPolicy';

/**
 * 底部栏遮罩可选样式（零 GPU 模糊功耗，兼容深浅色与 AMOLED 纯黑）：
 * - none：无遮罩（默认，保持原版全屏通透悬浮液态玻璃穿透效果）；
 * - gradient：底部纯色平滑渐隐（自底向上 4 段背景色平滑渐隐，柔和压住底栏/迷你播控条背后杂色）；
 * - solid_safe：底部纯色安全区防遮挡（不透明主题底色 + 顶部 0.5vp 细分隔线，彻底隔绝底层文字与卡片穿帮）。
 */
export type BottomBarMaskStyle = 'none' | 'gradient' | 'solid_safe';

export const BOTTOM_BAR_MASK_DEFAULT: BottomBarMaskStyle = 'none';

export const AUDIO_MINI_BAR_HEIGHT_VP: number = 56;
export const AUDIO_MINI_BAR_GAP_VP: number = 10;
export const AUDIO_MINI_BAR_SUBPAGE_EXTRA_VP: number = 24;
export const AUDIO_MINI_BAR_SHELL_EXTRA_VP: number = 74;

export interface BottomBarMaskStyleMeta {
  id: BottomBarMaskStyle;
  label: string;
  shortLabel: string;
  powerTag: string;
  powerTone: 'low' | 'mid' | 'high';
  desc: string;
}

export const BOTTOM_BAR_MASK_STYLES: BottomBarMaskStyleMeta[] = [
  {
    id: 'none',
    label: '完全无遮罩',
    shortLabel: '无遮罩',
    powerTag: '零功耗',
    powerTone: 'low',
    desc: '列表延伸到悬浮底栏后方，不额外绘制底色，末项可滚到底栏上方（默认）'
  },
  {
    id: 'gradient',
    label: '纯色平滑渐隐',
    shortLabel: '纯色渐隐',
    powerTag: '零模糊省电',
    powerTone: 'low',
    desc: '不叠加高斯模糊，在底部导航栏、迷你播控条与手势安全区背后铺设 4 段平滑渐隐背底，柔和抑噪'
  },
  {
    id: 'solid_safe',
    label: '纯色安全区防遮挡',
    shortLabel: '纯色安全区',
    powerTag: '零功耗',
    powerTone: 'low',
    desc: '在底部导航栏、迷你播控条与手势安全区铺设不透明主题背底与 0.5vp 细分隔线，彻底隔绝穿帮重叠'
  }
];

export function isValidBottomBarMaskStyle(raw: string): boolean {
  return raw === 'none' || raw === 'gradient' || raw === 'solid_safe';
}

export function normalizeBottomBarMaskStyle(raw: string | undefined): BottomBarMaskStyle {
  if (raw === 'gradient' || raw === 'solid_safe') {
    return raw;
  }
  return 'none';
}

export function bottomBarMaskStyleMeta(raw: string | undefined): BottomBarMaskStyleMeta {
  const id: BottomBarMaskStyle = normalizeBottomBarMaskStyle(raw);
  for (let i = 0; i < BOTTOM_BAR_MASK_STYLES.length; i++) {
    if (BOTTOM_BAR_MASK_STYLES[i].id === id) {
      return BOTTOM_BAR_MASK_STYLES[i];
    }
  }
  return BOTTOM_BAR_MASK_STYLES[0];
}

export function bottomBarMaskShortLabel(raw: string | undefined): string {
  return bottomBarMaskStyleMeta(raw).shortLabel;
}

/** 判定全局底部横条迷你音频播控（AudioMiniBar 非右侧迷你球模式）当前是否占用了页面底部空间 */
export function isBottomAudioMiniBarOccupying(
  audioActive: boolean,
  audioPlayerSheetOpen: boolean,
  audioMiniRightMode: boolean
): boolean {
  return audioActive && !audioPlayerSheetOpen && !audioMiniRightMode;
}

/**
 * 计算二级页（全站设置页、收藏、稍后再看、关系、消息、个人中心、搜索、UP 空间等）底部安全区与迷你播控避让留白（vp）：
 * - 未显示底部音频条时严格返回 `bottomInset + baseExtraVp`（100% 零回归）；
 * - 显示底部横条迷你音频播控（底边距 `max(10, bottomInset + 10)`、高 `56vp`）时，
 *   自动扩展留白至播控条顶沿上方 +24vp，确保滚到底部后末项设置/末行卡片完全露在播控条之上可点按。
 */
export function resolveSubPageBottomReserveVp(
  bottomInset: number,
  baseExtraVp: number = 24,
  audioBottomBarActive: boolean = false
): number {
  const safeInset: number = Number.isFinite(bottomInset) ? Math.max(0, bottomInset) : 20;
  const safeExtra: number = Number.isFinite(baseExtraVp) ? Math.max(0, baseExtraVp) : 24;
  const baseReserve: number = safeInset + safeExtra;
  if (!audioBottomBarActive) {
    return baseReserve;
  }
  const miniBarTopVp: number = playerAudioBarExtraVp(safeInset, true, false, false);
  return Math.max(baseReserve, miniBarTopVp + AUDIO_MINI_BAR_SUBPAGE_EXTRA_VP);
}

/**
 * 计算主壳四页签（首页 / 动态 / 听 / 我的）底部安全区、悬浮底栏与迷你音频播控的统一避让留白（vp）：
 * - 常规态（未开音频底部条）与原有 `resolveDockContentReserveVp` / `resolveSideRailContentBottomReserveVp` 逐像素等价；
 * - 开启底部音频横条时，自动补齐悬浮于底栏上方（或侧边栏态贴底）的 56vp 播控条与间距，
 *   防止首页/动态/我的末尾卡片与「加载更多」脚标被 AudioMiniBar 永久压盖。
 */
export function resolveShellTabBottomReserveVp(
  bottomInset: number,
  baseReserveVp: number,
  baseExtraVp: number = 18,
  dockBottomOffsetVp: number = DOCK_BOTTOM_OFFSET_DEFAULT,
  sideRailActive: boolean = false,
  audioBottomBarActive: boolean = false,
  compactViewport: boolean = false,
  dockFollowSystemHeight: boolean = DOCK_FOLLOW_SYSTEM_HEIGHT_DEFAULT
): number {
  const safeInset: number = Number.isFinite(bottomInset) ? Math.max(0, bottomInset) : 20;
  const safeExtra: number = Number.isFinite(baseExtraVp) ? Math.max(0, baseExtraVp) : 18;
  if (sideRailActive) {
    const effExtra: number = audioBottomBarActive ? Math.max(safeExtra, AUDIO_MINI_BAR_SHELL_EXTRA_VP) : safeExtra;
    const baseSide: number = resolveSideRailContentBottomReserveVp(safeInset, effExtra);
    if (!audioBottomBarActive) {
      return baseSide;
    }
    const miniBarTop: number = Math.max(10, safeInset + 10) + AUDIO_MINI_BAR_HEIGHT_VP;
    return Math.max(baseSide, miniBarTop + 18);
  }
  const effExtra: number = audioBottomBarActive ? Math.max(safeExtra, AUDIO_MINI_BAR_SHELL_EXTRA_VP) : safeExtra;
  const dockReserve: number = resolveDockContentReserveVp(
    safeInset,
    baseReserveVp,
    effExtra,
    dockBottomOffsetVp,
    compactViewport
  );
  if (!audioBottomBarActive) {
    return dockReserve;
  }
  const actualDockMargin: number = resolveDockBottomMarginVp(safeInset, compactViewport, dockBottomOffsetVp);
  const orbSize: number = resolveDockBaseOrbSizeVp('auto', compactViewport, dockFollowSystemHeight);
  const stackedMiniBarTop: number = actualDockMargin + orbSize + AUDIO_MINI_BAR_GAP_VP + AUDIO_MINI_BAR_HEIGHT_VP;
  return Math.max(dockReserve, stackedMiniBarTop + 16);
}

/** 我的页常驻。切换页签或设置时，旧 hidden 标志不能把仍可见的底栏当作已收起。 */
export function isShellDockAutoCollapsed(
  autoHide: boolean,
  alwaysShow: boolean,
  hidden: boolean,
  tabIndex: number = 0
): boolean {
  return autoHide && !alwaysShow && hidden && (tabIndex === 0 || tabIndex === 1 || tabIndex === 3);
}

/** 主壳内容视口与底部遮罩共用实际顶沿。音频沿用 56vp + 10vp 安全预算，覆盖各档紧凑播控。 */
function shellObstructionTopVp(
  safeInset: number,
  dockMargin: number,
  orbSize: number,
  collapsed: boolean,
  audio: boolean
): number {
  if (collapsed) {
    return audio ? safeInset + AUDIO_MINI_BAR_GAP_VP + AUDIO_MINI_BAR_HEIGHT_VP : 0;
  }
  const margin: number = Number.isFinite(dockMargin) ? Math.max(4, dockMargin) : safeInset + 10;
  const orb: number = Number.isFinite(orbSize) && orbSize > 0 ? orbSize : 58;
  return margin + orb + (audio ? AUDIO_MINI_BAR_GAP_VP + AUDIO_MINI_BAR_HEIGHT_VP : 0);
}

/** 底部控件遮挡的高度。侧栏沿用手势安全区，实色遮罩额外计入其不透明上沿。 */
export function resolveShellViewportBottomInsetVp(
  bottomInset: number,
  dockBottomMarginVp: number,
  orbSizeVp: number,
  dockCollapsed: boolean,
  sideRailActive: boolean,
  audioBottomBarActive: boolean,
  sideReserveVp: number,
  maskStyle: string = 'none'
): number {
  if (sideRailActive) {
    return Number.isFinite(sideReserveVp) ? Math.max(0, sideReserveVp) : 0;
  }
  const inset: number = Number.isFinite(bottomInset) ? Math.max(0, bottomInset) : 20;
  const top: number = shellObstructionTopVp(inset, dockBottomMarginVp, orbSizeVp, dockCollapsed, audioBottomBarActive);
  return top > 0 && maskStyle === 'solid_safe' ? Math.ceil(top) + 8 : top;
}

export interface ShellBottomLayout {
  fixedInsetVp: number;
  scrollEndVp: number;
}

/** 只有纯色安全区需要截断视口。透明和渐隐模式让内容在底栏后滚动，避让量只加在列表末尾。 */
export function resolveShellBottomLayout(obstructionVp: number, maskStyle: string): ShellBottomLayout {
  const height: number = Number.isFinite(obstructionVp) ? Math.max(0, obstructionVp) : 0;
  const fixed: boolean = maskStyle === 'solid_safe';
  return { fixedInsetVp: fixed ? height : 0, scrollEndVp: fixed ? 0 : height };
}

/**
 * 计算主壳底部栏安全区遮罩总高（vp）：
 * - none -> 0（不挂载）；
 * - 常规底栏可见：覆盖至底栏顶沿（叠加底部音频横条时一并覆盖至音频条顶沿）+ 顶部羽化/留白余量；
 * - 底栏自动隐藏（dockCollapsed=true）：若无音频横条返回 0 随底栏一同淡出，若有音频横条则平滑收缩贴合贴底后的音频条高度；
 * - 平板侧边栏模式：有音频横条时覆盖音频横条，否则仅柔和保护系统底部手势安全区。
 */
export function resolveShellBottomMaskHeightVp(
  rawStyle: string | undefined,
  bottomInset: number,
  dockBottomMarginVp: number,
  orbSizeVp: number,
  dockCollapsed: boolean,
  sideRailActive: boolean,
  audioBottomBarActive: boolean
): number {
  const style: BottomBarMaskStyle = normalizeBottomBarMaskStyle(rawStyle);
  if (style === 'none') {
    return 0;
  }
  const safeInset: number = Number.isFinite(bottomInset) ? Math.max(0, Math.round(bottomInset)) : 20;
  const padVp: number = style === 'gradient' ? 18 : 8;
  const subAudioTopVp: number = Math.max(10, safeInset + 10) + AUDIO_MINI_BAR_HEIGHT_VP;
  if (sideRailActive) {
    if (audioBottomBarActive) {
      return subAudioTopVp + padVp;
    }
    return safeInset > 0 ? (safeInset + (style === 'gradient' ? 10 : 0)) : 0;
  }
  const top: number = shellObstructionTopVp(
    safeInset, Math.round(dockBottomMarginVp), Math.round(orbSizeVp), dockCollapsed, audioBottomBarActive
  );
  return top > 0 ? top + padVp : 0;
}

/** 计算二级页底部横条迷你音频播控背底遮罩总高（vp） */
export function resolveSubPageAudioBottomMaskHeightVp(
  rawStyle: string | undefined,
  bottomInset: number
): number {
  const style: BottomBarMaskStyle = normalizeBottomBarMaskStyle(rawStyle);
  if (style === 'none') {
    return 0;
  }
  const safeInset: number = Number.isFinite(bottomInset) ? Math.max(0, Math.round(bottomInset)) : 20;
  const padVp: number = style === 'gradient' ? 18 : 8;
  return Math.max(10, safeInset + 10) + AUDIO_MINI_BAR_HEIGHT_VP + padVp;
}

/** 底部纯色平滑渐隐 4 段色标（GradientDirection.Top 自底向上渐隐至透明，兼容浅/深/AMOLED 纯黑） */
export function bottomMaskGradientColors(
  themeDark: boolean,
  pureBlackDark: boolean
): Array<[string, number]> {
  if (themeDark) {
    if (pureBlackDark) {
      return [['#F5000000', 0.0], ['#C8000000', 0.48], ['#59000000', 0.80], ['#00000000', 1.0]];
    }
    return [['#F20B0D12', 0.0], ['#C40B0D12', 0.48], ['#520B0D12', 0.80], ['#000B0D12', 1.0]];
  }
  return [['#F2F4F6F9', 0.0], ['#C4F4F6F9', 0.48], ['#54F4F6F9', 0.80], ['#00F4F6F9', 1.0]];
}

/** 底部纯色安全区不透明背景色 */
export function bottomMaskSolidBgColor(themeDark: boolean, pureBlackDark: boolean): string {
  if (themeDark) {
    return pureBlackDark ? '#000000' : '#0B0D12';
  }
  return '#F4F6F9';
}

/** 底部纯色安全区顶边 0.5vp 细分隔线色 */
export function bottomMaskTopLineColor(themeDark: boolean, pureBlackDark: boolean): string {
  if (themeDark) {
    return pureBlackDark ? '#151922' : '#1B202B';
  }
  return '#EDF0F5';
}

/** 整个内容视窗止于横条上沿。全屏及侧边悬浮球不占行。 */
export function playerAudioBarExtraVp(bottomInset: number, barActive: boolean, rightMode: boolean,
  fullscreen: boolean): number {
  if (!barActive || rightMode || fullscreen) {
    return 0;
  }
  const safeInset: number = Number.isFinite(bottomInset) ? Math.max(0, bottomInset) : 20;
  return safeInset + AUDIO_MINI_BAR_GAP_VP + AUDIO_MINI_BAR_HEIGHT_VP;
}
