/**
 * 全局「恢复默认设置」纯逻辑引擎（零 HarmonyOS SDK 依赖，支持 Node 单测）：
 * - 以 `defaultAppSettings()` 作为单一真相源构建重置后的配置对象，确保未来新增的任何偏好字段自动受覆盖；
 * - 默认开启两项安全保留选项：
 *   1. `keepPersonalRules`：保留个人黑白名单、各区屏蔽词、自定义首页筛选方案与 UP 备注，仍重置全部过滤开关与阈值；
 *   2. `keepCredentials`：保留已配置的 WebDAV 凭据、AI / 语音转写 API Key、微信 AppID 与空降助手私人 ID；
 * - 实时计算当前配置偏离出厂默认值的项数与分域明细，过滤内部迁移标记与兼容派生镜像键，避免计数虚高。
 */
import {
  AppSettings,
  BlockedUpEntry,
  HomeFilterProfile
} from './PrefsStore';
import { normalizeHomeFilterProfiles } from '../filter/HomeFilterProfileRules';
import { classifyPrefsFieldDomain, PrefsDomain } from './PrefsDomains';

export interface PrefsResetOptions {
  keepPersonalRules: boolean;
  keepCredentials: boolean;
}

export interface PrefsResetSummary {
  totalModified: number;
  appearanceModified: number;
  playbackModified: number;
  danmakuModified: number;
  filterModified: number;
  generalModified: number;
  preservedRuleEntries: number;
  hasPreservedCredentials: boolean;
  hasCustomAppIcon: boolean;
  hasExternalRuleItems: boolean;
}

/** 内部迁移标记与兼容派生镜像键：仅在汇总计数时跳过避免重复计数，重置时仍由 defaultAppSettings() 全量覆写 */
const IGNORED_COUNT_KEYS: Set<string> = new Set<string>([
  'hdsOn',
  'homeColumns',
  'defaultQuality',
  'reduceMotion',
  'autoStoryForPortraitVideo',
  'topBarGlassMask',
  'topBarGlassMaskMigratedV2',
  'autoRotatePlayerMigratedV2',
  'storyQualityMigratedV2',
  'videoCodecAutoMigratedV2',
  'dockCustomVersion',
  'dockSearchPos',
  'dockStoryPos',
  'dockSlotOrder',
  'exitConfirmDialog',
  'dynSwipeDirectSwitch',
  'speedLockPillAutoHide',
  'savedAspectRatio',
  'playerBottomDualColumn'
]);

export function defaultPrefsResetOptions(): PrefsResetOptions {
  return {
    keepPersonalRules: true,
    keepCredentials: true
  };
}

export function normalizePrefsResetOptions(raw?: PrefsResetOptions): PrefsResetOptions {
  if (raw === undefined || raw === null) {
    return defaultPrefsResetOptions();
  }
  return {
    keepPersonalRules: raw.keepPersonalRules !== false,
    keepCredentials: raw.keepCredentials !== false
  };
}

function cloneUpEntryList(src: BlockedUpEntry[]): BlockedUpEntry[] {
  const out: BlockedUpEntry[] = [];
  for (let i = 0; i < src.length; i++) {
    const item: BlockedUpEntry = src[i];
    if (item === null || item === undefined) {
      continue;
    }
    const copy: BlockedUpEntry = {
      mid: item.mid,
      name: item.name
    };
    if (item.blockedAt !== undefined && item.blockedAt > 0) {
      copy.blockedAt = item.blockedAt;
    }
    if (item.note !== undefined && item.note !== '') {
      copy.note = item.note;
    }
    out.push(copy);
  }
  return out;
}

function cloneFilterProfiles(src: HomeFilterProfile[]): HomeFilterProfile[] {
  return normalizeHomeFilterProfiles(src as Object);
}

function cloneStringRecord(src: Record<string, string>): Record<string, string> {
  const out: Record<string, string> = {};
  const ks: string[] = Object.keys(src);
  for (let i = 0; i < ks.length; i++) {
    const k: string = ks[i];
    const v: string = src[k];
    if (typeof v === 'string' && v.trim() !== '') {
      out[k] = v;
    }
  }
  return out;
}

function valuesEqual(a: Object | undefined | null, b: Object | undefined | null): boolean {
  if (a === b) {
    return true;
  }
  if (a === undefined || a === null || b === undefined || b === null) {
    return false;
  }
  if (typeof a !== 'object' || typeof b !== 'object') {
    return false;
  }
  try {
    return JSON.stringify(a) === JSON.stringify(b);
  } catch (_e) {
    return false;
  }
}

/**
 * 基于 `defaultAppSettings()` 构建重置后的配置对象：
 * - 除用户显式保留的个人规则列表或密钥配置外，其余全部字段（含未来新增偏好）一律恢复出厂默认值；
 * - 绝不修改传入的 `current` 或 `defaults` 实例。
 */
export function buildResetAppSettings(
  current: AppSettings,
  defaults: AppSettings,
  options?: PrefsResetOptions
): AppSettings {
  const opts: PrefsResetOptions = normalizePrefsResetOptions(options);
  const next: AppSettings = JSON.parse(JSON.stringify(defaults)) as AppSettings;

  if (opts.keepPersonalRules) {
    next.upRemarks = cloneStringRecord(current.upRemarks);
    next.homeFilter.blockedKeywords = current.homeFilter.blockedKeywords.slice();
    next.homeFilter.blockedUps = cloneUpEntryList(current.homeFilter.blockedUps);
    next.homeFilter.whitelistUps = cloneUpEntryList(current.homeFilter.whitelistUps);
    next.homeFilter.savedProfiles = cloneFilterProfiles(current.homeFilter.savedProfiles);
    next.dynBlockedKeywords = current.dynBlockedKeywords.slice();
    next.replyBlockedKeywords = current.replyBlockedKeywords.slice();
    next.dafeiyuWords = current.dafeiyuWords.slice();
    next.dafeiyuNames = current.dafeiyuNames.slice();
    next.danmakuBlockedWords = current.danmakuBlockedWords.slice();
    next.danmakuBlockedHashes = current.danmakuBlockedHashes.slice();
  }

  if (opts.keepCredentials) {
    next.webDavUrl = current.webDavUrl;
    next.webDavRemoteDir = current.webDavRemoteDir;
    next.webDavUser = current.webDavUser;
    next.webDavPass = current.webDavPass;
    next.webDavFileName = current.webDavFileName;
    next.webDavLastSyncAt = current.webDavLastSyncAt;
    next.webDavBackupApiKeys = current.webDavBackupApiKeys;
    next.webDavAutoSync = current.webDavAutoSync;
    next.webDavPullOnStartup = current.webDavPullOnStartup;

    next.aiProvider = current.aiProvider;
    next.aiBaseUrl = current.aiBaseUrl;
    next.aiModel = current.aiModel;
    next.aiApiKey = current.aiApiKey;

    next.asrProvider = current.asrProvider;
    next.asrBaseUrl = current.asrBaseUrl;
    next.asrModel = current.asrModel;
    next.asrApiKey = current.asrApiKey;

    next.wechatShareAppId = current.wechatShareAppId;
    next.sponsorUserId = current.sponsorUserId;
  }

  return next;
}

export function countPersonalRuleEntries(
  cfg: AppSettings,
  externalBlockedMidsCount: number = 0,
  externalBlockedKeywordsCount: number = 0
): number {
  let count: number = 0;
  const remarkKeys: string[] = Object.keys(cfg.upRemarks);
  for (let i = 0; i < remarkKeys.length; i++) {
    const v: string = cfg.upRemarks[remarkKeys[i]];
    if (typeof v === 'string' && v.trim() !== '') {
      count += 1;
    }
  }
  count += cfg.homeFilter.blockedKeywords.length;
  count += cfg.homeFilter.blockedUps.length;
  count += cfg.homeFilter.whitelistUps.length;
  count += cfg.homeFilter.savedProfiles.length;
  count += cfg.dynBlockedKeywords.length;
  count += cfg.replyBlockedKeywords.length;
  count += cfg.dafeiyuWords.length;
  count += cfg.dafeiyuNames.length;
  count += cfg.danmakuBlockedWords.length;
  count += cfg.danmakuBlockedHashes.length;
  if (Number.isFinite(externalBlockedMidsCount) && externalBlockedMidsCount > 0) {
    count += Math.floor(externalBlockedMidsCount);
  }
  if (Number.isFinite(externalBlockedKeywordsCount) && externalBlockedKeywordsCount > 0) {
    count += Math.floor(externalBlockedKeywordsCount);
  }
  return count;
}

export function hasConfiguredResetCredentials(cfg: AppSettings): boolean {
  return cfg.webDavUrl.trim() !== '' ||
    cfg.webDavUser.trim() !== '' ||
    cfg.webDavPass.trim() !== '' ||
    cfg.aiApiKey.trim() !== '' ||
    cfg.asrApiKey.trim() !== '' ||
    cfg.wechatShareAppId.trim() !== '' ||
    cfg.sponsorUserId.trim() !== '';
}

function classifyResetDisplayBucket(fieldName: string): PrefsDomain {
  if (fieldName === 'upRemarks' || fieldName === 'remarkReplaceName') {
    return 'filter';
  }
  return classifyPrefsFieldDomain(fieldName);
}

export function summarizeResetImpact(
  current: AppSettings,
  defaults: AppSettings,
  options?: PrefsResetOptions,
  externalBlockedMidsCount: number = 0,
  externalBlockedKeywordsCount: number = 0
): PrefsResetSummary {
  const opts: PrefsResetOptions = normalizePrefsResetOptions(options);
  const target: AppSettings = buildResetAppSettings(current, defaults, opts);
  const curRec: Record<string, Object> = current as Object as Record<string, Object>;
  const targetRec: Record<string, Object> = target as Object as Record<string, Object>;
  const keys: string[] = Object.keys(targetRec);

  let totalModified: number = 0;
  let appearanceModified: number = 0;
  let playbackModified: number = 0;
  let danmakuModified: number = 0;
  let filterModified: number = 0;
  let generalModified: number = 0;

  for (let i = 0; i < keys.length; i++) {
    const k: string = keys[i];
    if (IGNORED_COUNT_KEYS.has(k)) {
      continue;
    }
    if (valuesEqual(curRec[k], targetRec[k])) {
      continue;
    }
    totalModified += 1;
    const bucket: PrefsDomain = classifyResetDisplayBucket(k);
    if (bucket === 'appearance') {
      appearanceModified += 1;
    } else if (bucket === 'playback') {
      playbackModified += 1;
    } else if (bucket === 'danmaku') {
      danmakuModified += 1;
    } else if (bucket === 'filter') {
      filterModified += 1;
    } else {
      generalModified += 1;
    }
  }

  const extMids: number = Number.isFinite(externalBlockedMidsCount) && externalBlockedMidsCount > 0
    ? Math.floor(externalBlockedMidsCount)
    : 0;
  const extKws: number = Number.isFinite(externalBlockedKeywordsCount) && externalBlockedKeywordsCount > 0
    ? Math.floor(externalBlockedKeywordsCount)
    : 0;
  const hasExternalRuleItems: boolean = extMids > 0 || extKws > 0;

  return {
    totalModified: totalModified,
    appearanceModified: appearanceModified,
    playbackModified: playbackModified,
    danmakuModified: danmakuModified,
    filterModified: filterModified,
    generalModified: generalModified,
    preservedRuleEntries: countPersonalRuleEntries(current, extMids, extKws),
    hasPreservedCredentials: hasConfiguredResetCredentials(current),
    hasCustomAppIcon: current.appIcon.trim() !== '',
    hasExternalRuleItems: hasExternalRuleItems
  };
}

export function formatResetModifiedBadge(modifiedCount: number): string {
  if (!Number.isFinite(modifiedCount) || modifiedCount <= 0) {
    return '已默认';
  }
  return '已调 ' + String(Math.floor(modifiedCount)) + ' 项';
}

export function formatResetCategoryBreakdown(summary: PrefsResetSummary): string {
  const parts: string[] = [];
  if (summary.appearanceModified > 0) {
    parts.push('外观 ' + String(summary.appearanceModified) + ' 项');
  }
  if (summary.playbackModified > 0) {
    parts.push('播放与手势 ' + String(summary.playbackModified) + ' 项');
  }
  if (summary.danmakuModified > 0) {
    parts.push('弹幕 ' + String(summary.danmakuModified) + ' 项');
  }
  if (summary.filterModified > 0) {
    parts.push('过滤 ' + String(summary.filterModified) + ' 项');
  }
  if (summary.generalModified > 0) {
    parts.push('通用 ' + String(summary.generalModified) + ' 项');
  }
  return parts.join(' · ');
}

export function formatResetResultToast(
  summary: PrefsResetSummary,
  options: PrefsResetOptions,
  iconResetFailed: boolean
): string {
  const opts: PrefsResetOptions = normalizePrefsResetOptions(options);
  let base: string = '已恢复默认设置';
  if (opts.keepPersonalRules && opts.keepCredentials) {
    base = '已恢复默认设置（已保留屏蔽规则与密钥配置）';
  } else if (opts.keepPersonalRules && !opts.keepCredentials) {
    base = '已恢复默认设置并清空密钥配置（已保留屏蔽规则）';
  } else if (!opts.keepPersonalRules && opts.keepCredentials) {
    base = '已恢复默认设置并清空本地规则（已保留密钥配置）';
  } else {
    base = '已恢复全部默认设置并清空本地规则与密钥';
  }
  if (iconResetFailed && summary.hasCustomAppIcon) {
    return base + '；桌面图标受系统主题限制未重置';
  }
  return base;
}
