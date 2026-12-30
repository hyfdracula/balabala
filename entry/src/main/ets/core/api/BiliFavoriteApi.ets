import { ChargeContentLabel } from '../../common/ChargeContentLabel';
import { DiagLog } from '../../common/DiagLog';
import { Format } from '../../common/Format';
import { StorageKeys } from '../../common/StorageKeys';
import { FavFolderItem, VideoCardItem } from '../../common/Types';
import { BILI_API_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import { avToBv } from '../net/Md5';
import { PrefsStore } from '../storage/PrefsStore';
import { WatchProgressIngestItem, sharedWatchProgressIndex } from '../storage/WatchProgressHelper';
import { asNum, asObj, asStr } from './BiliApiJson';
import {
  API_PATH_WATCH_LATER_DEL_LEGACY,
  API_PATH_WATCH_LATER_DELS,
  WatchLaterItemRef,
  filterGuardedRemovedWatchLater,
  isWatchLaterIdempotentSuccess,
  sharedWatchLaterStore
} from './WatchLaterStateHelper';
import {
  API_PATH_COLLECTED_LIST,
  API_PATH_FAV_SEASON_LIST,
  API_PATH_FOLDER_FAV,
  API_PATH_FOLDER_UNFAV,
  COLLECTED_FOLDER_TYPE,
  CollectedFolderItem,
  CollectedFoldersPageResult,
  SeasonSubscribeResult,
  computeCollectedListHasMore,
  encodeCollectedFavChange,
  isCollectedUgcSeasonType,
  isSeasonSubscribeIdempotentSuccess,
  mapSeasonSubscribeErrorMessage,
  sharedSeasonSubscribeCache
} from './SeasonSubscribeHelper';
import {
  API_PATH_FAV_FOLDER_ADD,
  API_PATH_FAV_FOLDER_DEL,
  API_PATH_FAV_FOLDER_EDIT,
  FavFolderActionResult,
  isFavFolderDeleteIdempotent,
  mapFavFolderDeleteErrorMessage,
  sharedDeletedFavFolderGuard
} from './FavFolderHelper';

export { CollectedFolderItem, CollectedFoldersPageResult } from './SeasonSubscribeHelper';
export { FavFolderActionResult } from './FavFolderHelper';

export interface FavSeasonDetailPageResult {
  items: VideoCardItem[];
  totalCount: number;
  title: string;
  cover: string;
  intro: string;
  upperMid: number;
  upperName: string;
  hasMore: boolean;
  rawCount: number;
  ok: boolean;
  message: string;
}

export interface HistoryPageResult {
  items: VideoCardItem[];
  nextMax: number;
  nextViewAt: number;
  nextBusiness: string;
  hasMore: boolean;
  ok?: boolean;
}

export interface HistorySearchPageResult {
  items: VideoCardItem[];
  page: number;
  hasMore: boolean;
  hasMoreFlag?: boolean;
  pageSize: number;
  totalCount: number;
  rawCount: number;
  ok: boolean;
  code?: number;
  message?: string;
}

export interface WatchLaterPageResult {
  items: VideoCardItem[];
  totalCount: number;
  ok: boolean;
}

export interface FavFolderPageResult {
  items: VideoCardItem[];
  hasMore: boolean;
  totalCount: number;
  folderTitle?: string;
  folderIntro?: string;
  folderAttr?: number;
}

export interface BangumiFollowPageResult {
  items: VideoCardItem[];
  total: number;
  page: number;
  pageSize: number;
  hasMore: boolean;
  ok: boolean;
}

interface FavCreatedFolderMeta {
  cover: string;
  intro: string;
  attr?: number;
}

export interface FavFoldersResult {
  ok: boolean;
  folders: FavFolderItem[];
  message: string;
}

export class BiliFavoriteApi {
  private static inflightWatchLaterSync: Promise<boolean> | null = null;
  private static inflightWatchLaterSyncTag: string = '';

  private static parseHistoryListItems(
    list: Object[],
    historyType: string,
    stripSearchHtml: boolean
  ): VideoCardItem[] {
    const out: VideoCardItem[] = [];
    const progressIngest: WatchProgressIngestItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const obj: Record<string, Object> | null = asObj(list[i] as Object);
      if (obj === null) {
        continue;
      }
      const hist: Record<string, Object> | null = asObj(obj['history']);
      const itemBiz: string = hist !== null && asStr(hist['business']) !== ''
        ? asStr(hist['business'])
        : asStr(obj['business']);
      const oid: number = hist !== null ? asNum(hist['oid']) : 0;
      const viewAtSec: number = asNum(obj['view_at']);
      let coverRaw: string = asStr(obj['cover']);
      if (coverRaw === '') {
        const coversVal: Object | undefined = obj['covers'];
        if (Array.isArray(coversVal) && (coversVal as Object[]).length > 0) {
          coverRaw = asStr((coversVal as Object[])[0]);
        } else {
          coverRaw = asStr(coversVal);
        }
      }
      const rawTitleField: string = stripSearchHtml ? Format.stripHtml(asStr(obj['title'])) : asStr(obj['title']);
      const rawAuthorName: string = stripSearchHtml ? Format.stripHtml(asStr(obj['author_name'])) : asStr(obj['author_name']);

      if (itemBiz === 'live') {
        if (historyType === 'archive' || oid <= 0) {
          continue;
        }
        const liveSt: number = asNum(obj['live_status'], 0);
        const badgeRaw: string = asStr(obj['badge']);
        const liveBadge: string = liveSt === 1
          ? '直播中'
          : (liveSt === 2 ? '轮播中' : (badgeRaw !== '' && badgeRaw !== '直播' ? badgeRaw : '未开播'));
        out.push({
          id: 'his_live_' + String(oid),
          bvid: '',
          aid: oid,
          cid: 0,
          title: rawTitleField !== '' ? rawTitleField : ('直播间 ' + oid),
          cover: Format.imgUrl(coverRaw, 480),
          ownerName: rawAuthorName,
          ownerMid: asNum(obj['author_mid']),
          ownerFace: Format.imgUrl(asStr(obj['author_face']), 100),
          viewCount: 0,
          danmakuCount: 0,
          likeCount: 0,
          duration: 0,
          pubdate: viewAtSec,
          tname: asStr(obj['tag_name']) !== '' ? asStr(obj['tag_name']) : '直播',
          badgeText: liveBadge,
          isLive: true,
          roomId: oid,
          progressSec: 0,
          historyBusiness: 'live',
          liveStatus: liveSt
        });
        continue;
      }

      if (historyType === 'live') {
        continue;
      }
      const bvid: string = hist !== null ? asStr(hist['bvid']) : '';
      const uriStr: string = asStr(obj['uri']);
      const histEpIdRaw: number = hist !== null ? asNum(hist['epid']) : 0;
      const epUriMatch: RegExpMatchArray | null = uriStr.match(/(?:\/bangumi\/play\/ep|\/pgc\/season\/ep\/)(\d+)/i);
      const ssUriMatch: RegExpMatchArray | null = uriStr.match(/(?:\/bangumi\/play\/ss|\/pgc\/season\/)(\d+)/i);
      const parsedEpId: number = histEpIdRaw > 0
        ? Math.floor(histEpIdRaw)
        : (epUriMatch !== null && epUriMatch.length > 1 ? Math.floor(Number(epUriMatch[1])) : 0);
      const kidNum: number = asNum(obj['kid']);
      const parsedSeasonId: number = ssUriMatch !== null && ssUriMatch.length > 1
        ? Math.floor(Number(ssUriMatch[1]))
        : (itemBiz === 'pgc' ? (kidNum > 0 ? Math.floor(kidNum) : (oid > 0 ? Math.floor(oid) : 0)) : 0);
      const isPgcItem: boolean = itemBiz === 'pgc' || parsedEpId > 0 || parsedSeasonId > 0;
      if (bvid === '' && !(isPgcItem && (parsedEpId > 0 || parsedSeasonId > 0))) {
        continue;
      }
      const prog: number = asNum(obj['progress']);
      const dur: number = asNum(obj['duration']);
      const badgeRaw: string = asStr(obj['badge']);
      const showTitle: string = stripSearchHtml ? Format.stripHtml(asStr(obj['show_title'])) : asStr(obj['show_title']);
      const displayTitle: string = (isPgcItem && showTitle !== '' && rawTitleField !== '' && rawTitleField.indexOf(showTitle) < 0)
        ? (rawTitleField + ' ' + showTitle)
        : (rawTitleField !== '' ? rawTitleField : showTitle);
      const histRawCharge: boolean = ChargeContentLabel.detectFromRaw(obj) ||
        ChargeContentLabel.isChargeBadgeText(badgeRaw);
      if (histRawCharge && bvid !== '') {
        ChargeContentLabel.rememberVideoCharge(bvid, true);
      }
      const histIsCharge: boolean = histRawCharge || (bvid !== '' && ChargeContentLabel.getCachedVideoCharge(bvid));
      const itemIdKey: string = bvid !== ''
        ? bvid
        : (parsedEpId > 0 ? ('ep' + String(parsedEpId)) : ('ss' + String(parsedSeasonId)));
      out.push({
        id: 'his_' + itemIdKey,
        bvid: bvid,
        aid: oid,
        cid: hist !== null ? asNum(hist['cid']) : 0,
        title: displayTitle,
        cover: Format.imgUrl(coverRaw, 480),
        ownerName: rawAuthorName !== '' ? rawAuthorName : (isPgcItem ? (badgeRaw !== '' ? badgeRaw : '番剧') : ''),
        ownerMid: asNum(obj['author_mid']),
        ownerFace: Format.imgUrl(asStr(obj['author_face']), 100),
        viewCount: 0,
        danmakuCount: 0,
        likeCount: 0,
        duration: dur,
        pubdate: viewAtSec,
        tname: asStr(obj['tag_name']) !== '' ? asStr(obj['tag_name']) : (isPgcItem ? badgeRaw : ''),
        badgeText: prog < 0 ? '已看完' : (isPgcItem ? badgeRaw : ''),
        isLive: false,
        roomId: 0,
        progressSec: prog < 0 ? dur : prog,
        isChargeOnly: histIsCharge ? true : undefined,
        historyBusiness: itemBiz !== '' ? itemBiz : (isPgcItem ? 'pgc' : 'archive'),
        isBangumi: isPgcItem ? true : undefined,
        seasonId: parsedSeasonId > 0 ? parsedSeasonId : undefined,
        epId: parsedEpId > 0 ? parsedEpId : undefined
      });
      if (prog < 0 || prog >= 1) {
        progressIngest.push({
          bvid: bvid,
          cid: hist !== null ? asNum(hist['cid']) : 0,
          epId: parsedEpId > 0 ? parsedEpId : 0,
          progressSec: prog < 0 ? dur : prog,
          durationSec: dur,
          completed: prog < 0,
          viewAtSec: viewAtSec
        });
      }
    }
    if (progressIngest.length > 0 && BiliHttp.hasLoginCookie()) {
      if (sharedWatchProgressIndex.ingestCloudItems(BiliHttp.authIdentityTag(), progressIngest)) {
        PrefsStore.bumpWatchProgressRev();
      }
    }
    return out;
  }

  static async fetchHistory(
    max: number = 0,
    viewAt: number = 0,
    ps: number = 30,
    historyType: string = 'all',
    business: string = ''
  ): Promise<HistoryPageResult> {
    const safePs: number = Math.max(1, Math.min(30, ps));
    const reqParams: Record<string, string> = {
      'type': historyType !== '' ? historyType : 'all',
      'ps': String(safePs),
      'max': String(max),
      'view_at': String(viewAt)
    };
    if (business !== '') {
      reqParams['business'] = business;
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/web-interface/history/cursor',
      reqParams
    );
    if (!res.ok || res.raw === null) {
      return { items: [], nextMax: 0, nextViewAt: 0, nextBusiness: '', hasMore: false, ok: false };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null) {
      return { items: [], nextMax: 0, nextViewAt: 0, nextBusiness: '', hasMore: false, ok: false };
    }
    const cursor: Record<string, Object> | null = asObj(data['cursor']);
    const list = data['list'];
    const rawCount: number = Array.isArray(list) ? list.length : 0;
    const out: VideoCardItem[] = Array.isArray(list)
      ? BiliFavoriteApi.parseHistoryListItems(list as Object[], historyType, false)
      : [];
    const nextMaxVal: number = cursor !== null ? asNum(cursor['max']) : 0;
    const nextViewAtVal: number = cursor !== null ? asNum(cursor['view_at']) : 0;
    const nextBizVal: string = cursor !== null ? asStr(cursor['business']) : '';
    const cursorPs: number = cursor !== null ? asNum(cursor['ps'], -1) : -1;
    const cursorAdvanced: boolean = nextMaxVal > 0 &&
      (nextMaxVal !== max || nextViewAtVal !== viewAt || nextBizVal !== business);
    return {
      items: out,
      nextMax: nextMaxVal,
      nextViewAt: nextViewAtVal,
      nextBusiness: nextBizVal,
      hasMore: rawCount > 0 && cursorAdvanced && cursorPs !== 0,
      ok: true
    };
  }

  /** 按关键词检索 B 站云端全量观看历史（支持分页 `pn` 与业务分栏 `all / archive / live`） */
  static async searchHistory(
    keyword: string,
    page: number = 1,
    business: string = 'all'
  ): Promise<HistorySearchPageResult> {
    const cleanKeyword: string = keyword.replace(/\s+/g, ' ').trim();
    const safePage: number = Number.isFinite(page) && page > 0 ? Math.floor(page) : 1;
    const safeBusiness: string = (business === 'archive' || business === 'live') ? business : 'all';
    if (cleanKeyword === '') {
      return {
        items: [],
        page: safePage,
        hasMore: false,
        pageSize: 0,
        totalCount: 0,
        rawCount: 0,
        ok: true
      };
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/web-interface/history/search',
      {
        'pn': String(safePage),
        'keyword': cleanKeyword,
        'business': safeBusiness
      },
      { 'referer': 'https://www.bilibili.com/account/history' }
    );
    if (!res.ok || res.raw === null) {
      return {
        items: [],
        page: safePage,
        hasMore: false,
        pageSize: 0,
        totalCount: 0,
        rawCount: 0,
        ok: false,
        code: res.code,
        message: res.message
      };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null) {
      return {
        items: [],
        page: safePage,
        hasMore: false,
        pageSize: 0,
        totalCount: 0,
        rawCount: 0,
        ok: true
      };
    }
    const list = data['list'];
    const rawCount: number = Array.isArray(list) ? list.length : 0;
    const out: VideoCardItem[] = Array.isArray(list)
      ? BiliFavoriteApi.parseHistoryListItems(list as Object[], safeBusiness, true)
      : [];
    const hasMoreRaw: Object | undefined = data['has_more'];
    const hasMoreFlag: boolean | undefined = typeof hasMoreRaw === 'boolean' ? (hasMoreRaw as boolean) : undefined;
    const pageObj: Record<string, Object> | null = asObj(data['page']);
    const respPn: number = pageObj !== null ? Math.floor(asNum(pageObj['pn'], safePage)) : safePage;
    const respPs: number = pageObj !== null ? Math.floor(asNum(pageObj['ps'], 0)) : 0;
    const respTotalRaw: number = pageObj !== null ? Math.floor(asNum(pageObj['total'], 0)) : 0;
    const respCountRaw: number = pageObj !== null ? Math.floor(asNum(pageObj['count'], 0)) : 0;
    const totalCount: number = respTotalRaw > 0 ? respTotalRaw : (respCountRaw > 0 ? respCountRaw : 0);
    let hasMore: boolean = false;
    if (rawCount > 0) {
      if (hasMoreFlag !== undefined) {
        hasMore = hasMoreFlag;
      } else if (totalCount > 0) {
        const effectivePs: number = respPs > 0 ? respPs : rawCount;
        hasMore = effectivePs > 0 && (respPn * effectivePs) < totalCount;
      } else {
        hasMore = rawCount >= (respPs > 0 ? respPs : 20);
      }
    }
    return {
      items: out,
      page: respPn > 0 ? respPn : safePage,
      hasMore: hasMore,
      hasMoreFlag: hasMoreFlag,
      pageSize: respPs,
      totalCount: totalCount,
      rawCount: rawCount,
      ok: true
    };
  }

  static async fetchWatchLaterWithCount(page: number = 1, ps: number = 24): Promise<WatchLaterPageResult> {
    const res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/v2/history/toview/web',
      { 'pn': String(page), 'ps': String(ps), 'viewed': '0', 'asc': 'false', 'need_split': 'true', 'web_location': '333.881' }
    );
    if (!res.ok || res.raw === null) {
      return { items: [], totalCount: 0, ok: false };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const list = data !== null ? data['list'] : undefined;
    const rawCount: number = data !== null ? asNum(data['count'], -1) : -1;
    if (!Array.isArray(list)) {
      const emptyTotal: number = rawCount > 0 ? Math.floor(rawCount) : 0;
      if (BiliHttp.hasLoginCookie()) {
        if (sharedWatchLaterStore.ingestServerPage(BiliHttp.authIdentityTag(), page, [], emptyTotal)) {
          AppStorage.setOrCreate(StorageKeys.WATCH_LATER_REV, Date.now());
        }
      }
      return { items: [], totalCount: emptyTotal, ok: true };
    }
    const out: VideoCardItem[] = [];
    const wlRefs: WatchLaterItemRef[] = [];
    const wlProgressIngest: WatchProgressIngestItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const obj: Record<string, Object> | null = asObj(list[i] as Object);
      if (obj === null) {
        continue;
      }
      const bvid: string = asStr(obj['bvid']);
      if (bvid === '') {
        continue;
      }
      const owner: Record<string, Object> | null = asObj(obj['owner']);
      const stat: Record<string, Object> | null = asObj(obj['stat']);
      const wlRawCharge: boolean = ChargeContentLabel.detectFromRaw(obj);
      if (wlRawCharge) {
        ChargeContentLabel.rememberVideoCharge(bvid, true);
      }
      const wlIsCharge: boolean = wlRawCharge || ChargeContentLabel.getCachedVideoCharge(bvid);
      const wlProgRaw: number = asNum(obj['progress']);
      const wlDur: number = asNum(obj['duration']);
      const wlCid: number = asNum(obj['cid']);
      const wlAid: number = asNum(obj['aid']);
      wlRefs.push({ bvid: bvid, aid: wlAid });
      out.push({
        id: 'wl_' + bvid + '_' + i,
        bvid: bvid,
        aid: wlAid,
        cid: wlCid,
        title: asStr(obj['title']),
        cover: Format.imgUrl(asStr(obj['pic']), 480),
        ownerName: owner !== null ? asStr(owner['name']) : '',
        ownerMid: owner !== null ? asNum(owner['mid']) : 0,
        ownerFace: owner !== null ? Format.imgUrl(asStr(owner['face']), 100) : '',
        viewCount: stat !== null ? asNum(stat['view']) : 0,
        danmakuCount: stat !== null ? asNum(stat['danmaku']) : 0,
        likeCount: stat !== null ? asNum(stat['like']) : 0,
        duration: wlDur,
        pubdate: asNum(obj['add_at']),
        tname: asStr(obj['tname']),
        badgeText: wlProgRaw < 0 ? '已看完' : '',
        isLive: false,
        roomId: 0,
        progressSec: wlProgRaw < 0 ? wlDur : wlProgRaw,
        isChargeOnly: wlIsCharge ? true : undefined
      });
      if (wlProgRaw < 0 || wlProgRaw >= 1) {
        wlProgressIngest.push({
          bvid: bvid,
          cid: wlCid,
          progressSec: wlProgRaw < 0 ? wlDur : wlProgRaw,
          durationSec: wlDur,
          completed: wlProgRaw < 0
        });
      }
    }
    const resolvedTotal: number = rawCount >= out.length ? Math.floor(rawCount) : out.length;
    if (BiliHttp.hasLoginCookie()) {
      const authTag: string = BiliHttp.authIdentityTag();
      if (wlProgressIngest.length > 0) {
        if (sharedWatchProgressIndex.ingestCloudItems(authTag, wlProgressIngest)) {
          PrefsStore.bumpWatchProgressRev();
        }
      }
      if (sharedWatchLaterStore.ingestServerPage(authTag, page, wlRefs, resolvedTotal)) {
        AppStorage.setOrCreate(StorageKeys.WATCH_LATER_REV, Date.now());
      }
      const guarded = filterGuardedRemovedWatchLater<VideoCardItem>(
        sharedWatchLaterStore,
        authTag,
        out,
        resolvedTotal
      );
      return { items: guarded.items, totalCount: guarded.totalCount, ok: true };
    }
    return { items: out, totalCount: resolvedTotal, ok: true };
  }

  /** 按登录账号懒同步服务端稍后再看集合（带 60 秒 TTL 与并发单飞合并，零重复请求） */
  static async ensureWatchLaterSynced(force: boolean = false): Promise<boolean> {
    if (!BiliHttp.hasLoginCookie()) {
      sharedWatchLaterStore.syncAccountTag('');
      return false;
    }
    const authTag: string = BiliHttp.authIdentityTag();
    if (!force && !sharedWatchLaterStore.needsServerSync(authTag)) {
      return true;
    }
    if (BiliFavoriteApi.inflightWatchLaterSync !== null && BiliFavoriteApi.inflightWatchLaterSyncTag === authTag) {
      return await BiliFavoriteApi.inflightWatchLaterSync;
    }
    const task: Promise<boolean> = BiliFavoriteApi.fetchWatchLaterWithCount(1, 100)
      .then((res: WatchLaterPageResult): boolean => res.ok)
      .catch((): boolean => false)
      .finally(() => {
        if (BiliFavoriteApi.inflightWatchLaterSync === task) {
          BiliFavoriteApi.inflightWatchLaterSync = null;
          BiliFavoriteApi.inflightWatchLaterSyncTag = '';
        }
      });
    BiliFavoriteApi.inflightWatchLaterSync = task;
    BiliFavoriteApi.inflightWatchLaterSyncTag = authTag;
    return await task;
  }

  static async fetchWatchLater(page: number = 1, ps: number = 24): Promise<VideoCardItem[]> {
    const res: WatchLaterPageResult = await BiliFavoriteApi.fetchWatchLaterWithCount(page, ps);
    return res.items;
  }

  static async removeWatchLater(aid: number): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    const cleanAid: number = Number.isFinite(aid) && aid > 0 ? Math.floor(aid) : 0;
    if (csrf === '' || cleanAid <= 0) {
      return false;
    }
    await BiliHttp.ensureBuvid();
    const cleanBv: string = avToBv(cleanAid);
    const headers: Record<string, string> = {
      'origin': 'https://www.bilibili.com',
      'referer': cleanBv !== '' ? ('https://www.bilibili.com/video/' + cleanBv + '/') : 'https://www.bilibili.com/watchlater/'
    };
    let res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + API_PATH_WATCH_LATER_DELS,
      { 'csrf': csrf, 'resources': String(cleanAid) },
      undefined,
      headers
    );
    if (!res.ok && !isWatchLaterIdempotentSuccess(false, res.code, res.message) &&
      res.code !== -101 && res.code !== -111 && res.code !== -352 && res.code !== -412 && res.statusCode !== 412) {
      const legacyRes: HttpJsonResult = await BiliHttp.postFormJson(
        BILI_API_BASE + API_PATH_WATCH_LATER_DEL_LEGACY,
        { 'aid': String(cleanAid), 'csrf': csrf },
        undefined,
        headers
      );
      if (legacyRes.ok || isWatchLaterIdempotentSuccess(false, legacyRes.code, legacyRes.message)) {
        res = legacyRes;
      }
    }
    if (res.ok || isWatchLaterIdempotentSuccess(false, res.code, res.message)) {
      if (BiliHttp.hasLoginCookie()) {
        sharedWatchLaterStore.rememberUserAction(BiliHttp.authIdentityTag(), cleanBv, cleanAid, false);
        AppStorage.setOrCreate(StorageKeys.WATCH_LATER_REV, Date.now());
      }
      return true;
    }
    return false;
  }

  /**
   * 轻量拉取用户创建的全部收藏夹（可选传入视频 aid 作为 rid，由 B 站直接返回每个收藏夹的 fav_state），
   * 返回详细成功态与错误原因，避免网络波动被误判为空收藏夹或覆盖已收藏状态。
   */
  static async fetchFavFoldersDetailed(mid: number, rid: number = 0): Promise<FavFoldersResult> {
    const cleanMid: number = Math.floor(mid);
    if (!Number.isFinite(cleanMid) || cleanMid <= 0) {
      return { ok: false, folders: [], message: '登录态缺少用户 ID，请重新登录' };
    }
    const params: Record<string, string> = { 'up_mid': String(cleanMid), 'type': '2' };
    const cleanRid: number = Math.floor(rid);
    if (Number.isFinite(cleanRid) && cleanRid > 0) {
      params['rid'] = String(cleanRid);
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/v3/fav/folder/created/list-all',
      params
    );
    if (!res.ok || res.raw === null) {
      const msg: string = res.code === -101
        ? '登录状态已过期，请重新登录'
        : (res.message !== '' ? res.message : '收藏夹加载失败，请稍后重试');
      return { ok: false, folders: [], message: msg };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const list = data !== null ? data['list'] : undefined;
    if (!Array.isArray(list)) {
      return { ok: true, folders: [], message: '' };
    }
    const folders: FavFolderItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const obj: Record<string, Object> | null = asObj(list[i] as Object);
      if (obj === null) {
        continue;
      }
      const rawAttr: Object | undefined = obj['attr'];
      const parsedAttr: number | undefined = (rawAttr !== undefined && rawAttr !== null)
        ? Math.floor(asNum(rawAttr, -1))
        : undefined;
      folders.push({
        id: asNum(obj['id']),
        fid: asNum(obj['fid']),
        mid: asNum(obj['mid']),
        title: asStr(obj['title']),
        mediaCount: asNum(obj['media_count']),
        cover: '',
        intro: '',
        attr: (parsedAttr !== undefined && parsedAttr >= 0) ? parsedAttr : undefined,
        favState: cleanRid > 0 ? asNum(obj['fav_state']) : undefined
      });
    }
    const myMid: number = BiliHttp.cookieMid();
    const filtered: FavFolderItem[] = (myMid > 0 && myMid === cleanMid)
      ? sharedDeletedFavFolderGuard.filterFolders(BiliHttp.authIdentityTag(), folders)
      : folders;
    return { ok: true, folders: filtered, message: '' };
  }

  /**
   * 轻量拉取用户创建的全部收藏夹（可选传入视频 aid 作为 rid，由 B 站直接返回每个收藏夹的 fav_state）。
   */
  static async fetchFavFolders(mid: number, rid: number = 0): Promise<FavFolderItem[]> {
    const r: FavFoldersResult = await BiliFavoriteApi.fetchFavFoldersDetailed(mid, rid);
    return r.folders;
  }

  /**
   * 批量分页拉取 /x/v3/fav/folder/created/list 获取收藏夹自带封面与简介，
   * 仅需 1~2 次请求即可覆盖几十个收藏夹，避免逐夹并发打 /resource/list 触发限流或超过数量上限。
   */
  private static async fetchFavFolderCreatedMetaMap(
    mid: number,
    targetCount: number
  ): Promise<Map<number, FavCreatedFolderMeta>> {
    const map: Map<number, FavCreatedFolderMeta> = new Map<number, FavCreatedFolderMeta>();
    const cleanMid: number = Math.floor(mid);
    if (!Number.isFinite(cleanMid) || cleanMid <= 0) {
      return map;
    }
    const pageSize: number = 20;
    const maxPages: number = Math.min(25, Math.max(2, Math.ceil(Math.max(pageSize, targetCount) / pageSize) + 1));
    for (let pn = 1; pn <= maxPages; pn++) {
      const res: HttpJsonResult = await BiliHttp.getJson(
        BILI_API_BASE + '/x/v3/fav/folder/created/list',
        {
          'up_mid': String(cleanMid),
          'pn': String(pn),
          'ps': String(pageSize),
          'platform': 'web'
        }
      );
      if (!res.ok || res.raw === null) {
        break;
      }
      const data: Record<string, Object> | null = asObj(res.raw['data']);
      const list = data !== null ? data['list'] : undefined;
      if (!Array.isArray(list) || list.length === 0) {
        break;
      }
      for (let i = 0; i < list.length; i++) {
        const obj: Record<string, Object> | null = asObj(list[i] as Object);
        if (obj === null) {
          continue;
        }
        const id: number = asNum(obj['id']);
        if (id <= 0) {
          continue;
        }
        const cov: string = Format.imgUrl(asStr(obj['cover']), 480);
        const intro: string = asStr(obj['intro']);
        const rawAttr: Object | undefined = obj['attr'];
        const parsedAttr: number | undefined = (rawAttr !== undefined && rawAttr !== null)
          ? Math.floor(asNum(rawAttr, -1))
          : undefined;
        map.set(id, {
          cover: cov,
          intro: intro,
          attr: (parsedAttr !== undefined && parsedAttr >= 0) ? parsedAttr : undefined
        });
      }
      const hasMoreFlag: boolean = data !== null && data['has_more'] === true;
      const totalCnt: number = data !== null ? asNum(data['count']) : 0;
      if (!hasMoreFlag && (totalCnt <= 0 || pn * pageSize >= totalCnt) && list.length < pageSize) {
        break;
      }
      if (!hasMoreFlag && totalCnt > 0 && pn * pageSize >= totalCnt) {
        break;
      }
    }
    return map;
  }

  /**
   * 为缺少封面的非空收藏夹补全真实封面（不限 16 个）：
   * 1. 先通过 created/list 批量分页拿到大部分收藏夹自带封面；
   * 2. 对仍缺封面的非空收藏夹（如默认收藏夹）以受控 4 路并发拉取首个有效视频封面，杜绝并发风控漏图。
   */
  static async fillFavFolderCovers(
    folders: FavFolderItem[],
    maxCount: number = 0,
    midHint: number = 0
  ): Promise<FavFolderItem[]> {
    const out: FavFolderItem[] = [];
    for (let i = 0; i < folders.length; i++) {
      const src: FavFolderItem = folders[i];
      out.push({
        id: src.id,
        fid: src.fid,
        mid: src.mid,
        title: src.title,
        mediaCount: src.mediaCount,
        cover: src.cover,
        intro: src.intro,
        attr: src.attr,
        favState: src.favState
      });
    }
    const limit: number = maxCount > 0 ? Math.min(maxCount, out.length) : Math.min(200, out.length);
    let missingAny: boolean = false;
    for (let i = 0; i < limit; i++) {
      if (out[i].mediaCount > 0 && out[i].cover === '') {
        missingAny = true;
        break;
      }
    }
    if (!missingAny) {
      return out;
    }

    const effectiveMid: number = midHint > 0
      ? midHint
      : (out.length > 0 && out[0].mid > 0 ? out[0].mid : BiliHttp.cookieMid());
    if (effectiveMid > 0) {
      const bulkMap: Map<number, FavCreatedFolderMeta> = await BiliFavoriteApi.fetchFavFolderCreatedMetaMap(effectiveMid, limit);
      for (let i = 0; i < limit; i++) {
        const f: FavFolderItem = out[i];
        const meta: FavCreatedFolderMeta | undefined = bulkMap.get(f.id);
        if (meta !== undefined) {
          if (f.cover === '' && meta.cover !== '') {
            f.cover = meta.cover;
          }
          if (f.intro === '' && meta.intro !== '') {
            f.intro = meta.intro;
          }
          if (f.attr === undefined && meta.attr !== undefined) {
            f.attr = meta.attr;
          }
        }
      }
    }

    const needFallback: FavFolderItem[] = [];
    for (let i = 0; i < limit; i++) {
      if (out[i].mediaCount > 0 && out[i].cover === '') {
        needFallback.push(out[i]);
      }
    }
    if (needFallback.length > 0) {
      let cursor: number = 0;
      const workerCount: number = Math.min(4, needFallback.length);
      const workers: Array<Promise<void>> = [];
      for (let w = 0; w < workerCount; w++) {
        workers.push((async (): Promise<void> => {
          while (cursor < needFallback.length) {
            const idx: number = cursor;
            cursor += 1;
            const folder: FavFolderItem = needFallback[idx];
            const cov: string = await BiliFavoriteApi.fetchFavFolderFirstCover(folder.id);
            if (cov !== '') {
              folder.cover = cov;
            }
          }
        })());
      }
      await Promise.all(workers);
    }
    return out;
  }

  /**
   * 获取用户创建的全部收藏夹，并为所有有内容的收藏夹补全真实封面。
   */
  static async fetchFavFoldersWithFirstCovers(mid: number, rid: number = 0): Promise<FavFolderItem[]> {
    const folders: FavFolderItem[] = await BiliFavoriteApi.fetchFavFolders(mid, rid);
    if (folders.length === 0) {
      return [];
    }
    return await BiliFavoriteApi.fillFavFolderCovers(folders, 0, mid);
  }

  private static async fetchFavFolderFirstCover(mediaId: number): Promise<string> {
    const reqParams: Record<string, string> = {
      'media_id': String(mediaId),
      'pn': '1',
      'ps': '5',
      'platform': 'web'
    };
    let res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/v3/fav/resource/list',
      reqParams
    );
    if ((!res.ok || res.raw === null) && (res.code === -509 || res.statusCode === 412 || res.statusCode === 0)) {
      await new Promise<void>((resolve: () => void) => {
        setTimeout(() => {
          resolve();
        }, 220);
      });
      res = await BiliHttp.getJson(
        BILI_API_BASE + '/x/v3/fav/resource/list',
        reqParams
      );
    }
    if (!res.ok || res.raw === null) {
      return '';
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null) {
      return '';
    }
    const medias = data['medias'];
    let fallbackCover: string = '';
    if (Array.isArray(medias) && medias.length > 0) {
      for (let i = 0; i < medias.length; i++) {
        const item: Record<string, Object> | null = asObj(medias[i] as Object);
        if (item === null) {
          continue;
        }
        const cov: string = Format.imgUrl(asStr(item['cover']), 480);
        if (cov === '') {
          continue;
        }
        if (fallbackCover === '') {
          fallbackCover = cov;
        }
        const attr: number = asNum(item['attr'], 0);
        const title: string = asStr(item['title']);
        if (attr !== 9 && title !== '已失效视频') {
          return cov;
        }
      }
      if (fallbackCover !== '') {
        return fallbackCover;
      }
    }
    const info: Record<string, Object> | null = asObj(data['info']);
    return info !== null ? Format.imgUrl(asStr(info['cover']), 480) : '';
  }

  static async fetchFavFolderVideosPage(
    mediaId: number,
    page: number = 1,
    keyword: string = '',
    order: string = 'mtime',
    ps: number = 40
  ): Promise<FavFolderPageResult> {
    const pageSize: number = Math.min(40, Math.max(20, ps));
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/v3/fav/resource/list',
      {
        'media_id': String(mediaId),
        'pn': String(page),
        'ps': String(pageSize),
        'keyword': keyword,
        'order': order !== '' ? order : 'mtime',
        'type': '0',
        'platform': 'web'
      }
    );
    if (!res.ok || res.raw === null) {
      return { items: [], hasMore: false, totalCount: 0 };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const info: Record<string, Object> | null = data !== null ? asObj(data['info']) : null;
    const totalCount: number = info !== null ? asNum(info['media_count']) : 0;
    const folderTitle: string = info !== null ? asStr(info['title']).trim() : '';
    const folderIntro: string | undefined = info !== null && info['intro'] !== undefined ? asStr(info['intro']) : undefined;
    const rawInfoAttr: Object | undefined = info !== null ? info['attr'] : undefined;
    const parsedInfoAttr: number | undefined = (rawInfoAttr !== undefined && rawInfoAttr !== null)
      ? Math.floor(asNum(rawInfoAttr, -1))
      : undefined;
    const folderAttr: number | undefined = (parsedInfoAttr !== undefined && parsedInfoAttr >= 0) ? parsedInfoAttr : undefined;
    const hasMoreFlag: boolean = data !== null && data['has_more'] === true;
    const medias = data !== null ? data['medias'] : undefined;
    if (!Array.isArray(medias)) {
      return {
        items: [],
        hasMore: false,
        totalCount: totalCount,
        folderTitle: folderTitle !== '' ? folderTitle : undefined,
        folderIntro: folderIntro,
        folderAttr: folderAttr
      };
    }
    const out: VideoCardItem[] = [];
    for (let i = 0; i < medias.length; i++) {
      const obj: Record<string, Object> | null = asObj(medias[i] as Object);
      if (obj === null) {
        continue;
      }
      const bvid: string = asStr(obj['bvid']);
      const aid: number = asNum(obj['id']);
      if (bvid === '' && aid <= 0) {
        continue;
      }
      const upper: Record<string, Object> | null = asObj(obj['upper']);
      const cntInfo: Record<string, Object> | null = asObj(obj['cnt_info']);
      const ugc: Record<string, Object> | null = asObj(obj['ugc']);
      const favCid: number = ugc !== null ? asNum(ugc['first_cid']) : asNum(obj['cid']);
      const favRawCharge: boolean = ChargeContentLabel.detectFromRaw(obj);
      if (bvid !== '' && favRawCharge) {
        ChargeContentLabel.rememberVideoCharge(bvid, true);
      }
      const favIsCharge: boolean = favRawCharge || (bvid !== '' && ChargeContentLabel.getCachedVideoCharge(bvid));
      out.push({
        id: 'fav_' + mediaId + '_' + (bvid !== '' ? bvid : String(aid)) + '_p' + page + '_' + i,
        bvid: bvid,
        aid: aid,
        cid: favCid,
        title: asStr(obj['title']),
        cover: Format.imgUrl(asStr(obj['cover']), 480),
        ownerName: upper !== null ? asStr(upper['name']) : '',
        ownerMid: upper !== null ? asNum(upper['mid']) : 0,
        ownerFace: upper !== null ? Format.imgUrl(asStr(upper['face']), 100) : '',
        viewCount: cntInfo !== null ? asNum(cntInfo['play']) : 0,
        danmakuCount: cntInfo !== null ? asNum(cntInfo['danmaku']) : 0,
        likeCount: 0,
        duration: asNum(obj['duration']),
        pubdate: asNum(obj['fav_time']),
        tname: '',
        badgeText: '',
        isLive: false,
        roomId: 0,
        progressSec: 0,
        isChargeOnly: favIsCharge ? true : undefined
      });
    }
    return {
      items: out,
      hasMore: hasMoreFlag || (medias.length >= pageSize && (totalCount <= 0 || page * pageSize < totalCount)),
      totalCount: totalCount,
      folderTitle: folderTitle !== '' ? folderTitle : undefined,
      folderIntro: folderIntro,
      folderAttr: folderAttr
    };
  }

  static async fetchFavFolderVideos(
    mediaId: number,
    page: number = 1,
    keyword: string = '',
    order: string = 'mtime'
  ): Promise<VideoCardItem[]> {
    const res: FavFolderPageResult = await BiliFavoriteApi.fetchFavFolderVideosPage(mediaId, page, keyword, order, 40);
    return res.items;
  }

  static async fetchBangumiFollowsPage(
    mid: number,
    type: number = 1,
    page: number = 1,
    pageSize: number = 30
  ): Promise<BangumiFollowPageResult> {
    const cleanPage: number = Math.max(1, Math.floor(page));
    const cleanPs: number = Math.min(30, Math.max(15, Math.floor(pageSize)));
    if (mid <= 0) {
      return { items: [], total: 0, page: cleanPage, pageSize: cleanPs, hasMore: false, ok: false };
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/space/bangumi/follow/list',
      {
        'type': String(type),
        'vmid': String(mid),
        'pn': String(cleanPage),
        'ps': String(cleanPs),
        'follow_status': '0'
      }
    );
    if (!res.ok || res.raw === null) {
      return { items: [], total: 0, page: cleanPage, pageSize: cleanPs, hasMore: false, ok: false };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const total: number = data !== null ? Math.max(0, asNum(data['total'])) : 0;
    const serverPn: number = data !== null ? Math.max(1, asNum(data['pn'], cleanPage)) : cleanPage;
    const serverPs: number = data !== null ? Math.max(1, asNum(data['ps'], cleanPs)) : cleanPs;
    const list = data !== null ? data['list'] : undefined;
    if (!Array.isArray(list)) {
      return { items: [], total: total, page: serverPn, pageSize: serverPs, hasMore: false, ok: true };
    }
    const out: VideoCardItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const obj: Record<string, Object> | null = asObj(list[i] as Object);
      if (obj === null) {
        continue;
      }
      const sid: number = asNum(obj['season_id']);
      if (sid <= 0) {
        continue;
      }
      const newEp: Record<string, Object> | null = asObj(obj['new_ep']);
      const progressStr: string = asStr(obj['progress']).trim();
      const indexShow: string = newEp !== null ? asStr(newEp['index_show']).trim() : '';
      out.push({
        id: 'pgc_' + String(type) + '_' + String(sid),
        bvid: '',
        aid: sid,
        cid: 0,
        title: asStr(obj['title']),
        cover: Format.imgUrl(asStr(obj['cover']), 400),
        ownerName: progressStr !== '' ? progressStr : indexShow,
        ownerMid: 0,
        ownerFace: '',
        viewCount: 0,
        danmakuCount: 0,
        likeCount: 0,
        duration: 0,
        pubdate: 0,
        tname: asStr(obj['season_type_name']),
        badgeText: asStr(obj['badge']),
        isLive: false,
        roomId: 0,
        progressSec: 0,
        isBangumi: true,
        seasonId: sid
      });
    }
    const hasMore: boolean = list.length > 0 && (
      total > 0 ? (serverPn * serverPs < total) : (list.length >= serverPs)
    );
    return {
      items: out,
      total: total,
      page: serverPn,
      pageSize: serverPs,
      hasMore: hasMore,
      ok: true
    };
  }

  static async fetchBangumiFollows(mid: number, type: number = 1, page: number = 1): Promise<VideoCardItem[]> {
    const res: BangumiFollowPageResult = await BiliFavoriteApi.fetchBangumiFollowsPage(mid, type, page, 30);
    return res.items;
  }

  /** 删除单条云端观看历史（支持 archive / live / pgc 等业务类型） */
  static async deleteHistoryItem(oid: number, business: string = 'archive'): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || oid <= 0) {
      return false;
    }
    const biz: string = business !== '' ? business : 'archive';
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v2/history/delete',
      { 'kid': biz + '_' + String(oid), 'csrf': csrf }
    );
    return res.ok;
  }

  /** 清空云端观看历史 */
  static async clearHistory(): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v2/history/clear',
      { 'csrf': csrf }
    );
    return res.ok;
  }

  private static favSpaceWriteHeaders(): Record<string, string> {
    const mid: number = BiliHttp.cookieMid();
    return {
      'origin': 'https://space.bilibili.com',
      'referer': mid > 0 ? ('https://space.bilibili.com/' + String(mid) + '/favlist') : 'https://space.bilibili.com/'
    };
  }

  /** 新建收藏夹（对齐 PiliPlus 收藏夹管理） */
  static async createFavFolder(title: string, intro: string = '', isPrivate: boolean = false): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    const clean: string = title.trim();
    if (csrf === '' || clean === '') {
      return false;
    }
    await BiliHttp.ensureBuvid();
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + API_PATH_FAV_FOLDER_ADD,
      {
        'title': clean,
        'intro': intro.trim(),
        'privacy': isPrivate ? '1' : '0',
        'csrf': csrf
      },
      undefined,
      BiliFavoriteApi.favSpaceWriteHeaders()
    );
    return res.ok;
  }

  /** 删除自建收藏夹（返回详细结果与中文失败提示，支持幂等与短时防回弹抑制） */
  static async deleteFavFolderDetailed(mediaId: number): Promise<FavFolderActionResult> {
    if (!BiliHttp.hasLoginCookie()) {
      return { ok: false, code: -101, alreadyDeleted: false, message: '请先登录 B 站账号后再操作' };
    }
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return { ok: false, code: -111, alreadyDeleted: false, message: '登录校验失效，请重新登录' };
    }
    const cleanId: number = Number.isFinite(mediaId) ? Math.floor(mediaId) : 0;
    if (cleanId <= 0) {
      return { ok: false, code: -400, alreadyDeleted: false, message: '无效的收藏夹 ID' };
    }
    await BiliHttp.ensureBuvid();
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + API_PATH_FAV_FOLDER_DEL,
      {
        'media_ids': String(cleanId),
        'platform': 'web',
        'csrf': csrf
      },
      undefined,
      BiliFavoriteApi.favSpaceWriteHeaders()
    );
    const idempotent: boolean = !res.ok && isFavFolderDeleteIdempotent(res.code, res.message);
    if (res.ok || idempotent) {
      sharedDeletedFavFolderGuard.markDeleted(BiliHttp.authIdentityTag(), cleanId);
      AppStorage.setOrCreate(StorageKeys.MINE_ASSETS_TICK, Date.now());
      return {
        ok: true,
        code: res.ok ? 0 : res.code,
        alreadyDeleted: idempotent,
        message: ''
      };
    }
    const errMsg: string = mapFavFolderDeleteErrorMessage(res.code, res.statusCode, res.message);
    DiagLog.record('FAV', 'deleteFavFolder fail id=' + String(cleanId) +
      ' code=' + String(res.code) + ' http=' + String(res.statusCode) + ' msg=' + errMsg);
    return {
      ok: false,
      code: res.code,
      alreadyDeleted: false,
      message: errMsg
    };
  }

  /** 删除收藏夹（布尔返回值兼容包装） */
  static async deleteFavFolder(mediaId: number): Promise<boolean> {
    const res: FavFolderActionResult = await BiliFavoriteApi.deleteFavFolderDetailed(mediaId);
    return res.ok;
  }

  /** 从收藏夹移除视频 */
  static async removeFavResource(mediaId: number, aid: number): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || mediaId <= 0 || aid <= 0) {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v3/fav/resource/batch-del',
      { 'media_id': String(mediaId), 'resources': String(aid) + ':2', 'csrf': csrf }
    );
    return res.ok;
  }

  /** 编辑收藏夹名称、简介与私密状态 */
  static async editFavFolder(mediaId: number, title: string, intro: string, isPrivate: boolean): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    const clean: string = title.trim();
    if (csrf === '' || mediaId <= 0 || clean === '') {
      return false;
    }
    await BiliHttp.ensureBuvid();
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + API_PATH_FAV_FOLDER_EDIT,
      {
        'media_id': String(mediaId),
        'title': clean,
        'intro': intro.trim(),
        'privacy': isPrivate ? '1' : '0',
        'csrf': csrf
      },
      undefined,
      BiliFavoriteApi.favSpaceWriteHeaders()
    );
    return res.ok;
  }

  /** 批量移除收藏夹内的视频 */
  static async batchDeleteFavResources(mediaId: number, aids: number[]): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || mediaId <= 0 || aids.length === 0) {
      return false;
    }
    const parts: string[] = [];
    for (let i = 0; i < aids.length; i++) {
      parts.push(String(aids[i]) + ':2');
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v3/fav/resource/batch-del',
      { 'media_id': String(mediaId), 'resources': parts.join(','), 'csrf': csrf }
    );
    return res.ok;
  }

  /** 批量移动或复制视频到另一个收藏夹 */
  static async batchMoveFavResources(
    srcMediaId: number,
    tarMediaId: number,
    aids: number[],
    copyOnly: boolean = false
  ): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    const mid: number = BiliHttp.cookieMid();
    if (csrf === '' || srcMediaId <= 0 || tarMediaId <= 0 || aids.length === 0) {
      return false;
    }
    const parts: string[] = [];
    for (let i = 0; i < aids.length; i++) {
      parts.push(String(aids[i]) + ':2');
    }
    const path: string = copyOnly ? '/x/v3/fav/resource/copy' : '/x/v3/fav/resource/move';
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + path,
      {
        'src_media_id': String(srcMediaId),
        'tar_media_id': String(tarMediaId),
        'mid': String(mid),
        'resources': parts.join(','),
        'platform': 'web',
        'csrf': csrf
      }
    );
    return res.ok;
  }

  /**
   * 拉取用户订阅的视频合集（type=21）与收藏的他人收藏夹（/x/v3/fav/folder/collected/list，platform=web）。
   * 同步把有效的 UGC 合集 ID 写入 sharedSeasonSubscribeCache 以便跨页即时命中已订阅态。
   */
  static async fetchCollectedFoldersPage(
    mid: number,
    page: number = 1,
    pageSize: number = 20
  ): Promise<CollectedFoldersPageResult> {
    const cleanMid: number = Math.floor(mid);
    const cleanPage: number = Math.max(1, Math.floor(page));
    const cleanPs: number = Math.min(40, Math.max(1, Math.floor(pageSize)));
    if (!Number.isFinite(cleanMid) || cleanMid <= 0) {
      return {
        items: [],
        total: 0,
        page: cleanPage,
        pageSize: cleanPs,
        hasMore: false,
        ok: false,
        message: '登录态缺少用户 ID，请重新登录'
      };
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + API_PATH_COLLECTED_LIST,
      {
        'up_mid': String(cleanMid),
        'pn': String(cleanPage),
        'ps': String(cleanPs),
        'platform': 'web'
      },
      {
        'referer': 'https://space.bilibili.com/' + String(cleanMid) + '/favlist'
      }
    );
    if (!res.ok || res.raw === null) {
      const msg: string = res.code === -101
        ? '登录状态已过期，请重新登录'
        : (res.message !== '' ? res.message : '订阅列表加载失败，请稍后重试');
      return {
        items: [],
        total: 0,
        page: cleanPage,
        pageSize: cleanPs,
        hasMore: false,
        ok: false,
        message: msg
      };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null) {
      return {
        items: [],
        total: 0,
        page: cleanPage,
        pageSize: cleanPs,
        hasMore: false,
        ok: true,
        message: ''
      };
    }
    const total: number = Math.max(0, Math.floor(asNum(data['count'], 0)));
    const hasMoreFlag: boolean = data['has_more'] === true;
    const rawList = data['list'];
    const out: CollectedFolderItem[] = [];
    const myMid: number = BiliHttp.cookieMid();
    if (Array.isArray(rawList)) {
      for (let i = 0; i < rawList.length; i++) {
        const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
        if (obj === null) {
          continue;
        }
        const id: number = Math.floor(asNum(obj['id'], 0));
        if (id <= 0) {
          continue;
        }
        const upper: Record<string, Object> | null = asObj(obj['upper']);
        const cntInfo: Record<string, Object> | null = asObj(obj['cnt_info']);
        const upperMid: number = upper !== null && asNum(upper['mid']) > 0 ? Math.floor(asNum(upper['mid'])) : 0;
        const ownerMid: number = upperMid > 0 ? upperMid : Math.floor(asNum(obj['mid'], 0));
        const itemType: number = Math.floor(asNum(obj['type'], 0));
        const isSeason: boolean = isCollectedUgcSeasonType(itemType);
        const stateVal: number = Math.floor(asNum(obj['state'], 0));
        const isInvalid: boolean = stateVal === 1;
        const titleRaw: string = asStr(obj['title']).trim();
        const viewCnt: number = asNum(obj['view_count'], cntInfo !== null ? asNum(cntInfo['play'], 0) : 0);
        const item: CollectedFolderItem = {
          id: id,
          fid: Math.floor(asNum(obj['fid'], 0)),
          mid: ownerMid,
          title: titleRaw !== '' ? titleRaw : (isSeason ? ('视频合集 #' + String(id)) : ('收藏夹 #' + String(id))),
          cover: Format.imgUrl(asStr(obj['cover']), 480),
          intro: asStr(obj['intro']).trim(),
          mediaCount: Math.max(0, Math.floor(asNum(obj['media_count'], 0))),
          upperName: upper !== null ? asStr(upper['name']).trim() : '',
          upperFace: upper !== null ? Format.imgUrl(asStr(upper['face']), 100) : '',
          type: itemType,
          isSeason: isSeason,
          isInvalid: isInvalid,
          viewCount: Math.max(0, Math.floor(viewCnt)),
          ctime: asNum(obj['ctime'], 0),
          mtime: asNum(obj['mtime'], 0)
        };
        out.push(item);
        if (isSeason && !isInvalid && myMid > 0 && myMid === cleanMid) {
          sharedSeasonSubscribeCache.rememberServerState(myMid, id, true);
        }
      }
    }
    const rawCount: number = Array.isArray(rawList) ? rawList.length : 0;
    const hasMore: boolean = computeCollectedListHasMore(
      cleanPage,
      cleanPs,
      rawCount,
      (cleanPage - 1) * cleanPs + out.length,
      total,
      hasMoreFlag
    );
    return {
      items: out,
      total: total > 0 ? Math.max(total, out.length) : out.length,
      page: cleanPage,
      pageSize: cleanPs,
      hasMore: hasMore,
      ok: true,
      message: ''
    };
  }

  /** 兜底扫描当前账号已订阅列表判断是否订阅了某 UGC 合集（仅当空合集或 relation 缺省时调用，最多扫描 5 页） */
  static async checkSeasonSubscribedInCollectedList(
    mid: number,
    seasonId: number,
    maxPages: number = 5
  ): Promise<boolean | null> {
    const cleanMid: number = Math.floor(mid);
    const cleanSid: number = Math.floor(seasonId);
    if (cleanMid <= 0 || cleanSid <= 0) {
      return null;
    }
    const cap: number = Math.max(1, Math.min(8, Math.floor(maxPages)));
    for (let pn = 1; pn <= cap; pn++) {
      const pageRes: CollectedFoldersPageResult = await BiliFavoriteApi.fetchCollectedFoldersPage(cleanMid, pn, 40);
      if (!pageRes.ok) {
        return null;
      }
      for (let i = 0; i < pageRes.items.length; i++) {
        const it: CollectedFolderItem = pageRes.items[i];
        if (it.isSeason && it.id === cleanSid) {
          return true;
        }
      }
      if (!pageRes.hasMore) {
        return false;
      }
    }
    return null;
  }

  /** 取消订阅他人收藏夹（普通播单 /x/v3/fav/folder/unfav） */
  static async unfavCollectedFolder(mediaId: number): Promise<boolean> {
    const res: SeasonSubscribeResult = await BiliFavoriteApi.setCollectedFolderSubscribedDetailed(mediaId, false, 0);
    return res.ok;
  }

  /**
   * 拉取指定已订阅 UGC 视频合集内的全部稿件（/x/space/fav/season/list）。
   * 兼容服务端在 pn=1 一次性返回完整合集的行为。
   */
  static async fetchFavSeasonVideosPage(
    seasonId: number,
    page: number = 1,
    pageSize: number = 20
  ): Promise<FavSeasonDetailPageResult> {
    const cleanSid: number = Math.floor(seasonId);
    const cleanPage: number = Math.max(1, Math.floor(page));
    const cleanPs: number = Math.max(10, Math.min(40, Math.floor(pageSize)));
    if (!Number.isFinite(cleanSid) || cleanSid <= 0) {
      return {
        items: [],
        totalCount: 0,
        title: '',
        cover: '',
        intro: '',
        upperMid: 0,
        upperName: '',
        hasMore: false,
        rawCount: 0,
        ok: false,
        message: '无效的合集 ID'
      };
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + API_PATH_FAV_SEASON_LIST,
      {
        'season_id': String(cleanSid),
        'pn': String(cleanPage),
        'ps': String(cleanPs)
      },
      {
        'referer': 'https://space.bilibili.com/'
      }
    );
    if (!res.ok || res.raw === null) {
      return {
        items: [],
        totalCount: 0,
        title: '',
        cover: '',
        intro: '',
        upperMid: 0,
        upperName: '',
        hasMore: false,
        rawCount: 0,
        ok: false,
        message: res.message !== '' ? res.message : '加载合集视频失败，请稍后重试'
      };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null) {
      return {
        items: [],
        totalCount: 0,
        title: '',
        cover: '',
        intro: '',
        upperMid: 0,
        upperName: '',
        hasMore: false,
        rawCount: 0,
        ok: true,
        message: ''
      };
    }
    const info: Record<string, Object> | null = asObj(data['info']);
    const infoUpper: Record<string, Object> | null = info !== null ? asObj(info['upper']) : null;
    const totalCount: number = info !== null ? Math.max(0, Math.floor(asNum(info['media_count'], 0))) : 0;
    const infoTitle: string = info !== null ? asStr(info['title']) : '';
    const infoCover: string = info !== null && asStr(info['cover']) !== '' ? Format.imgUrl(asStr(info['cover']), 480) : '';
    const infoIntro: string = info !== null ? asStr(info['intro']) : '';
    const infoUpperMid: number = infoUpper !== null ? Math.floor(asNum(infoUpper['mid'], 0)) : 0;
    const infoUpperName: string = infoUpper !== null ? asStr(infoUpper['name']) : '';
    const infoUpperFace: string = infoUpper !== null && asStr(infoUpper['face']) !== ''
      ? Format.imgUrl(asStr(infoUpper['face']), 100)
      : '';
    const hasMoreFlag: boolean = data['has_more'] === true;
    const medias = data['medias'];
    const rawCount: number = Array.isArray(medias) ? medias.length : 0;
    const out: VideoCardItem[] = [];
    if (Array.isArray(medias)) {
      for (let i = 0; i < medias.length; i++) {
        const obj: Record<string, Object> | null = asObj(medias[i] as Object);
        if (obj === null) {
          continue;
        }
        const bvid: string = asStr(obj['bvid']) !== '' ? asStr(obj['bvid']) : asStr(obj['bv_id']);
        const aid: number = Math.floor(asNum(obj['id'], asNum(obj['aid'], 0)));
        if (bvid === '' && aid <= 0) {
          continue;
        }
        const upper: Record<string, Object> | null = asObj(obj['upper']);
        const cntInfo: Record<string, Object> | null = asObj(obj['cnt_info']);
        const ugc: Record<string, Object> | null = asObj(obj['ugc']);
        const cid: number = ugc !== null ? asNum(ugc['first_cid']) : asNum(obj['cid']);
        const rawCharge: boolean = ChargeContentLabel.detectFromRaw(obj);
        if (bvid !== '' && rawCharge) {
          ChargeContentLabel.rememberVideoCharge(bvid, true);
        }
        const isCharge: boolean = rawCharge || (bvid !== '' && ChargeContentLabel.getCachedVideoCharge(bvid));
        const itemOwnerName: string = upper !== null && asStr(upper['name']) !== '' ? asStr(upper['name']) : infoUpperName;
        const itemOwnerMid: number = upper !== null && asNum(upper['mid']) > 0 ? asNum(upper['mid']) : infoUpperMid;
        const itemOwnerFace: string = upper !== null && asStr(upper['face']) !== ''
          ? Format.imgUrl(asStr(upper['face']), 100)
          : infoUpperFace;
        out.push({
          id: 'sub_s_' + String(cleanSid) + '_' + (bvid !== '' ? bvid : String(aid)) + '_p' + String(cleanPage) + '_' + String(i),
          bvid: bvid,
          aid: aid,
          cid: cid,
          title: asStr(obj['title']),
          cover: Format.imgUrl(asStr(obj['cover']), 480),
          ownerName: itemOwnerName,
          ownerMid: itemOwnerMid,
          ownerFace: itemOwnerFace,
          viewCount: cntInfo !== null ? asNum(cntInfo['play']) : 0,
          danmakuCount: cntInfo !== null ? asNum(cntInfo['danmaku']) : 0,
          likeCount: 0,
          duration: asNum(obj['duration']),
          pubdate: asNum(obj['pubtime'], asNum(obj['ctime'], 0)),
          tname: '',
          badgeText: asNum(obj['attr'], 0) === 9 ? '已失效' : '',
          isLive: false,
          roomId: 0,
          progressSec: 0,
          isChargeOnly: isCharge ? true : undefined
        });
      }
    }
    return {
      items: out,
      totalCount: totalCount,
      title: infoTitle,
      cover: infoCover,
      intro: infoIntro,
      upperMid: infoUpperMid,
      upperName: infoUpperName,
      hasMore: hasMoreFlag,
      rawCount: rawCount,
      ok: true,
      message: ''
    };
  }

  /** 收藏 / 取消收藏他人的普通收藏夹（/x/v3/fav/folder/fav 与 /x/v3/fav/folder/unfav） */
  static async setCollectedFolderSubscribedDetailed(
    mediaId: number,
    subscribe: boolean,
    upMid: number = 0
  ): Promise<SeasonSubscribeResult> {
    if (!BiliHttp.hasLoginCookie()) {
      return {
        ok: false,
        code: -101,
        subscribed: !subscribe,
        alreadySynced: false,
        message: '请先登录 B 站账号后再操作'
      };
    }
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return {
        ok: false,
        code: -111,
        subscribed: !subscribe,
        alreadySynced: false,
        message: '登录校验失效，请重新登录'
      };
    }
    const cleanId: number = Math.floor(mediaId);
    if (!Number.isFinite(cleanId) || cleanId <= 0) {
      return {
        ok: false,
        code: -400,
        subscribed: !subscribe,
        alreadySynced: false,
        message: '无效的收藏夹 ID'
      };
    }
    await BiliHttp.ensureBuvid();
    const form: Record<string, string> = {
      'media_id': String(cleanId),
      'platform': 'web',
      'csrf': csrf
    };
    const cleanUp: number = Math.floor(upMid);
    if (subscribe && cleanUp > 0) {
      form['up_mid'] = String(cleanUp);
    }
    const path: string = subscribe ? API_PATH_FOLDER_FAV : API_PATH_FOLDER_UNFAV;
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + path,
      form,
      undefined,
      {
        'origin': 'https://space.bilibili.com',
        'referer': 'https://space.bilibili.com/'
      }
    );
    const idempotent: boolean = !res.ok && isSeasonSubscribeIdempotentSuccess(subscribe, res.code, res.message);
    if (res.ok || idempotent) {
      const payload: string = encodeCollectedFavChange(cleanId, subscribe, COLLECTED_FOLDER_TYPE);
      if (payload !== '') {
        AppStorage.setOrCreate(StorageKeys.SEASON_FAV_LAST_CHANGE, payload);
        AppStorage.setOrCreate(StorageKeys.SEASON_FAV_TICK, Date.now());
      }
      return {
        ok: true,
        code: res.ok ? 0 : res.code,
        subscribed: subscribe,
        alreadySynced: idempotent,
        message: ''
      };
    }
    const errMsg: string = mapSeasonSubscribeErrorMessage(res.code, res.statusCode, res.message, subscribe);
    DiagLog.record('FAV', 'setCollectedFolderSub fail id=' + String(cleanId) + ' sub=' + (subscribe ? '1' : '0') +
      ' code=' + String(res.code) + ' msg=' + errMsg);
    return {
      ok: false,
      code: res.code,
      subscribed: !subscribe,
      alreadySynced: false,
      message: errMsg
    };
  }
}
