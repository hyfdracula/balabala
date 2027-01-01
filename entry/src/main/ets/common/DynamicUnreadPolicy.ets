/**
 * 导航栏「动态」标签新动态角标纯逻辑策略与状态追踪引擎（零鸿蒙 SDK 依赖，支持 Node 秒级单测）：
 * - 统一管理三种显示模式（'off' 关闭[默认，保持原版导航栏行为] / 'count' 数字角标 / 'dot' 精简红点）与 99+ 上限格式化；
 * - 提供无 64 位精度丢失的动态 baseline ID 比较（兼容 B 站 18~19 位雪花动态 ID 字符串）；
 * - 统一解析 B 站 `/x/polymer/web-dynamic/v1/feed/all/update`、`/x/web-interface/dynamic/entrance` 与首次引导 `portal` 响应；
 * - 管理按账号隔离的基线推进、20 秒消红防回弹保护、轮询节流门控与进页一次性自动刷新信号。
 */

export type DockDynamicBadgeMode = 'off' | 'count' | 'dot';

export const DOCK_DYNAMIC_BADGE_OFF: DockDynamicBadgeMode = 'off';
export const DOCK_DYNAMIC_BADGE_COUNT: DockDynamicBadgeMode = 'count';
export const DOCK_DYNAMIC_BADGE_DOT: DockDynamicBadgeMode = 'dot';
export const DOCK_DYNAMIC_BADGE_DEFAULT: DockDynamicBadgeMode = DOCK_DYNAMIC_BADGE_OFF;

export const DYN_UNREAD_MAX_DISPLAY: number = 99;
export const DYN_UNREAD_POLL_MIN_INTERVAL_MS: number = 60000;
export const DYN_UNREAD_POLL_PERIOD_MS: number = 180000;
export const DYN_UNREAD_CLEAR_GUARD_MS: number = 20000;

export type DynamicUpdateApiSource = 'feed_all_update' | 'entrance' | 'portal_up_updates';

export interface DynamicBadgeRenderState {
  visible: boolean;
  dotOnly: boolean;
  text: string;
  numericCount: number;
  allowNumericTransition: boolean;
}

export interface DynamicUpdateParseResult {
  ok: boolean;
  count: number;
  hasRedDot: boolean;
  latestBaseline: string;
  source: DynamicUpdateApiSource;
}

export interface DynamicUnreadPollGate {
  loggedIn: boolean;
  mode: string;
  isDynamicTabActive: boolean;
  inFlight: boolean;
  appInBackground: boolean;
  playerRouteActive: boolean;
  nowMs: number;
  lastAttemptAt: number;
  clearGuardUntil: number;
  force: boolean;
  minIntervalMs?: number;
}

export interface DynamicUnreadSnapshot {
  accountTag: string;
  unreadCount: number;
  hasRedDot: boolean;
  savedBaseline: string;
  latestObservedBaseline: string;
  pendingAutoRefresh: boolean;
}

function asPlainObj(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== undefined && v !== null && typeof v === 'object' && !Array.isArray(v)) {
    return v as Record<string, Object>;
  }
  return null;
}

function asSafeInt(v: Object | undefined | null, fallback: number = 0): number {
  if (typeof v === 'number' && Number.isFinite(v)) {
    return Math.floor(v);
  }
  if (typeof v === 'string') {
    const trimmed: string = v.trim();
    if (trimmed !== '') {
      const n: number = Number(trimmed);
      if (Number.isFinite(n)) {
        return Math.floor(n);
      }
    }
  }
  return fallback;
}

function asCleanStr(v: Object | undefined | null): string {
  if (v === undefined || v === null) {
    return '';
  }
  return String(v).trim();
}

export function normalizeDockDynamicBadgeMode(raw: string): DockDynamicBadgeMode {
  const clean: string = raw.trim().toLowerCase();
  if (clean === DOCK_DYNAMIC_BADGE_COUNT) {
    return DOCK_DYNAMIC_BADGE_COUNT;
  }
  if (clean === DOCK_DYNAMIC_BADGE_DOT) {
    return DOCK_DYNAMIC_BADGE_DOT;
  }
  return DOCK_DYNAMIC_BADGE_OFF;
}

export function dockDynamicBadgeModeLabel(raw: string): string {
  const mode: DockDynamicBadgeMode = normalizeDockDynamicBadgeMode(raw);
  if (mode === DOCK_DYNAMIC_BADGE_COUNT) {
    return '数字角标';
  }
  if (mode === DOCK_DYNAMIC_BADGE_DOT) {
    return '精简红点';
  }
  return '关闭';
}

export function dockDynamicBadgeModeDesc(raw: string): string {
  const mode: DockDynamicBadgeMode = normalizeDockDynamicBadgeMode(raw);
  if (mode === DOCK_DYNAMIC_BADGE_COUNT) {
    return '登录后显示新动态条数（最多 99+），条数未知时显示红点，进入动态页清零';
  }
  if (mode === DOCK_DYNAMIC_BADGE_DOT) {
    return '登录后有新动态时只显示红点，进入动态页后清除';
  }
  return '登录后可在导航栏「动态」上显示更新条数或红点（默认关闭）';
}

export function formatDynamicUnreadBadgeText(count: number): string {
  if (!Number.isFinite(count) || count <= 0) {
    return '';
  }
  const safe: number = Math.floor(count);
  if (safe > DYN_UNREAD_MAX_DISPLAY) {
    return String(DYN_UNREAD_MAX_DISPLAY) + '+';
  }
  return String(safe);
}

/**
 * 计算导航栏动态标签角标的最终渲染态：
 * - 默认关闭（'off'）、当前处于动态页或无未读时隐藏；
 * - 数字模式且 1..99 允许启用 NumericTextTransition，99+ 严格关闭数字滚动避免非纯数字文本触发异常；
 * - 服务端仅下发 red_dot 无具体条数时，在数字模式下优雅降级为精简红点，不伪造虚假数字。
 */
export function resolveDynamicBadgeRenderState(
  rawMode: string,
  unreadCount: number,
  hasRedDot: boolean,
  isDynamicTabActive: boolean
): DynamicBadgeRenderState {
  const mode: DockDynamicBadgeMode = normalizeDockDynamicBadgeMode(rawMode);
  const safeCount: number = Number.isFinite(unreadCount) && unreadCount > 0 ? Math.floor(unreadCount) : 0;
  if (isDynamicTabActive || mode === DOCK_DYNAMIC_BADGE_OFF) {
    return {
      visible: false,
      dotOnly: false,
      text: '',
      numericCount: 0,
      allowNumericTransition: false
    };
  }
  if (safeCount <= 0 && !hasRedDot) {
    return {
      visible: false,
      dotOnly: false,
      text: '',
      numericCount: 0,
      allowNumericTransition: false
    };
  }
  if (mode === DOCK_DYNAMIC_BADGE_DOT || safeCount <= 0) {
    return {
      visible: true,
      dotOnly: true,
      text: '',
      numericCount: 0,
      allowNumericTransition: false
    };
  }
  return {
    visible: true,
    dotOnly: false,
    text: formatDynamicUnreadBadgeText(safeCount),
    numericCount: safeCount,
    allowNumericTransition: safeCount >= 1 && safeCount <= DYN_UNREAD_MAX_DISPLAY
  };
}

/** 规范化 B 站动态 update_baseline（仅保留合法非零动态 ID 字符串，拒绝 '0' 或空白） */
export function normalizeDynamicBaselineId(raw: string): string {
  const clean: string = raw.trim();
  if (clean === '' || clean === '0') {
    return '';
  }
  if (/^\d+$/.test(clean)) {
    const stripped: string = clean.replace(/^0+/, '');
    return stripped !== '' ? stripped : '';
  }
  return clean;
}

/**
 * 比较两个 B 站动态 ID / baseline 字符串的新旧大小（避免 18~19 位雪花 ID 转 JS Number 丢精度）：
 * 返回 1 表示 a > b，-1 表示 a < b，0 表示相等或无法比较。
 */
export function compareDynamicBaselineId(rawA: string, rawB: string): number {
  const a: string = normalizeDynamicBaselineId(rawA);
  const b: string = normalizeDynamicBaselineId(rawB);
  if (a === '' || b === '') {
    return 0;
  }
  if (a === b) {
    return 0;
  }
  const aNum: boolean = /^\d+$/.test(a);
  const bNum: boolean = /^\d+$/.test(b);
  if (aNum && bNum) {
    if (a.length !== b.length) {
      return a.length > b.length ? 1 : -1;
    }
    return a > b ? 1 : -1;
  }
  return a > b ? 1 : -1;
}

export function isNewerDynamicBaseline(candidate: string, current: string): boolean {
  const normCand: string = normalizeDynamicBaselineId(candidate);
  if (normCand === '') {
    return false;
  }
  const normCur: string = normalizeDynamicBaselineId(current);
  if (normCur === '') {
    return true;
  }
  return compareDynamicBaselineId(normCand, normCur) > 0;
}

/**
 * 解析 B 站动态未读数接口回包（兼容 feed/all/update 与 web-interface/dynamic/entrance）：
 * - 对 entrance 接口启用基线反陈旧校验：若服务端最新 dyn_id <= 本地已读基线，自动归零防幽灵红点。
 */
export function parseDynamicUpdateApiResult(
  raw: Record<string, Object> | null,
  savedBaseline: string,
  source: DynamicUpdateApiSource
): DynamicUpdateParseResult {
  if (raw === null) {
    return { ok: false, count: 0, hasRedDot: false, latestBaseline: '', source: source };
  }
  const data: Record<string, Object> | null = asPlainObj(raw['data']);
  if (data === null) {
    return { ok: false, count: 0, hasRedDot: false, latestBaseline: '', source: source };
  }

  const normSaved: string = normalizeDynamicBaselineId(savedBaseline);
  let latestBaseline: string = normalizeDynamicBaselineId(asCleanStr(data['update_baseline']));

  if (source === 'feed_all_update') {
    const parsedNum: number = asSafeInt(data['update_num'], -1);
    if (parsedNum < 0) {
      return { ok: false, count: 0, hasRedDot: false, latestBaseline: latestBaseline, source: source };
    }
    const rawNum: number = Math.max(0, parsedNum);
    if (latestBaseline !== '' && normSaved !== '' && compareDynamicBaselineId(latestBaseline, normSaved) <= 0) {
      return { ok: true, count: 0, hasRedDot: false, latestBaseline: latestBaseline, source: source };
    }
    return {
      ok: true,
      count: rawNum,
      hasRedDot: false,
      latestBaseline: latestBaseline,
      source: source
    };
  }

  // source === 'entrance'
  const updateInfo: Record<string, Object> | null = asPlainObj(data['update_info']);
  const updateItem: Record<string, Object> | null = updateInfo !== null ? asPlainObj(updateInfo['item']) : null;
  const infoType: string = updateInfo !== null ? asCleanStr(updateInfo['type']).toLowerCase() : '';
  const itemCount: number = updateItem !== null ? Math.max(0, asSafeInt(updateItem['count'], 0)) : 0;
  const topNum: number = Math.max(0, asSafeInt(data['update_num'], 0));
  const allNum: number = Math.max(0, asSafeInt(data['all_update_num'], 0));

  const dynBasicInfos = data['dyn_basic_infos'];
  if (latestBaseline === '' && Array.isArray(dynBasicInfos) && dynBasicInfos.length > 0) {
    for (let i = 0; i < dynBasicInfos.length; i++) {
      const infoObj: Record<string, Object> | null = asPlainObj(dynBasicInfos[i] as Object);
      if (infoObj === null) {
        continue;
      }
      const candId: string = normalizeDynamicBaselineId(asCleanStr(infoObj['dyn_id'] ?? infoObj['id_str']));
      if (candId !== '' && (latestBaseline === '' || compareDynamicBaselineId(candId, latestBaseline) > 0)) {
        latestBaseline = candId;
      }
    }
  }

  let resolvedCount: number = itemCount > 0 ? itemCount : (topNum > 0 ? topNum : allNum);
  let hasRedDot: boolean = resolvedCount === 0 && (infoType === 'red_dot' || infoType === 'icon');

  if (latestBaseline !== '' && normSaved !== '' && compareDynamicBaselineId(latestBaseline, normSaved) <= 0) {
    resolvedCount = 0;
    hasRedDot = false;
  }

  return {
    ok: true,
    count: resolvedCount,
    hasRedDot: hasRedDot,
    latestBaseline: latestBaseline,
    source: source
  };
}

/**
 * 首次开启尚无本地已读基线（savedBaseline 为空）且 entrance 返回 0 时的只读兜底解析器：
 * 统计 `/x/polymer/web-dynamic/v1/portal` 中 `up_list` 带有 `has_update === true` 的关注 UP 数量，
 * 一旦用户进入过动态页落盘真实 `update_baseline` 后即切换回 `feed/all/update` 精确计数，不再走此兜底。
 */
export function parseDynamicPortalUpdateFallback(raw: Record<string, Object> | null): DynamicUpdateParseResult {
  if (raw === null) {
    return { ok: false, count: 0, hasRedDot: false, latestBaseline: '', source: 'portal_up_updates' };
  }
  const data: Record<string, Object> | null = asPlainObj(raw['data']);
  if (data === null) {
    return { ok: false, count: 0, hasRedDot: false, latestBaseline: '', source: 'portal_up_updates' };
  }
  const upListRaw: Object | undefined = data['up_list'];
  let arr: Object | undefined = undefined;
  if (Array.isArray(upListRaw)) {
    arr = upListRaw;
  } else {
    const upObj: Record<string, Object> | null = asPlainObj(upListRaw);
    if (upObj !== null) {
      if (Array.isArray(upObj['items'])) {
        arr = upObj['items'];
      } else if (Array.isArray(upObj['list'])) {
        arr = upObj['list'];
      }
    }
  }
  if (!Array.isArray(arr)) {
    return { ok: true, count: 0, hasRedDot: false, latestBaseline: '', source: 'portal_up_updates' };
  }
  let updatedUps: number = 0;
  for (let i = 0; i < arr.length; i++) {
    const itemObj: Record<string, Object> | null = asPlainObj(arr[i] as Object);
    if (itemObj !== null && itemObj['has_update'] === true) {
      updatedUps += 1;
    }
  }
  return {
    ok: true,
    count: updatedUps,
    hasRedDot: false,
    latestBaseline: '',
    source: 'portal_up_updates'
  };
}

export function shouldPollDynamicUnread(gate: DynamicUnreadPollGate): boolean {
  if (!gate.loggedIn) {
    return false;
  }
  if (normalizeDockDynamicBadgeMode(gate.mode) === DOCK_DYNAMIC_BADGE_OFF) {
    return false;
  }
  if (gate.isDynamicTabActive || gate.inFlight || gate.appInBackground || gate.playerRouteActive) {
    return false;
  }
  if (!gate.force && gate.clearGuardUntil > 0 && gate.nowMs < gate.clearGuardUntil) {
    return false;
  }
  const minMs: number = (gate.minIntervalMs !== undefined && gate.minIntervalMs > 0)
    ? gate.minIntervalMs
    : DYN_UNREAD_POLL_MIN_INTERVAL_MS;
  if (!gate.force && gate.lastAttemptAt > 0 && (gate.nowMs - gate.lastAttemptAt) < minMs) {
    return false;
  }
  return true;
}

/**
 * 纯逻辑动态未读状态机（供运行期 DynamicUnreadCoordinator 持有并在 Node 单测中全路径校验）：
 * - 按账号指纹隔离基线与未读数，切换账号自动清空旧状态并拒绝旧账号在途回包；
 * - 进入动态页立即清零并启用 20s 消红防回弹保护，同时挂起一次性自动刷新标志供 DynamicTabPage 消费；
 * - 全部动态首屏回包后推进基线，确保后续查询严格只统计新产生的动态。
 */
export class DynamicUnreadStateTracker {
  private accountTag: string = '';
  private unreadCount: number = 0;
  private hasRedDot: boolean = false;
  private savedBaseline: string = '';
  private latestObservedBaseline: string = '';
  private clearGuardUntil: number = 0;
  private lastAttemptAt: number = 0;
  private pendingAutoRefresh: boolean = false;

  syncAccount(nextAccountTag: string, persistedBaseline: string): boolean {
    const cleanTag: string = nextAccountTag.trim();
    const cleanBase: string = normalizeDynamicBaselineId(persistedBaseline);
    if (this.accountTag === cleanTag) {
      if (this.savedBaseline === '' && cleanBase !== '') {
        this.savedBaseline = cleanBase;
      }
      return false;
    }
    this.accountTag = cleanTag;
    this.unreadCount = 0;
    this.hasRedDot = false;
    this.savedBaseline = cleanBase;
    this.latestObservedBaseline = '';
    this.clearGuardUntil = 0;
    this.lastAttemptAt = 0;
    this.pendingAutoRefresh = false;
    return true;
  }

  getSnapshot(): DynamicUnreadSnapshot {
    return {
      accountTag: this.accountTag,
      unreadCount: this.unreadCount,
      hasRedDot: this.hasRedDot,
      savedBaseline: this.savedBaseline,
      latestObservedBaseline: this.latestObservedBaseline,
      pendingAutoRefresh: this.pendingAutoRefresh
    };
  }

  getSavedBaseline(): string {
    return this.savedBaseline;
  }

  getLastAttemptAt(): number {
    return this.lastAttemptAt;
  }

  getClearGuardUntil(): number {
    return this.clearGuardUntil;
  }

  markAttempt(nowMs: number): void {
    this.lastAttemptAt = nowMs;
  }

  /**
   * 消费服务端轮询结果；若期间已切账号、处于动态页、或处于消红保护窗口则安全丢弃，返回是否需更新展示态。
   */
  applyPollResult(
    reqAccountTag: string,
    result: DynamicUpdateParseResult,
    isDynamicTabActive: boolean,
    nowMs: number
  ): boolean {
    if (!result.ok || reqAccountTag.trim() !== this.accountTag) {
      return false;
    }
    if (result.latestBaseline !== '' && isNewerDynamicBaseline(result.latestBaseline, this.latestObservedBaseline)) {
      this.latestObservedBaseline = result.latestBaseline;
    }
    if (isDynamicTabActive) {
      return this.clearDisplayedOnly();
    }
    if (this.clearGuardUntil > 0 && nowMs < this.clearGuardUntil) {
      return false;
    }
    if (
      result.latestBaseline !== '' &&
      this.savedBaseline !== '' &&
      compareDynamicBaselineId(result.latestBaseline, this.savedBaseline) <= 0
    ) {
      return this.clearDisplayedOnly();
    }
    // portal 返回更新作者人数，只能判定是否有更新，不可当成动态条数。
    const authorsOnly: boolean = result.source === 'portal_up_updates';
    const nextCount: number = authorsOnly ? 0 : Math.max(0, Math.floor(result.count));
    const nextDot: boolean = nextCount === 0 && (result.hasRedDot || (authorsOnly && result.count > 0));
    const changed: boolean = this.unreadCount !== nextCount || this.hasRedDot !== nextDot;
    this.unreadCount = nextCount;
    this.hasRedDot = nextDot;
    return changed;
  }

  /**
   * 进入动态页时调用（支持 ShellPage 与 DynamicTabPage 重复调用幂等）：
   * - 立即清零未读角标并设置 20 秒防回弹保护；
   * - 若进入前确有未读更新，置位 pendingAutoRefresh 并在存在更新基线提示时推进已读基线；
   * - 返回最新需落盘的基线字符串（无变化返回 ''）。
   */
  onEnterDynamicTab(nowMs: number): string {
    const hadUnread: boolean = this.unreadCount > 0 || this.hasRedDot;
    if (hadUnread) {
      this.pendingAutoRefresh = true;
    }
    this.unreadCount = 0;
    this.hasRedDot = false;
    this.clearGuardUntil = nowMs + DYN_UNREAD_CLEAR_GUARD_MS;
    if (this.latestObservedBaseline !== '' && isNewerDynamicBaseline(this.latestObservedBaseline, this.savedBaseline)) {
      this.savedBaseline = this.latestObservedBaseline;
      return this.savedBaseline;
    }
    return '';
  }

  consumePendingAutoRefresh(): boolean {
    if (!this.pendingAutoRefresh) {
      return false;
    }
    this.pendingAutoRefresh = false;
    return true;
  }

  /**
   * 动态页「全部关注」首屏加载/刷新完成后记录最新服务端基线：
   * 返回需要持久化写入 PrefsStore 的新基线字符串（若基线未前进则返回 ''）。
   */
  recordFeedTopBaseline(accountTag: string, rawBaseline: string, nowMs: number): string {
    if (accountTag.trim() !== this.accountTag) {
      return '';
    }
    this.unreadCount = 0;
    this.hasRedDot = false;
    this.pendingAutoRefresh = false;
    this.clearGuardUntil = Math.max(this.clearGuardUntil, nowMs + DYN_UNREAD_CLEAR_GUARD_MS);
    const norm: string = normalizeDynamicBaselineId(rawBaseline);
    if (norm === '') {
      return '';
    }
    if (isNewerDynamicBaseline(norm, this.latestObservedBaseline)) {
      this.latestObservedBaseline = norm;
    }
    if (isNewerDynamicBaseline(norm, this.savedBaseline)) {
      this.savedBaseline = norm;
      return norm;
    }
    return '';
  }

  clearDisplayedOnly(): boolean {
    const changed: boolean = this.unreadCount !== 0 || this.hasRedDot;
    this.unreadCount = 0;
    this.hasRedDot = false;
    return changed;
  }

  resetAll(): void {
    this.accountTag = '';
    this.unreadCount = 0;
    this.hasRedDot = false;
    this.savedBaseline = '';
    this.latestObservedBaseline = '';
    this.clearGuardUntil = 0;
    this.lastAttemptAt = 0;
    this.pendingAutoRefresh = false;
  }
}
