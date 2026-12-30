/**
 * 电脑（PC）/ 2in1 / 自由多窗模式核心策略与纯状态机（零 HarmonyOS SDK / ArkUI 依赖，支持 Node 秒级回归单测）：
 * 1. 自由窗口形态判定、沉浸式窗口标题栏显隐决策与右上角窗口三键安全避让宽度计算；
 * 2. 自由窗口无手机状态栏/底部手势条时的安全区零冗余留白归一化（消除顶栏上方 40vp 空白带）；
 * 3. 视频/直播全屏进入与退出时的自由窗口态保存与还原状态机（FLOATING <-> ENTER_IMMERSIVE / MAXIMIZE <-> ENTER_IMMERSIVE）；
 * 4. 电脑模式独立 UI 缩放倍率解析（75%~160%，切回平板全屏自动还原平板比例互不干扰）；
 * 5. 电脑模式宽视口高列数首页流过扫上限、轻量化卡片阴影与弹幕局部脏区裁剪计算。
 */

export const PC_IMMERSIVE_TITLE_BAR_DEFAULT: boolean = true;
export const PC_UI_SCALE_FOLLOW_GLOBAL: number = 0;

/** 自由窗口沉浸式标题栏统一高度（vp，落于鸿蒙 [37, 112] 合法区间且与 6+40+6 悬浮胶囊垂直居中对齐） */
export const FREE_WINDOW_DECOR_HEIGHT_VP: number = 52;
export const FREE_WINDOW_DECOR_HEIGHT_MIN_VP: number = 37;
export const FREE_WINDOW_DECOR_HEIGHT_MAX_VP: number = 112;

/** 首次读取窗口三键矩形前或异常回退时的保守右侧避让宽度（vp） */
export const FREE_WINDOW_FALLBACK_TITLE_BTN_RESERVE_VP: number = 128;
export const FREE_WINDOW_MIN_TITLE_BTN_RESERVE_VP: number = 48;
export const FREE_WINDOW_MAX_TITLE_BTN_RESERVE_VP: number = 220;

export interface FreeWindowStatusCodes {
  fullScreen: number;
  maximize: number;
  floating: number;
  splitScreen: number;
}

export type FreeWindowPreFullscreenKind = 'none' | 'floating' | 'maximize' | 'split' | 'fullscreen';

export type FreeWindowFullscreenAction = 'none' | 'maximize_immersive' | 'recover' | 'exit_immersive';

export interface FreeWindowInsetsResult {
  topVp: number;
  botVp: number;
  sysBarVp: number;
}

export interface HomeFeedOverscanSpec {
  topVp: number;
  bottomVp: number;
}

export interface DanmakuDirtyBand {
  y: number;
  h: number;
  fullClear: boolean;
}

/**
 * 判定当前主窗口是否运行于自由窗口形态（PC/2in1 设备、MatePad 电脑模式或平板/手机自由多窗）：
 * - API 22+ `win.isInFreeWindowMode()` 可用时优先采信系统权威值，自动覆盖 MatePad 平板模式 <-> 电脑模式热切换；
 * - 低版本或能力缺失时回退至 `deviceType === '2in1'` 或 `windowStatus === MAXIMIZE`（仅自由窗口存在最大化态）。
 */
export function resolveFreeWindowMode(
  apiInFreeWindow: boolean | null | undefined,
  deviceType: string,
  windowStatus: number,
  maximizeStatusCode: number
): boolean {
  if (typeof apiInFreeWindow === 'boolean') {
    return apiInFreeWindow;
  }
  if (deviceType === '2in1') {
    return true;
  }
  return Number.isFinite(windowStatus) && windowStatus === maximizeStatusCode;
}

/** 归一化自由窗口沉浸式标题栏高度至鸿蒙 SDK 合法整数区间 [37, 112] vp */
export function clampFreeWindowDecorHeightVp(rawVp: number): number {
  if (!Number.isFinite(rawVp) || rawVp <= 0) {
    return FREE_WINDOW_DECOR_HEIGHT_VP;
  }
  return Math.max(FREE_WINDOW_DECOR_HEIGHT_MIN_VP, Math.min(FREE_WINDOW_DECOR_HEIGHT_MAX_VP, Math.floor(rawVp)));
}

/**
 * 决策自由窗口是否应隐藏系统标题栏（`setWindowDecorVisible(false)`）：
 * - 非自由窗口（手机/平板常规全屏态）一律返回 false；
 * - 自由窗口内进入视频全屏或 Story 纯净沉浸时，无论用户是否关闭常态沉浸标题栏均强制隐藏白条；
 * - 常态下由 `pcImmersiveTitleBar` 开关控制（默认开启，实现类 B 站电脑版沉浸式融合顶栏）。
 */
export function shouldHideFreeWindowDecor(
  inFreeWindow: boolean,
  pcImmersiveTitleBar: boolean,
  fullscreenActive: boolean,
  immersiveBarsActive: boolean
): boolean {
  if (!inFreeWindow) {
    return false;
  }
  if (fullscreenActive || immersiveBarsActive) {
    return true;
  }
  return pcImmersiveTitleBar;
}

/**
 * 计算应用顶部导航栏右侧需要为系统三键（最小化/最大化/关闭）预留的安全避让宽度（vp）：
 * - 非自由窗口、未隐藏标题栏或已进入沉浸全屏/纯净沉浸时严格返回 0（对手机/平板模式零影响）；
 * - 沉浸式标题栏激活时按 `rect.width + rect.right + 8` 计算，矩形暂不可用时给保守兜底值防首帧重叠。
 */
export function resolveTitleButtonRightReserveVp(
  inFreeWindow: boolean,
  decorHidden: boolean,
  fullscreenActive: boolean,
  immersiveBarsActive: boolean,
  rectRightVp: number,
  rectWidthVp: number
): number {
  if (!inFreeWindow || !decorHidden || fullscreenActive || immersiveBarsActive) {
    return 0;
  }
  const hasWidth: boolean = Number.isFinite(rectWidthVp) && rectWidthVp > 0;
  if (!hasWidth) {
    return FREE_WINDOW_FALLBACK_TITLE_BTN_RESERVE_VP;
  }
  const safeRight: number = Number.isFinite(rectRightVp) && rectRightVp > 0 ? rectRightVp : 0;
  const raw: number = Math.ceil(rectWidthVp + safeRight) + 8;
  return Math.max(FREE_WINDOW_MIN_TITLE_BTN_RESERVE_VP, Math.min(FREE_WINDOW_MAX_TITLE_BTN_RESERVE_VP, raw));
}

/**
 * 归一化顶部/底部系统避让区（vp）：
 * - 非自由窗口（手机/折叠屏/平板常规态）严格沿用历史策略：当避让区短暂读 0 时保底复用缓存高度，防切页闪跳；
 * - 自由窗口（电脑模式 / 2in1）无移动端顶部状态栏与底部手势条，当 `rawTopVp <= 0` 或 `rawBotVp <= 0` 时直接归 0，
 *   彻底消除自由窗口顶栏上方多出 40vp 空白带以及底栏虚高留白的问题。
 */
export function resolveFreeWindowInsetsVp(
  inFreeWindow: boolean,
  statusHiddenNow: boolean,
  rawTopVp: number,
  rawSysBarVp: number,
  rawBotVp: number,
  safePrevTopVp: number,
  safePrevSysBarVp: number,
  safePrevBotVp: number
): FreeWindowInsetsResult {
  const cleanRawTop: number = Number.isFinite(rawTopVp) && rawTopVp > 0 ? Math.ceil(rawTopVp) : 0;
  const cleanRawSysBar: number = Number.isFinite(rawSysBarVp) && rawSysBarVp > 0 ? Math.ceil(rawSysBarVp) : 0;
  const cleanRawBot: number = Number.isFinite(rawBotVp) && rawBotVp > 0 ? Math.ceil(rawBotVp) : 0;

  if (inFreeWindow) {
    const topVp: number = statusHiddenNow
      ? 0
      : (cleanRawTop > 0 ? Math.min(76, cleanRawTop) : 0);
    const sysBarVp: number = statusHiddenNow
      ? 0
      : (cleanRawSysBar > 0 ? Math.min(56, cleanRawSysBar) : 0);
    const botVp: number = cleanRawBot > 0 ? Math.min(60, cleanRawBot) : 0;
    return { topVp: topVp, botVp: botVp, sysBarVp: sysBarVp };
  }

  const topVp: number = (statusHiddenNow || cleanRawTop <= 0)
    ? safePrevTopVp
    : Math.min(76, Math.max(20, cleanRawTop));
  const sysBarVp: number = (statusHiddenNow || cleanRawSysBar <= 0)
    ? safePrevSysBarVp
    : Math.min(56, Math.max(24, cleanRawSysBar));
  const botVp: number = cleanRawBot <= 0
    ? safePrevBotVp
    : Math.min(60, Math.max(8, cleanRawBot));
  return { topVp: topVp, botVp: botVp, sysBarVp: sysBarVp };
}

/**
 * 自由窗口视频/直播沉浸全屏状态机：
 * - 进入全屏前记录原始自由窗口形态（悬浮窗 / 最大化 / 分屏 / 已全屏），并在自由窗口内下发 `maximize(ENTER_IMMERSIVE)`
 *   隐藏顶部系统标题栏白条与底部 PC 任务栏/Dock；
 * - 退出全屏时按进入前形态精准还原：悬浮窗调 `recover()` 回到原位置与原尺寸，最大化调 `maximize(EXIT_IMMERSIVE)` 回到最大化态；
 * - 若用户在全屏期间通过鼠标悬停系统热区或快捷键从外部退出了窗口全屏，自动清空挂起态避免重复还原。
 */
export class FreeWindowFullscreenTracker {
  private preStatus: FreeWindowPreFullscreenKind = 'none';

  getSavedPreStatus(): FreeWindowPreFullscreenKind {
    return this.preStatus;
  }

  hasPendingRestore(): boolean {
    return this.preStatus === 'floating' || this.preStatus === 'maximize' || this.preStatus === 'split';
  }

  planEnter(
    inFreeWindow: boolean,
    currentStatus: number,
    codes: FreeWindowStatusCodes
  ): FreeWindowFullscreenAction {
    if (!inFreeWindow) {
      this.preStatus = 'none';
      return 'none';
    }
    if (this.hasPendingRestore()) {
      return currentStatus === codes.fullScreen ? 'none' : 'maximize_immersive';
    }
    if (currentStatus === codes.fullScreen) {
      this.preStatus = 'fullscreen';
      return 'none';
    }
    if (currentStatus === codes.maximize) {
      this.preStatus = 'maximize';
      return 'maximize_immersive';
    }
    if (currentStatus === codes.splitScreen) {
      this.preStatus = 'split';
      return 'maximize_immersive';
    }
    this.preStatus = 'floating';
    return 'maximize_immersive';
  }

  planExit(
    inFreeWindow: boolean,
    currentStatus: number,
    codes: FreeWindowStatusCodes
  ): FreeWindowFullscreenAction {
    const saved: FreeWindowPreFullscreenKind = this.preStatus;
    this.preStatus = 'none';
    if (!inFreeWindow || saved === 'none' || saved === 'fullscreen') {
      return 'none';
    }
    if (currentStatus !== codes.fullScreen) {
      return 'none';
    }
    if (saved === 'floating') {
      return 'recover';
    }
    return 'exit_immersive';
  }

  /**
   * 响应系统 `windowStatusChange` 事件：若应用当前标记为自由窗口全屏中但系统已从 `FULL_SCREEN`
   * 退回到悬浮/最大化/分屏态，消费挂起还原记录并返回 true 以通知播放页同步退出全屏 UI。
   */
  onExternalStatusChange(
    nextStatus: number,
    appFullscreenActive: boolean,
    inFreeWindow: boolean,
    codes: FreeWindowStatusCodes
  ): boolean {
    if (!inFreeWindow || !appFullscreenActive) {
      return false;
    }
    const leftFullScreen: boolean = nextStatus === codes.floating ||
      nextStatus === codes.maximize ||
      nextStatus === codes.splitScreen;
    if (!leftFullScreen) {
      return false;
    }
    if (this.preStatus !== 'none') {
      this.preStatus = 'none';
      return true;
    }
    return false;
  }

  reset(): void {
    this.preStatus = 'none';
  }
}

/**
 * 解析当前窗口应生效的目标 UI 缩放倍率：
 * - 自由窗口 / 电脑模式下优先使用独立 `pcUiScale`（> 0 时生效），未设置时回退全局 `globalUiScale`；
 * - 手机 / 平板常规非自由窗口模式始终使用全局 `globalUiScale`，不受电脑模式独立放大倍率影响。
 */
export function resolveEffectiveTargetUiScale(
  globalUiScale: number,
  pcUiScale: number,
  inFreeWindow: boolean
): number {
  const safeGlobal: number = Number.isFinite(globalUiScale) && globalUiScale > 0.01 ? globalUiScale : 0;
  const safePc: number = Number.isFinite(pcUiScale) && pcUiScale > 0.01 ? pcUiScale : 0;
  if (inFreeWindow && safePc > 0) {
    return safePc;
  }
  return safeGlobal;
}

/**
 * 计算首页瀑布流/网格虚拟可视窗上下预渲染过扫高度（vp）：
 * - 手机与常规 1~3 列保持原有充裕缓冲（0.65x / 0.85x），零白屏回退；
 * - 电脑模式自由窗口或 >= 4 列高视口场景将过扫收敛至有界区间，防止 5 列 × 1250vp 高屏同时挂载 70 张重型卡片导致掉帧。
 */
export function resolveHomeFeedOverscanVp(
  viewportH: number,
  cols: number,
  inFreeWindow: boolean
): HomeFeedOverscanSpec {
  const safeH: number = Number.isFinite(viewportH) && viewportH > 160 ? viewportH : 780;
  const safeCols: number = Number.isFinite(cols) && cols > 0 ? Math.floor(cols) : 2;
  if (inFreeWindow || safeCols >= 4) {
    return {
      topVp: Math.min(480, Math.max(300, Math.round(safeH * 0.38))),
      bottomVp: Math.min(620, Math.max(420, Math.round(safeH * 0.50)))
    };
  }
  return {
    topVp: Math.max(420, Math.round(safeH * 0.65)),
    bottomVp: Math.max(560, Math.round(safeH * 0.85))
  };
}

/**
 * 判定首页卡片是否应跳过每卡实时高斯投影（改用清晰发丝边框层级）：
 * 自由窗口 / PC 模式下系统窗口容器自带窗口圆角裁切与桌面阴影合成，且 4~5 列同时在屏卡片数翻倍，
 * 跳过每卡重复高斯阴影渲染可显著减轻 Rosen 离屏合成负载。
 */
export function shouldUseLightweightFeedCardShadow(inFreeWindow: boolean): boolean {
  return inFreeWindow === true;
}

/**
 * 计算弹幕 Canvas 每帧局部脏区垂直条带（vp）：
 * 仅清空上一帧与当前帧存在活跃弹幕的垂直并集带（带 16vp 描边/胶囊外扩余量），
 * 在电脑模式大画布（如 1900x1200vp）且弹幕区域 <= 50% 时减少 60%+ 全屏清屏填充带宽。
 */
export function resolveDanmakuDirtyBand(
  canvasH: number,
  curMinY: number,
  curMaxY: number,
  prevMinY: number,
  prevMaxY: number
): DanmakuDirtyBand {
  const safeH: number = Number.isFinite(canvasH) && canvasH > 0 ? Math.ceil(canvasH) : 0;
  if (safeH <= 0) {
    return { y: 0, h: 0, fullClear: true };
  }
  const hasCur: boolean = Number.isFinite(curMinY) && Number.isFinite(curMaxY) && curMaxY > curMinY;
  const hasPrev: boolean = Number.isFinite(prevMinY) && Number.isFinite(prevMaxY) && prevMaxY > prevMinY;
  if (!hasCur && !hasPrev) {
    return { y: 0, h: safeH, fullClear: true };
  }
  let rawTop: number = safeH;
  let rawBot: number = 0;
  if (hasCur) {
    rawTop = Math.min(rawTop, curMinY);
    rawBot = Math.max(rawBot, curMaxY);
  }
  if (hasPrev) {
    rawTop = Math.min(rawTop, prevMinY);
    rawBot = Math.max(rawBot, prevMaxY);
  }
  const pad: number = 18;
  const y: number = Math.max(0, Math.floor(rawTop - pad));
  const bottom: number = Math.min(safeH, Math.ceil(rawBot + pad));
  const h: number = Math.max(0, bottom - y);
  if (h <= 0 || h >= safeH * 0.85) {
    return { y: 0, h: safeH, fullClear: true };
  }
  return { y: y, h: h, fullClear: false };
}

/**
 * 优先采用 DisplaySync 预测呈现时间戳 `targetTimestamp` 计算帧间隔，消除主线程回调调度抖动；
 * 当 `targetTimestamp` 无效或非单调时安全回退至到达时间戳 `timestamp`。
 */
export function resolveDanmakuFrameTimestampNs(
  arrivalTimestampNs: number,
  targetTimestampNs: number | undefined,
  lastFrameNs: number
): number {
  const validTarget: boolean = targetTimestampNs !== undefined &&
    Number.isFinite(targetTimestampNs) &&
    targetTimestampNs > 0;
  if (validTarget && (lastFrameNs <= 0 || (targetTimestampNs as number) > lastFrameNs)) {
    return targetTimestampNs as number;
  }
  if (Number.isFinite(arrivalTimestampNs) && arrivalTimestampNs > 0) {
    return arrivalTimestampNs;
  }
  return validTarget ? (targetTimestampNs as number) : 0;
}
