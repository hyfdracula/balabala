/**
 * B 站账号黑名单与本地屏蔽协同纯逻辑引擎（零 HarmonyOS SDK 依赖，支持 Node 秒级回归单测）：
 * - 统一规范同步策略（默认 local_only 仅本地，支持 ask 拉黑时二次确认选择本地或同步 B 站账号）；
 * - 提供 B 站 /x/relation/modify（act=5 拉黑 / act=6 取消拉黑 / act=1 关注）的幂等状态码判定、
 *   错误码可读文案映射与前校验（防未登录、防自拉黑）；
 * - 维护按当前登录 mid 隔离的 20 秒本地写后防回弹缓存，避免拉黑/取消拉黑后服务端缓存延迟回弹；
 * - 提供远端黑名单导入本地去重合并、失败回退结算与跨页 AppStorage 事件编解码。
 */

import { AccountBlacklistMtimeLike } from '../filter/LocalBlacklistHelper';

export type AccountBlockSyncMode = 'local_only' | 'ask';

export interface LocalBlockedUpLike {
  mid: number;
  name: string;
}

export interface AccountBlacklistUserItem extends AccountBlacklistMtimeLike {
  mid: number;
  uname: string;
  face: string;
  sign: string;
  mtime: number;
}

export interface AccountBlacklistActionResult {
  ok: boolean;
  code: number;
  blocked: boolean;
  alreadySynced: boolean;
  message: string;
  isQuotaFull: boolean;
  isRiskControl: boolean;
}

export interface AccountBlacklistPageResult {
  items: AccountBlacklistUserItem[];
  total: number;
  page: number;
  pageSize: number;
  hasMore: boolean;
  ok: boolean;
  code: number;
  message: string;
}

export interface UserRelationStatusResult {
  ok: boolean;
  mid: number;
  attribute: number;
  isFollowed: boolean;
  isMutual: boolean;
  isBlacklisted: boolean;
}

export interface AccountBlacklistGuardCheck {
  allowed: boolean;
  reason: string;
}

export interface AccountBlacklistChangeEvent {
  mid: number;
  blocked: boolean;
  uname: string;
}

export interface AccountBlacklistImportOutcome {
  added: LocalBlockedUpLike[];
  skippedCount: number;
}

export interface AccountSyncFallbackOutcome {
  finalLocalBlocked: boolean;
  finalAccountBlocked: boolean;
  isErrorToast: boolean;
  toastMessage: string;
}

interface AccountBlacklistCacheEntry {
  blocked: boolean;
  updatedAt: number;
  userTouched: boolean;
}

/** B 站关系接口中代表「已拉黑」的 attribute 常量值 */
export const RELATION_ATTR_BLACKLIST: number = 128;

/** 账号拉黑/取消拉黑后 20 秒内抑制服务端旧缓存回弹（对齐私信/合集订阅 20s 抑制窗口） */
export const ACCOUNT_BLACKLIST_LOCAL_GUARD_MS: number = 20000;

/** 归一化拉黑同步策略，非法或空值回落默认 'local_only'（保持既有习惯零破坏） */
export function normalizeAccountBlockSyncMode(raw: string): AccountBlockSyncMode {
  return raw === 'ask' ? 'ask' : 'local_only';
}

/** 判断关系 attribute 是否为 B 站账号黑名单态 */
export function isAccountBlacklistedAttribute(attr: number): boolean {
  return Number.isFinite(attr) && Math.floor(attr) === RELATION_ATTR_BLACKLIST;
}

/** 客户端前置守卫：校验登录态、目标 mid 合法性与禁止对自己操作 */
export function canModifyAccountBlacklist(
  targetMid: number,
  selfMid: number,
  hasLogin: boolean
): AccountBlacklistGuardCheck {
  if (!hasLogin) {
    return { allowed: false, reason: '请先登录 B 站账号' };
  }
  const cleanTarget: number = Number.isFinite(targetMid) ? Math.floor(targetMid) : 0;
  if (cleanTarget <= 0) {
    return { allowed: false, reason: '无效用户' };
  }
  const cleanSelf: number = Number.isFinite(selfMid) ? Math.floor(selfMid) : 0;
  if (cleanSelf > 0 && cleanTarget === cleanSelf) {
    return { allowed: false, reason: '不能拉黑自己' };
  }
  return { allowed: true, reason: '' };
}

/**
 * B 站 /x/relation/modify（act=5/6）幂等状态码判定：
 * - 拉黑（block=true）时 22120（重复加入黑名单）视为目标态已达成；
 * - 取消拉黑（block=false）时 22005（未设置该属性）视为目标态已达成。
 */
export function isAccountBlacklistIdempotentSuccess(block: boolean, code: number): boolean {
  if (block) {
    return code === 22120;
  }
  return code === 22005;
}

/** 判断错误码是否属于 B 站风控或频控拦截 */
export function isRelationRiskControlError(code: number, statusCode: number): boolean {
  return code === -352 || code === -412 || code === -509 || statusCode === 412;
}

/** 将 B 站 /x/relation/modify 关系操作错误码映射为面向用户的可读提示 */
export function mapRelationErrorMessage(
  code: number,
  statusCode: number,
  serverMessage: string,
  act: number
): string {
  let actionLabel: string = '操作';
  if (act === 1) {
    actionLabel = '关注';
  } else if (act === 2) {
    actionLabel = '取消关注';
  } else if (act === 5) {
    actionLabel = '加入 B 站黑名单';
  } else if (act === 6) {
    actionLabel = '移出 B 站黑名单';
  } else if (act === 7) {
    actionLabel = '移除粉丝';
  }

  if (code === -101) {
    return '请先登录 B 站账号';
  }
  if (code === -111) {
    return '登录校验失效，请重新登录';
  }
  if (code === -352 || code === -412 || statusCode === 412) {
    return actionLabel + '触发 B 站风控校验，请稍后重试';
  }
  if (code === -509) {
    return '操作过于频繁，请稍后再试';
  }
  if (code === 22001) {
    return '不能对自己执行此操作';
  }
  if (code === 22003) {
    return '已将该用户加入 B 站黑名单，请先解除账号拉黑后再关注';
  }
  if (code === 22008) {
    return 'B 站账号黑名单已达人数上限，可先清理部分账号或仅使用本地无限屏蔽';
  }
  if (code === 22013) {
    return '目标账号已注销或不存在，无法执行此操作';
  }
  if (code === 22014 && act === 1) {
    return '已经关注该用户';
  }
  if (code === 22120 && act === 5) {
    return '该用户已在 B 站账号黑名单中';
  }
  if (code === 22005 && act === 6) {
    return '该用户当前不在 B 站账号黑名单中';
  }
  if (statusCode === 0) {
    return '网络异常，请检查网络后重试';
  }
  const cleanMsg: string = serverMessage.trim();
  if (cleanMsg !== '' && cleanMsg !== '0') {
    return cleanMsg;
  }
  return actionLabel + '失败，请稍后重试';
}

/**
 * 结算同步写入 B 站黑名单后的最终本地/账号状态与提示文案：
 * - 远端成功（含幂等 22120）：账号黑名单=true，本地黑名单保持生效；
 * - 远端失败：严格回退账号黑名单状态为 false，若本地已屏蔽则明确告知「已保留本地屏蔽」。
 */
export function resolveRemoteBlockSyncOutcome(
  remoteRes: AccountBlacklistActionResult,
  localApplied: boolean
): AccountSyncFallbackOutcome {
  if (remoteRes.ok) {
    if (remoteRes.alreadySynced) {
      return {
        finalLocalBlocked: localApplied,
        finalAccountBlocked: true,
        isErrorToast: false,
        toastMessage: localApplied
          ? '该用户已在 B 站账号黑名单中，并已加入本地屏蔽'
          : '该用户已在 B 站账号黑名单中'
      };
    }
    return {
      finalLocalBlocked: localApplied,
      finalAccountBlocked: true,
      isErrorToast: false,
      toastMessage: localApplied
        ? '已同步拉黑到 B 站账号，并加入本地屏蔽'
        : '已同步拉黑到 B 站账号黑名单'
    };
  }
  const reason: string = remoteRes.message !== '' ? remoteRes.message : '同步失败，请稍后重试';
  return {
    finalLocalBlocked: localApplied,
    finalAccountBlocked: false,
    isErrorToast: true,
    toastMessage: localApplied
      ? ('同步 B 站黑名单失败：' + reason + '（已保留本地屏蔽）')
      : ('同步 B 站黑名单失败：' + reason)
  };
}

/**
 * 结算移出 B 站账号黑名单后的最终本地/账号状态与提示文案：
 * - 远端成功（含幂等 22005）：账号黑名单=false，按用户选择同步解除或保留本地屏蔽；
 * - 远端失败：严格回退，保持账号黑名单=true 且不误删本地屏蔽。
 */
export function resolveRemoteUnblockOutcome(
  remoteRes: AccountBlacklistActionResult,
  prevLocalBlocked: boolean,
  alsoRemoveLocal: boolean
): AccountSyncFallbackOutcome {
  if (remoteRes.ok) {
    const nextLocal: boolean = alsoRemoveLocal ? false : prevLocalBlocked;
    if (alsoRemoveLocal && prevLocalBlocked) {
      return {
        finalLocalBlocked: false,
        finalAccountBlocked: false,
        isErrorToast: false,
        toastMessage: '已从 B 站账号与本地黑名单移出'
      };
    }
    return {
      finalLocalBlocked: nextLocal,
      finalAccountBlocked: false,
      isErrorToast: false,
      toastMessage: nextLocal
        ? '已移出 B 站账号黑名单（保留本地屏蔽）'
        : '已移出 B 站账号黑名单'
    };
  }
  const reason: string = remoteRes.message !== '' ? remoteRes.message : '移出失败，请稍后重试';
  return {
    finalLocalBlocked: prevLocalBlocked,
    finalAccountBlocked: true,
    isErrorToast: true,
    toastMessage: '移出 B 站黑名单失败：' + reason
  };
}

/** 将 B 站账号黑名单用户去重合并进本地无限黑名单，返回新增列表与跳过数量 */
export function mergeAccountBlacklistToLocalEntries(
  remoteUsers: AccountBlacklistUserItem[],
  existingLocal: LocalBlockedUpLike[],
  legacyBlockedMids: number[] = []
): AccountBlacklistImportOutcome {
  const existingSet: Set<number> = new Set<number>();
  for (let i = 0; i < legacyBlockedMids.length; i++) {
    const m: number = Math.floor(legacyBlockedMids[i]);
    if (m > 0) {
      existingSet.add(m);
    }
  }
  for (let i = 0; i < existingLocal.length; i++) {
    const m: number = Math.floor(existingLocal[i].mid);
    if (m > 0) {
      existingSet.add(m);
    }
  }
  const added: LocalBlockedUpLike[] = [];
  let skipped: number = 0;
  for (let i = 0; i < remoteUsers.length; i++) {
    const u: AccountBlacklistUserItem = remoteUsers[i];
    const cleanMid: number = Number.isFinite(u.mid) ? Math.floor(u.mid) : 0;
    if (cleanMid <= 0 || existingSet.has(cleanMid)) {
      skipped += 1;
      continue;
    }
    existingSet.add(cleanMid);
    added.push({
      mid: cleanMid,
      name: u.uname.trim()
    });
  }
  return {
    added: added,
    skippedCount: skipped
  };
}

/** 编码跨页账号黑名单变更事件，供 AppStorage 轻量广播 */
export function encodeBlacklistChange(mid: number, blocked: boolean, uname: string = ''): string {
  const cleanMid: number = Number.isFinite(mid) ? Math.floor(mid) : 0;
  if (cleanMid <= 0) {
    return '';
  }
  const safeName: string = uname.replace(/[\r\n]/g, ' ').trim();
  return String(cleanMid) + ':' + (blocked ? '1' : '0') + ':' + safeName;
}

/** 解码跨页账号黑名单变更事件 */
export function decodeBlacklistChange(raw: string): AccountBlacklistChangeEvent | null {
  if (raw === '') {
    return null;
  }
  const firstSep: number = raw.indexOf(':');
  if (firstSep <= 0) {
    return null;
  }
  const secondSep: number = raw.indexOf(':', firstSep + 1);
  const midStr: string = raw.substring(0, firstSep);
  const flag: string = secondSep > firstSep
    ? raw.substring(firstSep + 1, secondSep)
    : raw.substring(firstSep + 1);
  const uname: string = secondSep > firstSep ? raw.substring(secondSep + 1) : '';
  const mid: number = Number(midStr);
  if (!Number.isFinite(mid) || mid <= 0 || Math.floor(mid) !== mid) {
    return null;
  }
  if (flag !== '0' && flag !== '1') {
    return null;
  }
  return {
    mid: mid,
    blocked: flag === '1',
    uname: uname
  };
}

/**
 * 跨页共享的 B 站账号黑名单状态缓存（按当前登录账号 selfMid 隔离，内置 20 秒本地写后防回弹保护）。
 */
export class AccountBlacklistCache {
  private readonly entries: Map<string, AccountBlacklistCacheEntry> = new Map<string, AccountBlacklistCacheEntry>();
  private readonly maxEntries: number;
  private readonly guardMs: number;

  constructor(maxEntries: number = 512, guardMs: number = ACCOUNT_BLACKLIST_LOCAL_GUARD_MS) {
    this.maxEntries = Math.max(32, Math.floor(maxEntries));
    this.guardMs = Math.max(0, Math.floor(guardMs));
  }

  private buildKey(selfMid: number, targetMid: number): string {
    const cleanSelf: number = Number.isFinite(selfMid) && selfMid > 0 ? Math.floor(selfMid) : 0;
    const cleanTarget: number = Number.isFinite(targetMid) && targetMid > 0 ? Math.floor(targetMid) : 0;
    if (cleanSelf <= 0 || cleanTarget <= 0) {
      return '';
    }
    return String(cleanSelf) + ':' + String(cleanTarget);
  }

  private pruneIfNeeded(): void {
    while (this.entries.size >= this.maxEntries) {
      const first = this.entries.keys().next();
      if (first.done) {
        break;
      }
      this.entries.delete(first.value);
    }
  }

  /** 记录用户主动拉黑/取消拉黑后的权威状态，开启 20 秒服务端回弹抑制 */
  rememberUserAction(selfMid: number, targetMid: number, blocked: boolean, nowMs: number = Date.now()): void {
    const key: string = this.buildKey(selfMid, targetMid);
    if (key === '') {
      return;
    }
    this.entries.delete(key);
    this.pruneIfNeeded();
    this.entries.set(key, {
      blocked: blocked,
      updatedAt: nowMs,
      userTouched: true
    });
  }

  /** 是否正处于本地主动操作后的 20 秒防回弹抑制窗口内 */
  hasRecentUserOverride(selfMid: number, targetMid: number, nowMs: number = Date.now()): boolean {
    const key: string = this.buildKey(selfMid, targetMid);
    if (key === '') {
      return false;
    }
    const existing: AccountBlacklistCacheEntry | undefined = this.entries.get(key);
    if (existing === undefined || !existing.userTouched) {
      return false;
    }
    return nowMs >= existing.updatedAt && (nowMs - existing.updatedAt) < this.guardMs;
  }

  /** 记录服务端查询返回的拉黑态（若仍在 20 秒防回弹窗口内则保持本地权威值） */
  rememberServerState(selfMid: number, targetMid: number, blocked: boolean, nowMs: number = Date.now()): boolean {
    const key: string = this.buildKey(selfMid, targetMid);
    if (key === '') {
      return blocked;
    }
    const existing: AccountBlacklistCacheEntry | undefined = this.entries.get(key);
    if (existing !== undefined && existing.userTouched && nowMs >= existing.updatedAt && (nowMs - existing.updatedAt) < this.guardMs) {
      return existing.blocked;
    }
    this.entries.delete(key);
    this.pruneIfNeeded();
    this.entries.set(key, {
      blocked: blocked,
      updatedAt: nowMs,
      userTouched: false
    });
    return blocked;
  }

  /** 读取当前缓存态（无记录返回 undefined） */
  getCachedState(selfMid: number, targetMid: number): boolean | undefined {
    const key: string = this.buildKey(selfMid, targetMid);
    if (key === '') {
      return undefined;
    }
    const existing: AccountBlacklistCacheEntry | undefined = this.entries.get(key);
    return existing !== undefined ? existing.blocked : undefined;
  }

  /** 综合本地 20 秒抑制态、服务端态与缓存态计算最终生效值 */
  resolveEffectiveState(
    selfMid: number,
    targetMid: number,
    serverState?: boolean,
    nowMs: number = Date.now()
  ): boolean | undefined {
    const key: string = this.buildKey(selfMid, targetMid);
    if (key === '') {
      return serverState;
    }
    const existing: AccountBlacklistCacheEntry | undefined = this.entries.get(key);
    if (existing !== undefined && existing.userTouched && nowMs >= existing.updatedAt && (nowMs - existing.updatedAt) < this.guardMs) {
      return existing.blocked;
    }
    if (serverState !== undefined) {
      return this.rememberServerState(selfMid, targetMid, serverState, nowMs);
    }
    return existing !== undefined ? existing.blocked : undefined;
  }

  /** 列表拉取去重：过滤掉 20 秒内用户刚移出但服务端尚未刷新的幽灵条目 */
  shouldSuppressListedUser(selfMid: number, targetMid: number, nowMs: number = Date.now()): boolean {
    const key: string = this.buildKey(selfMid, targetMid);
    if (key === '') {
      return false;
    }
    const existing: AccountBlacklistCacheEntry | undefined = this.entries.get(key);
    if (existing === undefined || !existing.userTouched || existing.blocked) {
      return false;
    }
    return nowMs >= existing.updatedAt && (nowMs - existing.updatedAt) < this.guardMs;
  }

  clear(): void {
    this.entries.clear();
  }
}

export const sharedAccountBlacklistCache: AccountBlacklistCache = new AccountBlacklistCache();
