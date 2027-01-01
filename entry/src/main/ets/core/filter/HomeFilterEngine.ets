import { hasCommercialUrlInText } from '../../common/CommentLinkHelper';
import { CommentItem, DynamicFeedItem, SearchArticleItem, VideoCardItem } from '../../common/Types';
import {
  AppSettings,
  BlockedUpEntry,
  HomeFilterConfig,
  HomeFilterProfile,
  PrefsStore,
  defaultHomeFilterConfig
} from '../storage/PrefsStore';
import {
  AiCommentGuard,
  AiScoreResult,
  AvatarBonusResult,
  CommentFilterStats,
  CommentHitUser
} from './AiCommentGuard';
import { DafeiyuMatchResult, DafeiyuRuleEngine } from './DafeiyuRuleEngine';
import {
  DYN_LOTTERY_FILTER_OFF,
  DynLotteryFilterMode,
  normalizeDynLotteryFilterMode,
  shouldFilterDynamicByLotteryMode
} from './DynamicLotteryRules';
import {
  SyncedHomeFilterProfilesResult,
  buildDuplicatedProfileName,
  cloneHomeFilterProfile,
  cloneHomeFilterProfiles,
  homeFilterTierLabel,
  normalizeHomeFilterProfile,
  normalizeHomeFilterTier,
  normalizeProfileStringList,
  syncActiveHomeFilterProfileInList
} from './HomeFilterProfileRules';

export interface CommentFilterOutcome {
  items: CommentItem[];
  stats: CommentFilterStats;
}

export const COMMON_BILI_ZONES: string[] = [
  '科技', '数码', '游戏', '知识', '动画', '番剧', '音乐', '鬼畜',
  '美食', '生活', '影视', '娱乐', '汽车', '运动', '时尚', '舞蹈', '动物圈', '资讯'
];

export type VideoFilterScope = 'rcmd' | 'hot' | 'rank' | 'related' | 'search' | 'zone';

/**
 * 判断文本是否命中规则（同时支持普通大小写不敏感子串与 `/regex/flags` 正则表达式）。
 */
export function matchFilterPattern(text: string, rawPattern: string): boolean {
  const pat: string = rawPattern.trim();
  if (pat === '' || text === '') {
    return false;
  }
  if (pat.startsWith('/') && pat.length >= 2) {
    const lastSlash: number = pat.lastIndexOf('/');
    if (lastSlash > 0) {
      const expr: string = pat.substring(1, lastSlash);
      const flags: string = pat.substring(lastSlash + 1);
      if (expr !== '') {
        try {
          const safeFlags: string = flags === '' ? 'i' : flags;
          const re: RegExp = new RegExp(expr, safeFlags);
          return re.test(text);
        } catch (_e) {
          // 非法正则时优雅回退子串匹配
        }
      }
    }
  }
  return text.toLowerCase().indexOf(pat.toLowerCase()) >= 0;
}

export function matchAnyPattern(text: string, patterns: string[]): boolean {
  if (text === '' || patterns.length === 0) {
    return false;
  }
  for (let i = 0; i < patterns.length; i++) {
    if (matchFilterPattern(text, patterns[i])) {
      return true;
    }
  }
  return false;
}

/** 判断视频标签列表中是否存在任一命中规则的标签（支持普通子串与 /正则/） */
export function matchAnyVideoTag(tags: string[], patterns: string[]): boolean {
  if (!Array.isArray(tags) || tags.length === 0 || patterns.length === 0) {
    return false;
  }
  for (let i = 0; i < tags.length; i++) {
    if (matchAnyPattern(tags[i], patterns)) {
      return true;
    }
  }
  return false;
}

/**
 * 判断动态条目是否属于「直播通知 / 直播卡片」：
 * - 命中 B 站自动推送的开播通知（DYNAMIC_TYPE_LIVE_RCMD）、直播间动态（DYNAMIC_TYPE_LIVE）或直接携带 liveRoomId 的动态卡片；
 * - 不误伤手动转发直播间的评论型转发动态（DYNAMIC_TYPE_FORWARD 外层无 liveRoomId）以及预约/抽奖动态（ADDITIONAL_TYPE_RESERVE）。
 */
export function isLiveNotificationDynamic(item: DynamicFeedItem): boolean {
  return item.type === 'DYNAMIC_TYPE_LIVE_RCMD' ||
    item.type === 'DYNAMIC_TYPE_LIVE' ||
    (item.liveRoomId ?? 0) > 0;
}

const SOFT_AD_KOULING_CUE_RE: RegExp =
  /(?:copy|复制|復制|fu至|长按|手淘|淘宝|桃宝|某宝|淘口令|下单|下蛋|领券|领劵|优惠券|神券|天猫|拼多多|拼夕夕|京东)/i;
const SOFT_AD_KOULING_CURRENCY_RE: RegExp =
  /[\uFFE5\u00A5\u20A4\u20B4\u00A2\u20AC\u20B3$][ \t]*(?:[A-Z]{2}\d{3,4}[ \t]+)?(?!BV1[0-9A-Za-z]{9})(?=[A-Za-z0-9]{10,12}(?![A-Za-z0-9]))(?=[A-Za-z0-9]*[A-Za-z])(?=[A-Za-z0-9]*\d)[A-Za-z0-9]{10,12}[ \t]*[\uFFE5\u00A5\u20A4\u20B4\u00A2\u20AC\u20B3$]/;
const SOFT_AD_KOULING_TAGGED_RE: RegExp =
  /(?:^|[^A-Za-z0-9])[A-Z]{2}\d{3,4}[ \t]+(?!BV1[0-9A-Za-z]{9})(?=[A-Za-z0-9]{10,12}(?![A-Za-z0-9]))(?=[A-Za-z0-9]*[A-Za-z])(?=[A-Za-z0-9]*\d)[A-Za-z0-9]{10,12}(?![A-Za-z0-9])/;
const SOFT_AD_KOULING_SLASH_RE: RegExp =
  /[(（][ \t]*(?:[A-Z]{2}\d{3,4}[ \t]+)?(?!BV1[0-9A-Za-z]{9})(?=[A-Za-z0-9]{10,12}(?![A-Za-z0-9]))(?=[A-Za-z0-9]*[A-Za-z])(?=[A-Za-z0-9]*\d)[A-Za-z0-9]{10,12}[ \t]*[(（)）](?::\/\/|\/)/;
const SOFT_AD_TAKEOUT_PLAT_RE: RegExp =
  /(?:美[团団]|淘宝|桃宝|手淘|闪购|饿了[么吗]|京东外卖|外卖)/;
const SOFT_AD_TAKEOUT_SEARCH_CODE_RE: RegExp =
  /(?:搜|嗖|搜索|输|输入)[\s:：\u201C\u201D\u2018\u2019"'「」【】\-—·]*\d{5,8}(?!\d)/;
const SOFT_AD_TAKEOUT_PROMO_RE: RegExp =
  /(?:嗖|闪购|外卖|密令|口令|神券|大额券|领券|领劵|优惠券|红包|满减|津贴|\d{2,3}\s*[-—减]\s*\d{1,3})/;
const SOFT_AD_SECRET_WORD_NEAR_CODE_RE: RegExp =
  /(?:^|[^\d])\d{5,8}[^\d\n]{0,8}(?:密令|口令)|(?:密令|口令)[^\d\n]{0,8}\d{5,8}(?:$|[^\d])/;
const SOFT_AD_VOUCHER_CUE_RE: RegExp =
  /(?:神券|大额券|领券|领劵|优惠券|外卖|闪购|美[团団]|饿了[么吗]|淘宝|桃宝|红包|满减|津贴|\d{2,3}\s*[-—减]\s*\d{1,3})/;
const SOFT_AD_AFFILIATE_URL_RE: RegExp =
  /(?:https?:\/\/)?(?:m\.tb\.cn\/|s\.click\.taobao\.com\/|uland\.taobao\.com\/|union-click\.jd\.com\/|u\.jd\.com\/|p\.pinduoduo\.com\/|equity\.tmall\.com\/)/i;

/**
 * 高置信离线软广/口令/密令检测（默认由独立开关控制，零误伤正常讨论）：
 * 1. 淘口令复合特征（货币符号口令、双字母编号口令或带 `://` / `)/` 尾缀口令 + 复制/手淘/桃宝/下单等动作词，严格排除 BV 号）；
 * 2. 外卖/闪购密令复合特征（美团/美団/淘宝/闪购/外卖 + 搜/嗖 + 5~8 位数字密令，或 5~8 位数字紧邻「密令/口令」+ 神券/满减/外卖词）；
 * 3. 纯文本电商联盟短链与 B 站商业推广短链。
 */
export function isSoftAdText(rawText: string): boolean {
  const text: string = rawText.trim();
  if (text.length < 8) {
    return false;
  }
  if (hasCommercialUrlInText(text) || SOFT_AD_AFFILIATE_URL_RE.test(text)) {
    return true;
  }
  if (SOFT_AD_KOULING_CUE_RE.test(text) &&
    (SOFT_AD_KOULING_CURRENCY_RE.test(text) ||
      SOFT_AD_KOULING_TAGGED_RE.test(text) ||
      SOFT_AD_KOULING_SLASH_RE.test(text))) {
    return true;
  }
  if (SOFT_AD_TAKEOUT_PLAT_RE.test(text) &&
    SOFT_AD_TAKEOUT_SEARCH_CODE_RE.test(text) &&
    SOFT_AD_TAKEOUT_PROMO_RE.test(text)) {
    return true;
  }
  if (SOFT_AD_SECRET_WORD_NEAR_CODE_RE.test(text) && SOFT_AD_VOUCHER_CUE_RE.test(text)) {
    return true;
  }
  return false;
}

/**
 * 解析「屏蔽 UP（UID 或昵称）」输入文本：
 * - 支持纯数字 UID（如 `123456`）与带前缀写法（如 `UID:123456`、`UID 123456`、`uid：123456`）；
 * - 非纯 UID 文本按昵称条目存储（`mid: 0`），并在视频/动态/评论区全量生效。
 */
export function parseBlockedUpInput(raw: string): BlockedUpEntry | null {
  const val: string = raw.trim();
  if (val === '') {
    return null;
  }
  const uidMatch: RegExpMatchArray | null = val.match(/^(?:uid[\s:：\uFF1A]*)?(\d+)$/i);
  if (uidMatch !== null && uidMatch[1] !== '') {
    const parsedMid: number = Number(uidMatch[1]);
    if (Number.isSafeInteger(parsedMid) && parsedMid > 0) {
      return { mid: Math.floor(parsedMid), name: '' };
    }
  }
  return { mid: 0, name: val };
}

/** 计算动态流过滤规则签名（供动态页感知筛选设置变更后清缓存并重载） */
export function computeDynamicFilterSignature(cfg: AppSettings): string {
  const blockedSig: string[] = [];
  for (let i = 0; i < cfg.homeFilter.blockedUps.length; i++) {
    const b: BlockedUpEntry = cfg.homeFilter.blockedUps[i];
    blockedSig.push(String(b.mid) + ':' + (b.name ?? '').trim().toLowerCase());
  }
  return (cfg.blockGoodsDyn ? '1' : '0') + '|' +
    (cfg.blockSoftAdDyn ? '1' : '0') + '|' +
    (cfg.blockChargeDyn ? '1' : '0') + '|' +
    (cfg.blockDynVideo ? '1' : '0') + '|' +
    (cfg.blockDynLive ? '1' : '0') + '|' +
    normalizeDynLotteryFilterMode(cfg.dynLotteryFilterMode) + '|' +
    cfg.dynBlockedKeywords.join('\u0001') + '|' +
    blockedSig.join('\u0002') + '|' +
    String(cfg.homeFilter.whitelistUps.length);
}

/**
 * 全局统一内容屏蔽与筛选引擎（全面对齐 PiliNara）：
 * - 统一作用于首页推荐 / 热门 / 排行榜 / 相关推荐 / 搜索结果 / 动态流 / 评论区（含楼中楼）；
 * - 支持质量档位预设（淘沙/严选/轻度）、播放数/赞率/时长/时间窗、正则表达式屏蔽、充电专属屏蔽；
 * - 支持本地无限 UP 黑名单、共享 UP 白名单（UserWhitelist）、已关注 UP 豁免、UP 本人/点赞/回复评论豁免。
 */
export class HomeFilterEngine {
  static createDefaultFilter(): HomeFilterConfig {
    return defaultHomeFilterConfig();
  }

  static applyTierPreset(cfg: HomeFilterConfig, tier: string): HomeFilterConfig {
    const next: HomeFilterConfig = HomeFilterEngine.cloneConfig(cfg);
    next.presetTier = tier;
    if (tier === 'off') {
      next.minViews = 0;
      next.minLikeRatePct = 0;
    } else if (tier === 'light') {
      next.minViews = 500;
      next.minLikeRatePct = 1;
    } else if (tier === 'sift') {
      // 淘沙档位：≥1000 播放且 ≥2% 赞率
      next.minViews = 1000;
      next.minLikeRatePct = 2;
    } else if (tier === 'strict') {
      // 严选档位：≥1万 播放且 ≥4% 赞率
      next.minViews = 10000;
      next.minLikeRatePct = 4;
    }
    return next;
  }

  static tierLabel(tier: string): string {
    return homeFilterTierLabel(tier);
  }

  private static cloneUpEntries(list: BlockedUpEntry[]): BlockedUpEntry[] {
    const out: BlockedUpEntry[] = [];
    for (let i = 0; i < list.length; i++) {
      const it: BlockedUpEntry = list[i];
      const copy: BlockedUpEntry = { mid: it.mid, name: it.name };
      if (it.blockedAt !== undefined && it.blockedAt > 0) {
        copy.blockedAt = it.blockedAt;
      }
      if (it.note !== undefined && it.note !== '') {
        copy.note = it.note;
      }
      out.push(copy);
    }
    return out;
  }

  static cloneConfig(src: HomeFilterConfig): HomeFilterConfig {
    return {
      enabled: src.enabled,
      strictMode: src.strictMode,
      presetTier: src.presetTier,
      minViews: src.minViews,
      minLikeRatePct: src.minLikeRatePct,
      minDurationSec: src.minDurationSec,
      maxDurationSec: src.maxDurationSec,
      maxPubAgeDays: src.maxPubAgeDays,
      blockedUps: HomeFilterEngine.cloneUpEntries(src.blockedUps),
      whitelistUps: HomeFilterEngine.cloneUpEntries(src.whitelistUps),
      onlyUps: src.onlyUps.slice(),
      blockedKeywords: src.blockedKeywords.slice(),
      onlyKeywords: src.onlyKeywords.slice(),
      blockedTags: Array.isArray(src.blockedTags) ? src.blockedTags.slice() : [],
      onlyTags: Array.isArray(src.onlyTags) ? src.onlyTags.slice() : [],
      blockedZones: src.blockedZones.slice(),
      onlyZones: src.onlyZones.slice(),
      applyToHot: src.applyToHot,
      applyToRank: src.applyToRank,
      applyToRelated: src.applyToRelated,
      applyToSearch: src.applyToSearch,
      blockChargeOnly: src.blockChargeOnly,
      exemptFollowedUps: src.exemptFollowedUps,
      activeProfileId: src.activeProfileId,
      savedProfiles: cloneHomeFilterProfiles(src.savedProfiles)
    };
  }

  static applyProfile(cfg: HomeFilterConfig, prof: HomeFilterProfile): HomeFilterConfig {
    const next: HomeFilterConfig = HomeFilterEngine.cloneConfig(cfg);
    const clean: HomeFilterProfile | null = normalizeHomeFilterProfile(prof as Object, prof.id);
    if (clean === null) {
      return next;
    }
    next.enabled = true;
    next.activeProfileId = clean.id;
    next.strictMode = clean.strictMode;
    next.presetTier = clean.presetTier;
    next.minViews = clean.minViews;
    next.minLikeRatePct = clean.minLikeRatePct;
    next.minDurationSec = clean.minDurationSec;
    next.maxDurationSec = clean.maxDurationSec;
    next.maxPubAgeDays = clean.maxPubAgeDays;
    next.onlyUps = clean.onlyUps.slice();
    next.blockedKeywords = clean.blockedKeywords.slice();
    next.onlyKeywords = clean.onlyKeywords.slice();
    next.blockedTags = clean.blockedTags.slice();
    next.onlyTags = clean.onlyTags.slice();
    next.blockedZones = clean.blockedZones.slice();
    next.onlyZones = clean.onlyZones.slice();
    return next;
  }

  /** 将当前首页筛选规则与阈值快照为一条规范化方案 */
  static createProfileFromConfig(cfg: HomeFilterConfig, id: string, name: string): HomeFilterProfile {
    const cleanId: string = id.trim() !== '' ? id.trim() : ('fp_' + String(Date.now()));
    const cleanName: string = name.trim() !== '' ? name.trim() : '未命名方案';
    return cloneHomeFilterProfile({
      id: cleanId,
      name: cleanName,
      strictMode: cfg.strictMode,
      presetTier: normalizeHomeFilterTier(cfg.presetTier as Object),
      minViews: cfg.minViews,
      minLikeRatePct: cfg.minLikeRatePct,
      minDurationSec: cfg.minDurationSec,
      maxDurationSec: cfg.maxDurationSec,
      maxPubAgeDays: cfg.maxPubAgeDays,
      onlyUps: normalizeProfileStringList(cfg.onlyUps as Object, true),
      blockedKeywords: normalizeProfileStringList(cfg.blockedKeywords as Object, false),
      onlyKeywords: normalizeProfileStringList(cfg.onlyKeywords as Object, false),
      blockedTags: normalizeProfileStringList(cfg.blockedTags as Object, true),
      onlyTags: normalizeProfileStringList(cfg.onlyTags as Object, true),
      blockedZones: normalizeProfileStringList(cfg.blockedZones as Object, false),
      onlyZones: normalizeProfileStringList(cfg.onlyZones as Object, false)
    });
  }

  /**
   * 当存在已启用方案时，将当前生效的阈值/关键词/仅看UP/分区规则写回该方案快照：
   * 杜绝主页或兄弟页改完规则后方案卡片仍显示旧计数（0 条）以及再次点击方案覆盖新规则的脱节问题。
   */
  static syncActiveProfile(cfg: HomeFilterConfig): HomeFilterConfig {
    const next: HomeFilterConfig = HomeFilterEngine.cloneConfig(cfg);
    const synced: SyncedHomeFilterProfilesResult = syncActiveHomeFilterProfileInList(next);
    next.activeProfileId = synced.activeProfileId;
    next.savedProfiles = synced.savedProfiles;
    return next;
  }

  static addBlockedKeyword(cfg: HomeFilterConfig, raw: string): HomeFilterConfig | null {
    const word: string = raw.trim();
    if (!word || cfg.blockedKeywords.some((entry: string) => entry.trim() === word)) {
      return null;
    }
    const next: HomeFilterConfig = HomeFilterEngine.cloneConfig(cfg);
    next.blockedKeywords.push(word);
    return HomeFilterEngine.syncActiveProfile(next);
  }

  /**
   * 新增或更新筛选方案：
   * - `activate === true` 时同步立即启用该方案（与 `applyProfile` 同口径）；
   * - 若编辑的是当前已启用方案且 `activate === false`，同样同步生效字段到 `next`（保留当前总开关状态）；
   * - 若编辑的是未启用方案且 `activate === false`，仅写回 `savedProfiles`，不干扰当前生效配置。
   */
  static upsertProfile(cfg: HomeFilterConfig, prof: HomeFilterProfile, activate: boolean): HomeFilterConfig {
    const next: HomeFilterConfig = HomeFilterEngine.cloneConfig(cfg);
    const clean: HomeFilterProfile | null = normalizeHomeFilterProfile(prof as Object, prof.id);
    if (clean === null) {
      return next;
    }
    let replaced: boolean = false;
    for (let i = 0; i < next.savedProfiles.length; i++) {
      if (next.savedProfiles[i].id === clean.id) {
        next.savedProfiles[i] = cloneHomeFilterProfile(clean);
        replaced = true;
        break;
      }
    }
    if (!replaced) {
      next.savedProfiles.push(cloneHomeFilterProfile(clean));
    }
    if (activate) {
      return HomeFilterEngine.applyProfile(next, clean);
    }
    if (next.activeProfileId === clean.id) {
      next.strictMode = clean.strictMode;
      next.presetTier = clean.presetTier;
      next.minViews = clean.minViews;
      next.minLikeRatePct = clean.minLikeRatePct;
      next.minDurationSec = clean.minDurationSec;
      next.maxDurationSec = clean.maxDurationSec;
      next.maxPubAgeDays = clean.maxPubAgeDays;
      next.onlyUps = clean.onlyUps.slice();
      next.blockedKeywords = clean.blockedKeywords.slice();
      next.onlyKeywords = clean.onlyKeywords.slice();
      next.blockedTags = clean.blockedTags.slice();
      next.onlyTags = clean.onlyTags.slice();
      next.blockedZones = clean.blockedZones.slice();
      next.onlyZones = clean.onlyZones.slice();
    }
    return next;
  }

  /** 按稳定 ID 删除筛选方案（严禁按数组下标 splice 规避 ArkUI ForEach 闭包索引漂移） */
  static deleteProfile(cfg: HomeFilterConfig, profileId: string): HomeFilterConfig {
    const next: HomeFilterConfig = HomeFilterEngine.cloneConfig(cfg);
    const cleanId: string = profileId.trim();
    if (cleanId === '') {
      return next;
    }
    next.savedProfiles = next.savedProfiles.filter((item: HomeFilterProfile) => item.id !== cleanId);
    if (next.activeProfileId === cleanId) {
      next.activeProfileId = '';
    }
    return next;
  }

  /** 停用当前方案绑定（保留当前全部筛选规则与已保存方案） */
  static deactivateProfile(cfg: HomeFilterConfig): HomeFilterConfig {
    const next: HomeFilterConfig = HomeFilterEngine.cloneConfig(cfg);
    next.activeProfileId = '';
    return next;
  }

  /** 深拷贝指定方案为独立新副本（插入源方案之后，不切换当前启用方案与实时生效规则） */
  static duplicateProfile(cfg: HomeFilterConfig, sourceId: string, newId: string): HomeFilterConfig {
    const next: HomeFilterConfig = HomeFilterEngine.cloneConfig(cfg);
    const cleanSrcId: string = sourceId.trim();
    const cleanNewId: string = newId.trim();
    if (cleanSrcId === '' || cleanNewId === '') {
      return next;
    }
    let srcIdx: number = -1;
    for (let i = 0; i < next.savedProfiles.length; i++) {
      if (next.savedProfiles[i].id === cleanSrcId) {
        srcIdx = i;
        break;
      }
    }
    if (srcIdx < 0) {
      return next;
    }
    const copy: HomeFilterProfile = cloneHomeFilterProfile(next.savedProfiles[srcIdx]);
    copy.id = cleanNewId;
    copy.name = buildDuplicatedProfileName(copy.name, next.savedProfiles);
    next.savedProfiles.splice(srcIdx + 1, 0, copy);
    return next;
  }

  private static buildBlockedMidSet(cfg: HomeFilterConfig, legacyBlockedMids: number[]): Set<number> {
    const s: Set<number> = new Set<number>();
    for (let i = 0; i < legacyBlockedMids.length; i++) {
      const m: number = Number(legacyBlockedMids[i]);
      if (Number.isFinite(m) && m > 0) {
        s.add(Math.floor(m));
      }
    }
    for (let i = 0; i < cfg.blockedUps.length; i++) {
      const m: number = Number(cfg.blockedUps[i].mid);
      if (Number.isFinite(m) && m > 0) {
        s.add(Math.floor(m));
      }
    }
    return s;
  }

  private static buildBlockedUpNames(cfg: HomeFilterConfig): string[] {
    const out: string[] = [];
    for (let i = 0; i < cfg.blockedUps.length; i++) {
      const m: number = Number(cfg.blockedUps[i].mid);
      const nm: string = (cfg.blockedUps[i].name ?? '').trim().toLowerCase();
      if (nm !== '' && !(Number.isFinite(m) && m > 0)) {
        out.push(nm);
      }
    }
    return out;
  }

  private static isUserBlockedLocal(
    mid: number,
    uname: string,
    blockedMidSet: Set<number>,
    blockedUpNames: string[]
  ): boolean {
    const cleanMid: number = Number(mid);
    if (Number.isFinite(cleanMid) && cleanMid > 0 && blockedMidSet.has(Math.floor(cleanMid))) {
      return true;
    }
    if (blockedUpNames.length > 0 && uname !== '') {
      const low: string = uname.trim().toLowerCase();
      if (low !== '') {
        for (let i = 0; i < blockedUpNames.length; i++) {
          if (low.indexOf(blockedUpNames[i]) >= 0) {
            return true;
          }
        }
      }
    }
    return false;
  }

  private static stripLocalBlockedComments(
    items: CommentItem[],
    blockedMidSet: Set<number>,
    blockedUpNames: string[]
  ): CommentItem[] {
    if (items.length === 0 || (blockedMidSet.size === 0 && blockedUpNames.length === 0)) {
      return items;
    }
    let changed: boolean = false;
    const out: CommentItem[] = [];
    for (let i = 0; i < items.length; i++) {
      const c: CommentItem = items[i];
      if (HomeFilterEngine.isUserBlockedLocal(c.mid, c.uname, blockedMidSet, blockedUpNames)) {
        changed = true;
        continue;
      }
      if (c.subReplies.length > 0) {
        const nextSubs: CommentItem[] = HomeFilterEngine.stripLocalBlockedComments(
          c.subReplies, blockedMidSet, blockedUpNames
        );
        if (nextSubs !== c.subReplies) {
          changed = true;
          const droppedSubs: number = Math.max(0, c.subReplies.length - nextSubs.length);
          const nextReplyCount: number = droppedSubs > 0 && c.replyCount > 0
            ? Math.max(nextSubs.length, c.replyCount - droppedSubs)
            : c.replyCount;
          out.push(AiCommentGuard.cloneCommentWithAi(
            c, c.aiBotScore, c.aiBotReason, nextSubs, c.aiBotRuleHit, nextReplyCount
          ));
          continue;
        }
      }
      out.push(c);
    }
    return changed ? out : items;
  }

  /** 判断单条评论作者是否命中本地黑名单（同时支持 UID 与仅昵称屏蔽条目） */
  static isCommentBlockedByLocalUser(c: CommentItem): boolean {
    const hf: HomeFilterConfig = PrefsStore.settings().homeFilter;
    const blockedMidSet: Set<number> = HomeFilterEngine.buildBlockedMidSet(hf, PrefsStore.loadBlockedMids());
    const blockedUpNames: string[] = HomeFilterEngine.buildBlockedUpNames(hf);
    return HomeFilterEngine.isUserBlockedLocal(c.mid, c.uname, blockedMidSet, blockedUpNames);
  }

  /**
   * 仅按本地黑名单（UID + 仅昵称）原地过滤评论与楼中楼预览，不重置 AI 评分/统计也不触发网络重载。
   */
  static filterLocalBlockedComments(items: CommentItem[]): CommentItem[] {
    if (items.length === 0) {
      return items;
    }
    const hf: HomeFilterConfig = PrefsStore.settings().homeFilter;
    const blockedMidSet: Set<number> = HomeFilterEngine.buildBlockedMidSet(hf, PrefsStore.loadBlockedMids());
    const blockedUpNames: string[] = HomeFilterEngine.buildBlockedUpNames(hf);
    return HomeFilterEngine.stripLocalBlockedComments(items, blockedMidSet, blockedUpNames);
  }

  private static buildWhitelistMidSet(cfg: HomeFilterConfig): Set<number> {
    const s: Set<number> = new Set<number>();
    for (let i = 0; i < cfg.whitelistUps.length; i++) {
      if (cfg.whitelistUps[i].mid > 0) {
        s.add(cfg.whitelistUps[i].mid);
      }
    }
    return s;
  }

  private static isUpWhitelisted(
    mid: number,
    name: string,
    wlMidSet: Set<number>,
    wlEntries: BlockedUpEntry[],
    followedSet: Set<number>,
    exemptFollowed: boolean
  ): boolean {
    if (mid > 0 && wlMidSet.has(mid)) {
      return true;
    }
    if (exemptFollowed && mid > 0 && followedSet.has(mid)) {
      return true;
    }
    if (name !== '') {
      const low: string = name.toLowerCase();
      for (let i = 0; i < wlEntries.length; i++) {
        const nm: string = wlEntries[i].name.trim().toLowerCase();
        if (nm !== '' && wlEntries[i].mid <= 0 && low === nm) {
          return true;
        }
      }
    }
    return false;
  }

  /**
   * 过滤搜索结果中的专栏条目：
   * - 本地屏蔽 UP 黑名单（UID / 昵称）始终全局生效；
   * - 当开启「应用过滤规则至搜索结果」时，同步按屏蔽标题关键词/正则过滤，并豁免白名单与已关注 UP。
   */
  static filterSearchArticles(items: SearchArticleItem[]): SearchArticleItem[] {
    if (items.length === 0) {
      return items;
    }
    const cfg: HomeFilterConfig = PrefsStore.settings().homeFilter;
    const legacyMids: number[] = PrefsStore.loadBlockedMids();
    const blockedMidSet: Set<number> = HomeFilterEngine.buildBlockedMidSet(cfg, legacyMids);
    const blockedUpNames: string[] = HomeFilterEngine.buildBlockedUpNames(cfg);
    const applyKwRules: boolean = cfg.applyToSearch;
    const blockedKws: string[] = [];
    if (applyKwRules) {
      const legacyKws: string[] = PrefsStore.loadBlockedKeywords();
      for (let i = 0; i < legacyKws.length; i++) {
        const k: string = legacyKws[i].trim();
        if (k !== '') {
          blockedKws.push(k);
        }
      }
      for (let i = 0; i < cfg.blockedKeywords.length; i++) {
        const k: string = cfg.blockedKeywords[i].trim();
        if (k !== '' && blockedKws.indexOf(k) < 0) {
          blockedKws.push(k);
        }
      }
    }
    if (blockedMidSet.size === 0 && blockedUpNames.length === 0 && blockedKws.length === 0) {
      return items;
    }
    const wlMidSet: Set<number> = applyKwRules ? HomeFilterEngine.buildWhitelistMidSet(cfg) : new Set<number>();
    const followedSet: Set<number> = (applyKwRules && cfg.exemptFollowedUps)
      ? new Set<number>(PrefsStore.loadFollowedMids())
      : new Set<number>();
    const out: SearchArticleItem[] = [];
    for (let i = 0; i < items.length; i++) {
      const art: SearchArticleItem = items[i];
      if (HomeFilterEngine.isUserBlockedLocal(art.authorMid, art.authorName, blockedMidSet, blockedUpNames)) {
        continue;
      }
      if (blockedKws.length > 0 && !HomeFilterEngine.isUpWhitelisted(
        art.authorMid, art.authorName, wlMidSet, cfg.whitelistUps, followedSet, cfg.exemptFollowedUps
      )) {
        if (matchAnyPattern(art.title, blockedKws)) {
          continue;
        }
      }
      out.push(art);
    }
    return out;
  }

  /**
   * 按频道作用域过滤视频列表（首页推荐 / 热门 / 排行榜 / 相关推荐 / 搜索结果 / 官方分区频道）：
   * - 本地 UP 黑名单与已标记不感兴趣的具体视频始终全局生效；
   * - 若对应作用域开关开启，则继续应用标题关键词/正则屏蔽、充电专属屏蔽与质量阈值规则；
   * - 白名单 UP 与（开启时）已关注 UP 豁免关键词与阈值过滤；
   * - 'zone' 为显式进入的官方分区频道（资讯/知识/影视等），不套用首页推荐专属筛选（屏蔽分区/仅看分区/仅看UP/关键词/质量阈值），
   *   否则在资讯卡片点「减少资讯推荐」后会把整个资讯频道过滤成空列表，表现为频道加载失败。
   */
  static filterVideosForScope(items: VideoCardItem[], scope: VideoFilterScope): VideoCardItem[] {
    const cfg: HomeFilterConfig = PrefsStore.settings().homeFilter;
    const legacyMids: number[] = PrefsStore.loadBlockedMids();
    const legacyKws: string[] = PrefsStore.loadBlockedKeywords();
    const applyRules: boolean =
      scope === 'rcmd' ||
      (scope === 'hot' && cfg.applyToHot) ||
      (scope === 'rank' && cfg.applyToRank) ||
      (scope === 'related' && cfg.applyToRelated) ||
      (scope === 'search' && cfg.applyToSearch);

    if (!applyRules) {
      // 即使该作用域不启用全局质量/关键词规则，依然强制过滤已标记不感兴趣的内容与已拉黑 UP
      const blockedSet: Set<number> = HomeFilterEngine.buildBlockedMidSet(cfg, legacyMids);
      const blockedNames: string[] = HomeFilterEngine.buildBlockedUpNames(cfg);
      const hasDisliked: boolean = scope !== 'search' && PrefsStore.dislikedVideoCount() > 0;
      if (!hasDisliked && blockedSet.size === 0 && blockedNames.length === 0) {
        return items;
      }
      const res: VideoCardItem[] = [];
      for (let i = 0; i < items.length; i++) {
        const it: VideoCardItem = items[i];
        if (hasDisliked && PrefsStore.isDislikedVideo(it)) {
          continue;
        }
        if (it.ownerMid > 0 && blockedSet.has(it.ownerMid)) {
          continue;
        }
        const ownerLow: string = it.ownerName.toLowerCase();
        let hitName: boolean = false;
        for (let j = 0; j < blockedNames.length; j++) {
          if (ownerLow.indexOf(blockedNames[j]) >= 0) {
            hitName = true;
            break;
          }
        }
        if (!hitName) {
          res.push(it);
        }
      }
      return res;
    }

    return HomeFilterEngine.filterVideos(items, cfg, legacyMids, legacyKws, scope);
  }

  /**
   * 过滤视频列表；始终遵守全局屏蔽 UP 列表（即便总开关关闭，手动屏蔽的 UP 也不会出现）。
   */
  static filterVideos(
    items: VideoCardItem[],
    cfg: HomeFilterConfig,
    legacyBlockedMids: number[],
    legacyBlockedKws: string[],
    scope: VideoFilterScope = 'rcmd'
  ): VideoCardItem[] {
    const nowSec: number = Math.floor(Date.now() / 1000);
    const blockedMidSet: Set<number> = HomeFilterEngine.buildBlockedMidSet(cfg, legacyBlockedMids);
    const blockedUpNames: string[] = HomeFilterEngine.buildBlockedUpNames(cfg);
    const wlMidSet: Set<number> = HomeFilterEngine.buildWhitelistMidSet(cfg);
    const followedSet: Set<number> = cfg.exemptFollowedUps
      ? new Set<number>(PrefsStore.loadFollowedMids())
      : new Set<number>();

    const blockedKws: string[] = [];
    for (let i = 0; i < legacyBlockedKws.length; i++) {
      const k: string = legacyBlockedKws[i].trim();
      if (k !== '') {
        blockedKws.push(k);
      }
    }
    for (let i = 0; i < cfg.blockedKeywords.length; i++) {
      const k: string = cfg.blockedKeywords[i].trim();
      if (k !== '' && blockedKws.indexOf(k) < 0) {
        blockedKws.push(k);
      }
    }
    const blockedTags: string[] = Array.isArray(cfg.blockedTags) ? cfg.blockedTags : [];
    const onlyTags: string[] = Array.isArray(cfg.onlyTags) ? cfg.onlyTags : [];

    const hasDisliked: boolean = scope !== 'search' && PrefsStore.dislikedVideoCount() > 0;
    const out: VideoCardItem[] = [];
    for (let i = 0; i < items.length; i++) {
      const item: VideoCardItem = items[i];
      if (hasDisliked && PrefsStore.isDislikedVideo(item)) {
        continue;
      }
      if (item.isLive) {
        if (item.ownerMid > 0 && blockedMidSet.has(item.ownerMid)) {
          continue;
        }
        out.push(item);
        continue;
      }

      // 1. 始终生效的本地屏蔽 UP 黑名单
      if (item.ownerMid > 0 && blockedMidSet.has(item.ownerMid)) {
        continue;
      }
      const ownerLower: string = item.ownerName.toLowerCase();
      let hitBlockedUp: boolean = false;
      for (let j = 0; j < blockedUpNames.length; j++) {
        if (ownerLower.indexOf(blockedUpNames[j]) >= 0) {
          hitBlockedUp = true;
          break;
        }
      }
      if (hitBlockedUp) {
        continue;
      }

      // 白名单 UP / 已关注 UP（若开启豁免）直接放行，免受关键词与质量阈值误杀
      if ((cfg.exemptFollowedUps && item.isFollowed === true) || HomeFilterEngine.isUpWhitelisted(
        item.ownerMid, item.ownerName, wlMidSet, cfg.whitelistUps, followedSet, cfg.exemptFollowedUps
      )) {
        out.push(item);
        continue;
      }

      // 2. 充电专属视频屏蔽
      if (cfg.blockChargeOnly && (item.isChargeOnly === true || item.badgeText.indexOf('充电专属') >= 0)) {
        continue;
      }

      // 3. 屏蔽标题关键词 / 正则表达式
      if (matchAnyPattern(item.title, blockedKws)) {
        continue;
      }

      // 3.4 屏蔽视频标签（仅作用于首页推荐；标签缺失/未补全时放行，避免风控或接口异常导致整页误杀）
      if (scope === 'rcmd' && blockedTags.length > 0 && Array.isArray(item.tags) &&
        matchAnyVideoTag(item.tags, blockedTags)) {
        continue;
      }

      // 3.5 屏蔽分区（非搜索作用域：即使用户未开启质量阈值总开关，手动屏蔽的分区仍即时生效）
      const zoneLower: string = item.tname.toLowerCase();
      if (scope !== 'search' && cfg.blockedZones.length > 0 && zoneLower !== '') {
        let hitZoneEarly: boolean = false;
        for (let j = 0; j < cfg.blockedZones.length; j++) {
          const bz: string = cfg.blockedZones[j].trim().toLowerCase();
          if (bz !== '' && zoneLower.indexOf(bz) >= 0) {
            hitZoneEarly = true;
            break;
          }
        }
        if (hitZoneEarly) {
          continue;
        }
      }

      // 搜索结果页仅应用黑名单 / 充电专属 / 屏蔽词，不套用播放量或仅看分区阈值
      if (!cfg.enabled || scope === 'search') {
        out.push(item);
        continue;
      }

      // 4. 最少播放数
      if (cfg.minViews > 0) {
        if (item.viewCount > 0 && item.viewCount < cfg.minViews) {
          continue;
        }
        if (cfg.strictMode && item.viewCount <= 0) {
          continue;
        }
      }

      // 5. 赞率下限（like / view * 100）
      if (cfg.minLikeRatePct > 0) {
        if (item.viewCount > 0 && item.likeCount > 0) {
          const ratePct: number = (item.likeCount / item.viewCount) * 100;
          if (ratePct < cfg.minLikeRatePct) {
            continue;
          }
        } else if (cfg.strictMode) {
          continue;
        }
      }

      // 6. 时长区间
      if (cfg.minDurationSec > 0 && item.duration > 0 && item.duration < cfg.minDurationSec) {
        continue;
      }
      if (cfg.maxDurationSec > 0 && item.duration > 0 && item.duration > cfg.maxDurationSec) {
        continue;
      }

      // 7. 发布时间窗（天）
      if (cfg.maxPubAgeDays > 0 && item.pubdate > 0) {
        const ageSec: number = nowSec - item.pubdate;
        if (ageSec > cfg.maxPubAgeDays * 86400) {
          continue;
        }
      }

      // 8. 仅看 UP 白名单（仅作用于首页推荐）
      if (scope === 'rcmd' && cfg.onlyUps.length > 0) {
        let matchedUp: boolean = false;
        for (let j = 0; j < cfg.onlyUps.length; j++) {
          const target: string = cfg.onlyUps[j].trim().toLowerCase();
          if (target !== '' && (ownerLower.indexOf(target) >= 0 || String(item.ownerMid) === target)) {
            matchedUp = true;
            break;
          }
        }
        if (!matchedUp) {
          continue;
        }
      }

      // 9. 仅看标题关键词（支持正则，仅作用于首页推荐）
      if (scope === 'rcmd' && cfg.onlyKeywords.length > 0) {
        if (!matchAnyPattern(item.title, cfg.onlyKeywords)) {
          continue;
        }
      }

      // 9.5 仅看视频标签（支持正则，仅作用于首页推荐；尚未补全标签的卡片放行，避免首屏误杀）
      if (scope === 'rcmd' && onlyTags.length > 0 && Array.isArray(item.tags)) {
        if (!matchAnyVideoTag(item.tags, onlyTags)) {
          continue;
        }
      }

      // 10. 仅看分区（屏蔽分区已在步骤 3.5 全局应用）
      if (scope === 'rcmd' && cfg.onlyZones.length > 0) {
        if (zoneLower === '') {
          if (cfg.strictMode) {
            continue;
          }
        } else {
          let okZone: boolean = false;
          for (let j = 0; j < cfg.onlyZones.length; j++) {
            if (zoneLower.indexOf(cfg.onlyZones[j].toLowerCase()) >= 0) {
              okZone = true;
              break;
            }
          }
          if (!okZone) {
            continue;
          }
        }
      }

      out.push(item);
    }
    return out;
  }

  /**
   * 动态流统一过滤（对齐 PiliNara dynamics_setting）：
   * - 本地黑名单 UP、带货动态、充电专属动态、视频投稿动态、动态关键词/正则屏蔽；
   * - 共享 UP 白名单自动豁免关键词与类型屏蔽。
   */
  static filterDynamics(items: DynamicFeedItem[], ignoreUpBlacklist: boolean = false): DynamicFeedItem[] {
    const appCfg: AppSettings = PrefsStore.settings();
    const hf: HomeFilterConfig = appCfg.homeFilter;
    const blockedMidSet: Set<number> = ignoreUpBlacklist
      ? new Set<number>()
      : HomeFilterEngine.buildBlockedMidSet(hf, PrefsStore.loadBlockedMids());
    const blockedUpNames: string[] = ignoreUpBlacklist
      ? []
      : HomeFilterEngine.buildBlockedUpNames(hf);
    const wlMidSet: Set<number> = HomeFilterEngine.buildWhitelistMidSet(hf);
    const out: DynamicFeedItem[] = [];

    for (let i = 0; i < items.length; i++) {
      const d: DynamicFeedItem = items[i];
      if (!ignoreUpBlacklist && HomeFilterEngine.isUserBlockedLocal(d.authorMid, d.authorName, blockedMidSet, blockedUpNames)) {
        continue;
      }
      const whitelisted: boolean = d.authorMid > 0 && wlMidSet.has(d.authorMid);
      if (appCfg.blockGoodsDyn && d.isGoods === true) {
        continue;
      }
      if (appCfg.blockSoftAdDyn && (isSoftAdText(d.text) || (d.origText !== '' && isSoftAdText(d.origText)))) {
        continue;
      }
      if (appCfg.blockChargeDyn && d.isChargeOnly === true) {
        continue;
      }
      if (appCfg.blockDynLive && isLiveNotificationDynamic(d)) {
        continue;
      }
      const lotteryMode: DynLotteryFilterMode = normalizeDynLotteryFilterMode(appCfg.dynLotteryFilterMode);
      if (lotteryMode !== DYN_LOTTERY_FILTER_OFF && shouldFilterDynamicByLotteryMode(d, lotteryMode)) {
        continue;
      }
      if (!whitelisted && appCfg.blockDynVideo && d.type === 'DYNAMIC_TYPE_AV') {
        continue;
      }
      if (!whitelisted && appCfg.dynBlockedKeywords.length > 0) {
        const hay: string = d.text + '\n' + d.videoTitle + '\n' + (d.pgcTitle ?? '') + '\n' + d.origText + '\n' + d.origVideoTitle;
        if (matchAnyPattern(hay, appCfg.dynBlockedKeywords)) {
          continue;
        }
      }
      out.push(d);
    }
    return out;
  }

  /**
   * 评论区与楼中楼统一过滤（对齐 PiliNara reply_setting + 智能多维评分 + 大肥鱼 Pro 规则引擎）：
   * - 支持在「智能综合评分」「大肥鱼规则 Pro」「双引擎联合」之间自由选择；
   * - 大肥鱼规则支持小杯/标准/杀戮/只屏蔽@ 四档、楼中楼三策略（只处理楼中楼/整楼处理/不管楼中楼）与简繁通吃；
   * - 支持豁免 UP 主本人评论、UP 主点赞评论、UP 主回复评论、置顶评论与共享白名单用户。
   */
  static filterComments(items: CommentItem[], upMid: number = 0, isSubLevel: boolean = false): CommentItem[] {
    return HomeFilterEngine.runCommentFilter(items, upMid, true, false, isSubLevel).items;
  }

  /** 带净化统计与命中用户明细的评论过滤入口（供 BiliVideoApi 写入评论区净化统计账本） */
  static filterCommentsWithStats(
    items: CommentItem[],
    upMid: number = 0,
    isSubLevel: boolean = false
  ): CommentFilterOutcome {
    return HomeFilterEngine.runCommentFilter(items, upMid, true, false, isSubLevel);
  }

  /** 设置切换（模式 / 筛选系统 / 档位 / 楼中楼策略 / 灵敏度 / 自定义词）时对已加载评论实时重算 */
  static reapplyCommentFilter(items: CommentItem[], upMid: number = 0, isSubLevel: boolean = false): CommentItem[] {
    const outcome: CommentFilterOutcome = HomeFilterEngine.runCommentFilter(items, upMid, false, true, isSubLevel);
    if (items.length > 0 && items[0].oid !== '') {
      AiCommentGuard.mergeScopeStats(items[0].oid, items[0].type, outcome.stats, !isSubLevel);
    }
    return outcome.items;
  }

  private static isCommentExempt(
    c: CommentItem,
    upMid: number,
    appCfg: AppSettings,
    wlMidSet: Set<number>
  ): boolean {
    const isAuthor: boolean = c.isUpOwner === true || (upMid > 0 && c.mid === upMid);
    return (c.mid > 0 && wlMidSet.has(c.mid)) ||
      (appCfg.exemptTopComment && c.isTop === true) ||
      (appCfg.exemptUpOwnerComment && isAuthor) ||
      (appCfg.exemptUpLikedComment && c.upLiked === true) ||
      (appCfg.exemptUpRepliedComment && c.upReplied === true);
  }

  private static runCommentFilter(
    items: CommentItem[],
    upMid: number,
    recordOffense: boolean,
    cloneOnAiChange: boolean,
    isSubLevel: boolean
  ): CommentFilterOutcome {
    const stats: CommentFilterStats = AiCommentGuard.emptyFilterStats();
    if (items.length === 0) {
      return { items: [], stats: stats };
    }
    const appCfg: AppSettings = PrefsStore.settings();
    const hf: HomeFilterConfig = appCfg.homeFilter;
    const blockedMidSet: Set<number> = HomeFilterEngine.buildBlockedMidSet(hf, PrefsStore.loadBlockedMids());
    const blockedUpNames: string[] = HomeFilterEngine.buildBlockedUpNames(hf);
    const wlMidSet: Set<number> = HomeFilterEngine.buildWhitelistMidSet(hf);
    const aiMode: string = appCfg.aiCommentFilterMode;
    const useSmart: boolean = aiMode !== 'off' && DafeiyuRuleEngine.usesSmartEngine(appCfg.aiCommentEngine);
    const midCounts: Map<number, number> = useSmart
      ? AiCommentGuard.buildPageMidCounts(items)
      : new Map<number, number>();
    const filtered: CommentItem[] = HomeFilterEngine.filterCommentsInternal(
      items, upMid, appCfg, blockedMidSet, blockedUpNames, wlMidSet, midCounts, recordOffense, cloneOnAiChange, isSubLevel, stats
    );
    return { items: filtered, stats: stats };
  }

  private static filterCommentsInternal(
    items: CommentItem[],
    upMid: number,
    appCfg: AppSettings,
    blockedMidSet: Set<number>,
    blockedUpNames: string[],
    wlMidSet: Set<number>,
    midCounts: Map<number, number>,
    recordOffense: boolean,
    cloneOnAiChange: boolean,
    isSubLevel: boolean,
    stats: CommentFilterStats
  ): CommentItem[] {
    const aiMode: string = appCfg.aiCommentFilterMode;
    const useSmart: boolean = aiMode !== 'off' && DafeiyuRuleEngine.usesSmartEngine(appCfg.aiCommentEngine);
    const useDafeiyu: boolean = aiMode !== 'off' && DafeiyuRuleEngine.usesDafeiyuEngine(appCfg.aiCommentEngine);
    const dfySubMode: string = DafeiyuRuleEngine.normalizeSubMode(appCfg.dafeiyuSubMode);
    const aiThreshold: number = appCfg.aiCommentThreshold;
    const aiGreyLow: number = Math.max(0, aiThreshold - 22);
    const out: CommentItem[] = [];

    for (let i = 0; i < items.length; i++) {
      const c: CommentItem = items[i];
      if (HomeFilterEngine.isUserBlockedLocal(c.mid, c.uname, blockedMidSet, blockedUpNames)) {
        continue;
      }
      if (appCfg.blockGoodsComment && c.isGoods === true) {
        continue;
      }
      if (appCfg.blockSoftAdComment && isSoftAdText(c.content)) {
        continue;
      }
      const isExempt: boolean = HomeFilterEngine.isCommentExempt(c, upMid, appCfg, wlMidSet);

      let nextAiScore: number | undefined = undefined;
      let nextAiReason: string | undefined = undefined;
      let nextAiRuleHit: boolean | undefined = undefined;
      let hitCurrent: boolean = false;

      if (!isExempt) {
        if (appCfg.replyMinLevel > 0 && c.level > 0 && c.level < appCfg.replyMinLevel) {
          continue;
        }
        if (appCfg.blockAtOnlyComment) {
          const stripped: string = c.content.replace(/@[^\s@:：]+/g, '').replace(/[\s,，.。!！?？~～]/g, '');
          if (stripped === '' && c.content.indexOf('@') >= 0) {
            continue;
          }
        }
        if (appCfg.replyBlockedKeywords.length > 0 && matchAnyPattern(c.content, appCfg.replyBlockedKeywords)) {
          continue;
        }

        // 1. 大肥鱼 Pro 确定性规则引擎（楼中楼策略为 none 时跳过子评论判定）
        if (useDafeiyu && (!isSubLevel || dfySubMode !== 'none')) {
          const dfyHit: DafeiyuMatchResult = DafeiyuRuleEngine.match(c, appCfg);
          if (dfyHit.hit) {
            hitCurrent = true;
            nextAiScore = 100;
            nextAiReason = dfyHit.reason;
            nextAiRuleHit = true;
          }
        }

        // 2. 原版离线多维 AI 综合评分引擎（含 O(1) 已缓存头像鲸鱼蓝同步加分）
        if (!hitCurrent && useSmart) {
          const res: AiScoreResult = AiCommentGuard.score(c, {
            upMid: upMid,
            midPageCount: c.mid > 0 ? (midCounts.get(c.mid) ?? 1) : 1,
            recordOffense: recordOffense
          });
          if (!res.exempt) {
            let finalScore: number = res.score;
            let finalRaw: number = res.rawScore;
            let finalReason: string = res.reason;

            if (appCfg.aiCommentAvatarScan && finalScore >= aiGreyLow && finalScore < aiThreshold) {
              const cachedAvatar: AvatarBonusResult | null = AiCommentGuard.getCachedAvatarBonus(c.avatar);
              if (cachedAvatar !== null && cachedAvatar.bonus > 0) {
                finalScore = Math.min(100, finalScore + cachedAvatar.bonus);
                finalRaw = finalRaw + cachedAvatar.bonus;
                if (cachedAvatar.bonus >= res.topWeight) {
                  finalReason = cachedAvatar.reason;
                }
                if (recordOffense && finalRaw >= 60 && c.mid > 0) {
                  AiCommentGuard.recordOffense(c.mid, c.rpid);
                }
              }
            }

            if (finalScore >= aiThreshold) {
              hitCurrent = true;
              nextAiScore = finalScore;
              nextAiReason = finalReason;
              nextAiRuleHit = undefined;
            }
          }
        }

        if (hitCurrent) {
          if (c.mid > 0) {
            const hitU: CommentHitUser = {
              mid: c.mid,
              uname: c.uname,
              reason: nextAiReason ?? '疑似大肥鱼'
            };
            stats.hitUsers.push(hitU);
          }
          if (isSubLevel) {
            stats.cleanedSubRpids.push(c.rpid);
          } else {
            const previewIds: string[] = [];
            for (let j = 0; j < c.subReplies.length; j++) {
              previewIds.push(c.subReplies[j].rpid);
            }
            stats.cleanedRootItems.push({
              rpid: c.rpid,
              subWeight: Math.max(c.replyCount, c.subReplies.length),
              previewSubRpids: previewIds
            });
          }

          if (aiMode === 'hide') {
            continue;
          }
          if (aiMode === 'fold') {
            // fold 模式：整条主楼/楼中楼折叠为灰条，不重复做 AI 评分，但仍须剥离本地拉黑用户的楼中楼预览
            const foldSubs: CommentItem[] = (!isSubLevel && c.subReplies.length > 0)
              ? HomeFilterEngine.stripLocalBlockedComments(c.subReplies, blockedMidSet, blockedUpNames)
              : c.subReplies;
            const foldDropped: number = (!isSubLevel && foldSubs.length < c.subReplies.length)
              ? (c.subReplies.length - foldSubs.length)
              : 0;
            const foldReplyCount: number = foldDropped > 0 && c.replyCount > 0
              ? Math.max(foldSubs.length, c.replyCount - foldDropped)
              : c.replyCount;
            if (cloneOnAiChange) {
              out.push(AiCommentGuard.cloneCommentWithAi(c, nextAiScore, nextAiReason, foldSubs, nextAiRuleHit, foldReplyCount));
            } else {
              c.aiBotScore = nextAiScore;
              c.aiBotReason = nextAiReason;
              c.aiBotRuleHit = nextAiRuleHit;
              c.subReplies = foldSubs;
              c.replyCount = foldReplyCount;
              out.push(c);
            }
            continue;
          }
          // tag 模式：保留评论原文并附加「疑似AI」辨识标签，同时继续向下递归标注楼中楼
        }
      }

      // 3. 大肥鱼「整楼处理（whole）」：非豁免主楼未命中，但楼中楼命中时整楼折叠/隐藏（tag 模式不整楼折叠，交由步骤 4 逐条标注楼中楼）
      if (!isSubLevel && !isExempt && useDafeiyu && dfySubMode === 'whole' && aiMode !== 'tag' && c.subReplies.length > 0) {
        let firstSubReason: string = '';
        for (let j = 0; j < c.subReplies.length; j++) {
          const sr: CommentItem = c.subReplies[j];
          if (HomeFilterEngine.isUserBlockedLocal(sr.mid, sr.uname, blockedMidSet, blockedUpNames)) {
            continue;
          }
          if (appCfg.blockGoodsComment && sr.isGoods === true) {
            continue;
          }
          if (appCfg.blockSoftAdComment && isSoftAdText(sr.content)) {
            continue;
          }
          if (HomeFilterEngine.isCommentExempt(sr, upMid, appCfg, wlMidSet)) {
            continue;
          }
          const srHit: DafeiyuMatchResult = DafeiyuRuleEngine.match(sr, appCfg);
          if (srHit.hit) {
            if (firstSubReason === '') {
              firstSubReason = srHit.reason;
            }
            if (sr.mid > 0) {
              stats.hitUsers.push({ mid: sr.mid, uname: sr.uname, reason: srHit.reason });
            }
          }
        }
        if (firstSubReason !== '') {
          const previewIds: string[] = [];
          for (let j = 0; j < c.subReplies.length; j++) {
            previewIds.push(c.subReplies[j].rpid);
          }
          stats.cleanedRootItems.push({
            rpid: c.rpid,
            subWeight: Math.max(c.replyCount, c.subReplies.length),
            previewSubRpids: previewIds
          });
          if (aiMode === 'hide') {
            continue;
          }
          const wholeReason: string = '楼中楼命中·' + firstSubReason;
          const wholeSubs: CommentItem[] = HomeFilterEngine.stripLocalBlockedComments(c.subReplies, blockedMidSet, blockedUpNames);
          const wholeDropped: number = Math.max(0, c.subReplies.length - wholeSubs.length);
          const wholeReplyCount: number = wholeDropped > 0 && c.replyCount > 0
            ? Math.max(wholeSubs.length, c.replyCount - wholeDropped)
            : c.replyCount;
          if (cloneOnAiChange) {
            out.push(AiCommentGuard.cloneCommentWithAi(c, 100, wholeReason, wholeSubs, true, wholeReplyCount));
          } else {
            c.aiBotScore = 100;
            c.aiBotReason = wholeReason;
            c.aiBotRuleHit = true;
            c.subReplies = wholeSubs;
            c.replyCount = wholeReplyCount;
            out.push(c);
          }
          continue;
        }
      }

      // 4. 递归过滤楼中楼子评论（only / none / 豁免主楼 / smart 模式）
      const nextSubs: CommentItem[] = (!isSubLevel && c.subReplies.length > 0)
        ? HomeFilterEngine.filterCommentsInternal(
          c.subReplies, upMid, appCfg, blockedMidSet, blockedUpNames, wlMidSet, midCounts, recordOffense, cloneOnAiChange, true, stats
        )
        : c.subReplies;
      const droppedSubs: number = (!isSubLevel && nextSubs.length < c.subReplies.length)
        ? (c.subReplies.length - nextSubs.length)
        : 0;
      const nextReplyCount: number = droppedSubs > 0 && c.replyCount > 0
        ? Math.max(nextSubs.length, c.replyCount - droppedSubs)
        : c.replyCount;

      if (cloneOnAiChange) {
        out.push(AiCommentGuard.cloneCommentWithAi(c, nextAiScore, nextAiReason, nextSubs, nextAiRuleHit, nextReplyCount));
      } else {
        c.aiBotScore = nextAiScore;
        c.aiBotReason = nextAiReason;
        c.aiBotRuleHit = nextAiRuleHit;
        c.subReplies = nextSubs;
        c.replyCount = nextReplyCount;
        out.push(c);
      }
    }
    return out;
  }
}
