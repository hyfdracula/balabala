/**
 * 弹幕字号自适应与 Story 竖屏独立字号纯逻辑规则（零 HarmonyOS SDK 依赖，支持 Node 回归单测）：
 * 1. 修复 `computeDanmakuBaseFont` 仅按画布高度 `canvasH >= 520` 分档导致的方向不对称问题（#817）：
 *    旧逻辑下，直板手机横屏全屏（如 844x391）因 `canvasH < 520` 命中 `14.5`，而同一台手机的
 *    Story 竖屏连刷（391x748）与竖屏全屏（391x804）因 `canvasH >= 520` 被误判为大屏档位 `15.5`，
 *    导致窄竖屏上弹幕物理字号反而比横屏全屏更大且横向占比过宽。
 *    现改为按画布短边 `min(canvasW, canvasH)` 与长边 `max(canvasW, canvasH)` 分档，
 *    确保同设备横屏全屏、Story 竖屏连刷与竖屏全屏在默认设置下基准字号严格一致，
 *    同时保持半屏小窗（短边 < 300 -> 13）与大折叠/平板全屏（短边 >= 520 且长边 >= 680 -> 16.5）既有观感不变；
 * 2. 提供 `storyDanmakuFontScale` 独立字号偏好（`0` 表示默认跟随全局，或独立指定 `0.50..1.60`），
 *    兼顾「横竖屏默认字号统一」与「按需单独调小/调大 Story 竖屏弹幕字号」两类用户需求。
 */

export const STORY_DANMAKU_FONT_SCALE_FOLLOW: number = 0;
export const DANMAKU_FONT_SCALE_MIN: number = 0.5;
export const DANMAKU_FONT_SCALE_MAX: number = 1.6;
export const DANMAKU_FONT_SCALE_FALLBACK: number = 0.9;

/** 规范化全局弹幕字号缩放倍率至 [0.5, 1.6]（保留 2 位小数）。 */
export function normalizeDanmakuFontScale(
  raw: number,
  fallback: number = DANMAKU_FONT_SCALE_FALLBACK
): number {
  const safeFallback: number = Number.isFinite(fallback)
    ? Math.max(DANMAKU_FONT_SCALE_MIN, Math.min(DANMAKU_FONT_SCALE_MAX, fallback))
    : DANMAKU_FONT_SCALE_FALLBACK;
  if (!Number.isFinite(raw)) {
    return Math.round(safeFallback * 100) / 100;
  }
  const clamped: number = Math.max(DANMAKU_FONT_SCALE_MIN, Math.min(DANMAKU_FONT_SCALE_MAX, raw));
  return Math.round(clamped * 100) / 100;
}

/** 规范化 Story 竖屏连刷独立弹幕字号缩放：0/非正数/非法值归零（跟随全局），其余钳制至 [0.5, 1.6]。 */
export function normalizeStoryDanmakuFontScale(raw: number): number {
  if (!Number.isFinite(raw) || raw <= 0.01) {
    return STORY_DANMAKU_FONT_SCALE_FOLLOW;
  }
  const clamped: number = Math.max(DANMAKU_FONT_SCALE_MIN, Math.min(DANMAKU_FONT_SCALE_MAX, raw));
  return Math.round(clamped * 100) / 100;
}

/** 解析当前场景实际生效的弹幕字号缩放倍率（Story 仅在显式配置独立字号时覆盖全局，默认跟随全局）。 */
export function resolveEffectiveDanmakuFontScale(
  globalFontScale: number,
  storyFontScale: number,
  isStory: boolean
): number {
  const safeGlobal: number = normalizeDanmakuFontScale(globalFontScale);
  if (!isStory) {
    return safeGlobal;
  }
  const safeStory: number = normalizeStoryDanmakuFontScale(storyFontScale);
  return safeStory > 0 ? safeStory : safeGlobal;
}

/** 生成 Story 竖屏弹幕字号状态文案（区分「跟随全局」与「独立字号」）。 */
export function formatStoryDanmakuFontScaleSummary(
  globalFontScale: number,
  storyFontScale: number
): string {
  const safeGlobal: number = normalizeDanmakuFontScale(globalFontScale);
  const safeStory: number = normalizeStoryDanmakuFontScale(storyFontScale);
  if (safeStory <= 0) {
    return '跟随全局 · ' + Math.round(safeGlobal * 100) + '%';
  }
  return '独立 · ' + Math.round(safeStory * 100) + '%';
}

/**
 * 根据画布尺寸与自适应开关计算基准字号（vp）：
 * - 同时具备有效宽高时以短边/长边分档，消除手机横屏全屏（844x391）与 Story / 竖屏全屏（391x748）之间的方向字号跳变；
 * - 极窄分屏（短边 < 300）与竖屏半窗（391x220）统一收束至 13；
 * - 直板手机/阔折叠全屏（300 <= 短边 < 520）横竖屏统一为 14.5；
 * - 中等方形窗（短边 >= 520 且长边 < 680）为 15.5；
 * - 平板/大折叠展开全屏（短边 >= 520 且长边 >= 680）横竖屏统一为 16.5。
 */
export function computeDanmakuBaseFont(
  canvasW: number,
  canvasH: number,
  fontScale: number,
  adaptiveSize: boolean
): number {
  const clampedScale: number = Math.max(
    DANMAKU_FONT_SCALE_MIN,
    Math.min(DANMAKU_FONT_SCALE_MAX, Number.isFinite(fontScale) ? fontScale : DANMAKU_FONT_SCALE_FALLBACK)
  );
  let refBase: number = 15;
  if (adaptiveSize) {
    const hasW: boolean = Number.isFinite(canvasW) && canvasW > 0;
    const hasH: boolean = Number.isFinite(canvasH) && canvasH > 0;
    if (hasW && hasH) {
      const shortSide: number = Math.min(canvasW, canvasH);
      const longSide: number = Math.max(canvasW, canvasH);
      if (shortSide < 300) {
        refBase = 13;
      } else if (shortSide >= 520 && longSide >= 680) {
        refBase = 16.5;
      } else if (shortSide >= 520) {
        refBase = 15.5;
      } else {
        refBase = 14.5;
      }
    } else if (hasH) {
      if (canvasH < 300) {
        refBase = 13;
      } else if (canvasH >= 520) {
        refBase = 15.5;
      } else {
        refBase = 14.5;
      }
    }
  }
  return Math.max(8, Math.min(34, Math.round(refBase * clampedScale)));
}
