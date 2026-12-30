/**
 * 全站页面切换物理回弹动效与转场负载调度纯逻辑策略模块（零 SDK 依赖，支持 Node 单测直跑）：
 * - 统一标定所有 Navigation 推入/弹出、主壳底栏页签切换、Swiper 横向切页与一镜到底的弹簧参数；
 * - 灵动档（vivid）采用欠阻尼物理弹簧提供柔韧回弹并适度延长响应/切换窗口，为目标页并发网络加载留出缓冲；
 * - 经典档（classic / reduceMotion）自动降回过阻尼顺滑减速，严格遵守新旧体验并存与低动效偏好；
 * - 对深色舞台页（player / story / live）启用防边缘露白阻尼约束，杜绝浅色主壳与深色页交界处闪现亮边。
 */

export const PAGE_SPEED_FAST: string = 'fast';
export const PAGE_SPEED_BALANCED: string = 'balanced';
export const PAGE_SPEED_ELEGANT: string = 'elegant';

export const PAGE_MOTION_VIVID: string = 'vivid';
export const PAGE_MOTION_CLASSIC: string = 'classic';

export interface PageSpringSpec {
  useSpring: boolean;
  response: number;
  dampingFraction: number;
  /** 标称切换时长（ms，供回退/超时/预览展示使用，严格满足 fast < balanced < elegant 且比值 >= 3.0） */
  nominalMs: number;
  /** 安全兜底超时（ms，避免极端丢帧时 proxy.finishTransition 漏触发） */
  fallbackMs: number;
}

export interface NavPageChoreographySpec {
  push: PageSpringSpec;
  pop: PageSpringSpec;
  /** 水平位移专用阻尼（深色页防右侧过冲露白，常规页随主弹簧弹性回弹） */
  enterSlideDamping: number;
  /** 进入页初始右移占比（相对窗口宽度，0..1） */
  enterStartXRatio: number;
  /** 进入页初始缩放（配合 centerX='0%' 数学保底零露边） */
  enterStartScale: number;
  /** 退居下层页左移视差占比（相对窗口宽度，负值） */
  underlayShiftXRatio: number;
  /** 退居下层页缩放 */
  underlayScale: number;
  /** 退居下层页透明度 */
  underlayOpacity: number;
  /** 渐显/渐隐透明通道时长（ms） */
  fadeMs: number;
  /** Navigation 系统超时上限（ms） */
  navTimeoutMs: number;
}

export interface ShellTabChoreographySpec {
  spring: PageSpringSpec;
  shiftVp: number;
  startScale: number;
  fadeInMs: number;
  priorityHoldMs: number;
}

export interface HeroSpringPairSpec {
  useSpring: boolean;
  openResponse: number;
  openDamping: number;
  closeResponse: number;
  closeDamping: number;
  openNominalMs: number;
  closeNominalMs: number;
  pipCloseNominalMs: number;
  searchCloseNominalMs: number;
  switchFlyNominalMs: number;
  switchPlainNominalMs: number;
  searchStiffness: number;
  searchDamping: number;
  imageStiffness: number;
  imageDamping: number;
}

/** 一镜到底推入视频舞台时的并行挂载 Surface 与视觉落位交接编排参数 */
export interface HeroPushHandoffSpec {
  /** 进场动画启动后延后挂载 XComponent Surface 的紧凑等待时间（ms），避开首帧建树竞争同时让 AVPlayer.prepare 与飞行并行 */
  surfaceMountDelayMs: number;
  /** 封面视觉已基本落位后的最早交接窗口（ms）：此时若首帧已解码就绪，即可平滑淡出封面层直显实播画面 */
  earlyRevealMinMs: number;
  /** 封面飞行层平滑淡出至实播画面或静态底图的柔和时长（ms） */
  flyRevealFadeMs: number;
  /** 视觉落位强制收敛上限（ms）：截断 curves.springMotion 超长亚像素尾段，避免落位后封面僵直停留 */
  visualSettleMs: number;
  /** 兜底防卡死超时（ms） */
  fallbackMs: number;
}

export function normalizePageSpeed(raw?: string): string {
  if (raw === PAGE_SPEED_FAST || raw === PAGE_SPEED_ELEGANT) {
    return raw;
  }
  return PAGE_SPEED_BALANCED;
}

export function isPageMotionVivid(mode?: string): boolean {
  return mode !== PAGE_MOTION_CLASSIC;
}

/** 判定是否为深色背景舞台路由（浅色主题下需收紧水平过冲防右侧露白边，且含实时视频 Surface 不启用整页离屏合批） */
export function isDarkSurfaceNavRoute(routeName: string): boolean {
  return routeName === 'player' || routeName === 'story' || routeName === 'live';
}

/** 判定是否为带瀑布绽放入场的设置类路由（推入期子卡片自身带缩放旋正动画，避免推入侧反复失效离屏缓存） */
export function isBloomEnterNavRoute(routeName: string): boolean {
  return routeName === 'settings' || routeName.startsWith('settings_');
}

/** 判定是否为含多层磨砂玻璃与多列瀑布流的动态主壳/详情页路由（实测对整页根启用 renderGroup 会在 Rosen 触发重绘退化与 148ms POP 峰值） */
export function isBlurHeavyDynamicNavRoute(routeName: string): boolean {
  return routeName === '' || routeName === 'dynamic_detail' || routeName === 'article_detail';
}

/**
 * 判定导航转场是否必须采用「不缩放、不渐隐」的纯水平滑动：
 * - 深色视频舞台页（player / story / live）含实时视频 Surface，必须纯平移防黑帧与边缘露白；
 * - 图文/动态详情页（dynamic_detail / article_detail，不含主壳空路由）与设置类页（settings / settings_*）
 *   含多层磨砂顶栏与成组阴影卡片，整页围绕 centerY 缩放并叠加透明度渐隐不仅会让底层主壳页（如「我的」页及三组
 *   液态玻璃底栏）逐帧触发缩放重采样与离屏 saveLayer，还会让高密度设置页退场掉帧；改为不透明纯水平滑动即可消除。
 */
export function isSlideOnlyNavRoute(routeName: string): boolean {
  if (isDarkSurfaceNavRoute(routeName)) {
    return true;
  }
  if (routeName === '') {
    return false;
  }
  return isBlurHeavyDynamicNavRoute(routeName) || isBloomEnterNavRoute(routeName);
}

/**
 * 判定页面转场期间是否对目标页面宿主启用 GPU 离屏合批（renderGroup）：
 * - 实时视频舞台页（player / story / live）含活跃 XComponent Surface，始终禁用防黑帧与逐帧失效；
 * - 主壳 NavBar（空路由名）及图文/动态详情页（dynamic_detail / article_detail）含多层 ImmersiveMaterial/BackgroundBlur
 *   与多列动态瀑布流，实测在 Rosen 上整页合批反而导致 PUSH 均帧耗升至 72ms、POP 峰值飙至 148ms，必须禁用；
 * - 设置类页（settings / settings_*）含磨砂标题栏与高密度卡片组，实测无论推入（瀑布入场）还是退场（POP 首帧同步
 *   离屏 FBO 烘焙可达 105~455ms）启用 renderGroup 都会触发严重单帧尖峰，双方向统一禁用。
 */
export function shouldEnableTransitionRenderGroup(
  routeName: string,
  _isPushLike: boolean,
  _isFromSurface: boolean
): boolean {
  if (
    isDarkSurfaceNavRoute(routeName) ||
    isBlurHeavyDynamicNavRoute(routeName) ||
    isBloomEnterNavRoute(routeName)
  ) {
    return false;
  }
  return true;
}

/**
 * 计算灵动档弹簧 POP 退场的紧凑视觉落位收口时长（ms）：
 * - 截断人眼已不可感知的亚像素弹簧长尾（~1.22x 标称时长，至少 nominal+48ms 且不超过 fallbackMs），
 *   避免退回「我的」/首页后继续拖尾至 505ms 兜底才释放转场锁与销毁旧页。
 */
export function resolveNavPopSpringSettleMs(stepSpec: PageSpringSpec): number {
  const nominal: number = Number.isFinite(stepSpec.nominalMs) && stepSpec.nominalMs > 0
    ? Math.round(stepSpec.nominalMs)
    : 285;
  const fallback: number = Number.isFinite(stepSpec.fallbackMs) && stepSpec.fallbackMs > 0
    ? Math.round(stepSpec.fallbackMs)
    : 505;
  const desired: number = Math.max(nominal + 48, Math.round(nominal * 1.22));
  return Math.min(fallback, desired);
}

/**
 * 计算 `NavPathStack.setInterception.didShow` 阶段对 `nav_intercept` 动画优先级的短桥接时长（ms）：
 * - 鸿蒙 ArkUI 实测 `didShow` 会在 `customNavContentTransition` 启动前 ~8~12ms 触发；
 * - 若在动画转场中于 `didShow` 立刻释放优先级，底层页（如「我的」页）的可见性监听会抢在 POP 第 0 帧发起网络拉数与状态写入，
 *   改为保留 180ms 短桥接，由 `PageTransitionEngine` 接管 `nav_page` 后立刻交接释放（无自定义转场时自动超时清零）。
 */
export function resolveNavInterceptDidShowHoldMs(isAnimated: boolean): number {
  return isAnimated ? 180 : 0;
}

/**
 * 判定底层主页回到前台时是否应将非关键回前景刷新延后至转场落位后再执行：
 * - 同时覆盖底栏切页与任意二级页（如设置页/历史页）POP 退回场景，杜绝退场中段异步回包改写 `@State` 触发重排掉帧。
 */
export function shouldDeferForegroundResumeHydration(
  transitionPriorityActive: boolean,
  navTransitionInFlight: boolean
): boolean {
  return transitionPriorityActive || navTransitionInFlight;
}

/**
 * 计算页面转场期间阻断异步重绘（`Motion.beginTransitionPriority('nav_page', ...)`）的紧凑窗口：
 * - 覆盖前 95% 肉眼可见滑动与缩放主阶段，不因弹簧超长微幅尾段拖慢详情页首屏数据呈现。
 */
export function resolveNavTransitionPriorityHoldMs(stepSpec: PageSpringSpec): number {
  const nominal: number = Number.isFinite(stepSpec.nominalMs) && stepSpec.nominalMs > 0
    ? Math.round(stepSpec.nominalMs)
    : 310;
  const fallback: number = Number.isFinite(stepSpec.fallbackMs) && stepSpec.fallbackMs > 0
    ? Math.round(stepSpec.fallbackMs)
    : 550;
  const desired: number = Math.max(220, Math.round(nominal * 1.25));
  return Math.min(fallback, desired);
}

/** 判定本次 Navigation 操作是否允许走全局物理弹簧转场 */
export function canUseCustomNavPageTransition(
  isDialog: boolean,
  windowRotating: boolean,
  heroHandled: boolean,
  hasTargetHost: boolean
): boolean {
  if (isDialog || windowRotating || heroHandled || !hasTargetHost) {
    return false;
  }
  return true;
}

/**
 * 估算欠阻尼弹簧的理论过冲比例（0..1）：
 * - dampingFraction >= 1.0 时严格为 0；
 * - 0 < dampingFraction < 1.0 时为 exp(-pi * zeta / sqrt(1 - zeta^2))。
 */
export function estimateSpringOvershootRatio(dampingFraction: number): number {
  if (!Number.isFinite(dampingFraction) || dampingFraction >= 1.0) {
    return 0;
  }
  const z: number = Math.max(0.05, dampingFraction);
  const denom: number = Math.sqrt(Math.max(0.0001, 1 - z * z));
  return Math.exp((-Math.PI * z) / denom);
}

/** 解析 Navigation 全局二级页推入 / 弹出物理回弹编排参数 */
export function resolveNavPageChoreography(
  speed?: string,
  mode?: string,
  darkSurface: boolean = false
): NavPageChoreographySpec {
  const s: string = normalizePageSpeed(speed);
  const vivid: boolean = isPageMotionVivid(mode);

  const pushNom: number = s === PAGE_SPEED_FAST ? 170 : (s === PAGE_SPEED_ELEGANT ? 540 : 310);
  const popNom: number = s === PAGE_SPEED_FAST ? 155 : (s === PAGE_SPEED_ELEGANT ? 495 : 285);
  const pushResp: number = s === PAGE_SPEED_FAST ? 0.21 : (s === PAGE_SPEED_ELEGANT ? 0.62 : 0.36);
  const popResp: number = s === PAGE_SPEED_FAST ? 0.19 : (s === PAGE_SPEED_ELEGANT ? 0.58 : 0.33);
  const pushDamp: number = s === PAGE_SPEED_FAST ? 0.85 : (s === PAGE_SPEED_ELEGANT ? 0.80 : 0.82);
  const popDamp: number = s === PAGE_SPEED_FAST ? 0.86 : (s === PAGE_SPEED_ELEGANT ? 0.81 : 0.83);

  const enterSlideDamping: number = !vivid
    ? 1.0
    : (darkSurface ? 0.96 : pushDamp);

  const fadeMs: number = s === PAGE_SPEED_FAST ? 70 : (s === PAGE_SPEED_ELEGANT ? 210 : 130);
  const navTimeoutMs: number = s === PAGE_SPEED_FAST ? 580 : (s === PAGE_SPEED_ELEGANT ? 1680 : 960);

  return {
    push: {
      useSpring: vivid,
      response: pushResp,
      dampingFraction: pushDamp,
      nominalMs: pushNom,
      fallbackMs: pushNom + (s === PAGE_SPEED_ELEGANT ? 380 : 240)
    },
    pop: {
      useSpring: vivid,
      response: popResp,
      dampingFraction: popDamp,
      nominalMs: popNom,
      fallbackMs: popNom + (s === PAGE_SPEED_ELEGANT ? 340 : 220)
    },
    enterSlideDamping: enterSlideDamping,
    // 深色视频舞台页（player / story / live）在非 Hero 场景以不透明纯平移切入，必须从屏右外沿（1.0）滑入，
    // 彻底消除此前 x=0.28 首帧直接硬切覆盖 72% 屏幕的突兀闪屏。
    enterStartXRatio: darkSurface ? 1.0 : 0.34,
    enterStartScale: vivid ? 0.945 : 0.98,
    underlayShiftXRatio: -0.18,
    underlayScale: vivid ? 0.955 : 0.985,
    // 保持底层页 opacity=1.0，仅以位移动差 + 缩放表达景深，杜绝 Rosen/Skia 对含多列卡片与多层磨砂玻璃的
    // NavBarTransitionHost 每帧分配全屏离屏 saveLayer FBO（实测 opacity<1 时单帧渲染暴涨 25~40ms）。
    underlayOpacity: 1.0,
    fadeMs: fadeMs,
    navTimeoutMs: navTimeoutMs
  };
}

/** 解析全站横向/纵向 Swiper 切页物理回弹参数（兼顾弹性跟手与目标页加载缓冲时间） */
export function resolveSwiperSpringSpec(speed?: string, mode?: string): PageSpringSpec {
  const s: string = normalizePageSpeed(speed);
  const vivid: boolean = isPageMotionVivid(mode);
  const nom: number = s === PAGE_SPEED_FAST ? 170 : (s === PAGE_SPEED_ELEGANT ? 560 : 330);
  const resp: number = s === PAGE_SPEED_FAST ? 0.28 : (s === PAGE_SPEED_ELEGANT ? 0.76 : 0.46);
  const damp: number = s === PAGE_SPEED_FAST ? 0.84 : (s === PAGE_SPEED_ELEGANT ? 0.77 : 0.79);
  return {
    useSpring: vivid,
    response: resp,
    dampingFraction: damp,
    nominalMs: nom,
    fallbackMs: nom + (s === PAGE_SPEED_ELEGANT ? 420 : 280)
  };
}

/** 解析主壳底栏页签（首页 / 动态 / 听 / 我的）切换回弹编排参数 */
export function resolveShellTabChoreography(speed?: string, mode?: string): ShellTabChoreographySpec {
  const s: string = normalizePageSpeed(speed);
  const vivid: boolean = isPageMotionVivid(mode);
  const nom: number = s === PAGE_SPEED_FAST ? 185 : (s === PAGE_SPEED_ELEGANT ? 605 : 355);
  const resp: number = s === PAGE_SPEED_FAST ? 0.26 : (s === PAGE_SPEED_ELEGANT ? 0.74 : 0.44);
  const damp: number = s === PAGE_SPEED_FAST ? 0.84 : (s === PAGE_SPEED_ELEGANT ? 0.76 : 0.78);
  const fadeInMs: number = s === PAGE_SPEED_FAST ? 80 : (s === PAGE_SPEED_ELEGANT ? 245 : 145);
  return {
    spring: {
      useSpring: vivid,
      response: resp,
      dampingFraction: damp,
      nominalMs: nom,
      fallbackMs: nom + (s === PAGE_SPEED_ELEGANT ? 420 : 280)
    },
    shiftVp: vivid ? 32 : 16,
    startScale: vivid ? 0.968 : 0.99,
    fadeInMs: fadeInMs,
    priorityHoldMs: nom + 160
  };
}

/** 解析一镜到底（播放页 / 搜索圆钮 / Story / 大图）物理回弹与加载缓冲参数 */
export function resolveHeroSpringSpec(speed?: string, mode?: string): HeroSpringPairSpec {
  const s: string = normalizePageSpeed(speed);
  const vivid: boolean = isPageMotionVivid(mode);

  const openNom: number = s === PAGE_SPEED_FAST ? 208 : (s === PAGE_SPEED_ELEGANT ? 680 : 400);
  const closeNom: number = s === PAGE_SPEED_FAST ? 182 : (s === PAGE_SPEED_ELEGANT ? 595 : 350);
  const pipCloseNom: number = s === PAGE_SPEED_FAST ? 166 : (s === PAGE_SPEED_ELEGANT ? 544 : 320);
  const searchCloseNom: number = s === PAGE_SPEED_FAST ? 177 : (s === PAGE_SPEED_ELEGANT ? 578 : 340);
  const switchFlyNom: number = s === PAGE_SPEED_FAST ? 172 : (s === PAGE_SPEED_ELEGANT ? 561 : 330);
  const switchPlainNom: number = s === PAGE_SPEED_FAST ? 148 : (s === PAGE_SPEED_ELEGANT ? 485 : 285);

  const openResp: number = s === PAGE_SPEED_FAST ? 0.27 : (s === PAGE_SPEED_ELEGANT ? 0.76 : 0.46);
  const openDamp: number = s === PAGE_SPEED_FAST ? 0.85 : (s === PAGE_SPEED_ELEGANT ? 0.78 : 0.80);
  const closeResp: number = s === PAGE_SPEED_FAST ? 0.24 : (s === PAGE_SPEED_ELEGANT ? 0.68 : 0.40);
  const closeDamp: number = s === PAGE_SPEED_FAST ? 0.87 : (s === PAGE_SPEED_ELEGANT ? 0.82 : 0.84);

  // 搜索圆钮与大图展开：灵动档采用欠阻尼（zeta ~ 0.78..0.84）提供清晰回弹，经典档采用临界阻尼（zeta = 1.0）
  let searchStiff: number = 340;
  let searchDamp: number = 29.5; // zeta = 29.5 / (2*sqrt(340)) = 0.800
  let imageStiff: number = 310;
  let imageDamp: number = 28.2;  // zeta = 28.2 / (2*sqrt(310)) = 0.801
  if (s === PAGE_SPEED_ELEGANT) {
    searchStiff = 128;
    searchDamp = vivid ? 17.6 : 22.6; // vivid zeta = 0.778
    imageStiff = 116;
    imageDamp = vivid ? 16.8 : 21.5;  // vivid zeta = 0.780
  } else if (s === PAGE_SPEED_FAST) {
    searchStiff = 960;
    searchDamp = vivid ? 52.0 : 62.0; // vivid zeta = 0.839
    imageStiff = 860;
    imageDamp = vivid ? 49.2 : 58.6;  // vivid zeta = 0.839
  } else if (!vivid) {
    searchDamp = 36.9; // zeta = 1.0
    imageDamp = 35.2;  // zeta = 1.0
  }

  return {
    useSpring: vivid,
    openResponse: openResp,
    openDamping: openDamp,
    closeResponse: closeResp,
    closeDamping: closeDamp,
    openNominalMs: openNom,
    closeNominalMs: closeNom,
    pipCloseNominalMs: pipCloseNom,
    searchCloseNominalMs: searchCloseNom,
    switchFlyNominalMs: switchFlyNom,
    switchPlainNominalMs: switchPlainNom,
    searchStiffness: searchStiff,
    searchDamping: searchDamp,
    imageStiffness: imageStiff,
    imageDamping: imageDamp
  };
}

/**
 * 计算设置页瀑布入场（BloomWaveTracker）在当前页面转场在途时的平滑协同延时：
 * - 无活跃页面转场时严格保留原 postLayoutDelayMs；
 * - 页面正在推入滑动时自动错开首帧爆发，收束在 [postLayoutDelayMs, 180ms] 内以防长动画拖延过久。
 */
export function resolveBloomCoordinatedDelayMs(
  postLayoutDelayMs: number,
  remainingTransitionMs: number
): number {
  const base: number = Number.isFinite(postLayoutDelayMs) && postLayoutDelayMs > 0 ? Math.round(postLayoutDelayMs) : 40;
  if (!Number.isFinite(remainingTransitionMs) || remainingTransitionMs <= 0) {
    return base;
  }
  const leadWindow: number = Math.round(remainingTransitionMs * 0.42);
  const clamped: number = Math.min(180, Math.max(base, leadWindow));
  return clamped;
}

/** 限制异步数据提交等待转场收敛的最大等待上限，确保慢网零额外等待、快网零中段掉帧 */
export function resolveTransitionSettleWaitCapMs(requestedMaxMs: number, speed?: string): number {
  const req: number = Number.isFinite(requestedMaxMs) && requestedMaxMs > 0 ? Math.round(requestedMaxMs) : 520;
  const s: string = normalizePageSpeed(speed);
  const tierCap: number = s === PAGE_SPEED_FAST ? 320 : (s === PAGE_SPEED_ELEGANT ? 900 : 620);
  return Math.max(120, Math.min(req, tierCap));
}

/**
 * 解析点播 / Story 卡片一镜到底进场时的并行 Surface 挂载与视觉落位交接窗口：
 * - 避开帧 0 建树竞争后即刻挂载 XComponent（约 openNominalMs * 16%，32..120ms），使 AVPlayer.prepare 与封面飞行并行而非串行等待转场结束；
 * - 灵动档 curves.springMotion 在 72%~96% 标称时长内已视觉落定，通过 earlyRevealMinMs + visualSettleMs 截断约 300~400ms 的不可见亚像素尾段；
 * - 经典档沿用确定性 duration 收敛，同时完整复用提前并行挂载与落位柔和淡出能力。
 */
export function resolveHeroPushHandoffSpec(speed?: string, mode?: string): HeroPushHandoffSpec {
  const s: string = normalizePageSpeed(speed);
  const vivid: boolean = isPageMotionVivid(mode);
  const heroSpec: HeroSpringPairSpec = resolveHeroSpringSpec(s, mode);
  const nom: number = heroSpec.openNominalMs;
  const surfaceMountDelayMs: number = Math.max(32, Math.min(120, Math.round(nom * 0.16)));
  const earlyRevealMinMs: number = vivid
    ? Math.max(120, Math.round(nom * 0.72))
    : Math.max(120, Math.round(nom * 0.78));
  const flyRevealFadeMs: number = Math.max(55, Math.min(110, Math.round(nom * 0.21)));
  const visualSettleMs: number = vivid
    ? Math.max(earlyRevealMinMs + 24, Math.round(nom * 0.96))
    : nom;
  const fallbackMs: number = visualSettleMs + flyRevealFadeMs + 180;
  return {
    surfaceMountDelayMs: surfaceMountDelayMs,
    earlyRevealMinMs: earlyRevealMinMs,
    flyRevealFadeMs: flyRevealFadeMs,
    visualSettleMs: visualSettleMs,
    fallbackMs: fallbackMs
  };
}

/**
 * 判定一镜到底页面宿主容器当前是否允许启用 GPU 离屏合批（renderGroup）：
 * - 仅当 heroActive 为真且实时视频 Surface 处于隐藏态（首帧延迟挂载期或退场冻结帧期）时允许开启；
 * - 一旦 XComponent / ColorSurfaceView / VrSurfaceView 挂载，必须立即关闭防 Rosen 硬件 Surface 黑帧与逐帧失效。
 */
export function shouldEnableHeroContainerRenderGroup(
  heroActive: boolean,
  videoSurfaceHidden: boolean
): boolean {
  return heroActive && videoSurfaceHidden;
}

/**
 * 判定一镜到底进场并行预挂载 Surface 期间是否需要纯黑幕遮蔽舞台下方的活跃视频 Surface：
 * - 飞行层尚在空中飞向舞台且未进入落位淡出（revealing）前返回 true，允许后台解码首帧但绝不提前透出双影；
 * - 飞行层落位进入 revealing 淡出或转场结束后立即返回 false，让封面无缝淡出直显实播画面。
 */
export function shouldMaskVideoStageDuringHeroFlight(
  heroFlyActive: boolean,
  heroFlyRevealing: boolean,
  heroPopFrozen: boolean,
  audioOnlyMode: boolean
): boolean {
  return heroFlyActive && !heroFlyRevealing && !heroPopFrozen && !audioOnlyMode;
}

/**
 * 判定一镜到底进场期是否满足提前落位淡出条件（封面已飞抵舞台且首帧已就绪）：
 * - 仅在进场推送运行中、已过最早落位窗口、尚未开始淡出且首帧已就绪（或纯音频无封面需求）时触发；
 * - 已提交退场或页面已销毁时严禁触发。
 */
export function shouldTriggerHeroPushEarlyReveal(
  heroPushRunning: boolean,
  heroPushLanded: boolean,
  heroFlyRevealing: boolean,
  firstFrameReady: boolean,
  audioOnlyMode: boolean,
  popCommitted: boolean,
  pageDisposed: boolean
): boolean {
  if (!heroPushRunning || !heroPushLanded || heroFlyRevealing || popCommitted || pageDisposed) {
    return false;
  }
  return firstFrameReady || audioOnlyMode;
}
