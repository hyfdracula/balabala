/**
 * 全屏大图查看器尺寸结算与 Hero 目标框防抖动纯逻辑模块（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）。
 *
 * 鸿蒙 ArkUI Image.onComplete 运行期边界实证：
 * - loadingStatus === 0（数据已加载、尚未解码绘制）时，ArkUI 会将 contentWidth / contentHeight 临时填成
 *   满屏组件尺寸（如 1308x2880），而 width / height 已是图片源尺寸；
 * - 仅当 loadingStatus === 1（或未提供 status 的旧兼容回调）时，contentWidth / contentHeight 才代表
 *   ImageFit.Contain + orientation 旋正后的真实绘制尺寸。
 */

export interface BigImageCompleteSizeResult {
  width: number;
  height: number;
  isDecoded: boolean;
  usedDrawnSize: boolean;
}

export interface BigImageSizeEntry {
  width: number;
  height: number;
}

export const BIG_IMAGE_THUMB_RATIO_EPS: number = 0.03;
export const BIG_IMAGE_HERO_RETARGET_EPS_VP: number = 1.5;

/**
 * 解析主图 Image.onComplete 的有效自然宽高：
 * - 仅在 loadingStatus === 1（或 undefined）时采信 contentWidth / contentHeight；
 * - loadingStatus === 0 时严禁采信 contentWidth / contentHeight，避免将满屏组件尺寸误报为竖长图，
 *   引发 Hero 展开框先暴涨至全屏再在 st=1 时回缩。
 */
export function resolveBigImageMainCompleteSize(
  rawWidth: number,
  rawHeight: number,
  contentWidth: number,
  contentHeight: number,
  loadingStatus: number | undefined,
  swapsAxes: boolean,
  hasExistingNaturalSize: boolean
): BigImageCompleteSizeResult {
  const isDecoded: boolean = loadingStatus === undefined || loadingStatus === 1;
  const hasDrawnSize: boolean = isDecoded &&
    Number.isFinite(contentWidth) && Number.isFinite(contentHeight) &&
    contentWidth > 0 && contentHeight > 0;
  const useRawFallback: boolean = !hasDrawnSize && (isDecoded || !hasExistingNaturalSize);
  const orientedW: number = swapsAxes ? rawHeight : rawWidth;
  const orientedH: number = swapsAxes ? rawWidth : rawHeight;
  const effW: number = hasDrawnSize ? contentWidth : (useRawFallback ? orientedW : 0);
  const effH: number = hasDrawnSize ? contentHeight : (useRawFallback ? orientedH : 0);
  const valid: boolean = Number.isFinite(effW) && Number.isFinite(effH) && effW > 0 && effH > 0;
  return {
    width: valid ? effW : 0,
    height: valid ? effH : 0,
    isDecoded: isDecoded,
    usedDrawnSize: valid && hasDrawnSize
  };
}

/**
 * 解析底层缩略图 Image.onComplete 的有效自然宽高：
 * - 仅在 loadingStatus === 1（或 undefined）时采信 contentWidth / contentHeight；
 * - loadingStatus === 0 时回退至源图 width / height，杜绝同样将满屏组件尺寸上报给 Hero 容器。
 */
export function resolveBigImageThumbCompleteSize(
  rawWidth: number,
  rawHeight: number,
  contentWidth: number,
  contentHeight: number,
  loadingStatus: number | undefined
): BigImageCompleteSizeResult {
  const isDecoded: boolean = loadingStatus === undefined || loadingStatus === 1;
  const hasDrawnSize: boolean = isDecoded &&
    Number.isFinite(contentWidth) && Number.isFinite(contentHeight) &&
    contentWidth > 0 && contentHeight > 0;
  const effW: number = hasDrawnSize ? contentWidth : rawWidth;
  const effH: number = hasDrawnSize ? contentHeight : rawHeight;
  const valid: boolean = Number.isFinite(effW) && Number.isFinite(effH) && effW > 0 && effH > 0;
  return {
    width: valid ? effW : 0,
    height: valid ? effH : 0,
    isDecoded: isDecoded,
    usedDrawnSize: valid && hasDrawnSize
  };
}

/**
 * 判断缩略图二次回调是否需要覆盖已知自然尺寸：
 * - 主图已解码完成（hdLoaded）且已有有效尺寸时直接忽略，防止旧缩略图回写；
 * - 首次记录（prev <= 0）必定采纳；
 * - 仅当解码态（isDecoded）且宽高比偏差超过阈值（如非 BFS 原图经 EXIF 旋正后）才更新，避免无意义重算。
 */
export function shouldApplyBigImageThumbSize(
  prevW: number,
  prevH: number,
  nextW: number,
  nextH: number,
  isDecoded: boolean,
  hdLoaded: boolean
): boolean {
  if (!Number.isFinite(nextW) || !Number.isFinite(nextH) || nextW <= 0 || nextH <= 0) {
    return false;
  }
  const hasPrev: boolean = Number.isFinite(prevW) && Number.isFinite(prevH) && prevW > 0 && prevH > 0;
  if (hdLoaded && hasPrev) {
    return false;
  }
  if (!hasPrev) {
    return true;
  }
  if (!isDecoded) {
    return false;
  }
  const prevRatio: number = prevW / prevH;
  const nextRatio: number = nextW / nextH;
  return Math.abs(prevRatio - nextRatio) > BIG_IMAGE_THUMB_RATIO_EPS;
}

/**
 * 判断大图 Hero 展开期间收到新的自然尺寸后，是否需要重新发起 animateTo 重定位：
 * - 首帧 16ms 展开动画尚未启动（heroOpenStarted=false）时返回 false，由 16ms 启动拍直接采用最新尺寸，避免双轨竞态；
 * - 当前目标框已在 1.5vp 误差内且圆角已归零时返回 false，避免原图加载完成后重复触发动画并推迟交接。
 */
export function shouldRetargetHeroImageBox(
  curX: number,
  curY: number,
  curW: number,
  curH: number,
  curRadius: number,
  targetX: number,
  targetY: number,
  targetW: number,
  targetH: number,
  heroOpenStarted: boolean
): boolean {
  if (!heroOpenStarted) {
    return false;
  }
  if (
    Math.abs(curX - targetX) < BIG_IMAGE_HERO_RETARGET_EPS_VP &&
    Math.abs(curY - targetY) < BIG_IMAGE_HERO_RETARGET_EPS_VP &&
    Math.abs(curW - targetW) < BIG_IMAGE_HERO_RETARGET_EPS_VP &&
    Math.abs(curH - targetH) < BIG_IMAGE_HERO_RETARGET_EPS_VP &&
    curRadius === 0
  ) {
    return false;
  }
  return true;
}

/**
 * 有界图片自然尺寸缓存（LRU 语义，供缩略图列表预记录真实比例，消除方形缩略图首帧按 1:1 猜测目标框）。
 */
export class BigImageSizeCache {
  private readonly maxEntries: number;
  private readonly store: Map<string, BigImageSizeEntry> = new Map<string, BigImageSizeEntry>();

  constructor(maxEntries: number = 256) {
    this.maxEntries = maxEntries > 0 ? Math.floor(maxEntries) : 256;
  }

  record(url: string, width: number, height: number): void {
    if (url === '' || !Number.isFinite(width) || !Number.isFinite(height) || width <= 0 || height <= 0) {
      return;
    }
    if (this.store.has(url)) {
      this.store.delete(url);
    } else if (this.store.size >= this.maxEntries) {
      const first: IteratorResult<string> = this.store.keys().next();
      if (!first.done && first.value !== undefined) {
        this.store.delete(first.value);
      }
    }
    this.store.set(url, { width: width, height: height });
  }

  get(url: string): BigImageSizeEntry | null {
    if (url === '') {
      return null;
    }
    const hit: BigImageSizeEntry | undefined = this.store.get(url);
    if (hit === undefined) {
      return null;
    }
    // 命中刷新 LRU 顺序
    this.store.delete(url);
    this.store.set(url, hit);
    return hit;
  }

  size(): number {
    return this.store.size;
  }

  clear(): void {
    this.store.clear();
  }
}
