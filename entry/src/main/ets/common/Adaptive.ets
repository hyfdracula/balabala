import { display, window } from '@kit.ArkUI';
import { AppCtx } from './AppCtx';
import { SafeArea } from './SafeArea';
import { Tokens } from './Tokens';

export const BREAKPOINT_XS_END: number = 320;
export const BREAKPOINT_SM_END: number = 600;
export const BREAKPOINT_MD_END: number = 840;
export const BREAKPOINT_LG_END: number = 1440;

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
  const axis: number = status >= 10 ? Math.floor(status / 10) : status;
  if (axis === 1) {
    return 'expanded';
  }
  if (axis === 3) {
    return 'half';
  }
  return 'folded';
}

export class Adaptive {
  private static boundWin: window.Window | null = null;
  private static sizeListening: boolean = false;
  private static foldListening: boolean = false;
  private static modeListening: boolean = false;
  private static foldSettleTimer: number = -1;
  private static widthVp: number = 390;
  private static heightVp: number = 844;
  private static fold: FoldState = 'folded';
  private static metricsRev: number = 0;

  private static readonly handleResize: (size: window.Size) => void = (size: window.Size): void => {
    const prevW: number = Adaptive.widthVp;
    const prevH: number = Adaptive.heightVp;
    Adaptive.updateFromPx(size.width, size.height);
    if (Math.abs(Adaptive.widthVp - prevW) > 20 || Math.abs(Adaptive.heightVp - prevH) > 20) {
      SafeArea.refreshCurrentInsets();
    }
  };

  private static readonly handleFold: (status: display.FoldStatus) => void = (status: display.FoldStatus): void => {
    Adaptive.fold = foldStateOf(status as number);
    Adaptive.refreshFromWindow(true);
    Adaptive.scheduleFoldSettleRefresh();
  };

  private static readonly handleDisplayMode: (_mode: display.FoldDisplayMode) => void =
    (_mode: display.FoldDisplayMode): void => {
      try {
        if (display.isFoldable()) {
          Adaptive.fold = foldStateOf(display.getFoldStatus() as number);
        }
      } catch (_e) {
      }
      Adaptive.refreshFromWindow(true);
      Adaptive.scheduleFoldSettleRefresh();
    };

  private static clearFoldSettleTimer(): void {
    if (Adaptive.foldSettleTimer >= 0) {
      clearTimeout(Adaptive.foldSettleTimer);
      Adaptive.foldSettleTimer = -1;
    }
  }

  private static scheduleFoldSettleRefresh(): void {
    Adaptive.clearFoldSettleTimer();
    Adaptive.foldSettleTimer = setTimeout(() => {
      Adaptive.foldSettleTimer = -1;
      Adaptive.refreshFromWindow(true);
    }, 120);
  }

  static refreshFromWindow(syncInsets: boolean = false): void {
    const win: window.Window | null = Adaptive.boundWin;
    if (win !== null) {
      try {
        const rect = win.getWindowProperties().windowRect;
        if (rect !== undefined && rect.width > 0 && rect.height > 0) {
          Adaptive.updateFromPx(rect.width, rect.height);
          if (syncInsets) {
            SafeArea.refreshInsets(win);
          }
          return;
        }
      } catch (_e) {
      }
    }
    Adaptive.publish();
    if (syncInsets) {
      SafeArea.refreshCurrentInsets();
    }
  }

  private static updateFromPx(widthPx: number, heightPx: number): void {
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
    Adaptive.publish(sizeChanged);
  }

  private static publish(bumpMetricsRev: boolean = false): void {
    // 仅以真实视口宽度判断大屏分栏，防止华为 Pura X 等 16:10 阔折叠展开时因 fold==='expanded' 误触平板双栏导致裁切
    const wide: boolean = Adaptive.widthVp >= BREAKPOINT_SM_END;
    const wideAspect: boolean = Adaptive.heightVp > 0 && (Adaptive.widthVp / Adaptive.heightVp) >= 0.57;
    AppStorage.setOrCreate('winWidthVp', Adaptive.widthVp);
    AppStorage.setOrCreate('winHeightVp', Adaptive.heightVp);
    AppStorage.setOrCreate('foldState', Adaptive.fold);
    AppStorage.setOrCreate('wideScreen', wide);
    AppStorage.setOrCreate('wideAspect', wideAspect);
    if (bumpMetricsRev || AppStorage.get<number>('winMetricsRev') === undefined) {
      Adaptive.metricsRev += 1;
      AppStorage.setOrCreate('winMetricsRev', Adaptive.metricsRev);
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
    try {
      Adaptive.fold = display.isFoldable() ? foldStateOf(display.getFoldStatus() as number) : 'folded';
    } catch (_e) {
      Adaptive.fold = 'folded';
    }
    try {
      const rect = win.getWindowProperties().windowRect;
      if (rect !== undefined) {
        Adaptive.updateFromPx(rect.width, rect.height);
      } else {
        Adaptive.publish();
      }
    } catch (_e) {
      Adaptive.publish();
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
    Adaptive.boundWin = null;
  }
}
