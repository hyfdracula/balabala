import {
  AccountProfile,
  DanmakuItem,
  LiveDanmakuEmote,
  LiveDanmakuMsg,
  LiveEmoteItem,
  LiveQualityOption,
  LiveReplyTarget,
  LiveSuperChatMsg,
  SavedAccountEntry,
  UpSpaceRouteParam,
  VideoCardItem
} from '../../common/Types';
import {
  LiveSendDanmakuOutcome,
  normalizeLiveReplyDisplay,
  sanitizeLiveReplayDmid
} from '../../core/live/LiveEmoteProtocol';
import {
  formatSelfGiftChatContent,
  LiveGiftSentNotice
} from '../../core/live/LiveGiftProtocol';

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

export const LIVE_SENDER_TAP_SUPPRESS_ROW_MS: number = 320;

/**
 * 防止在直播聊天行内点击昵称 Span / Text 或 @提及 直达对方主页时，事件冒泡同时误触发父行点选操作栏。
 */
export function shouldSuppressLiveRowTapAfterSenderTap(
  lastSenderTapMs: number,
  nowMs: number
): boolean {
  if (!Number.isFinite(lastSenderTapMs) || lastSenderTapMs <= 0 || !Number.isFinite(nowMs)) {
    return false;
  }
  const delta: number = nowMs - lastSenderTapMs;
  return delta >= 0 && delta <= LIVE_SENDER_TAP_SUPPRESS_ROW_MS;
}

/**
 * 构建直播间观众 / SC 用户 / 主播跳转个人主页的统一路由参数：
 * - 严格校验 uid 为正整数，拦截未登录脱敏/匿名弹幕（uid <= 0）；
 * - 过滤「观众 / 我 / 老板」等本地占位昵称，避免目标主页首帧短暂闪烁占位文案。
 */
export function buildLiveUserSpaceRoute(
  uid: number,
  uname: string,
  face: string = '',
  preferLiveReplay: boolean = false
): UpSpaceRouteParam | null {
  if (!Number.isFinite(uid) || uid <= 0) {
    return null;
  }
  const safeMid: number = Math.floor(uid);
  if (safeMid <= 0) {
    return null;
  }
  const trimmedName: string = uname.trim();
  const cleanName: string = (trimmedName === '观众' || trimmedName === '我' || trimmedName === '老板')
    ? ''
    : trimmedName;
  return {
    mid: safeMid,
    name: cleanName,
    face: face.trim(),
    initialTab: preferLiveReplay ? 'collection' : undefined,
    preferLiveReplay: preferLiveReplay ? true : undefined
  };
}

/**
 * 直播间内用户缺少有效 UID 时的轻提示文案（区分未登录游客脱敏与匿名/无 UID 消息）。
 */
export function resolveLiveUserProfileUnavailableHint(isLoggedIn: boolean): string {
  return isLoggedIn
    ? '该消息未携带用户ID，暂无法查看个人主页'
    : '登录后即可查看其他用户个人主页';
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

export interface LiveSelfTextDanmakuBundle {
  selfId: string;
  overlay: DanmakuItem;
  chatMsg: LiveDanmakuMsg;
  replyDisplayUname: string;
}

export interface LiveSelfStickerDanmakuBundle {
  selfId: string;
  overlay: DanmakuItem;
  chatMsg: LiveDanmakuMsg;
}

/** 校验并归一化直播间 `@` 回复目标（过滤匿名或空昵称并清洗客户端合成 dmid） */
export function normalizeLiveReplyTargetInput(target: LiveReplyTarget): LiveReplyTarget | null {
  const uid: number = Number.isFinite(target.mid) ? Math.floor(target.mid) : 0;
  const uname: string = target.uname.trim();
  if (uid <= 0 || uname === '') {
    return null;
  }
  return {
    mid: uid,
    uname: uname,
    dmid: sanitizeLiveReplayDmid(target.dmid),
    face: target.face,
    isAnchor: target.isAnchor,
    isSuperChat: target.isSuperChat
  };
}

/** 将实时 WS 直播弹幕转换为视频画布飘屏 DanmakuItem（含 `@` 回复前缀与贴纸/行内表情元数据） */
export function buildLiveWsOverlayDanmakuItem(
  msg: LiveDanmakuMsg,
  inlineUrls?: Record<string, string>
): DanmakuItem {
  const replyDisplay: string = normalizeLiveReplyDisplay(msg.replyMid, msg.replyUname, msg.showReply);
  return {
    id: msg.id,
    progressMs: 0,
    mode: msg.mode !== undefined ? msg.mode : 1,
    fontSize: msg.fontSize !== undefined ? msg.fontSize : 25,
    colorHex: msg.colorHex,
    content: msg.content,
    weight: 10,
    senderHash: msg.uid > 0 ? ('live_' + msg.uid) : '',
    senderName: msg.uname,
    replyUname: replyDisplay !== '' ? replyDisplay : undefined,
    dmType: msg.dmType,
    stickerUrl: msg.sticker !== undefined ? msg.sticker.url : undefined,
    stickerUnique: msg.sticker !== undefined ? msg.sticker.emoticonUnique : undefined,
    stickerWidth: msg.sticker !== undefined ? msg.sticker.width : undefined,
    stickerHeight: msg.sticker !== undefined ? msg.sticker.height : undefined,
    inlineEmoteUrls: inlineUrls
  };
}

/** 构造本人发送普通/带 `@` 回复直播弹幕后的本地画布项与聊天室项（融合 #619 真实身份与 #623 回复元数据） */
export function buildLiveSelfTextDanmakuBundle(
  msg: string,
  sendColorHex: string,
  sendMode: number,
  nowMs: number,
  res: LiveSendDanmakuOutcome,
  selfIdentity: LiveSelfSenderIdentity,
  replyTarget: LiveReplyTarget | null,
  inlineUrls?: Record<string, string>
): LiveSelfTextDanmakuBundle {
  const effReplyMid: number = (res.replyMid !== undefined && res.replyMid > 0)
    ? res.replyMid
    : (replyTarget !== null ? replyTarget.mid : 0);
  const effReplyUname: string = (res.replyUname !== undefined && res.replyUname !== '')
    ? res.replyUname
    : (replyTarget !== null ? replyTarget.uname : '');
  const effShowReply: boolean = res.showReply === true || (effReplyMid > 0 && effReplyUname !== '');
  const selfId: string = res.idStr !== '' ? ('self_live_' + res.idStr) : ('self_live_ts_' + String(nowMs));
  const replyDisplayUname: string = effShowReply && effReplyUname !== '' ? effReplyUname : '';
  const overlay: DanmakuItem = {
    id: selfId,
    progressMs: 0,
    mode: sendMode,
    fontSize: 25,
    colorHex: sendColorHex,
    content: msg,
    weight: 10,
    senderName: selfIdentity.uname,
    replyUname: replyDisplayUname !== '' ? replyDisplayUname : undefined,
    isSelf: true,
    dmType: 0,
    inlineEmoteUrls: inlineUrls
  };
  const chatMsg: LiveDanmakuMsg = {
    id: selfId,
    uname: selfIdentity.uname,
    uid: selfIdentity.uid,
    content: msg,
    colorHex: sendColorHex,
    medalName: selfIdentity.medalName,
    medalLevel: selfIdentity.medalLevel,
    timeSec: Math.floor(nowMs / 1000),
    mode: sendMode,
    fontSize: 25,
    isSelf: true,
    dmType: 0,
    inlineEmotes: res.inlineEmotes,
    dmid: res.idStr !== '' ? res.idStr : undefined,
    replyMid: effReplyMid > 0 ? effReplyMid : undefined,
    replyUname: effReplyUname !== '' ? effReplyUname : undefined,
    showReply: effShowReply ? true : undefined
  };
  return {
    selfId: selfId,
    overlay: overlay,
    chatMsg: chatMsg,
    replyDisplayUname: replyDisplayUname
  };
}

/** 构造本人发送直播贴纸表情后的本地画布项与聊天室项 */
export function buildLiveSelfStickerDanmakuBundle(
  item: LiveEmoteItem,
  unique: string,
  sendColorHex: string,
  sendMode: number,
  nowMs: number,
  res: LiveSendDanmakuOutcome,
  selfIdentity: LiveSelfSenderIdentity
): LiveSelfStickerDanmakuBundle {
  const selfId: string = res.idStr !== '' ? ('self_live_' + res.idStr) : ('self_live_ts_' + String(nowMs));
  const stickerData: LiveDanmakuEmote = {
    url: item.url,
    emoticonUnique: unique,
    emoji: item.emoji,
    width: item.width,
    height: item.height,
    isDynamic: item.isDynamic,
    inPlayerArea: item.inPlayerArea,
    bulgeDisplay: item.bulgeDisplay
  };
  const overlay: DanmakuItem = {
    id: selfId,
    progressMs: 0,
    mode: sendMode,
    fontSize: 25,
    colorHex: sendColorHex,
    content: item.emoji,
    weight: 10,
    senderName: selfIdentity.uname,
    isSelf: true,
    dmType: 1,
    stickerUrl: item.url,
    stickerUnique: unique,
    stickerWidth: item.width,
    stickerHeight: item.height
  };
  const chatMsg: LiveDanmakuMsg = {
    id: selfId,
    uname: selfIdentity.uname,
    uid: selfIdentity.uid,
    content: item.emoji,
    colorHex: sendColorHex,
    medalName: selfIdentity.medalName,
    medalLevel: selfIdentity.medalLevel,
    timeSec: Math.floor(nowMs / 1000),
    mode: sendMode,
    fontSize: 25,
    isSelf: true,
    dmType: 1,
    sticker: stickerData
  };
  return {
    selfId: selfId,
    overlay: overlay,
    chatMsg: chatMsg
  };
}

/** 构造本人投喂直播礼物后的本地聊天室提示消息（融合 #619 真实发送者身份） */
export function buildLiveSelfGiftChatMsg(
  notice: LiveGiftSentNotice,
  selfIdentity: LiveSelfSenderIdentity,
  fallbackNowMs: number
): LiveDanmakuMsg {
  const nowMs: number = notice.sentAtMs > 0 ? notice.sentAtMs : fallbackNowMs;
  return {
    id: 'self_gift_' + String(notice.giftId) + '_' + String(nowMs),
    uname: selfIdentity.uname,
    uid: selfIdentity.uid,
    content: formatSelfGiftChatContent(notice),
    colorHex: '#FEF08A',
    medalName: selfIdentity.medalName,
    medalLevel: selfIdentity.medalLevel,
    timeSec: Math.floor(nowMs / 1000),
    mode: 1,
    fontSize: 25,
    isSelf: true,
    dmType: 0
  };
}

/** 构造直播观看本地历史记录卡片 */
export function buildLiveWatchHistoryCard(
  roomId: number,
  title: string,
  cover: string,
  ownerName: string,
  ownerMid: number,
  ownerFace: string,
  areaName: string,
  liveStatus: number,
  nowSec: number
): VideoCardItem {
  return {
    id: 'local_live_' + roomId,
    bvid: '',
    aid: roomId,
    cid: 0,
    title: title !== '' ? title : ('直播间 ' + roomId),
    cover: cover,
    ownerName: ownerName,
    ownerMid: ownerMid,
    ownerFace: ownerFace,
    viewCount: 0,
    danmakuCount: 0,
    likeCount: 0,
    duration: 0,
    pubdate: nowSec,
    tname: areaName,
    badgeText: liveStatus === 1 ? '直播中' : (liveStatus === 2 ? '轮播中' : '未开播'),
    isLive: true,
    roomId: roomId,
    progressSec: 0,
    historyBusiness: 'live',
    liveStatus: liveStatus
  };
}

/**
 * 计算直播间宽屏左右分栏（非全屏，平板系统顶栏与多窗三点句柄常驻可见）下，
 * 左侧视频媒体视口顶部需要预留的安全退让高度（vp）：
 * - 竖屏半屏由外层黑色状态栏顶衬统一避让，全屏态已隐藏系统状态栏，均返回 0；
 * - 宽屏分栏非全屏态返回 `Math.max(topInset, cutoutSafePad)`（并受舞台高度 25% 上限保护防极端矮窗压扁画面），
 *   使 9:16 竖屏直播等满高画面、首帧封面与放大平移画面均完整落于平板系统顶栏下方，零重合零遮挡（#749）。
 */
export function resolveLiveWideSplitMediaTopInset(
  isFullscreen: boolean,
  isWideSplit: boolean,
  topInsetVp: number,
  cutoutSafePadVp: number,
  stageH: number,
  hideStatusBar: boolean = false
): number {
  if (isFullscreen || !isWideSplit) {
    return 0;
  }
  const safeTop: number = hideStatusBar
    ? 0
    : (Number.isFinite(topInsetVp) && topInsetVp > 0 ? Math.ceil(topInsetVp) : 0);
  const safeCutout: number = Number.isFinite(cutoutSafePadVp) && cutoutSafePadVp > 0 ? Math.ceil(cutoutSafePadVp) : 0;
  const desired: number = Math.max(safeTop, safeCutout);
  if (desired <= 0) {
    return 0;
  }
  if (Number.isFinite(stageH) && stageH > 120) {
    return Math.min(desired, Math.floor(stageH * 0.25));
  }
  return Math.min(desired, 76);
}

/**
 * 计算直播间媒体渲染视口有效高度（扣除宽屏分栏非全屏态顶部系统状态栏黑衬，兜底不低于 120vp）。
 */
export function resolveLiveMediaViewportHeight(stageH: number, mediaTopInsetVp: number): number {
  const safeStageH: number = Number.isFinite(stageH) && stageH > 120 ? stageH : 120;
  const safeTop: number = Number.isFinite(mediaTopInsetVp) && mediaTopInsetVp > 0 ? mediaTopInsetVp : 0;
  return Math.max(120, Math.round(safeStageH - safeTop));
}
