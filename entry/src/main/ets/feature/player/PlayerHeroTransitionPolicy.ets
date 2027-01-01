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

export interface PlayerHeroReturnCrop {
  scale: number;
  radius: number;
  x: number;
  y: number;
}

/**
 * 普通横版卡片退场保持舞台尺寸不变，沿较长的缩放轴等比缩小。
 * 两个同尺寸圆角框分别裁去两侧，内框移动整个差值，画面反移一半保持居中。
 * 仅改变合成属性。小窗、海报、分栏黑边与大比例差沿用原有形变方案。
 */
export function resolvePlayerHeroReturnCrop(
  plan: PlayerHeroFlyerPlan,
  stage: HeroRectVp
): PlayerHeroReturnCrop | null {
  if (!plan.useBoxMorph || plan.fit !== ImageFit.Cover || plan.boxW <= plan.boxH ||
    stage.width <= 0 || stage.height <= 0) {
    return null;
  }
  const sx: number = plan.boxW / stage.width;
  const sy: number = plan.boxH / stage.height;
  const scale: number = Math.max(sx, sy);
  if (!Number.isFinite(scale) || scale < 0.08 || scale >= 1 || Math.min(sx, sy) < scale * 0.8) {
    return null;
  }
  return {
    scale: scale,
    radius: plan.radius / scale,
    x: sx < sy ? Math.max(0, stage.width - plan.boxW / scale) : 0,
    y: sy < sx ? Math.max(0, stage.height - plan.boxH / scale) : 0
  };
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
  /** 视觉落位收敛窗口（ms）：截断 curves.springMotion 超长不可见亚像素尾段，飞行层淡出后立即交还首页触控 */
  visualSettleMs: number;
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

/**
 * 计算独立共享封面飞行层容器背景色：
 * - 当飞行层采用 `ImageFit.Contain`（竖屏/1:1/4:3/番剧海报等上下或左右存在留白区域）时，
 *   一律使用 `#000000` 与播放页黑色舞台严格对齐，根治浅色模式下飞行期露出大片 `#EAECEF` 灰边并在落位瞬间闪黑（#778）；
 * - 采用 `ImageFit.Cover` 铺满盒体时沿用中性卡片占位底色，兼顾未解码帧防黑块。
 */
export function resolvePlayerHeroFlyerSurfaceBg(themeDark: boolean, flyerFit: ImageFit): string {
  return flyerFit === ImageFit.Contain ? '#000000' : resolvePlayerHeroFlyerBg(themeDark);
}

/**
 * 判定一镜到底封面飞行层是否应强制采用 `ImageFit.Contain`，确保飞行落位与舞台首帧前封面填充模式严格一致，
 * 杜绝 4:3 / 1:1 / 21:9 / 竖屏分栏等场景飞行期 `Cover` 铺满、落位瞬间硬切回 `Contain` 引发封面二次跳变（#778）。
 */
export function shouldHeroFlyerForceContain(
  isBangumi: boolean,
  stageCoverFit: ImageFit,
  toPip: boolean = false
): boolean {
  return toPip || isBangumi || stageCoverFit === ImageFit.Contain;
}

/**
 * 解析播放页舞台首帧前静态封面来源（单会话锁定入场封面真源，#778）：
 * - 只要入场卡片/切集携带有效封面且未加载失败，优先保持该已解码封面不变，
 *   彻底根治一镜到底展开到位 +32ms 后因 `detail.cover`（`@960w.webp` 或与信息流不同的 `view.pic`）到达引发二次闪烁或换图；
 * - 仅在无入场封面（如深链/纯 BV 入口）或入场封面加载失败时回退 `detailCover`。
 */
export function resolvePlayerStageCoverSrc(
  entryCover: string,
  detailCover: string,
  entryCoverFailed: boolean = false
): string {
  if (!entryCoverFailed && entryCover !== '') {
    return entryCover;
  }
  if (detailCover !== '') {
    return detailCover;
  }
  return entryCover;
}

/**
 * 判定手动播放首帧前是否应锁定非全屏标准 16:9 封面舞台（#778）：
 * - 当会话处于待手动起播（`awaitingManualStart`）或省流/蜂窝流量确认拦截且尚未出首帧、非纯音频且无报错时返回 `true`；
 * - 用户点击播放后至首帧上屏（`firstFrameReady`）前的极短缓冲窗继续保持锁定（`wasHolding`），
 *   直到真正出帧隐藏封面后再无缝平滑展开竖屏/1:1 半屏舞台或 4:3/21:9 自适应视窗，
 *   彻底消除手动播放时封面展开到位后二次变形及 16:9 横图封面横在竖屏/4:3/1:1 舞台中间的问题。
 */
export function shouldHoldDefaultStageForManualCover(
  awaitingManualStart: boolean,
  wasHolding: boolean,
  firstFrameReady: boolean,
  audioOnlyMode: boolean,
  playError: string,
  dataSaverHold: boolean = false,
  cellularConfirmHold: boolean = false
): boolean {
  if (firstFrameReady || audioOnlyMode || playError !== '') {
    return false;
  }
  return awaitingManualStart || dataSaverHold || cellularConfirmHold || wasHolding;
}

/** 判定飞行层/舞台封面是否应启用同步解码（本地文件或已命中卡片内存解码缓存时首帧直出，零空帧闪黑） */
export function shouldSyncLoadHeroCover(coverSrc: string, memoryDecodedReady: boolean): boolean {
  if (coverSrc === '') {
    return false;
  }
  return coverSrc.startsWith('file://') || memoryDecodedReady;
}

/**
 * 判定首帧上屏时是否应以淡出方式交接舞台封面（#847）：
 * - 仅在首帧真正就绪、非听视频、非退场冻结帧、非减弱动效且存在可用封面时启用；
 * - 一镜到底飞行层仍覆盖舞台（heroFlyActive 且未进入 revealing）时交由英雄飞行层自身淡出衔接，
 *   避免在封面飞行层背后额外叠一层舞台封面产生双影。
 */
export function shouldCrossfadePlayerStageCover(
  firstFrameReady: boolean,
  audioOnlyMode: boolean,
  heroPopFrozen: boolean,
  heroFlyerOpaque: boolean,
  reduceMotion: boolean,
  hasCover: boolean
): boolean {
  if (!firstFrameReady || audioOnlyMode || heroPopFrozen || heroFlyerOpaque || reduceMotion || !hasCover) {
    return false;
  }
  return true;
}

/** 计算首帧上屏时舞台封面淡出时长（ms），避免首帧到达瞬间硬切（#847） */
export function resolvePlayerStageCoverFadeMs(speed?: string, reduceMotion: boolean = false): number {
  if (reduceMotion) {
    return 0;
  }
  const s: string = normalizePageSpeed(speed);
  if (s === PAGE_SPEED_FAST) {
    return 120;
  }
  if (s === PAGE_SPEED_ELEGANT) {
    return 230;
  }
  return 170;
}

/**
 * 计算播放页信息面板首次淡入时长（ms）：
 * - 一镜到底进场时先隐藏占位信息，待详情到位后再单次柔和淡入完整标题/互动数/简介，消除占位文案跳变（#847）；
 * - 减弱动效时直接呈现，不做额外淡入。
 */
export function resolvePlayerInfoPanelRevealFadeMs(speed?: string, reduceMotion: boolean = false): number {
  if (reduceMotion) {
    return 0;
  }
  const s: string = normalizePageSpeed(speed);
  if (s === PAGE_SPEED_FAST) {
    return 130;
  }
  if (s === PAGE_SPEED_ELEGANT) {
    return 240;
  }
  return 180;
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
  const flyTailDelayMs: number = Math.max(0, Math.round(dur * 0.88));
  const flyTailDurMs: number = Math.max(42, Math.round(dur * 0.16));
  const sourceRevealDelayMs: number = Math.max(0, Math.min(flyTailDelayMs - 6, Math.round(dur * 0.85)));
  const visualSettleMs: number = flyTailDelayMs + flyTailDurMs + 16;
  return {
    scrimStartAlpha: themeDark ? 0.26 : 0.13,
    pageExitDurMs: Math.max(95, Math.round(dur * 0.62)),
    overlayExitDurMs: Math.max(68, Math.round(dur * 0.38)),
    snapDissolveDelayMs: doDissolve ? Math.max(14, Math.round(dur * 0.08)) : 0,
    snapDissolveDurMs: doDissolve ? Math.max(82, Math.round(dur * 0.46)) : 0,
    flyTailDelayMs: flyTailDelayMs,
    flyTailDurMs: flyTailDurMs,
    sourceRevealDelayMs: sourceRevealDelayMs,
    leaveDarkBarDelayMs: Math.max(28, Math.round(dur * 0.36)),
    underlayStartScale: 0.972,
    flyerBgColor: resolvePlayerHeroFlyerBg(themeDark),
    visualSettleMs: visualSettleMs,
    fallbackMs: Math.max(dur + 320, visualSettleMs + 220)
  };
}

/**
 * 判定退场飞行层内实时视频截屏（heroPopSnap）的安全适配模式：
 * - 小窗归位或视频真实比例与起始舞台存在明显黑边差异（ratioDiff > 1.12，如 9:16 竖屏、4:3、21:9 在 16:9 舞台内）时，
 *   使用 ImageFit.Contain 与黑底承托实现第 0 帧像素级无跳变衔接，随后在飞行中柔和溶解露出下层 Cover 封面；
 * - 常规 16:9 横屏视频沿用 flyerFit，避免不必要黑边。
 */
export function resolvePlayerHeroPopSnapFit(
  videoW: number,
  videoH: number,
  stageW: number,
  stageH: number,
  flyerFit: ImageFit,
  toPip: boolean
): ImageFit {
  if (toPip) {
    return ImageFit.Contain;
  }
  if (!Number.isFinite(videoW) || videoW <= 16 || !Number.isFinite(videoH) || videoH <= 16) {
    return flyerFit;
  }
  if (!Number.isFinite(stageW) || stageW <= 20 || !Number.isFinite(stageH) || stageH <= 20) {
    return flyerFit;
  }
  const vidAspect: number = videoW / videoH;
  const stageAspect: number = stageW / stageH;
  const diff: number = Math.max(vidAspect / stageAspect, stageAspect / vidAspect);
  return diff > 1.12 ? ImageFit.Contain : flyerFit;
}

/**
 * 判定舞台内部静止冻结帧图层是否应继续渲染：
 * - 当独立飞行层（heroFlyActive）已接管退场实播帧飞行时，必须隐藏舞台内重复的静止冻结帧，
 *   彻底根治顶部残留一帧静止画面慢慢淡出、同时另一份画面飞向首页卡片的双影跳变。
 */
export function shouldRenderStagePopSnapOverlay(
  heroPopFrozen: boolean,
  hasPopSnap: boolean,
  audioOnlyMode: boolean,
  heroFlyActive: boolean
): boolean {
  return heroPopFrozen && hasPopSnap && !audioOnlyMode && !heroFlyActive;
}

/**
 * 判定播放页/直播间退出（含一镜到底与非一镜到底右滑退场）是否应在 onHidden 阶段延后释放
 * 窗口方向、深色状态栏、广色域与首页预缓存恢复，避开退场第 0 帧重型窗口 IPC 抢占动画首帧。
 */
export function shouldDeferPlayerPopSideEffects(
  popCommitted: boolean,
  heroPopDeferTeardown: boolean,
  heroActive: boolean
): boolean {
  return popCommitted && (heroPopDeferTeardown || heroActive);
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

/**
 * 判定一镜到底进场（Hero Push）首帧是否应延后登记 `SafeArea.enterPlayerOrientationScope`（即写 `playerRouteActive = true`）：
 * - 写入 `playerRouteActive = true` 会同步唤醒底层 ShellPage 与首页/动态/我的/听四张宿主页的 @Watch；
 * - 进场 Hero 期间首页正作为底图执行纯 GPU 景深微缩，延后至 Hero 落稳后再同步该全局标记可削减首帧主线程尖峰。
 */
export function shouldDeferPlayerScopeEntryDuringHeroPush(
  heroActive: boolean,
  isFullscreen: boolean,
  adoptedFromPip: boolean
): boolean {
  return heroActive && !isFullscreen && !adoptedFromPip;
}

/**
 * 判定一镜到底进场首帧是否应将 `avCtrl.ensureCreated()`（原生 AVPlayer 创建及 11 路 NAPI 回调绑定）
 * 错峰 32ms 避开 aboutToAppear 第 0 帧建树竞争（PlayPreloadCache 网络流预热仍于 0ms 并行起飞）。
 */
export function shouldDeferAvPlayerCreateOnHeroPush(
  heroActive: boolean,
  adoptedFromPip: boolean
): boolean {
  return heroActive && !adoptedFromPip;
}

/**
 * 计算一镜到底进场时 XComponent 视频 Surface 挂载的有效避峰延迟（ms）：
 * - 鸿蒙实测中，在 Hero 飞行前半程（64ms）挂载 XComponent 会同步触发 `RSSurfaceNode::Create` + `APS_MANAGER`
 *   IPC 造成 ~196ms 主线程卡顿，且翻动 `renderGroup(true -> false)` 触发半透明阶段全屏 SaveLayer；
 * - 将挂载点顺延至视觉落位约 78% 处（封面已临近贴顶、页面不透明度接近 1），确保全程零飞行中段卡顿且不拖慢起播。
 */
export function resolveHeroPushEffectiveSurfaceMountDelayMs(
  specSurfaceMountDelayMs: number,
  visualSettleMs: number,
  useSpring: boolean
): number {
  const base: number = Number.isFinite(specSurfaceMountDelayMs) && specSurfaceMountDelayMs > 0
    ? Math.round(specSurfaceMountDelayMs)
    : 64;
  const settle: number = Number.isFinite(visualSettleMs) && visualSettleMs > 120
    ? Math.round(visualSettleMs)
    : 340;
  const target: number = Math.round(settle * (useSpring ? 0.78 : 0.74));
  return Math.max(base, Math.min(settle - 28, target));
}
