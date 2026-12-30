/**
 * 启动画面应用图标跟随策略与多端几何/动效纯逻辑引擎（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * - 统一管理「跟随桌面图标 / 经典默认图标 / 不显示图标」三种启动画面图标模式；
 * - 仲裁冷启动展示门控（单进程仅冷启动触发一次，外链直达/系统分享/跨设备接续及未同意隐私协议时自动跳过）；
 * - 计算桌面图标资源解析计划（覆盖 API 26 70 款应用内备用图标与系统主题自定义桌面图标）；
 * - 适配直板手机 / 阔折叠外屏 / 折叠屏展开 / 平板 / 2in1 的居中图标尺寸与动效速度缩放。
 */
import { AppIconCatalog, ParsedIconCombo } from './AppIconCatalog';

export type LaunchSplashIconMode = 'follow' | 'default' | 'none';

export const LAUNCH_SPLASH_ICON_FOLLOW: LaunchSplashIconMode = 'follow';
export const LAUNCH_SPLASH_ICON_DEFAULT: LaunchSplashIconMode = 'default';
export const LAUNCH_SPLASH_ICON_NONE: LaunchSplashIconMode = 'none';
export const LAUNCH_SPLASH_COVER_CHOREO_DEFAULT: boolean = true;

export function normalizeLaunchSplashCoverChoreo(raw: boolean | undefined | null): boolean {
  if (typeof raw === 'boolean') {
    return raw;
  }
  return LAUNCH_SPLASH_COVER_CHOREO_DEFAULT;
}

export const LAUNCH_SPLASH_BG_LIGHT: string = '#F4F6F9';
export const LAUNCH_SPLASH_BG_DARK: string = '#0B0D12';
export const LAUNCH_SPLASH_BG_PURE_BLACK: string = '#000000';

export interface LaunchSplashModeOption {
  id: LaunchSplashIconMode;
  label: string;
  desc: string;
}

export const LAUNCH_SPLASH_MODE_OPTIONS: LaunchSplashModeOption[] = [
  {
    id: LAUNCH_SPLASH_ICON_FOLLOW,
    label: '跟随桌面图标',
    desc: '自动同步你在应用内或系统主题中设置的桌面图标'
  },
  {
    id: LAUNCH_SPLASH_ICON_DEFAULT,
    label: '经典默认',
    desc: '启动画面始终展示默认珊瑚粉小电视图标'
  },
  {
    id: LAUNCH_SPLASH_ICON_NONE,
    label: '关闭启动页',
    desc: '不显示应用内启动页，从桌面打开直接进入主页'
  }
];

export interface LaunchSplashDecisionInput {
  mode: string;
  alreadyConsumed: boolean;
  privacyAccepted: boolean;
  hasIncomingLink: boolean;
}

export type LaunchIconSourcePlanKind = 'none' | 'default' | 'alternate' | 'system_or_default';

export interface LaunchIconSourcePlan {
  kind: LaunchIconSourcePlanKind;
  iconName: string;
  layeredResName: string;
  styleId: string;
  bgId: string;
  preferSystemTheme: boolean;
  isLightBg: boolean;
}

export interface LaunchSplashGeometry {
  iconSizeVp: number;
  radiusVp: number;
  formFactor: 'compact_outer' | 'phone' | 'large_screen';
}

export interface LaunchSplashTiming {
  holdMs: number;
  fadeMs: number;
  exitScale: number;
  hardTimeoutMs: number;
}

export interface IconCornerAlphaSample {
  width: number;
  height: number;
  topLeftAlpha: number;
  topRightAlpha: number;
  bottomLeftAlpha: number;
  bottomRightAlpha: number;
}

export type IconCornerMaskVerdict = 'clean_masked' | 'unmasked_square' | 'asymmetric_corners' | 'invalid';

export const ICON_CORNER_TRANSPARENT_ALPHA_MAX: number = 24;

export function normalizeLaunchSplashIconMode(raw: string): LaunchSplashIconMode {
  if (raw === LAUNCH_SPLASH_ICON_DEFAULT) {
    return LAUNCH_SPLASH_ICON_DEFAULT;
  }
  if (raw === LAUNCH_SPLASH_ICON_NONE) {
    return LAUNCH_SPLASH_ICON_NONE;
  }
  return LAUNCH_SPLASH_ICON_FOLLOW;
}

export function isLaunchSplashDisabled(raw: string): boolean {
  return normalizeLaunchSplashIconMode(raw) === LAUNCH_SPLASH_ICON_NONE;
}

export function launchSplashIconModeLabel(raw: string): string {
  const mode: LaunchSplashIconMode = normalizeLaunchSplashIconMode(raw);
  if (mode === LAUNCH_SPLASH_ICON_DEFAULT) {
    return '经典默认';
  }
  if (mode === LAUNCH_SPLASH_ICON_NONE) {
    return '关闭启动页';
  }
  return '跟随桌面图标';
}

/** 计算四角透明度探针的内缩像素偏移（约 1.5% 边长，落在标准超椭圆/圆角外侧且避开 1px 抗锯齿边缘） */
export function computeIconCornerProbeInset(sidePx: number): number {
  if (!Number.isFinite(sidePx) || sidePx <= 2) {
    return 0;
  }
  const raw: number = Math.floor(sidePx * 0.015);
  const maxSafe: number = Math.max(0, Math.floor((sidePx - 1) / 4));
  return Math.max(1, Math.min(8, maxSafe, raw));
}

/**
 * 校验桌面/主题图标位图的四角蒙版完整性：
 * - clean_masked：四角均透明（标准系统超椭圆、圆形或规则异形主题图标），直接按原蒙版呈现，严禁再套方框阴影或重复裁切；
 * - unmasked_square：四角均不透明（未蒙版方形单层原图），应优先经 HDS 单层蒙版处理或统一对称圆角裁切；
 * - asymmetric_corners：部分角透明、部分角不透明（如“上圆下方”等上下蒙版失配），必须经统一蒙版重裁或对称圆角兜底，杜绝底角尖锐方角残留。
 */
export function classifyIconCornerMask(sample: IconCornerAlphaSample): IconCornerMaskVerdict {
  if (!Number.isFinite(sample.width) || !Number.isFinite(sample.height) ||
    sample.width <= 0 || sample.height <= 0) {
    return 'invalid';
  }
  const tlClear: boolean = sample.topLeftAlpha <= ICON_CORNER_TRANSPARENT_ALPHA_MAX;
  const trClear: boolean = sample.topRightAlpha <= ICON_CORNER_TRANSPARENT_ALPHA_MAX;
  const blClear: boolean = sample.bottomLeftAlpha <= ICON_CORNER_TRANSPARENT_ALPHA_MAX;
  const brClear: boolean = sample.bottomRightAlpha <= ICON_CORNER_TRANSPARENT_ALPHA_MAX;
  const clearCount: number = (tlClear ? 1 : 0) + (trClear ? 1 : 0) + (blClear ? 1 : 0) + (brClear ? 1 : 0);
  if (clearCount === 4) {
    return 'clean_masked';
  }
  if (clearCount === 0) {
    return 'unmasked_square';
  }
  return 'asymmetric_corners';
}

/** 浅色背景上的极简白底图标由 HDS 原生超椭圆细描边（hasBorder）提供清晰轮廓，替代会诱发方底伪影的组件矩形阴影 */
export function shouldUseHdsBorderForLaunchIcon(isLightBg: boolean, isDarkSurface: boolean): boolean {
  return isLightBg && !isDarkSurface;
}

export function launchSplashIconModeDesc(raw: string): string {
  const mode: LaunchSplashIconMode = normalizeLaunchSplashIconMode(raw);
  for (let i = 0; i < LAUNCH_SPLASH_MODE_OPTIONS.length; i++) {
    if (LAUNCH_SPLASH_MODE_OPTIONS[i].id === mode) {
      return LAUNCH_SPLASH_MODE_OPTIONS[i].desc;
    }
  }
  return LAUNCH_SPLASH_MODE_OPTIONS[0].desc;
}

/** 判定本次进程冷启动是否应挂载启动画面图标覆盖层 */
export function shouldShowColdLaunchSplash(input: LaunchSplashDecisionInput): boolean {
  const mode: LaunchSplashIconMode = normalizeLaunchSplashIconMode(input.mode);
  if (mode === LAUNCH_SPLASH_ICON_NONE) {
    return false;
  }
  if (input.alreadyConsumed) {
    return false;
  }
  if (!input.privacyAccepted) {
    return false;
  }
  if (input.hasIncomingLink) {
    return false;
  }
  return true;
}

/**
 * 解析启动画面应加载的桌面图标来源计划：
 * - none: 不展示图标；
 * - default: 锁定默认珊瑚粉小电视（忽略系统主题与应用内换标）；
 * - follow + 非空 appIcon: 读取当前生效的 API 26 备用分层图标；
 * - follow + 空 appIcon: 优先查询系统主题包桌面图标（支持第三方主题/桌面自定义图标），无覆盖时平滑回落默认分层图标。
 */
export function resolveLaunchIconSourcePlan(modeRaw: string, savedAppIcon: string): LaunchIconSourcePlan {
  const mode: LaunchSplashIconMode = normalizeLaunchSplashIconMode(modeRaw);
  if (mode === LAUNCH_SPLASH_ICON_NONE) {
    return {
      kind: 'none',
      iconName: '',
      layeredResName: '',
      styleId: 'play_tv',
      bgId: 'pink',
      preferSystemTheme: false,
      isLightBg: false
    };
  }
  if (mode === LAUNCH_SPLASH_ICON_DEFAULT) {
    return {
      kind: 'default',
      iconName: '',
      layeredResName: 'layered_image',
      styleId: 'play_tv',
      bgId: 'pink',
      preferSystemTheme: false,
      isLightBg: false
    };
  }
  const normalizedIcon: string = AppIconCatalog.normalizeIconName(savedAppIcon);
  const combo: ParsedIconCombo = AppIconCatalog.parseIconName(normalizedIcon);
  if (normalizedIcon !== '') {
    return {
      kind: 'alternate',
      iconName: normalizedIcon,
      layeredResName: AppIconCatalog.layeredResourceNameOf(normalizedIcon),
      styleId: combo.styleId,
      bgId: combo.bgId,
      preferSystemTheme: false,
      isLightBg: combo.bgId === 'white'
    };
  }
  return {
    kind: 'system_or_default',
    iconName: '',
    layeredResName: 'layered_image',
    styleId: 'play_tv',
    bgId: 'pink',
    preferSystemTheme: true,
    isLightBg: false
  };
}

/** 校验应用内图标展示（隐私页/预览页等）应跟随的图标来源 */
export function resolveInAppBrandIconPlan(savedAppIcon: string): LaunchIconSourcePlan {
  return resolveLaunchIconSourcePlan(LAUNCH_SPLASH_ICON_FOLLOW, savedAppIcon);
}

/** 与 Theme.ets / resources/base|dark/element/color.json 严格一致的启动画面背景色 */
export function resolveLaunchSplashBgHex(isDark: boolean, pureBlackDark: boolean): string {
  if (!isDark) {
    return LAUNCH_SPLASH_BG_LIGHT;
  }
  return pureBlackDark ? LAUNCH_SPLASH_BG_PURE_BLACK : LAUNCH_SPLASH_BG_DARK;
}

/** 多端形态（阔折叠外屏 / 直板手机 / 折叠展开 / 平板 / 2in1）居中图标几何计算 */
export function computeLaunchSplashGeometry(winWidthVp: number, winHeightVp: number): LaunchSplashGeometry {
  const safeW: number = Number.isFinite(winWidthVp) && winWidthVp > 0 ? winWidthVp : 390;
  const safeH: number = Number.isFinite(winHeightVp) && winHeightVp > 0 ? winHeightVp : 844;
  const shortEdge: number = Math.min(safeW, safeH);
  if (shortEdge <= 350) {
    return {
      iconSizeVp: 76,
      radiusVp: 18,
      formFactor: 'compact_outer'
    };
  }
  if (shortEdge >= 560) {
    return {
      iconSizeVp: 112,
      radiusVp: 26,
      formFactor: 'large_screen'
    };
  }
  return {
    iconSizeVp: 96,
    radiusVp: 22,
    formFactor: 'phone'
  };
}

/** 结合全局动效档位与速度偏好计算冷启动图标停留与淡出时序（计时起点为首帧布局上屏后，附带防卡死硬超时） */
export function computeLaunchSplashTiming(
  motionMode: string,
  animationSpeed: string,
  reduceMotion: boolean,
  isPreview: boolean = false
): LaunchSplashTiming {
  if (reduceMotion || motionMode === 'off') {
    const holdMs: number = isPreview ? 380 : 200;
    const fadeMs: number = 140;
    return {
      holdMs: holdMs,
      fadeMs: fadeMs,
      exitScale: 1.0,
      hardTimeoutMs: holdMs + fadeMs + 1800
    };
  }
  let holdMs: number = isPreview ? 520 : 300;
  let fadeMs: number = isPreview ? 240 : 220;
  let exitScale: number = 1.06;
  if (animationSpeed === 'fast') {
    holdMs = isPreview ? 380 : 220;
    fadeMs = isPreview ? 180 : 160;
    exitScale = 1.04;
  } else if (animationSpeed === 'elegant') {
    holdMs = isPreview ? 620 : 380;
    fadeMs = isPreview ? 300 : 280;
    exitScale = 1.07;
  }
  return {
    holdMs: holdMs,
    fadeMs: fadeMs,
    exitScale: exitScale,
    hardTimeoutMs: holdMs + fadeMs + 2000
  };
}
