import {
  AccountProfile,
  LiveDanmakuMsg,
  LiveQualityOption,
  LiveSuperChatMsg,
  SavedAccountEntry
} from '../../common/Types';

export const DEFAULT_LIVE_QUALITIES: LiveQualityOption[] = [
  { qn: 10000, desc: '原画' },
  { qn: 400, desc: '蓝光' },
  { qn: 250, desc: '超清' },
  { qn: 150, desc: '高清' },
  { qn: 80, desc: '流畅' }
];

function liveQualityFallbackLabel(qn: number): string {
  if (qn === 30000) {
    return '杜比';
  }
  if (qn === 20000) {
    return '4K';
  }
  if (qn === 15000) {
    return '2K';
  }
  if (qn === 10000) {
    return '原画';
  }
  if (qn === 400) {
    return '蓝光';
  }
  if (qn === 250) {
    return '超清';
  }
  if (qn === 150) {
    return '高清';
  }
  if (qn === 80) {
    return '流畅';
  }
  return qn > 0 ? String(qn) : '自动';
}

function formatCompactCount(n: number): string {
  if (!Number.isFinite(n) || n <= 0) {
    return '0';
  }
  if (n >= 100000000) {
    return (n / 100000000).toFixed(1).replace(/\.0$/, '') + '亿';
  }
  if (n >= 10000) {
    return (n / 10000).toFixed(1).replace(/\.0$/, '') + '万';
  }
  return String(Math.floor(n));
}

export function resolveLiveQualityOptions(liveQualities: LiveQualityOption[]): LiveQualityOption[] {
  return liveQualities.length > 0 ? liveQualities : DEFAULT_LIVE_QUALITIES;
}

export function resolveLiveQualityBadge(liveQualities: LiveQualityOption[], currentQn: number): string {
  for (let i = 0; i < liveQualities.length; i++) {
    if (liveQualities[i].qn === currentQn && liveQualities[i].desc !== '') {
      return liveQualities[i].desc;
    }
  }
  return liveQualityFallbackLabel(currentQn);
}

export function isLiveDanmakuBlocked(
  msg: LiveDanmakuMsg,
  blockedWords: string[],
  blockedHashes: string[]
): boolean {
  if (msg.isSelf === true) {
    return false;
  }
  if (msg.uid > 0 && blockedHashes.length > 0) {
    const uidKey: string = 'live_' + String(msg.uid);
    if (blockedHashes.indexOf(uidKey) >= 0) {
      return true;
    }
  }
  if (blockedWords.length > 0) {
    const low: string = msg.content.toLowerCase();
    for (let i = 0; i < blockedWords.length; i++) {
      const w: string = blockedWords[i].trim().toLowerCase();
      if (w !== '' && low.indexOf(w) >= 0) {
        return true;
      }
    }
  }
  return false;
}

export function mergeLiveSuperChat(
  existing: LiveSuperChatMsg[],
  incoming: LiveSuperChatMsg,
  nowMs: number,
  dismissedIds: Set<string>,
  ttlMs: number = 8000,
  maxItems: number = 20
): LiveSuperChatMsg[] {
  if (dismissedIds.has(incoming.id)) {
    return existing;
  }
  const stamped: LiveSuperChatMsg = {
    id: incoming.id,
    uname: incoming.uname,
    uid: incoming.uid,
    face: incoming.face,
    price: incoming.price,
    message: incoming.message,
    bgColor: incoming.bgColor,
    timeSec: incoming.timeSec,
    expiresAtMs: nowMs + ttlMs
  };
  const nextSc: LiveSuperChatMsg[] = [stamped];
  for (let i = 0; i < existing.length; i++) {
    const old: LiveSuperChatMsg = existing[i];
    if (old.id !== stamped.id && (old.expiresAtMs === undefined || old.expiresAtMs > nowMs)) {
      nextSc.push(old);
      if (nextSc.length >= maxItems) {
        break;
      }
    }
  }
  return nextSc;
}

export function pruneExpiredLiveSuperChats(list: LiveSuperChatMsg[], nowMs: number): LiveSuperChatMsg[] {
  const out: LiveSuperChatMsg[] = [];
  for (let i = 0; i < list.length; i++) {
    const sc: LiveSuperChatMsg = list[i];
    if (sc.expiresAtMs === undefined || sc.expiresAtMs > nowMs) {
      out.push(sc);
    }
  }
  return out;
}

export function computeLiveAnchorSubtitle(
  areaName: string,
  ownerFans: number,
  roomTitle: string,
  anchorName: string,
  anchorMid: number
): string {
  const parts: string[] = [];
  if (areaName !== '') {
    parts.push(areaName);
  }
  if (ownerFans >= 0) {
    parts.push(formatCompactCount(ownerFans) + '粉丝');
  }
  if (parts.length > 0) {
    return parts.join(' · ');
  }
  const cleanTitle: string = roomTitle.trim();
  if (cleanTitle !== '' && cleanTitle !== anchorName) {
    return cleanTitle;
  }
  return anchorMid > 0 ? '点击查看主播个人主页' : '正在加载主播信息...';
}

export interface LiveChatRowMetrics {
  contentFontSize: number;
  lineHeight: number;
  medalFontSize: number;
  medalHeight: number;
  medalPadH: number;
  rowGap: number;
  rowPadH: number;
  rowPadV: number;
}

/**
 * 统一直播聊天弹幕流单行排版几何度量：
 * - 将粉丝勋章高度严格锚定在首行 `lineHeight` 之内（搭配 `fp` 槽位与正文 `halfLeading(true)`），
 *   确保直板 / 折叠双栏 / 阔屏及不同字体档位（11-18）下粉丝牌、昵称与弹幕首行中心严格共线零错位。
 */
export function resolveLiveChatRowMetrics(
  rawFontSize: number,
  isCompactSplit: boolean
): LiveChatRowMetrics {
  const safeFs: number = Number.isFinite(rawFontSize) ? rawFontSize : 13;
  const contentFontSize: number = Math.max(11, Math.min(18, Math.round(safeFs * 2) / 2));
  const lineHeight: number = Math.max(contentFontSize + 5, Math.round(contentFontSize * 1.44));
  const medalFontSize: number = Math.max(9, Math.min(11.5, Math.round((contentFontSize * 0.74) * 2) / 2));
  const medalHeight: number = Math.max(14, Math.min(lineHeight - 2, Math.round(medalFontSize + 5.5)));
  return {
    contentFontSize: contentFontSize,
    lineHeight: lineHeight,
    medalFontSize: medalFontSize,
    medalHeight: medalHeight,
    medalPadH: isCompactSplit ? 4.5 : 5,
    rowGap: isCompactSplit ? 5 : 6,
    rowPadH: isCompactSplit ? 8 : 10,
    rowPadV: 6
  };
}

export function formatLiveMedalBadge(medalName: string, medalLevel: number): string {
  const name: string = medalName.trim();
  const level: number = Number.isFinite(medalLevel) ? Math.floor(medalLevel) : 0;
  if (name === '' || level <= 0) {
    return '';
  }
  return name + ' ' + String(level);
}

export function formatLiveSenderPrefix(uname: string): string {
  const clean: string = uname.trim();
  return (clean !== '' ? clean : '观众') + '：';
}

export interface LiveSelfSenderInput {
  responseUname?: string;
  responseUid?: number;
  responseMedalName?: string;
  responseMedalLevel?: number;
  cookieMid: number;
  cachedProfile: AccountProfile | null;
  savedAccounts: SavedAccountEntry[];
  sessionUid?: number;
  sessionUname?: string;
  sessionMedalName?: string;
  sessionMedalLevel?: number;
}

export interface LiveSelfSenderIdentity {
  uname: string;
  uid: number;
  medalName: string;
  medalLevel: number;
}

function isUsableLiveSelfUname(raw?: string): boolean {
  if (raw === undefined) {
    return false;
  }
  const clean: string = raw.trim();
  if (clean === '') {
    return false;
  }
  return clean !== '我' && clean !== '观众' && clean !== '点击登录 B 站账号';
}

/**
 * 解析当前已登录账号发送直播弹幕/表情时应展示的真实发送者身份（昵称、UID 与粉丝牌）：
 * 1. 优先采用 `/msg/send` 响应自带的 `mode_info.user` 权威字段（与后续 WS `DANMU_MSG` 完全一致）；
 * 2. 其次采用本场直播已通过同 UID 的 WS 回推或历史弹幕确认的最新昵称（覆盖刚改名场景）；
 * 3. 再次读取与当前 `mid` 严格匹配的本地 `cachedProfile` 与多账号缓存 `savedAccounts`（覆盖冷启动直入与刚切号窗口）；
 * 4. 仅在所有来源均不可用时才兜底 `'我'`，彻底消除发送时先显示「我」再闪变为自己 ID 的跳变。
 */
export function resolveLiveSelfSenderIdentity(input: LiveSelfSenderInput): LiveSelfSenderIdentity {
  const respUid: number = input.responseUid !== undefined && Number.isFinite(input.responseUid) && input.responseUid > 0
    ? Math.floor(input.responseUid)
    : 0;
  const cookieMid: number = Number.isFinite(input.cookieMid) && input.cookieMid > 0
    ? Math.floor(input.cookieMid)
    : 0;
  const cached: AccountProfile | null = input.cachedProfile;
  const cachedMid: number = cached !== null && cached.isLogin && Number.isFinite(cached.mid) && cached.mid > 0
    ? Math.floor(cached.mid)
    : 0;
  const uid: number = respUid > 0 ? respUid : (cookieMid > 0 ? cookieMid : cachedMid);

  const sessionMid: number = input.sessionUid !== undefined && Number.isFinite(input.sessionUid) && input.sessionUid > 0
    ? Math.floor(input.sessionUid)
    : 0;
  const sessionMatchesAccount: boolean = uid <= 0 || sessionMid <= 0 || sessionMid === uid;

  let uname: string = '';
  if (isUsableLiveSelfUname(input.responseUname)) {
    uname = input.responseUname!.trim();
  }
  if (uname === '' && sessionMatchesAccount && isUsableLiveSelfUname(input.sessionUname)) {
    uname = input.sessionUname!.trim();
  }
  if (
    uname === '' &&
    cached !== null &&
    cached.isLogin &&
    cachedMid > 0 &&
    (uid <= 0 || cachedMid === uid) &&
    isUsableLiveSelfUname(cached.uname)
  ) {
    uname = cached.uname.trim();
  }
  if (uname === '' && uid > 0) {
    for (let i = 0; i < input.savedAccounts.length; i++) {
      const acc: SavedAccountEntry = input.savedAccounts[i];
      if (Math.floor(acc.mid) === uid && isUsableLiveSelfUname(acc.uname)) {
        uname = acc.uname.trim();
        break;
      }
    }
  }
  if (uname === '') {
    uname = '我';
  }

  let medalName: string = '';
  let medalLevel: number = 0;
  const respMedalName: string = input.responseMedalName !== undefined ? input.responseMedalName.trim() : '';
  const respMedalLevel: number = input.responseMedalLevel !== undefined && Number.isFinite(input.responseMedalLevel)
    ? Math.floor(input.responseMedalLevel)
    : 0;
  if (respMedalName !== '' && respMedalLevel > 0) {
    medalName = respMedalName;
    medalLevel = respMedalLevel;
  } else if (sessionMatchesAccount) {
    const sessMedalName: string = input.sessionMedalName !== undefined ? input.sessionMedalName.trim() : '';
    const sessMedalLevel: number = input.sessionMedalLevel !== undefined && Number.isFinite(input.sessionMedalLevel)
      ? Math.floor(input.sessionMedalLevel)
      : 0;
    if (sessMedalName !== '' && sessMedalLevel > 0) {
      medalName = sessMedalName;
      medalLevel = sessMedalLevel;
    }
  }

  return {
    uname: uname,
    uid: uid,
    medalName: medalName,
    medalLevel: medalLevel
  };
}
