/**
 * 顶栏滚动自动隐藏纯逻辑策略引擎（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * - 统一收口主壳顶底栏（ShellTopBar.TopBarScrollTracker）与二级详情页顶栏（DynamicDetailPage 等）的滚动方向状态机；
 * - 默认保持原有常驻交互（dynDetailTopBarAutoHide = false），开启后在动态详情页上滑浏览时
 *   隐藏左上角返回圆钮与标题胶囊，下滑或回顶即时恢复；
 * - 按连续同向累计位移判定显隐，兼容 60/120Hz 高刷屏慢拖不丢步，屏蔽短页、触底回弹与程序化重排抖动。
 */

export const DYN_DETAIL_TOP_BAR_AUTO_HIDE_DEFAULT: boolean = false;

export const SUB_PAGE_TOP_BAR_TOP_REVEAL_VP: number = 20;
export const SUB_PAGE_TOP_BAR_SCROLLED_THRESHOLD_VP: number = 10;
export const SUB_PAGE_TOP_BAR_MIN_SCROLLABLE_VP: number = 72;
export const SUB_PAGE_TOP_BAR_HIDE_MIN_Y_VP: number = 56;
export const SUB_PAGE_TOP_BAR_HIDE_ACCUM_VP: number = 24;
export const SUB_PAGE_TOP_BAR_SHOW_ACCUM_VP: number = 18;
export const SUB_PAGE_TOP_BAR_OVERSCROLL_TOLERANCE_VP: number = 4;
export const SUB_PAGE_TOP_BAR_SUPPRESS_MS: number = 520;
export const SUB_PAGE_TOP_BAR_EPSILON_VP: number = 0.5;

export type SubPageTopBarScrollAction = 'hide' | 'show' | 'keep';

export function resolveSubPageTopBarCollapsed(autoHideEnabled: boolean, hidden: boolean): boolean {
  return autoHideEnabled && hidden;
}

export function resolveSubPageTopBarScrolled(y: number): boolean {
  return Number.isFinite(y) && y > SUB_PAGE_TOP_BAR_SCROLLED_THRESHOLD_VP;
}

export function shouldSubPageTopBarStayVisibleOnStop(y: number): boolean {
  return !Number.isFinite(y) || y <= SUB_PAGE_TOP_BAR_TOP_REVEAL_VP;
}

export function shouldForceRevealTopBarForLayout(viewportH: number, contentH: number): boolean {
  if (!Number.isFinite(viewportH) || !Number.isFinite(contentH)) {
    return false;
  }
  if (viewportH <= 120 || contentH <= 120) {
    return false;
  }
  const maxScrollY: number = Math.max(0, contentH - viewportH);
  return maxScrollY < SUB_PAGE_TOP_BAR_MIN_SCROLLABLE_VP;
}

export function dynDetailTopBarAutoHideSubtitle(enabled: boolean): string {
  return enabled
    ? '已开启：在动态详情页上滑浏览时自动隐藏左上角返回与标题按钮，下滑或回顶恢复'
    : '开启后在动态详情页上滑浏览时自动隐藏左上角返回与标题按钮，减少遮挡、提升沉浸感';
}

export function dynDetailTopBarAutoHideToast(enabled: boolean): string {
  return enabled
    ? '已开启：动态详情页上滑时自动隐藏左上角按钮'
    : '已关闭：动态详情页左上角按钮保持常驻显示';
}

/**
 * 悬浮顶栏滚动显隐状态追踪器（供主壳 TopBarScrollTracker 与二级详情页共用）：
 * - 按连续同向累计位移判定显隐，兼容 60/120Hz 高刷屏慢速拖拽与惯性甩滑；
 * - 靠近顶部自动显露，不足一屏短内容与触底回弹区防误触发；
 * - 旋转/折叠尺寸变化或切换评论排序等程序化布局变动可短时静默。
 */
export class SubPageTopBarScrollTracker {
  private lastY: number = 0;
  private dirAccum: number = 0;
  private suppressUntil: number = 0;

  reset(currentY: number = 0): void {
    this.lastY = Number.isFinite(currentY) && currentY > 0 ? currentY : 0;
    this.dirAccum = 0;
  }

  resetAccum(): void {
    this.dirAccum = 0;
  }

  suppress(durationMs: number = SUB_PAGE_TOP_BAR_SUPPRESS_MS, nowMs?: number): void {
    const now: number = nowMs !== undefined && Number.isFinite(nowMs) ? nowMs : Date.now();
    const safeDur: number = Number.isFinite(durationMs) && durationMs > 0 ? durationMs : 0;
    this.suppressUntil = now + safeDur;
    this.dirAccum = 0;
  }

  onScroll(
    y: number,
    viewportH: number,
    contentH: number,
    isUserScroll: boolean,
    nowMs?: number
  ): SubPageTopBarScrollAction {
    const safeY: number = Number.isFinite(y) ? y : 0;
    const prevY: number = this.lastY;
    const dy: number = safeY - prevY;
    const now: number = nowMs !== undefined && Number.isFinite(nowMs) ? nowMs : Date.now();

    if (safeY <= SUB_PAGE_TOP_BAR_TOP_REVEAL_VP) {
      this.lastY = safeY;
      this.dirAccum = 0;
      return 'show';
    }

    if (now < this.suppressUntil) {
      this.lastY = safeY;
      this.dirAccum = 0;
      return 'keep';
    }

    if (!isUserScroll) {
      this.lastY = safeY;
      return 'keep';
    }

    if (Number.isFinite(viewportH) && Number.isFinite(contentH) && viewportH > 120 && contentH > 120) {
      const maxScrollY: number = Math.max(0, contentH - viewportH);
      if (maxScrollY < SUB_PAGE_TOP_BAR_MIN_SCROLLABLE_VP) {
        this.lastY = safeY;
        this.dirAccum = 0;
        return 'show';
      }
      if (safeY > maxScrollY + SUB_PAGE_TOP_BAR_OVERSCROLL_TOLERANCE_VP ||
        prevY > maxScrollY + SUB_PAGE_TOP_BAR_OVERSCROLL_TOLERANCE_VP) {
        this.lastY = safeY;
        this.dirAccum = 0;
        return 'keep';
      }
    }

    if (Math.abs(dy) < SUB_PAGE_TOP_BAR_EPSILON_VP) {
      return 'keep';
    }
    this.lastY = safeY;

    if (dy > 0) {
      if (this.dirAccum < 0) {
        this.dirAccum = 0;
      }
      this.dirAccum += dy;
      if (this.dirAccum >= SUB_PAGE_TOP_BAR_HIDE_ACCUM_VP && safeY > SUB_PAGE_TOP_BAR_HIDE_MIN_Y_VP) {
        this.dirAccum = 0;
        return 'hide';
      }
    } else {
      if (this.dirAccum > 0) {
        this.dirAccum = 0;
      }
      this.dirAccum += dy;
      if (this.dirAccum <= -SUB_PAGE_TOP_BAR_SHOW_ACCUM_VP) {
        this.dirAccum = 0;
        return 'show';
      }
    }
    return 'keep';
  }
}
