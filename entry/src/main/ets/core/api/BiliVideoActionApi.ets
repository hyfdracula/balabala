import { DiagLog } from '../../common/DiagLog';
import { StorageKeys } from '../../common/StorageKeys';
import { AiOutlinePart, AiOutlinePoint, AiSummaryItem } from '../../common/Types';
import { BILI_API_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import { avToBv, bvToAv, md5Hex } from '../net/Md5';
import { PrefsStore } from '../storage/PrefsStore';
import { WatchProgressSync } from '../storage/WatchProgressSync';
import {
  sanitizeHistoryReportProgress,
  shouldSkipHeartbeatFallbackAfterReportError
} from '../../feature/home/HomeRcmdQualityRules';
import { BiliAuthApi } from './BiliAuthApi';
import { BiliFeedApi } from './BiliFeedApi';
import {
  BILI_APP_KEY,
  BILI_APP_SEC,
  VIDEO_APP_UA,
  asNum,
  asObj,
  asStr
} from './BiliApiJson';
import {
  API_PATH_SEASON_FAV,
  API_PATH_SEASON_UNFAV,
  SeasonFavParseResult,
  SeasonSubscribeResult,
  isSeasonSubscribeIdempotentSuccess,
  mapSeasonSubscribeErrorMessage,
  parseSeasonFavFromRelation,
  sharedSeasonSubscribeCache
} from './SeasonSubscribeHelper';
import {
  API_PATH_WATCH_LATER_ADD,
  API_PATH_WATCH_LATER_DEL_LEGACY,
  API_PATH_WATCH_LATER_DELS,
  WatchLaterActionResult,
  isWatchLaterIdempotentSuccess,
  mapWatchLaterErrorMessage,
  sharedWatchLaterStore
} from './WatchLaterStateHelper';

export { SeasonSubscribeResult } from './SeasonSubscribeHelper';
export { WatchLaterActionResult } from './WatchLaterStateHelper';

export interface DealFavoriteResult {
  ok: boolean;
  code: number;
  message: string;
}

export interface VideoRelationState {
  like: boolean;
  coin: number;
  favorite: boolean;
  dislike: boolean;
  attention?: boolean;
  hasAttention?: boolean;
  seasonFav?: boolean;
  hasSeasonFav?: boolean;
}

export interface VideoActionResult {
  ok: boolean;
  code: number;
  message: string;
  liked?: boolean;
  alreadySynced?: boolean;
  usedFallback?: string;
}

export class BiliVideoActionApi {
  private static buildWebVideoHeaders(bvid: string): Record<string, string> {
    const cleanBv: string = bvid.trim();
    return {
      'origin': 'https://www.bilibili.com',
      'referer': cleanBv !== '' ? ('https://www.bilibili.com/video/' + cleanBv + '/') : 'https://www.bilibili.com/'
    };
  }

  private static resolveVideoAid(bvid: string, aid: number = 0): number {
    const cleanAid: number = Math.floor(aid);
    if (Number.isFinite(cleanAid) && cleanAid > 0) {
      return cleanAid;
    }
    const cleanBv: string = bvid.trim();
    if (cleanBv !== '') {
      const av: number = bvToAv(cleanBv);
      if (Number.isFinite(av) && av > 0) {
        return Math.floor(av);
      }
    }
    return 0;
  }

  private static signAppVideoParams(params: Record<string, string>): Record<string, string> {
    const out: Record<string, string> = {};
    const ks: string[] = Object.keys(params);
    for (let i = 0; i < ks.length; i++) {
      out[ks[i]] = params[ks[i]];
    }
    out['appkey'] = BILI_APP_KEY;
    out['build'] = '8430300';
    out['device'] = 'android';
    out['mobi_app'] = 'android';
    out['platform'] = 'android';
    out['ts'] = String(Math.floor(Date.now() / 1000));
    const sorted: string[] = Object.keys(out).sort();
    const parts: string[] = [];
    for (let i = 0; i < sorted.length; i++) {
      const k: string = sorted[i];
      parts.push(encodeURIComponent(k) + '=' + encodeURIComponent(out[k]));
    }
    out['sign'] = md5Hex(parts.join('&') + BILI_APP_SEC);
    return out;
  }

  private static buildAppVideoHeaders(accessKey: string, mid: number): Record<string, string> {
    const headers: Record<string, string> = {
      '__no_cookie__': '1',
      'user-agent': VIDEO_APP_UA,
      'buvid': BiliHttp.appBuvid(),
      'env': 'prod',
      'app-key': 'android64',
      'x-bili-aurora-zone': 'sh001'
    };
    if (accessKey !== '' && mid > 0) {
      headers['x-bili-mid'] = String(Math.floor(mid));
      const eid: string = BiliHttp.auroraEid(mid);
      if (eid !== '') {
        headers['x-bili-aurora-eid'] = eid;
      }
    }
    return headers;
  }

  private static delayActionMs(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
  }

  private static isTransientActionFailure(res: HttpJsonResult): boolean {
    return res.statusCode === 0 || res.statusCode >= 500;
  }

  private static mapActionErrorMessage(res: HttpJsonResult | null, actionLabel: string): string {
    if (res === null) {
      return actionLabel + '失败，请稍后重试';
    }
    if (res.code === -101) {
      return '登录状态已过期，请重新登录';
    }
    if (res.code === -111) {
      return '登录校验失效，请重新登录';
    }
    if (res.code === -352 || res.code === -412 || res.statusCode === 412) {
      return actionLabel + '触发风控校验，请稍后重试';
    }
    if (res.code === -509) {
      return '操作太频繁，请稍后再试';
    }
    if (res.code === 10003) {
      return '当前稿件不存在或暂不可操作';
    }
    if (res.code === 34005) {
      return '该视频已投满硬币';
    }
    if (res.code === -104) {
      return '硬币余额不足';
    }
    if (res.code === 34004) {
      return '投币间隔太短，请稍后再试';
    }
    if (res.code === 65006) {
      return '你已赞过该视频';
    }
    if (res.code === 65004) {
      return '尚未点赞该视频';
    }
    if (res.statusCode === 0) {
      return '网络异常，请检查网络后重试';
    }
    return res.message !== '' ? res.message : (actionLabel + '失败，请稍后重试');
  }

  /** 查询当前登录账号对指定视频的赞/币/藏/踩实时关系态，避免本地初始 false 与服务端脱节撞 65006 */
  static async fetchVideoRelation(bvid: string, aid: number = 0): Promise<VideoRelationState | null> {
    if (!BiliHttp.hasLoginCookie()) {
      return null;
    }
    const cleanBv: string = bvid.trim();
    const cleanAid: number = BiliVideoActionApi.resolveVideoAid(cleanBv, aid);
    if (cleanBv === '' && cleanAid <= 0) {
      return null;
    }
    await BiliHttp.ensureBuvid();
    const params: Record<string, string> = {};
    if (cleanBv !== '') {
      params['bvid'] = cleanBv;
    }
    if (cleanAid > 0) {
      params['aid'] = String(cleanAid);
    }
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/web-interface/archive/relation',
      params,
      BiliVideoActionApi.buildWebVideoHeaders(cleanBv)
    );
    if (!res.ok || res.raw === null) {
      return null;
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null) {
      return null;
    }
    const hasAttention: boolean = data['attention'] !== undefined && data['attention'] !== null;
    const seasonFavParsed: SeasonFavParseResult = parseSeasonFavFromRelation(data);
    return {
      like: data['like'] === true || asNum(data['like']) === 1,
      coin: Math.max(0, Math.floor(asNum(data['coin']))),
      favorite: data['favorite'] === true || asNum(data['favorite']) === 1,
      dislike: data['dislike'] === true || asNum(data['dislike']) === 1,
      attention: data['attention'] === true || asNum(data['attention']) === 1,
      hasAttention: hasAttention,
      seasonFav: seasonFavParsed.subscribed,
      hasSeasonFav: seasonFavParsed.known
    };
  }

  /** App 端视频点赞兜底（/x/v2/view/like：like=0 为点赞、like=1 为取消赞），仅在 Web 触发风控或缺少 csrf 时自动启用 */
  private static async tryAppLikeVideo(aid: number, like: boolean): Promise<HttpJsonResult | null> {
    if (aid <= 0 || !BiliHttp.hasLoginCookie()) {
      return null;
    }
    const accessKey: string = await BiliAuthApi.ensureAppAccessKey();
    if (accessKey === '') {
      return null;
    }
    const mid: number = await BiliAuthApi.resolveLoggedInMid();
    const form: Record<string, string> = BiliVideoActionApi.signAppVideoParams({
      'access_key': accessKey,
      'aid': String(aid),
      'like': like ? '0' : '1',
      'dislike': '0'
    });
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      'https://app.bilibili.com/x/v2/view/like',
      form,
      undefined,
      BiliVideoActionApi.buildAppVideoHeaders(accessKey, mid)
    );
    if (res.code === -101 || res.code === -2) {
      BiliAuthApi.invalidateAppAccessKey('view_like_' + String(res.code));
    }
    return res;
  }

  /** 视频点赞 / 取消点赞（Web 优先 + 反风控头 + 65006/65004 幂等自愈 + Web 风控/缺 csrf 自动回退 App 端） */
  static async likeVideoDetailed(bvid: string, like: boolean, aid: number = 0): Promise<VideoActionResult> {
    if (!BiliHttp.hasLoginCookie()) {
      return { ok: false, code: -101, message: '请先登录 B 站账号后再点赞' };
    }
    const cleanBv: string = bvid.trim();
    const cleanAid: number = BiliVideoActionApi.resolveVideoAid(cleanBv, aid);
    if (cleanBv === '' && cleanAid <= 0) {
      return { ok: false, code: -400, message: '未能解析视频 ID，暂无法点赞' };
    }
    await BiliHttp.ensureBuvid();
    const csrf: string = BiliHttp.csrfToken();
    const webHeaders: Record<string, string> = BiliVideoActionApi.buildWebVideoHeaders(cleanBv);

    let webRes: HttpJsonResult | null = null;
    if (csrf !== '') {
      const form: Record<string, string> = {
        'like': like ? '1' : '2',
        'csrf': csrf
      };
      if (cleanBv !== '') {
        form['bvid'] = cleanBv;
      } else {
        form['aid'] = String(cleanAid);
      }
      webRes = await BiliHttp.postFormJson(
        BILI_API_BASE + '/x/web-interface/archive/like',
        form,
        undefined,
        webHeaders
      );
      if (!webRes.ok && BiliVideoActionApi.isTransientActionFailure(webRes)) {
        await BiliVideoActionApi.delayActionMs(250);
        await BiliHttp.ensureBuvid();
        webRes = await BiliHttp.postFormJson(
          BILI_API_BASE + '/x/web-interface/archive/like',
          form,
          undefined,
          webHeaders
        );
      }
      if (webRes.ok) {
        return { ok: true, code: 0, message: '', liked: like, alreadySynced: false };
      }
      if ((webRes.code === 65006 && like) || (webRes.code === 65004 && !like)) {
        DiagLog.record('LIKE', 'web_idempotent aid=' + String(cleanAid) + ' like=' + (like ? '1' : '0') + ' code=' + String(webRes.code));
        return { ok: true, code: webRes.code, message: '', liked: like, alreadySynced: true };
      }
    }

    const shouldTryApp: boolean = cleanAid > 0 && (
      csrf === '' ||
      webRes === null ||
      webRes.code === -352 ||
      webRes.code === -412 ||
      webRes.statusCode === 412 ||
      webRes.code === -111
    );
    let appRes: HttpJsonResult | null = null;
    if (shouldTryApp) {
      appRes = await BiliVideoActionApi.tryAppLikeVideo(cleanAid, like);
      if (appRes !== null) {
        if (appRes.ok) {
          DiagLog.record('LIKE', 'app_fallback_ok aid=' + String(cleanAid) + ' like=' + (like ? '1' : '0') +
            ' webCode=' + String(webRes !== null ? webRes.code : -111));
          return { ok: true, code: 0, message: '', liked: like, alreadySynced: false, usedFallback: 'app' };
        }
        if ((appRes.code === 65006 && like) || (appRes.code === 65004 && !like)) {
          DiagLog.record('LIKE', 'app_fallback_idempotent aid=' + String(cleanAid) + ' like=' + (like ? '1' : '0') +
            ' code=' + String(appRes.code));
          return { ok: true, code: appRes.code, message: '', liked: like, alreadySynced: true, usedFallback: 'app' };
        }
        DiagLog.record('LIKE', 'app_fallback_fail aid=' + String(cleanAid) + ' http=' + String(appRes.statusCode) +
          ' code=' + String(appRes.code));
      }
    }

    if (csrf === '' && appRes === null) {
      DiagLog.record('LIKE', 'like_fail_no_csrf aid=' + String(cleanAid));
      return { ok: false, code: -111, message: '登录校验缺失，请重新登录' };
    }
    const finalRes: HttpJsonResult | null = webRes !== null ? webRes : appRes;
    const errMsg: string = BiliVideoActionApi.mapActionErrorMessage(finalRes, '点赞');
    DiagLog.record('LIKE', 'like_fail aid=' + String(cleanAid) + ' like=' + (like ? '1' : '0') +
      ' http=' + String(finalRes !== null ? finalRes.statusCode : 0) +
      ' code=' + String(finalRes !== null ? finalRes.code : -1) + ' msg=' + errMsg);
    return {
      ok: false,
      code: finalRes !== null ? finalRes.code : -1,
      message: errMsg
    };
  }

  static async likeVideo(bvid: string, like: boolean, aid: number = 0): Promise<boolean> {
    const res: VideoActionResult = await BiliVideoActionApi.likeVideoDetailed(bvid, like, aid);
    return res.ok;
  }

  /** 视频投币（补齐 buvid3/Origin/Referer 并透出精准分码提示，支持 1/2 币与是否同时点赞） */
  static async coinVideoDetailed(
    bvid: string,
    multiply: number = 1,
    aid: number = 0,
    selectLike: boolean = true
  ): Promise<VideoActionResult> {
    if (!BiliHttp.hasLoginCookie()) {
      return { ok: false, code: -101, message: '请先登录 B 站账号后再投币' };
    }
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return { ok: false, code: -111, message: '登录校验失效，请重新登录' };
    }
    const cleanBv: string = bvid.trim();
    const cleanAid: number = BiliVideoActionApi.resolveVideoAid(cleanBv, aid);
    if (cleanBv === '' && cleanAid <= 0) {
      return { ok: false, code: -400, message: '未能解析视频 ID，暂无法投币' };
    }
    const safeMultiply: number = multiply >= 2 ? 2 : 1;
    await BiliHttp.ensureBuvid();
    const form: Record<string, string> = {
      'multiply': String(safeMultiply),
      'select_like': selectLike ? '1' : '0',
      'csrf': csrf
    };
    if (cleanBv !== '') {
      form['bvid'] = cleanBv;
    } else {
      form['aid'] = String(cleanAid);
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/web-interface/coin/add',
      form,
      undefined,
      BiliVideoActionApi.buildWebVideoHeaders(cleanBv)
    );
    if (res.ok) {
      return { ok: true, code: 0, message: '' };
    }
    const errMsg: string = BiliVideoActionApi.mapActionErrorMessage(res, '投币');
    DiagLog.record('COIN', 'coin_fail aid=' + String(cleanAid) + ' http=' + String(res.statusCode) +
      ' code=' + String(res.code) + ' msg=' + errMsg);
    return { ok: false, code: res.code, message: errMsg };
  }

  static async coinVideo(bvid: string, multiply: number = 1, aid: number = 0): Promise<boolean> {
    const res: VideoActionResult = await BiliVideoActionApi.coinVideoDetailed(bvid, multiply, aid);
    return res.ok;
  }

  /** 视频一键三连（补齐 buvid3/Origin/Referer 并透出精准分码提示） */
  static async tripleVideoDetailed(bvid: string, aid: number = 0): Promise<VideoActionResult> {
    if (!BiliHttp.hasLoginCookie()) {
      return { ok: false, code: -101, message: '请先登录 B 站账号后再一键三连' };
    }
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return { ok: false, code: -111, message: '登录校验失效，请重新登录' };
    }
    const cleanBv: string = bvid.trim();
    const cleanAid: number = BiliVideoActionApi.resolveVideoAid(cleanBv, aid);
    if (cleanBv === '' && cleanAid <= 0) {
      return { ok: false, code: -400, message: '未能解析视频 ID，暂无法三连' };
    }
    await BiliHttp.ensureBuvid();
    const form: Record<string, string> = { 'csrf': csrf };
    if (cleanBv !== '') {
      form['bvid'] = cleanBv;
    } else {
      form['aid'] = String(cleanAid);
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/web-interface/archive/like/triple',
      form,
      undefined,
      BiliVideoActionApi.buildWebVideoHeaders(cleanBv)
    );
    if (res.ok) {
      return { ok: true, code: 0, message: '' };
    }
    const errMsg: string = BiliVideoActionApi.mapActionErrorMessage(res, '三连');
    DiagLog.record('TRIPLE', 'triple_fail aid=' + String(cleanAid) + ' http=' + String(res.statusCode) +
      ' code=' + String(res.code) + ' msg=' + errMsg);
    return { ok: false, code: res.code, message: errMsg };
  }

  static async tripleVideo(bvid: string, aid: number = 0): Promise<boolean> {
    const res: VideoActionResult = await BiliVideoActionApi.tripleVideoDetailed(bvid, aid);
    return res.ok;
  }

  /** 加入稍后再看（补齐 buvid3/Origin/Referer、瞬断重试与全站共享状态同步） */
  static async addWatchLaterDetailed(bvid: string, aid: number = 0): Promise<WatchLaterActionResult> {
    if (!BiliHttp.hasLoginCookie()) {
      return { ok: false, code: -101, added: false, alreadySynced: false, message: '请先登录 B 站账号后再加入稍后再看' };
    }
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return { ok: false, code: -111, added: false, alreadySynced: false, message: '登录校验失效，请重新登录' };
    }
    const cleanAid: number = BiliVideoActionApi.resolveVideoAid(bvid, aid);
    const cleanBv: string = bvid.trim() !== '' ? bvid.trim() : (cleanAid > 0 ? avToBv(cleanAid) : '');
    if (cleanBv === '' && cleanAid <= 0) {
      return { ok: false, code: -400, added: false, alreadySynced: false, message: '未能解析视频 ID，暂无法加入稍后再看' };
    }
    await BiliHttp.ensureBuvid();
    const form: Record<string, string> = { 'csrf': csrf };
    if (cleanBv !== '') {
      form['bvid'] = cleanBv;
    } else {
      form['aid'] = String(cleanAid);
    }
    const headers: Record<string, string> = BiliVideoActionApi.buildWebVideoHeaders(cleanBv);
    let res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + API_PATH_WATCH_LATER_ADD,
      form,
      undefined,
      headers
    );
    if (!res.ok && BiliVideoActionApi.isTransientActionFailure(res)) {
      await BiliVideoActionApi.delayActionMs(250);
      await BiliHttp.ensureBuvid();
      res = await BiliHttp.postFormJson(
        BILI_API_BASE + API_PATH_WATCH_LATER_ADD,
        form,
        undefined,
        headers
      );
    }
    if (res.ok || isWatchLaterIdempotentSuccess(true, res.code, res.message)) {
      sharedWatchLaterStore.rememberUserAction(BiliHttp.authIdentityTag(), cleanBv, cleanAid, true);
      AppStorage.setOrCreate(StorageKeys.WATCH_LATER_REV, Date.now());
      return {
        ok: true,
        code: res.code,
        added: true,
        alreadySynced: !res.ok,
        message: ''
      };
    }
    const errMsg: string = mapWatchLaterErrorMessage(res.code, res.statusCode, res.message, true);
    DiagLog.record('WATCH_LATER', 'add_fail bv=' + cleanBv + ' aid=' + String(cleanAid) +
      ' http=' + String(res.statusCode) + ' code=' + String(res.code) + ' msg=' + errMsg);
    return { ok: false, code: res.code, added: false, alreadySynced: false, message: errMsg };
  }

  /** 移出稍后再看（优先 /toview/v2/dels，异常回退 /toview/del，并同步全站共享状态） */
  static async removeWatchLaterDetailed(bvid: string, aid: number = 0): Promise<WatchLaterActionResult> {
    if (!BiliHttp.hasLoginCookie()) {
      return { ok: false, code: -101, added: true, alreadySynced: false, message: '请先登录 B 站账号后再操作' };
    }
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return { ok: false, code: -111, added: true, alreadySynced: false, message: '登录校验失效，请重新登录' };
    }
    const cleanAid: number = BiliVideoActionApi.resolveVideoAid(bvid, aid);
    const cleanBv: string = bvid.trim() !== '' ? bvid.trim() : (cleanAid > 0 ? avToBv(cleanAid) : '');
    if (cleanAid <= 0) {
      return { ok: false, code: -400, added: true, alreadySynced: false, message: '未能解析视频 ID，暂无法移出稍后再看' };
    }
    await BiliHttp.ensureBuvid();
    const headers: Record<string, string> = BiliVideoActionApi.buildWebVideoHeaders(cleanBv);
    let res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + API_PATH_WATCH_LATER_DELS,
      { 'csrf': csrf, 'resources': String(cleanAid) },
      undefined,
      headers
    );
    if (!res.ok && BiliVideoActionApi.isTransientActionFailure(res)) {
      await BiliVideoActionApi.delayActionMs(250);
      await BiliHttp.ensureBuvid();
      res = await BiliHttp.postFormJson(
        BILI_API_BASE + API_PATH_WATCH_LATER_DELS,
        { 'csrf': csrf, 'resources': String(cleanAid) },
        undefined,
        headers
      );
    }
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
      sharedWatchLaterStore.rememberUserAction(BiliHttp.authIdentityTag(), cleanBv, cleanAid, false);
      AppStorage.setOrCreate(StorageKeys.WATCH_LATER_REV, Date.now());
      return {
        ok: true,
        code: res.code,
        added: false,
        alreadySynced: !res.ok,
        message: ''
      };
    }
    const errMsg: string = mapWatchLaterErrorMessage(res.code, res.statusCode, res.message, false);
    DiagLog.record('WATCH_LATER', 'remove_fail bv=' + cleanBv + ' aid=' + String(cleanAid) +
      ' http=' + String(res.statusCode) + ' code=' + String(res.code) + ' msg=' + errMsg);
    return { ok: false, code: res.code, added: true, alreadySynced: false, message: errMsg };
  }

  static async addWatchLater(bvid: string, aid: number = 0): Promise<boolean> {
    const res: WatchLaterActionResult = await BiliVideoActionApi.addWatchLaterDetailed(bvid, aid);
    return res.ok;
  }

  static async favoriteVideo(aid: number, addMediaId: number, remove: boolean = false): Promise<boolean> {
    if (addMediaId <= 0) {
      return false;
    }
    return await BiliVideoActionApi.dealFavoriteFolders(
      aid,
      remove ? [] : [addMediaId],
      remove ? [addMediaId] : []
    );
  }

  /** 批量更新视频所在收藏夹（返回详细状态码与文案，对齐 B 站 Web 端表单字段并兼容 11201/11202 幂等态） */
  static async dealFavoriteFoldersDetailed(
    aid: number,
    addMediaIds: number[],
    delMediaIds: number[]
  ): Promise<DealFavoriteResult> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return { ok: false, code: -111, message: '登录校验失效，请重新登录' };
    }
    const cleanAid: number = Math.floor(aid);
    if (!Number.isFinite(cleanAid) || cleanAid <= 0) {
      return { ok: false, code: -400, message: '未能解析视频 ID，暂无法收藏' };
    }
    const cleanAdd: number[] = [];
    for (let i = 0; i < addMediaIds.length; i++) {
      const id: number = Math.floor(addMediaIds[i]);
      if (Number.isFinite(id) && id > 0 && cleanAdd.indexOf(id) < 0) {
        cleanAdd.push(id);
      }
    }
    const cleanDel: number[] = [];
    for (let i = 0; i < delMediaIds.length; i++) {
      const id: number = Math.floor(delMediaIds[i]);
      if (Number.isFinite(id) && id > 0 && cleanDel.indexOf(id) < 0 && cleanAdd.indexOf(id) < 0) {
        cleanDel.push(id);
      }
    }
    if (cleanAdd.length === 0 && cleanDel.length === 0) {
      return { ok: true, code: 0, message: '' };
    }
    const params: Record<string, string> = {
      'rid': String(cleanAid),
      'type': '2',
      'add_media_ids': cleanAdd.join(','),
      'del_media_ids': cleanDel.join(','),
      'platform': 'web',
      'csrf': csrf
    };
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/v3/fav/resource/deal',
      params
    );
    const idempotentOk: boolean =
      (res.code === 11201 && cleanDel.length === 0) ||
      (res.code === 11202 && cleanAdd.length === 0);
    if (res.ok || idempotentOk) {
      return { ok: true, code: 0, message: '' };
    }
    let errMsg: string = res.message !== '' ? res.message : '收藏更新失败，请稍后重试';
    if (res.code === -101) {
      errMsg = '登录状态已过期，请重新登录';
    } else if (res.code === -111) {
      errMsg = '登录校验失效，请重新登录';
    } else if (res.code === 11203) {
      errMsg = '收藏夹已达上限，请换一个收藏夹';
    } else if (res.code === 11010) {
      errMsg = '当前内容暂不可收藏';
    }
    DiagLog.record('FAV', 'dealFavoriteFolders fail aid=' + String(cleanAid) + ' add=' + cleanAdd.join(',') + ' del=' + cleanDel.join(',') + ' code=' + String(res.code) + ' msg=' + errMsg);
    return { ok: false, code: res.code, message: errMsg };
  }

  /** 批量更新视频所在收藏夹（一次提交同时加入/移出多个收藏夹） */
  static async dealFavoriteFolders(
    aid: number,
    addMediaIds: number[],
    delMediaIds: number[]
  ): Promise<boolean> {
    const res: DealFavoriteResult = await BiliVideoActionApi.dealFavoriteFoldersDetailed(aid, addMediaIds, delMediaIds);
    return res.ok;
  }

  /** 订阅 / 取消订阅 UP 主视频合集（UGC season：POST /x/v3/fav/season/fav | /unfav） */
  static async subscribeSeasonDetailed(
    seasonId: number,
    subscribe: boolean,
    bvid: string = '',
    ownerMid: number = 0
  ): Promise<SeasonSubscribeResult> {
    if (!BiliHttp.hasLoginCookie()) {
      return {
        ok: false,
        code: -101,
        subscribed: !subscribe,
        alreadySynced: false,
        message: '请先登录 B 站账号后再订阅合集'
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
    const cleanSid: number = Math.floor(seasonId);
    if (!Number.isFinite(cleanSid) || cleanSid <= 0) {
      return {
        ok: false,
        code: -400,
        subscribed: !subscribe,
        alreadySynced: false,
        message: '未找到有效合集信息'
      };
    }
    await BiliHttp.ensureBuvid();
    const cleanBv: string = bvid.trim();
    const cleanOwner: number = Math.floor(ownerMid);
    const referer: string = cleanBv !== ''
      ? ('https://www.bilibili.com/video/' + cleanBv + '/')
      : (cleanOwner > 0 ? ('https://space.bilibili.com/' + String(cleanOwner) + '/') : 'https://www.bilibili.com/');
    const headers: Record<string, string> = {
      'origin': 'https://www.bilibili.com',
      'referer': referer
    };
    const path: string = subscribe ? API_PATH_SEASON_FAV : API_PATH_SEASON_UNFAV;
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + path,
      {
        'platform': 'web',
        'season_id': String(cleanSid),
        'csrf': csrf
      },
      undefined,
      headers
    );
    const idempotent: boolean = !res.ok && isSeasonSubscribeIdempotentSuccess(subscribe, res.code, res.message);
    if (res.ok || idempotent) {
      const myMid: number = BiliHttp.cookieMid();
      if (myMid > 0) {
        sharedSeasonSubscribeCache.rememberUserAction(myMid, cleanSid, subscribe);
      }
      if (idempotent) {
        DiagLog.record('SEASON_SUB', 'idempotent sid=' + String(cleanSid) + ' sub=' + (subscribe ? '1' : '0') + ' code=' + String(res.code));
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
    DiagLog.record('SEASON_SUB', 'fail sid=' + String(cleanSid) + ' sub=' + (subscribe ? '1' : '0') +
      ' http=' + String(res.statusCode) + ' code=' + String(res.code) + ' msg=' + errMsg);
    return {
      ok: false,
      code: res.code,
      subscribed: !subscribe,
      alreadySynced: false,
      message: errMsg
    };
  }

  static async subscribeSeason(
    seasonId: number,
    subscribe: boolean,
    bvid: string = '',
    ownerMid: number = 0
  ): Promise<boolean> {
    const res: SeasonSubscribeResult = await BiliVideoActionApi.subscribeSeasonDetailed(seasonId, subscribe, bvid, ownerMid);
    return res.ok;
  }

  /** 上报视频分享计数（/x/web-interface/share/add，返回最新分享数，未登录或失败返回 -1） */
  static async reportShare(bvid: string, aid: number): Promise<number> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || (bvid === '' && aid <= 0)) {
      return -1;
    }
    const params: Record<string, string> = { 'csrf': csrf };
    if (bvid !== '') {
      params['bvid'] = bvid;
    }
    if (aid > 0) {
      params['aid'] = String(Math.floor(aid));
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/web-interface/share/add',
      params
    );
    if (res.ok && res.raw !== null) {
      const shareVal: number = asNum(res.raw['data'], -1);
      if (shareVal >= 0) {
        return Math.floor(shareVal);
      }
    }
    return -1;
  }

  static async reportHeartbeat(
    bvid: string,
    cid: number,
    playedSec: number,
    durationSec: number = 0,
    trackId: string = ''
  ): Promise<void> {
    const cleanBv: string = bvid.trim();
    const incognito: boolean = PrefsStore.settings().incognitoMode;
    if (cleanBv !== '') {
      // 同步记入本地已看去重表（无痕模式仅驻留当次内存不落盘），并立即从首页预缓存池摘除，防止刚看过的视频在 Story / 首页推荐中立即复现
      PrefsStore.markVideoWatched(BiliHttp.authIdentityTag(), cleanBv, !incognito);
      WatchProgressSync.notifyWatchedKey(cleanBv);
    }
    const aid: number = BiliVideoActionApi.resolveVideoAid(cleanBv);
    if (aid > 0) {
      BiliFeedApi.rememberWatchedAid(aid);
    }
    if (incognito) {
      return;
    }
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || cleanBv === '' || cid <= 0) {
      return;
    }
    await BiliHttp.ensureBuvid();
    const webHeaders: Record<string, string> = BiliVideoActionApi.buildWebVideoHeaders(cleanBv);
    const safePlayed: number = Math.max(0, Math.floor(playedSec));
    const isFinished: boolean = playedSec < 0 || (durationSec > 0 && (safePlayed + 5) >= Math.floor(durationSec));
    const progressVal: number = isFinished ? -1 : safePlayed;
    if (aid > 0) {
      // 优先走 B 站官方观看进度接口 /x/v2/history/report（服务端推荐系统依赖该接口过滤已看视频；
      // 该接口要求 progress >= 0，完播时传真实时长秒数避免部分网关返回 -400 请求错误）
      const reportProgress: number = sanitizeHistoryReportProgress(playedSec, durationSec);
      const histRes: HttpJsonResult = await BiliHttp.postFormJson(
        BILI_API_BASE + '/x/v2/history/report',
        {
          'aid': String(aid),
          'cid': String(cid),
          'progress': String(reportProgress),
          'platform': 'android',
          'csrf': csrf
        },
        undefined,
        webHeaders
      );
      if (histRes.ok) {
        return;
      }
      if (shouldSkipHeartbeatFallbackAfterReportError(histRes.code)) {
        DiagLog.record('HIST', 'report_auth_expired bv=' + cleanBv + ' code=' + String(histRes.code));
        return;
      }
    }
    const hbForm: Record<string, string> = {
      'bvid': cleanBv,
      'cid': String(cid),
      'played_time': String(progressVal),
      'csrf': csrf
    };
    if (aid > 0) {
      hbForm['aid'] = String(aid);
    }
    const cleanTrack: string = trackId.trim();
    if (cleanTrack !== '') {
      hbForm['track_id'] = cleanTrack;
    }
    const hbRes: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/click-interface/web/heartbeat',
      hbForm,
      undefined,
      webHeaders
    );
    if (!hbRes.ok) {
      DiagLog.record('HIST', 'heartbeat fail bv=' + cleanBv + ' code=' + String(hbRes.code) + ' msg=' + hbRes.message);
    }
  }

  /** B 站官方 AI 视频总结（零配置开箱即用，非常适合小白） */
  static async fetchBiliAiSummary(
    bvid: string,
    cid: number,
    upMid: number,
    title: string,
    cover: string
  ): Promise<AiSummaryItem | null> {
    const res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/web-interface/view/conclusion/get',
      {
        'bvid': bvid,
        'cid': String(cid),
        'up_mid': String(upMid)
      }
    );
    if (!res.ok || res.raw === null) {
      return null;
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null || asNum(data['code'], 0) !== 0) {
      return null;
    }
    const modelRes: Record<string, Object> | null = asObj(data['model_result']);
    if (modelRes === null) {
      return null;
    }
    const summaryText: string = asStr(modelRes['summary']).trim();
    const outline: AiOutlinePart[] = [];
    const rawOutline = modelRes['outline'];
    if (Array.isArray(rawOutline)) {
      for (let i = 0; i < rawOutline.length; i++) {
        const part: Record<string, Object> | null = asObj(rawOutline[i] as Object);
        if (part === null) {
          continue;
        }
        const pts: string[] = [];
        const ptItems: AiOutlinePoint[] = [];
        const rawPts = part['part_outline'];
        if (Array.isArray(rawPts)) {
          for (let j = 0; j < rawPts.length; j++) {
            const pObj: Record<string, Object> | null = asObj(rawPts[j] as Object);
            if (pObj !== null) {
              const txt: string = asStr(pObj['content']).trim();
              if (txt !== '') {
                pts.push(txt);
                const hasRawTs: boolean = pObj['timestamp'] !== undefined && pObj['timestamp'] !== null;
                const ptTs: number = hasRawTs ? Math.max(0, Math.floor(asNum(pObj['timestamp'], -1))) : -1;
                const ptItem: AiOutlinePoint = ptTs >= 0
                  ? { content: txt, timestamp: ptTs }
                  : { content: txt };
                ptItems.push(ptItem);
              }
            }
          }
        }
        outline.push({
          title: asStr(part['title']),
          timestamp: asNum(part['timestamp']),
          points: pts,
          pointItems: ptItems
        });
      }
    }
    if (summaryText === '' && outline.length === 0) {
      return null;
    }
    return {
      bvid: bvid,
      title: title,
      cover: cover,
      summary: summaryText,
      outline: outline,
      updatedAt: Date.now(),
      source: 'official'
    };
  }
}
