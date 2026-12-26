/**
 * 全站统一睡眠定时 / 自动停止播放纯逻辑规则引擎（零 HarmonyOS SDK 依赖，可直接由 Node 回归单测覆盖）：
 * - 统一管理点播、番剧、竖屏连刷（Story）、直播、应用内悬浮小窗与独立「听」音频的定时停止状态机；
 * - 倒计时以绝对系统时间戳（deadlineEpochMs）为唯一真相源，彻底杜绝 setInterval 步进累减在息屏/后台漂移问题；
 * - 直播场景自动剔除无意义的「播完当前」选项，所有自定义时长统一校验 1~1440 分钟。
 */

export const SLEEP_TIMER_OFF: number = 0;
export const SLEEP_TIMER_AFTER_CURRENT: number = -1;
export const SLEEP_TIMER_MIN_MINUTES: number = 1;
export const SLEEP_TIMER_MAX_MINUTES: number = 1440;
export const SLEEP_TIMER_EXTEND_MINUTES: number = 10;

export const SLEEP_TIMER_VOD_PRESETS: number[] = [0, -1, 15, 30, 45, 60, 90, 120];
export const SLEEP_TIMER_LIVE_PRESETS: number[] = [0, 15, 30, 45, 60, 90, 120];

export interface SleepExtendResult {
  modeMin: number;
  deadlineEpochMs: number;
  remainSec: number;
  addedMinutes: number;
}

/** 根据是否为直播场景返回可用定时预设（直播排除「播完当前」选项） */
export function resolveSleepPresets(isLive: boolean): number[] {
  return isLive ? SLEEP_TIMER_LIVE_PRESETS : SLEEP_TIMER_VOD_PRESETS;
}

/** 归一化定时模式值：0 关闭 / -1 播完当前（非直播） / 1..1440 分钟 */
export function normalizeSleepTimerMinutes(rawMin: number, isLive: boolean = false): number {
  if (!Number.isFinite(rawMin)) {
    return SLEEP_TIMER_OFF;
  }
  const intVal: number = Math.floor(rawMin);
  if (intVal === SLEEP_TIMER_AFTER_CURRENT) {
    return isLive ? SLEEP_TIMER_OFF : SLEEP_TIMER_AFTER_CURRENT;
  }
  if (intVal <= 0) {
    return SLEEP_TIMER_OFF;
  }
  return Math.max(SLEEP_TIMER_MIN_MINUTES, Math.min(SLEEP_TIMER_MAX_MINUTES, intVal));
}

/** 解析用户输入的自定义定时分钟数（严格 1~1440 整数，非法返回 -1） */
export function parseSleepCustomMinutes(raw: string): number {
  const clean: string = raw.trim();
  if (!/^\d+$/.test(clean)) {
    return -1;
  }
  const mins: number = parseInt(clean, 10);
  if (!Number.isFinite(mins) || mins < SLEEP_TIMER_MIN_MINUTES || mins > SLEEP_TIMER_MAX_MINUTES) {
    return -1;
  }
  return mins;
}

/** 步进调整自定义时长输入框草稿（-15 / +15，统一钳位在 1~1440 分钟） */
export function adjustSleepDraftMinutes(raw: string, delta: number, fallback: number = 45): number {
  const parsed: number = parseInt(raw.trim(), 10);
  const safeFallback: number = Math.max(SLEEP_TIMER_MIN_MINUTES, Math.min(SLEEP_TIMER_MAX_MINUTES, Math.floor(fallback)));
  const base: number = Number.isFinite(parsed) && parsed > 0 ? parsed : safeFallback;
  const step: number = Number.isFinite(delta) ? Math.trunc(delta) : 0;
  return Math.max(SLEEP_TIMER_MIN_MINUTES, Math.min(SLEEP_TIMER_MAX_MINUTES, base + step));
}

/** 判断当前倒计时分钟数是否属于非预设自定义时长 */
export function isCustomSleepMinutes(modeMin: number, isLive: boolean = false): boolean {
  if (!Number.isFinite(modeMin) || modeMin <= 0) {
    return false;
  }
  return resolveSleepPresets(isLive).indexOf(modeMin) < 0;
}

/** 基于当前系统毫秒时间戳计算定时到期截止时间（绝对时间戳，防后台节流漂移） */
export function computeSleepDeadlineMs(minutes: number, nowMs: number): number {
  const safeMin: number = normalizeSleepTimerMinutes(minutes, true);
  if (safeMin <= 0 || !Number.isFinite(nowMs) || nowMs < 0) {
    return 0;
  }
  return Math.floor(nowMs) + safeMin * 60000;
}

/** 基于绝对到期时间戳计算剩余秒数（向上取整，到期或无效返回 0） */
export function computeSleepRemainSec(deadlineEpochMs: number, nowMs: number): number {
  if (!Number.isFinite(deadlineEpochMs) || !Number.isFinite(nowMs) || deadlineEpochMs <= 0) {
    return 0;
  }
  const diffMs: number = deadlineEpochMs - nowMs;
  if (diffMs <= 0) {
    return 0;
  }
  return Math.ceil(diffMs / 1000);
}

/** 判断绝对到期时间是否已到达（含息屏唤醒或后台时间跃迁场景） */
export function hasSleepDeadlineExpired(modeMin: number, deadlineEpochMs: number, nowMs: number): boolean {
  if (!Number.isFinite(modeMin) || modeMin <= 0) {
    return false;
  }
  if (!Number.isFinite(deadlineEpochMs) || deadlineEpochMs <= 0 || !Number.isFinite(nowMs)) {
    return false;
  }
  return nowMs >= deadlineEpochMs;
}

/** 在当前倒计时基础上延长指定分钟数（总剩余时间不超过 1440 分钟；未开启时直接按延长时长开启） */
export function computeExtendedSleepState(
  modeMin: number,
  deadlineEpochMs: number,
  addMinutes: number,
  nowMs: number
): SleepExtendResult {
  const safeAdd: number = Math.max(
    SLEEP_TIMER_MIN_MINUTES,
    Math.min(SLEEP_TIMER_MAX_MINUTES, Number.isFinite(addMinutes) ? Math.floor(addMinutes) : SLEEP_TIMER_EXTEND_MINUTES)
  );
  const safeNow: number = Number.isFinite(nowMs) && nowMs > 0 ? Math.floor(nowMs) : 0;
  const maxDeadline: number = safeNow + SLEEP_TIMER_MAX_MINUTES * 60000;
  const hasActiveCountdown: boolean = Number.isFinite(modeMin) && modeMin > 0 &&
    Number.isFinite(deadlineEpochMs) && deadlineEpochMs > safeNow;
  const baseDeadline: number = hasActiveCountdown ? Math.floor(deadlineEpochMs) : safeNow;
  const nextDeadline: number = Math.min(maxDeadline, baseDeadline + safeAdd * 60000);
  const remainSec: number = computeSleepRemainSec(nextDeadline, safeNow);
  const nextModeMin: number = Math.max(
    SLEEP_TIMER_MIN_MINUTES,
    Math.min(SLEEP_TIMER_MAX_MINUTES, Math.ceil(remainSec / 60))
  );
  const actualAddedMin: number = Math.max(0, Math.round((nextDeadline - baseDeadline) / 60000));
  return {
    modeMin: nextModeMin,
    deadlineEpochMs: nextDeadline,
    remainSec: remainSec,
    addedMinutes: actualAddedMin
  };
}

/** 判断视频/曲目播完回调是否应被「播完当前后停止」模式拦截（直播始终返回 false） */
export function shouldConsumeAfterCurrentStop(modeMin: number, isLive: boolean): boolean {
  return !isLive && modeMin === SLEEP_TIMER_AFTER_CURRENT;
}

/** 格式化剩余倒计时（<1 小时 mm:ss，>=1 小时 h:mm:ss） */
export function formatSleepCountdown(remainSec: number): string {
  const safeSec: number = Number.isFinite(remainSec) && remainSec > 0 ? Math.floor(remainSec) : 0;
  const h: number = Math.floor(safeSec / 3600);
  const m: number = Math.floor((safeSec % 3600) / 60);
  const s: number = safeSec % 60;
  const p2 = (n: number): string => n < 10 ? ('0' + String(n)) : String(n);
  if (h > 0) {
    return String(h) + ':' + p2(m) + ':' + p2(s);
  }
  return p2(m) + ':' + p2(s);
}

/** 预设芯片文案 */
export function sleepPresetLabel(min: number, isAudio: boolean = false): string {
  if (min === SLEEP_TIMER_OFF) {
    return '不开启';
  }
  if (min === SLEEP_TIMER_AFTER_CURRENT) {
    return isAudio ? '播完本曲' : '播完当前';
  }
  return String(min) + ' 分钟';
}

/** 顶栏/磁贴/悬浮小窗的紧凑状态徽标文案（关闭返回空串） */
export function formatSleepBadgeText(modeMin: number, remainSec: number, isAudio: boolean = false): string {
  if (modeMin === SLEEP_TIMER_AFTER_CURRENT) {
    return isAudio ? '播完本曲' : '播完即停';
  }
  if (modeMin > 0 && remainSec > 0) {
    return formatSleepCountdown(remainSec);
  }
  return '';
}

/** 设置页与详情卡片的可读状态摘要 */
export function formatSleepStatusSummary(modeMin: number, remainSec: number, isAudio: boolean = false): string {
  if (modeMin === SLEEP_TIMER_AFTER_CURRENT) {
    return isAudio ? '播完当前曲目后停止' : '播完当前视频后停止';
  }
  if (modeMin > 0 && remainSec > 0) {
    return '剩余 ' + formatSleepCountdown(remainSec) + ' 后停止';
  }
  return '未开启';
}

/** 设定定时后的轻提示文案 */
export function formatSleepSetToast(modeMin: number, isAudio: boolean = false): string {
  if (modeMin === SLEEP_TIMER_OFF) {
    return '已关闭定时停止';
  }
  if (modeMin === SLEEP_TIMER_AFTER_CURRENT) {
    return isAudio ? '定时停止：播完当前曲目后自动暂停' : '定时停止：播完当前视频后自动暂停';
  }
  return '已设定 ' + String(modeMin) + ' 分钟后自动停止播放';
}
