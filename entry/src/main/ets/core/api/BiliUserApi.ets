import { DynamicUpdateParseResult } from '../../common/DynamicUnreadPolicy';
import { Format } from '../../common/Format';
import { extractOfficialVerifyFromUserRaw } from '../../common/OfficialVerifyRules';
import {
  DynamicFeedItem,
  DynamicLiveUpItem,
  DynamicUpItem,
  FansMedalItem,
  FavFolderItem,
  FollowGroupItem,
  LiveDanmakuMsg,
  LiveReplyTarget,
  MessageFeedItem,
  MessageFeedPageResult,
  MessageUnreadCounts,
  UploadedDynPic,
  VideoCardItem,
  WhisperMessageItem,
  WhisperSessionItem
} from '../../common/Types';
import { BILI_API_BASE, BILI_LIVE_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import { LiveEmoteApi } from '../live/LiveEmoteApi';
import {
  LiveSendDanmakuOutcome,
  parseLiveHistoryEmotePayload,
  resolveLiveSenderUid
} from '../live/LiveEmoteProtocol';
import { PrefsStore } from '../storage/PrefsStore';
import { asNum, asObj, asStr } from './BiliApiJson';
import {
  BiliDynamicApi,
  buildDynamicThumbTarget,
  DynamicFeedPage,
  DynamicPortalResult,
  DynamicReserveClickResult,
  DynamicThumbResult,
  DynamicThumbTarget,
  DynamicUpListMoreResult,
  RepostVideoResult
} from './BiliDynamicApi';
import {
  BangumiFollowPageResult,
  BiliFavoriteApi,
  CollectedFolderItem,
  CollectedFoldersPageResult,
  FavFolderActionResult,
  FavFolderPageResult,
  FavFoldersResult,
  FavSeasonDetailPageResult,
  HistoryPageResult,
  HistorySearchPageResult,
  WatchLaterPageResult
} from './BiliFavoriteApi';
import { BiliVideoActionApi, SeasonSubscribeResult } from './BiliVideoActionApi';
import {
  BiliMessageApi,
  MessageFeedFetchResult,
  MessageUnreadBreakdown,
  UnreadWhisperTarget,
  WhisperMessagesFetchResult,
  WhisperSendResult,
  WhisperSessionsResult
} from './BiliMessageApi';
import {
  AccountBlacklistActionResult,
  AccountBlacklistPageResult,
  AccountBlacklistUserItem,
  BiliUpSpaceApi,
  OwnerCardStats,
  RelationActionResult,
  RelationsPageResult,
  UpArticlesPage,
  UpCollectionsPage,
  UpCollectionVideosPage,
  UpSpaceInfo,
  UpVideosCursorDirection,
  UpVideosCursorPage,
  UpVideosPage,
  UserRelationStatusResult
} from './BiliUpSpaceApi';

export { DynamicUpdateParseResult } from '../../common/DynamicUnreadPolicy';
export {
  BiliDynamicApi,
  DynamicFeedPage,
  DynamicPortalResult,
  DynamicReserveClickResult,
  DynamicThumbResult,
  DynamicThumbTarget,
  DynamicUpListMoreResult,
  RepostVideoResult
} from './BiliDynamicApi';
export {
  BangumiFollowPageResult,
  BiliFavoriteApi,
  CollectedFolderItem,
  CollectedFoldersPageResult,
  FavFolderActionResult,
  FavFolderPageResult,
  FavFoldersResult,
  FavSeasonDetailPageResult,
  HistoryPageResult,
  HistorySearchPageResult,
  WatchLaterPageResult
} from './BiliFavoriteApi';
export { SeasonSubscribeResult } from './BiliVideoActionApi';
export { LiveSendDanmakuOutcome } from '../live/LiveEmoteProtocol';
export {
  BiliMessageApi,
  MessageFeedFetchResult,
  MessageUnreadBreakdown,
  UnreadWhisperTarget,
  WhisperMessagesFetchResult,
  WhisperSendResult,
  WhisperSessionsResult
} from './BiliMessageApi';
export {
  AccountBlacklistActionResult,
  AccountBlacklistPageResult,
  AccountBlacklistUserItem,
  BiliUpSpaceApi,
  OwnerCardStats,
  RelationActionResult,
  RelationsPageResult,
  UpArticleItem,
  UpArticlesPage,
  UpCollectionItem,
  UpCollectionsPage,
  UpCollectionVideosPage,
  UpSpaceInfo,
  UpVideosCursorDirection,
  UpVideosCursorPage,
  UpVideosPage,
  UserRelationStatusResult
} from './BiliUpSpaceApi';

export interface LiveRoomBrief {
  roomId: number;
  title: string;
  cover: string;
  ownerName: string;
  ownerMid: number;
  ownerFace: string;
  ownerOfficialVerify?: number;
  areaName: string;
  areaId?: number;
  parentAreaId?: number;
  liveStatus: number;
  shortId?: number;
  online?: number;
}

export interface LiveRoomsStatusBatchResult {
  byRoomId: Map<number, LiveRoomBrief>;
  byUid: Map<number, LiveRoomBrief>;
}

export class BiliUserApi {
  /** 上报进入直播间以写入 B 站云端直播观看历史（无痕模式下自动跳过） */
  static async reportLiveRoomEntry(roomId: number): Promise<boolean> {
    if (roomId <= 0 || PrefsStore.settings().incognitoMode || !BiliHttp.hasLoginCookie()) {
      return false;
    }
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_LIVE_BASE + '/room/v1/Room/room_entry_action',
      {
        'room_id': String(roomId),
        'platform': 'pc',
        'csrf': csrf,
        'csrf_token': csrf
      },
      { 'referer': 'https://live.bilibili.com/' + String(roomId) }
    );
    return res.ok;
  }

  /** 拉取直播间基础信息（标题、封面、主播、分区与开播状态），用于直播间主播入口与本地历史补全 */
  static async fetchLiveRoomBrief(roomId: number): Promise<LiveRoomBrief | null> {
    if (roomId <= 0) {
      return null;
    }
    await BiliHttp.ensureBuvid();
    const liveHeaders: Record<string, string> = {
      'referer': 'https://live.bilibili.com/' + String(roomId),
      'origin': 'https://live.bilibili.com'
    };
    let res: HttpJsonResult = await BiliHttp.getJson(
      BILI_LIVE_BASE + '/xlive/web-room/v1/index/getInfoByRoom',
      { 'room_id': String(roomId) },
      liveHeaders
    );
    if ((!res.ok || res.raw === null) && BiliHttp.hasLoginCookie()) {
      res = await BiliHttp.getJson(
        BILI_LIVE_BASE + '/xlive/web-room/v1/index/getInfoByRoom',
        { 'room_id': String(roomId) },
        {
          'referer': 'https://live.bilibili.com/' + String(roomId),
          'origin': 'https://live.bilibili.com',
          '__guest__': '1'
        }
      );
    }
    if (!res.ok || res.raw === null) {
      return null;
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null) {
      return null;
    }
    const roomInfo: Record<string, Object> | null = asObj(data['room_info']);
    const anchorInfo: Record<string, Object> | null = asObj(data['anchor_info']);
    const baseInfo: Record<string, Object> | null = anchorInfo !== null ? asObj(anchorInfo['base_info']) : null;
    if (roomInfo === null) {
      return null;
    }
    const realId: number = asNum(roomInfo['room_id'], roomId);
    const rawCover: string = asStr(roomInfo['cover']) !== ''
      ? asStr(roomInfo['cover'])
      : asStr(roomInfo['keyframe']);
    const anchorOfficialVerify: number = extractOfficialVerifyFromUserRaw(baseInfo).type;
    const areaId: number = Math.floor(asNum(roomInfo['area_id'], 0));
    const parentAreaId: number = Math.floor(asNum(roomInfo['parent_area_id'], 0));
    return {
      roomId: realId > 0 ? realId : roomId,
      title: asStr(roomInfo['title']),
      cover: Format.imgUrl(rawCover, 480),
      ownerName: baseInfo !== null ? asStr(baseInfo['uname']) : '',
      ownerMid: asNum(roomInfo['uid']),
      ownerFace: baseInfo !== null ? Format.imgUrl(asStr(baseInfo['face']), 100) : '',
      ownerOfficialVerify: anchorOfficialVerify >= 0 ? anchorOfficialVerify : undefined,
      areaName: asStr(roomInfo['area_name']) !== '' ? asStr(roomInfo['area_name']) : asStr(roomInfo['parent_area_name']),
      areaId: areaId > 0 ? areaId : undefined,
      parentAreaId: parentAreaId > 0 ? parentAreaId : undefined,
      liveStatus: asNum(roomInfo['live_status'], 0)
    };
  }

  /**
   * 批量拉取多个直播间的实时开播状态与基础信息（支持短号/长号与 UID 兜底，游客态与登录态均可调用）：
   * - 主通道：`/xlive/web-room/v1/index/getRoomBaseInfo`（一次最多 30 个房间号，直接返回真实 `live_status`、标题、封面、在线人气）；
   * - 兜底通道：对仍未命中的主播 UID 调用 `/room/v1/Room/get_status_info_by_uids` 补全状态。
   */
  static async fetchLiveRoomsStatusBatch(
    roomIds: number[],
    uids: number[] = []
  ): Promise<LiveRoomsStatusBatchResult> {
    const byRoomId: Map<number, LiveRoomBrief> = new Map<number, LiveRoomBrief>();
    const byUid: Map<number, LiveRoomBrief> = new Map<number, LiveRoomBrief>();

    const uniqRooms: number[] = [];
    const seenRooms: Set<number> = new Set<number>();
    for (let i = 0; i < roomIds.length; i++) {
      const rid: number = Math.floor(roomIds[i]);
      if (rid > 0 && !seenRooms.has(rid)) {
        seenRooms.add(rid);
        uniqRooms.push(rid);
      }
    }

    const roomChunkSize: number = 30;
    for (let offset = 0; offset < uniqRooms.length; offset += roomChunkSize) {
      const qsParts: string[] = ['req_biz=web_room_componet'];
      const end: number = Math.min(uniqRooms.length, offset + roomChunkSize);
      for (let j = offset; j < end; j++) {
        qsParts.push('room_ids=' + String(uniqRooms[j]));
      }
      try {
        const res: HttpJsonResult = await BiliHttp.getJson(
          BILI_LIVE_BASE + '/xlive/web-room/v1/index/getRoomBaseInfo?' + qsParts.join('&'),
          undefined,
          { 'referer': 'https://live.bilibili.com/' }
        );
        if (!res.ok || res.raw === null) {
          continue;
        }
        const data: Record<string, Object> | null = asObj(res.raw['data']);
        const roomMap: Record<string, Object> | null = data !== null ? asObj(data['by_room_ids']) : null;
        if (roomMap === null) {
          continue;
        }
        const keys: string[] = Object.keys(roomMap);
        for (let k = 0; k < keys.length; k++) {
          const obj: Record<string, Object> | null = asObj(roomMap[keys[k]]);
          if (obj === null) {
            continue;
          }
          const realId: number = asNum(obj['room_id'], asNum(keys[k], 0));
          const shortId: number = asNum(obj['short_id'], 0);
          const uid: number = asNum(obj['uid'], 0);
          if (realId <= 0 && uid <= 0) {
            continue;
          }
          const rawCover: string = asStr(obj['cover']) !== ''
            ? asStr(obj['cover'])
            : asStr(obj['keyframe']);
          const areaName: string = asStr(obj['area_name']) !== ''
            ? asStr(obj['area_name'])
            : asStr(obj['parent_area_name']);
          const brief: LiveRoomBrief = {
            roomId: realId,
            shortId: shortId > 0 ? shortId : undefined,
            title: Format.stripHtml(asStr(obj['title'])),
            cover: Format.imgUrl(rawCover, 480),
            ownerName: asStr(obj['uname']),
            ownerMid: uid,
            ownerFace: '',
            areaName: areaName,
            liveStatus: asNum(obj['live_status'], 0),
            online: asNum(obj['online'], 0)
          };
          if (realId > 0) {
            byRoomId.set(realId, brief);
          }
          if (shortId > 0) {
            byRoomId.set(shortId, brief);
          }
          if (uid > 0) {
            byUid.set(uid, brief);
          }
        }
      } catch (_e) {
      }
    }

    const missingUids: number[] = [];
    const seenUids: Set<number> = new Set<number>();
    for (let i = 0; i < uids.length; i++) {
      const uid: number = Math.floor(uids[i]);
      if (uid > 0 && !seenUids.has(uid) && !byUid.has(uid)) {
        seenUids.add(uid);
        missingUids.push(uid);
      }
    }

    const uidChunkSize: number = 40;
    for (let offset = 0; offset < missingUids.length; offset += uidChunkSize) {
      const qsParts: string[] = [];
      const end: number = Math.min(missingUids.length, offset + uidChunkSize);
      for (let j = offset; j < end; j++) {
        qsParts.push('uids[]=' + String(missingUids[j]));
      }
      try {
        const res: HttpJsonResult = await BiliHttp.getJson(
          BILI_LIVE_BASE + '/room/v1/Room/get_status_info_by_uids?' + qsParts.join('&'),
          undefined,
          { 'referer': 'https://live.bilibili.com/' }
        );
        if (!res.ok || res.raw === null) {
          continue;
        }
        const statusMap: Record<string, Object> | null = asObj(res.raw['data']);
        if (statusMap === null) {
          continue;
        }
        const keys: string[] = Object.keys(statusMap);
        for (let k = 0; k < keys.length; k++) {
          const obj: Record<string, Object> | null = asObj(statusMap[keys[k]]);
          if (obj === null) {
            continue;
          }
          const uid: number = asNum(obj['uid'], asNum(keys[k], 0));
          const realId: number = asNum(obj['room_id'], 0);
          const shortId: number = asNum(obj['short_id'], 0);
          if (uid <= 0 && realId <= 0) {
            continue;
          }
          const rawCover: string = asStr(obj['cover_from_user'] ?? obj['keyframe'] ?? obj['face']);
          const areaName: string = asStr(obj['area_v2_name'] ?? obj['area_name']);
          const brief: LiveRoomBrief = {
            roomId: realId,
            shortId: shortId > 0 ? shortId : undefined,
            title: Format.stripHtml(asStr(obj['title'])),
            cover: Format.imgUrl(rawCover, 480),
            ownerName: asStr(obj['uname']),
            ownerMid: uid,
            ownerFace: Format.imgUrl(asStr(obj['face']), 100),
            areaName: areaName,
            liveStatus: asNum(obj['live_status'], 0),
            online: asNum(obj['online'], 0)
          };
          if (uid > 0) {
            byUid.set(uid, brief);
          }
          if (realId > 0) {
            byRoomId.set(realId, brief);
          }
          if (shortId > 0) {
            byRoomId.set(shortId, brief);
          }
        }
      } catch (_e) {
      }
    }

    return {
      byRoomId: byRoomId,
      byUid: byUid
    };
  }

  /** 拉取今日投币已获经验值（0 - 50，对齐 PiliNara 每日经验展示） */
  static async fetchTodayCoinExp(): Promise<number> {
    if (!BiliHttp.hasLoginCookie()) {
      return 0;
    }
    const res: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/x/web-interface/coin/today/exp', {});
    if (!res.ok || res.raw === null) {
      return 0;
    }
    const d: Object | undefined = res.raw['data'];
    if (typeof d === 'number' && Number.isFinite(d)) {
      return Math.max(0, Math.min(50, Math.floor(d)));
    }
    return 0;
  }

  // ===================== Milestone 3: 直播弹幕 / 粉丝牌 =====================

  /** 发送直播间实时弹幕（兼容布尔返回值，内部委托 LiveEmoteApi 统一协议） */
  static async sendLiveDanmaku(
    roomId: number,
    msg: string,
    color: number = 16777215,
    mode: number = 1,
    dmType: number = 0,
    emoticonOptions?: string,
    reply?: LiveReplyTarget | null
  ): Promise<boolean> {
    const out: LiveSendDanmakuOutcome = await LiveEmoteApi.sendLiveDanmakuDetailed(
      roomId,
      msg,
      color,
      mode,
      dmType,
      emoticonOptions,
      reply
    );
    return out.ok;
  }

  /** 发送直播间实时弹幕或贴纸表情，返回完整结果与服务端拒发提示 */
  static async sendLiveDanmakuDetailed(
    roomId: number,
    msg: string,
    color: number = 16777215,
    mode: number = 1,
    dmType: number = 0,
    emoticonOptions?: string,
    reply?: LiveReplyTarget | null
  ): Promise<LiveSendDanmakuOutcome> {
    return await LiveEmoteApi.sendLiveDanmakuDetailed(roomId, msg, color, mode, dmType, emoticonOptions, reply);
  }

  /** 拉取直播间近期历史弹幕（进房即刻填充聊天流，完整解析贴纸 emoticon 与行内 emots 表情） */
  static async fetchLiveHistoryDanmaku(roomId: number): Promise<LiveDanmakuMsg[]> {
    if (roomId <= 0) {
      return [];
    }
    try {
      const res: HttpJsonResult = await BiliHttp.getJson(
        BILI_LIVE_BASE + '/xlive/web-room/v1/dM/gethistory',
        { 'roomid': String(roomId) },
        { 'referer': 'https://live.bilibili.com/' + String(roomId) }
      );
      if (!res.ok || res.raw === null) {
        return [];
      }
      const data: Record<string, Object> | null = asObj(res.raw['data']);
      if (data === null) {
        return [];
      }
      const roomArr = data['room'];
      if (!Array.isArray(roomArr)) {
        return [];
      }
      const out: LiveDanmakuMsg[] = [];
      for (let i = 0; i < roomArr.length; i++) {
        const it: Record<string, Object> | null = asObj(roomArr[i] as Object);
        if (it === null) {
          continue;
        }
        const emoteParsed = parseLiveHistoryEmotePayload(it);
        const text: string = asStr(it['text']).trim();
        if (text === '' && emoteParsed.sticker === undefined) {
          continue;
        }
        const userObj: Record<string, Object> | null = asObj(it['user']);
        const userBase: Record<string, Object> | null = userObj !== null ? asObj(userObj['base']) : null;
        const rawNick: string = asStr(it['nickname']).trim();
        const baseNick: string = userBase !== null ? asStr(userBase['name']).trim() : '';
        const uname: string = rawNick !== '' ? rawNick : (baseNick !== '' ? baseNick : '观众');
        const uid: number = resolveLiveSenderUid(
          asNum(it['uid'], 0),
          userObj !== null ? asNum(userObj['uid'], 0) : 0
        );
        const rawFace: string = userBase !== null ? asStr(userBase['face']).trim() : asStr(it['face']).trim();
        const faceUrl: string = rawFace !== '' ? Format.imgUrl(rawFace, 100) : '';
        let medalLevel: number = 0;
        let medalName: string = '';
        const medalRaw = it['medal'];
        if (Array.isArray(medalRaw) && (medalRaw as Object[]).length >= 2) {
          const mArr: Object[] = medalRaw as Object[];
          medalLevel = asNum(mArr[0]);
          medalName = asStr(mArr[1]);
        } else if (userObj !== null) {
          const userMedal: Record<string, Object> | null = asObj(userObj['medal']);
          if (userMedal !== null) {
            medalLevel = asNum(userMedal['level'], 0);
            medalName = asStr(userMedal['name']).trim();
          }
        }
        const msgId: string = emoteParsed.idStr !== ''
          ? ('lhist_' + emoteParsed.idStr)
          : ('lhist_' + roomId + '_' + i + '_' + uid);
        out.push({
          id: msgId,
          uname: uname,
          uid: uid,
          face: faceUrl !== '' ? faceUrl : undefined,
          content: text !== '' ? text : (emoteParsed.sticker !== undefined ? emoteParsed.sticker.emoji : ''),
          colorHex: '#FFFFFF',
          medalName: medalName,
          medalLevel: medalLevel,
          timeSec: Math.floor(Date.now() / 1000),
          mode: 1,
          fontSize: 25,
          dmType: emoteParsed.dmType,
          sticker: emoteParsed.sticker,
          inlineEmotes: emoteParsed.inlineEmotes,
          dmid: emoteParsed.idStr !== '' ? emoteParsed.idStr : undefined,
          replyMid: emoteParsed.replyMid > 0 ? emoteParsed.replyMid : undefined,
          replyUname: emoteParsed.replyUname !== '' ? emoteParsed.replyUname : undefined,
          replyUnameColor: emoteParsed.replyUnameColor !== '' ? emoteParsed.replyUnameColor : undefined,
          showReply: emoteParsed.showReply ? true : undefined
        });
      }
      return out;
    } catch (_e) {
      return [];
    }
  }

  /** 拉取我的直播粉丝牌列表 */
  static async fetchMyFansMedals(): Promise<FansMedalItem[]> {
    if (!BiliHttp.hasLoginCookie()) {
      return [];
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_LIVE_BASE + '/xlive/app-ucenter/v1/fansMedal/panel',
      { 'page': '1', 'page_size': '50' }
    );
    if (!res.ok || res.raw === null) {
      return [];
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null) {
      return [];
    }
    const out: FansMedalItem[] = [];
    const lists: Array<Object | undefined> = [data['special_list'], data['list']];
    for (let li = 0; li < lists.length; li++) {
      const arr = lists[li];
      if (!Array.isArray(arr)) {
        continue;
      }
      for (let i = 0; i < arr.length; i++) {
        const o: Record<string, Object> | null = asObj(arr[i] as Object);
        if (o === null) {
          continue;
        }
        const m: Record<string, Object> | null = asObj(o['medal']);
        const anchor: Record<string, Object> | null = asObj(o['anchor_info']);
        if (m === null) {
          continue;
        }
        const decColor: number = asNum(m['medal_color_start'], 6126495);
        const hex: string = '#' + ('000000' + decColor.toString(16)).slice(-6).toUpperCase();
        out.push({
          medalId: asNum(m['medal_id']),
          medalName: asStr(m['medal_name']),
          level: asNum(m['level']),
          targetName: anchor !== null ? asStr(anchor['nick_name']) : '',
          targetUid: asNum(m['target_id']),
          isWearing: asNum(m['wearing_status']) === 1,
          colorHex: hex
        });
      }
    }
    return out;
  }

  /** 佩戴 / 卸下直播间粉丝勋章 */
  static async wearFansMedal(medalId: number): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return false;
    }
    const path: string = medalId > 0
      ? '/xlive/web-room/v1/fansMedal/wear'
      : '/xlive/web-room/v1/fansMedal/take_off';
    const form: Record<string, string> = medalId > 0
      ? { 'medal_id': String(medalId), 'csrf': csrf, 'csrf_token': csrf }
      : { 'csrf': csrf, 'csrf_token': csrf };
    const res: HttpJsonResult = await BiliHttp.postFormJson(BILI_LIVE_BASE + path, form);
    return res.ok;
  }

  // ===================== Domain Delegates: Dynamic =====================

  static async fetchDynamicPortal(): Promise<DynamicPortalResult> {
    return await BiliDynamicApi.fetchDynamicPortal();
  }

  static async fetchDynamicUpdateCount(savedBaseline: string): Promise<DynamicUpdateParseResult> {
    return await BiliDynamicApi.fetchDynamicUpdateCount(savedBaseline);
  }

  static async fetchDynamicUpListMore(
    offset: string,
    liveUps: DynamicLiveUpItem[]
  ): Promise<DynamicUpListMoreResult> {
    return await BiliDynamicApi.fetchDynamicUpListMore(offset, liveUps);
  }

  static async fetchDynamicUpList(): Promise<DynamicUpItem[]> {
    return await BiliDynamicApi.fetchDynamicUpList();
  }

  static async fetchDynamicFeed(
    hostMid: number = 0,
    type: string = 'all',
    offset: string = '',
    pageNum: number = 1,
    fallbackAuthorName: string = '',
    fallbackAuthorFace: string = ''
  ): Promise<DynamicFeedPage> {
    return await BiliDynamicApi.fetchDynamicFeed(hostMid, type, offset, pageNum, fallbackAuthorName, fallbackAuthorFace);
  }

  static async fetchUpDynamics(
    hostMid: number,
    offset: string = '',
    fallbackAuthorName: string = '',
    fallbackAuthorFace: string = ''
  ): Promise<DynamicFeedPage> {
    return await BiliDynamicApi.fetchUpDynamics(hostMid, offset, fallbackAuthorName, fallbackAuthorFace);
  }

  static async fetchDynamicDetail(dynId: string): Promise<DynamicFeedItem | null> {
    return await BiliDynamicApi.fetchDynamicDetail(dynId);
  }

  static async thumbDynamicDetailed(item: DynamicFeedItem, like: boolean): Promise<DynamicThumbResult> {
    return await BiliDynamicApi.thumbDynamicDetailed(buildDynamicThumbTarget(item), like);
  }

  static async thumbDynamic(dynId: string, like: boolean): Promise<boolean> {
    return await BiliDynamicApi.thumbDynamic(dynId, like);
  }

  static async clickDynamicReserve(
    reserveId: number,
    curBtnStatus: number,
    dynamicIdStr: string,
    reserveTotal: number
  ): Promise<DynamicReserveClickResult> {
    return await BiliDynamicApi.clickDynamicReserve(reserveId, curBtnStatus, dynamicIdStr, reserveTotal);
  }

  static async createTextDynamic(text: string): Promise<boolean> {
    return await BiliDynamicApi.createTextDynamic(text);
  }

  static async repostDynamic(origDynId: string, text: string): Promise<boolean> {
    return await BiliDynamicApi.repostDynamic(origDynId, text);
  }

  static async repostVideoToDynamic(rid: number, dynType: number, text: string): Promise<RepostVideoResult> {
    return await BiliDynamicApi.repostVideoToDynamic(rid, dynType, text);
  }

  static async deleteDynamic(dynId: string): Promise<boolean> {
    return await BiliDynamicApi.deleteDynamic(dynId);
  }

  static async uploadDynamicImage(fileUri: string): Promise<UploadedDynPic | null> {
    return await BiliDynamicApi.uploadDynamicImage(fileUri);
  }

  static async createRichDynamic(text: string, pics: UploadedDynPic[]): Promise<boolean> {
    return await BiliDynamicApi.createRichDynamic(text, pics);
  }

  // ===================== Domain Delegates: History, WatchLater & Favorites =====================

  static async fetchHistory(
    max: number = 0,
    viewAt: number = 0,
    ps: number = 30,
    historyType: string = 'all',
    business: string = ''
  ): Promise<HistoryPageResult> {
    return await BiliFavoriteApi.fetchHistory(max, viewAt, ps, historyType, business);
  }

  static async searchHistory(
    keyword: string,
    page: number = 1,
    business: string = 'all'
  ): Promise<HistorySearchPageResult> {
    return await BiliFavoriteApi.searchHistory(keyword, page, business);
  }

  static async fetchWatchLaterWithCount(page: number = 1, ps: number = 24): Promise<WatchLaterPageResult> {
    return await BiliFavoriteApi.fetchWatchLaterWithCount(page, ps);
  }

  static async ensureWatchLaterSynced(force: boolean = false): Promise<boolean> {
    return await BiliFavoriteApi.ensureWatchLaterSynced(force);
  }

  static async fetchWatchLater(page: number = 1, ps: number = 24): Promise<VideoCardItem[]> {
    return await BiliFavoriteApi.fetchWatchLater(page, ps);
  }

  static async removeWatchLater(aid: number): Promise<boolean> {
    return await BiliFavoriteApi.removeWatchLater(aid);
  }

  static async fetchFavFoldersDetailed(mid: number, rid: number = 0): Promise<FavFoldersResult> {
    return await BiliFavoriteApi.fetchFavFoldersDetailed(mid, rid);
  }

  static async fetchFavFolders(mid: number, rid: number = 0): Promise<FavFolderItem[]> {
    return await BiliFavoriteApi.fetchFavFolders(mid, rid);
  }

  static async fillFavFolderCovers(
    folders: FavFolderItem[],
    maxCount: number = 0,
    midHint: number = 0
  ): Promise<FavFolderItem[]> {
    return await BiliFavoriteApi.fillFavFolderCovers(folders, maxCount, midHint);
  }

  static async fetchFavFoldersWithFirstCovers(mid: number, rid: number = 0): Promise<FavFolderItem[]> {
    return await BiliFavoriteApi.fetchFavFoldersWithFirstCovers(mid, rid);
  }

  static async fetchFavFolderVideosPage(
    mediaId: number,
    page: number = 1,
    keyword: string = '',
    order: string = 'mtime',
    ps: number = 40
  ): Promise<FavFolderPageResult> {
    return await BiliFavoriteApi.fetchFavFolderVideosPage(mediaId, page, keyword, order, ps);
  }

  static async fetchFavFolderVideos(
    mediaId: number,
    page: number = 1,
    keyword: string = '',
    order: string = 'mtime'
  ): Promise<VideoCardItem[]> {
    return await BiliFavoriteApi.fetchFavFolderVideos(mediaId, page, keyword, order);
  }

  static async fetchBangumiFollowsPage(
    mid: number,
    type: number = 1,
    page: number = 1,
    pageSize: number = 30
  ): Promise<BangumiFollowPageResult> {
    return await BiliFavoriteApi.fetchBangumiFollowsPage(mid, type, page, pageSize);
  }

  static async fetchBangumiFollows(mid: number, type: number = 1, page: number = 1): Promise<VideoCardItem[]> {
    return await BiliFavoriteApi.fetchBangumiFollows(mid, type, page);
  }

  static async deleteHistoryItem(oid: number, business: string = 'archive'): Promise<boolean> {
    return await BiliFavoriteApi.deleteHistoryItem(oid, business);
  }

  static async clearHistory(): Promise<boolean> {
    return await BiliFavoriteApi.clearHistory();
  }

  static async createFavFolder(title: string, intro: string = '', isPrivate: boolean = false): Promise<boolean> {
    return await BiliFavoriteApi.createFavFolder(title, intro, isPrivate);
  }

  static async deleteFavFolderDetailed(mediaId: number): Promise<FavFolderActionResult> {
    return await BiliFavoriteApi.deleteFavFolderDetailed(mediaId);
  }

  static async deleteFavFolder(mediaId: number): Promise<boolean> {
    return await BiliFavoriteApi.deleteFavFolder(mediaId);
  }

  static async removeFavResource(mediaId: number, aid: number): Promise<boolean> {
    return await BiliFavoriteApi.removeFavResource(mediaId, aid);
  }

  static async editFavFolder(mediaId: number, title: string, intro: string, isPrivate: boolean): Promise<boolean> {
    return await BiliFavoriteApi.editFavFolder(mediaId, title, intro, isPrivate);
  }

  static async batchDeleteFavResources(mediaId: number, aids: number[]): Promise<boolean> {
    return await BiliFavoriteApi.batchDeleteFavResources(mediaId, aids);
  }

  static async batchMoveFavResources(
    srcMediaId: number,
    tarMediaId: number,
    aids: number[],
    copyOnly: boolean = false
  ): Promise<boolean> {
    return await BiliFavoriteApi.batchMoveFavResources(srcMediaId, tarMediaId, aids, copyOnly);
  }

  static async fetchCollectedFoldersPage(
    mid: number,
    page: number = 1,
    pageSize: number = 20
  ): Promise<CollectedFoldersPageResult> {
    return await BiliFavoriteApi.fetchCollectedFoldersPage(mid, page, pageSize);
  }

  static async checkSeasonSubscribedInCollectedList(
    mid: number,
    seasonId: number,
    maxPages: number = 5
  ): Promise<boolean | null> {
    return await BiliFavoriteApi.checkSeasonSubscribedInCollectedList(mid, seasonId, maxPages);
  }

  static async unfavCollectedFolder(mediaId: number): Promise<boolean> {
    return await BiliFavoriteApi.unfavCollectedFolder(mediaId);
  }

  static async fetchFavSeasonVideosPage(
    seasonId: number,
    page: number = 1,
    pageSize: number = 20
  ): Promise<FavSeasonDetailPageResult> {
    return await BiliFavoriteApi.fetchFavSeasonVideosPage(seasonId, page, pageSize);
  }

  static async setCollectedFolderSubscribedDetailed(
    mediaId: number,
    subscribe: boolean,
    upMid: number = 0
  ): Promise<SeasonSubscribeResult> {
    return await BiliFavoriteApi.setCollectedFolderSubscribedDetailed(mediaId, subscribe, upMid);
  }

  static async subscribeSeasonDetailed(
    seasonId: number,
    subscribe: boolean,
    bvid: string = '',
    ownerMid: number = 0
  ): Promise<SeasonSubscribeResult> {
    return await BiliVideoActionApi.subscribeSeasonDetailed(seasonId, subscribe, bvid, ownerMid);
  }

  static async subscribeSeason(
    seasonId: number,
    subscribe: boolean,
    bvid: string = '',
    ownerMid: number = 0
  ): Promise<boolean> {
    return await BiliVideoActionApi.subscribeSeason(seasonId, subscribe, bvid, ownerMid);
  }

  // ===================== Domain Delegates: Messages & Whispers =====================

  static unreadClearEpoch(): number {
    return BiliMessageApi.unreadClearEpoch();
  }

  static resetUnreadClearGuards(): void {
    BiliMessageApi.resetUnreadClearGuards();
  }

  static markMessageUnreadKindCleared(kind: string, prevCount: number = 0): void {
    BiliMessageApi.markMessageUnreadKindCleared(kind, prevCount);
  }

  static markWhisperTalkerCleared(talkerId: number, sessionType: number = 1, ackSeqno: string = ''): void {
    BiliMessageApi.markWhisperTalkerCleared(talkerId, sessionType, ackSeqno);
  }

  static markFeedItemDeleted(kind: string, rawId: string): void {
    BiliMessageApi.markFeedItemDeleted(kind, rawId);
  }

  static markWhisperSessionDeleted(talkerId: number, sessionType: number = 1): void {
    BiliMessageApi.markWhisperSessionDeleted(talkerId, sessionType);
  }

  static async fetchMessageUnreadBreakdown(): Promise<MessageUnreadBreakdown> {
    return await BiliMessageApi.fetchMessageUnreadBreakdown();
  }

  static async fetchMessageUnreadCounts(): Promise<MessageUnreadCounts> {
    return await BiliMessageApi.fetchMessageUnreadCounts();
  }

  static async fetchMessageUnreadTotal(): Promise<number> {
    return await BiliMessageApi.fetchMessageUnreadTotal();
  }

  static async fetchMessagesWithStatus(kind: string): Promise<MessageFeedFetchResult> {
    return await BiliMessageApi.fetchMessagesWithStatus(kind);
  }

  static async fetchMessagesWithMeta(kind: string): Promise<MessageFeedPageResult> {
    return await BiliMessageApi.fetchMessagesWithMeta(kind);
  }

  static async fetchMessages(kind: string): Promise<MessageFeedItem[]> {
    return await BiliMessageApi.fetchMessages(kind);
  }

  static async markSystemMessagesRead(): Promise<boolean> {
    return await BiliMessageApi.markSystemMessagesRead();
  }

  static async deleteMessageFeed(kind: string, rawId: string): Promise<boolean> {
    return await BiliMessageApi.deleteMessageFeed(kind, rawId);
  }

  static async fetchWhisperSessionsResult(): Promise<WhisperSessionsResult> {
    return await BiliMessageApi.fetchWhisperSessionsResult();
  }

  static async fetchWhisperSessions(): Promise<WhisperSessionItem[]> {
    return await BiliMessageApi.fetchWhisperSessions();
  }

  static async fetchWhisperShareContacts(limit: number = 12): Promise<WhisperSessionItem[]> {
    return await BiliMessageApi.fetchWhisperShareContacts(limit);
  }

  static async fetchWhisperMessagesWithMeta(talkerId: number, sessionType: number = 1): Promise<WhisperMessagesFetchResult> {
    return await BiliMessageApi.fetchWhisperMessagesWithMeta(talkerId, sessionType);
  }

  static async fetchWhisperMessages(talkerId: number, sessionType: number = 1): Promise<WhisperMessageItem[]> {
    return await BiliMessageApi.fetchWhisperMessages(talkerId, sessionType);
  }

  static async sendWhisperMessageDetailed(
    receiverId: number,
    text: string,
    sessionType: number = 1
  ): Promise<WhisperSendResult> {
    return await BiliMessageApi.sendWhisperMessageDetailed(receiverId, text, sessionType);
  }

  static async sendWhisperMessage(receiverId: number, text: string, sessionType: number = 1): Promise<boolean> {
    return await BiliMessageApi.sendWhisperMessage(receiverId, text, sessionType);
  }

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
    return await BiliMessageApi.sendWhisperVideoCardDetailed(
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
  }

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
    return await BiliMessageApi.sendWhisperVideoCard(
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
  }

  static async recallWhisperMessageDetailed(
    receiverId: number,
    msgKey: string,
    sessionType: number = 1
  ): Promise<WhisperSendResult> {
    return await BiliMessageApi.recallWhisperMessageDetailed(receiverId, msgKey, sessionType);
  }

  static async recallWhisperMessage(receiverId: number, msgKey: string, sessionType: number = 1): Promise<boolean> {
    return await BiliMessageApi.recallWhisperMessage(receiverId, msgKey, sessionType);
  }

  static async removeWhisperSession(talkerId: number, sessionType: number = 1): Promise<boolean> {
    return await BiliMessageApi.removeWhisperSession(talkerId, sessionType);
  }

  static async setWhisperSessionTop(talkerId: number, isTop: boolean, sessionType: number = 1): Promise<boolean> {
    return await BiliMessageApi.setWhisperSessionTop(talkerId, isTop, sessionType);
  }

  static async fetchUnreadWhisperTargets(): Promise<UnreadWhisperTarget[]> {
    return await BiliMessageApi.fetchUnreadWhisperTargets();
  }

  static async ackWhisperSession(talkerId: number, ackSeqno: string = '', sessionType: number = 1): Promise<boolean> {
    return await BiliMessageApi.ackWhisperSession(talkerId, ackSeqno, sessionType);
  }

  // ===================== Domain Delegates: UP Space & Relations =====================

  static async fetchOwnerCardStats(mid: number): Promise<OwnerCardStats | null> {
    return await BiliUpSpaceApi.fetchOwnerCardStats(mid);
  }

  static async syncBatchFollowStates(mids: number[], ignoreGuestRcmdMode: boolean = false): Promise<boolean> {
    return await BiliUpSpaceApi.syncBatchFollowStates(mids, ignoreGuestRcmdMode);
  }

  static async fetchUpSpaceInfo(mid: number, fetchIpLocation: boolean = true): Promise<UpSpaceInfo | null> {
    return await BiliUpSpaceApi.fetchUpSpaceInfo(mid, fetchIpLocation);
  }

  static async fetchUpVideos(
    mid: number,
    page: number = 1,
    order: string = 'pubdate',
    keyword: string = '',
    lastAid: number = 0
  ): Promise<VideoCardItem[]> {
    return await BiliUpSpaceApi.fetchUpVideos(mid, page, order, keyword, lastAid);
  }

  static async fetchUpVideosPage(
    mid: number,
    page: number = 1,
    order: string = 'pubdate',
    keyword: string = '',
    lastAid: number = 0
  ): Promise<UpVideosPage> {
    return await BiliUpSpaceApi.fetchUpVideosPage(mid, page, order, keyword, lastAid);
  }

  static async fetchUpVideosCursorPage(
    mid: number,
    anchorAid: number,
    order: string = 'pubdate',
    direction: UpVideosCursorDirection = 'locate'
  ): Promise<UpVideosCursorPage> {
    return await BiliUpSpaceApi.fetchUpVideosCursorPage(mid, anchorAid, order, direction);
  }

  static async fetchUpArticlesPage(
    mid: number,
    page: number = 1,
    sort: string = 'publish_time',
    opusOffset: string = '',
    fallbackAuthorName: string = '',
    fallbackAuthorFace: string = ''
  ): Promise<UpArticlesPage> {
    return await BiliUpSpaceApi.fetchUpArticlesPage(mid, page, sort, opusOffset, fallbackAuthorName, fallbackAuthorFace);
  }

  static async fetchUpCollectionsPage(
    mid: number,
    page: number = 1,
    pageSize: number = 20
  ): Promise<UpCollectionsPage> {
    return await BiliUpSpaceApi.fetchUpCollectionsPage(mid, page, pageSize);
  }

  static async fetchUpCollectionsSummary(mid: number): Promise<UpCollectionsPage> {
    return await BiliUpSpaceApi.fetchUpCollectionsSummary(mid);
  }

  static async fetchUpCollectionVideosPage(
    mid: number,
    collectionId: number,
    kind: string,
    page: number = 1,
    reverse: boolean = false,
    fallbackOwnerName: string = '',
    fallbackOwnerFace: string = ''
  ): Promise<UpCollectionVideosPage> {
    return await BiliUpSpaceApi.fetchUpCollectionVideosPage(mid, collectionId, kind, page, reverse, fallbackOwnerName, fallbackOwnerFace);
  }

  static async fetchArticleViewRaw(cvId: string): Promise<Record<string, Object> | null> {
    return await BiliUpSpaceApi.fetchArticleViewRaw(cvId);
  }

  static async modifyRelationDetailed(fid: number, act: number, reSrc: number = 11): Promise<RelationActionResult> {
    return await BiliUpSpaceApi.modifyRelationDetailed(fid, act, reSrc);
  }

  static async modifyRelation(fid: number, follow: boolean): Promise<boolean> {
    return await BiliUpSpaceApi.modifyRelation(fid, follow);
  }

  static async removeFollower(fid: number): Promise<RelationActionResult> {
    return await BiliUpSpaceApi.removeFollower(fid);
  }

  static async modifyAccountBlacklist(
    fid: number,
    block: boolean,
    uname: string = '',
    reSrc: number = 11
  ): Promise<AccountBlacklistActionResult> {
    return await BiliUpSpaceApi.modifyAccountBlacklist(fid, block, uname, reSrc);
  }

  static async fetchUserRelationStatus(fid: number): Promise<UserRelationStatusResult> {
    return await BiliUpSpaceApi.fetchUserRelationStatus(fid);
  }

  static async fetchAccountBlacklist(
    page: number = 1,
    pageSize: number = 50
  ): Promise<AccountBlacklistPageResult> {
    return await BiliUpSpaceApi.fetchAccountBlacklist(page, pageSize);
  }

  static async fetchRelations(
    vmid: number,
    mode: string,
    page: number = 1,
    pageSize: number = 30
  ): Promise<RelationsPageResult> {
    return await BiliUpSpaceApi.fetchRelations(vmid, mode, page, pageSize);
  }

  static async searchFollowings(
    vmid: number,
    keyword: string,
    page: number = 1,
    pageSize: number = 30
  ): Promise<RelationsPageResult> {
    return await BiliUpSpaceApi.searchFollowings(vmid, keyword, page, pageSize);
  }

  static async fetchFollowGroups(): Promise<FollowGroupItem[]> {
    return await BiliUpSpaceApi.fetchFollowGroups();
  }

  static async fetchFollowGroupUsers(
    tagId: number,
    page: number = 1,
    pageSize: number = 30
  ): Promise<RelationsPageResult> {
    return await BiliUpSpaceApi.fetchFollowGroupUsers(tagId, page, pageSize);
  }

  static async createFollowGroup(name: string): Promise<boolean> {
    return await BiliUpSpaceApi.createFollowGroup(name);
  }

  static async deleteFollowGroup(tagId: number): Promise<boolean> {
    return await BiliUpSpaceApi.deleteFollowGroup(tagId);
  }

  static async assignFollowGroups(fid: number, tagIds: number[]): Promise<boolean> {
    return await BiliUpSpaceApi.assignFollowGroups(fid, tagIds);
  }
}
