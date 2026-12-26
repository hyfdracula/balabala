import { HeroRectVp } from '../../common/HeroTransition';
import { PAGE_SPEED_ELEGANT, PAGE_SPEED_FAST, normalizePageSpeed } from '../../common/PageTransitionPolicy';

/**
 * 视频卡片 <-> 播放页一镜到底双向过渡编排与防闪烁纯逻辑策略（零 HarmonyOS SDK 依赖，支持 Node 单测直跑）：
 * 1. 进/退场封面飞行计划（PlayerHeroFlyerPlan）：
 *    - 源封面与目标舞台宽高比近乎一致（ratioDiff <= 1.02）时采用纯 GPU 等比缩放；
 *    - 存在比例差（如首页双列 1.72 / 三列 1.55 / 列表 1.61 -> 16:9 舞台）时对单叶飞行层采用无拉伸裁剪盒形变
 *      （scale=1 + boxW/boxH 平滑展开 + 真实圆形圆角插值），彻底杜绝封面拉伸与椭圆角畸变；
 * 2. 防闪眼睛时序编排（Push / Pop）：
 *    - 保持播放页根容器 scale=1 / ty=0，杜绝旧版 scale=0.96 + ty=24 将黑色顶栏下拉 41vp 露出亮色白缝；
 *    - 进场柔和幕布 + 封面先起飞再平滑揭幕播放页内容 + 状态栏反色对准封面贴顶时机；
 *    - 退场 38ms 上限异步捕获当前实播帧，在飞行前半程柔和交叉溶解回静态封面，彻底消除实时画面硬切封面；
 *    - 飞行层滞留至 >=86% 落位后再柔溶并配合 O(1) 源卡片隐藏/显露，消除半空重影与双图闪烁；
 * 3. 临界阻尼零过冲物理弹簧：灵动档采用阻尼 >= 0.95 的柔顺阻尼弹簧，告别欠阻尼撞边回弹与慢尾阻塞。
 */

export interface PlayerHeroFlyerPlan {
  useBoxMorph: boolean;
  boxW: number;
  boxH: number;
  scaleX: number;
  scaleY: number;
  tx: number;
  ty: number;
  radius: number;
  fit: ImageFit;
}

export interface PlayerHeroSpringCurveParams {
  response: number;
  damping: number;
}

export interface PlayerHeroPushChoreography {
  scrimTargetAlpha: number;
  pageRevealDelayMs: number;
  pageRevealDurMs: number;
  overlayRevealDelayMs: number;
  overlayRevealDurMs: number;
  darkBarDelayMs: number;
  underlayScale: number;
  flyerBgColor: string;
  fallbackMs: number;
}

export interface PlayerHeroPopChoreography {
  scrimStartAlpha: number;
  pageExitDurMs: number;
  overlayExitDurMs: number;
  snapDissolveDelayMs: number;
  snapDissolveDurMs: number;
  flyTailDelayMs: number;
  flyTailDurMs: number;
  sourceRevealDelayMs: number;
  leaveDarkBarDelayMs: number;
  underlayStartScale: number;
  flyerBgColor: string;
  fallbackMs: number;
}

export interface HeroPopSurfaceSnapPolicy {
  shouldCapture: boolean;
  deadlineMs: number;
}

/** 独立共享封面飞行层在浅/暗色模式下的中性占位底色（与卡片 surface2 视觉一致，杜绝未落盘封面闪出纯黑块） */
export function resolvePlayerHeroFlyerBg(themeDark: boolean): string {
  return themeDark ? '#1A1A1E' : '#EAECEF';
}

/** 判定飞行层/舞台封面是否应启用同步解码（本地文件或已命中卡片内存解码缓存时首帧直出，零空帧闪黑） */
export function shouldSyncLoadHeroCover(coverSrc: string, memoryDecodedReady: boolean): boolean {
  if (coverSrc === '') {
    return false;
  }
  return coverSrc.startsWith('file://') || memoryDecodedReady;
}

/** 计算视频卡片 <-> 播放页双向临界阻尼物理弹簧参数（零过冲回弹、三档速度严格单调） */
export function resolvePlayerHeroCurveParams(speed: string | undefined, isPush: boolean): PlayerHeroSpringCurveParams {
  const s: string = normalizePageSpeed(speed);
  if (isPush) {
    if (s === PAGE_SPEED_FAST) {
      return { response: 0.24, damping: 0.97 };
    }
    if (s === PAGE_SPEED_ELEGANT) {
      return { response: 0.62, damping: 0.95 };
    }
    return { response: 0.38, damping: 0.96 };
  }
  if (s === PAGE_SPEED_FAST) {
    return { response: 0.22, damping: 0.98 };
  }
  if (s === PAGE_SPEED_ELEGANT) {
    return { response: 0.56, damping: 0.96 };
  }
  return { response: 0.34, damping: 0.97 };
}

/**
 * 计算源封面矩形与目标播放舞台之间的无拉伸飞行方案：
 * - 非强制 Contain 且比例几乎一致（ratioDiff <= 1.02）时采用纯 GPU 等比缩放 + renderGroup；
 * - 存在可见比例差（ratioDiff <= 1.65）时采用无拉伸单叶裁剪盒形变（boxMorph + Cover），保持圆角正圆与画面零畸变；
 * - 超大比例差（如竖版 0.74 番剧海报）或强制 Contain（应用内小窗）时采用 boxMorph + Contain，落位后与舞台 Contain 零跳变衔接。
 */
export function resolvePlayerHeroFlyerPlan(
  srcRect: HeroRectVp,
  srcRadiusVp: number,
  dstRect: HeroRectVp,
  forceContain: boolean = false
): PlayerHeroFlyerPlan {
  const dstW: number = Math.max(1, dstRect.width);
  const dstH: number = Math.max(1, dstRect.height);
  const srcW: number = Math.max(1, srcRect.width);
  const srcH: number = Math.max(1, srcRect.height);
  const safeRadius: number = Math.max(0, srcRadiusVp);
  const srcAspect: number = srcW / srcH;
  const dstAspect: number = dstW / dstH;
  const ratioDiff: number = Math.max(srcAspect / Math.max(0.05, dstAspect), dstAspect / Math.max(0.05, srcAspect));

  if (!forceContain && ratioDiff <= 1.02) {
    const uScale: number = Math.max(0.08, Math.min(1.8, (srcW / dstW + srcH / dstH) * 0.5));
    return {
      useBoxMorph: false,
      boxW: dstW,
      boxH: dstH,
      scaleX: uScale,
      scaleY: uScale,
      tx: srcRect.left,
      ty: srcRect.top,
      radius: Math.min(56, Math.max(0, safeRadius / Math.max(0.12, uScale))),
      fit: ImageFit.Cover
    };
  }

  const useContain: boolean = forceContain || ratioDiff > 1.65;
  return {
    useBoxMorph: true,
    boxW: srcW,
    boxH: srcH,
    scaleX: 1,
    scaleY: 1,
    tx: srcRect.left,
    ty: srcRect.top,
    radius: safeRadius,
    fit: useContain ? ImageFit.Contain : ImageFit.Cover
  };
}

/** 计算进场（首页卡片 -> 播放页）柔化防闪时序编排 */
export function resolvePlayerHeroPushChoreography(
  pushDurMs: number,
  themeDark: boolean
): PlayerHeroPushChoreography {
  const dur: number = Number.isFinite(pushDurMs) && pushDurMs > 80 ? Math.round(pushDurMs) : 400;
  return {
    scrimTargetAlpha: themeDark ? 0.28 : 0.14,
    pageRevealDelayMs: Math.max(20, Math.round(dur * 0.22)),
    pageRevealDurMs: Math.max(105, Math.round(dur * 0.68)),
    overlayRevealDelayMs: Math.max(36, Math.round(dur * 0.34)),
    overlayRevealDurMs: Math.max(95, Math.round(dur * 0.56)),
    darkBarDelayMs: Math.max(32, Math.round(dur * 0.40)),
    underlayScale: 0.972,
    flyerBgColor: resolvePlayerHeroFlyerBg(themeDark),
    fallbackMs: dur + 340
  };
}

/** 计算退场（播放页 -> 首页卡片 / 小窗）防硬切与防闪眼时序编排 */
export function resolvePlayerHeroPopChoreography(
  closeDurMs: number,
  themeDark: boolean,
  toPip: boolean,
  hasLiveSnap: boolean
): PlayerHeroPopChoreography {
  const dur: number = Number.isFinite(closeDurMs) && closeDurMs > 80 ? Math.round(closeDurMs) : 350;
  const doDissolve: boolean = !toPip && hasLiveSnap;
  return {
    scrimStartAlpha: themeDark ? 0.26 : 0.13,
    pageExitDurMs: Math.max(95, Math.round(dur * 0.62)),
    overlayExitDurMs: Math.max(68, Math.round(dur * 0.38)),
    snapDissolveDelayMs: doDissolve ? Math.max(14, Math.round(dur * 0.08)) : 0,
    snapDissolveDurMs: doDissolve ? Math.max(82, Math.round(dur * 0.46)) : 0,
    flyTailDelayMs: Math.max(0, Math.round(dur * 0.86)),
    flyTailDurMs: Math.max(42, Math.round(dur * 0.16)),
    sourceRevealDelayMs: Math.max(0, Math.round(dur * 0.82)),
    leaveDarkBarDelayMs: Math.max(28, Math.round(dur * 0.36)),
    underlayStartScale: 0.972,
    flyerBgColor: resolvePlayerHeroFlyerBg(themeDark),
    fallbackMs: dur + 320
  };
}

/**
 * 判定退场瞬间是否异步捕获当前实播视频帧用于平滑交叉溶解：
 * - 返回卡片且已出首帧（非听视频）时启用 38ms 紧上限异步截屏，避免实播画面瞬间硬切静态封面；
 * - 缩入应用内小窗时保留 70ms 截屏上限；未出首帧或无有效 Surface 时直接跳过零延迟退场。
 */
export function resolveHeroPopSurfaceSnapPolicy(
  forPip: boolean,
  firstFrameReady: boolean,
  audioOnlyMode: boolean,
  hasSurfaceId: boolean
): HeroPopSurfaceSnapPolicy {
  if (audioOnlyMode || !firstFrameReady || !hasSurfaceId) {
    return { shouldCapture: false, deadlineMs: 0 };
  }
  return {
    shouldCapture: true,
    deadlineMs: forPip ? 70 : 38
  };
}
