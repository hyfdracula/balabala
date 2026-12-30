import { AttributeUpdater, UIContext } from '@kit.ArkUI';
import { HeroTransition, HeroUnderlaySurface } from './HeroTransition';
import { Motion } from './Motion';
import {
  NavPageChoreographySpec,
  PageSpringSpec,
  canUseCustomNavPageTransition,
  isDarkSurfaceNavRoute,
  isSlideOnlyNavRoute,
  resolveNavPageChoreography,
  resolveNavPopSpringSettleMs,
  resolveNavTransitionPriorityHoldMs,
  shouldEnableTransitionRenderGroup
} from './PageTransitionPolicy';

export interface NavTransitionSurface extends HeroUnderlaySurface {
  isReady(): boolean;
  setRenderGroup(enabled: boolean): void;
  setTransform(tx: number, scale: number, centerX: string, opacity: number): void;
  setSlideAndScale(tx: number, scale: number, centerX: string): void;
  setSlideOnly(tx: number): void;
  setScaleOnly(scale: number, centerX: string): void;
  setOpacityOnly(opacity: number): void;
  resetIdentity(): void;
  notifyTransitionStart(isPush: boolean): void;
  notifyTransitionEnd(isPush: boolean): void;
}

interface PendingHostEntry {
  host: NavPageTransitionHost;
  registeredAt: number;
}

/**
 * 零重绘 NavDestination 物理转场宿主：
 * - 基于 HarmonyOS API 12+ AttributeUpdater<NavDestinationAttribute>，直接操作原生 Rosen RenderNode
 *   的 translate / scale / opacity 属性，转场起止全过程零 @State 变更、零组件树 build() 重建；
 * - initializeModifier 时按路由名预登记，彻底消除 customNavContentTransition 抢先于 onReady 的竞态。
 */
export class NavPageTransitionHost extends AttributeUpdater<NavDestinationAttribute> implements NavTransitionSurface {
  private readonly routeNames: string[];
  private boundDestId: string = '';
  private disposed: boolean = false;
  private onTransitionStartCb: ((isPush: boolean) => void) | null = null;
  private onTransitionEndCb: ((isPush: boolean) => void) | null = null;

  constructor(routeName: string, aliases?: string[]) {
    super();
    const names: string[] = [];
    if (routeName !== '') {
      names.push(routeName);
    }
    if (aliases !== undefined) {
      for (let i = 0; i < aliases.length; i++) {
        const a: string = aliases[i];
        if (a !== '' && names.indexOf(a) < 0) {
          names.push(a);
        }
      }
    }
    this.routeNames = names;
  }

  initializeModifier(_instance: NavDestinationAttribute): void {
    if (!this.disposed && this.boundDestId === '') {
      for (let i = 0; i < this.routeNames.length; i++) {
        PageTransitionEngine.registerPending(this.routeNames[i], this);
      }
    }
  }

  bind(ctx: NavDestinationContext): void {
    if (this.disposed) {
      return;
    }
    const destId: string = ctx.navDestinationId !== undefined ? ctx.navDestinationId : '';
    if (destId === '') {
      return;
    }
    this.bindId(destId);
  }

  bindId(destId: string): void {
    if (this.disposed || destId === '') {
      return;
    }
    if (this.boundDestId !== '' && this.boundDestId !== destId) {
      PageTransitionEngine.unbindHost(this.boundDestId, this.routeNames, this);
    }
    this.boundDestId = destId;
    PageTransitionEngine.bindHost(destId, this.routeNames, this);
  }

  setTransitionLifecycle(
    onStart: ((isPush: boolean) => void) | null,
    onEnd: ((isPush: boolean) => void) | null
  ): void {
    this.onTransitionStartCb = onStart;
    this.onTransitionEndCb = onEnd;
  }

  unbind(): void {
    this.disposed = true;
    this.onTransitionStartCb = null;
    this.onTransitionEndCb = null;
    PageTransitionEngine.unbindHost(this.boundDestId, this.routeNames, this);
    this.boundDestId = '';
  }

  notifyTransitionStart(isPush: boolean): void {
    if (!this.disposed && this.onTransitionStartCb !== null) {
      try {
        this.onTransitionStartCb(isPush);
      } catch (_e) {
      }
    }
  }

  notifyTransitionEnd(isPush: boolean): void {
    if (!this.disposed && this.onTransitionEndCb !== null) {
      try {
        this.onTransitionEndCb(isPush);
      } catch (_e) {
      }
    }
  }

  isReady(): boolean {
    return !this.disposed && this.attribute !== undefined;
  }

  setRenderGroup(enabled: boolean): void {
    if (this.disposed || this.attribute === undefined) {
      return;
    }
    this.attribute.renderGroup(enabled);
  }

  setTransform(tx: number, scale: number, centerX: string, opacity: number): void {
    if (this.disposed || this.attribute === undefined) {
      return;
    }
    this.attribute
      .translate({ x: tx, y: 0 })
      .scale({ x: scale, y: scale, centerX: centerX, centerY: '50%' })
      .opacity(opacity);
  }

  setSlideAndScale(tx: number, scale: number, centerX: string): void {
    if (this.disposed || this.attribute === undefined) {
      return;
    }
    this.attribute
      .translate({ x: tx, y: 0 })
      .scale({ x: scale, y: scale, centerX: centerX, centerY: '50%' });
  }

  setSlideOnly(tx: number): void {
    if (this.disposed || this.attribute === undefined) {
      return;
    }
    this.attribute.translate({ x: tx, y: 0 });
  }

  setScaleOnly(scale: number, centerX: string): void {
    if (this.disposed || this.attribute === undefined) {
      return;
    }
    this.attribute.scale({ x: scale, y: scale, centerX: centerX, centerY: '50%' });
  }

  setOpacityOnly(opacity: number): void {
    if (this.disposed || this.attribute === undefined) {
      return;
    }
    this.attribute.opacity(opacity);
  }

  resetIdentity(): void {
    if (this.disposed || this.attribute === undefined) {
      return;
    }
    this.attribute
      .renderGroup(false)
      .translate({ x: 0, y: 0 })
      .scale({ x: 1, y: 1, centerX: '50%', centerY: '50%' })
      .opacity(1);
  }
}

/**
 * 根 Navigation NavBar（ShellPage 主壳）零重绘视差/回弹宿主：
 * - 推入二级页时主壳平滑左移微缩退居底层，弹出返回时主壳弹性回弹归位，全程零重建首页/动态/我的树。
 */
export class NavBarTransitionHost extends AttributeUpdater<StackAttribute> implements NavTransitionSurface {
  private disposed: boolean = false;

  initializeModifier(_instance: StackAttribute): void {
    if (!this.disposed) {
      PageTransitionEngine.registerNavBar(this);
    }
  }

  unbind(): void {
    this.disposed = true;
    PageTransitionEngine.unregisterNavBar(this);
  }

  isReady(): boolean {
    return !this.disposed && this.attribute !== undefined;
  }

  setRenderGroup(enabled: boolean): void {
    if (this.disposed || this.attribute === undefined) {
      return;
    }
    this.attribute.renderGroup(enabled);
  }

  setTransform(tx: number, scale: number, centerX: string, opacity: number): void {
    if (this.disposed || this.attribute === undefined) {
      return;
    }
    this.attribute
      .translate({ x: tx, y: 0 })
      .scale({ x: scale, y: scale, centerX: centerX, centerY: '50%' })
      .opacity(opacity);
  }

  setSlideAndScale(tx: number, scale: number, centerX: string): void {
    if (this.disposed || this.attribute === undefined) {
      return;
    }
    this.attribute
      .translate({ x: tx, y: 0 })
      .scale({ x: scale, y: scale, centerX: centerX, centerY: '50%' });
  }

  setSlideOnly(tx: number): void {
    if (this.disposed || this.attribute === undefined) {
      return;
    }
    this.attribute.translate({ x: tx, y: 0 });
  }

  setScaleOnly(scale: number, centerX: string): void {
    if (this.disposed || this.attribute === undefined) {
      return;
    }
    this.attribute.scale({ x: scale, y: scale, centerX: centerX, centerY: '50%' });
  }

  setOpacityOnly(opacity: number): void {
    if (this.disposed || this.attribute === undefined) {
      return;
    }
    this.attribute.opacity(opacity);
  }

  resetIdentity(): void {
    if (this.disposed || this.attribute === undefined) {
      return;
    }
    this.attribute
      .renderGroup(false)
      .translate({ x: 0, y: 0 })
      .scale({ x: 1, y: 1, centerX: '50%', centerY: '50%' })
      .opacity(1);
  }

  notifyTransitionStart(_isPush: boolean): void {
  }

  notifyTransitionEnd(_isPush: boolean): void {
  }
}

/**
 * 全站统一 Navigation 物理回弹页面转场协调器：
 * - 接管除一镜到底（HeroTransition）外全部 NavDestination 推入 / 弹出 / 替换转场；
 * - 全程自动挂起后台预缓存（Motion.beginTransitionPriority('nav_page')），落地后立即唤醒页面延迟提交的数据与卡片绽放；
 * - 任何异常、中断、连续快点或窗口旋转均安全归位至单位矩阵（x=0, scale=1, opacity=1），绝不残影或白屏。
 */
export class PageTransitionEngine {
  private static hostsById: Map<string, NavPageTransitionHost> = new Map<string, NavPageTransitionHost>();
  private static pendingByRoute: Map<string, PendingHostEntry[]> = new Map<string, PendingHostEntry[]>();
  private static navBarHost: NavBarTransitionHost | null = null;
  private static activeFinishFn: (() => void) | null = null;
  private static activeTimer: number = -1;

  static registerNavBar(host: NavBarTransitionHost): void {
    PageTransitionEngine.navBarHost = host;
  }

  static unregisterNavBar(host: NavBarTransitionHost): void {
    if (PageTransitionEngine.navBarHost === host) {
      PageTransitionEngine.navBarHost = null;
    }
  }

  static registerPending(routeName: string, host: NavPageTransitionHost): void {
    if (routeName === '') {
      return;
    }
    const now: number = Date.now();
    const list: PendingHostEntry[] = PageTransitionEngine.pendingByRoute.get(routeName) ?? [];
    const cleaned: PendingHostEntry[] = [];
    for (let i = 0; i < list.length; i++) {
      const it: PendingHostEntry = list[i];
      if (it.host !== host && (now - it.registeredAt) <= 3500) {
        cleaned.push(it);
      }
    }
    cleaned.push({ host: host, registeredAt: now });
    PageTransitionEngine.pendingByRoute.set(routeName, cleaned);
  }

  static bindHost(destId: string, routeNames: string[], host: NavPageTransitionHost): void {
    if (destId === '') {
      return;
    }
    PageTransitionEngine.hostsById.set(destId, host);
    for (let i = 0; i < routeNames.length; i++) {
      PageTransitionEngine.removePending(routeNames[i], host);
    }
  }

  static unbindHost(destId: string, routeNames: string[], host: NavPageTransitionHost): void {
    if (destId !== '' && PageTransitionEngine.hostsById.get(destId) === host) {
      PageTransitionEngine.hostsById.delete(destId);
    }
    for (let i = 0; i < routeNames.length; i++) {
      PageTransitionEngine.removePending(routeNames[i], host);
    }
  }

  private static removePending(routeName: string, host: NavPageTransitionHost): void {
    if (routeName === '') {
      return;
    }
    const list: PendingHostEntry[] | undefined = PageTransitionEngine.pendingByRoute.get(routeName);
    if (list === undefined || list.length === 0) {
      return;
    }
    const kept: PendingHostEntry[] = [];
    for (let i = 0; i < list.length; i++) {
      if (list[i].host !== host) {
        kept.push(list[i]);
      }
    }
    if (kept.length === 0) {
      PageTransitionEngine.pendingByRoute.delete(routeName);
    } else {
      PageTransitionEngine.pendingByRoute.set(routeName, kept);
    }
  }

  private static claimPending(routeName: string, destId: string): NavPageTransitionHost | null {
    if (routeName === '') {
      return null;
    }
    const list: PendingHostEntry[] | undefined = PageTransitionEngine.pendingByRoute.get(routeName);
    if (list === undefined || list.length === 0) {
      return null;
    }
    const now: number = Date.now();
    for (let i = list.length - 1; i >= 0; i--) {
      const entry: PendingHostEntry = list[i];
      if ((now - entry.registeredAt) <= 3500 && entry.host.isReady()) {
        list.splice(i, 1);
        if (list.length === 0) {
          PageTransitionEngine.pendingByRoute.delete(routeName);
        }
        if (destId !== '') {
          entry.host.bindId(destId);
        }
        return entry.host;
      }
    }
    PageTransitionEngine.pendingByRoute.delete(routeName);
    return null;
  }

  private static resolveSurface(info: NavContentInfo, allowPendingClaim: boolean): NavTransitionSurface | null {
    if (info.index === -1) {
      const nb: NavBarTransitionHost | null = PageTransitionEngine.navBarHost;
      return nb !== null && nb.isReady() ? nb : null;
    }
    const destId: string = info.navDestinationId !== undefined ? info.navDestinationId : '';
    if (destId !== '') {
      const exact: NavPageTransitionHost | undefined = PageTransitionEngine.hostsById.get(destId);
      if (exact !== undefined && exact.isReady()) {
        return exact;
      }
    }
    if (allowPendingClaim) {
      const routeName: string = info.name !== undefined ? info.name : '';
      const claimed: NavPageTransitionHost | null = PageTransitionEngine.claimPending(routeName, destId);
      if (claimed !== null && claimed.isReady()) {
        return claimed;
      }
    }
    return null;
  }

  /** 供根 Navigation 一镜到底转场查询底层承托面（主壳 NavBar 或前一级页面），实现零重绘景深微缩联动 */
  static resolveHeroUnderlaySurface(info: NavContentInfo): HeroUnderlaySurface | null {
    return PageTransitionEngine.resolveSurface(info, false);
  }

  static isTransitionInFlight(): boolean {
    return PageTransitionEngine.activeFinishFn !== null;
  }

  static flushActiveTransition(): void {
    if (PageTransitionEngine.activeTimer >= 0) {
      clearTimeout(PageTransitionEngine.activeTimer);
      PageTransitionEngine.activeTimer = -1;
    }
    const fn: (() => void) | null = PageTransitionEngine.activeFinishFn;
    PageTransitionEngine.activeFinishFn = null;
    Motion.endTransitionPriority('nav_page');
    if (fn !== null) {
      try {
        fn();
      } catch (_e) {
      }
    }
  }

  /** 为非 Hero 的所有 Navigation 推入 / 弹出 / 替换构造 120Hz 物理回弹转场协议 */
  static buildTransition(
    uiCtx: UIContext | null,
    from: NavContentInfo,
    to: NavContentInfo,
    operation: NavigationOperation
  ): NavigationAnimatedTransition | undefined {
    if (uiCtx === null) {
      return undefined;
    }
    const isDialog: boolean = from.mode === NavDestinationMode.DIALOG || to.mode === NavDestinationMode.DIALOG;
    const windowRotating: boolean = AppStorage.get<boolean>('windowRotating') === true;
    const isPushLike: boolean = operation === NavigationOperation.PUSH || operation === NavigationOperation.REPLACE;
    const isPop: boolean = operation === NavigationOperation.POP;
    if (!isPushLike && !isPop) {
      return undefined;
    }

    const fromSurface: NavTransitionSurface | null = PageTransitionEngine.resolveSurface(from, false);
    const toSurface: NavTransitionSurface | null = PageTransitionEngine.resolveSurface(to, isPushLike);
    const hasTarget: boolean = isPushLike
      ? (toSurface !== null)
      : (fromSurface !== null || toSurface !== null);

    if (!canUseCustomNavPageTransition(isDialog, windowRotating, false, hasTarget)) {
      return undefined;
    }

    PageTransitionEngine.flushActiveTransition();
    HeroTransition.clearHiddenSourceNode();
    HeroTransition.resetActiveUnderlay();

    const speed: string = Motion.currentAnimSpeed();
    const mode: string | undefined = AppStorage.get<string>('motionMode');
    const fromRoute: string = from.index === -1 ? '' : (from.name !== undefined ? from.name : '');
    const toRoute: string = to.index === -1 ? '' : (to.name !== undefined ? to.name : '');
    const darkSurface: boolean = isPushLike && isDarkSurfaceNavRoute(toRoute);
    const darkPopSurface: boolean = isPop && isDarkSurfaceNavRoute(fromRoute);
    const slideOnlyTransition: boolean = isPushLike
      ? (darkSurface || isSlideOnlyNavRoute(toRoute))
      : (isPop && (darkPopSurface || isSlideOnlyNavRoute(fromRoute)));
    const fromUseGroup: boolean = shouldEnableTransitionRenderGroup(fromRoute, isPushLike, true);
    const toUseGroup: boolean = shouldEnableTransitionRenderGroup(toRoute, isPushLike, false);
    const spec: NavPageChoreographySpec = resolveNavPageChoreography(speed, mode, slideOnlyTransition);
    const animateUnderlayOpacity: boolean = spec.underlayOpacity < 0.999;
    const winW: number = Math.max(280, HeroTransition.currentWinW());
    const enterStartX: number = Math.round(winW * spec.enterStartXRatio);
    const underlayX: number = Math.round(winW * spec.underlayShiftXRatio);

    let finished: boolean = false;
    let savedProxy: NavigationTransitionProxy | null = null;
    let lifecycleNotifiedStart: boolean = false;
    const lifecycleHost: NavTransitionSurface | null = isPushLike ? toSurface : fromSurface;

    const finalize = (restoreFrom: boolean, restoreTo: boolean): void => {
      if (finished) {
        return;
      }
      finished = true;
      if (PageTransitionEngine.activeTimer >= 0) {
        clearTimeout(PageTransitionEngine.activeTimer);
        PageTransitionEngine.activeTimer = -1;
      }
      if (PageTransitionEngine.activeFinishFn === flushCb) {
        PageTransitionEngine.activeFinishFn = null;
      }
      Motion.endTransitionPriority('nav_page');
      if (toSurface !== null) {
        if (restoreTo) {
          toSurface.resetIdentity();
        } else {
          toSurface.setRenderGroup(false);
        }
      }
      if (fromSurface !== null) {
        if (restoreFrom) {
          fromSurface.resetIdentity();
        } else {
          fromSurface.setRenderGroup(false);
        }
      }
      if (savedProxy !== null) {
        const p: NavigationTransitionProxy = savedProxy;
        savedProxy = null;
        try {
          p.finishTransition();
        } catch (_e) {
        }
      }
      if (lifecycleNotifiedStart && lifecycleHost !== null) {
        lifecycleNotifiedStart = false;
        lifecycleHost.notifyTransitionEnd(isPushLike);
      }
    };

    const flushCb = (): void => {
      finalize(isPushLike, true);
    };

    const anim: NavigationAnimatedTransition = {
      timeout: spec.navTimeoutMs,
      transition: (proxy: NavigationTransitionProxy): void => {
        savedProxy = proxy;
        PageTransitionEngine.activeFinishFn = flushCb;
        const stepSpec: PageSpringSpec = isPushLike ? spec.push : spec.pop;
        Motion.beginTransitionPriority('nav_page', resolveNavTransitionPriorityHoldMs(stepSpec));
        Motion.endTransitionPriority('nav_intercept');
        if (lifecycleHost !== null) {
          lifecycleNotifiedStart = true;
          lifecycleHost.notifyTransitionStart(isPushLike);
        }
        PageTransitionEngine.activeTimer = setTimeout(() => {
          PageTransitionEngine.activeTimer = -1;
          finalize(isPushLike, true);
        }, stepSpec.fallbackMs);

        try {
          if (isPushLike) {
            uiCtx.animateToImmediately({ duration: 0 }, () => {
              if (fromSurface !== null) {
                if (fromUseGroup) {
                  fromSurface.setRenderGroup(true);
                }
                if (slideOnlyTransition) {
                  fromSurface.setSlideOnly(0);
                } else {
                  fromSurface.setTransform(0, 1, '50%', 1);
                }
              }
              if (toSurface !== null) {
                if (toUseGroup) {
                  toSurface.setRenderGroup(true);
                }
                if (slideOnlyTransition) {
                  // 深色视频舞台页与重磨砂图文/动态详情页：保持不透明纯平移，消除整页缩放上移错位与重影掉帧
                  toSurface.setSlideOnly(enterStartX);
                } else {
                  toSurface.setTransform(enterStartX, spec.enterStartScale, '0%', 0.01);
                }
              }
            });

            if (stepSpec.useSpring) {
              if (slideOnlyTransition) {
                // 单闭包高阻尼物理滑入（零平行 animateTo 竞争、零页面缩放/透明重绘）
                uiCtx.animateTo({
                  curve: Motion.navPagePushSlideCurve(speed, mode, true),
                  expectedFrameRateRange: Motion.highPriorityFrameRate(),
                  onFinish: () => {
                    finalize(true, true);
                  }
                }, () => {
                  if (toSurface !== null) {
                    toSurface.setSlideOnly(0);
                  }
                  if (fromSurface !== null) {
                    fromSurface.setSlideOnly(underlayX);
                  }
                });
              } else {
                uiCtx.animateTo({
                  curve: Motion.navPagePushCurve(speed, mode),
                  expectedFrameRateRange: Motion.highPriorityFrameRate(),
                  onFinish: () => {
                    finalize(true, true);
                  }
                }, () => {
                  if (toSurface !== null) {
                    toSurface.setSlideAndScale(0, 1, '0%');
                  }
                  if (fromSurface !== null) {
                    fromSurface.setSlideAndScale(underlayX, spec.underlayScale, '50%');
                  }
                });
                uiCtx.animateTo({
                  duration: spec.fadeMs,
                  curve: Motion.smoothDecelFor(speed),
                  expectedFrameRateRange: Motion.highPriorityFrameRate()
                }, () => {
                  if (toSurface !== null) {
                    toSurface.setOpacityOnly(1);
                  }
                  if (animateUnderlayOpacity && fromSurface !== null) {
                    fromSurface.setOpacityOnly(spec.underlayOpacity);
                  }
                });
              }
            } else {
              uiCtx.animateTo({
                duration: stepSpec.nominalMs,
                curve: Motion.smoothDecelFor(speed),
                expectedFrameRateRange: Motion.highPriorityFrameRate(),
                onFinish: () => {
                  finalize(true, true);
                }
              }, () => {
                if (toSurface !== null) {
                  if (slideOnlyTransition) {
                    toSurface.setSlideOnly(0);
                  } else {
                    toSurface.setTransform(0, 1, '0%', 1);
                  }
                }
                if (fromSurface !== null) {
                  if (slideOnlyTransition) {
                    fromSurface.setSlideOnly(underlayX);
                  } else if (animateUnderlayOpacity) {
                    fromSurface.setTransform(underlayX, spec.underlayScale, '50%', spec.underlayOpacity);
                  } else {
                    fromSurface.setSlideAndScale(underlayX, spec.underlayScale, '50%');
                  }
                }
              });
            }
          } else {
            // POP：顶层页轻盈右滑淡出，下层页从左侧弹性回弹归位（静止态双页启用 GPU 离屏合批，零逐帧阴影/重绘）
            uiCtx.animateToImmediately({ duration: 0 }, () => {
              if (fromSurface !== null) {
                if (fromUseGroup) {
                  fromSurface.setRenderGroup(true);
                }
                if (slideOnlyTransition) {
                  fromSurface.setSlideOnly(0);
                } else {
                  fromSurface.setTransform(0, 1, '50%', 1);
                }
              }
              if (toSurface !== null) {
                if (toUseGroup) {
                  toSurface.setRenderGroup(true);
                }
                if (slideOnlyTransition) {
                  toSurface.setSlideOnly(underlayX);
                } else {
                  toSurface.setTransform(underlayX, spec.underlayScale, '50%', animateUnderlayOpacity ? spec.underlayOpacity : 1);
                }
              }
            });

            if (slideOnlyTransition) {
              // 深色视频舞台页、设置类路由与重磨砂图文/动态详情页非 Hero 退场：纯 GPU 不透明整页右滑离屏（零缩放/渐隐重影），
              // 底层主壳页同步平滑归位；灵动档弹簧截断不可见亚像素尾段（~1.22x 标称时长即刻收口），避免退回后触控空等 200ms+。
              if (stepSpec.useSpring) {
                const popSettleMs: number = resolveNavPopSpringSettleMs(stepSpec);
                if (PageTransitionEngine.activeTimer >= 0) {
                  clearTimeout(PageTransitionEngine.activeTimer);
                }
                PageTransitionEngine.activeTimer = setTimeout(() => {
                  PageTransitionEngine.activeTimer = -1;
                  finalize(false, true);
                }, popSettleMs);
                uiCtx.animateTo({
                  curve: Motion.navPagePushSlideCurve(speed, mode, true),
                  expectedFrameRateRange: Motion.highPriorityFrameRate(),
                  onFinish: () => {
                    finalize(false, true);
                  }
                }, () => {
                  if (fromSurface !== null) {
                    fromSurface.setSlideOnly(winW);
                  }
                  if (toSurface !== null) {
                    toSurface.setSlideOnly(0);
                  }
                });
              } else {
                uiCtx.animateTo({
                  duration: stepSpec.nominalMs,
                  curve: Motion.smoothDecelFor(speed),
                  expectedFrameRateRange: Motion.highPriorityFrameRate(),
                  onFinish: () => {
                    finalize(false, true);
                  }
                }, () => {
                  if (fromSurface !== null) {
                    fromSurface.setSlideOnly(winW);
                  }
                  if (toSurface !== null) {
                    toSurface.setSlideOnly(0);
                  }
                });
              }
            } else if (stepSpec.useSpring) {
              const popSettleMs: number = resolveNavPopSpringSettleMs(stepSpec);
              if (PageTransitionEngine.activeTimer >= 0) {
                clearTimeout(PageTransitionEngine.activeTimer);
              }
              PageTransitionEngine.activeTimer = setTimeout(() => {
                PageTransitionEngine.activeTimer = -1;
                finalize(false, true);
              }, popSettleMs);
              uiCtx.animateTo({
                curve: Motion.navPagePopCurve(speed, mode),
                expectedFrameRateRange: Motion.highPriorityFrameRate(),
                onFinish: () => {
                  finalize(false, true);
                }
              }, () => {
                if (fromSurface !== null) {
                  fromSurface.setSlideAndScale(enterStartX, spec.enterStartScale, '50%');
                }
                if (toSurface !== null) {
                  toSurface.setSlideAndScale(0, 1, '50%');
                }
              });
              uiCtx.animateTo({
                duration: Math.max(90, Math.round(stepSpec.nominalMs * 0.52)),
                curve: Motion.smoothDecelFor(speed),
                expectedFrameRateRange: Motion.highPriorityFrameRate()
              }, () => {
                if (fromSurface !== null) {
                  fromSurface.setOpacityOnly(0);
                }
                if (animateUnderlayOpacity && toSurface !== null) {
                  toSurface.setOpacityOnly(1);
                }
              });
            } else {
              uiCtx.animateTo({
                duration: stepSpec.nominalMs,
                curve: Motion.smoothDecelFor(speed),
                expectedFrameRateRange: Motion.highPriorityFrameRate(),
                onFinish: () => {
                  finalize(false, true);
                }
              }, () => {
                if (fromSurface !== null) {
                  fromSurface.setTransform(enterStartX, spec.enterStartScale, '50%', 0);
                }
                if (toSurface !== null) {
                  if (animateUnderlayOpacity) {
                    toSurface.setTransform(0, 1, '50%', 1);
                  } else {
                    toSurface.setSlideAndScale(0, 1, '50%');
                  }
                }
              });
            }
          }
        } catch (_e) {
          finalize(true, true);
        }
      },
      onTransitionEnd: (ok: boolean): void => {
        if (ok === false) {
          // 系统取消或被打断：同时还原两页至正常态，杜绝残影或半透明卡死
          if (fromSurface !== null) {
            fromSurface.resetIdentity();
          }
          if (toSurface !== null) {
            toSurface.resetIdentity();
          }
          finalize(true, true);
          return;
        }
        if (isPushLike) {
          finalize(true, true);
        } else {
          // POP 正常完成后保持退场页透明直至销毁（防末帧闪回），同时确保回归页精确归位
          finalize(false, true);
        }
      }
    };
    return anim;
  }
}
