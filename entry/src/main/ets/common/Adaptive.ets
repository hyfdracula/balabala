import { display, window } from '@kit.ArkUI';
import { AppCtx } from './AppCtx';
import { shouldExcludeSquareWideScreenOverride } from './CarDisplayPolicy';
import { DisplayScale } from './DisplayScale';
import { SafeArea } from './SafeArea';
import { Tokens } from './Tokens';

export const BREAKPOINT_XS_END: number = 320;
export const BREAKPOINT_SM_END: number = 600;
export const BREAKPOINT_MD_END: number = 840;
export const BREAKPOINT_LG_END: number = 1440;

/** 对齐 B 站官方三折叠 / 平板横屏左右分栏默认视频区占比（实测官方 1920x1346 为 1296/1920 = 67.5%） */
export const WIDE_SPLIT_DEFAULT_RATIO: number = 0.675;
export const WIDE_SPLIT_MIN_RATIO: number = 0.48;
export const WIDE_SPLIT_MAX_RATIO: number = 0.78;

/** 折叠屏 / 大屏下方双栏默认左简介区占比（48% 简介 : 52% 评论），拖动与预设限制在 [0.34, 0.64]（评论区 36%~66%） */
export const DUAL_SPLIT_DEFAULT_RATIO: number = 0.48;
export const DUAL_SPLIT_MIN_RATIO: number = 0.34;
export const DUAL_SPLIT_MAX_RATIO: number = 0.64;

/**
 * 规范化大屏左右分栏视频区占比：
 * - `<= 0` 或非有限值统一归零，表示「自动对齐官方默认（67.5%）」；
 * - 其余裁剪至 `[0.48, 0.78]` 并保留三位小数，防止手势拖动或备份导入产生越界值。
 */
export function normalizeWideSplitRatio(raw: number): number {
  if (!Number.isFinite(raw) || raw <= 0) {
    return 0;
  }
  const clamped: number = Math.max(WIDE_SPLIT_MIN_RATIO, Math.min(WIDE_SPLIT_MAX_RATIO, raw));
  return Math.round(clamped * 1000) / 1000;
}

/**
 * 规范化折叠屏 / 大屏下方双栏左侧简介区占比：
 * - `<= 0` 或非有限值统一归零，表示「沿用默认比例（48% : 52%）」；
 * - 其余裁剪至 `[0.34, 0.64]`（即右侧评论区 36% ~ 66%）并保留三位小数。
 */
export function normalizeDualSplitRatio(raw: number): number {
  if (!Number.isFinite(raw) || raw <= 0) {
    return 0;
  }
  const clamped: number = Math.max(DUAL_SPLIT_MIN_RATIO, Math.min(DUAL_SPLIT_MAX_RATIO, raw));
  return Math.round(clamped * 1000) / 1000;
}

export type Breakpoint = 'xs' | 'sm' | 'md' | 'lg' | 'xl';
export type FoldState = 'folded' | 'half' | 'expanded';

export function breakpointOf(widthVp: number): Breakpoint {
  if (widthVp <= 0 || widthVp < BREAKPOINT_SM_END) {
    return widthVp > 0 && widthVp < BREAKPOINT_XS_END ? 'xs' : 'sm';
  }
  if (widthVp < BREAKPOINT_MD_END) {
    return 'md';
  }
  if (widthVp < BREAKPOINT_LG_END) {
    return 'lg';
  }
  return 'xl';
}

/**
 * 计算首页视频流实际列数：
 * - 手机竖屏（xs / sm）：完全尊重用户设置中的 1 列（长条）/ 2 列（双列卡）/ 3 列（三列卡）；
 * - 折叠屏展开与平板（md / lg / xl）：在用户偏好基础上智能扩展列数，避免大屏拉扁。
 */
export function resolveFeedColumns(widthVp: number, userPhoneCols: number): number {
  const safePref: number = userPhoneCols === 1 ? 1 : (userPhoneCols === 3 ? 3 : 2);
  const bp: Breakpoint = breakpointOf(widthVp);
  if (bp === 'xs' || bp === 'sm') {
    return safePref;
  }
  if (bp === 'md') {
    return safePref === 1 ? 2 : (safePref === 3 ? 4 : 3);
  }
  if (bp === 'lg') {
    return safePref === 1 ? 2 : (safePref === 3 ? 5 : 4);
  }
  return safePref === 1 ? 3 : 5;
}

/**
 * 解析动态页当前生效布局（与首页四态切换保持一致：长条 / 双列卡 / 三列卡 / 大卡片）：
 * - 用户未手动选择（'' 或 'auto'）时，平板/大屏（>= 600vp）默认采用多列瀑布流（grid2），手机默认大卡片（large）；
 * - 用户手动切换后严格尊重所选布局模式，并在大屏下自适应扩展列数。
 */
export function resolveEffectiveDynLayout(savedLayout: string, widthVp: number): string {
  if (savedLayout === 'list' || savedLayout === 'grid2' || savedLayout === 'grid3' || savedLayout === 'large') {
    return savedLayout;
  }
  return widthVp >= BREAKPOINT_SM_END ? 'grid2' : 'large';
}

export function nextDynLayout(currentEffective: string): string {
  if (currentEffective === 'list') {
    return 'grid2';
  }
  if (currentEffective === 'grid2') {
    return 'grid3';
  }
  if (currentEffective === 'grid3') {
    return 'large';
  }
  return 'list';
}

export function dynLayoutLabel(layout: string): string {
  if (layout === 'list') {
    return '长条';
  }
  if (layout === 'grid2') {
    return '双列卡';
  }
  if (layout === 'grid3') {
    return '三列卡';
  }
  if (layout === 'large') {
    return '大卡片';
  }
  return '自动';
}

/**
 * 计算动态页各布局模式下的自适应列数：
 * - large：始终单列（大屏居中限宽阅读）；
 * - list：手机单列横向紧凑条，平板 2~3 列横向紧凑条；
 * - grid2 / grid3：随视口宽度平滑扩展 2~5 列瀑布流，兼顾信息密度与图文可读性。
 */
export function resolveDynamicColumns(widthVp: number, effectiveLayout: string): number {
  const w: number = widthVp > 0 ? widthVp : 390;
  if (effectiveLayout === 'large') {
    return 1;
  }
  if (effectiveLayout === 'list') {
    if (w >= 1200) {
      return 3;
    }
    if (w >= 700) {
      return 2;
    }
    return 1;
  }
  if (effectiveLayout === 'grid3') {
    if (w >= 1160) {
      return 5;
    }
    if (w >= 780) {
      return 4;
    }
    return 3;
  }
  // grid2
  if (w >= 1440) {
    return 5;
  }
  if (w >= 1160) {
    return 4;
  }
  if (w >= 780) {
    return 3;
  }
  return 2;
}

/**
 * 页面左右水平留白（直板机严格沿用 Tokens.pagePad=14vp，折叠屏展开态与平板适度舒展边距）。
 */
export function resolvePagePad(widthVp: number): number {
  if (widthVp >= BREAKPOINT_MD_END) {
    return 24;
  }
  if (widthVp >= BREAKPOINT_SM_END) {
    return 18;
  }
  return Tokens.pagePad;
}

/**
 * 通用横向视频/信息卡片列表列数（搜索结果、UP 投稿、相关推荐、历史/稍后再看/收藏夹详情）：
 * - 直板机与外屏保持单列；
 * - 折叠屏展开内屏（如 PXM 665/940vp、Mate X8 ~740vp）自动升级双列，超宽屏三列。
 */
export function resolveListColumns(widthVp: number, minTwoColVp: number = 640): number {
  if (widthVp >= 1160) {
    return 3;
  }
  if (widthVp >= minTwoColVp) {
    return 2;
  }
  return 1;
}

/**
 * 番剧 / 影视 3:4 竖版海报宫格自适应列数：
 * 手机 3 列，PXM 竖态 4 列，Mate X8 方形内屏 / PXM 横态 5 列，大平板 6 列。
 */
export function resolveBangumiColumns(widthVp: number): number {
  if (widthVp >= 1040) {
    return 6;
  }
  if (widthVp >= 740) {
    return 5;
  }
  if (widthVp >= BREAKPOINT_SM_END) {
    return 4;
  }
  return 3;
}

/**
 * 收藏夹封面网格自适应列数（手机 2 列，折叠屏内屏 3~4 列，超宽屏 5 列）。
 */
export function resolveFolderColumns(widthVp: number): number {
  if (widthVp >= 1040) {
    return 5;
  }
  if (widthVp >= BREAKPOINT_MD_END) {
    return 4;
  }
  if (widthVp >= BREAKPOINT_SM_END) {
    return 3;
  }
  return 2;
}

/**
 * 单栏阅读与表单页面（动态详情、专栏阅读、设置页）大屏居中限宽，避免折叠屏展开态图文过度拉宽。
 * 返回 0 表示不限宽（铺满容器）。
 */
export function resolveReadingMaxWidth(widthVp: number): number {
  if (widthVp >= 1200) {
    return 740;
  }
  if (widthVp >= 680) {
    return 660;
  }
  return 0;
}

/**
 * 首页「大封面」模式大屏居中限宽，防止 16:9 单卡在折叠屏展开态撑满整屏高度。
 */
export function resolveHomeLargeMaxWidth(widthVp: number): number {
  return widthVp >= BREAKPOINT_SM_END ? 540 : 0;
}

/**
 * 判定当前视口是否为方屏或阔屏形态（仅覆盖手机/折叠屏方屏与阔屏，排除常规直板屏及平板/2in1 设备）：
 * - 方屏：Pura X / 小折叠 1:1 外屏（约 326×326vp）、Mate X 双折叠近方内屏（约 710×780vp）；
 * - 阔屏：Pura X 16:10 内屏（440×707vp / 707×440vp）、Pura X View（440×744vp）、Pura X Max 内屏（664×939vp）。
 * 采用短长边比 >= 0.57（与 wideAspect 阈值对齐），同时避免普通 16:9 / 19.5:9 / 20:9 直板机横屏误判。
 */
export function isSquareOrWideScreen(widthVp: number, heightVp: number): boolean {
  if (!Number.isFinite(widthVp) || !Number.isFinite(heightVp) || widthVp <= 100 || heightVp <= 100) {
    return false;
  }
  if (shouldExcludeSquareWideScreenOverride(
    SafeArea.isTabletOrDesktopDevice() ? 'tablet' : '',
    SafeArea.isCarLargeScreenActive()
  )) {
    return false;
  }
  const shortEdge: number = Math.min(widthVp, heightVp);
  const longEdge: number = Math.max(widthVp, heightVp);
  return longEdge > 0 && (shortEdge / longEdge) >= 0.57;
}

/**
 * 判定当前视口宽度是否属于小屏 / 折叠外屏 / 窄悬浮窗（< 360vp，如 Pura X 326vp 1:1 外屏）。
 */
export function isCompactWidth(widthVp: number): boolean {
  return Number.isFinite(widthVp) && widthVp > 100 && widthVp < 360;
}

/**
 * 判定当前视口高度是否属于矮屏 / 折叠外屏 / 半高分屏（< 520vp，如 326×326vp 方形外屏）。
 */
export function isCompactHeight(heightVp: number): boolean {
  return Number.isFinite(heightVp) && heightVp > 100 && heightVp < 520;
}

/** 生成 ArkUI Grid 的 `1fr 1fr ...` 等分列模板字符串 */
export function columnsTemplateOf(cols: number): string {
  const safe: number = cols < 1 ? 1 : (cols > 6 ? 6 : Math.floor(cols));
  const parts: string[] = [];
  for (let i = 0; i < safe; i++) {
    parts.push('1fr');
  }
  return parts.join(' ');
}

export function foldStateOf(status: number): FoldState {
  if (status <= 0) {
    return 'folded';
  }
  // 单折轴：1=EXPANDED, 2=FOLDED, 3=HALF_FOLDED
  // 双折轴（三折叠）：11=双展开, 12=折+展(M态), 13=半折+展, 21=展+半折, 22=折+半折, 23=双半折
  if (status === 1 || status === 11 || status === 12) {
    return 'expanded';
  }
  if (status === 3 || status === 13 || status === 21 || status === 22 || status === 23) {
    return 'half';
  }
  return 'folded';
}

/**
 * 判定播放页位于导航栈顶时是否应暂缓向底层不可见页面（首页/动态/我的/底栏）广播视口尺寸变化：
 * - 包含常规横竖屏旋转与系统悬浮小窗/分屏最大化动画，避免 resize 动画期间逐帧触发全站底层页面重排卡顿；
 * - 尺寸落定后（多窗防抖 220ms）或离开播放页时由 flushDeferredBackgroundViewport 自动补同步。
 */
export function shouldDeferBackgroundViewport(
  bumpFoldRev: boolean,
  largeChanged: boolean,
  playerManaged: boolean,
  hasPublishedBg: boolean
): boolean {
  return !bumpFoldRev && !largeChanged && playerManaged && hasPublishedBg;
}

export class Adaptive {
  private static boundWin: window.Window | null = null;
  private static sizeListening: boolean = false;
  private static foldListening: boolean = false;
  private static modeListening: boolean = false;
  private static displayChangeListening: boolean = false;
  private static displayAddRemoveListening: boolean = false;
  private static foldSettleTimer: number = -1;
  private static foldSettleTimer2: number = -1;
  private static bgViewportSettleTimer: number = -1;
  private static multiWinInsetsTimer: number = -1;
  private static widthVp: number = 390;
  private static heightVp: number = 844;
  private static fold: FoldState = 'folded';
  private static displayMode: number = 0;
  private static lastLargeScreen: boolean = false;
  private static lastCarLargeScreen: boolean = false;
  private static lastDisplayId: number = -1;
  private static metricsRev: number = 0;
  private static playerMetricsRev: number = 0;
  private static foldRev: number = 0;
  private static lastPublishedBgW: number = 0;
  private static lastPublishedBgH: number = 0;
  private static bgViewportDirty: boolean = false;

  static currentWidthVp(): number {
    return Adaptive.widthVp;
  }

  static currentHeightVp(): number {
    return Adaptive.heightVp;
  }

  private static readCurrentDisplayMode(): number {
    try {
      if (display.isFoldable()) {
        return display.getFoldDisplayMode() as number;
      }
    } catch (_e) {
    }
    return 0;
  }

  private static readonly handleResize: (size: window.Size) => void = (size: window.Size): void => {
    const prevW: number = Adaptive.widthVp;
    const prevH: number = Adaptive.heightVp;
    const curDisplayId: number = SafeArea.currentWindowDisplayId();
    const displayChanged: boolean = Adaptive.lastDisplayId >= 0 && curDisplayId !== Adaptive.lastDisplayId;
    Adaptive.lastDisplayId = curDisplayId;
    if (displayChanged) {
      DisplayScale.onDisplayOrFoldChanged();
    }
    SafeArea.refreshCarDisplayState(true);
    Adaptive.updateFromPx(size.width, size.height, displayChanged);
    if (displayChanged) {
      SafeArea.refreshCurrentInsets();
      return;
    }
    if (!SafeArea.isRotationInProgress() &&
      (Math.abs(Adaptive.widthVp - prevW) > 20 || Math.abs(Adaptive.heightVp - prevH) > 20)) {
      if (SafeArea.shouldHideSystemBars()) {
        SafeArea.refreshCutout();
      } else if (SafeArea.isCurrentMultiWindow()) {
        Adaptive.scheduleMultiWinInsetsRefresh();
      } else {
        SafeArea.refreshCurrentInsets();
      }
    }
  };

  private static readonly handleFold: (status: display.FoldStatus) => void = (status: display.FoldStatus): void => {
    const nextFold: FoldState = foldStateOf(status as number);
    const nextMode: number = Adaptive.readCurrentDisplayMode();
    const changed: boolean = nextFold !== Adaptive.fold || (nextMode > 0 && nextMode !== Adaptive.displayMode);
    Adaptive.fold = nextFold;
    if (nextMode > 0) {
      Adaptive.displayMode = nextMode;
    }
    DisplayScale.onDisplayOrFoldChanged();
    Adaptive.refreshFromWindow(true, changed);
    Adaptive.scheduleFoldSettleRefresh();
  };

  private static readonly handleDisplayMode: (mode: display.FoldDisplayMode) => void =
    (mode: display.FoldDisplayMode): void => {
      const nextMode: number = mode as number;
      let nextFold: FoldState = Adaptive.fold;
      try {
        if (display.isFoldable()) {
          nextFold = foldStateOf(display.getFoldStatus() as number);
        }
      } catch (_e) {
      }
      Adaptive.displayMode = nextMode;
      Adaptive.fold = nextFold;
      DisplayScale.onDisplayOrFoldChanged();
      Adaptive.refreshFromWindow(true, true);
      Adaptive.scheduleFoldSettleRefresh();
    };

  private static syncDisplaySnapshotOnChange(): boolean {
    let nextFold: FoldState = Adaptive.fold;
    let nextMode: number = Adaptive.displayMode;
    try {
      if (display.isFoldable()) {
        nextFold = foldStateOf(display.getFoldStatus() as number);
        const m: number = display.getFoldDisplayMode() as number;
        if (m > 0) {
          nextMode = m;
        }
      }
    } catch (_e) {
    }
    const curDisplayId: number = SafeArea.currentWindowDisplayId();
    const displayIdChanged: boolean = Adaptive.lastDisplayId >= 0 && curDisplayId !== Adaptive.lastDisplayId;
    Adaptive.lastDisplayId = curDisplayId;
    const carActive: boolean = SafeArea.refreshCarDisplayState(true).active;
    const nowLarge: boolean = SafeArea.isLargeScreenFormFactor();
    const changed: boolean = nextFold !== Adaptive.fold ||
      nextMode !== Adaptive.displayMode ||
      displayIdChanged ||
      carActive !== Adaptive.lastCarLargeScreen ||
      nowLarge !== Adaptive.lastLargeScreen;
    Adaptive.fold = nextFold;
    Adaptive.displayMode = nextMode;
    return changed;
  }

  private static readonly handleDisplayChange: (_displayId: number) => void = (_displayId: number): void => {
    const foldOrFormChanged: boolean = Adaptive.syncDisplaySnapshotOnChange();
    if (foldOrFormChanged) {
      DisplayScale.onDisplayOrFoldChanged();
    }
    Adaptive.refreshFromWindow(foldOrFormChanged, foldOrFormChanged);
    if (!foldOrFormChanged && !SafeArea.isRotationInProgress()) {
      // 平板/大屏 180 度翻转时宽高与折叠态均未变化，需独立刷新物理刘海朝向（顶边 <-> 底边）
      SafeArea.refreshCutout();
    }
  };

  private static clearFoldSettleTimer(): void {
    if (Adaptive.foldSettleTimer >= 0) {
      clearTimeout(Adaptive.foldSettleTimer);
      Adaptive.foldSettleTimer = -1;
    }
    if (Adaptive.foldSettleTimer2 >= 0) {
      clearTimeout(Adaptive.foldSettleTimer2);
      Adaptive.foldSettleTimer2 = -1;
    }
    Adaptive.clearBgViewportSettleTimer();
    Adaptive.clearMultiWinInsetsTimer();
  }

  private static clearBgViewportSettleTimer(): void {
    if (Adaptive.bgViewportSettleTimer >= 0) {
      clearTimeout(Adaptive.bgViewportSettleTimer);
      Adaptive.bgViewportSettleTimer = -1;
    }
  }

  private static scheduleBgViewportSettleFlush(): void {
    Adaptive.clearBgViewportSettleTimer();
    Adaptive.bgViewportSettleTimer = setTimeout(() => {
      Adaptive.bgViewportSettleTimer = -1;
      Adaptive.flushDeferredBackgroundViewport();
    }, 220);
  }

  private static clearMultiWinInsetsTimer(): void {
    if (Adaptive.multiWinInsetsTimer >= 0) {
      clearTimeout(Adaptive.multiWinInsetsTimer);
      Adaptive.multiWinInsetsTimer = -1;
    }
  }

  private static scheduleMultiWinInsetsRefresh(): void {
    Adaptive.clearMultiWinInsetsTimer();
    Adaptive.multiWinInsetsTimer = setTimeout(() => {
      Adaptive.multiWinInsetsTimer = -1;
      if (!SafeArea.shouldHideSystemBars() && !SafeArea.isRotationInProgress()) {
        SafeArea.refreshCurrentInsets();
      }
    }, 120);
  }

  private static scheduleFoldSettleRefresh(): void {
    Adaptive.clearFoldSettleTimer();
    Adaptive.foldSettleTimer = setTimeout(() => {
      Adaptive.foldSettleTimer = -1;
      Adaptive.syncFoldSnapshotAndRefresh();
    }, 120);
    Adaptive.foldSettleTimer2 = setTimeout(() => {
      Adaptive.foldSettleTimer2 = -1;
      Adaptive.syncFoldSnapshotAndRefresh();
    }, 360);
  }

  private static syncFoldSnapshotAndRefresh(): void {
    let nextFold: FoldState = Adaptive.fold;
    let nextMode: number = Adaptive.displayMode;
    try {
      if (display.isFoldable()) {
        nextFold = foldStateOf(display.getFoldStatus() as number);
        const m: number = display.getFoldDisplayMode() as number;
        if (m > 0) {
          nextMode = m;
        }
      }
    } catch (_e) {
    }
    const foldChanged: boolean = nextFold !== Adaptive.fold || nextMode !== Adaptive.displayMode;
    Adaptive.fold = nextFold;
    Adaptive.displayMode = nextMode;
    Adaptive.refreshFromWindow(true, foldChanged);
  }

  static refreshFromWindow(syncInsets: boolean = false, bumpFoldRev: boolean = false): void {
    const win: window.Window | null = Adaptive.boundWin;
    if (win !== null) {
      try {
        const rect = win.getWindowProperties().windowRect;
        if (rect !== undefined && rect.width > 0 && rect.height > 0) {
          Adaptive.updateFromPx(rect.width, rect.height, bumpFoldRev);
          if (syncInsets) {
            SafeArea.refreshInsets(win);
          }
          return;
        }
      } catch (_e) {
      }
    }
    Adaptive.publish(false, bumpFoldRev);
    if (syncInsets) {
      SafeArea.refreshCurrentInsets();
    }
  }

  private static updateFromPx(widthPx: number, heightPx: number, bumpFoldRev: boolean = false): void {
    const prevW: number = Adaptive.widthVp;
    const prevH: number = Adaptive.heightVp;
    if (widthPx > 0) {
      const vp: number = Math.round(AppCtx.px2vp(widthPx));
      if (vp > 0) {
        Adaptive.widthVp = vp;
      }
    }
    if (heightPx > 0) {
      const vpH: number = Math.round(AppCtx.px2vp(heightPx));
      if (vpH > 0) {
        Adaptive.heightVp = vpH;
      }
    }
    const sizeChanged: boolean = Adaptive.widthVp !== prevW || Adaptive.heightVp !== prevH;
    Adaptive.publish(sizeChanged, bumpFoldRev);
  }

  static flushDeferredBackgroundViewport(): void {
    Adaptive.clearBgViewportSettleTimer();
    if (!Adaptive.bgViewportDirty) {
      return;
    }
    Adaptive.bgViewportDirty = false;
    if (Adaptive.widthVp === Adaptive.lastPublishedBgW && Adaptive.heightVp === Adaptive.lastPublishedBgH) {
      return;
    }
    const wide: boolean = Adaptive.widthVp >= BREAKPOINT_SM_END;
    const wideAspect: boolean = Adaptive.heightVp > 0 && (Adaptive.widthVp / Adaptive.heightVp) >= 0.57;
    Adaptive.lastPublishedBgW = Adaptive.widthVp;
    Adaptive.lastPublishedBgH = Adaptive.heightVp;
    if (AppStorage.get<number>('winWidthVp') !== Adaptive.widthVp) {
      AppStorage.setOrCreate('winWidthVp', Adaptive.widthVp);
    }
    if (AppStorage.get<number>('winHeightVp') !== Adaptive.heightVp) {
      AppStorage.setOrCreate('winHeightVp', Adaptive.heightVp);
    }
    if (AppStorage.get<boolean>('wideScreen') !== wide) {
      AppStorage.setOrCreate('wideScreen', wide);
    }
    if (AppStorage.get<boolean>('wideAspect') !== wideAspect) {
      AppStorage.setOrCreate('wideAspect', wideAspect);
    }
    Adaptive.metricsRev += 1;
    AppStorage.setOrCreate('winMetricsRev', Adaptive.metricsRev);
  }

  private static publish(bumpMetricsRev: boolean = false, bumpFoldRev: boolean = false): void {
    // 仅以真实视口宽度判断大屏分栏，防止华为 Pura X 等 16:10 阔折叠展开时因 fold==='expanded' 误触平板双栏导致裁切
    const wide: boolean = Adaptive.widthVp >= BREAKPOINT_SM_END;
    const wideAspect: boolean = Adaptive.heightVp > 0 && (Adaptive.widthVp / Adaptive.heightVp) >= 0.57;
    const curDisplayId: number = SafeArea.currentWindowDisplayId();
    const displayIdChanged: boolean = Adaptive.lastDisplayId >= 0 && curDisplayId !== Adaptive.lastDisplayId;
    Adaptive.lastDisplayId = curDisplayId;
    const carNow: boolean = SafeArea.isCarLargeScreenActive();
    const carChanged: boolean = carNow !== Adaptive.lastCarLargeScreen;
    Adaptive.lastCarLargeScreen = carNow;
    const nowLarge: boolean = SafeArea.isLargeScreenFormFactor();
    const largeChanged: boolean = nowLarge !== Adaptive.lastLargeScreen || carChanged || displayIdChanged;
    Adaptive.lastLargeScreen = nowLarge;
    // 播放页专用视口键始终同步实时刷新，确保旋转首帧零延迟响应
    if (AppStorage.get<number>('playerWinWidthVp') !== Adaptive.widthVp) {
      AppStorage.setOrCreate('playerWinWidthVp', Adaptive.widthVp);
    }
    if (AppStorage.get<number>('playerWinHeightVp') !== Adaptive.heightVp) {
      AppStorage.setOrCreate('playerWinHeightVp', Adaptive.heightVp);
    }
    if (bumpMetricsRev || AppStorage.get<number>('playerWinMetricsRev') === undefined) {
      Adaptive.playerMetricsRev += 1;
      AppStorage.setOrCreate('playerWinMetricsRev', Adaptive.playerMetricsRev);
    }

    // 播放页独占前台全屏/旋转/系统悬浮小窗最大化期间暂缓向栈底不可见页面（首页瀑布流/底栏/动态/我的）广播视口尺寸变化，
    // 避免旋转或小窗拖拽缩放动画内逐帧重排 5 个后台频道引发主线程阻塞；多窗落定 220ms 后或离页/折叠切换时自动补同步
    const deferBgViewport: boolean = shouldDeferBackgroundViewport(
      bumpFoldRev,
      largeChanged,
      SafeArea.isPlayerOrientationManaged(),
      Adaptive.lastPublishedBgW > 0
    );
    if (deferBgViewport) {
      Adaptive.bgViewportDirty = true;
      if (SafeArea.isCurrentMultiWindow()) {
        Adaptive.scheduleBgViewportSettleFlush();
      }
    } else {
      Adaptive.clearBgViewportSettleTimer();
      Adaptive.bgViewportDirty = false;
      const bgSizeChanged: boolean = Adaptive.widthVp !== Adaptive.lastPublishedBgW ||
        Adaptive.heightVp !== Adaptive.lastPublishedBgH;
      Adaptive.lastPublishedBgW = Adaptive.widthVp;
      Adaptive.lastPublishedBgH = Adaptive.heightVp;
      if (bgSizeChanged || AppStorage.get<number>('winWidthVp') === undefined) {
        if (AppStorage.get<number>('winWidthVp') !== Adaptive.widthVp) {
          AppStorage.setOrCreate('winWidthVp', Adaptive.widthVp);
        }
        if (AppStorage.get<number>('winHeightVp') !== Adaptive.heightVp) {
          AppStorage.setOrCreate('winHeightVp', Adaptive.heightVp);
        }
      }
      if (AppStorage.get<boolean>('wideScreen') !== wide) {
        AppStorage.setOrCreate('wideScreen', wide);
      }
      if (AppStorage.get<boolean>('wideAspect') !== wideAspect) {
        AppStorage.setOrCreate('wideAspect', wideAspect);
      }
      if (bumpMetricsRev || bgSizeChanged || AppStorage.get<number>('winMetricsRev') === undefined) {
        Adaptive.metricsRev += 1;
        AppStorage.setOrCreate('winMetricsRev', Adaptive.metricsRev);
      }
    }

    if (AppStorage.get<string>('foldState') !== Adaptive.fold) {
      AppStorage.setOrCreate('foldState', Adaptive.fold);
    }
    if (AppStorage.get<number>('foldDisplayMode') !== Adaptive.displayMode) {
      AppStorage.setOrCreate('foldDisplayMode', Adaptive.displayMode);
    }
    if (bumpFoldRev || largeChanged || AppStorage.get<number>('foldChangeRev') === undefined) {
      Adaptive.foldRev += 1;
      AppStorage.setOrCreate('foldChangeRev', Adaptive.foldRev);
    }
    if (largeChanged && nowLarge) {
      SafeArea.clearStaleOrientationOnFoldExpand();
    }
  }

  static attach(win: window.Window): void {
    if (Adaptive.boundWin !== null && Adaptive.boundWin !== win && Adaptive.sizeListening) {
      try {
        Adaptive.boundWin.off('windowSizeChange', Adaptive.handleResize);
      } catch (_e) {
      }
      Adaptive.sizeListening = false;
    }
    Adaptive.boundWin = win;
    AppCtx.bindWindow(win);
    SafeArea.setPlayerScopeEmptyHook(() => {
      Adaptive.flushDeferredBackgroundViewport();
    });
    SafeArea.setRotationFinishedHook(() => {
      Adaptive.refreshFromWindow(false);
    });
    try {
      Adaptive.fold = display.isFoldable() ? foldStateOf(display.getFoldStatus() as number) : 'folded';
    } catch (_e) {
      Adaptive.fold = 'folded';
    }
    Adaptive.displayMode = Adaptive.readCurrentDisplayMode();
    Adaptive.lastDisplayId = SafeArea.currentWindowDisplayId();
    SafeArea.refreshCarDisplayState(true);
    Adaptive.lastCarLargeScreen = SafeArea.isCarLargeScreenActive();
    Adaptive.lastLargeScreen = SafeArea.isLargeScreenFormFactor();
    try {
      const rect = win.getWindowProperties().windowRect;
      if (rect !== undefined) {
        Adaptive.updateFromPx(rect.width, rect.height, false);
      } else {
        Adaptive.publish(false, false);
      }
    } catch (_e) {
      Adaptive.publish(false, false);
    }
    if (!Adaptive.sizeListening) {
      try {
        win.on('windowSizeChange', Adaptive.handleResize);
        Adaptive.sizeListening = true;
      } catch (_e) {
      }
    }
    if (!Adaptive.foldListening) {
      try {
        if (display.isFoldable()) {
          display.on('foldStatusChange', Adaptive.handleFold);
          Adaptive.foldListening = true;
        }
      } catch (_e) {
      }
    }
    if (!Adaptive.modeListening) {
      try {
        if (display.isFoldable()) {
          display.on('foldDisplayModeChange', Adaptive.handleDisplayMode);
          Adaptive.modeListening = true;
        }
      } catch (_e) {
      }
    }
    if (!Adaptive.displayChangeListening) {
      try {
        display.on('change', Adaptive.handleDisplayChange);
        Adaptive.displayChangeListening = true;
      } catch (_e) {
      }
    }
    if (!Adaptive.displayAddRemoveListening) {
      try {
        display.on('add', Adaptive.handleDisplayChange);
        display.on('remove', Adaptive.handleDisplayChange);
        Adaptive.displayAddRemoveListening = true;
      } catch (_e) {
      }
    }
  }

  static detach(): void {
    Adaptive.clearFoldSettleTimer();
    if (Adaptive.boundWin !== null && Adaptive.sizeListening) {
      try {
        Adaptive.boundWin.off('windowSizeChange', Adaptive.handleResize);
      } catch (_e) {
      }
      Adaptive.sizeListening = false;
    }
    if (Adaptive.foldListening) {
      try {
        display.off('foldStatusChange', Adaptive.handleFold);
      } catch (_e) {
      }
      Adaptive.foldListening = false;
    }
    if (Adaptive.modeListening) {
      try {
        display.off('foldDisplayModeChange', Adaptive.handleDisplayMode);
      } catch (_e) {
      }
      Adaptive.modeListening = false;
    }
    if (Adaptive.displayChangeListening) {
      try {
        display.off('change', Adaptive.handleDisplayChange);
      } catch (_e) {
      }
      Adaptive.displayChangeListening = false;
    }
    if (Adaptive.displayAddRemoveListening) {
      try {
        display.off('add', Adaptive.handleDisplayChange);
        display.off('remove', Adaptive.handleDisplayChange);
      } catch (_e) {
      }
      Adaptive.displayAddRemoveListening = false;
    }
    Adaptive.lastDisplayId = -1;
    Adaptive.lastCarLargeScreen = false;
    SafeArea.setRotationFinishedHook(null);
    Adaptive.boundWin = null;
  }
}
