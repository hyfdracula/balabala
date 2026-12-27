/**
 * 手机流转到车机自动切换大屏模式纯逻辑策略引擎（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 *
 * 根因与设计（#733）：
 * 1. 直板手机通过华为超级桌面（SUPER_LAUNCHER）、HUAWEI HiCar 或车机流转（CAR_HOP）将应用投射/迁移至车机中控屏时，
 *    应用进程仍运行在手机端（`deviceInfo.deviceType === 'phone'`、`display.isFoldable() === false`），
 *    仅主窗口迁移至车机虚拟扩展屏（`win.getWindowProperties().displayId !== defaultDisplay.id`）。
 * 2. 旧版 `SafeArea.isLargeScreenFormFactor()` 对非折叠直板机直接短路返回 `false`，且折叠屏/车机场景误读
 *    `display.getDefaultDisplaySync()`（手机本屏）而非主窗口所在车机屏；同时大量车机横屏逻辑高度为 480~540vp
 *    （如 1920x1080@2.0x = 960x540vp、1920x720@1.5x = 1280x480vp），短边低于 600vp 会被平板阈值误杀。
 * 3. 本模块按「原生 car 设备 -> Car Kit 精确匹配 displayId -> 非默认屏外部大屏兜底」三级无冲突判定：
 *    - 手机本屏横握（displayId === defaultDisplayId）严格不误判为大屏；
 *    - 迁移至车机大屏后自动切入大屏形态、释放手机残留竖屏锁、并在首次落入窄/竖窗时安全请求展开；
 *    - 流转回手机主屏或用户关闭「流转到车机自动切换大屏模式」开关后立即无残留还原。
 */

export type CarMobilitySource =
  | 'none'
  | 'car_device'
  | 'super_launcher'
  | 'hicar'
  | 'car_hop'
  | 'external_display';

export const CAR_AUTO_LARGE_SCREEN_DEFAULT: boolean = true;

/** 外部/车机虚拟屏触发大屏模式的最小横向宽度阈值（vp，与 BREAKPOINT_SM_END 对齐） */
export const EXTERNAL_LARGE_DISPLAY_MIN_WIDTH_VP: number = 600;

/** 车机大屏播放页左右分栏最小窗口宽度（vp，覆盖 800x480 / 720x540 / HiCar 分屏等车机横屏） */
export const CAR_WIDE_SPLIT_MIN_WIDTH_VP: number = 680;

/** 车机大屏播放页左右分栏最小宽高比（W / H），避免近方形小分屏被硬拆左右分栏 */
export const CAR_WIDE_SPLIT_MIN_ASPECT_RATIO: number = 1.25;

export interface CarMobilitySignal {
  running: boolean;
  displayId: number;
  isPhoneDesktop: boolean;
}

export interface CarMobilitySignalSnapshot {
  superLauncher: CarMobilitySignal;
  hicar: CarMobilitySignal;
  carHop: CarMobilitySignal;
}

export interface CarDisplayEvaluationInput {
  enabled: boolean;
  deviceType: string;
  winDisplayId: number;
  defaultDisplayId: number;
  displayWidthVp: number;
  displayHeightVp: number;
  winWidthVp: number;
  winHeightVp: number;
  signals: CarMobilitySignalSnapshot;
}

export interface CarDisplayState {
  active: boolean;
  isCarHost: boolean;
  source: CarMobilitySource;
  matchedDisplayId: number;
  shouldRequestLandscapeWindow: boolean;
}

export interface LargeScreenFormFactorInput {
  deviceType: string;
  foldable: boolean;
  carDisplayActive: boolean;
  multiWindow: boolean;
  winShortEdgeVp: number;
  displayShortEdgeVp: number;
}

export function emptyCarMobilitySignal(): CarMobilitySignal {
  return {
    running: false,
    displayId: -1,
    isPhoneDesktop: false
  };
}

export function emptyCarMobilitySignalSnapshot(): CarMobilitySignalSnapshot {
  return {
    superLauncher: emptyCarMobilitySignal(),
    hicar: emptyCarMobilitySignal(),
    carHop: emptyCarMobilitySignal()
  };
}

export function inactiveCarDisplayState(): CarDisplayState {
  return {
    active: false,
    isCarHost: false,
    source: 'none',
    matchedDisplayId: -1,
    shouldRequestLandscapeWindow: false
  };
}

export function normalizeCarAutoLargeScreen(raw: Object | boolean | undefined | null): boolean {
  if (typeof raw === 'boolean') {
    return raw;
  }
  return CAR_AUTO_LARGE_SCREEN_DEFAULT;
}

/** 安全解析 Car Kit SmartMobilityInfo.data['DISPLAY_ID']，非法或负数返回 -1 */
export function parseSmartMobilityDisplayId(data: Record<string, Object> | undefined): number {
  if (data === undefined || data === null) {
    return -1;
  }
  const raw: Object | undefined = data['DISPLAY_ID'];
  if (raw === undefined || raw === null) {
    return -1;
  }
  if (typeof raw === 'number') {
    return Number.isFinite(raw) && raw >= 0 ? Math.floor(raw) : -1;
  }
  if (typeof raw === 'string') {
    const trimmed: string = raw.trim();
    if (trimmed === '') {
      return -1;
    }
    const parsed: number = Number(trimmed);
    return Number.isFinite(parsed) && parsed >= 0 ? Math.floor(parsed) : -1;
  }
  return -1;
}

/** 解析 HiCar SmartMobilityInfo.data['IS_PHONE_DESKTOP']（手机桌面镜像标志） */
export function isSmartMobilityPhoneDesktopMirror(data: Record<string, Object> | undefined): boolean {
  if (data === undefined || data === null) {
    return false;
  }
  const raw: Object | undefined = data['IS_PHONE_DESKTOP'];
  if (typeof raw === 'boolean') {
    return raw;
  }
  if (typeof raw === 'number') {
    return raw === 1;
  }
  if (typeof raw === 'string') {
    const lower: string = raw.trim().toLowerCase();
    return lower === 'true' || lower === '1';
  }
  return false;
}

function isValidVp(v: number): boolean {
  return Number.isFinite(v) && v > 100;
}

function isLandscapeLargeDimensions(w: number, h: number): boolean {
  return isValidVp(w) && isValidVp(h) && w >= EXTERNAL_LARGE_DISPLAY_MIN_WIDTH_VP && w >= h;
}

function isLargeDisplaySurface(dispW: number, dispH: number, winW: number): boolean {
  if (isLandscapeLargeDimensions(dispW, dispH)) {
    return true;
  }
  if (isValidVp(dispW) && isValidVp(dispH) && Math.min(dispW, dispH) >= EXTERNAL_LARGE_DISPLAY_MIN_WIDTH_VP) {
    return true;
  }
  return isValidVp(winW) && winW >= EXTERNAL_LARGE_DISPLAY_MIN_WIDTH_VP;
}

function needsCarLandscapeWindowExpansion(
  source: CarMobilitySource,
  dispW: number,
  dispH: number,
  winW: number,
  winH: number
): boolean {
  if (source === 'none' || source === 'car_device') {
    return false;
  }
  if (!isValidVp(winW) || !isValidVp(winH)) {
    return false;
  }
  const displayIsWideLandscape: boolean = isValidVp(dispW) && isValidVp(dispH) &&
    dispW >= EXTERNAL_LARGE_DISPLAY_MIN_WIDTH_VP && dispW > dispH;
  if (!displayIsWideLandscape) {
    return false;
  }
  return winW < winH || winW < EXTERNAL_LARGE_DISPLAY_MIN_WIDTH_VP;
}

function matchesCarSignal(
  sig: CarMobilitySignal,
  winDisplayId: number,
  isSecondaryDisplay: boolean,
  hasLargeSurface: boolean,
  checkPhoneDesktopMirror: boolean
): boolean {
  if (!sig.running) {
    return false;
  }
  if (checkPhoneDesktopMirror && sig.isPhoneDesktop && !hasLargeSurface) {
    return false;
  }
  if (sig.displayId >= 0 && winDisplayId >= 0) {
    return sig.displayId === winDisplayId;
  }
  // 兼容部分未回填 DISPLAY_ID 的旧版车机 ROM：仅当已迁移至非主屏且具备大屏尺寸时才匹配
  return isSecondaryDisplay && hasLargeSurface;
}

/**
 * 综合判定当前主窗口是否运行在车机大屏（或手机流转至车机扩展屏）态：
 * - 原生 `car` 车机硬件恒定返回 `active = true, source = 'car_device'`；
 * - 手机/平板关闭 `carAutoLargeScreen` 时直接返回非激活，100% 保持原行为；
 * - 优先命中 Car Kit 精准通道（SUPER_LAUNCHER > CAR_HOP > HICAR），再以非默认大屏扩展屏兜底；
 * - 手机主屏本身（`winDisplayId === defaultDisplayId` 且无匹配 Car Kit 屏 ID）恒不误触发。
 */
export function evaluateCarDisplayState(input: CarDisplayEvaluationInput): CarDisplayState {
  if (input.deviceType === 'car') {
    return {
      active: true,
      isCarHost: true,
      source: 'car_device',
      matchedDisplayId: input.winDisplayId >= 0 ? input.winDisplayId : input.defaultDisplayId,
      shouldRequestLandscapeWindow: false
    };
  }
  if (!input.enabled) {
    return inactiveCarDisplayState();
  }

  const winId: number = Number.isFinite(input.winDisplayId) && input.winDisplayId >= 0
    ? Math.floor(input.winDisplayId)
    : -1;
  const defId: number = Number.isFinite(input.defaultDisplayId) && input.defaultDisplayId >= 0
    ? Math.floor(input.defaultDisplayId)
    : 0;
  const isSecondaryDisplay: boolean = winId >= 0 && winId !== defId;
  const hasLargeSurface: boolean = isLargeDisplaySurface(
    input.displayWidthVp,
    input.displayHeightVp,
    input.winWidthVp
  );

  let matchedSource: CarMobilitySource = 'none';
  if (matchesCarSignal(input.signals.superLauncher, winId, isSecondaryDisplay, hasLargeSurface, false)) {
    matchedSource = 'super_launcher';
  } else if (matchesCarSignal(input.signals.carHop, winId, isSecondaryDisplay, hasLargeSurface, false)) {
    matchedSource = 'car_hop';
  } else if (matchesCarSignal(input.signals.hicar, winId, isSecondaryDisplay, hasLargeSurface, true)) {
    matchedSource = 'hicar';
  } else if (isSecondaryDisplay && hasLargeSurface) {
    matchedSource = 'external_display';
  }

  if (matchedSource === 'none') {
    return inactiveCarDisplayState();
  }

  return {
    active: true,
    isCarHost: false,
    source: matchedSource,
    matchedDisplayId: winId >= 0 ? winId : defId,
    shouldRequestLandscapeWindow: needsCarLandscapeWindowExpansion(
      matchedSource,
      input.displayWidthVp,
      input.displayHeightVp,
      input.winWidthVp,
      input.winHeightVp
    )
  };
}

/**
 * 统一大屏形态判定纯函数（替代旧版硬编码 `devType === 'phone' && !foldable -> false`）：
 * - 平板 / 2in1 / 原生车机 / 手机流转至车机大屏态均视为大屏自由形态；
 * - 普通直板手机在手机本屏上严格返回 `false`，绝不把横握手机误判为平板；
 * - 折叠屏优先使用非多窗态实时主窗口短边，其次使用主窗口所在屏幕短边（>= 600vp）。
 */
export function resolveLargeScreenFormFactor(input: LargeScreenFormFactorInput): boolean {
  if (input.deviceType === 'tablet' || input.deviceType === '2in1' || input.deviceType === 'car') {
    return true;
  }
  if (input.carDisplayActive) {
    return true;
  }
  if (input.deviceType === 'phone' && !input.foldable) {
    return false;
  }
  if (!input.multiWindow && Number.isFinite(input.winShortEdgeVp) && input.winShortEdgeVp > 0) {
    return input.winShortEdgeVp >= EXTERNAL_LARGE_DISPLAY_MIN_WIDTH_VP;
  }
  if (Number.isFinite(input.displayShortEdgeVp) && input.displayShortEdgeVp > 0) {
    return input.displayShortEdgeVp >= EXTERNAL_LARGE_DISPLAY_MIN_WIDTH_VP;
  }
  return false;
}

/** 判定当前是否应排除折叠屏方屏/阔屏紧凑覆盖（平板 / 2in1 / 车机 / 车机流转大屏均按大屏排布） */
export function shouldExcludeSquareWideScreenOverride(
  deviceType: string,
  carDisplayActive: boolean
): boolean {
  return deviceType === 'tablet' ||
    deviceType === '2in1' ||
    deviceType === 'car' ||
    carDisplayActive;
}

/**
 * 车机大屏下播放页/直播间横向左右分栏准入判定：
 * - 普通平板与折叠屏继续严格沿用 `winW >= 820 && winW / winH >= 1.12`；
 * - 车机中控/HiCar 分屏等横屏宽视口在 `winW >= 680 && winW / winH >= 1.25` 即可进入左右分栏，
 *   避免 480~540vp 矮车机屏落回上下堆叠被压扁。
 */
export function isCarWideSplitViewportEligible(
  winW: number,
  winH: number,
  isFullscreen: boolean,
  largeScreen: boolean,
  carDisplayActive: boolean
): boolean {
  if (isFullscreen || !largeScreen || !carDisplayActive) {
    return false;
  }
  if (!Number.isFinite(winW) || !Number.isFinite(winH) || winW < CAR_WIDE_SPLIT_MIN_WIDTH_VP || winH <= 0) {
    return false;
  }
  return winW >= winH * CAR_WIDE_SPLIT_MIN_ASPECT_RATIO;
}

/** 判定本次进入车机屏是否应执行单次窗口展开请求（按 displayId 去重，避免与用户手动缩窗/分屏抢夺） */
export function shouldAutoExpandCarWindow(
  state: CarDisplayState,
  lastAutoExpandedDisplayId: number
): boolean {
  if (!state.active || !state.shouldRequestLandscapeWindow || state.matchedDisplayId < 0) {
    return false;
  }
  return state.matchedDisplayId !== lastAutoExpandedDisplayId;
}

export function carMobilitySourceLabel(source: CarMobilitySource): string {
  if (source === 'super_launcher') {
    return '超级桌面';
  }
  if (source === 'hicar') {
    return 'HUAWEI HiCar';
  }
  if (source === 'car_hop') {
    return '车机流转';
  }
  if (source === 'car_device') {
    return '车机终端';
  }
  if (source === 'external_display') {
    return '车机 / 外接大屏';
  }
  return '未连接';
}

export function carAutoLargeScreenSubtitle(
  enabled: boolean,
  active: boolean,
  source: CarMobilitySource
): string {
  if (!enabled) {
    return '关闭后通过超级桌面或 HiCar 流转到车机时保持手机既有窗口与布局策略';
  }
  if (active && source !== 'none') {
    return '当前已识别「' + carMobilitySourceLabel(source) + '」，大屏分栏与多列宽屏模式已自动生效';
  }
  return '通过超级桌面 / HiCar 流转到车机屏时，自动释放竖屏锁定并切换大屏分栏与多列宽屏显示';
}

export function carAutoLargeScreenToast(enabled: boolean): string {
  return enabled
    ? '已开启「流转到车机自动切换大屏模式」，接入车机屏时将自动适配大屏布局'
    : '已关闭车机自动大屏切换，流转时保持原有手机显示策略';
}
