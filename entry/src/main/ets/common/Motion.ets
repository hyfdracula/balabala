import curves from '@ohos.curves';

export const MOTION_VIVID: string = 'vivid';
export const MOTION_CLASSIC: string = 'classic';

/**
 * 卡片瀑布绽放的空间距离追踪器（移植自 Agent Mobile）：
 * 通过 onAreaChange 记录各卡片真实纵向中心坐标（vp），
 * 以恒定空间传播速度（0.32 ms/vp，封顶 340ms）换算首屏错峰延时，
 * 仅写入普通 Map，零多余重绘；上滑滚动复用卡片零延迟。
 */
export class BloomWaveTracker {
  private centers: Map<string, number> = new Map<string, number>();

  record(key: string, area: Area): void {
    const gy: number = Number(area.globalPosition.y);
    const h: number = Number(area.height);
    if (!Number.isFinite(gy) || !Number.isFinite(h)) {
      return;
    }
    const centerY: number = gy + (h > 0 ? h * 0.5 : 0);
    this.centers.set(key, centerY);
  }

  reset(): void {
    this.centers.clear();
  }

  distanceOf(key: string, fallbackDistanceVp: number): number {
    const cy: number | undefined = this.centers.get(key);
    if (cy === undefined) {
      return fallbackDistanceVp > 0 ? fallbackDistanceVp : 0;
    }
    let originY: number = cy;
    let hasVisible: boolean = false;
    this.centers.forEach((v: number) => {
      if (v >= 0) {
        if (!hasVisible || v < originY) {
          originY = v;
          hasVisible = true;
        }
      }
    });
    if (!hasVisible) {
      this.centers.forEach((v: number) => {
        if (v < originY) {
          originY = v;
        }
      });
    }
    const dist: number = cy - originY;
    return dist > 0 ? dist : 0;
  }
}

/**
 * 全站统一物理动效引擎（严格遵循 Agent Mobile 快慢有序曲线规范）：
 * - unifiedElastic：springMotion(0.44, 0.82) — 首屏空间绽放、顶栏滑入、输入框跟弹；
 * - springPhysics：springMotion(0.34, 0.88) — 容器展开、通用交互；
 * - springSnappy：springMotion(0.24, 0.84) — 按压回弹、分段滑块、锚点弹窗、三连反馈；
 * - flagshipSheet：springMotion(0.32, 0.88) — 评论/选集/AI 总结高帧率悬浮抽屉；
 * - flagshipParallax：springMotion(0.38, 0.90) — 动态页左右切 UP 主与频道横滑过渡。
 */
export class Motion {
  static readonly fade: number = 160;
  static readonly move: number = 220;
  static readonly emph: number = 320;

  /** 视频流卡片绽放采用克制的 0.92 轻浮入场，兼顾灵动空间波纹与画面清爽不花哨 */
  static readonly CARD_BLOOM_SCALE_START: number = 0.92;
  static readonly CARD_BLOOM_LIFT_VP: number = 14;
  static readonly BLOOM_MS_PER_VP: number = 0.32;
  static readonly BLOOM_MAX_STAGGER_MS: number = 320;
  static readonly BLOOM_FALLBACK_STEP_VP: number = 96;

  static readonly std = curves.cubicBezierCurve(0.2, 0.72, 0.32, 1);
  static readonly unifiedElastic = curves.springMotion(0.44, 0.82);
  static readonly unifiedElasticScroll = curves.interpolatingSpring(0, 1, 203.917, 23.419);
  static readonly springPhysics = curves.springMotion(0.34, 0.88);
  static readonly springSnappy = curves.springMotion(0.24, 0.84);
  static readonly springFollow = curves.responsiveSpringMotion(0.28, 0.88);

  private static cachedNumTrans: NumericTextTransition | undefined = undefined;
  private static cachedReplaceFx: ReplaceSymbolEffect | undefined = undefined;
  private static cachedHdsVisual: boolean | undefined = undefined;

  static normalize(raw: string): string {
    return raw === MOTION_CLASSIC ? MOTION_CLASSIC : MOTION_VIVID;
  }

  static isFlagship(mode?: string): boolean {
    if (mode !== undefined) {
      return mode !== MOTION_CLASSIC;
    }
    const stored: string | undefined = AppStorage.get<string>('motionMode');
    return stored !== MOTION_CLASSIC;
  }

  static isEnterSuppressed(): boolean {
    const until: number | undefined = AppStorage.get<number>('themeSuppressUntil');
    return until !== undefined && Date.now() < until;
  }

  static baseElastic(delayMs: number = 0): AnimateParam {
    if (delayMs > 0) {
      const delayed: AnimateParam = { delay: delayMs, curve: Motion.unifiedElastic };
      return delayed;
    }
    const opts: AnimateParam = { curve: Motion.unifiedElastic };
    return opts;
  }

  static flagshipSpring(): AnimateParam {
    const opts: AnimateParam = { curve: Motion.springPhysics };
    return opts;
  }

  static flagshipSnappy(): AnimateParam {
    const opts: AnimateParam = { curve: Motion.springSnappy };
    return opts;
  }

  static flagshipSheet(): AnimateParam {
    const opts: AnimateParam = { curve: curves.springMotion(0.32, 0.88) };
    return opts;
  }

  static flagshipParallax(): AnimateParam {
    const opts: AnimateParam = { curve: curves.springMotion(0.38, 0.90) };
    return opts;
  }

  static fadeOpts(): AnimateParam {
    const opts: AnimateParam = { duration: Motion.fade, curve: Motion.std };
    return opts;
  }

  static bloomDelayByDistance(distanceVp: number, baseDelay: number = 14): number {
    const d: number = distanceVp > 0 ? distanceVp : 0;
    const raw: number = Math.round(d * Motion.BLOOM_MS_PER_VP);
    const clamped: number = raw > Motion.BLOOM_MAX_STAGGER_MS ? Motion.BLOOM_MAX_STAGGER_MS : raw;
    return baseDelay + clamped;
  }

  static bloomOpacityAnimByDist(distanceVp: number, mode: string, baseDelay: number = 14): AnimateParam | undefined {
    if (!Motion.isFlagship(mode) || distanceVp < 0) {
      return undefined;
    }
    const opts: AnimateParam = {
      duration: 180,
      delay: Motion.bloomDelayByDistance(distanceVp, baseDelay),
      curve: Motion.std
    };
    return opts;
  }

  static bloomTransformAnimByDist(distanceVp: number, mode: string, baseDelay: number = 14): AnimateParam | undefined {
    if (!Motion.isFlagship(mode) || distanceVp < 0) {
      return undefined;
    }
    const opts: AnimateParam = {
      delay: Motion.bloomDelayByDistance(distanceVp, baseDelay),
      curve: Motion.unifiedElastic
    };
    return opts;
  }

  /** 动态页左右切 UP 主 / 频道同构页左右横推视差转场（方向随点击左/右 UP 自动翻转） */
  static horizontalSlide(forward: boolean, mode: string): TransitionEffect {
    if (!Motion.isFlagship(mode)) {
      return TransitionEffect.OPACITY.animation({ duration: 150, curve: Motion.std });
    }
    const anim: AnimateParam = Motion.flagshipParallax();
    const enterX: string = forward ? '26%' : '-26%';
    const exitX: string = forward ? '-18%' : '18%';
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: 170, curve: Motion.std })
        .combine(TransitionEffect.translate({ x: enterX }).animation(anim)),
      TransitionEffect.OPACITY.animation({ duration: 130, curve: Motion.std })
        .combine(TransitionEffect.translate({ x: exitX }).animation(anim))
    );
  }

  /** 锚点液态玻璃弹窗菜单转场 */
  static popupMenuTransition(mode: string, anchorRight: boolean = true): TransitionEffect {
    const cx: string = anchorRight ? '94%' : '6%';
    if (!Motion.isFlagship(mode)) {
      return TransitionEffect.asymmetric(
        TransitionEffect.OPACITY.animation({ duration: 120, curve: Motion.std })
          .combine(TransitionEffect.scale({ x: 0.94, y: 0.94, centerX: cx, centerY: '0%' })
            .animation({ curve: Motion.springSnappy })),
        TransitionEffect.OPACITY.animation({ duration: 100, curve: Motion.std })
      );
    }
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: 130, curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.84, y: 0.84, centerX: cx, centerY: '0%' })
          .animation({ curve: Motion.springSnappy }))
        .combine(TransitionEffect.translate({ y: -5 }).animation({ curve: Motion.springSnappy })),
      TransitionEffect.OPACITY.animation({ duration: 100, curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.90, y: 0.90, centerX: cx, centerY: '0%' })
          .animation({ duration: 100, curve: Motion.std }))
    );
  }

  /** 悬浮胶囊（空降跳过按钮、回到顶部按钮等）进出场转场 */
  static pillFloatTransition(): TransitionEffect {
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: 150, curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.84, y: 0.84 }).animation({ curve: Motion.springSnappy }))
        .combine(TransitionEffect.translate({ y: 12 }).animation({ curve: Motion.springSnappy })),
      TransitionEffect.OPACITY.animation({ duration: 120, curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.9, y: 0.9 }).animation({ duration: 120, curve: Motion.std }))
    );
  }

  /** 鸿蒙原生正整数数字翻滚转场（点赞/投币/待看数） */
  static numTransition(): Optional<ContentTransition> {
    if (Motion.cachedNumTrans === undefined) {
      const opts: NumericTextTransitionOptions = {
        flipDirection: FlipDirection.DOWN,
        enableBlur: false
      };
      Motion.cachedNumTrans = new NumericTextTransition(opts);
    }
    return Motion.cachedNumTrans;
  }

  static geoId(id: string): string {
    return id;
  }

  static replaceEffect(): ReplaceSymbolEffect {
    if (Motion.cachedReplaceFx === undefined) {
      Motion.cachedReplaceFx = new ReplaceSymbolEffect(EffectScope.WHOLE, ReplaceEffectType.CROSS_FADE);
    }
    return Motion.cachedReplaceFx;
  }

  static bounceEffect(dir: EffectDirection): BounceSymbolEffect {
    return new BounceSymbolEffect(EffectScope.WHOLE, dir);
  }

  static hdsVisualReady(): boolean {
    if (Motion.cachedHdsVisual === undefined) {
      try {
        Motion.cachedHdsVisual = canIUse('SystemCapability.UIDesign.HDSComponent.Core');
      } catch (_e) {
        Motion.cachedHdsVisual = false;
      }
    }
    return Motion.cachedHdsVisual === true;
  }
}
