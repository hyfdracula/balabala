import { UIContext } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { HeroRectVp, HeroSourceSnapshot, HeroTransition } from '../../common/HeroTransition';
import { Motion } from '../../common/Motion';
import { HeroPushHandoffSpec, resolveHeroPushHandoffSpec } from '../../common/PageTransitionPolicy';
import { avToBv } from '../../core/net/Md5';
import { computeVideoRenderBox, resolveEffectiveVideoAspectMode, VideoRenderBox } from '../../core/player/PlaybackTransport';

export {
  STORY_CARD_HERO_MIGRATION_KEY,
  STORY_CARD_HERO_TRANSITION_DEFAULT,
  StoryCardHeroMigrationResult,
  normalizeStoryCardHeroTransition,
  resolveStoryCardHeroMigration,
  storyCardHeroMorePillText,
  storyCardHeroStatusSubtitle,
  storyCardHeroToggleToast,
  storyResolveSlideCoverFit,
  storyShouldUseCardHeroTransition
} from './StoryCardHeroPolicy';

export const STORY_HERO_MODE_NONE: string = 'none';
export const STORY_HERO_MODE_ORB: string = 'orb';
export const STORY_HERO_MODE_CARD: string = 'card';

/**
 * 卡片 -> Story 一镜到底封面飞行方案：
 * - 当源卡片封面与 Story 目标舞台宽高比接近（ratioDiff <= 1.48，如 16:10 卡片 -> 16:9 横屏 Story）时，
 *   采用与 PlayerPage 一致的纯 GPU 固定尺寸 + scaleX/scaleY/translate 方案（零布局重排、120Hz renderGroup 合批）；
 * - 当源卡片与目标舞台宽高比差异较大（如 16:10 横向卡片 -> 9:16 竖屏 Story 或 fill 全屏铺满）时，
 *   对单叶封面容器采用无失真裁剪盒形变（scale=1 + boxW/boxH 同步展开 + ImageFit.Cover），避免拉伸或首帧留白。
 */
export interface StoryCardFlyerPlan {
  useBoxMorph: boolean;
  scaleX: number;
  scaleY: number;
  tx: number;
  ty: number;
  radius: number;
  fit: ImageFit;
}

/** 构造与 VideoCardView / MorphVideoCard / DynamicCardView 一致的 Story 首条视频匹配键 */
export function storyResolveHeroEntryMatchKey(bvid: string, aid: number, roomId: number = 0): string {
  const bv: string = bvid !== '' ? bvid : (aid > 0 ? avToBv(aid) : '');
  return HeroTransition.playerMatchKey(bv, roomId);
}

/**
 * 竖屏 Story 画面纵向视觉上移量纯计算（StoryPage 布局与一镜到底落位共用单一真源）：
 * - 非满高画面上移至顶部返回栏与底部信息/弹幕/进度栏之间的视觉安全区中点；
 * - 开关纯净沉浸模式保持与常规态一致的画面纵向位置（不因进退纯净归零导致 34~48vp 上下跳动），
 *   同时为纯净模式底部进度条自然留出画面下沿黑边空间；
 * - 严格不侵入 topInset 且不超过舞台高度 11%；fill / stretch / VR 模式下归零。
 */
export function storyComputeSlideShiftUp(
  stageH: number,
  renderH: number,
  topInset: number,
  bottomInset: number,
  aspectMode: string,
  _pureImmersiveMode: boolean,
  vrActive: boolean
): number {
  if (
    aspectMode === 'fill' ||
    aspectMode === 'stretch' ||
    vrActive ||
    !Number.isFinite(stageH) ||
    stageH <= 100
  ) {
    return 0;
  }
  const slack: number = stageH - renderH;
  if (slack <= 2) {
    return 0;
  }
  const halfSlack: number = slack * 0.5;
  const topSafeMin: number = Math.max(0, Number.isFinite(topInset) ? topInset : 0);
  const maxShiftUp: number = Math.max(0, halfSlack - topSafeMin);
  if (maxShiftUp <= 0) {
    return 0;
  }
  const topReserve: number = topSafeMin + 40;
  const bottomSafe: number = Math.max(0, Number.isFinite(bottomInset) ? bottomInset : 0);
  const bottomReserve: number = bottomSafe + 156;
  const rawShiftUp: number = (bottomReserve - topReserve) * 0.5;
  if (rawShiftUp <= 0) {
    return 0;
  }
  const capByStage: number = stageH * 0.11;
  return Math.floor(Math.min(rawShiftUp, maxShiftUp, capByStage));
}

/**
 * 计算卡片一镜到底飞入/飞出 StoryPage 时视频/封面在舞台上的精确可见矩形（单位：vp）：
 * - 已知视频真实分辨率（首页卡片或已出首帧）时，严格对齐 StorySlideSurface 的 renderBox + slideShiftUp；
 * - 未携带视频分辨率（搜索/动态/历史/收藏等入口首帧）时，按 StoryPage 首帧同款 shiftUp 与源封面比例推算
 *   ImageFit.Contain 封面落位矩形，保证直板/折叠屏/平板/横竖屏均零跳变衔接。
 */
export function storyComputeHeroStageRect(
  winW: number,
  winH: number,
  topInset: number,
  bottomInset: number,
  videoW: number,
  videoH: number,
  aspectMode: string,
  pureImmersiveMode: boolean,
  vrActive: boolean,
  _srcRect: HeroRectVp | null = null
): HeroRectVp {
  const safeW: number = Number.isFinite(winW) && winW > 100 ? winW : 390;
  const safeH: number = Number.isFinite(winH) && winH > 100 ? winH : 844;
  const hasVideoDim: boolean = Number.isFinite(videoW) && videoW > 0 && Number.isFinite(videoH) && videoH > 0;
  const effW: number = hasVideoDim ? videoW : 16;
  const effH: number = hasVideoDim ? videoH : 9;
  const effectiveMode: string = resolveEffectiveVideoAspectMode(aspectMode, safeW, safeH, effW, effH, true);
  if (effectiveMode === 'fill' || effectiveMode === 'stretch') {
    return {
      left: 0,
      top: 0,
      width: safeW,
      height: safeH
    };
  }
  const layoutBox: VideoRenderBox = computeVideoRenderBox(
    safeW,
    safeH,
    effW,
    effH,
    effectiveMode
  );
  const shiftUp: number = storyComputeSlideShiftUp(
    safeH,
    layoutBox.h,
    topInset,
    bottomInset,
    effectiveMode,
    pureImmersiveMode,
    vrActive
  );
  const availH: number = Math.max(60, safeH - shiftUp * 2);
  const w: number = Math.max(24, Math.min(safeW, layoutBox.w));
  const h: number = Math.max(24, Math.min(availH, layoutBox.h));
  return {
    left: (safeW - w) * 0.5,
    top: (availH - h) * 0.5,
    width: w,
    height: h
  };
}

/** 计算源卡片封面与目标 Story 舞台之间的飞行变换方案 */
export function storyComputeCardFlyerPlan(
  srcRect: HeroRectVp,
  srcRadiusVp: number,
  dstRect: HeroRectVp
): StoryCardFlyerPlan {
  const dstW: number = Math.max(1, dstRect.width);
  const dstH: number = Math.max(1, dstRect.height);
  const srcW: number = Math.max(1, srcRect.width);
  const srcH: number = Math.max(1, srcRect.height);
  const srcAspect: number = srcW / srcH;
  const dstAspect: number = dstW / dstH;
  const ratioDiff: number = Math.max(srcAspect / Math.max(0.05, dstAspect), dstAspect / Math.max(0.05, srcAspect));
  if (ratioDiff <= 1.48) {
    const sx: number = Math.max(0.08, Math.min(1.8, srcW / dstW));
    const sy: number = Math.max(0.08, Math.min(1.8, srcH / dstH));
    const minS: number = Math.max(0.12, Math.min(sx, sy));
    return {
      useBoxMorph: false,
      scaleX: sx,
      scaleY: sy,
      tx: srcRect.left,
      ty: srcRect.top,
      radius: Math.min(56, Math.max(0, srcRadiusVp / minS)),
      fit: ImageFit.Cover
    };
  }
  return {
    useBoxMorph: true,
    scaleX: 1,
    scaleY: 1,
    tx: srcRect.left,
    ty: srcRect.top,
    radius: Math.max(0, srcRadiusVp),
    // 超大宽高比差（如 16:10 横向卡片 -> 9:16 竖屏 Story，ratioDiff > 1.65）改用 Contain，
    // 消除横图封面整高放大 290% 裁切及飞行结束交接至底图 ImageFit.Contain 时的回缩跳变（对齐 PlayerHeroTransitionPolicy）
    fit: ratioDiff > 1.65 ? ImageFit.Contain : ImageFit.Cover
  };
}

/**
 * 判定 StoryPage 退出时是否可执行卡片一镜到底归位：
 * - 不限制 ownStackIndex === 0，支持从首页、搜索、UP 空间、动态、历史、收藏、稍后再看等任意层级归位；
 * - 仅当仍停留在入口视频（未滑走至其他视频）且窗口尺寸未发生旋转/分屏变更时启用，否则优雅回落系统退场。
 */
export function storyCanHeroPopToCard(
  heroMode: string,
  cardSnap: HeroSourceSnapshot | null,
  heroEnabled: boolean,
  currentIndex: number,
  initialIndex: number,
  currentMatchKey: string,
  curWinW: number,
  curWinH: number
): boolean {
  if (heroMode !== STORY_HERO_MODE_CARD || cardSnap === null || !heroEnabled) {
    return false;
  }
  if (currentIndex !== initialIndex) {
    return false;
  }
  if (currentMatchKey === '' || currentMatchKey !== cardSnap.matchKey) {
    return false;
  }
  if (Math.abs(curWinW - cardSnap.winW) > 6 || Math.abs(curWinH - cardSnap.winH) > 6) {
    return false;
  }
  return true;
}

export interface StoryOrbPushCallbacks {
  expandBox: () => void;
  fadeChrome: () => void;
  revealContent: () => void;
  onDone: () => void;
}

export interface StoryOrbPopCallbacks {
  collapseBox: () => void;
  hideContent: () => void;
  showOrbChrome: () => void;
  fadeShell: () => void;
  onDone: () => void;
}

/** 驱动底部 Story 圆钮 -> Story 一镜到底展开动画（返回兜底超时毫秒数，全面联动全局三档动画速度） */
export function runStoryOrbPushAnim(uiCtx: UIContext, cb: StoryOrbPushCallbacks): number {
  try {
    uiCtx.animateTo({
      curve: HeroTransition.searchOpenSpringFor(),
      expectedFrameRateRange: Motion.highPriorityFrameRate(),
      onFinish: () => {
        cb.onDone();
      }
    }, () => {
      cb.expandBox();
    });
    uiCtx.animateTo({
      duration: Motion.scaleDuration(175, undefined, 70),
      curve: Motion.smoothDecelFor(),
      expectedFrameRateRange: Motion.highPriorityFrameRate()
    }, () => {
      cb.fadeChrome();
    });
    uiCtx.animateTo({
      duration: Motion.scaleDuration(220, undefined, 85),
      delay: Motion.scaleDelay(65),
      curve: Motion.smoothDecelFor(),
      expectedFrameRateRange: Motion.highPriorityFrameRate()
    }, () => {
      cb.revealContent();
    });
  } catch (_e) {
    cb.onDone();
  }
  return Motion.scaleDuration(1020, undefined, 460);
}

/** 驱动 Story -> 底部 Story 圆钮一镜到底归位动画（返回兜底超时毫秒数，全面联动全局三档动画速度） */
export function runStoryOrbPopAnim(uiCtx: UIContext, cb: StoryOrbPopCallbacks): number {
  const closeDurMs: number = HeroTransition.playerCloseDuration(false);
  const tailDurMs: number = Math.max(48, Math.round(closeDurMs * 0.24));
  const useSpring: boolean = Motion.isFlagship();
  try {
    uiCtx.animateTo(useSpring ? {
      curve: HeroTransition.playerCloseCurveFor(),
      expectedFrameRateRange: Motion.highPriorityFrameRate(),
      onFinish: () => {
        cb.onDone();
      }
    } : {
      duration: closeDurMs,
      curve: HeroTransition.playerCloseCurveFor(),
      expectedFrameRateRange: Motion.highPriorityFrameRate(),
      onFinish: () => {
        cb.onDone();
      }
    }, () => {
      cb.collapseBox();
    });
    uiCtx.animateTo({
      duration: Math.max(60, Math.round(closeDurMs * 0.42)),
      curve: Motion.smoothDecelFor(),
      expectedFrameRateRange: Motion.highPriorityFrameRate()
    }, () => {
      cb.hideContent();
    });
    uiCtx.animateTo({
      duration: Math.max(70, Math.round(closeDurMs * 0.46)),
      delay: Math.max(24, Math.round(closeDurMs * 0.22)),
      curve: Motion.std,
      expectedFrameRateRange: Motion.highPriorityFrameRate()
    }, () => {
      cb.showOrbChrome();
    });
    uiCtx.animateTo({
      duration: tailDurMs,
      delay: Math.max(0, Math.round(closeDurMs * 0.76)),
      curve: Motion.std,
      expectedFrameRateRange: Motion.highPriorityFrameRate()
    }, () => {
      cb.fadeShell();
    });
  } catch (_e) {
    cb.onDone();
  }
  return closeDurMs + 340;
}

/** Story 卡片一镜到底独立共享封面飞行模型（@Observed + @ObjectLink 隔离 StoryPage 宿主重排） */
@Observed
export class StoryHeroFlyModel {
  active: boolean = false;
  coverSrc: string = '';
  syncLoadCover: boolean = false;
  boxW: number = 390;
  boxH: number = 220;
  scaleX: number = 1;
  scaleY: number = 1;
  tx: number = 0;
  ty: number = 0;
  radius: number = 0;
  opacity: number = 1;
  fit: ImageFit = ImageFit.Cover;
  useBoxMorph: boolean = false;
  revealing: boolean = false;
  popSnapOpacity: number = 1;
  popSnapFit: ImageFit = ImageFit.Contain;

  reset(): void {
    this.active = false;
    this.coverSrc = '';
    this.syncLoadCover = false;
    this.scaleX = 1;
    this.scaleY = 1;
    this.tx = 0;
    this.ty = 0;
    this.radius = 0;
    this.opacity = 1;
    this.fit = ImageFit.Cover;
    this.useBoxMorph = false;
    this.revealing = false;
    this.popSnapOpacity = 1;
    this.popSnapFit = ImageFit.Contain;
  }

  armCardPushStart(
    coverSrc: string,
    srcRect: HeroRectVp,
    dstRect: HeroRectVp,
    plan: StoryCardFlyerPlan,
    memoryDecodedReady: boolean = false
  ): void {
    this.coverSrc = coverSrc;
    this.syncLoadCover = coverSrc !== '' && (coverSrc.startsWith('file://') || memoryDecodedReady);
    this.useBoxMorph = plan.useBoxMorph;
    this.fit = plan.fit;
    this.boxW = plan.useBoxMorph ? srcRect.width : dstRect.width;
    this.boxH = plan.useBoxMorph ? srcRect.height : dstRect.height;
    this.scaleX = plan.scaleX;
    this.scaleY = plan.scaleY;
    this.tx = plan.tx;
    this.ty = plan.ty;
    this.radius = plan.radius;
    this.opacity = 1;
    this.revealing = false;
    this.popSnapOpacity = 0;
    this.popSnapFit = ImageFit.Contain;
    this.active = true;
  }

  applyCardPushEnd(dstRect: HeroRectVp): void {
    if (this.useBoxMorph) {
      this.boxW = dstRect.width;
      this.boxH = dstRect.height;
    } else {
      this.scaleX = 1;
      this.scaleY = 1;
    }
    this.tx = dstRect.left;
    this.ty = dstRect.top;
    this.radius = 0;
  }

  armCardPopStart(
    coverSrc: string,
    startRect: HeroRectVp,
    plan: StoryCardFlyerPlan,
    memoryDecodedReady: boolean = false,
    hasLiveSnap: boolean = false,
    snapFit: ImageFit = ImageFit.Contain
  ): void {
    this.coverSrc = coverSrc;
    this.syncLoadCover = coverSrc !== '' && (coverSrc.startsWith('file://') || memoryDecodedReady);
    this.useBoxMorph = plan.useBoxMorph;
    this.fit = plan.fit;
    this.boxW = startRect.width;
    this.boxH = startRect.height;
    this.scaleX = 1;
    this.scaleY = 1;
    this.tx = startRect.left;
    this.ty = startRect.top;
    this.radius = 0;
    this.opacity = 1;
    this.revealing = false;
    this.popSnapOpacity = hasLiveSnap ? 1 : 0;
    this.popSnapFit = snapFit;
    this.active = true;
  }

  applyCardPopEnd(targetRect: HeroRectVp, targetRadius: number, plan: StoryCardFlyerPlan): void {
    if (plan.useBoxMorph) {
      this.boxW = targetRect.width;
      this.boxH = targetRect.height;
      this.tx = targetRect.left;
      this.ty = targetRect.top;
      this.radius = targetRadius;
    } else {
      this.scaleX = plan.scaleX;
      this.scaleY = plan.scaleY;
      this.tx = plan.tx;
      this.ty = plan.ty;
      this.radius = plan.radius;
    }
  }
}

export interface StoryCardPushCallbacks {
  setScrim: (alpha: number) => void;
  revealContent: () => void;
  onDone: () => void;
}

export interface StoryCardPopCallbacks {
  setScrim: (alpha: number) => void;
  hideContent: () => void;
  onDone: () => void;
}

/** 判定 Story 舞台内部静止冻结帧是否渲染（卡片一镜到底飞行层已接管时隐藏，避免与飞行层重影） */
export function storyShouldRenderStagePopSnapOverlay(
  heroPopFrozen: boolean,
  isCurrentSlide: boolean,
  hasPopSnap: boolean,
  heroFlyActive: boolean
): boolean {
  return heroPopFrozen && isCurrentSlide && hasPopSnap && !heroFlyActive;
}

/** 计算 Story 卡片一镜到底退场视觉落位收敛窗口（ms），截断 curves.springMotion 超长亚像素尾段 */
export function resolveStoryCardPopVisualSettleMs(closeDurMs: number): number {
  const dur: number = Number.isFinite(closeDurMs) && closeDurMs > 80 ? Math.round(closeDurMs) : 350;
  const tailDelay: number = Math.max(0, Math.round(dur * 0.88));
  const tailDur: number = Math.max(42, Math.round(dur * 0.16));
  return tailDelay + tailDur + 16;
}

/** 驱动卡片 -> Story 一镜到底进场动画（返回兜底超时毫秒数，全面联动全局三档动画速度） */
export function runStoryCardPushAnim(
  uiCtx: UIContext,
  fly: StoryHeroFlyModel,
  dstRect: HeroRectVp,
  cb: StoryCardPushCallbacks
): number {
  const pushDurMs: number = HeroTransition.playerOpenDuration();
  const pageRevealDurMs: number = Math.max(105, Math.round(pushDurMs * 0.68));
  const pageRevealDelayMs: number = Math.max(20, Math.round(pushDurMs * 0.22));
  const useSpring: boolean = Motion.isFlagship();
  const handoff: HeroPushHandoffSpec = resolveHeroPushHandoffSpec(
    Motion.currentAnimSpeed(),
    AppStorage.get<string>('motionMode')
  );
  try {
    uiCtx.animateTo(useSpring ? {
      curve: HeroTransition.playerOpenCurveFor(),
      expectedFrameRateRange: Motion.highPriorityFrameRate(),
      onFinish: () => {
        cb.onDone();
      }
    } : {
      duration: pushDurMs,
      curve: HeroTransition.playerOpenCurveFor(),
      expectedFrameRateRange: Motion.highPriorityFrameRate(),
      onFinish: () => {
        cb.onDone();
      }
    }, () => {
      fly.applyCardPushEnd(dstRect);
      cb.setScrim(0.28);
      HeroTransition.applyActiveUnderlayScale(0.972);
    });
    uiCtx.animateTo({
      duration: pageRevealDurMs,
      delay: pageRevealDelayMs,
      curve: Motion.smoothDecelFor(),
      expectedFrameRateRange: Motion.highPriorityFrameRate()
    }, () => {
      cb.revealContent();
    });
  } catch (_e) {
    cb.onDone();
  }
  return handoff.fallbackMs;
}

/** 驱动 Story -> 卡片 一镜到底归位动画（返回兜底超时毫秒数，全面联动全局三档动画速度） */
export function runStoryCardPopAnim(
  uiCtx: UIContext,
  fly: StoryHeroFlyModel,
  targetRect: HeroRectVp,
  targetRadius: number,
  plan: StoryCardFlyerPlan,
  cb: StoryCardPopCallbacks,
  hasLiveSnap: boolean = false
): number {
  const closeDurMs: number = HeroTransition.playerCloseDuration(false);
  const pageExitDurMs: number = Math.max(95, Math.round(closeDurMs * 0.62));
  const flyTailDelayMs: number = Math.max(0, Math.round(closeDurMs * 0.88));
  const flyTailDurMs: number = Math.max(42, Math.round(closeDurMs * 0.16));
  const snapDissolveDelayMs: number = Math.max(14, Math.round(closeDurMs * 0.08));
  const snapDissolveDurMs: number = Math.max(82, Math.round(closeDurMs * 0.46));
  const useSpring: boolean = Motion.isFlagship();
  try {
    uiCtx.animateTo(useSpring ? {
      curve: HeroTransition.playerCloseCurveFor(),
      expectedFrameRateRange: Motion.highPriorityFrameRate(),
      onFinish: () => {
        cb.onDone();
      }
    } : {
      duration: closeDurMs,
      curve: HeroTransition.playerCloseCurveFor(),
      expectedFrameRateRange: Motion.highPriorityFrameRate(),
      onFinish: () => {
        cb.onDone();
      }
    }, () => {
      fly.applyCardPopEnd(targetRect, targetRadius, plan);
      cb.setScrim(0);
      HeroTransition.applyActiveUnderlayScale(1.0);
    });
    uiCtx.animateTo({
      duration: pageExitDurMs,
      curve: Motion.smoothDecelFor(),
      expectedFrameRateRange: Motion.highPriorityFrameRate()
    }, () => {
      cb.hideContent();
    });
    if (hasLiveSnap && fly.coverSrc !== '') {
      uiCtx.animateTo({
        duration: snapDissolveDurMs,
        delay: snapDissolveDelayMs,
        curve: Motion.smoothDecelFor(),
        expectedFrameRateRange: Motion.highPriorityFrameRate()
      }, () => {
        fly.popSnapOpacity = 0;
      });
    }
    uiCtx.animateTo({
      duration: flyTailDurMs,
      delay: flyTailDelayMs,
      curve: Motion.std,
      expectedFrameRateRange: Motion.highPriorityFrameRate()
    }, () => {
      fly.opacity = 0;
    });
  } catch (_e) {
    cb.onDone();
  }
  return closeDurMs + 320;
}

/** Story 卡片一镜到底共享封面飞行叠加层（空闲态零节点开销，飞行期 HitTestMode.None 零触控拦截） */
@Component
export struct StoryHeroFlyOverlay {
  @ObjectLink fly: StoryHeroFlyModel;
  @Prop popSnap: image.PixelMap | null = null;

  build() {
    if (this.fly.active) {
      Stack({ alignContent: Alignment.Center }) {
        if (this.fly.coverSrc !== '') {
          Image(this.fly.coverSrc)
            .width('100%')
            .height('100%')
            .objectFit(this.fly.fit)
            .syncLoad(this.fly.syncLoadCover)
        }
        if (this.popSnap !== null && (this.fly.coverSrc === '' || this.fly.popSnapOpacity > 0.001)) {
          Stack({ alignContent: Alignment.Center }) {
            Image(this.popSnap)
              .width('100%')
              .height('100%')
              .objectFit(this.fly.popSnapFit)
              .syncLoad(true)
          }
          .width('100%')
          .height('100%')
          .backgroundColor(this.fly.popSnapFit === ImageFit.Contain ? '#000000' : Color.Transparent)
          .opacity(this.fly.coverSrc === '' ? 1 : this.fly.popSnapOpacity)
        }
      }
      .width(this.fly.boxW)
      .height(this.fly.boxH)
      .backgroundColor(this.fly.fit === ImageFit.Contain ? '#000000' : '#1A1A1E')
      .borderRadius(this.fly.radius)
      .clip(true)
      .scale({ x: this.fly.scaleX, y: this.fly.scaleY, centerX: 0, centerY: 0 })
      .translate({ x: this.fly.tx, y: this.fly.ty })
      .opacity(this.fly.opacity)
      .renderGroup(!this.fly.useBoxMorph)
      .hitTestBehavior(HitTestMode.None)
    }
  }
}
