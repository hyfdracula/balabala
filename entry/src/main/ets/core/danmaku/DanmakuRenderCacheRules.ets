/**
 * 弹幕离屏位图缓存与高刷 LTPO 帧率范围纯逻辑决策（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * 1. 修复 `DanmakuOverlay` 旧版 `setExpectedFrameRateRange({ expected: 60, min: 30, max: 60 })`
 *    在 120Hz LTPO 旗舰屏（如 Mate 80 Pro Max）上既允许刷新率跌落至 30Hz 卡顿、又把上限锁死 60Hz 引发节拍抖动的问题；
 * 2. 将静态飘动弹幕的「字体解析 + 描边矢量化 + 高斯 shadowBlur + 填充」从每帧重复执行（60fps × 36~100 条/帧）
 *    前置为生成期单次 `OffscreenCanvas -> ImageBitmap` 离屏预栅格化，帧循环仅做低开销位图绘制；
 * 3. 提供严格尺寸与条目数硬上限，避免极端长弹幕或超高密度导致离屏显存膨胀。
 */

export const DANMAKU_SPRITE_CACHE_MAX_ENTRIES: number = 96;
export const DANMAKU_SPRITE_MAX_WIDTH_VP: number = 640;
export const DANMAKU_SPRITE_MAX_HEIGHT_VP: number = 96;
export const DANMAKU_SPRITE_MAX_BUILDS_PER_FRAME: number = 2;

export interface DanmakuFrameRateRangeSpec {
  expected: number;
  min: number;
  max: number;
}

export interface DanmakuSpriteMetrics {
  padX: number;
  padY: number;
  widthVp: number;
  heightVp: number;
}

export interface DanmakuSpriteEligibilityInput {
  isSticker: boolean;
  hasInlineSegments: boolean;
  textLength: number;
  widthVp: number;
  heightVp: number;
  currentCachedCount: number;
  maxCacheEntries?: number;
}

/**
 * 决策 `DanmakuOverlay` `DisplaySync` 期望帧率范围：
 * - `min` 锁定为 `60`（禁止 LTPO 在播放视频+弹幕期间跌落至 30Hz 造成肉眼可见掉帧）；
 * - 手机/平板常规模式在 90Hz/120Hz 高刷屏放开 `max` 至实际刷新率、保持 `expected: 60` 兼顾流畅度与功耗；
 * - 电脑模式 / 自由窗口（`isFreeWindow === true`）下桌面合成器与光标常驻高刷（120Hz），
 *   将 `expected` 同步拉齐至 `min(120, displayRefreshHz)`，消除 60Hz 弹幕与 120Hz 桌面刷新拍频引起的肉眼掉帧卡顿。
 */
export function resolveDanmakuDisplaySyncFrameRate(
  displayRefreshHz: number,
  isFreeWindow: boolean = false
): DanmakuFrameRateRangeSpec {
  const safeHz: number = Number.isFinite(displayRefreshHz) && displayRefreshHz > 0
    ? Math.round(displayRefreshHz)
    : 60;
  if (safeHz >= 90) {
    const capHz: number = Math.min(120, safeHz);
    return {
      expected: isFreeWindow ? capHz : 60,
      min: 60,
      max: capHz
    };
  }
  return {
    expected: 60,
    min: 60,
    max: 60
  };
}

/**
 * 计算单条弹幕离屏位图包围盒（预留描边、投影与本人发送胶囊的外扩边距，避免文字边缘或阴影被裁切）。
 */
export function computeDanmakuSpriteMetrics(
  textBoxWidthVp: number,
  fontPx: number,
  strokeWidth: number,
  strokeStyle: string,
  isSelf: boolean
): DanmakuSpriteMetrics {
  const safeW: number = Number.isFinite(textBoxWidthVp) && textBoxWidthVp > 0 ? textBoxWidthVp : 28;
  const safeFont: number = Number.isFinite(fontPx) && fontPx > 0 ? fontPx : 15;
  const clampedStroke: number = Math.max(0.5, Math.min(3.0, Number.isFinite(strokeWidth) ? strokeWidth : 1.4));
  const useShadow: boolean = strokeStyle === 'shadow' || strokeStyle === 'both';
  const shadowMargin: number = useShadow ? Math.ceil(Math.max(2, clampedStroke * 2.2) + 2) : 0;
  const strokeMargin: number = Math.ceil(clampedStroke * (safeFont / 15) + 1.5);
  const selfPadX: number = isSelf ? 8 : 0;
  const selfPadY: number = isSelf ? 5 : 0;
  const padX: number = Math.max(4, strokeMargin + shadowMargin + selfPadX);
  const padY: number = Math.max(4, strokeMargin + shadowMargin + selfPadY);
  const widthVp: number = Math.ceil(safeW + padX * 2);
  const heightVp: number = Math.ceil(safeFont * 1.32 + padY * 2);
  return {
    padX: padX,
    padY: padY,
    widthVp: widthVp,
    heightVp: heightVp
  };
}

/** 判定当前活跃弹幕是否适合生成 `OffscreenCanvas` 离屏位图缓存（贴纸、内联表情与超宽特例直接走实时绘制）。 */
export function shouldCacheDanmakuSprite(input: DanmakuSpriteEligibilityInput): boolean {
  if (input.isSticker || input.hasInlineSegments) {
    return false;
  }
  if (!Number.isFinite(input.textLength) || input.textLength <= 0 || input.textLength > 120) {
    return false;
  }
  const cap: number = (input.maxCacheEntries !== undefined && input.maxCacheEntries > 0)
    ? Math.floor(input.maxCacheEntries)
    : DANMAKU_SPRITE_CACHE_MAX_ENTRIES;
  if (input.currentCachedCount >= cap) {
    return false;
  }
  if (!Number.isFinite(input.widthVp) || !Number.isFinite(input.heightVp)) {
    return false;
  }
  return input.widthVp >= 12 &&
    input.widthVp <= DANMAKU_SPRITE_MAX_WIDTH_VP &&
    input.heightVp >= 12 &&
    input.heightVp <= DANMAKU_SPRITE_MAX_HEIGHT_VP;
}

/**
 * 决策弹幕样式/布局参数变化时是否需要销毁并重建活跃弹幕的 `OffscreenCanvas` 位图精灵：
 * - 仅当字形外观指纹（字号/描边/阴影/字重/字体/强制纯白/直播昵称/合并缩放）真实变化时返回 `true`；
 * - 字幕出现/消失或控制栏显隐触发的 `bottomAvoid` 变动、以及 `opacityLevel / displayArea / speedScale / topMargin / 屏蔽过滤`
 *   等纯布局参数变动一律返回 `false`，直接复用现有 GPU 位图，消除主线程单帧同步重建数十个离屏画布造成的卡顿。
 */
export function shouldRebuildDanmakuSpritesOnStyleChange(
  prevGlyphFp: string,
  nextGlyphFp: string
): boolean {
  if (prevGlyphFp === '' || nextGlyphFp === '') {
    return true;
  }
  return prevGlyphFp !== nextGlyphFp;
}

/**
 * 限制单个 VSync 帧内同步执行 `OffscreenCanvas -> ImageBitmap` 预栅格化的最大条数，
 * 避免高倍速（2.0x/3.0x）密集生成或刚松手恢复 1.0x 时集中创建离屏纹理超支主线程帧预算；
 * 超出配额的弹幕当帧走轻量直绘，后续帧按配额渐进补齐位图缓存。
 */
export function canBuildDanmakuSpriteInFrame(
  builtInCurrentFrame: number,
  maxPerFrame: number = DANMAKU_SPRITE_MAX_BUILDS_PER_FRAME
): boolean {
  const safeBuilt: number = Number.isFinite(builtInCurrentFrame) && builtInCurrentFrame >= 0
    ? Math.floor(builtInCurrentFrame)
    : 0;
  const safeBudget: number = Number.isFinite(maxPerFrame) && maxPerFrame > 0
    ? Math.floor(maxPerFrame)
    : DANMAKU_SPRITE_MAX_BUILDS_PER_FRAME;
  return safeBuilt < safeBudget;
}
