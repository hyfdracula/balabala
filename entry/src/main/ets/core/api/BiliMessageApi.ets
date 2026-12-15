import { hilog } from '@kit.PerformanceAnalysisKit';
import { DiagLog } from '../../common/DiagLog';
import { Format } from '../../common/Format';
import {
  MessageFeedItem,
  MessageFeedPageResult,
  MessageUnreadCounts,
  WhisperCardPayload,
  WhisperMessageItem,
  WhisperSessionItem
} from '../../common/Types';
import { BILI_API_BASE, BILI_VC_BASE, BiliHttp, HttpBytesResult, HttpJsonResult } from '../net/BiliHttp';
import { avToBv } from '../net/Md5';
import { asNum, asObj, asStr } from './BiliApiJson';
import { BiliAuthApi } from './BiliAuthApi';
import {
  BILI_GRPC_IM_SEND_MSG,
  BILI_GRPC_IM_SHARE_LIST,
  BILI_IM_GRPC_FALLBACK_BASE,
  BILI_IM_GRPC_PRIMARY_BASE,
  buildWhisperVideoCardContent,
  decodeImSendMsgReply,
  decodeImShareListReply,
  encodeImSendMsgReq,
  encodeImShareListReq,
  formatImSendErrorMessage,
  generateImDevId,
  IM_MSG_TYPE_RECALL,
  IM_MSG_TYPE_SHARE_V2,
  IM_MSG_TYPE_TEXT,
  ImSendMsgReplyDecoded,
  ImShareSessionRaw,
  isImAuthFailureCode,
  isImBusinessRejectCode,
  mergeWhisperShareContacts,
  WhisperSendResult,
  WhisperVideoCardBuildResult
} from './BiliImGrpcCodec';
import {
  buildAppGrpcHeaders,
  decodeGrpcStatusFromHeaders,
  frameGrpcPayload,
  GrpcStatusDecoded,
  GrpcUnframeResult,
  unframeGrpcPayload
} from './BiliReplyGrpcCodec';

export { WhisperSendResult } from './BiliImGrpcCodec';

const IM_LOG_TAG: string = 'BiliMessageApi';

export interface WhisperSessionsResult {
  ok: boolean;
  items: WhisperSessionItem[];
}

export interface WhisperMessagesFetchResult {
  items: WhisperMessageItem[];
  maxSeqno: string;
}

interface ClearedUnreadEntry {
  clearedAtMs: number;
  clearedCount: number;
}

interface ClearedWhisperEntry {
  clearedAtMs: number;
  ackSeqno: string;
}

export interface MessageUnreadBreakdown {
  reply: number;
  at: number;
  like: number;
  sysMsg: number;
  whisper: number;
  total: number;
  feedOk: boolean;
  whisperOk: boolean;
}

export interface MessageFeedFetchResult {
  ok: boolean;
  items: MessageFeedItem[];
  lastViewAt: number;
  latestCount: number;
}

export interface UnreadWhisperTarget {
  talkerId: number;
  sessionType: number;
  unreadCount: number;
  maxSeqno: string;
}

interface ParsedWhisperContent {
  text: string;
  summary: string;
  card?: WhisperCardPayload;
}

function parseWhisperMessageContent(msgType: number, rawC: string): ParsedWhisperContent {
  const fallbackRaw: string = rawC.trim();
  if (msgType === 5) {
    return { text: '[已撤回消息]', summary: '[撤回了一条消息]' };
  }
  let parsed: Record<string, Object> | null = null;
  try {
    const obj: Object = JSON.parse(rawC) as Object;
    parsed = asObj(obj);
  } catch (_e) {
    parsed = null;
  }
  if (parsed === null) {
    return {
      text: fallbackRaw !== '' ? fallbackRaw : '[富媒体消息]',
      summary: fallbackRaw !== '' ? fallbackRaw : '[消息]'
    };
  }

  const pickStr = (keys: string[]): string => {
    for (let i = 0; i < keys.length; i++) {
      const v: string = asStr(parsed![keys[i]]).trim();
      if (v !== '') {
        return v;
      }
    }
    return '';
  };

  const pickNum = (keys: string[]): number => {
    for (let i = 0; i < keys.length; i++) {
      const v: number = asNum(parsed![keys[i]], 0);
      if (v > 0) {
        return Math.floor(v);
      }
    }
    return 0;
  };

  const extractBvidFromUrl = (rawUrl: string): string => {
    const m: RegExpMatchArray | null = rawUrl.match(/BV[0-9A-Za-z]{10}/);
    return m !== null ? m[0] : '';
  };

  const normalizeJumpUrl = (u: string): string => {
    const c: string = u.trim();
    if (c === '') {
      return '';
    }
    if (c.startsWith('//')) {
      return 'https:' + c;
    }
    return c;
  };

  // msg_type=1：纯文本
  if (msgType === 1) {
    const plain: string = pickStr(['content', 'text', 'title']);
    return {
      text: plain !== '' ? plain : '[消息]',
      summary: plain !== '' ? plain : '[消息]'
    };
  }

  // msg_type=2：图片消息
  if (msgType === 2) {
    const rawImg: string = pickStr(['url', 'pic_url', 'img_url', 'src', 'cover']);
    const fullImg: string = Format.imgUrl(rawImg, 0);
    const thumbImg: string = Format.imgUrl(rawImg, 640);
    const imgW: number = pickNum(['width', 'w']);
    const imgH: number = pickNum(['height', 'h']);
    if (thumbImg !== '') {
      const card: WhisperCardPayload = {
        kind: 'image',
        badge: '图片',
        title: '',
        subtitle: '',
        cover: thumbImg,
        rawImageUrl: fullImg !== '' ? fullImg : thumbImg,
        bvid: '',
        aid: 0,
        url: fullImg !== '' ? fullImg : thumbImg,
        author: '',
        imageWidth: imgW > 0 ? imgW : undefined,
        imageHeight: imgH > 0 ? imgH : undefined
      };
      return { text: '[图片消息]', summary: '[图片]', card: card };
    }
    return { text: '[图片消息]', summary: '[图片]' };
  }

  // msg_type=11：UP 主视频投稿推送
  if (msgType === 11) {
    const title: string = pickStr(['title', 'headline', 'content', 'text']);
    const attachMsg: string = pickStr(['attach_msg', 'desc', 'summary']);
    const rawCover: string = pickStr(['cover', 'thumb', 'pic', 'pic_url']);
    const cover: string = Format.imgUrl(rawCover, 640);
    const aid: number = pickNum(['rid', 'aid', 'id']);
    const rawUrl: string = normalizeJumpUrl(pickStr(['url', 'jump_uri', 'jump_url']));
    let bvid: string = pickStr(['bvid']);
    if (bvid === '' && rawUrl !== '') {
      bvid = extractBvidFromUrl(rawUrl);
    }
    if (bvid === '' && aid > 0) {
      bvid = avToBv(aid);
    }
    const durationSec: number = pickNum(['times', 'duration']);
    const viewCount: number = pickNum(['view', 'play', 'views']);
    const danmakuCount: number = pickNum(['danmaku', 'dm']);
    const author: string = pickStr(['author', 'uname', 'up_name', 'name']);
    const authorMid: number = pickNum(['author_id', 'up_mid', 'uid', 'mid']);
    const invalidFlag: boolean = parsed['is_invalid'] === true ||
      parsed['invalid'] === true ||
      asNum(parsed['state'], 0) < 0 ||
      title === '已失效视频' ||
      (bvid === '' && aid <= 0 && rawUrl === '');
    const resolvedUrl: string = rawUrl !== ''
      ? rawUrl
      : (bvid !== '' ? ('https://www.bilibili.com/video/' + bvid) : (aid > 0 ? ('https://www.bilibili.com/video/av' + String(aid)) : ''));
    const card: WhisperCardPayload = {
      kind: 'video_push',
      badge: '视频投稿',
      title: title !== '' ? title : (invalidFlag ? '已失效视频' : (bvid !== '' ? bvid : '视频投稿')),
      subtitle: attachMsg !== title ? attachMsg : '',
      cover: cover,
      bvid: bvid,
      aid: aid,
      url: resolvedUrl,
      author: author,
      authorMid: authorMid > 0 ? authorMid : undefined,
      durationSec: durationSec > 0 ? durationSec : undefined,
      viewCount: viewCount > 0 ? viewCount : undefined,
      danmakuCount: danmakuCount > 0 ? danmakuCount : undefined,
      invalid: invalidFlag ? true : undefined
    };
    const labelText: string = title !== '' ? title : '[视频投稿]';
    return {
      text: labelText,
      summary: '[视频投稿] ' + labelText,
      card: card
    };
  }

  // msg_type=7：分享卡片（视频 / 番剧 / 专栏 / 动态 / 直播等）
  if (msgType === 7) {
    const source: number = Math.floor(asNum(parsed['source'], 0));
    const idNum: number = pickNum(['id', 'rid', 'aid']);
    const title: string = pickStr(['title', 'headline', 'content', 'text']);
    const subtitle: string = pickStr(['desc', 'attach_msg', 'summary']);
    const rawCover: string = pickStr(['thumb', 'cover', 'pic', 'pic_url']);
    const cover: string = Format.imgUrl(rawCover, 640);
    const author: string = pickStr(['author', 'uname', 'name']);
    const authorMid: number = pickNum(['author_id', 'mid', 'uid']);
    const rawUrl: string = normalizeJumpUrl(pickStr(['url', 'jump_uri', 'jump_url']));
    const durationSec: number = pickNum(['times', 'duration']);
    const viewCount: number = pickNum(['view', 'play']);
    const danmakuCount: number = pickNum(['danmaku']);
    let bvid: string = pickStr(['bvid']);
    if (bvid === '' && rawUrl !== '') {
      bvid = extractBvidFromUrl(rawUrl);
    }
    const isBangumiShare: boolean = source === 16 || rawUrl.indexOf('/bangumi/play/') >= 0;
    const isArticleShare: boolean = source === 6 || rawUrl.indexOf('/read/cv') >= 0;
    const isLiveShare: boolean = source === 14 || rawUrl.indexOf('live.bilibili.com') >= 0;
    const isDynamicShare: boolean = source === 11 || rawUrl.indexOf('/opus/') >= 0 || rawUrl.indexOf('t.bilibili.com') >= 0;
    const isVideoShare: boolean = !isBangumiShare && !isArticleShare && !isLiveShare && !isDynamicShare &&
      (source === 5 || bvid !== '' || (source === 0 && idNum > 0));
    if (isVideoShare && bvid === '' && idNum > 0) {
      bvid = avToBv(idNum);
    }

    let kind: string = 'share';
    let badge: string = '分享';
    let resolvedUrl: string = rawUrl;
    let epId: number = 0;
    let roomId: number = 0;
    let articleId: string = '';
    let dynamicId: string = '';
    if (isVideoShare) {
      kind = 'share';
      badge = '视频分享';
      if (resolvedUrl === '' && bvid !== '') {
        resolvedUrl = 'https://www.bilibili.com/video/' + bvid;
      }
    } else if (isBangumiShare) {
      kind = 'share';
      badge = '番剧分享';
      epId = idNum;
      if (resolvedUrl === '' && epId > 0) {
        resolvedUrl = 'https://www.bilibili.com/bangumi/play/ep' + String(epId);
      }
    } else if (isArticleShare) {
      kind = 'article';
      badge = '专栏分享';
      articleId = idNum > 0 ? String(idNum) : '';
      if (resolvedUrl === '' && idNum > 0) {
        resolvedUrl = 'https://www.bilibili.com/read/cv' + String(idNum);
      }
    } else if (isLiveShare) {
      kind = 'live';
      badge = '直播分享';
      roomId = idNum;
      if (resolvedUrl === '' && roomId > 0) {
        resolvedUrl = 'https://live.bilibili.com/' + String(roomId);
      }
    } else if (isDynamicShare) {
      kind = 'notice';
      badge = '动态分享';
      dynamicId = idNum > 0 ? String(idNum) : '';
      if (resolvedUrl === '' && dynamicId !== '') {
        resolvedUrl = 'https://www.bilibili.com/opus/' + dynamicId;
      }
    }
    const invalidFlag: boolean = parsed['is_invalid'] === true ||
      parsed['invalid'] === true ||
      title === '已失效视频' ||
      (bvid === '' && epId <= 0 && roomId <= 0 && resolvedUrl === '' && idNum <= 0);
    const card: WhisperCardPayload = {
      kind: kind,
      badge: badge,
      title: title !== '' ? title : (invalidFlag ? '已失效内容' : badge),
      subtitle: subtitle !== title ? subtitle : '',
      cover: cover,
      bvid: bvid,
      aid: isVideoShare ? idNum : 0,
      epId: epId > 0 ? epId : undefined,
      roomId: roomId > 0 ? roomId : undefined,
      articleId: articleId !== '' ? articleId : undefined,
      dynamicId: dynamicId !== '' ? dynamicId : undefined,
      url: resolvedUrl,
      author: author,
      authorMid: authorMid > 0 ? authorMid : undefined,
      durationSec: durationSec > 0 ? durationSec : undefined,
      viewCount: viewCount > 0 ? viewCount : undefined,
      danmakuCount: danmakuCount > 0 ? danmakuCount : undefined,
      source: source > 0 ? source : undefined,
      invalid: invalidFlag ? true : undefined
    };
    const showTitle: string = title !== '' ? title : badge;
    return {
      text: '[' + badge + '] ' + showTitle,
      summary: '[' + badge + '] ' + showTitle,
      card: card
    };
  }

  // msg_type=12：专栏推送
  if (msgType === 12) {
    const title: string = pickStr(['title', 'headline', 'content']);
    const summaryText: string = pickStr(['summary', 'desc', 'text']);
    let rawCover: string = pickStr(['cover', 'thumb', 'pic_url', 'pic']);
    if (rawCover === '' && Array.isArray(parsed['image_urls'])) {
      const imgs: Object[] = parsed['image_urls'] as Object[];
      if (imgs.length > 0) {
        rawCover = asStr(imgs[0]).trim();
      }
    }
    const rid: number = pickNum(['rid', 'id']);
    const rawUrl: string = normalizeJumpUrl(pickStr(['url', 'jump_uri', 'jump_url']));
    const resolvedUrl: string = rawUrl !== '' ? rawUrl : (rid > 0 ? ('https://www.bilibili.com/read/cv' + String(rid)) : '');
    const card: WhisperCardPayload = {
      kind: 'article',
      badge: '专栏投稿',
      title: title !== '' ? title : '专栏推送',
      subtitle: summaryText !== title ? summaryText : '',
      cover: Format.imgUrl(rawCover, 640),
      bvid: '',
      aid: 0,
      articleId: rid > 0 ? String(rid) : undefined,
      url: resolvedUrl,
      author: pickStr(['author', 'uname'])
    };
    const showTitle: string = title !== '' ? title : '专栏推送';
    return {
      text: '[专栏] ' + showTitle,
      summary: '[专栏] ' + showTitle,
      card: card
    };
  }

  // msg_type=10 / 13 / 14 / 16 及其他结构化推送/通知/直播/自动回复/往期卡片
  const rawTitle: string = pickStr(['title', 'headline', 'reply_title']);
  let bodyText: string = pickStr(['text', 'content', 'desc', 'summary', 'attach_msg', 'reply_content', 'replay_content']);
  if (bodyText === '' && Array.isArray(parsed['modules'])) {
    const mods: Object[] = parsed['modules'] as Object[];
    const modParts: string[] = [];
    for (let mi = 0; mi < mods.length; mi++) {
      const mo: Record<string, Object> | null = asObj(mods[mi]);
      if (mo !== null) {
        const mt: string = asStr(mo['title']).trim();
        const md: string = asStr(mo['detail'] ?? mo['text'] ?? mo['content']).trim();
        if (mt !== '' && md !== '') {
          modParts.push(mt + '：' + md);
        } else if (mt !== '' || md !== '') {
          modParts.push(mt !== '' ? mt : md);
        }
      }
    }
    if (modParts.length > 0) {
      bodyText = modParts.join('\n');
    }
  }
  let rawCover: string = pickStr(['cover', 'pic_url', 'pic', 'thumb', 'image', 'img_url']);
  if (rawCover === '' && Array.isArray(parsed['image_urls'])) {
    const imgs: Object[] = parsed['image_urls'] as Object[];
    if (imgs.length > 0) {
      rawCover = asStr(imgs[0]).trim();
    }
  }
  const cover: string = Format.imgUrl(rawCover, 640);
  const rawUrl: string = normalizeJumpUrl(pickStr(['jump_uri', 'jump_url', 'url', 'link', 'uri']));
  let bvid: string = pickStr(['bvid']);
  if (bvid === '' && rawUrl !== '') {
    bvid = extractBvidFromUrl(rawUrl);
  }
  const roomId: number = pickNum(['room_id', 'roomid']);
  const ridNum: number = pickNum(['rid', 'aid', 'id']);
  const isLiveCard: boolean = roomId > 0 || rawUrl.indexOf('live.bilibili.com') >= 0;
  const isVideoCard: boolean = !isLiveCard && (bvid !== '' || (msgType === 14 && ridNum > 0 && rawUrl.indexOf('/video/') >= 0));
  if (isVideoCard && bvid === '' && ridNum > 0) {
    bvid = avToBv(ridNum);
  }
  const hasCardSignals: boolean = isLiveCard || isVideoCard || rawTitle !== '' || cover !== '' || rawUrl !== '' ||
    msgType === 10 || msgType === 13 || msgType === 14 || msgType === 16;

  if (hasCardSignals && (rawTitle !== '' || cover !== '' || rawUrl !== '' || bvid !== '' || roomId > 0)) {
    let kind: string = 'notice';
    let badge: string = msgType === 10 ? '通知' : (msgType === 16 ? '精选推送' : '消息卡片');
    let resolvedUrl: string = rawUrl;
    if (isLiveCard) {
      kind = 'live';
      badge = '直播';
      if (resolvedUrl === '' && roomId > 0) {
        resolvedUrl = 'https://live.bilibili.com/' + String(roomId);
      }
    } else if (isVideoCard) {
      kind = 'video_push';
      badge = msgType === 16 ? '往期视频' : '视频推送';
      if (resolvedUrl === '' && bvid !== '') {
        resolvedUrl = 'https://www.bilibili.com/video/' + bvid;
      }
    }
    const cardTitle: string = rawTitle !== '' ? rawTitle : (bodyText !== '' ? bodyText : badge);
    const cardSub: string = (rawTitle !== '' && bodyText !== '' && bodyText !== rawTitle) ? bodyText : '';
    const card: WhisperCardPayload = {
      kind: kind,
      badge: badge,
      title: cardTitle,
      subtitle: cardSub,
      cover: cover,
      bvid: bvid,
      aid: isVideoCard ? ridNum : 0,
      roomId: roomId > 0 ? roomId : undefined,
      url: resolvedUrl,
      author: pickStr(['author', 'uname', 'up_name']),
      durationSec: pickNum(['times', 'duration']) > 0 ? pickNum(['times', 'duration']) : undefined
    };
    return {
      text: cardTitle,
      summary: '[' + badge + '] ' + cardTitle,
      card: card
    };
  }

  const finalPlain: string = bodyText !== '' ? bodyText : (rawTitle !== '' ? rawTitle : '[富媒体消息]');
  return {
    text: finalPlain,
    summary: finalPlain
  };
}

export class BiliMessageApi {
  private static clearedUnreadMap: Map<string, ClearedUnreadEntry> = new Map<string, ClearedUnreadEntry>();
  private static clearedWhisperMap: Map<string, ClearedWhisperEntry> = new Map<string, ClearedWhisperEntry>();
  private static unreadClearEpochVal: number = 0;
  private static deletedFeedItemAtMs: Map<string, number> = new Map<string, number>();
  private static deletedWhisperSessionAtMs: Map<string, number> = new Map<string, number>();

  static unreadClearEpoch(): number {
    return BiliMessageApi.unreadClearEpochVal;
  }

  /** 登录态变化或切换账号时清空本地未读防回弹保护记录 */
  static resetUnreadClearGuards(): void {
    BiliMessageApi.clearedUnreadMap.clear();
    BiliMessageApi.clearedWhisperMap.clear();
    BiliMessageApi.deletedFeedItemAtMs.clear();
    BiliMessageApi.deletedWhisperSessionAtMs.clear();
    BiliMessageApi.unreadClearEpochVal += 1;
  }

  private static whisperClearedKey(talkerId: number, sessionType: number): string {
    const sType: number = sessionType > 0 ? Math.floor(sessionType) : 1;
    return String(Math.floor(talkerId)) + '_' + String(sType);
  }

  /** 记录某消息分类刚被本地标记已读，在服务端未读缓存延迟期间防止回弹，同时允许新消息增量立即生效 */
  static markMessageUnreadKindCleared(kind: string, prevCount: number = 0): void {
    if (kind === '') {
      return;
    }
    BiliMessageApi.unreadClearEpochVal += 1;
    const prev: ClearedUnreadEntry | undefined = BiliMessageApi.clearedUnreadMap.get(kind);
    const cleanPrev: number = Math.max(0, Math.floor(prevCount));
    const mergedCount: number = prev !== undefined && (Date.now() - prev.clearedAtMs) < 90000
      ? Math.max(prev.clearedCount, cleanPrev)
      : cleanPrev;
    BiliMessageApi.clearedUnreadMap.set(kind, {
      clearedAtMs: Date.now(),
      clearedCount: mergedCount
    });
  }

  /** 记录某私信会话已读至指定序列号，结合 seqno 比对精准防回弹，收到新消息立即恢复红点 */
  static markWhisperTalkerCleared(talkerId: number, sessionType: number = 1, ackSeqno: string = ''): void {
    if (talkerId <= 0) {
      return;
    }
    BiliMessageApi.unreadClearEpochVal += 1;
    const key: string = BiliMessageApi.whisperClearedKey(talkerId, sessionType);
    const prev: ClearedWhisperEntry | undefined = BiliMessageApi.clearedWhisperMap.get(key);
    const cleanSeq: string = ackSeqno.trim();
    const resolvedSeq: string = (cleanSeq !== '' && cleanSeq !== '0')
      ? cleanSeq
      : (prev !== undefined ? prev.ackSeqno : '');
    BiliMessageApi.clearedWhisperMap.set(key, {
      clearedAtMs: Date.now(),
      ackSeqno: resolvedSeq
    });
  }

  /** 记录刚经服务端确认删除的消息通知，短时间内抵消 B 站主从同步延迟导致的列表回弹 */
  static markFeedItemDeleted(kind: string, rawId: string): void {
    const cleanId: string = rawId.trim();
    if (kind === '' || cleanId === '') {
      return;
    }
    BiliMessageApi.deletedFeedItemAtMs.set(kind + ':' + cleanId, Date.now());
  }

  /** 记录刚经服务端确认删除的私信会话，短时间内抵消 B 站会话列表缓存回弹 */
  static markWhisperSessionDeleted(talkerId: number, sessionType: number = 1): void {
    if (talkerId <= 0) {
      return;
    }
    const normType: number = sessionType > 0 ? Math.floor(sessionType) : 1;
    BiliMessageApi.deletedWhisperSessionAtMs.set(String(talkerId) + ':' + String(normType), Date.now());
  }

  private static isFeedItemRecentlyDeleted(kind: string, rawId: string): boolean {
    const cleanId: string = rawId.trim();
    if (kind === '' || cleanId === '') {
      return false;
    }
    const key: string = kind + ':' + cleanId;
    const ts: number | undefined = BiliMessageApi.deletedFeedItemAtMs.get(key);
    if (ts === undefined) {
      return false;
    }
    if ((Date.now() - ts) < 20000) {
      return true;
    }
    BiliMessageApi.deletedFeedItemAtMs.delete(key);
    return false;
  }

  private static isWhisperSessionRecentlyDeleted(talkerId: number, sessionType: number): boolean {
    if (talkerId <= 0) {
      return false;
    }
    const normType: number = sessionType > 0 ? Math.floor(sessionType) : 1;
    const key: string = String(talkerId) + ':' + String(normType);
    const ts: number | undefined = BiliMessageApi.deletedWhisperSessionAtMs.get(key);
    if (ts === undefined) {
      return false;
    }
    if ((Date.now() - ts) < 20000) {
      return true;
    }
    BiliMessageApi.deletedWhisperSessionAtMs.delete(key);
    return false;
  }

  private static resolveWhisperSessionUnread(
    talkerId: number,
    sessionType: number,
    rawUnread: number,
    maxSeqno: string
  ): number {
    const cleanRaw: number = Math.max(0, Math.floor(rawUnread));
    const key: string = BiliMessageApi.whisperClearedKey(talkerId, sessionType);
    const entry: ClearedWhisperEntry | undefined = BiliMessageApi.clearedWhisperMap.get(key);
    if (entry === undefined) {
      return cleanRaw;
    }
    if (cleanRaw <= 0) {
      BiliMessageApi.clearedWhisperMap.delete(key);
      return 0;
    }
    const ageMs: number = Date.now() - entry.clearedAtMs;
    const cleanMax: string = maxSeqno.trim();
    if (entry.ackSeqno !== '' && cleanMax !== '' && cleanMax !== '0') {
      if (cleanMax === entry.ackSeqno) {
        if (ageMs < 300000) {
          return 0;
        }
        BiliMessageApi.clearedWhisperMap.delete(key);
        return cleanRaw;
      }
      // 会话最新 seqno 已推进，说明确有新消息到达，立即放行未读数
      BiliMessageApi.clearedWhisperMap.delete(key);
      return cleanRaw;
    }
    if (ageMs < 90000) {
      return 0;
    }
    BiliMessageApi.clearedWhisperMap.delete(key);
    return cleanRaw;
  }

  private static applyClearedUnreadGuard(kind: string, serverVal: number): number {
    const cleanRaw: number = Math.max(0, Math.floor(serverVal));
    const entry: ClearedUnreadEntry | undefined = BiliMessageApi.clearedUnreadMap.get(kind);
    if (entry === undefined) {
      return cleanRaw;
    }
    if (cleanRaw <= 0) {
      // 服务端已确认清零，立即释放保护窗口，后续新消息可即时展示
      BiliMessageApi.clearedUnreadMap.delete(kind);
      return 0;
    }
    const ageMs: number = Date.now() - entry.clearedAtMs;
    if (ageMs >= 90000) {
      BiliMessageApi.clearedUnreadMap.delete(kind);
      return cleanRaw;
    }
    if (entry.clearedCount > 0 && cleanRaw > entry.clearedCount) {
      return cleanRaw - entry.clearedCount;
    }
    return 0;
  }

  /** 分分类拉取消息中心未读数（附带接口成功态，供消息中心红点与「全部已读」共用） */
  static async fetchMessageUnreadBreakdown(): Promise<MessageUnreadBreakdown> {
    if (!BiliHttp.hasLoginCookie()) {
      return {
        reply: 0,
        at: 0,
        like: 0,
        sysMsg: 0,
        whisper: 0,
        total: 0,
        feedOk: false,
        whisperOk: false
      };
    }
    const reqs: HttpJsonResult[] = await Promise.all([
      BiliHttp.getJson(
        BILI_API_BASE + '/x/msgfeed/unread',
        { 'build': '0', 'mobi_app': 'web', 'web_location': '333.1365' },
        { 'referer': 'https://message.bilibili.com/' }
      ),
      BiliHttp.getJson(
        BILI_VC_BASE + '/session_svr/v1/session_svr/single_unread',
        {
          'unread_type': '0',
          'show_unfollow_list': '1',
          'build': '0',
          'mobi_app': 'web',
          'web_location': '333.1365'
        },
        { 'referer': 'https://message.bilibili.com/' }
      )
    ]);
    let reply: number = 0;
    let at: number = 0;
    let like: number = 0;
    let sysMsg: number = 0;
    let feedOk: boolean = false;
    const feedRes: HttpJsonResult = reqs[0];
    if (feedRes.ok && feedRes.raw !== null) {
      const data: Record<string, Object> | null = asObj(feedRes.raw['data']);
      if (data !== null) {
        feedOk = true;
        reply = Math.max(0, Math.floor(asNum(data['reply'], 0)));
        at = Math.max(0, Math.floor(asNum(data['at'], 0)));
        like = Math.max(0, Math.floor(asNum(data['like'], 0)));
        sysMsg = Math.max(0, Math.floor(asNum(data['sys_msg'], 0)));
      }
    }
    let whisper: number = 0;
    let whisperOk: boolean = false;
    const dmRes: HttpJsonResult = reqs[1];
    if (dmRes.ok && dmRes.raw !== null) {
      const dmData: Record<string, Object> | null = asObj(dmRes.raw['data']);
      if (dmData !== null) {
        whisperOk = true;
        whisper = Math.max(0, Math.floor(asNum(dmData['follow_unread'], 0))) +
          Math.max(0, Math.floor(asNum(dmData['unfollow_unread'], 0))) +
          Math.max(0, Math.floor(asNum(dmData['biz_msg_follow_unread'], 0))) +
          Math.max(0, Math.floor(asNum(dmData['biz_msg_unfollow_unread'], 0)));
      }
    }
    if (feedOk) {
      reply = BiliMessageApi.applyClearedUnreadGuard('reply', reply);
      at = BiliMessageApi.applyClearedUnreadGuard('at', at);
      like = BiliMessageApi.applyClearedUnreadGuard('like', like);
      sysMsg = BiliMessageApi.applyClearedUnreadGuard('sys_msg', sysMsg);
    }
    if (whisperOk) {
      whisper = BiliMessageApi.applyClearedUnreadGuard('whisper', whisper);
    }
    return {
      reply: reply,
      at: at,
      like: like,
      sysMsg: sysMsg,
      whisper: whisper,
      total: whisper + reply + at + like,
      feedOk: feedOk,
      whisperOk: whisperOk
    };
  }

  /** 分分类拉取消息中心未读数（私信 + 回复 + @我 + 点赞），与消息中心 4 个页签严格一一对应 */
  static async fetchMessageUnreadCounts(): Promise<MessageUnreadCounts> {
    const bd: MessageUnreadBreakdown = await BiliMessageApi.fetchMessageUnreadBreakdown();
    return {
      whisper: bd.whisper,
      reply: bd.reply,
      at: bd.at,
      like: bd.like,
      sysMsg: bd.sysMsg,
      total: bd.total
    };
  }

  static async fetchMessageUnreadTotal(): Promise<number> {
    const counts: MessageUnreadCounts = await BiliMessageApi.fetchMessageUnreadCounts();
    return counts.total;
  }

  static async fetchMessagesWithStatus(kind: string): Promise<MessageFeedFetchResult> {
    const path: string = kind === 'at'
      ? '/x/msgfeed/at'
      : (kind === 'like' ? '/x/msgfeed/like' : '/x/msgfeed/reply');
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + path,
      { 'platform': 'web', 'build': '0', 'mobi_app': 'web', 'web_location': '333.40164' },
      { 'referer': 'https://message.bilibili.com/' },
      true
    );
    if (!res.ok || res.raw === null) {
      return { ok: false, items: [], lastViewAt: 0, latestCount: 0 };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null) {
      return { ok: true, items: [], lastViewAt: 0, latestCount: 0 };
    }
    let lastViewAt: number = Math.max(0, Math.floor(asNum(data['last_view_at'], 0)));
    let latestCount: number = 0;
    const rawItems: Object[] = [];
    if (kind === 'like') {
      const seenLikeIds: Set<string> = new Set<string>();
      const appendLikeArr = (arr: Object | undefined): number => {
        if (!Array.isArray(arr)) {
          return 0;
        }
        let added: number = 0;
        for (let k = 0; k < arr.length; k++) {
          const o: Record<string, Object> | null = asObj(arr[k] as Object);
          if (o === null) {
            continue;
          }
          const oidStr: string = asStr(o['id']);
          if (oidStr !== '' && seenLikeIds.has(oidStr)) {
            continue;
          }
          if (oidStr !== '') {
            seenLikeIds.add(oidStr);
          }
          rawItems.push(arr[k] as Object);
          added += 1;
        }
        return added;
      };
      const latest: Record<string, Object> | null = asObj(data['latest']);
      if (latest !== null) {
        if (lastViewAt <= 0) {
          lastViewAt = Math.max(0, Math.floor(asNum(latest['last_view_at'], 0)));
        }
        latestCount = appendLikeArr(latest['items']);
      }
      const total: Record<string, Object> | null = asObj(data['total']);
      if (total !== null) {
        if (lastViewAt <= 0) {
          lastViewAt = Math.max(0, Math.floor(asNum(total['last_view_at'], 0)));
        }
        appendLikeArr(total['items']);
      }
    } else if (Array.isArray(data['items'])) {
      const listArr: Object[] = data['items'] as Object[];
      for (let k = 0; k < listArr.length; k++) {
        rawItems.push(listArr[k]);
      }
    }
    if (rawItems.length === 0) {
      return { ok: true, items: [], lastViewAt: lastViewAt, latestCount: latestCount };
    }
    const normId = (v: Object | undefined | null): string => {
      const s: string = asStr(v).trim();
      if (s === '' || s === '0' || s === 'null' || s === 'undefined') {
        return '';
      }
      return s;
    };
    const seenIds: Set<string> = new Set<string>();
    const out: MessageFeedItem[] = [];
    for (let i = 0; i < rawItems.length; i++) {
      const obj: Record<string, Object> | null = asObj(rawItems[i]);
      if (obj === null) {
        continue;
      }
      const rawIdStr: string = asStr(obj['id']).trim();
      if (rawIdStr !== '' && BiliMessageApi.isFeedItemRecentlyDeleted(kind, rawIdStr)) {
        continue;
      }
      const itemKey: string = kind + '_' + (rawIdStr !== '' ? rawIdStr : String(i));
      if (seenIds.has(itemKey)) {
        continue;
      }
      seenIds.add(itemKey);
      let user: Record<string, Object> | null = asObj(obj['user']);
      if (user === null && Array.isArray(obj['users']) && (obj['users'] as Object[]).length > 0) {
        user = asObj((obj['users'] as Object[])[0]);
      }
      const itemObj: Record<string, Object> | null = asObj(obj['item']);
      const uriStr: string = itemObj !== null ? asStr(itemObj['uri']).trim() : '';
      const nativeUriStr: string = itemObj !== null ? asStr(itemObj['native_uri']).trim() : '';
      let parsedBvid: string = itemObj !== null ? asStr(itemObj['bvid']).trim() : '';
      if (parsedBvid === '') {
        const bvMatch = (uriStr + ' ' + nativeUriStr).match(/BV1[0-9A-Za-z]{9}/);
        if (bvMatch !== null && bvMatch.length > 0) {
          parsedBvid = bvMatch[0];
        }
      }
      const sourceContent: string = itemObj !== null ? asStr(itemObj['source_content']).trim() : '';
      const itemTitle: string = itemObj !== null ? asStr(itemObj['title']).trim() : '';
      const targetReplyContent: string = itemObj !== null ? asStr(itemObj['target_reply_content']).trim() : '';
      const rootReplyContent: string = itemObj !== null ? asStr(itemObj['root_reply_content']).trim() : '';
      const businessStr: string = itemObj !== null ? asStr(itemObj['business']).trim() : '';
      const summaryText: string = sourceContent !== '' ? sourceContent : itemTitle;
      let quotedText: string = targetReplyContent !== '' ? targetReplyContent : rootReplyContent;
      if (quotedText === '' && sourceContent !== '' && itemTitle !== '' && itemTitle !== sourceContent) {
        quotedText = itemTitle;
      }
      out.push({
        id: itemKey,
        rawId: rawIdStr,
        kind: kind,
        userName: user !== null && asStr(user['nickname']).trim() !== '' ? asStr(user['nickname']) : '用户',
        userAvatar: user !== null ? Format.imgUrl(asStr(user['avatar']), 100) : '',
        userMid: user !== null ? asNum(user['mid']) : 0,
        summary: summaryText,
        targetTitle: itemTitle !== '' ? itemTitle : businessStr,
        targetCover: itemObj !== null ? Format.imgUrl(asStr(itemObj['image']), 240) : '',
        bvid: parsedBvid,
        timeSec: asNum(obj['reply_time'] ?? obj['at_time'] ?? obj['like_time']),
        itemType: itemObj !== null ? asStr(itemObj['type']).trim() : '',
        businessId: itemObj !== null ? Math.floor(asNum(itemObj['business_id'], 0)) : 0,
        business: businessStr,
        subjectId: itemObj !== null ? normId(itemObj['subject_id']) : '',
        rootId: itemObj !== null ? normId(itemObj['root_id'] ?? itemObj['pid']) : '',
        sourceId: itemObj !== null ? normId(itemObj['source_id']) : '',
        targetId: itemObj !== null ? normId(itemObj['target_id']) : '',
        itemId: itemObj !== null ? normId(itemObj['item_id']) : '',
        quotedContent: quotedText,
        uri: uriStr,
        nativeUri: nativeUriStr,
        likeCounts: Math.max(0, Math.floor(asNum(obj['counts'], 0))),
        isUnread: false
      });
    }
    return { ok: true, items: out, lastViewAt: lastViewAt, latestCount: latestCount };
  }

  static async fetchMessagesWithMeta(kind: string): Promise<MessageFeedPageResult> {
    const res: MessageFeedFetchResult = await BiliMessageApi.fetchMessagesWithStatus(kind);
    return { items: res.items, lastViewAt: res.lastViewAt, latestCount: res.latestCount };
  }

  static async fetchMessages(kind: string): Promise<MessageFeedItem[]> {
    const res: MessageFeedFetchResult = await BiliMessageApi.fetchMessagesWithStatus(kind);
    return res.items;
  }

  /** 将系统通知标记为已读（拉取最新系统通知游标并上报 update_cursor） */
  static async markSystemMessagesRead(): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return false;
    }
    let latestCursor: string = '';
    const notifyRes: HttpJsonResult = await BiliHttp.getJson(
      'https://message.bilibili.com/x/sys-msg/query_notify_list',
      { 'page_size': '20', 'build': '0', 'mobi_app': 'web' },
      { 'referer': 'https://message.bilibili.com/' },
      true
    );
    if (notifyRes.ok && notifyRes.raw !== null) {
      const rawData: Object | undefined = notifyRes.raw['data'];
      if (Array.isArray(rawData) && (rawData as Object[]).length > 0) {
        const first: Record<string, Object> | null = asObj((rawData as Object[])[0]);
        if (first !== null) {
          latestCursor = asStr(first['cursor']).trim();
        }
      } else {
        const dataObj: Record<string, Object> | null = asObj(rawData);
        if (dataObj !== null && Array.isArray(dataObj['system_notify_list'])) {
          const list: Object[] = dataObj['system_notify_list'] as Object[];
          if (list.length > 0) {
            const first: Record<string, Object> | null = asObj(list[0]);
            if (first !== null) {
              latestCursor = asStr(first['cursor'] ?? first['notify_cursor']).trim();
            }
          }
        }
      }
    }
    let userNotifyOk: boolean = false;
    if (latestCursor === '') {
      const userNotifyRes: HttpJsonResult = await BiliHttp.getJson(
        'https://message.bilibili.com/x/sys-msg/query_user_notify',
        { 'page_size': '20', 'build': '0', 'mobi_app': 'web' },
        { 'referer': 'https://message.bilibili.com/' },
        true
      );
      userNotifyOk = userNotifyRes.ok;
      if (userNotifyRes.ok && userNotifyRes.raw !== null) {
        const dataObj: Record<string, Object> | null = asObj(userNotifyRes.raw['data']);
        if (dataObj !== null && Array.isArray(dataObj['system_notify_list'])) {
          const list: Object[] = dataObj['system_notify_list'] as Object[];
          if (list.length > 0) {
            const first: Record<string, Object> | null = asObj(list[0]);
            if (first !== null) {
              latestCursor = asStr(first['cursor'] ?? first['notify_cursor']).trim();
            }
          }
        }
      }
    }
    if (latestCursor === '' || latestCursor === '0') {
      const ok: boolean = notifyRes.ok || userNotifyOk;
      if (ok) {
        BiliMessageApi.markMessageUnreadKindCleared('sys_msg');
      }
      return ok;
    }
    const updRes: HttpJsonResult = await BiliHttp.getJson(
      'https://message.bilibili.com/x/sys-msg/update_cursor',
      {
        'csrf': csrf,
        'cursor': latestCursor,
        'has_up': '0',
        'build': '0',
        'mobi_app': 'web'
      },
      { 'referer': 'https://message.bilibili.com/' }
    );
    if (updRes.ok) {
      BiliMessageApi.markMessageUnreadKindCleared('sys_msg');
    }
    return updRes.ok;
  }

  /** 删除消息中心单条通知（tp: 0=点赞, 1=回复, 2=@我） */
  static async deleteMessageFeed(kind: string, rawId: string): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    const cleanId: string = rawId.trim();
    const tp: string = kind === 'like' ? '0' : (kind === 'reply' ? '1' : (kind === 'at' ? '2' : ''));
    if (csrf === '' || cleanId === '' || tp === '') {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/msgfeed/del',
      {
        'tp': tp,
        'id': cleanId,
        'build': '0',
        'mobi_app': 'web',
        'csrf_token': csrf,
        'csrf': csrf
      },
      undefined,
      {
        'referer': 'https://message.bilibili.com/',
        'origin': 'https://message.bilibili.com'
      }
    );
    const confirmed: boolean = res.ok &&
      res.raw !== null &&
      typeof res.raw['code'] === 'number' &&
      (res.raw['code'] as number) === 0;
    if (confirmed) {
      BiliMessageApi.markFeedItemDeleted(kind, cleanId);
    } else {
      DiagLog.record('MSG', 'del_feed fail kind=' + kind + ' http=' + String(res.statusCode) + ' code=' + String(res.code));
    }
    return confirmed;
  }

  /** 拉取私信会话列表（合并主列表与未关注/系统业务会话，并与 single_unread 口径对齐，置顶/未读优先展示） */
  static async fetchWhisperSessionsResult(): Promise<WhisperSessionsResult> {
    if (!BiliHttp.hasLoginCookie()) {
      return { ok: true, items: [] };
    }
    const reqs: HttpJsonResult[] = await Promise.all([
      BiliHttp.getJson(
        BILI_VC_BASE + '/session_svr/v1/session_svr/get_sessions',
        {
          'session_type': '1',
          'group_fold': '1',
          'unfollow_fold': '0',
          'sort_rule': '2',
          'size': '50',
          'build': '0',
          'mobi_app': 'web'
        },
        { 'referer': 'https://message.bilibili.com/' },
        true
      ),
      BiliHttp.getJson(
        BILI_VC_BASE + '/session_svr/v1/session_svr/get_sessions',
        {
          'session_type': '4',
          'group_fold': '1',
          'unfollow_fold': '0',
          'size': '100',
          'build': '0',
          'mobi_app': 'web'
        },
        { 'referer': 'https://message.bilibili.com/' },
        true
      )
    ]);
    const primaryRes: HttpJsonResult = reqs[0];
    const allRes: HttpJsonResult = reqs[1];
    if ((!primaryRes.ok || primaryRes.raw === null) && (!allRes.ok || allRes.raw === null)) {
      return { ok: false, items: [] };
    }
    const mergedMap: Map<string, WhisperSessionItem> = new Map<string, WhisperSessionItem>();
    const needInfoSet: Set<number> = new Set<number>();
    const needInfoMids: number[] = [];

    const ingestResponse = (res: HttpJsonResult, skipFanGroups: boolean): void => {
      if (!res.ok || res.raw === null) {
        return;
      }
      const data: Record<string, Object> | null = asObj(res.raw['data']);
      const list = data !== null ? data['session_list'] : undefined;
      if (!Array.isArray(list)) {
        return;
      }
      for (let i = 0; i < list.length; i++) {
        const o: Record<string, Object> | null = asObj(list[i] as Object);
        if (o === null) {
          continue;
        }
        const talkerId: number = asNum(o['talker_id']);
        if (talkerId <= 0) {
          continue;
        }
        const rawSessionType: number = Math.floor(asNum(o['session_type'], 1));
        const sessionType: number = rawSessionType > 0 ? rawSessionType : 1;
        // single_unread 不统计粉丝团群聊（session_type=2），避免将免打扰粉丝团未读混入主私信角标
        if (skipFanGroups && sessionType === 2) {
          continue;
        }
        if (BiliMessageApi.isWhisperSessionRecentlyDeleted(talkerId, sessionType)) {
          continue;
        }
        const topTs: number = asNum(o['top_ts'], 0);
        const lastObj: Record<string, Object> | null = asObj(o['last_msg']);
        const rawMaxSeq: string = asStr(o['max_seqno']).trim();
        const lastMsgSeq: string = lastObj !== null ? asStr(lastObj['msg_seqno']).trim() : '';
        const maxSeqno: string = (rawMaxSeq !== '' && rawMaxSeq !== '0') ? rawMaxSeq : lastMsgSeq;
        const acc: Record<string, Object> | null = asObj(o['account_info']);
        const sysType: number = Math.floor(asNum(o['system_msg_type'], 0));
        const isSysAccount: boolean = sysType > 0 || acc !== null;
        let lastText: string = '';
        if (lastObj !== null) {
          const lastType: number = Math.floor(asNum(lastObj['msg_type'], 1));
          const rawC: string = asStr(lastObj['content']);
          const parsedLast: ParsedWhisperContent = parseWhisperMessageContent(lastType, rawC);
          lastText = parsedLast.summary;
        }
        let uname: string = acc !== null ? asStr(acc['name']).trim() : '';
        if (uname === '') {
          uname = asStr(o['group_name']).trim();
        }
        if (uname === '') {
          if (sysType === 7) {
            uname = 'UP主小助手';
          } else if (sysType === 8) {
            uname = '哔哩哔哩客服';
          }
        }
        let face: string = acc !== null ? Format.imgUrl(asStr(acc['pic_url']), 100) : '';
        if (face === '') {
          face = Format.imgUrl(asStr(o['group_cover']), 100);
        }
        if (uname === '' && sessionType === 1 && !needInfoSet.has(talkerId) && needInfoMids.length < 30) {
          needInfoSet.add(talkerId);
          needInfoMids.push(talkerId);
        }
        let tsSec: number = lastObj !== null ? asNum(lastObj['timestamp']) : asNum(o['session_ts']);
        if (tsSec > 1000000000000) {
          tsSec = Math.floor(tsSec / 1000000);
        }
        const rawUnread: number = Math.max(0, Math.floor(asNum(o['unread_count'], 0)));
        const resolvedUnread: number = BiliMessageApi.resolveWhisperSessionUnread(talkerId, sessionType, rawUnread, maxSeqno);
        const key: string = String(talkerId) + '_' + String(sessionType);
        const existing: WhisperSessionItem | undefined = mergedMap.get(key);
        const candidate: WhisperSessionItem = {
          talkerId: talkerId,
          sessionType: sessionType,
          uname: uname !== '' ? uname : ('用户 ' + talkerId),
          face: face,
          lastMsg: lastText !== '' ? lastText : '[消息]',
          lastTimeSec: tsSec,
          unreadCount: resolvedUnread,
          topTs: topTs,
          maxSeqno: maxSeqno,
          systemMsgType: sysType > 0 ? sysType : undefined,
          isSystemAccount: isSysAccount ? true : undefined
        };
        if (existing === undefined) {
          mergedMap.set(key, candidate);
        } else {
          const betterName: string = existing.uname.startsWith('用户 ') && !candidate.uname.startsWith('用户 ')
            ? candidate.uname
            : existing.uname;
          const betterFace: string = existing.face === '' && candidate.face !== '' ? candidate.face : existing.face;
          const betterSeq: string = (existing.maxSeqno ?? '') === '' && maxSeqno !== ''
            ? maxSeqno
            : (existing.maxSeqno ?? '');
          const mergedSysType: number = Math.max(existing.systemMsgType ?? 0, sysType);
          const mergedIsSys: boolean = existing.isSystemAccount === true || isSysAccount;
          mergedMap.set(key, {
            talkerId: existing.talkerId,
            sessionType: existing.sessionType,
            uname: betterName,
            face: betterFace,
            lastMsg: existing.lastMsg !== '[消息]' ? existing.lastMsg : candidate.lastMsg,
            lastTimeSec: Math.max(existing.lastTimeSec, candidate.lastTimeSec),
            unreadCount: Math.max(existing.unreadCount, candidate.unreadCount),
            topTs: Math.max(existing.topTs ?? 0, candidate.topTs ?? 0),
            maxSeqno: betterSeq,
            systemMsgType: mergedSysType > 0 ? mergedSysType : undefined,
            isSystemAccount: mergedIsSys ? true : undefined
          });
        }
      }
    };

    ingestResponse(primaryRes, false);
    ingestResponse(allRes, true);

    const out: WhisperSessionItem[] = [];
    mergedMap.forEach((item: WhisperSessionItem) => {
      out.push(item);
    });

    // 批量补全缺少昵称/头像的私信对象卡片
    if (needInfoMids.length > 0) {
      const cardRes: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/polymer/pc-electron/v1/user/cards',
        { 'uids': needInfoMids.join(',') }
      );
      if (cardRes.ok && cardRes.raw !== null) {
        const cd: Record<string, Object> | null = asObj(cardRes.raw['data']);
        if (cd !== null) {
          for (let i = 0; i < out.length; i++) {
            const uo: Record<string, Object> | null = asObj(cd[String(out[i].talkerId)]);
            if (uo !== null) {
              const nm: string = asStr(uo['name']).trim();
              const fc: string = Format.imgUrl(asStr(uo['face']), 100);
              if (nm !== '') {
                out[i].uname = nm;
              }
              if (fc !== '') {
                out[i].face = fc;
              }
            }
          }
        }
      }
    }

    // 排序：置顶会话优先 -> 未读会话紧随其后（确保任何历史/未关注未读都在首屏醒目可见）-> 最近消息时间倒序
    out.sort((a: WhisperSessionItem, b: WhisperSessionItem) => {
      const aTop: number = a.topTs ?? 0;
      const bTop: number = b.topTs ?? 0;
      if (aTop > 0 && bTop <= 0) {
        return -1;
      }
      if (aTop <= 0 && bTop > 0) {
        return 1;
      }
      if (aTop > 0 && bTop > 0 && aTop !== bTop) {
        return bTop - aTop;
      }
      const aUnread: boolean = a.unreadCount > 0;
      const bUnread: boolean = b.unreadCount > 0;
      if (aUnread && !bUnread) {
        return -1;
      }
      if (!aUnread && bUnread) {
        return 1;
      }
      return b.lastTimeSec - a.lastTimeSec;
    });

    return { ok: true, items: out };
  }

  /** 拉取私信会话列表 */
  static async fetchWhisperSessions(): Promise<WhisperSessionItem[]> {
    const res: WhisperSessionsResult = await BiliMessageApi.fetchWhisperSessionsResult();
    return res.items;
  }

  /** 拉取与指定用户的私信聊天记录（同时返回最新 maxSeqno 供精准已读回执） */
  static async fetchWhisperMessagesWithMeta(talkerId: number, sessionType: number = 1): Promise<WhisperMessagesFetchResult> {
    if (!BiliHttp.hasLoginCookie() || talkerId <= 0) {
      return { items: [], maxSeqno: '' };
    }
    const sType: number = sessionType > 0 ? Math.floor(sessionType) : 1;
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_VC_BASE + '/svr_sync/v1/svr_sync/fetch_session_msgs',
      {
        'talker_id': String(talkerId),
        'session_type': String(sType),
        'size': '40',
        'sender_device_id': '1',
        'build': '0',
        'mobi_app': 'web'
      },
      { 'referer': 'https://message.bilibili.com/' },
      true
    );
    if (!res.ok || res.raw === null) {
      return { items: [], maxSeqno: '' };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    let maxSeqno: string = data !== null ? asStr(data['max_seqno']).trim() : '';
    if (maxSeqno === '0') {
      maxSeqno = '';
    }
    const list = data !== null ? data['messages'] : undefined;
    if (!Array.isArray(list)) {
      return { items: [], maxSeqno: maxSeqno };
    }
    const out: WhisperMessageItem[] = [];
    for (let i = list.length - 1; i >= 0; i--) {
      const o: Record<string, Object> | null = asObj(list[i] as Object);
      if (o === null) {
        continue;
      }
      const msgSeq: string = asStr(o['msg_seqno']).trim();
      if (maxSeqno === '' && msgSeq !== '' && msgSeq !== '0') {
        maxSeqno = msgSeq;
      }
      const msgType: number = Math.floor(asNum(o['msg_type'], 1));
      const rawC: string = asStr(o['content']);
      const isRecalled: boolean = msgType === 5 || asNum(o['msg_status']) === 1;
      const parsedMsg: ParsedWhisperContent = isRecalled
        ? { text: '[已撤回消息]', summary: '[已撤回消息]' }
        : parseWhisperMessageContent(msgType, rawC);
      out.push({
        msgKey: asStr(o['msg_key']),
        senderUid: asNum(o['sender_uid']),
        receiverId: asNum(o['receiver_id']),
        content: parsedMsg.text !== '' ? parsedMsg.text : '[富媒体消息]',
        timestamp: asNum(o['timestamp']),
        msgType: msgType,
        recalled: isRecalled,
        card: parsedMsg.card
      });
    }
    if (list.length > 0 && maxSeqno === '') {
      const newestObj: Record<string, Object> | null = asObj(list[0] as Object);
      if (newestObj !== null) {
        const newestSeq: string = asStr(newestObj['msg_seqno']).trim();
        if (newestSeq !== '' && newestSeq !== '0') {
          maxSeqno = newestSeq;
        }
      }
    }
    return { items: out, maxSeqno: maxSeqno };
  }

  /** 拉取与指定用户的私信聊天记录 */
  static async fetchWhisperMessages(talkerId: number, sessionType: number = 1): Promise<WhisperMessageItem[]> {
    const res: WhisperMessagesFetchResult = await BiliMessageApi.fetchWhisperMessagesWithMeta(talkerId, sessionType);
    return res.items;
  }

  private static async postImGrpcRaw(
    path: string,
    reqBytes: Uint8Array,
    accessKey: string,
    myMid: number
  ): Promise<HttpBytesResult> {
    const buvid: string = BiliHttp.appBuvid();
    const auroraEid: string = BiliHttp.auroraEid(myMid);
    const framed: ArrayBuffer = frameGrpcPayload(reqBytes);
    const hosts: string[] = [BILI_IM_GRPC_PRIMARY_BASE, BILI_IM_GRPC_FALLBACK_BASE];
    let lastRes: HttpBytesResult = { ok: false, statusCode: 0, data: null, headers: {} };
    for (let i = 0; i < hosts.length; i++) {
      const headers: Record<string, string> = buildAppGrpcHeaders(buvid, accessKey, myMid, auroraEid);
      const res: HttpBytesResult = await BiliHttp.postRawBytes(hosts[i] + path, framed, headers);
      lastRes = res;
      const st: GrpcStatusDecoded = decodeGrpcStatusFromHeaders(res.headers);
      if (st.grpcStatus >= 0) {
        return res;
      }
      DiagLog.record('MSG', 'im_grpc_host_miss idx=' + String(i) + ' http=' + String(res.statusCode));
      hilog.warn(0x0000, IM_LOG_TAG, 'im_grpc host_miss idx=%{public}d path=%{public}s http=%{public}d', i, path, res.statusCode);
    }
    return lastRes;
  }

  /** 拉取官方 App gRPC 最近分享好友列表（ImInterface/ShareList），失败时返回空数组不阻断 Web 会话兜底 */
  private static async fetchImGrpcShareList(limit: number = 12): Promise<ImShareSessionRaw[]> {
    if (!BiliHttp.hasLoginCookie()) {
      return [];
    }
    const myMid: number = await BiliAuthApi.resolveLoggedInMid();
    const accessKey: string = await BiliAuthApi.ensureAppAccessKey();
    if (myMid <= 0 || accessKey === '') {
      return [];
    }
    const reqBytes: Uint8Array = encodeImShareListReq(limit, 0);
    let res: HttpBytesResult = await BiliMessageApi.postImGrpcRaw(BILI_GRPC_IM_SHARE_LIST, reqBytes, accessKey, myMid);
    let st: GrpcStatusDecoded = decodeGrpcStatusFromHeaders(res.headers);
    if (st.grpcStatus > 0 && isImAuthFailureCode(st.bizCode, st.grpcStatus)) {
      BiliAuthApi.invalidateAppAccessKey('im_share_list_' + String(st.bizCode));
      const refreshed: string = await BiliAuthApi.ensureAppAccessKey(true);
      if (refreshed !== '') {
        res = await BiliMessageApi.postImGrpcRaw(BILI_GRPC_IM_SHARE_LIST, reqBytes, refreshed, myMid);
        st = decodeGrpcStatusFromHeaders(res.headers);
      }
    }
    if (st.grpcStatus !== 0 || !res.ok || res.data === null || res.data.byteLength < 5) {
      hilog.warn(0x0000, IM_LOG_TAG, 'im_share_list skip grpc=%{public}d biz=%{public}d http=%{public}d',
        st.grpcStatus, st.bizCode, res.statusCode);
      return [];
    }
    const unframed: GrpcUnframeResult = unframeGrpcPayload(res.data);
    if (!unframed.ok || unframed.payload === null) {
      return [];
    }
    const items: ImShareSessionRaw[] = decodeImShareListReply(unframed.payload);
    hilog.info(0x0000, IM_LOG_TAG, 'im_share_list ok count=%{public}d', items.length);
    return items;
  }

  /** 拉取视频转发浮层专用的「最近可转发私信好友」列表（合并官方 ShareList 与去系统号后的最近私信会话） */
  static async fetchWhisperShareContacts(limit: number = 12): Promise<WhisperSessionItem[]> {
    if (!BiliHttp.hasLoginCookie()) {
      return [];
    }
    const myMid: number = await BiliAuthApi.resolveLoggedInMid();
    const grpcTask: Promise<ImShareSessionRaw[]> = BiliMessageApi.fetchImGrpcShareList(limit).catch((): ImShareSessionRaw[] => []);
    const webTask: Promise<WhisperSessionsResult> = BiliMessageApi.fetchWhisperSessionsResult().catch((): WhisperSessionsResult => {
      return { ok: false, items: [] };
    });
    const grpcItems: ImShareSessionRaw[] = await grpcTask;
    const webRes: WhisperSessionsResult = await webTask;
    return mergeWhisperShareContacts(grpcItems, webRes.items, myMid, limit);
  }

  /** 通过官方 App gRPC 通道发送私信（支持 msg_type=7 视频/番剧卡片、msg_type=1 文本与 msg_type=5 撤回） */
  private static async sendImGrpcMessage(
    myMid: number,
    receiverId: number,
    receiverType: number,
    msgType: number,
    content: string
  ): Promise<WhisperSendResult> {
    if (myMid <= 0 || receiverId <= 0 || content === '') {
      return { ok: false, code: -400, message: '私信参数无效', msgKey: '', via: 'grpc' };
    }
    let accessKey: string = await BiliAuthApi.ensureAppAccessKey();
    if (accessKey === '') {
      return {
        ok: false,
        code: -101,
        message: '未能获取 App 私信凭据，请重新登录后再试',
        msgKey: '',
        via: 'grpc_no_ak'
      };
    }

    const attemptOnce = async (token: string): Promise<WhisperSendResult> => {
      const reqBytes: Uint8Array | null = encodeImSendMsgReq({
        senderUid: myMid,
        receiverId: receiverId,
        receiverType: receiverType,
        msgType: msgType,
        content: content,
        timestampSec: Math.floor(Date.now() / 1000),
        devId: generateImDevId(),
        newFaceVersion: 1
      });
      if (reqBytes === null) {
        return { ok: false, code: -400, message: '私信消息编码失败', msgKey: '', via: 'grpc' };
      }
      const res: HttpBytesResult = await BiliMessageApi.postImGrpcRaw(BILI_GRPC_IM_SEND_MSG, reqBytes, token, myMid);
      const st: GrpcStatusDecoded = decodeGrpcStatusFromHeaders(res.headers);
      if (st.grpcStatus === 0 && res.ok) {
        let msgKey: string = '';
        if (res.data !== null && res.data.byteLength >= 5) {
          const unframed: GrpcUnframeResult = unframeGrpcPayload(res.data);
          if (unframed.ok && unframed.payload !== null) {
            const decoded: ImSendMsgReplyDecoded = decodeImSendMsgReply(unframed.payload);
            msgKey = decoded.msgKey;
          }
        }
        hilog.info(0x0000, IM_LOG_TAG, 'im_grpc_send ok type=%{public}d hasKey=%{public}d', msgType, msgKey !== '' ? 1 : 0);
        return { ok: true, code: 0, message: '', msgKey: msgKey, via: 'grpc' };
      }
      if (st.grpcStatus > 0) {
        DiagLog.record('MSG', 'im_grpc_send fail type=' + String(msgType) + ' grpc=' + String(st.grpcStatus) +
          ' biz=' + String(st.bizCode) + ' msg=' + st.message);
        hilog.warn(0x0000, IM_LOG_TAG, 'im_grpc_send reject type=%{public}d grpc=%{public}d biz=%{public}d',
          msgType, st.grpcStatus, st.bizCode);
        return {
          ok: false,
          code: st.bizCode !== 0 ? st.bizCode : st.grpcStatus,
          message: formatImSendErrorMessage(st.bizCode, st.message),
          msgKey: '',
          via: 'grpc'
        };
      }
      DiagLog.record('MSG', 'im_grpc_send transport_err type=' + String(msgType) + ' http=' + String(res.statusCode));
      hilog.warn(0x0000, IM_LOG_TAG, 'im_grpc_send transport_err type=%{public}d http=%{public}d', msgType, res.statusCode);
      return {
        ok: false,
        code: res.statusCode > 0 ? -res.statusCode : -1,
        message: '网络异常，私信服务暂不可达，请稍后重试',
        msgKey: '',
        via: 'grpc_transport'
      };
    };

    let result: WhisperSendResult = await attemptOnce(accessKey);
    if (!result.ok && isImAuthFailureCode(result.code)) {
      BiliAuthApi.invalidateAppAccessKey('im_send_' + String(result.code));
      const refreshed: string = await BiliAuthApi.ensureAppAccessKey(true);
      if (refreshed !== '') {
        accessKey = refreshed;
        result = await attemptOnce(accessKey);
      }
    }
    return result;
  }

  /** 通过 Web WBI 通道发送基础私信（仅 B 站 Web 端支持的 msg_type=1 文本与 msg_type=5 撤回） */
  private static async sendWebImMessage(
    myMid: number,
    receiverId: number,
    receiverType: number,
    msgType: number,
    content: string
  ): Promise<WhisperSendResult> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || myMid <= 0 || receiverId <= 0 || content === '') {
      return { ok: false, code: -101, message: '登录状态已失效，请重新登录 B 站账号', msgKey: '', via: 'web' };
    }
    await BiliHttp.ensureBuvid();
    const devId: string = generateImDevId();
    const normReceiverType: number = receiverType === 2 ? 2 : 1;
    const form: Record<string, string> = {
      'msg[sender_uid]': String(Math.floor(myMid)),
      'msg[receiver_id]': String(Math.floor(receiverId)),
      'msg[receiver_type]': String(normReceiverType),
      'msg[msg_type]': String(Math.floor(msgType)),
      'msg[msg_status]': '0',
      'msg[content]': content,
      'msg[timestamp]': String(Math.floor(Date.now() / 1000)),
      'msg[new_face_version]': '1',
      'msg[dev_id]': devId,
      'from_firework': '0',
      'build': '0',
      'mobi_app': 'web',
      'csrf_token': csrf,
      'csrf': csrf
    };
    const wbiRawQuery: Record<string, string> = {
      'w_sender_uid': String(Math.floor(myMid)),
      'w_receiver_id': String(Math.floor(receiverId)),
      'w_dev_id': devId
    };
    const webHeaders: Record<string, string> = {
      'referer': 'https://message.bilibili.com/',
      'origin': 'https://message.bilibili.com'
    };
    let signedQuery: Record<string, string> = await BiliHttp.signWbiParams(wbiRawQuery);
    let res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_VC_BASE + '/web_im/v1/web_im/send_msg',
      form,
      signedQuery,
      webHeaders
    );
    if (!res.ok && (res.code === -352 || res.code === -403)) {
      await BiliHttp.getWbiMixinKey(true);
      signedQuery = await BiliHttp.signWbiParams(wbiRawQuery);
      res = await BiliHttp.postFormJson(
        BILI_VC_BASE + '/web_im/v1/web_im/send_msg',
        form,
        signedQuery,
        webHeaders
      );
    }
    if (res.ok) {
      const dataObj: Record<string, Object> | null = res.raw !== null ? asObj(res.raw['data']) : null;
      const msgKey: string = dataObj !== null ? asStr(dataObj['msg_key']).trim() : '';
      return { ok: true, code: 0, message: '', msgKey: msgKey, via: 'web' };
    }
    DiagLog.record('MSG', 'web_im_send fail type=' + String(msgType) + ' http=' + String(res.statusCode) +
      ' code=' + String(res.code));
    return {
      ok: false,
      code: res.code,
      message: formatImSendErrorMessage(res.code, res.message),
      msgKey: '',
      via: 'web'
    };
  }

  /** 发送私信文本消息（带精准错误回传：App gRPC 优先，仅无凭据或传输异常时自动回退 WBI Web 通道） */
  static async sendWhisperMessageDetailed(
    receiverId: number,
    text: string,
    sessionType: number = 1
  ): Promise<WhisperSendResult> {
    if (!BiliHttp.hasLoginCookie()) {
      return { ok: false, code: -101, message: '请先登录 B 站账号', msgKey: '', via: 'guard' };
    }
    const clean: string = text.trim();
    if (receiverId <= 0 || clean === '') {
      return { ok: false, code: -400, message: '请输入私信内容', msgKey: '', via: 'guard' };
    }
    const myMid: number = await BiliAuthApi.resolveLoggedInMid();
    if (myMid <= 0) {
      return { ok: false, code: -101, message: '登录状态已失效，请重新登录 B 站账号', msgKey: '', via: 'guard' };
    }
    const normType: number = sessionType === 2 ? 2 : 1;
    if (normType === 1 && Math.floor(receiverId) === Math.floor(myMid)) {
      return { ok: false, code: 21026, message: formatImSendErrorMessage(21026), msgKey: '', via: 'guard' };
    }
    const contentPayload: Record<string, string> = {};
    contentPayload['content'] = clean;
    const jsonContent: string = JSON.stringify(contentPayload);

    const grpcRes: WhisperSendResult = await BiliMessageApi.sendImGrpcMessage(
      myMid,
      receiverId,
      normType,
      IM_MSG_TYPE_TEXT,
      jsonContent
    );
    if (grpcRes.ok || isImBusinessRejectCode(grpcRes.code)) {
      return grpcRes;
    }
    return await BiliMessageApi.sendWebImMessage(myMid, receiverId, normType, IM_MSG_TYPE_TEXT, jsonContent);
  }

  /** 发送私信文本消息 */
  static async sendWhisperMessage(receiverId: number, text: string, sessionType: number = 1): Promise<boolean> {
    const res: WhisperSendResult = await BiliMessageApi.sendWhisperMessageDetailed(receiverId, text, sessionType);
    return res.ok;
  }

  /**
   * 发送私信视频/番剧卡片消息（msg_type=7 / EN_MSG_TYPE_SHARE_V2，带精准错误回传）：
   * - B 站 Web 端 `/web_im/v1/web_im/send_msg` 仅允许 msg_type=1/2/5、会直接拒收 msg_type=7；
   * - 必须走官方 App gRPC `/bilibili.im.interface.v1.ImInterface/SendMsg` 发送视频卡片；
   * - 若填写了附言，卡片发送成功后追加发送一条文本私信并返回 extraTextOk 状态。
   */
  static async sendWhisperVideoCardDetailed(
    receiverId: number,
    aid: number,
    bvid: string,
    title: string,
    cover: string,
    ownerName: string,
    ownerMid: number,
    extraText: string = '',
    isBangumi: boolean = false,
    epId: number = 0,
    sessionType: number = 1
  ): Promise<WhisperSendResult> {
    if (!BiliHttp.hasLoginCookie()) {
      return { ok: false, code: -101, message: '请先登录 B 站账号', msgKey: '', via: 'guard' };
    }
    if (receiverId <= 0) {
      return { ok: false, code: -400, message: '请选择要转发的私信好友', msgKey: '', via: 'guard' };
    }
    const myMid: number = await BiliAuthApi.resolveLoggedInMid();
    if (myMid <= 0) {
      return { ok: false, code: -101, message: '登录状态已失效，请重新登录 B 站账号', msgKey: '', via: 'guard' };
    }
    const normType: number = sessionType === 2 ? 2 : 1;
    if (normType === 1 && Math.floor(receiverId) === Math.floor(myMid)) {
      return { ok: false, code: 21026, message: formatImSendErrorMessage(21026), msgKey: '', via: 'guard' };
    }
    const built: WhisperVideoCardBuildResult = buildWhisperVideoCardContent({
      aid: aid,
      bvid: bvid,
      title: title,
      cover: cover,
      ownerName: ownerName,
      ownerMid: ownerMid,
      isBangumi: isBangumi,
      epId: epId
    });
    if (!built.ok) {
      return { ok: false, code: -400, message: built.errorMsg, msgKey: '', via: 'guard' };
    }

    const cardRes: WhisperSendResult = await BiliMessageApi.sendImGrpcMessage(
      myMid,
      receiverId,
      normType,
      IM_MSG_TYPE_SHARE_V2,
      built.contentJson
    );
    if (!cardRes.ok) {
      return cardRes;
    }
    const cleanExtra: string = extraText.trim();
    if (cleanExtra !== '') {
      const extraRes: WhisperSendResult = await BiliMessageApi.sendWhisperMessageDetailed(
        receiverId,
        cleanExtra,
        normType
      );
      return {
        ok: true,
        code: 0,
        message: '',
        msgKey: cardRes.msgKey,
        via: cardRes.via,
        extraTextOk: extraRes.ok
      };
    }
    return cardRes;
  }

  /** 发送私信视频卡片消息（兼容旧 boolean 签名） */
  static async sendWhisperVideoCard(
    receiverId: number,
    aid: number,
    bvid: string,
    title: string,
    cover: string,
    ownerName: string,
    ownerMid: number,
    extraText: string = '',
    isBangumi: boolean = false,
    epId: number = 0,
    sessionType: number = 1
  ): Promise<boolean> {
    const res: WhisperSendResult = await BiliMessageApi.sendWhisperVideoCardDetailed(
      receiverId,
      aid,
      bvid,
      title,
      cover,
      ownerName,
      ownerMid,
      extraText,
      isBangumi,
      epId,
      sessionType
    );
    return res.ok;
  }

  /** 撤回已发送的私信（msg_type=5，带精准错误回传：App gRPC 优先，异常自动回退 WBI Web 通道） */
  static async recallWhisperMessageDetailed(
    receiverId: number,
    msgKey: string,
    sessionType: number = 1
  ): Promise<WhisperSendResult> {
    const cleanKey: string = msgKey.trim();
    if (!BiliHttp.hasLoginCookie() || receiverId <= 0 || cleanKey === '') {
      return { ok: false, code: -400, message: '撤回参数无效', msgKey: '', via: 'guard' };
    }
    const myMid: number = await BiliAuthApi.resolveLoggedInMid();
    if (myMid <= 0) {
      return { ok: false, code: -101, message: '登录状态已失效，请重新登录 B 站账号', msgKey: '', via: 'guard' };
    }
    const normType: number = sessionType === 2 ? 2 : 1;
    const grpcRes: WhisperSendResult = await BiliMessageApi.sendImGrpcMessage(
      myMid,
      receiverId,
      normType,
      IM_MSG_TYPE_RECALL,
      cleanKey
    );
    if (grpcRes.ok || isImBusinessRejectCode(grpcRes.code)) {
      return grpcRes;
    }
    return await BiliMessageApi.sendWebImMessage(myMid, receiverId, normType, IM_MSG_TYPE_RECALL, cleanKey);
  }

  /** 撤回已发送的私信（msg_type=5） */
  static async recallWhisperMessage(receiverId: number, msgKey: string, sessionType: number = 1): Promise<boolean> {
    const res: WhisperSendResult = await BiliMessageApi.recallWhisperMessageDetailed(receiverId, msgKey, sessionType);
    return res.ok;
  }

  /** 移除私信会话（不删除云端历史聊天记录） */
  static async removeWhisperSession(talkerId: number, sessionType: number = 1): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || talkerId <= 0) {
      return false;
    }
    const normType: number = sessionType > 0 ? Math.floor(sessionType) : 1;
    const msgHeaders: Record<string, string> = {
      'referer': 'https://message.bilibili.com/',
      'origin': 'https://message.bilibili.com'
    };
    const rawParams: Record<string, string> = {
      'talker_id': String(talkerId),
      'session_type': String(normType),
      'build': '0',
      'mobi_app': 'web',
      'csrf_token': csrf,
      'csrf': csrf
    };
    let signed: Record<string, string> = await BiliHttp.signWbiParams(rawParams);
    let res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_VC_BASE + '/session_svr/v1/session_svr/remove_session',
      signed,
      undefined,
      msgHeaders
    );
    if (!res.ok && (res.code === -352 || res.code === -403)) {
      await BiliHttp.getWbiMixinKey(true);
      signed = await BiliHttp.signWbiParams(rawParams);
      res = await BiliHttp.postFormJson(
        BILI_VC_BASE + '/session_svr/v1/session_svr/remove_session',
        signed,
        undefined,
        msgHeaders
      );
    }
    if (!res.ok && res.code !== -101) {
      res = await BiliHttp.postFormJson(
        BILI_VC_BASE + '/session_svr/v1/session_svr/remove_session',
        rawParams,
        undefined,
        msgHeaders
      );
    }
    const confirmed: boolean = res.ok &&
      res.raw !== null &&
      typeof res.raw['code'] === 'number' &&
      (res.raw['code'] as number) === 0;
    if (confirmed) {
      BiliMessageApi.markWhisperSessionDeleted(talkerId, normType);
      BiliMessageApi.markWhisperTalkerCleared(talkerId, normType);
    } else {
      DiagLog.record('MSG', 'del_session fail stype=' + String(normType) + ' http=' + String(res.statusCode) + ' code=' + String(res.code));
    }
    return confirmed;
  }

  /** 设置或取消私信会话置顶（op_type: 0=置顶, 1=取消置顶） */
  static async setWhisperSessionTop(talkerId: number, isTop: boolean, sessionType: number = 1): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || talkerId <= 0) {
      return false;
    }
    const rawParams: Record<string, string> = {
      'talker_id': String(talkerId),
      'session_type': String(sessionType > 0 ? sessionType : 1),
      'op_type': isTop ? '0' : '1',
      'build': '0',
      'mobi_app': 'web',
      'csrf_token': csrf,
      'csrf': csrf
    };
    let signed: Record<string, string> = await BiliHttp.signWbiParams(rawParams);
    let res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_VC_BASE + '/session_svr/v1/session_svr/set_top',
      signed,
      undefined,
      { 'referer': 'https://message.bilibili.com/' }
    );
    if (!res.ok && (res.code === -352 || res.code === -403)) {
      await BiliHttp.getWbiMixinKey(true);
      signed = await BiliHttp.signWbiParams(rawParams);
      res = await BiliHttp.postFormJson(
        BILI_VC_BASE + '/session_svr/v1/session_svr/set_top',
        signed,
        undefined,
        { 'referer': 'https://message.bilibili.com/' }
      );
    }
    return res.ok;
  }

  /** 轻量扫描全部未读私信会话（含折叠/未关注/系统通知/粉丝团，供「全部已读」批量清零使用） */
  static async fetchUnreadWhisperTargets(): Promise<UnreadWhisperTarget[]> {
    if (!BiliHttp.hasLoginCookie()) {
      return [];
    }
    const reqs: HttpJsonResult[] = await Promise.all([
      BiliHttp.getJson(
        BILI_VC_BASE + '/session_svr/v1/session_svr/get_sessions',
        {
          'session_type': '4',
          'group_fold': '0',
          'unfollow_fold': '0',
          'size': '100',
          'build': '0',
          'mobi_app': 'web'
        },
        { 'referer': 'https://message.bilibili.com/' },
        true
      ),
      BiliHttp.getJson(
        BILI_VC_BASE + '/session_svr/v1/session_svr/get_sessions',
        {
          'session_type': '2',
          'group_fold': '0',
          'unfollow_fold': '0',
          'sort_rule': '2',
          'size': '50',
          'build': '0',
          'mobi_app': 'web'
        },
        { 'referer': 'https://message.bilibili.com/' },
        true
      )
    ]);
    const targetMap: Map<string, UnreadWhisperTarget> = new Map<string, UnreadWhisperTarget>();
    for (let rIdx = 0; rIdx < reqs.length; rIdx++) {
      const res: HttpJsonResult = reqs[rIdx];
      if (!res.ok || res.raw === null) {
        continue;
      }
      const data: Record<string, Object> | null = asObj(res.raw['data']);
      const list = data !== null ? data['session_list'] : undefined;
      if (!Array.isArray(list)) {
        continue;
      }
      for (let i = 0; i < list.length; i++) {
        const o: Record<string, Object> | null = asObj(list[i] as Object);
        if (o === null) {
          continue;
        }
        const talkerId: number = asNum(o['talker_id']);
        const unread: number = Math.max(0, Math.floor(asNum(o['unread_count'])));
        if (talkerId <= 0 || unread <= 0) {
          continue;
        }
        const sTypeRaw: number = Math.floor(asNum(o['session_type'], 1));
        const sType: number = sTypeRaw > 0 ? sTypeRaw : 1;
        const lastObj: Record<string, Object> | null = asObj(o['last_msg']);
        const rawMaxSeq: string = asStr(o['max_seqno']).trim();
        const lastMsgSeq: string = lastObj !== null ? asStr(lastObj['msg_seqno']).trim() : '';
        const bestSeq: string = (rawMaxSeq !== '' && rawMaxSeq !== '0') ? rawMaxSeq : lastMsgSeq;
        const key: string = String(talkerId) + '_' + String(sType);
        const existing: UnreadWhisperTarget | undefined = targetMap.get(key);
        if (existing === undefined || (existing.maxSeqno === '' && bestSeq !== '')) {
          targetMap.set(key, {
            talkerId: talkerId,
            sessionType: sType,
            unreadCount: unread,
            maxSeqno: bestSeq
          });
        }
      }
    }
    const out: UnreadWhisperTarget[] = [];
    targetMap.forEach((v: UnreadWhisperTarget) => {
      out.push(v);
    });
    return out;
  }

  /** 将指定私信会话标记为已读 */
  static async ackWhisperSession(talkerId: number, ackSeqno: string = '', sessionType: number = 1): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || talkerId <= 0) {
      return false;
    }
    const sType: number = sessionType > 0 ? Math.floor(sessionType) : 1;
    const form: Record<string, string> = {
      'talker_id': String(talkerId),
      'session_type': String(sType),
      'build': '0',
      'mobi_app': 'web',
      'csrf_token': csrf,
      'csrf': csrf
    };
    const cleanSeq: string = ackSeqno.trim();
    if (cleanSeq !== '' && cleanSeq !== '0') {
      form['ack_seqno'] = cleanSeq;
    }
    const ackHeaders: Record<string, string> = {
      'referer': 'https://message.bilibili.com/',
      'origin': 'https://message.bilibili.com'
    };
    let res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_VC_BASE + '/session_svr/v1/session_svr/update_ack',
      form,
      undefined,
      ackHeaders
    );
    if (!res.ok && (res.code === -352 || res.code === -403)) {
      await BiliHttp.getWbiMixinKey(true);
      const signed: Record<string, string> = await BiliHttp.signWbiParams(form);
      res = await BiliHttp.postFormJson(
        BILI_VC_BASE + '/session_svr/v1/session_svr/update_ack',
        signed,
        undefined,
        ackHeaders
      );
    }
    if (!res.ok) {
      const signedGet: Record<string, string> = await BiliHttp.signWbiParams(form);
      res = await BiliHttp.getJson(
        BILI_VC_BASE + '/session_svr/v1/session_svr/update_ack',
        signedGet,
        { 'referer': 'https://message.bilibili.com/' }
      );
    }
    if (res.ok) {
      BiliMessageApi.markWhisperTalkerCleared(talkerId, sType, cleanSeq);
    }
    return res.ok;
  }
}
