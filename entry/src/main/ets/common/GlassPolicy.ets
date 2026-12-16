/**
 * 全局沉浸光感强度常量与悬浮玻璃对比度策略（纯函数，无任何 UI / SDK 依赖，可直接被 Node 单测加载）。
 * `Mat.ets` 统一 re-export 本文件全部常量与函数，业务侧继续从 `Mat` 引用即可。
 */

export const GLASS_STRENGTH_MIN: number = 0;
export const GLASS_STRENGTH_MAX: number = 100;
export const GLASS_STRENGTH_DEFAULT: number = 80;
/** 全局沉浸光感开启系统自动随底色变深反色的强度阈值（≥60% 启用自动反色，<60% 采用固定高对比磨砂） */
export const GLASS_INVERT_THRESHOLD: number = 60;

/**
 * 悬浮胶囊 / 标题胶囊 / 底部导航胶囊（页面内容之上，而非视频舞台之上）是否允许原生随底色自动反色：
 * - 深色主题下页面底色本身为深色，系统反色会把前景压成中灰，导致暗底灰字对比度过低，因此深色主题一律关闭反色、改用固定高对比浅色前景；
 * - 浅色主题且强度 >= 60%（默认 80%）、非低算力档时保留原生反色。
 * 视频舞台浮层（Story 圆钮 / 播放控制）始终压在视频画面上，不走本策略。
 */
export function floatingGlassInvertAllowed(dark: boolean, strength: number, lowCompute: boolean): boolean {
  if (dark || lowCompute) {
    return false;
  }
  return strength >= GLASS_INVERT_THRESHOLD;
}

/** 深色主题关闭反色后的高强度悬浮玻璃赋色透明度（保证浅色前景压在亮封面上仍可读，强度越高越通透） */
export function darkFloatingGlassTintAlpha(strength: number, isSoft: boolean): number {
  const s: number = Math.max(GLASS_INVERT_THRESHOLD, Math.min(GLASS_STRENGTH_MAX, strength));
  const frac: number = (GLASS_STRENGTH_MAX - s) / (GLASS_STRENGTH_MAX - GLASS_INVERT_THRESHOLD);
  const base: number = 0x46 + frac * (0x6E - 0x46);
  return Math.min(0x80, base + (isSoft ? 0x10 : 0));
}

/**
 * 稳定极性悬浮玻璃赋色透明度（关闭原生 colorInvert，用于紧邻黑色视频舞台或高频隐藏/呼出的信息区顶栏与角标）：
 * - 深色主题沿用 darkFloatingGlassTintAlpha；
 * - 浅色主题在 60%~100% 强度间提供轻柔递增通透的白色薄纱，既保留原生 ULTRA_THIN/THIN 折射与高光，
 *   又杜绝隐藏再呼出或邻近黑边采样时的「一下黑一下白」反色闪跳。
 */
export function stableFloatingGlassTintAlpha(dark: boolean, strength: number, isSoft: boolean): number {
  if (dark) {
    return darkFloatingGlassTintAlpha(strength, isSoft);
  }
  const s: number = Math.max(GLASS_INVERT_THRESHOLD, Math.min(GLASS_STRENGTH_MAX, strength));
  const frac: number = (GLASS_STRENGTH_MAX - s) / (GLASS_STRENGTH_MAX - GLASS_INVERT_THRESHOLD);
  const base: number = 0x26 + frac * (0x54 - 0x26);
  return Math.min(0x6E, base + (isSoft ? 0x0E : 0));
}

/**
 * 视频舞台悬浮控件 / HUD 浮层（PlayerPage / StoryPage / InAppPip / 全屏大图）是否启用原生 colorInvert：
 * - HarmonyOS API 26 官方表 1 中 `$r('sys.color.font_on_primary')` 浅/深色均为 `#FFFFFFFF`，
 *   开启 `colorInvert` 不会将其反成深色；在 `WithTheme(DARK)` 下改用 `font_primary` 又会复现深色反色压灰与亮暗边界闪跳，
 *   且亮度/音量/缩放进度轨道（`Row.backgroundColor`）不受 `colorInvert` 支持，在白底视频与横屏纯白画面下仍会消失。
 * - 因此视频舞台玻璃统一关闭原生 `colorInvert`，改由固定高对比纯白前景 + 最低烟熏暗底保障全场景可读性。
 */
export function videoStageGlassInvertAllowed(_strength: number, _lowCompute: boolean): boolean {
  return false;
}

/**
 * 视频舞台原生沉浸光感暗底赋色透明度（0..255，搭配深炭色 RGB 如 #0F1420 / #141A26）：
 * - `isHud = true`（亮度/音量/倍速/缩放/进度预览/全屏时钟等非交互读数浮层）：
 *   即使全局光感拉满 100%，也保持 >= 0x96（约 59%）深烟熏暗底，在纯白视频画面（#FFFFFF）下对纯白数字仍达 WCAG AA（>= 4.5:1），
 *   同时保留原生液态玻璃折射与高光轮廓；
 * - `isHud = false`（播放控制按钮 / Story 互动圆钮）：
 *   100% 强度保留 0x76（约 46%）轻烟熏暗底，在纯白画面与暗画面下均达 WCAG 图形对比度（>= 3.0:1）并兼顾通透光感。
 */
export function videoStageGlassTintAlpha(
  strength: number,
  isSoft: boolean,
  lowCompute: boolean,
  isHud: boolean = false
): number {
  const safe: number = Number.isFinite(strength) ? strength : GLASS_STRENGTH_DEFAULT;
  const s: number = Math.max(GLASS_STRENGTH_MIN, Math.min(GLASS_STRENGTH_MAX, safe));
  const t: number = s / GLASS_STRENGTH_MAX;

  if (lowCompute) {
    return isHud
      ? Math.round(0xDC - t * (0xDC - 0xB8))
      : Math.round(0xCC - t * (0xCC - 0x9E));
  }

  if (s >= GLASS_INVERT_THRESHOLD) {
    const frac: number = (GLASS_STRENGTH_MAX - s) / (GLASS_STRENGTH_MAX - GLASS_INVERT_THRESHOLD);
    if (isHud) {
      const base: number = 0x96 + frac * (0xB8 - 0x96);
      return Math.round(Math.min(0xC8, base + (isSoft ? 0x0C : 0)));
    }
    const base: number = 0x76 + frac * (0x98 - 0x76);
    return Math.round(Math.min(0xAE, base + (isSoft ? 0x10 : 0)));
  }

  const frac: number = (GLASS_INVERT_THRESHOLD - s) / GLASS_INVERT_THRESHOLD;
  if (isHud) {
    const base: number = 0xB8 + frac * (0xD8 - 0xB8);
    return Math.round(Math.min(0xE4, base + (isSoft ? 0x0A : 0)));
  }
  const base: number = 0x98 + frac * (0xC8 - 0x98);
  return Math.round(Math.min(0xD6, base + (isSoft ? 0x0C : 0)));
}

export interface VideoSymbolShadowSpec {
  radius: number;
  color: string;
  offsetX: number;
  offsetY: number;
}

/**
 * 视频舞台极简无底圈符号（如「中央播放按钮仅保留三角」）的字形轮廓阴影参数（单位：vp）：
 * - ArkUI 通用 `.shadow(...)` 依据组件矩形边界盒与 `borderRadius` 投影，直接挂在无底圈 `SymbolGlyph` 上会在图标四周画出尖角方形黑边；
 * - 必须改走 API 20+ `SymbolGlyph.symbolShadow(...)` 沿三角字形轮廓投影，且按 SDK 约定仅使用 `radius` / `color` / `offsetX` / `offsetY`（单位 vp）。
 */
export function videoMinimalSymbolShadowSpec(): VideoSymbolShadowSpec {
  const spec: VideoSymbolShadowSpec = {
    radius: 5,
    color: '#80000000',
    offsetX: 0,
    offsetY: 1.5
  };
  return spec;
}

/**
 * 视频舞台非原生 Rosen 实时模糊回退（`Mat.videoCtrlEffect` / `Mat.storyOrbEffect`）暗底透明度（0..255）：
 * 防止高光感强度下背景过透（旧值低至 0x3D / 24%），确保白底视频画面下文字与进度轨道始终清晰可读。
 */
export function videoStageBlurTintAlpha(
  strength: number,
  isSoft: boolean,
  isHud: boolean = false
): number {
  const safe: number = Number.isFinite(strength) ? strength : GLASS_STRENGTH_DEFAULT;
  const s: number = Math.max(GLASS_STRENGTH_MIN, Math.min(GLASS_STRENGTH_MAX, safe));
  const t: number = s / GLASS_STRENGTH_MAX;
  if (isHud) {
    const base: number = 0xCE - t * (0xCE - 0xA0);
    return Math.round(Math.min(0xDC, base + (isSoft ? 0x0C : 0)));
  }
  const base: number = 0xC2 - t * (0xC2 - 0x78);
  return Math.round(Math.min(0xD4, base + (isSoft ? 0x10 : 0)));
}
