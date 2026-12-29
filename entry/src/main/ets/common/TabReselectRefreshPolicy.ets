/**
 * 底栏/Tab 重复点击回顶与刷新策略（#787，零 HarmonyOS SDK 依赖，支持 Node 纯逻辑单测）：
 * - `tabReselectTick` 以 `<tabIndex>|<stamp>` 编码，经 AppStorage 广播给各主页面；
 * - 默认关闭 `tapCurrentTabRefresh` 时保持既有行为：仅回顶、不刷新；
 * - 开启后主页 / 动态在登录态等条件允许时同步刷新，且只有目标 Tab 消费事件，避免兄弟页串扰。
 */
export interface TabReselectDecision {
  matched: boolean;
  scrollToTop: boolean;
  refresh: boolean;
}

export interface TabReselectRefreshSettings {
  tapCurrentTabRefresh: boolean;
}

export function buildTabReselectTick(tabIndex: number, stampMs: number = Date.now()): string {
  const safeIdx: number = Number.isFinite(tabIndex) ? Math.max(0, Math.floor(tabIndex)) : 0;
  const safeStamp: number = Number.isFinite(stampMs) && stampMs > 0 ? Math.floor(stampMs) : 1;
  return String(safeIdx) + '|' + String(safeStamp);
}

export function parseTabReselectTabIndex(tick: string): number {
  if (typeof tick !== 'string' || tick === '') {
    return -1;
  }
  const sep: number = tick.indexOf('|');
  if (sep <= 0) {
    return -1;
  }
  const head: string = tick.substring(0, sep);
  if (!/^\d+$/.test(head)) {
    return -1;
  }
  const idx: number = Number(head);
  return Number.isFinite(idx) && idx >= 0 ? Math.floor(idx) : -1;
}

export function resolveTabReselectDecision(
  tick: string,
  tabIndex: number,
  refreshEnabled: boolean,
  canRefresh: boolean
): TabReselectDecision {
  const target: number = Number.isFinite(tabIndex) ? Math.floor(tabIndex) : -1;
  const matched: boolean = target >= 0 && parseTabReselectTabIndex(tick) === target;
  if (!matched) {
    return {
      matched: false,
      scrollToTop: false,
      refresh: false
    };
  }
  return {
    matched: true,
    scrollToTop: true,
    refresh: refreshEnabled === true && canRefresh === true
  };
}

export function shouldRefreshOnTabReselect(
  tick: string,
  tabIndex: number,
  refreshEnabled: boolean,
  canRefresh: boolean
): boolean {
  return resolveTabReselectDecision(tick, tabIndex, refreshEnabled, canRefresh).refresh;
}

export function isTabReselectRefreshSwitchOn(cfg: TabReselectRefreshSettings): boolean {
  return cfg.tapCurrentTabRefresh === true;
}
