import { StorageKeys } from './StorageKeys';
import { VideoCardItem } from './Types';

/** 用户主动关注/取关后的本地保护窗口（30 秒内防在途旧推荐/缓存回弹覆盖） */
export const FOLLOW_LOCAL_GUARD_MS: number = 30000;

/** 会话内 /x/relation/relations 批量权威校验缓存有效期（10 分钟） */
export const FOLLOW_VERIFY_TTL_MS: number = 10 * 60 * 1000;

export interface RawFollowReasonExtraction {
  /** 服务端显式关注信号：true=已关注，false=未关注，undefined=该接口未携带此字段 */
  explicitFollowed: boolean | undefined;
  /** 剔除「已关注/新关注」等关注类标签后的剩余推荐理由文案（如「2万点赞」「百万播放」） */
  cleanBadgeText: string;
  /** 原始推荐理由字段本身是否命中关注标签（reason_type===1 或文本为「已关注」等） */
  hadFollowReason: boolean;
}

export interface FollowBatchSyncDelta {
  changed: boolean;
  added: number[];
  removed: number[];
}

export interface FollowBadgeResolveOptions {
  authTag: string;
  guestRcmdMode: boolean;
  showRcmdReason: boolean;
  enableFollowBadge: boolean;
}

export interface TopLeftBadgePlanOptions {
  authTag: string;
  guestRcmdMode: boolean;
  showRcmdReason: boolean;
  enableFollowBadge: boolean;
  isChargeCard: boolean;
  isChargeBadgeText: boolean;
  compactGrid: boolean;
  isCompactCover: boolean;
  coverWidthVp: number;
}

export interface TopLeftBadgePlan {
  showCharge: boolean;
  chargeCompact: boolean;
  showFollow: boolean;
  followCompact: boolean;
  secondaryBadgeText: string;
}

interface UserFollowOverride {
  followed: boolean;
  at: number;
}

function asObj(v: Object | undefined | null): Record<string, Object> | null {
  if (v !== undefined && v !== null && typeof v === 'object' && !Array.isArray(v)) {
    return v as Record<string, Object>;
  }
  return null;
}

function asStr(v: Object | undefined | null): string {
  if (v === undefined || v === null) {
    return '';
  }
  return String(v);
}

function asNum(v: Object | undefined | null, fallback: number = 0): number {
  if (typeof v === 'number' && Number.isFinite(v)) {
    return v;
  }
  if (typeof v === 'string' && v.trim() !== '') {
    const n: number = Number(v);
    if (Number.isFinite(n)) {
      return n;
    }
  }
  return fallback;
}

function parseExplicitFollowedField(raw: Record<string, Object>): boolean | undefined {
  const v: Object | undefined = raw['is_followed'];
  if (v === undefined || v === null) {
    return undefined;
  }
  if (typeof v === 'boolean') {
    return v;
  }
  const n: number = asNum(v, -1);
  if (n === 1) {
    return true;
  }
  if (n === 0) {
    return false;
  }
  return undefined;
}

/**
 * 判断推荐角标文案是否属于「已关注该视频作者」类标签：
 * - 精准匹配「已关注」「新关注」「已关注UP」「已关注的UP」「关注的UP」；
 * - 严格排除「关注直播」「你的关注也看过」「关注的人赞过」等非作者关注标签。
 */
export function isFollowBadgeText(raw: string | undefined): boolean {
  if (raw === undefined) {
    return false;
  }
  const clean: string = raw.trim();
  if (clean === '') {
    return false;
  }
  return clean === '已关注' ||
    clean === '新关注' ||
    clean === '已关注UP' ||
    clean === '已关注的UP' ||
    clean === '关注的UP';
}

/**
 * 解析 Web 推荐流（/x/web-interface/wbi/index/top/feed/rcmd）及标准视频对象中的关注关系与推荐角标：
 * - 兼容 `is_followed` (0/1/boolean)、`rcmd_reason.reason_type === 1`（服务端经常返回空 content）与 `rcmd_reason.content`；
 * - 兼容 `rcmd_reason` 为纯字符串或对象两种结构；
 * - 将关注信号提升至独立 `explicitFollowed`，并从 `cleanBadgeText` 剥离重复的「已关注」文案。
 */
export function extractWebFollowAndBadge(raw: Record<string, Object> | null): RawFollowReasonExtraction {
  if (raw === null) {
    return { explicitFollowed: undefined, cleanBadgeText: '', hadFollowReason: false };
  }
  let explicitFollowed: boolean | undefined = parseExplicitFollowedField(raw);
  let hadFollowReason: boolean = false;
  let cleanBadgeText: string = '';

  const rawRcmd: Object | undefined = raw['rcmd_reason'];
  if (typeof rawRcmd === 'string') {
    const s: string = rawRcmd.trim();
    if (isFollowBadgeText(s)) {
      hadFollowReason = true;
      explicitFollowed = true;
    } else {
      cleanBadgeText = s;
    }
  } else {
    const rcmdObj: Record<string, Object> | null = asObj(rawRcmd);
    if (rcmdObj !== null) {
      const reasonType: number = Math.floor(asNum(rcmdObj['reason_type'], 0));
      const content: string = asStr(rcmdObj['content']).trim();
      if (reasonType === 1) {
        hadFollowReason = true;
        explicitFollowed = true;
      }
      if (isFollowBadgeText(content)) {
        hadFollowReason = true;
        explicitFollowed = true;
      } else if (content !== '') {
        cleanBadgeText = content;
      }
    }
  }

  return {
    explicitFollowed: explicitFollowed,
    cleanBadgeText: cleanBadgeText,
    hadFollowReason: hadFollowReason
  };
}

/**
 * 解析 App 推荐流（/x/v2/feed/index）卡片中的关注关系与推荐角标：
 * - 依次兼容 `is_followed`、`rcmd_reason_style`（text / reason_type）、`rcmd_reason`（string / object）与 `badge_style`；
 * - 将关注文案剥离为独立 `explicitFollowed`，避免与顶部「已关注」角标重复渲染，同时保留高赞/热播等次级理由。
 */
export function extractAppFollowAndBadge(obj: Record<string, Object> | null): RawFollowReasonExtraction {
  if (obj === null) {
    return { explicitFollowed: undefined, cleanBadgeText: '', hadFollowReason: false };
  }
  let explicitFollowed: boolean | undefined = parseExplicitFollowedField(obj);
  let hadFollowReason: boolean = false;
  let cleanBadgeText: string = '';

  const considerText = (text: string): void => {
    const clean: string = text.trim();
    if (clean === '') {
      return;
    }
    if (isFollowBadgeText(clean)) {
      hadFollowReason = true;
      explicitFollowed = true;
      return;
    }
    if (cleanBadgeText === '') {
      cleanBadgeText = clean;
    }
  };

  const rcmdStyle: Record<string, Object> | null = asObj(obj['rcmd_reason_style']);
  if (rcmdStyle !== null) {
    if (Math.floor(asNum(rcmdStyle['reason_type'], 0)) === 1) {
      hadFollowReason = true;
      explicitFollowed = true;
    }
    considerText(asStr(rcmdStyle['text']));
  }

  const rawRcmd: Object | undefined = obj['rcmd_reason'];
  if (typeof rawRcmd === 'string') {
    considerText(rawRcmd);
  } else {
    const rcmdObj: Record<string, Object> | null = asObj(rawRcmd);
    if (rcmdObj !== null) {
      if (Math.floor(asNum(rcmdObj['reason_type'], 0)) === 1) {
        hadFollowReason = true;
        explicitFollowed = true;
      }
      considerText(asStr(rcmdObj['content'] ?? rcmdObj['text']));
    }
  }

  const badgeStyle: Record<string, Object> | null = asObj(obj['badge_style']);
  if (badgeStyle !== null) {
    considerText(asStr(badgeStyle['text']));
  }

  return {
    explicitFollowed: explicitFollowed,
    cleanBadgeText: cleanBadgeText,
    hadFollowReason: hadFollowReason
  };
}

/**
 * 解析 B 站批量关系查询接口 `/x/relation/relations?fids=...` 的 `data` 对象：
 * - `attribute === 2`（已关注）或 `attribute === 6`（已互粉）记为 `true`；
 * - 若 `data` 为合法字典对象，未出现在字典内或 `attribute` 为其他值的待查 mid 记为 `false`；
 * - 若 `data` 为 null/非对象（异常降级态），返回空 Map，不误清现有缓存。
 */
export function parseBatchRelationsData(
  rawData: Object | undefined | null,
  queriedMids: number[]
): Map<number, boolean> {
  const out: Map<number, boolean> = new Map<number, boolean>();
  const dataObj: Record<string, Object> | null = asObj(rawData);
  if (dataObj === null) {
    return out;
  }
  for (let i = 0; i < queriedMids.length; i++) {
    const mid: number = Math.floor(queriedMids[i]);
    if (!Number.isFinite(mid) || mid <= 0) {
      continue;
    }
    const entry: Record<string, Object> | null = asObj(dataObj[String(mid)]);
    const attr: number = entry !== null ? Math.floor(asNum(entry['attribute'], 0)) : 0;
    out.set(mid, attr === 2 || attr === 6);
  }
  return out;
}

/**
 * 全站「已关注 UP 主」状态融合与首页推荐角标统一决策引擎（零 HarmonyOS SDK 依赖）：
 * - 按账号指纹（authTag）严格隔离内存关注表与权威校验时间戳，登出或切号即时清空防串号；
 * - 统一融合 Web `is_followed` / `reason_type=1`、App 推荐理由、本地持久化关注集、批量 `/x/relation/relations` 权威核验
 *   以及用户在播放页/UP空间/Story/关注列表/账号拉黑内的即时关系变更（带 30 秒本地防回弹保护）；
 * - 通过 `StorageKeys.FOLLOW_UP_REV` 驱动在屏卡片原位响应式刷新，不重建 ForEach 行、零封面闪烁。
 */
export class FollowedUpLabel {
  private static activeAuthTag: string = '';
  private static followMap: Map<number, boolean> = new Map<number, boolean>();
  private static verifiedAtMap: Map<number, number> = new Map<number, number>();
  private static userOverrideMap: Map<number, UserFollowOverride> = new Map<number, UserFollowOverride>();
  private static hydratedFromPrefs: boolean = false;
  private static revSeq: number = 1;

  private static bumpRev(): void {
    FollowedUpLabel.revSeq += 1;
    AppStorage.setOrCreate(StorageKeys.FOLLOW_UP_REV, FollowedUpLabel.revSeq);
  }

  private static isValidLoginTag(authTag: string): boolean {
    const clean: string = authTag.trim();
    return clean !== '' && clean !== 'guest';
  }

  private static isGuardedByUserAction(mid: number, nowMs: number): boolean {
    const ov: UserFollowOverride | undefined = FollowedUpLabel.userOverrideMap.get(mid);
    if (ov === undefined) {
      return false;
    }
    if ((nowMs - ov.at) <= FOLLOW_LOCAL_GUARD_MS) {
      return true;
    }
    FollowedUpLabel.userOverrideMap.delete(mid);
    return false;
  }

  /** 对齐当前账号作用域；账号变更或登出时清空内存缓存并通知界面重算 */
  static syncAccountScope(authTag: string): boolean {
    const norm: string = authTag.trim();
    if (FollowedUpLabel.activeAuthTag === norm) {
      return false;
    }
    FollowedUpLabel.activeAuthTag = norm;
    FollowedUpLabel.followMap.clear();
    FollowedUpLabel.verifiedAtMap.clear();
    FollowedUpLabel.userOverrideMap.clear();
    FollowedUpLabel.hydratedFromPrefs = false;
    FollowedUpLabel.bumpRev();
    return true;
  }

  static isHydratedFor(authTag: string): boolean {
    const norm: string = authTag.trim();
    return FollowedUpLabel.activeAuthTag === norm && FollowedUpLabel.hydratedFromPrefs;
  }

  /** 将本地持久化的已关注 mid 列表注入当前账号内存表（不覆盖已有权威状态，不标记 verifiedAt 以便后台纠偏） */
  static hydrateFromStoredMids(authTag: string, mids: number[]): void {
    const norm: string = authTag.trim();
    FollowedUpLabel.syncAccountScope(norm);
    if (!FollowedUpLabel.isValidLoginTag(norm)) {
      FollowedUpLabel.hydratedFromPrefs = true;
      return;
    }
    let changed: boolean = false;
    for (let i = 0; i < mids.length; i++) {
      const mid: number = Math.floor(mids[i]);
      if (Number.isFinite(mid) && mid > 0 && !FollowedUpLabel.followMap.has(mid)) {
        FollowedUpLabel.followMap.set(mid, true);
        changed = true;
      }
    }
    FollowedUpLabel.hydratedFromPrefs = true;
    if (changed) {
      FollowedUpLabel.bumpRev();
    }
  }

  /** 记录正向关注信号（来自推荐流 `is_followed=1` / 动态顶部栏 / 关注列表等），遵守用户刚取关的本地保护窗 */
  static rememberPositiveFollow(authTag: string, mid: number, nowMs: number = Date.now()): boolean {
    const norm: string = authTag.trim();
    const cleanMid: number = Math.floor(mid);
    if (!FollowedUpLabel.isValidLoginTag(norm) || !Number.isFinite(cleanMid) || cleanMid <= 0) {
      return false;
    }
    FollowedUpLabel.syncAccountScope(norm);
    if (FollowedUpLabel.isGuardedByUserAction(cleanMid, nowMs)) {
      return false;
    }
    if (FollowedUpLabel.followMap.get(cleanMid) === true) {
      return false;
    }
    FollowedUpLabel.followMap.set(cleanMid, true);
    FollowedUpLabel.bumpRev();
    return true;
  }

  /** 批量记录已关注 UP 主列表（可选标记为已权威校验） */
  static rememberFollowedMids(
    authTag: string,
    mids: number[],
    markVerified: boolean = false,
    nowMs: number = Date.now()
  ): boolean {
    const norm: string = authTag.trim();
    if (!FollowedUpLabel.isValidLoginTag(norm) || mids.length === 0) {
      return false;
    }
    FollowedUpLabel.syncAccountScope(norm);
    let changed: boolean = false;
    for (let i = 0; i < mids.length; i++) {
      const cleanMid: number = Math.floor(mids[i]);
      if (!Number.isFinite(cleanMid) || cleanMid <= 0) {
        continue;
      }
      if (FollowedUpLabel.isGuardedByUserAction(cleanMid, nowMs)) {
        continue;
      }
      if (markVerified) {
        FollowedUpLabel.verifiedAtMap.set(cleanMid, nowMs);
      }
      if (FollowedUpLabel.followMap.get(cleanMid) !== true) {
        FollowedUpLabel.followMap.set(cleanMid, true);
        changed = true;
      }
    }
    if (changed) {
      FollowedUpLabel.bumpRev();
    }
    return changed;
  }

  /** 记录单条权威关系结果（来自 `/x/relation` / `/x/relation/relations` / `/x/web-interface/card` / `/x/space/wbi/acc/info`） */
  static rememberAuthoritativeRelation(
    authTag: string,
    mid: number,
    followed: boolean,
    nowMs: number = Date.now()
  ): boolean {
    const norm: string = authTag.trim();
    const cleanMid: number = Math.floor(mid);
    if (!FollowedUpLabel.isValidLoginTag(norm) || !Number.isFinite(cleanMid) || cleanMid <= 0) {
      return false;
    }
    FollowedUpLabel.syncAccountScope(norm);
    if (FollowedUpLabel.isGuardedByUserAction(cleanMid, nowMs)) {
      return false;
    }
    FollowedUpLabel.verifiedAtMap.set(cleanMid, nowMs);
    const prev: boolean | undefined = FollowedUpLabel.followMap.get(cleanMid);
    if (prev === followed) {
      return false;
    }
    FollowedUpLabel.followMap.set(cleanMid, followed);
    FollowedUpLabel.bumpRev();
    return true;
  }

  /** 批量写入权威关系结果，仅触发单次 UI 刷新并返回持久化增删差量 */
  static rememberBatchAuthoritativeRelations(
    authTag: string,
    results: Map<number, boolean>,
    nowMs: number = Date.now()
  ): FollowBatchSyncDelta {
    const added: number[] = [];
    const removed: number[] = [];
    const norm: string = authTag.trim();
    if (!FollowedUpLabel.isValidLoginTag(norm) || results.size === 0) {
      return { changed: false, added: added, removed: removed };
    }
    FollowedUpLabel.syncAccountScope(norm);
    let changed: boolean = false;
    results.forEach((followed: boolean, rawMid: number) => {
      const cleanMid: number = Math.floor(rawMid);
      if (!Number.isFinite(cleanMid) || cleanMid <= 0) {
        return;
      }
      if (FollowedUpLabel.isGuardedByUserAction(cleanMid, nowMs)) {
        return;
      }
      FollowedUpLabel.verifiedAtMap.set(cleanMid, nowMs);
      const prev: boolean | undefined = FollowedUpLabel.followMap.get(cleanMid);
      if (prev !== followed) {
        FollowedUpLabel.followMap.set(cleanMid, followed);
        changed = true;
      }
      if (followed) {
        added.push(cleanMid);
      } else {
        removed.push(cleanMid);
      }
    });
    if (changed) {
      FollowedUpLabel.bumpRev();
    }
    return { changed: changed, added: added, removed: removed };
  }

  /** 记录用户在本端主动关注/取关/拉黑的操作（立即生效并开启 30 秒本地防回弹护盾） */
  static markUserRelationChange(
    authTag: string,
    mid: number,
    followed: boolean,
    nowMs: number = Date.now()
  ): void {
    const norm: string = authTag.trim();
    const cleanMid: number = Math.floor(mid);
    if (!FollowedUpLabel.isValidLoginTag(norm) || !Number.isFinite(cleanMid) || cleanMid <= 0) {
      return;
    }
    FollowedUpLabel.syncAccountScope(norm);
    FollowedUpLabel.userOverrideMap.set(cleanMid, { followed: followed, at: nowMs });
    FollowedUpLabel.verifiedAtMap.set(cleanMid, nowMs);
    const prev: boolean | undefined = FollowedUpLabel.followMap.get(cleanMid);
    FollowedUpLabel.followMap.set(cleanMid, followed);
    if (prev !== followed) {
      FollowedUpLabel.bumpRev();
    }
  }

  static clearAll(): void {
    FollowedUpLabel.activeAuthTag = '';
    FollowedUpLabel.followMap.clear();
    FollowedUpLabel.verifiedAtMap.clear();
    FollowedUpLabel.userOverrideMap.clear();
    FollowedUpLabel.hydratedFromPrefs = false;
    FollowedUpLabel.bumpRev();
  }

  static getCachedState(authTag: string, mid: number): boolean | undefined {
    const norm: string = authTag.trim();
    const cleanMid: number = Math.floor(mid);
    if (!FollowedUpLabel.isValidLoginTag(norm) || FollowedUpLabel.activeAuthTag !== norm || cleanMid <= 0) {
      return undefined;
    }
    return FollowedUpLabel.followMap.get(cleanMid);
  }

  static isKnownFollowed(authTag: string, mid: number): boolean {
    return FollowedUpLabel.getCachedState(authTag, mid) === true;
  }

  /** 过滤出尚未在 TTL 内通过权威关系接口校验过的合法 mid 列表 */
  static filterUnverifiedMids(
    authTag: string,
    mids: number[],
    ttlMs: number = FOLLOW_VERIFY_TTL_MS,
    nowMs: number = Date.now()
  ): number[] {
    const norm: string = authTag.trim();
    if (!FollowedUpLabel.isValidLoginTag(norm) || mids.length === 0) {
      return [];
    }
    FollowedUpLabel.syncAccountScope(norm);
    const out: number[] = [];
    const seen: Set<number> = new Set<number>();
    for (let i = 0; i < mids.length; i++) {
      const mid: number = Math.floor(mids[i]);
      if (!Number.isFinite(mid) || mid <= 0 || seen.has(mid)) {
        continue;
      }
      seen.add(mid);
      const verifiedAt: number | undefined = FollowedUpLabel.verifiedAtMap.get(mid);
      if (verifiedAt === undefined || (nowMs - verifiedAt) > ttlMs) {
        out.push(mid);
      }
    }
    return out;
  }

  /** 收集列表中尚未在 TTL 内通过权威关系接口校验过的非直播 UP 主 mid */
  static collectUnverifiedMids(
    authTag: string,
    items: VideoCardItem[],
    ttlMs: number = FOLLOW_VERIFY_TTL_MS,
    nowMs: number = Date.now()
  ): number[] {
    const rawMids: number[] = [];
    for (let i = 0; i < items.length; i++) {
      const it: VideoCardItem = items[i];
      if (!it.isLive && it.ownerMid > 0) {
        rawMids.push(it.ownerMid);
      }
    }
    return FollowedUpLabel.filterUnverifiedMids(authTag, rawMids, ttlMs, nowMs);
  }

  /** 统一判定卡片当前是否应展示「已关注」角标（实时合并本地权威状态与卡片快照字段） */
  static resolveCardFollowState(item: VideoCardItem, opts: FollowBadgeResolveOptions): boolean {
    if (!opts.enableFollowBadge || !opts.showRcmdReason || opts.guestRcmdMode) {
      return false;
    }
    if (!FollowedUpLabel.isValidLoginTag(opts.authTag) || item.isLive) {
      return false;
    }
    const cached: boolean | undefined = FollowedUpLabel.getCachedState(opts.authTag, item.ownerMid);
    if (cached !== undefined) {
      return cached;
    }
    return item.isFollowed === true || isFollowBadgeText(item.badgeText);
  }

  /** 统一计算封面左上角次级非关注推荐理由文案（剥离已关注、充电专属、竖屏，保留 TOP 榜与万赞等） */
  static resolveCardSecondaryBadgeText(
    item: VideoCardItem,
    showRcmdReason: boolean,
    isChargeBadgeText: boolean
  ): string {
    if (item.isLive) {
      return '';
    }
    const clean: string = item.badgeText.trim();
    if (clean === '' || clean === '竖屏' || isChargeBadgeText || isFollowBadgeText(clean)) {
      return '';
    }
    if (clean.startsWith('TOP ')) {
      return clean;
    }
    return showRcmdReason ? clean : '';
  }

  /**
   * 首页推荐/全站卡片封面左上角角标统一排版决策：
   * - 任何布局（list / grid2 / grid3 / large / hero）下，只要满足条件即一致展示「已关注」，彻底消除同屏有的显示有的不显示；
   * - 同时兼顾空间预算：紧凑小图与三列模式自动切换紧凑胶囊并限制最多 2 枚角标，杜绝遮挡或溢出。
   */
  static resolveTopLeftBadges(item: VideoCardItem, opts: TopLeftBadgePlanOptions): TopLeftBadgePlan {
    const showCharge: boolean = opts.isChargeCard;
    const showFollow: boolean = FollowedUpLabel.resolveCardFollowState(item, {
      authTag: opts.authTag,
      guestRcmdMode: opts.guestRcmdMode,
      showRcmdReason: opts.showRcmdReason,
      enableFollowBadge: opts.enableFollowBadge
    });
    const rawSecondary: string = FollowedUpLabel.resolveCardSecondaryBadgeText(
      item,
      opts.showRcmdReason,
      opts.isChargeBadgeText
    );

    if (opts.compactGrid) {
      return {
        showCharge: showCharge,
        chargeCompact: true,
        showFollow: showFollow,
        followCompact: true,
        secondaryBadgeText: ''
      };
    }

    if (opts.isCompactCover) {
      return {
        showCharge: showCharge,
        chargeCompact: true,
        showFollow: showFollow,
        followCompact: showCharge,
        secondaryBadgeText: (showCharge || showFollow) ? '' : rawSecondary
      };
    }

    if (showCharge && showFollow) {
      return {
        showCharge: true,
        chargeCompact: opts.coverWidthVp > 0 && opts.coverWidthVp < 188,
        showFollow: true,
        followCompact: false,
        secondaryBadgeText: ''
      };
    }

    return {
      showCharge: showCharge,
      chargeCompact: false,
      showFollow: showFollow,
      followCompact: false,
      secondaryBadgeText: rawSecondary
    };
  }
}
