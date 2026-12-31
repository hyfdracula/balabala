import { componentUtils, curves, FrameNode, UIContext } from '@kit.ArkUI';
import { AppCtx } from './AppCtx';
import { BigImageSizeCache, BigImageSizeEntry } from './BigImageSizeRules';
import { nextMonotonicBigImageTick, resolveHeroMeasuredRectVp } from './BigImageViewerRules';
import { DiagLog } from './DiagLog';
import { ANIM_SPEED_ELEGANT, ANIM_SPEED_FAST, Motion } from './Motion';
import { HeroSpringPairSpec, resolveHeroSpringSpec } from './PageTransitionPolicy';
import { StorageKeys } from './StorageKeys';
import { PrefsStore } from '../core/storage/PrefsStore';

/** 窗口坐标系下的组件矩形（单位：vp） */
export interface HeroRectVp {
  left: number;
  top: number;
  width: number;
  height: number;
}

/** 视频卡片跳转播放页时捕获的源封面快照 */
export interface HeroSourceSnapshot {
  nodeId: string;
  matchKey: string;
  rect: HeroRectVp;
  radiusVp: number;
  winW: number;
  winH: number;
  capturedAt: number;
}

/** 播放页在 centerX=0 / centerY=0 锚点下与源封面像素对齐的变换与裁切参数 */
export interface HeroPlayerGeom {
  scale: number;
  tx: number;
  ty: number;
  clipW: number;
  clipH: number;
  innerX: number;
  innerY: number;
  radius: number;
}

/** 播放页注册给根 Navigation.customNavContentTransition 的转场代理回调 */
export interface HeroPlayerHandler {
  canPush: () => boolean;
  runPush: (proxy: NavigationTransitionProxy) => void;
  onPushEnded: () => void;
  canPop: () => boolean;
  runPop: (proxy: NavigationTransitionProxy) => void;
  onPopEnded: (ok?: boolean) => void;
}

/** 一镜到底期间被承托的底层页面最小 GPU 变换接口（避免与 PageTransitionEngine 循环依赖） */
export interface HeroUnderlaySurface {
  isReady(): boolean;
  setScaleOnly(scale: number, centerX: string): void;
  resetIdentity(): void;
}

/** 底部搜索圆钮跳转搜索页时捕获的源按钮快照 */
export interface HeroSearchSnapshot {
  nodeId: string;
  rect: HeroRectVp;
  radiusVp: number;
  winW: number;
  winH: number;
  dockSig: string;
  capturedAt: number;
}

/** 大图查看器打开时捕获的源缩略图快照 */
export interface BigImageOpenSnapshot {
  url: string;
  nodeId: string;
  rect: HeroRectVp | null;
  radiusVp: number;
  winW: number;
  winH: number;
  urls: string[];
  initialIndex: number;
  nodeIds: string[];
  clipNodeId?: string;
  openTick?: number;
}

interface PendingPlayerRegistration {
  handler: HeroPlayerHandler;
  registeredAt: number;
}

/**
 * 全站一镜到底共享元素转场协调中心：
 * 1. 视频卡片 -> PlayerPage：基于组件实时窗口坐标 + Navigation.customNavContentTransition，
 *    完整覆盖 NavBar（首页/动态/我的）与所有 NavDestination 子页到播放页的平滑展开与归位；
 * 2. 底部搜索圆钮 -> SearchPage：实时捕获悬浮搜索圆钮位置与圆角，点击后从圆钮位置弹出并平滑扩充至全屏，
 *    返回时自动收起键盘并平滑归位回圆钮（自动适配居中/分开底栏、迷你尺寸、智感握姿左右手与折叠屏/平板）；
 * 3. 图片缩略图 -> 全屏大图查看器：覆盖动态九宫格、动态详情、专栏正文与全部评论/楼中楼半模态抽屉，
 *    支持真实原图比例平滑裁切展开、下拉跟手缩放与归位回弹；
 * 4. 受「设置 -> 外观 -> 一镜到底转场」总开关统一控制，关闭时零介入，100% 保留默认系统转场。
 */
export class HeroTransition {
  private static idSeq: number = 0;
  private static bigImgOpenSeq: number = 0;
  private static pendingPlayer: HeroSourceSnapshot | null = null;
  private static pendingSearch: HeroSearchSnapshot | null = null;
  private static pendingStory: HeroSearchSnapshot | null = null;
  private static pendingBigImg: BigImageOpenSnapshot | null = null;
  private static imageSizeCache: BigImageSizeCache = new BigImageSizeCache(256);
  private static playerHandlers: Map<string, HeroPlayerHandler> = new Map<string, HeroPlayerHandler>();
  private static pendingPlayerHandler: PendingPlayerRegistration | null = null;
  private static searchHandlers: Map<string, HeroPlayerHandler> = new Map<string, HeroPlayerHandler>();
  private static pendingSearchHandler: PendingPlayerRegistration | null = null;
  private static storyHandlers: Map<string, HeroPlayerHandler> = new Map<string, HeroPlayerHandler>();
  private static pendingStoryHandler: PendingPlayerRegistration | null = null;
  private static activeNavFinish: (() => void) | null = null;
  private static activeNavKind: string = '';
  private static sourceVisListeners: Map<string, (hidden: boolean) => void> = new Map<string, (hidden: boolean) => void>();
  private static hiddenSourceNodeId: string = '';
  private static activeUnderlay: HeroUnderlaySurface | null = null;

  /** 卡片展开至播放页的舒展弹簧（临界阻尼柔顺收敛，零过冲撞边） */
  static readonly openSpring: ICurve = curves.interpolatingSpring(0, 1, 340, 29.5);
  /** 播放页一镜到底灵动档三档临界阻尼物理曲线（零过冲回弹，柔顺收束，避免撞边与拖尾阻塞首帧） */
  static readonly playerOpenSpring: ICurve = curves.springMotion(0.38, 0.96);
  static readonly playerOpenSpringElegant: ICurve = curves.springMotion(0.62, 0.95);
  static readonly playerOpenSpringFast: ICurve = curves.springMotion(0.24, 0.97);
  /** 播放页一镜到底经典档非线性变速进场曲线 */
  static readonly playerOpenCurve: ICurve = curves.cubicBezierCurve(0.22, 0.88, 0.30, 1.0);
  static readonly playerOpenCurveElegant: ICurve = curves.cubicBezierCurve(0.24, 0.80, 0.30, 1.0);
  static readonly playerOpenCurveFast: ICurve = curves.cubicBezierCurve(0.22, 0.90, 0.34, 1.0);
  /** 播放页内切换推荐视频与返回上一视频的柔顺临界阻尼 / 经典非线性曲线 */
  static readonly switchSpring: ICurve = curves.springMotion(0.36, 0.96);
  static readonly switchSpringElegant: ICurve = curves.springMotion(0.58, 0.95);
  static readonly switchSpringFast: ICurve = curves.springMotion(0.23, 0.97);
  static readonly switchCurve: ICurve = curves.cubicBezierCurve(0.22, 0.88, 0.30, 1.0);
  static readonly switchCurveElegant: ICurve = curves.cubicBezierCurve(0.24, 0.80, 0.32, 1.0);
  static readonly switchCurveFast: ICurve = curves.cubicBezierCurve(0.22, 0.90, 0.34, 1.0);
  /** 搜索/Story 圆钮弹出并平滑扩充至全屏的三档物理回弹弹簧（灵动档欠阻尼柔弹，经典档临界阻尼无过冲） */
  static readonly searchOpenSpring: ICurve = curves.interpolatingSpring(0, 1, 340, 29.5);
  static readonly searchOpenSpringElegant: ICurve = curves.interpolatingSpring(0, 1, 128, 17.6);
  static readonly searchOpenSpringFast: ICurve = curves.interpolatingSpring(0, 1, 960, 52.0);
  static readonly searchOpenClassic: ICurve = curves.interpolatingSpring(0, 1, 340, 36.9);
  static readonly searchOpenClassicElegant: ICurve = curves.interpolatingSpring(0, 1, 128, 22.6);
  static readonly searchOpenClassicFast: ICurve = curves.interpolatingSpring(0, 1, 960, 62.0);
  /** 播放页 / 搜索页 / Story / 大图归位至源元素的柔顺临界阻尼 / 经典收敛曲线 */
  static readonly closeSpring: ICurve = curves.springMotion(0.34, 0.97);
  static readonly closeSpringElegant: ICurve = curves.springMotion(0.56, 0.96);
  static readonly closeSpringFast: ICurve = curves.springMotion(0.22, 0.98);
  static readonly closeCurve: ICurve = curves.cubicBezierCurve(0.22, 0.88, 0.30, 1.0);
  static readonly closeCurveElegant: ICurve = curves.cubicBezierCurve(0.24, 0.80, 0.32, 1.0);
  static readonly closeCurveFast: ICurve = curves.cubicBezierCurve(0.24, 0.90, 0.34, 1.0);
  /** 大图展开的三档物理回弹弹簧（灵动档欠阻尼柔弹，经典档临界阻尼） */
  static readonly imageOpenSpring: ICurve = curves.interpolatingSpring(0, 1, 310, 28.2);
  static readonly imageOpenSpringElegant: ICurve = curves.interpolatingSpring(0, 1, 116, 16.8);
  static readonly imageOpenSpringFast: ICurve = curves.interpolatingSpring(0, 1, 860, 49.2);
  static readonly imageOpenClassic: ICurve = curves.interpolatingSpring(0, 1, 310, 35.2);
  static readonly imageOpenClassicElegant: ICurve = curves.interpolatingSpring(0, 1, 116, 21.5);
  static readonly imageOpenClassicFast: ICurve = curves.interpolatingSpring(0, 1, 860, 58.6);
  /** 视频全屏切入/切出专用非线性变速曲线（顺滑舒展、零突兀停顿） */
  static readonly fullscreenCurve: ICurve = curves.cubicBezierCurve(0.22, 0.88, 0.30, 1.0);
  static readonly fullscreenCurveElegant: ICurve = curves.cubicBezierCurve(0.24, 0.80, 0.32, 1.0);
  static readonly fullscreenCurveFast: ICurve = curves.cubicBezierCurve(0.22, 0.90, 0.34, 1.0);

  static playerOpenCurveFor(speed?: string, mode?: string): ICurve {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (Motion.isFlagship(mode)) {
      if (s === ANIM_SPEED_ELEGANT) {
        return HeroTransition.playerOpenSpringElegant;
      }
      if (s === ANIM_SPEED_FAST) {
        return HeroTransition.playerOpenSpringFast;
      }
      return HeroTransition.playerOpenSpring;
    }
    if (s === ANIM_SPEED_ELEGANT) {
      return HeroTransition.playerOpenCurveElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return HeroTransition.playerOpenCurveFast;
    }
    return HeroTransition.playerOpenCurve;
  }

  static playerOpenDuration(speed?: string): number {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    const spec: HeroSpringPairSpec = resolveHeroSpringSpec(s);
    return spec.openNominalMs;
  }

  static playerCloseCurveFor(speed?: string, mode?: string): ICurve {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (Motion.isFlagship(mode)) {
      if (s === ANIM_SPEED_ELEGANT) {
        return HeroTransition.closeSpringElegant;
      }
      if (s === ANIM_SPEED_FAST) {
        return HeroTransition.closeSpringFast;
      }
      return HeroTransition.closeSpring;
    }
    if (s === ANIM_SPEED_ELEGANT) {
      return HeroTransition.closeCurveElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return HeroTransition.closeCurveFast;
    }
    return HeroTransition.closeCurve;
  }

  static playerCloseDuration(toPip: boolean = false, speed?: string): number {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    const spec: HeroSpringPairSpec = resolveHeroSpringSpec(s);
    return toPip ? spec.pipCloseNominalMs : spec.closeNominalMs;
  }

  static switchCurveFor(speed?: string, mode?: string): ICurve {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (Motion.isFlagship(mode)) {
      if (s === ANIM_SPEED_ELEGANT) {
        return HeroTransition.switchSpringElegant;
      }
      if (s === ANIM_SPEED_FAST) {
        return HeroTransition.switchSpringFast;
      }
      return HeroTransition.switchSpring;
    }
    if (s === ANIM_SPEED_ELEGANT) {
      return HeroTransition.switchCurveElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return HeroTransition.switchCurveFast;
    }
    return HeroTransition.switchCurve;
  }

  static switchDuration(hasFlyer: boolean, speed?: string): number {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    const spec: HeroSpringPairSpec = resolveHeroSpringSpec(s);
    return hasFlyer ? spec.switchFlyNominalMs : spec.switchPlainNominalMs;
  }

  static searchOpenSpringFor(speed?: string, mode?: string): ICurve {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (!Motion.isFlagship(mode)) {
      if (s === ANIM_SPEED_ELEGANT) {
        return HeroTransition.searchOpenClassicElegant;
      }
      if (s === ANIM_SPEED_FAST) {
        return HeroTransition.searchOpenClassicFast;
      }
      return HeroTransition.searchOpenClassic;
    }
    if (s === ANIM_SPEED_ELEGANT) {
      return HeroTransition.searchOpenSpringElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return HeroTransition.searchOpenSpringFast;
    }
    return HeroTransition.searchOpenSpring;
  }

  static searchCloseDuration(speed?: string): number {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    const spec: HeroSpringPairSpec = resolveHeroSpringSpec(s);
    return spec.searchCloseNominalMs;
  }

  static imageOpenSpringFor(speed?: string, mode?: string): ICurve {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (!Motion.isFlagship(mode)) {
      if (s === ANIM_SPEED_ELEGANT) {
        return HeroTransition.imageOpenClassicElegant;
      }
      if (s === ANIM_SPEED_FAST) {
        return HeroTransition.imageOpenClassicFast;
      }
      return HeroTransition.imageOpenClassic;
    }
    if (s === ANIM_SPEED_ELEGANT) {
      return HeroTransition.imageOpenSpringElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return HeroTransition.imageOpenSpringFast;
    }
    return HeroTransition.imageOpenSpring;
  }

  static fullscreenCurveFor(speed?: string): ICurve {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return HeroTransition.fullscreenCurveElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return HeroTransition.fullscreenCurveFast;
    }
    return HeroTransition.fullscreenCurve;
  }

  static fullscreenDuration(speed?: string): number {
    return Motion.scaleDuration(285, speed, 105);
  }

  /** 登记当前在途的 Navigation 自定义转场收尾句柄，同时升格全局动画优先级防止后台预缓存抢占帧时间 */
  static beginNavTransition(kind: string, finishFn: () => void): void {
    HeroTransition.activeNavKind = kind;
    HeroTransition.activeNavFinish = finishFn;
    Motion.beginTransitionPriority('hero_nav', Motion.scaleDuration(1080, undefined, 460));
  }

  static endNavTransition(finishFn: () => void): void {
    if (HeroTransition.activeNavFinish === finishFn) {
      HeroTransition.activeNavFinish = null;
      HeroTransition.activeNavKind = '';
      Motion.endTransitionPriority('hero_nav');
    }
  }

  /** O(1) 注册视频卡片源封面显隐监听，转场在途仅隐藏单个源卡片杜绝重影，零全列表广播开销 */
  static registerSourceVisibility(nodeId: string, cb: (hidden: boolean) => void): void {
    if (nodeId === '') {
      return;
    }
    HeroTransition.sourceVisListeners.set(nodeId, cb);
    if (HeroTransition.hiddenSourceNodeId === nodeId) {
      try {
        cb(true);
      } catch (_e) {
      }
    }
  }

  static unregisterSourceVisibility(nodeId: string, cb?: (hidden: boolean) => void): void {
    if (nodeId === '') {
      return;
    }
    if (cb === undefined || HeroTransition.sourceVisListeners.get(nodeId) === cb) {
      HeroTransition.sourceVisListeners.delete(nodeId);
    }
    if (HeroTransition.hiddenSourceNodeId === nodeId) {
      HeroTransition.hiddenSourceNodeId = '';
    }
  }

  static setSourceNodeHidden(nodeId: string, hidden: boolean): void {
    if (!hidden) {
      if (nodeId === '' || HeroTransition.hiddenSourceNodeId === nodeId) {
        HeroTransition.clearHiddenSourceNode();
      } else {
        const listener: ((h: boolean) => void) | undefined = HeroTransition.sourceVisListeners.get(nodeId);
        if (listener !== undefined) {
          try {
            listener(false);
          } catch (_e) {
          }
        }
      }
      return;
    }
    if (nodeId === '') {
      return;
    }
    if (HeroTransition.hiddenSourceNodeId !== '' && HeroTransition.hiddenSourceNodeId !== nodeId) {
      HeroTransition.clearHiddenSourceNode();
    }
    HeroTransition.hiddenSourceNodeId = nodeId;
    const listener: ((h: boolean) => void) | undefined = HeroTransition.sourceVisListeners.get(nodeId);
    if (listener !== undefined) {
      try {
        listener(true);
      } catch (_e) {
      }
    }
  }

  static clearHiddenSourceNode(): void {
    const prevId: string = HeroTransition.hiddenSourceNodeId;
    HeroTransition.hiddenSourceNodeId = '';
    if (prevId !== '') {
      const listener: ((h: boolean) => void) | undefined = HeroTransition.sourceVisListeners.get(prevId);
      if (listener !== undefined) {
        try {
          listener(false);
        } catch (_e) {
        }
      }
    }
  }

  /** 绑定一镜到底期间的下层承托页（主壳或上一级 NavDestination），仅做纯 GPU scale 景深联动（零 opacity SaveLayer） */
  static setActiveUnderlay(surface: HeroUnderlaySurface | null): void {
    if (HeroTransition.activeUnderlay !== null && HeroTransition.activeUnderlay !== surface) {
      try {
        HeroTransition.activeUnderlay.resetIdentity();
      } catch (_e) {
      }
    }
    HeroTransition.activeUnderlay = surface;
  }

  static applyActiveUnderlayScale(scale: number): void {
    const s: HeroUnderlaySurface | null = HeroTransition.activeUnderlay;
    if (s !== null && s.isReady()) {
      try {
        s.setScaleOnly(scale, '50%');
      } catch (_e) {
      }
    }
  }

  static resetActiveUnderlay(): void {
    const s: HeroUnderlaySurface | null = HeroTransition.activeUnderlay;
    HeroTransition.activeUnderlay = null;
    if (s !== null) {
      try {
        s.resetIdentity();
      } catch (_e) {
      }
    }
  }

  static isPopInFlight(): boolean {
    return HeroTransition.activeNavKind === 'pop' && HeroTransition.activeNavFinish !== null;
  }

  static isNavTransitionInFlight(): boolean {
    return HeroTransition.activeNavFinish !== null;
  }

  /** 立即温和收敛当前在途自定义转场（返回 true 表示刚收敛了一段在途转场，新 push 可让出 1 帧避免框架跳过转场） */
  static flushActiveNavTransition(): boolean {
    HeroTransition.clearHiddenSourceNode();
    HeroTransition.resetActiveUnderlay();
    const fn: (() => void) | null = HeroTransition.activeNavFinish;
    if (fn === null) {
      return false;
    }
    HeroTransition.activeNavFinish = null;
    HeroTransition.activeNavKind = '';
    Motion.endTransitionPriority('hero_nav');
    try {
      fn();
    } catch (_e) {
    }
    return true;
  }
  /** 开关判断（实时读取最新设置） */
  static isEnabled(): boolean {
    return PrefsStore.settings().longTakeTransitionOn;
  }

  /** 为组件封面 / 缩略图分配全站唯一的组件 id，避免多页同 BV/同图冲突 */
  static allocId(prefix: string): string {
    HeroTransition.idSeq += 1;
    return 'hl_' + prefix + '_' + String(HeroTransition.idSeq);
  }

  static currentWinW(): number {
    const w: number | undefined = AppStorage.get<number>('playerWinWidthVp') ?? AppStorage.get<number>('winWidthVp');
    return w !== undefined && Number.isFinite(w) && w > 100 ? w : 390;
  }

  static currentWinH(): number {
    const h: number | undefined = AppStorage.get<number>('playerWinHeightVp') ?? AppStorage.get<number>('winHeightVp');
    return h !== undefined && Number.isFinite(h) && h > 100 ? h : 844;
  }

  /** 生成视频/直播/番剧路由匹配键，确保预捕获快照绝不误配到其他视频 */
  static playerMatchKey(bvid: string, roomId?: number, seasonId?: number, epId?: number): string {
    if (bvid !== '') {
      return 'bv:' + bvid;
    }
    if (roomId !== undefined && roomId > 0) {
      return 'live:' + String(roomId);
    }
    if (seasonId !== undefined && seasonId > 0) {
      return 'bgm:' + String(seasonId);
    }
    if (epId !== undefined && epId > 0) {
      return 'ep:' + String(epId);
    }
    return '';
  }

  /** 精确抓取指定 id 组件相对窗口左上角的实际视觉矩形（单位：vp） */
  static measureRectById(uiCtx: UIContext | null, nodeId: string, ignoreScale: boolean = false): HeroRectVp | null {
    if (nodeId === '') {
      return null;
    }
    const ctx: UIContext | null = uiCtx !== null ? uiCtx : AppCtx.ui();
    if (ctx === null) {
      return null;
    }
    try {
      const info: componentUtils.ComponentInfo = ctx.getComponentUtils().getRectangleById(nodeId);
      if (info === undefined || info === null || info.size === undefined) {
        return null;
      }
      const rawW: number = Number(info.size.width);
      const rawH: number = Number(info.size.height);
      if (!Number.isFinite(rawW) || !Number.isFinite(rawH) || rawW <= 2 || rawH <= 2) {
        return null;
      }
      const scaleX: number = info.scale !== undefined && Number.isFinite(info.scale.x) ? info.scale.x : 1.0;
      const scaleY: number = info.scale !== undefined && Number.isFinite(info.scale.y) ? info.scale.y : 1.0;
      const tx: number = info.translate !== undefined && Number.isFinite(info.translate.x) ? info.translate.x : 0;
      const ty: number = info.translate !== undefined && Number.isFinite(info.translate.y) ? info.translate.y : 0;
      const wx: number = info.windowOffset !== undefined && Number.isFinite(info.windowOffset.x) ? info.windowOffset.x : 0;
      const wy: number = info.windowOffset !== undefined && Number.isFinite(info.windowOffset.y) ? info.windowOffset.y : 0;

      let hasTransformPos: boolean = false;
      let transformLeftVp: number = 0;
      let transformTopVp: number = 0;
      if (!ignoreScale) {
        try {
          const fn: FrameNode | null = ctx.getFrameNodeById(nodeId);
          if (fn !== null && fn.getUniqueId() > 0) {
            const posT = fn.getPositionToWindowWithTransform();
            if (posT !== undefined && posT !== null && Number.isFinite(posT.x) && Number.isFinite(posT.y)) {
              hasTransformPos = true;
              transformLeftVp = posT.x;
              transformTopVp = posT.y;
            }
          }
        } catch (_fnErr) {
          hasTransformPos = false;
        }
      }

      return resolveHeroMeasuredRectVp({
        rawWidthVp: ctx.px2vp(rawW),
        rawHeightVp: ctx.px2vp(rawH),
        layoutLeftVp: ctx.px2vp(wx),
        layoutTopVp: ctx.px2vp(wy),
        transformLeftVp: transformLeftVp,
        transformTopVp: transformTopVp,
        hasTransformPos: hasTransformPos,
        scaleX: scaleX,
        scaleY: scaleY,
        translateXOffsetVp: ctx.px2vp(tx),
        translateYOffsetVp: ctx.px2vp(ty),
        ignoreScale: ignoreScale,
        winW: HeroTransition.currentWinW(),
        winH: HeroTransition.currentWinH()
      });
    } catch (_e) {
      return null;
    }
  }

  /** 在点击视频/番剧/直播卡片打开 PlayerPage 前捕获封面位置 */
  static captureForPlayer(
    uiCtx: UIContext | null,
    nodeId: string,
    radiusVp: number,
    matchKey: string
  ): void {
    HeroTransition.pendingPlayer = null;
    if (!HeroTransition.isEnabled() || nodeId === '' || matchKey === '') {
      return;
    }
    // 忽略点击瞬时 clickEffect(0.96) 缩放，保证进退场坐标严格对齐静止态卡片
    const rect: HeroRectVp | null = HeroTransition.measureRectById(uiCtx, nodeId, true);
    if (rect === null) {
      return;
    }
    HeroTransition.pendingPlayer = {
      nodeId: nodeId,
      matchKey: matchKey,
      rect: rect,
      radiusVp: Math.max(0, radiusVp),
      winW: HeroTransition.currentWinW(),
      winH: HeroTransition.currentWinH(),
      capturedAt: Date.now()
    };
  }

  static clearPendingPlayerSource(): void {
    HeroTransition.pendingPlayer = null;
  }

  /** PlayerPage.aboutToAppear 认领本次点击预捕获的源封面快照 */
  static consumePendingPlayerSource(matchKey: string): HeroSourceSnapshot | null {
    const snap: HeroSourceSnapshot | null = HeroTransition.pendingPlayer;
    HeroTransition.pendingPlayer = null;
    if (snap === null || !HeroTransition.isEnabled() || matchKey === '') {
      return null;
    }
    if ((Date.now() - snap.capturedAt) > 2500) {
      return null;
    }
    if (snap.matchKey !== matchKey) {
      return null;
    }
    return snap;
  }

  /**
   * 计算宽屏/折叠屏左右分栏 PlayerPage 在 centerX=0 / centerY=0 锚点下与源封面重合的几何参数：
   * 左侧视频舞台位于 (0, 0, stageW, winH)，右侧信息面板随 heroPanelOpacity 淡入淡出。
   */
  static computePlayerSplitGeom(
    srcRect: HeroRectVp,
    radiusVp: number,
    winW: number,
    winH: number,
    stageW: number
  ): HeroPlayerGeom {
    const safeW: number = winW > 100 ? winW : 840;
    const safeH: number = winH > 100 ? winH : 760;
    const safeStageW: number = stageW > 120 ? Math.min(safeW, stageW) : Math.round(safeW * 0.56);
    const scaleW: number = srcRect.width / safeStageW;
    const scaleH: number = srcRect.height / safeH;
    const scale: number = Math.max(0.08, Math.min(1.8, Math.max(scaleW, scaleH)));
    const clipW: number = Math.min(safeW, Math.max(24, srcRect.width / scale));
    const clipH: number = Math.min(safeH, Math.max(24, srcRect.height / scale));
    const innerX: number = (clipW - safeStageW) * 0.5;
    const innerY: number = (clipH - safeH) * 0.5;
    const radius: number = Math.min(64, Math.max(0, radiusVp / scale));
    return {
      scale: scale,
      tx: srcRect.left,
      ty: srcRect.top,
      clipW: clipW,
      clipH: clipH,
      innerX: innerX,
      innerY: innerY,
      radius: radius
    };
  }

  /**
   * 计算 PlayerPage 在 centerX=0 / centerY=0 缩放锚点下与源封面完全重合的初始几何参数：
   * - 将顶部状态栏黑衬偏移至裁切框之外，仅精确露出视频舞台内的封面图像；
   * - 自动兼容手机竖屏、阔折叠、横屏平板（宽黑边舞台）以及 0.74 竖版番剧海报。
   */
  static computePlayerGeom(
    srcRect: HeroRectVp,
    radiusVp: number,
    winW: number,
    winH: number,
    topInset: number,
    stageH: number
  ): HeroPlayerGeom {
    const safeW: number = winW > 100 ? winW : 390;
    const safeH: number = winH > 100 ? winH : 844;
    const safeStageH: number = stageH > 60 ? stageH : 220;
    const scaleW: number = srcRect.width / safeW;
    const scaleH: number = srcRect.height / safeStageH;
    const scale: number = Math.max(0.08, Math.min(1.8, Math.max(scaleW, scaleH)));
    const clipW: number = Math.min(safeW, Math.max(24, srcRect.width / scale));
    const clipH: number = Math.min(safeH, Math.max(24, srcRect.height / scale));
    const innerX: number = (clipW - safeW) * 0.5;
    const innerY: number = -topInset + (clipH - safeStageH) * 0.5;
    const radius: number = Math.min(64, Math.max(0, radiusVp / scale));
    return {
      scale: scale,
      tx: srcRect.left,
      ty: srcRect.top,
      clipW: clipW,
      clipH: clipH,
      innerX: innerX,
      innerY: innerY,
      radius: radius
    };
  }

  static registerPendingPlayer(handler: HeroPlayerHandler): void {
    HeroTransition.pendingPlayerHandler = {
      handler: handler,
      registeredAt: Date.now()
    };
  }

  static clearPendingPlayerIfOwner(handler: HeroPlayerHandler | null): void {
    if (handler !== null && HeroTransition.pendingPlayerHandler !== null &&
      HeroTransition.pendingPlayerHandler.handler === handler) {
      HeroTransition.pendingPlayerHandler = null;
    }
  }

  static registerPlayer(navDestId: string, handler: HeroPlayerHandler): void {
    if (navDestId === '') {
      return;
    }
    HeroTransition.playerHandlers.set(navDestId, handler);
    if (HeroTransition.pendingPlayerHandler !== null &&
      HeroTransition.pendingPlayerHandler.handler === handler) {
      HeroTransition.pendingPlayerHandler = null;
    }
  }

  static unregisterPlayer(navDestId: string, handler?: HeroPlayerHandler | null): void {
    if (navDestId !== '') {
      if (handler === undefined || handler === null || HeroTransition.playerHandlers.get(navDestId) === handler) {
        HeroTransition.playerHandlers.delete(navDestId);
      }
    }
    if (handler !== undefined && handler !== null) {
      HeroTransition.clearPendingPlayerIfOwner(handler);
    }
  }

  static getPlayerHandler(navDestId: string | undefined, forPush: boolean = false): HeroPlayerHandler | undefined {
    if (navDestId !== undefined && navDestId !== '') {
      const exact: HeroPlayerHandler | undefined = HeroTransition.playerHandlers.get(navDestId);
      if (exact !== undefined) {
        return exact;
      }
    }
    // 兜底：若连续快速开关导致 customNavContentTransition 抢先于 NavDestination.onReady 触发，
    // 立即认领 aboutToAppear 阶段预注册的 handler 并绑定至当前 navDestinationId，防止掉回系统默认转场
    if (forPush && HeroTransition.pendingPlayerHandler !== null) {
      const pend: PendingPlayerRegistration = HeroTransition.pendingPlayerHandler;
      HeroTransition.pendingPlayerHandler = null;
      if ((Date.now() - pend.registeredAt) <= 2500) {
        if (navDestId !== undefined && navDestId !== '') {
          HeroTransition.playerHandlers.set(navDestId, pend.handler);
        }
        return pend.handler;
      }
    }
    return undefined;
  }

  /** 生成当前底栏搜索圆钮布局签名，用于判断进出搜索页期间圆钮横坐标是否可能变更 */
  static currentSearchDockSig(): string {
    const dockWidth: string = AppStorage.get<string>('dockWidth') ?? 'auto';
    const dockLayout: string = AppStorage.get<string>('dockLayout') ?? 'center';
    const storyOn: boolean = AppStorage.get<boolean>('storyEntryOn') === true;
    const swapBtn: boolean = AppStorage.get<boolean>('swapSearchStoryBtn') === true;
    const gripOn: boolean = AppStorage.get<boolean>('smartGripOn') === true;
    const gripSide: string = AppStorage.get<string>('smartGripSide') ?? 'right';
    const customOn: boolean = AppStorage.get<boolean>('dockCustomOn') === true;
    const searchPos: string = AppStorage.get<string>('dockSearchPos') ?? 'dock_orb';
    const storyPos: string = AppStorage.get<string>('dockStoryPos') ?? 'hidden';
    const barAlign: string = AppStorage.get<string>('dockBarAlign') ?? 'center';
    const capKey: string = AppStorage.get<string>('dockCapsuleItemsKey') ?? '';
    const slotKey: string = AppStorage.get<string>('dockSlotOrderKey') ?? '';
    const bottomSlotsKey: string = AppStorage.get<string>('dockBottomSlotsKey') ?? '';
    const topItemsKey: string = AppStorage.get<string>('dockTopItemsKey') ?? '';
    const labelMode: string = AppStorage.get<string>('dockLabelMode') ?? 'icon_text';
    const customGrip: boolean = AppStorage.get<boolean>('dockCustomSmartGrip') === true;
    const bottomOffset: number = AppStorage.get<number>(StorageKeys.DOCK_BOTTOM_OFFSET_VP) ?? 0;
    const followSysScale: boolean = AppStorage.get<boolean>(StorageKeys.DOCK_FOLLOW_SYSTEM_SCALE) === true;
    const followSysHeight: boolean = AppStorage.get<boolean>(StorageKeys.DOCK_FOLLOW_SYSTEM_HEIGHT) === true;
    const effUiScale: number = AppStorage.get<number>(StorageKeys.EFFECTIVE_UI_SCALE) ?? 1.0;
    const tabletNavMode: string = AppStorage.get<string>(StorageKeys.TABLET_NAV_MODE) ?? 'bottom';
    const tabletNavCollapsed: boolean = AppStorage.get<boolean>(StorageKeys.TABLET_NAV_COLLAPSED) === true;
    const shellTab: number = AppStorage.get<number>('shellTab') ?? 0;
    return dockWidth + '|' + dockLayout + '|' + (storyOn ? '1' : '0') + '|' +
      (swapBtn ? '1' : '0') + '|' + (gripOn ? gripSide : 'off') + '|' +
      (customOn ? '1' : '0') + '|' + searchPos + '|' + storyPos + '|' + barAlign + '|' +
      capKey + '|' + slotKey + '|' + bottomSlotsKey + '|' + topItemsKey + '|' + labelMode + '|' +
      (customGrip ? '1' : '0') + '|' + String(bottomOffset) + '|' +
      (followSysScale ? '1' : '0') + '|' + (followSysHeight ? '1' : '0') + '|' +
      String(Math.round(effUiScale * 100)) + '|' +
      tabletNavMode + '|' + (tabletNavCollapsed ? '1' : '0') + '|' + String(shellTab);
  }

  /** 在点击底部悬浮搜索圆钮打开 SearchPage 前捕获圆钮静止态窗口坐标（忽略按压 clickEffect 瞬时微缩） */
  static captureForSearch(
    uiCtx: UIContext | null,
    nodeId: string,
    radiusVp: number
  ): void {
    HeroTransition.pendingSearch = null;
    if (!HeroTransition.isEnabled() || nodeId === '') {
      return;
    }
    const rect: HeroRectVp | null = HeroTransition.measureRectById(uiCtx, nodeId, true);
    if (rect === null) {
      return;
    }
    const maxRadius: number = Math.min(rect.width, rect.height) * 0.5;
    const safeRadius: number = radiusVp > 0 ? Math.min(radiusVp, maxRadius) : maxRadius;
    HeroTransition.pendingSearch = {
      nodeId: nodeId,
      rect: rect,
      radiusVp: Math.max(0, safeRadius),
      winW: HeroTransition.currentWinW(),
      winH: HeroTransition.currentWinH(),
      dockSig: HeroTransition.currentSearchDockSig(),
      capturedAt: Date.now()
    };
  }

  static clearPendingSearchSource(): void {
    HeroTransition.pendingSearch = null;
  }

  /** SearchPage.aboutToAppear 认领本次点击搜索圆钮预捕获的源位置快照 */
  static consumePendingSearchSource(): HeroSearchSnapshot | null {
    const snap: HeroSearchSnapshot | null = HeroTransition.pendingSearch;
    HeroTransition.pendingSearch = null;
    if (snap === null || !HeroTransition.isEnabled()) {
      return null;
    }
    if ((Date.now() - snap.capturedAt) > 2500) {
      return null;
    }
    return snap;
  }

  static registerPendingSearch(handler: HeroPlayerHandler): void {
    HeroTransition.pendingSearchHandler = {
      handler: handler,
      registeredAt: Date.now()
    };
  }

  static registerSearch(navDestId: string, handler: HeroPlayerHandler): void {
    if (navDestId === '') {
      return;
    }
    HeroTransition.searchHandlers.set(navDestId, handler);
    if (HeroTransition.pendingSearchHandler !== null &&
      HeroTransition.pendingSearchHandler.handler === handler) {
      HeroTransition.pendingSearchHandler = null;
    }
  }

  static unregisterSearch(navDestId: string, handler?: HeroPlayerHandler | null): void {
    if (navDestId !== '') {
      if (handler === undefined || handler === null || HeroTransition.searchHandlers.get(navDestId) === handler) {
        HeroTransition.searchHandlers.delete(navDestId);
      }
    }
    if (handler !== undefined && handler !== null && HeroTransition.pendingSearchHandler !== null &&
      HeroTransition.pendingSearchHandler.handler === handler) {
      HeroTransition.pendingSearchHandler = null;
    }
  }

  static getSearchHandler(navDestId: string | undefined, forPush: boolean = false): HeroPlayerHandler | undefined {
    if (navDestId !== undefined && navDestId !== '') {
      const exact: HeroPlayerHandler | undefined = HeroTransition.searchHandlers.get(navDestId);
      if (exact !== undefined) {
        return exact;
      }
    }
    if (forPush && HeroTransition.pendingSearchHandler !== null) {
      const pend: PendingPlayerRegistration = HeroTransition.pendingSearchHandler;
      HeroTransition.pendingSearchHandler = null;
      if ((Date.now() - pend.registeredAt) <= 2500) {
        if (navDestId !== undefined && navDestId !== '') {
          HeroTransition.searchHandlers.set(navDestId, pend.handler);
        }
        return pend.handler;
      }
    }
    return undefined;
  }

  /** 在点击底部悬浮 Story 圆钮打开 StoryPage 前捕获圆钮静止态窗口坐标 */
  static captureForStory(
    uiCtx: UIContext | null,
    nodeId: string,
    radiusVp: number
  ): void {
    HeroTransition.pendingStory = null;
    if (!HeroTransition.isEnabled() || nodeId === '') {
      return;
    }
    const rect: HeroRectVp | null = HeroTransition.measureRectById(uiCtx, nodeId, true);
    if (rect === null) {
      return;
    }
    const maxRadius: number = Math.min(rect.width, rect.height) * 0.5;
    const safeRadius: number = radiusVp > 0 ? Math.min(radiusVp, maxRadius) : maxRadius;
    HeroTransition.pendingStory = {
      nodeId: nodeId,
      rect: rect,
      radiusVp: Math.max(0, safeRadius),
      winW: HeroTransition.currentWinW(),
      winH: HeroTransition.currentWinH(),
      dockSig: HeroTransition.currentSearchDockSig(),
      capturedAt: Date.now()
    };
    DiagLog.record('HERO', 'captureForStory rect=' + Math.round(rect.left) + ',' + Math.round(rect.top) +
      ' ' + Math.round(rect.width) + 'x' + Math.round(rect.height));
  }

  static clearPendingStorySource(): void {
    HeroTransition.pendingStory = null;
  }

  /** StoryPage.aboutToAppear 认领本次点击 Story 圆钮预捕获的源位置快照 */
  static consumePendingStorySource(): HeroSearchSnapshot | null {
    const snap: HeroSearchSnapshot | null = HeroTransition.pendingStory;
    HeroTransition.pendingStory = null;
    if (snap === null || !HeroTransition.isEnabled()) {
      return null;
    }
    if ((Date.now() - snap.capturedAt) > 2500) {
      return null;
    }
    return snap;
  }

  static registerPendingStory(handler: HeroPlayerHandler): void {
    HeroTransition.pendingStoryHandler = {
      handler: handler,
      registeredAt: Date.now()
    };
  }

  static registerStory(navDestId: string, handler: HeroPlayerHandler): void {
    if (navDestId === '') {
      return;
    }
    HeroTransition.storyHandlers.set(navDestId, handler);
    if (HeroTransition.pendingStoryHandler !== null &&
      HeroTransition.pendingStoryHandler.handler === handler) {
      HeroTransition.pendingStoryHandler = null;
    }
  }

  static unregisterStory(navDestId: string, handler?: HeroPlayerHandler | null): void {
    if (navDestId !== '') {
      if (handler === undefined || handler === null || HeroTransition.storyHandlers.get(navDestId) === handler) {
        HeroTransition.storyHandlers.delete(navDestId);
      }
    }
    if (handler !== undefined && handler !== null && HeroTransition.pendingStoryHandler !== null &&
      HeroTransition.pendingStoryHandler.handler === handler) {
      HeroTransition.pendingStoryHandler = null;
    }
  }

  static getStoryHandler(navDestId: string | undefined, forPush: boolean = false): HeroPlayerHandler | undefined {
    if (navDestId !== undefined && navDestId !== '') {
      const exact: HeroPlayerHandler | undefined = HeroTransition.storyHandlers.get(navDestId);
      if (exact !== undefined) {
        return exact;
      }
    }
    if (forPush && HeroTransition.pendingStoryHandler !== null) {
      const pend: PendingPlayerRegistration = HeroTransition.pendingStoryHandler;
      HeroTransition.pendingStoryHandler = null;
      if ((Date.now() - pend.registeredAt) <= 2500) {
        if (navDestId !== undefined && navDestId !== '') {
          HeroTransition.storyHandlers.set(navDestId, pend.handler);
        }
        return pend.handler;
      }
    }
    return undefined;
  }

  /**
   * 统一全站大图打开入口（单图）：
   * - 一镜到底开启且提供有效缩略图节点 id 时，捕获实时坐标并以一镜到底展开；
   * - 关闭或无源节点（如更多菜单「看高清封面」）时，保留原有优雅居中缩放淡入。
   */
  static openBigImage(
    uiCtx: UIContext | null,
    url: string,
    nodeId: string = '',
    radiusVp: number = 8
  ): void {
    if (url === '') {
      return;
    }
    HeroTransition.openBigImageGallery(
      uiCtx,
      [url],
      0,
      nodeId !== '' ? [nodeId] : [],
      radiusVp
    );
  }

  /**
   * 统一全站多图画廊大图打开入口（支持左右滑动切换与对应缩略图一镜到底归位）：
   * - 自动过滤空链接并安全钳制起始索引；
   * - nodeIds 与 urls 按索引一一对应，缺失或空串项在关闭时自动平滑淡出退场。
   */
  static openBigImageGallery(
    uiCtx: UIContext | null,
    urls: string[],
    initialIndex: number = 0,
    nodeIds: string[] = [],
    radiusVp: number = 8,
    clipNodeId: string = ''
  ): void {
    const cleanUrls: string[] = [];
    const cleanNodeIds: string[] = [];
    let mappedIndex: number = -1;
    const rawTarget: number = Number.isFinite(initialIndex) ? Math.floor(initialIndex) : 0;
    for (let i = 0; i < urls.length; i++) {
      const u: string = urls[i];
      if (u === undefined || u === null || u.trim() === '') {
        continue;
      }
      const nid: string = (i < nodeIds.length && nodeIds[i] !== undefined && nodeIds[i] !== null) ? nodeIds[i] : '';
      if (i === rawTarget) {
        mappedIndex = cleanUrls.length;
      }
      cleanUrls.push(u);
      cleanNodeIds.push(nid);
    }
    if (cleanUrls.length === 0) {
      return;
    }
    const safeIdx: number = mappedIndex >= 0
      ? mappedIndex
      : Math.max(0, Math.min(cleanUrls.length - 1, rawTarget));
    const url: string = cleanUrls[safeIdx];
    const nodeId: string = safeIdx < cleanNodeIds.length ? cleanNodeIds[safeIdx] : '';

    const winW: number = HeroTransition.currentWinW();
    const winH: number = HeroTransition.currentWinH();
    let rect: HeroRectVp | null = null;
    if (HeroTransition.isEnabled() && nodeId !== '') {
      rect = HeroTransition.measureRectById(uiCtx, nodeId);
    }
    HeroTransition.bigImgOpenSeq += 1;
    const prevTick: number = AppStorage.get<number>('bigImgOpenTick') ?? 0;
    const nextTick: number = nextMonotonicBigImageTick(Date.now(), prevTick, HeroTransition.bigImgOpenSeq);
    HeroTransition.pendingBigImg = {
      url: url,
      nodeId: rect !== null ? nodeId : '',
      rect: rect,
      radiusVp: rect !== null ? Math.max(0, radiusVp) : 0,
      winW: winW,
      winH: winH,
      urls: cleanUrls,
      initialIndex: safeIdx,
      nodeIds: cleanNodeIds,
      clipNodeId: clipNodeId,
      openTick: nextTick
    };
    AppStorage.setOrCreate('bigImgGeoId', rect !== null ? nodeId : '');
    AppStorage.setOrCreate('bigImg', url);
    AppStorage.setOrCreate('bigImgOpenTick', nextTick);
  }

  static consumePendingBigImage(expectedUrl: string): BigImageOpenSnapshot | null {
    const snap: BigImageOpenSnapshot | null = HeroTransition.pendingBigImg;
    HeroTransition.pendingBigImg = null;
    if (snap === null) {
      return null;
    }
    if (expectedUrl !== '' && snap.url !== expectedUrl) {
      return null;
    }
    return snap;
  }

  static recordImageNaturalSize(url: string, natW: number, natH: number): void {
    HeroTransition.imageSizeCache.record(url, natW, natH);
  }

  static getCachedImageNaturalSize(url: string): BigImageSizeEntry | null {
    return HeroTransition.imageSizeCache.get(url);
  }

  /** 计算指定宽高比的图片在全屏视口内 ImageFit.Contain 居中后的精确目标矩形 */
  static computeImageTargetRect(natW: number, natH: number, winW: number, winH: number): HeroRectVp {
    const safeWinW: number = winW > 100 ? winW : 390;
    const safeWinH: number = winH > 100 ? winH : 844;
    if (!Number.isFinite(natW) || !Number.isFinite(natH) || natW <= 0 || natH <= 0) {
      return { left: 0, top: 0, width: safeWinW, height: safeWinH };
    }
    const imgRatio: number = natW / natH;
    const winRatio: number = safeWinW / safeWinH;
    let dstW: number = safeWinW;
    let dstH: number = safeWinH;
    if (imgRatio >= winRatio) {
      dstW = safeWinW;
      dstH = Math.max(24, safeWinW / imgRatio);
    } else {
      dstH = safeWinH;
      dstW = Math.max(24, safeWinH * imgRatio);
    }
    return {
      left: (safeWinW - dstW) * 0.5,
      top: (safeWinH - dstH) * 0.5,
      width: dstW,
      height: dstH
    };
  }
}
