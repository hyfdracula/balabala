import { ChargeContentLabel } from '../../common/ChargeContentLabel';
import { DiagLog } from '../../common/DiagLog';
import {
  FollowBatchSyncDelta,
  FollowedUpLabel,
  parseBatchRelationsData
} from '../../common/FollowedUpLabel';
import { Format } from '../../common/Format';
import { extractOfficialVerifyFromUserRaw, OfficialVerifyInfo } from '../../common/OfficialVerifyRules';
import { FollowGroupItem, RelationUserItem, VideoCardItem } from '../../common/Types';
import {
  AppSpaceFollowedState,
  extractSpaceIpLocationFromAppPayload,
  extractSpaceIpLocationFromCard,
  isAppSpaceGuestDegraded,
  isAppSpaceRateLimited,
  mergeUpSpaceIpLocation,
  parseAppSpaceFollowedState,
  resolveUpSpaceIpCacheTtlMs,
  shouldCacheAppSpaceIpResult,
  shouldRefreshAppSpaceAuth,
  UP_SPACE_IP_RATE_LIMIT_BACKOFF_MS
} from '../../common/UpSpaceIpRules';
import { BILI_API_BASE, BiliHttp, HttpJsonResult } from '../net/BiliHttp';
import { PrefsStore } from '../storage/PrefsStore';
import {
  AccountBlacklistActionResult,
  AccountBlacklistPageResult,
  AccountBlacklistUserItem,
  UserRelationStatusResult,
  canModifyAccountBlacklist,
  encodeBlacklistChange,
  isAccountBlacklistIdempotentSuccess,
  isAccountBlacklistedAttribute,
  isRelationRiskControlError,
  mapRelationErrorMessage,
  sharedAccountBlacklistCache
} from './AccountBlacklistHelper';
import {
  BILI_APP_UA,
  VIDEO_APP_UA,
  asNum,
  asObj,
  asStr,
  signBiliAppParams
} from './BiliApiJson';
import { BiliAuthApi } from './BiliAuthApi';

export {
  AccountBlacklistActionResult,
  AccountBlacklistPageResult,
  AccountBlacklistUserItem,
  UserRelationStatusResult
} from './AccountBlacklistHelper';

export interface UpSpaceInfo {
  mid: number;
  name: string;
  face: string;
  sign: string;
  level: number;
  isFollowed: boolean;
  following: number;
  follower: number;
  vipLabel: string;
  officialVerify?: number;
  officialTitle?: string;
  officialDesc?: string;
  officialRole?: number;
  liveStatus?: number;
  liveRoomId?: number;
  liveTitle?: string;
  liveCover?: string;
  ipLocation?: string;
}

interface UpSpaceIpCacheEntry {
  location: string;
  expiresAt: number;
}

interface UpSpaceAppFetchOutcome {
  data: Record<string, Object> | null;
  attemptedNetwork: boolean;
}

export interface UpVideosPage {
  items: VideoCardItem[];
  hasMore: boolean;
  totalCount: number;
  lastAid: number;
  ok: boolean;
}

export type UpVideosCursorDirection = 'locate' | 'prev' | 'next';

export interface UpVideosCursorPage {
  items: VideoCardItem[];
  hasPrev: boolean;
  hasNext: boolean;
  totalCount: number;
  firstAid: number;
  lastAid: number;
  ok: boolean;
  notFound?: boolean;
}

export interface UpArticleItem {
  id: string;
  isOpus: boolean;
  title: string;
  summary: string;
  cover: string;
  categoryName: string;
  publishTime: number;
  publishTimeText: string;
  viewCount: number;
  likeCount: number;
  replyCount: number;
  favoriteCount: number;
  words: number;
  authorMid: number;
  authorName: string;
  authorFace: string;
}

export interface UpArticlesPage {
  items: UpArticleItem[];
  hasMore: boolean;
  totalCount: number;
  nextOffset: string;
  source: string;
  ok: boolean;
}

export interface UpCollectionItem {
  id: number;
  kind: string; // 'season' | 'series'
  mid: number;
  title: string;
  rawName: string;
  cover: string;
  description: string;
  total: number;
  updateTime: number;
  isLiveReplay?: boolean;
}

interface UpCollectionsCacheEntry {
  items: UpCollectionItem[];
  totalCount: number;
  hasMore: boolean;
  ts: number;
}

export interface UpCollectionsPage {
  items: UpCollectionItem[];
  hasMore: boolean;
  totalCount: number;
  ok: boolean;
}

export interface UpCollectionVideosPage {
  items: VideoCardItem[];
  hasMore: boolean;
  totalCount: number;
  ok: boolean;
}

export interface OwnerCardStats {
  mid: number;
  fans: number;
  videos: number;
  following: boolean;
  hasFollowState: boolean;
  name?: string;
  face?: string;
  officialVerify?: number;
  officialTitle?: string;
}

export interface RelationsPageResult {
  items: RelationUserItem[];
  total: number;
  hasMore: boolean;
  ok: boolean;
  message: string;
}

export interface RelationActionResult {
  ok: boolean;
  message: string;
  code?: number;
  alreadySynced?: boolean;
}

export class BiliUpSpaceApi {
  private static upCollectionsCache: Map<number, UpCollectionsCacheEntry> = new Map<number, UpCollectionsCacheEntry>();
  private static upSpaceIpCache: Map<number, UpSpaceIpCacheEntry> = new Map<number, UpSpaceIpCacheEntry>();
  private static ipCacheAuthTag: string = '';
  private static upSpaceAppBackoffUntil: number = 0;
  private static inflightBatchFollowMids: Set<number> = new Set<number>();
  private static batchFollowBackoffUntil: number = 0;

  private static syncIpCacheAuthScope(): void {
    const curTag: string = BiliHttp.authIdentityTag();
    if (curTag !== BiliUpSpaceApi.ipCacheAuthTag) {
      BiliUpSpaceApi.upSpaceIpCache.clear();
      BiliUpSpaceApi.ipCacheAuthTag = curTag;
    }
  }

  private static readCachedIpLocation(mid: number): string | undefined {
    if (!BiliHttp.hasLoginCookie()) {
      return undefined;
    }
    BiliUpSpaceApi.syncIpCacheAuthScope();
    const entry: UpSpaceIpCacheEntry | undefined = BiliUpSpaceApi.upSpaceIpCache.get(mid);
    if (entry === undefined) {
      return undefined;
    }
    if (Date.now() > entry.expiresAt) {
      BiliUpSpaceApi.upSpaceIpCache.delete(mid);
      return undefined;
    }
    return entry.location;
  }

  private static writeCachedIpLocation(mid: number, ipLocation: string): void {
    if (!BiliHttp.hasLoginCookie()) {
      return;
    }
    BiliUpSpaceApi.syncIpCacheAuthScope();
    if (BiliUpSpaceApi.upSpaceIpCache.size >= 200 && !BiliUpSpaceApi.upSpaceIpCache.has(mid)) {
      const oldest = BiliUpSpaceApi.upSpaceIpCache.keys().next();
      if (!oldest.done) {
        BiliUpSpaceApi.upSpaceIpCache.delete(oldest.value);
      }
    }
    BiliUpSpaceApi.upSpaceIpCache.set(mid, {
      location: ipLocation,
      expiresAt: Date.now() + resolveUpSpaceIpCacheTtlMs(ipLocation)
    });
  }

  private static buildAppSpaceHeaders(accessKey: string, selfMid: number): Record<string, string> {
    const headers: Record<string, string> = {
      '__no_cookie__': '1',
      'user-agent': VIDEO_APP_UA,
      'buvid': BiliHttp.appBuvid(),
      'env': 'prod',
      'app-key': 'android64',
      'x-bili-aurora-zone': 'sh001'
    };
    if (accessKey !== '' && selfMid > 0) {
      headers['x-bili-mid'] = String(Math.floor(selfMid));
      const eid: string = BiliHttp.auroraEid(selfMid);
      if (eid !== '') {
        headers['x-bili-aurora-eid'] = eid;
      }
    }
    return headers;
  }

  private static async fetchUpSpaceAppData(
    mid: number,
    requireAuth: boolean
  ): Promise<UpSpaceAppFetchOutcome> {
    if (mid <= 0) {
      return { data: null, attemptedNetwork: false };
    }
    if (requireAuth) {
      if (!BiliHttp.hasLoginCookie() || Date.now() < BiliUpSpaceApi.upSpaceAppBackoffUntil) {
        return { data: null, attemptedNetwork: false };
      }
    }
    try {
      const wantsAuth: boolean = BiliHttp.hasLoginCookie();
      let accessKey: string = wantsAuth ? await BiliAuthApi.ensureAppAccessKey() : '';
      if (requireAuth && accessKey === '') {
        return { data: null, attemptedNetwork: false };
      }
      const cachedSelfMid: number = PrefsStore.loadCachedProfile()?.mid ?? 0;
      const cookieSelfMid: number = BiliHttp.cookieMid();
      const selfMid: number = wantsAuth ? (cookieSelfMid > 0 ? cookieSelfMid : cachedSelfMid) : 0;
      const sendReq = async (ak: string): Promise<HttpJsonResult> => {
        const baseParams: Record<string, string> = {
          'vmid': String(mid),
          'channel': 'master',
          'c_locale': 'zh_CN',
          's_locale': 'zh_CN',
          'local_time': '8'
        };
        if (ak !== '') {
          baseParams['access_key'] = ak;
        }
        return await BiliHttp.getJson(
          'https://app.bilibili.com/x/v2/space',
          signBiliAppParams(baseParams),
          BiliUpSpaceApi.buildAppSpaceHeaders(ak, selfMid)
        );
      };

      let appRes: HttpJsonResult = await sendReq(accessKey);
      let ad: Record<string, Object> | null = (appRes.ok && appRes.raw !== null) ? asObj(appRes.raw['data']) : null;
      let guestDegraded: boolean = accessKey !== '' && ad !== null && isAppSpaceGuestDegraded(ad, mid, selfMid);
      const authErrorFirst: boolean = accessKey !== '' && (!appRes.ok || appRes.raw === null) && shouldRefreshAppSpaceAuth(appRes.code);
      if (authErrorFirst || guestDegraded) {
        BiliAuthApi.invalidateAppAccessKey(guestDegraded ? 'up_space_guest_degraded' : ('up_space_' + String(appRes.code)));
        const refreshed: string = await BiliAuthApi.ensureAppAccessKey(true);
        if (refreshed !== '' && refreshed !== accessKey) {
          accessKey = refreshed;
          appRes = await sendReq(accessKey);
          ad = (appRes.ok && appRes.raw !== null) ? asObj(appRes.raw['data']) : null;
          guestDegraded = ad !== null && isAppSpaceGuestDegraded(ad, mid, selfMid);
          const authErrorRetry: boolean = (!appRes.ok || appRes.raw === null) && shouldRefreshAppSpaceAuth(appRes.code);
          if (authErrorRetry || guestDegraded) {
            BiliAuthApi.invalidateAppAccessKey(guestDegraded ? 'up_space_guest_degraded_retry' : ('up_space_retry_' + String(appRes.code)));
          }
        }
      }
      if (!appRes.ok || appRes.raw === null) {
        if (isAppSpaceRateLimited(appRes.code, appRes.statusCode)) {
          BiliUpSpaceApi.upSpaceAppBackoffUntil = Date.now() + UP_SPACE_IP_RATE_LIMIT_BACKOFF_MS;
          DiagLog.record('UPSPACE', 'app_space_rl code=' + String(appRes.code) + ' status=' + String(appRes.statusCode));
        }
        return { data: null, attemptedNetwork: true };
      }
      if (ad !== null && shouldCacheAppSpaceIpResult(accessKey !== '', guestDegraded)) {
        const ipLoc: string = extractSpaceIpLocationFromAppPayload(ad);
        BiliUpSpaceApi.writeCachedIpLocation(mid, ipLoc);
        DiagLog.record(
          'UPSPACE',
          'app_space_ok mid=' + String(mid) + ' has_ip=' + (ipLoc !== '' ? '1' : '0') + ' rel=' + String(asNum(ad['relation'], -1))
        );
      } else if (ad !== null && guestDegraded) {
        DiagLog.record('UPSPACE', 'app_space_guest_degraded mid=' + String(mid));
      }
      return { data: ad, attemptedNetwork: true };
    } catch (_e) {
      return { data: null, attemptedNetwork: true };
    }
  }

  /**
   * 批量校验一组 UP 主的权威关注态（单次请求最多 40 个 mid，走 /x/relation/relations?fids=...）：
   * - 仅在已登录且非游客推荐模式下执行；自动去重在途请求与 10 分钟内已校验项；
   * - 返回后同步更新 FollowedUpLabel 内存表（触发首页卡片原位刷新）与 PrefsStore 持久化关注缓存。
   */
  static async syncBatchFollowStates(mids: number[], ignoreGuestRcmdMode: boolean = false): Promise<boolean> {
    if (mids.length === 0 || !BiliHttp.hasLoginCookie() || (!ignoreGuestRcmdMode && PrefsStore.settings().guestRcmdMode)) {
      return false;
    }
    const now: number = Date.now();
    if (now < BiliUpSpaceApi.batchFollowBackoffUntil) {
      return false;
    }
    const authTag: string = BiliHttp.authIdentityTag();
    if (authTag === '' || authTag === 'guest') {
      return false;
    }
    if (!FollowedUpLabel.isHydratedFor(authTag)) {
      FollowedUpLabel.hydrateFromStoredMids(authTag, PrefsStore.loadFollowedMids(authTag));
    }
    const unverified: number[] = FollowedUpLabel.filterUnverifiedMids(authTag, mids);
    const pending: number[] = [];
    for (let i = 0; i < unverified.length; i++) {
      const m: number = unverified[i];
      if (!BiliUpSpaceApi.inflightBatchFollowMids.has(m)) {
        pending.push(m);
      }
    }
    if (pending.length === 0) {
      return false;
    }
    for (let i = 0; i < pending.length; i++) {
      BiliUpSpaceApi.inflightBatchFollowMids.add(pending[i]);
    }
    let anySynced: boolean = false;
    try {
      const chunkSize: number = 40;
      for (let off = 0; off < pending.length; off += chunkSize) {
        if (BiliHttp.authIdentityTag() !== authTag) {
          break;
        }
        const chunk: number[] = pending.slice(off, off + chunkSize);
        const fidsStr: string = chunk.join(',');
        const res: HttpJsonResult = await BiliHttp.getJson(
          BILI_API_BASE + '/x/relation/relations',
          { 'fids': fidsStr },
          { 'referer': 'https://www.bilibili.com/' }
        );
        if (!res.ok || res.raw === null) {
          if (res.code === -101 || res.code === -352 || res.code === -412 || res.statusCode === 412) {
            BiliUpSpaceApi.batchFollowBackoffUntil = Date.now() + 60000;
          }
          DiagLog.record('FOLLOW', 'batch_rel_fail code=' + String(res.code) + ' status=' + String(res.statusCode));
          break;
        }
        if (BiliHttp.authIdentityTag() !== authTag) {
          break;
        }
        const parsed: Map<number, boolean> = parseBatchRelationsData(res.raw['data'], chunk);
        if (parsed.size > 0) {
          const delta: FollowBatchSyncDelta = FollowedUpLabel.rememberBatchAuthoritativeRelations(authTag, parsed);
          PrefsStore.applyFollowedMidDelta(delta.added, delta.removed, authTag);
          anySynced = true;
          DiagLog.record(
            'FOLLOW',
            'batch_rel_ok queried=' + String(chunk.length) +
              ' followed=' + String(delta.added.length) +
              ' unfollowed=' + String(delta.removed.length) +
              ' changed=' + (delta.changed ? '1' : '0')
          );
        }
      }
    } finally {
      for (let i = 0; i < pending.length; i++) {
        BiliUpSpaceApi.inflightBatchFollowMids.delete(pending[i]);
      }
    }
    return anySynced;
  }

  private static isLiveReplayCollectionMeta(kind: string, title: string, rawName: string, creator: string): boolean {
    if (kind !== 'series') {
      return false;
    }
    const merged: string = (title + ' ' + rawName).toLowerCase();
    if (merged.indexOf('直播回放') >= 0) {
      return true;
    }
    return creator === 'auto' && merged.indexOf('回放') >= 0;
  }

  private static appendCollectionsFromListsObj(
    listsObj: Record<string, Object>,
    mid: number,
    out: UpCollectionItem[],
    seen: Set<string>,
    onlySeries: boolean
  ): number {
    let added: number = 0;
    if (!onlySeries) {
      const seasonsList = listsObj['seasons_list'];
      if (Array.isArray(seasonsList)) {
        for (let i = 0; i < seasonsList.length; i++) {
          const entry: Record<string, Object> | null = asObj(seasonsList[i] as Object);
          const meta: Record<string, Object> | null = entry !== null ? asObj(entry['meta']) : null;
          if (meta === null) {
            continue;
          }
          const sid: number = asNum(meta['season_id']);
          if (sid <= 0) {
            continue;
          }
          const key: string = 'season_' + String(sid);
          if (seen.has(key)) {
            continue;
          }
          seen.add(key);
          const rawName: string = asStr(meta['name']).trim();
          const titleField: string = asStr(meta['title']).trim();
          const cleaned: string = titleField !== ''
            ? titleField
            : rawName.replace(/^合集[·・.\s]+/, '').trim();
          let coverRaw: string = asStr(meta['cover']).trim();
          if (coverRaw === '' && entry !== null && Array.isArray(entry['archives'])) {
            const arcs: Object[] = entry['archives'] as Object[];
            if (arcs.length > 0) {
              const a0: Record<string, Object> | null = asObj(arcs[0]);
              if (a0 !== null) {
                coverRaw = asStr(a0['pic']).trim();
              }
            }
          }
          out.push({
            id: sid,
            kind: 'season',
            mid: asNum(meta['mid'], mid),
            title: cleaned !== '' ? cleaned : (rawName !== '' ? rawName : ('合集 #' + sid)),
            rawName: rawName !== '' ? rawName : cleaned,
            cover: Format.imgUrl(coverRaw, 480),
            description: asStr(meta['description']).trim(),
            total: Math.max(0, Math.floor(asNum(meta['total'], 0))),
            updateTime: asNum(meta['ptime'], 0),
            isLiveReplay: false
          });
          added += 1;
        }
      }
    }

    const seriesList = listsObj['series_list'];
    if (Array.isArray(seriesList)) {
      for (let i = 0; i < seriesList.length; i++) {
        const entry: Record<string, Object> | null = asObj(seriesList[i] as Object);
        const meta: Record<string, Object> | null = entry !== null ? asObj(entry['meta']) : null;
        if (meta === null) {
          continue;
        }
        const rid: number = asNum(meta['series_id']);
        if (rid <= 0) {
          continue;
        }
        const key: string = 'series_' + String(rid);
        if (seen.has(key)) {
          continue;
        }
        seen.add(key);
        const rawName: string = asStr(meta['name']).trim();
        const creator: string = asStr(meta['creator']).trim().toLowerCase();
        let coverRaw: string = asStr(meta['cover']).trim();
        if (coverRaw === '' && entry !== null && Array.isArray(entry['archives'])) {
          const arcs: Object[] = entry['archives'] as Object[];
          if (arcs.length > 0) {
            const a0: Record<string, Object> | null = asObj(arcs[0]);
            if (a0 !== null) {
              coverRaw = asStr(a0['pic']).trim();
            }
          }
        }
        const finalTitle: string = rawName !== '' ? rawName : ('系列 #' + rid);
        out.push({
          id: rid,
          kind: 'series',
          mid: asNum(meta['mid'], mid),
          title: finalTitle,
          rawName: finalTitle,
          cover: Format.imgUrl(coverRaw, 480),
          description: asStr(meta['description']).trim(),
          total: Math.max(0, Math.floor(asNum(meta['total'], 0))),
          updateTime: asNum(meta['last_update_ts'], 0) || asNum(meta['mtime'], 0) || asNum(meta['ctime'], 0),
          isLiveReplay: BiliUpSpaceApi.isLiveReplayCollectionMeta('series', finalTitle, rawName, creator)
        });
        added += 1;
      }
    }
    return added;
  }

  private static async fetchUpCollectionsFromAppFallback(mid: number): Promise<UpCollectionsPage> {
    const appRes: HttpJsonResult = await BiliHttp.getJson(
      'https://app.bilibili.com/x/v2/space',
      signBiliAppParams({ 'vmid': String(mid) }),
      { 'user-agent': BILI_APP_UA }
    );
    if (!appRes.ok || appRes.raw === null) {
      return { items: [], hasMore: false, totalCount: 0, ok: false };
    }
    const ad: Record<string, Object> | null = asObj(appRes.raw['data']);
    if (ad === null) {
      return { items: [], hasMore: false, totalCount: 0, ok: true };
    }
    const out: UpCollectionItem[] = [];
    const seen: Set<string> = new Set<string>();
    const ugcSeasonObj: Record<string, Object> | null = asObj(ad['ugc_season']);
    const ugcItems = ugcSeasonObj !== null ? ugcSeasonObj['item'] : undefined;
    if (Array.isArray(ugcItems)) {
      for (let i = 0; i < ugcItems.length; i++) {
        const entry: Record<string, Object> | null = asObj(ugcItems[i] as Object);
        if (entry === null) {
          continue;
        }
        const sid: number = asNum(entry['season_id']) || asNum(entry['param']);
        if (sid <= 0) {
          continue;
        }
        const key: string = 'season_' + String(sid);
        if (seen.has(key)) {
          continue;
        }
        seen.add(key);
        const rawTitle: string = asStr(entry['title']).trim();
        const cleaned: string = rawTitle.replace(/^合集[·・.\s]+/, '').trim();
        out.push({
          id: sid,
          kind: 'season',
          mid: mid,
          title: cleaned !== '' ? cleaned : (rawTitle !== '' ? rawTitle : ('合集 #' + sid)),
          rawName: rawTitle !== '' ? rawTitle : cleaned,
          cover: Format.imgUrl(asStr(entry['cover']).trim(), 480),
          description: '',
          total: Math.max(0, Math.floor(asNum(entry['count'], 0))),
          updateTime: asNum(entry['mtime'], 0),
          isLiveReplay: false
        });
      }
    }
    const seriesObj: Record<string, Object> | null = asObj(ad['series']);
    const seriesItems = seriesObj !== null ? seriesObj['item'] : undefined;
    if (Array.isArray(seriesItems)) {
      for (let i = 0; i < seriesItems.length; i++) {
        const entry: Record<string, Object> | null = asObj(seriesItems[i] as Object);
        if (entry === null) {
          continue;
        }
        const rid: number = asNum(entry['series_id']);
        if (rid <= 0) {
          continue;
        }
        const key: string = 'series_' + String(rid);
        if (seen.has(key)) {
          continue;
        }
        seen.add(key);
        const rawName: string = asStr(entry['name']).trim();
        const finalTitle: string = rawName !== '' ? rawName : ('系列 #' + rid);
        out.push({
          id: rid,
          kind: 'series',
          mid: mid,
          title: finalTitle,
          rawName: finalTitle,
          cover: '',
          description: '',
          total: 0,
          updateTime: 0,
          isLiveReplay: BiliUpSpaceApi.isLiveReplayCollectionMeta('series', finalTitle, rawName, '')
        });
      }
    }
    return {
      items: out,
      hasMore: false,
      totalCount: out.length,
      ok: true
    };
  }

  /** 轻量拉取 UP 主粉丝数、发布视频数与关注态（主走 /x/web-interface/card，异常时回退 relation/stat + space/navnum） */
  static async fetchOwnerCardStats(mid: number): Promise<OwnerCardStats | null> {
    if (!Number.isFinite(mid) || mid <= 0) {
      return null;
    }
    const cleanMid: number = Math.floor(mid);
    let fans: number = -1;
    let videos: number = -1;
    let following: boolean = false;
    let hasFollowState: boolean = false;
    let name: string = '';
    let face: string = '';
    let officialInfo: OfficialVerifyInfo = { type: -1, role: 0, title: '', desc: '' };

    const cardRes: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/web-interface/card',
      { 'mid': String(cleanMid), 'photo': 'false' },
      { 'referer': 'https://www.bilibili.com/' }
    );
    if (cardRes.ok && cardRes.raw !== null) {
      const d: Record<string, Object> | null = asObj(cardRes.raw['data']);
      if (d !== null) {
        const cardObj: Record<string, Object> | null = asObj(d['card']);
        if (cardObj !== null) {
          name = asStr(cardObj['name']);
          face = Format.imgUrl(asStr(cardObj['face']), 100);
          officialInfo = extractOfficialVerifyFromUserRaw(cardObj);
        }
        if (d['follower'] !== undefined && d['follower'] !== null) {
          fans = Math.max(0, Math.floor(asNum(d['follower'], -1)));
        } else if (cardObj !== null && cardObj['fans'] !== undefined && cardObj['fans'] !== null) {
          fans = Math.max(0, Math.floor(asNum(cardObj['fans'], -1)));
        }
        if (d['archive_count'] !== undefined && d['archive_count'] !== null) {
          videos = Math.max(0, Math.floor(asNum(d['archive_count'], -1)));
        }
        if (typeof d['following'] === 'boolean') {
          following = d['following'] === true;
          hasFollowState = true;
        }
      }
    }

    if (fans < 0 || videos < 0) {
      const tasks: Promise<void>[] = [];
      if (fans < 0) {
        tasks.push(
          BiliHttp.getJson(BILI_API_BASE + '/x/relation/stat', { 'vmid': String(cleanMid) }).then((sr: HttpJsonResult) => {
            if (sr.ok && sr.raw !== null) {
              const sd: Record<string, Object> | null = asObj(sr.raw['data']);
              if (sd !== null && sd['follower'] !== undefined && sd['follower'] !== null) {
                fans = Math.max(0, Math.floor(asNum(sd['follower'], -1)));
              }
            }
          })
        );
      }
      if (videos < 0) {
        tasks.push(
          BiliHttp.getJson(BILI_API_BASE + '/x/space/navnum', { 'mid': String(cleanMid) }).then((nr: HttpJsonResult) => {
            if (nr.ok && nr.raw !== null) {
              const nd: Record<string, Object> | null = asObj(nr.raw['data']);
              if (nd !== null && nd['video'] !== undefined && nd['video'] !== null) {
                videos = Math.max(0, Math.floor(asNum(nd['video'], -1)));
              }
            }
          })
        );
      }
      await Promise.all(tasks);
    }

    if (fans < 0 && videos < 0) {
      return null;
    }
    if (hasFollowState && BiliHttp.hasLoginCookie()) {
      const authTag: string = BiliHttp.authIdentityTag();
      FollowedUpLabel.rememberAuthoritativeRelation(authTag, cleanMid, following);
      PrefsStore.setFollowedMid(cleanMid, following, authTag);
    }
    return {
      mid: cleanMid,
      fans: fans,
      videos: videos,
      following: following,
      hasFollowState: hasFollowState,
      name: name !== '' ? name : undefined,
      face: face !== '' ? face : undefined,
      officialVerify: officialInfo.type,
      officialTitle: officialInfo.title !== '' ? officialInfo.title : undefined
    };
  }

  static async fetchUpSpaceInfo(mid: number, fetchIpLocation: boolean = true): Promise<UpSpaceInfo | null> {
    if (mid <= 0) {
      return null;
    }
    const cachedIp: string | undefined = fetchIpLocation ? BiliUpSpaceApi.readCachedIpLocation(mid) : undefined;
    const needAppForIp: boolean = fetchIpLocation &&
      cachedIp === undefined &&
      BiliHttp.hasLoginCookie() &&
      Date.now() >= BiliUpSpaceApi.upSpaceAppBackoffUntil;

    const results = await Promise.all([
      BiliHttp.getWbiJson(
        BILI_API_BASE + '/x/space/wbi/acc/info',
        { 'mid': String(mid), 'platform': 'web', 'web_location': '1550101' }
      ),
      BiliHttp.getJson(
        BILI_API_BASE + '/x/relation/stat',
        { 'vmid': String(mid) }
      ),
      needAppForIp
        ? BiliUpSpaceApi.fetchUpSpaceAppData(mid, true)
        : Promise.resolve({ data: null, attemptedNetwork: false } as UpSpaceAppFetchOutcome)
    ]);
    const res: HttpJsonResult = results[0];
    const statRes: HttpJsonResult = results[1];
    const appOutcome: UpSpaceAppFetchOutcome = results[2];
    let appData: Record<string, Object> | null = appOutcome.data;

    const d: Record<string, Object> | null = res.ok && res.raw !== null ? asObj(res.raw['data']) : null;
    const s: Record<string, Object> | null = statRes.ok && statRes.raw !== null ? asObj(statRes.raw['data']) : null;
    // Web 空间资料遇 412 风控时无缝切至 App 空间接口（优先复用并发拉取结果，避免重复请求）
    if (d === null) {
      if (appData === null && !appOutcome.attemptedNetwork) {
        const fallbackOutcome: UpSpaceAppFetchOutcome = await BiliUpSpaceApi.fetchUpSpaceAppData(mid, false);
        appData = fallbackOutcome.data;
      }
      if (appData !== null) {
        const card: Record<string, Object> | null = asObj(appData['card']);
        if (card !== null) {
          const lvObj: Record<string, Object> | null = asObj(card['level_info']);
          const vipObj: Record<string, Object> | null = asObj(card['vip']);
          const vipLab: Record<string, Object> | null = vipObj !== null ? asObj(vipObj['label']) : null;
          const liveObj: Record<string, Object> | null = asObj(appData['live']);
          const appOfficial: OfficialVerifyInfo = extractOfficialVerifyFromUserRaw(card);
          const appRelState: AppSpaceFollowedState = parseAppSpaceFollowedState(appData);
          const appFollowed: boolean = appRelState.isFollowed;
          const appIpLocation: string = mergeUpSpaceIpLocation(extractSpaceIpLocationFromCard(card), cachedIp);
          if (appRelState.hasState && BiliHttp.hasLoginCookie()) {
            const authTag: string = BiliHttp.authIdentityTag();
            FollowedUpLabel.rememberAuthoritativeRelation(authTag, mid, appFollowed);
            PrefsStore.setFollowedMid(mid, appFollowed, authTag);
          }
          return {
            mid: mid,
            name: asStr(card['name']),
            face: Format.imgUrl(asStr(card['face']), 160),
            sign: asStr(card['sign']),
            level: lvObj !== null ? asNum(lvObj['current_level']) : 0,
            isFollowed: appFollowed,
            following: s !== null ? asNum(s['following']) : asNum(card['attention']),
            follower: s !== null ? asNum(s['follower']) : asNum(card['fans']),
            vipLabel: vipLab !== null ? asStr(vipLab['text']) : '',
            officialVerify: appOfficial.type,
            officialTitle: appOfficial.title !== '' ? appOfficial.title : undefined,
            officialDesc: appOfficial.desc !== '' ? appOfficial.desc : undefined,
            officialRole: appOfficial.role > 0 ? appOfficial.role : undefined,
            liveStatus: liveObj !== null ? asNum(liveObj['liveStatus']) : 0,
            liveRoomId: liveObj !== null ? asNum(liveObj['roomid']) : 0,
            liveTitle: liveObj !== null ? Format.stripHtml(asStr(liveObj['title'])) : '',
            liveCover: liveObj !== null ? Format.imgUrl(asStr(liveObj['cover']), 480) : '',
            ipLocation: appIpLocation !== '' ? appIpLocation : undefined
          };
        }
      }
    }
    if (d === null && s === null) {
      return null;
    }
    const vip: Record<string, Object> | null = d !== null ? asObj(d['vip']) : null;
    const vipLabel: Record<string, Object> | null = vip !== null ? asObj(vip['label']) : null;
    const liveRoom: Record<string, Object> | null = d !== null ? asObj(d['live_room']) : null;
    const webOfficial: OfficialVerifyInfo = extractOfficialVerifyFromUserRaw(d);
    const webFollowed: boolean = d !== null && d['is_followed'] === true;
    const appIp: string = appData !== null ? extractSpaceIpLocationFromAppPayload(appData) : '';
    const webIp: string = d !== null ? extractSpaceIpLocationFromCard(d) : '';
    const resolvedIp: string = mergeUpSpaceIpLocation(appIp, mergeUpSpaceIpLocation(webIp, cachedIp));
    if (d !== null && BiliHttp.hasLoginCookie()) {
      const authTag: string = BiliHttp.authIdentityTag();
      FollowedUpLabel.rememberAuthoritativeRelation(authTag, mid, webFollowed);
      PrefsStore.setFollowedMid(mid, webFollowed, authTag);
    }
    return {
      mid: mid,
      name: d !== null ? asStr(d['name']) : '',
      face: d !== null ? Format.imgUrl(asStr(d['face']), 160) : '',
      sign: d !== null ? asStr(d['sign']) : '',
      level: d !== null ? asNum(d['level']) : 0,
      isFollowed: webFollowed,
      following: s !== null ? asNum(s['following']) : 0,
      follower: s !== null ? asNum(s['follower']) : 0,
      vipLabel: vipLabel !== null ? asStr(vipLabel['text']) : '',
      officialVerify: webOfficial.type,
      officialTitle: webOfficial.title !== '' ? webOfficial.title : undefined,
      officialDesc: webOfficial.desc !== '' ? webOfficial.desc : undefined,
      officialRole: webOfficial.role > 0 ? webOfficial.role : undefined,
      liveStatus: liveRoom !== null ? asNum(liveRoom['liveStatus']) : 0,
      liveRoomId: liveRoom !== null ? asNum(liveRoom['roomid']) : 0,
      liveTitle: liveRoom !== null ? Format.stripHtml(asStr(liveRoom['title'])) : '',
      liveCover: liveRoom !== null ? Format.imgUrl(asStr(liveRoom['cover']), 480) : '',
      ipLocation: resolvedIp !== '' ? resolvedIp : undefined
    };
  }

  static async fetchUpVideos(
    mid: number,
    page: number = 1,
    order: string = 'pubdate',
    keyword: string = '',
    lastAid: number = 0
  ): Promise<VideoCardItem[]> {
    const res: UpVideosPage = await BiliUpSpaceApi.fetchUpVideosPage(mid, page, order, keyword, lastAid);
    return res.items;
  }

  static async fetchUpVideosPage(
    mid: number,
    page: number = 1,
    order: string = 'pubdate',
    keyword: string = '',
    lastAid: number = 0
  ): Promise<UpVideosPage> {
    const kw: string = keyword.trim();
    // 登录态优先走 Web WBI 搜索（支持服务端关键词筛选与精确总数分页）；游客或遇 412 自动回退 App 签名接口
    if (BiliHttp.hasLoginCookie()) {
      const params: Record<string, string> = {
        'mid': String(mid),
        'pn': String(page),
        'ps': '20',
        'tid': '0',
        'order': order,
        'platform': 'web',
        'web_location': '1550101'
      };
      if (kw !== '') {
        params['keyword'] = kw;
      }
      const res: HttpJsonResult = await BiliHttp.getWbiJson(
        BILI_API_BASE + '/x/space/wbi/arc/search',
        params,
        { 'referer': 'https://space.bilibili.com/' + String(mid) + '/video' }
      );
      if (res.ok && res.raw !== null) {
        const data: Record<string, Object> | null = asObj(res.raw['data']);
        const listObj: Record<string, Object> | null = data !== null ? asObj(data['list']) : null;
        const pageObj: Record<string, Object> | null = data !== null ? asObj(data['page']) : null;
        const totalCount: number = pageObj !== null ? Math.max(0, Math.floor(asNum(pageObj['count'], 0))) : 0;
        const pageSize: number = pageObj !== null ? Math.max(1, Math.floor(asNum(pageObj['ps'], 20))) : 20;
        const vlist = listObj !== null ? listObj['vlist'] : undefined;
        if (Array.isArray(vlist) && (vlist.length > 0 || page > 1 || (pageObj !== null && totalCount === 0))) {
          const out: VideoCardItem[] = [];
          let rawLastAid: number = lastAid;
          for (let i = 0; i < vlist.length; i++) {
            const obj: Record<string, Object> | null = asObj(vlist[i] as Object);
            if (obj === null) {
              continue;
            }
            const bvid: string = asStr(obj['bvid']);
            if (bvid === '') {
              continue;
            }
            const itemAid: number = asNum(obj['aid']);
            if (itemAid > 0) {
              rawLastAid = itemAid;
            }
            const lenStr: string = asStr(obj['length']);
            const parts: string[] = lenStr.split(':');
            let dur: number = 0;
            if (parts.length === 2) {
              dur = asNum(parts[0]) * 60 + asNum(parts[1]);
            } else if (parts.length === 3) {
              dur = asNum(parts[0]) * 3600 + asNum(parts[1]) * 60 + asNum(parts[2]);
            }
            const isChargeWeb: boolean = ChargeContentLabel.detectFromRaw(obj);
            ChargeContentLabel.rememberDefinitiveVideoCharge(bvid, isChargeWeb);
            out.push({
              id: 'upv_' + bvid + '_' + i,
              bvid: bvid,
              aid: itemAid,
              cid: 0,
              title: asStr(obj['title']),
              cover: Format.imgUrl(asStr(obj['pic']), 480),
              ownerName: asStr(obj['author']),
              ownerMid: mid,
              ownerFace: '',
              viewCount: asNum(obj['play']),
              danmakuCount: asNum(obj['video_review']),
              likeCount: 0,
              duration: dur,
              pubdate: asNum(obj['created']),
              tname: '',
              badgeText: '',
              isLive: false,
              roomId: 0,
              progressSec: 0,
              isChargeOnly: isChargeWeb ? true : undefined
            });
          }
          const hasMore: boolean = vlist.length > 0 && (totalCount > 0 ? (page * pageSize < totalCount) : (vlist.length >= pageSize));
          return {
            items: out,
            hasMore: hasMore,
            totalCount: totalCount,
            lastAid: rawLastAid,
            ok: true
          };
        }
      }
    }

    // 对齐 PiliPlus：App 签名接口 /x/v2/space/archive/cursor（零 412，未登录稳定拉取 UP 投稿列表）
    const appParams: Record<string, string> = {
      'vmid': String(mid),
      'ps': '20',
      'order': order === 'click' ? 'click' : 'pubdate'
    };
    if (lastAid > 0) {
      appParams['aid'] = String(lastAid);
    } else if (page > 1) {
      return { items: [], hasMore: false, totalCount: 0, lastAid: lastAid, ok: true };
    }
    const appRes: HttpJsonResult = await BiliHttp.getJson(
      'https://app.bilibili.com/x/v2/space/archive/cursor',
      signBiliAppParams(appParams),
      { 'user-agent': BILI_APP_UA }
    );
    if (!appRes.ok || appRes.raw === null) {
      return { items: [], hasMore: false, totalCount: 0, lastAid: lastAid, ok: false };
    }
    const ad: Record<string, Object> | null = asObj(appRes.raw['data']);
    const kwLow: string = kw.toLowerCase();
    const parsed: UpVideosCursorPage = BiliUpSpaceApi.parseAppCursorArchiveData(ad, mid, lastAid, kwLow, page === 1);
    return {
      items: parsed.items,
      hasMore: parsed.hasNext,
      totalCount: parsed.totalCount,
      lastAid: parsed.lastAid,
      ok: true
    };
  }

  private static parseAppCursorArchiveData(
    ad: Record<string, Object> | null,
    mid: number,
    fallbackAid: number,
    kwLow: string,
    isFirstPage: boolean
  ): UpVideosCursorPage {
    const totalCount: number = ad !== null ? Math.max(0, Math.floor(asNum(ad['count'], 0))) : 0;
    const hasNextRaw: Object | undefined = ad !== null ? ad['has_next'] : undefined;
    const hasPrevRaw: Object | undefined = ad !== null ? ad['has_prev'] : undefined;
    const items = ad !== null ? ad['item'] : undefined;
    if (!Array.isArray(items) || items.length === 0) {
      return {
        items: [],
        hasPrev: hasPrevRaw === true,
        hasNext: false,
        totalCount: totalCount,
        firstAid: 0,
        lastAid: fallbackAid,
        ok: true
      };
    }
    const out: VideoCardItem[] = [];
    let firstAid: number = 0;
    let rawLastAid: number = fallbackAid;
    for (let i = 0; i < items.length; i++) {
      const obj: Record<string, Object> | null = asObj(items[i] as Object);
      if (obj === null) {
        continue;
      }
      const itemAid: number = asNum(obj['param']);
      if (itemAid > 0) {
        if (firstAid <= 0) {
          firstAid = itemAid;
        }
        rawLastAid = itemAid;
      }
      const bvid: string = asStr(obj['bvid']);
      if (bvid === '') {
        continue;
      }
      const title: string = asStr(obj['title']);
      if (kwLow !== '' && title.toLowerCase().indexOf(kwLow) < 0) {
        continue;
      }
      const isChargeApp: boolean = ChargeContentLabel.detectFromRaw(obj);
      ChargeContentLabel.rememberDefinitiveVideoCharge(bvid, isChargeApp);
      out.push({
        id: 'upv_' + bvid + '_' + i,
        bvid: bvid,
        aid: itemAid,
        cid: asNum(obj['first_cid']),
        title: title,
        cover: Format.imgUrl(asStr(obj['cover']), 480),
        ownerName: asStr(obj['author']),
        ownerMid: mid,
        ownerFace: '',
        viewCount: asNum(obj['play']),
        danmakuCount: asNum(obj['danmaku']),
        likeCount: 0,
        duration: asNum(obj['duration']),
        pubdate: asNum(obj['ctime']),
        tname: asStr(obj['tname']),
        badgeText: '',
        isLive: false,
        roomId: 0,
        progressSec: 0,
        isChargeOnly: isChargeApp ? true : undefined
      });
    }
    const hasNext: boolean = typeof hasNextRaw === 'boolean'
      ? (hasNextRaw as boolean)
      : (totalCount > 0 && isFirstPage ? (items.length < totalCount) : (items.length >= 20));
    const hasPrev: boolean = hasPrevRaw === true;
    return {
      items: out,
      hasPrev: hasPrev,
      hasNext: hasNext,
      totalCount: totalCount,
      firstAid: firstAid,
      lastAid: rawLastAid,
      ok: true
    };
  }

  /**
   * 通过 App 游标接口 `/x/v2/space/archive/cursor` 定向拉取指定 `aid` 附近窗口或前后相邻页：
   * - `locate`：传 `aid + include_cursor=true`，直接锚定该视频及后续投稿（跨过首屏 20 条上限）；
   * - `prev`：传 `aid=firstAid + sort=asc`，向上补齐更新一页投稿（接口仍按展示倒序返回，直接前插）；
   * - `next`：传 `aid=lastAid`，继续向下分页；若服务端返回 `-1200` 则标记 `notFound=true` 安全降级。
   */
  static async fetchUpVideosCursorPage(
    mid: number,
    anchorAid: number,
    order: string = 'pubdate',
    direction: UpVideosCursorDirection = 'locate'
  ): Promise<UpVideosCursorPage> {
    if (mid <= 0 || !Number.isFinite(anchorAid) || anchorAid <= 0) {
      return { items: [], hasPrev: false, hasNext: false, totalCount: 0, firstAid: 0, lastAid: 0, ok: false };
    }
    const cleanAid: number = Math.floor(anchorAid);
    const appParams: Record<string, string> = {
      'vmid': String(mid),
      'ps': '20',
      'order': order === 'click' ? 'click' : 'pubdate',
      'aid': String(cleanAid)
    };
    if (direction === 'locate') {
      appParams['include_cursor'] = 'true';
    } else if (direction === 'prev') {
      appParams['sort'] = 'asc';
    }
    const appRes: HttpJsonResult = await BiliHttp.getJson(
      'https://app.bilibili.com/x/v2/space/archive/cursor',
      signBiliAppParams(appParams),
      { 'user-agent': BILI_APP_UA }
    );
    if (!appRes.ok || appRes.raw === null) {
      return {
        items: [],
        hasPrev: false,
        hasNext: false,
        totalCount: 0,
        firstAid: 0,
        lastAid: cleanAid,
        ok: false,
        notFound: appRes.code === -1200
      };
    }
    const ad: Record<string, Object> | null = asObj(appRes.raw['data']);
    return BiliUpSpaceApi.parseAppCursorArchiveData(ad, mid, cleanAid, '', false);
  }

  private static parseSpaceArticleObj(
    obj: Record<string, Object>,
    mid: number,
    fallbackAuthorName: string,
    fallbackAuthorFace: string
  ): UpArticleItem | null {
    const idStr: string = asStr(obj['id']).trim();
    if (idStr === '' || idStr === '0') {
      return null;
    }
    const title: string = Format.stripHtml(asStr(obj['title'])).trim();
    const summaryRaw: string = Format.stripHtml(asStr(obj['summary']));
    const summary: string = summaryRaw.replace(/\[图片\]/g, '').replace(/\s+/g, ' ').trim();
    let coverRaw: string = '';
    const imageUrls = obj['image_urls'];
    if (Array.isArray(imageUrls) && imageUrls.length > 0) {
      coverRaw = asStr(imageUrls[0] as Object);
    }
    if (coverRaw === '') {
      const origUrls = obj['origin_image_urls'];
      if (Array.isArray(origUrls) && origUrls.length > 0) {
        coverRaw = asStr(origUrls[0] as Object);
      }
    }
    if (coverRaw === '') {
      coverRaw = asStr(obj['banner_url']);
    }
    const catObj: Record<string, Object> | null = asObj(obj['category']);
    let categoryName: string = catObj !== null ? asStr(catObj['name']).trim() : '';
    if (categoryName === '') {
      const cats = obj['categories'];
      if (Array.isArray(cats) && cats.length > 0) {
        const c0: Record<string, Object> | null = asObj(cats[0] as Object);
        if (c0 !== null) {
          categoryName = asStr(c0['name']).trim();
        }
      }
    }
    const statsObj: Record<string, Object> | null = asObj(obj['stats']);
    const authObj: Record<string, Object> | null = asObj(obj['author']);
    const pubSec: number = asNum(obj['publish_time'], 0) || asNum(obj['ctime'], 0);
    const pubTextRaw: string = asStr(obj['publish_time_text']).trim();
    return {
      id: idStr,
      isOpus: false,
      title: title !== '' ? title : ('专栏 cv' + idStr),
      summary: summary,
      cover: Format.imgUrl(coverRaw, 480),
      categoryName: categoryName,
      publishTime: pubSec,
      publishTimeText: pubTextRaw !== '' ? pubTextRaw : Format.relativeTime(pubSec),
      viewCount: statsObj !== null ? asNum(statsObj['view']) : 0,
      likeCount: statsObj !== null ? asNum(statsObj['like']) : 0,
      replyCount: statsObj !== null ? asNum(statsObj['reply']) : 0,
      favoriteCount: statsObj !== null ? asNum(statsObj['favorite']) : 0,
      words: asNum(obj['words']),
      authorMid: authObj !== null && asNum(authObj['mid']) > 0 ? asNum(authObj['mid']) : mid,
      authorName: authObj !== null && asStr(authObj['name']) !== '' ? asStr(authObj['name']) : fallbackAuthorName,
      authorFace: authObj !== null && asStr(authObj['face']) !== ''
        ? Format.imgUrl(asStr(authObj['face']), 120)
        : fallbackAuthorFace
    };
  }

  /** 拉取指定 UP 主空间的专栏文章列表（支持最新/最多阅读/最多收藏排序，多级容灾至 App 与 Opus 专栏流） */
  static async fetchUpArticlesPage(
    mid: number,
    page: number = 1,
    sort: string = 'publish_time',
    opusOffset: string = '',
    fallbackAuthorName: string = '',
    fallbackAuthorFace: string = ''
  ): Promise<UpArticlesPage> {
    if (mid <= 0) {
      return { items: [], hasMore: false, totalCount: 0, nextOffset: '', source: 'web', ok: true };
    }
    const safeSort: string = (sort === 'view' || sort === 'fav') ? sort : 'publish_time';
    const refHdr: Record<string, string> = { 'referer': 'https://space.bilibili.com/' + String(mid) + '/article' };
    const pageSize: number = 20;

    if (opusOffset === '') {
      let primaryOk: boolean = false;
      let primaryEmpty: UpArticlesPage | null = null;

      // 1. Web WBI 专栏接口（支持完整排序与精确总数）
      const wbiRes: HttpJsonResult = await BiliHttp.getWbiJson(
        BILI_API_BASE + '/x/space/wbi/article',
        {
          'mid': String(mid),
          'pn': String(page),
          'ps': String(pageSize),
          'sort': safeSort,
          'platform': 'web',
          'web_location': '1550101'
        },
        refHdr
      );
      if (wbiRes.ok && wbiRes.raw !== null) {
        const data: Record<string, Object> | null = asObj(wbiRes.raw['data']);
        if (data !== null) {
          primaryOk = true;
          const totalCount: number = Math.max(0, Math.floor(asNum(data['count'], 0)));
          const rawList = data['articles'];
          const out: UpArticleItem[] = [];
          if (Array.isArray(rawList)) {
            for (let i = 0; i < rawList.length; i++) {
              const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
              if (obj !== null) {
                const parsed: UpArticleItem | null = BiliUpSpaceApi.parseSpaceArticleObj(
                  obj, mid, fallbackAuthorName, fallbackAuthorFace
                );
                if (parsed !== null) {
                  out.push(parsed);
                }
              }
            }
          }
          const hasMore: boolean = out.length > 0 && (totalCount > 0 ? (page * pageSize < totalCount) : (out.length >= pageSize));
          const pageRes: UpArticlesPage = {
            items: out,
            hasMore: hasMore,
            totalCount: totalCount,
            nextOffset: '',
            source: 'web',
            ok: true
          };
          if (out.length > 0 || page > 1 || safeSort !== 'publish_time') {
            return pageRes;
          }
          primaryEmpty = pageRes;
        }
      }

      // 2. Web 非 WBI 专栏接口（兼容游客态且完整支持 view/fav 排序）
      if (!primaryOk) {
        const webRes: HttpJsonResult = await BiliHttp.getJson(
          BILI_API_BASE + '/x/space/article',
          {
            'mid': String(mid),
            'pn': String(page),
            'ps': String(pageSize),
            'sort': safeSort
          },
          refHdr
        );
        if (webRes.ok && webRes.raw !== null) {
          const data: Record<string, Object> | null = asObj(webRes.raw['data']);
          if (data !== null) {
            primaryOk = true;
            const totalCount: number = Math.max(0, Math.floor(asNum(data['count'], 0)));
            const rawList = data['articles'];
            const out: UpArticleItem[] = [];
            if (Array.isArray(rawList)) {
              for (let i = 0; i < rawList.length; i++) {
                const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
                if (obj !== null) {
                  const parsed: UpArticleItem | null = BiliUpSpaceApi.parseSpaceArticleObj(
                    obj, mid, fallbackAuthorName, fallbackAuthorFace
                  );
                  if (parsed !== null) {
                    out.push(parsed);
                  }
                }
              }
            }
            const hasMore: boolean = out.length > 0 && (totalCount > 0 ? (page * pageSize < totalCount) : (out.length >= pageSize));
            const pageRes: UpArticlesPage = {
              items: out,
              hasMore: hasMore,
              totalCount: totalCount,
              nextOffset: '',
              source: 'web',
              ok: true
            };
            if (out.length > 0 || page > 1 || safeSort !== 'publish_time') {
              return pageRes;
            }
            primaryEmpty = pageRes;
          }
        }
      }

      // 3. App 签名专栏接口（零 412 兜底）
      if (!primaryOk) {
        const appRes: HttpJsonResult = await BiliHttp.getJson(
          'https://app.bilibili.com/x/v2/space/article',
          signBiliAppParams({
            'vmid': String(mid),
            'pn': String(page),
            'ps': String(pageSize)
          }),
          { 'user-agent': BILI_APP_UA }
        );
        if (appRes.ok && appRes.raw !== null) {
          const data: Record<string, Object> | null = asObj(appRes.raw['data']);
          if (data !== null) {
            primaryOk = true;
            const totalCount: number = Math.max(0, Math.floor(asNum(data['count'], 0)));
            const rawList = data['item'];
            const out: UpArticleItem[] = [];
            if (Array.isArray(rawList)) {
              for (let i = 0; i < rawList.length; i++) {
                const obj: Record<string, Object> | null = asObj(rawList[i] as Object);
                if (obj !== null) {
                  const parsed: UpArticleItem | null = BiliUpSpaceApi.parseSpaceArticleObj(
                    obj, mid, fallbackAuthorName, fallbackAuthorFace
                  );
                  if (parsed !== null) {
                    out.push(parsed);
                  }
                }
              }
            }
            if (safeSort === 'view') {
              out.sort((a: UpArticleItem, b: UpArticleItem) => b.viewCount - a.viewCount);
            } else if (safeSort === 'fav') {
              out.sort((a: UpArticleItem, b: UpArticleItem) => b.favoriteCount - a.favoriteCount);
            }
            const hasMore: boolean = out.length > 0 && (totalCount > 0 ? (page * pageSize < totalCount) : (out.length >= pageSize));
            const pageRes: UpArticlesPage = {
              items: out,
              hasMore: hasMore,
              totalCount: totalCount,
              nextOffset: '',
              source: 'app',
              ok: true
            };
            if (out.length > 0 || page > 1 || safeSort !== 'publish_time') {
              return pageRes;
            }
            primaryEmpty = pageRes;
          }
        }
      }

      // 若前三条链路确认无传统专栏，继续探测新版 Opus 专栏流，避免纯 Opus 专栏 UP 主显示为空
      if (primaryEmpty !== null && safeSort !== 'publish_time') {
        return primaryEmpty;
      }
    }

    // 4. Opus 空间专栏流（无风控兜底 & 覆盖新版纯 Opus 图文专栏）
    const opParams: Record<string, string> = {
      'host_mid': String(mid),
      'type': 'article',
      'page': String(page)
    };
    if (opusOffset !== '') {
      opParams['offset'] = opusOffset;
    }
    const opRes: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/polymer/web-dynamic/v1/opus/feed/space',
      opParams,
      refHdr
    );
    if (!opRes.ok || opRes.raw === null) {
      if (opusOffset === '' && page === 1) {
        return { items: [], hasMore: false, totalCount: 0, nextOffset: '', source: 'opus', ok: false };
      }
      return { items: [], hasMore: false, totalCount: 0, nextOffset: opusOffset, source: 'opus', ok: false };
    }
    const opData: Record<string, Object> | null = asObj(opRes.raw['data']);
    if (opData === null) {
      return { items: [], hasMore: false, totalCount: 0, nextOffset: '', source: 'opus', ok: true };
    }
    const opItems = opData['items'];
    const opOut: UpArticleItem[] = [];
    if (Array.isArray(opItems)) {
      for (let i = 0; i < opItems.length; i++) {
        const obj: Record<string, Object> | null = asObj(opItems[i] as Object);
        if (obj === null) {
          continue;
        }
        const oid: string = asStr(obj['opus_id']).trim();
        if (oid === '') {
          continue;
        }
        const covObj: Record<string, Object> | null = asObj(obj['cover']);
        const statObj: Record<string, Object> | null = asObj(obj['stat']);
        const authObj: Record<string, Object> | null = asObj(obj['author']);
        const titleRaw: string = Format.stripHtml(asStr(obj['content'])).trim();
        opOut.push({
          id: oid,
          isOpus: true,
          title: titleRaw !== '' ? titleRaw : '图文专栏',
          summary: '',
          cover: covObj !== null ? Format.imgUrl(asStr(covObj['url']), 480) : '',
          categoryName: '图文',
          publishTime: 0,
          publishTimeText: asStr(obj['pub_time']).trim(),
          viewCount: statObj !== null ? asNum(statObj['view']) : 0,
          likeCount: statObj !== null ? asNum(statObj['like']) : 0,
          replyCount: 0,
          favoriteCount: 0,
          words: 0,
          authorMid: mid,
          authorName: authObj !== null && asStr(authObj['name']) !== '' ? asStr(authObj['name']) : fallbackAuthorName,
          authorFace: authObj !== null && asStr(authObj['face']) !== ''
            ? Format.imgUrl(asStr(authObj['face']), 120)
            : fallbackAuthorFace
        });
      }
    }
    return {
      items: opOut,
      hasMore: opData['has_more'] === true && opOut.length > 0,
      totalCount: 0,
      nextOffset: asStr(opData['offset']),
      source: 'opus',
      ok: true
    };
  }

  /** 拉取指定 UP 主空间的全部合集（seasons）与系列（series，含直播回放）；第 1 页若合集满页则自动补拉尾部系列避免直播回放漏展 */
  static async fetchUpCollectionsPage(
    mid: number,
    page: number = 1,
    pageSize: number = 20
  ): Promise<UpCollectionsPage> {
    if (mid <= 0) {
      return { items: [], hasMore: false, totalCount: 0, ok: true };
    }
    const safePageSize: number = Math.max(1, Math.min(20, Math.floor(pageSize)));
    const refHdr: Record<string, string> = {
      'referer': 'https://space.bilibili.com/' + String(mid) + '/channel/collectiondetail'
    };
    const params: Record<string, string> = {
      'mid': String(mid),
      'page_num': String(page),
      'page_size': String(safePageSize)
    };
    let res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/polymer/web-space/seasons_series_list',
      params,
      refHdr
    );
    if (!res.ok || res.raw === null) {
      res = await BiliHttp.getWbiJson(
        BILI_API_BASE + '/x/polymer/web-space/seasons_series_list',
        {
          'mid': String(mid),
          'page_num': String(page),
          'page_size': String(safePageSize),
          'web_location': '1550101'
        },
        refHdr
      );
    }
    if ((!res.ok || res.raw === null) && page === 1) {
      res = await BiliHttp.getJson(
        BILI_API_BASE + '/x/polymer/web-space/home/seasons_series',
        params,
        { 'referer': 'https://space.bilibili.com/' + String(mid) + '/' }
      );
    }
    if (!res.ok || res.raw === null) {
      if (page === 1) {
        return await BiliUpSpaceApi.fetchUpCollectionsFromAppFallback(mid);
      }
      return { items: [], hasMore: false, totalCount: 0, ok: false };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const listsObj: Record<string, Object> | null = data !== null ? asObj(data['items_lists']) : null;
    if (listsObj === null) {
      if (page === 1) {
        return await BiliUpSpaceApi.fetchUpCollectionsFromAppFallback(mid);
      }
      return { items: [], hasMore: false, totalCount: 0, ok: true };
    }
    const pageObj: Record<string, Object> | null = asObj(listsObj['page']);
    const totalCount: number = pageObj !== null ? Math.max(0, Math.floor(asNum(pageObj['total'], 0))) : 0;
    const out: UpCollectionItem[] = [];
    const seen: Set<string> = new Set<string>();
    BiliUpSpaceApi.appendCollectionsFromListsObj(listsObj, mid, out, seen, false);

    // B 站 seasons_series_list 按「全部合集 -> 全部系列」顺序分页，合集 >= 20 个时首屏会完全看不到「系列」与「直播回放」；
    // 第 1 页若尚未出现任何 series 且仍有后续分页，则自动补拉 home/seasons_series 或尾页把系列/直播回放前置暴露出来。
    if (page === 1 && totalCount > safePageSize) {
      let hasSeries: boolean = false;
      for (let i = 0; i < out.length; i++) {
        if (out[i].kind === 'series') {
          hasSeries = true;
          break;
        }
      }
      if (!hasSeries) {
        let addedSeries: number = 0;
        const homeRes: HttpJsonResult = await BiliHttp.getJson(
          BILI_API_BASE + '/x/polymer/web-space/home/seasons_series',
          { 'mid': String(mid), 'page_num': '1', 'page_size': '20' },
          { 'referer': 'https://space.bilibili.com/' + String(mid) + '/' }
        );
        if (homeRes.ok && homeRes.raw !== null) {
          const hData: Record<string, Object> | null = asObj(homeRes.raw['data']);
          const hLists: Record<string, Object> | null = hData !== null ? asObj(hData['items_lists']) : null;
          if (hLists !== null) {
            addedSeries = BiliUpSpaceApi.appendCollectionsFromListsObj(hLists, mid, out, seen, true);
          }
        }
        if (addedSeries === 0) {
          const lastPage: number = Math.ceil(totalCount / safePageSize);
          if (lastPage >= 2 && lastPage <= 10) {
            const tailRes: HttpJsonResult = await BiliHttp.getJson(
              BILI_API_BASE + '/x/polymer/web-space/seasons_series_list',
              { 'mid': String(mid), 'page_num': String(lastPage), 'page_size': String(safePageSize) },
              refHdr
            );
            if (tailRes.ok && tailRes.raw !== null) {
              const tData: Record<string, Object> | null = asObj(tailRes.raw['data']);
              const tLists: Record<string, Object> | null = tData !== null ? asObj(tData['items_lists']) : null;
              if (tLists !== null) {
                addedSeries = BiliUpSpaceApi.appendCollectionsFromListsObj(tLists, mid, out, seen, true);
              }
            }
          }
        }
      }
    }

    const hasMore: boolean = out.length > 0 && (totalCount > 0 ? (page * safePageSize < totalCount) : (out.length >= safePageSize));
    const finalTotal: number = totalCount > 0 ? Math.max(totalCount, out.length) : out.length;
    if (page === 1) {
      if (BiliUpSpaceApi.upCollectionsCache.size >= 30) {
        const firstKey = BiliUpSpaceApi.upCollectionsCache.keys().next();
        if (!firstKey.done) {
          BiliUpSpaceApi.upCollectionsCache.delete(firstKey.value);
        }
      }
      BiliUpSpaceApi.upCollectionsCache.set(mid, {
        items: out.slice(),
        totalCount: finalTotal,
        hasMore: hasMore,
        ts: Date.now()
      });
    }
    return {
      items: out,
      hasMore: hasMore,
      totalCount: finalTotal,
      ok: true
    };
  }

  /** 带 3 分钟内存缓存的 UP 主合集与系列摘要拉取（供播放页/直播间快捷入口与直播回放匹配复用） */
  static async fetchUpCollectionsSummary(mid: number): Promise<UpCollectionsPage> {
    if (mid <= 0) {
      return { items: [], hasMore: false, totalCount: 0, ok: true };
    }
    const cached: UpCollectionsCacheEntry | undefined = BiliUpSpaceApi.upCollectionsCache.get(mid);
    if (cached !== undefined && (Date.now() - cached.ts) < 180000) {
      return {
        items: cached.items.slice(),
        hasMore: cached.hasMore,
        totalCount: cached.totalCount,
        ok: true
      };
    }
    return await BiliUpSpaceApi.fetchUpCollectionsPage(mid, 1, 20);
  }

  /** 拉取指定合集（season）或系列（series，含直播回放）内的投稿视频分页 */
  static async fetchUpCollectionVideosPage(
    mid: number,
    collectionId: number,
    kind: string,
    page: number = 1,
    reverse: boolean = false,
    fallbackOwnerName: string = '',
    fallbackOwnerFace: string = ''
  ): Promise<UpCollectionVideosPage> {
    if (mid <= 0 || collectionId <= 0) {
      return { items: [], hasMore: false, totalCount: 0, ok: true };
    }
    const pageSize: number = 20;
    const refHdr: Record<string, string> = { 'referer': 'https://space.bilibili.com/' + String(mid) + '/' };
    let res: HttpJsonResult;
    if (kind === 'series') {
      const sp: Record<string, string> = {
        'mid': String(mid),
        'series_id': String(collectionId),
        'only_normal': 'true',
        'sort': reverse ? 'asc' : 'desc',
        'pn': String(page),
        'ps': String(pageSize)
      };
      res = await BiliHttp.getJson(BILI_API_BASE + '/x/series/archives', sp, refHdr);
      if (!res.ok || res.raw === null) {
        res = await BiliHttp.getWbiJson(BILI_API_BASE + '/x/series/archives', sp, refHdr);
      }
      // 兜底：部分特殊系列/直播回放若在 only_normal=true 下返回空列表，则放宽为 only_normal=false 重试一次
      if (res.ok && res.raw !== null && page === 1) {
        const dCheck: Record<string, Object> | null = asObj(res.raw['data']);
        const aCheck = dCheck !== null ? dCheck['archives'] : undefined;
        if (!Array.isArray(aCheck) || aCheck.length === 0) {
          const spAll: Record<string, string> = {
            'mid': String(mid),
            'series_id': String(collectionId),
            'only_normal': 'false',
            'sort': reverse ? 'asc' : 'desc',
            'pn': String(page),
            'ps': String(pageSize)
          };
          const retryRes: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/x/series/archives', spAll, refHdr);
          if (retryRes.ok && retryRes.raw !== null) {
            res = retryRes;
          }
        }
      }
    } else {
      const sp: Record<string, string> = {
        'mid': String(mid),
        'season_id': String(collectionId),
        'sort_reverse': reverse ? 'true' : 'false',
        'page_num': String(page),
        'page_size': String(pageSize)
      };
      res = await BiliHttp.getJson(BILI_API_BASE + '/x/polymer/web-space/seasons_archives_list', sp, refHdr);
      if (!res.ok || res.raw === null) {
        res = await BiliHttp.getWbiJson(BILI_API_BASE + '/x/polymer/web-space/seasons_archives_list', sp, refHdr);
      }
    }
    if (!res.ok || res.raw === null) {
      return { items: [], hasMore: false, totalCount: 0, ok: false };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    if (data === null) {
      return { items: [], hasMore: false, totalCount: 0, ok: true };
    }
    const pageObj: Record<string, Object> | null = asObj(data['page']);
    const totalCount: number = pageObj !== null ? Math.max(0, Math.floor(asNum(pageObj['total'], 0))) : 0;
    const rawArcs = data['archives'];
    const out: VideoCardItem[] = [];
    if (Array.isArray(rawArcs)) {
      for (let i = 0; i < rawArcs.length; i++) {
        const obj: Record<string, Object> | null = asObj(rawArcs[i] as Object);
        if (obj === null) {
          continue;
        }
        const bvid: string = asStr(obj['bvid']).trim();
        if (bvid === '') {
          continue;
        }
        const statObj: Record<string, Object> | null = asObj(obj['stat']);
        const isCharge: boolean = ChargeContentLabel.detectFromRaw(obj);
        ChargeContentLabel.rememberDefinitiveVideoCharge(bvid, isCharge);
        out.push({
          id: 'upc_' + kind + '_' + collectionId + '_' + bvid + '_' + i,
          bvid: bvid,
          aid: asNum(obj['aid']),
          cid: 0,
          title: Format.stripHtml(asStr(obj['title'])),
          cover: Format.imgUrl(asStr(obj['pic']), 480),
          ownerName: fallbackOwnerName,
          ownerMid: mid,
          ownerFace: fallbackOwnerFace,
          viewCount: statObj !== null ? asNum(statObj['view']) : 0,
          danmakuCount: statObj !== null ? asNum(statObj['danmaku']) : 0,
          likeCount: 0,
          duration: asNum(obj['duration']),
          pubdate: asNum(obj['pubdate']) || asNum(obj['ctime']),
          tname: '',
          badgeText: '',
          isLive: false,
          roomId: 0,
          progressSec: 0,
          isChargeOnly: isCharge ? true : undefined
        });
      }
    }
    const hasMore: boolean = out.length > 0 && (totalCount > 0 ? (page * pageSize < totalCount) : (out.length >= pageSize));
    return {
      items: out,
      hasMore: hasMore,
      totalCount: totalCount > 0 ? totalCount : out.length,
      ok: true
    };
  }

  /** 拉取专栏详情原始数据（优先 WBI+buvid3 /x/article/view，无风控限频并完整返回 opus 段落与 HTML 正文） */
  static async fetchArticleViewRaw(cvId: string): Promise<Record<string, Object> | null> {
    const cleanId: string = cvId.replace(/^cv/i, '').trim();
    if (cleanId === '') {
      return null;
    }
    const refHdr: Record<string, string> = { 'referer': 'https://www.bilibili.com/read/cv' + cleanId + '/' };
    let res: HttpJsonResult = await BiliHttp.getWbiJson(
      BILI_API_BASE + '/x/article/view',
      { 'id': cleanId },
      refHdr
    );
    if (!res.ok || res.raw === null) {
      res = await BiliHttp.getJson(
        BILI_API_BASE + '/x/article/view',
        { 'id': cleanId },
        refHdr
      );
    }
    if (!res.ok || res.raw === null) {
      res = await BiliHttp.getJson(
        BILI_API_BASE + '/x/article/view',
        signBiliAppParams({ 'id': cleanId }),
        { 'user-agent': BILI_APP_UA, '__no_cookie__': '1' }
      );
    }
    if (!res.ok || res.raw === null) {
      return null;
    }
    return asObj(res.raw['data']);
  }

  /** 通用关系操作（act: 1=关注, 2=取消关注, 5=拉黑, 6=取消拉黑, 7=移除粉丝；补齐 Origin/Referer/buvid3 与错误码映射） */
  static async modifyRelationDetailed(fid: number, act: number, reSrc: number = 11): Promise<RelationActionResult> {
    const cleanFid: number = Number.isFinite(fid) ? Math.floor(fid) : 0;
    const csrf: string = BiliHttp.csrfToken();
    if (!BiliHttp.hasLoginCookie() || csrf === '') {
      return { ok: false, code: -101, message: '请先登录 B 站账号' };
    }
    if (cleanFid <= 0) {
      return { ok: false, code: -400, message: '无效用户' };
    }
    const selfMid: number = BiliHttp.cookieMid();
    if (selfMid > 0 && cleanFid === selfMid) {
      return { ok: false, code: 22001, message: '不能对自己执行此操作' };
    }
    await BiliHttp.ensureBuvid();
    const safeSrc: number = Number.isFinite(reSrc) && reSrc > 0 ? Math.floor(reSrc) : 11;
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/relation/modify',
      {
        'fid': String(cleanFid),
        'act': String(act),
        're_src': String(safeSrc),
        'csrf': csrf
      },
      undefined,
      {
        'origin': 'https://space.bilibili.com',
        'referer': 'https://space.bilibili.com/' + String(cleanFid) + '/'
      }
    );
    const idempotentFollow: boolean = act === 1 && res.code === 22014;
    const idempotentBlock: boolean = (act === 5 || act === 6) && isAccountBlacklistIdempotentSuccess(act === 5, res.code);
    const ok: boolean = res.ok || idempotentFollow || idempotentBlock;
    if (ok && (act === 1 || act === 2 || act === 5)) {
      // 关注 / 取关 / 拉黑（B 站服务端拉黑会自动解除关注）均即时更新全站关注态与 30 秒本地防回弹护盾
      const authTag: string = BiliHttp.authIdentityTag();
      const followedNow: boolean = act === 1;
      FollowedUpLabel.markUserRelationChange(authTag, cleanFid, followedNow);
      PrefsStore.setFollowedMid(cleanFid, followedNow, authTag);
    }
    return {
      ok: ok,
      code: res.code,
      alreadySynced: !res.ok && (idempotentFollow || idempotentBlock),
      message: ok ? '' : mapRelationErrorMessage(res.code, res.statusCode, res.message, act)
    };
  }

  static async modifyRelation(fid: number, follow: boolean): Promise<boolean> {
    const r: RelationActionResult = await BiliUpSpaceApi.modifyRelationDetailed(fid, follow ? 1 : 2);
    return r.ok;
  }

  /** 移除指定粉丝（act=7） */
  static async removeFollower(fid: number): Promise<RelationActionResult> {
    return await BiliUpSpaceApi.modifyRelationDetailed(fid, 7);
  }

  /**
   * 同步写入/移出 B 站账号黑名单（POST /x/relation/modify，act=5 拉黑 / act=6 取消拉黑）：
   * - 补齐 Origin / Referer / buvid3 / bili_jct；
   * - 兼容幂等码（22120 已在黑名单 / 22005 不在黑名单）；
   * - 成功后写入 20 秒防回弹缓存并经 AppStorage 广播跨页刷新。
   */
  static async modifyAccountBlacklist(
    fid: number,
    block: boolean,
    uname: string = '',
    reSrc: number = 11
  ): Promise<AccountBlacklistActionResult> {
    const cleanFid: number = Number.isFinite(fid) ? Math.floor(fid) : 0;
    const selfMid: number = BiliHttp.cookieMid();
    const guard = canModifyAccountBlacklist(cleanFid, selfMid, BiliHttp.hasLoginCookie());
    if (!guard.allowed) {
      return {
        ok: false,
        code: BiliHttp.hasLoginCookie() ? 22001 : -101,
        blocked: !block,
        alreadySynced: false,
        message: guard.reason,
        isQuotaFull: false,
        isRiskControl: false
      };
    }
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '') {
      return {
        ok: false,
        code: -111,
        blocked: !block,
        alreadySynced: false,
        message: '登录校验失效，请重新登录',
        isQuotaFull: false,
        isRiskControl: false
      };
    }
    await BiliHttp.ensureBuvid();
    const act: number = block ? 5 : 6;
    const safeSrc: number = Number.isFinite(reSrc) && reSrc > 0 ? Math.floor(reSrc) : 11;
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/relation/modify',
      {
        'fid': String(cleanFid),
        'act': String(act),
        're_src': String(safeSrc),
        'csrf': csrf
      },
      undefined,
      {
        'origin': 'https://space.bilibili.com',
        'referer': 'https://space.bilibili.com/' + String(cleanFid) + '/'
      }
    );
    const idempotent: boolean = !res.ok && isAccountBlacklistIdempotentSuccess(block, res.code);
    if (res.ok || idempotent) {
      if (selfMid > 0) {
        sharedAccountBlacklistCache.rememberUserAction(selfMid, cleanFid, block);
      }
      if (block) {
        // B 站拉黑会自动解除对该用户的关注：同步清理首页「已关注」角标与持久化关注表，避免残留旧角标
        const authTag: string = BiliHttp.authIdentityTag();
        FollowedUpLabel.markUserRelationChange(authTag, cleanFid, false);
        PrefsStore.setFollowedMid(cleanFid, false, authTag);
      }
      const encoded: string = encodeBlacklistChange(cleanFid, block, uname);
      if (encoded !== '') {
        AppStorage.setOrCreate('accountBlacklistEvent', encoded);
      }
      AppStorage.setOrCreate('accountBlacklistTick', Date.now());
      return {
        ok: true,
        code: res.code,
        blocked: block,
        alreadySynced: idempotent,
        message: '',
        isQuotaFull: false,
        isRiskControl: false
      };
    }
    return {
      ok: false,
      code: res.code,
      blocked: !block,
      alreadySynced: false,
      message: mapRelationErrorMessage(res.code, res.statusCode, res.message, act),
      isQuotaFull: res.code === 22008,
      isRiskControl: isRelationRiskControlError(res.code, res.statusCode)
    };
  }

  /** 查询当前账号与指定用户的关系状态（GET /x/relation，含 attribute=128 黑名单识别与 20 秒防回弹） */
  static async fetchUserRelationStatus(fid: number): Promise<UserRelationStatusResult> {
    const cleanFid: number = Number.isFinite(fid) ? Math.floor(fid) : 0;
    const selfMid: number = BiliHttp.cookieMid();
    if (!BiliHttp.hasLoginCookie() || cleanFid <= 0 || (selfMid > 0 && cleanFid === selfMid)) {
      return { ok: false, mid: cleanFid, attribute: 0, isFollowed: false, isMutual: false, isBlacklisted: false };
    }
    const cachedGuard: boolean | undefined = sharedAccountBlacklistCache.hasRecentUserOverride(selfMid, cleanFid)
      ? sharedAccountBlacklistCache.getCachedState(selfMid, cleanFid)
      : undefined;
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/relation',
      { 'fid': String(cleanFid) },
      { 'referer': 'https://space.bilibili.com/' + String(cleanFid) + '/' }
    );
    if (!res.ok || res.raw === null) {
      return {
        ok: false,
        mid: cleanFid,
        attribute: cachedGuard === true ? 128 : 0,
        isFollowed: false,
        isMutual: false,
        isBlacklisted: cachedGuard === true
      };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const rawAttr: number = data !== null ? Math.floor(asNum(data['attribute'], 0)) : 0;
    const rawBlack: boolean = isAccountBlacklistedAttribute(rawAttr);
    const effectiveBlack: boolean = selfMid > 0
      ? (sharedAccountBlacklistCache.resolveEffectiveState(selfMid, cleanFid, rawBlack) === true)
      : rawBlack;
    const effectiveFollowed: boolean = !effectiveBlack && (rawAttr === 2 || rawAttr === 6);
    const effectiveMutual: boolean = !effectiveBlack && rawAttr === 6;
    const authTag: string = BiliHttp.authIdentityTag();
    FollowedUpLabel.rememberAuthoritativeRelation(authTag, cleanFid, effectiveFollowed);
    PrefsStore.setFollowedMid(cleanFid, effectiveFollowed, authTag);
    return {
      ok: true,
      mid: cleanFid,
      attribute: effectiveBlack ? 128 : rawAttr,
      isFollowed: effectiveFollowed,
      isMutual: effectiveMutual,
      isBlacklisted: effectiveBlack
    };
  }

  /** 拉取当前登录账号的 B 站黑名单列表（GET /x/relation/blacks，含 20 秒刚移出条目防回弹） */
  static async fetchAccountBlacklist(
    page: number = 1,
    pageSize: number = 50
  ): Promise<AccountBlacklistPageResult> {
    const cleanPage: number = Math.max(1, Math.floor(page));
    const ps: number = Math.max(10, Math.min(50, Math.floor(pageSize)));
    if (!BiliHttp.hasLoginCookie()) {
      return {
        items: [],
        total: 0,
        page: cleanPage,
        pageSize: ps,
        hasMore: false,
        ok: false,
        code: -101,
        message: '请先登录 B 站账号'
      };
    }
    await BiliHttp.ensureBuvid();
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/relation/blacks',
      { 'pn': String(cleanPage), 'ps': String(ps), 're_version': '0' },
      { 'referer': 'https://account.bilibili.com/account/blacklist' }
    );
    if (!res.ok || res.raw === null) {
      const msg: string = res.code === -101
        ? '请先登录 B 站账号'
        : ((res.code === -352 || res.code === -412 || res.statusCode === 412)
          ? '拉取黑名单触发风控，请稍后重试'
          : (res.message !== '' ? res.message : '加载 B 站黑名单失败'));
      return {
        items: [],
        total: -1,
        page: cleanPage,
        pageSize: ps,
        hasMore: false,
        ok: false,
        code: res.code,
        message: msg
      };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const total: number = data !== null && data['total'] !== undefined && data['total'] !== null
      ? Math.max(0, Math.floor(asNum(data['total'], -1)))
      : -1;
    const list = data !== null ? data['list'] : undefined;
    if (!Array.isArray(list)) {
      return {
        items: [],
        total: total >= 0 ? total : 0,
        page: cleanPage,
        pageSize: ps,
        hasMore: false,
        ok: true,
        code: 0,
        message: ''
      };
    }
    const selfMid: number = BiliHttp.cookieMid();
    const out: AccountBlacklistUserItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const o: Record<string, Object> | null = asObj(list[i] as Object);
      if (o === null) {
        continue;
      }
      const uMid: number = Math.floor(asNum(o['mid'], 0));
      if (uMid <= 0) {
        continue;
      }
      if (selfMid > 0 && sharedAccountBlacklistCache.shouldSuppressListedUser(selfMid, uMid)) {
        continue;
      }
      if (selfMid > 0) {
        sharedAccountBlacklistCache.rememberServerState(selfMid, uMid, true);
      }
      out.push({
        mid: uMid,
        uname: asStr(o['uname']),
        face: Format.imgUrl(asStr(o['face']), 120),
        sign: asStr(o['sign']),
        mtime: Math.floor(asNum(o['mtime'], 0))
      });
    }
    const reachedEndBySize: boolean = list.length < ps;
    const reachedEndByTotal: boolean = total >= 0 && (cleanPage * ps >= total || total === 0);
    return {
      items: out,
      total: total,
      page: cleanPage,
      pageSize: ps,
      hasMore: list.length > 0 && !reachedEndBySize && !reachedEndByTotal,
      ok: true,
      code: 0,
      message: ''
    };
  }

  /** 拉取关注 / 粉丝关系列表（返回精确分页状态与总数，支持识别已互粉） */
  static async fetchRelations(
    vmid: number,
    mode: string,
    page: number = 1,
    pageSize: number = 30
  ): Promise<RelationsPageResult> {
    if (vmid <= 0) {
      return { items: [], total: 0, hasMore: false, ok: false, message: '无效用户' };
    }
    const ps: number = Math.max(10, Math.min(50, Math.floor(pageSize)));
    const path: string = mode === 'follower' ? '/x/relation/followers' : '/x/relation/followings';
    const refSub: string = mode === 'follower' ? 'fans' : 'follow';
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + path,
      { 'vmid': String(vmid), 'pn': String(page), 'ps': String(ps), 'order': 'desc' },
      { 'referer': 'https://space.bilibili.com/' + String(vmid) + '/fans/' + refSub }
    );
    if (!res.ok || res.raw === null) {
      // 查看他人关系列表超出 B 站前 5 页访问上限（22007）视为正常到底，不再反复提示重试
      if (res.code === 22007 && page > 1) {
        return {
          items: [],
          total: -1,
          hasMore: false,
          ok: true,
          message: ''
        };
      }
      return {
        items: [],
        total: -1,
        hasMore: false,
        ok: false,
        message: res.code === -101
          ? '请先登录后查看关注与粉丝'
          : ((res.code === 22115 || res.code === 22118)
            ? '对方已设置隐私，暂不可查看'
            : (res.message !== '' ? res.message : '加载失败'))
      };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const total: number = data !== null && data['total'] !== undefined && data['total'] !== null
      ? Math.max(0, Math.floor(asNum(data['total'], -1)))
      : -1;
    const list = data !== null ? data['list'] : undefined;
    if (!Array.isArray(list)) {
      return { items: [], total: total >= 0 ? total : 0, hasMore: false, ok: true, message: '' };
    }
    const selfMid: number = BiliHttp.cookieMid();
    const isSelf: boolean = selfMid > 0 && selfMid === vmid;
    const out: RelationUserItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const o: Record<string, Object> | null = asObj(list[i] as Object);
      if (o === null) {
        continue;
      }
      const mid: number = asNum(o['mid']);
      if (mid <= 0) {
        continue;
      }
      const attr: number = asNum(o['attribute']);
      const isMutual: boolean = attr === 6;
      const ov: OfficialVerifyInfo = extractOfficialVerifyFromUserRaw(o);
      out.push({
        mid: mid,
        uname: asStr(o['uname']),
        face: Format.imgUrl(asStr(o['face']), 120),
        sign: asStr(o['sign']),
        isFollowed: (mode === 'following' && isSelf) || attr === 2 || attr === 6,
        isMutual: isMutual,
        officialVerify: ov.type >= 0 ? ov.type : undefined,
        officialDesc: ov.title !== '' ? ov.title : undefined
      });
    }
    if (isSelf && mode === 'following' && out.length > 0) {
      const authTag: string = BiliHttp.authIdentityTag();
      const mids: number[] = [];
      for (let i = 0; i < out.length; i++) {
        if (out[i].isFollowed && out[i].mid > 0) {
          mids.push(out[i].mid);
        }
      }
      if (mids.length > 0) {
        FollowedUpLabel.rememberFollowedMids(authTag, mids, true);
        PrefsStore.saveFollowedMids(mids, authTag);
      }
    }
    const reachedEndBySize: boolean = list.length < ps;
    const reachedEndByTotal: boolean = total >= 0 && (page * ps >= total || total === 0);
    return {
      items: out,
      total: total,
      hasMore: list.length > 0 && !reachedEndBySize && !reachedEndByTotal,
      ok: true,
      message: ''
    };
  }

  /** 在当前用户关注列表中按关键词服务端检索 UP 主（GET /x/relation/followings/search，支持翻页与风控 WBI 兜底） */
  static async searchFollowings(
    vmid: number,
    keyword: string,
    page: number = 1,
    pageSize: number = 30
  ): Promise<RelationsPageResult> {
    if (vmid <= 0) {
      return { items: [], total: 0, hasMore: false, ok: false, message: '无效用户' };
    }
    const cleanKw: string = keyword.replace(/\s+/g, ' ').trim();
    if (cleanKw === '') {
      return await BiliUpSpaceApi.fetchRelations(vmid, 'following', page, pageSize);
    }
    if (!BiliHttp.hasLoginCookie()) {
      return { items: [], total: 0, hasMore: false, ok: false, message: '请先登录后搜索关注列表' };
    }
    await BiliHttp.ensureBuvid();
    const cleanPage: number = Math.max(1, Math.floor(page));
    const ps: number = Math.max(10, Math.min(50, Math.floor(pageSize)));
    const params: Record<string, string> = {
      'vmid': String(vmid),
      'name': cleanKw,
      'pn': String(cleanPage),
      'ps': String(ps),
      'order': 'desc'
    };
    const headers: Record<string, string> = {
      'referer': 'https://space.bilibili.com/' + String(vmid) + '/fans/follow'
    };
    let res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/relation/followings/search',
      params,
      headers
    );
    if (!res.ok && (res.code === -352 || res.code === -403 || res.code === -412 || res.statusCode === 412)) {
      res = await BiliHttp.getWbiJson(
        BILI_API_BASE + '/x/relation/followings/search',
        params,
        headers
      );
    }
    if (!res.ok || res.raw === null) {
      if (res.code === 22007 && cleanPage > 1) {
        return {
          items: [],
          total: -1,
          hasMore: false,
          ok: true,
          message: ''
        };
      }
      return {
        items: [],
        total: -1,
        hasMore: false,
        ok: false,
        message: res.code === -101
          ? '请先登录后搜索关注列表'
          : ((res.code === 22115 || res.code === 22118)
            ? '对方已设置隐私，暂不可搜索'
            : ((res.code === -352 || res.code === -412 || res.statusCode === 412)
              ? '搜索关注列表触发风控，请稍后重试'
              : (res.message !== '' ? res.message : '搜索关注列表失败')))
      };
    }
    const data: Record<string, Object> | null = asObj(res.raw['data']);
    const total: number = data !== null && data['total'] !== undefined && data['total'] !== null
      ? Math.max(0, Math.floor(asNum(data['total'], -1)))
      : -1;
    const list = data !== null ? data['list'] : undefined;
    if (!Array.isArray(list)) {
      return { items: [], total: total >= 0 ? total : 0, hasMore: false, ok: true, message: '' };
    }
    const selfMid: number = BiliHttp.cookieMid();
    const isSelf: boolean = selfMid > 0 && selfMid === vmid;
    const out: RelationUserItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const o: Record<string, Object> | null = asObj(list[i] as Object);
      if (o === null) {
        continue;
      }
      const mid: number = asNum(o['mid']);
      if (mid <= 0) {
        continue;
      }
      const attr: number = asNum(o['attribute']);
      const ov: OfficialVerifyInfo = extractOfficialVerifyFromUserRaw(o);
      out.push({
        mid: mid,
        uname: asStr(o['uname']),
        face: Format.imgUrl(asStr(o['face']), 120),
        sign: asStr(o['sign']),
        isFollowed: isSelf || attr === 2 || attr === 6,
        isMutual: attr === 6,
        officialVerify: ov.type >= 0 ? ov.type : undefined,
        officialDesc: ov.title !== '' ? ov.title : undefined
      });
    }
    if (isSelf && out.length > 0) {
      const authTag: string = BiliHttp.authIdentityTag();
      const mids: number[] = [];
      for (let i = 0; i < out.length; i++) {
        if (out[i].isFollowed && out[i].mid > 0) {
          mids.push(out[i].mid);
        }
      }
      if (mids.length > 0) {
        FollowedUpLabel.rememberFollowedMids(authTag, mids, false);
        PrefsStore.saveFollowedMids(mids, authTag);
      }
    }
    const reachedEndBySize: boolean = list.length < ps;
    const reachedEndByTotal: boolean = total >= 0 && (cleanPage * ps >= total || total === 0);
    return {
      items: out,
      total: total,
      hasMore: list.length > 0 && !reachedEndBySize && !reachedEndByTotal,
      ok: true,
      message: ''
    };
  }

  /** 拉取我的关注分组列表 */
  static async fetchFollowGroups(): Promise<FollowGroupItem[]> {
    if (!BiliHttp.hasLoginCookie()) {
      return [];
    }
    const res: HttpJsonResult = await BiliHttp.getJson(BILI_API_BASE + '/x/relation/tags', {});
    if (!res.ok || res.raw === null) {
      return [];
    }
    const list = res.raw['data'];
    if (!Array.isArray(list)) {
      return [];
    }
    const out: FollowGroupItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const o: Record<string, Object> | null = asObj(list[i] as Object);
      if (o === null) {
        continue;
      }
      out.push({
        tagId: asNum(o['tagid']),
        name: asStr(o['name']),
        count: asNum(o['count'])
      });
    }
    return out;
  }

  /** 拉取某个关注分组下的 UP 主列表（返回精确分页状态） */
  static async fetchFollowGroupUsers(
    tagId: number,
    page: number = 1,
    pageSize: number = 30
  ): Promise<RelationsPageResult> {
    const mid: number = BiliHttp.cookieMid();
    if (mid <= 0) {
      return { items: [], total: 0, hasMore: false, ok: false, message: '请先登录' };
    }
    const ps: number = Math.max(10, Math.min(50, Math.floor(pageSize)));
    const res: HttpJsonResult = await BiliHttp.getJson(
      BILI_API_BASE + '/x/relation/tag',
      { 'mid': String(mid), 'tagid': String(tagId), 'pn': String(page), 'ps': String(ps) },
      { 'referer': 'https://space.bilibili.com/' + String(mid) + '/fans/follow' }
    );
    if (!res.ok || res.raw === null) {
      // 查看他人关系列表超出 B 站前 5 页访问上限（22007）视为正常到底，不再反复提示重试
      if (res.code === 22007 && page > 1) {
        return {
          items: [],
          total: -1,
          hasMore: false,
          ok: true,
          message: ''
        };
      }
      return {
        items: [],
        total: -1,
        hasMore: false,
        ok: false,
        message: res.code === -101
          ? '请先登录后查看关注与粉丝'
          : ((res.code === 22115 || res.code === 22118)
            ? '对方已设置隐私，暂不可查看'
            : (res.message !== '' ? res.message : '加载失败'))
      };
    }
    const list = res.raw['data'];
    if (!Array.isArray(list)) {
      return { items: [], total: 0, hasMore: false, ok: true, message: '' };
    }
    const out: RelationUserItem[] = [];
    for (let i = 0; i < list.length; i++) {
      const o: Record<string, Object> | null = asObj(list[i] as Object);
      if (o === null) {
        continue;
      }
      const uMid: number = asNum(o['mid']);
      if (uMid <= 0) {
        continue;
      }
      const attr: number = asNum(o['attribute']);
      out.push({
        mid: uMid,
        uname: asStr(o['uname']),
        face: Format.imgUrl(asStr(o['face']), 120),
        sign: asStr(o['sign']),
        isFollowed: true,
        isMutual: attr === 6
      });
    }
    if (out.length > 0 && BiliHttp.hasLoginCookie()) {
      const authTag: string = BiliHttp.authIdentityTag();
      const mids: number[] = [];
      for (let i = 0; i < out.length; i++) {
        if (out[i].mid > 0) {
          mids.push(out[i].mid);
        }
      }
      if (mids.length > 0) {
        FollowedUpLabel.rememberFollowedMids(authTag, mids, false);
        PrefsStore.saveFollowedMids(mids, authTag);
      }
    }
    return {
      items: out,
      total: -1,
      hasMore: list.length >= ps,
      ok: true,
      message: ''
    };
  }

  /** 新建关注分组 */
  static async createFollowGroup(name: string): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    const clean: string = name.trim();
    if (csrf === '' || clean === '') {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/relation/tag/create',
      { 'tag': clean, 'csrf': csrf }
    );
    return res.ok;
  }

  /** 删除关注分组 */
  static async deleteFollowGroup(tagId: number): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || tagId <= 0) {
      return false;
    }
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/relation/tag/del',
      { 'tagid': String(tagId), 'csrf': csrf }
    );
    return res.ok;
  }

  /** 将已关注的 UP 主分配到指定分组 */
  static async assignFollowGroups(fid: number, tagIds: number[]): Promise<boolean> {
    const csrf: string = BiliHttp.csrfToken();
    if (csrf === '' || fid <= 0) {
      return false;
    }
    const idsStr: string = tagIds.length > 0 ? tagIds.join(',') : '0';
    const res: HttpJsonResult = await BiliHttp.postFormJson(
      BILI_API_BASE + '/x/relation/tags/addUsers',
      { 'fids': String(fid), 'tagids': idsStr, 'csrf': csrf }
    );
    return res.ok;
  }
}
