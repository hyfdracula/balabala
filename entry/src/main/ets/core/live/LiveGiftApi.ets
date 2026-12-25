import { DiagLog } from '../../common/DiagLog';
import { BILI_API_BASE, BILI_LIVE_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import { asNum, asObj } from '../api/BiliApiJson';
import {
  buildLiveSendBagV1Form,
  buildLiveSendBagV2Query,
  buildLiveSendPaidV1Form,
  buildLiveSendPaidV2Query,
  LiveBagGiftItem,
  LiveGiftBagSendFormInput,
  LiveGiftCatalog,
  LiveGiftItem,
  LiveGiftSendFormInput,
  LiveGiftSendResult,
  LiveWalletBalance,
  parseGiftConfigDictionary,
  parseLiveBagListPayload,
  parseLiveGiftSendResponse,
  parseLiveWalletPayload,
  parseRoomGiftListPayload
} from './LiveGiftProtocol';

export interface LiveGiftCatalogFetchResult {
  ok: boolean;
  errorMsg: string;
  catalog: LiveGiftCatalog;
}

export interface LiveGiftBagFetchResult {
  ok: boolean;
  needLogin: boolean;
  errorMsg: string;
  items: LiveBagGiftItem[];
}

export interface LiveWalletFetchResult {
  ok: boolean;
  needLogin: boolean;
  errorMsg: string;
  wallet: LiveWalletBalance;
}

interface RoomGiftCacheEntry {
  roomId: number;
  areaKey: string;
  fetchedAtMs: number;
  catalog: LiveGiftCatalog;
}

const ROOM_GIFT_CACHE_TTL_MS: number = 5 * 60 * 1000;
const GLOBAL_GIFT_DICT_TTL_MS: number = 30 * 60 * 1000;
const MAX_CACHED_ROOMS: number = 6;

/**
 * B 站直播间礼物目录、全局图标字典、个人背包、钱包余额与投喂发送引擎：
 * - 房间礼物列表走 `/xlive/web-room/v1/giftPanel/roomGiftList`，按 `roomId` LRU 缓存 5 分钟；
 * - 背包走 WBI 签名 `/xlive/web-room/v1/gift/bag_list`，若存在历史/活动礼物图标缺失则懒加载 `/xlive/web-room/v1/giftPanel/giftConfig` 补齐；
 * - 钱包余额优先拉取 `/xlive/web-ucenter/user/get_user_info`（异常时回退 `/xlive/revenue/v1/wallet/myWallet`）；
 * - 投喂主通道走 2026 线网实测 WBI 签名 `/xlive/revenue/v2/gift/sendBagMultiUser` 与 `sendGoldMultiUser`（银瓜子走 `v1/gift/sendSilver`），
 *   仅在明确路由/参数拒绝（HTTP 404 或 code -400/-404）时回退 `v1/gift/sendBag` / `sendGold`，超时/风控/余额不足严禁重试防止重复扣费。
 */
export class LiveGiftApi {
  private static catalogCache: Map<number, RoomGiftCacheEntry> = new Map<number, RoomGiftCacheEntry>();
  private static catalogInflight: Map<string, Promise<LiveGiftCatalogFetchResult>> =
    new Map<string, Promise<LiveGiftCatalogFetchResult>>();
  private static globalDict: Map<number, LiveGiftItem> = new Map<number, LiveGiftItem>();
  private static globalDictFetchedAtMs: number = 0;
  private static globalDictInflight: Promise<Map<number, LiveGiftItem>> | null = null;

  private static liveHeaders(roomId: number, guest: boolean = false): Record<string, string> {
    const rid: number = roomId > 0 ? Math.floor(roomId) : 0;
    const hdrs: Record<string, string> = {
      'referer': rid > 0 ? ('https://live.bilibili.com/' + String(rid)) : 'https://live.bilibili.com/',
      'origin': 'https://live.bilibili.com'
    };
    if (guest) {
      hdrs['__guest__'] = '1';
    }
    return hdrs;
  }

  private static emptyCatalog(): LiveGiftCatalog {
    return {
      tabs: [],
      configById: new Map<number, LiveGiftItem>(),
      comboIntervalMs: 3000,
      bagTabDisabled: false
    };
  }

  private static putCatalogCache(entry: RoomGiftCacheEntry): void {
    if (LiveGiftApi.catalogCache.has(entry.roomId)) {
      LiveGiftApi.catalogCache.delete(entry.roomId);
    }
    LiveGiftApi.catalogCache.set(entry.roomId, entry);
    while (LiveGiftApi.catalogCache.size > MAX_CACHED_ROOMS) {
      const oldest: number | undefined = LiveGiftApi.catalogCache.keys().next().value as number | undefined;
      if (oldest === undefined) {
        break;
      }
      LiveGiftApi.catalogCache.delete(oldest);
    }
  }

  static getCachedCatalog(roomId: number): LiveGiftCatalog | null {
    if (roomId <= 0) {
      return null;
    }
    const hit: RoomGiftCacheEntry | undefined = LiveGiftApi.catalogCache.get(Math.floor(roomId));
    return hit !== undefined ? hit.catalog : null;
  }

  /** 拉取直播间礼物面板目录（含热门、粉丝团、航海、专属分类及单品配置） */
  static async fetchRoomGiftCatalog(
    roomId: number,
    areaId: number = 0,
    parentAreaId: number = 0,
    forceRefresh: boolean = false
  ): Promise<LiveGiftCatalogFetchResult> {
    const rid: number = Math.floor(roomId);
    if (rid <= 0) {
      return { ok: false, errorMsg: '直播间尚未就绪', catalog: LiveGiftApi.emptyCatalog() };
    }
    const areaKey: string = String(Math.max(0, Math.floor(parentAreaId))) + '_' + String(Math.max(0, Math.floor(areaId)));
    const now: number = Date.now();
    if (!forceRefresh) {
      const hit: RoomGiftCacheEntry | undefined = LiveGiftApi.catalogCache.get(rid);
      if (hit !== undefined && (now - hit.fetchedAtMs) < ROOM_GIFT_CACHE_TTL_MS &&
        (hit.areaKey === areaKey || areaKey === '0_0')) {
        return { ok: true, errorMsg: '', catalog: hit.catalog };
      }
    }
    const taskKey: string = String(rid) + '_' + areaKey;
    if (!forceRefresh) {
      const pending: Promise<LiveGiftCatalogFetchResult> | undefined = LiveGiftApi.catalogInflight.get(taskKey);
      if (pending !== undefined) {
        return await pending;
      }
    }
    const task: Promise<LiveGiftCatalogFetchResult> = LiveGiftApi.fetchRoomGiftCatalogInternal(rid, areaId, parentAreaId, areaKey);
    LiveGiftApi.catalogInflight.set(taskKey, task);
    try {
      return await task;
    } finally {
      if (LiveGiftApi.catalogInflight.get(taskKey) === task) {
        LiveGiftApi.catalogInflight.delete(taskKey);
      }
    }
  }

  private static async fetchRoomGiftCatalogInternal(
    roomId: number,
    areaId: number,
    parentAreaId: number,
    areaKey: string
  ): Promise<LiveGiftCatalogFetchResult> {
    await BiliHttp.ensureBuvid();
    const params: Record<string, string> = {
      'platform': 'pc',
      'room_id': String(roomId)
    };
    if (areaId > 0) {
      params['area_id'] = String(Math.floor(areaId));
    }
    if (parentAreaId > 0) {
      params['area_parent_id'] = String(Math.floor(parentAreaId));
    }
    let res: HttpJsonResult = await BiliHttp.getJson(
      BILI_LIVE_BASE + '/xlive/web-room/v1/giftPanel/roomGiftList',
      params,
      LiveGiftApi.liveHeaders(roomId, false)
    );
    if ((!res.ok || res.raw === null) && BiliHttp.hasLoginCookie()) {
      res = await BiliHttp.getJson(
        BILI_LIVE_BASE + '/xlive/web-room/v1/giftPanel/roomGiftList',
        params,
        LiveGiftApi.liveHeaders(roomId, true)
      );
    }
    if (!res.ok || res.raw === null) {
      const msg: string = res.message !== '' && res.message !== '0' ? res.message : '礼物列表加载失败，请重试';
      return { ok: false, errorMsg: msg, catalog: LiveGiftApi.emptyCatalog() };
    }
    const catalog: LiveGiftCatalog = parseRoomGiftListPayload(res.raw);
    if (catalog.tabs.length === 0) {
      return { ok: false, errorMsg: '当前直播间暂无可投喂礼物', catalog: catalog };
    }
    LiveGiftApi.putCatalogCache({
      roomId: roomId,
      areaKey: areaKey,
      fetchedAtMs: Date.now(),
      catalog: catalog
    });
    return { ok: true, errorMsg: '', catalog: catalog };
  }

  /** 懒加载全站礼物静态字典（补齐背包中辣条/小心心/活动礼物图标，缓存 30 分钟） */
  static async fetchGlobalGiftDictionary(roomId: number = 0): Promise<Map<number, LiveGiftItem>> {
    const now: number = Date.now();
    if (LiveGiftApi.globalDict.size > 0 && (now - LiveGiftApi.globalDictFetchedAtMs) < GLOBAL_GIFT_DICT_TTL_MS) {
      return LiveGiftApi.globalDict;
    }
    if (LiveGiftApi.globalDictInflight !== null) {
      return await LiveGiftApi.globalDictInflight;
    }
    LiveGiftApi.globalDictInflight = (async (): Promise<Map<number, LiveGiftItem>> => {
      try {
        const params: Record<string, string> = { 'platform': 'pc' };
        if (roomId > 0) {
          params['room_id'] = String(Math.floor(roomId));
        }
        const res: HttpJsonResult = await BiliHttp.getJson(
          BILI_LIVE_BASE + '/xlive/web-room/v1/giftPanel/giftConfig',
          params,
          LiveGiftApi.liveHeaders(roomId, true)
        );
        if (res.ok && res.raw !== null) {
          const parsed: Map<number, LiveGiftItem> = parseGiftConfigDictionary(res.raw);
          if (parsed.size > 0) {
            LiveGiftApi.globalDict = parsed;
            LiveGiftApi.globalDictFetchedAtMs = Date.now();
          }
        }
      } catch (_e) {
      } finally {
        LiveGiftApi.globalDictInflight = null;
      }
      return LiveGiftApi.globalDict;
    })();
    return await LiveGiftApi.globalDictInflight;
  }

  private static mergeGiftDicts(
    roomDict: Map<number, LiveGiftItem> | null,
    globalDict: Map<number, LiveGiftItem>
  ): Map<number, LiveGiftItem> {
    const merged: Map<number, LiveGiftItem> = new Map<number, LiveGiftItem>();
    globalDict.forEach((v: LiveGiftItem, k: number) => {
      merged.set(k, v);
    });
    if (roomDict !== null) {
      roomDict.forEach((v: LiveGiftItem, k: number) => {
        merged.set(k, v);
      });
    }
    return merged;
  }

  /** 拉取当前账号直播间礼物背包（WBI 签名，自动补齐历史礼物图标） */
  static async fetchUserGiftBag(
    roomId: number,
    roomConfigDict: Map<number, LiveGiftItem> | null = null
  ): Promise<LiveGiftBagFetchResult> {
    const rid: number = Math.floor(roomId);
    if (rid <= 0) {
      return { ok: false, needLogin: false, errorMsg: '直播间尚未就绪', items: [] };
    }
    if (!BiliHttp.hasLoginCookie()) {
      return { ok: false, needLogin: true, errorMsg: '登录后即可查看背包免费礼物', items: [] };
    }
    await BiliHttp.ensureBuvid();
    const res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_LIVE_BASE + '/xlive/web-room/v1/gift/bag_list',
      {
        't': String(Date.now()),
        'room_id': String(rid),
        'mobi_app': 'web',
        'receive_users': '[]',
        'web_location': '444.8'
      },
      LiveGiftApi.liveHeaders(rid, false)
    );
    if (!res.ok || res.raw === null) {
      const needLogin: boolean = res.code === -101;
      const errMsg: string = needLogin
        ? '登录状态已失效，请重新登录'
        : (res.message !== '' && res.message !== '0' ? res.message : '背包加载失败，请重试');
      return { ok: false, needLogin: needLogin, errorMsg: errMsg, items: [] };
    }
    const nowSec: number = Math.floor(Date.now() / 1000);
    let dict: Map<number, LiveGiftItem> = LiveGiftApi.mergeGiftDicts(roomConfigDict, LiveGiftApi.globalDict);
    let items: LiveBagGiftItem[] = parseLiveBagListPayload(res.raw, dict, rid, nowSec);

    // 若背包内存在缺少图标的历史/免费礼物（如辣条 id=1、小心心 id=30607），懒拉全站 giftConfig 补齐一次
    let missingIcon: boolean = false;
    for (let i = 0; i < items.length; i++) {
      if (items[i].iconUrl === '') {
        missingIcon = true;
        break;
      }
    }
    if (missingIcon) {
      const globalDict: Map<number, LiveGiftItem> = await LiveGiftApi.fetchGlobalGiftDictionary(rid);
      if (globalDict.size > 0) {
        dict = LiveGiftApi.mergeGiftDicts(roomConfigDict, globalDict);
        items = parseLiveBagListPayload(res.raw, dict, rid, nowSec);
      }
    }
    return { ok: true, needLogin: false, errorMsg: '', items: items };
  }

  /** 拉取当前账号直播钱包余额（金瓜子/电池与银瓜子） */
  static async fetchWalletBalance(roomId: number = 0): Promise<LiveWalletFetchResult> {
    const empty: LiveWalletBalance = { loaded: false, goldSeeds: 0, silver: 0, bp: 0, source: 'none' };
    if (!BiliHttp.hasLoginCookie()) {
      return { ok: false, needLogin: true, errorMsg: '未登录', wallet: empty };
    }
    await BiliHttp.ensureBuvid();
    const hdrs: Record<string, string> = LiveGiftApi.liveHeaders(roomId, false);
    // 优先使用 /xlive/web-ucenter/user/get_user_info（稳定返回金瓜子 gold=电池*100 与银瓜子 silver），异常时兜底 myWallet
    const infoRes: HttpJsonResult = await BiliHttp.getJson(
      BILI_LIVE_BASE + '/xlive/web-ucenter/user/get_user_info',
      undefined,
      hdrs
    );
    if (infoRes.ok && infoRes.raw !== null) {
      const parsed: LiveWalletBalance = parseLiveWalletPayload(infoRes.raw, 'userInfo', 1);
      if (parsed.loaded) {
        DiagLog.record('LIVE_GIFT', 'wallet(userInfo) gold=' + String(parsed.goldSeeds) + ' silver=' + String(parsed.silver));
        return { ok: true, needLogin: false, errorMsg: '', wallet: parsed };
      }
    }
    const walletRes: HttpJsonResult = await BiliHttp.getJson(
      BILI_LIVE_BASE + '/xlive/revenue/v1/wallet/myWallet',
      {
        'need_bp': '1',
        'need_metal': '1',
        'platform': 'pc'
      },
      hdrs
    );
    if (walletRes.ok && walletRes.raw !== null) {
      const parsed: LiveWalletBalance = parseLiveWalletPayload(walletRes.raw, 'myWallet', 1);
      if (parsed.loaded) {
        DiagLog.record('LIVE_GIFT', 'wallet(myWallet) gold=' + String(parsed.goldSeeds) + ' silver=' + String(parsed.silver));
        return { ok: true, needLogin: false, errorMsg: '', wallet: parsed };
      }
    }
    const needLogin: boolean = infoRes.code === -101 || walletRes.code === -101;
    return {
      ok: false,
      needLogin: needLogin,
      errorMsg: needLogin ? '登录状态已失效' : '余额拉取失败',
      wallet: empty
    };
  }

  private static async resolveSenderUid(): Promise<number> {
    if (!BiliHttp.hasLoginCookie()) {
      return 0;
    }
    const cached: number = BiliHttp.cookieMid();
    if (cached > 0) {
      return cached;
    }
    try {
      const navRes: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/x/web-interface/nav');
      if (navRes.ok && navRes.raw !== null) {
        const d: Record<string, Object> | null = asObj(navRes.raw['data']);
        if (d !== null && d['isLogin'] === true) {
          const mid: number = Math.floor(asNum(d['mid'], 0));
          if (mid > 0) {
            BiliHttp.setCookiePair('DedeUserID', String(mid));
            return mid;
          }
        }
      }
    } catch (_e) {
    }
    return 0;
  }

  /** 发送背包礼物（主走 WBI 签名 v2/gift/sendBagMultiUser，仅明确路由/参数拒绝才回退 v1/gift/sendBag） */
  static async sendBagGift(
    roomId: number,
    anchorMid: number,
    bagItem: LiveBagGiftItem,
    count: number
  ): Promise<LiveGiftSendResult> {
    const rid: number = Math.floor(roomId);
    const ruid: number = Math.floor(anchorMid);
    const qty: number = Math.max(1, Math.floor(count));
    const csrf: string = BiliHttp.csrfToken();
    if (rid <= 0 || ruid <= 0) {
      return parseLiveGiftSendResponse(false, 0, -400, '直播间信息尚未就绪', null);
    }
    if (!BiliHttp.hasLoginCookie() || csrf === '') {
      return parseLiveGiftSendResponse(false, 0, -101, '登录后即可投喂背包礼物', null);
    }
    const uid: number = await LiveGiftApi.resolveSenderUid();
    if (uid <= 0) {
      return parseLiveGiftSendResponse(false, 0, -101, '未能获取当前账号信息，请重新登录', null);
    }
    if (uid === ruid) {
      return parseLiveGiftSendResponse(false, 200, 200005, '不能给自己直播间投喂礼物', null);
    }
    await BiliHttp.ensureBuvid();
    const input: LiveGiftBagSendFormInput = {
      uid: uid,
      ruid: ruid,
      roomId: rid,
      giftId: bagItem.giftId,
      giftNum: qty,
      bagId: bagItem.bagId,
      price: 0,
      coinType: bagItem.coinType === 'gold' ? 'gold' : 'silver',
      csrf: csrf,
      rndSec: Math.floor(Date.now() / 1000)
    };
    const hdrs: Record<string, string> = LiveGiftApi.liveHeaders(rid, false);
    const rawQuery: Record<string, string> = buildLiveSendBagV2Query(input);
    let signedQuery: Record<string, string> = rawQuery;
    try {
      signedQuery = await BiliHttp.signWbiParams(rawQuery);
    } catch (_e) {
      signedQuery = rawQuery;
    }
    const v2Res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_LIVE_BASE + '/xlive/revenue/v2/gift/sendBagMultiUser',
      {},
      signedQuery,
      hdrs
    );
    const parsedV2: LiveGiftSendResult = parseLiveGiftSendResponse(
      v2Res.ok,
      v2Res.statusCode,
      v2Res.code,
      v2Res.message,
      v2Res.raw
    );
    if (parsedV2.ok || !parsedV2.shouldFallbackV1) {
      return parsedV2;
    }
    const v1Form: Record<string, string> = buildLiveSendBagV1Form(input);
    const v1Res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_LIVE_BASE + '/xlive/revenue/v1/gift/sendBag',
      v1Form,
      undefined,
      hdrs
    );
    return parseLiveGiftSendResponse(v1Res.ok, v1Res.statusCode, v1Res.code, v1Res.message, v1Res.raw);
  }

  /** 投喂电池（gold）或银瓜子（silver）礼物（超时/风控/余额不足严禁自动重试防重复扣费） */
  static async sendPaidGift(
    roomId: number,
    anchorMid: number,
    gift: LiveGiftItem,
    count: number
  ): Promise<LiveGiftSendResult> {
    const rid: number = Math.floor(roomId);
    const ruid: number = Math.floor(anchorMid);
    const qty: number = Math.max(1, Math.floor(count));
    const csrf: string = BiliHttp.csrfToken();
    if (rid <= 0 || ruid <= 0) {
      return parseLiveGiftSendResponse(false, 0, -400, '直播间信息尚未就绪', null);
    }
    if (!BiliHttp.hasLoginCookie() || csrf === '') {
      return parseLiveGiftSendResponse(false, 0, -101, '登录后即可投喂直播礼物', null);
    }
    const uid: number = await LiveGiftApi.resolveSenderUid();
    if (uid <= 0) {
      return parseLiveGiftSendResponse(false, 0, -101, '未能获取当前账号信息，请重新登录', null);
    }
    if (uid === ruid) {
      return parseLiveGiftSendResponse(false, 200, 200005, '不能给自己直播间投喂礼物', null);
    }
    await BiliHttp.ensureBuvid();
    const isSilver: boolean = gift.coinType === 'silver';
    const input: LiveGiftSendFormInput = {
      uid: uid,
      ruid: ruid,
      roomId: rid,
      giftId: gift.id,
      giftNum: qty,
      coinType: isSilver ? 'silver' : 'gold',
      price: gift.price,
      csrf: csrf,
      rndSec: Math.floor(Date.now() / 1000)
    };
    const hdrs: Record<string, string> = LiveGiftApi.liveHeaders(rid, false);

    if (isSilver) {
      const form: Record<string, string> = buildLiveSendPaidV1Form(input);
      const res: HttpJsonResult = await BiliHttp.postFormJson(
        BILI_LIVE_BASE + '/xlive/revenue/v1/gift/sendSilver',
        form,
        undefined,
        hdrs
      );
      return parseLiveGiftSendResponse(res.ok, res.statusCode, res.code, res.message, res.raw);
    }

    const rawQuery: Record<string, string> = buildLiveSendPaidV2Query(input);
    let signedQuery: Record<string, string> = rawQuery;
    try {
      signedQuery = await BiliHttp.signWbiParams(rawQuery);
    } catch (_e) {
      signedQuery = rawQuery;
    }
    const v2Res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_LIVE_BASE + '/xlive/revenue/v2/gift/sendGoldMultiUser',
      {},
      signedQuery,
      hdrs
    );
    const parsedV2: LiveGiftSendResult = parseLiveGiftSendResponse(
      v2Res.ok,
      v2Res.statusCode,
      v2Res.code,
      v2Res.message,
      v2Res.raw
    );
    if (parsedV2.ok || !parsedV2.shouldFallbackV1) {
      return parsedV2;
    }
    const v1Form: Record<string, string> = buildLiveSendPaidV1Form(input);
    let v1Query: Record<string, string> | undefined = undefined;
    try {
      v1Query = await BiliHttp.signWbiParams({ 'web_location': '444.8' });
    } catch (_e) {
      v1Query = { 'web_location': '444.8' };
    }
    const v1Res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_LIVE_BASE + '/xlive/revenue/v1/gift/sendGold',
      v1Form,
      v1Query,
      hdrs
    );
    return parseLiveGiftSendResponse(v1Res.ok, v1Res.statusCode, v1Res.code, v1Res.message, v1Res.raw);
  }
}
