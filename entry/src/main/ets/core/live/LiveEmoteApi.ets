import {
  LiveDanmakuEmote,
  LiveEmoteItem,
  LiveEmotePackage,
  LiveReplyTarget
} from '../../common/Types';
import { BILI_LIVE_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import {
  buildLiveSendDanmakuForm,
  isLiveInlineEmotePkg,
  LiveSendDanmakuOutcome,
  parseGetEmoticonsPayload,
  parseLiveSendResponse
} from './LiveEmoteProtocol';

export interface LiveEmotesFetchResult {
  ok: boolean;
  needLogin: boolean;
  errorMsg: string;
  packages: LiveEmotePackage[];
}

interface RoomEmoteCacheEntry {
  roomId: number;
  authKey: string;
  fetchedAtMs: number;
  packages: LiveEmotePackage[];
  inlineUrls: Record<string, string>;
  stickerByUnique: Map<string, LiveDanmakuEmote>;
}

const ROOM_EMOTE_CACHE_TTL_MS: number = 5 * 60 * 1000;
const MAX_CACHED_ROOMS: number = 6;

/**
 * B 站直播间表情包拉取、房间级缓存与弹幕/贴纸发送引擎：
 * - 调用官方 `/xlive/web-ucenter/v2/emoticon/GetEmoticons?platform=pc&room_id=...` 获取真实直播间可用表情（通用小表情、官方大表情、房间专属、装扮与收藏集表情）；
 * - 按 `roomId + 登录账号` 隔离缓存，并同步索引行内小表情表与贴纸唯一标识表供聊天流/画布渲染兜底；
 * - 统一收口 `/msg/send` 发送逻辑，支持普通/行内表情（dm_type=0）与贴纸/收藏集大表情（dm_type=1 + msg=emoticon_unique），返回可读失败提示。
 */
export class LiveEmoteApi {
  private static cache: Map<number, RoomEmoteCacheEntry> = new Map<number, RoomEmoteCacheEntry>();
  private static inflight: Map<string, Promise<LiveEmotesFetchResult>> = new Map<string, Promise<LiveEmotesFetchResult>>();

  private static currentAuthKey(): string {
    if (!BiliHttp.hasLoginCookie()) {
      return 'guest';
    }
    const mid: number = BiliHttp.cookieMid();
    return mid > 0 ? ('u_' + String(mid)) : 'login';
  }

  private static buildEntry(roomId: number, authKey: string, packages: LiveEmotePackage[]): RoomEmoteCacheEntry {
    const inlineUrls: Record<string, string> = {};
    const stickerByUnique: Map<string, LiveDanmakuEmote> = new Map<string, LiveDanmakuEmote>();
    for (let i = 0; i < packages.length; i++) {
      const pkg: LiveEmotePackage = packages[i];
      for (let j = 0; j < pkg.emoticons.length; j++) {
        const em: LiveEmoteItem = pkg.emoticons[j];
        if (em.url === '') {
          continue;
        }
        if (isLiveInlineEmotePkg(pkg.pkgType)) {
          if (em.emoji !== '') {
            inlineUrls[em.emoji] = em.url;
          }
        }
        if (em.emoticonUnique !== '') {
          stickerByUnique.set(em.emoticonUnique, {
            url: em.url,
            emoticonUnique: em.emoticonUnique,
            emoji: em.emoji,
            width: em.width,
            height: em.height,
            isDynamic: em.isDynamic,
            inPlayerArea: em.inPlayerArea,
            bulgeDisplay: em.bulgeDisplay
          });
        }
      }
    }
    return {
      roomId: roomId,
      authKey: authKey,
      fetchedAtMs: Date.now(),
      packages: packages,
      inlineUrls: inlineUrls,
      stickerByUnique: stickerByUnique
    };
  }

  private static putCache(entry: RoomEmoteCacheEntry): void {
    if (LiveEmoteApi.cache.has(entry.roomId)) {
      LiveEmoteApi.cache.delete(entry.roomId);
    }
    LiveEmoteApi.cache.set(entry.roomId, entry);
    while (LiveEmoteApi.cache.size > MAX_CACHED_ROOMS) {
      const oldestKey: number | undefined = LiveEmoteApi.cache.keys().next().value as number | undefined;
      if (oldestKey === undefined) {
        break;
      }
      LiveEmoteApi.cache.delete(oldestKey);
    }
  }

  static getCachedPackages(roomId: number): LiveEmotePackage[] {
    if (roomId <= 0) {
      return [];
    }
    const authKey: string = LiveEmoteApi.currentAuthKey();
    const hit: RoomEmoteCacheEntry | undefined = LiveEmoteApi.cache.get(roomId);
    if (hit !== undefined && hit.authKey === authKey) {
      return hit.packages;
    }
    return [];
  }

  static getRoomInlineUrls(roomId: number): Record<string, string> | undefined {
    if (roomId <= 0) {
      return undefined;
    }
    const hit: RoomEmoteCacheEntry | undefined = LiveEmoteApi.cache.get(roomId);
    if (hit === undefined) {
      return undefined;
    }
    return Object.keys(hit.inlineUrls).length > 0 ? hit.inlineUrls : undefined;
  }

  static lookupRoomSticker(roomId: number, emoticonUnique: string): LiveDanmakuEmote | undefined {
    if (roomId <= 0 || emoticonUnique === '') {
      return undefined;
    }
    const hit: RoomEmoteCacheEntry | undefined = LiveEmoteApi.cache.get(roomId);
    if (hit === undefined) {
      return undefined;
    }
    return hit.stickerByUnique.get(emoticonUnique);
  }

  static async fetchRoomEmoticons(roomId: number, forceRefresh: boolean = false): Promise<LiveEmotesFetchResult> {
    if (roomId <= 0) {
      return { ok: false, needLogin: false, errorMsg: '直播间信息尚未就绪', packages: [] };
    }
    if (!BiliHttp.hasLoginCookie()) {
      return { ok: false, needLogin: true, errorMsg: '登录后即可使用直播间与收藏集表情', packages: [] };
    }
    const authKey: string = LiveEmoteApi.currentAuthKey();
    const now: number = Date.now();
    if (!forceRefresh) {
      const hit: RoomEmoteCacheEntry | undefined = LiveEmoteApi.cache.get(roomId);
      if (hit !== undefined && hit.authKey === authKey && (now - hit.fetchedAtMs) < ROOM_EMOTE_CACHE_TTL_MS) {
        return { ok: true, needLogin: false, errorMsg: '', packages: hit.packages };
      }
    }
    const taskKey: string = String(roomId) + '_' + authKey;
    if (!forceRefresh) {
      const pending: Promise<LiveEmotesFetchResult> | undefined = LiveEmoteApi.inflight.get(taskKey);
      if (pending !== undefined) {
        return await pending;
      }
    }
    const task: Promise<LiveEmotesFetchResult> = LiveEmoteApi.fetchRoomEmoticonsInternal(roomId, authKey);
    LiveEmoteApi.inflight.set(taskKey, task);
    try {
      return await task;
    } finally {
      if (LiveEmoteApi.inflight.get(taskKey) === task) {
        LiveEmoteApi.inflight.delete(taskKey);
      }
    }
  }

  private static async fetchRoomEmoticonsInternal(roomId: number, authKey: string): Promise<LiveEmotesFetchResult> {
    await BiliHttp.ensureBuvid();
    const headers: Record<string, string> = {
      'referer': 'https://live.bilibili.com/' + String(roomId),
      'origin': 'https://live.bilibili.com'
    };
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_LIVE_BASE + '/xlive/web-ucenter/v2/emoticon/GetEmoticons',
      {
        'platform': 'pc',
        'room_id': String(Math.floor(roomId))
      },
      headers
    );
    if (!res.ok || res.raw === null) {
      const needLogin: boolean = res.code === -101;
      const errMsg: string = needLogin
        ? '登录状态已失效，请重新登录后使用直播表情'
        : (res.message !== '' && res.message !== '0' ? res.message : '直播表情加载失败，请点击重试');
      return { ok: false, needLogin: needLogin, errorMsg: errMsg, packages: [] };
    }
    const packages: LiveEmotePackage[] = parseGetEmoticonsPayload(res.raw);
    if (packages.length === 0) {
      return { ok: true, needLogin: false, errorMsg: '当前直播间暂无可用表情', packages: [] };
    }
    const entry: RoomEmoteCacheEntry = LiveEmoteApi.buildEntry(roomId, authKey, packages);
    LiveEmoteApi.putCache(entry);
    return { ok: true, needLogin: false, errorMsg: '', packages: packages };
  }

  /** 发送直播间弹幕（普通/行内小表情 dmType=0 支持 reply/@，或大表情/房间表情/收藏集表情 dmType=1 + msg=emoticon_unique） */
  static async sendLiveDanmakuDetailed(
    roomId: number,
    msg: string,
    color: number = 16777215,
    mode: number = 1,
    dmType: number = 0,
    emoticonOptions?: string,
    reply?: LiveReplyTarget | null
  ): Promise<LiveSendDanmakuOutcome> {
    const csrf: string = BiliHttp.csrfToken();
    const clean: string = msg.trim();
    if (roomId <= 0) {
      return { ok: false, code: -400, errorMsg: '直播间号无效', idStr: '', dmType: dmType };
    }
    if (csrf === '') {
      return { ok: false, code: -101, errorMsg: '登录后即可发送直播弹幕', idStr: '', dmType: dmType };
    }
    if (clean === '') {
      return { ok: false, code: -400, errorMsg: '弹幕内容不能为空', idStr: '', dmType: dmType };
    }
    await BiliHttp.ensureBuvid();
    const hasReply: boolean = dmType !== 1 && reply !== undefined && reply !== null && reply.mid > 0;
    const formParams: Record<string, string> = buildLiveSendDanmakuForm({
      roomId: roomId,
      msg: clean,
      color: color,
      mode: mode,
      csrf: csrf,
      rndSec: Math.floor(Date.now() / 1000),
      dmType: dmType,
      emoticonOptions: emoticonOptions,
      replyMid: hasReply && reply !== undefined && reply !== null ? reply.mid : 0,
      replyUname: hasReply && reply !== undefined && reply !== null ? reply.uname : '',
      replayDmid: hasReply && reply !== undefined && reply !== null ? reply.dmid : ''
    });
    const headers: Record<string, string> = {
      'referer': 'https://live.bilibili.com/' + String(roomId),
      'origin': 'https://live.bilibili.com'
    };
    let queryParams: Record<string, string> | undefined = undefined;
    try {
      queryParams = await BiliHttp.signWbiParams({ 'web_location': '444.8' });
    } catch (_e) {
      queryParams = { 'web_location': '444.8' };
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_LIVE_BASE + '/msg/send',
      formParams,
      queryParams,
      headers
    );
    return parseLiveSendResponse(res.ok, res.code, res.message, res.raw);
  }
}
