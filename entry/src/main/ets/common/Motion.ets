import curves from '@ohos.curves';
import {
  NavPageChoreographySpec,
  PageSpringSpec,
  ShellTabChoreographySpec,
  resolveBloomCoordinatedDelayMs,
  resolveNavPageChoreography,
  resolveShellTabChoreography,
  resolveSwiperSpringSpec,
  resolveTransitionSettleWaitCapMs
} from './PageTransitionPolicy';

export const MOTION_VIVID: string = 'vivid';
export const MOTION_CLASSIC: string = 'classic';

/** 全站动画速度三档：优雅 / 均衡（默认）/ 快速 */
export const ANIM_SPEED_ELEGANT: string = 'elegant';
export const ANIM_SPEED_BALANCED: string = 'balanced';
export const ANIM_SPEED_FAST: string = 'fast';

export const ENTER_ANIM_SCALE: string = 'scale';
export const ENTER_ANIM_GLOW: string = 'glow';
export const ENTER_ANIM_FLOAT: string = 'float';
export const ENTER_ANIM_OFF: string = 'off';

/**
 * 卡片瀑布绽放的空间距离追踪器：
 * 通过 onAreaChange 记录各卡片与分组标题的真实纵向中心坐标（vp），
 * 以恒定空间传播速度（0.32 ms/vp，封顶 340ms）换算首屏错峰延时；
 * 仅维护普通 Map，零多余重绘，长列表第 19 项起自动跳过错峰以保持 120Hz 流畅。
 */
export class BloomWaveTracker {
  private centers: Map<string, number> = new Map<string, number>();
  private heights: Map<string, number> = new Map<string, number>();
  private enterCallback: (() => void) | null = null;
  private enterTimer: number = -1;
  private fallbackTimer: number = -1;
  private settleTimer: number = -1;
  private enterDelayMs: number = 40;
  private settled: boolean = false;

  private triggerArmedEnterIfNeeded(): void {
    if (this.enterCallback === null || this.enterTimer >= 0) {
      return;
    }
    if (this.fallbackTimer >= 0) {
      clearTimeout(this.fallbackTimer);
      this.fallbackTimer = -1;
    }
    const cb: (() => void) | null = this.enterCallback;
    this.enterCallback = null;
    const effectiveDelay: number = resolveBloomCoordinatedDelayMs(
      this.enterDelayMs,
      Motion.remainingTransitionMs('nav_page')
    );
    this.enterTimer = setTimeout(() => {
      this.enterTimer = -1;
      if (cb !== null) {
        cb();
      }
      this.scheduleSettleSoon();
    }, effectiveDelay);
  }

  private scheduleSettleSoon(): void {
    if (this.settleTimer >= 0) {
      clearTimeout(this.settleTimer);
    }
    this.settleTimer = setTimeout(() => {
      this.settleTimer = -1;
      this.settled = true;
    }, 120);
  }

  isSettled(): boolean {
    return this.settled;
  }

  markSettled(): void {
    if (this.settleTimer >= 0) {
      clearTimeout(this.settleTimer);
      this.settleTimer = -1;
    }
    this.settled = true;
  }

  /**
   * 仅响应尺寸变化（配合 `.onSizeChange` 使用）：
   * 滚动期间零触发，彻底消除 Scroll 内数十个 `.onAreaChange` 在 120Hz 滚动帧率下反复跨桥回调造成的设置页掉帧；
   * 仍完整记录超长卡片高度（> 420vp 收束缩放中心至 180vp）并在首帧真实布局后准时触发入场动效。
   */
  recordSize(key: string, size: SizeOptions): void {
    if (this.settled) {
      return;
    }
    const h: number = Number(size.height ?? 0);
    if (Number.isFinite(h) && h > 0) {
      this.heights.set(key, h);
    }
    this.triggerArmedEnterIfNeeded();
  }

  record(key: string, area: Area): void {
    if (this.settled) {
      return;
    }
    const gy: number = Number(area.globalPosition.y);
    const h: number = Number(area.height);
    if (!Number.isFinite(gy) || !Number.isFinite(h)) {
      return;
    }
    this.heights.set(key, h);
    const effectiveH: number = h > 240 ? 240 : (h > 0 ? h : 0);
    const centerY: number = gy + effectiveH * 0.5;
    this.centers.set(key, centerY);
    this.triggerArmedEnterIfNeeded();
  }

  /**
   * 延后至首帧真实布局完成（首个 onSizeChange / onAreaChange 上报）后再触发 entered = true：
   * 彻底杜绝重型设置子页（如 80+ 行的播放设置）在同步构建期超过 36ms 导致定时器提前触发、吞掉首帧飞入动画的问题。
   */
  armEnter(onFire: () => void, postLayoutDelayMs: number = 40): void {
    this.reset();
    this.settled = false;
    this.enterCallback = onFire;
    this.enterDelayMs = postLayoutDelayMs;
    this.fallbackTimer = setTimeout(() => {
      this.fallbackTimer = -1;
      const cb: (() => void) | null = this.enterCallback;
      this.enterCallback = null;
      if (cb !== null) {
        cb();
      }
      this.scheduleSettleSoon();
    }, 520);
  }

  cancelEnter(): void {
    this.enterCallback = null;
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
    if (this.fallbackTimer >= 0) {
      clearTimeout(this.fallbackTimer);
      this.fallbackTimer = -1;
    }
    if (this.settleTimer >= 0) {
      clearTimeout(this.settleTimer);
      this.settleTimer = -1;
    }
  }

  reset(): void {
    this.cancelEnter();
    this.settled = false;
    this.centers.clear();
    this.heights.clear();
  }

  /** 超长单卡（高度 > 420vp 延伸至屏底外）将绽放锚点收束至可视区上半部 180vp，避免从屏幕底边外飞入 */
  scaleCenterY(key: string): string {
    const h: number | undefined = this.heights.get(key);
    if (h !== undefined && h > 420) {
      return '180vp';
    }
    return '50%';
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
 * 全站统一物理动效引擎（非线性变速 + 120Hz 高优先级帧率提示 + 优雅/均衡/快速三档速度联动）：
 * - 通过 ExpectedFrameRateRange 主动向鸿蒙 LTPO 调度器申请 90~120Hz 高刷新率窗口，提升转场与交互动画优先级；
 * - 维护全局动画优先级门控（beginTransitionPriority / endTransitionPriority），在转场与全屏切换期间自动让后台预缓存让行；
 * - 全部物理弹簧、非对称浮层、页面切入切出、Swiper 切换与一镜到底均按三档速度（优雅 1.70x / 均衡 1.00x / 快速 0.52x）协调变速，
 *   并支持传入组件级 @StorageProp('animationSpeed') 显式参数以驱动已挂载 ArkUI 节点即时热刷新。
 */
export class Motion {
  static readonly fade: number = 160;
  static readonly move: number = 220;
  static readonly emph: number = 320;

  /** 独立圆角卡片中心轴等比绽放初值（零纵向 translateY 防抖动） */
  static readonly CARD_AXIS_SCALE_START: number = 0.04;
  /** 视频流卡片默认缩放初值（配合用户可选缩放/微亮/上浮入场设置） */
  static readonly CARD_BLOOM_SCALE_START: number = 0.92;
  static readonly CARD_BLOOM_LIFT_VP: number = 14;

  static readonly BLOOM_MS_PER_VP: number = 0.32;
  static readonly BLOOM_MAX_STAGGER_MS: number = 340;
  static readonly BLOOM_FALLBACK_STEP_VP: number = 96;
  static readonly BLOOM_MAX_ITEMS: number = 18;
  static readonly BASE_DELAY_PRIMARY: number = 16;
  static readonly BASE_DELAY_SECONDARY: number = 112;

  /** 顶栏右 -> 左错峰横扫规范参数（一级主页） */
  static readonly HDR_PRIMARY_RIGHT_OUTER_X: number = -280;
  static readonly HDR_PRIMARY_RIGHT_OUTER_DELAY: number = 10;
  static readonly HDR_PRIMARY_RIGHT_INNER_X: number = -240;
  static readonly HDR_PRIMARY_RIGHT_INNER_DELAY: number = 52;
  static readonly HDR_PRIMARY_LEFT_X: number = -210;
  static readonly HDR_PRIMARY_LEFT_DELAY: number = 118;

  /** 顶栏右 -> 左错峰横扫规范参数（二/三级子页） */
  static readonly HDR_SUB_RIGHT_X: number = -150;
  static readonly HDR_SUB_RIGHT_DELAY: number = 40;
  static readonly HDR_SUB_TITLE_X: number = -110;
  static readonly HDR_SUB_TITLE_DELAY: number = 78;
  static readonly HDR_SUB_BACK_X: number = -64;
  static readonly HDR_SUB_BACK_DELAY: number = 160;

  /** 二段式 180° 图标旋正相对宿主卡片延时 */
  static readonly ICON_BEAT1_OFFSET_MS: number = 64;
  static readonly ICON_BEAT2_OFFSET_MS: number = 88;

  static readonly std: ICurve = curves.cubicBezierCurve(0.2, 0.72, 0.32, 1);
  /** 非线性变速页面切入/切出曲线（优雅档舒展柔和、均衡档顺滑平衡、快速档脆落直达） */
  static readonly smoothDecel: ICurve = curves.cubicBezierCurve(0.22, 0.88, 0.30, 1.0);
  static readonly smoothDecelElegant: ICurve = curves.cubicBezierCurve(0.24, 0.80, 0.30, 1.0);
  static readonly smoothDecelFast: ICurve = curves.cubicBezierCurve(0.22, 0.90, 0.34, 1.0);
  static readonly unifiedElastic: ICurve = curves.springMotion(0.44, 0.82);
  static readonly unifiedElasticElegant: ICurve = curves.springMotion(0.76, 0.84);
  static readonly unifiedElasticFast: ICurve = curves.springMotion(0.22, 0.90);
  static readonly unifiedElasticScroll: ICurve = curves.interpolatingSpring(0, 1, 203.917, 23.419);
  /** 主页一镜到底跨行列重组专用舒展物理弹簧（零晃动，清晰展现每张卡片优雅滑入目标卡位） */
  static readonly layoutMorphSpring: ICurve = curves.springMotion(0.50, 0.84);
  static readonly layoutMorphElegant: ICurve = curves.springMotion(0.86, 0.86);
  static readonly layoutMorphFast: ICurve = curves.springMotion(0.26, 0.92);
  static readonly layoutMorphScroll: ICurve = curves.interpolatingSpring(0, 1, 157.914, 21.112);
  static readonly iconFlyScaleSpring: ICurve = curves.springMotion(0.34, 0.72);
  static readonly iconFlyScaleElegant: ICurve = curves.springMotion(0.58, 0.74);
  static readonly iconFlyScaleFast: ICurve = curves.springMotion(0.19, 0.80);
  static readonly iconFlyRotateSpring: ICurve = curves.springMotion(0.48, 0.66);
  static readonly iconFlyRotateElegant: ICurve = curves.springMotion(0.82, 0.68);
  static readonly iconFlyRotateFast: ICurve = curves.springMotion(0.26, 0.76);
  static readonly springPhysics: ICurve = curves.springMotion(0.34, 0.88);
  static readonly springPhysicsElegant: ICurve = curves.springMotion(0.60, 0.86);
  static readonly springPhysicsFast: ICurve = curves.springMotion(0.18, 0.92);
  static readonly springSnappy: ICurve = curves.springMotion(0.24, 0.84);
  static readonly springSnappyElegant: ICurve = curves.springMotion(0.44, 0.86);
  static readonly springSnappyFast: ICurve = curves.springMotion(0.13, 0.92);
  static readonly springFollow: ICurve = curves.responsiveSpringMotion(0.28, 0.88);
  static readonly springFollowElegant: ICurve = curves.responsiveSpringMotion(0.48, 0.88);
  static readonly springFollowFast: ICurve = curves.responsiveSpringMotion(0.16, 0.92);
  static readonly sheetSpringBalanced: ICurve = curves.springMotion(0.32, 0.88);
  static readonly sheetSpringElegant: ICurve = curves.springMotion(0.56, 0.86);
  static readonly sheetSpringFast: ICurve = curves.springMotion(0.17, 0.92);
  /** 贴边侧栏滑入专用临界阻尼物理弹簧（与 Story 评论抽屉同响应节拍 0.32/0.56/0.17，高阻尼杜绝右缘过冲露黑缝） */
  static readonly sideDrawerSpringBalanced: ICurve = curves.springMotion(0.32, 0.96);
  static readonly sideDrawerSpringElegant: ICurve = curves.springMotion(0.56, 0.95);
  static readonly sideDrawerSpringFast: ICurve = curves.springMotion(0.17, 0.97);
  static readonly parallaxSpringBalanced: ICurve = curves.springMotion(0.38, 0.90);
  static readonly parallaxSpringElegant: ICurve = curves.springMotion(0.66, 0.88);
  static readonly parallaxSpringFast: ICurve = curves.springMotion(0.20, 0.92);
  /** 全站页面切换 / Swiper 切页 / 底栏切页物理回弹弹簧曲线（三档速度独立标定，轻快利落且保留柔韧回弹） */
  static readonly navPushSpringBalanced: ICurve = curves.springMotion(0.36, 0.82);
  static readonly navPushSpringElegant: ICurve = curves.springMotion(0.62, 0.80);
  static readonly navPushSpringFast: ICurve = curves.springMotion(0.21, 0.85);
  static readonly navPushDarkSlideBalanced: ICurve = curves.springMotion(0.36, 0.96);
  static readonly navPushDarkSlideElegant: ICurve = curves.springMotion(0.62, 0.95);
  static readonly navPushDarkSlideFast: ICurve = curves.springMotion(0.21, 0.97);
  static readonly navPopSpringBalanced: ICurve = curves.springMotion(0.33, 0.83);
  static readonly navPopSpringElegant: ICurve = curves.springMotion(0.58, 0.81);
  static readonly navPopSpringFast: ICurve = curves.springMotion(0.19, 0.86);
  static readonly swiperSpringBalanced: ICurve = curves.springMotion(0.46, 0.79);
  static readonly swiperSpringElegant: ICurve = curves.springMotion(0.76, 0.77);
  static readonly swiperSpringFast: ICurve = curves.springMotion(0.28, 0.84);
  static readonly shellTabSpringBalanced: ICurve = curves.springMotion(0.44, 0.78);
  static readonly shellTabSpringElegant: ICurve = curves.springMotion(0.74, 0.76);
  static readonly shellTabSpringFast: ICurve = curves.springMotion(0.26, 0.84);
  static readonly segmentThumbSpringBalanced: ICurve = curves.springMotion(0.38, 0.80);
  static readonly segmentThumbSpringElegant: ICurve = curves.springMotion(0.64, 0.78);
  static readonly segmentThumbSpringFast: ICurve = curves.springMotion(0.22, 0.86);
  /** 条目入场三套动效专属曲线（大幅增强感知度并拉开风格差异） */
  static readonly itemEnterScaleSpring: ICurve = curves.springMotion(0.46, 0.72);
  static readonly itemEnterScaleElegant: ICurve = curves.springMotion(0.78, 0.74);
  static readonly itemEnterScaleFast: ICurve = curves.springMotion(0.24, 0.82);
  static readonly itemEnterScaleClassic: ICurve = curves.springMotion(0.36, 0.78);
  static readonly itemEnterFloatSpring: ICurve = curves.springMotion(0.52, 0.84);
  static readonly itemEnterFloatElegant: ICurve = curves.springMotion(0.88, 0.86);
  static readonly itemEnterFloatFast: ICurve = curves.springMotion(0.27, 0.92);
  static readonly itemEnterGlowCurve: ICurve = curves.cubicBezierCurve(0.20, 0.84, 0.32, 1);

  private static readonly HIGH_PRIORITY_FPS: ExpectedFrameRateRange = { expected: 120, min: 90, max: 120 };
  private static readonly SMOOTH_FPS: ExpectedFrameRateRange = { expected: 120, min: 60, max: 120 };

  private static cachedNumTrans: NumericTextTransition | undefined = undefined;
  private static cachedReplaceFx: ReplaceSymbolEffect | undefined = undefined;
  private static cachedHdsVisual: boolean | undefined = undefined;
  private static cachedPopupTrans: Map<string, TransitionEffect> = new Map<string, TransitionEffect>();
  private static cachedPlayOrbTrans: Map<string, TransitionEffect> = new Map<string, TransitionEffect>();
  private static cachedPlayOrbOpacityTrans: Map<string, TransitionEffect> = new Map<string, TransitionEffect>();

  // 全局动画优先级租约（转场/全屏切换期间让后台缓存/低优先级 IO 主动让行，杜绝抢占主线程掉帧）
  private static priorityDeadlines: Map<string, number> = new Map<string, number>();
  private static priorityExpiryTimer: number = -1;
  private static idleHooks: Array<() => void> = [];
  private static onceIdleHooks: Array<() => void> = [];

  /** 高优先级转场期望帧率（一镜到底、全屏切屏、界面主切入切出） */
  static highPriorityFrameRate(): ExpectedFrameRateRange {
    return Motion.HIGH_PRIORITY_FPS;
  }

  /** 常规交互平滑期望帧率（页签切换、浮层面板、展开收起） */
  static smoothFrameRate(): ExpectedFrameRateRange {
    return Motion.SMOOTH_FPS;
  }

  static normalizeAnimSpeed(raw: string): string {
    if (raw === ANIM_SPEED_ELEGANT || raw === ANIM_SPEED_FAST) {
      return raw;
    }
    return ANIM_SPEED_BALANCED;
  }

  static currentAnimSpeed(): string {
    const stored: string | undefined = AppStorage.get<string>('animationSpeed');
    return stored !== undefined ? Motion.normalizeAnimSpeed(stored) : ANIM_SPEED_BALANCED;
  }

  static animSpeedLabel(speed?: string): string {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return '优雅';
    }
    if (s === ANIM_SPEED_FAST) {
      return '快速';
    }
    return '均衡';
  }

  static animSpeedBadgeText(speed?: string): string {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return '1.7x 舒展';
    }
    if (s === ANIM_SPEED_FAST) {
      return '0.5x 疾速';
    }
    return '1.0x 默认';
  }

  /** 将基础时长按当前三档动画速度（优雅 1.70x / 均衡 1.00x / 快速 0.52x）换算，确保三档肉眼可清晰区分 */
  static speedFactor(speed?: string): number {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return 1.70;
    }
    if (s === ANIM_SPEED_FAST) {
      return 0.52;
    }
    return 1.0;
  }

  /** 错峰延时三档倍率（优雅 1.65x / 均衡 1.00x / 快速 0.48x） */
  static delayFactor(speed?: string): number {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return 1.65;
    }
    if (s === ANIM_SPEED_FAST) {
      return 0.48;
    }
    return 1.0;
  }

  static scaleDuration(baseMs: number, speed?: string, minMs: number = 40): number {
    if (baseMs <= 0) {
      return 0;
    }
    const scaled: number = Math.round(baseMs * Motion.speedFactor(speed));
    return scaled < minMs ? minMs : scaled;
  }

  static scaleDelay(baseDelayMs: number, speed?: string): number {
    if (baseDelayMs <= 0) {
      return 0;
    }
    return Math.max(0, Math.round(baseDelayMs * Motion.delayFactor(speed)));
  }

  /** 全站 Swiper 页签切换统一变速时长（快速 135ms / 均衡 260ms / 优雅 442ms，保留基线倍率契约） */
  static swiperDuration(baseMs: number = 260, speed?: string): number {
    return Motion.scaleDuration(baseMs, speed, 95);
  }

  /** 全站 Swiper 切页物理回弹弹簧曲线（灵动档欠阻尼柔韧回弹并继承手指初速度，经典档保持顺滑减速） */
  static swiperSpringFor(speed?: string, mode?: string): ICurve {
    if (!Motion.isFlagship(mode)) {
      return Motion.smoothDecelFor(speed);
    }
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return Motion.swiperSpringElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return Motion.swiperSpringFast;
    }
    return Motion.swiperSpringBalanced;
  }

  /** 全站 Swiper 切页高优先级窗口时长（毫秒），用于切页期间暂缓后台缓存 IO */
  static swiperPriorityHoldMs(speed?: string): number {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    const spec: PageSpringSpec = resolveSwiperSpringSpec(s, MOTION_VIVID);
    return spec.nominalMs + 160;
  }

  /** Navigation 自定义转场系统超时上限（按速度档自适应延长，避免弹簧尾段被系统超时提前截断） */
  static navTransitionTimeoutMs(speed?: string): number {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    const spec: NavPageChoreographySpec = resolveNavPageChoreography(s, MOTION_VIVID, false);
    return spec.navTimeoutMs;
  }

  /** Navigation 二级页推入主物理回弹弹簧曲线（灵动档欠阻尼柔弹，经典档顺滑减速） */
  static navPagePushCurve(speed?: string, mode?: string): ICurve {
    if (!Motion.isFlagship(mode)) {
      return Motion.smoothDecelFor(speed);
    }
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return Motion.navPushSpringElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return Motion.navPushSpringFast;
    }
    return Motion.navPushSpringBalanced;
  }

  /** Navigation 二级页推入水平位移曲线（深色舞台页自动收紧阻尼防浅色主壳交界露白） */
  static navPagePushSlideCurve(speed?: string, mode?: string, darkSurface: boolean = false): ICurve {
    if (!Motion.isFlagship(mode)) {
      return Motion.smoothDecelFor(speed);
    }
    if (!darkSurface) {
      return Motion.navPagePushCurve(speed, mode);
    }
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return Motion.navPushDarkSlideElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return Motion.navPushDarkSlideFast;
    }
    return Motion.navPushDarkSlideBalanced;
  }

  /** Navigation 二级页弹出物理回弹弹簧曲线 */
  static navPagePopCurve(speed?: string, mode?: string): ICurve {
    if (!Motion.isFlagship(mode)) {
      return Motion.smoothDecelFor(speed);
    }
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return Motion.navPopSpringElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return Motion.navPopSpringFast;
    }
    return Motion.navPopSpringBalanced;
  }

  /** 分段胶囊滑块弹性随动参数（与加长后的 Swiper 回弹节奏自然呼应） */
  static segmentThumbSpring(speed?: string): AnimateParam {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    const curve: ICurve = s === ANIM_SPEED_ELEGANT
      ? Motion.segmentThumbSpringElegant
      : (s === ANIM_SPEED_FAST ? Motion.segmentThumbSpringFast : Motion.segmentThumbSpringBalanced);
    const opts: AnimateParam = { curve: curve, expectedFrameRateRange: Motion.SMOOTH_FPS };
    return opts;
  }

  static smoothDecelFor(speed?: string): ICurve {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return Motion.smoothDecelElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return Motion.smoothDecelFast;
    }
    return Motion.smoothDecel;
  }

  private static elasticCurveFor(speed?: string): ICurve {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return Motion.unifiedElasticElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return Motion.unifiedElasticFast;
    }
    return Motion.unifiedElastic;
  }

  private static physicsCurveFor(speed?: string): ICurve {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return Motion.springPhysicsElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return Motion.springPhysicsFast;
    }
    return Motion.springPhysics;
  }

  private static snappyCurveFor(speed?: string): ICurve {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return Motion.springSnappyElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return Motion.springSnappyFast;
    }
    return Motion.springSnappy;
  }

  private static followCurveFor(speed?: string): ICurve {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return Motion.springFollowElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return Motion.springFollowFast;
    }
    return Motion.springFollow;
  }

  private static sheetCurveFor(speed?: string): ICurve {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return Motion.sheetSpringElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return Motion.sheetSpringFast;
    }
    return Motion.sheetSpringBalanced;
  }

  private static sideDrawerCurveFor(speed?: string): ICurve {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return Motion.sideDrawerSpringElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return Motion.sideDrawerSpringFast;
    }
    return Motion.sideDrawerSpringBalanced;
  }

  private static parallaxCurveFor(speed?: string): ICurve {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return Motion.parallaxSpringElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return Motion.parallaxSpringFast;
    }
    return Motion.parallaxSpringBalanced;
  }

  private static layoutMorphCurveFor(speed?: string): ICurve {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return Motion.layoutMorphElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return Motion.layoutMorphFast;
    }
    return Motion.layoutMorphSpring;
  }

  private static iconScaleCurveFor(speed?: string): ICurve {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return Motion.iconFlyScaleElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return Motion.iconFlyScaleFast;
    }
    return Motion.iconFlyScaleSpring;
  }

  private static iconRotateCurveFor(speed?: string): ICurve {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return Motion.iconFlyRotateElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return Motion.iconFlyRotateFast;
    }
    return Motion.iconFlyRotateSpring;
  }

  private static pruneExpiredPriorities(): boolean {
    if (Motion.priorityDeadlines.size === 0) {
      return false;
    }
    const now: number = Date.now();
    const expired: string[] = [];
    Motion.priorityDeadlines.forEach((deadline: number, tok: string) => {
      if (deadline <= now) {
        expired.push(tok);
      }
    });
    for (let i = 0; i < expired.length; i++) {
      Motion.priorityDeadlines.delete(expired[i]);
    }
    return Motion.priorityDeadlines.size > 0;
  }

  private static schedulePrioritySweep(): void {
    if (Motion.priorityExpiryTimer >= 0) {
      clearTimeout(Motion.priorityExpiryTimer);
      Motion.priorityExpiryTimer = -1;
    }
    if (Motion.priorityDeadlines.size === 0) {
      return;
    }
    const now: number = Date.now();
    let maxRemain: number = 0;
    Motion.priorityDeadlines.forEach((deadline: number) => {
      const rem: number = deadline - now;
      if (rem > maxRemain) {
        maxRemain = rem;
      }
    });
    Motion.priorityExpiryTimer = setTimeout(() => {
      Motion.priorityExpiryTimer = -1;
      if (!Motion.pruneExpiredPriorities()) {
        Motion.notifyTransitionIdle();
      } else {
        Motion.schedulePrioritySweep();
      }
    }, Math.max(40, Math.min(2600, maxRemain + 24)));
  }

  private static notifyTransitionIdle(): void {
    for (let i = 0; i < Motion.idleHooks.length; i++) {
      try {
        Motion.idleHooks[i]();
      } catch (_e) {
      }
    }
    if (Motion.onceIdleHooks.length > 0) {
      const pending: Array<() => void> = Motion.onceIdleHooks.slice();
      Motion.onceIdleHooks = [];
      for (let i = 0; i < pending.length; i++) {
        try {
          pending[i]();
        } catch (_e) {
        }
      }
    }
  }

  /** 声明高优先级动画窗口：期间后台非关键预缓存与磁盘 IO 自动让行，结束后自动唤醒 */
  static beginTransitionPriority(token: string, maxHoldMs: number = 700): void {
    const key: string = token !== '' ? token : 'default';
    const clampedHold: number = Math.max(120, Math.min(2600, maxHoldMs));
    Motion.priorityDeadlines.set(key, Date.now() + clampedHold);
    Motion.schedulePrioritySweep();
  }

  static endTransitionPriority(token: string): void {
    const key: string = token !== '' ? token : 'default';
    const had: boolean = Motion.priorityDeadlines.delete(key);
    if (!Motion.pruneExpiredPriorities()) {
      if (Motion.priorityExpiryTimer >= 0) {
        clearTimeout(Motion.priorityExpiryTimer);
        Motion.priorityExpiryTimer = -1;
      }
      if (had) {
        Motion.notifyTransitionIdle();
      }
    }
  }

  static isTransitionPriorityActive(): boolean {
    return Motion.pruneExpiredPriorities();
  }

  /** 查询指定或全部活跃动画优先级窗口的剩余毫秒数（空闲态返回 0） */
  static remainingTransitionMs(token?: string): number {
    if (!Motion.pruneExpiredPriorities()) {
      return 0;
    }
    const now: number = Date.now();
    if (token !== undefined && token !== '') {
      const dl: number | undefined = Motion.priorityDeadlines.get(token);
      if (dl === undefined) {
        return 0;
      }
      return dl > now ? (dl - now) : 0;
    }
    let maxRem: number = 0;
    Motion.priorityDeadlines.forEach((dl: number) => {
      const rem: number = dl - now;
      if (rem > maxRem) {
        maxRem = rem;
      }
    });
    return maxRem;
  }

  static registerTransitionIdleHook(fn: () => void): void {
    if (Motion.idleHooks.indexOf(fn) < 0) {
      Motion.idleHooks.push(fn);
    }
  }

  /**
   * 等待当前高优先级页面转场收敛（空闲态零等待立即 resolve）：
   * 供页面首屏数据请求与重型状态更新解耦——网络请求立即并发起跑，
   * 若在转场动画中途提前返回，则平稳等到落位瞬间再提交 @State，杜绝滑入中段重建掉帧。
   */
  static awaitTransitionSettle(maxWaitMs: number = 520): Promise<void> {
    if (!Motion.isTransitionPriorityActive()) {
      return Promise.resolve();
    }
    const capMs: number = resolveTransitionSettleWaitCapMs(maxWaitMs, Motion.currentAnimSpeed());
    return new Promise<void>((resolve: () => void) => {
      let settled: boolean = false;
      let timerId: number = -1;
      const finish = (): void => {
        if (settled) {
          return;
        }
        settled = true;
        if (timerId >= 0) {
          clearTimeout(timerId);
          timerId = -1;
        }
        const idx: number = Motion.onceIdleHooks.indexOf(finish);
        if (idx >= 0) {
          Motion.onceIdleHooks.splice(idx, 1);
        }
        resolve();
      };
      Motion.onceIdleHooks.push(finish);
      timerId = setTimeout(() => {
        timerId = -1;
        finish();
      }, capMs);
    });
  }

  /** 主外壳页签平滑物理回弹曲线（灵动档欠阻尼柔弹，经典档顺滑减速） */
  static tabSwitchSpringCurve(speed?: string, mode?: string): ICurve {
    if (!Motion.isFlagship(mode)) {
      return Motion.smoothDecelFor(speed);
    }
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (s === ANIM_SPEED_ELEGANT) {
      return Motion.shellTabSpringElegant;
    }
    if (s === ANIM_SPEED_FAST) {
      return Motion.shellTabSpringFast;
    }
    return Motion.shellTabSpringBalanced;
  }

  /** 主外壳页签平滑切入切出动画参数（灵动档物理回弹 + 120Hz 高优先级 + 三档速度联动） */
  static tabSwitchAnim(speed?: string, mode?: string): AnimateParam {
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    const m: string = mode !== undefined ? Motion.normalize(mode) : (Motion.isFlagship() ? MOTION_VIVID : MOTION_CLASSIC);
    const spec: ShellTabChoreographySpec = resolveShellTabChoreography(s, m);
    const opts: AnimateParam = {
      duration: spec.spring.nominalMs,
      curve: Motion.tabSwitchSpringCurve(s, m),
      expectedFrameRateRange: Motion.HIGH_PRIORITY_FPS
    };
    return opts;
  }

  static normalize(raw: string): string {
    return raw === MOTION_CLASSIC ? MOTION_CLASSIC : MOTION_VIVID;
  }

  static normalizeItemEnterAnim(raw: string): string {
    if (raw === ENTER_ANIM_GLOW || raw === ENTER_ANIM_FLOAT || raw === ENTER_ANIM_OFF) {
      return raw;
    }
    return ENTER_ANIM_SCALE;
  }

  static isItemEnterAnimEnabled(style: string): boolean {
    return Motion.normalizeItemEnterAnim(style) !== ENTER_ANIM_OFF;
  }

  static itemEnterStartScale(style: string): number {
    const s: string = Motion.normalizeItemEnterAnim(style);
    if (s === ENTER_ANIM_OFF || s === ENTER_ANIM_FLOAT) {
      return 1.0;
    }
    if (s === ENTER_ANIM_GLOW) {
      return 1.05;
    }
    return 0.72;
  }

  static itemEnterStartLift(style: string): number {
    const s: string = Motion.normalizeItemEnterAnim(style);
    if (s === ENTER_ANIM_OFF) {
      return 0;
    }
    if (s === ENTER_ANIM_FLOAT) {
      return 72;
    }
    return 0;
  }

  static itemEnterDelay(distanceVp: number, mode: string, baseDelay: number = 12, speed?: string): number {
    const d: number = distanceVp > 0 ? distanceVp : 0;
    if (!Motion.isFlagship(mode)) {
      const classicRaw: number = Math.round(d * 0.22);
      const classicClamped: number = classicRaw > 220 ? 220 : classicRaw;
      return Motion.scaleDelay(Math.min(8, baseDelay) + classicClamped, speed);
    }
    const vividRaw: number = Math.round(d * 0.38);
    const vividClamped: number = vividRaw > 420 ? 420 : vividRaw;
    return Motion.scaleDelay(baseDelay + vividClamped, speed);
  }

  /** 条目入场透明度动画（快速显形以完整呈现缩放/上浮过程，微亮落位保留舒缓淡入） */
  static itemEnterOpacityAnim(
    distanceVp: number,
    mode: string,
    style: string,
    baseDelay: number = 12,
    speed?: string
  ): AnimateParam | undefined {
    const s: string = Motion.normalizeItemEnterAnim(style);
    if (s === ENTER_ANIM_OFF || distanceVp < 0) {
      return undefined;
    }
    const flagship: boolean = Motion.isFlagship(mode);
    const baseDur: number = s === ENTER_ANIM_GLOW
      ? (flagship ? 280 : 220)
      : (s === ENTER_ANIM_FLOAT ? (flagship ? 145 : 125) : (flagship ? 150 : 130));
    const opts: AnimateParam = {
      duration: Motion.scaleDuration(baseDur, speed, 55),
      delay: Motion.itemEnterDelay(distanceVp, mode, baseDelay, speed),
      curve: Motion.std,
      expectedFrameRateRange: Motion.SMOOTH_FPS
    };
    return opts;
  }

  /** 条目入场位移与缩放动画（按风格显著区分：中心弹性缩放 / 柔光轻缓落位 / 大幅纵向上浮） */
  static itemEnterTransformAnim(
    distanceVp: number,
    mode: string,
    style: string,
    baseDelay: number = 12,
    speed?: string
  ): AnimateParam | undefined {
    const s: string = Motion.normalizeItemEnterAnim(style);
    if (s === ENTER_ANIM_OFF || distanceVp < 0) {
      return undefined;
    }
    const flagship: boolean = Motion.isFlagship(mode);
    const resolvedSpeed: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    const delayMs: number = Motion.itemEnterDelay(distanceVp, mode, baseDelay, resolvedSpeed);
    if (s === ENTER_ANIM_GLOW) {
      const glowOpts: AnimateParam = {
        duration: Motion.scaleDuration(flagship ? 420 : 320, resolvedSpeed, 130),
        delay: delayMs,
        curve: Motion.itemEnterGlowCurve,
        expectedFrameRateRange: Motion.SMOOTH_FPS
      };
      return glowOpts;
    }
    if (s === ENTER_ANIM_FLOAT) {
      if (flagship) {
        const floatCurve: ICurve = resolvedSpeed === ANIM_SPEED_ELEGANT
          ? Motion.itemEnterFloatElegant
          : (resolvedSpeed === ANIM_SPEED_FAST ? Motion.itemEnterFloatFast : Motion.itemEnterFloatSpring);
        const floatSpring: AnimateParam = {
          delay: delayMs,
          curve: floatCurve,
          expectedFrameRateRange: Motion.SMOOTH_FPS
        };
        return floatSpring;
      }
      const floatClassic: AnimateParam = {
        duration: Motion.scaleDuration(360, resolvedSpeed, 130),
        delay: delayMs,
        curve: Motion.smoothDecelFor(resolvedSpeed),
        expectedFrameRateRange: Motion.SMOOTH_FPS
      };
      return floatClassic;
    }
    const scaleCurve: ICurve = resolvedSpeed === ANIM_SPEED_FAST
      ? Motion.itemEnterScaleFast
      : (resolvedSpeed === ANIM_SPEED_ELEGANT
        ? Motion.itemEnterScaleElegant
        : (flagship ? Motion.itemEnterScaleSpring : Motion.itemEnterScaleClassic));
    const scaleOpts: AnimateParam = {
      delay: delayMs,
      curve: scaleCurve,
      expectedFrameRateRange: Motion.SMOOTH_FPS
    };
    return scaleOpts;
  }

  /** 微亮落位专属斜向扫光位移动画（在卡片显形后错拍扫过，彻底避免与卡片淡入互相抵消） */
  static itemEnterGlowSweepAnim(
    distanceVp: number,
    mode: string,
    baseDelay: number = 12,
    speed?: string
  ): AnimateParam | undefined {
    if (distanceVp < 0) {
      return undefined;
    }
    const flagship: boolean = Motion.isFlagship(mode);
    const opts: AnimateParam = {
      duration: Motion.scaleDuration(flagship ? 560 : 420, speed, 180),
      delay: Motion.itemEnterDelay(distanceVp, mode, baseDelay, speed) + Motion.scaleDelay(70, speed),
      curve: Motion.itemEnterGlowCurve,
      expectedFrameRateRange: Motion.SMOOTH_FPS
    };
    return opts;
  }

  /** 微亮落位专属高光消退动画（保留充分峰值可见时长后平滑散去） */
  static itemEnterGlowFadeAnim(
    distanceVp: number,
    mode: string,
    baseDelay: number = 12,
    speed?: string
  ): AnimateParam | undefined {
    if (distanceVp < 0) {
      return undefined;
    }
    const flagship: boolean = Motion.isFlagship(mode);
    const opts: AnimateParam = {
      duration: Motion.scaleDuration(flagship ? 360 : 280, speed, 120),
      delay: Motion.itemEnterDelay(distanceVp, mode, baseDelay, speed) + Motion.scaleDelay(240, speed),
      curve: Motion.std
    };
    return opts;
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

  static baseElastic(delayMs: number = 0, speed?: string): AnimateParam {
    const c: ICurve = Motion.elasticCurveFor(speed);
    const scaledDelay: number = Motion.scaleDelay(delayMs, speed);
    if (scaledDelay > 0) {
      const delayed: AnimateParam = { delay: scaledDelay, curve: c, expectedFrameRateRange: Motion.SMOOTH_FPS };
      return delayed;
    }
    const opts: AnimateParam = { curve: c, expectedFrameRateRange: Motion.SMOOTH_FPS };
    return opts;
  }

  static flagshipSpring(delayMs: number = 0, speed?: string): AnimateParam {
    const c: ICurve = Motion.physicsCurveFor(speed);
    const scaledDelay: number = Motion.scaleDelay(delayMs, speed);
    if (scaledDelay > 0) {
      const delayed: AnimateParam = { delay: scaledDelay, curve: c, expectedFrameRateRange: Motion.SMOOTH_FPS };
      return delayed;
    }
    const opts: AnimateParam = { curve: c, expectedFrameRateRange: Motion.SMOOTH_FPS };
    return opts;
  }

  static flagshipSnappy(delayMs: number = 0, speed?: string): AnimateParam {
    const c: ICurve = Motion.snappyCurveFor(speed);
    const scaledDelay: number = Motion.scaleDelay(delayMs, speed);
    if (scaledDelay > 0) {
      const delayed: AnimateParam = { delay: scaledDelay, curve: c, expectedFrameRateRange: Motion.SMOOTH_FPS };
      return delayed;
    }
    const opts: AnimateParam = { curve: c, expectedFrameRateRange: Motion.SMOOTH_FPS };
    return opts;
  }

  static flagshipFollow(speed?: string): AnimateParam {
    const opts: AnimateParam = { curve: Motion.followCurveFor(speed), expectedFrameRateRange: Motion.HIGH_PRIORITY_FPS };
    return opts;
  }

  static flagshipSheet(speed?: string): AnimateParam {
    const opts: AnimateParam = { curve: Motion.sheetCurveFor(speed), expectedFrameRateRange: Motion.HIGH_PRIORITY_FPS };
    return opts;
  }

  static flagshipParallax(speed?: string): AnimateParam {
    const opts: AnimateParam = { curve: Motion.parallaxCurveFor(speed), expectedFrameRateRange: Motion.HIGH_PRIORITY_FPS };
    return opts;
  }

  static fadeOpts(durationMs: number = Motion.fade, speed?: string): AnimateParam {
    const opts: AnimateParam = {
      duration: Motion.scaleDuration(durationMs, speed, 45),
      curve: Motion.std,
      expectedFrameRateRange: Motion.SMOOTH_FPS
    };
    return opts;
  }

  /** 阅读型容器展开/收起专用无回弹平滑非线性贝塞尔 */
  static readingOpts(speed?: string): AnimateParam {
    const opts: AnimateParam = {
      duration: Motion.scaleDuration(Motion.move, speed, 75),
      curve: Motion.smoothDecelFor(speed),
      expectedFrameRateRange: Motion.SMOOTH_FPS
    };
    return opts;
  }

  /** 按恒定空间波速（0.32 ms/vp，封顶 340ms）换算瀑布绽放延时 */
  static bloomDelayByDistance(
    distanceVp: number,
    baseDelay: number = Motion.BASE_DELAY_PRIMARY,
    speed?: string
  ): number {
    const d: number = distanceVp > 0 ? distanceVp : 0;
    const raw: number = Math.round(d * Motion.BLOOM_MS_PER_VP);
    const clamped: number = raw > Motion.BLOOM_MAX_STAGGER_MS ? Motion.BLOOM_MAX_STAGGER_MS : raw;
    return Motion.scaleDelay(baseDelay + clamped, speed);
  }

  static bloomOpacityAnimByDist(
    distanceVp: number,
    mode: string,
    baseDelay: number = Motion.BASE_DELAY_PRIMARY,
    speed?: string
  ): AnimateParam | undefined {
    if (!Motion.isFlagship(mode) || distanceVp < 0) {
      return undefined;
    }
    const opts: AnimateParam = {
      duration: Motion.scaleDuration(175, speed, 60),
      delay: Motion.bloomDelayByDistance(distanceVp, baseDelay, speed),
      curve: Motion.std
    };
    return opts;
  }

  static bloomTransformAnimByDist(
    distanceVp: number,
    mode: string,
    baseDelay: number = Motion.BASE_DELAY_PRIMARY,
    speed?: string
  ): AnimateParam | undefined {
    if (!Motion.isFlagship(mode) || distanceVp < 0) {
      return undefined;
    }
    const opts: AnimateParam = {
      delay: Motion.bloomDelayByDistance(distanceVp, baseDelay, speed),
      curve: Motion.elasticCurveFor(speed),
      expectedFrameRateRange: Motion.SMOOTH_FPS
    };
    return opts;
  }

  /** 图标二段式第一拍：快速饱满显形（cardDelay + 64ms） */
  static iconOpacityAnim(cardDelay: number, mode: string, speed?: string): AnimateParam | undefined {
    if (!Motion.isFlagship(mode)) {
      return undefined;
    }
    const opts: AnimateParam = {
      duration: Motion.scaleDuration(95, speed, 40),
      delay: cardDelay + Motion.scaleDelay(Motion.ICON_BEAT1_OFFSET_MS, speed),
      curve: Motion.std
    };
    return opts;
  }

  static iconScaleAnim(cardDelay: number, mode: string, speed?: string): AnimateParam | undefined {
    if (!Motion.isFlagship(mode)) {
      return undefined;
    }
    const opts: AnimateParam = {
      delay: cardDelay + Motion.scaleDelay(Motion.ICON_BEAT1_OFFSET_MS, speed),
      curve: Motion.iconScaleCurveFor(speed)
    };
    return opts;
  }

  /** 图标二段式第二拍：沿 Z 轴 180° 欠阻尼旋正回弹（cardDelay + 88ms） */
  static iconRotateAnim(cardDelay: number, mode: string, speed?: string): AnimateParam | undefined {
    if (!Motion.isFlagship(mode)) {
      return undefined;
    }
    const opts: AnimateParam = {
      delay: cardDelay + Motion.scaleDelay(Motion.ICON_BEAT2_OFFSET_MS, speed),
      curve: Motion.iconRotateCurveFor(speed)
    };
    return opts;
  }

  /** 点击触发的瞬时 180° 欠阻尼旋正动画（供主页切列按钮等高频触发器使用） */
  static iconTapSpinAnim(mode: string, speed?: string): AnimateParam {
    const opts: AnimateParam = {
      curve: Motion.isFlagship(mode) ? Motion.iconRotateCurveFor(speed) : Motion.snappyCurveFor(speed)
    };
    return opts;
  }

  /** 顶栏右 -> 左错峰横扫动画 */
  static headerSweepAnim(delayMs: number, mode: string, speed?: string): AnimateParam | undefined {
    if (!Motion.isFlagship(mode)) {
      return undefined;
    }
    const opts: AnimateParam = {
      delay: Motion.scaleDelay(delayMs, speed),
      curve: Motion.elasticCurveFor(speed),
      expectedFrameRateRange: Motion.SMOOTH_FPS
    };
    return opts;
  }

  static headerOpacityAnim(delayMs: number, mode: string, speed?: string): AnimateParam | undefined {
    if (!Motion.isFlagship(mode)) {
      return undefined;
    }
    const opts: AnimateParam = {
      duration: Motion.scaleDuration(160, speed, 55),
      delay: Motion.scaleDelay(delayMs, speed),
      curve: Motion.std
    };
    return opts;
  }

  /** 方向感知堆栈 / 抽屉清单 one-by-one 依次跟随弹簧 */
  static oneByOneAnim(
    idx: number,
    mode: string,
    stepMs: number = 34,
    baseDelay: number = 12,
    speed?: string
  ): AnimateParam {
    if (!Motion.isFlagship(mode)) {
      return Motion.flagshipSpring(0, speed);
    }
    const clampedIdx: number = idx < 0 ? 0 : (idx > 10 ? 10 : idx);
    const opts: AnimateParam = {
      delay: Motion.scaleDelay(baseDelay + clampedIdx * stepMs, speed),
      curve: Motion.elasticCurveFor(speed),
      expectedFrameRateRange: Motion.SMOOTH_FPS
    };
    return opts;
  }

  /** 主页一镜到底切列布局卡位错峰弹簧 */
  static layoutMorphAnim(visibleRank: number, mode: string, speed?: string): AnimateParam {
    if (!Motion.isFlagship(mode)) {
      const classicOpts: AnimateParam = { curve: Motion.physicsCurveFor(speed), expectedFrameRateRange: Motion.SMOOTH_FPS };
      return classicOpts;
    }
    const rank: number = visibleRank < 0 ? 0 : (visibleRank > 10 ? 10 : visibleRank);
    const opts: AnimateParam = {
      delay: Motion.scaleDelay(rank * 22, speed),
      curve: Motion.layoutMorphCurveFor(speed),
      expectedFrameRateRange: Motion.HIGH_PRIORITY_FPS
    };
    return opts;
  }

  /** 动态页左右切 UP 主 / 频道同构页左右横推视差转场 */
  static horizontalSlide(forward: boolean, mode: string, speed?: string): TransitionEffect {
    const smooth: ICurve = Motion.smoothDecelFor(speed);
    if (!Motion.isFlagship(mode)) {
      return TransitionEffect.OPACITY.animation({
        duration: Motion.scaleDuration(150, speed, 55),
        curve: smooth,
        expectedFrameRateRange: Motion.HIGH_PRIORITY_FPS
      });
    }
    const anim: AnimateParam = Motion.flagshipParallax(speed);
    const enterX: string = forward ? '26%' : '-26%';
    const exitX: string = forward ? '-18%' : '18%';
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({
        duration: Motion.scaleDuration(170, speed, 60),
        curve: smooth,
        expectedFrameRateRange: Motion.HIGH_PRIORITY_FPS
      })
        .combine(TransitionEffect.translate({ x: enterX }).animation(anim)),
      TransitionEffect.OPACITY.animation({
        duration: Motion.scaleDuration(130, speed, 50),
        curve: Motion.std,
        expectedFrameRateRange: Motion.HIGH_PRIORITY_FPS
      })
        .combine(TransitionEffect.translate({ x: exitX }).animation(anim))
    );
  }

  /** 非对称浮层面板转场（入场弹性轻放、退场利落消失） */
  static panelTransition(mode: string, speed?: string): TransitionEffect {
    const enterAnim: AnimateParam = Motion.isFlagship(mode)
      ? Motion.flagshipSpring(0, speed)
      : Motion.flagshipSnappy(0, speed);
    const exitDur: number = Motion.scaleDuration(120, speed, 45);
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({
        duration: Motion.scaleDuration(150, speed, 55),
        curve: Motion.smoothDecelFor(speed)
      })
        .combine(TransitionEffect.scale({ x: 0.94, y: 0.94 }).animation(enterAnim))
        .combine(TransitionEffect.translate({ y: 10 }).animation(enterAnim)),
      TransitionEffect.OPACITY.animation({ duration: exitDur, curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }).animation({ duration: exitDur, curve: Motion.std }))
    );
  }

  /** 非对称悬浮圆钮转场（如「评」快捷悬浮钮、沉底按钮） */
  static fabTransition(mode: string, speed?: string): TransitionEffect {
    const enterAnim: AnimateParam = Motion.flagshipSnappy(0, speed);
    const startScale: number = Motion.isFlagship(mode) ? 0.78 : 0.90;
    const exitDur: number = Motion.scaleDuration(120, speed, 45);
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: Motion.scaleDuration(140, speed, 50), curve: Motion.std })
        .combine(TransitionEffect.scale({ x: startScale, y: startScale }).animation(enterAnim))
        .combine(TransitionEffect.translate({ y: 14 }).animation(enterAnim)),
      TransitionEffect.OPACITY.animation({ duration: exitDur, curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.88, y: 0.88 }).animation({ duration: exitDur, curve: Motion.std }))
    );
  }

  /** 新消息 / 评论 / 提示气泡非对称转场 */
  static bubbleTransition(mode: string, speed?: string): TransitionEffect {
    const anim: AnimateParam = Motion.isFlagship(mode)
      ? Motion.baseElastic(0, speed)
      : Motion.flagshipSnappy(0, speed);
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: Motion.scaleDuration(150, speed, 55), curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.92, y: 0.92 }).animation(anim))
        .combine(TransitionEffect.translate({ y: 12 }).animation(anim)),
      TransitionEffect.OPACITY.animation({ duration: Motion.scaleDuration(120, speed, 45), curve: Motion.std })
    );
  }

  /** 锚点液态玻璃弹窗菜单转场（按档位、速度与锚向缓存复用，避免高频卡片构建反复分配转场对象） */
  static popupMenuTransition(mode: string, anchorRight: boolean = true, speed?: string): TransitionEffect {
    const flagship: boolean = Motion.isFlagship(mode);
    const resolvedSpeed: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    const cacheKey: string = (flagship ? '1' : '0') + '_' + (anchorRight ? '1' : '0') + '_' + resolvedSpeed;
    const cached: TransitionEffect | undefined = Motion.cachedPopupTrans.get(cacheKey);
    if (cached !== undefined) {
      return cached;
    }
    const cx: string = anchorRight ? '94%' : '6%';
    const snapCurve: ICurve = Motion.snappyCurveFor(resolvedSpeed);
    const exitDur: number = Motion.scaleDuration(100, resolvedSpeed, 45);
    const fx: TransitionEffect = !flagship
      ? TransitionEffect.asymmetric(
        TransitionEffect.OPACITY.animation({ duration: Motion.scaleDuration(120, resolvedSpeed, 45), curve: Motion.std })
          .combine(TransitionEffect.scale({ x: 0.94, y: 0.94, centerX: cx, centerY: '0%' })
            .animation({ curve: snapCurve, expectedFrameRateRange: Motion.SMOOTH_FPS })),
        TransitionEffect.OPACITY.animation({ duration: exitDur, curve: Motion.std })
      )
      : TransitionEffect.asymmetric(
        TransitionEffect.OPACITY.animation({ duration: Motion.scaleDuration(130, resolvedSpeed, 50), curve: Motion.std })
          .combine(TransitionEffect.scale({ x: 0.84, y: 0.84, centerX: cx, centerY: '0%' })
            .animation({ curve: snapCurve, expectedFrameRateRange: Motion.SMOOTH_FPS }))
          .combine(TransitionEffect.translate({ y: -5 }).animation({ curve: snapCurve, expectedFrameRateRange: Motion.SMOOTH_FPS })),
        TransitionEffect.OPACITY.animation({ duration: exitDur, curve: Motion.std })
          .combine(TransitionEffect.scale({ x: 0.90, y: 0.90, centerX: cx, centerY: '0%' })
            .animation({ duration: exitDur, curve: Motion.std }))
      );
    Motion.cachedPopupTrans.set(cacheKey, fx);
    return fx;
  }

  /** 悬浮胶囊（空降跳过按钮、回到顶部按钮等）进出场转场 */
  static pillFloatTransition(speed?: string): TransitionEffect {
    const snap: ICurve = Motion.snappyCurveFor(speed);
    const exitDur: number = Motion.scaleDuration(120, speed, 45);
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: Motion.scaleDuration(150, speed, 55), curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.84, y: 0.84 }).animation({ curve: snap }))
        .combine(TransitionEffect.translate({ y: 12 }).animation({ curve: snap })),
      TransitionEffect.OPACITY.animation({ duration: exitDur, curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.9, y: 0.9 }).animation({ duration: exitDur, curve: Motion.std }))
    );
  }

  /** 仅保留入场轻弹、退场走 IDENTITY 即刻卸载的悬浮卡转场（供应用内小窗展开还原零叠帧使用） */
  static pillFloatEnterOnlyTransition(speed?: string): TransitionEffect {
    const snap: ICurve = Motion.snappyCurveFor(speed);
    return TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: Motion.scaleDuration(150, speed, 55), curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.84, y: 0.84 }).animation({ curve: snap }))
        .combine(TransitionEffect.translate({ y: 12 }).animation({ curve: snap })),
      TransitionEffect.IDENTITY
    );
  }

  /** 播放页暂停中央圆钮轻量非对称进出场转场（按动画速度缓存复用，入场利落轻弹、退场零滞留快速淡出） */
  static playOrbTransition(speed?: string): TransitionEffect {
    const resolvedSpeed: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    const cached: TransitionEffect | undefined = Motion.cachedPlayOrbTrans.get(resolvedSpeed);
    if (cached !== undefined) {
      return cached;
    }
    const enterFadeDur: number = Motion.scaleDuration(110, resolvedSpeed, 45);
    const exitDur: number = Motion.scaleDuration(90, resolvedSpeed, 40);
    const fx: TransitionEffect = TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: enterFadeDur, curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.86, y: 0.86 }).animation(Motion.flagshipSnappy(0, resolvedSpeed))),
      TransitionEffect.OPACITY.animation({ duration: exitDur, curve: Motion.std })
        .combine(TransitionEffect.scale({ x: 0.90, y: 0.90 }).animation({ duration: exitDur, curve: Motion.std }))
    );
    Motion.cachedPlayOrbTrans.set(resolvedSpeed, fx);
    return fx;
  }

  /** 原生 ImmersiveMaterial Tabs 作用域内中央圆钮纯透明度轻量淡入淡出（避免对实时玻璃宿主施加缩放矩阵抖动） */
  static playOrbOpacityTransition(speed?: string): TransitionEffect {
    const resolvedSpeed: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    const cached: TransitionEffect | undefined = Motion.cachedPlayOrbOpacityTrans.get(resolvedSpeed);
    if (cached !== undefined) {
      return cached;
    }
    const enterDur: number = Motion.scaleDuration(110, resolvedSpeed, 45);
    const exitDur: number = Motion.scaleDuration(90, resolvedSpeed, 40);
    const fx: TransitionEffect = TransitionEffect.asymmetric(
      TransitionEffect.OPACITY.animation({ duration: enterDur, curve: Motion.std }),
      TransitionEffect.OPACITY.animation({ duration: exitDur, curve: Motion.std })
    );
    Motion.cachedPlayOrbOpacityTrans.set(resolvedSpeed, fx);
    return fx;
  }

  /** 半模态抽屉打开协同动效（视频舞台让位/抽屉展开承接），与全站动效档位及三档动画速度严格联动 */
  static sheetOpenAnim(mode?: string, speed?: string, onFinish?: () => void): AnimateParam {
    const flagship: boolean = Motion.isFlagship(mode);
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (flagship) {
      return {
        curve: Motion.sheetCurveFor(s),
        expectedFrameRateRange: Motion.HIGH_PRIORITY_FPS,
        onFinish: onFinish
      };
    }
    return {
      duration: Motion.scaleDuration(220, s, 80),
      curve: Motion.smoothDecelFor(s),
      expectedFrameRateRange: Motion.HIGH_PRIORITY_FPS,
      onFinish: onFinish
    };
  }

  /** 半模态抽屉收起协同动效（视频舞台归位/悬浮控件淡入恢复），与全站三档动画速度联动 */
  static sheetCloseAnim(mode?: string, speed?: string, onFinish?: () => void): AnimateParam {
    const flagship: boolean = Motion.isFlagship(mode);
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    return {
      duration: Motion.scaleDuration(flagship ? 250 : 200, s, 75),
      curve: Motion.smoothDecelFor(s),
      expectedFrameRateRange: Motion.HIGH_PRIORITY_FPS,
      onFinish: onFinish
    };
  }

  /** 贴边全屏侧栏（如横屏全屏评论抽屉）滑入展开动效（与 Story 评论同响应节拍 + 临界阻尼零露边 + 三档速度联动） */
  static sideDrawerOpenAnim(mode?: string, speed?: string, onFinish?: () => void): AnimateParam {
    const flagship: boolean = Motion.isFlagship(mode);
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (flagship) {
      return {
        curve: Motion.sideDrawerCurveFor(s),
        expectedFrameRateRange: Motion.HIGH_PRIORITY_FPS,
        onFinish: onFinish
      };
    }
    return {
      duration: Motion.scaleDuration(220, s, 80),
      curve: Motion.smoothDecelFor(s),
      expectedFrameRateRange: Motion.HIGH_PRIORITY_FPS,
      onFinish: onFinish
    };
  }

  /** 抽屉内二级面板（如评论区楼中楼）推入展开动效（120Hz 物理弹簧 / 经典非线性减速） */
  static subPanelOpenAnim(mode?: string, speed?: string, onFinish?: () => void): AnimateParam {
    const flagship: boolean = Motion.isFlagship(mode);
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    if (flagship) {
      return {
        curve: Motion.sheetCurveFor(s),
        expectedFrameRateRange: Motion.HIGH_PRIORITY_FPS,
        onFinish: onFinish
      };
    }
    return {
      duration: Motion.scaleDuration(220, s, 80),
      curve: Motion.smoothDecelFor(s),
      expectedFrameRateRange: Motion.HIGH_PRIORITY_FPS,
      onFinish: onFinish
    };
  }

  /** 抽屉内二级面板（如评论区楼中楼）右滑退出动效，支持完成回调卸载图层 */
  static subPanelCloseAnim(mode?: string, speed?: string, onFinish?: () => void): AnimateParam {
    const flagship: boolean = Motion.isFlagship(mode);
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    return {
      duration: Motion.scaleDuration(flagship ? 240 : 190, s, 70),
      curve: Motion.smoothDecelFor(s),
      expectedFrameRateRange: Motion.HIGH_PRIORITY_FPS,
      onFinish: onFinish
    };
  }

  /** 二级面板退场兜底清理延时（防止极端跳帧或被系统打断时 onFinish 漏回调导致图层残留） */
  static subPanelCloseFallbackMs(mode?: string, speed?: string): number {
    const flagship: boolean = Motion.isFlagship(mode);
    const s: string = speed !== undefined ? Motion.normalizeAnimSpeed(speed) : Motion.currentAnimSpeed();
    return Motion.scaleDuration(flagship ? 240 : 190, s, 70) + 120;
  }

  /** 鸿蒙原生正整数数字翻滚转场（仅允许绑定在纯正整数 > 0 的独立 Text 节点上） */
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

  /** 仅当值为 1..9999 的纯正整数时启用数字翻滚，严禁混入 0 / 单位 / 万字后缀 */
  static numTransitionIfPos(value: number): Optional<ContentTransition> {
    if (value > 0 && value < 10000 && Math.floor(value) === value) {
      return Motion.numTransition();
    }
    return undefined;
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
