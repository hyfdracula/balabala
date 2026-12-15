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
