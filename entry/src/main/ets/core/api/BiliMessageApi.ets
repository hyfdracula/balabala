import { hilog } from '@kit.PerformanceAnalysisKit';
import { DiagLog } from '../../common/DiagLog';
import { Format } from '../../common/Format';
import {
  MessageFeedItem,
  MessageFeedPageResult,
  MessageUnreadCounts,
  WhisperMessageItem,
  WhisperSessionItem
} from '../../common/Types';
import { BILI_API_BASE, BILI_VC_BASE, BiliHttp, HttpBytesResult, HttpJsonResult } from '../net/BiliHttp';
import { asNum, asObj, asStr } from './BiliApiJson';
import { BiliAuthApi } from './BiliAuthApi';
import { BiliEmoteApi } from './BiliEmoteApi';
import {
  BILI_GRPC_IM_SEND_MSG,
  BILI_GRPC_IM_SHARE_LIST,
  BILI_IM_GRPC_FALLBACK_BASE,
  BILI_IM_GRPC_PRIMARY_BASE,
  buildWhisperVideoCardContent,
  canDecodeImShareListResponse,
  decodeImShareListReply,
  encodeImSendMsgReq,
  encodeImShareListReq,
  evaluateImGrpcSendResponse,
  formatImSendErrorMessage,
  generateImDevId,
  IM_MSG_TYPE_RECALL,
  IM_MSG_TYPE_SHARE_V2,
  IM_MSG_TYPE_TEXT,
  IM_NEW_FACE_VERSION,
  ImEmotionInfo,
  ImGrpcSendEvalResult,
  ImShareRelationCandidate,
  ImShareSessionRaw,
  isImAuthFailureCode,
  isImBusinessRejectCode,
  isImGrpcResponseTerminal,
  isWhisperSessionSystemAccount,
  mergeWhisperShareContacts,
  parseShareRelationCandidates,
  parseWhisperEInfosJson,
  parseWhisperUserCardsMap,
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
import { ParsedWhisperContent, parseWhisperMessageContent } from './WhisperMessageParser';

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

  private static async getVcJsonWithWbiRetry(path: string, params: Record<string, string>): Promise<HttpJsonResult> {
    await BiliHttp.ensureBuvid();
    const msgHeaders: Record<string, string> = {
      'referer': 'https://message.bilibili.com/',
      'origin': 'https://message.bilibili.com'
    };
    const signed: Record<string, string> = await BiliHttp.signWbiParams(params);
    let res: HttpJsonResult = await BiliHttp.getJson(BILI_VC_BASE + path, signed, msgHeaders, true);
    if (!res.ok && (res.code === -352 || res.code === -403 || res.code === -412 || res.statusCode === 412)) {
      await BiliHttp.getWbiMixinKey(true);
      const retrySigned: Record<string, string> = await BiliHttp.signWbiParams(params);
      res = await BiliHttp.getJson(BILI_VC_BASE + path, retrySigned, msgHeaders, true);
    }
    if (!res.ok && res.code === -400) {
      res = await BiliHttp.getJson(BILI_VC_BASE + path, params, msgHeaders, true);
    }
    return res;
  }

  /** 拉取私信会话列表（合并主列表与未关注/系统业务会话，并与 single_unread 口径对齐，置顶/未读优先展示） */
  static async fetchWhisperSessionsResult(): Promise<WhisperSessionsResult> {
    if (!BiliHttp.hasLoginCookie()) {
      return { ok: true, items: [] };
    }
    const reqs: HttpJsonResult[] = await Promise.all([
      BiliMessageApi.getVcJsonWithWbiRetry(
        '/session_svr/v1/session_svr/get_sessions',
        {
          'session_type': '1',
          'group_fold': '1',
          'unfollow_fold': '0',
          'sort_rule': '2',
          'size': '50',
          'build': '0',
          'mobi_app': 'web',
          'web_location': '333.1296'
        }
      ),
      BiliMessageApi.getVcJsonWithWbiRetry(
        '/session_svr/v1/session_svr/get_sessions',
        {
          'session_type': '4',
          'group_fold': '1',
          'unfollow_fold': '0',
          'size': '100',
          'build': '0',
          'mobi_app': 'web',
          'web_location': '333.1296'
        }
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
        const accName: string = acc !== null ? asStr(acc['name']).trim() : '';
        const accPic: string = acc !== null ? asStr(acc['pic_url']).trim() : '';
        const isSysAccount: boolean = isWhisperSessionSystemAccount(talkerId, sysType, accName, accPic);
        let lastText: string = '';
        if (lastObj !== null) {
          const lastType: number = Math.floor(asNum(lastObj['msg_type'], 1));
          const rawC: string = asStr(lastObj['content']);
          const parsedLast: ParsedWhisperContent = parseWhisperMessageContent(lastType, rawC);
          lastText = parsedLast.summary;
        }
        let uname: string = accName;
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
        let face: string = accPic !== '' ? Format.imgUrl(accPic, 100) : '';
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

    // 批量补全缺少昵称/头像的私信对象卡片（主接口 pc-electron + VC 官方 account/v1/user/cards 双通道兜底）
    if (needInfoMids.length > 0) {
      const cardHeaders: Record<string, string> = { 'referer': 'https://message.bilibili.com/' };
      const cardRes: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/polymer/pc-electron/v1/user/cards',
        { 'uids': needInfoMids.join(',') },
        cardHeaders
      );
      const cardMap: Map<number, ImShareRelationCandidate> = cardRes.ok && cardRes.raw !== null
        ? parseWhisperUserCardsMap(cardRes.raw['data'])
        : new Map<number, ImShareRelationCandidate>();
      const missingMids: number[] = [];
      for (let i = 0; i < needInfoMids.length; i++) {
        const mid: number = needInfoMids[i];
        const hit: ImShareRelationCandidate | undefined = cardMap.get(mid);
        if (hit === undefined || hit.uname === '') {
          missingMids.push(mid);
        }
      }
      if (missingMids.length > 0) {
        const vcCardRes: HttpJsonResult = await BiliHttp.getJson(
          BILI_VC_BASE + '/account/v1/user/cards',
          { 'uids': missingMids.join(','), 'build': '0', 'mobi_app': 'web' },
          cardHeaders
        );
        if (vcCardRes.ok && vcCardRes.raw !== null) {
          const vcMap: Map<number, ImShareRelationCandidate> = parseWhisperUserCardsMap(vcCardRes.raw['data']);
          vcMap.forEach((val: ImShareRelationCandidate, k: number) => {
            const prev: ImShareRelationCandidate | undefined = cardMap.get(k);
            if (prev === undefined || (prev.uname === '' && val.uname !== '') || (prev.face === '' && val.face !== '')) {
              cardMap.set(k, {
                mid: k,
                uname: (prev !== undefined && prev.uname !== '') ? prev.uname : val.uname,
                face: (prev !== undefined && prev.face !== '') ? prev.face : val.face
              });
            }
          });
        }
      }
      if (cardMap.size > 0) {
        for (let i = 0; i < out.length; i++) {
          const uo: ImShareRelationCandidate | undefined = cardMap.get(out[i].talkerId);
          if (uo !== undefined) {
            if (uo.uname !== '') {
              out[i].uname = uo.uname;
            }
            const fc: string = Format.imgUrl(uo.face, 100);
            if (fc !== '') {
              out[i].face = fc;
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
    const res: HttpJsonResult = await BiliMessageApi.getVcJsonWithWbiRetry(
      '/svr_sync/v1/svr_sync/fetch_session_msgs',
      {
        'talker_id': String(talkerId),
        'session_type': String(sType),
        'size': '40',
        'sender_device_id': '1',
        'build': '0',
        'mobi_app': 'web'
      }
    );
    if (!res.ok || res.raw === null) {
      return { items: [], maxSeqno: '' };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data !== null) {
      const eInfos: ImEmotionInfo[] = parseWhisperEInfosJson(data['e_infos']);
      if (eInfos.length > 0) {
        BiliEmoteApi.registerFromWhisperEInfos(eInfos);
      }
    }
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
      if (isImGrpcResponseTerminal(res.ok, res.headers, res.data)) {
        return res;
      }
      const missSt: GrpcStatusDecoded = decodeGrpcStatusFromHeaders(res.headers);
      DiagLog.record('MSG', 'im_grpc_host_miss idx=' + String(i) + ' http=' + String(res.statusCode) +
        ' grpc=' + String(missSt.grpcStatus));
      hilog.warn(0x0000, IM_LOG_TAG, 'im_grpc host_miss idx=%{public}d path=%{public}s http=%{public}d grpc=%{public}d',
        i, path, res.statusCode, missSt.grpcStatus);
    }
    return lastRes;
  }

  /** 拉取官方 App gRPC 最近分享好友列表（ImInterface/ShareList），失败时返回空数组不阻断 Web 会话与互关好友兜底 */
  private static async fetchImGrpcShareList(limit: number = 12): Promise<ImShareSessionRaw[]> {
    if (!BiliHttp.hasLoginCookie()) {
      return [];
    }
    const myMid: number = await BiliAuthApi.resolveLoggedInMid();
    let accessKey: string = await BiliAuthApi.ensureAppAccessKey();
    let forcedBeforeAttempt: boolean = false;
    if (myMid > 0 && accessKey === '') {
      // 用户主动打开转发浮层或手动重试时，绕过后台 90s 冷却现换一次 App 凭据（对齐 sendImGrpcMessage）
      forcedBeforeAttempt = true;
      accessKey = await BiliAuthApi.ensureAppAccessKey(true);
    }
    if (myMid <= 0 || accessKey === '') {
      DiagLog.record('MSG', 'im_share_list no_ak mid=' + String(myMid));
      return [];
    }
    const reqBytes: Uint8Array = encodeImShareListReq(limit, 0);
    let res: HttpBytesResult = await BiliMessageApi.postImGrpcRaw(BILI_GRPC_IM_SHARE_LIST, reqBytes, accessKey, myMid);
    let st: GrpcStatusDecoded = decodeGrpcStatusFromHeaders(res.headers);
    if (st.grpcStatus > 0 && isImAuthFailureCode(st.bizCode, st.grpcStatus) && !forcedBeforeAttempt) {
      BiliAuthApi.invalidateAppAccessKey('im_share_list_' + String(st.bizCode !== 0 ? st.bizCode : st.grpcStatus));
      const refreshed: string = await BiliAuthApi.ensureAppAccessKey(true);
      if (refreshed !== '') {
        res = await BiliMessageApi.postImGrpcRaw(BILI_GRPC_IM_SHARE_LIST, reqBytes, refreshed, myMid);
        st = decodeGrpcStatusFromHeaders(res.headers);
      }
    }
    if (!canDecodeImShareListResponse(res.ok, res.headers, res.data) || res.data === null || res.data.byteLength < 5) {
      DiagLog.record('MSG', 'im_share_list skip grpc=' + String(st.grpcStatus) + ' biz=' + String(st.bizCode) +
        ' http=' + String(res.statusCode));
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

  /** 拉取当前账号 B 站互关好友（GET /x/relation/friends，作为私信分享浮层的好友补全通道） */
  private static async fetchMutualFriendsForShare(myMid: number, pageSize: number = 30): Promise<ImShareRelationCandidate[]> {
    if (!BiliHttp.hasLoginCookie()) {
      return [];
    }
    await BiliHttp.ensureBuvid();
    const ps: number = Math.max(10, Math.min(50, Math.floor(pageSize)));
    const params: Record<string, string> = { 'pn': '1', 'ps': String(ps) };
    const headers: Record<string, string> = {
      'referer': myMid > 0 ? ('https://space.bilibili.com/' + String(myMid) + '/fans/follow') : 'https://message.bilibili.com/'
    };
    let res: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/x/relation/friends', params, headers);
    if (!res.ok && (res.code === -352 || res.code === -403 || res.code === -412 || res.statusCode === 412)) {
      res = await BiliHttp.getWbiJson(BILI_API_BASE + '/x/relation/friends', params, headers);
    }
    if (!res.ok || res.raw === null) {
      DiagLog.record('MSG', 'share_friends fail http=' + String(res.statusCode) + ' code=' + String(res.code));
      return [];
    }
    return parseShareRelationCandidates(res.raw);
  }

  /** 拉取常访问/最近关注列表（仅在最近私信好友与互关好友均为空时兜底，避免无私信历史用户看到空列表） */
  private static async fetchFollowingsFallbackForShare(myMid: number, pageSize: number = 20): Promise<ImShareRelationCandidate[]> {
    if (!BiliHttp.hasLoginCookie() || myMid <= 0) {
      return [];
    }
    await BiliHttp.ensureBuvid();
    const ps: number = Math.max(10, Math.min(50, Math.floor(pageSize)));
    const headers: Record<string, string> = {
      'referer': 'https://space.bilibili.com/' + String(myMid) + '/fans/follow'
    };
    const fetchWithOrder = async (orderType: string): Promise<ImShareRelationCandidate[]> => {
      const params: Record<string, string> = {
        'vmid': String(Math.floor(myMid)),
        'pn': '1',
        'ps': String(ps),
        'order': 'desc'
      };
      if (orderType !== '') {
        params['order_type'] = orderType;
      }
      let res: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/x/relation/followings', params, headers);
      if (!res.ok && (res.code === -352 || res.code === -403 || res.code === -412 || res.statusCode === 412)) {
        res = await BiliHttp.getWbiJson(BILI_API_BASE + '/x/relation/followings', params, headers);
      }
      if (!res.ok || res.raw === null) {
        return [];
      }
      return parseShareRelationCandidates(res.raw);
    };
    const attentionList: ImShareRelationCandidate[] = await fetchWithOrder('attention');
    if (attentionList.length > 0) {
      return attentionList;
    }
    return await fetchWithOrder('');
  }

  /** 拉取视频转发浮层专用的「可转发好友」列表（gRPC ShareList -> Web 最近私信 -> B 站互关好友 -> 常访问关注兜底） */
  static async fetchWhisperShareContacts(limit: number = 12): Promise<WhisperSessionItem[]> {
    if (!BiliHttp.hasLoginCookie()) {
      return [];
    }
    const maxItems: number = Math.max(1, Math.floor(Number.isFinite(limit) ? limit : 12));
    const myMid: number = await BiliAuthApi.resolveLoggedInMid();
    const grpcTask: Promise<ImShareSessionRaw[]> = BiliMessageApi.fetchImGrpcShareList(maxItems).catch((): ImShareSessionRaw[] => []);
    const webTask: Promise<WhisperSessionsResult> = BiliMessageApi.fetchWhisperSessionsResult().catch((): WhisperSessionsResult => {
      return { ok: false, items: [] };
    });
    const grpcItems: ImShareSessionRaw[] = await grpcTask;
    const webRes: WhisperSessionsResult = await webTask;
    let merged: WhisperSessionItem[] = mergeWhisperShareContacts(grpcItems, webRes.items, myMid, maxItems);
    if (merged.length >= maxItems) {
      return merged;
    }
    const mutualFriends: ImShareRelationCandidate[] = await BiliMessageApi.fetchMutualFriendsForShare(
      myMid,
      Math.min(50, Math.max(20, maxItems))
    ).catch((): ImShareRelationCandidate[] => []);
    merged = mergeWhisperShareContacts(grpcItems, webRes.items, myMid, maxItems, mutualFriends);
    if (merged.length > 0) {
      return merged;
    }
    const followings: ImShareRelationCandidate[] = await BiliMessageApi.fetchFollowingsFallbackForShare(
      myMid,
      Math.min(30, Math.max(12, maxItems))
    ).catch((): ImShareRelationCandidate[] => []);
    return mergeWhisperShareContacts(grpcItems, webRes.items, myMid, maxItems, mutualFriends, followings);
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
    let forcedBeforeAttempt: boolean = false;
    if (accessKey === '') {
      // 用户主动发起私信发送/转发时，不得被 Story/推荐页遗留的 90s 后台冷却静默拦死，强制现换一次 App 凭据
      forcedBeforeAttempt = true;
      accessKey = await BiliAuthApi.ensureAppAccessKey(true);
    }
    if (accessKey === '') {
      DiagLog.record('MSG', 'im_grpc_send no_ak type=' + String(msgType));
      hilog.warn(0x0000, IM_LOG_TAG, 'im_grpc_send no_ak type=%{public}d', msgType);
      return {
        ok: false,
        code: -101,
        message: '当前登录未含 App 私信凭据，请通过「App 授权扫码」登录后重试',
        msgKey: '',
        via: 'grpc_no_ak'
      };
    }

    const attemptOnce = async (token: string): Promise<ImGrpcSendEvalResult> => {
      const reqBytes: Uint8Array | null = encodeImSendMsgReq({
        senderUid: myMid,
        receiverId: receiverId,
        receiverType: receiverType,
        msgType: msgType,
        content: content,
        timestampSec: Math.floor(Date.now() / 1000),
        devId: generateImDevId(),
        newFaceVersion: IM_NEW_FACE_VERSION
      });
      if (reqBytes === null) {
        return {
          ok: false,
          code: -400,
          grpcStatus: -1,
          bizCode: -400,
          message: '私信消息编码失败',
          msgKey: '',
          eInfos: [],
          via: 'grpc',
          authFailed: false,
          confirmedWithoutTrailer: false
        };
      }
      const res: HttpBytesResult = await BiliMessageApi.postImGrpcRaw(BILI_GRPC_IM_SEND_MSG, reqBytes, token, myMid);
      const decoded: ImGrpcSendEvalResult = evaluateImGrpcSendResponse(res.ok, res.statusCode, res.headers, res.data);
      if (decoded.ok) {
        if (decoded.eInfos.length > 0) {
          BiliEmoteApi.registerFromWhisperEInfos(decoded.eInfos);
        }
        hilog.info(0x0000, IM_LOG_TAG, 'im_grpc_send ok type=%{public}d hasKey=%{public}d noTrailer=%{public}d',
          msgType, decoded.msgKey !== '' ? 1 : 0, decoded.confirmedWithoutTrailer ? 1 : 0);
        return decoded;
      }
      if (decoded.grpcStatus > 0) {
        DiagLog.record('MSG', 'im_grpc_send fail type=' + String(msgType) + ' grpc=' + String(decoded.grpcStatus) +
          ' biz=' + String(decoded.bizCode) + ' msg=' + decoded.message);
        hilog.warn(0x0000, IM_LOG_TAG, 'im_grpc_send reject type=%{public}d grpc=%{public}d biz=%{public}d',
          msgType, decoded.grpcStatus, decoded.bizCode);
        return decoded;
      }
      DiagLog.record('MSG', 'im_grpc_send transport_err type=' + String(msgType) + ' http=' + String(res.statusCode));
      hilog.warn(0x0000, IM_LOG_TAG, 'im_grpc_send transport_err type=%{public}d http=%{public}d', msgType, res.statusCode);
      return decoded;
    };

    let evaluated: ImGrpcSendEvalResult = await attemptOnce(accessKey);
    if (!evaluated.ok && evaluated.authFailed && !forcedBeforeAttempt) {
      BiliAuthApi.invalidateAppAccessKey('im_send_' + String(evaluated.code));
      const refreshed: string = await BiliAuthApi.ensureAppAccessKey(true);
      if (refreshed !== '') {
        accessKey = refreshed;
        evaluated = await attemptOnce(accessKey);
      }
    }
    return {
      ok: evaluated.ok,
      code: evaluated.code,
      message: evaluated.message,
      msgKey: evaluated.msgKey,
      via: evaluated.via
    };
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
      'msg[new_face_version]': String(IM_NEW_FACE_VERSION),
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
      if (dataObj !== null) {
        const eInfos: ImEmotionInfo[] = parseWhisperEInfosJson(dataObj['e_infos']);
        if (eInfos.length > 0) {
          BiliEmoteApi.registerFromWhisperEInfos(eInfos);
        }
      }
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
    sessionType: number = 1,
    seasonId: number = 0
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
      epId: epId,
      seasonId: seasonId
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
    sessionType: number = 1,
    seasonId: number = 0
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
      sessionType,
      seasonId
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
      BiliMessageApi.getVcJsonWithWbiRetry(
        '/session_svr/v1/session_svr/get_sessions',
        {
          'session_type': '4',
          'group_fold': '0',
          'unfollow_fold': '0',
          'size': '100',
          'build': '0',
          'mobi_app': 'web'
        }
      ),
      BiliMessageApi.getVcJsonWithWbiRetry(
        '/session_svr/v1/session_svr/get_sessions',
        {
          'session_type': '2',
          'group_fold': '0',
          'unfollow_fold': '0',
          'sort_rule': '2',
          'size': '50',
          'build': '0',
          'mobi_app': 'web'
        }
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
